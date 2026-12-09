package main

/*
#cgo CFLAGS: -I${SRCDIR}/../include
#include <stdlib.h>
#include "chogumi_ech.h"

extern void chogumi_ech_invoke_config_callback(
    ChogumiECHConfigCallback cb,
    void *ctx,
    const char *ech_base64
);
*/
import "C"

import (
	"math"
	"unsafe"

	"chogumiech/ech"
)

func main() {}

//export chogumi_ech_go_create
func chogumi_ech_go_create(
	initialECHBase64 *C.char,
	callbackCtx unsafe.Pointer,
	onECHConfig C.ChogumiECHConfigCallback,
) C.uint64_t {
	var initial string
	if initialECHBase64 != nil {
		initial = C.GoString(initialECHBase64)
	}
	var cb func(string)
	if onECHConfig != nil {
		cb = func(encoded string) {
			cstr := C.CString(encoded)
			defer C.free(unsafe.Pointer(cstr))
			C.chogumi_ech_invoke_config_callback(onECHConfig, callbackCtx, cstr)
		}
	}
	return C.uint64_t(globalRegistry.Create(initial, cb))
}

//export chogumi_ech_go_roundtrip
func chogumi_ech_go_roundtrip(
	handle C.uint64_t,
	requestID C.uint64_t,
	method *C.char,
	rawURL *C.char,
	headersJSON *C.char,
	bodyPtr *C.uint8_t,
	bodyLen C.size_t,
	timeoutMS C.int64_t,
	outResponse *C.ChogumiECHResponse,
) {
	if outResponse == nil {
		return
	}
	if method == nil {
		writeErrorResponse(outResponse, ech.ErrInvalidArg, "null method")
		return
	}
	if rawURL == nil {
		writeErrorResponse(outResponse, ech.ErrInvalidArg, "null url")
		return
	}
	if bodyLen > 0 && bodyPtr == nil {
		writeErrorResponse(outResponse, ech.ErrInvalidArg, "null body_ptr with non-zero body_len")
		return
	}

	var headersStr string
	if headersJSON != nil {
		headersStr = C.GoString(headersJSON)
	}

	var body []byte
	if bodyLen > 0 {
		if uint64(bodyLen) > uint64(math.MaxInt) {
			writeErrorResponse(outResponse, ech.ErrInvalidArg, "body_len overflow")
			return
		}
		src := unsafe.Slice((*byte)(unsafe.Pointer(bodyPtr)), int(bodyLen))
		body = make([]byte, len(src))
		copy(body, src)
	}

	resp, encodedHeaders := globalRegistry.RoundTrip(
		uint64(handle),
		uint64(requestID),
		C.GoString(method),
		C.GoString(rawURL),
		headersStr,
		body,
		int64(timeoutMS),
	)
	if resp.ErrorCode != ech.ErrOK {
		writeErrorResponse(outResponse, resp.ErrorCode, resp.ErrorMessage)
		return
	}

	outResponse.status_code = C.int32_t(resp.StatusCode)
	outResponse.headers_json = C.CString(encodedHeaders)
	if len(resp.Body) > 0 {
		buf := C.malloc(C.size_t(len(resp.Body)))
		dst := unsafe.Slice((*byte)(buf), len(resp.Body))
		copy(dst, resp.Body)
		outResponse.body_ptr = (*C.uint8_t)(buf)
		outResponse.body_len = C.size_t(len(resp.Body))
	} else {
		outResponse.body_ptr = nil
		outResponse.body_len = 0
	}
	outResponse.error_code = C.int32_t(ech.ErrOK)
	outResponse.error_message = nil
}

//export chogumi_ech_go_cancel
func chogumi_ech_go_cancel(handle C.uint64_t, requestID C.uint64_t) {
	globalRegistry.Cancel(uint64(handle), uint64(requestID))
}

//export chogumi_ech_go_reset_network
func chogumi_ech_go_reset_network(handle C.uint64_t) {
	globalRegistry.ResetNetwork(uint64(handle))
}

//export chogumi_ech_go_destroy
func chogumi_ech_go_destroy(handle C.uint64_t) {
	globalRegistry.Destroy(uint64(handle))
}

func writeErrorResponse(out *C.ChogumiECHResponse, code ech.ErrorCode, msg string) {
	out.status_code = 0
	out.headers_json = nil
	out.body_ptr = nil
	out.body_len = 0
	out.error_code = C.int32_t(code)
	if msg == "" {
		msg = "unknown error"
	}
	out.error_message = C.CString(msg)
}
