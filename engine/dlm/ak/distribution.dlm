module ak.distribution
import ak.install_os
import ak.archive
import ak.assets
import ak.project
import ak.script_host

native {
    record AkInstalledFile repr(C) { name: Buffer<U8>; size: U64; hash: U64; }
    record AkDistribution repr(C) {
        project: AkProject; windows: Bool; scripted: Bool;
        files: Buffer<AkInstalledFile>; valid: Bool;
    }

    fn ak_dist_leaf(name: Slice<U8>) -> Bool {
        if len(name) > 240 || !ak_project_safe(name) || ak_settings_parent(name) != 0 { return false; }
        let mut i: USize = 0;
        while i < len(name) && name[i] != 46 { i = i+1; }
        while i > 0 && name[i-1] == 32 { i = i-1; }
        let part: Slice<U8> = slice(&name,0,i);
        if i == 0 || ak_settings_folded(part,utf8_bytes("con")) || ak_settings_folded(part,utf8_bytes("nul")) ||
            ak_settings_folded(part,utf8_bytes("aux")) || ak_settings_folded(part,utf8_bytes("prn")) ||
            ak_settings_folded(part,utf8_bytes("conin$")) || ak_settings_folded(part,utf8_bytes("conout$")) { return false; }
        if i == 4 && name[3] >= 48 && name[3] <= 57 {
            let prefix: Slice<U8> = slice(&name,0,3);
            if ak_settings_folded(prefix,utf8_bytes("com")) || ak_settings_folded(prefix,utf8_bytes("lpt")) { return false; }
        }
        return !ak_settings_folded(name,utf8_bytes("game.akgame"));
    }

    fn ak_dist_executable(title: Slice<U8>, windows: Bool) -> Buffer<U8> {
        let mut file: Buffer<U8> = ak_text_copy(title);
        if windows { ak_text_append(&mut file,utf8_bytes(".exe")); }
        return move file;
    }

    fn ak_dist_script(source: Slice<U8>, manifest: &Buffer<U8>, windows: Bool) -> Buffer<U8> {
        if ak_script_revision(manifest) == 0 { return buffer<U8>(0); }
        let mut file: Buffer<U8> = ak_text_copy(source);
        push(&mut file,U8(46));
        for i in 8..24 {
            let b: U8 = manifest[i];
            if !(b >= 48 && b <= 57) && !(b >= 97 && b <= 102) { return buffer<U8>(0); }
            push(&mut file,b);
        }
        if windows { ak_text_append(&mut file,utf8_bytes(".dll")); }
        else { ak_text_append(&mut file,utf8_bytes(".so")); }
        return move file;
    }

    fn ak_dist_index(d: &AkDistribution, name: Slice<U8>) -> USize {
        let guid: AkAssetGuid = ak_asset_guid(name);
        for i in 0..len(&d.files) {
            let p: &Buffer<U8> = &d.files[i].name;
            if ak_asset_same_guid(guid,ak_asset_guid(slice(p,0,len(p)))) { return i; }
        }
        return len(&d.files);
    }

    fn ak_dist_put(a: &mut AkArchive, text: &Buffer<U8>) -> Unit {
        let n: USize = len(text);
        ak_put32(a,cast<U32>(n));
        if !ak_archive_room(a,n) { return; }
        for i in 0..n { a.bytes[a.at+i] = text[i]; }
        a.at = a.at+n;
    }

    fn ak_dist_take(a: &mut AkArchive) -> Buffer<U8> {
        let n: USize = cast<USize>(ak_take32(a));
        if n == 0 || n > 1024 || a.at+n > len(&a.bytes) { a.bad = true; return buffer<U8>(0); }
        a.at = a.at+n;
        return ak_text_copy(slice(&a.bytes,a.at-n,n));
    }

    fn ak_dist_write(root: Slice<U8>, project: &AkProject, d: &AkDistribution) -> I32 {
        let mut a: AkArchive = ak_archive_new("AKGAME01",0);
        ak_put_flag(&mut a,d.windows); ak_put_flag(&mut a,d.scripted);
        ak_dist_put(&mut a,&project.name);
        ak_put32(&mut a,cast<U32>(project.start));
        ak_put32(&mut a,cast<U32>(len(&project.levels)));
        for i in 0..len(&project.levels) { ak_dist_put(&mut a,&project.levels[i].path); }
        ak_put32(&mut a,cast<U32>(len(&d.files)));
        for i in 0..len(&d.files) {
            ak_dist_put(&mut a,&d.files[i].name);
            ak_put64(&mut a,d.files[i].size); ak_put64(&mut a,d.files[i].hash);
        }
        let path: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akgame"));
        return ak_archive_write(slice(&path,0,len(&path)),&mut a,"AKGAME01",0);
    }

    fn ak_dist_fsr() -> Utf8 { return "amd_fidelityfx_vk.dll"; }
    fn ak_dist_fsr_license() -> Utf8 { return "AMD-FidelityFX-LICENSE.txt"; }

    // Fixed positions bind the executable, package, optional script pair, then private DLLs.
    // Only the FidelityFX provider can carry its license as an adjacent non-PE file.
    fn ak_dist_read(root: Slice<U8>) -> AkDistribution {
        let mut d: AkDistribution = zero<AkDistribution>();
        let path: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akgame"));
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),2097152);
        if file.status != 0 || !ak_archive_check(&file.bytes,"AKGAME01",0) { return move d; }
        let mut a: AkArchive = AkArchive(move file.bytes,32,false,true);
        d.windows = ak_take_flag(&mut a); d.scripted = ak_take_flag(&mut a);
        d.project.name = ak_dist_take(&mut a);
        if !ak_dist_leaf(slice(&d.project.name,0,len(&d.project.name))) { return move d; }
        let exe: Buffer<U8> = ak_dist_executable(slice(&d.project.name,0,len(&d.project.name)),d.windows);
        d.project.start = cast<USize>(ak_take32(&mut a));
        let levels: USize = cast<USize>(ak_take32(&mut a));
        if levels > 1024 || d.project.start >= levels { return move d; }
        for i in 0..levels {
            let level: Buffer<U8> = ak_dist_take(&mut a);
            if !ak_project_register(&mut d.project,slice(&level,0,len(&level))) { return move d; }
        }
        let count: USize = cast<USize>(ak_take32(&mut a));
        let mut base: USize = 2;
        if d.scripted { base = 4; }
        if count < base || count > 260 || (!d.windows && count != base) { return move d; }
        for i in 0..count {
            let raw: Buffer<U8> = ak_dist_take(&mut a);
            let name: Slice<U8> = slice(&raw,0,len(&raw));
            let size: U64 = ak_take64(&mut a); let hash: U64 = ak_take64(&mut a);
            if a.bad || size == 0 || !ak_dist_leaf(name) || ak_dist_index(&d,name) < i { return move d; }
            if i == 0 && !ak_text_equal(name,slice(&exe,0,len(&exe))) { return move d; }
            if i == 1 && !ak_text_equal(name,utf8_bytes("game.akpak")) { return move d; }
            if i == 2 && d.scripted && (!ak_text_equal(name,utf8_bytes("game.akpak.akdlm")) || size != 25) { return move d; }
            if i >= base && !ak_asset_has_extension(name,utf8_bytes(".dll")) {
                if i == base || !ak_text_equal(name,utf8_bytes(ak_dist_fsr_license())) ||
                    ak_dist_index(&d,utf8_bytes(ak_dist_fsr())) != i-1 { return move d; }
            }
            push(&mut d.files,AkInstalledFile(ak_text_copy(name),size,hash));
        }
        d.valid = !a.bad && a.at == len(&a.bytes);
        return move d;
    }

    fn ak_dist_bad(path: Slice<U8>) -> Bool {
        os_console(utf8_bytes("Missing or corrupt game file "),true);
        os_console(path,true); os_console(utf8_bytes("\n"),true);
        return false;
    }

    fn ak_dist_check(root: Slice<U8>, d: &AkDistribution, full: Bool, report: Bool) -> Bool {
        if !d.valid { return ak_dist_bad(utf8_bytes("game.akgame")); }
        let mut block: Buffer<U8> = buffer<U8>(262144);
        for i in 0..len(&d.files) {
            let item: &AkInstalledFile = &d.files[i];
            let name: Slice<U8> = slice(&item.name,0,len(&item.name));
            let file: Buffer<U8> = ak_asset_join(root,name);
            let path: Slice<U8> = slice(&file,0,len(&file));
            let stat: OsFileSize = os_file_size(path);
            if stat.status != 0 || stat.bytes != item.size { return ak_dist_bad(name); }
            // Normal boot keeps AKPAK streaming. Entry hashes are checked by the reader.
            if full || i >= 2 {
                let digest: AkAssetDigest = ak_asset_digest(path,item.size,&mut block);
                if digest.status != 0 || digest.hash != item.hash { return ak_dist_bad(name); }
            }
            if i == 2 && d.scripted {
                let data_: OsRead = os_file_read(path,25);
                let image: Buffer<U8> = ak_dist_script(name,&data_.bytes,d.windows);
                if data_.status != 0 || !ak_text_equal(slice(&image,0,len(&image)),slice(&d.files[3].name,0,len(&d.files[3].name))) {
                    return ak_dist_bad(name);
                }
            }
            if report { os_console(utf8_bytes("OK "),false); os_console(name,false); os_console(utf8_bytes("\n"),false); }
        }
        if full {
            let package_: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akpak"));
            let pak: AkPak = ak_pak_open(slice(&package_,0,len(&package_)));
            if pak.status != 0 || ak_pak_find(&pak,utf8_bytes("project.aksettings")) >= len(&pak.entries) ||
                ak_pak_find(&pak,utf8_bytes("game.akscene")) >= len(&pak.entries) { return ak_dist_bad(utf8_bytes("game.akpak")); }
            for i in 0..len(&d.project.levels) {
                let level: &Buffer<U8> = &d.project.levels[i].path;
                let logical: Slice<U8> = slice(level,0,len(level));
                if i != d.project.start && ak_pak_find(&pak,logical) >= len(&pak.entries) { return ak_dist_bad(logical); }
            }
        }
        return true;
    }
}
