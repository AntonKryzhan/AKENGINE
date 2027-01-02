module ak.gameplay
import ak.scene
import ak.body_actions
import ak.ai_state
import ak.script_host
import ak.input

native {
    record AkGameNode repr(C) { id: AkEntityId; previous: AkWorldPosition; }
    record AkGameChannel repr(C) {
        actor: AkEntityId; checkpoint: AkEntityId; spawn: AkWorldPosition; previous: AkWorldPosition;
        position: AkWorldPosition; score: U64; complete: Bool; respawned: Bool;
    }
    record AkGameEvent repr(C) { kind: U32; source: AkEntityId; actor: AkEntityId; channel: U32; value: U64; }
    record AkPoolCommand repr(C) {
        owner: AkEntityId; target: AkEntityId; op: U32; token: U32; offset: AkVec3;
    }
    record AkPools repr(C) {
        templates: Buffer<AkEntityId>; queue: Buffer<AkPoolCommand>; changed: Buffer<AkEntityId>;
        spawned: U64; returned: U64; rejected: U64;
    }
    // Commands 0..4 apply typed damage, 5 heals, 6 repairs armor and 7 revives.
    record AkDamageCommand repr(C) {
        source: AkEntityId; target: AkEntityId; kind: U32; amount: F32; center: AkWorldPosition;
        radius: F32; layers: U32; linear: Bool; include_self: Bool;
    }
    record AkDamageEvent repr(C) {
        target: AkEntityId; source: AkEntityId; kind: U32; code: U32; amount: F32;
    }
    record AkDamageState repr(C) {
        members: Buffer<USize>; queue: Buffer<AkDamageCommand>; results: Buffer<AkDamageEvent>;
        deaths: Buffer<AkEntityId>; hits: U64; defeated: U64; fragments: U64; missed: U64; rejected: U64;
        layers: Buffer<U32>; peak: Buffer<USize>; impacts: Bool; regenerates: Bool;
    }


    record AkWeaponCommand repr(C) { id: AkEntityId; op: U32; aim: AkVec3; count: U32; }
    record AkFlight repr(C) {
        axis: AkVec3; momentum: AkVec3; kelvin: F32;
        owner: AkEntityId; position: AkWorldPosition; velocity: AkVec3; distance: F32; age: F32; delay: F32;
        passes: U32; bounces: U32; inside: Array<USize,8>; generation: Array<U32,8>; count: USize;
    }
    record AkShotEvent repr(C) {
        owner: AkEntityId; other: AkEntityId; code: U32; material: U32; energy: F32;
        point: AkWorldPosition; normal: AkVec3;
    }
    // The flight index is derived data. Profile edits and cut occupancy are read live at narrow phase.
    record AkFlightStamp repr(C) {
        enabled: Bool; shape: U32; body: USize; origin: AkWorldPosition; rotation: AkQuat;
        local: AkQuat; center: AkVec3; half: AkVec3; radius: F32; height: F32; slot: USize;
    }
    record AkBlastContact repr(C) {
        source: AkEntityId; target: AkEntityId; collider: USize; point: AkWorldPosition;
        normal: AkVec3; direction: AkVec3; velocity: AkVec3; weight: F32; distance: F32;
    }
    record AkImpactStats repr(C) {
        rebuilds: U64; refits: U64; reused: U64; blasts: U64; covered: U64; affected: U64;
        separated: U64; detached: U64; reawakened: U64; refreshed: U64; kicked: U64;
    }

    record AkCutRun repr(C) { column: USize; mask: U32; }
    record AkCutRegion repr(C) { first: USize; last: USize; size: USize; }
    record AkCutSearch repr(C) {
        free_: Buffer<U32>; runs: Buffer<AkCutRun>; regions: Buffer<AkCutRegion>;
    }

    record AkRoundSweep repr(C) { speed: AkVec3; radius: F32; layers: U32; end_: F32; checked: Bool; }
    record AkBlastRequest repr(C) {
        owner: AkEntityId; point: AkWorldPosition; normal: AkVec3; profile: AkWeaponProfile;
    }
    record AkArsenal repr(C) {
        compute_flights: Bool; received: Bool; deferred: Bool; external_blasts: Buffer<AkBlastRequest>;
        scalar_steps: U64;
        sweeps: Buffer<AkRoundSweep>; rounds: Buffer<AkPhysicsProxy>; intercepts: U64; pair_limits: U64;
        cutting: Bool; thermo: Bool; capture_shots: Bool; fracture: AkCutStats; strikes: Buffer<AkStrike>; processed: USize;
        members: Buffer<USize>; surfaces: Buffer<USize>; commands: Buffer<AkWeaponCommand>;
        flights: Buffer<AkFlight>; events: Buffer<AkShotEvent>;
        proxies: Buffer<AkPhysicsProxy>; shapes: Buffer<AkPhysicsShape>; motion: Buffer<AkVec3>;
        farthest: Buffer<USize>; changes: Buffer<USize>; stamps: Buffer<AkFlightStamp>; index_dt: F32;
        search: AkCutSearch; impacts: AkImpactStats; pulses: Buffer<AkBlastContact>; nearest: Buffer<USize>; chip_layers: Buffer<U32>; receivers: Buffer<AkBlastContact>;
        fired: U64; hits: U64; pierced: U64; bounced: U64; empty: U64; reloads: U64;
        rejected: U64; casts: U64; narrow: U64;
    }


    record AkGameState repr(C) {
        jobs: AkJobStats; damage: AkDamageState; arsenal: AkArsenal;
        nodes: Buffer<AkGameNode>; channels: Buffer<AkGameChannel>; events: Buffer<AkGameEvent>;
        elapsed: F64; ticks: U64; score: U64; pickups: U64; respawns: U64; goals: U64;
        controlled: Bool; camera: AkEntityId; changed: Bool; host: AkScriptHost; pools: AkPools; actions: AkBodyActions; ai: AkAiWorld; trails: Bool;
    }

    fn ak_game_position(scene: &AkScene, id: AkEntityId) -> AkWorldPosition {
        return ak_ecs_position(&scene.world.entities[cast<USize>(id.index)-1]);
    }

    fn ak_game_emit(game: &mut AkGameState, id: AkEntityId, s: AkScript, value: U64) -> Unit {
        let actor: AkEntityId = game.channels[cast<USize>(s.channel)].actor;
        push(&mut game.events,AkGameEvent(s.kind,id,actor,s.channel,value));
        game.changed = true;
    }

    fn ak_game_set_position(scene: &mut AkScene, id: AkEntityId, pos: AkWorldPosition, reset: Bool) -> Bool {
        if ak_ecs_row(&scene.world,id) == 0 || !ak_world_is_finite(pos) { return false; }
        let entity: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
        let mut t: AkEulerTransform = entity.transform.value;
        t.position = ak_world_relative(pos,zero<AkWorldPosition>(),1024.0);
        if !ak_geo_vec_finite(t.position) { return false; }
        ak_ecs_set_transform(entity,t);
        ak_ecs_set_position(entity,pos,true);
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b < len(&scene.physics.bodies) {
            let body: &mut AkPhysicsBody = &mut scene.physics.bodies[b];
            body.position = pos;
            if reset {
                body.velocity = zero<AkVec3>();
                body.force = zero<AkVec3>();
                body.sleeping = false;
                body.sleep_time = 0.0;
            }
        }
        if scene.physics.query.active && b < len(&scene.physics.bodies) { ak_query_body(&mut scene.physics,b); }
        return true;
    }

    fn ak_game_drive(scene: &mut AkScene, id: AkEntityId, velocity: AkVec3, dt: F32, planar: Bool) -> Bool {
        if !ak_geo_vec_finite(velocity) { return false; }
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b < len(&scene.physics.bodies) {
            let body: &mut AkPhysicsBody = &mut scene.physics.bodies[b];
            if body.driven { return true; }
            if body.kind != 0 && ak_physics_enabled(*body) {
                let mut v: AkVec3 = velocity;
                if planar { v.y = body.velocity.y; }
                if v.x != body.velocity.x || v.y != body.velocity.y || v.z != body.velocity.z {
                    body.velocity = v;
                    body.sleeping = false;
                    body.sleep_time = 0.0;
                }
                return true;
            }
        }
        if ak_geo_length_squared(velocity) == 0.0 { return true; }
        let pos: AkWorldPosition = ak_world_add_offset(ak_game_position(&*scene,id),ak_geo_scale(velocity,dt),1024.0);
        return ak_game_set_position(scene,id,pos,false);
    }

    fn ak_game_spin(scene: &mut AkScene, id: AkEntityId, axis: AkVec3, degrees: F32) -> Bool {
        let entity: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
        let mut transform: AkEulerTransform = entity.transform.value;
        let r: AkVec3 = ak_geo_add(transform.rotation,ak_geo_scale(axis,degrees));
        if !ak_geo_vec_finite(r) { return false; }
        transform.rotation = AkVec3(r.x-360.0*floor((r.x+180.0)/360.0),r.y-360.0*floor((r.y+180.0)/360.0),
            r.z-360.0*floor((r.z+180.0)/360.0));
        ak_ecs_set_transform(entity,transform);
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b < len(&scene.physics.bodies) {
            scene.physics.bodies[b].rotation = ak_transform_quat_from_euler(transform.rotation);
            if scene.physics.query.active { ak_query_body(&mut scene.physics,b); }
        }
        return true;
    }

    fn ak_game_begin(game: &mut AkGameState, scene: &AkScene) -> Unit {
        resize(&mut game.events,0);
        game.changed = false;
        for i in 0..len(&game.channels) {
            let c: &mut AkGameChannel = &mut game.channels[i];
            c.respawned = false;
            c.previous = c.position;
        }
        for i in 0..len(&game.nodes) {
            let id: AkEntityId = game.nodes[i].id;
            if ak_ecs_row(&scene.world,id) != 0 && ak_region_awake(&scene.world,id) { game.nodes[i].previous = ak_game_position(scene,id); }
        }
    }

    fn ak_game_sync(game: &mut AkGameState, scene: &AkScene) -> Unit {
        for i in 0..len(&game.channels) {
            let c: &mut AkGameChannel = &mut game.channels[i];
            if ak_ecs_row(&scene.world,c.actor) != 0 { c.position = ak_game_position(scene,c.actor); }
        }
    }

    fn ak_game_crossed(node: AkGameNode, position: AkWorldPosition, c: AkGameChannel, radius: F32) -> Bool {
        let a: AkVec3 = ak_world_relative(c.previous,node.previous,1024.0);
        let b: AkVec3 = ak_world_relative(c.position,position,1024.0);
        let delta: AkVec3 = ak_geo_subtract(b,a);
        let d: F32 = ak_geo_length_squared(delta);
        let mut t: F32 = 0.0;
        if d > 0.000000000001 && is_finite(d) { t = ak_math_saturate(-ak_geo_dot(a,delta)/d); }
        let nearest: AkVec3 = ak_geo_add(a,ak_geo_scale(delta,t));
        return ak_geo_length_squared(nearest) <= radius*radius;
    }

    // Apply the authored switches only to the simulation copy. The editor keeps the full profiles.
    fn ak_modules_start(scene: &mut AkScene) -> Unit {
        for row in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,row);
            let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
            let mask: U32 = e.modules;
            if mask == 0 { continue; }
            if (mask & U32(4)) != 0 { e.components = e.components & ~U32(80); }
            if (mask & U32(8)) != 0 { e.components = e.components & ~U32(4); }
            if (mask & U32(16)) != 0 { e.components = e.components & ~U32(8); }
            if (mask & U32(32)) != 0 { e.components = e.components & ~U32(80); }
            if (mask & U32(262272)) != 0 { e.playback = zero<AkPlayback>(); }
            if (mask & U32(8192)) != 0 { e.widget.flags = e.widget.flags & ~U32(3); }
            if (mask & U32(64)) != 0 { e.surface.enabled = false; }
            if (mask & U32(256)) != 0 { e.emitter.mode = 0; }
            if (mask & U32(512)) != 0 { e.script = zero<AkScript>(); }
            if (mask & U32(1024)) != 0 {
                let body: USize = ak_physics_body_slot(&scene.physics,id);
                if body < len(&scene.physics.bodies) { scene.physics.bodies[body].flags = scene.physics.bodies[body].flags & ~U32(1); }
            }
            if (mask & U32(16384)) != 0 { e.health = zero<AkHealthProfile>(); }
            if (mask & U32(32768)) != 0 { e.weapon = zero<AkWeaponProfile>(); }
            if (mask & U32(131072)) != 0 {
                for j in 0..len(&e.behaviours) { e.behaviours[j].enabled = false; }
            }
        }
    }

    fn ak_game_begin_scene(scene: &AkScene) -> AkGameState {
        let mut game: AkGameState = zero<AkGameState>();
        let mut count: USize = 1;
        for i in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,i);
            let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            if (e.components & U32(1)) == 0 || e.script.kind == 0 { continue; }
            let n: USize = cast<USize>(e.script.channel)+1;
            if count < n { count = n; }
            push(&mut game.nodes,AkGameNode(id,ak_ecs_position(e)));
        }
        if len(&game.nodes) != 0 { resize(&mut game.channels,count); }
        return move game;
    }
}
