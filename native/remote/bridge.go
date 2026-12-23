package main

/*
#include <stdlib.h>
*/
import "C"
import (
	"io"
	"log"
	"runtime/debug"
	"unsafe"
)

func init() {
	// This library never writes a log or accepts external debug configuration.
	log.SetOutput(io.Discard)
	debug.SetMemoryLimit(48 << 20)
}

//export kt_remote_call
func kt_remote_call(raw *C.char, data unsafe.Pointer, length C.int) *C.char {
	if raw == nil || length < 0 || length > 1<<20 || length > 0 && data == nil {
		return nil
	}
	result := response([]byte(C.GoString(raw)), unsafe.Slice((*byte)(data), int(length)))
	return C.CString(string(result))
}
func main() {}
