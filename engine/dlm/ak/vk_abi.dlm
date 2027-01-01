module ak.vk_abi
import std.native_library

native {
    trust "vulkan";

    record VkApplicationInfo repr(C) { sType: U32; pNext: Ptr<U8>; pApplicationName: Ptr<U8>; applicationVersion: U32;
        pEngineName: Ptr<U8>; engineVersion: U32; apiVersion: U32;
    }
    record VkInstanceCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32;
        pApplicationInfo: Ptr<VkApplicationInfo>; enabledLayerCount: U32; ppEnabledLayerNames: Ptr<Ptr<U8>>;
        enabledExtensionCount: U32; ppEnabledExtensionNames: Ptr<Ptr<U8>>;
    }
    record VkPhysicalDeviceLimits repr(C) { maxImageDimension1D: U32; maxImageDimension2D: U32;
        maxImageDimension3D: U32; maxImageDimensionCube: U32; maxImageArrayLayers: U32; maxTexelBufferElements: U32;
        maxUniformBufferRange: U32; maxStorageBufferRange: U32; maxPushConstantsSize: U32;
        maxMemoryAllocationCount: U32; maxSamplerAllocationCount: U32; bufferImageGranularity: U64;
        sparseAddressSpaceSize: U64; maxBoundDescriptorSets: U32; maxPerStageDescriptorSamplers: U32;
        maxPerStageDescriptorUniformBuffers: U32; maxPerStageDescriptorStorageBuffers: U32;
        maxPerStageDescriptorSampledImages: U32; maxPerStageDescriptorStorageImages: U32;
        maxPerStageDescriptorInputAttachments: U32; maxPerStageResources: U32; maxDescriptorSetSamplers: U32;
        maxDescriptorSetUniformBuffers: U32; maxDescriptorSetUniformBuffersDynamic: U32;
        maxDescriptorSetStorageBuffers: U32; maxDescriptorSetStorageBuffersDynamic: U32;
        maxDescriptorSetSampledImages: U32; maxDescriptorSetStorageImages: U32; maxDescriptorSetInputAttachments: U32;
        maxVertexInputAttributes: U32; maxVertexInputBindings: U32; maxVertexInputAttributeOffset: U32;
        maxVertexInputBindingStride: U32; maxVertexOutputComponents: U32; maxTessellationGenerationLevel: U32;
        maxTessellationPatchSize: U32; maxTessellationControlPerVertexInputComponents: U32;
        maxTessellationControlPerVertexOutputComponents: U32; maxTessellationControlPerPatchOutputComponents: U32;
        maxTessellationControlTotalOutputComponents: U32; maxTessellationEvaluationInputComponents: U32;
        maxTessellationEvaluationOutputComponents: U32; maxGeometryShaderInvocations: U32;
        maxGeometryInputComponents: U32; maxGeometryOutputComponents: U32; maxGeometryOutputVertices: U32;
        maxGeometryTotalOutputComponents: U32; maxFragmentInputComponents: U32; maxFragmentOutputAttachments: U32;
        maxFragmentDualSrcAttachments: U32; maxFragmentCombinedOutputResources: U32; maxComputeSharedMemorySize: U32;
        maxComputeWorkGroupCount: Array<U32,3>; maxComputeWorkGroupInvocations: U32;
        maxComputeWorkGroupSize: Array<U32,3>; subPixelPrecisionBits: U32; subTexelPrecisionBits: U32;
        mipmapPrecisionBits: U32; maxDrawIndexedIndexValue: U32; maxDrawIndirectCount: U32; maxSamplerLodBias: F32;
        maxSamplerAnisotropy: F32; maxViewports: U32; maxViewportDimensions: Array<U32,2>;
        viewportBoundsRange: Array<F32,2>; viewportSubPixelBits: U32; minMemoryMapAlignment: USize;
        minTexelBufferOffsetAlignment: U64; minUniformBufferOffsetAlignment: U64;
        minStorageBufferOffsetAlignment: U64; minTexelOffset: I32; maxTexelOffset: U32; minTexelGatherOffset: I32;
        maxTexelGatherOffset: U32; minInterpolationOffset: F32; maxInterpolationOffset: F32;
        subPixelInterpolationOffsetBits: U32; maxFramebufferWidth: U32; maxFramebufferHeight: U32;
        maxFramebufferLayers: U32; framebufferColorSampleCounts: U32; framebufferDepthSampleCounts: U32;
        framebufferStencilSampleCounts: U32; framebufferNoAttachmentsSampleCounts: U32; maxColorAttachments: U32;
        sampledImageColorSampleCounts: U32; sampledImageIntegerSampleCounts: U32; sampledImageDepthSampleCounts: U32;
        sampledImageStencilSampleCounts: U32; storageImageSampleCounts: U32; maxSampleMaskWords: U32;
        timestampComputeAndGraphics: U32; timestampPeriod: F32; maxClipDistances: U32; maxCullDistances: U32;
        maxCombinedClipAndCullDistances: U32; discreteQueuePriorities: U32; pointSizeRange: Array<F32,2>;
        lineWidthRange: Array<F32,2>; pointSizeGranularity: F32; lineWidthGranularity: F32; strictLines: U32;
        standardSampleLocations: U32; optimalBufferCopyOffsetAlignment: U64; optimalBufferCopyRowPitchAlignment: U64;
        nonCoherentAtomSize: U64;
    }
    record VkPhysicalDeviceSparseProperties repr(C) { residencyStandard2DBlockShape: U32;
        residencyStandard2DMultisampleBlockShape: U32; residencyStandard3DBlockShape: U32;
        residencyAlignedMipSize: U32; residencyNonResidentStrict: U32;
    }
    record VkPhysicalDeviceProperties repr(C) { apiVersion: U32; driverVersion: U32; vendorID: U32; deviceID: U32;
        deviceType: U32; deviceName: Array<U8,256>; pipelineCacheUUID: Array<U8,16>; limits: VkPhysicalDeviceLimits;
        sparseProperties: VkPhysicalDeviceSparseProperties;
    }
    record VkExtent2D repr(C) { width: U32; height: U32; }
    record VkExtent3D repr(C) { width: U32; height: U32; depth: U32; }
    record VkOffset2D repr(C) { x: I32; y: I32; }
    record VkOffset3D repr(C) { x: I32; y: I32; z: I32; }
    record VkRect2D repr(C) { offset: VkOffset2D; extent: VkExtent2D; }
    record VkQueueFamilyProperties repr(C) { queueFlags: U32; queueCount: U32; timestampValidBits: U32;
        minImageTransferGranularity: VkExtent3D;
    }
    record VkMemoryType repr(C) { propertyFlags: U32; heapIndex: U32; }
    record VkMemoryHeap repr(C) { size: U64; flags: U32; }
    record VkPhysicalDeviceMemoryProperties repr(C) { memoryTypeCount: U32; memoryTypes: Array<VkMemoryType,32>;
        memoryHeapCount: U32; memoryHeaps: Array<VkMemoryHeap,16>;
    }
    record VkFormatProperties repr(C) { linearTilingFeatures: U32; optimalTilingFeatures: U32; bufferFeatures: U32; }
    record VkDeviceQueueCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; queueFamilyIndex: U32;
        queueCount: U32; pQueuePriorities: Ptr<F32>;
    }
    record VkDeviceCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; queueCreateInfoCount: U32;
        pQueueCreateInfos: Ptr<VkDeviceQueueCreateInfo>; enabledLayerCount: U32; ppEnabledLayerNames: Ptr<Ptr<U8>>;
        enabledExtensionCount: U32; ppEnabledExtensionNames: Ptr<Ptr<U8>>; pEnabledFeatures: Ptr<U8>;
    }
    record VkBufferCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; size: U64; usage: U32;
        sharingMode: U32; queueFamilyIndexCount: U32; pQueueFamilyIndices: Ptr<U32>;
    }
    record VkImageCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; imageType: U32; format: U32;
        extent: VkExtent3D; mipLevels: U32; arrayLayers: U32; samples: U32; tiling: U32; usage: U32; sharingMode: U32;
        queueFamilyIndexCount: U32; pQueueFamilyIndices: Ptr<U32>; initialLayout: U32;
    }
    record VkMemoryRequirements repr(C) { size: U64; alignment: U64; memoryTypeBits: U32; }
    record VkMemoryAllocateInfo repr(C) { sType: U32; pNext: Ptr<U8>; allocationSize: U64; memoryTypeIndex: U32; }
    record VkMappedMemoryRange repr(C) { sType: U32; pNext: Ptr<U8>; memory: OpaqueHandle; offset: U64; size: U64; }
    record VkComponentMapping repr(C) { r: U32; g: U32; b: U32; a: U32; }
    record VkImageSubresourceRange repr(C) { aspectMask: U32; baseMipLevel: U32; levelCount: U32; baseArrayLayer: U32;
        layerCount: U32;
    }
    record VkImageViewCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; image: OpaqueHandle; viewType: U32;
        format: U32; components: VkComponentMapping; subresourceRange: VkImageSubresourceRange;
    }
    record VkCommandPoolCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; queueFamilyIndex: U32; }
    record VkCommandBufferAllocateInfo repr(C) { sType: U32; pNext: Ptr<U8>; commandPool: OpaqueHandle; level: U32;
        commandBufferCount: U32;
    }
    record VkCommandBufferBeginInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; pInheritanceInfo: Ptr<U8>; }
    record VkFenceCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; }
    record VkSubmitInfo repr(C) { sType: U32; pNext: Ptr<U8>; waitSemaphoreCount: U32;
        pWaitSemaphores: Ptr<OpaqueHandle>; pWaitDstStageMask: Ptr<U32>; commandBufferCount: U32;
        pCommandBuffers: Ptr<OpaqueHandle>; signalSemaphoreCount: U32; pSignalSemaphores: Ptr<OpaqueHandle>;
    }
    record VkAttachmentDescription repr(C) { flags: U32; format: U32; samples: U32; loadOp: U32; storeOp: U32;
        stencilLoadOp: U32; stencilStoreOp: U32; initialLayout: U32; finalLayout: U32;
    }
    record VkAttachmentReference repr(C) { attachment: U32; layout: U32; }
    record VkSubpassDescription repr(C) { flags: U32; pipelineBindPoint: U32; inputAttachmentCount: U32;
        pInputAttachments: Ptr<VkAttachmentReference>; colorAttachmentCount: U32;
        pColorAttachments: Ptr<VkAttachmentReference>; pResolveAttachments: Ptr<VkAttachmentReference>;
        pDepthStencilAttachment: Ptr<VkAttachmentReference>; preserveAttachmentCount: U32;
        pPreserveAttachments: Ptr<U32>;
    }
    record VkSubpassDependency repr(C) { srcSubpass: U32; dstSubpass: U32; srcStageMask: U32; dstStageMask: U32;
        srcAccessMask: U32; dstAccessMask: U32; dependencyFlags: U32;
    }
    record VkRenderPassCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; attachmentCount: U32;
        pAttachments: Ptr<VkAttachmentDescription>; subpassCount: U32; pSubpasses: Ptr<VkSubpassDescription>;
        dependencyCount: U32; pDependencies: Ptr<VkSubpassDependency>;
    }
    record VkFramebufferCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; renderPass: OpaqueHandle;
        attachmentCount: U32; pAttachments: Ptr<OpaqueHandle>; width: U32; height: U32; layers: U32;
    }
    record VkShaderModuleCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; codeSize: USize;
        pCode: Ptr<U32>;
    }
    record VkDescriptorSetLayoutBinding repr(C) { binding: U32; descriptorType: U32; descriptorCount: U32;
        stageFlags: U32; pImmutableSamplers: Ptr<OpaqueHandle>;
    }
    record VkDescriptorSetLayoutCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; bindingCount: U32;
        pBindings: Ptr<VkDescriptorSetLayoutBinding>;
    }
    record VkPushConstantRange repr(C) { stageFlags: U32; offset: U32; size: U32; }
    record VkPipelineLayoutCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; setLayoutCount: U32;
        pSetLayouts: Ptr<OpaqueHandle>; pushConstantRangeCount: U32; pPushConstantRanges: Ptr<VkPushConstantRange>;
    }
    record VkPipelineShaderStageCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; stage: U32;
        module: OpaqueHandle; pName: Ptr<U8>; pSpecializationInfo: Ptr<U8>;
    }
    record VkComputePipelineCreateInfo repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; stage: VkPipelineShaderStageCreateInfo;
        layout: OpaqueHandle; basePipelineHandle: OpaqueHandle; basePipelineIndex: I32;
    }
    record VkVertexInputBindingDescription repr(C) { binding: U32; stride: U32; inputRate: U32; }
    record VkVertexInputAttributeDescription repr(C) { location: U32; binding: U32; format: U32; offset: U32; }
    record VkPipelineVertexInputStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32;
        vertexBindingDescriptionCount: U32; pVertexBindingDescriptions: Ptr<VkVertexInputBindingDescription>;
        vertexAttributeDescriptionCount: U32; pVertexAttributeDescriptions: Ptr<VkVertexInputAttributeDescription>;
    }
    record VkPipelineInputAssemblyStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; topology: U32;
        primitiveRestartEnable: U32;
    }
    record VkViewport repr(C) { x: F32; y: F32; width: F32; height: F32; minDepth: F32; maxDepth: F32; }
    record VkPipelineViewportStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; viewportCount: U32;
        pViewports: Ptr<VkViewport>; scissorCount: U32; pScissors: Ptr<VkRect2D>;
    }
    record VkPipelineRasterizationStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32;
        depthClampEnable: U32; rasterizerDiscardEnable: U32; polygonMode: U32; cullMode: U32; frontFace: U32;
        depthBiasEnable: U32; depthBiasConstantFactor: F32; depthBiasClamp: F32; depthBiasSlopeFactor: F32;
        lineWidth: F32;
    }
    record VkPipelineMultisampleStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32;
        rasterizationSamples: U32; sampleShadingEnable: U32; minSampleShading: F32; pSampleMask: Ptr<U32>;
        alphaToCoverageEnable: U32; alphaToOneEnable: U32;
    }
    record VkStencilOpState repr(C) { failOp: U32; passOp: U32; depthFailOp: U32; compareOp: U32; compareMask: U32;
        writeMask: U32; reference: U32;
    }
    record VkPipelineDepthStencilStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32;
        depthTestEnable: U32; depthWriteEnable: U32; depthCompareOp: U32; depthBoundsTestEnable: U32;
        stencilTestEnable: U32; front: VkStencilOpState; back: VkStencilOpState; minDepthBounds: F32;
        maxDepthBounds: F32;
    }
    record VkPipelineColorBlendAttachmentState repr(C) { blendEnable: U32; srcColorBlendFactor: U32;
        dstColorBlendFactor: U32; colorBlendOp: U32; srcAlphaBlendFactor: U32; dstAlphaBlendFactor: U32;
        alphaBlendOp: U32; colorWriteMask: U32;
    }
    record VkPipelineColorBlendStateCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; logicOpEnable: U32;
        logicOp: U32; attachmentCount: U32; pAttachments: Ptr<VkPipelineColorBlendAttachmentState>;
        blendConstants: Array<F32,4>;
    }
    record VkGraphicsPipelineCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; stageCount: U32;
        pStages: Ptr<VkPipelineShaderStageCreateInfo>; pVertexInputState: Ptr<VkPipelineVertexInputStateCreateInfo>;
        pInputAssemblyState: Ptr<VkPipelineInputAssemblyStateCreateInfo>; pTessellationState: Ptr<U8>;
        pViewportState: Ptr<VkPipelineViewportStateCreateInfo>;
        pRasterizationState: Ptr<VkPipelineRasterizationStateCreateInfo>;
        pMultisampleState: Ptr<VkPipelineMultisampleStateCreateInfo>;
        pDepthStencilState: Ptr<VkPipelineDepthStencilStateCreateInfo>;
        pColorBlendState: Ptr<VkPipelineColorBlendStateCreateInfo>; pDynamicState: Ptr<U8>; layout: OpaqueHandle;
        renderPass: OpaqueHandle; subpass: U32; basePipelineHandle: OpaqueHandle; basePipelineIndex: I32;
    }
    record VkDescriptorPoolSize repr(C) { type: U32; descriptorCount: U32; }
    record VkDescriptorPoolCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; maxSets: U32;
        poolSizeCount: U32; pPoolSizes: Ptr<VkDescriptorPoolSize>;
    }
    record VkDescriptorSetAllocateInfo repr(C) { sType: U32; pNext: Ptr<U8>; descriptorPool: OpaqueHandle;
        descriptorSetCount: U32; pSetLayouts: Ptr<OpaqueHandle>;
    }
    record VkDescriptorImageInfo repr(C) { sampler: OpaqueHandle; imageView: OpaqueHandle; imageLayout: U32; }
    record VkDescriptorBufferInfo repr(C) { buffer: OpaqueHandle; offset: U64; range: U64; }
    record VkWriteDescriptorSet repr(C) { sType: U32; pNext: Ptr<U8>; dstSet: OpaqueHandle; dstBinding: U32;
        dstArrayElement: U32; descriptorCount: U32; descriptorType: U32; pImageInfo: Ptr<VkDescriptorImageInfo>;
        pBufferInfo: Ptr<VkDescriptorBufferInfo>; pTexelBufferView: Ptr<OpaqueHandle>;
    }
    record VkSamplerCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; magFilter: U32; minFilter: U32;
        mipmapMode: U32; addressModeU: U32; addressModeV: U32; addressModeW: U32; mipLodBias: F32;
        anisotropyEnable: U32; maxAnisotropy: F32; compareEnable: U32; compareOp: U32; minLod: F32; maxLod: F32;
        borderColor: U32; unnormalizedCoordinates: U32;
    }
    record VkImageSubresourceLayers repr(C) { aspectMask: U32; mipLevel: U32; baseArrayLayer: U32; layerCount: U32; }
    record VkBufferImageCopy repr(C) { bufferOffset: U64; bufferRowLength: U32; bufferImageHeight: U32;
        imageSubresource: VkImageSubresourceLayers; imageOffset: VkOffset3D; imageExtent: VkExtent3D;
    }
    record VkBufferCopy repr(C) { srcOffset: U64; dstOffset: U64; size: U64; }
    record VkImageMemoryBarrier repr(C) { sType: U32; pNext: Ptr<U8>; srcAccessMask: U32; dstAccessMask: U32;
        oldLayout: U32; newLayout: U32; srcQueueFamilyIndex: U32; dstQueueFamilyIndex: U32; image: OpaqueHandle;
        subresourceRange: VkImageSubresourceRange;
    }
    record VkBufferMemoryBarrier repr(C) { sType: U32; pNext: Ptr<U8>; srcAccessMask: U32; dstAccessMask: U32;
        srcQueueFamilyIndex: U32; dstQueueFamilyIndex: U32; buffer: OpaqueHandle; offset: U64; size: U64;
    }
    record VkRenderPassBeginInfo repr(C) { sType: U32; pNext: Ptr<U8>; renderPass: OpaqueHandle;
        framebuffer: OpaqueHandle; renderArea: VkRect2D; clearValueCount: U32; pClearValues: Ptr<VkClearValue>;
    }
    record VkPipelineDynamicStateCreateInfo repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; dynamicStateCount: U32; pDynamicStates: Ptr<U32>;
    }
    record VkClearAttachment repr(C) { aspectMask: U32; colorAttachment: U32; clearValue: VkClearValue; }
    record VkClearRect repr(C) { rect: VkRect2D; baseArrayLayer: U32; layerCount: U32; }
    record VkClearValue repr(C) { words: Array<U32,4>; }

    extern "C" fn vkCreateInstance(pCreateInfo: Ptr<VkInstanceCreateInfo>, pAllocator: Ptr<U8>,
        pInstance: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyInstance(instance: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkEnumeratePhysicalDevices(instance: OpaqueHandle, pPhysicalDeviceCount: Ptr<U32>,
        pPhysicalDevices: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceFeatures(physicalDevice: OpaqueHandle,
        pFeatures: Ptr<U32>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceProperties(physicalDevice: OpaqueHandle,
        pProperties: Ptr<VkPhysicalDeviceProperties>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceQueueFamilyProperties(physicalDevice: OpaqueHandle,
        pQueueFamilyPropertyCount: Ptr<U32>, pQueueFamilyProperties: Ptr<VkQueueFamilyProperties>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceMemoryProperties(physicalDevice: OpaqueHandle,
        pMemoryProperties: Ptr<VkPhysicalDeviceMemoryProperties>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceFormatProperties(physicalDevice: OpaqueHandle, format: U32,
        pFormatProperties: Ptr<VkFormatProperties>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateDevice(physicalDevice: OpaqueHandle, pCreateInfo: Ptr<VkDeviceCreateInfo>,
        pAllocator: Ptr<U8>, pDevice: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyDevice(device: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetDeviceQueue(device: OpaqueHandle, queueFamilyIndex: U32, queueIndex: U32,
        pQueue: Ptr<OpaqueHandle>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDeviceWaitIdle(device: OpaqueHandle) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateBuffer(device: OpaqueHandle, pCreateInfo: Ptr<VkBufferCreateInfo>, pAllocator: Ptr<U8>,
        pBuffer: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyBuffer(device: OpaqueHandle, buffer: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetBufferMemoryRequirements(device: OpaqueHandle, buffer: OpaqueHandle,
        pMemoryRequirements: Ptr<VkMemoryRequirements>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateImage(device: OpaqueHandle, pCreateInfo: Ptr<VkImageCreateInfo>, pAllocator: Ptr<U8>,
        pImage: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyImage(device: OpaqueHandle, image: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetImageMemoryRequirements(device: OpaqueHandle, image: OpaqueHandle,
        pMemoryRequirements: Ptr<VkMemoryRequirements>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkAllocateMemory(device: OpaqueHandle, pAllocateInfo: Ptr<VkMemoryAllocateInfo>,
        pAllocator: Ptr<U8>, pMemory: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkFreeMemory(device: OpaqueHandle, memory: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkBindBufferMemory(device: OpaqueHandle, buffer: OpaqueHandle, memory: OpaqueHandle,
        memoryOffset: U64) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkBindImageMemory(device: OpaqueHandle, image: OpaqueHandle, memory: OpaqueHandle, memoryOffset: U64) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkMapMemory(device: OpaqueHandle, memory: OpaqueHandle, offset: U64, size: U64, flags: U32,
        ppData: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkUnmapMemory(device: OpaqueHandle, memory: OpaqueHandle) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkFlushMappedMemoryRanges(device: OpaqueHandle, memoryRangeCount: U32,
        pMemoryRanges: Ptr<VkMappedMemoryRange>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkInvalidateMappedMemoryRanges(device: OpaqueHandle, memoryRangeCount: U32,
        pMemoryRanges: Ptr<VkMappedMemoryRange>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateImageView(device: OpaqueHandle, pCreateInfo: Ptr<VkImageViewCreateInfo>,
        pAllocator: Ptr<U8>, pView: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyImageView(device: OpaqueHandle, imageView: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateCommandPool(device: OpaqueHandle, pCreateInfo: Ptr<VkCommandPoolCreateInfo>,
        pAllocator: Ptr<U8>, pCommandPool: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyCommandPool(device: OpaqueHandle, commandPool: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkResetCommandPool(device: OpaqueHandle, commandPool: OpaqueHandle, flags: U32) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkAllocateCommandBuffers(device: OpaqueHandle, pAllocateInfo: Ptr<VkCommandBufferAllocateInfo>,
        pCommandBuffers: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkBeginCommandBuffer(commandBuffer: OpaqueHandle, pBeginInfo: Ptr<VkCommandBufferBeginInfo>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkEndCommandBuffer(commandBuffer: OpaqueHandle) -> I32 from "vulkan" guarantees(NoUnwind);
    record VkQueryPoolCreateInfo repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; queryType: U32; queryCount: U32; pipelineStatistics: U32;
    }
    extern "C" fn vkCreateQueryPool(device: OpaqueHandle, info: Ptr<VkQueryPoolCreateInfo>, allocator: Ptr<U8>,
        pool: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyQueryPool(device: OpaqueHandle, pool: OpaqueHandle, allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdResetQueryPool(cmd: OpaqueHandle, pool: OpaqueHandle, first: U32, count: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdWriteTimestamp(cmd: OpaqueHandle, stage: U32, pool: OpaqueHandle, index: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetQueryPoolResults(device: OpaqueHandle, pool: OpaqueHandle, first: U32, count: U32, size: USize,
        values: Ptr<U64>, stride: U64, flags: U32) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateFence(device: OpaqueHandle, pCreateInfo: Ptr<VkFenceCreateInfo>, pAllocator: Ptr<U8>,
        pFence: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyFence(device: OpaqueHandle, fence: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkResetFences(device: OpaqueHandle, fenceCount: U32, pFences: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkQueueSubmit(queue: OpaqueHandle, submitCount: U32, pSubmits: Ptr<VkSubmitInfo>,
        fence: OpaqueHandle) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkWaitForFences(device: OpaqueHandle, fenceCount: U32, pFences: Ptr<OpaqueHandle>, waitAll: U32,
        timeout: U64) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateRenderPass(device: OpaqueHandle, pCreateInfo: Ptr<VkRenderPassCreateInfo>,
        pAllocator: Ptr<U8>, pRenderPass: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyRenderPass(device: OpaqueHandle, renderPass: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateFramebuffer(device: OpaqueHandle, pCreateInfo: Ptr<VkFramebufferCreateInfo>,
        pAllocator: Ptr<U8>, pFramebuffer: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyFramebuffer(device: OpaqueHandle, framebuffer: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateShaderModule(device: OpaqueHandle, pCreateInfo: Ptr<VkShaderModuleCreateInfo>,
        pAllocator: Ptr<U8>, pShaderModule: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyShaderModule(device: OpaqueHandle, shaderModule: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateDescriptorSetLayout(device: OpaqueHandle, pCreateInfo: Ptr<VkDescriptorSetLayoutCreateInfo>,
        pAllocator: Ptr<U8>, pSetLayout: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyDescriptorSetLayout(device: OpaqueHandle, descriptorSetLayout: OpaqueHandle,
        pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreatePipelineLayout(device: OpaqueHandle, pCreateInfo: Ptr<VkPipelineLayoutCreateInfo>,
        pAllocator: Ptr<U8>, pPipelineLayout: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyPipelineLayout(device: OpaqueHandle, pipelineLayout: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateComputePipelines(device: OpaqueHandle, pipelineCache: OpaqueHandle, createInfoCount: U32,
        pCreateInfos: Ptr<VkComputePipelineCreateInfo>, pAllocator: Ptr<U8>, pPipelines: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDispatch(commandBuffer: OpaqueHandle, x: U32, y: U32, z: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDrawMeshTasksIndirectEXT(commandBuffer: OpaqueHandle, buffer_: OpaqueHandle, offset: U64,
        count: U32, stride: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDrawIndexedIndirectCountKHR(commandBuffer: OpaqueHandle, buffer_: OpaqueHandle, offset: U64,
        countBuffer: OpaqueHandle, countOffset: U64, maxDrawCount: U32, stride: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDrawIndexedIndirect(commandBuffer: OpaqueHandle, buffer_: OpaqueHandle, offset: U64,
        count: U32, stride: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateGraphicsPipelines(device: OpaqueHandle, pipelineCache: OpaqueHandle, createInfoCount: U32,
        pCreateInfos: Ptr<VkGraphicsPipelineCreateInfo>, pAllocator: Ptr<U8>, pPipelines: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyPipeline(device: OpaqueHandle, pipeline: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateDescriptorPool(device: OpaqueHandle, pCreateInfo: Ptr<VkDescriptorPoolCreateInfo>,
        pAllocator: Ptr<U8>, pDescriptorPool: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyDescriptorPool(device: OpaqueHandle, descriptorPool: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkAllocateDescriptorSets(device: OpaqueHandle, pAllocateInfo: Ptr<VkDescriptorSetAllocateInfo>,
        pDescriptorSets: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkUpdateDescriptorSets(device: OpaqueHandle, descriptorWriteCount: U32,
        pDescriptorWrites: Ptr<VkWriteDescriptorSet>, descriptorCopyCount: U32, pDescriptorCopies: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateSampler(device: OpaqueHandle, pCreateInfo: Ptr<VkSamplerCreateInfo>, pAllocator: Ptr<U8>,
        pSampler: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroySampler(device: OpaqueHandle, sampler: OpaqueHandle, pAllocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdPipelineBarrier(commandBuffer: OpaqueHandle, srcStageMask: U32, dstStageMask: U32,
        dependencyFlags: U32, memoryBarrierCount: U32, pMemoryBarriers: Ptr<U8>, bufferMemoryBarrierCount: U32,
        pBufferMemoryBarriers: Ptr<VkBufferMemoryBarrier>, imageMemoryBarrierCount: U32,
        pImageMemoryBarriers: Ptr<VkImageMemoryBarrier>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdCopyBuffer(commandBuffer: OpaqueHandle, srcBuffer: OpaqueHandle, dstBuffer: OpaqueHandle,
        regionCount: U32, pRegions: Ptr<VkBufferCopy>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdCopyBufferToImage(commandBuffer: OpaqueHandle, srcBuffer: OpaqueHandle, dstImage: OpaqueHandle,
        dstImageLayout: U32, regionCount: U32, pRegions: Ptr<VkBufferImageCopy>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdSetViewport(commandBuffer: OpaqueHandle, firstViewport: U32, viewportCount: U32, pViewports: Ptr<VkViewport>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdSetScissor(commandBuffer: OpaqueHandle, firstScissor: U32, scissorCount: U32, pScissors: Ptr<VkRect2D>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdClearAttachments(commandBuffer: OpaqueHandle, attachmentCount: U32, pAttachments: Ptr<VkClearAttachment>,
        rectCount: U32, pRects: Ptr<VkClearRect>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBeginRenderPass(commandBuffer: OpaqueHandle, pRenderPassBegin: Ptr<VkRenderPassBeginInfo>,
        contents: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdEndRenderPass(commandBuffer: OpaqueHandle) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBindPipeline(commandBuffer: OpaqueHandle, pipelineBindPoint: U32, pipeline: OpaqueHandle) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBindVertexBuffers(commandBuffer: OpaqueHandle, firstBinding: U32, bindingCount: U32,
        pBuffers: Ptr<OpaqueHandle>, pOffsets: Ptr<U64>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBindIndexBuffer(commandBuffer: OpaqueHandle, buffer: OpaqueHandle, offset: U64, indexType: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBindDescriptorSets(commandBuffer: OpaqueHandle, pipelineBindPoint: U32, layout: OpaqueHandle,
        firstSet: U32, descriptorSetCount: U32, pDescriptorSets: Ptr<OpaqueHandle>, dynamicOffsetCount: U32,
        pDynamicOffsets: Ptr<U32>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdPushConstants(commandBuffer: OpaqueHandle, layout: OpaqueHandle, stageFlags: U32, offset: U32,
        size: U32, pValues: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDrawIndexed(commandBuffer: OpaqueHandle, indexCount: U32, instanceCount: U32, firstIndex: U32,
        vertexOffset: I32, firstInstance: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdDraw(commandBuffer: OpaqueHandle, vertexCount: U32, instanceCount: U32, firstVertex: U32,
        firstInstance: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdCopyImageToBuffer(commandBuffer: OpaqueHandle, srcImage: OpaqueHandle, srcImageLayout: U32,
        dstBuffer: OpaqueHandle, regionCount: U32, pRegions: Ptr<VkBufferImageCopy>) -> Unit from "vulkan" guarantees(NoUnwind);

    record AkVkApi repr(C) {
        createInstance: RawFnPtr;
        destroyInstance: RawFnPtr;
        enumeratePhysicalDevices: RawFnPtr;
        getPhysicalDeviceFeatures: RawFnPtr;
        getPhysicalDeviceProperties: RawFnPtr;
        getPhysicalDeviceQueueFamilyProperties: RawFnPtr;
        getPhysicalDeviceMemoryProperties: RawFnPtr;
        getPhysicalDeviceFormatProperties: RawFnPtr;
        createDevice: RawFnPtr;
        destroyDevice: RawFnPtr;
        getDeviceQueue: RawFnPtr;
        deviceWaitIdle: RawFnPtr;
        createBuffer: RawFnPtr;
        destroyBuffer: RawFnPtr;
        getBufferMemoryRequirements: RawFnPtr;
        createImage: RawFnPtr;
        destroyImage: RawFnPtr;
        getImageMemoryRequirements: RawFnPtr;
        allocateMemory: RawFnPtr;
        freeMemory: RawFnPtr;
        bindBufferMemory: RawFnPtr;
        bindImageMemory: RawFnPtr;
        mapMemory: RawFnPtr;
        unmapMemory: RawFnPtr;
        flushMappedMemoryRanges: RawFnPtr;
        invalidateMappedMemoryRanges: RawFnPtr;
        createImageView: RawFnPtr;
        destroyImageView: RawFnPtr;
        createCommandPool: RawFnPtr;
        destroyCommandPool: RawFnPtr;
        resetCommandPool: RawFnPtr;
        allocateCommandBuffers: RawFnPtr;
        beginCommandBuffer: RawFnPtr;
        endCommandBuffer: RawFnPtr;
        createQueryPool: RawFnPtr;
        destroyQueryPool: RawFnPtr;
        cmdResetQueryPool: RawFnPtr;
        cmdWriteTimestamp: RawFnPtr;
        getQueryPoolResults: RawFnPtr;
        createFence: RawFnPtr;
        destroyFence: RawFnPtr;
        resetFences: RawFnPtr;
        queueSubmit: RawFnPtr;
        waitForFences: RawFnPtr;
        createRenderPass: RawFnPtr;
        destroyRenderPass: RawFnPtr;
        createFramebuffer: RawFnPtr;
        destroyFramebuffer: RawFnPtr;
        createShaderModule: RawFnPtr;
        destroyShaderModule: RawFnPtr;
        createDescriptorSetLayout: RawFnPtr;
        destroyDescriptorSetLayout: RawFnPtr;
        createPipelineLayout: RawFnPtr;
        destroyPipelineLayout: RawFnPtr;
        createPipelineCache: RawFnPtr;
        getPipelineCacheData: RawFnPtr;
        destroyPipelineCache: RawFnPtr;
        createGraphicsPipelines: RawFnPtr;
        destroyPipeline: RawFnPtr;
        createDescriptorPool: RawFnPtr;
        destroyDescriptorPool: RawFnPtr;
        allocateDescriptorSets: RawFnPtr;
        updateDescriptorSets: RawFnPtr;
        createSampler: RawFnPtr;
        destroySampler: RawFnPtr;
        cmdPipelineBarrier: RawFnPtr;
        cmdCopyBuffer: RawFnPtr;
        cmdCopyBufferToImage: RawFnPtr;
        cmdSetViewport: RawFnPtr;
        cmdSetScissor: RawFnPtr;
        cmdClearAttachments: RawFnPtr;
        cmdBeginRenderPass: RawFnPtr;
        cmdEndRenderPass: RawFnPtr;
        cmdBindPipeline: RawFnPtr;
        cmdBindVertexBuffers: RawFnPtr;
        cmdBindIndexBuffer: RawFnPtr;
        cmdBindDescriptorSets: RawFnPtr;
        cmdPushConstants: RawFnPtr;
        cmdDrawIndexed: RawFnPtr;
        cmdCopyImageToBuffer: RawFnPtr;
        createComputePipelines: RawFnPtr;
        cmdDispatch: RawFnPtr;
        cmdDrawIndexedIndirect: RawFnPtr;
        cmdDraw: RawFnPtr;
    }

    fn ak_vk_api(library: &OsLibrary) -> AkVkApi {
        unsafe {
            return AkVkApi(
                os_library_procedure(library,utf8_bytes("vkCreateInstance")),
                os_library_procedure(library,utf8_bytes("vkDestroyInstance")),
                os_library_procedure(library,utf8_bytes("vkEnumeratePhysicalDevices")),
                os_library_procedure(library,utf8_bytes("vkGetPhysicalDeviceFeatures")),
                os_library_procedure(library,utf8_bytes("vkGetPhysicalDeviceProperties")),
                os_library_procedure(library,utf8_bytes("vkGetPhysicalDeviceQueueFamilyProperties")),
                os_library_procedure(library,utf8_bytes("vkGetPhysicalDeviceMemoryProperties")),
                os_library_procedure(library,utf8_bytes("vkGetPhysicalDeviceFormatProperties")),
                os_library_procedure(library,utf8_bytes("vkCreateDevice")),
                os_library_procedure(library,utf8_bytes("vkDestroyDevice")),
                os_library_procedure(library,utf8_bytes("vkGetDeviceQueue")),
                os_library_procedure(library,utf8_bytes("vkDeviceWaitIdle")),
                os_library_procedure(library,utf8_bytes("vkCreateBuffer")),
                os_library_procedure(library,utf8_bytes("vkDestroyBuffer")),
                os_library_procedure(library,utf8_bytes("vkGetBufferMemoryRequirements")),
                os_library_procedure(library,utf8_bytes("vkCreateImage")),
                os_library_procedure(library,utf8_bytes("vkDestroyImage")),
                os_library_procedure(library,utf8_bytes("vkGetImageMemoryRequirements")),
                os_library_procedure(library,utf8_bytes("vkAllocateMemory")),
                os_library_procedure(library,utf8_bytes("vkFreeMemory")),
                os_library_procedure(library,utf8_bytes("vkBindBufferMemory")),
                os_library_procedure(library,utf8_bytes("vkBindImageMemory")),
                os_library_procedure(library,utf8_bytes("vkMapMemory")),
                os_library_procedure(library,utf8_bytes("vkUnmapMemory")),
                os_library_procedure(library,utf8_bytes("vkFlushMappedMemoryRanges")),
                os_library_procedure(library,utf8_bytes("vkInvalidateMappedMemoryRanges")),
                os_library_procedure(library,utf8_bytes("vkCreateImageView")),
                os_library_procedure(library,utf8_bytes("vkDestroyImageView")),
                os_library_procedure(library,utf8_bytes("vkCreateCommandPool")),
                os_library_procedure(library,utf8_bytes("vkDestroyCommandPool")),
                os_library_procedure(library,utf8_bytes("vkResetCommandPool")),
                os_library_procedure(library,utf8_bytes("vkAllocateCommandBuffers")),
                os_library_procedure(library,utf8_bytes("vkBeginCommandBuffer")),
                os_library_procedure(library,utf8_bytes("vkEndCommandBuffer")),
                os_library_procedure(library,utf8_bytes("vkCreateQueryPool")),
                os_library_procedure(library,utf8_bytes("vkDestroyQueryPool")),
                os_library_procedure(library,utf8_bytes("vkCmdResetQueryPool")),
                os_library_procedure(library,utf8_bytes("vkCmdWriteTimestamp")),
                os_library_procedure(library,utf8_bytes("vkGetQueryPoolResults")),
                os_library_procedure(library,utf8_bytes("vkCreateFence")),
                os_library_procedure(library,utf8_bytes("vkDestroyFence")),
                os_library_procedure(library,utf8_bytes("vkResetFences")),
                os_library_procedure(library,utf8_bytes("vkQueueSubmit")),
                os_library_procedure(library,utf8_bytes("vkWaitForFences")),
                os_library_procedure(library,utf8_bytes("vkCreateRenderPass")),
                os_library_procedure(library,utf8_bytes("vkDestroyRenderPass")),
                os_library_procedure(library,utf8_bytes("vkCreateFramebuffer")),
                os_library_procedure(library,utf8_bytes("vkDestroyFramebuffer")),
                os_library_procedure(library,utf8_bytes("vkCreateShaderModule")),
                os_library_procedure(library,utf8_bytes("vkDestroyShaderModule")),
                os_library_procedure(library,utf8_bytes("vkCreateDescriptorSetLayout")),
                os_library_procedure(library,utf8_bytes("vkDestroyDescriptorSetLayout")),
                os_library_procedure(library,utf8_bytes("vkCreatePipelineLayout")),
                os_library_procedure(library,utf8_bytes("vkDestroyPipelineLayout")),
                os_library_procedure(library,utf8_bytes("vkCreatePipelineCache")),
                os_library_procedure(library,utf8_bytes("vkGetPipelineCacheData")),
                os_library_procedure(library,utf8_bytes("vkDestroyPipelineCache")),
                os_library_procedure(library,utf8_bytes("vkCreateGraphicsPipelines")),
                os_library_procedure(library,utf8_bytes("vkDestroyPipeline")),
                os_library_procedure(library,utf8_bytes("vkCreateDescriptorPool")),
                os_library_procedure(library,utf8_bytes("vkDestroyDescriptorPool")),
                os_library_procedure(library,utf8_bytes("vkAllocateDescriptorSets")),
                os_library_procedure(library,utf8_bytes("vkUpdateDescriptorSets")),
                os_library_procedure(library,utf8_bytes("vkCreateSampler")),
                os_library_procedure(library,utf8_bytes("vkDestroySampler")),
                os_library_procedure(library,utf8_bytes("vkCmdPipelineBarrier")),
                os_library_procedure(library,utf8_bytes("vkCmdCopyBuffer")),
                os_library_procedure(library,utf8_bytes("vkCmdCopyBufferToImage")),
                os_library_procedure(library,utf8_bytes("vkCmdSetViewport")),
                os_library_procedure(library,utf8_bytes("vkCmdSetScissor")),
                os_library_procedure(library,utf8_bytes("vkCmdClearAttachments")),
                os_library_procedure(library,utf8_bytes("vkCmdBeginRenderPass")),
                os_library_procedure(library,utf8_bytes("vkCmdEndRenderPass")),
                os_library_procedure(library,utf8_bytes("vkCmdBindPipeline")),
                os_library_procedure(library,utf8_bytes("vkCmdBindVertexBuffers")),
                os_library_procedure(library,utf8_bytes("vkCmdBindIndexBuffer")),
                os_library_procedure(library,utf8_bytes("vkCmdBindDescriptorSets")),
                os_library_procedure(library,utf8_bytes("vkCmdPushConstants")),
                os_library_procedure(library,utf8_bytes("vkCmdDrawIndexed")),
                os_library_procedure(library,utf8_bytes("vkCmdCopyImageToBuffer")),
                os_library_procedure(library,utf8_bytes("vkCreateComputePipelines")),
                os_library_procedure(library,utf8_bytes("vkCmdDispatch")),
                os_library_procedure(library,utf8_bytes("vkCmdDrawIndexedIndirect")),
                os_library_procedure(library,utf8_bytes("vkCmdDraw")));
        }
    }

    fn ak_vk_missing(api: &AkVkApi) -> Utf8 {
        if api.createInstance == zero<RawFnPtr>() { return "vkCreateInstance"; }
        if api.destroyInstance == zero<RawFnPtr>() { return "vkDestroyInstance"; }
        if api.enumeratePhysicalDevices == zero<RawFnPtr>() { return "vkEnumeratePhysicalDevices"; }
        if api.getPhysicalDeviceFeatures == zero<RawFnPtr>() { return "vkGetPhysicalDeviceFeatures"; }
        if api.getPhysicalDeviceProperties == zero<RawFnPtr>() { return "vkGetPhysicalDeviceProperties"; }
        if api.getPhysicalDeviceQueueFamilyProperties == zero<RawFnPtr>() { return "vkGetPhysicalDeviceQueueFamilyProperties"; }
        if api.getPhysicalDeviceMemoryProperties == zero<RawFnPtr>() { return "vkGetPhysicalDeviceMemoryProperties"; }
        if api.getPhysicalDeviceFormatProperties == zero<RawFnPtr>() { return "vkGetPhysicalDeviceFormatProperties"; }
        if api.createDevice == zero<RawFnPtr>() { return "vkCreateDevice"; }
        if api.destroyDevice == zero<RawFnPtr>() { return "vkDestroyDevice"; }
        if api.getDeviceQueue == zero<RawFnPtr>() { return "vkGetDeviceQueue"; }
        if api.deviceWaitIdle == zero<RawFnPtr>() { return "vkDeviceWaitIdle"; }
        if api.createBuffer == zero<RawFnPtr>() { return "vkCreateBuffer"; }
        if api.destroyBuffer == zero<RawFnPtr>() { return "vkDestroyBuffer"; }
        if api.getBufferMemoryRequirements == zero<RawFnPtr>() { return "vkGetBufferMemoryRequirements"; }
        if api.createImage == zero<RawFnPtr>() { return "vkCreateImage"; }
        if api.destroyImage == zero<RawFnPtr>() { return "vkDestroyImage"; }
        if api.getImageMemoryRequirements == zero<RawFnPtr>() { return "vkGetImageMemoryRequirements"; }
        if api.allocateMemory == zero<RawFnPtr>() { return "vkAllocateMemory"; }
        if api.freeMemory == zero<RawFnPtr>() { return "vkFreeMemory"; }
        if api.bindBufferMemory == zero<RawFnPtr>() { return "vkBindBufferMemory"; }
        if api.bindImageMemory == zero<RawFnPtr>() { return "vkBindImageMemory"; }
        if api.mapMemory == zero<RawFnPtr>() { return "vkMapMemory"; }
        if api.unmapMemory == zero<RawFnPtr>() { return "vkUnmapMemory"; }
        if api.flushMappedMemoryRanges == zero<RawFnPtr>() { return "vkFlushMappedMemoryRanges"; }
        if api.invalidateMappedMemoryRanges == zero<RawFnPtr>() { return "vkInvalidateMappedMemoryRanges"; }
        if api.createImageView == zero<RawFnPtr>() { return "vkCreateImageView"; }
        if api.destroyImageView == zero<RawFnPtr>() { return "vkDestroyImageView"; }
        if api.createCommandPool == zero<RawFnPtr>() { return "vkCreateCommandPool"; }
        if api.destroyCommandPool == zero<RawFnPtr>() { return "vkDestroyCommandPool"; }
        if api.resetCommandPool == zero<RawFnPtr>() { return "vkResetCommandPool"; }
        if api.allocateCommandBuffers == zero<RawFnPtr>() { return "vkAllocateCommandBuffers"; }
        if api.beginCommandBuffer == zero<RawFnPtr>() { return "vkBeginCommandBuffer"; }
        if api.endCommandBuffer == zero<RawFnPtr>() { return "vkEndCommandBuffer"; }
        if api.createFence == zero<RawFnPtr>() { return "vkCreateFence"; }
        if api.destroyFence == zero<RawFnPtr>() { return "vkDestroyFence"; }
        if api.resetFences == zero<RawFnPtr>() { return "vkResetFences"; }
        if api.queueSubmit == zero<RawFnPtr>() { return "vkQueueSubmit"; }
        if api.waitForFences == zero<RawFnPtr>() { return "vkWaitForFences"; }
        if api.createRenderPass == zero<RawFnPtr>() { return "vkCreateRenderPass"; }
        if api.destroyRenderPass == zero<RawFnPtr>() { return "vkDestroyRenderPass"; }
        if api.createFramebuffer == zero<RawFnPtr>() { return "vkCreateFramebuffer"; }
        if api.destroyFramebuffer == zero<RawFnPtr>() { return "vkDestroyFramebuffer"; }
        if api.createShaderModule == zero<RawFnPtr>() { return "vkCreateShaderModule"; }
        if api.destroyShaderModule == zero<RawFnPtr>() { return "vkDestroyShaderModule"; }
        if api.createDescriptorSetLayout == zero<RawFnPtr>() { return "vkCreateDescriptorSetLayout"; }
        if api.destroyDescriptorSetLayout == zero<RawFnPtr>() { return "vkDestroyDescriptorSetLayout"; }
        if api.createPipelineLayout == zero<RawFnPtr>() { return "vkCreatePipelineLayout"; }
        if api.destroyPipelineLayout == zero<RawFnPtr>() { return "vkDestroyPipelineLayout"; }
        if api.createPipelineCache == zero<RawFnPtr>() { return "vkCreatePipelineCache"; }
        if api.getPipelineCacheData == zero<RawFnPtr>() { return "vkGetPipelineCacheData"; }
        if api.destroyPipelineCache == zero<RawFnPtr>() { return "vkDestroyPipelineCache"; }
        if api.createGraphicsPipelines == zero<RawFnPtr>() { return "vkCreateGraphicsPipelines"; }
        if api.destroyPipeline == zero<RawFnPtr>() { return "vkDestroyPipeline"; }
        if api.createDescriptorPool == zero<RawFnPtr>() { return "vkCreateDescriptorPool"; }
        if api.destroyDescriptorPool == zero<RawFnPtr>() { return "vkDestroyDescriptorPool"; }
        if api.allocateDescriptorSets == zero<RawFnPtr>() { return "vkAllocateDescriptorSets"; }
        if api.updateDescriptorSets == zero<RawFnPtr>() { return "vkUpdateDescriptorSets"; }
        if api.createSampler == zero<RawFnPtr>() { return "vkCreateSampler"; }
        if api.destroySampler == zero<RawFnPtr>() { return "vkDestroySampler"; }
        if api.cmdPipelineBarrier == zero<RawFnPtr>() { return "vkCmdPipelineBarrier"; }
        if api.cmdCopyBuffer == zero<RawFnPtr>() { return "vkCmdCopyBuffer"; }
        if api.cmdCopyBufferToImage == zero<RawFnPtr>() { return "vkCmdCopyBufferToImage"; }
        if api.cmdSetViewport == zero<RawFnPtr>() { return "vkCmdSetViewport"; }
        if api.cmdSetScissor == zero<RawFnPtr>() { return "vkCmdSetScissor"; }
        if api.cmdClearAttachments == zero<RawFnPtr>() { return "vkCmdClearAttachments"; }
        if api.cmdBeginRenderPass == zero<RawFnPtr>() { return "vkCmdBeginRenderPass"; }
        if api.cmdEndRenderPass == zero<RawFnPtr>() { return "vkCmdEndRenderPass"; }
        if api.cmdBindPipeline == zero<RawFnPtr>() { return "vkCmdBindPipeline"; }
        if api.cmdBindVertexBuffers == zero<RawFnPtr>() { return "vkCmdBindVertexBuffers"; }
        if api.cmdBindIndexBuffer == zero<RawFnPtr>() { return "vkCmdBindIndexBuffer"; }
        if api.cmdBindDescriptorSets == zero<RawFnPtr>() { return "vkCmdBindDescriptorSets"; }
        if api.cmdPushConstants == zero<RawFnPtr>() { return "vkCmdPushConstants"; }
        if api.cmdDrawIndexed == zero<RawFnPtr>() { return "vkCmdDrawIndexed"; }
        if api.cmdCopyImageToBuffer == zero<RawFnPtr>() { return "vkCmdCopyImageToBuffer"; }
        if api.createComputePipelines == zero<RawFnPtr>() { return "vkCreateComputePipelines"; }
        if api.cmdDispatch == zero<RawFnPtr>() { return "vkCmdDispatch"; }
        if api.cmdDrawIndexedIndirect == zero<RawFnPtr>() { return "vkCmdDrawIndexedIndirect"; }
        if api.cmdDraw == zero<RawFnPtr>() { return "vkCmdDraw"; }
        return "";
    }
}
