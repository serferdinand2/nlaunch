// smctest: 32-bit test of "write fresh machine code, run it, then make a syscall", like a JIT.
//   mode "same": rewrite one RWX page in place each round (self-modifying code)
//   mode "new":  allocate a fresh RWX page each round
package main

import (
	"fmt"
	"os"
	"strconv"
	"syscall"
	"unsafe"
)

func main() {
	mode := os.Args[1]
	n, _ := strconv.Atoi(os.Args[2])
	k := syscall.NewLazyDLL("kernel32.dll")
	valloc := k.NewProc("VirtualAlloc")
	qpc := k.NewProc("QueryPerformanceCounter")
	alloc := func() uintptr {
		p, _, _ := valloc.Call(0, 4096, 0x3000, 0x40) // MEM_COMMIT|MEM_RESERVE, PAGE_EXECUTE_READWRITE
		return p
	}
	page := alloc()
	var c int64
	for i := 0; i < n; i++ {
		if mode == "new" {
			page = alloc()
		}
		code := unsafe.Slice((*byte)(unsafe.Pointer(page)), 64)
		// mov eax, i ; ret   (written at a moving offset so translations get invalidated)
		off := (i % 8) * 8
		copy(code[off:], []byte{0xb8, byte(i), byte(i >> 8), 0, 0, 0xc3})
		r, _, _ := syscall.SyscallN(page + uintptr(off))
		if int(r) != i&0xffff {
			fmt.Println("bad result", r, i)
			os.Exit(1)
		}
		qpc.Call(uintptr(unsafe.Pointer(&c)))
	}
	fmt.Println("ok", mode, n)
}
