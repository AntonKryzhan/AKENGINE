module ak.shadowprobe
import ak.scene
import ak.vk_window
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
        for i in 0..10 {
            if i == 1 { camera.view = ak_transform_quat_from_euler(AkVec3(0.0,-9.0,0.0)); }
            if i == 2 { world.entities[4].light.intensity = 65.0; }
            if i == 3 { world.entities[5].transform.value.rotation.y = 25.0; }
            if i == 4 { world.entities[4].light.range = 8.0; }
            if i == 5 { world.entities[5].light.outer = 115.0; }
            if i == 6 { lib.policy.local_faces = 6; }
            if i == 7 { lib.policy.no_local = true; world.weather = ak_weather_default(); }
            if i == 8 { lib.policy.no_grid = true; lib.policy.no_volume = true; }
            if i == 9 { lib.policy.no_local = false; lib.policy.no_grid = false; lib.policy.no_volume = false; }
            let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
            if scene.status.result != 0 { return false; }
            let mut upload: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
            if ak_shadow_plan(&mut cache,&scene,camera,lib.policy,&vt,4,&mut upload).result != 0 { return false; }
            let before: U64 = upload.size;
            if ak_local_plan(&mut cache,&scene,camera,lib.policy,&vt,4,&mut upload).result != 0 { return false; }
            cache.initialized = true;
            let info: AkPerfLighting = cache.stats.lighting;
            if info.visible != 2 || info.reused > info.faces || (info.grid == 0) != (i == 8) { return false; }
            if i < 5 && (info.faces != 7 || info.shadowed != 2) { return false; }
            if (i == 1 || i == 2) && (info.reused != 7 || upload.size != before) { return false; }
            if (i == 3 && info.reused != 6) || (i == 4 && info.reused != 1) { return false; }
            if i == 5 && info.faces != 12 { return false; }
            if i == 6 && (info.faces != 6 || info.shadowed != 1) { return false; }
            if i == 7 && (info.faces != 0 || info.slices != 24) { return false; }
            if i == 8 && (info.bytes != 0 || info.slices != 0) { return false; }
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
        return 0;
    }

    unsafe fn shadow_window() -> I32 {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.shadow_pages = 96;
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
        for frame in 0..32 {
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
            let stats: AkPerfShadows = profile.current.memory.shadows;
            if stats.selected != 96 || stats.hits+stats.dirty != stats.selected { return 33; }
            if (frame == 11 || frame == 16) && stats.hits != 0 { return 34; }
            if !stats.lighting.forward_plus || (frame >= 4 && stats.lighting.faces != 7) { return 46; }
            if (frame == 11 || frame == 16) && stats.lighting.reused != 0 { return 47; }
            if (frame >= 9 && frame < 18) != (stats.lighting.slices == 48) { return 48; }
            if frame >= 22 && stats.feedback > 0 && stats.dirty == 0 && stats.lighting.reused == 7 {
                reused = reused+1;
            }
            ak_prof_commit(&mut profile,1);
        }
        if ak_vk_window_poll(live,&mut profile,true).result != 0 { return 35; }
        if reused < 8 { return 49; }
        return 0;
    }

    fn main() -> I32 {
        if !shadow_model() { return 3; }
        if !local_model() { return 4; }
        os_console(utf8_bytes("Cube seams, spot cones, dynamic light cache, budgets and volume quality OK\n"),false);
        os_console(utf8_bytes("Shadow page remap, budgets, camera, light and caster invalidation OK\n"),false);
        if os_arg_count() == 0 { return 0; }
        if os_arg_count() != 1 { return 2; }
        let arg: Buffer<U8> = os_arg(0);
        if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) {
            unsafe {
                let result: I32 = shadow_window();
                if result != 0 { return result; }
            }
            os_console(utf8_bytes("Sun and local cache, 32 WSI frames, fog toggle, hot reload and resize OK\n"),false);
        } else if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--vulkan")) {
            unsafe {
                let reversed: I32 = shadow_capture(true);
                if reversed != 0 { return reversed; }
                let forward: I32 = shadow_capture(false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("Clustered point, spot, sun, fog and moving casters match full redraws for both depth conventions\n"),false);
        } else { return 2; }
        return 0;
    }
}
