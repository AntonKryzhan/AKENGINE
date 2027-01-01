module ak.vk_rt_abi
import ak.vk_wsi_abi

native {
    trust "vulkan";
    record VkRayQueryFeatures repr(C) { sType: U32; next: Ptr<U8>; ray: U32; }
    record VkAccelerationFeatures repr(C) {
        sType: U32; next: Ptr<U8>; acceleration: U32; replay: U32; indirect: U32; host: U32; update_: U32;
    }
    record VkAddressFeatures repr(C) { sType: U32; next: Ptr<U8>; address_: U32; replay: U32; multi: U32; }
    record VkStorage16Features repr(C) { sType: U32; next: Ptr<U8>; buffer16: U32; uniform16: U32; push16: U32; io16: U32; }
    record VkFloat16Features repr(C) { sType: U32; next: Ptr<U8>; float16: U32; int8: U32; }
    record VkSubgroupControlFeatures repr(C) { sType: U32; next: Ptr<U8>; control: U32; full: U32; }
    record VkSubgroupProperties repr(C) { sType: U32; next: Ptr<U8>; size: U32; stages: U32; operations: U32; all: U32; }
    record VkFeatures2 repr(C) { sType: U32; next: Ptr<U8>; features: Array<U32,55>; }
    record VkProperties2 repr(C) { sType: U32; next: Ptr<U8>; properties: VkPhysicalDeviceProperties; }
    record VkAccelerationLimits repr(C) {
        sType: U32; next: Ptr<U8>; geometries: U64; instances: U64; primitives: U64;
        stage: U32; stage_update: U32; sets: U32; set_update: U32; alignment: U32;
    }
    record VkMemoryAllocateFlagsInfo repr(C) { sType: U32; next: Ptr<U8>; flags: U32; mask: U32; }
    record VkRtAddressInfo repr(C) { sType: U32; next: Ptr<U8>; object: OpaqueHandle; }
    record VkRtCreateInfo repr(C) {
        sType: U32; next: Ptr<U8>; flags: U32; storage: OpaqueHandle; offset: U64; size: U64; kind: U32; address_: U64;
    }
    // VkAccelerationStructureGeometryDataKHR is a union. Instances use the
    // same first 32 bytes as the triangle member (arrayOfPointers = 0).
    // At byte 16 triangles use VkFormat plus four bytes of padding.
    // AABBs use that entire slot for the device address, followed by stride.
    record VkRtData repr(C) {
        sType: U32; next: Ptr<U8>; format: U64; vertices: U64; stride: U64; maximum: U32; indices: U32; index_data: U64; transform: U64;
    }
    record VkRtGeometry repr(C) { sType: U32; next: Ptr<U8>; kind: U32; payload: VkRtData; flags: U32; }
    record VkRtBuildInfo repr(C) {
        sType: U32; next: Ptr<U8>; kind: U32; flags: U32; mode: U32; source: OpaqueHandle; target: OpaqueHandle;
        count: U32; geometry: Ptr<VkRtGeometry>; pointers: Ptr<Ptr<VkRtGeometry>>; scratch: U64;
    }
    record VkRtBuildRange repr(C) { count: U32; offset: U32; first: U32; transform: U32; }
    record VkRtSizes repr(C) { sType: U32; next: Ptr<U8>; storage: U64; update_: U64; build: U64; }
    record VkRtWrite repr(C) { sType: U32; next: Ptr<U8>; count: U32; structures: Ptr<OpaqueHandle>; }
    record VkRtCopy repr(C) { sType: U32; next: Ptr<U8>; source: OpaqueHandle; target: OpaqueHandle; mode: U32; }
    record VkRtBarrier repr(C) { sType: U32; next: Ptr<U8>; source: U32; target: U32; }

    extern "C" fn vkEnumerateInstanceVersion(version: Ptr<U32>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkEnumerateInstanceExtensionProperties(layer: Ptr<U8>, count: Ptr<U32>, props: Ptr<VkExtensionProperties>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceFeatures2(physical: OpaqueHandle, features: Ptr<VkFeatures2>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPhysicalDeviceProperties2(physical: OpaqueHandle, properties: Ptr<VkProperties2>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetBufferDeviceAddress(device: OpaqueHandle, info: Ptr<VkRtAddressInfo>) -> U64 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetAccelerationStructureDeviceAddressKHR(device: OpaqueHandle, info: Ptr<VkRtAddressInfo>) -> U64 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCreateAccelerationStructureKHR(device: OpaqueHandle, info: Ptr<VkRtCreateInfo>, allocator: Ptr<U8>, result: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyAccelerationStructureKHR(device: OpaqueHandle, value: OpaqueHandle, allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetAccelerationStructureBuildSizesKHR(device: OpaqueHandle, kind: U32, info: Ptr<VkRtBuildInfo>,
        counts: Ptr<U32>, sizes: Ptr<VkRtSizes>) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdBuildAccelerationStructuresKHR(cmd: OpaqueHandle, count: U32, infos: Ptr<VkRtBuildInfo>,
        ranges: Ptr<Ptr<VkRtBuildRange>>) -> Unit from "vulkan" guarantees(NoUnwind);

    extern "C" fn vkCmdWriteAccelerationStructuresPropertiesKHR(cmd: OpaqueHandle, count: U32, items: Ptr<OpaqueHandle>,
        kind: U32, pool: OpaqueHandle, first: U32) -> Unit from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkCmdCopyAccelerationStructureKHR(cmd: OpaqueHandle, info: Ptr<VkRtCopy>) -> Unit from "vulkan" guarantees(NoUnwind);

    record AkRayApi repr(C) {
        requested: U32; capable: Bool; enabled: Bool; limits: VkAccelerationLimits;
        instance_extensions: RawFnPtr; extensions: RawFnPtr; features: RawFnPtr; properties: RawFnPtr; get: RawFnPtr;
        address_: RawFnPtr; reference: RawFnPtr; create: RawFnPtr; destroy: RawFnPtr; sizes: RawFnPtr; build: RawFnPtr; measure: RawFnPtr; compact: RawFnPtr;
    }

    unsafe fn ak_ray_request(rt: &mut AkRayApi, loader: &OsLibrary, mode: U32) -> Unit {
        // The deferred renderer also needs Vulkan 1.2 feature queries for FidelityFX without ray tracing.
        rt.requested = mode;
        let version: RawFnPtr = os_library_procedure(loader,utf8_bytes("vkEnumerateInstanceVersion"));
        let mut v: U32 = 0;
        if version == zero<RawFnPtr>() || call_trusted(vkEnumerateInstanceVersion,version,as_raw(borrowed_ptr(&mut v))) != 0 || v < 0x402000 { return; }
        rt.instance_extensions = os_library_procedure(loader,utf8_bytes("vkEnumerateInstanceExtensionProperties"));
        rt.extensions = os_library_procedure(loader,utf8_bytes("vkEnumerateDeviceExtensionProperties"));
        rt.features = os_library_procedure(loader,utf8_bytes("vkGetPhysicalDeviceFeatures2"));
        rt.properties = os_library_procedure(loader,utf8_bytes("vkGetPhysicalDeviceProperties2"));
        rt.get = os_library_procedure(loader,utf8_bytes("vkGetDeviceProcAddr"));
        rt.capable = rt.extensions != zero<RawFnPtr>() && rt.features != zero<RawFnPtr>() &&
            rt.properties != zero<RawFnPtr>() && rt.get != zero<RawFnPtr>();
    }

    fn ak_ray_extension(item: &VkExtensionProperties, name: Utf8) -> Bool {
        let bytes: Slice<U8> = utf8_bytes(name);
        if len(bytes) >= 256 || item.extensionName[len(bytes)] != 0 { return false; }
        for i in 0..len(bytes) { if item.extensionName[i] != bytes[i] { return false; } }
        return true;
    }

    unsafe fn ak_ray_support(rt: &AkRayApi, api: &AkVkApi, physical: OpaqueHandle, properties: &VkPhysicalDeviceProperties) -> VkAccelerationLimits {
        let none: VkAccelerationLimits = zero<VkAccelerationLimits>();
        if !rt.capable || properties.apiVersion < 0x402000 || properties.limits.maxPerStageDescriptorStorageBuffers < 5 { return none; }
        if (rt.requested & 4) != 0 && properties.limits.maxPerStageDescriptorStorageBuffers < 6 { return none; }
        let mut count: U32 = 0;
        if call_trusted(vkEnumerateDeviceExtensionProperties,rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>()) != 0 || count == 0 || count > 4096 { return none; }
        let mut items: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(cast<USize>(count));
        if call_trusted(vkEnumerateDeviceExtensionProperties,rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),data(&mut items)) != 0 { return none; }
        let mut mask: U32 = 0;
        for i in 0..cast<USize>(count) {
            if ak_ray_extension(&items[i],"VK_KHR_deferred_host_operations") { mask = mask | 1; }
            if ak_ray_extension(&items[i],"VK_KHR_acceleration_structure") { mask = mask | 2; }
            if ak_ray_extension(&items[i],"VK_KHR_ray_query") { mask = mask | 4; }
        }
        if mask != 7 { return none; }
        let mut fmt: VkFormatProperties = zero<VkFormatProperties>();
        call_trusted(vkGetPhysicalDeviceFormatProperties,api.getPhysicalDeviceFormatProperties,physical,106,as_raw(borrowed_ptr(&mut fmt)));
        if (fmt.bufferFeatures & 0x20000000) == 0 { return none; }
        let mut query: VkRayQueryFeatures = VkRayQueryFeatures(1000348013,null<U8>(),0);
        let mut accel: VkAccelerationFeatures = VkAccelerationFeatures(1000150013,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut query)))),0,0,0,0,0);
        let mut addr: VkAddressFeatures = VkAddressFeatures(1000257000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut accel)))),0,0,0);
        let mut features: VkFeatures2 = VkFeatures2(1000059000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut addr)))),zero<Array<U32,55>>());
        call_trusted(vkGetPhysicalDeviceFeatures2,rt.features,physical,as_raw(borrowed_ptr(&mut features)));
        if addr.address_ == 0 || accel.acceleration == 0 || query.ray == 0 { return none; }
        let mut caps: VkAccelerationLimits = none;
        caps.sType = 1000150014;
        let mut props: VkProperties2 = VkProperties2(1000059001,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut caps)))),zero<VkPhysicalDeviceProperties>());
        call_trusted(vkGetPhysicalDeviceProperties2,rt.properties,physical,as_raw(borrowed_ptr(&mut props)));
        if caps.geometries == 0 || caps.stage == 0 || caps.sets == 0 || caps.alignment == 0 { return none; }
        return caps;
    }

    unsafe fn ak_ray_load(rt: &mut AkRayApi, device: OpaqueHandle) -> Bool {
        rt.address_ = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkGetBufferDeviceAddress\0")));
        rt.reference = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkGetAccelerationStructureDeviceAddressKHR\0")));
        rt.create = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkCreateAccelerationStructureKHR\0")));
        rt.destroy = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkDestroyAccelerationStructureKHR\0")));
        rt.sizes = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkGetAccelerationStructureBuildSizesKHR\0")));
        rt.build = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkCmdBuildAccelerationStructuresKHR\0")));
        rt.measure = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkCmdWriteAccelerationStructuresPropertiesKHR\0")));
        rt.compact = call_trusted(vkGetDeviceProcAddr,rt.get,device,data(utf8_bytes("vkCmdCopyAccelerationStructureKHR\0")));
        return rt.address_ != zero<RawFnPtr>() && rt.reference != zero<RawFnPtr>() && rt.create != zero<RawFnPtr>() &&
            rt.destroy != zero<RawFnPtr>() && rt.sizes != zero<RawFnPtr>() && rt.build != zero<RawFnPtr>();
    }
}
