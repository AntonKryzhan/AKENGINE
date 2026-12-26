module ak.editor.asset_cards
import ak.editor.browser

native {
    record AkCardPath repr(C) { value: Buffer<U8>; }
    record AkCardJob repr(C) {
        root: Buffer<U8>; name: Buffer<U8>; kind: U32; bytes: U64;
        mark: AkPackageMark; sources: Buffer<AkCardPath>; inventory: Bool;
    }
    record AkCardResult repr(C) {
        state: AkCardState; pixels: Buffer<U32>; marks: Buffer<AkPackageMark>;
    }
    record AkCardTicket repr(C) {
        generation: U64; key: USize; guid: AkAssetGuid;
        job: AkCardJob; result: AkCardResult; complete: Bool;
    }

    record AkCardBatch repr(C) { tickets: Buffer<AkCardTicket>; }

    fn ak_card_scene(frame: &mut AkFrameBuffer, root: &Buffer<U8>, path: Slice<U8>, prefab: Bool, error: &mut Buffer<U8>) -> Bool {
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_edit_copy(root);
        doc.path = ak_asset_join(slice(root,0,len(root)),path);
        // No script hooks, prefab publication, recovery file or changes to the live scene.
        if !ak_document_read(&mut doc) { *error = move doc.error; return false; }
        let world: &AkWorld = &doc.live.scene.world;
        if prefab && (len(&world.order) == 0 || !ak_tree_path(path)) { return false; }
        let mut camera: AkRasterCamera = ak_raster_camera(world,64,64,true);
        let mut has_camera: Bool = false;
        for i in 0..len(&world.order) {
            let item: &AkEntity = &world.entities[cast<USize>(world.order[i])-1];
            if (item.components & 4) != 0 && item.camera.primary { has_camera = true; break; }
        }
        if prefab || !has_camera {
            let mut view: AkView = ak_view_default();
            view.aspect = 1.0;
            if !ak_view_frame(&mut view,&doc,false) { return !prefab || len(&world.order) != 0; }
            camera = ak_view_camera(view);
        }
        if !ak_frame_resize(frame,64,64) { return false; }
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_scene_pass(frame,world,camera,&doc.library,&mut pass_);
        return true;
    }

    fn ak_card_wave(frame: &mut AkFrameBuffer, bytes: &Buffer<U8>, detail: &mut Buffer<U8>) -> Bool {
        let mut wave: AkWave = zero<AkWave>();
        if !ak_wave_decode(&mut wave,bytes,16777216) || wave.frames == 0 || !ak_frame_resize(frame,64,64) { return false; }
        for x in 0..64 {
            let first: USize = wave.frames*x/64;
            let mut end: USize = wave.frames*(x+1)/64;
            if first == end { end = first+1; }
            let mut peak: F32 = 0.0;
            for k in first*wave.channels..end*wave.channels {
                peak = ak_geo_max_scalar(peak,abs(wave.samples[k]));
            }
            let amp: USize = cast<USize>(floor(ak_geo_min_scalar(1.0,peak)*28.0));
            for y in 0..64 {
                let mut color: U32 = 0xff172732;
                if y+amp >= 31 && y <= 32+amp { color = 0xff64dec3; }
                frame.pixels[y*64+x] = color;
            }
        }
        ak_text_unsigned(detail,cast<U64>(wave.rate)); ak_text_append(detail,utf8_bytes(" Hz    /    "));
        ak_text_unsigned(detail,cast<U64>(wave.channels)); ak_text_append(detail,utf8_bytes(" ch    /    "));
        ak_text_unsigned(detail,cast<U64>(wave.frames)*1000/cast<U64>(wave.rate)); ak_text_append(detail,utf8_bytes(" ms"));
        return true;
    }

    // Sample bounded ASCII XYZ/PTS data. A local origin preserves small offsets
    // when the survey coordinates are large.
    fn ak_card_cloud(frame: &mut AkFrameBuffer, data_: Slice<U8>, detail: &mut Buffer<U8>) -> Bool {
        let mut line: Buffer<U8> = buffer<U8>(0);
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(0);
        let mut at: USize = 0;
        let mut origin: Array<F64,3> = zero<Array<F64,3>>();
        let mut radius: F32 = 0.001;
        let mut lo: AkVec3 = zero<AkVec3>();
        let mut hi: AkVec3 = zero<AkVec3>();
        while at < len(data_) && len(&points) < 32768 {
            at = ak_import_line(data_,&mut line,at);
            if len(&line) == 0 { continue; }
            for i in 0..len(&line) { if line[i] == 44 { line[i] = 32; } }
            let row: Slice<U8> = slice(&line,0,len(&line));
            let mut c: AkImportCursor = AkImportCursor(0,true);
            let mut v: Array<F32,3> = zero<Array<F32,3>>();
            for j in 0..3 {
                let word: AkImportSpan = ak_import_word(row,&mut c);
                if word.count == 0 { c.valid = false; break; }
                let n: F64 = ak_import_real(row,word,&mut c);
                if !c.valid || abs(n) > 1.0e12 { c.valid = false; break; }
                if len(&points) == 0 { origin[j] = n; }
                v[j] = cast<F32>(n-origin[j]);
            }
            if !c.valid { continue; }
            let p: AkVec3 = AkVec3(0.8*v[0]-0.6*v[1],0.85*v[2]-0.3*v[0]-0.4*v[1],v[2]);
            lo.x = ak_geo_min_scalar(lo.x,p.x); lo.y = ak_geo_min_scalar(lo.y,p.y); lo.z = ak_geo_min_scalar(lo.z,p.z);
            hi.x = ak_geo_max_scalar(hi.x,p.x); hi.y = ak_geo_max_scalar(hi.y,p.y); hi.z = ak_geo_max_scalar(hi.z,p.z);
            push(&mut points,p);
        }
        if len(&points) == 0 || !ak_frame_resize(frame,64,64) { return false; }
        radius = ak_geo_max_scalar(radius,ak_geo_max_scalar(hi.x-lo.x,hi.y-lo.y));
        for i in 0..4096 { frame.pixels[i] = 0xff151f2c; }
        for i in 0..len(&points) {
            let p: AkVec3 = points[i];
            let x: USize = cast<USize>(floor(F32(31.5)+(p.x-F32(0.5)*(hi.x+lo.x))*56.0/radius));
            let y: USize = cast<USize>(floor(F32(31.5)-(p.y-F32(0.5)*(hi.y+lo.y))*56.0/radius));
            let code: U32 = cast<U32>(floor(F32(150.0)*(p.z-lo.z)/ak_geo_max_scalar(hi.z-lo.z,0.001)));
            let rgb: U32 = 0xff4dc8ff+(code<<16)-(code>>1);
            frame.pixels[64*y+x] = rgb; frame.pixels[64*y+x+1] = rgb;
        }
        ak_text_unsigned(detail,cast<U64>(len(&points))); ak_text_append(detail,utf8_bytes(" sampled points"));
        return true;
    }

    fn ak_card_supported(path: Slice<U8>, kind: U32) -> Bool {
        if kind == 1 || kind == 2 || kind == 11 || ak_browser_texture(path) { return true; }
        return ak_asset_has_extension(path,utf8_bytes(".mtl")) || ak_asset_has_extension(path,utf8_bytes(".wav")) ||
            ak_asset_has_extension(path,utf8_bytes(".xyz")) || ak_asset_has_extension(path,utf8_bytes(".pts"));
    }

    fn ak_card_decode(job: &AkCardJob, physical: Slice<U8>, frame: &mut AkFrameBuffer, info: &mut Buffer<U8>) -> Bool {
        let path: Slice<U8> = slice(&job.name,0,len(&job.name));
        if job.kind == 1 || job.kind == 11 { return ak_card_scene(frame,&job.root,path,job.kind == 11,info); }
        if job.kind == 2 || job.kind == 4 { return ak_browser_model(frame,&job.root,path,false,info); }
        if ak_browser_texture(path) { return ak_browser_bitmap(frame,&job.root,path); }
        let bytes: OsRead = os_file_read(physical,67108864);
        if bytes.status != 0 { return false; }
        if job.kind == 5 { return ak_card_wave(frame,&bytes.bytes,info); }
        if job.kind == 13 { return ak_card_cloud(frame,slice(&bytes.bytes,0,len(&bytes.bytes)),info); }
        return false;
    }

    fn ak_card_package(job: &AkCardJob, result: &mut AkCardResult) -> Unit {
        let file: Slice<U8> = slice(&job.name,0,len(&job.name));
        if len(file) == 0 { return; }
        let size: OsFileSize = os_file_size(file);
        if size.status == 2 || size.status == 3 { return; }
        let pak: AkPak = ak_pak_open(file);
        if pak.status != 0 {
            result.state.pack.state = 5;
            return;
        }
        resize(&mut result.marks,len(&job.sources));
        for i in 0..len(&job.sources) {
            let name: &Buffer<U8> = &job.sources[i].value;
            let path: Slice<U8> = slice(name,0,len(name));
            let at: USize = ak_pak_find(&pak,path);
            let mut m: AkPackageMark = zero<AkPackageMark>();
            m.state = 3;
            if at < len(&pak.entries) && (pak.entries[at].flags & 8) == 0 {
                m.state = 4;
                m.bytes = pak.entries[at].bytes; m.hash = pak.entries[at].hash;
                let side: Buffer<U8> = ak_texture_meta(path);
                let j: USize = ak_pak_find(&pak,slice(&side,0,len(&side)));
                if j < len(&pak.entries) && (pak.entries[j].flags & 8) == 0 {
                    m.side = true; m.side_hash = pak.entries[j].hash;
                }
            }
            result.marks[i] = m;
        }
    }

    fn ak_card_fail(state: &mut AkCardState, reason: Utf8) -> Unit {
        state.check = 2;
        if len(&state.detail) == 0 { state.detail = ak_text_copy(utf8_bytes(reason)); }
    }

    fn ak_card_inspect(job: &AkCardJob, result: &mut AkCardResult) -> Unit {
        let state: &mut AkCardState = &mut result.state;
        state.pack = job.mark;
        let path: Slice<U8> = slice(&job.name,0,len(&job.name));
        let file: Buffer<U8> = ak_asset_join(slice(&job.root,0,len(&job.root)),path);
        let physical: Slice<U8> = slice(&file,0,len(&file));
        let size: OsFileSize = os_file_size(physical);
        if size.status != 0 { ak_card_fail(state,"Source missing or unreadable. Rescan the project."); return; }
        if size.bytes != job.bytes { ak_card_fail(state,"Size has changed. Rescan the project."); }
        if size.bytes > 67108864 {
            if state.check == 0 { state.check = 4; }
            if state.pack.state == 4 && state.pack.bytes != size.bytes { state.pack.state = 2; }
            return;
        }
        let mut buffer_: Buffer<U8> = buffer<U8>(65536);
        let digest: AkAssetDigest = ak_asset_digest(physical,size.bytes,&mut buffer_);
        if digest.status != 0 { ak_card_fail(state,"Could not read the complete source file."); return; }
        state.hash = digest.hash;
        let meta: Buffer<U8> = ak_texture_meta(physical);
        let side: OsRead = os_file_read(slice(&meta,0,len(&meta)),8);
        let has_side: Bool = side.status == 0;
        if state.pack.state == 4 || state.pack.state == 1 || state.pack.state == 2 {
            state.pack.state = 1;
            if state.pack.bytes != size.bytes || state.pack.hash != digest.hash || state.pack.side != has_side ||
                (has_side && state.pack.side_hash != ak_asset_hash(slice(&side.bytes,0,len(&side.bytes)),14695981039346656037)) {
                state.pack.state = 2;
            }
        }
        if has_side && (len(&side.bytes) != 8 || !ak_text_equal(slice(&side.bytes,0,4),utf8_bytes("AKTX")) ||
            side.bytes[4] != 1 || side.bytes[5] > 7 || side.bytes[6] > 8 || side.bytes[7] > 7) {
            ak_card_fail(state,"Invalid .akimport settings. Reimport to reset."); return;
        }
        if !has_side && side.status != 2 && side.status != 3 { ak_card_fail(state,"Unreadable or oversized .akimport settings."); return; }
        if state.check == 2 { return; }
        if !ak_card_supported(path,job.kind) { state.check = 5; return; }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_card_decode(job,physical,&mut frame,&mut state.detail) {
            if ak_asset_has_extension(path,utf8_bytes(".psd")) { ak_card_fail(state,"Export merged RGB to PNG"); return; }
            ak_card_fail(state,"Cannot generate preview. Check the source and its dependencies."); return;
        }
        if frame.width == 64 && frame.height == 64 && len(&frame.pixels) == 4096 {
            result.pixels = move frame.pixels;
            state.check = 1;
            if job.kind == 13 { state.check = 6; }
        } else { state.check = 5; }
    }

}
