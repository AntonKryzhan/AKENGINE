module ak.editor.gpu_view
import ak.editor.present

native {
    unsafe fn ak_view_open(gpu: &mut AkViewGpu, size: VkExtent2D, library: &AkMeshLibrary, force: Bool) -> AkVkStatus {
        let mut hosts: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        if gpu.native_[0] != 0 {
            let opened: AkVkStatus = ak_vk_window_open_mode(&mut hosts,gpu.native_,library,true);
            if opened.result != 0 { return opened; }
        } else {
            let loader: AkVkLoader = ak_vk_loader();
            if loader.status.result != 0 { return loader.status; }
            let api: AkVkApi = loader.api;
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&api);
            {
                let pending: &mut AkVkDevice = resource_get_mut(&mut owner);
                ak_ray_request(&mut pending.rt,&loader.library,3);
                pending.rt.requested = library.policy.rays;
            }
            let mut dimension: U32 = ak_vk_max_texture(library);
            if ak_vt_wanted(library,false,true) { dimension = 1; }
            let status: AkVkStatus = ak_vk_device_open(&api,resource_get_mut(&mut owner),size,dimension,16);
            if status.result != 0 { return status; }
            let offscreen: AkVkWindow = AkVkWindow(move loader,move owner,buffer<Resource<AkVkSurface,ak_vk_surface_destroy>>(0),buffer<AkVkWindowSwap>(0),
                zero<AkVkSurfaceQuery>(),zero<AkVkWsiApi>(),zero<AkFilmBudget>(),0,1);
            push(&mut hosts,resource(move offscreen));
        }
        let mut logical: OpaqueHandle = ak_vk_null();
        let mut wait_idle: RawFnPtr = zero<RawFnPtr>();
        {
            let host: &AkVkWindow = resource_get(&hosts[0]);
            let opened: &AkVkDevice = resource_get(&host.device);
            let api: &AkVkApi = &host.loader.api;
            let physical: OpaqueHandle = opened.adapter.physical;
            let mut properties: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
            call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,physical,as_raw(borrowed_ptr(&mut properties)));
            gpu.adapter = properties.deviceName;
            gpu.software = properties.deviceType == 4;
            gpu.heap = ak_vt_budget(&opened.memory,library.policy,1).heap;
            let mut caps: AkRayApi = opened.rt;
            caps.requested = 3;
            gpu.rt_supported = ak_ray_support(&caps,api,physical,&properties).alignment != 0;
            gpu.gi_supported = gpu.rt_supported && properties.limits.maxPerStageDescriptorStorageBuffers >= 6;
            gpu.rt_enabled = opened.rt.enabled;
            if gpu.software && !force { return AkVkStatus(-1007,"CPU Vulkan adapter"); }
            let mut needed: U32 = 0x80;
            if gpu.native_[0] != 0 { needed = 0x81; }
            if (ak_vk_format_features(api,physical,98) & needed) != needed { return AkVkStatus(-1007,"R32_UINT picking"); }
            logical = opened.logical;
            wait_idle = api.deviceWaitIdle;
        }
        let session: AkViewSession = AkViewSession(move hosts,buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0),
            buffer<AkEditorScreen>(0),buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>(0),0,logical,fn_ptr_cast<FnPtr<OpaqueHandle,I32>>(wait_idle),zero<AkVkPhysics>());
        push(&mut gpu.live,resource(move session));
        return ak_vk_ok();
    }

    unsafe fn ak_view_pick_setup(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame) -> AkVkStatus {
        let size: VkExtent2D = state.size;
        // Blended objects can update the opaque IDs after all depth consumers.
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            VkAttachmentDescription(0,98,1,0,0,2,1,2,2),VkAttachmentDescription(0,device.adapter.depth_format,1,0,1,2,1,3,3));
        let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(
            resource_get(&state.pick.image).view,resource_get(&state.images.depth).view);
        let target: &mut AkVkRenderTarget = resource_get_mut(&mut state.pick.target);
        let pass_: AkVkStatus = ak_vk_target_pass(api,device.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(resource_get(&state.commands).set_layout,resource_get(&state.descriptors).layout);
        let program: AkVkProgram = AkVkProgram(size,1,2,true,true,false,state.reversed,17,cast<U32>(size_of<AkVkSurfacePush>()));
        let vs: Array<U32,8842> = ak_vk_pick_vertex_shader();
        if state.vt.active {
            let fs: Array<U32,5992> = ak_vk_pick_virtual_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
        }
        let fs: Array<U32,6502> = ak_vk_pick_fragment_shader();
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
    }

    fn ak_view_copy_pixels(dst: &mut Buffer<U32>, offset: USize, src: Slice<U32>) -> Unit {
        let blocks: USize = len(&src)/16;
        for i in 0..blocks {
            let values: Simd<U32,16> = simd_load(&src,i*16);
            simd_store(dst,offset+i*16,values);
        }
        for i in (blocks*16)..len(&src) { (*dst)[offset+i] = src[i]; }
    }

    // The completed capture has already invalidated the entire mapped allocation,
    // including the ID plane after the 26 counter words.
    unsafe fn ak_view_read_ids(state: &AkVkDeferredFrame, ids: &mut Buffer<U32>) -> AkVkStatus {
        let w: USize = cast<USize>(state.post.output.width);
        let h: USize = cast<USize>(state.post.output.height);
        let sw: USize = cast<USize>(state.size.width);
        let sh: USize = cast<USize>(state.size.height);
        let base_: USize = w*h+26;
        if cast<U64>(base_+sw*sh) > resource_get(&state.readback).bytes/4 { return AkVkStatus(-1002,"Vulkan pick range"); }
        let pixels: ForeignBuffer<U32> = foreign(handle_ptr<U32>(state.read_map.address_),base_+sw*sh);
        resize(ids,w*h);
        if w == sw && h == sh {
            ak_view_copy_pixels(ids,0,slice(&pixels,base_,w*h));
        } else {
            for y in 0..h {
                let row: USize = base_+((2*y+1)*sh/(2*h))*sw;
                for x in 0..w { (*ids)[y*w+x] = pixels[row+(2*x+1)*sw/(2*w)]; }
            }
        }
        return ak_vk_ok();
    }

    fn ak_view_compatible(frame: &AkVkDeferredFrame, size: VkExtent2D, post: AkPost, reversed: Bool) -> Bool {
        let mut internal: VkExtent2D = size;
        if ak_film_active(post) { internal = ak_vk_film_extent(size,ak_vk_render_scale(post)); }
        if ak_fsr_mode(post) != 0 && len(&frame.post.fsr) == 0 { internal = size; }
        return ak_fsr_mode(frame.post.settings) == ak_fsr_mode(post) && frame.post.output.width == size.width && frame.post.output.height == size.height && frame.reversed == reversed &&
            frame.size.width == internal.width && frame.size.height == internal.height &&
            (!ak_akari_enabled(post) || frame.akari.bytes != 0);
    }

    fn ak_view_fsr_settle(gpu: &AkViewGpu) -> Bool {
        if gpu.native_[0] == 0 || len(&gpu.live) == 0 { return false; }
        let session: &AkViewSession = resource_get(&gpu.live[0]);
        if len(&session.frames) == 0 { return false; }
        let state: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        return state.pick.preview && len(&state.post.fsr) != 0 && ak_fsr_mode(state.post.settings) != 0;
    }

    unsafe fn ak_view_gpu_render(gpu: &mut AkViewGpu, output: &mut AkFrameBuffer, ids: &mut Buffer<U32>, world: &AkWorld,
        source: AkRasterCamera, library: &AkMeshLibrary, pick: Bool, force: Bool, q: &mut AkVolumeQueue) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        let startup: U64 = ak_prof_clock(output.perf.serial);
        if len(&gpu.live) == 0 {
            let opened: AkVkStatus = ak_view_open(gpu,size,library,force);
            if opened.result != 0 { return opened; }
        }
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let api: &AkVkApi = &host.loader.api;
        let device: &AkVkDevice = resource_get(&host.device);
        let mut rebuild: Bool = false;
        if len(&session.frames) != 0 {
            let active: &AkVkDeferredFrame = resource_get(&session.frames[0]);
            if !ak_view_compatible(active,size,world.post,source.reversed_z) ||
                (session.generation != library.generation && active.vt.active != ak_vt_device_wanted(library,false,device,active.vt.slots)) {
                rebuild = true;
            }
        }
        if rebuild {
            ak_screen_detach(&session.screens,session.device,session.idle);
            session.frames = buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0);
        }
        let built: Bool = len(&session.frames) == 0;
        if built {
            let mut owner: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,source.reversed_z,0);
            {
                let fresh: &mut AkVkDeferredFrame = resource_get_mut(&mut owner);
                fresh.post.settings = world.post;
                fresh.pick.enabled = true;
                fresh.pick.preview = gpu.native_[0] != 0;
                let setup: AkVkStatus = ak_vk_deferred_setup(api,device,fresh,library);
                if setup.result != 0 { return setup; }
                let picker: AkVkStatus = ak_view_pick_setup(api,device,fresh);
                if picker.result != 0 { return picker; }
            }
            push(&mut session.frames,move owner);
            session.generation = library.generation;
            gpu.builds = gpu.builds+1;
        }
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
        // A plant stroke can append material tints while keeping the terrain and meshes resident.
        let generation: Bool = session.generation != library.generation;
        let sets: Bool = !state.canvas && len(&state.sets) != len(&library.materials);
        let reload: Bool = generation || sets;
        let post_start: U64 = ak_prof_clock(output.perf.serial);
        let post: AkVkStatus = ak_vk_deferred_post(api,device,state,library,world.post,reload);
        if post.result != 0 { return post; }
        let material_start: U64 = ak_prof_clock(output.perf.serial);
        if generation || state.pick.enabled != pick {
            state.akari.history.frame = 0;
            state.post.clock.history.frame = 0;
            state.akari.volume = zero<AkAkariVolume>();
            state.probes.cache = zero<AkProbeCache>();
        }
        if reload {
            let refreshed: AkVkStatus = ak_vk_deferred_textures(api,device,state,library);
            if refreshed.result != 0 { return refreshed; }
            session.generation = library.generation;
        }
        state.pick.enabled = pick;
        state.post.settings = world.post;
        let start: U64 = ak_prof_draw_end(&mut output.perf,15,startup);
        // Subdivide Vulkan setup in the F3 trace without counting it twice.
        if start != 0 {
            output.perf.prep.vk_built = built;
            output.perf.prep.vk_generation = generation;
            output.perf.prep.vk_sets = sets;
            output.perf.prep.vk_frame_ns = saturating_sub(post_start,startup);
            output.perf.prep.vk_post_ns = saturating_sub(material_start,post_start);
            output.perf.prep.vk_material_ns = saturating_sub(start,material_start);
        }
        let camera: AkRasterCamera = ak_film_begin(&mut state.post.clock,world,source,cast<USize>(state.size.width),
            cast<USize>(state.size.height),library.canvas_time);
        let mut mark: U64 = ak_prep_end(&mut output.perf.prep,0,start);
        state.mesh_cache.height = cast<USize>(state.size.height);
        state.mesh_cache.quality = state.quality.level;
        state.mesh_cache.ray_shadows = state.rt.active && (library.policy.rays & 1) != 0;
        let mut scene: AkVkScene = ak_vk_collect_scene(world,camera,library,true,true,&mut state.mesh_cache);
        mark = ak_prep_end(&mut output.perf.prep,1,mark);
        if scene.status.result != 0 { return scene.status; }
        ak_quality_lod(state.quality,library.policy,&mut scene.gpu);
        mark = ak_prep_end(&mut output.perf.prep,2,mark);
        mark = ak_probe_pack_timed(&mut scene.gpu.words,&mut state.probes.cache,world,camera,library,state.quality.level,
            &mut output.perf.prep,mark);
        // Game also runs on the interactive viewport. Turning off picking
        // must not force a cold lighting volume to build on the UI thread.
        mark = ak_vk_akari_timed(&mut scene.gpu.words,world,camera,library,state.size,&mut state.akari.volume,&mut state.akari.history,
            q,state.pick.preview,&mut output.perf.prep,mark);
        if ak_film_active(world.post) {
            ak_vk_film_pack(&mut scene.gpu.words,world,&state.post.clock);
            ak_vk_fsr_pack(&mut scene.gpu.words,&state.post);
        } else {
            // The persistent editor tone shader reads sharpen and LUT fields
            // even when every film pass is off. Supply a neutral header.
            scene.gpu.words[6324] = cast<U32>(len(&scene.gpu.words));
            for i in 0..24 { push(&mut scene.gpu.words,U32(0)); }
        }
        mark = ak_prep_end(&mut output.perf.prep,12,mark);
        let mut order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
        if ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut order.transparent,0); }
        let plan: AkVkUpload = ak_vk_upload_masked(&scene,library,true,!state.resident,slice(&state.vt.ready,0,len(&state.vt.ready)));
        ak_prep_end(&mut output.perf.prep,13,mark);
        ak_prof_draw_end(&mut output.perf,5,start);
        if state.pick.preview {
            let queued: AkVkStatus = ak_vk_deferred_kick(api,device,state,output,&scene,&order,&plan,camera,library,false);
            if queued.result != 0 { return queued; }
            if output.perf.serial != 0 { output.perf = state.perf; }
        } else {
            let result: AkVkStatus = ak_vk_deferred_capture(api,device,state,output,&scene,&order,&plan,camera,library);
            if result.result != 0 { return result; }
        }
        ak_vk_return_packet(&mut state.mesh_cache,&mut scene);
        gpu.refine = state.sun.refine || (state.vt.active && state.vt.refine);
        let gi: AkPerfRtGi = state.indirect.stats;
        if gi.bytes != 0 && gi.history < 4 && gi.history+1 < gi.limit { gpu.refine = true; }
        if state.pick.preview {
            resize(ids,0);
            // In Direct mode the paint pass consumes geometry, without a pixel atlas.
            if output.paint.active { resize(&mut output.paint.rows,0); return ak_vk_ok(); }
            // Mixed panels still composite software gizmos over the scene.
            if len(&output.paint.rows) != output.height {
                let clear: Simd<U32,16> = simd_splat(U32(0));
                let count: USize = len(&output.pixels);
                for i in 0..(count/16) { simd_store(&mut output.pixels,i*16,clear); }
                for i in (count/16*16)..count { output.pixels[i] = 0; }
                resize(&mut output.paint.rows,output.height);
                for i in 0..output.height { output.paint.rows[i] = 0; }
            } else {
                for y in 0..output.height {
                    let span: U32 = output.paint.rows[y];
                    if span == 0 { continue; }
                    for x in cast<USize>(span & 65535)..cast<USize>(span >> 16) { output.pixels[y*output.width+x] = 0; }
                    output.paint.rows[y] = 0;
                }
            }
            return ak_vk_ok();
        }
        if pick {
            let start_ids: U64 = ak_prof_clock(output.perf.serial);
            let status: AkVkStatus = ak_view_read_ids(state,ids);
            ak_prof_draw_end(&mut output.perf,9,start_ids);
            return status;
        }
        resize(ids,0);
        return ak_vk_ok();
    }
}
