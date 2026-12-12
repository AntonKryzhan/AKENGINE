module ak.animation
import ak.motion

native {
    record AkMorphSlot repr(C) { index: U32; value: F32; }
    record AkMorphEdit repr(C) { selected: U32; slots: Array<AkMorphSlot,8>; }
    record AkMorphTarget repr(C) { initial: F32; extent: AkVec3; }
    record AkMorphVertex repr(C) { start: USize; count: USize; }
    record AkMorphDelta repr(C) { index: U32; position: AkVec3; normal: AkVec3; }
    record AkMorphData repr(C) { targets: Buffer<AkMorphTarget>; vertices: Buffer<AkMorphVertex>; deltas: Buffer<AkMorphDelta>; }
    record AkPlayback repr(C) { clip: U32; rate: F32; start: F32; mode: U32; motion: AkMotion; ik: AkLimb; morph: AkMorphEdit; }
    record AkJointLocal repr(C) { position: AkVec3; rotation: AkQuat; scale: AkVec3; }
    record AkRigNode repr(C) { parent: USize; trs: AkJointLocal; matrix: AkMat4; fixed: Bool; morph: USize; shapes: USize; }
    record AkBone repr(C) { node: USize; inverse: AkMat4; bounds: AkAabb; }
    record AkSkinVertex repr(C) { joints: Array<U32,4>; weights: Array<F32,4>; }
    record AkKeyframe repr(C) { time: F32; value: AkQuat; incoming: AkQuat; outgoing: AkQuat; }
    record AkTrack repr(C) { node: USize; path: U32; interpolation: U32; keys: Buffer<AkKeyframe>; }
    record AkClip repr(C) { name: Buffer<U8>; duration: F32; tracks: Buffer<AkTrack>; }
    record AkRig repr(C) {
        nodes: Buffer<AkRigNode>; order: Buffer<USize>; bones: Buffer<AkBone>;
        weights: Buffer<AkSkinVertex>; extra: Buffer<AkSkinVertex>; clips: Buffer<AkClip>; morph: AkMorphData;
    }
    record AkPose repr(C) { joints: Buffer<AkMat4>; bounds: AkAabb; weights: Buffer<F32>; }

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

    record AkPoseMix repr(C) {
        count: USize; clips: Array<USize,5>; times: Array<F32,5>; weights: Array<F32,5>;
    }

    fn ak_pose_mix(rig: &AkRig, p: AkPlayback, seconds: F64) -> AkPoseMix {
        let mut result: AkPoseMix = zero<AkPoseMix>();
        if p.mode == 4 { return result; }
        if p.motion.driver == 0 {
            let at: USize = cast<USize>(p.clip);
            if at < len(&rig.clips) {
                result.clips[0] = at;
                result.weights[0] = 1.0;
                result.times[0] = ak_clip_time(p,rig.clips[at].duration,seconds);
                result.count = 1;
            }
            return result;
        }
        let m: AkMotion = p.motion;
        let weights: Array<F32,5> = ak_motion_weights(m);
        let reference: USize = cast<USize>(m.clips[1]);
        for i in 0..5 {
            let clip: USize = cast<USize>(m.clips[i]);
            if weights[i] <= 0.000001 || clip >= len(&rig.clips) { continue; }
            let mut play: AkPlayback = p;
            let duration: F32 = rig.clips[clip].duration;
            let mut time: F64 = seconds;
            if m.driver == 2 && m.clock > 0.0 { time = m.clock; }
            if i >= 3 && m.driver == 2 {
                time = time-m.entry[i];
                if play.mode == 0 { play.rate = 1.0; }
                play.mode = 2;
            } else if i == 2 && reference < len(&rig.clips) && rig.clips[reference].duration > 0.0 {
                time = time*cast<F64>(duration)/cast<F64>(rig.clips[reference].duration);
            }
            let at: USize = result.count;
            result.clips[at] = clip;
            result.times[at] = ak_clip_time(play,duration,time);
            result.weights[at] = weights[i];
            result.count = at+1;
        }
        return result;
    }

    fn ak_pose_local(rig: &AkRig, clip: &AkClip, time: F32, out: &mut Buffer<AkJointLocal>) -> Unit {
        for i in 0..len(&rig.nodes) { out[i] = rig.nodes[i].trs; }
        for i in 0..len(&clip.tracks) {
            let track: &AkTrack = &clip.tracks[i];
            if track.path == 3 { continue; }
            let v: AkQuat = ak_track_sample(track,time);
            if track.path == 0 { out[track.node].position = AkVec3(v.x,v.y,v.z); }
            else if track.path == 1 { out[track.node].rotation = v; }
            else { out[track.node].scale = AkVec3(v.x,v.y,v.z); }
        }
    }

    fn ak_pose_ik(rig: &AkRig, ik: AkLimb, nodes: &mut Buffer<AkMat4>) -> Unit {
        if ik.weight <= 0.0 || ik.tip == 0 || cast<USize>(ik.tip) > len(&rig.nodes) { return; }
        let tip: USize = cast<USize>(ik.tip)-1;
        if rig.nodes[tip].parent == 0 { return; }
        let middle: USize = rig.nodes[tip].parent-1;
        if rig.nodes[middle].parent == 0 { return; }
        let root: USize = rig.nodes[middle].parent-1;
        let a: AkVec3 = ak_ik_point(nodes[root]);
        let b: AkVec3 = ak_ik_point(nodes[middle]);
        let c: AkVec3 = ak_ik_point(nodes[tip]);
        let ab: AkVec3 = ak_geo_subtract(b,a);
        let bc: AkVec3 = ak_geo_subtract(c,b);
        let l: F32 = ak_geo_length(ab);
        let r: F32 = ak_geo_length(bc);
        if !is_finite(l+r) || l < 0.000001 || r < 0.000001 { return; }
        let delta: AkVec3 = ak_geo_subtract(ik.target,a);
        let axis: AkVec3 = ak_geo_normalize(delta,ak_geo_normalize(ak_geo_subtract(c,a),ak_geo_scale(ab,1.0/l)));
        let d: F32 = ak_math_clamp(ak_geo_length(delta),ak_geo_max_scalar(0.000001,abs(l-r)),l+r);
        let along: F32 = ak_math_clamp(((l-r)*(l+r)+d*d)/(2.0*d),-l,l);
        let height: F32 = sqrt(ak_geo_max_scalar(0.0,l*l-along*along));
        let pole: AkVec3 = ak_geo_subtract(ik.pole,a);
        let side: AkVec3 = ak_geo_subtract(pole,ak_geo_scale(axis,ak_geo_dot(axis,pole)));
        let current: AkVec3 = ak_geo_subtract(ab,ak_geo_scale(axis,ak_geo_dot(axis,ab)));
        let bend: AkVec3 = ak_geo_normalize(side,ak_geo_normalize(current,ak_ik_perpendicular(axis)));
        let first: AkVec3 = ak_geo_add(ak_geo_scale(axis,along),ak_geo_scale(bend,height));
        let second: AkVec3 = ak_geo_subtract(ak_geo_scale(axis,d),first);
        let q: AkQuat = ak_ik_rotation(ab,first);
        let relative: AkQuat = ak_ik_rotation(ak_geo_rotate(q,bc),second);
        let identity: AkQuat = AkQuat(0.0,0.0,0.0,1.0);
        let root_q: AkQuat = ak_anim_slerp(identity,q,ik.weight);
        let root_delta: AkMat4 = ak_ik_pivot(a,root_q);
        let pivot: AkVec3 = ak_geo_transform_point(root_delta,b);
        let middle_delta: AkMat4 = ak_geo_mat_multiply(ak_ik_pivot(pivot,ak_anim_slerp(identity,relative,ik.weight)),root_delta);
        let mut chain: Buffer<U8> = buffer<U8>(len(&rig.nodes));
        for row in 0..len(&rig.order) {
            let id: USize = rig.order[row];
            let parent: USize = rig.nodes[id].parent;
            if id == root { chain[id] = 1; }
            else if id == middle { chain[id] = 2; }
            else if parent != 0 { chain[id] = chain[parent-1]; }
            if chain[id] == 1 { nodes[id] = ak_geo_mat_multiply(root_delta,nodes[id]); }
            if chain[id] == 2 { nodes[id] = ak_geo_mat_multiply(middle_delta,nodes[id]); }
        }
    }

    fn ak_pose_nodes(rig: &AkRig, p: AkPlayback, seconds: F64) -> Buffer<AkMat4> {
        let count: USize = len(&rig.nodes);
        let mut locals: Buffer<AkJointLocal> = buffer<AkJointLocal>(count);
        let mut global: Buffer<AkMat4> = buffer<AkMat4>(count);
        let mix: AkPoseMix = ak_pose_mix(rig,p,seconds);
        if mix.count == 0 {
            for i in 0..count { locals[i] = rig.nodes[i].trs; }
        } else {
            ak_pose_local(rig,&rig.clips[mix.clips[0]],mix.times[0],&mut locals);
            if mix.count > 1 {
                let mut other: Buffer<AkJointLocal> = buffer<AkJointLocal>(count);
                let mut sum: F32 = mix.weights[0];
                for j in 1..mix.count {
                    ak_pose_local(rig,&rig.clips[mix.clips[j]],mix.times[j],&mut other);
                    sum = sum+mix.weights[j];
                    let t: F32 = mix.weights[j]/sum;
                    for i in 0..count {
                        let a: AkJointLocal = locals[i];
                        let b: AkJointLocal = other[i];
                        locals[i].position = ak_geo_add(ak_geo_scale(a.position,1.0-t),ak_geo_scale(b.position,t));
                        locals[i].scale = ak_geo_add(ak_geo_scale(a.scale,1.0-t),ak_geo_scale(b.scale,t));
                        locals[i].rotation = ak_anim_slerp(a.rotation,b.rotation,t);
                    }
                }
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
        if p.ik.tip != 0 { ak_pose_ik(rig,p.ik,&mut global); }
        return move global;
    }

    fn ak_morph_slot(edit: AkMorphEdit, index: U32) -> USize {
        for i in 0..8 { if edit.slots[i].index == index { return i; } }
        return 8;
    }

    fn ak_morph_set(edit: &mut AkMorphEdit, index: U32, weight: F32) -> Bool {
        if index == 0 || index > 65536 || !is_finite(weight) || abs(weight) > 10000.0 { return false; }
        let mut slot: USize = ak_morph_slot(*edit,index);
        if slot == 8 { slot = ak_morph_slot(*edit,0); }
        if slot == 8 { return false; }
        edit.slots[slot] = AkMorphSlot(index,weight);
        return true;
    }

    fn ak_morph_weights(rig: &AkRig, p: AkPlayback, seconds: F64, out: &mut Buffer<F32>) -> AkVec3 {
        let n: USize = len(&rig.morph.targets);
        if n == 0 { return zero<AkVec3>(); }
        resize(out,n);
        for i in 0..n { out[i] = rig.morph.targets[i].initial; }
        let mix: AkPoseMix = ak_pose_mix(rig,p,seconds);
        let mut total: F32 = 0.0;
        for i in 0..mix.count { total = total+mix.weights[i]; }
        for i in 0..mix.count {
            let clip: &AkClip = &rig.clips[mix.clips[i]];
            for j in 0..len(&clip.tracks) {
                let track: &AkTrack = &clip.tracks[j];
                if track.path != 3 { continue; }
                let index: USize = track.node;
                let key: AkQuat = ak_track_sample(track,mix.times[i]);
                out[index] = out[index]+(key.x-rig.morph.targets[index].initial)*(mix.weights[i]/total);
            }
        }
        for i in 0..8 {
            let slot: AkMorphSlot = p.morph.slots[i];
            if slot.index != 0 && cast<USize>(slot.index) <= n { out[cast<USize>(slot.index)-1] = slot.value; }
        }
        let mut pad: AkVec3 = zero<AkVec3>();
        for i in 0..len(&rig.nodes) {
            let node: AkRigNode = rig.nodes[i];
            if node.shapes == 0 { continue; }
            let mut radius: AkVec3 = zero<AkVec3>();
            for j in node.morph..node.morph+node.shapes {
                radius = ak_geo_add(radius,ak_geo_scale(rig.morph.targets[j].extent,abs(out[j])));
            }
            pad.x = ak_geo_max_scalar(pad.x,radius.x);
            pad.y = ak_geo_max_scalar(pad.y,radius.y);
            pad.z = ak_geo_max_scalar(pad.z,radius.z);
        }
        return pad;
    }

    fn ak_pose_sample(rig: &AkRig, p: AkPlayback, seconds: F64) -> AkPose {
        let mut pose: AkPose = zero<AkPose>();
        pose.bounds = ak_geo_empty_aabb();
        let global: Buffer<AkMat4> = ak_pose_nodes(rig,p,seconds);
        let pad: AkVec3 = ak_morph_weights(rig,p,seconds,&mut pose.weights);
        resize(&mut pose.joints,len(&rig.bones));
        for i in 0..len(&rig.bones) {
            let bone: AkBone = rig.bones[i];
            let m: AkMat4 = ak_geo_mat_multiply(global[bone.node],bone.inverse);
            pose.joints[i] = m;
            if ak_geo_valid_aabb(bone.bounds) {
                let box_: AkAabb = AkAabb(ak_geo_subtract(bone.bounds.minimum,pad),ak_geo_add(bone.bounds.maximum,pad));
                pose.bounds = ak_geo_union(pose.bounds,ak_pose_bounds(m,box_));
            }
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
