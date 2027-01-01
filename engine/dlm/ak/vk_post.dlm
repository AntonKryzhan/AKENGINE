module ak.vk_post
import ak.vk_deferred_pipeline
import ak.vk_render
import ak.vk_post_shaders
import ak.vk_film_shaders
import ak.vk_akari
import ak.install_os

native {
    // AMD FidelityFX SDK 1.1.4, ffx_api/{ffx_upscale.h,vk/ffx_api_vk.h}.
    // This is the public FFX API ABI, not the C++ implementation's internal Fsr3Upscaler ABI.
    trust "amd.fidelityfx";
    record AkFfxHeader repr(C) { kind: U64; next: Ptr<U8>; }
    record AkFfxBackend repr(C) { header: AkFfxHeader; device: OpaqueHandle; physical: OpaqueHandle; get: RawFnPtr; }
    record AkFfxCreate repr(C) { header: AkFfxHeader; flags: U32; render: VkExtent2D; display: VkExtent2D; callback: RawFnPtr; }
    record AkFfxImage repr(C) {
        image: OpaqueHandle; kind: U32; format: U32; width: U32; height: U32; depth: U32; mips: U32;
        flags: U32; usage: U32; state: U32;
    }
    record AkFfxDispatch repr(C) {
        header: AkFfxHeader; command: OpaqueHandle;
        color: AkFfxImage; depth: AkFfxImage; motion: AkFfxImage; exposure: AkFfxImage;
        reactive: AkFfxImage; composition: AkFfxImage; output: AkFfxImage;
        jitter_x: F32; jitter_y: F32; scale_x: F32; scale_y: F32; render: VkExtent2D; display: VkExtent2D;
        sharpen: Bool; sharpness: F32; dt: F32; pre_exposure: F32; reset: Bool;
        near: F32; far: F32; fov: F32; meters: F32; flags: U32;
    }
    extern "C" fn ffxCreateContext(ctx: Ptr<OpaqueHandle>, desc: Ptr<AkFfxCreate>, allocator: Ptr<U8>) -> U32 from "amd.fidelityfx" guarantees(NoUnwind);
    extern "C" fn ffxDestroyContext(ctx: Ptr<OpaqueHandle>, allocator: Ptr<U8>) -> U32 from "amd.fidelityfx" guarantees(NoUnwind);
    extern "C" fn ffxDispatch(ctx: Ptr<OpaqueHandle>, desc: Ptr<AkFfxDispatch>) -> U32 from "amd.fidelityfx" guarantees(NoUnwind);

    record AkFfxCleanup repr(C) { destroy: FnPtr<Ptr<OpaqueHandle>,Ptr<U8>,U32>; }
    record AkFsrContext repr(C) {
        owner: Buffer<OsLibrary>; cleanup: Buffer<AkFfxCleanup>; context: OpaqueHandle; dispatch: RawFnPtr;
        size: VkExtent2D; output: VkExtent2D; reversed: Bool; started: Bool;
    }

    // Keep the library resident through context destruction. The caller retires submitted work first.
    fn ak_fsr_release(cleanup: AkFfxCleanup, context: OpaqueHandle) -> Unit guarantees(NoUnwind) {
        let mut h: OpaqueHandle = context;
        if h != handle(null<U8>()) {
            unsafe { call_trusted(ffxDestroyContext,cleanup.destroy,as_raw(borrowed_ptr(&mut h)),null<U8>()); }
        }
    }
    unsafe fn ak_fsr_destroy(ctx: &mut AkFsrContext) -> Unit guarantees(NoUnwind) { ak_fsr_teardown(ctx); }
    fn ak_fsr_teardown(ctx: &mut AkFsrContext) -> Unit guarantees(NoUnwind) {
        for i in 0..len(&ctx.cleanup) { ak_fsr_release(ctx.cleanup[i],ctx.context); }
    }

    // Only the executable directory is trusted. No scene, project or working-directory search.
    unsafe fn ak_fsr_open() -> OsLibrary {
        let mut file: Buffer<U8> = ak_install_image();
        let mut n: USize = len(&file);
        while n > 0 && file[n-1] != 47 { n = n-1; }
        if n == 0 { return OsLibrary(resource(ak_vk_null())); }
        resize(&mut file,n);
        if os_path_separator(U8(92)) {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            ak_text_append(&mut file,utf8_bytes("amd_fidelityfx_vk.dll"));
            return OsLibrary(resource(ak_script_windows(&kernel,&mut file)));
        }
        ak_text_append(&mut file,utf8_bytes("libamd_fidelityfx_vk.so")); push(&mut file,U8(0));
        let mut system_: OsLibrary = os_open_system_library(utf8_bytes("libdl.so.2"));
        if !os_library_is_open(&system_) { system_ = os_open_system_library(utf8_bytes("libc.so.6")); }
        let proc_: RawFnPtr = os_library_procedure(&system_,utf8_bytes("dlopen"));
        if proc_ != zero<RawFnPtr>() { return OsLibrary(resource(call_trusted(dlopen,proc_,data(&mut file),2))); }
        return OsLibrary(resource(ak_vk_null()));
    }

    fn ak_fsr_error(code: U32, message: Utf8) -> AkVkStatus {
        os_console(utf8_bytes(message),true);
        os_console(utf8_bytes("\n"),true);
        return AkVkStatus(-cast<I32>(code),message);
    }

    unsafe fn ak_fsr_create(api: &AkVkApi, device: &AkVkDevice, ctx: &mut AkFsrContext, size: VkExtent2D,
        output: VkExtent2D, reversed: Bool) -> AkVkStatus {
        if len(&ctx.owner) != 0 || size.width < 2 || size.height < 2 || size.width > output.width || size.height > output.height ||
            device.logical == ak_vk_null() || device.adapter.physical == ak_vk_null() {
            return ak_fsr_error(1,"AMD FSR: invalid context, device or render size");
        }
        if size_of<AkFfxImage>() != 48 || size_of<AkFfxCreate>() != 48 || size_of<AkFfxBackend>() != 40 || size_of<AkFfxDispatch>() != 432 {
            return ak_fsr_error(1,"AMD FSR: incompatible FidelityFX x64 ABI");
        }
        let lib: OsLibrary = ak_fsr_open();
        if !os_library_is_open(&lib) { return ak_fsr_error(1,"AMD FSR: FidelityFX Vulkan runtime unavailable beside executable, using native resolution"); }
        let create: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ffxCreateContext"));
        let destroy: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ffxDestroyContext"));
        let dispatch: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ffxDispatch"));
        if create == zero<RawFnPtr>() || destroy == zero<RawFnPtr>() || dispatch == zero<RawFnPtr>() {
            return ak_fsr_error(1,"AMD FSR: incompatible FidelityFX Vulkan runtime");
        }
        let mut backend: AkFfxBackend = AkFfxBackend(AkFfxHeader(3,null<U8>()),device.logical,device.adapter.physical,device.rt.get);
        let next: Ptr<U8> = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut backend))));
        // Linear HDR, internal exposure, finite projection. Motion vectors already exclude jitter.
        let mut desc: AkFfxCreate = AkFfxCreate(AkFfxHeader(0x10000,next),0x21,size,output,zero<RawFnPtr>());
        if reversed { desc.flags = desc.flags | 8; }
        let mut h: OpaqueHandle = ak_vk_null();
        let code: U32 = call_trusted(ffxCreateContext,create,as_raw(borrowed_ptr(&mut h)),as_raw(borrowed_ptr(&mut desc)),null<U8>());
        if code != 0 { return ak_fsr_error(code,"AMD FSR: ffxCreateContext failed"); }
        if h == ak_vk_null() { return ak_fsr_error(1,"AMD FSR: empty upscaler context"); }
        push(&mut ctx.owner,move lib);
        push(&mut ctx.cleanup,AkFfxCleanup(fn_ptr_cast<FnPtr<Ptr<OpaqueHandle>,Ptr<U8>,U32>>(destroy)));
        ctx.context = h; ctx.dispatch = dispatch; ctx.size = size; ctx.output = output;
        ctx.reversed = reversed; ctx.started = false;
        return ak_vk_ok();
    }

    // FfxApiSurfaceFormat values, not VkFormat. All SRVs enter and leave in SHADER_READ_ONLY_OPTIMAL.
    fn ak_fsr_input(image: OpaqueHandle, format: U32, size: VkExtent2D) -> AkFfxImage {
        return AkFfxImage(image,2,format,size.width,size.height,1,1,0,0,4);
    }

    unsafe fn ak_fsr_dispatch(ctx: &mut AkFsrContext, cmd: OpaqueHandle, color: OpaqueHandle, depth: OpaqueHandle,
        motion: OpaqueHandle, mask: OpaqueHandle, output: OpaqueHandle, jx: F32, jy: F32, dt: F32, reset: Bool,
        camera: AkRasterCamera, sharp: F32) -> AkVkStatus {
        if ctx.context == ak_vk_null() || cmd == ak_vk_null() || color == ak_vk_null() || depth == ak_vk_null() ||
            motion == ak_vk_null() || mask == ak_vk_null() || output == ak_vk_null() {
            return ak_fsr_error(1,"AMD FSR: missing context or Vulkan resource");
        }
        let mut d: AkFfxDispatch = zero<AkFfxDispatch>();
        d.header = AkFfxHeader(0x10001,null<U8>()); d.command = cmd;
        d.color = ak_fsr_input(color,4,ctx.size);
        d.depth = ak_fsr_input(depth,28,ctx.size);
        d.motion = ak_fsr_input(motion,18,ctx.size);
        d.reactive = ak_fsr_input(mask,25,ctx.size);
        // Output UAV starts and ends in GENERAL.
        d.output = AkFfxImage(output,2,4,ctx.output.width,ctx.output.height,1,1,0,2,2);
        d.jitter_x = jx; d.jitter_y = jy; d.scale_x = 1.0; d.scale_y = 1.0;
        d.render = ctx.size; d.display = ctx.output;
        d.sharpness = ak_math_saturate(sharp); d.sharpen = d.sharpness > 0.0;
        d.dt = 16.666667;
        if dt > 0.0 { d.dt = dt*1000.0; }
        if d.dt > 1000.0 { d.dt = 1000.0; }
        d.pre_exposure = 1.0; d.reset = reset || !ctx.started;
        d.near = camera.near; d.far = camera.far;
        if ctx.reversed { d.near = camera.far; d.far = camera.near; }
        d.fov = 2.0*atan2(camera.tangent_y,1.0); d.meters = 1.0;
        let mut h: OpaqueHandle = ctx.context;
        let code: U32 = call_trusted(ffxDispatch,ctx.dispatch,as_raw(borrowed_ptr(&mut h)),as_raw(borrowed_ptr(&mut d)));
        ctx.started = code == 0;
        if code != 0 { return ak_fsr_error(code,"AMD FSR: ffxDispatch failed"); }
        return ak_vk_ok();
    }

    record AkVkPostPass repr(C) {
        image: Resource<AkVkMemory,ak_vk_memory_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        size: VkExtent2D; kind: USize; set: OpaqueHandle;
    }
    record AkVkPostState repr(C) {
        fsr: Buffer<Resource<AkFsrContext,ak_fsr_destroy>>;
        inputs: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>;
        settings: AkPost; clock: AkFilmClock; output: VkExtent2D; passes: Buffer<AkVkPostPass>; ray_film: Bool;
        editor: Bool; prewarm: Bool; order: Array<USize,18>; count: USize;
        bound: U32; report_lens: Bool; lens_offset: U64; focus: F32;
    }
    record AkVkPostPlan repr(C) { ids: Array<USize,18>; meter: USize; bank: USize; }
    record AkVkPostPush repr(C) {
        params: Array<F32,16>; projection: Array<F32,4>; size: Array<F32,4>;
        rotation: Array<F32,4>; offset: Array<F32,4>;
    }

    fn ak_vk_post_push(state: &AkVkPostState, camera: AkRasterCamera, size: VkExtent2D, kind: USize) -> AkVkPostPush {
        let mut p: AkVkPostPush = zero<AkVkPostPush>();
        if state.settings.enabled {
            p.params = state.settings.values;
            p.params[0] = ak_post_gain(state.settings);
            if state.settings.akari[7] > 1.0 { p.params[2] = 0.0; }
        } else {
            p.params[0] = 1.0; p.params[5] = 1.0; p.params[6] = 1.0;
        }
        p.offset[0] = camera.near;
        if state.settings.autofocus {
            p.offset[2] = 1.0;
            if state.clock.tracking { p.offset[2] = 2.0; }
        }
        if state.settings.inspect == 2 { p.offset[3] = 1.0; }
        if kind == 4 && state.ray_film { p.offset[1] = 1.0; }
        if kind == 8 && state.settings.enabled && state.settings.inspect == 0 && state.settings.akari[7] <= 1.0 {
            p.rotation[0] = 1.0;
            if len(&state.fsr) != 0 { p.rotation[0] = 0.42; }
        }
        p.projection = ak_vk_camera_projection(camera);
        p.size = array<Array<F32,4>>(1.0/cast<F32>(size.width),1.0/cast<F32>(size.height),cast<F32>(kind),camera.far);
        return p;
    }

    // A retired viewport can add a pass without invalidating material sets.
    // Keep the two history banks adjacent and build the active order only
    // when the effect topology changes, independent of allocation order.
    fn ak_vk_post_has(post: &AkVkPostState, kind: USize) -> Bool {
        for i in 0..len(&post.passes) { if post.passes[i].kind == kind { return true; } }
        return false;
    }

    fn ak_vk_post_select(post: &mut AkVkPostState) -> Unit {
        let order: Array<USize,17> = array<Array<USize,17>>(4,16,5,6,8,9,15,10,11,7,12,13,14,0,1,2,3);
        let p: AkPost = post.settings;
        let film: Bool = ak_film_active(p);
        post.count = 0;
        post.bound = 0;
        if !p.enabled { return; }
        for j in 0..17 {
            let k: USize = order[j];
            if k < 4 && p.values[2] <= 0.0 { continue; }
            if k >= 4 && !film { continue; }
            if k == 4 && p.values[11] <= 0.0 { continue; }
            if (k == 5 || k == 16) && (ak_fsr_mode(p) == 0 || len(&post.fsr) == 0) { continue; }
            if k == 6 && !ak_film_metered(p) { continue; }
            if k == 7 && !ak_film_lens(p) { continue; }
            if ((k >= 8 && k <= 11) || k == 15) && !ak_film_dof(p) { continue; }
            if k >= 12 && k <= 14 && !ak_film_scatter(p) { continue; }
            for i in 0..len(&post.passes) {
                if post.passes[i].kind != k { continue; }
                post.order[post.count] = i;
                post.count = post.count+1;
            }
        }
    }

    unsafe fn ak_vk_post_allocate(api: &AkVkApi, frame: &AkVkFrame, state: &mut AkVkPostState) -> AkVkStatus {
        state.bound = 0;
        for i in 0..len(&state.passes) {
            let code: I32 = ak_vk_one_descriptor_set(api,frame,frame.set_layout,&mut state.passes[i].set);
            if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets post"); }
        }
        return ak_vk_ok();
    }

    fn ak_vk_film_extent(size: VkExtent2D, scale: F32) -> VkExtent2D {
        return VkExtent2D(cast<U32>(ak_film_size(cast<USize>(size.width),scale)),cast<U32>(ak_film_size(cast<USize>(size.height),scale)));
    }

    fn ak_vk_film_compatible(a: AkPost, b: AkPost) -> Bool {
        if ak_film_active(a) != ak_film_active(b) { return false; }
        return !ak_film_active(a) || ((a.values[11] > 0.0) == (b.values[11] > 0.0) &&
            ak_fsr_mode(a) == ak_fsr_mode(b) && ak_film_metered(a) == ak_film_metered(b) &&
            ak_film_dof(a) == ak_film_dof(b) && ak_film_scatter(a) == ak_film_scatter(b) &&
            ak_film_lens(a) == ak_film_lens(b));
    }

    fn ak_vk_film_pack(words: &mut Buffer<U32>, world: &AkWorld, clock: &AkFilmClock) -> Unit {
        if len(&*words) < 6352 { return; }
        words[6324] = 0;
        words[6291] = words[6291] & U32(1);
        if !ak_film_active(world.post) || clock.history.next.canvas { return; }
        // Both opaque and water hybrid hits need the per-view SSR budget.
        // Only bit zero enables water, even when the view has SSR enabled.
        if world.post.values[11] > 0.0 {
            let amount: U32 = cast<U32>(floor(world.post.values[11]*4095.0+0.5));
            let reach: U32 = cast<U32>(floor(world.post.values[12]*32.0+0.5));
            words[6291] = words[6291] | (amount << 1) | (reach << 13) | (cast<U32>(world.post.film[11]) << 28);
        }
        let start: USize = len(&*words);
        words[6324] = cast<U32>(start);
        for i in 0..16 { push(words,bits(world.post.film[i])); }
        let mut valid: U32 = 0;
        if clock.valid { valid = 1; }
        push(words,valid); push(words,bits(clock.dt));
        let mut edge: USize = 0;
        if world.post.film[5] > 0.0 { edge = world.lut.edge; }
        push(words,cast<U32>(edge)); push(words,cast<U32>(len(&clock.history.motion)));
        ak_vk_akari_append(words,world.lut.low,0);
        ak_vk_akari_append(words,world.lut.high,world.post.inspect);
        for i in 0..len(&clock.history.motion) {
            let m: AkAkariMotion = clock.history.motion[i];
            ak_vk_akari_append(words,AkVec3(m.q.x,m.q.y,m.q.z),bits(m.q.w));
            let mut active: F32 = 0.0;
            if m.valid { active = 1.0; }
            ak_vk_akari_append(words,m.offset,bits(active));
        }
        if edge > 1 {
            for i in 0..len(&world.lut.colors) { ak_vk_akari_append(words,world.lut.colors[i],0); }
        }
        // Keep the motion records and the LUT at their original offsets.
        words[start+23] = cast<U32>(len(&*words)-start);
        for i in 0..20 { push(words,bits(world.post.optics[i])); }
        // Camera reprojection is valid even for forest instances beyond
        // the rigid object table. Wind residuals are rejected per pixel.
        let a: AkRasterCamera = clock.history.previous;
        let b: AkRasterCamera = clock.history.next;
        let q: AkQuat = ak_geo_quat_multiply(a.view,ak_akari_inverse(b.view));
        let d: AkVec3 = ak_geo_rotate(a.view,ak_world_relative(b.position,a.position,1024.0));
        ak_vk_akari_append(words,AkVec3(q.x,q.y,q.z),bits(q.w));
        ak_vk_akari_append(words,d,bits(F32(1.0)));
        // Current and previous UV offsets and the cutout LOD correction.
        // All five stay neutral until a valid FSR context has been installed.
        for i in 0..5 { push(words,U32(0)); }
    }

    fn ak_vk_render_scale(p: AkPost) -> F32 {
        if ak_fsr_mode(p) != 0 { return ak_fsr_scale(p); }
        return p.film[6];
    }

    fn ak_vk_halton(index: USize, base: USize) -> F32 {
        let mut i: USize = index;
        let mut f: F32 = 1.0;
        let mut v: F32 = -0.5;
        while i != 0 {
            f = f/cast<F32>(base);
            v = v+f*cast<F32>(i%base);
            i = i/base;
        }
        return v;
    }

    fn ak_vk_fsr_phase(post: &AkVkPostState, base: USize, prior: Bool) -> F32 {
        let ratio: F32 = cast<F32>(post.output.width)/cast<F32>(post.clock.history.width);
        let phases: USize = cast<USize>(ak_geo_max_scalar(1.0,floor(8.0*ratio*ratio)));
        let mut frame: USize = cast<USize>(post.clock.history.frame);
        if prior && frame > 0 { frame = frame-1; }
        return ak_vk_halton(1+frame%phases,base);
    }

    fn ak_vk_fsr_jitter(post: &AkVkPostState, base: USize) -> F32 {
        return ak_vk_fsr_phase(post,base,false);
    }

    fn ak_vk_fsr_pack(words: &mut Buffer<U32>, post: &AkVkPostState) -> Unit {
        if len(&post.fsr) == 0 || ak_fsr_mode(post.settings) == 0 || len(&*words) < 6352 { return; }
        let start: USize = cast<USize>(words[6324]);
        if start == 0 || start+23 >= len(&*words) { return; }
        let extra: USize = start+cast<USize>(words[start+23]);
        if extra+32 >= len(&*words) { return; }
        words[start+13] = 0; // RCAS owns sharpening.
        words[extra+28] = bits(ak_vk_fsr_jitter(post,2)/cast<F32>(post.clock.history.width));
        words[extra+29] = bits(ak_vk_fsr_jitter(post,3)/cast<F32>(post.clock.history.height));
        words[extra+30] = bits(ak_vk_fsr_phase(post,2,true)/cast<F32>(post.clock.history.width));
        words[extra+31] = bits(ak_vk_fsr_phase(post,3,true)/cast<F32>(post.clock.history.height));
        let ratio: F32 = cast<F32>(post.clock.history.width)/cast<F32>(post.output.width);
        words[extra+32] = bits(-ak_geo_max_scalar(-1.5,log2(ratio)-0.25));
    }

    // Only metering uses alternating engine images. AMD owns the AA history.
    fn ak_vk_post_bank(post: &AkVkPostState, i: USize) -> USize {
        let kind: USize = post.passes[i].kind;
        if kind != 6 { return i; }
        let mut first: USize = i;
        if i > 0 && post.passes[i-1].kind == kind { first = i-1; }
        return first+cast<USize>(post.clock.history.frame%2);
    }

    fn ak_vk_post_other(post: &AkVkPostState, i: USize) -> USize {
        if i > 0 && post.passes[i-1].kind == post.passes[i].kind { return i-1; }
        return i+1;
    }

    fn ak_vk_use_bloom(settings: AkPost) -> Bool {
        return settings.enabled && settings.values[2] > 0.0 && settings.akari[7] <= 1.0;
    }

    // Set lifetime is local to one retired frame slot. Only history images
    // alternate. The layout and all image views are fixed until allocation.
    fn ak_vk_post_refresh(post: &mut AkVkPostState) -> Bool {
        let mut key: U32 = 1;
        if post.settings.akari[7] > 1.0 { key = key | U32(2); }
        if post.settings.autofocus { key = key | U32(16); }
        if post.clock.tracking { key = key | U32(32); }
        if ak_film_active(post.settings) && ak_film_metered(post.settings) {
            if post.clock.valid { key = key | U32(4); }
            if post.clock.history.frame%2 != 0 { key = key | U32(8); }
        }
        if key == post.bound { return false; }
        post.bound = key;
        return true;
    }

    // Bindings 0..4 are consecutive fragment samplers. Binding 5, when
    // present, holds the virtual texture table and must stay untouched.
    unsafe fn ak_vk_post_images(api: &AkVkApi, frame: &AkVkFrame, set: OpaqueHandle, views: Array<OpaqueHandle,5>) -> Unit {
        let mut images: Array<VkDescriptorImageInfo,5> = zero<Array<VkDescriptorImageInfo,5>>();
        for i in 0..5 { images[i] = VkDescriptorImageInfo(frame.clamp_sampler,views[i],5); }
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35;
        write_.dstSet = set;
        write_.descriptorCount = 5;
        write_.descriptorType = 1;
        write_.pImageInfo = data(&images);
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,frame.logical,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
    }

    unsafe fn ak_vk_post_bind(api: &AkVkApi, frame: &AkVkFrame, post: &AkVkPostState, tone: OpaqueHandle,
        hdr: OpaqueHandle) -> Unit {
        let mut main: OpaqueHandle = hdr;
        let mut prev: OpaqueHandle = main;
        let mut meter: OpaqueHandle = hdr;
        let mut aux: Array<OpaqueHandle,7> = zero<Array<OpaqueHandle,7>>();
        let mut glow: Array<OpaqueHandle,4> = array<Array<OpaqueHandle,4>>(hdr,hdr,hdr,hdr);
        for stage in 0..post.count {
            let i: USize = post.order[stage];
            if ak_vk_post_bank(post,i) != i { continue; }
            let pass_: &AkVkPostPass = &post.passes[i];
            let out: OpaqueHandle = resource_get(&pass_.image).view;
            let k: USize = pass_.kind;
            if k == 5 { main = out; continue; }
            if k < 4 && !ak_vk_use_bloom(post.settings) { continue; }
            let mut source: OpaqueHandle = main;
            if k > 0 && k < 4 { source = prev; }
            let mut old: OpaqueHandle = source;
            if (k == 6 && post.clock.valid) || (k == 6 && post.clock.tracking) {
                old = resource_get(&post.passes[ak_vk_post_other(post,i)].image).view;
            }
            let mut views: Array<OpaqueHandle,5> = zero<Array<OpaqueHandle,5>>();
            for j in 0..5 {
                let mut image: OpaqueHandle = source;
                if j == 1 { image = old; }
                if j == 2 && (k == 7 || ((k == 8 || k == 9) && post.settings.autofocus)) { image = meter; }
                if k == 15 && j == 0 { image = aux[1]; }
                if (k == 10 || k == 11) && j == 0 { image = aux[6]; }
                if (k == 10 || k == 11) && (j == 1 || j == 2) { image = aux[j-1]; }
                if k == 7 && ak_film_dof(post.settings) && j >= 3 { image = aux[j-1]; }
                if k == 13 && j == 0 { image = aux[4]; }
                if k == 14 && j == 1 { image = aux[5]; }
                views[j] = image;
            }
            ak_vk_post_images(api,frame,pass_.set,views);
            if k == 16 { continue; }
            if k < 4 { glow[k] = out; prev = out; }
            else if k == 6 { meter = out; }
            else if k >= 8 && k <= 13 { aux[k-8] = out; }
            else if k == 15 { aux[6] = out; }
            else { main = out; }
        }
        ak_vk_post_images(api,frame,tone,array<Array<OpaqueHandle,5>>(main,glow[0],glow[1],glow[2],glow[3]));
    }

    // Only editors consume this 1x1 RGBA16F sample, after the normal frame fence.
    unsafe fn ak_vk_lens_read(api: &AkVkApi, post: &mut AkVkPostState, staging: &AkVkMemory) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        return ak_vk_lens_mapped(post,resource_get(&owner).address_);
    }

    unsafe fn ak_vk_lens_mapped(post: &mut AkVkPostState, mapped: OpaqueHandle) -> AkVkStatus {
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        let ptr: Ptr<U8> = ptr_offset(base,cast<USize>(post.lens_offset));
        let src: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr)),2);
        // G stores positive normal binary16 values in metres.
        let half: U32 = src[0] >> 16;
        let focus: F32 = from_bits<F32>((half+U32(114688)) << 13);
        if ak_film_focus_valid(focus) { post.focus = focus; }
        return ak_vk_ok();
    }

    fn ak_vk_post_plan(graph: &mut AkVkGraph, post: &AkVkPostState, hdr: USize, base: USize, normal: USize,
        depth: USize, emission: USize, lights: USize, probes: USize, indirect: Bool, display: USize, tone: &mut USize) -> AkVkPostPlan {
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        let storage: AkVkAccess = AkVkAccess(0x80,0x20,0,false,true);
        let color: AkVkAccess = AkVkAccess(0x400,0x100,2,true,false);
        let mut main: USize = hdr;
        let mut prev: USize = main;
        let mut meter: USize = hdr;
        let mut aux: Array<USize,7> = zero<Array<USize,7>>();
        let mut glow: Array<USize,4> = zero<Array<USize,4>>();
        let mut vectors: Array<USize,3> = zero<Array<USize,3>>();
        let mut result: AkVkPostPlan = zero<AkVkPostPlan>();
        for stage in 0..post.count {
            let i: USize = post.order[stage];
            if ak_vk_post_bank(post,i) != i { continue; }
            let layer: &AkVkPostPass = &post.passes[i];
            let k: USize = layer.kind;
            if k < 4 && !ak_vk_use_bloom(post.settings) { continue; }
            let out: USize = ak_vk_graph_image(graph,resource_get(&layer.image).image,1,1);
            result.ids[i] = ak_vk_graph_pass(graph)+1;
            if k == 5 {
                let read: AkVkAccess = AkVkAccess(0x800,0x20,5,false,true);
                ak_vk_graph_use(graph,main,read);
                for j in 0..3 { ak_vk_graph_use(graph,vectors[j],read); }
                ak_vk_graph_use(graph,out,AkVkAccess(0x800,0x40,1,true,false));
                main = out;
                continue;
            }
            if k > 0 && k < 4 { ak_vk_graph_use(graph,prev,sampled); }
            else if k == 15 { ak_vk_graph_use(graph,aux[1],sampled); }
            else if k == 10 || k == 11 {
                ak_vk_graph_use(graph,aux[6],sampled);
                ak_vk_graph_use(graph,aux[0],sampled); ak_vk_graph_use(graph,aux[1],sampled);
            } else if k == 13 { ak_vk_graph_use(graph,aux[4],sampled); }
            else if k == 16 { ak_vk_graph_use(graph,main,AkVkAccess(0x880,0x20,5,false,true)); }
            else { ak_vk_graph_use(graph,main,sampled); }
            if k == 14 { ak_vk_graph_use(graph,aux[5],sampled); }
            if k == 7 && ak_film_dof(post.settings) {
                ak_vk_graph_use(graph,aux[2],sampled); ak_vk_graph_use(graph,aux[3],sampled);
            }
            if (k == 6 && post.clock.valid) || (k == 6 && post.clock.tracking) {
                let image: OpaqueHandle = resource_get(&post.passes[ak_vk_post_other(post,i)].image).image;
                let prior: USize = ak_vk_graph_image_import(graph,image,1,1,sampled);
                ak_vk_graph_use(graph,prior,sampled);
            }
            if k >= 4 { ak_vk_graph_use(graph,lights,storage); }
            if k == 4 && indirect { ak_vk_graph_use(graph,probes,storage); }
            if k == 4 || k == 16 || k == 6 || k == 7 || k == 8 || k == 9 {
                if k == 4 { ak_vk_graph_use(graph,base,sampled); ak_vk_graph_use(graph,normal,sampled); }
                ak_vk_graph_use(graph,emission,sampled);
                ak_vk_graph_use(graph,depth,AkVkAccess(0x80,0x20,4,false,true));
            }
            if (k == 7 && ak_film_metered(post.settings)) || ((k == 8 || k == 9) && post.settings.autofocus) {
                ak_vk_graph_use(graph,meter,sampled);
            }
            ak_vk_graph_use(graph,out,color);
            if k == 16 {
                vectors[0] = out;
                for j in 0..2 {
                    vectors[j+1] = ak_vk_graph_image(graph,resource_get(&post.inputs[j]).image,1,1);
                    ak_vk_graph_use(graph,vectors[j+1],color);
                }
                continue;
            }
            if k < 4 { glow[k] = out; prev = out; }
            else if k == 6 { meter = out; result.meter = out; result.bank = i; }
            else if k >= 8 && k <= 13 { aux[k-8] = out; }
            else if k == 15 { aux[6] = out; }
            else { main = out; }
        }
        *tone = ak_vk_graph_pass(graph);
        ak_vk_graph_use(graph,main,sampled);
        if post.editor || ak_film_active(post.settings) {
            ak_vk_graph_use(graph,lights,storage);
            ak_vk_graph_use(graph,emission,sampled);
        }
        if ak_vk_use_bloom(post.settings) {
            for i in 0..4 { ak_vk_graph_use(graph,glow[i],sampled); }
        }
        ak_vk_graph_use(graph,display,color);
        return result;
    }
}
