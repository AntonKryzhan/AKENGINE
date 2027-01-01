module ak.vk_sun
import ak.vk_tiles
import ak.vk_compute
import ak.vk_shadow_shaders

native {
    record AkSunGrid repr(C) { x: F32; y: F32; pitch: F32; side: USize; }
    record AkSunTile repr(C) {
        key: U64; slot: USize; objects: USize; receiver: Bool; dynamic: Bool;
        begin: USize; end: USize; cursor: USize; update: Bool;
    }
    record AkSunBatch repr(C) { first: USize; count: USize; list: USize; instances: U32; next: USize; }
    record AkSunSaved repr(C) { key: U64; slot: USize; }
    record AkSunBox repr(C) { left: USize; right: USize; top: USize; bottom: USize; }
    record AkSunProjection repr(C) {
        x: F32; y: F32; rx: F32; ry: F32; boxes: Array<U32,4>;
    }
    record AkSunCache repr(C) {
        horizon: Bool; horizon_row: U32; ridge_valid: Bool; ridge: Array<AkSunTile,3>;
        projected: Buffer<AkSunProjection>;
        initialized: Bool; trace: Bool; refine: Bool; cell: AkWorldCell; basis: U64;
        grid: Array<AkSunGrid,4>; previous: Array<AkSunGrid,4>;
        saved: Buffer<AkSunSaved>; feedback: Array<U32,24>; source: U64; destination: U64;
        tiles: Buffer<AkSunTile>; dirty: Buffer<U32>; batches: Buffer<AkSunBatch>; words: Buffer<U32>;
        face_keys: Buffer<U64>; face_cell: AkWorldCell; face_rows: U32; spare_frames: USize;
        stats: AkPerfShadows; extent: VkExtent2D;
    }

    fn ak_shadow_option(name: Slice<U8>) -> U32 {
        if ak_text_equal(name,utf8_bytes("--no-shadows")) { return 1; }
        if ak_text_equal(name,utf8_bytes("--no-pcss")) { return 2; }
        if ak_text_equal(name,utf8_bytes("--no-contact-shadows")) { return 3; }
        if ak_text_equal(name,utf8_bytes("--no-shadow-cache")) { return 4; }
        if ak_text_equal(name,utf8_bytes("--shadow-pages")) { return 5; }
        if ak_text_equal(name,utf8_bytes("--local-shadow-faces")) { return 6; }
        if ak_text_equal(name,utf8_bytes("--volume-slices")) { return 7; }
        if ak_text_equal(name,utf8_bytes("--no-local-shadows")) { return 8; }
        if ak_text_equal(name,utf8_bytes("--no-clustered")) { return 9; }
        if ak_text_equal(name,utf8_bytes("--no-volumetrics")) { return 10; }
        if ak_text_equal(name,utf8_bytes("--forward-plus")) { return 11; }
        if ak_text_equal(name,utf8_bytes("--irradiance-probes")) { return 12; }
        if ak_text_equal(name,utf8_bytes("--reflection-probes")) { return 13; }
        if ak_text_equal(name,utf8_bytes("--ddgi")) { return 14; }
        if ak_text_equal(name,utf8_bytes("--no-probe-denoise")) { return 15; }
        if ak_text_equal(name,utf8_bytes("--probe-spacing")) { return 16; }
        if ak_text_equal(name,utf8_bytes("--probe-budget")) { return 17; }
        if ak_text_equal(name,utf8_bytes("--rt-shadows")) { return 18; }
        if ak_text_equal(name,utf8_bytes("--rt-reflections")) { return 19; }
        if ak_text_equal(name,utf8_bytes("--rt")) { return 20; }
        if ak_text_equal(name,utf8_bytes("--rt-distance")) { return 21; }
        if ak_text_equal(name,utf8_bytes("--rtgi")) { return 22; }
        if ak_text_equal(name,utf8_bytes("--rtgi-rays")) { return 23; }
        if ak_text_equal(name,utf8_bytes("--rtgi-history")) { return 24; }
        if ak_text_equal(name,utf8_bytes("--no-restir")) { return 25; }
        if ak_text_equal(name,utf8_bytes("--no-svgf")) { return 26; }
        return 0;
    }

    fn ak_shadow_parse(p: &mut AkGpuPolicy, option: U32, cursor: &mut USize) -> Bool {
        if option == 1 && !p.no_shadows { p.no_shadows = true; return true; }
        if option == 2 && !p.no_pcss { p.no_pcss = true; return true; }
        if option == 3 && !p.no_contact { p.no_contact = true; return true; }
        if option == 4 && !p.no_shadow_cache { p.no_shadow_cache = true; return true; }
        if option == 8 && !p.no_local { p.no_local = true; return true; }
        if option == 9 && !p.no_grid { p.no_grid = true; return true; }
        if option == 10 && !p.no_volume { p.no_volume = true; return true; }
        if option == 11 && !p.forward_plus { p.forward_plus = true; return true; }
        if option >= 12 && option <= 14 {
            let mask: U32 = option-11;
            if (p.probes & mask) != 0 { return false; }
            p.probes = p.probes | mask;
            return true;
        }
        if option >= 18 && option <= 20 {
            let mask: U32 = option-17;
            if (p.rays & mask) != 0 { return false; }
            p.rays = p.rays | mask;
            return true;
        }
        if option == 22 && (p.rays & 4) == 0 { p.rays = p.rays | 4; return true; }
        if option == 25 && !p.no_restir { p.no_restir = true; return true; }
        if option == 26 && !p.no_svgf { p.no_svgf = true; return true; }
        if option == 15 && !p.raw_probes { p.raw_probes = true; return true; }
        if ((option < 5 || option > 7) && option != 16 && option != 17 && option != 21 && option != 23 && option != 24) || *cursor >= os_arg_count() { return false; }
        let raw: Buffer<U8> = os_arg(*cursor);
        *cursor = *cursor+1;
        let n: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
        if !n.valid { return false; }
        if option == 23 {
            if p.gi_rays != 0 || n.value < 1 || n.value > 8 { return false; }
            p.gi_rays = cast<U32>(n.value);
            return true;
        }
        if option == 24 {
            if p.gi_history != 0 || n.value < 1 || n.value > 64 { return false; }
            p.gi_history = cast<U32>(n.value);
            return true;
        }
        if option == 21 {
            if p.ray_range != 0 || n.value < 1 || n.value > 8192 { return false; }
            p.ray_range = cast<USize>(n.value);
            return true;
        }
        if option == 16 {
            if p.probe_spacing != 0 || (n.value != 1 && n.value != 2 && n.value != 4 && n.value != 8) { return false; }
            p.probe_spacing = cast<USize>(n.value);
            return true;
        }
        if option == 17 {
            if p.probe_budget != 0 || n.value < 1 || n.value > 256 { return false; }
            p.probe_budget = cast<USize>(n.value);
            return true;
        }
        if option == 6 {
            if p.local_faces != 0 || n.value < 6 || n.value > 64 { return false; }
            p.local_faces = cast<USize>(n.value);
            return true;
        }
        if option == 7 {
            if p.volume_slices != 0 || n.value < 16 || n.value > 64 { return false; }
            p.volume_slices = cast<USize>(n.value); p.volume_override = true;
            return true;
        }
        if p.shadow_pages != 0 || n.value < 64 || n.value > 256 { return false; }
        p.shadow_pages = cast<USize>(n.value);
        return true;
    }

    fn ak_shadow_capacity(p: AkGpuPolicy) -> USize {
        if p.no_shadows { return 0; }
        if p.shadow_pages >= 64 && p.shadow_pages <= 256 { return p.shadow_pages; }
        return 256;
    }

    fn ak_shadow_size(p: AkGpuPolicy) -> VkExtent2D {
        if p.no_shadows { return VkExtent2D(1,1); }
        return VkExtent2D(2048,ak_shadow_rows(p));
    }

    fn ak_shadow_grid(s: &AkSunFrame, level: USize) -> AkSunGrid {
        let pitches: Array<F32,4> = array<Array<F32,4>>(1.0,3.0,8.0,32.0);
        let width: F32 = pitches[level];
        let mut n: USize = 16;
        if level == 3 { n = 8; }
        let half: F32 = cast<F32>(n/2);
        return AkSunGrid(floor(s.eye_x/width+0.5)-half,floor(s.eye_y/width+0.5)-half,width,n);
    }

    fn ak_shadow_box(g: AkSunGrid, s: &AkSunFrame, o: AkSunCaster) -> AkSunBox {
        let x: F32 = (o.x+s.eye_x)/g.pitch-g.x;
        let y: F32 = (o.y+s.eye_y)/g.pitch-g.y;
        let mut rx: F32 = o.rx/g.pitch+0.072;
        let mut ry: F32 = o.ry/g.pitch+0.072;
        if o.rx == 0.0 && o.ry == 0.0 { rx = o.radius/g.pitch+0.072; ry = rx; }
        let end: F32 = cast<F32>(g.side);
        return AkSunBox(cast<USize>(ak_math_clamp(floor(x-rx),0.0,end)),cast<USize>(ak_math_clamp(floor(x+rx)+1.0,0.0,end)),
            cast<USize>(ak_math_clamp(floor(y-ry),0.0,end)),cast<USize>(ak_math_clamp(floor(y+ry)+1.0,0.0,end)));
    }

    fn ak_shadow_material(draw: AkVkDraw) -> U64 {
        let map: AkTextureMap = draw.material.texture;
        let mut key: U64 = ak_sun_mix(cast<U64>(draw.slot),cast<U64>(map.index));
        key = ak_sun_vec(key,AkVec3(map.scale_u,map.scale_v,map.offset_u));
        key = ak_sun_mix(key,cast<U64>(bits(map.offset_v)));
        if map.clamp_ { key = key ^ U64(0x20a4a8d7b1); }
        return ak_sun_mix(key,cast<U64>(draw.count));
    }

    record AkShadowMaterial repr(C) { key: U64; changed: Bool; begin: USize; end: USize; }

    fn ak_shadow_stamp(scene: &AkVkScene, item: AkSunCaster, vt: &AkVkTiles) -> AkShadowMaterial {
        let mut stamp: AkShadowMaterial = zero<AkShadowMaterial>();
        for j in item.first..item.first+item.count {
            let mut draw: AkVkDraw = ak_shadow_draw_at(scene,j);
            if j >= 2147483648 && item.count == 1 {
                let patch: AkTerrainShadow = scene.sun.terrain[j-2147483648];
                if patch.begin < patch.end && scene.sun.blocks[patch.begin].stamp != 0 {
                    // Tiled terrain has one stitched level. Its total triangle
                    // count says nothing about a particular page's contents.
                    stamp.begin = patch.begin; stamp.end = patch.end;
                    draw.count = 0;
                }
            }
            stamp.key = ak_sun_mix(stamp.key,ak_shadow_material(draw));
            if stamp.end == 0 && (j >= 2147483648 || j < len(&scene.sun.levels)) {
                let lod: AkShadowLods = ak_shadow_levels(&scene.sun,j);
                // Every range consulted by ak_shadow_lod contributes to the key.
                for l in 0..5 {
                    stamp.key = ak_sun_mix(stamp.key,cast<U64>(lod.ranges[l].count));
                    stamp.key = ak_sun_mix(stamp.key,cast<U64>(bits(lod.errors[l])));
                }
            }
            // Wind depends on the submitted clock. A paused scene has the
            // exact same deformed blades even when the camera is orbiting.
            if draw.material.effect != 0 {
                stamp.key = ak_sun_mix(stamp.key,cast<U64>(draw.material.effect));
                stamp.key = ak_sun_mix(stamp.key,cast<U64>(scene.gpu.words[6289]));
            }
            let index: USize = draw.material.texture.index;
            if vt.active && index != 0 {
                stamp.key = ak_sun_mix(stamp.key,cast<U64>(vt.words[2]));
                if vt.maps[index].meta != 0 && vt.stats.uploaded != 0 { stamp.changed = true; }
            }
        }
        return stamp;
    }

    // Bin light-space bounds, including casters behind the eye. Visibility
    // controls residency priority only. A removed caster changes the old bin.
    fn ak_shadow_bins(c: &mut AkSunCache, scene: &AkVkScene, vt: &AkVkTiles) -> Unit {
        let mut last: USize = len(&scene.draws);
        let mut material: AkShadowMaterial = zero<AkShadowMaterial>();
        let prior: USize = len(&c.projected);
        let mut stable: Bool = true;
        for level in 0..4 {
            let g: AkSunGrid = c.grid[level];
            let old: AkSunGrid = c.previous[level];
            if g.x != old.x || g.y != old.y || g.side != old.side || g.pitch != old.pitch { stable = false; }
        }
        resize(&mut c.projected,len(&scene.sun.casters));
        for i in 0..len(&scene.sun.casters) {
            let item: AkSunCaster = scene.sun.casters[i];
            if item.first != last {
                last = item.first;
                material = ak_shadow_stamp(scene,item,vt);
            }
            let key: U64 = ak_sun_mix(item.stamp,material.key);
            // Only cache projection math. Rebuild keys, visibility and animation
            // flags in source order even for a stationary view.
            let x0: F32 = item.x+scene.sun.eye_x;
            let y0: F32 = item.y+scene.sun.eye_y;
            if !stable || i >= prior || c.projected[i].x != x0 || c.projected[i].y != y0 || c.projected[i].rx != item.rx || c.projected[i].ry != item.ry {
                let mut entry: AkSunProjection = zero<AkSunProjection>();
                entry.x = x0; entry.y = y0; entry.rx = item.rx; entry.ry = item.ry;
                for level in 0..4 {
                    let box: AkSunBox = ak_shadow_box(c.grid[level],&scene.sun,item);
                    if box.left >= box.right || box.top >= box.bottom { continue; }
                    entry.boxes[level] = cast<U32>(box.left | (box.right << 8) | (box.top << 16) | (box.bottom << 24));
                }
                c.projected[i] = entry;
            }
            for level in 0..4 {
                let packed: U32 = c.projected[i].boxes[level];
                if packed == 0 { continue; }
                let side: USize = c.grid[level].side;
                let left: USize = cast<USize>(packed & 255);
                let right: USize = cast<USize>((packed >> 8) & 255);
                let top: USize = cast<USize>((packed >> 16) & 255);
                let bottom: USize = cast<USize>(packed >> 24);
                // Same conservative page footprint as the caster bin, including
                // the gutter. The draw list still uses the full patch's bounds.
                for k in material.begin..material.end {
                    let block: AkTerrainShadowBlock = scene.sun.blocks[k];
                    let mut region: AkSunCaster = item;
                    region.x = block.x; region.y = block.y; region.rx = block.rx; region.ry = block.ry;
                    let area: AkSunBox = ak_shadow_box(c.grid[level],&scene.sun,region);
                    for by in area.top..area.bottom {
                        let base: USize = level*256+by*side;
                        for bx in area.left..area.right {
                            let tile: &mut AkSunTile = &mut c.tiles[base+bx];
                            tile.key = ak_sun_mix(tile.key,block.stamp);
                        }
                    }
                }
                for y in top..bottom {
                    let row: USize = level*256+y*side;
                    for x in left..right {
                        let t: &mut AkSunTile = &mut c.tiles[row+x];
                        t.key = ak_sun_mix(t.key,key);
                        t.objects = t.objects+1;
                        t.receiver = t.receiver || item.visible;
                        t.dynamic = t.dynamic || item.animated || material.changed;
                    }
                }
            }
        }
    }

    // Coarsest coverage always fits, even at the 64-page minimum. Fine
    // pages seen in the last depth pass precede speculative prefetch.
    fn ak_shadow_select(c: &mut AkSunCache, reuse: Bool, cache: Bool) -> USize {
        let mut heads: Array<U32,65> = zero<Array<U32,65>>();
        let mut next: Array<U32,832> = zero<Array<U32,832>>();
        let mut owners: Array<Bool,256> = zero<Array<Bool,256>>();
        for i in 0..832 {
            let page: USize = 831-i;
            let t: &mut AkSunTile = &mut c.tiles[page];
            if t.objects == 0 { continue; }
            c.stats.pages = c.stats.pages+1;
            let level: USize = page/256;
            let grid: AkSunGrid = c.grid[level];
            let x: USize = page%grid.side;
            let y: USize = (page%256)/grid.side;
            let mut demand: Bool = false;
            if reuse {
                let old: AkSunGrid = c.previous[level];
                let px: F32 = grid.x-old.x+cast<F32>(x);
                let py: F32 = grid.y-old.y+cast<F32>(y);
                if px >= 0.0 && py >= 0.0 && px < cast<F32>(grid.side) && py < cast<F32>(grid.side) {
                    let id: USize = level*256+cast<USize>(py)*grid.side+cast<USize>(px);
                    let saved: AkSunSaved = c.saved[id];
                    // Keep the viewport origin stable even on refresh. Moving
                    // a tile can change fixed-point rasterization at its edge.
                    if saved.slot <= c.stats.capacity { t.slot = saved.slot; }
                    if !cache || saved.key != t.key { t.dynamic = true; }
                    if id < 768 && (c.feedback[id/32] & (U32(1) << cast<U32>(id%32))) != 0 {
                        demand = true; c.stats.feedback = c.stats.feedback+1;
                    }
                }
            }
            let mut rank: USize = 0;
            if level < 3 {
                let rx: USize = cast<USize>(floor(abs(cast<F32>(x)-7.5)));
                let ry: USize = cast<USize>(floor(abs(cast<F32>(y)-7.5)));
                let mut ring: USize = rx;
                if ry > rx { ring = ry; }
                rank = 1+ring*2+level;
                if !demand { rank = rank+20; }
                if !demand && !t.receiver { rank = rank+20; }
            }
            next[page] = heads[rank];
            heads[rank] = cast<U32>(page+1);
            c.words[20+page] = U32(0xffffffff);
        }
        let mut extra: USize = 0;
        // The VSM feedback ABI ends at 876. Store the cascade transforms
        // immediately after it, before any variable-length instance lists.
        if (c.words[16] & U32(4)) != 0 { extra = 16; }
        for rank in 0..65 {
            let mut cursor: U32 = heads[rank];
            while cursor != 0 && c.stats.selected < c.stats.capacity {
                let page: USize = cast<USize>(cursor)-1;
                cursor = next[page];
                let t: &mut AkSunTile = &mut c.tiles[page];
                c.stats.selected = c.stats.selected+1;
                if t.slot != 0 { owners[t.slot-1] = true; }
                if t.slot != 0 && !t.dynamic {
                    c.stats.hits = c.stats.hits+1;
                    c.words[20+page] = cast<U32>(t.slot);
                } else {
                    t.update = true;
                    t.cursor = 876+extra;
                    extra = extra+t.objects;
                    push(&mut c.dirty,cast<U32>(page));
                }
            }
        }
        let mut free_: USize = 0;
        for i in 0..len(&c.dirty) {
            let page: USize = cast<USize>(c.dirty[i]);
            if c.tiles[page].slot == 0 {
                while free_ < c.stats.capacity && owners[free_] { free_ = free_+1; }
                free_ = free_+1;
                c.tiles[page].slot = free_;
            }
            c.words[20+page] = cast<U32>(c.tiles[page].slot);
        }
        for i in 0..832 {
            let entry: U32 = c.words[20+i];
            c.saved[i] = zero<AkSunSaved>();
            if entry != 0 && entry != U32(0xffffffff) { c.saved[i] = AkSunSaved(c.tiles[i].key,cast<USize>(entry)); }
        }
        c.stats.dirty = len(&c.dirty);
        c.trace = c.stats.pages > c.stats.capacity;
        return extra;
    }

    // A compact instance list per dirty page. Sections sharing an object
    // range reuse this list, including skinned and morphed vertex data.
    fn ak_shadow_lists(c: &mut AkSunCache, scene: &AkVkScene) -> Unit {
        let base: USize = len(&scene.gpu.words);
        let mut rows: Array<U32,64> = zero<Array<U32,64>>();
        let mut active: Array<Bool,4> = zero<Array<Bool,4>>();
        for j in 0..len(&c.dirty) {
            let page: USize = cast<USize>(c.dirty[j]);
            let level: USize = page/256;
            let side: USize = c.grid[level].side;
            let row: USize = level*16+(page%256)/side;
            rows[row] = rows[row] | (U32(1) << cast<U32>(page%side));
            active[level] = true;
        }
        for i in 0..len(&scene.sun.casters) {
            let item: AkSunCaster = scene.sun.casters[i];
            for level in 0..4 {
                let packed: U32 = c.projected[i].boxes[level];
                if packed == 0 || !active[level] { continue; }
                let left: USize = cast<USize>(packed & 255);
                let right: USize = cast<USize>((packed >> 8) & 255);
                let columns: U32 = (U32(1) << cast<U32>(right))-(U32(1) << cast<U32>(left));
                let top: USize = cast<USize>((packed >> 16) & 255);
                let bottom: USize = cast<USize>(packed >> 24);
                for y in top..bottom {
                    let pending: U32 = rows[level*16+y] & columns;
                    if pending == 0 { continue; }
                    let row: USize = level*256+y*c.grid[level].side;
                    for x in left..right {
                        let t: &mut AkSunTile = &mut c.tiles[row+x];
                        if !t.update { continue; }
                        if t.end == 0 || c.batches[t.end-1].first != item.first {
                            let end: USize = len(&c.batches)+1;
                            if t.end == 0 { t.begin = end; }
                            else { c.batches[t.end-1].next = end; }
                            t.end = end;
                            push(&mut c.batches,AkSunBatch(item.first,item.count,base+t.cursor,0,0));
                            c.stats.batches = c.stats.batches+item.count;
                        }
                        c.batches[t.end-1].instances = c.batches[t.end-1].instances+1;
                        c.words[t.cursor] = cast<U32>(item.object);
                        t.cursor = t.cursor+1;
                        c.stats.instances = c.stats.instances+item.count;
                    }
                }
            }
        }
    }

    // Three fixed-resolution terrain maps share a 2048 x 1536 tail of the
    // depth atlas. Snapping in light space makes a cached texel independent
    // of view rotation and of motion inside a 1/16-cascade cell.
    fn ak_horizon_plan(c: &mut AkSunCache, scene: &AkVkScene, vt: &AkVkTiles, cache: Bool, radius: F32) -> Unit {
        let mut spans: Array<F32,3> = array<Array<F32,3>>(640.0,2048.0,9216.0);
        let mut layers: USize = 3;
        if radius > 0.0 {
            // The filter begins its border fade at 36% of the map width.
            // Keep full coverage to the requested radial cutoff at any sun angle.
            let width: F32 = radius/0.36;
            spans[1] = ak_geo_max_scalar(2048.0,sqrt(spans[0]*width)*0.85);
            if width <= spans[0] { layers = 1; }
            else if width <= spans[1] { layers = 2; }
            spans[layers-1] = width;
        }
        let mut stamp: U64 = ak_sun_mix(scene.sun.basis,scene.sun.ridge_key);
        stamp = ak_sun_mix(stamp,cast<U64>(c.horizon_row));
        let mut refresh: Bool = !cache || !c.initialized || !c.ridge_valid;
        for i in 0..len(&scene.sun.ridge) {
            let draw: AkVkDraw = scene.sun.ridge[i].draw;
            stamp = ak_sun_mix(ak_sun_mix(stamp,ak_shadow_material(draw)),cast<U64>(draw.first));
            if scene.sun.ridge[i].instances != 0 { stamp = ak_sun_mix(stamp,cast<U64>(scene.sun.ridge[i].instances)); }
            let index: USize = draw.material.texture.index;
            if vt.active && index != 0 && vt.maps[index].meta != 0 && vt.stats.uploaded != 0 { refresh = true; }
            if draw.material.effect != 0 { stamp = ak_sun_mix(stamp,cast<U64>(scene.gpu.words[6289])); }
        }
        c.words[876] = c.horizon_row;
        c.words[877] = cast<U32>(layers);
        let mut chain: USize = 0;
        for i in layers..3 { c.ridge[i] = zero<AkSunTile>(); }
        for i in 0..layers {
            let width: F32 = spans[i];
            let snap: F32 = width/16.0;
            let x: F32 = floor(scene.sun.eye_x/snap+0.5)*snap;
            let y: F32 = floor(scene.sun.eye_y/snap+0.5)*snap;
            let key: U64 = ak_sun_vec(stamp,AkVec3(x,y,width));
            let at: USize = 880+i*4;
            c.words[at] = bits(x-scene.sun.eye_x);
            c.words[at+1] = bits(y-scene.sun.eye_y);
            c.words[at+2] = bits(width);
            c.words[at+3] = bits(F32(1.0)/width);
            if !refresh && c.ridge[i].key == key { continue; }
            // All dirty maps share instanced batches and one transform per
            // landscape even if a legacy relief mesh has split ranges.
            if chain == 0 {
                chain = len(&c.batches)+1;
                let mut first: USize = 0;
                while first < len(&scene.sun.ridge) {
                    let object: USize = scene.sun.ridge[first].object;
                    let count: USize = scene.sun.ridge[first].instances;
                    let mut end: USize = first+1;
                    while end < len(&scene.sun.ridge) && scene.sun.ridge[end].object == object &&
                        scene.sun.ridge[end].instances == count { end = end+1; }
                    let mut next: USize = 0;
                    if end < len(&scene.sun.ridge) { next = len(&c.batches)+2; }
                    let list: USize = len(&scene.gpu.words)+len(&c.words);
                    if count == 0 {
                        push(&mut c.batches,AkSunBatch(first,end-first,list,1,next));
                        push(&mut c.words,cast<U32>(object));
                    } else {
                        push(&mut c.batches,AkSunBatch(first,end-first,list,cast<U32>(count),next));
                        for j in object..object+count { push(&mut c.words,scene.sun.distant[j]); }
                    }
                    first = end;
                }
            }
            c.ridge[i].key = key;
            c.ridge[i].begin = chain;
            push(&mut c.dirty,cast<U32>(896+i));
        }
        c.ridge_valid = true;
    }

    fn ak_shadow_plan(c: &mut AkSunCache, scene: &AkVkScene, camera: AkRasterCamera, policy: AkGpuPolicy,
        vt: &AkVkTiles, quality: USize, upload: &mut AkVkUpload) -> AkVkStatus {
        let reuse: Bool = c.initialized && c.basis == scene.sun.basis && ak_world_cells_equal(c.cell,camera.position.cell)
            && len(&c.saved) == 832;
        if !ak_world_cells_equal(c.cell,camera.position.cell) { c.ridge_valid = false; }
        c.basis = scene.sun.basis;
        c.cell = camera.position.cell;
        c.stats = zero<AkPerfShadows>();
        c.stats.capacity = ak_shadow_capacity(policy);
        c.refine = false; c.trace = false;
        resize(&mut c.batches,0); resize(&mut c.dirty,0); resize(&mut c.words,0);
        let horizon: Bool = scene.gpu.shadow != 0 && len(&scene.sun.ridge) != 0 && (!policy.no_shadows || scene.sun.ray);
        if !horizon { c.ridge_valid = false; }
        if scene.gpu.shadow == 0 || (policy.no_shadows && !horizon) {
            resize(&mut c.saved,0);
            return ak_vk_ok();
        }
        if scene.sun.ray {
            // Hardware rays still own the close range. Only the mountain
            // maps and their instance list exist in the hybrid path.
            resize(&mut c.saved,0);
            resize(&mut c.words,892);
            for i in 0..892 { c.words[i] = 0; }
            c.words[16] = 4;
            if len(&scene.gpu.words)+892+len(&scene.sun.ridge)+len(&scene.sun.distant) > 268435455 { return AkVkStatus(-1003,"Vulkan terrain shadows"); }
            ak_horizon_plan(c,scene,vt,!policy.no_shadow_cache,policy.shadow_range);
            let bytes: U64 = cast<U64>(len(&c.words))*4;
            upload.lights_bytes = upload.lights_bytes+bytes;
            upload.size = upload.size+bytes;
            return ak_vk_ok();
        }
        if !policy.no_pcss { c.stats.flags = 1; }
        if !policy.no_contact { c.stats.flags = c.stats.flags | U32(2); }
        resize(&mut c.saved,832);
        resize(&mut c.tiles,832);
        for i in 0..832 { c.tiles[i] = zero<AkSunTile>(); }
        resize(&mut c.words,876);
        for i in 0..876 { c.words[i] = 0; }
        for i in 0..4 {
            let g: AkSunGrid = ak_shadow_grid(&scene.sun,i);
            c.grid[i] = g;
            c.words[i*4] = bits(g.x*g.pitch-scene.sun.eye_x);
            c.words[i*4+1] = bits(g.y*g.pitch-scene.sun.eye_y);
            c.words[i*4+2] = bits(g.pitch);
            c.words[i*4+3] = bits(F32(1.0)/g.pitch);
        }
        c.words[16] = c.stats.flags | (policy.penumbra << 8);
        if horizon { c.words[16] = c.words[16] | U32(4); }
        c.words[17] = 4;
        // Variable loop bounds keep nested resolve paths compact on drivers
        // that otherwise unroll all cascades, light samples and screen rays.
        c.words[18] = 12; c.words[19] = 10;
        if quality >= 2 { c.words[18] = 10; c.words[19] = 8; }
        if quality >= 4 { c.words[18] = 8; c.words[19] = 6; }
        ak_shadow_bins(c,scene,vt);
        let n: USize = ak_shadow_select(c,reuse,!policy.no_shadow_cache);
        c.previous = c.grid;
        c.feedback = zero<Array<U32,24>>();
        if n > 16777216 || n+876+len(&scene.gpu.words) > 268435455 { return AkVkStatus(-1003,"Vulkan shadow instance storage"); }
        if n != 0 {
            resize(&mut c.words,876+n);
            ak_shadow_lists(c,scene);
        }
        if horizon {
            if len(&scene.gpu.words)+len(&c.words)+len(&scene.sun.ridge)+len(&scene.sun.distant) > 268435455 { return AkVkStatus(-1003,"Vulkan terrain shadows"); }
            ak_horizon_plan(c,scene,vt,!policy.no_shadow_cache,policy.shadow_range);
        }
        c.source = 16+cast<U64>(len(&scene.lights))*64+cast<U64>(len(&scene.gpu.words)+852)*4;
        c.destination = upload.lights_offset+c.source;
        let bytes: U64 = cast<U64>(len(&c.words))*4;
        upload.lights_bytes = upload.lights_bytes+bytes;
        upload.size = upload.size+bytes;
        return ak_vk_ok();
    }

    fn ak_face_contains(f: AkLightFace, center: AkVec3, radius: F32) -> Bool {
        let z: F32 = ak_geo_dot(f.z,center);
        if z+radius < f.near || z-radius > f.far { return false; }
        let limit: F32 = z+radius*sqrt(1.0+f.focus*f.focus);
        return abs(ak_geo_dot(f.x,center))*f.focus <= limit && abs(ak_geo_dot(f.y,center))*f.focus <= limit;
    }

    // One bit per physical face. Do not rely on camera visibility for a
    // caster, since an object outside the frustum can still block a light.
    fn ak_local_bins(c: &mut AkSunCache, scene: &AkVkScene, vt: &AkVkTiles, masks: &mut Buffer<U64>) -> Unit {
        let mut last: USize = len(&scene.draws);
        let mut material: AkShadowMaterial = zero<AkShadowMaterial>();
        for i in 0..len(&scene.sun.casters) {
            let item: AkSunCaster = scene.sun.casters[i];
            if item.first != last {
                last = item.first;
                material = ak_shadow_stamp(scene,item,vt);
            }
            let mut stamp: U64 = ak_sun_mix(item.stamp,material.key);
            // A local face draws every block in a patch.
            for k in material.begin..material.end { stamp = ak_sun_mix(stamp,scene.sun.blocks[k].stamp); }
            let mut j: USize = 0;
            let mut mask: U64 = 0;
            while j < len(&scene.lamps.faces) {
                let f: AkLightFace = scene.lamps.faces[j];
                let p: AkVec3 = ak_geo_subtract(item.center,f.eye);
                let mut end: USize = j+1;
                if f.cube { end = j+6; }
                let reach: F32 = f.far+item.radius;
                if ak_geo_length_squared(p) <= reach*reach {
                    for k in j..end {
                        if !ak_face_contains(scene.lamps.faces[k],p,item.radius) { continue; }
                        mask = mask | (U64(1) << cast<U64>(k));
                        let t: &mut AkSunTile = &mut c.tiles[832+k];
                        t.key = ak_sun_mix(t.key,stamp);
                        t.objects = t.objects+1;
                        t.dynamic = t.dynamic || item.animated || material.changed;
                    }
                }
                j = end;
            }
            masks[i] = mask;
        }
    }

    fn ak_local_plan(c: &mut AkSunCache, scene: &AkVkScene, camera: AkRasterCamera, policy: AkGpuPolicy,
        vt: &AkVkTiles, quality: USize, plan: &mut AkVkUpload) -> AkVkStatus {
        let mut stats: AkPerfLighting = zero<AkPerfLighting>();
        stats.forward_plus = policy.forward_plus;
        stats.visible = scene.lamps.visible;
        stats.culled = scene.lamps.culled;
        stats.shadowed = scene.lamps.shadowed;
        // An RT frame can reuse a collection with local light descriptors.
        // The placeholder depth target has no raster face storage.
        if !policy.no_local && !policy.no_shadows { stats.faces = len(&scene.lamps.faces); }
        let groups: USize = cast<USize>(scene.gpu.words[6330]);
        if groups != 0 { stats.grid = 18432; }
        let layers: USize = cast<USize>(scene.gpu.words[22]);
        if !policy.no_volume && layers != 1 && scene.gpu.words[6290] != 0 && from_bits<F32>(scene.gpu.words[6311]) > 0.0 {
            stats.slices = 48;
            if policy.volume_slices >= 16 && policy.volume_slices <= 64 { stats.slices = policy.volume_slices; }
            if !policy.volume_override && layers >= 16 && layers <= 64 { stats.slices = layers; }
            if quality >= 2 && stats.slices > 32 { stats.slices = 32; }
            if quality >= 4 && stats.slices > 24 { stats.slices = 24; }
        }
        // Generated on the device, between the upload and particle storage.
        stats.bytes = cast<U64>(18432*(groups+(groups+31)/32)+24576*stats.slices)*4;
        if scene.gpu.words[6290] != 0 {
            stats.ocean = (scene.gpu.words[6291] & U32(1)) != 0 && from_bits<F32>(scene.gpu.words[6315]) > 0.0;
            stats.clouds = from_bits<F32>(scene.gpu.words[6309]) > 0.0;
            // Two 128² spectra, eight scratch words and two resolved words per texel.
            if stats.ocean { stats.bytes = stats.bytes+2*128*128*40; }
            if stats.clouds { stats.bytes = stats.bytes+320*320*8; }
        }
        plan.lights_bytes = plan.lights_bytes+stats.bytes;
        c.stats.lighting = stats;
        if stats.faces == 0 { resize(&mut c.face_keys,0); return ak_vk_ok(); }
        let prior: USize = len(&c.face_keys);
        let reuse: Bool = c.initialized && !policy.no_shadow_cache && ak_world_cells_equal(c.face_cell,camera.position.cell);
        c.face_cell = camera.position.cell;
        c.face_rows = ak_shadow_rows(policy);
        resize(&mut c.face_keys,stats.faces);
        resize(&mut c.tiles,832+stats.faces);
        for j in 0..stats.faces {
            c.tiles[832+j] = zero<AkSunTile>();
            c.tiles[832+j].key = scene.lamps.faces[j].key;
        }
        let mut masks: Buffer<U64> = buffer<U64>(len(&scene.sun.casters));
        ak_local_bins(c,scene,vt,&mut masks);
        let before: USize = len(&c.words);
        let mut need: USize = 0;
        let mut dirty: U64 = 0;
        for j in 0..stats.faces {
            let t: &mut AkSunTile = &mut c.tiles[832+j];
            if reuse && j < prior && !t.dynamic && c.face_keys[j] == t.key {
                stats.reused = stats.reused+1;
            } else {
                push(&mut c.dirty,cast<U32>(832+j));
                dirty = dirty | (U64(1) << cast<U64>(j));
                t.cursor = before+need;
                need = need+t.objects;
            }
            c.face_keys[j] = t.key;
        }
        let base: USize = len(&scene.gpu.words);
        if need > 16777216 || base+before+need > 268435455 { return AkVkStatus(-1003,"Vulkan local shadow lists"); }
        if need != 0 {
            let mut transforms: USize = 0;
            for i in 0..len(masks) {
                if (masks[i] & dirty) != 0 { transforms = transforms+16; }
            }
            if base+before+need+transforms > 268435455 { return AkVkStatus(-1003,"Vulkan local caster storage"); }
            let mut at: USize = before+need;
            need = need+transforms;
            resize(&mut c.words,before+need);
            for i in 0..len(masks) {
                let mask: U64 = masks[i] & dirty;
                if mask == 0 { continue; }
                let item: AkSunCaster = scene.sun.casters[i];
                // Copy a pose only once per dirty caster. All faces reuse
                // the same scale, skin palette and morph descriptor.
                let q: AkQuat = item.pose.orientation;
                let origin: AkVec3 = item.pose.origin;
                c.words[at] = bits(q.x); c.words[at+1] = bits(q.y);
                c.words[at+2] = bits(q.z); c.words[at+3] = bits(q.w);
                c.words[at+4] = bits(origin.x); c.words[at+5] = bits(origin.y); c.words[at+6] = bits(origin.z);
                for k in 7..16 { c.words[at+k] = scene.gpu.words[item.object+k]; }
                for j in 0..stats.faces {
                    if (mask & (U64(1) << cast<U64>(j))) == 0 { continue; }
                    let t: &mut AkSunTile = &mut c.tiles[832+j];
                    if t.end == 0 || c.batches[t.end-1].first != item.first {
                        let end: USize = len(&c.batches)+1;
                        if t.end == 0 { t.begin = end; }
                        else { c.batches[t.end-1].next = end; }
                        t.end = end;
                        push(&mut c.batches,AkSunBatch(item.first,item.count,base+t.cursor,0,0));
                        stats.draws = stats.draws+item.count;
                    }
                    c.batches[t.end-1].instances = c.batches[t.end-1].instances+1;
                    c.words[t.cursor] = cast<U32>(base+at);
                    t.cursor = t.cursor+1;
                }
                at = at+16;
            }
        }
        plan.size = plan.size+cast<U64>(need)*4;
        plan.lights_bytes = plan.lights_bytes+cast<U64>(need)*4;
        c.stats.lighting = stats;
        return ak_vk_ok();
    }

    unsafe fn ak_shadow_read(api: &AkVkApi, c: &mut AkSunCache, staging: &AkVkMemory) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        return ak_shadow_mapped(c,resource_get(&owner).address_);
    }

    unsafe fn ak_shadow_mapped(c: &mut AkSunCache, mapped: OpaqueHandle) -> AkVkStatus {
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        let ptr: Ptr<U8> = ptr_offset(base,cast<USize>(c.destination));
        let src: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr)),24);
        for i in 0..24 {
            if src[i] != 0 && c.stats.feedback == 0 {
                for j in 0..32 {
                    if (src[i] & (U32(1) << cast<U32>(j))) != 0 && c.words[20+i*32+j] == U32(0xffffffff) { c.refine = true; }
                }
            }
            c.feedback[i] = src[i];
        }
        return ak_vk_ok();
    }

    unsafe fn ak_shadow_create(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,1212> = ak_vk_shadow_feedback_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    unsafe fn ak_shadow_trace(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, set: OpaqueHandle, size: VkExtent2D) -> Unit {
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,(size.width+31)/32,(size.height+31)/32,1);
    }
}
