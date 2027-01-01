module ak.vk_pipeline
import ak.vk_memory
import ak.vk_shaders
import ak.geometry

native {
    // Vertex mode 1 consumes lighting at location 1, mode 2 consumes a normal at location 3.
    record AkVkVertex repr(C) { p: AkVec3; light_or_normal: AkVec3; u: F32; v: F32; }
    record AkVkGraphicsInfo repr(C) {
        size: VkExtent2D; pass_: OpaqueHandle; layout: OpaqueHandle; vertex: OpaqueHandle; fragment: OpaqueHandle;
        vertex_mode: U8; colors: U32; depth_test: Bool; depth_write: Bool; blend: Bool; reversed: Bool;
    }
    record AkVkFrame repr(C) {
        logical: OpaqueHandle; pipeline_cache: OpaqueHandle; commands: OpaqueHandle;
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
        fsr_repeat: OpaqueHandle; fsr_clamp: OpaqueHandle;
        repeat_sampler: OpaqueHandle;
        point_repeat_sampler: OpaqueHandle;
        clamp_sampler: OpaqueHandle;
        point_clamp_sampler: OpaqueHandle;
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
        if frame.fsr_repeat != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.fsr_repeat,null<U8>());
        }
        if frame.fsr_clamp != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.fsr_clamp,null<U8>());
        }
        if frame.clamp_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.clamp_sampler,null<U8>());
        }
        if frame.point_clamp_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.point_clamp_sampler,null<U8>());
        }
        if frame.repeat_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.repeat_sampler,null<U8>());
        }
        if frame.point_repeat_sampler != ak_vk_null() {
            call_trusted(vkDestroySampler,frame.drop_sampler,frame.logical,frame.point_repeat_sampler,null<U8>());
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
        return resource(AkVkFrame(device.logical,device.cache.handle_,void_,void_,void_,void_,void_,void_,void_,void_,void_,
            void_,void_,void_,void_,void_,void_,void_,void_,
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

    unsafe fn ak_vk_target_pass(api: &AkVkApi, device: OpaqueHandle, size: VkExtent2D,
        attachments: Slice<VkAttachmentDescription>, views: Slice<OpaqueHandle>, colors: USize, depth_layout: U32,
        pass_: &mut OpaqueHandle, framebuffer: &mut OpaqueHandle) -> AkVkStatus {
        let mut color: Buffer<VkAttachmentReference> = buffer<VkAttachmentReference>(colors);
        for i in 0..colors { color[i] = VkAttachmentReference(cast<U32>(i),2); }
        let depth: VkAttachmentReference = VkAttachmentReference(cast<U32>(colors),depth_layout);
        let mut subpass: VkSubpassDescription = zero<VkSubpassDescription>();
        subpass.colorAttachmentCount = cast<U32>(colors);
        subpass.pColorAttachments = data(&color);
        if depth_layout != 0 { subpass.pDepthStencilAttachment = as_raw(borrowed_ptr(&depth)); }
        let info: VkRenderPassCreateInfo = VkRenderPassCreateInfo(38,null<U8>(),0,cast<U32>(len(attachments)),data(attachments),
            1,as_raw(borrowed_ptr(&subpass)),0,null<VkSubpassDependency>());
        let created: I32 = call_trusted(vkCreateRenderPass,api.createRenderPass,device,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(pass_)));
        if created != 0 { return AkVkStatus(created,"vkCreateRenderPass"); }
        if len(views) == 0 { return ak_vk_ok(); }
        return ak_vk_framebuffer(api,device,*pass_,size,views,framebuffer);
    }

    unsafe fn ak_vk_framebuffer(api: &AkVkApi, device: OpaqueHandle, pass_: OpaqueHandle, size: VkExtent2D,
        views: Slice<OpaqueHandle>, framebuffer: &mut OpaqueHandle) -> AkVkStatus {
        let fb_info: VkFramebufferCreateInfo = VkFramebufferCreateInfo(37,null<U8>(),0,pass_,
            cast<U32>(len(views)),data(views),size.width,size.height,1);
        let target: I32 = call_trusted(vkCreateFramebuffer,api.createFramebuffer,device,
            as_raw(borrowed_ptr(&fb_info)),null<U8>(),as_raw(borrowed_ptr(framebuffer)));
        return AkVkStatus(target,"vkCreateFramebuffer");
    }

    unsafe fn ak_vk_pass(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkVkFrame, size: VkExtent2D,
        color_view: OpaqueHandle, depth_view: OpaqueHandle) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            VkAttachmentDescription(0,43,1,1,0,2,1,2,2),
            VkAttachmentDescription(0,device.adapter.depth_format,1,1,1,2,1,3,3));
        let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(color_view,depth_view);
        return ak_vk_target_pass(api,device.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut frame.render_pass,&mut frame.framebuffer);
    }

    unsafe fn ak_vk_set_layout(api: &AkVkApi, device: OpaqueHandle, bindings: Slice<VkDescriptorSetLayoutBinding>,
        output: &mut OpaqueHandle) -> AkVkStatus {
        let set: VkDescriptorSetLayoutCreateInfo = VkDescriptorSetLayoutCreateInfo(32,null<U8>(),0,
            cast<U32>(len(bindings)),data(bindings));
        let result: I32 = call_trusted(vkCreateDescriptorSetLayout,api.createDescriptorSetLayout,device,
            as_raw(borrowed_ptr(&set)),null<U8>(),as_raw(borrowed_ptr(output)));
        return AkVkStatus(result,"vkCreateDescriptorSetLayout");
    }

    unsafe fn ak_vk_pipeline_layout(api: &AkVkApi, device: OpaqueHandle, layouts: Slice<OpaqueHandle>, stages: U32,
        bytes: U32, output: &mut OpaqueHandle) -> AkVkStatus {
        let push_: VkPushConstantRange = VkPushConstantRange(stages,0,bytes);
        let mut layout: VkPipelineLayoutCreateInfo = zero<VkPipelineLayoutCreateInfo>();
        layout.sType = 30;
        layout.setLayoutCount = cast<U32>(len(layouts));
        layout.pSetLayouts = data(layouts);
        if bytes != 0 {
            layout.pushConstantRangeCount = 1;
            layout.pPushConstantRanges = as_raw(borrowed_ptr(&push_));
        }
        let result: I32 = call_trusted(vkCreatePipelineLayout,api.createPipelineLayout,device,
            as_raw(borrowed_ptr(&layout)),null<U8>(),as_raw(borrowed_ptr(output)));
        return AkVkStatus(result,"vkCreatePipelineLayout");
    }

    unsafe fn ak_vk_material_layout(api: &AkVkApi, frame: &mut AkVkFrame) -> AkVkStatus {
        let bindings: Array<VkDescriptorSetLayoutBinding,1> = array<Array<VkDescriptorSetLayoutBinding,1>>(
            VkDescriptorSetLayoutBinding(0,1,1,16,null<OpaqueHandle>()));
        return ak_vk_set_layout(api,frame.logical,slice(&bindings,0,1),&mut frame.set_layout);
    }

    unsafe fn ak_vk_layout(api: &AkVkApi, frame: &mut AkVkFrame) -> AkVkStatus {
        let result: AkVkStatus = ak_vk_material_layout(api,frame);
        if result.result != 0 { return result; }
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(frame.set_layout);
        return ak_vk_pipeline_layout(api,frame.logical,slice(&sets,0,1),17,48,&mut frame.pipeline_layout);
    }

    unsafe fn ak_vk_shader_module(api: &AkVkApi, device: OpaqueHandle, words: Slice<U32>, output: &mut OpaqueHandle) -> AkVkStatus {
        let info: VkShaderModuleCreateInfo = VkShaderModuleCreateInfo(16,null<U8>(),0,len(words)*4,data(words));
        let result: I32 = call_trusted(vkCreateShaderModule,api.createShaderModule,device,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(output)));
        return AkVkStatus(result,"vkCreateShaderModule");
    }

    unsafe fn ak_vk_shader_modules(api: &AkVkApi, frame: &mut AkVkFrame) -> AkVkStatus {
        let vertex: Array<U32,435> = ak_vk_vertex_shader();
        let frag: Array<U32,458> = ak_vk_fragment_shader();
        let first: AkVkStatus = ak_vk_shader_module(api,frame.logical,slice(&vertex,0,len(&vertex)),&mut frame.vertex);
        if first.result != 0 { return first; }
        return ak_vk_shader_module(api,frame.logical,slice(&frag,0,len(&frag)),&mut frame.fragment);
    }

    unsafe fn ak_vk_graphics_pipeline(api: &AkVkApi, device: OpaqueHandle, cache: OpaqueHandle, target: AkVkGraphicsInfo,
        pipeline: &mut OpaqueHandle) -> AkVkStatus {
        let name: Slice<U8> = utf8_bytes("main\0");
        let mut shaders: Array<VkPipelineShaderStageCreateInfo,2> = array<Array<VkPipelineShaderStageCreateInfo,2>>(
            VkPipelineShaderStageCreateInfo(18,null<U8>(),0,1,target.vertex,data(name),null<U8>()),
            VkPipelineShaderStageCreateInfo(18,null<U8>(),0,16,target.fragment,data(name),null<U8>()));
        let binding: VkVertexInputBindingDescription = VkVertexInputBindingDescription(0,cast<U32>(size_of<AkVkVertex>()),0);
        let mut attributes: Array<VkVertexInputAttributeDescription,3> = array<Array<VkVertexInputAttributeDescription,3>>(
            VkVertexInputAttributeDescription(0,0,106,0),VkVertexInputAttributeDescription(1,0,106,12),
            VkVertexInputAttributeDescription(2,0,103,24));
        if target.vertex_mode == 2 || target.vertex_mode == 3 { attributes[1] = VkVertexInputAttributeDescription(3,0,106,12); }
        let mut vertices: VkPipelineVertexInputStateCreateInfo = zero<VkPipelineVertexInputStateCreateInfo>();
        vertices.sType = 19;
        if target.vertex_mode != 0 {
            vertices.vertexBindingDescriptionCount = 1;
            vertices.pVertexBindingDescriptions = as_raw(borrowed_ptr(&binding));
            vertices.vertexAttributeDescriptionCount = 3;
            vertices.pVertexAttributeDescriptions = data(&attributes);
        }
        let assembly: VkPipelineInputAssemblyStateCreateInfo = VkPipelineInputAssemblyStateCreateInfo(20,null<U8>(),0,3,0);
        let viewport: VkViewport = VkViewport(0.0,0.0,cast<F32>(target.size.width),cast<F32>(target.size.height),0.0,1.0);
        let scissor: VkRect2D = VkRect2D(VkOffset2D(0,0),target.size);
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
        if target.depth_test { depth.depthTestEnable = 1; }
        if target.depth_write { depth.depthWriteEnable = 1; }
        depth.depthCompareOp = 1;
        depth.maxDepthBounds = 1.0;
        if target.reversed { depth.depthCompareOp = 4; }
        let mut color: VkPipelineColorBlendAttachmentState = VkPipelineColorBlendAttachmentState(0,0,0,0,0,0,0,15);
        if target.blend {
            color = VkPipelineColorBlendAttachmentState(1,1,7,0,1,7,0,15);
        }
        let mut colors: Buffer<VkPipelineColorBlendAttachmentState> = buffer<VkPipelineColorBlendAttachmentState>(cast<USize>(target.colors));
        for i in 0..len(&colors) { colors[i] = color; }
        let mut blend: VkPipelineColorBlendStateCreateInfo = zero<VkPipelineColorBlendStateCreateInfo>();
        blend.sType = 26;
        blend.attachmentCount = target.colors;
        blend.pAttachments = data(&colors);

        let mut info: VkGraphicsPipelineCreateInfo = zero<VkGraphicsPipelineCreateInfo>();
        info.sType = 28;
        info.stageCount = 2;
        if target.vertex_mode == 4 { shaders[0].stage = 128; }
        info.pStages = data(&shaders);
        if target.vertex_mode != 4 {
            info.pVertexInputState = as_raw(borrowed_ptr(&vertices));
            info.pInputAssemblyState = as_raw(borrowed_ptr(&assembly));
        }
        info.pViewportState = as_raw(borrowed_ptr(&viewports));
        info.pRasterizationState = as_raw(borrowed_ptr(&raster));
        info.pMultisampleState = as_raw(borrowed_ptr(&samples));
        info.pDepthStencilState = as_raw(borrowed_ptr(&depth));
        info.pColorBlendState = as_raw(borrowed_ptr(&blend));
        let dynamic: Array<U32,2> = array<Array<U32,2>>(0,1);
        let states: VkPipelineDynamicStateCreateInfo = VkPipelineDynamicStateCreateInfo(27,null<U8>(),0,2,data(&dynamic));
        if target.vertex_mode == 3 { info.pDynamicState = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&states)))); }
        info.layout = target.layout;
        info.renderPass = target.pass_;
        info.basePipelineIndex = -1;
        let result: I32 = call_trusted(vkCreateGraphicsPipelines,api.createGraphicsPipelines,device,cache,1,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(pipeline)));
        return AkVkStatus(result,"vkCreateGraphicsPipelines");
    }

    unsafe fn ak_vk_graphics(api: &AkVkApi, frame: &mut AkVkFrame, size: VkExtent2D, reversed: Bool) -> AkVkStatus {
        let target: AkVkGraphicsInfo = AkVkGraphicsInfo(size,frame.render_pass,frame.pipeline_layout,frame.vertex,frame.fragment,
            1,1,true,true,false,reversed);
        return ak_vk_graphics_pipeline(api,frame.logical,frame.pipeline_cache,target,&mut frame.pipeline);
    }

    unsafe fn ak_vk_sampler(api: &AkVkApi, device: OpaqueHandle, clamp_: Bool, filter: U32, sampler: &mut OpaqueHandle) -> I32 {
        return ak_vk_sampler_lod(api,device,clamp_,filter,0.0,sampler);
    }

    unsafe fn ak_vk_sampler_lod(api: &AkVkApi, device: OpaqueHandle, clamp_: Bool, filter: U32, bias: F32, sampler: &mut OpaqueHandle) -> I32 {
        let mut info: VkSamplerCreateInfo = zero<VkSamplerCreateInfo>();
        info.mipLodBias = bias;
        info.sType = 31;
        info.magFilter = filter;
        info.minFilter = filter;
        info.mipmapMode = filter;
        info.maxLod = 16.0;
        if clamp_ { info.addressModeU = 2; info.addressModeV = 2; info.addressModeW = 2; }
        return call_trusted(vkCreateSampler,api.createSampler,device,as_raw(borrowed_ptr(&info)),null<U8>(),
            as_raw(borrowed_ptr(sampler)));
    }

    unsafe fn ak_vk_descriptor_pool(api: &AkVkApi, frame: &mut AkVkFrame, sets: U32, combined: U32, storage: U32) -> AkVkStatus {
        return ak_vk_descriptor_pool_ex(api,frame,sets,combined,storage,false);
    }

    unsafe fn ak_vk_descriptor_pool_ex(api: &AkVkApi, frame: &mut AkVkFrame, sets: U32, combined: U32, storage: U32, rays: Bool) -> AkVkStatus {
        if frame.repeat_sampler == ak_vk_null() {
            let repeat_: I32 = ak_vk_sampler(api,frame.logical,false,1,&mut frame.repeat_sampler);
            if repeat_ != 0 { return AkVkStatus(repeat_,"vkCreateSampler repeat"); }
        }
        if frame.point_repeat_sampler == ak_vk_null() {
            let repeat_: I32 = ak_vk_sampler(api,frame.logical,false,0,&mut frame.point_repeat_sampler);
            if repeat_ != 0 { return AkVkStatus(repeat_,"vkCreateSampler repeat"); }
        }
        if frame.clamp_sampler == ak_vk_null() {
            let clamp_: I32 = ak_vk_sampler(api,frame.logical,true,1,&mut frame.clamp_sampler);
            if clamp_ != 0 { return AkVkStatus(clamp_,"vkCreateSampler clamp"); }
        }
        if frame.point_clamp_sampler == ak_vk_null() {
            let clamp_: I32 = ak_vk_sampler(api,frame.logical,true,0,&mut frame.point_clamp_sampler);
            if clamp_ != 0 { return AkVkStatus(clamp_,"vkCreateSampler clamp"); }
        }
        let sizes: Array<VkDescriptorPoolSize,3> = array<Array<VkDescriptorPoolSize,3>>(
            VkDescriptorPoolSize(1,combined),VkDescriptorPoolSize(7,storage),VkDescriptorPoolSize(1000150000,1));
        let mut count: U32 = 1;
        if storage != 0 { count = 2; }
        if rays { count = 3; }
        let info: VkDescriptorPoolCreateInfo = VkDescriptorPoolCreateInfo(33,null<U8>(),0,sets,count,data(&sizes));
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

    unsafe fn ak_vk_write_image_descriptor(api: &AkVkApi, device: OpaqueHandle, set: OpaqueHandle, binding: U32,
        sampler: OpaqueHandle, view: OpaqueHandle, layout: U32) -> Unit {
        let image: VkDescriptorImageInfo = VkDescriptorImageInfo(sampler,view,layout);
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35;
        write_.dstSet = set;
        write_.dstBinding = binding;
        write_.descriptorCount = 1;
        write_.descriptorType = 1;
        write_.pImageInfo = as_raw(borrowed_ptr(&image));
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,device,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
    }

    unsafe fn ak_vk_update_texture(api: &AkVkApi, frame: &AkVkFrame, texture: OpaqueHandle, view: OpaqueHandle, clamp_: Bool, point: Bool) -> Unit {
        let mut sampler: OpaqueHandle = frame.repeat_sampler;
        if clamp_ { sampler = frame.clamp_sampler; }
        if point { sampler = frame.point_repeat_sampler; if clamp_ { sampler = frame.point_clamp_sampler; } }
        ak_vk_write_image_descriptor(api,frame.logical,texture,0,sampler,view,5);
    }
}
