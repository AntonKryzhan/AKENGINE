module ak.editor.land_tree
import ak.editor.land_layout

native {
    record AkBough repr(C) {
        count: USize; length: F32; angle: F32; spread: F32; from_: F32; to_: F32;
        radius: F32; bend: F32; step: F32; jitter: F32; taper: F32; gravity: F32;
    }
    record AkSpecies repr(C) {
        seed: U32; variance: F32; height: F32; radius: F32; taper: F32; bend: F32;
        levels: Array<AkBough,8>; depth: USize; width: F32; crown: F32;
        leaves: USize; shape: USize; long_: F32; wide: F32;
        ridges: F32; tone: F32; veins: F32; hue: F32; bark: USize; leaf: USize;
        wind: Bool; collision: F32; rings: USize; sides: USize; budget: USize; error: F32;
    }
    record AkTreeLimb repr(C) { origin: AkVec3; axis: AkVec3; curve: AkVec3; radius: F32; taper: F32; key: U32; }

    fn ak_grove_species(nodes: &Buffer<AkLandNode>, id: USize) -> AkSpecies {
        let mut g: AkSpecies = zero<AkSpecies>();
        g.height = 4.0; g.radius = 0.18; g.taper = 0.15; g.width = 1.0;
        g.long_ = 0.38; g.wide = 0.2; g.shape = 1;
        g.ridges = 14.0; g.tone = 0.5; g.veins = 7.0; g.hue = 0.3;
        g.rings = 5; g.sides = 8; g.wind = true; g.collision = 1.0;
        let mut ids: Array<USize,192> = zero<Array<USize,192>>();
        let mut at: USize = id; let mut n: USize = 0;
        while at > 0 && at <= len(nodes) && n < 192 {
            ids[n] = at; n = n+1; at = nodes[at-1].a;
        }
        if n == 0 || nodes[ids[n-1]-1].kind != 99 { return g; }
        for i in 0..n {
            let v: AkLandNode = nodes[ids[n-1-i]-1];
            let k: USize = v.kind; let a: F32 = v.amount; let b: F32 = v.detail;
            if k == 99 { g.seed = cast<U32>(a); g.variance = b; }
            if k == 100 { g.height = a; g.radius = b; }
            if k == 101 { g.taper = a; g.bend = b; }
            if k == 102 && g.depth < 8 {
                g.levels[g.depth] = AkBough(cast<USize>(a),b,53.0,18.0,0.23,0.98,0.36,0.16,137.5,30.0,0.12,0.1);
                g.depth = g.depth+1;
            }
            if g.depth > 0 {
                let r: &mut AkBough = &mut g.levels[g.depth-1];
                if k == 103 { r.angle = a; r.spread = b; }
                if k == 111 { r.from_ = a; r.to_ = b; }
                if k == 113 { r.radius = a; r.bend = b; }
                if k == 114 { r.step = a; r.jitter = b; }
                if k == 115 { r.taper = a; r.gravity = b; }
            }
            if k == 104 { g.width = a; g.crown = b; }
            if k == 105 { g.leaves = cast<USize>(a); g.shape = cast<USize>(b); }
            if k == 106 { g.long_ = a; g.wide = b; }
            if k == 107 { g.ridges = a; g.tone = b; }
            if k == 108 { g.veins = a; g.hue = b; }
            if k == 109 { g.budget = cast<USize>(a); g.error = b; }
            if k == 110 { g.bark = cast<USize>(a); g.leaf = cast<USize>(b); }
            if k == 112 { g.wind = a != 0.0; g.collision = b; }
            if k == 116 { g.rings = cast<USize>(a); g.sides = cast<USize>(b); }
        }
        return g;
    }

    fn ak_grove_point(b: AkTreeLimb, t: F32) -> AkVec3 {
        return ak_geo_add(b.origin,ak_geo_add(ak_geo_scale(b.axis,t),ak_geo_scale(b.curve,t*t)));
    }
    fn ak_grove_tangent(b: AkTreeLimb, t: F32) -> AkVec3 {
        return ak_geo_normalize(ak_geo_add(b.axis,ak_geo_scale(b.curve,2.0*t)),AkVec3(0.0,1.0,0.0));
    }
    fn ak_grove_right(axis: AkVec3) -> AkVec3 {
        let mut up: AkVec3 = AkVec3(0.0,1.0,0.0);
        if abs(axis.y) > 0.95 { up = AkVec3(0.0,0.0,1.0); }
        return ak_geo_normalize(ak_geo_cross(axis,up),AkVec3(1.0,0.0,0.0));
    }
    fn ak_grove_radial(t: AkVec3, right: AkVec3, a: F32) -> AkVec3 {
        return ak_geo_add(ak_geo_scale(right,cos(a)),ak_geo_scale(ak_geo_cross(t,right),sin(a)));
    }

    fn ak_grove_tube(mesh: &mut AkMesh, b: AkTreeLimb, rings: USize, sides: USize) -> Unit {
        let first: USize = len(&mesh.vertices);
        let mut right: AkVec3 = ak_grove_right(ak_grove_tangent(b,0.0));
        for j in 0..rings+1 {
            let t: F32 = cast<F32>(j)/cast<F32>(rings);
            let center: AkVec3 = ak_grove_point(b,t);
            let axis: AkVec3 = ak_grove_tangent(b,t);
            right = ak_geo_normalize(ak_geo_cross(ak_geo_cross(axis,right),axis),ak_grove_right(axis));
            for k in 0..sides+1 {
                let u: F32 = cast<F32>(k)/cast<F32>(sides);
                let n: AkVec3 = ak_grove_radial(axis,right,6.2831853*u);
                let p: AkVec3 = ak_geo_add(center,ak_geo_scale(n,b.radius*ak_math_lerp(1.0,b.taper,t)));
                ak_mesh_vertex(mesh,p,n,0.006+u*0.488,t);
                if k > 0 && j > 0 {
                    let at: U32 = cast<U32>(len(&mesh.vertices)-1);
                    let a: U32 = at-cast<U32>(sides+1);
                    ak_mesh_triangle(mesh,a-1,a,at);
                    ak_mesh_triangle(mesh,a-1,at,at-1);
                }
            }
        }
        for level in 0..2 {
            let steps: USize = 1+rings/(2+level*2);
            let mut cuts: USize = sides*2/(3+level*2);
            if cuts < 3 { cuts = 3; }
            for j in 0..steps {
                let low: USize = first+(j*rings/steps)*(sides+1);
                let high: USize = first+((j+1)*rings/steps)*(sides+1);
                for k in 0..cuts {
                    let l: USize = k*sides/cuts; let r: USize = (k+1)*sides/cuts;
                    ak_mesh_reduced_face(&mut mesh.levels[level],low+l,low+r,high+r);
                    ak_mesh_reduced_face(&mut mesh.levels[level],low+l,high+r,high+l);
                }
            }
        }
    }

    fn ak_grove_leaf(mesh: &mut AkMesh, g: &AkSpecies, b: AkTreeLimb, j: USize) -> Unit {
        let a: I32 = cast<I32>(j);
        let t: F32 = 0.24+0.76*(cast<F32>(j)+ak_shader_hash(a,7,b.key))/cast<F32>(g.leaves);
        let origin: AkVec3 = ak_grove_point(b,t);
        let axis: AkVec3 = ak_grove_tangent(b,t);
        let rad: AkVec3 = ak_grove_radial(axis,ak_grove_right(axis),6.2831853*ak_shader_hash(a,9,b.key));
        let size: F32 = 1.0+g.variance*(ak_shader_hash(a,4,b.key)*2.0-1.0);
        let tip: AkVec3 = ak_geo_scale(ak_geo_normalize(ak_geo_add(rad,ak_geo_scale(axis,0.58)),axis),g.long_*size);
        let side: AkVec3 = ak_geo_scale(ak_geo_cross(axis,rad),g.wide*size*0.5);
        let normal: AkVec3 = ak_geo_normalize(ak_geo_cross(side,tip),axis);
        let first: U32 = cast<U32>(len(&mesh.vertices));
        for r in 0..4 {
            let v: F32 = cast<F32>(r)/3.0;
            let mut width: F32 = 0.06+0.94*sin(3.14159265*v);
            if g.shape == 2 { width = (1.0-v)*0.32+0.025; }
            if g.shape == 3 { width = 0.1+0.95*sin(v*2.5); }
            if g.shape == 4 { width = 0.14+0.88*sin(v*2.2+0.8); }
            let mid: AkVec3 = ak_geo_add(origin,ak_geo_add(ak_geo_scale(tip,v),ak_geo_scale(normal,0.14*g.long_*sin(v*3.14159))));
            ak_mesh_vertex(mesh,ak_geo_subtract(mid,ak_geo_scale(side,width)),normal,0.508,v);
            ak_mesh_vertex(mesh,ak_geo_add(mid,ak_geo_scale(side,width)),normal,0.992,v);
            if r == 0 { continue; }
            let h: U32 = first+cast<U32>((r-1)*2);
            ak_mesh_triangle(mesh,h,h+1,h+3); ak_mesh_triangle(mesh,h,h+3,h+2);
            ak_mesh_triangle(mesh,h+3,h+1,h); ak_mesh_triangle(mesh,h+2,h+3,h);
        }
        for l in 0..2 {
            if l == 1 && j%2 != 0 { continue; }
            let h: USize = cast<USize>(first);
            ak_mesh_reduced_face(&mut mesh.levels[l],h,h+3,h+6);
            ak_mesh_reduced_face(&mut mesh.levels[l],h,h+6,h+2);
            ak_mesh_reduced_face(&mut mesh.levels[l],h+6,h+3,h);
            ak_mesh_reduced_face(&mut mesh.levels[l],h+2,h+6,h);
        }
    }

    fn ak_grove_build(g: &AkSpecies) -> AkMesh {
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds = ak_geo_empty_aabb();
        if g.budget < 128 { return move mesh; }
        resize(&mut mesh.levels,2);
        mesh.levels[0].error = g.error; mesh.levels[1].error = g.error*2.8;
        let mut limbs: Buffer<AkTreeLimb> = buffer<AkTreeLimb>(0);
        let phase: F32 = ak_shader_hash(7,3,g.seed)*6.2831853;
        let curve: AkVec3 = AkVec3(g.bend*g.height*cos(phase),0.0,g.bend*g.height*sin(phase));
        push(&mut limbs,AkTreeLimb(AkVec3(0.0,0.0,0.0),AkVec3(0.0,g.height,0.0),curve,g.radius,g.taper,g.seed));
        let mut from_: USize = 0; let mut end: USize = 1;
        for depth in 0..g.depth+1 {
            let mut rings: USize = g.rings/(depth+1);
            let mut sides: USize = g.sides/(depth+1);
            if rings < 2 { rings = 2; } if sides < 3 { sides = 3; }
            while 2*rings*sides > g.budget/2 && rings > 2 { rings = rings-1; }
            let mut limit: USize = g.budget;
            if g.leaves > 0 { limit = g.budget/2; }
            let remaining: USize = (limit-len(&mesh.indices)/3)/(g.depth+1-depth);
            let mut count: USize = remaining/(2*rings*sides);
            if count == 0 && len(&mesh.indices)/3+2*rings*sides <= limit { count = 1; }
            if count == 0 { break; }
            if count > end-from_ { count = end-from_; }
            for i in 0..count {
                let b: AkTreeLimb = limbs[from_+i*(end-from_)/count];
                ak_grove_tube(&mut mesh,b,rings,sides);
            }
            if count < end-from_ {
                for i in 0..count { limbs[from_+i] = limbs[from_+i*(end-from_)/count]; }
                end = from_+count; resize(&mut limbs,end);
            }
            if depth == g.depth || len(&mesh.indices)/3+12 > limit { break; }
            let r: AkBough = g.levels[depth];
            for p in from_..end {
                let b: AkTreeLimb = limbs[p];
                for j in 0..r.count {
                    let k: I32 = cast<I32>(j);
                    let key: U32 = wrapping_mul(b.key ^ cast<U32>(j+1),U32(0x9e3779b9));
                    let t: F32 = ak_math_lerp(r.from_,r.to_,(cast<F32>(j)+ak_shader_hash(k,8,b.key))/cast<F32>(r.count));
                    let axis: AkVec3 = ak_grove_tangent(b,t);
                    let phi: F32 = (r.step*cast<F32>(j)+r.jitter*(ak_shader_hash(k,13,b.key)*2.0-1.0))*0.01745329252+phase;
                    let rad: AkVec3 = ak_grove_radial(axis,ak_grove_right(axis),phi);
                    let a: F32 = (r.angle+r.spread*(ak_shader_hash(k,25,b.key)*2.0-1.0))*0.01745329252;
                    let dir: AkVec3 = ak_geo_add(ak_geo_scale(axis,cos(a)),ak_geo_scale(rad,sin(a)));
                    let mut length: F32 = ak_geo_length(b.axis)*r.length*(1.0+g.variance*(2.0*ak_shader_hash(k,15,b.key)-1.0));
                    if depth == 0 { length = length*g.width*ak_geo_max_scalar(0.05,1.0+g.crown*(1.0-2.0*t)); }
                    length = ak_math_clamp(length,0.005,128.0);
                    let bow: AkVec3 = ak_geo_add(ak_geo_scale(rad,r.bend*length),AkVec3(0.0,-r.gravity*length,0.0));
                    let radius: F32 = ak_geo_max_scalar(0.001,b.radius*ak_math_lerp(1.0,b.taper,t)*r.radius);
                    push(&mut limbs,AkTreeLimb(ak_grove_point(b,t),ak_geo_scale(dir,length),bow,radius,r.taper,key));
                }
            }
            from_ = end; end = len(&limbs);
        }
        for j in 0..g.leaves {
            if len(&mesh.indices)/3+12 > g.budget { break; }
            for i in from_..end {
                if len(&mesh.indices)/3+12 > g.budget { break; }
                ak_grove_leaf(&mut mesh,g,limbs[i],j);
            }
        }
        let size: USize = len(&mesh.indices);
        push(&mut mesh.ranges,AkMeshRange(0,size,0));
        for i in 0..2 {
            let n: USize = len(&mesh.levels[i].indices);
            push(&mut mesh.levels[i].ranges,AkMeshRange(0,n,0));
        }
        return move mesh;
    }

    fn ak_grove_atlas(g: &AkSpecies, t: &AkTerrain, channel: USize) -> Buffer<U32> {
        let mut result: Buffer<U32> = buffer<U32>(32768);
        for half in 0..2 {
            let mut layer: USize = g.bark;
            if half == 1 { layer = g.leaf; }
            let mut slot: USize = len(&t.layers);
            for j in 0..len(&t.layers) { if t.layers[j].channel+1 == layer { slot = j; } }
            for i in 0..16384 {
                let x: USize = i%128; let y: USize = i/128; let at: USize = y*256+x+half*128;
                if channel != 0 {
                    result[at] = 0xff000000;
                    if channel == 1 { result[at] = 0xffff8080; }
                    if channel == 2 { result[at] = 0xff00ccff; }
                    if slot < len(&t.layers) && len(&t.layers[slot].pbr) == 49152 {
                        result[at] = t.layers[slot].pbr[i+(channel-1)*16384] | U32(0xff000000);
                    }
                    continue;
                }
                if slot < len(&t.layers) && ak_land_pixels_valid(&t.layers[slot]) {
                    result[at] = t.layers[slot].pixels[i] | U32(0xff000000); continue;
                }
                let u: F32 = cast<F32>(x)/127.0; let v: F32 = cast<F32>(y)/127.0;
                let noise: F32 = ak_shader_hash(cast<I32>(x),cast<I32>(y),g.seed);
                if half == 0 {
                    let h: F32 = sin(6.2831853*g.ridges*u+1.7*sin(v*11.0+u*23.0)+noise*0.8);
                    let w: F32 = (0.22+g.tone*0.72)*(0.59+0.22*h+0.18*noise);
                    result[at] = ak_image_rgba(ak_texture_byte(w),ak_texture_byte(w*0.69),ak_texture_byte(w*0.43),255);
                } else {
                    let d: F32 = abs(2.0*u-1.0);
                    let vein: F32 = ak_math_saturate(1.0-abs(sin((v-d*0.22)*g.veins*3.14159))*6.0);
                    let w: F32 = 0.37+noise*0.11+0.14*vein+0.26*ak_math_saturate(1.0-d*19.0)+0.12*v;
                    result[at] = ak_image_rgba(ak_texture_byte(w*(0.17+g.hue)),ak_texture_byte(w*(1.02-g.hue*0.39)),ak_texture_byte(w*0.19),255);
                }
            }
        }
        return move result;
    }

    fn ak_grove_install(lib: &mut AkMeshLibrary, t: &AkTerrain, g: &AkSpecies) -> AkMeshBinding {
        let mut m: AkMesh = ak_grove_build(g);
        if len(&m.indices) == 0 { return zero<AkMeshBinding>(); }
        let b: AkMeshBinding = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
        push(&mut lib.meshes,move m);
        let mut mat: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        let tex: USize = len(&lib.textures);
        mat.texture = AkTextureMap(tex,1.0,1.0,0.0,0.0,true);
        let mut count: USize = 1;
        if (g.bark > 0 || g.leaf > 0) && ak_land_has_pbr(t) {
            count = 4;
            mat.maps.images = array<Array<USize,4>>(tex+1,tex+2,tex+2,tex+3);
            mat.maps.clamp_mask = 15; mat.maps.normal_scale = 1.0; mat.maps.occlusion = 1.0;
            mat.surface.roughness = 1.0; mat.surface.metallic = 1.0; mat.surface.emission = AkVec3(1.0,1.0,1.0);
        }
        for j in 0..count {
            let pixels: Buffer<U32> = ak_grove_atlas(g,t,j);
            let image: AkTexture = ak_texture_build_mode(AkImage(256,128,move pixels,true),&lib.linear,j == 1 || j == 2);
            push(&mut lib.textures,move image);
        }
        if g.wind { mat.effect = 2; }
        push(&mut lib.materials,mat);
        return b;
    }
}
