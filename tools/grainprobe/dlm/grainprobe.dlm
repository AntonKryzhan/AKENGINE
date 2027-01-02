module ak.grainprobe
import ak.simulation
import ak.vk_physics
import ak.rubble
import ak.vk_deferred

native {
    fn grain_physics(gpu: Bool) -> I32 {
        let mut load: AkSceneLoad = ak_scene_load(utf8_bytes("projects/Granular/Impact.akscene"));
        if load.status != 0 { return 10; }
        let mut s: AkScene = move load.scene;
        let mut game: AkGameState = ak_scripts_start(&mut s);
        if !game.arsenal.cutting || len(&s.physics.colliders) != 4 { return 11; }
        s.world.grains.gpu = gpu;
        if !ak_simulation_frame(&mut s,&mut game,zero<AkCharacterInput>(),1.0/60.0) { return 12; }
        for i in 0..3 {
            s.physics.colliders[i].fracture.budget = 1;
            let b: AkPhysicsBody = s.physics.bodies[s.physics.colliders[i].body];
            let point: AkWorldPosition = ak_world_add_offset(b.position,AkVec3(0.0,0.0,-0.085),1024.0);
            ak_cut_queue(&mut game.arsenal,AkStrike(i,point,AkVec3(0.0,0.0,1.0),AkVec3(0.0,0.0,-1.0),2100.0,2));
        }
        if !ak_simulation_frame(&mut s,&mut game,zero<AkCharacterInput>(),1.0/60.0) { return 13; }
        if game.arsenal.fracture.removed == 0 || game.arsenal.fracture.hits != 3 || len(&s.world.pieces) == 0 { return 14; }
        let mut visual: USize = 0;
        for i in 0..len(&s.world.pieces) {
            if s.world.pieces[i].flags == 0 { visual = visual+1; }
        }
        if !gpu {
            if visual == 0 || len(&s.world.grains.events) != 0 { return 15; }
            return 0;
        }
        if visual != 0 || len(&s.world.grains.events) != 3 { return 16; }
        for i in 0..3 {
            let b: AkGrainBurst = s.world.grains.events[i];
            if b.stamp == 0 || b.style != cast<U32>(i+1) || b.plane.y < 0.99 || b.clearance < 1.4 || b.clearance > 1.5 { return 17; }
        }
        for i in 0..122 {
            if !ak_simulation_frame(&mut s,&mut game,zero<AkCharacterInput>(),1.0/60.0) { return 18; }
        }
        if len(&s.world.grains.events) != 0 { return 19; }
        let hit: AkStrike = AkStrike(0,s.physics.bodies[0].position,AkVec3(0.0,0.0,1.0),AkVec3(0.0,0.0,-1.0),300.0,2);
        for i in 0..67 {
            ak_grain_impact(&mut s.world.grains,&s.physics,s.physics.colliders[0],hit,zero<AkVec3>(),cast<U32>(i),0.1,1.0);
        }
        if len(&s.world.grains.events) != 64 || s.world.grains.replaced != 3 { return 20; }
        return 0;
    }

    fn grain_picture() -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.generation = 1;
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        camera.view = AkQuat(0.0,0.0,0.0,1.0);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut empty: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,320,180) || !ak_frame_resize(&mut empty,320,180) { return 21; }
        for i in 0..3 {
            ak_ecs_create(&mut world,buffer<U8>(0));
            let mut t: AkEulerTransform = zero<AkEulerTransform>();
            t.position = AkVec3(0.0,0.0,6.0); t.scale = AkVec3(9.0,7.0,0.3);
            ak_ecs_set_transform(&mut world.entities[i],t);
            world.entities[i].components = 17;
            push(&mut lib.bindings,AkMeshBinding(3,0));
            if i == 0 { continue; }
            world.entities[i].emitter = ak_emitter_default();
            world.entities[i].emitter.mode = 2; world.entities[i].emitter.rate = 32.0;
            world.entities[i].vfx.blend = 1;
        }
        lib.particles = true;
        let route: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if route.status.result != 0 || route.fx_jobs != 2 || route.fx_particles != 64 { return 22; }
        world.entities[2].vfx.cpu = 1;
        let cpu: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if cpu.fx_jobs != 1 || cpu.fx_particles != 32 { return 23; }
        world.entities[2].vfx.cpu = 0;
        world.grains.gpu = true;
        if ak_vk_render_deferred(&mut empty,&world,camera,&lib,false).result != 0 { return 24; }
        let mut b: AkGrainBurst = zero<AkGrainBurst>();
        b.origin = ak_world_make(0.0,0.0,2.5,1024.0); b.normal = AkVec3(0.0,0.0,-1.0);
        b.color = AkVec3(0.9,0.42,0.08); b.plane = AkVec3(0.0,1.0,0.0);
        b.gravity = AkVec3(0.0,-9.81,0.0); b.friction = 0.51; b.clearance = 0.4;
        b.stamp = 1; b.seed = 869; b.radius = 0.4; b.bounce = 0.37; b.age = 0.32; b.speed = 2.0; b.style = 2;
        push(&mut world.grains.events,b);
        let jobs: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if jobs.status.result != 0 || jobs.fx_jobs != 3 || jobs.grain_jobs != 1 || jobs.fx_particles != 240 ||
            jobs.gpu.words[jobs.grain_offset] != 64 || jobs.grain_mask != 1 { return 25; }
        let ui: AkUiLayer = zero<AkUiLayer>();
        let mut profile: AkProfile = zero<AkProfile>();
        if ak_vk_render_series(&mut frame,&world,camera,&lib,false,&ui,&mut profile,3).result != 0 { return 26; }
        let mut different: USize = 0;
        for i in 0..len(&frame.pixels) { if frame.pixels[i] != empty.pixels[i] { different = different+1; } }
        if different < 40 || frame.fx_particles != 240 { return 27; }
        for i in 1..64 {
            b.stamp = cast<U32>(i+1); push(&mut world.grains.events,b);
        }
        let full: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if full.grain_jobs != 64 || full.grain_mask != U64(18446744073709551615) || full.fx_particles != 11328 { return 28; }
        return 0;
    }

    fn rubble_picture() -> I32 {
        let mut s: AkScene = zero<AkScene>();
        let mut g: AkGameState = zero<AkGameState>();
        s.world.post = ak_post_defaults();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.generation = 1;
        let mut camera: AkRasterCamera = ak_raster_camera(&s.world,320,180,true);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        camera.view = ak_geo_quat_identity();
        ak_ecs_create(&mut s.world,buffer<U8>(0));
        let mut t: AkEulerTransform = zero<AkEulerTransform>();
        t.position = AkVec3(0.0,0.0,6.0); t.scale = AkVec3(9.0,7.0,0.3);
        ak_ecs_set_transform(&mut s.world.entities[0],t);
        s.world.entities[0].components = 17;
        push(&mut lib.bindings,AkMeshBinding(3,0));
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut empty: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,320,180) || !ak_frame_resize(&mut empty,320,180) { return 31; }
        let ui: AkUiLayer = zero<AkUiLayer>();
        let mut profile: AkProfile = zero<AkProfile>();
        ak_rubble_start(&mut s.world.grains,camera.position,19);
        if ak_vk_render_series(&mut empty,&s.world,camera,&lib,false,&ui,&mut profile,3).result != 0 { return 32; }
        let mut p: AkPiece = zero<AkPiece>();
        p.origin = ak_world_make(0.0,0.0,3.0,1024.0); p.life = 0.5;
        p.rotation = ak_geo_quat_identity(); p.color = AkVec3(0.96,0.04,0.01);
        p.half = AkVec3(0.42,0.31,0.26); p.velocity = AkVec3(0.48,0.0,0.0);
        p.spin = AkVec3(0.0,1.82,0.0);
        push(&mut s.world.pieces,p);
        ak_rubble_begin(&mut s.world.grains.rubble);
        ak_rubble_finish(&mut s,&mut g);
        for i in 0..8 { ak_rubble_begin(&mut s.world.grains.rubble); }
        if len(&s.world.pieces) != 0 || s.world.grains.rubble.serial != 1 { return 33; }
        let route: AkVkScene = ak_vk_scene(&s.world,camera,&lib,true);
        if route.status.result != 0 || route.rubble_count != 1 || route.rubble_at == 0 || route.grain_jobs != 0 { return 34; }
        if ak_vk_render_series(&mut frame,&s.world,camera,&lib,false,&ui,&mut profile,3).result != 0 { return 35; }
        let mut different: USize = 0;
        for i in 0..len(&frame.pixels) { if frame.pixels[i] != empty.pixels[i] { different = different+1; } }
        if different < 100 { return 36; }
        for i in 0..23 { ak_rubble_begin(&mut s.world.grains.rubble); }
        if len(&s.world.grains.rubble.launch) != 0 || s.world.grains.rubble.epoch != 20 { return 37; }
        for i in 0..2049 { push(&mut s.world.pieces,p); }
        ak_rubble_finish(&mut s,&mut g);
        if len(&s.world.grains.rubble.launch) != 2048*28 || s.world.grains.rubble.launch[3] != 2049 ||
            s.world.grains.rubble.launch[31] != 2 || len(&s.world.pieces) != 0 { return 38; }
        // The source can be gone or outside the frustum when its rubble is visible.
        let mut paint: AkTexture = zero<AkTexture>();
        push(&mut paint.levels,AkTextureLevel(0,2,2));
        for i in 0..2 { push(&mut paint.pixels,U32(0xff2741cc)); push(&mut paint.pixels,U32(0xff132156)); }
        push(&mut lib.textures,move paint);
        let mut surface: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        surface.texture.index = 1; push(&mut lib.materials,surface);
        push(&mut lib.bindings,AkMeshBinding(3,1));
        ak_rubble_start(&mut s.world.grains,camera.position,31);
        ak_rubble_begin(&mut s.world.grains.rubble);
        p.half = AkVec3(0.05,0.04,0.03); p.life = 8.0; p.source.index = 2;
        p.origin = ak_world_make(0.15,0.4,2.3,1024.0); p.velocity = zero<AkVec3>();
        for i in 0..48 { push(&mut s.world.pieces,p); }
        ak_rubble_finish(&mut s,&mut g);
        s.world.grains.rubble.gravity = AkVec3(0.0,-9.81,0.0);
        resize(&mut s.world.grains.rubble.hulls,16);
        ak_rubble_row(&mut s.world.grains.rubble.hulls,0,AkVec3(0.0,-0.65,2.3),1);
        ak_rubble_row(&mut s.world.grains.rubble.hulls,4,AkVec3(2.0,0.25,2.0),1);
        s.world.grains.rubble.hulls[11] = bits(F32(1.0));
        for i in 0..96 { ak_rubble_begin(&mut s.world.grains.rubble); }
        let check: AkVkScene = ak_vk_scene(&s.world,camera,&lib,true);
        let root: USize = check.rubble_at;
        if root == 0 || check.gpu.words[root+19] != 2 || check.gpu.words[root+48] != 192 ||
            check.gpu.words[root+56] != 192 || check.gpu.words[cast<USize>(check.gpu.words[root+15])+2] != 1 { return 39; }
        let mut commands: USize = 0;
        for i in 0..len(&check.draws) {
            let at: USize = check.draws[i].gpu.command;
            if at < root+32 || at >= root+64 { continue; }
            if check.draws[i].gpu.count_slot != at+6 || check.gpu.words[at+6] != 0 ||
                check.draws[i].gpu.visible != cast<USize>(check.gpu.words[at+5]) { return 44; }
            commands = commands+1;
        }
        if commands != 4 { return 45; }
        if ak_vk_render_series(&mut frame,&s.world,camera,&lib,false,&ui,&mut profile,3).result != 0 { return 40; }
        different = 0;
        for i in 0..len(&frame.pixels) { if frame.pixels[i] != empty.pixels[i] { different = different+1; } }
        if different < 20 { return 41; }
        for i in 0..400 { ak_rubble_begin(&mut s.world.grains.rubble); }
        let retired: AkVkScene = ak_vk_scene(&s.world,camera,&lib,true);
        if retired.rubble_count != 0 || retired.rubble_at == 0 || retired.rubble_session != 31 { return 42; }
        ak_rubble_start(&mut s.world.grains,camera.position,32);
        let reset: AkVkScene = ak_vk_scene(&s.world,camera,&lib,true);
        if reset.rubble_at != 0 { return 43; }
        return 0;
    }

    // Exercise the same driver used by Play and the player, with no project code.
    fn grain_engine() -> I32 {
        let mut load: AkSceneLoad = ak_scene_load(utf8_bytes("projects/Granular/Impact.akscene"));
        if load.status != 0 { return 51; }
        let mut s: AkScene = move load.scene;
        let mut g: AkGameState = ak_scripts_start(&mut s);
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 52; }
        unsafe {
            let mut device: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&loader.api);
            if ak_vk_device_open(&loader.api,resource_get_mut(&mut device),VkExtent2D(128,128),1,16).result != 0 { return 53; }
            let mut x: AkVkPhysics = zero<AkVkPhysics>();
            ak_vk_physics_open(&mut x,&loader.api,resource_get(&device),&g);
            if !x.solver.ready || len(&g.arsenal.members) == 0 { return 54; }
            let at: USize = g.arsenal.members[0];
            ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(ak_pool_id(&s.world,at),0,zero<AkVec3>(),0));
            for i in 0..30 {
                if !ak_vk_simulation_jobs(&mut x,&mut s,&mut g,zero<AkCharacterInput>(),1.0/60.0,&workers) { return 55; }
            }
            ak_vk_physics_report(&x);
            if x.solver.rounds.traces == 0 || x.solver.rounds.hits == 0 || x.solver.perforations == 0 ||
                x.solver.surfaces == 0 || g.arsenal.scalar_steps != 0 || s.world.grains.rubble.serial == 0 { return 56; }
            let epoch: U32 = x.epoch;
            let mut fresh: AkSceneLoad = ak_scene_load(utf8_bytes("projects/Granular/Impact.akscene"));
            if fresh.status != 0 { return 57; }
            let mut t: AkScene = move fresh.scene;
            let mut game: AkGameState = ak_scripts_start(&mut t);
            for i in 0..3 {
                let b: USize = t.physics.colliders[i].body;
                let mut p: AkVec3 = AkVec3(-0.74,0.0,1.0);
                let mut h: AkVec3 = AkVec3(0.14,1.205,0.08);
                if i == 1 { p.x = 0.74; }
                if i == 2 { p = AkVec3(0.0,1.305,1.0); h = AkVec3(1.1,0.1,0.3); }
                t.physics.bodies[b].position = ak_world_add_offset(zero<AkWorldPosition>(),p,1024.0);
                t.physics.colliders[i].extent = h;
            }
            if !ak_vk_simulation_jobs(&mut x,&mut t,&mut game,zero<AkCharacterInput>(),1.0/60.0,&workers) { return 58; }
            if x.epoch == epoch || len(&t.world.grains.rubble.launch) != 0 || x.solver.pending { return 59; }
            ak_vk_physics_bind(&mut x,&mut t);
            if len(&x.parts) != 4 || x.graph.nodes[3].required != 2 { return 60; }
            for i in 0..3 {
                if !ak_vk_simulation_jobs(&mut x,&mut t,&mut game,zero<AkCharacterInput>(),1.0/60.0,&workers) { return 61; }
            }
            if x.detached != 0 || x.broken != 0 { return 62; }
            t.physics.bodies[t.physics.colliders[0].body].flags = 0;
            for i in 0..50 {
                if !ak_vk_simulation_jobs(&mut x,&mut t,&mut game,zero<AkCharacterInput>(),1.0/60.0,&workers) { return 63; }
            }
            ak_vk_physics_report(&x);
            if x.detached == 0 || x.solver.contacts == 0 || x.fallback != 0 || x.solver.pending { return 64; }
            let top: AkPhysicsBody = t.physics.bodies[t.physics.colliders[2].body];
            if ak_physics_enabled(top) && ak_world_relative(top.position,zero<AkWorldPosition>(),1024.0).y >= 1.305 { return 65; }
        }
        return 0;
    }

    fn main() -> I32 {
        let engine: I32 = grain_engine();
        if engine != 0 { return engine; }
        os_console(utf8_bytes("AK Vulkan fixed step, rotating round, cut, reset, support loss and detached slab OK\n"),false);
        let cpu: I32 = grain_physics(false);
        if cpu != 0 { return cpu; }
        let gpu: I32 = grain_physics(true);
        if gpu != 0 { return gpu; }
        os_console(utf8_bytes("FX31 physics, material hits, support, expiry, CPU fallback and pool capacity OK\n"),false);
        let result: I32 = grain_picture();
        if result != 0 { return result; }
        os_console(utf8_bytes("FX30-FX32 Vulkan additive routing, mixed draws, 3 frames and pixel delta OK\n"),false);
        let rubble: I32 = rubble_picture();
        if rubble != 0 { return rubble; }
        os_console(utf8_bytes("GPU rubble, material slots, sleeping instances, expiry, reset and 2048-slot overwrite OK\n"),false);
        return 0;
    }
}
