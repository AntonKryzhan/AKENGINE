module ak.atmosphere
import ak.world
import ak.shader_graph

native {
    record AkWeather repr(C) {
        enabled: Bool; hour: F32; cycle: F32; haze: F32; clouds: F32; wind: F32;
        fog: F32; falloff: F32; floor_: F32; water: Bool; level: F32; waves: F32; absorption: F32;
    }
    record AkSkyFrame repr(C) {
        settings: AkWeather; eye: AkVec3; sun: AkVec3; tint: AkVec3; day: F32; seconds: F32; strength: F32;
    }

    fn ak_weather_default() -> AkWeather {
        return AkWeather(true,15.0,720.0,1.3,0.42,1.6,0.007,0.095,0.0,false,-0.65,0.12,0.36);
    }

    fn ak_weather_valid(w: AkWeather) -> Bool {
        return w.hour >= 0.0 && w.hour <= 24.0 && w.cycle >= 0.0 && w.cycle <= 864000.0 &&
            w.haze >= 0.0 && w.haze <= 10.0 && w.clouds >= 0.0 && w.clouds <= 1.0 && abs(w.wind) <= 100.0 &&
            w.fog >= 0.0 && w.fog <= 5.0 && w.falloff >= 0.0 && w.falloff <= 8.0 && abs(w.floor_) <= 1000000.0 &&
            abs(w.level) <= 1000000.0 && w.waves >= 0.0 && w.waves <= 2.0 && w.absorption >= 0.001 && w.absorption <= 100.0;
    }

    fn ak_sky_fade(low: F32, high: F32, x: F32) -> F32 {
        let v: F32 = ak_math_saturate((x-low)/(high-low));
        return v*v*(3.0-2.0*v);
    }

    fn ak_sky_frame(w: AkWeather, eye: AkWorldPosition, time: F64) -> AkSkyFrame {
        if !w.enabled { return zero<AkSkyFrame>(); }
        let mut day: F64 = cast<F64>(w.hour)/24.0;
        if w.cycle > 0.0 { day = day+time/cast<F64>(w.cycle); }
        let angle: F32 = cast<F32>((day-floor(day)-0.25)*6.283185307179586);
        let sun: AkVec3 = AkVec3(cos(angle),sin(angle)*0.8660254,sin(angle)*0.5);
        let daylight: F32 = ak_sky_fade(-0.15,0.16,sun.y);
        let strength: F32 = ak_sky_fade(-0.045,0.19,sun.y)*(2.4+3.0*ak_math_saturate(sun.y));
        let path: F32 = 1.0/ak_geo_max_scalar(sun.y+0.07,0.04);
        let tint: AkVec3 = AkVec3(exp(-0.013*path),exp(-0.082*path),exp(-0.185*path));
        let pos: AkVec3 = AkVec3(cast<F32>(cast<F64>(eye.cell.x%4096)*1024.0+eye.x),
            cast<F32>(cast<F64>(eye.cell.y)*1024.0+eye.y),cast<F32>(cast<F64>(eye.cell.z%4096)*1024.0+eye.z));
        return AkSkyFrame(w,pos,sun,tint,daylight,cast<F32>(time-floor(time/65536.0)*65536.0),strength);
    }

    fn ak_sky_ambient(f: AkSkyFrame) -> AkVec3 {
        let overcast: F32 = 1.0-0.28*f.settings.clouds;
        let skylight: AkVec3 = ak_geo_scale(AkVec3(0.13,0.158,0.20),overcast);
        let sun: AkVec3 = ak_geo_scale(f.tint,0.07);
        let night: AkVec3 = AkVec3(0.013,0.023,0.050);
        return ak_geo_add(night,ak_geo_scale(ak_geo_add(skylight,sun),f.day));
    }

    fn ak_phase_mie(mu: F32, g: F32) -> F32 {
        let d: F32 = ak_geo_max_scalar(1.0+g*g-2.0*g*mu,0.0001);
        return (1.0-g*g)/(12.5663706*d*sqrt(d));
    }

    fn ak_sky_channel(ray: F32, mie: F32, ray_phase: F32, mie_phase: F32, mass: F32, light: F32) -> F32 {
        let sigma: F32 = ray+mie;
        return light*(ray*ray_phase+mie*mie_phase)*(1.0-exp(-mass*sigma))/sigma;
    }

    fn ak_sky_color(f: AkSkyFrame, ray: AkVec3, clouds: Bool) -> AkVec3 {
        let mu: F32 = ak_math_clamp(ak_geo_dot(f.sun,ray),-1.0,1.0);
        let h: F32 = ak_geo_max_scalar(0.0,ray.y);
        let mass: F32 = 1.0/sqrt(0.0025+h*h);
        let mie: F32 = 0.021*f.settings.haze;
        let rp: F32 = 0.0596831*(1.0+mu*mu);
        let mp: F32 = ak_phase_mie(mu,0.79);
        let sky: AkVec3 = AkVec3(ak_sky_channel(0.058,mie,rp,mp,mass,f.tint.x),
            ak_sky_channel(0.135,mie,rp,mp,mass,f.tint.y),ak_sky_channel(0.310,mie,rp,mp,mass,f.tint.z));
        let disc: F32 = ak_sky_fade(0.99992,0.999985,mu)*32.0*f.day;
        let moon: F32 = ak_sky_fade(0.9997,0.99994,-mu)*1.3*(1.0-f.day);
        let mut rgb: AkVec3 = ak_geo_add(ak_geo_scale(sky,25.0*f.day),ak_geo_scale(f.tint,disc));
        rgb = ak_geo_add(rgb,ak_geo_scale(AkVec3(0.34,0.55,1.0),0.018+moon));
        if h > 0.001 && clouds {
            if f.day < 0.9 {
                let stars: F32 = ak_shader_hash(cast<I32>(floor(ray.x*710.0)),cast<I32>(floor(ray.z*710.0)),728);
                if stars > 0.9988 { rgb = ak_geo_add(rgb,ak_shader_splat((stars-0.9988)*740.0*(1.0-f.day)*h)); }
            }
            if f.settings.clouds > 0.0 {
                let x: F32 = (ray.x*2.15)/(h+0.04)+f.seconds*f.settings.wind*0.012+f.eye.x*0.001;
                let z: F32 = (ray.z*2.15)/(h+0.04)+f.eye.z*0.001;
                let noise: F32 = ak_shader_fbm(x,z,921,5);
                let cover: F32 = ak_sky_fade(0.78,1.02,noise+0.68*f.settings.clouds)*ak_sky_fade(0.0,0.14,h);
                let shade: AkVec3 = ak_geo_add(AkVec3(0.009,0.014,0.022),ak_geo_scale(f.tint,(1.9-noise)*f.day));
                rgb = ak_geo_add(ak_geo_scale(rgb,1.0-cover),ak_geo_scale(shade,cover));
            }
        }
        let horizon: F32 = ak_sky_fade(-0.2,0.025,ray.y);
        return ak_geo_scale(rgb,0.17+0.83*horizon);
    }

    fn ak_fog_integral(f: AkSkyFrame, ray: AkVec3, length_: F32) -> F32 {
        let h: F32 = f.eye.y-f.settings.floor_;
        let k: F32 = f.settings.falloff;
        if k <= 0.000001 { return length_; }
        if abs(ray.y)*length_ < 0.001 { return length_*exp(-k*ak_geo_max_scalar(h,0.0)); }
        let end: F32 = h+ray.y*length_;
        let a: F32 = ak_geo_min_scalar(h,0.0)+(1.0-exp(-k*ak_geo_max_scalar(h,0.0)))/k;
        let b: F32 = ak_geo_min_scalar(end,0.0)+(1.0-exp(-k*ak_geo_max_scalar(end,0.0)))/k;
        return ak_geo_max_scalar(0.0,(b-a)/ray.y);
    }

    fn ak_sky_fog(f: AkSkyFrame, ray: AkVec3, length_: F32, rgb: AkVec3) -> AkVec3 {
        if f.settings.fog <= 0.0 { return rgb; }
        let depth: F32 = f.settings.fog*ak_fog_integral(f,ray,length_);
        let trans: F32 = exp(-depth);
        let mu: F32 = ak_math_clamp(ak_geo_dot(ray,f.sun),-1.0,1.0);
        let scatter: AkVec3 = ak_geo_add(ak_geo_scale(AkVec3(0.46,0.63,0.86),0.027+0.83*f.day),
            ak_geo_scale(f.tint,ak_phase_mie(mu,0.63)*f.strength*0.62));
        return ak_geo_add(ak_geo_scale(rgb,trans),ak_geo_scale(scatter,1.0-trans));
    }

    fn ak_water_wave(f: AkSkyFrame, p: AkVec3) -> AkVec3 {
        let t: F32 = f.seconds*(0.6+0.24*f.settings.wind);
        let a: F32 = 1.13*p.x+0.45*p.z-1.87*t;
        let b: F32 = 0.72*p.x-1.96*p.z-2.31*t;
        let c: F32 = 3.61*p.x+2.52*p.z-3.52*t;
        let h: F32 = sin(a)+0.48*sin(b)+0.19*sin(c);
        let dx: F32 = 1.13*cos(a)+0.3456*cos(b)+0.6859*cos(c);
        let dz: F32 = 0.45*cos(a)-0.9408*cos(b)+0.4788*cos(c);
        return ak_geo_scale(AkVec3(dx,h,dz),f.settings.waves);
    }

    fn ak_water_distance(f: AkSkyFrame, ray: AkVec3, limit: F32) -> F32 {
        if !f.settings.water || abs(ray.y) < 0.0001 { return limit; }
        let plane: F32 = f.settings.level-f.eye.y;
        let mut t: F32 = plane/ray.y;
        if t <= 0.0 || t > limit+2.0*f.settings.waves/abs(ray.y) { return limit; }
        for i in 0..4 {
            let wave: AkVec3 = ak_water_wave(f,ak_geo_add(f.eye,ak_geo_scale(ray,t)));
            let slope: F32 = ray.y-ray.x*wave.x-ray.z*wave.z;
            if abs(slope) < 0.0001 { break; }
            let adjust: F32 = (ray.y*t-plane-wave.y)/slope;
            let bound: F32 = 1.7*f.settings.waves/abs(ray.y);
            t = ak_math_clamp(t-adjust,plane/ray.y-bound,plane/ray.y+bound);
        }
        if t > 0.0 && t < limit { return t; }
        return limit;
    }

    fn ak_water_color(f: AkSkyFrame, ray: AkVec3, wave: AkVec3, thickness: F32, bottom: AkVec3) -> AkVec3 {
        let mut n: AkVec3 = ak_geo_normalize(AkVec3(-wave.x,1.0,-wave.z),AkVec3(0.0,1.0,0.0));
        if ray.y > 0.0 { n = ak_geo_scale(n,-1.0); }
        let angle: F32 = ak_math_saturate(-ak_geo_dot(ray,n));
        let out: AkVec3 = ak_geo_add(ray,ak_geo_scale(n,2.0*angle));
        let grazing: F32 = 1.0-angle;
        let fresnel: F32 = 0.0204+0.9796*grazing*grazing*grazing*grazing*grazing;
        let reflection: AkVec3 = ak_sky_color(f,out,false);
        let water: AkVec3 = ak_geo_scale(AkVec3(0.012,0.145,0.185),0.06+f.day);
        let d: F32 = thickness*f.settings.absorption;
        let refraction: AkVec3 = AkVec3(water.x+(bottom.x-water.x)*exp(-1.6*d),
            water.y+(bottom.y-water.y)*exp(-0.52*d),water.z+(bottom.z-water.z)*exp(-0.30*d));
        let foam: F32 = 1.0-ak_sky_fade(0.0,0.11+abs(wave.y),thickness);
        return ak_geo_add(ak_geo_add(ak_geo_scale(refraction,1.0-fresnel),ak_geo_scale(reflection,fresnel)),
            ak_shader_splat(foam*(0.045+0.65*f.day)));
    }
}
