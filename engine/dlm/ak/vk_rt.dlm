module ak.vk_rt
import ak.vk_rt_scene
import ak.vk_deferred_pipeline

native {
    record AkRayHandle repr(C) {
        logical: OpaqueHandle; item: OpaqueHandle; release: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    unsafe fn ak_ray_destroy(value: &mut AkRayHandle) -> Unit guarantees(NoUnwind) {
        call_trusted(vkDestroyAccelerationStructureKHR,value.release,value.logical,value.item,null<U8>());
    }
    record AkRayPool repr(C) {
        storage: Resource<AkVkMemory,ak_vk_memory_destroy>;
        handles: Buffer<Resource<AkRayHandle,ak_ray_destroy>>; references: Buffer<U64>;
    }

    record AkRayBuffer repr(C) { owner: Resource<AkVkMemory,ak_vk_memory_destroy>; address_: U64; capacity: U64; }
    record AkRayBuild repr(C) {
        shape: AkRayShape; bytes: U64; scratch: U64; offset: U64; mode: U32;
    }
    record AkRayFrame repr(C) {
        signature: U64; sections: Buffer<AkRaySection>; capacity: USize;
        active: Bool; valid: Bool; pool: Buffer<AkRayPool>;
        stage: AkRayBuffer; input_: AkRayBuffer; scratch: AkRayBuffer;
        builds: Buffer<AkRayBuild>; instances: USize; transforms: U64; content: U64;
        split: U64; copy: VkBufferCopy; stats: AkPerfRays;
    }

    unsafe fn ak_ray_buffer(api: &AkVkApi, device: &AkVkDevice) -> AkRayBuffer {
        return AkRayBuffer(ak_vk_memory_owner(api,device),0,0);
    }

    unsafe fn ak_ray_owner(api: &AkVkApi, device: &AkVkDevice) -> AkRayFrame {
        return AkRayFrame(0,buffer<AkRaySection>(0),0,device.rt.enabled,false,buffer<AkRayPool>(0),
            ak_ray_buffer(api,device),ak_ray_buffer(api,device),ak_ray_buffer(api,device),
            buffer<AkRayBuild>(0),0,0,0,0,zero<VkBufferCopy>(),zero<AkPerfRays>());
    }

    fn ak_ray_align(value: U64, step: U64) -> U64 { return ((value+step-1)/step)*step; }

    unsafe fn ak_ray_reserve(api: &AkVkApi, device: &AkVkDevice, dst: &mut AkRayBuffer,
        bytes: U64, usage: U32, host: Bool) -> AkVkStatus {
        if dst.capacity >= bytes { return ak_vk_ok(); }
        let mut next: AkRayBuffer = ak_ray_buffer(api,device);
        next.capacity = ak_ray_align(bytes,4096);
        let alloc: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut next.owner),next.capacity,usage,host);
        if alloc.result != 0 { return alloc; }
        if (usage & 0x20000) != 0 {
            let info: VkRtAddressInfo = VkRtAddressInfo(1000244001,null<U8>(),resource_get(&next.owner).buffer_);
            next.address_ = call_trusted(vkGetBufferDeviceAddress,device.rt.address_,device.logical,as_raw(borrowed_ptr(&info)));
            if next.address_ == 0 { return AkVkStatus(-1004,"vkGetBufferDeviceAddress"); }
        }
        *dst = move next;
        return ak_vk_ok();
    }

    fn ak_ray_geometry(shape: AkRayShape, base: U64, split: U64) -> VkRtGeometry {
        let mut g: VkRtGeometry = zero<VkRtGeometry>();
        g.sType = 1000150006;
        if shape.vertices == 0 {
            g.kind = 2;
            g.payload.sType = 1000150004;
            g.payload.vertices = base+split;
        } else {
            g.payload.sType = 1000150005;
            g.payload.format = 106;
            g.payload.vertices = base+cast<U64>(shape.vertex)*4;
            g.payload.stride = 32;
            g.payload.maximum = cast<U32>(shape.vertices-1);
            g.payload.indices = 1;
            g.payload.index_data = base+cast<U64>(shape.index)*4;
        }
        return g;
    }

    fn ak_ray_info(shape: AkRayShape) -> VkRtBuildInfo {
        let mut info: VkRtBuildInfo = zero<VkRtBuildInfo>();
        info.sType = 1000150000;
        info.count = 1;
        info.flags = 5;
        if shape.vertices != 0 {
            info.kind = 1;
            if shape.dynamic_ { info.flags = 9; }
            else { info.flags = 4; }
        }
        return info;
    }

    unsafe fn ak_ray_requirements(device: &AkVkDevice, shape: AkRayShape) -> VkRtSizes {
        let geometry: VkRtGeometry = ak_ray_geometry(shape,0,0);
        let mut info: VkRtBuildInfo = ak_ray_info(shape);
        info.geometry = as_raw(borrowed_ptr(&geometry));
        let count: U32 = cast<U32>(shape.primitives);
        let mut sizes: VkRtSizes = zero<VkRtSizes>();
        sizes.sType = 1000150020;
        call_trusted(vkGetAccelerationStructureBuildSizesKHR,device.rt.sizes,device.logical,1,
            as_raw(borrowed_ptr(&info)),as_raw(borrowed_ptr(&count)),as_raw(borrowed_ptr(&mut sizes)));
        return sizes;
    }

    unsafe fn ak_ray_allocate(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkRayFrame,
        packet: &AkRayPacket) -> AkVkStatus {
        let n: USize = len(&packet.shapes);
        let mut plan: Buffer<AkRayBuild> = buffer<AkRayBuild>(n+1);
        let mut capacity: USize = 1;
        while capacity < len(&packet.objects) { capacity = capacity*2; }
        if cast<U64>(capacity) > device.rt.limits.instances || capacity > 4294967295 { capacity = len(&packet.objects); }
        frame.capacity = capacity;
        let mut total: U64 = 0;
        let mut scratch: U64 = 0;
        let align: U64 = cast<U64>(device.rt.limits.alignment);
        for i in 0..n+1 {
            let mut shape: AkRayShape = zero<AkRayShape>();
            shape.primitives = capacity;
            if i < n { shape = packet.shapes[i]; }
            let sizes: VkRtSizes = ak_ray_requirements(device,shape);
            if i == n { shape.primitives = len(&packet.objects); }
            if sizes.storage == 0 { return AkVkStatus(-1004,"vkGetAccelerationStructureBuildSizesKHR"); }
            let mut space: U64 = sizes.build;
            if space < sizes.update_ { space = sizes.update_; }
            let mut offset: U64 = scratch;
            if i == n {
                offset = 0;
                if scratch < space { scratch = space; }
            } else { scratch = scratch+ak_ray_align(space,align); }
            plan[i] = AkRayBuild(shape,sizes.storage,offset,total,1);
            total = total+ak_ray_align(sizes.storage,256);
        }
        let temp: AkVkStatus = ak_ray_reserve(api,device,&mut frame.scratch,scratch+align,0x20020,false);
        if temp.result != 0 { return temp; }
        let mut pool: AkRayPool = AkRayPool(ak_vk_memory_owner(api,device),
            buffer<Resource<AkRayHandle,ak_ray_destroy>>(0),buffer<U64>(0));
        let reserve: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut pool.storage),total,0x120000,false);
        if reserve.result != 0 { return reserve; }
        for i in 0..n+1 {
            let mut info: VkRtCreateInfo = VkRtCreateInfo(1000150017,null<U8>(),0,resource_get(&pool.storage).buffer_,
                plan[i].offset,plan[i].bytes,0,0);
            if i < n { info.kind = 1; }
            let mut item: OpaqueHandle = ak_vk_null();
            let status: I32 = call_trusted(vkCreateAccelerationStructureKHR,device.rt.create,device.logical,
                as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut item)));
            if status != 0 { return AkVkStatus(status,"vkCreateAccelerationStructureKHR"); }
            let value: AkRayHandle = AkRayHandle(device.logical,item,
                fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(device.rt.destroy));
            push(&mut pool.handles,resource(value));
            if i < n {
                let address_: VkRtAddressInfo = VkRtAddressInfo(1000150002,null<U8>(),item);
                let reference: U64 = call_trusted(vkGetAccelerationStructureDeviceAddressKHR,device.rt.reference,
                    device.logical,as_raw(borrowed_ptr(&address_)));
                if reference == 0 { return AkVkStatus(-1004,"vkGetAccelerationStructureDeviceAddressKHR"); }
                push(&mut pool.references,reference);
            }
        }
        frame.pool = buffer<AkRayPool>(0);
        push(&mut frame.pool,move pool);
        frame.builds = move plan;
        return ak_vk_ok();
    }

    unsafe fn ak_ray_stage(api: &AkVkApi, frame: &AkRayFrame, packet: &AkRayPacket, geometry: Bool, instances: Bool) -> AkVkStatus {
        let memory: &AkVkMemory = resource_get(&frame.stage.owner);
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,memory);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let address_: OpaqueHandle = resource_get(&owner).address_;
        if geometry {
            let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address_),cast<USize>(frame.split/4));
            for i in 0..len(&packet.words) { dst[i] = packet.words[i]; }
            for i in len(&packet.words)..cast<USize>(frame.split/4) { dst[i] = 0; }
        }
        if instances && len(&packet.objects) != 0 {
            let pool: &AkRayPool = &frame.pool[0];
            let p: OpaqueHandle = handle(ptr_offset(handle_ptr<U8>(address_),cast<USize>(frame.split)));
            let mut dst: ForeignBuffer<AkRayInstance> = foreign(handle_ptr<AkRayInstance>(p),len(&packet.objects));
            for i in 0..len(&packet.objects) {
                let mut value: AkRayInstance = packet.objects[i];
                value.reference = pool.references[cast<USize>(value.reference)];
                dst[i] = value;
            }
        }
        return ak_vk_mapped_sync(api,memory,false);
    }

    unsafe fn ak_ray_bind(api: &AkVkApi, device: OpaqueHandle, set_: OpaqueHandle, frame: &AkRayFrame) -> Unit {
        let pool: &AkRayPool = &frame.pool[0];
        let top: OpaqueHandle = resource_get(&pool.handles[len(&pool.handles)-1]).item;
        let extra: VkRtWrite = VkRtWrite(1000150007,null<U8>(),1,as_raw(borrowed_ptr(&top)));
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35; write_.dstSet = set_; write_.dstBinding = 8;
        write_.descriptorType = 1000150000; write_.descriptorCount = 1;
        write_.pNext = handle_ptr<U8>(handle(as_raw(borrowed_ptr(&extra))));
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,device,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
        ak_vk_ssbo_descriptor(api,device,set_,9,resource_get(&frame.input_.owner).buffer_,frame.split);
    }

    // One fenced cache per frame slot. Layout changes reallocate the arena.
    // Motion only updates TLAS, deformation refits BLAS, shading only uploads data.
    unsafe fn ak_ray_prepare(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkRayFrame,
        set_: OpaqueHandle, batch: &AkGpuCollector, lib: &AkMeshLibrary) -> AkVkStatus {
        let mut packet: AkRayPacket = zero<AkRayPacket>();
        let key: U64 = ak_ray_signature(batch,lib);
        let mut cached: Bool = frame.valid && key != 0 && frame.signature == key;
        if cached {
            // Moving rigid instances only touch the 64-byte TLAS input stream.
            for j in 0..len(&frame.sections) {
                let part: AkRaySection = frame.sections[j];
                let group: &AkGpuBucket = &batch.buckets[part.bucket];
                for i in 0..len(&group.objects) { ak_ray_instance(&mut packet,group.objects[i],part); }
            }
            if len(&packet.objects) > frame.capacity { packet = zero<AkRayPacket>(); cached = false; }
            else {
                for j in 0..len(&frame.builds)-1 { push(&mut packet.shapes,frame.builds[j].shape); }
                packet.content = frame.content;
            }
        }
        if !cached {
            let ready: AkVkStatus = ak_ray_packet(&mut packet,batch,lib,cast<U64>(device.adapter.storage_range));
            if ready.result != 0 { return ready; }
        }
        let n: USize = len(&packet.shapes);
        let count: USize = len(&packet.objects);
        if cast<U64>(count) > device.rt.limits.instances || count > 4294967295 { return AkVkStatus(-1003,"Vulkan TLAS instance count"); }
        let mut stats: AkPerfRays = zero<AkPerfRays>();
        stats.requested = lib.policy.rays; stats.blas = n; stats.instances = count;
        let mut split: U64 = frame.split;
        if cached { stats.mode = frame.stats.mode; }
        else { stats.mode = packet.words[0]; split = ak_ray_align(cast<U64>(len(&packet.words))*4,16); }
        let bytes: U64 = split+cast<U64>(count)*64;
        let mut reset: Bool = !frame.valid || count > frame.capacity || len(&frame.builds) != n+1;
        for i in 0..n {
            let shape: AkRayShape = packet.shapes[i];
            if cast<U64>(shape.primitives) > device.rt.limits.primitives { return AkVkStatus(-1003,"Vulkan BLAS primitive count"); }
            stats.triangles = stats.triangles+shape.primitives;
            if reset { continue; }
            let old: AkRayShape = frame.builds[i].shape;
            if old.vertices != shape.vertices || old.primitives != shape.primitives || old.dynamic_ != shape.dynamic_ { reset = true; }
        }
        frame.valid = false;
        if reset {
            let allocated: AkVkStatus = ak_ray_allocate(api,device,frame,&packet);
            if allocated.result != 0 { return allocated; }
            stats.builds = n; stats.tlas = 1;
        } else {
            for i in 0..n {
                let old: AkRayShape = frame.builds[i].shape;
                let shape: AkRayShape = packet.shapes[i];
                frame.builds[i].shape = shape;
                frame.builds[i].mode = 0;
                if old.topology != shape.topology || old.points != shape.points {
                    if old.topology == shape.topology && shape.dynamic_ {
                        frame.builds[i].mode = 2; stats.refits = stats.refits+1;
                    } else { frame.builds[i].mode = 1; stats.builds = stats.builds+1; }
                }
            }
            if packet.transforms != frame.transforms || stats.refits+stats.builds != 0 { stats.tlas = 2; }
            if frame.instances != count { stats.tlas = 1; }
            frame.builds[n].shape.primitives = count;
            frame.builds[n].mode = stats.tlas;
        }
        let geometry: Bool = reset || packet.content != frame.content || split != frame.split;
        let instances: Bool = reset || frame.instances != count || packet.transforms != frame.transforms || split != frame.split;
        let allocation: U64 = split+cast<U64>(frame.capacity)*64+16;
        frame.split = split; frame.instances = count;
        frame.transforms = packet.transforms; frame.content = packet.content;
        let stage: AkVkStatus = ak_ray_reserve(api,device,&mut frame.stage,allocation,1,true);
        if stage.result != 0 { return stage; }
        let input_: AkVkStatus = ak_ray_reserve(api,device,&mut frame.input_,allocation,0xa0022,false);
        if input_.result != 0 { return input_; }
        frame.copy = zero<VkBufferCopy>();
        if geometry || instances {
            let wrote: AkVkStatus = ak_ray_stage(api,&*frame,&packet,geometry,instances);
            if wrote.result != 0 { return wrote; }
            if !geometry { frame.copy = VkBufferCopy(split,split,bytes-split); }
            else if instances { frame.copy = VkBufferCopy(0,0,bytes); }
            else { frame.copy = VkBufferCopy(0,0,split); }
        }
        ak_ray_bind(api,device.logical,set_,&*frame);
        let pool: &AkRayPool = &frame.pool[0];
        stats.upload = frame.copy.size;
        stats.bytes = resource_get(&frame.stage.owner).bytes+resource_get(&frame.input_.owner).bytes+
            resource_get(&frame.scratch.owner).bytes+resource_get(&pool.storage).bytes;
        frame.stats = stats;
        if !cached {
            frame.signature = key;
            frame.sections = move packet.sections;
        }
        return ak_vk_ok();
    }

    unsafe fn ak_ray_barrier(api: &AkVkApi, cmd: OpaqueHandle, from_: U32, to: U32, source: U32, target: U32) -> Unit {
        let barrier: VkRtBarrier = VkRtBarrier(46,null<U8>(),source,target);
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,cmd,from_,to,0,1,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&barrier)))),0,null<VkBufferMemoryBarrier>(),0,null<VkImageMemoryBarrier>());
    }

    unsafe fn ak_ray_record(api: &AkVkApi, device: &AkVkDevice, cmd: OpaqueHandle, frame: &AkRayFrame) -> Unit {
        if frame.copy.size != 0 {
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,resource_get(&frame.stage.owner).buffer_,
                resource_get(&frame.input_.owner).buffer_,1,as_raw(borrowed_ptr(&frame.copy)));
            ak_ray_barrier(api,cmd,0x1000,0x2000880,0x1000,0x200020);
        }
        if frame.stats.tlas == 0 { return; }
        let pool: &AkRayPool = &frame.pool[0];
        let scratch: U64 = ak_ray_align(frame.scratch.address_,cast<U64>(device.rt.limits.alignment));
        let n: USize = len(&frame.builds)-1;
        let count: USize = frame.stats.builds+frame.stats.refits;
        let mut geometry: Buffer<VkRtGeometry> = buffer<VkRtGeometry>(count+1);
        let mut infos: Buffer<VkRtBuildInfo> = buffer<VkRtBuildInfo>(count+1);
        let mut ranges: Buffer<VkRtBuildRange> = buffer<VkRtBuildRange>(count+1);
        let mut pointers: Buffer<Ptr<VkRtBuildRange>> = buffer<Ptr<VkRtBuildRange>>(count+1);
        let mut k: USize = 0;
        for i in 0..n+1 {
            let task: AkRayBuild = frame.builds[i];
            if task.mode == 0 { continue; }
            geometry[k] = ak_ray_geometry(task.shape,frame.input_.address_,frame.split);
            let mut info: VkRtBuildInfo = ak_ray_info(task.shape);
            info.geometry = as_raw(borrowed_ptr(&geometry[k]));
            info.scratch = scratch+task.scratch;
            info.target = resource_get(&pool.handles[i]).item;
            if task.mode == 2 { info.mode = 1; info.source = info.target; }
            infos[k] = info;
            ranges[k] = VkRtBuildRange(cast<U32>(task.shape.primitives),0,0,0);
            pointers[k] = as_raw(borrowed_ptr(&ranges[k]));
            k = k+1;
        }
        if count != 0 {
            call_trusted(vkCmdBuildAccelerationStructuresKHR,device.rt.build,cmd,cast<U32>(count),data(&infos),data(&pointers));
            ak_ray_barrier(api,cmd,0x2000000,0x2000000,0x600000,0x600000);
        }
        call_trusted(vkCmdBuildAccelerationStructuresKHR,device.rt.build,cmd,1,
            as_raw(borrowed_ptr(&infos[count])),as_raw(borrowed_ptr(&pointers[count])));
        ak_ray_barrier(api,cmd,0x2000000,0x880,0x400000,0x200000);
    }
}
