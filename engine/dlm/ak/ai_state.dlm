module ak.ai_state
import ak.pathfinding

native {
    record AkTaskState repr(C) {
        first: USize; next: USize; resume: USize; count: U32; status: U32;
        stamp: U64; until: F64; cooldown: F64; destination: AkVec3;
    }
    record AkNavGroup repr(C) { tick: U64; count: U32; }
    record AkMind repr(C) {
        id: AkEntityId; target: AkEntityId; enabled: Bool; home: AkWorldPosition; agent: AkAgent;
        states: Buffer<AkTaskState>; board: Array<F64,16>; route: AkRoute;
        status: U32; active: USize; moving: USize; serial: U64; random: U32; emitted: U64; visits: U64;
        time: F64; retry: F64; stalled: F32; speed: F32; stride: F32; destination: AkVec3;
        detour: Buffer<AkNavKey>; blocked: U64; blocked_until: F64; blocked_at: AkNavKey;
        shared: Bool; field_goal: AkNavHit; field_epoch: U64;
        bin_x: I32; bin_z: I32; neighbor: USize; controller: USize; grounded: Bool;
        position: AkVec3; direction: AkVec3; facing: AkVec3; velocity: AkVec3; moved: Bool; sensing: Bool; sensor: USize;
    }
    record AkNavWatch repr(C) { id: AkEntityId; pose: AkEulerTransform; position: AkWorldPosition; source: AkNavSource; }
    record AkAiBatchStats repr(C) {
        jobs: AkJobStats; active: USize; decisions: USize; follows: USize; ordered: USize; motion: USize; messages: USize;
    }
    record AkAiWork repr(C) { index: USize; slot: USize; decide: Bool; bypass: Bool; }
    record AkAiTuning repr(C) {
        lanes: USize; size: USize; phase: USize; parallel_: Bool;
        serial: Array<U64,5>; pool: Array<U64,5>;
    }
    record AkAiBatch repr(C) {
        think: AkAiTuning; motion: AkAiTuning;
        stats: AkAiBatchStats; waves: U64; evaluated: U64; moved: U64; ordered: U64;
        grid: Bool; sensing: Bool; heavy: USize; drivers: Buffer<USize>; work: Buffer<AkAiWork>;
    }
    record AkSightStats repr(C) {
        checks: U64; hits: U64; invalid: U64; rays: U64; candidates: U64; volumes: U64; linear: U64;
    }
    record AkSightMemo repr(C) {
        valid: Bool; visible: Bool; wall: Bool; source: AkEntityId; target: AkEntityId;
        eye: AkVec3; travel: AkVec3; version: U64; build: U64; winner: USize; walls: U64; layout: U64;
    }
    record AkSightProbe repr(C) { memo: AkSightMemo; stats: AkSightStats; }
    record AkSightMap repr(C) {
        tree: AkQueryTree; stats: AkSightStats; origin: AkWorldPosition;
        geometry: Buffer<AkNavVolume>; entries: Buffer<AkSightMemo>;
    }
    record AkAiWorld repr(C) {
        vision: AkSightMap;
        batch: AkAiBatch;
        mesh: AkNavMesh; stream: AkNavStream; search: AkSearch; minds: Buffer<AkMind>; lookup: Buffer<USize>;
        running: Buffer<USize>; groups: Buffer<AkNavGroup>; tick: U64;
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
            for j in 0..count {
                if e.tasks[j].kind == 20 { mind.sensing = true; }
                if e.tasks[j].kind == 13 {
                    mind.sensing = true;
                    push(&mut ai.vision.entries,zero<AkSightMemo>());
                    mind.sensor = len(&ai.vision.entries);
                    break;
                }
            }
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
        if len(&ai.minds) == 0 && world.nav_tiles.mode != 1 && world.routing.mode != 2 { return 0; }
        let mut buckets: USize = 64;
        while buckets < len(&ai.minds)*2 { buckets = buckets*2; }
        resize(&mut ai.bins,buckets);
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if e.surface_nav.kind == 5 || e.agent.mode != 0 { continue; }
            let b: USize = ak_physics_body_slot(&scene.physics,id);
            if e.surface_nav.kind != 0 || e.terrain.cells != 0 || (b < len(&scene.physics.bodies) && scene.physics.bodies[b].kind == 0) {
                push(&mut ai.watched,AkNavWatch(id,e.transform.value,ak_ecs_position(e),e.surface_nav));
            }
        }
        // Resolve controllers in one pass. Validate the cached index at use
        // time as pools may subsequently replace or reorder physics bodies.
        for j in 0..len(&scene.characters.controllers) {
            let b: USize = scene.characters.controllers[j].body;
            if b >= len(&scene.physics.bodies) { continue; }
            let key: USize = ak_ai_find(&*ai,scene.physics.bodies[b].entity);
            if key != 0 { ai.minds[key-1].controller = j+1; }
        }
        if ak_nav_tiled(world) {
            if !ak_tile_open(&mut ai.stream,&mut ai.mesh,scene) { return -80; }
            return 0;
        }
        if !ak_nav_bake(&mut ai.mesh,scene) { return -80; }
        ai.builds = 1;
        return 0;
    }

    fn ak_ai_dirty(ai: &mut AkAiWorld, at: USize) -> Bool {
        if at >= len(&ai.stream.index.sources) { return false; }
        let b: AkAabb = ai.stream.index.sources[at];
        if b.maximum.x <= b.minimum.x && b.maximum.z <= b.minimum.z { return false; }
        return ak_tile_invalidate(&mut ai.mesh,b);
    }

    fn ak_ai_tiles(ai: &mut AkAiWorld, scene: &AkScene, workers: &AkFrameWorkers) -> Bool {
        let w: &AkWorld = &scene.world;
        let mut dirty: Bool = ak_tile_field(&mut ai.stream,&mut ai.mesh,scene);
        let mut changed: Buffer<USize> = zero<Buffer<USize>>();
        for i in 0..len(&ai.watched) {
            let item: &mut AkNavWatch = &mut ai.watched[i];
            if item.id.index == 0 { continue; }
            let at: USize = cast<USize>(item.id.index)-1;
            if ak_ecs_row(w,item.id) == 0 { item.id = zero<AkEntityId>(); push(&mut changed,at); continue; }
            let e: &AkEntity = &w.entities[at];
            let t: AkEulerTransform = e.transform.value;
            let pos: AkWorldPosition = ak_ecs_position(e);
            let n: AkNavSource = e.surface_nav;
            if n.kind == item.source.kind && n.width == item.source.width && n.height == item.source.height &&
                n.depth == item.source.depth && n.cost == item.source.cost &&
                ak_geo_length_squared(ak_world_relative(pos,item.position,1024.0)) < 0.000001 &&
                ak_geo_length_squared(ak_geo_subtract(t.rotation,item.pose.rotation)) < 0.000001 &&
                ak_geo_length_squared(ak_geo_subtract(t.scale,item.pose.scale)) < 0.000001 { continue; }
            item.pose = t; item.position = pos; item.source = n;
            push(&mut changed,at);
        }
        if dirty || len(&changed) != 0 {
            for i in 0..len(&changed) { if ak_ai_dirty(ai,changed[i]) { dirty = true; } }
            if !ak_tile_reindex(&mut ai.stream,&mut ai.mesh,scene) { return false; }
            for i in 0..len(&changed) { if ak_ai_dirty(ai,changed[i]) { dirty = true; } }
        }

        ai.stream.count = 0;
        let rings: I32 = cast<I32>(ai.stream.cfg.radius);
        for i in 0..len(&ai.minds) {
            let mind: &AkMind = &ai.minds[i];
            if !mind.enabled || ak_ecs_row(w,mind.id) == 0 || !ak_region_awake(w,mind.id) { continue; }
            let e: &AkEntity = &w.entities[cast<USize>(mind.id.index)-1];
            let start: AkVec3 = ak_world_relative(ak_ecs_position(e),ai.mesh.origin,1024.0);
            let a: AkNavKey = ak_tile_key(&ai.mesh,start);
            let mut b: AkNavKey = a;
            if mind.moving != 0 {
                b = ak_tile_key(&ai.mesh,ak_nav_leg(&ai.mesh,start,mind.destination));
            }
            ak_tile_focus(&mut ai.stream,a,b,rings,!ak_tile_same(a,b));
        }
        // Preserve actor and region centres ahead of speculative requests.
        ak_tile_anchors(&mut ai.stream,&ai.mesh,scene);
        for i in 0..len(&ai.minds) {
            let mind: &AkMind = &ai.minds[i];
            if len(&mind.detour) == 0 || !mind.enabled || mind.moving == 0 ||
                ak_ecs_row(w,mind.id) == 0 || !ak_region_awake(w,mind.id) { continue; }
            for j in 0..len(&mind.detour) {
                let key: AkNavKey = mind.detour[j];
                ak_tile_focus(&mut ai.stream,key,key,0,false);
            }
        }
        if ai.stream.count == 0 && (ai.stream.cfg.mode == 1 || w.routing.mode == 2) && len(&ai.minds) == 0 {
            let mut p: AkWorldPosition = ai.mesh.origin;
            for i in 0..len(&w.order) {
                let e: &AkEntity = &w.entities[cast<USize>(w.order[i])-1];
                if (e.components & U32(5)) == 5 { p = ak_ecs_position(e); break; }
            }
            let a: AkNavKey = ak_tile_key(&ai.mesh,ak_world_relative(p,ai.mesh.origin,1024.0));
            ak_tile_focus(&mut ai.stream,a,a,rings,false);
        }

        let epoch: U64 = ai.mesh.epoch;
        if !ak_tile_pump(&mut ai.stream,&mut ai.mesh,scene,workers,dirty,false) { return false; }
        if epoch == ai.mesh.epoch { return true; }
        ai.builds = ai.builds+1;
        for i in 0..len(&ai.minds) {
            let r: &mut AkRoute = &mut ai.minds[i].route;
            if r.status != 1 { continue; }
            if ak_route_valid(&ai.mesh,&*r) { r.epoch = ai.mesh.epoch; continue; }
            r.status = 0; r.length = 0.0; r.cursor = 0;
            resize(&mut r.points,0); resize(&mut r.tiles,0);
            if ai.minds[i].moving != 0 { ai.mesh.tile_stats.repaths = ai.mesh.tile_stats.repaths+1; }
        }
        return true;
    }

    fn ak_ai_refresh(ai: &mut AkAiWorld, scene: &AkScene, now: F64) -> Bool {
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        return ak_ai_refresh_jobs(ai,scene,now,&workers);
    }
    fn ak_ai_refresh_jobs(ai: &mut AkAiWorld, scene: &AkScene, now: F64, workers: &AkFrameWorkers) -> Bool {
        if ai.mesh.side != 0 { return ak_ai_tiles(ai,scene,workers); }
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
