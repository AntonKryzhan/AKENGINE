module ak.groundprobe
import ak.editor.interaction
native {
    fn seam(lib: &AkMeshLibrary) -> Bool {
        if !lib.ground.active || len(&lib.ground.tiles) != 9 { return false; }
        for i in 0..9 {
            let tile: &AkGroundTile = &lib.ground.tiles[i];
            if !tile.valid || len(&tile.objects) == 0 { return false; }
            let m: &AkMesh = &lib.meshes[tile.shape.binding.mesh];
            let pixels: &AkTexture = &lib.textures[tile.texture];
            let src: &AkTerrain = &lib.ground.seeds[ak_ground_index(tile.x,tile.z,4)].data;
            if len(&src.heights) != len(&m.vertices) { return false; }
            for k in 0..len(&src.heights) {
                if bits(src.heights[k]) != bits(m.vertices[k].position.y) { return false; }
            }
            for axis in 0..2 {
                let mut x: I32 = tile.x; let mut z: I32 = tile.z;
                if axis == 0 { x = x+1; } else { z = z+1; }
                if x > lib.ground.x+1 || z > lib.ground.z+1 { continue; }
                let neighbor: &AkGroundTile = &lib.ground.tiles[ak_ground_index(x,z,3)];
                if neighbor.x != x || neighbor.z != z { return false; }
                let n: &AkMesh = &lib.meshes[neighbor.shape.binding.mesh];
                for j in 0..33 {
                    let mut a: USize = j*33+32; let mut b: USize = j*33;
                    if axis == 1 { a = j+32*33; b = j; }
                    if bits(m.vertices[a].position.y) != bits(n.vertices[b].position.y) { return false; }
                    if ak_geo_length(ak_geo_subtract(m.vertices[a].normal,n.vertices[b].normal)) != 0.0 { return false; }
                    if pixels.pixels[a] != lib.textures[neighbor.texture].pixels[b] { return false; }
                }
            }
        }
        return true;
    }

    fn test_prefetch(lib: &mut AkMeshLibrary, world: &AkWorld) -> Bool {
        let home: AkWorldPosition = zero<AkWorldPosition>();
        let near: AkWorldPosition = ak_world_make(12.0,0.0,0.0,1024.0);
        let next: AkWorldPosition = ak_world_make(32.0,0.0,0.0,1024.0);
        let jump: AkWorldPosition = ak_world_make(-4096.0,0.0,1024.0,1024.0);
        if ak_ground_tick(lib,world,near,true) || len(&lib.ground.window.flight) != 1 { return false; }
        if task_wait(&lib.ground.window.flight[0].task,30000) != 2 || ak_ground_tick(lib,world,near,true) { return false; }
        if len(&lib.ground.window.strip) != 3 || lib.ground.window.baked != 3 { return false; }
        if !ak_ground_tick(lib,world,next,true) || lib.ground.window.adopted != 3 || !seam(&*lib) { return false; }
        if !ak_ground_tick(lib,world,home,true) || !seam(&*lib) { return false; }
        if ak_ground_tick(lib,world,near,true) || len(&lib.ground.window.flight) != 1 { return false; }
        if !ak_ground_tick(lib,world,jump,true) || lib.ground.window.adopted != 3 || !seam(&*lib) { return false; }
        if len(&lib.ground.window.flight) != 0 && task_wait(&lib.ground.window.flight[0].task,30000) != 2 { return false; }
        if ak_ground_tick(lib,world,jump,true) || len(&lib.ground.window.strip) != 0 { return false; }
        return ak_ground_tick(lib,world,home,true) && seam(&*lib);
    }

    fn same_mips(a: &AkTexture, b: &AkTexture) -> Bool {
        if a.raw != b.raw || len(&a.levels) != len(&b.levels) || len(&a.pixels) != len(&b.pixels) { return false; }
        for i in 0..len(&a.pixels) { if a.pixels[i] != b.pixels[i] { return false; } }
        return true;
    }

    fn test_channels(lib: &AkMeshLibrary, entity: &AkEntity, slot: USize) -> Bool {
        let t: &AkTerrain = &entity.terrain;
        let mut tile: AkTerrain = zero<AkTerrain>();
        ak_ground_channels(&mut tile,t,len(&t.layers));
        tile.seed = t.seed;
        if len(&tile.layers[5].pixels) != 0 || len(&tile.layers[5].pbr) != 0 { return false; }
        let maps: AkGroundImages = ak_mesh_land_channels(&tile,t,entity.surface.color,&lib.linear);
        let index: USize = lib.materials[lib.bindings[slot].material].texture.index;
        return maps.pbr && index > 0 && index+3 < len(&lib.textures) &&
            same_mips(&maps.tex,&lib.textures[index]) && same_mips(&maps.n,&lib.textures[index+1]) &&
            same_mips(&maps.mr,&lib.textures[index+2]) && same_mips(&maps.em,&lib.textures[index+3]);
    }

    fn test_map() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut mat: AkMeshMaterial = lib.materials[0];
        mat.texture.index = len(&lib.textures);
        let mut raw: Buffer<U32> = buffer<U32>(4);
        for i in 0..4 { raw[i] = 0x00443322; }
        let tex: AkTexture = ak_texture_build(AkImage(2,2,move raw,true),&lib.linear);
        push(&mut lib.textures,move tex);
        let key: USize = len(&lib.materials); push(&mut lib.materials,mat);
        resize(&mut lib.bindings,2);
        lib.bindings[0] = AkMeshBinding(3,key); lib.bindings[1] = AkMeshBinding(1,key);
        ak_mesh_land_opaque(&mut lib,0);
        let next: USize = lib.materials[lib.bindings[0].material].texture.index;
        if lib.textures[next].pixels[0] != 0xff443322 || lib.textures[mat.texture.index].pixels[0] != 0x00443322 { return false; }
        lib.textures[mat.texture.index].pixels[3] = 0xffffffff;
        ak_mesh_land_opaque(&mut lib,1);
        return lib.bindings[1].material == key;
    }

    fn test_views(vulkan: Bool) -> Bool {
        let mut a: AkEditor = zero<AkEditor>();
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true;
        if !ak_edit_new(&mut a.doc,false) || !ak_land_create(&mut a.doc,zero<AkWorldPosition>(),32.0,32,0.0,17) { return false; }
        let owner: AkEntityId = a.doc.live.selected;
        let root: USize = cast<USize>(owner.index)-1;
        ak_edit_position(&mut a.doc.live.scene.world.entities[0],ak_world_make(-64.0,16.0,28.0,1024.0));
        a.doc.live.scene.world.entities[0].transform.value.rotation = AkVec3(38.0,17.0,2.0);
        a.land.open = true;
        ak_land_preset(&a.doc,&mut a.terrain);
        a.terrain.page = 3; a.terrain.values[13] = 1.0;
        ak_land_default_graph(&mut a.terrain); ak_land_preview(&mut a.terrain);
        let mut r: AkWorkspace = ak_workspace(1400,800);
        let vp: AkRect = AkRect(285,112,640,400);
        r.viewport = vp;
        if !ak_land_click(&mut a,vp,vp.x+270,vp.y+82,1) || !a.doc.live.scene.world.entities[root].terrain.streaming { return false; }
        let revision: U64 = a.doc.live.revision;
        if !ak_land_click(&mut a,vp,vp.x+270,vp.y+222,1) || !ak_view_matched(a.view) { return false; }
        a.land.open = false; a.desk.no_grid = true; a.desk.no_gizmos = true;
        a.doc.live.selected = zero<AkEntityId>();
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1400,800) { return false; }
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 3;
        if vulkan { target.mode = 2; }
        let mut image: Buffer<U32> = buffer<U32>(0);
        let mut stamp: U64 = 0;
        for i in 0..3 {
            a.desk.game = i == 1;
            if !ak_workspace_draw(&mut canvas,&mut target,&mut a,r) || !a.doc.library.ground.active { return false; }
            while target.gpu.refine && target.passes < 4 {
                if !ak_workspace_draw(&mut canvas,&mut target,&mut a,r) { return false; }
            }
            if vulkan && !target.active { return false; }
            if a.doc.library.ground.x != -2 || a.doc.library.ground.z != 1 || a.doc.live.revision != revision { return false; }
            if i == 0 {
                if ak_view_index(&target,320,200) != owner.index { return false; }
                stamp = a.doc.library.generation;
                resize(&mut image,len(&target.frame.pixels));
                for j in 0..len(&image) { image[j] = target.frame.pixels[j]; }
            } else {
                if stamp != a.doc.library.generation || len(&image) != len(&target.frame.pixels) { return false; }
                for j in 0..len(&image) { if image[j] != target.frame.pixels[j] { return false; } }
            }
        }
        a.doc.live.selected = owner; a.land.brush = 9;
        a.view.ortho = true; a.view.focus = ak_world_make(-65.0,0.0,34.0,1024.0);
        ak_workspace_ground(&mut a,vp);
        let hit: AkTerrainPoint = ak_land_hit(&a,vp,vp.x+320,vp.y+200);
        if !hit.hit || abs(hit.p.x+65.0) > 0.001 || abs(hit.p.z-34.0) > 0.001 { return false; }
        let id: USize = a.doc.library.ground.tiles[ak_ground_index(-2,1,3)].shape.binding.mesh;
        if abs(hit.p.y-a.doc.library.meshes[id].vertices[18*33+15].position.y) > 0.001 { return false; }
        a.view.ortho = false; a.view.distance = 180.0;
        if ak_workspace_ground(&mut a,vp) || ak_view_matched(a.view) { return false; }
        a.view.focus = ak_world_make(128.0,0.0,-64.0,1024.0);
        if !ak_workspace_ground(&mut a,vp) || a.doc.library.ground.x != 4 || a.doc.library.ground.z != -2 { return false; }
        a.play.active = true;
        if !ak_workspace_ground(&mut a,vp) || a.doc.library.ground.x != -2 || a.doc.library.ground.z != 1 { return false; }
        a.play.active = false;
        if !ak_land_player(&mut a.doc,hit.p.x,hit.p.z) { return false; }
        let body: USize = ak_character_controlled(&a.doc.live.scene.characters,&a.doc.live.scene.physics);
        if body >= len(&a.doc.live.scene.physics.bodies) { return false; }
        let player: AkEntityId = a.doc.live.scene.physics.bodies[body].entity;
        let pos: AkWorldPosition = ak_ecs_position(&a.doc.live.scene.world.entities[cast<USize>(player.index)-1]);
        return abs(pos.x+65.0) < 0.001 && abs(pos.z-34.0) < 0.001 &&
            abs(cast<F32>(pos.y)-hit.p.y-(0.452+0.47/hit.n.y)) < 0.001;
    }

    fn test_height_fog() -> Bool {
        let mut frame: AkSkyFrame = zero<AkSkyFrame>();
        frame.settings = ak_weather_default();
        // Nearly horizontal, nonzero displacement. Subtracting primitives
        // in single precision used to return zero for this interval.
        frame.settings.falloff = 0.00001;
        let shallow: AkVec3 = AkVec3(0.0,0.00000055,1.0);
        if abs(ak_fog_integral(frame,shallow,2000.0)-2000.0) > 0.001 { return false; }
        frame.settings.floor_ = 350.0;
        frame.settings.falloff = 0.01;
        frame.eye.y = 450.0;
        let up: AkVec3 = AkVec3(0.0,1.0,0.0);
        let down: AkVec3 = AkVec3(0.0,-1.0,0.0);
        if abs(ak_fog_integral(frame,AkVec3(0.0,0.0,1.0),100.0)-36.787944) > 0.001 ||
            abs(ak_fog_integral(frame,down,200.0)-163.212056) > 0.001 { return false; }
        frame.eye.y = 250.0;
        if abs(ak_fog_integral(frame,up,200.0)-163.212056) > 0.001 ||
            ak_fog_integral(frame,down,120.0) != 120.0 || ak_fog_integral(frame,up,0.0) != 0.0 { return false; }
        frame.settings.falloff = 0.0;
        if ak_fog_integral(frame,up,2000.0) != 2000.0 { return false; }

        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) { return false; }
        a.doc.live.scene.world.weather = ak_weather_default();
        a.sky_panel = true;
        let vp: AkRect = AkRect(281,114,395,418);
        let rate: AkRect = ak_sky_control(vp,6);
        if !ak_sky_click(&mut a,vp,rate.x+6,rate.y+8,1) || a.field_ != 163 { return false; }
        a.text = ak_text_copy(utf8_bytes("0.004"));
        if !ak_editor_commit_text(&mut a) || a.doc.live.scene.world.weather.falloff != 0.004 { return false; }
        a.sky_volume = 2;
        let adjust: AkRect = ak_volume_control(vp,1);
        if !ak_sky_click(&mut a,vp,adjust.x+131,adjust.y+7,1) ||
            abs(a.doc.live.scene.world.weather.falloff-0.005) > 0.000001 { return false; }
        let base: AkRect = ak_volume_control(vp,2);
        if !ak_sky_click(&mut a,vp,base.x+7,base.y+7,1) || a.field_ != 164 { return false; }
        a.text = ak_text_copy(utf8_bytes("350"));
        if !ak_editor_commit_text(&mut a) || a.doc.live.scene.world.weather.floor_ != 350.0 ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.weather.floor_ != 0.0 ||
            !ak_edit_history(&mut a.doc,true) || a.doc.live.scene.world.weather.floor_ != 350.0 { return false; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut bytes) != 0 { return false; }
        let scene: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        return scene.status == 0 && scene.scene.world.weather.floor_ == 350.0 &&
            abs(scene.scene.world.weather.falloff-0.005) < 0.000001;
    }

    fn test_volume() -> Bool {
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) { return false; }
        let vp: AkRect = AkRect(281,114,395,418);
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1024,720) { return false; }
        a.doc.live.scene.world.weather = ak_weather_default();
        let mut legacy: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut legacy) != 0 || ak_scene_read_header(slice(&legacy,0,len(&legacy))).version >= 38 { return false; }
        let old: AkSceneLoad = ak_scene_parse_mode(slice(&legacy,0,len(&legacy)),true);
        if old.status != 0 || ak_volume_custom(old.scene.world.weather) { return false; }
        if !ak_sky_click(&mut a,vp,vp.x+141,vp.y+20,1) || !ak_sky_click(&mut a,vp,vp.x+293,vp.y+54,1) ||
            a.sky_volume != 1 { return false; }
        let god: AkRect = ak_volume_action(vp,3);
        if !ak_sky_click(&mut a,vp,god.x+7,god.y+7,1) || !ak_volume_custom(a.doc.live.scene.world.weather) { return false; }
        ak_sky_draw(&mut canvas,&a,vp,0.0);
        let r: AkRect = ak_volume_control(vp,0);
        let start: F32 = a.doc.live.scene.world.weather.volume.values[0];
        let rev: U64 = a.doc.live.revision;
        if !ak_sky_click(&mut a,vp,r.x+8,r.y+8,1) || a.field_ != 940 { return false; }
        ak_number_begin(&mut a,r.x+8);
        ak_number_slide(&mut a,r.x+24,false);
        if !a.number.moved || a.doc.live.revision != rev { return false; }
        ak_number_slide(&mut a,r.x+24,true);
        if a.doc.live.scene.world.weather.volume.values[0] <= start || a.doc.live.revision != rev+1 ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.weather.volume.values[0] != start ||
            !ak_edit_history(&mut a.doc,true) || a.doc.live.scene.world.weather.volume.values[0] <= start { return false; }
        let medium: AkRect = ak_volume_action(vp,2);
        if !ak_sky_click(&mut a,vp,medium.x+8,medium.y+8,1) || a.sky_volume != 2 { return false; }
        ak_sky_draw(&mut canvas,&a,vp,0.0);
        let layers: AkRect = ak_volume_control(vp,8);
        if !ak_sky_click(&mut a,vp,layers.x+131,layers.y+7,1) || a.doc.live.scene.world.weather.volume.values[13] != 16.0 ||
            !ak_sky_click(&mut a,vp,layers.x+7,layers.y+7,1) || a.field_ != 953 { return false; }
        a.text = ak_text_copy(utf8_bytes("32"));
        if !ak_editor_commit_text(&mut a) || a.doc.live.scene.world.weather.volume.values[13] != 32.0 { return false; }
        if !ak_weather_line(&mut a.doc,utf8_bytes("sun_g -0.15")) || !ak_weather_line(&mut a.doc,utf8_bytes("ray_start 1")) ||
            ak_weather_line(&mut a.doc,utf8_bytes("volume_slices 12")) || ak_weather_line(&mut a.doc,utf8_bytes("ray_end 0.1")) ||
            ak_weather_line(&mut a.doc,utf8_bytes("local_g 1")) { return false; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut encoded) != 0 || ak_scene_read_header(slice(&encoded,0,len(&encoded))).version != 38 { return false; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&encoded,0,len(&encoded)),true);
        if loaded.status != 0 || !loaded.scene.world.weather.volume.enabled { return false; }
        for k in 0..14 {
            if loaded.scene.world.weather.volume.values[k] != a.doc.live.scene.world.weather.volume.values[k] { return false; }
        }
        ak_text_append(&mut encoded,utf8_bytes("volumetric 1 1 1 1 0 0 1 1 1 1 0 600 0 0 32\n"));
        let duplicate: AkSceneLoad = ak_scene_parse_mode(slice(&encoded,0,len(&encoded)),true);
        if duplicate.status == 0 { return false; }
        let reset: AkRect = ak_volume_action(vp,4);
        if !ak_sky_click(&mut a,vp,reset.x+7,reset.y+7,1) || ak_volume_custom(a.doc.live.scene.world.weather) ||
            ak_scene_encode(&a.doc.live.scene,&mut encoded) != 0 || !ak_text_equal(slice(&legacy,0,len(&legacy)),slice(&encoded,0,len(&encoded))) { return false; }
        let power: AkRect = ak_volume_action(vp,0);
        if !ak_sky_click(&mut a,vp,power.x+5,power.y+5,1) || a.doc.live.scene.world.weather.volume.enabled ||
            !ak_weather_line(&mut a.doc,utf8_bytes("fog 0")) || !ak_sky_click(&mut a,vp,power.x+5,power.y+5,1) ||
            !a.doc.live.scene.world.weather.volume.enabled || a.doc.live.scene.world.weather.fog <= 0.0 { return false; }
        return true;
    }

    // No further camera input after retreat. A ready cut must request a
    // redraw exactly once, and a covered orbit must not launch another job.
    fn test_idle_tiles() -> Bool {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        if id.index != 1 { return false; }
        let mut tx: AkEulerTransform = zero<AkEulerTransform>();
        tx.scale = AkVec3(1.0,1.0,1.0);
        ak_ecs_set_transform(&mut world.entities[0],tx);
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = 1024; t.span = 1024.0;
        resize(&mut t.heights,1025*1025);
        for z in 460..520 { t.heights[z*1025+492] = 36.0; }
        let mesh: USize = len(&lib.meshes);
        push(&mut lib.bindings,AkMeshBinding(mesh,0));
        push(&mut lib.meshes,ak_mesh_terrain(&t));
        world.entities[0].terrain = move t;
        let eye: AkWorldPosition = ak_world_make(0.0,1200.0,7000.0,1024.0);
        lib.policy.terrain_override = true; lib.policy.terrain_error_px = 7.75;
        for i in 0..2 {
            if i == 1 { lib.policy.terrain_range = 64000.0; }
            let before: U64 = lib.geometry_epoch;
            let materials: U64 = lib.generation;
            let fixed: U64 = ak_vk_static_epoch(&lib);
            let terrain: U64 = lib.terrain_epoch;
            if ak_ground_tick(&mut lib,&world,eye,true) || !lib.terrain_waiting { return false; }
            if task_wait(&lib.terrain_jobs[mesh].flight[0].task,30000) != 2 || !ak_ground_tiles_ready(&lib) { return false; }
            if !ak_ground_tick(&mut lib,&world,eye,true) || lib.geometry_epoch == before ||
                lib.generation != materials || ak_vk_static_epoch(&lib) != fixed || lib.terrain_epoch == terrain ||
                lib.terrain_waiting || ak_ground_tiles_ready(&lib) { return false; }
        }
        let orbit: AkWorldPosition = ak_world_make(120.0,1200.0,7000.0,1024.0);
        return !ak_ground_tick(&mut lib,&world,orbit,true) && !lib.terrain_waiting && !ak_ground_tiles_ready(&lib);
    }

    fn main() -> I32 {
        if !test_idle_tiles() { return 102; }
        os_console(utf8_bytes("Idle terrain publication, detail change and covered orbit passed\n"),false);
        if !test_height_fog() { return 101; }
        os_console(utf8_bytes("Height fog integration, Sky and Medium controls, history and reload passed\n"),false);
        if !test_volume() { return 100; }
        os_console(utf8_bytes("Volumetric Lighting controls, undo, validation, version 38 roundtrip and legacy bytes passed\n"),false);
        if !test_views(false) { return 93; }
        if os_arg_count() > 0 && !test_views(true) { return 94; }
        os_console(utf8_bytes("Infinite Scene/Game parity, camera match, pick, orbit and player placement passed\n"),false);
        if !test_map() { return 90; }
        os_console(utf8_bytes("Opaque ground copy, shared alpha and partial cutouts passed\n"),false);
        let mut app: AkEditor = zero<AkEditor>();
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 1; }
        let house: U32 = app.doc.live.selected.index;
        if !ak_land_create(&mut app.doc,origin,32.0,32,5.0,17) { return 2; }
        let root: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_land_init(&mut app.terrain); ak_land_default_graph(&mut app.terrain);
        let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[root].terrain);
        t.streaming = true; t.scatter = house; t.scatter_generation = app.doc.live.scene.world.slots[cast<USize>(house)-1].generation;
        for i in 0..len(&app.terrain.nodes) { push(&mut t.nodes,app.terrain.nodes[i]); }
        if !ak_land_publish(&mut app.doc,move t) { return 3; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) || !seam(&app.doc.library) { return 4; }
        if ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) { return 5; }
        if os_arg_count() > 0 {
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            if !ak_frame_resize(&mut frame,400,240) { return 91; }
            let mut view: AkView = ak_view_default();
            view.distance = 18.0; view.pitch = 27.0; view.aspect = 400.0/240.0;
            let status: AkVkStatus = ak_vk_render_deferred(&mut frame,&app.doc.live.scene.world,ak_view_camera(view),&app.doc.library,false);
            if status.result != 0 { os_console(utf8_bytes(status.operation),true); return 92; }
            os_console(utf8_bytes("Deferred terrain stream frame passed\n"),false);
        }
        let count: USize = len(&app.doc.library.meshes);
        let textures: USize = len(&app.doc.library.textures);
        let index: USize = app.doc.library.ground.tiles[0].shape.binding.mesh;
        let initial: F32 = app.doc.library.meshes[index].vertices[95].position.y;
        let home: AkWorldPosition = app.doc.library.ground.tiles[0].objects[0].position;
        if !test_prefetch(&mut app.doc.library,&app.doc.live.scene.world) { return 98; }
        os_console(utf8_bytes("Four-wide ring, mesh handoff, normals and stale strip after teleport passed\n"),false);
        let path: Array<I32,8> = array<Array<I32,8>>(1,2,3,-3,-31,-1,1,0);
        for i in 0..8 {
            let eye: AkWorldPosition = ak_world_make(cast<F64>(path[i])*32.0,3.0,cast<F64>(path[i])*64.0,1024.0);
            if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,eye,true) || !seam(&app.doc.library) { return 6; }
            if len(&app.doc.library.meshes) != count || len(&app.doc.library.textures) != textures { return 7; }
        }
        if bits(initial) != bits(app.doc.library.meshes[index].vertices[95].position.y) ||
            ak_geo_length(ak_world_relative(home,app.doc.library.ground.tiles[0].objects[0].position,1024.0)) != 0.0 { return 8; }
        // Changing a transform or water level within the same cell must
        // invalidate placement without allocating a second set of tiles.
        let offset: AkWorldPosition = ak_world_make(2.0,0.0,0.0,1024.0);
        ak_edit_position(&mut app.doc.live.scene.world.entities[root],offset);
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            app.doc.library.ground.tiles[0].shape.position.x != 2.0 { return 95; }
        let level: F32 = app.doc.live.scene.world.weather.level;
        app.doc.live.scene.world.weather.level = level+1.0;
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            app.doc.library.ground.level != level+1.0 || !seam(&app.doc.library) { return 96; }
        app.doc.live.scene.world.weather.level = level;
        ak_edit_position(&mut app.doc.live.scene.world.entities[root],origin);
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            len(&app.doc.library.meshes) != count || len(&app.doc.library.textures) != textures { return 97; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,false) || app.doc.library.ground.active { return 9; }
        os_console(utf8_bytes("Stream: 9 positions, 108 shared edges, object return, storage reuse, placement, sea level and streaming off passed\n"),false);
        let mut soil: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[root].terrain);
        for j in 0..6 {
            let mut part: AkLandLayer = zero<AkLandLayer>();
            part.channel = j; part.repeats = j+1;
            resize(&mut part.pixels,16384);
            for k in 0..16384 { part.pixels[k] = cast<U32>(j+1)*41; }
            if j >= 4 { resize(&mut part.mask,1089); }
            if j == 5 { resize(&mut part.pbr,49152); part.pbr[0] = 12345; }
            push(&mut soil.layers,move part);
        }
        if !ak_terrain_stamp(&mut soil,4,0.0,0.0,4.0,1.0,0.5,0.8,5,false) || soil.layers[5].mask[544] == 0 { return 10; }
        if !ak_land_publish(&mut app.doc,move soil) { return 11; }
        let b: AkMeshBinding = app.doc.library.bindings[root];
        if app.doc.library.materials[b.material].maps.images[0] == 0 { return 12; }
        if !test_channels(&app.doc.library,&app.doc.live.scene.world.entities[root],root) { return 99; }
        if ak_scene_save(&app.doc.live.scene,utf8_bytes("ground-roundtrip.akscene")) != 0 { return 13; }
        let r: AkSceneLoad = ak_scene_load(utf8_bytes("ground-roundtrip.akscene"));
        if r.status != 0 { return 14; }
        let tile: &AkTerrain = &r.scene.world.entities[root].terrain;
        if !tile.streaming || tile.scatter != house || len(&tile.layers) != 6 || tile.layers[5].mask[544] == 0 ||
            tile.layers[5].repeats != 6 || tile.layers[5].pbr[0] != 12345 { return 15; }
        os_console(utf8_bytes("Six terrain layers, mask, matching streamed PBR mips, repeat and scene roundtrip passed\n"),false);
        let mut g: AkGraphics = ak_graphics_defaults();
        if !ak_graphics_assign(&mut g,24,1) || g.values[12] != 0 || !ak_graphics_assign(&mut g,12,1) || g.values[24] != 0 { return 16; }
        if !ak_edit_new(&mut app.doc,false) { return 17; }
        app.doc.live.selected = AkEntityId(1,1);
        app.doc.live.scene.world.post = ak_post_defaults();
        let vp: AkRect = AkRect(0,0,900,480);
        for j in 0..18 {
            if j == 10 {
                app.doc.live.scene.world.lut.edge = 2;
                app.doc.live.scene.world.lut.high = AkVec3(1.0,1.0,1.0);
                for i in 0..8 { push(&mut app.doc.live.scene.world.lut.colors,AkVec3(cast<F32>(i/4),cast<F32>((i/2)%2),cast<F32>(i%2))); }
            }
            // Adaptive resolution routes to the FSR page while the previous
            // switch has FSR enabled. Check that route before toggling it off.
            if j == 16 && ak_fsr_mode(app.doc.live.scene.world.post) != 0 {
                let gate: AkRect = ak_fx_cell(vp,j);
                let fsr: AkRect = ak_fx_cell(vp,6);
                let p: AkPost = app.doc.live.scene.world.post;
                app.sky_page = 0;
                if !ak_fx_switch_click(&mut app,p,vp,gate.x+90,gate.y+8) || app.sky_page != 12 ||
                    app.doc.live.scene.world.post.film[8] != p.film[8] { return 103; }
                if !ak_fx_switch_click(&mut app,p,vp,fsr.x+90,fsr.y+8) || ak_fsr_mode(app.doc.live.scene.world.post) != 0 { return 104; }
            }
            let cell: AkRect = ak_fx_cell(vp,j);
            for k in 0..3 {
                let p: AkPost = app.doc.live.scene.world.post;
                let old: F32 = ak_post_control_value(&app.doc,p,ak_fx_key(j));
                if !ak_fx_switch_click(&mut app,p,vp,cell.x+90,cell.y+8) { return 18; }
                if j == 10 {
                    if !app.grade.open || app.grade.values[10] != old || app.doc.live.scene.world.post.film[5] != old { return 81; }
                    let mut mix: F32 = 0.375;
                    if old > 0.0 { mix = 0.0; }
                    app.grade.values[10] = mix;
                    if !ak_cc_apply(&mut app) || app.grade.open || app.doc.live.scene.world.post.film[5] != mix ||
                        app.doc.live.scene.world.lut.edge != 2 || !ak_lut_valid(&app.doc.live.scene.world.lut) { return 82; }
                }
                let q: AkPost = app.doc.live.scene.world.post;
                if !ak_post_valid(q) || (p.enabled && ((ak_post_control_value(&app.doc,q,ak_fx_key(j))>0.0) == (old>0.0))) { return cast<I32>(30+j); }
            }
        }
        for j in 0..12 { if !ak_fx_reset(&mut app,j) { return cast<I32>(60+j); } }
        os_console(utf8_bytes("Shadow exclusion, 17 switches and LUT Mix editor, 12 resets passed\n"),false);
        return 0;
    }
}
