module ak.shadowprobe
import ak.scene
import ak.profile_export
import ak.vk_window
import ak.micromap
import std.native_os

native {
    fn shadow_object(world: &mut AkWorld, library: &mut AkMeshLibrary, p: AkVec3, scale: AkVec3) -> Unit {
        let id: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        let entity: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        ak_ecs_set_transform(entity,AkEulerTransform(p,zero<AkVec3>(),scale));
        entity.components = 17;
        push(&mut library.bindings,AkMeshBinding(3,0));
    }

    fn shadow_scene(lib: &mut AkMeshLibrary, size: F32) -> AkWorld {
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        shadow_object(&mut world,lib,AkVec3(0.0,-0.1,3.0),AkVec3(size,0.2,size));
        shadow_object(&mut world,lib,AkVec3(0.0,0.75,2.0),AkVec3(1.0,1.5,1.0));
        shadow_object(&mut world,lib,AkVec3(-2.0,0.4,4.0),AkVec3(0.8,0.8,0.8));
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        ak_ecs_set_transform(&mut world.entities[3],AkEulerTransform(zero<AkVec3>(),AkVec3(55.0,36.0,0.0),AkVec3(1.0,1.0,1.0)));
        ak_ecs_set_light(&mut world.entities[3],AkEntityLight(0,5.0,AkVec3(1.0,0.95,0.9),10.0,20.0,35.0));
        return move world;
    }

    fn shadow_move(world: &mut AkWorld, x: F32) -> Unit {
        let mut t: AkEulerTransform = world.entities[1].transform.value;
        t.position.x = x;
        ak_ecs_set_transform(&mut world.entities[1],t);
    }

    fn horizon_model() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = 257; t.span = 4096.0;
        resize(&mut t.heights,258*258);
        for i in 0..258 { t.heights[129*258+i] = 180.0; }
        let mut mesh: AkMesh = zero<AkMesh>();
        if !ak_tile_mesh(&mut mesh,&t,zero<AkVec3>(),AkVec3(1.0,1.0,1.0),lib.policy) { return false; }
        lib.bindings[0].mesh = len(&lib.meshes);
        push(&mut lib.meshes,move mesh);
        ak_ecs_set_transform(&mut world.entities[0],AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        let camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if scene.status.result != 0 || len(&scene.sun.ridge) != 1 { return false; }
        let mut cache: AkSunCache = zero<AkSunCache>();
        let vt: AkVkTiles = zero<AkVkTiles>();
        cache.horizon_row = 2048;
        for i in 0..10 {
            if i == 2 { scene.sun.eye_x = 48.0; }
            if i == 3 { scene.sun.eye_x = 150.0; }
            if i == 4 { scene.sun.ridge_key = scene.sun.ridge_key ^ U64(1); }
            if i == 5 { cache.horizon_row = 2304; }
            if i == 6 { lib.policy.no_shadows = true; }
            if i == 7 { scene.sun.ray = true; cache.horizon_row = 0; }
            if i == 9 { lib.policy.no_shadow_cache = true; }
            let mut plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            let before: U64 = plan.size;
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,0,&mut plan).result != 0 { return false; }
            cache.initialized = true;
            if plan.size != before+cast<U64>(len(&cache.words))*4 { return false; }
            if i == 6 {
                if len(&cache.words) != 0 || len(&cache.dirty) != 0 || cache.ridge_valid { return false; }
                continue;
            }
            if len(&cache.words) < 892 || cache.words[876] != cache.horizon_row || (cache.words[16] & U32(4)) == 0 { return false; }
            if scene.sun.ray && (cache.words[17] != 0 || cache.stats.selected != 0 || cache.trace) { return false; }
            let mut mask: U32 = 0;
            for j in 0..len(&cache.dirty) {
                let page: USize = cast<USize>(cache.dirty[j]);
                if page < 896 {
                    if cache.tiles[page].cursor-cache.tiles[page].objects < 892 { return false; }
                    continue;
                }
                if page > 898 { return false; }
                let rect: VkRect2D = ak_shadow_rect(&cache,page);
                if rect.offset.y < cast<I32>(cache.horizon_row) || cast<U32>(rect.offset.y)+rect.extent.height > cache.horizon_row+1536 ||
                    cast<U32>(rect.offset.x)+rect.extent.width > 2048 { return false; }
                let batch: AkSunBatch = cache.batches[cache.ridge[page-896].begin-1];
                let link: USize = batch.list-len(&scene.gpu.words);
                if link < 892 || link >= len(&cache.words) || cast<USize>(cache.words[link]) != scene.sun.ridge[0].object { return false; }
                mask = mask | (U32(1) << cast<U32>(page-896));
            }
            let expected: Array<U32,10> = array<Array<U32,10>>(7,0,1,3,7,7,0,7,0,7);
            if mask != expected[i] { return false; }
            if cache.words[877] != 3 || cache.words[890] != bits(F32(9216.0)) { return false; }
        }
        // Reuse this hybrid atlas while shrinking and expanding the range.
        lib.policy.no_shadow_cache = false;
        let distance: Array<F32,5> = array<Array<F32,5>>(128.0,512.0,8000.0,128.0,8000.0);
        let layers: Array<USize,5> = array<Array<USize,5>>(1,2,3,1,3);
        let dirty: Array<USize,5> = array<Array<USize,5>>(1,2,2,1,3);
        for i in 0..5 {
            lib.policy.shadow_range = distance[i];
            let mut plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,0,&mut plan).result != 0 { return false; }
            if cache.words[877] != cast<U32>(layers[i]) || len(&cache.dirty) != dirty[i] ||
                abs(from_bits<F32>(cache.words[878+layers[i]*4])*0.36-distance[i]) > 0.01 { return false; }
        }
        return true;
    }

    fn shadow_distance_model() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        // A pair of large rigid casters well beyond the original horizon.
        for i in 1..3 {
            let at: AkVec3 = AkVec3(6000.0,0.0,cast<F32>(i)*100.0);
            ak_ecs_set_transform(&mut world.entities[i],AkEulerTransform(at,zero<AkVec3>(),AkVec3(40.0,60.0,40.0)));
        }
        let camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut cache: AkSunCache = zero<AkSunCache>();
        let vt: AkVkTiles = zero<AkVkTiles>();
        let radii: Array<F32,6> = array<Array<F32,6>>(0.0,16.0,8000.0,8000.0,32768.0,512.0);
        for i in 0..6 {
            lib.policy.shadow_range = radii[i];
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 || scene.gpu.words[23] != bits(radii[i]) { return false; }
            let mut plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,0,&mut plan).result != 0 { return false; }
            cache.initialized = true;
            if i < 2 || i == 5 {
                if len(&scene.sun.ridge) != 0 || cache.ridge_valid { return false; }
                continue;
            }
            if len(&scene.sun.distant) != 2 || len(&scene.sun.ridge) != 1 || cache.words[877] != 3 ||
                abs(from_bits<F32>(cache.words[890])*0.36-radii[i]) > 0.01 { return false; }
            let mut changed: Bool = false;
            for j in 0..len(&cache.dirty) {
                if cache.dirty[j] != 898 { continue; }
                changed = true;
                let batch: AkSunBatch = cache.batches[cache.ridge[2].begin-1];
                let link: USize = batch.list-len(&scene.gpu.words);
                if batch.instances != 2 || link+2 > len(&cache.words) || cache.words[link] != scene.sun.distant[0] ||
                    cache.words[link+1] != scene.sun.distant[1] { return false; }
            }
            if changed == (i == 3) { return false; }
        }
        return true;
    }

    fn shadow_model() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut cache: AkSunCache = zero<AkSunCache>();
        let vt: AkVkTiles = zero<AkVkTiles>();
        for frame in 0..10 {
            if frame == 2 { camera.view = ak_transform_quat_from_euler(AkVec3(0.0,-8.0,0.0)); }
            if frame == 3 { shadow_move(&mut world,1.25); }
            if frame == 4 { world.entities[1].components = 1; }
            if frame == 5 { world.entities[3].transform.value.rotation.y = 25.0; }
            if frame == 6 { camera.position = ak_world_add_offset(camera.position,AkVec3(1.2,0.0,0.0),1024.0); }
            if frame == 7 { lib.policy.no_shadow_cache = true; }
            if frame == 8 { lib.policy.no_shadows = true; }
            if frame == 9 { lib.policy.no_shadow_cache = false; lib.policy.no_shadows = false; }
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return false; }
            let mut plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            let before: U64 = plan.size;
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,0,&mut plan).result != 0 { return false; }
            cache.initialized = true;
            let stats: AkPerfShadows = cache.stats;
            // Compare every dirty list with an independent walk over the
            // original unclipped caster order, including partial updates.
            for j in 0..len(&cache.dirty) {
                let page: USize = cast<USize>(cache.dirty[j]);
                let grid: AkSunGrid = cache.grid[page/256];
                let x: USize = page%grid.side;
                let y: USize = (page%256)/grid.side;
                let tile: AkSunTile = cache.tiles[page];
                let mut cursor: USize = tile.cursor-tile.objects;
                for i in 0..len(&scene.sun.casters) {
                    let item: AkSunCaster = scene.sun.casters[i];
                    let box: AkSunBox = ak_shadow_box(grid,&scene.sun,item);
                    if x < box.left || x >= box.right || y < box.top || y >= box.bottom { continue; }
                    if cursor >= tile.cursor || cache.words[cursor] != cast<U32>(item.object) { return false; }
                    cursor = cursor+1;
                }
                if cursor != tile.cursor { return false; }
            }
            if frame == 8 {
                if scene.gpu.shadow != 0 || stats.pages != 0 || plan.size != before { return false; }
                continue;
            }
            if stats.selected == 0 || stats.selected != stats.dirty+stats.hits || stats.selected > stats.capacity ||
                plan.size != before+cast<U64>(len(&cache.words))*4 { return false; }
            if (frame == 1 || frame == 2) && (stats.dirty != 0 || stats.batches != 0) { return false; }
            if (frame == 3 || frame == 4) && (stats.dirty == 0 || stats.hits == 0) { return false; }
            if (frame == 0 || frame == 5 || frame == 7 || frame == 9) && stats.hits != 0 { return false; }
            if frame == 6 && stats.hits == 0 { return false; }
            let mut used: Array<Bool,256> = zero<Array<Bool,256>>();
            for page in 0..832 {
                let entry: U32 = cache.words[20+page];
                if entry == 0 || entry == U32(0xffffffff) { continue; }
                let index: USize = cast<USize>(entry)-1;
                if index >= stats.capacity || used[index] { return false; }
                used[index] = true;
            }
        }
        let mut large: AkMeshLibrary = ak_mesh_library();
        let big: AkWorld = shadow_scene(&mut large,320.0);
        large.policy.shadow_pages = 64;
        let scene: AkVkScene = ak_vk_scene(&big,camera,&large,true);
        let mut upload: AkVkUpload = ak_vk_upload_plan(&scene,&large,true,false);
        if ak_shadow_plan(&mut cache,&scene,camera,large.policy,&vt,4,&mut upload).result != 0 { return false; }
        if !cache.trace || cache.stats.selected != 64 || cache.stats.pages != 832 { return false; }
        for i in 0..832 {
            if (cache.words[20+i] == U32(0xffffffff)) != (i < 768) { return false; }
        }
        return cache.words[18] == 8 && cache.words[19] == 6;
    }

    fn shadow_lamps(world: &mut AkWorld) -> Unit {
        let point: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        let spot: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        ak_ecs_set_transform(&mut world.entities[4],AkEulerTransform(AkVec3(2.5,3.0,1.0),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_ecs_set_light(&mut world.entities[4],AkEntityLight(1,90.0,AkVec3(1.0,0.5,0.3),12.0,20.0,35.0));
        ak_ecs_set_transform(&mut world.entities[5],AkEulerTransform(AkVec3(-3.0,3.0,0.0),AkVec3(38.0,45.0,0.0),AkVec3(1.0,1.0,1.0)));
        ak_ecs_set_light(&mut world.entities[5],AkEntityLight(2,120.0,AkVec3(0.3,0.6,1.0),14.0,20.0,40.0));
    }

    fn local_model() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        shadow_lamps(&mut world);
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut cache: AkSunCache = zero<AkSunCache>();
        let vt: AkVkTiles = zero<AkVkTiles>();
        for i in 0..11 {
            if i == 1 { camera.view = ak_transform_quat_from_euler(AkVec3(0.0,-9.0,0.0)); }
            if i == 2 { world.entities[4].light.intensity = 65.0; }
            if i == 3 { world.entities[5].transform.value.rotation.y = 25.0; }
            if i == 4 { world.entities[4].light.range = 8.0; }
            if i == 5 { world.entities[5].light.outer = 115.0; }
            if i == 6 { lib.policy.local_faces = 6; }
            if i == 7 { lib.policy.no_local = true; world.weather = ak_weather_default(); }
            if i == 8 { lib.policy.no_grid = true; lib.policy.no_volume = true; }
            if i == 9 { lib.policy.no_local = false; lib.policy.no_grid = false; lib.policy.no_volume = false; }
            if i == 10 { lib.policy.no_grid = true; lib.policy.no_volume = true; world.weather.clouds = 0.0; }
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return false; }
            let mut upload: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,4,&mut upload).result != 0 { return false; }
            let before: U64 = upload.size;
            if ak_local_plan(&mut cache,&scene,camera,lib.policy,&vt,4,&mut upload).result != 0 { return false; }
            cache.initialized = true;
            let info: AkPerfLighting = cache.stats.lighting;
            if info.visible != 2 || info.reused > info.faces || (info.grid == 0) != (i == 8 || i == 10) { return false; }
            if i < 5 && (info.faces != 7 || info.shadowed != 2) { return false; }
            if (i == 1 || i == 2) && (info.reused != 7 || upload.size != before) { return false; }
            if (i == 3 && info.reused != 6) || (i == 4 && info.reused != 1) { return false; }
            if i == 5 && info.faces != 12 { return false; }
            if i == 6 && (info.faces != 6 || info.shadowed != 1) { return false; }
            if i == 7 && (info.faces != 0 || info.slices != 24) { return false; }
            // Disabling the froxel grid leaves the independent cloud map active.
            if i == 8 && (!info.clouds || info.ocean || info.bytes != 320*320*8 || info.slices != 0) { return false; }
            if i == 10 && (info.clouds || info.bytes != 0 || info.slices != 0) { return false; }
            if i == 9 && (info.faces != 6 || info.reused != 0) { return false; }
        }
        // Every cube projection must accept its axial ray and both sides of
        // a shared edge. Its opposite ray must be behind the near plane.
        let mut cube: AkLightFrame = zero<AkLightFrame>();
        let lights: Buffer<AkRasterLight> = ak_raster_lights(&world,camera.position);
        ak_light_select(&mut cube,&lights,camera,zero<AkGpuPolicy>());
        for i in 0..6 {
            let f: AkLightFace = cube.faces[i];
            if !ak_face_contains(f,f.z,0.0) || !ak_face_contains(f,ak_geo_add(f.z,f.x),0.0) ||
                !ak_face_contains(f,ak_geo_subtract(f.z,f.x),0.0) || ak_face_contains(f,ak_geo_scale(f.z,-1.0),0.0) { return false; }
        }
        return true;
    }

    fn probe_motion() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.probes = 3;
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        world.post.values[10] = 1.0; world.post.akari[3] = 1.0;
        push(&mut lib.bindings,zero<AkMeshBinding>());
        for i in 0..384 {
            let x: F32 = cast<F32>(i%24)*0.45-5.0;
            let z: F32 = cast<F32>(i/24)*0.6-4.0;
            shadow_object(&mut world,&mut lib,AkVec3(x,0.0,z),AkVec3(0.75,1.0,0.8));
            lib.bindings[i+4].mesh = 8;
        }
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut reference: Buffer<Buffer<U32>> = buffer<Buffer<U32>>(0);
        for pass_ in 0..2 {
            if pass_ == 1 { ak_jobs_prepare(&mut lib.workers,5,len(&world.order)); }
            let mut cache: AkProbeCache = zero<AkProbeCache>();
            let mut volume: AkAkariVolume = zero<AkAkariVolume>();
            let mut history: AkAkariHistory = zero<AkAkariHistory>();
            for step in 0..4 {
                camera.position = ak_world_make(cast<F64>(step)*0.75,2.0,-2.0,1024.0);
                camera.view = ak_transform_quat_from_euler(AkVec3(10.0,cast<F32>(step)*14.5,0.0));
                lib.canvas_time = cast<F64>(step)*0.3;
                let mut words: Buffer<U32> = buffer<U32>(6352);
                ak_probe_pack(&mut words,&mut cache,&world,camera,&lib,0);
                if cache.rebuild != (step == 0 || step == 2) || cache.stats.voxels == 0 { return false; }
                ak_vk_akari_pack(&mut words,&world,camera,&lib,VkExtent2D(320,180),&mut volume,&mut history);
                if len(&volume.voxels) < 256 || len(&volume.links) == 0 { return false; }
                if pass_ == 0 { push(&mut reference,move words); }
                else {
                    if len(&reference[step]) != len(&words) { return false; }
                    for i in 0..len(&words) { if reference[step][i] != words[i] { return false; } }
                }
            }
        }
        return true;
    }

    fn probe_model() -> I32 {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.probes = 3;
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        shadow_lamps(&mut world);
        let mut camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        camera.position = ak_world_make(0.0,2.0,-2.0,1024.0);
        let mut cache: AkProbeCache = zero<AkProbeCache>();
        let mut seen: Array<Bool,256> = zero<Array<Bool,256>>();
        for i in 0..15 {
            if i == 2 { camera.view = ak_transform_quat_from_euler(AkVec3(10.0,15.0,0.0)); }
            if i == 4 { camera.position.x = 0.75; }
            if i == 5 { camera.position.x = 1.25; }
            if i == 6 { world.entities[4].light.intensity = 45.0; }
            if i == 7 { shadow_move(&mut world,0.7); }
            if i == 8 { lib.materials[0].surface.emission.x = 2.0; }
            if i == 9 { lib.policy.raw_probes = true; }
            if i == 11 { camera.position = ak_world_make(1023999999999.95,0.0,0.0,1024.0); }
            if i == 12 { camera.position = ak_world_add_offset(camera.position,AkVec3(0.1,0.0,0.0),1024.0); }
            if i == 13 { lib.policy.probes = 0; }
            if i == 14 { lib.policy.probes = 3; camera.canvas = true; }
            let mut quality: USize = 0;
            if i == 10 { quality = 4; }
            let mut words: Buffer<U32> = buffer<U32>(6352);
            ak_probe_pack(&mut words,&mut cache,&world,camera,&lib,quality);
            let info: AkPerfProbes = cache.stats;
            if i >= 13 {
                if info.count != 0 || cache.frame != 0 || len(&words) != 6352 { return 61; }
                continue;
            }
            if info.count != 256 || cast<USize>(words[6349])+info.updates != len(&words) { return 62; }
            if i == 0 && (info.voxels == 0 || info.lights != 3 || info.updates != 256 || info.history != 0) { return 63; }
            if i >= 1 && i <= 4 {
                if words[6349] != 6352+8 || info.uploaded != (64+8)*4 || cache.rebuild || info.history != 64 || info.updates != 64 { return 64; }
                for j in cast<USize>(words[6349])..len(&words) {
                    let k: USize = cast<USize>(words[j] & U32(255));
                    if seen[k] { return 65; }
                    seen[k] = true;
                }
            }
            if i == 5 && (!cache.rebuild || info.updates-info.history != 32 || info.updates > 96) { return 66; }
            if i == 6 && (cache.rebuild || !info.relight || info.updates != 256 || info.uploaded >= 2048) { return 67; }
            if (i == 7 || i == 8) && (!cache.rebuild || info.history != 0) { return 68; }
            if i == 10 && (info.updates != 16 || info.filtered || info.history != 0) { return 69; }
            if i == 11 && (info.updates != 256 || info.voxels != 0) { return 70; }
            if i == 12 && (cache.rebuild || info.updates != 64) { return 71; }
        }
        return 0;
    }

    fn shadow_checksum(output: &AkFrameBuffer) -> U64 {
        let mut hash: U64 = 1;
        for i in 0..len(&output.pixels) { hash = ak_sun_mix(hash,cast<U64>(output.pixels[i])); }
        return hash;
    }

    unsafe fn shadow_capture(reversed: Bool) -> I32 {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 11; }
        let api: &AkVkApi = &loader.api;
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        let mut output: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut output,353,217) { return 12; }
        let size: VkExtent2D = VkExtent2D(353,217);
        let camera: AkRasterCamera = ak_raster_camera(&world,353,217,reversed);
        let mut device_owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut device_owner);
        if ak_vk_device_open(api,device,size,1,1048576).result != 0 { return 13; }
        let mut frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut frame);
        state.post.settings = world.post;
        if ak_vk_deferred_setup(api,device,state,&lib).result != 0 { return 14; }
        let mut previous: U64 = 0;
        for k in 0..18 {
            if k == 2 { shadow_move(&mut world,1.4); }
            if k == 4 { world.entities[1].components = 1; }
            if k == 6 { world.entities[3].transform.value.rotation.y = -26.0; }
            if k == 8 { shadow_lamps(&mut world); }
            if k == 10 {
                let mut t: AkEulerTransform = world.entities[4].transform.value;
                t.position.x = -1.0;
                ak_ecs_set_transform(&mut world.entities[4],t);
            }
            if k == 12 { world.entities[5].transform.value.rotation.y = -10.0; }
            if k == 14 { world.entities[1].components = 17; shadow_move(&mut world,0.0); }
            if k == 16 { world.weather = ak_weather_default(); world.weather.fog = 0.18; }
            lib.policy.no_shadow_cache = k > 1 && k%2 == 1;
            lib.policy.no_grid = k >= 8 && k%2 == 1;
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return 15; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 16; }
            let stats: AkPerfShadows = state.sun.stats;
            let hash: U64 = shadow_checksum(&output);
            if k == 1 && (stats.hits == 0 || stats.dirty != 0) { return 17; }
            if (k == 2 || k == 4) && (stats.dirty == 0 || stats.hits == 0) { return 18; }
            if (k == 6 || lib.policy.no_shadow_cache) && stats.hits != 0 { return 19; }
            if k >= 8 {
                let local_: AkPerfLighting = stats.lighting;
                if local_.faces != 7 || (k%2 == 0) != local_.measured { return 41; }
                if k == 10 && local_.reused != 1 { return 42; }
                if k == 12 && local_.reused != 6 { return 43; }
                if k == 14 && (local_.reused == 0 || local_.reused == 7) { return 44; }
                if k == 16 && (local_.slices != 48 || local_.reused != 7) { return 45; }
            }
            if (k%2 == 1) != (previous == hash) { return 20+cast<I32>(k); }
            previous = hash;
        }
        lib.policy.probes = 3;
        lib.policy.forward_plus = true;
        lib.policy.probe_budget = 13;
        lib.policy.no_grid = false;
        lib.policy.no_shadow_cache = false;
        let mut view: AkRasterCamera = camera;
        let mut first: U64 = 0;
        for i in 0..8 {
            if i == 2 { world.entities[4].light.intensity = 0.0; }
            if i == 4 {
                world.entities[4].light.intensity = 90.0;
                state.probes.cache = zero<AkProbeCache>();
            }
            if i == 5 { view.position.x = 2.25; }
            if i == 6 { shadow_move(&mut world,1.3); }
            if i == 7 { lib.policy.probes = 0; }
            let mut scene: AkVkScene = ak_vk_scene(&world,view,&lib,true);
            if scene.status.result != 0 { return 72; }
            ak_probe_pack(&mut scene.gpu.words,&mut state.probes.cache,&world,view,&lib,0);
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,view,&lib).result != 0 { return 73; }
            let info: AkPerfProbes = state.sun.stats.lighting.probes;
            let hash: U64 = shadow_checksum(&output);
            if i == 0 { first = hash; }
            if (i == 1 || i == 3) && (info.history != 13 || info.relight) { return 74; }
            if i == 2 && (info.history != 0 || !info.relight || hash == first || state.probes.cache.rebuild) { return 75; }
            if i == 4 && (hash != first || info.history != 0) { return 76; }
            if i == 5 && info.updates-info.history != 32 { return 77; }
            if i == 6 && (info.updates != 256 || info.history != 0 || !state.probes.cache.rebuild) { return 78; }
            if i == 7 && (info.count != 0 || info.bytes != 0) { return 79; }
        }
        return 0;
    }

    fn ray_plants() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        lib.policy.rays = 7;
        for j in 0..3 {
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(0.2,0.5,cast<F32>(j)*0.2));
            m.effect = 1;
            let mut mesh: USize = 8;
            if j == 2 { m.effect = 2; mesh = 9; }
            push(&mut lib.materials,m);
            for i in 0..64 {
                let y: F32 = 0.8+cast<F32>(i%4)/64.0+cast<F32>(i)*0.00001;
                shadow_object(&mut world,&mut lib,AkVec3(cast<F32>(i),0.0,cast<F32>(j)),AkVec3(1.0,y,1.0));
                lib.bindings[j*64+i] = AkMeshBinding(mesh,j+1);
            }
        }
        let cam: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let scene: AkVkScene = ak_vk_scene(&world,cam,&lib,true);
        let mut p: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_pack(&mut p,&scene.ray_objects,&lib,1048576,true).result != 0 || len(&p.shapes) != 8 ||
            len(&p.objects) != 192 || p.shapes[0].primitives != 33 || p.shapes[4].primitives != 112 ||
            p.objects[0].reference != p.objects[64].reference || p.objects[0].custom == p.objects[64].custom ||
            p.objects[0].reference != p.objects[4].reference || p.objects[0].matrix[5] == p.objects[4].matrix[5] ||
            len(&p.bends) != 48 { return false; }
        let mut cpu: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_packet(&mut cpu,&scene.ray_objects,&lib,1048576).result != 0 ||
            len(&cpu.bends) != 0 || len(&cpu.shapes) != 8 || len(&cpu.objects) != 192 { return false; }
        // Material addresses differ because only the GPU stores rest vertices.
        for i in 0..192 {
            if cpu.objects[i].reference != p.objects[i].reference { return false; }
            for k in 0..12 { if cpu.objects[i].matrix[k] != p.objects[i].matrix[k] { return false; } }
        }
        lib.materials[1].shader = 1;
        let mut full: AkRayPacket = zero<AkRayPacket>();
        return ak_ray_pack(&mut full,&scene.ray_objects,&lib,1048576,true).result == 0 &&
            full.shapes[0].primitives == 55 && len(&full.shapes) == 72;
    }

    fn ray_camera() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.rays = 7;
        let mut world: AkWorld = zero<AkWorld>();
        let cell: AkWorldCell = AkWorldCell(8000000000,-7000000000,6000000000);
        shadow_object(&mut world,&mut lib,zero<AkVec3>(),AkVec3(-2.0,1.5,0.8));
        ak_ecs_set_position(&mut world.entities[0],AkWorldPosition(cell,511.875,21.0,-7.25),true);
        world.entities[0].transform.value.rotation = AkVec3(31.0,-40.0,3.0);
        let mut cam: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        let mut layout_: U64 = 0;
        let mut previous: U64 = 0;
        let mut transforms: U64 = 0;
        for i in 0..16 {
            let f: F32 = cast<F32>(i);
            cam.position = ak_world_normalize(AkWorldPosition(cell,511.0+cast<F64>(i)*0.125,20.0+cast<F64>(i)*0.03,-14.75),1024.0);
            cam.view = ak_transform_quat_from_euler(AkVec3(f,-2.0*f,0.5*f));
            if i == 13 { ak_ecs_set_position(&mut world.entities[0],AkWorldPosition(cell,511.625,21.0,-7.25),true); }
            let scene: AkVkScene = ak_vk_collect_scene(&world,cam,&lib,true,true,&mut cache);
            if scene.status.result != 0 || len(&scene.gpu.words) < 6352 { return false; }
            let mut p: AkRayPacket = zero<AkRayPacket>();
            if ak_ray_packet(&mut p,&scene.ray_objects,&lib,1048576).result != 0 || len(&p.objects) != 1 { return false; }
            let mut placement: U64 = 1;
            let key: U64 = ak_ray_keys(&scene.ray_objects,&lib,&mut placement);
            // A cell rebase and an object edit each require exactly one update.
            let changed: Bool = i == 0 || i == 8 || i == 13;
            if (i != 0 && key != layout_) || (previous != placement) != changed || (transforms != p.transforms) != changed { return false; }
            layout_ = key; previous = placement; transforms = p.transforms;
            let m: Array<F32,12> = p.objects[0].matrix;
            let eye: AkVec3 = AkVec3(from_bits<F32>(scene.gpu.words[3118]),from_bits<F32>(scene.gpu.words[3119]),from_bits<F32>(scene.gpu.words[3120]));
            let axes: AkQuat = AkQuat(from_bits<F32>(scene.gpu.words[6292]),from_bits<F32>(scene.gpu.words[6293]),
                from_bits<F32>(scene.gpu.words[6294]),from_bits<F32>(scene.gpu.words[6295]));
            let o: AkGpuObject = scene.ray_objects.buckets[0].objects[0];
            let hit: AkVec3 = ak_geo_add(eye,ak_geo_rotate(axes,o.position));
            if ak_geo_length(ak_geo_subtract(hit,AkVec3(m[3],m[7],m[11]))) > 0.0001 { return false; }
            let dir: AkVec3 = ak_geo_rotate(axes,ak_geo_rotate(o.rotation,AkVec3(o.scale.x,0.0,0.0)));
            if ak_geo_length(ak_geo_subtract(dir,AkVec3(m[0],m[4],m[8]))) > 0.00001 { return false; }
        }
        return true;
    }

    fn ray_model() -> Bool {
        if !ray_plants() || !ray_camera() { return false; }
        if size_of<AkRayInstance>() != 64 || size_of<VkRtBuildInfo>() != 80 || size_of<VkRtGeometry>() != 96 ||
            size_of<VkRtCreateInfo>() != 64 || size_of<VkRtSizes>() != 40 || size_of<VkRtWrite>() != 32 { return false; }
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.rays = 3;
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        world.entities[1].transform.value.scale.x = -1.0;
        world.entities[2].transform.value.scale.y = 0.0;
        let camera: AkRasterCamera = ak_raster_camera(&world,320,180,true);
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let mut packet: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_packet(&mut packet,&scene.ray_objects,&lib,1048576).result != 0 ||
            len(&packet.shapes) != 1 || len(&packet.objects) != 2 || packet.shapes[0].primitives != 12 { return false; }
        let m: AkRayInstance = packet.objects[1];
        let o: AkGpuObject = scene.ray_objects.buckets[0].objects[1];
        let x: AkVec3 = ak_geo_rotate(o.caster.orientation,AkVec3(-1.0,0.0,0.0));
        if abs(m.matrix[0]-x.x) > 0.00001 || m.matrix[3] != o.cell_origin.x || m.matrix[11] != o.cell_origin.z ||
            m.reference != 0 || (m.custom >> 24) != 255 || (m.flags >> 24) != 5 { return false; }
        let mut small: AkRayPacket = zero<AkRayPacket>();
        return ak_ray_packet(&mut small,&scene.ray_objects,&lib,64).result == -1003;
    }

    unsafe fn ray_capture(reversed: Bool) -> I32 {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 83; }
        let api: &AkVkApi = &loader.api;
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.rays = 3;
        lib.policy.forward_plus = !reversed;
        let cutout: USize = probe_cutout(&mut lib,0);
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        shadow_lamps(&mut world);
        let mut output: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut output,353,217) { return 84; }
        let size: VkExtent2D = VkExtent2D(353,217);
        let mut camera: AkRasterCamera = ak_raster_camera(&world,353,217,reversed);
        let mut device_owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut device_owner);
        ak_ray_request(&mut device.rt,&loader.library,lib.policy.rays);
        if ak_vk_device_open(api,device,size,1,1048576).result != 0 || !device.rt.enabled { return 85; }
        let mut frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut frame);
        state.post.settings = world.post;
        if ak_vk_deferred_setup(api,device,state,&lib).result != 0 { return 86; }
        let mut last: U64 = 0;
        let mut first: U64 = 0;
        for i in 0..15 {
            if i == 2 { shadow_move(&mut world,1.4); }
            if i == 4 { shadow_move(&mut world,0.0); }
            if i == 5 { world.entities[2].components = 1; }
            if i == 6 { lib.materials[0].diffuse.x = 0.1; }
            if i == 7 { lib.materials[0].effect = 1; }
            if i == 8 { lib.canvas_time = 0.4; }
            if i == 10 {
                camera.position.x = 0.75;
                camera.view = ak_transform_quat_from_euler(AkVec3(0.0,4.0,0.0));
            }
            if i == 11 { world.entities[0].components = 1; world.entities[1].components = 1; }
            if i == 13 { world.entities[1].components = 17; }
            if i == 14 { state.rt.valid = false; }
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return 87; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 88; }
            let r: AkPerfRays = state.sun.stats.lighting.rays;
            let hash: U64 = shadow_checksum(&output);
            if r.mode != 3 || r.bytes == 0 { return 89; }
            if i == 0 {
                first = hash;
                if r.blas != 1 || r.instances != 3 || r.triangles != 12 || r.builds != 1 || r.tlas != 1 { return 90; }
            }
            if (i == 1 || i == 3 || i == 9 || i == 12) && (last != hash || cast<USize>(r.tlas)+r.builds+r.refits != 0 || r.upload != 0) { return 91; }
            if (i == 2 || i == 4) && (r.builds+r.refits != 0 || r.tlas != 2 || r.upload != cast<U64>(r.instances)*64 || last == hash) { return 92; }
            if i == 10 && (r.builds+r.refits != 0 || r.tlas != 0 || r.upload != 0 || last == hash) { return 137; }
            if i == 4 && first != hash { return 93; }
            if i == 5 && (r.instances != 2 || r.tlas != 1 || r.builds != 0) { return 94; }
            if i == 6 && (r.tlas != 0 || r.upload == 0 || r.builds != 0) { return 95; }
            if i == 8 && (r.refits != r.blas || r.refits == 0 || r.tlas != 2) { return 96; }
            if i == 11 && (r.blas != 0 || r.instances != 0 || r.tlas != 1) { return 97; }
            if i == 14 && (r.tlas != 1 || hash != last) { return 98; }
            last = hash;
        }
        // Reuse the live device and material set. Exercise phase sharing,
        // animated bounds, stationary inputs and one changed instance.
        let mut stand: AkWorld = zero<AkWorld>();
        stand.post = world.post;
        resize(&mut lib.bindings,0);
        for i in 0..193 {
            let y: F32 = 0.75+cast<F32>(i%8)/64.0+cast<F32>(i)*0.00001;
            shadow_object(&mut stand,&mut lib,AkVec3(cast<F32>(i%16)-8.0,0.0,cast<F32>(i/16)+1.0),AkVec3(1.0,y,1.0));
            lib.bindings[i].mesh = 8;
        }
        // First verify the procedural path, then exercise the phase-shared
        // triangle fallback explicitly on the same set of 193 instances.
        {
            let scene: AkVkScene = ak_vk_scene(&stand,camera,&lib,true);
            let mut clusters: AkRayPacket = zero<AkRayPacket>();
            if ak_ray_pack(&mut clusters,&scene.ray_objects,&lib,1048576,true).result != 0 ||
                clusters.clusters != 2 || len(&clusters.objects) != 2 || len(&clusters.shapes) != 2 { return 138; }
        }
        lib.policy.no_clusters = true;
        for j in 0..4 {
            if j == 1 { lib.canvas_time = 0.7; }
            if j == 3 { shadow_move(&mut stand,0.4); }
            let scene: AkVkScene = ak_vk_scene(&stand,camera,&lib,true);
            if scene.status.result != 0 { return 130; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            output.perf = zero<AkPerfDraw>(); output.perf.serial = cast<U64>(j+1);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 131; }
            let r: AkPerfRays = state.rt.stats;
            if r.blas != 8 || r.instances != 193 || r.triangles != 264 { return 132; }
            if j == 1 && (r.refits != 8 || r.upload != 0 || r.tlas != 2) { return 133; }
            if j == 2 && (r.refits != 0 || r.upload != 0 || r.tlas != 0) { return 134; }
            if j == 3 && (r.refits != 0 || r.upload != 193*64 || r.tlas != 2) { return 135; }
            if output.perf.gpu.status == 3 {
                let mut marked: Bool = false;
                for k in 0..output.perf.gpu.count { if output.perf.gpu.ids[k] == 16 { marked = true; } }
                if marked != (j != 2) { return 136; }
            }
        }
        // Mixed static arenas, compact-size query after the slot fence,
        // address migration, steady reuse and rigid motion.
        resize(&mut lib.bindings,0);
        lib.materials[0].effect = 0;
        let mut rigid: AkWorld = shadow_scene(&mut lib,8.0);
        lib.bindings[1].mesh = 4;
        lib.bindings[2].mesh = 5;
        let mut sizes: Buffer<U64> = buffer<U64>(2);
        let mut limits: Buffer<U64> = buffer<U64>(2);
        limits[0] = 4096; limits[1] = 8192;
        sizes[0] = 257; sizes[1] = 768;
        if ak_ray_compact_bytes(&sizes,&limits) != 1280 { return 151; }
        sizes[1] = 8193;
        if ak_ray_compact_bytes(&sizes,&limits) != 0 { return 152; }
        sizes[1] = 0;
        if ak_ray_compact_bytes(&sizes,&limits) != 0 { return 153; }
        for j in 0..4 {
            if j == 3 { shadow_move(&mut rigid,0.25); }
            let scene: AkVkScene = ak_vk_scene(&rigid,camera,&lib,true);
            if scene.status.result != 0 { return 154; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            output.perf = zero<AkPerfDraw>(); output.perf.serial = cast<U64>(j+1);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 155; }
            let r: AkPerfRays = state.rt.stats;
            let hash: U64 = shadow_checksum(&output);
            if j == 1 {
                let mut line: Buffer<U8> = buffer<U8>(0);
                ak_prof_value(&mut line,"Measured BLAS=",cast<U64>(r.measured_blas));
                ak_prof_value(&mut line," compacted=",cast<U64>(r.compact_blas));
                ak_prof_value(&mut line," savedBytes=",r.saved_blas);
                ak_prof_value(&mut line," retiredBytes=",r.retiring);
                push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
            }
            if j == 0 && (r.builds != 3 || len(&state.rt.compaction.handles) != 2) { return 156; }
            if j > 0 && (r.measured_blas != 2 || r.builds != 0) { return 157; }
            if j == 1 && r.compact_blas != 0 && (r.tlas != 1 || r.retiring == 0 || r.saved_blas == 0) { return 158; }
            if j == 2 && (r.retiring != 0 || r.tlas != 0 || r.upload != 0) { return 159; }
            if j > 0 && j < 3 && hash != last { return 160; }
            if j == 3 && (hash == last || r.tlas != 2) { return 161; }
            last = hash;
        }
        // Add a ray-only caster so the raster input stays identical. Compare
        // a two-geometry BLAS against independent section BLASes and exact
        // bilinear testing, with the same UVs after a power-of-two rescale.
        lib.materials[0].effect = 0;
        for pass in 0..2 {
            lib.policy.no_clusters = false;
            let mut scene: AkVkScene = ak_vk_scene(&rigid,camera,&lib,true);
            if scene.status.result != 0 { return 170; }
            let mut caster: AkGpuObject = zero<AkGpuObject>();
            caster.rotation = ak_geo_quat_identity();
            caster.scale = AkVec3(2.5,2.0,1.0);
            caster.position = AkVec3(0.0,0.2,2.5);
            let mut bucket: AkGpuBucket = zero<AkGpuBucket>();
            bucket.binding = AkMeshBinding(cutout,0);
            push(&mut bucket.objects,caster);
            push(&mut scene.ray_objects.buckets,move bucket);
            if pass == 1 {
                lib.policy.no_clusters = true;
                lib.materials[1].texture.scale_u = 32.0;
                lib.meshes[cutout].vertices[4].u = 0.03125;
            }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 171; }
            let hash: U64 = shadow_checksum(&output);
            if state.rt.stats.blas != 4+pass || state.rt.stats.instances != 4+pass { return 172; }
            if pass == 0 && device.rt.limits.geometries >= 2 && state.rt.builds[3].shape.boundary != 1 { return 173; }
            if pass == 1 && hash != last { return 174; }
            last = hash;
        }
        return 0;
    }

    fn rtgi_model() -> Bool {
        if size_of<AkRtGiPush>() != 104 { return false; }
        let odd: AkPerfRtGi = ak_rtgi_grid(VkExtent2D(353,217),134217728);
        let uhd: AkPerfRtGi = ak_rtgi_grid(VkExtent2D(3840,2160),4294967295);
        let tiny: AkPerfRtGi = ak_rtgi_grid(VkExtent2D(1,1),224);
        return odd.width == 177 && odd.height == 109 && odd.bytes == 177*109*208+16 &&
            uhd.width == 960 && uhd.height == 540 && uhd.bytes <= 134217728 &&
            tiny.width == 1 && tiny.height == 1 && tiny.bytes == 224 &&
            ak_rtgi_grid(VkExtent2D(0,320),4096).bytes == 0 &&
            ak_rtgi_grid(VkExtent2D(1,1),223).bytes == 0 &&
            ak_rtgi_grid(VkExtent2D(4294967295,65536),224).bytes == 224;
    }

    unsafe fn rtgi_capture(reversed: Bool) -> I32 {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 83; }
        let api: &AkVkApi = &loader.api;
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.rays = 7;
        lib.policy.gi_history = 3;
        lib.policy.forward_plus = !reversed;
        let mut world: AkWorld = shadow_scene(&mut lib,8.0);
        shadow_lamps(&mut world);
        let mut output: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut output,353,217) { return 84; }
        let size: VkExtent2D = VkExtent2D(353,217);
        let mut camera: AkRasterCamera = ak_raster_camera(&world,353,217,reversed);
        let mut device_owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut device_owner);
        ak_ray_request(&mut device.rt,&loader.library,lib.policy.rays);
        if ak_vk_device_open(api,device,size,1,1048576).result != 0 || !device.rt.enabled { return 85; }
        let mut frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut frame);
        state.post.settings = world.post;
        if ak_vk_deferred_setup(api,device,state,&lib).result != 0 { return 86; }
        let mut last: U64 = 0;
        for i in 0..16 {
            if i == 2 { camera.position.x = 0.15; }
            if i == 3 { camera.tangent_y = camera.tangent_y*0.99; }
            if i == 4 { camera.cut = 1; }
            if i == 6 { world.entities[4].light.intensity = 0.0; }
            if i == 8 { shadow_move(&mut world,1.4); }
            if i == 9 { lib.materials[0].surface.emission.x = 2.0; }
            if i == 10 { lib.policy.no_restir = true; lib.policy.no_svgf = true; }
            if i == 11 { lib.policy.gi_history = 1; }
            if i == 13 { lib.policy.gi_rays = 8; }
            if i == 14 { camera.position.x = 12.0; }
            if i == 15 { camera.tangent_y = camera.tangent_y*0.8; }
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return 102; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,&lib).result != 0 { return 103; }
            let r: AkPerfRays = state.sun.stats.lighting.rays;
            if state.sun.stats.lighting.faces != 0 || len(&state.sun.dirty) != 0 || len(&state.sun.batches) != 0 { return 109; }
            let gi: AkPerfRtGi = r.gi;
            if r.mode != 7 || gi.width != 177 || gi.height != 109 || gi.bytes != 177*109*208+16 { return 104; }
            if i < 10 && (gi.restir != 1 || gi.passes != 3) { return 105; }
            if i >= 10 && (gi.restir != 0 || gi.passes != 0) { return 106; }
            if (i < 13 && gi.samples != 2) || (i >= 13 && gi.samples != 8) { return 107; }
            let resets: Array<U32,16> = array<Array<U32,16>>(1,0,0,0,2,0,3,0,3,3,4,4,0,4,2,2);
            let age: Array<U32,16> = array<Array<U32,16>>(0,1,2,2,0,1,0,1,0,0,0,0,0,0,0,0);
            if gi.reset != resets[i] || gi.history != age[i] || state.indirect.clock.age != age[i]+1 {
                return 110+cast<I32>(i);
            }
            let hash: U64 = shadow_checksum(&output);
            if (i == 2 || i == 6 || i == 8 || i == 9) && last == hash { return 108; }
            last = hash;
        }
        return 0;
    }

    unsafe fn shadow_window(rays: Bool, indirect: Bool) -> I32 {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.shadow_pages = 96;
        if rays { lib.policy.rays = 3; }
        if indirect { lib.policy.rays = 7; }
        lib.policy.forward_plus = true;
        let mut world: AkWorld = shadow_scene(&mut lib,30.0);
        let mut owner: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let native_: Array<USize,5> = array<Array<USize,5>>(3,0,0,384,256);
        if ak_vk_window_open(&mut owner,native_,&lib).result != 0 { return 31; }
        let live: &mut AkVkWindow = resource_get_mut(&mut owner[0]);
        let mut profile: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut profile,0);
        let layer: AkUiLayer = zero<AkUiLayer>();
        let mut size: VkExtent2D = VkExtent2D(384,256);
        let camera: AkRasterCamera = ak_raster_camera(&world,384,256,true);
        let mut reused: USize = 0;
        for frame in 0..44 {
            if frame == 32 { lib.policy.probes = 3; lib.policy.probe_budget = 11; }
            if frame == 35 { live.swap[0].reload_textures = true; }
            if frame == 38 { size = VkExtent2D(373,245); }
            if frame == 4 { shadow_lamps(&mut world); }
            if frame == 6 { shadow_move(&mut world,1.5); }
            if frame == 9 { world.weather = ak_weather_default(); }
            if frame == 18 { world.weather.enabled = false; }
            if frame == 11 { live.swap[0].reload_textures = true; }
            if frame == 16 { size = VkExtent2D(327,227); }
            let start: U64 = os_monotonic_ns();
            while true {
                let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,true,&layer,&mut profile);
                if status.result == 0 || status.result == 1000001003 { break; }
                if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 20000000000 { return 32; }
            }
            if !profile.rate.started { return 137; }
            let stats: AkPerfShadows = profile.current.memory.shadows;
            if rays && (stats.lighting.rays.mode != 3 || stats.lighting.rays.instances != 3) { return 99; }
            if indirect {
                let info: AkPerfRtGi = stats.lighting.rays.gi;
                if profile.current.memory.slots != 1 || stats.lighting.rays.mode != 7 ||
                    info.width != (size.width+1)/2 || info.height != (size.height+1)/2 ||
                    info.restir != 1 || info.passes != 3 { return 126; }
                if frame == 0 || frame == 11 || frame == 16 || frame == 35 || frame == 38 {
                    if info.history != 0 || info.reset != 1 { return 127; }
                }
                if (frame == 1 || frame == 12 || frame == 17 || frame == 36 || frame == 39) &&
                    (info.history != 1 || info.reset != 0) { return 128; }
                if (frame == 4 || frame == 6) && (info.reset != 3 || info.history != 0) { return 129; }
            }
            if !stats.lighting.forward_plus { return 46; }
            if rays || indirect {
                // The RT path disables raster pages and local face storage.
                // Validate the replacement work and the slot-local BLAS cache.
                let rt: AkPerfRays = stats.lighting.rays;
                if stats.capacity+stats.selected+stats.hits+stats.dirty+stats.lighting.faces+stats.lighting.reused != 0 { return 177; }
                if rt.blas != 1 || rt.instances != 3 || rt.triangles != 12 || rt.bytes == 0 { return 178; }
                if frame == 0 && (rt.builds != 1 || rt.tlas != 1) { return 179; }
                if frame >= 22 && frame < 32 && rt.builds+rt.refits == 0 && rt.tlas == 0 && rt.upload == 0 {
                    reused = reused+1;
                }
            } else {
                if stats.selected != 96 || stats.hits+stats.dirty != stats.selected { return 33; }
                if (frame == 11 || frame == 16) && stats.hits != 0 { return 34; }
                if frame >= 4 && stats.lighting.faces != 7 { return 46; }
                if (frame == 11 || frame == 16) && stats.lighting.reused != 0 { return 47; }
                if frame >= 22 && frame < 32 && stats.feedback > 0 && stats.dirty == 0 && stats.lighting.reused == 7 {
                    reused = reused+1;
                }
            }
            if (frame >= 9 && frame < 18) != (stats.lighting.slices == 48) { return 48; }
            if frame >= 32 {
                let info: AkPerfProbes = stats.lighting.probes;
                if info.count != 256 || profile.current.memory.slots != 1 { return 80; }
                if frame == 32 || frame == 35 || frame == 38 {
                    if info.history != 0 || info.updates != 256 { return 81; }
                } else if info.history != 11 { return 82; }
            }
            ak_prof_commit(&mut profile,1);
        }
        if ak_vk_window_poll(live,&mut profile,true).result != 0 { return 35; }
        if reused < 8 { return 49; }
        return 0;
    }

    fn main() -> I32 {
        let first: AkVec3 = AkVec3(12.0,28.0,12.0);
        let edit: AkAabb = AkAabb(first,first);
        if !ak_probe_near_edit(0,edit) || ak_probe_near_edit(255,edit) ||
            ak_probe_near_edit(0,ak_geo_empty_aabb()) { return 102; }
        if !rtgi_model() { return 101; }
        if !ray_model() { return 100; }
        os_console(utf8_bytes("RT cell transforms, camera motion, world rebase and object invalidation passed\n"),false);
        if !horizon_model() { return 202; }
        if !shadow_distance_model() { return 203; }
        os_console(utf8_bytes("Sun distance, instanced casters and range cache OK\n"),false);
        os_console(utf8_bytes("Terrain cascades, cache, row relocation, hybrid and raster lists OK\n"),false);
        if !shadow_model() { return 3; }
        if !local_model() { return 4; }
        let probes: I32 = probe_model();
        if probes != 0 { return probes; }
        os_console(utf8_bytes("DDGI schedule, 32 exposed probes, large world, relighting, material and quality changes OK\n"),false);
        os_console(utf8_bytes("Cube seams, spot cones, dynamic light cache, budgets and volume quality OK\n"),false);
        os_console(utf8_bytes("Shadow page remap, budgets, camera, light and caster invalidation OK\n"),false);
        if os_arg_count() == 0 { return 0; }
        if os_arg_count() != 1 { return 2; }
        let arg: Buffer<U8> = os_arg(0);
        if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--motion")) {
            if !probe_motion() { return 102; }
            os_console(utf8_bytes("Serial and parallel DDGI and AKARI packets match during camera motion\n"),false);
            return 0;
        }
        let rays: Bool = ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--rt-surface"));
        let indirect: Bool = ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--rtgi-surface"));
        if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--rtgi")) {
            unsafe {
                let reversed: I32 = rtgi_capture(true);
                if reversed != 0 { return reversed; }
                let forward: I32 = rtgi_capture(false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("RTGI history, cuts, motion, relighting, material and filter changes passed both depth conventions\n"),false);
        } else if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--rt")) {
            if !probe_micromaps() { return 169; }
            os_console(utf8_bytes("RT opacity maps, bilinear cutoff, clamp, repeat, mixed BLAS and exact fallback passed\n"),false);
            unsafe {
                let reversed: I32 = ray_capture(true);
                if reversed != 0 { return reversed; }
                let forward: I32 = ray_capture(false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("BLAS sharing, refit, TLAS motion, empty scene and resets passed both depth conventions\n"),false);
        } else if rays || indirect || ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) {
            unsafe {
                let result: I32 = shadow_window(rays,indirect);
                if result != 0 { return result; }
            }
            os_console(utf8_bytes("Sun, local shadows and DDGI, 44 WSI frames, fog toggle, hot reload and resize OK\n"),false);
        } else if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--vulkan")) {
            unsafe {
                let reversed: I32 = shadow_capture(true);
                if reversed != 0 { return reversed; }
                let forward: I32 = shadow_capture(false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("Clustered lights, DDGI history, dynamic edits and resets passed both depth conventions\n"),false);
        } else { return 2; }
        return 0;
    }
}
