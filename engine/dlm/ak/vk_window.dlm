module ak.vk_window
import ak.vk_deferred
import ak.vk_swapchain

native {
    record AkVkWindowSwap repr(C) {
        chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy>;
        frames: Buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>;
        cursor: USize; refresh: USize;
        images: Buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>;
        requested: VkExtent2D;
        dirty: Bool;
        reload_textures: Bool; attempted: Bool;
        quality: AkVkQuality; cache: AkVkImageCache;
        rubble_store: Resource<AkVkMemory,ak_vk_memory_destroy>; rubble_cache: AkVkRubbleHistory;
    }

    record AkVkWindow repr(C) {
        loader: AkVkLoader;
        device: Resource<AkVkDevice,ak_vk_device_destroy>;
        surfaces: Buffer<Resource<AkVkSurface,ak_vk_surface_destroy>>;
        swap: Buffer<AkVkWindowSwap>;
        query: AkVkSurfaceQuery;
        wsi: AkVkWsiApi;
        budget: AkFilmBudget; last_frame: U64; limit: U32;
    }

    fn ak_vk_window_store(state: &AkVkWindow) -> Unit {
        let device: &AkVkDevice = resource_get(&state.device);
        unsafe { ak_vk_cache_store(&state.loader.api,device.logical,&device.cache); }
    }

    unsafe fn ak_vk_window_finish(state: &mut AkVkWindow) -> Unit guarantees(NoUnwind) {
        let device: &AkVkDevice = resource_get(&state.device);
        call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
    }

    unsafe fn ak_vk_window_open(out: &mut Buffer<Resource<AkVkWindow,ak_vk_window_finish>>, native_: Array<USize,5>,
        library: &AkMeshLibrary) -> AkVkStatus {
        return ak_vk_window_open_mode(out,native_,library,false);
    }

    unsafe fn ak_vk_window_open_mode(out: &mut Buffer<Resource<AkVkWindow,ak_vk_window_finish>>, native_: Array<USize,5>,
        library: &AkMeshLibrary, inspect: Bool) -> AkVkStatus {
        let mut extension: Utf8 = "VK_KHR_xlib_surface\0";
        if native_[0] == 1 { extension = "VK_KHR_win32_surface\0"; }
        else if native_[0] == 3 { extension = "VK_EXT_headless_surface\0"; }
        else if native_[0] != 2 { return AkVkStatus(-1007,"Vulkan window system"); }
        if len(&library.textures) > 2147483645 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: AkVkApi = loader.api;
        let get_instance: RawFnPtr = os_library_procedure(&loader.library,utf8_bytes("vkGetInstanceProcAddr"));
        let get_device: RawFnPtr = os_library_procedure(&loader.library,utf8_bytes("vkGetDeviceProcAddr"));
        if get_instance == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkGetInstanceProcAddr"); }
        if get_device == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkGetDeviceProcAddr"); }
        let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&api);
        {
            let pending: &mut AkVkDevice = resource_get_mut(&mut owner);
            ak_ray_request(&mut pending.rt,&loader.library,3);
            pending.rt.requested = library.policy.rays;
        }
        let names: Array<Ptr<U8>,2> = array<Array<Ptr<U8>,2>>(data(utf8_bytes("VK_KHR_surface\0")),data(utf8_bytes(extension)));
        let initialized: AkVkStatus = ak_vk_instance_open(&api,resource_get_mut(&mut owner),slice(&names,0,2));
        if initialized.result != 0 { return initialized; }
        let instance: OpaqueHandle = resource_get(&owner).instance;
        let destroy: RawFnPtr = ak_vk_instance_function(get_instance,instance,"vkDestroySurfaceKHR\0");
        if destroy == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkDestroySurfaceKHR"); }
        let mut surface: Resource<AkVkSurface,ak_vk_surface_destroy> = ak_vk_surface_owner(instance,destroy);
        let created: AkVkStatus = ak_vk_native_surface(get_instance,resource_get_mut(&mut surface),native_);
        if created.result != 0 { return created; }
        let query: AkVkSurfaceQuery = ak_vk_surface_query(get_instance,instance,resource_get(&surface).handle_);
        let missing: Utf8 = ak_vk_surface_missing(query);
        if len(utf8_bytes(missing)) != 0 { return AkVkStatus(-1004,missing); }
        let requested: VkExtent2D = VkExtent2D(cast<U32>(native_[3]),cast<U32>(native_[4]));
        let mut dimension: U32 = ak_vk_max_texture(library);
        if ak_vt_wanted(library,false,true) { dimension = 1; }
        let opened: AkVkStatus = ak_vk_logical_open(&api,resource_get_mut(&mut owner),requested,dimension,16,query);
        if opened.result != 0 { return opened; }
        let wsi: AkVkWsiApi = ak_vk_wsi_api(get_device,resource_get(&owner).logical);
        let missing_device: Utf8 = ak_vk_wsi_missing(wsi);
        if len(utf8_bytes(missing_device)) != 0 { return AkVkStatus(-1004,missing_device); }
        let mut surfaces: Buffer<Resource<AkVkSurface,ak_vk_surface_destroy>> = buffer<Resource<AkVkSurface,ak_vk_surface_destroy>>(0);
        push(&mut surfaces,move surface);
        let state: AkVkWindow = AkVkWindow(move loader,move owner,move surfaces,buffer<AkVkWindowSwap>(0),query,wsi,zero<AkFilmBudget>(),0,2);
        push(out,resource(move state));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_window_chain(api: &AkVkApi, device: &AkVkDevice, wsi: AkVkWsiApi, query: AkVkSurfaceQuery,
        live: &mut Buffer<AkVkWindowSwap>, profile: &mut AkProfile, limit: U32, requested: VkExtent2D, reversed: Bool, canvas: Bool, post: AkPost, library: &AkMeshLibrary) -> AkVkStatus {
        if requested.width == 0 || requested.height == 0 { return AkVkStatus(1,"Vulkan window extent"); }
        // Temporal history belongs to consecutive frames and cannot be striped across slots.
        let mut slots: USize = 1;
        if limit >= 2 && (canvas || ((device.rt.requested & 4) == 0 && library.policy.probes == 0 && !ak_akari_enabled(post) && !ak_film_active(post))) { slots = 2; }
        if len(live) != 0 {
            let current: &AkVkWindowSwap = &live[0];
            let active_frame: &AkVkDeferredFrame = resource_get(&current.frames[0]);
            let previous: AkPost = active_frame.post.settings;
            let same_bloom: Bool = (post.enabled && post.values[2] > 0.0) == (previous.enabled && previous.values[2] > 0.0);
            let same_scale: Bool = !ak_film_active(post) || post.film[6] == previous.film[6];
            let same_vt: Bool = !current.reload_textures || active_frame.vt.active == ak_vt_device_wanted(library,canvas,device,slots);
            let same_visibility: Bool = canvas || active_frame.batch.requested == library.policy.visibility;
            if same_visibility && same_vt && len(&current.frames) == slots && same_scale && ak_vk_film_compatible(post,previous) && active_frame.canvas == canvas && active_frame.reversed == reversed && same_bloom && ak_akari_enabled(post) == ak_akari_enabled(previous) && !current.dirty && current.requested.width == requested.width && current.requested.height == requested.height {
                return ak_vk_ok();
            }
        }
        let mut quality: AkVkQuality = zero<AkVkQuality>();
        if !canvas { quality.target = library.policy.target_ns; }
        let desc: AkVkSwapchainDesc = ak_vk_swapchain_desc(api,device,query,requested);
        if desc.status.result != 0 { return desc.status; }
        if len(live) != 0 {
            let idle: I32 = call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
            if idle != 0 { return AkVkStatus(idle,"vkDeviceWaitIdle swapchain"); }
            let done: AkVkStatus = ak_vk_swap_poll(api,&mut live[0],profile,true);
            if done.result != 0 { return done; }
            if live[0].quality.target == quality.target { quality = live[0].quality; }
            *live = buffer<AkVkWindowSwap>(0);
        }

        let mut chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy> = ak_vk_swapchain_owner(api,wsi,device.logical);
        let opened: AkVkStatus = ak_vk_swapchain_open(api,wsi,device,resource_get_mut(&mut chain),query.surface,desc);
        if opened.result != 0 { return opened; }
        let mut handles: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        let listed: AkVkStatus = ak_vk_swapchain_images(wsi,resource_get(&chain),&mut handles);
        if listed.result != 0 { return listed; }
        if slots == 2 {
            let swapchain: &mut AkVkSwapchain = resource_get_mut(&mut chain);
            let second: AkVkStatus = ak_vk_semaphore(wsi,device.logical,&mut swapchain.spare);
            if second.result != 0 { return second; }
        }
        let mut cache: AkVkImageCache = zero<AkVkImageCache>();
        let mut frames: Buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>> =
            buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0);
        for i in 0..slots {
            let mut frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> =
                ak_vk_deferred_owner(api,device,desc.extent,reversed,desc.format.format);
            {
                let ready: &mut AkVkDeferredFrame = resource_get_mut(&mut frame);
                ready.canvas = canvas;
                ready.vt.slots = slots;
                ready.post.settings = post;
            }
            let targets: AkVkStatus = ak_vk_deferred_prepare(api,device,resource_get_mut(&mut frame),library,true);
            if targets.result != 0 { return targets; }
            let setup: AkVkStatus = ak_vk_deferred_textures_cached(api,device,resource_get_mut(&mut frame),library,&mut cache,U32(1) << cast<U32>(i));
            if setup.result != 0 { return setup; }
            push(&mut frames,move frame);
        }
        let mut pass_: OpaqueHandle = ak_vk_null();
        {
            let configured: &AkVkDeferredFrame = resource_get(&frames[0]);
            pass_ = resource_get(&configured.tone).pass_;
        }
        let mut images: Buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>> =
            buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>(0);
        for i in 0..len(&handles) {
            let mut image: Resource<AkVkPresentImage,ak_vk_present_image_destroy> =
                ak_vk_present_image_owner(api,wsi,device.logical,handles[i]);
            let created: AkVkStatus = ak_vk_present_image_open(api,wsi,resource_get_mut(&mut image),pass_,desc);
            if created.result != 0 { return created; }
            push(&mut images,move image);
        }
        push(live,AkVkWindowSwap(move chain,move frames,0,0,move images,requested,false,false,false,quality,move cache,
            ak_vk_memory_owner(api,device),zero<AkVkRubbleHistory>()));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_window_poll(state: &mut AkVkWindow, profile: &mut AkProfile, finish: Bool) -> AkVkStatus {
        if len(&state.swap) == 0 { return ak_vk_ok(); }
        return ak_vk_swap_poll(&state.loader.api,&mut state.swap[0],profile,finish);
    }

    unsafe fn ak_vk_swap_poll(api: &AkVkApi, swap: &mut AkVkWindowSwap, profile: &mut AkProfile, finish: Bool) -> AkVkStatus {
        let mut timeout: U64 = 0;
        if finish { timeout = U64(18446744073709551615); }
        let mut ready: AkVkStatus = ak_vk_ok();
        let slots: USize = len(&swap.frames);
        for i in 0..slots {
            // A reload may span two submissions. Retire the old fence but
            // never feed its requests or exposure into a replacement scene.
            let stale: Bool = swap.reload_textures || (i+slots-swap.cursor)%slots < swap.refresh;
            let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut swap.frames[i]);
            if !frame.pending { continue; }
            let status: AkVkStatus = ak_vk_deferred_retire(api,frame,timeout,!stale);
            if status.result == 0 {
                if frame.perf.serial != 0 { ak_prof_gpu(profile,&frame.perf.gpu); }
                if !stale { ak_quality_sample(&mut swap.quality,frame.submitted_ns,frame.vt.stats.pressure); }
                frame.perf.gpu.status = 0;
            } else if !finish && (status.result == 1 || status.result == 2) {
                if i == swap.cursor { ready = status; }
            } else { return status; }
        }
        return ready;
    }

    unsafe fn ak_vk_swap_frame(api: &AkVkApi, device: &AkVkDevice, wsi: AkVkWsiApi, swap: &mut AkVkWindowSwap,
        world: &AkWorld, view: AkRasterCamera, library: &AkMeshLibrary, hybrid: Bool, layer: &AkUiLayer, profile: &mut AkProfile) -> AkVkStatus {
        let serial: U64 = ak_prof_serial(&*profile);
        let slots: USize = len(&swap.frames);
        let slot: USize = swap.cursor;
        let mut peer: AkPerfMemory = zero<AkPerfMemory>();
        if slots == 2 && serial != 0 {
            let other: &AkVkDeferredFrame = resource_get(&swap.frames[1-slot]);
            ak_vk_frame_allocations(other,&mut peer);
            peer.textures = other.vt.stats;
            peer.shadows.bytes = resource_get(&other.images.shadow).bytes;
        }
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut swap.frames[slot]);
        let mut camera: AkRasterCamera = view;
        camera.tangent_x = camera.tangent_y * cast<F32>(state.post.output.width) / cast<F32>(state.post.output.height);
        state.mesh_cache.height = cast<USize>(state.size.height);
        state.mesh_cache.quality = state.quality.level;
        let ahead: Bool = state.pending;
        let mut scene: AkVkScene = zero<AkVkScene>();
        let mut early: AkPerfDraw = zero<AkPerfDraw>();
        if ahead {
            // Temporal passes share a single history. Build only the host
            // packet while the last submission owns all device allocations.
            // At most one speculative collection per submission, even on a
            // slow GPU. Do not advance the film clock until acquisition.
            if slots != 1 || camera.canvas || swap.attempted || swap.reload_textures || swap.refresh != 0 ||
                !state.mesh_cache.ready { return AkVkStatus(2,"Vulkan frame pending"); }
            swap.attempted = true;
            let collect: U64 = ak_prof_clock(serial);
            state.mesh_cache.ray_shadows = state.rt.active && (library.policy.rays & 1) != 0;
            scene = ak_vk_collect_scene(world,camera,library,true,true,&mut state.mesh_cache);
            if scene.status.result != 0 { return scene.status; }
            ak_prep_end(&mut early.prep,1,collect);
            let fence: U64 = ak_prof_draw_end(&mut early,5,collect);
            // Reuse the completed host work if the previous GPU frame
            // finishes within one short, bounded wait.
            let done: AkVkStatus = ak_vk_deferred_wait(api,state,12000000);
            ak_prof_pacing(profile,serial,0,fence);
            ak_prof_end(profile,8,fence);
            if done.result != 0 {
                if scene.resident_vertices != 0 {
                    state.mesh_cache.ready = true;
                    ak_vk_return_packet(&mut state.mesh_cache,&mut scene);
                }
                return done;
            }
            if state.perf.serial != 0 { ak_prof_gpu(profile,&state.perf.gpu); }
            ak_quality_sample(&mut swap.quality,state.submitted_ns,state.vt.stats.pressure);
            state.perf.gpu.status = 0;
        }
        if serial != 0 { state.perf = early; }
        state.perf.serial = serial;
        state.quality = swap.quality;
        let prep: U64 = ak_prof_clock(serial);
        let ui: AkVkStatus = ak_vk_ui_prepare(api,device,&mut state.ui,layer,state.post.output,state.present_format,resource_get(&state.tone).pass_);
        if ui.result != 0 { return ui; }
        let scale: F32 = state.post.settings.film[6];
        state.post.settings = world.post;
        state.post.settings.film[6] = scale;
        // Clear a slot as soon as it is prepared. A zero-timeout acquire
        // can return NOT_READY repeatedly without advancing the cursor.
        let bit: U32 = U32(1) << cast<U32>(slot);
        if swap.reload_textures {
            swap.refresh = cast<USize>((U32(1) << cast<U32>(slots))-1);
            swap.reload_textures = false;
        }
        if (swap.refresh & cast<USize>(bit)) != 0 {
            for i in 0..len(&state.vt.requests) { state.vt.requests[i] = 0; }
            state.vt.refine = false;
            state.post.focus = 0.0;
            state.akari.history.frame = 0;
            state.post.clock.history.frame = 0;
            state.akari.volume = zero<AkAkariVolume>();
            state.probes.cache = zero<AkProbeCache>();
            let refreshed: AkVkStatus = ak_vk_deferred_textures_cached(api,device,state,library,&mut swap.cache,bit);
            if refreshed.result != 0 { return refreshed; }
            swap.refresh = swap.refresh-cast<USize>(bit);
        }
        let chain: &mut AkVkSwapchain = resource_get_mut(&mut swap.chain);
        let wait: U64 = ak_prof_draw_end(&mut state.perf,4,prep);
        let acquired: AkVkAcquiredImage = ak_vk_acquire(api,wsi,chain);
        ak_prof_pacing(profile,serial,3,wait);
        if acquired.status.result == -1000001004 { swap.dirty = true; }
        if acquired.status.result != 0 && acquired.status.result != 1000001003 {
            if ahead && scene.resident_vertices != 0 {
                state.mesh_cache.ready = true;
                ak_vk_return_packet(&mut state.mesh_cache,&mut scene);
            }
            return acquired.status;
        }
        // An error before submission leaves the acquire semaphore signaled
        // and the image outstanding. Retire this chain before another draw.
        swap.dirty = true;
        let index: USize = cast<USize>(acquired.index);
        if index >= len(&swap.images) { return AkVkStatus(-1007,"Vulkan swapchain image index"); }
        let image: &AkVkPresentImage = resource_get(&swap.images[index]);

        let scene_start: U64 = ak_prof_draw_end(&mut state.perf,8,wait);
        let mut queue: AkVolumeQueue = zero<AkVolumeQueue>();
        camera = ak_film_begin(&mut state.post.clock,world,camera,cast<USize>(state.size.width),cast<USize>(state.size.height),library.canvas_time);
        let mut mark: U64 = ak_prep_end(&mut state.perf.prep,0,scene_start);
        if !ahead {
            state.mesh_cache.ray_shadows = state.rt.active && (library.policy.rays & 1) != 0;
            scene = ak_vk_collect_scene(world,camera,library,true,true,&mut state.mesh_cache);
            mark = ak_prep_end(&mut state.perf.prep,1,mark);
        }
        if scene.status.result != 0 { return scene.status; }
        if !camera.canvas { ak_quality_lod(state.quality,library.policy,&mut scene.gpu); }
        mark = ak_prep_end(&mut state.perf.prep,2,mark);
        mark = ak_probe_pack_timed(&mut scene.gpu.words,&mut state.probes.cache,world,camera,library,state.quality.level,
            &mut state.perf.prep,mark);
        mark = ak_vk_akari_timed(&mut scene.gpu.words,world,camera,library,state.size,&mut state.akari.volume,&mut state.akari.history,
            &mut queue,false,&mut state.perf.prep,mark);
        if !camera.canvas { ak_vk_film_pack(&mut scene.gpu.words,world,&state.post.clock); ak_vk_fsr_pack(&mut scene.gpu.words,&state.post); }
        mark = ak_prep_end(&mut state.perf.prep,12,mark);
        let mut order: AkVkDrawOrder = ak_vk_draw_order(&scene,hybrid || state.akari.bytes != 0);
        if !camera.canvas && ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut order.transparent,0); }
        let first: Bool = !state.resident;
        if first { ak_vk_cache_ready(&swap.cache,&mut state.vt); }
        let plan: AkVkUpload = ak_vk_upload_masked(&scene,library,!camera.canvas,first,slice(&state.vt.ready,0,len(&state.vt.ready)));
        ak_prep_end(&mut state.perf.prep,13,mark);
        ak_prof_draw_end(&mut state.perf,5,scene_start);
        if scene.rubble_at != 0 && swap.rubble_cache.handle_ == ak_vk_null() {
            let made: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut swap.rubble_store),1721360,3,false);
            if made.result != 0 { return made; }
            swap.rubble_cache.handle_ = resource_get(&swap.rubble_store).buffer_;
        }
        state.rubble_cache = swap.rubble_cache;
        let recorded: AkVkStatus = ak_vk_deferred_record(api,device,state,&scene,&order,&plan,camera,library,
            image.image,image.framebuffer,false);
        if recorded.result != 0 { return recorded; }
        if serial != 0 {
            let mut m: AkPerfMemory = ak_vk_profile_memory(&*state,&scene,&plan,&device.adapter);
            m.slots = slots; m.vk = m.vk+peer.vk; m.local = m.local+peer.local; m.host = m.host+peer.host;
            m.images = m.images+peer.images; m.buffers = m.buffers+peer.buffers; m.blocks = m.blocks+peer.blocks;
            if slots == 2 {
                m.shadows.bytes = m.shadows.bytes+peer.shadows.bytes;
                m.textures.limit = m.textures.limit*2;
                let shared: &AkPerfMemory = &swap.cache.shared;
                m.textures.shared_bytes = shared.images;
                m.textures.bytes = m.textures.bytes+peer.textures.bytes-shared.images;
                m.images = m.images-shared.images; m.vk = m.vk-shared.vk;
                m.local = m.local-shared.local; m.host = m.host-shared.host; m.blocks = m.blocks-shared.blocks;
            }
            ak_vk_prof_allocation(&mut m,resource_get(&swap.rubble_store));
            if ahead { m.prepared = state.perf.prep.ns[1]; }
            state.perf.memory = m;
        }
        let sent: AkVkStatus = ak_vk_deferred_submit(api,device,state,chain.available,image.rendered);
        if sent.result != 0 { return sent; }
        swap.rubble_cache.piles = scene.rubble_at != 0;
        swap.rubble_cache.session = scene.rubble_session;
        swap.rubble_cache.revision = scene.rubble_revision;
        swap.rubble_cache.slots = scene.rubble_count;
        swap.rubble_cache.grains = state.grain_mask;
        ak_vk_return_packet(&mut state.mesh_cache,&mut scene);
        swap.attempted = false;
        if first { ak_vk_cache_submitted(&mut swap.cache,&state.vt); }
        if slots == 2 {
            // Acquire semaphores follow submission fences. Present semaphores follow swapchain images.
            let used: OpaqueHandle = chain.available;
            chain.available = chain.spare; chain.spare = used;
            swap.cursor = 1-slot;
        }
        let present: U64 = ak_prof_clock(serial);
        let shown: AkVkStatus = ak_vk_present(wsi,device.present,chain.handle_,acquired.index,image.rendered);
        ak_prof_pacing(profile,serial,4,present);
        ak_prof_draw_end(&mut state.perf,12,present);
        if serial != 0 && (shown.result == 0 || shown.result == 1000001003) { ak_prof_present(profile,os_monotonic_ns()); }
        if serial != 0 { ak_prof_draw(profile,&state.perf); }
        swap.dirty = shown.result != 0 || acquired.status.result == 1000001003;
        return shown;
    }

    fn ak_vk_window_refine(state: &AkVkWindow) -> Bool {
        if len(&state.swap) == 0 { return false; }
        let swap: &AkVkWindowSwap = &state.swap[0];
        for i in 0..len(&swap.frames) {
            let frame: &AkVkDeferredFrame = resource_get(&swap.frames[i]);
            if !frame.pending && frame.sun.refine { return true; }
            if frame.vt.active && !frame.pending && (frame.vt.refine || !frame.resident) { return true; }
        }
        return false;
    }

    unsafe fn ak_vk_window_draw(state: &mut AkVkWindow, size: VkExtent2D, world: &AkWorld, camera: AkRasterCamera,
        library: &AkMeshLibrary, hybrid: Bool) -> AkVkStatus {
        let empty: AkUiLayer = zero<AkUiLayer>();
        return ak_vk_window_draw_ui(state,size,world,camera,library,hybrid,&empty);
    }

    unsafe fn ak_vk_window_draw_ui(state: &mut AkVkWindow, size: VkExtent2D, world: &AkWorld, camera: AkRasterCamera,
        library: &AkMeshLibrary, hybrid: Bool, layer: &AkUiLayer) -> AkVkStatus {
        let mut off: AkProfile = zero<AkProfile>();
        return ak_vk_window_draw_profile(state,size,world,camera,library,hybrid,layer,&mut off);
    }

    unsafe fn ak_vk_window_draw_profile(state: &mut AkVkWindow, size: VkExtent2D, world: &AkWorld, camera: AkRasterCamera,
        library: &AkMeshLibrary, hybrid: Bool, layer: &AkUiLayer, profile: &mut AkProfile) -> AkVkStatus {
        let start: U64 = ak_prof_start(&*profile);
        let ready: AkVkStatus = ak_vk_window_poll(state,profile,false);
        let current: U64 = ak_prof_serial(&*profile);
        ak_prof_pacing(profile,current,0,start);
        ak_prof_end(profile,8,start);
        if ready.result != 0 {
            if (ready.result != 1 && ready.result != 2) || len(&state.swap) == 0 || camera.canvas ||
                state.swap[0].attempted || len(&state.swap[0].frames) != 1 || state.swap[0].dirty ||
                state.swap[0].reload_textures || state.swap[0].requested.width != size.width ||
                state.swap[0].requested.height != size.height { return ready; }
        }
        let setup: U64 = ak_prof_start(&*profile);
        let device: &AkVkDevice = resource_get(&state.device);
        let api: &AkVkApi = &state.loader.api;
        let mut post: AkPost = world.post;
        if !camera.canvas {
            if ak_fsr_mode(post) != 0 { post.film[6] = ak_fsr_scale(post); }
            else { post.film[6] = ak_film_scale(&mut state.budget,post); }
            // Preserve a scene's own Film controller and its authored floor.
            if ak_fsr_mode(post) == 0 && ak_film_active(world.post) && post.film[8] <= 0.0 && len(&state.swap) != 0 {
                let step: USize = state.swap[0].quality.level;
                if step >= 2 {
                    let scaled: F32 = post.film[6]-0.0625*cast<F32>(step-1);
                    post.film[6] = ak_geo_max_scalar(scaled,ak_geo_min_scalar(post.film[7],post.film[6]));
                }
            }
        }
        let recreated: AkVkStatus = ak_vk_window_chain(api,device,state.wsi,state.query,&mut state.swap,profile,state.limit,size,camera.reversed_z,camera.canvas,post,library);
        if recreated.result != 0 { return recreated; }
        ak_prof_end(profile,15,setup);
        let outcome: AkVkStatus = ak_vk_swap_frame(api,device,state.wsi,&mut state.swap[0],world,camera,library,hybrid,layer,profile);
        if outcome.result == 0 && !camera.canvas && ak_film_active(post) && post.film[8] > 0.0 {
            let now: U64 = os_monotonic_ns();
            if state.last_frame != 0 && now-state.last_frame < 250000000 { ak_film_cost(&mut state.budget,now-state.last_frame); }
            state.last_frame = now;
        }
        return outcome;
    }
}
