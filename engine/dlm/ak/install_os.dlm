module ak.install_os
import ak.script_library
import ak.asset_path

native {
    trust "ak.install";
    extern "C" fn GetModuleFileNameW(image: OpaqueHandle, name: Ptr<U16>, cap: U32) -> U32 from "ak.install" guarantees(NoUnwind);
    extern "C" fn GetEnvironmentVariableW(name: Ptr<U16>, value: Ptr<U16>, cap: U32) -> U32 from "ak.install" guarantees(NoUnwind);
    extern "C" fn WideCharToMultiByte(page: U32, flags: U32, source: Ptr<U16>, count: I32, dest: Ptr<U8>, cap: I32, fallback: Ptr<U8>, used: Ptr<U8>) -> I32 from "ak.install" guarantees(NoUnwind);
    extern "C" fn SetWindowTextW(window: USize, name: Ptr<U16>) -> I32 from "ak.install" guarantees(NoUnwind);
    extern "C" fn readlink(path: Ptr<U8>, dest: Ptr<U8>, cap: USize) -> I64 from "ak.install" guarantees(NoUnwind);
    extern "C" fn getenv(name: Ptr<U8>) -> Ptr<U8> from "ak.install" guarantees(NoUnwind);
    extern "C" fn strnlen(name: Ptr<U8>, cap: USize) -> USize from "ak.install" guarantees(NoUnwind);
    extern "C" fn memcpy(dest: Ptr<U8>, source: Ptr<U8>, count: USize) -> Ptr<U8> from "ak.install" guarantees(NoUnwind);

    fn ak_install_z(text: Slice<U8>) -> Buffer<U8> {
        let mut out: Buffer<U8> = ak_text_copy(text);
        push(&mut out,U8(0));
        return move out;
    }

    unsafe fn ak_install_wide(kernel: &OsLibrary, text: Slice<U8>) -> Buffer<U16> {
        if len(text) == 0 || len(text) > 32767 { return buffer<U16>(0); }
        let proc_: RawFnPtr = os_library_procedure(kernel,utf8_bytes("MultiByteToWideChar"));
        if proc_ == zero<RawFnPtr>() { return buffer<U16>(0); }
        let mut out: Buffer<U16> = buffer<U16>(len(text)+1);
        let count: I32 = cast<I32>(len(text));
        let n: I32 = call_trusted(MultiByteToWideChar,proc_,65001,8,data(text),count,data(&mut out),count);
        if n <= 0 { return buffer<U16>(0); }
        resize(&mut out,cast<USize>(n)+1);
        return move out;
    }

    fn ak_install_title(hwnd: USize, text: Slice<U8>) -> Unit {
        if hwnd == 0 || len(text) == 0 { return; }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let gui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
            let mut title: Buffer<U16> = ak_install_wide(&kernel,text);
            let proc_: RawFnPtr = os_library_procedure(&gui,utf8_bytes("SetWindowTextW"));
            if len(&title) != 0 && proc_ != zero<RawFnPtr>() {
                call_trusted(SetWindowTextW,proc_,hwnd,data(&mut title));
            }
        }
    }

    // Empty key resolves the loaded image, independent of argv[0] and the working directory.
    unsafe fn ak_install_value(key: Slice<U8>) -> Buffer<U8> {
        if os_path_separator(U8(92)) {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let mut wide: Buffer<U16> = buffer<U16>(32768);
            let mut count: U32 = 0;
            if len(key) == 0 {
                let image: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("GetModuleFileNameW"));
                if image == zero<RawFnPtr>() { return buffer<U8>(0); }
                count = call_trusted(GetModuleFileNameW,image,handle(null<U8>()),data(&mut wide),32768);
            } else {
                let env: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("GetEnvironmentVariableW"));
                let mut name: Buffer<U16> = ak_install_wide(&kernel,key);
                if env == zero<RawFnPtr>() || len(&name) == 0 { return buffer<U8>(0); }
                count = call_trusted(GetEnvironmentVariableW,env,data(&mut name),data(&mut wide),32768);
            }
            if count == 0 || count >= 32768 { return buffer<U8>(0); }
            let convert: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("WideCharToMultiByte"));
            if convert == zero<RawFnPtr>() { return buffer<U8>(0); }
            let mut out: Buffer<U8> = buffer<U8>(cast<USize>(count)*3);
            let size: I32 = cast<I32>(len(&out));
            let n: I32 = call_trusted(WideCharToMultiByte,convert,65001,128,data(&mut wide),cast<I32>(count),data(&mut out),size,null<U8>(),null<U8>());
            if n <= 0 { return buffer<U8>(0); }
            resize(&mut out,cast<USize>(n));
            for i in 0..len(&out) { if out[i] == 92 { out[i] = 47; } }
            return move out;
        }
        let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
        if len(key) == 0 {
            let link: RawFnPtr = os_library_procedure(&libc,utf8_bytes("readlink"));
            if link == zero<RawFnPtr>() { return buffer<U8>(0); }
            let mut file: Buffer<U8> = ak_install_z(utf8_bytes("/proc/self/exe"));
            let mut path: Buffer<U8> = buffer<U8>(32768);
            let length: I64 = call_trusted(readlink,link,data(&mut file),data(&mut path),32768);
            if length <= 0 || length >= 32768 { return buffer<U8>(0); }
            resize(&mut path,cast<USize>(length));
            return move path;
        }
        let get: RawFnPtr = os_library_procedure(&libc,utf8_bytes("getenv"));
        let measure: RawFnPtr = os_library_procedure(&libc,utf8_bytes("strnlen"));
        let copy_: RawFnPtr = os_library_procedure(&libc,utf8_bytes("memcpy"));
        if get == zero<RawFnPtr>() || measure == zero<RawFnPtr>() || copy_ == zero<RawFnPtr>() { return buffer<U8>(0); }
        let mut tag: Buffer<U8> = ak_install_z(key);
        let value: Ptr<U8> = call_trusted(getenv,get,data(&mut tag));
        if value == null<U8>() { return buffer<U8>(0); }
        let bytes: USize = call_trusted(strnlen,measure,value,32768);
        if bytes == 0 || bytes >= 32768 { return buffer<U8>(0); }
        let mut result: Buffer<U8> = buffer<U8>(bytes);
        call_trusted(memcpy,copy_,data(&mut result),value,bytes);
        return move result;
    }

    fn ak_install_image() -> Buffer<U8> {
        unsafe { return ak_install_value(utf8_bytes("")); }
    }

    fn ak_install_user(root: Slice<U8>, title: Slice<U8>, portable: Bool) -> Buffer<U8> {
        let mut base: Buffer<U8> = buffer<U8>(0);
        if !portable {
            unsafe {
                if os_path_separator(U8(92)) { base = ak_install_value(utf8_bytes("LOCALAPPDATA")); }
                else {
                    base = ak_install_value(utf8_bytes("XDG_DATA_HOME"));
                    if len(&base) == 0 || base[0] != 47 {
                        base = ak_install_value(utf8_bytes("HOME"));
                        if len(&base) > 0 && base[0] == 47 { ak_text_append(&mut base,utf8_bytes("/.local/share")); }
                        else { base = buffer<U8>(0); }
                    }
                }
            }
        }
        if len(&base) == 0 { return ak_asset_join(root,utf8_bytes("UserData")); }
        ak_text_append(&mut base,utf8_bytes("/AKENGINE/"));
        ak_text_append(&mut base,title);
        return move base;
    }
}
