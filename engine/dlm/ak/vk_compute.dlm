module ak.vk_compute
import ak.vk_deferred_pipeline
import ak.vk_compute_shaders
import ak.vk_grain_shader
import ak.vk_vfx_shaders
import ak.vk_volume_shader

native {
    unsafe fn ak_vk_compute_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle, waves: Bool) -> AkVkStatus {
        if waves {
            let fast: Array<U32,65548> = ak_vk_visibility_wave_shader();
            return ak_vk_compute_program(api,target,binding,slice(&fast,0,len(&fast)));
        }
        let code: Array<U32,52862> = ak_vk_visibility_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_volume_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,18246> = ak_vk_volume_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_hiz_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,1296> = ak_vk_hiz_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_rubble_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,25062> = ak_vk_rubble_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_rubble_dispatch(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        start: USize, phase: U32, count: USize, retained: USize) -> Unit {
        if count == 0 { return; }
        let params: Array<U32,4> = array<Array<U32,4>>(cast<U32>(start),phase,cast<U32>(retained),0);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>((count+63)/64),1,1);
    }

    unsafe fn ak_vk_grains_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,15660> = ak_vk_grains_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_compute_grains(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        start: USize, groups: USize, history: U64, mask: U64) -> Unit {
        let params: Array<U32,4> = array<Array<U32,4>>(cast<U32>(start),cast<U32>(history/4),
            cast<U32>(mask & U64(4294967295)),cast<U32>(mask >> 32));
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(groups),1,1);
    }

    unsafe fn ak_vk_vfx_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,5432> = ak_vk_vfx_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_compute_program(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle, code: Slice<U32>) -> AkVkStatus {
        return ak_vk_compute_program_push(api,target,binding,code,16);
    }

    unsafe fn ak_vk_compute_program_push(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle,
        code: Slice<U32>, bytes: U32) -> AkVkStatus {
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(binding);
        let layout: AkVkStatus = ak_vk_pipeline_layout(api,target.logical,slice(&sets,0,1),32,bytes,&mut target.layout);
        if layout.result != 0 { return layout; }
        let shader: AkVkStatus = ak_vk_shader_module(api,target.logical,code,&mut target.vertex);
        if shader.result != 0 { return shader; }
        let name: Slice<U8> = utf8_bytes("main\0");
        let stage: VkPipelineShaderStageCreateInfo = VkPipelineShaderStageCreateInfo(18,null<U8>(),0,32,target.vertex,data(name),null<U8>());
        let info: VkComputePipelineCreateInfo = VkComputePipelineCreateInfo(29,null<U8>(),0,stage,target.layout,ak_vk_null(),-1);
        let result: I32 = call_trusted(vkCreateComputePipelines,api.createComputePipelines,target.logical,target.pipeline_cache,1,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut target.pipeline)));
        return AkVkStatus(result,"vkCreateComputePipelines");
    }

    unsafe fn ak_vk_compute_vfx(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        start: USize, groups: USize) -> Unit {
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        let mut first: USize = 0;
        while first < groups {
            let params: Array<U32,4> = array<Array<U32,4>>(cast<U32>(start),cast<U32>(first),0,0);
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
            let mut count: USize = groups-first;
            if count > 65535 { count = 65535; }
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(count),1,1);
            first = first+count;
        }
    }

    unsafe fn ak_vk_compute_visibility(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        size: VkExtent2D, groups: USize, phase: U32) -> Unit {
        ak_vk_compute_mapped(api,cmd,target,set,size,groups,phase,0);
    }

    unsafe fn ak_vk_compute_mapped(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        size: VkExtent2D, groups: USize, phase: U32, emit_map: USize) -> Unit {
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        let mut first: USize = 0;
        // Phase 4 has a fixed dispatch. Pass the device-only detail offset in first.
        if phase == 4 { first = groups; }
        while phase == 0 || phase == 4 || first < groups {
            let mut start: U32 = cast<U32>(first);
            if emit_map != 0 { start = U32(2147483648) | cast<U32>(emit_map+first); }
            let params: Array<U32,4> = array<Array<U32,4>>(phase,start,size.width,size.height);
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
            if phase == 4 {
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,16,12,1);
                break;
            }
            if phase == 0 {
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,32,24,1);
                break;
            }
            let mut count: USize = groups-first;
            if count > 65535 { count = 65535; }
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(count),1,1);
            first = first+count;
        }
    }
}
