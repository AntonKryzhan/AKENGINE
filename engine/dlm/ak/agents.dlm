module ak.agents
import ak.behavior

native {
    fn ak_ai_orders(world: &mut AkWorld, ai: &mut AkAiWorld) -> Unit {
        for i in 0..len(&world.ai_requests) {
            let r: AkAiRequest = world.ai_requests[i];
            let key: USize = ak_ai_find(&*ai,AkEntityId(r.agent,r.generation));
            if key == 0 { continue; }
            let m: &mut AkMind = &mut ai.minds[key-1];
            if world.sim_policy.mode != 0 {
                // Script orders may arrive after this tick's admission pass.
                let k: USize = ak_sim_slot(&*world,m.id);
                if k != 0 && !world.schedule.members[k-1].ran && world.schedule.members[k-1].next > world.schedule.tick {
                    world.schedule.members[k-1].next = world.schedule.tick+1;
                }
            }
            if r.op == 300 { m.board[cast<USize>(r.key)] = r.value; }
            if r.op == 301 && m.enabled != (r.key != 0) {
                m.enabled = r.key != 0; m.moving = 0; m.status = 0; m.active = 0;
                m.speed = 0.0; m.stalled = 0.0; m.route.status = 0; m.route.length = 0.0;
                resize(&mut m.route.points,0);
                for j in 0..len(&m.states) { m.states[j].status = 0; }
            }
            if r.op == 302 {
                m.target = AkEntityId(r.key,cast<U32>(r.value)); m.moving = 0;
                m.route.status = 0; m.route.length = 0.0; resize(&mut m.route.points,0);
            }
        }
        resize(&mut world.ai_requests,0);
    }

    fn ak_ai_index(ai: &mut AkAiWorld, scene: &AkScene) -> Unit {
        let n: USize = len(&ai.bins);
        let regional: Bool = scene.world.simulation.stats.sources != 0;
        if regional { resize(&mut ai.running,0); }
        let adaptive: Bool = ai.mesh.routing.mode == 0 && ai.mesh.side != 0 &&
            len(&ai.minds) >= cast<USize>(ai.mesh.routing.group);
        if adaptive {
            ai.tick = wrapping_add(ai.tick,U64(1));
            if ai.tick == 0 { resize(&mut ai.groups,0); ai.tick = 1; }
            if len(&ai.groups) < len(&scene.world.entities) { resize(&mut ai.groups,len(&scene.world.entities)); }
        }
        for i in 0..n { ai.bins[i] = 0; }
        let size: F32 = ak_pc_max(ai.mesh.profile.radius*5.0,ai.mesh.profile.cell);
        for i in 0..len(&ai.minds) {
            let m: &mut AkMind = &mut ai.minds[i];
            m.moved = false; m.grounded = false;
            if ak_ecs_row(&scene.world,m.id) == 0 { m.enabled = false; continue; }
            if regional {
                if !ak_region_awake(&scene.world,m.id) { continue; }
                push(&mut ai.running,i);
            }
            m.stride = 0.0; m.direction = zero<AkVec3>(); m.facing = zero<AkVec3>();
            m.position = ak_ai_foot(scene,&ai.mesh,m.id);
            if adaptive && m.enabled && m.target.index != 0 && ak_ecs_row(&scene.world,m.target) != 0 {
                let g: &mut AkNavGroup = &mut ai.groups[cast<USize>(m.target.index)-1];
                if g.tick != ai.tick { g.tick = ai.tick; g.count = 0; }
                g.count = g.count+1;
            }
            m.bin_x = cast<I32>(floor(ak_math_clamp(m.position.x/size,-4000000.0,4000000.0)));
            m.bin_z = cast<I32>(floor(ak_math_clamp(m.position.z/size,-4000000.0,4000000.0)));
            let hash: USize = ak_nav_hash(m.bin_x,m.bin_z,n);
            m.neighbor = ai.bins[hash]; ai.bins[hash] = i+1;
        }
    }

    fn ak_ai_steer(ai: &AkAiWorld, index: USize) -> AkVec3 {
        let m: &AkMind = &ai.minds[index];
        let profile: AkNavProfile = ai.mesh.profile;
        let range_: F32 = profile.radius*5.0;
        if range_ <= 0.0 || m.stride == 0.0 { return m.direction; }
        let mut result: AkVec3 = m.direction;
        let side: AkVec3 = AkVec3(m.direction.z,0.0,-m.direction.x);
        let mut neighbors: USize = 0;
        for i in 0..9 {
            let x: I32 = m.bin_x+cast<I32>(i%3)-1; let z: I32 = m.bin_z+cast<I32>(i/3)-1;
            let mut j: USize = ai.bins[ak_nav_hash(x,z,len(&ai.bins))];
            while j != 0 && neighbors < 32 {
                let k: USize = j-1; let other: &AkMind = &ai.minds[k]; j = other.neighbor;
                if k == index || other.bin_x != x || other.bin_z != z || abs(other.position.y-m.position.y) >= profile.height { continue; }
                let dx: F32 = other.position.x-m.position.x;
                let dz: F32 = other.position.z-m.position.z;
                if abs(dx) > range_ || abs(dz) > range_ || dx*m.direction.x+dz*m.direction.z < 0.0 { continue; }
                let delta: AkVec3 = AkVec3(dx,0.0,dz);
                let d: F32 = sqrt(dx*dx+dz*dz);
                if d >= range_ { continue; }
                neighbors = neighbors+1;
                let weight: F32 = 1.0-d/range_;
                let mut sign: F32 = 1.0;
                if ak_geo_dot(delta,side) > 0.001 { sign = -1.0; }
                result = ak_geo_add(result,ak_geo_scale(side,sign*weight*1.6));
                if d < profile.radius*2.0 {
                    result = ak_geo_subtract(result,ak_geo_scale(delta,weight/ak_pc_max(0.001,d)));
                }
            }
        }
        return ak_geo_normalize(result,m.direction);
    }

    fn ak_ai_step_point(mesh: &AkNavMesh, pos: AkVec3, travel: AkVec3) -> AkVec3 {
        let size: F32 = mesh.profile.cell;
        let distance: F32 = ak_geo_length(travel);
        let n: USize = cast<USize>(ak_pc_min(2048.0,floor(distance/(size*0.45))+1.0));
        let delta: AkVec3 = ak_geo_scale(travel,1.0/cast<F32>(n));
        let mut point: AkVec3 = pos;
        for j in 0..n {
            let next: AkVec3 = ak_geo_add(point,delta);
            let mut hit: AkNavHit = ak_nav_ground(mesh,next);
            if hit.poly == 0 {
                // A corner on a half-open cell border belongs to the opposite incident polygon.
                let epsilon: F32 = size*0.0005;
                for q in 0..4 {
                    let mut edge: AkVec3 = next;
                    if q%2 == 0 { edge.x = edge.x-epsilon; } else { edge.x = edge.x+epsilon; }
                    if q < 2 { edge.z = edge.z-epsilon; } else { edge.z = edge.z+epsilon; }
                    hit = ak_nav_ground(mesh,edge);
                    if hit.poly != 0 { break; }
                }
            }
            if hit.poly == 0 || hit.distance > mesh.profile.step+size*0.5/ak_pc_max(0.08,mesh.slope_cos)+0.001 { break; }
            point = next; point.y = hit.point.y;
        }
        return point;
    }

    fn ak_ai_drive(scene: &mut AkScene, mesh: &AkNavMesh, m: &mut AkMind, direction: AkVec3, dt: F32) -> Bool {
        let b: USize = ak_physics_body_slot(&scene.physics,m.id);
        let physics: Bool = b < len(&scene.physics.bodies);
        let mut velocity: AkVec3 = zero<AkVec3>();
        if m.enabled && m.stride > 0.0 {
            m.speed = ak_pc_min(m.agent.speed,m.speed+m.agent.acceleration*dt);
            let speed: F32 = ak_pc_min(m.speed,m.stride/dt);
            let mut travel: AkVec3 = ak_geo_scale(direction,speed*dt);
            if !physics && len(&scene.physics.colliders) != 0 {
                let mut center: AkVec3 = m.position; center.y = center.y+mesh.profile.height*0.5;
                let hit: AkPhysicsHit = ak_physics_sweep(&scene.physics,ak_world_add_offset(mesh.origin,center,1024.0),
                    travel,mesh.profile.radius,12,m.id);
                if hit.hit { travel = ak_geo_scale(travel,ak_pc_max(0.0,hit.time-0.01)); }
            }
            let mut point: AkVec3 = ak_ai_step_point(mesh,m.position,travel);
            if !m.grounded && m.route.cursor == 0 && len(&m.route.points) != 0 && ak_nav_ground(mesh,m.position).poly == 0 {
                point = m.route.points[0];
            }
            if ak_nav_equal(point,m.position) && !ak_nav_equal(direction,m.direction) {
                point = ak_ai_step_point(mesh,m.position,ak_geo_scale(m.direction,ak_geo_length(travel)));
            }
            let actual: AkVec3 = ak_geo_subtract(point,m.position);
            velocity = ak_geo_scale(actual,1.0/dt);
            if ak_geo_length_squared(actual) < 0.00000001 { m.stalled = m.stalled+dt; }
            else {
                m.stalled = 0.0;
                if !physics {
                    point.y = point.y+m.agent.offset;
                    if !ak_game_set_position(scene,m.id,ak_world_add_offset(mesh.origin,point,1024.0),false) { return false; }
                }
                m.moved = true;
            }
        } else { m.speed = 0.0; }
        if physics {
            let body: AkPhysicsBody = scene.physics.bodies[b];
            if body.driven {
                if m.controller == 0 || m.controller > len(&scene.characters.controllers) ||
                    scene.characters.controllers[m.controller-1].body != b {
                    m.controller = 0;
                    for j in 0..len(&scene.characters.controllers) {
                        if scene.characters.controllers[j].body == b { m.controller = j+1; break; }
                    }
                }
                if m.controller != 0 { scene.characters.controllers[m.controller-1].desired = ak_ai_flat(velocity); }
            } else if ak_physics_enabled(body) && !ak_game_drive(scene,m.id,velocity,dt,body.kind == 2) { return false; }
        }
        m.velocity = velocity;
        if m.enabled && m.agent.turn > 0.0 && ak_geo_length_squared(m.facing) > 0.000001 {
            let yaw: F32 = scene.world.entities[cast<USize>(m.id.index)-1].transform.value.rotation.y;
            let angle: F32 = atan2(m.facing.x,m.facing.z)*57.29577951308232-yaw;
            let delta: F32 = angle-360.0*floor((angle+180.0)/360.0);
            let turn: F32 = ak_math_clamp(delta,-m.agent.turn*dt,m.agent.turn*dt);
            if abs(turn) > 0.0001 {
                if !ak_game_spin(scene,m.id,AkVec3(0.0,1.0,0.0),turn) { return false; }
                m.moved = true;
            }
        }
        return true;
    }

    fn ak_ai_input(scene: &AkScene, ai: &AkAiWorld, command: AkCharacterInput) -> AkCharacterInput {
        if command.active && len(&ai.minds) != 0 {
            for i in 0..len(&scene.characters.controllers) {
                let c: AkCharacterController = scene.characters.controllers[i];
                if (c.flags & 3) != 3 { continue; }
                let key: USize = ak_ai_find(ai,scene.physics.bodies[c.body].entity);
                if key != 0 && ai.minds[key-1].enabled { return zero<AkCharacterInput>(); }
            }
        }
        return command;
    }

    fn ak_ai_frame(scene: &mut AkScene, game: &mut AkGameState, seconds: F64) -> Bool {
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        return ak_ai_frame_jobs(scene,game,seconds,&workers);
    }
    // Between decisions keep progressing on the validated route. Advance
    // absolute BT wait/cooldown clocks once per awake tick, never in bursts.
    fn ak_ai_continue(m: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, seconds: F64) -> Bool {
        m.time = m.time+seconds;
        if m.moving == 0 { return false; }
        if m.route.status != 1 { return true; }
        let tasks: &Buffer<AkTask> = &scene.world.entities[cast<USize>(m.id.index)-1].tasks;
        if m.moving > len(tasks) { return true; }
        let task: AkTask = tasks[m.moving-1];
        let mut stop: F32 = m.agent.stop;
        if task.value > 0.0 && task.kind != 20 { stop = cast<F32>(task.value); }
        let status: U32 = ak_ai_follow(m,mesh,search,stop,false);
        return status != 1 || m.route.status != 1 || m.stalled > 0.4;
    }

    fn ak_ai_plan_result(s: &mut AkSimSchedule, key: USize, search: &AkSearch, wake: Bool) -> Unit {
        if search.held { s.stats.waiting = s.stats.waiting+1; }
        if key == 0 { return; }
        let slot: &mut AkSimSlot = &mut s.members[key-1];
        if search.held {
            if slot.path_since == 0 { slot.path_since = s.tick; }
        } else if slot.ran { slot.path_since = 0; }
        if (wake || search.held) && slot.next > s.tick+1 { slot.next = s.tick+1; }
    }

    fn ak_ai_frame_jobs(scene: &mut AkScene, game: &mut AkGameState, seconds: F64, workers: &AkFrameWorkers) -> Bool {
        let ai: &mut AkAiWorld = &mut game.ai;
        ak_ai_orders(&mut scene.world,ai);
        if !ak_ai_refresh_jobs(ai,&*scene,game.elapsed,workers) { game.host.fault = -80; return false; }
        ak_ai_index(ai,&*scene);
        let scheduled: Bool = scene.world.sim_policy.mode != 0 && scene.world.schedule.tick != 0;
        ai.search.quota = 0; ai.search.issued = 0;
        if scheduled { ai.search.quota = cast<USize>(scene.world.schedule.policy.paths); }
        let regional: Bool = scene.world.simulation.stats.sources != 0;
        let mut count: USize = len(&ai.minds);
        if regional { count = len(&ai.running); }
        for j in 0..count {
            let mut i: USize = j;
            if regional { i = ai.running[j]; }
            let m: &mut AkMind = &mut ai.minds[i];
            if !m.enabled { continue; }
            let target: USize = cast<USize>(m.target.index);
            m.shared = target != 0 && target <= len(&ai.groups) && ai.groups[target-1].tick == ai.tick &&
                ai.groups[target-1].count >= ai.mesh.routing.group;
            let mut key: USize = 0;
            let mut decide: Bool = true;
            if scheduled {
                // An enable issued by an update hook joins the next admission
                // pass. It must not bypass either budget on the current tick.
                decide = false;
                key = ak_sim_slot(&scene.world,m.id);
                ai.search.bypass = false; ai.search.held = false;
                if key != 0 {
                    let slot: &AkSimSlot = &scene.world.schedule.members[key-1];
                    decide = slot.ran && (slot.flags & U32(1)) != 0;
                    ai.search.bypass = slot.pinned || (slot.path_since != 0 &&
                        scene.world.schedule.tick-slot.path_since >= cast<U64>(scene.world.schedule.policy.delay));
                }
            }
            let mut wake: Bool = false;
            if decide {
                if !ak_ai_evaluate(m,&*scene,&ai.mesh,&mut ai.search,&mut game.host,seconds) { game.host.fault = -83; return false; }
                wake = m.moving != 0 && (m.route.status == 6 || m.route.status == 0);
            } else { wake = ak_ai_continue(m,&*scene,&ai.mesh,&mut ai.search,seconds); }
            if scheduled { ak_ai_plan_result(&mut scene.world.schedule,key,&ai.search,wake); }
            if m.route.status == 6 { ai.mesh.tile_stats.waits = ai.mesh.tile_stats.waits+1; }
        }
        if scheduled {
            let s: &mut AkSimSchedule = &mut scene.world.schedule;
            s.stats.paths = ai.search.issued;
            s.searches = saturating_add(s.searches,cast<U64>(s.stats.paths));
            s.stalls = saturating_add(s.stalls,cast<U64>(s.stats.waiting));
            ai.search.quota = 0;
        }
        for j in 0..count {
            let mut i: USize = j;
            if regional { i = ai.running[j]; }
            else if ak_ecs_row(&scene.world,ai.minds[i].id) == 0 { continue; }
            if scheduled && len(&scene.physics.bodies) == 0 && ai.minds[i].stride == 0.0 &&
                ak_geo_length_squared(ai.minds[i].facing) == 0.0 {
                ai.minds[i].speed = 0.0; ai.minds[i].velocity = zero<AkVec3>();
                continue;
            }
            let direction: AkVec3 = ak_ai_steer(&*ai,i);
            if !ak_ai_drive(scene,&ai.mesh,&mut ai.minds[i],direction,cast<F32>(seconds)) { game.host.fault = -83; return false; }
            if ai.minds[i].moved { game.changed = true; ai.changes = ai.changes+1; }
        }
        return true;
    }
}
