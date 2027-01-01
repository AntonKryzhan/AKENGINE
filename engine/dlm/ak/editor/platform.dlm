module ak.editor.platform
import ak.install_os
import ak.asset_source
import ak.typing

native {
    trust "ak.dialogs";
    record AkFileRequest repr(C) {
        size: U32; owner: USize; instance: USize; filter: Ptr<U16>; custom: Ptr<U16>; capacity: U32; index: U32;
        file: Ptr<U16>; limit: U32; name: Ptr<U16>; name_limit: U32; folder: Ptr<U16>; title: Ptr<U16>;
        flags: U32; offset: U16; extension: U16; suffix: Ptr<U16>; extra: USize; hook: USize;
        template_: Ptr<U16>; reserved: USize; reserved32: U32; flags_ex: U32;
    }
    record AkFileChoice repr(C) { path: Buffer<U8>; error: U32; }
    extern "C" fn GetOpenFileNameW(req: Ptr<AkFileRequest>) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GetSaveFileNameW(req: Ptr<AkFileRequest>) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn CommDlgExtendedError() -> U32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn MessageBoxW(owner: USize, message: Ptr<U16>, title: Ptr<U16>, flags: U32) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn OpenClipboard(owner: USize) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn CloseClipboard() -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn EmptyClipboard() -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GetClipboardData(format: U32) -> USize from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn SetClipboardData(format: U32, memory: USize) -> USize from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GlobalAlloc(flags: U32, size: USize) -> USize from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GlobalFree(memory: USize) -> USize from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GlobalLock(memory: USize) -> Ptr<U16> from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GlobalUnlock(memory: USize) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn GlobalSize(memory: USize) -> USize from "ak.dialogs" guarantees(NoUnwind);

    unsafe fn ak_file_utf8(kernel: &OsLibrary, wide: Ptr<U16>, units: USize) -> Buffer<U8> {
        if units == 0 || units > 262144 { return buffer<U8>(0); }
        let convert: RawFnPtr = os_library_procedure(kernel,utf8_bytes("WideCharToMultiByte"));
        if convert == zero<RawFnPtr>() { return buffer<U8>(0); }
        let mut out: Buffer<U8> = buffer<U8>(units*4);
        let n: I32 = call_trusted(WideCharToMultiByte,convert,65001,128,wide,cast<I32>(units),data(&mut out),cast<I32>(units*4),null<U8>(),null<U8>());
        if n <= 0 { return buffer<U8>(0); }
        resize(&mut out,cast<USize>(n));
        return move out;
    }

    record AkFolderRequest repr(C) {
        owner: USize; root: USize; display: Ptr<U16>; title: Ptr<U16>; flags: U32;
        callback: USize; param: USize; image: I32;
    }
    extern "C" fn SHBrowseForFolderW(req: Ptr<AkFolderRequest>) -> USize from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn SHGetPathFromIDListEx(list: USize, dest: Ptr<U16>, cap: U32, flags: U32) -> I32 from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn CoTaskMemFree(memory: USize) -> Unit from "ak.dialogs" guarantees(NoUnwind);
    extern "C" fn AkFullPathW(name: Ptr<U16>, cap: U32, dest: Ptr<U16>, file: Ptr<U8>) -> U32 from "ak.dialogs" guarantees(NoUnwind);

    fn ak_file_full(path: Slice<U8>) -> Buffer<U8> {
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            if !os_library_is_open(&kernel) { return buffer<U8>(0); }
            let api: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("GetFullPathNameW"));
            if api == zero<RawFnPtr>() { return buffer<U8>(0); }
            let mut wide: Buffer<U16> = ak_install_wide(&kernel,path);
            if len(path) == 0 { wide = ak_install_wide(&kernel,utf8_bytes(".")); }
            if len(&wide) == 0 { return buffer<U8>(0); }
            let mut full: Buffer<U16> = buffer<U16>(32768);
            let n: U32 = call_trusted(AkFullPathW,api,data(&mut wide),32768,data(&mut full),null<U8>());
            if n == 0 || n >= 32768 { return buffer<U8>(0); }
            return ak_file_utf8(&kernel,data(&mut full),cast<USize>(n));
        }
    }

    fn ak_folder_pick(owner: USize, create: Bool) -> AkFileChoice {
        let mut title: Utf8 = "Select a folder inside Assets";
        if create { title = "Choose an empty project folder"; }
        return ak_folder_caption(owner,title);
    }

    fn ak_folder_caption(owner: USize, title: Utf8) -> AkFileChoice {
        let mut result: AkFileChoice = AkFileChoice(buffer<U8>(0),1);
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let shell: OsLibrary = os_open_system_library(utf8_bytes("shell32.dll"));
            let ole: OsLibrary = os_open_system_library(utf8_bytes("ole32.dll"));
            if !os_library_is_open(&kernel) || !os_library_is_open(&shell) || !os_library_is_open(&ole) { return move result; }
            let pick: RawFnPtr = os_library_procedure(&shell,utf8_bytes("SHBrowseForFolderW"));
            let path: RawFnPtr = os_library_procedure(&shell,utf8_bytes("SHGetPathFromIDListEx"));
            let free_: RawFnPtr = os_library_procedure(&ole,utf8_bytes("CoTaskMemFree"));
            if pick == zero<RawFnPtr>() || path == zero<RawFnPtr>() || free_ == zero<RawFnPtr>() { return move result; }
            let mut msg: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes(title));
            let mut display: Buffer<U16> = buffer<U16>(32768);
            let mut req: AkFolderRequest = zero<AkFolderRequest>();
            req.owner = owner; req.flags = 17; req.display = data(&mut display); req.title = data(&mut msg);
            let list: USize = call_trusted(SHBrowseForFolderW,pick,as_raw(borrowed_ptr(&mut req)));
            if list == 0 { result.error = 0; return move result; }
            let ok: I32 = call_trusted(SHGetPathFromIDListEx,path,list,data(&mut display),32768,0);
            call_trusted(CoTaskMemFree,free_,list);
            if ok != 0 {
                let mut n: USize = 0;
                while n < len(&display) && display[n] != 0 { n = n+1; }
                result.path = ak_file_utf8(&kernel,data(&mut display),n);
                if len(&result.path) != 0 { result.error = 0; }
            }
        }
        return move result;
    }

    fn ak_file_confirm(owner: USize, path: Slice<U8>) -> I32 {
        return ak_file_question(owner,path,false);
    }

    fn ak_file_question(owner: USize, path: Slice<U8>, replace: Bool) -> I32 {
        if owner == 0 || !os_path_separator(U8(92)) { return 2; }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let gui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
            if !os_library_is_open(&gui) || !os_library_is_open(&kernel) { return 2; }
            let api: RawFnPtr = os_library_procedure(&gui,utf8_bytes("MessageBoxW"));
            let mut question: Buffer<U8> = ak_text_copy(utf8_bytes("Save changes to this scene?\n\n"));
            if replace { question = ak_text_copy(utf8_bytes("Replace this prefab and its children?\n\n")); }
            ak_text_append(&mut question,path);
            let mut title: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes("AK Engine   /   Unsaved changes"));
            let mut body: Buffer<U16> = ak_install_wide(&kernel,slice(&question,0,len(&question)));
            if api == zero<RawFnPtr>() || len(&title) == 0 || len(&body) == 0 { return 2; }
            return call_trusted(MessageBoxW,api,owner,data(&mut body),data(&mut title),0x33);
        }
    }

    fn ak_file_trust_scripts(owner: USize, path: Slice<U8>) -> Bool {
        if owner == 0 || !os_path_separator(U8(92)) || !ak_asset_has_extension(path,utf8_bytes(".akdlm")) { return false; }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let gui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
            if !os_library_is_open(&gui) || !os_library_is_open(&kernel) { return false; }
            let api: RawFnPtr = os_library_procedure(&gui,utf8_bytes("MessageBoxW"));
            let mut question: Buffer<U8> = ak_text_copy(utf8_bytes("Trust this module for this session?\n\n"));
            ak_text_append(&mut question,path);
            ak_text_append(&mut question,utf8_bytes("\n\nPlay runs native DLL code and reloads updates from this manifest. Only allow modules from a source you trust."));
            let mut title: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes("AK Engine   /   Run scripts"));
            let mut body: Buffer<U16> = ak_install_wide(&kernel,slice(&question,0,len(&question)));
            if api == zero<RawFnPtr>() || len(&title) == 0 || len(&body) == 0 { return false; }
            return call_trusted(MessageBoxW,api,owner,data(&mut body),data(&mut title),0x134) == 6;
        }
    }

    fn ak_file_choose(owner: USize, path: Slice<U8>, save: Bool, graph: Bool) -> AkFileChoice {
        let mut kind: USize = 0;
        if graph { kind = 1; }
        return ak_file_pick(owner,path,save,kind);
    }

    fn ak_file_pick(owner: USize, path: Slice<U8>, save: Bool, kind: USize) -> AkFileChoice {
        let mut result: AkFileChoice = AkFileChoice(buffer<U8>(0),1);
        if owner == 0 || !os_path_separator(U8(92)) || size_of<AkFileRequest>() != 152 { return move result; }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let gui: OsLibrary = os_open_system_library(utf8_bytes("comdlg32.dll"));
            if !os_library_is_open(&gui) || !os_library_is_open(&kernel) { return move result; }
            let mut symbol: Utf8 = "GetOpenFileNameW";
            let mut caption: Utf8 = "Open Scene";
            let mut pattern: Utf8 = "AK Engine Scene (*.akscene)|*.akscene|";
            let mut suffix: Utf8 = "akscene";
            if save { symbol = "GetSaveFileNameW"; caption = "Save Scene As"; }
            if kind == 1 {
                caption = "Open Terrain Graph";
                if save { caption = "Save Terrain Graph"; }
                pattern = "Terrain Graph (*.akgraph, *.asset)|*.akgraph;*.asset|MapMagic 2 (*.asset)|*.asset|";
                if save { pattern = "Terrain Graph (*.akgraph)|*.akgraph|"; }
                suffix = "akgraph";
            } else if kind == 2 {
                caption = "Open TEXGEN recipe";
                if save { caption = "Save TEXGEN recipe"; }
                pattern = "TEXGEN recipe (*.aktex)|*.aktex|"; suffix = "aktex";
            } else if kind == 3 {
                caption = "Bake texture"; pattern = "TGA image (*.tga)|*.tga|"; suffix = "tga";
            } else if kind == 4 {
                caption = "TEXGEN source image"; pattern = "Texture (*.png, *.jpg, *.jpeg, *.bmp, *.tga, *.psd)|*.png;*.jpg;*.jpeg;*.bmp;*.tga;*.psd|"; suffix = "png";
            } else if kind == 6 {
                caption = "Play - Select a trusted script module";
                pattern = "AK Engine module (*.akdlm)|*.akdlm|"; suffix = "akdlm";
            } else if kind == 7 {
                caption = "Instantiate prefab";
                if save { caption = "Save prefab in Assets"; }
                pattern = "Prefab (*.akprefab)|*.akprefab|"; suffix = "akprefab";
            } else if kind == 8 {
                caption = "Export game"; pattern = "AK game package|*.akpak|"; suffix = "akpak";
            } else if kind == 9 {
                caption = "Load color LUT"; pattern = "3D LUT|*.cube|"; suffix = "cube";
            } else if kind == 10 {
                caption = "Select texture"; pattern = "Texture|*.png;*.jpg;*.jpeg;*.tga;*.bmp;*.psd|"; suffix = "png";
            } else if kind == 11 {
                caption = "Select audio clip"; pattern = "Wave audio|*.wav|"; suffix = "wav";
            } else if kind == 12 {
                caption = "Select material"; pattern = "Material|*.akmat;*.mtl;*.png;*.jpg;*.jpeg;*.bmp;*.tga;*.psd|"; suffix = "akmat";
            } else if kind == 13 {
                caption = "Select mesh"; pattern = "Model|*.obj;*.fbx;*.gltf;*.glb;*.treegen|"; suffix = "obj";
            } else if kind == 16 {
                caption = "Register project scene";
                if save { caption = "Create project scene"; }
                pattern = "AK Scene (*.akscene)|*.akscene|"; suffix = "akscene";
            } else if kind == 14 {
                caption = "Open project"; pattern = "AK project|project.akproject|"; suffix = "akproject";
            } else if kind == 17 {
                caption = "Save TreeGen model in Assets";
                pattern = "TreeGen model (*.treegen)|*.treegen|"; suffix = "treegen";
            } else if kind == 19 {
                caption = "Import terrain heightmap"; suffix = "png";
                pattern = "Heightmaps|*.png;*.bmp;*.jpg;*.jpeg;*.tga;*.psd|PNG (*.png)|*.png|";
                if save { caption = "Export terrain heightmap"; pattern = "16-bit grayscale PNG (*.png)|*.png|"; }
            } else if kind == 18 {
                caption = "Select terrain texture";
                pattern = "Terrain textures (Images, TEXGEN)|*.png;*.jpg;*.jpeg;*.tga;*.bmp;*.psd;*.aktex|TEXGEN recipe (*.aktex)|*.aktex|Images|*.png;*.jpg;*.jpeg;*.tga;*.bmp;*.psd|"; suffix = "png";
            } else if kind == 5 {
                caption = "Import into Assets";
                pattern = "Supported assets|*.obj;*.mtl;*.fbx;*.gltf;*.glb;*.treegen;*.png;*.jpg;*.jpeg;*.bmp;*.tga;*.psd;*.aktex;*.wav;*.akmat;*.akprefab;*.akscene;*.dlm|Models (OBJ, FBX, glTF, GLB, TreeGen)|*.obj;*.fbx;*.gltf;*.glb;*.treegen|Wavefront material (*.mtl)|*.mtl|Images (PNG, JPEG, BMP, TGA, PSD composite)|*.png;*.jpg;*.jpeg;*.bmp;*.tga;*.psd|TEXGEN recipe (*.aktex)|*.aktex|Audio (*.wav)|*.wav|All files|*.*|";
            }
            let proc_: RawFnPtr = os_library_procedure(&gui,utf8_bytes(symbol));
            let detail: RawFnPtr = os_library_procedure(&gui,utf8_bytes("CommDlgExtendedError"));
            if proc_ == zero<RawFnPtr>() || detail == zero<RawFnPtr>() { return move result; }
            let mut filter: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes(pattern));
            let mut title: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes(caption));
            let mut ext: Buffer<U16> = ak_install_wide(&kernel,utf8_bytes(suffix));
            if len(&filter) == 0 || len(&title) == 0 || len(&ext) == 0 { return move result; }
            for i in 0..len(&filter) { if filter[i] == 124 { filter[i] = 0; } }
            let mut start: USize = len(path);
            while start > 0 && !os_path_separator(path[start-1]) { start = start-1; }
            let mut dir: Buffer<U16> = ak_install_wide(&kernel,slice(&path,0,start));
            for i in 0..len(&dir) { if dir[i] == 47 { dir[i] = 92; } }
            let mut file: Buffer<U16> = buffer<U16>(32768);
            if save {
                // A remembered common-dialog folder must not redirect a TreeGen edit.
                if kind == 17 { start = 0; }
                let mut name: Buffer<U16> = ak_install_wide(&kernel,slice(&path,start,len(path)-start));
                if kind == 17 {
                    if len(&name) == 0 || len(&name) >= len(&file) { return move result; }
                    for i in 0..len(&name) { if name[i] == 47 { name[i] = 92; } }
                }
                if len(&name) < len(&file) { for i in 0..len(&name) { file[i] = name[i]; } }
            }
            let mut req: AkFileRequest = zero<AkFileRequest>();
            req.size = cast<U32>(size_of<AkFileRequest>()); req.owner = owner;
            req.filter = data(&mut filter); req.index = 1; req.file = data(&mut file); req.limit = 32768;
            req.title = data(&mut title); req.suffix = data(&mut ext);
            if kind == 5 { req.suffix = null<U16>(); }
            if len(&dir) > 0 { req.folder = data(&mut dir); }
            req.flags = 0x88180c;
            let mut ok: I32 = 0;
            if save {
                req.flags = 0x88080e;
                ok = call_trusted(GetSaveFileNameW,proc_,as_raw(borrowed_ptr(&mut req)));
            } else { ok = call_trusted(GetOpenFileNameW,proc_,as_raw(borrowed_ptr(&mut req))); }
            if ok == 0 { result.error = call_trusted(CommDlgExtendedError,detail); return move result; }
            let mut count: USize = 0;
            while count < len(&file) && file[count] != 0 { count = count+1; }
            if count == len(&file) { return move result; }
            result.path = ak_file_utf8(&kernel,data(&mut file),count);
            if len(&result.path) != 0 { result.error = 0; }
        }
        return move result;
    }

    unsafe fn ak_clip_transfer(kernel: &OsLibrary, gui: &OsLibrary, clip: &mut Buffer<U8>, read_: Bool) -> Bool {
        let lock_: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GlobalLock"));
        let unlock: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GlobalUnlock"));
        if lock_ == zero<RawFnPtr>() || unlock == zero<RawFnPtr>() { return false; }
        if read_ {
            let get_: RawFnPtr = os_library_procedure(gui,utf8_bytes("GetClipboardData"));
            let size: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GlobalSize"));
            if get_ == zero<RawFnPtr>() || size == zero<RawFnPtr>() { return false; }
            let block: USize = call_trusted(GetClipboardData,get_,13);
            if block == 0 { return false; }
            let units: USize = call_trusted(GlobalSize,size,block)/2;
            if units == 0 || units > 262145 { return false; }
            let ptr: Ptr<U16> = call_trusted(GlobalLock,lock_,block);
            if ptr == null<U16>() { return false; }
            let wide: ForeignBuffer<U16> = foreign(ptr,units);
            let mut n: USize = 0;
            while n < units && wide[n] != 0 { n = n+1; }
            if n < units { *clip = ak_file_utf8(kernel,ptr,n); }
            call_trusted(GlobalUnlock,unlock,block);
            return n < units && len(&*clip) != 0;
        }
        let alloc: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GlobalAlloc"));
        let release: RawFnPtr = os_library_procedure(kernel,utf8_bytes("GlobalFree"));
        let clear: RawFnPtr = os_library_procedure(gui,utf8_bytes("EmptyClipboard"));
        let set_: RawFnPtr = os_library_procedure(gui,utf8_bytes("SetClipboardData"));
        if alloc == zero<RawFnPtr>() || release == zero<RawFnPtr>() || clear == zero<RawFnPtr>() || set_ == zero<RawFnPtr>() { return false; }
        let text: Buffer<U16> = ak_install_wide(kernel,slice(&*clip,0,len(&*clip)));
        if len(&text) == 0 { return false; }
        let handle_: USize = call_trusted(GlobalAlloc,alloc,2,len(&text)*2);
        if handle_ == 0 { return false; }
        let dest: Ptr<U16> = call_trusted(GlobalLock,lock_,handle_);
        if dest != null<U16>() {
            let mut data_: ForeignBuffer<U16> = foreign(dest,len(&text));
            for i in 0..len(&text) { data_[i] = text[i]; }
            call_trusted(GlobalUnlock,unlock,handle_);
            if call_trusted(EmptyClipboard,clear) != 0 && call_trusted(SetClipboardData,set_,13,handle_) != 0 { return true; }
        }
        call_trusted(GlobalFree,release,handle_);
        return false;
    }

    fn ak_clip_system(owner: USize, clip: &mut Buffer<U8>, read_: Bool) -> Bool {
        if owner == 0 || !os_path_separator(U8(92)) { return false; }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            let gui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
            if !os_library_is_open(&gui) || !os_library_is_open(&kernel) { return false; }
            let open_: RawFnPtr = os_library_procedure(&gui,utf8_bytes("OpenClipboard"));
            let close: RawFnPtr = os_library_procedure(&gui,utf8_bytes("CloseClipboard"));
            if open_ == zero<RawFnPtr>() || close == zero<RawFnPtr>() || call_trusted(OpenClipboard,open_,owner) == 0 { return false; }
            let ok: Bool = ak_clip_transfer(&kernel,&gui,clip,read_);
            call_trusted(CloseClipboard,close);
            return ok;
        }
    }

    fn ak_clip_key(owner: USize, clip: &mut Buffer<U8>, value: &mut Buffer<U8>, caret: &mut AkCaret, key: U64, lines: Bool) -> Bool {
        let mut first: USize = caret.at;
        let mut last: USize = caret.anchor;
        if first > last { first = caret.anchor; last = caret.at; }
        if key == ak_input_ascii("x") || key == ak_input_ascii("c") {
            if first == last { return true; }
            *clip = ak_text_copy(slice(&*value,first,last-first));
            if owner != 0 && !ak_clip_system(owner,clip,false) { return true; }
            if key == ak_input_ascii("x") { ak_text_splice(value,caret,0); }
            return true;
        }
        if key != ak_input_ascii("v") { return false; }
        if owner != 0 && !ak_clip_system(owner,clip,true) { return true; }
        let mut next: Buffer<U8> = ak_text_copy(slice(&*value,0,first));
        for i in 0..len(&*clip) {
            let c: U8 = clip[i];
            if (c >= 32 && c != 127) || (lines && c == 10) { push(&mut next,c); }
        }
        if len(&next) == first { return true; }
        *caret = AkCaret(len(&next),len(&next));
        ak_text_append(&mut next,slice(&*value,last,len(&*value)-last));
        *value = move next;
        return true;
    }
}
