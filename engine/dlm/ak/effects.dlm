module ak.effects
import ak.transform

native {
    record AkEmitter repr(C) {
        mode: U32; seed: U32; rate: F32; lifetime: F32; delay: F32;
        speed: F32; spread: F32; drag: F32; acceleration: AkVec3;
        size: F32; end_size: F32; spin: F32; color: AkVec3; end_color: AkVec3; opacity: F32;
    }
    record AkParticleSpan repr(C) { first: U64; count: USize; time: F64; }
    record AkParticle repr(C) { offset: AkVec3; size: F32; angle: F32; color: AkVec3; alpha: F32; age: F32; }
    record AkSurfaceEdit repr(C) {
        enabled: Bool; color: AkVec3; roughness: F32; metallic: F32; emission: AkVec3; opacity: F32; normal_scale: F32; occlusion: F32;
    }

    fn ak_emitter_default() -> AkEmitter {
        return AkEmitter(1,1,48.0,1.6,0.0,3.0,32.0,0.45,AkVec3(0.0,-2.5,0.0),
            0.24,0.04,85.0,AkVec3(1.0,0.78,0.19),AkVec3(1.0,0.08,0.01),0.93);
    }

    fn ak_effect_rgb(v: AkVec3, limit: F32) -> Bool {
        return ak_geo_vec_finite(v) && v.x >= 0.0 && v.y >= 0.0 && v.z >= 0.0 &&
            v.x <= limit && v.y <= limit && v.z <= limit;
    }

    fn ak_surface_edit_valid(m: AkSurfaceEdit) -> Bool {
        return ak_effect_rgb(m.color,1.0) && ak_effect_rgb(m.emission,65504.0) &&
            m.roughness >= 0.0 && m.roughness <= 1.0 && m.metallic >= 0.0 && m.metallic <= 1.0 &&
            m.opacity >= 0.0 && m.opacity <= 1.0 && is_finite(m.normal_scale) && m.occlusion >= 0.0 && m.occlusion <= 1.0;
    }

    fn ak_emitter_valid(e: AkEmitter) -> Bool {
        if e.mode < 1 || e.mode > 3 || !(e.rate > 0.0 && e.rate <= 4096.0) ||
            !(e.lifetime >= 0.001 && e.lifetime <= 3600.0) || !(abs(e.delay) <= 86400.0) { return false; }
        if e.mode == 1 && e.rate*e.lifetime > 4096.0 { return false; }
        if e.mode != 1 && floor(e.rate) != e.rate { return false; }
        return e.speed >= 0.0 && e.speed <= 100000.0 && e.spread >= 0.0 && e.spread <= 180.0 &&
            e.drag >= 0.0 && e.drag <= 100.0 && ak_geo_vec_finite(e.acceleration) &&
            ak_geo_dot(e.acceleration,e.acceleration) <= 10000000000.0 && abs(e.spin) <= 100000.0 &&
            e.size >= 0.0 && e.size <= 10000.0 && e.end_size >= 0.0 && e.end_size <= 10000.0 &&
            ak_effect_rgb(e.color,128.0) && ak_effect_rgb(e.end_color,128.0) && e.opacity >= 0.0 && e.opacity <= 1.0;
    }

    fn ak_emission(e: AkEmitter, seconds: F64) -> AkParticleSpan {
        let t: F64 = seconds-cast<F64>(e.delay);
        if !(t >= 0.0 && t < 1000000000000.0) || !ak_emitter_valid(e) || e.opacity == 0.0 {
            return zero<AkParticleSpan>();
        }
        let life: F64 = cast<F64>(e.lifetime);
        let rate: F64 = cast<F64>(e.rate);
        if e.mode == 1 {
            let end: U64 = cast<U64>(floor(t*rate))+1;
            let mut first: U64 = 0;
            if t >= life { first = cast<U64>(floor((t-life)*rate))+1; }
            if end-first > 4096 { first = end-4096; }
            return AkParticleSpan(first,cast<USize>(end-first),t);
        }
        if e.mode == 2 && t >= life { return zero<AkParticleSpan>(); }
        let cycle: F64 = floor(t/life);
        return AkParticleSpan(cast<U64>(cycle)*cast<U64>(e.rate),cast<USize>(e.rate),t-cycle*life);
    }

    fn ak_particle_random(value: U32) -> F32 {
        let a: U32 = wrapping_mul(value ^ (value >> 16),U32(0x7feb352d));
        let b: U32 = wrapping_mul(a ^ (a >> 15),U32(0x846ca68b));
        return cast<F32>((b ^ (b >> 16)) >> 8)/16777216.0;
    }

    fn ak_particle_sample(e: AkEmitter, span: AkParticleSpan, index: USize, flat: Bool) -> AkParticle {
        let id: U64 = span.first+cast<U64>(index);
        let key: U32 = cast<U32>(id & U64(4294967295)) ^ cast<U32>(id >> 32) ^ wrapping_mul(e.seed,U32(0x9e3779b9));
        let mut time: F64 = span.time;
        if e.mode == 1 { time = time-cast<F64>(id)/cast<F64>(e.rate); }
        let age: F32 = ak_math_clamp(cast<F32>(time),0.0,e.lifetime);
        let u: F32 = age/e.lifetime;
        let a: F32 = ak_particle_random(key);
        let b: F32 = ak_particle_random(key ^ U32(0xd1b54a35));
        let cone: F32 = e.spread*0.0174532925199433;
        let mut direction: AkVec3 = zero<AkVec3>();
        if flat {
            let angle: F32 = cone*(2.0*a-1.0);
            direction = AkVec3(sin(angle),cos(angle),0.0);
        } else {
            let y: F32 = 1.0-a*(1.0-cos(cone));
            let r: F32 = sqrt(ak_geo_max_scalar(0.0,1.0-y*y));
            let angle: F32 = 6.283185307179586*b;
            direction = AkVec3(r*cos(angle),y,r*sin(angle));
        }
        let speed: F32 = e.speed*(0.75+0.5*ak_particle_random(key ^ U32(0x94d049bb)));
        let mut travel: F32 = age;
        let mut fall: F32 = age*age*0.5;
        let x: F32 = age*e.drag;
        if x > 0.01 {
            travel = (1.0-exp(-x))/e.drag;
            fall = (age-travel)/e.drag;
        } else if x > 0.0 {
            travel = age*(1.0-x*0.5+x*x/6.0);
            fall = age*age*(0.5-x/6.0+x*x/24.0);
        }
        let offset: AkVec3 = ak_geo_add(ak_geo_scale(direction,speed*travel),ak_geo_scale(e.acceleration,fall));
        let color: AkVec3 = ak_geo_add(ak_geo_scale(e.color,1.0-u),ak_geo_scale(e.end_color,u));
        let size: F32 = (e.size*(1.0-u)+e.end_size*u)*(0.8+0.4*ak_particle_random(key ^ U32(0x85ebca6b)));
        let rotation: F32 = e.spin*age*0.0174532925199433*(2.0*b-1.0);
        return AkParticle(offset,size,rotation,color,e.opacity*(1.0-u*u*(3.0-2.0*u)),age);
    }
}
