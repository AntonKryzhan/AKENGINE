module ak.script_host
import ak.scene
import ak.script_library

native {
    record AkScriptInstance repr(C) {
        id: AkEntityId; slot: USize; type_id: U64; hooks: U32; next: USize;
        state: Array<F64,16>; timers: Array<AkScriptTimer,4>; started: Bool; moved: Bool; last_phase: U32;
    }
    record AkScriptPacket repr(C) { target: AkScriptRef; event: AkMessage; }
    record AkScriptTrace repr(C) { tick: U64; instance: USize; phase: U32; tag: U32; value: F64; }
    record AkScriptHost repr(C) {
        path: Buffer<U8>; images: Buffer<AkScriptModule>; instances: Buffer<AkScriptInstance>;
        first: Array<USize,256>; by_entity: Buffer<USize>;
        pending: Buffer<AkScriptPacket>; delivery: Buffer<AkScriptPacket>;
        revision: U64; rejected: U64; poll_at: U64; reloads: U64; calls: U64; delivered: U64;
        fault: I32; failed: USize; phase: U32; reload_error: I32; diagnostics: Buffer<U8>;
        history: Array<AkScriptTrace,64>; written: U64;
        pause: Bool; break_tick: U64; break_code: U32; break_event: Bool; stopped: Bool;
        held: U64; pressed: U64; slot_request: U32; level_request: AkScriptSignal; rate: F64;
        break_instance: USize; break_phase: U32; hit: USize; hit_phase: U32;
        query_before: Bool; query_after: Bool; query_warm: Bool; queried: Bool;
    }

    fn ak_script_ref(id: AkEntityId) -> AkScriptRef { return AkScriptRef(id.index,id.generation); }
    fn ak_script_entity(id: AkScriptRef) -> AkEntityId { return AkEntityId(id.index,id.generation); }

    fn ak_script_collect(h: &mut AkScriptHost, world: &AkWorld) -> Unit {
        let mut last: Array<USize,256> = zero<Array<USize,256>>();
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            for j in 0..len(&e.behaviours) {
                let b: AkBehaviour = e.behaviours[j];
                if !b.enabled { continue; }
                let mut item: AkScriptInstance = zero<AkScriptInstance>();
                item.id = id; item.slot = j; item.type_id = b.type_id;
                let channel: USize = cast<USize>(b.channel);
                let number: USize = len(&h.instances)+1;
                if len(&h.by_entity) == 0 { resize(&mut h.by_entity,len(&world.entities)); }
                if h.by_entity[cast<USize>(id.index)-1] == 0 { h.by_entity[cast<USize>(id.index)-1] = number; }
                if last[channel] == 0 { h.first[channel] = number; }
                else { h.instances[last[channel]-1].next = number; }
                last[channel] = number;
                push(&mut h.instances,item);
            }
        }
    }

    fn ak_script_class(q: &AkWorldRequest) -> U64 {
        if q.name == null<U8>() || q.length == 0 || q.length > 48 { return 0; }
        let mut name: Array<U8,48> = zero<Array<U8,48>>();
        unsafe {
            let key: ForeignBuffer<U8> = foreign(q.name,q.length);
            for i in 0..q.length { name[i] = key[i]; }
        }
        return ak_behaviour_id(slice(&name,0,q.length));
    }

    fn ak_script_lookup(scene: &AkScene, base: AkWorldPosition, q: &mut AkWorldRequest) -> I32 {
        let mut id: AkEntityId = ak_script_entity(q.target);
        let mut next: USize = 0;
        let mut class_id: U64 = 0;
        if (q.op == 6 && q.length != 0) || q.op == 7 {
            class_id = ak_script_class(&*q);
            if class_id == 0 { return 0; }
        }
        if q.op == 2 || q.op == 3 || q.op == 6 {
            if q.cursor >= len(&scene.world.order) { return 0; }
            if q.op == 2 && (q.length == 0 || q.name == null<U8>()) { return 0; }
            if q.op == 3 && (id.index != 0 || id.generation != 0) && ak_ecs_row(&scene.world,id) == 0 { return 0; }
            for i in q.cursor..len(&scene.world.order) {
                let item: AkEntityId = ak_ecs_id_at(&scene.world,i);
                let entity: &AkEntity = &scene.world.entities[cast<USize>(item.index)-1];
                if !ak_life_known(entity) || (q.op == 6 && !ak_life_active(entity)) { continue; }
                if q.op == 6 {
                    if (entity.components & q.required) != q.required { continue; }
                    if class_id != 0 {
                        let slot: USize = ak_behaviour_find(&entity.behaviours,class_id);
                        if slot >= len(&entity.behaviours) || !entity.behaviours[slot].enabled { continue; }
                    }
                } else if q.op == 3 {
                    if entity.family.parent.index != id.index || entity.family.parent.generation != id.generation { continue; }
                } else {
                    if q.length != len(&entity.name) { continue; }
                    let mut same: Bool = true;
                    unsafe {
                        let key: ForeignBuffer<U8> = foreign(q.name,q.length);
                        for j in 0..q.length { if key[j] != entity.name[j] { same = false; break; } }
                    }
                    if !same { continue; }
                }
                id = item; next = i+1; break;
            }
            if next == 0 { return 0; }
        }
        if ak_ecs_row(&scene.world,id) == 0 { return 0; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        if !ak_life_known(e) || (q.op == 8 && !ak_life_active(e)) { return 0; }
        if q.op == 7 {
            let slot: USize = ak_behaviour_find(&e.behaviours,class_id);
            if slot >= len(&e.behaviours) { return 0; }
            let b: AkBehaviour = e.behaviours[slot];
            let mut target: AkScriptRef = zero<AkScriptRef>();
            if ak_ecs_row(&scene.world,b.target) != 0 && ak_life_known(&scene.world.entities[cast<USize>(b.target.index)-1]) { target = ak_script_ref(b.target); }
            q.behaviour = AkBehaviourInfo(true,b.enabled,b.channel,target,b.params);
            return 1;
        }
        let mut info: AkObjectInfo = zero<AkObjectInfo>();
        info.valid = true; info.entity = ak_script_ref(id); info.next = next;
        info.components = e.components; info.parent = ak_script_ref(e.family.parent);
        info.position = ak_world_relative(ak_ecs_position(e),base,1024.0);
        info.rotation = e.transform.value.rotation; info.scale = e.transform.value.scale;
        info.orientation = ak_transform_quat_from_euler(info.rotation);
        let body: USize = ak_physics_body_slot(&scene.physics,id);
        if body < len(&scene.physics.bodies) {
            info.has_body = true; info.body_kind = scene.physics.bodies[body].kind;
            info.body_enabled = ak_physics_enabled(scene.physics.bodies[body]);
            info.velocity = scene.physics.bodies[body].velocity;
        }
        q.info = info;
        return 1;
    }

    fn ak_script_weapon_read(scene: &AkScene, q: &mut AkWorldRequest) -> I32 {
        let id: AkEntityId = ak_script_entity(q.target);
        if ak_ecs_row(&scene.world,id) == 0 { return 0; }
        let at: USize = cast<USize>(id.index)-1;
        if !ak_life_known(&scene.world.entities[at]) { return 0; }
        if q.op == 14 || q.op == 15 {
            if q.cursor >= len(&scene.physics.colliders) { return 0; }
            let c: AkPhysicsCollider = scene.physics.colliders[q.cursor];
            if c.body != ak_physics_body_slot(&scene.physics,id) { return 0; }
            if q.op == 15 {
                q.required = c.fracture.style; q.result.layer = c.fracture.cells; q.radius = 298.0;
                if c.cut != 0 {
                    let v: &AkCutVolume = &scene.physics.cuts[c.cut-1];
                    q.info.components = v.strikes; q.info.next = v.remaining; q.result.next = len(&v.blocks);
                    q.radius = v.peak;
                }
                return 1;
            }
            let b: AkBarrier = c.barrier;
            q.required = b.preset; q.origin = AkVec3(c.material.density,b.sound,b.strength);
            q.travel = AkVec3(b.modulus,b.loss,b.deformation);
            q.info.position = AkVec3(b.dissipation,b.thickness,b.wear);
            return 1;
        }
        let p: AkWeaponProfile = scene.world.entities[at].weapon;
        if p.magazine == 0 { return 0; }
        let mut m: AkMagazine = ak_magazine_new(p);
        if at < len(&scene.world.magazines) { m = scene.world.magazines[at]; }
        q.required = m.rounds; q.result.layer = m.spare; q.info.components = p.magazine; q.info.body_kind = p.mode;
        q.result.hit = m.held; q.origin = AkVec3(cast<F32>(m.timer),cast<F32>(m.loading),0.0); q.info.next = cast<USize>(m.shots);
        q.behaviour.channel = m.last; q.filter.layers = m.material;
        q.travel = AkVec3(m.distance,m.path,m.spent); q.radius = m.remaining;
        return 1;
    }


    fn ak_script_health_read(scene: &AkScene, q: &mut AkWorldRequest) -> I32 {
        let id: AkEntityId = ak_script_entity(q.target);
        if ak_ecs_row(&scene.world,id) == 0 { return 0; }
        let at: USize = cast<USize>(id.index)-1;
        let entity: &AkEntity = &scene.world.entities[at];
        let p: AkHealthProfile = entity.health;
        if p.maximum <= 0.0 || !ak_life_known(entity) { return 0; }
        let mut v: AkVitalState = ak_vital_initial(p);
        if at < len(&scene.world.vitals) { v = scene.world.vitals[at]; }
        q.origin = AkVec3(v.health,p.maximum,v.armor); q.radius = p.armor;
        q.travel = AkVec3(v.lost,v.absorbed,v.resisted);
        q.result.entity = ak_script_ref(v.source); q.result.distance = v.cooldown; q.required = v.kind;
        q.info.position = AkVec3(p.resistance[0],p.resistance[1],p.resistance[2]);
        q.info.scale.x = p.resistance[3];
        return 1;
    }


    fn ak_script_body_read(scene: &AkScene, base: AkWorldPosition, q: &mut AkWorldRequest) -> I32 {
        let id: AkEntityId = ak_script_entity(q.target);
        if ak_ecs_row(&scene.world,id) == 0 || !ak_life_known(&scene.world.entities[cast<USize>(id.index)-1]) { return 0; }
        let w: &AkPhysicsWorld = &scene.physics;
        let index: USize = ak_physics_body_slot(w,id);
        if index >= len(&w.bodies) { return 0; }
        let b: AkPhysicsBody = w.bodies[index];
        if q.op == 9 {
            q.info.body_kind = b.kind; q.info.body_enabled = ak_physics_enabled(b);
            q.info.valid = b.sleeping; q.info.has_body = b.driven; q.required = b.flags;
            q.info.velocity = b.velocity; q.travel = b.force; q.radius = b.mass;
            return 1;
        }
        if q.op == 11 {
            if q.cursor >= len(&w.colliders) { return 0; }
            for i in q.cursor..len(&w.colliders) {
                let c: AkPhysicsCollider = w.colliders[i];
                if c.body != index { continue; }
                q.result.collider = i; q.result.next = i+1; q.info.body_kind = c.kind;
                q.info.body_enabled = (c.flags & U32(1)) != 0; q.result.trigger = (c.flags & U32(2)) != 0;
                q.required = c.flags; q.result.layer = c.layer; q.filter.layers = c.mask; q.info.components = c.event_mask;
                q.origin = c.center; q.travel = c.extent; q.radius = c.radius; q.result.distance = c.half_height;
                return 1;
            }
            return 0;
        }
        if q.cursor >= len(&w.events) { return 0; }
        for i in q.cursor..len(&w.events) {
            let e: AkPhysicsEvent = w.events[i];
            if e.kind == 6 || e.kind == 7 { continue; }
            let mut side: USize = 0;
            if e.a.index != id.index || e.a.generation != id.generation {
                if e.b.index != id.index || e.b.generation != id.generation { continue; }
                side = 1;
            }
            if !ak_physics_listens(w,e,side) { continue; }
            let m: AkPhysicsMeasure = ak_physics_event_measure(w,i);
            q.required = e.kind; q.result.entity = ak_script_ref(e.b);
            q.info.next = e.collider_a; q.result.collider = e.collider_b; q.result.normal = e.normal;
            if side == 1 {
                q.result.entity = ak_script_ref(e.a); q.result.normal = ak_geo_scale(e.normal,-1.0);
                q.info.next = e.collider_b; q.result.collider = e.collider_a;
            }
            q.filter.layers = w.colliders[q.info.next].layer; q.result.layer = w.colliders[q.result.collider].layer;
            q.result.point = ak_world_relative(e.point,base,1024.0); q.result.distance = e.separation;
            q.result.trigger = e.kind >= 3 && e.kind <= 5; q.result.next = i+1;
            q.origin = AkVec3(m.speed,m.impulse,0.0); q.info.components = e.age; q.info.body_enabled = m.swept;
            return 1;
        }
        return 0;
    }


    fn ak_script_query(scene: &AkScene, q: &mut AkWorldRequest) -> I32 {
        let owner: AkEntityId = ak_script_entity(q.owner);
        if ak_ecs_row(&scene.world,owner) == 0 { return 0; }
        let base: AkWorldPosition = ak_ecs_position(&scene.world.entities[cast<USize>(owner.index)-1]);
        if (q.op >= 1 && q.op <= 3) || q.op == 6 || q.op == 7 || q.op == 8 { return ak_script_lookup(scene,base,q); }
        if q.op >= 13 && q.op <= 15 { return ak_script_weapon_read(scene,q); }
        if q.op == 12 { return ak_script_health_read(scene,q); }
        if q.op >= 9 && q.op <= 11 { return ak_script_body_read(scene,base,q); }
        let overlap: Bool = q.op == 5;
        if (!overlap && q.op != 4) || q.filter.layers == 0 || !ak_geo_vec_finite(q.origin) ||
            !ak_geo_vec_finite(q.travel) || !is_finite(q.radius) || q.radius < 0.0 || q.radius > 1.0e9 ||
            ak_geo_length_squared(q.origin) > 1.0e18 { return 0; }
        let squared: F32 = ak_geo_length_squared(q.travel);
        if squared > 1.0e18 || (overlap && (squared != 0.0 || q.radius <= 0.0)) ||
            (!overlap && (squared <= 0.0 || q.cursor != 0)) { return 0; }
        let mut flags: U32 = 14;
        if q.filter.triggers { flags = 15; }
        let start: AkWorldPosition = ak_world_add_offset(base,q.origin,1024.0);
        let hit: AkPhysicsHit = ak_physics_query(&scene.physics,start,q.travel,q.radius,flags,
            ak_script_entity(q.filter.exclude),q.filter.layers,false,overlap,q.cursor);
        if !hit.hit || ak_ecs_row(&scene.world,hit.entity) == 0 { return 0; }
        let c: AkPhysicsCollider = scene.physics.colliders[hit.collider];
        q.result = AkQueryHit(true,ak_script_ref(hit.entity),ak_world_relative(hit.point,base,1024.0),
            hit.normal,ak_geo_length(q.travel)*hit.time,c.layer,(c.flags & 2) != 0,hit.collider,hit.collider+1);
        return 1;
    }

    export unsafe fn ak_script_read_world(raw: OpaqueHandle, request: Ptr<AkWorldRequest>, size: USize) -> I32 {
        if size != size_of<AkWorldRequest>() || request == null<AkWorldRequest>() { return -3; }
        let p: Ptr<AkScene> = handle_ptr<AkScene>(raw);
        if p == null<AkScene>() { return -3; }
        return ak_script_query(&*p,&mut *request);
    }

    fn ak_script_world(scene: &AkScene, owner: AkScriptRef) -> AkScriptWorld {
        unsafe { return AkScriptWorld(owner,handle(as_raw(borrowed_ptr(scene))),fn_ptr(ak_script_read_world)); }
    }

    fn ak_script_dispatch(run: RawFnPtr, world_api: Bool, scene: &AkScene, c: &mut AkScriptContext) -> I32 {
        if !world_api { return ak_script_call(run,c); }
        if run == zero<RawFnPtr>() { return -1; }
        let mut world: AkScriptWorld = ak_script_world(scene,c.entity);
        return ak_script_call_world(run,&mut world,c);
    }

    // The v2 read callback may have concurrent callers. Only publish a hint
    // here. The simulation owner alone can build or refit after dispatch.
    record AkScriptReads repr(C) { scene: OpaqueHandle; queried: AtomicBool; }
    unsafe fn ak_script_watch_read(raw: OpaqueHandle, request: Ptr<AkWorldRequest>, size: USize) -> I32 {
        if size != size_of<AkWorldRequest>() || request == null<AkWorldRequest>() { return -3; }
        let reads: Ptr<AkScriptReads> = handle_ptr<AkScriptReads>(raw);
        if reads == null<AkScriptReads>() { return -3; }
        if (*request).op == 4 || (*request).op == 5 { atomic_store(&(*reads).queried,true,Relaxed); }
        return ak_script_read_world((*reads).scene,request,size);
    }

    fn ak_script_watch(run: RawFnPtr, scene: &AkScene, c: &mut AkScriptContext, queried: &mut Bool) -> I32 {
        if run == zero<RawFnPtr>() { return -1; }
        let mut world: AkScriptWorld = ak_script_world(scene,c.entity);
        let reads: AkScriptReads = AkScriptReads(world.scene,atomic<Bool>(false));
        unsafe {
            world.scene = handle(as_raw(borrowed_ptr(&reads)));
            world.read = fn_ptr(ak_script_watch_read);
        }
        let status: I32 = ak_script_call_world(run,&mut world,c);
        *queried = atomic_load(&reads.queried,Relaxed);
        return status;
    }

    fn ak_script_call_world(run: RawFnPtr, world: &mut AkScriptWorld, c: &mut AkScriptContext) -> I32 {
        unsafe {
            let result: I32 = call_trusted(ak_script_v2,run,as_raw(borrowed_ptr(c)),size_of<AkScriptContext>(),
                as_raw(borrowed_ptr(world)),size_of<AkScriptWorld>(),size_of<AkWorldRequest>());
            if result != 1 { if result == 0 { return -2; } return result; }
        }
        return c.output.fault;
    }


    fn ak_script_context(scene: &AkScene, item: &AkScriptInstance, tick: U64, elapsed: F64, phase: U32) -> AkScriptContext {
        let mut c: AkScriptContext = zero<AkScriptContext>();
        let e: &AkEntity = &scene.world.entities[cast<USize>(item.id.index)-1];
        let b: AkBehaviour = e.behaviours[item.slot];
        let pos: AkWorldPosition = ak_ecs_position(e);
        c.phase = phase; c.type_id = b.type_id; c.entity = ak_script_ref(item.id);
        c.params = b.params; c.channel = b.channel; c.state = item.state;
        c.tick = tick; c.elapsed = elapsed;
        c.cell_x = pos.cell.x; c.cell_y = pos.cell.y; c.cell_z = pos.cell.z;
        c.position = ak_world_local_float(pos);
        c.rotation = e.transform.value.rotation; c.scale = e.transform.value.scale;
        if ak_ecs_row(&scene.world,b.target) != 0 && ak_life_known(&scene.world.entities[cast<USize>(b.target.index)-1]) {
            c.target = ak_script_ref(b.target);
            let other: AkWorldPosition = ak_ecs_position(&scene.world.entities[cast<USize>(b.target.index)-1]);
            c.target_delta = ak_world_relative(other,pos,1024.0);
        }
        let body: USize = ak_physics_body_slot(&scene.physics,item.id);
        if body < len(&scene.physics.bodies) { c.velocity = scene.physics.bodies[body].velocity; }
        return c;
    }

    fn ak_script_present(scene: &AkScene, item: &AkScriptInstance) -> Bool {
        if ak_ecs_row(&scene.world,item.id) == 0 { return false; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(item.id.index)-1];
        return item.slot < len(&e.behaviours) && e.behaviours[item.slot].enabled && e.behaviours[item.slot].type_id == item.type_id;
    }

    fn ak_script_finite(state: Array<F64,16>) -> Bool {
        for j in 0..16 { if !is_finite(state[j]) { return false; } }
        return true;
    }

    fn ak_script_revision(bytes: &Buffer<U8>) -> U64 {
        if len(bytes) != 25 || bytes[24] != 10 || !ak_text_equal(slice(bytes,0,8),utf8_bytes("AKDLM 1 ")) { return 0; }
        let n: AkTextNumber = ak_text_number(slice(bytes,8,16),16);
        if !n.valid { return 0; }
        return n.value;
    }

    // Probe every active class, then migrate a private copy. No world writes or queued
    // callbacks can escape a rejected candidate. Earlier images close only after swap.
    fn ak_script_replace(h: &mut AkScriptHost, scene: &AkScene, tick: U64, elapsed: F64, manifest: &Buffer<U8>) -> I32 {
        let rev: U64 = ak_script_revision(manifest);
        if rev == 0 { return -20; }
        if rev == h.revision { h.rejected = 0; return 0; }
        h.rejected = rev;
        let mut staged: Buffer<AkScriptInstance> = buffer<AkScriptInstance>(len(&h.instances));
        for i in 0..len(&staged) { staged[i] = h.instances[i]; }
        unsafe {
            let lib: OsLibrary = ak_script_load(slice(&h.path,0,len(&h.path)),slice(manifest,8,16));
            if !os_library_is_open(&lib) { return -21; }
            let mut run: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ak_script_v2"));
            let world_api: Bool = run != zero<RawFnPtr>();
            if !world_api { run = os_library_procedure(&lib,utf8_bytes("ak_script_v1")); }
            if run == zero<RawFnPtr>() { return -22; }
            for i in 0..len(&staged) {
                let mut query: AkScriptContext = zero<AkScriptContext>();
                query.type_id = staged[i].type_id;
                let code: I32 = ak_script_dispatch(run,world_api,scene,&mut query);
                if code != 0 || query.hooks == 0 || (query.hooks & ~U32(126)) != 0 { h.failed = i; return -23; }
                staged[i].hooks = query.hooks;
            }
            if h.revision != 0 {
                for i in 0..len(&staged) {
                    if !staged[i].started || (staged[i].hooks & U32(32)) == 0 || !ak_script_present(scene,&staged[i]) { continue; }
                    let mut c: AkScriptContext = ak_script_context(scene,&staged[i],tick,elapsed,5);
                    let status: I32 = ak_script_dispatch(run,world_api,scene,&mut c);
                    if status != 0 || !ak_script_finite(c.state) || c.output.flags != 0 || c.output.count != 0 || c.output.timer_mask != 0 {
                        h.failed = i;
                        if status != 0 { return status; }
                        return -24;
                    }
                    staged[i].state = c.state;
                }
                h.reloads = h.reloads+1;
            }
            let mut next: Buffer<AkScriptModule> = buffer<AkScriptModule>(0);
            let debug: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ak_script_debug_v1"));
            push(&mut next,AkScriptModule(move lib,run,world_api,debug,rev));
            h.instances = move staged;
            h.images = move next;
        }
        h.query_before = false; h.query_after = false; h.query_warm = false;
        h.revision = rev; h.rejected = 0;
        return 0;
    }

    fn ak_script_poll(h: &mut AkScriptHost, scene: &AkScene, tick: U64, elapsed: F64, force: Bool) -> I32 {
        if len(&h.instances) == 0 { return 0; }
        if len(&h.path) == 0 { h.reload_error = -25; return -25; }
        let now: U64 = os_monotonic_ns();
        if !force && now < h.poll_at { return h.reload_error; }
        h.poll_at = saturating_add(now,U64(250000000));
        let path: Slice<U8> = slice(&h.path,0,len(&h.path));
        let mut error_path: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut error_path,utf8_bytes(".error"));
        let errors: OsRead = os_file_read(slice(&error_path,0,len(&error_path)),32768);
        h.diagnostics = move errors.bytes;
        let file: OsRead = os_file_read(path,64);
        if file.status != 0 { h.reload_error = -26; return -26; }
        let rev: U64 = ak_script_revision(&file.bytes);
        if !force && rev != 0 && rev == h.rejected { return h.reload_error; }
        h.reload_error = ak_script_replace(h,scene,tick,elapsed,&file.bytes);
        return h.reload_error;
    }

    fn ak_script_source(h: &AkScriptHost, i: USize, phase: U32) -> Buffer<U8> {
        let mut text: Buffer<U8> = buffer<U8>(0);
        if i >= len(&h.instances) || len(&h.images) == 0 { return move text; }
        let source: AkScriptOrigin = ak_script_origin(&h.images[0],h.instances[i].type_id,phase);
        if source.length != 0 {
            ak_text_append(&mut text,slice(&source.file,0,source.length));
            push(&mut text,U8(58)); ak_text_unsigned(&mut text,cast<U64>(source.line));
        }
        return move text;
    }

    fn ak_script_reason(code: I32) -> Utf8 {
        if code == -90 { return "Invalid object pool or capacity exceeded"; }
        if code == -2 { return "DLM callback trapped"; }
        if code == -20 { return "Invalid AKDLM manifest"; }
        if code == -21 { return "Cannot load DLM image"; }
        if code == -22 { return "Missing script entry"; }
        if code == -23 { return "Missing component or ABI mismatch"; }
        if code == -24 { return "Reload must only migrate finite state"; }
        if code == -25 { return "Select a trusted module with --scripts <file.akdlm>"; }
        if code == -26 { return "Cannot read AKDLM manifest"; }
        if code == -27 { return "Invalid component output"; }
        if code == -28 { return "Script event budget exceeded"; }
        if code == -29 { return "Incompatible physics body"; }
        if code == -80 { return "NavMesh exceeds the bake budget. Increase cell size or reduce surface area"; }
        if code == -81 { return "Invalid behavior tree or navigation surface attached to an agent"; }
        if code == -82 { return "An AI agent cannot drive a static body"; }
        if code == -83 { return "AI simulation failed"; }
        return "DLM script failure";
    }
}
