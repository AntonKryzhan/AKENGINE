module ak.terrain
import ak.shader_graph
import ak.transform
import ak.text

native {
    record AkForestDynamics repr(C) {
        enabled: Bool; reach: F32; recovery: F32; axis: AkVec3; wind: F32; gust: F32;
        wavelength: F32; fracture: F32; coupling: F32; range: F32;
    }

    record AkPlantCapsule repr(C) { a: AkVec3; b: AkVec3; radius: F32; trunk: Bool; }
    record AkTrunkObstacle repr(C) { pos: AkWorldPosition; radius: F32; height: F32; }
    record AkLandNode repr(C) { kind: USize; a: USize; b: USize; amount: F32; detail: F32; x: I32; y: I32; }
    record AkLandLayer repr(C) {
        channel: USize; pixels: Buffer<U32>; repeats: USize;
        mask: Buffer<U8>; pbr: Buffer<U32>;
    }

    // Keep the first 128² RGB words for thumbnails, CPU rendering and old scenes.
    // A nonempty extension stores four log2 sides in nibbles, then RGB planes.
    fn ak_land_hd_code(l: &AkLandLayer) -> U32 {
        if len(&l.pixels) <= 16384 { return 0; }
        return l.pixels[16384];
    }

    fn ak_land_hd_side(code: U32, plane: USize) -> USize {
        let power: U32 = (code >> cast<U32>(plane*4))&15;
        if power < 8 || power > 12 { return 0; }
        return cast<USize>(U32(1) << power);
    }

    fn ak_land_hd_count(code: U32, count: USize) -> USize {
        let mut n: USize = 0;
        for j in 0..count {
            let side: USize = ak_land_hd_side(code,j);
            n = n+side*side;
        }
        return n;
    }

    fn ak_land_hd_valid(code: U32, pbr: Bool) -> Bool {
        if code > 65535 || (!pbr && code > 15) { return false; }
        for j in 0..4 {
            if ((code >> cast<U32>(j*4))&15) != 0 && ak_land_hd_side(code,j) == 0 { return false; }
        }
        return true;
    }

    fn ak_land_pixels_valid(l: &AkLandLayer) -> Bool {
        let code: U32 = ak_land_hd_code(l);
        if code == 0 { return len(&l.pixels) == 16384; }
        return ak_land_hd_valid(code,len(&l.pbr) == 49152) && len(&l.pixels) == 16385+ak_land_hd_count(code,4);
    }

    record AkLandSheet repr(C) {
        pitch: USize; height: USize; valid: Bool; hd: Bool;
        side: Array<USize,48>; origin: Array<USize,48>;
    }

    // Largest-first shelves. A row contains the wrapped top mip and a vertical
    // stack of smaller mips. Refuse oversized edits before replacing a material.
    fn ak_land_sheet(t: &AkTerrain, source: &AkTerrain) -> AkLandSheet {
        let mut plan: AkLandSheet = zero<AkLandSheet>();
        let mut grid: USize = t.cells+1;
        let mut big: USize = 0;
        let mut area: USize = 0;
        let mut groups: USize = 1;
        for i in 0..len(&t.layers) {
            let ch: USize = t.layers[i].channel;
            if ch >= 12 { return plan; }
            if ch/4+1 > groups { groups = ch/4+1; }
            let mut code: U32 = ak_land_hd_code(&t.layers[i]);
            let mut pbr: Bool = len(&t.layers[i].pbr) != 0;
            for j in 0..len(&source.layers) {
                if source.layers[j].channel == ch {
                    code = ak_land_hd_code(&source.layers[j]);
                    pbr = len(&source.layers[j].pbr) != 0;
                    break;
                }
            }
            if code != 0 { plan.hd = true; }
            for j in 0..4 {
                if j > 0 && !pbr { break; }
                let mut size: USize = ak_land_hd_side(code,j);
                if size == 0 { size = 128; }
                plan.side[ch*4+j] = size;
                if big < size { big = size; }
                area = area+size*size;
            }
        }
        if plan.hd {
            if area > 68157440 { return plan; }
            let mut width: USize = grid*groups;
            if width < big+big/2+4 { width = big+big/2+4; }
            if area > big*big*2 && width < 3*big+8 { width = 3*big+8; }
            while width*(16384-grid-1) < area*2 && width < 8192 { width = width*2; }
            let mut row: USize = grid+1;
            let mut x: USize = 0;
            let mut high: USize = 0;
            let mut size: USize = big;
            while size >= 128 {
                for j in 0..48 {
                    if plan.side[j] != size { continue; }
                    let w: USize = size+size/2+4;
                    if x+w > width { x = 0; row = row+high; high = 0; }
                    if high == 0 { high = size+24; }
                    plan.origin[j] = row*width+x;
                    x = x+w;
                }
                size = size/2;
            }
            plan.pitch = width; plan.height = row+high;
            if plan.height > 16384 || width > 16384 { return plan; }
        }
        plan.valid = true;
        return plan;
    }

    fn ak_forest_dynamics(nodes: &Buffer<AkLandNode>) -> AkForestDynamics {
        let mut r: AkForestDynamics = zero<AkForestDynamics>();
        for i in 0..len(nodes) {
            if nodes[i].kind != 136 || nodes[i].amount == 0.0 { continue; }
            let mut k: USize = i+1;
            for j in 0..5 {
                if k == 0 || k > len(nodes) || nodes[k-1].kind != 136-j { return r; }
                let n: AkLandNode = nodes[k-1];
                if j == 0 { r.range = n.detail; }
                if j == 1 { r.fracture = n.amount*1000.0; r.coupling = n.detail; }
                if j == 2 { r.gust = n.amount; r.wavelength = n.detail; }
                if j == 3 {
                    let yaw: F32 = n.amount*0.01745329252;
                    r.axis = AkVec3(cos(yaw),0.0,sin(yaw)); r.wind = n.detail;
                }
                if j == 4 { r.reach = n.amount; r.recovery = n.detail; }
                k = n.a;
            }
            r.enabled = true; break;
        }
        return r;
    }

    // Copy full cache lines. Terrain masks and (cells+1)^2 grids usually
    // have a partial final block, including the last row of 257x257 tiles.
    fn ak_land_words(src: &Buffer<U32>) -> Buffer<U32> {
        let mut dst: Buffer<U32> = buffer<U32>(len(src));
        let blocks: USize = len(src)/16;
        for b in 0..blocks {
            let v: Simd<U32,16> = simd_load(src,b*16);
            simd_store(&mut dst,b*16,v);
        }
        for i in (blocks*16)..len(src) { dst[i] = src[i]; }
        return move dst;
    }

    fn ak_land_layer_copy(src: &AkLandLayer) -> AkLandLayer {
        let mut dst: AkLandLayer = zero<AkLandLayer>();
        dst.channel = src.channel; dst.repeats = src.repeats;
        dst.pixels = ak_land_words(&src.pixels);
        dst.pbr = ak_land_words(&src.pbr);
        dst.mask = ak_text_copy(slice(&src.mask,0,len(&src.mask)));
        return move dst;
    }
    // Slots 1..20 hold trees, 21..40 ground cover. Only occupied slots
    // retain a handle to an owned, non-rendering forest source.
    record AkPlantSlot repr(C) { key: USize; index: U32; generation: U32; }

    fn ak_palette_key(trees: Bool, index: USize) -> USize {
        if index == 0 || index > 20 { return 0; }
        if trees { return index; }
        return index+20;
    }

    fn ak_palette_find(t: &AkTerrain, key: USize) -> USize {
        for i in 0..len(&t.palette) { if t.palette[i].key == key { return i+1; } }
        return 0;
    }

    fn ak_palette_references(t: &AkTerrain, index: U32, generation: U32) -> Bool {
        for i in 0..len(&t.palette) {
            if t.palette[i].index == index && t.palette[i].generation == generation { return true; }
        }
        return false;
    }

    fn ak_palette_copy(t: &AkTerrain) -> Buffer<AkPlantSlot> {
        let mut result: Buffer<AkPlantSlot> = buffer<AkPlantSlot>(len(&t.palette));
        for i in 0..len(&t.palette) { result[i] = t.palette[i]; }
        return move result;
    }

    record AkTerrain repr(C) {
        cells: USize; span: F32; seed: U32; heights: Buffer<F32>;
        paint: Buffer<U32>; nodes: Buffer<AkLandNode>; layers: Buffer<AkLandLayer>;
        streaming: Bool; scatter: U32; scatter_generation: U32; palette: Buffer<AkPlantSlot>;
        // Per paint channel. Low byte = distant repeats (0 disables), next two = fade start in metres.
        distant: Array<U32,12>;
        // Per channel. Multiplier, full-detail radius and blend width in metres (8/12/12 bits).
        close_tiling: Array<U32,12>;
    }
    record AkTerrainPoint repr(C) { p: AkVec3; n: AkVec3; hit: Bool; }

    fn ak_land_distant_valid(d: U32) -> Bool {
        return d == 0 || ((d&255) <= 64 && (d>>8) > 0 && (d>>8) <= 65535);
    }

    fn ak_land_close_valid(d: U32) -> Bool {
        let start: U32 = (d>>8)&4095;
        return d == 0 || ((d&255) >= 1 && (d&255) <= 64 && start >= 50 && start <= 300 &&
            (d>>20) >= 1 && (d>>20) <= 300);
    }

    fn ak_land_close_pack(multiplier: USize, start: USize, width: USize) -> U32 {
        if multiplier == 1 && start == 100 && width == 50 { return 0; }
        if multiplier < 1 || multiplier > 64 || start < 50 || start > 300 || width < 1 || width > 300 { return 0; }
        return cast<U32>(multiplier+start*256+width*1048576);
    }

    fn ak_land_close_values(d: U32) -> Array<USize,3> {
        if d == 0 { return array<Array<USize,3>>(1,100,50); }
        return array<Array<USize,3>>(cast<USize>(d&255),cast<USize>((d>>8)&4095),cast<USize>(d>>20));
    }

    fn ak_terrain_valid(cells: USize, span: F32) -> Bool {
        return cells >= 4 && cells <= 4095 && span >= 1.0 && span <= 16384.0;
    }

    fn ak_terrain_generate(cells: USize, span: F32, gain: F32, seed: U32) -> AkTerrain {
        if !ak_terrain_valid(cells,span) || !(gain >= 0.0 && gain <= 8192.0) { return zero<AkTerrain>(); }
        let side: USize = cells+1;
        let mut h: Buffer<F32> = buffer<F32>(side*side);
        for z in 0..side {
            for x in 0..side {
                let u: F32 = cast<F32>(x)/cast<F32>(cells);
                let v: F32 = cast<F32>(z)/cast<F32>(cells);
                let warp: F32 = ak_shader_noise(u*3.0,v*3.0,seed ^ U32(991));
                let base: F32 = ak_shader_fbm(u*4.0+warp,v*4.0-warp,seed,6);
                let ridge: F32 = 1.0-abs(ak_shader_fbm(u*3.0,v*3.0,seed ^ U32(177),4)*2.0-1.0);
                h[z*side+x] = gain*((base-0.5)*1.5+0.38*(ridge*ridge-0.5));
            }
        }
        return AkTerrain(cells,span,seed,move h,buffer<U32>(0),buffer<AkLandNode>(0),buffer<AkLandLayer>(0),false,0,0,buffer<AkPlantSlot>(0),zero<Array<U32,12>>(),zero<Array<U32,12>>());
    }

    fn ak_terrain_copy(t: &AkTerrain) -> AkTerrain {
        let mut h: Buffer<F32> = buffer<F32>(len(&t.heights));
        let blocks: USize = len(&h)/16;
        for b in 0..blocks {
            let v: Simd<F32,16> = simd_load(&t.heights,b*16);
            simd_store(&mut h,b*16,v);
        }
        for i in (blocks*16)..len(&h) { h[i] = t.heights[i]; }
        let paint: Buffer<U32> = ak_land_words(&t.paint);
        let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(len(&t.nodes));
        for i in 0..len(&nodes) { nodes[i] = t.nodes[i]; }
        let mut layers: Buffer<AkLandLayer> = buffer<AkLandLayer>(0);
        for i in 0..len(&t.layers) {
            push(&mut layers,ak_land_layer_copy(&t.layers[i]));
        }
        return AkTerrain(t.cells,t.span,t.seed,move h,move paint,move nodes,move layers,t.streaming,t.scatter,t.scatter_generation,ak_palette_copy(t),t.distant,t.close_tiling);
    }

    fn ak_terrain_at(t: &AkTerrain, x: USize, z: USize) -> AkVec3 {
        let step: F32 = t.span/cast<F32>(t.cells);
        return AkVec3(cast<F32>(x)*step-t.span*0.5,t.heights[z*(t.cells+1)+x],cast<F32>(z)*step-t.span*0.5);
    }

    fn ak_terrain_sample(t: &AkTerrain, x: F32, z: F32) -> AkTerrainPoint {
        if !ak_terrain_valid(t.cells,t.span) || len(&t.heights) != (t.cells+1)*(t.cells+1) ||
            !is_finite(x) || !is_finite(z) || abs(x) > t.span*0.5 || abs(z) > t.span*0.5 { return zero<AkTerrainPoint>(); }
        let scale: F32 = cast<F32>(t.cells)/t.span;
        let u: F32 = (x+t.span*0.5)*scale;
        let v: F32 = (z+t.span*0.5)*scale;
        let i: USize = cast<USize>(ak_math_clamp(floor(u),0.0,cast<F32>(t.cells-1)));
        let j: USize = cast<USize>(ak_math_clamp(floor(v),0.0,cast<F32>(t.cells-1)));
        let a: F32 = u-cast<F32>(i);
        let b: F32 = v-cast<F32>(j);
        let off: USize = j*(t.cells+1)+i;
        let p: F32 = t.heights[off];
        let q: F32 = t.heights[off+1];
        let r: F32 = t.heights[off+t.cells+1];
        let s: F32 = t.heights[off+t.cells+2];
        let mut dx: F32 = q-p;
        let mut dz: F32 = r-p;
        let mut h: F32 = p+a*dx+b*dz;
        if a+b > 1.0 { dx = s-r; dz = s-q; h = s+(a-1.0)*dx+(b-1.0)*dz; }
        let normal: AkVec3 = ak_geo_normalize(AkVec3(-dx*scale,1.0,-dz*scale),AkVec3(0.0,1.0,0.0));
        return AkTerrainPoint(AkVec3(x,h,z),normal,true);
    }

    fn ak_world_sockets(k: USize) -> USize {
        if k < 71 || k > 136 { return 0; }
        let items: Array<USize,66> = array<Array<USize,66>>(
            1,1,1,1,1,1,0,2,
            2,1,1,1,1,1,1,1,
            1,1,2,2,1,2,0,1,
            1,0,1,1,0,1,1,1,
            1,1,1,1,1,1,1,1,
            1,1,1,1,1,1,2,2,
            1,1,2,1,2,2,0,2,
            1,2,2,1,1,0,1,1,1,1);
        return items[k-71];
    }

    fn ak_world_integral(k: USize) -> USize {
        if k < 71 || k > 136 { return 0; }
        let items: Array<USize,66> = array<Array<USize,66>>(
            0,0,1,2,0,0,3,0,
            2,3,3,0,1,1,2,0,
            0,1,0,0,2,0,0,0,
            0,1,0,0,1,0,0,1,
            0,0,3,0,0,0,1,3,
            0,1,0,0,0,3,0,0,
            0,0,0,1,0,2,2,0,
            0,1,0,0,0,0,0,0,0,1);
        return items[k-71];
    }

    fn ak_world_amount_default(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            0.15,0.0,1.0,1.5,0.75,-180.0,0.0,1.0,
            0.0,1.0,1.0,-100.0,5.0,2.0,65.0,0.0,
            24.0,2.0,1.0,0.8,0.85,0.1,0.0,12.0,
            0.5,3.0,6.0,0.5,777.0,4.0,0.15,9.0,
            53.0,1.0,6.0,0.38,14.0,7.0,6000.0,0.0,
            0.23,1.0,0.36,137.5,0.12,5.0,4.0,0.0,
            0.0,0.0,0.0,0.0,25.0,220.0,3.0,1.0,
            6.0,1.0,0.75,0.5,0.2,0.28,32.0,0.75,6.0,1.0);
        return items[k-71];
    }

    fn ak_world_amount_min(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            -8192.0,0.0,1.0,0.0,0.01,-360.0,0.0,0.001,
            0.0,1.0,0.0,-8192.0,1.0,1.0,1.0,-65536.0,
            4.0,1.0,0.001,0.0,0.0,0.0,-65536.0,0.01,
            0.0,1.0,0.01,0.0,0.0,0.1,0.01,1.0,
            0.0,0.05,0.0,0.005,1.0,1.0,128.0,0.0,
            0.0,0.0,0.01,-360.0,0.01,2.0,0.05,-360.0,
            -32768.0,0.0,0.0,0.0,1.0,0.0,0.25,0.0,
            0.05,1.0,0.05,-1.0,-1.0,0.0,-360.0,0.0,0.0,0.0);
        return items[k-71];
    }

    fn ak_world_amount_max(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            8192.0,90.0,12.0,256.0,100.0,360.0,16777215.0,1000.0,
            0.99,4.0,1.0,8192.0,12.0,12.0,16384.0,65536.0,
            512.0,8.0,1000.0,1.0,1.0,1.0,65536.0,16384.0,
            32.0,9.0,200.0,100.0,16777215.0,64.0,1.0,64.0,
            160.0,3.0,48.0,3.0,80.0,32.0,24000.0,12.0,
            1.0,1.0,1.0,360.0,1.0,12.0,512.0,360.0,
            32768.0,90.0,1.0,12.0,4096.0,30000.0,256.0,1000.0,
            4096.0,6.0,10.0,1.0,1.0,3.0,360.0,4.0,500.0,1.0);
        return items[k-71];
    }

    fn ak_world_detail_default(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            8000.0,34.0,0.2,17.0,1.25,180.0,0.0,1.0,
            64.0,450.0,17.0,100.0,1.0,0.85,31.0,0.0,
            4.0,1.0,1.0,0.0,2.0,0.2,0.0,2.0,
            1.0,1.0,7.0,1.0,0.17,0.18,0.14,0.4,
            18.0,0.6,1.0,0.2,0.5,0.3,0.2,0.0,
            0.98,1.0,0.16,30.0,0.1,8.0,0.6,4.0,
            8000.0,35.0,1.0,0.2,0.6,1.0,131.0,1.0,
            1.0,800.0,1.3,0.4,4.0,0.72,1.0,19.0,0.32,44.0);
        return items[k-71];
    }

    fn ak_world_detail_min(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            -8192.0,0.0,0.0,0.0,0.01,-360.0,0.0,0.01,
            1.0,1.0,0.0,-8192.0,0.0,0.0,0.0,-65536.0,
            0.25,0.0,0.05,-360.0,1.0,0.0,-65536.0,0.0,
            0.0,0.01,0.01,0.0,0.0,0.005,-1.0,0.02,
            0.0,-1.0,1.0,0.002,0.0,0.0,0.01,0.0,
            0.0,0.0,-1.0,0.0,-1.0,3.0,0.01,0.05,
            -32768.0,0.0,0.0,0.0,0.0,0.0,0.0,0.01,
            0.0,0.0,0.05,0.0,0.0,0.1,0.0,2.0,0.0,4.0);
        return items[k-71];
    }

    fn ak_world_detail_max(k: USize) -> F32 {
        if k < 71 || k > 136 { return 0.0; }
        let items: Array<F32,66> = array<Array<F32,66>>(
            8192.0,90.0,1.0,16777215.0,100.0,360.0,16777215.0,200.0,
            4096.0,4096.0,16777215.0,8192.0,1.0,1.0,16777215.0,65536.0,
            64.0,16.0,100.0,360.0,12.0,1.0,65536.0,4096.0,
            4.0,64.0,200.0,4.0,0.9,3.0,1.0,1.5,
            90.0,1.0,4.0,2.0,1.0,1.0,20.0,12.0,
            1.0,5.0,1.0,180.0,1.0,16.0,64.0,512.0,
            32768.0,90.0,1.0,1.0,1.0,1.0,16777215.0,100.0,
            1024.0,50000.0,10.0,6.0,512.0,10.0,6.0,240.0,1.0,256.0);
        return items[k-71];
    }

    fn ak_land_output(k: USize) -> Bool { return (k >= 12 && k <= 14) || k == 53 || k == 54 || k == 79 || k == 80 || k == 81 || k == 83 || k == 84 || k == 91 || k == 118 || k == 124 || k == 127 || k == 128 || k == 136; }

    fn ak_land_ports(kind: USize) -> USize {
        if kind >= 71 { return ak_world_sockets(kind); }
        if kind == 69 || kind == 70 { return 0; }
        if kind >= 55 && kind <= 68 {
            let extra: Array<USize,14> = array<Array<USize,14>>(0,1,2,1,1,2,1,1,1,1,2,2,2,0);
            return extra[kind-55];
        }
        if kind >= 27 && kind <= 54 {
            let count: Array<USize,28> = array<Array<USize,28>>(0,0,1,1,2,2,2,1,1,1,1,1,1,1,2,1,2,0,1,2,1,1,2,0,1,1,1,1);
            return count[kind-27];
        }
        if kind <= 2 || kind == 15 || kind == 16 { return 0; }
        if kind == 3 || kind == 4 || kind == 11 || (kind >= 22 && kind <= 24) || kind == 26 { return 2; }
        return 1;
    }

    fn ak_land_node_limit(kind: USize, detail: Bool, high: Bool) -> F32 {
        if kind == 69 {
            if detail { if high { return 32768.0; } return -32768.0; }
            if high { return 8192.0; } return 0.001;
        }
        if kind == 70 {
            if !high { return 0.0; }
            if detail { return 11.0; } return 1.0;
        }
        if kind >= 71 {
            if detail { if high { return ak_world_detail_max(kind); } return ak_world_detail_min(kind); }
            if high { return ak_world_amount_max(kind); } return ak_world_amount_min(kind);
        }
        if kind >= 55 {
            let lo: Array<F32,14> = array<Array<F32,14>>(0.0,1.0,1.0,0.0,1.0,0.0,1.0,1.0,0.001,-1.0,0.0,0.0,0.0,1.0);
            let hi: Array<F32,14> = array<Array<F32,14>>(1.0,32.0,128.0,8.0,6.0,64.0,16.0,16.0,1.0,1.0,1.0,4.0,1.0,4096.0);
            let top: Array<F32,14> = array<Array<F32,14>>(1.0,1.0,1.0,8.0,1.5,1.0,1.0,1.0,1.0,1.0,1.0,4.0,1.0,1.0);
            if detail { if high { return top[kind-55]; } if kind == 64 { return -1.0; } return 0.0; }
            if high { return hi[kind-55]; }
            return lo[kind-55];
        }
        if kind >= 27 {
            let lo: Array<F32,28> = array<Array<F32,28>>(0.0,-360.0,-360.0,0.0,-2.0,0.0,0.0,0.0,0.0,1.0,1.0,1.0,1.0,1.0,0.0,1.0,1.0,1.0,0.0,0.0,0.0,0.1,0.1,0.0,0.0,0.1,0.0,0.0);
            let hi: Array<F32,28> = array<Array<F32,28>>(1.0,360.0,360.0,1.0,2.0,1.0,4.0,1.0,1.0,64.0,64.0,96.0,32.0,32.0,1.0,32.0,64.0,128.0,0.5,1.0,1.0,64.0,64.0,1.0,1.0,64.0,1.0,1.0);
            let start: Array<F32,28> = array<Array<F32,28>>(0.0,-1.0,0.0,0.0,-1.0,-1.0,-1.0,0.001,-1.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.001,0.0,0.0,0.01,-1.0,0.0,0.0,0.01,1.0,1.0);
            let end: Array<F32,28> = array<Array<F32,28>>(1.0,1.0,8.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,0.5,1.0,1.0,1.0,1.0,1.0,1.0,1.0,4096.0,4096.0);
            if detail { if high { return end[kind-27]; } return start[kind-27]; }
            if high { return hi[kind-27]; }
            return lo[kind-27];
        }
        if kind >= 15 {
            if detail {
                if high { return 1.0; }
                if kind >= 20 && kind <= 24 { return -1.0; }
                return 0.0;
            }
            if high {
                if kind == 15 { return 128.0; }
                if kind == 16 { return 16.0; }
                if kind == 18 || kind == 19 { return 64.0; }
                if kind == 21 { return 8.0; }
                return 1.0;
            }
            if kind == 15 || kind == 16 || kind == 21 { return 0.01; }
            return 0.0;
        }
        if detail {
            let top: Array<F32,15> = array<Array<F32,15>>(0.0,8.0,8.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,8192.0,3.0,4096.0);
            if high { return top[kind]; }
            if kind == 1 || kind == 2 || kind == 14 { return 1.0; }
            if kind == 8 { return -1.0; }
            if kind == 12 { return -8192.0; }
            return 0.0;
        }
        let top: Array<F32,15> = array<Array<F32,15>>(0.0,128.0,128.0,1.0,1.0,64.0,32.0,12.0,4.0,1.0,8.0,1.0,8192.0,1.0,1.0);
        if high { return top[kind]; }
        if kind == 1 || kind == 2 || kind == 10 { return 0.05; }
        if kind == 5 { return 2.0; }
        if kind == 6 || kind == 7 { return 1.0; }
        return 0.0;
    }

    fn ak_land_integer(k: USize, detail: Bool) -> Bool {
        if k >= 71 {
            if detail { return (ak_world_integral(k) & 2) != 0; }
            return (ak_world_integral(k) & 1) != 0;
        }
        if detail { return k <= 2 || k == 13 || k == 14 || k == 53 || k == 54 || k == 70; }
        return (k >= 5 && k <= 7) || (k >= 36 && k <= 40) || k == 42 || k == 43 || k == 57 || k == 59 || k == 61 || k == 62 || k == 68;
    }

    fn ak_world_source(k: USize) -> Bool {
        return k == 77 || k == 78 || k == 89 || k == 96 || k == 97 || k == 109;
    }

    fn ak_world_port(k: USize, source: USize, second: Bool) -> Bool {
        if k >= 133 && k <= 136 { return !second && source+1 == k; }
        if k == 128 { if second { return source == 129; } return source == 124; }
        if k == 129 { if second { return source == 77; } return source == 130; }
        if k == 130 { return source == 131; }
        if k == 131 { return source < 99 && source != 93 && !ak_world_source(source) && ak_land_compatible(k,source); }
        if source >= 128 { return false; }
        if k == 119 { return source == 12; }
        if k == 127 { return source == 93; }
        if k == 126 {
            if second { return source == 126; }
            return source == 77 || source == 96 || source == 109;
        }
        if k == 124 { if second { return source == 126; } return source == 75; }
        if k >= 120 && k <= 123 {
            if !second { return source+1 == k; }
            return (k == 121 || k == 123) && source != 93 && source < 99 && !ak_world_source(source) && ak_land_compatible(k,source);
        }
        if source == 125 || source == 126 || k == 125 { return false; }
        if (k == 79 || k == 90) && second { return ak_world_source(source); }
        if k == 78 || k == 89 || k == 97 { return ak_world_source(source); }
        if k == 117 { return source == 93; }
        if k == 118 { if second { return ak_world_source(source); } return source == 93; }
        if k >= 99 { return source >= 99 && source <= 116 && source != 109; }
        if k == 71 || k == 81 { return source == 12; }
        if k == 86 { return source == 85; }
        if k == 87 { return source == 85 || source == 86; }
        if k == 88 || k == 95 { return source == 87; }
        if k == 90 || k == 98 { return source == 88; }
        if k == 91 { return source == 90; }
        if k == 94 { return source == 93; }
        if k == 82 && source == 12 { return true; }
        if k == 72 && source == 12 { return true; }
        if k == 93 || k == 96 || k == 77 { return false; }
        if source == 93 || (source >= 99 && source <= 116) || ak_world_source(source) { return false; }
        return ak_land_compatible(k,source);
    }

    fn ak_land_compatible(k: USize, source: USize) -> Bool {
        if ak_land_output(source) { return false; }
        let path: Bool = source == 50 || source == 51;
        if k == 51 || k == 52 { return path; }
        return !path;
    }

    // One-based links. A disconnected port is legal while editing.
    fn ak_land_order(nodes: &Buffer<AkLandNode>, order: &mut Array<USize,192>) -> Bool {
        let count: USize = len(nodes);
        if count > 192 { return false; }
        let mut done: Array<Bool,193> = zero<Array<Bool,193>>();
        let mut forest_grid: Bool = false;
        let mut motion: Bool = false;
        let mut infinite: Bool = false;
        let mut height: Bool = false;
        done[0] = true;
        let mut at: USize = 0;
        while at < count {
            let start: USize = at;
            for i in 0..count {
                if done[i+1] { continue; }
                let n: AkLandNode = nodes[i];
                let k: USize = n.kind;
                if k < 1 || k > 136 || n.a > count || n.b > count || n.x < -8192 || n.x > 8192 || n.y < -8192 || n.y > 8192 ||
                    !(n.amount >= ak_land_node_limit(k,false,false) && n.amount <= ak_land_node_limit(k,false,true)) ||
                    !(n.detail >= ak_land_node_limit(k,true,false) && n.detail <= ak_land_node_limit(k,true,true)) { return false; }
                if (ak_land_integer(k,false) && n.amount != floor(n.amount)) ||
                    (ak_land_integer(k,true) && n.detail != floor(n.detail)) { return false; }
                if (n.a != 0 && (ak_land_ports(k) == 0 || !ak_world_port(k,nodes[n.a-1].kind,false))) ||
                    (n.b != 0 && (ak_land_ports(k) != 2 || !ak_world_port(k,nodes[n.b-1].kind,true))) { return false; }
                if k == 73 || (k == 122 && n.amount != 0.0) {
                    let mut pending: Bool = false;
                    for j in 0..count {
                        if !done[j+1] && ((nodes[j].kind == 13 && nodes[j].detail+1.0 == n.amount) ||
                            (nodes[j].kind == 83 && nodes[j].amount == n.amount)) { pending = true; }
                    }
                    if pending { continue; }
                }
                if !done[n.a] || !done[n.b] { continue; }
                if k == 136 { if motion { return false; } motion = true; }
                if k == 125 { if forest_grid { return false; } forest_grid = true; }
                if k == 81 { if infinite { return false; } infinite = true; }
                if k == 12 { if height { return false; } height = true; }
                order[at] = i; at = at+1; done[i+1] = true;
            }
            if start == at { return false; }
        }
        return true;
    }

    fn ak_forest_present(t: &AkTerrain) -> Bool {
        for i in 0..len(&t.nodes) { if t.nodes[i].kind == 124 { return true; } }
        return false;
    }

    fn ak_terrain_tint(old: U32, layer: USize, opacity: F32) -> U32 {
        let t: F32 = ak_math_saturate(opacity);
        let mut result: U32 = 0;
        let mut remaining: U32 = 255;
        for i in 0..3 {
            let shift: U32 = cast<U32>(i*8);
            let mut w: F32 = cast<F32>((old >> shift) & 255)*(1.0-t);
            if layer == i+1 { w = w+t*255.0; }
            let mut b: U32 = cast<U32>(floor(w+0.5));
            if b > remaining { b = remaining; }
            remaining = remaining-b;
            result = result | (b << shift);
        }
        return result;
    }

    record AkPaintFilter repr(C) { enabled: Bool; low: F32; high: F32; min_y: F32; max_y: F32; }

    fn ak_terrain_accept_paint(t: &AkTerrain, i: USize, filter: AkPaintFilter) -> Bool {
        if !filter.enabled { return true; }
        if !(t.heights[i] >= filter.low && t.heights[i] <= filter.high) { return false; }
        if filter.min_y <= 0.0 && filter.max_y >= 1.0 { return true; }
        let side: USize = t.cells+1;
        let mut l: USize = i; let mut r: USize = i;
        let mut a: USize = i; let mut b: USize = i;
        if i%side != 0 { l = i-1; }
        if i%side < t.cells { r = i+1; }
        if i >= side { a = i-side; }
        if i+side < len(&t.heights) { b = i+side; }
        let scale: F32 = cast<F32>(t.cells)/t.span;
        let dx: F32 = (t.heights[r]-t.heights[l])*scale/cast<F32>(r-l);
        let dz: F32 = (t.heights[b]-t.heights[a])*scale/cast<F32>((b-a)/side);
        let y: F32 = 1.0/sqrt(1.0+dx*dx+dz*dz);
        return y >= filter.min_y && y <= filter.max_y;
    }

    // Channels 1..3 are packed relative to the area left by channels 4..11.
    // Channel zero fills their remainder. Shift removes just the selected mask.
    fn ak_terrain_paint_sample(t: &mut AkTerrain, i: USize, layer: USize, w: F32, erase: Bool) -> Bool {
        if !(w > 0.0 && w <= 1.0) || layer >= 12 || i >= len(&t.heights) ||
            (len(&t.paint) != 0 && len(&t.paint) != len(&t.heights)) { return false; }
        if layer >= 4 {
            let mut found: Bool = false;
            for j in 0..len(&t.layers) {
                if t.layers[j].channel == layer && len(&t.layers[j].mask) == len(&t.heights) { found = true; break; }
            }
            if !found { return false; }
        }
        if erase && layer < 4 {
            if layer == 0 || i >= len(&t.paint) { return false; }
            let shift: U32 = cast<U32>((layer-1)*8);
            let old: U32 = (t.paint[i] >> shift) & 255;
            let next: U32 = cast<U32>(floor(cast<F32>(old)*(1.0-w)+0.5));
            if old == next { return false; }
            t.paint[i] = (t.paint[i] & ~(U32(255) << shift)) | (next << shift);
            return true;
        }
        let mut changed: Bool = false;
        let mut covered: U32 = 0;
        let mut total: F32 = 0.0;
        let mut written: U32 = 0;
        for j in 0..len(&t.layers) {
            let l: &mut AkLandLayer = &mut t.layers[j];
            if l.channel < 4 || i >= len(&l.mask) || (erase && l.channel != layer) { continue; }
            let old: U32 = cast<U32>(l.mask[i]);
            covered = covered+old;
            // Round the cumulative weight to keep all the mask bytes within 255.
            total = total+cast<F32>(old)*(1.0-w);
            if !erase && l.channel == layer { total = total+w*255.0; }
            let mut bytes: U32 = cast<U32>(floor(total+0.5));
            if bytes > 255 { bytes = 255; }
            let next: U32 = bytes-written;
            written = bytes;
            if old != next { l.mask[i] = cast<U8>(next); changed = true; }
        }
        if layer >= 4 || written == 255 { return changed; }
        let mut old: U32 = 0;
        if i < len(&t.paint) { old = t.paint[i]; }
        let under: F32 = ak_math_saturate(1.0-cast<F32>(covered)/255.0);
        let color: U32 = ak_terrain_tint(old,layer,w/(w+under*(1.0-w)));
        if color == old { return changed; }
        if len(&t.paint) == 0 { resize(&mut t.paint,len(&t.heights)); }
        t.paint[i] = color;
        return true;
    }

    fn ak_terrain_brush(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32) -> Bool {
        if kind < 1 || kind > 3 || radius > t.span*2.0 { return false; }
        return ak_terrain_stamp(t,kind,x,z,radius,value,0.0,1.0,0,false);
    }

    fn ak_terrain_stamp(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32,
        hardness: F32, opacity: F32, layer: USize, square: Bool) -> Bool {
        return ak_terrain_stamp_mode(t,kind,x,z,radius,value,hardness,opacity,layer,square,false,zero<AkPaintFilter>());
    }

    fn ak_terrain_stamp_mode(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32,
        hardness: F32, opacity: F32, layer: USize, square: Bool, erase: Bool, filter: AkPaintFilter) -> Bool {
        let seed: U32 = t.seed;
        let prior: Buffer<F32> = buffer<F32>(0);
        return ak_terrain_stamp_grid(t,kind,x,z,radius,value,hardness,opacity,layer,square,erase,filter,&prior,zero<AkVec3>(),seed);
    }

    fn ak_terrain_stamp_grid(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32,
        hardness: F32, opacity: F32, layer: USize, square: Bool, erase: Bool, filter: AkPaintFilter,
        prior: &Buffer<F32>, domain: AkVec3, seed: U32) -> Bool {
        if !ak_terrain_valid(t.cells,t.span) || kind < 1 || kind > 5 || !(radius > 0.0 && radius <= 32768.0) ||
            !is_finite(value) || !(hardness >= 0.0 && hardness <= 1.0) || !(opacity > 0.0 && opacity <= 1.0) ||
            !(abs(x) <= t.span*0.5+radius && abs(z) <= t.span*0.5+radius) || layer >= 12 { return false; }
        let side: USize = t.cells+1;
        if len(&t.heights) != side*side || (len(&t.paint) != 0 && len(&t.paint) != side*side) { return false; }
        let scale: F32 = cast<F32>(t.cells)/t.span;
        let u: F32 = (x+t.span*0.5)*scale;
        let v: F32 = (z+t.span*0.5)*scale;
        let reach: F32 = radius*scale;
        if !(reach > 0.0) { return false; }
        // Noise shares one continuous field across the stroke's tiles. Even the
        // finer octave spans at least two cells, so samples never become white noise.
        let mut frequency: F32 = 0.0;
        if kind == 5 {
            if len(prior) != 0 && len(prior) != len(&t.heights) { return false; }
            if !(abs(domain.x) <= 4097.0 && abs(domain.z) <= 4097.0) { return false; }
            frequency = 1.0/ak_geo_max_scalar(4.0,reach*0.75);
        }
        let l: USize = cast<USize>(ak_math_clamp(floor(u-reach),0.0,cast<F32>(t.cells)));
        let r: USize = cast<USize>(ak_math_clamp(ceil(u+reach),0.0,cast<F32>(t.cells)))+1;
        let a: USize = cast<USize>(ak_math_clamp(floor(v-reach),0.0,cast<F32>(t.cells)));
        let b: USize = cast<USize>(ak_math_clamp(ceil(v+reach),0.0,cast<F32>(t.cells)))+1;
        let mut filtered: Buffer<F32> = buffer<F32>(0);
        if kind == 3 {
            resize(&mut filtered,(r-l)*(b-a));
            for j in a..b {
                for k in l..r {
                    let i: USize = j*side+k;
                    let mut sum: F32 = 0.0;
                    let mut count: F32 = 0.0;
                    if k != 0 { sum = sum+t.heights[i-1]; count = count+1.0; }
                    if k < t.cells { sum = sum+t.heights[i+1]; count = count+1.0; }
                    if j != 0 { sum = sum+t.heights[i-side]; count = count+1.0; }
                    if j < t.cells { sum = sum+t.heights[i+side]; count = count+1.0; }
                    filtered[(j-a)*(r-l)+k-l] = sum/count;
                }
            }
        }
        let mut changed: Bool = false;
        for j in a..b {
            for k in l..r {
                let i: USize = j*side+k;
                let dx: F32 = (cast<F32>(k)-u)/reach;
                let dz: F32 = (cast<F32>(j)-v)/reach;
                let mut d: F32 = dx*dx+dz*dz;
                if square { d = ak_geo_max_scalar(dx*dx,dz*dz); }
                if d >= 1.0 { continue; }
                let fall: F32 = ak_math_saturate((1.0-d)/ak_geo_max_scalar(0.00001,1.0-hardness*hardness));
                let w: F32 = fall*fall*opacity;
                if kind == 4 {
                    if ak_terrain_accept_paint(&*t,i,filter) && ak_terrain_paint_sample(t,i,layer,w,erase) { changed = true; }
                } else {
                    let y: F32 = t.heights[i];
                    let mut delta: F32 = value;
                    if kind == 2 { delta = value-y; }
                    if kind == 3 { delta = (filtered[(j-a)*(r-l)+k-l]-y)*ak_math_saturate(value); }
                    let mut base: F32 = y;
                    if kind == 5 {
                        let px: F32 = (domain.x*cast<F32>(t.cells)+cast<F32>(k))*frequency;
                        let pz: F32 = (domain.z*cast<F32>(t.cells)+cast<F32>(j))*frequency;
                        delta = value*(ak_shader_fbm(px,pz,seed,2)*2.0-1.0);
                        // Overlapping dabs keep the strongest coverage relative to
                        // the surface at mouse-down. A new stroke can add more relief.
                        if len(prior) != 0 {
                            base = (*prior)[i];
                            if abs(delta*w) <= abs(y-base) { continue; }
                        }
                    }
                    let h: F32 = ak_math_clamp(base+delta*w,-32768.0,32768.0);
                    if h != y { t.heights[i] = h; changed = true; }
                }
            }
        }
        return changed;
    }

    fn ak_terrain_ray_triangle(o: AkVec3, d: AkVec3, a: AkVec3, b: AkVec3, c: AkVec3) -> F32 {
        let u: AkVec3 = ak_geo_subtract(b,a);
        let v: AkVec3 = ak_geo_subtract(c,a);
        let p: AkVec3 = ak_geo_cross(d,v);
        let det: F32 = ak_geo_dot(u,p);
        if abs(det) < 0.00000001 { return 1.0e30; }
        let s: AkVec3 = ak_geo_subtract(o,a);
        let x: F32 = ak_geo_dot(s,p)/det;
        if x < 0.0 || x > 1.0 { return 1.0e30; }
        let q: AkVec3 = ak_geo_cross(s,u);
        let y: F32 = ak_geo_dot(d,q)/det;
        let t: F32 = ak_geo_dot(v,q)/det;
        if y < 0.0 || x+y > 1.0 || t < 0.0 { return 1.0e30; }
        return t;
    }

    fn ak_terrain_pick(t: &AkTerrain, origin: AkVec3, ray: AkVec3) -> AkTerrainPoint {
        if !ak_terrain_valid(t.cells,t.span) || len(&t.heights) != (t.cells+1)*(t.cells+1) ||
            !ak_geo_vec_finite(origin) || !ak_geo_vec_finite(ray) { return zero<AkTerrainPoint>(); }
        let mut best: F32 = 1.0e30;
        let step: F32 = t.span/cast<F32>(t.cells);
        let half: F32 = t.span*0.5;
        for z in 0..t.cells {
            let front: F32 = cast<F32>(z)*step-half-origin.z;
            let mut first: USize = 0;
            let mut last: USize = t.cells;
            if ray.z == 0.0 {
                if front > 0.00001 || front+step < -0.00001 { continue; }
            } else {
                let t0: F32 = front/ray.z;
                let t1: F32 = (front+step)/ray.z;
                let enter: F32 = ak_geo_max_scalar(0.0,ak_geo_min_scalar(t0,t1));
                let leave: F32 = ak_geo_min_scalar(best,ak_geo_max_scalar(t0,t1));
                if enter > leave+0.0001 { continue; }
                let u: F32 = (origin.x+ray.x*enter+half)/step;
                let v: F32 = (origin.x+ray.x*leave+half)/step;
                first = cast<USize>(ak_math_clamp(floor(ak_geo_min_scalar(u,v))-1.0,0.0,cast<F32>(t.cells)));
                last = cast<USize>(ak_math_clamp(floor(ak_geo_max_scalar(u,v))+2.0,0.0,cast<F32>(t.cells)));
            }
            for x in first..last {
                let a: AkVec3 = ak_terrain_at(t,x,z);
                let b: AkVec3 = ak_terrain_at(t,x+1,z);
                let c: AkVec3 = ak_terrain_at(t,x,z+1);
                let d: AkVec3 = ak_terrain_at(t,x+1,z+1);
                best = ak_geo_min_scalar(best,ak_terrain_ray_triangle(origin,ray,a,c,b));
                best = ak_geo_min_scalar(best,ak_terrain_ray_triangle(origin,ray,b,c,d));
            }
        }
        if best >= 1.0e30 { return zero<AkTerrainPoint>(); }
        let p: AkVec3 = ak_geo_add(origin,ak_geo_scale(ray,best));
        return ak_terrain_sample(t,p.x,p.z);
    }
}
