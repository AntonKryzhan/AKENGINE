module ak.jobsprobe
import ak.scene
import ak.vk_window
import std.native_os

native {
    fn job_error(status: AkVkStatus) -> Bool {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(status.operation));
        ak_text_append(&mut line,utf8_bytes(" failed "));
        ak_text_signed(&mut line,cast<I64>(status.result));
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),true);
        return false;
    }

    fn job_world(world: &mut AkWorld, lib: &mut AkMeshLibrary, n: USize) -> Bool {
        let mut t: AkEulerTransform = zero<AkEulerTransform>(); t.scale = AkVec3(1.0,1.0,1.0);
        world.post = ak_post_defaults();
        for i in 0..n {
            let id: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
            t.position = AkVec3(cast<F32>(i%32)-16.0,cast<F32>((i/32)%16)-8.0,cast<F32>(i/512)+28.0);
            t.rotation = AkVec3(cast<F32>(i%270),41.0,7.0);
            ak_ecs_set_transform(&mut world.entities[i],t);
            world.entities[i].components = 17;
            if i != 0 {
                let mut parent: U32 = 1;
                if i > 512 { parent = cast<U32>(i-511); }
                world.entities[i].family.parent = AkEntityId(parent,id.generation);
            }
            push(&mut lib.bindings,AkMeshBinding(1,0));
        }
        ak_jobs_prepare(&mut lib.workers,5,n);
        return ak_tree_build(world) && ak_tree_sync(world) == 0;
    }

    fn job_present() -> Bool {
        let auto_: U32 = ak_vk_present_request(utf8_bytes(""));
        let fifo: U32 = ak_vk_present_request(utf8_bytes("fifo"));
        let mailbox: U32 = ak_vk_present_request(utf8_bytes("mailbox"));
        let immediate: U32 = ak_vk_present_request(utf8_bytes("immediate"));
        return auto_ == ak_vk_present_request(utf8_bytes("auto")) &&
            ak_vk_present_choice(auto_,7) == 1 && ak_vk_present_choice(auto_,5) == 2 &&
            ak_vk_present_choice(mailbox,6) == 1 && ak_vk_present_choice(mailbox,5) == 2 &&
            ak_vk_present_choice(immediate,7) == 0 && ak_vk_present_choice(immediate,6) == 2 &&
            ak_vk_present_choice(fifo,7) == 2 && ak_vk_present_choice(0,0) == 2 &&
            ak_vk_present_choice(ak_vk_present_request(utf8_bytes("unknown")),7) == 2;
    }

    unsafe fn job_surface() -> Bool {
        let mut owner: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        if !job_world(&mut world,&mut lib,544) { return false; }
        let native_: Array<USize,5> = array<Array<USize,5>>(3,0,0,320,192);
        let opened: AkVkStatus = ak_vk_window_open(&mut owner,native_,&lib);
        if opened.result != 0 { return job_error(opened); }
        let live: &mut AkVkWindow = resource_get_mut(&mut owner[0]);
        let mut profile: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut profile,0);
        let layer: AkUiLayer = zero<AkUiLayer>();
        let mut size: VkExtent2D = VkExtent2D(320,192);
        let camera: AkRasterCamera = ak_raster_camera(&world,320,192,true);
        for i in 0..18 {
            if i == 2 { live.swap[0].reload_textures = true; }
            if i == 6 { size = VkExtent2D(288,180); }
            if i == 8 { live.swap[0].dirty = true; }
            if i == 10 { live.limit = 1; }
            if i == 12 { live.limit = 2; world.post.values[11] = 0.6; }
            if i == 14 { world.post = ak_post_defaults(); world.post.values[8] = 0.25; }
            if i == 16 { world.post = ak_post_defaults(); }
            let start: U64 = os_monotonic_ns();
            while true {
                let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,i%2 == 0,&layer,&mut profile);
                if status.result == 0 || status.result == 1000001003 { break; }
                if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 10000000000 { return job_error(status); }
            }
            let mut slots: USize = 2;
            if i >= 10 && i < 16 { slots = 1; }
            if len(&live.swap[0].frames) != slots || live.swap[0].cursor != (i+1)%slots ||
                profile.current.memory.slots != slots || profile.current.memory.jobs.ranges == 0 { return false; }
            if i == 3 && live.swap[0].refresh != 0 { return false; }
            ak_prof_commit(&mut profile,1);
        }
        let end: AkVkStatus = ak_vk_window_poll(live,&mut profile,true);
        if end.result != 0 { return job_error(end); }
        if profile.gpu_frames != 18 || profile.missed != 0 { return false; }
        for i in 0..18 { if profile.samples[i].status != 3 || profile.samples[i].serial != cast<U64>(i+1) { return false; } }
        return true;
    }

    fn job_graph() -> Bool {
        let mut graph: AkWorkGraph = zero<AkWorkGraph>();
        let a: USize = ak_work_add(&mut graph,0,66,2,1,6);
        let b: USize = ak_work_add(&mut graph,66,64,3,1,2);
        let c: USize = ak_work_add(&mut graph,130,16,1,1,1);
        let d: USize = ak_work_add(&mut graph,146,0,1,1,1);
        if ak_work_after(&mut graph,a,a) || ak_work_after(&mut graph,7,a) { return false; }
        if !ak_work_after(&mut graph,a,c) || !ak_work_after(&mut graph,b,c) ||
            !ak_work_after(&mut graph,a,c) || !ak_work_after(&mut graph,c,d) || len(&graph.edges) != 3 { return false; }
        let plan: AkJobPlan = ak_jobs_compile(&mut graph,32);
        if !plan.valid || len(&plan.waves) != 3 || len(&plan.slices) != 7 ||
            plan.slices[0].node != b || plan.slices[4].count != 2 || plan.slices[6].count != 0 { return false; }
        let mut fence: AkJobFence = zero<AkJobFence>();
        let first: AkJobWave = ak_jobs_issue(&plan,&mut fence);
        if first.count != 5 || first.items != 130 || !ak_jobs_join(&mut fence,4,true) { return false; }
        if ak_jobs_issue(&plan,&mut fence).count != 0 || !ak_jobs_join(&mut fence,1,true) { return false; }
        for i in 1..3 {
            let wave: AkJobWave = ak_jobs_issue(&plan,&mut fence);
            if wave.count != 1 || !ak_jobs_join(&mut fence,1,true) { return false; }
        }
        if !ak_jobs_done(&plan,fence) || ak_jobs_issue(&plan,&mut fence).count != 0 { return false; }
        fence = zero<AkJobFence>(); ak_jobs_issue(&plan,&mut fence);
        if ak_jobs_join(&mut fence,1,false) || ak_jobs_issue(&plan,&mut fence).count != 0 || ak_jobs_done(&plan,fence) { return false; }
        fence = zero<AkJobFence>(); ak_jobs_issue(&plan,&mut fence);
        if ak_jobs_join(&mut fence,6,true) || !fence.failed { return false; }
        if !ak_work_after(&mut graph,d,a) { return false; }
        let cycle: AkJobPlan = ak_jobs_compile(&mut graph,16);
        if cycle.valid { return false; }
        let mut empty: AkWorkGraph = zero<AkWorkGraph>();
        let invalid: AkJobPlan = ak_jobs_compile(&mut empty,0);
        if invalid.valid { return false; }
        ak_work_add(&mut empty,USize(18446744073709551615),2,1,1,1);
        let overflow: AkJobPlan = ak_jobs_compile(&mut empty,1);
        return !overflow.valid;
    }

    fn job_commands(workers: &AkFrameWorkers, camera: AkRasterCamera) -> Bool {
        let policy: AkGpuPolicy = zero<AkGpuPolicy>();
        let mut offsets: Buffer<U32> = buffer<U32>(0);
        let mut test: AkGpuPackTrial = zero<AkGpuPackTrial>();
        for phase in 0..3 {
            for i in 0..6 {
                if ak_gpu_pack_choose(&mut test,8192,phase+1) != (i%2 == 1) { return false; }
                let mut cost: U64 = 10000;
                if i%2 == 1 {
                    if phase == 0 { cost = 12500; } else if phase == 1 { cost = 9800; }
                    else { cost = 7000; }
                }
                if i == 3 { cost = 999999; }
                ak_gpu_pack_sample(&mut test,8192,cost);
            }
            if ak_gpu_pack_choose(&mut test,8192,phase+1) != (phase == 2) { return false; }
        }
        if ak_gpu_pack_choose(&mut test,16384,3) || test.step != 0 { return false; }
        ak_gpu_pack_sample(&mut test,16384,0);
        if ak_gpu_pack_choose(&mut test,16384,3) { return false; }
        test.step = 600;
        if ak_gpu_pack_choose(&mut test,16384,3) || test.step != 0 { return false; }
        // Both tail lengths, a full block, then a smaller serial packet.
        let sizes: Array<USize,4> = array<Array<USize,4>>(16384,8192,12288,17);
        for j in 0..4 {
            let n: USize = sizes[j];
            let mut stream: AkGpuStream = zero<AkGpuStream>();
            for i in 0..n {
                let mut e: AkGpuEmit = zero<AkGpuEmit>();
                e.source = i*16; e.count = i%17+1; e.choices = i*4;
                e.command = i*5; e.visible = i*32; e.first = i*13;
                e.range = AkGpuRange(cast<U32>(i*3),24,cast<I32>(i));
                e.lod = i%3; e.masks = i%2 == 0; e.cluster = i%5 != 0;
                if e.cluster {
                    e.bounds = AkAabb(AkVec3(-2.0,-0.5,0.25),AkVec3(1.5,3.5,cast<F32>(i+2)));
                    if i%3 == 1 { e.detail = 3; e.error = 0.25; e.detail_offset = cast<U32>(i); }
                } else if i%7 == 0 { e.lod = 4294967295; }
                push(&mut stream.jobs,e);
            }
            let mut serial: AkGpuPacket = zero<AkGpuPacket>();
            let mut parallel: AkGpuPacket = zero<AkGpuPacket>();
            ak_gpu_begin(&mut serial,1,camera);
            ak_gpu_begin(&mut parallel,1,camera);
            let mut stats: AkJobStats = zero<AkJobStats>();
            let mut trial: AkGpuPackTrial = zero<AkGpuPackTrial>();
            if ak_gpu_pack_choose(&mut trial,n,workers.lanes) { return false; }
            ak_gpu_pack_sample(&mut trial,n,500000);
            if !ak_gpu_finish(&mut serial,&stream,camera,policy) ||
                !ak_gpu_finish_frame(&mut parallel,&stream,camera,policy,workers,&mut offsets,&mut stats,&mut trial) ||
                len(&serial.words) != len(&parallel.words) || (stats.waves != 0) != (n >= 8192) ||
                (parallel.pack_lanes != 0) != (n >= 8192) { return false; }
            for k in 0..len(&serial.words) {
                if serial.words[k] != parallel.words[k] { return false; }
            }
        }
        return true;
    }

    fn job_ecs() -> Bool {
        let mut world: AkWorld = zero<AkWorld>();
        let mut ref_: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut serial: AkMeshLibrary = ak_mesh_library();
        let n: USize = 1537;
        if !job_world(&mut world,&mut lib,n) || !job_world(&mut ref_,&mut serial,n) { return false; }
        if !ak_jobs_configure(&mut serial.workers,0) || len(&serial.workers.pool) != 0 ||
            ak_jobs_configure(&mut lib.workers,17) || len(&lib.workers.pool) != 1 { return false; }
        let camera: AkRasterCamera = ak_raster_camera(&world,1280,720,true);
        if !job_commands(&lib.workers,camera) { return false; }
        for i in 0..8 {
            let mut t: AkEulerTransform = world.entities[0].transform.value;
            t.rotation.x = cast<F32>(i+2);
            ak_ecs_set_transform(&mut world.entities[0],t);
            ak_ecs_set_transform(&mut ref_.entities[0],t);
            if i == 3 {
                t.position.z = 100.0;
                ak_ecs_set_transform(&mut world.entities[23],t);
                ak_ecs_set_transform(&mut ref_.entities[23],t);
            }
            let mut stats: AkJobStats = zero<AkJobStats>();
            if ak_tree_jobs(&mut world,&lib.workers,&mut stats) != 1 || ak_tree_sync(&mut ref_) != 1 ||
                stats.waves != 3 || stats.items != n-1 || stats.changes < n-2 || stats.lanes != 4 { return false; }
            let count: USize = stats.ranges;
            if ak_tree_jobs(&mut world,&lib.workers,&mut stats) != 0 || stats.ranges != count { return false; }
            let packet: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            let expected: AkVkScene = ak_vk_scene(&ref_,camera,&serial,true);
            if packet.status.result != 0 || expected.status.result != 0 || packet.jobs.items != n ||
                expected.jobs.ranges != 0 || packet.gpu.groups != 25 || len(&packet.gpu.words) != len(&expected.gpu.words) { return false; }
            for j in 0..len(&packet.gpu.words) {
                if packet.gpu.words[j] != expected.gpu.words[j] { return false; }
            }
        }
        let mut physics: AkPhysicsWorld = zero<AkPhysicsWorld>();
        for i in 0..n {
            let mut body: AkPhysicsBody = zero<AkPhysicsBody>();
            body.entity = ak_ecs_id_at(&world,i);
            body.flags = 1; body.kind = 2; body.position.x = cast<F64>(i+1);
            if i%2 == 0 { body.flags = 0; }
            if i == 13 { body.entity.generation = 0; }
            push(&mut physics.bodies,body);
        }
        let mut stats: AkJobStats = zero<AkJobStats>();
        if !ak_physics_write_jobs(&physics,&mut world,&lib.workers,&mut stats) ||
            !ak_physics_write_transforms(&physics,&mut ref_) || stats.changes != 767 || stats.items != n { return false; }
        for i in 0..n {
            let lhs: AkWorldPosition = ak_ecs_position(&world.entities[i]);
            let rhs: AkWorldPosition = ak_ecs_position(&ref_.entities[i]);
            if !ak_world_cells_equal(lhs.cell,rhs.cell) || lhs.x != rhs.x || lhs.y != rhs.y || lhs.z != rhs.z ||
                world.entities[i].transform.revision != ref_.entities[i].transform.revision { return false; }
        }
        world.hierarchy.ids[0].generation = 0;
        return ak_tree_jobs(&mut world,&lib.workers,&mut stats) == -1;
    }

    fn main() -> I32 {
        if !job_present() { return 5; }
        if !job_graph() { return 3; }
        if !job_ecs() { return 4; }
        os_console(utf8_bytes("Job graph, fences, three ECS levels, physics, serial/parallel GPU packets OK\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) { return 2; }
            unsafe { if !job_surface() { return 10; } }
            os_console(utf8_bytes("Vulkan WSI: 18 submissions, resize, reload, temporal history, 18 GPU samples OK\n"),false);
        }
        return 0;
    }
}
