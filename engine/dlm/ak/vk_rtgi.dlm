module ak.vk_rtgi
import ak.vk_akari
import ak.vk_compute
import ak.vk_rt
import ak.vk_rtgi_shaders

native {
    record AkRtGiPush repr(C) {
        view: AkVkViewPush; turn: AkQuat; translation: AkVec3; frame: U32; params: Array<U32,4>; previous_scale: Array<F32,2>;
    }
    record AkRtGiClock repr(C) {
        previous: AkRasterCamera; frame: U32; age: U32; key: U64;
        sun: AkVec3; energy: AkVec3;
    }
    record AkRtGi repr(C) {
        field: Resource<AkVkMemory,ak_vk_memory_destroy>;
        pipelines: Buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>;
        clock: AkRtGiClock; next: AkRtGiClock; push_: AkRtGiPush; stats: AkPerfRtGi;
    }
    record AkRtGiPlan repr(C) { field: USize; ids: Array<USize,6>; }

    unsafe fn ak_rtgi_owner(api: &AkVkApi, device: &AkVkDevice) -> AkRtGi {
        return AkRtGi(ak_vk_memory_owner(api,device),buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>(0),
            zero<AkRtGiClock>(),zero<AkRtGiClock>(),zero<AkRtGiPush>(),zero<AkPerfRtGi>());
    }

    // One header, two 64-byte paths and five vec4s per cell. Keep a single
    // history allocation even across the temporal and three wavelet passes.
    fn ak_rtgi_grid(size: VkExtent2D, limit: U32) -> AkPerfRtGi {
        let mut stats: AkPerfRtGi = zero<AkPerfRtGi>();
        if size.width == 0 || size.height == 0 || limit < 224 { return stats; }
        let mut stride: U32 = 2;
        let mut high: U32 = size.width;
        if high < size.height { high = size.height; }
        let mut low: U32 = 2;
        while true {
            stats.width = (size.width-1)/stride+1;
            stats.height = (size.height-1)/stride+1;
            let cells: U64 = cast<U64>(stats.width)*cast<U64>(stats.height);
            if cells <= (134217728-16)/208 && cells <= (cast<U64>(limit)-16)/208 {
                if stride == low {
                    stats.bytes = cells*208+16;
                    return stats;
                }
                high = stride;
            } else { low = stride+1; }
            stride = low+(high-low)/2;
        }
    }

    unsafe fn ak_rtgi_kernel(api: &AkVkApi, device: &AkVkDevice, gi: &mut AkRtGi, layout: OpaqueHandle,
        code: Slice<U32>) -> AkVkStatus {
        let mut program: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device.logical);
        let status: AkVkStatus = ak_vk_compute_program_push(api,resource_get_mut(&mut program),layout,code,cast<U32>(size_of<AkRtGiPush>()));
        if status.result == 0 { push(&mut gi.pipelines,move program); }
        return status;
    }

    unsafe fn ak_rtgi_setup(api: &AkVkApi, device: &AkVkDevice, gi: &mut AkRtGi, layout: OpaqueHandle, size: VkExtent2D) -> AkVkStatus {
        gi.stats = ak_rtgi_grid(size,device.adapter.storage_range);
        if gi.stats.bytes == 0 { return AkVkStatus(-1003,"Vulkan RTGI storage range"); }
        let mut status: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut gi.field),gi.stats.bytes,0x20,false);
        if status.result != 0 { return status; }
        {
            let code: Array<U32,16792> = ak_vk_gi_trace_shader();
            status = ak_rtgi_kernel(api,device,gi,layout,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,9304> = ak_vk_gi_resample_shader();
            status = ak_rtgi_kernel(api,device,gi,layout,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,3025> = ak_vk_gi_temporal_shader();
            status = ak_rtgi_kernel(api,device,gi,layout,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,2787> = ak_vk_gi_filter_shader();
            return ak_rtgi_kernel(api,device,gi,layout,slice(&code,0,len(&code)));
        }
    }

    fn ak_rtgi_key(scene: &AkVkScene, content: U64) -> U64 {
        let mut h: U64 = ak_sun_mix(content,scene.gi_lighting);
        if len(&scene.gpu.words) >= 6320 {
            h = ak_sun_mix(h,cast<U64>(scene.gpu.words[6290]));
            // Daylight changes continuously. Compare the actual sun with
            // the last completed frame and hash authored sky edits exactly.
            if scene.gpu.words[6290] != 0 {
                for k in 6308..6310 { h = ak_sun_mix(h,cast<U64>(scene.gpu.words[k])); }
            } else {
                for k in 6317..6320 { h = ak_sun_mix(h,cast<U64>(scene.gpu.words[k])); }
            }
        }
        // World stamps are independent of view motion and projection jitter.
        for b in 0..len(&scene.ray_objects.buckets) {
            let group: &AkGpuBucket = &scene.ray_objects.buckets[b];
            for i in 0..len(&group.objects) {
                let obj: AkGpuObject = group.objects[i];
                // A moving actor rejects its own disocclusions by key, depth
                // and normal in giReproject. Preserve unrelated receivers.
                if obj.pose != 0 || obj.moving { h = ak_sun_mix(h,cast<U64>(obj.key)); }
                else { h = ak_sun_mix(h,obj.stamp); }
            }
        }
        return h;
    }

    fn ak_rtgi_prepare(gi: &mut AkRtGi, camera: AkRasterCamera, scene: &AkVkScene, content: U64, policy: AkGpuPolicy) -> Unit {
        let key: U64 = ak_rtgi_key(scene,content);
        let last: AkRasterCamera = gi.clock.previous;
        let mut samples: U32 = policy.gi_rays;
        let mut limit: U32 = policy.gi_history;
        if samples == 0 { samples = 2; }
        if limit == 0 { limit = 24; }
        if samples > 8 { samples = 8; }
        if limit > 64 { limit = 64; }
        let mut flags: U32 = limit << 8;
        let mut restir: U32 = 0;
        let mut passes: U32 = 0;
        if !policy.no_restir { flags = flags | 1; restir = 1; }
        if !policy.no_svgf { flags = flags | 2; passes = 3; }
        let mut turn: AkQuat = AkQuat(0.0,0.0,0.0,1.0);
        let mut delta: AkVec3 = zero<AkVec3>();
        let mut reset: U32 = 0;
        if gi.clock.age == 0 { reset = 1; }
        else {
            turn = ak_geo_quat_normalize(ak_geo_quat_multiply(last.view,ak_akari_inverse(camera.view)));
            delta = ak_geo_rotate(last.view,ak_world_relative(camera.position,last.position,1024.0));
            if camera.cut != last.cut || camera.tangent_x <= last.tangent_x*0.8 || camera.tangent_x >= last.tangent_x*1.2 ||
                camera.tangent_y <= last.tangent_y*0.8 || camera.tangent_y >= last.tangent_y*1.2 ||
                camera.near != last.near || camera.far != last.far || camera.reversed_z != last.reversed_z ||
                !ak_geo_vec_finite(delta) || ak_geo_length_squared(delta) > 64.0 || abs(turn.w) < 0.8660254 { reset = 2; }
            else if gi.clock.key != key || ak_geo_length_squared(ak_geo_subtract(scene.gi_sun,gi.clock.sun)) > 0.0004 ||
                ak_geo_length_squared(ak_geo_subtract(scene.gi_energy,gi.clock.energy)) > 0.04 { reset = 3; }
            else if samples != gi.stats.samples || limit != gi.stats.limit || restir != gi.stats.restir || passes != gi.stats.passes { reset = 4; }
        }
        let mut age: U32 = 0;
        if reset == 0 && limit > 1 {
            flags = flags | 4;
            age = gi.clock.age;
            if age >= limit { age = limit-1; }
        }
        gi.stats.history = age; gi.stats.limit = limit; gi.stats.reset = reset;
        gi.stats.samples = samples; gi.stats.restir = restir; gi.stats.passes = passes;
        if reset == 0 {
            gi.push_.previous_scale = array<Array<F32,2>>(1.0/last.tangent_x,1.0/last.tangent_y);
        }
        gi.push_.turn = turn; gi.push_.translation = delta; gi.push_.frame = gi.clock.frame;
        gi.push_.params = array<Array<U32,4>>(gi.stats.width,gi.stats.height,samples,flags);
        gi.next = AkRtGiClock(camera,wrapping_add(gi.clock.frame,U32(1)),age+1,key,scene.gi_sun,scene.gi_energy);
    }

    fn ak_rtgi_plan(graph: &mut AkVkGraph, gi: &AkRtGi, base: USize, normal: USize, emission: USize,
        depth: USize, lights: USize) -> AkRtGiPlan {
        let mut plan: AkRtGiPlan = zero<AkRtGiPlan>();
        if gi.stats.bytes == 0 { return plan; }
        let mut initial: AkVkAccess = zero<AkVkAccess>();
        if gi.clock.age != 0 { initial = AkVkAccess(0x880,0x60,0,true,true); }
        plan.field = ak_vk_graph_buffer(graph,resource_get(&gi.field).buffer_,initial);
        let sampled: AkVkAccess = AkVkAccess(0x800,0x20,5,false,true);
        for i in 0..6 {
            if i >= 4 && gi.stats.passes == 0 { break; }
            plan.ids[i] = ak_vk_graph_pass(graph)+1;
            if i == 0 {
                ak_vk_graph_use(graph,base,sampled);
                ak_vk_graph_use(graph,normal,sampled);
                ak_vk_graph_use(graph,emission,sampled);
                ak_vk_graph_use(graph,depth,AkVkAccess(0x800,0x20,4,false,true));
                ak_vk_graph_use(graph,lights,AkVkAccess(0x800,0x20,0,false,true));
            }
            ak_vk_graph_use(graph,plan.field,AkVkAccess(0x800,0x60,0,true,i != 0 || gi.stats.history != 0));
        }
        return plan;
    }

    unsafe fn ak_rtgi_dispatch(api: &AkVkApi, cmd: OpaqueHandle, gi: &AkRtGi, set: OpaqueHandle, view: AkVkViewPush, pass_: USize) -> Unit {
        let mut k: USize = pass_;
        if k > 3 { k = 3; }
        let target: &AkVkRenderTarget = resource_get(&gi.pipelines[k]);
        let mut params: AkRtGiPush = gi.push_;
        params.view = view;
        if pass_ >= 3 { params.view.background[3] = cast<F32>(U32(1) << cast<U32>(pass_-3)); }
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,cast<U32>(size_of<AkRtGiPush>()),
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,(gi.stats.width+7)/8,(gi.stats.height+7)/8,1);
    }
}
