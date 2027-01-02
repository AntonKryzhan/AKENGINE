module ak.ecs
import ak.transform
import ak.armory
import ak.mesh
import ak.jobs
import ak.media
import ak.ai_types
import ak.world
import ak.text
import game.bindings
import ak.animation
import ak.vfx
import ak.terrain
import ak.atmosphere
import ak.post

native {
    record AkEntityId repr(C) { index: U32; generation: U32; }
    record AkBehaviour repr(C) {
        name: Array<U8,48>; length: USize; type_id: U64; enabled: Bool; channel: U32;
        target: AkEntityId; params: Array<F64,8>;
    }

    fn ak_behaviour_id(name: Slice<U8>) -> U64 {
        if len(name) == 0 || len(name) > 48 { return 0; }
        let mut hash: U64 = 14695981039346656037;
        for i in 0..len(name) {
            let b: U8 = name[i];
            if !(b >= 65 && b <= 90) && !(b >= 97 && b <= 122) && !(i > 0 && ((b >= 48 && b <= 57) || b == 95)) { return 0; }
            hash = wrapping_mul(hash ^ cast<U64>(b),U64(1099511628211));
        }
        return hash;
    }

    fn ak_behaviour_new(name: Slice<U8>) -> AkBehaviour {
        let mut b: AkBehaviour = zero<AkBehaviour>();
        b.type_id = ak_behaviour_id(name);
        if b.type_id != 0 {
            b.enabled = true; b.length = len(name);
            for i in 0..len(name) { b.name[i] = name[i]; }
        }
        return b;
    }

    fn ak_behaviour_valid(b: AkBehaviour) -> Bool {
        if b.type_id == 0 || b.length > 48 || b.channel > 255 || (b.target.index == 0) != (b.target.generation == 0) ||
            ak_behaviour_id(slice(&b.name,0,b.length)) != b.type_id { return false; }
        for i in 0..8 { if !is_finite(b.params[i]) { return false; } }
        return true;
    }

    fn ak_behaviour_find(items: &Buffer<AkBehaviour>, type_id: U64) -> USize {
        for i in 0..len(items) { if items[i].type_id == type_id { return i; } }
        return len(items);
    }

    fn ak_behaviour_add(items: &mut Buffer<AkBehaviour>, b: AkBehaviour) -> Bool {
        if !ak_behaviour_valid(b) || len(&*items) >= 32 || ak_behaviour_find(&*items,b.type_id) != len(&*items) { return false; }
        push(items,b);
        return true;
    }

    record AkEntitySlot repr(C) { generation: U32; row: U32; next_free: U32; }
    record AkEntityTransform repr(C) { value: AkEulerTransform; dirty: U32; revision: U64; }
    record AkEntityPosition repr(C) { value: AkWorldPosition; authoritative: Bool; }
    record AkEntityCamera repr(C) { fov: F32; near: F32; far: F32; primary: Bool; }
    record AkEntityLight repr(C) { kind: U32; intensity: F32; color: AkVec3; range: F32; inner: F32; outer: F32; }
    record AkEntityBounds repr(C) { local: AkAabb; dirty: U32; revision: U64; }
    record AkMapPath repr(C) { path: Buffer<U8>; }
    record AkEntityMesh repr(C) { mesh: Buffer<U8>; material: Buffer<U8>; }
    record AkSprite repr(C) {
        layer: I32; pivot_x: F32; pivot_y: F32; tint: AkVec3; opacity: F32;
        columns: U32; rows: U32; first: U32; frames: U32; fps: U32; flags: U32;
        speed: F32;
    }
    record AkShot repr(C) {
        enabled: Bool; start: F32; blend: F32; target: AkEntityId; offset: AkVec3; orbit: F32;
    }

    fn ak_shot_valid(s: AkShot) -> Bool {
        return s.start >= 0.0 && s.start <= 86400.0 && s.blend >= 0.0 && s.blend <= 3600.0 &&
            abs(s.orbit) <= 720.0 && ak_geo_vec_finite(s.offset) && ak_geo_length_squared(s.offset) < 1.0e12;
    }

    record AkFamily repr(C) {
        parent: AkEntityId; local: AkVec3; rotation: AkQuat; scale: AkVec3;
        detail: U32; grass: U32; trees: U32;
        own: U64; inherited: U64; depth: U32; children: U32; bound: Bool; moved: Bool;
    }

    // Authored values are copied with the entity. A simulation owns its current hit points separately.
    record AkHealthProfile repr(C) {
        maximum: F32; armor: F32; resistance: Array<F32,4>;
        regeneration: F32; delay: F32; threshold: F32; impact: F32;
        response: U32; fragments: AkEntityId; pieces: U32; speed: F32;
    }
    record AkVitalState repr(C) {
        health: F32; armor: F32; cooldown: F32; source: AkEntityId; kind: U32;
        lost: F32; absorbed: F32; resisted: F32; hit: U64; defeated: U64;
    }

    fn ak_vital_initial(p: AkHealthProfile) -> AkVitalState {
        let mut v: AkVitalState = zero<AkVitalState>();
        v.health = p.maximum; v.armor = p.armor;
        return v;
    }

    fn ak_health_valid(p: AkHealthProfile) -> Bool {
        if !is_finite(p.maximum) || p.maximum <= 0.0 || p.maximum > 1.0e9 || !is_finite(p.armor) ||
            p.armor < 0.0 || p.armor > 1.0e9 || p.response > 2 || p.pieces > 64 ||
            !is_finite(p.speed) || p.speed < 0.0 || p.speed > 10000.0 ||
            (p.fragments.index == 0) != (p.fragments.generation == 0) ||
            (p.fragments.index == 0) != (p.pieces == 0) { return false; }
        for i in 0..4 {
            if !is_finite(p.resistance[i]) || abs(p.resistance[i]) > 100.0 { return false; }
        }
        let values: Array<F32,4> = array<Array<F32,4>>(p.regeneration,p.delay,p.threshold,p.impact);
        for i in 0..4 { if !is_finite(values[i]) || values[i] < 0.0 || values[i] > 1.0e9 { return false; } }
        return true;
    }


    record AkPoolProfile repr(C) { capacity: U32; initial: U32; lifetime: F32; }
    // 0 authored, 1 prototype, 2 available, 3 live, 4 suspended, 5 retired.
    record AkLifetime repr(C) {
        profile: AkPoolProfile; state: U32; source: AkEntityId; first: USize; search: USize;
        remaining: F64; flags: U32; paused: U64; suspended_at: F64;
    }

    // Bits 1 and 2 independently request streaming and simulation. Mode 4
    // keeps an actor running without making it a source. Bit 8 disables either.
    record AkRegionSource repr(C) {
        mode: U32; active: U32; preload: U32; retain: U32;
        radius: F32; margin: F32; priority: U32;
    }

    fn ak_region_default(mode: U32) -> AkRegionSource {
        return AkRegionSource(mode,1,2,4,512.0,64.0,128);
    }

    fn ak_region_valid(r: AkRegionSource) -> Bool {
        let kind: U32 = r.mode & ~U32(8);
        return kind >= 1 && kind <= 4 && r.active <= r.preload && r.preload <= r.retain && r.retain <= 16 &&
            r.radius >= 1.0 && r.radius <= 1000000.0 && r.margin >= 0.0 && r.margin <= 100000.0 && r.priority <= 255;
    }

    record AkEntity repr(C) {
        name: Buffer<U8>;
        mesh: AkEntityMesh;
        components: U32;
        transform: AkEntityTransform;
        position: AkEntityPosition;
        camera: AkEntityCamera;
        light: AkEntityLight;
        bounds: AkEntityBounds;
        sprite: AkSprite;
        ortho_height: F32;
        script: AkScript;
        playback: AkPlayback;
        emitter: AkEmitter;
        surface: AkSurfaceEdit;
        maps: Buffer<AkMapPath>;
        shader: Buffer<AkShaderNode>;
        terrain: AkTerrain;
        shot: AkShot;
        behaviours: Buffer<AkBehaviour>;
        family: AkFamily; prefab: Buffer<U8>;
        widget: AkWidget; caption: Buffer<U8>; receiver: AkEntityId;
        sound: AkSound; clip: Buffer<U8>; keys: Buffer<AkSequenceKey>;
        surface_nav: AkNavSource; agent: AkAgent; goal: AkEntityId; tasks: Buffer<AkTask>;
        vfx: AkVfx; decal: AkDecal; trail: AkTrail; fx_state: AkVfxState; life: AkLifetime; health: AkHealthProfile; weapon: AkWeaponProfile; modules: U32; prefab_rev: U64;
        region: AkRegionSource;
    }
    record AkTreeJobs repr(C) { ids: Buffer<AkEntityId>; plan: AkJobPlan; }
    record AkShotPath repr(C) { a: AkWorldPosition; b: AkWorldPosition; width: F32; life: F32; code: U32; }
    record AkBreakView repr(C) {
        owner: USize; mesh: AkMesh; parts: Buffer<AkMesh>; revision: U64;
    }
    // Fixed tick runtime state. One membership bit per source keeps independent
    // hysteresis at overlapping boundaries, even when source priorities change.
    record AkSimRegionStats repr(C) {
        sources: USize; active: USize; dormant: USize; woken: USize; suspended: USize; tests: USize;
    }
    record AkSimCircle repr(C) {
        id: AkEntityId; center: AkWorldPosition; inner: F64; outer: F64; previous: U32;
    }
    record AkSimMember repr(C) {
        id: AkEntityId; position: AkWorldPosition; stamp: U64; mask: U32; pinned: Bool; cached: Bool;
    }
    record AkSimRegions repr(C) {
        stats: AkSimRegionStats; circles: Buffer<AkSimCircle>; slots: Buffer<USize>;
        members: Buffer<AkSimMember>; stamp: U64; remapped: Bool; moved: Buffer<USize>;
    }
    record AkSimPolicy repr(C) {
        mode: U32; near_: F32; mid: F32; far_: F32; margin: F32;
        medium: U32; distant: U32; background: U32; budget: U32; paths: U32; delay: U32;
    }
    record AkSimStats repr(C) {
        near_: USize; medium: USize; distant: USize; background: USize; pinned: USize;
        due: USize; ran: USize; deferred: USize; forced: USize; spent: USize; over: USize;
        paths: USize; waiting: USize; tests: USize; oldest: USize;
    }
    record AkSimSlot repr(C) {
        id: AkEntityId; stamp: U64; tier: U32; pinned: Bool; flags: U32;
        next: U64; pending: F64; path_since: U64;
        position: AkWorldPosition; cached: Bool; priority: U32; weight: USize;
        ran: Bool; urgent: Bool; step: F64; link: USize;
    }
    record AkSimFocus repr(C) { center: AkWorldPosition; priority: U32; }
    record AkSimSchedule repr(C) {
        stats: AkSimStats; tick: U64; executed: U64; postponed: U64; overruns: U64; searches: U64; stalls: U64;
        slots: Buffer<USize>; members: Buffer<AkSimSlot>; active: Buffer<USize>;
        heads: Buffer<USize>; tails: Buffer<USize>; camera: AkEntityId; scanned: Bool;
        sources: Buffer<AkSimFocus>; count: USize; changed: Bool; policy: AkSimPolicy;
    }
    record AkWorld repr(C) {
        foliage: AkFoliage;
        cut_map: Buffer<USize>; broken: Buffer<AkBreakView>; pieces: Buffer<AkPiece>; grains: AkGrainPool;
        hierarchy: AkTreeJobs;
        slots: Buffer<AkEntitySlot>;
        entities: Buffer<AkEntity>;
        vitals: Buffer<AkVitalState>; magazines: Buffer<AkMagazine>; tracers: Buffer<AkShotPath>;
        order: Buffer<U32>;
        regions: Buffer<U32>;
        simulation: AkSimRegions;
        sim_policy: AkSimPolicy; schedule: AkSimSchedule;
        tree: Buffer<U32>; widgets: Buffer<U32>; decals: Buffer<USize>; trails: Buffer<USize>; ui_revision: U64;
        navigation: AkNavProfile; nav_tiles: AkNavTiling; routing: AkNavRouting; nav_agents: Buffer<U32>; ai_requests: Buffer<AkAiRequest>;
        sequence: AkSequence; buses: Array<AkBus,6>; requests: Buffer<AkMediaRequest>;
        free_head: U32;
        weather: AkWeather;
        post: AkPost;
        lut: AkColorLut;
    }

    fn ak_vfx_entity_valid(e: &AkEntity) -> Bool {
        if e.vfx.shape != 0 && (e.emitter.mode == 0 || !ak_vfx_valid(e.vfx)) { return false; }
        if e.decal.kind != 0 && (!ak_decal_valid(e.decal) || (e.components & U32(1)) == 0 ||
            (e.decal.kind == 4 && ((e.components & U32(81)) != 17 || e.emitter.mode != 0 || !e.surface.enabled || len(&e.maps) == 0 || len(&e.maps[0].path) == 0))) { return false; }
        return e.trail.kind == 0 || (ak_trail_valid(e.trail) && (e.components & 1) != 0);
    }
    fn ak_ecs_bytes(bytes: &Buffer<U8>) -> Buffer<U8> {
        return ak_text_copy(slice(bytes,0,len(bytes)));
    }

    fn ak_ecs_copy_entity(e: &AkEntity) -> AkEntity {
        return ak_ecs_copy_fields(e,ak_terrain_copy(&e.terrain));
    }

    fn ak_ecs_copy_fields(e: &AkEntity, terrain: AkTerrain) -> AkEntity {
        let mesh: AkEntityMesh = AkEntityMesh(ak_ecs_bytes(&e.mesh.mesh),ak_ecs_bytes(&e.mesh.material));
        let mut maps: Buffer<AkMapPath> = buffer<AkMapPath>(0);
        for i in 0..len(&e.maps) { push(&mut maps,AkMapPath(ak_ecs_bytes(&e.maps[i].path))); }
        let mut shader: Buffer<AkShaderNode> = buffer<AkShaderNode>(0);
        for i in 0..len(&e.shader) { push(&mut shader,e.shader[i]); }
        let mut behaviours: Buffer<AkBehaviour> = buffer<AkBehaviour>(len(&e.behaviours));
        for i in 0..len(&e.behaviours) { behaviours[i] = e.behaviours[i]; }
        let mut tasks: Buffer<AkTask> = buffer<AkTask>(len(&e.tasks));
        for i in 0..len(&tasks) { tasks[i] = e.tasks[i]; }
        let mut keys: Buffer<AkSequenceKey> = buffer<AkSequenceKey>(len(&e.keys));
        for i in 0..len(&keys) { keys[i] = e.keys[i]; }
        return AkEntity(ak_ecs_bytes(&e.name),move mesh,e.components,e.transform,e.position,e.camera,e.light,e.bounds,e.sprite,e.ortho_height,e.script,e.playback,e.emitter,e.surface,move maps,move shader,move terrain,e.shot,move behaviours,e.family,ak_ecs_bytes(&e.prefab),
            e.widget,ak_ecs_bytes(&e.caption),e.receiver,e.sound,ak_ecs_bytes(&e.clip),move keys,
            e.surface_nav,e.agent,e.goal,move tasks,e.vfx,e.decal,e.trail,zero<AkVfxState>(),e.life,e.health,e.weapon,e.modules,e.prefab_rev,e.region);
    }

    fn ak_life_active(e: &AkEntity) -> Bool { return e.life.state == 0 || e.life.state == 3; }
    fn ak_life_known(e: &AkEntity) -> Bool { return e.life.state != 2 && e.life.state != 5; }
    fn ak_ecs_visible(e: &AkEntity) -> Bool { return e.family.detail != 3 && ak_life_active(e) && ak_script_visible(e.script); }

    fn ak_vfx_span(e: &AkEntity, seconds: F64) -> AkParticleSpan {
        if !ak_life_active(e) || e.fx_state.stopped { return zero<AkParticleSpan>(); }
        return ak_emission(e.emitter,seconds-e.fx_state.start);
    }
    fn ak_vfx_forget(list: &mut Buffer<USize>, slot: USize) -> Unit {
        let count: USize = len(&*list);
        for i in 0..count {
            if list[i] != slot { continue; }
            for j in i+1..count { (*list)[j-1] = list[j]; }
            resize(list,count-1); break;
        }
    }
    fn ak_ecs_row(world: &AkWorld, id: AkEntityId) -> U32 {
        if id.index == 0 || id.generation == 0 || cast<USize>(id.index) > len(&world.slots) { return 0; }
        let slot: AkEntitySlot = world.slots[cast<USize>(id.index) - 1];
        if slot.generation != id.generation { return 0; }
        return slot.row;
    }

    fn ak_nav_tiled(w: &AkWorld) -> Bool {
        return w.nav_tiles.mode == 1 || (w.nav_tiles.mode == 0 && (w.routing.mode == 2 || len(&w.regions) != 0));
    }

    fn ak_sim_policy(raw: AkSimPolicy) -> AkSimPolicy {
        if raw.near_ == 0.0 && raw.mid == 0.0 && raw.far_ == 0.0 && raw.margin == 0.0 && raw.medium == 0 &&
            raw.distant == 0 && raw.background == 0 && raw.budget == 0 && raw.paths == 0 && raw.delay == 0 {
            return AkSimPolicy(raw.mode,32.0,96.0,256.0,4.0,2,6,20,256,16,12);
        }
        return raw;
    }

    fn ak_sim_policy_valid(t: AkSimPolicy) -> Bool {
        return t.mode <= 2 && t.near_ >= 1.0 && t.near_ < t.mid && t.mid < t.far_ && t.far_ <= 1000000.0
            && t.margin >= 0.0 && t.margin < t.near_ && t.medium >= 1 && t.medium <= t.distant
            && t.distant <= t.background && t.background <= 3600 && t.budget >= 1 && t.budget <= 1048576
            && t.paths >= 1 && t.paths <= 65536 && t.delay >= 1 && t.delay <= 3600;
    }

    fn ak_sim_policy_custom(raw: AkSimPolicy) -> Bool {
        let t: AkSimPolicy = ak_sim_policy(raw);
        let d: AkSimPolicy = ak_sim_policy(zero<AkSimPolicy>());
        return t.mode != 0 || t.near_ != d.near_ || t.mid != d.mid || t.far_ != d.far_ || t.margin != d.margin
            || t.medium != d.medium || t.distant != d.distant || t.background != d.background
            || t.budget != d.budget || t.paths != d.paths || t.delay != d.delay;
    }

    fn ak_sim_slot(w: &AkWorld, id: AkEntityId) -> USize {
        let s: &AkSimSchedule = &w.schedule;
        if w.sim_policy.mode == 0 || id.index == 0 || cast<USize>(id.index) > len(&s.slots) { return 0; }
        let slot: USize = s.slots[cast<USize>(id.index)-1];
        if slot == 0 || slot > len(&s.members) { return 0; }
        let m: &AkSimSlot = &s.members[slot-1];
        if m.stamp != s.tick || m.id.generation != id.generation { return 0; }
        return slot;
    }

    // Dormancy never changes component flags, render visibility or pool lifetime state.
    fn ak_region_awake(world: &AkWorld, id: AkEntityId) -> Bool {
        let sim: &AkSimRegions = &world.simulation;
        if sim.stats.sources == 0 || id.index == 0 || cast<USize>(id.index) > len(&sim.slots) { return true; }
        let slot: USize = sim.slots[cast<USize>(id.index)-1];
        if slot == 0 { return true; }
        let m: &AkSimMember = &sim.members[slot-1];
        return m.stamp != sim.stamp || m.id.generation != id.generation || m.pinned || m.mask != 0;
    }

    fn ak_ecs_id_at(world: &AkWorld, row: USize) -> AkEntityId {
        if row >= len(&world.order) { return zero<AkEntityId>(); }
        let index: U32 = world.order[row];
        return AkEntityId(index, world.slots[cast<USize>(index) - 1].generation);
    }

    fn ak_ecs_create(world: &mut AkWorld, name: Buffer<U8>) -> AkEntityId {
        let mut index: U32 = world.free_head;
        let mut generation: U32 = 1;
        if index == 0 {
            let count: USize = len(&world.slots);
            if count == 4294967295 { return zero<AkEntityId>(); }
            index = cast<U32>(count) + 1;
        } else {
            let slot: AkEntitySlot = world.slots[cast<USize>(index) - 1];
            generation = slot.generation;
        }
        let row: U32 = cast<U32>(len(&world.order)) + 1;
        let mut record_: AkEntity = zero<AkEntity>();
        record_.name = move name;
        if len(&record_.name) == 0 {
            ak_text_append(&mut record_.name, utf8_bytes("Entity_"));
            ak_text_unsigned(&mut record_.name, cast<U64>(index));
        }
        if world.free_head != 0 {
            let at: USize = cast<USize>(index) - 1;
            world.free_head = world.slots[at].next_free;
            world.slots[at] = AkEntitySlot(generation, row, 0);
            world.entities[at] = move record_;
        } else {
            push(&mut world.slots, AkEntitySlot(generation, row, 0));
            push(&mut world.entities, move record_);
        }
        push(&mut world.order, index);
        return AkEntityId(index, generation);
    }

    fn ak_ecs_destroy(world: &mut AkWorld, id: AkEntityId) -> Bool {
        let row: U32 = ak_ecs_row(&*world, id);
        if row == 0 { return false; }
        let end: USize = len(&world.order) - 1;
        for i in cast<USize>(row) - 1..end {
            let next: U32 = world.order[i + 1];
            world.order[i] = next;
            world.slots[cast<USize>(next) - 1].row = cast<U32>(i + 1);
        }
        resize(&mut world.order, end);
        let agents: USize = len(&world.nav_agents);
        for i in 0..agents {
            if world.nav_agents[i] != id.index { continue; }
            for j in i+1..agents { world.nav_agents[j-1] = world.nav_agents[j]; }
            resize(&mut world.nav_agents,agents-1);
            break;
        }
        let count_: USize = len(&world.regions);
        for i in 0..count_ {
            if world.regions[i] != id.index { continue; }
            for j in i+1..count_ { world.regions[j-1] = world.regions[j]; }
            resize(&mut world.regions,count_-1);
            break;
        }
        ak_vfx_forget(&mut world.trails,cast<USize>(id.index)-1);
        ak_vfx_forget(&mut world.decals,cast<USize>(id.index)-1);
        resize(&mut world.tree,0);
        world.hierarchy = zero<AkTreeJobs>();
        let widgets: USize = len(&world.widgets);
        for i in 0..widgets {
            if world.widgets[i] == id.index {
                for j in i+1..widgets { world.widgets[j-1] = world.widgets[j]; }
                resize(&mut world.widgets,widgets-1);
                world.ui_revision = wrapping_add(world.ui_revision,U64(1));
                break;
            }
        }
        for i in 0..end {
            let slot: USize = cast<USize>(world.order[i])-1;
            for j in 0..len(&world.entities[slot].behaviours) {
                if world.entities[slot].behaviours[j].target.index == id.index {
                    world.entities[slot].behaviours[j].target = zero<AkEntityId>();
                }
            }
            if world.entities[slot].health.fragments.index == id.index {
                world.entities[slot].health.fragments = zero<AkEntityId>();
                world.entities[slot].health.pieces = 0;
            }
            if world.entities[slot].goal.index == id.index { world.entities[slot].goal = zero<AkEntityId>(); }
            if world.entities[slot].receiver.index == id.index { world.entities[slot].receiver = zero<AkEntityId>(); }
            if world.entities[slot].family.parent.index == id.index { world.entities[slot].family = zero<AkFamily>(); }
            if world.entities[slot].shot.target.index == id.index { world.entities[slot].shot.target = zero<AkEntityId>(); }
        }
        let at: USize = cast<USize>(id.index) - 1;
        world.entities[at] = zero<AkEntity>();
        if id.generation == 4294967295 {
            world.slots[at] = zero<AkEntitySlot>();
        } else {
            world.slots[at] = AkEntitySlot(id.generation + 1, 0, world.free_head);
            world.free_head = id.index;
        }
        return true;
    }

    fn ak_ecs_rename(world: &mut AkWorld, id: AkEntityId, name: Buffer<U8>) -> Bool {
        if ak_ecs_row(&*world, id) == 0 || len(&name) == 0 { return false; }
        world.entities[cast<USize>(id.index) - 1].name = move name;
        return true;
    }

    fn ak_ecs_set_transform(entity: &mut AkEntity, value: AkEulerTransform) -> Unit {
        entity.components = entity.components | U32(1);
        entity.transform = AkEntityTransform(value, 31, wrapping_add(entity.transform.revision, U64(1)));
        entity.bounds.dirty = entity.bounds.dirty | U32(14);
    }

    fn ak_ecs_set_position(entity: &mut AkEntity, position: AkWorldPosition, authoritative: Bool) -> Unit {
        entity.components = entity.components | U32(2);
        entity.position = AkEntityPosition(ak_world_normalize(position, 1024.0), authoritative);
        entity.transform.dirty = entity.transform.dirty | U32(30);
        entity.bounds.dirty = entity.bounds.dirty | U32(14);
    }

    fn ak_ecs_set_camera(entity: &mut AkEntity, camera: AkEntityCamera) -> Unit {
        entity.components = entity.components | U32(4);
        entity.camera = camera;
    }

    fn ak_ecs_set_light(entity: &mut AkEntity, light: AkEntityLight) -> Unit {
        entity.components = entity.components | U32(8);
        entity.light = light;
    }

    fn ak_ecs_set_mesh(entity: &mut AkEntity, mesh: AkEntityMesh) -> Unit {
        entity.components = entity.components | U32(16);
        entity.mesh = move mesh;
        entity.transform.dirty = entity.transform.dirty | U32(8);
    }

    fn ak_sprite_default() -> AkSprite {
        return AkSprite(0,0.5,0.5,AkVec3(1.0,1.0,1.0),1.0,1,1,0,1,0,1,0.0);
    }

    fn ak_sprite_valid(s: AkSprite) -> Bool {
        if s.columns == 0 || s.columns > 16384 || s.rows == 0 || s.rows > 16384 { return false; }
        let count: U32 = s.columns*s.rows;
        return s.first < count && s.frames > 0 && s.frames <= count-s.first && s.fps <= 1000 && s.flags <= 7 &&
            s.pivot_x >= 0.0 && s.pivot_x <= 1.0 && s.pivot_y >= 0.0 && s.pivot_y <= 1.0 &&
            s.tint.x >= 0.0 && s.tint.x <= 1.0 && s.tint.y >= 0.0 && s.tint.y <= 1.0 &&
            s.tint.z >= 0.0 && s.tint.z <= 1.0 && s.opacity >= 0.0 && s.opacity <= 1.0 &&
            s.speed >= 0.0 && s.speed <= 100000.0;
    }

    fn ak_ecs_set_sprite(entity: &mut AkEntity, sprite: AkSprite) -> Bool {
        if !ak_sprite_valid(sprite) || (entity.components & U32(16)) == 0 ||
            !ak_text_equal(slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh)),utf8_bytes("builtin:plane")) { return false; }
        entity.components = entity.components | U32(64);
        entity.sprite = sprite;
        ak_ecs_set_bounds(entity,AkVec3(-sprite.pivot_x,-0.001,sprite.pivot_y-1.0),AkVec3(1.0-sprite.pivot_x,0.001,sprite.pivot_y));
        return true;
    }

    fn ak_ecs_set_camera2d(entity: &mut AkEntity, height: F32) -> Bool {
        if (entity.components & U32(4)) == 0 || !is_finite(height) || height < 0.001 || height > 1000000.0 { return false; }
        entity.ortho_height = height;
        return true;
    }

    fn ak_ecs_set_bounds(entity: &mut AkEntity, a: AkVec3, b: AkVec3) -> Unit {
        entity.components = entity.components | U32(32);
        entity.bounds = AkEntityBounds(ak_geo_make_aabb(a,b), 15, wrapping_add(entity.bounds.revision,U64(1)));
    }

    fn ak_ecs_remove_component(world: &mut AkWorld, id: AkEntityId, mask: U32) -> Bool {
        if ak_ecs_row(&*world, id) == 0 { return false; }
        let entity: &mut AkEntity = &mut world.entities[cast<USize>(id.index) - 1];
        let removed: U32 = entity.components & mask;
        if removed == 0 { return false; }
        entity.components = entity.components & ~removed;
        if (removed & U32(4)) != 0 { entity.ortho_height = 0.0; entity.shot = zero<AkShot>(); }
        if (removed & U32(16)) != 0 || ((removed & U32(64)) != 0 && (entity.components & U32(16)) != 0) {
            entity.components = entity.components & ~U32(80);
            entity.mesh = zero<AkEntityMesh>();
            entity.sprite = zero<AkSprite>();
        }
        entity.transform.dirty = entity.transform.dirty | U32(30);
        entity.bounds.dirty = entity.bounds.dirty | U32(14);
        return true;
    }

    // Native behaviours can move meshes and lights without a legacy script slot.
    fn ak_ecs_has_behaviour(entity: &AkEntity) -> Bool {
        for i in 0..len(&entity.behaviours) {
            if entity.behaviours[i].enabled { return true; }
        }
        return false;
    }

    fn ak_ecs_driven(entity: &AkEntity) -> Bool {
        return entity.life.source.index != 0 || entity.script.kind != 0 || ak_ecs_has_behaviour(entity);
    }

    fn ak_ecs_position(entity: &AkEntity) -> AkWorldPosition {
        if (entity.components & U32(2)) != 0 && entity.position.authoritative { return entity.position.value; }
        let point: AkVec3 = entity.transform.value.position;
        return ak_world_make(cast<F64>(point.x), cast<F64>(point.y), cast<F64>(point.z), 1024.0);
    }
}
