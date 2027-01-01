module ak.streaming
import ak.stream_io
import ak.resources
import ak.afe

native {
    record AkStreamingBudget repr(C) { loads: U32; bytes: U64; resident: U64; critical_override: Bool; }
    record AkStreamingStats repr(C) {
        in_flight: U32; submitted: U32; scheduled: U64; blocked: USize;
        loaded: U64; cancelled: U64; failed: U64; read: U64; shared: U64;
    }
    record AkStreamJob repr(C) {
        path: Buffer<U8>; key: AkAssetGuid; guid: AkAssetGuid; next: USize;
        refs: USize; priority: U32; kind: U32; limit: U64; required: U64;
        handle_: AkResourceHandle; transfer: AkStreamTransfer; flight: Buffer<AkStreamFlight>;
        decoded: AkDecodedAsset; ready: Bool; status: I32; error_at: USize;
    }
    record AkStreaming repr(C) {
        publications: Buffer<AkImportWrite>; publication_bytes: USize;
        workers: Buffer<Executor>; manager: AkResourceManager; jobs: Buffer<AkStreamJob>;
        buckets: Buffer<USize>; free_head: USize; order: Buffer<USize>;
        budget: AkStreamingBudget; stats: AkStreamingStats; frame: U64; runnable: Bool; overrides: Bool;
    }

    fn ak_stream_default() -> AkStreamingBudget {
        return AkStreamingBudget(4,16777216,536870912,true);
    }

    fn ak_stream_create(budget: AkStreamingBudget, lag: U64) -> AkStreaming {
        let mut stream: AkStreaming = zero<AkStreaming>();
        stream.manager = ak_resources_create(lag);
        stream.budget = budget;
        stream.overrides = true;
        if stream.budget.loads == 0 { stream.budget.loads = 1; }
        if stream.budget.loads > 1048576 { stream.budget.loads = 1048576; }
        return move stream;
    }

    fn ak_stream_bucket(key: AkAssetGuid, count: USize) -> USize {
        return cast<USize>((key.high ^ (key.low >> 32)) & cast<U64>(count-1));
    }

    fn ak_stream_find(stream: &AkStreaming, path: Slice<U8>, key: AkAssetGuid) -> USize {
        if len(&stream.buckets) == 0 { return 0; }
        let mut id: USize = stream.buckets[ak_stream_bucket(key,len(&stream.buckets))];
        while id != 0 {
            let job: &AkStreamJob = &stream.jobs[id-1];
            if ak_asset_same_guid(job.key,key) && ak_text_equal(slice(&job.path,0,len(&job.path)),path) { return id; }
            id = job.next;
        }
        return 0;
    }

    fn ak_stream_begin(stream: &mut AkStreaming) -> Unit {
        for i in 0..len(&stream.order) {
            let at: USize = stream.order[i];
            stream.jobs[at].refs = 0;
            stream.jobs[at].priority = 0;
        }
        resize(&mut stream.order,0);
        stream.stats.shared = 0;
        stream.stats.blocked = 0;
    }

    fn ak_stream_mount(job: &mut AkStreamJob, source: &AkAssetSource) -> I32 {
        let path: Slice<U8> = slice(&job.path,0,len(&job.path));
        if !ak_asset_logical_path(path) { return -14; }
        job.transfer.kind = job.kind;
        job.transfer.hash = 14695981039346656037;
        if job.kind == 1 && !ak_asset_has_extension(path,utf8_bytes(".obj")) {
            if !ak_gl_path(path) { return -18; }
            job.transfer.logical = ak_text_copy(path);
            job.transfer.root = ak_text_copy(slice(&source.root,0,len(&source.root)));
            job.transfer.package_path = ak_text_copy(slice(&source.package_path,0,len(&source.package_path)));
        }
        // glTF external images use the same path checks, package verification,
        // IO budget, worker pool and deferred eviction as ordinary texture jobs.
        if job.kind == 0x40000002 {
            job.transfer.options = ak_texture_side(source,path);
            job.transfer.logical = ak_text_copy(path);
        }
        if job.kind == 2 || job.kind == 0x80000002 || job.kind == 0xc0000002 {
            job.transfer.options = ak_texture_side(source,path);
            job.transfer.format = ak_stream_format(path);
            job.transfer.header = job.transfer.format <= 3;
            if job.transfer.format == 0 { return -20; }
        }
        if len(&source.packages) != 0 {
            let pak: &AkPak = &source.packages[0];
            if pak.status != 0 { return pak.status; }
            let index: USize = ak_pak_find(pak,path);
            if index < len(&pak.entries) {
                let entry: &AkPakEntry = &pak.entries[index];
                if (entry.flags & U32(8)) != 0 { return -8; }
                job.guid = entry.guid;
                job.transfer.path = ak_text_copy(slice(&source.package_path,0,len(&source.package_path)));
                job.transfer.offset = pak.payload+entry.offset;
                job.transfer.size = entry.bytes;
                job.transfer.expected = entry.hash;
                return 0;
            }
            if len(&source.root) == 0 { return -8; }
        }
        job.transfer.path = ak_asset_join(slice(&source.root,0,len(&source.root)),path);
        job.transfer.probe = true;
        return 0;
    }

    fn ak_stream_insert(stream: &mut AkStreaming, source: &AkAssetSource, path: Slice<U8>, key: AkAssetGuid,
        kind: U32, limit: U64) -> USize {
        let mut id: USize = stream.free_head;
        if id == 0 {
            if len(&stream.jobs) >= len(&stream.buckets) {
                let mut count: USize = len(&stream.buckets)*2;
                if count < 16 { count = 16; }
                stream.buckets = buffer<USize>(count);
                for i in 0..len(&stream.jobs) {
                    let bucket: USize = ak_stream_bucket(stream.jobs[i].key,count);
                    stream.jobs[i].next = stream.buckets[bucket];
                    stream.buckets[bucket] = i+1;
                }
            }
            push(&mut stream.jobs,zero<AkStreamJob>());
            id = len(&stream.jobs);
        } else { stream.free_head = stream.jobs[id-1].next; }
        let mut job: AkStreamJob = zero<AkStreamJob>();
        job.path = ak_text_copy(path);
        job.key = key;
        job.guid = key;
        job.kind = kind;
        job.limit = limit;
        job.transfer.overrides = stream.overrides;
        let status: I32 = ak_stream_mount(&mut job,source);
        job.status = status;
        if status != 0 { stream.stats.failed = stream.stats.failed+1; }
        let bucket: USize = ak_stream_bucket(key,len(&stream.buckets));
        job.next = stream.buckets[bucket];
        stream.buckets[bucket] = id;
        stream.jobs[id-1] = move job;
        return id;
    }

    fn ak_stream_request(stream: &mut AkStreaming, source: &AkAssetSource, path: Slice<U8>,
        kind: U32, priority: U32, limit: U64) -> USize {
        return ak_stream_request_variant(stream,source,path,kind,priority,limit,zero<AkGlUsage>());
    }

    fn ak_stream_request_variant(stream: &mut AkStreaming, source: &AkAssetSource, path: Slice<U8>,
        kind: U32, priority: U32, limit: U64, usage: AkGlUsage) -> USize {
        if len(path) == 0 { return 0; }
        let mut key: AkAssetGuid = ak_asset_guid(path);
        if kind == 0x40000002 { key = ak_gl_map_key(key,usage); }
        if kind == 0x80000002 { key.high = key.high ^ U64(0x8000000000000000); }
        if kind == 0xc0000002 { key.high = key.high ^ U64(0xc000000000000000); }
        let mut id: USize = ak_stream_find(&*stream,path,key);
        if id == 0 {
            id = ak_stream_insert(stream,source,path,key,kind,limit);
            stream.jobs[id-1].transfer.gl_usage = usage;
        }
        let job: &mut AkStreamJob = &mut stream.jobs[id-1];
        if job.kind != kind { return 0; }
        if job.refs == 0 {
            push(&mut stream.order,id-1);
            if !job.ready && job.status == 0 { stream.runnable = true; }
            if job.ready { ak_resource_retain(&mut stream.manager,job.handle_); }
        } else { stream.stats.shared = stream.stats.shared+1; }
        job.refs = job.refs+1;
        if priority > job.priority { job.priority = priority; }
        if job.priority > 3 { job.priority = 3; }
        return id;
    }

    fn ak_stream_request_guid(stream: &mut AkStreaming, source: &AkAssetSource, guid: AkAssetGuid,
        kind: U32, priority: U32, limit: U64) -> USize {
        if len(&source.packages) != 0 {
            for i in 0..len(&source.packages[0].entries) {
                let entry: &AkPakEntry = &source.packages[0].entries[i];
                if ak_asset_same_guid(entry.guid,guid) {
                    return ak_stream_request(stream,source,slice(&entry.source,0,len(&entry.source)),kind,priority,limit);
                }
            }
        }
        let count: USize = len(&stream.jobs);
        for i in 0..count {
            if len(&stream.jobs[i].path) != 0 && ak_asset_same_guid(stream.jobs[i].guid,guid) {
                let copy: Buffer<U8> = ak_text_copy(slice(&stream.jobs[i].path,0,len(&stream.jobs[i].path)));
                return ak_stream_request(stream,source,slice(&copy,0,len(&copy)),kind,priority,limit);
            }
        }
        return 0;
    }

    fn ak_stream_unlink(stream: &mut AkStreaming, at: USize) -> Unit {
        let bucket: USize = ak_stream_bucket(stream.jobs[at].key,len(&stream.buckets));
        let mut id: USize = stream.buckets[bucket];
        if id == at+1 { stream.buckets[bucket] = stream.jobs[at].next; }
        else {
            while stream.jobs[id-1].next != at+1 { id = stream.jobs[id-1].next; }
            stream.jobs[id-1].next = stream.jobs[at].next;
        }
        stream.jobs[at] = zero<AkStreamJob>();
        stream.jobs[at].next = stream.free_head;
        stream.free_head = at+1;
    }

    // Recently hidden models can be retained in O(1) by their existing
    // handle. They count against the normal residency budget throughout.
    fn ak_stream_retire(stream: &mut AkStreaming, id: AkResourceHandle, kind: U32) -> Unit {
        if !ak_resource_destroy(&mut stream.manager,id,stream.frame) { return; }
        if kind != 1 && kind != 0x40000002 && kind != 2 && kind != 0x80000002 && kind != 0xc0000002 { return; }
        let mut reserve: U64 = stream.budget.resident/8;
        if reserve > 134217728 { reserve = 134217728; }
        if stream.manager.stats.pending_bytes > reserve || stream.manager.stats.bytes > stream.budget.resident { return; }
        let slot: &mut AkResourceSlot = &mut stream.manager.slots[cast<USize>(id.index)-1];
        if slot.desc.size >= 65536 && stream.manager.lag < 90 {
            slot.release_after = saturating_add(stream.frame,U64(90));
        }
    }

    // A new allocation takes precedence over reuse. Never shorten the
    // original frames-in-flight guard or free an active generation.
    fn ak_stream_pressure(manager: &mut AkResourceManager) -> Unit {
        for i in 0..len(&manager.deferred) {
            let id: AkResourceHandle = manager.deferred[i];
            let slot: &mut AkResourceSlot = &mut manager.slots[cast<USize>(id.index)-1];
            let safe: U64 = saturating_add(slot.requested,manager.lag);
            if slot.release_after > safe { slot.release_after = safe; }
        }
    }

    fn ak_stream_sweep(stream: &mut AkStreaming) -> Unit {
        let count: USize = len(&stream.jobs);
        for i in 0..count {
            if len(&stream.jobs[i].path) == 0 || stream.jobs[i].refs != 0 || len(&stream.jobs[i].flight) != 0 { continue; }
            let handle_: AkResourceHandle = stream.jobs[i].handle_;
            if stream.jobs[i].ready && ak_resource_resident(&stream.manager,handle_) {
                let kind: U32 = stream.jobs[i].kind;
                ak_stream_retire(stream,handle_,kind);
                continue;
            }
            if !stream.jobs[i].ready && stream.jobs[i].status == 0 { stream.stats.cancelled = stream.stats.cancelled+1; }
            if handle_.index != 0 { ak_resource_release(&mut stream.manager,handle_); }
            ak_stream_unlink(stream,i);
        }
    }

    fn ak_stream_fits(budget: AkStreamingBudget, used: U64, size: U64, priority: U32) -> Bool {
        if priority == 3 && budget.critical_override { return true; }
        return used <= budget.resident && size <= budget.resident-used;
    }

    fn ak_stream_fail(job: &mut AkStreamJob, manager: &mut AkResourceManager, stats: &mut AkStreamingStats,
        status: I32, offset: USize) -> Unit {
        if job.handle_.index != 0 { ak_resource_release(manager,job.handle_); }
        job.handle_ = zero<AkResourceHandle>();
        job.transfer = zero<AkStreamTransfer>();
        job.error_at = offset;
        job.status = status;
        stats.failed = stats.failed+1;
    }

    fn ak_stream_take(block: &mut AkMemoryBlock, transfer: &mut AkStreamTransfer) -> Unit {
        for i in 0..transfer.done { block.bytes[block.offset+i] = transfer.bytes[i]; }
        transfer.start = block.offset;
        transfer.bytes = move block.bytes;
    }

    fn ak_stream_reserve(job: &mut AkStreamJob, manager: &mut AkResourceManager, frame: U64) -> Bool {
        let path: Slice<U8> = slice(&job.path,0,len(&job.path));
        let desc: AkResourceDesc = AkResourceDesc(job.kind,job.guid,ak_text_copy(path),job.transfer.size);
        let id: AkResourceHandle = ak_resource_create(manager,move desc,frame,true);
        if id.index == 0 { return false; }
        job.handle_ = id;
        if job.required > job.transfer.size && !ak_resource_set_size(manager,id,job.required) { return false; }
        let block: AkAllocation = manager.slots[cast<USize>(id.index)-1].allocation;
        if block.index != 0 { ak_stream_take(&mut manager.memory.blocks[block.index-1],&mut job.transfer); }
        return true;
    }

    fn ak_stream_finish(job: &mut AkStreamJob, manager: &mut AkResourceManager, budget: AkStreamingBudget,
        stats: &mut AkStreamingStats, result: AkStreamResult) -> Bool {
        stats.read = saturating_add(stats.read,cast<U64>(result.read));
        if result.status != 0 {
            ak_stream_fail(job,manager,stats,result.status,result.error_at);
            return true;
        }
        job.transfer = move result.transfer;
        if job.transfer.probe {
            job.transfer.probe = false;
            return false;
        }
        if job.transfer.header {
            if result.resident != 0 {
                job.required = result.resident;
                job.transfer.header = false;
            }
            return false;
        }
        if cast<U64>(job.transfer.done) < job.transfer.size { return false; }
        let other: U64 = manager.stats.bytes-manager.slots[cast<USize>(job.handle_.index)-1].desc.size;
        if !ak_stream_fits(budget,other,result.resident,job.priority) {
            ak_stream_pressure(manager);
            ak_resource_release(manager,job.handle_);
            job.handle_ = zero<AkResourceHandle>();
            job.transfer.bytes = buffer<U8>(0);
            job.transfer.done = 0;
            job.transfer.hash = 14695981039346656037;
            job.required = result.resident;
            return false;
        }
        if (job.kind >= 1 && job.kind <= 3) || job.kind == 0x40000002 || job.kind == 0x80000002 || job.kind == 0xc0000002 {
            if !ak_resource_commit_decoded(manager,job.handle_,result.resident) {
                ak_stream_fail(job,manager,stats,-22,0);
                return true;
            }
            ak_import_commit(&result.pending);
            job.decoded = move result.decoded;
        } else {
            let allocation: AkAllocation = manager.slots[cast<USize>(job.handle_.index)-1].allocation;
            if allocation.index != 0 { manager.memory.blocks[allocation.index-1].bytes = move job.transfer.bytes; }
        }
        job.transfer = zero<AkStreamTransfer>();
        job.ready = true;
        stats.loaded = stats.loaded+1;
        return true;
    }

    fn ak_stream_take_pending(result: &mut AkStreamResult) -> AkImportWrite {
        return move result.pending;
    }

    fn ak_stream_poll(stream: &mut AkStreaming, wait: Bool) -> Bool {
        stream.frame = saturating_add(stream.frame,U64(1));
        let mut changed: Bool = false;
        // Limit interactive cache publication to one completed model per poll.
        while len(&stream.publications) != 0 {
            let at: USize = len(&stream.publications)-1;
            ak_import_commit(&stream.publications[at]);
            stream.publication_bytes = stream.publication_bytes-len(&stream.publications[at].bytes);
            resize(&mut stream.publications,at);
            if !wait { break; }
        }
        let mut collected: Bool = ak_resource_collect(&mut stream.manager,stream.frame) != 0;
        if stream.stats.in_flight != 0 {
            // Drain any finished requests before waiting. A slow mesh decode
            // must not leave all other worker lanes idle at a batch barrier.
            if wait {
                let mut first: USize = len(&stream.jobs);
                for i in 0..len(&stream.jobs) {
                    if len(&stream.jobs[i].flight) == 0 { continue; }
                    if task_status(&stream.jobs[i].flight[0].task) >= 2 { first = len(&stream.jobs); break; }
                    if first == len(&stream.jobs) { first = i; }
                }
                if first < len(&stream.jobs) { task_wait(&stream.jobs[first].flight[0].task,4294967295); }
            }
            for i in 0..len(&stream.jobs) {
                let job: &mut AkStreamJob = &mut stream.jobs[i];
                if len(&job.flight) == 0 { continue; }
                let status: U32 = task_status(&job.flight[0].task);
                if status < 2 { continue; }
                let mut result: AkStreamResult = zero<AkStreamResult>();
                if status != 2 || !try_receive(&job.flight[0].result,&mut result) { result.status = -23; }
                job.flight = buffer<AkStreamFlight>(0);
                stream.stats.in_flight = stream.stats.in_flight-1;
                stream.runnable = true;
                if job.refs == 0 {
                    stream.stats.read = saturating_add(stream.stats.read,cast<U64>(result.read));
                    collected = true;
                    continue;
                }
                if !wait && len(&result.pending.bytes) != 0 {
                    let entry: AkImportWrite = ak_stream_take_pending(&mut result);
                    if job.kind == 1 && !entry.tree && len(&entry.bytes) <= 67108864-stream.publication_bytes {
                        stream.publication_bytes = stream.publication_bytes+len(&entry.bytes);
                        push(&mut stream.publications,move entry);
                    }
                }
                if ak_stream_finish(job,&mut stream.manager,stream.budget,&mut stream.stats,move result) { changed = true; }
            }
        }
        if collected { ak_stream_sweep(stream); stream.runnable = true; }
        return changed;
    }

    fn ak_stream_submit(job: &mut AkStreamJob, workers: &Executor) -> Unit {
        let input: AkStreamTransfer = move job.transfer;
        push(&mut job.flight,ak_stream_launch(workers,move input));
    }

    fn ak_stream_dispatch(stream: &mut AkStreaming) -> Bool {
        let limits: AkWorkBudget = AkWorkBudget(stream.budget.loads,stream.budget.bytes,32);
        return ak_stream_dispatch_budget(stream,limits);
    }

    fn ak_stream_dispatch_budget(stream: &mut AkStreaming, limits: AkWorkBudget) -> Bool {
        let budget: AkStreamingBudget = stream.budget;
        stream.stats.submitted = 0;
        stream.stats.scheduled = 0;
        if !stream.runnable { return false; }
        stream.runnable = false;
        stream.stats.blocked = 0;
        let mut changed: Bool = false;
        let mut lane: U32 = 4;
        while lane != 0 {
            lane = lane-1;
            for i in 0..len(&stream.order) {
                if stream.stats.in_flight >= budget.loads { return changed; }
                let job: &mut AkStreamJob = &mut stream.jobs[stream.order[i]];
                if job.priority != lane || job.status != 0 || job.ready || len(&job.flight) != 0 { continue; }
                if lane < 2 && stream.stats.in_flight >= limits.background {
                    // A paused lane can have no running task to wake it on the next frame.
                    if stream.stats.in_flight == 0 { stream.runnable = true; }
                    return changed;
                }
                if !job.transfer.probe {
                    let size: U64 = job.transfer.size;
                    if size > job.limit {
                        ak_stream_fail(job,&mut stream.manager,&mut stream.stats,-1,0);
                        changed = true;
                        continue;
                    }
                    let mut count: U64 = size-cast<U64>(job.transfer.done);
                    if job.transfer.header {
                        let head: USize = ak_stream_header_size(job.transfer.format);
                        if size < cast<U64>(head) {
                            ak_stream_fail(job,&mut stream.manager,&mut stream.stats,-19,0);
                            changed = true;
                            continue;
                        }
                        if len(&job.transfer.bytes) == 0 { job.transfer.bytes = buffer<U8>(head); }
                        count = cast<U64>(head-job.transfer.done);
                    }
                    let mut allowed: U64 = budget.bytes;
                    if lane < 2 && limits.bytes < allowed { allowed = limits.bytes; }
                    let left: U64 = saturating_sub(allowed,stream.stats.scheduled);
                    if count > left { count = left; }
                    if count == 0 && cast<U64>(job.transfer.done) != size {
                        if stream.stats.in_flight == 0 { stream.runnable = true; }
                        stream.stats.blocked = stream.stats.blocked+1;
                        continue;
                    }
                    if !job.transfer.header && job.handle_.index == 0 {
                        let mut needed: U64 = size;
                        if job.required > needed { needed = job.required; }
                        if !ak_stream_fits(budget,stream.manager.stats.bytes,needed,lane) {
                            ak_stream_pressure(&mut stream.manager);
                            stream.stats.blocked = stream.stats.blocked+1;
                            continue;
                        }
                        if !ak_stream_reserve(job,&mut stream.manager,stream.frame) {
                            ak_stream_fail(job,&mut stream.manager,&mut stream.stats,-22,0);
                            changed = true;
                            continue;
                        }
                    }
                    job.transfer.count = cast<USize>(count);
                    stream.stats.scheduled = stream.stats.scheduled+count;
                }
                if len(&stream.workers) == 0 {
                    let mut workers: USize = cast<USize>(budget.loads);
                    if workers > 4 { workers = 4; }
                    push(&mut stream.workers,executor(workers,cast<USize>(budget.loads)));
                }
                ak_stream_submit(job,&stream.workers[0]);
                stream.stats.in_flight = stream.stats.in_flight+1;
                stream.stats.submitted = stream.stats.submitted+1;
            }
        }
        return changed;
    }
}
