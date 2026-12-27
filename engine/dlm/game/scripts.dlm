module game.scripts
import ak.pool

native {
    fn ak_scripts_start(scene: &mut AkScene) -> AkGameState {
        ak_modules_start(scene);
        let mut game: AkGameState = ak_game_begin_scene(&*scene);
        if !ak_pool_prepare(scene,&mut game) { game.host.fault = -90; return move game; }
        if len(&game.nodes) == 0 { return move game; }
        let controller: USize = ak_character_controlled(&scene.characters,&scene.physics);
        if controller < len(&scene.physics.bodies) { game.channels[0].actor = scene.physics.bodies[controller].entity; }
        let mut view: AkEntityId = zero<AkEntityId>();
        let mut primary: Bool = false;
        for i in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,i);
            let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            if (e.components & U32(5)) == U32(5) && (view.index == 0 || (e.camera.primary && !primary)) {
                view = id;
                primary = e.camera.primary;
            }
            if game.channels[0].actor.index == 0 && (e.components & U32(65)) == U32(65) && e.sprite.speed > 0.0 {
                game.channels[0].actor = id;
            }
        }
        for i in 0..len(&game.nodes) {
            let id: AkEntityId = game.nodes[i].id;
            let s: AkScript = scene.world.entities[cast<USize>(id.index)-1].script;
            let c: &mut AkGameChannel = &mut game.channels[cast<USize>(s.channel)];
            if id.index == view.index { game.camera = id; }
            if s.kind == 3 { c.actor = id; game.controlled = true; }
            if s.kind == 4 {
                let b: USize = ak_physics_body_slot(&scene.physics,id);
                if s.flags != 0 {
                    c.score = c.score+cast<U64>(s.value);
                    game.score = game.score+cast<U64>(s.value);
                    game.pickups = game.pickups+1;
                    if b < len(&scene.physics.bodies) { scene.physics.bodies[b].flags = scene.physics.bodies[b].flags & ~U32(1); }
                }
            }
            if s.kind == 6 && s.flags != 0 { c.complete = true; game.goals = game.goals+1; }
            if s.kind == 10 && s.flags != 0 { c.checkpoint = id; }
        }
        ak_game_sync(&mut game,&*scene);
        for i in 0..len(&game.channels) {
            let c: &mut AkGameChannel = &mut game.channels[i];
            c.spawn = c.position;
            if c.checkpoint.index != 0 { c.spawn = ak_game_position(&*scene,c.checkpoint); }
        }
        return move game;
    }

    fn ak_scripts_motion(game: &mut AkGameState, scene: &mut AkScene, command: AkCharacterInput, dt: F32) -> Bool {
        for i in 0..len(&game.nodes) {
            let id: AkEntityId = game.nodes[i].id;
            if ak_ecs_row(&scene.world,id) == 0 || !ak_region_awake(&scene.world,id) { continue; }
            let slot: USize = cast<USize>(id.index)-1;
            let s: AkScript = scene.world.entities[slot].script;
            let c: AkGameChannel = game.channels[cast<USize>(s.channel)];
            let axis: AkVec3 = ak_geo_normalize(s.axis,AkVec3(0.0,1.0,0.0));
            let mut v: AkVec3 = zero<AkVec3>();
            let mut planar: Bool = false;
            if s.kind == 1 {
                if !ak_game_spin(scene,id,axis,s.speed*dt) { return false; }
                game.changed = true;
                continue;
            } else if s.kind == 2 {
                let period: F64 = 2.0*cast<F64>(s.range);
                let phase: F64 = s.progress+cast<F64>(dt)*cast<F64>(s.speed)/period;
                let next: F64 = phase-floor(phase);
                let step: F64 = (abs(s.progress-0.5)-abs(next-0.5))*period;
                scene.world.entities[slot].script.progress = next;
                v = ak_geo_scale(axis,cast<F32>(step/cast<F64>(dt)));
            } else if s.kind == 3 {
                planar = true;
                if command.active && !c.complete {
                    let dir: AkVec3 = AkVec3(command.direction.x,0.0,command.direction.z);
                    v = ak_geo_scale(ak_character_limit(dir,1.0),s.speed);
                }
            } else if s.kind == 5 {
                let mut next: F64 = s.progress;
                if c.score >= cast<U64>(s.value) {
                    next = s.progress+cast<F64>(dt)*cast<F64>(s.speed)/cast<F64>(s.range);
                    if next > 1.0 { next = 1.0; }
                }
                v = ak_geo_scale(axis,cast<F32>((next-s.progress)*cast<F64>(s.range)/cast<F64>(dt)));
                scene.world.entities[slot].script.progress = next;
                if next == 1.0 && s.progress < 1.0 { ak_game_emit(game,id,s,c.score); }
            } else if s.kind == 9 {
                planar = true;
                if ak_ecs_row(&scene.world,c.actor) != 0 && !c.complete {
                    let mut delta: AkVec3 = ak_world_relative(c.previous,game.nodes[i].previous,1024.0);
                    delta.y = 0.0;
                    let distance: F32 = ak_geo_length(delta);
                    if distance > s.range && is_finite(distance) {
                        let speed: F32 = ak_geo_min_scalar(s.speed,(distance-s.range)/dt);
                        v = ak_geo_scale(delta,speed/distance);
                    }
                }
            } else { continue; }
            if !ak_game_drive(scene,id,v,dt,planar) { return false; }
            if ak_geo_length_squared(v) > 0.0 { game.changed = true; }
        }
        return true;
    }

    fn ak_scripts_trigger(game: &mut AkGameState, scene: &mut AkScene, node: AkGameNode, s: AkScript) -> Bool {
        let id: AkEntityId = node.id;
        let slot: USize = cast<USize>(id.index)-1;
        let channel: USize = cast<USize>(s.channel);
        let c: AkGameChannel = game.channels[channel];
        if ak_ecs_row(&scene.world,c.actor) == 0 || c.respawned || c.complete || s.flags != 0 { return true; }
        let at: AkWorldPosition = ak_game_position(&*scene,id);
        if !ak_game_crossed(node,at,c,s.range) { return true; }
        if s.kind == 4 {
            game.channels[channel].score = c.score+cast<U64>(s.value);
            game.score = game.score+cast<U64>(s.value);
            game.pickups = game.pickups+1;
            scene.world.entities[slot].script.flags = 1;
            let b: USize = ak_physics_body_slot(&scene.physics,id);
            if b < len(&scene.physics.bodies) { scene.physics.bodies[b].flags = scene.physics.bodies[b].flags & ~U32(1); }
            ak_game_emit(game,id,s,cast<U64>(s.value));
        } else if s.kind == 10 {
            if ak_ecs_row(&scene.world,c.checkpoint) != 0 {
                scene.world.entities[cast<USize>(c.checkpoint.index)-1].script.flags = 0;
            }
            scene.world.entities[slot].script.flags = 1;
            game.channels[channel].checkpoint = id;
            game.channels[channel].spawn = at;
            ak_game_emit(game,id,s,c.score);
        } else if s.kind == 7 {
            if !ak_game_set_position(scene,c.actor,c.spawn,true) { return false; }
            game.channels[channel].position = c.spawn;
            game.channels[channel].respawned = true;
            game.respawns = game.respawns+1;
            let deaths: U64 = game.respawns;
            ak_game_emit(game,id,s,deaths);
        } else if s.kind == 6 && c.score >= cast<U64>(s.value) {
            scene.world.entities[slot].script.flags = 1;
            game.channels[channel].complete = true;
            game.goals = game.goals+1;
            ak_game_emit(game,id,s,c.score);
        }
        return true;
    }

    fn ak_scripts_after(game: &mut AkGameState, scene: &mut AkScene, dt: F32) -> Bool {
        ak_game_sync(game,&*scene);
        for pass_ in 0..4 {
            for i in 0..len(&game.nodes) {
                let node: AkGameNode = game.nodes[i];
                if ak_ecs_row(&scene.world,node.id) == 0 || !ak_region_awake(&scene.world,node.id) { continue; }
                let s: AkScript = scene.world.entities[cast<USize>(node.id.index)-1].script;
                if (pass_ == 0 && (s.kind == 4 || s.kind == 10)) || (pass_ == 1 && s.kind == 7) ||
                    (pass_ == 2 && s.kind == 6) {
                    if !ak_scripts_trigger(game,scene,node,s) { return false; }
                } else if pass_ == 3 && s.kind == 8 {
                    let c: AkGameChannel = game.channels[cast<USize>(s.channel)];
                    if ak_ecs_row(&scene.world,c.actor) == 0 { continue; }
                    let target: AkWorldPosition = ak_world_add_offset(c.position,s.axis,1024.0);
                    let pos: AkWorldPosition = ak_game_position(&*scene,node.id);
                    let delta: AkVec3 = ak_world_relative(target,pos,1024.0);
                    if ak_geo_length_squared(delta) < 0.000000000001 { continue; }
                    let mut weight: F32 = 1.0;
                    if s.speed > 0.0 && !c.respawned { weight = 1.0-exp(-s.speed*dt); }
                    let next: AkWorldPosition = ak_world_add_offset(pos,ak_geo_scale(delta,weight),1024.0);
                    if !ak_game_set_position(scene,node.id,next,false) { return false; }
                    game.changed = true;
                }
            }
        }
        return true;
    }
}
