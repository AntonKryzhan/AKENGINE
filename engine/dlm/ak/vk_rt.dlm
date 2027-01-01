module ak.vk_rt
import ak.vk_rt_scene
import ak.vk_deferred_pipeline
import ak.vk_compute
import ak.vk_profile
import ak.vk_rt_wind_shader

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

    // Only static triangle BLAS share this arena. The slot fence protects
    // both query readback and the old source addresses during COMPACT.
    record AkRayCompaction repr(C) {
        live: Buffer<AkRayPool>; retired: Buffer<AkRayPool>;
        query: Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>;
        handles: Buffer<OpaqueHandle>; limits: Buffer<U64>;
        size: U64; saved: U64; measured: USize;
    }

    record AkRayBuffer repr(C) { owner: Resource<AkVkMemory,ak_vk_memory_destroy>; address_: U64; capacity: U64; }
    record AkRayBuild repr(C) {
        shape: AkRayShape; bytes: U64; scratch: U64; offset: U64; mode: U32; slot: USize; fixed: Bool;
    }
    record AkRayCommands repr(C) {
        geometry: Buffer<VkRtGeometry>; infos: Buffer<VkRtBuildInfo>;
        ranges: Buffer<VkRtBuildRange>; pointers: Buffer<Ptr<VkRtBuildRange>>;
    }
    record AkRayFrame repr(C) {
        signature: U64; sections: Buffer<AkRaySection>; capacity: USize;
        active: Bool; valid: Bool; pool: Buffer<AkRayPool>;
        stage: AkRayBuffer; input_: AkRayBuffer; scratch: AkRayBuffer;
        builds: Buffer<AkRayBuild>; instances: USize; transforms: U64; content: U64;
        split: U64; copy: VkBufferCopy; skin: Buffer<VkBufferCopy>; jobs: Buffer<AkRayPoseJob>; stats: AkPerfRays;
        wind: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        wind_base: U32; groups: U32; time: U32; bend: Bool;
        header: Array<U32,4>; prefix: Bool;
        placement: U64; bound: OpaqueHandle; commands: AkRayCommands; compaction: AkRayCompaction;
    }

    unsafe fn ak_ray_buffer(api: &AkVkApi, device: &AkVkDevice) -> AkRayBuffer {
        return AkRayBuffer(ak_vk_memory_owner(api,device),0,0);
    }

    unsafe fn ak_ray_owner(api: &AkVkApi, device: &AkVkDevice) -> AkRayFrame {
        return AkRayFrame(0,buffer<AkRaySection>(0),0,device.rt.enabled,false,buffer<AkRayPool>(0),
            ak_ray_buffer(api,device),ak_ray_buffer(api,device),ak_ray_buffer(api,device),
            buffer<AkRayBuild>(0),0,0,0,0,zero<VkBufferCopy>(),buffer<VkBufferCopy>(0),buffer<AkRayPoseJob>(0),zero<AkPerfRays>(),
            ak_vk_target_owner(api,device),0,0,0,false,zero<Array<U32,4>>(),false,0,ak_vk_null(),zero<AkRayCommands>(),zero<AkRayCompaction>());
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
        return ak_ray_geometry_part(shape,base,split,false);
    }

    fn ak_ray_part_count(shape: AkRayShape, second: Bool) -> U32 {
        if shape.boundary == 0 { return cast<U32>(shape.primitives); }
        if second { return cast<U32>(shape.primitives-shape.boundary); }
        return cast<U32>(shape.boundary);
    }

    fn ak_ray_primitive_limit(shape: AkRayShape) -> USize {
        if shape.capacity != 0 { return shape.capacity; }
        return shape.primitives;
    }

    fn ak_ray_geometry_part(shape: AkRayShape, base: U64, split: U64, second: Bool) -> VkRtGeometry {
        let mut g: VkRtGeometry = zero<VkRtGeometry>();
        g.sType = 1000150006;
        if shape.procedural {
            g.kind = 1;
            g.payload.sType = 1000150003;
            g.payload.format = base+cast<U64>(shape.vertex)*4;
            g.payload.vertices = 24;
        } else if shape.vertices == 0 {
            g.kind = 2;
            g.payload.sType = 1000150004;
            g.payload.vertices = base+split;
        } else {
            // Count each transmissive triangle once when ray queries continue
            // through foliage (VK_GEOMETRY_NO_DUPLICATE_ANY_HIT_INVOCATION_BIT_KHR).
            if shape.boundary != 0 && shape.solid_first != second { g.flags = 1; }
            else if shape.thin { g.flags = 2; }
            g.payload.sType = 1000150005;
            g.payload.format = 106;
            g.payload.vertices = base+cast<U64>(shape.vertex)*4;
            g.payload.stride = 32;
            g.payload.maximum = cast<U32>(shape.vertices-1);
            g.payload.indices = 1;
            g.payload.index_data = base+cast<U64>(shape.index)*4;
            if second { g.payload.index_data = g.payload.index_data+cast<U64>(shape.boundary)*12; }
        }
        return g;
    }

    fn ak_ray_fixed(shape: AkRayShape) -> Bool {
        return !shape.dynamic_ && !shape.procedural && shape.vertices != 0 && shape.primitives >= 32;
    }

    fn ak_ray_info(shape: AkRayShape) -> VkRtBuildInfo {
        let mut info: VkRtBuildInfo = zero<VkRtBuildInfo>();
        info.sType = 1000150000;
        info.count = 1;
        if shape.boundary != 0 { info.count = 2; }
        info.flags = 5;
        if shape.vertices != 0 {
            info.kind = 1;
            if shape.dynamic_ { info.flags = 9; }
            else if ak_ray_fixed(shape) { info.flags = 6; }
            else { info.flags = 4; }
        }
        return info;
    }

    unsafe fn ak_ray_requirements(device: &AkVkDevice, shape: AkRayShape) -> VkRtSizes {
        let mut geometry: Array<VkRtGeometry,2> = zero<Array<VkRtGeometry,2>>();
        let mut count: Array<U32,2> = zero<Array<U32,2>>();
        let mut info: VkRtBuildInfo = ak_ray_info(shape);
        for j in 0..cast<USize>(info.count) {
            geometry[j] = ak_ray_geometry_part(shape,0,0,j != 0);
            count[j] = ak_ray_part_count(shape,j != 0);
        }
        // Query maximum storage and scratch, but build only the selected faces.
        if shape.capacity != 0 { count[0] = cast<U32>(shape.capacity); }
        info.geometry = as_raw(borrowed_ptr(&geometry[0]));
        let mut sizes: VkRtSizes = zero<VkRtSizes>();
        sizes.sType = 1000150020;
        call_trusted(vkGetAccelerationStructureBuildSizesKHR,device.rt.sizes,device.logical,1,
            as_raw(borrowed_ptr(&info)),as_raw(borrowed_ptr(&count[0])),as_raw(borrowed_ptr(&mut sizes)));
        return sizes;
    }

    unsafe fn ak_ray_pool(api: &AkVkApi, device: &AkVkDevice) -> AkRayPool {
        return AkRayPool(ak_vk_memory_owner(api,device),buffer<Resource<AkRayHandle,ak_ray_destroy>>(0),buffer<U64>(0));
    }

    unsafe fn ak_ray_handle(device: &AkVkDevice, pool: &mut AkRayPool, offset: U64, bytes: U64, kind: U32) -> AkVkStatus {
        let info: VkRtCreateInfo = VkRtCreateInfo(1000150017,null<U8>(),0,resource_get(&pool.storage).buffer_,offset,bytes,kind,0);
        let mut item: OpaqueHandle = ak_vk_null();
        let status: I32 = call_trusted(vkCreateAccelerationStructureKHR,device.rt.create,device.logical,
            as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut item)));
        if status != 0 { return AkVkStatus(status,"vkCreateAccelerationStructureKHR"); }
        let value: AkRayHandle = AkRayHandle(device.logical,item,
            fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(device.rt.destroy));
        push(&mut pool.handles,resource(value));
        if kind == 1 {
            let address_: VkRtAddressInfo = VkRtAddressInfo(1000150002,null<U8>(),item);
            let reference: U64 = call_trusted(vkGetAccelerationStructureDeviceAddressKHR,device.rt.reference,
                device.logical,as_raw(borrowed_ptr(&address_)));
            if reference == 0 { return AkVkStatus(-1004,"vkGetAccelerationStructureDeviceAddressKHR"); }
            push(&mut pool.references,reference);
        }
        return ak_vk_ok();
    }

    fn ak_ray_compact_bytes(sizes: &Buffer<U64>, limits: &Buffer<U64>) -> U64 {
        if len(sizes) != len(limits) { return 0; }
        let mut total: U64 = 0;
        for i in 0..len(sizes) {
            let size: U64 = sizes[i];
            if size == 0 || size > limits[i] || size > 0xffffffffffffffff-total-255 { return 0; }
            total = total+ak_ray_align(size,256);
        }
        return total;
    }

    unsafe fn ak_ray_compact(api: &AkVkApi, device: &AkVkDevice, c: &mut AkRayCompaction) -> Bool {
        let n: USize = len(&c.handles);
        let mut sizes: Buffer<U64> = buffer<U64>(n);
        let result: I32 = call_trusted(vkGetQueryPoolResults,api.getQueryPoolResults,device.logical,
            resource_get(&c.query[0]).pool,0,cast<U32>(n),n*8,as_raw(borrowed_ptr(&mut sizes[0])),8,1);
        if result != 0 { return false; }
        let total: U64 = ak_ray_compact_bytes(&sizes,&c.limits);
        if total == 0 { return false; }
        c.measured = n;
        if total >= c.size || c.size-total < c.size/32 { return false; }
        let mut next: AkRayPool = ak_ray_pool(api,device);
        let ready: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut next.storage),total,0x120000,false);
        if ready.result != 0 { return false; }
        let mut offset: U64 = 0;
        for i in 0..n {
            let status: AkVkStatus = ak_ray_handle(device,&mut next,offset,sizes[i],1);
            if status.result != 0 { return false; }
            offset = offset+ak_ray_align(sizes[i],256);
        }
        // Publish only after all allocations and addresses have succeeded.
        let old: Buffer<AkRayPool> = move c.live;
        c.live = buffer<AkRayPool>(0);
        c.retired = move old;
        push(&mut c.live,move next);
        c.saved = c.size-total;
        return true;
    }

    unsafe fn ak_ray_allocate(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkRayFrame,
        packet: &AkRayPacket) -> AkVkStatus {
        if device.rt.measure != zero<RawFnPtr>() && device.rt.compact != zero<RawFnPtr>() &&
            api.createQueryPool != zero<RawFnPtr>() && api.destroyQueryPool != zero<RawFnPtr>() &&
            api.getQueryPoolResults != zero<RawFnPtr>() && api.cmdResetQueryPool != zero<RawFnPtr>() {
            let status: AkVkStatus = ak_ray_allocate_plan(api,device,frame,packet,true);
            if status.result != -1 && status.result != -2 && status.result != -10 { return status; }
        }
        return ak_ray_allocate_plan(api,device,frame,packet,false);
    }

    unsafe fn ak_ray_allocate_plan(api: &AkVkApi, device: &AkVkDevice, frame: &mut AkRayFrame,
        packet: &AkRayPacket, separate: Bool) -> AkVkStatus {
        let n: USize = len(&packet.shapes);
        let mut plan: Buffer<AkRayBuild> = buffer<AkRayBuild>(n+1);
        let mut capacity: USize = 1;
        while capacity < len(&packet.objects) { capacity = capacity*2; }
        if cast<U64>(capacity) > device.rt.limits.instances || capacity > 4294967295 { capacity = len(&packet.objects); }
        frame.capacity = capacity;
        let mut total: U64 = 0;
        let mut fixedSize: U64 = 0;
        let mut fixedCount: USize = 0;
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
            if separate && ak_ray_fixed(shape) {
                plan[i] = AkRayBuild(shape,sizes.storage,offset,fixedSize,1,fixedCount,true);
                fixedSize = fixedSize+ak_ray_align(sizes.storage,256);
                fixedCount = fixedCount+1;
            } else {
                plan[i] = AkRayBuild(shape,sizes.storage,offset,total,1,i-fixedCount,false);
                total = total+ak_ray_align(sizes.storage,256);
            }
        }
        let temp: AkVkStatus = ak_ray_reserve(api,device,&mut frame.scratch,scratch+align,0x20020,false);
        if temp.result != 0 { return temp; }
        let mut pool: AkRayPool = ak_ray_pool(api,device);
        let reserve: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut pool.storage),total,0x120000,false);
        if reserve.result != 0 { return reserve; }
        let mut next: AkRayCompaction = zero<AkRayCompaction>();
        if fixedSize != 0 {
            let mut arena: AkRayPool = ak_ray_pool(api,device);
            let ready: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut arena.storage),fixedSize,0x120000,false);
            if ready.result != 0 { return ready; }
            push(&mut next.live,move arena);
            next.size = fixedSize;
        }
        for i in 0..n+1 {
            let task: AkRayBuild = plan[i];
            if task.fixed {
                let status: AkVkStatus = ak_ray_handle(device,&mut next.live[0],task.offset,task.bytes,1);
                if status.result != 0 { return status; }
                push(&mut next.handles,resource_get(&next.live[0].handles[task.slot]).item);
                push(&mut next.limits,task.bytes);
            } else {
                let mut kind: U32 = 1;
                if i == n { kind = 0; }
                let status: AkVkStatus = ak_ray_handle(device,&mut pool,task.offset,task.bytes,kind);
                if status.result != 0 { return status; }
            }
        }
        if fixedCount != 0 {
            let info: VkQueryPoolCreateInfo = VkQueryPoolCreateInfo(11,null<U8>(),0,1000150000,cast<U32>(fixedCount),0);
            let mut query: OpaqueHandle = ak_vk_null();
            let result: I32 = call_trusted(vkCreateQueryPool,api.createQueryPool,device.logical,
                as_raw(borrowed_ptr(&info)),null<U8>(),as_raw(borrowed_ptr(&mut query)));
            if result == 0 {
                push(&mut next.query,resource(AkVkTimer(device.logical,query,0,0.0,
                    fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyQueryPool))));
            }
        }
        frame.compaction = move next;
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
            ak_vk_stage_words(&mut dst,0,slice(&packet.words,0,len(&packet.words)));
            for i in len(&packet.words)..cast<USize>(frame.split/4) { dst[i] = 0; }
        } else if frame.prefix {
            let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address_),4);
            for i in 0..4 { dst[i] = frame.header[i]; }
        }
        if len(&frame.skin) != 0 {
            let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address_),cast<USize>(frame.split/4));
            let mut start: USize = 0;
            for j in 0..len(&frame.skin) {
                let at: USize = cast<USize>(frame.skin[j].srcOffset/4);
                let n: USize = cast<USize>(frame.skin[j].size/4);
                ak_vk_stage_words(&mut dst,at,slice(&packet.words,start,n));
                start = start+n;
            }
        }
        if instances && len(&packet.objects) != 0 {
            let pool: &AkRayPool = &frame.pool[0];
            let p: OpaqueHandle = handle(ptr_offset(handle_ptr<U8>(address_),cast<USize>(frame.split)));
            let mut dst: ForeignBuffer<AkRayInstance> = foreign(handle_ptr<AkRayInstance>(p),len(&packet.objects));
            for i in 0..len(&packet.objects) {
                let mut value: AkRayInstance = packet.objects[i];
                let task: AkRayBuild = frame.builds[cast<USize>(value.reference)];
                if task.fixed { value.reference = frame.compaction.live[0].references[task.slot]; }
                else { value.reference = pool.references[task.slot]; }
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
        set_: OpaqueHandle, layout: OpaqueHandle, batch: &AkGpuCollector, lib: &AkMeshLibrary) -> AkVkStatus {
        let mut packet: AkRayPacket = zero<AkRayPacket>();
        let mut placement: U64 = 1;
        let mut key: U64 = ak_ray_keys(batch,lib,&mut placement);
        let mut cached: Bool = frame.valid && key != 0 && frame.signature == key;
        let valid: Bool = frame.valid;
        let mut migrated: Bool = false;
        if len(&frame.compaction.retired) != 0 { frame.compaction.retired = buffer<AkRayPool>(0); }
        if len(&frame.compaction.query) != 0 {
            if cached { migrated = ak_ray_compact(api,device,&mut frame.compaction); }
            frame.compaction.query = buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>(0);
            if migrated { frame.valid = false; }
        }
        let stationary: Bool = cached && !migrated && placement == frame.placement;
        if stationary {
            // Wind updates the BLAS bounds but leaves the instance stream intact.
            packet.transforms = frame.transforms;
        } else if cached {
            // Moving rigid instances only touch the 64-byte TLAS input stream.
            for j in 0..len(&frame.sections) {
                let part: AkRaySection = frame.sections[j];
                let group: &AkGpuBucket = &batch.buckets[part.bucket];
                if frame.builds[part.shape].shape.procedural {
                    ak_ray_instance(&mut packet,ak_ray_cluster_root(group.objects[part.first]),part);
                    continue;
                }
                let mut end: USize = len(&group.objects);
                if part.count != 0 { end = part.first+part.count; }
                for i in part.first..end { ak_ray_instance(&mut packet,group.objects[i],part); }
            }
            if len(&packet.objects) > frame.capacity { packet = zero<AkRayPacket>(); cached = false; }
        }
        resize(&mut frame.skin,0);
        resize(&mut frame.jobs,0);
        if cached {
            for j in 0..len(&frame.builds)-1 { push(&mut packet.shapes,frame.builds[j].shape); }
            packet.content = frame.content;
            if len(&batch.poses) != 0 {
                ak_ray_skin(&mut packet,&mut frame.skin,&frame.sections,batch,lib);
                ak_ray_pose_jobs(&mut packet.shapes,&frame.sections,batch,&mut frame.jobs,false);
            }
            if !stationary && !ak_ray_refit_forest(&mut packet,&mut frame.skin,&frame.sections,batch) {
                return AkVkStatus(-1003,"Vulkan forest refit range");
            }
            if !ak_ray_terrain_update(&mut packet,&mut frame.skin,&frame.sections,batch,lib) {
                return AkVkStatus(-1003,"Vulkan terrain index range");
            }
        }
        if !cached {
            let limit: U64 = cast<U64>(device.adapter.storage_range);
            let mut ready: AkVkStatus = ak_ray_pack(&mut packet,batch,lib,limit,true);
            if ready.result == -1003 && (len(&packet.bends) != 0 || packet.clusters != 0 || len(&batch.palettes) != 0) {
                // A rest mesh can exceed the remaining SSBO range. Keep exact
                // CPU deformation for this case and never reuse it across times.
                packet = zero<AkRayPacket>(); key = 0;
                ready = ak_ray_packet(&mut packet,batch,lib,limit);
            }
            if ready.result != 0 { return ready; }
            if device.rt.limits.geometries < 2 {
                for i in 0..len(&packet.shapes) {
                    packet.shapes[i].boundary = 0;
                    packet.shapes[i].solid_first = false;
                }
            }
            frame.wind_base = cast<U32>(packet.wind_base);
            frame.groups = cast<U32>(len(&packet.bends)/4);
            if len(&batch.palettes) != 0 {
                ak_ray_pose_jobs(&mut packet.shapes,&packet.sections,batch,&mut frame.jobs,true);
            }
        }
        if (frame.groups != 0 || len(&frame.jobs) != 0) && resource_get(&frame.wind).pipeline == ak_vk_null() {
            let code: Array<U32,2638> = ak_vk_rt_wind_shader();
            let created: AkVkStatus = ak_vk_compute_program_push(api,resource_get_mut(&mut frame.wind),layout,slice(&code,0,len(&code)),20);
            if created.result != 0 { return created; }
        }
        let n: USize = len(&packet.shapes);
        let mut count: USize = len(&packet.objects);
        if stationary { count = frame.instances; }
        if cast<U64>(count) > device.rt.limits.instances || count > 4294967295 { return AkVkStatus(-1003,"Vulkan TLAS instance count"); }
        let mut stats: AkPerfRays = zero<AkPerfRays>();
        stats.requested = lib.policy.rays; stats.blas = n; stats.instances = count;
        let mut split: U64 = frame.split;
        if !cached { split = ak_ray_align(cast<U64>(len(&packet.words))*4,16); }
        let header: Array<U32,4> = ak_ray_header(lib.policy);
        stats.mode = header[0];
        let bytes: U64 = split+cast<U64>(count)*64;
        let mut reset: Bool = !valid || count > frame.capacity || len(&frame.builds) != n+1;
        for i in 0..n {
            let shape: AkRayShape = packet.shapes[i];
            if cast<U64>(ak_ray_primitive_limit(shape)) > device.rt.limits.primitives { return AkVkStatus(-1003,"Vulkan BLAS primitive count"); }
            if !shape.procedural { stats.triangles = stats.triangles+shape.primitives; }
            if reset { continue; }
            let old: AkRayShape = frame.builds[i].shape;
            if frame.compaction.saved != 0 && frame.builds[i].fixed &&
                (old.topology != shape.topology || old.points != shape.points || old.wind != shape.wind) { reset = true; }
            if old.vertices != shape.vertices || old.capacity != shape.capacity || ak_ray_primitive_limit(old) != ak_ray_primitive_limit(shape) ||
                old.dynamic_ != shape.dynamic_ || old.procedural != shape.procedural ||
                old.thin != shape.thin || old.boundary != shape.boundary || old.solid_first != shape.solid_first { reset = true; }
        }
        let time: U32 = bits(cast<F32>(lib.canvas_time-floor(lib.canvas_time/65536.0)*65536.0));
        frame.bend = frame.groups != 0 && (reset || (!cached && frame.content == 0) || packet.content != frame.content || time != frame.time || split != frame.split);
        frame.time = time;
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
                let same_indices: Bool = old.topology == shape.topology && old.primitives == shape.primitives;
                if !same_indices || old.points != shape.points || old.wind != shape.wind || (shape.wind && frame.bend) {
                    if same_indices && shape.dynamic_ {
                        frame.builds[i].mode = 2; stats.refits = stats.refits+1;
                    } else { frame.builds[i].mode = 1; stats.builds = stats.builds+1; }
                }
            }
            if packet.transforms != frame.transforms || stats.refits+stats.builds != 0 { stats.tlas = 2; }
            if migrated || frame.instances != count { stats.tlas = 1; }
            frame.builds[n].shape.primitives = count;
            frame.builds[n].mode = stats.tlas;
        }
        let geometry: Bool = reset || (!cached && frame.content == 0) || packet.content != frame.content || split != frame.split;
        // Ray range and mode occupy the first 16 bytes, independent of geometry.
        frame.prefix = false;
        for k in 0..4 {
            if !geometry && header[k] != frame.header[k] { frame.prefix = true; }
        }
        frame.header = header;
        let instances: Bool = reset || migrated || frame.instances != count || packet.transforms != frame.transforms || split != frame.split;
        let allocation: U64 = split+cast<U64>(frame.capacity)*64+16;
        // Refitting an existing AS does not invalidate its descriptor. The
        // storage descriptor depends on the buffer and the hit-data range.
        let rebind: Bool = reset || frame.bound != set_ || split != frame.split || allocation > frame.input_.capacity;
        frame.split = split; frame.instances = count;
        frame.transforms = packet.transforms; frame.content = packet.content;
        // After sparse uploads the original cold hash no longer describes the
        // whole device buffer. A future cold pack must replace it in full.
        if len(&frame.skin) != 0 { frame.content = 0; }
        let stage: AkVkStatus = ak_ray_reserve(api,device,&mut frame.stage,allocation,1,true);
        if stage.result != 0 { return stage; }
        let input_: AkVkStatus = ak_ray_reserve(api,device,&mut frame.input_,allocation,0xa0022,false);
        if input_.result != 0 { return input_; }
        frame.copy = zero<VkBufferCopy>();
        if geometry || instances || frame.prefix || len(&frame.skin) != 0 {
            let wrote: AkVkStatus = ak_ray_stage(api,&*frame,&packet,geometry,instances);
            if wrote.result != 0 { return wrote; }
            if geometry && instances { frame.copy = VkBufferCopy(0,0,bytes); }
            else if geometry { frame.copy = VkBufferCopy(0,0,split); }
            else if instances { frame.copy = VkBufferCopy(split,split,bytes-split); }
        }
        if rebind {
            ak_ray_bind(api,device.logical,set_,&*frame);
            frame.bound = set_;
        }
        let pool: &AkRayPool = &frame.pool[0];
        stats.upload = frame.copy.size;
        for i in 0..len(&frame.skin) { stats.upload = stats.upload+frame.skin[i].size; }
        if frame.prefix { stats.upload = stats.upload+16; }
        stats.bytes = resource_get(&frame.stage.owner).bytes+resource_get(&frame.input_.owner).bytes+
            resource_get(&frame.scratch.owner).bytes+resource_get(&pool.storage).bytes;
        stats.measured_blas = frame.compaction.measured;
        if len(&frame.compaction.live) != 0 {
            stats.bytes = stats.bytes+resource_get(&frame.compaction.live[0].storage).bytes;
        }
        if frame.compaction.saved != 0 {
            stats.compact_blas = frame.compaction.measured;
            stats.saved_blas = frame.compaction.saved;
        }
        if len(&frame.compaction.retired) != 0 {
            stats.retiring = resource_get(&frame.compaction.retired[0].storage).bytes;
            stats.bytes = stats.bytes+stats.retiring;
        }
        frame.placement = placement;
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

    unsafe fn ak_ray_record(api: &AkVkApi, device: &AkVkDevice, cmd: OpaqueHandle, frame: &mut AkRayFrame, set_: OpaqueHandle) -> Unit {
        if len(&frame.skin) != 0 {
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,resource_get(&frame.stage.owner).buffer_,
                resource_get(&frame.input_.owner).buffer_,cast<U32>(len(&frame.skin)),as_raw(borrowed_ptr(&frame.skin[0])));
        }
        if frame.copy.size != 0 || frame.prefix {
            let mut regions: Array<VkBufferCopy,2> = zero<Array<VkBufferCopy,2>>();
            let mut count: U32 = 0;
            if frame.prefix { regions[0] = VkBufferCopy(0,0,16); count = 1; }
            if frame.copy.size != 0 { regions[cast<USize>(count)] = frame.copy; count = count+1; }
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,resource_get(&frame.stage.owner).buffer_,
                resource_get(&frame.input_.owner).buffer_,count,as_raw(borrowed_ptr(&regions[0])));
        }
        if frame.copy.size != 0 || frame.prefix || len(&frame.skin) != 0 || len(&frame.jobs) != 0 {
            ak_ray_barrier(api,cmd,0x1000,0x2000880,0x1000,0x200060);
        }
        if frame.stats.tlas == 0 { return; }
        if frame.bend || len(&frame.jobs) != 0 {
            let kernel: &AkVkRenderTarget = resource_get(&frame.wind);
            call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,kernel.pipeline);
            call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,kernel.layout,0,1,as_raw(borrowed_ptr(&set_)),0,null<U32>());
            for i in 0..len(&frame.jobs) {
                let job: AkRayPoseJob = frame.jobs[i];
                call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,kernel.layout,32,0,20,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&job)))));
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,(job.count+63)/64,1,1);
            }
            if frame.bend && len(&frame.jobs) != 0 { ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60); }
            let mut start: U32 = 0;
            while frame.bend && start < frame.groups {
                let mut groups: U32 = frame.groups-start;
                if groups > 65535 { groups = 65535; }
                let params: AkRayPoseJob = AkRayPoseJob(frame.wind_base+start*4,frame.time,0,0,0);
                call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,kernel.layout,32,0,20,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,groups,1,1);
                start = start+groups;
                if start < frame.groups { ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60); }
            }
            ak_ray_barrier(api,cmd,0x800,0x2000880,0x40,0x200020);
        }
        let pool: &AkRayPool = &frame.pool[0];
        let scratch: U64 = ak_ray_align(frame.scratch.address_,cast<U64>(device.rt.limits.alignment));
        let n: USize = len(&frame.builds)-1;
        let count: USize = frame.stats.builds+frame.stats.refits;
        // Reuse the fenced frame's host storage. Renew all pointers after growth.
        if len(&frame.commands.infos) < count+1 {
            resize(&mut frame.commands.geometry,(count+1)*2);
            resize(&mut frame.commands.infos,count+1);
            resize(&mut frame.commands.ranges,(count+1)*2);
            resize(&mut frame.commands.pointers,count+1);
        }
        let mut k: USize = 0;
        for i in 0..n+1 {
            let task: AkRayBuild = frame.builds[i];
            if task.mode == 0 { continue; }
            let mut info: VkRtBuildInfo = ak_ray_info(task.shape);
            let at: USize = 2*k;
            for j in 0..cast<USize>(info.count) {
                frame.commands.geometry[at+j] = ak_ray_geometry_part(task.shape,frame.input_.address_,frame.split,j != 0);
                frame.commands.ranges[at+j] = VkRtBuildRange(ak_ray_part_count(task.shape,j != 0),0,0,0);
            }
            info.geometry = as_raw(borrowed_ptr(&frame.commands.geometry[at]));
            info.scratch = scratch+task.scratch;
            if task.fixed { info.target = resource_get(&frame.compaction.live[0].handles[task.slot]).item; }
            else { info.target = resource_get(&pool.handles[task.slot]).item; }
            if task.mode == 2 { info.mode = 1; info.source = info.target; }
            frame.commands.infos[k] = info;
            frame.commands.pointers[k] = as_raw(borrowed_ptr(&frame.commands.ranges[at]));
            k = k+1;
        }
        if count != 0 {
            call_trusted(vkCmdBuildAccelerationStructuresKHR,device.rt.build,cmd,cast<U32>(count),data(&frame.commands.infos),data(&frame.commands.pointers));
            ak_ray_barrier(api,cmd,0x2000000,0x2000000,0x600000,0x600000);
        }
        let c: &AkRayCompaction = &frame.compaction;
        if len(&c.query) != 0 {
            let pool_: OpaqueHandle = resource_get(&c.query[0]).pool;
            let amount: U32 = cast<U32>(len(&c.handles));
            call_trusted(vkCmdResetQueryPool,api.cmdResetQueryPool,cmd,pool_,0,amount);
            call_trusted(vkCmdWriteAccelerationStructuresPropertiesKHR,device.rt.measure,cmd,amount,data(&c.handles),1000150000,pool_,0);
        }
        if len(&c.retired) != 0 {
            ak_ray_barrier(api,cmd,0x2000000,0x2000000,0x400000,0x200000);
            for i in 0..len(&c.handles) {
                let copy: VkRtCopy = VkRtCopy(1000150010,null<U8>(),resource_get(&c.retired[0].handles[i]).item,
                    resource_get(&c.live[0].handles[i]).item,1);
                call_trusted(vkCmdCopyAccelerationStructureKHR,device.rt.compact,cmd,as_raw(borrowed_ptr(&copy)));
            }
            ak_ray_barrier(api,cmd,0x2000000,0x2000000,0x400000,0x200000);
        }
        call_trusted(vkCmdBuildAccelerationStructuresKHR,device.rt.build,cmd,1,
            as_raw(borrowed_ptr(&frame.commands.infos[count])),as_raw(borrowed_ptr(&frame.commands.pointers[count])));
        ak_ray_barrier(api,cmd,0x2000000,0x880,0x400000,0x200000);
    }
}
