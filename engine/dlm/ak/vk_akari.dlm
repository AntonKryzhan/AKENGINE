module ak.vk_akari
import ak.vk_render
import ak.vk_deferred_pipeline
import ak.vk_akari_shaders

native {
    record AkVkViewPush repr(C) { projection: Array<F32,4>; dimensions: Array<F32,4>; background: Array<F32,4>; }
    record AkVkAkari repr(C) {
        field: Resource<AkVkMemory,ak_vk_memory_destroy>;
        pipelines: Buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>;
        size: VkExtent2D; bytes: U64;
        volume: AkAkariVolume; history: AkAkariHistory;
    }
    record AkVkAkariPlan repr(C) { buffer_: USize; ids: Array<USize,7>; }

    fn ak_vk_akari_append(words: &mut Buffer<U32>, p: AkVec3, w: U32) -> Unit {
        push(words,bits(p.x)); push(words,bits(p.y)); push(words,bits(p.z)); push(words,w);
    }

    fn ak_vk_akari_oct(n: AkVec3) -> U32 {
        let scale: F32 = 1.0/ak_geo_max_scalar(0.00001,abs(n.x)+abs(n.y)+abs(n.z));
        let mut x: F32 = n.x*scale;
        let mut y: F32 = n.y*scale;
        if n.z < 0.0 {
            let px: F32 = x; x = 1.0-abs(y); y = 1.0-abs(px);
            if n.x < 0.0 { x = -x; }
            if n.y < 0.0 { y = -y; }
        }
        let a: U32 = cast<U32>(cast<I32>(floor(x*32767.0+0.5))+65536);
        let b: U32 = cast<U32>(cast<I32>(floor(y*32767.0+0.5))+65536);
        return (a & 65535) | (b << 16);
    }

    fn ak_vk_akari_pack(words: &mut Buffer<U32>, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary,
        size: VkExtent2D, g: &mut AkAkariVolume, h: &mut AkAkariHistory) -> Unit {
        let mut q: AkVolumeQueue = zero<AkVolumeQueue>();
        let mut prep: AkPerfPrep = zero<AkPerfPrep>();
        ak_vk_akari_timed(words,world,camera,lib,size,g,h,&mut q,false,&mut prep,0);
    }

    // 4^3 bricks keep the eight trilinear taps close together. Only the
    // large grids need the second address lookup. Dense volumes fall back
    // to the old layout once the directory stops saving space.
    fn ak_vk_voxel_page(p: AkVec3, dim: USize) -> USize {
        return cast<USize>(floor(p.x))/4+dim*(cast<USize>(floor(p.y))/4+dim*(cast<USize>(floor(p.z))/4));
    }

    fn ak_vk_voxel_offset(p: AkVec3) -> USize {
        return cast<USize>(floor(p.x))%4+4*(cast<USize>(floor(p.y))%4+4*(cast<USize>(floor(p.z))%4));
    }

    fn ak_vk_voxel_directory(words: &mut Buffer<U32>, start: USize, g: &AkAkariVolume) -> USize {
        let cells: USize = start+60;
        let dim: USize = g.size/4;
        let dense: USize = cells+len(&g.index);
        if g.size < 96 || g.size%4 != 0 { return dense; }
        let mut base: USize = cells+dim*dim*dim;
        resize(words,base);
        for i in 0..len(&g.voxels) {
            let page: USize = cells+ak_vk_voxel_page(g.voxels[i].point,dim);
            if words[page] == 0 {
                words[page] = cast<U32>(base);
                base = base+64;
            }
        }
        if base >= dense {
            for i in cells..cells+dim*dim*dim { words[i] = 0; }
            return dense;
        }
        words[start+43] = cast<U32>(dim);
        return base;
    }

    fn ak_vk_akari_timed(words: &mut Buffer<U32>, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary,
        size: VkExtent2D, g: &mut AkAkariVolume, h: &mut AkAkariHistory, q: &mut AkVolumeQueue, interactive: Bool,
        prep: &mut AkPerfPrep, begin: U64) -> U64 {
        if camera.canvas || !ak_akari_enabled(world.post) {
            if len(&*words) > 6323 { words[6323] = 0; }
            q.obsolete = true; resize(&mut q.ready,0);
            return begin;
        }
        let p: AkPost = world.post;
        let w: USize = cast<USize>(size.width);
        let height: USize = cast<USize>(size.height);
        let stride: USize = ak_akari_stride(w,height);
        let valid: Bool = ak_akari_begin(h,camera,w,height,p);
        let start: USize = len(&*words);
        words[6323] = cast<U32>(start);
        resize(words,start+28);
        words[start] = cast<U32>((w+stride-1)/stride);
        words[start+1] = cast<U32>((height+stride-1)/stride);
        words[start+2] = cast<U32>(h.frame%8);
        words[start+3] = 0;
        if valid { words[start+3] = 1; }
        for i in 0..3 { words[start+4+i] = bits(p.values[8+i]); }
        words[start+7] = bits(p.values[12]);
        for i in 0..20 { words[start+8+i] = bits(p.akari[i]); }
        let inv: AkQuat = ak_akari_inverse(camera.view);
        ak_vk_akari_append(words,AkVec3(inv.x,inv.y,inv.z),bits(inv.w));
        let prev: AkQuat = h.previous.view;
        ak_vk_akari_append(words,AkVec3(prev.x,prev.y,prev.z),bits(prev.w));
        let delta: AkVec3 = ak_world_relative(camera.position,h.previous.position,1024.0);
        ak_vk_akari_append(words,ak_geo_rotate(prev,delta),0);
        let smooth: Bool = interactive && h.frame != 0 && h.previous.cut == camera.cut &&
            ak_geo_length_squared(delta) < 64.0 && abs(ak_geo_quat_multiply(h.previous.view,inv).w) >= 0.8660254;
        let enabled: Bool = p.akari[3] > 0.0 && (p.values[10] > 0.0 || p.akari[7] > 0.0);
        let mut mark: U64 = begin;
        let mut count: USize = 0;
        if enabled {
            mark = ak_volume_prepare(g,world,camera,lib,q,smooth,interactive,prep,begin);
            count = len(&g.voxels);
            prep.grid = g.size; prep.voxels = count;
        } else {
            // Keep one CPU volume warm, but expose no stale references to
            // shaders. Re-enabling runs the normal geometry + light checks.
            q.obsolete = true; resize(&mut q.ready,0);
            prep.grid = 0; prep.voxels = 0;
        }
        let corner: AkVec3 = ak_geo_add(g.start,ak_world_relative(g.anchor,camera.position,1024.0));
        ak_vk_akari_append(words,corner,0);
        resize(words,start+48);
        let origin: AkVec3 = ak_akari_origin(camera.position);
        let shift: AkVec3 = ak_akari_shift(camera.position,h.previous.position);
        ak_vk_akari_append(words,origin,0);
        ak_akari_motion(h,world,camera,valid);
        ak_vk_akari_append(words,delta,cast<U32>(len(&h.motion)));
        ak_vk_akari_append(words,shift,0);
        words[start+44] = 0;
        if enabled { words[start+44] = cast<U32>(g.size); }
        words[start+45] = cast<U32>(start+60);
        // Voxelization owns exactly one point per occupied cell. Scatter
        // its address while writing the payload, leaving empty cells zero.
        let mut base: USize = start+60;
        if enabled { base = ak_vk_voxel_directory(words,start,&*g); }
        let dim: USize = cast<USize>(words[start+43]);
        let tables: USize = base+9*count;
        let motion: USize = tables+1146;
        resize(words,motion+8*len(&h.motion));
        for i in 0..count {
            let v: AkAkariVoxel = g.voxels[i];
            let at: USize = base+i*9;
            if dim == 0 { words[start+60+ak_akari_index(v.point,g.size)] = cast<U32>(at); }
            else {
                let page: USize = cast<USize>(words[start+60+ak_vk_voxel_page(v.point,dim)]);
                words[page+ak_vk_voxel_offset(v.point)] = cast<U32>(at);
            }
            words[at] = bits(v.point.x); words[at+1] = bits(v.point.y); words[at+2] = bits(v.point.z);
            words[at+3] = ak_vk_akari_oct(v.normal);
            words[at+4] = bits(v.incident.x); words[at+5] = bits(v.incident.y); words[at+6] = bits(v.incident.z);
            words[at+7] = cast<U32>(floor(v.sky*65535.0+0.5)) | (cast<U32>(floor(v.visibility*65535.0+0.5)) << 16);
            words[at+8] = v.directions;
        }
        words[start+46] = cast<U32>(tables);
        let disc: AkAkariNet = ak_akari_disc_net();
        let screen: AkAkariNet = ak_akari_screen_net();
        for i in 0..573 {
            words[tables+i] = bits(disc.weights[i]);
            words[tables+573+i] = bits(screen.weights[i]);
        }
        words[start+47] = cast<U32>(motion);
        for i in 0..len(&h.motion) {
            let m: AkAkariMotion = h.motion[i];
            let at: USize = motion+i*8;
            words[at] = bits(m.q.x); words[at+1] = bits(m.q.y); words[at+2] = bits(m.q.z); words[at+3] = bits(m.q.w);
            let mut active: F32 = 0.0;
            if m.valid { active = 1.0; }
            if m.stable { active = 2.0; }
            words[at+4] = bits(m.offset.x); words[at+5] = bits(m.offset.y); words[at+6] = bits(m.offset.z);
            words[at+7] = bits(active);
        }
        return ak_prep_end(prep,11,mark);
    }

    unsafe fn ak_vk_akari_pipeline(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkAkari, binding: OpaqueHandle,
        code: Slice<U32>) -> AkVkStatus {
        let mut owner: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        {
            let target: &mut AkVkRenderTarget = resource_get_mut(&mut owner);
            let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(binding);
            let layout: AkVkStatus = ak_vk_pipeline_layout(api,device.logical,slice(&sets,0,1),32,48,&mut target.layout);
            if layout.result != 0 { return layout; }
            let shader: AkVkStatus = ak_vk_shader_module(api,device.logical,code,&mut target.vertex);
            if shader.result != 0 { return shader; }
            let stage: VkPipelineShaderStageCreateInfo = VkPipelineShaderStageCreateInfo(18,null<U8>(),0,32,target.vertex,data(utf8_bytes("main\0")),null<U8>());
            let info: VkComputePipelineCreateInfo = VkComputePipelineCreateInfo(29,null<U8>(),0,stage,target.layout,ak_vk_null(),-1);
            let result: I32 = call_trusted(vkCreateComputePipelines,api.createComputePipelines,device.logical,device.cache.handle_,1,
                as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut target.pipeline)));
            if result != 0 { return AkVkStatus(result,"vkCreateComputePipelines AKARI"); }
        }
        push(&mut state.pipelines,move owner);
        return ak_vk_ok();
    }

    unsafe fn ak_vk_akari_setup(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkAkari, binding: OpaqueHandle, size: VkExtent2D) -> AkVkStatus {
        let stride: U32 = cast<U32>(ak_akari_stride(cast<USize>(size.width),cast<USize>(size.height)));
        state.size = VkExtent2D((size.width+stride-1)/stride,(size.height+stride-1)/stride);
        state.bytes = cast<U64>(state.size.width)*cast<U64>(state.size.height)*224+331776;
        if state.bytes > cast<U64>(device.adapter.storage_range) { return AkVkStatus(-1003,"Vulkan AKARI storage range"); }
        let mut status: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut state.field),state.bytes,0x20,false);
        if status.result != 0 { return status; }
        {
            let code: Array<U32,20737> = ak_vk_akari_prepare_shader();
            status = ak_vk_akari_pipeline(api,device,state,binding,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,12774> = ak_vk_akari_trace_shader();
            status = ak_vk_akari_pipeline(api,device,state,binding,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,4252> = ak_vk_akari_denoise_shader();
            status = ak_vk_akari_pipeline(api,device,state,binding,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,5091> = ak_vk_akari_atlas_shader();
            status = ak_vk_akari_pipeline(api,device,state,binding,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
        }
        {
            let code: Array<U32,6607> = ak_vk_akari_temporal_shader();
            return ak_vk_akari_pipeline(api,device,state,binding,slice(&code,0,len(&code)));
        }
    }

    fn ak_vk_akari_plan(graph: &mut AkVkGraph, state: &AkVkAkari, p: AkPost, base: USize, normal: USize, emission: USize,
        depth: USize, atlas: USize, lights: USize) -> AkVkAkariPlan {
        let mut plan: AkVkAkariPlan = zero<AkVkAkariPlan>();
        if state.bytes == 0 || !ak_akari_enabled(p) { return plan; }
        let mut initial: AkVkAccess = zero<AkVkAccess>();
        if state.history.frame != 0 { initial = AkVkAccess(0x880,0x60,0,true,true); }
        plan.buffer_ = ak_vk_graph_buffer(graph,resource_get(&state.field).buffer_,initial);
        let sampled: AkVkAccess = AkVkAccess(0x800,0x20,5,false,true);
        let z: AkVkAccess = AkVkAccess(0x800,0x20,4,false,true);
        let passes: Array<USize,7> = array<Array<USize,7>>(0,6,1,2,3,4,5);
        for j in 0..7 {
            let i: USize = passes[j];
            if i == 6 && p.values[10] == 0.0 && p.akari[7] < 5.0 { continue; }
            if (i == 2 || i == 3) && (p.akari[2] == 0.0 || (p.values[10] == 0.0 && p.akari[7] < 5.0)) { continue; }
            plan.ids[i] = ak_vk_graph_pass(graph)+1;
            ak_vk_graph_use(graph,lights,AkVkAccess(0x800,0x20,0,false,true));
            if i <= 3 { ak_vk_graph_use(graph,base,sampled); }
            if i <= 1 {
                ak_vk_graph_use(graph,normal,sampled);
                ak_vk_graph_use(graph,emission,sampled);
                ak_vk_graph_use(graph,depth,z);
            }
            if i == 0 { ak_vk_graph_use(graph,atlas,z); }
            if i > 1 { ak_vk_graph_use(graph,depth,z); }
            ak_vk_graph_use(graph,plan.buffer_,AkVkAccess(0x800,0x60,0,true,i != 0 || state.history.frame != 0));
        }
        return plan;
    }

    unsafe fn ak_vk_akari_dispatch(api: &AkVkApi, cmd: OpaqueHandle, state: &AkVkAkari, set: OpaqueHandle,
        view: AkVkViewPush, pass_: USize) -> Unit {
        let pipeline: Array<USize,7> = array<Array<USize,7>>(0,1,1,1,2,4,3);
        let target: &AkVkRenderTarget = resource_get(&state.pipelines[pipeline[pass_]]);
        let mut params: AkVkViewPush = view;
        params.background[3] = cast<F32>(pass_);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,48,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        if pass_ == 6 { call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,8,7,1); }
        else { call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,(state.size.width+7)/8,(state.size.height+7)/8,1); }
    }
}
