module ak.savegame
import ak.simulation
import ak.timeline
import ak.controls

native {
    record AkSaveView repr(C) { time: F64; free: Bool; position: AkWorldPosition; view: AkQuat; tangent: F32; }
    record AkSaveInfo repr(C) { exists: Bool; valid: Bool; backup: Bool; ticks: U64; score: U64; seconds: F64; }

    // One little-endian schema for both directions. Never serialize native pointers or struct padding.
    fn ak_sync_u(a: &mut AkArchive, v: &mut U32) -> Unit {
        if a.reading { *v = ak_take32(a); } else { ak_put32(a,*v); }
    }
    fn ak_sync_n(a: &mut AkArchive, v: &mut U64) -> Unit {
        if a.reading { *v = ak_take64(a); } else { ak_put64(a,*v); }
    }
    fn ak_sync_f(a: &mut AkArchive, v: &mut F32) -> Unit {
        if a.reading { *v = ak_take_float(a); } else { ak_put_float(a,*v); }
    }
    fn ak_sync_d(a: &mut AkArchive, v: &mut F64) -> Unit {
        if a.reading { *v = ak_take_real(a); } else { ak_put_real(a,*v); }
    }
    fn ak_sync_b(a: &mut AkArchive, v: &mut Bool) -> Unit {
        if a.reading { *v = ak_take_flag(a); } else { ak_put_flag(a,*v); }
    }
    fn ak_sync_i(a: &mut AkArchive, v: &mut I64) -> Unit {
        if a.reading {
            if a.bad || a.at+8 > len(&a.bytes) { a.bad = true; return; }
            *v = read_le<I64>(&a.bytes,a.at); a.at = a.at+8;
        } else if ak_archive_room(a,8) { write_le<I64>(&mut a.bytes,a.at,*v); a.at = a.at+8; }
    }
    fn ak_sync_size(a: &mut AkArchive, v: &mut USize) -> Unit {
        if a.reading { *v = cast<USize>(ak_take32(a)); }
        else if *v > 4294967295 { a.bad = true; } else { ak_put32(a,cast<U32>(*v)); }
    }
    fn ak_sync_count(a: &mut AkArchive, count: USize) -> Bool {
        let mut n: USize = count; ak_sync_size(a,&mut n);
        return !a.bad && n == count;
    }
    fn ak_sync_vec(a: &mut AkArchive, v: &mut AkVec3) -> Unit {
        ak_sync_f(a,&mut v.x); ak_sync_f(a,&mut v.y); ak_sync_f(a,&mut v.z);
    }
    fn ak_sync_rot(a: &mut AkArchive, v: &mut AkQuat) -> Unit {
        ak_sync_f(a,&mut v.x); ak_sync_f(a,&mut v.y); ak_sync_f(a,&mut v.z); ak_sync_f(a,&mut v.w);
    }
    fn ak_sync_pos(a: &mut AkArchive, p: &mut AkWorldPosition) -> Unit {
        ak_sync_i(a,&mut p.cell.x); ak_sync_i(a,&mut p.cell.y); ak_sync_i(a,&mut p.cell.z);
        ak_sync_d(a,&mut p.x); ak_sync_d(a,&mut p.y); ak_sync_d(a,&mut p.z);
    }
    fn ak_sync_id(a: &mut AkArchive, id: &mut AkEntityId) -> Unit {
        ak_sync_u(a,&mut id.index); ak_sync_u(a,&mut id.generation);
    }
    fn ak_sync_ref(a: &mut AkArchive, id: &mut AkScriptRef) -> Unit {
        ak_sync_u(a,&mut id.index); ak_sync_u(a,&mut id.generation);
    }
    fn ak_sync_stereo(a: &mut AkArchive, v: &mut AkStereo) -> Unit {
        ak_sync_f(a,&mut v.left); ak_sync_f(a,&mut v.right);
    }
    fn ak_sync_text(a: &mut AkArchive, text: &mut Buffer<U8>) -> Bool {
        let mut n: USize = len(&*text);
        ak_sync_size(a,&mut n);
        if a.bad || n > 16384 { return false; }
        if a.reading {
            if n > len(&a.bytes)-a.at { return false; }
            let bytes: Slice<U8> = slice(&a.bytes,a.at,n);
            if !ak_widget_utf8(bytes) { return false; }
            *text = ak_text_copy(bytes);
        } else {
            if !ak_archive_room(a,n) { return false; }
            for i in 0..n { a.bytes[a.at+i] = text[i]; }
        }
        a.at = a.at+n;
        return true;
    }

    fn ak_sync_world(a: &mut AkArchive, w: &mut AkWorld) -> Bool {
        if !ak_sync_count(a,len(&w.order)) { return false; }
        for row in 0..len(&w.order) {
            let at: USize = cast<USize>(w.order[row])-1;
            let e: &mut AkEntity = &mut w.entities[at];
            let mut mask: U32 = e.components & 3;
            ak_sync_u(a,&mut mask);
            if mask > 3 { return false; }
            if a.reading { e.components = (e.components & ~U32(3)) | mask; e.bounds.dirty = 15; e.transform.dirty = 31; }
            if (mask & 1) != 0 {
                ak_sync_vec(a,&mut e.transform.value.position); ak_sync_vec(a,&mut e.transform.value.rotation);
                ak_sync_vec(a,&mut e.transform.value.scale);
            }
            if (mask & 2) != 0 {
                ak_sync_pos(a,&mut e.position.value); ak_sync_b(a,&mut e.position.authoritative);
            }
            if e.family.parent.index != 0 {
                ak_sync_vec(a,&mut e.family.local); ak_sync_vec(a,&mut e.family.scale);
                ak_sync_rot(a,&mut e.family.rotation); ak_sync_b(a,&mut e.family.bound);
                ak_sync_b(a,&mut e.family.moved);
            }
            if e.script.kind != 0 {
                ak_sync_d(a,&mut e.script.progress); ak_sync_u(a,&mut e.script.flags);
                if !ak_script_valid(e.script) { return false; }
            }
            if e.widget.kind != 0 {
                ak_sync_u(a,&mut e.widget.flags); ak_sync_f(a,&mut e.widget.value);
                if !ak_widget_valid(e.widget) || !ak_sync_text(a,&mut e.caption) { return false; }
            }
            if e.playback.motion.driver != 0 {
                let m: &mut AkMotion = &mut e.playback.motion;
                ak_sync_u(a,&mut m.state); ak_sync_f(a,&mut m.mix); ak_sync_d(a,&mut m.clock);
                ak_sync_d(a,&mut m.start); ak_sync_b(a,&mut m.active);
                for j in 0..5 { ak_sync_f(a,&mut m.source[j]); ak_sync_d(a,&mut m.entry[j]); }
                if !ak_motion_valid(*m) { return false; }
            }
            if e.emitter.mode != 0 || e.trail.kind != 0 {
                let fx: &mut AkVfxState = &mut e.fx_state;
                ak_sync_d(a,&mut fx.start); ak_sync_b(a,&mut fx.stopped); ak_sync_size(a,&mut fx.first);
                ak_sync_size(a,&mut fx.count);
                if a.bad || fx.count > 256 || fx.first >= 256 { return false; }
                if a.reading { resize(&mut fx.points,256); }
                for j in 0..fx.count {
                    let k: USize = (fx.first+j)%256;
                    ak_sync_pos(a,&mut fx.points[k].position); ak_sync_d(a,&mut fx.points[k].stamp);
                }
            }
            if a.bad { return false; }
        }
        return true;
    }

    fn ak_sync_physics(a: &mut AkArchive, p: &mut AkPhysicsWorld, system: &mut AkCharacterSystem) -> Bool {
        if !ak_sync_count(a,len(&p.bodies)) { return false; }
        for i in 0..len(&p.bodies) {
            let b: &mut AkPhysicsBody = &mut p.bodies[i];
            ak_sync_pos(a,&mut b.position); ak_sync_rot(a,&mut b.rotation); ak_sync_vec(a,&mut b.velocity);
            ak_sync_vec(a,&mut b.force); ak_sync_f(a,&mut b.sleep_time); ak_sync_u(a,&mut b.flags);
            ak_sync_b(a,&mut b.sleeping); ak_sync_b(a,&mut b.driven);
        }
        let mut count: USize = len(&p.cache);
        ak_sync_size(a,&mut count);
        if a.bad || count > 2000000 || (a.reading && count > (len(&a.bytes)-a.at)/100) { return false; }
        if a.reading { resize(&mut p.cache,count); }
        for i in 0..count {
            let c: &mut AkPhysicsCached = &mut p.cache[i];
            ak_sync_n(a,&mut c.key); ak_sync_pos(a,&mut c.point); ak_sync_vec(a,&mut c.normal);
            ak_sync_f(a,&mut c.separation); ak_sync_u(a,&mut c.age); ak_sync_b(a,&mut c.trigger);
            ak_sync_b(a,&mut c.touching); ak_sync_f(a,&mut c.normal_impulse); ak_sync_vec(a,&mut c.tangent_impulse);
            if ak_physics_pair_a(c.key) >= len(&p.colliders) || ak_physics_pair_b(c.key) >= len(&p.colliders) { return false; }
        }
        if !ak_sync_count(a,len(&system.controllers)) { return false; }
        for i in 0..len(&system.controllers) {
            let t: &mut AkCharacterController = &mut system.controllers[i];
            ak_sync_vec(a,&mut t.desired); ak_sync_u(a,&mut t.ground_state); ak_sync_u(a,&mut t.collisions);
            ak_sync_f(a,&mut t.grace); ak_sync_f(a,&mut t.queued); ak_sync_pos(a,&mut t.support_origin);
            ak_sync_id(a,&mut t.ground.entity); ak_sync_size(a,&mut t.ground.collider); ak_sync_f(a,&mut t.ground.time);
            ak_sync_pos(a,&mut t.ground.point); ak_sync_vec(a,&mut t.ground.normal); ak_sync_b(a,&mut t.ground.hit);
            if t.ground.collider > len(&p.colliders) { return false; }
        }
        return !a.bad;
    }

    fn ak_sync_scripts(a: &mut AkArchive, h: &mut AkScriptHost) -> Bool {
        if !ak_sync_count(a,len(&h.instances)) { return false; }
        for i in 0..len(&h.instances) {
            let x: &mut AkScriptInstance = &mut h.instances[i];
            let mut kind: U64 = x.type_id; ak_sync_n(a,&mut kind);
            if kind != x.type_id { return false; }
            ak_sync_b(a,&mut x.started); ak_sync_b(a,&mut x.moved); ak_sync_u(a,&mut x.last_phase);
            for j in 0..16 { ak_sync_d(a,&mut x.state[j]); }
            for j in 0..4 {
                ak_sync_n(a,&mut x.timers[j].delay); ak_sync_n(a,&mut x.timers[j].period);
                ak_sync_u(a,&mut x.timers[j].code); ak_sync_d(a,&mut x.timers[j].value);
            }
        }
        let mut n: USize = len(&h.pending); ak_sync_size(a,&mut n);
        if a.bad || n > 4096 { return false; }
        if a.reading { resize(&mut h.pending,n); }
        for i in 0..n {
            let packet: &mut AkScriptPacket = &mut h.pending[i];
            ak_sync_ref(a,&mut packet.target);
            ak_sync_u(a,&mut packet.event.kind); ak_sync_u(a,&mut packet.event.code);
            ak_sync_u(a,&mut packet.event.channel); ak_sync_ref(a,&mut packet.event.source);
            ak_sync_ref(a,&mut packet.event.peer); ak_sync_d(a,&mut packet.event.value);
            ak_sync_vec(a,&mut packet.event.point); ak_sync_vec(a,&mut packet.event.normal);
            ak_sync_u(a,&mut packet.event.age);
            if packet.event.channel > 255 || (packet.target.index == 0) != (packet.target.generation == 0) { return false; }
        }
        return !a.bad;
    }

    fn ak_sync_ai(a: &mut AkArchive, ai: &mut AkAiWorld, w: &AkWorld) -> Bool {
        if !ak_sync_count(a,len(&ai.minds)) { return false; }
        for i in 0..len(&ai.minds) {
            let m: &mut AkMind = &mut ai.minds[i];
            ak_sync_id(a,&mut m.target); ak_sync_b(a,&mut m.enabled); ak_sync_pos(a,&mut m.home);
            ak_sync_u(a,&mut m.status); ak_sync_size(a,&mut m.active); ak_sync_size(a,&mut m.moving);
            ak_sync_n(a,&mut m.serial); ak_sync_u(a,&mut m.random); ak_sync_n(a,&mut m.emitted);
            ak_sync_n(a,&mut m.visits);
            ak_sync_d(a,&mut m.time); ak_sync_d(a,&mut m.retry); ak_sync_f(a,&mut m.stalled); ak_sync_f(a,&mut m.speed);
            ak_sync_f(a,&mut m.stride); ak_sync_vec(a,&mut m.destination); ak_sync_vec(a,&mut m.position);
            ak_sync_vec(a,&mut m.direction); ak_sync_vec(a,&mut m.facing); ak_sync_vec(a,&mut m.velocity);
            ak_sync_b(a,&mut m.moved);
            ak_sync_f(a,&mut m.agent.speed);
            if m.target.index != 0 && ak_ecs_row(w,m.target) == 0 { return false; }
            for j in 0..16 { ak_sync_d(a,&mut m.board[j]); }
            let count: USize = len(&m.states);
            if !ak_sync_count(a,count) || m.active > count || m.moving > count { return false; }
            for j in 0..count {
                let t: &mut AkTaskState = &mut m.states[j];
                ak_sync_size(a,&mut t.resume); ak_sync_u(a,&mut t.count); ak_sync_u(a,&mut t.status);
                ak_sync_n(a,&mut t.stamp); ak_sync_d(a,&mut t.until); ak_sync_d(a,&mut t.cooldown);
                ak_sync_vec(a,&mut t.destination);
                if t.resume > count { return false; }
            }
            let mut n: USize = len(&m.route.points);
            ak_sync_size(a,&mut n);
            ak_sync_size(a,&mut m.route.cursor); ak_sync_u(a,&mut m.route.status);
            ak_sync_size(a,&mut m.route.expanded); ak_sync_f(a,&mut m.route.cost); ak_sync_f(a,&mut m.route.length);
            if a.bad || n > 1048576 || (a.reading && n > (len(&a.bytes)-a.at)/12) { return false; }
            if a.reading { resize(&mut m.route.points,n); }
            for j in 0..n { ak_sync_vec(a,&mut m.route.points[j]); }
            if a.reading && (ai.mesh.side != 0 || ai.mesh.routing.mode == 3) {
                // A save carries the task and its destination, never cache-local versions.
                // A budget wait is a pending request, independent of the tile / flow cache.
                if m.route.status != 7 || w.sim_policy.mode == 0 { m.route.status = 0; }
                m.route.method = 0; m.route.cursor = 0; m.route.length = 0.0;
                m.blocked = 0; m.field_epoch = 0; resize(&mut m.detour,0);
                resize(&mut m.route.points,0); resize(&mut m.route.tiles,0);
            }
        }
        return !a.bad;
    }

    fn ak_sync_audio(a: &mut AkArchive, media: &mut AkMediaState, w: &mut AkWorld) -> Bool {
        ak_sync_n(a,&mut media.cursor); ak_sync_n(a,&mut media.frames); ak_sync_d(a,&mut media.fraction);
        ak_sync_b(a,&mut media.running); ak_sync_n(a,&mut media.markers);
        if abs(media.fraction) > 0.50001 || media.cursor > w.sequence.duration ||
            (media.running && media.cursor == w.sequence.duration) { return false; }
        let m: &mut AkMixer = &mut media.mixer;
        ak_sync_n(a,&mut m.started); ak_sync_n(a,&mut m.stolen); ak_sync_n(a,&mut m.rejected);
        ak_sync_n(a,&mut m.limited); ak_sync_size(a,&mut m.active); ak_sync_size(a,&mut m.head);
        ak_sync_f(a,&mut m.limit);
        if !ak_sync_count(a,len(&m.emitters)) || (m.head != 0 && m.head >= len(&m.delay)) { return false; }
        for i in 0..len(&m.emitters) {
            let item: &mut AkEmitterState = &mut m.emitters[i];
            ak_sync_f(a,&mut item.distance); ak_sync_f(a,&mut item.attenuation); ak_sync_f(a,&mut item.pan);
            ak_sync_f(a,&mut item.doppler); ak_sync_f(a,&mut item.sound.gain); ak_sync_f(a,&mut item.sound.pitch);
            ak_sync_b(a,&mut item.tracked);
            if !ak_sound_valid(item.sound) { return false; }
        }
        let mut count: USize = len(&m.voices); ak_sync_size(a,&mut count);
        if a.bad || count > 128 { return false; }
        if a.reading { resize(&mut m.voices,count); }
        for i in 0..count {
            let v: &mut AkVoice = &mut m.voices[i];
            ak_sync_b(a,&mut v.active); ak_sync_b(a,&mut v.paused); ak_sync_b(a,&mut v.looped);
            ak_sync_size(a,&mut v.emitter); ak_sync_d(a,&mut v.cursor); ak_sync_n(a,&mut v.serial);
            ak_sync_stereo(a,&mut v.filter); ak_sync_stereo(a,&mut v.gain); ak_sync_size(a,&mut v.ramp);
            ak_sync_size(a,&mut v.fade);
            if v.emitter >= len(&m.emitters) || v.cursor < 0.0 || v.cursor > 1.0e12 || v.ramp > 96 || v.fade > 96 { return false; }
        }
        for i in 0..6 {
            let c: &mut AkChannelState = &mut m.strip[i];
            ak_sync_stereo(a,&mut c.filter); ak_sync_stereo(a,&mut c.peak); ak_sync_stereo(a,&mut c.rms);
            ak_sync_stereo(a,&mut c.energy); ak_sync_f(a,&mut c.envelope); ak_sync_f(a,&mut c.level);
            ak_sync_f(a,&mut c.target); ak_sync_f(a,&mut c.reduced); ak_sync_b(a,&mut c.ready);
            let mut bus: AkBus = ak_bus_resolve(w.buses[i]);
            ak_sync_f(a,&mut bus.gain);
            if !ak_bus_valid(bus) { return false; }
            if a.reading && bus.gain != ak_bus_resolve(w.buses[i]).gain { w.buses[i] = bus; }
        }
        if !ak_sync_count(a,len(&m.delay)) { return false; }
        for i in 0..len(&m.delay) { ak_sync_stereo(a,&mut m.delay[i]); }
        return !a.bad;
    }
    fn ak_sync_requests(a: &mut AkArchive, w: &mut AkWorld) -> Bool {
        let mut n: USize = len(&w.ai_requests); ak_sync_size(a,&mut n);
        if n > 4096 || a.bad { return false; }
        if a.reading { resize(&mut w.ai_requests,n); }
        for i in 0..n {
            let r: &mut AkAiRequest = &mut w.ai_requests[i];
            ak_sync_u(a,&mut r.agent); ak_sync_u(a,&mut r.generation); ak_sync_u(a,&mut r.op); ak_sync_u(a,&mut r.key);
            ak_sync_d(a,&mut r.value);
            if r.op < 300 || r.op > 302 || (r.op == 300 && r.key >= 16) ||
                (r.op == 302 && (r.value < 0.0 || r.value > 4294967295.0)) { return false; }
        }
        n = len(&w.requests); ak_sync_size(a,&mut n);
        if n > 4096 || a.bad { return false; }
        if a.reading { resize(&mut w.requests,n); }
        for i in 0..n {
            let q: &mut AkMediaRequest = &mut w.requests[i];
            ak_sync_u(a,&mut q.index); ak_sync_u(a,&mut q.generation); ak_sync_u(a,&mut q.action);
            ak_sync_d(a,&mut q.value);
            if q.action < 280 || q.action > 296 || q.value < 0.0 ||
                (q.action == 289 && q.value*48000.0 > cast<F64>(w.sequence.duration)+0.49) ||
                (q.action != 289 && q.value > 8.0) || (q.action == 286 && (q.value < 0.125 || q.value > 4.0)) { return false; }
        }
        return !a.bad;
    }

    // Optional tail. Old scenes with no lifecycle changes retain their exact AKSAVE01 layout.
    fn ak_sync_pools(a: &mut AkArchive, s: &mut AkScene, g: &mut AkGameState) -> Bool {
        if len(&g.pools.queue) != 0 { return false; }
        if len(&g.pools.templates) == 0 && len(&g.damage.members) == 0 && len(&g.arsenal.members) == 0 && len(&g.arsenal.surfaces) == 0 {
            if a.reading && a.at == len(&a.bytes) { return true; }
            if a.reading && (ak_sync_region_tag(&*a) || ak_sync_schedule_tag(&*a) ||
                (a.at+4 <= len(&a.bytes) && read_le<U32>(&a.bytes,a.at) == 0x31524756)) { return true; }
            if !a.reading {
                let mut changed: Bool = false;
                for i in 0..len(&s.world.order) {
                    if s.world.entities[cast<USize>(s.world.order[i])-1].life.state != 0 { changed = true; break; }
                }
                if !changed { return true; }
            }
        }
        let mut tag: U32 = 0x314c4f50;
        ak_sync_u(a,&mut tag);
        if tag != 0x314c4f50 || !ak_sync_count(a,len(&s.world.order)) { return false; }
        ak_sync_n(a,&mut g.pools.spawned); ak_sync_n(a,&mut g.pools.returned); ak_sync_n(a,&mut g.pools.rejected);
        for row in 0..len(&s.world.order) {
            let at: USize = cast<USize>(s.world.order[row])-1;
            let mut life: AkLifetime = s.world.entities[at].life;
            let mut generation: U32 = s.world.slots[at].generation;
            ak_sync_u(a,&mut life.state); ak_sync_u(a,&mut generation); ak_sync_u(a,&mut life.flags);
            ak_sync_n(a,&mut life.paused); ak_sync_d(a,&mut life.suspended_at); ak_sync_d(a,&mut life.remaining);
            if a.bad || generation == 0 || life.flags > 7 || life.paused > g.ticks || life.remaining < 0.0 ||
                life.suspended_at < 0.0 || life.suspended_at > g.elapsed ||
                (life.state != 4 && (life.paused != 0 || life.suspended_at != 0.0)) { return false; }
            if life.source.index != 0 {
                let p: AkPoolProfile = s.world.entities[cast<USize>(life.source.index)-1].life.profile;
                if life.state < 2 || life.state > 5 || life.remaining > cast<F64>(p.lifetime) ||
                    (life.state == 5 && generation != 4294967295) { return false; }
                if a.reading { ak_pool_rebind(s,&mut g.host,at,generation,false); }
            } else {
                if generation != s.world.slots[at].generation || life.remaining != 0.0 { return false; }
                if life.profile.capacity != 0 {
                    if life.state != 1 { return false; }
                } else if life.state != 0 {
                    if (life.state != 4 && life.state != 5) || !ak_pool_allowed(&*s,ak_pool_id(&s.world,at)) { return false; }
                }
            }
            if a.reading {
                if life.state == 1 { life.search = life.first; }
                s.world.entities[at].life = life;
                let id: AkEntityId = ak_pool_id(&s.world,at);
                let b: USize = ak_physics_body_slot(&s.physics,id);
                if b < len(&s.physics.bodies) && !ak_life_active(&s.world.entities[at]) &&
                    ak_physics_enabled(s.physics.bodies[b]) { return false; }
                if life.state == 3 || life.state == 4 { push(&mut g.pools.changed,id); }
            }
        }
        return !a.bad;
    }

    // Append only when the authored scene contains health. Commands emitted by
    // contact, event and after hooks are waiting for the next fixed step.
    fn ak_sync_damage(a: &mut AkArchive, w: &mut AkWorld, g: &mut AkGameState) -> Bool {
        let state: &mut AkDamageState = &mut g.damage;
        if len(&state.members) == 0 { return len(&state.queue) == 0; }
        let mut tag: U32 = 0x314c5448;
        ak_sync_u(a,&mut tag);
        if tag != 0x314c5448 || !ak_sync_count(a,len(&state.members)) { return false; }
        ak_sync_n(a,&mut state.hits); ak_sync_n(a,&mut state.defeated); ak_sync_n(a,&mut state.fragments);
        ak_sync_n(a,&mut state.missed); ak_sync_n(a,&mut state.rejected);
        for i in 0..len(&state.members) {
            let at: USize = state.members[i];
            let profile: AkHealthProfile = w.entities[at].health;
            let v: &mut AkVitalState = &mut w.vitals[at];
            ak_sync_f(a,&mut v.health); ak_sync_f(a,&mut v.armor); ak_sync_f(a,&mut v.cooldown);
            ak_sync_id(a,&mut v.source); ak_sync_u(a,&mut v.kind);
            ak_sync_f(a,&mut v.lost); ak_sync_f(a,&mut v.absorbed); ak_sync_f(a,&mut v.resisted);
            ak_sync_n(a,&mut v.hit); ak_sync_n(a,&mut v.defeated);
            if a.bad || v.health < 0.0 || v.health > profile.maximum || v.armor < 0.0 || v.armor > profile.armor ||
                v.cooldown < 0.0 || v.cooldown > profile.delay || v.kind > 4 || v.lost < 0.0 || v.lost > profile.maximum ||
                v.absorbed < 0.0 || v.absorbed > profile.armor || abs(v.resisted) > 1.0e9 ||
                (v.source.index == 0) != (v.source.generation == 0) || v.hit > g.ticks || v.defeated > v.hit ||
                (v.health == 0.0) != (v.defeated != 0) || (v.defeated != 0 && profile.response != 0 &&
                ak_life_active(&w.entities[at])) { return false; }
        }
        let mut count: USize = len(&state.queue);
        ak_sync_size(a,&mut count);
        if a.bad || count > 4096 { return false; }
        if a.reading { resize(&mut state.queue,count); }
        for i in 0..count {
            let d: &mut AkDamageCommand = &mut state.queue[i];
            ak_sync_id(a,&mut d.source); ak_sync_id(a,&mut d.target);
            ak_sync_u(a,&mut d.kind); ak_sync_f(a,&mut d.amount); ak_sync_pos(a,&mut d.center);
            ak_sync_f(a,&mut d.radius); ak_sync_u(a,&mut d.layers);
            ak_sync_b(a,&mut d.linear); ak_sync_b(a,&mut d.include_self);
            if a.bad || !ak_damage_valid(*d) { return false; }
        }
        return !a.bad;
    }


    fn ak_sync_arsenal(a: &mut AkArchive, s: &mut AkScene, g: &mut AkArsenal) -> Bool {
        if len(&g.members) == 0 && len(&g.surfaces) == 0 { return len(&g.commands) == 0 && len(&g.flights) == 0; }
        let mut tag: U32 = 0x314e5547;
        ak_sync_u(a,&mut tag);
        if tag != 0x314e5547 || !ak_sync_count(a,len(&g.members)) || !ak_sync_count(a,len(&g.surfaces)) { return false; }
        ak_sync_n(a,&mut g.fired); ak_sync_n(a,&mut g.hits); ak_sync_n(a,&mut g.pierced); ak_sync_n(a,&mut g.bounced);
        ak_sync_n(a,&mut g.empty); ak_sync_n(a,&mut g.reloads); ak_sync_n(a,&mut g.rejected);
        ak_sync_n(a,&mut g.casts); ak_sync_n(a,&mut g.narrow);
        for i in 0..len(&g.surfaces) {
            let b: &mut AkBarrier = &mut s.physics.colliders[g.surfaces[i]].barrier;
            ak_sync_f(a,&mut b.wear);
            if a.bad || !ak_barrier_valid(*b) { return false; }
        }
        for i in 0..len(&g.members) {
            let at: USize = g.members[i];
            let p: AkWeaponProfile = s.world.entities[at].weapon;
            let m: &mut AkMagazine = &mut s.world.magazines[at];
            ak_sync_u(a,&mut m.rounds); ak_sync_u(a,&mut m.spare); ak_sync_u(a,&mut m.burst);
            ak_sync_b(a,&mut m.held); ak_sync_vec(a,&mut m.aim); ak_sync_d(a,&mut m.timer); ak_sync_d(a,&mut m.loading);
            ak_sync_n(a,&mut m.shots); ak_sync_u(a,&mut m.last); ak_sync_u(a,&mut m.material);
            ak_sync_f(a,&mut m.distance); ak_sync_f(a,&mut m.path); ak_sync_f(a,&mut m.spent); ak_sync_f(a,&mut m.remaining);
            if a.bad || m.rounds > p.magazine || m.spare > 10000000 || m.burst > p.burst || !ak_geo_vec_finite(m.aim) ||
                ak_geo_length_squared(m.aim) > 1.0e18 || m.timer < 0.0 || m.timer > 60.0 || m.loading < 0.0 ||
                m.loading > cast<F64>(p.reload) || m.last > 3 || m.material > 40 || m.distance < 0.0 ||
                m.path < 0.0 || m.spent < 0.0 || m.remaining < 0.0 { return false; }
        }
        let mut n: USize = len(&g.commands);
        ak_sync_size(a,&mut n);
        if a.bad || n > 4096 { return false; }
        if a.reading { resize(&mut g.commands,n); }
        for i in 0..n {
            let cmd: &mut AkWeaponCommand = &mut g.commands[i];
            ak_sync_id(a,&mut cmd.id); ak_sync_u(a,&mut cmd.op); ak_sync_vec(a,&mut cmd.aim); ak_sync_u(a,&mut cmd.count);
            if a.bad || cmd.id.index == 0 || cmd.id.generation == 0 || cmd.op > 4 || cmd.count > 10000000 ||
                !ak_geo_vec_finite(cmd.aim) || ak_geo_length_squared(cmd.aim) > 1.0e18 { return false; }
        }
        n = len(&g.flights);
        ak_sync_size(a,&mut n);
        if a.bad || n > 4096 { return false; }
        if a.reading { resize(&mut g.flights,n); }
        for i in 0..n {
            let f: &mut AkFlight = &mut g.flights[i];
            ak_sync_id(a,&mut f.owner); ak_sync_pos(a,&mut f.position); ak_sync_vec(a,&mut f.velocity);
            ak_sync_f(a,&mut f.distance); ak_sync_f(a,&mut f.age);
            ak_sync_u(a,&mut f.passes); ak_sync_u(a,&mut f.bounces); ak_sync_size(a,&mut f.count);
            if a.bad || f.owner.index == 0 || f.owner.generation == 0 || cast<USize>(f.owner.index) > len(&s.world.entities) ||
                !ak_world_is_finite(f.position) || !ak_geo_vec_finite(f.velocity) || !is_finite(ak_geo_length_squared(f.velocity)) ||
                f.age < 0.0 || f.age >= 60.0 || f.count > 8 || f.count != cast<USize>(f.passes) { return false; }
            // A projectile may outlive a pooled shooter. Keep its old generation for attribution.
            let at: USize = cast<USize>(f.owner.index)-1;
            let p: AkWeaponProfile = s.world.entities[at].weapon;
            if p.rotor.length != 0.0 {
                ak_sync_vec(a,&mut f.axis); ak_sync_vec(a,&mut f.momentum); ak_sync_f(a,&mut f.kelvin);
                if a.bad || abs(ak_geo_length_squared(f.axis)-1.0) > 0.001 || !is_finite(ak_geo_length_squared(f.momentum)) ||
                    f.kelvin < 298.0 || f.kelvin > 10000.0 { return false; }
            }
            if p.magazine == 0 || p.instant != 0 || f.passes > p.passes || f.bounces > p.bounces ||
                f.distance < 0.0 || f.distance >= p.range || f.owner.generation > s.world.slots[at].generation { return false; }
            for j in 0..f.count {
                ak_sync_size(a,&mut f.inside[j]); ak_sync_u(a,&mut f.generation[j]);
                if a.bad || f.generation[j] == 0 { return false; }
                if f.inside[j] >= len(&s.physics.colliders) &&
                    (f.inside[j] < 2147483648 || !ak_forest_pending(&s.world)) { return false; }
            }
        }
        return !a.bad;
    }


    fn ak_sync_breakage(a: &mut AkArchive, s: &mut AkScene, g: &mut AkGameState) -> Bool {
        if !g.arsenal.cutting && !g.arsenal.thermo { return true; }
        let mut tag: U32 = 0x31545543;
        ak_sync_u(a,&mut tag);
        if tag != 0x31545543 { return false; }
        let mut pending: USize = len(&g.arsenal.strikes);
        ak_sync_size(a,&mut pending);
        if a.bad || pending > 4096 { return false; }
        if a.reading { resize(&mut g.arsenal.strikes,pending); }
        for i in 0..pending {
            let h: &mut AkStrike = &mut g.arsenal.strikes[i];
            ak_sync_size(a,&mut h.collider); ak_sync_pos(a,&mut h.point); ak_sync_vec(a,&mut h.direction);
            ak_sync_vec(a,&mut h.normal); ak_sync_f(a,&mut h.joules); ak_sync_u(a,&mut h.code);
            if a.bad || h.collider >= len(&s.physics.colliders) || s.physics.colliders[h.collider].fracture.cells == 0 ||
                !ak_world_is_finite(h.point) || h.code < 1 || h.code > 3 || h.joules < 0.0 ||
                ak_geo_length_squared(h.normal) > 1.01 || ak_geo_length_squared(h.direction) > 1.01 { return false; }
        }
        let mut stat: AkCutStats = g.arsenal.fracture;
        ak_sync_n(a,&mut stat.hits); ak_sync_n(a,&mut stat.removed); ak_sync_n(a,&mut stat.dents);
        ak_sync_n(a,&mut stat.shed); ak_sync_n(a,&mut stat.fallback); ak_sync_n(a,&mut stat.overflow);
        ak_sync_f(a,&mut stat.peak); ak_sync_d(a,&mut stat.heat);
        ak_sync_f(a,&mut stat.temperature); ak_sync_f(a,&mut stat.rotation);
        if stat.peak < 0.0 || stat.peak > 10000.0 || stat.heat < 0.0 || stat.temperature < 0.0 || stat.temperature > 10000.0 { return false; }
        if a.reading { g.arsenal.fracture = stat; }
        let mut count: USize = len(&s.physics.cuts);
        ak_sync_size(a,&mut count);
        if a.bad || count > 128 { return false; }
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        for i in 0..count {
            let mut slot: USize = 0;
            if !a.reading { slot = s.physics.cuts[i].collider; }
            ak_sync_size(a,&mut slot);
            if a.bad || slot >= len(&s.physics.colliders) || s.physics.colliders[slot].fracture.cells == 0 { return false; }
            if a.reading && ak_cut_attach(s,slot) != i+1 { return false; }
            let v: &mut AkCutVolume = &mut s.physics.cuts[i];
            if !ak_sync_count(a,v.nx) || !ak_sync_count(a,v.ny) || !ak_sync_count(a,v.nz) { return false; }
            ak_sync_u(a,&mut v.strikes); ak_sync_f(a,&mut v.peak); ak_sync_f(a,&mut v.clock);
            if v.clock < 0.0 || v.clock > 0.05 || v.peak < 0.0 || v.peak > 10000.0 { return false; }
            if a.reading { v.remaining = 0; }
            for j in 0..len(&v.bits_) {
                let original: U32 = v.bits_[j];
                ak_sync_u(a,&mut v.bits_[j]);
                if a.reading {
                    let mut word: U32 = v.bits_[j];
                    if (word & original) != word { return false; }
                    if word != original { ak_cut_edge(v,j); }
                    while word != 0 { word = word & (word-U32(1)); v.remaining = v.remaining+1; }
                }
            }
            if a.reading { v.dirty = v.remaining != v.initial; }
            let mut active: USize = len(&v.active);
            ak_sync_size(a,&mut active);
            if a.bad || active > v.nx*v.ny*v.nz { return false; }
            for j in 0..active {
                let mut idx: USize = 0;
                let mut q: F32 = 0.0;
                if !a.reading { idx = v.active[j]; q = v.heat[idx]; }
                ak_sync_size(a,&mut idx); ak_sync_f(a,&mut q);
                if a.bad || idx >= v.nx*v.ny*v.nz || q <= 0.0 || q > 1.0e9 { return false; }
                if a.reading {
                    if len(&v.heat) != 0 && v.heat[idx] != 0.0 { return false; }
                    ak_cut_heat(v,idx,q);
                }
            }
        }
        if a.reading { for i in 0..count { ak_cut_refresh(s,g,i,&serial); } }
        count = len(&s.world.pieces); ak_sync_size(a,&mut count);
        if a.bad || count > 1536 { return false; }
        if a.reading { resize(&mut s.world.pieces,count); }
        let mut live: USize = 0;
        let mut asleep: USize = 0;
        for i in 0..count {
            let p: &mut AkPiece = &mut s.world.pieces[i];
            ak_sync_id(a,&mut p.source); ak_sync_pos(a,&mut p.origin); ak_sync_vec(a,&mut p.velocity);
            ak_sync_rot(a,&mut p.rotation); ak_sync_vec(a,&mut p.spin); ak_sync_vec(a,&mut p.half); ak_sync_vec(a,&mut p.color);
            ak_sync_f(a,&mut p.age); ak_sync_f(a,&mut p.life); ak_sync_f(a,&mut p.bounce); ak_sync_f(a,&mut p.friction);
            ak_sync_u(a,&mut p.style); ak_sync_u(a,&mut p.flags);
            if a.bad || !ak_world_is_finite(p.origin) || p.flags > 2 || p.style == 0 || p.style > 9 ||
                p.source.index == 0 || cast<USize>(p.source.index) > len(&s.world.entities) ||
                p.age < 0.0 || p.life <= p.age || p.life > 60.0 || p.half.x <= 0.0 || p.half.y <= 0.0 || p.half.z <= 0.0 ||
                ak_geo_length_squared(p.spin) > 10000.0 || ak_geo_length_squared(p.velocity) > 1.0e18 ||
                p.bounce < 0.0 || p.bounce > 1.0 || p.friction < 0.0 { return false; }
            if p.flags != 0 {
                for j in 0..8 {
                    ak_sync_vec(a,&mut p.tips[j]);
                    if ak_geo_length_squared(p.tips[j]) > 2.0e9 { return false; }
                }
            }
            if p.flags == 1 { live = live+1; }
            if p.flags == 2 { asleep = asleep+1; }
        }
        if a.reading { g.arsenal.fracture.physical = live; g.arsenal.fracture.sleeping = asleep; }
        return live <= 96 && !a.bad;
    }

    // Optional tail. A pristine forest has no payload and older saves end here.
    fn ak_sync_forest(a: &mut AkArchive, world: &mut AkWorld) -> Bool {
        if a.reading {
            world.foliage = zero<AkFoliage>();
            if a.at == len(&a.bytes) || ak_sync_region_tag(&*a) || ak_sync_schedule_tag(&*a) { return !a.bad; }
        } else if len(&world.foliage.scars) == 0 { return true; }
        let mut marker: U32 = 0x31524756;
        let mut size: USize = len(&world.foliage.scars);
        ak_sync_u(a,&mut marker); ak_sync_size(a,&mut size); ak_sync_d(a,&mut world.foliage.seconds);
        if a.bad || marker != 0x31524756 || size == 0 || size > 65536 ||
            world.foliage.seconds < 0.0 || world.foliage.seconds > 1.0e12 { return false; }
        let mut last: U32 = 0;
        for i in 0..size {
            let mut s: AkStemScar = zero<AkStemScar>();
            if !a.reading { s = world.foliage.scars[i]; }
            let mut x: U32 = cast<U32>(cast<I64>(s.key.x)+2147483648);
            let mut z: U32 = cast<U32>(cast<I64>(s.key.z)+2147483648);
            ak_sync_u(a,&mut s.key.owner); ak_sync_u(a,&mut s.key.generation); ak_sync_u(a,&mut s.key.seed);
            ak_sync_u(a,&mut x); ak_sync_u(a,&mut z);
            s.key.x = cast<I32>(cast<I64>(x)-2147483648); s.key.z = cast<I32>(cast<I64>(z)-2147483648);
            ak_sync_u(a,&mut s.key.u); ak_sync_u(a,&mut s.key.v); ak_sync_u(a,&mut s.key.source);
            ak_sync_f(a,&mut s.damage); ak_sync_vec(a,&mut s.direction);
            ak_sync_f(a,&mut s.length); ak_sync_f(a,&mut s.angle); ak_sync_f(a,&mut s.speed);
            ak_sync_f(a,&mut s.stop); ak_sync_b(a,&mut s.settled);
            if a.bad || s.key.owner == 0 || cast<USize>(s.key.owner) > len(&world.entities) ||
                s.key.source == 0 || s.key.source > 205 || !is_finite(from_bits<F32>(s.key.u)) || !is_finite(from_bits<F32>(s.key.v)) ||
                s.damage <= 0.0 || s.damage > 1.0 { return false; }
            let at: USize = cast<USize>(s.key.owner)-1;
            if world.slots[at].row == 0 || world.slots[at].generation != s.key.generation ||
                s.key.seed != world.entities[at].terrain.seed { return false; }
            if last != s.key.owner {
                if !ak_forest_dynamics(&world.entities[at].terrain.nodes).enabled { return false; }
                last = s.key.owner;
            }
            if s.damage == 1.0 {
                if s.length < 0.05 || s.length > 100000.0 || s.stop < 0.25 || s.stop > 2.45 ||
                    s.angle < 0.0 || s.angle > s.stop || abs(s.speed) > 1024.0 ||
                    abs(ak_geo_length_squared(s.direction)-1.0) > 0.001 || abs(s.direction.y) > 0.0001 ||
                    (s.settled && (s.speed != 0.0 || s.angle != s.stop)) { return false; }
            } else if s.settled || s.length != 0.0 || s.stop != 0.0 || s.angle != 0.0 || s.speed != 0.0 { return false; }
            if a.reading {
                if ak_stem_find(&world.foliage,s.key) != 0 || ak_stem_insert(&mut world.foliage,s) == 0 { return false; }
                if s.damage == 1.0 && !s.settled { push(&mut world.foliage.falling,i); }
            }
        }
        return !a.bad;
    }

    // RGN1 carries only the previous fixed tick's latches. Source and actor
    // generations identify recycled slots, positions are never trusted from
    // this cache. Legacy saves and streaming-only scenes need no extension.
    fn ak_sync_region_tag(a: &AkArchive) -> Bool {
        return a.at+4 <= len(&a.bytes) && read_le<U32>(&a.bytes,a.at) == 0x314e4752;
    }

    fn ak_save_regions(a: &mut AkArchive, w: &AkWorld) -> Bool {
        let sim: &AkSimRegions = &w.simulation;
        if sim.stats.sources == 0 { return !a.bad; }
        ak_put32(a,0x314e4752);
        ak_put32(a,cast<U32>(len(&sim.circles)));
        for i in 0..len(&sim.circles) {
            let mut id: AkEntityId = sim.circles[i].id;
            ak_sync_id(a,&mut id);
        }
        let offset: USize = a.at;
        ak_put32(a,0);
        let mut count: U32 = 0;
        for i in 0..len(&sim.slots) {
            let slot: USize = sim.slots[i];
            if slot == 0 { continue; }
            let m: AkSimMember = sim.members[slot-1];
            if m.stamp != sim.stamp || ak_ecs_row(w,m.id) == 0 || !ak_life_active(&w.entities[i]) { continue; }
            let mut id: AkEntityId = m.id;
            ak_sync_id(a,&mut id); ak_put32(a,m.mask); ak_put_flag(a,m.pinned);
            count = count+1;
        }
        if a.bad { return false; }
        write_le<U32>(&mut a.bytes,offset,count);
        return true;
    }

    fn ak_sync_regions(a: &mut AkArchive, s: &mut AkScene) -> Bool {
        if !a.reading { return ak_save_regions(a,&s.world); }
        if a.at == len(&a.bytes) || ak_sync_schedule_tag(&*a) {
            if s.world.simulation.stats.sources != 0 { s.world.simulation = zero<AkSimRegions>(); ak_sim_bind_bodies(s); }
            return !a.bad;
        }
        if ak_take32(a) != 0x314e4752 { return false; }
        let mut sim: AkSimRegions = zero<AkSimRegions>();
        let n: USize = cast<USize>(ak_take32(a));
        if a.bad || n == 0 || n > 32 || n > len(&s.world.regions) { return false; }
        // A lifecycle command may have suspended a source after classification.
        // Match saved IDs in authored order, resample live centers on the next tick.
        let mut source: USize = 0;
        for i in 0..n {
            let mut c: AkSimCircle = zero<AkSimCircle>();
            ak_sync_id(a,&mut c.id);
            while source < len(&s.world.regions) && s.world.regions[source] != c.id.index { source = source+1; }
            if source == len(&s.world.regions) || ak_ecs_row(&s.world,c.id) == 0 ||
                (s.world.entities[cast<USize>(c.id.index)-1].region.mode & U32(10)) != 2 { return false; }
            source = source+1;
            push(&mut sim.circles,c);
        }
        sim.stamp = 1; sim.stats.sources = n;
        resize(&mut sim.slots,len(&s.world.slots));
        let count: USize = cast<USize>(ak_take32(a));
        if a.bad || count > len(&s.world.order) { return false; }
        let mut last: U32 = 0;
        for i in 0..count {
            let mut m: AkSimMember = zero<AkSimMember>();
            ak_sync_id(a,&mut m.id); m.mask = ak_take32(a); m.pinned = ak_take_flag(a); m.stamp = sim.stamp;
            if a.bad || m.id.index <= last || ak_ecs_row(&s.world,m.id) == 0 || (m.pinned && m.mask != 0) ||
                (n < 32 && (m.mask >> cast<U32>(n)) != 0) { return false; }
            let at: USize = cast<USize>(m.id.index)-1;
            if !ak_life_active(&s.world.entities[at]) { return false; }
            last = m.id.index;
            sim.slots[at] = i+1;
            push(&mut sim.members,m);
            if m.mask != 0 || m.pinned { sim.stats.active = sim.stats.active+1; }
            else { sim.stats.dormant = sim.stats.dormant+1; }
        }
        s.world.simulation = move sim;
        ak_sim_bind_bodies(s);
        return !a.bad;
    }

    // SLD1 persists scheduling decisions only. Rebuild spatial caches, queues
    // and work lists from the current scene on the first tick after restore.
    fn ak_sync_schedule_tag(a: &AkArchive) -> Bool {
        return a.at+4 <= len(&a.bytes) && read_le<U32>(&a.bytes,a.at) == 0x31444c53;
    }

    fn ak_sync_schedule_header(a: &mut AkArchive, q: &mut AkSimSchedule) -> Bool {
        let mut tag: U32 = 0x31444c53;
        ak_sync_u(a,&mut tag);
        ak_sync_n(a,&mut q.tick); ak_sync_n(a,&mut q.executed); ak_sync_n(a,&mut q.postponed);
        ak_sync_n(a,&mut q.overruns); ak_sync_n(a,&mut q.searches); ak_sync_n(a,&mut q.stalls);
        return !a.bad && tag == 0x31444c53 && q.tick <= U64(18446744073709548014);
    }

    fn ak_sync_schedule(a: &mut AkArchive, s: &mut AkScene) -> Bool {
        if a.reading && a.at == len(&a.bytes) {
            s.world.schedule = zero<AkSimSchedule>();
            return !a.bad;
        }
        let mode: U32 = s.world.sim_policy.mode;
        if mode == 0 { return !a.reading && !a.bad; }
        if mode > 2 { return false; }
        let mut q: AkSimSchedule = zero<AkSimSchedule>();
        if a.reading {
            if !ak_sync_schedule_header(a,&mut q) { return false; }
            q.policy = ak_sim_policy(s.world.sim_policy);
        } else {
            if !ak_sync_schedule_header(a,&mut s.world.schedule) { return false; }
            q.tick = s.world.schedule.tick;
        }
        let offset: USize = a.at;
        let mut count: USize = 0;
        ak_sync_size(a,&mut count);
        if a.bad { return false; }
        let mut n: USize = len(&s.world.schedule.slots);
        if a.reading {
            if count > len(&s.world.order) || (q.tick == 0 && count != 0) || len(&a.bytes)-a.at != count*44 { return false; }
            if count != 0 { resize(&mut q.slots,len(&s.world.slots)); resize(&mut q.members,count); }
            n = count;
        }
        let mut last: U32 = 0;
        for i in 0..n {
            let mut m: AkSimSlot = zero<AkSimSlot>();
            if !a.reading {
                let slot: USize = s.world.schedule.slots[i];
                if slot == 0 { continue; }
                if slot > len(&s.world.schedule.members) { return false; }
                m = s.world.schedule.members[slot-1];
                if m.stamp != q.tick || ak_ecs_row(&s.world,m.id) == 0 { continue; }
                if cast<USize>(m.id.index) != i+1 { return false; }
                if !ak_life_active(&s.world.entities[i]) { continue; }
                count = count+1;
            }
            ak_sync_id(a,&mut m.id); ak_sync_u(a,&mut m.tier); ak_sync_b(a,&mut m.pinned); ak_sync_u(a,&mut m.flags);
            ak_sync_n(a,&mut m.next); ak_sync_d(a,&mut m.pending); ak_sync_n(a,&mut m.path_since);
            if a.bad || m.id.index <= last || m.tier > 3 || (m.pinned && m.tier != 0) ||
                m.flags == 0 || m.flags > 3 || (mode == 1 && m.flags != 1) || q.tick == 0 ||
                m.next == 0 || m.next > q.tick+3600 || m.pending < 0.0 || m.pending > 1.0e12 ||
                m.path_since > q.tick || (m.flags == 2 && m.path_since != 0) { return false; }
            last = m.id.index;
            if a.reading {
                if ak_ecs_row(&s.world,m.id) == 0 { return false; }
                let at: USize = cast<USize>(m.id.index)-1;
                let e: &AkEntity = &s.world.entities[at];
                if !ak_life_active(e) || ((m.flags & 1) != 0 && e.agent.mode == 0) ||
                    ((m.flags & 2) != 0 && !ak_ecs_has_behaviour(e)) { return false; }
                m.stamp = q.tick;
                q.slots[at] = i+1;
                q.members[i] = m;
            }
        }
        if a.reading { s.world.schedule = move q; }
        else { write_le<U32>(&mut a.bytes,offset,cast<U32>(count)); }
        return true;
    }

    fn ak_sync_progress(a: &mut AkArchive, s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, view: &mut AkSaveView) -> Bool {
        ak_sync_n(a,&mut g.ticks); ak_sync_n(a,&mut g.score);
        ak_sync_d(a,&mut view.time); ak_sync_b(a,&mut view.free); ak_sync_pos(a,&mut view.position);
        ak_sync_rot(a,&mut view.view); ak_sync_f(a,&mut view.tangent);
        ak_sync_d(a,&mut g.elapsed); ak_sync_n(a,&mut g.pickups); ak_sync_n(a,&mut g.respawns);
        ak_sync_n(a,&mut g.goals);
        if view.time < 0.0 || view.time > 1.0e12 || g.elapsed < 0.0 || g.elapsed > 1.0e12 || !ak_sync_count(a,len(&g.channels)) { return false; }
        for i in 0..len(&g.channels) {
            let c: &mut AkGameChannel = &mut g.channels[i];
            ak_sync_id(a,&mut c.checkpoint); ak_sync_pos(a,&mut c.spawn); ak_sync_pos(a,&mut c.position);
            ak_sync_n(a,&mut c.score); ak_sync_b(a,&mut c.complete);
            if c.checkpoint.index != 0 && ak_ecs_row(&s.world,c.checkpoint) == 0 { return false; }
        }
        return ak_sync_world(a,&mut s.world) && ak_sync_physics(a,&mut s.physics,&mut s.characters) &&
            ak_sync_scripts(a,&mut g.host) && ak_sync_ai(a,&mut g.ai,&s.world) &&
            ak_sync_audio(a,media,&mut s.world) && ak_sync_requests(a,&mut s.world) && ak_sync_pools(a,s,g) &&
            ak_sync_damage(a,&mut s.world,g) && ak_sync_arsenal(a,s,&mut g.arsenal) && ak_sync_breakage(a,s,g) &&
            ak_sync_forest(a,&mut s.world) && ak_sync_regions(a,s) && ak_sync_schedule(a,s);
    }

    fn ak_save_write(path: Slice<U8>, key: U64, s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, view: AkSaveView) -> I32 {
        let mut a: AkArchive = ak_archive_new("AKSAVE01",key);
        let mut snapshot: AkSaveView = view;
        if !ak_sync_progress(&mut a,s,g,media,&mut snapshot) { return -85; }
        return ak_archive_write(path,&mut a,"AKSAVE01",key);
    }
    fn ak_save_scan(path: Slice<U8>, key: U64) -> AkSaveInfo {
        let file: OsRead = os_file_read(path,268435456);
        let mut info: AkSaveInfo = zero<AkSaveInfo>();
        if file.status != 0 { info.exists = os_file_size(path).status == 0; return info; }
        info.exists = true;
        if len(&file.bytes) >= 56 && ak_archive_check(&file.bytes,"AKSAVE01",key) {
            info.ticks = read_le<U64>(&file.bytes,32); info.score = read_le<U64>(&file.bytes,40);
            info.seconds = from_bits<F64>(read_le<U64>(&file.bytes,48));
            info.valid = is_finite(info.seconds) && info.seconds >= 0.0 && info.seconds <= 1.0e12;
        }
        return info;
    }
    fn ak_save_info(path: Slice<U8>, key: U64) -> AkSaveInfo {
        let info: AkSaveInfo = ak_save_scan(path,key);
        if info.valid { return info; }
        let safe: Buffer<U8> = ak_archive_backup(path);
        let mut old: AkSaveInfo = ak_save_scan(slice(&safe,0,len(&safe)),key);
        if old.valid { old.backup = true; return old; }
        return info;
    }

    // Only the original scene supplies assets, component layouts, scripts and entity IDs.
    fn ak_save_read(path: Slice<U8>, key: U64, original: Slice<U8>, source: &mut AkAssetSource,
        s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, view: &mut AkSaveView) -> I32 {
        let file: OsRead = os_file_read(path,268435456);
        if file.status != 0 { return file.status; }
        if !ak_archive_check(&file.bytes,"AKSAVE01",key) { return -83; }
        let mut a: AkArchive = AkArchive(move file.bytes,32,false,true);
        let parsed: AkSceneLoad = ak_scene_parse(original);
        if parsed.status != 0 { return -84; }
        let mut next: AkScene = move parsed.scene;
        let mut game: AkGameState = ak_scripts_start(&mut next);
        let mut mix: AkMediaState = zero<AkMediaState>();
        let mut snapshot: AkSaveView = zero<AkSaveView>();
        if !ak_scripts_open(&mut game,&next,slice(&g.host.path,0,len(&g.host.path))) ||
            !ak_media_open(&mut mix,&mut next.world,&mut game.host,source) { return -84; }
        if !ak_sync_progress(&mut a,&mut next,&mut game,&mut mix,&mut snapshot) || a.bad || a.at != len(&a.bytes) { return -85; }
        if next.world.sequence.duration != 0 { ak_timeline_pose(&mix,&mut next.world); }
        if len(&game.ai.minds) != 0 && !ak_ai_refresh(&mut game.ai,&next,game.elapsed) { return -84; }
        mix.mixer.live = media.mixer.live; mix.mixer.record_ = media.mixer.record_;
        mix.mixer.custom_gain = media.mixer.custom_gain; mix.mixer.user_gain = media.mixer.user_gain;
        ak_scripts_close(g,s);
        *s = move next; *g = move game; *media = move mix; *view = snapshot;
        return 0;
    }
    fn ak_save_load(path: Slice<U8>, key: U64, original: Slice<U8>, source: &mut AkAssetSource,
        s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, view: &mut AkSaveView) -> I32 {
        let status: I32 = ak_save_read(path,key,original,source,s,g,media,view);
        if status == 0 { return 0; }
        let safe: Buffer<U8> = ak_archive_backup(path);
        if ak_save_read(slice(&safe,0,len(&safe)),key,original,source,s,g,media,view) == 0 { return 1; }
        if status == 1 { return -83; }
        return status;
    }
}
