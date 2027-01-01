module ak.gpuprobe
import ak.scene
import ak.residency
import ak.vk_deferred
import ak.profile_export
import std.native_os

native {
    fn gpu_add(world: &mut AkWorld, lib: &mut AkMeshLibrary, mesh: USize, p: AkVec3, scale: AkVec3) -> Unit {
        let id: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        let index: USize = len(&world.entities)-1;
        let mut t: AkEulerTransform = zero<AkEulerTransform>();
        t.position = p; t.scale = scale;
        ak_ecs_set_transform(&mut world.entities[index],t);
        world.entities[index].components = 17;
        push(&mut lib.bindings,AkMeshBinding(mesh,0));
    }

    fn gpu_ranges() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let camera: AkRasterCamera = ak_raster_camera(&world,1280,720,true);
        let empty: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if empty.status.result != 0 || empty.gpu.emits != 0 || len(&empty.draws) != 0 { return false; }
        for i in 0..8193 {
            gpu_add(&mut world,&mut lib,3,AkVec3(cast<F32>(i%64)-32.0,0.0,40.0),AkVec3(0.5,0.5,0.5));
        }
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let packet: &AkGpuPacket = &scene.gpu;
        if scene.status.result != 0 || packet.groups != 129 || packet.emits != 5 ||
            len(&scene.draws) != 5 || packet.words[3110] != 8193 || len(&packet.seeds) != 0 { return false; }
        let table: USize = cast<USize>(packet.words[3114]);
        let mut total: USize = 0;
        let mut tile: USize = 0;
        for i in 0..5 {
            let draw: AkGpuCall = scene.draws[i].gpu;
            let at: USize = table+i*20;
            let n: USize = cast<USize>(draw.casters);
            if n == 0 || n > 2048 || draw.commands != 1 || draw.visible != draw.command+5 ||
                draw.visible+n > table || packet.words[at] != cast<U32>(draw.source) || packet.words[at+1] != draw.casters ||
                packet.words[at+3] != cast<U32>(draw.command) || packet.words[at+4] != cast<U32>(draw.visible) ||
                packet.words[at+7] != 36 || packet.words[at+9] != 0 { return false; }
            for j in 0..(n+63)/64 {
                let meta: USize = 6352+tile*16;
                if packet.words[meta] != cast<U32>(draw.source+j*1024) ||
                    packet.words[meta+3] != packet.words[at+2]+cast<U32>(j*64) { return false; }
                total = total+cast<USize>(packet.words[meta+1]);
                tile = tile+1;
            }
        }
        return total == 8193 && tile == packet.groups;
    }

    fn gpu_clusters() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        ak_mesh_partition(&mut lib.meshes[4]);
        for i in 0..3 {
            gpu_add(&mut world,&mut lib,4,AkVec3(0.0,1.5,cast<F32>(i)*25.0),AkVec3(1.0,1.0,1.0));
        }
        let camera: AkRasterCamera = ak_raster_camera(&world,321,197,false);
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let count: USize = len(&lib.meshes[4].meshlets);
        if scene.status.result != 0 || count < 2 || scene.gpu.emits != count+2 ||
            scene.gpu.words[3109] != cast<U32>(count) || len(&scene.draws) != 1 { return false; }
        let table: USize = cast<USize>(scene.gpu.words[3114]);
        let mut first: U32 = 0;
        for i in 0..count {
            let at: USize = table+i*20;
            if scene.gpu.words[at+6] != first || scene.gpu.words[at+9] != 0 || scene.gpu.words[at+10] != 1 ||
                scene.gpu.words[at+5] != cast<U32>(i*3) || scene.gpu.words[at+7] > 288 || scene.gpu.words[at+15] != 0 { return false; }
            first = first+scene.gpu.words[at+7];
        }
        let range: AkGpuRange = AkGpuRange(0,first,0);
        if cast<USize>(first) != len(&lib.meshes[4].indices) ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,3,3*count-1) != 0 ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,3,3*count) != count ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,0,0) != 0 { return false; }
        lib.meshes[4].meshlets[1].first = 0;
        let fallback: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if fallback.status.result != 0 || fallback.gpu.emits != 3 || fallback.gpu.words[3109] != 0 { return false; }
        ak_mesh_partition(&mut lib.meshes[4]);
        lib.policy.no_clusters = true; lib.policy.single_draw = true; lib.policy.lod_override = true;
        let base: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        return base.status.result == 0 && base.gpu.emits == 3 && base.gpu.single_draw && base.gpu.words[3113] == 0;
    }

    fn gpu_depth(reversed: Bool) -> Bool {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        world.post = ak_post_defaults();
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,5.0),AkVec3(5.0,3.0,0.2));
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,10.0),AkVec3(0.5,0.5,0.5));
        gpu_add(&mut world,&mut lib,3,AkVec3(5.0,0.0,10.0),AkVec3(1.0,1.0,1.0));
        let mut camera: AkRasterCamera = ak_raster_camera(&world,321,197,reversed);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut reference: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,321,197) || !ak_frame_resize(&mut reference,321,197) { return false; }
        for step in 0..2 {
            if step == 1 {
                let mut t: AkEulerTransform = world.entities[0].transform.value;
                t.position.x = 50.0; ak_ecs_set_transform(&mut world.entities[0],t);
            }
            lib.policy.no_hiz = false;
            if ak_vk_render_deferred(&mut frame,&world,camera,&lib,false).result != 0 ||
                frame.gpu_stats[0] != 2 || frame.gpu_stats[4] != cast<U32>(1-step) ||
                frame.gpu_stats[3] != cast<U32>(step) { return false; }
            lib.policy.no_hiz = true;
            if ak_vk_render_deferred(&mut reference,&world,camera,&lib,false).result != 0 ||
                reference.gpu_stats[4] != 0 || reference.gpu_stats[0] != cast<U32>(3-step) { return false; }
            for i in 0..len(&frame.pixels) { if frame.pixels[i] != reference.pixels[i] { return false; } }
        }
        return true;
    }

    fn gpu_frame_reuse() -> Bool {
        let mut seeds: Buffer<AkGpuSeed> = buffer<AkGpuSeed>(64);
        for i in 0..64 { seeds[i] = AkGpuSeed(AkGpuRange(7,36,4),2,cast<F32>(i)); }
        if ak_gpu_seed_end(&seeds,0) != 64 { return false; }
        seeds[8].slot = 5; seeds[16].range.first = 8;
        seeds[32].range.count = 12; seeds[48].range.base = 5;
        if ak_gpu_seed_end(&seeds,0) != 8 || ak_gpu_seed_end(&seeds,8) != 9 || ak_gpu_seed_end(&seeds,9) != 16 ||
            ak_gpu_seed_end(&seeds,17) != 32 || ak_gpu_seed_end(&seeds,33) != 48 || ak_gpu_seed_end(&seeds,49) != 64 { return false; }

        let mut post: AkVkPostState = zero<AkVkPostState>();
        if !ak_vk_post_refresh(&mut post) || ak_vk_post_refresh(&mut post) { return false; }
        post.settings.enabled = true; post.settings.values[13] = 1.0;
        post.clock.history.frame = 1; post.clock.valid = true;
        // FSR alone reuses bindings. Metered film alternates the history views.
        if ak_vk_post_refresh(&mut post) { return false; }
        post.settings.film[1] = 1.0;
        if !ak_vk_post_refresh(&mut post) || ak_vk_post_refresh(&mut post) { return false; }
        post.clock.history.frame = 2;
        if !ak_vk_post_refresh(&mut post) { return false; }
        post.settings.akari[7] = 2.0;
        if !ak_vk_post_refresh(&mut post) || ak_vk_post_refresh(&mut post) { return false; }

        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,1.5,5.0),AkVec3(1.0,1.0,1.0));
        let camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let angles: AkVec3 = AkVec3(0.0,72.0,0.0);
        let entry: AkMeshRotation = AkMeshRotation(true,angles,ak_transform_quat_from_euler(angles));
        push(&mut lib.rotations,entry);
        for i in 0..2 {
            world.entities[0].transform.value.rotation = angles;
            if i == 1 { world.entities[0].transform.value.rotation.x = 10.0; }
            let mut c: AkGpuCollector = ak_gpu_collector(&lib);
            let reference: AkGpuReady = ak_gpu_prepare(&world.entities[0],0,&lib.meshes,&lib.materials,&lib.bindings,&c.geometry,camera);
            if reference.mode != 1 || !ak_gpu_collect(&mut c,&world.entities[0],0,&lib,camera) || len(&c.buckets) != 1 { return false; }
            let o: AkGpuObject = c.buckets[0].objects[0];
            let a: AkQuat = reference.object.rotation;
            if o.stamp != reference.object.stamp || a.x != o.rotation.x || a.y != o.rotation.y ||
                a.z != o.rotation.z || a.w != o.rotation.w { return false; }
        }
        lib.particles = true;
        world.entities[0].emitter = ak_emitter_default();
        world.entities[0].emitter.mode = 2;
        world.entities[0].emitter.rate = 4096.0;
        let point: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if point.status.result != 0 || point.fx_jobs != 1 || point.fx_particles != 4096 ||
            len(&point.vertices) != 4 || len(&point.indices) != 6 || point.gpu.words[point.fx_offset+6] != 1 { return false; }
        world.entities[0].vfx.cpu = 1;
        let cpu: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if cpu.status.result != 0 || cpu.fx_jobs != 0 || len(&cpu.vertices) != 16384 { return false; }
        world.entities[0].vfx.cpu = 0;
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,1.5,6.0),AkVec3(1.0,1.0,1.0));
        world.entities[1].emitter = ak_emitter_default();
        let empty: AkVkScene = zero<AkVkScene>();
        let route: AkVkEmitterRoute = ak_vk_emitter_route(&empty,&world,&lib);
        return route.cpu && !route.point;
    }

    fn gpu_dynamic_reuse() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.generation = 1; lib.particles = true;
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let unit: AkVec3 = AkVec3(1.0,1.0,1.0);
        let mut rig: AkRig = zero<AkRig>();
        push(&mut rig.nodes,AkRigNode(0,zero<AkJointLocal>(),ak_geo_mat_identity(),true,0,1));
        push(&mut rig.order,0);
        push(&mut rig.bones,AkBone(0,ak_geo_mat_identity(),lib.meshes[3].bounds));
        push(&mut rig.morph.targets,AkMorphTarget(0.5,unit));
        push(&mut rig.morph.deltas,AkMorphDelta(0,unit,zero<AkVec3>()));
        for i in 0..len(&lib.meshes[3].vertices) {
            push(&mut rig.weights,AkSkinVertex(zero<Array<U32,4>>(),array<Array<F32,4>>(1.0,0.0,0.0,0.0)));
            push(&mut rig.morph.vertices,zero<AkMorphVertex>());
        }
        rig.morph.vertices[0].count = 1;
        lib.meshes[3].rig = move rig;
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,5.0),unit);
        for i in 1..3 {
            gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,cast<F32>(i)*3.0),unit);
            world.entities[i].emitter = ak_emitter_default();
            world.entities[i].vfx = ak_vfx_default();
        }
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        camera.view = ak_geo_quat_identity();
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        for i in 0..6 {
            lib.canvas_time = 0.1+cast<F64>(i)*0.05;
            world.entities[2].fx_state.stopped = i == 0;
            if i == 2 { camera.view = AkQuat(0.0,1.0,0.0,0.0); }
            if i == 3 { lib.geometry_epoch = 2; }
            if i == 4 { world.entities[1].vfx.cpu = 1; }
            if i == 5 { world.entities[1].vfx.cpu = 0; }
            let scene: AkVkScene = ak_vk_collect_scene(&world,camera,&lib,true,true,&mut cache);
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            let reuse: Bool = i == 1 || i == 2;
            if scene.status.result != 0 || scene.keep_meshes != (i != 4) || (plan.geometry == 0) != reuse ||
                (scene.resident_vertices != 0) != reuse { return false; }
            cache.ready = scene.keep_meshes;
            if i == 4 { continue; }
            let fresh: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if len(&scene.gpu.words) != len(&fresh.gpu.words) || scene.fx_jobs != fresh.fx_jobs { return false; }
            for j in 0..len(&scene.gpu.words) {
                if j != 31 && scene.gpu.words[j] != fresh.gpu.words[j] { return false; }
            }
            if i == 0 { if scene.fx_jobs != 1 { return false; } continue; }
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if scene.fx_jobs != 2 || len(&order.transparent) != 2 || (order.transparent[0] == 2) != (i == 1) ||
                scene.draws[1].base != scene.draws[2].base || scene.draws[1].first != scene.draws[2].first { return false; }
        }
        return true;
    }

    fn gpu_script_trails() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.generation = 1; lib.particles = true;
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,5.0),AkVec3(1.0,1.0,1.0));
        let mut eye: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        eye.view = ak_geo_quat_identity();
        let mut surface: AkRasterInstance = zero<AkRasterInstance>();
        surface.binding = lib.bindings[0];
        let mut items: Buffer<AkVoxelItem> = buffer<AkVoxelItem>(0);
        push(&mut items,AkVoxelItem(0,surface,zero<AkPlayback>()));
        push(&mut world.entities[0].behaviours,zero<AkBehaviour>());
        if ak_ecs_driven(&world.entities[0]) { return false; }
        world.entities[0].behaviours[0].enabled = true;
        let mut keys: Array<U64,4> = zero<Array<U64,4>>();
        for i in 0..3 {
            if i == 2 { world.entities[0].behaviours[0].enabled = false; }
            ak_ecs_set_position(&mut world.entities[0],ak_world_make(cast<F64>(i),0.0,5.0,1024.0),true);
            let mut light: U64 = 1; let mut pose: U64 = 1; let mut lamp: U64 = 1; let mut motion: U64 = 1;
            let stamp: U64 = ak_akari_stamp(&world,&lib,&mut light,&mut pose,&mut lamp);
            let grid: U64 = ak_probe_geometry(&world,eye,&lib,&items,&mut motion);
            if i == 0 { keys = array<Array<U64,4>>(stamp,grid,pose,motion); }
            if i == 1 && (stamp != keys[0] || grid != keys[1] || pose == keys[2] || motion == keys[3]) { return false; }
            if i == 2 && (stamp == keys[0] || grid == keys[1]) { return false; }
        }
        let trail: AkTrail = ak_trail_default();
        world.entities[0].trail = trail;
        push(&mut world.trails,0);
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        for tick in 0..4 {
            lib.canvas_time = cast<F64>(tick)*0.01;
            if tick < 3 {
                ak_trail_sample(&mut world.entities[0].fx_state,trail,ak_world_make(cast<F64>(tick),0.0,5.0,1024.0),lib.canvas_time);
            } else { world.entities[0].fx_state = zero<AkVfxState>(); }
            let scene: AkVkScene = ak_vk_collect_scene(&world,eye,&lib,true,true,&mut cache);
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            if scene.status.result != 0 || !scene.keep_meshes || (plan.geometry == 0) != (tick != 0) { return false; }
            cache.ready = true;
            let list: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if tick == 0 || tick == 3 {
                if len(&scene.ribbon_indices) != 0 || len(&list.transparent) != 0 { return false; }
                continue;
            }
            if len(&list.transparent) != 1 || len(&scene.vertices) != 0 || len(&scene.indices) != 0 ||
                len(&scene.ribbon_indices) != tick*6 || plan.ribbon_indices <= plan.ribbon_start ||
                plan.lights_offset != plan.ribbon_indices+cast<U64>(tick)*24 { return false; }
            let draw: AkVkDraw = scene.draws[list.transparent[0]];
            let fresh: AkVkScene = ak_vk_scene(&world,eye,&lib,true);
            let other: AkVkDrawOrder = ak_vk_draw_order(&fresh,true);
            if !ak_vk_streamed_ribbon(&scene,draw) || len(&other.transparent) != 1 ||
                ak_vk_draw_depth(&scene,draw) != ak_vk_draw_depth(&fresh,fresh.draws[other.transparent[0]]) { return false; }
        }
        return true;
    }


    fn gpu_ground_history() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        let mut camera: AkRasterCamera = ak_raster_camera(&world,321,197,true);
        let mut history: AkGpuHistory = zero<AkGpuHistory>();
        let mut jobs: AkJobStats = zero<AkJobStats>();
        let mut tile: AkGroundTile = zero<AkGroundTile>();
        tile.static_owner = 1;
        for i in 0..1031 {
            let p: AkWorldPosition = ak_world_make(cast<F64>(i)*1.75,0.25,10.7,1024.0);
            push(&mut tile.objects,AkGroundItem(AkMeshBinding(8,0),p,AkVec3(0.0,cast<F32>(i),0.0),AkVec3(0.6,1.25,0.7)));
        }
        ak_ground_rotations(&mut tile);
        push(&mut lib.ground.tiles,move tile);
        for step in 0..11 {
            if step == 1 { camera.position.z = -13.125; }
            if step == 2 { ak_jobs_prepare(&mut lib.workers,5,1031); }
            if step == 3 { camera.view = ak_transform_quat_from_euler(AkVec3(11.1,-30.0,9.0)); }
            if step == 4 {
                lib.ground.tiles[0].objects[123].scale.y = 3.0;
                lib.ground.tiles[0].objects[449].position.y = 1.625;
                lib.ground.tiles[0].objects[718].binding.mesh = 3;
            }
            if step == 5 { camera.position = ak_world_make(-727.0,0.125,5.0,1024.0); }
            if step == 6 {
                world.foliage.active = true;
                resize(&mut world.foliage.grid.tiles,1);
                resize(&mut world.foliage.grid.tiles[0].slots,1);
                world.foliage.grid.tiles[0].slots[0] = 1;
                resize(&mut world.foliage.grid.plants,1);
                world.foliage.grid.plants[0].pose = lib.ground.tiles[0].objects[0];
                world.foliage.grid.plants[0].pose.rotation.x = 24.0;
                push(&mut world.foliage.grid.tiles[0].stumps,lib.ground.tiles[0].objects[45]);
            }
            if step == 7 { world.foliage.active = false; }
            if step == 8 { lib.meshes[8].bounds.maximum.y = 3.5; }
            if step == 9 { lib.ground.tiles[0].static_owner = 3; }
            if step == 10 { resize(&mut lib.ground.tiles[0].objects,17); }
            let mut cached: AkGpuCollector = ak_gpu_collector(&lib);
            let mut fresh: AkGpuCollector = ak_gpu_collector(&lib);
            ak_gpu_ground_cached(&mut cached,&world.foliage,&lib,camera,&mut jobs,&mut history,true);
            ak_gpu_ground(&mut fresh,&world.foliage,&lib,camera,&mut jobs);
            if (step < 10) != (len(&history.rows) >= 1031) || len(&cached.buckets) != len(&fresh.buckets) { return false; }
            for i in 0..len(&fresh.buckets) {
                if len(&cached.buckets[i].objects) != len(&fresh.buckets[i].objects) { return false; }
                for j in 0..len(&fresh.buckets[i].objects) {
                    let a: AkGpuObject = cached.buckets[i].objects[j];
                    let b: AkGpuObject = fresh.buckets[i].objects[j];
                    if a.stamp != b.stamp || a.bent != b.bent || a.site != b.site || !ak_gpu_same_vec(a.caster.origin,b.caster.origin) { return false; }
                    let mut words: Array<U32,32> = zero<Array<U32,32>>();
                    simd_store(&mut words,0,ak_gpu_object_words(a));
                    simd_store(&mut words,16,ak_gpu_object_words(b));
                    for k in 0..16 { if words[k] != words[k+16] { return false; } }
                }
            }
        }
        return true;
    }

    fn gpu_grass(render: Bool) -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        lib.materials[0].effect = 1;
        for i in 0..4097 {
            let mut x: F32 = cast<F32>((i*47)%91)*0.63-27.0;
            if i%2 == 0 { x = x+300.0; }
            let z: F32 = cast<F32>(i/91)*0.7+1.0;
            gpu_add(&mut world,&mut lib,8,AkVec3(x,0.0,z),AkVec3(0.6,0.75,0.6));
        }
        let mut camera: AkRasterCamera = ak_raster_camera(&world,321,197,true);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        for step in 0..9 {
            if step == 1 { lib.canvas_time = 0.2; }
            if step == 2 { camera.position.x = 13.75; }
            if step == 3 {
                let mut t: AkEulerTransform = world.entities[1].transform.value;
                t.scale.y = 1.7; t.position.x = -127.0; ak_ecs_set_transform(&mut world.entities[1],t);
            }
            if step == 4 { lib.meshes[8].bounds.maximum.y = 2.0; }
            if step == 5 { camera.view = ak_transform_quat_from_euler(AkVec3(9.5,-91.0,1.0)); }
            if step == 6 {
                camera.position.z = -17.28125;
                camera.view = ak_transform_quat_from_euler(AkVec3(-14.25,8.0,4.5));
            }
            if step == 7 { camera.position = ak_world_make(525.75,3.0,-37.0,1024.0); }
            if step == 8 {
                camera.position = ak_world_make(13.75,0.0,0.0,1024.0);
                camera.view = ak_geo_quat_identity();
            }
            let scene: AkVkScene = ak_vk_collect_scene(&world,camera,&lib,true,true,&mut cache);
            let fresh: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 || fresh.status.result != 0 || len(&scene.draws) != 1 ||
                scene.gpu.emits != 3 || scene.gpu.groups != 65 || scene.draws[0].gpu.commands != 3 ||
                len(&scene.gpu.words) != len(&fresh.gpu.words) || len(&cache.history.rows) != 4097 { return false; }
            let table: USize = cast<USize>(scene.gpu.words[3114]);
            if scene.gpu.mask_groups != 65 || scene.gpu.mask_words != 130 || scene.gpu.words[table+51] != 1 ||
                scene.gpu.words[table+42] != scene.gpu.words[table+2]+128 { return false; }
            if scene.gpu.words[table+41] != 1 || scene.gpu.words[table+45] != 4096 ||
                scene.gpu.words[table+43] != scene.gpu.words[table+3]+10 ||
                scene.gpu.words[table+44] != scene.gpu.words[table+4]+4096 { return false; }
            for i in 0..len(&scene.gpu.words) {
                // Cached sphere centers are rebased from the original eye.
                if i >= 6352 && i < 6352+65*16 && (i-6352)%16 >= 11 { continue; }
                if scene.gpu.words[i] != fresh.gpu.words[i] { return false; }
            }
            for i in 0..65 {
                let at: USize = 6352+i*16;
                if scene.gpu.words[at+7] != 1 { return false; }
                let radius: F32 = from_bits<F32>(scene.gpu.words[at+14]);
                for j in 0..cast<USize>(scene.gpu.words[at+1]) {
                    let obj: USize = cast<USize>(scene.gpu.words[at])+j*16;
                    for axis in 0..3 {
                        if abs(from_bits<F32>(scene.gpu.words[at+11+axis])-from_bits<F32>(scene.gpu.words[obj+12+axis]))+
                            from_bits<F32>(scene.gpu.words[obj+7]) > radius { return false; }
                    }
                }
            }
        }
        if !render { return true; }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,321,197) { return false; }
        let mut expected: Buffer<U32> = buffer<U32>(0);
        for i in 0..3 {
            lib.policy.no_clusters = i == 0; lib.policy.single_draw = i == 2;
            if ak_vk_render_deferred(&mut frame,&world,camera,&lib,false).result != 0 ||
                frame.gpu_stats[0] == 0 || frame.gpu_stats[3] < 2048 { return false; }
            if i == 0 {
                for j in 0..len(&frame.pixels) { push(&mut expected,frame.pixels[j]); }
            } else {
                for j in 0..len(&frame.pixels) { if frame.pixels[j] != expected[j] { return false; } }
            }
        }
        return true;
    }

    fn gpu_forest_update(batch: &mut AkGpuCollector, lib: &AkMeshLibrary, eye: AkWorldPosition) -> I32 {
        if len(&batch.buckets[0].ray_order) != 8000 { return 61; }
        let index: USize = batch.buckets[0].ray_order[171];
        let bounds: AkAabb = lib.meshes[8].bounds;
        let mut order: AkGrassOrder = zero<AkGrassOrder>();
        batch.buckets[0].objects[index].site = 7;
        ak_grass_order(&mut order,&batch.buckets[0],bounds,eye);
        let fits: U64 = order.fits;
        let mut old: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_pack(&mut old,&*batch,lib,134217728,true).result != 0 { return 62; }
        let mut before: U64 = 1;
        let signature: U64 = ak_ray_keys(&*batch,lib,&mut before);
        {
            let item: &mut AkGpuObject = &mut batch.buckets[0].objects[index];
            let tilt: AkQuat = ak_transform_quat_from_euler(AkVec3(24.0,12.0,0.0));
            item.caster.orientation = ak_geo_quat_multiply(item.caster.orientation,tilt);
            item.rotation = ak_geo_quat_multiply(item.rotation,tilt);
            item.stamp = item.stamp ^ U64(0x711);
            item.bent = true;
        }
        let mut after: U64 = 1;
        if signature == 0 || ak_ray_keys(&*batch,lib,&mut after) != signature || before == after { return 63; }
        ak_grass_order(&mut order,&batch.buckets[0],bounds,eye);
        if order.sorts != 1 || order.fits != fits+1 || !order.tiles[171/64].live { return 64; }
        let mut delta: AkRayPacket = zero<AkRayPacket>();
        for i in 0..len(&old.shapes) { push(&mut delta.shapes,old.shapes[i]); }
        let mut copies: Buffer<VkBufferCopy> = buffer<VkBufferCopy>(0);
        if !ak_ray_refit_forest(&mut delta,&mut copies,&old.sections,&*batch) || len(&copies) != 1 ||
            copies[0].size != 128*72 || copies[0].dstOffset != cast<U64>(old.shapes[1].vertex)*4 { return 65; }
        let mut fresh: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_pack(&mut fresh,&*batch,lib,134217728,true).result != 0 || len(&delta.words) != 128*18 { return 66; }
        for i in 0..len(&delta.words) {
            if delta.words[i] != fresh.words[old.shapes[1].vertex+i] { return 67; }
        }
        for i in 0..len(&old.shapes) {
            if delta.shapes[i].points != fresh.shapes[i].points || (old.shapes[i].points != fresh.shapes[i].points) != (i == 1) { return 68; }
        }
        resize(&mut copies,0);
        if !ak_ray_refit_forest(&mut delta,&mut copies,&old.sections,&*batch) || len(&copies) != 0 { return 69; }
        os_console(utf8_bytes("One bend: one raster bound, one BLAS block, 9216 bytes, identical to full repack\n"),false);
        return 0;
    }

    fn gpu_forest() -> I32 {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.rays = 7; lib.generation = 1;
        for i in 0..2 {
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(0.05,0.5,0.13));
            m.effect = cast<U32>(i+1); push(&mut lib.materials,m);
        }
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        for i in 0..8120 {
            let mut kind: USize = 8;
            if i >= 8000 { kind = 9; }
            let s: F32 = 0.6+cast<F32>((i*251)%8120)*0.7/8120.0;
            let v: AkVec3 = AkVec3(cast<F32>((i*2017)%101)-50.0,0.0,cast<F32>((i*67)%97)-39.0);
            gpu_add(&mut world,&mut lib,kind,v,AkVec3(s,s,s));
            lib.bindings[i].material = kind-7;
        }
        let cam: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        for j in 0..22 {
            lib.canvas_time = cast<F64>(j)*0.016;
            let start: U64 = os_monotonic_ns();
            let mut scene: AkVkScene = ak_vk_collect_scene(&world,cam,&lib,true,true,&mut cache);
            let elapsed: U64 = os_monotonic_ns()-start;
            if scene.status.result != 0 || len(&scene.draws) != 2 || scene.gpu.emits != 7 { return 10; }
            cache.ready = scene.keep_meshes;
            if j == 1 {
                let check: I32 = gpu_forest_update(&mut scene.ray_objects,&lib,cam.position);
                if check != 0 { return check; }
                continue;
            }
            let mut line: Buffer<U8> = buffer<U8>(0);
            if j == 0 {
                let mut packet: AkRayPacket = zero<AkRayPacket>();
                let begin: U64 = os_monotonic_ns();
                if ak_ray_pack(&mut packet,&scene.ray_objects,&lib,134217728,true).result != 0 { return 11; }
                let ns: U64 = os_monotonic_ns()-begin;
                if packet.clusters != 64 || len(&packet.shapes) != 64 || len(&packet.objects) != 64 ||
                    len(&packet.bends) != 0 || len(&packet.sections) != 64 { return 14; }
                let mut boxes: USize = 0;
                for k in 0..len(&packet.shapes) {
                    let shape: AkRayShape = packet.shapes[k];
                    let g: VkRtGeometry = ak_ray_geometry(shape,4096,0);
                    if !shape.procedural || g.kind != 1 || g.payload.sType != 1000150003 || g.payload.vertices != 24 ||
                        g.payload.format != 4096+4*cast<U64>(shape.vertex) || g.payload.format%8 != 0 ||
                        shape.primitives > 128 || shape.primitives == 0 || packet.objects[k].reference != cast<U64>(k) { return 15; }
                    boxes = boxes+shape.primitives;
                    for t in 0..shape.primitives {
                        let addr: USize = shape.vertex+t*6;
                        for axis in 0..3 {
                            if from_bits<F32>(packet.words[addr+axis]) >= from_bits<F32>(packet.words[addr+3+axis]) { return 16; }
                        }
                    }
                }
                if boxes != 8120 { return 17; }
                ak_prof_value(&mut line,"clusterInstances=",cast<U64>(len(&packet.objects)));
                ak_prof_value(&mut line," boxes=",cast<U64>(boxes));
                ak_prof_value(&mut line," clusterBytes=",cast<U64>(len(&packet.words)*4));
                // Verify the original triangle path independently.
                lib.policy.no_clusters = true;
                packet = zero<AkRayPacket>();
                if ak_ray_pack(&mut packet,&scene.ray_objects,&lib,134217728,true).result != 0 { return 18; }
                lib.policy.no_clusters = false;
                let mut triangles: USize = 0;
                for i in 0..len(&packet.shapes) { triangles = triangles+packet.shapes[i].primitives; }
                if len(&packet.objects) != 8120 || len(&packet.shapes) != 92 || triangles != 6670 ||
                    len(&packet.bends)/4 != 138 { return 12; }
                ak_prof_value(&mut line," instances=",cast<U64>(len(&packet.objects)));
                ak_prof_value(&mut line," BLAS=",cast<U64>(len(&packet.shapes)));
                ak_prof_value(&mut line," triangles=",cast<U64>(triangles));
                ak_prof_value(&mut line," windGroups=",cast<U64>(len(&packet.bends)/4));
                ak_prof_value(&mut line," geometryBytes=",cast<U64>(len(&packet.words)*4));
                ak_prof_value(&mut line," batches=",cast<U64>(len(&scene.draws)));
                ak_prof_value(&mut line," coldPackNs=",ns);
            } else { ak_prof_value(&mut line,"collectNs=",elapsed); }
            push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
        }
        return 0;
    }

    fn gpu_open_lods() -> Bool {
        let mut mesh: AkMesh = zero<AkMesh>();
        for y in 0..10 {
            for x in 0..10 {
                for k in 0..6 {
                    let mut i: USize = x; if k == 1 || k == 4 || k == 5 { i = i+1; }
                    let mut j: USize = y; if k == 2 || k == 3 || k == 5 { j = j+1; }
                    let u: F32 = cast<F32>(i)*0.1;
                    let v: F32 = cast<F32>(j)*0.1;
                    push(&mut mesh.indices,cast<U32>(len(&mesh.vertices)));
                    ak_mesh_vertex(&mut mesh,AkVec3(u,v,0.0),AkVec3(0.0,0.0,1.0),u,v);
                }
            }
        }
        push(&mut mesh.ranges,AkMeshRange(0,300,3));
        push(&mut mesh.ranges,AkMeshRange(300,300,4));
        ak_mesh_lods(&mut mesh);
        let mut n: USize = 600;
        for i in 0..len(&mesh.levels) {
            let level: &AkMeshLod = &mesh.levels[i];
            if level.error <= 0.0 || len(&level.indices) >= n || len(&level.ranges) != 2 { return false; }
            n = len(&level.indices);
            for k in 0..2 {
                let r: AkMeshRange = level.ranges[k];
                if r.material != k+3 || r.count == 0 || r.count%3 != 0 { return false; }
                for j in r.first..r.first+r.count { if cast<USize>(level.indices[j])/300 != k { return false; } }
            }
        }
        let mut sun: AkSunFrame = zero<AkSunFrame>();
        let mut draw: AkVkDraw = zero<AkVkDraw>();
        draw.count = 600;
        let mut lod: AkShadowLods = zero<AkShadowLods>();
        lod.ranges[0] = AkGpuRange(600,300,0); lod.errors[0] = 0.12;
        push(&mut sun.levels,lod);
        return n < 600 && ak_shadow_lod(&sun,draw,0,0.05).count == 600 && ak_shadow_lod(&sun,draw,0,0.13).count == 300;
    }

    fn gpu_oct_views() -> Bool {
        let tree: AkMesh = ak_mesh_build(9);
        let pixels: Buffer<U32> = ak_pine_atlas(&tree);
        if len(&pixels) != 186624 || ak_pine_view(40).y != 1.0 || ak_pine_view(0).y != -1.0 { return false; }
        for view in 0..81 {
            if abs(ak_geo_length(ak_pine_view(view))-1.0) > 0.00001 { return false; }
            let mut coverage: USize = 0;
            for k in 0..2304 {
                if (pixels[view*2304+k] >> 24) != 0 { coverage = coverage+1; }
                if view == 80 && pixels[view*2304+k] != pixels[k] { return false; }
            }
            if coverage < 8 { return false; }
        }
        return true;
    }

    fn gpu_oct_bake() -> Bool {
        let tree: AkMesh = ak_mesh_build(9);
        let input: Buffer<U32> = ak_oct_input(&tree);
        let mut packed: Buffer<U32> = buffer<U32>(0);
        unsafe {
            let status: AkVkStatus = ak_oct_bake(&input,&mut packed);
            if status.result != 0 || len(&packed) != 93312 { return false; }
        }
        for i in 0..81 {
            let mut covered: USize = 0;
            for j in 0..144 { if (packed[(144*i+j)*8] & 65535) != 0 { covered = covered+1; } }
            if covered == 0 || covered >= 144 { return false; }
        }
        let key: U64 = ak_oct_key(&input);
        let mut bytes: Buffer<U8> = ak_oct_encode(&packed,key);
        let restored: Buffer<U32> = ak_oct_decode(&bytes,key);
        if len(&restored) != len(&packed) || ak_oct_key(&restored) != ak_oct_key(&packed) { return false; }
        bytes[16384] = bytes[16384] ^ U8(1);
        let bad: Buffer<U32> = ak_oct_decode(&bytes,key);
        return len(&bad) == 0;
    }

    fn gpu_forest_residency() -> Bool {
        if !ak_forest_asset(utf8_bytes("Assets/Vegetation/Oak.obj")) || ak_forest_asset(utf8_bytes("Assets/Building.obj")) { return false; }
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        gpu_add(&mut world,&mut lib,9,AkVec3(700.0,0.0,0.0),AkVec3(1.0,1.0,1.0));
        world.entities[0].mesh.mesh = ak_text_copy(utf8_bytes("builtin:pine"));
        let mut state: AkResidency = zero<AkResidency>();
        state.grid = ak_partition_create(ak_partition_default());
        ak_residency_sync(&mut state,&world);
        state.forest.far = 100.0;
        if !ak_forest_update(&mut state.forest,&world,zero<AkWorldPosition>(),true) || state.forest.demand[0] != 0 { return false; }
        if !ak_forest_update(&mut state.forest,&world,ak_world_make(270.0,0.0,0.0,1024.0),false) ||
            state.forest.demand[0] != 1 { return false; }
        if !ak_forest_update(&mut state.forest,&world,ak_world_make(400.0,0.0,0.0,1024.0),false) ||
            state.forest.demand[0] != 2 { return false; }
        return !ak_forest_update(&mut state.forest,&world,ak_world_make(330.0,0.0,0.0,1024.0),false);
    }

    fn gpu_emit_groups() -> Bool {
        let mut stream: AkGpuStream = zero<AkGpuStream>();
        let mut packet: AkGpuPacket = zero<AkGpuPacket>();
        resize(&mut packet.words,6352);
        for i in 0..78 {
            let mut job: AkGpuEmit = zero<AkGpuEmit>();
            job.count = 1;
            if i >= 67 && i < 73 { job.count = 2+(i-67)*2; }
            if i == 72 { job.count = 16; }
            if i == 73 { job.count = 17; }
            if i == 74 { job.lod = 4294967295; }
            if i == 75 { job.count = 0; }
            push(&mut stream.jobs,job);
        }
        if !ak_gpu_finish(&mut packet,&stream,zero<AkRasterCamera>(),zero<AkGpuPolicy>()) { return false; }
        let expected: Array<U32,8> = array<Array<U32,8>>(0xbf000000,0x82000040,0x43000043,0x41000047,73,74,75,0x8100004c);
        let start: USize = packet.emit_map;
        if start != packet.terrain_metrics+8 || packet.emits != 78 || packet.emit_groups != 8 ||
            len(&packet.words) != start+8 { return false; }
        for i in 0..8 { if packet.words[start+i] != expected[i] { return false; } }
        for i in 0..78 { stream.jobs[i].count = 2048; }
        resize(&mut packet.words,6352);
        if !ak_gpu_finish(&mut packet,&stream,zero<AkRasterCamera>(),zero<AkGpuPolicy>()) { return false; }
        return packet.emit_map == 0 && packet.emit_groups == 78 && len(&packet.words) == start;
    }

    fn main() -> I32 {
        if !gpu_emit_groups() { return 15; }
        if !gpu_forest_residency() { return 13; }
        if os_arg_count() != 0 && !gpu_oct_bake() { return 12; }
        if !gpu_oct_views() { return 11; }
        if !gpu_open_lods() { return 10; }
        if os_arg_count() == 1 {
            let mode: Buffer<U8> = os_arg(0);
            if ak_text_equal(slice(&mode,0,len(&mode)),utf8_bytes("--foliage")) { return gpu_forest(); }
        }
        if !gpu_ground_history() { return 15; }
        if !gpu_grass(os_arg_count() != 0) { return 8; }
        if !gpu_script_trails() { return 14; }
        if !gpu_dynamic_reuse() { return 9; }
        if !gpu_frame_reuse() { return 7; }
        if !gpu_ranges() { return 3; }
        if !gpu_clusters() { return 4; }
        os_console(utf8_bytes("8193 instances, 129 tiles, 5 indirect ranges, meshlet bounds and fallback OK\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--vulkan")) { return 2; }
            if !gpu_depth(false) { return 5; }
            if !gpu_depth(true) { return 6; }
            os_console(utf8_bytes("Odd-size Hi-Z, near-edge coverage, disocclusion and both depth directions OK\n"),false);
        }
        return 0;
    }
}
