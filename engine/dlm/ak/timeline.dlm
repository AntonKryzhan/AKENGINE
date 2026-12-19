module ak.timeline
import ak.mixer
import ak.script_runtime

native {
    record AkMediaState repr(C) {
        mixer: AkMixer; targets: Buffer<AkEntityId>; cues: Buffer<AkEntityId>;
        cursor: U64; frames: U64; fraction: F64; running: Bool; markers: U64;
    }

    fn ak_timeline_pose(state: &AkMediaState, world: &mut AkWorld) -> Unit {
        let mut changed: Bool = false;
        for i in 0..len(&state.targets) {
            let id: AkEntityId = state.targets[i];
            if ak_ecs_row(&*world,id) == 0 { continue; }
            let e: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
            if ak_sprite_opacity_track(&*e) {
                e.sprite.opacity = cast<F32>(ak_key_sample(&e.keys,5,state.cursor,cast<F64>(e.sprite.opacity)));
                continue;
            }
            let u: AkWidget = e.widget;
            let v: AkWidget = ak_widget_pose(&e.keys,state.cursor,u);
            if u.x != v.x || u.y != v.y || u.w != v.w || u.h != v.h || u.opacity != v.opacity || u.value != v.value ||
                u.size != v.size || u.radius != v.radius || u.foreground != v.foreground || u.background != v.background {
                e.widget = v; changed = true;
            }
        }
        if changed { world.ui_revision = wrapping_add(world.ui_revision,U64(1)); }
    }

    fn ak_timeline_mark(state: &mut AkMediaState, world: &AkWorld, host: &mut AkScriptHost) -> Bool {
        for i in 0..len(&state.cues) {
            let id: AkEntityId = state.cues[i];
            if ak_ecs_row(world,id) == 0 { continue; }
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            for j in 14..17 {
                let lane: U32 = cast<U32>(j);
                let k: USize = ak_key_lower(&e.keys,lane,state.cursor);
                if k == len(&e.keys) || e.keys[k].lane != lane || e.keys[k].tick != state.cursor { continue; }
                state.markers = state.markers+1;
                if lane == 16 {
                    if len(&host.instances) == 0 { continue; }
                    let mut msg: AkMessage = zero<AkMessage>();
                    msg.kind = 8; msg.code = cast<U32>(e.keys[k].value); msg.source = ak_script_ref(id);
                    msg.value = cast<F64>(state.cursor)/48000.0; msg.channel = e.widget.channel;
                    if !ak_script_send(host,ak_script_ref(e.receiver),msg) { return false; }
                } else {
                    let source: USize = ak_mixer_source(&state.mixer,id);
                    if source == 0 { return false; }
                    if lane == 14 { ak_voice_play(&mut state.mixer,source-1,false,0); }
                    else { ak_voice_control(&mut state.mixer,source-1,1); }
                }
            }
        }
        return true;
    }

    fn ak_timeline_next(state: &AkMediaState, world: &AkWorld) -> U64 {
        let mut at: U64 = world.sequence.duration;
        for i in 0..len(&state.cues) {
            let id: AkEntityId = state.cues[i];
            if ak_ecs_row(world,id) == 0 { continue; }
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            for j in 14..17 {
                let lane: U32 = cast<U32>(j);
                let k: USize = ak_key_lower(&e.keys,lane,state.cursor+1);
                if k < len(&e.keys) && e.keys[k].lane == lane && e.keys[k].tick < at { at = e.keys[k].tick; }
            }
        }
        return at;
    }

    fn ak_media_open(state: &mut AkMediaState, world: &mut AkWorld, host: &mut AkScriptHost, source: &mut AkAssetSource) -> Bool {
        if !ak_mixer_load(&mut state.mixer,&*world,source) { return false; }
        if world.sequence.duration == 0 { return true; }
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(&*world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            let n: USize = len(&e.keys);
            if n == 0 { continue; }
            if e.keys[0].lane <= 10 { push(&mut state.targets,id); }
            if e.keys[n-1].lane >= 14 { push(&mut state.cues,id); }
        }
        state.running = (world.sequence.flags & 1) != 0;
        if !state.running { return true; }
        ak_timeline_pose(&*state,world);
        return ak_timeline_mark(state,&*world,host);
    }

    // Sum easing values at discrete sample positions [0, count) without decoding the prefix.
    fn ak_pitch_sum(curve: U32, count: U64, span: U64) -> F64 {
        if count <= 1 || curve == 0 { return 0.0; }
        let n: F64 = cast<F64>(count); let d: F64 = cast<F64>(span);
        let pair: F64 = n*(n-1.0); let d2: F64 = d*d;
        let s1: F64 = pair/(2.0*d);
        if curve == 1 { return s1; }
        let s2: F64 = pair*(2.0*n-1.0)/(6.0*d2);
        if curve == 3 { return s2; }
        if curve == 4 { return 2.0*s1-s2; }
        let s3: F64 = pair*pair/(4.0*d2*d);
        if curve == 2 { return 3.0*s2-2.0*s3; }
        let s4: F64 = s2*(3.0*pair-1.0)/(5.0*d2);
        let s5: F64 = s3*(2.0*pair-1.0)/(3.0*d2);
        return 6.0*s5-15.0*s4+10.0*s3;
    }

    fn ak_pitch_frames(keys: &Buffer<AkSequenceKey>, start: U64, tick: U64, pitch: F32) -> F64 {
        if tick <= start { return 0.0; }
        let first: USize = ak_key_lower(keys,12,0);
        if first == len(keys) || keys[first].lane != 12 { return cast<F64>(tick-start)*cast<F64>(pitch); }
        let mut result: F64 = 0.0;
        let mut cursor: U64 = start;
        if cursor < keys[first].tick {
            if tick <= keys[first].tick { return cast<F64>(tick-start)*keys[first].value; }
            result = cast<F64>(keys[first].tick-start)*keys[first].value;
            cursor = keys[first].tick;
        }
        let index: USize = ak_key_lower(keys,12,cursor+1)-1;
        for i in index..len(keys) {
            let a: AkSequenceKey = keys[i];
            if i+1 == len(keys) || keys[i+1].lane != 12 { return result+cast<F64>(tick-cursor)*a.value; }
            let b: AkSequenceKey = keys[i+1];
            let mut end: U64 = b.tick;
            if end > tick { end = tick; }
            let weight: F64 = ak_pitch_sum(a.curve,end-a.tick,b.tick-a.tick)-ak_pitch_sum(a.curve,cursor-a.tick,b.tick-a.tick);
            result = result+cast<F64>(end-cursor)*a.value+(b.value-a.value)*weight;
            cursor = end;
            if cursor == tick { break; }
        }
        return result;
    }

    fn ak_timeline_seek_to(state: &mut AkMediaState, world: &mut AkWorld, tick: U64, stop: Bool) -> Unit {
        if tick > world.sequence.duration { return; }
        state.cursor = tick;
        for i in 0..len(&state.mixer.emitters) {
            let a: AkEmitterState = state.mixer.emitters[i];
            let e: &AkEntity = &world.entities[cast<USize>(a.id.index)-1];
            let first: USize = ak_key_lower(&e.keys,14,0);
            if first == len(&e.keys) || e.keys[first].lane > 15 { continue; }
            ak_voice_control(&mut state.mixer,i,1);
            if stop { continue; }
            let start: USize = ak_key_lower(&e.keys,14,tick+1);
            let last: USize = ak_key_lower(&e.keys,15,tick+1);
            let mut began: U64 = 0;
            if start != 0 && e.keys[start-1].lane == 14 { began = e.keys[start-1].tick; }
            else if (a.sound.flags & 1) == 0 { continue; }
            if last != 0 && e.keys[last-1].lane == 15 && e.keys[last-1].tick >= began { continue; }
            let frames: F64 = ak_pitch_frames(&e.keys,began,tick,a.sound.pitch);
            ak_voice_play_at(&mut state.mixer,i,false,frames);
            if !state.running { ak_voice_control(&mut state.mixer,i,2); }
        }
        ak_timeline_pose(&*state,world);
    }

    fn ak_media_commands(state: &mut AkMediaState, world: &mut AkWorld, host: &mut AkScriptHost) -> Bool {
        for i in 0..len(&world.requests) {
            let q: AkMediaRequest = world.requests[i]; let op: U32 = q.action;
            if op < 287 {
                let n: USize = ak_mixer_source(&state.mixer,AkEntityId(q.index,q.generation));
                if n == 0 { return false; }
                if op == 280 || op == 284 { ak_voice_play(&mut state.mixer,n-1,op == 284,0); }
                if op == 281 { ak_voice_control(&mut state.mixer,n-1,4); }
                if op == 282 || op == 283 { ak_voice_control(&mut state.mixer,n-1,op-280); }
                if op == 285 { state.mixer.emitters[n-1].sound.gain = cast<F32>(q.value); }
                if op == 286 { state.mixer.emitters[n-1].sound.pitch = cast<F32>(q.value); }
            } else if op >= 291 {
                let bus: USize = cast<USize>(op-291);
                let mut b: AkBus = ak_bus_resolve(world.buses[bus]);
                b.gain = cast<F32>(q.value); world.buses[bus] = b;
            } else if op == 289 {
                ak_timeline_seek_to(state,world,cast<U64>(floor(q.value*48000.0+0.5)),false);
            } else if op == 290 {
                state.running = false; ak_timeline_seek_to(state,world,0,true);
            } else {
                if op == 287 && !state.running && (state.cursor == 0 || state.cursor == world.sequence.duration) {
                    ak_timeline_seek_to(state,world,0,true);
                    if !ak_timeline_mark(state,&*world,host) { return false; }
                }
                state.running = op == 287;
                for j in 0..len(&state.mixer.emitters) {
                    let a: AkEmitterState = state.mixer.emitters[j];
                    let e: &AkEntity = &world.entities[cast<USize>(a.id.index)-1];
                    let first: USize = ak_key_lower(&e.keys,14,0);
                    if first == len(&e.keys) || e.keys[first].lane > 15 { continue; }
                    if state.running { ak_voice_control(&mut state.mixer,j,3); }
                    else { ak_voice_control(&mut state.mixer,j,2); }
                }
            }
        }
        resize(&mut world.requests,0);
        return true;
    }

    fn ak_media_advance(state: &mut AkMediaState, world: &mut AkWorld, host: &mut AkScriptHost, camera: AkRasterCamera, seconds: F64) -> Bool {
        if len(&world.requests) != 0 && !ak_media_commands(state,world,host) { return false; }
        if !state.running && !state.mixer.record_ && len(&state.mixer.emitters) == 0 { return true; }
        if !is_finite(seconds) || seconds < 0.0 || seconds > 1.0 { return false; }
        let count: F64 = state.fraction+seconds*48000.0;
        let frames: USize = cast<USize>(floor(count+0.5));
        state.fraction = count-cast<F64>(frames);
        ak_mixer_spatial(&mut state.mixer,&*world,camera,seconds);
        ak_mixer_begin(&mut state.mixer,&*world,frames);
        let mut at: USize = 0;
        let animate: Bool = state.running;
        while at < frames {
            let mut n: USize = frames-at;
            let mut edge: Bool = false;
            if state.running {
                let distance: U64 = ak_timeline_next(&*state,&*world)-state.cursor;
                if distance <= cast<U64>(n) { n = cast<USize>(distance); edge = true; }
            }
            ak_mixer_span(&mut state.mixer,&*world,state.cursor,state.running,at,n);
            at = at+n;
            if !state.running { break; }
            state.cursor = state.cursor+cast<U64>(n);
            if !edge { continue; }
            if n != 0 && !ak_timeline_mark(state,&*world,host) { return false; }
            if state.cursor == world.sequence.duration {
                if (world.sequence.flags & 2) == 0 { state.running = false; }
                else {
                    state.cursor = 0;
                    if !ak_timeline_mark(state,&*world,host) { return false; }
                }
            }
        }
        state.frames = state.frames+cast<U64>(frames);
        if animate { ak_timeline_pose(&*state,world); }
        ak_mixer_end(&mut state.mixer,frames);
        return true;
    }
}
