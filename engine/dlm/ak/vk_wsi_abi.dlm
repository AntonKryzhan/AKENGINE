module ak.vk_wsi_abi
import ak.vk_abi

native {
    trust "vulkan";
    record VkWin32SurfaceCreateInfoKHR repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; hinstance: USize; hwnd: USize;
    }
    record VkHeadlessSurfaceCreateInfoEXT repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; }
    record VkXlibSurfaceCreateInfoKHR repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; dpy: USize; window: USize;
    }
    record VkExtensionProperties repr(C) { extensionName: Array<U8,256>; specVersion: U32; }
    record VkSurfaceCapabilitiesKHR repr(C) {
        minImageCount: U32; maxImageCount: U32; currentExtent: VkExtent2D; minImageExtent: VkExtent2D; maxImageExtent: VkExtent2D;
        maxImageArrayLayers: U32; supportedTransforms: U32; currentTransform: U32; supportedCompositeAlpha: U32; supportedUsageFlags: U32;
    }
    record VkSurfaceFormatKHR repr(C) { format: U32; colorSpace: U32; }
    record VkSwapchainCreateInfoKHR repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; surface: OpaqueHandle; minImageCount: U32; imageFormat: U32; imageColorSpace: U32;
        imageExtent: VkExtent2D; imageArrayLayers: U32; imageUsage: U32; imageSharingMode: U32; queueFamilyIndexCount: U32;
        pQueueFamilyIndices: Ptr<U32>; preTransform: U32; compositeAlpha: U32; presentMode: U32; clipped: U32; oldSwapchain: OpaqueHandle;
    }
    record VkSemaphoreCreateInfo repr(C) { sType: U32; pNext: Ptr<U8>; flags: U32; }
    record VkPresentInfoKHR repr(C) {
        sType: U32; pNext: Ptr<U8>; waitSemaphoreCount: U32; pWaitSemaphores: Ptr<OpaqueHandle>;
        swapchainCount: U32; pSwapchains: Ptr<OpaqueHandle>; pImageIndices: Ptr<U32>; pResults: Ptr<I32>;
    }

    extern "C" fn vkGetInstanceProcAddr(instance: OpaqueHandle, name: Ptr<U8>) -> RawFnPtr from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetDeviceProcAddr(device: OpaqueHandle, name: Ptr<U8>) -> RawFnPtr from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateWin32SurfaceKHR(instance: OpaqueHandle, info: Ptr<VkWin32SurfaceCreateInfoKHR>,
        allocator: Ptr<U8>, surface: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateHeadlessSurfaceEXT(instance: OpaqueHandle, info: Ptr<VkHeadlessSurfaceCreateInfoEXT>,
        allocator: Ptr<U8>, surface: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateXlibSurfaceKHR(instance: OpaqueHandle, info: Ptr<VkXlibSurfaceCreateInfoKHR>,
        allocator: Ptr<U8>, surface: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroySurfaceKHR(instance: OpaqueHandle, surface: OpaqueHandle, allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceSurfaceSupportKHR(physical: OpaqueHandle, family: U32, surface: OpaqueHandle,
        supported: Ptr<U32>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceSurfaceCapabilitiesKHR(physical: OpaqueHandle, surface: OpaqueHandle,
        caps: Ptr<VkSurfaceCapabilitiesKHR>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceSurfaceFormatsKHR(physical: OpaqueHandle, surface: OpaqueHandle,
        count: Ptr<U32>, formats: Ptr<VkSurfaceFormatKHR>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceSurfacePresentModesKHR(physical: OpaqueHandle, surface: OpaqueHandle,
        count: Ptr<U32>, modes: Ptr<U32>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkEnumerateDeviceExtensionProperties(physical: OpaqueHandle, layer: Ptr<U8>,
        count: Ptr<U32>, props: Ptr<VkExtensionProperties>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateSwapchainKHR(device: OpaqueHandle, info: Ptr<VkSwapchainCreateInfoKHR>,
        allocator: Ptr<U8>, handle_: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroySwapchainKHR(device: OpaqueHandle, swapchain: OpaqueHandle,
        allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetSwapchainImagesKHR(device: OpaqueHandle, swapchain: OpaqueHandle,
        count: Ptr<U32>, images: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkAcquireNextImageKHR(device: OpaqueHandle, swapchain: OpaqueHandle, timeout: U64,
        semaphore: OpaqueHandle, fence: OpaqueHandle, index: Ptr<U32>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkQueuePresentKHR(queue: OpaqueHandle, info: Ptr<VkPresentInfoKHR>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateSemaphore(device: OpaqueHandle, info: Ptr<VkSemaphoreCreateInfo>,
        allocator: Ptr<U8>, semaphore: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroySemaphore(device: OpaqueHandle, semaphore: OpaqueHandle,
        allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);

    record AkVkSurfaceQuery repr(C) {
        surface: OpaqueHandle; support: RawFnPtr; capabilities: RawFnPtr; formats: RawFnPtr; modes: RawFnPtr; device_extensions: RawFnPtr;
    }
    record AkVkWsiApi repr(C) {
        create: RawFnPtr; destroy: RawFnPtr; images: RawFnPtr; acquire: RawFnPtr; present: RawFnPtr;
        create_semaphore: RawFnPtr; destroy_semaphore: RawFnPtr;
    }
}
