module ak.editor.present
import ak.vk_window
import ak.editor.commands
import ak.editor.pick_shaders

native {
    record AkScreenSlot repr(C) {
        ui: Resource<AkVkMemory,ak_vk_memory_destroy>;
        ui_map: Resource<AkVkMapping,ak_vk_unmap>;
        commands: Resource<AkVkFrame,ak_vk_frame_destroy>;
        descriptor: OpaqueHandle; capacity: U64; small: USize; retained: Buffer<U32>;
        queued: Bool; index: U32; serial: U64;
    }

    record AkEditorScreen repr(C) {
        chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy>;
        hit: Resource<AkVkMemory,ak_vk_memory_destroy>;
        hit_map: Resource<AkVkMapping,ak_vk_unmap>;
        commands: Resource<AkVkFrame,ak_vk_frame_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        overlay: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        images: Buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>;
        ring: Buffer<AkScreenSlot>; head: USize; count: USize;
        requested: VkExtent2D; desc: AkVkSwapchainDesc;
        dirty: Bool; reading: Bool; object: U32;
    }

    record AkViewSession repr(C) {
        host: Buffer<Resource<AkVkWindow,ak_vk_window_finish>>;
        frames: Buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>;
        screens: Buffer<AkEditorScreen>;
        scopes: Buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>;
        generation: U64; device: OpaqueHandle; idle: FnPtr<OpaqueHandle,I32>;
        physics_: AkVkPhysics;
    }

    record AkViewGpu repr(C) {
        live: Buffer<Resource<AkViewSession,ak_view_finish>>;
        disabled: Bool; software: Bool; refine: Bool; builds: U64;
        failure: AkVkStatus; adapter: Array<U8,256>;
        heap: U64; rt_supported: Bool; gi_supported: Bool; rt_enabled: Bool;
        native_: Array<USize,5>; presents: U64; picks: U64; chains: U64; defer_present: Bool;
        ahead: Bool; limit: U32; ui_bytes: U64; ui_quads: USize;
    }

    unsafe fn ak_view_finish(state: &mut AkViewSession) -> Unit guarantees(NoUnwind) {
        call_trusted(vkDeviceWaitIdle,state.idle,state.device);
    }

    unsafe fn ak_screen_detach(screens: &Buffer<AkEditorScreen>, device: OpaqueHandle, idle: FnPtr<OpaqueHandle,I32>) -> Unit {
        // A composite may still be sampling the old display and object images.
        if len(screens) != 0 && ((*screens)[0].count != 0 || (*screens)[0].reading) {
            call_trusted(vkDeviceWaitIdle,idle,device);
        }
    }

    unsafe fn ak_screen_pipeline(api: &AkVkApi, device: &AkVkDevice, screen: &mut AkEditorScreen) -> AkVkStatus {
        let f: &mut AkVkFrame = resource_get_mut(&mut screen.commands);
        let target: &mut AkVkRenderTarget = resource_get_mut(&mut screen.target);
        let size: VkExtent2D = screen.desc.extent;
        let entries: Array<VkDescriptorSetLayoutBinding,3> = array<Array<VkDescriptorSetLayoutBinding,3>>(
            VkDescriptorSetLayoutBinding(0,1,1,16,null<OpaqueHandle>()),VkDescriptorSetLayoutBinding(1,1,1,16,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(2,7,1,17,null<OpaqueHandle>()));
        let mut status: AkVkStatus = ak_vk_create_commands(api,device,f);
        if status.result != 0 { return status; }
        status = ak_vk_set_layout(api,device.logical,slice(&entries,0,3),&mut f.set_layout);
        if status.result != 0 { return status; }
        let nearest: I32 = ak_vk_sampler(api,device.logical,true,0,&mut f.clamp_sampler);
        if nearest != 0 { return AkVkStatus(nearest,"vkCreateSampler editor IDs"); }
        status = ak_vk_descriptor_pool(api,f,2,4,2);
        if status.result != 0 { return status; }
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(
            VkAttachmentDescription(0,screen.desc.format.format,1,1,0,2,1,0,1000001002));
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(f.set_layout);
        status = ak_vk_target_pass(api,device.logical,size,slice(&attachments,0,1),slice(&sets,0,0),1,0,
            &mut target.pass_,&mut target.framebuffer);
        if status.result != 0 { return status; }
        let vertex: Array<U32,620> = ak_vk_editor_vertex_shader();
        let fragment: Array<U32,3270> = ak_vk_editor_present_shader();
        status = ak_vk_target_program(api,target,slice(&sets,0,1),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,1,0,false,false,false,false,17,112));
        if status.result != 0 { return status; }
        // Both pipelines share the pass and layout. Only UI primitives need blending.
        let overlay: &mut AkVkRenderTarget = resource_get_mut(&mut screen.overlay);
        let vs: Array<U32,732> = ak_vk_paint_vertex_shader();
        let fs: Array<U32,1076> = ak_vk_paint_fragment_shader();
        status = ak_vk_shader_module(api,device.logical,slice(&vs,0,len(&vs)),&mut overlay.vertex);
        if status.result != 0 { return status; }
        status = ak_vk_shader_module(api,device.logical,slice(&fs,0,len(&fs)),&mut overlay.fragment);
        if status.result != 0 { return status; }
        let info: AkVkGraphicsInfo = AkVkGraphicsInfo(size,target.pass_,target.layout,overlay.vertex,overlay.fragment,
            0,1,false,false,true,false);
        return ak_vk_graphics_pipeline(api,device.logical,device.cache.handle_,info,&mut overlay.pipeline);
    }

    unsafe fn ak_screen_open(host: &AkVkWindow, list: &mut Buffer<AkEditorScreen>, size: VkExtent2D, limit: U32) -> AkVkStatus {
        let api: &AkVkApi = &host.loader.api;
        let device: &AkVkDevice = resource_get(&host.device);
        if size.width == 0 || size.height == 0 { return AkVkStatus(1,"Editor suspended"); }
        if len(list) != 0 && ((*list)[0].count != 0 || (*list)[0].reading) { return AkVkStatus(2,"Editor resize pending"); }
        let desc: AkVkSwapchainDesc = ak_vk_surface_desc(api,device,host.query,size,true);
        if desc.status.result != 0 { return desc.status; }
        if len(list) != 0 {
            let idle: I32 = call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
            if idle != 0 { return AkVkStatus(idle,"vkDeviceWaitIdle editor resize"); }
            *list = buffer<AkEditorScreen>(0);
        }
        let mut chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy> = ak_vk_swapchain_owner(api,host.wsi,device.logical);
        let mut status: AkVkStatus = ak_vk_swapchain_open(api,host.wsi,device,resource_get_mut(&mut chain),host.query.surface,desc);
        if status.result != 0 { return status; }
        let mut handles: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_swapchain_images(host.wsi,resource_get(&chain),&mut handles);
        if status.result != 0 { return status; }
        let mut hit: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        status = ak_vk_buffer(api,device,resource_get_mut(&mut hit),4,2,true);
        if status.result != 0 { return status; }
        let mut download: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,resource_get(&hit));
        status = ak_vk_map(api,resource_get_mut(&mut download));
        if status.result != 0 { return status; }
        let mut slots: USize = 1;
        if limit != 1 && len(&handles) > 1 {
            let inner: &mut AkVkSwapchain = resource_get_mut(&mut chain);
            status = ak_vk_semaphore(host.wsi,device.logical,&mut inner.spare);
            if status.result != 0 { return status; }
            slots = 2;
        }
        let mut screen: AkEditorScreen = AkEditorScreen(move chain,move hit,move download,
            ak_vk_frame_owner(api,device),ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),
            buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>(0),buffer<AkScreenSlot>(0),0,0,size,desc,false,false,0);
        status = ak_screen_pipeline(api,device,&mut screen);
        if status.result != 0 { return status; }
        for i in 0..slots {
            let shared: &AkVkFrame = resource_get(&screen.commands);
            let mut slot: AkScreenSlot = AkScreenSlot(ak_vk_memory_owner(api,device),
                resource(ak_vk_mapping(api,device.logical,ak_vk_null())),ak_vk_frame_owner(api,device),ak_vk_null(),0,0,buffer<U32>(0),false,0,0);
            status = ak_vk_create_commands(api,device,resource_get_mut(&mut slot.commands));
            if status.result != 0 { return status; }
            let code: I32 = ak_vk_one_descriptor_set(api,shared,shared.set_layout,&mut slot.descriptor);
            if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets editor"); }
            push(&mut screen.ring,move slot);
        }
        let pass_: OpaqueHandle = resource_get(&screen.target).pass_;
        for i in 0..len(&handles) {
            let mut image: Resource<AkVkPresentImage,ak_vk_present_image_destroy> =
                ak_vk_present_image_owner(api,host.wsi,device.logical,handles[i]);
            status = ak_vk_present_image_open(api,host.wsi,resource_get_mut(&mut image),pass_,desc);
            if status.result != 0 { return status; }
            push(&mut screen.images,move image);
        }
        push(list,move screen);
        return ak_vk_ok();
    }

    // Only resize an idle slot. Short visits to a pixel-based tool should
    // neither pin a full window buffer forever nor cause allocation churn.
    unsafe fn ak_screen_reserve(api: &AkVkApi, device: &AkVkDevice, slot: &mut AkScreenSlot, bytes: U64) -> AkVkStatus {
        let limit: U64 = cast<U64>(device.adapter.storage_range);
        if bytes == 0 || bytes > limit { return AkVkStatus(-1003,"Editor canvas storage range"); }
        if bytes <= slot.capacity {
            if slot.capacity <= 65536 || bytes*4 >= slot.capacity { slot.small = 0; return ak_vk_ok(); }
            slot.small = slot.small+1;
            if slot.small < 8 { return ak_vk_ok(); }
        }
        let mut capacity: U64 = (bytes+65535)/65536*65536;
        if capacity > limit { capacity = limit; }
        let mut memory: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let allocated: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut memory),capacity,32,true);
        if allocated.result != 0 {
            if bytes <= slot.capacity && (allocated.result == -1 || allocated.result == -2) { slot.small = 0; return ak_vk_ok(); }
            return allocated;
        }
        let mut mapped: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,resource_get(&memory));
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut mapped));
        if status.result != 0 {
            if bytes <= slot.capacity && (status.result == -1 || status.result == -2 || status.result == -5) {
                slot.small = 0;
                return ak_vk_ok();
            }
            return status;
        }
        slot.ui_map = move mapped;
        slot.ui = move memory;
        resize(&mut slot.retained,0);
        slot.capacity = capacity;
        slot.small = 0;
        ak_vk_ssbo_descriptor(api,device.logical,slot.descriptor,2,resource_get(&slot.ui).buffer_,capacity);
        return ak_vk_ok();
    }

    // Never read from write-combined device memory. Compare compact frames on
    // the host and reuse the exact slot contents when the scene alone changed.
    fn ak_screen_same(last: &Buffer<U32>, batch: &AkPaintBatch) -> Bool {
        let n: USize = len(&batch.draws);
        if len(last) != n+len(&batch.atlas) { return false; }
        return ak_screen_words_equal(last,0,&batch.draws) && ak_screen_words_equal(last,n,&batch.atlas);
    }

    fn ak_screen_words_equal(last: &Buffer<U32>, offset: USize, src: &Buffer<U32>) -> Bool {
        let blocks: USize = len(src)/16;
        for b in 0..blocks {
            let a: Simd<U32,16> = simd_load(last,offset+b*16);
            let v: Simd<U32,16> = simd_load(src,b*16);
            if mask_any(a != v) { return false; }
        }
        for i in (blocks*16)..len(src) { if (*last)[offset+i] != (*src)[i] { return false; } }
        return true;
    }

    unsafe fn ak_screen_begin(api: &AkVkApi, f: &AkVkFrame) -> AkVkStatus {
        let reset: I32 = call_trusted(vkResetCommandPool,api.resetCommandPool,f.logical,f.pool,0);
        if reset != 0 { return AkVkStatus(reset,"vkResetCommandPool editor"); }
        let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        return AkVkStatus(call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,f.commands,as_raw(borrowed_ptr(&begin))),"vkBeginCommandBuffer editor");
    }

    unsafe fn ak_screen_submit(api: &AkVkApi, device: &AkVkDevice, f: &AkVkFrame, acquire: OpaqueHandle, signal: OpaqueHandle) -> AkVkStatus {
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,f.commands);
        if ended != 0 { return AkVkStatus(ended,"vkEndCommandBuffer editor"); }
        let reset: I32 = call_trusted(vkResetFences,api.resetFences,device.logical,1,as_raw(borrowed_ptr(&f.fence)));
        if reset != 0 { return AkVkStatus(reset,"vkResetFences editor"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4;
        info.commandBufferCount = 1;
        info.pCommandBuffers = as_raw(borrowed_ptr(&f.commands));
        let stage: U32 = 0x10000;
        if acquire != ak_vk_null() {
            info.waitSemaphoreCount = 1;
            info.pWaitSemaphores = as_raw(borrowed_ptr(&acquire));
            info.pWaitDstStageMask = as_raw(borrowed_ptr(&stage));
            info.signalSemaphoreCount = 1;
            info.pSignalSemaphores = as_raw(borrowed_ptr(&signal));
        }
        return AkVkStatus(call_trusted(vkQueueSubmit,api.queueSubmit,device.queue,1,as_raw(borrowed_ptr(&info)),f.fence),"vkQueueSubmit editor");
    }

    // Attribute a deferred WSI call to its original draw, even across Play ticks.
    fn ak_screen_time(p: &mut AkProfile, serial: U64, started: U64) -> Unit {
        if serial == 0 || !p.active || p.frozen { return; }
        let i: USize = cast<USize>((serial-1)%240);
        if i >= len(&p.samples) || p.samples[i].serial != serial { return; }
        let ns: U64 = saturating_sub(os_monotonic_ns(),started);
        let work: U64 = p.samples[i].work;
        p.samples[i].cpu[12] = saturating_add(p.samples[i].cpu[12],ns);
        p.samples[i].work = saturating_add(work,ns);
        if work <= p.budget && p.samples[i].device <= p.budget && p.samples[i].work > p.budget { p.slow = p.slow+1; }
        ak_prof_span(p,AkPerfSpan(started,ns,serial,12,false));
    }

    // Wait on the oldest outstanding work for at most one input slice.
    // The regular poll remains the sole owner of retirement, errors and Present.
    fn ak_screen_wait(gpu: &AkViewGpu) -> Bool {
        if gpu.native_[0] == 0 || len(&gpu.live) == 0 { return false; }
        unsafe {
            let session: &AkViewSession = resource_get(&gpu.live[0]);
            let mut fence: OpaqueHandle = ak_vk_null();
            if len(&session.screens) != 0 {
                let screen: &AkEditorScreen = &session.screens[0];
                if screen.reading { fence = resource_get(&screen.commands).fence; }
                else if screen.count != 0 { fence = resource_get(&screen.ring[screen.head].commands).fence; }
            }
            if fence == ak_vk_null() && len(&session.frames) != 0 {
                let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                if frame.pending { fence = resource_get(&frame.commands).fence; }
            }
            if fence == ak_vk_null() { return false; }
            let host: &AkVkWindow = resource_get(&session.host[0]);
            let device: &AkVkDevice = resource_get(&host.device);
            call_trusted(vkWaitForFences,host.loader.api.waitForFences,device.logical,1,as_raw(borrowed_ptr(&fence)),1,1000000);
            return true;
        }
    }

    unsafe fn ak_screen_poll(gpu: &mut AkViewGpu, profile: &mut AkProfile) -> AkVkStatus {
        gpu.ahead = false;
        if gpu.native_[0] == 0 || len(&gpu.live) == 0 { return ak_vk_ok(); }
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let api: &AkVkApi = &host.loader.api;
        let mut ready: AkVkStatus = ak_vk_ok();
        if len(&session.frames) != 0 {
            let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
            if frame.pending {
                ready = ak_vk_deferred_wait(api,frame,0);
                if ready.result == 0 {
                    if frame.perf.serial != 0 { ak_prof_gpu(profile,&frame.perf.gpu); }
                    ak_quality_sample(&mut frame.quality,frame.submitted_ns,frame.vt.stats.pressure);
                    if frame.sun.refine || (frame.vt.active && frame.vt.refine) { gpu.refine = true; }
                } else if ready.result != 1 && ready.result != 2 { return ready; }
            }
        }
        if len(&session.screens) != 0 {
            let screen: &mut AkEditorScreen = &mut session.screens[0];
            if screen.reading {
                let f: &AkVkFrame = resource_get(&screen.commands);
                let code: I32 = call_trusted(vkWaitForFences,api.waitForFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)),1,0);
                if code != 0 { return AkVkStatus(code,"Editor pick fence"); }
                let synced: AkVkStatus = ak_vk_mapped_sync(api,resource_get(&screen.hit),true);
                if synced.result != 0 { return synced; }
                let data_: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&screen.hit_map).address_),1);
                screen.object = data_[0];
                screen.reading = false;
            }
            // Retire in submit order, including when a newer scene is still rendering.
            let depth: USize = len(&screen.ring);
            while screen.count != 0 {
                let slot: &mut AkScreenSlot = &mut screen.ring[screen.head];
                let f: &AkVkFrame = resource_get(&slot.commands);
                let code: I32 = call_trusted(vkWaitForFences,api.waitForFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)),1,0);
                if code != 0 {
                    gpu.ahead = ready.result == 0 && screen.count < depth && !screen.dirty && gpu.limit != 1;
                    return AkVkStatus(code,"Editor composite fence");
                }
                screen.count = screen.count-1;
                screen.head = (screen.head+1)%depth;
                if slot.queued {
                    slot.queued = false;
                    let chain: OpaqueHandle = resource_get(&screen.chain).handle_;
                    let semaphore: OpaqueHandle = resource_get(&screen.images[cast<USize>(slot.index)]).rendered;
                    let started: U64 = ak_prof_clock(slot.serial);
                    let shown: AkVkStatus = ak_vk_present(host.wsi,resource_get(&host.device).present,chain,slot.index,semaphore);
                    ak_prof_pacing(profile,slot.serial,4,started);
                    ak_screen_time(profile,slot.serial,started);
                    screen.dirty = screen.dirty || shown.result == -1000001004 || shown.result == 1000001003;
                    if shown.result != 0 && shown.result != 1000001003 { return shown; }
                    gpu.presents = gpu.presents+1;
                    if profile.active { ak_prof_deferred_present(profile,slot.serial,os_monotonic_ns()); }
                }
            }
        }
        return ready;
    }

    // Only the requested texel leaves the GPU. Events are dispatched in order
    // after a zero-timeout fence poll, while the originating camera is current.
    unsafe fn ak_screen_pick(gpu: &mut AkViewGpu, x: USize, y: USize) -> AkVkStatus {
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let screen: &mut AkEditorScreen = &mut session.screens[0];
        let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        let w: USize = cast<USize>(frame.post.output.width);
        let h: USize = cast<USize>(frame.post.output.height);
        if x >= w || y >= h || screen.reading || screen.count != 0 || frame.pending { return AkVkStatus(-1003,"Editor pick state"); }
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let api: &AkVkApi = &host.loader.api;
        let f: &AkVkFrame = resource_get(&screen.commands);
        let src: OpaqueHandle = resource_get(&frame.pick.image).image;
        let dst: OpaqueHandle = resource_get(&screen.hit).buffer_;
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        let mut graph: AkVkGraph = zero<AkVkGraph>();
        let image: USize = ak_vk_graph_image_import(&mut graph,src,1,1,sampled);
        let buffer_: USize = ak_vk_graph_buffer(&mut graph,dst,zero<AkVkAccess>());
        ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,image,AkVkAccess(0x1000,0x800,6,false,true));
        ak_vk_graph_use(&mut graph,buffer_,AkVkAccess(0x1000,0x1000,0,true,false));
        ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,image,sampled);
        ak_vk_graph_use(&mut graph,buffer_,AkVkAccess(0x4000,0x2000,0,false,true));
        let plan: AkVkGraphPlan = ak_vk_graph_compile(&graph);
        if plan.status.result != 0 { return plan.status; }
        let start: AkVkStatus = ak_screen_begin(api,f);
        if start.result != 0 { return start; }
        ak_vk_graph_transition(api,f.commands,&plan,plan.steps[0]);
        let offset: VkOffset3D = VkOffset3D(cast<I32>((2*x+1)*cast<USize>(frame.size.width)/(2*w)),
            cast<I32>((2*y+1)*cast<USize>(frame.size.height)/(2*h)),0);
        let copy: VkBufferImageCopy = VkBufferImageCopy(0,0,0,VkImageSubresourceLayers(1,0,0,1),offset,VkExtent3D(1,1,1));
        call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,f.commands,src,6,dst,1,as_raw(borrowed_ptr(&copy)));
        ak_vk_graph_transition(api,f.commands,&plan,plan.steps[1]);
        let sent: AkVkStatus = ak_screen_submit(api,resource_get(&host.device),f,ak_vk_null(),ak_vk_null());
        if sent.result == 0 { screen.reading = true; gpu.picks = gpu.picks+1; }
        return sent;
    }

    fn ak_screen_push(size: VkExtent2D, desc: AkVkSwapchainDesc, vp: AkRect, view: AkView, grid: Bool, selected: U32) -> Array<U32,28> {
        let camera: AkRasterCamera = ak_view_camera(view);
        let q: AkQuat = ak_view_rotation(view);
        let right: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0));
        let up: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let front: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let mut spacing: F32 = 0.0;
        if grid && vp.h > 0 {
            spacing = 0.015625;
            let units: F32 = ak_view_units(view,cast<F32>(vp.h));
            while spacing < 24.0*units { spacing = spacing*2.0; }
        }
        let mut origin: AkVec3 = ak_world_relative(camera.position,view.focus,1024.0);
        origin.x = origin.x+cast<F32>(view.focus.x);
        origin.z = origin.z+cast<F32>(view.focus.z);
        let mut srgb: U32 = 1;
        if desc.format.format == 37 || desc.format.format == 44 { srgb = 0; }
        return array<Array<U32,28>>(cast<U32>(vp.x),cast<U32>(vp.y),cast<U32>(vp.w),cast<U32>(vp.h),
            size.width,size.height,selected,srgb,bits(origin.x),bits(origin.y),bits(origin.z),bits(spacing),
            bits(right.x),bits(right.y),bits(right.z),bits(camera.tangent_y),bits(up.x),bits(up.y),bits(up.z),bits(camera.near),
            bits(front.x),bits(front.y),bits(front.z),bits(ak_geo_min_scalar(camera.far,7.0*view.distance)),
            desc.extent.width,desc.extent.height,0,0);
    }

    unsafe fn ak_screen_show(gpu: &mut AkViewGpu, canvas: &AkFrameBuffer, vp: AkRect, view: AkView, grid: Bool, selected: U32, serial: U64, profile: &mut AkProfile) -> AkVkStatus {
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let size: VkExtent2D = VkExtent2D(cast<U32>(canvas.width),cast<U32>(canvas.height));
        if len(&session.screens) == 0 || session.screens[0].dirty ||
            session.screens[0].requested.width != size.width || session.screens[0].requested.height != size.height {
            let opened: AkVkStatus = ak_screen_open(host,&mut session.screens,size,gpu.limit);
            if opened.result != 0 { return opened; }
            gpu.chains = gpu.chains+1;
        }
        let device: &AkVkDevice = resource_get(&host.device);
        let api: &AkVkApi = &host.loader.api;
        let screen: &mut AkEditorScreen = &mut session.screens[0];
        let depth: USize = len(&screen.ring);
        if screen.reading || screen.count >= depth || (gpu.limit == 1 && screen.count != 0) {
            return AkVkStatus(2,"Editor composite pending");
        }
        let current: USize = (screen.head+screen.count)%depth;
        let slot: &mut AkScreenSlot = &mut screen.ring[current];
        let mut n: USize = canvas.width*canvas.height;
        let mut draws: USize = 0;
        if canvas.paint.active {
            draws = len(&canvas.paint.draws);
            n = draws+len(&canvas.paint.atlas);
        }
        let bytes: U64 = cast<U64>(n)*4;
        let reserved: AkVkStatus = ak_screen_reserve(api,device,slot,bytes);
        if reserved.result != 0 { return reserved; }
        let chain: &mut AkVkSwapchain = resource_get_mut(&mut screen.chain);
        let acquire_start: U64 = ak_prof_start(&*profile);
        let acquired: AkVkAcquiredImage = ak_vk_acquire(api,host.wsi,chain);
        ak_prof_pacing(profile,serial,3,acquire_start);
        if acquire_start != 0 && (acquired.status.result == 1 || acquired.status.result == 2) {
            profile.current.acquire_retries = profile.current.acquire_retries+1;
        }
        if acquired.status.result == -1000001004 { screen.dirty = true; }
        if acquired.status.result != 0 && acquired.status.result != 1000001003 { return acquired.status; }
        // A successful acquire signals chain.available. Retire the chain on
        // every early exit until a successful submission consumes the signal.
        screen.dirty = true;
        let index: USize = cast<USize>(acquired.index);
        if index >= len(&screen.images) { return AkVkStatus(-1007,"Editor swapchain index"); }
        let image: &AkVkPresentImage = resource_get(&screen.images[index]);
        let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        let f: &AkVkFrame = resource_get(&slot.commands);
        let target: &AkVkRenderTarget = resource_get(&screen.target);
        let address: OpaqueHandle = resource_get(&slot.ui_map).address_;
        let mut tail: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address),n);
        let mut copied: U64 = bytes;
        if canvas.paint.active {
            if ak_screen_same(&slot.retained,&canvas.paint) { copied = 0; }
            else {
                ak_vk_stage_words(&mut tail,0,slice(&canvas.paint.draws,0,draws));
                ak_vk_stage_words(&mut tail,draws,slice(&canvas.paint.atlas,0,len(&canvas.paint.atlas)));
                if n <= 65536 {
                    resize(&mut slot.retained,n);
                    for i in 0..draws { slot.retained[i] = canvas.paint.draws[i]; }
                    for i in 0..len(&canvas.paint.atlas) { slot.retained[draws+i] = canvas.paint.atlas[i]; }
                } else { resize(&mut slot.retained,0); }
            }
        } else {
            resize(&mut slot.retained,0);
            let mut dst: ForeignBuffer<Array<U32,16>> = foreign(handle_ptr<Array<U32,16>>(address),n/16);
            let mut block: Array<U32,16> = zero<Array<U32,16>>();
            for i in 0..(n/16) {
                let v: Simd<U32,16> = simd_load(&canvas.pixels,i*16);
                simd_store(&mut block,0,v);
                dst[i] = block;
            }
            for i in (n/16*16)..n { tail[i] = canvas.pixels[i]; }
        }
        if copied != 0 {
            let flushed: AkVkStatus = ak_vk_mapped_sync(api,resource_get(&slot.ui),false);
            if flushed.result != 0 { return flushed; }
        }
        let sampler: OpaqueHandle = resource_get(&screen.commands).clamp_sampler;
        ak_vk_write_image_descriptor(api,device.logical,slot.descriptor,0,sampler,resource_get(&frame.images.display).view,5);
        ak_vk_write_image_descriptor(api,device.logical,slot.descriptor,1,sampler,resource_get(&frame.pick.image).view,5);
        let start: AkVkStatus = ak_screen_begin(api,f);
        if start.result != 0 { return start; }
        let cmd: OpaqueHandle = f.commands;
        let mut params: Array<U32,28> = ak_screen_push(size,screen.desc,vp,view,grid,selected);
        params[26] = cast<U32>(draws);
        let mut bg: Array<U32,4> = array<Array<U32,4>>(bits(F32(36.0)/255.0),bits(F32(40.0)/255.0),bits(F32(48.0)/255.0),bits(F32(1.0)));
        if params[7] != 0 {
            bg = array<Array<U32,4>>(bits(F32(0.01764195)),bits(F32(0.02121901)),bits(F32(0.02955683)),bits(F32(1.0)));
        }
        let clear: Array<VkClearValue,1> = array<Array<VkClearValue,1>>(VkClearValue(bg));
        ak_vk_begin_target(api,cmd,target,screen.desc.extent,image.framebuffer,slice(&clear,0,1));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,0,1,
            as_raw(borrowed_ptr(&slot.descriptor)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,17,0,112,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        if draws != 0 {
            call_trusted(vkCmdDraw,api.cmdDraw,cmd,6,1,0,0);
            call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,0,resource_get(&screen.overlay).pipeline);
            call_trusted(vkCmdDraw,api.cmdDraw,cmd,6,cast<U32>(draws/4),0,0);
        } else { call_trusted(vkCmdDraw,api.cmdDraw,cmd,3,1,0,0); }
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
        if depth > 1 {
            // Complete reads of shared scene and pick images before their next color writes.
            call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,cmd,0x80,0x400,0,0,null<U8>(),
                0,null<VkBufferMemoryBarrier>(),0,null<VkImageMemoryBarrier>());
        }
        let submitted: AkVkStatus = ak_screen_submit(api,device,f,chain.available,image.rendered);
        if submitted.result != 0 { return submitted; }
        gpu.ahead = false;
        gpu.ui_bytes = copied;
        gpu.ui_quads = draws/4;
        if depth > 1 {
            let used: OpaqueHandle = chain.available;
            chain.available = chain.spare; chain.spare = used;
        }
        screen.count = screen.count+1;
        slot.index = acquired.index; slot.serial = serial;
        screen.dirty = acquired.status.result == 1000001003;
        // Most drivers queue the semaphore wait. Some WSI implementations
        // block the caller until rendering completes. Poll the fence first there.
        if gpu.defer_present || gpu.presents == 0 || screen.count > 1 {
            slot.queued = true;
            return ak_vk_ok();
        }
        let started: U64 = os_monotonic_ns();
        let shown: AkVkStatus = ak_vk_present(host.wsi,device.present,chain.handle_,acquired.index,image.rendered);
        screen.dirty = screen.dirty || shown.result == -1000001004 || shown.result == 1000001003;
        ak_prof_pacing(profile,serial,4,started);
        if os_monotonic_ns()-started > 2000000 { gpu.defer_present = true; }
        if shown.result == 0 || shown.result == 1000001003 { gpu.presents = gpu.presents+1; }
        return shown;
    }
}
