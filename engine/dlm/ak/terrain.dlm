module ak.terrain
import ak.shader_graph
import ak.transform

native {
    record AkLandNode repr(C) { kind: USize; a: USize; b: USize; amount: F32; detail: F32; x: I32; y: I32; }
    record AkLandLayer repr(C) { channel: USize; pixels: Buffer<U32>; }
    record AkTerrain repr(C) {
        cells: USize; span: F32; seed: U32; heights: Buffer<F32>;
        paint: Buffer<U32>; nodes: Buffer<AkLandNode>; layers: Buffer<AkLandLayer>;
    }
    record AkTerrainPoint repr(C) { p: AkVec3; n: AkVec3; hit: Bool; }

    fn ak_terrain_valid(cells: USize, span: F32) -> Bool {
        return cells >= 4 && cells <= 256 && span >= 1.0 && span <= 16384.0;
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
        return AkTerrain(cells,span,seed,move h,buffer<U32>(0),buffer<AkLandNode>(0),buffer<AkLandLayer>(0));
    }

    fn ak_terrain_copy(t: &AkTerrain) -> AkTerrain {
        let mut h: Buffer<F32> = buffer<F32>(len(&t.heights));
        for i in 0..len(&h) { h[i] = t.heights[i]; }
        let mut paint: Buffer<U32> = buffer<U32>(len(&t.paint));
        for i in 0..len(&paint) { paint[i] = t.paint[i]; }
        let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(len(&t.nodes));
        for i in 0..len(&nodes) { nodes[i] = t.nodes[i]; }
        let mut layers: Buffer<AkLandLayer> = buffer<AkLandLayer>(0);
        for i in 0..len(&t.layers) {
            let mut pixels: Buffer<U32> = buffer<U32>(len(&t.layers[i].pixels));
            for j in 0..len(&pixels) { pixels[j] = t.layers[i].pixels[j]; }
            push(&mut layers,AkLandLayer(t.layers[i].channel,move pixels));
        }
        return AkTerrain(t.cells,t.span,t.seed,move h,move paint,move nodes,move layers);
    }

    fn ak_terrain_at(t: &AkTerrain, x: USize, z: USize) -> AkVec3 {
        let step: F32 = t.span/cast<F32>(t.cells);
        return AkVec3(cast<F32>(x)*step-t.span*0.5,t.heights[z*(t.cells+1)+x],cast<F32>(z)*step-t.span*0.5);
    }

    fn ak_terrain_sample(t: &AkTerrain, x: F32, z: F32) -> AkTerrainPoint {
        if t.cells == 0 || !is_finite(x) || !is_finite(z) || abs(x) > t.span*0.5 || abs(z) > t.span*0.5 { return zero<AkTerrainPoint>(); }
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

    fn ak_land_output(k: USize) -> Bool { return (k >= 12 && k <= 14) || k == 53 || k == 54; }

    fn ak_land_ports(kind: USize) -> USize {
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
            if detail { return 3.0; } return 1.0;
        }
        if kind > 70 { return 0.0; }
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
        if detail { return k <= 2 || k == 13 || k == 14 || k == 53 || k == 54 || k == 70; }
        return (k >= 5 && k <= 7) || (k >= 36 && k <= 40) || k == 42 || k == 43 || k == 57 || k == 59 || k == 61 || k == 62 || k == 68;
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
        let mut height: Bool = false;
        done[0] = true;
        let mut at: USize = 0;
        while at < count {
            let start: USize = at;
            for i in 0..count {
                if done[i+1] { continue; }
                let n: AkLandNode = nodes[i];
                let k: USize = n.kind;
                if k < 1 || k > 70 || n.a > count || n.b > count || n.x < -8192 || n.x > 8192 || n.y < -8192 || n.y > 8192 ||
                    !(n.amount >= ak_land_node_limit(k,false,false) && n.amount <= ak_land_node_limit(k,false,true)) ||
                    !(n.detail >= ak_land_node_limit(k,true,false) && n.detail <= ak_land_node_limit(k,true,true)) { return false; }
                if (ak_land_integer(k,false) && n.amount != floor(n.amount)) ||
                    (ak_land_integer(k,true) && n.detail != floor(n.detail)) { return false; }
                if (n.a != 0 && (ak_land_ports(k) == 0 || !ak_land_compatible(k,nodes[n.a-1].kind))) ||
                    (n.b != 0 && (ak_land_ports(k) != 2 || !ak_land_compatible(k,nodes[n.b-1].kind))) { return false; }
                if !done[n.a] || !done[n.b] { continue; }
                if k == 12 { if height { return false; } height = true; }
                order[at] = i; at = at+1; done[i+1] = true;
            }
            if start == at { return false; }
        }
        return true;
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

    fn ak_terrain_brush(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32) -> Bool {
        if kind < 1 || kind > 3 || radius > t.span*2.0 { return false; }
        return ak_terrain_stamp(t,kind,x,z,radius,value,0.0,1.0,0,false);
    }

    fn ak_terrain_stamp(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32,
        hardness: F32, opacity: F32, layer: USize, square: Bool) -> Bool {
        if !ak_terrain_valid(t.cells,t.span) || kind < 1 || kind > 5 || !(radius > 0.0 && radius <= 32768.0) ||
            !is_finite(value) || !(hardness >= 0.0 && hardness <= 1.0) || !(opacity > 0.0 && opacity <= 1.0) ||
            !(abs(x) <= t.span*0.5+radius && abs(z) <= t.span*0.5+radius) || layer > 3 { return false; }
        let side: USize = t.cells+1;
        if len(&t.heights) != side*side || (len(&t.paint) != 0 && len(&t.paint) != side*side) { return false; }
        let scale: F32 = cast<F32>(t.cells)/t.span;
        let u: F32 = (x+t.span*0.5)*scale;
        let v: F32 = (z+t.span*0.5)*scale;
        let reach: F32 = radius*scale;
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
                    if len(&t.paint) == 0 { resize(&mut t.paint,side*side); }
                    let color: U32 = ak_terrain_tint(t.paint[i],layer,w);
                    if color != t.paint[i] { changed = true; t.paint[i] = color; }
                } else {
                    let y: F32 = t.heights[i];
                    let mut delta: F32 = value;
                    if kind == 2 { delta = value-y; }
                    if kind == 3 { delta = (filtered[(j-a)*(r-l)+k-l]-y)*ak_math_saturate(value); }
                    if kind == 5 { delta = value*(ak_shader_hash(cast<I32>(k),cast<I32>(j),t.seed)*2.0-1.0); }
                    let h: F32 = ak_math_clamp(y+delta*w,-32768.0,32768.0);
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
