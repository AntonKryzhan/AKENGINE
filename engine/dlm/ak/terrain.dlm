module ak.terrain
import ak.shader_graph
import ak.transform

native {
    record AkTerrain repr(C) { cells: USize; span: F32; seed: U32; heights: Buffer<F32>; }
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
        return AkTerrain(cells,span,seed,move h);
    }

    fn ak_terrain_copy(t: &AkTerrain) -> AkTerrain {
        let mut h: Buffer<F32> = buffer<F32>(len(&t.heights));
        for i in 0..len(&h) { h[i] = t.heights[i]; }
        return AkTerrain(t.cells,t.span,t.seed,move h);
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

    fn ak_terrain_brush(t: &mut AkTerrain, kind: U32, x: F32, z: F32, radius: F32, value: F32) -> Bool {
        if t.cells == 0 || !(radius > 0.0 && radius <= t.span*2.0) || !is_finite(value) || !is_finite(x) || !is_finite(z) { return false; }
        let side: USize = t.cells+1;
        let original: AkTerrain = ak_terrain_copy(&*t);
        let mut changed: Bool = false;
        for i in 0..len(&t.heights) {
            let p: AkVec3 = ak_terrain_at(&original,i%side,i/side);
            let d: F32 = ((p.x-x)*(p.x-x)+(p.z-z)*(p.z-z))/(radius*radius);
            if d >= 1.0 { continue; }
            let w: F32 = (1.0-d)*(1.0-d);
            let mut delta: F32 = value;
            if kind == 2 { delta = value-p.y; }
            if kind == 3 {
                let mut sum: F32 = 0.0;
                let mut count: F32 = 0.0;
                if i%side != 0 { sum = sum+original.heights[i-1]; count = count+1.0; }
                if i%side < t.cells { sum = sum+original.heights[i+1]; count = count+1.0; }
                if i >= side { sum = sum+original.heights[i-side]; count = count+1.0; }
                if i+side < len(&t.heights) { sum = sum+original.heights[i+side]; count = count+1.0; }
                delta = (sum/count-p.y)*ak_math_saturate(value);
            }
            t.heights[i] = ak_math_clamp(p.y+delta*w,-32768.0,32768.0);
            if t.heights[i] != p.y { changed = true; }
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
        let mut best: F32 = 1.0e30;
        for z in 0..t.cells {
            for x in 0..t.cells {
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
