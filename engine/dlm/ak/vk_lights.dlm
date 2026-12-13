module ak.vk_lights
import ak.vk_instances

native {
    record AkLampRank repr(C) { index: USize; score: F32; }
    record AkLightFace repr(C) {
        eye: AkVec3; x: AkVec3; y: AkVec3; z: AkVec3;
        focus: F32; near: F32; far: F32; key: U64; cube: Bool;
    }
    record AkLightFrame repr(C) {
        sources: Buffer<USize>; first: Buffer<U32>; count: Buffer<U32>; faces: Buffer<AkLightFace>;
        visible: USize; culled: USize; shadowed: USize;
    }

    fn ak_light_limit(policy: AkGpuPolicy) -> USize {
        if policy.no_local || policy.no_shadows { return 0; }
        if policy.local_faces >= 6 && policy.local_faces <= 64 { return policy.local_faces; }
        return 32;
    }

    // The tight sphere enclosing a spherical sector moves toward the tip
    // of the cone for small outer angles. The shader uses the same bound.
    fn ak_light_visible(p: AkVec3, d: AkVec3, r: F32, cone: F32, camera: AkRasterCamera) -> Bool {
        let mut center: AkVec3 = p;
        let mut radius: F32 = r;
        if cone > 0.0 {
            let mut shift: F32 = r*cone;
            radius = r*sqrt(ak_geo_max_scalar(0.0,1.0-cone*cone));
            if cone > 0.70710678 { shift = r*0.5/cone; radius = shift; }
            center = ak_geo_add(p,ak_geo_scale(d,shift));
        }
        let x: F32 = camera.tangent_x;
        let y: F32 = camera.tangent_y;
        radius = radius+0.0001+r*0.0001;
        return center.z+radius >= camera.near && center.z-radius <= camera.far &&
            abs(center.x) <= center.z*x+radius*sqrt(1.0+x*x) && abs(center.y) <= center.z*y+radius*sqrt(1.0+y*y);
    }

    fn ak_light_rank(list: &mut Buffer<AkLampRank>, item: AkLampRank, limit: USize) -> Unit {
        let mut at: USize = len(list);
        if at == limit {
            if item.score <= list[at-1].score { return; }
            at = at-1;
        } else { push(list,item); }
        while at > 0 && list[at-1].score < item.score {
            list[at] = list[at-1];
            at = at-1;
        }
        list[at] = item;
    }

    fn ak_light_faces(frame: &mut AkLightFrame, light: AkRasterLight, index: USize, camera: AkRasterCamera) -> Unit {
        let r: F32 = light.data_.range;
        let near: F32 = ak_geo_min_scalar(r*0.02,ak_math_clamp(r*0.00025,0.005,0.08));
        let eye: AkVec3 = light.position;
        let source: AkWorldPosition = light.origin;
        let mut key: U64 = ak_sun_vec(cast<U64>(bits(r)),ak_world_cell_delta(camera.position.cell,source.cell,1024.0));
        key = ak_sun_mix(ak_sun_mix(ak_sun_mix(key,bits(source.x)),bits(source.y)),bits(source.z));
        frame.first[index] = cast<U32>(len(&frame.faces)+1);
        frame.shadowed = frame.shadowed+1;
        if frame.count[index] == 1 {
            let d: AkVec3 = ak_geo_normalize(light.forward,AkVec3(0.0,0.0,1.0));
            let mut up: AkVec3 = AkVec3(0.0,1.0,0.0);
            if abs(d.y) > 0.97 { up = AkVec3(0.0,0.0,1.0); }
            let right: AkVec3 = ak_geo_normalize(ak_geo_cross(up,d),AkVec3(1.0,0.0,0.0));
            let a: F32 = ak_math_clamp(light.data_.outer,0.25,82.0)*0.0174532925199433;
            let focus: F32 = 0.96875*cos(a)/sin(a);
            key = ak_sun_mix(ak_sun_vec(key,d),cast<U64>(bits(focus)));
            push(&mut frame.faces,AkLightFace(eye,right,ak_geo_cross(d,right),d,focus,near,r,key,false));
            return;
        }
        // Six world-aligned projections with four guard texels per edge.
        let basis: Array<AkVec3,3> = array<Array<AkVec3,3>>(AkVec3(1.0,0.0,0.0),AkVec3(0.0,1.0,0.0),AkVec3(0.0,0.0,1.0));
        for f in 0..6 {
            let mut sign: F32 = 1.0;
            if f >= 3 { sign = -1.0; }
            push(&mut frame.faces,AkLightFace(eye,basis[(f+1)%3],ak_geo_scale(basis[(f+2)%3],sign),
                ak_geo_scale(basis[f%3],sign),0.96875,near,r,ak_sun_mix(key,cast<U64>(f+1)),true));
        }
    }

    fn ak_light_select(frame: &mut AkLightFrame, lights: &Buffer<AkRasterLight>, camera: AkRasterCamera, policy: AkGpuPolicy) -> Unit {
        let mut spots: Buffer<AkLampRank> = buffer<AkLampRank>(0);
        let mut cubes: Buffer<AkLampRank> = buffer<AkLampRank>(0);
        let mut remaining: USize = ak_light_limit(policy);
        for i in 0..len(lights) {
            let light: AkRasterLight = lights[i];
            let l: AkEntityLight = light.data_;
            if l.kind != 0 {
                let mut cone: F32 = -1.0;
                if l.kind == 2 { cone = cos(ak_math_clamp(l.outer,0.0,179.0)*0.0174532925199433); }
                let p: AkVec3 = ak_geo_rotate(camera.view,light.position);
                let d: AkVec3 = ak_geo_rotate(camera.view,light.forward);
                let visible: Bool = ak_light_visible(p,d,l.range,cone,camera);
                if l.range <= 0.0 || !is_finite(l.range) || !ak_geo_vec_finite(p) || (!policy.no_grid && !visible && (policy.rays & 2) == 0) {
                    frame.culled = frame.culled+1;
                    continue;
                }
                frame.visible = frame.visible+1;
                if remaining > 0 && visible {
                    let energy: F32 = l.intensity*ak_geo_dot(l.color,AkVec3(0.2126,0.7152,0.0722));
                    let score: F32 = energy/(1.0+ak_geo_length_squared(p)/(l.range*l.range));
                    let rank: AkLampRank = AkLampRank(len(&frame.sources),score);
                    if score > 0.0 {
                        if l.kind == 2 && l.outer <= 82.0 { ak_light_rank(&mut spots,rank,remaining); }
                        else { ak_light_rank(&mut cubes,rank,remaining/6); }
                    }
                }
            }
            push(&mut frame.sources,i);
        }
        resize(&mut frame.first,len(&frame.sources));
        resize(&mut frame.count,len(&frame.sources));
        let mut a: USize = 0;
        let mut b: USize = 0;
        while remaining != 0 {
            let cube: Bool = b < len(&cubes) && remaining >= 6;
            if cube && (a == len(&spots) || cubes[b].score > spots[a].score) {
                frame.count[cubes[b].index] = 6;
                b = b+1; remaining = remaining-6;
            } else if a < len(&spots) {
                frame.count[spots[a].index] = 1;
                a = a+1; remaining = remaining-1;
            } else { break; }
        }
        // Scores determine admission, never face ordering or shading order.
        for i in 0..len(&frame.sources) {
            let source: USize = frame.sources[i];
            if frame.count[i] != 0 { ak_light_faces(frame,lights[source],i,camera); }
        }
    }

    fn ak_light_row(words: &mut Buffer<U32>, v: AkVec3, w: F32) -> Unit {
        push(words,bits(v.x)); push(words,bits(v.y)); push(words,bits(v.z)); push(words,bits(w));
    }

    fn ak_light_packet(gpu: &mut AkGpuPacket, frame: &AkLightFrame, policy: AkGpuPolicy, view: AkQuat) -> Unit {
        gpu.words[6328] = cast<U32>(len(&gpu.words));
        if frame.visible != 0 && !policy.no_grid {
            let mut groups: USize = (len(&frame.sources)+31)/32;
            if groups > 128 { groups = 128; }
            gpu.words[6330] = cast<U32>(groups);
        }
        gpu.words[6331] = ak_shadow_rows(policy);
        if policy.forward_plus { gpu.words[6336] = 1; }
        // Receivers are in view space. The depth pass uses unrotated
        // camera-relative coordinates so Film jitter never enters the atlas.
        for i in 0..len(&frame.faces) {
            let f: AkLightFace = frame.faces[i];
            let scale: F32 = f.far/(f.far-f.near);
            ak_light_row(&mut gpu.words,ak_geo_rotate(view,f.x),f.focus);
            ak_light_row(&mut gpu.words,ak_geo_rotate(view,f.y),-f.near*scale);
            ak_light_row(&mut gpu.words,ak_geo_rotate(view,f.z),scale);
            ak_light_row(&mut gpu.words,ak_geo_rotate(view,f.eye),f.far);
        }
        gpu.words[6337] = cast<U32>(len(&gpu.words));
        for i in 0..len(&frame.faces) {
            let f: AkLightFace = frame.faces[i];
            let scale: F32 = f.far/(f.far-f.near);
            ak_light_row(&mut gpu.words,f.x,f.focus);
            ak_light_row(&mut gpu.words,f.y,-f.near*scale);
            ak_light_row(&mut gpu.words,f.z,scale);
            ak_light_row(&mut gpu.words,f.eye,f.far);
        }
    }

    fn ak_shadow_rows(p: AkGpuPolicy) -> U32 {
        if p.shadow_pages >= 64 && p.shadow_pages <= 256 { return cast<U32>((p.shadow_pages+15)/16)*128; }
        return 2048;
    }
}
