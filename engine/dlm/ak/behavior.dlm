module ak.behavior
import ak.script_runtime

native {
    // Status 0 is inactive, 1 running, 2 success, 3 failure. Node links are one-based.
    fn ak_ai_status(status: U32) -> Utf8 {
        if status == 1 { return "Running"; }
        if status == 2 { return "Success"; }
        if status == 3 { return "Failure"; }
        return "Idle";
    }
    fn ak_ai_result(ok: Bool) -> U32 { if ok { return 2; } return 3; }
    fn ak_ai_flat(v: AkVec3) -> AkVec3 { return AkVec3(v.x,0.0,v.z); }
    fn ak_ai_random(mind: &mut AkMind) -> F32 {
        mind.random = wrapping_add(wrapping_mul(mind.random,U32(1664525)),U32(1013904223));
        return cast<F32>(mind.random >> 8)/16777216.0;
    }
    fn ak_ai_foot(scene: &AkScene, mesh: &AkNavMesh, id: AkEntityId) -> AkVec3 {
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        let mut p: AkVec3 = ak_world_relative(ak_ecs_position(e),mesh.origin,1024.0);
        if e.agent.mode != 0 { p.y = p.y-e.agent.offset; }
        return p;
    }
    // A segment entirely beyond one local slab cannot hit the box. Use
    // the same projections as the shape cast, including a rounding margin
    // at contacts. Edges, grazing hits and rounded shapes keep the exact cast.
    fn ak_ai_outside(origin: AkVec3, travel: AkVec3, axis: AkVec3, extent: F32) -> Bool {
        let start: F32 = ak_geo_dot(origin,axis);
        if abs(start) <= extent { return false; }
        let delta: F32 = ak_geo_dot(travel,axis);
        let edge: F32 = extent+0.000002*(1.0+abs(start)+abs(delta));
        return (start > edge && start+delta > edge) || (start < -edge && start+delta < -edge);
    }

    fn ak_sight_same(a: &AkPhysicsShape, b: &AkPhysicsShape) -> Bool {
        return a.kind == b.kind && ak_query_vec(a.box_.center,b.box_.center) && ak_query_vec(a.box_.extent,b.box_.extent) &&
            ak_query_vec(a.box_.x,b.box_.x) && ak_query_vec(a.box_.y,b.box_.y) && ak_query_vec(a.box_.z,b.box_.z) &&
            ak_query_vec(a.a,b.a) && ak_query_vec(a.b,b.b) && a.radius == b.radius;
    }

    // Nav volumes live in mesh-local coordinates. Compare actual occluders:
    // ordinary tile paging must not flush a stationary observer's cache.
    fn ak_sight_prepare(map: &mut AkSightMap, mesh: &AkNavMesh) -> Unit {
        let mut count: USize = 0;
        for i in 0..len(&mesh.volumes) {
            if mesh.volumes[i].cost == 0.0 && mesh.volumes[i].owner == 0 { count = count+1; }
        }
        let rebuild: Bool = map.tree.builds == 0 || count != len(&map.geometry) || !ak_query_equal(map.origin,mesh.origin);
        if rebuild {
            map.origin = mesh.origin;
            resize(&mut map.geometry,count); resize(&mut map.tree.leaves,count);
        }
        let mut index: USize = 0;
        for i in 0..len(&mesh.volumes) {
            let v: &AkNavVolume = &mesh.volumes[i];
            if v.cost != 0.0 || v.owner != 0 { continue; }
            let k: USize = index; index = index+1;
            if !rebuild && ak_sight_same(&map.geometry[k].shape,&v.shape) { continue; }
            map.geometry[k] = *v;
            let leaf: AkPhysicsProxy = ak_query_box(zero<AkWorldPosition>(),ak_pc_bounds(v.shape),k);
            if rebuild { map.tree.leaves[k] = leaf; }
            else { ak_query_refit(&mut map.tree,k,leaf); }
        }
        if rebuild || (count >= 16 && map.tree.edits >= 8*count) { ak_query_build(&mut map.tree); }
    }

    fn ak_sight_blocker(v: &AkNavVolume, eye: AkVec3, diff: AkVec3) -> Bool {
        if v.shape.kind == 1 {
            let box_: &AkPhysicsBox = &v.shape.box_;
            let from: AkVec3 = ak_geo_subtract(eye,box_.center);
            if ak_ai_outside(from,diff,box_.x,box_.extent.x) || ak_ai_outside(from,diff,box_.z,box_.extent.z) ||
                ak_ai_outside(from,diff,box_.y,box_.extent.y) { return false; }
        }
        return ak_pc_cast(v.shape,eye,diff,0.0,1.0).hit;
    }

    fn ak_sight_walls(map: &AkSightMap, mesh: &AkNavMesh, eye: AkVec3, diff: AkVec3, stats: &mut AkSightStats) -> USize {
        let t: &AkQueryTree = &map.tree;
        if t.builds == 0 {
            for i in 0..len(&mesh.volumes) {
                let v: &AkNavVolume = &mesh.volumes[i];
                if v.cost != 0.0 || v.owner != 0 { continue; }
                stats.volumes = stats.volumes+1;
                if ak_sight_blocker(v,eye,diff) { return i+1; }
            }
            return 0;
        }
        if len(&map.geometry) == 0 { return 0; }
        let region: AkPhysicsProxy = ak_query_range(zero<AkWorldPosition>(),eye,diff,0.0);
        if len(&t.nodes) == 0 || t.unsafe_bounds != 0 || !ak_query_safe(region) {
            for i in 0..len(&map.geometry) {
                stats.volumes = stats.volumes+1;
                if ak_sight_blocker(&map.geometry[i],eye,diff) { return i+1; }
            }
            return 0;
        }
        let mut i: USize = 0;
        while i < len(&t.nodes) {
            let node: &AkQueryNode = &t.nodes[i];
            if !ak_query_intersects(&node.box_,&region) { i = node.stop; continue; }
            i = i+1;
            if i != node.stop { continue; }
            stats.volumes = stats.volumes+1;
            if ak_sight_blocker(&map.geometry[node.box_.collider],eye,diff) { return node.box_.collider+1; }
        }
        return 0;
    }

    fn ak_sight_commit(map: &mut AkSightMap, sensor: USize, probe: &AkSightProbe) -> Unit {
        if sensor == 0 || probe.stats.checks == 0 { return; }
        map.entries[sensor-1] = probe.memo;
        let stats: &mut AkSightStats = &mut map.stats;
        stats.checks = saturating_add(stats.checks,probe.stats.checks);
        stats.hits = saturating_add(stats.hits,probe.stats.hits);
        stats.invalid = saturating_add(stats.invalid,probe.stats.invalid);
        stats.rays = saturating_add(stats.rays,probe.stats.rays);
        stats.candidates = saturating_add(stats.candidates,probe.stats.candidates);
        stats.volumes = saturating_add(stats.volumes,probe.stats.volumes);
        stats.linear = saturating_add(stats.linear,probe.stats.linear);
    }

    fn ak_ai_sight(scene: &AkScene, mesh: &AkNavMesh, mind: &AkMind, target: AkVec3, limit: F32) -> Bool {
        let map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        return ak_ai_visibility(scene,mesh,mind,target,limit,&map,&mut probe);
    }

    fn ak_ai_visibility(scene: &AkScene, mesh: &AkNavMesh, mind: &AkMind, target: AkVec3, limit: F32,
        map: &AkSightMap, probe: &mut AkSightProbe) -> Bool {
        let diff: AkVec3 = ak_geo_subtract(target,mind.position);
        let distance: F32 = ak_geo_length(diff);
        if distance > limit || !is_finite(distance) { return false; }
        if distance <= 0.0001 { return true; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(mind.id.index)-1];
        let forward: AkVec3 = ak_geo_rotate(ak_transform_quat_from_euler(e.transform.value.rotation),AkVec3(0.0,0.0,1.0));
        if ak_geo_dot(forward,diff) < distance*cos(mind.agent.fov*0.00872664626) { return false; }
        let mut eye: AkVec3 = mind.position; eye.y = eye.y+mesh.profile.height*0.75;
        // FOV, range and target liveness are always checked before reuse.
        // A cache entry represents one exact segment, never a time window.
        let old: AkSightMemo = probe.memo;
        let q: &AkQueryIndex = &scene.physics.query;
        let start: AkWorldPosition = ak_world_add_offset(mesh.origin,eye,1024.0);
        let mut wall_id: USize = 0;
        if old.wall { wall_id = old.winner; }
        let same: Bool = old.valid && old.layout == map.tree.builds && old.source.index == mind.id.index &&
            old.source.generation == mind.id.generation && old.target.index == mind.target.index &&
            old.target.generation == mind.target.generation && ak_query_vec(old.eye,eye) && ak_query_vec(old.travel,diff) &&
            (old.walls == map.tree.serial || ak_query_unchanged(&map.tree,ak_query_range(zero<AkWorldPosition>(),eye,diff,0.0),
                old.walls,wall_id,&q.stamps,mind.id,false));
        probe.stats.checks = probe.stats.checks+1;
        if same && (old.wall || (q.active && old.build == q.tree.builds && (old.version == q.tree.serial ||
            ak_query_unchanged(&q.tree,ak_query_range(start,zero<AkVec3>(),diff,0.0),old.version,old.winner,&q.stamps,mind.id,true)))) {
            probe.stats.hits = probe.stats.hits+1;
            probe.memo.version = q.tree.serial; probe.memo.walls = map.tree.serial;
            return old.visible;
        }
        if old.valid { probe.stats.invalid = probe.stats.invalid+1; }
        if !same { wall_id = ak_sight_walls(map,mesh,eye,diff,&mut probe.stats); }
        let wall: Bool = wall_id != 0;
        let mut memo: AkSightMemo = AkSightMemo(q.active && map.tree.builds != 0,false,wall,mind.id,mind.target,
            eye,diff,q.tree.serial,q.tree.builds,wall_id,map.tree.serial,map.tree.builds);
        if !wall {
            let mut tested: USize = 0;
            let hit: AkPhysicsHit = ak_physics_query_count(&scene.physics,start,diff,0.0,14,mind.id,U32(0xffffffff),true,false,0,&mut tested);
            probe.stats.rays = probe.stats.rays+1;
            probe.stats.candidates = probe.stats.candidates+cast<U64>(tested);
            if len(&scene.physics.colliders) != 0 && (!q.active || len(&q.tree.nodes) == 0 || q.tree.unsafe_bounds != 0) {
                probe.stats.linear = probe.stats.linear+1;
            }
            if hit.hit { memo.winner = hit.collider+1; }
            memo.visible = !hit.hit || hit.entity.index == mind.target.index;
        }
        probe.memo = memo;
        return memo.visible;
    }

    fn ak_ai_navigate(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, key: USize, goal: AkVec3, stop: F32) -> U32 {
        return ak_ai_navigate_mode(mind,mesh,search,key,goal,stop,false);
    }

    // Distinguish a CPU-budget wait from a WORLD3 residency wait. A deferred
    // request must not count as a failed route or start the blocked-door timer.
    fn ak_ai_admit(mind: &mut AkMind, search: &mut AkSearch) -> Bool {
        if search.quota == 0 { return true; }
        if search.issued >= search.quota && !search.bypass {
            search.held = true;
            mind.route.status = 7; mind.route.length = 0.0; mind.route.cursor = 0;
            resize(&mut mind.route.points,0); resize(&mut mind.route.tiles,0);
            return false;
        }
        search.issued = search.issued+1;
        return true;
    }

    fn ak_ai_navigate_mode(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, key: USize,
        goal: AkVec3, stop: F32, share: Bool) -> U32 {
        return ak_ai_navigate_sample(mind,mesh,search,key,goal,stop,share,zero<AkAiTrack>());
    }

    fn ak_ai_navigate_sample(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, key: USize,
        goal: AkVec3, stop: F32, share: Bool, sample: AkAiTrack) -> U32 {
        let direct: AkVec3 = ak_geo_subtract(goal,mind.position);
        if ak_geo_length(ak_ai_flat(direct)) <= ak_pc_max(stop+0.0001,0.001) && abs(direct.y) <= mesh.profile.step+0.001 {
            mind.moving = 0; return 2;
        }
        let delta: AkVec3 = ak_geo_subtract(goal,mind.destination);
        let moved: Bool = ak_geo_length_squared(delta) > 0.0001;
        let waiting: Bool = mind.route.status == 6 || mind.route.status == 7;
        if mesh.side != 0 && mind.route.status == 4 && mind.blocked != 0 {
            // A permanently separated floor must not trigger speculative
            // streaming every repath interval. An opened door wakes it now.
            if !moved && mind.moving == key && mind.blocked == mesh.revision && mind.time < mind.blocked_until &&
                ak_tile_same(mind.blocked_at,ak_tile_key(mesh,mind.position)) { return 3; }
            mind.blocked = 0; mind.retry = mind.time;
        }
        if mind.moving != key || waiting || mind.route.status == 0 || (mind.time >= mind.retry && (moved || mind.route.status > 1 || mind.stalled > 0.4)) {
            let request: Bool = mind.moving != key || moved;
            if request || (!waiting && mind.route.status != 0) { resize(&mut mind.detour,0); }
            mind.moving = key; mind.destination = goal; mind.retry = mind.time+cast<F64>(mind.agent.repath);
            mind.stalled = 0.0;
            let position: AkVec3 = mind.position;
            let mut leg: AkVec3 = ak_nav_leg(mesh,position,goal);
            if mesh.side != 0 {
                let limit: F32 = mesh.profile.cell*4000000.0;
                if abs(goal.x) > limit || abs(goal.z) > limit || abs(position.x) > limit || abs(position.z) > limit { return 3; }
                if !ak_nav_loaded(mesh,position) || !ak_nav_loaded(mesh,leg) {
                    if mind.route.status != 6 {
                        mind.route.status = 6; mind.route.length = 0.0; mind.route.cursor = 0;
                        resize(&mut mind.route.points,0); resize(&mut mind.route.tiles,0);
                    }
                    return 1;
                }
            }
            if !ak_ai_admit(mind,search) { return 1; }
            if mesh.side != 0 && mesh.routing.mode != 1 && (leg.x != goal.x || leg.z != goal.z) {
                leg = ak_nav_checkpoint(mesh,position,leg,goal);
            }
            let mut method: U32 = mesh.routing.mode;
            if method == 0 && share { method = 3; }
            if !ak_nav_path_mode(mesh,search,position,leg,&mut mind.route,method) {
                let preload: Bool = mesh.side != 0 && (request || mesh.tile_stats.queued != 0);
                if preload || (mind.route.status == 4 && ak_nav_bridge(mesh,search,position,leg,&mut mind.detour)) {
                    search.failed = search.failed-1; mind.route.status = 6; return 1;
                }
                if mesh.side != 0 && mind.route.status == 4 && method != 1 {
                    mind.blocked = mesh.revision; mind.blocked_at = ak_tile_key(mesh,position);
                    mind.blocked_until = mind.time+cast<F64>(ak_pc_max(2.0,mind.agent.repath));
                }
                return 3;
            }
            mind.blocked = 0;
            mind.route.partial = leg.x != goal.x || leg.z != goal.z;
            if mind.route.method == 3 {
                mind.field_goal = ak_nav_project(mesh,leg,mesh.profile.snap); mind.field_epoch = mesh.epoch;
            }
            return ak_ai_follow(mind,mesh,search,stop,moved);
        }
        return ak_ai_follow_sample(mind,mesh,search,stop,moved,sample);
    }

    // The sample is computed against a read-only graph. Zero status asks the
    // owner to refresh a field or reattach an evicted route in request order.
    record AkAiTrack repr(C) {
        status: U32; cursor: USize; direction: AkVec3; stride: F32;
        field: USize; sample: Bool; grounded: Bool; partial: Bool; retry: Bool;
    }

    fn ak_ai_track(m: &AkMind, mesh: &AkNavMesh, flow: &AkFlowCache, stop: F32, moved: Bool) -> AkAiTrack {
        let mut out: AkAiTrack = zero<AkAiTrack>();
        if m.route.status != 1 { return out; }
        let count: USize = len(&m.route.points);
        out.cursor = m.route.cursor;
        if m.route.method == 3 && count != 0 {
            if m.field_epoch != mesh.epoch { return out; }
            let at: AkNavHit = ak_nav_ground(mesh,m.position);
            out.grounded = at.poly != 0;
            if at.poly != 0 && at.poly == m.field_goal.poly {
                out.cursor = count-1;
            } else {
                let dir: AkVec3 = ak_flow_vector(mesh,flow,at.poly,m.position,m.field_goal);
                if ak_geo_length_squared(dir) > 0.0001 {
                    let end: AkVec3 = m.route.points[count-1];
                    out.field = m.field_goal.poly; out.sample = true; out.direction = dir;
                    out.stride = ak_pc_max(mesh.profile.cell,ak_geo_length(ak_ai_flat(ak_geo_subtract(end,m.position))));
                    out.status = 1;
                    return out;
                }
                if out.cursor != count-1 { return out; }
            }
        }
        while out.cursor < count {
            let final_: Bool = out.cursor+1 == count && !m.route.partial;
            let to: AkVec3 = ak_geo_subtract(m.route.points[out.cursor],m.position);
            let d: F32 = ak_geo_length(ak_ai_flat(to));
            let mut tolerance: F32 = 0.001;
            if final_ { tolerance = ak_pc_max(stop+0.0001,0.001); }
            if d <= tolerance {
                if final_ && moved { out.retry = true; out.status = 1; return out; }
                out.cursor = out.cursor+1; continue;
            }
            out.direction = ak_geo_scale(ak_ai_flat(to),1.0/d);
            out.stride = d;
            if final_ { out.stride = d-stop; }
            out.status = 1; return out;
        }
        if m.route.partial { out.partial = true; out.status = 1; }
        else { out.status = 2; }
        return out;
    }

    fn ak_ai_follow_sample(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, stop: F32, moved: Bool,
        sample: AkAiTrack) -> U32 {
        if mind.route.status != 1 { return 3; }
        let count: USize = len(&mind.route.points);
        let mut out: AkAiTrack = sample;
        // An earlier decision can evict the sampled field in the same tick.
        // The graph is fixed across this barrier and fields are deterministic.
        if out.sample && ak_flow_lookup(mesh,&search.flow,out.field) == 0 { out.status = 0; }
        if out.status == 0 {
            if mind.route.method == 3 && count != 0 && mind.field_epoch != mesh.epoch {
                let end: AkVec3 = mind.route.points[count-1];
                mind.field_goal = ak_nav_project(mesh,end,mesh.profile.snap); mind.field_epoch = mesh.epoch;
                if mind.field_goal.poly != 0 {
                    if search.quota != 0 && ak_flow_lookup(mesh,&search.flow,mind.field_goal.poly) == 0 &&
                        !ak_ai_admit(mind,search) { return 1; }
                    ak_flow_field_prepare(mesh,&mut search.flow,mind.field_goal);
                }
            }
            out = ak_ai_track(&*mind,mesh,&search.flow,stop,moved);
            if out.status == 0 {
                if count == 0 { return 3; }
                let end: AkVec3 = mind.route.points[count-1];
                let position: AkVec3 = mind.position; let partial: Bool = mind.route.partial;
                mind.grounded = out.grounded;
                if !ak_ai_admit(mind,search) { return 1; }
                if !ak_nav_path_mode(mesh,search,position,end,&mut mind.route,0) { return 3; }
                mind.route.partial = partial; search.fallback = search.fallback+1;
                out = ak_ai_track(&*mind,mesh,&search.flow,stop,moved);
                if out.status == 0 { return 3; }
            }
        }
        if mind.route.method == 3 && count != 0 { mind.grounded = out.grounded; }
        if out.sample { search.samples = search.samples+1; }
        mind.route.cursor = out.cursor;
        if out.retry { mind.retry = mind.time; }
        if out.partial { mind.route.status = 0; resize(&mut mind.detour,0); }
        if out.status == 2 { mind.moving = 0; }
        if out.stride > 0.0 { mind.direction = out.direction; mind.facing = out.direction; mind.stride = out.stride; }
        return out.status;
    }

    fn ak_ai_follow(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, stop: F32, moved: Bool) -> U32 {
        return ak_ai_follow_sample(mind,mesh,search,stop,moved,zero<AkAiTrack>());
    }

    // Private suspension codes 4 and 5 are consumed before publishing a BT status.
    record AkAiCursor repr(C) {
        key: USize; remaining: USize; status: U32; goal: AkVec3; stop: F32; share: Bool; code: U32; value: F64;
    }

    fn ak_ai_action(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, index: USize, node: AkTask,
        entered: Bool, dt: F64, cursor: &mut AkAiCursor) -> U32 {
        let map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        return ak_ai_action_cached(mind,scene,mesh,index,node,entered,dt,cursor,&map,&mut probe);
    }

    fn ak_ai_action_cached(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, index: USize, node: AkTask,
        entered: Bool, dt: F64, cursor: &mut AkAiCursor,
        map: &AkSightMap, probe: &mut AkSightProbe) -> U32 {
        let k: U32 = node.kind; let slot: USize = cast<USize>(node.slot);
        let value: F64 = node.value;
        if k == 8 {
            if entered { mind.states[index].until = mind.time+value; }
            if mind.time+dt+0.000000001 >= mind.states[index].until { return 2; }
            return 1;
        }
        if k == 21 { return 2; }
        if k == 22 { return 3; }
        if k == 16 { mind.board[slot] = value; return 2; }
        if k == 17 {
            let sum: F64 = mind.board[slot]+value;
            if !is_finite(sum) || abs(sum) > 1.0e12 { return 3; }
            mind.board[slot] = sum; return 2;
        }
        if k == 18 { return ak_ai_result(mind.board[slot] >= value); }
        if k == 19 {
            cursor.code = cast<U32>(value); cursor.value = mind.board[slot];
            return 5;
        }
        let has: Bool = ak_ecs_row(&scene.world,mind.target) != 0;
        if k == 14 { return ak_ai_result(has); }
        let mut stop: F32 = mind.agent.stop;
        if value > 0.0 && k != 20 { stop = cast<F32>(value); }
        let mut goal: AkVec3 = ak_world_relative(mind.home,mesh.origin,1024.0);
        goal.y = goal.y-mind.agent.offset;
        if k == 10 { goal = ak_geo_add(goal,node.point); }
        else if k == 20 {
            if entered {
                let mut found: Bool = false;
                for attempt in 0..12 {
                    let angle: F32 = ak_ai_random(mind)*6.2831853;
                    let radius: F32 = sqrt(ak_ai_random(mind))*cast<F32>(value);
                    let candidate: AkVec3 = ak_geo_add(goal,AkVec3(cos(angle)*radius,0.0,sin(angle)*radius));
                    let hit: AkNavHit = ak_nav_project(mesh,candidate,mesh.profile.snap);
                    if hit.poly == 0 { continue; }
                    mind.states[index].destination = hit.point; found = true; break;
                }
                if !found { return 3; }
            }
            goal = mind.states[index].destination;
        } else if k != 11 {
            if !has { return 3; }
            goal = ak_ai_foot(scene,mesh,mind.target);
            let delta: AkVec3 = ak_geo_subtract(goal,mind.position);
            if k == 12 { return ak_ai_result(ak_geo_length(delta) <= cast<F32>(value)); }
            if k == 13 {
                let mut distance: F32 = mind.agent.range_;
                if value > 0.0 { distance = cast<F32>(value); }
                return ak_ai_result(ak_ai_visibility(scene,mesh,&*mind,goal,distance,map,probe));
            }
            if k == 15 { mind.facing = ak_ai_flat(delta); return 2; }
            goal = ak_geo_add(goal,node.point);
        }
        cursor.goal = goal; cursor.stop = stop; cursor.share = mind.shared && k == 9;
        return 4;
    }

    // Iterative depth-first evaluation. Reactive branches recheck their guards before resuming.
    fn ak_ai_walk(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, dt: F64, base: USize, cursor: &mut AkAiCursor) -> Bool {
        let map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        return ak_ai_walk_cached(mind,scene,mesh,dt,base,cursor,&map,&mut probe);
    }

    fn ak_ai_walk_cached(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, dt: F64, base: USize, cursor: &mut AkAiCursor,
        map: &AkSightMap, probe: &mut AkSightProbe) -> Bool {
        let tasks: &Buffer<AkTask> = &scene.world.entities[cast<USize>(mind.id.index)-1].tasks;
        let count: USize = len(tasks);
        if count == 0 || count > len(&mind.states)-base { return false; }
        let mut key: USize = 1; let mut child: USize = 0; let mut status: U32 = 0;
        let mut budget: USize = count*2;
        if cursor.key == 0 {
            mind.serial = mind.serial+1; mind.active = 0;
        } else {
            child = cursor.key; status = cursor.status; budget = cursor.remaining;
            mind.states[base+child-1].status = status;
            key = cast<USize>(tasks[child-1].parent);
        }
        while key != 0 {
            if budget == 0 || key > count { return false; }
            budget = budget-1;
            let i: USize = key-1; let node: AkTask = tasks[i]; let k: U32 = node.kind;
            if child == 0 {
                let entered: Bool = mind.states[base+i].status != 1 || mind.states[base+i].stamp+1 != mind.serial;
                mind.states[base+i].stamp = mind.serial; mind.visits = mind.visits+1;
                if entered { mind.states[base+i].resume = 0; mind.states[base+i].count = 0; }
                if ak_task_children(k) == 0 {
                    mind.active = key;
                    status = ak_ai_action_cached(mind,scene,mesh,base+i,node,entered,dt,cursor,map,probe);
                    if status >= 4 {
                        cursor.key = key; cursor.remaining = budget; cursor.status = status;
                        return true;
                    }
                    if status == 0 { return false; }
                } else {
                    if k == 23 && entered { mind.states[base+i].until = mind.time+node.value; }
                    let mut first: USize = mind.states[base+i].first;
                    if (k == 1 || k == 2) && mind.states[base+i].resume != 0 { first = mind.states[base+i].resume; }
                    if (k == 7 && mind.states[base+i].cooldown > mind.time) || (k == 23 && mind.time >= mind.states[base+i].until) { first = 0; }
                    if first != 0 { key = first; continue; }
                    status = 3;
                }
            } else if k <= 4 {
                let sequence: Bool = k == 1 || k == 3;
                if (sequence && status == 2) || (!sequence && status == 3) {
                    let next: USize = mind.states[base+child-1].next;
                    if next != 0 { child = 0; key = next; continue; }
                }
                if status == 1 { mind.states[base+i].resume = child; }
            } else if k == 5 && status != 1 { status = U32(5)-status; }
            else if k == 6 && status == 2 {
                mind.states[base+i].count = wrapping_add(mind.states[base+i].count,U32(1));
                if node.value == 0.0 || mind.states[base+i].count < cast<U32>(node.value) { status = 1; }
            } else if k == 7 && status == 2 { mind.states[base+i].cooldown = mind.time+dt+node.value; }
            mind.states[base+i].status = status;
            child = key; key = cast<USize>(node.parent);
        }
        for i in 0..count {
            if mind.states[base+i].stamp != mind.serial { mind.states[base+i].status = 0; }
        }
        if mind.moving != 0 && mind.states[base+mind.moving-1].stamp != mind.serial { mind.moving = 0; }
        mind.status = status; mind.time = mind.time+dt;
        cursor.key = 0;
        return true;
    }

    fn ak_ai_signal(mind: &AkMind, host: &mut AkScriptHost, code: U32, value: F64) -> Bool {
        if len(&host.instances) == 0 { return true; }
        let mut msg: AkMessage = zero<AkMessage>();
        msg.kind = 9; msg.code = code; msg.source = ak_script_ref(mind.id);
        msg.peer = ak_script_ref(mind.target); msg.channel = mind.agent.channel; msg.value = value;
        return ak_script_send(host,zero<AkScriptRef>(),msg);
    }

    fn ak_ai_resolve(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost,
        cursor: AkAiCursor, sample: AkAiTrack) -> U32 {
        if cursor.status == 5 {
            if !ak_ai_signal(&*mind,host,cursor.code,cursor.value) { return 0; }
            mind.emitted = mind.emitted+1;
            return 2;
        }
        return ak_ai_navigate_sample(mind,mesh,search,cursor.key,cursor.goal,cursor.stop,cursor.share,sample);
    }

    fn ak_ai_leaf(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost,
                  index: USize, node: AkTask, entered: Bool, dt: F64) -> U32 {
        let mut cursor: AkAiCursor = zero<AkAiCursor>();
        cursor.key = index+1;
        let result: U32 = ak_ai_action(mind,scene,mesh,index,node,entered,dt,&mut cursor);
        if result < 4 { return result; }
        cursor.status = result;
        return ak_ai_resolve(mind,mesh,search,host,cursor,zero<AkAiTrack>());
    }

    // Only the owner has access to the script queue, path budget and mutable
    // search caches. Resume after the suspended leaf without replaying guards,
    // board writes, random draws, counters or events.
    fn ak_ai_finish(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch,
        host: &mut AkScriptHost, dt: F64, suspended: AkAiCursor, prefetch: AkAiTrack) -> Bool {
        let map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        return ak_ai_finish_cached(mind,scene,mesh,search,host,dt,suspended,prefetch,&map,&mut probe);
    }

    fn ak_ai_finish_cached(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch,
        host: &mut AkScriptHost, dt: F64, suspended: AkAiCursor, prefetch: AkAiTrack,
        map: &AkSightMap, probe: &mut AkSightProbe) -> Bool {
        let mut cursor: AkAiCursor = suspended;
        let mut sample: AkAiTrack = prefetch;
        while cursor.key != 0 {
            cursor.status = ak_ai_resolve(mind,mesh,search,host,cursor,sample);
            if cursor.status == 0 { return false; }
            sample = zero<AkAiTrack>();
            if !ak_ai_walk_cached(mind,scene,mesh,dt,0,&mut cursor,map,probe) { return false; }
        }
        return true;
    }

    fn ak_ai_evaluate(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost, dt: F64) -> Bool {
        let map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        return ak_ai_evaluate_cached(mind,scene,mesh,search,host,dt,&map,&mut probe);
    }

    fn ak_ai_evaluate_cached(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost, dt: F64,
        map: &AkSightMap, probe: &mut AkSightProbe) -> Bool {
        if len(&mind.states) != len(&scene.world.entities[cast<USize>(mind.id.index)-1].tasks) { return false; }
        let mut cursor: AkAiCursor = zero<AkAiCursor>();
        if !ak_ai_walk_cached(mind,scene,mesh,dt,0,&mut cursor,map,probe) { return false; }
        return ak_ai_finish_cached(mind,scene,mesh,search,host,dt,cursor,zero<AkAiTrack>(),map,probe);
    }
}
