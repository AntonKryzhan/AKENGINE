module ak.ballistics
import ak.fracture

native {
    record AkFlightHit repr(C) {
        hit: Bool; collider: USize; id: AkEntityId; time: F32; normal: AkVec3; path: F32;
    }
    record AkImpactResult repr(C) {
        code: U32; direction: AkVec3; retained: F32; spent: F32; path: F32; wear: F32;
    }

    fn ak_weapon_queue(g: &mut AkArsenal, cmd: AkWeaponCommand) -> Bool {
        if cmd.id.index == 0 || cmd.id.generation == 0 || cmd.op > 4 || cmd.count > 10000000 ||
            !ak_geo_vec_finite(cmd.aim) || ak_geo_length_squared(cmd.aim) > 1.0e18 || len(&g.commands) >= 4096 { return false; }
        if len(&g.members) == 0 { g.rejected = wrapping_add(g.rejected,U64(1)); return true; }
        push(&mut g.commands,cmd);
        return true;
    }

    fn ak_weapon_ready(w: &AkWorld, at: USize) -> Bool {
        return at < len(&w.magazines) && w.entities[at].weapon.magazine != 0 && ak_life_active(&w.entities[at]) &&
            (at >= len(&w.vitals) || w.vitals[at].defeated == 0);
    }

    fn ak_weapon_note(g: &mut AkGameState, id: AkEntityId, other: AkEntityId, code: U32, material: U32,
        energy: F32, point: AkWorldPosition, normal: AkVec3) -> Unit {
        if !g.arsenal.capture_shots && !ak_damage_subscribed(&g.host,id) { return; }
        if len(&g.arsenal.events) <= 4096 { push(&mut g.arsenal.events,AkShotEvent(id,other,code,material,energy,point,normal)); }
    }

    fn ak_weapon_control(s: &AkScene, g: &mut AkGameState, cmd: AkWeaponCommand, m: &mut AkMagazine) -> Bool {
        let p: AkWeaponProfile = s.world.entities[cast<USize>(cmd.id.index)-1].weapon;
        if cmd.op == 4 { m.spare = m.spare+cmd.count; if m.spare > 10000000 { m.spare = 10000000; } return true; }
        if cmd.op == 3 {
            if m.loading > 0.0 || m.rounds == p.magazine || m.spare == 0 { return false; }
            m.burst = 0; m.loading = cast<F64>(p.reload);
            return true;
        }
        if cmd.op == 2 { m.held = false; return true; }
        m.aim = cmd.aim;
        let edge: Bool = !m.held || cmd.op == 0;
        m.held = cmd.op == 1;
        if !edge || m.loading > 0.0 || m.burst != 0 || m.timer > 0.0 { return true; }
        m.burst = 1;
        if p.mode == 2 { m.burst = p.burst; }
        return true;
    }

    fn ak_weapon_direction(e: &AkEntity, aim: AkVec3) -> AkVec3 {
        if ak_geo_length_squared(aim) > 0.00000001 { return ak_geo_normalize(aim,AkVec3(0.0,0.0,1.0)); }
        return ak_geo_rotate(ak_transform_quat_from_euler(e.transform.value.rotation),AkVec3(0.0,0.0,1.0));
    }

    // A fixed seed sequence per handle and shot keeps spread independent of traversal and reloads.
    fn ak_shot_random(seed: &mut U32) -> F32 {
        let mut n: U32 = *seed;
        n = n ^ (n << 13); n = n ^ (n >> 17); n = n ^ (n << 5);
        *seed = n;
        return cast<F32>(n & U32(16777215))*(1.0/16777216.0);
    }

    fn ak_weapon_shoot(s: &mut AkScene, g: &mut AkGameState, id: AkEntityId, p: AkWeaponProfile, m: &mut AkMagazine) -> Bool {
        let at: USize = cast<USize>(id.index)-1;
        let source: AkWorldPosition = ak_game_position(&*s,id);
        if m.rounds == 0 {
            m.burst = 0;
            g.arsenal.empty = wrapping_add(g.arsenal.empty,U64(1));
            ak_weapon_note(g,id,zero<AkEntityId>(),5,0,0.0,source,zero<AkVec3>());
            return false;
        }
        if len(&g.arsenal.flights)+cast<USize>(p.pellets) > 4096 {
            m.burst = 0; g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1)); return false;
        }
        let forward: AkVec3 = ak_weapon_direction(&s.world.entities[at],m.aim);
        let mut axis: AkVec3 = AkVec3(0.0,1.0,0.0);
        if abs(forward.y) > 0.98 { axis = AkVec3(1.0,0.0,0.0); }
        let right: AkVec3 = ak_geo_normalize(ak_geo_cross(axis,forward),AkVec3(1.0,0.0,0.0));
        let up: AkVec3 = ak_geo_cross(forward,right);
        let point: AkWorldPosition = ak_world_add_offset(source,ak_geo_scale(forward,p.muzzle),1024.0);
        if !ak_world_is_finite(point) { m.burst = 0; return false; }
        let mut seed: U32 = cast<U32>(m.shots%4294967295) ^ (id.index << 12) ^ id.generation ^ U32(2654435769);
        if seed == 0 { seed = 1; }
        let mut momentum: AkVec3 = zero<AkVec3>();
        for i in 0..cast<USize>(p.pellets) {
            let mut d: AkVec3 = forward;
            if p.spread > 0.0 {
                let angle: F32 = ak_shot_random(&mut seed)*6.2831853;
                let z: F32 = 1.0-ak_shot_random(&mut seed)*(1.0-cos(p.spread));
                let ring: AkVec3 = ak_geo_add(ak_geo_scale(right,cos(angle)),ak_geo_scale(up,sin(angle)));
                d = ak_geo_add(ak_geo_scale(forward,z),ak_geo_scale(ring,sqrt(ak_pc_max(0.0,1.0-z*z))));
            }
            let mut f: AkFlight = zero<AkFlight>();
            f.owner = id; f.position = point; f.delay = cast<F32>(m.timer); f.velocity = ak_geo_scale(d,p.speed);
            if p.rotor.length > 0.0 {
                f.axis = d; f.kelvin = 298.0;
                f.momentum = ak_geo_scale(d,0.78539816*p.mass*p.diameter*p.diameter*p.rotor.rate);
            }
            momentum = ak_geo_add(momentum,ak_geo_scale(f.velocity,p.mass));
            push(&mut g.arsenal.flights,f);
        }
        if p.recoil > 0.0 {
            let body: USize = ak_physics_body_slot(&s.physics,id);
            ak_body_vector(&mut s.physics,body,2,ak_geo_scale(momentum,-p.recoil));
        }
        m.rounds = m.rounds-1; m.shots = wrapping_add(m.shots,U64(1));
        if m.burst > 0 { m.burst = m.burst-1; }
        g.arsenal.fired = wrapping_add(g.arsenal.fired,U64(1));
        ak_weapon_note(g,id,zero<AkEntityId>(),0,0,0.5*p.mass*p.speed*p.speed,point,forward);
        return true;
    }

    fn ak_weapon_update(s: &mut AkScene, g: &mut AkGameState, seconds: F64) -> Unit {
        if !g.arsenal.received { resize(&mut g.arsenal.events,0); resize(&mut g.arsenal.pulses,0); }
        g.arsenal.received = false;
        for i in 0..len(&g.arsenal.commands) {
            let cmd: AkWeaponCommand = g.arsenal.commands[i];
            let at: USize = cast<USize>(cmd.id.index)-1;
            let mut ok: Bool = false;
            if ak_ecs_row(&s.world,cmd.id) != 0 && ak_weapon_ready(&s.world,at) {
                let mut m: AkMagazine = s.world.magazines[at];
                ok = ak_weapon_control(&*s,g,cmd,&mut m);
                s.world.magazines[at] = m;
            }
            if !ok { g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1)); }
        }
        resize(&mut g.arsenal.commands,0);
        for i in 0..len(&g.arsenal.members) {
            let at: USize = g.arsenal.members[i];
            if !ak_region_awake(&s.world,ak_pool_id(&s.world,at)) { continue; }
            if !ak_weapon_ready(&s.world,at) {
                s.world.magazines[at].held = false; s.world.magazines[at].burst = 0; continue;
            }
            let mut m: AkMagazine = s.world.magazines[at];
            let p: AkWeaponProfile = s.world.entities[at].weapon;
            let id: AkEntityId = ak_pool_id(&s.world,at);
            if p.input != 0 {
                let button: U64 = U64(1) << (U64(33)+cast<U64>(p.input));
                let held: Bool = (g.host.held & button) != 0;
                if held != m.held || (g.host.pressed & button) != 0 {
                    let mut op: U32 = 2;
                    if held { op = 1; } else if (g.host.pressed & button) != 0 { op = 0; }
                    ak_weapon_control(&*s,g,AkWeaponCommand(id,op,zero<AkVec3>(),0),&mut m);
                }
                if (g.host.pressed & (U64(1) << 38)) != 0 {
                    ak_weapon_control(&*s,g,AkWeaponCommand(id,3,zero<AkVec3>(),0),&mut m);
                }
            }
            if m.loading > 0.0 {
                let reload_time: F64 = m.loading;
                m.loading = m.loading-seconds;
                if m.loading <= 0.0000001 {
                    m.loading = 0.0;
                    if m.timer < reload_time { m.timer = reload_time; }
                    let mut amount: U32 = p.magazine-m.rounds;
                    if amount > m.spare { amount = m.spare; }
                    m.spare = m.spare-amount; m.rounds = m.rounds+amount;
                    g.arsenal.reloads = wrapping_add(g.arsenal.reloads,U64(1));
                    ak_weapon_note(g,id,zero<AkEntityId>(),4,0,cast<F32>(m.rounds),ak_game_position(&*s,id),zero<AkVec3>());
                }
            }
            let mut rounds: USize = 0;
            while m.loading == 0.0 && (m.burst > 0 || (p.mode == 1 && m.held && m.rounds != 0)) && m.timer < seconds-0.000000001 && rounds < 64 {
                if !ak_weapon_shoot(s,g,id,p,&mut m) { break; }
                m.timer = m.timer+60.0/cast<F64>(p.rpm);
                rounds = rounds+1;
            }
            m.timer = m.timer-seconds;
            if m.timer < 0.000000001 { m.timer = 0.0; }
            s.world.magazines[at] = m;
        }
    }

    fn ak_index_vec(a: AkVec3, b: AkVec3) -> Bool {
        return a.x == b.x && a.y == b.y && a.z == b.z;
    }
    fn ak_index_rot(a: AkQuat, b: AkQuat) -> Bool {
        return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;
    }

    // Finish detecting changes before updating shared body velocities for compound colliders.
    fn ak_flight_scan(w: &AkPhysicsWorld, a: &mut AkArsenal, seconds: F32) -> Bool {
        resize(&mut a.changes,0);
        if a.index_dt != seconds || len(&a.stamps) != len(&w.colliders) || len(&a.motion) != len(&w.bodies) { return false; }
        for i in 0..len(&w.colliders) {
            let c: &AkPhysicsCollider = &w.colliders[i];
            let b: &AkPhysicsBody = &w.bodies[c.body];
            let old: &AkFlightStamp = &a.stamps[i];
            let enabled: Bool = (c.flags & U32(3)) == 1 && (b.flags & U32(1)) != 0 && c.layer != 0;
            if old.enabled != enabled { return false; }
            if !enabled { continue; }
            let mut velocity: AkVec3 = zero<AkVec3>();
            if b.kind != 0 && !b.sleeping { velocity = b.velocity; }
            if old.body != c.body || old.shape != c.kind || !ak_world_cells_equal(b.position.cell,old.origin.cell) ||
                b.position.x != old.origin.x || b.position.y != old.origin.y || b.position.z != old.origin.z ||
                !ak_index_vec(a.motion[c.body],velocity) || !ak_index_rot(old.rotation,b.rotation) ||
                !ak_index_rot(old.local,c.rotation) || !ak_index_vec(old.center,c.center) ||
                !ak_index_vec(old.half,c.extent) || old.radius != c.radius || old.height != c.half_height {
                push(&mut a.changes,i);
                if len(&a.changes) > 1+len(&a.proxies)/3 { return false; }
            }
        }
        return true;
    }

    fn ak_flight_begin(a: &AkArsenal, lo: AkWorldPosition) -> USize {
        let mut begin: USize = 0;
        let mut end: USize = len(&a.proxies);
        while begin < end {
            let mid: USize = begin+(end-begin)/2;
            let limit: AkWorldPosition = a.proxies[a.farthest[mid]].high;
            if ak_physics_axis_before(limit.cell.x,limit.x,lo.cell.x,lo.x) { begin = mid+1; }
            else { end = mid; }
        }
        return begin;
    }


    // A changed pose only invalidates that proxy. Repair the prefix from the first moved slot.
    fn ak_flight_proxy(w: &AkPhysicsWorld, a: &mut AkArsenal, i: USize) -> AkPhysicsProxy {
        let c: AkPhysicsCollider = w.colliders[i];
        let b: AkPhysicsBody = w.bodies[c.body];
        let slot: USize = a.stamps[i].slot;
        a.stamps[i] = AkFlightStamp(true,c.kind,c.body,b.position,b.rotation,c.rotation,c.center,c.extent,c.radius,c.half_height,slot);
        a.shapes[i] = ak_physics_shape(b,c,zero<AkVec3>());
        let box_: AkAabb = ak_pc_bounds(a.shapes[i]);
        let mut motion: AkVec3 = zero<AkVec3>();
        if b.kind != 0 && !b.sleeping { motion = b.velocity; }
        a.motion[c.body] = motion;
        let v: AkVec3 = ak_geo_scale(motion,a.index_dt);
        let lo: AkVec3 = ak_geo_add(box_.minimum,ak_geo_min(v,zero<AkVec3>()));
        let hi: AkVec3 = ak_geo_add(box_.maximum,ak_geo_max(v,zero<AkVec3>()));
        return AkPhysicsProxy(ak_world_add_offset(b.position,lo,1024.0),ak_world_add_offset(b.position,hi,1024.0),i);
    }

    fn ak_flight_order(a: &mut AkArsenal, start: USize) -> USize {
        let mut first: USize = start;
        let total: USize = len(&a.proxies);
        let mut budget: USize = total;
        for i in start..total {
            if i == 0 || !ak_physics_proxy_before(a.proxies[i],a.proxies[i-1]) { continue; }
            let item: AkPhysicsProxy = a.proxies[i];
            let mut j: USize = i;
            while j > 0 && ak_physics_proxy_before(item,a.proxies[j-1]) {
                a.proxies[j] = a.proxies[j-1]; j = j-1;
                budget = budget-1;
                if budget == 0 {
                    // Teleports can change the entire order. Bound work by falling back to heap sort.
                    a.proxies[j] = item;
                    ak_physics_proxy_sort(&mut a.proxies);
                    return 0;
                }
            }
            a.proxies[j] = item;
            if j < first { first = j; }
        }
        return first;
    }

    fn ak_flight_index(w: &AkPhysicsWorld, a: &mut AkArsenal, seconds: F32) -> Unit {
        let mut start: USize = 0;
        if ak_flight_scan(w,a,seconds) {
            if len(&a.changes) == 0 {
                a.impacts.reused = wrapping_add(a.impacts.reused,U64(1)); return;
            }
            a.impacts.refits = wrapping_add(a.impacts.refits,U64(1));
            start = len(&a.proxies);
            let count: USize = len(&a.changes);
            for j in 0..count {
                let i: USize = a.changes[j];
                let slot: USize = a.stamps[i].slot;
                let proxy: AkPhysicsProxy = ak_flight_proxy(w,a,i);
                a.proxies[slot] = proxy;
                if slot < start { start = slot; }
            }
            start = ak_flight_order(a,start);
        } else {
            a.impacts.rebuilds = wrapping_add(a.impacts.rebuilds,U64(1));
            a.index_dt = seconds; resize(&mut a.stamps,len(&w.colliders));
            resize(&mut a.proxies,0); resize(&mut a.shapes,len(&w.colliders)); resize(&mut a.motion,len(&w.bodies));
            for i in 0..len(&w.colliders) {
                let c: &AkPhysicsCollider = &w.colliders[i];
                if (c.flags & U32(3)) != 1 || !ak_physics_enabled(w.bodies[c.body]) || c.layer == 0 {
                    a.stamps[i].enabled = false; continue;
                }
                let proxy: AkPhysicsProxy = ak_flight_proxy(w,a,i);
                push(&mut a.proxies,proxy);
            }
            ak_physics_proxy_sort(&mut a.proxies);
            resize(&mut a.farthest,len(&a.proxies));
        }
        let mut far: USize = 0;
        if start > 0 { far = a.farthest[start-1]; }
        for i in start..len(&a.proxies) {
            let first: AkWorldPosition = a.proxies[far].high;
            let last: AkWorldPosition = a.proxies[i].high;
            if ak_physics_axis_before(first.cell.x,first.x,last.cell.x,last.x) { far = i; }
            a.farthest[i] = far;
            a.stamps[a.proxies[i].collider].slot = i;
        }
    }

    // Measure the chord on this convex shape only. An adjacent collider cannot become its exit.
    fn ak_flight_chord(shape: AkPhysicsShape, entry: AkVec3, dir: AkVec3) -> F32 {
        if !ak_pc_round(shape) {
            let box_: AkPhysicsBox = shape.box_;
            let start: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(entry,box_.center));
            let delta: AkVec3 = ak_pc_to_local(box_,dir);
            let mut exit: F32 = 1.0e9;
            for i in 0..3 {
                let v: F32 = ak_pc_component(delta,i);
                if abs(v) < 0.0000001 { continue; }
                let mut h: F32 = ak_pc_component(box_.extent,i);
                if v < 0.0 { h = -h; }
                exit = ak_pc_min(exit,(h-ak_pc_component(start,i))/v);
            }
            return ak_pc_max(0.0,exit);
        }
        let span: F32 = ak_geo_length(ak_geo_subtract(shape.b,shape.a))+2.0*shape.radius+0.001;
        let end: AkVec3 = ak_geo_add(entry,ak_geo_scale(dir,span));
        let back: AkPhysicsShapeHit = ak_pc_cast_round(shape,end,ak_geo_scale(dir,-span),0.0,1.0);
        if !back.hit { return 0.0; }
        return span*(1.0-back.time);
    }

    // A symmetric rigid body's free precession is a rotation about world angular momentum.
    // Split the aerodynamic torque around that exact drift so fast spin is not Euler-integrated.
    fn ak_rotor_advance(f: &mut AkFlight, p: AkWeaponProfile, before: AkVec3, gravity: AkVec3, dt: F32) -> Unit {
        if dt <= 0.0 { return; }
        let r: F32 = p.diameter*0.5;
        let cfg: AkRotor = p.rotor;
        let iz: F32 = 0.5*p.mass*r*r;
        let ix: F32 = p.mass*(3.0*r*r+cfg.length*cfg.length)/12.0;
        let area: F32 = 3.14159265*r*r;
        let air: AkVec3 = ak_geo_subtract(f.velocity,p.wind);
        let speed: F32 = ak_geo_length(air);
        let direction: AkVec3 = ak_geo_normalize(air,f.axis);
        let pressure: F32 = 0.5*p.air*speed*speed*area;
        let kick: F32 = cfg.align*pressure*cfg.length*dt*0.5;
        let half: AkVec3 = ak_geo_add(f.momentum,ak_geo_scale(ak_geo_cross(f.axis,direction),kick));
        let magnitude: F32 = ak_geo_length(half);
        if magnitude > 1.0e-18 {
            let axis: AkVec3 = ak_geo_scale(half,1.0/magnitude);
            f.axis = ak_geo_normalize(ak_geo_rotate(ak_geo_axis_angle(axis,magnitude*dt/ix),f.axis),f.axis);
        }
        let damp: F32 = 1.0/(1.0+cfg.damping*dt);
        f.momentum = ak_geo_scale(ak_geo_add(half,ak_geo_scale(ak_geo_cross(f.axis,direction),kick)),damp);
        let spin: F32 = ak_geo_dot(f.momentum,f.axis)/iz;
        if speed > 0.00001 {
            let turn: F32 = pressure*cfg.lift*ak_math_clamp(spin*r/speed,-1.0,1.0)*dt/(p.mass*speed);
            f.velocity = ak_geo_add(p.wind,ak_geo_rotate(ak_geo_axis_angle(f.axis,turn),air));
        }
        let gravity_half: AkVec3 = ak_geo_scale(gravity,dt*0.5*p.gravity);
        let u: AkVec3 = ak_geo_add(ak_geo_subtract(before,p.wind),gravity_half);
        let v: AkVec3 = ak_geo_subtract(air,gravity_half);
        let work: F32 = 0.5*p.mass*ak_pc_max(0.0,ak_geo_length_squared(u)-ak_geo_length_squared(v));
        let capacity: F32 = p.mass*cfg.specific*ak_heat_curve(0,f.kelvin)/ak_heat_curve(0,298.0);
        let convection: F32 = cfg.cooling*2.0*(area+3.14159265*r*cfg.length)*dt;
        f.kelvin = ak_pc_min(10000.0,298.0+((f.kelvin-298.0)*capacity+0.05*work)/(capacity+convection));
    }

    fn ak_cut_chord(v: &AkCutVolume, origin: AkVec3, dir: AkVec3) -> F32 {
        let mut cell: Array<I32,3> = zero<Array<I32,3>>();
        let mut inc: Array<I32,3> = zero<Array<I32,3>>();
        let mut next: Array<F32,3> = zero<Array<F32,3>>();
        let mut stride: Array<F32,3> = zero<Array<F32,3>>();
        let count: Array<USize,3> = array<Array<USize,3>>(v.nx,v.ny,v.nz);
        for j in 0..3 {
            let h: F32 = ak_pc_component(v.extent,j);
            let step: F32 = ak_pc_component(v.step,j);
            let x: F32 = ak_pc_component(origin,j);
            let d: F32 = ak_pc_component(dir,j);
            cell[j] = cast<I32>(ak_cut_index(x+step*d*0.0001,h,step,count[j]));
            next[j] = 1.0e30;
            if abs(d) < 0.0000001 { continue; }
            inc[j] = -1;
            let mut edge: I32 = cell[j];
            if d > 0.0 { inc[j] = 1; edge = edge+1; }
            next[j] = ak_pc_max(0.0,(cast<F32>(edge)*step-h-x)/d);
            stride[j] = step/abs(d);
        }
        let mut distance: F32 = 0.0;
        for i in 0..v.nx+v.ny+v.nz {
            if !ak_cut_cell(v,cell[0],cell[1],cell[2]) { break; }
            distance = ak_pc_min(next[0],ak_pc_min(next[1],next[2]));
            for j in 0..3 {
                if next[j] <= distance+0.0000001 { cell[j] = cell[j]+inc[j]; next[j] = next[j]+stride[j]; }
            }
        }
        return distance;
    }


    fn ak_flight_cast(w: &AkPhysicsWorld, a: &mut AkArsenal, f: &AkFlight, move_: AkVec3,
        offset: F32, dt: F32, layers: U32) -> AkFlightHit {
        let mut result: AkFlightHit = zero<AkFlightHit>();
        result.time = 1.0;
        a.casts = wrapping_add(a.casts,U64(1));
        let lo: AkWorldPosition = ak_world_add_offset(f.position,ak_geo_min(move_,zero<AkVec3>()),1024.0);
        let hi: AkWorldPosition = ak_world_add_offset(f.position,ak_geo_max(move_,zero<AkVec3>()),1024.0);
        let begin: USize = ak_flight_begin(&*a,lo);
        for j in begin..len(&a.proxies) {
            let p: AkPhysicsProxy = a.proxies[j];
            if ak_physics_axis_before(hi.cell.x,hi.x,p.low.cell.x,p.low.x) { break; }
            if ak_physics_axis_before(p.high.cell.x,p.high.x,lo.cell.x,lo.x) ||
                ak_physics_axis_before(hi.cell.y,hi.y,p.low.cell.y,p.low.y) || ak_physics_axis_before(p.high.cell.y,p.high.y,lo.cell.y,lo.y) ||
                ak_physics_axis_before(hi.cell.z,hi.z,p.low.cell.z,p.low.z) || ak_physics_axis_before(p.high.cell.z,p.high.z,lo.cell.z,lo.z) { continue; }
            let i: USize = p.collider;
            let c: AkPhysicsCollider = w.colliders[i];
            if (c.layer & layers) == 0 { continue; }
            let b: AkPhysicsBody = w.bodies[c.body];
            if b.entity.index == f.owner.index && b.entity.generation == f.owner.generation { continue; }
            let v: AkVec3 = a.motion[c.body];
            let start: AkVec3 = ak_geo_subtract(ak_world_relative(f.position,b.position,1024.0),ak_geo_scale(v,offset));
            let relative: AkVec3 = ak_geo_subtract(move_,ak_geo_scale(v,dt));
            let mut shape: AkPhysicsShape = a.shapes[i];
            a.narrow = wrapping_add(a.narrow,U64(1));
            let mut hit: AkPhysicsShapeHit = zero<AkPhysicsShapeHit>();
            if c.cut != 0 { hit = ak_cut_cast(w,b,c,zero<AkVec3>(),start,relative,0.0,result.time,&mut shape); }
            else { hit = ak_pc_cast(shape,start,relative,0.0,result.time); }
            if !hit.hit || (result.hit && hit.time == result.time && i >= result.collider) { continue; }
            if hit.time <= 0.000001 {
                let mut known: Bool = false;
                for k in 0..f.count {
                    if f.inside[k] == i && f.generation[k] == b.entity.generation { known = true; break; }
                }
                if known { continue; }
            }
            let entry: AkVec3 = ak_geo_add(start,ak_geo_scale(relative,hit.time));
            let axis: AkVec3 = ak_geo_normalize(relative,AkVec3(0.0,0.0,1.0));
            let mut path: F32 = ak_flight_chord(shape,entry,axis);
            if c.cut != 0 && w.cuts[c.cut-1].remaining != w.cuts[c.cut-1].initial {
                path = ak_cut_chord(&w.cuts[c.cut-1],ak_cut_inverse(b.rotation,entry),ak_cut_inverse(b.rotation,axis));
            }
            result = AkFlightHit(true,i,b.entity,hit.time,hit.normal,path);
        }
        return result;
    }

    // The response is a game work budget, independent of the frame duration.
    // Resistance is paid once per chord. HP and armor are resolved later by GAME4.
    fn ak_flight_response(c: AkPhysicsCollider, p: AkWeaponProfile, f: &AkFlight, hit: AkFlightHit) -> AkImpactResult {
        let v2: F32 = ak_geo_length_squared(f.velocity);
        let energy: F32 = 0.5*p.mass*v2;
        let d: AkVec3 = ak_geo_normalize(f.velocity,AkVec3(0.0,0.0,1.0));
        let mut r: AkImpactResult = AkImpactResult(1,d,0.0,energy,hit.path,0.0);
        let b: AkBarrier = c.barrier;
        if energy <= 0.0 { return r; }
        if b.preset == 0 {
            let vn: F32 = ak_geo_dot(f.velocity,hit.normal);
            if f.bounces < p.bounces && c.material.restitution > 0.0 && vn < 0.0 && vn*vn < 0.16*v2 {
                let reflected: AkVec3 = ak_geo_subtract(f.velocity,ak_geo_scale(hit.normal,(1.0+c.material.restitution)*vn));
                let keep: F32 = 0.5*p.mass*ak_geo_length_squared(reflected)*(1.0-0.25*ak_math_saturate(c.material.friction));
                if keep > 0.5*p.mass {
                    r.direction = ak_geo_normalize(reflected,d); r.retained = ak_pc_min(energy,keep);
                    r.spent = energy-r.retained; r.code = 3;
                }
            }
            return r;
        }
        let incidence: F32 = ak_math_saturate(abs(ak_geo_dot(d,hit.normal)));
        if b.thickness > 0.0 { r.path = b.thickness/ak_pc_max(incidence,0.001); }
        let area: F32 = 0.78539816*p.diameter*p.diameter;
        let strength: F32 = b.strength*1.0e6*(1.0-0.85*b.wear);
        let path: F32 = ak_pc_max(0.000001,r.path);
        let swept: F32 = area*path;
        let work: F32 = swept*(strength+0.5*c.material.density*v2*b.dissipation);
        let stiffness: F32 = b.modulus*1.0e9;
        let elastic: F32 = ak_math_saturate(sqrt(strength/stiffness)*b.sound/ak_pc_max(1.0,sqrt(v2)));
        let grazing: F32 = ak_pc_min(0.48,elastic*(1.0-b.loss));
        if work >= energy && f.bounces < p.bounces && incidence < grazing && b.loss < 1.0 &&
            ak_geo_dot(d,hit.normal) < 0.0 {
            r.direction = ak_geo_normalize(ak_geo_subtract(d,ak_geo_scale(hit.normal,2.0*ak_geo_dot(d,hit.normal))),d);
            r.retained = energy*(1.0-b.loss)*(1.0-incidence*incidence);
            r.code = 3;
        } else if work < energy && f.passes < p.passes {
            r.retained = energy-work;
            r.code = 2;
        }
        if r.retained <= 0.5*p.mass { r.code = 1; r.retained = 0.0; }
        r.spent = ak_pc_max(0.0,energy-r.retained);
        let strain: F32 = ak_pc_min(1.0,r.spent/ak_pc_max(0.000001,swept*stiffness));
        r.wear = ak_math_saturate(strain*path/b.deformation);
        return r;
    }

    // Return the nearest point of solid material in the body's frame, including holes.
    fn ak_blast_near(shape: AkPhysicsShape, source: AkVec3) -> AkVec3 {
        if ak_pc_round(shape) {
            let axis: AkVec3 = ak_pc_segment_point(source,shape.a,shape.b);
            let d: AkVec3 = ak_geo_subtract(source,axis);
            let n: F32 = ak_geo_length(d);
            if n <= shape.radius { return source; }
            return ak_geo_add(axis,ak_geo_scale(d,shape.radius/n));
        }
        let box_: AkPhysicsBox = shape.box_;
        let q: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(source,box_.center));
        return ak_geo_add(box_.center,ak_pc_from_local(box_,ak_pc_closest_box(q,box_.extent)));
    }

    fn ak_blast_overlap(p: AkPhysicsProxy, lo: AkWorldPosition, hi: AkWorldPosition) -> Bool {
        return !ak_physics_axis_before(p.high.cell.x,p.high.x,lo.cell.x,lo.x) &&
            !ak_physics_axis_before(hi.cell.y,hi.y,p.low.cell.y,p.low.y) && !ak_physics_axis_before(p.high.cell.y,p.high.y,lo.cell.y,lo.y) &&
            !ak_physics_axis_before(hi.cell.z,hi.z,p.low.cell.z,p.low.z) && !ak_physics_axis_before(p.high.cell.z,p.high.z,lo.cell.z,lo.z);
    }

    // One shield test per receiver. Several overlapping boxes of one wall do not multiply its protection.
    fn ak_blast_cover(w: &AkPhysicsWorld, a: &AkArsenal, origin: AkWorldPosition, ray: AkVec3, skip: USize, layers: U32) -> F32 {
        if ak_geo_length_squared(ray) < 0.000001 { return 1.0; }
        let lo: AkWorldPosition = ak_world_add_offset(origin,ak_geo_min(ray,zero<AkVec3>()),1024.0);
        let hi: AkWorldPosition = ak_world_add_offset(origin,ak_geo_max(ray,zero<AkVec3>()),1024.0);
        let mut pass: F32 = 1.0;
        for i in ak_flight_begin(a,lo)..len(&a.proxies) {
            let proxy: AkPhysicsProxy = a.proxies[i];
            if ak_physics_axis_before(hi.cell.x,hi.x,proxy.low.cell.x,proxy.low.x) { break; }
            if !ak_blast_overlap(proxy,lo,hi) { continue; }
            let c: AkPhysicsCollider = w.colliders[proxy.collider];
            if c.body == skip || (c.flags & U32(7)) != 1 || (c.layer & layers) == 0 { continue; }
            let b: AkPhysicsBody = w.bodies[c.body];
            let local: AkVec3 = ak_world_relative(origin,b.position,1024.0);
            let mut selected: AkPhysicsShape = zero<AkPhysicsShape>();
            let h: AkPhysicsShapeHit = ak_cut_cast(w,b,c,zero<AkVec3>(),local,ray,0.0,0.9998,&mut selected);
            if !h.hit || h.time >= 0.9998 { continue; }
            let mut style: U32 = c.fracture.style;
            if style == 0 && c.barrier.preset != 0 { style = ak_break_default(c.barrier.preset).style; }
            if style == 9 { continue; }
            let mut transmission: F32 = 0.0;
            if style == 4 { transmission = 0.54; }
            else if style == 2 || style == 7 { transmission = 0.22; }
            else if style == 5 || style == 8 { transmission = 0.32; }
            else if c.fracture.cells > 0 { transmission = 0.06; }
            pass = ak_pc_min(pass,transmission+(1.0-transmission)*c.barrier.wear*0.65);
            if pass == 0.0 { break; }
        }
        return pass;
    }

    fn ak_blast_collect(w: &AkPhysicsWorld, a: &mut AkArsenal, owner: AkEntityId, origin: AkWorldPosition,
        radius: F32, normal: AkVec3, layers: U32) -> Unit {
        resize(&mut a.receivers,0);
        resize(&mut a.nearest,len(&w.bodies));
        for j in 0..len(&a.nearest) { a.nearest[j] = 0; }
        if !(radius > 0.0) || !is_finite(radius) || layers == 0 { return; }
        let extent: AkVec3 = AkVec3(radius,radius,radius);
        let hi: AkWorldPosition = ak_world_add_offset(origin,extent,1024.0);
        let lo: AkWorldPosition = ak_world_add_offset(origin,ak_geo_scale(extent,-1.0),1024.0);
        let begin: USize = ak_flight_begin(&*a,lo);
        for j in begin..len(&a.proxies) {
            let proxy: AkPhysicsProxy = a.proxies[j];
            if ak_physics_axis_before(hi.cell.x,hi.x,proxy.low.cell.x,proxy.low.x) { break; }
            if !ak_blast_overlap(proxy,lo,hi) { continue; }
            let c: AkPhysicsCollider = w.colliders[proxy.collider];
            if (c.flags & U32(7)) != 1 || (c.layer & layers) == 0 { continue; }
            let b: AkPhysicsBody = w.bodies[c.body];
            let q: AkVec3 = ak_world_relative(origin,b.position,1024.0);
            let old: USize = a.nearest[c.body];
            let mut gap: F32 = radius;
            if old != 0 { gap = a.receivers[old-1].distance; }
            let mut touch: AkVec3 = zero<AkVec3>();
            let mut found: Bool = false;
            for k in 0..ak_cut_count(w,c) {
                let part: AkPhysicsShape = ak_cut_shape(w,b,c,k,zero<AkVec3>());
                let p: AkVec3 = ak_blast_near(part,q);
                let d: F32 = ak_geo_length(ak_geo_subtract(p,q));
                if d < gap { gap = d; touch = p; found = true; }
            }
            if !found { continue; }
            let point: AkWorldPosition = ak_world_add_offset(b.position,touch,1024.0);
            let away: AkVec3 = ak_geo_normalize(ak_geo_scale(q,-1.0),normal);
            let dir: AkVec3 = ak_geo_normalize(ak_geo_subtract(touch,q),away);
            let n: AkVec3 = ak_geo_normalize(ak_geo_subtract(q,touch),ak_geo_scale(dir,-1.0));
            let hit: AkBlastContact = AkBlastContact(owner,b.entity,proxy.collider,point,n,dir,zero<AkVec3>(),0.0,gap);
            if old == 0 {
                push(&mut a.receivers,hit); a.nearest[c.body] = len(&a.receivers);
            } else { a.receivers[old-1] = hit; }
        }
    }

    // Only the closest collision fragments need secondary impulses. Keep the 96-body limit
    // and cap cover queries independently of how many visual splinters the effect produced.
    fn ak_blast_chips(s: &mut AkScene, g: &mut AkGameState, origin: AkWorldPosition, p: AkWeaponProfile) -> Unit {
        if s.world.grains.rubble.enabled && p.layers != 0 && p.blast > 0.0 {
            ak_rubble_pulse(&mut s.world.grains.rubble,origin,p.blast,p.layers);
        }
        if len(&s.world.pieces) == 0 || p.layers == 0 { return; }
        resize(&mut g.arsenal.chip_layers,len(&s.physics.bodies));
        for i in 0..len(&s.physics.bodies) { g.arsenal.chip_layers[i] = 0; }
        for i in 0..len(&s.physics.colliders) {
            let c: &AkPhysicsCollider = &s.physics.colliders[i];
            g.arsenal.chip_layers[c.body] = g.arsenal.chip_layers[c.body] | c.layer;
        }
        let mut slots: Array<USize,32> = zero<Array<USize,32>>();
        let mut keys: Array<F32,32> = zero<Array<F32,32>>();
        let mut count: USize = 0;
        for i in 0..len(&s.world.pieces) {
            let item: &AkPiece = &s.world.pieces[i];
            if item.flags == 0 || (item.flags == 2 && g.arsenal.fracture.physical >= 96) { continue; }
            let d2: F32 = ak_geo_length_squared(ak_world_relative(item.origin,origin,1024.0));
            if d2 >= p.blast*p.blast || (count == 32 && d2 >= keys[31]) { continue; }
            let body: USize = ak_physics_body_slot(&s.physics,item.source);
            if body < len(&s.physics.bodies) {
                if (g.arsenal.chip_layers[body] & p.layers) == 0 { continue; }
            } else if (p.layers & U32(1)) == 0 { continue; }
            let mut j: USize = count;
            if j == 32 { j = 31; } else { count = count+1; }
            while j > 0 && keys[j-1] > d2 { keys[j] = keys[j-1]; slots[j] = slots[j-1]; j = j-1; }
            keys[j] = d2; slots[j] = i;
        }
        for j in 0..count {
            let item: &mut AkPiece = &mut s.world.pieces[slots[j]];
            if item.flags == 2 && g.arsenal.fracture.physical >= 96 { continue; }
            let ray: AkVec3 = ak_world_relative(item.origin,origin,1024.0);
            let pass: F32 = ak_blast_cover(&s.physics,&g.arsenal,origin,ray,len(&s.physics.bodies),p.layers);
            let fade: F32 = 1.0-sqrt(keys[j])/p.blast;
            let kick: F32 = 9.0*fade*fade*pass;
            if kick < 0.25 { continue; }
            if item.flags == 2 {
                item.flags = 1;
                g.arsenal.fracture.physical = g.arsenal.fracture.physical+1;
                if g.arsenal.fracture.sleeping > 0 { g.arsenal.fracture.sleeping = g.arsenal.fracture.sleeping-1; }
                g.arsenal.impacts.reawakened = wrapping_add(g.arsenal.impacts.reawakened,U64(1));
            }
            let dir: AkVec3 = ak_geo_normalize(ray,AkVec3(0.0,1.0,0.0));
            item.velocity = ak_character_limit(ak_geo_add(item.velocity,ak_geo_scale(dir,kick)),30.0);
            item.spin = ak_character_limit(ak_geo_add(item.spin,ak_geo_scale(ak_geo_cross(dir,AkVec3(0.0,1.0,0.0)),kick)),22.0);
            g.arsenal.impacts.kicked = wrapping_add(g.arsenal.impacts.kicked,U64(1));
        }
    }

    // Weapon blasts use a surface distance and material cover. Scripted GAME4 radial damage keeps its contract.
    // Real colliders keep precedence on a tie. High indices are transient
    // vegetation links, translated into stable keys only for pierced surfaces.
    fn ak_timber_token(live: &AkFoliage, id: USize) -> USize {
        let s: &AkLivingStem = &live.grid.plants[id];
        let k: AkStemKey = ak_stem_key(&live.grid.tiles[s.tile],s.tag);
        return 2147483648+ak_stem_hash(k,2147483648);
    }

    fn ak_timber_cast(live: &AkFoliage, f: &AkFlight, delta: AkVec3, radius: F32, limit: AkFlightHit) -> AkFlightHit {
        let mut result: AkFlightHit = limit;
        if live.grid.timber == 0.0 { return result; }
        let pad: F32 = live.grid.crowns+live.grid.timber+radius;
        let ray: AkVec3 = ak_geo_scale(delta,limit.time);
        let mut q: AkStemScan = ak_stem_scan(&live.grid,f.position,ray,pad,true);
        let axis: AkVec3 = ak_geo_normalize(delta,AkVec3(0.0,0.0,1.0));
        while true {
            let link: USize = ak_stem_next(&live.grid,&mut q);
            if link == 0 { break; }
            let id: USize = link-1;
            let s: &AkLivingStem = &live.grid.plants[id];
            let base: AkVec3 = ak_world_relative(s.rest.position,f.position,1024.0);
            let near: AkVec3 = ak_pc_segment_point(base,zero<AkVec3>(),ray);
            let reach: F32 = s.height+pad;
            if ak_geo_length_squared(ak_geo_subtract(base,near)) > reach*reach { continue; }
            let key: AkStemKey = live.grid.tiles[s.tile].key;
            let broken: Bool = ak_stem_broken(live,id);
            let mut count: USize = s.count;
            if count == 0 { count = 1; }
            if broken { count = 2; }
            let mut paid: Bool = false;
            if f.count != 0 {
                let token: USize = ak_timber_token(live,id);
                for i in 0..f.count {
                    if f.inside[i] == token && f.generation[i] == key.generation { paid = true; break; }
                }
            }
            for k in 0..count {
                let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
                if s.count == 0 || broken { shape = ak_timber_shape(s,f.position,broken,k); }
                else { shape = ak_stem_branch(&live.grid,id,f.position,k); }
                shape.radius = shape.radius+radius;
                let hit: AkPhysicsShapeHit = ak_pc_cast_round(shape,zero<AkVec3>(),delta,0.0,result.time);
                if !hit.hit || (result.hit && hit.time >= result.time) || (paid && hit.time <= 0.000001) { continue; }
                let path: F32 = ak_flight_chord(shape,ak_geo_scale(delta,hit.time),axis);
                result = AkFlightHit(true,2147483648+id,AkEntityId(key.owner,key.generation),hit.time,hit.normal,ak_pc_max(0.00001,path-2.0*radius));
            }
        }
        return result;
    }

    fn ak_timber_blast(live: &mut AkFoliage, w: &AkPhysicsWorld, a: &AkArsenal, origin: AkWorldPosition, p: AkWeaponProfile) -> Unit {
        let mut q: AkStemScan = ak_stem_scan(&live.grid,origin,zero<AkVec3>(),p.blast+live.grid.radius,false);
        live.stats.blasts = wrapping_add(live.stats.blasts,U64(1));
        while true {
            let link: USize = ak_stem_next(&live.grid,&mut q);
            if link == 0 { break; }
            let id: USize = link-1;
            let wood: Bool = live.grid.plants[id].tag.family == 7;
            if wood && ak_stem_broken(&*live,id) { continue; }
            let root: AkVec3 = ak_world_relative(live.grid.plants[id].rest.position,origin,1024.0);
            let ray: AkVec3 = AkVec3(root.x,ak_math_clamp(0.0,root.y,root.y+live.grid.plants[id].height),root.z);
            let d: F32 = ak_pc_max(0.0,ak_geo_length(ray)-live.grid.plants[id].width);
            if d >= p.blast { continue; }
            let fade: F32 = 1.0-d/p.blast;
            let dir: AkVec3 = ak_stem_unit(ray,live.grid.tiles[live.grid.plants[id].tile].config.axis);
            let weight: F32 = fade*fade*ak_blast_cover(w,a,origin,ray,len(&w.bodies),p.layers);
            if weight <= 0.0 { continue; }
            if wood {
                ak_stem_damage(live,id,600.0*p.blast*weight,dir);
            } else {
                let strength: F32 = weight*live.grid.plants[id].compliance;
                ak_stem_wake(&mut live.grid,id,ak_geo_scale(dir,1.4*strength),ak_geo_scale(dir,15.0*strength));
            }
        }
    }

    fn ak_blast_apply(s: &mut AkScene, g: &mut AkGameState, owner: AkEntityId, p: AkWeaponProfile, h: AkBlastContact,
        direct: USize, gain: F32) -> Unit {
        let c: AkPhysicsCollider = s.physics.colliders[h.collider];
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        if b.kind == 2 && ak_physics_fracturable(b) { ak_body_vector(&mut s.physics,c.body,3,h.velocity); }
        if c.fracture.cells != 0 && ak_physics_fracturable(b) && h.collider != direct && h.weight > 0.001 {
            let energy: F32 = (600.0*p.blast)*h.weight;
            if energy >= c.fracture.threshold || c.fracture.heat > 0.0 {
                ak_cut_queue(&mut g.arsenal,AkStrike(h.collider,h.point,h.direction,h.normal,energy,1));
            }
        }
        let at: USize = cast<USize>(h.target.index)-1;
        if p.power > 0.0 && s.world.entities[at].health.maximum > 0.0 &&
            !ak_damage_queue(&mut g.damage,ak_damage_direct(owner,h.target,3,p.power*gain)) {
            g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1));
        }
        if g.arsenal.capture_shots && len(&g.arsenal.pulses) < 4096 { push(&mut g.arsenal.pulses,h); }
        g.arsenal.impacts.affected = wrapping_add(g.arsenal.impacts.affected,U64(1));
    }

    fn ak_weapon_blast(s: &mut AkScene, g: &mut AkGameState, owner: AkEntityId, p: AkWeaponProfile,
        point: AkWorldPosition, normal: AkVec3, direct: USize) -> Unit {
        if p.blast <= 0.0 { return; }
        let origin: AkWorldPosition = ak_world_add_offset(point,ak_geo_scale(normal,ak_pc_min(0.012,p.blast*0.01)),1024.0);
        if s.world.foliage.active && (p.layers & 1) != 0 { ak_timber_blast(&mut s.world.foliage,&s.physics,&g.arsenal,origin,p); }
        ak_blast_collect(&s.physics,&mut g.arsenal,owner,origin,p.blast,normal,p.layers);
        g.arsenal.impacts.blasts = wrapping_add(g.arsenal.impacts.blasts,U64(1));
        for i in 0..len(&g.arsenal.receivers) {
            let mut h: AkBlastContact = g.arsenal.receivers[i];
            let c: AkPhysicsCollider = s.physics.colliders[h.collider];
            let b: AkPhysicsBody = s.physics.bodies[c.body];
            let ray: AkVec3 = ak_world_relative(h.point,origin,1024.0);
            let cover: F32 = ak_blast_cover(&s.physics,&g.arsenal,origin,ray,c.body,p.layers);
            if cover < 1.0 { g.arsenal.impacts.covered = wrapping_add(g.arsenal.impacts.covered,U64(1)); }
            if cover == 0.0 { continue; }
            let fade: F32 = 1.0-h.distance/p.blast;
            h.weight = fade*fade*cover;
            let shape: AkPhysicsShape = g.arsenal.shapes[h.collider];
            let v: AkVec3 = ak_pc_to_local(shape.box_,h.direction);
            let e: AkVec3 = c.extent;
            let mut area: F32 = 4.0*(abs(v.x)*e.y*e.z+abs(v.y)*e.x*e.z+abs(v.z)*e.x*e.y);
            if ak_pc_round(shape) {
                area = 3.14159265*c.radius*c.radius;
                if c.kind == 3 {
                    let line: AkVec3 = ak_geo_subtract(shape.b,shape.a);
                    area = area+2.0*c.radius*ak_geo_length(ak_geo_cross(line,h.direction));
                }
            }
            let dv: F32 = ak_pc_min(12.0,h.weight*area*820.0/ak_pc_max(1.0,b.mass));
            h.velocity = ak_geo_scale(h.direction,dv);
            ak_blast_apply(s,g,owner,p,h,direct,fade*cover);
        }
        ak_blast_chips(s,g,origin,p);
        if p.power <= 0.0 || (p.layers & U32(1)) == 0 { return; }
        for i in 0..len(&g.damage.members) {
            let slot: USize = g.damage.members[i];
            let id: AkEntityId = ak_pool_id(&s.world,slot);
            if !ak_life_active(&s.world.entities[slot]) || ak_physics_body_slot(&s.physics,id) < len(&s.physics.bodies) { continue; }
            let ray: AkVec3 = ak_world_relative(ak_ecs_position(&s.world.entities[slot]),origin,1024.0);
            let d: F32 = ak_geo_length(ray);
            if d >= p.blast { continue; }
            let gain: F32 = ak_blast_cover(&s.physics,&g.arsenal,origin,ray,len(&s.physics.bodies),p.layers);
            if gain > 0.0 && !ak_damage_queue(&mut g.damage,ak_damage_direct(owner,id,3,p.power*(1.0-d/p.blast)*gain)) {
                g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1));
            }
        }
    }


    fn ak_flight_impact(s: &mut AkScene, g: &mut AkGameState, f: &mut AkFlight, p: AkWeaponProfile,
        hit: AkFlightHit) -> U32 {
        let timber: Bool = hit.collider >= 2147483648;
        let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
        if timber {
            let wood: AkSolidProfile = ak_solid_profile(2);
            c.barrier = AkBarrier(2,wood.sound,wood.strength,wood.modulus,wood.loss,wood.deformation,0.3,0.0,0.0);
            c.material.density = wood.density; c.material.friction = wood.friction; c.material.restitution = wood.restitution;
        } else { c = s.physics.colliders[hit.collider]; }
        if c.cut != 0 { c.barrier.strength = c.barrier.strength*(1.0-0.85*ak_cut_softness(&s.physics,c,f.position)); }
        let r: AkImpactResult = ak_flight_response(c,p,&*f,hit);
        let next: AkVec3 = ak_geo_scale(r.direction,sqrt(2.0*r.retained/p.mass));
        let impulse: AkVec3 = ak_geo_scale(ak_geo_subtract(f.velocity,next),p.mass);
        return ak_flight_apply(s,g,f,p,hit,c,r,next,impulse,false);
    }

    // Apply accepted hits in launch order. Compute already resolved contact
    // energy, material response, trajectories and exposure on one snapshot.
    fn ak_flight_apply(s: &mut AkScene, g: &mut AkGameState, f: &mut AkFlight, p: AkWeaponProfile, hit: AkFlightHit,
        c: AkPhysicsCollider, r: AkImpactResult, next: AkVec3, impulse: AkVec3, computed: Bool) -> U32 {
        let timber: Bool = hit.collider >= 2147483648;
        if !timber { ak_body_vector(&mut s.physics,c.body,2,impulse); }
        let mut transfer: F32 = r.spent;
        if p.rotor.length != 0.0 {
            let heat: F32 = 0.08*transfer;
            transfer = transfer-heat;
            if !computed {
                f.kelvin = ak_pc_min(10000.0,f.kelvin+heat*ak_heat_curve(0,298.0)/(p.mass*p.rotor.specific*ak_heat_curve(0,f.kelvin)));
                f.momentum = ak_geo_subtract(f.momentum,ak_geo_scale(ak_geo_cross(f.axis,impulse),0.5*p.rotor.length));
            }
        }
        if timber {
            s.world.foliage.stats.shots = wrapping_add(s.world.foliage.stats.shots,U64(1));
            ak_stem_damage(&mut s.world.foliage,hit.collider-2147483648,transfer,f.velocity);
        } else if c.fracture.cells != 0 {
            let incoming: AkVec3 = ak_geo_normalize(f.velocity,AkVec3(0.0,0.0,1.0));
            ak_cut_queue(&mut g.arsenal,AkStrike(hit.collider,f.position,incoming,hit.normal,transfer,r.code));
        }
        f.velocity = next;
        if r.code == 2 {
            g.arsenal.pierced = wrapping_add(g.arsenal.pierced,U64(1));
            f.inside[f.count] = hit.collider; f.generation[f.count] = hit.id.generation;
            if timber { f.inside[f.count] = ak_timber_token(&s.world.foliage,hit.collider-2147483648); }
            f.count = f.count+1; f.passes = f.passes+1;
        }
        if r.code == 3 {
            g.arsenal.bounced = wrapping_add(g.arsenal.bounced,U64(1));
            f.bounces = f.bounces+1;
            f.position = ak_world_add_offset(f.position,ak_geo_scale(hit.normal,0.00005),1024.0);
        }
        if !timber && c.barrier.preset != 0 {
            s.physics.colliders[hit.collider].barrier.wear = ak_math_saturate(c.barrier.wear+r.wear);
        }
        g.arsenal.hits = wrapping_add(g.arsenal.hits,U64(1));
        if ak_ecs_row(&s.world,f.owner) != 0 {
            let m: &mut AkMagazine = &mut s.world.magazines[cast<USize>(f.owner.index)-1];
            m.last = r.code; m.material = c.barrier.preset; m.distance = f.distance;
            m.spent = r.spent; m.remaining = r.retained; m.path = r.path;
            ak_weapon_note(g,f.owner,hit.id,r.code,c.barrier.preset,r.spent,f.position,hit.normal);
        }
        let amount: F32 = p.power*ak_math_saturate(r.spent/(0.5*p.mass*p.speed*p.speed));
        if !timber && amount > 0.0 && s.world.entities[cast<USize>(hit.id.index)-1].health.maximum > 0.0 &&
            !ak_damage_queue(&mut g.damage,ak_damage_direct(f.owner,hit.id,p.kind,amount)) {
            g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1));
        }
        if !computed && r.code == 1 && p.blast > 0.0 { ak_weapon_blast(s,g,f.owner,p,f.position,hit.normal,hit.collider); }
        return r.code;
    }

    // Split gravity around the exact quadratic drag decay in a constant wind field.
    fn ak_flight_velocity(p: AkWeaponProfile, v: AkVec3, gravity: AkVec3, dt: F32) -> AkVec3 {
        let half: AkVec3 = ak_geo_scale(gravity,dt*0.5*p.gravity);
        let relative: AkVec3 = ak_geo_subtract(ak_geo_add(v,half),p.wind);
        let decay: F32 = 0.39269908*p.air*p.drag*p.diameter*p.diameter*ak_geo_length(relative)*dt/p.mass;
        return ak_geo_add(ak_geo_add(ak_geo_scale(relative,1.0/(1.0+decay)),p.wind),half);
    }

    // Matrix range is distance along a horizontal +Z launch, using the same midpoint step as live flight.
    fn ak_flight_sample(p: AkWeaponProfile, distance: F32, gravity: AkVec3) -> AkFlight {
        let mut f: AkFlight = zero<AkFlight>();
        if !is_finite(distance) || distance < 0.0 || distance > p.range || p.mass <= 0.0 { return move f; }
        f.axis = AkVec3(0.0,0.0,1.0); f.kelvin = 298.0;
        f.velocity = ak_geo_scale(f.axis,p.speed);
        if distance == 0.0 || p.instant != 0 { f.distance = distance; return move f; }
        if p.rotor.length > 0.0 { f.momentum = ak_geo_scale(f.axis,0.78539816*p.mass*p.diameter*p.diameter*p.rotor.rate); }
        let dt: F32 = 1.0/60.0;
        for i in 0..3600 {
            let before: AkVec3 = f.velocity;
            let mid: AkVec3 = ak_flight_velocity(p,before,gravity,dt*0.5);
            let length: F32 = ak_geo_length(mid)*dt;
            let left: F32 = distance-f.distance;
            if !is_finite(length) { break; }
            let mut step: F32 = dt;
            if length >= left && length > 0.0 { step = dt*(left/length); }
            f.velocity = ak_flight_velocity(p,before,gravity,step);
            if p.rotor.length > 0.0 { ak_rotor_advance(&mut f,p,before,gravity,step); }
            f.age = f.age+step;
            if length >= left { f.distance = distance; return move f; }
            f.distance = f.distance+length;
        }
        return zero<AkFlight>();
    }

    fn ak_flight_step(s: &mut AkScene, g: &mut AkGameState, f: &mut AkFlight, dt: F32) -> Bool {
        let p: AkWeaponProfile = s.world.entities[cast<USize>(f.owner.index)-1].weapon;
        let gravity: AkVec3 = s.physics.config.gravity;
        let mut offset: F32 = f.delay;
        f.delay = 0.0;
        let mut left: F32 = ak_pc_max(0.0,dt-offset);
        if p.instant != 0 { left = 0.0; }
        for i in 0..17 {
            let room: F32 = p.range-f.distance;
            if room <= 0.000001 || f.age >= 60.0 { return false; }
            let mut interval: F32 = left;
            let mut reaches_limit: Bool = false;
            let mut move_: AkVec3 = ak_geo_scale(ak_geo_normalize(f.velocity,AkVec3(0.0,0.0,1.0)),room);
            if p.instant == 0 {
                if left <= 0.0000001 { return true; }
                let mid: AkVec3 = ak_flight_velocity(p,f.velocity,gravity,left*0.5);
                move_ = ak_geo_scale(mid,left);
                let length: F32 = ak_geo_length(move_);
                if !is_finite(length) { return false; }
                if length >= room { reaches_limit = true; interval = left*(room/length); move_ = ak_geo_scale(move_,room/length); }
            }
            let mut hit: AkFlightHit = ak_flight_cast(&s.physics,&mut g.arsenal,&*f,move_,offset,interval,p.layers);
            if s.world.foliage.active && (p.layers & 1) != 0 {
                hit = ak_timber_cast(&s.world.foliage,&*f,move_,0.5*p.diameter,hit);
            }
            let step: F32 = interval*hit.time;
            let before: AkWorldPosition = f.position;
            let travel: AkVec3 = ak_geo_scale(move_,hit.time);
            f.position = ak_world_add_offset(before,travel,1024.0);
            if !ak_world_is_finite(f.position) { return false; }
            f.distance = f.distance+ak_geo_length(travel);
            if p.instant == 0 {
                let initial: AkVec3 = f.velocity;
                f.velocity = ak_flight_velocity(p,f.velocity,gravity,step);
                if p.rotor.length > 0.0 { ak_rotor_advance(f,p,initial,gravity,step); }
                f.age = f.age+step; left = left-step; offset = offset+step;
            }
            let mut code: U32 = 0;
            if hit.hit { code = ak_flight_impact(s,g,f,p,hit); }
            if p.rotor.length > 0.0 {
                g.arsenal.fracture.temperature = f.kelvin;
                g.arsenal.fracture.rotation = ak_geo_dot(f.axis,f.momentum)/(0.78539816*p.mass*p.diameter*p.diameter);
            }
            if p.tracer > 0.0 && len(&s.world.tracers) < 4096 {
                push(&mut s.world.tracers,AkShotPath(before,f.position,p.tracer,0.06,code));
            }
            if code == 1 { return false; }
            if !hit.hit { return p.instant == 0 && !reaches_limit && f.distance < p.range && f.age < 60.0; }
        }
        return false;
    }

    // Sweep finite-size projectiles over their common interval. Keep the relative
    // calculation in a local cell, even when both bodies cross a cell boundary.
    fn ak_round_time(a: AkFlight, b: AkFlight, x: AkRoundSweep, y: AkRoundSweep) -> F32 {
        if (x.layers & y.layers) == 0 { return -1.0; }
        let start: F32 = ak_pc_max(a.delay,b.delay);
        let end: F32 = ak_pc_min(x.end_,y.end_);
        if start >= end { return -1.0; }
        let delta: AkVec3 = ak_geo_add(ak_world_relative(b.position,a.position,1024.0),
            ak_geo_subtract(ak_geo_scale(y.speed,start-b.delay),ak_geo_scale(x.speed,start-a.delay)));
        let v: AkVec3 = ak_geo_subtract(y.speed,x.speed);
        let vx: F64 = cast<F64>(v.x); let vy: F64 = cast<F64>(v.y); let vz: F64 = cast<F64>(v.z);
        let dx: F64 = cast<F64>(delta.x); let dy: F64 = cast<F64>(delta.y); let dz: F64 = cast<F64>(delta.z);
        let closing: F64 = -(vx*dx+vy*dy+vz*dz);
        if closing <= 0.0 { return -1.0; }
        let radius: F64 = cast<F64>(x.radius+y.radius);
        let c: F64 = dx*dx+dy*dy+dz*dz-radius*radius;
        if c <= 0.0 {
            if a.owner.index == b.owner.index && a.bounces == 0 && b.bounces == 0 { return -1.0; }
            return start;
        }
        let det: F64 = closing*closing-(vx*vx+vy*vy+vz*vz)*c;
        if det <= 0.0 { return -1.0; }
        let time: F64 = c/(closing+sqrt(det));
        if time >= cast<F64>(end-start) { return -1.0; }
        return start+cast<F32>(time);
    }

    fn ak_round_sweeps(s: &AkScene, a: &mut AkArsenal, dt: F32) -> Unit {
        resize(&mut a.rounds,0);
        resize(&mut a.sweeps,len(&a.flights));
        for i in 0..len(&a.flights) {
            let f: AkFlight = a.flights[i];
            let p: AkWeaponProfile = s.world.entities[cast<USize>(f.owner.index)-1].weapon;
            if p.instant != 0 || f.bounces >= p.bounces || f.delay >= dt || p.range <= f.distance || f.age >= 60.0 { continue; }
            let v: AkVec3 = ak_flight_velocity(p,f.velocity,s.physics.config.gravity,(dt-f.delay)*0.5);
            let duration: F32 = ak_pc_min(dt-f.delay,(p.range-f.distance)/ak_pc_max(0.000001,ak_geo_length(v)));
            let span: AkVec3 = ak_geo_scale(v,duration);
            let r: F32 = 0.5*p.diameter;
            let pad: AkVec3 = AkVec3(r,r,r);
            let lo: AkVec3 = ak_geo_subtract(ak_geo_min(span,zero<AkVec3>()),pad);
            let hi: AkVec3 = ak_geo_add(ak_geo_max(span,zero<AkVec3>()),pad);
            a.sweeps[i] = AkRoundSweep(v,r,p.layers,f.delay+duration,false);
            push(&mut a.rounds,AkPhysicsProxy(ak_world_add_offset(f.position,lo,1024.0),ak_world_add_offset(f.position,hi,1024.0),i));
        }
        ak_physics_proxy_sort(&mut a.rounds);
    }

    // Only candidates with a real time of impact incur a scene cast. A wall
    // takes priority and clips subsequent tests for this trajectory.
    fn ak_round_clear(w: &AkPhysicsWorld, live: &AkFoliage, a: &mut AkArsenal, i: USize, time: F32) -> Bool {
        let q: AkRoundSweep = a.sweeps[i];
        if !q.checked {
            let f: AkFlight = a.flights[i];
            let span: F32 = q.end_-f.delay;
            let mut hit: AkFlightHit = ak_flight_cast(w,a,&f,ak_geo_scale(q.speed,span),f.delay,span,q.layers);
            if live.active && (q.layers & 1) != 0 {
                hit = ak_timber_cast(live,&f,ak_geo_scale(q.speed,span),q.radius,hit);
            }
            if hit.hit { a.sweeps[i].end_ = f.delay+span*hit.time; }
            a.sweeps[i].checked = true;
        }
        return time < a.sweeps[i].end_;
    }

    fn ak_round_advance(f: &mut AkFlight, v: AkVec3, time: F32, p: AkWeaponProfile, gravity: AkVec3) -> Unit {
        let step: F32 = time-f.delay;
        let delta: AkVec3 = ak_geo_scale(v,step);
        f.position = ak_world_add_offset(f.position,delta,1024.0);
        let before: AkVec3 = f.velocity;
        f.velocity = ak_flight_velocity(p,before,gravity,step);
        if p.rotor.length > 0.0 { ak_rotor_advance(f,p,before,gravity,step); }
        f.age = f.age+step; f.delay = time; f.distance = f.distance+ak_geo_length(delta);
    }

    fn ak_round_report(s: &mut AkScene, g: &mut AkGameState, index: USize, f: AkFlight, other: AkEntityId, p: AkWeaponProfile,
        normal: AkVec3, loss: F32) -> Unit {
        let from: AkWorldPosition = g.arsenal.flights[index].position;
        if p.tracer > 0.0 && len(&s.world.tracers) < 4096 {
            push(&mut s.world.tracers,AkShotPath(from,f.position,p.tracer,0.06,3));
        }
        g.arsenal.flights[index] = f;
        let m: &mut AkMagazine = &mut s.world.magazines[cast<USize>(f.owner.index)-1];
        m.last = 3; m.material = 0; m.distance = f.distance; m.path = 0.0;
        m.spent = loss; m.remaining = 0.5*p.mass*ak_geo_length_squared(f.velocity);
        ak_weapon_note(g,f.owner,other,3,0,loss,f.position,normal);
    }

    fn ak_round_collide(s: &mut AkScene, g: &mut AkGameState, i: USize, j: USize, time: F32) -> Bool {
        let mut a: AkFlight = g.arsenal.flights[i];
        let mut b: AkFlight = g.arsenal.flights[j];
        let p: AkWeaponProfile = s.world.entities[cast<USize>(a.owner.index)-1].weapon;
        let q: AkWeaponProfile = s.world.entities[cast<USize>(b.owner.index)-1].weapon;
        ak_round_advance(&mut a,g.arsenal.sweeps[i].speed,time,p,s.physics.config.gravity);
        ak_round_advance(&mut b,g.arsenal.sweeps[j].speed,time,q,s.physics.config.gravity);
        let v: AkVec3 = ak_geo_subtract(a.velocity,b.velocity);
        let delta: AkVec3 = ak_world_relative(b.position,a.position,1024.0);
        let n: AkVec3 = ak_geo_normalize(delta,ak_geo_normalize(v,AkVec3(1.0,0.0,0.0)));
        let approach: F32 = ak_geo_dot(v,n);
        if approach <= 0.0 { return false; }
        let inv: F32 = 1.0/p.mass+1.0/q.mass;
        let restitution: F32 = 0.72;
        let impulse: F32 = (1.0+restitution)*approach/inv;
        let lost: F32 = 0.5*(1.0-restitution*restitution)*approach*approach/inv;
        a.velocity = ak_geo_subtract(a.velocity,ak_geo_scale(n,impulse/p.mass));
        b.velocity = ak_geo_add(b.velocity,ak_geo_scale(n,impulse/q.mass));
        let correction: F32 = (0.00001+ak_pc_max(0.0,0.5*(p.diameter+q.diameter)-ak_geo_length(delta)))/inv;
        a.position = ak_world_add_offset(a.position,ak_geo_scale(n,-correction/p.mass),1024.0);
        b.position = ak_world_add_offset(b.position,ak_geo_scale(n,correction/q.mass),1024.0);
        a.bounces = a.bounces+1; b.bounces = b.bounces+1;
        ak_round_report(s,g,i,a,b.owner,p,ak_geo_scale(n,-1.0),lost*q.mass/(p.mass+q.mass));
        ak_round_report(s,g,j,b,a.owner,q,n,lost*p.mass/(p.mass+q.mass));
        g.arsenal.bounced = wrapping_add(g.arsenal.bounced,U64(2));
        g.arsenal.intercepts = wrapping_add(g.arsenal.intercepts,U64(1));
        return true;
    }

    fn ak_round_contacts(s: &mut AkScene, g: &mut AkGameState, dt: F32) -> Unit {
        if len(&g.arsenal.flights) < 2 { return; }
        let mut budget: USize = 262144;
        for pass in 0..64 {
            ak_round_sweeps(&*s,&mut g.arsenal,dt);
            let mut first: F32 = dt;
            let mut i: USize = 0; let mut j: USize = 0;
            for k in 0..len(&g.arsenal.rounds) {
                let x: AkPhysicsProxy = g.arsenal.rounds[k];
                for h in k+1..len(&g.arsenal.rounds) {
                    let y: AkPhysicsProxy = g.arsenal.rounds[h];
                    if ak_physics_axis_before(x.high.cell.x,x.high.x,y.low.cell.x,y.low.x) { break; }
                    if budget == 0 { g.arsenal.pair_limits = wrapping_add(g.arsenal.pair_limits,U64(1)); return; }
                    budget = budget-1;
                    if ak_physics_axis_before(x.high.cell.y,x.high.y,y.low.cell.y,y.low.y) ||
                        ak_physics_axis_before(y.high.cell.y,y.high.y,x.low.cell.y,x.low.y) ||
                        ak_physics_axis_before(x.high.cell.z,x.high.z,y.low.cell.z,y.low.z) ||
                        ak_physics_axis_before(y.high.cell.z,y.high.z,x.low.cell.z,x.low.z) { continue; }
                    let a: USize = x.collider; let b: USize = y.collider;
                    let t: F32 = ak_round_time(g.arsenal.flights[a],g.arsenal.flights[b],g.arsenal.sweeps[a],g.arsenal.sweeps[b]);
                    if t < 0.0 || t >= first { continue; }
                    if !ak_round_clear(&s.physics,&s.world.foliage,&mut g.arsenal,a,t) || !ak_round_clear(&s.physics,&s.world.foliage,&mut g.arsenal,b,t) { continue; }
                    first = t; i = a; j = b;
                }
            }
            if first == dt || !ak_round_collide(s,g,i,j,first) { return; }
        }
        g.arsenal.pair_limits = wrapping_add(g.arsenal.pair_limits,U64(1));
    }

    fn ak_ballistics(s: &mut AkScene, g: &mut AkGameState, seconds: F64) -> Unit {
        ak_weapon_update(s,g,seconds);
        let mut paths: USize = 0;
        for i in 0..len(&s.world.tracers) {
            let mut line: AkShotPath = s.world.tracers[i];
            line.life = line.life-cast<F32>(seconds);
            if line.life > 0.0 { s.world.tracers[paths] = line; paths = paths+1; }
        }
        resize(&mut s.world.tracers,paths);
        g.arsenal.deferred = false;
        if len(&g.arsenal.flights) == 0 { return; }
        let dt: F32 = cast<F32>(seconds);
        if g.arsenal.compute_flights && len(&g.arsenal.flights) <= 64 {
            // Preserve ordered inter-projectile contacts before tracing the scene.
            let mut supported: Bool = true;
            let mut explosives: USize = 0;
            let mut rebound: USize = 0;
            for i in 0..len(&g.arsenal.flights) {
                let f: AkFlight = g.arsenal.flights[i];
                let p: AkWeaponProfile = s.world.entities[cast<USize>(f.owner.index)-1].weapon;
                if p.passes > 8 || p.bounces > 8 { supported = false; break; }
                if p.blast > 0.0 { explosives = explosives+1; }
                if p.instant == 0 && f.bounces < p.bounces { rebound = rebound+1; }
            }
            if supported && explosives <= 4 {
                if rebound > 1 {
                    ak_flight_index(&s.physics,&mut g.arsenal,dt);
                    ak_round_contacts(s,g,dt);
                }
                g.arsenal.deferred = true;
                return;
            }
        }
        ak_ballistics_scalar(s,g,dt,false);
    }

    fn ak_ballistics_scalar(s: &mut AkScene, g: &mut AkGameState, dt: F32, contacts_done: Bool) -> Unit {
        g.arsenal.scalar_steps = wrapping_add(g.arsenal.scalar_steps,cast<U64>(len(&g.arsenal.flights)));
        ak_flight_index(&s.physics,&mut g.arsenal,dt);
        if !contacts_done { ak_round_contacts(s,g,dt); }
        let mut kept: USize = 0;
        for i in 0..len(&g.arsenal.flights) {
            let mut f: AkFlight = g.arsenal.flights[i];
            if ak_flight_step(s,g,&mut f,dt) {
                g.arsenal.flights[kept] = f;
                kept = kept+1;
            }
        }
        resize(&mut g.arsenal.flights,kept);
    }
}
