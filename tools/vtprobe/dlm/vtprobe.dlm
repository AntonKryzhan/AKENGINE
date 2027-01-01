module ak.vtprobe
import ak.scene
import ak.vk_window
import std.native_os

native {
    fn vt_pattern(lib: &mut AkMeshLibrary, width: USize, height: USize, raw: Bool) -> Unit {
        let mut image: AkImage = AkImage(width,height,buffer<U32>(width*height),true);
        for y in 0..height {
            for x in 0..width {
                image.pixels[y*width+x] = ak_image_rgba(cast<U32>(x%256),cast<U32>(y%256),255,255);
            }
        }
        let tex: AkTexture = ak_texture_build_mode(move image,&lib.linear,raw);
        push(&mut lib.textures,move tex);
    }

    fn vt_quality() -> Bool {
        let mut q: AkVkQuality = zero<AkVkQuality>();
        q.target = 10000000;
        for i in 0..12 { ak_quality_sample(&mut q,10000000,false); }
        if q.level != 0 { return false; }
        ak_quality_sample(&mut q,90000000,false);
        if q.level != 0 { return false; }
        for i in 0..3 { ak_quality_sample(&mut q,23000000,false); }
        if q.level != 1 { return false; }
        for i in 0..8 { ak_quality_sample(&mut q,23000000,false); }
        if q.level != 1 { return false; }
        for i in 0..80 { ak_quality_sample(&mut q,16000000,true); }
        if q.level != 4 { return false; }
        let mut packet: AkGpuPacket = zero<AkGpuPacket>();
        resize(&mut packet.words,3114);
        let mut policy: AkGpuPolicy = zero<AkGpuPolicy>();
        ak_quality_lod(q,policy,&mut packet);
        if packet.words[3113] != bits(F32(5.0)) { return false; }
        policy.lod_override = true; packet.words[3113] = 0;
        ak_quality_lod(q,policy,&mut packet);
        if packet.words[3113] != 0 { return false; }
        for i in 0..240 { ak_quality_sample(&mut q,3000000,false); }
        return q.level == 0;
    }

    fn vt_pages() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.virtual_mode = 1; lib.policy.upload_kb = 133;
        vt_pattern(&mut lib,257,131,false);
        vt_pattern(&mut lib,260,5,true);
        lib.materials[0].texture.index = 1;
        lib.materials[0].texture.clamp_ = true;
        lib.materials[0].maps.images[0] = 2;
        if !ak_vt_wanted(&lib,false,true) || ak_vt_wanted(&lib,true,true) || ak_vt_wanted(&lib,false,false) { return false; }
        let mut v: AkVkTiles = zero<AkVkTiles>();
        if !ak_vt_catalog(&mut v,&lib) || v.stats.virtual_count != 2 || v.upload_limit != 2 ||
            v.pools[0].demand != 7 || v.pools[1].demand != 6 || (v.words[4] >> 31) != 1 || v.words[5] == 0 { return false; }
        for i in 0..2 {
            v.pools[i].physical = i+1; v.pools[i].columns = 3;
            resize(&mut v.pools[i].owners,2);
        }
        v.stats.capacity = 4;
        ak_vt_pin(&mut v,&lib);
        ak_vt_schedule(&mut v,false,0.0);
        if v.stats.uploaded != 135200 || v.stats.streamed != 0 || v.maps[1].tail != 2 ||
            v.maps[2].tail != 3 || v.words[v.maps[1].meta+6] != ak_vt_address(0,3,0,0) { return false; }
        v.requests[0] = 7;
        ak_vt_prepare_upload(&mut v,false,0.0);
        let queued: U64 = v.stats.uploaded;
        ak_vt_prepare_upload(&mut v,false,0.0);
        if !v.unsubmitted || v.clock != 2 || queued != 135200 || v.stats.uploaded != queued ||
            len(&v.pools[0].copies) != 2 { return false; }
        v.unsubmitted = false;
        if v.stats.requests != 3 || v.stats.queued != 1 || v.stats.resident != 2 ||
            v.pages[0].slot == 0 || v.pages[1].slot == 0 || v.pages[2].slot != 0 { return false; }
        let keep: USize = v.pages[1].slot;
        v.requests[0] = 6;
        ak_vt_schedule(&mut v,false,0.0);
        if v.stats.hits != 1 || v.stats.evictions != 1 || v.pages[1].slot != keep || v.pages[2].slot == 0 ||
            v.pages[0].slot != 0 || v.words[cast<USize>(v.words[0])] != 0 { return false; }
        v.requests[0] = 7;
        ak_vt_schedule(&mut v,false,0.0);
        if !v.stats.pressure || v.stats.evictions != 0 || v.stats.queued != 1 || v.floor_mip == 0 { return false; }
        v.requests[0] = 128;
        ak_vt_schedule(&mut v,false,0.0);
        if len(&v.pools[0].copies) != 0 || len(&v.pools[1].copies) != 1 || v.stats.resident != 3 { return false; }
        let mut memory: VkPhysicalDeviceMemoryProperties = zero<VkPhysicalDeviceMemoryProperties>();
        memory.memoryHeapCount = 1; memory.memoryHeaps[0] = VkMemoryHeap(1073741824,1);
        let stats: AkPerfTextures = ak_vt_budget(&memory,lib.policy,2);
        if stats.limit != 67108864 || stats.heap != 1073741824 { return false; }
        v.stats = stats; v.slots = 2;
        if ak_vt_auto_ceiling(&v,lib.policy) != 67108864 { return false; }
        memory.memoryHeaps[0].size = 8589934592;
        v.stats = ak_vt_budget(&memory,lib.policy,2);
        if v.stats.limit != 134217728 || ak_vt_auto_ceiling(&v,lib.policy) != 536870912 { return false; }
        v.slots = 1;
        v.stats = ak_vt_budget(&memory,lib.policy,1);
        if ak_vt_auto_ceiling(&v,lib.policy) != 1073741824 { return false; }
        lib.policy.texture_mb = 256;
        return ak_vt_auto_ceiling(&v,lib.policy) == 268435456;
    }

    fn vt_footprints() -> Bool {
        let mut adapter: AkVkAdapter = zero<AkVkAdapter>();
        let mut memory: VkPhysicalDeviceMemoryProperties = zero<VkPhysicalDeviceMemoryProperties>();
        memory.memoryHeapCount = 1; memory.memoryHeaps[0] = VkMemoryHeap(8589934592,1);
        adapter.image_limit = 16384; adapter.storage_range = 134217728;
        adapter.feedback = true; adapter.bc3 = true;
        let mut lib: AkMeshLibrary = ak_mesh_library();
        // Metadata only, like an editor layout worker. The 512-wide imports alone
        // fit one cache, but exceed the two-slot budget without a single large map.
        for i in 0..104 {
            let mut item: AkTexture = zero<AkTexture>();
            let mut width: USize = 512;
            if i >= 96 { width = 256; }
            push(&mut item.levels,AkTextureLevel(0,width,width));
            push(&mut lib.textures,move item);
        }
        if ak_vt_wanted(&lib,false,true) || ak_vt_layout_wanted(&lib,false,&adapter,&memory,1) ||
            !ak_vt_layout_wanted(&lib,false,&adapter,&memory,2) || ak_vt_layout_wanted(&lib,true,&adapter,&memory,2) { return false; }
        lib.policy.bc3 = true;
        if ak_vt_layout_wanted(&lib,false,&adapter,&memory,2) { return false; }
        adapter.bc3 = false;
        if !ak_vt_layout_wanted(&lib,false,&adapter,&memory,2) { return false; }
        lib.policy.bc3 = false;
        adapter.feedback = false;
        if ak_vt_layout_wanted(&lib,false,&adapter,&memory,2) { return false; }
        adapter.feedback = true;
        lib.policy.virtual_mode = 2;
        if ak_vt_layout_wanted(&lib,false,&adapter,&memory,2) { return false; }
        lib.policy.virtual_mode = 0;
        // Add an oversized color map and complete each mip layout. An unaligned
        // driver footprint is supplied separately from logical texel counts.
        let mut big: AkTexture = zero<AkTexture>();
        push(&mut big.levels,AkTextureLevel(0,1024,1024));
        push(&mut lib.textures,move big);
        let mut sizes: Buffer<U64> = buffer<U64>(len(&lib.textures));
        sizes[0] = 4096;
        for i in 1..len(&lib.textures) {
            let t: &mut AkTexture = &mut lib.textures[i];
            let mut n: USize = t.levels[0].width;
            let mut offset: USize = n*n;
            while n > 1 {
                n = n/2;
                push(&mut t.levels,AkTextureLevel(offset,n,n));
                offset = offset+n*n;
            }
            t.raw = i%2 == 0;
            sizes[i] = cast<U64>(((offset*4+4095)/4096)*4096);
        }
        let budget: AkPerfTextures = ak_vt_budget(&memory,lib.policy,2);
        let full: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,512);
        let middle: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,256);
        let small: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,128);
        let mut best: AkTileFootprint = zero<AkTileFootprint>();
        if full.threshold != 512 || full.direct <= budget.limit || full.pages != 85 ||
            middle.pins[0] != 49 || middle.pins[1] != 48 || middle.pages != 85+96*21 ||
            small.pages != middle.pages+8*5 || ak_vt_prefer(&mut best,full,budget.limit,4194304) ||
            best.threshold != 0 || !ak_vt_prefer(&mut best,middle,budget.limit,4194304) ||
            best.threshold != 256 || best.minimum[1] < 49*67600 { return false; }
        // No rectangle on a 3x3 device can contain ten slots, and five pinned
        // pages fit precisely in a 3x2 atlas with one free slot.
        let rect: VkExtent3D = ak_vt_floor(5,3);
        let impossible: VkExtent3D = ak_vt_floor(9,3);
        if rect.width*rect.height != 6*16900 || impossible.width != 0 { return false; }
        adapter.image_limit = 780;
        let narrow: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,256);
        if narrow.threshold != 0 { return false; }
        adapter.image_limit = 16384; adapter.storage_range = 64;
        let tiny: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,256);
        return tiny.threshold == 0;
    }

    fn vt_thresholds() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        vt_pattern(&mut lib,512,512,false);
        vt_pattern(&mut lib,257,260,true);
        vt_pattern(&mut lib,512,8,false);
        vt_pattern(&mut lib,128,128,false);
        vt_pattern(&mut lib,512,512,false);
        lib.textures[5].options.codec = 3;
        let mut sizes: Buffer<U64> = buffer<U64>(len(&lib.textures));
        sizes[0] = 4;
        for i in 1..len(&lib.textures) { sizes[i] = ak_vt_project(&lib.textures[i],false,true); }
        if sizes[5] != ak_vt_project(&lib.textures[1],true,true) ||
            sizes[1] != ak_vt_project(&lib.textures[5],true,false) || sizes[5] >= sizes[1] { return false; }
        let mut adapter: AkVkAdapter = zero<AkVkAdapter>();
        adapter.image_limit = 4096; adapter.storage_range = 65536; adapter.bc3 = true;
        let plan: AkTileFootprint = ak_vt_estimate(&lib,&sizes,&adapter,64);
        if plan.threshold != 64 || plan.pins[0] != 2 || plan.pins[1] != 1 ||
            plan.direct != 4+sizes[3]+sizes[5] { return false; }
        let mut tiles: AkVkTiles = zero<AkVkTiles>();
        tiles.threshold = plan.threshold; tiles.bc = adapter.bc3;
        if !ak_vt_catalog(&mut tiles,&lib) || tiles.stats.pages != plan.pages ||
            tiles.stats.table != plan.table || tiles.stats.virtual_count != 3 ||
            tiles.maps[3].meta != 0 || tiles.maps[5].meta != 0 { return false; }
        let mut best: AkTileFootprint = zero<AkTileFootprint>();
        let exact: U64 = ak_vt_required(plan);
        if ak_vt_prefer(&mut best,plan,exact-1,4194304) || best.threshold != 0 { return false; }
        if ak_vt_prefer(&mut best,plan,exact,4194304) || best.threshold != 64 { return false; }
        lib.textures[1].options.point = true;
        lib.textures[2].options.single = true;
        lib.policy.virtual_mode = 1;
        if ak_vt_paged(&lib.textures[1],lib.policy,64,true) || ak_vt_paged(&lib.textures[2],lib.policy,64,true) ||
            ak_vt_paged(&lib.textures[5],lib.policy,64,true) { return false; }
        lib.policy.virtual_mode = 0;
        lib.policy.texture_mb = 1;
        return ak_vt_threshold(lib.policy) == 128;
    }

    fn vt_sparse() -> Bool {
        let mut ids: Buffer<U32> = buffer<U32>(35);
        let mut dst: Buffer<U32> = buffer<U32>(37);
        resize(&mut ids,35); resize(&mut dst,37);
        let mut wide: U32 = 0;
        ids[15] = 65535; ids[16] = 40000; ids[34] = 31;
        ak_gpu_copy_indices(&mut dst,1,&ids,&mut wide);
        if wide != 0 || dst[16] != 65535 || dst[17] != 40000 || dst[35] != 31 { return false; }
        ids[1] = 65536;
        ak_gpu_copy_indices(&mut dst,1,&ids,&mut wide);
        if wide != 1 || dst[2] != 65536 { return false; }
        ids[1] = 0; ids[34] = 65536; wide = 0;
        ak_gpu_copy_indices(&mut dst,1,&ids,&mut wide);
        if wide != 1 || dst[35] != 65536 { return false; }
        let mut scene: AkVkScene = zero<AkVkScene>();
        let mut cache: AkVkPacketCache = zero<AkVkPacketCache>();
        scene.keep_meshes = true;
        scene.gpu.words = buffer<U32>(12288);
        for i in 0..12288 { scene.gpu.words[i] = cast<U32>(i+1); }
        ak_vk_span(&mut scene,6400,1027,1,3,77);
        ak_vk_span(&mut scene,7500,3072,2,0,0);
        let bytes: U64 = 49168;
        ak_vk_packet_ranges(&mut cache,&scene,80,bytes,true);
        if cache.saved != 0 || len(&cache.copies) != 1 || cache.copies[0].size != bytes { return false; }
        scene.resident_vertices = 3;
        cache.valid = true;
        ak_vk_packet_ranges(&mut cache,&scene,40,bytes,true);
        if cache.saved != 16396 || len(&cache.copies) != 3 || cache.copies[0].srcOffset != 40 ||
            cache.copies[0].size != 25616 || cache.copies[1].dstOffset != 29724 { return false; }
        // One changed word in the middle page. Check all offsets and that
        // both neighbouring pages and the non-aligned canopy remain resident.
        scene.gpu.words[8524] = 0;
        cache.valid = true;
        ak_vk_packet_ranges(&mut cache,&scene,4,bytes,true);
        if cache.saved != 16332 || cache.instances != 12224 || len(&cache.copies) != 4 || cache.copies[2].size != 64 ||
            cache.copies[2].srcOffset != 34116 || cache.copies[2].dstOffset != 34112 { return false; }
        scene.spans[0].key = 78;
        cache.valid = true;
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes,true);
        if cache.saved != 12288 || len(&cache.copies) != 2 { return false; }
        // Descriptor tails can end between SIMD vectors. Test dirtying
        // the final word, and then invalidating an instance in the same frame.
        ak_vk_span(&mut scene,10600,1031,0,4,0);
        for k in 0..2 {
            cache.valid = true;
            ak_vk_packet_ranges(&mut cache,&scene,0,bytes,true);
            if cache.descriptors != cast<U64>(k)*4124 || cache.instances != 12288 { return false; }
        }
        scene.gpu.words[11630] = U32(0x80000000);
        scene.gpu.words[10571] = 0;
        cache.valid = true;
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes,true);
        if cache.descriptors != 4096 || cache.instances != 12224 { return false; }
        let mut cursor: U64 = 0;
        for j in 0..len(&cache.copies) {
            let r: VkBufferCopy = cache.copies[j];
            if r.dstOffset < cursor || r.size == 0 || r.dstOffset+r.size > bytes { return false; }
            cursor = r.dstOffset+r.size;
        }
        // No submit, reallocated buffer, changed light prefix and new geometry.
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes,true);
        if cache.saved != 0 { return false; }
        cache.valid = true;
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes,false);
        if cache.saved != 0 { return false; }
        cache.valid = true;
        resize(&mut scene.lights,1);
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes+64,true);
        if cache.saved != 0 { return false; }
        cache.valid = true;
        scene.resident_vertices = 0;
        ak_vk_packet_ranges(&mut cache,&scene,0,bytes+64,true);
        if cache.saved != 0 || len(&cache.copies) != 1 || cache.copies[0].size != bytes+64 { return false; }
        // Device-only outputs need no copy even on a cold or resized slot.
        // Keep the initialized counters on either side and the light prefix.
        resize(&mut scene.spans,0);
        ak_vk_device_span(&mut scene,6400,6527);
        ak_vk_device_span(&mut scene,6550,6800);
        ak_vk_device_span(&mut scene,6800,7000);
        ak_vk_device_span(&mut scene,11800,12289);
        ak_vk_packet_ranges(&mut cache,&scene,256,bytes+64,false);
        if cache.saved != 1800 || len(&cache.copies) != 2 || len(&cache.holes) != 1 ||
            cache.copies[0].size != 26280 || cache.copies[1].dstOffset != 28080 ||
            cache.copies[1].srcOffset != 28336 || cache.copies[1].size != bytes+64-28080 { return false; }
        // Reusing that memory for host input must not inherit a hole.
        cache.valid = true;
        scene.resident_vertices = 3;
        resize(&mut scene.spans,0);
        ak_vk_span(&mut scene,6550,448,2,0,0);
        ak_vk_packet_ranges(&mut cache,&scene,256,bytes+64,true);
        return cache.saved == 0 && len(&cache.copies) == 1 && cache.copies[0].size == bytes+64;
    }

    unsafe fn vt_growth(api: &AkVkApi, device: &AkVkDevice) -> Bool {
        let mut memory: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut capacity: U64 = 0;
        let mut changes: USize = 0;
        for i in 0..257 {
            let n: U64 = 4096+cast<U64>(i)*4;
            let before: U64 = capacity;
            let status: AkVkStatus = ak_vk_frame_reserve(api,device,&mut memory,&mut capacity,n,1,true);
            if status.result != 0 || capacity < n { return false; }
            if capacity != before { changes = changes+1; }
        }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Frame buffer allocations for 257 sizes: "));
        ak_text_unsigned(&mut line,cast<U64>(changes));
        push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
        if changes != 2 { return false; }
        let gpu: &AkVkMemory = resource_get(&memory);
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,gpu);
        if ak_vk_map(api,resource_get_mut(&mut owner)).result != 0 { return false; }
        let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&owner).address_),256);
        let mut words: Buffer<U32> = buffer<U32>(224);
        for i in 0..224 { words[i] = cast<U32>(i+1); }
        for n in 0..194 {
            dst[1] = 0; dst[n+2] = 0;
            ak_vk_stage_words(&mut dst,2,slice(&words,1,n));
            if dst[1] != 0 || dst[n+2] != 0 { return false; }
            for i in 0..n { if dst[i+2] != words[i+1] { return false; } }
        }
        return true;
    }

    unsafe fn vt_preflight(api: &AkVkApi, device: &AkVkDevice) -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        vt_pattern(&mut lib,512,512,false);
        for i in 0..8 { vt_pattern(&mut lib,256,256,i%2 == 0); }
        let mut memory: VkPhysicalDeviceMemoryProperties = zero<VkPhysicalDeviceMemoryProperties>();
        memory.memoryHeapCount = 1; memory.memoryHeaps[0] = VkMemoryHeap(33554432,1);
        let mut tiles: AkVkTiles = zero<AkVkTiles>();
        tiles.active = ak_vt_layout_wanted(&lib,false,&device.adapter,&memory,2);
        tiles.stats = ak_vt_budget(&memory,lib.policy,2);
        if !tiles.active || tiles.stats.limit != 2097152 { return false; }
        let ok: AkVkStatus = ak_vt_prepare(api,device,&lib,&mut tiles);
        if ok.result != 0 || tiles.threshold != 128 || tiles.minimum[0] < 6*67600 || tiles.minimum[1] < 5*67600 ||
            !ak_vt_catalog(&mut tiles,&lib) || tiles.stats.virtual_count != 9 || tiles.stats.pages != 61 { return false; }
        let mut blocked: AkVkTiles = zero<AkVkTiles>();
        blocked.active = true; blocked.stats.limit = 65536;
        let tight: AkVkStatus = ak_vt_prepare(api,device,&lib,&mut blocked);
        if tight.result != -1003 || len(&blocked.maps) != 0 || len(&blocked.pages) != 0 { return false; }
        blocked.active = false;
        let direct: AkVkStatus = ak_vt_prepare(api,device,&lib,&mut blocked);
        if direct.result != -1003 || len(&blocked.maps) != 0 { return false; }
        // A mandatory atlas and paged textures compete for the same slot.
        lib.textures[1].options.codec = 1;
        lib.policy.virtual_mode = 1;
        let mut elastic: AkVkTiles = zero<AkVkTiles>();
        elastic.active = true; elastic.slots = 2;
        elastic.stats.heap = 8589934592; elastic.stats.limit = 1048576;
        if ak_vt_prepare(api,device,&lib,&mut elastic).result != 0 || elastic.stats.limit <= 1048576 ||
            elastic.stats.limit > 536870912 || !ak_vt_catalog(&mut elastic,&lib) || elastic.stats.virtual_count != 8 { return false; }
        let mut fixed: AkVkTiles = zero<AkVkTiles>();
        fixed.active = true; fixed.slots = 2;
        fixed.stats.heap = 8589934592; fixed.stats.limit = 1048576;
        lib.policy.texture_mb = 2;
        return ak_vt_prepare(api,device,&lib,&mut fixed).result == -1003 && fixed.stats.limit == 1048576;
    }

    unsafe fn vt_device() -> Bool {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return false; }
        let api: &AkVkApi = &loader.api;
        let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut owner);
        ak_ray_request(&mut device.rt,&loader.library,0);
        if ak_vk_device_open(api,device,VkExtent2D(64,64),1,1048576).result != 0 { return false; }
        return vt_preflight(api,device);
    }

    unsafe fn vt_window() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        let mut t: AkEulerTransform = zero<AkEulerTransform>();
        t.position = AkVec3(0.0,1.5,0.0); t.scale = AkVec3(4.0,4.0,0.1);
        ak_ecs_set_transform(&mut world.entities[0],t);
        world.entities[0].components = 17;
        push(&mut lib.bindings,AkMeshBinding(3,0));
        lib.policy.virtual_mode = 1; lib.policy.texture_mb = 4; lib.policy.upload_kb = 133;
        vt_pattern(&mut lib,515,513,false);
        vt_pattern(&mut lib,263,259,true);
        vt_pattern(&mut lib,47,51,false);
        lib.materials[0].maps.images[1] = 3;
        lib.materials[0].texture.index = 1; lib.materials[0].maps.images[0] = 2;
        let mut owner: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let native_: Array<USize,5> = array<Array<USize,5>>(3,0,0,384,256);
        if ak_vk_window_open(&mut owner,native_,&lib).result != 0 { return false; }
        let live: &mut AkVkWindow = resource_get_mut(&mut owner[0]);
        if !vt_growth(&live.loader.api,resource_get(&live.device)) { return false; }
        if !vt_preflight(&live.loader.api,resource_get(&live.device)) { return false; }
        let mut profile: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut profile,0);
        let layer: AkUiLayer = zero<AkUiLayer>();
        let mut size: VkExtent2D = VkExtent2D(384,256);
        let camera: AkRasterCamera = ak_raster_camera(&world,384,256,true);
        let mut streamed: USize = 0;
        for frame in 0..22 {
            if frame == 7 {
                lib.materials[0].texture.clamp_ = true;
                live.swap[0].reload_textures = true;
            }
            if frame == 9 || frame == 18 {
                // In-place preview update, first direct and then a virtual map.
                let mut index: USize = 3;
                if frame == 18 { index = 1; }
                lib.textures[index].stamp = zero<AkTexStamp>();
                lib.textures[index].pixels[0] = U32(0xffabcdef);
                live.swap[0].reload_textures = true;
            }
            if frame == 11 { size = VkExtent2D(352,241); }
            if frame == 14 {
                lib.policy.virtual_mode = 2;
                lib.policy.texture_mb = 8;
                live.swap[0].reload_textures = true;
            }
            if frame == 16 {
                lib.policy.virtual_mode = 1;
                live.swap[0].reload_textures = true;
            }
            let start: U64 = os_monotonic_ns();
            while true {
                let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,true,&layer,&mut profile);
                if status.result == 0 || status.result == 1000001003 { break; }
                if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 10000000000 { return false; }
            }
            let stats: AkPerfTextures = profile.current.memory.textures;
            if stats.bytes > stats.limit || stats.streamed > 2 || stats.resident > stats.capacity { return false; }
            if frame == 14 || frame == 15 {
                if stats.virtual_count != 0 { return false; }
            } else if stats.virtual_count != 2 { return false; }
            let swap: &AkVkWindowSwap = &live.swap[0];
            if len(&swap.frames) != 2 || stats.shared_bytes == 0 { return false; }
            let last: &AkVkDeferredFrame = resource_get(&swap.frames[1-swap.cursor]);
            if frame == 1 && (stats.new_images != 0 || stats.reused_images != 2 || last.vt.ready[1] != 1) { return false; }
            if frame >= 7 && frame <= 10 && (!last.vt.warm || last.vt.clock <= 1 || stats.writes != 1) { return false; }
            if frame == 9 && (stats.new_images != 1 || stats.reused_images != 1 || last.vt.ready[1] != 0) { return false; }
            if frame == 10 && (stats.new_images != 0 || stats.reused_images != 2 || last.vt.ready[1] != 1) { return false; }
            if frame == 18 || frame == 19 {
                if !last.vt.warm || stats.new_images != 0 || stats.writes != 0 || stats.uploaded < 67600 { return false; }
            }
            streamed = streamed+stats.streamed;
            ak_prof_commit(&mut profile,1);
        }
        if streamed == 0 || ak_vk_window_poll(live,&mut profile,true).result != 0 { return false; }
        // Reject a frame after successful acquire, then retry at the same size.
        let limit: U32 = resource_get(&live.device).adapter.storage_range;
        { let device: &mut AkVkDevice = resource_get_mut(&mut live.device); device.adapter.storage_range = 1; }
        let start: U64 = os_monotonic_ns();
        while true {
            let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,true,&layer,&mut profile);
            if status.result == -1003 { break; }
            if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 10000000000 { return false; }
        }
        { let device: &mut AkVkDevice = resource_get_mut(&mut live.device); device.adapter.storage_range = limit; }
        if !live.swap[0].dirty { return false; }
        while true {
            let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,true,&layer,&mut profile);
            if status.result == 0 || status.result == 1000001003 { break; }
            if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 20000000000 { return false; }
        }
        if ak_vk_window_poll(live,&mut profile,true).result != 0 { return false; }
        // Exercise the single-history path with a moving view. The chain must
        // retire the old two-slot allocations at the transition.
        live.limit = 1;
        lib.generation = 11;
        for i in 0..8 {
            let mut next: AkRasterCamera = camera;
            next.tangent_y = next.tangent_y+cast<F32>(i)*0.001;
            let tick: U64 = os_monotonic_ns();
            while true {
                let draw: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,next,&lib,true,&layer,&mut profile);
                if draw.result == 0 || draw.result == 1000001003 { break; }
                if (draw.result != 1 && draw.result != 2) || os_monotonic_ns()-tick > 20000000000 { return false; }
            }
            if len(&live.swap[0].frames) != 1 || !resource_get(&live.swap[0].frames[0]).pending { return false; }
            ak_prof_commit(&mut profile,1);
        }
        return ak_vk_window_poll(live,&mut profile,true).result == 0;
    }

    fn main() -> I32 {
        if !vt_sparse() { return 8; }
        os_console(utf8_bytes("Sparse packet, moved transforms, resize and submission rollback OK\n"),false);
        if !vt_quality() { return 3; }
        if !vt_pages() { return 4; }
        if !vt_footprints() { return 6; }
        if !vt_thresholds() { return 7; }
        os_console(utf8_bytes("VT page tables, eviction, heap budgets, mip tails and adaptive quality OK\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() == 1 && ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--device")) {
                unsafe { if !vt_device() { return 9; } }
                os_console(utf8_bytes("VT measured Auto expansion and fixed limits OK\n"),false);
                return 0;
            }
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) { return 2; }
            unsafe { if !vt_window() { return 5; } }
            os_console(utf8_bytes("VT color and raw maps, 31 WSI frames (two and one slot), hot reload, resize, mode changes and failed-frame recovery OK\n"),false);
        }
        return 0;
    }
}
