module ak.script_api
import ak.geometry

native {
    record AkScriptOrigin repr(C) { file: Array<U8,160>; length: USize; line: U32; }
    fn ak_script_location(out: &mut AkScriptOrigin, path: Slice<U8>, line: U32) -> I32 {
        let mut start: USize = 0;
        if len(path) > 160 { start = len(path)-160; }
        out.length = len(path)-start; out.line = line;
        for i in 0..out.length { out.file[i] = path[start+i]; }
        return 1;
    }

    record AkScriptRef repr(C) { index: U32; generation: U32; }
    record AkMessage repr(C) {
        kind: U32; code: U32; channel: U32; source: AkScriptRef; peer: AkScriptRef;
        value: F64; point: AkVec3; normal: AkVec3; age: U32;
    }
    record AkScriptSignal repr(C) { code: U32; channel: U32; value: F64; target: AkScriptRef; }
    record AkScriptTimer repr(C) { delay: U64; period: U64; code: U32; value: F64; }
    record AkScriptOutput repr(C) {
        flags: U32; delta: AkVec3; velocity: AkVec3; spin: AkVec3; scale: AkVec3; force: AkVec3;
        signals: Array<AkScriptSignal,8>; count: U32; timers: Array<AkScriptTimer,4>; timer_mask: U32;
        trace: U32; sample: F64; fault: I32;
    }

    // Only fixed-layout values cross the dynamic module boundary. References expire on return.
    record AkScriptContext repr(C,version=1) {
        type_id: U64; phase: U32; hooks: U32; tick: U64; elapsed: F64; dt: F32; channel: U32;
        entity: AkScriptRef; target: AkScriptRef; cell_x: I64; cell_y: I64; cell_z: I64;
        position: AkVec3; rotation: AkVec3; scale: AkVec3; velocity: AkVec3; target_delta: AkVec3;
        direction: AkVec3; jump: U32; pressed: U64; held: U64; score: U64;
        params: Array<F64,8>; state: Array<F64,16>; event: AkMessage; output: AkScriptOutput;
    }

    // Borrowed for one hook. All coordinates are relative to owner in world axes.
    record AkObjectInfo repr(C) {
        valid: Bool; entity: AkScriptRef; parent: AkScriptRef; components: U32; orientation: AkQuat;
        position: AkVec3; rotation: AkVec3; scale: AkVec3; velocity: AkVec3;
        has_body: Bool; body_kind: U32; body_enabled: Bool; next: USize;
    }
    record AkBehaviourInfo repr(C) {
        valid: Bool; enabled: Bool; channel: U32; target: AkScriptRef; params: Array<F64,8>;
    }
    record AkQueryFilter repr(C) { layers: U32; triggers: Bool; exclude: AkScriptRef; }
    record AkQueryHit repr(C) {
        hit: Bool; entity: AkScriptRef; point: AkVec3; normal: AkVec3; distance: F32;
        layer: U32; trigger: Bool; collider: USize; next: USize;
    }
    record AkWorldRequest repr(C) {
        op: U32; owner: AkScriptRef; target: AkScriptRef; cursor: USize;
        name: Ptr<U8>; length: USize; filter: AkQueryFilter;
        origin: AkVec3; travel: AkVec3; radius: F32;
        required: U32; info: AkObjectInfo; result: AkQueryHit; behaviour: AkBehaviourInfo;
    }
    record AkScriptWorld repr(C,version=2) {
        owner: AkScriptRef; scene: OpaqueHandle;
        read: FnPtr<OpaqueHandle,Ptr<AkWorldRequest>,USize,I32>;
    }
    trust "ak.world.v2";
    extern "C" fn ak_world_read_v2(scene: OpaqueHandle, request: Ptr<AkWorldRequest>, size: USize) -> I32 from "ak.world.v2" guarantees(NoUnwind);

    fn ak_world_request(world: &AkScriptWorld, request: &mut AkWorldRequest) -> Bool {
        request.owner = world.owner;
        unsafe {
            return call_trusted(ak_world_read_v2,world.read,world.scene,as_raw(borrowed_ptr(request)),size_of<AkWorldRequest>()) == 1;
        }
    }

    fn ak_world_get(world: &AkScriptWorld, id: AkScriptRef) -> AkObjectInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 1; q.target = id;
        if !ak_world_request(world,&mut q) { return zero<AkObjectInfo>(); }
        return q.info;
    }

    // Start with cursor 0. Pass info.next to continue in scene order, including duplicate names.
    fn ak_world_find(world: &AkScriptWorld, name: Slice<U8>, cursor: USize) -> AkObjectInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        if len(name) == 0 { return q.info; }
        q.op = 2; q.length = len(name); q.cursor = cursor;
        unsafe { q.name = as_raw(borrowed_ptr(&name[0])); }
        if !ak_world_request(world,&mut q) { return zero<AkObjectInfo>(); }
        return q.info;
    }

    fn ak_world_child(world: &AkScriptWorld, parent: AkScriptRef, cursor: USize) -> AkObjectInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 3; q.target = parent; q.cursor = cursor;
        if !ak_world_request(world,&mut q) { return zero<AkObjectInfo>(); }
        return q.info;
    }

    // All required ECS bits must be present. An optional DLM class selects enabled instances.
    fn ak_world_match(world: &AkScriptWorld, required: U32, behaviour: Slice<U8>, cursor: USize) -> AkObjectInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 6; q.required = required; q.length = len(behaviour); q.cursor = cursor;
        if q.length != 0 { unsafe { q.name = as_raw(borrowed_ptr(&behaviour[0])); } }
        if !ak_world_request(world,&mut q) { return zero<AkObjectInfo>(); }
        return q.info;
    }

    fn ak_world_behaviour(world: &AkScriptWorld, id: AkScriptRef, name: Slice<U8>) -> AkBehaviourInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        if len(name) == 0 { return q.behaviour; }
        q.op = 7; q.target = id; q.length = len(name);
        unsafe { q.name = as_raw(borrowed_ptr(&name[0])); }
        if !ak_world_request(world,&mut q) { return zero<AkBehaviourInfo>(); }
        return q.behaviour;
    }

    fn ak_query_filter(world: &AkScriptWorld) -> AkQueryFilter {
        return AkQueryFilter(U32(0xffffffff),false,world.owner);
    }

    fn ak_query_shape(world: &AkScriptWorld, op: U32, origin: AkVec3, travel: AkVec3,
        radius: F32, filter: AkQueryFilter, cursor: USize) -> AkQueryHit {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = op; q.origin = origin; q.travel = travel; q.radius = radius; q.filter = filter; q.cursor = cursor;
        if !ak_world_request(world,&mut q) { return zero<AkQueryHit>(); }
        return q.result;
    }

    // Travel is the full displacement, not a unit direction.
    fn ak_raycast(world: &AkScriptWorld, origin: AkVec3, travel: AkVec3, filter: AkQueryFilter) -> AkQueryHit {
        return ak_query_shape(world,4,origin,travel,0.0,filter,0);
    }

    fn ak_sphere_cast(world: &AkScriptWorld, origin: AkVec3, travel: AkVec3, radius: F32, filter: AkQueryFilter) -> AkQueryHit {
        if radius <= 0.0 { return zero<AkQueryHit>(); }
        return ak_query_shape(world,4,origin,travel,radius,filter,0);
    }

    // Enumerate colliders without allocating a list. Stop on !hit and restart after a scene change.
    fn ak_overlap_sphere(world: &AkScriptWorld, center: AkVec3, radius: F32, filter: AkQueryFilter, cursor: USize) -> AkQueryHit {
        return ak_query_shape(world,5,center,zero<AkVec3>(),radius,filter,cursor);
    }


    record AkWeaponInfo repr(C) {
        valid: Bool; rounds: U32; reserve: U32; capacity: U32; mode: U32; held: Bool; cooldown: F32; reload: F32;
        shots: U64; impact: U32; material: U32; distance: F32; path: F32; spent: F32; remaining: F32;
    }
    record AkBarrierInfo repr(C) {
        valid: Bool; preset: U32; density: F32; sound: F32; strength: F32; modulus: F32; loss: F32;
        deformation: F32; dissipation: F32; thickness: F32; wear: F32;
    }

    fn ak_world_weapon(world: &AkScriptWorld, id: AkScriptRef) -> AkWeaponInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 13; q.target = id;
        if !ak_world_request(world,&mut q) { return zero<AkWeaponInfo>(); }
        return AkWeaponInfo(true,q.required,q.result.layer,q.info.components,q.info.body_kind,q.result.hit,q.origin.x,
            q.origin.y,cast<U64>(q.info.next),q.behaviour.channel,q.filter.layers,q.travel.x,q.travel.y,q.travel.z,q.radius);
    }

    fn ak_world_barrier(world: &AkScriptWorld, id: AkScriptRef, collider: USize) -> AkBarrierInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 14; q.target = id; q.cursor = collider;
        if !ak_world_request(world,&mut q) { return zero<AkBarrierInfo>(); }
        return AkBarrierInfo(true,q.required,q.origin.x,q.origin.y,q.origin.z,q.travel.x,q.travel.y,q.travel.z,
            q.info.position.x,q.info.position.y,q.info.position.z);
    }

    record AkFractureInfo repr(C) {
        enabled: Bool; style: U32; resolution: U32; strikes: U32; solids: USize; blocks: USize; peak_kelvin: F32;
    }

    fn ak_world_fracture(world: &AkScriptWorld, id: AkScriptRef, collider: USize) -> AkFractureInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 15; q.target = id; q.cursor = collider;
        if !ak_world_request(world,&mut q) { return zero<AkFractureInfo>(); }
        return AkFractureInfo(q.required != 0,q.required,q.result.layer,q.info.components,q.info.next,q.result.next,q.radius);
    }

    // The point returned by a world query is relative to this script's origin.
    fn ak_fracture_hit(c: &mut AkScriptContext, hit: AkQueryHit, joules: F32) -> Unit {
        if !hit.hit || hit.trigger { return; }
        if c.output.count > 4 || hit.collider > 4294967295 || !ak_geo_vec_finite(hit.point) || !ak_geo_vec_finite(hit.normal) ||
            !is_finite(joules) || joules <= 0.0 || joules > 1.0e9 { c.output.fault = -11; return; }
        let i: USize = cast<USize>(c.output.count);
        c.output.signals[i] = AkScriptSignal(cast<U32>(hit.collider),420,cast<F64>(joules),hit.entity);
        c.output.signals[i+1] = AkScriptSignal(bits(hit.normal.x),421,cast<F64>(hit.point.x),hit.entity);
        c.output.signals[i+2] = AkScriptSignal(bits(hit.normal.y),422,cast<F64>(hit.point.y),hit.entity);
        c.output.signals[i+3] = AkScriptSignal(bits(hit.normal.z),423,cast<F64>(hit.point.z),hit.entity);
        c.output.count = c.output.count+4;
    }

    // A zero aim follows local +Z. Other directions use world axes.
    fn ak_weapon_signal(c: &mut AkScriptContext, id: AkScriptRef, op: U32, aim: AkVec3, count: U32) -> Unit {
        if c.output.count >= 8 || op > 4 || count > 10000000 || !ak_geo_vec_finite(aim) ||
            ak_geo_length_squared(aim) > 1.0e18 || (op < 2 && c.output.count > 6) {
            c.output.fault = -11; return;
        }
        let i: USize = cast<USize>(c.output.count);
        if op < 2 {
            c.output.signals[i] = AkScriptSignal(bits(aim.y),410+op,cast<F64>(aim.x),id);
            c.output.signals[i+1] = AkScriptSignal(0,415,cast<F64>(aim.z),id);
            c.output.count = c.output.count+2;
        } else {
            c.output.signals[i] = AkScriptSignal(count,410+op,0.0,id);
            c.output.count = c.output.count+1;
        }
    }

    fn ak_fire(c: &mut AkScriptContext, id: AkScriptRef, aim: AkVec3) -> Unit { ak_weapon_signal(c,id,0,aim,0); }
    fn ak_trigger(c: &mut AkScriptContext, id: AkScriptRef, held: Bool, aim: AkVec3) -> Unit {
        if held { ak_weapon_signal(c,id,1,aim,0); } else { ak_weapon_signal(c,id,2,zero<AkVec3>(),0); }
    }
    fn ak_reload(c: &mut AkScriptContext, id: AkScriptRef) -> Unit { ak_weapon_signal(c,id,3,zero<AkVec3>(),0); }
    fn ak_supply_ammo(c: &mut AkScriptContext, id: AkScriptRef, count: U32) -> Unit {
        ak_weapon_signal(c,id,4,zero<AkVec3>(),count);
    }
    fn ak_weapon_event(e: AkMessage) -> Bool { return e.kind == 15; }


    record AkHealthInfo repr(C) {
        valid: Bool; current: F32; maximum: F32; armor: F32; max_armor: F32;
        resistance: Array<F32,4>; cooldown: F32; defeated: Bool;
        source: AkScriptRef; kind: U32; lost: F32; absorbed: F32; resisted: F32;
    }

    fn ak_world_health(world: &AkScriptWorld, id: AkScriptRef) -> AkHealthInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 12; q.target = id;
        if !ak_world_request(world,&mut q) { return zero<AkHealthInfo>(); }
        let resist: Array<F32,4> = array<Array<F32,4>>(q.info.position.x,q.info.position.y,q.info.position.z,q.info.scale.x);
        return AkHealthInfo(true,q.origin.x,q.origin.y,q.origin.z,q.radius,resist,q.result.distance,q.origin.x == 0.0,
            q.result.entity,q.required,q.travel.x,q.travel.y,q.travel.z);
    }

    // Damage types: 0 kinetic, 1 heat, 2 shock, 3 blast, 4 direct (ignores armor and resistance).
    fn ak_health_command(c: &mut AkScriptContext, target: AkScriptRef, amount: F32, kind: U32) -> Unit {
        if c.output.count >= 8 || kind > 7 || !is_finite(amount) || amount <= 0.0 || amount > 1.0e9 {
            c.output.fault = -11; return;
        }
        if target.index == 0 && target.generation == 0 { return; }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(0,370+kind,cast<F64>(amount),target);
        c.output.count = c.output.count+1;
    }

    fn ak_damage(c: &mut AkScriptContext, target: AkScriptRef, amount: F32, kind: U32) -> Unit {
        if kind > 4 { c.output.fault = -11; return; }
        ak_health_command(c,target,amount,kind);
    }
    fn ak_heal(c: &mut AkScriptContext, target: AkScriptRef, amount: F32) -> Unit {
        ak_health_command(c,target,amount,5);
    }
    fn ak_repair_armor(c: &mut AkScriptContext, target: AkScriptRef, amount: F32) -> Unit {
        ak_health_command(c,target,amount,6);
    }
    fn ak_revive(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_health_command(c,target,1.0,7);
    }

    // Center is relative to the owner, in metres along world axes.
    fn ak_radial_damage(c: &mut AkScriptContext, center: AkVec3, radius: F32, amount: F32,
        kind: U32, layers: U32, linear: Bool, include_self: Bool) -> Unit {
        if c.output.count > 5 || !ak_geo_vec_finite(center) || ak_geo_length_squared(center) > 1.0e18 ||
            !is_finite(radius) || radius <= 0.0 || radius > 1.0e9 || !is_finite(amount) ||
            amount <= 0.0 || amount > 1.0e9 || kind > 4 { c.output.fault = -11; return; }
        if layers == 0 { return; }
        let mut op: U32 = 380+kind;
        if linear { op = op+5; }
        if include_self { op = op+10; }
        let i: USize = cast<USize>(c.output.count);
        c.output.signals[i] = AkScriptSignal(bits(center.y),op,cast<F64>(center.x),zero<AkScriptRef>());
        c.output.signals[i+1] = AkScriptSignal(layers,400,cast<F64>(center.z),zero<AkScriptRef>());
        c.output.signals[i+2] = AkScriptSignal(bits(radius),401,cast<F64>(amount),zero<AkScriptRef>());
        c.output.count = c.output.count+3;
    }

    fn ak_health_received(e: AkMessage) -> Bool { return e.kind == 13; }
    fn ak_health_dealt(e: AkMessage) -> Bool { return e.kind == 14; }
    fn ak_armor_broken(e: AkMessage) -> Bool { return (e.kind == 13 || e.kind == 14) && e.code == 1; }
    fn ak_defeated(e: AkMessage) -> Bool { return (e.kind == 13 || e.kind == 14) && e.code == 2; }


    record AkBodyInfo repr(C) {
        valid: Bool; kind: U32; enabled: Bool; sleeping: Bool; driven: Bool; continuous: Bool;
        mass: F32; velocity: AkVec3; force: AkVec3;
    }
    record AkColliderInfo repr(C) {
        valid: Bool; index: USize; kind: U32; enabled: Bool; trigger: Bool; query_only: Bool;
        layer: U32; mask: U32; events: U32; center: AkVec3; extent: AkVec3; radius: F32; half_height: F32; next: USize;
    }
    record AkContactInfo repr(C) {
        valid: Bool; code: U32; peer: AkScriptRef; collider: USize; peer_collider: USize; layer: U32; peer_layer: U32;
        point: AkVec3; normal: AkVec3; separation: F32; closing_speed: F32; impulse: F32;
        trigger: Bool; swept: Bool; age: U32; next: USize;
    }

    // Extra operations use the existing v2 exchange buffer. No native pointer escapes a query.
    fn ak_world_body(world: &AkScriptWorld, id: AkScriptRef) -> AkBodyInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 9; q.target = id;
        if !ak_world_request(world,&mut q) { return zero<AkBodyInfo>(); }
        return AkBodyInfo(true,q.info.body_kind,q.info.body_enabled,q.info.valid,q.info.has_body,
            (q.required & U32(4)) != 0,q.radius,q.info.velocity,q.travel);
    }

    fn ak_world_collider(world: &AkScriptWorld, id: AkScriptRef, cursor: USize) -> AkColliderInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 11; q.target = id; q.cursor = cursor;
        if !ak_world_request(world,&mut q) { return zero<AkColliderInfo>(); }
        return AkColliderInfo(true,q.result.collider,q.info.body_kind,q.info.body_enabled,q.result.trigger,
            (q.required & U32(4)) != 0,q.result.layer,q.filter.layers,q.info.components,q.origin,q.travel,
            q.radius,q.result.distance,q.result.next);
    }

    // Current fixed-step notifications for this object, filtered by its own event mask.
    // Start at 0 and pass next until valid is false. Points are relative to the script owner.
    fn ak_world_contact(world: &AkScriptWorld, id: AkScriptRef, cursor: USize) -> AkContactInfo {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 10; q.target = id; q.cursor = cursor;
        if !ak_world_request(world,&mut q) { return zero<AkContactInfo>(); }
        return AkContactInfo(true,q.required,q.result.entity,q.info.next,q.result.collider,q.filter.layers,q.result.layer,
            q.result.point,q.result.normal,q.result.distance,q.origin.x,q.origin.y,q.result.trigger,q.info.body_enabled,
            q.info.components,q.result.next);
    }

    fn ak_contact_entered(e: AkMessage) -> Bool { return e.kind == 4 && (e.code == 0 || e.code == 3); }
    fn ak_contact_stayed(e: AkMessage) -> Bool { return e.kind == 4 && (e.code == 1 || e.code == 4); }
    fn ak_contact_exited(e: AkMessage) -> Bool { return e.kind == 4 && (e.code == 2 || e.code == 5); }
    fn ak_contact_trigger(e: AkMessage) -> Bool { return e.kind == 4 && e.code >= 3 && e.code <= 5; }
    fn ak_contact_impact(e: AkMessage) -> Bool { return e.kind == 4 && (e.code == 0 || e.code == 8); }

    fn ak_body_command(c: &mut AkScriptContext, target: AkScriptRef, mode: U32, value: AkVec3) -> Unit {
        if c.output.count > 6 || mode > 5 || !ak_geo_vec_finite(value) || ak_geo_length_squared(value) > 1.0e18 {
            c.output.fault = -11; return;
        }
        let i: USize = cast<USize>(c.output.count);
        c.output.signals[i] = AkScriptSignal(bits(value.y),360+mode,cast<F64>(value.x),target);
        c.output.signals[i+1] = AkScriptSignal(0,366,cast<F64>(value.z),target);
        c.output.count = c.output.count+2;
    }

    fn ak_add_force(c: &mut AkScriptContext, target: AkScriptRef, newtons: AkVec3) -> Unit {
        ak_body_command(c,target,0,newtons);
    }
    fn ak_accelerate(c: &mut AkScriptContext, target: AkScriptRef, acceleration: AkVec3) -> Unit {
        ak_body_command(c,target,1,acceleration);
    }
    fn ak_impulse(c: &mut AkScriptContext, target: AkScriptRef, momentum: AkVec3) -> Unit {
        ak_body_command(c,target,2,momentum);
    }
    fn ak_velocity_change(c: &mut AkScriptContext, target: AkScriptRef, delta: AkVec3) -> Unit {
        ak_body_command(c,target,3,delta);
    }

    // Center is in world axes relative to the caller. A negative strength attracts.
    fn ak_radial_impulse(c: &mut AkScriptContext, center: AkVec3, radius: F32, strength: F32,
        linear: Bool, layers: U32, exclude: AkScriptRef) -> Unit {
        if c.output.count > 5 || !is_finite(radius) || radius <= 0.0 || radius > 1.0e9 ||
            !is_finite(strength) || abs(strength) > 1.0e9 { c.output.fault = -11; return; }
        let mut mode: U32 = 4;
        if linear { mode = 5; }
        ak_body_command(c,exclude,mode,center);
        if c.output.fault != 0 { return; }
        let i: USize = cast<USize>(c.output.count);
        c.output.signals[i-1].code = layers;
        c.output.signals[i] = AkScriptSignal(bits(radius),367,cast<F64>(strength),exclude);
        c.output.count = c.output.count+1;
    }


    fn ak_world_active(world: &AkScriptWorld, id: AkScriptRef) -> Bool {
        let mut q: AkWorldRequest = zero<AkWorldRequest>();
        q.op = 8; q.target = id;
        return ak_world_request(world,&mut q);
    }

    // Structural changes commit after physics and callbacks. Event kind 12 echoes the
    // token. peer is the new handle on success, zero when the pool is full or missing.
    fn ak_spawn(c: &mut AkScriptContext, prototype: AkScriptRef, offset: AkVec3, token: U32) -> Unit {
        if c.output.count > 6 || !ak_geo_vec_finite(offset) { c.output.fault = -11; return; }
        let i: USize = cast<USize>(c.output.count);
        c.output.signals[i] = AkScriptSignal(token,350,cast<F64>(offset.x),prototype);
        c.output.signals[i+1] = AkScriptSignal(bits(offset.y),351,cast<F64>(offset.z),prototype);
        c.output.count = c.output.count+2;
    }

    fn ak_lifetime_command(c: &mut AkScriptContext, id: AkScriptRef, op: U32) -> Unit {
        if c.output.count >= 8 || op < 352 || op > 355 { c.output.fault = -11; return; }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(0,op,0.0,id);
        c.output.count = c.output.count+1;
    }

    fn ak_set_active(c: &mut AkScriptContext, id: AkScriptRef, active: Bool) -> Unit {
        if active { ak_lifetime_command(c,id,352); }
        else { ak_lifetime_command(c,id,353); }
    }

    fn ak_destroy(c: &mut AkScriptContext, id: AkScriptRef) -> Unit { ak_lifetime_command(c,id,354); }
    fn ak_release(c: &mut AkScriptContext, id: AkScriptRef) -> Unit { ak_lifetime_command(c,id,355); }

    fn ak_control_name(i: USize) -> Utf8 {
        let names: Array<Utf8,22> = array<Array<Utf8,22>>("Forward","Back","Left","Right","Descend","Ascend",
            "Look left","Look right","Look up","Look down","Jump","Interact","Sprint","Crouch","Primary","Secondary",
            "Inventory","Map","Action 1","Action 2","Quick save","Quick load");
        return names[i];
    }
    fn ak_control_id(i: USize) -> U32 {
        if i < 10 { return 17+cast<U32>(i); }
        return 30+cast<U32>(i-10);
    }
    fn ak_action_pressed(c: &AkScriptContext, id: U32) -> Bool {
        return id < 64 && (c.pressed & (U64(1) << cast<U64>(id))) != 0;
    }
    fn ak_action_held(c: &AkScriptContext, id: U32) -> Bool {
        return id < 64 && (c.held & (U64(1) << cast<U64>(id))) != 0;
    }

    fn ak_move(c: &mut AkScriptContext, offset: AkVec3) -> Unit {
        c.output.delta = ak_geo_add(c.output.delta,offset);
        c.output.flags = c.output.flags | U32(1);
    }
    fn ak_velocity(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.velocity = value;
        c.output.flags = c.output.flags | U32(2);
    }
    fn ak_rotate(c: &mut AkScriptContext, degrees: AkVec3) -> Unit {
        c.output.spin = ak_geo_add(c.output.spin,degrees);
        c.output.flags = c.output.flags | U32(4);
    }
    fn ak_scale(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.scale = value;
        c.output.flags = c.output.flags | U32(8);
    }
    fn ak_force(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.force = ak_geo_add(c.output.force,value);
        c.output.flags = c.output.flags | U32(16);
    }
    fn ak_send(c: &mut AkScriptContext, target: AkScriptRef, channel: U32, code: U32, value: F64) -> Unit {
        if c.output.count >= 8 || channel > 255 || !is_finite(value) { c.output.fault = -11; return; }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(code,channel,value,target);
        c.output.count = c.output.count+1;
    }
    fn ak_broadcast(c: &mut AkScriptContext, channel: U32, code: U32, value: F64) -> Unit {
        ak_send(c,zero<AkScriptRef>(),channel,code,value);
    }
    // Keep the v1 module ABI. Slots above the gameplay channel range carry widget and playback commands.
    fn ak_ui_write(c: &mut AkScriptContext, target: AkScriptRef, op: U32, data_: U32, value: F64) -> Unit {
        if c.output.count >= 8 || target.index == 0 || target.generation == 0 || !is_finite(value) {
            c.output.fault = -11; return;
        }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(data_,op,value,target);
        c.output.count = c.output.count+1;
    }

    fn ak_save_slot(c: &mut AkScriptContext, slot: U32) -> Unit { let id: AkScriptRef = c.entity; ak_ui_write(c,id,320,slot,0.0); }
    fn ak_load_slot(c: &mut AkScriptContext, slot: U32) -> Unit { let id: AkScriptRef = c.entity; ak_ui_write(c,id,321,slot,0.0); }

    // Split a case-folded logical path ID into two exact 32-bit words in the v1 signal.
    fn ak_level_key(path: Slice<U8>) -> U64 {
        let mut key: U64 = 14695981039346656037;
        for i in 0..len(path) {
            let mut b: U8 = path[i];
            if b >= 65 && b <= 90 { b = b+32; }
            if b == 92 { b = 47; }
            key = wrapping_mul(key ^ cast<U64>(b),U64(1099511628211));
        }
        return key;
    }
    fn ak_level_signal(c: &mut AkScriptContext, op: U32, path: Slice<U8>) -> Unit {
        if len(path) == 0 || len(path) > 1024 { c.output.fault = -11; return; }
        let key: U64 = ak_level_key(path);
        let id: AkScriptRef = c.entity;
        ak_ui_write(c,id,op,cast<U32>(key & U64(0xffffffff)),cast<F64>(key >> 32));
    }
    fn ak_load_level(c: &mut AkScriptContext, path: Slice<U8>) -> Unit { ak_level_signal(c,330,path); }
    fn ak_preload_level(c: &mut AkScriptContext, path: Slice<U8>) -> Unit { ak_level_signal(c,331,path); }
    fn ak_level_command(c: &mut AkScriptContext, op: U32) -> Unit {
        let id: AkScriptRef = c.entity; ak_ui_write(c,id,op,0,0.0);
    }
    fn ak_activate_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,332); }
    fn ak_cancel_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,333); }
    fn ak_restart_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,334); }
    fn ak_next_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,335); }
    fn ak_startup_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,336); }
    fn ak_pause_game(c: &mut AkScriptContext) -> Unit { ak_level_command(c,337); }
    fn ak_finish_game(c: &mut AkScriptContext, won: Bool) -> Unit {
        if won { ak_level_command(c,338); } else { ak_level_command(c,339); }
    }
    fn ak_quit_game(c: &mut AkScriptContext) -> Unit { ak_level_command(c,340); }
    fn ak_time_scale(c: &mut AkScriptContext, scale: F64) -> Unit {
        let id: AkScriptRef = c.entity; ak_ui_write(c,id,341,0,scale);
    }

    fn ak_vfx_play(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,310,0,0.0); }
    fn ak_vfx_stop(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,311,0,0.0); }
    fn ak_vfx_clear_trail(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,312,0,0.0); }

    fn ak_ai_set(c: &mut AkScriptContext, target: AkScriptRef, slot: U32, value: F64) -> Unit {
        ak_ui_write(c,target,300,slot,value);
    }
    fn ak_ai_enable(c: &mut AkScriptContext, target: AkScriptRef, enabled: Bool) -> Unit {
        let mut bit: U32 = 0; if enabled { bit = 1; }
        ak_ui_write(c,target,301,bit,0.0);
    }
    fn ak_ai_target(c: &mut AkScriptContext, agent: AkScriptRef, goal: AkScriptRef) -> Unit {
        ak_ui_write(c,agent,302,goal.index,cast<F64>(goal.generation));
    }

    fn ak_audio_play(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,280,0,0.0);
    }
    fn ak_audio_stop(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,281,0,0.0);
    }
    fn ak_audio_pause(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,282,0,0.0);
    }
    fn ak_audio_resume(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,283,0,0.0);
    }
    fn ak_audio_once(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,284,0,0.0);
    }
    fn ak_audio_gain(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,285,0,value);
    }
    fn ak_audio_pitch(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,286,0,value);
    }
    fn ak_timeline_play(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,287,0,0.0);
    }
    fn ak_timeline_pause(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,288,0,0.0);
    }
    fn ak_timeline_seek(c: &mut AkScriptContext, value: F64) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,289,0,value);
    }
    fn ak_timeline_stop(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,290,0,0.0);
    }
    fn ak_mixer_gain(c: &mut AkScriptContext, bus: U32, value: F64) -> Unit {
        let target: AkScriptRef = c.entity;
        if bus >= 6 { c.output.fault = -11; return; }
        ak_ui_write(c,target,291+bus,0,value);
    }

    fn ak_ui_set_value(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,256,0,value);
    }

    fn ak_ui_set_visible(c: &mut AkScriptContext, target: AkScriptRef, show: Bool) -> Unit {
        let mut bit: U32 = 0;
        if show { bit = 1; }
        ak_ui_write(c,target,257,bit,0.0);
    }

    fn ak_ui_set_enabled(c: &mut AkScriptContext, target: AkScriptRef, enabled: Bool) -> Unit {
        let mut bit: U32 = 0;
        if enabled { bit = 1; }
        ak_ui_write(c,target,258,bit,0.0);
    }

    fn ak_ui_set_number(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,259,0,value);
    }

    fn ak_ui_set_text(c: &mut AkScriptContext, target: AkScriptRef, text: Slice<U8>) -> Unit {
        if len(text) > 72 || cast<USize>(c.output.count)+(len(text)+8)/9 > 8 { c.output.fault = -11; return; }
        let mut at: USize = 0;
        while true {
            let mut n: USize = len(text)-at;
            if n > 9 { n = 9; }
            let mut head: U32 = 0; let mut tail: U64 = 0;
            for j in 0..n {
                if j < 4 { head = head | (cast<U32>(text[at+j]) << cast<U32>(j*8)); }
                else { tail = tail | (cast<U64>(text[at+j]) << cast<U64>((j-4)*8)); }
            }
            let mut op: U32 = 260+cast<U32>(n);
            if at != 0 { op = op+10; }
            ak_ui_write(c,target,op,head,cast<F64>(tail));
            at = at+n;
            if at == len(text) { break; }
        }
    }

    fn ak_timer(c: &mut AkScriptContext, slot: USize, ticks: U64, period: U64, code: U32, value: F64) -> Unit {
        if slot >= 4 || !is_finite(value) { c.output.fault = -12; return; }
        c.output.timers[slot] = AkScriptTimer(ticks,period,code,value);
        c.output.timer_mask = c.output.timer_mask | (U32(1) << cast<U32>(slot));
    }
    fn ak_trace(c: &mut AkScriptContext, tag: U32, value: F64) -> Unit {
        c.output.flags = c.output.flags | U32(32);
        c.output.trace = tag; c.output.sample = value;
    }
    fn ak_break(c: &mut AkScriptContext) -> Unit { c.output.flags = c.output.flags | U32(64); }
    fn ak_fail(c: &mut AkScriptContext, status: I32) -> Unit {
        c.output.fault = status;
        if status == 0 { c.output.fault = -1; }
    }
}
