module ak.agents
import ak.behavior
import std.native_os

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
        ak_ai_gather(ai,scene,true);
    }

    fn ak_ai_gather(ai: &mut AkAiWorld, scene: &AkScene, grid: Bool) -> Unit {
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
        if grid { for i in 0..n { ai.bins[i] = 0; } }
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
            if grid { ak_ai_insert(m,&mut ai.bins,size,i); }
        }
    }

    fn ak_ai_insert(m: &mut AkMind, bins: &mut Buffer<USize>, size: F32, i: USize) -> Unit {
        m.bin_x = cast<I32>(floor(ak_math_clamp(m.position.x/size,-4000000.0,4000000.0)));
        m.bin_z = cast<I32>(floor(ak_math_clamp(m.position.z/size,-4000000.0,4000000.0)));
        let hash: USize = ak_nav_hash(m.bin_x,m.bin_z,len(&*bins));
        m.neighbor = bins[hash]; bins[hash] = i+1;
    }

    // An idle crowd needs no steering grid. A transition back to movement
    // rebuilds it from the same frozen positions in stable insertion order.
    fn ak_ai_reindex(ai: &mut AkAiWorld, scene: &AkScene, count: USize, regional: Bool) -> Unit {
        let size: F32 = ak_pc_max(ai.mesh.profile.radius*5.0,ai.mesh.profile.cell);
        for i in 0..len(&ai.bins) { ai.bins[i] = 0; }
        for j in 0..count {
            let mut i: USize = j;
            if regional { i = ai.running[j]; }
            else if ak_ecs_row(&scene.world,ai.minds[i].id) == 0 { continue; }
            ak_ai_insert(&mut ai.minds[i],&mut ai.bins,size,i);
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
            while j != 0 {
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
                if neighbors == 32 { return ak_geo_normalize(result,m.direction); }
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

    // The steering grid and agent feet remain immutable for the whole wave.
    // Only the owner writes transforms, controller targets and body velocities.
    record AkAiMotion repr(C) {
        body: USize; point: AkVec3; velocity: AkVec3; direction: AkVec3;
        speed: F32; stalled: F32; turn: F32; moved: Bool; ordered: Bool;
    }

    fn ak_ai_motion_step(scene: &AkScene, mesh: &AkNavMesh, m: &AkMind, dt: F32, out: &mut AkAiMotion) -> Unit {
        let physics: Bool = out.body < len(&scene.physics.bodies);
        let speed: F32 = ak_pc_min(out.speed,m.stride/dt);
        let mut travel: AkVec3 = ak_geo_scale(out.direction,speed*dt);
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
        if ak_nav_equal(point,m.position) && !ak_nav_equal(out.direction,m.direction) {
            point = ak_ai_step_point(mesh,m.position,ak_geo_scale(m.direction,ak_geo_length(travel)));
        }
        let actual: AkVec3 = ak_geo_subtract(point,m.position);
        out.velocity = ak_geo_scale(actual,1.0/dt);
        if ak_geo_length_squared(actual) < 0.00000001 { out.stalled = m.stalled+dt; }
        else {
            out.stalled = 0.0; out.moved = true;
            if !physics { out.point = point; out.point.y = point.y+m.agent.offset; }
        }
    }

    fn ak_ai_motion_read(scene: &AkScene, mesh: &AkNavMesh, m: &AkMind, direction: AkVec3, dt: F32, ordered: Bool) -> AkAiMotion {
        let mut out: AkAiMotion = zero<AkAiMotion>();
        out.body = ak_physics_body_slot(&scene.physics,m.id);
        out.stalled = m.stalled;
        if m.enabled && m.stride > 0.0 {
            out.speed = ak_pc_min(m.agent.speed,m.speed+m.agent.acceleration*dt);
            out.direction = direction;
            out.ordered = ordered && out.body == len(&scene.physics.bodies);
            if !out.ordered { ak_ai_motion_step(scene,mesh,m,dt,&mut out); }
        }
        if m.enabled && m.agent.turn > 0.0 && ak_geo_length_squared(m.facing) > 0.000001 {
            let yaw: F32 = scene.world.entities[cast<USize>(m.id.index)-1].transform.value.rotation.y;
            let angle: F32 = atan2(m.facing.x,m.facing.z)*57.29577951308232-yaw;
            let delta: F32 = angle-360.0*floor((angle+180.0)/360.0);
            out.turn = ak_math_clamp(delta,-m.agent.turn*dt,m.agent.turn*dt);
        }
        return out;
    }

    fn ak_ai_motion_commit(scene: &mut AkScene, mesh: &AkNavMesh, m: &mut AkMind, dt: F32, result: AkAiMotion) -> Bool {
        let mut out: AkAiMotion = result;
        if out.ordered { ak_ai_motion_step(&*scene,mesh,&*m,dt,&mut out); }
        let b: USize = out.body;
        let physics: Bool = b < len(&scene.physics.bodies);
        m.speed = out.speed; m.stalled = out.stalled;
        if out.moved {
            if !physics && !ak_game_set_position(scene,m.id,ak_world_add_offset(mesh.origin,out.point,1024.0),false) { return false; }
            m.moved = true;
        }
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
                if m.controller != 0 { scene.characters.controllers[m.controller-1].desired = ak_ai_flat(out.velocity); }
            } else if ak_physics_enabled(body) && !ak_game_drive(scene,m.id,out.velocity,dt,body.kind == 2) { return false; }
        }
        m.velocity = out.velocity;
        if abs(out.turn) > 0.0001 {
            if !ak_game_spin(scene,m.id,AkVec3(0.0,1.0,0.0),out.turn) { return false; }
            m.moved = true;
        }
        return true;
    }

    fn ak_ai_drive(scene: &mut AkScene, mesh: &AkNavMesh, m: &mut AkMind, direction: AkVec3, dt: F32) -> Bool {
        let result: AkAiMotion = ak_ai_motion_read(&*scene,mesh,&*m,direction,dt,false);
        return ak_ai_motion_commit(scene,mesh,m,dt,result);
    }

    fn ak_ai_motion_job(j: USize, scene: &AkScene, ai: &AkAiWorld, dt: F32, ordered: USize) -> AkAiMotion guarantees(ThreadSafe) {
        let i: USize = ai.batch.drivers[j];
        return ak_ai_motion_read(scene,&ai.mesh,&ai.minds[i],ak_ai_steer(ai,i),dt,j >= ordered);
    }

    // Tune dispatch, never admission or simulation time. A warm-up absorbs
    // cold routes and the first pool wake-up. Paired ABBA samples avoid
    // associating one mode with the same even/odd SIM1 ticks. The owner
    // measures the whole pass, including the cost of publishing its results.
    fn ak_ai_dispatch(t: &mut AkAiTuning, lanes: USize, n: USize) -> Bool {
        if t.lanes != lanes || n/2 >= t.size || t.size/2 >= n {
            *t = zero<AkAiTuning>();
            t.lanes = lanes; t.size = n; t.parallel_ = true;
        }
        if t.phase < 3 || t.phase >= 13 { return t.parallel_; }
        let pair: USize = (t.phase-3)%4;
        return pair == 1 || pair == 2;
    }

    fn ak_ai_timing(t: &mut AkAiTuning, parallel: Bool, n: USize, elapsed: U64) -> Unit {
        let phase: USize = t.phase;
        t.phase = phase+1;
        if t.phase >= 253 { t.phase = 3; }
        if phase < 3 || phase >= 13 { return; }
        let at: USize = (phase-3)/2;
        let cost: U64 = elapsed/cast<U64>(n);
        let mut i: USize = at;
        if parallel {
            while i > 0 && t.pool[i-1] > cost { t.pool[i] = t.pool[i-1]; i = i-1; }
            t.pool[i] = cost;
        } else {
            while i > 0 && t.serial[i-1] > cost { t.serial[i] = t.serial[i-1]; i = i-1; }
            t.serial[i] = cost;
        }
        if phase != 12 || t.serial[2] == 0 || t.pool[2] == 0 { return; }
        // Keep the previous choice for near ties. Recheck after 240 eligible
        // passes, or immediately after a lane change or a 2x workload change.
        let margin: U64 = t.serial[2]/16;
        if t.pool[2] < t.serial[2]-margin { t.parallel_ = true; }
        if t.pool[2] > saturating_add(t.serial[2],margin) { t.parallel_ = false; }
    }

    fn ak_ai_record_pass(t: &mut AkAiTuning, parallel: Bool, n: USize, begin: U64) -> Unit {
        let mut elapsed: U64 = 0;
        if begin != 0 { elapsed = saturating_sub(os_monotonic_ns(),begin); }
        ak_ai_timing(t,parallel,n,elapsed);
    }

    fn ak_ai_motion_jobs(scene: &mut AkScene, ai: &mut AkAiWorld, workers: &AkFrameWorkers, jobs: &mut AkJobStats,
        seconds: F64, scheduled: Bool, regional: Bool, count: USize) -> Bool {
        let dt: F32 = cast<F32>(seconds);
        let batch: Bool = workers.lanes > 1 && ak_jobs_parallel(workers,count,64);
        let mut moving: USize = 0;
        let bodies: USize = len(&scene.physics.bodies);
        let coupled: Bool = batch && bodies != 0 && len(&scene.physics.colliders) != 0;
        let mut ordered: USize = count;
        resize(&mut ai.batch.drivers,0);
        for j in 0..count {
            let mut i: USize = j;
            if regional { i = ai.running[j]; }
            else if ak_ecs_row(&scene.world,ai.minds[i].id) == 0 { continue; }
            if ai.minds[i].stride > 0.0 { moving = moving+1; }
            if (scheduled || batch) && ai.minds[i].stride == 0.0 && ak_geo_length_squared(ai.minds[i].facing) == 0.0 &&
                (bodies == 0 || ak_physics_body_slot(&scene.physics,ai.minds[i].id) == bodies) {
                ai.minds[i].speed = 0.0; ai.minds[i].velocity = zero<AkVec3>();
                continue;
            }
            if !batch {
                let direction: AkVec3 = ak_ai_steer(&*ai,i);
                if !ak_ai_drive(scene,&ai.mesh,&mut ai.minds[i],direction,dt) { return false; }
                if ai.minds[i].moved { ai.changes = ai.changes+1; }
                continue;
            }
            push(&mut ai.batch.drivers,i);
            // A turn may rotate a collider seen by the next bodyless agent.
            // Keep only subsequent, dependent sweeps on the commit thread.
            if coupled && ordered == count && ai.minds[i].enabled && ai.minds[i].agent.turn > 0.0 &&
                ak_geo_length_squared(ai.minds[i].facing) > 0.000001 {
                let b: USize = ak_physics_body_slot(&scene.physics,ai.minds[i].id);
                if b < bodies && ak_physics_enabled(scene.physics.bodies[b]) { ordered = len(&ai.batch.drivers); }
            }
        }
        let n: USize = len(&ai.batch.drivers);
        if n == 0 { return true; }
        let grain: USize = ak_jobs_grain(workers,n,32);
        let eligible: Bool = (moving >= 32 || n >= 1024) && ak_jobs_parallel(workers,n,grain);
        let parallel: Bool = eligible && ak_ai_dispatch(&mut ai.batch.motion,workers.lanes,n);
        let mut begin: U64 = 0;
        if eligible && ai.batch.motion.phase < 13 { begin = os_monotonic_ns(); }
        let mut work: Buffer<AkAiMotion> = zero<Buffer<AkAiMotion>>();
        if parallel {
            work = parallel_map(&workers.pool[0],0,n,grain,ak_ai_motion_job,&*scene,&*ai,dt,ordered);
            ak_jobs_record(jobs,workers,n,grain);
            ak_jobs_record(&mut ai.batch.stats.jobs,workers,n,grain);
            ai.batch.stats.motion = n;
        }
        for j in 0..n {
            let i: USize = ai.batch.drivers[j];
            if parallel {
                if !ak_ai_motion_commit(scene,&ai.mesh,&mut ai.minds[i],dt,work[j]) { return false; }
            } else {
                let direction: AkVec3 = ak_ai_steer(&*ai,i);
                if !ak_ai_drive(scene,&ai.mesh,&mut ai.minds[i],direction,dt) { return false; }
            }
            if ai.minds[i].moved {
                ai.changes = ai.changes+1;
                if parallel { jobs.changes = jobs.changes+1; ai.batch.stats.jobs.changes = ai.batch.stats.jobs.changes+1; }
            }
        }
        if eligible { ak_ai_record_pass(&mut ai.batch.motion,parallel,n,begin); }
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
        return ak_ai_continue_sample(m,scene,mesh,search,seconds,zero<AkAiTrack>());
    }

    fn ak_ai_continue_sample(m: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch,
        seconds: F64, sample: AkAiTrack) -> Bool {
        m.time = m.time+seconds;
        if m.moving == 0 { return false; }
        if m.route.status != 1 { return true; }
        let tasks: &Buffer<AkTask> = &scene.world.entities[cast<USize>(m.id.index)-1].tasks;
        if m.moving > len(tasks) { return true; }
        let task: AkTask = tasks[m.moving-1];
        let mut stop: F32 = m.agent.stop;
        if task.value > 0.0 && task.kind != 20 { stop = cast<F32>(task.value); }
        let status: U32 = ak_ai_follow_sample(m,mesh,search,stop,false,sample);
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

    // Each range owns one packed state array and one event list. The graph,
    // agent snapshots, task arrays and route buffers stay shared and immutable.
    record AkAiSignal repr(C) { code: U32; value: F64; }
    record AkAiDecision repr(C) {
        cursor: AkAiCursor; ok: Bool; base: USize; first: USize; end: USize;
        board: Array<F64,16>; status: U32; active: USize; moving: USize; random: U32;
        emitted: U64; visits: U64; facing: AkVec3; probe: USize;
    }
    record AkAiPage repr(C) {
        results: Buffer<AkAiDecision>; states: Buffer<AkTaskState>; events: Buffer<AkAiSignal>; tracks: Buffer<AkAiTrack>;
        sensors: Buffer<AkSightProbe>;
    }

    fn ak_ai_prefetch(m: &AkMind, ai: &AkAiWorld, scene: &AkScene, decide: Bool, cursor: AkAiCursor) -> AkAiTrack {
        if m.moving == 0 || m.route.status != 1 { return zero<AkAiTrack>(); }
        let mut stop: F32 = m.agent.stop;
        let mut moved: Bool = false;
        if decide {
            if cursor.key != m.moving || cursor.status != 4 { return zero<AkAiTrack>(); }
            stop = cursor.stop;
            moved = ak_geo_length_squared(ak_geo_subtract(cursor.goal,m.destination)) > 0.0001;
            if m.time >= m.retry && (moved || m.stalled > 0.4) { return zero<AkAiTrack>(); }
        } else {
            let tasks: &Buffer<AkTask> = &scene.world.entities[cast<USize>(m.id.index)-1].tasks;
            if m.moving > len(tasks) { return zero<AkAiTrack>(); }
            let node: AkTask = tasks[m.moving-1];
            if node.value > 0.0 && node.kind != 20 { stop = cast<F32>(node.value); }
        }
        // A missing field can be restored by an earlier owner-side request.
        // On the last waypoint a negative sample otherwise looks like a valid
        // direct heading and would hide the newly available direction.
        if m.route.method == 3 && len(&m.route.points) != 0 && m.route.cursor == len(&m.route.points)-1 &&
            ak_flow_lookup(&ai.mesh,&ai.search.flow,m.field_goal.poly) == 0 { return zero<AkAiTrack>(); }
        return ak_ai_track(m,&ai.mesh,&ai.search.flow,stop,moved);
    }

    fn ak_ai_decision_page(part: USize, scene: &AkScene, ai: &AkAiWorld, start: USize, end: USize,
        grain: USize, dt: F64, scripted: Bool) -> AkAiPage guarantees(ThreadSafe) {
        let first: USize = start+part*grain;
        let mut last: USize = first+grain;
        if last > end { last = end; }
        let mut count: USize = 0;
        let mut nodes: USize = 0;
        let mut sensors: USize = 0;
        for j in first..last {
            let w: AkAiWork = ai.batch.work[j];
            if w.decide {
                count = count+1; nodes = nodes+len(&ai.minds[w.index].states);
                if ai.minds[w.index].sensor != 0 { sensors = sensors+1; }
            }
        }
        let mut page: AkAiPage = zero<AkAiPage>();
        let mut m: AkMind = zero<AkMind>();
        resize(&mut m.states,nodes);
        resize(&mut page.tracks,last-first);
        resize(&mut page.results,count);
        resize(&mut page.sensors,sensors);
        let mut sensor: USize = 0;
        let mut base: USize = 0;
        let mut next: USize = 0;
        for j in first..last {
            let w: AkAiWork = ai.batch.work[j];
            let src: &AkMind = &ai.minds[w.index];
            let mut cursor: AkAiCursor = zero<AkAiCursor>();
            if w.decide {
                let out: &mut AkAiDecision = &mut page.results[next];
                next = next+1;
                // Copy only the BT input. No route, tile, detour or flow field
                // is cloned and there is no per-agent heap allocation here.
                m.id = src.id; m.target = src.target; m.home = src.home; m.agent = src.agent;
                m.position = src.position; m.facing = src.facing; m.shared = src.shared;
                m.board = src.board; m.status = src.status; m.serial = src.serial; m.moving = src.moving;
                m.time = src.time; m.random = src.random; m.emitted = src.emitted; m.visits = src.visits;
                let n: USize = len(&src.states);
                for i in 0..n { m.states[base+i] = src.states[i]; }
                out.base = base; out.first = len(&page.events);
                let mut sight: AkSightProbe = zero<AkSightProbe>();
                if src.sensor != 0 { sight.memo = ai.vision.entries[src.sensor-1]; }
                let mut ok: Bool = n == len(&scene.world.entities[cast<USize>(m.id.index)-1].tasks);
                while ok {
                    ok = ak_ai_walk_cached(&mut m,scene,&ai.mesh,dt,base,&mut cursor,&ai.vision,&mut sight);
                    if !ok || cursor.key == 0 || cursor.status != 5 { break; }
                    if scripted { push(&mut page.events,AkAiSignal(cursor.code,cursor.value)); }
                    m.emitted = m.emitted+1;
                    cursor.status = 2;
                }
                if src.sensor != 0 {
                    page.sensors[sensor] = sight;
                    sensor = sensor+1; out.probe = sensor;
                }
                out.end = len(&page.events); out.ok = ok; out.cursor = cursor;
                out.board = m.board; out.status = m.status; out.active = m.active; out.moving = m.moving;
                out.random = m.random; out.emitted = m.emitted; out.visits = m.visits; out.facing = m.facing;
                base = base+n;
            }
            if src.moving != 0 { page.tracks[j-first] = ak_ai_prefetch(src,ai,scene,w.decide,cursor); }
        }
        page.states = move m.states;
        return move page;
    }

    fn ak_ai_publish(m: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch,
        host: &mut AkScriptHost, dt: F64, page: &AkAiPage, at: USize, sample: AkAiTrack,
        map: &AkSightMap, probe: &mut AkSightProbe) -> Bool {
        let d: &AkAiDecision = &page.results[at];
        // An exceptional leaf or a queue reaching its limit must fail at the
        // exact sequential instruction, including the preceding side effects.
        if !d.ok || len(&host.pending)+(d.end-d.first) > 4096 {
            return ak_ai_evaluate_cached(m,scene,mesh,search,host,dt,map,probe);
        }
        if d.probe != 0 { *probe = page.sensors[d.probe-1]; }
        for j in d.first..d.end {
            let signal: AkAiSignal = page.events[j];
            if !ak_ai_signal(&*m,host,signal.code,signal.value) { return false; }
        }
        for i in 0..len(&m.states) { m.states[i] = page.states[d.base+i]; }
        m.board = d.board; m.status = d.status; m.active = d.active; m.moving = d.moving;
        m.random = d.random; m.serial = m.serial+1; m.emitted = d.emitted; m.visits = d.visits; m.facing = d.facing;
        if d.cursor.key == 0 { m.time = m.time+dt; return true; }
        return ak_ai_finish_cached(m,scene,mesh,search,host,dt,d.cursor,sample,map,probe);
    }

    fn ak_ai_admissions(ai: &mut AkAiWorld, w: &AkWorld, dt: F64, count: USize, regional: Bool, scheduled: Bool) -> Unit {
        resize(&mut ai.batch.work,0);
        ai.batch.heavy = 0; ai.batch.sensing = false;
        for j in 0..count {
            let mut i: USize = j;
            if regional { i = ai.running[j]; }
            let m: &mut AkMind = &mut ai.minds[i];
            if !m.enabled { continue; }
            ai.batch.stats.active = ai.batch.stats.active+1;
            let target: USize = cast<USize>(m.target.index);
            m.shared = target != 0 && target <= len(&ai.groups) && ai.groups[target-1].tick == ai.tick &&
                ai.groups[target-1].count >= ai.mesh.routing.group;
            let mut job: AkAiWork = AkAiWork(i,0,true,false);
            if scheduled {
                job.slot = ak_sim_slot(w,m.id); job.decide = false;
                if job.slot != 0 {
                    let slot: &AkSimSlot = &w.schedule.members[job.slot-1];
                    job.decide = slot.ran && (slot.flags & U32(1)) != 0;
                    job.bypass = slot.pinned || (slot.path_since != 0 &&
                        w.schedule.tick-slot.path_since >= cast<U64>(w.schedule.policy.delay));
                }
                if !job.decide && m.moving == 0 && m.route.status != 6 {
                    m.time = m.time+dt;
                    continue;
                }
            }
            if job.decide && m.sensor != 0 { ai.batch.sensing = true; }
            if (job.decide && m.sensing) || (!job.decide && m.route.method == 3 && m.route.status == 1) {
                ai.batch.heavy = ai.batch.heavy+1;
            }
            push(&mut ai.batch.work,job);
        }
    }

    fn ak_ai_commit_work(ai: &mut AkAiWorld, scene: &mut AkScene, host: &mut AkScriptHost, dt: F64,
        scheduled: Bool, job: AkAiWork, page: &AkAiPage, decision: USize, offset: USize) -> Bool {
        let m: &mut AkMind = &mut ai.minds[job.index];
        let parallel: Bool = len(&page.tracks) != 0;
        let mut sample: AkAiTrack = zero<AkAiTrack>();
        if parallel { sample = page.tracks[offset]; }
        if scheduled { ai.search.bypass = job.bypass; ai.search.held = false; }
        let mut wake: Bool = false;
        let before: U64 = ai.search.queries;
        let serial: U64 = ai.search.flow.serial;
        if job.decide {
            let mut sight: AkSightProbe = zero<AkSightProbe>();
            if m.sensor != 0 { sight.memo = ai.vision.entries[m.sensor-1]; }
            if parallel {
                if !ak_ai_publish(m,&*scene,&ai.mesh,&mut ai.search,host,dt,page,decision,sample,&ai.vision,&mut sight) { return false; }
                ai.batch.stats.decisions = ai.batch.stats.decisions+1;
            } else if !ak_ai_evaluate_cached(m,&*scene,&ai.mesh,&mut ai.search,host,dt,&ai.vision,&mut sight) { return false; }
            if m.sensor != 0 { ak_sight_commit(&mut ai.vision,m.sensor,&sight); }
            wake = m.moving != 0 && (m.route.status == 6 || m.route.status == 0);
        } else {
            wake = ak_ai_continue_sample(m,&*scene,&ai.mesh,&mut ai.search,dt,sample);
            if parallel && sample.status != 0 { ai.batch.stats.follows = ai.batch.stats.follows+1; }
        }
        if ai.search.queries != before || ai.search.held || ai.search.flow.serial != serial {
            ai.batch.stats.ordered = ai.batch.stats.ordered+1;
        }
        if scheduled { ak_ai_plan_result(&mut scene.world.schedule,job.slot,&ai.search,wake); }
        if m.stride > 0.0 { ai.batch.grid = true; }
        if m.route.status == 6 { ai.mesh.tile_stats.waits = ai.mesh.tile_stats.waits+1; }
        return true;
    }

    fn ak_ai_think(ai: &mut AkAiWorld, scene: &mut AkScene, host: &mut AkScriptHost, dt: F64, scheduled: Bool,
        workers: &AkFrameWorkers, jobs: &mut AkJobStats) -> Bool {
        let n: USize = len(&ai.batch.work);
        let empty: AkAiPage = zero<AkAiPage>();
        // Divide evenly to avoid a thin final wave. On short cheap trees
        // a caller-side pass costs less than copying state and waking lanes.
        if n == 0 { return true; }
        let eligible: Bool = n >= 64 && (n >= 256 || ai.batch.heavy >= 16) &&
            workers.lanes > 1 && ak_jobs_parallel(workers,n,32);
        let parallel: Bool = eligible && ak_ai_dispatch(&mut ai.batch.think,workers.lanes,n);
        let mut begin: U64 = 0;
        if eligible && ai.batch.think.phase < 13 { begin = os_monotonic_ns(); }
        let waves: USize = 1+(n-1)/1024;
        let width: USize = 1+(n-1)/waves;
        let mut start: USize = 0;
        while start < n {
            // Bound transient task copies even for 128-node trees and large armies.
            let mut end: USize = n;
            if end-start > width { end = start+width; }
            let count: USize = end-start;
            let mut grain: USize = 32;
            if workers.lanes > 1 {
                let balanced: USize = 1+(count-1)/(workers.lanes*2);
                if balanced > grain { grain = balanced; }
            }
            if parallel {
                let pages: USize = 1+(count-1)/grain;
                let output: Buffer<AkAiPage> = parallel_map(&workers.pool[0],0,pages,1,ak_ai_decision_page,
                    &*scene,&*ai,start,end,grain,dt,len(&host.instances) != 0);
                ak_jobs_record(jobs,workers,count,grain);
                ak_jobs_record(&mut ai.batch.stats.jobs,workers,count,grain);
                for part in 0..pages {
                    let first: USize = start+part*grain;
                    let mut at: USize = 0;
                    for k in 0..len(&output[part].tracks) {
                        let job: AkAiWork = ai.batch.work[first+k];
                        if !ak_ai_commit_work(ai,scene,host,dt,scheduled,job,&output[part],at,k) { return false; }
                        if job.decide { at = at+1; }
                    }
                }
            } else {
                for j in start..end {
                    let job: AkAiWork = ai.batch.work[j];
                    if !ak_ai_commit_work(ai,scene,host,dt,scheduled,job,&empty,0,0) { return false; }
                }
            }
            start = end;
        }
        if eligible { ak_ai_record_pass(&mut ai.batch.think,parallel,n,begin); }
        return true;
    }

    fn ak_ai_frame_jobs(scene: &mut AkScene, game: &mut AkGameState, seconds: F64, workers: &AkFrameWorkers) -> Bool {
        let ai: &mut AkAiWorld = &mut game.ai;
        ai.batch.stats = zero<AkAiBatchStats>();
        ak_ai_orders(&mut scene.world,ai);
        if !ak_ai_refresh_jobs(ai,&*scene,game.elapsed,workers) { game.host.fault = -80; return false; }
        let grid: Bool = ai.batch.grid;
        ai.batch.grid = false;
        ak_ai_gather(ai,&*scene,grid);
        let scheduled: Bool = scene.world.sim_policy.mode != 0 && scene.world.schedule.tick != 0;
        ai.search.quota = 0; ai.search.issued = 0; ai.search.held = false; ai.search.bypass = false;
        if scheduled { ai.search.quota = cast<USize>(scene.world.schedule.policy.paths); }
        let regional: Bool = scene.world.simulation.stats.sources != 0;
        let mut count: USize = len(&ai.minds);
        if regional { count = len(&ai.running); }
        let pending: USize = len(&game.host.pending);
        ak_ai_admissions(ai,&scene.world,seconds,count,regional,scheduled);
        if ai.batch.sensing {
            ak_sight_prepare(&mut ai.vision,&ai.mesh);
            ak_query_begin(&mut scene.physics);
        }
        if !ak_ai_think(ai,scene,&mut game.host,seconds,scheduled,workers,&mut game.jobs) {
            ak_query_end(&mut scene.physics); ai.search.quota = 0; game.host.fault = -83; return false;
        }
        ai.batch.stats.messages = len(&game.host.pending)-pending;
        if scheduled {
            let s: &mut AkSimSchedule = &mut scene.world.schedule;
            s.stats.paths = ai.search.issued;
            s.searches = saturating_add(s.searches,cast<U64>(s.stats.paths));
            s.stalls = saturating_add(s.stalls,cast<U64>(s.stats.waiting));
            ai.search.quota = 0;
        }
        if ai.batch.grid && !grid { ak_ai_reindex(ai,&*scene,count,regional); }
        if ai.batch.grid && !scene.physics.query.active && len(&scene.physics.colliders) >= 16 { ak_query_begin(&mut scene.physics); }
        let old: U64 = ai.changes;
        if !ak_ai_motion_jobs(scene,ai,workers,&mut game.jobs,seconds,scheduled,regional,count) {
            ak_query_end(&mut scene.physics); game.host.fault = -83; return false;
        }
        ak_query_end(&mut scene.physics);
        if ai.changes != old { game.changed = true; }
        ai.batch.waves = saturating_add(ai.batch.waves,cast<U64>(ai.batch.stats.jobs.waves));
        ai.batch.evaluated = saturating_add(ai.batch.evaluated,cast<U64>(ai.batch.stats.decisions));
        ai.batch.moved = saturating_add(ai.batch.moved,cast<U64>(ai.batch.stats.motion));
        ai.batch.ordered = saturating_add(ai.batch.ordered,cast<U64>(ai.batch.stats.ordered));
        return true;
    }
}
