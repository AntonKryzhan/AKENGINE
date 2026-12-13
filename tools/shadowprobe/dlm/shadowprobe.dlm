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
        for k in 0..8 {
            if k == 2 { shadow_move(&mut world,1.4); }
            if k == 4 { world.entities[1].components = 1; }
            if k == 6 { world.entities[3].transform.value.rotation.y = -26.0; }
            lib.policy.no_shadow_cache = k == 3 || k == 5 || k == 7;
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
            if (k%2 == 1) != (previous == hash) { return 20+cast<I32>(k); }
            previous = hash;
        }
        return 0;
    }

    unsafe fn shadow_window() -> I32 {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.shadow_pages = 96;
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
        for frame in 0..24 {
            if frame == 6 { shadow_move(&mut world,1.5); }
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
            if stats.feedback > 0 && stats.dirty == 0 { reused = reused+1; }
            ak_prof_commit(&mut profile,1);
        }
        if ak_vk_window_poll(live,&mut profile,true).result != 0 || reused < 4 { return 35; }
        return 0;
    }

    fn main() -> I32 {
        if !shadow_model() { return 3; }
        os_console(utf8_bytes("Shadow page remap, budgets, camera, light and caster invalidation OK\n"),false);
        if os_arg_count() == 0 { return 0; }
        if os_arg_count() != 1 { return 2; }
        let arg: Buffer<U8> = os_arg(0);
        if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) {
            unsafe {
                let result: I32 = shadow_window();
                if result != 0 { return result; }
            }
            os_console(utf8_bytes("Shadow feedback, 24 WSI frames, hot reload and resize OK\n"),false);
        } else if ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--vulkan")) {
            unsafe {
                let reversed: I32 = shadow_capture(true);
                if reversed != 0 { return reversed; }
                let forward: I32 = shadow_capture(false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("Moving, removing and relighting casters match full redraws for both depth conventions\n"),false);
        } else { return 2; }
        return 0;
    }
}
