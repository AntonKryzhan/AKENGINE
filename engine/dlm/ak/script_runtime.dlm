module ak.script_runtime
import ak.ballistics

native {
    fn ak_game_active(game: &AkGameState) -> Bool {
        return len(&game.nodes) != 0 || len(&game.host.instances) != 0 || len(&game.ai.minds) != 0 || game.ai.mesh.side != 0 || game.trails ||
            len(&game.pools.templates) != 0 || len(&game.damage.members) != 0 || len(&game.arsenal.members) != 0 || game.arsenal.cutting;
    }

    fn ak_scripts_open(game: &mut AkGameState, scene: &AkScene, path: Slice<U8>) -> Bool {
        if game.host.fault != 0 { return false; }
        game.trails = len(&scene.world.trails) != 0;
        game.host.fault = ak_ai_open(&mut game.ai,scene);
        if game.host.fault != 0 { return false; }
        game.host.path = ak_text_copy(path);
        ak_script_collect(&mut game.host,&scene.world);
        if len(&game.host.instances) == 0 { return true; }
        for i in 0..len(&game.host.instances) {
            let id: AkEntityId = game.host.instances[i].id;
            let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            if (e.components & U32(4)) != 0 && e.camera.primary { game.camera = id; }
        }
        let status: I32 = ak_script_poll(&mut game.host,scene,game.ticks,game.elapsed,true);
        game.host.fault = status;
        return status == 0;
    }

    fn ak_script_fault(h: &mut AkScriptHost, i: USize, phase: U32, status: I32) -> Bool {
        h.fault = status; h.failed = i; h.phase = phase; h.pause = true;
        return false;
    }

    fn ak_script_log(h: &mut AkScriptHost, tick: U64, i: USize, phase: U32, tag: U32, value: F64) -> Unit {
        h.history[cast<USize>(h.written%64)] = AkScriptTrace(tick,i,phase,tag,value);
        h.written = wrapping_add(h.written,U64(1));
    }

    fn ak_script_send(h: &mut AkScriptHost, target: AkScriptRef, event: AkMessage) -> Bool {
        if (target.index == 0) != (target.generation == 0) || len(&h.pending) >= 4096 || event.channel > 255 || !is_finite(event.value) { return false; }
        push(&mut h.pending,AkScriptPacket(target,event));
        return true;
    }

    fn ak_script_ui_text(o: &AkScriptOutput, first: USize, text: &mut Buffer<U8>) -> USize {
        let target: AkScriptRef = o.signals[first].target;
        let mut i: USize = first;
        while i < cast<USize>(o.count) {
            let s: AkScriptSignal = o.signals[i];
            if i != first && (s.channel < 270 || s.channel > 279) { break; }
            if s.channel > 279 || (i == first && s.channel >= 270) || s.target.index != target.index ||
                s.target.generation != target.generation || !is_finite(s.value) || s.value < 0.0 || s.value >= 1099511627776.0 { return 0; }
            let count: USize = cast<USize>(s.channel%10);
            for j in 0..count {
                if j < 4 { push(text,cast<U8>((s.code >> cast<U32>(j*8)) & 255)); }
                else { push(text,cast<U8>((cast<U64>(s.value) >> cast<U64>((j-4)*8)) & 255)); }
            }
            i = i+1;
        }
        if !ak_widget_utf8(slice(&*text,0,len(&*text))) { return 0; }
        return i;
    }

    fn ak_script_ui_apply(world: &mut AkWorld, o: &AkScriptOutput) -> Bool {
        return ak_script_apply_at(world,o,0.0);
    }

    fn ak_script_apply_at(world: &mut AkWorld, o: &AkScriptOutput, now: F64) -> Bool {
        let mut i: USize = 0;
        while i < cast<USize>(o.count) {
            let s: AkScriptSignal = o.signals[i];
            i = i+1;
            if s.channel <= 255 { continue; }
            if s.channel >= 420 && s.channel <= 423 { continue; }
            if s.channel >= 410 && s.channel <= 415 { continue; }
            if s.channel >= 370 && s.channel <= 401 { continue; }
            if s.channel >= 360 && s.channel <= 367 { continue; }
            if (s.channel >= 350 && s.channel <= 355) || s.channel == 320 || s.channel == 321 || (s.channel >= 330 && s.channel <= 341) { continue; }
            if s.channel >= 310 {
                if s.channel > 312 || ak_ecs_row(&*world,ak_script_entity(s.target)) == 0 { return false; }
                let state: &mut AkVfxState = &mut world.entities[cast<USize>(s.target.index)-1].fx_state;
                if s.channel == 310 { state.start = now; state.stopped = false; }
                if s.channel == 311 { state.stopped = true; }
                if s.channel != 311 { ak_trail_clear(state); }
                continue;
            }
            if s.channel >= 300 {
                push(&mut world.ai_requests,AkAiRequest(s.target.index,s.target.generation,s.channel,s.code,s.value));
                continue;
            }
            if s.channel >= 280 {
                push(&mut world.requests,AkMediaRequest(s.target.index,s.target.generation,s.channel,s.value));
                continue;
            }
            let e: &mut AkEntity = &mut world.entities[cast<USize>(s.target.index)-1];
            if s.channel == 256 {
                let v: F32 = cast<F32>(s.value);
                let value: F32 = ak_geo_max_scalar(e.widget.low,ak_geo_min_scalar(v,e.widget.high));
                if value == e.widget.value { continue; }
                e.widget.value = value;
            } else if s.channel == 257 || s.channel == 258 {
                let mask: U32 = s.channel-256;
                if (e.widget.flags & mask) == mask*s.code { continue; }
                e.widget.flags = (e.widget.flags & ~mask) | (mask*s.code);
            } else {
                let mut text: Buffer<U8> = buffer<U8>(0);
                if s.channel == 259 {
                    if !os_append_decimal(&mut text,s.value) { return false; }
                } else {
                    i = ak_script_ui_text(o,i-1,&mut text);
                    if i == 0 { return false; }
                }
                if ak_text_equal(slice(&text,0,len(&text)),slice(&e.caption,0,len(&e.caption))) { continue; }
                e.caption = move text;
            }
            world.ui_revision = wrapping_add(world.ui_revision,U64(1));
        }
        return true;
    }

    fn ak_fracture_decode(o: &AkScriptOutput, i: USize, base: AkWorldPosition, out: &mut AkStrike) -> Bool {
        if i+4 > cast<USize>(o.count) { return false; }
        let h: AkScriptSignal = o.signals[i];
        if h.channel != 420 || h.target.index == 0 || h.target.generation == 0 ||
            !is_finite(h.value) || h.value <= 0.0 || h.value > 1.0e9 { return false; }
        for k in 1..4 {
            let s: AkScriptSignal = o.signals[i+k];
            if s.channel != 420+cast<U32>(k) || s.target.index != h.target.index || s.target.generation != h.target.generation ||
                !is_finite(s.value) || abs(s.value) > 1.0e9 { return false; }
        }
        let n: AkVec3 = AkVec3(from_bits<F32>(o.signals[i+1].code),from_bits<F32>(o.signals[i+2].code),from_bits<F32>(o.signals[i+3].code));
        if !ak_geo_vec_finite(n) || abs(ak_geo_length_squared(n)-1.0) > 0.01 { return false; }
        let p: AkVec3 = AkVec3(cast<F32>(o.signals[i+1].value),cast<F32>(o.signals[i+2].value),cast<F32>(o.signals[i+3].value));
        *out = AkStrike(cast<USize>(h.code),ak_world_add_offset(base,p,1024.0),ak_geo_scale(n,-1.0),n,cast<F32>(h.value),1);
        return true;
    }

    fn ak_weapon_decode(o: &AkScriptOutput, i: USize, cmd: &mut AkWeaponCommand) -> USize {
        let sig: AkScriptSignal = o.signals[i];
        if sig.channel < 410 || sig.channel > 414 || sig.target.index == 0 || sig.target.generation == 0 ||
            !is_finite(sig.value) || abs(sig.value) > 1.0e9 { return 0; }
        cmd.id = ak_script_entity(sig.target); cmd.op = sig.channel-410;
        if cmd.op >= 2 {
            if sig.code > 10000000 || (cmd.op != 4 && sig.code != 0) || sig.value != 0.0 { return 0; }
            cmd.count = sig.code;
            return i+1;
        }
        if i+1 >= cast<USize>(o.count) { return 0; }
        let pair: AkScriptSignal = o.signals[i+1];
        if pair.channel != 415 || pair.code != 0 || pair.target.index != sig.target.index ||
            pair.target.generation != sig.target.generation || !is_finite(pair.value) || abs(pair.value) > 1.0e9 { return 0; }
        cmd.aim = AkVec3(cast<F32>(sig.value),from_bits<F32>(sig.code),cast<F32>(pair.value));
        if !ak_geo_vec_finite(cmd.aim) || ak_geo_length_squared(cmd.aim) > 1.0e18 { return 0; }
        return i+2;
    }


    fn ak_script_damage_decode(o: &AkScriptOutput, i: USize, base: AkWorldPosition, d: &mut AkDamageCommand) -> USize {
        let s: AkScriptSignal = o.signals[i];
        if !is_finite(s.value) || abs(s.value) > 1.0e9 { return 0; }
        if s.channel >= 370 && s.channel <= 377 {
            if s.code != 0 { return 0; }
            *d = ak_damage_direct(zero<AkEntityId>(),ak_script_entity(s.target),s.channel-370,cast<F32>(s.value));
            if !ak_damage_valid(*d) { return 0; }
            return i+1;
        }
        if s.channel < 380 || s.channel > 399 || i+2 >= cast<USize>(o.count) { return 0; }
        let pair: AkScriptSignal = o.signals[i+1];
        let end: AkScriptSignal = o.signals[i+2];
        if pair.channel != 400 || end.channel != 401 || !is_finite(pair.value) || abs(pair.value) > 1.0e9 ||
            !is_finite(end.value) || end.value <= 0.0 || end.value > 1.0e9 { return 0; }
        for j in i..i+3 {
            if o.signals[j].target.index != 0 || o.signals[j].target.generation != 0 { return 0; }
        }
        let offset: AkVec3 = AkVec3(cast<F32>(s.value),from_bits<F32>(s.code),cast<F32>(pair.value));
        if !ak_geo_vec_finite(offset) || ak_geo_length_squared(offset) > 1.0e18 { return 0; }
        d.center = ak_world_add_offset(base,offset,1024.0); d.radius = from_bits<F32>(end.code);
        d.kind = (s.channel-380)%5; d.linear = (s.channel-380)%10 >= 5; d.include_self = s.channel >= 390;
        d.layers = pair.code; d.amount = cast<F32>(end.value);
        if !ak_damage_valid(*d) { return 0; }
        return i+3;
    }


    fn ak_script_body_decode(o: &AkScriptOutput, i: USize, action: &mut AkBodyAction) -> USize {
        let s: AkScriptSignal = o.signals[i];
        if s.channel < 360 || s.channel > 365 || i+1 >= cast<USize>(o.count) || !is_finite(s.value) ||
            abs(s.value) > 1.0e9 || (s.target.index == 0) != (s.target.generation == 0) { return 0; }
        let tail: AkScriptSignal = o.signals[i+1];
        if tail.channel != 366 || tail.target.index != s.target.index || tail.target.generation != s.target.generation ||
            !is_finite(tail.value) || abs(tail.value) > 1.0e9 { return 0; }
        action.target = ak_script_entity(s.target);
        action.mode = s.channel-360;
        action.value = AkVec3(cast<F32>(s.value),from_bits<F32>(s.code),cast<F32>(tail.value));
        if !ak_geo_vec_finite(action.value) || ak_geo_length_squared(action.value) > 1.0e18 { return 0; }
        if action.mode < 4 {
            if tail.code != 0 { return 0; }
            return i+2;
        }
        if i+2 >= cast<USize>(o.count) { return 0; }
        let radial: AkScriptSignal = o.signals[i+2];
        if radial.channel != 367 || radial.target.index != s.target.index || radial.target.generation != s.target.generation ||
            !is_finite(radial.value) || abs(radial.value) > 1.0e9 { return 0; }
        action.radius = from_bits<F32>(radial.code); action.strength = cast<F32>(radial.value); action.layers = tail.code;
        if !is_finite(action.radius) || action.radius <= 0.0 || action.radius > 1.0e9 { return 0; }
        return i+3;
    }


    fn ak_script_output_valid(scene: &AkScene, o: &AkScriptOutput) -> Bool {
        if o.count > 8 || o.timer_mask > 15 || o.flags > 127 || !is_finite(o.sample) ||
            !ak_geo_vec_finite(o.delta) || !ak_geo_vec_finite(o.velocity) || !ak_geo_vec_finite(o.spin) ||
            !ak_geo_vec_finite(o.force) || !ak_geo_vec_finite(o.scale) ||
            ak_geo_length_squared(o.delta) > 1.0e18 || ak_geo_length_squared(o.velocity) > 1.0e18 ||
            ak_geo_length_squared(o.spin) > 1.0e18 || ak_geo_length_squared(o.force) > 1.0e30 { return false; }
        if (o.flags & U32(8)) != 0 && (abs(o.scale.x) < 0.000001 || abs(o.scale.y) < 0.000001 ||
            abs(o.scale.z) < 0.000001 || ak_geo_length_squared(o.scale) > 1.0e18) { return false; }
        let mut next: USize = 0;
        let mut queued: USize = len(&scene.world.requests);
        let mut orders: USize = len(&scene.world.ai_requests);
        for i in 0..cast<USize>(o.count) {
            if i < next { continue; }
            let signal: AkScriptSignal = o.signals[i];
            if signal.channel >= 420 && signal.channel <= 423 {
                let mut hit: AkStrike = zero<AkStrike>();
                if !ak_fracture_decode(o,i,zero<AkWorldPosition>(),&mut hit) { return false; }
                next = i+4; continue;
            }
            if signal.channel >= 410 && signal.channel <= 415 {
                let mut cmd: AkWeaponCommand = zero<AkWeaponCommand>();
                next = ak_weapon_decode(o,i,&mut cmd);
                if next == 0 { return false; }
                continue;
            }
            if signal.channel >= 370 && signal.channel <= 401 {
                let mut d: AkDamageCommand = zero<AkDamageCommand>();
                next = ak_script_damage_decode(o,i,zero<AkWorldPosition>(),&mut d);
                if next == 0 { return false; }
                continue;
            }
            if signal.channel >= 360 && signal.channel <= 367 {
                let mut action: AkBodyAction = zero<AkBodyAction>();
                next = ak_script_body_decode(o,i,&mut action);
                if next == 0 { return false; }
                continue;
            }
            if signal.channel >= 350 && signal.channel <= 355 {
                if signal.channel == 351 || !is_finite(signal.value) { return false; }
                if signal.channel == 350 {
                    if i+1 >= cast<USize>(o.count) { return false; }
                    let pair: AkScriptSignal = o.signals[i+1];
                    if pair.channel != 351 || pair.target.index != signal.target.index || pair.target.generation != signal.target.generation ||
                        !is_finite(pair.value) || !is_finite(from_bits<F32>(pair.code)) || abs(signal.value) > 1.0e9 ||
                        abs(pair.value) > 1.0e9 || abs(from_bits<F32>(pair.code)) > 1.0e9 { return false; }
                    next = i+2;
                }
                continue;
            }
            if !is_finite(signal.value) ||
                (signal.target.index == 0) != (signal.target.generation == 0) ||
                (signal.target.index != 0 && ak_ecs_row(&scene.world,ak_script_entity(signal.target)) == 0) { return false; }
            if signal.channel > 255 {
                if signal.target.index == 0 { return false; }
                let op: U32 = signal.channel;
                if op >= 330 {
                    if op > 341 { return false; }
                    if op <= 331 {
                        if signal.value < 0.0 || signal.value > 4294967295.0 || signal.value != floor(signal.value) { return false; }
                    } else if op == 341 {
                        if signal.code != 0 || signal.value < 0.05 || signal.value > 4.0 { return false; }
                    } else if signal.code != 0 || signal.value != 0.0 { return false; }
                    continue;
                }
                if op == 320 || op == 321 {
                    if signal.code > 6 || signal.value != 0.0 { return false; }
                    continue;
                }
                if op >= 310 {
                    let fx: &AkEntity = &scene.world.entities[cast<USize>(signal.target.index)-1];
                    if op > 312 || signal.code != 0 || signal.value != 0.0 ||
                        (fx.emitter.mode == 0 && fx.trail.kind == 0 && fx.decal.kind == 0) || (op == 312 && fx.trail.kind == 0) { return false; }
                    continue;
                }
                if op >= 300 {
                    orders = orders+1;
                    if orders > 4096 || op > 302 || scene.world.entities[cast<USize>(signal.target.index)-1].agent.mode == 0 { return false; }
                    if op == 300 && (signal.code >= 16 || abs(signal.value) > 1.0e12) { return false; }
                    if op == 301 && (signal.code > 1 || signal.value != 0.0) { return false; }
                    if op == 302 {
                        if signal.value < 0.0 || signal.value > 4294967295.0 || signal.value != floor(signal.value) { return false; }
                        if (signal.code == 0) != (signal.value == 0.0) ||
                            (signal.code != 0 && ak_ecs_row(&scene.world,AkEntityId(signal.code,cast<U32>(signal.value))) == 0) { return false; }
                    }
                    continue;
                }
                if op >= 280 {
                    queued = queued+1;
                    if op > 296 || queued > 4096 || signal.code != 0 { return false; }
                    if op <= 286 && len(&scene.world.entities[cast<USize>(signal.target.index)-1].clip) == 0 { return false; }
                    if (op == 285 || op >= 291) && (signal.value < 0.0 || signal.value > 8.0) { return false; }
                    if op == 286 && (signal.value < 0.125 || signal.value > 4.0) { return false; }
                    if op >= 287 && op <= 290 && (scene.world.sequence.duration == 0 || signal.value < 0.0 ||
                        signal.value*48000.0 >= cast<F64>(scene.world.sequence.duration)+0.5) { return false; }
                    continue;
                }
                let kind: U32 = scene.world.entities[cast<USize>(signal.target.index)-1].widget.kind;
                if kind == 0 || (kind == 9 && signal.channel >= 259) ||
                    (signal.channel == 256 && abs(signal.value) > 1.0e30) ||
                    ((signal.channel == 257 || signal.channel == 258) && signal.code > 1) { return false; }
                if signal.channel >= 260 {
                    let mut text: Buffer<U8> = buffer<U8>(0);
                    next = ak_script_ui_text(o,i,&mut text);
                    if next == 0 { return false; }
                }
            }
        }
        for i in 0..4 { if !is_finite(o.timers[i].value) { return false; } }
        return true;
    }

    fn ak_script_apply(scene: &mut AkScene, id: AkEntityId, o: &AkScriptOutput, dt: F32) -> Bool {
        let body: USize = ak_physics_body_slot(&scene.physics,id);
        if (o.flags & U32(2)) != 0 && body < len(&scene.physics.bodies) {
            let b: AkPhysicsBody = scene.physics.bodies[body];
            if b.driven || b.kind == 0 || !ak_physics_enabled(b) { return false; }
        }
        if (o.flags & U32(16)) != 0 && !ak_physics_force(&mut scene.physics,id,o.force) { return false; }
        if (o.flags & U32(1)) != 0 {
            let pos: AkWorldPosition = ak_world_add_offset(ak_game_position(&*scene,id),o.delta,1024.0);
            if !ak_game_set_position(scene,id,pos,false) { return false; }
            if body < len(&scene.physics.bodies) { ak_physics_wake(&mut scene.physics,body); }
        }
        if (o.flags & U32(2)) != 0 && !ak_game_drive(scene,id,o.velocity,dt,false) { return false; }
        if (o.flags & U32(4)) != 0 && !ak_game_spin(scene,id,o.spin,1.0) { return false; }
        if (o.flags & U32(8)) != 0 {
            let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
            let mut t: AkEulerTransform = e.transform.value;
            t.scale = o.scale;
            ak_ecs_set_transform(e,t);
        }
        return true;
    }

    fn ak_script_invoke(game: &mut AkGameState, scene: &mut AkScene, i: USize, phase: U32, input: AkCharacterInput,
        dt: F32, event: AkMessage) -> Bool {
        let h: &mut AkScriptHost = &mut game.host;
        if (h.instances[i].hooks & (U32(1) << phase)) == 0 || !ak_script_present(&*scene,&h.instances[i]) { return true; }
        let id: AkEntityId = h.instances[i].id;
        if phase != 6 && !ak_life_active(&scene.world.entities[cast<USize>(id.index)-1]) { return true; }
        let mut c: AkScriptContext = ak_script_context(&*scene,&h.instances[i],game.ticks,game.elapsed,phase);
        c.dt = dt; c.direction = input.direction; c.event = event;
        c.pressed = h.pressed; c.held = h.held; c.score = game.score;
        if input.jump { c.jump = 1; }
        h.instances[i].last_phase = phase;
        let mut status: I32 = 0;
        if phase != 6 && h.images[0].world_api && len(&scene.physics.colliders) >= 16 {
            // Cold reads retain the ordered scan. A second callback in this
            // phase, or a warm phase on the next tick, can use the tree.
            if !scene.physics.query.active && (h.query_warm || h.queried) { ak_query_begin(&mut scene.physics); }
            if !h.queried { status = ak_script_watch(h.images[0].run,&*scene,&mut c,&mut h.queried); }
            else { status = ak_script_dispatch(h.images[0].run,true,&*scene,&mut c); }
        } else { status = ak_script_dispatch(h.images[0].run,h.images[0].world_api,&*scene,&mut c); }
        h.calls = wrapping_add(h.calls,U64(1));
        if status != 0 { return ak_script_fault(h,i,phase,status); }
        if !ak_script_finite(c.state) || !ak_script_output_valid(&*scene,&c.output) { return ak_script_fault(h,i,phase,-27); }
        if len(&h.pending)+cast<USize>(c.output.count) > 4096 {
            let mut messages: USize = len(&h.pending);
            for j in 0..cast<USize>(c.output.count) { if c.output.signals[j].channel <= 255 { messages = messages+1; } }
            if messages > 4096 { return ak_script_fault(h,i,phase,-28); }
        }
        let mut origin: AkWorldPosition = zero<AkWorldPosition>();
        if c.output.count >= 3 { origin = ak_game_position(&*scene,id); }
        if phase != 6 && (c.output.flags & U32(31)) != 0 {
            if !ak_script_apply(scene,id,&c.output,dt) { return ak_script_fault(h,i,phase,-29); }
            h.instances[i].moved = true;
            game.changed = true;
        }
        if phase != 6 && c.output.count != 0 {
            let before: U64 = scene.world.ui_revision;
            if !ak_script_apply_at(&mut scene.world,&c.output,game.elapsed) { return ak_script_fault(h,i,phase,-27); }
            if before != scene.world.ui_revision { game.changed = true; }
        }
        h.instances[i].state = c.state;
        let match_event: Bool = phase == 4 && h.break_event && event.code == h.break_code;
        if !h.pause && (match_event || (h.break_phase == phase && h.break_instance == i) || (c.output.flags & U32(64)) != 0) {
            h.pause = true; h.hit = i+1; h.hit_phase = phase;
        }
        if phase == 4 {
            h.delivered = wrapping_add(h.delivered,U64(1));
            if match_event { ak_script_log(h,game.ticks,i,phase,event.code,event.value); }
        }
        if (c.output.flags & U32(32)) != 0 { ak_script_log(h,game.ticks,i,phase,c.output.trace,c.output.sample); }
        if phase == 6 { return true; }
        if c.output.timer_mask != 0 {
            for j in 0..4 {
                if (c.output.timer_mask & (U32(1) << cast<U32>(j))) == 0 { continue; }
                let mut timer: AkScriptTimer = c.output.timers[j];
                if timer.delay != 0 { timer.delay = saturating_add(game.ticks,timer.delay); }
                h.instances[i].timers[j] = timer;
            }
        }
        for j in 0..cast<USize>(c.output.count) {
            let s: AkScriptSignal = c.output.signals[j];
            if s.channel >= 420 && s.channel <= 423 {
                if s.channel != 420 || phase == 6 { continue; }
                let mut hit: AkStrike = zero<AkStrike>();
                if !ak_fracture_decode(&c.output,j,origin,&mut hit) { return ak_script_fault(h,i,phase,-27); }
                let target: AkEntityId = ak_script_entity(s.target);
                if ak_ecs_row(&scene.world,target) == 0 || hit.collider >= len(&scene.physics.colliders) { continue; }
                let collider: AkPhysicsCollider = scene.physics.colliders[hit.collider];
                if collider.fracture.cells != 0 && collider.body == ak_physics_body_slot(&scene.physics,target) {
                    ak_cut_queue(&mut game.arsenal,hit);
                }
                continue;
            }
            if s.channel >= 410 && s.channel <= 415 {
                if s.channel == 415 { continue; }
                let mut cmd: AkWeaponCommand = zero<AkWeaponCommand>();
                if ak_weapon_decode(&c.output,j,&mut cmd) == 0 { return ak_script_fault(h,i,phase,-27); }
                if !ak_weapon_queue(&mut game.arsenal,cmd) { return ak_script_fault(h,i,phase,-28); }
                continue;
            }
            if s.channel >= 370 && s.channel <= 401 {
                if s.channel >= 400 { continue; }
                let mut d: AkDamageCommand = zero<AkDamageCommand>();
                if ak_script_damage_decode(&c.output,j,origin,&mut d) == 0 { return ak_script_fault(h,i,phase,-27); }
                d.source = id;
                if !ak_damage_queue(&mut game.damage,d) { return ak_script_fault(h,i,phase,-28); }
                continue;
            }
            if s.channel >= 360 && s.channel <= 367 {
                if s.channel > 365 { continue; }
                if len(&game.actions.pending) >= 4096 { return ak_script_fault(h,i,phase,-28); }
                let mut action: AkBodyAction = zero<AkBodyAction>();
                if ak_script_body_decode(&c.output,j,&mut action) == 0 { return ak_script_fault(h,i,phase,-27); }
                if action.mode >= 4 { action.center = ak_world_add_offset(origin,action.value,1024.0); }
                push(&mut game.actions.pending,action);
                continue;
            }
            if s.channel >= 350 && s.channel <= 355 {
                if s.channel == 351 { continue; }
                if len(&game.pools.queue) >= 4096 { return ak_script_fault(h,i,phase,-28); }
                let mut offset: AkVec3 = zero<AkVec3>();
                if s.channel == 350 {
                    let pair: AkScriptSignal = c.output.signals[j+1];
                    offset = AkVec3(cast<F32>(s.value),from_bits<F32>(pair.code),cast<F32>(pair.value));
                }
                push(&mut game.pools.queue,AkPoolCommand(id,ak_script_entity(s.target),s.channel,s.code,offset));
                continue;
            }
            if s.channel == 341 { h.rate = s.value; }
            if s.channel >= 330 && s.channel <= 340 && (h.level_request.channel == 0 || s.channel == 340) {
                h.level_request = s;
                h.level_request.target = ak_script_ref(id);
            }
            if s.channel == 320 || s.channel == 321 { h.slot_request = 1+s.code+(s.channel-320)*7; }
            if s.channel > 255 { continue; }
            let mut msg: AkMessage = zero<AkMessage>();
            msg.kind = 1; msg.code = s.code; msg.source = ak_script_ref(id); msg.value = s.value; msg.channel = s.channel;
            if !ak_script_send(h,s.target,msg) { return ak_script_fault(h,i,phase,-28); }
        }
        return true;
    }

    // Start, contacts, messages and timers still run on the fixed clock.
    // The paired update hooks see the same accumulated active interval.
    fn ak_sim_script_dt(w: &AkWorld, id: AkEntityId, dt: F32) -> F32 {
        if w.sim_policy.mode != 2 { return dt; }
        let key: USize = ak_sim_slot(w,id);
        if key == 0 { return dt; }
        return cast<F32>(w.schedule.members[key-1].step);
    }

    fn ak_script_before(game: &mut AkGameState, scene: &mut AkScene, input: AkCharacterInput, dt: F32) -> Bool {
        if game.host.stopped || game.host.fault != 0 || len(&game.host.images) == 0 { return false; }
        let tick: U64 = game.ticks;
        let elapsed: F64 = game.elapsed;
        let old: I32 = game.host.reload_error;
        ak_script_poll(&mut game.host,&*scene,tick,elapsed,false);
        if old != game.host.reload_error && game.host.reload_error != 0 {
            os_console(utf8_bytes(ak_script_reason(game.host.reload_error)),true);
            os_console(utf8_bytes("\n"),true);
        }
        let n: USize = len(&game.host.instances);
        game.host.pause = false; game.host.hit = 0; game.host.hit_phase = 0;
        for i in 0..n {
            game.host.instances[i].moved = false;
            if !ak_life_active(&scene.world.entities[cast<USize>(game.host.instances[i].id.index)-1]) { continue; }
            if game.host.instances[i].started || !ak_region_awake(&scene.world,game.host.instances[i].id) { continue; }
            if !ak_script_invoke(game,scene,i,1,input,dt,zero<AkMessage>()) { return false; }
            game.host.instances[i].started = true;
        }
        for i in 0..n {
            if !ak_life_active(&scene.world.entities[cast<USize>(game.host.instances[i].id.index)-1]) { continue; }
            if !ak_region_awake(&scene.world,game.host.instances[i].id) {
                // Script deadlines use the global tick. Keep remaining ticks
                // constant while dormant, independently of explicit pool pauses.
                for j in 0..4 {
                    let delay: U64 = game.host.instances[i].timers[j].delay;
                    if delay != 0 { game.host.instances[i].timers[j].delay = saturating_add(delay,U64(1)); }
                }
                continue;
            }
            for j in 0..4 {
                let t: AkScriptTimer = game.host.instances[i].timers[j];
                if t.delay == 0 || t.delay > tick { continue; }
                let mut due: U64 = 0;
                if t.period != 0 { due = saturating_add(tick,t.period); }
                game.host.instances[i].timers[j].delay = due;
                let mut msg: AkMessage = zero<AkMessage>();
                msg.kind = 2; msg.code = t.code; msg.value = t.value;
                msg.source = ak_script_ref(game.host.instances[i].id);
                if !ak_script_invoke(game,scene,i,4,input,dt,msg) { return false; }
            }
            let step: F32 = ak_sim_script_dt(&scene.world,game.host.instances[i].id,dt);
            if step > 0.0 && !ak_script_invoke(game,scene,i,2,input,step,zero<AkMessage>()) { return false; }
        }
        return true;
    }

    fn ak_script_deliver(game: &mut AkGameState, scene: &mut AkScene, input: AkCharacterInput, dt: F32) -> Bool {
        let mut old: Buffer<AkScriptPacket> = move game.host.delivery;
        resize(&mut old,0);
        game.host.delivery = move game.host.pending;
        game.host.pending = move old;
        let mut budget: USize = 65536;
        for k in 0..len(&game.host.delivery) {
            let packet: AkScriptPacket = game.host.delivery[k];
            let target: AkEntityId = ak_script_entity(packet.target);
            let mut number: USize = game.host.first[cast<USize>(packet.event.channel)];
            if target.index != 0 {
                if ak_ecs_row(&scene.world,target) == 0 || cast<USize>(target.index) > len(&game.host.by_entity) { continue; }
                number = game.host.by_entity[cast<USize>(target.index)-1];
            }
            while number != 0 {
                let i: USize = number-1;
                if i >= len(&game.host.instances) { break; }
                if target.index != 0 && (game.host.instances[i].id.index != target.index ||
                    game.host.instances[i].id.generation != target.generation) { break; }
                if budget == 0 { return ak_script_fault(&mut game.host,i,4,-28); }
                budget = budget-1;
                // Direct commands may reach started actors across regions.
                // Ambient channel broadcasts do not tick the entire world.
                if ak_region_awake(&scene.world,game.host.instances[i].id) || (target.index != 0 && game.host.instances[i].started) {
                    if !ak_script_invoke(game,scene,i,4,input,dt,packet.event) { return false; }
                }
                if target.index != 0 { number = number+1; }
                else { number = game.host.instances[i].next; }
            }
        }
        return true;
    }

    fn ak_script_after(game: &mut AkGameState, scene: &mut AkScene, input: AkCharacterInput, dt: F32) -> Bool {
        for i in 0..len(&game.arsenal.events) {
            let e: AkShotEvent = game.arsenal.events[i];
            if ak_ecs_row(&scene.world,e.owner) == 0 { continue; }
            let mut msg: AkMessage = zero<AkMessage>();
            msg.kind = 15; msg.code = e.code; msg.channel = e.material; msg.value = cast<F64>(e.energy);
            msg.source = ak_script_ref(e.owner); msg.peer = ak_script_ref(e.other); msg.normal = e.normal;
            msg.point = ak_world_relative(e.point,ak_game_position(&*scene,e.owner),1024.0);
            if !ak_script_send(&mut game.host,msg.source,msg) { return ak_script_fault(&mut game.host,0,4,-28); }
        }
        for i in 0..len(&game.events) {
            let e: AkGameEvent = game.events[i];
            let mut msg: AkMessage = zero<AkMessage>();
            msg.kind = 3; msg.code = e.kind; msg.channel = e.channel; msg.value = cast<F64>(e.value);
            msg.source = ak_script_ref(e.source); msg.peer = ak_script_ref(e.actor);
            if !ak_script_send(&mut game.host,zero<AkScriptRef>(),msg) { return ak_script_fault(&mut game.host,0,4,-28); }
        }
        for i in 0..len(&scene.physics.events) {
            let e: AkPhysicsEvent = scene.physics.events[i];
            for side in 0..2 {
                if !ak_physics_listens(&scene.physics,e,side) { continue; }
                let mut id: AkEntityId = e.a;
                let mut other: AkEntityId = e.b;
                let mut normal: AkVec3 = e.normal;
                if side == 1 { id = e.b; other = e.a; normal = ak_geo_scale(normal,-1.0); }
                let slot: USize = cast<USize>(id.index);
                if slot == 0 || slot > len(&game.host.by_entity) || game.host.by_entity[slot-1] == 0 ||
                    ak_ecs_row(&scene.world,id) == 0 { continue; }
                let mut msg: AkMessage = zero<AkMessage>();
                msg.kind = 4; msg.code = e.kind; msg.source = ak_script_ref(id); msg.peer = ak_script_ref(other);
                msg.normal = normal; msg.value = cast<F64>(e.separation); msg.age = e.age;
                msg.point = ak_world_relative(e.point,ak_game_position(&*scene,id),1024.0);
                if !ak_script_send(&mut game.host,ak_script_ref(id),msg) { return ak_script_fault(&mut game.host,0,4,-28); }
            }
        }
        if !ak_script_deliver(game,scene,input,dt) { return false; }
        for i in 0..len(&game.host.instances) {
            if !ak_region_awake(&scene.world,game.host.instances[i].id) { continue; }
            let step: F32 = ak_sim_script_dt(&scene.world,game.host.instances[i].id,dt);
            if step > 0.0 && !ak_script_invoke(game,scene,i,3,input,step,zero<AkMessage>()) { return false; }
        }
        if game.host.break_tick != 0 && game.host.break_tick == game.ticks+1 { game.host.pause = true; }
        game.host.pressed = 0;
        return true;
    }

    fn ak_pool_control(scene: &mut AkScene, game: &mut AkGameState, id: AkEntityId, op: U32) -> Bool {
        if ak_ecs_row(&scene.world,id) == 0 || op < 352 || op > 355 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        let life: AkLifetime = scene.world.entities[at].life;
        if life.state == 1 || life.state == 2 || life.state == 5 { return false; }
        let member: Bool = life.source.index != 0;
        if !member && (op == 355 || !ak_pool_allowed(&*scene,id)) { return false; }
        let first: USize = ak_pool_script_first(&game.host,at);
        if op == 352 {
            if life.state != 4 { return true; }
            if scene.world.entities[at].health.response == 1 && at < len(&scene.world.vitals) &&
                scene.world.vitals[at].defeated != 0 { return false; }
            for i in first..len(&game.host.instances) {
                if game.host.instances[i].id.index != id.index { break; }
                for j in 0..4 {
                    let delay: U64 = game.host.instances[i].timers[j].delay;
                    if delay != 0 { game.host.instances[i].timers[j].delay = saturating_add(delay,game.ticks-life.paused); }
                }
            }
            scene.world.entities[at].life.state = 0;
            if member { scene.world.entities[at].life.state = 3; }
            scene.world.entities[at].life.paused = 0;
            scene.world.entities[at].life.suspended_at = 0.0;
            if scene.world.entities[at].emitter.mode != 0 {
                let start: F64 = scene.world.entities[at].fx_state.start;
                scene.world.entities[at].fx_state.start = start+(game.elapsed-life.suspended_at);
            }
            ak_pool_body_on(scene,id);
        } else if op == 353 {
            if life.state == 4 { return true; }
            ak_pool_body_off(scene,id);
            scene.world.entities[at].life.state = 4;
            scene.world.entities[at].life.paused = game.ticks;
            scene.world.entities[at].life.suspended_at = game.elapsed;
        } else {
            for i in first..len(&game.host.instances) {
                if game.host.instances[i].id.index != id.index { break; }
                if game.host.instances[i].started {
                    if !ak_script_invoke(game,scene,i,6,zero<AkCharacterInput>(),0.0,zero<AkMessage>()) { return false; }
                    game.host.instances[i].started = false;
                }
            }
            if life.state != 4 { ak_pool_body_off(scene,id); }
            scene.world.entities[at].life.paused = 0;
            scene.world.entities[at].life.suspended_at = 0.0;
            scene.world.entities[at].life.remaining = 0.0;
            scene.world.entities[at].life.state = 5;
            if member && id.generation != 4294967295 {
                let base: USize = cast<USize>(life.source.index)-1;
                if at < scene.world.entities[base].life.search { scene.world.entities[base].life.search = at; }
                scene.world.entities[at].life.state = 2;
                ak_pool_rebind(scene,&mut game.host,at,id.generation+1,true);
                game.pools.returned = wrapping_add(game.pools.returned,U64(1));
            }
        }
        game.changed = true;
        push(&mut game.pools.changed,ak_pool_id(&scene.world,at));
        return true;
    }

    fn ak_damage_notify(scene: &mut AkScene, game: &mut AkGameState) -> Bool {
        if len(&game.damage.results) > 4096 { return ak_script_fault(&mut game.host,0,4,-28); }
        for i in 0..len(&game.damage.results) {
            let e: AkDamageEvent = game.damage.results[i];
            if e.code == 5 && scene.world.entities[cast<USize>(e.target.index)-1].life.state == 4 &&
                !ak_pool_control(scene,game,e.target,352) { return false; }
            let mut msg: AkMessage = zero<AkMessage>();
            msg.kind = 13; msg.code = e.code; msg.channel = e.kind; msg.value = cast<F64>(e.amount);
            msg.source = ak_script_ref(e.source); msg.peer = ak_script_ref(e.target);
            if ak_damage_subscribed(&game.host,e.target) && !ak_script_send(&mut game.host,msg.peer,msg) {
                return ak_script_fault(&mut game.host,0,4,-28);
            }
            if e.source.index == e.target.index || !ak_damage_subscribed(&game.host,e.source) { continue; }
            msg.kind = 14;
            if !ak_script_send(&mut game.host,msg.source,msg) { return ak_script_fault(&mut game.host,0,4,-28); }
        }
        return true;
    }

    // The victim receives its final event before Stop, destruction or a pool generation change.
    fn ak_damage_finish(scene: &mut AkScene, game: &mut AkGameState) -> Bool {
        for i in 0..len(&game.damage.results) {
            let e: AkDamageEvent = game.damage.results[i];
            if e.code == 5 { push(&mut game.pools.changed,e.target); }
        }
        for i in 0..len(&game.damage.deaths) {
            let id: AkEntityId = game.damage.deaths[i];
            let p: AkHealthProfile = scene.world.entities[cast<USize>(id.index)-1].health;
            if p.pieces != 0 { ak_damage_debris(scene,game,id,p); }
            if p.response == 1 && !ak_pool_control(scene,game,id,353) { return false; }
            if p.response == 2 && !ak_pool_control(scene,game,id,354) { return false; }
        }
        resize(&mut game.damage.results,0); resize(&mut game.damage.deaths,0);
        return true;
    }


    fn ak_pool_flush(scene: &mut AkScene, game: &mut AkGameState, seconds: F64) -> Bool {
        resize(&mut game.pools.changed,0);
        for i in 0..len(&game.pools.templates) {
            let pool: AkLifetime = scene.world.entities[cast<USize>(game.pools.templates[i].index)-1].life;
            if pool.profile.lifetime == 0.0 { continue; }
            for at in pool.first..pool.first+cast<USize>(pool.profile.capacity) {
                if scene.world.entities[at].life.state != 3 || !ak_region_awake(&scene.world,ak_pool_id(&scene.world,at)) { continue; }
                if at < len(&scene.world.vitals) && scene.world.vitals[at].defeated == game.ticks+1 &&
                    scene.world.entities[at].health.response != 0 { continue; }
                let left: F64 = scene.world.entities[at].life.remaining-seconds;
                if left > 0.000000001 { scene.world.entities[at].life.remaining = left; continue; }
                let id: AkEntityId = ak_pool_id(&scene.world,at);
                if !ak_pool_control(scene,game,id,355) { return false; }
            }
        }
        if len(&game.damage.members) != 0 && !ak_damage_finish(scene,game) { return false; }
        for i in 0..len(&game.pools.queue) {
            let cmd: AkPoolCommand = game.pools.queue[i];
            if cmd.op == 350 {
                let id: AkEntityId = ak_pool_acquire(scene,game,cmd.target,cmd.offset);
                let mut msg: AkMessage = zero<AkMessage>();
                msg.kind = 12; msg.source = ak_script_ref(cmd.target); msg.peer = ak_script_ref(id); msg.code = cmd.token;
                if id.index != 0 { msg.value = 1.0; }
                else { game.pools.rejected = wrapping_add(game.pools.rejected,U64(1)); }
                if !ak_script_send(&mut game.host,ak_script_ref(cmd.owner),msg) { return ak_script_fault(&mut game.host,0,4,-28); }
            } else if !ak_pool_control(scene,game,cmd.target,cmd.op) {
                if game.host.fault != 0 { return false; }
                game.pools.rejected = wrapping_add(game.pools.rejected,U64(1));
            }
        }
        resize(&mut game.pools.queue,0);
        return true;
    }

    fn ak_scripts_close(game: &mut AkGameState, scene: &mut AkScene) -> Bool {
        if game.host.stopped { return game.host.fault == 0; }
        game.host.stopped = true;
        let n: USize = len(&game.host.instances);
        if len(&game.host.images) != 0 {
            for j in 0..n {
                let i: USize = n-1-j;
                if game.host.instances[i].started && !ak_script_invoke(game,scene,i,6,zero<AkCharacterInput>(),0.0,zero<AkMessage>()) {
                    game.host.pause = true;
                }
            }
            game.host.images = buffer<AkScriptModule>(0);
        }
        return game.host.fault == 0;
    }
}
