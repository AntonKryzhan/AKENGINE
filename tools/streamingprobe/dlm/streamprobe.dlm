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

    fn main() -> I32 {
        let path: Slice<U8> = utf8_bytes("CMakeLists.txt");
        let mut code: I32 = 0;
        if !stream_probe_queue() { code = code+1; }
        if !stream_probe_pause(path,true) { code = code+2; }
        if !stream_probe_pause(path,false) { code = code+4; }
        if !stream_probe_digest(path) { code = code+8; }
        if code == 0 { os_console(utf8_bytes("Deferred release, paused lanes, byte budgets, chunk verification OK\n"),false); }
        return code;
    }
}
