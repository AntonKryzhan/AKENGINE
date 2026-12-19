module ak.editor.texgen_surface
import ak.editor.chrome

native {
    // Orthographic rays and both lights share the model's local frame. The
    // tangent follows increasing U, cross(normal,tangent) follows increasing V.
    record AkTexHit repr(C) {
        valid: Bool; u: F32; v: F32; normal: AkVec3; tangent: AkVec3;
    }
    record AkTexLightRig repr(C) {
        view: AkVec3; key: AkVec3; fill: AkVec3; color: AkVec3; ambient: F32;
    }

    fn ak_tex_local(a: AkVec3, right: AkVec3, up: AkVec3, view: AkVec3) -> AkVec3 {
        return ak_geo_add(ak_geo_add(ak_geo_scale(right,a.x),ak_geo_scale(up,a.y)),ak_geo_scale(view,a.z));
    }

    fn ak_tex_lights(b: &AkTexBrowser, right: AkVec3, up: AkVec3, view: AkVec3) -> AkTexLightRig {
        let sy: F32 = sin(b.light_yaw); let cy: F32 = cos(b.light_yaw);
        let cp: F32 = cos(b.light_pitch);
        let key: AkVec3 = ak_tex_local(AkVec3(-sy*cp,sin(b.light_pitch),cy*cp),right,up,view);
        let fill: AkVec3 = ak_tex_local(AkVec3(sy*0.90630779,-0.42261826,-cy*0.90630779),right,up,view);
        let mut color: AkVec3 = AkVec3(1.0,0.94,0.84);
        if b.tint == 1 { color = AkVec3(1.0,1.0,1.0); }
        if b.tint == 2 { color = AkVec3(0.72,0.86,1.0); }
        return AkTexLightRig(view,key,fill,ak_geo_scale(color,3.14159265*b.key_light),b.ambient);
    }

    fn ak_tex_round_hit(n: AkVec3, v: F32) -> AkTexHit {
        let tangent: AkVec3 = ak_geo_normalize(AkVec3(n.z,0.0,-n.x),AkVec3(1.0,0.0,0.0));
        let mut u: F32 = 0.5;
        if n.x != 0.0 || n.z != 0.0 { u = u+atan2(n.x,n.z)*0.15915494; }
        return AkTexHit(true,u,v,n,tangent);
    }

    fn ak_tex_cube_hit(o: AkVec3, ray: AkVec3) -> AkTexHit {
        let pos: Array<F32,3> = array<Array<F32,3>>(o.x,o.y,o.z);
        let dir: Array<F32,3> = array<Array<F32,3>>(ray.x,ray.y,ray.z);
        let mut near: F32 = 8.0; let mut far: F32 = -8.0;
        let mut axis: USize = 0; let mut sign: F32 = 1.0;
        for k in 0..3 {
            if abs(dir[k]) < 0.00001 {
                if abs(pos[k]) > 0.57 { return zero<AkTexHit>(); }
            } else {
                let mut edge: F32 = 0.57;
                if dir[k] < 0.0 { edge = -0.57; }
                let a: F32 = (edge-pos[k])/dir[k]; let z: F32 = (-edge-pos[k])/dir[k];
                if a < near { near = a; axis = k; sign = edge/0.57; }
                if z > far { far = z; }
            }
        }
        if far > near { return zero<AkTexHit>(); }
        let p: AkVec3 = ak_geo_add(o,ak_geo_scale(ray,near));
        let mut n: AkVec3 = AkVec3(0.0,0.0,sign);
        let mut t: AkVec3 = AkVec3(sign,0.0,0.0);
        if axis == 0 { n = AkVec3(sign,0.0,0.0); t = AkVec3(0.0,0.0,-sign); }
        if axis == 1 { n = AkVec3(0.0,sign,0.0); t = AkVec3(1.0,0.0,0.0); }
        return AkTexHit(true,0.5+ak_geo_dot(p,t)/1.14,0.5+ak_geo_dot(p,ak_geo_cross(n,t))/1.14,n,t);
    }

    fn ak_tex_cylinder_hit(o: AkVec3, ray: AkVec3) -> AkTexHit {
        // Radius 0.58, half height 0.72. Test the visible cap first, including
        // a view straight down the axis where the side equation degenerates.
        if abs(ray.y) > 0.00001 {
            let mut sign: F32 = 1.0;
            if ray.y < 0.0 { sign = -1.0; }
            let cap: AkVec3 = ak_geo_add(o,ak_geo_scale(ray,(sign*0.72-o.y)/ray.y));
            if cap.x*cap.x+cap.z*cap.z <= 0.3364 {
                return AkTexHit(true,0.5+cap.x/1.16,0.5-sign*cap.z/1.16,AkVec3(0.0,sign,0.0),AkVec3(1.0,0.0,0.0));
            }
        }
        let a: F32 = ray.x*ray.x+ray.z*ray.z;
        let b: F32 = o.x*ray.x+o.z*ray.z;
        let d: F32 = b*b-a*(o.x*o.x+o.z*o.z-0.3364);
        if a < 0.000001 || d < 0.0 { return zero<AkTexHit>(); }
        let p: AkVec3 = ak_geo_add(o,ak_geo_scale(ray,(sqrt(d)-b)/a));
        if abs(p.y) > 0.72 { return zero<AkTexHit>(); }
        return ak_tex_round_hit(AkVec3(p.x/0.58,0.0,p.z/0.58),0.5+p.y/1.44);
    }

    fn ak_tex_hit(shape: USize, o: AkVec3, ray: AkVec3) -> AkTexHit {
        if shape == 2 { return ak_tex_cube_hit(o,ray); }
        if shape == 3 { return ak_tex_cylinder_hit(o,ray); }
        let d: F32 = 0.81-ak_geo_length_squared(o);
        if d < 0.0 { return zero<AkTexHit>(); }
        let n: AkVec3 = ak_geo_scale(ak_geo_add(o,ak_geo_scale(ray,sqrt(d))),1.0/0.9);
        // Equal area per row, including the poles.
        return ak_tex_round_hit(n,0.5+n.y*0.5);
    }

    fn ak_tex_lit(s: AkSurfaceSample, n: AkVec3, lights: AkTexLightRig) -> AkVec3 {
        let f0: AkVec3 = ak_raster_lerp(AkVec3(0.04,0.04,0.04),s.base,s.metal);
        let r: F32 = ak_tex_limit(s.rough,0.045,1.0);
        let a: F32 = r*r*r*r;
        let key: AkVec3 = ak_raster_brdf(n,lights.view,lights.key,s.base,f0,s.metal,a);
        let fill: AkVec3 = ak_raster_brdf(n,lights.view,lights.fill,s.base,f0,s.metal,a);
        let direct: AkVec3 = ak_geo_add(ak_raster_product(key,lights.color),ak_raster_product(fill,AkVec3(0.385,0.528,0.715)));
        let indirect: AkVec3 = ak_geo_scale(s.base,lights.ambient*s.ao);
        return ak_raster_tone(ak_geo_add(ak_geo_add(direct,indirect),s.emission));
    }

    fn ak_tex_tile_pixel(b: &AkTexBrowser, id: USize, x: USize, y: USize) -> U32 {
        if len(&b.bank) >= 24+(id+1)*27648 {
            let at: USize = 24+(id*9216+(95-y)*96+x)*3;
            return U32(0xff000000)|cast<U32>(b.bank[at])|(cast<U32>(b.bank[at+1])<<8)|(cast<U32>(b.bank[at+2])<<16);
        }
        return b.tiles[id][y*96+x];
    }

    fn ak_tex_surface(b: &AkTexBrowser, id: USize, size: USize, ready: Bool, pixels: &mut Buffer<U32>) -> Unit {
        let sy: F32 = sin(b.yaw); let cy: F32 = cos(b.yaw);
        let sp: F32 = sin(b.pitch); let cp: F32 = cos(b.pitch);
        let right: AkVec3 = AkVec3(cy,sy*sp,sy*cp);
        let up: AkVec3 = AkVec3(0.0,cp,-sp);
        let view: AkVec3 = AkVec3(-sy,cy*sp,cy*cp);
        let lights: AkTexLightRig = ak_tex_lights(b,right,up,view);
        let maps: &AkTexMaterialPreview = &b.material;
        resize(pixels,size*size);
        let linear: Array<F32,256> = ak_texture_linear();
        let scale: F32 = 1.0/(1.0+cast<F32>(b.zoom)*0.125);
        let step: F32 = 2.0*scale/cast<F32>(size);
        for j in 0..size {
            let y: F32 = scale-(cast<F32>(j)+0.5)*step;
            let row: USize = j*size;
            let origin: AkVec3 = ak_geo_scale(up,y);
            for i in 0..size {
                (*pixels)[row+i] = 0xff131b25;
                let x: F32 = (cast<F32>(i)+0.5)*step-scale;
                let mut h: AkTexHit = zero<AkTexHit>();
                if b.shape == 0 {
                    h.u = 0.5+x*0.5+b.pan_x; h.v = 0.5+y*0.5+b.pan_y;
                } else {
                    h = ak_tex_hit(b.shape,ak_geo_add(origin,ak_geo_scale(right,x)),view);
                    if !h.valid { continue; }
                }
                // Wrap after widening. A small negative F32 can otherwise round
                // to exactly 1.0 and address row 96 of a 96-row thumbnail.
                let u: F64 = ak_texture_normalize(cast<F64>(h.u),false);
                let v: F64 = ak_texture_normalize(cast<F64>(h.v),false);
                let mut s: AkSurfaceSample = zero<AkSurfaceSample>();
                if ready {
                    let tex: AkTextureSample = ak_texture_bilinear(&maps.albedo,0,u,v,false,&linear);
                    if tex.alpha <= 0.00001 { continue; }
                    s.base = ak_geo_scale(tex.color,1.0/tex.alpha); s.opacity = tex.alpha;
                } else {
                    let px: U32 = ak_tex_tile_pixel(b,id,cast<USize>(floor(u*96.0))%96,cast<USize>(floor(v*96.0))%96);
                    s.base = ak_texture_unpack(px|U32(0xff000000),&linear).color; s.opacity = 1.0;
                }
                if b.shape == 0 {
                    (*pixels)[row+i] = ak_raster_mix(0xff131b25,s.base,s.opacity,&linear);
                    continue;
                }
                let mut n: AkVec3 = h.normal;
                s.rough = 0.55; s.ao = 1.0;
                if ready {
                    let mra: AkVec3 = ak_texture_bilinear(&maps.mra,0,u,v,false,&linear).color;
                    s.metal = mra.x; s.rough = mra.y; s.ao = mra.z;
                    if len(&maps.normal.levels) != 0 {
                        let rgb: AkVec3 = ak_texture_bilinear(&maps.normal,0,u,v,false,&linear).color;
                        let local: AkVec3 = ak_geo_subtract(ak_geo_scale(rgb,2.0),AkVec3(1.0,1.0,1.0));
                        n = ak_shader_normal(h.normal,h.tangent,ak_geo_cross(h.normal,h.tangent),local);
                    }
                    if len(&maps.emission.levels) != 0 { s.emission = ak_texture_bilinear(&maps.emission,0,u,v,false,&linear).color; }
                }
                (*pixels)[row+i] = ak_raster_mix(0xff131b25,ak_tex_lit(s,n,lights),s.opacity,&linear);
            }
        }
    }

    // Selection, pose and map availability determine the cached image. A card
    // hover or a background thumbnail must not re-light the full preview.
    fn ak_tex_prepare_surface(b: &mut AkTexBrowser, choice: USize, width: USize) -> Unit {
        let ready: Bool = b.material.id == choice && len(&b.material.albedo.levels) != 0;
        let mut size: USize = width;
        if b.capture >= 2 && size > 144 { size = 144; }
        if b.raster_id == choice && b.raster_shape == b.shape && b.raster_pbr == ready &&
            (b.raster_size == size || b.raster_size == width) { return; }
        let mut pixels: Buffer<U32> = ak_tex_take_pixels(&mut b.raster);
        ak_tex_surface(&*b,choice-1,size,ready,&mut pixels);
        b.raster = move pixels; b.raster_size = size; b.raster_id = choice;
        b.raster_shape = b.shape; b.raster_pbr = ready;
    }
}
