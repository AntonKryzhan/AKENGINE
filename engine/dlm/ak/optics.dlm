module ak.optics
import ak.akari

native {
    record AkLensTap repr(C) { rgb: AkVec3; a: F32; }
    record AkLensLayers repr(C) { front: AkLensTap; back: AkLensTap; }
    record AkLensUV repr(C) { i: USize; dx: USize; dy: USize; u: F32; v: F32; }

    fn ak_lens_uv(w: USize, h: USize, x: F32, y: F32) -> AkLensUV {
        let a: F32 = ak_math_clamp(x,0.0,cast<F32>(w-1));
        let b: F32 = ak_math_clamp(y,0.0,cast<F32>(h-1));
        let ix: USize = cast<USize>(floor(a));
        let iy: USize = cast<USize>(floor(b));
        let mut dx: USize = 0;
        let mut dy: USize = 0;
        if ix+1 < w { dx = 1; }
        if iy+1 < h { dy = w; }
        return AkLensUV(iy*w+ix,dx,dy,a-cast<F32>(ix),b-cast<F32>(iy));
    }

    fn ak_lens_color(src: &Buffer<AkVec3>, q: AkLensUV) -> AkVec3 {
        let a: AkVec3 = ak_akari_mix(src[q.i],src[q.i+q.dx],q.u);
        let b: AkVec3 = ak_akari_mix(src[q.i+q.dy],src[q.i+q.dx+q.dy],q.u);
        return ak_akari_mix(a,b,q.v);
    }

    fn ak_lens_mix(a: AkLensTap, b: AkLensTap, t: F32) -> AkLensTap {
        return AkLensTap(ak_akari_mix(a.rgb,b.rgb,t),ak_math_lerp(a.a,b.a,t));
    }

    fn ak_lens_layer_mix(a: AkLensLayers, b: AkLensLayers, t: F32) -> AkLensLayers {
        return AkLensLayers(ak_lens_mix(a.front,b.front,t),ak_lens_mix(a.back,b.back,t));
    }

    fn ak_lens_sample(src: &Buffer<AkLensLayers>, q: AkLensUV) -> AkLensLayers {
        let a: AkLensLayers = ak_lens_layer_mix(src[q.i],src[q.i+q.dx],q.u);
        let b: AkLensLayers = ak_lens_layer_mix(src[q.i+q.dy],src[q.i+q.dx+q.dy],q.u);
        return ak_lens_layer_mix(a,b,q.v);
    }

    fn ak_lens_tent(src: &Buffer<AkLensLayers>, w: USize, h: USize, x: F32, y: F32) -> AkLensLayers {
        let a: AkLensLayers = ak_lens_sample(src,ak_lens_uv(w,h,x-0.5,y-0.5));
        let b: AkLensLayers = ak_lens_sample(src,ak_lens_uv(w,h,x+0.5,y-0.5));
        let c: AkLensLayers = ak_lens_sample(src,ak_lens_uv(w,h,x-0.5,y+0.5));
        let d: AkLensLayers = ak_lens_sample(src,ak_lens_uv(w,h,x+0.5,y+0.5));
        return ak_lens_layer_mix(ak_lens_layer_mix(a,b,0.5),ak_lens_layer_mix(c,d,0.5),0.5);
    }

    fn ak_film_coc(v: AkAkariView, z: F32) -> F32 {
        let mut d: F32 = z;
        if d <= 0.0 { d = v.camera.far; }
        return ak_math_clamp(ak_film_aperture(v.post,v.w)*(1.0-v.post.values[14]/d),-v.post.film[12],v.post.film[12]);
    }

    fn ak_lens_seed(i: USize, v: AkAkariView, g: &Buffer<AkAkariPixel>, src: &Buffer<AkVec3>) -> AkLensLayers guarantees(ThreadSafe) {
        let w: USize = (v.w+1)/2;
        let mut layers: AkLensLayers = zero<AkLensLayers>();
        let mut front: F32 = 0.0;
        let mut distant: AkVec3 = zero<AkVec3>();
        let mut far_weight: F32 = 0.0;
        for j in 0..4 {
            let mut x: USize = (i%w)*2+j%2;
            let mut y: USize = (i/w)*2+j/2;
            if x >= v.w { x = v.w-1; }
            if y >= v.h { y = v.h-1; }
            let at: USize = x+y*v.w;
            let r: F32 = ak_film_coc(v,g[at].z);
            let alpha: F32 = ak_sky_fade(0.25,1.5,-r);
            layers.front.rgb = ak_geo_add(layers.front.rgb,ak_geo_scale(src[at],0.25*alpha));
            layers.front.a = layers.front.a+0.25*alpha;
            layers.back.rgb = ak_geo_add(layers.back.rgb,ak_geo_scale(src[at],0.25*(1.0-alpha)));
            let weight: F32 = ak_sky_fade(0.25,1.5,r);
            distant = ak_geo_add(distant,ak_geo_scale(src[at],weight));
            far_weight = far_weight+weight;
            layers.back.a = ak_geo_max_scalar(r,layers.back.a);
            front = ak_geo_min_scalar(front,r);
        }
        if front < -0.25 { layers.back.a = front; }
        else if far_weight > 0.0 { layers.back.rgb = ak_geo_scale(distant,1.0/far_weight); }
        return layers;
    }

    fn ak_lens_support(i: USize, v: AkAkariView, seeds: &Buffer<AkLensLayers>) -> F32 guarantees(ThreadSafe) {
        let w: USize = (v.w+1)/2;
        let h: USize = (v.h+1)/2;
        let tiles: USize = (w+7)/8;
        let mut radius: F32 = 0.0;
        for dy in 0..8 {
            let y: USize = (i/tiles)*8+dy;
            if y >= h { break; }
            for dx in 0..8 {
                let x: USize = (i%tiles)*8+dx;
                if x >= w { break; }
                radius = ak_geo_max_scalar(radius,-seeds[y*w+x].back.a);
            }
        }
        return radius;
    }

    fn ak_lens_bokeh(i: USize, v: AkAkariView, seeds: &Buffer<AkLensLayers>, tiles: &Buffer<F32>) -> AkLensLayers guarantees(ThreadSafe) {
        let w: USize = (v.w+1)/2;
        let h: USize = (v.h+1)/2;
        let x: F32 = cast<F32>(i%w);
        let y: F32 = cast<F32>(i/w);
        let center: F32 = seeds[i].back.a;
        let mut support: F32 = ak_geo_max_scalar(-center,0.0);
        let sq: F32 = sqrt(v.post.optics[2]);
        let stretch: F32 = sq*(1.0+0.45*v.post.optics[4]);
        if support < v.post.film[12] {
            let span: F32 = v.post.film[12]*stretch*0.5+3.0;
            let tw: USize = (w+7)/8;
            let th: USize = (h+7)/8;
            let x0: USize = cast<USize>(floor(ak_geo_max_scalar(0.0,(x-span)/8.0)));
            let y0: USize = cast<USize>(floor(ak_geo_max_scalar(0.0,(y-span)/8.0)));
            let x1: USize = cast<USize>(floor(ak_geo_min_scalar(cast<F32>(tw-1),(x+span)/8.0)))+1;
            let y1: USize = cast<USize>(floor(ak_geo_min_scalar(cast<F32>(th-1),(y+span)/8.0)))+1;
            for ty in y0..y1 {
                for tx in x0..x1 {
                    let r: F32 = tiles[ty*tw+tx];
                    if r <= support { continue; }
                    let dx: F32 = ak_geo_max_scalar(abs(x-cast<F32>(tx*8)-3.5)-3.5,0.0);
                    let dy: F32 = ak_geo_max_scalar(abs(y-cast<F32>(ty*8)-3.5)-3.5,0.0);
                    let outside: F32 = sqrt(dx*dx+dy*dy)-0.5*r*stretch;
                    support = ak_geo_max_scalar(support,r*(1.0-ak_sky_fade(1.0,3.0,outside)));
                }
            }
        }
        let fw: F32 = cast<F32>(w);
        let fh: F32 = cast<F32>(h);
        let ax: F32 = x+0.5-0.5*fw;
        let ay: F32 = y+0.5-0.5*fh;
        let length2: F32 = ax*ax+ay*ay;
        let edge: F32 = ak_math_saturate(4.0*length2/(fw*fw+fh*fh));
        let mut nx: F32 = 1.0;
        let mut ny: F32 = 0.0;
        if length2 > 0.000001 { nx = ax/sqrt(length2); ny = ay/sqrt(length2); }
        let swirl: F32 = v.post.optics[4]*edge;
        let cat: F32 = v.post.optics[5]*edge;
        let count: USize = 16+8*cast<USize>(v.post.film[11]);
        let mut layers: AkLensLayers = zero<AkLensLayers>();
        for layer in 0..2 {
            let mut reach: F32 = abs(center);
            if layer == 0 { reach = support; }
            else if center < 0.0 { reach = reach*1.24; }
            if reach <= 0.25 { continue; }
            let mut total: F32 = 0.0;
            let mut sum: AkLensTap = zero<AkLensTap>();
            let mut dx: F32 = 1.0;
            let mut dy: F32 = 0.0;
            if (i%w)%2 != 0 { dx = 0.0; dy = 1.0; }
            if (i/w)%2 != 0 { dx = -dx; dy = -dy; }
            for k in 0..count {
                let t: F32 = (cast<F32>(k)+0.5)/cast<F32>(count);
                let u: F32 = sqrt(t)*(dx*nx+dy*ny);
                let a: F32 = u*(1.0-0.65*swirl-0.28*cat);
                let b: F32 = sqrt(t)*(dy*nx-dx*ny)*(1.0+0.45*swirl);
                let sx: F32 = x+0.5*reach*(nx*a-ny*b)/sq;
                let sy: F32 = y+0.5*reach*(ny*a+nx*b)*sq;
                let d: F32 = -0.737368879*dx-0.675490294*dy;
                dy = 0.675490294*dx-0.737368879*dy; dx = d;
                let mut tap: AkLensLayers = zero<AkLensLayers>();
                if layer == 1 && center > 0.25 { tap = seeds[ak_lens_uv(w,h,sx+0.5,sy+0.5).i]; }
                else { tap = ak_lens_sample(seeds,ak_lens_uv(w,h,sx,sy)); }
                let mut weight: F32 = (1.0+3.0*v.post.optics[6]*t*t*t)*(1.0-ak_sky_fade(0.86,1.15,t+cat*abs(u)*0.7)*cat);
                if layer == 0 {
                    total = total+weight;
                    sum.rgb = ak_geo_add(sum.rgb,ak_geo_scale(tap.front.rgb,weight));
                    sum.a = sum.a+weight*tap.front.a;
                } else {
                    if center > 0.25 && tap.back.a >= 0.0 { weight = weight*ak_sky_fade(0.25,1.5,tap.back.a); }
                    total = total+weight;
                    sum.rgb = ak_geo_add(sum.rgb,ak_geo_scale(tap.back.rgb,weight));
                    sum.a = sum.a+weight*(1.0-tap.front.a);
                }
            }
            let factor: F32 = 1.0/ak_geo_max_scalar(total,0.00001);
            let value: AkLensTap = AkLensTap(ak_geo_scale(sum.rgb,factor),sum.a*factor);
            if layer == 0 { layers.front = value; } else { layers.back = value; }
        }
        return layers;
    }

    fn ak_lens_bright(l: F32, threshold: F32) -> F32 {
        let knee: F32 = 0.25*threshold+0.001;
        let x: F32 = ak_math_clamp(l-threshold+knee,0.0,2.0*knee);
        return ak_geo_max_scalar(l-threshold,x*x/(4.0*knee))/ak_geo_max_scalar(l,0.00001);
    }

    fn ak_lens_shine(i: USize, v: AkAkariView, src: &Buffer<AkVec3>) -> AkLensTap guarantees(ThreadSafe) {
        let w: USize = (v.w+3)/4;
        let exposure: F32 = ak_post_gain(v.post);
        let mut sum: AkLensTap = zero<AkLensTap>();
        for j in 0..16 {
            let mut x: USize = (i%w)*4+j%4;
            let mut y: USize = (i/w)*4+j/4;
            if x >= v.w { x = v.w-1; }
            if y >= v.h { y = v.h-1; }
            let c: AkVec3 = src[x+y*v.w];
            let l: F32 = ak_akari_luma(c);
            sum.rgb = ak_geo_add(sum.rgb,ak_geo_scale(c,ak_lens_bright(l*exposure,v.post.optics[8])/16.0));
            sum.a = sum.a+l*ak_lens_bright(l*exposure,v.post.optics[17])/16.0;
        }
        return sum;
    }

    fn ak_lens_light(src: &Buffer<AkLensTap>, q: AkLensUV) -> AkLensTap {
        let a: AkLensTap = ak_lens_mix(src[q.i],src[q.i+q.dx],q.u);
        let b: AkLensTap = ak_lens_mix(src[q.i+q.dy],src[q.i+q.dx+q.dy],q.u);
        return ak_lens_mix(a,b,q.v);
    }

    fn ak_lens_frac(x: F32) -> F32 { return x-floor(x); }
    fn ak_lens_dust(x: F32, y: F32) -> F32 {
        let a: F32 = (x+0.5)/5.0;
        let b: F32 = (y+0.5)/5.0;
        let u: F32 = ak_lens_frac(floor(a)*0.1031);
        let v: F32 = ak_lens_frac(floor(b)*0.1030);
        let t: F32 = ak_lens_frac(floor(a)*0.0973);
        let k: F32 = u*(v+33.33)+v*(t+33.33)+t*(u+33.33);
        let dx: F32 = ak_lens_frac(a)-0.25-0.5*ak_lens_frac((u+k+v+k)*(t+k));
        let dy: F32 = ak_lens_frac(b)-0.25-0.5*ak_lens_frac((u+k+t+k)*(v+k));
        return ak_lens_frac((v+k+t+k)*(u+k))*ak_math_saturate(1.0-(dx*dx+dy*dy)*25.0);
    }

    fn ak_lens_glare(i: USize, v: AkAkariView, src: &Buffer<AkLensTap>) -> AkVec3 guarantees(ThreadSafe) {
        let w: USize = (v.w+3)/4;
        let h: USize = (v.h+3)/4;
        let x: F32 = cast<F32>(i%w);
        let y: F32 = cast<F32>(i/w);
        let o: Array<F32,20> = v.post.optics;
        let mut sum: AkVec3 = zero<AkVec3>();
        if o[7] > 0.0 {
            let fan: F32 = ((x+0.5)/cast<F32>(w)-0.5)*0.4;
            let phase: F32 = x+0.5+((y+0.5)/cast<F32>(h)-0.5)*fan*cast<F32>(w);
            let mask: F32 = 0.5+0.3*sin(phase*1.74+1.6*sin(phase*0.21))+0.2*sin(phase*2.83);
            let mut glare: AkVec3 = zero<AkVec3>();
            let mut total: F32 = 0.0;
            for j in 0..25 {
                let t: F32 = (cast<F32>(j)-12.0)/12.0;
                let weight: F32 = exp(-3.5*t*t);
                let d: F32 = t*o[9]*0.25;
                let c: AkLensTap = ak_lens_light(src,ak_lens_uv(w,h,x-fan*d,y+d));
                glare = ak_geo_add(glare,ak_geo_scale(c.rgb,weight));
                total = total+weight;
            }
            glare = ak_geo_scale(glare,1.0/total);
            let desat: AkVec3 = ak_akari_mix(glare,ak_akari_grey(ak_akari_luma(glare)),0.24);
            sum = ak_geo_scale(desat,o[7]*ak_math_lerp(1.0,0.16+1.68*mask,o[10]));
        }
        if o[11] > 0.0 {
            let theta: F32 = o[12]*0.01745329252;
            let dx: F32 = cos(theta)*o[9]/48.0;
            let dy: F32 = sin(theta)*o[9]/48.0;
            let mut streak: AkVec3 = zero<AkVec3>();
            let mut total: F32 = 0.0;
            let mut weight: F32 = 1.0;
            for j in 1..17 {
                let u: F32 = dx*cast<F32>(j);
                let t: F32 = dy*cast<F32>(j);
                let a: AkLensTap = ak_lens_light(src,ak_lens_uv(w,h,x+u,y+t));
                let b: AkLensTap = ak_lens_light(src,ak_lens_uv(w,h,x-u,y-t));
                streak = ak_geo_add(streak,ak_geo_scale(ak_geo_add(a.rgb,b.rgb),weight));
                total = total+2.0*weight;
                weight = weight*o[13];
            }
            sum = ak_geo_add(sum,ak_geo_scale(streak,o[11]/total));
        }
        if o[14] > 0.0 { sum = ak_geo_scale(sum,1.0+o[14]*ak_lens_dust(x,y)); }
        if o[15] > 0.0 {
            let width: Array<F32,3> = array<Array<F32,3>>(1.0+0.45*o[18],1.0-0.24*o[18],1.0-0.54*o[18]);
            let mut halo: Array<F32,3> = zero<Array<F32,3>>();
            let mut total: Array<F32,3> = zero<Array<F32,3>>();
            let mut dx: F32 = 1.0;
            let mut dy: F32 = 0.0;
            for j in 0..24 {
                let t: F32 = (cast<F32>(j)+0.5)/24.0;
                let radius: F32 = sqrt(t)*o[16]*0.25;
                let tap: AkLensTap = ak_lens_light(src,ak_lens_uv(w,h,x+dx*radius,y+dy*radius));
                for k in 0..3 {
                    let weight: F32 = exp(-3.5*t/(width[k]*width[k]));
                    halo[k] = halo[k]+weight*tap.a;
                    total[k] = total[k]+weight;
                }
                let d: F32 = -0.737368879*dx-0.675490294*dy;
                dy = 0.675490294*dx-0.737368879*dy; dx = d;
            }
            for k in 0..3 { halo[k] = ak_geo_max_scalar(halo[k]/total[k]-src[i].a,0.0)*o[15]; }
            sum = ak_geo_add(sum,AkVec3(halo[0],halo[1]*(1.0-0.77*o[19]),halo[2]*(1.0-0.94*o[19])));
        }
        return ak_geo_min(sum,ak_akari_grey(65504.0));
    }

    fn ak_lens_compose(i: USize, v: AkAkariView, src: &Buffer<AkVec3>, glow: &Buffer<AkVec3>) -> AkVec3 guarantees(ThreadSafe) {
        let q: AkLensUV = ak_lens_uv((v.w+3)/4,(v.h+3)/4,cast<F32>(i%v.w)*0.25-0.375,cast<F32>(i/v.w)*0.25-0.375);
        return ak_geo_min(ak_geo_add(src[i],ak_lens_color(glow,q)),ak_akari_grey(65504.0));
    }
}
