module ak.editor.present
import ak.vk_window
import ak.editor.commands
import ak.editor.pick_shaders

native {
    record AkEditorScreen repr(C) {
        chain: Resource<AkVkSwapchain,ak_vk_swapchain_destroy>;
        ui: Resource<AkVkMemory,ak_vk_memory_destroy>;
        hit: Resource<AkVkMemory,ak_vk_memory_destroy>;
        ui_map: Resource<AkVkMapping,ak_vk_unmap>;
        hit_map: Resource<AkVkMapping,ak_vk_unmap>;
        commands: Resource<AkVkFrame,ak_vk_frame_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        images: Buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>;
        descriptor: OpaqueHandle; requested: VkExtent2D; desc: AkVkSwapchainDesc;
        pending: Bool; dirty: Bool; reading: Bool; object: U32;
        queued: Bool; index: U32; serial: U64;
    }

    record AkViewSession repr(C) {
        host: Buffer<Resource<AkVkWindow,ak_vk_window_finish>>;
        frames: Buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>;
        screens: Buffer<AkEditorScreen>;
        generation: U64; device: OpaqueHandle; idle: FnPtr<OpaqueHandle,I32>;
    }

    record AkViewGpu repr(C) {
        live: Buffer<Resource<AkViewSession,ak_view_finish>>;
        disabled: Bool; software: Bool; refine: Bool; builds: U64;
        failure: AkVkStatus; adapter: Array<U8,256>;
        heap: U64; rt_supported: Bool; gi_supported: Bool; rt_enabled: Bool;
        native_: Array<USize,5>; presents: U64; picks: U64; chains: U64; defer_present: Bool;
    }

    unsafe fn ak_view_finish(state: &mut AkViewSession) -> Unit guarantees(NoUnwind) {
        call_trusted(vkDeviceWaitIdle,state.idle,state.device);
    }

    unsafe fn ak_screen_pipeline(api: &AkVkApi, device: &AkVkDevice, screen: &mut AkEditorScreen) -> AkVkStatus {
        let f: &mut AkVkFrame = resource_get_mut(&mut screen.commands);
        let target: &mut AkVkRenderTarget = resource_get_mut(&mut screen.target);
        let size: VkExtent2D = screen.desc.extent;
        let entries: Array<VkDescriptorSetLayoutBinding,3> = array<Array<VkDescriptorSetLayoutBinding,3>>(
            VkDescriptorSetLayoutBinding(0,1,1,16,null<OpaqueHandle>()),VkDescriptorSetLayoutBinding(1,1,1,16,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(2,7,1,16,null<OpaqueHandle>()));
        let mut status: AkVkStatus = ak_vk_create_commands(api,device,f);
        if status.result != 0 { return status; }
        status = ak_vk_set_layout(api,device.logical,slice(&entries,0,3),&mut f.set_layout);
        if status.result != 0 { return status; }
        let nearest: I32 = ak_vk_sampler(api,device.logical,true,0,&mut f.clamp_sampler);
        if nearest != 0 { return AkVkStatus(nearest,"vkCreateSampler editor IDs"); }
        status = ak_vk_descriptor_pool(api,f,1,2,1);
        if status.result != 0 { return status; }
        let code: I32 = ak_vk_one_descriptor_set(api,&*f,f.set_layout,&mut screen.descriptor);
        if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets editor"); }
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(
            VkAttachmentDescription(0,screen.desc.format.format,1,2,0,2,1,0,1000001002));
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(f.set_layout);
        status = ak_vk_target_pass(api,device.logical,size,slice(&attachments,0,1),slice(&sets,0,0),1,0,
            &mut target.pass_,&mut target.framebuffer);
        if status.result != 0 { return status; }
        let vertex: Array<U32,273> = ak_vk_screen_vertex_shader();
        let fragment: Array<U32,2767> = ak_vk_editor_present_shader();
        return ak_vk_target_program(api,target,slice(&sets,0,1),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,1,0,false,false,false,false,16,112));
    }

    unsafe fn ak_screen_open(host: &AkVkWindow, list: &mut Buffer<AkEditorScreen>, size: VkExtent2D) -> AkVkStatus {
        let api: &AkVkApi = &host.loader.api;
        let device: &AkVkDevice = resource_get(&host.device);
        if size.width == 0 || size.height == 0 { return AkVkStatus(1,"Editor suspended"); }
        let bytes: U64 = cast<U64>(size.width)*cast<U64>(size.height)*4;
        if bytes > cast<U64>(device.adapter.storage_range) { return AkVkStatus(-1003,"Editor canvas storage range"); }
        let desc: AkVkSwapchainDesc = ak_vk_swapchain_desc(api,device,host.query,size);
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
        let mut ui: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut hit: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        status = ak_vk_buffer(api,device,resource_get_mut(&mut ui),bytes,32,true);
        if status.result != 0 { return status; }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut hit),4,2,true);
        if status.result != 0 { return status; }
        let mut upload: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,resource_get(&ui));
        let mut download: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,resource_get(&hit));
        status = ak_vk_map(api,resource_get_mut(&mut upload));
        if status.result != 0 { return status; }
        status = ak_vk_map(api,resource_get_mut(&mut download));
        if status.result != 0 { return status; }
        let mut screen: AkEditorScreen = AkEditorScreen(move chain,move ui,move hit,move upload,move download,
            ak_vk_frame_owner(api,device),ak_vk_target_owner(api,device.logical),
            buffer<Resource<AkVkPresentImage,ak_vk_present_image_destroy>>(0),ak_vk_null(),size,desc,false,false,false,0,false,0,0);
        status = ak_screen_pipeline(api,device,&mut screen);
        if status.result != 0 { return status; }
        ak_vk_ssbo_descriptor(api,device.logical,screen.descriptor,2,resource_get(&screen.ui).buffer_,bytes);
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

    unsafe fn ak_screen_poll(gpu: &mut AkViewGpu, profile: &mut AkProfile) -> AkVkStatus {
        if gpu.native_[0] == 0 || len(&gpu.live) == 0 { return ak_vk_ok(); }
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let api: &AkVkApi = &host.loader.api;
        if len(&session.frames) != 0 {
            let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
            if frame.pending {
                let ready: AkVkStatus = ak_vk_deferred_wait(api,frame,0);
                if ready.result != 0 { return ready; }
                if frame.perf.serial != 0 { ak_prof_gpu(profile,&frame.perf.gpu); }
                ak_quality_sample(&mut frame.quality,frame.submitted_ns,frame.vt.stats.pressure);
                if frame.vt.active && frame.vt.refine { gpu.refine = true; }
            }
        }
        if len(&session.screens) != 0 {
            let screen: &mut AkEditorScreen = &mut session.screens[0];
            if screen.pending {
                let f: &AkVkFrame = resource_get(&screen.commands);
                let code: I32 = call_trusted(vkWaitForFences,api.waitForFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)),1,0);
                if code != 0 { return AkVkStatus(code,"Editor fence poll"); }
                screen.pending = false;
                if screen.reading {
                    let synced: AkVkStatus = ak_vk_mapped_sync(api,resource_get(&screen.hit),true);
                    if synced.result != 0 { return synced; }
                    let data_: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&screen.hit_map).address_),1);
                    screen.object = data_[0];
                    screen.reading = false;
                } else if screen.queued {
                    screen.queued = false;
                    let chain: OpaqueHandle = resource_get(&screen.chain).handle_;
                    let semaphore: OpaqueHandle = resource_get(&screen.images[cast<USize>(screen.index)]).rendered;
                    let started: U64 = ak_prof_clock(screen.serial);
                    let shown: AkVkStatus = ak_vk_present(host.wsi,resource_get(&host.device).present,chain,screen.index,semaphore);
                    ak_screen_time(profile,screen.serial,started);
                    screen.dirty = screen.dirty || shown.result == -1000001004 || shown.result == 1000001003;
                    if shown.result != 0 && shown.result != 1000001003 { return shown; }
                    gpu.presents = gpu.presents+1;
                }
            }
        }
        return ak_vk_ok();
    }

    // Only the requested texel leaves the GPU. Events are dispatched in order
    // after a zero-timeout fence poll, while the originating camera is current.
    unsafe fn ak_screen_pick(gpu: &mut AkViewGpu, x: USize, y: USize) -> AkVkStatus {
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let screen: &mut AkEditorScreen = &mut session.screens[0];
        let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        let w: USize = cast<USize>(frame.post.output.width);
        let h: USize = cast<USize>(frame.post.output.height);
        if x >= w || y >= h || screen.pending || frame.pending { return AkVkStatus(-1003,"Editor pick state"); }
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
        if sent.result == 0 { screen.reading = true; screen.pending = true; gpu.picks = gpu.picks+1; }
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

    unsafe fn ak_screen_show(gpu: &mut AkViewGpu, canvas: &AkFrameBuffer, vp: AkRect, view: AkView, grid: Bool, selected: U32, serial: U64) -> AkVkStatus {
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let size: VkExtent2D = VkExtent2D(cast<U32>(canvas.width),cast<U32>(canvas.height));
        if len(&session.screens) == 0 || session.screens[0].dirty ||
            session.screens[0].requested.width != size.width || session.screens[0].requested.height != size.height {
            let opened: AkVkStatus = ak_screen_open(host,&mut session.screens,size);
            if opened.result != 0 { return opened; }
            gpu.chains = gpu.chains+1;
        }
        let device: &AkVkDevice = resource_get(&host.device);
        let api: &AkVkApi = &host.loader.api;
        let screen: &mut AkEditorScreen = &mut session.screens[0];
        if screen.pending { return AkVkStatus(2,"Editor composite pending"); }
        let chain: &mut AkVkSwapchain = resource_get_mut(&mut screen.chain);
        let acquired: AkVkAcquiredImage = ak_vk_acquire(api,host.wsi,chain);
        if acquired.status.result == -1000001004 { screen.dirty = true; }
        if acquired.status.result != 0 && acquired.status.result != 1000001003 { return acquired.status; }
        let index: USize = cast<USize>(acquired.index);
        if index >= len(&screen.images) { return AkVkStatus(-1007,"Editor swapchain index"); }
        let image: &AkVkPresentImage = resource_get(&screen.images[index]);
        let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        let f: &AkVkFrame = resource_get(&screen.commands);
        let target: &AkVkRenderTarget = resource_get(&screen.target);
        let n: USize = canvas.width*canvas.height;
        let address: OpaqueHandle = resource_get(&screen.ui_map).address_;
        let mut dst: ForeignBuffer<Array<U32,16>> = foreign(handle_ptr<Array<U32,16>>(address),n/16);
        let mut block: Array<U32,16> = zero<Array<U32,16>>();
        for i in 0..(n/16) {
            let v: Simd<U32,16> = simd_load(&canvas.pixels,i*16);
            simd_store(&mut block,0,v);
            dst[i] = block;
        }
        let mut tail: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address),n);
        for i in (n/16*16)..n { tail[i] = canvas.pixels[i]; }
        let flushed: AkVkStatus = ak_vk_mapped_sync(api,resource_get(&screen.ui),false);
        if flushed.result != 0 { return flushed; }
        ak_vk_write_image_descriptor(api,device.logical,screen.descriptor,0,f.clamp_sampler,resource_get(&frame.images.display).view,5);
        ak_vk_write_image_descriptor(api,device.logical,screen.descriptor,1,f.clamp_sampler,resource_get(&frame.pick.image).view,5);
        let start: AkVkStatus = ak_screen_begin(api,f);
        if start.result != 0 { return start; }
        let cmd: OpaqueHandle = f.commands;
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,cmd,target,screen.desc.extent,image.framebuffer,slice(&clear,0,0));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,0,1,
            as_raw(borrowed_ptr(&screen.descriptor)),0,null<U32>());
        let params: Array<U32,28> = ak_screen_push(size,screen.desc,vp,view,grid,selected);
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,16,0,112,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        call_trusted(vkCmdDraw,api.cmdDraw,cmd,3,1,0,0);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
        let submitted: AkVkStatus = ak_screen_submit(api,device,f,chain.available,image.rendered);
        if submitted.result != 0 { return submitted; }
        screen.pending = true;
        screen.index = acquired.index;
        screen.dirty = acquired.status.result == 1000001003;
        // Most drivers queue the semaphore wait. Some WSI implementations
        // block the caller until rendering completes. Poll the fence first there.
        if gpu.defer_present || gpu.presents == 0 {
            screen.queued = true; screen.serial = serial;
            return ak_vk_ok();
        }
        let started: U64 = os_monotonic_ns();
        let shown: AkVkStatus = ak_vk_present(host.wsi,device.present,chain.handle_,acquired.index,image.rendered);
        screen.dirty = screen.dirty || shown.result == -1000001004 || shown.result == 1000001003;
        if os_monotonic_ns()-started > 2000000 { gpu.defer_present = true; }
        if shown.result == 0 || shown.result == 1000001003 { gpu.presents = gpu.presents+1; }
        return shown;
    }
}
