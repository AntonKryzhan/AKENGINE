module ak.akari
import ak.akari_world

native {
    record AkRasterCamera repr(C) {
        position: AkWorldPosition; view: AkQuat; tangent_x: F32; tangent_y: F32; near: F32; far: F32; reversed_z: Bool; canvas: Bool; cut: U32;
    }
    record AkAkariTransform repr(C) { q: AkQuat; position: AkVec3; scale: AkVec3; generation: U32; }
    record AkAkariMotion repr(C) { q: AkQuat; offset: AkVec3; valid: Bool; stable: Bool; }
    record AkAkariHistory repr(C) {
        width: USize; height: USize; frame: U64; settings: AkPost; previous: AkRasterCamera; next: AkRasterCamera;
        objects: Buffer<AkAkariTransform>; motion: Buffer<AkAkariMotion>;
    }

    fn ak_akari_begin(h: &mut AkAkariHistory, camera: AkRasterCamera, w: USize, height: USize, p: AkPost) -> Bool {
        let old: AkRasterCamera = h.previous;
        let delta: AkVec3 = ak_world_relative(camera.position,old.position,1024.0);
        let q: AkQuat = ak_geo_quat_multiply(old.view,ak_akari_inverse(camera.view));
        let mut valid: Bool = h.frame != 0 && h.width == w && h.height == height && p.akari[1] > 0.0 &&
            camera.tangent_x == old.tangent_x && camera.tangent_y == old.tangent_y && camera.reversed_z == old.reversed_z &&
            camera.cut == old.cut && camera.near == old.near && camera.far == old.far && ak_geo_length_squared(delta) <= 64.0 && abs(q.w) >= 0.8660254;
        for i in 0..20 { if h.settings.akari[i] != p.akari[i] { valid = false; } }
        for i in 8..13 { if h.settings.values[i] != p.values[i] { valid = false; } }
        h.settings = p; h.width = w; h.height = height; h.next = camera;
        return valid;
    }

    fn ak_akari_motion(h: &mut AkAkariHistory, world: &AkWorld, camera: AkRasterCamera, valid: Bool) -> Unit {
        let mut count: USize = len(&world.entities);
        if count > 2047 { count = 2047; }
        resize(&mut h.motion,count);
        resize(&mut h.objects,count);
        let camera_rot: AkQuat = ak_geo_quat_multiply(h.previous.view,ak_akari_inverse(camera.view));
        let delta: AkVec3 = ak_geo_rotate(h.previous.view,ak_world_relative(camera.position,h.previous.position,1024.0));
        for i in 0..count {
            let item: &AkEntity = &world.entities[i];
            let t: AkEulerTransform = item.transform.value;
            let position: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(ak_ecs_position(item),camera.position,1024.0));
            let q: AkQuat = ak_geo_quat_multiply(camera.view,ak_transform_quat_from_euler(t.rotation));
            let old: AkAkariTransform = h.objects[i];
            let generation: U32 = world.slots[i].generation;
            let current: AkAkariTransform = AkAkariTransform(q,position,t.scale,generation);
            let rot: AkQuat = ak_geo_quat_normalize(ak_geo_quat_multiply(old.q,ak_akari_inverse(q)));
            let offset: AkVec3 = ak_geo_subtract(old.position,ak_geo_rotate(rot,position));
            let rigid: Bool = valid && generation == old.generation &&
                ak_geo_vec_nearly(old.scale,t.scale,0.00001,0.00001) && ak_geo_vec_finite(offset);
            let static_: Bool = rigid && ak_geo_vec_nearly(offset,delta,0.0005,0.00001) &&
                abs(ak_geo_quat_multiply(rot,ak_akari_inverse(camera_rot)).w) >= 0.999999;
            h.motion[i] = AkAkariMotion(rot,offset,rigid,static_);
            h.objects[i] = current;
        }
    }

    fn ak_akari_end(h: &mut AkAkariHistory) -> Unit {
        h.previous = h.next;
        h.frame = wrapping_add(h.frame,U64(1));
    }

    record AkAkariPixel repr(C) { normal: AkVec3; rho: AkVec3; ambient: AkVec3; z: F32; key: U32; rough: F32; f0: AkVec3; }
    record AkAkariGuide repr(C) { p: AkVec3; n: AkVec3; rho: AkVec3; source: AkVec3; key: U32; }
    record AkAkariSignal repr(C) { light: AkVec3; ao: F32; diffuse: F32; sky: F32; }
    record AkAkariHit repr(C) { id: USize; weight: F32; }
    record AkAkariTrace repr(C) {
        hits: Array<AkAkariHit,10>; first: AkVec3; coverage: F32; vis: AkVec3; cache: AkAkariCache;
    }
    record AkAkariView repr(C) {
        w: USize; h: USize; width: USize; height: USize; camera: AkRasterCamera; post: AkPost; phase: F32;
    }
    record AkAkariScreen repr(C) {
        pixels: Buffer<AkAkariPixel>; volume: AkAkariVolume; history: AkAkariHistory;
        atlas: Buffer<AkAkariProbe>; previous: Buffer<AkAkariGuide>; resolved: Buffer<AkAkariSignal>;
    }

    // Camera-relative surface atlas, 24 by 6 by 24 two-metre cells. The step
    // divides the world sector exactly, including across negative coordinates.
    record AkAkariProbe repr(C) {
        point: AkVec3; normal: AkVec3; color: AkVec3; key: U32; visibility: F32; weight: F32; captured: Bool;
    }

    fn ak_akari_origin(position: AkWorldPosition) -> AkVec3 {
        let eye: AkVec3 = ak_world_local_float(position);
        return ak_geo_subtract(AkVec3(2.0*floor(eye.x*0.5)-24.0,2.0*floor(eye.y*0.5)-6.0,2.0*floor(eye.z*0.5)-24.0),eye);
    }

    fn ak_akari_shift(position: AkWorldPosition, previous: AkWorldPosition) -> AkVec3 {
        let delta: AkVec3 = ak_world_relative(position,previous,1024.0);
        if ak_geo_length_squared(delta) > 64.0 { return zero<AkVec3>(); }
        let d: AkVec3 = ak_geo_add(delta,ak_geo_subtract(ak_akari_origin(position),ak_akari_origin(previous)));
        return AkVec3(floor(d.x*0.5+0.5),floor(d.y*0.5+0.5),floor(d.z*0.5+0.5));
    }

    fn ak_akari_probe_id(p: AkVec3) -> USize {
        if p.x < 0.0 || p.y < 0.0 || p.z < 0.0 || p.x >= 24.0 || p.y >= 6.0 || p.z >= 24.0 { return 3456; }
        return cast<USize>(p.x)+24*(cast<USize>(p.y)+6*cast<USize>(p.z));
    }

    fn ak_akari_capture(v: AkAkariView, state: &AkAkariScreen, field: &AkAkariField, valid: Bool) -> Buffer<AkAkariProbe> {
        let mut probes: Buffer<AkAkariProbe> = buffer<AkAkariProbe>(3456);
        let origin: AkVec3 = ak_akari_origin(v.camera.position);
        let delta: AkVec3 = ak_world_relative(v.camera.position,state.history.previous.position,1024.0);
        let shift: AkVec3 = ak_akari_shift(v.camera.position,state.history.previous.position);
        let inverse: AkQuat = ak_akari_inverse(v.camera.view);
        for i in 0..3456 {
            let cell: AkVec3 = AkVec3(cast<F32>(i%24),cast<F32>((i/24)%6),cast<F32>(i/144));
            let center: AkVec3 = ak_geo_add(ak_geo_add(origin,ak_geo_scale(cell,2.0)),ak_akari_grey(1.0));
            let old: USize = ak_akari_probe_id(ak_geo_add(cell,shift));
            let mut probe: AkAkariProbe = zero<AkAkariProbe>();
            if valid && old < len(&state.atlas) {
                let prior: AkAkariProbe = state.atlas[old];
                let key: USize = cast<USize>(prior.key);
                if key > 0 && key <= len(&state.history.motion) && state.history.motion[key-1].stable && prior.weight > 0.02 {
                    probe = prior; probe.point = ak_geo_subtract(probe.point,delta);
                    probe.weight = probe.weight*0.95; probe.captured = false;
                }
            }
            let mut best: F32 = 3.0;
            if ak_geo_rotate(v.camera.view,center).z > -1.74 {
                for k in 0..9 {
                    let mut target: AkVec3 = center;
                    if k != 0 {
                        let j: USize = k-1;
                        let offset: AkVec3 = AkVec3(cast<F32>(j%2),cast<F32>((j/2)%2),cast<F32>(j/4));
                        target = ak_geo_add(center,ak_geo_subtract(ak_geo_scale(offset,1.24),ak_akari_grey(0.62)));
                    }
                    target = ak_geo_rotate(v.camera.view,target);
                    if target.z <= v.camera.near { continue; }
                    let uv: AkVec3 = ak_akari_project(v,target);
                    if uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0 { continue; }
                    let j: USize = cast<USize>(floor(uv.x*cast<F32>(v.width)))+v.width*cast<USize>(floor(uv.y*cast<F32>(v.height)));
                    let g: AkAkariGuide = field.views[j];
                    if g.key == 0 || g.p.z <= 0.0 { continue; }
                    let point: AkVec3 = ak_geo_rotate(inverse,g.p);
                    let d: AkVec3 = ak_geo_subtract(point,center);
                    let cost: F32 = ak_geo_length_squared(d);
                    if cost >= best || abs(d.x) > 1.001 || abs(d.y) > 1.001 || abs(d.z) > 1.001 { continue; }
                    best = cost;
                    let n: AkVec3 = ak_geo_rotate(inverse,g.n);
                    let mut color: AkVec3 = ak_geo_scale(g.source,1.0/(1.0+ak_akari_luma(g.source)/(v.post.akari[5]*2.0)));
                    let mut open: F32 = field.traces[j].vis.y;
                    if probe.key == g.key && !probe.captured && ak_geo_length_squared(ak_geo_subtract(probe.point,point)) < 0.36 &&
                        ak_geo_dot(probe.normal,n) > 0.92 {
                        let diff: F32 = abs(ak_akari_luma(ak_geo_subtract(color,probe.color)))/ak_geo_max_scalar(0.01,ak_akari_luma(color));
                        let a: F32 = 0.85*probe.weight*(1.0-ak_sky_fade(0.1,0.5,diff));
                        color = ak_akari_mix(color,probe.color,a);
                        open = ak_math_lerp(open,probe.visibility,a);
                    }
                    probe = AkAkariProbe(point,n,color,g.key,open,1.0,true);
                }
            }
            probes[i] = probe;
        }
        return move probes;
    }

    fn ak_akari_gather(v: AkAkariView, atlas: &Buffer<AkAkariProbe>, guide: AkAkariGuide, trace: &mut AkAkariTrace) -> Unit {
        if guide.p.z <= 0.0 { return; }
        let inverse: AkQuat = ak_akari_inverse(v.camera.view);
        let point: AkVec3 = ak_geo_rotate(inverse,guide.p);
        let n: AkVec3 = ak_geo_rotate(inverse,guide.n);
        let q: AkVec3 = ak_geo_subtract(ak_geo_add(point,ak_geo_scale(n,1.1)),ak_akari_origin(v.camera.position));
        let uv: AkVec3 = ak_geo_subtract(ak_geo_scale(q,0.5),ak_akari_grey(0.5));
        let mut color: AkVec3 = zero<AkVec3>();
        let mut shadow: F32 = 0.0;
        for k in 0..8 {
            let c: AkVec3 = AkVec3(floor(uv.x)+cast<F32>(k%2),floor(uv.y)+cast<F32>((k/2)%2),floor(uv.z)+cast<F32>(k/4));
            let id: USize = ak_akari_probe_id(c);
            if id == 3456 { continue; }
            let probe: AkAkariProbe = atlas[id];
            if probe.weight <= 0.0 { continue; }
            let d: AkVec3 = ak_geo_subtract(probe.point,point);
            let d2: F32 = ak_geo_length_squared(d);
            if d2 < 0.0001 || d2 > v.post.values[12]*v.post.values[12] { continue; }
            let w: F32 = (1.0-abs(uv.x-c.x))*(1.0-abs(uv.y-c.y))*(1.0-abs(uv.z-c.z))*probe.weight;
            let plane: F32 = ak_geo_dot(n,d);
            let cosine: F32 = ak_math_saturate(ak_geo_dot(n,probe.normal));
            let c4: F32 = cosine*cosine*cosine*cosine;
            shadow = shadow+w*(1.0-probe.visibility)*c4*c4*c4*(1.0-ak_sky_fade(0.02,0.2,abs(plane)));
            let facing: F32 = -ak_geo_dot(probe.normal,d);
            if plane <= 0.025 || facing <= 0.025 { continue; }
            color = ak_geo_add(color,ak_geo_scale(probe.color,w*plane*facing/(d2*(1.0+d2))));
        }
        trace.vis.y = trace.vis.y*(1.0-ak_math_saturate(shadow*v.post.akari[15]*(1.0-trace.vis.y)));
        let captured: AkVec3 = ak_geo_scale(ak_akari_mix(ak_akari_grey(ak_akari_luma(color)),color,0.43),1.6);
        trace.cache.light = ak_akari_mix(captured,ak_geo_scale(trace.cache.light,v.post.akari[3]),trace.cache.weight);
    }

    fn ak_akari_point(v: AkAkariView, id: USize, z: F32) -> AkVec3 {
        let x: F32 = (cast<F32>(id%v.w)+0.5)*2.0/cast<F32>(v.w)-1.0;
        let y: F32 = 1.0-(cast<F32>(id/v.w)+0.5)*2.0/cast<F32>(v.h);
        return AkVec3(x*v.camera.tangent_x*z,y*v.camera.tangent_y*z,z);
    }

    fn ak_akari_anchor(v: AkAkariView, i: USize) -> USize {
        let x: USize = (2*(i%v.width)+1)*v.w/(2*v.width);
        let y: USize = (2*(i/v.width)+1)*v.h/(2*v.height);
        return x+y*v.w;
    }

    fn ak_akari_project(v: AkAkariView, p: AkVec3) -> AkVec3 {
        return AkVec3(0.5+0.5*p.x/(p.z*v.camera.tangent_x),0.5-0.5*p.y/(p.z*v.camera.tangent_y),1.0/p.z);
    }

    fn ak_akari_weight(v: AkAkariView, p: AkVec3, n: AkVec3, q: AkAkariGuide, step: F32) -> F32 {
        if q.p.z <= 0.0 { return 0.0; }
        let d: F32 = ak_math_saturate(ak_geo_dot(n,q.n));
        if d < 0.6 { return 0.0; }
        let sigma: F32 = ak_geo_max_scalar(0.005,p.z*ak_geo_max_scalar(0.004,0.6*step*v.camera.tangent_y/cast<F32>(v.height)));
        let gap: F32 = abs(ak_geo_dot(n,ak_geo_subtract(p,q.p)))/sigma;
        if gap >= 5.0 { return 0.0; }
        let d4: F32 = d*d*d*d;
        return d4*d4*d4*exp(-gap);
    }

    fn ak_akari_primitive(angle: F32, nx: F32, ny: F32) -> F32 {
        let s: F32 = sin(angle);
        let integral: F32 = 0.5*(nx*s*s+ny*(angle-s*cos(angle)));
        if angle < 0.0 { return -integral; }
        return integral;
    }

    fn ak_akari_arc(a: F32, b: F32, x: F32, y: F32) -> F32 {
        if a >= b { return 0.0; }
        return ak_geo_max_scalar(0.0,ak_akari_primitive(b,x,y)-ak_akari_primitive(a,x,y));
    }

    fn ak_akari_sky_arc(a: F32, b: F32, x: F32, y: F32, angle: F32) -> F32 {
        let mut sum: F32 = 0.0;
        for i in 0..3 {
            let center: F32 = angle+(cast<F32>(i)-1.0)*6.28318530718;
            sum = sum+ak_akari_arc(ak_geo_max_scalar(a,center-1.570796327),ak_geo_min_scalar(b,center+1.570796327),x,y);
        }
        return sum;
    }

    fn ak_akari_angle(c: F32) -> F32 { return atan2(sqrt(ak_math_saturate(1.0-c*c)),c); }

    fn ak_akari_gtao(i: USize, v: AkAkariView, center: AkAkariGuide, pixels: &Buffer<AkAkariPixel>) -> AkVec3 {
        let id: USize = ak_akari_anchor(v,i);
        let p: AkVec3 = center.p;
        let n: AkVec3 = center.n;
        let view: AkVec3 = ak_geo_normalize(ak_geo_scale(p,-1.0),AkVec3(0.0,0.0,-1.0));
        let up: AkVec3 = ak_geo_rotate(v.camera.view,AkVec3(0.0,1.0,0.0));
        let radius: F32 = v.post.values[9];
        let bias: F32 = v.post.akari[8];
        let cb: F32 = sqrt(1.0-bias*bias);
        let thickness: F32 = v.post.akari[6];
        let mut slices: USize = 2;
        if v.post.akari[0] == 0.0 { slices = 1; }
        let mut steps: USize = 4;
        if v.post.akari[0] < 2.0 || v.h >= 2160 { steps = 3; }
        let seed: F32 = cast<F32>((i%v.width)%4)*0.25+cast<F32>((i/v.width)%4)*0.0625+v.phase*0.61803399;
        let size: F32 = 0.5*radius*cast<F32>(v.h)/(v.camera.tangent_y*p.z);
        let mut total: F32 = 0.0;
        let mut visible: AkVec3 = zero<AkVec3>();
        let mut sky: F32 = 0.0;
        for j in 0..slices {
            let angle: F32 = (cast<F32>(j)+(seed-floor(seed)))*3.141592654/cast<F32>(slices);
            let dir: AkVec3 = AkVec3(cos(angle),sin(angle),0.0);
            let t: AkVec3 = ak_geo_normalize(ak_geo_subtract(dir,ak_geo_scale(view,ak_geo_dot(dir,view))),dir);
            let nx: F32 = ak_geo_max_scalar(0.00001,ak_geo_dot(n,view));
            let ny: F32 = ak_geo_dot(n,t);
            let alpha: F32 = atan2(ny,nx);
            let lo: F32 = alpha-1.570796327;
            let hi: F32 = alpha+1.570796327;
            let mut contact: Array<F32,2> = array<Array<F32,2>>(cos(lo),cos(hi));
            let mut diffuse: Array<F32,2> = contact;
            for side in 0..2 {
                let base: F32 = contact[side];
                for k in 0..steps {
                    let s: F32 = (cast<F32>(k)+0.5)/cast<F32>(steps);
                    let offset: F32 = (cast<F32>(side)*2.0-1.0)*s*s*size;
                    let x: F32 = floor(cast<F32>(id%v.w)+0.5+dir.x*offset);
                    let y: F32 = floor(cast<F32>(id/v.w)+0.5-dir.y*offset);
                    if x < 0.0 || y < 0.0 || x >= cast<F32>(v.w) || y >= cast<F32>(v.h) { continue; }
                    let tap: USize = cast<USize>(y)*v.w+cast<USize>(x);
                    if pixels[tap].z <= 0.0 { continue; }
                    let d: AkVec3 = ak_geo_subtract(ak_akari_point(v,tap,pixels[tap].z),p);
                    let dist: F32 = ak_geo_length(d);
                    if dist < 0.0001 || dist >= radius || ak_geo_dot(n,d) <= dist*0.0001 { continue; }
                    let a: F32 = ak_math_clamp(ak_geo_dot(view,d)/dist,-1.0,1.0);
                    let mut corrected: F32 = a*cb-bias*sqrt(ak_math_saturate(1.0-a*a));
                    if a < -cb { corrected = -1.0; }
                    let radial: F32 = 1.0-dist*dist/(radius*radius);
                    let thin: F32 = 1.0-ak_sky_fade(thickness,thickness+radius*0.65,-ak_geo_dot(d,view));
                    let weight: F32 = radial*ak_math_lerp(radial,1.0,v.post.akari[9])*thin;
                    contact[side] = ak_geo_max_scalar(contact[side],ak_math_lerp(base,corrected,weight));
                    diffuse[side] = ak_geo_max_scalar(diffuse[side],ak_math_lerp(base,a,weight));
                }
            }
            total = total+ak_akari_arc(lo,hi,nx,ny);
            let a: F32 = ak_geo_max_scalar(lo,-ak_akari_angle(diffuse[0]));
            let b: F32 = ak_geo_min_scalar(hi,ak_akari_angle(diffuse[1]));
            visible.x = visible.x+ak_akari_arc(ak_geo_max_scalar(lo,-ak_akari_angle(contact[0])),ak_geo_min_scalar(hi,ak_akari_angle(contact[1])),nx,ny);
            visible.y = visible.y+ak_akari_arc(a,b,nx,ny);
            let sun_x: F32 = ak_geo_dot(up,view);
            let sun_y: F32 = ak_geo_dot(up,t);
            let mut theta: F32 = 0.0;
            if sun_x*sun_x+sun_y*sun_y >= 0.000000001 { theta = atan2(sun_y,sun_x); }
            sky = sky+ak_akari_sky_arc(lo,hi,nx,ny,theta);
            visible.z = visible.z+ak_akari_sky_arc(a,b,nx,ny,theta);
        }
        let mut aperture: F32 = ak_math_saturate(0.5+0.5*ak_geo_dot(up,n));
        if sky > 0.00001 { aperture = aperture*ak_math_saturate(visible.z/sky); }
        total = ak_geo_max_scalar(total,0.00001);
        return AkVec3(1.0-ak_math_saturate((1.0-visible.x/total)*v.post.values[8]),ak_math_saturate(visible.y/total),aperture);
    }

    fn ak_akari_crossing(v: AkAkariView, pixels: &Buffer<AkAkariPixel>, uv: AkVec3) -> Bool {
        if uv.x < 0.0 || uv.y < 0.0 || uv.x >= 1.0 || uv.y >= 1.0 { return false; }
        let x: USize = cast<USize>(floor(uv.x*cast<F32>(v.w)));
        let y: USize = cast<USize>(floor(uv.y*cast<F32>(v.h)));
        let z: F32 = pixels[y*v.w+x].z;
        return z > 0.0 && uv.z*z <= 1.0;
    }

    fn ak_akari_trace_ray(v: AkAkariView, pixels: &Buffer<AkAkariPixel>, guides: &Buffer<AkAkariGuide>,
        center: AkAkariGuide, ray: AkVec3, radius: F32, net: &AkAkariNet, distance: &mut F32) -> AkAkariHit {
        let miss: AkAkariHit = zero<AkAkariHit>();
        let width: F32 = 2.0*v.camera.tangent_y/cast<F32>(v.h);
        let bias: F32 = ak_math_clamp(width*center.p.z*0.5,0.002,0.052);
        let origin: AkVec3 = ak_geo_add(center.p,ak_geo_scale(center.n,bias));
        let mut reach: F32 = radius;
        if ray.z < 0.0 { reach = ak_geo_min_scalar(reach,(v.camera.near-origin.z)/ray.z); }
        if reach <= bias || origin.z <= v.camera.near { return miss; }
        let a: AkVec3 = ak_akari_project(v,origin);
        if a.x <= 0.0 || a.x >= 1.0 || a.y <= 0.0 || a.y >= 1.0 { return miss; }
        let d: AkVec3 = ak_geo_subtract(ak_akari_project(v,ak_geo_add(origin,ak_geo_scale(ray,reach))),a);
        let fw: F32 = cast<F32>(v.w);
        let fh: F32 = cast<F32>(v.h);
        let mut clip: F32 = 1.0;
        if d.x > 0.0000001 { clip = ak_geo_min_scalar(clip,(1.0-a.x-0.5/fw)/d.x); }
        if d.x < -0.0000001 { clip = ak_geo_min_scalar(clip,(0.5/fw-a.x)/d.x); }
        if d.y > 0.0000001 { clip = ak_geo_min_scalar(clip,(1.0-a.y-0.5/fh)/d.y); }
        if d.y < -0.0000001 { clip = ak_geo_min_scalar(clip,(0.5/fh-a.y)/d.y); }
        if clip <= 0.0001 { return miss; }
        let span: F32 = sqrt(d.x*d.x*fw*fw+d.y*d.y*fh*fh)*clip;
        let steps: USize = cast<USize>(ak_math_clamp(ceil(span*0.25),ak_geo_min_scalar(9.0,6.0+2.0*v.post.akari[0]),32.0));
        let mut front: F32 = 0.0;
        for i in 1..steps+1 {
            let mut back: F32 = clip*cast<F32>(i)/cast<F32>(steps);
            if !ak_akari_crossing(v,pixels,ak_geo_add(a,ak_geo_scale(d,back))) { front = back; continue; }
            for j in 0..4 {
                let mid: F32 = (front+back)*0.5;
                if ak_akari_crossing(v,pixels,ak_geo_add(a,ak_geo_scale(d,mid))) { back = mid; }
                else { front = mid; }
            }
            let uv: AkVec3 = ak_geo_add(a,ak_geo_scale(d,back));
            let id: USize = cast<USize>(floor(uv.y*fh))*v.w+cast<USize>(floor(uv.x*fw));
            let tap: AkAkariPixel = pixels[id];
            let hit: AkVec3 = ak_akari_point(v,id,tap.z);
            let delta: AkVec3 = ak_geo_subtract(hit,origin);
            let travel: F32 = ak_geo_dot(delta,ray);
            let error: F32 = ak_geo_length(ak_geo_subtract(delta,ak_geo_scale(ray,travel)));
            let tol: F32 = ak_geo_min_scalar(v.post.akari[6],ak_geo_max_scalar(1.515*width*tap.z,2.0*bias));
            if travel <= bias || travel > radius || error >= tol || ak_geo_dot(tap.normal,ray) >= -0.001 ||
                ak_geo_dot(center.n,ak_geo_subtract(hit,center.p)) <= 0.0 { return miss; }
            let x: F32 = uv.x*cast<F32>(v.width)-0.5;
            let y: F32 = uv.y*cast<F32>(v.height)-0.5;
            let mut result: AkAkariHit = miss;
            for k in 0..4 {
                let sx: F32 = floor(x)+cast<F32>(k%2);
                let sy: F32 = floor(y)+cast<F32>(k/2);
                if sx < 0.0 || sy < 0.0 || sx >= cast<F32>(v.width) || sy >= cast<F32>(v.height) { continue; }
                let index: USize = cast<USize>(sy)*v.width+cast<USize>(sx);
                let w: F32 = ak_akari_weight(v,hit,tap.normal,guides[index],1.0)/(1.0+sqrt((x-sx)*(x-sx)+(y-sy)*(y-sy)));
                if w > result.weight { result = AkAkariHit(index,w); }
            }
            if result.weight < 0.01 { return miss; }
            *distance = ak_geo_length(ak_geo_subtract(hit,center.p));
            let edge: F32 = ak_geo_min_scalar(ak_geo_min_scalar(uv.x,1.0-uv.x)*fw,ak_geo_min_scalar(uv.y,1.0-uv.y)*fh);
            let certainty: F32 = 1.0-ak_sky_fade(0.25*tol,tol,error);
            let mut confidence: F32 = exp(log(ak_geo_max_scalar(0.000001,certainty))*1.52)*ak_sky_fade(1.0,8.0,edge)*ak_math_saturate(result.weight*3.0);
            if result.weight < 0.35 && confidence > 0.001 {
                let up: AkVec3 = ak_geo_rotate(v.camera.view,AkVec3(0.0,1.0,0.0));
                let cosine: F32 = ak_math_saturate(ak_geo_dot(center.n,ray));
                let r: F32 = ak_math_clamp(width*tap.z/ak_geo_max_scalar(*distance,0.001),0.0625,2.0);
                let projected: F32 = r*r/(1.0+r*r);
                let result_: AkVec3 = ak_akari_infer(net,array<Array<F32,13>>(cosine,ak_math_saturate(-ak_geo_dot(tap.normal,ray)),
                    ak_geo_dot(center.n,tap.normal),ak_geo_dot(center.n,up),ak_geo_dot(up,ray),ak_geo_dot(up,tap.normal),
                    r,log2(r),0.025,0.056,2.0,projected,sqrt(1.0-cosine*cosine)));
                confidence = confidence*(0.5+0.5*ak_math_saturate(result_.y*result_.y/projected));
            }
            result.weight = confidence;
            return result;
        }
        return miss;
    }

    fn ak_akari_transfer(i: USize, v: AkAkariView, pixels: &Buffer<AkAkariPixel>, guides: &Buffer<AkAkariGuide>,
        volume: &AkAkariVolume, disc: &AkAkariNet) -> AkAkariTrace guarantees(ThreadSafe) {
        let center: AkAkariGuide = guides[i];
        let mut result: AkAkariTrace = zero<AkAkariTrace>();
        result.vis = ak_akari_grey(1.0);
        result.cache.open = 1.0;
        if center.p.z <= 0.0 { return result; }
        let p: AkPost = v.post;
        result.vis = ak_akari_gtao(i,v,center,pixels);
        if volume.size != 0 {
            let q: AkQuat = ak_akari_inverse(v.camera.view);
            let delta: AkVec3 = ak_world_relative(v.camera.position,volume.anchor,1024.0);
            let mut cache: AkAkariCache = ak_akari_cache(volume,ak_geo_add(ak_geo_rotate(q,center.p),delta),ak_geo_rotate(q,center.n));
            cache.open = ak_math_saturate(1.0-p.akari[15]*(1.0-cache.open)*cache.weight);
            result.vis.y = ak_geo_min_scalar(result.vis.y,cache.open);
            result.vis.z = ak_math_lerp(result.vis.z,ak_geo_min_scalar(result.vis.z,cache.sky),cache.weight);
            result.cache = cache;
        }
        if p.values[10] == 0.0 && p.akari[7] < 5.0 { return result; }
        let count: USize = ak_akari_rays(p);
        let seed: F32 = 0.06711056*cast<F32>(i%v.width)+0.00583715*cast<F32>(i/v.width);
        let h: F32 = (seed-floor(seed))*52.9829189;
        let angle: F32 = (h-floor(h)+v.phase/8.0)*6.28318530718;
        let radii: AkVec3 = ak_geo_min(ak_akari_grey(p.values[12]),AkVec3(p.akari[10],p.akari[11],ak_geo_max_scalar(p.values[9]*2.0,p.akari[11])));
        let cavity: F32 = log(ak_geo_max_scalar(0.000001,1.0-result.vis.x));
        let gains: AkVec3 = AkVec3(p.akari[16]*(0.5+0.5*exp(cavity*3.49)),p.akari[17]*(0.25+0.75*exp(cavity*2.66)),p.akari[18]);
        let mut active: AkVec3 = zero<AkVec3>();
        if gains.x >= 0.0001 { active.x = 1.0; }
        if gains.y >= 0.0001 { active.y = 1.0; }
        if gains.z >= 0.0001 { active.z = 1.0; }
        let radius: F32 = ak_akari_peak(ak_akari_rgb(radii,active));
        for k in 0..count {
            let dir: AkVec3 = ak_akari_direction(center.n,k,count,angle);
            let mut distance: F32 = 0.0;
            let hit: AkAkariHit = ak_akari_trace_ray(v,pixels,guides,center,dir,radius,disc,&mut distance);
            if hit.weight <= 0.0001 || hit.id == i { continue; }
            let fraction: AkVec3 = AkVec3(distance/radii.x,distance/radii.y,distance/radii.z);
            let fade: AkVec3 = ak_geo_max(zero<AkVec3>(),ak_geo_subtract(ak_akari_grey(1.0),ak_akari_rgb(fraction,fraction)));
            let falloff: AkVec3 = ak_akari_rgb(fade,fade);
            let w: F32 = hit.weight*ak_akari_peak(ak_akari_rgb(falloff,active))/cast<F32>(count);
            if w <= 0.000001 { continue; }
            let donor: AkVec3 = guides[hit.id].source;
            let color: AkVec3 = ak_geo_scale(donor,1.0/(1.0+ak_akari_luma(donor)/(p.akari[5]*2.0)));
            let layers: AkVec3 = ak_akari_rgb(falloff,gains);
            let saturation: F32 = ak_geo_dot(layers,AkVec3(1.52,1.91,1.52))*p.akari[12];
            let grey: F32 = ak_akari_luma(color)*(layers.x+layers.y+layers.z-saturation);
            let light: AkVec3 = ak_geo_max(zero<AkVec3>(),ak_geo_add(ak_akari_grey(grey),ak_geo_scale(color,saturation)));
            result.first = ak_geo_add(result.first,ak_geo_scale(light,hit.weight/cast<F32>(count)));
            result.hits[k] = AkAkariHit(hit.id,w);
            result.coverage = result.coverage+w;
        }
        return result;
    }

    fn ak_akari_spatial(i: USize, v: AkAkariView, guides: &Buffer<AkAkariGuide>, input: &Buffer<AkAkariSignal>,
        step: USize) -> AkAkariSignal guarantees(ThreadSafe) {
        let c: AkAkariGuide = guides[i];
        if c.p.z <= 0.0 { return AkAkariSignal(zero<AkVec3>(),1.0,1.0,1.0); }
        let mut sum: F32 = 0.0;
        let mut light: AkVec3 = zero<AkVec3>();
        let mut ao: F32 = 0.0;
        let mut diffuse: F32 = 0.0;
        let mut sky: F32 = 0.0;
        for k in 0..9 {
            let x: USize = i%v.width+(k%3)*step;
            let y: USize = i/v.width+(k/3)*step;
            if x < step || y < step || x >= v.width+step || y >= v.height+step { continue; }
            let j: USize = (y-step)*v.width+x-step;
            let mut weight: F32 = ak_akari_weight(v,c.p,c.n,guides[j],cast<F32>(step));
            if k%3 == 1 { weight = weight*2.0; }
            if k/3 == 1 { weight = weight*2.0; }
            light = ak_geo_add(light,ak_geo_scale(input[j].light,weight));
            ao = ao+weight*input[j].ao;
            diffuse = diffuse+weight*input[j].diffuse;
            sky = sky+weight*input[j].sky;
            sum = sum+weight;
        }
        if sum <= 0.00001 { return input[i]; }
        return AkAkariSignal(ak_geo_scale(light,1.0/sum),ao/sum,diffuse/sum,sky/sum);
    }

    fn ak_akari_bilinear(x: F32, y: F32, k: USize) -> F32 {
        let mut a: F32 = x-floor(x);
        let mut b: F32 = y-floor(y);
        if k%2 == 0 { a = 1.0-a; }
        if k < 2 { b = 1.0-b; }
        return a*b;
    }

    fn ak_akari_neighbor(v: AkAkariView, x: F32, y: F32, k: USize) -> USize {
        let a: F32 = floor(x)+cast<F32>(k%2);
        let b: F32 = floor(y)+cast<F32>(k/2);
        if a < 0.0 || b < 0.0 || a >= cast<F32>(v.width) || b >= cast<F32>(v.height) { return v.width*v.height; }
        return cast<USize>(b)*v.width+cast<USize>(a);
    }

    fn ak_akari_temporal(i: USize, v: AkAkariView, guides: &Buffer<AkAkariGuide>, filtered: &Buffer<AkAkariSignal>,
        state: &AkAkariScreen) -> AkAkariSignal {
        let c: AkAkariGuide = guides[i];
        let current: AkAkariSignal = filtered[i];
        if c.p.z <= 0.0 || c.key == 0 || cast<USize>(c.key) > len(&state.history.motion) { return current; }
        let motion: AkAkariMotion = state.history.motion[cast<USize>(c.key)-1];
        if !motion.valid { return current; }
        let prev: AkVec3 = ak_geo_add(ak_geo_rotate(motion.q,c.p),motion.offset);
        if prev.z <= v.camera.near || prev.z >= v.camera.far { return current; }
        let normal: AkVec3 = ak_geo_rotate(motion.q,c.n);
        let shift: AkVec3 = ak_geo_subtract(ak_akari_project(v,prev),ak_akari_project(v,c.p));
        let dx: F32 = shift.x*cast<F32>(v.width);
        let dy: F32 = shift.y*cast<F32>(v.height);
        let x: F32 = cast<F32>(i%v.width)+dx;
        let y: F32 = cast<F32>(i/v.width)+dy;
        let mut light: AkVec3 = zero<AkVec3>();
        let mut ao: F32 = 0.0;
        let mut weight: F32 = 0.0;
        for k in 0..4 {
            let j: USize = ak_akari_neighbor(v,x,y,k);
            if j >= len(&state.previous) { continue; }
            let old: AkAkariGuide = state.previous[j];
            if old.key != c.key || old.p.z <= 0.0 { continue; }
            let d: F32 = abs(old.p.z-prev.z)/prev.z;
            let cosine: F32 = ak_math_saturate(ak_geo_dot(normal,old.n));
            let c4: F32 = cosine*cosine*cosine*cosine;
            let c8: F32 = c4*c4;
            let w: F32 = ak_akari_bilinear(x,y,k)*c8*c8*c8*(1.0-ak_sky_fade(0.02,0.04,d));
            light = ak_geo_add(light,ak_geo_scale(state.resolved[j].light,w));
            ao = ao+w*state.resolved[j].ao;
            weight = weight+w;
        }
        if weight <= 0.00001 { return current; }
        let mut lo: AkAkariSignal = current;
        let mut hi: AkAkariSignal = current;
        for k in 0..9 {
            let a: USize = i%v.width+k%3;
            let b: USize = i/v.width+k/3;
            if a == 0 || b == 0 || a > v.width || b > v.height { continue; }
            let j: USize = (b-1)*v.width+a-1;
            if ak_akari_weight(v,c.p,c.n,guides[j],1.0) <= 0.1 { continue; }
            lo.light = ak_geo_min(lo.light,filtered[j].light); hi.light = ak_geo_max(hi.light,filtered[j].light);
            lo.ao = ak_geo_min_scalar(lo.ao,filtered[j].ao); hi.ao = ak_geo_max_scalar(hi.ao,filtered[j].ao);
        }
        let mut margin: AkVec3 = ak_geo_scale(ak_geo_subtract(hi.light,lo.light),0.245);
        let mut range: F32 = (hi.ao-lo.ao)*0.245;
        if v.post.akari[0] < 2.0 {
            let inv: F32 = 1.0/sqrt(cast<F32>(ak_akari_rays(v.post)));
            margin = ak_geo_add(margin,ak_geo_scale(ak_geo_add(ak_geo_max(current.light,ak_geo_scale(hi.light,0.5)),ak_akari_grey(0.02)),inv));
            range = range+inv*sqrt(ak_math_saturate(current.ao*(1.0-current.ao)));
        }
        light = ak_geo_max(ak_geo_subtract(lo.light,margin),ak_geo_min(ak_geo_add(hi.light,margin),ak_geo_scale(light,1.0/weight)));
        ao = ak_math_clamp(ao/weight,lo.ao-range,hi.ao+range);
        let delta: AkVec3 = ak_geo_subtract(current.light,light);
        let change: F32 = ak_akari_peak(AkVec3(abs(delta.x),abs(delta.y),abs(delta.z)))/ak_geo_max_scalar(ak_akari_peak(current.light),0.05);
        let reactive: F32 = ak_geo_max_scalar(ak_sky_fade(0.15,0.65,change),ak_sky_fade(0.05,0.35,abs(current.ao-ao)));
        let move_: F32 = ak_math_saturate(sqrt(dx*dx+dy*dy)/3.0);
        let blend: F32 = ak_math_saturate(weight)*ak_geo_min_scalar(v.post.akari[1],1.0-ak_geo_max_scalar(0.04+0.11*move_,0.35*reactive));
        return AkAkariSignal(ak_akari_mix(current.light,light,blend),ak_math_lerp(current.ao,ao,blend),current.diffuse,current.sky);
    }

    record AkAkariField repr(C) {
        views: Buffer<AkAkariGuide>; traces: Buffer<AkAkariTrace>; second: Buffer<AkVec3>; raw: Buffer<AkAkariSignal>;
    }

    fn ak_akari_compose(i: USize, v: AkAkariView, pixel: AkAkariPixel, field: &AkAkariField,
        resolved: &Buffer<AkAkariSignal>, source: AkVec3, ambient: AkVec3) -> AkVec3 {
        let p: AkPost = v.post;
        let mode: USize = cast<USize>(p.akari[7]);
        if mode == 1 { return source; }
        let u: F32 = (cast<F32>(i%v.w)+0.5)*cast<F32>(v.width)/cast<F32>(v.w);
        let t: F32 = (cast<F32>(i/v.w)+0.5)*cast<F32>(v.height)/cast<F32>(v.h);
        let x: F32 = u-0.5;
        let y: F32 = t-0.5;
        let point: AkVec3 = ak_akari_point(v,i,pixel.z);
        let n: AkVec3 = pixel.normal;
        if mode == 13 { return ak_geo_add(ak_akari_grey(0.5),ak_geo_scale(ak_geo_rotate(ak_akari_inverse(v.camera.view),n),0.5)); }
        if mode == 14 { return pixel.rho; }
        let mut light: AkVec3 = zero<AkVec3>();
        let mut vis: AkVec3 = zero<AkVec3>();
        let mut debug: AkVec3 = zero<AkVec3>();
        let mut cache: AkAkariCache = zero<AkAkariCache>();
        let mut ao: F32 = 0.0;
        let mut weight: F32 = 0.0;
        let mut coverage: F32 = 0.0;
        for k in 0..4 {
            let j: USize = ak_akari_neighbor(v,x,y,k);
            if j >= len(&field.views) { continue; }
            let w: F32 = ak_akari_bilinear(x,y,k)*ak_akari_weight(v,point,n,field.views[j],1.0);
            if w <= 0.000001 { continue; }
            let trace: &AkAkariTrace = &field.traces[j];
            light = ak_geo_add(light,ak_geo_scale(resolved[j].light,w));
            vis.y = vis.y+resolved[j].diffuse*w;
            vis.z = vis.z+resolved[j].sky*w;
            ao = ao+w*resolved[j].ao;
            coverage = coverage+w*trace.coverage;
            cache.light = ak_geo_add(cache.light,ak_geo_scale(trace.cache.light,w));
            cache.open = cache.open+w*trace.cache.open;
            if mode == 5 { debug = ak_geo_add(debug,ak_geo_scale(trace.first,w)); }
            if mode == 6 { debug = ak_geo_add(debug,ak_geo_scale(field.second[j],w)); }
            if mode == 7 {
                let higher: AkVec3 = ak_geo_subtract(ak_geo_subtract(field.raw[j].light,trace.first),ak_geo_scale(field.second[j],p.akari[2]));
                debug = ak_geo_add(debug,ak_geo_scale(ak_geo_max(higher,zero<AkVec3>()),w));
            }
            if mode == 16 { debug = ak_geo_add(debug,ak_geo_scale(field.views[j].source,w)); }
            weight = weight+w;
        }
        if weight <= 0.00001 {
            if mode == 0 { return source; }
            if mode >= 2 && mode <= 4 { return ak_akari_grey(1.0); }
            return zero<AkVec3>();
        }
        let inv: F32 = 1.0/weight;
        vis = ak_geo_scale(vis,inv);
        coverage = coverage*inv;
        let edge: F32 = ak_sky_fade(0.001,0.1,weight);
        let contact: F32 = ak_math_lerp(1.0,ak_math_saturate(ao*inv),edge);
        let multiple: AkVec3 = ak_geo_scale(ak_geo_min(pixel.rho,ak_akari_grey(0.9)),0.83*contact);
        let loss: AkVec3 = ak_geo_scale(ak_akari_rgb(pixel.ambient,ak_geo_subtract(ak_akari_grey(1.0),multiple)),1.0-contact);
        let fallback: AkVec3 = ak_geo_scale(cache.light,inv*(1.0-coverage));
        let incoming: AkVec3 = ak_geo_add(ak_geo_scale(light,inv),fallback);
        let sky: AkVec3 = ak_geo_scale(ambient,p.akari[4]*vis.z*ak_math_saturate(1.0-ak_akari_luma(source))*cache.open*inv);
        let sum: AkVec3 = ak_geo_add(incoming,ak_geo_scale(sky,1.0-0.57*ak_math_saturate(ak_akari_luma(incoming))));
        let gate: F32 = ak_math_lerp(0.32,1.0,contact)*ak_math_lerp(0.38,1.0,vis.y);
        let indirect: AkVec3 = ak_geo_scale(ak_akari_rgb(sum,pixel.rho),p.values[10]*gate*edge);
        let result: AkVec3 = ak_geo_scale(indirect,1.0/(1.0+ak_akari_luma(indirect)/p.akari[5]));
        if mode == 2 { return ak_akari_grey(contact); }
        if mode == 3 { return ak_akari_grey(vis.y); }
        if mode == 4 { return ak_akari_grey(vis.z); }
        if mode == 8 { debug = ak_geo_scale(fallback,weight); }
        if mode == 9 { debug = ak_geo_scale(sky,weight); }
        if mode == 10 { debug = ak_geo_scale(result,weight); }
        if mode == 15 { return ak_akari_grey(coverage); }
        if mode != 0 { return ak_geo_scale(debug,inv*exp(p.akari[19]*0.69314718)); }
        return ak_geo_max(zero<AkVec3>(),ak_geo_add(ak_geo_subtract(source,loss),result));
    }

    fn ak_akari_bounce(i: USize, field: &AkAkariField, third: Bool) -> AkVec3 {
        let mut sum: AkVec3 = zero<AkVec3>();
        for k in 0..10 {
            let hit: AkAkariHit = field.traces[i].hits[k];
            if hit.weight <= 0.0 { continue; }
            let mut input: AkVec3 = field.traces[hit.id].first;
            if third { input = field.second[hit.id]; }
            let rho: AkVec3 = ak_geo_min(field.views[hit.id].rho,ak_akari_grey(0.9));
            sum = ak_geo_add(sum,ak_geo_scale(ak_akari_rgb(input,rho),hit.weight));
        }
        return sum;
    }

    fn ak_akari_pixel(i: USize, v: AkAkariView, pixels: &Buffer<AkAkariPixel>, field: &AkAkariField,
        resolved: &Buffer<AkAkariSignal>, hdr: &Buffer<AkVec3>, ambient: AkVec3) -> AkVec3 guarantees(ThreadSafe) {
        if pixels[i].z <= 0.0 || pixels[i].z > 400.0 {
            if v.post.akari[7] > 1.0 { return zero<AkVec3>(); }
            return hdr[i];
        }
        return ak_akari_compose(i,v,pixels[i],field,resolved,hdr[i],ambient);
    }

    fn ak_akari_render(state: &mut AkAkariScreen, hdr: &mut Buffer<AkVec3>, world: &AkWorld, camera: AkRasterCamera,
        w: USize, h: USize, ambient: AkVec3, workers: &AkFrameWorkers) -> Unit {
        let p: AkPost = world.post;
        let valid: Bool = ak_akari_begin(&mut state.history,camera,w,h,p);
        ak_akari_motion(&mut state.history,world,camera,valid);
        let stride: USize = ak_akari_stride(w,h);
        let mut phase: F32 = 0.0;
        if p.akari[0] < 2.0 && p.akari[1] > 0.0 { phase = cast<F32>(state.history.frame%8); }
        let v: AkAkariView = AkAkariView(w,h,(w+stride-1)/stride,(h+stride-1)/stride,camera,p,phase);
        let count: USize = v.width*v.height;
        let mut field: AkAkariField = zero<AkAkariField>();
        resize(&mut field.views,count);
        for i in 0..count {
            let j: USize = ak_akari_anchor(v,i);
            let surface: AkAkariPixel = state.pixels[j];
            if surface.z <= 0.0 || surface.z > 400.0 { continue; }
            field.views[i] = AkAkariGuide(ak_akari_point(v,j,surface.z),surface.normal,surface.rho,hdr[j],surface.key);
        }
        let disc: AkAkariNet = ak_akari_disc_net();
        let threaded: Bool = len(&workers.pool) != 0 && count >= workers.grain;
        if threaded {
            field.traces = parallel_map(&workers.pool[0],0,count,workers.grain,ak_akari_transfer,
                v,&state.pixels,&field.views,&state.volume,&disc);
        } else {
            resize(&mut field.traces,count);
            for i in 0..count { field.traces[i] = ak_akari_transfer(i,v,&state.pixels,&field.views,&state.volume,&disc); }
        }
        if p.values[10] > 0.0 || p.akari[7] >= 5.0 {
            let probes: Buffer<AkAkariProbe> = ak_akari_capture(v,&*state,&field,valid);
            state.atlas = move probes;
            for i in 0..count { ak_akari_gather(v,&state.atlas,field.views[i],&mut field.traces[i]); }
        }
        resize(&mut field.second,count);
        resize(&mut field.raw,count);
        let multi: Bool = p.akari[2] > 0.0 && (p.values[10] > 0.0 || p.akari[7] >= 5.0);
        if multi {
            for i in 0..count {
                let b: AkVec3 = ak_akari_bounce(i,&field,false);
                field.second[i] = b;
            }
        }
        let net: AkAkariNet = ak_akari_screen_net();
        for i in 0..count {
            let a: AkVec3 = field.traces[i].first;
            let mut sum: AkVec3 = a;
            if multi && field.traces[i].coverage > 0.0 {
                let b: AkVec3 = field.second[i];
                let c: AkVec3 = ak_akari_bounce(i,&field,true);
                let tail: AkVec3 = ak_akari_tail(&net,a,b,c,ak_geo_min(field.views[i].rho,ak_akari_grey(0.9)),false);
                sum = ak_geo_add(a,ak_geo_scale(ak_geo_add(ak_geo_add(b,c),tail),p.akari[2]));
            }
            let vis: AkVec3 = field.traces[i].vis;
            field.raw[i] = AkAkariSignal(sum,vis.x,vis.y,vis.z);
        }
        let mut filtered: Buffer<AkAkariSignal> = zero<Buffer<AkAkariSignal>>();
        if threaded {
            let temp: Buffer<AkAkariSignal> = parallel_map(&workers.pool[0],0,count,workers.grain,ak_akari_spatial,
                v,&field.views,&field.raw,USize(1));
            filtered = parallel_map(&workers.pool[0],0,count,workers.grain,ak_akari_spatial,v,&field.views,&temp,USize(2));
        } else {
            let mut temp: Buffer<AkAkariSignal> = buffer<AkAkariSignal>(count);
            resize(&mut filtered,count);
            for i in 0..count { temp[i] = ak_akari_spatial(i,v,&field.views,&field.raw,1); }
            for i in 0..count { filtered[i] = ak_akari_spatial(i,v,&field.views,&temp,2); }
        }
        if valid {
            let mut result: Buffer<AkAkariSignal> = buffer<AkAkariSignal>(count);
            for i in 0..count { result[i] = ak_akari_temporal(i,v,&field.views,&filtered,&*state); }
            state.resolved = move result;
        } else { state.resolved = move filtered; }
        if p.akari[7] == 11.0 || p.akari[7] == 12.0 || p.akari[7] == 17.0 {
            let ev: F32 = exp(p.akari[19]*0.69314718);
            for i in 0..w*h {
                let x: USize = (2*(i%w)+1)*32/w;
                let y: USize = (2*(i/w)+1)*27/h;
                let probe: AkAkariProbe = state.atlas[x+64*y];
                hdr[i] = ak_geo_scale(probe.color,ev*probe.weight);
                if p.akari[7] == 12.0 { hdr[i] = ak_akari_grey(probe.visibility*probe.weight); }
                if p.akari[7] == 17.0 && !probe.captured { hdr[i] = zero<AkVec3>(); }
            }
        } else if threaded {
            let output: Buffer<AkVec3> = parallel_map(&workers.pool[0],0,w*h,workers.grain,ak_akari_pixel,
                v,&state.pixels,&field,&state.resolved,&*hdr,ambient);
            *hdr = move output;
        } else {
            for i in 0..w*h { hdr[i] = ak_akari_pixel(i,v,&state.pixels,&field,&state.resolved,&*hdr,ambient); }
        }
        resize(&mut state.previous,count);
        for i in 0..count { state.previous[i] = field.views[i]; }
        ak_akari_end(&mut state.history);
    }
}
