module ak.vk_device
import ak.vk_rt_abi
import ak.install_os
import std.native_os

native {
    trust "vulkan";
    record VkPipelineCacheCreateInfo repr(C) {
        sType: U32; pNext: Ptr<U8>; flags: U32; initialDataSize: USize; pInitialData: Ptr<U8>;
    }
    extern "C" fn vkCreatePipelineCache(device: OpaqueHandle, info: Ptr<VkPipelineCacheCreateInfo>, allocator: Ptr<U8>,
        cache: Ptr<OpaqueHandle>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkGetPipelineCacheData(device: OpaqueHandle, cache: OpaqueHandle, size: Ptr<USize>,
        bytes: Ptr<U8>) -> I32 from "vulkan" guarantees(NoUnwind);
    extern "C" fn vkDestroyPipelineCache(device: OpaqueHandle, cache: OpaqueHandle, allocator: Ptr<U8>) -> Unit from "vulkan" guarantees(NoUnwind);

    record AkVkCache repr(C) {
        handle_: OpaqueHandle; vendor: U32; chip: U32; driver: U32; uuid: Array<U8,16>;
        seed_bytes: USize; seed_hash: U64;
    }

    // Driver binaries belong in the user's cache, never beside a project or scene.
    unsafe fn ak_vk_cache_path(cache: &AkVkCache, create: Bool) -> Buffer<U8> {
        let mut path: Buffer<U8> = buffer<U8>(0);
        if os_path_separator(U8(92)) {
            path = ak_install_value(utf8_bytes("LOCALAPPDATA"));
            if len(&path) < 3 || path[1] != 58 || path[2] != 47 { return buffer<U8>(0); }
        } else {
            path = ak_install_value(utf8_bytes("XDG_CACHE_HOME"));
            if len(&path) == 0 || path[0] != 47 {
                path = ak_install_value(utf8_bytes("HOME"));
                if len(&path) == 0 || path[0] != 47 { return buffer<U8>(0); }
                ak_text_append(&mut path,utf8_bytes("/.cache"));
            }
        }
        ak_text_append(&mut path,utf8_bytes("/AKEngine/Vulkan"));
        if create && os_make_directories(slice(&path,0,len(&path))) != 0 { return buffer<U8>(0); }
        push(&mut path,U8(47));
        ak_asset_hex(&mut path,cast<U64>(cache.vendor),8);
        ak_asset_hex(&mut path,cast<U64>(cache.chip),8);
        ak_text_append(&mut path,utf8_bytes(".akpc"));
        return move path;
    }

    fn ak_vk_cache_field(bytes: Slice<U8>, at: USize, n: USize) -> U64 {
        let mut value: U64 = 0;
        for i in 0..n { value = value | (cast<U64>(bytes[at+i]) << cast<U64>(i*8)); }
        return value;
    }

    // VK_PIPELINE_CACHE_HEADER_VERSION_ONE is 32 bytes, little endian on all hosts.
    fn ak_vk_cache_compatible(cache: &AkVkCache, blob: Slice<U8>) -> Bool {
        if len(blob) < 32 || len(blob) > 67108864 || ak_vk_cache_field(blob,0,4) != 32 ||
            ak_vk_cache_field(blob,4,4) != 1 || ak_vk_cache_field(blob,8,4) != cast<U64>(cache.vendor) ||
            ak_vk_cache_field(blob,12,4) != cast<U64>(cache.chip) { return false; }
        for i in 0..16 { if blob[16+i] != cache.uuid[i] { return false; } }
        return true;
    }

    // AKP1 wrapper protects against stale drivers, architecture changes, truncation and corruption.
    fn ak_vk_cache_valid(cache: &AkVkCache, file: Slice<U8>) -> Bool {
        if len(file) < 56 || len(file) > 67108888 || ak_vk_cache_field(file,0,4) != 0x31504b41 ||
            ak_vk_cache_field(file,4,4) != cast<U64>(cache.driver) || ak_vk_cache_field(file,8,4) != cast<U64>(len(file)-24) ||
            ak_vk_cache_field(file,12,4) != cast<U64>(size_of<USize>()) { return false; }
        let blob: Slice<U8> = slice(&file,24,len(file)-24);
        return ak_vk_cache_compatible(cache,blob) && ak_vk_cache_field(file,16,8) == ak_asset_hash(blob,14695981039346656037);
    }

    unsafe fn ak_vk_cache_open(api: &AkVkApi, logical: OpaqueHandle, physical: OpaqueHandle, cache: &mut AkVkCache) -> Unit {
        let mut props: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
        call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,physical,as_raw(borrowed_ptr(&mut props)));
        cache.vendor = props.vendorID; cache.chip = props.deviceID;
        cache.driver = props.driverVersion; cache.uuid = props.pipelineCacheUUID;
        let path: Buffer<U8> = ak_vk_cache_path(&*cache,false);
        let mut info: VkPipelineCacheCreateInfo = VkPipelineCacheCreateInfo(17,null<U8>(),0,0,null<U8>());
        let mut pipeline: OpaqueHandle = handle(null<U8>());
        if len(&path) != 0 {
            let read: OsRead = os_file_read(slice(&path,0,len(&path)),67108888);
            let file: Slice<U8> = slice(&read.bytes,0,len(&read.bytes));
            if read.status == 0 && ak_vk_cache_valid(&*cache,file) {
                info.initialDataSize = len(file)-24;
                info.pInitialData = ptr_offset(data(file),24);
                if call_trusted(vkCreatePipelineCache,api.createPipelineCache,logical,as_raw(borrowed_ptr(&info)),
                    null<U8>(),as_raw(borrowed_ptr(&mut pipeline))) == 0 {
                    cache.handle_ = pipeline; cache.seed_bytes = info.initialDataSize; cache.seed_hash = ak_vk_cache_field(file,16,8);
                    return;
                }
                info.initialDataSize = 0; info.pInitialData = null<U8>();
            }
        }
        if call_trusted(vkCreatePipelineCache,api.createPipelineCache,logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut pipeline))) == 0 { cache.handle_ = pipeline; }
    }

    // Called once after the last pipeline builder has returned. Never serialize in the render loop.
    unsafe fn ak_vk_cache_store(api: &AkVkApi, logical: OpaqueHandle, cache: &AkVkCache) -> Bool {
        if cache.handle_ == handle(null<U8>()) { return false; }
        let mut size: USize = 0;
        if call_trusted(vkGetPipelineCacheData,api.getPipelineCacheData,logical,cache.handle_,
            as_raw(borrowed_ptr(&mut size)),null<U8>()) != 0 || size < 32 || size > 67108864 { return false; }
        let mut file: Buffer<U8> = buffer<U8>(size+24);
        if call_trusted(vkGetPipelineCacheData,api.getPipelineCacheData,logical,cache.handle_,
            as_raw(borrowed_ptr(&mut size)),ptr_offset(data(&mut file),24)) != 0 || size != len(&file)-24 { return false; }
        let mut digest: U64 = 0;
        {
            let blob: Slice<U8> = slice(&file,24,size);
            if !ak_vk_cache_compatible(cache,blob) { return false; }
            digest = ak_asset_hash(blob,14695981039346656037);
        }
        if size == cache.seed_bytes && digest == cache.seed_hash { return true; }
        let fields: Array<U64,3> = array<Array<U64,3>>(U64(0x31504b41) | (cast<U64>(cache.driver) << 32),
            cast<U64>(size) | (cast<U64>(size_of<USize>()) << 32),digest);
        for i in 0..24 { file[i] = cast<U8>((fields[i/8] >> cast<U64>((i%8)*8)) & U64(255)); }
        let path: Buffer<U8> = ak_vk_cache_path(cache,true);
        return len(&path) != 0 && os_file_write_atomic(slice(&path,0,len(&path)),slice(&file,0,len(&file))) == 0;
    }

    record AkVkStatus repr(C) { result: I32; operation: Utf8; }
    record AkVkAdapter repr(C) {
        device_type: U32; vendor_id: U32; device_id: U32; driver_version: U32; wave_size: U32;
        physical: OpaqueHandle; queue_family: U32; present_family: U32; depth_format: U32; storage_range: U32; score: U32; timestamp_bits: U32; timestamp_period: F32; indirect_limit: U32; image_limit: U32; feedback: Bool; bc3: Bool;
        subgroups: Bool; draw_count: RawFnPtr; mesh_draw: RawFnPtr;
    }
    record AkVkQueues repr(C) { graphics: U32; present: U32; timestamp_bits: U32; }
    record AkVkDevice repr(C) {
        instance: OpaqueHandle; logical: OpaqueHandle; queue: OpaqueHandle; present: OpaqueHandle; adapter: AkVkAdapter;
        rt: AkRayApi; memory: VkPhysicalDeviceMemoryProperties; fsr: Bool;
        wait_idle: FnPtr<OpaqueHandle,I32>;
        destroy_device: FnPtr<OpaqueHandle,Ptr<U8>,Unit>;
        destroy_instance: FnPtr<OpaqueHandle,Ptr<U8>,Unit>;
        cache: AkVkCache; destroy_cache: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }

    fn ak_vk_null() -> OpaqueHandle { return handle(null<U8>()); }
    fn ak_vk_ok() -> AkVkStatus { return AkVkStatus(0,""); }

    unsafe fn ak_vk_device_destroy(device: &mut AkVkDevice) -> Unit guarantees(NoUnwind) {
        if device.logical != ak_vk_null() {
            call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical);
            if device.cache.handle_ != ak_vk_null() {
                call_trusted(vkDestroyPipelineCache,device.destroy_cache,device.logical,device.cache.handle_,null<U8>());
            }
            call_trusted(vkDestroyDevice,device.destroy_device,device.logical,null<U8>());
        }
        if device.instance != ak_vk_null() {
            call_trusted(vkDestroyInstance,device.destroy_instance,device.instance,null<U8>());
        }
    }

    unsafe fn ak_vk_device_owner(api: &AkVkApi) -> Resource<AkVkDevice,ak_vk_device_destroy> {
        return resource(AkVkDevice(ak_vk_null(),ak_vk_null(),ak_vk_null(),ak_vk_null(),zero<AkVkAdapter>(),zero<AkRayApi>(),
            zero<VkPhysicalDeviceMemoryProperties>(),false,fn_ptr_cast<FnPtr<OpaqueHandle,I32>>(api.deviceWaitIdle),
            fn_ptr_cast<FnPtr<OpaqueHandle,Ptr<U8>,Unit>>(api.destroyDevice),
            fn_ptr_cast<FnPtr<OpaqueHandle,Ptr<U8>,Unit>>(api.destroyInstance),zero<AkVkCache>(),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyPipelineCache)));
    }

    unsafe fn ak_vk_queues(api: &AkVkApi, physical: OpaqueHandle, query: AkVkSurfaceQuery) -> AkVkQueues {
        return ak_vk_queues_for(api,physical,query,false);
    }

    unsafe fn ak_vk_queues_for(api: &AkVkApi, physical: OpaqueHandle, query: AkVkSurfaceQuery, compute: Bool) -> AkVkQueues {
        let missing: U32 = 4294967295;
        let mut queues: AkVkQueues = AkVkQueues(missing,missing,0);
        let mut count: U32 = 0;
        call_trusted(vkGetPhysicalDeviceQueueFamilyProperties,api.getPhysicalDeviceQueueFamilyProperties,
            physical,as_raw(borrowed_ptr(&mut count)),null<VkQueueFamilyProperties>());
        if count == 0 || count > 4096 { return queues; }
        let mut families: Buffer<VkQueueFamilyProperties> = buffer<VkQueueFamilyProperties>(cast<USize>(count));
        call_trusted(vkGetPhysicalDeviceQueueFamilyProperties,api.getPhysicalDeviceQueueFamilyProperties,
            physical,as_raw(borrowed_ptr(&mut count)),data(&mut families));
        for i in 0..cast<USize>(count) {
            if families[i].queueCount == 0 { continue; }
            let index: U32 = cast<U32>(i);
            let graphics: Bool = (families[i].queueFlags & U32(1)) != 0 &&
                (!compute || (families[i].queueFlags & U32(2)) != 0);
            if query.surface == ak_vk_null() {
                if graphics { return AkVkQueues(index,index,families[i].timestampValidBits); }
                continue;
            }
            let mut present: U32 = 0;
            let status: I32 = call_trusted(vkGetPhysicalDeviceSurfaceSupportKHR,query.support,physical,index,query.surface,
                as_raw(borrowed_ptr(&mut present)));
            if status != 0 { return AkVkQueues(missing,missing,0); }
            if graphics && present != 0 { return AkVkQueues(index,index,families[i].timestampValidBits); }
            if graphics && queues.graphics == missing { queues.graphics = index; queues.timestamp_bits = families[i].timestampValidBits; }
            if present != 0 && queues.present == missing { queues.present = index; }
        }
        return queues;
    }

    unsafe fn ak_vk_has_swapchain(physical: OpaqueHandle, enumerate: RawFnPtr) -> Bool {
        let mut count: U32 = 0;
        let mut properties: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(0);
        for attempt in 0..8 {
            let queried: I32 = call_trusted(vkEnumerateDeviceExtensionProperties,enumerate,physical,null<U8>(),
                as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>());
            if queried != 0 || count == 0 || count > 4096 { return false; }
            resize(&mut properties,cast<USize>(count));
            let read: I32 = call_trusted(vkEnumerateDeviceExtensionProperties,enumerate,physical,null<U8>(),
                as_raw(borrowed_ptr(&mut count)),data(&mut properties));
            if read == 5 { continue; }
            if read != 0 { return false; }
            let name: Slice<U8> = utf8_bytes("VK_KHR_swapchain");
            for i in 0..cast<USize>(count) {
                let item: &VkExtensionProperties = &properties[i];
                let mut same: Bool = item.extensionName[len(name)] == 0;
                for j in 0..len(name) {
                    if item.extensionName[j] != name[j] { same = false; break; }
                }
                if same { return true; }
            }
            return false;
        }
        return false;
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

    fn ak_vk_batch_wave_supported(size: U32, stages: U32, operations: U32) -> Bool {
        return size >= 2 && size <= 64 && U32(64) % size == 0 && (stages & 32) != 0 && (operations & 29) == 29;
    }

    unsafe fn ak_vk_pick_adapter(api: &AkVkApi, device: &mut AkVkDevice, frame: VkExtent2D, max_texture: U32,
        lights_size: U64, query: AkVkSurfaceQuery) -> AkVkStatus {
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
                if (ak_vk_format_features(api,physical,37) & U32(0x1001)) != U32(0x1001) ||
                    limits.maxColorAttachments < 3 || limits.maxImageDimension2D < 2048 || limits.maxFramebufferWidth < 2048 ||
                    limits.maxFramebufferHeight < 2048 || limits.maxViewportDimensions[0] < 2048 ||
                    limits.maxViewportDimensions[1] < 2048 || cast<U64>(limits.maxStorageBufferRange) < lights_size ||
                    (ak_vk_format_features(api,physical,97) & U32(0x181)) != U32(0x181) { continue; }
            }
            let queues: AkVkQueues = ak_vk_queues_for(api,physical,query,lights_size != 0);
            if queues.graphics == U32(4294967295) || queues.present == U32(4294967295) { continue; }
            if query.surface != ak_vk_null() && !ak_vk_has_swapchain(physical,query.device_extensions) { continue; }
            let depth: U32 = ak_vk_depth_format(api,physical,lights_size != 0);
            if depth == 0 { continue; }
            let mut score: U32 = 1;
            if properties.deviceType == 2 { score = 4; }
            else if properties.deviceType == 1 { score = 3; }
            else if properties.deviceType == 3 { score = 2; }
            let mut rays: VkAccelerationLimits = zero<VkAccelerationLimits>();
            if device.rt.requested != 0 { rays = ak_ray_support(&device.rt,api,physical,&properties); }
            // A software ICD with ray queries must not outrank a physical raster adapter.
            if rays.alignment != 0 && properties.deviceType != 4 { score = score+8; }
            if score > device.adapter.score {
                device.rt.enabled = rays.alignment != 0;
                device.rt.limits = rays;
                device.adapter = AkVkAdapter(properties.deviceType,properties.vendorID,properties.deviceID,properties.driverVersion,0,
                    physical,queues.graphics,queues.present,depth,limits.maxStorageBufferRange,score,
                    queues.timestamp_bits,limits.timestampPeriod,limits.maxDrawIndirectCount,limits.maxImageDimension2D,false,false,false,zero<RawFnPtr>(),zero<RawFnPtr>());
            }
        }
        if device.adapter.score == 0 { return AkVkStatus(-1001,"Vulkan graphics queue and attachment formats"); }
        call_trusted(vkGetPhysicalDeviceMemoryProperties,api.getPhysicalDeviceMemoryProperties,
            device.adapter.physical,as_raw(borrowed_ptr(&mut device.memory)));
        return ak_vk_ok();
    }

    // The FFX backend emits debug labels when the loader exposes their addresses (including via validation layers).
    unsafe fn ak_vk_debug_utils(proc_: RawFnPtr) -> Bool {
        if proc_ == zero<RawFnPtr>() { return false; }
        let mut count: U32 = 0;
        if call_trusted(vkEnumerateInstanceExtensionProperties,proc_,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>()) != 0 || count == 0 || count > 4096 { return false; }
        let mut items: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(cast<USize>(count));
        if call_trusted(vkEnumerateInstanceExtensionProperties,proc_,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),data(&mut items)) != 0 { return false; }
        for i in 0..cast<USize>(count) { if ak_ray_extension(&items[i],"VK_EXT_debug_utils") { return true; } }
        return false;
    }

    unsafe fn ak_vk_instance_open(api: &AkVkApi, device: &mut AkVkDevice, extensions: Slice<Ptr<U8>>) -> AkVkStatus {
        let name: Slice<U8> = utf8_bytes("AKENGINE\0");
        let mut app: VkApplicationInfo = zero<VkApplicationInfo>();
        app.sType = 0;
        app.pApplicationName = data(name);
        app.pEngineName = data(name);
        app.apiVersion = U32(0x00400000);
        if device.rt.capable { app.apiVersion = U32(0x00402000); }

        let mut instance: VkInstanceCreateInfo = zero<VkInstanceCreateInfo>();
        instance.sType = 1;
        instance.pApplicationInfo = as_raw(borrowed_ptr(&app));
        instance.enabledExtensionCount = cast<U32>(len(extensions));
        let mut names: Buffer<Ptr<U8>> = buffer<Ptr<U8>>(0);
        if device.rt.capable && ak_vk_debug_utils(device.rt.instance_extensions) {
            for i in 0..len(extensions) { push(&mut names,extensions[i]); }
            push(&mut names,data(utf8_bytes("VK_EXT_debug_utils\0")));
            instance.enabledExtensionCount = cast<U32>(len(&names));
            instance.ppEnabledExtensionNames = data(&mut names);
        } else if len(extensions) != 0 { instance.ppEnabledExtensionNames = data(extensions); }
        let result: I32 = call_trusted(vkCreateInstance,api.createInstance,as_raw(borrowed_ptr(&instance)),
            null<U8>(),as_raw(borrowed_ptr(&mut device.instance)));
        return AkVkStatus(result,"vkCreateInstance");
    }

    // FSR 3.1 uses 256-thread SPD groups, subgroup quads, extended UAV formats and untyped writes.
    // AMD's Vulkan backend picks its shader permutations from the physical device's advertised features.
    unsafe fn ak_vk_fsr_features(api: &AkVkApi, rt: &AkRayApi, physical: OpaqueHandle,
        storage: &mut VkStorage16Features, half_: &mut VkFloat16Features, wave: &mut VkSubgroupControlFeatures, dedicated: &mut Bool) -> Bool {
        if !rt.capable { return false; }
        let mut base: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
        call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,physical,as_raw(borrowed_ptr(&mut base)));
        if base.apiVersion < 0x402000 || base.limits.maxComputeWorkGroupInvocations < 256 ||
            base.limits.maxComputeWorkGroupSize[0] < 256 || base.limits.maxPerStageDescriptorStorageImages < 8 { return false; }
        let mut subgroup: VkSubgroupProperties = VkSubgroupProperties(1000094000,null<U8>(),0,0,0,0);
        let mut properties: VkProperties2 = VkProperties2(1000059001,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut subgroup)))),base);
        call_trusted(vkGetPhysicalDeviceProperties2,rt.properties,physical,as_raw(borrowed_ptr(&mut properties)));
        if (subgroup.stages & 32) == 0 || (subgroup.operations & 128) == 0 { return false; }
        let formats: Array<U32,8> = array<Array<U32,8>>(9,37,76,83,97,98,100,109);
        for i in 0..8 {
            let mut required: U32 = 3;
            if formats[i] == 98 { required = 7; }
            if (ak_vk_format_features(api,physical,formats[i]) & required) != required { return false; }
        }
        let mut count: U32 = 0;
        if call_trusted(vkEnumerateDeviceExtensionProperties,rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>()) != 0 || count == 0 || count > 4096 { return false; }
        let mut items: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(cast<USize>(count));
        if call_trusted(vkEnumerateDeviceExtensionProperties,rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),data(&mut items)) != 0 { return false; }
        let mut half_path: Bool = false;
        let mut requirements: Bool = false;
        for i in 0..cast<USize>(count) {
            if ak_ray_extension(&items[i],"VK_KHR_get_memory_requirements2") { requirements = true; }
            if ak_ray_extension(&items[i],"VK_KHR_dedicated_allocation") { *dedicated = true; }
            if ak_ray_extension(&items[i],"VK_EXT_subgroup_size_control") { half_.next = handle_ptr<U8>(handle(as_raw(borrowed_ptr(wave)))); }
            if ak_ray_extension(&items[i],"VK_KHR_shader_float16_int8") { half_path = true; }
        }
        // SDK 1.1.4 calls vkGetBufferMemoryRequirements2KHR by name, even with Vulkan 1.2.
        if *dedicated && !requirements { return false; }
        storage.next = handle_ptr<U8>(handle(as_raw(borrowed_ptr(half_))));
        let mut features: VkFeatures2 = VkFeatures2(1000059000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(storage)))),zero<Array<U32,55>>());
        call_trusted(vkGetPhysicalDeviceFeatures2,rt.features,physical,as_raw(borrowed_ptr(&mut features)));
        if half_path && half_.float16 != 0 && (storage.buffer16 == 0 || features.features[41] == 0) { return false; }
        storage.uniform16 = 0; storage.push16 = 0; storage.io16 = 0; half_.int8 = 0; wave.full = 0;
        if wave.control == 0 { half_.next = null<U8>(); }
        return true;
    }

    // The visibility variant and counted draws are independent of RT/FSR.
    // Keep the original shader and fixed MDI for older loaders and devices.
    unsafe fn ak_vk_visibility_support(api: &AkVkApi, device: &mut AkVkDevice) -> Bool {
        if !device.rt.capable { return false; }
        let physical: OpaqueHandle = device.adapter.physical;
        let mut base: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
        call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,physical,as_raw(borrowed_ptr(&mut base)));
        if base.apiVersion < 0x401000 { return false; }
        let mut subgroup: VkSubgroupProperties = VkSubgroupProperties(1000094000,null<U8>(),0,0,0,0);
        let mut properties: VkProperties2 = VkProperties2(1000059001,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut subgroup)))),base);
        call_trusted(vkGetPhysicalDeviceProperties2,device.rt.properties,physical,as_raw(borrowed_ptr(&mut properties)));
        // Compute, basic, arithmetic, ballot. The shader handles partially populated waves.
        if (subgroup.stages & 32) == 0 || (subgroup.operations & 13) != 13 ||
            subgroup.size < 4 || subgroup.size > 64 { return false; }
        device.adapter.subgroups = true;
        if ak_vk_batch_wave_supported(subgroup.size,subgroup.stages,subgroup.operations) {
            device.adapter.wave_size = subgroup.size;
        }
        if device.adapter.indirect_limit <= 1 { return false; }
        let mut count: U32 = 0;
        if call_trusted(vkEnumerateDeviceExtensionProperties,device.rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>()) != 0 || count == 0 || count > 4096 { return false; }
        let mut items: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(cast<USize>(count));
        if call_trusted(vkEnumerateDeviceExtensionProperties,device.rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),data(&mut items)) != 0 { return false; }
        for i in 0..cast<USize>(count) {
            if ak_ray_extension(&items[i],"VK_KHR_draw_indirect_count") { return true; }
        }
        return false;
    }

    record VkMeshFeatures repr(C) {
        sType: U32; next: Ptr<U8>; task: U32; mesh: U32; multiview: U32; shading_rate: U32; queries: U32;
    }
    record VkDrawParametersFeatures repr(C) { sType: U32; next: Ptr<U8>; draw_id: U32; }
    record VkMeshLimits repr(C) {
        sType: U32; next: Ptr<U8>; task: Array<U32,11>;
        total: U32; groups: Array<U32,3>; invocations: U32; local_: Array<U32,3>;
        shared_: U32; shared_payload: U32; output: U32; output_payload: U32; components: U32;
        vertices: U32; triangles: U32; other: Array<U32,10>;
    }

    // One dispatch per meadow run. X spans at most 2048 meshlets and Y
    // spans up to 2048 visible instances. No task shader or subgroup size required.
    unsafe fn ak_vk_mesh_supported(device: &AkVkDevice) -> Bool {
        if !device.rt.capable || device.adapter.indirect_limit < 128 { return false; }
        let physical: OpaqueHandle = device.adapter.physical;
        let mut count: U32 = 0;
        if call_trusted(vkEnumerateDeviceExtensionProperties,device.rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),null<VkExtensionProperties>()) != 0 || count == 0 || count > 4096 { return false; }
        let mut items: Buffer<VkExtensionProperties> = buffer<VkExtensionProperties>(cast<USize>(count));
        if call_trusted(vkEnumerateDeviceExtensionProperties,device.rt.extensions,physical,null<U8>(),
            as_raw(borrowed_ptr(&mut count)),data(&mut items)) != 0 { return false; }
        let mut available: Bool = false;
        for i in 0..cast<USize>(count) {
            if ak_ray_extension(&items[i],"VK_EXT_mesh_shader") { available = true; break; }
        }
        if !available { return false; }
        let mut limits: VkMeshLimits = zero<VkMeshLimits>();
        limits.sType = 1000328001;
        let mut props: VkProperties2 = VkProperties2(1000059001,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut limits)))),
            zero<VkPhysicalDeviceProperties>());
        call_trusted(vkGetPhysicalDeviceProperties2,device.rt.properties,physical,as_raw(borrowed_ptr(&mut props)));
        if props.properties.apiVersion < 0x402000 || limits.groups[0] < 2048 || limits.groups[1] < 2048 ||
            limits.total < 4194304 || limits.invocations < 32 || limits.local_[0] < 32 ||
            limits.vertices < 32 || limits.triangles < 32 || limits.components < 32 || limits.output < 8192 { return false; }
        let mut draw: VkDrawParametersFeatures = VkDrawParametersFeatures(1000063000,null<U8>(),0);
        let mut mesh: VkMeshFeatures = VkMeshFeatures(1000328000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut draw)))),0,0,0,0,0);
        let mut features: VkFeatures2 = VkFeatures2(1000059000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mut mesh)))),zero<Array<U32,55>>());
        call_trusted(vkGetPhysicalDeviceFeatures2,device.rt.features,physical,as_raw(borrowed_ptr(&mut features)));
        return mesh.mesh != 0 && draw.draw_id != 0;
    }

    unsafe fn ak_vk_logical_open(api: &AkVkApi, device: &mut AkVkDevice, frame: VkExtent2D, max_texture: U32,
        lights_size: U64, query: AkVkSurfaceQuery) -> AkVkStatus {
        let selected: AkVkStatus = ak_vk_pick_adapter(api,device,frame,max_texture,lights_size,query);
        if selected.result != 0 { return selected; }
        let priority: F32 = 1.0;
        let queues: Array<VkDeviceQueueCreateInfo,2> = array<Array<VkDeviceQueueCreateInfo,2>>(
            VkDeviceQueueCreateInfo(2,null<U8>(),0,device.adapter.queue_family,1,as_raw(borrowed_ptr(&priority))),
            VkDeviceQueueCreateInfo(2,null<U8>(),0,device.adapter.present_family,1,as_raw(borrowed_ptr(&priority))));
        let mut names: Array<Ptr<U8>,9> = zero<Array<Ptr<U8>,9>>();
        let query_: VkRayQueryFeatures = VkRayQueryFeatures(1000348013,null<U8>(),1);
        let accel: VkAccelerationFeatures = VkAccelerationFeatures(1000150013,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&query_)))),1,0,0,0,0);
        let addr: VkAddressFeatures = VkAddressFeatures(1000257000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&accel)))),1,0,0);
        let mut logical: VkDeviceCreateInfo = zero<VkDeviceCreateInfo>();
        // VkPhysicalDeviceFeatures has 55 VkBool32 members. Request
        // multiDrawIndirect (9) and drawIndirectFirstInstance (10) as a pair.
        let mut supported: Array<U32,55> = zero<Array<U32,55>>();
        let mut enabled: Array<U32,55> = zero<Array<U32,55>>();
        call_trusted(vkGetPhysicalDeviceFeatures,api.getPhysicalDeviceFeatures,device.adapter.physical,
            as_raw(borrowed_ptr(&mut supported[0])));
        if supported[9] != 0 && supported[10] != 0 && device.adapter.indirect_limit > 1 {
            enabled[9] = 1; enabled[10] = 1;
            logical.pEnabledFeatures = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&enabled[0]))));
        } else { device.adapter.indirect_limit = 1; }
        // Fragment feedback is optional. Devices without fragment stores
        // continue to use conventional images and the original shader set.
        if supported[22] != 0 && (ak_vk_format_features(api,device.adapter.physical,138) & U32(0x1001)) == U32(0x1001) {
            enabled[22] = 1;
            device.adapter.bc3 = true;
            logical.pEnabledFeatures = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&enabled[0]))));
        }
        if supported[26] != 0 {
            enabled[26] = 1;
            device.adapter.feedback = true;
            logical.pEnabledFeatures = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&enabled[0]))));
        }
        logical.sType = 3;
        logical.queueCreateInfoCount = 1;
        if device.adapter.queue_family != device.adapter.present_family { logical.queueCreateInfoCount = 2; }
        logical.pQueueCreateInfos = data(&queues);
        if device.rt.enabled {
            names[0] = data(utf8_bytes("VK_KHR_deferred_host_operations\0"));
            names[1] = data(utf8_bytes("VK_KHR_acceleration_structure\0"));
            names[2] = data(utf8_bytes("VK_KHR_ray_query\0"));
            logical.enabledExtensionCount = 3;
            logical.pNext = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&addr))));
        } else if device.rt.requested != 0 {
            os_console(utf8_bytes("AKENGINE: Vulkan 1.2 ray queries unavailable, using raster lighting\n"),true);
        }
        if query.surface != ak_vk_null() {
            names[cast<USize>(logical.enabledExtensionCount)] = data(utf8_bytes("VK_KHR_swapchain\0"));
            logical.enabledExtensionCount = logical.enabledExtensionCount+1;
        }
        let mut counted: Bool = lights_size != 0 && ak_vk_visibility_support(api,device);
        if counted {
            names[cast<USize>(logical.enabledExtensionCount)] = data(utf8_bytes("VK_KHR_draw_indirect_count\0"));
            logical.enabledExtensionCount = logical.enabledExtensionCount+1;
        }
        // Chain optional FSR features ahead of the existing ray-query chain, preserving a clean fallback.
        let original: VkDeviceCreateInfo = logical;
        let mut storage: VkStorage16Features = VkStorage16Features(1000083000,null<U8>(),0,0,0,0);
        let mut half_: VkFloat16Features = VkFloat16Features(1000082000,null<U8>(),0,0);
        let mut wave: VkSubgroupControlFeatures = VkSubgroupControlFeatures(1000225002,null<U8>(),0,0);
        let mut dedicated: Bool = false;
        device.fsr = lights_size != 0 && supported[29] != 0 && supported[32] != 0 &&
            ak_vk_fsr_features(api,&device.rt,device.adapter.physical,&mut storage,&mut half_,&mut wave,&mut dedicated);
        if device.fsr && os_path_separator(U8(92)) {
            // The signed 1.1.4 DLL rejects host-visible heaps for device-local image allocations.
            device.fsr = false;
            for i in 0..cast<USize>(device.memory.memoryTypeCount) {
                if (device.memory.memoryTypes[i].propertyFlags & 3) == 1 { device.fsr = true; break; }
            }
        }
        if device.fsr {
            enabled[29] = 1; enabled[32] = 1; enabled[41] = supported[41];
            logical.pEnabledFeatures = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&enabled[0]))));
            if dedicated {
                names[cast<USize>(logical.enabledExtensionCount)] = data(utf8_bytes("VK_KHR_get_memory_requirements2\0"));
                names[cast<USize>(logical.enabledExtensionCount)+1] = data(utf8_bytes("VK_KHR_dedicated_allocation\0"));
                logical.enabledExtensionCount = logical.enabledExtensionCount+2;
            }
            if wave.control != 0 {
                names[cast<USize>(logical.enabledExtensionCount)] = data(utf8_bytes("VK_EXT_subgroup_size_control\0"));
                logical.enabledExtensionCount = logical.enabledExtensionCount+1;
                wave.next = original.pNext;
            } else { half_.next = original.pNext; }
            logical.pNext = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&storage))));
        }
        let before_mesh: VkDeviceCreateInfo = logical;
        let mut mesh_enabled: Bool = lights_size != 0 && ak_vk_mesh_supported(&*device);
        let draw: VkDrawParametersFeatures = VkDrawParametersFeatures(1000063000,logical.pNext,1);
        let mesh: VkMeshFeatures = VkMeshFeatures(1000328000,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&draw)))),0,1,0,0,0);
        if mesh_enabled {
            names[cast<USize>(logical.enabledExtensionCount)] = data(utf8_bytes("VK_EXT_mesh_shader\0"));
            logical.enabledExtensionCount = logical.enabledExtensionCount+1;
            logical.pNext = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&mesh))));
        }
        if logical.enabledExtensionCount != 0 { logical.ppEnabledExtensionNames = data(&names); }
        let mut created: I32 = call_trusted(vkCreateDevice,api.createDevice,device.adapter.physical,
            as_raw(borrowed_ptr(&logical)),null<U8>(),as_raw(borrowed_ptr(&mut device.logical)));
        if created != 0 && mesh_enabled {
            mesh_enabled = false;
            logical = before_mesh;
            if logical.enabledExtensionCount != 0 { logical.ppEnabledExtensionNames = data(&names); }
            os_console(utf8_bytes("AKENGINE: mesh feature chain rejected, retrying indexed grass\n"),true);
            created = call_trusted(vkCreateDevice,api.createDevice,device.adapter.physical,
                as_raw(borrowed_ptr(&logical)),null<U8>(),as_raw(borrowed_ptr(&mut device.logical)));
        }
        if created != 0 && device.fsr {
            device.fsr = false; enabled[29] = 0; enabled[32] = 0; enabled[41] = 0;
            logical = original;
            if logical.enabledExtensionCount != 0 { logical.ppEnabledExtensionNames = data(&names); }
            created = call_trusted(vkCreateDevice,api.createDevice,device.adapter.physical,
                as_raw(borrowed_ptr(&logical)),null<U8>(),as_raw(borrowed_ptr(&mut device.logical)));
        }
        if created != 0 && counted {
            counted = false;
            logical.enabledExtensionCount = logical.enabledExtensionCount-1;
            created = call_trusted(vkCreateDevice,api.createDevice,device.adapter.physical,
                as_raw(borrowed_ptr(&logical)),null<U8>(),as_raw(borrowed_ptr(&mut device.logical)));
        }
        if created != 0 { return AkVkStatus(created,"vkCreateDevice"); }
        if mesh_enabled {
            device.adapter.mesh_draw = call_trusted(vkGetDeviceProcAddr,device.rt.get,device.logical,
                data(utf8_bytes("vkCmdDrawMeshTasksIndirectEXT\0")));
        }
        if counted {
            device.adapter.draw_count = call_trusted(vkGetDeviceProcAddr,device.rt.get,device.logical,
                data(utf8_bytes("vkCmdDrawIndexedIndirectCountKHR\0")));
        }
        if device.rt.enabled && !ak_ray_load(&mut device.rt,device.logical) { return AkVkStatus(-1004,"Vulkan ray query entry points"); }
        call_trusted(vkGetDeviceQueue,api.getDeviceQueue,device.logical,device.adapter.queue_family,0,
            as_raw(borrowed_ptr(&mut device.queue)));
        ak_vk_cache_open(api,device.logical,device.adapter.physical,&mut device.cache);
        device.present = device.queue;
        if device.adapter.present_family != device.adapter.queue_family {
            call_trusted(vkGetDeviceQueue,api.getDeviceQueue,device.logical,device.adapter.present_family,0,
                as_raw(borrowed_ptr(&mut device.present)));
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_device_open(api: &AkVkApi, device: &mut AkVkDevice, frame: VkExtent2D, max_texture: U32,
        lights_size: U64) -> AkVkStatus {
        let names: Array<Ptr<U8>,1> = zero<Array<Ptr<U8>,1>>();
        let instance: AkVkStatus = ak_vk_instance_open(api,device,slice(&names,0,0));
        if instance.result != 0 { return instance; }
        return ak_vk_logical_open(api,device,frame,max_texture,lights_size,zero<AkVkSurfaceQuery>());
    }
}
