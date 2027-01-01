module ak.vk_deferred_pipeline
import ak.vk_pipeline
import ak.vk_meadow_shader

native {
    record AkVkRenderTarget repr(C) {
        logical: OpaqueHandle; pipeline_cache: OpaqueHandle; pass_: OpaqueHandle; framebuffer: OpaqueHandle; pipeline: OpaqueHandle; layout: OpaqueHandle;
        vertex: OpaqueHandle; fragment: OpaqueHandle; meadow: OpaqueHandle; land: OpaqueHandle; mesh_draw: RawFnPtr;
        drop_pass: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_framebuffer: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_pipeline: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_layout: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_shader: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    record AkVkLightDescriptors repr(C) {
        logical: OpaqueHandle; layout: OpaqueHandle; sampler: OpaqueHandle; lighting: OpaqueHandle; tone: OpaqueHandle;
        drop_layout: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_sampler: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    record AkVkProgram repr(C) {
        size: VkExtent2D; colors: U32; vertex_mode: U8; depth_test: Bool; depth_write: Bool; blend: Bool;
        reversed: Bool; stages: U32; push_bytes: U32;
    }

    unsafe fn ak_vk_target_destroy(target: &mut AkVkRenderTarget) -> Unit guarantees(NoUnwind) {
        let device: OpaqueHandle = target.logical;
        let void_: OpaqueHandle = ak_vk_null();
        if target.land != void_ { call_trusted(vkDestroyPipeline,target.drop_pipeline,device,target.land,null<U8>()); }
        if target.meadow != void_ { call_trusted(vkDestroyPipeline,target.drop_pipeline,device,target.meadow,null<U8>()); }
        if target.pipeline != void_ { call_trusted(vkDestroyPipeline,target.drop_pipeline,device,target.pipeline,null<U8>()); }
        if target.layout != void_ { call_trusted(vkDestroyPipelineLayout,target.drop_layout,device,target.layout,null<U8>()); }
        if target.fragment != void_ { call_trusted(vkDestroyShaderModule,target.drop_shader,device,target.fragment,null<U8>()); }
        if target.vertex != void_ { call_trusted(vkDestroyShaderModule,target.drop_shader,device,target.vertex,null<U8>()); }
        if target.framebuffer != void_ { call_trusted(vkDestroyFramebuffer,target.drop_framebuffer,device,target.framebuffer,null<U8>()); }
        if target.pass_ != void_ { call_trusted(vkDestroyRenderPass,target.drop_pass,device,target.pass_,null<U8>()); }
    }

    unsafe fn ak_vk_target_owner(api: &AkVkApi, device: &AkVkDevice) -> Resource<AkVkRenderTarget,ak_vk_target_destroy> {
        let void_: OpaqueHandle = ak_vk_null();
        return resource(AkVkRenderTarget(device.logical,device.cache.handle_,void_,void_,void_,void_,void_,void_,void_,void_,zero<RawFnPtr>(),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyRenderPass),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyFramebuffer),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyPipeline),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyPipelineLayout),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyShaderModule)));
    }

    unsafe fn ak_vk_target_program(api: &AkVkApi, target: &mut AkVkRenderTarget, sets: Slice<OpaqueHandle>,
        vertex: Slice<U32>, fragment: Slice<U32>, program: AkVkProgram) -> AkVkStatus {
        let mut stages: U32 = program.stages;
        if target.mesh_draw != zero<RawFnPtr>() { stages = stages | 128; }
        let layout: AkVkStatus = ak_vk_pipeline_layout(api,target.logical,sets,stages,program.push_bytes,&mut target.layout);
        if layout.result != 0 { return layout; }
        let vs: AkVkStatus = ak_vk_shader_module(api,target.logical,vertex,&mut target.vertex);
        if vs.result != 0 { return vs; }
        let fs: AkVkStatus = ak_vk_shader_module(api,target.logical,fragment,&mut target.fragment);
        if fs.result != 0 { return fs; }
        let info: AkVkGraphicsInfo = AkVkGraphicsInfo(program.size,target.pass_,target.layout,target.vertex,target.fragment,
            program.vertex_mode,program.colors,program.depth_test,program.depth_write,program.blend,program.reversed);
        let base: AkVkStatus = ak_vk_graphics_pipeline(api,target.logical,target.pipeline_cache,info,&mut target.pipeline);
        if base.result != 0 || target.mesh_draw == zero<RawFnPtr>() { return base; }
        // Both variants share the render pass, the fragment shader, the
        // descriptor sets and the identical push range, including picking.
        let mut shader: OpaqueHandle = ak_vk_null();
        let mut status: AkVkStatus = ak_vk_ok();
        if program.colors == 4 { status = ak_vk_meadow_pick(api,target.logical,&mut shader); }
        else { status = ak_vk_meadow_scene(api,target.logical,&mut shader); }
        if status.result == 0 {
            let mut grass: AkVkGraphicsInfo = info;
            grass.vertex_mode = 4;
            grass.vertex = shader;
            status = ak_vk_graphics_pipeline(api,target.logical,target.pipeline_cache,grass,&mut target.meadow);
            call_trusted(vkDestroyShaderModule,target.drop_shader,target.logical,shader,null<U8>());
        }
        if status.result != 0 {
            if status.result == -4 { return status; }
            os_console(utf8_bytes("AKENGINE: meadow mesh pipeline unavailable, using indexed grass\n"),true);
        }
        return base;
    }

    unsafe fn ak_vk_light_descriptors_destroy(state: &mut AkVkLightDescriptors) -> Unit guarantees(NoUnwind) {
        if state.layout != ak_vk_null() {
            call_trusted(vkDestroyDescriptorSetLayout,state.drop_layout,state.logical,state.layout,null<U8>());
        }
        if state.sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,state.drop_sampler,state.logical,state.sampler,null<U8>());
        }
    }

    unsafe fn ak_vk_light_descriptor_owner(api: &AkVkApi, device: OpaqueHandle) ->
        Resource<AkVkLightDescriptors,ak_vk_light_descriptors_destroy> {
        let void_: OpaqueHandle = ak_vk_null();
        return resource(AkVkLightDescriptors(device,void_,void_,void_,void_,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyDescriptorSetLayout),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroySampler)));
    }

    unsafe fn ak_vk_light_layout(api: &AkVkApi, descriptors: &mut AkVkLightDescriptors, akari: Bool) -> AkVkStatus {
        return ak_vk_light_layout_ex(api,descriptors,akari,false);
    }

    unsafe fn ak_vk_light_layout_ex(api: &AkVkApi, descriptors: &mut AkVkLightDescriptors, akari: Bool, rays: Bool) -> AkVkStatus {
        return ak_vk_light_layout_gi(api,descriptors,akari,rays,false,false);
    }

    unsafe fn ak_vk_light_layout_gi(api: &AkVkApi, descriptors: &mut AkVkLightDescriptors, akari: Bool, rays: Bool, indirect: Bool, mesh: Bool) -> AkVkStatus {
        let mut bindings: Array<VkDescriptorSetLayoutBinding,12> = array<Array<VkDescriptorSetLayoutBinding,12>>(
            VkDescriptorSetLayoutBinding(0,1,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(1,1,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(2,1,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(3,1,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(4,7,1,49,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(5,1,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(7,7,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(6,7,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(8,1000150000,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(9,7,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(10,7,1,48,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(11,1,1,16,null<OpaqueHandle>()));
        if mesh { bindings[4].stageFlags = bindings[4].stageFlags | 128; }
        let mut count: USize = 7;
        if akari { count = 8; }
        if rays {
            if !akari { bindings[7] = bindings[9]; }
            count = count+2;
            if indirect {
                if !akari { bindings[9] = bindings[10]; }
                count = count+1;
            }
        }
        bindings[count] = bindings[11];
        let layout: AkVkStatus = ak_vk_set_layout(api,descriptors.logical,slice(&bindings,0,count+1),&mut descriptors.layout);
        if layout.result != 0 { return layout; }
        let sampler: I32 = ak_vk_sampler(api,descriptors.logical,true,0,&mut descriptors.sampler);
        return AkVkStatus(sampler,"vkCreateSampler screen");
    }

    unsafe fn ak_vk_one_descriptor_set(api: &AkVkApi, frame: &AkVkFrame, layout: OpaqueHandle,
        descriptor: &mut OpaqueHandle) -> I32 {
        let info: VkDescriptorSetAllocateInfo = VkDescriptorSetAllocateInfo(34,null<U8>(),frame.descriptors,1,
            as_raw(borrowed_ptr(&layout)));
        return call_trusted(vkAllocateDescriptorSets,api.allocateDescriptorSets,frame.logical,
            as_raw(borrowed_ptr(&info)),as_raw(borrowed_ptr(descriptor)));
    }

    unsafe fn ak_vk_ssbo_descriptor(api: &AkVkApi, device: OpaqueHandle, descriptor: OpaqueHandle, binding: U32,
        buffer_: OpaqueHandle, bytes: U64) -> Unit {
        let buffer_info: VkDescriptorBufferInfo = VkDescriptorBufferInfo(buffer_,0,bytes);
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35;
        write_.dstSet = descriptor;
        write_.dstBinding = binding;
        write_.descriptorCount = 1;
        write_.descriptorType = 7;
        write_.pBufferInfo = as_raw(borrowed_ptr(&buffer_info));
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,device,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
    }

    unsafe fn ak_vk_set_screen_descriptors(api: &AkVkApi, frame: &AkVkFrame, descriptors: &mut AkVkLightDescriptors,
        views: Array<OpaqueHandle,4>, hdr: OpaqueHandle) -> AkVkStatus {
        let resolve: I32 = ak_vk_one_descriptor_set(api,frame,descriptors.layout,&mut descriptors.lighting);
        if resolve != 0 { return AkVkStatus(resolve,"vkAllocateDescriptorSets lighting"); }
        let tone: I32 = ak_vk_one_descriptor_set(api,frame,frame.set_layout,&mut descriptors.tone);
        if tone != 0 { return AkVkStatus(tone,"vkAllocateDescriptorSets tone map"); }
        for i in 0..3 {
            ak_vk_write_image_descriptor(api,frame.logical,descriptors.lighting,cast<U32>(i),descriptors.sampler,views[i],5);
        }
        ak_vk_write_image_descriptor(api,frame.logical,descriptors.lighting,3,descriptors.sampler,views[3],4);
        for i in 0..5 {
            ak_vk_write_image_descriptor(api,frame.logical,descriptors.tone,cast<U32>(i),descriptors.sampler,hdr,5);
        }
        return ak_vk_ok();
    }
}
