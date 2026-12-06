module ak.vk_device
import ak.vk_abi

native {
    record AkVkStatus repr(C) { result: I32; operation: Utf8; }
    record AkVkAdapter repr(C) {
        physical: OpaqueHandle; queue_family: U32; depth_format: U32; storage_range: U32; score: U32;
    }
    record AkVkDevice repr(C) {
        instance: OpaqueHandle; logical: OpaqueHandle; queue: OpaqueHandle; adapter: AkVkAdapter;
        memory: VkPhysicalDeviceMemoryProperties;
        wait_idle: FnPtr<OpaqueHandle,I32>;
        destroy_device: FnPtr<OpaqueHandle,Ptr<U8>,Unit>;
        destroy_instance: FnPtr<OpaqueHandle,Ptr<U8>,Unit>;
    }

    fn ak_vk_null() -> OpaqueHandle { return handle(null<U8>()); }
    fn ak_vk_ok() -> AkVkStatus { return AkVkStatus(0,""); }

    unsafe fn ak_vk_device_destroy(device: &mut AkVkDevice) -> Unit guarantees(NoUnwind) {
        if device.logical != ak_vk_null() {
            call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
            call_trusted(vkDestroyDevice,device.destroy_device,device.logical,null<U8>());
        }
        if device.instance != ak_vk_null() {
            call_trusted(vkDestroyInstance,device.destroy_instance,device.instance,null<U8>());
        }
    }

    unsafe fn ak_vk_device_owner(api: &AkVkApi) -> Resource<AkVkDevice,ak_vk_device_destroy> {
        return resource(AkVkDevice(ak_vk_null(),ak_vk_null(),ak_vk_null(),zero<AkVkAdapter>(),
            zero<VkPhysicalDeviceMemoryProperties>(),fn_ptr_cast<FnPtr<OpaqueHandle,I32>>(api.deviceWaitIdle),
            fn_ptr_cast<FnPtr<OpaqueHandle,Ptr<U8>,Unit>>(api.destroyDevice),
            fn_ptr_cast<FnPtr<OpaqueHandle,Ptr<U8>,Unit>>(api.destroyInstance)));
    }

    unsafe fn ak_vk_graphics_queue(api: &AkVkApi, physical: OpaqueHandle) -> U32 {
        let mut count: U32 = 0;
        call_trusted(vkGetPhysicalDeviceQueueFamilyProperties,api.getPhysicalDeviceQueueFamilyProperties,
            physical,as_raw(borrowed_ptr(&mut count)),null<VkQueueFamilyProperties>());
        if count == 0 || count > 4096 { return U32(4294967295); }
        let mut families: Buffer<VkQueueFamilyProperties> = buffer<VkQueueFamilyProperties>(cast<USize>(count));
        call_trusted(vkGetPhysicalDeviceQueueFamilyProperties,api.getPhysicalDeviceQueueFamilyProperties,
            physical,as_raw(borrowed_ptr(&mut count)),data(&mut families));
        for i in 0..cast<USize>(count) {
            if families[i].queueCount != 0 && (families[i].queueFlags & 1) != 0 { return cast<U32>(i); }
        }
        return U32(4294967295);
    }

    unsafe fn ak_vk_format_features(api: &AkVkApi, physical: OpaqueHandle, format: U32) -> U32 {
        let mut props: VkFormatProperties = zero<VkFormatProperties>();
        call_trusted(vkGetPhysicalDeviceFormatProperties,api.getPhysicalDeviceFormatProperties,
            physical,format,as_raw(borrowed_ptr(&mut props)));
        return props.optimalTilingFeatures;
    }

    unsafe fn ak_vk_depth_format(api: &AkVkApi, physical: OpaqueHandle, sampled: Bool) -> U32 {
        let formats: Array<U32,3> = array<Array<U32,3>>(126,129,124);
        let mut features: U32 = 0x200;
        if sampled { features = features | 1; }
        for i in 0..3 {
            if (ak_vk_format_features(api,physical,formats[i]) & features) == features { return formats[i]; }
        }
        return 0;
    }

    unsafe fn ak_vk_pick_adapter(api: &AkVkApi, device: &mut AkVkDevice, frame: VkExtent2D, max_texture: U32,
        lights_size: U64) -> AkVkStatus {
        let mut physicals: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        let mut count: U32 = 0;
        let mut result: I32 = 5;
        for retry in 0..8 {
            result = call_trusted(vkEnumeratePhysicalDevices,api.enumeratePhysicalDevices,device.instance,
                as_raw(borrowed_ptr(&mut count)),null<OpaqueHandle>());
            if result != 0 { return AkVkStatus(result,"vkEnumeratePhysicalDevices"); }
            if count == 0 || count > 4096 { return AkVkStatus(-1001,"Vulkan physical devices"); }
            resize(&mut physicals,cast<USize>(count));
            result = call_trusted(vkEnumeratePhysicalDevices,api.enumeratePhysicalDevices,device.instance,
                as_raw(borrowed_ptr(&mut count)),data(&mut physicals));
            if result != 5 { break; }
        }
        if result != 0 { return AkVkStatus(result,"vkEnumeratePhysicalDevices"); }
        for i in 0..cast<USize>(count) {
            let physical: OpaqueHandle = physicals[i];
            let mut properties: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
            call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,
                physical,as_raw(borrowed_ptr(&mut properties)));
            let limits: VkPhysicalDeviceLimits = properties.limits;
            if limits.maxImageDimension2D < max_texture || limits.maxImageDimension2D < frame.width ||
                limits.maxImageDimension2D < frame.height || limits.maxFramebufferWidth < frame.width ||
                limits.maxFramebufferHeight < frame.height || limits.maxViewportDimensions[0] < frame.width ||
                limits.maxViewportDimensions[1] < frame.height {
                continue;
            }
            let features: U32 = U32(0x1081);
            if (ak_vk_format_features(api,physical,43) & features) != features { continue; }
            if lights_size != 0 {
                if limits.maxColorAttachments < 3 || cast<U64>(limits.maxStorageBufferRange) < lights_size ||
                    (ak_vk_format_features(api,physical,97) & U32(0x181)) != U32(0x181) { continue; }
            }
            let queue: U32 = ak_vk_graphics_queue(api,physical);
            if queue == U32(4294967295) { continue; }
            let depth: U32 = ak_vk_depth_format(api,physical,lights_size != 0);
            if depth == 0 { continue; }
            let mut score: U32 = 1;
            if properties.deviceType == 2 { score = 4; }
            else if properties.deviceType == 1 { score = 3; }
            else if properties.deviceType == 3 { score = 2; }
            if score > device.adapter.score {
                device.adapter = AkVkAdapter(physical,queue,depth,limits.maxStorageBufferRange,score);
            }
        }
        if device.adapter.score == 0 { return AkVkStatus(-1001,"Vulkan graphics queue and attachment formats"); }
        call_trusted(vkGetPhysicalDeviceMemoryProperties,api.getPhysicalDeviceMemoryProperties,
            device.adapter.physical,as_raw(borrowed_ptr(&mut device.memory)));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_device_open(api: &AkVkApi, device: &mut AkVkDevice, frame: VkExtent2D, max_texture: U32,
        lights_size: U64) -> AkVkStatus {
        let name: Slice<U8> = utf8_bytes("AKENGINE\0");
        let mut app: VkApplicationInfo = zero<VkApplicationInfo>();
        app.sType = 0;
        app.pApplicationName = data(name);
        app.pEngineName = data(name);
        app.apiVersion = U32(0x00400000);

        let mut instance: VkInstanceCreateInfo = zero<VkInstanceCreateInfo>();
        instance.sType = 1;
        instance.pApplicationInfo = as_raw(borrowed_ptr(&app));
        let result: I32 = call_trusted(vkCreateInstance,api.createInstance,as_raw(borrowed_ptr(&instance)),
            null<U8>(),as_raw(borrowed_ptr(&mut device.instance)));
        if result != 0 { return AkVkStatus(result,"vkCreateInstance"); }
        let selected: AkVkStatus = ak_vk_pick_adapter(api,device,frame,max_texture,lights_size);
        if selected.result != 0 { return selected; }
        let priority: F32 = 1.0;
        let mut queue: VkDeviceQueueCreateInfo = zero<VkDeviceQueueCreateInfo>();
        queue.sType = 2;
        queue.queueFamilyIndex = device.adapter.queue_family;
        queue.queueCount = 1;
        queue.pQueuePriorities = as_raw(borrowed_ptr(&priority));
        let mut logical: VkDeviceCreateInfo = zero<VkDeviceCreateInfo>();
        logical.sType = 3;
        logical.queueCreateInfoCount = 1;
        logical.pQueueCreateInfos = as_raw(borrowed_ptr(&queue));
        let created: I32 = call_trusted(vkCreateDevice,api.createDevice,device.adapter.physical,
            as_raw(borrowed_ptr(&logical)),null<U8>(),as_raw(borrowed_ptr(&mut device.logical)));
        if created != 0 { return AkVkStatus(created,"vkCreateDevice"); }
        call_trusted(vkGetDeviceQueue,api.getDeviceQueue,device.logical,device.adapter.queue_family,0,
            as_raw(borrowed_ptr(&mut device.queue)));
        return ak_vk_ok();
    }
}
