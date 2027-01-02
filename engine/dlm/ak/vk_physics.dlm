module ak.vk_physics
import ak.simulation
import ak.vk_structure
import ak.hierarchy
import ak.text
import std.native_os

native {
    // Device lifetime belongs to the player / editor surface. The scene and
    // undo data contain no Vulkan handles. Indices are local to a play session.
    record AkVkPhysicsPart repr(C) {
        body: USize; col: USize; entity: AkEntityId; height: F32;
        spin: AkVec3; strength: F32; moving: Bool;
    }
    record AkVkPhysics repr(C) {
        solver: AkVkStructure; graph: AkStructure; parts: Buffer<AkVkPhysicsPart>;
        tried: Bool; running: Bool; bound: Bool; epoch: U32; revision: U32;
        ticks: U64; detached: U64; broken: U64; fallback: U64;
    }

    fn ak_vk_physics_needed(g: &AkGameState) -> Bool {
        return g.arsenal.cutting || len(&g.arsenal.members) != 0;
    }

    fn ak_vk_physics_open(x: &mut AkVkPhysics, api: &AkVkApi, dev: &AkVkDevice, g: &AkGameState) -> Unit {
        if !ak_vk_physics_needed(g) || x.tried { return; }
        x.tried = true;
        unsafe {
            let status: AkVkStatus = ak_vk_structure_open(&mut x.solver,api,dev);
            if status.result != 0 {
                os_console(utf8_bytes("AK physics CPU fallback: "),true);
                os_console(utf8_bytes(status.operation),true); os_console(utf8_bytes("\n"),true);
                return;
            }
        }
        x.epoch = cast<U32>(os_monotonic_ns() & U64(4294967295));
        os_console(utf8_bytes("AK physics Vulkan Compute online\n"),false);
    }

    fn ak_vk_physics_report(x: &AkVkPhysics) -> Unit {
        if !x.solver.ready { return; }
        let v: &AkVkStructure = &x.solver;
        let mut m: Buffer<U8> = ak_text_copy(utf8_bytes("AK physics Vulkan ticks="));
        ak_text_unsigned(&mut m,x.ticks);
        ak_text_append(&mut m,utf8_bytes(" traces=")); ak_text_unsigned(&mut m,v.rounds.traces);
        ak_text_append(&mut m,utf8_bytes(" hits=")); ak_text_unsigned(&mut m,v.rounds.hits);
        ak_text_append(&mut m,utf8_bytes(" blasts=")); ak_text_unsigned(&mut m,v.rounds.waves);
        ak_text_append(&mut m,utf8_bytes(" cuts=")); ak_text_unsigned(&mut m,v.perforations);
        ak_text_append(&mut m,utf8_bytes(" surfaces=")); ak_text_unsigned(&mut m,v.surfaces);
        ak_text_append(&mut m,utf8_bytes(" solves=")); ak_text_unsigned(&mut m,v.solves);
        ak_text_append(&mut m,utf8_bytes(" detached=")); ak_text_unsigned(&mut m,x.detached);
        ak_text_append(&mut m,utf8_bytes(" motion=")); ak_text_unsigned(&mut m,v.contacts);
        ak_text_append(&mut m,utf8_bytes(" broken=")); ak_text_unsigned(&mut m,x.broken);
        ak_text_append(&mut m,utf8_bytes(" cpuMeshes=")); ak_text_unsigned(&mut m,v.cpu_meshes);
        ak_text_append(&mut m,utf8_bytes(" fallback=")); ak_text_unsigned(&mut m,x.fallback);
        ak_text_append(&mut m,utf8_bytes(" waitNs=")); ak_text_unsigned(&mut m,v.wait_ns);
        push(&mut m,U8(10)); os_console(slice(&m,0,len(&m)),false);
    }

    fn ak_vk_physics_begin(x: &mut AkVkPhysics, s: &mut AkScene, g: &AkGameState) -> Unit {
        x.epoch = wrapping_add(x.epoch,U32(1));
        if x.epoch == 0 { x.epoch = 1; }
        x.bound = false; x.running = true;
        x.graph = zero<AkStructure>(); resize(&mut x.parts,0);
        let v: &mut AkVkStructure = &mut x.solver;
        resize(&mut v.topology,4);
        for i in 0..4 { v.topology[i] = 0; }
        resize(&mut v.rounds.solids,0);
        v.changing = false; v.retain = false; v.feedback = ak_vk_null();
        v.refreshed = g.arsenal.impacts.refreshed; v.session = x.epoch;
        if g.arsenal.cutting { ak_rubble_start(&mut s.world.grains,zero<AkWorldPosition>(),x.epoch); }
    }

    // Only unambiguous, single-shape breakable boxes participate in automatic
    // support discovery. Compound bodies and joints stay with their owner.
    fn ak_vk_physics_bind(x: &mut AkVkPhysics, s: &mut AkScene) -> Unit {
        x.bound = true;
        let w: &AkPhysicsWorld = &s.physics;
        let mut counts: Buffer<USize> = zero<Buffer<USize>>();
        resize(&mut counts,len(&w.bodies));
        for i in 0..len(&w.colliders) {
            let j: USize = w.colliders[i].body;
            counts[j] = counts[j]+1;
        }
        for i in 0..len(&w.constraints) {
            let d: AkPhysicsDistance = w.constraints[i];
            if d.a < len(&counts) { counts[d.a] = 2; }
            if d.b < len(&counts) { counts[d.b] = 2; }
        }
        push(&mut x.parts,zero<AkVkPhysicsPart>());
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i];
            if c.kind != 1 || (c.flags & U32(7)) != 1 || c.fracture.cells == 0 || counts[c.body] != 1 ||
                ak_geo_length_squared(c.center) > 0.000001 || abs(c.rotation.w) < 0.99999 { continue; }
            let b: AkPhysicsBody = w.bodies[c.body];
            if b.kind != 0 || b.driven || !ak_physics_running(b) || abs(b.rotation.w) < 0.99999 ||
                ak_ecs_row(&s.world,b.entity) == 0 { continue; }
            if len(&x.parts) > 512 { resize(&mut x.parts,0); x.fallback = wrapping_add(x.fallback,U64(1)); return; }
            let height: F32 = ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0).y;
            let mut k: USize = len(&x.parts);
            push(&mut x.parts,zero<AkVkPhysicsPart>());
            while k > 1 && x.parts[k-1].height > height {
                x.parts[k] = x.parts[k-1]; k = k-1;
            }
            x.parts[k] = AkVkPhysicsPart(c.body,i,b.entity,height,zero<AkVec3>(),1.0,false);
        }
        if len(&x.parts) < 3 { resize(&mut x.parts,0); return; }
        let mut connected: Bool = false;
        resize(&mut x.graph.nodes,len(&x.parts));
        for i in 1..len(&x.parts) {
            let m: AkVkPhysicsPart = x.parts[i];
            let c: AkPhysicsCollider = w.colliders[m.col];
            let pos: AkVec3 = ak_world_relative(w.bodies[m.body].position,zero<AkWorldPosition>(),1024.0);
            let mut links: Array<USize,4> = zero<Array<USize,4>>();
            let mut weight: Array<F32,4> = zero<Array<F32,4>>();
            let mut count: USize = 0;
            for j in 1..i {
                let n: &AkStructureNode = &x.graph.nodes[j];
                if abs(pos.y-c.extent.y-n.center.y-n.half.y) > 0.032 { continue; }
                let dx: F32 = ak_pc_min(pos.x+c.extent.x,n.center.x+n.half.x)-ak_pc_max(pos.x-c.extent.x,n.center.x-n.half.x);
                let dz: F32 = ak_pc_min(pos.z+c.extent.z,n.center.z+n.half.z)-ak_pc_max(pos.z-c.extent.z,n.center.z-n.half.z);
                if dx <= 0.005 || dz <= 0.005 { continue; }
                let area: F32 = dx*dz;
                let mut k: USize = 0;
                while k < 4 && weight[k] >= area { k = k+1; }
                if k == 4 { continue; }
                let mut t: USize = 3;
                while t > k { links[t] = links[t-1]; weight[t] = weight[t-1]; t = t-1; }
                links[k] = j; weight[k] = area;
                if count < 2 { count = count+1; }
            }
            if count != 0 { connected = true; }
            if !ak_structure_add(&mut x.graph,w,i,m.col,links,count,0.8) { connected = false; break; }
            let h: AkVec3 = c.extent;
            if w.bodies[m.body].mass <= 0.0 {
                x.graph.nodes[i].mass = ak_pc_max(0.01,8.0*h.x*h.y*h.z*c.material.density);
            }
        }
        if !connected { resize(&mut x.parts,0); x.graph = zero<AkStructure>(); return; }
        ak_structure_solve(&mut x.graph,w,true);
        x.graph.dirty = true; x.solver.topology[0] = cast<U32>(len(&x.parts));
        resize(&mut s.world.grains.rubble.members,len(&w.bodies));
        for j in 1..len(&x.parts) { s.world.grains.rubble.members[x.parts[j].body] = cast<U32>(j); }
    }

    fn ak_vk_physics_divisions(half: F32, step: F32) -> USize {
        return cast<USize>(ak_math_clamp(floor(2.0*half/step+0.58),1.0,5.0));
    }

    // Repartition the remaining volume for final failure. Keep voids from earlier direct hits.
    fn ak_vk_physics_break(s: &mut AkScene, g: &mut AkGameState, m: AkVkPhysicsPart) -> Unit {
        let c: AkPhysicsCollider = s.physics.colliders[m.col];
        let b: AkPhysicsBody = s.physics.bodies[m.body];
        let h: AkVec3 = c.extent;
        let mut size: AkVec3 = AkVec3(0.64,0.62,0.65);
        if c.fracture.style == 3 { size = AkVec3(0.29,0.36,0.29); }
        if c.fracture.style == 2 || c.fracture.style == 7 {
            size = AkVec3(0.28,0.28,0.28);
            if c.fracture.grain == 0 { size.x = 1.65; }
            if c.fracture.grain == 1 { size.y = 1.65; }
            if c.fracture.grain == 2 { size.z = 1.65; }
        }
        let nx: USize = ak_vk_physics_divisions(h.x,size.x);
        let ny: USize = ak_vk_physics_divisions(h.y,size.y);
        let nz: USize = ak_vk_physics_divisions(h.z,size.z);
        let d: AkVec3 = AkVec3(h.x*2.0/cast<F32>(nx),h.y*2.0/cast<F32>(ny),h.z*2.0/cast<F32>(nz));
        let tint: AkVec3 = s.world.entities[cast<USize>(b.entity.index)-1].surface.color;
        let speed: F32 = ak_pc_min(11.0,1.4+ak_geo_length(b.velocity)*0.73);
        let axis: AkVec3 = ak_geo_normalize(b.velocity,AkVec3(0.0,0.5,0.0));
        let mut seed: U32 = wrapping_add(b.entity.index,cast<U32>(g.ticks & U64(4294967295)));
        for i in 0..nx*ny*nz {
            if len(&s.world.pieces) >= 1450 { break; }
            let u: AkVec3 = AkVec3((cast<F32>(i%nx)+0.5)*d.x-h.x,(cast<F32>((i/nx)%ny)+0.5)*d.y-h.y,
                (cast<F32>(i/(nx*ny))+0.5)*d.z-h.z);
            if c.cut != 0 && c.cut <= len(&s.physics.cuts) {
                let v: &AkCutVolume = &s.physics.cuts[c.cut-1];
                let a: USize = ak_cut_index(u.x,h.x,v.step.x,v.nx);
                let y: USize = ak_cut_index(u.y,h.y,v.step.y,v.ny);
                let z: USize = ak_cut_index(u.z,h.z,v.step.z,v.nz);
                if (v.bits_[a+y*v.nx] & ak_cut_bit(z)) == 0 { continue; }
            }
            let mut cluster: AkChip = zero<AkChip>();
            for k in 0..8 {
                let signs: AkVec3 = AkVec3(cast<F32>(k%2)*2.0-1.0,cast<F32>((k/2)%2)*2.0-1.0,cast<F32>(k/4)*2.0-1.0);
                seed = wrapping_add(seed,U32(727));
                let amount: F32 = 0.31+0.145*ak_cut_random(seed);
                ak_chip_add(&mut cluster,ak_geo_add(u,AkVec3(signs.x*d.x*amount,signs.y*d.y*amount,signs.z*d.z*amount)));
            }
            let pitch: AkVec3 = ak_geo_scale(d,0.29);
            let e: F32 = 4.0*pitch.x*pitch.y*pitch.z*c.material.density*speed*speed;
            let slot: USize = len(&s.world.pieces);
            ak_cut_chip(&mut s.world.pieces,&mut g.arsenal.fracture,b,c,cluster,pitch,seed,tint,axis,e,i%2 == 0);
            if slot < len(&s.world.pieces) {
                let shard: &mut AkPiece = &mut s.world.pieces[slot];
                let arm: AkVec3 = ak_world_relative(shard.origin,b.position,1024.0);
                shard.velocity = ak_geo_add(shard.velocity,ak_geo_cross(m.spin,arm));
                shard.spin = ak_geo_add(shard.spin,m.spin);
            }
        }
        if s.world.grains.gpu {
            let hit: AkStrike = AkStrike(m.col,b.position,axis,axis,0.0,1);
            ak_grain_impact(&mut s.world.grains,&s.physics,c,hit,tint,seed,ak_pc_min(0.48,ak_geo_length(h)*0.32),speed);
        }
        s.physics.bodies[m.body].flags = 0; s.physics.query.active = false; g.changed = true;
        s.physics.bodies[m.body].sleeping = false;
        s.world.entities[cast<USize>(b.entity.index)-1].life.state = 4;
    }


    // Fixed-step gameplay queries need the result in this tick. Wait for
    // this submission only. Particle state stays in the render queue.
    fn ak_vk_physics_submit(x: &mut AkVkPhysics, update: Bool, fatigue: Bool, dt: F32) -> Bool {
        unsafe {
            let status: AkVkStatus = ak_vk_structure_send(&mut x.solver,update,fatigue,dt);
            if status.result != 0 { os_console(utf8_bytes(status.operation),true); return false; }
            if !ak_vk_structure_read(&mut x.solver,&mut x.graph) {
                os_console(utf8_bytes("AK physics Vulkan read failed\n"),true); return false;
            }
        }
        return true;
    }

    fn ak_vk_physics_hits(x: &mut AkVkPhysics, s: &mut AkScene, g: &mut AkGameState, dt: F32) -> Bool {
        if !g.arsenal.deferred && len(&g.arsenal.external_blasts) == 0 { return true; }
        if len(&g.arsenal.flights) == 0 && len(&g.arsenal.external_blasts) == 0 { g.arsenal.deferred = false; return true; }
        if !ak_launch_queue(&mut x.solver.rounds,&*s,g,x.revision) {
            x.fallback = wrapping_add(x.fallback,U64(1));
            x.solver.rounds.count = 0; resize(&mut x.solver.rounds.inputs,0); resize(&mut x.solver.rounds.solids,0);
            if g.arsenal.deferred { ak_ballistics_scalar(s,g,dt,true); }
            for i in 0..len(&g.arsenal.external_blasts) {
                let a: AkBlastRequest = g.arsenal.external_blasts[i];
                ak_weapon_blast(s,g,a.owner,a.profile,a.point,a.normal,0);
            }
            resize(&mut g.arsenal.external_blasts,0);
        } else {
            if !ak_vk_physics_submit(x,false,false,dt) || !ak_launch_publish(&mut x.solver.rounds,s,g,false) { return false; }
        }
        g.arsenal.deferred = false;
        return true;
    }

    fn ak_vk_physics_cuts(x: &mut AkVkPhysics, s: &mut AkScene, g: &mut AkGameState,
        workers: &AkFrameWorkers, dt: F32) -> Bool {
        if !g.arsenal.cutting { return true; }
        while len(&g.arsenal.strikes) != 0 && g.arsenal.processed < 32 {
            if !x.bound { ak_vk_physics_bind(x,s); }
            let before: USize = len(&g.arsenal.strikes);
            let budget: USize = 32-g.arsenal.processed;
            ak_structure_strikes_budget(&mut x.solver,s,g,budget);
            let used: USize = before-len(&g.arsenal.strikes);
            if used == 0 { return false; }
            g.arsenal.processed = g.arsenal.processed+used;
            if len(&x.solver.plans) == 0 { continue; }
            if !ak_vk_physics_submit(x,false,false,dt) { return false; }
            unsafe { ak_structure_commit(&mut x.solver,s,g,workers); }
            x.revision = wrapping_add(x.revision,U32(1));
        }
        return true;
    }

    fn ak_vk_physics_valid(w: &AkPhysicsWorld, m: AkVkPhysicsPart) -> Bool {
        if m.col >= len(&w.colliders) || m.body >= len(&w.bodies) || w.colliders[m.col].body != m.body { return false; }
        let b: AkPhysicsBody = w.bodies[m.body];
        return b.entity.index == m.entity.index && b.entity.generation == m.entity.generation && ak_physics_enabled(b);
    }

    fn ak_vk_physics_unbind(x: &mut AkVkPhysics, s: &mut AkScene) -> Unit {
        for i in 1..len(&x.parts) {
            let m: AkVkPhysicsPart = x.parts[i];
            if !m.moving || !ak_vk_physics_valid(&s.physics,m) { continue; }
            let b: &mut AkPhysicsBody = &mut s.physics.bodies[m.body];
            if ak_physics_proxy(*b) { b.driven = false; b.inverse_mass = 1.0/b.mass; }
        }
        resize(&mut x.parts,0); x.graph = zero<AkStructure>();
        resize(&mut x.solver.topology,4); x.solver.topology[0] = 0;
        x.solver.changing = false; s.physics.query.active = false;
        resize(&mut s.world.grains.rubble.members,0);
        x.revision = wrapping_add(x.revision,U32(1));
    }

    fn ak_vk_physics_motion(x: &mut AkVkPhysics, s: &mut AkScene, g: &mut AkGameState, dt: F32) -> Bool {
        if len(&x.parts) == 0 { return true; }
        let mut awake: Bool = x.solver.feedback != ak_vk_null() &&
            s.world.grains.rubble.tick <= s.world.grains.rubble.reactive_until;
        for i in 1..len(&x.parts) {
            let m: AkVkPhysicsPart = x.parts[i];
            if !m.moving && !x.graph.nodes[i].active { continue; }
            if !ak_vk_physics_valid(&s.physics,m) || ak_ecs_row(&s.world,m.entity) == 0 {
                x.graph.nodes[i].active = false; x.parts[i].moving = false;
                x.graph.dirty = true; continue;
            }
            let b: AkPhysicsBody = s.physics.bodies[m.body];
            if m.moving {
                if !b.sleeping || ak_geo_length_squared(b.force)+ak_geo_length_squared(b.velocity) > 0.0 { awake = true; }
            } else if b.kind != 0 || b.driven {
                x.graph.nodes[i].active = false; x.graph.dirty = true;
            }
        }
        let update: Bool = x.graph.dirty || x.solver.refreshed != g.arsenal.impacts.refreshed;
        if !awake && !update && !x.solver.changing { return true; }
        if update {
            if !ak_structure_packet(&mut x.solver.topology,&x.graph,&s.physics) {
                x.fallback = wrapping_add(x.fallback,U64(1));
                ak_vk_physics_unbind(x,s); return true;
            }
            x.solver.refreshed = g.arsenal.impacts.refreshed;
            x.graph.dirty = false; x.revision = wrapping_add(x.revision,U32(1));
        }
        if awake || update {
            for i in 1..len(&x.parts) {
                let m: AkVkPhysicsPart = x.parts[i];
                if !m.moving || !ak_physics_running(s.physics.bodies[m.body]) { continue; }
                if update { s.physics.bodies[m.body].sleep_time = 0.0; }
                ak_structure_body(&mut x.solver,i,&s.physics,m.col,m.spin,m.strength,s.physics.bodies[m.body].mass);
            }
        }
        let fatigue: Bool = x.solver.changing;
        if !ak_vk_physics_submit(x,update,fatigue,dt) { return false; }
        for i in 0..len(&x.solver.ids) {
            let id: USize = x.solver.ids[i];
            let m: &mut AkVkPhysicsPart = &mut x.parts[id];
            let b: &mut AkPhysicsBody = &mut s.physics.bodies[m.body];
            let data_: &Buffer<U32> = &x.solver.motion;
            let k: USize = i*32;
            let q: AkVec3 = ak_launch_vec(data_,k+4);
            let pose: AkQuat = AkQuat(q.x,q.y,q.z,from_bits<F32>(data_[k+7]));
            let center: AkVec3 = ak_launch_vec(data_,k);
            b.velocity = ak_launch_vec(data_,k+8); m.spin = ak_launch_vec(data_,k+12);
            b.sleep_time = from_bits<F32>(data_[k+20]); m.strength = from_bits<F32>(data_[k+28]);
            if !ak_geo_vec_finite(center) || !ak_geo_vec_finite(b.velocity) || !ak_geo_vec_finite(m.spin) ||
                !ak_transform_quat_finite(pose) || !is_finite(m.strength) { return false; }
            b.rotation = ak_geo_quat_normalize(pose);
            let p: AkVec3 = ak_geo_subtract(center,ak_geo_rotate(b.rotation,x.solver.offsets[i]));
            b.position = ak_world_add_offset(zero<AkWorldPosition>(),p,1024.0);
            b.sleeping = b.sleep_time >= 0.38; b.force = zero<AkVec3>();
            if b.sleeping { b.velocity = zero<AkVec3>(); m.spin = zero<AkVec3>(); }
            let e: &mut AkEntity = &mut s.world.entities[cast<USize>(b.entity.index)-1];
            let mut t: AkEulerTransform = e.transform.value;
            t.position = p; t.rotation = ak_tree_euler(b.rotation);
            ak_ecs_set_transform(e,t); ak_ecs_set_position(e,b.position,true);
            g.changed = true; s.physics.query.active = false;
        }
        resize(&mut x.solver.ids,0); resize(&mut x.solver.motion,0); resize(&mut x.solver.offsets,0);
        for i in 1..len(&x.parts) {
            let n: &mut AkStructureNode = &mut x.graph.nodes[i];
            let m: AkVkPhysicsPart = x.parts[i];
            if !n.active && !m.moving { continue; }
            let cut: USize = s.physics.colliders[m.col].cut;
            if m.strength <= 0.0 || (cut != 0 && s.physics.cuts[cut-1].remaining == 0) || (n.active && n.fraction <= 0.04) {
                ak_vk_physics_break(s,g,m);
                x.parts[i].moving = false; n.active = false; x.graph.dirty = true;
                x.broken = wrapping_add(x.broken,U64(1));
            } else if n.active && n.fatigue >= 1.0 {
                n.active = false; x.graph.dirty = true; x.parts[i].moving = true;
                x.parts[i].spin = ak_geo_scale(n.axis,ak_math_clamp(0.63+n.risk*0.19,0.7,1.65));
                let b: &mut AkPhysicsBody = &mut s.physics.bodies[m.body];
                b.mass = ak_pc_max(0.01,n.mass*n.fraction);
                b.kind = 2; b.driven = true; b.inverse_mass = 0.0; b.sleeping = false; b.sleep_time = 0.0;
                x.detached = wrapping_add(x.detached,U64(1));
            } else { continue; }
            x.revision = wrapping_add(x.revision,U32(1)); s.physics.query.active = false;
        }
        return true;
    }

    fn ak_vk_simulation_jobs(x: &mut AkVkPhysics, s: &mut AkScene, g: &mut AkGameState, command: AkCharacterInput,
        seconds: F64, workers: &AkFrameWorkers) -> Bool {
        if !x.solver.ready || !ak_vk_physics_needed(&*g) {
            return ak_simulation_jobs(s,g,command,seconds,workers);
        }
        if !x.running || g.ticks == 0 || (g.arsenal.cutting && s.world.grains.rubble.session != x.epoch) {
            ak_vk_physics_begin(x,s,&*g);
        }
        let dt: F32 = cast<F32>(seconds);
        if g.arsenal.cutting { s.world.grains.gpu = true; ak_rubble_begin(&mut s.world.grains.rubble); }
        s.world.grains.compute_cuts = g.arsenal.cutting;
        g.arsenal.compute_flights = !s.world.foliage.active && len(&s.physics.colliders) > 0 && len(&s.physics.colliders) <= 1024;
        g.jobs = zero<AkJobStats>();
        if !ak_simulation_begin_jobs(s,g,command,seconds,workers) { return false; }
        if !ak_vk_physics_hits(x,s,g,dt) || !ak_vk_physics_cuts(x,s,g,workers,dt) { return false; }
        if !ak_simulation_body_jobs(s,g,command,seconds,workers) || !ak_vk_physics_cuts(x,s,g,workers,dt) { return false; }
        if !ak_vk_physics_motion(x,s,g,dt) { return false; }
        if !ak_simulation_end_jobs(s,g,command,seconds,workers) || !ak_vk_physics_cuts(x,s,g,workers,dt) { return false; }
        if g.arsenal.cutting {
            s.world.grains.rubble.revision = x.revision; ak_rubble_finish(s,g);
        }
        g.arsenal.compute_flights = false; s.world.grains.compute_cuts = false;
        x.solver.feedback = ak_vk_null(); x.ticks = wrapping_add(x.ticks,U64(1));
        return true;
    }
}
