module ak.vk_tiles
import ak.vk_scene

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
        active: Bool; refine: Bool; quiet: USize; floor_mip: USize; slots: USize; clock: U64; upload_limit: USize; data_offset: U64; feedback_offset: U64;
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
        packet.words[3113] = bits(F32(1.5)+cast<F32>(q.level)*0.875);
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

    fn ak_vt_wanted(lib: &AkMeshLibrary, canvas: Bool, supported: Bool) -> Bool {
        if canvas || !supported || lib.policy.virtual_mode == 2 { return false; }
        let limit: USize = ak_vt_threshold(lib.policy);
        for i in 1..len(&lib.textures) {
            if len(&lib.textures[i].levels) == 0 { continue; }
            let m: AkTextureLevel = lib.textures[i].levels[0];
            if m.width > limit || m.height > limit { return true; }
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

    fn ak_vt_address(slot: USize, columns: USize, x: USize, y: USize) -> U32 {
        return cast<U32>(1+x+(slot%columns)*130) | (cast<U32>(1+y+(slot/columns)*130) << 16);
    }

    // Mips of 64x64 and below share one pinned slot. Pack the largest at
    // the left and stack the remaining levels on the right, with gutters.
    fn ak_vt_catalog(v: &mut AkVkTiles, lib: &AkMeshLibrary) -> Bool {
        resize(&mut v.pools,2);
        resize(&mut v.maps,len(&lib.textures));
        resize(&mut v.words,4+len(&lib.materials)*5);
        let limit: USize = ak_vt_threshold(lib.policy);
        for i in 1..len(&lib.textures) {
            let texture: &AkTexture = &lib.textures[i];
            let levels: USize = len(&texture.levels);
            if levels == 0 || levels > 32 { return false; }
            let base: AkTextureLevel = texture.levels[0];
            if texture.options.codec != 0 || texture.options.point || texture.options.single || (base.width <= limit && base.height <= limit) { continue; }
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
        for i in 0..len(&lib.materials) {
            for j in 0..5 {
                let index: USize = ak_material_image(lib.materials[i],j);
                if index >= len(&v.maps) { return false; }
                let mut meta: U32 = cast<U32>(v.maps[index].meta);
                if ak_material_clamp(lib.materials[i],j) { meta = meta | U32(0x80000000); }
                v.words[4+i*5+j] = meta;
            }
        }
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
        let mut edge: USize = cast<USize>(device.adapter.image_limit)/130;
        if edge > 126 { edge = 126; }
        let mut slots: USize = cast<USize>(budget/67600);
        if slots > edge*edge { slots = edge*edge; }
        let wanted: USize = pool.pinned+pool.demand;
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
            if status.result == -2 { slots = (width*height)/2; }
            else { slots = width*height-1; }
        }
        return AkVkStatus(-1003,"Vulkan texture budget cannot fit pinned mips and a streaming page");
    }

    unsafe fn ak_vt_open(api: &AkVkApi, device: &AkVkDevice, lib: &AkMeshLibrary, v: &mut AkVkTiles,
        table: &mut Resource<AkVkMemory,ak_vk_memory_destroy>, images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>,
        canvas: Bool, slots: USize) -> AkVkStatus {
        *v = zero<AkVkTiles>();
        v.slots = slots;
        v.stats = ak_vt_budget(&device.memory,lib.policy,slots);
        for i in 1..len(&lib.textures) { v.stats.source = v.stats.source+cast<U64>(len(&lib.textures[i].pixels))*4; }
        v.active = ak_vt_wanted(lib,canvas,device.adapter.feedback);
        if !v.active {
            if ak_vk_max_texture(lib) > device.adapter.image_limit {
                return AkVkStatus(-1003,"Vulkan texture exceeds device image limit");
            }
            let status: AkVkStatus = ak_vk_texture_images(api,device,lib,images);
            if status.result != 0 { return status; }
            for i in 0..len(&*images) { v.stats.bytes = v.stats.bytes+resource_get(&images[i]).bytes; }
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
        for i in 0..len(&lib.textures) {
            if v.maps[i].meta != 0 { continue; }
            let mut size: VkExtent3D = VkExtent3D(1,1,1);
            let mut levels: U32 = 1;
            let mut format: U32 = 43;
            if i != 0 {
                let m: AkTextureLevel = lib.textures[i].levels[0];
                size = VkExtent3D(cast<U32>(m.width),cast<U32>(m.height),1);
                levels = cast<U32>(len(&lib.textures[i].levels));
                if lib.textures[i].raw { format = 37; }
                let bc: U32 = ak_bc_format(&lib.textures[i],lib.policy.bc3,device.adapter.bc3); if bc != 0 { format = bc; }
            }
            v.maps[i].physical = len(&*images);
            let mut image: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut image),size,format,levels,6,1);
            if status.result != 0 { return status; }
            v.stats.bytes = v.stats.bytes+resource_get(&image).bytes;
            push(&mut v.levels,levels); push(images,move image);
        }
        for i in 0..2 {
            if v.pools[i].demand == 0 { continue; }
            if v.stats.bytes >= v.stats.limit { return AkVkStatus(-1003,"Vulkan virtual texture pool exhausted"); }
            let mut available: U64 = v.stats.limit-v.stats.bytes;
            if i == 0 && v.pools[1].demand > 0 {
                let first: U64 = cast<U64>(v.pools[0].pinned+1)*67600;
                let second: U64 = cast<U64>(v.pools[1].pinned+1)*67600;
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
            plan.size = plan.size+4;
            for i in 1..len(&lib.textures) {
                if v.maps[i].meta != 0 { continue; }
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
            if plan.offsets[i] != 0 { plan.offsets[i] = plan.offsets[i]+extra; }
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
        let base: Ptr<U8> = handle_ptr<U8>(resource_get(&owner).address_);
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
        return ak_vk_mapped_sync(api,storage,false);
    }

    unsafe fn ak_vt_record(api: &AkVkApi, cmd: OpaqueHandle, v: &AkVkTiles, table: OpaqueHandle, staging: OpaqueHandle,
        images: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> Unit {
        let block: VkBufferCopy = VkBufferCopy(v.data_offset,0,v.stats.table);
        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,staging,table,1,as_raw(borrowed_ptr(&block)));
        let mut at: U64 = v.data_offset+v.stats.table;
        for i in 0..2 {
            let pool: &AkTilePool = &v.pools[i];
            if len(&pool.copies) == 0 { continue; }
            let mut regions: Buffer<VkBufferImageCopy> = buffer<VkBufferImageCopy>(len(&pool.copies));
            for j in 0..len(&pool.copies) {
                let slot: USize = pool.copies[j].slot;
                let pos: VkOffset3D = VkOffset3D(cast<I32>((slot%pool.columns)*130),cast<I32>((slot/pool.columns)*130),0);
                regions[j] = VkBufferImageCopy(at,0,0,VkImageSubresourceLayers(1,0,0,1),pos,VkExtent3D(130,130,1));
                at = at+67600;
            }
            call_trusted(vkCmdCopyBufferToImage,api.cmdCopyBufferToImage,cmd,staging,resource_get(&images[pool.physical]).image,7,
                cast<U32>(len(&regions)),data(&regions));
        }
    }

    unsafe fn ak_vt_feedback(api: &AkVkApi, v: &mut AkVkTiles, staging: &AkVkMemory) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        let base: Ptr<U8> = handle_ptr<U8>(resource_get(&owner).address_);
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
