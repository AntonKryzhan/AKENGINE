module ak.editor.pe
import ak.distribution

native {
    record AkPeLayout repr(C) { optional: USize; sections: USize; count: USize; directories: USize; }
    record AkPeImports repr(C) { names: Buffer<AkLevel>; }

    fn ak_pe_system(name: Slice<U8>) -> Bool {
        if len(name) > 11 && (ak_settings_folded(slice(&name,0,11),utf8_bytes("api-ms-win-")) ||
            ak_settings_folded(slice(&name,0,11),utf8_bytes("ext-ms-win-"))) { return true; }
        let libs: Array<Utf8,55> = array<Array<Utf8,55>>(
            "kernel32.dll","kernelbase.dll","ntdll.dll","user32.dll","gdi32.dll","advapi32.dll","shell32.dll",
            "msvcrt.dll","ucrtbase.dll","shlwapi.dll","ole32.dll","oleaut32.dll","combase.dll","comdlg32.dll",
            "comctl32.dll","imm32.dll","version.dll","dwmapi.dll","uxtheme.dll","winmm.dll","dsound.dll",
            "ws2_32.dll","wsock32.dll","winhttp.dll","wininet.dll","dnsapi.dll","iphlpapi.dll","rpcrt4.dll",
            "bcrypt.dll","crypt32.dll","ncrypt.dll","secur32.dll","userenv.dll","normaliz.dll","psapi.dll",
            "opengl32.dll","glu32.dll","dxgi.dll","d3d9.dll","d3d11.dll","d3d12.dll","d3dcompiler_47.dll",
            "dwrite.dll","d2d1.dll","setupapi.dll","hid.dll","cfgmgr32.dll","xinput1_4.dll","xinput9_1_0.dll",
            "wintrust.dll","windowscodecs.dll","avrt.dll","powrprof.dll","shcore.dll","dbghelp.dll");
        for i in 0..len(&libs) { if ak_settings_folded(name,utf8_bytes(libs[i])) { return true; } }
        return false;
    }

    fn ak_pe_import(queue: &mut AkPeImports, name: Slice<U8>) -> Bool {
        if !ak_dist_leaf(name) || !ak_asset_has_extension(name,utf8_bytes(".dll")) { return false; }
        if ak_pe_system(name) { return true; }
        let key: AkAssetGuid = ak_asset_guid(name);
        for i in 0..len(&queue.names) {
            let other: &Buffer<U8> = &queue.names[i].path;
            if ak_asset_same_guid(key,ak_asset_guid(slice(other,0,len(other)))) { return true; }
        }
        if len(&queue.names) >= 256 { return false; }
        push(&mut queue.names,AkLevel(ak_text_copy(name)));
        return true;
    }

    // Only map file-backed bytes. VirtualSize can include a zero-filled tail.
    fn ak_pe_offset(bytes: &Buffer<U8>, layout: AkPeLayout, rva: USize, size: USize) -> USize {
        if rva == 0 { return 0; }
        for i in 0..layout.count {
            let section: USize = layout.sections+i*40;
            let address: USize = cast<USize>(read_le<U32>(bytes,section+12));
            if rva < address { continue; }
            let delta: USize = rva-address;
            let count: USize = cast<USize>(read_le<U32>(bytes,section+16));
            if delta >= count || size > count-delta { continue; }
            let start: USize = cast<USize>(read_le<U32>(bytes,section+20));
            if start == 0 || start+count > len(bytes) { return 0; }
            return start+delta;
        }
        return 0;
    }

    fn ak_pe_string(bytes: &Buffer<U8>, layout: AkPeLayout, rva: USize) -> Buffer<U8> {
        let start: USize = ak_pe_offset(bytes,layout,rva,1);
        if start == 0 { return buffer<U8>(0); }
        for i in 0..241 {
            if start+i >= len(bytes) { break; }
            let b: U8 = bytes[start+i];
            if b == 0 && ak_pe_offset(bytes,layout,rva,i+1) == start { return ak_text_copy(slice(bytes,start,i)); }
            if b < 32 || b > 126 { break; }
        }
        return buffer<U8>(0);
    }

    fn ak_pe_directory(bytes: &Buffer<U8>, layout: AkPeLayout, queue: &mut AkPeImports, delay: Bool) -> Bool {
        let mut slot: USize = 1; let mut stride: USize = 20;
        if delay { slot = 13; stride = 32; }
        if layout.directories <= slot { return true; }
        let pos: USize = layout.optional+112+slot*8;
        let rva: USize = cast<USize>(read_le<U32>(bytes,pos));
        let size: USize = cast<USize>(read_le<U32>(bytes,pos+4));
        if rva == 0 && size == 0 { return true; }
        if size < stride { return false; }
        let mut i: USize = 0;
        while i <= 1024 && (i+1)*stride <= size {
            let at: USize = ak_pe_offset(bytes,layout,rva+i*stride,stride);
            if at == 0 { return false; }
            let mut end: Bool = true;
            for k in 0..stride { if bytes[at+k] != 0 { end = false; break; } }
            if end { return true; }
            let mut name: USize = cast<USize>(read_le<U32>(bytes,at+12));
            if delay {
                if read_le<U32>(bytes,at) != 1 { return false; }
                name = cast<USize>(read_le<U32>(bytes,at+4));
            }
            let text: Buffer<U8> = ak_pe_string(bytes,layout,name);
            if !ak_pe_import(queue,slice(&text,0,len(&text))) { return false; }
            i = i+1;
        }
        return false;
    }

    fn ak_pe_script(bytes: &Buffer<U8>, layout: AkPeLayout) -> Bool {
        if layout.directories == 0 { return false; }
        let rva: USize = cast<USize>(read_le<U32>(bytes,layout.optional+112));
        let start: USize = ak_pe_offset(bytes,layout,rva,40);
        if start == 0 { return false; }
        let count: USize = cast<USize>(read_le<U32>(bytes,start+24));
        if count == 0 || count > 65536 { return false; }
        let table: USize = ak_pe_offset(bytes,layout,cast<USize>(read_le<U32>(bytes,start+32)),count*4);
        if table == 0 { return false; }
        for i in 0..count {
            let item: Buffer<U8> = ak_pe_string(bytes,layout,cast<USize>(read_le<U32>(bytes,table+i*4)));
            if ak_text_equal(slice(&item,0,len(&item)),utf8_bytes("ak_script_v1")) ||
                ak_text_equal(slice(&item,0,len(&item)),utf8_bytes("ak_script_v2")) { return true; }
        }
        return false;
    }

    fn ak_pe_scan(bytes: &Buffer<U8>, dll: Bool, script: Bool, queue: &mut AkPeImports) -> Bool {
        if len(bytes) < 64 || read_le<U16>(bytes,0) != 0x5a4d { return false; }
        let pe: USize = cast<USize>(read_le<U32>(bytes,60));
        if pe < 64 || pe+136 > len(bytes) || read_le<U32>(bytes,pe) != 0x4550 || read_le<U16>(bytes,pe+4) != 0x8664 { return false; }
        let sections: USize = cast<USize>(read_le<U16>(bytes,pe+6));
        let opt: USize = pe+24;
        let size: USize = cast<USize>(read_le<U16>(bytes,pe+20));
        let flags: U16 = read_le<U16>(bytes,pe+22);
        if sections == 0 || sections > 96 || size < 112 || opt+size+sections*40 > len(bytes) ||
            read_le<U16>(bytes,opt) != 0x20b || (flags & U16(2)) == 0 || ((flags & U16(0x2000)) != 0) != dll { return false; }
        let dirs: USize = cast<USize>(read_le<U32>(bytes,opt+108));
        if dirs > (size-112)/8 { return false; }
        let layout: AkPeLayout = AkPeLayout(opt,opt+size,sections,dirs);
        if !dll && ak_pe_offset(bytes,layout,cast<USize>(read_le<U32>(bytes,opt+16)),1) == 0 { return false; }
        return (!script || ak_pe_script(bytes,layout)) && ak_pe_directory(bytes,layout,queue,false) &&
            ak_pe_directory(bytes,layout,queue,true);
    }

    fn ak_publish_binary(bytes: &Buffer<U8>, windows: Bool, dll: Bool, script: Bool, queue: &mut AkPeImports) -> Bool {
        if windows {
            if !ak_pe_scan(bytes,dll,script,queue) { return false; }
        } else {
            if len(bytes) < 64 || read_le<U32>(bytes,0) != 0x464c457f || bytes[4] != 2 || bytes[5] != 1 ||
                read_le<U16>(bytes,18) != 62 || (read_le<U16>(bytes,16) != 3 && (dll || read_le<U16>(bytes,16) != 2)) { return false; }
        }
        if dll { return true; }
        let tag: Slice<U8> = utf8_bytes("AKENGINE_PLAYER_ABI_1");
        for i in 0..len(bytes)-len(tag) {
            if bytes[i] == 65 && bytes[i+len(tag)] == 10 && ak_text_equal(slice(bytes,i,len(tag)),tag) { return true; }
        }
        return false;
    }
}
