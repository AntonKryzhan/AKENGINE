module ak.asset_source
import ak.pak

native {
    record AkAssetSource repr(C) { root: Buffer<U8>; packages: Buffer<AkPak>; package_path: Buffer<U8>; }

    fn ak_asset_source_open(root: Slice<U8>, package_: Slice<U8>) -> AkAssetSource {
        let mut source: AkAssetSource = zero<AkAssetSource>();
        source.root = ak_text_copy(root);
        if len(package_) != 0 {
            source.package_path = ak_text_copy(package_);
            push(&mut source.packages,ak_pak_open(package_));
        }
        return move source;
    }

    fn ak_asset_reference(owner: Slice<U8>, reference: Slice<U8>) -> Buffer<U8> {
        let mut start: USize = 0;
        let mut relative: Bool = true;
        if len(reference) > 6 && ak_text_equal(slice(&reference,0,6),utf8_bytes("asset:")) {
            start = 6;
            relative = false;
        }
        if start == len(reference) || reference[start] == 47 || reference[start] == 92 {
            return buffer<U8>(0);
        }
        let mut path: Buffer<U8> = buffer<U8>(0);
        if relative {
            let mut end: USize = 0;
            for i in 0..len(owner) { if owner[i] == 47 { end = i + 1; } }
            ak_text_append(&mut path,slice(&owner,0,end));
        }
        for i in start..len(reference) {
            let mut byte: U8 = reference[i];
            if byte == 0 || byte == 58 { return buffer<U8>(0); }
            if byte == 92 { byte = 47; }
            push(&mut path,byte);
        }
        let normalized: Buffer<U8> = ak_asset_root(slice(&path,0,len(&path)));
        if !ak_asset_logical_path(slice(&normalized,0,len(&normalized))) { return buffer<U8>(0); }
        return move normalized;
    }

    // Foreign drive and UNC paths in authoring exports are metadata, never filesystem authority.
    fn ak_model_reference(owner: Slice<U8>, ref_: Slice<U8>) -> Buffer<U8> {
        if len(ref_) != 0 && (ref_[0] == 47 || ref_[0] == 92 || (len(ref_) > 1 && ref_[1] == 58)) {
            let mut start: USize = 0;
            for i in 0..len(ref_) { if ref_[i] == 47 || ref_[i] == 92 { start = i+1; } }
            return ak_asset_reference(owner,slice(&ref_,start,len(ref_)-start));
        }
        return ak_asset_reference(owner,ref_);
    }

    fn ak_asset_has_extension(path: Slice<U8>, extension: Slice<U8>) -> Bool {
        if len(extension) > len(path) { return false; }
        let start: USize = len(path) - len(extension);
        for i in 0..len(extension) {
            if ak_asset_lower(path[start + i]) != extension[i] { return false; }
        }
        return true;
    }

    fn ak_composite_path(path: Slice<U8>) -> Bool {
        return ak_asset_has_extension(path,utf8_bytes(".jpg")) || ak_asset_has_extension(path,utf8_bytes(".jpeg")) ||
            ak_asset_has_extension(path,utf8_bytes(".psd"));
    }

    fn ak_asset_source_read(source: &mut AkAssetSource, path: Slice<U8>, limit: USize) -> OsRead {
        if !ak_asset_logical_path(path) { return OsRead(buffer<U8>(0),-14); }
        if len(&source.packages) != 0 {
            let index: USize = ak_pak_find(&source.packages[0],path);
            if source.packages[0].status != 0 || index < len(&source.packages[0].entries) || len(&source.root) == 0 {
                return ak_pak_read(&mut source.packages[0],index,limit);
            }
        }
        let physical: Buffer<U8> = ak_asset_join(slice(&source.root,0,len(&source.root)),path);
        return os_file_read(slice(&physical,0,len(&physical)),limit);
    }
}
