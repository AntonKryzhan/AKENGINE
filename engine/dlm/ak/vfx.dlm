module ak.vfx
import ak.effects
import ak.world

native {
    record AkVfx repr(C) {
        shape: U32; blend: U32; cpu: U32; extent: AkVec3; wind: AkVec3;
        noise: F32; frequency: F32; curves: Array<F32,12>;
    }
    record AkDecal repr(C) {
        kind: U32; color: AkVec3; opacity: F32; glow: F32; rough: F32; metal: F32; feather: F32; cutoff: F32;
    }
    record AkTrail repr(C) {
        kind: U32; color: AkVec3; end_color: AkVec3; width: F32; end_width: F32;
        life: F32; spacing: F32; teleport: F32; opacity: F32;
    }
    record AkTracePoint repr(C) { position: AkWorldPosition; stamp: F64; }
    record AkVfxState repr(C) {
        start: F64; stopped: Bool; points: Buffer<AkTracePoint>; first: USize; count: USize;
    }

    fn ak_vfx_default() -> AkVfx {
        return AkVfx(1,0,0,AkVec3(0.5,0.5,0.5),zero<AkVec3>(),0.0,1.0,
            array<Array<F32,12>>(1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0));
    }
    fn ak_decal_default() -> AkDecal { return AkDecal(2,AkVec3(0.7,0.09,0.035),0.92,0.0,0.65,0.0,0.1,0.3); }
    fn ak_trail_default() -> AkTrail {
        return AkTrail(1,AkVec3(0.25,1.5,3.0),AkVec3(0.45,0.03,1.0),0.35,0.01,1.0,0.05,8.0,0.95);
    }
    fn ak_vfx_valid(f: AkVfx) -> Bool {
        if f.shape == 0 || f.shape > 6 || f.blend > 1 || f.cpu > 1 || !ak_effect_rgb(f.extent,10000.0) ||
            !ak_geo_vec_finite(f.wind) || ak_geo_length_squared(f.wind) > 1.0e8 ||
            !(f.noise >= 0.0 && f.noise <= 1000.0 && f.frequency >= 0.0 && f.frequency <= 100.0) { return false; }
        for i in 0..12 {
            if !(f.curves[i] >= 0.0 && f.curves[i] <= 16.0) { return false; }
        }
        return true;
    }
    fn ak_decal_valid(d: AkDecal) -> Bool {
        return d.kind >= 1 && d.kind <= 4 && ak_effect_rgb(d.color,1.0) && d.opacity >= 0.0 && d.opacity <= 1.0 &&
            d.glow >= 0.0 && d.glow <= 128.0 && d.rough >= 0.0 && d.rough <= 1.0 && d.metal >= 0.0 &&
            d.metal <= 1.0 && d.feather >= 0.0 && d.feather <= 1.0 && d.cutoff >= -1.0 && d.cutoff <= 1.0;
    }
    fn ak_trail_valid(t: AkTrail) -> Bool {
        return (t.kind == 1 || t.kind == 2) && ak_effect_rgb(t.color,128.0) && ak_effect_rgb(t.end_color,128.0) &&
            t.width >= 0.0 && t.width <= 1000.0 && t.end_width >= 0.0 && t.end_width <= 1000.0 &&
            t.life >= 0.001 && t.life <= 3600.0 && t.spacing >= 0.001 && t.spacing <= 1000.0 &&
            t.teleport >= t.spacing && t.teleport <= 100000.0 && t.opacity >= 0.0 && t.opacity <= 1.0;
    }
    fn ak_vfx_curve(f: AkVfx, lane: USize, t: F32) -> F32 {
        let q: F32 = ak_math_saturate(t)*3.0;
        let i: USize = cast<USize>(floor(ak_geo_min_scalar(q,2.0)));
        let a: F32 = f.curves[lane*4+i];
        return a+(f.curves[lane*4+i+1]-a)*(q-cast<F32>(i));
    }

    // Lagrangian fuel parcel. Replay from birth in normalized time so a seek,
    // a dropped frame and a GPU/CPU switch agree without a history buffer.
    fn ak_flame(p: &mut AkParticle, t: F32, edge: F32, seed: F32) -> Unit {
        let dt: F32 = t*0.2;
        let mut fuel: F32 = 1.0;
        let mut oxygen: F32 = 0.06+0.19*edge;
        let mut heat: F32 = 0.37;
        let mut soot: F32 = 0.0;
        let mut rate: F32 = 0.0;
        for i in 0..5 {
            let time: F32 = (cast<F32>(i)+0.5)*dt;
            let mixing: F32 = (1.3+1.6*edge+1.1*seed)*(1.0+time);
            oxygen = oxygen+(1.0-oxygen)*dt*mixing;
            rate = ak_geo_min_scalar(fuel,oxygen)*(4.0+5.0*heat);
            let burn: F32 = ak_geo_min_scalar(ak_geo_min_scalar(fuel,oxygen),dt*rate);
            fuel = fuel-burn;
            oxygen = oxygen-burn;
            soot = soot+burn*ak_math_saturate((time-0.018)*18.0)*(1.0-oxygen);
            soot = soot/(1.0+dt*(0.6+7.0*oxygen*heat));
            heat = (heat+2.25*burn)/(1.0+dt*(2.2+1.7*heat*heat));
        }
        let hot: F32 = ak_math_saturate((heat-0.24)*1.32);
        let glow: F32 = hot*hot*(0.55+soot*3.1);
        let blue: F32 = rate*ak_math_saturate(1.0-t*7.0)*0.32;
        let smoke: F32 = soot*(1.0-hot);
        let rise: F32 = ak_math_saturate(t/0.115);
        let fade: F32 = ak_math_saturate((t-0.34)/0.39);
        let core: F32 = (1.0-edge)*rise*rise*(3.0-2.0*rise)*(1.0-fade*fade*(3.0-2.0*fade));
        let energy: F32 = ak_geo_max_scalar(p.color.x,ak_geo_max_scalar(p.color.y,p.color.z))*core*(0.7+hot);
        p.color = AkVec3(p.color.x*glow+blue*0.08+smoke*0.13+energy,
            p.color.y*glow*hot+blue*0.36+smoke*0.14+energy*0.92,
            p.color.z*glow*hot*hot+blue+smoke*0.16+energy*(0.34+0.43*core));
        p.alpha = p.alpha*ak_math_saturate(0.18+glow+blue+smoke+0.5*core);
        p.size = p.size*(0.88+soot*0.62);
        p.offset.y = p.offset.y+t*t*(0.36+seed*0.32);
        let curl: F32 = 0.31*t*sin(12.0*t+seed*6.2831853);
        p.offset.x = p.offset.x*(1.0-t*0.56)+curl;
        p.angle = p.angle-curl*1.6;
    }

    fn ak_vfx_sample(e: AkEmitter, f: AkVfx, span: AkParticleSpan, index: USize, flat: Bool) -> AkParticle {
        let mut p: AkParticle = ak_particle_sample(e,span,index,flat);
        if f.shape == 0 { return p; }
        let id: U64 = span.first+cast<U64>(index);
        let k: U32 = cast<U32>(id & U64(4294967295)) ^ cast<U32>(id >> 32) ^ wrapping_mul(e.seed,U32(0x9e3779b9));
        let a: F32 = ak_particle_random(k ^ U32(0x3f82ab26));
        let b: F32 = ak_particle_random(k ^ U32(0x195bc657));
        let c: F32 = ak_particle_random(k ^ U32(0xc3ca54ad));
        let phase: F32 = a*6.28318530718;
        let mut spawn: AkVec3 = zero<AkVec3>();
        if f.shape == 2 { spawn = AkVec3(2.0*a-1.0,2.0*b-1.0,2.0*c-1.0); }
        else if f.shape == 3 {
            let y: F32 = 2.0*b-1.0;
            let r: F32 = sqrt(ak_geo_max_scalar(0.0,1.0-y*y));
            spawn = ak_geo_scale(AkVec3(r*cos(phase),y,r*sin(phase)),exp(log(ak_geo_max_scalar(c,1.0e-24))*0.333333333));
        } else if f.shape >= 4 {
            let mut radius: F32 = 1.0;
            if f.shape >= 5 { radius = sqrt(b); }
            spawn = AkVec3(radius*cos(phase),0.0,radius*sin(phase));
            if flat { spawn.y = spawn.z; spawn.z = 0.0; }
        }
        let mut drift: AkVec3 = ak_geo_scale(f.wind,p.age);
        if f.noise > 0.0 {
            let s: F32 = p.age*f.frequency*6.28318530718;
            let angle: F32 = c*6.28318530718;
            let swirl: AkVec3 = AkVec3(sin(s+phase)-sin(phase),0.35*(sin(s*1.7+angle)-sin(angle)),cos(s+phase)-cos(phase));
            drift = ak_geo_add(drift,ak_geo_scale(swirl,f.noise));
        }
        p.offset = ak_geo_add(p.offset,ak_geo_add(drift,AkVec3(spawn.x*f.extent.x,spawn.y*f.extent.y,spawn.z*f.extent.z)));
        let t: F32 = p.age/e.lifetime;
        p.size = p.size*ak_vfx_curve(f,0,t);
        p.alpha = ak_math_saturate(p.alpha*ak_vfx_curve(f,1,t));
        p.color = ak_geo_scale(p.color,ak_vfx_curve(f,2,t));
        if f.shape == 6 { ak_flame(&mut p,t,b,c); }
        return p;
    }

    fn ak_trail_clear(state: &mut AkVfxState) -> Unit { state.first = 0; state.count = 0; }
    fn ak_trail_sample(state: &mut AkVfxState, t: AkTrail, pos: AkWorldPosition, now: F64) -> Unit {
        if state.count != 0 {
            let last: AkTracePoint = state.points[(state.first+state.count-1)%256];
            if now < last.stamp || ak_geo_length_squared(ak_world_relative(pos,last.position,1024.0)) > t.teleport*t.teleport {
                ak_trail_clear(state);
            }
        }
        while state.count > 0 && now-state.points[state.first].stamp >= cast<F64>(t.life) {
            state.first = (state.first+1)%256; state.count = state.count-1;
        }
        if state.stopped { return; }
        let point: AkTracePoint = AkTracePoint(pos,now);
        if state.count != 0 {
            let last: USize = (state.first+state.count-1)%256;
            let delta: AkVec3 = ak_world_relative(pos,state.points[last].position,1024.0);
            if ak_geo_length_squared(delta) < 0.0000000001 { state.points[last].stamp = now; return; }
            if state.count >= 2 {
                let previous: AkWorldPosition = state.points[(last+255)%256].position;
                if ak_geo_length_squared(ak_world_relative(previous,state.points[last].position,1024.0)) < t.spacing*t.spacing {
                    state.points[last] = point; return;
                }
            }
        }
        if state.count == 256 { state.first = (state.first+1)%256; state.count = 255; }
        let index: USize = (state.first+state.count)%256;
        if index == len(&state.points) { push(&mut state.points,point); }
        else { state.points[index] = point; }
        state.count = state.count+1;
    }
}
