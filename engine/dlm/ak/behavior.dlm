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
    fn ak_ai_sight(scene: &AkScene, mesh: &AkNavMesh, mind: &AkMind, target: AkVec3, limit: F32) -> Bool {
        let diff: AkVec3 = ak_geo_subtract(target,mind.position);
        let distance: F32 = ak_geo_length(diff);
        if distance > limit || !is_finite(distance) { return false; }
        if distance <= 0.0001 { return true; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(mind.id.index)-1];
        let forward: AkVec3 = ak_geo_rotate(ak_transform_quat_from_euler(e.transform.value.rotation),AkVec3(0.0,0.0,1.0));
        if ak_geo_dot(forward,diff) < distance*cos(mind.agent.fov*0.00872664626) { return false; }
        let mut eye: AkVec3 = mind.position; eye.y = eye.y+mesh.profile.height*0.75;
        for i in 0..len(&mesh.volumes) {
            let v: AkNavVolume = mesh.volumes[i];
            if v.cost == 0.0 && v.owner == 0 && ak_pc_cast(v.shape,eye,diff,0.0,1.0).hit { return false; }
        }
        let hit: AkPhysicsHit = ak_physics_sweep(&scene.physics,ak_world_add_offset(mesh.origin,eye,1024.0),diff,0.0,14,mind.id);
        return !hit.hit || hit.entity.index == mind.target.index;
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
        }
        return ak_ai_follow(mind,mesh,search,stop,moved);
    }

    fn ak_ai_follow(mind: &mut AkMind, mesh: &AkNavMesh, search: &mut AkSearch, stop: F32, moved: Bool) -> U32 {
        if mind.route.status != 1 { return 3; }
        let count: USize = len(&mind.route.points);
        if mind.route.method == 3 && count != 0 {
            // The field follows the actual polygon after crowd separation, even
            // when an agent was pushed sideways off the original funnel.
            let end: AkVec3 = mind.route.points[count-1];
            if mind.field_epoch != mesh.epoch {
                mind.field_goal = ak_nav_project(mesh,end,mesh.profile.snap); mind.field_epoch = mesh.epoch;
                if mind.field_goal.poly != 0 {
                    if search.quota != 0 && ak_flow_lookup(mesh,&search.flow,mind.field_goal.poly) == 0 &&
                        !ak_ai_admit(mind,search) { return 1; }
                    ak_flow_field_prepare(mesh,&mut search.flow,mind.field_goal);
                }
            }
            let at: AkNavHit = ak_nav_ground(mesh,mind.position);
            mind.grounded = at.poly != 0;
            let dir: AkVec3 = ak_flow_vector(mesh,&search.flow,at.poly,mind.position,mind.field_goal);
            if at.poly != 0 && at.poly == mind.field_goal.poly {
                mind.route.cursor = count-1;
            } else if ak_geo_length_squared(dir) > 0.0001 {
                search.samples = search.samples+1;
                mind.direction = dir; mind.facing = dir;
                mind.stride = ak_pc_max(mesh.profile.cell,ak_geo_length(ak_ai_flat(ak_geo_subtract(end,mind.position))));
                return 1;
            } else if mind.route.cursor != count-1 {
                // A bounded LRU can retire a field mid-route. Reattach from
                // the current position once without displacing another field.
                let position: AkVec3 = mind.position; let partial: Bool = mind.route.partial;
                if !ak_ai_admit(mind,search) { return 1; }
                if !ak_nav_path_mode(mesh,search,position,end,&mut mind.route,0) { return 3; }
                mind.route.partial = partial; search.fallback = search.fallback+1;
            }
        }
        let waypoints: USize = len(&mind.route.points);
        while mind.route.cursor < waypoints {
            let final_: Bool = mind.route.cursor+1 == waypoints && !mind.route.partial;
            let to: AkVec3 = ak_geo_subtract(mind.route.points[mind.route.cursor],mind.position);
            let d: F32 = ak_geo_length(ak_ai_flat(to));
            let mut tolerance: F32 = 0.001;
            if final_ { tolerance = ak_pc_max(stop+0.0001,0.001); }
            if d <= tolerance {
                if final_ && moved { mind.retry = mind.time; return 1; }
                mind.route.cursor = mind.route.cursor+1; continue;
            }
            mind.direction = ak_geo_scale(ak_ai_flat(to),1.0/d);
            mind.facing = mind.direction; mind.stride = d;
            if final_ { mind.stride = d-stop; }
            return 1;
        }
        if mind.route.partial { mind.route.status = 0; resize(&mut mind.detour,0); return 1; }
        mind.moving = 0;
        return 2;
    }

    fn ak_ai_leaf(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost,
                  index: USize, node: AkTask, entered: Bool, dt: F64) -> U32 {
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
            if len(&host.instances) != 0 {
                let mut msg: AkMessage = zero<AkMessage>();
                msg.kind = 9; msg.code = cast<U32>(value); msg.source = ak_script_ref(mind.id);
                msg.peer = ak_script_ref(mind.target); msg.channel = mind.agent.channel; msg.value = mind.board[slot];
                if !ak_script_send(host,zero<AkScriptRef>(),msg) { return 0; }
            }
            mind.emitted = mind.emitted+1; return 2;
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
                return ak_ai_result(ak_ai_sight(scene,mesh,&*mind,goal,distance));
            }
            if k == 15 { mind.facing = ak_ai_flat(delta); return 2; }
            goal = ak_geo_add(goal,node.point);
        }
        let share: Bool = mind.shared && k == 9;
        return ak_ai_navigate_mode(mind,mesh,search,index+1,goal,stop,share);
    }

    // Iterative depth-first evaluation. Reactive branches recheck their guards before resuming.
    fn ak_ai_evaluate(mind: &mut AkMind, scene: &AkScene, mesh: &AkNavMesh, search: &mut AkSearch, host: &mut AkScriptHost, dt: F64) -> Bool {
        let tasks: &Buffer<AkTask> = &scene.world.entities[cast<USize>(mind.id.index)-1].tasks;
        let count: USize = len(tasks);
        if count == 0 || count != len(&mind.states) { return false; }
        mind.serial = mind.serial+1; mind.active = 0;
        let mut key: USize = 1; let mut child: USize = 0; let mut status: U32 = 0;
        let mut budget: USize = count*2;
        while key != 0 {
            if budget == 0 || key > count { return false; }
            budget = budget-1;
            let i: USize = key-1; let node: AkTask = tasks[i]; let k: U32 = node.kind;
            if child == 0 {
                let entered: Bool = mind.states[i].status != 1 || mind.states[i].stamp+1 != mind.serial;
                mind.states[i].stamp = mind.serial; mind.visits = mind.visits+1;
                if entered { mind.states[i].resume = 0; mind.states[i].count = 0; }
                if ak_task_children(k) == 0 {
                    mind.active = key;
                    status = ak_ai_leaf(mind,scene,mesh,search,host,i,node,entered,dt);
                    if status == 0 { return false; }
                } else {
                    if k == 23 && entered { mind.states[i].until = mind.time+node.value; }
                    let mut first: USize = mind.states[i].first;
                    if (k == 1 || k == 2) && mind.states[i].resume != 0 { first = mind.states[i].resume; }
                    if (k == 7 && mind.states[i].cooldown > mind.time) || (k == 23 && mind.time >= mind.states[i].until) { first = 0; }
                    if first != 0 { key = first; continue; }
                    status = 3;
                }
            } else if k <= 4 {
                let sequence: Bool = k == 1 || k == 3;
                if (sequence && status == 2) || (!sequence && status == 3) {
                    let next: USize = mind.states[child-1].next;
                    if next != 0 { child = 0; key = next; continue; }
                }
                if status == 1 { mind.states[i].resume = child; }
            } else if k == 5 && status != 1 { status = U32(5)-status; }
            else if k == 6 && status == 2 {
                mind.states[i].count = wrapping_add(mind.states[i].count,U32(1));
                if node.value == 0.0 || mind.states[i].count < cast<U32>(node.value) { status = 1; }
            } else if k == 7 && status == 2 { mind.states[i].cooldown = mind.time+dt+node.value; }
            mind.states[i].status = status;
            child = key; key = cast<USize>(node.parent);
        }
        for i in 0..count {
            if mind.states[i].stamp != mind.serial { mind.states[i].status = 0; }
        }
        if mind.moving != 0 && mind.states[mind.moving-1].stamp != mind.serial { mind.moving = 0; }
        mind.status = status; mind.time = mind.time+dt;
        return true;
    }
}
