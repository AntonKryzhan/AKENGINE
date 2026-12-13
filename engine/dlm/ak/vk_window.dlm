module ak.vk_window
import ak.vk_deferred
import ak.vk_swapchain

native {
    record AkVkWindowSwap repr(C) {
        chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy>;
        frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish>;
        images: Buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>;
        requested: VkExtent2D;
        dirty: Bool;
        reload_textures: Bool;
    }

    record AkVkWindow repr(C) {
        loader: AkVkLoader;
        device: Resource<AkVkDevice,ak_vk_device_destroy>;
        surface: Resource<AkVkSurface,ak_vk_surface_destroy>;
        swap: Buffer<AkVkWindowSwap>;
        query: AkVkSurfaceQuery;
        wsi: AkVkWsiApi;
        budget: AkFilmBudget; last_frame: U64;
    }

    unsafe fn ak_vk_window_finish(state: &mut AkVkWindow) -> Unit guarantees(NoUnwind) {
        let device: &AkVkDevice = resource_get(&state.device);
        call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
    }

    unsafe fn ak_vk_window_open(out: &mut Buffer<Resource<AkVkWindow,ak_vk_window_finish>>, native_: Array<USize,5>,
        library: &AkMeshLibrary) -> AkVkStatus {
        let mut extension: Utf8 = "VK_KHR_xlib_surface\0";
        if native_[0] == 1 { extension = "VK_KHR_win32_surface\0"; }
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
        let opened: AkVkStatus = ak_vk_logical_open(&api,resource_get_mut(&mut owner),requested,ak_vk_max_texture(library),16,query);
        if opened.result != 0 { return opened; }
        let wsi: AkVkWsiApi = ak_vk_wsi_api(get_device,resource_get(&owner).logical);
        let missing_device: Utf8 = ak_vk_wsi_missing(wsi);
        if len(utf8_bytes(missing_device)) != 0 { return AkVkStatus(-1004,missing_device); }
        let state: AkVkWindow = AkVkWindow(move loader,move owner,move surface,buffer<AkVkWindowSwap>(0),query,wsi,zero<AkFilmBudget>(),0);
        push(out,resource(move state));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_window_chain(api: &AkVkApi, device: &AkVkDevice, wsi: AkVkWsiApi, query: AkVkSurfaceQuery,
        live: &mut Buffer<AkVkWindowSwap>, requested: VkExtent2D, reversed: Bool, canvas: Bool, post: AkPost, library: &AkMeshLibrary) -> AkVkStatus {
        if requested.width == 0 || requested.height == 0 { return AkVkStatus(1,"Vulkan window extent"); }
        if len(live) != 0 {
            let current: &AkVkWindowSwap = &live[0];
            let active_frame: &AkVkDeferredFrame = resource_get(&current.frame);
            let previous: AkPost = active_frame.post.settings;
            let same_bloom: Bool = (post.enabled && post.values[2] > 0.0) == (previous.enabled && previous.values[2] > 0.0);
            let same_scale: Bool = !ak_film_active(post) || post.film[6] == previous.film[6];
            if same_scale && ak_vk_film_compatible(post,previous) && active_frame.canvas == canvas && active_frame.reversed == reversed && same_bloom && ak_akari_enabled(post) == ak_akari_enabled(previous) && !current.dirty && current.requested.width == requested.width && current.requested.height == requested.height {
                return ak_vk_ok();
            }
        }
        let desc: AkVkSwapchainDesc = ak_vk_swapchain_desc(api,device,query,requested);
        if desc.status.result != 0 { return desc.status; }
        if len(live) != 0 {
            let idle: I32 = call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
            if idle != 0 { return AkVkStatus(idle,"vkDeviceWaitIdle swapchain"); }
            *live = buffer<AkVkWindowSwap>(0);
        }

        let mut chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy> = ak_vk_swapchain_owner(api,wsi,device.logical);
        let opened: AkVkStatus = ak_vk_swapchain_open(api,wsi,device,resource_get_mut(&mut chain),query.surface,desc);
        if opened.result != 0 { return opened; }
        let mut handles: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        let listed: AkVkStatus = ak_vk_swapchain_images(wsi,resource_get(&chain),&mut handles);
        if listed.result != 0 { return listed; }
        let mut frame: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> =
            ak_vk_deferred_owner(api,device,desc.extent,reversed,desc.format.format);
        {
            let ready: &mut AkVkDeferredFrame = resource_get_mut(&mut frame);
            ready.canvas = canvas;
            ready.post.settings = post;
        }
        let setup: AkVkStatus = ak_vk_deferred_setup(api,device,resource_get_mut(&mut frame),library);
        if setup.result != 0 { return setup; }
        let mut pass_: OpaqueHandle = ak_vk_null();
        {
            let configured: &AkVkDeferredFrame = resource_get(&frame);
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
        push(live,AkVkWindowSwap(move chain,move frame,move images,requested,false,false));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_window_poll(state: &mut AkVkWindow, profile: &mut AkProfile, finish: Bool) -> AkVkStatus {
        if len(&state.swap) == 0 { return ak_vk_ok(); }
        let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut state.swap[0].frame);
        if frame.perf.gpu.status != 2 { return ak_vk_ok(); }
        let mut timeout: U64 = 0;
        if finish { timeout = U64(18446744073709551615); }
        let status: AkVkStatus = ak_vk_deferred_wait(&state.loader.api,frame,timeout);
        if status.result == 0 {
            ak_prof_gpu(profile,&frame.perf.gpu);
            frame.perf.gpu.status = 0;
        }
        return status;
    }

    unsafe fn ak_vk_swap_frame(api: &AkVkApi, device: &AkVkDevice, wsi: AkVkWsiApi, swap: &mut AkVkWindowSwap,
        world: &AkWorld, view: AkRasterCamera, library: &AkMeshLibrary, hybrid: Bool, layer: &AkUiLayer, profile: &mut AkProfile) -> AkVkStatus {
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut swap.frame);
        let waited: AkVkStatus = ak_vk_deferred_wait(api,state,0);
        if waited.result != 0 { return waited; }
        let serial: U64 = ak_prof_serial(&*profile);
        if serial != 0 { state.perf = zero<AkPerfDraw>(); }
        state.perf.serial = serial;
        let prep: U64 = ak_prof_clock(serial);
        let ui: AkVkStatus = ak_vk_ui_prepare(api,device,&mut state.ui,layer,state.post.output,state.present_format,resource_get(&state.tone).pass_);
        if ui.result != 0 { return ui; }
        let scale: F32 = state.post.settings.film[6];
        state.post.settings = world.post;
        state.post.settings.film[6] = scale;
        if swap.reload_textures {
            state.akari.history.frame = 0;
            state.post.clock.history.frame = 0;
            state.akari.volume = zero<AkAkariVolume>();
            let refreshed: AkVkStatus = ak_vk_deferred_textures(api,device,state,library);
            if refreshed.result != 0 { return refreshed; }
            swap.reload_textures = false;
        }
        let chain: &mut AkVkSwapchain = resource_get_mut(&mut swap.chain);
        let wait: U64 = ak_prof_draw_end(&mut state.perf,4,prep);
        let acquired: AkVkAcquiredImage = ak_vk_acquire(api,wsi,chain);
        if acquired.status.result == -1000001004 { swap.dirty = true; }
        if acquired.status.result != 0 && acquired.status.result != 1000001003 { return acquired.status; }
        let index: USize = cast<USize>(acquired.index);
        if index >= len(&swap.images) { return AkVkStatus(-1007,"Vulkan swapchain image index"); }
        let image: &AkVkPresentImage = resource_get(&swap.images[index]);

        let scene_start: U64 = ak_prof_draw_end(&mut state.perf,8,wait);
        let mut camera: AkRasterCamera = view;
        camera.tangent_x = camera.tangent_y * cast<F32>(state.post.output.width) / cast<F32>(state.post.output.height);
        camera = ak_film_begin(&mut state.post.clock,world,camera,cast<USize>(state.size.width),cast<USize>(state.size.height),library.canvas_time);
        let mut scene: AkVkScene = ak_vk_scene(world,camera,library,true);
        if scene.status.result != 0 { return scene.status; }
        ak_vk_akari_pack(&mut scene.gpu.words,world,camera,library,state.size,&mut state.akari.volume,&mut state.akari.history);
        if !camera.canvas { ak_vk_film_pack(&mut scene.gpu.words,world,&state.post.clock); }
        let mut order: AkVkDrawOrder = ak_vk_draw_order(&scene,hybrid || state.akari.bytes != 0);
        if !camera.canvas && ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut order.transparent,0); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,!camera.canvas,!state.resident);
        ak_prof_draw_end(&mut state.perf,5,scene_start);
        let recorded: AkVkStatus = ak_vk_deferred_record(api,device,state,&scene,&order,&plan,camera,library,
            image.image,image.framebuffer);
        if recorded.result != 0 { return recorded; }
        if serial != 0 { state.perf.memory = ak_vk_profile_memory(&*state,&scene,&plan); }
        let sent: AkVkStatus = ak_vk_deferred_submit(api,device,state,chain.available,image.rendered);
        if sent.result != 0 { return sent; }
        let present: U64 = ak_prof_clock(serial);
        let shown: AkVkStatus = ak_vk_present(wsi,device.present,chain.handle_,acquired.index,image.rendered);
        ak_prof_draw_end(&mut state.perf,12,present);
        if serial != 0 { ak_prof_draw(profile,&state.perf); }
        if shown.result == -1000001004 || shown.result == 1000001003 || acquired.status.result == 1000001003 {
            swap.dirty = true;
        }
        return shown;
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
        ak_prof_end(profile,8,start);
        if ready.result != 0 { return ready; }
        let setup: U64 = ak_prof_start(&*profile);
        let device: &AkVkDevice = resource_get(&state.device);
        let api: &AkVkApi = &state.loader.api;
        let mut post: AkPost = world.post;
        if !camera.canvas { post.film[6] = ak_film_scale(&mut state.budget,post); }
        let recreated: AkVkStatus = ak_vk_window_chain(api,device,state.wsi,state.query,&mut state.swap,size,camera.reversed_z,camera.canvas,post,library);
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
