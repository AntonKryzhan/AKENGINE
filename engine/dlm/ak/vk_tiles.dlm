module ak.vk_tiles
import ak.vk_scene
import ak.vk_profile

native {
    record AkVkQuality repr(C) {
        target: U64; filtered: U64; level: USize; high: USize; low: USize; hold: USize;
    }
    record AkTileMap repr(C) {
        physical: USize; pool: USize; meta: USize; tail: USize; top: USize;
    }
    record AkTilePage repr(C) {
        source: USize; mip: USize; x: USize; y: USize; slot: USize; touched: U64;
    }
    record AkTileCopy repr(C) { source: USize; mip: USize; x: USize; y: USize; slot: USize; tail: Bool; }
    record AkTilePool repr(C) {
        physical: USize; pinned: USize; demand: USize; columns: USize; cursor: USize;
        owners: Buffer<U32>; copies: Buffer<AkTileCopy>; blocked: Bool;
    }
    record AkVkTiles repr(C) {
        warm: Bool; repin: Buffer<USize>; materials: USize; mode: U32; budget_mb: USize; upload_kb: USize; compress: Bool;
        direct: Buffer<USize>; ready: Buffer<U8>; keys: Buffer<AkVkImageKey>;
        threshold: USize; minimum: Array<U64,2>; bc: Bool;
        active: Bool; unsubmitted: Bool; refine: Bool; quiet: USize; floor_mip: USize; slots: USize; clock: U64; upload_limit: USize; data_offset: U64; feedback_offset: U64;
        maps: Buffer<AkTileMap>; levels: Buffer<U32>; pools: Buffer<AkTilePool>; pages: Buffer<AkTilePage>;
        words: Buffer<U32>; requests: Buffer<U32>; pending: Buffer<U32>; stats: AkPerfTextures;
    }

    // Timings exclude CPU work when device timestamps are supported. Separate
    // overload and recovery windows avoid toggling at the target frame time.
    fn ak_quality_sample(q: &mut AkVkQuality, ns: U64, pressure: Bool) -> Unit {
        if q.target == 0 || ns == 0 || ns > 1000000000 { return; }
        if q.filtered == 0 { q.filtered = ns; }
        else { q.filtered = (q.filtered*7+ns+4)/8; }
        if q.hold != 0 { q.hold = q.hold-1; return; }
        if pressure || q.filtered > q.target*11/10 {
            q.high = q.high+1; q.low = 0;
            if q.high >= 4 && q.level < 4 { q.level = q.level+1; q.hold = 8; q.high = 0; }
        } else if q.filtered < q.target*4/5 {
            q.low = q.low+1; q.high = 0;
            if q.low >= 30 && q.level > 0 { q.level = q.level-1; q.hold = 16; q.low = 0; }
        } else { q.high = 0; q.low = 0; }
    }

    fn ak_quality_lod(q: AkVkQuality, policy: AkGpuPolicy, packet: &mut AkGpuPacket) -> Unit {
        packet.quality = cast<U32>(q.level);
        if q.level == 0 || policy.lod_override || len(&packet.words) < 3114 { return; }
        packet.words[3113] = bits(ak_vk_lod_budget(policy,q.level));
    }

    fn ak_vt_option(name: Slice<U8>) -> U32 {
        if ak_text_equal(name,utf8_bytes("--vt")) { return 1; }
        if ak_text_equal(name,utf8_bytes("--no-vt")) { return 2; }
        if ak_text_equal(name,utf8_bytes("--auto-quality")) { return 3; }
        if ak_text_equal(name,utf8_bytes("--vram-mb")) { return 4; }
        if ak_text_equal(name,utf8_bytes("--texture-upload-kb")) { return 5; }
        if ak_text_equal(name,utf8_bytes("--target-fps")) { return 6; }
        return 0;
    }

    fn ak_vt_parse(policy: &mut AkGpuPolicy, option: U32, cursor: &mut USize) -> Bool {
        if option == 1 || option == 2 {
            if policy.virtual_mode != 0 { return false; }
            policy.virtual_mode = option;
            return true;
        }
        if option == 3 {
            if policy.target_ns != 0 { return false; }
            policy.target_ns = 16666666;
            return true;
        }
        if *cursor >= os_arg_count() { return false; }
        let raw: Buffer<U8> = os_arg(*cursor);
        *cursor = *cursor+1;
        let n: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
        if !n.valid { return false; }
        if option == 4 && policy.texture_mb == 0 && n.value >= 1 && n.value <= 8192 {
            policy.texture_mb = cast<USize>(n.value);
            return true;
        }
        if option == 5 && policy.upload_kb == 0 && n.value >= 67 && n.value <= 65536 {
            policy.upload_kb = cast<USize>(n.value);
            return true;
        }
        if option == 6 && policy.target_ns == 0 && n.value >= 15 && n.value <= 360 {
            policy.target_ns = U64(1000000000)/n.value;
            return true;
        }
        return false;
    }

    fn ak_vt_threshold(policy: AkGpuPolicy) -> USize {
        if policy.virtual_mode == 1 || policy.texture_mb != 0 { return 128; }
        return 512;
    }

    fn ak_vt_eligible(t: &AkTexture) -> Bool {
        return t.options.codec == 0 && !t.options.point && !t.options.single && len(&t.levels) != 0;
    }

    fn ak_vt_wanted(lib: &AkMeshLibrary, canvas: Bool, supported: Bool) -> Bool {
        if canvas || !supported || lib.policy.virtual_mode == 2 { return false; }
        let limit: USize = ak_vt_threshold(lib.policy);
        for i in 1..len(&lib.textures) {
            if !ak_vt_eligible(&lib.textures[i]) { continue; }
            let m: AkTextureLevel = lib.textures[i].levels[0];
            if m.width > limit || m.height > limit { return true; }
        }
        return false;
    }

    // The editor's async layout contains only the top level, import flags and raw bit.
    // Reconstruct mip dimensions here so layout selection and adoption always agree.
    fn ak_vt_project(t: &AkTexture, bc3: Bool, supported: Bool) -> U64 {
        let mut mip: AkTextureLevel = t.levels[0];
        let codec: U8 = t.options.codec;
        let blocks: Bool = supported && (codec >= 2 || (codec == 0 && bc3 && !t.raw));
        let mut bytes: U64 = 0;
        let mut packed: U64 = 0;
        while true {
            bytes = bytes+cast<U64>(mip.width)*cast<U64>(mip.height)*4;
            if blocks { packed = packed+cast<U64>(ak_bc3_size(mip)); }
            if t.options.single || (mip.width <= 1 && mip.height <= 1) { break; }
            mip.width = ak_texture_down_size(mip.width);
            mip.height = ak_texture_down_size(mip.height);
        }
        if codec == 2 || codec == 4 { packed = packed/2; }
        if blocks && packed+16 <= bytes { return packed; }
        return bytes;
    }

    fn ak_vt_device_wanted(lib: &AkMeshLibrary, canvas: Bool, device: &AkVkDevice, slots: USize) -> Bool {
        return ak_vt_layout_wanted(lib,canvas,&device.adapter,&device.memory,slots);
    }

    fn ak_vt_layout_wanted(lib: &AkMeshLibrary, canvas: Bool, adapter: &AkVkAdapter,
        memory: &VkPhysicalDeviceMemoryProperties, slots: USize) -> Bool {
        if canvas || !adapter.feedback || lib.policy.virtual_mode == 2 { return false; }
        let limit: USize = ak_vt_threshold(lib.policy);
        let budget: AkPerfTextures = ak_vt_budget(memory,lib.policy,slots);
        let mut total: U64 = 4;
        let mut candidate: Bool = false;
        for i in 1..len(&lib.textures) {
            let t: &AkTexture = &lib.textures[i];
            if len(&t.levels) == 0 { continue; }
            let m: AkTextureLevel = t.levels[0];
            let eligible: Bool = ak_vt_eligible(t);
            if eligible && (m.width > limit || m.height > limit) { return true; }
            let size: U64 = ak_vt_project(t,lib.policy.bc3,adapter.bc3);
            // Do not turn a narrow strip or a compact BC texture into a larger pinned page.
            if eligible && size > 67600 && (m.width > 64 || m.height > 64) { candidate = true; }
            total = saturating_add(total,size);
            if candidate && total > budget.limit-budget.limit/16 { return true; }
        }
        return false;
    }

    fn ak_vt_budget(memory: &VkPhysicalDeviceMemoryProperties, policy: AkGpuPolicy, slots: USize) -> AkPerfTextures {
        let mut s: AkPerfTextures = zero<AkPerfTextures>();
        for i in 0..cast<USize>(memory.memoryHeapCount) {
            let heap: VkMemoryHeap = memory.memoryHeaps[i];
            if (heap.flags & 1) != 0 && heap.size > s.heap { s.heap = heap.size; }
        }
        s.limit = 268435456;
        if s.heap != 0 && s.limit > s.heap/8 { s.limit = s.heap/8; }
        if policy.texture_mb != 0 {
            s.limit = cast<U64>(policy.texture_mb)*1048576;
            if s.heap != 0 && s.limit > s.heap/2 { s.limit = s.heap/2; }
        }
        if slots > 1 { s.limit = s.limit/cast<U64>(slots); }
        return s;
    }

    record AkTileFootprint repr(C) {
        direct: U64; table: U64; minimum: Array<U64,2>; pins: Array<USize,2>;
        pages: USize; threshold: USize;
    }
    record AkTileRequirement repr(C) { width: U32; height: U32; levels: U32; format: U32; bytes: U64; }

    fn ak_vt_paged(t: &AkTexture, policy: AkGpuPolicy, threshold: USize, bc: Bool) -> Bool {
        if !ak_vt_eligible(t) { return false; }
        let base: AkTextureLevel = t.levels[0];
        if base.width <= threshold && base.height <= threshold { return false; }
        let normal: USize = ak_vt_threshold(policy);
        if base.width > normal || base.height > normal { return true; }
        return ak_vt_project(t,policy.bc3,bc) > 67600;
    }

    fn ak_vt_edge(limit: U32) -> USize {
        let side: USize = cast<USize>(limit)/130;
        if side > 126 { return 126; }
        return side;
    }

    // Smallest representable rectangle with room for all pinned tails and one evictable page.
    fn ak_vt_floor(pinned: USize, edge: USize) -> VkExtent3D {
        let mut best: VkExtent3D = zero<VkExtent3D>();
        let mut area: USize = 0;
        for x in 1..edge+1 {
            let y: USize = (pinned+x)/x;
            if y > edge { continue; }
            if area == 0 || x*y < area || (x*y == area && (x+y)*130 < cast<USize>(best.width+best.height)) {
                best = VkExtent3D(cast<U32>(x*130),cast<U32>(y*130),1);
                area = x*y;
            }
        }
        return best;
    }

    // Evaluate the layout without allocating page records. Only the winning catalogue is built.
    fn ak_vt_estimate(lib: &AkMeshLibrary, sizes: &Buffer<U64>, adapter: &AkVkAdapter, threshold: USize) -> AkTileFootprint {
        let mut plan: AkTileFootprint = zero<AkTileFootprint>();
        plan.direct = sizes[0];
        let mut words: USize = 4+len(&lib.materials)*5;
        for i in 1..len(&lib.textures) {
            let t: &AkTexture = &lib.textures[i];
            if !ak_vt_paged(t,lib.policy,threshold,adapter.bc3) {
                plan.direct = saturating_add(plan.direct,sizes[i]);
                continue;
            }
            let mut family: USize = 0;
            if t.raw { family = 1; }
            plan.pins[family] = plan.pins[family]+1;
            words = words+4+len(&t.levels);
            for j in 0..len(&t.levels) {
                let mip: AkTextureLevel = t.levels[j];
                if mip.width <= 64 && mip.height <= 64 { break; }
                plan.pages = plan.pages+((mip.width+127)/128)*((mip.height+127)/128);
                if plan.pages > 4194304 { return plan; }
            }
        }
        if plan.pages == 0 { return plan; }
        plan.table = cast<U64>(words+plan.pages+(plan.pages+31)/32)*4;
        if plan.table > cast<U64>(adapter.storage_range) { return plan; }
        for i in 0..2 {
            if plan.pins[i] == 0 { continue; }
            let extent: VkExtent3D = ak_vt_floor(plan.pins[i],ak_vt_edge(adapter.image_limit));
            if extent.width == 0 { return plan; }
            plan.minimum[i] = cast<U64>(extent.width)*cast<U64>(extent.height)*4;
        }
        plan.threshold = threshold;
        return plan;
    }

    fn ak_vt_required(p: AkTileFootprint) -> U64 {
        return saturating_add(p.direct,p.table+p.minimum[0]+p.minimum[1]);
    }

    // The initial budget is a target. A packed terrain atlas cannot be paged.
    // Only Auto may expand after the device has measured the mandatory images.
    fn ak_vt_auto_ceiling(v: &AkVkTiles, policy: AkGpuPolicy) -> U64 {
        if policy.texture_mb != 0 || v.stats.heap == 0 { return v.stats.limit; }
        let mut cap: U64 = v.stats.heap/8;
        if cap > 1073741824 { cap = 1073741824; }
        if v.slots > 1 { cap = cap/cast<U64>(v.slots); }
        if cap < v.stats.limit { return v.stats.limit; }
        return cap;
    }

    fn ak_vt_report_fit(v: &AkVkTiles, plan: AkTileFootprint, ceiling: U64, expanded: Bool) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Vulkan VT: "));
        if expanded { ak_text_append(&mut line,utf8_bytes("expanded Auto budget")); }
        else { ak_text_append(&mut line,utf8_bytes("no fitting layout")); }
        ak_text_append(&mut line,utf8_bytes(" slots=")); ak_text_unsigned(&mut line,cast<U64>(v.slots));
        ak_text_append(&mut line,utf8_bytes(" limitBytes=")); ak_text_unsigned(&mut line,v.stats.limit);
        ak_text_append(&mut line,utf8_bytes(" ceilingBytes=")); ak_text_unsigned(&mut line,ceiling);
        ak_text_append(&mut line,utf8_bytes(" directBytes=")); ak_text_unsigned(&mut line,plan.direct);
        ak_text_append(&mut line,utf8_bytes(" tableBytes=")); ak_text_unsigned(&mut line,plan.table);
        ak_text_append(&mut line,utf8_bytes(" poolMinBytes=")); ak_text_unsigned(&mut line,plan.minimum[0]+plan.minimum[1]);
        push(&mut line,10);
        os_console(slice(&line,0,len(&line)),!expanded);
    }

    // Keep the original threshold when it can absorb a transfer batch. Under strong
    // pressure retain the most headroom that fits, even on a deliberately tiny heap.
    fn ak_vt_prefer(best: &mut AkTileFootprint, p: AkTileFootprint, limit: U64, upload: U64) -> Bool {
        if p.threshold == 0 || ak_vt_required(p) > limit { return false; }
        if best.threshold == 0 || ak_vt_required(p) < ak_vt_required(*best) { *best = p; }
        let mut reserve: U64 = upload;
        if reserve > limit/8 { reserve = limit/8; }
        if reserve > cast<U64>(p.pages)*67600 { reserve = cast<U64>(p.pages)*67600; }
        return limit-ak_vt_required(p) >= reserve;
    }

    // Vulkan allocation size includes tiling and alignment. Probe one unbound image
    // per layout on cache miss, never allocate device memory just to estimate a map.
    unsafe fn ak_vt_measure(api: &AkVkApi, device: &AkVkDevice, cache: &mut Buffer<AkTileRequirement>,
        extent: VkExtent3D, levels: U32, format: U32, bytes: &mut U64) -> AkVkStatus {
        let key: USize = (cast<USize>(extent.width)*31+cast<USize>(extent.height)*127+cast<USize>(levels)*17+cast<USize>(format))%len(&*cache);
        let hit: AkTileRequirement = cache[key];
        if hit.width == extent.width && hit.height == extent.height && hit.levels == levels && hit.format == format {
            *bytes = hit.bytes; return ak_vk_ok();
        }
        let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let image: &mut AkVkMemory = resource_get_mut(&mut owner);
        let mut info: VkImageCreateInfo = zero<VkImageCreateInfo>();
        info.sType = 14; info.imageType = 1; info.format = format;
        info.extent = extent; info.mipLevels = levels; info.arrayLayers = 1; info.samples = 1; info.usage = 6;
        let result: I32 = call_trusted(vkCreateImage,api.createImage,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut image.image)));
        if result != 0 { return AkVkStatus(result,"vkCreateImage (VT preflight)"); }
        let mut req: VkMemoryRequirements = zero<VkMemoryRequirements>();
        call_trusted(vkGetImageMemoryRequirements,api.getImageMemoryRequirements,device.logical,image.image,as_raw(borrowed_ptr(&mut req)));
        cache[key] = AkTileRequirement(extent.width,extent.height,levels,format,req.size);
        *bytes = req.size;
        return ak_vk_ok();
    }

    unsafe fn ak_vt_measure_pool(api: &AkVkApi, device: &AkVkDevice, cache: &mut Buffer<AkTileRequirement>,
        plan: &mut AkTileFootprint) -> AkVkStatus {
        let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let table: &mut AkVkMemory = resource_get_mut(&mut owner);
        let mut info: VkBufferCreateInfo = zero<VkBufferCreateInfo>();
        info.sType = 12; info.size = plan.table; info.usage = 0x23;
        let result: I32 = call_trusted(vkCreateBuffer,api.createBuffer,device.logical,as_raw(borrowed_ptr(&info)),
            null<U8>(),as_raw(borrowed_ptr(&mut table.buffer_)));
        if result != 0 { return AkVkStatus(result,"vkCreateBuffer (VT preflight)"); }
        let mut req: VkMemoryRequirements = zero<VkMemoryRequirements>();
        call_trusted(vkGetBufferMemoryRequirements,api.getBufferMemoryRequirements,device.logical,table.buffer_,as_raw(borrowed_ptr(&mut req)));
        plan.table = req.size;
        for i in 0..2 {
            if plan.pins[i] == 0 { continue; }
            let extent: VkExtent3D = ak_vt_floor(plan.pins[i],ak_vt_edge(device.adapter.image_limit));
            let mut format: U32 = 43;
            if i == 1 { format = 37; }
            let status: AkVkStatus = ak_vt_measure(api,device,cache,extent,1,format,&mut plan.minimum[i]);
            if status.result != 0 { return status; }
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vt_prepare(api: &AkVkApi, device: &AkVkDevice, lib: &AkMeshLibrary, v: &mut AkVkTiles) -> AkVkStatus {
        let mut cache: Buffer<AkTileRequirement> = buffer<AkTileRequirement>(257);
        let mut sizes: Buffer<U64> = buffer<U64>(len(&lib.textures));
        let mut direct: U64 = 0;
        let mut threshold: USize = ak_vt_threshold(lib.policy);
        for i in 0..len(&lib.textures) {
            let mut extent: VkExtent3D = VkExtent3D(1,1,1);
            let mut levels: U32 = 1;
            let mut format: U32 = 43;
            if i != 0 {
                let t: &AkTexture = &lib.textures[i];
                if len(&t.levels) == 0 || len(&t.levels) > 32 { return AkVkStatus(-1003,"Vulkan texture level count"); }
                let base: AkTextureLevel = t.levels[0];
                if base.width == 0 || base.height == 0 || base.width > 65536 || base.height > 65536 {
                    return AkVkStatus(-1003,"Vulkan texture dimensions");
                }
                if v.active && ak_vt_paged(t,lib.policy,threshold,device.adapter.bc3) { continue; }
                extent = VkExtent3D(cast<U32>(base.width),cast<U32>(base.height),1);
                if extent.width > device.adapter.image_limit || extent.height > device.adapter.image_limit {
                    return AkVkStatus(-1003,"Vulkan direct texture exceeds device image limit");
                }
                levels = cast<U32>(len(&t.levels));
                if t.raw { format = 37; }
                let bc: U32 = ak_bc_format(t,lib.policy.bc3,device.adapter.bc3);
                if bc != 0 { format = bc; }
            }
            let status: AkVkStatus = ak_vt_measure(api,device,&mut cache,extent,levels,format,&mut sizes[i]);
            if status.result != 0 { return status; }
            direct = saturating_add(direct,sizes[i]);
        }
        if !v.active {
            if direct > v.stats.limit { return AkVkStatus(-1003,"Vulkan direct texture budget exceeded"); }
            return ak_vk_ok();
        }
        let mut best: AkTileFootprint = zero<AkTileFootprint>();
        let mut fallback: AkTileFootprint = zero<AkTileFootprint>();
        let ceiling: U64 = ak_vt_auto_ceiling(&*v,lib.policy);
        let mut upload: U64 = 4194304;
        if lib.policy.upload_kb != 0 { upload = cast<U64>(lib.policy.upload_kb)*1024; }
        while threshold >= 64 {
            let mut plan: AkTileFootprint = ak_vt_estimate(lib,&sizes,&device.adapter,threshold);
            if plan.threshold != 0 && ak_vt_required(plan) <= ceiling {
                let status: AkVkStatus = ak_vt_measure_pool(api,device,&mut cache,&mut plan);
                if status.result != 0 { return status; }
                if ak_vt_prefer(&mut best,plan,v.stats.limit,upload) { break; }
            }
            if plan.threshold != 0 && (fallback.threshold == 0 || ak_vt_required(plan) < ak_vt_required(fallback)) {
                fallback = plan;
            }
            threshold = threshold/2;
        }
        if best.threshold == 0 {
            let required: U64 = ak_vt_required(fallback);
            if fallback.threshold == 0 || required > ceiling {
                ak_vt_report_fit(&*v,fallback,ceiling,false);
                if fallback.threshold == 0 { return AkVkStatus(-1003,"Vulkan VT page table or atlas exceeds device limits"); }
                return AkVkStatus(-1003,"Vulkan VT direct maps, page table and pinned mips cannot fit");
            }
            // Retain a bounded working set for streaming after reserving all
            // pinned tails. Do not allocate the entire automatic ceiling.
            let mut reserve: U64 = v.stats.limit/4;
            let demand: U64 = cast<U64>(fallback.pages)*67600;
            if reserve > demand { reserve = demand; }
            if reserve > ceiling-required { reserve = ceiling-required; }
            v.stats.limit = required+reserve;
            best = fallback;
            ak_vt_report_fit(&*v,best,ceiling,true);
        }
        v.threshold = best.threshold; v.minimum = best.minimum; v.bc = device.adapter.bc3;
        return ak_vk_ok();
    }

    fn ak_vt_address(slot: USize, columns: USize, x: USize, y: USize) -> U32 {
        return cast<U32>(1+x+(slot%columns)*130) | (cast<U32>(1+y+(slot/columns)*130) << 16);
    }

    // Terrain's packed ORM already supplies AO. Keep separate authored AO
    // and transparent materials on their original descriptor layouts.
    fn ak_vk_land_detail(m: AkMeshMaterial) -> Bool {
        return m.land_detail != 0 && !ak_material_blends(m.surface) &&
            (m.maps.images[2] == 0 || (m.maps.images[2] == m.maps.images[1] &&
            m.maps.images[2] == m.texture.index+2 && m.maps.images[3] == m.texture.index+3));
    }

    fn ak_vk_material_image(m: AkMeshMaterial, channel: USize) -> USize {
        if channel == 3 && ak_vk_land_detail(m) { return m.land_detail; }
        return ak_material_image(m,channel);
    }

    // Mips of 64x64 and below share one pinned slot. Pack the largest at
    // the left and stack the remaining levels on the right, with gutters.
    fn ak_vt_materials(v: &mut AkVkTiles, lib: &AkMeshLibrary) -> Bool {
        for i in 0..len(&lib.materials) {
            for j in 0..5 {
                let index: USize = ak_vk_material_image(lib.materials[i],j);
                if index >= len(&v.maps) { return false; }
                let mut meta: U32 = cast<U32>(v.maps[index].meta);
                if ak_material_clamp(lib.materials[i],j) { meta = meta | U32(0x80000000); }
                v.words[4+i*5+j] = meta;
            }
        }
        return true;
    }

    fn ak_vt_catalog(v: &mut AkVkTiles, lib: &AkMeshLibrary) -> Bool {
        resize(&mut v.pools,2);
        resize(&mut v.maps,len(&lib.textures));
        resize(&mut v.words,4+len(&lib.materials)*5);
        if v.threshold == 0 { v.threshold = ak_vt_threshold(lib.policy); }
        for i in 1..len(&lib.textures) {
            let texture: &AkTexture = &lib.textures[i];
            let levels: USize = len(&texture.levels);
            if levels == 0 || levels > 32 { return false; }
            if !ak_vt_paged(texture,lib.policy,v.threshold,v.bc) { continue; }
            let base: AkTextureLevel = texture.levels[0];
            let mut family: USize = 0;
            if texture.raw { family = 1; }
            let at: USize = len(&v.words);
            resize(&mut v.words,at+4+levels);
            v.words[at] = cast<U32>(base.width); v.words[at+1] = cast<U32>(base.height);
            v.words[at+2] = cast<U32>(levels);
            let mut tail: USize = levels;
            for j in 0..levels {
                let mip: AkTextureLevel = texture.levels[j];
                if mip.width == 0 || mip.height == 0 || mip.width > 65536 || mip.height > 65536 ||
                    mip.offset > len(&texture.pixels) || mip.width*mip.height > len(&texture.pixels)-mip.offset { return false; }
                if j != 0 {
                    let prev: AkTextureLevel = texture.levels[j-1];
                    if mip.width != ak_texture_down_size(prev.width) || mip.height != ak_texture_down_size(prev.height) { return false; }
                }
                if mip.width <= 64 && mip.height <= 64 {
                    if tail == levels { tail = j; }
                    continue;
                }
                let nx: USize = (mip.width+127)/128;
                let ny: USize = (mip.height+127)/128;
                if len(&v.pages)+nx*ny > 4194304 { return false; }
                v.words[at+4+j] = cast<U32>(len(&v.pages));
                for y in 0..ny {
                    for x in 0..nx { push(&mut v.pages,AkTilePage(i,j,x*128,y*128,0,0)); }
                }
                v.pools[family].demand = v.pools[family].demand+nx*ny;
            }
            if tail == levels || levels-tail > 7 { return false; }
            v.words[at+3] = cast<U32>(tail);
            v.maps[i] = AkTileMap(0,family,at,tail,v.pools[family].pinned);
            v.pools[family].pinned = v.pools[family].pinned+1;
            v.stats.virtual_count = v.stats.virtual_count+1;
        }
        if !ak_vt_materials(v,lib) { return false; }
        v.stats.pages = len(&v.pages);
        v.words[0] = cast<U32>(len(&v.words));
        v.words[1] = v.words[0]+cast<U32>(len(&v.pages));
        resize(&mut v.requests,(len(&v.pages)+31)/32);
        let length: USize = cast<USize>(v.words[1])+len(&v.requests);
        resize(&mut v.words,length);
        v.stats.table = cast<U64>(len(&v.words))*4;
        v.upload_limit = 4194304/67600;
        if lib.policy.upload_kb != 0 { v.upload_limit = lib.policy.upload_kb*1024/67600; }
        return v.upload_limit != 0;
    }

    fn ak_vt_pin(v: &mut AkVkTiles, lib: &AkMeshLibrary) -> Unit {
        for i in 1..len(&v.maps) {
            let m: AkTileMap = v.maps[i];
            if m.meta == 0 { continue; }
            let pool: &mut AkTilePool = &mut v.pools[m.pool];
            v.maps[i].physical = pool.physical;
            let mut y: USize = 0;
            for j in m.tail..len(&lib.textures[i].levels) {
                let mut x: USize = 0;
                if j > m.tail { x = 66; }
                v.words[m.meta+4+j] = ak_vt_address(m.top,pool.columns,x,y);
                if j > m.tail { y = y+lib.textures[i].levels[j].height+2; }
            }
            push(&mut pool.copies,AkTileCopy(i,m.tail,0,0,m.top,true));
        }
    }

    unsafe fn ak_vt_atlas(api: &AkVkApi, device: &AkVkDevice, pool: &mut AkTilePool, raw: Bool,
        budget: U64, images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> AkVkStatus {
        let edge: USize = ak_vt_edge(device.adapter.image_limit);
        let mut slots: USize = cast<USize>(budget/67600);
        if slots > edge*edge { slots = edge*edge; }
        let wanted: USize = pool.pinned+pool.demand;
        let smallest: VkExtent3D = ak_vt_floor(pool.pinned,edge);
        let floor_slots: USize = cast<USize>(smallest.width/130)*cast<USize>(smallest.height/130);
        let mut cache: Buffer<AkTileRequirement> = buffer<AkTileRequirement>(1);
        let mut format: U32 = 43;
        if raw { format = 37; }
        while slots > pool.pinned {
            // Fit a compact rectangle, accounting for the device's actual
            // allocation size. Avoid dropping the last row for prime counts.
            let mut width: USize = 1;
            let mut height: USize = 0;
            for x in 1..edge+1 {
                let mut y: USize = (wanted+x-1)/x;
                if y > edge { y = edge; }
                if y > slots/x { y = slots/x; }
                let area: USize = x*y;
                let best: USize = width*height;
                if (best < wanted && area > best) || (area >= wanted && area < best) ||
                    (area == best && x+y < width+height) { width = x; height = y; }
            }
            if width*height <= pool.pinned { break; }
            let extent: VkExtent3D = VkExtent3D(cast<U32>(width*130),cast<U32>(height*130),1);
            // Driver padding can consume multiple nominal slots. Downsize before
            // allocating memory and always try the preflight rectangle last.
            let mut bytes: U64 = 0;
            let measured: AkVkStatus = ak_vt_measure(api,device,&mut cache,extent,1,format,&mut bytes);
            if measured.result != 0 { return measured; }
            if bytes > budget {
                if width*height <= floor_slots { break; }
                let excess: USize = cast<USize>((bytes-budget+67599)/67600);
                slots = floor_slots;
                if width*height-floor_slots > excess { slots = width*height-excess; }
                continue;
            }
            let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut owner),extent,format,1,6,1);
            if status.result == 0 && resource_get(&owner).bytes <= budget {
                pool.columns = width;
                pool.physical = len(&*images);
                resize(&mut pool.owners,width*height-pool.pinned);
                push(images,move owner);
                return ak_vk_ok();
            }
            if status.result != 0 && status.result != -2 { return status; }
            if width*height <= floor_slots { break; }
            if status.result == -2 { slots = (width*height)/2; }
            else { slots = width*height-1; }
            if slots < floor_slots { slots = floor_slots; }
        }
        return AkVkStatus(-1003,"Vulkan texture budget cannot fit pinned mips and a streaming page");
    }

    // One owner per immutable direct image. The swap owns the cache across
    // both frame slots. Offscreen renderers own it inside their single frame.
    record AkVkImageKey repr(C) {
        stamp: AkTexStamp; width: U32; height: U32; levels: U32; format: U32; raw: Bool;
    }
    record AkVkImageEntry repr(C) {
        key: AkVkImageKey; users: U32; next: USize; uploaded: Bool;
    }
    record AkVkImageCache repr(C) {
        entries: Buffer<AkVkImageEntry>; owners: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>;
        shared: AkPerfMemory;
    }

    fn ak_vk_direct_format(t: &AkTexture, bc3: Bool, supported: Bool) -> U32 {
        let format: U32 = ak_bc_format(t,bc3,supported);
        if format != 0 { return format; }
        if t.raw { return 37; }
        return 43;
    }

    fn ak_vk_image_key(lib: &AkMeshLibrary, i: USize, bc3: Bool) -> AkVkImageKey {
        if i == 0 { return AkVkImageKey(AkTexStamp(0,0),1,1,1,43,false); }
        let t: &AkTexture = &lib.textures[i];
        let base: AkTextureLevel = t.levels[0];
        let format: U32 = ak_vk_direct_format(t,lib.policy.bc3,bc3);
        return AkVkImageKey(ak_texture_stamp(t),cast<U32>(base.width),cast<U32>(base.height),cast<U32>(len(&t.levels)),format,t.raw);
    }

    fn ak_vk_key_equal(a: AkVkImageKey, b: AkVkImageKey) -> Bool {
        return a.stamp.a == b.stamp.a && a.stamp.b == b.stamp.b && a.width == b.width &&
            a.height == b.height && a.levels == b.levels && a.format == b.format && a.raw == b.raw;
    }

    fn ak_vk_image_bucket(key: AkVkImageKey, n: USize) -> USize {
        return cast<USize>((key.stamp.a ^ key.stamp.b) % cast<U64>(n));
    }

    fn ak_vk_cache_take(cache: &mut AkVkImageCache) -> AkVkImageCache { return move *cache; }

    fn ak_vk_cache_ready(cache: &AkVkImageCache, v: &mut AkVkTiles) -> Unit {
        for i in 0..len(&v.direct) {
            if cache.entries[v.direct[i]-1].uploaded { v.ready[i] = 1; }
        }
    }

    // Only publish after a successful submit. All readers use the same
    // ordered graphics queue, including the first draw of the second slot.
    fn ak_vk_cache_submitted(cache: &mut AkVkImageCache, v: &AkVkTiles) -> Unit {
        for i in 0..len(&v.direct) { cache.entries[v.direct[i]-1].uploaded = true; }
    }

    unsafe fn ak_vk_cache_bind(api: &AkVkApi, device: &AkVkDevice, lib: &AkMeshLibrary, v: &mut AkVkTiles,
        images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>, cache: &mut AkVkImageCache, bit: U32) -> AkVkStatus {
        let n: USize = len(&cache.entries)*2+1;
        let mut heads: Buffer<USize> = buffer<USize>(n);
        // The caller retired this slot's fence. Retain all other slots,
        // even while a streaming update reorders or removes source indices.
        for i in 0..len(&cache.entries) {
            let item: &mut AkVkImageEntry = &mut cache.entries[i];
            if item.users == 0 { continue; }
            item.users = item.users & (U32(4294967295) ^ bit);
            let bucket: USize = ak_vk_image_bucket(item.key,n);
            item.next = heads[bucket];
            heads[bucket] = i+1;
        }
        resize(&mut v.direct,0);
        v.stats.reused_images = 0;
        v.stats.new_images = 0;
        resize(&mut v.keys,len(&lib.textures));
        for i in 0..len(&lib.textures) {
            let key: AkVkImageKey = ak_vk_image_key(lib,i,device.adapter.bc3);
            v.keys[i] = key;
            if v.active && v.maps[i].meta != 0 { continue; }
            if v.active { v.maps[i].physical = len(&v.direct); }
            let mut cursor: USize = heads[ak_vk_image_bucket(key,n)];
            while cursor != 0 {
                let item: &mut AkVkImageEntry = &mut cache.entries[cursor-1];
                if (item.users & bit) == 0 && ak_vk_key_equal(item.key,key) {
                    item.users = item.users | bit;
                    break;
                }
                cursor = item.next;
            }
            push(&mut v.direct,cursor);
        }
        // Release retired misses before allocating replacements. This bounds
        // peak memory during a reload and avoids growing a historical cache.
        cache.shared = zero<AkPerfMemory>();
        for i in 0..len(&cache.entries) {
            if cache.entries[i].users == 0 {
                cache.owners[i] = ak_vk_memory_owner(api,device);
            } else if cache.entries[i].users == 3 {
                ak_vk_prof_allocation(&mut cache.shared,resource_get(&cache.owners[i]));
            }
        }
        let mut hole: USize = 0;
        let mut position: USize = 0;
        resize(&mut v.ready,len(&v.direct));
        for i in 0..len(&lib.textures) {
            if v.active && v.maps[i].meta != 0 { continue; }
            v.ready[position] = 0;
            let key: AkVkImageKey = v.keys[i];
            if v.direct[position] == 0 {
                let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
                let extent: VkExtent3D = VkExtent3D(key.width,key.height,1);
                let status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut owner),extent,key.format,key.levels,6,1);
                if status.result != 0 { return status; }
                while hole < len(&cache.entries) && cache.entries[hole].users != 0 { hole = hole+1; }
                let item: AkVkImageEntry = AkVkImageEntry(key,bit,0,false);
                if hole == len(&cache.entries) {
                    push(&mut cache.entries,item);
                    push(&mut cache.owners,move owner);
                } else {
                    cache.entries[hole] = item;
                    cache.owners[hole] = move owner;
                }
                v.direct[position] = hole+1;
                v.stats.new_images = v.stats.new_images+1;
                hole = hole+1;
            } else { v.stats.reused_images = v.stats.reused_images+1; }
            let id: USize = v.direct[position]-1;
            let mut alias: AkVkMemory = *resource_get(&cache.owners[id]);
            alias.borrowed = true;
            let lease: Resource<AkVkMemory,ak_vk_memory_destroy> = resource(move alias);
            if v.warm { images[position] = move lease; }
            else {
                v.stats.bytes = v.stats.bytes+resource_get(&lease).bytes;
                if v.active { push(&mut v.levels,key.levels); }
                push(images,move lease);
            }
            position = position+1;
        }
        ak_vk_cache_ready(&*cache,v);
        return ak_vk_ok();
    }

    // Keep an atlas only when every footprint and colour family still fits
    // its original slot. Source edits invalidate pages for that map only.
    fn ak_vt_compatible(v: &AkVkTiles, lib: &AkMeshLibrary, bc: Bool) -> Bool {
        if !v.active || v.unsubmitted || len(&lib.textures) != len(&v.keys) || len(&lib.materials) != v.materials ||
            lib.policy.texture_mb != v.budget_mb || lib.policy.virtual_mode != v.mode ||
            lib.policy.upload_kb != v.upload_kb || lib.policy.bc3 != v.compress { return false; }
        for i in 1..len(&lib.textures) {
            let t: &AkTexture = &lib.textures[i];
            let key: AkVkImageKey = v.keys[i];
            if len(&t.levels) != cast<USize>(key.levels) || t.levels[0].width != cast<USize>(key.width) ||
                t.levels[0].height != cast<USize>(key.height) || t.raw != key.raw ||
                ak_vt_paged(t,lib.policy,v.threshold,bc) != (v.maps[i].meta != 0) ||
                ak_vk_direct_format(t,lib.policy.bc3,bc) != key.format { return false; }
        }
        return true;
    }

    fn ak_vt_invalidate(v: &mut AkVkTiles, lib: &AkMeshLibrary) -> Unit {
        let mut dirty: Buffer<U8> = buffer<U8>(len(&v.keys));
        for i in 1..len(&v.maps) {
            let map: AkTileMap = v.maps[i];
            if map.meta == 0 { continue; }
            let stamp: AkTexStamp = ak_texture_stamp(&lib.textures[i]);
            if stamp.a == v.keys[i].stamp.a && stamp.b == v.keys[i].stamp.b { continue; }
            dirty[i] = 1;
            push(&mut v.repin,i);
        }
        if len(&v.repin) == 0 { return; }
        for i in 0..len(&v.pages) {
            let page: AkTilePage = v.pages[i];
            if page.slot == 0 || dirty[page.source] == 0 { continue; }
            let pool: &mut AkTilePool = &mut v.pools[v.maps[page.source].pool];
            pool.owners[page.slot-1-pool.pinned] = 0;
            v.words[cast<USize>(v.words[0])+i] = 0;
            v.pages[i].slot = 0;
            v.stats.resident = v.stats.resident-1;
        }
    }

    unsafe fn ak_vt_open(api: &AkVkApi, device: &AkVkDevice, lib: &AkMeshLibrary, v: &mut AkVkTiles,
        table: &mut Resource<AkVkMemory,ak_vk_memory_destroy>, images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>,
        canvas: Bool, slots: USize, cache: &mut AkVkImageCache, bit: U32) -> AkVkStatus {
        *v = zero<AkVkTiles>();
        v.slots = slots;
        v.budget_mb = lib.policy.texture_mb; v.upload_kb = lib.policy.upload_kb;
        v.materials = len(&lib.materials); v.mode = lib.policy.virtual_mode; v.compress = lib.policy.bc3;
        v.stats = ak_vt_budget(&device.memory,lib.policy,slots);
        for i in 1..len(&lib.textures) { v.stats.source = v.stats.source+cast<U64>(len(&lib.textures[i].pixels))*4; }
        v.active = ak_vt_device_wanted(lib,canvas,device,slots);
        if v.active || (!canvas && lib.policy.texture_mb != 0) {
            let checked: AkVkStatus = ak_vt_prepare(api,device,lib,v);
            if checked.result != 0 { return checked; }
        }
        if !v.active {
            if ak_vk_max_texture(lib) > device.adapter.image_limit {
                return AkVkStatus(-1003,"Vulkan texture exceeds device image limit");
            }
            let status: AkVkStatus = ak_vk_cache_bind(api,device,lib,v,images,cache,bit);
            if status.result != 0 { return status; }
            if !canvas && lib.policy.texture_mb != 0 && v.stats.bytes > v.stats.limit {
                return AkVkStatus(-1003,"Vulkan direct texture budget exceeded");
            }
            return ak_vk_ok();
        }
        if !ak_vt_catalog(v,lib) || v.stats.table > cast<U64>(device.adapter.storage_range) {
            return AkVkStatus(-1003,"Vulkan virtual page table limits");
        }
        let init: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(table),v.stats.table,0x23,false);
        if init.result != 0 { return init; }
        v.stats.bytes = resource_get(&*table).bytes;
        let direct: AkVkStatus = ak_vk_cache_bind(api,device,lib,v,images,cache,bit);
        if direct.result != 0 { return direct; }
        for i in 0..2 {
            if v.pools[i].demand == 0 { continue; }
            if v.stats.bytes >= v.stats.limit { return AkVkStatus(-1003,"Vulkan virtual texture pool exhausted"); }
            let mut available: U64 = v.stats.limit-v.stats.bytes;
            if i == 0 && v.pools[1].demand > 0 {
                let first: U64 = v.minimum[0];
                let second: U64 = v.minimum[1];
                if available < first+second { return AkVkStatus(-1003,"Vulkan color and data mip tails exceed budget"); }
                available = first+(available-first-second)*cast<U64>(v.pools[0].demand)/cast<U64>(len(&v.pages));
            }
            let result: AkVkStatus = ak_vt_atlas(api,device,&mut v.pools[i],i!=0,available,images);
            if result.result != 0 { return result; }
            v.stats.bytes = v.stats.bytes+resource_get(&images[v.pools[i].physical]).bytes;
            v.stats.capacity = v.stats.capacity+len(&v.pools[i].owners);
            push(&mut v.levels,U32(1));
        }
        ak_vt_pin(v,lib);
        return ak_vk_ok();
    }

    fn ak_vt_request(v: &mut AkVkTiles, page: USize) -> Unit {
        let p: AkTilePage = v.pages[page];
        v.pages[page].touched = v.clock;
        v.stats.requests = v.stats.requests+1;
        if p.slot != 0 { v.stats.hits = v.stats.hits+1; }
        else { push(&mut v.pending,cast<U32>(page)); }
    }

    // Mark all hits before choosing victims. Never displace a page requested
    // by this frame. A clock sweep prefers owners unseen for two turns.
    fn ak_vt_place(v: &mut AkVkTiles, page: USize) -> Bool {
        let p: AkTilePage = v.pages[page];
        let pool: &mut AkTilePool = &mut v.pools[v.maps[p.source].pool];
        if pool.blocked { return false; }
        let count: USize = len(&pool.owners);
        let mut fallback: USize = count;
        let mut selected: USize = count;
        for i in 0..count {
            let at: USize = (pool.cursor+i)%count;
            let owner: USize = cast<USize>(pool.owners[at]);
            if owner == 0 { selected = at; break; }
            let touched: U64 = v.pages[owner-1].touched;
            if touched == v.clock { continue; }
            if touched+1 < v.clock { selected = at; break; }
            if fallback == count { fallback = at; }
        }
        if selected == count { selected = fallback; }
        if selected == count { pool.blocked = true; return false; }
        let prior: USize = cast<USize>(pool.owners[selected]);
        let base: USize = cast<USize>(v.words[0]);
        if prior != 0 {
            v.words[base+prior-1] = 0;
            v.pages[prior-1].slot = 0;
            v.stats.evictions = v.stats.evictions+1;
        } else { v.stats.resident = v.stats.resident+1; }
        pool.cursor = (selected+1)%count;
        pool.owners[selected] = cast<U32>(page+1);
        let slot: USize = pool.pinned+selected;
        v.pages[page].slot = slot+1;
        v.words[base+page] = ak_vt_address(slot,pool.columns,0,0);
        push(&mut pool.copies,AkTileCopy(p.source,p.mip,p.x,p.y,slot,false));
        return true;
    }

    // Scheduling changes the CPU page table before encoding can fail. Keep
    // the exact copies for retries until the queue accepts that table.
    fn ak_vt_prepare_upload(v: &mut AkVkTiles, snapshot: Bool, bias: F32) -> Unit {
        if v.unsubmitted { return; }
        ak_vt_schedule(v,snapshot,bias);
        v.unsubmitted = true;
    }

    fn ak_vt_schedule(v: &mut AkVkTiles, snapshot: Bool, bias: F32) -> Unit {
        v.clock = v.clock+1;
        v.stats.requests = 0; v.stats.hits = 0; v.stats.evictions = 0; v.stats.streamed = 0;
        v.stats.pressure = false; v.stats.uploaded = 0;
        v.refine = false;
        v.words[3] = cast<U32>((v.clock-1)%16);
        resize(&mut v.pending,0);
        for i in 0..2 {
            v.pools[i].blocked = false;
            if v.clock > 1 { resize(&mut v.pools[i].copies,0); }
        }
        for i in 0..len(&v.repin) {
            let source: USize = v.repin[i];
            let map: AkTileMap = v.maps[source];
            push(&mut v.pools[map.pool].copies,AkTileCopy(source,map.tail,0,0,map.top,true));
        }
        resize(&mut v.repin,0);
        if snapshot && v.clock == 1 {
            // A one-shot capture has no prior feedback. Prime complete mip
            // levels coarse to fine within the same transfer budget.
            for j in 0..len(&v.pages) { ak_vt_request(v,j); }
        } else {
            for i in 0..len(&v.requests) {
                let mut mask: U32 = v.requests[i];
                let mut page: USize = i*32;
                while mask != 0 && page < len(&v.pages) {
                    if (mask & 1) != 0 { ak_vt_request(v,page); }
                    page = page+1;
                    mask = mask >> 1;
                }
                v.requests[i] = 0;
            }
        }
        v.stats.missed = len(&v.pending);
        // A missing trilinear pair benefits more from its coarser page:
        // it supplies the entire footprint until the finer tiles arrive.
        let mut coarsest: USize = 0;
        for i in 0..len(&v.pending) {
            let mip: USize = v.pages[cast<USize>(v.pending[i])].mip;
            if mip > coarsest { coarsest = mip; }
        }
        for step in 0..coarsest+1 {
            if v.stats.streamed == v.upload_limit { break; }
            for i in 0..len(&v.pending) {
                if v.stats.streamed == v.upload_limit { break; }
                let page: USize = cast<USize>(v.pending[i]);
                if v.pages[page].mip != coarsest-step { continue; }
                if ak_vt_place(v,page) { v.stats.streamed = v.stats.streamed+1; }
                else { v.stats.pressure = true; }
            }
        }
        v.stats.queued = v.stats.missed-v.stats.streamed;
        if !snapshot && v.stats.pressure && v.floor_mip < 8 {
            v.floor_mip = v.floor_mip+1;
            v.quiet = 0;
        } else if v.stats.missed == 0 && v.stats.requests*5 < v.stats.capacity && v.floor_mip != 0 {
            v.quiet = v.quiet+1;
            if v.quiet >= 90 { v.floor_mip = v.floor_mip-1; v.quiet = 0; }
        } else { v.quiet = 0; }
        let shift: F32 = ak_geo_max_scalar(bias,cast<F32>(v.floor_mip));
        v.stats.bias_half = cast<USize>(floor(shift*2.0));
        v.words[2] = bits(shift);
        for i in 0..2 { v.stats.uploaded = v.stats.uploaded+cast<U64>(len(&v.pools[i].copies))*67600; }
    }

    fn ak_vt_plan(v: &mut AkVkTiles, lib: &AkMeshLibrary, scene: &AkVkScene, first: Bool) -> AkVkUpload {
        let mut plan: AkVkUpload = ak_vk_upload_plan(scene,lib,true,false);
        if first {
            resize(&mut plan.offsets,len(&lib.textures));
            plan.offsets[0] = plan.size;
            if len(&v.ready) != 0 && v.ready[0] != 0 { plan.offsets[0] = ak_vk_no_copy(); }
            plan.size = plan.size+4;
            for i in 1..len(&lib.textures) {
                if v.maps[i].meta != 0 { continue; }
                let physical: USize = v.maps[i].physical;
                if physical < len(&v.ready) && v.ready[physical] != 0 { plan.offsets[i] = ak_vk_no_copy(); continue; }
                plan.offsets[i] = plan.size;
                plan.size = plan.size+cast<U64>(len(&lib.textures[i].pixels))*4;
            }
        }
        v.data_offset = plan.size;
        v.feedback_offset = v.data_offset+cast<U64>(v.words[1])*4;
        plan.size = plan.size+v.stats.table+v.stats.uploaded;
        return move plan;
    }

    fn ak_vt_shadow_space(v: &mut AkVkTiles, plan: &mut AkVkUpload, extra: U64) -> Unit {
        // Shadow and local-light tables extend the light block before all texture data.
        for i in 0..len(&plan.offsets) {
            if plan.offsets[i] != 0 && plan.offsets[i] != ak_vk_no_copy() { plan.offsets[i] = plan.offsets[i]+extra; }
        }
        v.data_offset = v.data_offset+extra;
        v.feedback_offset = v.feedback_offset+extra;
    }

    fn ak_vt_texel(rgba: U32, linear: &Array<F32,256>) -> U32 {
        let a: U32 = rgba >> 24;
        if a == 255 { return rgba; }
        if a == 0 { return 0; }
        let color: AkVec3 = ak_texture_unpack(rgba,linear).color;
        return ak_image_rgba(ak_texture_srgb(color.x),ak_texture_srgb(color.y),ak_texture_srgb(color.z),a);
    }

    unsafe fn ak_vt_copy_tile(dst: &mut ForeignBuffer<U32>, lib: &AkMeshLibrary, copy: AkTileCopy) -> Unit {
        let texture: &AkTexture = &lib.textures[copy.source];
        let mut end: USize = copy.mip+1;
        if copy.tail { end = len(&texture.levels); }
        let mut origin: USize = 0;
        for level in copy.mip..end {
            let m: AkTextureLevel = texture.levels[level];
            let mut width: USize = m.width-copy.x;
            let mut height: USize = m.height-copy.y;
            if width > 128 { width = 128; }
            if height > 128 { height = 128; }
            for y in 0..height+2 {
                let row: USize = m.offset+((copy.y+m.height+y-1)%m.height)*m.width;
                let mut col: USize = (copy.x+m.width-1)%m.width;
                let at: USize = origin+y*130;
                for x in 0..width+2 {
                    let rgba: U32 = texture.pixels[row+col];
                    if (rgba >> 24) == 255 { dst[at+x] = rgba; }
                    else { dst[at+x] = ak_vt_texel(rgba,&lib.linear); }
                    col = col+1;
                    if col == m.width { col = 0; }
                }
            }
            if level == copy.mip { origin = 66; }
            else { origin = origin+(height+2)*130; }
        }
    }

    unsafe fn ak_vt_stage(api: &AkVkApi, v: &AkVkTiles, storage: &AkVkMemory, lib: &AkMeshLibrary) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,storage);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        ak_vt_stage_write(v,resource_get(&owner).address_,lib);
        return ak_vk_mapped_sync(api,storage,false);
    }

    unsafe fn ak_vt_stage_write(v: &AkVkTiles, mapped: OpaqueHandle, lib: &AkMeshLibrary) -> Unit {
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        let start: USize = cast<USize>(v.data_offset);
        let mut table: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr_offset(base,start))),len(&v.words));
        for i in 0..len(&v.words) { table[i] = v.words[i]; }
        let mut at: USize = start+len(&v.words)*4;
        for i in 0..2 {
            for j in 0..len(&v.pools[i].copies) {
                let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr_offset(base,at))),16900);
                ak_vt_copy_tile(&mut dst,lib,v.pools[i].copies[j]);
                at = at+67600;
            }
        }
    }

    unsafe fn ak_vt_record(api: &AkVkApi, cmd: OpaqueHandle, v: &AkVkTiles, table: OpaqueHandle, staging: OpaqueHandle,
        images: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> Unit {
        let mut scratch: Buffer<VkBufferImageCopy> = buffer<VkBufferImageCopy>(0);
        ak_vt_record_regions(api,cmd,v,table,staging,images,&mut scratch);
    }

    unsafe fn ak_vt_record_regions(api: &AkVkApi, cmd: OpaqueHandle, v: &AkVkTiles, table: OpaqueHandle, staging: OpaqueHandle,
        images: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>, regions: &mut Buffer<VkBufferImageCopy>) -> Unit {
        let block: VkBufferCopy = VkBufferCopy(v.data_offset,0,v.stats.table);
        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,staging,table,1,as_raw(borrowed_ptr(&block)));
        let mut at: U64 = v.data_offset+v.stats.table;
        for i in 0..2 {
            let pool: &AkTilePool = &v.pools[i];
            if len(&pool.copies) == 0 { continue; }
            if len(regions) < len(&pool.copies) { resize(regions,len(&pool.copies)); }
            for j in 0..len(&pool.copies) {
                let slot: USize = pool.copies[j].slot;
                let pos: VkOffset3D = VkOffset3D(cast<I32>((slot%pool.columns)*130),cast<I32>((slot/pool.columns)*130),0);
                regions[j] = VkBufferImageCopy(at,0,0,VkImageSubresourceLayers(1,0,0,1),pos,VkExtent3D(130,130,1));
                at = at+67600;
            }
            call_trusted(vkCmdCopyBufferToImage,api.cmdCopyBufferToImage,cmd,staging,resource_get(&images[pool.physical]).image,7,
                cast<U32>(len(&pool.copies)),data(regions));
        }
    }

    unsafe fn ak_vt_feedback(api: &AkVkApi, v: &mut AkVkTiles, staging: &AkVkMemory) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        return ak_vt_mapped_feedback(v,resource_get(&owner).address_);
    }

    unsafe fn ak_vt_mapped_feedback(v: &mut AkVkTiles, mapped: OpaqueHandle) -> AkVkStatus {
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        let ptr: Ptr<U8> = ptr_offset(base,cast<USize>(v.feedback_offset));
        let src: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr)),len(&v.requests));
        let base_: USize = cast<USize>(v.words[0]);
        for i in 0..len(&v.requests) {
            let mut mask: U32 = src[i];
            v.requests[i] = mask;
            let mut page: USize = i*32;
            while !v.refine && mask != 0 && page < len(&v.pages) {
                if (mask & 1) != 0 && v.words[base_+page] == 0 { v.refine = true; }
                mask = mask >> 1;
                page = page+1;
            }
        }
        return ak_vk_ok();
    }
}
