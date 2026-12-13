module ak.editor.publish_fs
import ak.distribution

native {
    trust "ak.publish";
    extern "C" fn CreateDirectoryW(path: Ptr<U16>, attrs: OpaqueHandle) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn GetFileAttributesW(path: Ptr<U16>) -> U32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn MoveFileExW(path: Ptr<U16>, dest: Ptr<U16>, flags: U32) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn DeleteFileW(path: Ptr<U16>) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn RemoveDirectoryW(path: Ptr<U16>) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn mkdir(path: Ptr<U8>, mode: U32) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn chmod(path: Ptr<U8>, mode: U32) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn renameat2(oldfd: I32, path: Ptr<U8>, newfd: I32, dest: Ptr<U8>, flags: U32) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn unlink(path: Ptr<U8>) -> I32 from "ak.publish" guarantees(NoUnwind);
    extern "C" fn rmdir(path: Ptr<U8>) -> I32 from "ak.publish" guarantees(NoUnwind);

    // Create exclusively. Never replace a directory which appeared during a build.
    fn ak_publish_mkdir(path: Slice<U8>) -> Bool {
        unsafe {
            if os_path_separator(U8(92)) {
                let k: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
                let mut dir: Buffer<U16> = ak_install_wide(&k,path);
                let make: RawFnPtr = os_library_procedure(&k,utf8_bytes("CreateDirectoryW"));
                return len(&dir) != 0 && make != zero<RawFnPtr>() && call_trusted(CreateDirectoryW,make,data(&mut dir),handle(null<U8>())) != 0;
            }
            let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
            let proc_: RawFnPtr = os_library_procedure(&libc,utf8_bytes("mkdir"));
            let mut file: Buffer<U8> = ak_install_z(path);
            return proc_ != zero<RawFnPtr>() && call_trusted(mkdir,proc_,data(&mut file),493) == 0;
        }
    }

    fn ak_publish_executable(path: Slice<U8>) -> Bool {
        if os_path_separator(U8(92)) { return true; }
        unsafe {
            let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
            let proc_: RawFnPtr = os_library_procedure(&libc,utf8_bytes("chmod"));
            let mut file: Buffer<U8> = ak_install_z(path);
            return proc_ != zero<RawFnPtr>() && call_trusted(chmod,proc_,data(&mut file),493) == 0;
        }
    }

    fn ak_publish_plain(path: Slice<U8>) -> Bool {
        unsafe {
            if os_path_separator(U8(92)) {
                let k: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
                let mut dir: Buffer<U16> = ak_install_wide(&k,path);
                let attr: RawFnPtr = os_library_procedure(&k,utf8_bytes("GetFileAttributesW"));
                if len(&dir) == 0 || attr == zero<RawFnPtr>() { return false; }
                let bits_: U32 = call_trusted(GetFileAttributesW,attr,data(&mut dir));
                return (bits_ & U32(0x410)) == 16;
            }
            let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
            let link: RawFnPtr = os_library_procedure(&libc,utf8_bytes("readlink"));
            let mut file: Buffer<U8> = ak_install_z(path);
            let mut b: Buffer<U8> = buffer<U8>(1);
            return link != zero<RawFnPtr>() && call_trusted(readlink,link,data(&mut file),data(&mut b),1) < 0;
        }
    }

    fn ak_publish_move(path: Slice<U8>, dest: Slice<U8>) -> Bool {
        unsafe {
            if os_path_separator(U8(92)) {
                let k: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
                let mut src: Buffer<U16> = ak_install_wide(&k,path);
                let mut dst: Buffer<U16> = ak_install_wide(&k,dest);
                let move_: RawFnPtr = os_library_procedure(&k,utf8_bytes("MoveFileExW"));
                return len(&src) != 0 && len(&dst) != 0 && move_ != zero<RawFnPtr>() &&
                    call_trusted(MoveFileExW,move_,data(&mut src),data(&mut dst),8) != 0;
            }
            let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
            let proc_: RawFnPtr = os_library_procedure(&libc,utf8_bytes("renameat2"));
            let mut a: Buffer<U8> = ak_install_z(path);
            let mut b: Buffer<U8> = ak_install_z(dest);
            return proc_ != zero<RawFnPtr>() && call_trusted(renameat2,proc_,-100,data(&mut a),-100,data(&mut b),1) == 0;
        }
    }

    fn ak_publish_remove(path: Slice<U8>, folder: Bool) -> Bool {
        unsafe {
            if os_path_separator(U8(92)) {
                let k: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
                let mut name: Buffer<U16> = ak_install_wide(&k,path);
                if len(&name) == 0 { return false; }
                if folder {
                    let dir: RawFnPtr = os_library_procedure(&k,utf8_bytes("RemoveDirectoryW"));
                    return dir != zero<RawFnPtr>() && call_trusted(RemoveDirectoryW,dir,data(&mut name)) != 0;
                }
                let del: RawFnPtr = os_library_procedure(&k,utf8_bytes("DeleteFileW"));
                return del != zero<RawFnPtr>() && call_trusted(DeleteFileW,del,data(&mut name)) != 0;
            }
            let libc: OsLibrary = os_open_system_library(utf8_bytes("libc.so.6"));
            let mut file: Buffer<U8> = ak_install_z(path);
            if folder {
                let proc_: RawFnPtr = os_library_procedure(&libc,utf8_bytes("rmdir"));
                return proc_ != zero<RawFnPtr>() && call_trusted(rmdir,proc_,data(&mut file)) == 0;
            }
            let erase: RawFnPtr = os_library_procedure(&libc,utf8_bytes("unlink"));
            return erase != zero<RawFnPtr>() && call_trusted(unlink,erase,data(&mut file)) == 0;
        }
    }

    fn ak_publish_cleanup(root: Slice<U8>, d: &AkDistribution) -> Unit {
        if !ak_publish_plain(root) { return; }
        for i in 0..len(&d.files) {
            let name: &Buffer<U8> = &d.files[i].name;
            let file: Buffer<U8> = ak_asset_join(root,slice(name,0,len(name)));
            ak_publish_remove(slice(&file,0,len(&file)),false);
        }
        if len(&d.files) != 0 {
            let manifest: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akgame"));
            ak_publish_remove(slice(&manifest,0,len(&manifest)),false);
        }
        if !ak_publish_remove(root,true) {
            os_console(utf8_bytes("Retained build directory "),true); os_console(root,true); os_console(utf8_bytes("\n"),true);
        }
    }

    fn ak_publish_existing(root: Slice<U8>, old: &mut AkDistribution, title: Slice<U8>, windows: Bool, verify: Bool) -> I32 {
        let mut dir: OsDirectory = os_open_directory(root);
        if dir.status == 2 || dir.status == 3 { return 0; }
        if dir.status != 0 || !ak_publish_plain(root) { return -1; }
        let mut name: Buffer<U8> = buffer<U8>(4096);
        let mut count: USize = 0;
        while true {
            let item: OsDirectoryEntry = os_directory_next(&mut dir,&mut name);
            if item.status != 0 { return -1; }
            if item.kind == 0 { break; }
            if item.kind != 1 { return -1; }
            if count == 0 {
                *old = ak_dist_read(root);
                if !old.valid || old.windows != windows || !ak_text_equal(slice(&old.project.name,0,len(&old.project.name)),title) { return -1; }
            }
            let leaf: Slice<U8> = slice(&name,0,item.count);
            if !ak_text_equal(leaf,utf8_bytes("game.akgame")) && ak_dist_index(&*old,leaf) >= len(&old.files) { return -1; }
            count = count+1;
        }
        if count == 0 { return 1; }
        if count != len(&old.files)+1 || (verify && !ak_dist_check(root,&*old,true,false)) { return -1; }
        return 2;
    }
}
