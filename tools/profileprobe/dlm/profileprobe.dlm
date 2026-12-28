module ak.profileprobe
import ak.vk_render
import ak.vk_transparency
import ak.text
import ak.vk_profile
import ak.profile_view
import ak.frame_wait

native {
    fn bench(label: Utf8, start: U64) -> Unit {
        let ns: U64 = os_monotonic_ns()-start;
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(label));
        ak_text_unsigned(&mut line,ns); push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
    }

    fn batches() -> I32 {
        let mut library: AkMeshLibrary = ak_mesh_library();
        let mut e: AkEntity = zero<AkEntity>();
        e.components = 17;
        e.transform.value.scale = AkVec3(1.0,1.0,1.0);
        let mut cam: AkRasterCamera = zero<AkRasterCamera>();
        cam.view.w = 1.0;
        let n: USize = 4096;
        let material: AkMeshMaterial = library.materials[0];
        for i in 0..n {
            push(&mut library.materials,material);
            push(&mut library.bindings,AkMeshBinding(1,1+((i*97)%n)));
        }
        let mut c: AkGpuCollector = ak_gpu_collector(&library);
        let start: U64 = os_monotonic_ns();
        for j in 0..4 {
            for i in 0..n { if !ak_gpu_collect(&mut c,&e,i,&library,cam) { return 11; } }
        }
        bench("materialNs=",start);
        if len(&c.buckets) != n || c.groups != n { return 12; }
        for i in 0..n {
            if len(&c.buckets[i].objects) != 4 || c.buckets[i].binding.material != library.bindings[i].material { return 13; }
        }
        return 0;
    }

    fn ordering() -> I32 {
        let n: USize = 65536;
        let mut list: Buffer<AkVkBlendDraw> = buffer<AkVkBlendDraw>(n);
        let mut quads: Buffer<AkSpriteQuad> = buffer<AkSpriteQuad>(n);
        let mut particles: Buffer<AkBillboard> = buffer<AkBillboard>(n);
        for i in 0..n {
            let z: F32 = cast<F32>(n-i);
            list[i] = AkVkBlendDraw(i,z);
            particles[i].center.z = z; particles[i].id = cast<U32>(i);
            quads[i].row = i;
        }
        let start: U64 = os_monotonic_ns();
        ak_vk_sort_blend(&mut list); ak_billboard_sort(&mut particles); ak_canvas_sort(&mut quads);
        bench("orderedNs=",start);
        for i in 0..n {
            if list[i].index != i || particles[i].id != cast<U32>(i) || quads[i].row != i { return 14; }
            let z: F32 = cast<F32>((i*37)%199);
            list[i].depth = z; particles[i].center.z = z; quads[i].layer = cast<I32>(z);
        }
        let mixed: U64 = os_monotonic_ns();
        ak_vk_sort_blend(&mut list); ak_billboard_sort(&mut particles); ak_canvas_sort(&mut quads);
        bench("mixedNs=",mixed);
        for i in 1..n {
            if ak_canvas_after(quads[i-1],quads[i]) || list[i].depth > list[i-1].depth ||
                (list[i].depth == list[i-1].depth && list[i].index <= list[i-1].index) ||
                particles[i].id != cast<U32>(list[i].index) { return 15; }
        }
        return 0;
    }

    fn timing() -> I32 {
        if ak_vk_timer_delta(100,136,64,0.5) != 18 || ak_vk_timer_delta(4294967294,1,32,2.0) != 6 ||
            ak_vk_timer_delta(U64(18446744073709551614),2,64,1.0) != 4 ||
            ak_vk_timer_delta(1,2,65,1.0) != 0 || ak_vk_timer_delta(9,8,0,1.0) != 0 ||
            ak_vk_timer_delta(1,2,32,0.0) != 0 { return 20; }
        let mut p: AkProfile = zero<AkProfile>();
        ak_prof_commit(&mut p,1);
        if ak_prof_start(&p) != 0 || p.total != 0 || len(&p.samples) != 0 || len(&p.spans) != 0 { return 21; }
        ak_prof_open(&mut p,100);
        let t: U64 = p.origin;
        ak_prof_cpu(&mut p,0,t,9999); ak_prof_commit(&mut p,3);
        ak_prof_cpu(&mut p,2,t,700); ak_prof_commit(&mut p,0);
        for i in 0..100 {
            ak_prof_cpu(&mut p,8,t,cast<U64>(i)+1);
            ak_prof_commit(&mut p,1);
        }
        let r: AkPerfSummary = ak_prof_summary(&p);
        if r.count != 100 || r.p50 != 50 || r.p95 != 95 || r.p99 != 99 || r.peak != 100 || r.worst != 102 ||
            !r.stalled || r.devices != 0 || p.slow != 1 || p.frames != 100 || p.ticks != 1 { return 22; }
        let warm: AkPerfSummary = ak_prof_window(&p,true);
        if warm.count != 99 || warm.p50 != 51 { return 23; }
        let mut g: AkPerfGpu = zero<AkPerfGpu>();
        g.status = 3; g.serial = 101; g.anchor = t+1; g.count = 3;
        g.ids[0] = 4; g.ids[1] = 8; g.ids[2] = 8;
        g.ns[0] = 30; g.ns[1] = 60; g.ns[2] = 81; g.total = 171;
        ak_prof_gpu(&mut p,&g); ak_prof_gpu(&mut p,&g);
        let late: AkPerfSummary = ak_prof_summary(&p);
        if late.devices != 1 || late.gpu95 != 171 || late.gpu[8] != 141 || late.gpu_worst != 101 || late.bound != 2 ||
            late.hot_gpu != 8 || p.samples[101].device != 0 || p.gpu_frames != 1 || p.slow != 2 { return 24; }
        if !ak_prof_key(&mut p,0x1ffc9,true) || !ak_prof_key(&mut p,0x1ffc8,true) { return 25; }
        for i in 0..300 { ak_prof_key(&mut p,0x1ff51,true); }
        ak_prof_cpu(&mut p,4,t,500); ak_prof_commit(&mut p,1);
        if p.total != 102 || ak_prof_serial(&p) != 0 || p.selected != 101 || p.current.work != 0 { return 26; }
        if !ak_prof_key(&mut p,0x1ff53,true) || p.selected != 100 || !ak_prof_key(&mut p,0x1ffc8,true) { return 27; }
        for i in 0..252 {
            for j in 0..33 { ak_prof_cpu(&mut p,2,t+cast<U64>(j),1); }
            ak_prof_commit(&mut p,0);
        }
        ak_prof_gpu(&mut p,&g);
        if p.missed != 1 || p.gpu_frames != 1 || len(&p.spans) != 8192 || len(&p.samples) != 240 ||
            p.samples[ak_prof_at(&p,0)].serial != 115 || p.samples[ak_prof_at(&p,239)].serial != 354 { return 28; }
        let ticks: AkPerfSummary = ak_prof_summary(&p);
        if ticks.count != 240 || ticks.devices != 0 || ticks.p50 != 33 || ticks.hot_cpu != 2 { return 29; }
        let mut hud: AkHud = zero<AkHud>();
        for i in 0..5 {
            if p.tab != i { return 30; }
            ak_prof_overlay(&mut hud,&p,324,270);
            if hud.layer.bounds.w == 0 || hud.layer.bounds.y+hud.layer.bounds.h > 270 { return 31; }
            ak_prof_key(&mut p,0x1ffc7,true);
        }
        ak_prof_overlay(&mut hud,&p,100,100);
        if hud.layer.bounds.w != 0 || !ak_prof_key(&mut p,0x1ffc9,false) || p.active || p.visible { return 32; }
        return 0;
    }

    fn memory() -> I32 {
        let mut state: AkResidency = zero<AkResidency>();
        let mut p: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut p,0);
        state.stream.manager.stats.bytes = 90; state.stream.manager.stats.peak = 99;
        state.stream.budget.resident = 100;
        state.stream.manager.memory.stats.allocated = 84; state.stream.manager.memory.stats.freed = 36;
        state.stream.manager.memory.stats.current = 48; state.stream.manager.memory.stats.peak = 64;
        state.stream.manager.memory.stats.failures = 1; state.stream.stats.failed = 3;
        ak_prof_stream(&mut p,&state);
        let mut sample: AkPerfDraw = zero<AkPerfDraw>();
        sample.serial = 1; sample.memory.vk = 1024; sample.memory.buffers = 1024;
        sample.memory.blocks = 1; sample.memory.host = 1024; sample.memory.local = 1024;
        ak_prof_draw(&mut p,&sample);
        ak_prof_commit(&mut p,1);
        let r: AkPerfSummary = ak_prof_summary(&p);
        let m: AkPerfMemory = p.last_memory;
        if !r.pressure || p.peak.resident != 99 || p.peak.staging != 64 || p.peak.failures != 4 || p.peak.vk != 1024 ||
            m.allocated-m.freed != m.staging || m.blocks != 1 || m.local != m.vk || m.host != m.vk || m.buffers != 1024 { return 33; }
        let mut d: AkPerfDraw = zero<AkPerfDraw>();
        d.serial = 2; d.gpu.status = 1; d.gpu.serial = 2;
        ak_prof_draw(&mut p,&d); ak_prof_commit(&mut p,1);
        if p.samples[1].status != 1 || p.gpu_frames != 0 || p.last_gpu != 1 { return 34; }
        return 0;
    }

    fn ai_batches() -> Bool {
        let mut p: AkProfile = zero<AkProfile>();
        let mut ai: AkAiWorld = zero<AkAiWorld>();
        ak_prof_open(&mut p,0); p.visible = true;
        resize(&mut ai.minds,256);
        ai.batch.stats = AkAiBatchStats(AkJobStats(4,12,300,2,0),240,100,20,7,180,3);
        ai.batch.waves = 40; ai.batch.evaluated = U64(4294967301); ai.batch.moved = 1000; ai.batch.ordered = 15;
        ak_prof_ai(&mut p,&ai);
        ak_prof_commit(&mut p,0);
        let s: AkPerfAi = p.last_memory.ai;
        if s.agents != 256 || s.lanes != 4 || s.ranges != 12 || s.items != 300 || s.waves != 2 || s.active != 240 ||
            s.decisions != 100 || s.follows != 20 || s.ordered != 7 || s.motion != 180 || s.messages != 3 ||
            s.total_waves != 40 || s.total_decisions != ai.batch.evaluated || s.total_motion != 1000 || s.total_ordered != 15 { return false; }
        // Render-only frames hold the last tick. Stop retires counters without rewriting the ring.
        let mut hud: AkHud = zero<AkHud>();
        p.current.prep.play = true; p.current.memory.lod.mode = 1;
        ak_prof_commit(&mut p,2);
        ak_prof_overlay(&mut hud,&p,324,270);
        if hud.layer.bounds.w == 0 || hud.layer.bounds.y+hud.layer.bounds.h > 270 { return false; }
        ak_prof_commit(&mut p,2);
        if p.samples[1].memory.ai.ranges != 12 || p.last_memory.ai.agents != 0 { return false; }
        ai.batch.stats = zero<AkAiBatchStats>();
        ak_prof_ai(&mut p,&ai);
        if p.current.memory.ai.agents != 256 || p.current.memory.ai.ranges != 0 { return false; }
        resize(&mut ai.minds,0);
        ak_prof_ai(&mut p,&ai);
        let mut out: Buffer<U8> = buffer<U8>(0);
        ak_prof_ai_metrics(&mut out,p.current.memory.ai,false);
        ak_prof_ai_metrics(&mut out,p.current.memory.ai,true);
        return len(&out) == 0 && p.samples[0].memory.ai.total_decisions == U64(4294967301);
    }

    fn spatial_queries() -> Bool {
        let mut p: AkProfile = zero<AkProfile>();
        let mut physics: AkPhysicsWorld = zero<AkPhysicsWorld>();
        let mut ai: AkAiWorld = zero<AkAiWorld>();
        let mut hud: AkHud = zero<AkHud>();
        // A script-only scene still reports the collider tree.
        resize(&mut physics.query.tree.nodes,15);
        physics.query.tree.builds = 3; physics.query.tree.refits = U64(4294967301);
        ak_prof_open(&mut p,0); p.visible = true;
        ak_prof_spatial(&mut p,&physics,&ai);
        ak_prof_commit(&mut p,0);
        let index: AkPerfSpatial = p.last_memory.spatial;
        if !ak_prof_spatial_active(index) || index.nodes != 15 || index.builds != 3 || index.refits != U64(4294967301) || index.checks != 0 { return false; }
        ak_prof_overlay(&mut hud,&p,540,300);
        resize(&mut ai.minds,64); resize(&mut ai.vision.tree.nodes,7);
        ai.vision.tree.builds = 2;
        ai.vision.stats.checks = 120; ai.vision.stats.hits = 90; ai.vision.stats.invalid = 6;
        ai.vision.stats.rays = 26; ai.vision.stats.candidates = 37; ai.vision.stats.volumes = 19; ai.vision.stats.linear = 4;
        let start: U64 = p.origin;
        for i in 0..4 { ak_prof_cpu(&mut p,i,start,cast<U64>(i+1)*1000000); }
        p.current.memory.lod.mode = 1; p.current.prep.play = true;
        ak_prof_ai(&mut p,&ai); ak_prof_spatial(&mut p,&physics,&ai);
        ak_prof_commit(&mut p,2);
        let s: AkPerfSpatial = p.last_memory.spatial;
        if s.sight_nodes != 7 || s.sight_builds != 2 || s.checks != 120 || s.hits != 90 || s.invalid != 6 ||
            s.rays != 26 || s.candidates != 37 || s.volumes != 19 || s.linear != 4 { return false; }
        p.frozen = true; ai.vision.stats.hits = 91;
        ak_prof_spatial(&mut p,&physics,&ai);
        ak_prof_overlay(&mut hud,&p,324,270);
        if hud.layer.bounds.w == 0 || hud.layer.bounds.y+hud.layer.bounds.h > 270 || p.current.memory.spatial.hits != 90 { return false; }
        p.frozen = false;
        ak_prof_commit(&mut p,2);
        let mut out: Buffer<U8> = buffer<U8>(0);
        ak_prof_spatial_metrics(&mut out,p.last_memory.spatial,true);
        ak_prof_spatial_metrics(&mut out,p.last_memory.spatial,false);
        return len(&out) == 0 && p.samples[0].memory.spatial.checks == 0 && p.samples[1].memory.spatial.hits == 90;
    }

    fn simulation_lod() -> Bool {
        let mut world: AkWorld = zero<AkWorld>();
        let mut p: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut p,0); p.visible = true;
        // Scheduling does not require any WORLD2 streaming or simulation sources.
        world.sim_policy.mode = 1;
        world.schedule.tick = 123;
        world.schedule.executed = U64(4294967301);
        world.schedule.stats.near_ = 2; world.schedule.stats.background = 3;
        world.schedule.stats.due = 5; world.schedule.stats.ran = 4;
        world.schedule.stats.deferred = 1; world.schedule.stats.waiting = 2;
        ak_prof_regions(&mut p,&world);
        ak_prof_commit(&mut p,0);
        let s: AkPerfSimLod = p.last_memory.lod;
        let cfg: AkSimPolicy = ak_sim_policy(world.sim_policy);
        if s.mode != 1 || s.budget != cast<U64>(cfg.budget) || s.path_budget != cast<U64>(cfg.paths) ||
            s.tick != 123 || s.near_ != 2 || s.background != 3 || s.ran+s.deferred != s.due ||
            s.ran != 4 || s.waiting != 2 || s.executed != world.schedule.executed { return false; }
        let mut hud: AkHud = zero<AkHud>();
        ak_prof_overlay(&mut hud,&p,324,270);
        if hud.layer.bounds.w == 0 { return false; }
        p.current.prep.play = true;
        ak_prof_commit(&mut p,2);
        ak_prof_commit(&mut p,2);
        if p.samples[1].memory.lod.tick != 123 || p.last_memory.lod.mode != 0 { return false; }
        ak_prof_regions(&mut p,&world);
        world.sim_policy.mode = 0;
        ak_prof_regions(&mut p,&world);
        let mut out: Buffer<U8> = buffer<U8>(0);
        ak_prof_lod_metrics(&mut out,p.current.memory.lod,true);
        ak_prof_lod_metrics(&mut out,p.current.memory.lod,false);
        return len(&out) == 0 && p.samples[0].memory.lod.tick == 123;
    }

    fn presentation() -> Bool {
        let mut p: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut p,0);
        for i in 0..26 {
            ak_prof_present(&mut p,1000000000+cast<U64>(i)*20000000);
            ak_prof_commit(&mut p,0);
        }
        if p.rate.fps10 != 500 || p.frames != 0 || p.rate.p95 != 20000000 ||
            p.samples[25].present_ns != 20000000 || p.samples[25].present95 != 20000000 { return false; }
        p.frozen = true; ak_prof_present(&mut p,2200000000);
        if p.rate.last != 1500000000 { return false; }
        p.frozen = false; ak_prof_present(&mut p,4000000000);
        if p.rate.fps10 != 0 || p.rate.interval != 0 || p.rate.p95 != 0 { return false; }
        ak_prof_present(&mut p,100000000);
        for i in 1..31 { ak_prof_present(&mut p,100000000+cast<U64>(i)*16666667); }
        if p.rate.fps10 != 600 || p.rate.p95 != 16666667 { return false; }
        let mut now: U64 = p.rate.last;
        for j in 0..20 {
            if j < 2 { now = now+70000000; } else { now = now+20000000; }
            ak_prof_present(&mut p,now);
        }
        if p.rate.fps10 != 400 || p.rate.interval != 20000000 || p.rate.p95 != 70000000 { return false; }
        let mut timing: AkFrameTiming = zero<AkFrameTiming>();
        timing.fixed_delta = 0.015625; timing.accumulator = 0.0078125;
        let next: U64 = ak_frame_tick_deadline(1000,timing,0.5);
        if next != 15626000 || ak_frame_tick_deadline(1000,timing,0.0) != 0 ||
            ak_frame_wait_ns(8,next,15625000) != 1000 || ak_frame_wait_ns(8,next,16000000) != 0 ||
            ak_frame_wait_ns(1,next,1000) != 1000000 || ak_frame_wait_ns(0,0,1000) != 0 { return false; }
        let cfg: AkClockConfig = ak_clock_config(AkClockConfig(1.0/60.0,0.25,8));
        let mut fixed: AkFrameTiming = ak_clock_reset(cfg);
        if ak_frame_tick_deadline(1000,fixed,1.0) != 16667667 { return false; }
        fixed.accumulator = 0.004;
        if ak_frame_tick_deadline(1000,fixed,1.0) != 12667667 { return false; }
        fixed.accumulator = fixed.fixed_delta-0.00000000005;
        if ak_frame_tick_deadline(1000,fixed,1.0) != 1001 { return false; }
        if ak_frame_tick_deadline(18446744073709551615,fixed,1.0) != 18446744073709551615 { return false; }
        fixed.accumulator = fixed.fixed_delta;
        if ak_frame_tick_deadline(1000,fixed,1.0) != 1000 { return false; }
        fixed.accumulator = 0.0;
        if ak_frame_tick_deadline(1000,fixed,0.1) != 0 || ak_frame_tick_deadline(1000,fixed,0.0) != 0 { return false; }
        for i in 0..100000 {
            let delta: F64 = cast<F64>((i*2731)%48000001)*0.000000001;
            let rate: F64 = 0.25+cast<F64>(i%30)*0.125;
            fixed = ak_clock_begin(fixed,cfg,delta);
            let left: F64 = (fixed.fixed_delta-fixed.accumulator)*1000000000.0/rate;
            let due: U64 = ak_frame_tick_deadline(1000,fixed,rate);
            if due < 1000 || abs(cast<F64>(due-1000)-left)>1.000001 { return false; }
        }
        let mut g: AkPerfGpu = zero<AkPerfGpu>();
        g.status = 3; g.count = 2; g.ids[0] = 16; g.ids[1] = 31;
        g.ns[0] = 100; g.ns[1] = 200; g.total = 300;
        ak_prof_apply(&mut p.current,&g); ak_prof_commit(&mut p,1);
        let r: AkPerfSummary = ak_prof_summary(&p);
        p.tab = 3; p.visible = true;
        let mut hud: AkHud = zero<AkHud>();
        ak_prof_overlay(&mut hud,&p,540,300);
        return r.hot_gpu == 31 && r.gpu[16] == 100 && r.gpu[31] == 200 && hud.layer.bounds.w != 0;
    }

    fn preparation() -> Bool {
        let mut p: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut p,0); p.visible = true; p.tab = 4;
        let t: U64 = p.origin;
        for i in 0..3 {
            let mut draw: AkPerfDraw = zero<AkPerfDraw>();
            draw.serial = ak_prof_serial(&p);
            draw.used = 2; draw.ids[0] = 5; draw.ids[1] = 5;
            draw.starts[0] = t; draw.starts[1] = t+2000;
            draw.ns[0] = 1000-cast<U64>(i)*100; draw.ns[1] = 100;
            draw.prep.starts[1] = t; draw.prep.ns[1] = draw.ns[0];
            draw.prep.starts[14] = t+2000; draw.prep.ns[14] = 100;
            ak_prof_draw(&mut p,&draw);
            if p.current.work != draw.ns[0]+100 || p.current.cpu[5] != p.current.work { return false; }
            ak_prof_commit(&mut p,2);
        }
        if !ak_prof_key(&mut p,0x1ffc8,true) || p.selected != 1 { return false; }
        let mut hud: AkHud = zero<AkHud>();
        ak_prof_overlay(&mut hud,&p,680,300);
        if hud.layer.bounds.w == 0 || !ak_prof_key(&mut p,0x1ff53,true) || p.selected != 0 { return false; }
        let trace: Buffer<U8> = ak_prof_json(&p);
        if len(&trace) == 0 || p.total != 3 || p.written != 6 { return false; }
        for i in 0..8187 { ak_prof_span(&mut p,AkPerfSpan(t+3000+cast<U64>(i),1,3,1,true)); }
        let early: Buffer<AkPerfSpan> = ak_prof_earlier_prep(&p);
        return len(&early) == 1 && early[0].serial == 1 && early[0].start == t && early[0].ns == 1000;
    }

    fn main() -> I32 {
        if !spatial_queries() { return 43; }
        if !ai_batches() { return 42; }
        if !simulation_lod() { return 41; }
        if !preparation() { return 40; }
        if !presentation() { return 39; }
        let clock: I32 = timing(); if clock != 0 { return clock; }
        let mem: I32 = memory(); if mem != 0 { return mem; }
        let code: I32 = batches(); if code != 0 { return code; }
        let order: I32 = ordering(); if order != 0 { return order; }
        os_console(utf8_bytes("Profile ring, percentiles, late Vulkan queries, memory, HUD and stable draw order passed\n"),false);
        return 0;
    }
}
