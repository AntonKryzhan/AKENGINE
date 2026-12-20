module ak.script_library
import ak.script_api
import ak.text
import std.native_library
import std.native_os

native {
    trust "ak.script.v1";
    extern "C" fn ak_script_v1(c: Ptr<AkScriptContext>, size: USize) -> I32 from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn ak_script_v2(c: Ptr<AkScriptContext>, size: USize, world: Ptr<AkScriptWorld>, world_size: USize, request_size: USize) -> I32 from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn ak_script_debug_v1(id: U64, phase: U32, out: Ptr<AkScriptOrigin>, size: USize) -> I32 from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn dlopen(name: Ptr<U8>, mode: I32) -> OpaqueHandle from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn MultiByteToWideChar(page: U32, flags: U32, text: Ptr<U8>, count: I32, dest: Ptr<U16>, cap: I32) -> I32 from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn GetFullPathNameW(name: Ptr<U16>, cap: U32, dest: Ptr<U16>, file: Ptr<U8>) -> U32 from "ak.script.v1" guarantees(NoUnwind);
    extern "C" fn LoadLibraryExW(name: Ptr<U16>, file: OpaqueHandle, flags: U32) -> OpaqueHandle from "ak.script.v1" guarantees(NoUnwind);

    record AkScriptModule repr(C) { library: OsLibrary; run: RawFnPtr; world_api: Bool; debug: RawFnPtr; revision: U64; }

    unsafe fn ak_script_windows(kernel: &OsLibrary, path: &mut Buffer<U8>) -> OpaqueHandle {
        let none: OpaqueHandle = handle(null<U8>());
        let convert: RawFnPtr = os_library_procedure(kernel,utf8_bytes("MultiByteToWideChar"));
        let resolve: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GetFullPathNameW"));
        let open_: RawFnPtr = os_library_procedure(kernel,utf8_bytes("LoadLibraryExW"));
        if convert == zero<RawFnPtr>() || resolve == zero<RawFnPtr>() || open_ == zero<RawFnPtr>() { return none; }
        let mut wide: Buffer<U16> = buffer<U16>(32768);
        let mut full: Buffer<U16> = buffer<U16>(32768);
        let n: I32 = cast<I32>(len(&*path));
        if call_trusted(MultiByteToWideChar,convert,65001,8,data(path),n,data(&mut wide),32767) <= 0 { return none; }
        let count: U32 = call_trusted(GetFullPathNameW,resolve,data(&mut wide),32768,data(&mut full),null<U8>());
        if count == 0 || count >= 32768 { return none; }
        return call_trusted(LoadLibraryExW,open_,data(&mut full),none,0x900);
    }

    // The operator supplies the manifest explicitly. A scene can only name a component.
    unsafe fn ak_script_load(path: Slice<U8>, token: Slice<U8>) -> OsLibrary {
        let mut none: OpaqueHandle = handle(null<U8>());
        if len(path) == 0 || len(path) > 32000 || len(token) != 16 { return OsLibrary(resource(none)); }
        for i in 0..len(path) { if path[i] == 0 { return OsLibrary(resource(none)); } }
        for i in 0..16 {
            let b: U8 = token[i];
            if !(b >= 48 && b <= 57) && !(b >= 97 && b <= 102) { return OsLibrary(resource(none)); }
        }
        let windows: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
        let mut file: Buffer<U8> = buffer<U8>(0);
        if !os_library_is_open(&windows) && path[0] != 47 { ak_text_append(&mut file,utf8_bytes("./")); }
        ak_text_append(&mut file,path); push(&mut file,U8(46)); ak_text_append(&mut file,token);
        if os_library_is_open(&windows) {
            ak_text_append(&mut file,utf8_bytes(".dll"));
            none = ak_script_windows(&windows,&mut file);
        } else {
            ak_text_append(&mut file,utf8_bytes(".so")); push(&mut file,U8(0));
            let mut system_: OsLibrary = os_open_system_library(utf8_bytes("libdl.so.2"));
            if !os_library_is_open(&system_) { system_ = os_open_system_library(utf8_bytes("libc.so.6")); }
            let proc_: RawFnPtr = os_library_procedure(&system_,utf8_bytes("dlopen"));
            if proc_ != zero<RawFnPtr>() { none = call_trusted(dlopen,proc_,data(&mut file),2); }
        }
        return OsLibrary(resource(none));
    }

    fn ak_script_origin(image: &AkScriptModule, id: U64, phase: U32) -> AkScriptOrigin {
        let mut out: AkScriptOrigin = zero<AkScriptOrigin>();
        if image.debug != zero<RawFnPtr>() {
            unsafe {
                let code: I32 = call_trusted(ak_script_debug_v1,image.debug,id,phase,as_raw(borrowed_ptr(&mut out)),size_of<AkScriptOrigin>());
                if code != 1 || out.length > 160 { return zero<AkScriptOrigin>(); }
            }
        }
        return out;
    }

    fn ak_script_call(run: RawFnPtr, c: &mut AkScriptContext) -> I32 {
        if run == zero<RawFnPtr>() { return -1; }
        unsafe {
            let result: I32 = call_trusted(ak_script_v1,run,as_raw(borrowed_ptr(c)),size_of<AkScriptContext>());
            if result != 1 { if result == 0 { return -2; } return result; }
        }
        return c.output.fault;
    }
}
