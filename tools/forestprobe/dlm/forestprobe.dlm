module ak.forestprobe
import ak.editor.interaction
import ak.residency
import ak.vk_deferred
import std.native_os

native {
    fn forest_number(text: Utf8, v: USize) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        ak_text_unsigned(&mut line,cast<U64>(v)); push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn forest_spacing() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s); s.page = 5;
        s.base = ak_terrain_generate(32,64.0,0.0,17);
        if !ak_forest_add(&mut s,false) || !ak_forest_add(&mut s,false) { return 1; }
        let r: AkForestSelection = ak_forest_selection(&s);
        s.nodes[r.output-1].amount = 480.0; s.nodes[r.cluster-1].detail = 0.0;
        if !ak_forest_clearing(&mut s,-32.0,3.0) { return 2; }
        let mut all: Buffer<AkVec3> = buffer<AkVec3>(0);
        for i in 0..9 {
            s.domain.x = cast<F32>(i%3)-1.0; s.domain.z = cast<F32>(i/3)-1.0;
            ak_land_preview(&mut s);
            for j in 0..len(&s.points) {
                let p: AkVec3 = ak_geo_add(s.points[j].p,ak_geo_scale(s.domain,64.0));
                if (p.x+32.0)*(p.x+32.0)+(p.z-3.0)*(p.z-3.0) < 36.0 { return 3; }
                for k in 0..len(&all) { if ak_geo_length_squared(ak_geo_subtract(p,all[k])) < 8.999 { return 4; } }
                push(&mut all,p);
            }
        }
        forest_number("Nine mixed tiles, accepted sites ",len(&all));
        if len(&all) < 1000 { return 5; }
        if !ak_forest_remove(&mut s,2) || !ak_forest_remove(&mut s,0) { return 6; }
        let one: AkForestSelection = ak_forest_selection(&s);
        if one.count != 1 || one.holes != 0 || !ak_land_history(&mut s,false) || !ak_land_history(&mut s,true) { return 7; }
        s.nodes[one.layer-1].amount = 2.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 8; }
        s.nodes[one.layer-1].amount = 0.0; s.nodes[one.band-1].amount = 1.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 9; }
        s.nodes[one.band-1].amount = 0.0; s.nodes[one.slope-1].amount = 2.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 10; }
        s.nodes[one.slope-1].amount = 0.0; s.nodes[one.output-1].detail = 0.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 11; }
        s.nodes[one.output-1].detail = 1.0; ak_land_preview(&mut s);
        if len(&s.points) == 0 { return 12; }
        let graph: Buffer<U8> = ak_land_encode(&s);
        let mut other: AkLandStudio = zero<AkLandStudio>();
        if !ak_land_decode(&mut other,slice(&graph,0,len(&graph))) { return 13; }
        let duplicate: AkLandNode = s.nodes[one.grid-1];
        push(&mut s.nodes,duplicate);
        let invalid: Buffer<U8> = ak_land_encode(&s);
        if len(&invalid) != 0 { return 14; }
        return 0;
    }

    fn cover_ecology() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s); s.page = 5;
        s.base = ak_terrain_generate(32,64.0,0.0,17);
        if !ak_forest_add(&mut s,false) { return 75; }
        let base: AkForestSelection = ak_forest_selection(&s);
        s.nodes[base.cluster-1].detail = 0.0;
        ak_land_preview(&mut s);
        let mut before: Buffer<AkGrovePoint> = buffer<AkGrovePoint>(len(&s.points));
        for i in 0..len(&before) { before[i] = s.points[i]; }
        if len(&before) == 0 || !ak_cover_add(&mut s,0) || len(&s.points) <= len(&before) { return 76; }
        for i in 0..len(&before) {
            let a: AkGrovePoint = before[i]; let b: AkGrovePoint = s.points[i];
            if a.asset != b.asset || a.angle != b.angle || a.scale.x != b.scale.x || a.p.x != b.p.x || a.p.z != b.p.z { return 77; }
        }
        let graph: Buffer<U8> = ak_land_encode(&s);
        let mut copy: AkLandStudio = zero<AkLandStudio>();
        if !ak_land_decode(&mut copy,slice(&graph,0,len(&graph))) || ak_forest_selection(&copy).covers != 6 { return 78; }
        if !ak_land_history(&mut s,false) || ak_forest_selection(&s).covers != 0 || !ak_cover_add(&mut s,1) { return 79; }
        let r: AkForestSelection = ak_forest_selection(&s);
        s.nodes[r.output-1].amount = 0.0;
        s.nodes[r.niche-1].amount = 0.0; s.nodes[r.niche-1].detail = 0.0;
        s.nodes[r.light-1].amount = 1.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 80; }
        s.nodes[r.light-1].amount = -1.0; ak_land_preview(&mut s);
        let full: USize = len(&s.points);
        if full < 250 || !ak_forest_clearing(&mut s,3.0,-2.0) || len(&s.points) >= full { return 81; }
        for i in 0..len(&s.points) {
            let x: F32 = s.points[i].p.x-3.0; let z: F32 = s.points[i].p.z+2.0;
            if x*x+z*z < 36.0 { return 82; }
        }
        s.nodes[r.layer-1].amount = 2.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 83; }
        s.nodes[r.layer-1].amount = 0.0; s.nodes[r.output-1].detail = 0.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 84; }
        s.nodes[r.output-1].detail = 1.0; s.nodes[r.floor_id-1].detail = 0.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 85; }
        s.nodes[r.floor_id-1].amount = 2.5;
        let invalid: Buffer<U8> = ak_land_encode(&s);
        if len(&invalid) != 0 { return 86; }
        // Opposite sides of a signed tile seam, with and without a trunk gap.
        let mut g: AkCoverGrid = ak_cover_grid(64.0);
        let mut trees: Buffer<AkGrovePoint> = buffer<AkGrovePoint>(0);
        push(&mut trees,AkGrovePoint(AkVec3(-31.8,0.0,0.0),r.mix,0.0,AkVec3(1.0,1.0,1.0),0.0));
        ak_cover_index(&mut g,&s.nodes,&trees,64.0,0.0);
        let mut rule: AkLandNode = AkLandNode(130,0,0,1.0,0.6,0,0);
        if ak_cover_light(&g,31.8,0.0,rule) != 0.0 || ak_cover_light(&g,31.4,0.0,rule) < 0.9 ||
            ak_cover_light(&g,29.0,0.0,rule) != 0.0 { return 87; }
        rule.amount = -1.0;
        if ak_cover_light(&g,31.4,0.0,rule) > 0.1 || ak_cover_light(&g,29.0,0.0,rule) != 1.0 { return 88; }
        forest_number("Sun-loving sites without trees ",full);
        return 0;
    }

    fn cover_shapes(lib: &AkMeshLibrary) -> Bool {
        for i in 0..6 {
            let b: AkMeshBinding = lib.ground.cover_assets[i];
            if b.mesh < 10 || b.material == 0 { return false; }
            let m: &AkMesh = &lib.meshes[b.mesh];
            let mat: AkMeshMaterial = lib.materials[b.material];
            if !ak_geo_valid_aabb(m.bounds) || len(&m.levels) != 2 || mat.texture.index == 0 ||
                mat.maps.images[0] == 0 || (mat.effect == 0) != (i == 3) { return false; }
            if len(&lib.textures[mat.texture.index].levels) < 2 { return false; }
            let mut last: USize = len(&m.indices);
            for j in 0..2 {
                let l: &AkMeshLod = &m.levels[j];
                if len(&l.indices) >= last || len(&l.indices) == 0 || len(&l.indices)%3 != 0 { return false; }
                last = len(&l.indices);
                for k in 0..last { if cast<USize>(l.indices[k]) >= len(&m.vertices) { return false; } }
            }
        }
        return true;
    }

    fn forest_interact(s: &mut AkScene, lib: &AkMeshLibrary) -> I32 {
        if !s.world.foliage.active || s.world.foliage.stats.builds != 1 { return 101; }
        let count: USize = len(&s.world.foliage.grid.plants);
        let mut tree: USize = count;
        let mut grass: USize = count;
        let mut other: USize = count;
        for i in 0..count {
            let item: AkLivingStem = s.world.foliage.grid.plants[i];
            if item.tile != 0 { continue; }
            if item.tag.family == 7 && item.count != 0 {
                if tree == count { tree = i; }
                else if other == count { other = i; }
            }
            if item.tag.family == 2 && grass == count { grass = i; }
        }
        if tree == count || grass == count || other == count { return 102; }
        forest_number("Interactive instances ",count);
        let origin: AkWorldPosition = s.world.foliage.grid.plants[grass].rest.position;
        ak_forest_sync(&mut s.world,lib,origin);
        let mut w: AkPhysicsWorld = zero<AkPhysicsWorld>();
        w.config.gravity.y = -9.81;
        ak_forest_tick(&mut s.world,&mut w,0.0166666667);
        let tilt: AkVec3 = s.world.foliage.grid.plants[grass].wind;
        s.world.weather = ak_weather_default(); s.world.weather.wind = 3.0;
        ak_forest_tick(&mut s.world,&mut w,0.05);
        if ak_geo_length_squared(tilt) == 0.0 ||
            ak_geo_length_squared(ak_geo_subtract(s.world.foliage.grid.plants[grass].wind,tilt)) == 0.0 ||
            s.world.foliage.stats.builds != 1 || s.world.foliage.stats.wind == 0 { return 103; }
        // A driven capsule and a fast oriented box both cross the same patch.
        s.world.weather.wind = 0.0;
        resize(&mut w.colliders,1); resize(&mut w.bodies,1);
        w.bodies[0].kind = 1; w.bodies[0].flags = 1; w.bodies[0].driven = true;
        w.bodies[0].position = ak_world_add_offset(origin,AkVec3(0.1,0.36,0.1),1024.0);
        w.bodies[0].rotation = ak_geo_quat_identity();
        w.colliders[0].kind = 3; w.colliders[0].flags = 1;
        w.colliders[0].half_height = 0.31; w.colliders[0].radius = 0.25;
        ak_forest_tick(&mut s.world,&mut w,0.05);
        if s.world.foliage.stats.touches == 0 || !s.world.foliage.grid.plants[grass].spring.active ||
            ak_geo_length_squared(s.world.foliage.grid.plants[grass].spring.tilt) < 0.001 ||
            ak_geo_length_squared(s.world.foliage.grid.plants[grass].wind) != 0.0 { return 104; }
        let hits: U64 = s.world.foliage.stats.touches;
        w.colliders[0].kind = 1; w.colliders[0].extent = AkVec3(0.2,0.26,0.27);
        w.bodies[0].rotation = ak_geo_axis_angle(AkVec3(0.0,1.0,0.0),0.7);
        w.bodies[0].kind = 2; w.bodies[0].driven = false; w.bodies[0].mass = 1000.0;
        w.bodies[0].position = ak_world_add_offset(origin,AkVec3(1.7,0.22,0.0),1024.0);
        w.bodies[0].velocity.x = 68.0; w.bodies[0].entity.index = 9;
        ak_forest_tick(&mut s.world,&mut w,0.05);
        if s.world.foliage.stats.touches <= hits || s.world.foliage.stats.tests >= cast<U64>(count) { return 105; }
        resize(&mut w.colliders,0);
        for j in 0..150 { ak_forest_tick(&mut s.world,&mut w,0.0166666667); }
        if len(&s.world.foliage.grid.awake) != 0 || ak_geo_length_squared(s.world.foliage.grid.plants[grass].spring.tilt) != 0.0 { return 106; }
        let stem: AkLivingStem = s.world.foliage.grid.plants[tree];
        let key: AkStemKey = s.world.foliage.grid.tiles[stem.tile].key;
        let ref: AkWorldPosition = stem.rest.position;
        let cap: AkPhysicsShape = ak_stem_branch(&s.world.foliage.grid,tree,ref,0);
        let center: AkVec3 = ak_geo_scale(ak_geo_add(cap.a,cap.b),0.5);
        let mut pos: AkWorldPosition = ak_world_add_offset(ref,center,1024.0);
        let before: AkWorldPosition = pos;
        let mut vel: AkVec3 = zero<AkVec3>();
        ak_stem_character(&s.world.foliage,zero<AkVec3>(),0.15,0.23,&mut pos,&mut vel);
        if ak_geo_length_squared(ak_world_relative(pos,before,1024.0)) < 0.01 { return 107; }
        let mut shot: AkFlight = zero<AkFlight>();
        shot.velocity.x = 320.0;
        shot.position = ak_world_add_offset(before,AkVec3(-0.9,0.0,0.0),1024.0);
        let mut limit: AkFlightHit = zero<AkFlightHit>();
        limit.time = 1.0;
        let hit: AkFlightHit = ak_timber_cast(&s.world.foliage,&shot,AkVec3(1.8,0.0,0.0),0.004,limit);
        if !hit.hit || hit.collider != 2147483648+tree || hit.time > 0.51 || hit.path <= 0.0 { return 108; }
        let mut g: AkGameState = zero<AkGameState>();
        let mut p: AkWeaponProfile = ak_weapon_default(1);
        p.passes = 0; p.bounces = 0; p.mass = 0.0001;
        shot.position = ak_world_add_offset(shot.position,AkVec3(hit.time*1.8,0.0,0.0),1024.0);
        if ak_flight_impact(s,&mut g,&mut shot,p,hit) != 1 || s.world.foliage.stats.shots != 1 ||
            ak_stem_broken(&s.world.foliage,tree) || s.world.foliage.grid.plants[tree].scar == 0 { return 109; }
        let force: AkVec3 = AkVec3(1.0,0.0,0.0);
        // Cross the entire trunk in one tick. The vehicle must do work once,
        // retain momentum after fracture, and not hit a second upright collider.
        resize(&mut w.colliders,1);
        w.colliders[0].kind = 1; w.colliders[0].flags = 1;
        w.colliders[0].extent = AkVec3(0.35,0.44,0.37);
        w.bodies[0].mass = 4800.0;
        w.bodies[0].position = ak_world_add_offset(ref,AkVec3(1.7,1.31,0.0),1024.0);
        w.bodies[0].velocity = AkVec3(68.0,0.0,0.0);
        ak_forest_tick(&mut s.world,&mut w,0.05);
        if w.bodies[0].velocity.x >= 68.0 || w.bodies[0].velocity.x <= 0.0 ||
            !ak_stem_broken(&s.world.foliage,tree) || ak_stem_damage(&mut s.world.foliage,tree,1.0e8,force) ||
            len(&s.world.foliage.grid.logs) != 1 { return 110; }
        resize(&mut w.colliders,0);
        ak_timber_chips(&mut s.world);
        if len(&s.world.pieces) < 5 || ak_stem_extras(&s.world.foliage,stem.tile) != 1 { return 111; }
        let saved: AkStemKey = ak_stem_key(&s.world.foliage.grid.tiles[stem.tile],stem.tag);
        let mut a: AkArchive = zero<AkArchive>();
        let mut media: AkMediaState = zero<AkMediaState>();
        let mut snapshot: AkSaveView = zero<AkSaveView>();
        snapshot.view = ak_geo_quat_identity(); snapshot.tangent = 1.0;
        if !ak_sync_progress(&mut a,s,&mut g,&mut media,&mut snapshot) { return 112; }
        resize(&mut a.bytes,a.at); a.reading = true; a.at = 0;
        if !ak_sync_progress(&mut a,s,&mut g,&mut media,&mut snapshot) || a.at != len(&a.bytes) ||
            len(&s.world.foliage.falling) != 1 { return 113; }
        ak_forest_sync(&mut s.world,lib,origin);
        if !ak_stem_broken(&s.world.foliage,tree) { return 114; }
        for j in 0..300 { ak_forest_tick(&mut s.world,&mut w,0.0166666667); }
        let slot: USize = ak_stem_find(&s.world.foliage,saved);
        if slot == 0 || !s.world.foliage.scars[slot-1].settled || len(&s.world.foliage.falling) != 0 { return 115; }
        let log: AkPhysicsShape = ak_timber_shape(&s.world.foliage.grid.plants[tree],ref,true,0);
        if log.b.x < 0.2*stem.height || log.radius <= 0.0 || s.world.foliage.grid.plants[tree].pose.binding.mesh != stem.rest.binding.mesh { return 116; }
        let point: AkWorldPosition = s.world.foliage.grid.plants[other].rest.position;
        p.blast = 1.0;
        let none: USize = len(&s.physics.colliders);
        ak_weapon_blast(s,&mut g,AkEntityId(key.owner,key.generation),p,point,force,none);
        if s.world.foliage.stats.blasts != 1 || s.world.foliage.grid.plants[other].scar == 0 { return 117; }
        let mut damaged: AkArchive = zero<AkArchive>();
        if !ak_sync_forest(&mut damaged,&mut s.world) { return 118; }
        resize(&mut damaged.bytes,damaged.at); damaged.reading = true; damaged.at = 0;
        let end: USize = len(&damaged.bytes)-1;
        let tail: U8 = damaged.bytes[end];
        resize(&mut damaged.bytes,end);
        if ak_sync_forest(&mut damaged,&mut s.world) { return 119; }
        push(&mut damaged.bytes,tail); damaged.at = 0; damaged.bad = false;
        if !ak_sync_forest(&mut damaged,&mut s.world) { return 120; }
        ak_forest_sync(&mut s.world,lib,origin);
        forest_number("Cells in grid ",len(&s.world.foliage.grid.cells));
        return 0;
    }


    fn forest_motion(s: &mut AkScene, source: &mut AkAssetSource, settings: &AkProjectSettings, infinite: Bool) -> I32 {
        if !ak_forest_pending(&s.world) { return 121; }
        let mut state: AkResidency = ak_residency_create(&s.world,settings);
        let mut system: AkCharacterSystem = zero<AkCharacterSystem>();
        resize(&mut system.controllers,1);
        let mut key: AkStemKey = zero<AkStemKey>();
        for j in 0..3 {
            if !infinite && j != 0 { break; }
            let mut eye: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
            if j == 1 { eye = ak_world_make(-4096.0,0.0,5120.0,1024.0); }
            ak_residency_drain(&mut state,source,&s.world,eye);
            if state.issue.status != 0 || state.waiting || !ak_ground_tick(&mut state.library,&s.world,eye,true) { return 122; }
            ak_forest_sync(&mut s.world,&state.library,eye);
            ak_ground_support(&state.library,&s.world,&mut system);
            let mut rocks: USize = 0;
            for k in 0..len(&s.world.foliage.grid.tiles) {
                let t: &AkStemTile = &s.world.foliage.grid.tiles[k];
                for h in 0..len(&t.obstacles) { if !t.obstacles[h] { rocks = rocks+1; } }
            }
            if len(&system.field.plants) != 0 || len(&system.field.trunks) != rocks { return 123; }
            if j == 0 {
                let code: I32 = forest_interact(s,&state.library);
                if code != 0 { return code; }
                key = s.world.foliage.scars[0].key;
            } else if j == 1 {
                if len(&s.world.foliage.grid.logs) != 0 { return 124; }
            } else {
                if len(&s.world.foliage.grid.logs) == 0 || ak_stem_find(&s.world.foliage,key) == 0 { return 125; }
                let index: USize = s.world.foliage.grid.logs[0];
                if !ak_stem_broken(&s.world.foliage,index) { return 126; }
            }
        }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,512,288) { return 127; }
        let mut view: AkView = ak_view_default();
        view.distance = 100.0; view.pitch = 22.0; view.aspect = 512.0/288.0;
        let live: AkVkScene = ak_vk_scene(&s.world,ak_view_camera(view),&state.library,true);
        if live.status.result != 0 || live.gpu.live_groups == 0 { return 147; }
        forest_number("GPU dynamic groups ",live.gpu.live_groups);
        if ak_vk_render_deferred(&mut frame,&s.world,ak_view_camera(view),&state.library,false).result != 0 ||
            frame.gpu_stats[0]+frame.gpu_stats[1]+frame.gpu_stats[2] == 0 { return 128; }
        return 0;
    }

    fn forest_layout(lib: &AkMeshLibrary) -> U64 {
        let mut h: U64 = 1;
        for i in 0..len(&lib.ground.tiles) {
            let tile: &AkGroundTile = &lib.ground.tiles[i];
            if len(&tile.objects) != len(&tile.rotations) { return 0; }
            let mesh: &AkMesh = &lib.meshes[tile.shape.binding.mesh];
            for v in 0..len(&mesh.vertices) {
                h = ak_sun_vec(ak_sun_vec(h,mesh.vertices[v].position),mesh.vertices[v].normal);
            }
            h = ak_sun_mix(h,cast<U64>(len(&tile.trunks)));
            for k in 0..len(&tile.objects) {
                let item: AkGroundItem = tile.objects[k];
                let t: AkEulerTransform = AkEulerTransform(zero<AkVec3>(),item.rotation,item.scale);
                h = ak_sun_mix(h,ak_sun_stamp(item.position,t,zero<AkWorldCell>(),item.binding));
            }
        }
        return h;
    }

    fn forest_window(w: &AkWorld, lib: &mut AkMeshLibrary) -> I32 {
        let original: U64 = forest_layout(&*lib);
        if original == 0 || lib.ground.window.parallel_ == 0 { return 131; }
        let width: U64 = cast<U64>(lib.ground.ring);
        let mut centre: AkWorldPosition = zero<AkWorldPosition>();
        for step in 0..2 {
            let mut dir: AkVec3 = AkVec3(-64.0,0.0,0.0);
            let mut samples: U64 = width;
            let mut tiles: U64 = 3;
            if step == 1 { dir = AkVec3(64.0,0.0,-64.0); samples = 2*width-1; tiles = 5; }
            let near: AkWorldPosition = ak_world_add_offset(centre,ak_geo_scale(dir,0.36),1024.0);
            let next: AkWorldPosition = ak_world_add_offset(centre,dir,1024.0);
            let built: U64 = lib.ground.window.rebuilt;
            let baked: U64 = lib.ground.window.baked;
            let adopted: U64 = lib.ground.window.adopted;
            let reused: U64 = lib.ground.window.reused;
            let sampled: U64 = lib.ground.window.sampled;
            let epoch: U64 = lib.generation;
            if ak_ground_tick(lib,w,near,true) || len(&lib.ground.window.flight) != 1 { return 132; }
            if task_wait(&lib.ground.window.flight[0].task,30000) != 2 { return 133; }
            if ak_ground_tick(lib,w,near,true) || lib.generation != epoch || len(&lib.ground.window.flight) != 0 { return 134; }
            if lib.ground.window.baked != baked+tiles || cast<U64>(len(&lib.ground.window.strip)) != tiles { return 149; }
            if !ak_ground_tick(lib,w,next,true) || lib.ground.window.sampled != sampled ||
                lib.ground.window.adopted != adopted+tiles || len(&lib.ground.window.strip) != 0 ||
                lib.ground.window.reused != reused+samples || lib.ground.window.rebuilt != built+tiles { return 135; }
            let warm: U64 = forest_layout(&*lib);
            lib.workers.serial = true;
            if !ak_ground_tick(lib,w,centre,true) || !ak_ground_tick(lib,w,next,true) || forest_layout(&*lib) != warm { return 136; }
            lib.workers.serial = false;
            centre = next;
        }
        forest_number("Prefetched samples used ",cast<USize>(lib.ground.window.reused));
        forest_number("Prefetched terrain meshes used ",cast<USize>(lib.ground.window.adopted));
        if !ak_ground_tick(lib,w,zero<AkWorldPosition>(),true) || forest_layout(&*lib) != original { return 137; }
        return 0;
    }

    fn forest_packet(w: &AkWorld, lib: &mut AkMeshLibrary, camera: AkRasterCamera) -> I32 {
        lib.policy.rays = 7;
        let scene: AkVkScene = ak_vk_scene(w,camera,&*lib,true);
        if scene.status.result != 0 || scene.gpu.mask_groups == 0 || scene.gpu.mask_words >= cast<USize>(scene.gpu.words[3110]) { return 140; }
        let mut packet: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_pack(&mut packet,&scene.ray_objects,&*lib,134217728,true).result != 0 ||
            packet.tree_sections < 2 || packet.wind_instances <= packet.wind_variants || packet.wind_variants == 0 { return 141; }
        forest_number("Masked workgroups ",scene.gpu.mask_groups);
        forest_number("LOD mask words ",scene.gpu.mask_words);
        forest_number("RT wind instances ",packet.wind_instances);
        forest_number("RT wind variants ",packet.wind_variants);
        forest_number("RT shapes ",len(&packet.shapes));
        forest_number("RT hit bytes ",len(&packet.words)*4);
        let mut verified: USize = 0;
        for i in 0..len(&packet.sections) {
            let part: AkRaySection = packet.sections[i];
            let slot: USize = scene.ray_objects.buckets[part.bucket].binding.mesh;
            let m: &AkMesh = &lib.meshes[slot];
            if m.canopy.key == 0 { continue; }
            let shape: AkRayShape = packet.shapes[part.shape];
            let table: USize = cast<USize>(packet.words[part.material+19]);
            if table == 0 || shape.primitives*3 != len(&m.indices) || shape.vertices > len(&m.vertices) { return 142; }
            for j in 0..len(&m.ranges) {
                let r: AkMeshRange = m.ranges[j];
                if r.count == 0 { continue; }
                let image: USize = lib.materials[r.material].texture.index;
                for k in 0..(r.count/3) {
                    let desc: USize = cast<USize>(packet.words[table+r.first/3+k]);
                    if cast<USize>(packet.words[desc+1]) != shape.index || cast<USize>(packet.words[desc+2]) != packet.images[image] { return 143; }
                }
                verified = verified+1;
            }
        }
        if verified != packet.tree_sections { return 144; }
        lib.workers.serial = true;
        let other: AkVkScene = ak_vk_scene(w,camera,&*lib,true);
        lib.workers.serial = false;
        lib.policy.rays = 0;
        if other.status.result != 0 || len(&scene.gpu.words) != len(&other.gpu.words) { return 145; }
        for i in 0..len(&scene.gpu.words) { if scene.gpu.words[i] != other.gpu.words[i] { return 146; } }
        return 0;
    }

    fn forest_regions(scene: &mut AkScene, lib: &mut AkMeshLibrary) -> I32 {
        let eye: AkWorldPosition = zero<AkWorldPosition>();
        let a: AkWorldPosition = ak_world_make(-4096.0,0.0,5120.0,1024.0);
        let b: AkWorldPosition = ak_world_make(1024.0,0.0,-5120.0,1024.0);
        let c: AkWorldPosition = ak_world_make(-4032.0,0.0,5120.0,1024.0);
        let first: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Remote A")));
        let second: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Remote B")));
        let i: USize = cast<USize>(first.index)-1; let j: USize = cast<USize>(second.index)-1;
        ak_ecs_set_position(&mut scene.world.entities[i],a,true);
        ak_ecs_set_position(&mut scene.world.entities[j],b,true);
        scene.world.entities[i].region = ak_region_default(1);
        scene.world.entities[j].region = ak_region_default(3);
        push(&mut scene.world.regions,first.index); push(&mut scene.world.regions,second.index);
        let primary: U64 = lib.ground.window.rebuilt;
        if !ak_ground_tick(lib,&scene.world,eye,true) || ak_ground_tick(lib,&scene.world,eye,true) ||
            lib.ground.extra != 18 || lib.ground.remote_built != 18 || lib.ground.clipped != 0 { return 175; }
        let meshes: USize = len(&lib.meshes); let textures: USize = len(&lib.textures);
        for k in 9..len(&lib.ground.tiles) {
            let item: &AkGroundTile = &lib.ground.tiles[k];
            if !item.valid || len(&item.patch.heights) != 33*33 || len(&item.objects) == 0 { return 176; }
            for h in 9..k {
                let other: &AkGroundTile = &lib.ground.tiles[h];
                if other.x == item.x && other.z == item.z { return 177; }
            }
        }
        ak_ecs_set_position(&mut scene.world.entities[i],c,true);
        if !ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.remote_built != 21 || lib.ground.remote_reused != 15 ||
            len(&lib.meshes) != meshes || len(&lib.textures) != textures { return 178; }
        ak_ecs_set_position(&mut scene.world.entities[j],c,true);
        if !ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.extra != 9 || lib.ground.remote_built != 21 { return 179; }
        resize(&mut scene.characters.controllers,1); resize(&mut scene.physics.bodies,1);
        scene.characters.controllers[0].flags = 1; scene.characters.controllers[0].body = 0;
        scene.physics.bodies[0].flags = 1; scene.physics.bodies[0].position = c;
        ak_ground_support_scene(&*lib,scene);
        let visual: AkTerrainPoint = ak_character_field_sample(&scene.characters.field,64.0,-4032.0,5120.0);
        if !visual.hit || scene.characters.field.visible != 9 || len(&scene.characters.field.patches) != 9 { return 180; }

        // Simulation retains the same height and vegetation contacts without
        // scheduling any renderer resources, even on a stationary camera.
        scene.world.entities[i].region.mode = 2; scene.world.entities[j].region.mode = 2;
        scene.physics.bodies[0].dormant = true;
        if !ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.extra != 0 || len(&lib.ground.tiles) != 9 { return 181; }
        ak_ground_support_scene(&*lib,scene);
        let sim: AkTerrainPoint = ak_character_field_sample(&scene.characters.field,64.0,-4032.0,5120.0);
        if !sim.hit || sim.p.y != visual.p.y || scene.characters.field.visible != 0 || len(&scene.characters.field.patches) != 1 ||
            len(&scene.characters.field.plants) <= scene.characters.field.base_plants { return 182; }
        scene.physics.bodies[0].dormant = false;
        scene.physics.bodies[0].position = ak_world_make(-4060.0,0.0,5120.0,1024.0);
        ak_ground_support_scene(&*lib,scene);
        if len(&scene.characters.field.patches) != 2 || !ak_character_field_sample(&scene.characters.field,64.0,-4096.0,5120.0).hit { return 183; }
        scene.physics.bodies[0].position = b;
        ak_ground_support_scene(&*lib,scene);
        if len(&scene.characters.field.patches) != 1 || !ak_character_field_sample(&scene.characters.field,64.0,1024.0,-5120.0).hit ||
            ak_character_field_sample(&scene.characters.field,64.0,-4032.0,5120.0).hit ||
            ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.window.rebuilt != primary { return 184; }

        // One column outside the camera, with the other six requests already
        // covered. Check the shared heights and normals across that boundary.
        scene.world.entities[i].region.mode = 1;
        ak_ecs_set_position(&mut scene.world.entities[i],ak_world_make(-64.0,0.0,0.0,1024.0),true);
        if !ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.extra != 3 || len(&lib.meshes) != meshes ||
            len(&lib.textures) != textures || ak_ground_limit(256,true) >= ak_ground_limit(32,true) { return 185; }
        for k in 9..12 {
            let extra: &AkGroundTile = &lib.ground.tiles[k];
            let local: &AkGroundTile = &lib.ground.tiles[ak_ground_index(-1,extra.z,3)];
            if extra.x != -2 || local.x != -1 { return 186; }
            for u in 0..33 {
                let left: AkMeshVertex = lib.meshes[extra.shape.binding.mesh].vertices[u*33+32];
                let right: AkMeshVertex = lib.meshes[local.shape.binding.mesh].vertices[u*33];
                if left.position.y != right.position.y || ak_geo_length_squared(ak_geo_subtract(left.normal,right.normal)) != 0.0 { return 187; }
            }
        }
        ak_ground_support_scene(&*lib,scene);
        if scene.characters.field.sampled != 3 || lib.ground.window.rebuilt != primary ||
            !ak_ground_tick(lib,&scene.world,ak_world_make(64.0,0.0,0.0,1024.0),true) || lib.ground.extra != 6 { return 190; }
        ak_ground_support_scene(&*lib,scene);
        if scene.characters.field.sampled != 3 || !ak_character_field_sample(&scene.characters.field,64.0,1024.0,-5120.0).hit { return 191; }
        if !ak_ecs_destroy(&mut scene.world,first) || !ak_ecs_destroy(&mut scene.world,second) ||
            !ak_ground_tick(lib,&scene.world,eye,true) || lib.ground.extra != 0 { return 188; }
        ak_ground_support_scene(&*lib,scene);
        if len(&scene.characters.field.patches) != 0 || len(&scene.characters.field.plants) != scene.characters.field.base_plants { return 189; }
        forest_number("WORLD2 remote terrain tiles built ",cast<USize>(lib.ground.remote_built));
        return 0;
    }

    fn forest_world(path: Slice<U8>, infinite: Bool, cover: Bool, motion: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 21; }
        let unused: AkEntityId = app.doc.live.selected;
        if !ak_land_create(&mut app.doc,origin,64.0,32,0.0,17) { return 22; }
        let root: AkEntityId = app.doc.live.selected;
        app.doc.live.selected = unused;
        if !ak_edit_delete(&mut app.doc) { return 23; }
        app.doc.live.selected = root;
        app.terrain.page = 5;
        ak_land_preset(&app.doc,&mut app.terrain);
        if infinite {
            resize(&mut app.terrain.nodes,0);
            ak_recipe_node(&mut app.terrain,1,0,0,2.0,4.0,0,0);
            ak_recipe_node(&mut app.terrain,12,1,0,2.0,3.0,1,0);
            ak_recipe_node(&mut app.terrain,81,2,0,1.0,17.0,2,0);
        }
        if !ak_forest_add(&mut app.terrain,!infinite) || !ak_forest_file(&mut app.terrain,slice(&path,at,len(path)-at)) { return 24; }
        let r: AkForestSelection = ak_forest_selection(&app.terrain);
        app.terrain.nodes[r.cluster-1].detail = 0.0;
        app.terrain.nodes[r.band-1].amount = -100.0;
        ak_land_preview(&mut app.terrain);
        let trees: USize = len(&app.terrain.points);
        if cover {
            if !ak_cover_add(&mut app.terrain,0) { return 61; }
            if ak_cover_add(&mut app.terrain,0) { return 62; }
            if ak_forest_selection(&app.terrain).covers != 6 || len(&app.terrain.points) <= trees { return 63; }
        }
        if cover && infinite {
            let c: AkForestSelection = ak_forest_selection(&app.terrain);
            let density: F32 = app.terrain.nodes[c.floor_id-1].detail;
            app.terrain.nodes[c.floor_id-1].detail = density+200.0;
            if !ak_cover_cached(&app.terrain.forest.crowns,&app.terrain.nodes,app.terrain.domain,32,64.0,17) { return 90; }
            ak_land_preview(&mut app.terrain);
            app.terrain.nodes[c.floor_id-1].detail = density;
            app.terrain.nodes[c.output-1].amount = 0.0;
            if ak_cover_cached(&app.terrain.forest.crowns,&app.terrain.nodes,app.terrain.domain,32,64.0,17) { return 91; }
            app.terrain.nodes[c.output-1].amount = 220.0; ak_land_preview(&mut app.terrain);
        }
        let amount: USize = len(&app.terrain.points);
        if motion && (!ak_forest_motion_edit(&mut app.terrain,r,1) || len(&app.terrain.points) != amount) { return 100; }
        if amount < 10 || !ak_land_bake(&mut app.doc,&app.terrain,false,false) { return 25; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 { return 26; }
        if cover && os_arg_count() == 2 {
            let mut file: Utf8 = "Cover.akscene";
            if infinite { file = "Stream.akscene"; }
            if motion { file = "Motion.akscene"; if infinite { file = "Woods.akscene"; } }
            if ak_scene_save(&app.doc.live.scene,utf8_bytes(file)) != 0 { return 64; }
        }
        let mut restored: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        if restored.status != 0 { return 27; }
        if motion {
            let config: AkProjectSettings = ak_settings_default();
            let mut assets: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
            return forest_motion(&mut restored.scene,&mut assets,&config,infinite);
        }
        if ak_forest_pending(&restored.scene.world) { return 129; }
        let w: &AkWorld = &restored.scene.world;
        let mut asset: USize = 0;
        for i in 0..len(&w.entities) {
            let t: &AkTerrain = &w.entities[i].terrain;
            if t.cells == 0 { continue; }
            if !infinite { for j in 0..len(&t.heights) { if t.heights[j] != 0.0 { return 28; } } }
            for j in 0..len(&t.nodes) {
                let n: AkLandNode = t.nodes[j];
                if n.kind != 77 { continue; }
                let id: AkEntityId = AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail));
                if ak_ecs_row(w,id) == 0 || ak_ecs_visible(&w.entities[cast<USize>(id.index)-1]) { return 29; }
                asset = cast<USize>(id.index);
            }
        }
        if asset == 0 { return 30; }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
        let settings: AkProjectSettings = ak_settings_default();
        let mut state: AkResidency = ak_residency_create(w,&settings);
        let mut system: AkCharacterSystem = zero<AkCharacterSystem>();
        resize(&mut system.controllers,1);
        let mut prev: Buffer<AkVec3> = buffer<AkVec3>(0);
        for j in 0..3 {
            if !infinite && j != 0 { break; }
            let mut eye: AkWorldPosition = origin;
            if j == 1 { eye = ak_world_make(-4096.0,0.0,5120.0,1024.0); }
            ak_residency_drain(&mut state,&mut source,w,eye);
            if state.issue.status != 0 || state.waiting { return 31; }
            if !ak_ground_tick(&mut state.library,w,eye,true) || ak_ground_tick(&mut state.library,w,eye,true) { return 32; }
            let b: AkMeshBinding = state.library.bindings[asset-1];
            if b.mesh == 0 || state.library.meshes[b.mesh].canopy.key == 0 { return 33; }
            ak_ground_support(&state.library,w,&mut system);
            if len(&system.field.plants) == 0 || len(&system.field.trunks) == 0 { return 34; }
            forest_number("TreeGen instances ",len(&system.field.plants));
            forest_number("Pine instances ",len(&system.field.trunks));
            if !cover && !infinite && len(&system.field.plants)+len(&system.field.trunks) != amount { return 35; }
            if cover {
                if !cover_shapes(&state.library) || (infinite && state.library.ground.ring != 5) { return 65; }
                if j != 1 {
                    let tile: &AkGroundTile = &state.library.ground.tiles[0];
                    forest_number("Authoring tile with ground cover ",len(&tile.objects));
                    if len(&tile.objects) != amount { forest_number("Preview ",amount); return 66; }
                    for k in 0..amount {
                        let p: AkVec3 = ak_world_relative(tile.objects[k].position,origin,1024.0);
                        let q: AkVec3 = app.terrain.points[k].p;
                        if abs(p.x-q.x) > 0.0001 || abs(p.z-q.z) > 0.0001 { return 67; }
                    }
                }
            }
            if j == 2 && len(&prev) != len(&system.field.plants) { return 36; }
            for k in 0..len(&system.field.plants) {
                let p: AkVec3 = ak_world_relative(system.field.plants[k].pos,origin,1024.0);
                if j == 0 { push(&mut prev,p); }
                if j == 2 && ak_geo_length_squared(ak_geo_subtract(p,prev[k])) != 0.0 { return 37; }
            }
        }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,512,288) { return 38; }
        let mut view: AkView = ak_view_default();
        view.distance = 100.0; view.pitch = 22.0; view.aspect = 512.0/288.0;
        if ak_vk_render_deferred(&mut frame,w,ak_view_camera(view),&state.library,false).result != 0 ||
            frame.gpu_stats[0]+frame.gpu_stats[1]+frame.gpu_stats[2] == 0 { return 39; }
        if cover && os_arg_count() == 2 {
            let mut file: Utf8 = "floor.bmp";
            if infinite { file = "stream.bmp"; }
            if ak_raster_save(&frame,utf8_bytes(file)) != 0 { return 68; }
        }
        if infinite {
            if cover {
                let status: I32 = forest_packet(w,&mut state.library,ak_view_camera(view));
                if status != 0 { return status; }
            }
            let window: I32 = forest_window(w,&mut state.library);
            if window != 0 { return window; }
            let mut regions: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
            if regions.status != 0 { return 27; }
            return forest_regions(&mut regions.scene,&mut state.library);
        }
        return 0;
    }

    fn forest_click(app: &mut AkEditor, vp: AkRect, r: AkRect) -> Bool {
        return ak_land_click(app,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn forest_editor(path: Slice<U8>) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,32,1.0,17) { return 40; }
        let vp: AkRect = AkRect(0,0,720,400);
        if !forest_click(&mut app,vp,ak_land_button(vp,0)) || !forest_click(&mut app,vp,ak_land_tab(vp,5)) ||
            app.terrain.page != 5 || !forest_click(&mut app,vp,ak_forest_box(vp,4,0,1)) { return 41; }
        let a: AkForestSelection = ak_forest_selection(&app.terrain);
        if a.entries != 1 || a.count != 1 || !ak_forest_press(&mut app,vp,33,164,-1) ||
            app.terrain.nodes[a.band-1].amount != -1.0 { return 42; }
        if !forest_click(&mut app,vp,ak_forest_box(vp,1,1,6)) || !ak_land_click(&mut app,vp,166,251,1) { return 43; }
        let b: AkForestSelection = ak_forest_selection(&app.terrain);
        if b.entries != 2 || !ak_forest_asset_drop(&mut app,slice(&path,at,len(path)-at)) { return 44; }
        let d: AkForestSelection = ak_forest_selection(&app.terrain);
        if d.entries != 3 || !forest_click(&mut app,vp,ak_forest_box(vp,1,3,6)) || !ak_land_click(&mut app,vp,481,214,1) { return 45; }
        let hole: AkForestSelection = ak_forest_selection(&app.terrain);
        if hole.holes != 1 || app.terrain.nodes[hole.pin-1].amount != 0.0 { return 46; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,720,400) { return 47; }
        for i in 0..6 {
            if !forest_click(&mut app,vp,ak_forest_box(vp,1,i,6)) || app.terrain.forest.tab != i { return 48; }
            if i == 4 {
                if !forest_click(&mut app,vp,ak_forest_box(vp,8,0,3)) || ak_forest_selection(&app.terrain).covers != 6 { return 69; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,2,3,4)) { return 70; }
                let next: AkForestSelection = ak_forest_selection(&app.terrain);
                if next.layer_at != 1 || !ak_forest_press(&mut app,vp,33,164,1) || app.terrain.nodes[next.floor_id-1].detail != 2700.0 { return 71; }
                if !ak_forest_asset_drop(&mut app,slice(&path,at,len(path)-at)) ||
                    ak_forest_selection(&app.terrain).custom == 0 { return 72; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,8,2,3)) || ak_forest_selection(&app.terrain).custom != 0 { return 73; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,3,1,2)) || ak_forest_selection(&app.terrain).covers != 5 ||
                    !ak_land_history(&mut app.terrain,false) || ak_forest_selection(&app.terrain).covers != 6 { return 74; }
            }
            if i == 5 {
                if !forest_click(&mut app,vp,ak_forest_box(vp,4,0,1)) || !ak_forest_dynamics(&app.terrain.nodes).enabled { return 130; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,2,0,3)) || ak_forest_dynamics(&app.terrain.nodes).enabled { return 131; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,2,1,3)) || !ak_forest_dynamics(&app.terrain.nodes).enabled { return 132; }
                if !forest_click(&mut app,vp,ak_forest_box(vp,2,2,3)) { return 133; }
                let reset: AkForestSelection = ak_forest_selection(&app.terrain);
                if reset.sway[4] != 0 ||
                    !ak_land_history(&mut app.terrain,false) || !ak_forest_dynamics(&app.terrain.nodes).enabled { return 133; }
            }
            ak_land_draw(&mut canvas,&app,vp);
            if os_arg_count() == 2 {
                let files: Array<Utf8,6> = array<Array<Utf8,6>>("habitat.bmp","species.bmp","pattern.bmp","clearings.bmp","cover.bmp","motion.bmp");
                if ak_raster_save(&canvas.frame,utf8_bytes(files[i])) != 0 { return 49; }
            }
        }
        if !forest_click(&mut app,vp,ak_forest_box(vp,1,4,6)) { return 134; }
        // The cover and tree layers intentionally share one hidden Project source.
        if !ak_forest_asset_drop(&mut app,slice(&path,at,len(path)-at)) { return 89; }
        let count: USize = len(&app.doc.live.scene.world.order);
        if !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) || len(&app.doc.live.scene.world.order) != count+1 { return 50; }
        if !ak_edit_history(&mut app.doc,false) || len(&app.doc.live.scene.world.order) != count ||
            !ak_edit_history(&mut app.doc,true) || len(&app.doc.live.scene.world.order) != count+1 { return 51; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            len(&app.doc.library.ground.tiles) != 1 || len(&app.doc.library.ground.tiles[0].objects) == 0 { return 52; }
        let owner: AkEntityId = app.doc.live.selected;
        let before: USize = len(&app.doc.library.meshes);
        let materials: USize = len(&app.doc.library.materials);
        let textures: USize = len(&app.doc.library.textures);
        for i in 0..5 {
            app.doc.live.scene.world.weather.level = cast<F32>(i+1)*0.1;
            if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
                len(&app.doc.library.meshes) != before || len(&app.doc.library.materials) != materials ||
                len(&app.doc.library.textures) != textures { return 54; }
        }
        if !ak_family_duplicate(&mut app.doc) { return 55; }
        let copy: AkEntityId = app.doc.live.selected;
        if copy.index == owner.index { return 56; }
        let mut found: USize = 0;
        {
            let t: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(copy.index)-1].terrain;
            for i in 0..len(&t.nodes) {
                let node: AkLandNode = t.nodes[i];
                if node.kind != 77 { continue; }
                let id: AkEntityId = AkEntityId(cast<U32>(node.amount),cast<U32>(node.detail));
                if ak_ecs_row(&app.doc.live.scene.world,id) == 0 ||
                    app.doc.live.scene.world.entities[cast<USize>(id.index)-1].family.parent.index != copy.index { return 57; }
                found = found+1;
            }
        }
        if found != 2 || !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            len(&app.doc.library.ground.tiles) != 2 || len(&app.doc.library.ground.tiles[1].objects) == 0 { return 58; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.selected.index != owner.index { return 59; }
        if !forest_click(&mut app,vp,ak_forest_box(vp,0,7,8)) || !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) ||
            len(&app.doc.live.scene.world.order) != count { return 53; }
        return 0;
    }


    fn forest_shared() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s); s.page = 5;
        if !ak_forest_add(&mut s,true) || !ak_forest_tree(&mut s,6) { return 175; }
        let a: AkForestSelection = ak_forest_selection(&s);
        let b: USize = ak_recipe_node(&mut s,124,a.scale,a.mix,150.0,1.0,6,9);
        let n: USize = len(&s.nodes);
        s.forest.biome = 1; s.forest.species = 1;
        if !ak_forest_link(&mut s,utf8_bytes("builtin:cube"),false,true,false) { return 176; }
        let now: AkForestSelection = ak_forest_selection(&s);
        if now.output != b || now.entries != 2 || s.nodes[b-1].b == a.mix ||
            s.nodes[a.output-1].b != a.mix || len(&s.nodes) != n+3 ||
            s.nodes[s.nodes[now.mix-1].a-1].kind != 77 { return 177; }
        // A shared suffix and a new source require three slots. Reject the
        // operation before the first write if that budget is unavailable.
        resize(&mut s.nodes,n); s.nodes[b-1].b = a.mix;
        for i in n..190 { ak_recipe_node(&mut s,96,0,0,9.0,1.0,2,1); }
        if ak_forest_link(&mut s,utf8_bytes("builtin:cube"),false,true,false) ||
            s.nodes[b-1].b != a.mix || len(&s.nodes) != 190 { return 178; }
        // A later height graph has different absolute indices after replacing
        // a procedural tree. Its actual inputs and authored surface are intact.
        let mut graph: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut graph); graph.page = 5;
        if !ak_forest_add(&mut graph,true) || !ak_forest_tree(&mut graph,0) { return 179; }
        let noise: USize = ak_recipe_node(&mut graph,1,0,0,2.0,4.0,0,0);
        ak_recipe_node(&mut graph,12,noise,0,2.0,3.0,1,0);
        let mut before: AkTerrain = zero<AkTerrain>();
        for i in 0..len(&graph.nodes) { push(&mut before.nodes,graph.nodes[i]); }
        if !ak_forest_link(&mut graph,utf8_bytes("builtin:cube"),false,true,false) ||
            len(&graph.nodes)+20 != len(&before.nodes) || !ak_forest_same_land(&graph,&before) { return 180; }
        graph.nodes[noise-21].amount = 3.0;
        if ak_forest_same_land(&graph,&before) { return 181; }
        return 0;
    }

    fn forest_palette(path: Slice<U8>, infinite: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        let source: Slice<U8> = slice(&path,at,len(path)-at);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,32,1.0,17) { return 151; }
        let count: USize = len(&app.doc.live.scene.world.order);
        if !ak_land_palette_set(&mut app.doc,true,20,source) || !ak_land_palette_set(&mut app.doc,false,6,source) ||
            len(&app.doc.live.scene.world.order) != count+1 { return 152; }
        let id: AkEntityId = ak_land_palette_id(&app.doc,true,20);
        if id.index == 0 || id.index != ak_land_palette_id(&app.doc,false,6).index { return 153; }
        let vp: AkRect = AkRect(0,0,720,400);
        if !forest_click(&mut app,vp,ak_land_button(vp,0)) || !ak_forest_slot(&mut app,source,false,false) ||
            app.terrain.page != 5 || ak_forest_selection(&app.terrain).entries != 1 || len(&app.terrain.nodes) != 10 ||
            !ak_land_history(&mut app.terrain,false) || ak_forest_selection(&app.terrain).count != 0 { return 154; }
        if !ak_forest_slot(&mut app,source,true,false) { return 172; }
        let grass: AkForestSelection = ak_forest_selection(&app.terrain);
        if grass.covers != 1 || app.terrain.nodes[grass.mix-1].amount != 0.0 || !ak_land_history(&mut app.terrain,false) ||
            ak_forest_selection(&app.terrain).count != 0 { return 173; }
        if infinite {
            resize(&mut app.terrain.nodes,0);
            ak_recipe_node(&mut app.terrain,1,0,0,2.0,4.0,0,0);
            ak_recipe_node(&mut app.terrain,12,1,0,2.0,3.0,1,0);
            ak_recipe_node(&mut app.terrain,81,2,0,1.0,17.0,2,0);
            ak_land_preview(&mut app.terrain);
        }
        if !ak_forest_add(&mut app.terrain,!infinite) || !forest_click(&mut app,vp,ak_forest_box(vp,1,1,6)) { return 155; }
        let first: AkForestSelection = ak_forest_selection(&app.terrain);
        app.terrain.nodes[first.mix-1].amount = 0.7;
        app.terrain.nodes[first.mix-1].detail = 1.4;
        app.terrain.nodes[first.band-1].amount = -100.0;
        ak_land_preview(&mut app.terrain);
        if !forest_click(&mut app,vp,ak_forest_box(vp,8,0,3)) || !app.terrain.forest.library ||
            !ak_forest_press(&mut app,vp,31,162,1) || app.terrain.forest.library_page != 3 { return 156; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,720,400) { return 157; }
        ak_land_draw(&mut canvas,&app,vp);
        if os_arg_count() == 2 && !infinite && ak_raster_save(&canvas.frame,utf8_bytes("palette.bmp")) != 0 { return 158; }
        if !forest_click(&mut app,vp,ak_forest_library_box(vp,7,2)) || app.terrain.forest.library ||
            app.terrain.nodes[first.mix-1].amount != 0.7 || app.terrain.nodes[first.mix-1].detail != 1.4 ||
            app.terrain.nodes[app.terrain.nodes[first.mix-1].a-1].kind != 77 || ak_forest_selection(&app.terrain).entries != 1 { return 159; }
        // Replacing a generated recipe prunes only its private ancestors. Undo
        // restores the entire species, including the artist's original tree.
        let base: USize = len(&app.terrain.nodes);
        if !ak_forest_tree(&mut app.terrain,0) || !ak_forest_drop_at(&mut app,vp,115,171,source) ||
            len(&app.terrain.nodes) != base+2 || !ak_land_history(&mut app.terrain,false) ||
            len(&app.terrain.nodes) != base+22 || !ak_land_history(&mut app.terrain,true) ||
            !ak_forest_remove(&mut app.terrain,1) || len(&app.terrain.nodes) != base { return 160; }
        if !forest_click(&mut app,vp,ak_forest_box(vp,1,4,6)) || !forest_click(&mut app,vp,ak_forest_box(vp,8,1,3)) ||
            !forest_click(&mut app,vp,ak_forest_box(vp,2,6,8)) || !forest_click(&mut app,vp,ak_forest_library_box(vp,3,1)) { return 161; }
        let second: AkForestSelection = ak_forest_selection(&app.terrain);
        if second.covers != 1 || second.custom == 0 || app.terrain.nodes[second.floor_id-1].amount != 2.0 ||
            !ak_land_history(&mut app.terrain,false) || ak_forest_selection(&app.terrain).covers != 0 ||
            !ak_land_history(&mut app.terrain,true) { return 162; }
        app.terrain.nodes[second.floor_id-1].detail = 750.0;
        app.terrain.nodes[second.sizes-1].amount = 0.08; app.terrain.nodes[second.sizes-1].detail = 0.12;
        if !forest_click(&mut app,vp,ak_forest_box(vp,8,2,3)) || !ak_forest_drop_at(&mut app,vp,90,160,source) ||
            app.terrain.nodes[second.floor_id-1].detail != 750.0 || app.terrain.nodes[second.sizes-1].detail != 0.12 ||
            len(&app.terrain.nodes) != base+5 { return 163; }
        let preview: USize = len(&app.terrain.points);
        if os_arg_count() == 2 && !infinite {
            ak_land_draw(&mut canvas,&app,vp);
            if ak_raster_save(&canvas.frame,utf8_bytes("custom-cover.bmp")) != 0 { return 174; }
        }
        if !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) || len(&app.doc.live.scene.world.order) != count+1 ||
            ak_land_palette_id(&app.doc,true,20).index != id.index || ak_land_palette_id(&app.doc,false,6).index != id.index ||
            app.terrain.nodes[second.custom-1].amount != cast<F32>(id.index) { return 164; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) || len(&app.doc.library.ground.tiles) == 0 { return 165; }
        let mesh: USize = app.doc.library.bindings[cast<USize>(id.index)-1].mesh;
        if mesh == 0 || app.doc.library.meshes[mesh].canopy.key == 0 || preview == 0 ||
            len(&app.doc.library.ground.tiles[0].objects) != preview { return 166; }
        let mut cover: USize = 0;
        for i in 0..preview {
            let item: AkGroundItem = app.doc.library.ground.tiles[0].objects[i];
            if item.binding.mesh != mesh { return 167; }
            if item.scale.y <= 0.13 { cover = cover+1; }
        }
        if cover == 0 || cover == preview { return 168; }
        let mut system: AkCharacterSystem = zero<AkCharacterSystem>();
        resize(&mut system.controllers,1);
        ak_ground_support(&app.doc.library,&app.doc.live.scene.world,&mut system);
        let mut trees: USize = 0;
        for i in 0..len(&app.doc.library.ground.tiles) {
            let tile: &AkGroundTile = &app.doc.library.ground.tiles[i];
            if tile.cover_end != len(&tile.objects) || (i == 0 && tile.cover_begin != preview-cover) { return 170; }
            trees = trees+tile.cover_begin;
        }
        if len(&system.field.plants) != trees { return 171; }
        // A palette still owns the hidden source after deleting the last biome.
        if !forest_click(&mut app,vp,ak_forest_box(vp,0,7,8)) || !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) ||
            ak_ecs_row(&app.doc.live.scene.world,id) == 0 || !ak_land_palette_set(&mut app.doc,true,20,utf8_bytes("")) ||
            !ak_land_palette_set(&mut app.doc,false,6,utf8_bytes("")) || len(&app.doc.live.scene.world.order) != count { return 169; }
        return 0;
    }

    fn main() -> I32 {
        let result: I32 = forest_spacing();
        if result != 0 { return result; }
        let ecology: I32 = cover_ecology();
        if ecology != 0 { return ecology; }
        if os_arg_count() < 1 || os_arg_count() > 2 { return 20; }
        if os_arg_count() == 2 {
            let flag: Buffer<U8> = os_arg(1);
            if !ak_edit_equal(&flag,utf8_bytes("--capture")) { return 20; }
        }
        let path: Buffer<U8> = os_arg(0);
        let shared: I32 = forest_shared();
        if shared != 0 { return shared; }
        let ui: I32 = forest_editor(slice(&path,0,len(&path)));
        if ui != 0 { return ui; }
        for i in 0..2 {
            let palette: I32 = forest_palette(slice(&path,0,len(&path)),i == 1);
            if palette != 0 { return palette; }
        }
        for i in 0..6 {
            let check: I32 = forest_world(slice(&path,0,len(&path)),i%2 == 1,i >= 2,i >= 4);
            if check != 0 { return check; }
        }
        return 0;
    }
}
