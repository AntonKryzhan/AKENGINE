module ak.film
import ak.akari

native {
    record AkFilmClock repr(C) { history: AkAkariHistory; time: F64; dt: F32; valid: Bool; }
    record AkFilmBudget repr(C) { scale: F32; ms: F32; frames: USize; }
    record AkFilmSample repr(C) { rgb: AkVec3; z: F32; key: U32; }
    record AkFilmScreen repr(C) {
        clock: AkFilmClock; budget: AkFilmBudget; ev: F32; previous: Buffer<AkFilmSample>;
    }

    fn ak_film_scale(b: &mut AkFilmBudget, p: AkPost) -> F32 {
        if !ak_film_active(p) { *b = zero<AkFilmBudget>(); return 1.0; }
        let limit: F32 = p.film[6];
        let low: F32 = ak_geo_min_scalar(p.film[7],limit);
        if p.film[8] <= 0.0 || b.scale <= 0.0 { b.scale = limit; b.frames = 0; b.ms = 0.0; }
        if b.frames >= 24 {
            if b.ms > 1.08*p.film[8] { b.scale = b.scale-0.0625; }
            else if b.ms < 0.80*p.film[8] { b.scale = b.scale+0.0625; }
            b.frames = 0;
        }
        b.scale = ak_math_clamp(b.scale,low,limit);
        return b.scale;
    }

    fn ak_film_cost(b: &mut AkFilmBudget, ns: U64) -> Unit {
        let ms: F32 = ak_math_clamp(cast<F32>(ns)*0.000001,0.01,250.0);
        if b.ms <= 0.0 { b.ms = ms; }
        b.ms = ak_math_lerp(b.ms,ms,0.125);
        b.frames = b.frames+1;
    }

    fn ak_film_size(n: USize, scale: F32) -> USize {
        let value: USize = cast<USize>(floor(cast<F32>(n)*scale+0.5));
        if value == 0 { return 1; }
        return value;
    }

    fn ak_film_begin(c: &mut AkFilmClock, world: &AkWorld, source: AkRasterCamera, w: USize, h: USize, time: F64) -> AkRasterCamera {
        let mut p: AkPost = world.post;
        if !ak_film_active(p) || source.canvas { c.history.frame = 0; c.valid = false; return source; }
        let old: AkPost = c.history.settings;
        let elapsed: F64 = time-c.time;
        c.time = time;
        c.dt = ak_math_clamp(cast<F32>(elapsed),0.0,0.25);
        p.akari[1] = 1.0;
        c.valid = ak_akari_begin(&mut c.history,source,w,h,p) && elapsed >= 0.0 && elapsed <= 0.5 &&
            old.values[13] == p.values[13] && old.film[1] == p.film[1];
        // Geometry, picking, sky and motion must share the unmodified view.
        // Reconstruct edge coverage in the color resolve, including on camera cuts.
        if p.values[13] > 0.0 || p.film[0] > 0.0 { ak_akari_motion(&mut c.history,world,source,c.valid); }
        return source;
    }

    fn ak_film_index(v: AkAkariView, x: F32, y: F32) -> USize {
        return cast<USize>(floor(ak_math_clamp(x,0.0,cast<F32>(v.w-1))))+v.w*cast<USize>(floor(ak_math_clamp(y,0.0,cast<F32>(v.h-1))));
    }

    fn ak_film_ssr(i: USize, v: AkAkariView, g: &Buffer<AkAkariPixel>, src: &Buffer<AkVec3>) -> AkVec3 guarantees(ThreadSafe) {
        let s: AkAkariPixel = g[i];
        let base: AkVec3 = src[i];
        if s.z <= 0.0 || s.rough >= v.post.film[10] { return base; }
        let point: AkVec3 = ak_akari_point(v,i,s.z);
        let eye: AkVec3 = ak_geo_normalize(point,zero<AkVec3>());
        let cosine: F32 = ak_math_saturate(-ak_geo_dot(eye,s.normal));
        if cosine <= 0.0 { return base; }
        let dir: AkVec3 = ak_geo_add(eye,ak_geo_scale(s.normal,2.0*cosine));
        let start: F32 = ak_geo_max_scalar(0.005,s.z*2.0*v.camera.tangent_y/cast<F32>(v.h));
        let origin: AkVec3 = ak_geo_add(point,ak_geo_scale(s.normal,0.5*start));
        let steps: USize = 16+8*cast<USize>(v.post.film[11]);
        let mut reach: F32 = v.post.values[12];
        if dir.z < -0.00001 { reach = ak_geo_min_scalar(reach,(v.camera.near-origin.z)/dir.z); }
        if reach <= start { return base; }
        let mut lo: F32 = start;
        let mut front: Bool = true;
        for k in 0..steps {
            let a: F32 = cast<F32>(k+1)/cast<F32>(steps);
            let dist: F32 = ak_math_lerp(start,reach,a*a);
            let pt: AkVec3 = ak_geo_add(origin,ak_geo_scale(dir,dist));
            let uv: AkVec3 = ak_akari_project(v,pt);
            if uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0 { break; }
            let at: USize = ak_film_index(v,uv.x*cast<F32>(v.w),uv.y*cast<F32>(v.h));
            if g[at].z <= 0.0 || pt.z < g[at].z { front = true; lo = dist; continue; }
            if !front { lo = dist; continue; }
            front = false;
            let mut hi: F32 = dist;
            let mut hit: USize = at;
            for j in 0..5 {
                let t: F32 = (lo+hi)*0.5;
                let q: AkVec3 = ak_geo_add(origin,ak_geo_scale(dir,t));
                let st: AkVec3 = ak_akari_project(v,q);
                let tap: USize = ak_film_index(v,st.x*cast<F32>(v.w),st.y*cast<F32>(v.h));
                if g[tap].z <= 0.0 || q.z < g[tap].z { lo = t; }
                else { hi = t; hit = tap; }
            }
            lo = dist;
            let gap: F32 = origin.z+dir.z*hi-g[hit].z;
            let facing: F32 = -ak_geo_dot(dir,g[hit].normal);
            if gap > v.post.film[9] || hit == i || facing < 0.02 || hi < start*1.25 { continue; }
            let edge: F32 = 0.5-ak_geo_max_scalar(abs(uv.x-0.5),abs(uv.y-0.5));
            let smooth: F32 = 1.0-s.rough/v.post.film[10];
            let weight: F32 = v.post.values[11]*smooth*smooth*ak_sky_fade(0.0,v.post.film[15],edge)*
                ak_sky_fade(0.02,0.25,facing)*(1.0-hi/reach)*(1.0-ak_sky_fade(0.5,1.0,gap/v.post.film[9]));
            let f: F32 = 1.0-cosine;
            let spec: AkVec3 = ak_akari_mix(s.f0,ak_akari_grey(1.0),f*f*f*f*f);
            return ak_geo_add(base,ak_geo_scale(ak_akari_rgb(spec,src[hit]),weight));
        }
        return base;
    }

    fn ak_film_previous(v: AkAkariView, i: USize, s: AkAkariPixel, motion: &Buffer<AkAkariMotion>) -> AkVec3 {
        let key: USize = cast<USize>(s.key);
        if s.z <= 0.0 || key == 0 || key > len(motion) || !motion[key-1].valid { return zero<AkVec3>(); }
        let m: AkAkariMotion = motion[key-1];
        let q: AkVec3 = ak_geo_add(ak_geo_rotate(m.q,ak_akari_point(v,i,s.z)),m.offset);
        if q.z <= v.camera.near { return zero<AkVec3>(); }
        let uv: AkVec3 = ak_akari_project(v,q);
        if uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0 { return zero<AkVec3>(); }
        return AkVec3(uv.x*cast<F32>(v.w)-0.5,uv.y*cast<F32>(v.h)-0.5,q.z);
    }

    fn ak_film_ycg(c: AkVec3) -> AkVec3 {
        return AkVec3((c.x+2.0*c.y+c.z)*0.25,(c.x-c.z)*0.5,(2.0*c.y-c.x-c.z)*0.25);
    }

    fn ak_film_taa(i: USize, v: AkAkariView, g: &Buffer<AkAkariPixel>, src: &Buffer<AkVec3>,
        motion: &Buffer<AkAkariMotion>, old: &Buffer<AkFilmSample>) -> AkVec3 guarantees(ThreadSafe) {
        let x: F32 = cast<F32>(i%v.w);
        let y: F32 = cast<F32>(i/v.w);
        let left: AkVec3 = src[ak_film_index(v,x-1.0,y)];
        let right: AkVec3 = src[ak_film_index(v,x+1.0,y)];
        let up: AkVec3 = src[ak_film_index(v,x,y-1.0)];
        let down: AkVec3 = src[ak_film_index(v,x,y+1.0)];
        let center: AkVec3 = ak_film_ycg(src[i]);
        let yc_l: AkVec3 = ak_film_ycg(left);
        let yc_r: AkVec3 = ak_film_ycg(right);
        let yc_u: AkVec3 = ak_film_ycg(up);
        let yc_d: AkVec3 = ak_film_ycg(down);
        let mut lo: AkVec3 = ak_geo_min(center,ak_geo_min(ak_geo_min(yc_l,yc_r),ak_geo_min(yc_u,yc_d)));
        let mut hi: AkVec3 = ak_geo_max(center,ak_geo_max(ak_geo_max(yc_l,yc_r),ak_geo_max(yc_u,yc_d)));
        let mut now: AkVec3 = src[i];
        let span: F32 = hi.x-lo.x;
        if span > ak_geo_max_scalar(0.01,0.07*hi.x) {
            // Prefer the lower-curvature axis. Limit bright HDR spill onto dark edges.
            let dx: F32 = (yc_l.x+yc_r.x)*0.5-center.x;
            let dy: F32 = (yc_u.x+yc_d.x)*0.5-center.x;
            let axis: F32 = ak_math_saturate(0.5+(abs(dy)-abs(dx))/span);
            let edge: AkVec3 = ak_geo_scale(ak_akari_mix(ak_geo_add(up,down),ak_geo_add(left,right),axis),0.5);
            let blend: F32 = 0.5*ak_math_saturate(abs(dx+dy)/span-0.5);
            now = ak_akari_mix(now,edge,blend*(1.0+center.x)/(1.0+ak_geo_max_scalar(center.x,ak_film_ycg(edge).x)));
        }
        let mut p: AkVec3 = ak_film_previous(v,i,g[i],motion);
        if p.z <= 0.0 || len(old) != v.w*v.h { return now; }
        let speed: F32 = sqrt((x-p.x)*(x-p.x)+(y-p.y)*(y-p.y));
        let mut taps: USize = 4;
        if speed < 0.001 {
            if old[i].rgb.x == now.x && old[i].rgb.y == now.y && old[i].rgb.z == now.z { return now; }
            taps = 1; p.x = x; p.y = y;
        }
        let mut sum: AkVec3 = zero<AkVec3>();
        let mut weight: F32 = 0.0;
        for j in 0..taps {
            let u: F32 = floor(p.x)+cast<F32>(j%2);
            let t: F32 = floor(p.y)+cast<F32>(j/2);
            let sample: AkFilmSample = old[ak_film_index(v,u,t)];
            if sample.key != g[i].key || abs(p.z-sample.z) > 0.01+0.015*p.z { continue; }
            let w: F32 = (1.0-abs(u-p.x))*(1.0-abs(t-p.y));
            sum = ak_geo_add(sum,ak_geo_scale(sample.rgb,w));
            weight = weight+w;
        }
        if weight < 0.1 { return now; }
        for k in 0..4 {
            let c: AkVec3 = ak_film_ycg(src[ak_film_index(v,x+cast<F32>(k%2)*2.0-1.0,y+cast<F32>(k/2)*2.0-1.0)]);
            lo = ak_geo_min(lo,c); hi = ak_geo_max(hi,c);
        }
        let c: AkVec3 = ak_geo_min(hi,ak_geo_max(lo,ak_film_ycg(ak_geo_scale(sum,1.0/weight))));
        let prior: AkVec3 = AkVec3(c.x+c.y-c.z,c.x+c.z,c.x-c.y-c.z);
        let delta: F32 = abs(c.x-ak_film_ycg(now).x)/(0.1+hi.x);
        return ak_geo_max(zero<AkVec3>(),ak_akari_mix(now,prior,v.post.values[13]*weight/(1.0+0.03*speed+2.0*delta)));
    }

    fn ak_film_meter(c: &mut AkFilmScreen, v: AkAkariView, src: &Buffer<AkVec3>) -> F32 {
        if v.post.film[1] <= 0.0 { return 1.0; }
        let mut light: F32 = 0.0;
        let mut total: F32 = 0.0;
        for i in 0..192 {
            let u: F32 = (cast<F32>(i%16)+0.5)/16.0;
            let t: F32 = (cast<F32>(i/16)+0.5)/12.0;
            let w: F32 = 1.0-1.6*((u-0.5)*(u-0.5)+(t-0.5)*(t-0.5));
            let pixel: AkVec3 = src[ak_film_index(v,u*cast<F32>(v.w),t*cast<F32>(v.h))];
            light = light+w*log(ak_math_clamp(ak_geo_dot(pixel,AkVec3(0.2126,0.7152,0.0722)),0.0001,4096.0));
            total = total+w;
        }
        let target: F32 = ak_math_clamp((log(v.post.film[14])-light/total)*1.44269504,v.post.film[2],v.post.film[3]);
        if c.clock.valid { c.ev = ak_math_lerp(c.ev,target,1.0-exp(-v.post.film[4]*c.clock.dt)); }
        else { c.ev = target; }
        c.ev = ak_math_clamp(c.ev,v.post.film[2],v.post.film[3]);
        return exp(c.ev*0.69314718*v.post.film[1]);
    }

    fn ak_film_coc(v: AkAkariView, z: F32) -> F32 {
        let mut d: F32 = z;
        if d <= 0.0 { d = v.camera.far; }
        return ak_math_clamp(v.post.values[15]*(1.0-v.post.values[14]/d),-v.post.film[12],v.post.film[12]);
    }

    fn ak_film_lens_pixel(i: USize, v: AkAkariView, g: &Buffer<AkAkariPixel>, src: &Buffer<AkVec3>,
        motion: &Buffer<AkAkariMotion>, gain: F32) -> AkVec3 guarantees(ThreadSafe) {
        let x: F32 = cast<F32>(i%v.w);
        let y: F32 = cast<F32>(i/v.w);
        let s: AkAkariPixel = g[i];
        let r: F32 = ak_film_coc(v,s.z);
        let mut dx: F32 = 0.0;
        let mut dy: F32 = 0.0;
        if v.post.film[0] > 0.0 {
            let prev: AkVec3 = ak_film_previous(v,i,s,motion);
            if prev.z > 0.0 {
                let speed: F32 = sqrt((prev.x-x)*(prev.x-x)+(prev.y-y)*(prev.y-y));
                if speed > 1.0 {
                    let k: F32 = ak_geo_min_scalar(v.post.film[0],v.post.film[12]/speed)*ak_sky_fade(1.0,2.0,speed);
                    dx = (prev.x-x)*k; dy = (prev.y-y)*k;
                }
            }
        }
        let mut rgb: AkVec3 = src[i];
        let mut weight: F32 = 1.0;
        if abs(r)+abs(dx)+abs(dy) > 0.5 {
            let count: USize = 6+6*cast<USize>(v.post.film[11]);
            for j in 0..count {
                let t: F32 = (cast<F32>(j)+0.5)/cast<F32>(count);
                let angle: F32 = 2.39996323*cast<F32>(j);
                let radius: F32 = abs(r)*sqrt(t);
                let a: F32 = x+cos(angle)*radius+dx*(t-0.5);
                let b: F32 = y+sin(angle)*radius+dy*(t-0.5);
                let tap: USize = ak_film_index(v,a+0.5,b+0.5);
                let z: F32 = g[tap].z;
                let mut k: F32 = 1.0;
                if s.z <= 0.0 && z > 0.0 { continue; }
                if s.z > 0.0 && (z <= 0.0 || abs(s.z-z) > 0.02*s.z+0.01) {
                    if r >= 0.0 && z > 0.0 && z < s.z { continue; }
                    k = ak_math_saturate(abs(r)-radius)*ak_math_saturate(abs(r)*0.5);
                }
                rgb = ak_geo_add(rgb,ak_geo_scale(src[tap],k));
                weight = weight+k;
            }
        }
        return ak_geo_scale(rgb,gain/weight);
    }

    fn ak_film_render(c: &mut AkFilmScreen, hdr: &mut Buffer<AkVec3>, g: &Buffer<AkAkariPixel>, workers: &AkFrameWorkers) -> Unit {
        let w: USize = c.clock.history.width;
        let h: USize = c.clock.history.height;
        let p: AkPost = c.clock.history.settings;
        let v: AkAkariView = AkAkariView(w,h,w,h,c.clock.history.next,p,0.0);
        let threaded: Bool = len(&workers.pool) != 0 && w*h >= workers.grain;
        if p.values[11] > 0.0 {
            let mut out: Buffer<AkVec3> = buffer<AkVec3>(0);
            if threaded { out = parallel_map(&workers.pool[0],0,w*h,workers.grain,ak_film_ssr,v,g,&*hdr); }
            else {
                resize(&mut out,w*h);
                for i in 0..w*h { out[i] = ak_film_ssr(i,v,g,&*hdr); }
            }
            *hdr = move out;
        }
        if p.values[13] > 0.0 {
            let mut out: Buffer<AkVec3> = buffer<AkVec3>(0);
            if threaded { out = parallel_map(&workers.pool[0],0,w*h,workers.grain,ak_film_taa,v,g,&*hdr,&c.clock.history.motion,&c.previous); }
            else {
                resize(&mut out,w*h);
                for i in 0..w*h { out[i] = ak_film_taa(i,v,g,&*hdr,&c.clock.history.motion,&c.previous); }
            }
            *hdr = move out;
            resize(&mut c.previous,w*h);
            for i in 0..w*h { c.previous[i] = AkFilmSample(hdr[i],g[i].z,g[i].key); }
        } else { resize(&mut c.previous,0); }
        if ak_film_lens(p) {
            let gain: F32 = ak_film_meter(c,v,&*hdr);
            if p.film[0] == 0.0 && p.values[15] == 0.0 {
                for i in 0..w*h { hdr[i] = ak_geo_scale(hdr[i],gain); }
            } else if threaded {
                let out: Buffer<AkVec3> = parallel_map(&workers.pool[0],0,w*h,workers.grain,ak_film_lens_pixel,v,g,&*hdr,&c.clock.history.motion,gain);
                *hdr = move out;
            } else {
                let mut out: Buffer<AkVec3> = buffer<AkVec3>(w*h);
                resize(&mut out,w*h);
                for i in 0..w*h { out[i] = ak_film_lens_pixel(i,v,g,&*hdr,&c.clock.history.motion,gain); }
                *hdr = move out;
            }
        }
        ak_akari_end(&mut c.clock.history);
    }

    fn ak_film_sharp(src: &Buffer<AkVec3>, w: USize, h: USize, i: USize, strength: F32) -> AkVec3 {
        if strength <= 0.0 { return src[i]; }
        let x: I32 = cast<I32>(i%w);
        let y: I32 = cast<I32>(i/w);
        let a: AkVec3 = ak_geo_add(ak_glow_fetch(src,w,h,x-1,y),ak_glow_fetch(src,w,h,x+1,y));
        let b: AkVec3 = ak_geo_add(ak_glow_fetch(src,w,h,x,y-1),ak_glow_fetch(src,w,h,x,y+1));
        let c: AkVec3 = src[i];
        let d: AkVec3 = ak_geo_subtract(c,ak_geo_scale(ak_geo_add(a,b),0.25));
        let bound: AkVec3 = ak_geo_add(ak_geo_scale(c,0.25),ak_akari_grey(0.005));
        return ak_geo_max(zero<AkVec3>(),ak_geo_add(c,ak_geo_scale(ak_geo_min(bound,ak_geo_max(ak_geo_scale(bound,-1.0),d)),strength)));
    }
}
