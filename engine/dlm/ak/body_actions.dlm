module ak.body_actions
import ak.physics

native {
    // 0 force, 1 acceleration, 2 impulse, 3 velocity change, 4/5 radial impulse (constant/linear).
    record AkBodyAction repr(C) {
        mode: U32; target: AkEntityId; value: AkVec3; center: AkWorldPosition;
        radius: F32; strength: F32; layers: U32;
    }
    record AkBodyActions repr(C) {
        pending: Buffer<AkBodyAction>; seen: Buffer<U32>; stamp: U32;
        applied: U64; rejected: U64; radial_hits: U64;
    }

    fn ak_body_vector(w: &mut AkPhysicsWorld, slot: USize, mode: U32, value: AkVec3) -> Bool {
        if slot >= len(&w.bodies) || mode > 3 || !ak_geo_vec_finite(value) || ak_geo_length_squared(value) > 1.0e18 { return false; }
        let b: AkPhysicsBody = w.bodies[slot];
        let proxy: Bool = ak_physics_proxy(b);
        if !proxy && (!ak_physics_dynamic(b) || b.driven) { return false; }
        let mut inverse: F32 = b.inverse_mass;
        if proxy { inverse = 1.0/ak_pc_max(0.000001,b.mass); }
        let mut v: AkVec3 = value;
        if mode == 1 { v = ak_geo_scale(v,1.0/inverse); }
        if mode == 2 { v = ak_geo_scale(v,inverse); }
        if mode < 2 { v = ak_geo_add(b.force,v); }
        else { v = ak_geo_add(b.velocity,v); }
        if !ak_geo_vec_finite(v) || !is_finite(ak_geo_length_squared(v)) { return false; }
        // A sleeping body wakes on integration so the wake event survives the tick boundary.
        if mode < 2 { w.bodies[slot].force = v; }
        else { w.bodies[slot].velocity = v; }
        return true;
    }

    fn ak_body_radial(w: &mut AkPhysicsWorld, actions: &mut AkBodyActions, action: AkBodyAction) -> USize {
        if action.mode < 4 || action.mode > 5 || !ak_world_is_finite(action.center) || !is_finite(action.radius) ||
            action.radius <= 0.0 || action.radius > 1.0e9 || !is_finite(action.strength) ||
            abs(action.strength) > 1.0e9 || action.layers == 0 || action.strength == 0.0 { return 0; }
        if len(&actions.seen) < len(&w.bodies) { resize(&mut actions.seen,len(&w.bodies)); }
        actions.stamp = wrapping_add(actions.stamp,U32(1));
        if actions.stamp == 0 {
            for j in 0..len(&actions.seen) { actions.seen[j] = 0; }
            actions.stamp = 1;
        }
        let mut hits: USize = 0;
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i];
            if (c.flags & U32(7)) != 1 || (action.layers & c.layer) == 0 || actions.seen[c.body] == actions.stamp { continue; }
            actions.seen[c.body] = actions.stamp;
            let b: AkPhysicsBody = w.bodies[c.body];
            if !ak_physics_dynamic(b) || b.driven ||
                (b.entity.index == action.target.index && b.entity.generation == action.target.generation) { continue; }
            let offset: AkVec3 = ak_world_relative(b.position,action.center,1024.0);
            let d: F32 = ak_geo_length(offset);
            if !is_finite(d) || d <= 0.000001 || d > action.radius { continue; }
            let mut magnitude: F32 = action.strength;
            if action.mode == 5 { magnitude = magnitude*(1.0-d/action.radius); }
            if magnitude != 0.0 && ak_body_vector(w,c.body,2,ak_geo_scale(offset,magnitude/d)) { hits = hits+1; }
        }
        actions.radial_hits = wrapping_add(actions.radial_hits,cast<U64>(hits));
        return hits;
    }

    fn ak_body_perform(w: &mut AkPhysicsWorld, actions: &mut AkBodyActions, action: AkBodyAction) -> USize {
        let mut count: USize = 0;
        if action.mode >= 4 { count = ak_body_radial(w,actions,action); }
        else {
            let slot: USize = ak_physics_body_slot(&*w,action.target);
            if ak_body_vector(w,slot,action.mode,action.value) { count = 1; }
        }
        if count != 0 { actions.applied = wrapping_add(actions.applied,U64(1)); }
        else { actions.rejected = wrapping_add(actions.rejected,U64(1)); }
        return count;
    }

    fn ak_body_flush(w: &mut AkPhysicsWorld, actions: &mut AkBodyActions) -> Unit {
        for i in 0..len(&actions.pending) {
            let cmd: AkBodyAction = actions.pending[i];
            ak_body_perform(w,actions,cmd);
        }
        resize(&mut actions.pending,0);
    }
}
