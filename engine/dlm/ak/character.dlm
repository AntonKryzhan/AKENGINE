module ak.character
import ak.physics
import ak.foliage

native {
    record AkCharacterConfig repr(C) {
        skin: F32; step: F32; snap: F32; slope_degrees: F32; speed: F32;
        acceleration: F32; air_acceleration: F32; gravity_scale: F32; jump_speed: F32;
        iterations: U32; query_flags: U32;
    }
    record AkCharacterController repr(C) {
        body: USize;
        collider: USize;
        flags: U32;
        config: AkCharacterConfig;
        desired: AkVec3;
        ground: AkPhysicsHit;
        ground_state: U32;
        collisions: U32;
        grace: F32; queued: F32; support_origin: AkWorldPosition;
    }
    record AkCharacterInput repr(C) { direction: AkVec3; jump: Bool; active: Bool; }
    record AkCharacterStats repr(C) { updated: USize; grounded: USize; sliding: USize; sweeps: U64; hits: U64; steps: U64; }
    // Derived from the active Game ring. Never written into scene terrain or save data.
    record AkPlantObstacle repr(C) {
        pos: AkWorldPosition; scale: AkVec3; rotation: AkQuat; extent: F32; first: USize; count: USize;
    }
    record AkCharacterPatch repr(C) {
        x: I32; z: I32; height: AkTerrain; obstacles: AkGroundTile;
    }
    record AkCharacterField repr(C) {
        patches: Buffer<AkCharacterPatch>; visible: USize; overflow: USize; surface_epoch: U64; sampled: U64;
        base_trees: USize; base_plants: USize; base_branches: USize;
        plants: Buffer<AkPlantObstacle>; branches: Buffer<AkPlantCapsule>;
        trunks: Buffer<AkTrunkObstacle>;
        owner: AkEntityId; generation: U64; x: I32; z: I32; height: AkTerrain;
    }
    record AkCharacterSystem repr(C) {
        controllers: Buffer<AkCharacterController>; stats: AkCharacterStats; field: AkCharacterField;
    }
    record AkCharacterContext repr(C) { collider: AkPhysicsCollider; config: AkCharacterConfig; up: AkVec3; slope: F32; }
    record AkCharacterMove repr(C) {
        position: AkWorldPosition; velocity: AkVec3; ground: AkPhysicsHit; state: U32; collisions: U32;
    }
    record AkCharacterStep repr(C) { position: AkWorldPosition; ground: AkPhysicsHit; stepped: Bool; }
    record AkCharacterGround repr(C) { first: AkPhysicsHit; support: AkPhysicsHit; }

    fn ak_character_add(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld, body: USize, flags: U32,
        config: AkCharacterConfig, desired: AkVec3) -> Bool {
        if body >= len(&world.bodies) || world.bodies[body].kind != 1 || world.bodies[body].driven || flags > 3 ||
            !is_finite(config.skin) || config.skin < 0.0 ||
            !is_finite(config.step) || config.step < 0.0 || !is_finite(config.snap) || config.snap < 0.0 ||
            !is_finite(config.slope_degrees) || config.slope_degrees < 0.0 || config.slope_degrees > 89.0 ||
            !is_finite(config.speed*config.speed) || config.speed < 0.0 ||
            !is_finite(config.acceleration) || config.acceleration < 0.0 ||
            !is_finite(config.air_acceleration) || config.air_acceleration < 0.0 ||
            !is_finite(config.gravity_scale) || config.gravity_scale < 0.0 ||
            !is_finite(config.jump_speed) || config.jump_speed < 0.0 ||
            config.iterations == 0 || config.iterations > 8 || config.query_flags > 15 ||
            !ak_geo_vec_finite(desired) || !is_finite(ak_geo_length_squared(desired)) { return false; }
        let count: USize = len(&world.colliders);
        let mut collider: USize = count;
        for i in 0..count {
            let item: AkPhysicsCollider = world.colliders[i];
            if item.body != body || item.kind != 3 || (item.flags & U32(7)) != U32(1) { continue; }
            if collider != count { return false; }
            collider = i;
        }
        if collider == count { return false; }
        let hull: AkPhysicsCollider = world.colliders[collider];
        let half: F32 = hull.radius + hull.half_height;
        if hull.radius < 0.05 || half < 0.125 || config.skin > hull.radius*0.45 || config.step > half || config.snap > 2.0*half {
            return false;
        }
        for i in 0..len(&system.controllers) {
            let other: AkCharacterController = system.controllers[i];
            if other.body == body || ((other.flags & 3) == 3 && (flags & 3) == 3) { return false; }
        }
        world.bodies[body].driven = (flags & U32(1)) != 0;
        push(&mut system.controllers,AkCharacterController(body,collider,flags,config,desired,zero<AkPhysicsHit>(),0,0,0.0,0.0,zero<AkWorldPosition>()));
        return true;
    }

    fn ak_character_controlled(system: &AkCharacterSystem, world: &AkPhysicsWorld) -> USize {
        for i in 0..len(&system.controllers) {
            let c: AkCharacterController = system.controllers[i];
            if (c.flags & U32(3)) == U32(3) && ak_physics_enabled(world.bodies[c.body]) { return c.body; }
        }
        return len(&world.bodies);
    }

    fn ak_character_project(value: AkVec3, normal: AkVec3) -> AkVec3 {
        return ak_geo_subtract(value,ak_geo_scale(normal,ak_geo_dot(value,normal)));
    }

    fn ak_character_limit(value: AkVec3, maximum: F32) -> AkVec3 {
        let length: F32 = ak_geo_length(value);
        if length > maximum && length > 0.0 { return ak_geo_scale(value,maximum/length); }
        return value;
    }

    fn ak_character_context(world: &AkPhysicsWorld, controller: AkCharacterController) -> AkCharacterContext {
        let c: AkPhysicsCollider = world.colliders[controller.collider];
        let body: AkPhysicsBody = world.bodies[c.body];
        let q: AkQuat = ak_physics_collider_rotation(body,c);
        let up: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        return AkCharacterContext(c,controller.config,up,cos(controller.config.slope_degrees*0.0174532925199433));
    }

    fn ak_character_cast(world: &AkPhysicsWorld, context: AkCharacterContext, origin: AkWorldPosition,
        travel: AkVec3, stats: &mut AkCharacterStats) -> AkPhysicsCapsuleSweep {
        stats.sweeps = saturating_add(stats.sweeps,U64(1));
        let result: AkPhysicsCapsuleSweep = ak_physics_sweep_capsule(world,context.collider,origin,travel,
            context.config.query_flags,zero<AkVec3>(),0.0);
        if result.value.hit { stats.hits = saturating_add(stats.hits,U64(1)); }
        return result;
    }

    fn ak_character_probe(world: &AkPhysicsWorld, context: AkCharacterContext, origin: AkWorldPosition,
        stats: &mut AkCharacterStats) -> AkCharacterGround {
        let travel: AkVec3 = ak_geo_scale(context.up,-(context.config.snap + context.config.skin + 0.00002));
        let first: AkPhysicsHit = ak_character_cast(world,context,origin,travel,stats).value;
        if !first.hit || ak_character_walkable(context,first) { return AkCharacterGround(first,first); }
        stats.sweeps = saturating_add(stats.sweeps,U64(1));
        let support: AkPhysicsCapsuleSweep = ak_physics_sweep_capsule(world,context.collider,origin,travel,
            context.config.query_flags,context.up,context.slope);
        if support.value.hit { stats.hits = saturating_add(stats.hits,U64(1)); }
        return AkCharacterGround(first,support.value);
    }

    fn ak_character_walkable(context: AkCharacterContext, ground: AkPhysicsHit) -> Bool {
        return ground.hit && ak_geo_dot(ground.normal,context.up) >= context.slope;
    }

    fn ak_character_recover(world: &AkPhysicsWorld, context: AkCharacterContext, origin: AkWorldPosition,
        stats: &mut AkCharacterStats) -> AkWorldPosition {
        let mut position: AkWorldPosition = origin;
        for i in 0..cast<USize>(context.config.iterations) {
            let overlap: AkPhysicsCapsuleSweep = ak_character_cast(world,context,position,zero<AkVec3>(),stats);
            if !overlap.value.hit || overlap.separation >= -0.00001 { break; }
            position = ak_world_add_offset(position,ak_geo_scale(overlap.value.normal,context.config.skin-overlap.separation),1024.0);
        }
        return position;
    }

    fn ak_character_step_up(world: &AkPhysicsWorld, context: AkCharacterContext, start: AkWorldPosition, forward: AkVec3,
        stats: &mut AkCharacterStats) -> AkCharacterStep {
        if context.config.step <= 0.0 || ak_geo_length_squared(forward) <= 0.0000000001 { return zero<AkCharacterStep>(); }
        let lift: F32 = context.config.step + context.config.skin;
        let up: AkVec3 = ak_geo_scale(context.up,lift);
        let ceiling: AkPhysicsCapsuleSweep = ak_character_cast(world,context,start,up,stats);
        if ceiling.value.hit { return zero<AkCharacterStep>(); }
        let raised: AkWorldPosition = ak_world_add_offset(start,up,1024.0);
        let obstacle: AkPhysicsCapsuleSweep = ak_character_cast(world,context,raised,forward,stats);
        if obstacle.value.hit { return zero<AkCharacterStep>(); }
        let next: AkWorldPosition = ak_world_add_offset(raised,forward,1024.0);
        let descent: AkVec3 = ak_geo_scale(context.up,-(lift + context.config.snap));
        let floor_: AkPhysicsCapsuleSweep = ak_character_cast(world,context,next,descent,stats);
        if !floor_.value.hit || ak_geo_dot(floor_.value.normal,context.up) <= 0.0 { return zero<AkCharacterStep>(); }
        if !ak_character_walkable(context,floor_.value) {
            let lead: F32 = context.collider.radius*0.5;
            let ahead: AkVec3 = ak_geo_scale(ak_geo_normalize(forward,zero<AkVec3>()),lead);
            let check: AkPhysicsCapsuleSweep = ak_character_cast(world,context,next,ahead,stats);
            if check.value.hit { return zero<AkCharacterStep>(); }
            let beyond: AkWorldPosition = ak_world_add_offset(next,ahead,1024.0);
            let support: AkPhysicsCapsuleSweep = ak_character_cast(world,context,beyond,descent,stats);
            if !ak_character_walkable(context,support.value) || support.value.collider != floor_.value.collider {
                return zero<AkCharacterStep>();
            }
        }
        let offset: AkVec3 = ak_geo_add(ak_geo_scale(descent,floor_.value.time),ak_geo_scale(context.up,context.config.skin));
        let landed: AkWorldPosition = ak_world_add_offset(next,offset,1024.0);
        let rise: F32 = ak_geo_dot(ak_world_relative(landed,start,1024.0),context.up);
        if rise <= 0.00001 || rise > context.config.step + context.config.skin { return zero<AkCharacterStep>(); }
        return AkCharacterStep(landed,floor_.value,true);
    }

    fn ak_character_move(world: &AkPhysicsWorld, controller: AkCharacterController, command: AkCharacterInput, dt: F32,
        stats: &mut AkCharacterStats) -> AkCharacterMove {
        let body: AkPhysicsBody = world.bodies[controller.body];
        let context: AkCharacterContext = ak_character_context(world,controller);
        let c: AkCharacterConfig = context.config;
        let up: AkVec3 = context.up;
        let start: AkWorldPosition = ak_character_recover(world,context,body.position,stats);
        let mut ground: AkPhysicsHit = ak_character_probe(world,context,start,stats).support;
        if !ground.hit && controller.ground.hit && controller.ground.collider == len(&world.colliders) { ground = controller.ground; }
        let mut vertical: F32 = ak_geo_dot(body.velocity,up);
        let grounded: Bool = ak_character_walkable(context,ground) && ak_geo_dot(body.velocity,ground.normal) <= 0.00001;
        let mut desired: AkVec3 = controller.desired;
        if command.active && (controller.flags & U32(2)) != 0 { desired = ak_geo_scale(command.direction,c.speed); }
        let requested: AkVec3 = ak_character_limit(ak_character_project(desired,up),c.speed);
        let current: AkVec3 = ak_character_project(body.velocity,up);
        let mut acceleration: F32 = c.air_acceleration;
        if grounded { acceleration = c.acceleration; }
        let horizontal: AkVec3 = ak_geo_add(current,ak_character_limit(ak_geo_subtract(requested,current),acceleration*dt));
        let jumped: Bool = (grounded || controller.grace > 0.0) && controller.queued > 0.0 &&
            (controller.flags & U32(2)) != 0 && c.jump_speed > 0.0;
        if grounded && vertical < 0.0 { vertical = 0.0; }
        if jumped { vertical = c.jump_speed; }
        else { vertical = vertical + ak_geo_dot(world.config.gravity,up)*c.gravity_scale*dt; }
        let mut lateral: AkVec3 = horizontal;
        if grounded && !jumped { lateral = ak_character_project(horizontal,ground.normal); }
        let mut velocity: AkVec3 = ak_geo_add(lateral,ak_geo_scale(up,vertical));
        if jumped && controller.ground.hit && controller.ground.collider < len(&world.colliders) {
            let platform: USize = world.colliders[controller.ground.collider].body;
            if world.bodies[platform].kind != 0 && !world.bodies[platform].driven {
                velocity = ak_geo_add(velocity,world.bodies[platform].velocity);
            }
        }
        let mut position: AkWorldPosition = start;
        let mut remaining: AkVec3 = ak_geo_scale(velocity,dt);
        let mut collisions: U32 = 0;
        if jumped { collisions = collisions | U32(16); }
        let mut prior: AkVec3 = zero<AkVec3>();
        for i in 0..cast<USize>(c.iterations) {
            let distance: F32 = ak_geo_length(remaining);
            if distance <= 0.00001 { break; }
            let swept: AkPhysicsCapsuleSweep = ak_character_cast(world,context,position,remaining,stats);
            let hit: AkPhysicsHit = swept.value;
            if !hit.hit {
                position = ak_world_add_offset(position,remaining,1024.0);
                break;
            }
            let u: F32 = ak_geo_dot(hit.normal,up);
            let walkable: Bool = ak_character_walkable(context,hit);
            if walkable { collisions = collisions | U32(4); }
            else if u < -0.35 { collisions = collisions | U32(2); }
            else {
                collisions = collisions | U32(1);
                if grounded && !jumped {
                    let step: AkCharacterStep = ak_character_step_up(world,context,start,ak_geo_scale(horizontal,dt),stats);
                    if step.stepped {
                        position = step.position;
                        velocity = horizontal;
                        collisions = collisions | U32(12);
                        stats.steps = saturating_add(stats.steps,U64(1));
                        return AkCharacterMove(position,velocity,step.ground,1,collisions);
                    }
                }
            }
            let travel: F32 = ak_pc_max(0.0,hit.time - c.skin/distance);
            position = ak_world_add_offset(position,ak_geo_scale(remaining,travel),1024.0);
            let mut plane: AkVec3 = hit.normal;
            if !walkable && u > 0.0 { plane = ak_geo_normalize(ak_character_project(hit.normal,up),hit.normal); }
            remaining = ak_geo_scale(ak_character_project(remaining,plane),1.0-hit.time);
            if ak_geo_dot(velocity,plane) < 0.0 { velocity = ak_character_project(velocity,plane); }
            // Horizontal wall rejection prevents climbing. At a rounded lip
            // gravity still points into the real contact plane. Remove only
            // that inward component so a falling capsule slides off the edge.
            if !walkable && u > 0.0 {
                if ak_geo_dot(remaining,hit.normal) < 0.0 { remaining = ak_character_project(remaining,hit.normal); }
                if ak_geo_dot(velocity,hit.normal) < 0.0 { velocity = ak_character_project(velocity,hit.normal); }
            }
            if ak_geo_dot(remaining,prior) < -0.000001 {
                let edge: AkVec3 = ak_geo_normalize(ak_geo_cross(prior,plane),zero<AkVec3>());
                remaining = ak_geo_scale(edge,ak_geo_dot(remaining,edge));
                velocity = ak_geo_scale(edge,ak_geo_dot(velocity,edge));
            }
            prior = plane;
        }

        let final_ground: AkCharacterGround = ak_character_probe(world,context,position,stats);
        let support: AkPhysicsHit = final_ground.support;
        let mut state: U32 = 0;
        if ak_character_walkable(context,support) &&
            (!jumped && (grounded || ak_geo_dot(velocity,support.normal) <= 0.00001)) {
            let correction: F32 = c.skin - (c.snap + c.skin + 0.00002)*support.time;
            position = ak_world_add_offset(position,ak_geo_scale(up,correction),1024.0);
            velocity = ak_character_project(velocity,support.normal);
            state = 1;
            collisions = collisions | U32(4);
        } else if final_ground.first.hit && !ak_character_walkable(context,final_ground.first) &&
            ak_geo_dot(final_ground.first.normal,up) > 0.0 {
            state = 2;
        }
        return AkCharacterMove(position,velocity,final_ground.first,state,collisions);
    }

    fn ak_character_carry(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld) -> Bool {
        let active: Bool = world.query.active;
        let ok: Bool = ak_character_carry_indexed(system,world);
        if !active { ak_query_end(world); }
        return ok;
    }

    fn ak_character_carry_indexed(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld) -> Bool {
        for i in 0..len(&system.controllers) {
            let c: AkCharacterController = system.controllers[i];
            if (c.flags & U32(1)) == 0 || c.ground_state != 1 || !c.ground.hit ||
                !ak_physics_running(world.bodies[c.body]) || c.ground.collider >= len(&world.colliders) { continue; }
            let support: USize = world.colliders[c.ground.collider].body;
            if world.bodies[support].kind == 0 || world.bodies[support].driven { continue; }
            let movement: AkVec3 = ak_world_relative(world.bodies[support].position,c.support_origin,1024.0);
            let distance: F32 = ak_geo_length(movement);
            if !is_finite(distance) { return false; }
            if distance < 0.000001 { continue; }
            let origin: AkWorldPosition = world.bodies[c.body].position;
            let hull: AkPhysicsCollider = world.colliders[c.collider];
            if !world.query.active && len(&world.colliders) >= 16 { ak_query_begin(world); }
            let hit: AkPhysicsCapsuleSweep = ak_physics_sweep_except(&*world,hull,origin,movement,c.config.query_flags,
                zero<AkVec3>(),0.0,support);
            system.stats.sweeps = saturating_add(system.stats.sweeps,U64(1));
            let mut travel: F32 = 1.0;
            if hit.value.hit {
                system.stats.hits = saturating_add(system.stats.hits,U64(1));
                travel = ak_pc_max(0.0,hit.value.time-c.config.skin/distance);
                let up: AkVec3 = ak_character_context(&*world,c).up;
                let mut flag: U32 = 1;
                if ak_geo_dot(hit.value.normal,up) < -0.35 { flag = 2; }
                system.controllers[i].collisions = c.collisions | flag;
            }
            let offset: AkVec3 = ak_geo_scale(movement,travel);
            let next: AkWorldPosition = ak_world_add_offset(origin,offset,1024.0);
            if !ak_world_is_finite(next) { return false; }
            world.bodies[c.body].position = next;
            if world.query.active { ak_query_body(world,c.body); }
            system.controllers[i].ground.point = ak_world_add_offset(c.ground.point,offset,1024.0);
            system.controllers[i].support_origin = world.bodies[support].position;
        }
        return true;
    }

    fn ak_character_land(entities: &AkWorld, physics: &AkPhysicsWorld, controller: AkCharacterController,
        move_: &mut AkCharacterMove) -> Unit {
        let empty: AkCharacterField = zero<AkCharacterField>();
        ak_character_land_field(entities,physics,controller,move_,&empty);
    }

    fn ak_character_field_sample(field: &AkCharacterField, span: F32, x: F32, z: F32) -> AkTerrainPoint {
        let local: AkTerrainPoint = ak_terrain_sample(&field.height,x-cast<F32>(field.x)*span,z-cast<F32>(field.z)*span);
        if local.hit { return local; }
        for i in 0..len(&field.patches) {
            let item: &AkCharacterPatch = &field.patches[i];
            let u: F32 = x-cast<F32>(item.x)*span; let v: F32 = z-cast<F32>(item.z)*span;
            if abs(u) <= span*0.5 && abs(v) <= span*0.5 { return ak_terrain_sample(&item.height,u,v); }
        }
        return zero<AkTerrainPoint>();
    }

    fn ak_character_land_field(entities: &AkWorld, physics: &AkPhysicsWorld, controller: AkCharacterController,
        move_: &mut AkCharacterMove, field: &AkCharacterField) -> Unit {
        if (move_.collisions & U32(16)) != 0 { return; }
        let ctx: AkCharacterContext = ak_character_context(physics,controller);
        let body: AkPhysicsBody = physics.bodies[controller.body];
        let offset: AkVec3 = ak_geo_subtract(ak_geo_rotate(body.rotation,ctx.collider.center),
            ak_geo_scale(ctx.up,ctx.collider.half_height));
        let axis: AkWorldPosition = ak_world_add_offset(move_.position,offset,1024.0);
        let mut best: F32 = -ctx.config.snap;
        if move_.state != 0 { best = 0.0; }
        let mut support: AkPhysicsHit = zero<AkPhysicsHit>();
        for row in 0..len(&entities.order) {
            let ground: &AkEntity = &entities.entities[cast<USize>(entities.order[row])-1];
            if ground.terrain.cells == 0 || (ground.components & U32(17)) != 17 { continue; }
            let tr: AkEulerTransform = ground.transform.value;
            if tr.scale.x <= 0.0 || tr.scale.y <= 0.0 || tr.scale.z <= 0.0 { continue; }
            let q: AkQuat = ak_transform_quat_from_euler(tr.rotation);
            let rel: AkVec3 = ak_world_relative(axis,ak_ecs_position(ground),1024.0);
            let local: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),rel);
            let mut sample: AkTerrainPoint = zero<AkTerrainPoint>();
            if ground.terrain.streaming && field.owner.index == entities.order[row] &&
                field.owner.generation == ak_ecs_id_at(entities,row).generation && field.height.cells != 0 {
                sample = ak_character_field_sample(field,ground.terrain.span,local.x/tr.scale.x,local.z/tr.scale.z);
            } else {
                sample = ak_terrain_sample(&ground.terrain,local.x/tr.scale.x,local.z/tr.scale.z);
            }
            if !sample.hit { continue; }
            let n: AkVec3 = ak_geo_normalize(ak_geo_rotate(q,AkVec3(sample.n.x/tr.scale.x,
                sample.n.y/tr.scale.y,sample.n.z/tr.scale.z)),ctx.up);
            let slope: F32 = ak_geo_dot(n,ctx.up);
            if slope <= 0.05 { continue; }
            let distance: F32 = (local.y-sample.p.y*tr.scale.y)*ak_geo_dot(n,ak_geo_rotate(q,AkVec3(0.0,1.0,0.0)));
            let rise: F32 = (ctx.collider.radius+ctx.config.skin-distance)/slope;
            if rise < best || (rise < 0.0 && ak_geo_dot(move_.velocity,n) > 0.001 && controller.ground_state != 1) { continue; }
            best = rise;
            support = AkPhysicsHit(ak_ecs_id_at(entities,row),len(&physics.colliders),0.0,
                ak_world_add_offset(axis,ak_geo_scale(n,-distance),1024.0),n,true);
        }
        if !support.hit { return; }
        move_.position = ak_world_add_offset(move_.position,ak_geo_scale(ctx.up,best),1024.0);
        move_.ground = support;
        if ak_character_walkable(ctx,support) {
            move_.state = 1;
            move_.collisions = move_.collisions | U32(4);
            move_.velocity = ak_character_project(move_.velocity,support.normal);
        } else {
            move_.state = 2;
            if ak_geo_dot(move_.velocity,support.normal) < 0.0 { move_.velocity = ak_character_project(move_.velocity,support.normal); }
        }
    }

    fn ak_character_advance(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld, command: AkCharacterInput, dt: F32) -> Bool {
        let empty: AkWorld = zero<AkWorld>();
        return ak_character_advance_scene(system,world,command,dt,&empty);
    }

    fn ak_character_advance_scene(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld, command: AkCharacterInput,
        dt: F32, entities: &AkWorld) -> Bool {
        let active: Bool = world.query.active;
        let ok: Bool = ak_character_advance_indexed(system,world,command,dt,entities);
        if !active { ak_query_end(world); }
        return ok;
    }

    fn ak_character_advance_indexed(system: &mut AkCharacterSystem, world: &mut AkPhysicsWorld, command: AkCharacterInput,
        dt: F32, entities: &AkWorld) -> Bool {
        if !is_finite(dt) || dt <= 0.0 { return false; }
        system.stats.updated = 0;
        system.stats.grounded = 0;
        system.stats.sliding = 0;
        for i in 0..len(&system.controllers) {
            let mut c: AkCharacterController = system.controllers[i];
            if (c.flags & U32(1)) == 0 || !ak_physics_running(world.bodies[c.body]) { continue; }
            if !world.query.active && len(&world.colliders) >= 16 { ak_query_begin(world); }
            if command.active && command.jump && (c.flags & U32(2)) != 0 { c.queued = 0.14; }
            let mut moved: AkCharacterMove = ak_character_move(&*world,c,command,dt,&mut system.stats);
            ak_character_land_field(entities,&*world,c,&mut moved,&system.field);
            if len(&system.field.plants) != 0 {
                let ctx: AkCharacterContext = ak_character_context(&*world,c);
                let center: AkVec3 = ak_geo_rotate(world.bodies[c.body].rotation,ctx.collider.center);
                let axis: AkVec3 = AkVec3(0.0,ctx.collider.half_height,0.0);
                for j in 0..len(&system.field.plants) {
                    let tree: AkPlantObstacle = system.field.plants[j];
                    let delta: AkVec3 = ak_geo_add(ak_world_relative(moved.position,tree.pos,1024.0),center);
                    let limit: F32 = tree.extent+ctx.collider.half_height+ctx.collider.radius;
                    if ak_geo_length_squared(delta) >= limit*limit { continue; }
                    let sc: AkVec3 = tree.scale;
                    let radius: F32 = ak_geo_max_scalar(abs(sc.x),ak_geo_max_scalar(abs(sc.y),abs(sc.z)));
                    let mut p: AkVec3 = delta;
                    for k in tree.first..tree.first+tree.count {
                        let branch: AkPlantCapsule = system.field.branches[k];
                        let a: AkVec3 = ak_geo_rotate(tree.rotation,AkVec3(sc.x*branch.a.x,sc.y*branch.a.y,sc.z*branch.a.z));
                        let b: AkVec3 = ak_geo_rotate(tree.rotation,AkVec3(sc.x*branch.b.x,sc.y*branch.b.y,sc.z*branch.b.z));
                        let pair: AkPhysicsClosest = ak_pc_segment_pair(a,b,ak_geo_subtract(p,axis),ak_geo_add(p,axis));
                        let dir: AkVec3 = ak_geo_subtract(pair.b,pair.a);
                        let depth: F32 = ctx.collider.radius+radius*branch.radius-ak_geo_length(dir);
                        if depth <= 0.0 { continue; }
                        let normal: AkVec3 = ak_geo_normalize(dir,AkVec3(1.0,0.0,0.0));
                        p = ak_geo_add(p,ak_geo_scale(normal,depth));
                        let approach: F32 = ak_geo_dot(normal,moved.velocity);
                        if approach < 0.0 { moved.velocity = ak_geo_subtract(moved.velocity,ak_geo_scale(normal,approach)); }
                    }
                    moved.position = ak_world_add_offset(moved.position,ak_geo_subtract(p,delta),1024.0);
                }
            }
            if len(&system.field.trunks) != 0 {
                let ctx: AkCharacterContext = ak_character_context(&*world,c);
                let half: F32 = ctx.collider.radius+ctx.collider.half_height;
                let center: AkVec3 = ak_geo_rotate(world.bodies[c.body].rotation,ctx.collider.center);
                for j in 0..len(&system.field.trunks) {
                    let obstacle: AkTrunkObstacle = system.field.trunks[j];
                    let delta: AkVec3 = ak_geo_add(ak_world_relative(moved.position,obstacle.pos,1024.0),center);
                    if delta.y+half <= 0.0 || delta.y-half >= obstacle.height { continue; }
                    let r: F32 = ctx.collider.radius+obstacle.radius;
                    let d: F32 = delta.x*delta.x+delta.z*delta.z;
                    if d >= r*r { continue; }
                    let normal: AkVec3 = ak_geo_normalize(AkVec3(delta.x,0.0,delta.z),AkVec3(1.0,0.0,0.0));
                    moved.position = ak_world_add_offset(moved.position,ak_geo_scale(normal,r-sqrt(d)),1024.0);
                    let approach: F32 = ak_geo_dot(normal,moved.velocity);
                    if approach < 0.0 { moved.velocity = ak_geo_subtract(moved.velocity,ak_geo_scale(normal,approach)); }
                }
            }
            if entities.foliage.active {
                let ctx: AkCharacterContext = ak_character_context(&*world,c);
                let center: AkVec3 = ak_geo_rotate(world.bodies[c.body].rotation,ctx.collider.center);
                ak_stem_character(&entities.foliage,center,ctx.collider.half_height,ctx.collider.radius,&mut moved.position,&mut moved.velocity);
            }
            if !ak_world_is_finite(moved.position) || !ak_geo_vec_finite(moved.velocity) { return false; }
            world.bodies[c.body].position = moved.position;
            world.bodies[c.body].velocity = moved.velocity;
            if world.query.active { ak_query_body(world,c.body); }
            system.controllers[i].ground = moved.ground;
            system.controllers[i].ground_state = moved.state;
            system.controllers[i].collisions = moved.collisions;
            let mut grace: F32 = ak_pc_max(0.0,c.grace-dt);
            let mut queued: F32 = ak_pc_max(0.0,c.queued-dt);
            if (moved.collisions & U32(16)) != 0 { grace = 0.0; queued = 0.0; }
            if moved.state == 1 {
                grace = 0.10;
                if moved.ground.collider < len(&world.colliders) {
                    let platform: USize = world.colliders[moved.ground.collider].body;
                    system.controllers[i].support_origin = world.bodies[platform].position;
                }
            }
            system.controllers[i].grace = grace;
            system.controllers[i].queued = queued;
            system.stats.updated = system.stats.updated + 1;
            if moved.state == 1 { system.stats.grounded = system.stats.grounded + 1; }
            if moved.state == 2 { system.stats.sliding = system.stats.sliding + 1; }
        }
        return true;
    }
}
