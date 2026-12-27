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

    fn ak_simulation_jobs(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        game.jobs = zero<AkJobStats>();
        let linked: Bool = len(&scene.world.tree) != 0;
        if !scene.world.foliage.active && !linked && !ak_game_active(&*game) { return ak_simulation_tick(scene,command,seconds); }
        for i in 0..len(&scene.world.tree) {
            let at: USize = cast<USize>(scene.world.tree[i])-1;
            scene.world.entities[at].family.moved = false;
        }
        if !is_finite(seconds) || seconds <= 0.0 || seconds >= 1.0e30 { return false; }
        let dt: F32 = cast<F32>(seconds);
        if dt <= 0.0 { return false; }
        ak_simulation_regions(scene,&*game);
        if game.trails && game.ticks == 0 { ak_simulation_trails(&mut scene.world,game.elapsed); }
        ak_game_begin(game,&*scene);
        game.arsenal.processed = 0;
        let custom: Bool = len(&game.host.instances) != 0;
        if custom && !ak_script_before(game,scene,command,dt) { return false; }
        if len(&game.actions.pending) != 0 { ak_body_flush(&mut scene.physics,&mut game.actions); }
        if len(&game.nodes) != 0 && !ak_scripts_motion(game,scene,command,dt) { return false; }
        if linked && !ak_simulation_family_jobs(scene,game,workers) { return false; }
        if (len(&game.ai.minds) != 0 || game.ai.mesh.side != 0) && !ak_ai_frame_jobs(scene,game,seconds,workers) { return false; }
        if len(&game.arsenal.members) != 0 { ak_ballistics(scene,game,seconds); }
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
        if len(&game.nodes) != 0 && !ak_scripts_after(game,scene,dt) { return false; }
        if len(&game.damage.members) != 0 {
            ak_damage_step(scene,game,dt);
            if !ak_damage_notify(scene,game) { return false; }
        }
        if custom && !ak_script_after(game,scene,command,dt) { return false; }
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
            if ak_character_advance_scene(&mut scene.characters,&mut scene.physics,command,dt,&scene.world) &&
                ak_physics_step(&mut scene.physics,dt) && ak_character_carry(&mut scene.characters,&mut scene.physics) {
                if scene.world.foliage.active { ak_forest_tick(&mut scene.world,&mut scene.physics,seconds); }
                ak_simulation_poses(scene,seconds);
                return true;
            }
        }
        return false;
    }
}
