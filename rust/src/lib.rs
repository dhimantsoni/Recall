// Recall: C FFI over Anki's Rust backend.
// License: GNU AGPL, version 3 or later (same as Anki).
//
// The Swift side talks to Anki exactly like Anki's Python and Android
// frontends do: protobuf-encoded requests dispatched by (service, method)
// index. Results come back as a heap buffer the caller must free.

use std::panic::catch_unwind;
use std::panic::AssertUnwindSafe;
use std::ptr;
use std::slice;

use anki::backend::init_backend;
use anki::backend::Backend;

/// Byte buffer handed across the FFI boundary. Free with `recall_buffer_free`.
#[repr(C)]
pub struct RecallBuffer {
    pub data: *mut u8,
    pub len: usize,
}

impl RecallBuffer {
    fn from_vec(v: Vec<u8>) -> Self {
        let mut boxed = v.into_boxed_slice();
        let buf = RecallBuffer {
            data: boxed.as_mut_ptr(),
            len: boxed.len(),
        };
        std::mem::forget(boxed);
        buf
    }
}

unsafe fn input_slice<'a>(data: *const u8, len: usize) -> &'a [u8] {
    if data.is_null() || len == 0 {
        &[]
    } else {
        slice::from_raw_parts(data, len)
    }
}

/// Creates a backend from an encoded `anki.backend.BackendInit`.
/// Returns null on failure and writes a UTF-8 message to `err_out`.
#[no_mangle]
pub unsafe extern "C" fn recall_backend_open(
    init: *const u8,
    init_len: usize,
    err_out: *mut RecallBuffer,
) -> *mut Backend {
    let bytes = input_slice(init, init_len);
    let result = catch_unwind(|| init_backend(bytes));
    let err = match result {
        Ok(Ok(backend)) => return Box::into_raw(Box::new(backend)),
        Ok(Err(msg)) => msg,
        Err(_) => "panic while opening backend".to_string(),
    };
    if !err_out.is_null() {
        *err_out = RecallBuffer::from_vec(err.into_bytes());
    }
    ptr::null_mut()
}

#[no_mangle]
pub unsafe extern "C" fn recall_backend_close(backend: *mut Backend) {
    if !backend.is_null() {
        drop(Box::from_raw(backend));
    }
}

/// Runs one backend method. Returns 0 on success (output holds the encoded
/// response), 1 on a backend error (output holds an encoded
/// `anki.backend.BackendError`), 2 on a panic (output holds a UTF-8 message).
#[no_mangle]
pub unsafe extern "C" fn recall_backend_command(
    backend: *const Backend,
    service: u32,
    method: u32,
    input: *const u8,
    input_len: usize,
    output: *mut RecallBuffer,
) -> i32 {
    if backend.is_null() || output.is_null() {
        return 2;
    }
    let backend = &*backend;
    let bytes = input_slice(input, input_len);
    let result = catch_unwind(AssertUnwindSafe(|| {
        backend.run_service_method(service, method, bytes)
    }));
    match result {
        Ok(Ok(out)) => {
            *output = RecallBuffer::from_vec(out);
            0
        }
        Ok(Err(err)) => {
            *output = RecallBuffer::from_vec(err);
            1
        }
        Err(_) => {
            *output = RecallBuffer::from_vec(b"panic in backend method".to_vec());
            2
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn recall_buffer_free(buf: RecallBuffer) {
    if !buf.data.is_null() {
        drop(Box::from_raw(slice::from_raw_parts_mut(buf.data, buf.len)));
    }
}
