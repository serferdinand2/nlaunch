// steamwebhelper wrapper: starts steamwebhelper_real.exe with CEF flags that
// avoid the black window and the winsock/TLS failures of Steam's browser under
// Wine on Apple silicon. Port of notpop/steam-on-m1-wine wrapper/src (MIT, see LICENSE).
package main

import (
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"unsafe"
)

const extraFlags = "--disable-gpu"

func utf16PtrToString(p *uint16) string {
	if p == nil {
		return ""
	}
	var s []uint16
	for ptr := uintptr(unsafe.Pointer(p)); ; ptr += 2 {
		c := *(*uint16)(unsafe.Pointer(ptr))
		if c == 0 {
			break
		}
		s = append(s, c)
	}
	return syscall.UTF16ToString(s)
}

// argsTail drops the first token (this program's own path) from the raw command line.
func argsTail(cmd string) string {
	inQuotes := false
	i := 0
	for ; i < len(cmd); i++ {
		c := cmd[i]
		if c == '"' {
			inQuotes = !inQuotes
		} else if c == ' ' && !inQuotes {
			break
		}
	}
	for i < len(cmd) && cmd[i] == ' ' {
		i++
	}
	return cmd[i:]
}

func main() {
	self, err := os.Executable()
	if err != nil {
		os.Exit(1)
	}
	real := filepath.Join(filepath.Dir(self), "steamwebhelper_real.exe")
	// Guard against starting a copy of this wrapper (would loop forever):
	// Valve's steamwebhelper is ~7.5 MB, this wrapper ~1.2 MB.
	if st, e := os.Stat(real); e != nil || st.Size() < 3000000 {
		os.Exit(1)
	}
	flags := extraFlags
	// Optional override: C:\steamwebhelper-flags.txt (one line of Chromium flags).
	if b, e := os.ReadFile(`C:\steamwebhelper-flags.txt`); e == nil {
		if f := strings.TrimSpace(string(b)); f != "" {
			flags = f
		}
	}
	tail := argsTail(utf16PtrToString(syscall.GetCommandLine()))
	cmdline := `"` + real + `" ` + flags + " " + tail

	if os.Getenv("STEAMWEBHELPER_WRAPPER_DEBUG") != "" {
		if f, e := os.OpenFile(filepath.Join(filepath.Dir(self), "wrapper-debug.log"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644); e == nil {
			f.WriteString("invoking: " + cmdline + "\r\n")
			f.Close()
		}
	}

	appName, _ := syscall.UTF16PtrFromString(real)
	cmdPtr, _ := syscall.UTF16PtrFromString(cmdline)
	var si syscall.StartupInfo
	si.Cb = uint32(unsafe.Sizeof(si))
	var pi syscall.ProcessInformation
	if err := syscall.CreateProcess(appName, cmdPtr, nil, nil, true, 0, nil, nil, &si, &pi); err != nil {
		os.Exit(1)
	}
	syscall.WaitForSingleObject(pi.Process, syscall.INFINITE)
	var code uint32
	syscall.GetExitCodeProcess(pi.Process, &code)
	syscall.CloseHandle(pi.Process)
	syscall.CloseHandle(pi.Thread)
	os.Exit(int(code))
}
