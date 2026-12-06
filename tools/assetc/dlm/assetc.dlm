module ak.assetc
import ak.asset_package

native {
    fn ak_assetc_error(action: Slice<U8>, path: Slice<U8>, status: I32) -> I32 {
        let mut output: Buffer<U8> = ak_text_copy(action);
        push(&mut output,U8(32));
        ak_asset_quote(&mut output,path);
        if status == -6 { ak_text_append(&mut output,utf8_bytes(" changed during the asset build")); }
        else {
            ak_text_append(&mut output,utf8_bytes(" returned OS error "));
            ak_text_signed(&mut output,cast<I64>(status));
        }
        push(&mut output,U8(10));
        os_console(slice(&output,0,len(&output)),true);
        return 1;
    }

    fn ak_assetc_layout(root: Slice<U8>) -> I32 {
        let status: I32 = os_make_directories(root);
        if status != 0 { return ak_assetc_error(utf8_bytes("Project directory"),root,status); }
        let children: Array<Utf8,9> = array<Array<Utf8,9>>("assets","projects","logs","temp","intermediate",
            ".akcache/shaders",".akcache/assets",".akcache/packages",".akcache/cooked");
        for i in 0..9 {
            let path: Buffer<U8> = ak_asset_join(root,utf8_bytes(children[i]));
            let name: Slice<U8> = slice(&path,0,len(&path));
            let created: I32 = os_make_directories(name);
            if created != 0 { return ak_assetc_error(utf8_bytes("Project directory"),name,created); }
        }
        return 0;
    }

    fn ak_assetc_reports(output: &mut Buffer<U8>, manifest: &AkAssetManifest, plan: &AkPackagePlan, header: U64) -> Unit {
        ak_asset_field(output,utf8_bytes("assets total="),cast<U64>(len(&manifest.records)));
        ak_asset_field(output,utf8_bytes(" cookable="),cast<U64>(manifest.cookable));
        ak_asset_field(output,utf8_bytes(" sourceOnly=0 unsupported="),cast<U64>(len(&manifest.records) - manifest.cookable));
        ak_asset_field(output,utf8_bytes(" unknown="),cast<U64>(manifest.unknown));
        ak_asset_field(output,utf8_bytes(" duplicateGuid="),cast<U64>(manifest.duplicates));
        ak_asset_field(output,utf8_bytes(" pathRisk="),cast<U64>(manifest.risky));
        ak_asset_field(output,utf8_bytes(" bytes="),manifest.bytes);
        ak_text_append(output,utf8_bytes(" truncated="));
        ak_text_append(output,utf8_bytes(ak_asset_yesno(manifest.truncated)));
        let count: U64 = cast<U64>(len(&plan.records));
        ak_asset_field(output,utf8_bytes("\npackage entries="),count);
        ak_asset_field(output,utf8_bytes(" payload="),plan.payload);
        ak_asset_field(output,utf8_bytes(" toc="),header);
        ak_asset_field(output,utf8_bytes(" bytes="),header + plan.payload);
        ak_asset_field(output,utf8_bytes(" source="),count);
        ak_asset_field(output,utf8_bytes(" cooked=0 skippedUnsupported="),cast<U64>(plan.unsupported));
        ak_asset_field(output,utf8_bytes(" skippedMissing=0 skippedTooLarge="),cast<U64>(plan.too_large));
        ak_asset_field(output,utf8_bytes(" pathRisk="),cast<U64>(plan.risky));
        ak_asset_field(output,utf8_bytes(" duplicateGuid="),cast<U64>(plan.duplicates));
        ak_text_append(output,utf8_bytes(" truncated="));
        ak_text_append(output,utf8_bytes(ak_asset_yesno(plan.truncated)));
        push(output,U8(10));

        for i in 0..len(&manifest.source_order) {
            let asset: &AkAsset = &manifest.records[manifest.source_order[i]];
            ak_text_append(output,utf8_bytes(ak_asset_kind_name(asset.kind)));
            push(output,U8(32));
            ak_asset_write_guid(output,asset.guid);
            if ak_asset_cookable(asset) { ak_text_append(output,utf8_bytes(" cookable ")); }
            else { ak_text_append(output,utf8_bytes(" unsupported ")); }
            ak_text_append(output,slice(&asset.source,0,len(&asset.source)));
            ak_text_append(output,utf8_bytes(" -> "));
            ak_text_append(output,slice(&asset.cooked,0,len(&asset.cooked)));
            if asset.duplicate { ak_text_append(output,utf8_bytes(" duplicate-guid")); }
            if asset.risk { ak_text_append(output,utf8_bytes(" path-risk")); }
            push(output,U8(10));
        }

        let mut offset: U64 = 0;
        for i in 0..len(&plan.records) {
            let asset: &AkAsset = &manifest.records[plan.records[i]];
            ak_text_append(output,utf8_bytes("pack "));
            ak_asset_write_guid(output,asset.guid);
            push(output,U8(32));
            ak_text_append(output,utf8_bytes(ak_asset_kind_name(asset.kind)));
            ak_asset_field(output,utf8_bytes(" offset="),offset);
            ak_asset_field(output,utf8_bytes(" size="),asset.bytes);
            ak_text_append(output,utf8_bytes(" hash=0x"));
            ak_asset_hex(output,asset.hash,0);
            ak_text_append(output,utf8_bytes(" flags=source-bytes"));
            if asset.risk { ak_text_append(output,utf8_bytes("|path-risk")); }
            ak_text_append(output,utf8_bytes(" source="));
            ak_text_append(output,slice(&asset.source,0,len(&asset.source)));
            push(output,U8(10));
            offset = offset + asset.bytes;
        }
    }

    fn ak_assetc_build(root: Slice<U8>) -> I32 {
        let status: I32 = ak_assetc_layout(root);
        if status != 0 { return status; }
        let assets: Buffer<U8> = ak_asset_join(root,utf8_bytes("assets"));
        let base: Slice<U8> = slice(&assets,0,len(&assets));
        let manifest: AkAssetManifest = ak_asset_manifest(base);
        if manifest.status != 0 {
            return ak_assetc_error(utf8_bytes("Asset"),slice(&manifest.error,0,len(&manifest.error)),manifest.status);
        }
        let plan: AkPackagePlan = ak_package_plan(&manifest);
        let manifest_file: Buffer<U8> = ak_asset_join(root,utf8_bytes(".akcache/assets/asset_manifest.akassetdb"));
        let package_file: Buffer<U8> = ak_asset_join(root,utf8_bytes(".akcache/packages/sandbox.akpak"));
        let manifest_path: Slice<U8> = slice(&manifest_file,0,len(&manifest_file));
        let package_path: Slice<U8> = slice(&package_file,0,len(&package_file));
        let mut package_: OsWriter = os_open_writer(package_path);
        if package_.status != 0 { return ak_assetc_error(utf8_bytes("Package"),package_path,package_.status); }
        let toc: Buffer<U8> = ak_package_toc(&manifest,&plan);
        let package_status: I32 = ak_package_write(&mut package_,base,&manifest,&plan,slice(&toc,0,len(&toc)));
        if package_status != 0 { return ak_assetc_error(utf8_bytes("Package inputs for"),package_path,package_status); }

        let text: Buffer<U8> = ak_asset_manifest_text(base,&manifest);
        let manifest_status: I32 = os_file_write_atomic(manifest_path,slice(&text,0,len(&text)));
        if manifest_status != 0 { return ak_assetc_error(utf8_bytes("Manifest"),manifest_path,manifest_status); }
        let committed: I32 = os_commit_writer(&mut package_);
        if committed != 0 { return ak_assetc_error(utf8_bytes("Package"),package_path,committed); }

        let mut output: Buffer<U8> = ak_text_copy(utf8_bytes("AK Asset Compiler\nProject: "));
        ak_text_append(&mut output,root);
        ak_text_append(&mut output,utf8_bytes("\nAsset root: "));
        ak_text_append(&mut output,base);
        ak_asset_field(&mut output,utf8_bytes("\nRegistry assets: "),cast<U64>(manifest.scanned));
        ak_text_append(&mut output,utf8_bytes("\nManifest: "));
        ak_text_append(&mut output,manifest_path);
        ak_text_append(&mut output,utf8_bytes("\nPackage: "));
        ak_text_append(&mut output,package_path);
        push(&mut output,U8(10));
        ak_assetc_reports(&mut output,&manifest,&plan,cast<U64>(len(&toc)));
        os_console(slice(&output,0,len(&output)),false);
        if plan.duplicates != 0 || plan.truncated { return 2; }
        return 0;
    }

    fn main() -> I32 {
        let count: USize = os_arg_count();
        if count == 0 { return ak_assetc_build(utf8_bytes(".")); }
        let path: Buffer<U8> = os_arg(0);
        let input: Slice<U8> = slice(&path,0,len(&path));
        if ak_text_equal(input,utf8_bytes("--help")) {
            os_console(utf8_bytes("Usage: ak_assetc [project-root]\n"),false);
            return 0;
        }
        if count != 1 || len(input) == 0 || input[0] == 45 {
            os_console(utf8_bytes("Usage: ak_assetc [project-root]\n"),true);
            return 2;
        }
        let root: Buffer<U8> = ak_asset_root(input);
        if len(&root) == 0 {
            os_console(utf8_bytes("Invalid project root\n"),true);
            return 1;
        }
        return ak_assetc_build(slice(&root,0,len(&root)));
    }
}
