module ak.vk_pipeline
import ak.vk_memory
import ak.vk_shaders

native {
    record AkVkFrame repr(C) {
        logical: OpaqueHandle; commands: OpaqueHandle;
        pool: OpaqueHandle;
        fence: OpaqueHandle;
        render_pass: OpaqueHandle;
        framebuffer: OpaqueHandle;
        vertex: OpaqueHandle;
        fragment: OpaqueHandle;
        set_layout: OpaqueHandle;
        pipeline_layout: OpaqueHandle;
        pipeline: OpaqueHandle;
        descriptors: OpaqueHandle;
        repeat_sampler: OpaqueHandle;
        clamp_sampler: OpaqueHandle;
        drop_commandPool: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_fence: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_renderPass: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_framebuffer: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_shaderModule: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_descriptorSetLayout: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_pipelineLayout: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_pipeline: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_descriptorPool: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_sampler: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }

    unsafe fn ak_vk_frame_destroy(frame: &mut AkVkFrame) -> Unit guarantees(NoUnwind) {
        if frame.pipeline != ak_vk_null() {
            call_trusted(vkDestroyPipeline,frame.drop_pipeline,frame.logical,frame.pipeline,null<U8>());
        }
        if frame.framebuffer != ak_vk_null() {
            call_trusted(vkDestroyFramebuffer,frame.drop_framebuffer,frame.logical,frame.framebuffer,null<U8>());
        }
        if frame.descriptors != ak_vk_null() {
            call_trusted(vkDestroyDescriptorPool,frame.drop_descriptorPool,frame.logical,frame.descriptors,null<U8>());
        }
        if frame.clamp_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.clamp_sampler,null<U8>());
        }
        if frame.repeat_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.repeat_sampler,null<U8>());
        }
        if frame.pipeline_layout != ak_vk_null() {
            call_trusted(vkDestroyPipelineLayout,frame.drop_pipelineLayout,frame.logical,frame.pipeline_layout,null<U8>());
        }
        if frame.set_layout != ak_vk_null() {
            call_trusted(vkDestroyDescriptorSetLayout,frame.drop_descriptorSetLayout,frame.logical,frame.set_layout,null<U8>());
        }
        if frame.fragment != ak_vk_null() {
            call_trusted(vkDestroyShaderModule,frame.drop_shaderModule,frame.logical,frame.fragment,null<U8>());
        }
        if frame.vertex != ak_vk_null() {
            call_trusted(vkDestroyShaderModule,frame.drop_shaderModule,frame.logical,frame.vertex,null<U8>());
        }
        if frame.render_pass != ak_vk_null() {
            call_trusted(vkDestroyRenderPass,frame.drop_renderPass,frame.logical,frame.render_pass,null<U8>());
        }
        if frame.fence != ak_vk_null() {
            call_trusted(vkDestroyFence,frame.drop_fence,frame.logical,frame.fence,null<U8>());
        }
        if frame.pool != ak_vk_null() {
            call_trusted(vkDestroyCommandPool,frame.drop_commandPool,frame.logical,frame.pool,null<U8>());
        }
    }

    unsafe fn ak_vk_frame_owner(api: &AkVkApi, device: &AkVkDevice) -> Resource<AkVkFrame,ak_vk_frame_destroy> {
        let void_: OpaqueHandle = ak_vk_null();
        return resource(AkVkFrame(device.logical,void_,void_,void_,void_,void_,void_,void_,
            void_,void_,void_,void_,void_,void_,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyCommandPool),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyFence),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyRenderPass),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyFramebuffer),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyShaderModule),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyDescriptorSetLayout),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyPipelineLayout),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyPipeline),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyDescriptorPool),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroySampler)));
    }

    unsafe fn ak_vk_create_commands(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkVkFrame) -> AkVkStatus {
        let pool_info: VkCommandPoolCreateInfo = VkCommandPoolCreateInfo(39,null<U8>(),1,device.adapter.queue_family);
        let pool: I32 = call_trusted(vkCreateCommandPool,api.createCommandPool,device.logical,
            as_raw(borrowed_ptr(&pool_info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.pool)));
        if pool != 0 { return AkVkStatus(pool,"vkCreateCommandPool"); }
        let cmd_info: VkCommandBufferAllocateInfo = VkCommandBufferAllocateInfo(40,null<U8>(),frame.pool,0,1);
        let commands: I32 = call_trusted(vkAllocateCommandBuffers,api.allocateCommandBuffers,device.logical,
            as_raw(borrowed_ptr(&cmd_info)),as_raw(borrowed_ptr(&mut frame.commands)));
        if commands != 0 { return AkVkStatus(commands,"vkAllocateCommandBuffers"); }
        let fence_info: VkFenceCreateInfo = VkFenceCreateInfo(8,null<U8>(),0);
        let fence: I32 = call_trusted(vkCreateFence,api.createFence,device.logical,as_raw(borrowed_ptr(&fence_info)),
            null<U8>(),as_raw(borrowed_ptr(&mut frame.fence)));
        return AkVkStatus(fence,"vkCreateFence");
    }

    unsafe fn ak_vk_pass(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkVkFrame, size: VkExtent2D,
        color_view: OpaqueHandle, depth_view: OpaqueHandle) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            VkAttachmentDescription(0,43,1,1,0,2,1,0,6),
            VkAttachmentDescription(0,device.adapter.depth_format,1,1,1,2,1,0,3));
        let color: VkAttachmentReference = VkAttachmentReference(0,2);
        let depth: VkAttachmentReference = VkAttachmentReference(1,3);
        let mut subpass: VkSubpassDescription = zero<VkSubpassDescription>();
        subpass.colorAttachmentCount = 1;
        subpass.pColorAttachments = as_raw(borrowed_ptr(&color));
        subpass.pDepthStencilAttachment = as_raw(borrowed_ptr(&depth));
        let outside: U32 = 4294967295;
        let dependencies: Array<VkSubpassDependency,2> = array<Array<VkSubpassDependency,2>>(
            VkSubpassDependency(outside,0,1,0x500,0,0x500,0),
            VkSubpassDependency(0,outside,0x400,0x1000,0x100,0x800,0));
        let info: VkRenderPassCreateInfo = VkRenderPassCreateInfo(38,null<U8>(),0,2,data(&attachments),
            1,as_raw(borrowed_ptr(&subpass)),2,data(&dependencies));
        let pass: I32 = call_trusted(vkCreateRenderPass,api.createRenderPass,device.logical,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.render_pass)));
        if pass != 0 { return AkVkStatus(pass,"vkCreateRenderPass"); }
        let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(color_view,depth_view);
        let fb_info: VkFramebufferCreateInfo = VkFramebufferCreateInfo(37,null<U8>(),0,frame.render_pass,
            2,data(&views),size.width,size.height,1);
        let target: I32 = call_trusted(vkCreateFramebuffer,api.createFramebuffer,device.logical,
            as_raw(borrowed_ptr(&fb_info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.framebuffer)));
        return AkVkStatus(target,"vkCreateFramebuffer");
    }

    unsafe fn ak_vk_layout(api: &AkVkApi, frame: &mut AkVkFrame) -> AkVkStatus {
        let binding: VkDescriptorSetLayoutBinding = VkDescriptorSetLayoutBinding(0,1,1,16,null<OpaqueHandle>());
        let set: VkDescriptorSetLayoutCreateInfo = VkDescriptorSetLayoutCreateInfo(32,null<U8>(),0,1,as_raw(borrowed_ptr(&binding)));
        let desc: I32 = call_trusted(vkCreateDescriptorSetLayout,api.createDescriptorSetLayout,frame.logical,
            as_raw(borrowed_ptr(&set)),null<U8>(),as_raw(borrowed_ptr(&mut frame.set_layout)));
        if desc != 0 { return AkVkStatus(desc,"vkCreateDescriptorSetLayout"); }
        let push_: VkPushConstantRange = VkPushConstantRange(17,0,48);
        let layout: VkPipelineLayoutCreateInfo = VkPipelineLayoutCreateInfo(30,null<U8>(),0,1,as_raw(borrowed_ptr(&frame.set_layout)),
            1,as_raw(borrowed_ptr(&push_)));
        let result: I32 = call_trusted(vkCreatePipelineLayout,api.createPipelineLayout,frame.logical,
            as_raw(borrowed_ptr(&layout)),null<U8>(),as_raw(borrowed_ptr(&mut frame.pipeline_layout)));
        return AkVkStatus(result,"vkCreatePipelineLayout");
    }

    unsafe fn ak_vk_shader_modules(api: &AkVkApi, frame: &mut AkVkFrame) -> AkVkStatus {
        let vertex: Array<U32,435> = ak_vk_vertex_shader();
        let frag: Array<U32,458> = ak_vk_fragment_shader();
        let vertex_info: VkShaderModuleCreateInfo = VkShaderModuleCreateInfo(16,null<U8>(),0,len(&vertex)*4,data(&vertex));
        let fragment_info: VkShaderModuleCreateInfo = VkShaderModuleCreateInfo(16,null<U8>(),0,len(&frag)*4,data(&frag));
        let first: I32 = call_trusted(vkCreateShaderModule,api.createShaderModule,frame.logical,
            as_raw(borrowed_ptr(&vertex_info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.vertex)));
        if first != 0 { return AkVkStatus(first,"vkCreateShaderModule vertex"); }
        let second: I32 = call_trusted(vkCreateShaderModule,api.createShaderModule,frame.logical,
            as_raw(borrowed_ptr(&fragment_info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.fragment)));
        return AkVkStatus(second,"vkCreateShaderModule fragment");
    }

    unsafe fn ak_vk_graphics(api: &AkVkApi, frame: &mut AkVkFrame, size: VkExtent2D, reversed: Bool) -> AkVkStatus {
        let name: Slice<U8> = utf8_bytes("main\0");
        let shaders: Array<VkPipelineShaderStageCreateInfo,2> = array<Array<VkPipelineShaderStageCreateInfo,2>>(
            VkPipelineShaderStageCreateInfo(18,null<U8>(),0,1,frame.vertex,data(name),null<U8>()),
            VkPipelineShaderStageCreateInfo(18,null<U8>(),0,16,frame.fragment,data(name),null<U8>()));
        let binding: VkVertexInputBindingDescription = VkVertexInputBindingDescription(0,32,0);
        let attributes: Array<VkVertexInputAttributeDescription,3> = array<Array<VkVertexInputAttributeDescription,3>>(
            VkVertexInputAttributeDescription(0,0,106,0),VkVertexInputAttributeDescription(1,0,106,12),
            VkVertexInputAttributeDescription(2,0,103,24));
        let vertices: VkPipelineVertexInputStateCreateInfo = VkPipelineVertexInputStateCreateInfo(19,null<U8>(),0,
            1,as_raw(borrowed_ptr(&binding)),3,data(&attributes));
        let assembly: VkPipelineInputAssemblyStateCreateInfo = VkPipelineInputAssemblyStateCreateInfo(20,null<U8>(),0,3,0);
        let viewport: VkViewport = VkViewport(0.0,0.0,cast<F32>(size.width),cast<F32>(size.height),0.0,1.0);
        let scissor: VkRect2D = VkRect2D(VkOffset2D(0,0),size);
        let viewports: VkPipelineViewportStateCreateInfo = VkPipelineViewportStateCreateInfo(22,null<U8>(),0,
            1,as_raw(borrowed_ptr(&viewport)),1,as_raw(borrowed_ptr(&scissor)));
        let mut raster: VkPipelineRasterizationStateCreateInfo = zero<VkPipelineRasterizationStateCreateInfo>();
        raster.sType = 23;
        raster.lineWidth = 1.0;
        let mut samples: VkPipelineMultisampleStateCreateInfo = zero<VkPipelineMultisampleStateCreateInfo>();
        samples.sType = 24;
        samples.rasterizationSamples = 1;
        let mut depth: VkPipelineDepthStencilStateCreateInfo = zero<VkPipelineDepthStencilStateCreateInfo>();
        depth.sType = 25;
        depth.depthTestEnable = 1;
        depth.depthWriteEnable = 1;
        depth.depthCompareOp = 1;
        depth.maxDepthBounds = 1.0;
        if reversed { depth.depthCompareOp = 4; }
        let color: VkPipelineColorBlendAttachmentState = VkPipelineColorBlendAttachmentState(0,0,0,0,0,0,0,15);
        let mut blend: VkPipelineColorBlendStateCreateInfo = zero<VkPipelineColorBlendStateCreateInfo>();
        blend.sType = 26;
        blend.attachmentCount = 1;
        blend.pAttachments = as_raw(borrowed_ptr(&color));

        let mut info: VkGraphicsPipelineCreateInfo = zero<VkGraphicsPipelineCreateInfo>();
        info.sType = 28;
        info.stageCount = 2;
        info.pStages = data(&shaders);
        info.pVertexInputState = as_raw(borrowed_ptr(&vertices));
        info.pInputAssemblyState = as_raw(borrowed_ptr(&assembly));
        info.pViewportState = as_raw(borrowed_ptr(&viewports));
        info.pRasterizationState = as_raw(borrowed_ptr(&raster));
        info.pMultisampleState = as_raw(borrowed_ptr(&samples));
        info.pDepthStencilState = as_raw(borrowed_ptr(&depth));
        info.pColorBlendState = as_raw(borrowed_ptr(&blend));
        info.layout = frame.pipeline_layout;
        info.renderPass = frame.render_pass;
        info.basePipelineIndex = -1;
        let result: I32 = call_trusted(vkCreateGraphicsPipelines,api.createGraphicsPipelines,frame.logical,ak_vk_null(),1,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.pipeline)));
        return AkVkStatus(result,"vkCreateGraphicsPipelines");
    }

    unsafe fn ak_vk_sampler(api: &AkVkApi, device: OpaqueHandle, clamp_: Bool, sampler: &mut OpaqueHandle) -> I32 {
        let mut info: VkSamplerCreateInfo = zero<VkSamplerCreateInfo>();
        info.sType = 31;
        info.magFilter = 1;
        info.minFilter = 1;
        info.mipmapMode = 1;
        info.maxLod = 16.0;
        if clamp_ { info.addressModeU = 2; info.addressModeV = 2; info.addressModeW = 2; }
        return call_trusted(vkCreateSampler,api.createSampler,device,as_raw(borrowed_ptr(&info)),null<U8>(),
            as_raw(borrowed_ptr(sampler)));
    }

    unsafe fn ak_vk_descriptor_pool(api: &AkVkApi, frame: &mut AkVkFrame, count: U32) -> AkVkStatus {
        let repeat_: I32 = ak_vk_sampler(api,frame.logical,false,&mut frame.repeat_sampler);
        if repeat_ != 0 { return AkVkStatus(repeat_,"vkCreateSampler repeat"); }
        let clamp_: I32 = ak_vk_sampler(api,frame.logical,true,&mut frame.clamp_sampler);
        if clamp_ != 0 { return AkVkStatus(clamp_,"vkCreateSampler clamp"); }
        let size: VkDescriptorPoolSize = VkDescriptorPoolSize(1,count);
        let info: VkDescriptorPoolCreateInfo = VkDescriptorPoolCreateInfo(33,null<U8>(),0,count,1,as_raw(borrowed_ptr(&size)));
        let created: I32 = call_trusted(vkCreateDescriptorPool,api.createDescriptorPool,frame.logical,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut frame.descriptors)));
        return AkVkStatus(created,"vkCreateDescriptorPool");
    }

    unsafe fn ak_vk_descriptor_sets(api: &AkVkApi, frame: &AkVkFrame, result: &mut Buffer<OpaqueHandle>, count: USize) -> AkVkStatus {
        resize(result,count);
        let mut layouts: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(count);
        for i in 0..count { layouts[i] = frame.set_layout; }
        let info: VkDescriptorSetAllocateInfo = VkDescriptorSetAllocateInfo(34,null<U8>(),frame.descriptors,
            cast<U32>(count),data(&layouts));
        let created: I32 = call_trusted(vkAllocateDescriptorSets,api.allocateDescriptorSets,frame.logical,
            as_raw(borrowed_ptr(&info)),data(result));
        return AkVkStatus(created,"vkAllocateDescriptorSets");
    }

    unsafe fn ak_vk_update_texture(api: &AkVkApi, frame: &AkVkFrame, texture: OpaqueHandle, view: OpaqueHandle, clamp_: Bool) -> Unit {
        let mut sampler: OpaqueHandle = frame.repeat_sampler;
        if clamp_ { sampler = frame.clamp_sampler; }
        let image: VkDescriptorImageInfo = VkDescriptorImageInfo(sampler,view,5);
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35;
        write_.dstSet = texture;
        write_.descriptorCount = 1;
        write_.descriptorType = 1;
        write_.pImageInfo = as_raw(borrowed_ptr(&image));
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,frame.logical,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
    }
}
