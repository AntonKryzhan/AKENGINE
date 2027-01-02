module ak.physics
import ak.ecs
import ak.physics_collision

native {
    record AkPhysicsBody repr(C) {
        entity: AkEntityId;
        kind: U32;
        position: AkWorldPosition;
        rotation: AkQuat;
        velocity: AkVec3;
        force: AkVec3;
        mass: F32;
        inverse_mass: F32;
        damping: F32;
        gravity_scale: F32;
        friction: F32;
        restitution: F32;
        sleep_time: F32;
        flags: U32;
        sleeping: Bool;
        driven: Bool;
        dormant: Bool;
    }
    record AkPhysicsMaterial repr(C) {
        static_friction: F32; friction: F32; restitution: F32; rolling: F32;
        density: F32; hardness: F32; friction_combine: U32; restitution_combine: U32;
    }
    record AkPhysicsCollider repr(C) {
        body: USize;
        kind: U32;
        flags: U32;
        layer: U32;
        mask: U32;
        event_mask: U32;
        center: AkVec3;
        rotation: AkQuat;
        extent: AkVec3;
        radius: F32;
        half_height: F32;
        contact_offset: F32;
        rest_offset: F32;
        material: AkPhysicsMaterial; barrier: AkBarrier; fracture: AkBreakProfile; cut: USize;
    }
    record AkPhysicsDistance repr(C) {
        a: USize; b: USize; anchor_a: AkVec3; anchor_b: AkVec3;
        rest: F32; lower: F32; upper: F32; stiffness: F32; damping: F32;
    }
    record AkPhysicsConfig repr(C) {
        gravity: AkVec3; max_velocity: F32; correction_speed: F32; slop: F32;
        sleep_velocity: F32; sleep_delay: F32; ccd_speed: F32; iterations: USize;
    }
    record AkPhysicsProxy repr(C) { low: AkWorldPosition; high: AkWorldPosition; collider: USize; }
    record AkPhysicsHit repr(C) {
        entity: AkEntityId; collider: USize; time: F32; point: AkWorldPosition; normal: AkVec3; hit: Bool;
    }
    record AkPhysicsCapsuleSweep repr(C) { value: AkPhysicsHit; separation: F32; }
    record AkPhysicsContact repr(C) {
        key: U64;
        manifold: AkPhysicsManifold;
        point: AkWorldPosition;
        target_speed: F32;
        rest: F32;
        friction: F32;
        static_friction: F32;
        normal_impulse: F32;
        tangent_impulse: AkVec3;
        trigger: Bool;
        touching: Bool;
    }
    record AkPhysicsCached repr(C) {
        key: U64; point: AkWorldPosition; normal: AkVec3; separation: F32;
        age: U32; trigger: Bool; touching: Bool; normal_impulse: F32; tangent_impulse: AkVec3;
    }
    record AkPhysicsEvent repr(C) {
        kind: U32;
        a: AkEntityId;
        b: AkEntityId;
        collider_a: USize;
        collider_b: USize;
        point: AkWorldPosition;
        normal: AkVec3;
        separation: F32;
        age: U32;
    }
    record AkPhysicsMeasure repr(C) { speed: F32; impulse: F32; swept: Bool; }
    record AkPhysicsImpact repr(C) {
        key: U64; point: AkWorldPosition; normal: AkVec3; speed: F32; impulse: F32;
    }
    record AkPhysicsStats repr(C) {
        tick: U64; dynamic_bodies: USize; pairs: USize; contacts: USize; points: USize;
        sleeping: USize; sweeps: USize; impacts: USize;
    }
    record AkPhysicsWorld repr(C) {
        cuts: Buffer<AkCutVolume>;
        config: AkPhysicsConfig;
        bodies: Buffer<AkPhysicsBody>;
        entity_to_body: Buffer<USize>;
        colliders: Buffer<AkPhysicsCollider>;
        constraints: Buffer<AkPhysicsDistance>;
        proxies: Buffer<AkPhysicsProxy>;
        pairs: Buffer<U64>;
        contacts: Buffer<AkPhysicsContact>;
        cache: Buffer<AkPhysicsCached>;
        next_cache: Buffer<AkPhysicsCached>;
        supported: Buffer<Bool>;
        events: Buffer<AkPhysicsEvent>;
        stats: AkPhysicsStats;
        measures: Buffer<AkPhysicsMeasure>; event_measures: Buffer<AkPhysicsMeasure>;
        swept_hits: Buffer<AkPhysicsImpact>;
        query: AkQueryIndex;
    }

    fn ak_physics_default() -> AkPhysicsWorld {
        let mut world: AkPhysicsWorld = zero<AkPhysicsWorld>();
        world.config = AkPhysicsConfig(AkVec3(0.0,-9.80665,0.0),250.0,60.0,0.001,0.03,0.5,10.0,4);
        return move world;
    }

    fn ak_physics_body_slot(world: &AkPhysicsWorld, entity: AkEntityId) -> USize {
        let index: USize = cast<USize>(entity.index);
        if index < len(&world.entity_to_body) {
            let slot: USize = world.entity_to_body[index];
            if slot != 0 && world.bodies[slot - 1].entity.generation == entity.generation { return slot - 1; }
        }
        return len(&world.bodies);
    }

    fn ak_physics_add_body(world: &mut AkPhysicsWorld, body: AkPhysicsBody) -> Bool {
        if body.entity.index == 0 || body.entity.generation == 0 || body.kind > 2 || body.flags > 7 ||
            ak_physics_body_slot(&*world,body.entity) != len(&world.bodies) || !ak_world_is_finite(body.position) ||
            !ak_transform_quat_finite(body.rotation) || !ak_geo_vec_finite(body.velocity) || !ak_geo_vec_finite(body.force) ||
            (body.kind == 1 && !is_finite(ak_geo_length_squared(body.velocity))) ||
            !is_finite(body.mass) || body.mass < 0.0 || (body.kind == 2 && body.mass <= 0.0) ||
            !is_finite(body.damping) || body.damping < 0.0 || !is_finite(body.gravity_scale) ||
            !is_finite(body.friction) || body.friction < 0.0 || body.friction > 4.0 ||
            !is_finite(body.restitution) || body.restitution < 0.0 || body.restitution > 1.0 ||
            !is_finite(body.sleep_time) || body.sleep_time < 0.0 ||
            (body.sleeping && (body.kind != 2 || (body.flags & U32(2)) == 0)) { return false; }
        let index: USize = cast<USize>(body.entity.index);
        if index >= len(&world.entity_to_body) { resize(&mut world.entity_to_body,index + 1); }
        if world.entity_to_body[index] != 0 { return false; }
        let mut entry: AkPhysicsBody = body;
        entry.inverse_mass = 0.0;
        if entry.kind == 2 { entry.inverse_mass = 1.0/ak_pc_max(0.000001,entry.mass); }
        entry.rotation = ak_physics_unit_rotation(entry.rotation);
        entry.driven = false;
        world.entity_to_body[index] = len(&world.bodies) + 1;
        world.query.active = false;
        push(&mut world.bodies,entry);
        return true;
    }

    fn ak_physics_add_collider(world: &mut AkPhysicsWorld, collider: AkPhysicsCollider) -> Bool {
        let m: AkPhysicsMaterial = collider.material;
        if collider.body >= len(&world.bodies) || len(&world.colliders) == 4294967295 ||
            collider.kind > 4 || collider.flags > 7 || !ak_geo_vec_finite(collider.center) ||
            !ak_transform_quat_finite(collider.rotation) || !ak_geo_vec_finite(collider.extent) ||
            !is_finite(ak_geo_length_squared(collider.center)) || !is_finite(ak_geo_length_squared(collider.extent)) ||
            collider.extent.x < 0.0 || collider.extent.y < 0.0 || collider.extent.z < 0.0 ||
            !is_finite(collider.radius*collider.radius) || collider.radius < 0.0 ||
            !is_finite(collider.half_height*collider.half_height) || collider.half_height < 0.0 ||
            !is_finite(collider.contact_offset*collider.contact_offset) || collider.contact_offset < 0.0 ||
            !is_finite(collider.rest_offset) || collider.rest_offset < 0.0 || collider.rest_offset > collider.contact_offset ||
            !is_finite(m.static_friction) || m.static_friction < 0.0 || m.static_friction > 8.0 ||
            !is_finite(m.friction) || m.friction < 0.0 || m.friction > 8.0 ||
            !is_finite(m.restitution) || m.restitution < 0.0 || m.restitution > 1.0 ||
            !is_finite(m.rolling) || m.rolling < 0.0 || m.rolling > 8.0 ||
            !is_finite(m.density) || m.density < 0.0 || m.density > 100000.0 ||
            !is_finite(m.hardness) || m.hardness < 0.0 || m.hardness > 1000.0 ||
            m.friction_combine > 3 || m.restitution_combine > 3 ||
            (collider.barrier.preset != 0 && (m.density <= 0.0 || !ak_barrier_valid(collider.barrier))) { return false; }
        world.query.active = false;
        push(&mut world.colliders,collider);
        return true;
    }

    fn ak_physics_add_distance(world: &mut AkPhysicsWorld, c: AkPhysicsDistance) -> Bool {
        let size: USize = len(&world.bodies);
        if c.a >= size || c.b >= size || c.a == c.b || !ak_geo_vec_finite(c.anchor_a) || !ak_geo_vec_finite(c.anchor_b) ||
            !is_finite(c.rest) || c.rest < 0.0 || !is_finite(c.lower) || c.lower < 0.0 ||
            !is_finite(c.upper) || c.upper < c.lower || !is_finite(c.stiffness) || c.stiffness < 0.0 || c.stiffness > 1.0 ||
            !is_finite(c.damping) || c.damping < 0.0 || c.damping > 1.0 { return false; }
        push(&mut world.constraints,c);
        return true;
    }

    fn ak_physics_enabled(body: AkPhysicsBody) -> Bool { return (body.flags & U32(1)) != 0; }
    fn ak_physics_running(body: AkPhysicsBody) -> Bool { return !body.dormant && ak_physics_enabled(body); }

    // A driven rigid proxy is advanced by the external solver. Keep it queryable
    // for the character, ray casts and damage, with zero CPU contact weight.
    fn ak_physics_proxy(b: AkPhysicsBody) -> Bool {
        return b.kind == 2 && b.driven && b.inverse_mass == 0.0 && b.mass > 0.0 && ak_physics_enabled(b);
    }

    fn ak_physics_fracturable(b: AkPhysicsBody) -> Bool {
        return b.kind == 0 || (b.kind == 2 && (!b.driven || ak_physics_proxy(b)));
    }

    fn ak_physics_dynamic(body: AkPhysicsBody) -> Bool {
        return ak_physics_enabled(body) && body.kind == 2 && body.inverse_mass > 0.0;
    }

    fn ak_physics_inverse(body: AkPhysicsBody) -> F32 {
        if ak_physics_dynamic(body) && !body.sleeping { return body.inverse_mass; }
        return 0.0;
    }

    fn ak_physics_collision_enabled(c: AkPhysicsCollider) -> Bool { return (c.flags & U32(5)) == U32(1); }

    fn ak_physics_filter(a: AkPhysicsCollider, b: AkPhysicsCollider) -> Bool {
        return (a.layer & b.mask) != 0 && (b.layer & a.mask) != 0;
    }

    fn ak_physics_unit_rotation(value: AkQuat) -> AkQuat {
        let x: F64 = cast<F64>(value.x);
        let y: F64 = cast<F64>(value.y);
        let z: F64 = cast<F64>(value.z);
        let w: F64 = cast<F64>(value.w);
        let squared: F64 = x*x + y*y + z*z + w*w;
        if squared <= 0.000000000001 { return ak_geo_quat_identity(); }
        let factor: F64 = 1.0/sqrt(squared);
        return AkQuat(cast<F32>(x*factor),cast<F32>(y*factor),cast<F32>(z*factor),cast<F32>(w*factor));
    }

    fn ak_physics_collider_rotation(b: AkPhysicsBody, c: AkPhysicsCollider) -> AkQuat {
        return ak_geo_quat_multiply(b.rotation,ak_physics_unit_rotation(c.rotation));
    }

    fn ak_physics_shape(b: AkPhysicsBody, c: AkPhysicsCollider, offset: AkVec3) -> AkPhysicsShape {
        let center: AkVec3 = ak_geo_add(offset,ak_geo_rotate(b.rotation,c.center));
        let rotation: AkQuat = ak_physics_collider_rotation(b,c);
        let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
        shape.kind = c.kind;
        if c.kind == 0 || c.kind == 3 {
            let mut up: AkVec3 = zero<AkVec3>();
            if c.kind == 3 { up = ak_geo_rotate(rotation,AkVec3(0.0,c.half_height,0.0)); }
            shape.a = ak_geo_subtract(center,up);
            shape.b = ak_geo_add(center,up);
            shape.radius = c.radius;
        } else {
            let x: AkVec3 = AkVec3(1.0,0.0,0.0);
            let y: AkVec3 = AkVec3(0.0,1.0,0.0);
            let z: AkVec3 = AkVec3(0.0,0.0,1.0);
            shape.box_ = AkPhysicsBox(center,x,y,z,c.extent);
            if c.kind == 1 {
                shape.box_.x = ak_geo_rotate(rotation,x);
                shape.box_.y = ak_geo_rotate(rotation,y);
                shape.box_.z = ak_geo_rotate(rotation,z);
            }
        }
        return shape;
    }

    fn ak_physics_axis_before(cell_a: I64, local_a: F64, cell_b: I64, local_b: F64) -> Bool {
        return cell_a < cell_b || (cell_a == cell_b && local_a < local_b);
    }

    // Threaded, depth-first BVH. The next sibling is reached by jumping to
    // stop, so workers need neither a traversal stack nor shared scratch.
    record AkQueryNode repr(C) {
        box_: AkPhysicsProxy; stop: USize; parent: USize; changed: U64;
    }
    record AkQueryTree repr(C) {
        leaves: Buffer<AkPhysicsProxy>; order: Buffer<USize>; slots: Buffer<USize>;
        nodes: Buffer<AkQueryNode>; serial: U64; builds: U64; refits: U64; edits: USize; unsafe_bounds: USize;
    }
    record AkQueryStamp repr(C) {
        position: AkWorldPosition; rotation: AkQuat; local: AkQuat; center: AkVec3; half: AkVec3;
        radius: F32; height: F32; id: AkEntityId; body: USize; kind: U32; shape: U32; flags: U32;
        enabled: Bool; cut: USize; fragmented: Bool;
    }
    record AkQueryFragments repr(C) { parts: Buffer<AkCutBlock>; }
    record AkQueryIndex repr(C) {
        fragments: Buffer<AkQueryFragments>;
        tree: AkQueryTree; stamps: Buffer<AkQueryStamp>; heads: Buffer<USize>; links: Buffer<USize>;
        active: Bool;
    }
    record AkQueryList repr(C) {
        inline_: Array<USize,32>; spill: Buffer<U64>; count: USize; linear: Bool; first: USize;
    }

    fn ak_query_equal(a: AkWorldPosition, b: AkWorldPosition) -> Bool {
        return ak_world_cells_equal(a.cell,b.cell) && a.x == b.x && a.y == b.y && a.z == b.z;
    }
    fn ak_query_vec(a: AkVec3, b: AkVec3) -> Bool {
        return a.x == b.x && a.y == b.y && a.z == b.z;
    }
    fn ak_query_quat(a: AkQuat, b: AkQuat) -> Bool {
        return a.x == b.x && a.y == b.y && a.z == b.z && a.w == b.w;
    }

    fn ak_query_canonical(p: AkWorldPosition) -> Bool {
        return p.x >= -512.0 && p.x < 512.0 && p.y >= -512.0 && p.y < 512.0 && p.z >= -512.0 && p.z < 512.0;
    }
    fn ak_query_safe(p: AkPhysicsProxy) -> Bool {
        return ak_query_canonical(p.low) && ak_query_canonical(p.high);
    }
    fn ak_query_join(a: AkPhysicsProxy, b: AkPhysicsProxy) -> AkPhysicsProxy {
        let mut lo: AkWorldPosition = a.low;
        let mut hi: AkWorldPosition = a.high;
        if ak_physics_axis_before(b.low.cell.x,b.low.x,lo.cell.x,lo.x) { lo.cell.x = b.low.cell.x; lo.x = b.low.x; }
        if ak_physics_axis_before(b.low.cell.y,b.low.y,lo.cell.y,lo.y) { lo.cell.y = b.low.cell.y; lo.y = b.low.y; }
        if ak_physics_axis_before(b.low.cell.z,b.low.z,lo.cell.z,lo.z) { lo.cell.z = b.low.cell.z; lo.z = b.low.z; }
        if ak_physics_axis_before(hi.cell.x,hi.x,b.high.cell.x,b.high.x) { hi.cell.x = b.high.cell.x; hi.x = b.high.x; }
        if ak_physics_axis_before(hi.cell.y,hi.y,b.high.cell.y,b.high.y) { hi.cell.y = b.high.cell.y; hi.y = b.high.y; }
        if ak_physics_axis_before(hi.cell.z,hi.z,b.high.cell.z,b.high.z) { hi.cell.z = b.high.cell.z; hi.z = b.high.z; }
        return AkPhysicsProxy(lo,hi,0);
    }
    fn ak_query_intersects(a: &AkPhysicsProxy, b: &AkPhysicsProxy) -> Bool {
        return !ak_physics_axis_before(a.high.cell.x,a.high.x,b.low.cell.x,b.low.x) &&
            !ak_physics_axis_before(b.high.cell.x,b.high.x,a.low.cell.x,a.low.x) &&
            !ak_physics_axis_before(a.high.cell.z,a.high.z,b.low.cell.z,b.low.z) &&
            !ak_physics_axis_before(b.high.cell.z,b.high.z,a.low.cell.z,a.low.z) &&
            !ak_physics_axis_before(a.high.cell.y,a.high.y,b.low.cell.y,b.low.y) &&
            !ak_physics_axis_before(b.high.cell.y,b.high.y,a.low.cell.y,a.low.y);
    }

    // Use cell comparisons for rejection. Only the partition heuristic uses
    // floating-point distances, measured relative to the current node.
    fn ak_query_partition(t: &mut AkQueryTree, start: USize, end: USize, box_: AkPhysicsProxy) -> USize {
        let span: AkWorldDelta = ak_world_delta(box_.high,box_.low,1024.0);
        let mut axis: USize = 0;
        let mut width: F64 = span.x;
        if span.z > width { axis = 2; width = span.z; }
        if span.y > width { axis = 1; width = span.y; }
        let mut split: USize = start;
        for i in start..end {
            let id: USize = t.order[i];
            let item: &AkPhysicsProxy = &t.leaves[id];
            let a: AkWorldDelta = ak_world_delta(item.low,box_.low,1024.0);
            let b: AkWorldDelta = ak_world_delta(item.high,box_.low,1024.0);
            let mut middle: F64 = a.x+b.x;
            if axis == 1 { middle = a.y+b.y; }
            if axis == 2 { middle = a.z+b.z; }
            if middle < width {
                t.order[i] = t.order[split]; t.order[split] = id; split = split+1;
            }
        }
        // Coincident centroids and outliers must still have bounded depth.
        let minimum: USize = 1+(end-start-1)/8;
        if split-start < minimum || end-split < minimum { return start+(end-start)/2; }
        return split;
    }

    fn ak_query_build(t: &mut AkQueryTree) -> Unit {
        let count: USize = len(&t.leaves);
        t.builds = wrapping_add(t.builds,U64(1));
        t.serial = wrapping_add(t.serial,U64(1));
        t.edits = 0; t.unsafe_bounds = 0;
        resize(&mut t.nodes,0);
        if count < 16 { return; }
        resize(&mut t.slots,count); resize(&mut t.order,count);
        for i in 0..count {
            t.order[i] = i;
            if !ak_query_safe(t.leaves[i]) { t.unsafe_bounds = t.unsafe_bounds+1; }
        }
        // Every full binary subtree of k leaves occupies exactly 2*k-1
        // nodes. While building, collider holds the first partition index.
        let total: USize = 2*count-1;
        resize(&mut t.nodes,total);
        t.nodes[0].box_.collider = 0; t.nodes[0].stop = total; t.nodes[0].parent = 0;
        for i in 0..total {
            let first: USize = t.nodes[i].box_.collider;
            let end: USize = first+(t.nodes[i].stop-i+1)/2;
            let id: USize = t.order[first];
            t.nodes[i].changed = t.serial;
            let mut box_: AkPhysicsProxy = t.leaves[id];
            if end == first+1 {
                t.slots[id] = i; t.nodes[i].box_ = box_; continue;
            }
            for j in first+1..end { box_ = ak_query_join(box_,t.leaves[t.order[j]]); }
            let split: USize = ak_query_partition(t,first,end,box_);
            let right: USize = i+2*(split-first);
            t.nodes[i].box_ = box_;
            t.nodes[i+1].box_.collider = first; t.nodes[i+1].stop = right; t.nodes[i+1].parent = i;
            t.nodes[right].box_.collider = split; t.nodes[right].stop = t.nodes[i].stop; t.nodes[right].parent = i;
        }
    }

    fn ak_query_refit(t: &mut AkQueryTree, id: USize, value: AkPhysicsProxy) -> Unit {
        t.serial = wrapping_add(t.serial,U64(1));
        t.refits = wrapping_add(t.refits,U64(1));
        if len(&t.nodes) == 0 { t.leaves[id] = value; return; }
        if !ak_query_safe(t.leaves[id]) { t.unsafe_bounds = t.unsafe_bounds-1; }
        if !ak_query_safe(value) { t.unsafe_bounds = t.unsafe_bounds+1; }
        t.leaves[id] = value;
        let mut at: USize = t.slots[id];
        t.nodes[at].box_ = value; t.nodes[at].changed = t.serial;
        while at != 0 {
            at = t.nodes[at].parent;
            let right: USize = t.nodes[at+1].stop;
            t.nodes[at].box_ = ak_query_join(t.nodes[at+1].box_,t.nodes[right].box_);
            t.nodes[at].changed = t.serial;
        }
        t.edits = t.edits+1;
    }

    fn ak_query_stamp(b: &AkPhysicsBody, c: &AkPhysicsCollider, cuts: &Buffer<AkCutVolume>) -> AkQueryStamp {
        let mut s: AkQueryStamp = AkQueryStamp(b.position,b.rotation,c.rotation,c.center,c.extent,c.radius,c.half_height,
            b.entity,c.body,b.kind,c.kind,c.flags,ak_physics_enabled(*b),c.cut,false);
        if c.cut != 0 && c.cut <= len(cuts) {
            let cut: &AkCutVolume = &cuts[c.cut-1];
            s.fragmented = cut.remaining != cut.initial;
        }
        return s;
    }

    fn ak_query_same(a: &AkQueryStamp, b: &AkQueryStamp) -> Bool {
        return a.body == b.body && a.shape == b.shape && a.kind == b.kind && a.flags == b.flags && a.enabled == b.enabled &&
            a.id.index == b.id.index && a.id.generation == b.id.generation && ak_query_equal(a.position,b.position) &&
            ak_query_quat(a.rotation,b.rotation) && ak_query_quat(a.local,b.local) && ak_query_vec(a.center,b.center) &&
            ak_query_vec(a.half,b.half) && a.radius == b.radius && a.height == b.height &&
            a.cut == b.cut && a.fragmented == b.fragmented;
    }

    // Equal counts of surviving blocks can describe different holes.
    fn ak_query_fragments(q: &mut AkQueryIndex, cuts: &Buffer<AkCutVolume>, s: AkQueryStamp) -> Bool {
        if !s.fragmented { return false; }
        if len(&q.fragments) < len(cuts) { resize(&mut q.fragments,len(cuts)); }
        let blocks: &Buffer<AkCutBlock> = &cuts[s.cut-1].blocks;
        let parts: &mut Buffer<AkCutBlock> = &mut q.fragments[s.cut-1].parts;
        let mut changed: Bool = len(parts) != len(blocks);
        if changed { resize(parts,len(blocks)); }
        for j in 0..len(blocks) {
            if !changed && ak_query_vec(parts[j].center,blocks[j].center) && ak_query_vec(parts[j].half,blocks[j].half) { continue; }
            changed = true;
            parts[j] = blocks[j];
        }
        return changed;
    }

    fn ak_query_box(origin: AkWorldPosition, box_: AkAabb, index: USize) -> AkPhysicsProxy {
        // Preserve the linear cast's cell-relative rounding for noncanonical inputs.
        if !ak_query_canonical(origin) { return AkPhysicsProxy(origin,origin,index); }
        let scale: AkVec3 = AkVec3(ak_pc_max(abs(box_.minimum.x),abs(box_.maximum.x)),
            ak_pc_max(abs(box_.minimum.y),abs(box_.maximum.y)),ak_pc_max(abs(box_.minimum.z),abs(box_.maximum.z)));
        let pad: AkVec3 = ak_geo_add(AkVec3(0.0001,0.0001,0.0001),ak_geo_scale(scale,0.000002));
        return AkPhysicsProxy(ak_world_add_offset(origin,ak_geo_subtract(box_.minimum,pad),1024.0),
            ak_world_add_offset(origin,ak_geo_add(box_.maximum,pad),1024.0),index);
    }

    fn ak_query_leaf(b: AkPhysicsBody, c: AkPhysicsCollider, i: USize) -> AkPhysicsProxy {
        return ak_query_box(b.position,ak_pc_bounds(ak_physics_shape(b,c,zero<AkVec3>())),i);
    }

    fn ak_query_relink(q: &mut AkQueryIndex, bodies: USize) -> Unit {
        resize(&mut q.heads,bodies); resize(&mut q.links,len(&q.stamps));
        for i in 0..bodies { q.heads[i] = 0; }
        for j in 0..len(&q.stamps) {
            let i: USize = len(&q.stamps)-1-j;
            let slot: USize = q.stamps[i].body;
            q.links[i] = q.heads[slot]; q.heads[slot] = i+1;
        }
    }

    // Read scopes publish an immutable snapshot. Refresh the exact pose and
    // geometry on entry, including changes made outside the game setters.
    fn ak_query_begin(w: &mut AkPhysicsWorld) -> Unit {
        let q: &mut AkQueryIndex = &mut w.query;
        let n: USize = len(&w.colliders);
        let size: USize = len(&w.bodies);
        let rebuild: Bool = len(&q.stamps) != n || q.tree.builds == 0;
        let mut remap: Bool = rebuild || len(&q.heads) != size;
        if rebuild { resize(&mut q.stamps,n); resize(&mut q.tree.leaves,n); }
        for i in 0..n {
            let c: &AkPhysicsCollider = &w.colliders[i];
            let b: &AkPhysicsBody = &w.bodies[c.body];
            let s: AkQueryStamp = ak_query_stamp(b,c,&w.cuts);
            let changed: Bool = s.fragmented && ak_query_fragments(q,&w.cuts,s);
            if !rebuild && !changed && ak_query_same(&q.stamps[i],&s) { continue; }
            if !rebuild && q.stamps[i].body != c.body { remap = true; }
            q.stamps[i] = s;
            let leaf: AkPhysicsProxy = ak_query_leaf(*b,*c,i);
            if rebuild { q.tree.leaves[i] = leaf; }
            else { ak_query_refit(&mut q.tree,i,leaf); }
        }
        if remap { ak_query_relink(q,size); }
        if rebuild || (n >= 16 && q.tree.edits >= n*8) { ak_query_build(&mut q.tree); }
        q.active = true;
    }

    fn ak_query_end(w: &mut AkPhysicsWorld) -> Unit { w.query.active = false; }

    fn ak_query_body(w: &mut AkPhysicsWorld, slot: USize) -> Unit {
        let q: &mut AkQueryIndex = &mut w.query;
        if !q.active || slot >= len(&q.heads) { return; }
        let b: &AkPhysicsBody = &w.bodies[slot];
        let mut at: USize = q.heads[slot];
        while at != 0 {
            let i: USize = at-1;
            at = q.links[i];
            let c: &AkPhysicsCollider = &w.colliders[i];
            let s: AkQueryStamp = ak_query_stamp(b,c,&w.cuts);
            let changed: Bool = s.fragmented && ak_query_fragments(q,&w.cuts,s);
            if !changed && ak_query_same(&q.stamps[i],&s) { continue; }
            q.stamps[i] = s;
            ak_query_refit(&mut q.tree,i,ak_query_leaf(*b,*c,i));
        }
    }

    fn ak_query_range(origin: AkWorldPosition, start: AkVec3, travel: AkVec3, radius: F32) -> AkPhysicsProxy {
        let end: AkVec3 = ak_geo_add(start,travel);
        let r: AkVec3 = AkVec3(radius,radius,radius);
        return ak_query_box(origin,AkAabb(ak_geo_subtract(ak_geo_min(start,end),r),ak_geo_add(ak_geo_max(start,end),r)),0);
    }

    // Closest-hit ties, capsule penetration and overlap cursors are defined
    // by source order. Keep short lists on the stack and sort dense spills
    // with the existing deterministic physics sorter, without truncation.
    fn ak_query_gather(t: &AkQueryTree, region: AkPhysicsProxy, active: Bool, total: USize, first: USize, overlap: Bool,
        list: &mut AkQueryList) -> Unit {
        list.first = first;
        if !active || len(&t.nodes) == 0 || t.unsafe_bounds != 0 || !ak_query_safe(region) {
            list.linear = true; list.count = saturating_sub(total,first); return;
        }
        let mut i: USize = 0;
        let mut hits: USize = 0;
        while i < len(&t.nodes) {
            let node: &AkQueryNode = &t.nodes[i];
            if !ak_query_intersects(&node.box_,&region) { i = node.stop; continue; }
            i = i+1;
            if i != node.stop { continue; }
            // An overlap returns one result per call. Count even the leaves
            // before the cursor to avoid repeatedly sorting a dense region.
            if overlap {
                hits = hits+1;
                if hits > 8 { list.linear = true; list.count = saturating_sub(total,first); return; }
            }
            if node.box_.collider < first { continue; }
            let id: USize = node.box_.collider;
            if list.count < 32 {
                let mut k: USize = list.count;
                while k > 0 && list.inline_[k-1] > id { list.inline_[k] = list.inline_[k-1]; k = k-1; }
                list.inline_[k] = id;
            } else {
                if list.count == 32 {
                    for j in 0..32 { push(&mut list.spill,cast<U64>(list.inline_[j])); }
                }
                push(&mut list.spill,cast<U64>(id));
            }
            list.count = list.count+1;
        }
        if list.count > 32 { ak_physics_pair_sort(&mut list.spill); }
    }
    fn ak_query_id(list: &AkQueryList, at: USize) -> USize {
        if list.linear { return list.first+at; }
        if list.count <= 32 { return list.inline_[at]; }
        return cast<USize>(list.spill[at]);
    }

    // The last winner must still exist at its sampled pose. For every
    // other leaf only newly intersecting or changed candidates can turn a
    // previous clear ray into a blocked one or supersede the winner.
    fn ak_query_unchanged(t: &AkQueryTree, region: AkPhysicsProxy, version: U64, winner: USize,
        stamps: &Buffer<AkQueryStamp>, exclude: AkEntityId, physical: Bool) -> Bool {
        if version == t.serial { return true; }
        if version > t.serial || len(&t.nodes) == 0 || t.unsafe_bounds != 0 || !ak_query_safe(region) { return false; }
        if winner != 0 && (winner > len(&t.slots) || t.nodes[t.slots[winner-1]].changed > version) { return false; }
        let mut i: USize = 0;
        while i < len(&t.nodes) {
            let node: &AkQueryNode = &t.nodes[i];
            if node.changed <= version || !ak_query_intersects(&node.box_,&region) { i = node.stop; continue; }
            i = i+1;
            if i != node.stop { continue; }
            if !physical { return false; }
            let s: &AkQueryStamp = &stamps[node.box_.collider];
            if s.enabled && (s.flags & U32(3)) == 1 &&
                (s.id.index != exclude.index || s.id.generation != exclude.generation) { return false; }
        }
        return true;
    }

    fn ak_physics_proxy_before(a: AkPhysicsProxy, b: AkPhysicsProxy) -> Bool {
        if a.low.cell.x != b.low.cell.x || a.low.x != b.low.x {
            return ak_physics_axis_before(a.low.cell.x,a.low.x,b.low.cell.x,b.low.x);
        }
        return a.collider < b.collider;
    }

    fn ak_physics_proxy_sift(proxies: &mut Buffer<AkPhysicsProxy>, root: USize, end: USize) -> Unit {
        let mut i: USize = root;
        while i < end/2 {
            let mut child: USize = 2*i + 1;
            if child + 1 < end && ak_physics_proxy_before(proxies[child],proxies[child + 1]) { child = child + 1; }
            if !ak_physics_proxy_before(proxies[i],proxies[child]) { break; }
            let old: AkPhysicsProxy = proxies[i];
            proxies[i] = proxies[child];
            proxies[child] = old;
            i = child;
        }
    }

    fn ak_physics_proxy_sort(proxies: &mut Buffer<AkPhysicsProxy>) -> Unit {
        let length: USize = len(proxies);
        let mut i: USize = length/2;
        while i > 0 { i = i - 1; ak_physics_proxy_sift(proxies,i,length); }
        let mut end: USize = length;
        while end > 1 {
            end = end - 1;
            let old: AkPhysicsProxy = proxies[end];
            proxies[end] = proxies[0];
            proxies[0] = old;
            ak_physics_proxy_sift(proxies,0,end);
        }
    }

    fn ak_physics_pair_sift(keys: &mut Buffer<U64>, root: USize, end: USize) -> Unit {
        let mut i: USize = root;
        while i < end/2 {
            let mut child: USize = 2*i + 1;
            if child + 1 < end && keys[child] < keys[child + 1] { child = child + 1; }
            if keys[i] >= keys[child] { break; }
            let old: U64 = keys[i];
            keys[i] = keys[child];
            keys[child] = old;
            i = child;
        }
    }

    fn ak_physics_pair_sort(keys: &mut Buffer<U64>) -> Unit {
        let length: USize = len(keys);
        let mut i: USize = length/2;
        while i > 0 { i = i - 1; ak_physics_pair_sift(keys,i,length); }
        let mut end: USize = length;
        while end > 1 {
            end = end - 1;
            let old: U64 = keys[end];
            keys[end] = keys[0];
            keys[0] = old;
            ak_physics_pair_sift(keys,0,end);
        }
    }

    fn ak_physics_pair(a: USize, b: USize) -> U64 {
        if a > b { return (cast<U64>(b) << 32) | cast<U64>(a); }
        return (cast<U64>(a) << 32) | cast<U64>(b);
    }

    fn ak_physics_pair_a(key: U64) -> USize { return cast<USize>(key >> 32); }
    fn ak_physics_pair_b(key: U64) -> USize { return cast<USize>(key & U64(4294967295)); }

    fn ak_physics_broadphase(world: &mut AkPhysicsWorld, dt: F32) -> Unit {
        resize(&mut world.proxies,0);
        resize(&mut world.pairs,0);
        let mut movers: USize = 0;
        let mut triggers: Bool = false;
        for i in 0..len(&world.colliders) {
            let c: AkPhysicsCollider = world.colliders[i];
            let body: AkPhysicsBody = world.bodies[c.body];
            if !ak_physics_collision_enabled(c) || !ak_physics_running(body) { continue; }
            if (c.flags & U32(2)) != 0 { triggers = true; }
            if ak_physics_dynamic(body) { movers = movers+1; }
            let box_: AkAabb = ak_pc_bounds(ak_physics_shape(body,c,zero<AkVec3>()));
            let pad: F32 = c.contact_offset + 0.02;
            let v: AkVec3 = ak_geo_scale(body.velocity,dt);
            let p: AkVec3 = AkVec3(pad+abs(v.x),pad+abs(v.y),pad+abs(v.z));
            let low: AkWorldPosition = ak_world_add_offset(body.position,ak_geo_subtract(box_.minimum,p),1024.0);
            let high: AkWorldPosition = ak_world_add_offset(body.position,ak_geo_add(box_.maximum,p),1024.0);
            push(&mut world.proxies,AkPhysicsProxy(low,high,i));
        }
        ak_physics_proxy_sort(&mut world.proxies);
        // Keep the sorted proxies for rays and CCD. Without sensors a static pair
        // cannot produce a contact. Use the normal sweep for dense moving scenes.
        let sparse: Bool = !triggers && movers*16 < len(&world.proxies);
        if sparse && movers == 0 { world.stats.pairs = 0; return; }
        for i in 0..len(&world.proxies) {
            let a: AkPhysicsProxy = world.proxies[i];
            let c: AkPhysicsCollider = world.colliders[a.collider];
            let b0: AkPhysicsBody = world.bodies[c.body];
            let mut start: USize = i+1;
            if sparse {
                if !ak_physics_dynamic(b0) { continue; }
                start = 0;
            }
            for j in start..len(&world.proxies) {
                let b: AkPhysicsProxy = world.proxies[j];
                if ak_physics_axis_before(a.high.cell.x,a.high.x,b.low.cell.x,b.low.x) { break; }
                if sparse && j <= i && (j == i || ak_physics_axis_before(b.high.cell.x,b.high.x,a.low.cell.x,a.low.x) ||
                    ak_physics_dynamic(world.bodies[world.colliders[b.collider].body])) { continue; }
                if ak_physics_axis_before(a.high.cell.y,a.high.y,b.low.cell.y,b.low.y) ||
                    ak_physics_axis_before(b.high.cell.y,b.high.y,a.low.cell.y,a.low.y) ||
                    ak_physics_axis_before(a.high.cell.z,a.high.z,b.low.cell.z,b.low.z) ||
                    ak_physics_axis_before(b.high.cell.z,b.high.z,a.low.cell.z,a.low.z) { continue; }
                let d: AkPhysicsCollider = world.colliders[b.collider];
                if c.body == d.body || !ak_physics_filter(c,d) { continue; }
                let b1: AkPhysicsBody = world.bodies[d.body];
                let trigger: Bool = ((c.flags | d.flags) & U32(2)) != 0;
                if !ak_physics_dynamic(b0) && !ak_physics_dynamic(b1) && (!trigger || (b0.kind == 0 && b1.kind == 0)) { continue; }
                push(&mut world.pairs,ak_physics_pair(a.collider,b.collider));
            }
        }
        ak_physics_pair_sort(&mut world.pairs);
        world.stats.pairs = len(&world.pairs);
    }

    fn ak_cut_count(w: &AkPhysicsWorld, c: AkPhysicsCollider) -> USize {
        if c.cut == 0 || w.cuts[c.cut-1].remaining == w.cuts[c.cut-1].initial { return 1; }
        return len(&w.cuts[c.cut-1].blocks);
    }

    fn ak_cut_shape(w: &AkPhysicsWorld, b: AkPhysicsBody, c: AkPhysicsCollider, i: USize, offset: AkVec3) -> AkPhysicsShape {
        if c.cut == 0 || w.cuts[c.cut-1].remaining == w.cuts[c.cut-1].initial { return ak_physics_shape(b,c,offset); }
        let part: AkCutBlock = w.cuts[c.cut-1].blocks[i];
        let mut hull: AkPhysicsCollider = c;
        hull.kind = 1; hull.rotation = ak_geo_quat_identity();
        hull.center = part.center; hull.extent = part.half;
        return ak_physics_shape(b,hull,offset);
    }

    // Keep the authored collider and its event key. Sub-boxes only enter narrow phase.
    fn ak_cut_cast(w: &AkPhysicsWorld, b: AkPhysicsBody, c: AkPhysicsCollider, offset: AkVec3,
        start: AkVec3, travel: AkVec3, radius: F32, limit: F32, selected: &mut AkPhysicsShape) -> AkPhysicsShapeHit {
        let mut best: AkPhysicsShapeHit = zero<AkPhysicsShapeHit>();
        best.time = limit;
        for i in 0..ak_cut_count(w,c) {
            let part: AkPhysicsShape = ak_cut_shape(w,b,c,i,offset);
            let v: AkPhysicsShapeHit = ak_pc_cast(part,start,travel,radius,best.time);
            if v.hit && (!best.hit || v.time < best.time) {
                best = v; *selected = part;
                if v.time == 0.0 { break; }
            }
        }
        return best;
    }


    fn ak_physics_cast_body(w: &AkPhysicsWorld, body: AkPhysicsBody, collider: AkPhysicsCollider, origin: AkWorldPosition,
        start: AkVec3, travel: AkVec3, radius: F32, limit: F32, selected: &mut AkPhysicsShape) -> AkPhysicsShapeHit {
        let delta: AkWorldDelta = ak_world_delta(body.position,origin,1024.0);
        let local: AkPhysicsShape = ak_physics_shape(body,collider,zero<AkVec3>());
        let bounds: AkAabb = ak_pc_bounds(local);
        for i in 0..3 {
            let from: F32 = ak_pc_component(start,i);
            let to: F32 = from + ak_pc_component(travel,i)*limit;
            let lo: F64 = cast<F64>(ak_pc_min(from,to)) - cast<F64>(radius);
            let hi: F64 = cast<F64>(ak_pc_max(from,to)) + cast<F64>(radius);
            let mut offset: F64 = delta.x;
            if i == 1 { offset = delta.y; }
            else if i == 2 { offset = delta.z; }
            if offset + cast<F64>(ak_pc_component(bounds.minimum,i)) > hi ||
                offset + cast<F64>(ak_pc_component(bounds.maximum,i)) < lo { return zero<AkPhysicsShapeHit>(); }
        }
        return ak_cut_cast(w,body,collider,ak_world_delta_float(delta),start,travel,radius,limit,selected);
    }

    fn ak_physics_sweep_capsule(world: &AkPhysicsWorld, source: AkPhysicsCollider, origin: AkWorldPosition,
        travel: AkVec3, flags: U32, support_axis: AkVec3, minimum_dot: F32) -> AkPhysicsCapsuleSweep {
        return ak_physics_sweep_except(world,source,origin,travel,flags,support_axis,minimum_dot,len(&world.bodies));
    }

    fn ak_physics_sweep_except(world: &AkPhysicsWorld, source: AkPhysicsCollider, origin: AkWorldPosition,
        travel: AkVec3, flags: U32, support_axis: AkVec3, minimum_dot: F32, skip: USize) -> AkPhysicsCapsuleSweep {
        let own: AkPhysicsShape = ak_physics_shape(world.bodies[source.body],source,zero<AkVec3>());
        let bounds: AkAabb = ak_pc_bounds(own);
        let low: AkVec3 = ak_geo_add(bounds.minimum,AkVec3(ak_pc_min(0.0,travel.x),ak_pc_min(0.0,travel.y),ak_pc_min(0.0,travel.z)));
        let high: AkVec3 = ak_geo_add(bounds.maximum,AkVec3(ak_pc_max(0.0,travel.x),ak_pc_max(0.0,travel.y),ak_pc_max(0.0,travel.z)));
        let probing: Bool = ak_geo_length_squared(travel) == 0.0;
        let mut best: AkPhysicsCapsuleSweep = zero<AkPhysicsCapsuleSweep>();
        best.value.time = 1.0;
        let mut list: AkQueryList = zero<AkQueryList>();
        ak_query_gather(&world.query.tree,ak_query_box(origin,AkAabb(low,high),0),world.query.active,len(&world.colliders),0,false,&mut list);
        for k in 0..list.count {
            let i: USize = ak_query_id(&list,k);
            let c: AkPhysicsCollider = world.colliders[i];
            if c.body == skip || c.body == source.body || !ak_physics_collision_enabled(c) || !ak_physics_filter(source,c) ||
                ((c.flags & U32(2)) != 0 && (flags & U32(1)) == 0) { continue; }
            let b: AkPhysicsBody = world.bodies[c.body];
            if !ak_physics_enabled(b) || (flags & (U32(2) << b.kind)) == 0 { continue; }
            let delta: AkWorldDelta = ak_world_delta(b.position,origin,1024.0);
            let target: AkPhysicsShape = ak_physics_shape(b,c,zero<AkVec3>());
            let aabb: AkAabb = ak_pc_bounds(target);
            if delta.x + cast<F64>(aabb.minimum.x) > cast<F64>(high.x) + 0.00001 ||
                delta.x + cast<F64>(aabb.maximum.x) < cast<F64>(low.x) - 0.00001 ||
                delta.y + cast<F64>(aabb.minimum.y) > cast<F64>(high.y) + 0.00001 ||
                delta.y + cast<F64>(aabb.maximum.y) < cast<F64>(low.y) - 0.00001 ||
                delta.z + cast<F64>(aabb.minimum.z) > cast<F64>(high.z) + 0.00001 ||
                delta.z + cast<F64>(aabb.maximum.z) < cast<F64>(low.z) - 0.00001 { continue; }
            let offset: AkVec3 = ak_world_delta_float(delta);
            for piece in 0..ak_cut_count(world,c) {
                let hit: AkPhysicsCapsuleHit = ak_pc_cast_capsule(own,ak_cut_shape(world,b,c,piece,offset),travel,best.value.time);
                if !hit.hit || ak_geo_dot(hit.normal,support_axis) < minimum_dot { continue; }
                if best.value.hit && ((!probing && hit.time >= best.value.time) ||
                    (probing && hit.separation >= best.separation)) { continue; }
                best.value = AkPhysicsHit(b.entity,i,hit.time,ak_world_add_offset(origin,hit.point,1024.0),hit.normal,true);
                best.separation = hit.separation;
            }
        }
        return best;
    }

    fn ak_physics_sweep(world: &AkPhysicsWorld, origin: AkWorldPosition, travel: AkVec3, radius: F32,
        flags: U32, excluded: AkEntityId) -> AkPhysicsHit {
        return ak_physics_query(world,origin,travel,radius,flags,excluded,U32(0xffffffff),true,false,0);
    }

    // Closest target surface for an initial overlap, including starts inside an oriented box.
    fn ak_physics_surface(shape: AkPhysicsShape, normal: AkVec3) -> AkVec3 {
        if ak_pc_round(shape) {
            let axis: AkVec3 = ak_pc_segment_point(zero<AkVec3>(),shape.a,shape.b);
            return ak_geo_add(axis,ak_geo_scale(normal,shape.radius));
        }
        let b: AkPhysicsBox = shape.box_;
        let p: AkVec3 = ak_pc_to_local(b,ak_geo_scale(b.center,-1.0));
        let mut closest: AkVec3 = ak_pc_closest_box(p,b.extent);
        if abs(p.x) <= b.extent.x && abs(p.y) <= b.extent.y && abs(p.z) <= b.extent.z {
            let n: AkVec3 = ak_pc_box_face_normal(p,b.extent);
            if n.x != 0.0 { closest.x = b.extent.x*n.x; }
            if n.y != 0.0 { closest.y = b.extent.y*n.y; }
            if n.z != 0.0 { closest.z = b.extent.z*n.z; }
        }
        return ak_geo_add(b.center,ak_pc_from_local(b,closest));
    }

    // Legacy unfiltered sweeps also include unassigned colliders.
    // An overlap cursor advances in collider order. Sweeps always pick the closest hit.
    fn ak_physics_query(world: &AkPhysicsWorld, origin: AkWorldPosition, travel: AkVec3, radius: F32,
        flags: U32, excluded: AkEntityId, layers: U32, unfiltered: Bool, overlap: Bool, cursor: USize) -> AkPhysicsHit {
        let mut tested: USize = 0;
        return ak_physics_query_count(world,origin,travel,radius,flags,excluded,layers,unfiltered,overlap,cursor,&mut tested);
    }
    fn ak_physics_query_count(world: &AkPhysicsWorld, origin: AkWorldPosition, travel: AkVec3, radius: F32,
        flags: U32, excluded: AkEntityId, layers: U32, unfiltered: Bool, overlap: Bool, cursor: USize, tested: &mut USize) -> AkPhysicsHit {
        let mut hit: AkPhysicsHit = zero<AkPhysicsHit>();
        if cursor >= len(&world.colliders) { return hit; }
        if !ak_world_is_finite(origin) || !ak_geo_vec_finite(travel) || !is_finite(radius) || radius < 0.0 { return hit; }
        hit.time = 1.0;
        let mut list: AkQueryList = zero<AkQueryList>();
        let region: AkPhysicsProxy = ak_query_range(origin,zero<AkVec3>(),travel,radius);
        ak_query_gather(&world.query.tree,region,world.query.active,len(&world.colliders),cursor,overlap,&mut list);
        *tested = list.count;
        for k in 0..list.count {
            let i: USize = ak_query_id(&list,k);
            let collider: AkPhysicsCollider = world.colliders[i];
            if !unfiltered && (layers & collider.layer) == 0 { continue; }
            let body: AkPhysicsBody = world.bodies[collider.body];
            if !ak_physics_enabled(body) || (collider.flags & U32(1)) == 0 || (flags & (U32(2) << body.kind)) == 0 ||
                ((collider.flags & U32(2)) != 0 && (flags & U32(1)) == 0) ||
                (body.entity.index == excluded.index && body.entity.generation == excluded.generation) { continue; }
            let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
            let value: AkPhysicsShapeHit = ak_physics_cast_body(world,body,collider,origin,zero<AkVec3>(),travel,radius,hit.time,&mut shape);
            if value.hit && (!hit.hit || value.time < hit.time) {
                let mut point: AkVec3 = ak_geo_subtract(ak_geo_scale(travel,value.time),ak_geo_scale(value.normal,radius));
                if !unfiltered && value.time == 0.0 {
                    point = ak_physics_surface(shape,value.normal);
                }
                hit = AkPhysicsHit(body.entity,i,value.time,ak_world_add_offset(origin,point,1024.0),value.normal,true);
                if overlap { return hit; }
            }
        }
        return hit;
    }

    fn ak_physics_raycast(world: &AkPhysicsWorld, origin: AkWorldPosition, direction: AkVec3,
        maximum: F32, flags: U32) -> AkPhysicsHit {
        if !ak_geo_vec_finite(direction) || ak_geo_length_squared(direction) <= 0.0 ||
            !is_finite(maximum) || maximum <= 0.0 { return zero<AkPhysicsHit>(); }
        let ray: AkVec3 = ak_geo_scale(ak_geo_normalize(direction,AkVec3(0.0,0.0,1.0)),maximum);
        return ak_physics_sweep(world,origin,ray,0.0,flags,zero<AkEntityId>());
    }

    fn ak_physics_wake(world: &mut AkPhysicsWorld, slot: USize) -> Unit {
        let body: AkPhysicsBody = world.bodies[slot];
        if body.sleeping {
            let at: AkWorldPosition = body.position;
            push(&mut world.events,AkPhysicsEvent(7,body.entity,zero<AkEntityId>(),0,0,at,zero<AkVec3>(),0.0,0));
            world.bodies[slot].sleeping = false;
        }
        world.bodies[slot].sleep_time = 0.0;
    }

    fn ak_physics_force(world: &mut AkPhysicsWorld, entity: AkEntityId, force: AkVec3) -> Bool {
        let i: USize = ak_physics_body_slot(&*world,entity);
        if i >= len(&world.bodies) || !ak_physics_dynamic(world.bodies[i]) || !ak_geo_vec_finite(force) { return false; }
        let total: AkVec3 = ak_geo_add(world.bodies[i].force,force);
        if !ak_geo_vec_finite(total) { return false; }
        world.bodies[i].force = total;
        if ak_geo_length_squared(force) > 0.0 { ak_physics_wake(world,i); }
        return true;
    }

    fn ak_physics_combine(a: F32, b: F32, mode: U32) -> F32 {
        if mode == 1 { return ak_pc_min(a,b); }
        if mode == 2 { return ak_pc_max(a,b); }
        if mode == 3 { return a*b; }
        return (a+b)*0.5;
    }

    fn ak_physics_velocity(body: AkPhysicsBody, config: AkPhysicsConfig, dt: F32) -> AkVec3 {
        let time: F64 = cast<F64>(dt);
        let inv: F64 = cast<F64>(body.inverse_mass);
        let gravity: F64 = cast<F64>(body.gravity_scale);
        let mut damping: F64 = 1.0 - cast<F64>(body.damping)*time;
        if damping < 0.0 { damping = 0.0; }
        let x: F64 = (cast<F64>(body.velocity.x) + time*(cast<F64>(body.force.x)*inv + cast<F64>(config.gravity.x)*gravity))*damping;
        let y: F64 = (cast<F64>(body.velocity.y) + time*(cast<F64>(body.force.y)*inv + cast<F64>(config.gravity.y)*gravity))*damping;
        let z: F64 = (cast<F64>(body.velocity.z) + time*(cast<F64>(body.force.z)*inv + cast<F64>(config.gravity.z)*gravity))*damping;
        let speed: F64 = sqrt(x*x+y*y+z*z);
        let maximum: F64 = cast<F64>(config.max_velocity);
        let mut scale: F64 = 1.0;
        if speed > maximum && maximum > 0.0 { scale = maximum/speed; }
        return AkVec3(cast<F32>(x*scale),cast<F32>(y*scale),cast<F32>(z*scale));
    }

    fn ak_physics_ccd(world: &mut AkPhysicsWorld, index: USize, body: AkPhysicsBody, travel: AkVec3) -> AkPhysicsHit {
        let mut shape: USize = 0;
        return ak_physics_ccd_shape(world,index,body,travel,&mut shape);
    }

    fn ak_physics_ccd_shape(world: &mut AkPhysicsWorld, index: USize, body: AkPhysicsBody, travel: AkVec3,
        shape: &mut USize) -> AkPhysicsHit {
        let mut best: AkPhysicsHit = zero<AkPhysicsHit>();
        best.time = 1.0;
        if index >= len(&world.bodies) { return best; }
        // Body links preserve authored order even for noncontiguous shapes.
        let mut next: USize = 1;
        if world.query.active { next = world.query.heads[index]; }
        while next != 0 && next <= len(&world.colliders) {
            let i: USize = next-1;
            if world.query.active { next = world.query.links[i]; }
            else { next = next+1; }
            let source: AkPhysicsCollider = world.colliders[i];
            if source.body != index || !ak_physics_collision_enabled(source) || (source.flags & U32(2)) != 0 { continue; }
            if source.kind == 3 && source.radius > 0.0 {
                world.stats.sweeps = world.stats.sweeps + 1;
                let hit: AkPhysicsCapsuleSweep = ak_physics_sweep_capsule(&*world,source,body.position,travel,6,zero<AkVec3>(),0.0);
                if hit.value.hit && (!best.hit || hit.value.time < best.time) { best = hit.value; *shape = i; }
                continue;
            }
            let local: AkPhysicsShape = ak_physics_shape(body,source,zero<AkVec3>());
            let mut radius: F32 = source.radius;
            let mut point: AkVec3 = local.a;
            if !ak_pc_round(local) {
                radius = ak_pc_min(source.extent.x,ak_pc_min(source.extent.y,source.extent.z));
                point = local.box_.center;
            }
            if radius <= 0.0 { continue; }
            world.stats.sweeps = world.stats.sweeps + 1;
            let mut list: AkQueryList = zero<AkQueryList>();
            let region: AkPhysicsProxy = ak_query_range(body.position,point,travel,radius);
            ak_query_gather(&world.query.tree,region,world.query.active,len(&world.colliders),0,false,&mut list);
            for k in 0..list.count {
                let j: USize = ak_query_id(&list,k);
                let target: AkPhysicsCollider = world.colliders[j];
                if target.body == index || !ak_physics_collision_enabled(target) || (target.flags & U32(2)) != 0 ||
                    !ak_physics_filter(source,target) { continue; }
                let other: AkPhysicsBody = world.bodies[target.body];
                if !ak_physics_running(other) || other.kind == 2 { continue; }
                let mut chosen: AkPhysicsShape = zero<AkPhysicsShape>();
                let hit: AkPhysicsShapeHit = ak_physics_cast_body(&*world,other,target,body.position,point,travel,radius,best.time,&mut chosen);
                if !hit.hit || (best.hit && hit.time >= best.time) || ak_geo_dot(travel,hit.normal) >= -0.0000001 { continue; }
                let local_hit: AkVec3 = ak_geo_subtract(ak_geo_add(point,ak_geo_scale(travel,hit.time)),
                    ak_geo_scale(hit.normal,radius));
                *shape = i;
                best = AkPhysicsHit(other.entity,j,hit.time,ak_world_add_offset(body.position,local_hit,1024.0),hit.normal,true);
            }
        }
        return best;
    }

    fn ak_physics_integrate(world: &mut AkPhysicsWorld, slot: USize, dt: F32) -> Unit {
        let mut body: AkPhysicsBody = world.bodies[slot];
        if !ak_physics_running(body) || body.kind == 0 || body.driven { return; }
        if body.kind == 2 {
            world.stats.dynamic_bodies = world.stats.dynamic_bodies + 1;
            if body.sleeping && (ak_geo_length_squared(body.force) > 0.0 || ak_geo_length_squared(body.velocity) > 0.0) {
                ak_physics_wake(world,slot);
                body = world.bodies[slot];
            }
            if body.sleeping { return; }
            body.velocity = ak_physics_velocity(body,world.config,dt);
            body.force = zero<AkVec3>();
        }
        let ccd: Bool = body.kind == 2 && ((body.flags & U32(4)) != 0 ||
            ak_geo_length_squared(body.velocity) >= world.config.ccd_speed*world.config.ccd_speed);
        let mut remaining: F32 = dt;
        for n in 0..4 {
            let travel: AkVec3 = ak_geo_scale(body.velocity,remaining);
            if ak_geo_length_squared(travel) <= 0.000000000001 { break; }
            let mut hit: AkPhysicsHit = zero<AkPhysicsHit>();
            let mut source: USize = 0;
            if ccd {
                if !world.query.active && len(&world.colliders) >= 16 { ak_query_begin(world); }
                hit = ak_physics_ccd_shape(world,slot,body,travel,&mut source);
            }
            if !hit.hit {
                body.position = ak_world_add_offset(body.position,travel,1024.0);
                break;
            }
            world.stats.impacts = world.stats.impacts + 1;
            let advance: AkVec3 = ak_geo_add(ak_geo_scale(travel,hit.time),ak_geo_scale(hit.normal,world.config.slop));
            body.position = ak_world_add_offset(body.position,advance,1024.0);
            let inward: F32 = ak_pc_min(0.0,ak_geo_dot(body.velocity,hit.normal));
            let delta: F32 = -inward*(1.0 + body.restitution);
            if delta > 0.0 {
                let mut normal: AkVec3 = hit.normal;
                if source < hit.collider { normal = ak_geo_scale(normal,-1.0); }
                let momentum: F64 = cast<F64>(delta)/cast<F64>(body.inverse_mass);
                let mut impulse: F32 = from_bits<F32>(U32(2139095039));
                if momentum < cast<F64>(impulse) { impulse = cast<F32>(momentum); }
                push(&mut world.swept_hits,AkPhysicsImpact(ak_physics_pair(source,hit.collider),hit.point,normal,-inward,impulse));
            }
            body.velocity = ak_geo_add(body.velocity,ak_geo_scale(hit.normal,delta));
            remaining = remaining*(1.0-hit.time);
        }
        world.bodies[slot] = body;
        if world.query.active { ak_query_body(world,slot); }
    }

    fn ak_physics_manifold(world: &AkPhysicsWorld, a: AkPhysicsBody, ca: AkPhysicsCollider, b: AkPhysicsBody, cb: AkPhysicsCollider,
        skin: F32) -> AkPhysicsManifold {
        let delta: AkVec3 = ak_world_relative(b.position,a.position,1024.0);
        let fallback: AkVec3 = ak_geo_normalize(delta,AkVec3(0.0,1.0,0.0));
        if ca.cut == 0 && cb.cut == 0 {
            return ak_pc_collide(ak_physics_shape(a,ca,zero<AkVec3>()),ak_physics_shape(b,cb,delta),skin,fallback);
        }
        let mut best: AkPhysicsManifold = zero<AkPhysicsManifold>();
        for i in 0..ak_cut_count(world,ca) {
            let first: AkPhysicsShape = ak_cut_shape(world,a,ca,i,zero<AkVec3>());
            for j in 0..ak_cut_count(world,cb) {
                let second: AkPhysicsShape = ak_cut_shape(world,b,cb,j,delta);
                let m: AkPhysicsManifold = ak_pc_collide(first,second,skin,fallback);
                if m.count != 0 && (best.count == 0 || m.separation < best.separation) { best = m; }
            }
        }
        return best;
    }

    fn ak_physics_build_contacts(world: &mut AkPhysicsWorld, dt: F32) -> Unit {
        resize(&mut world.contacts,0);
        resize(&mut world.measures,0);
        for i in 0..len(&world.pairs) {
            let key: U64 = world.pairs[i];
            let ca: AkPhysicsCollider = world.colliders[ak_physics_pair_a(key)];
            let cb: AkPhysicsCollider = world.colliders[ak_physics_pair_b(key)];
            let a: AkPhysicsBody = world.bodies[ca.body];
            let b: AkPhysicsBody = world.bodies[cb.body];
            let relative: AkVec3 = ak_geo_subtract(b.velocity,a.velocity);
            let rest: F32 = ca.rest_offset + cb.rest_offset;
            let trigger: Bool = ((ca.flags | cb.flags) & U32(2)) != 0;
            let mut skin: F32 = 0.0;
            if !trigger { skin = ca.contact_offset + cb.contact_offset + ak_geo_length(relative)*dt; }
            let geom: AkPhysicsManifold = ak_physics_manifold(&*world,a,ca,b,cb,skin);
            if geom.count == 0 { continue; }
            let gap: F32 = geom.separation - rest;
            let speed: F32 = ak_geo_dot(relative,geom.normal);
            if gap > skin || (gap > ca.contact_offset + cb.contact_offset && gap + dt*speed > 0.0) { continue; }
            let m: AkPhysicsMaterial = ca.material;
            let n: AkPhysicsMaterial = cb.material;
            let static_friction: F32 = ak_math_clamp(ak_physics_combine(m.static_friction,n.static_friction,m.friction_combine),0.0,8.0);
            let surface_friction: F32 = ak_math_clamp(ak_physics_combine(m.friction,n.friction,m.friction_combine),0.0,static_friction);
            let friction: F32 = ak_pc_max(sqrt(a.friction*b.friction),surface_friction);
            let restitution: F32 = ak_math_saturate(ak_pc_max(ak_pc_min(a.restitution,b.restitution),
                ak_physics_combine(m.restitution,n.restitution,n.restitution_combine)));
            let touching: Bool = gap <= world.config.slop + 0.000001;
            let mut target: F32 = 0.0;
            if gap > world.config.slop { target = -gap/dt; }
            else if speed < -1.0 { target = -speed*restitution; }
            let mut center: AkVec3 = zero<AkVec3>();
            for j in 0..geom.count { center = ak_geo_add(center,geom.points[j]); }
            center = ak_geo_scale(center,1.0/cast<F32>(geom.count));
            let point: AkWorldPosition = ak_world_add_offset(a.position,center,1024.0);
            push(&mut world.measures,AkPhysicsMeasure(ak_pc_max(0.0,-speed),0.0,false));
            push(&mut world.contacts,AkPhysicsContact(key,geom,point,target,rest,friction,ak_pc_max(friction,static_friction),
                0.0,zero<AkVec3>(),trigger,touching));
            world.stats.points = world.stats.points + geom.count;
        }
        world.stats.contacts = len(&world.contacts);
    }

    fn ak_physics_apply_impulse(world: &mut AkPhysicsWorld, a: USize, b: USize, impulse: AkVec3) -> Unit {
        let ia: F32 = ak_physics_inverse(world.bodies[a]);
        let ib: F32 = ak_physics_inverse(world.bodies[b]);
        if ia > 0.0 { world.bodies[a].velocity = ak_geo_subtract(world.bodies[a].velocity,ak_geo_scale(impulse,ia)); }
        if ib > 0.0 { world.bodies[b].velocity = ak_geo_add(world.bodies[b].velocity,ak_geo_scale(impulse,ib)); }
    }

    fn ak_physics_warm_start(world: &mut AkPhysicsWorld) -> Unit {
        let mut cache: USize = 0;
        for i in 0..len(&world.contacts) {
            let contact: AkPhysicsContact = world.contacts[i];
            if contact.trigger { continue; }
            let a: USize = world.colliders[ak_physics_pair_a(contact.key)].body;
            let b: USize = world.colliders[ak_physics_pair_b(contact.key)].body;
            let normal: AkVec3 = contact.manifold.normal;
            let relative: AkVec3 = ak_geo_subtract(world.bodies[b].velocity,world.bodies[a].velocity);
            if ak_geo_dot(relative,normal) < -world.config.sleep_velocity {
                if world.bodies[a].sleeping { ak_physics_wake(world,a); }
                if world.bodies[b].sleeping { ak_physics_wake(world,b); }
            }
            while cache < len(&world.cache) && world.cache[cache].key < contact.key { cache = cache + 1; }
            if !contact.touching || cache == len(&world.cache) { continue; }
            let entry: AkPhysicsCached = world.cache[cache];
            if entry.key != contact.key || !entry.touching || entry.trigger || ak_geo_dot(entry.normal,normal) < 0.95 { continue; }
            let tangent: AkVec3 = ak_geo_subtract(entry.tangent_impulse,ak_geo_scale(normal,ak_geo_dot(normal,entry.tangent_impulse)));
            world.contacts[i].normal_impulse = entry.normal_impulse;
            world.contacts[i].tangent_impulse = tangent;
            ak_physics_apply_impulse(world,a,b,ak_geo_add(ak_geo_scale(normal,entry.normal_impulse),tangent));
        }
    }

    fn ak_physics_solve_velocity(world: &mut AkPhysicsWorld, i: USize) -> Unit {
        let c: AkPhysicsContact = world.contacts[i];
        if c.trigger { return; }
        let a: USize = world.colliders[ak_physics_pair_a(c.key)].body;
        let b: USize = world.colliders[ak_physics_pair_b(c.key)].body;
        let sum: F32 = ak_physics_inverse(world.bodies[a]) + ak_physics_inverse(world.bodies[b]);
        if sum <= 0.000001 { return; }
        let direction: AkVec3 = c.manifold.normal;
        let relative: AkVec3 = ak_geo_subtract(world.bodies[b].velocity,world.bodies[a].velocity);
        let normal_speed: F32 = ak_geo_dot(relative,direction);
        let impulse: F32 = ak_pc_max(0.0,c.normal_impulse+(c.target_speed-normal_speed)/sum);
        let normal_change: AkVec3 = ak_geo_scale(direction,impulse-c.normal_impulse);
        let tangent: AkVec3 = ak_geo_subtract(relative,ak_geo_scale(direction,normal_speed));
        let mut accumulated: AkVec3 = ak_geo_subtract(c.tangent_impulse,ak_geo_scale(tangent,1.0/sum));
        let length: F32 = ak_geo_length(accumulated);
        if length > impulse*c.static_friction && length > 0.0 {
            accumulated = ak_geo_scale(accumulated,impulse*c.friction/length);
        }
        ak_physics_apply_impulse(world,a,b,ak_geo_add(normal_change,ak_geo_subtract(accumulated,c.tangent_impulse)));
        world.contacts[i].normal_impulse = impulse;
        world.contacts[i].tangent_impulse = accumulated;
    }

    fn ak_physics_separate(world: &mut AkPhysicsWorld, key: U64, maximum: F32) -> Unit {
        let ca: AkPhysicsCollider = world.colliders[ak_physics_pair_a(key)];
        let cb: AkPhysicsCollider = world.colliders[ak_physics_pair_b(key)];
        let a: AkPhysicsBody = world.bodies[ca.body];
        let b: AkPhysicsBody = world.bodies[cb.body];
        let ia: F32 = ak_physics_inverse(a);
        let ib: F32 = ak_physics_inverse(b);
        if ia + ib <= 0.000001 { return; }
        let rest: F32 = ca.rest_offset + cb.rest_offset;
        let geom: AkPhysicsManifold = ak_physics_manifold(&*world,a,ca,b,cb,rest);
        if geom.count == 0 { return; }
        let overlap: F32 = rest - geom.separation - world.config.slop;
        if geom.count == 0 || overlap <= 0.0 { return; }
        let scale: F32 = ak_pc_min(maximum,overlap)/(ia + ib);
        if ia > 0.0 {
            world.bodies[ca.body].position = ak_world_add_offset(a.position,ak_geo_scale(geom.normal,-scale*ia),1024.0);
        }
        if ib > 0.0 {
            world.bodies[cb.body].position = ak_world_add_offset(b.position,ak_geo_scale(geom.normal,scale*ib),1024.0);
        }
    }

    fn ak_physics_solve_distance(world: &mut AkPhysicsWorld, c: AkPhysicsDistance) -> Unit {
        let a: AkPhysicsBody = world.bodies[c.a];
        let b: AkPhysicsBody = world.bodies[c.b];
        if !ak_physics_running(a) || !ak_physics_running(b) { return; }
        let ia: F32 = a.inverse_mass;
        let ib: F32 = b.inverse_mass;
        if ia + ib <= 0.000001 { return; }
        let delta: AkVec3 = ak_geo_add(ak_world_relative(b.position,a.position,1024.0),
            ak_geo_subtract(ak_geo_rotate(b.rotation,c.anchor_b),ak_geo_rotate(a.rotation,c.anchor_a)));
        let distance: F32 = ak_geo_length(delta);
        let error_: F32 = distance - ak_math_clamp(c.rest,c.lower,c.upper);
        if !is_finite(distance) || abs(error_) <= world.config.slop { return; }
        let normal: AkVec3 = ak_geo_normalize(delta,AkVec3(1.0,0.0,0.0));
        let adjust: F32 = error_*c.stiffness/(ia + ib);
        if ia > 0.0 {
            if a.sleeping { ak_physics_wake(world,c.a); }
            world.bodies[c.a].position = ak_world_add_offset(a.position,ak_geo_scale(normal,adjust*ia),1024.0);
        }
        if ib > 0.0 {
            if b.sleeping { ak_physics_wake(world,c.b); }
            world.bodies[c.b].position = ak_world_add_offset(b.position,ak_geo_scale(normal,-adjust*ib),1024.0);
        }
        let speed: F32 = ak_geo_dot(ak_geo_subtract(b.velocity,a.velocity),normal);
        ak_physics_apply_impulse(world,c.a,c.b,ak_geo_scale(normal,-speed*c.damping/(ia+ib)));
    }

    fn ak_physics_contact_event(world: &mut AkPhysicsWorld, cached: AkPhysicsCached, kind: U32) -> Unit {
        ak_physics_report(world,cached,kind,zero<AkPhysicsMeasure>());
    }

    fn ak_physics_report(world: &mut AkPhysicsWorld, cached: AkPhysicsCached, kind: U32, m: AkPhysicsMeasure) -> Unit {
        let i: USize = ak_physics_pair_a(cached.key);
        let j: USize = ak_physics_pair_b(cached.key);
        let ca: AkPhysicsCollider = world.colliders[i];
        let cb: AkPhysicsCollider = world.colliders[j];
        if (ca.event_mask & cb.layer) == 0 && (cb.event_mask & ca.layer) == 0 { return; }
        let a: AkEntityId = world.bodies[ca.body].entity;
        let b: AkEntityId = world.bodies[cb.body].entity;
        let index: USize = len(&world.events);
        push(&mut world.events,AkPhysicsEvent(kind,a,b,i,j,cached.point,cached.normal,cached.separation,cached.age));
        resize(&mut world.event_measures,index+1);
        world.event_measures[index] = m;
    }

    // Contacts are already sorted by collider pair. Fold a sweep into the same
    // contact when the solver also found it, retaining a bounce that left the skin.
    fn ak_physics_sweep_feedback(world: &mut AkPhysicsWorld) -> Unit {
        for i in 0..len(&world.swept_hits) {
            let impact: AkPhysicsImpact = world.swept_hits[i];
            let mut lo: USize = 0;
            let mut hi: USize = len(&world.contacts);
            while lo < hi {
                let mid: USize = lo+(hi-lo)/2;
                if world.contacts[mid].key < impact.key { lo = mid+1; } else { hi = mid; }
            }
            if lo < len(&world.contacts) && world.contacts[lo].key == impact.key && world.contacts[lo].touching {
                let m: &mut AkPhysicsMeasure = &mut world.measures[lo];
                m.speed = ak_pc_max(m.speed,impact.speed);
                m.impulse = m.impulse+impact.impulse;
                m.swept = true;
            } else {
                let mut e: AkPhysicsCached = zero<AkPhysicsCached>();
                e.key = impact.key; e.point = impact.point; e.normal = impact.normal; e.age = 1;
                ak_physics_report(world,e,8,AkPhysicsMeasure(impact.speed,impact.impulse,true));
            }
        }
    }

    // A side can opt out of notifications without turning off collision response.
    fn ak_physics_listens(w: &AkPhysicsWorld, e: AkPhysicsEvent, side: USize) -> Bool {
        if e.kind == 6 || e.kind == 7 { return side == 0; }
        if e.collider_a >= len(&w.colliders) || e.collider_b >= len(&w.colliders) { return false; }
        let a: AkPhysicsCollider = w.colliders[e.collider_a];
        let b: AkPhysicsCollider = w.colliders[e.collider_b];
        if side == 0 { return (a.event_mask & b.layer) != 0; }
        return (b.event_mask & a.layer) != 0;
    }

    fn ak_physics_event_measure(w: &AkPhysicsWorld, index: USize) -> AkPhysicsMeasure {
        if index < len(&w.events) && index < len(&w.event_measures) && w.events[index].kind != 6 && w.events[index].kind != 7 {
            return w.event_measures[index];
        }
        return zero<AkPhysicsMeasure>();
    }

    fn ak_physics_end_contact(world: &mut AkPhysicsWorld, entry: AkPhysicsCached) -> Unit {
        if !entry.touching { return; }
        // Keep contact history while the pair is outside simulation. This is
        // still the sorted merge pass, so re-entry produces Stay or a real End.
        let a: USize = ak_physics_pair_a(entry.key);
        let b: USize = ak_physics_pair_b(entry.key);
        if a < len(&world.colliders) && b < len(&world.colliders) &&
            (world.bodies[world.colliders[a].body].dormant || world.bodies[world.colliders[b].body].dormant) {
            push(&mut world.next_cache,entry);
            return;
        }
        let mut kind: U32 = 2;
        if entry.trigger { kind = 5; }
        ak_physics_contact_event(world,entry,kind);
    }

    fn ak_physics_cache_contacts(world: &mut AkPhysicsWorld) -> Unit {
        resize(&mut world.next_cache,0);
        let mut previous: USize = 0;
        for i in 0..len(&world.contacts) {
            let contact: AkPhysicsContact = world.contacts[i];
            while previous < len(&world.cache) && world.cache[previous].key < contact.key {
                let ended: AkPhysicsCached = world.cache[previous];
                ak_physics_end_contact(world,ended);
                previous = previous + 1;
            }
            let mut stayed: Bool = false;
            let mut age: U32 = 1;
            if previous < len(&world.cache) && world.cache[previous].key == contact.key {
                let old: AkPhysicsCached = world.cache[previous];
                previous = previous + 1;
                stayed = old.touching && contact.touching && old.trigger == contact.trigger;
                if stayed { age = saturating_add(old.age,U32(1)); }
                else { ak_physics_end_contact(world,old); }
            }
            let entry: AkPhysicsCached = AkPhysicsCached(contact.key,contact.point,contact.manifold.normal,contact.manifold.separation,
                age,contact.trigger,contact.touching,contact.normal_impulse,contact.tangent_impulse);
            push(&mut world.next_cache,entry);
            if !contact.touching { continue; }
            let mut kind: U32 = 0;
            if contact.trigger { kind = 3; }
            if stayed { kind = kind + 1; }
            let mut metrics: AkPhysicsMeasure = world.measures[i];
            metrics.impulse = metrics.impulse+contact.normal_impulse;
            if !is_finite(metrics.impulse) { metrics.impulse = 0.0; }
            ak_physics_report(world,entry,kind,metrics);
            if !contact.trigger {
                let support_a: USize = world.colliders[ak_physics_pair_a(contact.key)].body;
                let support_b: USize = world.colliders[ak_physics_pair_b(contact.key)].body;
                world.supported[support_a] = true;
                world.supported[support_b] = true;
            }
        }
        while previous < len(&world.cache) {
            let ended: AkPhysicsCached = world.cache[previous];
            ak_physics_end_contact(world,ended);
            previous = previous + 1;
        }
        let count: USize = len(&world.next_cache);
        resize(&mut world.cache,count);
        for i in 0..count { world.cache[i] = world.next_cache[i]; }
    }

    fn ak_physics_sleep(world: &mut AkPhysicsWorld, dt: F32) -> Unit {
        let threshold: F32 = world.config.sleep_velocity;
        for i in 0..len(&world.bodies) {
            let body: AkPhysicsBody = world.bodies[i];
            if body.dormant || !ak_physics_dynamic(body) { continue; }
            if (body.flags & U32(2)) == 0 || !world.supported[i] || ak_geo_length_squared(body.velocity) > threshold*threshold {
                ak_physics_wake(world,i);
                continue;
            }
            if !body.sleeping {
                let time: F32 = body.sleep_time + dt;
                world.bodies[i].sleep_time = time;
                if time < world.config.sleep_delay { continue; }
                world.bodies[i].sleeping = true;
                world.bodies[i].velocity = zero<AkVec3>();
                push(&mut world.events,AkPhysicsEvent(6,body.entity,zero<AkEntityId>(),0,0,body.position,zero<AkVec3>(),0.0,0));
            }
            world.stats.sleeping = world.stats.sleeping + 1;
        }
    }

    fn ak_physics_step(world: &mut AkPhysicsWorld, dt: F32) -> Bool {
        return ak_physics_step_mode(world,dt,false);
    }

    fn ak_physics_step_mode(world: &mut AkPhysicsWorld, dt: F32, device_pieces: Bool) -> Bool {
        if !is_finite(dt) || dt <= 0.0 { return false; }
        let tick: U64 = wrapping_add(world.stats.tick,U64(1));
        world.stats = zero<AkPhysicsStats>();
        world.stats.tick = tick;
        resize(&mut world.events,0);
        resize(&mut world.event_measures,0);
        resize(&mut world.swept_hits,0);
        let count: USize = len(&world.bodies);
        resize(&mut world.supported,count);
        for i in 0..count {
            world.supported[i] = false;
            ak_physics_integrate(world,i,dt);
        }
        ak_query_end(world);
        // GPU slabs are driven proxies. With no native dynamic body or
        // sensor, their CPU broad phase would build and sort every box just
        // to return zero pairs. Character casts use the independent BVH.
        let mut empty: Bool = device_pieces && world.stats.dynamic_bodies == 0 && len(&world.constraints) == 0;
        if empty {
            for i in 0..len(&world.colliders) {
                if (world.colliders[i].flags & U32(2)) != 0 { empty = false; break; }
            }
        }
        if empty { resize(&mut world.proxies,0); resize(&mut world.pairs,0); }
        else { ak_physics_broadphase(world,dt); }
        ak_physics_build_contacts(world,dt);
        ak_physics_warm_start(world);
        let iterations: USize = world.config.iterations;
        if iterations != 0 {
            let maximum: F32 = world.config.correction_speed*dt/cast<F32>(iterations);
            for k in 0..iterations {
                for i in 0..len(&world.contacts) { ak_physics_solve_velocity(world,i); }
                for i in 0..len(&world.contacts) {
                    let contact: AkPhysicsContact = world.contacts[i];
                    if !contact.trigger { ak_physics_separate(world,contact.key,maximum); }
                }
                for i in 0..len(&world.constraints) {
                    let constraint: AkPhysicsDistance = world.constraints[i];
                    ak_physics_solve_distance(world,constraint);
                }
            }
        }
        ak_physics_sweep_feedback(world);
        ak_physics_cache_contacts(world);
        ak_physics_sleep(world,dt);
        return true;
    }

    fn ak_physics_sync_transforms(physics: &mut AkPhysicsWorld, ecs: &AkWorld) -> Unit {
        for i in 0..len(&physics.bodies) {
            let id: AkEntityId = physics.bodies[i].entity;
            if ak_ecs_row(ecs,id) == 0 {
                physics.bodies[i].flags = physics.bodies[i].flags & ~U32(1);
                continue;
            }
            let e: &AkEntity = &ecs.entities[cast<USize>(id.index) - 1];
            physics.bodies[i].position = ak_ecs_position(e);
            physics.bodies[i].rotation = ak_transform_quat_from_euler(e.transform.value.rotation);
        }
    }

    record AkPhysicsDelta repr(C) { moved: Bool; position: AkVec3; }

    fn ak_physics_transform_job(i: USize, bodies: &Buffer<AkPhysicsBody>, ecs: &AkWorld) -> AkPhysicsDelta guarantees(ThreadSafe) {
        let body: AkPhysicsBody = bodies[i];
        if !ak_physics_running(body) || body.kind == 0 || ak_ecs_row(ecs,body.entity) == 0 { return zero<AkPhysicsDelta>(); }
        let before: AkWorldPosition = ak_ecs_position(&ecs.entities[cast<USize>(body.entity.index)-1]);
        if ak_world_cells_equal(before.cell,body.position.cell) &&
            before.x == body.position.x && before.y == body.position.y && before.z == body.position.z { return zero<AkPhysicsDelta>(); }
        return AkPhysicsDelta(true,ak_world_relative(body.position,zero<AkWorldPosition>(),1024.0));
    }

    fn ak_physics_write_jobs(physics: &AkPhysicsWorld, ecs: &mut AkWorld, workers: &AkFrameWorkers, stats: &mut AkJobStats) -> Bool {
        let count: USize = len(&physics.bodies);
        let grain: USize = ak_jobs_grain(workers,count,128);
        if count < 512 || !ak_jobs_parallel(workers,count,grain) { return ak_physics_write_transforms(physics,ecs); }
        let changes: Buffer<AkPhysicsDelta> = parallel_map(&workers.pool[0],0,count,grain,ak_physics_transform_job,&physics.bodies,&*ecs);
        ak_jobs_record(stats,workers,count,grain);
        let mut moved: Bool = false;
        for i in 0..count {
            if !changes[i].moved { continue; }
            let body: AkPhysicsBody = physics.bodies[i];
            let entity: &mut AkEntity = &mut ecs.entities[cast<USize>(body.entity.index)-1];
            let old: AkEulerTransform = entity.transform.value;
            ak_ecs_set_transform(entity,AkEulerTransform(changes[i].position,old.rotation,old.scale));
            ak_ecs_set_position(entity,body.position,true);
            moved = true; stats.changes = stats.changes+1;
        }
        return moved;
    }

    fn ak_physics_write_transforms(physics: &AkPhysicsWorld, ecs: &mut AkWorld) -> Bool {
        let mut moved: Bool = false;
        for i in 0..len(&physics.bodies) {
            let body: AkPhysicsBody = physics.bodies[i];
            if !ak_physics_running(body) || body.kind == 0 || ak_ecs_row(&*ecs,body.entity) == 0 { continue; }
            let entity: &mut AkEntity = &mut ecs.entities[cast<USize>(body.entity.index) - 1];
            let before: AkWorldPosition = ak_ecs_position(&*entity);
            if ak_world_cells_equal(before.cell,body.position.cell) &&
                before.x == body.position.x && before.y == body.position.y && before.z == body.position.z { continue; }
            let global: AkVec3 = ak_world_relative(body.position,zero<AkWorldPosition>(),1024.0);
            let old: AkEulerTransform = entity.transform.value;
            ak_ecs_set_transform(entity,AkEulerTransform(global,old.rotation,old.scale));
            ak_ecs_set_position(entity,body.position,true);
            moved = true;
        }
        return moved;
    }
}
