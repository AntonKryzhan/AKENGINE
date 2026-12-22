module ak.editor.export_game
import ak.editor.document
import ak.asset_package
import ak.settings
import ak.wave

native {
    fn ak_export_entry(manifest: &mut AkAssetManifest, source: Slice<U8>, bytes: U64, hash: U64) -> Unit {
        let guid: AkAssetGuid = ak_asset_guid(source);
        let mut kind: U32 = ak_asset_kind_path(source);
        if kind == 0 { kind = 10; }
        let mut cooked: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/cooked/"));
        ak_asset_write_guid(&mut cooked,guid);
        ak_text_append(&mut cooked,utf8_bytes(ak_asset_cooked_extension(kind)));
        push(&mut manifest.records,AkAsset(ak_text_copy(source),move cooked,guid,kind,bytes,0,hash,ak_asset_path_risk(source),false));
    }

    fn ak_export_dependency(manifest: &mut AkAssetManifest, root: Slice<U8>, name: &Buffer<U8>, block: &mut Buffer<U8>) -> Bool {
        let logical: Slice<U8> = slice(name,0,len(name));
        for j in 2..len(&manifest.records) {
            if ak_edit_equal(&manifest.records[j].source,logical) { return true; }
        }
        let path: Buffer<U8> = ak_asset_join(root,logical);
        let physical: Slice<U8> = slice(&path,0,len(&path));
        let size: OsFileSize = os_file_size(physical);
        if size.status != 0 || size.bytes > 268435456 || len(&manifest.records) >= 8192 {
            manifest.status = size.status;
            if manifest.status == 0 { manifest.status = -1; }
            manifest.error = ak_text_copy(physical);
            return false;
        }
        let digest: AkAssetDigest = ak_asset_digest(physical,size.bytes,block);
        if digest.status != 0 {
            manifest.status = digest.status;
            manifest.error = ak_text_copy(physical);
            return false;
        }
        ak_export_entry(manifest,logical,size.bytes,digest.hash);
        if !ak_asset_has_extension(logical,utf8_bytes(".akimport")) {
            let meta: Buffer<U8> = ak_texture_meta(physical);
            if os_file_size(slice(&meta,0,len(&meta))).status == 0 {
                let item: Buffer<U8> = ak_texture_meta(logical);
                return ak_export_dependency(manifest,root,&item,block);
            }
        }
        return true;
    }

    fn ak_export_gather(manifest: &mut AkAssetManifest, world: &AkWorld, root: Slice<U8>) -> Bool {
        let mut source: AkAssetSource = ak_asset_source_open(root,utf8_bytes(""));
        let loaded: AkRenderStore = ak_render_load(world,&mut source);
        if loaded.issue.status != 0 {
            manifest.status = loaded.issue.status;
            manifest.error = ak_edit_copy(&loaded.issue.path);
            return false;
        }
        let mut block: Buffer<U8> = buffer<U8>(65536);
        let mut audio: AkWaveBank = zero<AkWaveBank>();
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if len(&e.clip) == 0 { continue; }
            let n: USize = ak_wave_load(&mut audio,&mut source,slice(&e.clip,0,len(&e.clip)));
            if n == 0 || cast<F64>(e.sound.start)*cast<F64>(audio.clips[n-1].rate) >= cast<F64>(audio.clips[n-1].frames) {
                manifest.status = -62; manifest.error = ak_edit_copy(&e.clip); return false;
            }
            if !ak_export_dependency(manifest,root,&e.clip,&mut block) { return false; }
        }
        for i in 0..len(&loaded.meshes) {
            if !ak_export_dependency(manifest,root,&loaded.meshes[i].path,&mut block) { return false; }
        }
        for i in 0..len(&loaded.dependencies) {
            let dependency: &Buffer<U8> = &loaded.dependencies[i].bytes;
            if !ak_export_dependency(manifest,root,dependency,&mut block) { return false; }
        }
        for i in 0..len(&loaded.materials) {
            if !ak_export_dependency(manifest,root,&loaded.materials[i].path,&mut block) { return false; }
        }
        for i in 0..len(&loaded.textures) {
            if !ak_export_dependency(manifest,root,&loaded.textures[i].path,&mut block) { return false; }
        }
        return true;
    }

    fn ak_export_manifest(world: &AkWorld, root: Slice<U8>, scene: Slice<U8>, settings: Slice<U8>, levels: &Buffer<AkPackedLevel>) -> AkAssetManifest {
        let mut manifest: AkAssetManifest = zero<AkAssetManifest>();
        ak_export_entry(&mut manifest,utf8_bytes("game.akscene"),cast<U64>(len(scene)),ak_asset_hash(scene,U64(14695981039346656037)));
        ak_export_entry(&mut manifest,utf8_bytes("project.aksettings"),cast<U64>(len(settings)),ak_asset_hash(settings,U64(14695981039346656037)));
        for i in 0..len(levels) {
            let level: &AkPackedLevel = &(*levels)[i];
            let data_: Slice<U8> = slice(&level.bytes,0,len(&level.bytes));
            ak_export_entry(&mut manifest,slice(&level.path,0,len(&level.path)),cast<U64>(len(data_)),ak_asset_hash(data_,U64(14695981039346656037)));
        }
        if !ak_export_gather(&mut manifest,world,root) { return move manifest; }
        for i in 0..len(levels) {
            let level: &AkPackedLevel = &(*levels)[i];
            let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&level.bytes,0,len(&level.bytes)),true);
            if loaded.status != 0 {
                manifest.error = ak_edit_copy(&level.path); manifest.status = loaded.status; return move manifest;
            }
            if !ak_export_gather(&mut manifest,&loaded.scene.world,root) { return move manifest; }
        }
        manifest.guid_order = ak_asset_order(&manifest.records,true);
        for i in 1..len(&manifest.guid_order) {
            let a: USize = manifest.guid_order[i-1];
            let b: USize = manifest.guid_order[i];
            if ak_asset_same_guid(manifest.records[a].guid,manifest.records[b].guid) {
                manifest.status = -7;
                manifest.error = ak_edit_copy(&manifest.records[b].source);
                return move manifest;
            }
        }
        return move manifest;
    }

    fn ak_export_write(path: Slice<U8>, root: Slice<U8>, manifest: &AkAssetManifest, scene: Slice<U8>, settings: Slice<U8>, levels: &Buffer<AkPackedLevel>) -> I32 {
        let plan: AkPackagePlan = ak_package_plan(manifest);
        if len(&plan.records) != len(&manifest.records) { return -1; }
        let toc: Buffer<U8> = ak_package_toc(manifest,&plan);
        let mut writer: OsWriter = os_open_writer(path);
        if writer.status != 0 { return writer.status; }
        let mut status: I32 = os_write_chunk(&mut writer,slice(&toc,0,len(&toc)));
        let mut block: Buffer<U8> = buffer<U8>(65536);
        for i in 0..len(&plan.records) {
            if status != 0 { return status; }
            let at: USize = plan.records[i];
            if at == 0 { status = os_write_chunk(&mut writer,scene); }
            else if at == 1 { status = os_write_chunk(&mut writer,settings); }
            else if at-2 < len(levels) {
                let data_: &Buffer<U8> = &(*levels)[at-2].bytes;
                status = os_write_chunk(&mut writer,slice(data_,0,len(data_)));
            } else {
                let asset: &AkAsset = &manifest.records[at];
                let file: Buffer<U8> = ak_asset_join(root,slice(&asset.source,0,len(&asset.source)));
                status = ak_package_payload(&mut writer,slice(&file,0,len(&file)),asset,&mut block);
            }
        }
        if status != 0 { return status; }
        return os_commit_writer(&mut writer);
    }

    fn ak_edit_export_game(doc: &mut AkDocument, path: Slice<U8>) -> Bool {
        if !ak_edit_string(path) || !ak_asset_has_extension(path,utf8_bytes(".akpak")) {
            return ak_edit_fail(doc,"Expected an .akpak output path",path,0);
        }
        let project: Buffer<U8> = ak_edit_settings(&*doc);
        let settings_path: Slice<U8> = slice(&project,0,len(&project));
        let settings: AkSettingsLoad = ak_settings_load(settings_path,true);
        if settings.status != 0 { return ak_edit_fail(doc,"Invalid project settings",settings_path,settings.status); }
        let config: Buffer<U8> = ak_settings_text(&settings.value);
        let mut data_: Buffer<U8> = buffer<U8>(0);
        let encoded: I32 = ak_scene_encode(&doc.live.scene,&mut data_);
        if encoded != 0 { return ak_edit_fail(doc,"Scene export failed",path,encoded); }
        let scene: Slice<U8> = slice(&data_,0,len(&data_));
        let project_text: Slice<U8> = slice(&config,0,len(&config));
        let root: Slice<U8> = slice(&doc.root,0,len(&doc.root));
        let manifest: AkAssetManifest = ak_export_manifest(&doc.live.scene.world,root,scene,project_text,&doc.levels);
        if manifest.status != 0 { return ak_edit_fail(doc,"Asset export failed",slice(&manifest.error,0,len(&manifest.error)),manifest.status); }
        let status: I32 = ak_export_write(path,root,&manifest,scene,project_text,&doc.levels);
        if status != 0 { return ak_edit_fail(doc,"Game export failed",path,status); }
        return true;
    }
}
