module ak.rubble
import ak.damage

native {
    fn ak_rubble_start(pool: &mut AkGrainPool, anchor: AkWorldPosition, epoch: U32) -> Unit {
        pool.gpu = true; pool.rubble = zero<AkRubblePool>();
        pool.rubble.enabled = true; pool.rubble.anchor = anchor; pool.rubble.epoch = epoch; pool.rubble.session = epoch;
    }

    // Maintain stable palette order after an impact or the source entity expires.
    fn ak_rubble_source(pool: &mut AkRubblePool, source: U32) -> Unit {
        if !pool.enabled { return; }
        for i in 0..len(&pool.sources) { if pool.sources[i] == source { return; } }
        if len(&pool.sources) < 4096 { push(&mut pool.sources,source); }
    }

    fn ak_rubble_row(words: &mut Buffer<U32>, at: USize, v: AkVec3, w: U32) -> Unit {
        words[at] = bits(v.x); words[at+1] = bits(v.y); words[at+2] = bits(v.z); words[at+3] = w;
    }

    fn ak_rubble_pulse(pool: &mut AkRubblePool, origin: AkWorldPosition, radius: F32, layers: U32) -> Unit {
        let bytes: USize = len(&pool.pulses); if bytes < 128 { resize(&mut pool.pulses,bytes+8); }
        let at: USize = pool.cursor*8;
        ak_rubble_row(&mut pool.pulses,at,ak_world_relative(origin,pool.anchor,1024.0),bits(radius));
        pool.pulses[at+4] = pool.tick; pool.pulses[at+5] = layers;
        pool.cursor = (pool.cursor+1)%16;
    }

    // Transfer only newly created pieces. In particular no ABI-sized AkPiece array
    // is prepared or read back for already simulated or sleeping fragments.
    fn ak_rubble_collect(s: &mut AkScene, g: &mut AkGameState) -> Unit {
        let count: USize = len(&s.world.pieces);
        if count == 0 { return; }
        let pool: &mut AkRubblePool = &mut s.world.grains.rubble;
        pool.reactive_until = wrapping_add(pool.tick,U32(135));
        for i in 0..count {
            let p: &AkPiece = &s.world.pieces[i];
            ak_rubble_source(pool,p.source.index);
            let k: USize = cast<USize>(pool.serial%2048)*28;
            pool.serial = wrapping_add(pool.serial,U32(1));
            if k+28 > len(&pool.launch) { resize(&mut pool.launch,k+28); }
            let mut life: U32 = cast<U32>(ak_math_clamp(floor(p.life*60.0+0.5),1.0,2700.0));
            if p.flags != 0 && p.half.x+p.half.y+p.half.z > 0.15 { life = 2700; }
            // Keep a few extra ticks for the hand-off to the persistent solid arena.
            if life < 16 { life = 16; }
            let expiry: U32 = wrapping_add(pool.tick,life);
            if expiry > pool.expiry { pool.expiry = expiry; }
            let mut layer: U32 = 1;
            let id: USize = ak_physics_body_slot(&s.physics,p.source);
            if id < len(&s.physics.bodies) {
                if id < len(&s.physics.colliders) && s.physics.colliders[id].body == id { layer = s.physics.colliders[id].layer; }
                else {
                    for j in 0..len(&s.physics.colliders) {
                        if s.physics.colliders[j].body == id { layer = s.physics.colliders[j].layer; break; }
                    }
                }
            }
            ak_rubble_row(&mut pool.launch,k,ak_world_relative(p.origin,pool.anchor,1024.0),pool.serial);
            ak_rubble_row(&mut pool.launch,k+4,p.velocity,pool.tick);
            ak_rubble_row(&mut pool.launch,k+8,p.spin,life);
            ak_rubble_row(&mut pool.launch,k+12,AkVec3(p.rotation.x,p.rotation.y,p.rotation.z),bits(p.rotation.w));
            ak_rubble_row(&mut pool.launch,k+16,p.half,bits(p.bounce));
            ak_rubble_row(&mut pool.launch,k+20,p.color,bits(p.friction));
            pool.launch[k+24] = p.style; pool.launch[k+25] = p.source.index;
            pool.launch[k+26] = p.flags; pool.launch[k+27] = layer;
        }
        resize(&mut s.world.pieces,0);
        g.arsenal.fracture.physical = 0; g.arsenal.fracture.sleeping = 0;
        g.changed = true;
    }

    // Called once before the fixed step. The GPU advances by simulation ticks,
    // including multiple steps per present or zero steps during pause.
    fn ak_rubble_begin(pool: &mut AkRubblePool) -> Unit {
        if !pool.enabled { return; }
        pool.tick = wrapping_add(pool.tick,U32(1));
        if pool.tick > pool.expiry && len(&pool.launch) != 0 {
            resize(&mut pool.launch,0); resize(&mut pool.pulses,0);
            pool.serial = 0; pool.cursor = 0; pool.epoch = wrapping_add(pool.epoch,U32(1));
        }
    }

    // Export the post-collapse collision set, including holes and moving bodies.
    // All grid construction, sweeps and responses run in the device command buffer.
    fn ak_rubble_finish(s: &mut AkScene, g: &mut AkGameState) -> Unit {
        if !s.world.grains.rubble.enabled { return; }
        ak_rubble_collect(s,g);
        let pool: &mut AkRubblePool = &mut s.world.grains.rubble;
        pool.moving = false;
        if len(&pool.sources) == 0 && len(&pool.launch) == 0 && len(&s.world.grains.events) == 0 { return; }
        let w: &AkPhysicsWorld = &s.physics;
        pool.gravity = w.config.gravity;
        // Only opt into static reuse in loops which publish support revisions.
        if !s.world.grains.compute_cuts || pool.static_rows == 0 || pool.static_revision != pool.revision {
            resize(&mut pool.hulls,0);
            ak_rubble_hulls(pool,w,true);
            pool.static_rows = len(&pool.hulls); pool.static_revision = pool.revision;
        }
        resize(&mut pool.hulls,pool.static_rows);
        ak_rubble_hulls(pool,w,false);
    }

    fn ak_rubble_hulls(pool: &mut AkRubblePool, w: &AkPhysicsWorld, fixed: Bool) -> Unit {
        let mut n: USize = len(&pool.hulls)/16;
        for i in 0..len(&w.colliders) {
            let c: &AkPhysicsCollider = &w.colliders[i];
            if (c.flags & U32(7)) != 1 { continue; }
            let b: &AkPhysicsBody = &w.bodies[c.body];
            if (b.kind == 0) != fixed || !ak_physics_running(*b) { continue; }
            let base: AkVec3 = ak_world_relative(b.position,pool.anchor,1024.0);
            let count: USize = ak_cut_count(w,*c);
            let cut: Bool = c.cut != 0 && w.cuts[c.cut-1].remaining != w.cuts[c.cut-1].initial;
            for j in 0..count {
                if n == 4096 { pool.clipped = wrapping_add(pool.clipped,U32(1)); return; }
                let mut center: AkVec3 = c.center;
                let mut h: AkVec3 = c.extent;
                let mut q: AkQuat = ak_physics_collider_rotation(*b,*c);
                let mut kind: U32 = c.kind;
                if cut {
                    let part: AkCutBlock = w.cuts[c.cut-1].blocks[j];
                    center = part.center; h = part.half; q = b.rotation; kind = 1;
                } else if kind == 0 || kind == 3 {
                    h = AkVec3(c.radius,c.half_height,c.radius);
                    if kind == 0 { h.y = 0.0; }
                } else if kind != 1 { q = ak_geo_quat_identity(); }
                let k: USize = n*16;
                resize(&mut pool.hulls,k+16);
                ak_rubble_row(&mut pool.hulls,k,ak_geo_add(base,ak_geo_rotate(b.rotation,center)),b.entity.index);
                if ak_physics_proxy(*b) && c.body < len(&pool.members) {
                    kind = kind | (pool.members[c.body] << 8);
                    if !b.sleeping { pool.moving = true; }
                }
                ak_rubble_row(&mut pool.hulls,k+4,h,kind);
                ak_rubble_row(&mut pool.hulls,k+8,AkVec3(q.x,q.y,q.z),bits(q.w));
                ak_rubble_row(&mut pool.hulls,k+12,b.velocity,c.layer);
                n = n+1;
            }
        }
    }
}
