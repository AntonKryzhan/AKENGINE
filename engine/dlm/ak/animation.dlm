module ak.animation
import ak.transform

native {
    record AkPlayback repr(C) { clip: U32; rate: F32; start: F32; mode: U32; }
    record AkJointLocal repr(C) { position: AkVec3; rotation: AkQuat; scale: AkVec3; }
    record AkRigNode repr(C) { parent: USize; trs: AkJointLocal; matrix: AkMat4; fixed: Bool; }
    record AkBone repr(C) { node: USize; inverse: AkMat4; bounds: AkAabb; }
    record AkSkinVertex repr(C) { joints: Array<U32,4>; weights: Array<F32,4>; }
    record AkKeyframe repr(C) { time: F32; value: AkQuat; incoming: AkQuat; outgoing: AkQuat; }
    record AkTrack repr(C) { node: USize; path: U32; interpolation: U32; keys: Buffer<AkKeyframe>; }
    record AkClip repr(C) { name: Buffer<U8>; duration: F32; tracks: Buffer<AkTrack>; }
    record AkRig repr(C) {
        nodes: Buffer<AkRigNode>; order: Buffer<USize>; bones: Buffer<AkBone>;
        weights: Buffer<AkSkinVertex>; extra: Buffer<AkSkinVertex>; clips: Buffer<AkClip>;
    }
    record AkPose repr(C) { joints: Buffer<AkMat4>; bounds: AkAabb; }

    fn ak_playback_valid(p: AkPlayback) -> Bool {
        return p.mode <= 4 && p.clip < 65536 && is_finite(p.rate) && abs(p.rate) <= 1000.0 &&
            is_finite(p.start) && abs(p.start) <= 100000000.0;
    }

    fn ak_clip_time(p: AkPlayback, duration: F32, seconds: F64) -> F32 {
        if duration <= 0.0 || !is_finite(seconds) { return 0.0; }
        let length: F64 = cast<F64>(duration);
        let mut t: F64 = seconds;
        if p.mode != 0 { t = seconds*cast<F64>(p.rate)+cast<F64>(p.start); }
        if p.mode == 2 { return ak_math_clamp(cast<F32>(t),0.0,duration); }
        if p.mode == 3 {
            t = t-floor(t/(length*2.0))*(length*2.0);
            if t > length { t = length*2.0-t; }
        } else { t = t-floor(t/length)*length; }
        return cast<F32>(t);
    }

    fn ak_anim_mix(a: AkQuat, b: AkQuat, u: F32, v: F32) -> AkQuat {
        return AkQuat(a.x*u+b.x*v,a.y*u+b.y*v,a.z*u+b.z*v,a.w*u+b.w*v);
    }

    fn ak_anim_slerp(a: AkQuat, b: AkQuat, t: F32) -> AkQuat {
        let d: F32 = a.x*b.x+a.y*b.y+a.z*b.z+a.w*b.w;
        let mut sign: F32 = 1.0;
        if d < 0.0 { sign = -1.0; }
        if abs(d) > 0.9995 { return ak_geo_quat_normalize(ak_anim_mix(a,b,1.0-t,t*sign)); }
        let mut theta: F32 = sqrt(2.0*(1.0-abs(d)));
        for i in 0..3 { theta = theta+(cos(theta)-abs(d))/sin(theta); }
        let inv: F32 = 1.0/sin(theta);
        return ak_geo_quat_normalize(ak_anim_mix(a,b,sin(theta*(1.0-t))*inv,sin(theta*t)*inv*sign));
    }

    fn ak_track_sample(track: &AkTrack, time: F32) -> AkQuat {
        let last: USize = len(&track.keys)-1;
        if time <= track.keys[0].time { return track.keys[0].value; }
        if time >= track.keys[last].time { return track.keys[last].value; }
        let mut left: USize = 0;
        let mut right: USize = last;
        while left+1 < right {
            let at: USize = (left+right)/2;
            if track.keys[at].time <= time { left = at; }
            else { right = at; }
        }
        let a: AkKeyframe = track.keys[left];
        if track.interpolation == 1 { return a.value; }
        let b: AkKeyframe = track.keys[right];
        let dt: F32 = b.time-a.time;
        let t: F32 = (time-a.time)/dt;
        if track.interpolation == 2 {
            let t2: F32 = t*t;
            let t3: F32 = t*t2;
            let curve: AkQuat = ak_anim_mix(a.value,b.value,2.0*t3-3.0*t2+1.0,3.0*t2-2.0*t3);
            let slope: AkQuat = ak_anim_mix(a.outgoing,b.incoming,t3-2.0*t2+t,t3-t2);
            let v: AkQuat = ak_anim_mix(curve,slope,1.0,dt);
            if track.path == 1 { return ak_geo_quat_normalize(v); }
            return v;
        }
        if track.path == 1 { return ak_anim_slerp(a.value,b.value,t); }
        return ak_anim_mix(a.value,b.value,1.0-t,t);
    }

    fn ak_pose_bounds(m: AkMat4, bounds: AkAabb) -> AkAabb {
        let center: AkVec3 = ak_geo_transform_point(m,ak_geo_center(bounds));
        let r: AkVec3 = ak_geo_extents(bounds);
        let extent: AkVec3 = AkVec3(abs(m.values[0])*r.x+abs(m.values[4])*r.y+abs(m.values[8])*r.z,
            abs(m.values[1])*r.x+abs(m.values[5])*r.y+abs(m.values[9])*r.z,
            abs(m.values[2])*r.x+abs(m.values[6])*r.y+abs(m.values[10])*r.z);
        return ak_geo_make_aabb_extents(center,extent);
    }

    fn ak_pose_nodes(rig: &AkRig, p: AkPlayback, seconds: F64) -> Buffer<AkMat4> {
        let count: USize = len(&rig.nodes);
        let mut locals: Buffer<AkJointLocal> = buffer<AkJointLocal>(count);
        let mut global: Buffer<AkMat4> = buffer<AkMat4>(count);
        for i in 0..count { locals[i] = rig.nodes[i].trs; }
        if p.mode != 4 && cast<USize>(p.clip) < len(&rig.clips) {
            let clip: &AkClip = &rig.clips[cast<USize>(p.clip)];
            let time: F32 = ak_clip_time(p,clip.duration,seconds);
            for i in 0..len(&clip.tracks) {
                let track: &AkTrack = &clip.tracks[i];
                let v: AkQuat = ak_track_sample(track,time);
                if track.path == 0 { locals[track.node].position = AkVec3(v.x,v.y,v.z); }
                else if track.path == 1 { locals[track.node].rotation = v; }
                else { locals[track.node].scale = AkVec3(v.x,v.y,v.z); }
            }
        }
        let basis: AkMat4 = ak_geo_mat_scale(AkVec3(1.0,1.0,-1.0));
        for row in 0..len(&rig.order) {
            let i: USize = rig.order[row];
            let node: AkRigNode = rig.nodes[i];
            let t: AkJointLocal = locals[i];
            let mut local: AkMat4 = node.matrix;
            if !node.fixed { local = ak_transform_trs(t.position,t.rotation,t.scale); }
            let mut parent: AkMat4 = basis;
            if node.parent != 0 { parent = global[node.parent-1]; }
            global[i] = ak_geo_mat_multiply(parent,local);
        }
        return move global;
    }

    fn ak_pose_sample(rig: &AkRig, p: AkPlayback, seconds: F64) -> AkPose {
        let mut pose: AkPose = zero<AkPose>();
        pose.bounds = ak_geo_empty_aabb();
        let global: Buffer<AkMat4> = ak_pose_nodes(rig,p,seconds);
        resize(&mut pose.joints,len(&rig.bones));
        for i in 0..len(&rig.bones) {
            let bone: AkBone = rig.bones[i];
            let m: AkMat4 = ak_geo_mat_multiply(global[bone.node],bone.inverse);
            pose.joints[i] = m;
            if ak_geo_valid_aabb(bone.bounds) { pose.bounds = ak_geo_union(pose.bounds,ak_pose_bounds(m,bone.bounds)); }
        }
        return move pose;
    }

    fn ak_skin_accumulate(pose: &AkPose, skin: AkSkinVertex, result: &mut AkMat4) -> Unit {
        for i in 0..4 {
            let w: F32 = skin.weights[i];
            if w <= 0.0 { continue; }
            let joint: AkMat4 = pose.joints[cast<USize>(skin.joints[i])];
            for j in 0..16 { result.values[j] = result.values[j]+joint.values[j]*w; }
        }
    }

    fn ak_skin_matrix(pose: &AkPose, rig: &AkRig, vertex: USize) -> AkMat4 {
        let mut result: AkMat4 = zero<AkMat4>();
        ak_skin_accumulate(pose,rig.weights[vertex],&mut result);
        if vertex < len(&rig.extra) { ak_skin_accumulate(pose,rig.extra[vertex],&mut result); }
        return result;
    }

    fn ak_skin_normal(m: AkMat4, n: AkVec3) -> AkVec3 {
        let a: AkVec3 = AkVec3(m.values[0],m.values[1],m.values[2]);
        let b: AkVec3 = AkVec3(m.values[4],m.values[5],m.values[6]);
        let c: AkVec3 = AkVec3(m.values[8],m.values[9],m.values[10]);
        let first: AkVec3 = ak_geo_cross(b,c);
        let mut v: AkVec3 = ak_geo_add(ak_geo_scale(first,n.x),ak_geo_add(ak_geo_scale(ak_geo_cross(c,a),n.y),
            ak_geo_scale(ak_geo_cross(a,b),n.z)));
        if ak_geo_dot(first,a) < 0.0 { v = ak_geo_scale(v,-1.0); }
        return ak_geo_normalize(v,AkVec3(0.0,1.0,0.0));
    }
}
