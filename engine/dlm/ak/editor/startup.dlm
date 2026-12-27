module ak.editor.startup
import ak.editor.gpu_view

native {
    trust "ak.viewport.worker";
    extern "C" fn CreateThread(attributes: Ptr<U8>, stack: USize, run: FnPtr<OpaqueHandle,U32>, context: OpaqueHandle,
        flags: U32, id: Ptr<U32>) -> USize from "ak.viewport.worker" guarantees(NoUnwind);
    extern "C" fn WaitForSingleObject(thread: USize, ms: U32) -> U32 from "ak.viewport.worker" guarantees(NoUnwind);
    extern "C" fn CloseHandle(thread: USize) -> I32 from "ak.viewport.worker" guarantees(NoUnwind);
    extern "C" fn pthread_create(thread: Ptr<USize>, attributes: Ptr<U8>, run: FnPtr<OpaqueHandle,OpaqueHandle>,
        context: OpaqueHandle) -> I32 from "ak.viewport.worker" guarantees(NoUnwind);
    extern "C" fn pthread_tryjoin_np(thread: USize, value: Ptr<OpaqueHandle>) -> I32 from "ak.viewport.worker" guarantees(NoUnwind);
    extern "C" fn pthread_join(thread: USize, value: Ptr<OpaqueHandle>) -> I32 from "ak.viewport.worker" guarantees(NoUnwind);

    // One writer. Only the worker touches this allocation between launch and join.
    // No pointers into the editor, document, texture pixels or GUI event queue.
    record AkBootWork repr(C) {
        lighting: Buffer<AkVolumeInput>; timing: AkPrepWorker;
        gpu: AkViewGpu; layout: AkMeshLibrary; graphics: AkGraphics; size: VkExtent2D;
        post: AkPost; reversed: Bool; force: Bool; volume: Bool; transparent: Bool; status: AkVkStatus;
    }
    record AkBootThread repr(C) {
        system_: OsLibrary; windows: Bool; token: USize;
        wait: FnPtr<USize,U32,U32>; close: FnPtr<USize,I32>;
        poll: FnPtr<USize,Ptr<OpaqueHandle>,I32>; join_: FnPtr<USize,Ptr<OpaqueHandle>,I32>;
        work: Buffer<AkBootWork>; preview: Buffer<AkTexGen>; cards: Buffer<AkCardBatch>;
    }

    unsafe fn ak_boot_build(work: &mut AkBootWork) -> AkVkStatus {
        os_console(utf8_bytes("AK startup: opening Vulkan device\n"),false);
        let opened: AkVkStatus = ak_view_open(&mut work.gpu,work.size,&work.layout,work.force);
        if opened.result != 0 { return opened; }
        let session: &mut AkViewSession = resource_get_mut(&mut work.gpu.live[0]);
        let host: &AkVkWindow = resource_get(&session.host[0]);
        // Win32 WSI setup may synchronously message the window owner. Open
        // the first chain and compile both UI pipelines on this worker too.
        if work.gpu.native_[0] == 1 && work.gpu.native_[3] != 0 && work.gpu.native_[4] != 0 {
            let client: VkExtent2D = VkExtent2D(cast<U32>(work.gpu.native_[3]),cast<U32>(work.gpu.native_[4]));
            os_console(utf8_bytes("AK startup: preparing editor swapchain\n"),false);
            let surface: AkVkStatus = ak_screen_open(host,&mut session.screens,client,work.gpu.limit);
            if surface.result != 0 && surface.result != 1 && surface.result != -1000001004 { return surface; }
            if surface.result == 0 { work.gpu.chains = 1; }
        }
        let api: &AkVkApi = &host.loader.api;
        let device: &AkVkDevice = resource_get(&host.device);
        os_console(utf8_bytes("AK startup: compiling viewport pipelines\n"),false);
        let mut owner: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,work.size,work.reversed,0);
        {
            let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut owner);
            frame.post.settings = work.post;
            frame.pick.enabled = true;
            frame.pick.preview = true;
            let mut status: AkVkStatus = ak_vk_deferred_prepare(api,device,frame,&work.layout,true);
            if status.result != 0 { return status; }
            status = ak_view_pick_setup(api,device,frame);
            if status.result != 0 { return status; }
            let layout: OpaqueHandle = resource_get(&frame.descriptors).layout;
            if work.volume {
                status = ak_vk_volume_create(api,resource_get_mut(&mut frame.volume),layout);
                if status.result != 0 { return status; }
            }
            if work.layout.particles {
                status = ak_vk_vfx_create(api,resource_get_mut(&mut frame.vfx),layout);
                if status.result != 0 { return status; }
            }
            if work.transparent {
                let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(
                    resource_get(&frame.images.hdr).view,resource_get(&frame.images.depth).view);
                status = ak_vk_transparent_target(api,resource_get(&frame.commands),resource_get_mut(&mut frame.transparent),
                    frame.size,views,layout,device.adapter.depth_format,frame.reversed,frame.vt.active,frame.rt.active);
                if status.result != 0 { return status; }
            }
        }
        push(&mut session.frames,move owner);
        work.gpu.builds = 1;
        return ak_vk_ok();
    }

    unsafe fn ak_boot_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkBootWork> = handle_ptr<AkBootWork>(user);
        let status: AkVkStatus = ak_boot_build(&mut *work);
        (*work).status = status;
        return 0;
    }

    unsafe fn ak_boot_linux(user: OpaqueHandle) -> OpaqueHandle {
        ak_boot_windows(user);
        return ak_vk_null();
    }

    unsafe fn ak_boot_drop(job: &mut AkBootThread) -> Unit guarantees(NoUnwind) {
        if job.token == 0 { return; }
        if job.windows {
            call_trusted(WaitForSingleObject,job.wait,job.token,0xffffffff);
            call_trusted(CloseHandle,job.close,job.token);
        } else { call_trusted(pthread_join,job.join_,job.token,null<OpaqueHandle>()); }
        job.token = 0;
    }

    unsafe fn ak_boot_poll(job: &mut AkBootThread) -> Bool {
        if job.token == 0 { return false; }
        if job.windows {
            if call_trusted(WaitForSingleObject,job.wait,job.token,0) != 0 { return false; }
            call_trusted(CloseHandle,job.close,job.token);
        } else if call_trusted(pthread_tryjoin_np,job.poll,job.token,null<OpaqueHandle>()) != 0 { return false; }
        job.token = 0;
        return true;
    }

    unsafe fn ak_worker_launch(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>,
        work: Buffer<AkBootWork>, preview: Buffer<AkTexGen>, win_entry: FnPtr<OpaqueHandle,U32>,
        linux_entry: FnPtr<OpaqueHandle,OpaqueHandle>) -> AkVkStatus {
        return ak_worker_launch_batch(pending,move work,move preview,buffer<AkCardBatch>(0),win_entry,linux_entry);
    }

    unsafe fn ak_worker_launch_batch(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>,
        work: Buffer<AkBootWork>, preview: Buffer<AkTexGen>, cards: Buffer<AkCardBatch>,
        win_entry: FnPtr<OpaqueHandle,U32>,
        linux_entry: FnPtr<OpaqueHandle,OpaqueHandle>) -> AkVkStatus {
        let windows: Bool = os_path_separator(U8(92));
        let mut system_name: Utf8 = "libpthread.so.0";
        let mut launch: Utf8 = "pthread_create";
        let mut poll: Utf8 = "pthread_tryjoin_np";
        let mut release: Utf8 = "pthread_join";
        if windows {
            system_name = "kernel32.dll"; launch = "CreateThread"; poll = "WaitForSingleObject"; release = "CloseHandle";
        }
        let system_: OsLibrary = os_open_system_library(utf8_bytes(system_name));
        if !os_library_is_open(&system_) { return AkVkStatus(-1004,"viewport thread library"); }
        let start: RawFnPtr = os_library_procedure(&system_,utf8_bytes(launch));
        let test: RawFnPtr = os_library_procedure(&system_,utf8_bytes(poll));
        let finish: RawFnPtr = os_library_procedure(&system_,utf8_bytes(release));
        if start == zero<RawFnPtr>() || test == zero<RawFnPtr>() || finish == zero<RawFnPtr>() {
            return AkVkStatus(-1004,"viewport thread API");
        }
        let mut owner: Resource<AkBootThread,ak_boot_drop> = resource(AkBootThread(move system_,windows,0,
            fn_ptr_cast<FnPtr<USize,U32,U32>>(test),fn_ptr_cast<FnPtr<USize,I32>>(finish),
            fn_ptr_cast<FnPtr<USize,Ptr<OpaqueHandle>,I32>>(test),fn_ptr_cast<FnPtr<USize,Ptr<OpaqueHandle>,I32>>(finish),
            move work,move preview,move cards));
        {
            let job: &mut AkBootThread = resource_get_mut(&mut owner);
            let mut arg: OpaqueHandle = ak_vk_null();
            if len(&job.work) == 1 { arg = handle(data(&mut job.work)); }
            else if len(&job.preview) == 1 { arg = handle(data(&mut job.preview)); }
            else if len(&job.cards) != 0 { arg = handle(data(&mut job.cards)); }
            else { return AkVkStatus(-1006,"Missing worker data"); }
            if windows {
                job.token = call_trusted(CreateThread,start,null<U8>(),67108864,win_entry,arg,65536,null<U32>());
                if job.token == 0 { return AkVkStatus(-1006,"CreateThread"); }
            } else {
                let mut thread: USize = 0;
                let code: I32 = call_trusted(pthread_create,start,as_raw(borrowed_ptr(&mut thread)),null<U8>(),linux_entry,arg);
                if code != 0 { return AkVkStatus(code,"pthread_create"); }
                job.token = thread;
            }
        }
        push(pending,move owner);
        return ak_vk_ok();
    }

    unsafe fn ak_volume_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkBootWork> = handle_ptr<AkBootWork>(user);
        let mut timing: AkPrepWorker = zero<AkPrepWorker>();
        ak_volume_build(&mut (*work).lighting[0],&mut timing);
        (*work).timing = timing;
        return 0;
    }

    unsafe fn ak_volume_linux(user: OpaqueHandle) -> OpaqueHandle {
        ak_volume_windows(user);
        return ak_vk_null();
    }

    unsafe fn ak_volume_launch(q: &mut AkVolumeQueue, jobs: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>) -> Unit {
        let mut work: AkBootWork = zero<AkBootWork>();
        work.lighting = move q.request;
        q.request = buffer<AkVolumeInput>(0);
        let mut batch: Buffer<AkBootWork> = buffer<AkBootWork>(0);
        push(&mut batch,move work);
        let status: AkVkStatus = ak_worker_launch(jobs,move batch,buffer<AkTexGen>(0),fn_ptr(ak_volume_windows),fn_ptr(ak_volume_linux));
        if status.result != 0 {
            q.disabled = true; q.pending = false;
            os_console(utf8_bytes("AKARI worker unavailable, using synchronous volume updates\n"),true);
        }
    }

    unsafe fn ak_boot_start(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, surface: Array<USize,5>,
        size: VkExtent2D, reversed: Bool, force: Bool, world: &AkWorld, library: &AkMeshLibrary, graphics: AkGraphics) -> AkVkStatus {
        let mut work: AkBootWork = zero<AkBootWork>();
        work.gpu.native_ = surface; work.graphics = graphics; work.size = size;
        work.post = world.post; work.reversed = reversed; work.force = force;
        work.volume = world.weather.enabled || (library.policy.forward_plus && !library.policy.no_volume);
        work.transparent = library.particles;
        work.layout.policy = library.policy; work.layout.particles = library.particles;
        for i in 0..len(&library.materials) {
            if library.materials[i].surface.opacity < 1.0 { work.transparent = true; break; }
        }
        // Match VT layout selection on the worker without copying texture pixels.
        resize(&mut work.layout.textures,len(&library.textures));
        for i in 1..len(&library.textures) {
            if len(&library.textures[i].levels) == 0 { return AkVkStatus(-1003,"texture layout"); }
            work.layout.textures[i].raw = library.textures[i].raw;
            work.layout.textures[i].options = library.textures[i].options;
            push(&mut work.layout.textures[i].levels,library.textures[i].levels[0]);
        }
        work.status = AkVkStatus(-1006,"Vulkan worker did not finish");
        let mut data_: Buffer<AkBootWork> = buffer<AkBootWork>(0);
        push(&mut data_,move work);
        return ak_worker_launch(pending,move data_,buffer<AkTexGen>(0),fn_ptr(ak_boot_windows),fn_ptr(ak_boot_linux));
    }

    fn ak_boot_take(work: &mut AkBootWork) -> AkBootWork { return move *work; }

    fn ak_boot_result(job: &mut AkBootThread) -> AkBootWork {
        return ak_boot_take(&mut job.work[0]);
    }

    // A project switch, resize or quality edit during compilation can invalidate
    // the layout. Never publish descriptors built against an old document.
    unsafe fn ak_boot_adopt(gpu: &mut AkViewGpu, work: AkBootWork, size: VkExtent2D, reversed: Bool,
        post: AkPost, library: &AkMeshLibrary, graphics: &AkGraphics) -> AkVkStatus {
        if !ak_graphics_same(graphics,&work.graphics) { return AkVkStatus(4,"graphics changed"); }
        if work.status.result != 0 {
            gpu.software = work.gpu.software; gpu.adapter = work.gpu.adapter;
            return work.status;
        }
        let mut result: AkViewGpu = move work.gpu;
        if len(&result.live) != 1 { return AkVkStatus(-1006,"missing viewport session"); }
        {
            let session: &mut AkViewSession = resource_get_mut(&mut result.live[0]);
            let host: &AkVkWindow = resource_get(&session.host[0]);
            let device: &AkVkDevice = resource_get(&host.device);
            let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
            if !ak_view_compatible(frame,size,post,reversed) ||
                frame.vt.active != ak_vt_device_wanted(library,false,device,frame.vt.slots) {
                return AkVkStatus(4,"viewport changed");
            }
            let status: AkVkStatus = ak_vk_deferred_textures(&host.loader.api,device,frame,library);
            if status.result != 0 { return status; }
            session.generation = library.generation;
        }
        *gpu = move result;
        os_console(utf8_bytes("AK startup: Vulkan viewport ready\n"),false);
        return ak_vk_ok();
    }
}
