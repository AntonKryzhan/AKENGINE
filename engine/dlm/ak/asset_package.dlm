module ak.asset_package
import ak.assets

native {
    record AkPackagePlan repr(C) {
        records: Buffer<USize>;
        payload: U64;
        unsupported: USize;
        too_large: USize;
        risky: USize;
        duplicates: USize;
        truncated: Bool;
    }

    fn ak_package_plan(manifest: &AkAssetManifest) -> AkPackagePlan {
        let mut plan: AkPackagePlan = zero<AkPackagePlan>();
        plan.truncated = manifest.truncated;
        for i in 0..len(&manifest.guid_order) {
            let index: USize = manifest.guid_order[i];
            let asset: &AkAsset = &manifest.records[index];
            if !ak_asset_cookable(asset) {
                plan.unsupported = plan.unsupported + 1;
                continue;
            }
            if asset.bytes > ak_asset_package_limit(asset.kind) {
                plan.too_large = plan.too_large + 1;
                continue;
            }
            push(&mut plan.records,index);
            plan.payload = plan.payload + asset.bytes;
            if asset.risk { plan.risky = plan.risky + 1; }
            if asset.duplicate { plan.duplicates = plan.duplicates + 1; }
        }
        return move plan;
    }

    fn ak_package_stats(output: &mut Buffer<U8>, plan: &AkPackagePlan) -> Unit {
        ak_asset_field(output,utf8_bytes("stats unsupported="),cast<U64>(plan.unsupported));
        ak_text_append(output,utf8_bytes(" missing=0"));
        ak_asset_field(output,utf8_bytes(" too_large="),cast<U64>(plan.too_large));
        ak_asset_field(output,utf8_bytes(" path_risk="),cast<U64>(plan.risky));
        ak_asset_field(output,utf8_bytes(" duplicate_guid="),cast<U64>(plan.duplicates));
        ak_text_append(output,utf8_bytes(" truncated="));
        ak_text_append(output,utf8_bytes(ak_asset_yesno(plan.truncated)));
        push(output,U8(10));
    }

    fn ak_package_toc(manifest: &AkAssetManifest, plan: &AkPackagePlan) -> Buffer<U8> {
        let mut toc: Buffer<U8> = ak_text_copy(utf8_bytes("AKPAK 1\n"));
        ak_asset_field(&mut toc,utf8_bytes("entries "),cast<U64>(len(&plan.records)));
        ak_asset_field(&mut toc,utf8_bytes("\npayload_bytes "),plan.payload);
        push(&mut toc,U8(10));
        ak_package_stats(&mut toc,plan);

        let mut offset: U64 = 0;
        for i in 0..len(&plan.records) {
            let asset: &AkAsset = &manifest.records[plan.records[i]];
            let kind: Slice<U8> = utf8_bytes(ak_asset_kind_name(asset.kind));
            ak_text_append(&mut toc,utf8_bytes("entry "));
            ak_asset_write_guid(&mut toc,asset.guid);
            ak_text_append(&mut toc,utf8_bytes(" kind="));
            ak_text_append(&mut toc,kind);
            if asset.risk { ak_text_append(&mut toc,utf8_bytes(" flags=0x5")); }
            else { ak_text_append(&mut toc,utf8_bytes(" flags=0x1")); }
            ak_asset_field(&mut toc,utf8_bytes(" offset="),offset);
            ak_asset_field(&mut toc,utf8_bytes(" size="),asset.bytes);
            ak_text_append(&mut toc,utf8_bytes(" hash=0x"));
            ak_asset_hex(&mut toc,asset.hash,0);
            ak_text_append(&mut toc,utf8_bytes(" importer=ak."));
            ak_text_append(&mut toc,kind);
            ak_asset_paths(&mut toc,asset);
            offset = offset + asset.bytes;
        }
        ak_text_append(&mut toc,utf8_bytes("ENDTOC\n"));
        return move toc;
    }

    fn ak_package_payload(writer: &mut OsWriter, path: Slice<U8>, asset: &AkAsset, block: &mut Buffer<U8>) -> I32 {
        let mut reader: OsReader = os_open_reader(path);
        if reader.status != 0 { return reader.status; }
        let stat: OsFileSize = os_read_size(&reader);
        if stat.status != 0 { return stat.status; }
        if stat.bytes != asset.bytes { return -6; }

        let mut total: U64 = 0;
        let mut hash: U64 = 14695981039346656037;
        while true {
            let step: OsReadStep = os_read_chunk(&mut reader,block);
            if step.status != 0 { return step.status; }
            if step.count == 0 { break; }
            let count: U64 = cast<U64>(step.count);
            if count > asset.bytes - total { return -6; }
            total = total + count;
            let bytes: Slice<U8> = slice(block,0,step.count);
            hash = ak_asset_hash(bytes,hash);
            let status: I32 = os_write_chunk(writer,bytes);
            if status != 0 { return status; }
        }
        if total != asset.bytes || hash != asset.hash { return -6; }
        return 0;
    }

    fn ak_package_write(writer: &mut OsWriter, base: Slice<U8>, manifest: &AkAssetManifest, plan: &AkPackagePlan, toc: Slice<U8>) -> I32 {
        let status: I32 = os_write_chunk(writer,toc);
        if status != 0 { return status; }
        let mut block: Buffer<U8> = buffer<U8>(65536);

        for i in 0..len(&plan.records) {
            let asset: &AkAsset = &manifest.records[plan.records[i]];
            let path: Buffer<U8> = ak_asset_join(base,slice(&asset.source,0,len(&asset.source)));
            let copied: I32 = ak_package_payload(writer,slice(&path,0,len(&path)),asset,&mut block);
            if copied != 0 { return copied; }
        }
        return 0;
    }
}
