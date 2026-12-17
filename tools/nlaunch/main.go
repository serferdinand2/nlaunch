// nlaunch: does what the Nosgoth Community Mod launcher does when you press Launch,
// without .NET (32-bit Mono crashes under Wine on Apple silicon):
//
//	SteamAPI_Init -> GetAuthSessionTicket -> start binaries\win32\nosgoth.exe
//	with "<arguments>  -steam -eims=<TICKETHEX> <extra args>", then wait for the game.
//
// Run from the Nosgoth folder (steam_appid.txt there holds 200110).
package main

import (
	"fmt"
	"os"
	"strings"
	"syscall"
	"unsafe"
)

func logf(f string, a ...interface{}) {
	if lf, err := os.OpenFile("nlaunch.log", os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); err == nil {
		fmt.Fprintf(lf, f+"\r\n", a...)
		lf.Close()
	}
}

// inheritableStd returns an inheritable copy of this process's standard handle, or of NUL
// when there is none. The game's .NET online client (Wine Mono) throws and quits if its
// standard handles are invalid, while real .NET just treats them as "no console".
func inheritableStd(which int, write bool) syscall.Handle {
	self, _ := syscall.GetCurrentProcess()
	if h, err := syscall.GetStdHandle(which); err == nil && h != 0 && h != syscall.InvalidHandle {
		var dup syscall.Handle
		if syscall.DuplicateHandle(self, h, self, &dup, 0, true, syscall.DUPLICATE_SAME_ACCESS) == nil {
			return dup
		}
	}
	access := uint32(syscall.GENERIC_READ)
	if write {
		access = syscall.GENERIC_WRITE
	}
	sa := syscall.SecurityAttributes{InheritHandle: 1}
	sa.Length = uint32(unsafe.Sizeof(sa))
	nul, _ := syscall.UTF16PtrFromString("NUL")
	h, err := syscall.CreateFile(nul, access, syscall.FILE_SHARE_READ|syscall.FILE_SHARE_WRITE, &sa, syscall.OPEN_EXISTING, 0, 0)
	if err != nil {
		logf("open NUL for std handle %d: %v", which, err)
		return syscall.InvalidHandle
	}
	return h
}

var (
	kernel32         = syscall.NewLazyDLL("kernel32.dll")
	createNamedPipeW = kernel32.NewProc("CreateNamedPipeW")
	connectNamedPipe = kernel32.NewProc("ConnectNamedPipe")
	resumeThread     = kernel32.NewProc("ResumeThread")
)

// servePipe creates \\.\pipe\<pid>cout, which nosgoth.exe opens at startup and makes its
// stdout (a parent launcher is expected to create it). Without it the game sets its stdout
// to INVALID_HANDLE_VALUE and Wine Mono's System.Console throws, killing the game.
// Everything the game writes there is copied to our stdout (logs/game.log).
func servePipe(pid uint32) bool {
	name, _ := syscall.UTF16PtrFromString(fmt.Sprintf(`\\.\pipe\%dcout`, pid))
	const pipeAccessInbound = 1
	r, _, err := createNamedPipeW.Call(uintptr(unsafe.Pointer(name)), pipeAccessInbound, 0, 1, 0, 65536, 0, 0)
	h := syscall.Handle(r)
	if h == syscall.InvalidHandle {
		logf("create game output pipe: %v", err)
		return false
	}
	go func() {
		defer syscall.CloseHandle(h)
		const errorPipeConnected = 535
		if ok, _, err := connectNamedPipe.Call(uintptr(h), 0); ok == 0 && err != syscall.Errno(errorPipeConnected) {
			logf("game output pipe: connect: %v", err)
			return
		}
		buf := make([]byte, 4096)
		for {
			var n uint32
			if syscall.ReadFile(h, buf, &n, nil) != nil || n == 0 {
				return
			}
			os.Stdout.Write(buf[:n])
		}
	}()
	return true
}

func main() {
	dll, err := syscall.LoadDLL("steam_api.dll")
	if err != nil {
		logf("load steam_api.dll: %v", err)
		os.Exit(2)
	}
	initFn := dll.MustFindProc("SteamAPI_Init")
	userFn := dll.MustFindProc("SteamUser")
	ticketFn := dll.MustFindProc("SteamAPI_ISteamUser_GetAuthSessionTicket")
	shutdownFn := dll.MustFindProc("SteamAPI_Shutdown")

	if r, _, _ := initFn.Call(); r&0xff == 0 {
		logf("SteamAPI_Init failed (is Steam running and signed in?)")
		os.Exit(3)
	}
	user, _, _ := userFn.Call()
	buf := make([]byte, 1024)
	var n uint32
	h, _, _ := ticketFn.Call(user, uintptr(unsafe.Pointer(&buf[0])), 1024, uintptr(unsafe.Pointer(&n)))
	if h == 0 || n == 0 || n > 1024 {
		logf("GetAuthSessionTicket failed (handle %d, len %d)", h, n)
		os.Exit(4)
	}
	ticket := strings.ToUpper(fmt.Sprintf("%x", buf[:n])) // BitConverter.ToString(..).Replace("-","")
	logf("got auth ticket: %d bytes", n)

	baseArgs := "-useallavailablecores -nosurvey "
	if len(os.Args) > 1 && os.Args[1] == "--args" && len(os.Args) > 2 {
		baseArgs = os.Args[2]
	}
	extra := []string{}
	for i := 1; i < len(os.Args); i++ {
		if os.Args[i] == "--args" {
			i++
			continue
		}
		extra = append(extra, os.Args[i])
	}
	args := baseArgs + " -steam -eims=" + ticket + " " + strings.Join(extra, " ")
	cwd, _ := os.Getwd()
	exe := cwd + `\binaries\win32\nosgoth.exe`
	cmdline := `"` + exe + `" ` + args

	app, _ := syscall.UTF16PtrFromString(exe)
	cl, _ := syscall.UTF16PtrFromString(cmdline)
	dir, _ := syscall.UTF16PtrFromString(cwd)
	var si syscall.StartupInfo
	si.Cb = uint32(unsafe.Sizeof(si))
	si.Flags = syscall.STARTF_USESTDHANDLES
	si.StdInput = inheritableStd(syscall.STD_INPUT_HANDLE, false)
	si.StdOutput = inheritableStd(syscall.STD_OUTPUT_HANDLE, true)
	si.StdErr = inheritableStd(syscall.STD_ERROR_HANDLE, true)
	var pi syscall.ProcessInformation
	const createSuspended = 4
	if err := syscall.CreateProcess(app, cl, nil, nil, true, createSuspended, nil, dir, &si, &pi); err != nil {
		logf("start nosgoth.exe: %v", err)
		shutdownFn.Call()
		os.Exit(5)
	}
	piped := servePipe(pi.ProcessId)
	resumeThread.Call(uintptr(pi.Thread))
	logf("started nosgoth.exe (pid %d, output pipe %v); waiting for it to exit", pi.ProcessId, piped)
	syscall.WaitForSingleObject(pi.Process, syscall.INFINITE)
	var code uint32
	syscall.GetExitCodeProcess(pi.Process, &code)
	logf("nosgoth.exe exited with %d", code)
	shutdownFn.Call()
}
