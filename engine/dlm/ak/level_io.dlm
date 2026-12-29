module ak.level_io
import ak.scene
import ak.wave
import ak.image_png
import ak.texture
import ak.project

native {
    record AkLevelRange repr(C) { name: Buffer<U8>; offset: U64; size: U64; digest: U64; }
    record AkLevelJob repr(C) {
        serial: U64; scene: AkLevelRange; package_: Buffer<U8>; root: Buffer<U8>;
        media: Buffer<AkLevelRange>; strict: Bool;
    }
    record AkLevelData repr(C) {
        serial: U64; scene: AkScene; hash: U64; audio: AkWaveBank;
        textures: Buffer<AkTexture>; images: Buffer<USize>;
        bytes: U64; status: I32; offset: USize; error: Buffer<U8>;
    }
    record AkLevelFlight repr(C) {
        serial: U64; task: Task<Bool>; output: Receiver<AkLevelData>;
        progress: Receiver<U32>; cancel: Sender<Bool>;
    }
    record AkLevelPort repr(C) { progress: Sender<U32>; cancel: Receiver<Bool>; last: U32; }

    fn ak_level_range(pak: &AkPak, i: USize) -> AkLevelRange {
        let e: &AkPakEntry = &pak.entries[i];
        return AkLevelRange(ak_text_copy(slice(&e.source,0,len(&e.source))),pak.payload+e.offset,e.bytes,e.hash);
    }

    // Only immutable byte ranges cross the thread boundary. The live AKPAK reader never seeks.
    fn ak_level_plan(job: &mut AkLevelJob, source: &AkAssetSource, path: Slice<U8>) -> I32 {
        job.root = ak_text_copy(slice(&source.root,0,len(&source.root)));
        if len(&source.packages) == 0 {
            job.scene.name = ak_text_copy(path);
            return 0;
        }
        let pak: &AkPak = &source.packages[0];
        if pak.status != 0 { return pak.status; }
        let slot: USize = ak_pak_find(pak,path);
        if slot >= len(&pak.entries) || (pak.entries[slot].flags & U32(8)) != 0 { return -8; }
        job.scene = ak_level_range(pak,slot);
        job.package_ = ak_text_copy(slice(&source.package_path,0,len(&source.package_path)));
        for i in 0..len(&pak.entries) {
            let item: &AkPakEntry = &pak.entries[i];
            if (item.flags & U32(8)) != 0 { continue; }
            let name: Slice<U8> = slice(&item.source,0,len(&item.source));
            if ak_asset_has_extension(name,utf8_bytes(".akimport")) || ak_composite_path(name) || ak_asset_has_extension(name,utf8_bytes(".wav")) || ak_asset_has_extension(name,utf8_bytes(".png")) ||
                ak_asset_has_extension(name,utf8_bytes(".bmp")) || ak_asset_has_extension(name,utf8_bytes(".tga")) {
                push(&mut job.media,ak_level_range(pak,i));
            }
        }
        return 0;
    }

    fn ak_level_progress(port: &mut AkLevelPort, value: U32) -> Bool {
        let mut stop: Bool = false;
        if try_receive(&port.cancel,&mut stop) || !receiver_connected(&port.cancel) { return false; }
        if value > port.last && try_send(&port.progress,value) { port.last = value; }
        return true;
    }

    fn ak_level_bytes(job: &AkLevelJob, name: Slice<U8>, scene: Bool, port: &mut AkLevelPort, result: &mut AkLevelData) -> OsRead {
        let mut file: Buffer<U8> = buffer<U8>(0);
        let mut offset: U64 = 0; let mut size: U64 = 0; let mut digest: U64 = 0;
        if len(&job.package_) != 0 {
            if scene {
                offset = job.scene.offset; size = job.scene.size; digest = job.scene.digest;
            } else {
                for j in 0..len(&job.media) {
                    let e: &AkLevelRange = &job.media[j];
                    if !ak_text_equal(name,slice(&e.name,0,len(&e.name))) { continue; }
                    offset = e.offset; size = e.size; digest = e.digest; break;
                }
            }
            if offset != 0 { file = ak_text_copy(slice(&job.package_,0,len(&job.package_))); }
            else if len(&job.root) == 0 { return OsRead(buffer<U8>(0),-8); }
        }
        if len(&file) == 0 {
            if scene { file = ak_text_copy(name); }
            else { file = ak_asset_join(slice(&job.root,0,len(&job.root)),name); }
            let info: OsFileSize = os_file_size(slice(&file,0,len(&file)));
            if info.status != 0 { return OsRead(buffer<U8>(0),info.status); }
            size = info.bytes;
        }
        if size > 536870912 || (!scene && size > 268435456) { return OsRead(buffer<U8>(0),-1); }
        let mut bytes: Buffer<U8> = buffer<U8>(cast<USize>(size));
        let mut hash: U64 = 14695981039346656037;
        let mut at: USize = 0;
        while at < len(&bytes) {
            let mut count: USize = len(&bytes)-at;
            if count > 524288 { count = 524288; }
            let mut progress: U32 = port.last;
            if scene { progress = 2+cast<U32>(cast<U64>(at)*27/size); }
            if !ak_level_progress(port,progress) { return OsRead(buffer<U8>(0),-91); }
            let step: OsReadStep = os_file_read_at(slice(&file,0,len(&file)),offset+cast<U64>(at),&mut bytes,at,count);
            if step.status != 0 { return OsRead(buffer<U8>(0),step.status); }
            if step.count != count { return OsRead(buffer<U8>(0),-7); }
            if scene || offset != 0 { hash = ak_asset_hash(slice(&bytes,at,count),hash); }
            at = at+count;
        }
        if offset != 0 && hash != digest { return OsRead(buffer<U8>(0),-9); }
        if scene { result.hash = hash; }
        result.bytes = result.bytes+size;
        return OsRead(move bytes,0);
    }

    fn ak_level_scene(job: &AkLevelJob, port: &mut AkLevelPort, result: &mut AkLevelData) -> I32 {
        let path: Slice<U8> = slice(&job.scene.name,0,len(&job.scene.name));
        let file: OsRead = ak_level_bytes(job,path,true,port,result);
        if file.status != 0 { return file.status; }
        if !ak_level_progress(port,30) { return -91; }
        let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&file.bytes,0,len(&file.bytes)),job.strict);
        result.offset = parsed.offset;
        if parsed.status != 0 { return parsed.status; }
        result.scene = move parsed.scene;
        return 0;
    }

    fn ak_level_wave(job: &AkLevelJob, name: Slice<U8>, port: &mut AkLevelPort, result: &mut AkLevelData) -> I32 {
        if !ak_asset_logical_path(name) { return -14; }
        for j in 0..len(&result.audio.clips) {
            let cached: &Buffer<U8> = &result.audio.clips[j].path;
            if ak_text_equal(name,slice(cached,0,len(cached))) { return 0; }
        }
        let file: OsRead = ak_level_bytes(job,name,false,port,result);
        if file.status != 0 { return file.status; }
        let mut wave: AkWave = zero<AkWave>();
        if !ak_wave_decode(&mut wave,&file.bytes,67108864-result.audio.samples) { return -61; }
        wave.path = ak_text_copy(name); wave.guid = ak_asset_guid(name);
        result.audio.samples = result.audio.samples+len(&wave.samples);
        push(&mut result.audio.clips,move wave);
        return 0;
    }

    fn ak_level_image(job: &AkLevelJob, name: Slice<U8>, port: &mut AkLevelPort, result: &mut AkLevelData) -> I32 {
        let file: OsRead = ak_level_bytes(job,name,false,port,result);
        if file.status != 0 { return file.status; }
        let bytes: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
        let mut image: AkImage = zero<AkImage>();
        if ak_composite_path(name) { image = ak_image_composite(bytes); }
        else if ak_asset_has_extension(name,utf8_bytes(".png")) { image = ak_image_png(bytes); }
        else if ak_asset_has_extension(name,utf8_bytes(".bmp")) { image = ak_image_bmp(bytes); }
        else if ak_asset_has_extension(name,utf8_bytes(".tga")) { image = ak_image_tga(bytes); }
        else { return -20; }
        if !image.valid { return -19; }
        let linear: Array<F32,256> = ak_texture_linear();
        let meta: Buffer<U8> = ak_texture_meta(name);
        let path: Slice<U8> = slice(&meta,0,len(&meta));
        let mut side: AkTextureSide = zero<AkTextureSide>();
        if len(&job.root) != 0 || len(&job.package_) == 0 {
            side.path = ak_asset_join(slice(&job.root,0,len(&job.root)),path);
        }
        for i in 0..len(&job.media) {
            let e: &AkLevelRange = &job.media[i];
            if e.size == 8 && ak_text_equal(slice(&e.name,0,len(&e.name)),path) {
                side = AkTextureSide(ak_text_copy(slice(&job.package_,0,len(&job.package_))),e.offset,e.digest);
                break;
            }
        }
        push(&mut result.textures,ak_texture_import(move image,&linear,false,false,ak_texture_read_side(&side)));
        return 0;
    }

    fn ak_level_decode(job: &AkLevelJob, port: &mut AkLevelPort, result: &mut AkLevelData) -> I32 guarantees(ThreadSafe) {
        let code: I32 = ak_level_scene(job,port,result);
        if code != 0 { return code; }
        if !ak_level_progress(port,50) { return -91; }
        let mut names: Buffer<AkLevel> = buffer<AkLevel>(0);
        let count: USize = len(&result.scene.world.order);
        for i in 0..count {
            let slot: USize = cast<USize>(result.scene.world.order[i])-1;
            if i%128 == 0 && !ak_level_progress(port,50+cast<U32>(i*20/count)) { return -91; }
            if len(&result.scene.world.entities[slot].clip) != 0 {
                let clip: &Buffer<U8> = &result.scene.world.entities[slot].clip;
                result.error = ak_text_copy(slice(clip,0,len(clip)));
            }
            if len(&result.error) != 0 {
                let sound: Buffer<U8> = ak_text_copy(slice(&result.error,0,len(&result.error)));
                let status: I32 = ak_level_wave(job,slice(&sound,0,len(&sound)),port,result);
                if status != 0 { return status; }
                result.error = buffer<U8>(0);
            }
            if result.scene.world.entities[slot].widget.kind != 9 || len(&result.scene.world.entities[slot].caption) == 0 { continue; }
            let ref_: Buffer<U8> = ak_level_caption(&result.scene.world,slot);
            let name: Slice<U8> = slice(&ref_,0,len(&ref_));
            if len(name) == 0 { return -14; }
            if len(&result.images) == 0 {
                resize(&mut result.images,len(&result.scene.world.entities)); push(&mut result.textures,zero<AkTexture>());
            }
            let mut found: USize = 0;
            for k in 0..len(&names) {
                if ak_text_equal(name,slice(&names[k].path,0,len(&names[k].path))) { found = k+1; break; }
            }
            if found == 0 {
                let status_: I32 = ak_level_image(job,name,port,result);
                if status_ != 0 { result.error = ak_text_copy(name); return status_; }
                push(&mut names,AkLevel(ak_text_copy(name))); found = len(&names);
            }
            result.images[slot] = found;
        }
        return 0;
    }

    fn ak_level_caption(world: &AkWorld, index: USize) -> Buffer<U8> {
        let caption: &Buffer<U8> = &world.entities[index].caption;
        return ak_asset_reference(utf8_bytes(""),slice(caption,0,len(caption)));
    }

    fn ak_level_worker(job: AkLevelJob, output: Sender<AkLevelData>, progress: Sender<U32>, cancel: Receiver<Bool>) -> Bool guarantees(ThreadSafe) {
        let mut port: AkLevelPort = AkLevelPort(move progress,move cancel,0);
        let mut result: AkLevelData = zero<AkLevelData>();
        result.serial = job.serial;
        let code: I32 = ak_level_decode(&job,&mut port,&mut result);
        result.status = code;
        return try_send(&output,move result);
    }

    fn ak_level_launch(pool: &Executor, job: AkLevelJob) -> AkLevelFlight {
        let output: Sender<AkLevelData> = channel<AkLevelData>(1);
        let progress: Sender<U32> = channel<U32>(72);
        let cancel: Sender<Bool> = channel<Bool>(1);
        let rx: Receiver<AkLevelData> = channel_receiver(&output);
        let steps: Receiver<U32> = channel_receiver(&progress);
        let stop: Receiver<Bool> = channel_receiver(&cancel);
        let serial: U64 = job.serial;
        let task: Task<Bool> = spawn(pool,ak_level_worker,move job,move output,move progress,move stop);
        return AkLevelFlight(serial,move task,move rx,move steps,move cancel);
    }
}
