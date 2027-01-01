module ak.streamprobe
import ak.world
import ak.streaming
import std.native_os

native {
    fn stream_probe_slot(manager: &mut AkResourceManager) -> AkResourceHandle {
        return ak_resource_create(manager,AkResourceDesc(4,zero<AkAssetGuid>(),buffer<U8>(0),128),0,true);
    }

    fn stream_probe_queue() -> Bool {
        let mut manager: AkResourceManager = ak_resources_create(3);
        let a: AkResourceHandle = stream_probe_slot(&mut manager);
        for i in 0..4096 {
            if !ak_resource_retain(&mut manager,a) || !ak_resource_destroy(&mut manager,a,cast<U64>(i)) ||
                ak_resource_collect(&mut manager,cast<U64>(i)) != 0 { return false; }
        }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Deferred after 4096 cycles (one pending): "));
        ak_text_unsigned(&mut line,cast<U64>(len(&manager.deferred)));
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
        if len(&manager.deferred) != 1 || manager.stats.pending_bytes != 128 { return false; }
        let b: AkResourceHandle = stream_probe_slot(&mut manager);
        let c: AkResourceHandle = stream_probe_slot(&mut manager);
        if !ak_resource_destroy(&mut manager,b,4096) || !ak_resource_destroy(&mut manager,c,4097) ||
            !ak_resource_retain(&mut manager,b) || !ak_resource_destroy(&mut manager,b,4098) ||
            ak_resource_collect(&mut manager,4097) != 0 || ak_resource_collect(&mut manager,4098) != 1 ||
            ak_resource_resident(&manager,a) || !ak_resource_release(&mut manager,c) ||
            len(&manager.deferred) != 1 || manager.deferred[0].index != b.index { return false; }
        let d: AkResourceHandle = stream_probe_slot(&mut manager);
        if c.index != d.index || c.generation == d.generation || ak_resource_retain(&mut manager,c) ||
            !ak_resource_destroy(&mut manager,d,4099) || ak_resource_collect(&mut manager,4100) != 0 ||
            ak_resource_collect(&mut manager,4101) != 1 || !ak_resource_retain(&mut manager,d) ||
            len(&manager.deferred) != 0 || !ak_resource_release(&mut manager,d) { return false; }
        return manager.stats.bytes == 0 && manager.stats.pending_bytes == 0 && manager.memory.stats.active == 0 &&
            manager.stats.created == manager.stats.released && manager.stats.free_count == 3;
    }

    fn stream_probe_warm() -> Bool {
        let mut stream: AkStreaming = ak_stream_create(AkStreamingBudget(4,16777216,67108864,false),3);
        let h: AkResourceHandle = ak_resource_create(&mut stream.manager,AkResourceDesc(1,zero<AkAssetGuid>(),buffer<U8>(0),1048576),0,false);
        ak_stream_retire(&mut stream,h,1);
        if ak_resource_collect(&mut stream.manager,5) != 0 || !ak_resource_retain(&mut stream.manager,h) ||
            stream.manager.stats.pending != 0 || stream.manager.stats.pending_bytes != 0 { return false; }
        stream.frame = 10;
        ak_stream_retire(&mut stream,h,1);
        ak_stream_pressure(&mut stream.manager);
        if ak_resource_collect(&mut stream.manager,12) != 0 || ak_resource_collect(&mut stream.manager,13) != 1 ||
            ak_resource_retain(&mut stream.manager,h) { return false; }
        stream.frame = 14;
        let t: AkResourceHandle = ak_resource_create(&mut stream.manager,AkResourceDesc(2,zero<AkAssetGuid>(),buffer<U8>(0),8388608),14,false);
        let b: AkResourceHandle = ak_resource_create(&mut stream.manager,AkResourceDesc(1,zero<AkAssetGuid>(),buffer<U8>(0),65536),14,false);
        ak_stream_retire(&mut stream,t,2);
        ak_stream_retire(&mut stream,b,1);
        return ak_resource_collect(&mut stream.manager,17) == 1 && !ak_resource_resident(&stream.manager,b) &&
            ak_resource_collect(&mut stream.manager,103) == 0 && ak_resource_collect(&mut stream.manager,104) == 1 &&
            stream.manager.stats.pending_bytes == 0 && stream.manager.stats.bytes == 0;
    }

    fn stream_probe_pause(path: Slice<U8>, background: Bool) -> Bool {
        let source: AkAssetSource = ak_asset_source_open(utf8_bytes(""),utf8_bytes(""));
        let mut stream: AkStreaming = ak_stream_create(AkStreamingBudget(1,512,1048576,false),2);
        if ak_stream_request(&mut stream,&source,path,4,1,1048576) != 1 { return false; }
        if background { ak_stream_dispatch_budget(&mut stream,AkWorkBudget(0,512,32)); }
        else {
            ak_stream_dispatch(&mut stream);
            ak_stream_poll(&mut stream,true);
            ak_stream_dispatch_budget(&mut stream,AkWorkBudget(1,0,32));
        }
        if stream.stats.in_flight != 0 { return false; }
        for i in 0..2050 {
            ak_stream_dispatch(&mut stream);
            if stream.stats.in_flight == 0 { return false; }
            ak_stream_poll(&mut stream,true);
            if stream.jobs[0].ready { break; }
        }
        if !stream.jobs[0].ready || stream.stats.failed != 0 || stream.stats.loaded != 1 { return false; }
        ak_stream_begin(&mut stream);
        ak_stream_sweep(&mut stream);
        ak_stream_poll(&mut stream,true);
        ak_stream_poll(&mut stream,true);
        return stream.manager.stats.resident == 0 && stream.manager.memory.stats.active == 0;
    }

    fn stream_probe_digest(path: Slice<U8>) -> Bool {
        let file: OsRead = os_file_read(path,1048576);
        if file.status != 0 || len(&file.bytes) < 2 { return false; }
        let hash: U64 = ak_asset_hash(slice(&file.bytes,0,len(&file.bytes)),14695981039346656037);
        for i in 0..2 {
            let mut io: AkStreamTransfer = zero<AkStreamTransfer>();
            io.path = ak_text_copy(path);
            io.size = cast<U64>(len(&file.bytes));
            io.hash = 14695981039346656037;
            io.expected = hash ^ cast<U64>(i);
            io.bytes = buffer<U8>(len(&file.bytes));
            io.count = len(&file.bytes)/2;
            let first: OsReadStep = ak_stream_read_step(&mut io);
            if first.status != 0 { return false; }
            io.count = len(&file.bytes)-io.done;
            let last: OsReadStep = ak_stream_read_step(&mut io);
            if (i == 0 && last.status != 0) || (i == 1 && last.status != -9) { return false; }
        }
        return true;
    }

    fn stream_probe_material() -> Bool {
        let mtl: AkMtlData = ak_mtl_parse(utf8_bytes("newmtl Salt\nPm 0.2\nmap_Kd c.png\nmap_Bump -bm 0.75 -clamp on \"n rock.png\"\nmap_ORM -clamp on a.png\nPr 0.7\nnewmtl Ice\nnorm n.png\nmap_orm o.png\n"));
        if !mtl.valid || len(&mtl.entries) != 2 { return false; }
        let m: &AkMtlEntry = &mtl.entries[0];
        if !ak_text_equal(slice(&m.normal,0,len(&m.normal)),utf8_bytes("n rock.png")) ||
            !ak_text_equal(slice(&m.orm,0,len(&m.orm)),utf8_bytes("a.png")) ||
            !ak_text_equal(slice(&m.texture,0,len(&m.texture)),utf8_bytes("c.png")) ||
            m.value.maps.normal_scale != 0.75 || m.value.maps.clamp_mask != 7 ||
            abs(m.value.surface.roughness-0.7) > 0.001 || abs(m.value.surface.metallic-0.2) > 0.001 { return false; }
        return len(&mtl.entries[1].normal) == 5 && len(&mtl.entries[1].orm) == 5 &&
            mtl.entries[1].value.surface.roughness == 1.0 && mtl.entries[1].value.surface.metallic == 1.0;
    }

    fn stream_probe_lods() -> Bool {
        let mut model: AkObjModel = zero<AkObjModel>();
        model.mesh = ak_mesh_build(4);
        let count: USize = len(&model.mesh.indices);
        push(&mut model.mesh.ranges,AkMeshRange(0,count,1));
        push(&mut model.names,AkObjName(ak_text_copy(utf8_bytes("Ice"))));
        push(&mut model.libraries,AkObjName(ak_text_copy(utf8_bytes("Ice.mtl"))));
        let mut order: AkMeshOrder = zero<AkMeshOrder>();
        ak_stream_prepare_mesh(&mut model.mesh,&mut order,true);
        if len(&model.mesh.levels) == 0 || len(&order.indices) != count { return false; }
        let mut cache: AkMeshCache = zero<AkMeshCache>();
        cache.key = 123;
        let mut out: AkImportWrite = zero<AkImportWrite>();
        ak_mesh_cache_save(&cache,&model,&order,&mut out);
        if !ak_archive_check(&out.bytes,"AKLOD001",123) || ak_archive_check(&out.bytes,"AKLOD001",124) { return false; }
        let mut a: AkArchive = AkArchive(move out.bytes,32,false,true);
        if !ak_mesh_cache_read(&mut a,false,&mut cache) || !cache.model.valid ||
            len(&cache.model.libraries) != 1 || len(&cache.model.names) != 1 ||
            len(&cache.model.mesh.meshlets) != len(&model.mesh.meshlets) ||
            len(&cache.model.mesh.levels) != len(&model.mesh.levels) ||
            len(&cache.order.indices) != count || len(&cache.order.meshlets) != len(&order.meshlets) { return false; }
        for j in 0..len(&model.mesh.levels) {
            let level: &AkMeshLod = &cache.model.mesh.levels[j];
            let src: &AkMeshLod = &model.mesh.levels[j];
            if level.error != src.error || len(&level.indices) != len(&src.indices) || level.ranges[0].material != 1 { return false; }
            for i in 0..len(&level.indices) { if level.indices[i] != src.indices[i] { return false; } }
        }
        cache.model.mesh.ranges[0].material = 5;
        for k in 0..2 {
            ak_stream_choose_order(&mut cache.model.mesh,&mut cache.order,k == 0);
            if cache.model.mesh.levels[0].ranges[0].material != 5 { return false; }
            for i in 0..count {
                let mut expected: U32 = model.mesh.indices[i];
                if k == 0 { expected = order.indices[i]; }
                if cache.model.mesh.indices[i] != expected { return false; }
            }
        }
        a.bytes[68] = a.bytes[68] ^ U8(1);
        if ak_archive_check(&a.bytes,"AKLOD001",123) { return false; }
        a.at = 32;
        let truncated: USize = len(&a.bytes)-1;
        resize(&mut a.bytes,truncated);
        return !ak_mesh_cache_read(&mut a,false,&mut cache);
    }

    fn main() -> I32 {
        let path: Slice<U8> = utf8_bytes("CMakeLists.txt");
        let mut code: I32 = 0;
        if !stream_probe_queue() { code = code+1; }
        if !stream_probe_pause(path,true) { code = code+2; }
        if !stream_probe_pause(path,false) { code = code+4; }
        if !stream_probe_digest(path) { code = code+8; }
        if !stream_probe_warm() { code = code+16; }
        if !stream_probe_lods() { code = code+32; }
        if !stream_probe_material() { code = code+64; }
        if code == 0 { os_console(utf8_bytes("Warm reuse, pressure, deferred release, paused lanes, byte budgets, chunk verification, prepared LODs, MTL maps OK\n"),false); }
        return code;
    }
}
