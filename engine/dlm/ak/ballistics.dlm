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
        resize(&mut g.arsenal.events,0);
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

    // Cache target bounds once for the entire active batch. Keep the broad phase in world cells.
    fn ak_flight_index(w: &AkPhysicsWorld, a: &mut AkArsenal, seconds: F32) -> Unit {
        resize(&mut a.proxies,0); resize(&mut a.shapes,len(&w.colliders)); resize(&mut a.motion,len(&w.bodies));
        for i in 0..len(&w.bodies) {
            a.motion[i] = zero<AkVec3>();
            if w.bodies[i].kind != 0 && !w.bodies[i].sleeping { a.motion[i] = w.bodies[i].velocity; }
        }
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i];
            let b: AkPhysicsBody = w.bodies[c.body];
            if (c.flags & U32(3)) != 1 || !ak_physics_enabled(b) || c.layer == 0 { continue; }
            a.shapes[i] = ak_physics_shape(b,c,zero<AkVec3>());
            let box_: AkAabb = ak_pc_bounds(a.shapes[i]);
            let v: AkVec3 = ak_geo_scale(a.motion[c.body],seconds);
            let lo: AkVec3 = ak_geo_add(box_.minimum,ak_geo_min(v,zero<AkVec3>()));
            let hi: AkVec3 = ak_geo_add(box_.maximum,ak_geo_max(v,zero<AkVec3>()));
            push(&mut a.proxies,AkPhysicsProxy(ak_world_add_offset(b.position,lo,1024.0),ak_world_add_offset(b.position,hi,1024.0),i));
        }
        ak_physics_proxy_sort(&mut a.proxies);
        // The prefix maximum is monotone even when a wide shape overlaps smaller ones.
        resize(&mut a.farthest,len(&a.proxies));
        let mut far: USize = 0;
        for i in 0..len(&a.proxies) {
            let first: AkWorldPosition = a.proxies[far].high;
            let last: AkWorldPosition = a.proxies[i].high;
            if ak_physics_axis_before(first.cell.x,first.x,last.cell.x,last.x) { far = i; }
            a.farthest[i] = far;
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
        let mut begin: USize = 0;
        let mut end: USize = len(&a.proxies);
        while begin < end {
            let mid: USize = begin+(end-begin)/2;
            let limit: AkWorldPosition = a.proxies[a.farthest[mid]].high;
            if ak_physics_axis_before(limit.cell.x,limit.x,lo.cell.x,lo.x) { begin = mid+1; }
            else { end = mid; }
        }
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
        if b.preset == 0 || energy <= 0.0 { return r; }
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

    fn ak_flight_impact(s: &mut AkScene, g: &mut AkGameState, f: &mut AkFlight, p: AkWeaponProfile,
        hit: AkFlightHit) -> U32 {
        let mut c: AkPhysicsCollider = s.physics.colliders[hit.collider];
        if c.cut != 0 { c.barrier.strength = c.barrier.strength*(1.0-0.85*ak_cut_softness(&s.physics,c,f.position)); }
        let r: AkImpactResult = ak_flight_response(c,p,&*f,hit);
        let next: AkVec3 = ak_geo_scale(r.direction,sqrt(2.0*r.retained/p.mass));
        let impulse: AkVec3 = ak_geo_scale(ak_geo_subtract(f.velocity,next),p.mass);
        ak_body_vector(&mut s.physics,c.body,2,impulse);
        let mut transfer: F32 = r.spent;
        if p.rotor.length != 0.0 {
            let heat: F32 = 0.08*transfer;
            f.kelvin = ak_pc_min(10000.0,f.kelvin+heat*ak_heat_curve(0,298.0)/(p.mass*p.rotor.specific*ak_heat_curve(0,f.kelvin)));
            transfer = transfer-heat;
            f.momentum = ak_geo_subtract(f.momentum,ak_geo_scale(ak_geo_cross(f.axis,impulse),0.5*p.rotor.length));
        }
        if c.fracture.cells != 0 {
            let incoming: AkVec3 = ak_geo_normalize(f.velocity,AkVec3(0.0,0.0,1.0));
            ak_cut_queue(&mut g.arsenal,AkStrike(hit.collider,f.position,incoming,hit.normal,transfer,r.code));
        }
        f.velocity = next;
        if r.code == 2 {
            g.arsenal.pierced = wrapping_add(g.arsenal.pierced,U64(1));
            f.inside[f.count] = hit.collider; f.generation[f.count] = hit.id.generation;
            f.count = f.count+1; f.passes = f.passes+1;
        }
        if r.code == 3 {
            g.arsenal.bounced = wrapping_add(g.arsenal.bounced,U64(1));
            f.bounces = f.bounces+1;
            f.position = ak_world_add_offset(f.position,ak_geo_scale(hit.normal,0.00005),1024.0);
        }
        if c.barrier.preset != 0 {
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
        if amount > 0.0 && s.world.entities[cast<USize>(hit.id.index)-1].health.maximum > 0.0 &&
            !ak_damage_queue(&mut g.damage,ak_damage_direct(f.owner,hit.id,p.kind,amount)) {
            g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1));
        }
        if r.code == 1 && p.blast > 0.0 && p.power > 0.0 {
            let mut d: AkDamageCommand = ak_damage_direct(f.owner,zero<AkEntityId>(),3,p.power);
            d.center = f.position; d.radius = p.blast; d.layers = p.layers; d.linear = true; d.include_self = true;
            if !ak_damage_queue(&mut g.damage,d) { g.arsenal.rejected = wrapping_add(g.arsenal.rejected,U64(1)); }
        }
        return r.code;
    }

    // Split gravity around the exact quadratic drag decay in a constant wind field.
    fn ak_flight_velocity(p: AkWeaponProfile, v: AkVec3, gravity: AkVec3, dt: F32) -> AkVec3 {
        let half: AkVec3 = ak_geo_scale(gravity,dt*0.5*p.gravity);
        let relative: AkVec3 = ak_geo_subtract(ak_geo_add(v,half),p.wind);
        let decay: F32 = 0.39269908*p.air*p.drag*p.diameter*p.diameter*ak_geo_length(relative)*dt/p.mass;
        return ak_geo_add(ak_geo_add(ak_geo_scale(relative,1.0/(1.0+decay)),p.wind),half);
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
            let hit: AkFlightHit = ak_flight_cast(&s.physics,&mut g.arsenal,&*f,move_,offset,interval,p.layers);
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

    fn ak_ballistics(s: &mut AkScene, g: &mut AkGameState, seconds: F64) -> Unit {
        ak_weapon_update(s,g,seconds);
        let mut paths: USize = 0;
        for i in 0..len(&s.world.tracers) {
            let mut line: AkShotPath = s.world.tracers[i];
            line.life = line.life-cast<F32>(seconds);
            if line.life > 0.0 { s.world.tracers[paths] = line; paths = paths+1; }
        }
        resize(&mut s.world.tracers,paths);
        if len(&g.arsenal.flights) == 0 { return; }
        let dt: F32 = cast<F32>(seconds);
        ak_flight_index(&s.physics,&mut g.arsenal,dt);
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
