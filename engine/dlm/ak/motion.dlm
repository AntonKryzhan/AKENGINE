module ak.motion
import ak.transform

native {
    record AkMotion repr(C) {
        driver: U32; state: U32; clips: Array<U32,5>; run: F32; fade: F32; mix: F32;
        clock: F64; start: F64; source: Array<F32,5>; entry: Array<F64,5>; active: Bool;
    }
    record AkLimb repr(C) { tip: U32; target: AkVec3; pole: AkVec3; weight: F32; }

    fn ak_motion_valid(m: AkMotion) -> Bool {
        if m.driver > 2 || m.state >= 5 || !(m.run >= 0.1 && m.run <= 100000.0) ||
            !(m.fade >= 0.0 && m.fade <= 60.0) || !(m.mix >= 0.0 && m.mix <= 1.0) { return false; }
        for i in 0..5 { if m.clips[i] >= 65536 { return false; } }
        return true;
    }

    fn ak_motion_weights(m: AkMotion) -> Array<F32,5> {
        let mut weights: Array<F32,5> = zero<Array<F32,5>>();
        let state: USize = cast<USize>(m.state);
        if m.driver == 1 {
            weights[0] = 1.0-m.mix;
            weights[state] = weights[state]+m.mix;
        } else if !m.active || m.fade == 0.0 || m.clock-m.start >= cast<F64>(m.fade) {
            weights[state] = 1.0;
        } else {
            let t: F32 = ak_math_saturate(cast<F32>(m.clock-m.start)/m.fade);
            let u: F32 = t*t*(3.0-2.0*t);
            for i in 0..5 { weights[i] = m.source[i]*(1.0-u); }
            weights[state] = weights[state]+u;
        }
        return weights;
    }

    fn ak_motion_transition(m: &mut AkMotion, state: U32) -> Bool {
        if m.driver == 0 || state >= 5 || state == m.state { return false; }
        let weights: Array<F32,5> = ak_motion_weights(*m);
        m.source = weights;
        m.start = m.clock;
        m.active = true;
        m.state = state;
        if state >= 3 && weights[cast<USize>(state)] <= 0.00001 { m.entry[cast<USize>(state)] = m.clock; }
        return true;
    }

    fn ak_motion_step(m: &mut AkMotion, velocity: AkVec3, up: AkVec3, grounded: Bool, dt: F64) -> Unit {
        if m.driver != 2 || !ak_geo_vec_finite(velocity) || !is_finite(dt) || dt <= 0.0 { return; }
        let vertical: F32 = ak_geo_dot(velocity,up);
        let speed: F32 = ak_geo_length(ak_geo_subtract(velocity,ak_geo_scale(up,vertical)));
        let mut next: U32 = 0;
        if !grounded {
            next = 4;
            if vertical > 0.08 || (m.state == 3 && vertical > -0.08) { next = 3; }
        } else if speed >= m.run || (m.state == 2 && speed > m.run*0.88) { next = 2; }
        else if speed >= 0.08 || (m.state == 1 && speed > 0.03) { next = 1; }
        ak_motion_transition(m,next);
        m.clock = m.clock+dt;
    }

    fn ak_limb_valid(ik: AkLimb) -> Bool {
        return ik.tip > 0 && ik.tip <= 131072 && ik.weight >= 0.0 && ik.weight <= 1.0 &&
            ak_geo_vec_finite(ik.target) && ak_geo_vec_finite(ik.pole) &&
            ak_geo_length_squared(ik.target) <= 1.0e20 && ak_geo_length_squared(ik.pole) <= 1.0e20;
    }

    fn ak_ik_perpendicular(n: AkVec3) -> AkVec3 {
        let mut axis: AkVec3 = AkVec3(0.0,1.0,0.0);
        if abs(n.y) > 0.9 { axis = AkVec3(1.0,0.0,0.0); }
        return ak_geo_normalize(ak_geo_cross(n,axis),AkVec3(0.0,0.0,1.0));
    }

    fn ak_ik_rotation(from: AkVec3, to: AkVec3) -> AkQuat {
        let a: AkVec3 = ak_geo_normalize(from,AkVec3(0.0,1.0,0.0));
        let b: AkVec3 = ak_geo_normalize(to,a);
        let dot: F32 = ak_math_clamp(ak_geo_dot(a,b),-1.0,1.0);
        if dot < -0.999999 {
            let axis: AkVec3 = ak_ik_perpendicular(a);
            return AkQuat(axis.x,axis.y,axis.z,0.0);
        }
        let v: AkVec3 = ak_geo_cross(a,b);
        return ak_geo_quat_normalize(AkQuat(v.x,v.y,v.z,1.0+dot));
    }

    fn ak_ik_pivot(p: AkVec3, q: AkQuat) -> AkMat4 {
        let mut m: AkMat4 = ak_geo_mat_from_quat(q);
        let shift: AkVec3 = ak_geo_subtract(p,ak_geo_rotate(q,p));
        m.values[12] = shift.x; m.values[13] = shift.y; m.values[14] = shift.z;
        return m;
    }

    fn ak_ik_point(m: AkMat4) -> AkVec3 { return AkVec3(m.values[12],m.values[13],m.values[14]); }
}
