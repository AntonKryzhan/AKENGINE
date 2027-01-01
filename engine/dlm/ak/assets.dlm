module ak.assets
import ak.asset_path

native {
    record AkAsset repr(C) {
        source: Buffer<U8>;
        cooked: Buffer<U8>;
        guid: AkAssetGuid;
        kind: U32;
        bytes: U64;
        stamp: I64;
        hash: U64;
        risk: Bool;
        duplicate: Bool;
    }

    record AkAssetManifest repr(C) {
        records: Buffer<AkAsset>;
        source_order: Buffer<USize>;
        guid_order: Buffer<USize>;
        scanned: USize;
        cookable: USize;
        unknown: USize;
        duplicates: USize;
        risky: USize;
        bytes: U64;
        truncated: Bool;
        error: Buffer<U8>;
        status: I32;
    }

    record AkAssetDigest repr(C) { hash: U64; status: I32; }

    fn ak_asset_extension(path: Slice<U8>) -> Buffer<U8> {
        let mut dot: USize = len(path);
        let mut at: USize = len(path);
        while at > 0 {
            at = at - 1;
            if path[at] == 47 { break; }
            if path[at] == 46 { dot = at; break; }
        }
        if dot == 0 || (dot < len(path) && path[dot - 1] == 47) { dot = len(path); }
        let mut extension: Buffer<U8> = buffer<U8>(len(path) - dot);
        for i in 0..len(&extension) { extension[i] = ak_asset_lower(path[dot + i]); }
        return move extension;
    }

    fn ak_asset_kind_path(path: Slice<U8>) -> U32 {
        let extension: Buffer<U8> = ak_asset_extension(path);
        let ext: Slice<U8> = slice(&extension,0,len(&extension));
        if ak_text_equal(ext,utf8_bytes(".akscene")) { return 1; }
        if ak_text_equal(ext,utf8_bytes(".aksettings")) { return 9; }
        if ak_text_equal(ext,utf8_bytes(".bin")) { return 10; }
        if ak_text_equal(ext,utf8_bytes(".gltf")) || ak_text_equal(ext,utf8_bytes(".glb")) ||
            ak_text_equal(ext,utf8_bytes(".fbx")) || ak_text_equal(ext,utf8_bytes(".treegen")) || ak_text_equal(ext,utf8_bytes(".obj")) { return 2; }
        if ak_text_equal(ext,utf8_bytes(".png")) || ak_text_equal(ext,utf8_bytes(".jpg")) ||
            ak_text_equal(ext,utf8_bytes(".psd")) || ak_text_equal(ext,utf8_bytes(".jpeg")) || ak_text_equal(ext,utf8_bytes(".tga")) ||
            ak_text_equal(ext,utf8_bytes(".bmp")) || ak_text_equal(ext,utf8_bytes(".dds")) ||
            ak_text_equal(ext,utf8_bytes(".ktx")) || ak_text_equal(ext,utf8_bytes(".ktx2")) { return 3; }
        if ak_text_equal(ext,utf8_bytes(".akmat")) || ak_text_equal(ext,utf8_bytes(".mat")) ||
            ak_text_equal(ext,utf8_bytes(".mtl")) { return 4; }
        if ak_text_equal(ext,utf8_bytes(".wav")) || ak_text_equal(ext,utf8_bytes(".ogg")) ||
            ak_text_equal(ext,utf8_bytes(".flac")) || ak_text_equal(ext,utf8_bytes(".mp3")) { return 5; }
        if ak_text_equal(ext,utf8_bytes(".hlsl")) || ak_text_equal(ext,utf8_bytes(".slang")) ||
            ak_text_equal(ext,utf8_bytes(".glsl")) || ak_text_equal(ext,utf8_bytes(".vert")) ||
            ak_text_equal(ext,utf8_bytes(".frag")) || ak_text_equal(ext,utf8_bytes(".comp")) { return 6; }
        if ak_text_equal(ext,utf8_bytes(".lua")) || ak_text_equal(ext,utf8_bytes(".luau")) ||
            ak_text_equal(ext,utf8_bytes(".cs")) { return 7; }
        if ak_text_equal(ext,utf8_bytes(".ttf")) || ak_text_equal(ext,utf8_bytes(".otf")) { return 8; }
        return 0;
    }

    fn ak_asset_kind_name(kind: U32) -> Utf8 {
        if kind == 1 { return "scene"; }
        if kind == 2 { return "mesh"; }
        if kind == 3 { return "texture"; }
        if kind == 4 { return "material"; }
        if kind == 5 { return "audio"; }
        if kind == 6 { return "shader"; }
        if kind == 7 { return "script"; }
        if kind == 8 { return "font"; }
        if kind == 9 { return "settings"; }
        if kind == 10 { return "buffer"; }
        return "unknown";
    }

    fn ak_asset_cooked_extension(kind: U32) -> Utf8 {
        if kind == 1 { return ".akscene.cooked"; }
        if kind == 2 { return ".akmesh"; }
        if kind == 3 { return ".aktex"; }
        if kind == 4 { return ".akmatc"; }
        if kind == 5 { return ".akaudio"; }
        if kind == 6 { return ".akshader"; }
        if kind == 7 { return ".akscript"; }
        if kind == 8 { return ".akfont"; }
        if kind == 9 { return ".aksettings.cooked"; }
        if kind == 10 { return ".akbuffer"; }
        return ".akasset";
    }

    fn ak_asset_cookable(asset: &AkAsset) -> Bool { return asset.kind != 0 && asset.bytes <= U64(536870912); }

    fn ak_asset_package_limit(kind: U32) -> U64 {
        if kind == 1 { return 536870912; }
        return 268435456;
    }

    fn ak_asset_stamp(ns: I64) -> I64 {
        if os_path_separator(U8(92)) { return ns / 100 + I64(116444736000000000); }
        return saturating_sub(ns,I64(6437664000000000000));
    }

    fn ak_asset_digest(path: Slice<U8>, size: U64, buffer_: &mut Buffer<U8>) -> AkAssetDigest {
        let mut reader: OsReader = os_open_reader(path);
        if reader.status != 0 { return AkAssetDigest(0,reader.status); }
        let stat: OsFileSize = os_read_size(&reader);
        if stat.status != 0 { return AkAssetDigest(0,stat.status); }
        if stat.bytes != size { return AkAssetDigest(0,-6); }
        let mut total: U64 = 0;
        let mut hash: U64 = 14695981039346656037;
        while true {
            let step: OsReadStep = os_read_chunk(&mut reader,buffer_);
            if step.status != 0 { return AkAssetDigest(0,step.status); }
            if step.count == 0 { break; }
            let count: U64 = cast<U64>(step.count);
            if count > size - total { return AkAssetDigest(0,-6); }
            total = total + count;
            hash = ak_asset_hash(slice(buffer_,0,step.count),hash);
        }
        if total != size { return AkAssetDigest(0,-6); }
        return AkAssetDigest(hash,0);
    }

    fn ak_asset_scan(manifest: &mut AkAssetManifest, base: Slice<U8>, relative: Slice<U8>, block: &mut Buffer<U8>) -> Unit {
        ak_asset_collect_mode(manifest,base,relative,block,false);
    }

    fn ak_asset_collect_mode(manifest: &mut AkAssetManifest, base: Slice<U8>, relative: Slice<U8>, block: &mut Buffer<U8>, browser: Bool) -> Unit {
        let path: Buffer<U8> = ak_asset_join(base,relative);
        let absolute: Slice<U8> = slice(&path,0,len(&path));
        let mut directory: OsDirectory = os_open_directory(absolute);
        if directory.status != 0 {
            manifest.status = directory.status;
            manifest.error = ak_text_copy(absolute);
            return;
        }
        let mut name: Buffer<U8> = buffer<U8>(4096);
        while true {
            let next: OsDirectoryEntry = os_directory_next(&mut directory,&mut name);
            if next.status != 0 {
                manifest.status = next.status;
                manifest.error = ak_text_copy(absolute);
                return;
            }
            if next.kind == 0 { break; }
            // Keep private editor data out of the 8192 visible asset slots. The
            // compiler still sees the complete inventory, including import settings.
            if browser {
                let leaf: Slice<U8> = slice(&name,0,next.count);
                if next.kind == 2 && (ak_text_equal(leaf,utf8_bytes(".akrefs")) || ak_text_equal(leaf,utf8_bytes(".akcache"))) { continue; }
                if next.kind != 2 {
                    let suffix: Buffer<U8> = ak_asset_extension(leaf);
                    let ext: Slice<U8> = slice(&suffix,0,len(&suffix));
                    if ak_text_equal(ext,utf8_bytes(".akimport")) || ak_text_equal(ext,utf8_bytes(".akgrade")) { continue; }
                }
            }
            let source: Buffer<U8> = ak_asset_join(relative,slice(&name,0,next.count));
            if next.kind == 2 {
                ak_asset_collect_mode(manifest,base,slice(&source,0,len(&source)),block,browser);
                if manifest.status != 0 { return; }
                continue;
            }
            manifest.scanned = manifest.scanned + 1;
            if len(&manifest.records) == 8192 {
                manifest.truncated = true;
                continue;
            }
            let guid: AkAssetGuid = ak_asset_guid(slice(&source,0,len(&source)));
            let kind: U32 = ak_asset_kind_path(slice(&source,0,len(&source)));
            let mut cooked: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/cooked/"));
            ak_asset_write_guid(&mut cooked,guid);
            ak_text_append(&mut cooked,utf8_bytes(ak_asset_cooked_extension(kind)));
            let mut hash: U64 = 0;
            if len(&*block) != 0 && next.bytes <= ak_asset_package_limit(kind) {
                let file: Buffer<U8> = ak_asset_join(base,slice(&source,0,len(&source)));
                let digest: AkAssetDigest = ak_asset_digest(slice(&file,0,len(&file)),next.bytes,block);
                if digest.status != 0 {
                    manifest.status = digest.status;
                    manifest.error = ak_text_copy(slice(&file,0,len(&file)));
                    return;
                }
                hash = digest.hash;
            }
            let risk: Bool = ak_asset_path_risk(slice(&source,0,len(&source)));
            push(&mut manifest.records,AkAsset(move source,move cooked,guid,kind,next.bytes,ak_asset_stamp(next.modified_ns),hash,risk,false));
        }
    }

    fn ak_asset_before(records: &Buffer<AkAsset>, a: USize, b: USize, by_guid: Bool) -> Bool {
        let left: &AkAsset = &records[a];
        let right: &AkAsset = &records[b];
        if by_guid {
            if left.guid.high != right.guid.high { return left.guid.high < right.guid.high; }
            if left.guid.low != right.guid.low { return left.guid.low < right.guid.low; }
        }
        return ak_asset_compare(slice(&left.source,0,len(&left.source)),slice(&right.source,0,len(&right.source))) < 0;
    }

    fn ak_asset_sift(order: &mut Buffer<USize>, records: &Buffer<AkAsset>, index_: USize, end: USize, by_guid: Bool) -> Unit {
        let mut index: USize = index_;
        while index < end / 2 {
            let mut child: USize = 2 * index + 1;
            if child + 1 < end && ak_asset_before(records,order[child],order[child + 1],by_guid) { child = child + 1; }
            if !ak_asset_before(records,order[index],order[child],by_guid) { break; }
            let out: USize = order[index];
            order[index] = order[child];
            order[child] = out;
            index = child;
        }
    }

    fn ak_asset_order(records: &Buffer<AkAsset>, by_guid: Bool) -> Buffer<USize> {
        let count: USize = len(records);
        let mut order: Buffer<USize> = buffer<USize>(count);
        for i in 0..count { order[i] = i; }
        let mut at: USize = count / 2;
        while at > 0 {
            at = at - 1;
            ak_asset_sift(&mut order,records,at,count,by_guid);
        }
        at = count;
        while at > 1 {
            at = at - 1;
            let root: USize = order[0];
            order[0] = order[at];
            order[at] = root;
            ak_asset_sift(&mut order,records,0,at,by_guid);
        }
        return move order;
    }

    fn ak_asset_manifest(base: Slice<U8>) -> AkAssetManifest {
        return ak_asset_inventory(base,true);
    }

    // Browser startup needs names, metadata and GUIDs. Explicit rescan and
    // cooking still use content digests.
    fn ak_asset_inventory(base: Slice<U8>, digest: Bool) -> AkAssetManifest {
        return ak_asset_inventory_mode(base,digest,false);
    }

    fn ak_asset_inventory_mode(base: Slice<U8>, digest: Bool, browser: Bool) -> AkAssetManifest {
        let mut manifest: AkAssetManifest = zero<AkAssetManifest>();
        let mut block: Buffer<U8> = buffer<U8>(0);
        if digest { resize(&mut block,65536); }
        ak_asset_collect_mode(&mut manifest,base,utf8_bytes(""),&mut block,browser);
        if manifest.status != 0 { return move manifest; }
        manifest.source_order = ak_asset_order(&manifest.records,false);
        manifest.guid_order = ak_asset_order(&manifest.records,true);

        for i in 1..len(&manifest.guid_order) {
            let a: USize = manifest.guid_order[i - 1];
            let b: USize = manifest.guid_order[i];
            if ak_asset_same_guid(manifest.records[a].guid,manifest.records[b].guid) {
                manifest.records[a].duplicate = true;
                manifest.records[b].duplicate = true;
            }
        }
        for i in 0..len(&manifest.records) {
            let record_: &AkAsset = &manifest.records[i];
            if record_.kind == 0 { manifest.unknown = manifest.unknown + 1; }
            if record_.duplicate { manifest.duplicates = manifest.duplicates + 1; }
            if record_.risk { manifest.risky = manifest.risky + 1; }
            if ak_asset_cookable(record_) { manifest.cookable = manifest.cookable + 1; }
            manifest.bytes = saturating_add(manifest.bytes,record_.bytes);
        }
        return move manifest;
    }

    fn ak_asset_field(output: &mut Buffer<U8>, key: Slice<U8>, value: U64) -> Unit {
        ak_text_append(output,key);
        ak_text_unsigned(output,value);
    }

    fn ak_asset_paths(output: &mut Buffer<U8>, entry: &AkAsset) -> Unit {
        ak_text_append(output,utf8_bytes(" source="));
        ak_asset_quote(output,slice(&entry.source,0,len(&entry.source)));
        ak_text_append(output,utf8_bytes(" cooked="));
        ak_asset_quote(output,slice(&entry.cooked,0,len(&entry.cooked)));
        push(output,U8(10));
    }

    fn ak_asset_manifest_stats(output: &mut Buffer<U8>, manifest: &AkAssetManifest) -> Unit {
        ak_asset_field(output,utf8_bytes("stats total="),cast<U64>(len(&manifest.records)));
        ak_asset_field(output,utf8_bytes(" cookable="),cast<U64>(manifest.cookable));
        ak_asset_field(output,utf8_bytes(" unknown="),cast<U64>(manifest.unknown));
        ak_asset_field(output,utf8_bytes(" duplicate_guid="),cast<U64>(manifest.duplicates));
        ak_asset_field(output,utf8_bytes(" path_risk="),cast<U64>(manifest.risky));
        ak_asset_field(output,utf8_bytes(" bytes="),manifest.bytes);
        ak_text_append(output,utf8_bytes(" truncated="));
        ak_text_append(output,utf8_bytes(ak_asset_yesno(manifest.truncated)));
        push(output,U8(10));
    }

    fn ak_asset_manifest_text(base: Slice<U8>, manifest: &AkAssetManifest) -> Buffer<U8> {
        let mut output: Buffer<U8> = ak_text_copy(utf8_bytes("AKASSETDB 1\nasset_root "));
        ak_asset_quote(&mut output,base);
        ak_asset_field(&mut output,utf8_bytes("\nrecords "),cast<U64>(len(&manifest.records)));
        push(&mut output,U8(10));
        ak_asset_manifest_stats(&mut output,manifest);

        for i in 0..len(&manifest.source_order) {
            let asset: &AkAsset = &manifest.records[manifest.source_order[i]];
            let kind: Slice<U8> = utf8_bytes(ak_asset_kind_name(asset.kind));
            ak_text_append(&mut output,utf8_bytes("asset "));
            ak_asset_write_guid(&mut output,asset.guid);
            ak_text_append(&mut output,utf8_bytes(" kind="));
            ak_text_append(&mut output,kind);
            if ak_asset_cookable(asset) { ak_text_append(&mut output,utf8_bytes(" status=cookable")); }
            else { ak_text_append(&mut output,utf8_bytes(" status=unsupported")); }
            ak_text_append(&mut output,utf8_bytes(" importer=ak."));
            ak_text_append(&mut output,kind);
            ak_asset_field(&mut output,utf8_bytes(" bytes="),asset.bytes);
            ak_text_append(&mut output,utf8_bytes(" mtime="));
            ak_text_signed(&mut output,asset.stamp);
            ak_text_append(&mut output,utf8_bytes(" hash=0x"));
            ak_asset_hex(&mut output,asset.hash,0);
            ak_text_append(&mut output,utf8_bytes(" duplicate="));
            ak_text_append(&mut output,utf8_bytes(ak_asset_yesno(asset.duplicate)));
            ak_text_append(&mut output,utf8_bytes(" risk="));
            ak_text_append(&mut output,utf8_bytes(ak_asset_yesno(asset.risk)));
            ak_asset_paths(&mut output,asset);
        }
        return move output;
    }
}
