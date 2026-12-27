module ak.pool
import ak.gameplay

native {
    fn ak_pool_id(world: &AkWorld, at: USize) -> AkEntityId {
        return AkEntityId(cast<U32>(at+1),world.slots[at].generation);
    }

    fn ak_pool_body_off(scene: &mut AkScene, id: AkEntityId) -> Unit {
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b == len(&scene.physics.bodies) { return; }
        let flags: U32 = scene.physics.bodies[b].flags;
        scene.world.entities[cast<USize>(id.index)-1].life.flags = flags;
        scene.physics.bodies[b].flags = flags & U32(6);
        // Never warm start a new occupant with the previous one's contacts.
        let mut n: USize = 0;
        for i in 0..len(&scene.physics.cache) {
            let item: AkPhysicsCached = scene.physics.cache[i];
            if scene.physics.colliders[ak_physics_pair_a(item.key)].body == b ||
                scene.physics.colliders[ak_physics_pair_b(item.key)].body == b { continue; }
            if n != i { scene.physics.cache[n] = item; }
            n = n+1;
        }
        resize(&mut scene.physics.cache,n);
    }

    fn ak_pool_body_on(scene: &mut AkScene, id: AkEntityId) -> Unit {
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b < len(&scene.physics.bodies) {
            scene.physics.bodies[b].flags = scene.world.entities[cast<USize>(id.index)-1].life.flags;
        }
    }

    fn ak_pool_script_first(h: &AkScriptHost, at: USize) -> USize {
        if at < len(&h.by_entity) && h.by_entity[at] != 0 { return h.by_entity[at]-1; }
        return len(&h.instances);
    }

    fn ak_pool_rebind(scene: &mut AkScene, h: &mut AkScriptHost, at: USize, generation: U32, reset: Bool) -> Unit {
        let old: AkEntityId = ak_pool_id(&scene.world,at);
        let b: USize = ak_physics_body_slot(&scene.physics,old);
        let id: AkEntityId = AkEntityId(old.index,generation);
        scene.world.slots[at].generation = generation;
        if b < len(&scene.physics.bodies) { scene.physics.bodies[b].entity = id; scene.physics.bodies[b].dormant = false; }
        let source: AkEntityId = scene.world.entities[at].life.source;
        if source.index != 0 {
            let base: USize = cast<USize>(source.index)-1;
            for j in 0..len(&scene.world.entities[at].behaviours) {
                if scene.world.entities[base].behaviours[j].target.index == source.index {
                    scene.world.entities[at].behaviours[j].target = id;
                }
            }
        }
        for i in ak_pool_script_first(&*h,at)..len(&h.instances) {
            if h.instances[i].id.index != id.index { break; }
            h.instances[i].id = id;
            if reset {
                h.instances[i].state = zero<Array<F64,16>>();
                h.instances[i].timers = zero<Array<AkScriptTimer,4>>();
                h.instances[i].started = false; h.instances[i].moved = false; h.instances[i].last_phase = 0;
            }
        }
    }

    fn ak_pool_acquire(scene: &mut AkScene, game: &mut AkGameState, source: AkEntityId, offset: AkVec3) -> AkEntityId {
        if ak_ecs_row(&scene.world,source) == 0 || !ak_geo_vec_finite(offset) { return zero<AkEntityId>(); }
        let base: USize = cast<USize>(source.index)-1;
        let pos: AkWorldPosition = ak_world_add_offset(ak_ecs_position(&scene.world.entities[base]),offset,1024.0);
        return ak_pool_acquire_at(scene,game,source,pos);
    }

    fn ak_pool_acquire_at(scene: &mut AkScene, game: &mut AkGameState, source: AkEntityId, pos: AkWorldPosition) -> AkEntityId {
        if ak_ecs_row(&scene.world,source) == 0 || !ak_world_is_finite(pos) { return zero<AkEntityId>(); }
        let base: USize = cast<USize>(source.index)-1;
        let pool: AkLifetime = scene.world.entities[base].life;
        if pool.state != 1 { return zero<AkEntityId>(); }
        for at in pool.search..pool.first+cast<USize>(pool.profile.capacity) {
            if scene.world.entities[at].life.state != 2 { continue; }
            let id: AkEntityId = ak_pool_id(&scene.world,at);
            scene.world.entities[at].transform = scene.world.entities[base].transform;
            scene.world.entities[at].position = scene.world.entities[base].position;
            scene.world.entities[at].playback = scene.world.entities[base].playback;
            scene.world.entities[at].fx_state = zero<AkVfxState>();
            scene.world.entities[at].fx_state.start = game.elapsed;
            let body: USize = ak_physics_body_slot(&scene.physics,id);
            if body < len(&scene.physics.bodies) {
                let prototype: USize = ak_physics_body_slot(&scene.physics,source);
                let mut value: AkPhysicsBody = scene.physics.bodies[prototype];
                value.entity = id;
                scene.physics.bodies[body] = value;
            }
            if !ak_game_set_position(scene,id,pos,false) { return zero<AkEntityId>(); }
            scene.world.entities[base].life.search = at+1;
            scene.world.entities[at].life.state = 3;
            if at < len(&scene.world.magazines) {
                scene.world.magazines[at] = ak_magazine_new(scene.world.entities[base].weapon);
            }
            if body < len(&scene.physics.bodies) {
                for i in 0..len(&game.arsenal.surfaces) {
                    let k: USize = game.arsenal.surfaces[i];
                    if scene.physics.colliders[k].body == body { scene.physics.colliders[k].barrier.wear = 0.0; }
                }
            }
            if at < len(&scene.world.vitals) { scene.world.vitals[at] = ak_vital_initial(scene.world.entities[base].health); }
            scene.world.entities[at].life.remaining = cast<F64>(pool.profile.lifetime);
            scene.world.entities[at].life.flags = pool.flags;
            ak_pool_body_on(scene,id);
            push(&mut game.pools.changed,id);
            game.pools.spawned = wrapping_add(game.pools.spawned,U64(1));
            game.changed = true;
            return id;
        }
        return zero<AkEntityId>();
    }

    fn ak_pool_reserve(scene: &mut AkScene, game: &mut AkGameState, source: AkEntityId) -> Bool {
        let base: USize = cast<USize>(source.index)-1;
        let p: AkPoolProfile = scene.world.entities[base].life.profile;
        scene.world.entities[base].life.first = len(&scene.world.entities);
        scene.world.entities[base].life.search = len(&scene.world.entities);
        scene.world.entities[base].life.state = 1;
        let b: USize = ak_physics_body_slot(&scene.physics,source);
        let body: Bool = b < len(&scene.physics.bodies);
        let mut shapes: Buffer<AkPhysicsCollider> = buffer<AkPhysicsCollider>(0);
        if body {
            ak_pool_body_off(scene,source);
            for i in 0..len(&scene.physics.colliders) {
                if scene.physics.colliders[i].body == b { push(&mut shapes,scene.physics.colliders[i]); }
            }
        }
        for i in 0..cast<USize>(p.capacity) {
            let mut e: AkEntity = ak_ecs_copy_entity(&scene.world.entities[base]);
            e.life = zero<AkLifetime>(); e.life.source = source; e.life.state = 2;
            ak_text_append(&mut e.name,utf8_bytes(" #")); ak_text_unsigned(&mut e.name,cast<U64>(i+1));
            let id: AkEntityId = ak_ecs_create(&mut scene.world,buffer<U8>(0));
            if id.index == 0 { return false; }
            let at: USize = cast<USize>(id.index)-1;
            scene.world.entities[at] = move e;
            if len(&scene.world.tree) != 0 { push(&mut scene.world.tree,id.index); }
            if body {
                let mut copy: AkPhysicsBody = scene.physics.bodies[b];
                copy.entity = id;
                let slot: USize = len(&scene.physics.bodies);
                if !ak_physics_add_body(&mut scene.physics,copy) { return false; }
                for j in 0..len(&shapes) {
                    let mut c: AkPhysicsCollider = shapes[j]; c.body = slot;
                    if !ak_physics_add_collider(&mut scene.physics,c) { return false; }
                }
            }
            ak_pool_rebind(scene,&mut game.host,at,id.generation,false);
        }
        for j in 0..cast<USize>(p.initial) {
            if ak_pool_acquire(scene,game,source,zero<AkVec3>()).index == 0 { return false; }
        }
        return true;
    }

    // Append only. Authored slots (including holes), body indices and hierarchy order stay stable.
    fn ak_pool_prepare(scene: &mut AkScene, game: &mut AkGameState) -> Bool {
        if !ak_pool_validate(&*scene) { return false; }
        for i in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,i);
            let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            if e.life.profile.capacity != 0 && (e.modules & U32(65536)) == 0 { push(&mut game.pools.templates,id); }
        }
        let free: U32 = scene.world.free_head;
        scene.world.free_head = 0;
        for i in 0..len(&game.pools.templates) {
            let id: AkEntityId = game.pools.templates[i];
            if !ak_pool_reserve(scene,game,id) { scene.world.free_head = free; return false; }
        }
        scene.world.free_head = free;
        for i in 0..len(&scene.physics.colliders) {
            if scene.physics.colliders[i].barrier.preset != 0 { push(&mut game.arsenal.surfaces,i); }
            if scene.physics.colliders[i].fracture.cells != 0 { game.arsenal.cutting = true; }
        }
        for row in 0..len(&scene.world.order) {
            let at: USize = cast<USize>(scene.world.order[row])-1;
            let wp: AkWeaponProfile = scene.world.entities[at].weapon;
            if wp.magazine != 0 {
                if !ak_weapon_valid(wp) { return false; }
                if wp.rotor.length != 0.0 { game.arsenal.thermo = true; }
                if len(&scene.world.magazines) == 0 { resize(&mut scene.world.magazines,len(&scene.world.entities)); }
                scene.world.magazines[at] = ak_magazine_new(wp);
                if scene.world.entities[at].life.state != 1 { push(&mut game.arsenal.members,at); }
            }
            let p: AkHealthProfile = scene.world.entities[at].health;
            if p.maximum == 0.0 { continue; }
            if len(&scene.world.vitals) == 0 { resize(&mut scene.world.vitals,len(&scene.world.entities)); }
            scene.world.vitals[at] = ak_vital_initial(p);
            if scene.world.entities[at].life.state == 1 { continue; }
            push(&mut game.damage.members,at);
            if p.impact > 0.0 { game.damage.impacts = true; }
            if p.regeneration > 0.0 { game.damage.regenerates = true; }
        }
        return true;
    }

    // Called before Apply Play Changes. Never copy transient objects into the undo history.
    fn ak_pool_strip(scene: &mut AkScene) -> Unit {
        resize(&mut scene.world.vitals,0);
        resize(&mut scene.world.cut_map,0); resize(&mut scene.world.broken,0); resize(&mut scene.world.pieces,0);
        resize(&mut scene.physics.cuts,0);
        for i in 0..len(&scene.physics.colliders) { scene.physics.colliders[i].cut = 0; }
        resize(&mut scene.world.magazines,0); resize(&mut scene.world.tracers,0);
        for i in 0..len(&scene.physics.colliders) { scene.physics.colliders[i].barrier.wear = 0.0; }
        let mut n: USize = len(&scene.world.entities);
        while n != 0 && scene.world.entities[n-1].life.source.index != 0 { n = n-1; }
        let removed: USize = len(&scene.world.entities)-n;
        if removed != 0 {
            resize(&mut scene.world.entities,n); resize(&mut scene.world.slots,n);
            let rows: USize = len(&scene.world.order)-removed; resize(&mut scene.world.order,rows);
            if len(&scene.world.tree) > rows { resize(&mut scene.world.tree,rows); }
            let mut bodies: USize = len(&scene.physics.bodies);
            while bodies != 0 && cast<USize>(scene.physics.bodies[bodies-1].entity.index) > n { bodies = bodies-1; }
            let mut shapes: USize = len(&scene.physics.colliders);
            while shapes != 0 && scene.physics.colliders[shapes-1].body >= bodies { shapes = shapes-1; }
            resize(&mut scene.physics.colliders,shapes); resize(&mut scene.physics.bodies,bodies);
            if len(&scene.physics.entity_to_body) > n+1 { resize(&mut scene.physics.entity_to_body,n+1); }
            resize(&mut scene.physics.cache,0); resize(&mut scene.physics.contacts,0); resize(&mut scene.physics.events,0);
            resize(&mut scene.physics.measures,0); resize(&mut scene.physics.event_measures,0); resize(&mut scene.physics.swept_hits,0);
        }
        for i in 0..n {
            if scene.world.entities[i].life.state == 0 { continue; }
            let id: AkEntityId = ak_pool_id(&scene.world,i); ak_pool_body_on(scene,id);
            let p: AkPoolProfile = scene.world.entities[i].life.profile;
            scene.world.entities[i].life = zero<AkLifetime>();
            scene.world.entities[i].life.profile = p;
        }
    }
}
