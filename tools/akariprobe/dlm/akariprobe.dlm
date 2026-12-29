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
            ak_ray_request(&mut device.rt,&loader.library,0);
            let initialized: AkVkStatus = ak_vk_device_open(api,device,size,1,1048576);
            if initialized.result != 0 { return initialized; }
            let mut owner_: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
            let state: &mut AkVkDeferredFrame = resource_get_mut(&mut owner_);
            state.post.settings = world.post;
            state.post.report_lens = world.post.autofocus;
            let setup: AkVkStatus = ak_vk_deferred_setup(api,device,state,library);
            if setup.result != 0 { return setup; }
            let mut previous: U64 = 0;
            let mut lastX: U32 = 0;
            let mut lastY: U32 = 0;
            for k in 0..4 {
                if k == 2 { camera.position = ak_world_add_offset(camera.position,AkVec3(0.2,0.0,0.0),1024.0); }
                if k == 3 {
                    if world.post.autofocus {
                        // Cut to the box at 60 m. Fill the AF grid so a sky fallback cannot pass.
                        camera.position = ak_world_make(0.0,0.95,-60.0,1024.0);
                        camera.tangent_x = 0.02; camera.tangent_y = 0.012;
                    } else { camera.position = ak_world_add_offset(camera.position,AkVec3(12.0,0.0,0.0),1024.0); }
                }
                let view: AkRasterCamera = ak_film_begin(&mut state.post.clock,world,camera,cast<USize>(state.size.width),
                    cast<USize>(state.size.height),cast<F64>(k)/60.0);
                assert(view.view.x == camera.view.x && view.view.y == camera.view.y &&
                    view.view.z == camera.view.z && view.view.w == camera.view.w);
                let mut scene: AkVkScene = ak_vk_scene(world,view,library,true);
                if scene.status.result != 0 { return scene.status; }
                ak_vk_akari_pack(&mut scene.gpu.words,world,view,library,state.size,&mut state.akari.volume,&mut state.akari.history);
                ak_vk_film_pack(&mut scene.gpu.words,world,&state.post.clock);
                ak_vk_fsr_pack(&mut scene.gpu.words,&state.post);
                if ak_film_active(world.post) {
                    let film: USize = cast<USize>(scene.gpu.words[6324]);
                    let optics: USize = film+cast<USize>(scene.gpu.words[film+23]);
                    assert(optics+33 == len(&scene.gpu.words) && scene.gpu.words[optics+15] == bits(world.post.optics[15]));
                    assert(scene.gpu.words[optics+27] == bits(F32(1.0)));
                    let mut first: USize = 1;
                    if len(&state.post.fsr) == 1 {
                        let internal: VkExtent2D = ak_vk_film_extent(size,ak_fsr_scale(world.post));
                        assert(state.size.width == internal.width && state.size.height == internal.height);
                        assert(len(&state.post.inputs) == 2 && state.post.passes[1].kind == 16 && state.post.passes[2].kind == 5);
                        assert(state.post.passes[2].size.width == 161 && state.post.passes[2].size.height == 93);
                        assert(scene.gpu.words[optics+28] == bits(ak_vk_fsr_jitter(&state.post,2)/cast<F32>(internal.width)));
                        assert(scene.gpu.words[optics+29] == bits(ak_vk_fsr_jitter(&state.post,3)/cast<F32>(internal.height)));
                        if k == 1 || k == 2 {
                            assert(scene.gpu.words[optics+30] == lastX && scene.gpu.words[optics+31] == lastY);
                        }
                        lastX = scene.gpu.words[optics+28];
                        lastY = scene.gpu.words[optics+29];
                        let lod: F32 = -ak_geo_max_scalar(-1.5,log2(cast<F32>(internal.width)/161.0)-0.25);
                        assert(scene.gpu.words[optics+32] == bits(lod));
                        assert(scene.gpu.words[film+13] == 0);
                        first = 3;
                    } else {
                        assert(state.size.width == 161 && state.size.height == 93);
                        for i in 28..33 { assert(scene.gpu.words[optics+i] == 0); }
                    }
                    assert(len(&state.post.passes) == first+15);
                    assert(state.post.passes[first+2].kind == 8 && state.post.passes[first+4].kind == 15 &&
                        state.post.passes[first+7].kind == 7 && state.post.passes[first+10].kind == 14);
                    assert(film > 6352 && (scene.gpu.words[film+16] == 1) == (k == 1 || k == 2));
                    assert(ak_vk_post_bank(&state.post,first+1) == first+k%2);
                }
                let meta: USize = cast<USize>(scene.gpu.words[6323]);
                {
                    let volume: &AkAkariVolume = &state.akari.volume;
                    let cells: USize = meta+60;
                    let base: USize = cells+len(&volume.index);
                    assert(scene.gpu.words[meta+46] == cast<U32>(base+9*len(&volume.voxels)));
                    for cell in 0..len(&volume.index) {
                        let id: USize = cast<USize>(volume.index[cell]);
                        let mut expected: U32 = 0;
                        if id != 0 { expected = cast<U32>(base+9*(id-1)); }
                        assert(scene.gpu.words[cells+cell] == expected);
                    }
                }
                assert((scene.gpu.words[meta+3] != 0) == (k == 1 || k == 2));
                let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,true,!state.resident);
                let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
                let status: AkVkStatus = ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,view,library);
                if status.result != 0 { return status; }
                if len(&state.post.fsr) == 1 { assert(resource_get(&state.post.fsr[0]).started); }
                if world.post.autofocus {
                    assert(ak_film_focus_valid(state.post.focus));
                    if k == 3 { assert(abs(state.post.focus-60.0) < 1.0); }
                    else { assert(state.post.focus < 14.0); }
                }
                assert(state.akari.history.frame == cast<U64>(k+1));
                if ak_film_active(world.post) { assert(state.post.clock.history.frame == cast<U64>(k+1)); }
                let sum: U64 = ak_probe_pixels(&output);
                if k >= 2 { assert(sum != previous); }
                previous = sum;
            }
        }
        return AkVkStatus(0,"AKARI");
    }

    fn ak_probe_fsr() -> Unit {
        let mut post: AkVkPostState = zero<AkVkPostState>();
        post.output = VkExtent2D(1920,1080);
        post.clock.history.width = 1280;
        post.clock.history.height = 720;
        for j in 0..18 {
            post.clock.history.frame = cast<U64>(j);
            let x: F32 = ak_vk_fsr_jitter(&post,2);
            let y: F32 = ak_vk_fsr_jitter(&post,3);
            assert(abs(x) < 0.5 && abs(y) < 0.5);
            assert(x == ak_vk_halton(j+1,2) && y == ak_vk_halton(j+1,3));
        }
        post.clock.history.frame = 18;
        assert(ak_vk_fsr_jitter(&post,2) == 0.0);
        assert(abs(ak_vk_fsr_jitter(&post,3)+1.0/6.0) < 0.00001);
    }

    fn ak_probe_optics(camera: AkRasterCamera) -> Unit {
        let mut p: AkPost = ak_post_defaults();
        p.values[2] = 0.0; p.values[14] = 12.0; p.values[15] = 4.0;
        let mut v: AkAkariView = AkAkariView(64,32,64,32,camera,p,0.0);
        let mut g: Buffer<AkAkariPixel> = zero<Buffer<AkAkariPixel>>();
        let mut src: Buffer<AkVec3> = zero<Buffer<AkVec3>>();
        let mut seeds: Buffer<AkLensLayers> = zero<Buffer<AkLensLayers>>();
        let mut layers: Buffer<AkLensLayers> = zero<Buffer<AkLensLayers>>();
        resize(&mut g,2048); resize(&mut src,2048); resize(&mut seeds,512); resize(&mut layers,512);
        let mut tiles: Buffer<F32> = zero<Buffer<F32>>();
        resize(&mut tiles,8);
        // Dark silhouette against white sky. Both sides must be soft, even at the depth discontinuity.
        for i in 0..2048 {
            if i%64 < 32 { g[i].z = 2.0; } else { src[i] = ak_akari_grey(1.0); }
        }
        for i in 0..512 { seeds[i] = ak_lens_seed(i,v,&g,&src); }
        for i in 0..8 { tiles[i] = ak_lens_support(i,v,&seeds); }
        for i in 0..512 { layers[i] = ak_lens_bokeh(i,v,&seeds,&tiles); }
        let a: AkVec3 = ak_film_resolve(v,&src,&layers,31.0,16.0,2.0);
        let b: AkVec3 = ak_film_resolve(v,&src,&layers,32.0,16.0,0.0);
        assert(a.x > 0.2 && b.x < 0.8 && abs(a.x-b.x) < 0.16);
        assert(ak_film_resolve(v,&src,&layers,3.0,16.0,2.0).x == 0.0);
        assert(ak_film_resolve(v,&src,&layers,61.0,16.0,0.0).x > 0.999);
        for i in 0..2048 { if i%64 < 32 { g[i].z = p.values[14]; } }
        for i in 0..512 { seeds[i] = ak_lens_seed(i,v,&g,&src); }
        for i in 0..8 { tiles[i] = ak_lens_support(i,v,&seeds); }
        for i in 0..512 { layers[i] = ak_lens_bokeh(i,v,&seeds,&tiles); }
        assert(ak_film_resolve(v,&src,&layers,31.0,16.0,p.values[14]).x == 0.0);
        assert(ak_film_resolve(v,&src,&layers,32.0,16.0,0.0).x > 0.999);
        v.post.optics[0] = 2.0;
        let wide: F32 = ak_film_aperture(v.post,1920);
        v.post.optics[1] = 3.0;
        assert(abs(ak_film_aperture(v.post,1920)*2.0-wide) < 0.0001);
        v.post.optics[0] = 0.5;
        assert(!ak_post_valid(v.post));
        v.post = p; v.post.values[15] = 0.0; v.post.optics[15] = 1.0;
        assert(ak_film_active(v.post) && !ak_film_lens(v.post) && ak_film_scatter(v.post));
        let mut bright: Buffer<AkLensTap> = zero<Buffer<AkLensTap>>();
        for i in 0..2048 { if i%64 >= 32 { src[i] = ak_akari_grey(6.0); } }
        for i in 0..128 { push(&mut bright,ak_lens_shine(i,v,&src)); }
        let edge: AkVec3 = ak_lens_glare(71,v,&bright);
        assert(edge.x > edge.y && edge.y > edge.z && edge.z > 0.0);
        assert(ak_lens_glare(64,v,&bright).x == 0.0 && ak_lens_glare(79,v,&bright).x < 0.00001);
        v.post.optics[15] = 0.0; v.post.optics[11] = 1.0; v.post.optics[12] = 0.0;
        assert(ak_lens_glare(71,v,&bright).x > 0.01);
        v.post.optics[11] = 0.0; v.post.optics[7] = 1.0; v.post.optics[8] = 12.0;
        for i in 0..128 { bright[i] = ak_lens_shine(i,v,&src); }
        assert(ak_lens_glare(79,v,&bright).x == 0.0);
        v.post.optics[8] = 1.1;
        for i in 0..128 { bright[i] = ak_lens_shine(i,v,&src); }
        assert(ak_lens_glare(79,v,&bright).x > 0.01);
    }

    fn ak_probe_autofocus(camera: AkRasterCamera) -> Unit {
        let mut p: AkPost = ak_post_defaults();
        p.autofocus = true;
        assert(ak_film_active(p) && ak_film_lens(p) && ak_film_metered(p) && ak_film_dof(p));
        let v: AkAkariView = AkAkariView(25,25,25,25,camera,p,0.0);
        let mut g: Buffer<AkAkariPixel> = buffer<AkAkariPixel>(625);
        assert(ak_film_focus(v,&g) == 40.0);
        for i in 0..625 {
            g[i].key = 2; g[i].z = 48.0;
            if i%25 >= 7 && i%25 < 18 && i/25 >= 7 && i/25 < 18 { g[i].z = 4.0; }
        }
        g[312].z = 0.45;
        assert(abs(ak_film_focus(v,&g)-4.0) < 0.001);
        let close: AkPost = ak_film_af(p,0.8,0.0,0.0);
        let medium: AkPost = ak_film_af(p,14.0,0.0,0.0);
        for i in 0..625 {
            g[i].z = 40.0;
            if i%25 < 6 { g[i].z = 3.0; }
            if i/25 < 6 { g[i].key = 0; }
        }
        let wide: AkPost = ak_film_af(p,ak_film_focus(v,&g),0.0,0.0);
        assert(ak_post_valid(wide) && abs(wide.values[14]-40.0) < 0.001 && abs(wide.optics[1]-4.0) < 0.001);
        let island: AkAkariView = AkAkariView(2048,1080,2048,1080,camera,wide,0.0);
        assert(abs(ak_film_coc(island,40.0)) < 0.001 && abs(ak_film_coc(island,30.0)) < 0.5 &&
            abs(ak_film_coc(island,60.0)) < 0.5 && ak_film_coc(island,2.0) < -1.0);
        for i in 0..625 { g[i].z = 80.0; }
        let far: AkPost = ak_film_af(p,ak_film_focus(v,&g),0.0,0.0);
        assert(abs(far.values[14]-80.0) < 0.001 && far.optics[1] == 4.0);
        let pull: AkPost = ak_film_af(p,80.0,40.0,0.016);
        let hold: AkPost = ak_film_af(p,40.4,40.0,0.016);
        let between: AkPost = ak_film_af(p,27.0,0.0,0.0);
        assert(pull.values[14] > 40.0 && pull.values[14] < 80.0 && hold.values[14] == 40.0);
        assert(abs(between.optics[1]-3.0) < 0.001);
        let rack: AkPost = ak_film_af(p,14.0,0.8,0.016);
        assert(ak_post_valid(close) && close.values[15] == 32.0 && close.optics[1] == 32.0);
        assert(medium.values[14] == 14.0 && medium.optics[1] == 2.0);
        assert(rack.values[14] > 0.8 && rack.values[14] < 14.0 && p.values[14] == 8.0 && p.values[15] == 0.0);
        let steady: AkPost = ak_film_af(p,4.03,4.0,0.016);
        assert(steady.values[14] == 4.0);
        let invalid: AkSceneLoad = ak_scene_parse(utf8_bytes("AKSCENE 30\nautofocus 2\n"));
        assert(invalid.status != 0);
    }

    fn ak_probe_film(scene: &mut AkScene, library: &AkMeshLibrary) -> Unit {
        let mut p: AkPost = scene.world.post;
        p.values[11] = 0.9; p.values[13] = 0.85; p.values[14] = 4.0; p.values[15] = 6.0;
        p.film[0] = 0.8; p.film[1] = 1.0; p.film[5] = 0.75; p.film[6] = 0.75;
        p.film[8] = 16.0; p.film[13] = 0.2;
        p.optics[0] = 2.0; p.optics[4] = 0.85; p.optics[5] = 0.8;
        p.optics[7] = 0.45; p.optics[11] = 0.25; p.optics[15] = 0.6;
        assert(ak_post_valid(p) && ak_film_active(p));
        let mut b: AkFilmBudget = zero<AkFilmBudget>();
        assert(ak_film_scale(&mut b,p) == 0.75 && ak_film_size(1,0.25) == 1);
        for i in 0..24 { ak_film_cost(&mut b,32000000); }
        assert(ak_film_scale(&mut b,p) == 0.6875);
        for i in 0..24 { ak_film_cost(&mut b,4000000); }
        assert(ak_film_scale(&mut b,p) == 0.75);
        scene.world.post = p;
        scene.world.lut.edge = 2;
        scene.world.lut.high = AkVec3(1.0,1.0,1.0);
        for i in 0..8 {
            push(&mut scene.world.lut.colors,AkVec3(cast<F32>(i/4),cast<F32>((i/2)%2),cast<F32>(i%2)));
        }
        let color: AkVec3 = ak_lut_color(&scene.world.lut,AkVec3(0.25,0.5,0.75),1.0);
        assert(ak_geo_vec_nearly(color,AkVec3(0.75,0.5,0.25),0.00001,0.00001));
        let id: AkEntityId = ak_ecs_id_at(&scene.world,2);
        scene.world.entities[0].shot = AkShot(true,1.0,0.5,id,AkVec3(0.0,1.0,-5.0),90.0);
        let mut encoded: Buffer<U8> = zero<Buffer<U8>>();
        assert(ak_scene_encode(&*scene,&mut encoded) == 0);
        let load: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        assert(load.status == 0 && ak_lut_valid(&load.scene.world.lut) && load.scene.world.post.film[6] == 0.75);
        for i in 0..20 { assert(load.scene.world.post.optics[i] == p.optics[i]); }
        assert(load.scene.world.entities[0].shot.target.index == id.index);
        scene.world.post.autofocus = true;
        scene.world.post.enabled = false;
        let mut disabled: Buffer<U8> = zero<Buffer<U8>>();
        assert(ak_scene_encode(&*scene,&mut disabled) == 0);
        let restored: AkSceneLoad = ak_scene_parse(slice(&disabled,0,len(&disabled)));
        assert(restored.status == 0 && !restored.scene.world.post.enabled && restored.scene.world.post.optics[15] == p.optics[15]);
        assert(restored.scene.world.post.autofocus && restored.scene.world.post.values[14] == 4.0 &&
            restored.scene.world.post.values[15] == 6.0 && !load.scene.world.post.autofocus);
        scene.world.post.autofocus = false;
        scene.world.post.enabled = true;
        let camera: AkRasterCamera = ak_shot_camera(&scene.world,161,93,true,0.0);
        let rig: AkRasterCamera = ak_shot_camera(&scene.world,161,93,true,2.0);
        assert(camera.cut == 0 && rig.cut == 1);
        ak_probe_fsr();
        ak_probe_optics(camera);
        ak_probe_autofocus(camera);
        let d: AkVec3 = ak_geo_rotate(rig.view,ak_world_relative(ak_ecs_position(&scene.world.entities[2]),rig.position,1024.0));
        assert(abs(d.x) < 0.001 && abs(d.y) < 0.001 && d.z > 5.0);
        let mut f: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        pass_.picking = true;
        assert(ak_frame_resize(&mut f,161,93));
        ak_raster_scene_pass(&mut f,&scene.world,camera,library,&mut pass_);
        assert(f.width == 161 && f.height == 93 && len(&pass_.ids) == 161*93 && len(&f.depth) == 161*93);
        assert(!f.film.clock.valid && f.film.clock.history.width == 121 && f.film.clock.history.height == 70 && is_finite(f.film.ev));
        ak_raster_scene_pass(&mut f,&scene.world,camera,library,&mut pass_);
        assert(f.film.clock.valid && f.film.clock.history.motion[2].valid);
        let mut cut: AkRasterCamera = camera;
        cut.cut = 1;
        ak_raster_scene_pass(&mut f,&scene.world,cut,library,&mut pass_);
        assert(!f.film.clock.valid && !f.film.clock.history.motion[2].valid);
        for i in 0..len(&f.hdr) { assert(ak_geo_vec_finite(f.hdr[i])); }
        assert(ak_frame_resize(&mut f,1,1));
        ak_raster_scene_pass(&mut f,&scene.world,cut,library,&mut pass_);
        assert(!f.film.clock.valid && f.film.clock.history.width == 1 && f.film.clock.history.height == 1);
        let mut invalid: AkPost = p;
        invalid.film[2] = 5.0;
        assert(!ak_post_valid(invalid));
        invalid = p; invalid.film[11] = 1.5;
        assert(!ak_post_valid(invalid));
        invalid = p; invalid.film[6] = 0.0;
        assert(!ak_post_valid(invalid));
    }

    fn ak_probe_sparse(world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        let mut g: AkAkariVolume = zero<AkAkariVolume>();
        let frustum: AkFrustum = ak_akari_grid(&mut g,camera,32,0.5,16.0);
        let items: Buffer<AkVoxelItem> = ak_voxel_items(world,camera,lib,frustum);
        assert(len(&items) >= 2);
        let mut batch: Buffer<AkVoxelItem> = buffer<AkVoxelItem>(0);
        for i in 0..129 { push(&mut batch,items[1]); }
        for i in 0..3 {
            if i == 2 { batch[128].instance.object.translation.x = 3.0; }
            g.index = buffer<U32>(32768);
            resize(&mut g.voxels,0);
            ak_voxel_incremental(&mut g,&batch,lib,frustum,world);
            if i == 0 { assert(g.geometry.misses == 2); }
            if i == 1 { assert(g.geometry.hits == 2 && g.geometry.misses == 0); }
            if i == 2 { assert(g.geometry.hits == 1 && g.geometry.misses == 1); }
            let mut ref_: AkAkariVolume = zero<AkAkariVolume>();
            ref_.size = 32; ref_.start = g.start; ref_.cell = 0.5;
            ref_.index = buffer<U32>(32768);
            ak_voxel_fill(&mut ref_,&batch,lib,frustum);
            assert(len(&ref_.voxels) == len(&g.voxels) && len(&g.voxels) != 0);
            for cell in 0..32768 { assert(ref_.index[cell] == g.index[cell]); }
            for k in 0..len(&g.voxels) {
                assert(g.voxels[k].error == ref_.voxels[k].error);
                assert(ak_geo_length_squared(ak_geo_subtract(g.voxels[k].normal,ref_.voxels[k].normal)) == 0.0);
            }
        }
    }

    fn ak_probe_volume_publish(world: &mut AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        let saved: AkPost = world.post;
        world.post.akari[13] = 1.0;
        let mut queue: AkVolumeQueue = zero<AkVolumeQueue>();
        let mut prep: AkPerfPrep = zero<AkPerfPrep>();
        let mut g: AkAkariVolume = zero<AkAkariVolume>();
        let mut h: AkAkariHistory = zero<AkAkariHistory>();
        let mut words: Buffer<U32> = buffer<U32>(6352);
        let size: VkExtent2D = VkExtent2D(160,90);
        ak_vk_akari_timed(&mut words,&*world,camera,lib,size,&mut g,&mut h,&mut queue,true,&mut prep,0);
        let start: USize = cast<USize>(words[6323]);
        assert(start == 6352 && words[start+44] == 0 && queue.pending && len(&queue.request) == 1);
        ak_volume_build(&mut queue.request[0],&mut queue.timing);
        let request: Buffer<AkVolumeInput> = move queue.request;
        queue.request = buffer<AkVolumeInput>(0);
        let data_: AkVolumeInput = move request[0];
        push(&mut queue.ready,move data_.g);
        queue.pending = false;
        resize(&mut words,start);
        ak_vk_akari_timed(&mut words,&*world,camera,lib,size,&mut g,&mut h,&mut queue,true,&mut prep,0);
        assert(prep.action == 7 && g.size == 96 && g.look.z > 0.0 && words[start+43] == 24);
        let cells: USize = start+60;
        let base: USize = cast<USize>(words[start+46])-9*len(&g.voxels);
        assert(len(&g.voxels) != 0 && base < cells+len(&g.index));
        for i in 0..len(&g.index) {
            let x: USize = i%96;
            let y: USize = (i/96)%96;
            let z: USize = i/9216;
            let page: USize = cast<USize>(words[cells+x/4+24*(y/4+24*(z/4))]);
            let mut actual: U32 = 0;
            if page != 0 { actual = words[page+x%4+4*(y%4+4*(z%4))]; }
            let mut expected: U32 = 0;
            if g.index[i] != 0 { expected = cast<U32>(base)+9*(g.index[i]-1); }
            assert(actual == expected);
        }
        let length: USize = len(&words);
        world.post.akari[3] = 0.0;
        resize(&mut words,start);
        ak_vk_akari_timed(&mut words,&*world,camera,lib,size,&mut g,&mut h,&mut queue,true,&mut prep,0);
        assert(g.size == 96 && words[start+44] == 0 && len(&words) < length);
        world.post.akari[3] = saved.akari[3];
        resize(&mut words,start);
        ak_vk_akari_timed(&mut words,&*world,camera,lib,size,&mut g,&mut h,&mut queue,true,&mut prep,0);
        assert(prep.action == 1 && len(&words) == length && !queue.pending);
        let stamp: U64 = g.stamp;
        world.post.values[12] = 8.0;
        ak_volume_update(&mut g,&*world,camera,lib,&mut queue,false,&mut prep,0);
        assert(prep.action == 4 && g.stamp == stamp && g.link_limit == 8.0);
        world.post = saved;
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
        ak_probe_sparse(&scene.world,camera,&state.library);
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
        ak_probe_volume_publish(&mut scene.world,camera,&state.library);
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
        ak_probe_film(&mut scene,&state.library);
        os_console(utf8_bytes("Film scene, LUT, camera, scale, CPU history and picking passed\n"),false);
        for i in 1..6 {
            scene.world.post.values[13] = ak_fsr_value(i);
            let result: AkVkStatus = ak_probe_vulkan(&scene.world,&state.library,i%2 == 1);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); return 1; }
        }
        os_console(utf8_bytes("Film Vulkan history, exposure banks, pan, cut and both depth conventions passed\n"),false);
        scene.world.post.values[13] = ak_fsr_value(2);
        scene.world.post.autofocus = true;
        scene.world.post.values[15] = 0.0;
        for i in 0..2 {
            if i == 0 { scene.world.post.film[1] = 0.0; } else { scene.world.post.film[1] = 1.0; }
            let result: AkVkStatus = ak_probe_vulkan(&scene.world,&state.library,i == 0);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); return 1; }
        }
        os_console(utf8_bytes("Multipoint AF, manual restore, exposure on/off and both depth conventions passed\n"),false);
        return 0;
    }
}
