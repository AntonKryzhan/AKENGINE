module ak.vk_memory
import ak.vk_device

native {
    record AkVkMemory repr(C) {
        logical: OpaqueHandle; buffer_: OpaqueHandle; image: OpaqueHandle; view: OpaqueHandle; memory: OpaqueHandle;
        coherent: Bool; bytes: U64; flags: U32; bc3: Bool; borrowed: Bool;
        drop_buffer: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_image: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        drop_view: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
        free_memory: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    record AkVkMapping repr(C) {
        logical: OpaqueHandle; memory: OpaqueHandle; address_: OpaqueHandle;
        unmap: FnPtr<OpaqueHandle,OpaqueHandle,Unit>;
    }

    unsafe fn ak_vk_memory_destroy(resource_: &mut AkVkMemory) -> Unit guarantees(NoUnwind) {
        if resource_.borrowed { return; }
        if resource_.view != ak_vk_null() {
            call_trusted(vkDestroyImageView,resource_.drop_view,resource_.logical,resource_.view,null<U8>());
        }
        if resource_.image != ak_vk_null() {
            call_trusted(vkDestroyImage,resource_.drop_image,resource_.logical,resource_.image,null<U8>());
        }
        if resource_.buffer_ != ak_vk_null() {
            call_trusted(vkDestroyBuffer,resource_.drop_buffer,resource_.logical,resource_.buffer_,null<U8>());
        }
        if resource_.memory != ak_vk_null() {
            call_trusted(vkFreeMemory,resource_.free_memory,resource_.logical,resource_.memory,null<U8>());
        }
    }

    unsafe fn ak_vk_memory_owner(api: &AkVkApi, device: &AkVkDevice) -> Resource<AkVkMemory,ak_vk_memory_destroy> {
        return resource(AkVkMemory(device.logical,ak_vk_null(),ak_vk_null(),ak_vk_null(),ak_vk_null(),false,0,0,device.adapter.bc3,false,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyBuffer),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyImage),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyImageView),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.freeMemory)));
    }

    fn ak_vk_memory_type(device: &AkVkDevice, bits: U32, required: U32, preferred: U32) -> U32 {
        return ak_vk_memory_slot(&device.memory,bits,required,preferred);
    }

    fn ak_vk_memory_slot(memory: &VkPhysicalDeviceMemoryProperties, bits: U32, required: U32, preferred: U32) -> U32 {
        let mut fallback: U32 = 32;
        let mut best: U32 = 0;
        for i in 0..cast<USize>(memory.memoryTypeCount) {
            let flags: U32 = memory.memoryTypes[i].propertyFlags;
            if (bits & (U32(1) << cast<U32>(i))) == 0 || (flags & required) != required || (flags & 48) != 0 { continue; }
            // Readback prefers HOST_CACHED (8) even if it requires invalidation.
            // HOST_COHERENT (4) alone can be uncached or write-combined on a discrete GPU.
            let score: U32 = flags & preferred;
            if score == preferred { return cast<U32>(i); }
            if fallback == 32 || score > best { fallback = cast<U32>(i); best = score; }
        }
        return fallback;
    }

    unsafe fn ak_vk_allocate(api: &AkVkApi, device: &AkVkDevice, resource_: &mut AkVkMemory,
        details: VkMemoryRequirements, required: U32, preferred: U32) -> AkVkStatus {
        return ak_vk_allocate_flags(api,device,resource_,details,required,preferred,false);
    }

    unsafe fn ak_vk_allocate_flags(api: &AkVkApi, device: &AkVkDevice, resource_: &mut AkVkMemory,
        details: VkMemoryRequirements, required: U32, preferred: U32, address_: Bool) -> AkVkStatus {
        let slot: U32 = ak_vk_memory_type(device,details.memoryTypeBits,required,preferred);
        if slot == 32 { return AkVkStatus(-1002,"Vulkan memory type"); }
        let mut info: VkMemoryAllocateInfo = VkMemoryAllocateInfo(5,null<U8>(),details.size,slot);
        let flags: VkMemoryAllocateFlagsInfo = VkMemoryAllocateFlagsInfo(1000060000,null<U8>(),2,0);
        if address_ { info.pNext = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&flags)))); }
        let status: I32 = call_trusted(vkAllocateMemory,api.allocateMemory,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut resource_.memory)));
        // A failed Vulkan create/allocate may modify the output handle.
        // Keep destructors restricted to successfully acquired objects.
        if status != 0 { resource_.memory = ak_vk_null(); return AkVkStatus(status,"vkAllocateMemory"); }
        resource_.bytes = details.size;
        resource_.flags = device.memory.memoryTypes[cast<USize>(slot)].propertyFlags;
        resource_.coherent = (resource_.flags & 4) != 0;
        return ak_vk_ok();
    }

    fn ak_vk_host_preference(usage: U32) -> U32 {
        if usage == 2 { return 12; } // TRANSFER_DST only: readback
        return 4;
    }

    unsafe fn ak_vk_buffer(api: &AkVkApi, device: &AkVkDevice, resource_: &mut AkVkMemory,
        bytes: U64, usage: U32, host: Bool) -> AkVkStatus {
        let mut info: VkBufferCreateInfo = zero<VkBufferCreateInfo>();
        info.sType = 12;
        info.size = bytes;
        info.usage = usage;
        let result: I32 = call_trusted(vkCreateBuffer,api.createBuffer,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut resource_.buffer_)));
        if result != 0 { resource_.buffer_ = ak_vk_null(); return AkVkStatus(result,"vkCreateBuffer"); }
        let mut requirements: VkMemoryRequirements = zero<VkMemoryRequirements>();
        call_trusted(vkGetBufferMemoryRequirements,api.getBufferMemoryRequirements,device.logical,
            resource_.buffer_,as_raw(borrowed_ptr(&mut requirements)));
        let mut required: U32 = 0;
        let mut preferred: U32 = 1;
        if host { required = 2; preferred = ak_vk_host_preference(usage); }
        let allocated: AkVkStatus = ak_vk_allocate_flags(api,device,resource_,requirements,required,preferred,(usage & 0x20000) != 0);
        if allocated.result != 0 { return allocated; }
        let bound: I32 = call_trusted(vkBindBufferMemory,api.bindBufferMemory,device.logical,resource_.buffer_,resource_.memory,0);
        return AkVkStatus(bound,"vkBindBufferMemory");
    }

    unsafe fn ak_vk_image(api: &AkVkApi, device: &AkVkDevice, resource_: &mut AkVkMemory,
        extent: VkExtent3D, format: U32, levels: U32, usage: U32, aspect: U32) -> AkVkStatus {
        let mut info: VkImageCreateInfo = zero<VkImageCreateInfo>();
        info.sType = 14;
        info.imageType = 1;
        info.format = format;
        info.extent = extent;
        info.mipLevels = levels;
        info.arrayLayers = 1;
        info.samples = 1;
        info.usage = usage;
        let result: I32 = call_trusted(vkCreateImage,api.createImage,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut resource_.image)));
        if result != 0 { resource_.image = ak_vk_null(); return AkVkStatus(result,"vkCreateImage"); }
        let mut requirements: VkMemoryRequirements = zero<VkMemoryRequirements>();
        call_trusted(vkGetImageMemoryRequirements,api.getImageMemoryRequirements,device.logical,
            resource_.image,as_raw(borrowed_ptr(&mut requirements)));
        let allocated: AkVkStatus = ak_vk_allocate(api,device,resource_,requirements,0,1);
        if allocated.result != 0 { return allocated; }
        let bound: I32 = call_trusted(vkBindImageMemory,api.bindImageMemory,device.logical,resource_.image,resource_.memory,0);
        if bound != 0 { return AkVkStatus(bound,"vkBindImageMemory"); }

        let mut view: VkImageViewCreateInfo = zero<VkImageViewCreateInfo>();
        view.sType = 15;
        view.image = resource_.image;
        view.viewType = 1;
        view.format = format;
        view.subresourceRange = VkImageSubresourceRange(aspect,0,levels,0,1);
        let created: I32 = call_trusted(vkCreateImageView,api.createImageView,device.logical,as_raw(borrowed_ptr(&view)),
            null<U8>(),as_raw(borrowed_ptr(&mut resource_.view)));
        if created != 0 { resource_.view = ak_vk_null(); }
        return AkVkStatus(created,"vkCreateImageView");
    }

    unsafe fn ak_vk_stage_words(dst: &mut ForeignBuffer<U32>, offset: USize, src: Slice<U32>) -> Unit {
        let mut packet: MutSlice<U32> = mut_slice(dst,offset,len(src));
        let blocks: USize = len(src)/16;
        for i in 0..blocks {
            let v: Simd<U32,16> = simd_load(&src,i*16);
            simd_store(&mut packet,i*16,v);
        }
        for i in (blocks*16)..len(src) { packet[i] = src[i]; }
    }

    unsafe fn ak_vk_unmap(mapping: &mut AkVkMapping) -> Unit guarantees(NoUnwind) {
        if mapping.address_ != ak_vk_null() {
            call_trusted(vkUnmapMemory,mapping.unmap,mapping.logical,mapping.memory);
        }
    }

    unsafe fn ak_vk_mapping(api: &AkVkApi, logical: OpaqueHandle, memory: OpaqueHandle) -> AkVkMapping {
        return AkVkMapping(logical,memory,ak_vk_null(),
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Unit>>(api.unmapMemory));
    }

    unsafe fn ak_vk_map_owner(api: &AkVkApi, resource_: &AkVkMemory) -> Resource<AkVkMapping,ak_vk_unmap> {
        return resource(ak_vk_mapping(api,resource_.logical,resource_.memory));
    }

    unsafe fn ak_vk_map(api: &AkVkApi, mapping: &mut AkVkMapping) -> AkVkStatus {
        let status: I32 = call_trusted(vkMapMemory,api.mapMemory,mapping.logical,mapping.memory,0,
            U64(18446744073709551615),0,as_raw(borrowed_ptr(&mut mapping.address_)));
        if status != 0 { mapping.address_ = ak_vk_null(); }
        return AkVkStatus(status,"vkMapMemory");
    }

    unsafe fn ak_vk_mapped_sync(api: &AkVkApi, resource_: &AkVkMemory, readback: Bool) -> AkVkStatus {
        if resource_.coherent { return ak_vk_ok(); }
        let range: VkMappedMemoryRange = VkMappedMemoryRange(6,null<U8>(),resource_.memory,0,U64(18446744073709551615));
        if readback {
            let status: I32 = call_trusted(vkInvalidateMappedMemoryRanges,api.invalidateMappedMemoryRanges,
                resource_.logical,1,as_raw(borrowed_ptr(&range)));
            return AkVkStatus(status,"vkInvalidateMappedMemoryRanges");
        }
        let status: I32 = call_trusted(vkFlushMappedMemoryRanges,api.flushMappedMemoryRanges,resource_.logical,1,
            as_raw(borrowed_ptr(&range)));
        return AkVkStatus(status,"vkFlushMappedMemoryRanges");
    }

    // One arena per fence-backed frame slot. Replacing the allocation is only
    // legal after its queue submission completes, even if the scene was discarded.
    record AkVkUploadArena repr(C) {
        mapping: AkVkMapping; atom: U64; used: U64; spare: USize;
        regions: Buffer<VkBufferImageCopy>;
        wait: FnPtr<OpaqueHandle,U32,Ptr<OpaqueHandle>,U32,U64,I32>;
    }

    unsafe fn ak_vk_upload_arena(api: &AkVkApi, logical: OpaqueHandle) -> AkVkUploadArena {
        return AkVkUploadArena(ak_vk_mapping(api,logical,ak_vk_null()),1,0,0,buffer<VkBufferImageCopy>(0),
            fn_ptr_cast<FnPtr<OpaqueHandle,U32,Ptr<OpaqueHandle>,U32,U64,I32>>(api.waitForFences));
    }

    fn ak_vk_stage_target(capacity: U64, bytes: U64, spare: &mut USize) -> U64 {
        // Release large first-load slabs only after a sustained smaller working set.
        if capacity >= 8388608 && bytes <= capacity/4 {
            *spare = *spare+1;
            if *spare < 16 { return capacity; }
        } else {
            *spare = 0;
            if bytes <= capacity { return capacity; }
        }
        *spare = 0;
        if bytes == 0 || bytes > U64(18446744073709551615)-4259840 { return bytes; }
        let mut slack: U64 = bytes/4;
        if slack > 4194304 { slack = 4194304; }
        return ((bytes+slack+65535)/65536)*65536;
    }

    unsafe fn ak_vk_stage_reserve(api: &AkVkApi, device: &AkVkDevice, arena: &mut AkVkUploadArena,
        owner: &mut Resource<AkVkMemory,ak_vk_memory_destroy>, capacity: &mut U64,
        bytes: U64, usage: U32, pending: Bool) -> AkVkStatus {
        if pending { return AkVkStatus(-1006,"Vulkan staging still in flight"); }
        let target: U64 = ak_vk_stage_target(*capacity,bytes,&mut arena.spare);
        if target == *capacity { arena.used = bytes; return ak_vk_ok(); }
        let mut desired: U64 = target;
        for attempt in 0..2 {
            let mut replacement: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let mut mapping: AkVkMapping = ak_vk_mapping(api,device.logical,ak_vk_null());
            let mut atom: U64 = 1;
            if desired != 0 {
                let mut status: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut replacement),desired,usage,true);
                if status.result == 0 {
                    mapping.memory = resource_get(&replacement).memory;
                    status = ak_vk_map(api,&mut mapping);
                }
                if status.result != 0 {
                    if status.result != -1 && status.result != -2 && status.result != -5 { return status; }
                    if bytes <= *capacity { arena.used = bytes; return ak_vk_ok(); }
                    if desired == bytes { return status; }
                    desired = bytes;
                    continue;
                }
                if !resource_get(&replacement).coherent {
                    let mut properties: VkPhysicalDeviceProperties = zero<VkPhysicalDeviceProperties>();
                    call_trusted(vkGetPhysicalDeviceProperties,api.getPhysicalDeviceProperties,device.adapter.physical,
                        as_raw(borrowed_ptr(&mut properties)));
                    atom = properties.limits.nonCoherentAtomSize;
                }
            }
            ak_vk_unmap(&mut arena.mapping);
            *owner = move replacement;
            *capacity = desired;
            arena.mapping = mapping;
            arena.atom = atom;
            arena.used = bytes;
            return ak_vk_ok();
        }
        return AkVkStatus(-1002,"Vulkan staging reserve");
    }

    fn ak_vk_stage_fits(arena: &AkVkUploadArena, start: U64, bytes: U64) -> Bool {
        return arena.mapping.address_ != ak_vk_null() && start <= arena.used && bytes <= arena.used-start;
    }

    // A non-coherent interval starts at an atom boundary and may end at the
    // allocation's last byte. Rounding must not overflow near UINT64_MAX.
    fn ak_vk_stage_range(bytes: U64, atom: U64, first: U64, end: U64) -> VkMappedMemoryRange {
        let mut range: VkMappedMemoryRange = zero<VkMappedMemoryRange>();
        if first >= end || end > bytes || atom == 0 { return range; }
        range.sType = 6;
        range.offset = first-first%atom;
        let pad: U64 = (atom-end%atom)%atom;
        let mut limit: U64 = bytes;
        if pad <= bytes-end { limit = end+pad; }
        range.size = limit-range.offset;
        return range;
    }

    unsafe fn ak_vk_stage_sync(api: &AkVkApi, arena: &AkVkUploadArena, memory: &AkVkMemory,
        first: U64, end: U64, readback: Bool) -> AkVkStatus {
        if first > end || end > arena.used || arena.used > memory.bytes || memory.memory != arena.mapping.memory ||
            arena.mapping.address_ == ak_vk_null() { return AkVkStatus(-1002,"Vulkan staging range"); }
        if first == end || memory.coherent { return ak_vk_ok(); }
        let mut range: VkMappedMemoryRange = ak_vk_stage_range(memory.bytes,arena.atom,first,end);
        if range.size == 0 { return AkVkStatus(-1002,"Vulkan staging alignment"); }
        range.memory = memory.memory;
        if readback {
            let status: I32 = call_trusted(vkInvalidateMappedMemoryRanges,api.invalidateMappedMemoryRanges,
                memory.logical,1,as_raw(borrowed_ptr(&range)));
            return AkVkStatus(status,"vkInvalidateMappedMemoryRanges");
        }
        let status: I32 = call_trusted(vkFlushMappedMemoryRanges,api.flushMappedMemoryRanges,memory.logical,1,
            as_raw(borrowed_ptr(&range)));
        return AkVkStatus(status,"vkFlushMappedMemoryRanges");
    }
}
