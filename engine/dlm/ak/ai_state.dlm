module ak.ai_state
import ak.pathfinding

native {
    record AkTaskState repr(C) {
        first: USize; next: USize; resume: USize; count: U32; status: U32;
        stamp: U64; until: F64; cooldown: F64; destination: AkVec3;
    }
    record AkMind repr(C) {
        id: AkEntityId; target: AkEntityId; enabled: Bool; home: AkWorldPosition; agent: AkAgent;
        states: Buffer<AkTaskState>; board: Array<F64,16>; route: AkRoute;
        status: U32; active: USize; moving: USize; serial: U64; random: U32; emitted: U64; visits: U64;
        time: F64; retry: F64; stalled: F32; speed: F32; stride: F32; destination: AkVec3;
        bin_x: I32; bin_z: I32; neighbor: USize;
        position: AkVec3; direction: AkVec3; facing: AkVec3; velocity: AkVec3; moved: Bool;
    }
    record AkNavWatch repr(C) { id: AkEntityId; pose: AkEulerTransform; position: AkWorldPosition; }
    record AkAiWorld repr(C) {
        mesh: AkNavMesh; search: AkSearch; minds: Buffer<AkMind>; lookup: Buffer<USize>;
        running: Buffer<USize>;
        bins: Buffer<USize>; watched: Buffer<AkNavWatch>; refresh: F64; builds: U64; changes: U64;
    }

    fn ak_ai_find(ai: &AkAiWorld, id: AkEntityId) -> USize {
        let index: USize = cast<USize>(id.index);
        if index == 0 || index > len(&ai.lookup) { return 0; }
        let at: USize = ai.lookup[index-1];
        if at == 0 || ai.minds[at-1].id.generation != id.generation { return 0; }
        return at;
    }
    fn ak_ai_open(ai: &mut AkAiWorld, scene: &AkScene) -> I32 {
        let world: &AkWorld = &scene.world;
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if e.agent.mode == 0 { continue; }
            if !ak_ai_valid(world,e) || (e.surface_nav.kind > 0 && e.surface_nav.kind < 5) { return -81; }
            let body: USize = ak_physics_body_slot(&scene.physics,id);
            if body < len(&scene.physics.bodies) && scene.physics.bodies[body].kind == 0 { return -82; }
            let mut mind: AkMind = zero<AkMind>();
            mind.id = id; mind.agent = e.agent; mind.target = e.goal; mind.enabled = e.agent.mode == 1;
            mind.home = ak_ecs_position(e);
            mind.random = wrapping_add(wrapping_mul(id.index,U32(747796405)),id.generation);
            let count: USize = len(&e.tasks);
            resize(&mut mind.states,count);
            for j in 1..count {
                let key: USize = count-j;
                let p: USize = cast<USize>(e.tasks[key].parent)-1;
                mind.states[key].next = mind.states[p].first;
                mind.states[p].first = key+1;
            }
            if len(&ai.lookup) == 0 { resize(&mut ai.lookup,len(&world.entities)); }
            push(&mut ai.minds,move mind);
            ai.lookup[cast<USize>(id.index)-1] = len(&ai.minds);
        }
        if len(&ai.minds) == 0 { return 0; }
        let mut buckets: USize = 64;
        while buckets < len(&ai.minds)*2 { buckets = buckets*2; }
        resize(&mut ai.bins,buckets);
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if e.surface_nav.kind == 5 || e.agent.mode != 0 { continue; }
            let b: USize = ak_physics_body_slot(&scene.physics,id);
            if e.surface_nav.kind != 0 || e.terrain.cells != 0 || (b < len(&scene.physics.bodies) && scene.physics.bodies[b].kind == 0) {
                push(&mut ai.watched,AkNavWatch(id,e.transform.value,ak_ecs_position(e)));
            }
        }
        if !ak_nav_bake(&mut ai.mesh,scene) { return -80; }
        ai.builds = 1;
        return 0;
    }

    fn ak_ai_refresh(ai: &mut AkAiWorld, scene: &AkScene, now: F64) -> Bool {
        if now < ai.refresh { return true; }
        ai.refresh = now+0.125;
        let mut changed: Bool = false;
        for i in 0..len(&ai.watched) {
            let w: &mut AkNavWatch = &mut ai.watched[i];
            if w.id.index == 0 { continue; }
            if ak_ecs_row(&scene.world,w.id) == 0 { w.id = zero<AkEntityId>(); changed = true; continue; }
            let e: &AkEntity = &scene.world.entities[cast<USize>(w.id.index)-1];
            let t: AkEulerTransform = e.transform.value;
            let pos: AkWorldPosition = ak_ecs_position(e);
            if ak_geo_length_squared(ak_world_relative(pos,w.position,1024.0)) < 0.000001 &&
                ak_geo_length_squared(ak_geo_subtract(t.rotation,w.pose.rotation)) < 0.000001 &&
                ak_geo_length_squared(ak_geo_subtract(t.scale,w.pose.scale)) < 0.000001 { continue; }
            w.pose = t; w.position = pos; changed = true;
        }
        if !changed { return true; }
        if !ak_nav_bake(&mut ai.mesh,scene) { return false; }
        ai.builds = ai.builds+1;
        let count: USize = len(&ai.minds);
        for i in 0..count {
            ai.minds[i].moving = 0; ai.minds[i].route.status = 0; ai.minds[i].route.length = 0.0;
            resize(&mut ai.minds[i].route.points,0);
        }
        return true;
    }
}
