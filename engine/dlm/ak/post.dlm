module ak.post
import ak.geometry

native {
    record AkPost repr(C) { enabled: Bool; values: Array<F32,16>; akari: Array<F32,20>; film: Array<F32,16>; optics: Array<F32,20>; inspect: U32; autofocus: Bool; }

    fn ak_post_defaults() -> AkPost {
        return AkPost(true,array<Array<F32,16>>(0.0,1.0,0.12,1.0,0.5,1.0,1.0,0.12,0.0,1.2,0.0,0.0,32.0,0.0,8.0,0.0),
            array<Array<F32,20>>(3.0,0.9,1.0,0.0,0.35,3.8,0.4,0.0,0.056,0.65,0.11,0.39,1.0,0.0,0.5,0.95,1.73,1.46,2.1,0.0),
            array<Array<F32,16>>(0.0,0.0,-4.0,4.0,2.5,0.0,1.0,0.5,0.0,0.18,0.8,2.0,12.0,0.0,0.18,0.08),
            array<Array<F32,20>>(0.0,1.5,1.0,0.0,0.0,0.0,0.0,0.0,1.1,52.0,0.55,0.0,12.0,0.88,0.12,0.0,9.0,1.0,0.75,0.85),0,false);
    }

    fn ak_akari_enabled(p: AkPost) -> Bool {
        return p.enabled && (p.values[8] > 0.0 || p.values[10] > 0.0 || p.akari[7] > 0.0);
    }

    fn ak_akari_key(i: USize) -> Utf8 {
        let keys: Array<Utf8,20> = array<Array<Utf8,20>>("quality","history","bounce","world","sky","limit","thickness","debug",
            "bias","softness","near","wide","chroma","grid","cell","shadow","near_gain","wide_gain","directional","debug_ev");
        return keys[i];
    }

    fn ak_akari_limit(i: USize, upper: Bool) -> F32 {
        if upper {
            let high: Array<F32,20> = array<Array<F32,20>>(3.0,0.97,2.0,2.0,2.0,20.0,2.0,17.0,0.5,1.0,32.0,64.0,2.0,2.0,6.0,2.0,2.0,2.0,4.0,6.0);
            return high[i];
        }
        if i == 19 { return -6.0; }
        if i == 5 || i == 10 || i == 11 { return 0.05; }
        if i == 6 { return 0.02; }
        if i == 14 { return 0.0625; }
        return 0.0;
    }

    fn ak_akari_custom(p: AkPost) -> Bool {
        let d: AkPost = ak_post_defaults();
        for i in 0..20 { if p.akari[i] != d.akari[i] { return true; } }
        return false;
    }

    fn ak_akari_rays(p: AkPost) -> USize { return 4+2*cast<USize>(p.akari[0]); }

    fn ak_akari_stride(w: USize, h: USize) -> USize {
        let mut stride: USize = 4;
        while ((w+stride-1)/stride)*((h+stride-1)/stride) > 524288 { stride = stride*2; }
        return stride;
    }

    fn ak_post_key(i: USize) -> Utf8 {
        let keys: Array<Utf8,16> = array<Array<Utf8,16>>("exposure","curve","bloom","threshold","knee","saturation","contrast",
            "vignette","ao","radius","gi","ssr","range","taa","focus","aperture");
        return keys[i];
    }

    // Zero stays disabled. The original history weights in (0, 0.97]
    // keep their bytes and select native AA. Upscaling uses disjoint integers.
    fn ak_fsr_value(mode: USize) -> F32 {
        if mode == 1 { return 0.9; }
        if mode > 5 { return 0.0; }
        return cast<F32>(mode);
    }

    fn ak_fsr_selection(value: F32) -> USize {
        if value > 0.0 && value <= 0.97 { return 1; }
        if value >= 2.0 && value <= 5.0 && floor(value) == value { return cast<USize>(value); }
        return 0;
    }

    fn ak_fsr_mode(p: AkPost) -> USize {
        if !p.enabled || p.akari[7] > 1.0 { return 0; }
        return ak_fsr_selection(p.values[13]);
    }

    fn ak_fsr_scale(p: AkPost) -> F32 {
        let ratios: Array<F32,6> = array<Array<F32,6>>(1.0,1.0,1.5,1.7,2.0,3.0);
        return 1.0/ratios[ak_fsr_mode(p)];
    }

    fn ak_post_limit(i: USize, upper: Bool) -> F32 {
        if upper {
            let high: Array<F32,16> = array<Array<F32,16>>(12.0,2.0,4.0,128.0,1.0,3.0,3.0,1.0,3.0,50.0,4.0,1.0,512.0,5.0,100000.0,32.0);
            return high[i];
        }
        if i == 0 { return -12.0; }
        if i == 9 || i == 14 { return 0.01; }
        if i == 12 { return 0.1; }
        return 0.0;
    }

    record AkColorLut repr(C) { edge: USize; low: AkVec3; high: AkVec3; colors: Buffer<AkVec3>; }

    fn ak_film_key(i: USize) -> Utf8 {
        let keys: Array<Utf8,16> = array<Array<Utf8,16>>("motion","auto","min_ev","max_ev","adapt","lut","scale","min_scale",
            "target_ms","ssr_depth","ssr_rough","samples","max_blur","sharpen","middle_grey","ssr_edge");
        return keys[i];
    }

    fn ak_film_limit(i: USize, upper: Bool) -> F32 {
        if upper {
            let high: Array<F32,16> = array<Array<F32,16>>(2.0,1.0,12.0,12.0,20.0,1.0,1.0,1.0,100.0,3.0,1.0,3.0,32.0,1.0,1.0,0.5);
            return high[i];
        }
        let low: Array<F32,16> = array<Array<F32,16>>(0.0,0.0,-12.0,-12.0,0.01,0.0,0.25,0.25,0.0,0.001,0.01,0.0,1.0,0.0,0.01,0.001);
        return low[i];
    }

    fn ak_film_custom(p: AkPost) -> Bool {
        let d: AkPost = ak_post_defaults();
        for i in 0..16 { if p.film[i] != d.film[i] { return true; } }
        return false;
    }

    fn ak_optic_key(i: USize) -> Utf8 {
        let keys: Array<Utf8,20> = array<Array<Utf8,20>>("profile","fstop","squeeze","barrel","swirl","cat_eye","rim",
            "glare","glare_threshold","glare_range","lashes","streak","streak_angle","streak_decay","dust",
            "halation","halo_radius","halo_threshold","dispersion","warmth");
        return keys[i];
    }

    fn ak_optic_limit(i: USize, upper: Bool) -> F32 {
        if upper {
            let limits: Array<F32,20> = array<Array<F32,20>>(2.0,32.0,2.5,0.35,1.0,1.0,1.0,3.0,32.0,256.0,1.0,3.0,
                180.0,1.0,1.0,3.0,48.0,32.0,1.0,1.0);
            return limits[i];
        }
        if i == 1 { return 1.5; }
        if i == 2 || i == 9 || i == 16 { return 1.0; }
        return 0.0;
    }

    fn ak_optics_custom(p: AkPost) -> Bool {
        if p.autofocus { return true; }
        let d: AkPost = ak_post_defaults();
        for i in 0..20 { if p.optics[i] != d.optics[i] { return true; } }
        return false;
    }

    fn ak_film_scatter(p: AkPost) -> Bool {
        return p.optics[7] > 0.0 || p.optics[11] > 0.0 || p.optics[15] > 0.0;
    }

    fn ak_film_dof(p: AkPost) -> Bool { return p.autofocus || p.values[15] > 0.0; }
    fn ak_film_metered(p: AkPost) -> Bool { return p.autofocus || p.film[1] > 0.0; }

    fn ak_film_aperture(p: AkPost, width: USize) -> F32 {
        if p.autofocus {
            let distance: F32 = ak_geo_max_scalar(1.0,p.values[14]*1000.0-85.0);
            return 85.0*85.0*cast<F32>(width)/(72.0*p.optics[1]*distance);
        }
        if p.optics[0] != 2.0 || p.values[15] <= 0.0 { return p.values[15]; }
        // Thin lens, 85 mm on a 36 mm gate. The original aperture slider is a gain (4 = unity).
        let distance: F32 = ak_geo_max_scalar(1.0,p.values[14]*1000.0-85.0);
        return (p.values[15]*0.25)*85.0*85.0*cast<F32>(width)/(72.0*p.optics[1]*distance);
    }

    fn ak_film_active(p: AkPost) -> Bool {
        return p.enabled && p.akari[7] <= 1.0 && (ak_film_scatter(p) || p.optics[3] > 0.0 ||
            p.values[11] > 0.0 || p.values[13] > 0.0 || ak_film_dof(p) ||
            p.film[0] > 0.0 || p.film[1] > 0.0 || p.film[5] > 0.0 || p.film[6] < 1.0 || p.film[8] > 0.0 || p.film[13] > 0.0);
    }

    fn ak_film_lens(p: AkPost) -> Bool {
        return p.optics[3] > 0.0 || ak_film_dof(p) || p.film[0] > 0.0 || p.film[1] > 0.0;
    }

    fn ak_lut_valid(lut: &AkColorLut) -> Bool {
        let n: USize = lut.edge;
        if n < 2 || n > 33 || len(&lut.colors) != n*n*n || !ak_geo_vec_finite(lut.low) || !ak_geo_vec_finite(lut.high) { return false; }
        let span: AkVec3 = ak_geo_subtract(lut.high,lut.low);
        if !ak_geo_vec_finite(span) || span.x < 0.000001 || span.y < 0.000001 || span.z < 0.000001 { return false; }
        for i in 0..len(&lut.colors) {
            let c: AkVec3 = lut.colors[i];
            if !ak_geo_vec_finite(c) || abs(c.x)>65504.0 || abs(c.y)>65504.0 || abs(c.z)>65504.0 { return false; }
        }
        return true;
    }

    fn ak_lut_color(lut: &AkColorLut, color: AkVec3, strength: F32) -> AkVec3 {
        let n: USize = lut.edge;
        if strength <= 0.0 || n < 2 { return color; }
        let d: AkVec3 = ak_geo_subtract(color,lut.low);
        let span: AkVec3 = ak_geo_subtract(lut.high,lut.low);
        let p: AkVec3 = ak_geo_scale(AkVec3(ak_math_saturate(d.x/span.x),ak_math_saturate(d.y/span.y),
            ak_math_saturate(d.z/span.z)),cast<F32>(n-1));
        let x: USize = cast<USize>(floor(p.x));
        let y: USize = cast<USize>(floor(p.y));
        let z: USize = cast<USize>(floor(p.z));
        let mut sum: AkVec3 = zero<AkVec3>();
        for i in 0..8 {
            let a: USize = x+i%2;
            let b: USize = y+(i/2)%2;
            let c: USize = z+i/4;
            if a >= n || b >= n || c >= n { continue; }
            let w: F32 = (1.0-abs(p.x-cast<F32>(a)))*(1.0-abs(p.y-cast<F32>(b)))*(1.0-abs(p.z-cast<F32>(c)));
            sum = ak_geo_add(sum,ak_geo_scale(lut.colors[a+n*(b+n*c)],w));
        }
        return ak_geo_min(AkVec3(1.0,1.0,1.0),ak_geo_max(zero<AkVec3>(),
            ak_geo_add(color,ak_geo_scale(ak_geo_subtract(sum,color),strength))));
    }

    fn ak_post_valid(p: AkPost) -> Bool {
        if p.values[13] != 0.0 && ak_fsr_selection(p.values[13]) == 0 { return false; }
        for i in 0..16 {
            if !(p.film[i] >= ak_film_limit(i,false) && p.film[i] <= ak_film_limit(i,true)) { return false; }
            if !(p.values[i] >= ak_post_limit(i,false) && p.values[i] <= ak_post_limit(i,true)) { return false; }
        }
        for i in 0..20 {
            if !(p.optics[i] >= ak_optic_limit(i,false) && p.optics[i] <= ak_optic_limit(i,true)) { return false; }
            let v: F32 = p.akari[i];
            if !(v >= ak_akari_limit(i,false) && v <= ak_akari_limit(i,true)) { return false; }
            if (i == 0 || i == 7 || i == 13) && floor(v) != v { return false; }
        }
        return floor(p.optics[0]) == p.optics[0] && floor(p.values[1]) == p.values[1] && p.film[2] <= p.film[3] && floor(p.film[11]) == p.film[11];
    }

    fn ak_post_gain(p: AkPost) -> F32 { return exp(p.values[0]*0.69314718056); }

    fn ak_post_channel(x: F32, curve: F32, luma: F32) -> F32 {
        if curve == 1.0 { return ak_math_saturate(x*(2.51*x+0.03)/(x*(2.43*x+0.59)+0.14)); }
        if curve == 2.0 { return 1.0-exp(-x); }
        return ak_math_saturate(x/(1.0+luma));
    }

    fn ak_post_grade(c: AkVec3, p: AkPost, light: F32) -> AkVec3 {
        let weights: AkVec3 = AkVec3(0.2126,0.7152,0.0722);
        let hdr: AkVec3 = ak_geo_scale(c,light);
        let l: F32 = ak_geo_dot(hdr,weights);
        let curve: F32 = p.values[1];
        let mapped: AkVec3 = AkVec3(ak_post_channel(hdr.x,curve,l),ak_post_channel(hdr.y,curve,l),ak_post_channel(hdr.z,curve,l));
        let grey: F32 = ak_geo_dot(mapped,weights);
        let shift: F32 = 0.18+(grey*(1.0-p.values[5])-0.18)*p.values[6];
        let result: AkVec3 = ak_geo_add(ak_geo_scale(mapped,p.values[5]*p.values[6]),AkVec3(shift,shift,shift));
        return ak_geo_max(zero<AkVec3>(),ak_geo_min(result,AkVec3(1.0,1.0,1.0)));
    }

    record AkGlowLevel repr(C) { width: USize; height: USize; pixels: Buffer<AkVec3>; }

    fn ak_glow_fetch(pixels: &Buffer<AkVec3>, w: USize, h: USize, x: I32, y: I32) -> AkVec3 {
        let mut a: USize = 0;
        let mut b: USize = 0;
        if x > 0 { a = cast<USize>(x); if a >= w { a = w-1; } }
        if y > 0 { b = cast<USize>(y); if b >= h { b = h-1; } }
        return pixels[b*w+a];
    }

    fn ak_glow_down(src: &Buffer<AkVec3>, w: USize, h: USize, p: AkPost, first: Bool) -> AkGlowLevel {
        let width: USize = (w+1)/2;
        let height: USize = (h+1)/2;
        let mut pixels: Buffer<AkVec3> = buffer<AkVec3>(width*height);
        let k: F32 = ak_geo_max_scalar(0.00001,p.values[3]*p.values[4]);
        for y in 0..height {
            for x in 0..width {
                let mut sum: AkVec3 = zero<AkVec3>();
                for j in 0..4 {
                    let mut color: AkVec3 = ak_glow_fetch(src,w,h,cast<I32>(2*x+j%2),cast<I32>(2*y+j/2));
                    if first {
                        let peak: F32 = ak_geo_max_scalar(color.x,ak_geo_max_scalar(color.y,color.z));
                        let d: F32 = peak-p.values[3];
                        let s: F32 = ak_math_clamp(d+k,0.0,2.0*k);
                        color = ak_geo_scale(color,ak_geo_max_scalar(d,s*s/(4.0*k))/ak_geo_max_scalar(0.00001,peak));
                    }
                    sum = ak_geo_add(sum,color);
                }
                pixels[y*width+x] = ak_geo_scale(sum,0.25);
            }
        }
        return AkGlowLevel(width,height,move pixels);
    }

    fn ak_glow_sample(layer: &AkGlowLevel, u: F32, v: F32) -> AkVec3 {
        let x: F32 = u*cast<F32>(layer.width)-0.5;
        let y: F32 = v*cast<F32>(layer.height)-0.5;
        let a: I32 = cast<I32>(floor(x));
        let b: I32 = cast<I32>(floor(y));
        let fx: F32 = x-floor(x);
        let fy: F32 = y-floor(y);
        let mut sum: AkVec3 = zero<AkVec3>();
        for j in 0..4 {
            let mut k: F32 = fx;
            if j%2 == 0 { k = 1.0-fx; }
            if j < 2 { k = k*(1.0-fy); } else { k = k*fy; }
            let color: AkVec3 = ak_glow_fetch(&layer.pixels,layer.width,layer.height,a+cast<I32>(j%2),b+cast<I32>(j/2));
            sum = ak_geo_add(sum,ak_geo_scale(color,k));
        }
        return sum;
    }
}
