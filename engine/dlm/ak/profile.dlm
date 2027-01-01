module ak.profile
import ak.text
import ak.jobs
import std.native_library
import std.native_os

native {
    trust "ak.perf";
    extern "C" fn GetCurrentProcess() -> OpaqueHandle from "ak.perf" guarantees(NoUnwind);
    extern "C" fn K32GetProcessMemoryInfo(process: OpaqueHandle, counters: Ptr<U8>, bytes: U32) -> I32 from "ak.perf" guarantees(NoUnwind);

    record AkPerfProcess repr(C) { rss: U64; peak: U64; private_: U64; }
    record AkPerfVisibility repr(C) {
        patches: USize; terrain: Array<U32,8>;
        instances: USize; seeds: USize; clusters: USize; indirect: USize; calls: USize;
        measured: Bool; counts: Array<U32,16>;
        path: U32; readback_bytes: U64;
        device_type: U32; vendor_id: U32; device_id: U32; driver_version: U32;
        wave: USize; counted_calls: USize; counted_slots: USize; mesh_runs: USize; emit_jobs: USize; emit_groups: USize; pack_lanes: USize; packet_saved: U64; host_reused: U64; instance_saved: U64; descriptor_saved: U64;
    }
    record AkPerfTextures repr(C) {
        heap: U64; limit: U64; bytes: U64; source: U64; uploaded: U64; table: U64;
        reused_images: USize; new_images: USize; shared_bytes: U64; writes: USize;
        virtual_count: USize; pages: USize; capacity: USize; resident: USize; requests: USize;
        hits: USize; missed: USize; evictions: USize; queued: USize; streamed: USize;
        bias_half: USize; quality: USize; target_ns: U64; average: U64; pressure: Bool;
    }
    record AkPerfProbes repr(C) {
        mode: U32; count: USize; updates: USize; history: USize; voxels: USize; lights: USize;
        bytes: U64; uploaded: U64; relight: Bool; filtered: Bool;
    }
    record AkPerfRtGi repr(C) {
        width: U32; height: U32; samples: U32; history: U32; limit: U32; reset: U32;
        restir: U32; passes: U32; bytes: U64;
    }
    record AkPerfRays repr(C) {
        gi: AkPerfRtGi;
        requested: U32; mode: U32; blas: USize; instances: USize; triangles: USize;
        builds: USize; refits: USize; tlas: U32; bytes: U64; upload: U64;
        measured_blas: USize; compact_blas: USize; saved_blas: U64; retiring: U64;
    }
    record AkPerfLighting repr(C) {
        rays: AkPerfRays;
        probes: AkPerfProbes;
        forward_plus: Bool; visible: USize; culled: USize; grid: USize; slices: USize; bytes: U64;
        shadowed: USize; faces: USize; reused: USize; draws: USize;
        links: U32; maximum: U32; measured: Bool;
        ocean: Bool; clouds: Bool;
    }
    record AkPerfShadows repr(C) {
        lighting: AkPerfLighting;
        capacity: USize; pages: USize; selected: USize; hits: USize; dirty: USize; feedback: USize;
        batches: USize; instances: USize; flags: U32; bytes: U64;
    }
    record AkPerfNav repr(C) {
        side: U64; resident: U64; queued: U64; dirty: U64; clipped: U64; seams: U64;
        built: U64; reused: U64; evicted: U64; invalidated: U64; batches: U64; parallel_: U64;
        waits: U64; repaths: U64; samples: U64; bytes: U64;
        hpa_searches: U64; hpa_expanded: U64; hpa_builds: U64; hpa_hits: U64;
        hpa_refined: U64; hpa_local_expanded: U64; hpa_publications: U64;
        flow_builds: U64; flow_hits: U64; flow_expanded: U64; flow_bytes: U64;
        flow_uses: U64; flow_evicted: U64; flow_samples: U64;
        flat: U64; fallback: U64; bridges: U64; routing: U64;
    }
    record AkPerfAi repr(C) {
        agents: U64; lanes: U64; ranges: U64; items: U64; waves: U64;
        active: U64; decisions: U64; follows: U64; ordered: U64; motion: U64; messages: U64;
        total_waves: U64; total_decisions: U64; total_motion: U64; total_ordered: U64;
    }
    record AkPerfSpatial repr(C) {
        nodes: U64; builds: U64; refits: U64; sight_nodes: U64; sight_builds: U64;
        checks: U64; hits: U64; invalid: U64; rays: U64; candidates: U64; volumes: U64; linear: U64;
    }
    record AkPerfSimLod repr(C) {
        mode: U64; budget: U64; delay: U64; path_budget: U64; tick: U64;
        near_: U64; medium: U64; distant: U64; background: U64; pinned: U64;
        due: U64; ran: U64; deferred: U64; forced: U64; spent: U64; over: U64;
        paths: U64; waiting: U64; tests: U64; oldest: U64;
        executed: U64; postponed: U64; overruns: U64; searches: U64; stalls: U64;
    }
    record AkPerfMemory repr(C) {
        shadows: AkPerfShadows;
        textures: AkPerfTextures;
        visibility: AkPerfVisibility;
        process: AkPerfProcess;
        resident: U64; limit: U64; staging: U64; arena: U64; active: U64; pending: U64; failures: U64;
        allocated: U64; freed: U64; vk: U64; local: U64; host: U64; images: U64; buffers: U64;
        blocks: U64; upload: U64; vertices: U64; batches: U64; triangles: U64;
        stream_sources: USize; shared_cells: USize; retained_cells: USize;
        navigation: AkPerfNav; ai: AkPerfAi;
        sim_sources: USize; awake: USize; dormant: USize; resumed: USize; suspended: USize; region_tests: USize;
        jobs: AkJobStats; ecs: AkJobStats; slots: USize; prepared: U64;
        lod: AkPerfSimLod; spatial: AkPerfSpatial;
    }
    record AkPerfSpan repr(C) { start: U64; ns: U64; serial: U64; group: USize; gpu: Bool; }
    record AkPerfGpu repr(C) {
        serial: U64; anchor: U64; status: I32; count: USize;
        ids: Array<USize,64>; ns: Array<U64,64>; total: U64;
    }
    // Children of CPU group 5. They share the parent's clock and never add to work.
    record AkPrepWorker repr(C) { start: U64; geometry: U64; direct: U64; links: U64; finish: U64; }
    record AkPerfPrep repr(C) {
        starts: Array<U64,16>; ns: Array<U64,16>; worker: AkPrepWorker;
        grid: USize; voxels: USize; action: USize; probe_build: Bool; scroll: Bool;
        view: U32; selection: U32; play: Bool;
        vk_frame_ns: U64; vk_post_ns: U64; vk_material_ns: U64;
        vk_built: Bool; vk_generation: Bool; vk_sets: Bool;
        terrain_epoch: U64; land_draws: USize;
    }
    fn ak_prep_name(i: USize) -> Utf8 {
        let names: Array<Utf8,16> = array<Array<Utf8,16>>("Camera","Scene collection","LOD","DDGI inputs",
            "DDGI voxels","DDGI schedule","AKARI state","AKARI geometry","AKARI direct","AKARI links",
            "AKARI solve","AKARI pack","Film","Order + upload","RT structures","RTGI history");
        return names[i];
    }
    fn ak_prep_action(i: USize) -> Utf8 {
        let actions: Array<Utf8,8> = array<Array<Utf8,8>>("Off","Cached","Rebuild","Recenter","Relight","Queued","Pending","Adopted");
        return actions[i];
    }
    fn ak_prep_end(p: &mut AkPerfPrep, i: USize, start: U64) -> U64 {
        if start == 0 { return 0; }
        let now: U64 = os_monotonic_ns();
        p.starts[i] = start; p.ns[i] = saturating_sub(now,start);
        return now;
    }

    record AkPerfDraw repr(C) {
        prep: AkPerfPrep;
        serial: U64; gpu: AkPerfGpu; memory: AkPerfMemory;
        starts: Array<U64,16>; ns: Array<U64,16>; ids: Array<USize,16>; used: USize;
    }
    record AkPerfSample repr(C) {
        prep: AkPerfPrep;
        parents: Array<AkPerfSpan,2>; parent_ids: Array<U64,2>;
        serial: U64; kind: U32; stamp: U64; cpu: Array<U64,16>; gpu: Array<U64,32>;
        work: U64; device: U64; status: I32; memory: AkPerfMemory; fps10: U64;
        present_ns: U64; present95: U64;
        pacing: Array<U64,5>; acquire_retries: U64; limit_ns: U64;
    }
    record AkPresentRate repr(C) {
        start: U64; last: U64; frames: U64; fps10: U64; started: Bool;
        interval: U64; p95: U64; intervals: Array<U64,240>;
    }
    record AkProfile repr(C) {
        export_id: U64; export_failed: Bool;
        rate: AkPresentRate; active: Bool; visible: Bool; frozen: Bool; tab: USize; selected: USize; origin: U64; total: U64; budget: U64;
        spans: Buffer<AkPerfSpan>; written: U64; samples: Buffer<AkPerfSample>; current: AkPerfSample;
        rss: AkPerfProcess; next_rss: U64; peak: AkPerfMemory; frames: U64; ticks: U64;
        first_frame: U64; slow: U64; gpu_frames: U64; missed: U64; last_gpu: I32; last_memory: AkPerfMemory;
    }
    record AkPerfSummary repr(C) {
        count: USize; devices: USize; p50: U64; p95: U64; p99: U64; peak: U64; worst: U64;
        gpu50: U64; gpu95: U64; gpu99: U64; gpu_peak: U64; gpu_worst: U64;
        cpu: Array<U64,16>; gpu: Array<U64,32>; hot_cpu: USize; hot_gpu: USize;
        growth: U64; rss_rises: USize; pressure: Bool; stalled: Bool; bound: U32;
    }

    fn ak_prof_name(device: Bool, id: USize) -> Utf8 {
        if device {
            if id >= 32 { return "Other"; }
            let names: Array<Utf8,32> = array<Array<Utf8,32>>("Upload","Coverage","Cull + VFX","Shadow","GBuffer","Lighting","Transparency",
                "AKARI","Bloom","Film","Tone + UI","Sprites + UI","Readback","Barrier","Forward","Post",
                "RT build","RTGI","Probes","Weather","Reflections","AMD FSR","Exposure","Lens","DOF","Glare",
                "AKARI prepare","AKARI filter","AKARI temporal","AKARI atlas","Light grid","Caustics");
            return names[id];
        }
        if id >= 16 && id < 21 {
            let details: Array<Utf8,5> = array<Array<Utf8,5>>("Fence wait","Frame limiter","Event wait","Acquire","Queue present");
            return details[id-16];
        }
        if id >= 16 { return "Other"; }
        let names: Array<Utf8,16> = array<Array<Utf8,16>>("Level","Streaming","Simulation","Audio + Timeline","UI","Scene preparation",
            "Record","Submit","GPU wait","Readback","Raster","Editor","Present","AKARI","Film + grade","Vulkan setup");
        return names[id];
    }

    fn ak_prof_reason(code: U32) -> Utf8 {
        let labels: Array<Utf8,8> = array<Array<Utf8,8>>("Within budget","CPU","GPU","Fence wait","Present","Streaming","Readback","Vulkan setup");
        return labels[cast<USize>(code)];
    }

    fn ak_prof_kb(data_: Slice<U8>, name: Slice<U8>) -> U64 {
        let mut i: USize = 0;
        while i+len(name) < len(data_) {
            if ak_text_equal(slice(&data_,i,len(name)),name) {
                i = i+len(name);
                while i < len(data_) && (data_[i] == 32 || data_[i] == 9) { i = i+1; }
                let at: USize = i;
                while i < len(data_) && data_[i] >= 48 && data_[i] <= 57 { i = i+1; }
                let n: AkTextNumber = ak_text_number(slice(&data_,at,i-at),10);
                if n.valid && n.value <= U64(18014398509481983) { return n.value*1024; }
                return 0;
            }
            while i < len(data_) && data_[i] != 10 { i = i+1; }
            i = i+1;
        }
        return 0;
    }

    fn ak_prof_process() -> AkPerfProcess {
        let mut usage: AkPerfProcess = zero<AkPerfProcess>();
        if os_path_separator(U8(92)) {
            let lib: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            if !os_library_is_open(&lib) || size_of<USize>() != 8 { return usage; }
            unsafe {
                let current: RawFnPtr = os_library_procedure(&lib,utf8_bytes("GetCurrentProcess"));
                let counters: RawFnPtr = os_library_procedure(&lib,utf8_bytes("K32GetProcessMemoryInfo"));
                if current == zero<RawFnPtr>() || counters == zero<RawFnPtr>() { return usage; }
                let mut values: Buffer<U8> = buffer<U8>(80);
                let process: OpaqueHandle = call_trusted(GetCurrentProcess,current);
                if call_trusted(K32GetProcessMemoryInfo,counters,process,data(&mut values),80) != 0 {
                    usage.rss = read_le<U64>(&values,16); usage.peak = read_le<U64>(&values,8);
                    usage.private_ = read_le<U64>(&values,72);
                }
            }
        } else {
            let mut reader: OsReader = os_open_reader(utf8_bytes("/proc/self/status"));
            if reader.status != 0 { return usage; }
            let mut buf: Buffer<U8> = buffer<U8>(4096);
            let step: OsReadStep = os_read_chunk(&mut reader,&mut buf);
            if step.status == 0 {
                let input: Slice<U8> = slice(&buf,0,step.count);
                usage.rss = ak_prof_kb(input,utf8_bytes("VmRSS:"));
                usage.peak = ak_prof_kb(input,utf8_bytes("VmHWM:"));
            }
        }
        return usage;
    }

    // Count intervals between successful presentations using wall time.
    // Sampling simulation ticks or reciprocal CPU/GPU costs overstates throughput.
    fn ak_prof_present(p: &mut AkProfile, now: U64) -> Unit {
        if !p.active || p.frozen { return; }
        let r: &mut AkPresentRate = &mut p.rate;
        if !r.started || now < r.last || now-r.last > 2000000000 {
            *r = zero<AkPresentRate>();
            r.start = now; r.last = now; r.started = true;
            return;
        }
        r.interval = now-r.last;
        r.intervals[cast<USize>(r.frames%240)] = r.interval;
        r.last = now;
        r.frames = r.frames+1;
        let elapsed: U64 = now-r.start;
        if elapsed < 500000000 { return; }
        r.fps10 = (r.frames*10000000000+elapsed/2)/elapsed;
        // Same half-second window as FPS, bounded to the latest 240 intervals.
        let mut count: USize = 240;
        if r.frames < 240 { count = cast<USize>(r.frames); }
        let mut times: Array<U64,240> = zero<Array<U64,240>>();
        for i in 0..count { ak_prof_insert(&mut times,i,r.intervals[i]); }
        r.p95 = times[(count*95+99)/100-1];
        r.frames = 0; r.start = now;
    }

    fn ak_prof_open(p: &mut AkProfile, budget: U64) -> Unit {
        if !p.active || p.frozen { p.rate = zero<AkPresentRate>(); }
        p.active = true; p.frozen = false; p.budget = budget;
        if p.budget == 0 { p.budget = 16666667; }
        if p.origin == 0 { p.origin = os_monotonic_ns(); }
    }

    fn ak_prof_serial(p: &AkProfile) -> U64 {
        if !p.active || p.frozen { return 0; }
        return p.total+1;
    }

    fn ak_prof_clock(serial: U64) -> U64 {
        if serial == 0 { return 0; }
        return os_monotonic_ns();
    }

    fn ak_prof_start(p: &AkProfile) -> U64 { return ak_prof_clock(ak_prof_serial(p)); }

    fn ak_prof_span(p: &mut AkProfile, span: AkPerfSpan) -> Unit {
        if span.ns == 0 || span.start < p.origin || span.group >= 32 || (!span.gpu && span.group >= 21) { return; }
        let at: USize = cast<USize>(p.written%8192);
        if at == len(&p.spans) { push(&mut p.spans,span); }
        else { p.spans[at] = span; }
        p.written = p.written+1;
    }

    // Pacing events overlap Present or occur outside CPU work. Never sum
    // them into work. Deferred queue calls belong to their submitted sample.
    fn ak_prof_pacing(p: &mut AkProfile, serial: U64, kind: USize, start: U64) -> Unit {
        if serial == 0 || !p.active || p.frozen || start == 0 || kind >= 5 { return; }
        let elapsed: U64 = saturating_sub(os_monotonic_ns(),start);
        if serial == p.total+1 {
            p.current.pacing[kind] = saturating_add(p.current.pacing[kind],elapsed);
        } else {
            let i: USize = cast<USize>((serial-1)%240);
            if i >= len(&p.samples) || p.samples[i].serial != serial { return; }
            p.samples[i].pacing[kind] = saturating_add(p.samples[i].pacing[kind],elapsed);
        }
        if elapsed >= 50000 { ak_prof_span(p,AkPerfSpan(start,elapsed,serial,16+kind,false)); }
    }

    fn ak_prof_deferred_present(p: &mut AkProfile, serial: U64, now: U64) -> Unit {
        ak_prof_present(p,now);
        if serial == 0 || !p.active || p.frozen { return; }
        let i: USize = cast<USize>((serial-1)%240);
        if i >= len(&p.samples) || p.samples[i].serial != serial { return; }
        p.samples[i].present_ns = p.rate.interval;
        p.samples[i].present95 = p.rate.p95;
        p.samples[i].fps10 = p.rate.fps10;
    }

    fn ak_prof_cpu(p: &mut AkProfile, group: USize, start: U64, ns: U64) -> Unit {
        if start == 0 || ns == 0 || group >= 16 || !p.active || p.frozen { return; }
        p.current.cpu[group] = saturating_add(p.current.cpu[group],ns);
        p.current.work = saturating_add(p.current.work,ns);
        let item: AkPerfSpan = AkPerfSpan(start,ns,p.total+1,group,false);
        ak_prof_span(p,item);
        // A busy GPU can wrap the span ring before the frame history wraps.
        if group == 5 && start >= p.origin {
            for i in 0..2 {
                if p.current.parent_ids[i] != 0 { continue; }
                p.current.parents[i] = item; p.current.parent_ids[i] = p.written;
                break;
            }
        }
    }
    fn ak_prof_end(p: &mut AkProfile, group: USize, start: U64) -> Unit {
        if start != 0 { ak_prof_cpu(p,group,start,saturating_sub(os_monotonic_ns(),start)); }
    }
    fn ak_prof_draw_end(d: &mut AkPerfDraw, group: USize, start: U64) -> U64 {
        if start == 0 || group >= 16 { return 0; }
        let now: U64 = os_monotonic_ns();
        if d.used < 16 {
            d.ids[d.used] = group; d.starts[d.used] = start;
            d.ns[d.used] = saturating_sub(now,start); d.used = d.used+1;
        }
        return now;
    }

    fn ak_prof_apply(sample: &mut AkPerfSample, gpu: &AkPerfGpu) -> Unit {
        sample.status = gpu.status;
        if gpu.status != 3 { return; }
        sample.device = gpu.total;
        for i in 0..gpu.count {
            let id: USize = gpu.ids[i];
            if id >= len(&sample.gpu) { continue; }
            sample.gpu[id] = sample.gpu[id]+gpu.ns[i];
        }
    }

    // Window queries complete after their originating CPU frame. Match by serial, never by polling time.
    fn ak_prof_gpu(p: &mut AkProfile, gpu: &AkPerfGpu) -> Unit {
        if gpu.serial == 0 || gpu.status == 0 || gpu.status == 2 { return; }
        if gpu.serial == p.total+1 {
            if p.current.status == 3 { return; }
            ak_prof_apply(&mut p.current,gpu);
        } else {
            let slot: USize = cast<USize>((gpu.serial-1)%240);
            if slot >= len(&p.samples) || p.samples[slot].serial != gpu.serial { p.missed = p.missed+1; return; }
            if p.samples[slot].status == 3 { return; }
            if p.samples[slot].work <= p.budget && gpu.total > p.budget { p.slow = p.slow+1; }
            ak_prof_apply(&mut p.samples[slot],gpu);
        }
        p.last_gpu = gpu.status;
        if gpu.status != 3 { if gpu.status < 0 { p.missed = p.missed+1; } return; }
        p.gpu_frames = p.gpu_frames+1;
        let mut at: U64 = gpu.anchor;
        for i in 0..gpu.count {
            ak_prof_span(p,AkPerfSpan(at,gpu.ns[i],gpu.serial,gpu.ids[i],true));
            at = saturating_add(at,gpu.ns[i]);
        }
    }

    fn ak_prof_ecs(p: &mut AkProfile, jobs: AkJobStats) -> Unit {
        if !p.active || p.frozen || jobs.ranges == 0 { return; }
        let ecs: &mut AkJobStats = &mut p.current.memory.ecs;
        ecs.lanes = jobs.lanes; ecs.ranges = ecs.ranges+jobs.ranges;
        ecs.items = ecs.items+jobs.items; ecs.waves = ecs.waves+jobs.waves;
        ecs.changes = ecs.changes+jobs.changes;
    }

    fn ak_prof_draw(p: &mut AkProfile, d: &AkPerfDraw) -> Unit {
        if d.serial == 0 || d.serial != ak_prof_serial(&*p) { return; }
        p.current.prep = d.prep;
        for i in 0..d.used { ak_prof_cpu(p,d.ids[i],d.starts[i],d.ns[i]); }
        {
            let m: &mut AkPerfMemory = &mut p.current.memory;
            m.visibility = d.memory.visibility;
            m.shadows = d.memory.shadows;
            m.textures = d.memory.textures;
            m.jobs = d.memory.jobs; m.slots = d.memory.slots; m.prepared = d.memory.prepared;
            m.vk = d.memory.vk; m.local = d.memory.local; m.host = d.memory.host;
            m.images = d.memory.images; m.buffers = d.memory.buffers; m.blocks = d.memory.blocks;
            m.upload = d.memory.upload; m.vertices = d.memory.vertices; m.batches = d.memory.batches; m.triangles = d.memory.triangles;
        }
        p.current.status = d.gpu.status;
        if d.gpu.status != 2 { p.current.status = 0; ak_prof_gpu(p,&d.gpu); }
    }

    fn ak_prof_commit(p: &mut AkProfile, kind: U32) -> Unit {
        if !p.active || p.frozen { return; }
        let now: U64 = os_monotonic_ns();
        if now >= p.next_rss || (p.frames == 0 && kind != 0) {
            p.rss = ak_prof_process(); p.next_rss = now+250000000;
        }
        p.current.stamp = now; p.current.serial = p.total+1; p.current.kind = kind;
        // Between ticks renders reuse the last snapshot. Stop must retire it even when the editor no longer ticks.
        if kind == 2 && !p.current.prep.play {
            if p.current.memory.lod.mode != 0 { p.current.memory.lod = zero<AkPerfSimLod>(); }
            if p.current.memory.ai.agents != 0 { p.current.memory.ai = zero<AkPerfAi>(); }
            p.current.memory.spatial = zero<AkPerfSpatial>();
        }
        p.current.memory.process = p.rss;
        p.current.fps10 = p.rate.fps10;
        p.current.present_ns = p.rate.interval; p.current.present95 = p.rate.p95;
        if kind == 0 { p.ticks = p.ticks+1; }
        else if kind != 3 {
            if p.frames == 0 { p.first_frame = p.current.serial; }
            p.frames = p.frames+1;
        }
        let m: AkPerfMemory = p.current.memory;
        if m.vk > p.peak.vk { p.peak.vk = m.vk; }
        if m.resident > p.peak.resident { p.peak.resident = m.resident; }
        if m.staging > p.peak.staging { p.peak.staging = m.staging; }
        if m.arena > p.peak.arena { p.peak.arena = m.arena; }
        if m.process.peak > p.peak.process.peak { p.peak.process.peak = m.process.peak; }
        if m.failures > p.peak.failures { p.peak.failures = m.failures; }
        if kind != 3 && (p.current.work > p.budget || p.current.device > p.budget) { p.slow = p.slow+1; }
        let slot: USize = cast<USize>(p.total%240);
        if slot == len(&p.samples) { push(&mut p.samples,p.current); }
        else { p.samples[slot] = p.current; }
        p.last_memory = m;
        p.total = p.total+1; p.current = zero<AkPerfSample>();
        p.current.memory = m;
        p.current.memory.jobs = zero<AkJobStats>(); p.current.memory.ecs = zero<AkJobStats>();
        p.current.memory.visibility = zero<AkPerfVisibility>();
        p.current.memory.shadows = zero<AkPerfShadows>();
        p.current.memory.textures = zero<AkPerfTextures>();
        p.current.memory.prepared = 0;
    }

    fn ak_prof_insert(values: &mut Array<U64,240>, at: USize, value: U64) -> Unit {
        let mut j: USize = at;
        while j > 0 && values[j-1] > value { values[j] = values[j-1]; j = j-1; }
        values[j] = value;
    }
    fn ak_prof_at(p: &AkProfile, i: USize) -> USize {
        return (cast<USize>(p.total%240)+240-len(&p.samples)+i)%240;
    }
    fn ak_prof_summary(p: &AkProfile) -> AkPerfSummary { return ak_prof_window(p,false); }

    fn ak_prof_window(p: &AkProfile, warm: Bool) -> AkPerfSummary {
        let mut r: AkPerfSummary = zero<AkPerfSummary>();
        let mut cpu: Array<U64,240> = zero<Array<U64,240>>();
        let mut gpu: Array<U64,240> = zero<Array<U64,240>>();
        let mut first: U64 = 0; let mut last: U64 = 0;
        let mut frames: Bool = false; let mut ticks: Bool = false;
        for i in 0..len(&p.samples) {
            let kind: U32 = p.samples[i].kind;
            if kind == 1 || kind == 2 { frames = true; break; }
            if kind == 0 { ticks = true; }
        }
        for i in 0..len(&p.samples) {
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            if s.memory.process.rss != 0 {
                if first == 0 { first = s.memory.process.rss; }
                if last != 0 && s.memory.process.rss > last { r.rss_rises = r.rss_rises+1; }
                if s.memory.process.rss < last { r.rss_rises = 0; }
                last = s.memory.process.rss;
            }
            if s.memory.limit != 0 && s.memory.resident >= s.memory.limit-s.memory.limit/10 { r.pressure = true; }
            if (s.kind == 3 && (frames || ticks)) || (s.kind == 0 && frames) { continue; }
            if warm && (!frames || s.serial == p.first_frame) { continue; }
            ak_prof_insert(&mut cpu,r.count,s.work); r.count = r.count+1;
            if s.work >= r.peak { r.peak = s.work; r.worst = s.serial; }
            if s.status == 3 {
                ak_prof_insert(&mut gpu,r.devices,s.device); r.devices = r.devices+1;
                if s.device >= r.gpu_peak { r.gpu_peak = s.device; r.gpu_worst = s.serial; }
            }
            for j in 0..16 { r.cpu[j] = saturating_add(r.cpu[j],s.cpu[j]); }
            for j in 0..32 { r.gpu[j] = saturating_add(r.gpu[j],s.gpu[j]); }
        }
        r.growth = saturating_sub(last,first);
        if r.count != 0 {
            r.p50 = cpu[(r.count-1)/2]; r.p95 = cpu[(r.count*95-1)/100]; r.p99 = cpu[(r.count*99-1)/100];
        }
        if r.devices != 0 {
            r.gpu50 = gpu[(r.devices-1)/2]; r.gpu95 = gpu[(r.devices*95-1)/100]; r.gpu99 = gpu[(r.devices*99-1)/100];
        }
        for i in 1..16 {
            if r.cpu[i] > r.cpu[r.hot_cpu] { r.hot_cpu = i; }
        }
        for i in 1..32 {
            if r.gpu[i] > r.gpu[r.hot_gpu] { r.hot_gpu = i; }
        }
        r.stalled = r.hot_cpu == 8 && r.cpu[8] != 0;
        if r.p95 > p.budget {
            r.bound = 1;
            if r.stalled { r.bound = 3; }
            if r.hot_cpu == 12 { r.bound = 4; }
            if r.hot_cpu == 9 { r.bound = 6; }
            if r.hot_cpu == 15 { r.bound = 7; }
            if r.hot_cpu == 1 || r.hot_cpu == 0 { r.bound = 5; }
        }
        if r.gpu95 > p.budget && (r.gpu95 >= r.p95 || r.stalled) { r.bound = 2; }
        return r;
    }
}
