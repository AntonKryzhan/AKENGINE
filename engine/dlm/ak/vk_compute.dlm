module ak.vk_compute
import ak.vk_deferred_pipeline
import ak.vk_compute_shaders

native {
    unsafe fn ak_vk_compute_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(binding);
        let layout: AkVkStatus = ak_vk_pipeline_layout(api,target.logical,slice(&sets,0,1),32,16,&mut target.layout);
        if layout.result != 0 { return layout; }
        let code: Array<U32,4014> = ak_vk_visibility_shader();
        let shader: AkVkStatus = ak_vk_shader_module(api,target.logical,slice(&code,0,len(&code)),&mut target.vertex);
        if shader.result != 0 { return shader; }
        let name: Slice<U8> = utf8_bytes("main\0");
        let stage: VkPipelineShaderStageCreateInfo = VkPipelineShaderStageCreateInfo(18,null<U8>(),0,32,target.vertex,data(name),null<U8>());
        let info: VkComputePipelineCreateInfo = VkComputePipelineCreateInfo(29,null<U8>(),0,stage,target.layout,ak_vk_null(),-1);
        let result: I32 = call_trusted(vkCreateComputePipelines,api.createComputePipelines,target.logical,ak_vk_null(),1,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut target.pipeline)));
        return AkVkStatus(result,"vkCreateComputePipelines visibility");
    }

    unsafe fn ak_vk_compute_visibility(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle,
        size: VkExtent2D, groups: USize, phase: U32) -> Unit {
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        let mut first: USize = 0;
        while phase == 0 || first < groups {
            let params: Array<U32,4> = array<Array<U32,4>>(phase,cast<U32>(first),size.width,size.height);
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
            if phase == 0 {
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,8,6,1);
                break;
            }
            let mut count: USize = groups-first;
            if count > 65535 { count = 65535; }
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(count),1,1);
            first = first+count;
        }
    }
}
