module ak.editor.gpu_view
import ak.editor.commands
import ak.editor.pick_shaders

native {
    record AkViewSession repr(C) {
        loader: AkVkLoader;
        device: Resource<AkVkDevice,ak_vk_device_destroy>;
        frames: Buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>;
        generation: U64;
    }
    record AkViewGpu repr(C) {
        live: Buffer<Resource<AkViewSession,ak_view_finish>>;
        disabled: Bool; software: Bool; refine: Bool; builds: U64;
        failure: AkVkStatus; adapter: Array<U8,256>;
        heap: U64; rt_supported: Bool; gi_supported: Bool; rt_enabled: Bool;
    }

    unsafe fn ak_view_finish(state: &mut AkViewSession) -> Unit guarantees(NoUnwind) {
        let device: &AkVkDevice = resource_get(&state.device);
        call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
    }

    unsafe fn ak_view_open(gpu: &mut AkViewGpu, size: VkExtent2D, library: &AkMeshLibrary, force: Bool) -> AkVkStatus {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: AkVkApi = loader.api;
        let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&api);
        // Request a 1.2 instance when possible so the panel can query the chosen
        // adapter even before RT is enabled. No device extensions are enabled here.
        let mut caps: AkRayApi = zero<AkRayApi>();
        ak_ray_request(&mut caps,&loader.library,3);
        {
            let pending: &mut AkVkDevice = resource_get_mut(&mut owner);
            pending.rt = caps;
            pending.rt.requested = library.policy.rays;
        }
        let mut dimension: U32 = ak_vk_max_texture(library);
        if ak_vt_wanted(library,false,true) { dimension = 1; }
        let status: AkVkStatus = ak_vk_device_open(&api,resource_get_mut(&mut owner),size,dimension,16);
        if status.result != 0 { return status; }
        let physical: OpaqueHandle = resource_get(&owner).adapter.physical;
        let mut properties: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
        call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,physical,as_raw(borrowed_ptr(&mut properties)));
        gpu.adapter = properties.deviceName;
        gpu.software = properties.deviceType == 4;
        {
            let opened: &AkVkDevice = resource_get(&owner);
            gpu.heap = ak_vt_budget(&opened.memory,library.policy,1).heap;
        }
        gpu.rt_supported = ak_ray_support(&caps,&api,physical,&properties).alignment != 0;
        gpu.gi_supported = gpu.rt_supported && properties.limits.maxPerStageDescriptorStorageBuffers >= 6;
        gpu.rt_enabled = resource_get(&owner).rt.enabled;
        if gpu.software && !force { return AkVkStatus(-1007,"CPU Vulkan adapter"); }
        if (ak_vk_format_features(&api,physical,98) & U32(0x80)) == 0 { return AkVkStatus(-1007,"R32_UINT picking"); }
        let session: AkViewSession = AkViewSession(move loader,move owner,buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0),0);
        push(&mut gpu.live,resource(move session));
        return ak_vk_ok();
    }

    unsafe fn ak_view_pick_setup(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame) -> AkVkStatus {
        let size: VkExtent2D = state.size;
        let result: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut state.pick.image),VkExtent3D(size.width,size.height,1),98,1,0x11,1);
        if result.result != 0 { return result; }
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            ak_vk_color_attachment(98),VkAttachmentDescription(0,device.adapter.depth_format,1,1,1,2,1,3,3));
        let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(
            resource_get(&state.pick.image).view,resource_get(&state.images.depth).view);
        let target: &mut AkVkRenderTarget = resource_get_mut(&mut state.pick.target);
        let pass_: AkVkStatus = ak_vk_target_pass(api,device.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(resource_get(&state.commands).set_layout,resource_get(&state.descriptors).layout);
        let program: AkVkProgram = AkVkProgram(size,1,2,true,true,false,state.reversed,17,cast<U32>(size_of<AkVkSurfacePush>()));
        let vs: Array<U32,2381> = ak_vk_pick_vertex_shader();
        if state.vt.active {
            let fs: Array<U32,1974> = ak_vk_pick_virtual_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
        }
        let fs: Array<U32,525> = ak_vk_pick_fragment_shader();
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
    // including the ID plane after the 18 counter words.
    unsafe fn ak_view_read_ids(state: &AkVkDeferredFrame, ids: &mut Buffer<U32>) -> AkVkStatus {
        let w: USize = cast<USize>(state.post.output.width);
        let h: USize = cast<USize>(state.post.output.height);
        let sw: USize = cast<USize>(state.size.width);
        let sh: USize = cast<USize>(state.size.height);
        let base_: USize = w*h+18;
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
        let previous: AkPost = frame.post.settings;
        return frame.post.output.width == size.width && frame.post.output.height == size.height && frame.reversed == reversed &&
            ak_vk_film_compatible(post,previous) && (!ak_film_active(post) || post.film[6] == previous.film[6]) &&
            (post.enabled && post.values[2] > 0.0) == (previous.enabled && previous.values[2] > 0.0) &&
            ak_akari_enabled(post) == ak_akari_enabled(previous);
    }

    unsafe fn ak_view_gpu_render(gpu: &mut AkViewGpu, output: &mut AkFrameBuffer, ids: &mut Buffer<U32>, world: &AkWorld,
        source: AkRasterCamera, library: &AkMeshLibrary, pick: Bool, force: Bool) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        if len(&gpu.live) == 0 {
            let opened: AkVkStatus = ak_view_open(gpu,size,library,force);
            if opened.result != 0 { return opened; }
        }
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let api: &AkVkApi = &session.loader.api;
        let device: &AkVkDevice = resource_get(&session.device);
        let mut rebuild: Bool = false;
        if len(&session.frames) != 0 {
            let active: &AkVkDeferredFrame = resource_get(&session.frames[0]);
            if !ak_view_compatible(active,size,world.post,source.reversed_z) ||
                (session.generation != library.generation && active.vt.active != ak_vt_wanted(library,false,device.adapter.feedback)) {
                rebuild = true;
            }
        }
        if rebuild { session.frames = buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0); }
        if len(&session.frames) == 0 {
            let mut owner: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,source.reversed_z,0);
            {
                let fresh: &mut AkVkDeferredFrame = resource_get_mut(&mut owner);
                fresh.post.settings = world.post;
                fresh.pick.enabled = true;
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
        if session.generation != library.generation || state.pick.enabled != pick {
            state.akari.history.frame = 0;
            state.post.clock.history.frame = 0;
            state.akari.volume = zero<AkAkariVolume>();
            state.probes.cache = zero<AkProbeCache>();
        }
        if session.generation != library.generation {
            let refreshed: AkVkStatus = ak_vk_deferred_textures(api,device,state,library);
            if refreshed.result != 0 { return refreshed; }
            session.generation = library.generation;
        }
        state.pick.enabled = pick;
        state.post.settings = world.post;
        let start: U64 = ak_prof_clock(output.perf.serial);
        let camera: AkRasterCamera = ak_film_begin(&mut state.post.clock,world,source,cast<USize>(state.size.width),
            cast<USize>(state.size.height),library.canvas_time);
        let mut scene: AkVkScene = ak_vk_scene(world,camera,library,true);
        if scene.status.result != 0 { return scene.status; }
        ak_quality_lod(state.quality,library.policy,&mut scene.gpu);
        ak_probe_pack(&mut scene.gpu.words,&mut state.probes.cache,world,camera,library,state.quality.level);
        ak_vk_akari_pack(&mut scene.gpu.words,world,camera,library,state.size,&mut state.akari.volume,&mut state.akari.history);
        ak_vk_film_pack(&mut scene.gpu.words,world,&state.post.clock);
        let mut order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
        if ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut order.transparent,0); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,true,!state.resident);
        ak_prof_draw_end(&mut output.perf,5,start);
        let result: AkVkStatus = ak_vk_deferred_capture(api,device,state,output,&scene,&order,&plan,camera,library);
        if result.result != 0 { return result; }
        gpu.refine = state.vt.active && state.vt.refine;
        // Let an idle RTGI preview settle after a history reset. The viewport
        // caps refinement at four extra frames and sleeps once it converges.
        let gi: AkPerfRtGi = state.indirect.stats;
        if gi.bytes != 0 && gi.history < 4 && gi.history+1 < gi.limit { gpu.refine = true; }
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
