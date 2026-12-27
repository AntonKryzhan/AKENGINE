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
        if game.trails && game.ticks == 0 { ak_simulation_trails(&mut scene.world,game.elapsed); }
        ak_game_begin(game,&*scene);
        game.arsenal.processed = 0;
        let custom: Bool = len(&game.host.instances) != 0;
        if custom && !ak_script_before(game,scene,command,dt) { return false; }
        if len(&game.actions.pending) != 0 { ak_body_flush(&mut scene.physics,&mut game.actions); }
        if len(&game.nodes) != 0 && !ak_scripts_motion(game,scene,command,dt) { return false; }
        if linked && !ak_simulation_family_jobs(scene,game,workers) { return false; }
        if len(&game.ai.minds) != 0 && !ak_ai_frame(scene,game,seconds) { return false; }
        if len(&game.arsenal.members) != 0 { ak_ballistics(scene,game,seconds); }
        if game.arsenal.cutting { ak_cut_flush(scene,game,workers); }
        if len(&scene.physics.bodies) != 0 {
            let input: AkCharacterInput = ak_ai_input(&*scene,&game.ai,command);
            if !ak_simulation_tick(scene,input,seconds) { return false; }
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
            if !ak_physics_enabled(b) || ak_ecs_row(&scene.world,b.entity) == 0 { continue; }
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
