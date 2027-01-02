module ak.simulation
import ak.scene
import ak.raster
import ak.input
import ak.controls
import ak.clock
import game.scripts
import ak.agents

native {
    fn ak_simulation_players(world: &AkWorld) -> Buffer<AkEntityId> {
        let mut players: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        for row in 0..len(&world.order) {
            let item: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
            if (item.components & U32(65)) == U32(65) && item.sprite.speed > 0.0 && item.script.kind != 3 && item.agent.mode == 0 {
                push(&mut players,ak_ecs_id_at(world,row));
            }
        }
        return move players;
    }

    fn ak_simulation_sprites(scene: &mut AkScene, players: &Buffer<AkEntityId>, actions: AkInputActions, seconds: F64) -> Bool {
        return ak_simulation_sprite_axes(scene,players,ak_input_axis(actions,19,20),ak_input_axis(actions,18,17),seconds);
    }

    fn ak_simulation_sprite_axes(scene: &mut AkScene, players: &Buffer<AkEntityId>, x: F32, z: F32, seconds: F64) -> Bool {
        let axis: AkVec3 = ak_character_limit(AkVec3(x,0.0,z),1.0);
        let mut changed: Bool = false;
        for i in 0..len(players) {
            let id: AkEntityId = players[i];
            if ak_ecs_row(&scene.world,id) == 0 { continue; }
            let entity: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
            let velocity: AkVec3 = ak_geo_scale(axis,entity.sprite.speed);
            let slot: USize = ak_physics_body_slot(&scene.physics,id);
            if slot < len(&scene.physics.bodies) {
                let body: &mut AkPhysicsBody = &mut scene.physics.bodies[slot];
                if body.kind == 0 || !ak_physics_enabled(*body) { continue; }
                if body.velocity.x != velocity.x || body.velocity.z != velocity.z {
                    body.velocity.x = velocity.x;
                    body.velocity.z = velocity.z;
                    body.sleeping = false;
                    body.sleep_time = 0.0;
                }
            } else if (velocity.x != 0.0 || velocity.z != 0.0) && seconds > 0.0 && seconds < 1.0e30 {
                let pos: AkWorldPosition = ak_world_add_offset(ak_ecs_position(&*entity),ak_geo_scale(velocity,cast<F32>(seconds)),1024.0);
                if !ak_world_is_finite(pos) { continue; }
                let mut transform: AkEulerTransform = entity.transform.value;
                transform.position = ak_world_relative(pos,zero<AkWorldPosition>(),1024.0);
                ak_ecs_set_transform(entity,transform);
                ak_ecs_set_position(entity,pos,true);
                changed = true;
            }
        }
        return changed;
    }

    fn ak_simulation_input(camera: AkRasterCamera, actions: AkInputActions) -> AkCharacterInput {
        let mut controls: AkControls = zero<AkControls>();
        controls.buttons = actions;
        controls.x = ak_input_axis(actions,19,20); controls.z = ak_input_axis(actions,18,17);
        return ak_simulation_controls(camera,controls);
    }

    fn ak_simulation_controls(camera: AkRasterCamera, controls: AkControls) -> AkCharacterInput {
        let view: AkQuat = camera.view;
        let basis: AkQuat = AkQuat(-view.x,-view.y,-view.z,view.w);
        let local: AkVec3 = AkVec3(controls.x,0.0,controls.z);
        let mut direction: AkVec3 = ak_character_limit(local,1.0);
        if !camera.canvas { direction = ak_geo_rotate(basis,direction); }
        return AkCharacterInput(direction,ak_input_triggered(controls.buttons.pressed,30),true);
    }

    fn ak_simulation_family(scene: &mut AkScene, game: &mut AkGameState) -> Bool {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        return ak_simulation_family_jobs(scene,game,&serial);
    }

    fn ak_simulation_family_jobs(scene: &mut AkScene, game: &mut AkGameState, workers: &AkFrameWorkers) -> Bool {
        let changes: I32 = ak_tree_jobs(&mut scene.world,workers,&mut game.jobs);
        if changes > 0 {
            game.changed = true;
            ak_physics_sync_transforms(&mut scene.physics,&scene.world);
        }
        return changes >= 0;
    }

    fn ak_simulation_trails(world: &mut AkWorld, now: F64) -> Unit {
        for i in 0..len(&world.trails) {
            let at: USize = world.trails[i];
            let e: &mut AkEntity = &mut world.entities[at];
            let position: AkWorldPosition = ak_ecs_position(&*e);
            let config: AkTrail = e.trail;
            ak_trail_sample(&mut e.fx_state,config,position,now);
        }
    }

    fn ak_simulation_frame(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64) -> Bool {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        return ak_simulation_jobs(scene,game,command,seconds,&serial);
    }

    fn ak_sim_same_xz(a: AkWorldPosition, b: AkWorldPosition) -> Bool {
        return a.cell.x == b.cell.x && a.cell.z == b.cell.z && a.x == b.x && a.z == b.z;
    }

    // Snapshot the authored sources once at the fixed tick boundary. No render
    // camera, asset residency, editor LOD or streaming state participates here.
    fn ak_sim_sources(sim: &mut AkSimRegions, scene: &AkScene) -> Unit {
        let w: &AkWorld = &scene.world;
        let mut next: Array<AkSimCircle,32> = zero<Array<AkSimCircle,32>>();
        let mut count: USize = 0;
        sim.remapped = false;
        resize(&mut sim.moved,0);
        for i in 0..len(&w.regions) {
            let at: USize = cast<USize>(w.regions[i])-1;
            let e: &AkEntity = &w.entities[at];
            if (e.region.mode & U32(10)) != 2 || !ak_life_active(e) { continue; }
            let id: AkEntityId = ak_pool_id(w,at);
            let mut center: AkWorldPosition = ak_ecs_position(e);
            let body: USize = ak_physics_body_slot(&scene.physics,id);
            if body < len(&scene.physics.bodies) && scene.physics.bodies[body].kind != 0 &&
                ak_physics_enabled(scene.physics.bodies[body]) { center = scene.physics.bodies[body].position; }
            let r: F64 = cast<F64>(e.region.radius);
            let outer: F64 = r+cast<F64>(e.region.margin);
            let mut c: AkSimCircle = AkSimCircle(id,center,r*r,outer*outer,0);
            for j in 0..len(&sim.circles) {
                let old: AkSimCircle = sim.circles[j];
                if old.id.index != id.index || old.id.generation != id.generation { continue; }
                c.previous = U32(1) << cast<U32>(j);
                if j != count { sim.remapped = true; }
                if old.inner != c.inner || old.outer != c.outer || !ak_sim_same_xz(old.center,center) { push(&mut sim.moved,count); }
                break;
            }
            if c.previous == 0 { sim.remapped = true; }
            next[count] = c;
            count = count+1;
            if count == 32 { break; }
        }
        if len(&sim.circles) != count { sim.remapped = true; resize(&mut sim.circles,count); }
        for i in 0..count { sim.circles[i] = next[i]; }
        sim.stats = zero<AkSimRegionStats>();
        sim.stats.sources = count;
        sim.stamp = wrapping_add(sim.stamp,U64(1));
        if count != 0 && len(&sim.slots) < len(&w.slots) { resize(&mut sim.slots,len(&w.slots)); }
    }

    // A body, agent, weapon and script can describe the same entity. A sparse
    // slot-to-member map deduplicates them and detects recycled generations.
    fn ak_sim_submit(sim: &mut AkSimRegions, w: &AkWorld, id: AkEntityId, controlled: Bool, physical: Bool, position: AkWorldPosition) -> Unit {
        if ak_ecs_row(w,id) == 0 { return; }
        let at: USize = cast<USize>(id.index)-1;
        let mut slot: USize = sim.slots[at];
        if slot != 0 && sim.members[slot-1].stamp == sim.stamp && sim.members[slot-1].id.generation == id.generation { return; }
        let e: &AkEntity = &w.entities[at];
        if !ak_life_active(e) { return; }
        if slot == 0 {
            push(&mut sim.members,zero<AkSimMember>());
            slot = len(&sim.members);
            sim.slots[at] = slot;
        }
        let old: AkSimMember = sim.members[slot-1];
        let known: Bool = old.id.generation == id.generation && wrapping_add(old.stamp,U64(1)) == sim.stamp;
        let pinned: Bool = ((e.region.mode & U32(6)) != 0 && (e.region.mode & U32(8)) == 0) ||
            (e.components & U32(4)) != 0 || e.widget.kind != 0 || e.script.kind == 3 ||
            (e.agent.mode == 0 && (controlled || ((e.components & U32(65)) == 65 && e.sprite.speed > 0.0)));
        let mut pos: AkWorldPosition = position;
        if !physical { pos = ak_ecs_position(e); }
        let mut mask: U32 = 0;
        if !pinned {
            // A stationary actor only needs tests against moved sources.
            let reuse: Bool = known && !old.pinned && old.cached && !sim.remapped && ak_sim_same_xz(old.position,pos);
            let mut tests: USize = len(&sim.circles);
            if reuse { mask = old.mask; tests = len(&sim.moved); }
            for k in 0..tests {
                let mut j: USize = k;
                if reuse { j = sim.moved[k]; }
                let bit: U32 = U32(1) << cast<U32>(j);
                let c: AkSimCircle = sim.circles[j];
                let mut limit: F64 = c.inner;
                if known && (old.mask & c.previous) != 0 { limit = c.outer; }
                let dx: F64 = ak_world_cell_difference(pos.cell.x,c.center.cell.x)*1024.0+(pos.x-c.center.x);
                let dz: F64 = ak_world_cell_difference(pos.cell.z,c.center.cell.z)*1024.0+(pos.z-c.center.z);
                if dx*dx+dz*dz <= limit { mask = mask | bit; }
                else { mask = mask & ~bit; }
            }
            sim.stats.tests = sim.stats.tests+tests;
        }
        sim.members[slot-1] = AkSimMember(id,pos,sim.stamp,mask,pinned,true);
        if pinned || mask != 0 {
            sim.stats.active = sim.stats.active+1;
            if known && !old.pinned && old.mask == 0 { sim.stats.woken = sim.stats.woken+1; }
        } else {
            sim.stats.dormant = sim.stats.dormant+1;
            if !known || old.pinned || old.mask != 0 { sim.stats.suspended = sim.stats.suspended+1; }
        }
    }

    fn ak_sim_bind_bodies(scene: &mut AkScene) -> Unit {
        for i in 0..len(&scene.physics.bodies) {
            let b: &mut AkPhysicsBody = &mut scene.physics.bodies[i];
            b.dormant = b.kind != 0 && !ak_region_awake(&scene.world,b.entity);
        }
    }

    fn ak_sim_members(sim: &mut AkSimRegions, scene: &AkScene, game: &AkGameState) -> Unit {
        let w: &AkWorld = &scene.world;
        let player: USize = ak_character_controlled(&scene.characters,&scene.physics);
        for i in 0..len(&scene.physics.bodies) {
            let b: &AkPhysicsBody = &scene.physics.bodies[i];
            if b.kind != 0 && ak_physics_enabled(*b) { ak_sim_submit(sim,w,b.entity,player == i,true,b.position); }
        }
        let empty: AkWorldPosition = zero<AkWorldPosition>();
        for i in 0..len(&game.nodes) { ak_sim_submit(sim,w,game.nodes[i].id,false,false,empty); }
        for i in 0..len(&game.ai.minds) { ak_sim_submit(sim,w,game.ai.minds[i].id,false,false,empty); }
        for i in 0..len(&game.host.instances) { ak_sim_submit(sim,w,game.host.instances[i].id,false,false,empty); }
        for i in 0..len(&game.damage.members) { ak_sim_submit(sim,w,ak_pool_id(w,game.damage.members[i]),false,false,empty); }
        for i in 0..len(&game.arsenal.members) { ak_sim_submit(sim,w,ak_pool_id(w,game.arsenal.members[i]),false,false,empty); }
        for i in 0..len(&game.pools.templates) {
            let pool: AkLifetime = w.entities[cast<USize>(game.pools.templates[i].index)-1].life;
            for at in pool.first..pool.first+cast<USize>(pool.profile.capacity) {
                if w.entities[at].life.state == 3 { ak_sim_submit(sim,w,ak_pool_id(w,at),false,false,empty); }
            }
        }
    }

    fn ak_simulation_regions(scene: &mut AkScene, game: &AkGameState) -> Unit {
        if len(&scene.world.regions) == 0 && scene.world.simulation.stats.sources == 0 { return; }
        let mut sim: AkSimRegions = move scene.world.simulation;
        scene.world.simulation = zero<AkSimRegions>();
        let was_running: Bool = sim.stats.sources != 0;
        ak_sim_sources(&mut sim,&*scene);
        if sim.stats.sources == 0 {
            if was_running { ak_sim_bind_bodies(scene); }
            return;
        }
        ak_sim_members(&mut sim,&*scene,game);
        scene.world.simulation = move sim;
        ak_sim_bind_bodies(scene);
    }

    // An authored simulation anchor takes precedence over the local player.
    // Neither the render eye nor the asynchronous streaming frontier drives LOD.
    fn ak_sim_focus(s: &mut AkSimSchedule, center: AkWorldPosition, priority: U32) -> Unit {
        let f: AkSimFocus = AkSimFocus(center,priority);
        if s.count == len(&s.sources) { push(&mut s.sources,f); s.changed = true; }
        else {
            let old: AkSimFocus = s.sources[s.count];
            if old.priority != priority || !ak_sim_same_xz(old.center,center) { s.changed = true; }
            s.sources[s.count] = f;
        }
        s.count = s.count+1;
    }

    fn ak_sim_anchors(s: &mut AkSimSchedule, scene: &AkScene, game: &AkGameState, player: AkEntityId) -> Unit {
        let w: &AkWorld = &scene.world;
        let old: USize = s.count;
        s.count = 0;
        for i in 0..len(&w.simulation.circles) {
            let c: AkSimCircle = w.simulation.circles[i];
            ak_sim_focus(s,c.center,w.entities[cast<USize>(c.id.index)-1].region.priority);
        }
        if s.count == 0 {
            if player.index != 0 { ak_sim_focus(s,ak_game_position(scene,player),0); }
            for i in 0..len(&game.channels) {
                let id: AkEntityId = game.channels[i].actor;
                if id.index == player.index || ak_ecs_row(w,id) == 0 || !ak_life_active(&w.entities[cast<USize>(id.index)-1]) { continue; }
                ak_sim_focus(s,ak_game_position(scene,id),0);
            }
        }
        if s.count == 0 {
            if game.camera.index != 0 { s.camera = game.camera; }
            if !s.scanned || (s.camera.index != 0 && ak_ecs_row(w,s.camera) == 0) {
                s.scanned = true; s.camera = zero<AkEntityId>();
                for i in 0..len(&w.order) {
                    let e: &AkEntity = &w.entities[cast<USize>(w.order[i])-1];
                    if (e.components & U32(5)) != 5 || !ak_life_active(e) { continue; }
                    if s.camera.index == 0 || e.camera.primary { s.camera = ak_ecs_id_at(w,i); }
                    if e.camera.primary { break; }
                }
            }
            let mut center: AkWorldPosition = zero<AkWorldPosition>();
            if ak_ecs_row(w,s.camera) != 0 { center = ak_game_position(scene,s.camera); }
            ak_sim_focus(s,center,0);
        }
        if old != s.count { s.changed = true; }
    }

    fn ak_sim_range(s: &mut AkSimSchedule, m: &mut AkSimSlot, previous: U32) -> Unit {
        let p: AkWorldPosition = m.position;
        let mut best: F64 = 1.0e60;
        for j in 0..s.count {
            let c: AkSimFocus = s.sources[j];
            let dx: F64 = ak_world_cell_difference(p.cell.x,c.center.cell.x)*1024.0+(p.x-c.center.x);
            let dz: F64 = ak_world_cell_difference(p.cell.z,c.center.cell.z)*1024.0+(p.z-c.center.z);
            let d: F64 = dx*dx+dz*dz;
            if d < best || (d == best && c.priority > m.priority) { best = d; m.priority = c.priority; }
        }
        s.stats.tests = s.stats.tests+s.count;
        let mut a: F64 = cast<F64>(s.policy.near_);
        let mut b: F64 = cast<F64>(s.policy.mid);
        let mut c: F64 = cast<F64>(s.policy.far_);
        let margin: F64 = cast<F64>(s.policy.margin);
        if previous == 0 { a = a+margin; }
        if previous <= 1 { b = b+margin; }
        if previous <= 2 { c = c+margin; }
        m.tier = 3;
        if best <= a*a { m.tier = 0; }
        else if best <= b*b { m.tier = 1; }
        else if best <= c*c { m.tier = 2; }
        m.cached = true;
    }

    // One entry and one deadline per live generation, even for entities owned
    // by both systems. Reuse dense storage across deactivation and pool reuse.
    fn ak_sim_enqueue(s: &mut AkSimSchedule, w: &AkWorld, id: AkEntityId, player: AkEntityId,
        flags: U32, seconds: F64) -> Unit {
        if ak_ecs_row(w,id) == 0 || !ak_region_awake(w,id) { return; }
        let at: USize = cast<USize>(id.index)-1;
        let e: &AkEntity = &w.entities[at];
        if !ak_life_active(e) { return; }
        let mut key: USize = s.slots[at];
        let mut cost: USize = 2;
        if flags == 1 { cost = 1; if len(&e.tasks) > 1 { cost = cost+(len(&e.tasks)-1)/8; } }
        if key == 0 {
            push(&mut s.members,zero<AkSimSlot>());
            key = len(&s.members); s.slots[at] = key;
        }
        let mut m: AkSimSlot = s.members[key-1];
        if m.stamp == s.tick && m.id.generation == id.generation {
            // Multiple script instances share the actor clock but each costs work.
            if flags == 2 || (m.flags & flags) == 0 { m.flags = m.flags | flags; m.weight = m.weight+cost; }
            s.members[key-1] = m;
            return;
        }
        let known: Bool = m.id.generation == id.generation && wrapping_add(m.stamp,U64(1)) == s.tick;
        if !known { m = zero<AkSimSlot>(); m.id = id; m.next = s.tick; m.tier = 3; }
        let previous: U32 = m.tier;
        let pinned: Bool = ((e.region.mode & U32(6)) != 0 && (e.region.mode & U32(8)) == 0) ||
            (e.components & U32(4)) != 0 || e.widget.kind != 0 || e.script.kind == 3 ||
            (e.agent.mode == 0 && (player.index == id.index || ((e.components & U32(65)) == 65 && e.sprite.speed > 0.0)));
        let pos: AkWorldPosition = ak_ecs_position(e);
        if pinned { m.tier = 0; m.cached = false; }
        else if !m.cached || s.changed || m.pinned || !ak_sim_same_xz(m.position,pos) {
            m.position = pos;
            ak_sim_range(s,&mut m,previous);
        }
        if flags == 2 { m.path_since = 0; }
        m.pinned = pinned; m.flags = flags; m.weight = cost;
        m.ran = false; m.urgent = false; m.step = 0.0; m.link = 0;
        m.stamp = s.tick; m.pending = m.pending+seconds;
        if (pinned || previous > m.tier || s.tick == 1) && m.next > s.tick { m.next = s.tick; }
        if pinned { s.stats.pinned = s.stats.pinned+1; }
        if m.tier == 0 { s.stats.near_ = s.stats.near_+1; }
        else if m.tier == 1 { s.stats.medium = s.stats.medium+1; }
        else if m.tier == 2 { s.stats.distant = s.stats.distant+1; }
        else { s.stats.background = s.stats.background+1; }
        s.members[key-1] = m;
        if m.next <= s.tick { push(&mut s.active,key); }
    }

    // Stable bucket queues. Priority and distance bias the first few ticks,
    // age dominates thereafter. Deadline work never competes with fresh work.
    fn ak_sim_dispatch(s: &mut AkSimSchedule) -> Unit {
        let p: AkSimPolicy = s.policy;
        let budget: USize = cast<USize>(p.budget);
        let limit: U64 = cast<U64>(p.delay);
        if len(&s.active) == 0 { return; }
        if len(&s.heads) == 0 { resize(&mut s.heads,256); resize(&mut s.tails,256); }
        let mut first: USize = 256;
        let mut last: USize = 0;
        for i in 0..len(&s.active) {
            let k: USize = s.active[i];
            let m: AkSimSlot = s.members[k-1];
            let mut age: U64 = s.tick-m.next;
            if m.path_since != 0 && s.tick-m.path_since > age { age = s.tick-m.path_since; }
            if age > cast<U64>(s.stats.oldest) { s.stats.oldest = cast<USize>(age); }
            let mut bin: USize = 0;
            if !m.pinned && age < limit {
                let mut priority: USize = cast<USize>(m.priority)/8;
                if priority > 31 { priority = 31; }
                let rank: USize = (3-cast<USize>(m.tier))*12+priority+cast<USize>((age*154)/limit);
                bin = 255-rank;
                if m.urgent || m.path_since != 0 { bin = bin-32; }
            }
            if s.heads[bin] == 0 { s.heads[bin] = k; }
            else { s.members[s.tails[bin]-1].link = k; }
            s.tails[bin] = k;
            if bin < first { first = bin; }
            if bin > last { last = bin; }
            s.stats.due = s.stats.due+1;
        }
        let mut b: USize = first;
        while b <= last {
            let mut key: USize = s.heads[b];
            s.heads[b] = 0;
            while key != 0 {
                let m: &mut AkSimSlot = &mut s.members[key-1];
                let fits: Bool = s.stats.spent+m.weight <= budget;
                if fits || b == 0 {
                    if !fits { s.stats.forced = s.stats.forced+1; }
                    s.stats.spent = s.stats.spent+m.weight;
                    s.stats.ran = s.stats.ran+1;
                    m.ran = true; m.step = m.pending; m.pending = 0.0;
                    let mut period: U32 = 1;
                    if m.tier == 1 { period = p.medium; }
                    else if m.tier == 2 { period = p.distant; }
                    else if m.tier == 3 { period = p.background; }
                    m.next = s.tick+cast<U64>(period);
                }
                key = m.link;
            }
            b = b+1;
        }
        s.stats.deferred = s.stats.due-s.stats.ran;
        if s.stats.spent > budget { s.stats.over = s.stats.spent-budget; }
        s.executed = saturating_add(s.executed,cast<U64>(s.stats.ran));
        s.postponed = saturating_add(s.postponed,cast<U64>(s.stats.deferred));
        s.overruns = saturating_add(s.overruns,cast<U64>(s.stats.over));
    }

    fn ak_sim_plan(s: &mut AkSimSchedule, scene: &AkScene, game: &AkGameState, seconds: F64, p: AkSimPolicy) -> Unit {
        let w: &AkWorld = &scene.world;
        s.tick = s.tick+1; s.stats = zero<AkSimStats>();
        resize(&mut s.active,0);
        if len(&s.slots) < len(&w.slots) { resize(&mut s.slots,len(&w.slots)); }
        s.changed = p.near_ != s.policy.near_ || p.mid != s.policy.mid || p.far_ != s.policy.far_ || p.margin != s.policy.margin;
        s.policy = p;
        if len(&game.ai.minds) == 0 && (p.mode == 1 || len(&game.host.instances) == 0) { return; }
        let mut player: AkEntityId = zero<AkEntityId>();
        let index: USize = ak_character_controlled(&scene.characters,&scene.physics);
        if index < len(&scene.physics.bodies) {
            let id: AkEntityId = scene.physics.bodies[index].entity;
            if ak_ecs_row(w,id) != 0 && w.entities[cast<USize>(id.index)-1].agent.mode == 0 { player = id; }
        }
        ak_sim_anchors(s,scene,game,player);
        for i in 0..len(&game.ai.minds) {
            if game.ai.minds[i].enabled { ak_sim_enqueue(s,w,game.ai.minds[i].id,player,1,seconds); }
        }
        if p.mode == 2 {
            for i in 0..len(&game.host.instances) { ak_sim_enqueue(s,w,game.host.instances[i].id,player,2,seconds); }
        }
        for i in 0..len(&w.ai_requests) {
            let r: AkAiRequest = w.ai_requests[i];
            if r.agent == 0 || cast<USize>(r.agent) > len(&s.slots) { continue; }
            let key: USize = s.slots[cast<USize>(r.agent)-1];
            if key == 0 { continue; }
            let m: &mut AkSimSlot = &mut s.members[key-1];
            if m.stamp == s.tick && m.id.generation == r.generation {
                m.urgent = true;
                if m.next > s.tick { m.next = s.tick; push(&mut s.active,key); }
            }
        }
        ak_sim_dispatch(s);
    }

    fn ak_sim_schedule(scene: &mut AkScene, game: &AkGameState, seconds: F64) -> Bool {
        if scene.world.sim_policy.mode == 0 {
            if scene.world.schedule.tick != 0 { scene.world.schedule = zero<AkSimSchedule>(); }
            return true;
        }
        let p: AkSimPolicy = ak_sim_policy(scene.world.sim_policy);
        if !ak_sim_policy_valid(p) || scene.world.schedule.tick >= U64(18446744073709548014) { return false; }
        let mut s: AkSimSchedule = move scene.world.schedule;
        scene.world.schedule = zero<AkSimSchedule>();
        ak_sim_plan(&mut s,&*scene,game,seconds,p);
        scene.world.schedule = move s;
        return true;
    }

    fn ak_simulation_jobs(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        game.jobs = zero<AkJobStats>();
        let linked: Bool = len(&scene.world.tree) != 0;
        if scene.world.sim_policy.mode == 0 && !scene.world.foliage.active && !linked && !ak_game_active(&*game) { return ak_simulation_tick(scene,command,seconds); }
        if !ak_simulation_begin_jobs(scene,game,command,seconds,workers) { return false; }
        if !ak_simulation_body_jobs(scene,game,command,seconds,workers) { return false; }
        return ak_simulation_end_jobs(scene,game,command,seconds,workers);
    }

    // Shared fixed-step boundaries. Device jobs publish contacts before motion,
    // then publish collision damage before scripts observe this tick.
    fn ak_simulation_begin_jobs(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        let linked: Bool = len(&scene.world.tree) != 0;
        for i in 0..len(&scene.world.tree) {
            let at: USize = cast<USize>(scene.world.tree[i])-1;
            scene.world.entities[at].family.moved = false;
        }
        if !is_finite(seconds) || seconds <= 0.0 || seconds >= 1.0e30 { return false; }
        let dt: F32 = cast<F32>(seconds);
        if dt <= 0.0 { return false; }
        ak_simulation_regions(scene,&*game);
        if !ak_sim_schedule(scene,&*game,seconds) { return false; }
        if game.trails && game.ticks == 0 { ak_simulation_trails(&mut scene.world,game.elapsed); }
        ak_game_begin(game,&*scene);
        game.arsenal.processed = 0;
        let custom: Bool = len(&game.host.instances) != 0;
        if custom {
            game.host.query_warm = game.host.query_before; game.host.queried = false;
            let ok: Bool = ak_script_before(game,scene,command,dt);
            game.host.query_before = game.host.queried;
            ak_query_end(&mut scene.physics);
            if !ok { return false; }
        }
        if len(&game.actions.pending) != 0 { ak_body_flush(&mut scene.physics,&mut game.actions); }
        if len(&game.nodes) != 0 && !ak_scripts_motion(game,scene,command,dt) { return false; }
        if linked && !ak_simulation_family_jobs(scene,game,workers) { return false; }
        if (len(&game.ai.minds) != 0 || game.ai.mesh.side != 0) && !ak_ai_frame_jobs(scene,game,seconds,workers) { return false; }
        if len(&game.arsenal.members) != 0 { ak_ballistics(scene,game,seconds); }
        return true;
    }

    fn ak_simulation_body_jobs(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        let linked: Bool = len(&scene.world.tree) != 0;
        let dt: F32 = cast<F32>(seconds);
        if game.arsenal.cutting { ak_cut_flush(scene,game,workers); }
        if len(&scene.physics.bodies) != 0 {
            let input: AkCharacterInput = ak_ai_input(&*scene,&game.ai,command);
            if !ak_simulation_integrate(scene,input,seconds) { return false; }
            if ak_physics_write_jobs(&scene.physics,&mut scene.world,workers,&mut game.jobs) { game.changed = true; }
        } else if scene.world.foliage.active {
            ak_forest_tick(&mut scene.world,&mut scene.physics,seconds);
        }
        if linked && len(&scene.physics.bodies) != 0 && !ak_simulation_family_jobs(scene,game,workers) { return false; }
        if len(&scene.world.foliage.grid.cuts) != 0 { ak_timber_chips(&mut scene.world); }
        if game.arsenal.cutting || (scene.world.foliage.active && len(&scene.world.pieces) != 0) { ak_cut_tick(scene,game,dt,workers); }
        return true;
    }

    fn ak_simulation_end_jobs(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        let linked: Bool = len(&scene.world.tree) != 0;
        let dt: F32 = cast<F32>(seconds);
        let custom: Bool = len(&game.host.instances) != 0;
        if len(&game.nodes) != 0 && !ak_scripts_after(game,scene,dt) { return false; }
        if len(&game.damage.members) != 0 {
            ak_damage_step(scene,game,dt);
            if !ak_damage_notify(scene,game) { return false; }
        }
        if custom {
            game.host.query_warm = game.host.query_after; game.host.queried = false;
            let ok: Bool = ak_script_after(game,scene,command,dt);
            game.host.query_after = game.host.queried;
            ak_query_end(&mut scene.physics);
            if !ok { return false; }
        }
        if custom && len(&game.arsenal.strikes) != 0 { ak_cut_flush(scene,game,workers); }
        if linked && !ak_simulation_family_jobs(scene,game,workers) { return false; }
        if len(&game.actions.pending) != 0 { ak_body_flush(&mut scene.physics,&mut game.actions); }
        if !ak_pool_flush(scene,game,seconds) { return false; }
        game.ticks = wrapping_add(game.ticks,U64(1));
        game.elapsed = game.elapsed+seconds;
        if game.trails { ak_simulation_trails(&mut scene.world,game.elapsed); }
        return true;
    }

    fn ak_simulation_poses(scene: &mut AkScene, seconds: F64) -> Unit {
        for i in 0..len(&scene.physics.bodies) {
            let b: AkPhysicsBody = scene.physics.bodies[i];
            if !ak_physics_running(b) || ak_ecs_row(&scene.world,b.entity) == 0 { continue; }
            let slot: USize = cast<USize>(b.entity.index)-1;
            if scene.world.entities[slot].playback.motion.driver != 2 { continue; }
            let mut grounded: Bool = true;
            let mut up: AkVec3 = AkVec3(0.0,1.0,0.0);
            if b.driven {
                for j in 0..len(&scene.characters.controllers) {
                    let controller: AkCharacterController = scene.characters.controllers[j];
                    if controller.body != i { continue; }
                    grounded = controller.ground_state == 1;
                    let context: AkCharacterContext = ak_character_context(&scene.physics,controller);
                    up = context.up;
                    break;
                }
            }
            ak_motion_step(&mut scene.world.entities[slot].playback.motion,b.velocity,up,grounded,seconds);
        }
    }

    fn ak_simulation_tick(scene: &mut AkScene, command: AkCharacterInput, seconds: F64) -> Bool {
        if len(&scene.world.regions) != 0 || scene.world.simulation.stats.sources != 0 {
            if !(seconds > 0.0 && seconds <= cast<F64>(from_bits<F32>(U32(2139095039)))) || cast<F32>(seconds) <= 0.0 { return false; }
            let empty: AkGameState = zero<AkGameState>();
            ak_simulation_regions(scene,&empty);
        }
        return ak_simulation_integrate(scene,command,seconds);
    }

    fn ak_simulation_integrate(scene: &mut AkScene, command: AkCharacterInput, seconds: F64) -> Bool {
        let max: F64 = cast<F64>(from_bits<F32>(U32(2139095039)));
        if seconds > 0.0 && seconds <= max {
            let dt: F32 = cast<F32>(seconds);
            let device_pieces: Bool = scene.world.grains.compute_cuts && scene.world.grains.rubble.enabled;
            if ak_character_advance_scene(&mut scene.characters,&mut scene.physics,command,dt,&scene.world) &&
                ak_physics_step_mode(&mut scene.physics,dt,device_pieces) && ak_character_carry(&mut scene.characters,&mut scene.physics) {
                if scene.world.foliage.active { ak_forest_tick(&mut scene.world,&mut scene.physics,seconds); }
                ak_simulation_poses(scene,seconds);
                return true;
            }
        }
        return false;
    }
}
