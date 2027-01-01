module ak.vk_swapchain
import ak.vk_pipeline

native {
    record AkVkSurface repr(C) {
        instance: OpaqueHandle; handle_: OpaqueHandle;
        destroy: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    record AkVkSwapchainDesc repr(C) {
        extent: VkExtent2D; format: VkSurfaceFormatKHR; minimum: U32; transform: U32; alpha: U32;
        requested_mode: U32; supported_modes: U32; status: AkVkStatus;
    }
    record AkVkSwapchain repr(C) {
        device: OpaqueHandle; handle_: OpaqueHandle; available: OpaqueHandle; spare: OpaqueHandle; acquired: OpaqueHandle; acquiring: Bool;
        destroy: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_semaphore: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_fence: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        wait_fence: FnPtr<OpaqueHandle,U32,Ptr<OpaqueHandle>,U32,U64,I32>;
    }
    record AkVkPresentImage repr(C) {
        device: OpaqueHandle; image: OpaqueHandle; view: OpaqueHandle; framebuffer: OpaqueHandle; rendered: OpaqueHandle;
        drop_view: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_framebuffer: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_semaphore: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    record AkVkAcquiredImage repr(C) { index: U32; status: AkVkStatus; }

    unsafe fn ak_vk_instance_function(get: RawFnPtr, instance: OpaqueHandle, name: Utf8) -> RawFnPtr {
        return call_trusted(vkGetInstanceProcAddr,get,instance,data(utf8_bytes(name)));
    }

    unsafe fn ak_vk_device_function(get: RawFnPtr, device: OpaqueHandle, name: Utf8) -> RawFnPtr {
        return call_trusted(vkGetDeviceProcAddr,get,device,data(utf8_bytes(name)));
    }

    unsafe fn ak_vk_surface_destroy(surface: &mut AkVkSurface) -> Unit guarantees(NoUnwind) {
        if surface.handle_ != ak_vk_null() {
            call_trusted(vkDestroySurfaceKHR,surface.destroy,surface.instance,surface.handle_,null<U8>());
        }
    }

    unsafe fn ak_vk_surface_owner(instance: OpaqueHandle, destroy: RawFnPtr) -> Resource<AkVkSurface,ak_vk_surface_destroy> {
        return resource(AkVkSurface(instance,ak_vk_null(),fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(destroy)));
    }

    unsafe fn ak_vk_native_surface(get: RawFnPtr, surface: &mut AkVkSurface, native_: Array<USize,5>) -> AkVkStatus {
        if native_[0] == 3 {
            let create: RawFnPtr = ak_vk_instance_function(get,surface.instance,"vkCreateHeadlessSurfaceEXT\0");
            if create == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkCreateHeadlessSurfaceEXT"); }
            let info: VkHeadlessSurfaceCreateInfoEXT = VkHeadlessSurfaceCreateInfoEXT(1000256000,null<U8>(),0);
            let result: I32 = call_trusted(vkCreateHeadlessSurfaceEXT,create,surface.instance,as_raw(borrowed_ptr(&info)),
                null<U8>(),as_raw(borrowed_ptr(&mut surface.handle_)));
            return AkVkStatus(result,"vkCreateHeadlessSurfaceEXT");
        }
        if native_[1] == 0 || native_[2] == 0 { return AkVkStatus(-1007,"Native window handle"); }
        if native_[0] == 1 {
            let create: RawFnPtr = ak_vk_instance_function(get,surface.instance,"vkCreateWin32SurfaceKHR\0");
            if create == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkCreateWin32SurfaceKHR"); }
            let info: VkWin32SurfaceCreateInfoKHR = VkWin32SurfaceCreateInfoKHR(1000009000,null<U8>(),0,native_[1],native_[2]);
            let result: I32 = call_trusted(vkCreateWin32SurfaceKHR,create,surface.instance,as_raw(borrowed_ptr(&info)),
                null<U8>(),as_raw(borrowed_ptr(&mut surface.handle_)));
            return AkVkStatus(result,"vkCreateWin32SurfaceKHR");
        }
        if native_[0] == 2 {
            let create: RawFnPtr = ak_vk_instance_function(get,surface.instance,"vkCreateXlibSurfaceKHR\0");
            if create == zero<RawFnPtr>() { return AkVkStatus(-1004,"vkCreateXlibSurfaceKHR"); }
            let info: VkXlibSurfaceCreateInfoKHR = VkXlibSurfaceCreateInfoKHR(1000004000,null<U8>(),0,native_[1],native_[2]);
            let result: I32 = call_trusted(vkCreateXlibSurfaceKHR,create,surface.instance,as_raw(borrowed_ptr(&info)),
                null<U8>(),as_raw(borrowed_ptr(&mut surface.handle_)));
            return AkVkStatus(result,"vkCreateXlibSurfaceKHR");
        }
        return AkVkStatus(-1007,"Vulkan window system");
    }

    unsafe fn ak_vk_surface_query(get: RawFnPtr, instance: OpaqueHandle, surface: OpaqueHandle) -> AkVkSurfaceQuery {
        return AkVkSurfaceQuery(surface,ak_vk_instance_function(get,instance,"vkGetPhysicalDeviceSurfaceSupportKHR\0"),
            ak_vk_instance_function(get,instance,"vkGetPhysicalDeviceSurfaceCapabilitiesKHR\0"),
            ak_vk_instance_function(get,instance,"vkGetPhysicalDeviceSurfaceFormatsKHR\0"),
            ak_vk_instance_function(get,instance,"vkGetPhysicalDeviceSurfacePresentModesKHR\0"),
            ak_vk_instance_function(get,instance,"vkEnumerateDeviceExtensionProperties\0"));
    }

    fn ak_vk_surface_missing(query: AkVkSurfaceQuery) -> Utf8 {
        if query.support == zero<RawFnPtr>() { return "vkGetPhysicalDeviceSurfaceSupportKHR"; }
        if query.capabilities == zero<RawFnPtr>() { return "vkGetPhysicalDeviceSurfaceCapabilitiesKHR"; }
        if query.formats == zero<RawFnPtr>() { return "vkGetPhysicalDeviceSurfaceFormatsKHR"; }
        if query.device_extensions == zero<RawFnPtr>() { return "vkEnumerateDeviceExtensionProperties"; }
        return "";
    }

    unsafe fn ak_vk_wsi_api(get: RawFnPtr, device: OpaqueHandle) -> AkVkWsiApi {
        return AkVkWsiApi(ak_vk_device_function(get,device,"vkCreateSwapchainKHR\0"),
            ak_vk_device_function(get,device,"vkDestroySwapchainKHR\0"),
            ak_vk_device_function(get,device,"vkGetSwapchainImagesKHR\0"),
            ak_vk_device_function(get,device,"vkAcquireNextImageKHR\0"),
            ak_vk_device_function(get,device,"vkQueuePresentKHR\0"),
            ak_vk_device_function(get,device,"vkCreateSemaphore\0"),
            ak_vk_device_function(get,device,"vkDestroySemaphore\0"));
    }

    fn ak_vk_wsi_missing(wsi: AkVkWsiApi) -> Utf8 {
        if wsi.create == zero<RawFnPtr>() { return "vkCreateSwapchainKHR"; }
        if wsi.destroy == zero<RawFnPtr>() { return "vkDestroySwapchainKHR"; }
        if wsi.images == zero<RawFnPtr>() { return "vkGetSwapchainImagesKHR"; }
        if wsi.acquire == zero<RawFnPtr>() { return "vkAcquireNextImageKHR"; }
        if wsi.present == zero<RawFnPtr>() { return "vkQueuePresentKHR"; }
        if wsi.create_semaphore == zero<RawFnPtr>() { return "vkCreateSemaphore"; }
        if wsi.destroy_semaphore == zero<RawFnPtr>() { return "vkDestroySemaphore"; }
        return "";
    }

    fn ak_vk_extent_clamp(value: U32, lower: U32, upper: U32) -> U32 {
        if value < lower { return lower; }
        if value > upper { return upper; }
        return value;
    }

    unsafe fn ak_vk_swapchain_format(api: &AkVkApi, device: &AkVkDevice, query: AkVkSurfaceQuery,
        output: &mut VkSurfaceFormatKHR) -> AkVkStatus {
        return ak_vk_surface_format(api,device,query,output,false);
    }

    unsafe fn ak_vk_surface_format(api: &AkVkApi, device: &AkVkDevice, query: AkVkSurfaceQuery,
        output: &mut VkSurfaceFormatKHR, editor: Bool) -> AkVkStatus {
        let mut count: U32 = 0;
        let mut values: Buffer<VkSurfaceFormatKHR> = buffer<VkSurfaceFormatKHR>(0);
        let mut read: I32 = 5;
        for attempt in 0..8 {
            let status: I32 = call_trusted(vkGetPhysicalDeviceSurfaceFormatsKHR,query.formats,device.adapter.physical,
                query.surface,as_raw(borrowed_ptr(&mut count)),null<VkSurfaceFormatKHR>());
            if status != 0 { return AkVkStatus(status,"vkGetPhysicalDeviceSurfaceFormatsKHR"); }
            if count == 0 || count > 4096 { return AkVkStatus(-1007,"Vulkan surface format count"); }
            resize(&mut values,cast<USize>(count));
            read = call_trusted(vkGetPhysicalDeviceSurfaceFormatsKHR,query.formats,device.adapter.physical,
                query.surface,as_raw(borrowed_ptr(&mut count)),data(&mut values));
            if read != 5 { break; }
        }
        if read != 0 { return AkVkStatus(read,"vkGetPhysicalDeviceSurfaceFormatsKHR"); }
        let mut formats: Array<U32,4> = array<Array<U32,4>>(50,43,44,37);
        let mut flags: U32 = 0x80;
        // Match the editor's byte-space font coverage when UNORM is available.
        if editor { formats = array<Array<U32,4>>(44,37,50,43); flags = 0x180; }
        for j in 0..4 {
            let value: U32 = formats[j];
            if (ak_vk_format_features(api,device.adapter.physical,value) & flags) != flags { continue; }
            for i in 0..cast<USize>(count) {
                let found: VkSurfaceFormatKHR = values[i];
                if found.colorSpace == 0 && (found.format == value || (count == 1 && found.format == 0)) {
                    *output = VkSurfaceFormatKHR(value,found.colorSpace);
                    return ak_vk_ok();
                }
            }
        }
        return AkVkStatus(-1007,"Vulkan SDR surface format");
    }

    // Only an explicit immediate request permits tearing. 4 is an internal
    // auto preference, never a VkPresentModeKHR passed to the driver.
    fn ak_vk_present_request(name: Slice<U8>) -> U32 {
        if len(name) == 0 || ak_text_equal(name,utf8_bytes("auto")) { return 4; }
        if ak_text_equal(name,utf8_bytes("mailbox")) { return 1; }
        if ak_text_equal(name,utf8_bytes("immediate")) { return 0; }
        return 2;
    }

    fn ak_vk_present_choice(request: U32, modes: U32) -> U32 {
        if request == 0 && (modes & 1) != 0 { return 0; }
        if (request == 1 || request == 4) && (modes & 2) != 0 { return 1; }
        return 2;
    }

    unsafe fn ak_vk_present_modes(device: &AkVkDevice, query: AkVkSurfaceQuery) -> U32 {
        // FIFO is mandatory even when enumeration fails or keeps changing.
        if query.modes == zero<RawFnPtr>() { return 4; }
        let mut values: Buffer<U32> = buffer<U32>(0);
        for attempt in 0..8 {
            let mut count: U32 = 0;
            let result: I32 = call_trusted(vkGetPhysicalDeviceSurfacePresentModesKHR,query.modes,device.adapter.physical,
                query.surface,as_raw(borrowed_ptr(&mut count)),null<U32>());
            if result != 0 || count == 0 || count > 4096 { return 4; }
            resize(&mut values,cast<USize>(count));
            let read: I32 = call_trusted(vkGetPhysicalDeviceSurfacePresentModesKHR,query.modes,device.adapter.physical,
                query.surface,as_raw(borrowed_ptr(&mut count)),data(&mut values));
            if read == 5 { continue; }
            if read != 0 || cast<USize>(count) > len(&values) { return 4; }
            let mut mask: U32 = 4;
            for i in 0..cast<USize>(count) {
                if values[i] < 2 { mask = mask | (U32(1) << values[i]); }
            }
            return mask;
        }
        return 4;
    }

    fn ak_vk_present_log(request: U32, modes: U32, actual: U32) -> Unit {
        let names: Array<Utf8,5> = array<Array<Utf8,5>>("immediate","mailbox","fifo","fifo_relaxed","auto");
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Vulkan present requested="));
        ak_text_append(&mut line,utf8_bytes(names[cast<USize>(request)]));
        ak_text_append(&mut line,utf8_bytes(" active="));
        ak_text_append(&mut line,utf8_bytes(names[cast<USize>(actual)]));
        ak_text_append(&mut line,utf8_bytes(" available=fifo"));
        if (modes & 2) != 0 { ak_text_append(&mut line,utf8_bytes(",mailbox")); }
        if (modes & 1) != 0 { ak_text_append(&mut line,utf8_bytes(",immediate")); }
        push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),true);
    }

    unsafe fn ak_vk_swapchain_desc(api: &AkVkApi, device: &AkVkDevice, query: AkVkSurfaceQuery, requested: VkExtent2D) ->
        AkVkSwapchainDesc {
        let mut desc: AkVkSwapchainDesc = ak_vk_surface_desc(api,device,query,requested,false);
        if desc.status.result == 0 {
            let mut mode: Buffer<U8> = ak_install_value(utf8_bytes("AK_PRESENT_MODE"));
            for i in 0..len(&mode) { mode[i] = ak_asset_lower(mode[i]); }
            desc.requested_mode = ak_vk_present_request(slice(&mode,0,len(&mode)));
            desc.supported_modes = ak_vk_present_modes(device,query);
        }
        return desc;
    }

    unsafe fn ak_vk_surface_desc(api: &AkVkApi, device: &AkVkDevice, query: AkVkSurfaceQuery, requested: VkExtent2D,
        editor: Bool) -> AkVkSwapchainDesc {
        let mut desc: AkVkSwapchainDesc = zero<AkVkSwapchainDesc>();
        let mut caps: VkSurfaceCapabilitiesKHR = zero<VkSurfaceCapabilitiesKHR>();
        let status: I32 = call_trusted(vkGetPhysicalDeviceSurfaceCapabilitiesKHR,query.capabilities,device.adapter.physical,
            query.surface,as_raw(borrowed_ptr(&mut caps)));
        if status != 0 { desc.status = AkVkStatus(status,"vkGetPhysicalDeviceSurfaceCapabilitiesKHR"); return desc; }
        desc.extent = caps.currentExtent;
        if desc.extent.width == U32(4294967295) {
            desc.extent = VkExtent2D(ak_vk_extent_clamp(requested.width,caps.minImageExtent.width,caps.maxImageExtent.width),
                ak_vk_extent_clamp(requested.height,caps.minImageExtent.height,caps.maxImageExtent.height));
        }
        if requested.width == 0 || requested.height == 0 || desc.extent.width == 0 || desc.extent.height == 0 {
            desc.status = AkVkStatus(1,"Vulkan window extent");
            return desc;
        }
        if (caps.supportedUsageFlags & 0x10) == 0 || caps.supportedCompositeAlpha == 0 {
            desc.status = AkVkStatus(-1007,"Vulkan surface color attachments");
            return desc;
        }
        desc.minimum = saturating_add(caps.minImageCount,U32(1));
        if caps.maxImageCount != 0 && desc.minimum > caps.maxImageCount { desc.minimum = caps.maxImageCount; }
        desc.transform = caps.currentTransform;
        let variants: Array<U32,4> = array<Array<U32,4>>(1,2,4,8);
        for i in 0..4 {
            if (caps.supportedCompositeAlpha & variants[i]) != 0 { desc.alpha = variants[i]; break; }
        }
        if desc.alpha == 0 { desc.status = AkVkStatus(-1007,"Vulkan surface alpha"); return desc; }
        desc.status = ak_vk_surface_format(api,device,query,&mut desc.format,editor);
        return desc;
    }

    unsafe fn ak_vk_swapchain_destroy(chain: &mut AkVkSwapchain) -> Unit guarantees(NoUnwind) {
        let void_: OpaqueHandle = ak_vk_null();
        if chain.acquiring {
            call_trusted(vkWaitForFences,chain.wait_fence,chain.device,1,as_raw(borrowed_ptr(&chain.acquired)),1,U64(18446744073709551615));
        }
        if chain.acquired != void_ { call_trusted(vkDestroyFence,chain.drop_fence,chain.device,chain.acquired,null<U8>()); }
        if chain.spare != void_ { call_trusted(vkDestroySemaphore,chain.drop_semaphore,chain.device,chain.spare,null<U8>()); }
        if chain.available != void_ { call_trusted(vkDestroySemaphore,chain.drop_semaphore,chain.device,chain.available,null<U8>()); }
        if chain.handle_ != void_ { call_trusted(vkDestroySwapchainKHR,chain.destroy,chain.device,chain.handle_,null<U8>()); }
    }

    unsafe fn ak_vk_swapchain_owner(api: &AkVkApi, wsi: AkVkWsiApi, device: OpaqueHandle) ->
        Resource<AkVkSwapchain,ak_vk_swapchain_destroy> {
        let void_: OpaqueHandle = ak_vk_null();
        return resource(AkVkSwapchain(device,void_,void_,void_,void_,false,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(wsi.destroy),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(wsi.destroy_semaphore),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyFence),
            fn_ptr_cast<FnPtr<OpaqueHandle,U32,Ptr<OpaqueHandle>,U32,U64,I32>>(api.waitForFences)));
    }

    unsafe fn ak_vk_semaphore(wsi: AkVkWsiApi, device: OpaqueHandle, value: &mut OpaqueHandle) -> AkVkStatus {
        let info: VkSemaphoreCreateInfo = VkSemaphoreCreateInfo(9,null<U8>(),0);
        let result: I32 = call_trusted(vkCreateSemaphore,wsi.create_semaphore,device,as_raw(borrowed_ptr(&info)),null<U8>(),
            as_raw(borrowed_ptr(value)));
        return AkVkStatus(result,"vkCreateSemaphore");
    }

    unsafe fn ak_vk_swapchain_open(api: &AkVkApi, wsi: AkVkWsiApi, device: &AkVkDevice, chain: &mut AkVkSwapchain,
        surface: OpaqueHandle, desc: AkVkSwapchainDesc) -> AkVkStatus {
        let mut info: VkSwapchainCreateInfoKHR = zero<VkSwapchainCreateInfoKHR>();
        info.sType = 1000001000;
        info.surface = surface;
        info.minImageCount = desc.minimum;
        info.imageFormat = desc.format.format;
        info.imageColorSpace = desc.format.colorSpace;
        info.imageExtent = desc.extent;
        info.imageArrayLayers = 1;
        info.imageUsage = 0x10;
        let families: Array<U32,2> = array<Array<U32,2>>(device.adapter.queue_family,device.adapter.present_family);
        if families[0] != families[1] {
            info.imageSharingMode = 1;
            info.queueFamilyIndexCount = 2;
            info.pQueueFamilyIndices = data(&families);
        }
        info.preTransform = desc.transform;
        info.compositeAlpha = desc.alpha;
        info.presentMode = ak_vk_present_choice(desc.requested_mode,desc.supported_modes);
        info.clipped = 1;
        let mut swapchain: OpaqueHandle = ak_vk_null();
        let mut created: I32 = call_trusted(vkCreateSwapchainKHR,wsi.create,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut swapchain)));
        // A mailbox implementation can need extra images. Retry once with
        // FIFO on allocation or initialization failure, never on surface loss.
        if info.presentMode != 2 && (created == -2 || created == -3) {
            info.presentMode = 2;
            created = call_trusted(vkCreateSwapchainKHR,wsi.create,device.logical,as_raw(borrowed_ptr(&info)),
                null<U8>(),as_raw(borrowed_ptr(&mut swapchain)));
        }
        if created != 0 { return AkVkStatus(created,"vkCreateSwapchainKHR"); }
        chain.handle_ = swapchain;
        if desc.supported_modes != 0 { ak_vk_present_log(desc.requested_mode,desc.supported_modes,info.presentMode); }
        let available: AkVkStatus = ak_vk_semaphore(wsi,device.logical,&mut chain.available);
        if available.result != 0 { return available; }
        let fence_info: VkFenceCreateInfo = VkFenceCreateInfo(8,null<U8>(),0);
        let fence: I32 = call_trusted(vkCreateFence,api.createFence,device.logical,as_raw(borrowed_ptr(&fence_info)),
            null<U8>(),as_raw(borrowed_ptr(&mut chain.acquired)));
        return AkVkStatus(fence,"vkCreateFence acquire");
    }

    unsafe fn ak_vk_swapchain_images(wsi: AkVkWsiApi, chain: &AkVkSwapchain, images: &mut Buffer<OpaqueHandle>) -> AkVkStatus {
        let mut count: U32 = 0;
        for attempt in 0..8 {
            let queried: I32 = call_trusted(vkGetSwapchainImagesKHR,wsi.images,chain.device,chain.handle_,
                as_raw(borrowed_ptr(&mut count)),null<OpaqueHandle>());
            if queried != 0 { return AkVkStatus(queried,"vkGetSwapchainImagesKHR"); }
            if count == 0 || count > 4096 { return AkVkStatus(-1007,"Vulkan swapchain image count"); }
            resize(images,cast<USize>(count));
            let read: I32 = call_trusted(vkGetSwapchainImagesKHR,wsi.images,chain.device,chain.handle_,
                as_raw(borrowed_ptr(&mut count)),data(images));
            if read == 5 { continue; }
            if read == 0 { resize(images,cast<USize>(count)); }
            return AkVkStatus(read,"vkGetSwapchainImagesKHR");
        }
        return AkVkStatus(5,"vkGetSwapchainImagesKHR");
    }

    unsafe fn ak_vk_present_image_destroy(image: &mut AkVkPresentImage) -> Unit guarantees(NoUnwind) {
        let void_: OpaqueHandle = ak_vk_null();
        if image.framebuffer != void_ {
            call_trusted(vkDestroyFramebuffer,image.drop_framebuffer,image.device,image.framebuffer,null<U8>());
        }
        if image.view != void_ { call_trusted(vkDestroyImageView,image.drop_view,image.device,image.view,null<U8>()); }
        if image.rendered != void_ { call_trusted(vkDestroySemaphore,image.drop_semaphore,image.device,image.rendered,null<U8>()); }
    }

    unsafe fn ak_vk_present_image_owner(api: &AkVkApi, wsi: AkVkWsiApi, device: OpaqueHandle, image: OpaqueHandle) ->
        Resource<AkVkPresentImage,ak_vk_present_image_destroy> {
        let void_: OpaqueHandle = ak_vk_null();
        return resource(AkVkPresentImage(device,image,void_,void_,void_,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyImageView),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyFramebuffer),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(wsi.destroy_semaphore)));
    }

    unsafe fn ak_vk_present_image_open(api: &AkVkApi, wsi: AkVkWsiApi, image: &mut AkVkPresentImage, pass_: OpaqueHandle,
        desc: AkVkSwapchainDesc) -> AkVkStatus {
        let mut view: VkImageViewCreateInfo = zero<VkImageViewCreateInfo>();
        view.sType = 15;
        view.image = image.image;
        view.viewType = 1;
        view.format = desc.format.format;
        view.subresourceRange = VkImageSubresourceRange(1,0,1,0,1);
        let created: I32 = call_trusted(vkCreateImageView,api.createImageView,image.device,as_raw(borrowed_ptr(&view)),
            null<U8>(),as_raw(borrowed_ptr(&mut image.view)));
        if created != 0 { return AkVkStatus(created,"vkCreateImageView swapchain"); }
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(image.view);
        let framebuffer: AkVkStatus = ak_vk_framebuffer(api,image.device,pass_,desc.extent,slice(&views,0,1),&mut image.framebuffer);
        if framebuffer.result != 0 { return framebuffer; }
        return ak_vk_semaphore(wsi,image.device,&mut image.rendered);
    }

    unsafe fn ak_vk_acquire(api: &AkVkApi, wsi: AkVkWsiApi, chain: &mut AkVkSwapchain) -> AkVkAcquiredImage {
        if chain.acquiring {
            let waited: I32 = call_trusted(vkWaitForFences,chain.wait_fence,chain.device,1,as_raw(borrowed_ptr(&chain.acquired)),1,0);
            if waited != 0 { return AkVkAcquiredImage(0,AkVkStatus(waited,"vkWaitForFences acquire")); }
            let reset: I32 = call_trusted(vkResetFences,api.resetFences,chain.device,1,as_raw(borrowed_ptr(&chain.acquired)));
            if reset != 0 { return AkVkAcquiredImage(0,AkVkStatus(reset,"vkResetFences acquire")); }
            chain.acquiring = false;
        }
        let mut index: U32 = 0;
        let result: I32 = call_trusted(vkAcquireNextImageKHR,wsi.acquire,chain.device,chain.handle_,0,
            chain.available,chain.acquired,as_raw(borrowed_ptr(&mut index)));
        if result == 0 || result == 1000001003 { chain.acquiring = true; }
        return AkVkAcquiredImage(index,AkVkStatus(result,"vkAcquireNextImageKHR"));
    }

    unsafe fn ak_vk_present(wsi: AkVkWsiApi, queue: OpaqueHandle, chain: OpaqueHandle, index: U32, semaphore: OpaqueHandle) ->
        AkVkStatus {
        let info: VkPresentInfoKHR = VkPresentInfoKHR(1000001001,null<U8>(),1,as_raw(borrowed_ptr(&semaphore)),
            1,as_raw(borrowed_ptr(&chain)),as_raw(borrowed_ptr(&index)),null<I32>());
        let result: I32 = call_trusted(vkQueuePresentKHR,wsi.present,queue,as_raw(borrowed_ptr(&info)));
        return AkVkStatus(result,"vkQueuePresentKHR");
    }
}
