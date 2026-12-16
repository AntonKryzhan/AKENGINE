module ak.editor.texgen_lighting
import ak.editor.texgen_bake

native {
    record AkTexLight repr(C) { direction: AkVec3; halfway: AkVec3; fresnel: F32; }

    fn ak_tex_light(b: &AkTexBrowser) -> AkTexLight {
        let az: F32 = b.light_yaw-0.58; let el: F32 = b.light_pitch+0.58;
        let l: AkVec3 = AkVec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
        let h: AkVec3 = ak_geo_normalize(AkVec3(l.x,l.y,1.0+l.z),AkVec3(0.0,0.0,1.0));
        let f: F32 = 1.0-h.z;
        return AkTexLight(l,h,f*f*f*f*f);
    }

    // Wrap both axes at texel centers. The low byte of the Vulkan readback is red.
    fn ak_tex_rgb_blend(a: U32, b: U32, w: U32) -> U32 {
        let k: U32 = 256-w;
        let rb: U32 = ((a&0xff00ff)*k+(b&0xff00ff)*w+0x800080)>>8;
        let g: U32 = ((a&0xff00)*k+(b&0xff00)*w+0x8000)>>8;
        return (rb&0xff00ff)|(g&0xff00);
    }

    fn ak_tex_mix_sample(a: AkTexSample, b: AkTexSample, w: U32) -> AkTexSample {
        return AkTexSample(ak_tex_rgb_blend(a.color,b.color,w),ak_tex_rgb_blend(a.normal,b.normal,w),
            ak_tex_rgb_blend(a.mra,b.mra,w),ak_tex_rgb_blend(a.emission,b.emission,w));
    }

    fn ak_tex_sample(pixels: &Buffer<AkTexSample>, u: F32, v: F32) -> AkTexSample {
        let x: F32 = u*256.0+255.5; let y: F32 = (1.0-v)*256.0+255.5;
        let x0: USize = cast<USize>(floor(x))%256; let x1: USize = (x0+1)%256;
        let y0: USize = (cast<USize>(floor(y))%256)*256; let y1: USize = (y0+256)%65536;
        let fx: U32 = cast<U32>(floor((x-floor(x))*256.0));
        let fy: U32 = cast<U32>(floor((y-floor(y))*256.0));
        let a: AkTexSample = ak_tex_mix_sample((*pixels)[y0+x0],(*pixels)[y0+x1],fx);
        let b: AkTexSample = ak_tex_mix_sample((*pixels)[y1+x0],(*pixels)[y1+x1],fx);
        return ak_tex_mix_sample(a,b,fy);
    }

    fn ak_tex_component(rgb: U32) -> F32 { return cast<F32>(rgb&255)*(1.0/255.0); }

    fn ak_tex_display(base: F32, glow: F32, diffuse: F32, specular: F32, metal: F32, fresnel: F32) -> U32 {
        let albedo: F32 = base*base;
        let f0: F32 = 0.04+(albedo-0.04)*metal;
        let f: F32 = f0+(1.0-f0)*fresnel;
        let value: F32 = albedo*diffuse*(1.0-f)+specular*f+glow*glow;
        let mapped: F32 = value*(1.0+value*0.16)/(1.0+value);
        return cast<U32>(floor(255.0*sqrt(ak_tex_limit(mapped,0.0,1.0))+0.5));
    }

    // Orthographic view along +Z. The normal map uses the UV frame of the hit face.
    fn ak_tex_lit(s: AkTexSample, n: AkVec3, tangent: AkVec3, light: AkTexLight) -> U32 {
        let tx: F32 = ak_tex_component(s.normal)*2.0-1.0;
        let ty: F32 = ak_tex_component(s.normal>>8)*2.0-1.0;
        let tz: F32 = ak_tex_component(s.normal>>16)*2.0-1.0;
        let bitangent: AkVec3 = ak_geo_cross(n,tangent);
        let detail: AkVec3 = ak_geo_add(ak_geo_scale(tangent,tx),ak_geo_scale(bitangent,ty));
        let normal: AkVec3 = ak_geo_normalize(ak_geo_add(ak_geo_scale(n,tz),detail),n);
        let metal: F32 = ak_tex_component(s.mra);
        let rough: F32 = ak_tex_limit(ak_tex_component(s.mra>>8),0.14,1.0);
        let ao: F32 = ak_tex_component(s.mra>>16);
        let nl: F32 = ak_tex_limit(ak_geo_dot(normal,light.direction),0.0,1.0);
        let nv: F32 = ak_tex_limit(normal.z,0.001,1.0);
        let nh: F32 = ak_tex_limit(ak_geo_dot(normal,light.halfway),0.0,1.0);
        // GGX with Schlick masking. Occlusion attenuates the studio fill only.
        let a2: F32 = rough*rough*rough*rough;
        let d: F32 = 1.0+nh*nh*(a2-1.0);
        let k: F32 = (1.0+rough)*(1.0+rough)*0.125;
        let vis: F32 = (nv*(1.0-k)+k)*(nl*(1.0-k)+k);
        let fill: F32 = (0.22+0.09*normal.y)*ao;
        let diffuse: F32 = (fill+1.48*nl)*(1.0-metal);
        let specular: F32 = fill*(1.7-rough)+0.37*nl*a2/(d*d*vis);
        let red: U32 = ak_tex_display(ak_tex_component(s.color),ak_tex_component(s.emission),diffuse,specular,metal,light.fresnel);
        let green: U32 = ak_tex_display(ak_tex_component(s.color>>8),ak_tex_component(s.emission>>8),diffuse,specular,metal,light.fresnel);
        let blue: U32 = ak_tex_display(ak_tex_component(s.color>>16),ak_tex_component(s.emission>>16),diffuse,specular,metal,light.fresnel);
        return U32(0xff000000)|(red<<16)|(green<<8)|blue;
    }
}
