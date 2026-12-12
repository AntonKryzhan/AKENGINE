module ak.akariprobe
import ak.scene
import ak.residency
import ak.vk_deferred
import std.native_os

native {
    fn ak_probe_pixels(frame: &AkFrameBuffer) -> U64 {
        let mut hash: U64 = 1469598103934665603;
        for i in 0..len(&frame.pixels) { hash = wrapping_mul(hash ^ cast<U64>(frame.pixels[i]),U64(1099511628211)); }
        return hash;
    }

    fn ak_probe_vulkan(world: &AkWorld, library: &AkMeshLibrary, reversed: Bool) -> AkVkStatus {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: &AkVkApi = &loader.api;
        let mut output: AkFrameBuffer = zero<AkFrameBuffer>();
        assert(ak_frame_resize(&mut output,161,93));
        let size: VkExtent2D = VkExtent2D(161,93);
        let mut camera: AkRasterCamera = ak_raster_camera(world,161,93,reversed);
        unsafe {
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            let initialized: AkVkStatus = ak_vk_device_open(api,device,size,1,1048576);
            if initialized.result != 0 { return initialized; }
            let mut owner_: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
            let state: &mut AkVkDeferredFrame = resource_get_mut(&mut owner_);
            state.post.settings = world.post;
            let setup: AkVkStatus = ak_vk_deferred_setup(api,device,state,library);
            if setup.result != 0 { return setup; }
            let mut previous: U64 = 0;
            for k in 0..4 {
                if k == 2 { camera.position = ak_world_add_offset(camera.position,AkVec3(0.2,0.0,0.0),1024.0); }
                if k == 3 { camera.position = ak_world_add_offset(camera.position,AkVec3(12.0,0.0,0.0),1024.0); }
                let mut scene: AkVkScene = ak_vk_scene(world,camera,library,true);
                if scene.status.result != 0 { return scene.status; }
                ak_vk_akari_pack(&mut scene.gpu.words,world,camera,library,size,&mut state.akari.volume,&mut state.akari.history);
                let meta: USize = cast<USize>(scene.gpu.words[6323]);
                assert((scene.gpu.words[meta+3] != 0) == (k == 1 || k == 2));
                let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,true,true);
                let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
                let status: AkVkStatus = ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,camera,library);
                if status.result != 0 { return status; }
                assert(state.akari.history.frame == cast<U64>(k+1));
                let sum: U64 = ak_probe_pixels(&output);
                if k >= 2 { assert(sum != previous); }
                previous = sum;
            }
        }
        return AkVkStatus(0,"AKARI");
    }

    fn main() -> I32 {
        let loaded: AkSceneLoad = ak_scene_parse(utf8_bytes("AKSCENE 18\nname \"Probe\"\npost 0 1 0.12 1 0.5 1 1 0.12 0 1.2 0 0 32 0 8 0\nentity 1 1 \"Eye\" 0 1.6 -4 0 0 0 1 1 1\ncamera 1 1 55 0.05 150 1\nentity 2 1 \"Floor\" 0 -0.1 2 0 0 0 9 0.2 10\nmesh 2 1 \"builtin:cube\" \"builtin:default\"\nentity 3 1 \"Box\" 0 0.95 1 0 21 0 1.9 1.9 1.9\nmesh 3 1 \"builtin:cube\" \"builtin:default\"\nentity 4 1 \"Key\" -2 3.8 0 0 0 0 1 1 1\nlight 4 1 point 55 1 0.7 0.3 12 20 35\n"));
        assert(loaded.status == 0);
        let bad: AkSceneLoad = ak_scene_parse(utf8_bytes("AKSCENE 19\nname \"Invalid\"\nakari 0 1 1\n"));
        assert(bad.status != 0);
        let mut scene: AkScene = move loaded.scene;
        assert(!ak_akari_enabled(scene.world.post));
        let mut source: AkAssetSource = ak_asset_source_open(utf8_bytes(""),utf8_bytes(""));
        let settings: AkProjectSettings = ak_settings_default();
        let mut state: AkResidency = ak_residency_create(&scene.world,&settings);
        let camera: AkRasterCamera = ak_raster_camera(&scene.world,161,93,true);
        ak_residency_drain(&mut state,&source,&scene.world,camera.position);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        assert(ak_frame_resize(&mut frame,161,93));
        ak_raster_scene(&mut frame,&scene.world,camera,&state.library);
        let base: U64 = ak_probe_pixels(&frame);
        scene.world.post.values[8] = 1.0;
        ak_raster_scene(&mut frame,&scene.world,camera,&state.library);
        let ao: U64 = ak_probe_pixels(&frame);
        assert(ao != base);
        scene.world.post.values[10] = 1.0;
        scene.world.post.akari[3] = 0.65;
        let mut encoded: Buffer<U8> = zero<Buffer<U8>>();
        assert(ak_scene_encode(&scene,&mut encoded) == 0);
        let decoded: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        assert(decoded.status == 0 && decoded.scene.world.post.akari[3] == 0.65);
        let mut invalid: AkPost = scene.world.post;
        invalid.akari[0] = 0.5;
        assert(!ak_post_valid(invalid));
        assert(ak_akari_stride(4096,2160) == 8);
        ak_raster_scene(&mut frame,&scene.world,camera,&state.library);
        let active: U64 = ak_probe_pixels(&frame);
        assert(base != active && ao != active && len(&frame.akari.volume.voxels) != 0);
        let mut captured: USize = 0;
        for i in 0..len(&frame.akari.atlas) {
            if frame.akari.atlas[i].captured { captured = captured+1; }
        }
        assert(captured > 0 && !frame.akari.history.motion[2].valid);
        for i in 0..len(&frame.akari.resolved) {
            let value: AkAkariSignal = frame.akari.resolved[i];
            assert(ak_geo_vec_finite(value.light) && value.ao >= 0.0 && value.ao <= 1.00001);
        }
        ak_frame_workers(&mut state.library.workers,128,32);
        let mut parallel: AkFrameBuffer = zero<AkFrameBuffer>();
        assert(ak_frame_resize(&mut parallel,161,93));
        ak_raster_scene(&mut parallel,&scene.world,camera,&state.library);
        assert(ak_probe_pixels(&parallel) == active);
        ak_raster_scene(&mut parallel,&scene.world,camera,&state.library);
        assert(parallel.akari.history.motion[2].valid && parallel.akari.history.motion[2].stable);
        let mut shifted: AkRasterCamera = camera;
        shifted.position = ak_world_add_offset(camera.position,AkVec3(5.0,0.0,0.0),1024.0);
        ak_raster_scene(&mut frame,&scene.world,shifted,&state.library);
        let mut retained: USize = 0;
        for i in 0..len(&frame.akari.atlas) {
            let donor: AkAkariProbe = frame.akari.atlas[i];
            if !donor.captured && donor.weight > 0.0 { retained = retained+1; }
        }
        assert(retained > 0);
        shifted.position = ak_world_add_offset(camera.position,AkVec3(16.0,0.0,0.0),1024.0);
        ak_raster_scene(&mut frame,&scene.world,shifted,&state.library);
        for i in 0..len(&frame.akari.atlas) {
            assert(frame.akari.atlas[i].captured || frame.akari.atlas[i].weight == 0.0);
        }
        assert(!frame.akari.history.motion[2].valid);
        scene.world.entities[2].transform.value.scale.x = 2.0;
        ak_raster_scene(&mut parallel,&scene.world,camera,&state.library);
        assert(!parallel.akari.history.motion[2].valid);
        assert(ak_frame_resize(&mut parallel,1,1));
        ak_raster_scene(&mut parallel,&scene.world,camera,&state.library);
        assert(len(&parallel.akari.resolved) == 1 && !parallel.akari.history.motion[2].valid);
        os_console(utf8_bytes("AKARI scene, CPU, workers, cache, resize and motion passed\n"),false);
        for i in 0..2 {
            let result: AkVkStatus = ak_probe_vulkan(&scene.world,&state.library,i == 0);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); return 1; }
        }
        os_console(utf8_bytes("AKARI Vulkan odd extent, history, pan, cut and both depth conventions passed\n"),false);
        return 0;
    }
}
