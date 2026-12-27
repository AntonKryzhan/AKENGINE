module ak.damage
import ak.pool

native {
    fn ak_damage_direct(from: AkEntityId, to: AkEntityId, kind: U32, amount: F32) -> AkDamageCommand {
        let mut d: AkDamageCommand = zero<AkDamageCommand>();
        d.source = from; d.target = to; d.kind = kind; d.amount = amount;
        return d;
    }

    fn ak_damage_valid(d: AkDamageCommand) -> Bool {
        if d.kind > 7 || !is_finite(d.amount) || d.amount <= 0.0 || d.amount > 1.0e9 ||
            (d.source.index == 0) != (d.source.generation == 0) || !ak_world_is_finite(d.center) { return false; }
        if d.radius == 0.0 { return d.target.index != 0 && d.target.generation != 0; }
        return d.kind <= 4 && is_finite(d.radius) && d.radius > 0.0 && d.radius <= 1.0e9 &&
            d.target.index == 0 && d.target.generation == 0 && d.layers != 0;
    }

    fn ak_damage_queue(state: &mut AkDamageState, d: AkDamageCommand) -> Bool {
        if !ak_damage_valid(d) || len(&state.queue) >= 4096 { return false; }
        if len(&state.members) == 0 { state.rejected = wrapping_add(state.rejected,U64(1)); }
        else { push(&mut state.queue,d); }
        return true;
    }

    fn ak_damage_subscribed(h: &AkScriptHost, id: AkEntityId) -> Bool {
        let index: USize = cast<USize>(id.index);
        return index != 0 && index <= len(&h.by_entity) && h.by_entity[index-1] != 0;
    }

    fn ak_damage_note(g: &mut AkGameState, d: AkDamageCommand, code: U32, amount: F32) -> Unit {
        if code != 5 && !ak_damage_subscribed(&g.host,d.source) && !ak_damage_subscribed(&g.host,d.target) { return; }
        if len(&g.damage.results) <= 4096 {
            push(&mut g.damage.results,AkDamageEvent(d.target,d.source,d.kind,code,amount));
        }
    }

    // Apply percentage resistance before spending armor. Direct damage bypasses both.
    fn ak_damage_hit(s: &mut AkScene, g: &mut AkGameState, d: AkDamageCommand) -> Bool {
        if ak_ecs_row(&s.world,d.target) == 0 { return false; }
        let at: USize = cast<USize>(d.target.index)-1;
        let e: &AkEntity = &s.world.entities[at];
        let p: AkHealthProfile = e.health;
        if p.maximum == 0.0 || at >= len(&s.world.vitals) { return false; }
        let mut v: AkVitalState = s.world.vitals[at];
        if d.kind == 7 {
            if v.health != 0.0 || v.defeated > g.ticks ||
                (!ak_life_active(e) && !(e.life.state == 4 && p.response == 1)) { return false; }
            v = ak_vital_initial(p);
            ak_damage_note(g,d,5,v.health);
        } else if !ak_life_active(e) || v.health <= 0.0 { return false; }
        else if d.kind == 5 {
            let delta: F32 = ak_pc_min(d.amount,p.maximum-v.health);
            v.health = ak_pc_min(p.maximum,v.health+delta);
            if delta > 0.0 { ak_damage_note(g,d,3,delta); }
        } else if d.kind == 6 {
            let delta: F32 = ak_pc_min(d.amount,p.armor-v.armor);
            v.armor = ak_pc_min(p.armor,v.armor+delta);
            if delta > 0.0 { ak_damage_note(g,d,4,delta); }
        } else {
            let mut effective: F32 = d.amount;
            v.absorbed = 0.0;
            if d.kind < 4 {
                effective = d.amount*(1.0-p.resistance[cast<USize>(d.kind)]/100.0);
                v.absorbed = ak_pc_min(v.armor,effective);
            }
            v.resisted = d.amount-effective;
            v.lost = ak_pc_min(v.health,effective-v.absorbed);
            v.source = d.source; v.kind = d.kind; v.hit = g.ticks+1;
            v.armor = v.armor-v.absorbed; v.health = v.health-v.lost;
            if effective > 0.0 {
                if p.regeneration > 0.0 { v.cooldown = p.delay; }
                g.damage.hits = wrapping_add(g.damage.hits,U64(1));
                ak_damage_note(g,d,0,v.lost+v.absorbed);
                if v.armor == 0.0 && v.absorbed > 0.0 { ak_damage_note(g,d,1,v.absorbed); }
                if v.health == 0.0 {
                    v.defeated = v.hit;
                    g.damage.defeated = wrapping_add(g.damage.defeated,U64(1));
                    push(&mut g.damage.deaths,d.target);
                    ak_damage_note(g,d,2,v.lost);
                }
            } else { ak_damage_note(g,d,6,d.amount); }
        }
        s.world.vitals[at] = v;
        return true;
    }

    // Union the solid collider layers once per body, including compound bodies.
    // An entity without a body belongs to the default layer.
    fn ak_damage_layers(s: &AkScene, g: &mut AkDamageState) -> Unit {
        resize(&mut g.layers,len(&s.physics.bodies));
        for i in 0..len(&g.layers) { g.layers[i] = 0; }
        for i in 0..len(&s.physics.colliders) {
            let c: AkPhysicsCollider = s.physics.colliders[i];
            if (c.flags & U32(7)) == 1 { g.layers[c.body] = g.layers[c.body] | c.layer; }
        }
    }

    fn ak_damage_radial(s: &mut AkScene, g: &mut AkGameState, d: AkDamageCommand) -> Bool {
        let mut accepted: Bool = false;
        for i in 0..len(&g.damage.members) {
            let at: USize = g.damage.members[i];
            if !ak_life_active(&s.world.entities[at]) { continue; }
            let id: AkEntityId = ak_pool_id(&s.world,at);
            if !d.include_self && d.source.index == id.index && d.source.generation == id.generation { continue; }
            let body: USize = ak_physics_body_slot(&s.physics,id);
            let mut layers: U32 = 1;
            if body < len(&s.physics.bodies) {
                if !ak_physics_enabled(s.physics.bodies[body]) { continue; }
                layers = g.damage.layers[body];
            }
            if (d.layers & layers) == 0 { continue; }
            let distance: F32 = ak_geo_length(ak_world_relative(ak_ecs_position(&s.world.entities[at]),d.center,1024.0));
            if !is_finite(distance) || distance > d.radius { continue; }
            let mut amount: F32 = d.amount;
            if d.linear { amount = amount*(1.0-distance/d.radius); }
            if amount > 0.0 && ak_damage_hit(s,g,ak_damage_direct(d.source,id,d.kind,amount)) { accepted = true; }
        }
        return accepted;
    }

    // A compound body can produce several manifolds on one landing. Use its strongest new impact.
    fn ak_damage_impacts(s: &mut AkScene, g: &mut AkGameState) -> Unit {
        let n: USize = len(&s.physics.events);
        if n == 0 { return; }
        resize(&mut g.damage.peak,len(&s.world.entities));
        for i in 0..len(&g.damage.members) { g.damage.peak[g.damage.members[i]] = 0; }
        for i in 0..n {
            let e: AkPhysicsEvent = s.physics.events[i];
            if e.kind != 0 && e.kind != 8 { continue; }
            let m: AkPhysicsMeasure = ak_physics_event_measure(&s.physics,i);
            for side in 0..2 {
                if !ak_physics_listens(&s.physics,e,side) { continue; }
                let mut id: AkEntityId = e.a;
                if side != 0 { id = e.b; }
                if ak_ecs_row(&s.world,id) == 0 { continue; }
                let at: USize = cast<USize>(id.index)-1;
                let p: AkHealthProfile = s.world.entities[at].health;
                if p.impact == 0.0 || m.impulse <= p.threshold { continue; }
                let previous: USize = g.damage.peak[at];
                if previous == 0 || m.impulse > ak_physics_event_measure(&s.physics,previous-1).impulse {
                    g.damage.peak[at] = i+1;
                }
            }
        }
        for i in 0..len(&g.damage.members) {
            let at: USize = g.damage.members[i];
            let hit: USize = g.damage.peak[at];
            if hit == 0 { continue; }
            let id: AkEntityId = ak_pool_id(&s.world,at);
            let e: AkPhysicsEvent = s.physics.events[hit-1];
            let p: AkHealthProfile = s.world.entities[at].health;
            let m: AkPhysicsMeasure = ak_physics_event_measure(&s.physics,hit-1);
            let mut other: AkEntityId = e.a;
            if other.index == id.index { other = e.b; }
            let amount: F32 = ak_pc_min(1.0e9,(m.impulse-p.threshold)*p.impact);
            if amount > 0.0 { ak_damage_hit(s,g,ak_damage_direct(other,id,0,amount)); }
        }
    }

    fn ak_damage_step(s: &mut AkScene, g: &mut AkGameState, dt: F32) -> Unit {
        resize(&mut g.damage.results,0); resize(&mut g.damage.deaths,0);
        if g.damage.regenerates {
            for i in 0..len(&g.damage.members) {
                let at: USize = g.damage.members[i];
                let p: AkHealthProfile = s.world.entities[at].health;
                if !ak_life_active(&s.world.entities[at]) || !ak_region_awake(&s.world,ak_pool_id(&s.world,at)) { continue; }
                let v: &mut AkVitalState = &mut s.world.vitals[at];
                if v.health <= 0.0 { continue; }
                let elapsed: F32 = ak_pc_max(0.0,dt-v.cooldown);
                v.cooldown = ak_pc_max(0.0,v.cooldown-dt);
                if elapsed > 0.0 && p.regeneration > 0.0 {
                    v.health = ak_pc_min(p.maximum,v.health+elapsed*p.regeneration);
                }
            }
        }
        let mut indexed: Bool = false;
        for i in 0..len(&g.damage.queue) {
            let d: AkDamageCommand = g.damage.queue[i];
            let mut accepted: Bool = false;
            if d.radius == 0.0 { accepted = ak_damage_hit(s,g,d); }
            else {
                if !indexed { ak_damage_layers(&*s,&mut g.damage); indexed = true; }
                accepted = ak_damage_radial(s,g,d);
            }
            if !accepted { g.damage.rejected = wrapping_add(g.damage.rejected,U64(1)); }
        }
        resize(&mut g.damage.queue,0);
        if g.damage.impacts { ak_damage_impacts(s,g); }
    }

    fn ak_damage_debris(s: &mut AkScene, g: &mut AkGameState, id: AkEntityId, p: AkHealthProfile) -> Unit {
        let center: AkWorldPosition = ak_game_position(&*s,id);
        let mut carrier: AkVec3 = zero<AkVec3>();
        let slot: USize = ak_physics_body_slot(&s.physics,id);
        if slot < len(&s.physics.bodies) { carrier = s.physics.bodies[slot].velocity; }
        for i in 0..cast<USize>(p.pieces) {
            let angle: F32 = 2.3999632*cast<F32>(i)+cast<F32>(id.index%97)*0.27;
            let y: F32 = (cast<F32>(i)+0.5)/cast<F32>(p.pieces);
            let r: F32 = sqrt(1.0-y*y);
            let dir: AkVec3 = AkVec3(cos(angle)*r,y,sin(angle)*r);
            let piece: AkEntityId = ak_pool_acquire_at(s,g,p.fragments,ak_world_add_offset(center,ak_geo_scale(dir,0.35),1024.0));
            if piece.index == 0 {
                g.damage.missed = wrapping_add(g.damage.missed,cast<U64>(p.pieces)-cast<U64>(i)); break;
            }
            let body: USize = ak_physics_body_slot(&s.physics,piece);
            ak_body_vector(&mut s.physics,body,3,ak_geo_add(carrier,ak_geo_scale(dir,p.speed)));
            g.damage.fragments = wrapping_add(g.damage.fragments,U64(1));
        }
    }
}
