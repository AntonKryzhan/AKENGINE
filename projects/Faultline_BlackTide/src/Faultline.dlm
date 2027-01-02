module faultline
import ak.simulation
import ak.rubble
import ak.structure
import ak.vk_structure
import ak.archive
import ak.asset_render
import ak.input
import ak.controls
import ak.frame_wait
import ak.profile_view
import ak.vk_window
import ak.vk_render
import ak.sound_device
import ak.install_os
import std.native_os

native {
    record FtSquadUnit repr(C) {
        id: USize; anchor: USize; body: USize; rig: Array<USize,9>; stage: USize; style: USize;
        spawn: AkVec3; pos: AkVec3; last: AkVec3; speed: F32; cycle: F32; size: F32;
        sight: Bool; awake: Bool; visible: Bool; alerted: USize; side: F32; wait: USize;
        burst: USize; yaw: F32; pitch: F32; fall: USize; kick: F32; stagger: F32; strafe: USize;
    }
    record FtBox repr(C) { at: USize; body: USize; extras: Array<USize,3>; pos: AkVec3; spent: Bool; }
    record FtProgress repr(C) {
        stage: USize; boxes: U32; fuel: U32; removed: Array<U32,16>;
        shots: U64; hits: U64; deaths: USize; time: U64;
    }
    record FtOp repr(C) {
        enemy: Array<FtSquadUnit,19>; player: USize; lens: USize; lamp: USize;
        fuel: Array<FtBox,8>; boxes: Array<FtBox,6>; panel: Array<USize,4>; display: Array<USize,4>;
        active: USize; remaining: USize; kills: USize; stage: USize; age: USize; hold: USize;
        target: AkVec3; task: USize; action: Bool; wounded: F32; pain: F32; flash: USize; flashKind: USize;
        locked: Bool; health: F32; armor: F32; identified: USize; destroyed: USize; outcome: USize;
        rng: U32; grid: Buffer<U32>; open: Buffer<USize>; route: USize; steering: USize;
        check_: FtProgress; clock: U64; hits: U64; shots: U64; incoming: U64; hostileHits: U64;
        cutter: USize; gull: Array<USize,6>; spark: USize; rescue: USize; depart: USize;
        live: Bool; saved: Bool; key: U64; saveFile: Buffer<U8>;
    }

    record FtMember repr(C) {
        at: USize; body: USize; col: USize; links: Array<USize,4>; minimum: USize;
        strength: F32; capacity: F32; delay: F32; spin: AkVec3; push_: AkVec3;
        state: U32; time: F32; previous: AkVec3; profile: U32;
    }
    record FtTrim repr(C) { at: USize; parent: USize; local: AkVec3; facing: AkQuat; }
    record FtInput repr(C) {
        interact: Bool; fire: Bool; reload: Bool; aim: Bool; jump: Bool; run: Bool; select_: USize;
        right: F32; forward: F32; dx: F32; dy: F32;
    }
    record FtAudio repr(C) {
        pan: F32; remote: F32; radio: F32; tones: Array<F32,8>; seed: U32; low: F32; wind: F32; phase: F32; muted: Bool;
        output: AkOutput; pcm: Buffer<U8>;
    }
    record FtState repr(C) {
        frame: AkStructure; parts: Buffer<FtMember>; trim: Buffer<FtTrim>; map_: Buffer<USize>;
        body: USize; controller: USize; ar: USize; rpg: USize; flash: USize; firelight: USize;
        rifles: Array<USize,2>; fx: Array<USize,44>; cycle: Array<USize,7>;
        yaw: F32; pitch: F32; selected: USize; scope: F32; recoil: F32; shift: F32; hit: F32;
        stride: F32; walking: F32; shake: F32; burn: F32; rng: U32; ticks: U64;
        broken: USize; detached: USize; blast: USize; total: USize; hitcount: USize;
        slow: Bool; hud: Bool; fps: USize; sim_hz: U64;
        op: FtOp; audio: FtAudio;
    }
    fn ft_error(msg: Utf8) -> I32 { os_console(utf8_bytes(msg),true); return 1; }
    fn ft_num(label: Utf8, n: U64) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(label));
        ak_text_unsigned(&mut line,n); os_console(slice(&line,0,len(&line)),false);
    }
    fn ft_rand(seed: &mut U32) -> F32 { return (ak_shot_random(seed)-0.5)*2.0; }
    fn ft_tag(s: Slice<U8>, start: USize) -> USize {
        if start+3 > len(s) { return 0; }
        let mut v: USize = 0;
        for j in start..start+3 {
            if s[j] < 48 || s[j] > 57 { return 0; }
            v = v*10+cast<USize>(s[j]-48);
        }
        return v;
    }
    fn ft_place(e: &mut AkEntity, pos: AkWorldPosition, angles: AkVec3) -> Unit {
        let mut t: AkEulerTransform = e.transform.value;
        t.position = ak_world_relative(pos,zero<AkWorldPosition>(),1024.0);
        t.rotation = angles;
        ak_ecs_set_transform(e,t); ak_ecs_set_position(e,pos,true);
    }
    fn ft_resistance(tag: U32) -> F32 {
        if tag == 1 { return 1.16; }
        if tag == 2 { return 0.68; }
        if tag == 3 { return 0.035; }
        if tag == 10 { return 1.34; }
        if tag == 11 { return 0.89; }
        if tag == 17 || tag == 6 { return 0.61; }
        if tag == 5 { return 0.82; }
        return 1.0;
    }
    // Persistent section identifiers are encoded in scene labels. Do not depend on editor row order.
    fn bt_world(p: AkVec3) -> AkWorldPosition { return ak_world_add_offset(zero<AkWorldPosition>(),p,1024.0); }
    fn bt_vec(p: AkWorldPosition) -> AkVec3 { return ak_world_relative(p,zero<AkWorldPosition>(),1024.0); }
    fn bt_point(s: &AkScene, i: USize) -> AkVec3 { return bt_vec(ak_ecs_position(&s.world.entities[i])); }
    fn bt_offset(p: AkVec3, x: F32, y: F32, z: F32) -> AkVec3 { return AkVec3(p.x+x,p.y+y,p.z+z); }
    fn bt_dist(a: AkVec3,b: AkVec3) -> F32 { return ak_geo_length(ak_geo_subtract(a,b)); }
    fn bt_put(s: &mut AkScene,i: USize,p: AkVec3,a: AkVec3) -> Unit {
        ft_place(&mut s.world.entities[i],bt_world(p),a);
    }
    fn bt_life(s: &mut AkScene, i: USize, visible: Bool) -> Unit {
        if visible { s.world.entities[i].life.state = 0; }
        else { s.world.entities[i].life.state = 4; }
    }
    fn bt_broadcast(o: &mut FtOp,k: USize,n: USize) -> Unit { o.flashKind = k; o.flash = n; }
    fn bt_bind(f: &mut FtState,s: &mut AkScene) -> Bool {
        let o: &mut FtOp = &mut f.op;
        o.player = cast<USize>(s.physics.bodies[f.body].entity.index)-1; o.rng = 902141;
        o.health = 100.0; o.armor = 24.0;
        resize(&mut o.grid,6400); resize(&mut o.open,6400);
        let mut birds: USize = 0; let mut nb: USize = 0; let mut nf: USize = 0;
        for i in 0..len(&s.world.entities) {
            let e: &AkEntity = &s.world.entities[i];
            let n: Slice<U8> = slice(&e.name,0,len(&e.name));
            if len(n) == 12 && ak_text_equal(slice(&n,0,7),utf8_bytes("Hostile")) {
                let id: USize = ft_tag(n,7);
                if id == 0 || id > 19 || n[10] < 48 || n[10] > 52 || n[11] < 48 || n[11] > 50 { return false; }
                let u: &mut FtSquadUnit = &mut o.enemy[id-1];
                if u.id != 0 || e.health.maximum <= 0.0 { return false; }
                u.id = id; u.anchor = i; u.stage = cast<USize>(n[10]-48); u.style = cast<USize>(n[11]-48);
                u.body = ak_physics_body_slot(&s.physics,ak_pool_id(&s.world,i));
                if u.body >= len(&s.physics.bodies) { return false; }
                u.spawn = bt_vec(ak_ecs_position(e)); u.pos = u.spawn; u.yaw = e.transform.value.rotation.y;
                u.side = 1.0; if id%2 == 1 { u.side = -1.0; }
                u.wait = 37+(id*47)%73; u.strafe = 53+(id*31)%89;
            }
            if len(n) == 7 && ak_text_equal(slice(&n,0,3),utf8_bytes("Rig")) {
                let id: USize = ft_tag(n,3);
                if id == 0 || id > 19 || n[6] < 48 || n[6] > 56 { return false; }
                o.enemy[id-1].rig[cast<USize>(n[6]-48)] = i;
            }
            if ak_text_equal(n,utf8_bytes("Cache")) || ak_text_equal(n,utf8_bytes("Fuel")) {
                let mut b: FtBox = zero<FtBox>();
                b.at = i; b.body = ak_physics_body_slot(&s.physics,ak_pool_id(&s.world,i));
                b.pos = bt_vec(ak_ecs_position(e));
                if b.body >= len(&s.physics.bodies) { return false; }
                if len(n) == 5 {
                    if nb >= 6 { return false; } o.boxes[nb] = b; nb = nb+1;
                } else {
                    if nf >= 8 { return false; } o.fuel[nf] = b; nf = nf+1;
                }
            }
            if len(n) == 8 && ak_text_equal(slice(&n,0,5),utf8_bytes("Relay")) {
                let k: USize = ft_tag(n,5); if k > 3 { return false; } o.panel[k] = i;
            }
            if len(n) == 9 && ak_text_equal(slice(&n,0,6),utf8_bytes("Screen")) {
                let k: USize = ft_tag(n,6); if k > 3 { return false; } o.display[k] = i;
            }
            if ak_text_equal(n,utf8_bytes("Compass")) { o.cutter = i; }
            if ak_text_equal(n,utf8_bytes("Herring gull")) && birds < 6 { o.gull[birds] = i; birds = birds+1; }
            if ak_text_equal(n,utf8_bytes("Distress star")) { o.spark = i; }
            if ak_text_equal(n,utf8_bytes("Distress light")) { o.rescue = i; }
            if ak_text_equal(n,utf8_bytes("Lens lamp")) { o.lens = i; }
            if ak_text_equal(n,utf8_bytes("Beacon power")) { o.lamp = i; }
        }
        if birds != 6 || o.cutter == 0 || o.spark == 0 || o.rescue == 0 { return false; }
        if nf != 8 || nb != 6 || o.lamp == 0 || o.lens == 0 || s.world.entities[o.player].health.maximum != 100.0 { return false; }
        for i in 0..4 { if o.panel[i] == 0 || o.display[i] == 0 { return false; } }
        for j in 0..19 {
            let u: &mut FtSquadUnit = &mut o.enemy[j];
            if u.id != j+1 || s.world.entities[u.rig[7]].weapon.magazine == 0 { return false; }
            for k in 0..9 { if u.rig[k] == 0 { return false; } bt_life(s,u.rig[k],false); }
            u.size = s.world.entities[u.rig[0]].transform.value.scale.y;
            s.physics.bodies[u.body].flags = 0;
        }
        for i in 0..len(&s.world.entities) {
            let e: &AkEntity = &s.world.entities[i]; let n: Slice<U8> = slice(&e.name,0,len(&e.name));
            let lid: Bool = ak_text_equal(n,utf8_bytes("Cache lid")); let mark: Bool = ak_text_equal(n,utf8_bytes("Medic stripe"));
            if !lid && !mark && !ak_text_equal(n,utf8_bytes("Fuel band")) { continue; }
            for k in 0..8 {
                let mut b: FtBox = o.fuel[k];
                if lid || mark { if k >= 6 { break; } b = o.boxes[k]; }
                if bt_dist(bt_vec(ak_ecs_position(e)),b.pos) > 0.64 { continue; }
                for v in 0..3 { if b.extras[v] == 0 { b.extras[v] = i; break; } }
                if lid || mark { o.boxes[k] = b; } else { o.fuel[k] = b; }
                break;
            }
        }
        for k in 0..8 {
            if o.fuel[k].extras[2] == 0 { return false; }
            if k < 6 && o.boxes[k].extras[2] == 0 { return false; }
        }
        return true;
    }

    fn ft_bind(f: &mut FtState, s: &mut AkScene) -> Bool {
        f.rng = 738949; f.audio.seed = 9113; f.hud = true;
        f.body = ak_character_controlled(&s.characters,&s.physics);
        if f.body >= len(&s.physics.bodies) || len(&s.characters.controllers) == 0 { return false; }
        for i in 0..len(&s.characters.controllers) { if s.characters.controllers[i].body == f.body { f.controller = i; } }
        resize(&mut f.parts,513); resize(&mut f.map_,len(&s.world.entities));
        let mut count: USize = 0;
        let mut found: U32 = 0;
        let labels: Array<Utf8,7> = array<Array<Utf8,7>>("FX Dust","FX Blast","FX Smoke","FX Spark","FX Muzzle","FX Trail","FX Fleck");
        let ranges: Array<USize,8> = array<Array<USize,8>>(0,10,13,16,19,21,36,44);
        let mut slots: Array<USize,7> = zero<Array<USize,7>>();
        for i in 0..len(&s.world.entities) {
            let e: &AkEntity = &s.world.entities[i];
            let name: Slice<U8> = slice(&e.name,0,len(&e.name));
            if len(name) == 0 { continue; }
            if ak_text_equal(name,utf8_bytes("Eye")) {
                f.yaw = e.transform.value.rotation.y; f.pitch = e.transform.value.rotation.x; found = found | 1;
            }
            if ak_text_equal(name,utf8_bytes("AR")) && e.weapon.magazine != 0 { f.ar = i; found = found | 2; }
            if ak_text_equal(name,utf8_bytes("RPG")) && e.weapon.magazine != 0 { f.rpg = i; found = found | 4; }
            if ak_text_equal(name,utf8_bytes("Viper")) { f.rifles[0] = i; found = found | 8; }
            if ak_text_equal(name,utf8_bytes("Lance")) { f.rifles[1] = i; found = found | 16; }
            if ak_text_equal(name,utf8_bytes("Flash")) { f.flash = i; found = found | 32; }
            if ak_text_equal(name,utf8_bytes("Flare")) { f.firelight = i; found = found | 64; }
            if e.emitter.mode != 0 {
                for k in 0..7 {
                    if ak_text_equal(name,utf8_bytes(labels[k])) && ranges[k]+slots[k] < ranges[k+1] {
                        f.fx[ranges[k]+slots[k]] = i; slots[k] = slots[k]+1; count = count+1;
                    }
                }
            }
            if name[0] != 83 || len(name) < 18 || name[17] != 32 { continue; }
            let tag: USize = ft_tag(name,1);
            if tag == 0 || tag > 512 || f.parts[tag].profile != 0 || name[16] < 48 || name[16] > 52 { return false; }
            let mut m: FtMember = zero<FtMember>();
            m.at = i; m.body = ak_physics_body_slot(&s.physics,ak_pool_id(&s.world,i));
            if m.body >= len(&s.physics.bodies) { return false; }
            m.minimum = cast<USize>(name[16]-48);
            for k in 0..4 {
                m.links[k] = ft_tag(name,4+k*3);
                if m.links[k] >= tag { return false; }
            }
            for j in 0..len(&s.physics.colliders) {
                let c: AkPhysicsCollider = s.physics.colliders[j];
                if c.body != m.body { continue; }
                m.col = j; m.profile = c.barrier.preset;
                let volume: F32 = c.extent.x*c.extent.y*c.extent.z*8.0;
                m.capacity = ft_resistance(m.profile)*ak_math_clamp(0.65+0.34*sqrt(volume),0.55,1.4);
                m.strength = m.capacity;
            }
            if m.profile == 0 { return false; }
            f.map_[i] = tag; f.parts[tag] = m; f.total = f.total+1;
        }
        if count != 44 || found != 127 || f.total == 0 { return false; }
        resize(&mut s.world.grains.rubble.members,len(&s.physics.bodies));
        for j in 1..len(&f.parts) {
            if f.parts[j].profile != 0 { s.world.grains.rubble.members[f.parts[j].body] = cast<U32>(j); }
        }
        resize(&mut f.frame.nodes,len(&f.parts));
        for i in 1..len(&f.parts) {
            let m: FtMember = f.parts[i];
            if m.profile != 0 && !ak_structure_add(&mut f.frame,&s.physics,i,m.col,m.links,m.minimum,ft_resistance(m.profile)) { return false; }
        }
        ak_structure_solve(&mut f.frame,&s.physics,true);
        for i in 0..len(&s.world.entities) {
            let e: &AkEntity = &s.world.entities[i];
            let name: Slice<U8> = slice(&e.name,0,len(&e.name));
            if len(name) < 5 || name[0] != 68 || name[4] != 32 { continue; }
            let tag: USize = ft_tag(name,1);
            if tag == 0 { continue; }
            if tag > 512 || f.parts[tag].profile == 0 { return false; }
            let body: AkPhysicsBody = s.physics.bodies[f.parts[tag].body];
            let rel: AkVec3 = ak_cut_inverse(body.rotation,ak_world_relative(ak_ecs_position(e),body.position,1024.0));
            let inv: AkQuat = AkQuat(-body.rotation.x,-body.rotation.y,-body.rotation.z,body.rotation.w);
            push(&mut f.trim,FtTrim(i,tag,rel,ak_geo_quat_multiply(inv,ak_transform_quat_from_euler(e.transform.value.rotation))));
        }
        return bt_bind(f,s);
    }
    fn ft_fx(f: &mut FtState, s: &mut AkScene, k: USize, pos: AkWorldPosition, time: F64, scale: F32) -> Unit {
        let ranges: Array<USize,8> = array<Array<USize,8>>(0,10,13,16,19,21,36,44);
        let n: USize = ranges[k+1]-ranges[k];
        let i: USize = f.fx[ranges[k]+f.cycle[k]];
        f.cycle[k] = (f.cycle[k]+1)%n;
        let e: &mut AkEntity = &mut s.world.entities[i];
        ft_place(e,pos,zero<AkVec3>());
        e.transform.value.scale = AkVec3(scale,scale,scale);
        e.fx_state.start = time; e.emitter.delay = 0.0;
        e.emitter.seed = wrapping_add(e.emitter.seed,U32(727));
    }

    fn ft_break_axis(half: F32, step: F32) -> USize {
        return cast<USize>(ak_math_clamp(floor(2.0*half/step+0.58),1.0,5.0));
    }

    // Repartition the remaining volume for final failure. Keep voids from earlier direct hits.
    fn ft_fragments(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, m: FtMember) -> Unit {
        let c: AkPhysicsCollider = s.physics.colliders[m.col];
        let b: AkPhysicsBody = s.physics.bodies[m.body];
        let h: AkVec3 = c.extent;
        let mut size: AkVec3 = AkVec3(0.64,0.62,0.65);
        if m.profile == 3 { size = AkVec3(0.29,0.36,0.29); f.audio.tones[4] = 1.0; }
        if c.fracture.style == 2 || c.fracture.style == 7 {
            size = AkVec3(0.28,0.28,0.28);
            if c.fracture.grain == 0 { size.x = 1.65; }
            if c.fracture.grain == 1 { size.y = 1.65; }
            if c.fracture.grain == 2 { size.z = 1.65; }
        }
        let nx: USize = ft_break_axis(h.x,size.x);
        let ny: USize = ft_break_axis(h.y,size.y);
        let nz: USize = ft_break_axis(h.z,size.z);
        let d: AkVec3 = AkVec3(h.x*2.0/cast<F32>(nx),h.y*2.0/cast<F32>(ny),h.z*2.0/cast<F32>(nz));
        let tint: AkVec3 = s.world.entities[m.at].surface.color;
        let speed: F32 = ak_pc_min(11.0,1.4+ak_geo_length(m.push_)*0.73);
        let axis: AkVec3 = ak_geo_normalize(m.push_,AkVec3(0.0,0.5,0.0));
        for i in 0..nx*ny*nz {
            if len(&s.world.pieces) >= 1450 { break; }
            let u: AkVec3 = AkVec3((cast<F32>(i%nx)+0.5)*d.x-h.x,(cast<F32>((i/nx)%ny)+0.5)*d.y-h.y,
                (cast<F32>(i/(nx*ny))+0.5)*d.z-h.z);
            if c.cut != 0 && c.cut <= len(&s.physics.cuts) {
                let v: &AkCutVolume = &s.physics.cuts[c.cut-1];
                let a: USize = ak_cut_index(u.x,h.x,v.step.x,v.nx);
                let y: USize = ak_cut_index(u.y,h.y,v.step.y,v.ny);
                let z: USize = ak_cut_index(u.z,h.z,v.step.z,v.nz);
                if (v.bits_[a+y*v.nx] & ak_cut_bit(z)) == 0 { continue; }
            }
            let mut cluster: AkChip = zero<AkChip>();
            for k in 0..8 {
                let signs: AkVec3 = AkVec3(cast<F32>(k%2)*2.0-1.0,cast<F32>((k/2)%2)*2.0-1.0,cast<F32>(k/4)*2.0-1.0);
                let amount: F32 = 0.31+0.145*ft_rand(&mut f.rng);
                ak_chip_add(&mut cluster,ak_geo_add(u,AkVec3(signs.x*d.x*amount,signs.y*d.y*amount,signs.z*d.z*amount)));
            }
            let pitch: AkVec3 = ak_geo_scale(d,0.29);
            let e: F32 = 4.0*pitch.x*pitch.y*pitch.z*c.material.density*speed*speed;
            let slot: USize = len(&s.world.pieces);
            ak_cut_chip(&mut s.world.pieces,&mut g.arsenal.fracture,b,c,cluster,pitch,f.rng,tint,axis,e,i%2 == 0);
            if slot < len(&s.world.pieces) {
                let shard: &mut AkPiece = &mut s.world.pieces[slot];
                let arm: AkVec3 = ak_world_relative(shard.origin,b.position,1024.0);
                shard.velocity = ak_geo_add(shard.velocity,ak_geo_cross(m.spin,arm));
                shard.spin = ak_geo_add(shard.spin,m.spin);
            }
        }
        if s.world.grains.gpu {
            let hit: AkStrike = AkStrike(m.col,b.position,axis,axis,0.0,1);
            ak_grain_impact(&mut s.world.grains,&s.physics,c,hit,tint,f.rng,ak_pc_min(0.48,ak_geo_length(h)*0.32),speed);
        }
        ft_fx(f,s,0,b.position,g.elapsed,1.1);
        f.audio.tones[3] = ak_pc_max(f.audio.tones[3],0.58);
        s.physics.bodies[m.body].flags = 0;
        s.physics.bodies[m.body].sleeping = false;
        s.world.entities[m.at].life.state = 4;
        f.broken = f.broken+1;
    }

    fn ft_wound(m: &mut FtMember, amount: F32, impulse: AkVec3) -> Unit {
        if m.state == 3 || m.profile == 0 || amount <= 0.0 { return; }
        m.strength = ak_pc_max(0.0,m.strength-amount);
        m.push_ = ak_character_limit(ak_geo_add(m.push_,impulse),14.0);
    }

    fn ft_explode(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, p: AkWorldPosition, n: AkVec3) -> Unit {
        let center: AkWorldPosition = ak_world_add_offset(p,ak_geo_scale(n,0.13),1024.0);
        for j in 1..4 { ft_fx(f,s,j,center,g.elapsed,1.0); }
        let eye: AkWorldPosition = s.physics.bodies[f.body].position;
        let distance: F32 = ak_geo_length(ak_world_relative(center,eye,1024.0));
        f.blast = f.blast+1; f.shake = 1.15/(1.0+0.043*distance); f.burn = 1.0;
        f.audio.tones[2] = 1.0;
        ft_place(&mut s.world.entities[f.firelight],center,zero<AkVec3>());
    }

    fn ft_shots(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState) -> Unit {
        // Structural links belong to the buildings. Exposure, impulses and surface cuts are shared engine results.
        for i in 0..len(&g.arsenal.pulses) {
            let h: AkBlastContact = g.arsenal.pulses[i];
            let at: USize = cast<USize>(h.target.index)-1;
            if at >= len(&f.map_) || f.map_[at] == 0 { continue; }
            let j: USize = f.map_[at];
            let m: FtMember = f.parts[j];
            if m.state == 3 { continue; }
            let b: AkPhysicsBody = s.physics.bodies[m.body];
            let e: AkVec3 = s.physics.colliders[m.col].extent;
            let lever: AkVec3 = ak_world_relative(h.point,b.position,1024.0);
            let torque: AkVec3 = ak_cut_inverse(b.rotation,ak_geo_cross(lever,h.velocity));
            let angular: AkVec3 = AkVec3(3.0*torque.x/ak_pc_max(0.01,e.y*e.y+e.z*e.z),
                3.0*torque.y/ak_pc_max(0.01,e.x*e.x+e.z*e.z),3.0*torque.z/ak_pc_max(0.01,e.x*e.x+e.y*e.y));
            f.parts[j].spin = ak_character_limit(ak_geo_add(m.spin,ak_geo_rotate(b.rotation,angular)),4.0);
            ft_wound(&mut f.parts[j],2.52*h.weight,h.velocity);
        }
        for j in 0..len(&g.arsenal.events) {
            let shot: AkShotEvent = g.arsenal.events[j];
            let rocket: Bool = shot.owner.index == cast<U32>(f.rpg+1);
            let ally: Bool = rocket || shot.owner.index == cast<U32>(f.ar+1);
            if !ally { bt_incoming(f,s,g,shot); }
            if shot.code == 0 && ally {
                f.op.shots = wrapping_add(f.op.shots,U64(1));
                f.recoil = ak_pc_min(1.3,f.recoil+0.78); f.pitch = ak_pc_max(-84.0,f.pitch-0.25);
                if rocket { f.audio.tones[1] = 1.0; f.recoil = 1.28; }
                else { f.audio.tones[0] = 1.0; }
            }
            if shot.code < 1 || shot.code > 3 || shot.other.index == 0 { continue; }
            let at: USize = cast<USize>(shot.other.index)-1;
            f.hitcount = f.hitcount+1;
            if at < len(&f.map_) && f.map_[at] > 0 {
                let part: USize = f.map_[at];
                let amount: F32 = 0.044+ak_math_saturate(shot.energy/685.0)*0.094;
                // Bullets chip a local volume. Only brittle glazing fails on a point impact.
                let m: &mut FtMember = &mut f.parts[part];
                if m.profile == 3 { ft_wound(m,amount,ak_geo_scale(shot.normal,-5.6*amount)); }
                else { m.push_ = ak_character_limit(ak_geo_add(m.push_,ak_geo_scale(shot.normal,-amount)),2.0); }
                if ally { f.hit = 1.0; }
            }
            if rocket && shot.code == 1 {
                ft_explode(f,s,g,shot.point,shot.normal);
                let eye: AkVec3 = bt_vec(s.physics.bodies[f.body].position);
                let src: AkVec3 = bt_vec(shot.point); let range_: F32 = bt_dist(src,eye);
                if range_ < 4.45 && bt_ray(&*s,eye,ak_geo_add(src,ak_geo_scale(shot.normal,0.12)),0.004) {
                    ak_damage_queue(&mut g.damage,ak_damage_direct(shot.owner,ak_pool_id(&s.world,f.op.player),3,145.0*(1.0-range_/4.45)));
                }
            }
            else {
                let hit: AkWorldPosition = ak_world_add_offset(shot.point,ak_geo_scale(shot.normal,0.038),1024.0);
                ft_fx(f,s,6,hit,g.elapsed,0.93);
                if f.hitcount%2 == 1 { ft_fx(f,s,0,hit,g.elapsed,0.32); }
                f.audio.tones[5] = 0.82;
            }
        }
        if f.ticks%2 == 0 {
            for j in 0..len(&g.arsenal.flights) {
                let fly: AkFlight = g.arsenal.flights[j];
                if fly.owner.index == cast<U32>(f.rpg+1) { ft_fx(f,s,5,fly.position,g.elapsed,0.88); }
            }
        }
    }

    fn ft_result(words: &Buffer<U32>, k: USize) -> AkVec3 {
        return AkVec3(from_bits<F32>(words[k]),from_bits<F32>(words[k+1]),from_bits<F32>(words[k+2]));
    }

    // Apply the previous fixed step before either the character or bullets
    // query these proxies. Never read the particle buffers back to the host.
    fn ft_receive(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers, solver: &mut AkVkStructure) -> Bool {
        if !solver.pending { return true; }
        unsafe {
            if !ak_vk_structure_read(solver,&mut f.frame) { return false; }
        }
        unsafe { ak_structure_commit(solver,s,g,workers); }
        for i in 0..len(&solver.ids) {
            let id: USize = solver.ids[i];
            let m: &mut FtMember = &mut f.parts[id];
            let b: &mut AkPhysicsBody = &mut s.physics.bodies[m.body];
            let k: USize = i*32;
            let q: AkVec3 = ft_result(&solver.motion,k+4);
            let pose: AkQuat = AkQuat(q.x,q.y,q.z,from_bits<F32>(solver.motion[k+7]));
            let center: AkVec3 = ft_result(&solver.motion,k);
            b.velocity = ft_result(&solver.motion,k+8);
            m.spin = ft_result(&solver.motion,k+12);
            b.sleep_time = from_bits<F32>(solver.motion[k+20]);
            m.strength = from_bits<F32>(solver.motion[k+28]);
            if !ak_geo_vec_finite(center) || !ak_geo_vec_finite(b.velocity) || !ak_geo_vec_finite(m.spin) ||
                !ak_transform_quat_finite(pose) || !is_finite(m.strength) { return false; }
            b.rotation = ak_geo_quat_normalize(pose);
            b.position = bt_world(ak_geo_subtract(center,ak_geo_rotate(b.rotation,solver.offsets[i])));
            b.sleeping = b.sleep_time >= 0.38; b.force = zero<AkVec3>();
            if b.sleeping { b.velocity = zero<AkVec3>(); m.spin = zero<AkVec3>(); }
            m.previous = b.velocity;
            ft_place(&mut s.world.entities[m.at],b.position,ak_tree_euler(b.rotation));
        }
        if len(&solver.ids) != 0 { s.physics.query.active = false; }
        return ak_launch_accept(&mut solver.rounds,s,g);
    }

    // On stable topology the last Jacobi output is already the next
    // input. A shot, wake, force, teleport or change in the feedback
    // source invalidates residency before the next dispatch.
    fn ft_resident(solver: &AkVkStructure, f: &FtState, s: &AkScene) -> Bool {
        if len(&solver.ids) == 0 { return false; }
        let gravity: AkVec3 = s.physics.config.gravity;
        for i in 0..len(&solver.ids) {
            let k: USize = i*32;
            let m: FtMember = f.parts[solver.ids[i]];
            if m.state != 2 || bits(m.strength) != solver.motion[k+28] { return false; }
            let b: AkPhysicsBody = s.physics.bodies[m.body];
            if bits(b.sleep_time) != solver.motion[k+20] || bits(F32(1.0)/ak_pc_max(0.01,b.mass)) != solver.motion[k+3] ||
                (solver.feedback != ak_vk_null()) != (solver.motion[k+27] != 0) ||
                ak_geo_length_squared(b.force) > 0.0 ||
                ak_geo_length_squared(ak_geo_subtract(b.velocity,ft_result(&solver.motion,k+8))) > 0.0 ||
                ak_geo_length_squared(ak_geo_subtract(m.spin,ft_result(&solver.motion,k+12))) > 0.0 ||
                ak_geo_length_squared(ak_geo_subtract(gravity,ft_result(&solver.motion,k+24))) > 0.0 { return false; }
            let p: AkVec3 = ak_geo_add(bt_vec(b.position),ak_geo_rotate(b.rotation,solver.offsets[i]));
            let axis: AkVec3 = AkVec3(b.rotation.x,b.rotation.y,b.rotation.z);
            if ak_geo_length_squared(ak_geo_subtract(p,ft_result(&solver.motion,k))) > 0.000000001 ||
                ak_geo_length_squared(ak_geo_subtract(axis,ft_result(&solver.motion,k+4))) > 0.000000001 ||
                abs(b.rotation.w-from_bits<F32>(solver.motion[k+7])) > 0.00001 { return false; }
        }
        return true;
    }

    fn ft_schedule(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, solver: &mut AkVkStructure, dt: F32) -> Bool {
        ak_structure_strikes(solver,s,g);
        let update: Bool = f.frame.dirty || solver.session != s.world.grains.rubble.session ||
            solver.refreshed != g.arsenal.impacts.refreshed || len(&solver.topology) == 0;
        if update {
            if !ak_structure_packet(&mut solver.topology,&f.frame,&s.physics) { return false; }
            solver.session = s.world.grains.rubble.session; solver.refreshed = g.arsenal.impacts.refreshed;
            f.frame.dirty = false; f.frame.revision = wrapping_add(f.frame.revision,U32(1));
        }
        let mut moving: Bool = update || (solver.feedback != ak_vk_null() &&
            s.world.grains.rubble.tick <= s.world.grains.rubble.reactive_until);
        for j in 1..len(&f.parts) {
            let m: FtMember = f.parts[j];
            if m.state != 2 { continue; }
            let b: AkPhysicsBody = s.physics.bodies[m.body];
            if !b.sleeping || ak_geo_length_squared(b.velocity)+ak_geo_length_squared(b.force)+ak_geo_length_squared(m.spin) > 0.0 {
                moving = true; break;
            }
        }
        solver.retain = moving && !update && ft_resident(&*solver,&*f,&*s);
        if !solver.retain {
            resize(&mut solver.motion,0); resize(&mut solver.ids,0); resize(&mut solver.offsets,0);
        }
        if moving && !solver.retain {
            for j in 1..len(&f.parts) {
                let m: FtMember = f.parts[j];
                if m.state != 2 { continue; }
                let b: AkPhysicsBody = s.physics.bodies[m.body];
                if (update && b.sleeping) || ak_geo_length_squared(ak_geo_subtract(b.velocity,m.previous)) > 0.0001 {
                    s.physics.bodies[m.body].sleep_time = 0.0;
                }
                ak_structure_body(solver,j,&s.physics,m.col,m.spin,m.strength,b.mass);
            }
        }
        unsafe {
            if !ak_launch_queue(&mut solver.rounds,&*s,g,f.frame.revision) { return false; }
            let fatigue: Bool = solver.changing;
            let sent: AkVkStatus = ak_vk_structure_send(solver,update,fatigue,dt);
            if sent.result != 0 { os_console(utf8_bytes(sent.operation),true); return false; }
        }
        return true;
    }

    fn ft_frame(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, dt: F32, solver: &mut AkVkStructure) -> Bool {
        for j in 1..len(&f.parts) {
            let m: FtMember = f.parts[j];
            if m.profile == 0 { continue; }
            if !solver.ready {
                ak_structure_check(&mut f.frame,&s.physics,j,m.state == 0 && m.strength > 0.0);
            } else if f.frame.nodes[j].active && (m.state != 0 || m.strength <= 0.0) {
                f.frame.nodes[j].active = false; f.frame.dirty = true;
            }
        }
        let changed: Bool = f.frame.dirty || (solver.ready && solver.refreshed != g.arsenal.impacts.refreshed);
        if !solver.ready { ak_structure_solve(&mut f.frame,&s.physics,false); }
        for j in 1..len(&f.parts) {
            let mut m: FtMember = f.parts[j];
            if m.profile == 0 || m.state == 3 { continue; }
            let mut b: AkPhysicsBody = s.physics.bodies[m.body];
            if m.state == 2 {
                let c: AkPhysicsCollider = s.physics.colliders[m.col];
                if c.cut != 0 {
                    let v: &AkCutVolume = &s.physics.cuts[c.cut-1];
                    let ratio: F32 = cast<F32>(v.remaining)/ak_pc_max(1.0,cast<F32>(v.initial));
                    let old: F32 = f.frame.nodes[j].fraction;
                    if ratio < old {
                        m.strength = m.strength-m.capacity*(old-ratio)*1.52;
                        b.mass = ak_pc_max(0.01,f.frame.nodes[j].mass*ratio);
                        if !solver.ready { b.inverse_mass = 1.0/b.mass; }
                        b.sleeping = false; b.sleep_time = 0.0;
                        s.physics.bodies[m.body] = b;
                        f.frame.nodes[j].fraction = ratio;
                    }
                    if ratio <= 0.08 { m.strength = 0.0; }
                }
            }
            if m.state == 2 && !solver.ready {
                if changed && b.sleeping { ak_physics_wake(&mut s.physics,m.body); b = s.physics.bodies[m.body]; }
                m.time = m.time+dt;
                let dv: F32 = ak_geo_length(ak_geo_subtract(m.previous,b.velocity));
                if m.time > 0.08 && dv > 3.1 {
                    m.strength = m.strength-ak_pc_min(2.0,dv*dv*0.029);
                    m.spin = ak_geo_scale(m.spin,0.29);
                    f.audio.tones[3] = 1.0;
                    ft_fx(f,s,0,b.position,g.elapsed,0.91);
                }
                if !b.sleeping {
                    let speed: F32 = ak_geo_length(m.spin);
                    if speed > 0.001 {
                        let dq: AkQuat = ak_geo_axis_angle(ak_geo_scale(m.spin,1.0/speed),dt*speed);
                        b.rotation = ak_geo_quat_normalize(ak_geo_quat_multiply(dq,b.rotation));
                        s.physics.bodies[m.body].rotation = b.rotation;
                        ft_place(&mut s.world.entities[m.at],b.position,ak_tree_euler(b.rotation));
                    }
                    let mut drag: F32 = 0.992;
                    if abs(b.velocity.y) < 0.15 { drag = 0.81; }
                    m.spin = ak_geo_scale(m.spin,drag);
                }
                m.previous = b.velocity;
            }
            if m.strength <= 0.0 {
                ft_fragments(f,s,g,m); m.state = 3;
            } else if m.state == 0 {
                let joint: AkStructureNode = f.frame.nodes[j];
                if joint.fraction <= 0.04 {
                    ft_fragments(f,s,g,m); m.state = 3;
                } else if (solver.ready && joint.fatigue >= 1.0) || (!solver.ready && ak_structure_yield(&mut f.frame.nodes[j],dt)) {
                    m.state = 1; m.delay = 0.032+0.036*ak_cut_random(cast<U32>(j));
                    m.spin = ak_geo_add(m.spin,ak_geo_scale(joint.axis,ak_math_clamp(0.63+joint.risk*0.19,0.7,1.65)));
                    f.audio.tones[3] = 0.8;
                }
            } else if m.state == 1 {
                m.delay = m.delay-dt;
                if m.delay <= 0.0 {
                    m.state = 2; f.detached = f.detached+1;
                    b.mass = ak_pc_max(0.01,b.mass*f.frame.nodes[j].fraction);
                    b.kind = 2; b.sleeping = false; b.sleep_time = 0.0; b.inverse_mass = 1.0/b.mass;
                    if solver.ready { b.driven = true; b.inverse_mass = 0.0; }
                    b.velocity = ak_geo_scale(m.push_,0.46);
                    m.previous = b.velocity;
                    s.physics.bodies[m.body] = b;
                    ft_fx(f,s,0,b.position,g.elapsed,0.58);
                }
            }
            if solver.ready && m.state != f.parts[j].state {
                f.frame.dirty = true; f.frame.nodes[j].active = false;
            }
            f.parts[j] = m;
        }
        // Keep a bounded bed of rubble. The engine wakes sleeping chips when their support disappears.
        if g.arsenal.fracture.sleeping < 384 {
            let mut k: USize = cast<USize>(f.ticks%20);
            while k < len(&s.world.pieces) {
                if s.world.pieces[k].flags == 2 && s.world.pieces[k].life < 45.0 { s.world.pieces[k].life = 45.0; }
                k = k+20;
            }
        }
        for k in 0..len(&f.trim) {
            let d: FtTrim = f.trim[k]; let parent: FtMember = f.parts[d.parent];
            if parent.state < 2 {
                if changed && f.frame.nodes[d.parent].fraction < 1.0 {
                    let node: AkStructureNode = f.frame.nodes[d.parent];
                    let point: AkVec3 = ak_geo_add(node.center,ak_geo_rotate(node.orientation,d.local));
                    if ak_structure_socket(&node,point,&s.physics) < 0.12 {
                        s.world.entities[d.at].life.state = 4; s.world.entities[d.at].light.intensity = 0.0;
                    }
                }
                continue;
            }
            if parent.state == 3 { s.world.entities[d.at].life.state = 4; s.world.entities[d.at].light.intensity = 0.0; continue; }
            let b: AkPhysicsBody = s.physics.bodies[parent.body];
            let center: AkWorldPosition = ak_world_add_offset(b.position,ak_geo_rotate(b.rotation,d.local),1024.0);
            ft_place(&mut s.world.entities[d.at],center,ak_tree_euler(ak_geo_quat_multiply(b.rotation,d.facing)));
        }
        if solver.ready { return ft_schedule(f,s,g,solver,dt); }
        return true;
    }

    fn ft_eye(f: &FtState, s: &AkScene) -> AkWorldPosition {
        return ak_world_add_offset(s.physics.bodies[f.body].position,AkVec3(0.0,0.772+0.019*f.walking*sin(f.stride*2.0),0.0),1024.0);
    }
    fn ft_head(f: &FtState) -> AkQuat {
        let phase: F32 = cast<F32>(f.ticks%18000)*1.25;
        let pitch: F32 = f.pitch-f.recoil*0.42+f.shake*1.3*sin(phase);
        let yaw: F32 = f.yaw+f.shake*1.12*cos(phase*0.72);
        return ak_transform_quat_from_euler(AkVec3(pitch,yaw,0.0));
    }
    fn bt_sea(s: &mut AkScene,o: &FtOp,elapsed: F64) -> Unit {
        let t: F32 = cast<F32>(elapsed);
        for j in 0..6 {
            let k: F32 = cast<F32>(j);
            let theta: F32 = 1.38*k+t*(0.39-0.017*k);
            let radius: F32 = 11.0+1.6*k;
            let pos: AkVec3 = AkVec3(4.0+radius*cos(theta),11.7+k*1.04+sin(theta*2.0)*0.84,37.5+radius*sin(theta));
            let bank: F32 = 12.0+7.0*sin(theta+0.9*k);
            bt_put(s,o.gull[j],pos,AkVec3(-3.9*cos(theta*2.0),-57.29578*theta,bank));
        }
        let r: F32 = ak_math_saturate(cast<F32>(o.depart)/296.0);
        let speed: F32 = r*r*(2.0-r);
        let boat: AkVec3 = AkVec3(23.76+6.9*speed*speed,-1.34+0.048*sin(2.6*t),48.46+14.2*speed);
        bt_put(s,o.cutter,boat,AkVec3(2.9*sin(2.2*t)+4.2*r,-90.0+43.5*speed,0.93*cos(1.7*t)));
        if o.depart > 0 {
            let sec: F32 = cast<F32>(o.depart)/60.0;
            let flare: AkVec3 = AkVec3(13.3+sec*0.94,1.9+sec*(12.75-2.27*sec),49.0-1.11*sec);
            bt_put(s,o.spark,flare,zero<AkVec3>()); bt_put(s,o.rescue,flare,zero<AkVec3>());
            s.world.entities[o.rescue].light.intensity = (87.0+18.0*sin(t*24.8))*ak_math_saturate(6.6-6.7*r);
        }
    }

    fn bt_final_view(o: &FtOp,w: USize,h: USize) -> AkRasterCamera {
        let t: F32 = ak_math_saturate(cast<F32>(o.depart)/296.0);
        let a: F32 = t*(1.68-0.68*t);
        let eye: AkVec3 = AkVec3(34.15+4.0*a,3.54+9.4*a,43.53-13.33*a);
        let at: AkVec3 = AkVec3(20.3-13.8*a,2.4+2.35*a,49.05-3.2*a);
        let dir: AkVec3 = ak_geo_subtract(at,eye);
        let q: AkQuat = ak_transform_quat_from_euler(AkVec3(-57.29578*atan2(dir.y,sqrt(dir.x*dir.x+dir.z*dir.z)),
            57.29578*atan2(dir.x,dir.z),0.0));
        let ty: F32 = 0.4663-0.063*a;
        return AkRasterCamera(bt_world(eye),AkQuat(-q.x,-q.y,-q.z,q.w),ty*cast<F32>(w)/cast<F32>(h),ty,0.12,211.0,true,false,0);
    }

    fn bt_depart(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,workers: &AkFrameWorkers,key: FtInput,solver: &mut AkVkStructure) -> Bool {
        f.op.depart = f.op.depart+1;
        if !ak_simulation_jobs(s,g,AkCharacterInput(zero<AkVec3>(),false,false),1.0/60.0,workers) { return false; }
        if !ft_frame(f,s,g,1.0/60.0,solver) { return false; }
        s.world.grains.rubble.revision = f.frame.revision;
        ak_rubble_finish(s,g);
        bt_sea(s,&f.op,g.elapsed);
        let flare: AkWorldPosition = ak_ecs_position(&s.world.entities[f.op.spark]);
        if f.op.depart%9 == 0 { ft_fx(f,s,5,flare,g.elapsed,0.68); }
        if f.op.depart == 132 { ft_fx(f,s,3,flare,g.elapsed,0.83); f.audio.tones[3] = 0.55; }
        if f.op.depart%11 == 0 && f.op.depart > 79 {
            let wake: AkVec3 = bt_offset(bt_point(&*s,f.op.cutter),-0.98,-0.062,-2.62);
            ft_fx(f,s,0,bt_world(wake),g.elapsed,0.66);
        }
        let strength: F32 = ak_pc_max(0.0,cos(cast<F32>(f.ticks%240)*0.02617994));
        s.world.entities[f.op.lamp].light.intensity = 9.0+strength*strength*strength*86.0;
        if f.op.depart >= 296 || (f.op.depart >= 33 && key.jump) { f.op.outcome = 1; }
        return true;
    }


    fn ft_view(f: &FtState, s: &AkScene, w: USize, h: USize) -> AkRasterCamera {
        if f.op.depart > 0 { return bt_final_view(&f.op,w,h); }
        let q: AkQuat = ft_head(f);
        let half: F32 = (57.0-18.0*f.scope)*0.00872664626;
        let ty: F32 = sin(half)/cos(half);
        return AkRasterCamera(ft_eye(f,s),AkQuat(-q.x,-q.y,-q.z,q.w),ty*cast<F32>(w)/cast<F32>(h),ty,0.008,185.0,true,false,0);
    }
    // A single reverse distance field serves the whole squad. Ignore lintels and walkable sills.
    fn bt_x(x: F32) -> USize { return cast<USize>(ak_math_clamp(floor((x+19.5)/0.75),1.0,50.0)); }
    fn bt_z(z: F32) -> USize { return cast<USize>(ak_math_clamp(floor((z+28.5)/0.75),1.0,119.0)); }
    fn bt_node(p: AkVec3) -> USize { return bt_z(p.z)*52+bt_x(p.x); }
    fn bt_center(i: USize) -> AkVec3 { return AkVec3(cast<F32>(i%52)*0.75-19.125,0.0,cast<F32>(i/52)*0.75-28.125); }
    fn bt_nav(o: &mut FtOp,s: &AkScene,goal: AkVec3) -> Unit {
        let start: USize = bt_node(goal);
        for i in 0..6292 { o.grid[i] = 0; }
        for j in 0..len(&s.physics.colliders) {
            let c: AkPhysicsCollider = s.physics.colliders[j]; let b: AkPhysicsBody = s.physics.bodies[c.body];
            if (c.layer & U32(1)) == 0 || !ak_physics_enabled(b) || !ak_physics_collision_enabled(c) { continue; }
            let p: AkVec3 = bt_vec(b.position);
            let near: AkAabb = ak_pc_bounds(ak_physics_shape(b,c,p));
            if near.maximum.y < 0.26 || near.minimum.y > 1.86 { continue; }
            let x0: USize = bt_x(near.minimum.x-0.31); let x1: USize = bt_x(near.maximum.x+0.31);
            let z0: USize = bt_z(near.minimum.z-0.31); let z1: USize = bt_z(near.maximum.z+0.31);
            for z in z0..z1+1 {
                for x in x0..x1+1 {
                    let i: USize = z*52+x; let cell: AkVec3 = bt_center(i);
                    if cell.x >= near.minimum.x-0.34 && cell.x <= near.maximum.x+0.34 &&
                        cell.z >= near.minimum.z-0.34 && cell.z <= near.maximum.z+0.34 { o.grid[i] = 65535; }
                }
            }
        }
        let edges: Array<USize,4> = array<Array<USize,4>>(0,51,53,104);
        o.grid[start] = 1; o.open[0] = start; o.route = start; let mut end_: USize = 1; let mut head: USize = 0;
        while head < end_ {
            let u: USize = o.open[head]; head = head+1;
            for k in 0..4 {
                let v: USize = u+edges[k]-52;
                if v < 52 || v >= 6240 || v%52 == 0 || v%52 == 51 || o.grid[v] != 0 { continue; }
                o.grid[v] = o.grid[u]+1; o.open[end_] = v; end_ = end_+1;
            }
        }
    }
    fn bt_path(o: &FtOp,p: AkVec3) -> AkVec3 {
        let here: USize = bt_node(p);
        let mut best: U32 = 65535; let mut chosen: USize = here;
        let edges: Array<USize,8> = array<Array<USize,8>>(1,52,54,105,0,2,104,106);
        for k in 0..8 {
            let node: USize = here+edges[k]-53; let cost: U32 = o.grid[node];
            if cost == 0 || cost >= best { continue; }
            if k >= 4 {
                let a: USize = here+1-2*(1-k%2);
                let b: USize = here+((k-4)/2)*104-52;
                if o.grid[a] == 65535 || o.grid[b] == 65535 { continue; }
            }
            chosen = node; best = cost;
        }
        let goal: AkVec3 = bt_center(chosen);
        return ak_geo_normalize(AkVec3(goal.x-p.x,0.0,goal.z-p.z),zero<AkVec3>());
    }
    fn bt_ray(s: &AkScene,a: AkVec3,b: AkVec3,r: F32) -> Bool {
        let hit: AkPhysicsHit = ak_physics_query(&s.physics,bt_world(a),ak_geo_subtract(b,a),r,14,zero<AkEntityId>(),1,false,false,0);
        return !hit.hit;
    }
    fn bt_step(o: &FtOp,s: &AkScene,u: FtSquadUnit,delta: AkVec3,player: AkVec3) -> Bool {
        let next: AkVec3 = ak_geo_add(u.pos,delta);
        if abs(next.x) > 17.68 || next.z < -25.9 || next.z > 58.2 { return false; }
        for i in 0..19 {
            let q: FtSquadUnit = o.enemy[i];
            if q.id == u.id || q.fall > 0 || !q.visible { continue; }
            if bt_dist(q.pos,next) < 1.11 && bt_dist(q.pos,next) < bt_dist(q.pos,u.pos) { return false; }
        }
        if bt_dist(next,player) < 1.45 && bt_dist(next,player) < bt_dist(u.pos,player) { return false; }
        for k in 0..3 {
            let y: F32 = 0.55+0.52*cast<F32>(k);
            if !bt_ray(s,AkVec3(u.pos.x,y,u.pos.z),AkVec3(next.x,y,next.z),0.317) { return false; }
        }
        return true;
    }

    fn bt_pose(s: &mut AkScene,u: FtSquadUnit) -> Unit {
        let scale: F32 = u.size;
        let stride: F32 = ak_math_saturate(u.speed*0.56);
        let drop: F32 = ak_math_saturate(cast<F32>(u.fall)/36.0);
        let dead: F32 = drop*drop*(3.0-2.0*drop);
        let pivot: AkVec3 = bt_offset(u.pos,0.0,scale*(0.028*stride*sin(2.0*u.cycle)-dead*0.648),0.0);
        let root: AkQuat = ak_transform_quat_from_euler(AkVec3(-88.0*dead,u.yaw,dead*12.0*u.side));
        let back: AkVec3 = AkVec3(u.pitch*0.35-7.5*u.stagger-4.0*u.kick,0.0,-1.7*stride*cos(u.cycle)+u.stagger*7.0*u.side);
        let aim: AkQuat = ak_geo_quat_multiply(root,ak_transform_quat_from_euler(back));
        bt_put(s,u.rig[0],pivot,ak_tree_euler(aim));
        for j in 0..2 {
            let side: F32 = 2.0*cast<F32>(j)-1.0;
            let swing: F32 = sin(u.cycle)*side;
            let lift: F32 = ak_pc_max(0.0,cos(u.cycle)*side)*0.17*stride;
            let ankle: AkVec3 = AkVec3(side*(0.173+dead*0.16),-0.831+lift,0.072*side+swing*0.278*stride);
            let hip: AkVec3 = AkVec3(side*0.173,0.0,0.0);
            let d: F32 = sqrt(ankle.y*ankle.y+ankle.z*ankle.z);
            let bend: F32 = sqrt(ak_pc_max(0.001,0.25-d*d*0.25));
            let knee: AkVec3 = AkVec3(hip.x,ankle.y*0.5+ankle.z*bend/d,ankle.z*0.5-ankle.y*bend/d);
            let joints: Array<AkVec3,3> = array<Array<AkVec3,3>>(hip,knee,ankle);
            for k in 0..3 {
                let point: AkVec3 = ak_geo_add(pivot,ak_geo_rotate(root,ak_geo_scale(joints[k],scale)));
                let mut angle: F32 = 0.0;
                if k < 2 {
                    let dir: AkVec3 = ak_geo_subtract(joints[k+1],joints[k]);
                    angle = atan2(-dir.z,-dir.y)*57.29578;
                }
                let orient: AkQuat = ak_geo_quat_multiply(root,ak_transform_quat_from_euler(AkVec3(angle,0.0,0.0)));
                bt_put(s,u.rig[1+j*3+k],point,ak_tree_euler(orient));
            }
        }
        let weapon: AkQuat = ak_geo_quat_multiply(root,ak_transform_quat_from_euler(AkVec3(u.pitch-u.kick*6.1,0.0,dead*57.0)));
        let gun: AkVec3 = ak_geo_add(pivot,ak_geo_rotate(aim,ak_geo_scale(AkVec3(0.13,0.59,0.32-u.kick*0.119),scale)));
        bt_put(s,u.rig[7],gun,ak_tree_euler(weapon));
        bt_life(s,u.rig[8],u.kick > 0.41 && u.fall == 0);
        if u.kick > 0.41 {
            let flash: AkVec3 = ak_geo_add(gun,ak_geo_rotate(weapon,AkVec3(0.0,0.0,1.083*scale)));
            bt_put(s,u.rig[8],flash,zero<AkVec3>());
        }
    }

    fn bt_wave(f: &mut FtState,s: &mut AkScene,stage: USize) -> Unit {
        let o: &mut FtOp = &mut f.op;
        o.stage = stage; o.age = 0; o.route = 0; o.hold = 0; o.remaining = 0; o.identified = 0;
        for i in 0..19 {
            let u: &mut FtSquadUnit = &mut o.enemy[i];
            if u.stage != stage { continue; }
            u.visible = true; o.remaining = o.remaining+1;
            if stage >= 3 { u.awake = true; u.wait = 89+i*3; }
            for k in 0..8 { bt_life(s,u.rig[k],true); }
            s.physics.bodies[u.body].flags = 3;
            bt_pose(s,*u);
        }
        if stage == 3 || stage == 4 { bt_broadcast(o,stage,171); }
        if stage == 5 { bt_broadcast(o,5,170); }
        for k in 0..4 {
            let mut c: AkVec3 = AkVec3(0.05,0.32,0.58);
            if k < stage && k < 3 { c = AkVec3(0.1,3.8,0.58); }
            if k == stage || (stage == 5 && k == 3) { c = AkVec3(5.3,1.88,0.06); }
            s.world.entities[o.display[k]].surface.emission = c;
        }
        let mut intensity: F32 = 0.26;
        if stage >= 3 { intensity = 1.0; }
        s.world.entities[o.lens].surface.emission = AkVec3(15.0*intensity,6.1*intensity,1.2*intensity);
        s.world.entities[o.lamp].light.intensity = 35.0*intensity*intensity;
        let mut index: USize = stage;
        if stage > 2 { index = 3; }
        o.target = bt_point(&*s,o.panel[index]);
    }

    fn bt_brain(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState) -> Unit {
        let player: AkVec3 = bt_vec(s.physics.bodies[f.body].position);
        let o: &mut FtOp = &mut f.op;
        o.age = o.age+1; o.clock = wrapping_add(o.clock,U64(1));
        if o.flash > 0 { o.flash = o.flash-1; }
        if o.identified > 0 { o.identified = o.identified-1; }
        o.wounded = ak_pc_max(0.0,o.wounded-0.023);
        if o.remaining > 0 && (o.route == 0 || o.steering != f.broken+f.detached || (o.age%12 == 0 && bt_node(player) != o.route)) {
            bt_nav(o,&*s,player); o.steering = f.broken+f.detached;
        }
        let mut nearest: F32 = 9999.0;
        for i in 0..19 {
            let mut u: FtSquadUnit = o.enemy[i];
            if !u.visible { continue; }
            if u.fall > 0 {
                if u.fall < 40 { u.fall = u.fall+1; u.speed = 0.0; u.kick = 0.0; bt_pose(s,u); o.enemy[i] = u; }
                continue;
            }
            if u.stage != o.stage { continue; }
            let v: AkVec3 = ak_geo_subtract(player,u.pos);
            let d: F32 = ak_geo_length(v);
            if d < nearest { nearest = d; o.active = i; }
            let dir: AkVec3 = ak_geo_normalize(AkVec3(v.x,0.0,v.z),AkVec3(0.0,0.0,1.0));
            let axis: AkVec3 = AkVec3(dir.z,0.0,-dir.x);
            let mount: AkVec3 = bt_offset(u.pos,0.0,0.59*u.size,0.0);
            let face: AkVec3 = bt_offset(player,0.0,0.39,0.0);
            u.kick = u.kick*0.68; u.stagger = u.stagger*0.81;
            if o.age == 1 || (o.age+i)%6 == 0 {
                u.sight = d < 42.0 && bt_ray(&*s,mount,face,0.035);
                if u.sight {
                    u.last = player; u.alerted = 160;
                    if d < 31.0 { u.awake = true; }
                }
            }
            if u.alerted > 0 { u.alerted = u.alerted-1; }
            if o.stage == 0 && o.age < 118 && o.shots == 0 && player.z < -17.5 { u.awake = false; }
            if d < 9.0 || o.age > 570 || (o.shots > 0 && d < 29.0) { u.awake = true; }
            let mut move_: AkVec3 = zero<AkVec3>();
            let mut speed: F32 = 0.0;
            if u.awake {
                if u.strafe == 0 { u.side = -u.side; u.strafe = 53+cast<USize>(floor(ak_shot_random(&mut o.rng)*79.0)); }
                u.strafe = u.strafe-1;
                if !u.sight {
                    move_ = bt_path(&*o,u.pos);
                    if u.alerted > 0 && bt_ray(&*s,u.pos,u.last,0.35) {
                        move_ = ak_geo_normalize(AkVec3(u.last.x-u.pos.x,0.0,u.last.z-u.pos.z),move_);
                    }
                    speed = 3.42;
                } else if d > 16.0 || (u.stage >= 3 && d > 10.0) {
                    move_ = ak_geo_normalize(ak_geo_add(dir,ak_geo_scale(axis,u.side*0.32)),dir); speed = 2.67;
                } else if d < 4.1 {
                    move_ = ak_geo_scale(dir,-1.0); speed = 1.65;
                } else if u.strafe > 32 && u.burst == 0 {
                    move_ = ak_geo_scale(axis,u.side); speed = 1.37;
                }
                if u.style == 2 { speed = speed*0.67; }
                if u.stagger > 0.36 { speed = speed*0.31; }
                if speed > 0.0 && ak_geo_length_squared(move_) > 0.0 {
                    let mut delta: AkVec3 = ak_geo_scale(move_,speed/60.0);
                    if !bt_step(&*o,&*s,u,delta,player) {
                        delta = ak_geo_scale(axis,u.side*speed/60.0);
                        if !bt_step(&*o,&*s,u,delta,player) {
                            delta = zero<AkVec3>(); u.side = -u.side; speed = 0.0;
                        }
                    }
                    u.pos = ak_geo_add(u.pos,delta);
                }
                if u.wait > 0 { u.wait = u.wait-1; }
            }
            u.speed = u.speed*0.79+speed*0.21;
            u.cycle = u.cycle+u.speed*0.059;
            if u.cycle > 6.2831853 { u.cycle = u.cycle-6.2831853; }
            let mut look: AkVec3 = dir;
            if !u.sight && speed > 0.05 { look = move_; }
            let mut turn: F32 = atan2(look.x,look.z)*57.29578-u.yaw;
            if turn > 180.0 { turn = turn-360.0; }
            if turn < -180.0 { turn = turn+360.0; }
            u.yaw = u.yaw+ak_math_clamp(turn,-6.8,6.8);
            if u.yaw > 180.0 { u.yaw = u.yaw-360.0; }
            if u.yaw < -180.0 { u.yaw = u.yaw+360.0; }
            u.pitch = -atan2(face.y-mount.y,ak_pc_max(0.05,d))*57.29578;
            s.physics.bodies[u.body].position = bt_world(u.pos);
            bt_pose(s,u);
            if u.sight && u.awake && u.wait == 0 && u.stagger < 0.25 && abs(turn) < 14.0 && d < 34.0 {
                let w: USize = u.rig[7]; let gun: AkVec3 = bt_point(&*s,w);
                let id: AkEntityId = ak_pool_id(&s.world,w);
                if s.world.magazines[w].rounds == 0 {
                    ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(id,3,dir,0));
                    u.wait = 114; u.burst = 0;
                } else if bt_ray(&*s,gun,face,0.018) {
                    if u.burst == 0 { u.burst = 2+u.style; }
                    let error_: F32 = 0.21+0.058*d+u.speed*0.067;
                    let dst: AkVec3 = ak_geo_add(bt_offset(player,0.0,0.23+error_*ft_rand(&mut o.rng)*0.82,0.0),
                        ak_geo_scale(axis,error_*ft_rand(&mut o.rng)));
                    let aim: AkVec3 = ak_geo_normalize(ak_geo_subtract(dst,gun),dir);
                    ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(id,0,aim,0));
                    u.burst = u.burst-1; u.wait = 8; u.kick = 1.0;
                    if u.burst == 0 { u.wait = 80+cast<USize>(floor(ak_shot_random(&mut o.rng)*74.0)); }
                } else { u.wait = 5; u.burst = 0; u.sight = false; }
            }
            o.enemy[i] = u;
        }
        if nearest < 9999.0 && (o.stage >= 3 || (o.remaining <= 2 && o.age > 900)) {
            o.target = bt_offset(o.enemy[o.active].pos,0.0,1.44,0.0);
        }
    }

    fn bt_hide_box(s: &mut AkScene,b: &mut FtBox) -> Unit {
        b.spent = true;
        s.physics.bodies[b.body].flags = 0;
        bt_life(s,b.at,false);
        for k in 0..3 { bt_life(s,b.extras[k],false); }
    }

    fn bt_blast(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState) -> Unit {
        // Use the engine's contact list so a fuel explosion also respects remaining walls.
        for j in 0..8 {
            let b: FtBox = f.op.fuel[j];
            if b.spent || s.world.vitals[b.at].health > 0.0 { continue; }
            bt_hide_box(s,&mut f.op.fuel[j]); f.frame.dirty = true;
            if j == 2 && f.op.stage == 1 { bt_broadcast(&mut f.op,9,147); }
            let mut p: AkWeaponProfile = s.world.entities[f.rpg].weapon; p.blast = 5.94; p.power = 182.0; p.layers = 7;
            let source: AkWorldPosition = bt_world(b.pos); let up: AkVec3 = AkVec3(0.0,1.0,0.0);
            let id: AkEntityId = ak_pool_id(&s.world,b.at); let count: USize = len(&s.physics.colliders);
            if g.arsenal.compute_flights {
                push(&mut g.arsenal.external_blasts,AkBlastRequest(id,source,up,p));
            } else {
                ak_flight_index(&s.physics,&mut g.arsenal,1.0/60.0);
                ak_weapon_blast(s,g,id,p,source,up,count);
            }
            ft_explode(f,s,g,source,up); f.op.destroyed = f.op.destroyed+1;
        }
    }

    fn bt_incoming(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,event: AkShotEvent) -> Unit {
        if event.code != 0 { return; }
        f.op.incoming = wrapping_add(f.op.incoming,U64(1));
        let v: AkVec3 = ak_world_relative(event.point,s.physics.bodies[f.body].position,1024.0);
        let pan: F32 = ak_geo_rotate(ft_view(&*f,&*s,16,9).view,ak_geo_normalize(v,AkVec3(0.0,0.0,1.0))).x;
        f.audio.remote = ak_pc_max(f.audio.remote,0.91/(1.0+ak_geo_length(v)*0.057));
        f.audio.pan = pan;
        ft_fx(f,s,3,ak_world_add_offset(event.point,ak_geo_scale(event.normal,0.9),1024.0),g.elapsed,0.16);
    }

    // Checkpoints represent secured sectors. Keep the missing structural sections and collected supplies.
    fn bt_path_init(o: &mut FtOp) -> Unit {
        let home: Buffer<U8> = ak_install_user(utf8_bytes("."),utf8_bytes("Faultline-BlackTide"),false);
        o.saveFile = ak_asset_join(slice(&home,0,len(&home)),utf8_bytes("Tide.akcp"));
        o.live = true;
    }
    fn bt_save(o: &FtOp, p: FtProgress) -> Bool {
        let mut a: AkArchive = ak_archive_new("AKTIDE01",o.key);
        ak_put32(&mut a,cast<U32>(p.stage)); ak_put32(&mut a,p.boxes); ak_put32(&mut a,p.fuel);
        for j in 0..16 { ak_put32(&mut a,p.removed[j]); }
        ak_put64(&mut a,p.shots); ak_put64(&mut a,p.hits); ak_put32(&mut a,cast<U32>(p.deaths)); ak_put64(&mut a,p.time);
        return ak_archive_write(slice(&o.saveFile,0,len(&o.saveFile)),&mut a,"AKTIDE01",o.key) == 0;
    }
    fn bt_restore(o: &mut FtOp) -> Bool {
        let mut path: Buffer<U8> = ak_text_copy(slice(&o.saveFile,0,len(&o.saveFile)));
        for i in 0..2 {
            let raw: OsRead = os_file_read(slice(&path,0,len(&path)),136);
            if raw.status == 0 && len(&raw.bytes) == 136 && ak_archive_check(&raw.bytes,"AKTIDE01",o.key) {
                let mut a: AkArchive = AkArchive(move raw.bytes,32,false,true);
                let mut p: FtProgress = zero<FtProgress>();
                p.stage = cast<USize>(ak_take32(&mut a)); p.boxes = ak_take32(&mut a); p.fuel = ak_take32(&mut a);
                for k in 0..16 { p.removed[k] = ak_take32(&mut a); }
                p.shots = ak_take64(&mut a); p.hits = ak_take64(&mut a); p.deaths = cast<USize>(ak_take32(&mut a)); p.time = ak_take64(&mut a);
                if !a.bad && p.stage > 0 && p.stage <= 4 && p.boxes < 64 && p.fuel < 256 && p.deaths < 1000000 {
                    o.check_ = p; return true;
                }
            }
            ak_text_append(&mut path,utf8_bytes(".bak"));
        }
        return false;
    }
    fn bt_checkpoint(f: &mut FtState) -> Unit {
        let mut p: FtProgress = zero<FtProgress>();
        p.stage = f.op.stage; p.deaths = f.op.check_.deaths;
        p.time = f.op.clock; p.shots = f.op.shots; p.hits = f.op.hits;
        for i in 0..8 {
            if f.op.fuel[i].spent { p.fuel = p.fuel | (U32(1) << cast<U32>(i)); }
            if i < 6 && f.op.boxes[i].spent { p.boxes = p.boxes | (U32(1) << cast<U32>(i)); }
        }
        for i in 1..len(&f.parts) {
            if f.parts[i].state >= 2 {
                let n: USize = (i-1)/32;
                p.removed[n] = p.removed[n] | (U32(1) << cast<U32>((i-1)%32));
            }
        }
        f.op.check_ = p;
        if f.op.live { f.op.saved = bt_save(&f.op,p); }
        if f.op.live && !f.op.saved { bt_broadcast(&mut f.op,7,210); }
        else if p.stage < 3 { bt_broadcast(&mut f.op,p.stage,192); }
    }

    fn bt_deploy(f: &mut FtState,s: &mut AkScene) -> Unit {
        let p: FtProgress = f.op.check_;
        if p.stage == 0 { return; }
        f.op.shots = p.shots; f.op.hits = p.hits; f.op.clock = p.time;
        for i in 1..len(&f.parts) {
            if f.parts[i].profile == 0 || (p.removed[(i-1)/32] & (U32(1) << cast<U32>((i-1)%32))) == 0 { continue; }
            let m: FtMember = f.parts[i];
            f.parts[i].state = 3; s.physics.bodies[m.body].flags = 0; bt_life(s,m.at,false);
            f.broken = f.broken+1;
        }
        for j in 0..len(&f.trim) {
            let d: FtTrim = f.trim[j];
            if f.parts[d.parent].state == 3 { bt_life(s,d.at,false); s.world.entities[d.at].light.intensity = 0.0; }
        }
        for i in 0..8 {
            if (p.fuel & (U32(1) << cast<U32>(i))) != 0 { bt_hide_box(s,&mut f.op.fuel[i]); f.op.destroyed = f.op.destroyed+1; }
            if i < 6 && (p.boxes & (U32(1) << cast<U32>(i))) != 0 { bt_hide_box(s,&mut f.op.boxes[i]); }
        }
        for j in 0..19 {
            let u: FtSquadUnit = f.op.enemy[j];
            if u.stage < p.stage { f.op.kills = f.op.kills+1; }
            f.op.enemy[j].visible = false; s.physics.bodies[u.body].flags = 0;
            for k in 0..9 { bt_life(s,u.rig[k],false); }
        }
        let mut k: USize = p.stage-1;
        if k > 2 { k = 2; }
        let panel: AkVec3 = bt_point(&*s,f.op.panel[k]);
        let mut respawn: AkVec3 = AkVec3(panel.x,0.96,panel.z-1.6);
        f.yaw = 0.0; f.pitch = 0.0;
        if p.stage == 1 { respawn.x = -0.5; }
        if p.stage == 2 { respawn.x = 0.13; }
        if p.stage == 3 { f.yaw = 180.0; }
        if p.stage == 4 { f.yaw = 55.0; respawn.x = 1.53; respawn.z = panel.z-0.31; }
        s.physics.bodies[f.body].position = bt_world(respawn);
        bt_put(s,f.op.player,respawn,zero<AkVec3>());
        bt_wave(f,s,p.stage);
        f.op.saved = true;
        if p.stage < 3 { bt_broadcast(&mut f.op,8,130); }
    }

    fn bt_pickup(f: &mut FtState,s: &mut AkScene) -> Unit {
        let o: &mut FtOp = &mut f.op;
        let pos: AkVec3 = bt_vec(s.physics.bodies[f.body].position);
        for j in 0..6 {
            let item: FtBox = o.boxes[j];
            if item.spent || bt_dist(pos,item.pos) > 1.94 { continue; }
            let mut hp: AkVitalState = s.world.vitals[o.player];
            if hp.health >= 100.0 && hp.armor >= 24.0 && s.world.magazines[f.ar].spare >= 144 && s.world.magazines[f.rpg].spare >= 3 { continue; }
            hp.health = ak_pc_min(100.0,hp.health+65.0); hp.armor = 24.0;
            s.world.vitals[o.player] = hp; o.health = hp.health; o.armor = hp.armor;
            s.world.magazines[f.ar].spare = s.world.magazines[f.ar].spare+72;
            s.world.magazines[f.rpg].spare = s.world.magazines[f.rpg].spare+2;
            if s.world.magazines[f.ar].spare > 216 { s.world.magazines[f.ar].spare = 216; }
            if s.world.magazines[f.rpg].spare > 6 { s.world.magazines[f.rpg].spare = 6; }
            bt_hide_box(s,&mut o.boxes[j]); f.frame.dirty = true; bt_broadcast(o,6,137); f.audio.radio = 0.75;
        }
    }

    fn bt_duration(o: &FtOp) -> USize {
        if o.stage == 1 && !o.fuel[2].spent { return 250; }
        return 66;
    }
    fn bt_objective(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,key: FtInput) -> Unit {
        let v: AkVitalState = s.world.vitals[f.op.player];
        if v.health < f.op.health || v.armor < f.op.armor {
            f.op.wounded = 1.0; f.op.hostileHits = wrapping_add(f.op.hostileHits,U64(1));
            f.shake = ak_pc_max(0.39,f.shake); f.audio.tones[5] = 0.91;
            if v.source.index > 0 && cast<USize>(v.source.index) <= len(&s.world.entities) {
                let ray: AkVec3 = ak_geo_subtract(bt_point(&*s,cast<USize>(v.source.index)-1),bt_vec(s.physics.bodies[f.body].position));
                f.op.pain = atan2(ray.x,ray.z);
            }
            f.op.hold = 0;
        }
        f.op.health = v.health; f.op.armor = v.armor;
        if v.health <= 0.0 || s.physics.bodies[f.body].position.y < -2.0 {
            f.op.outcome = 2; f.op.check_.deaths = f.op.check_.deaths+1;
            return;
        }
        for j in 0..19 {
            let mut u: FtSquadUnit = f.op.enemy[j];
            if !u.visible || u.fall > 0 { continue; }
            let vital: AkVitalState = s.world.vitals[u.anchor];
            if vital.hit == g.ticks {
                u.stagger = 1.0; u.awake = true; u.side = -u.side;
                if vital.source.index == cast<U32>(f.rpg+1) || vital.source.index == cast<U32>(f.ar+1) {
                    f.op.hits = wrapping_add(f.op.hits,U64(1));
                    f.hit = 1.01; f.op.identified = 12;
                }
            }
            if vital.health <= 0.0 {
                u.fall = 1; u.kick = 0.0; u.speed = 0.0;
                f.op.remaining = f.op.remaining-1; f.op.kills = f.op.kills+1;
                f.audio.tones[3] = 0.68; f.op.identified = 23; f.hit = 1.0;
                s.physics.bodies[u.body].flags = 0;
                ft_fx(f,s,3,bt_world(u.pos),g.elapsed,0.66);
                ft_fx(f,s,2,bt_world(u.pos),g.elapsed,0.29);
                bt_life(s,u.rig[8],false);
                if f.op.remaining == 0 { f.audio.radio = 1.0; }
            }
            f.op.enemy[j] = u;
        }
        bt_pickup(f,s);
        if f.op.remaining == 0 && (f.op.stage == 3 || f.op.stage == 4) {
            let wave: USize = f.op.stage+1;
            bt_wave(f,s,wave);
            if wave == 4 { bt_checkpoint(f); }
        }
        let mut node: USize = f.op.stage;
        if node > 2 { node = 3; }
        let target: AkVec3 = bt_point(&*s,f.op.panel[node]);
        if f.op.remaining == 0 {
            f.op.target = target;
            if f.op.stage == 1 && !f.op.fuel[2].spent { f.op.target = f.op.fuel[2].pos; }
        }
        let pos: AkVec3 = bt_vec(s.physics.bodies[f.body].position);
        f.op.action = bt_dist(pos,target) < 2.64;
        if f.op.action && key.interact && f.op.remaining == 0 && !key.fire && f.op.wounded < 0.82 {
            f.op.hold = f.op.hold+1;
            if f.op.hold == 12 { f.audio.radio = 0.54; }
            if f.op.hold >= bt_duration(&f.op) {
                f.audio.radio = 1.0; f.op.hold = 0; f.op.action = false;
                if f.op.stage == 5 {
                    f.op.depart = 1; f.slow = false; f.audio.tones[1] = 0.79;
                    bt_life(s,f.rifles[0],false); bt_life(s,f.rifles[1],false);
                    s.world.entities[f.flash].light.intensity = 0.0;
                    s.world.entities[f.firelight].light.intensity = 0.0;
                    return;
                }
                let next: USize = f.op.stage+1;
                bt_wave(f,s,next); bt_checkpoint(f);
            }
        } else { f.op.hold = 0; }
        if f.op.stage >= 3 {
            let t: F32 = cast<F32>(f.ticks%240)*0.02617994;
            let spot: F32 = ak_pc_max(0.0,cos(t));
            let beam: F32 = spot*spot*spot*spot;
            s.world.entities[f.op.lamp].light.intensity = 8.0+beam*73.0;
            s.world.entities[f.op.lens].surface.emission = AkVec3(1.0+25.0*beam,0.76+15.0*beam,0.28+6.0*beam);
        }
    }

    // Test driver feeds only the ordinary mouse and key commands. No damage or objective shortcuts.
    fn bt_route_input(f: &FtState,s: &AkScene,step: USize) -> FtInput {
        let o: &FtOp = &f.op; let mut key: FtInput = zero<FtInput>();
        let eye: AkVec3 = bt_vec(ft_eye(f,s)); let mut best: F32 = 200.0;
        let mut target: AkVec3 = o.target;
        let mut walk: AkVec3 = target;
        if o.stage < 3 && o.remaining > 0 { walk = bt_point(s,o.panel[o.stage]); }
        if o.remaining > 0 {
            for j in 0..19 {
                let u: FtSquadUnit = o.enemy[j];
                if u.stage != o.stage || u.fall > 0 { continue; }
                let aim: AkVec3 = bt_offset(u.pos,0.0,0.42,0.0); let distance: F32 = bt_dist(aim,eye);
                if distance < best && bt_ray(s,eye,aim,0.024) { target = aim; best = distance; }
            }
        }
        let mut shooting: Bool = best < 120.0;
        if !shooting && o.stage == 1 && !o.fuel[2].spent && o.remaining == 0 {
            target = bt_offset(o.fuel[2].pos,0.0,0.19,0.0);
            shooting = bt_ray(s,eye,ak_geo_add(target,ak_geo_scale(ak_geo_normalize(ak_geo_subtract(eye,target),AkVec3(0.0,0.0,-1.0)),0.58)),0.012);
        }
        if !shooting {

            if (o.stage < 3 || o.stage == 5) && o.remaining == 0 { walk = o.target; if o.stage < 3 { walk = bt_point(s,o.panel[o.stage]); } }
            if o.stage == 5 && eye.x < 9.0 {
                walk = AkVec3(10.3,1.1,48.66);
                if eye.z < 47.83 && eye.x < 3.2 { walk = AkVec3(1.34,1.1,48.32); }
            }
            if eye.z < -4.4 && o.stage == 0 { walk = AkVec3(-0.56,1.2,-2.61); }
            else if eye.z < 4.7 && o.stage == 0 { walk = AkVec3(0.39,1.2,5.6); }
            if o.stage == 1 && eye.z < 16.4 { walk = AkVec3(-0.91,1.2,17.4); }
            else if o.stage == 1 && eye.z < 23.0 { walk = AkVec3(-1.1,1.2,25.0); }
            if o.stage == 2 && eye.z < 38.3 { walk = AkVec3(0.55,1.2,39.7); }
            else if o.stage == 2 && eye.z < 44.6 { walk = AkVec3(1.43,1.2,46.3); }
            if o.remaining != 0 && (bt_dist(eye,walk) < 3.2 || o.stage >= 3 || o.age > 1050) {
                walk = o.enemy[o.active].pos;
            }
            target = walk;
            if o.action && o.remaining == 0 { key.interact = true; target = o.target; }
            else { key.forward = 1.0; key.run = true; if step%60 == 2 { key.jump = true; } }
        }
        let rel: AkVec3 = ak_geo_subtract(target,eye);
        let mut yaw: F32 = atan2(rel.x,rel.z)*57.29578-f.yaw;
        if yaw > 180.0 { yaw = yaw-360.0; }
        if yaw < -180.0 { yaw = yaw+360.0; }
        key.dx = ak_math_clamp(yaw,-13.0,13.0);
        let pitch: F32 = -atan2(rel.y,ak_pc_max(0.001,sqrt(rel.x*rel.x+rel.z*rel.z)))*57.29578;
        key.dy = ak_math_clamp(pitch-f.pitch,-7.0,7.0);
        if shooting {
            key.fire = abs(yaw) < 2.0 && abs(pitch-f.pitch) < 2.0;
            if s.world.magazines[f.ar].rounds == 0 { key.reload = true; }
        } else if abs(yaw) > 40.0 { key.forward = 0.0; }
        return key;
    }
    fn bt_sim(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,lib: &mut AkMeshLibrary,n: USize,mode: USize) -> Bool {
        let mut solver: AkVkStructure = zero<AkVkStructure>();
        return bt_run(f,s,g,lib,n,mode,&mut solver);
    }

    fn ft_solver_report(solver: &AkVkStructure, g: &AkGameState) -> Unit {
        ft_num("Vulkan sweeps=",solver.rounds.traces); ft_num(" hits=",solver.rounds.hits);
        ft_num(" blasts=",solver.rounds.waves); ft_num(" CPU flights=",g.arsenal.scalar_steps);
        ft_num(" packets=",solver.rounds.packets); ft_num(" upBytes=",solver.rounds.uploads);
        ft_num(" downBytes=",solver.rounds.downloads); ft_num(" wait_us=",solver.wait_ns/1000);
        ft_num(" polls=",solver.fence_polls); os_console(utf8_bytes("\n"),false);
        ft_num("Vulkan resident bodies=",solver.retained); ft_num(" savedUploadBytes=",solver.saved);
        os_console(utf8_bytes("\n"),false);
        ft_num("Vulkan surfaces=",solver.surfaces); ft_num(" quads=",solver.faces);
        ft_num(" boxes=",solver.boxes); ft_num(" CPU surfaces=",solver.cpu_meshes); os_console(utf8_bytes("\n"),false);
    }

    fn bt_compute(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,lib: &mut AkMeshLibrary,n: USize,mode: USize) -> Bool {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return false; }
        unsafe {
            let mut device: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&loader.api);
            if ak_vk_device_open(&loader.api,resource_get_mut(&mut device),VkExtent2D(128,128),1,16).result != 0 { return false; }
            let mut solver: AkVkStructure = zero<AkVkStructure>();
            let opened: AkVkStatus = ak_vk_structure_open(&mut solver,&loader.api,resource_get(&device));
            if opened.result != 0 { os_console(utf8_bytes(opened.operation),true); return false; }
            if mode == 13 { return bt_gpu_test(f,s,g,&lib.workers,&mut solver); }
            let started: U64 = os_monotonic_ns();
            let success: Bool = bt_run(f,s,g,lib,n,mode,&mut solver);
            let done: Bool = ft_receive(f,s,g,&lib.workers,&mut solver);
            ft_num("steps_us=",saturating_sub(os_monotonic_ns(),started)/1000);
            ft_num(" VK batches=",solver.steps); ft_num(" load solves=",solver.solves); ft_num(" body steps=",solver.contacts); ft_num(" GPU impact jobs=",solver.perforations);
            os_console(utf8_bytes("\n"),false);
            ft_solver_report(&solver,&*g);
            return success && done && solver.solves != 0 && (mode != 2 || n < 480 ||
                (solver.contacts != 0 && solver.rounds.hits > 0 && solver.rounds.waves >= 4 && g.arsenal.scalar_steps == 0 && solver.surfaces > 0));
        }
    }

    fn bt_edge_start(f: &mut FtState, s: &mut AkScene) -> Unit {
        s.physics.bodies[f.body].position = bt_world(AkVec3(4.7,0.94,-20.8));
        f.yaw = 0.0; f.pitch = -1.0;
    }

    fn bt_edge_input(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, j: USize, k: &mut FtInput) -> Unit {
        // Maintain the diagnostic observer without disabling AI, damage
        // or impacts. The authoritative health lives in the ECS.
        if s.world.vitals[f.op.player].health < 40.0 {
            s.world.vitals[f.op.player].health = 100.0;
            f.op.health = 100.0;
        }
        if j < 640 {
            // Four buildings. Send live blast requests to the first-storey
            // supports through exactly the same queue as the fuel tanks.
            if j < 42*6 && j%6 == 0 {
                let index: USize = j/6;
                let mut id: USize = 1+index;
                if index >= 12 {
                    let pier: USize = (index-12)%10;
                    id = 102+(index-12)/10*39+pier;
                    if pier == 8 { id = id+17; }
                    if pier == 9 { id = id+23; }
                }
                let source: AkWorldPosition = s.physics.bodies[f.parts[id].body].position;
                let mut p: AkWeaponProfile = s.world.entities[f.rpg].weapon;
                p.blast = 3.1; p.power = 168.0; p.layers = 7;
                let up: AkVec3 = AkVec3(0.0,1.0,0.0);
                push(&mut g.arsenal.external_blasts,AkBlastRequest(ak_pool_id(&s.world,f.rpg),source,up,p));
                ft_explode(f,s,g,source,up);
            }
            if j >= 270 && j < 320 { k.forward = -1.0; k.run = true; }
        } else {
            let eye: AkVec3 = bt_vec(ft_eye(&*f,&*s));
            f.yaw = atan2(-10.0-eye.x,3.74-eye.z)*57.29578;
            if j >= 1000 && j < 1360 { f.yaw = 180.0; }
            f.pitch = 0.8; f.shake = 0.0;
        }
    }

    fn bt_run(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,lib: &mut AkMeshLibrary,n: USize,mode: USize,solver: &mut AkVkStructure) -> Bool {
        if mode == 10 {
            bt_edge_start(f,s);
            bt_edge_profile(f,s,lib);
        }
        if mode == 8 {
            let stand: AkVec3 = AkVec3(-14.0,1.13,5.12);
            s.physics.bodies[f.body].position = bt_world(stand);
            bt_put(s,f.op.player,stand,zero<AkVec3>());
            f.yaw = 0.0; f.pitch = 15.0;
        }
        for j in 0..n {
            let mut k: FtInput = zero<FtInput>();
            if mode == 10 {
                bt_edge_input(f,s,g,j,&mut k);
            }
            if mode == 7 && f.op.depart == 0 { k = bt_route_input(&*f,&*s,j); }
            if mode == 8 {
                k.fire = j < 84;
                if j < 84 { k.dx = 0.22; k.dy = 0.06; }
                else if j == 84 { k.dy = 21.0; k.dx = -8.0; }
            } else if mode != 7 && mode != 10 { k = ft_example(j,mode); }
            if !ft_tick(f,s,g,&lib.workers,k,solver) { return false; }
            ft_sound(&mut f.audio,false);
            if f.op.outcome != 0 { break; }
            if j%120 == 0 { ft_report(&*f,&*g,&*s); }
        }
        ft_report(&*f,&*g,&*s);
        if mode == 10 {
            if f.ticks != cast<U64>(n) { return false; }
            if !ft_receive(f,s,g,&lib.workers,solver) { return false; }
            let eye: AkVec3 = bt_vec(ft_eye(&*f,&*s));
            f.yaw = atan2(-10.0-eye.x,3.74-eye.z)*57.29578; f.pitch = 0.8; f.shake = 0.0;
            ft_hands(f,s,g,false);
            for i in 0..4 {
                let mut start: USize = 1; let mut end: USize = 92;
                if i > 0 { start = 102+(i-1)*39; end = start+39; }
                let mut intact: U64 = 0; let mut loose: U64 = 0;
                for k in start..end {
                    if f.parts[k].state == 0 { intact = intact+1; }
                    if f.parts[k].state == 2 { loose = loose+1; }
                }
                ft_num("house=",cast<U64>(i+1)); ft_num(" attached=",intact); ft_num(" loose=",loose);
                os_console(utf8_bytes("\n"),false);
            }
            bt_edge_profile(f,s,lib);
        }
        return true;
    }

    fn bt_edge_profile(f: &FtState, s: &AkScene, lib: &AkMeshLibrary) -> Unit {
        for direction in 0..2 {
            let mut eye: AkRasterCamera = ft_view(f,s,1280,720);
            if direction == 1 { eye.view = ak_transform_quat_from_euler(AkVec3(0.0,180.0,0.0)); }
            if direction == 0 {
                let pos: AkVec3 = bt_vec(eye.position);
                let yaw: F32 = atan2(-10.0-pos.x,3.74-pos.z)*57.29578;
                let q: AkQuat = ak_transform_quat_from_euler(AkVec3(0.8,yaw,0.0));
                eye.view = AkQuat(-q.x,-q.y,-q.z,q.w);
            }
            let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
            let mut sum: U64 = 0;
            for j in 0..13 {
                let start: U64 = os_monotonic_ns();
                let mut scene: AkVkScene = ak_vk_collect_scene(&s.world,eye,lib,true,true,&mut cache);
                ak_vk_return_packet(&mut cache,&mut scene);
                if j != 0 { sum = sum+saturating_sub(os_monotonic_ns(),start); }
                if j == 12 {
                    ft_num("edge ticks=",f.ticks); ft_num(" away=",cast<U64>(direction));
                    ft_num(" scene_us=",sum/12000); ft_num(" vertices=",cast<U64>(len(&scene.vertices)));
                    ft_num(" indices=",cast<U64>(len(&scene.indices))); ft_num(" direct=",cast<U64>(len(&scene.draws)));
                    ft_num(" cutInstances=",cast<U64>(len(&scene.cut_draws)));
                    os_console(utf8_bytes("\n"),false);
                }
                // This is a CPU packet benchmark only. Repeat with the
                // residency flag that a successful frame submission sets.
                if j == 12 { cache.ready = scene.keep_meshes; }
            }
            let hot: AkVkScene = ak_vk_collect_scene(&s.world,eye,lib,true,true,&mut cache);
            ft_num("packetReuse=",cast<U64>(hot.cut_reused));
            ft_num(" residentVertices=",cast<U64>(hot.resident_vertices));
            os_console(utf8_bytes("\n"),false);
        }
    }

    fn bt_center_text(h: &mut AkHud,x: I32,y: I32,w: I32,size: U32,color: U32,text: Utf8) -> Unit {
        ak_pause_text(h,AkRect(x-w/2,y,w,cast<I32>(size)+6),size,4,color,utf8_bytes(text));
    }
    fn bt_marker(h: &mut AkHud,f: &FtState,s: &AkScene,w: I32,d: I32) -> Unit {
        let o: &FtOp = &f.op; let x: I32 = w/2; let y: I32 = d/2;
        let eye: AkRasterCamera = ft_view(f,s,cast<USize>(w),cast<USize>(d));
        let p: AkVec3 = ak_geo_subtract(o.target,bt_vec(eye.position));
        let rel: AkVec3 = ak_geo_rotate(eye.view,p);
        let depth: F32 = ak_pc_max(0.01,rel.z);
        let mut dx: I32 = ak_ui_round(cast<F32>(x)*rel.x/(depth*eye.tangent_x));
        let mut dy: I32 = ak_ui_round(cast<F32>(y)*rel.y/(depth*eye.tangent_y));
        if rel.z < 0.02 {
            dx = x; if rel.x < 0.0 { dx = -x; } dy = 0;
        }
        let edge: Bool = dx > x-41 || dx < 41-x;
        let px: I32 = ak_ui_max(42,ak_ui_min(w-42,x+dx));
        let py: I32 = ak_ui_max(125,ak_ui_min(d-145,y-dy-34));
        let mut col: U32 = 0xffffbf58;
        if o.remaining == 0 { col = 0xff70ecce; }
        if o.remaining > 0 && (o.stage >= 3 || (o.remaining <= 2 && o.age > 900)) { col = 0xffff7752; }
        if !o.action || o.remaining > 0 {
            if edge {
                let mut side: I32 = 1; if px < x { side = -1; }
                for j in 0..10 { let a: I32 = cast<I32>(j); ft_rect(h,px+side*a,py-9+a,2,19-a*2,col); }
            } else {
                for j in 0..9 {
                    let k: I32 = cast<I32>(j);
                    let a: I32 = 8-k;
                    ft_rect(h,px-a-1,py-k-1,3,3,col); ft_rect(h,px+a-1,py-k-1,3,3,col);
                    ft_rect(h,px-a-1,py+k-1,3,3,col); ft_rect(h,px+a-1,py+k-1,3,3,col);
                }
            }
            ft_rect(h,px-21,py+13,42,19,0xbf081321);
            let mut range_: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut range_,cast<U64>(floor(ak_geo_length(p)+0.5)));
            ak_text_append(&mut range_,utf8_bytes(" м"));
            ak_pause_text(h,AkRect(px-21,py+13,42,19),12,4,0xfffcf8ea,slice(&range_,0,len(&range_)));
        }
        if o.wounded > 0.01 {
            let a: F32 = o.pain-f.yaw*0.017453293;
            let alpha: U32 = cast<U32>(floor(o.wounded*237.0)) << 24;
            for k in 0..34 {
                let angle: F32 = a+(cast<F32>(k)-16.5)*0.024;
                ft_rect(h,x+ak_ui_round(99.0*sin(angle))-2,y-ak_ui_round(99.0*cos(angle))-2,5,5,alpha | U32(0xff4630));
            }
            for k in 0..9 {
                let i: I32 = cast<I32>(k)*3;
                let red: U32 = (cast<U32>(floor(o.wounded*(cast<F32>(9)-cast<F32>(k))*15.0)) << 24) | U32(0xac160f);
                ft_rect(h,0,i,w,3,red); ft_rect(h,0,d-i-3,w,3,red);
                ft_rect(h,i,0,3,d,red); ft_rect(h,w-i-3,0,3,d,red);
            }
        }
    }

    fn bt_display(h: &mut AkHud,f: &FtState,s: &AkScene,w: I32,d: I32) -> Unit {
        let x: I32 = w/2; let y: I32 = d/2;
        let ink: U32 = 0xe10c1820; let dim: U32 = 0xffb7c8cd; let white: U32 = 0xfff9f8ed;
        let gold: U32 = 0xffffba55; let mint: U32 = 0xff75e4c4; let red: U32 = 0xffff7650;
        let o: &FtOp = &f.op;
        let sectors: Array<Utf8,6> = array<Array<Utf8,6>>("01   /   ПРИЧАЛ","02   /   СТАНЦИЯ","03   /   МАЯК","04   /   ОБОРОНА","04   /   ОБОРОНА","05   /   ЭВАКУАЦИЯ");
        let titles: Array<Utf8,6> = array<Array<Utf8,6>>("Зачистить причал","Зачистить станцию","Пробиться к маяку","Отбить атаку с тыла","Удержать маяк","Вызвать эвакуацию");
        let acts: Array<Utf8,4> = array<Array<Utf8,4>>("Взломать узел связи","Восстановить питание","Зажечь маяк","Вызвать эвакуацию");
        let messages: Array<Utf8,10> = array<Array<Utf8,10>>("Подавите патруль и откройте канал связи.","Канал открыт. Пробейтесь к подстанции.","Есть питание. Запустите маяк.","Контратака со стороны посёлка!","Вторая волна! Прикрывайте берег.","Путь свободен. К терминалу на востоке.","Боезапас, броня и здоровье пополнены.","Ошибка записи. Точка доступна до выхода.","Возвращение на контрольную точку.","Передатчик помех уничтожен.");
        let mut phase: USize = o.stage; if phase >= 3 { phase = 3; }
        let mut label: Utf8 = titles[o.stage];
        if o.remaining == 0 { label = acts[phase]; }
        if o.stage == 1 && !o.fuel[2].spent && o.remaining == 0 { label = "Взорвать красный бак"; }
        ft_rect(h,23,23,268,77,ink); ft_rect(h,23,23,4,77,gold);
        ft_text(h,40,31,187,13,gold,sectors[o.stage]);
        ft_text(h,40,53,248,19,white,label);
        for j in 0..5 {
            let mut color: U32 = 0xff475963; let mut progress: USize = o.stage;
            if progress > 3 { progress = progress-1; }
            if j < progress { color = mint; }
            if j == progress { color = gold; }
            ft_rect(h,41+cast<I32>(j)*48,86,44,3,color);
        }
        if o.remaining > 0 {
            ft_rect(h,229,29,49,21,0xff3f2928);ft_text(h,236,30,17,14,red,"×");
            ft_value(h,255,30,25,14,white,cast<U64>(o.remaining),"");
        }
        if w >= 858 {
            ft_rect(h,w-197,23,174,44,ink); ft_text(h,w-183,28,84,12,dim,"ЦЕЛИ");
            ft_value(h,w-180,43,78,14,white,cast<U64>(o.kills)," / 19");
            ft_text(h,w-110,28,88,12,dim,"ОБЛОМКИ");
            ft_value(h,w-102,43,76,14,gold,cast<U64>(f.broken),"");
            if f.fps > 0 {
                ft_rect(h,w-197,71,174,23,ink);
                ft_value(h,w-183,73,80,13,dim,cast<U64>(f.fps)," FPS");
                let mut rate: U32 = mint;
                if f.sim_hz < 56 && !f.slow { rate = gold; }
                ft_value(h,w-102,73,76,13,rate,f.sim_hz," Hz");
            }
        }
        if f.slow { ft_rect(h,23,105,117,25,ink); ft_text(h,35,107,105,13,gold,"ВРЕМЯ  ×0.25"); }
        if f.audio.muted { ft_rect(h,144,105,91,25,ink); ft_text(h,155,107,78,13,dim,"БЕЗ ЗВУКА"); }
        ft_rect(h,23,d-99,205,73,ink); ft_rect(h,23,d-99,4,73,mint);
        let mut tint: U32 = mint; if o.health < 36.0 { tint = red; }
        ft_text(h,39,d-88,24,20,tint,"+"); ft_value(h,60,d-89,66,21,white,cast<U64>(floor(o.health+0.5)),"");
        ft_text(h,129,d-84,57,12,dim,"БРОНЯ"); ft_value(h,189,d-86,35,15,white,cast<U64>(floor(o.armor+0.5)),"");
        ft_rect(h,40,d-54,169,8,0xff364854); ft_rect(h,40,d-54,ak_ui_round(1.69*o.health),8,tint);
        ft_rect(h,40,d-41,169,3,0xff334452); ft_rect(h,40,d-41,ak_ui_round(7.04*o.armor),3,0xff9ddcff);
        bt_marker(h,f,s,w,d);
        if o.action && o.remaining == 0 {
            ft_rect(h,x-154,y+80,308,46,ink);
            let mut action: Utf8 = acts[phase];
            if o.stage == 1 && !o.fuel[2].spent { action = "Обойти помехи вручную"; }
            ft_rect(h,x-141,y+90,26,24,gold); ft_text(h,x-133,y+92,20,14,ink,"F");
            ft_text(h,x-104,y+91,234,15,white,action);
            ft_rect(h,x-154,y+122,ak_ui_round(308.0*cast<F32>(o.hold)/cast<F32>(bt_duration(o))),4,gold);
        } else if o.action && o.remaining != 0 && o.stage < 3 {
            ft_rect(h,x-138,y+87,276,29,ink); bt_center_text(h,x,y+90,270,14,gold,"Сначала устраните патруль");
        }
        if o.flash > 0 && w >= 840 {
            ft_rect(h,x-199,d-80,398,49,ink);
            let mut header: Utf8 = "РАДИО    /    БЕРЕГ";
            if o.flashKind == 1 || o.flashKind == 2 { header = "КОНТРОЛЬНАЯ ТОЧКА"; }
            if o.flashKind == 6 { header = "СНАБЖЕНИЕ"; }
            ft_text(h,x-183,d-77,362,12,mint,header);
            ft_text(h,x-183,d-58,370,15,white,messages[o.flashKind]);
        } else if o.clock < 726 && w >= 860 {
            ft_rect(h,x-180,d-61,360,29,ink);
            bt_center_text(h,x,d-58,350,13,white,"1 / 2   Оружие     R   Магазин     F   Действие     Esc   Помощь");
        }
    }
    fn bt_result(h: &mut AkHud,f: &FtState,x: I32,y: I32) -> Unit {
        let op: &FtOp = &f.op;
        let win: Bool = op.outcome == 1;
        let mut color: U32 = 0xffff7650; let mut title: Utf8 = "Связь потеряна";
        let mut next: Utf8 = "ENTER    /    С КОНТРОЛЬНОЙ ТОЧКИ";
        if win { color = 0xff75e4c4; title = "Маяк работает"; next = "ENTER    /    ПРОЙТИ ЗАНОВО"; }
        ft_rect(h,0,0,x*2,y*2,0x99061118);
        ft_rect(h,x-229,y-159,458,320,0xf50b1922); ft_rect(h,x-229,y-159,458,4,color);
        ft_text(h,x-196,y-131,407,14,color,"FAULTLINE     /     ЧЁРНЫЙ ПРИЛИВ");
        ft_text(h,x-196,y-103,410,33,0xfff8f6ec,title);
        let labs: Array<Utf8,4> = array<Array<Utf8,4>>("Цели","Секунд","Выстрелы","Обрушено");
        let vals: Array<U64,4> = array<Array<U64,4>>(cast<U64>(op.kills),op.clock/60,op.shots,cast<U64>(f.broken));
        for j in 0..4 {
            let cx: I32 = x-196+101*cast<I32>(j);
            ft_text(h,cx,y-26,101,13,0xffc7d7dd,labs[j]);ft_value(h,cx,y-3,98,22,0xfff8f6ec,vals[j],"");
        }
        ft_rect(h,x-195,y+57,390,40,color); bt_center_text(h,x,y+65,380,16,0xff10212a,next);
        bt_center_text(h,x,y+111,390,13,0xffc7d7dd,"F5   Новая операция                Q   Выход");
    }

    fn ft_slot(f: &FtState) -> USize { if f.selected == 1 { return f.rpg; } return f.ar; }

    fn ft_hands(f: &mut FtState, s: &mut AkScene, game: &mut AkGameState, shot: Bool) -> Unit {
        let eye: AkWorldPosition = ft_eye(&*f,&*s);
        let q: AkQuat = ft_head(&*f);
        let slot: USize = ft_slot(&*f);
        let ads: F32 = f.scope;
        let mut x: F32 = 0.183*(1.0-ads);
        let mut y: F32 = -0.231+0.102*ads;
        let mut z: F32 = 0.238-0.028*ads;
        let mut radius: F32 = 0.55;
        if f.selected == 1 {
            x = 0.289-0.209*ads; y = -0.294+0.130*ads; z = 0.386-0.107*ads; radius = 0.73;
        }
        let loading: F32 = sin(3.14159265*cast<F32>(s.world.magazines[slot].loading)/s.world.entities[slot].weapon.reload);
        let shake: F32 = f.recoil*(1.0-ads*0.58);
        let step: F32 = f.walking*(1.0-ads);
        let t: F32 = cast<F32>(f.ticks%36000)/60.0;
        x = x+step*0.013*sin(f.stride);
        y = y+0.006*step*cos(2.0*f.stride)+0.002*(1.0-ads)*cos(t*2.6)-0.145*loading-0.162*f.shift;
        z = z-shake*0.047;
        let dir: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let check: AkPhysicsHit = ak_physics_sweep(&s.physics,eye,ak_geo_scale(dir,1.52),0.033,14,s.physics.bodies[f.body].entity);
        let mut stretch: F32 = 1.0;
        if check.hit { stretch = ak_math_clamp(check.time*1.32,0.105,1.0); }
        let gun: AkWorldPosition = ak_world_add_offset(eye,ak_geo_scale(ak_geo_rotate(q,AkVec3(x,y,z)),stretch),1024.0);
        let lean: AkQuat = ak_transform_quat_from_euler(AkVec3(-3.95*(1.0-ads)-3.7*shake-9.0*loading,
            -7.2*(1.0-ads)+14.0*loading,-3.0*(1.0-ads)+35.0*loading+step*sin(f.stride)*1.6));
        let axis: AkQuat = ak_geo_quat_multiply(q,lean);
        let visible: USize = f.rifles[f.selected];
        s.world.entities[f.rifles[1-f.selected]].life.state = 4;
        s.world.entities[visible].life.state = 0;
        s.world.entities[visible].transform.value.scale = AkVec3(stretch,stretch,stretch);
        ft_place(&mut s.world.entities[visible],gun,ak_tree_euler(axis));
        let muzzle: AkWorldPosition = ak_world_add_offset(gun,ak_geo_rotate(axis,AkVec3(0.0,0.0,radius*stretch)),1024.0);
        ft_place(&mut s.world.entities[f.flash],muzzle,zero<AkVec3>());
        s.world.entities[f.flash].light.intensity = ak_pc_max(0.0,(f.recoil-0.42)*3.4);
        s.world.entities[f.firelight].light.intensity = 42.0*f.burn*f.burn;
        if shot { ft_fx(f,s,4,muzzle,game.elapsed,stretch); }
    }

    fn ft_tick(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers, key: FtInput, solver: &mut AkVkStructure) -> Bool {
        if !ft_receive(f,s,g,workers,solver) { return false; }
        s.world.grains.compute_cuts = solver.ready;
        g.arsenal.compute_flights = solver.ready;
        if f.op.outcome != 0 { return true; }
        let seconds: F64 = 1.0/60.0;
        let dt: F32 = cast<F32>(seconds);
        f.ticks = wrapping_add(f.ticks,U64(1));
        ak_rubble_begin(&mut s.world.grains.rubble);
        if f.op.depart != 0 { return bt_depart(f,s,g,workers,key,solver); }
        f.hit = ak_pc_max(0.0,f.hit-0.098); f.recoil = f.recoil*0.676;
        f.shake = f.shake*0.91; f.burn = ak_pc_max(0.0,f.burn-0.042);
        f.shift = ak_pc_max(0.0,f.shift-0.094);
        if key.select_ > 0 && key.select_ <= 2 && key.select_ != f.selected+1 {
            let last: AkEntityId = ak_pool_id(&s.world,ft_slot(&*f));
            ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(last,2,zero<AkVec3>(),0));
            f.selected = key.select_-1; f.shift = 1.0; f.scope = 0.0;
            f.audio.tones[6] = 0.71;
        }
        if key.aim { f.scope = ak_pc_min(1.0,f.scope+0.132); }
        else { f.scope = ak_pc_max(0.0,f.scope-0.154); }
        let sens: F32 = 1.0-0.47*f.scope;
        f.yaw = f.yaw+key.dx*sens;
        if f.yaw > 180.0 { f.yaw = f.yaw-360.0; }
        if f.yaw < -180.0 { f.yaw = f.yaw+360.0; }
        f.pitch = ak_math_clamp(f.pitch+key.dy*sens,-84.0,84.0);
        let head: AkQuat = ft_head(&*f);
        let forward: AkVec3 = ak_geo_rotate(head,AkVec3(0.0,0.0,1.0));
        let planar: AkQuat = ak_transform_quat_from_euler(AkVec3(0.0,f.yaw,0.0));
        let motion: AkVec3 = ak_geo_rotate(planar,ak_character_limit(AkVec3(key.right,0.0,key.forward),1.0));
        let mut speed: F32 = 3.96;
        if key.run { speed = 6.86; }
        if key.aim { speed = 2.31; }
        s.characters.controllers[f.controller].config.speed = speed;
        s.characters.controllers[f.controller].config.jump_speed = 5.12;
        let hand: USize = ft_slot(&*f);
        let owner: AkEntityId = ak_pool_id(&s.world,hand);
        let eye: AkWorldPosition = ft_eye(&*f,&*s);
        ft_place(&mut s.world.entities[hand],eye,AkVec3(f.pitch,f.yaw,0.0));
        let m: AkMagazine = s.world.magazines[hand];
        if m.loading == 0.0 && (key.reload || m.rounds == 0) && m.rounds < s.world.entities[hand].weapon.magazine && m.spare != 0 {
            ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(owner,3,forward,0)); f.audio.tones[6] = 1.0;
        }
        let mut op: U32 = 2;
        if key.fire && f.shift < 0.4 { op = 1; }
        if op == 1 || m.held { ak_weapon_queue(&mut g.arsenal,AkWeaponCommand(owner,op,forward,0)); }
        bt_brain(f,s,g);
        let fired: U64 = f.op.shots;
        if !ak_simulation_jobs(s,g,AkCharacterInput(motion,key.jump,true),seconds,workers) { return false; }
        if m.loading != 0.0 && s.world.magazines[hand].loading == 0.0 { f.audio.tones[6] = 1.0; }
        bt_blast(f,s,g); ft_shots(f,s,g);
        if !ft_frame(f,s,g,dt,solver) { return false; }
        bt_objective(f,s,g,key);
        s.world.grains.rubble.revision = f.frame.revision;
        ak_rubble_finish(s,g);
        bt_sea(s,&f.op,g.elapsed);
        if f.op.depart != 0 { return true; }
        let mut velocity: AkVec3 = s.physics.bodies[f.body].velocity;
        velocity.y = 0.0;
        let mut actual: F32 = ak_geo_length(velocity);
        if s.characters.controllers[f.controller].ground_state != 1 { actual = 0.0; }
        let before: F32 = f.stride;
        f.walking = f.walking*0.79+ak_math_saturate(actual/5.0)*0.21;
        f.stride = f.stride+dt*actual*2.54;
        if sin(before)*sin(f.stride) < 0.0 { f.audio.tones[7] = 1.0; }
        if f.stride > 6.2831853 { f.stride = f.stride-6.2831853; }
        let flash: Bool = f.op.shots > fired;
        ft_hands(f,s,g,flash);
        return true;
    }

    fn ft_load(s: &mut AkScene, g: &mut AkGameState, f: &mut FtState, source: &OsRead) -> Bool {
        if source.status != 0 { return false; }
        let mut file: AkSceneLoad = ak_scene_parse(slice(&source.bytes,0,len(&source.bytes)));
        if file.status != 0 { ft_num("Scene offset ",cast<U64>(file.offset)); return false; }
        *f = zero<FtState>();
        *s = move file.scene;
        *g = ak_scripts_start(s);
        g.arsenal.capture_shots = true;
        ak_rubble_start(&mut s.world.grains,bt_world(AkVec3(0.0,0.0,16.0)),cast<U32>(os_monotonic_ns() & U64(4294967295)));
        f.op.key = ak_archive_hash(slice(&source.bytes,0,len(&source.bytes)));
        if !ak_scripts_open(g,&*s,utf8_bytes("")) || !ft_bind(f,s) { return false; }
        bt_wave(f,s,0); bt_broadcast(&mut f.op,0,260);
        return true;
    }
    fn ft_make_store(s: &AkScene) -> AkRenderStore {
        let mut src: AkAssetSource = ak_asset_source_open(utf8_bytes("."),utf8_bytes(""));
        let mut store_: AkRenderStore = ak_render_load(&s.world,&mut src);
        if store_.issue.status != 0 {
            os_console(slice(&store_.issue.path,0,len(&store_.issue.path)),true);
        }
        ak_jobs_prepare(&mut store_.library.workers,4,len(&s.world.entities));
        return move store_;
    }

    fn ft_rect(h: &mut AkHud, x: I32,y: I32,w: I32,d: I32, color: U32) -> Unit {
        if w > 0 && d > 0 { ak_pause_fill(h,AkRect(x,y,w,d),color,0); }
    }
    fn ft_text(h: &mut AkHud,x: I32,y: I32,w: I32,size: U32,color: U32,label: Utf8) -> Unit {
        ak_pause_text(h,AkRect(x,y,w,cast<I32>(size)+6),size,3,color,utf8_bytes(label));
    }
    fn ft_value(h: &mut AkHud,x: I32,y: I32,w: I32,size: U32,color: U32,n: U64,end_: Utf8) -> Unit {
        let mut text: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut text,n); ak_text_append(&mut text,utf8_bytes(end_));
        ak_pause_text(h,AkRect(x,y,w,cast<I32>(size)+6),size,3,color,slice(&text,0,len(&text)));
    }
    record FtOverlay repr(C) {
        sample: U64; outcome: USize; hud: AkHud; valid: Bool; paused: Bool; show: Bool; slow: Bool; muted: Bool; hint: Bool;
        rounds: U32; reserve: U32; load: F32; weapon: USize; hit: Bool; scoped: Bool;
        gap: I32; broken: USize; fps: USize; sim_hz: U64;
    }
    fn ft_draw_hud(cache: &mut FtOverlay, f: &FtState, s: &AkScene, lib: &AkMeshLibrary,
        width: USize, height: USize, pause: Bool) -> Bool {
        let slot: USize = ft_slot(f);
        let m: AkMagazine = s.world.magazines[slot];
        let p: AkWeaponProfile = s.world.entities[slot].weapon;
        let gap: I32 = 6+ak_ui_round(5.0*f.walking+8.0*f.recoil);
        let hint: Bool = f.ticks < 440 && !f.slow && f.scope < 0.4 && width >= 840;
        let show: Bool = f.hud && !pause;
        let fill: F32 = cast<F32>(m.loading)/p.reload;
        // Retain the UI serial so Vulkan can reuse its upload between identical frames.
        if cache.valid && cache.sample == f.ticks/3 && cache.outcome == f.op.outcome && cache.hud.layer.width == width && cache.hud.layer.height == height &&
            cache.hud.revision == s.world.ui_revision && cache.paused == pause && cache.show == show &&
            (!show || (cache.rounds == m.rounds && cache.reserve == m.spare && cache.load == fill &&
                cache.weapon == slot && cache.hit == (f.hit > 0.0) && cache.scoped == (f.scope >= 0.92) &&
                cache.hint == hint && cache.gap == gap && cache.broken == f.broken && cache.fps == f.fps && cache.sim_hz == f.sim_hz &&
                cache.slow == f.slow && cache.muted == f.audio.muted)) { return true; }
        cache.sample = f.ticks/3; cache.outcome = f.op.outcome;
        cache.valid = true; cache.paused = pause; cache.show = show; cache.hint = hint;
        cache.rounds = m.rounds; cache.reserve = m.spare; cache.load = fill; cache.weapon = slot;
        cache.hit = f.hit > 0.0; cache.scoped = f.scope >= 0.92; cache.gap = gap;
        cache.broken = f.broken; cache.fps = f.fps; cache.sim_hz = f.sim_hz; cache.slow = f.slow; cache.muted = f.audio.muted;
        let h: &mut AkHud = &mut cache.hud;
        h.dirty = true;
        if !ak_ui_layout(h,&s.world,width,height,1,true) { return false; }
        ak_ui_paint(h,&s.world,lib);
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let w: I32 = cast<I32>(width); let d: I32 = cast<I32>(height);
        let x: I32 = w/2; let y: I32 = d/2;
        let white: U32 = 0xfff8f7ec; let gray: U32 = 0xffbfd0d4;
        let gold: U32 = 0xffffb343; let ink: U32 = 0xca0b141b;
        if f.op.outcome > 0 {
            bt_result(h,f,x,y);
        } else if !pause && f.op.depart != 0 {
            ft_rect(h,0,0,w,d/14,0xff050b10); ft_rect(h,0,d-d/14,w,d/14,0xff050b10);
            if show {
                bt_center_text(h,x,d-d/28-12,450,16,white,"Судно вышло из порта. Свет вижу. Конец связи.");
                ft_text(h,w-191,11,190,13,gray,"ПРОБЕЛ    /    Пропустить");
            }
        } else if pause {
            ft_rect(h,0,0,w,d,0x7a040b12);
            ft_rect(h,x-203,y-180,406,360,0xf30d1921);
            ft_rect(h,x-203,y-180,406,4,gold);
            ft_text(h,x-174,y-157,353,13,gold,"FAULTLINE     /     ЧЁРНЫЙ ПРИЛИВ");
            ft_text(h,x-174,y-132,346,26,white,"Операция на паузе");
            let left: Array<Utf8,8> = array<Array<Utf8,8>>("WASD","Shift / Пробел","ЛКМ / ПКМ","1 / 2 / Колесо","R / F","T / M","F1 / F5","Q");
            let right: Array<Utf8,8> = array<Array<Utf8,8>>("Движение","Бег / Прыжок","Огонь / Прицел","Автомат / РПГ","Магазин / Удерживать","Замедление / Звук","Интерфейс / Заново","Выход");
            for j in 0..8 {
                let v: I32 = y-80+cast<I32>(j)*24;
                ft_text(h,x-174,v,141,15,gray,left[j]); ft_text(h,x-12,v,200,15,white,right[j]);
            }
            ft_rect(h,x-176,y+124,352,34,0xfff7af47);
            bt_center_text(h,x,y+131,345,15,0xff121d26,"ESC   /   ПРОДОЛЖИТЬ");
        } else if f.hud {
            let mut color: U32 = white;
            if m.rounds == 0 { color = gold; }
            if w >= 534 && d >= 300 { bt_display(h,f,s,w,d); }
            ft_rect(h,w-218,d-99,194,73,ink);
            ft_rect(h,w-218,d-99,4,73,gold);
            if f.selected == 0 { ft_text(h,w-199,d-90,174,13,gray,"01    VIPER     /    AUTO"); }
            else { ft_text(h,w-199,d-90,174,13,gray,"02    LANCE   /    RPG"); }
            ft_value(h,w-200,d-71,64,31,color,cast<U64>(m.rounds),"");
            ft_text(h,w-143,d-59,20,16,gray,"/");
            ft_value(h,w-125,d-61,69,18,gray,cast<U64>(m.spare),"");
            let mut progress: F32 = cast<F32>(m.rounds)/cast<F32>(p.magazine);
            if m.loading > 0.0 {
                progress = 1.0-fill;
                ft_rect(h,x-50,y+48,100,25,ink); ft_text(h,x-38,y+51,90,13,gold,"МАГАЗИН");
            }
            ft_rect(h,w-200,d-32,156,2,0xff48545b);
            ft_rect(h,w-200,d-32,ak_ui_round(progress*156.0),2,gold);
            if f.scope < 0.92 {
                for j in 0..2 {
                    let mut off: I32 = gap;
                    if j == 1 { off = -gap-7; }
                    ft_rect(h,x+off-1,y-2,9,4,0x8a091318);
                    ft_rect(h,x+off,y-1,7,2,white);
                    ft_rect(h,x-2,y+off-1,4,9,0x8a091318);
                    ft_rect(h,x-1,y+off,2,7,white);
                }
            }
            ft_rect(h,x-2,y-2,5,5,0xb21b1818);
            ft_rect(h,x-1,y-1,3,3,0xffffce66);
            if f.hit > 0.0 {
                let mut hitColor: U32 = gold;
                if f.op.identified > 0 { hitColor = 0xffff542e; }
                for j in 0..4 {
                    let sx: I32 = cast<I32>(j%2)*2-1;
                    let sy: I32 = cast<I32>(j/2)*2-1;
                    for k in 9..16 { ft_rect(h,x+sx*cast<I32>(k)-1,y+sy*cast<I32>(k)-1,2,2,hitColor); }
                }
            }
        }
        if pause || f.hud || f.op.outcome > 0 || f.op.depart > 0 { h.layer.bounds = AkRect(0,0,w,d); }
        return true;
    }

    // A 48 kHz stereo block for each real-time tick. Impacts mix without opening one voice per fragment.
    fn ft_pcm(x: F32) -> U16 {
        let v: F32 = x/(1.0+abs(x));
        return cast<U16>((cast<I32>(floor(v*31600.0))+65536) & 65535);
    }
    fn ft_sound(a: &mut FtAudio, send_: Bool) -> Unit {
        if len(&a.pcm) != 3200 { resize(&mut a.pcm,3200); }
        let fade: Array<F32,8> = array<Array<F32,8>>(0.99918,0.99966,0.999914,0.99981,0.99972,0.99936,0.99876,0.99913);
        for i in 0..800 {
            let x: F32 = ft_rand(&mut a.seed);
            let y: F32 = ft_rand(&mut a.seed);
            a.low = a.low*0.941+0.059*x;
            a.wind = a.wind*0.995+0.005*x;
            let t: F32 = a.phase;
            let rifle: F32 = a.tones[0]; let tube: F32 = a.tones[1]; let boom: F32 = a.tones[2];
            let stone: F32 = a.tones[3]; let pane: F32 = a.tones[4]; let ping: F32 = a.tones[5];
            let latch: F32 = a.tones[6]; let shoe: F32 = a.tones[7];
            let air: F32 = a.wind*(0.18+abs(sin(t*2.0))*0.26);
            let crack: F32 = rifle*(2.94*a.low+x*1.09*rifle+0.57*sin(t*753.98224));
            let thump: F32 = tube*(2.62*a.low+0.61*sin(t*509.0)+x*tube*0.45);
            let sub: F32 = boom*(8.2*a.wind+2.48*a.low+0.38*sin(t*282.8)+boom*boom*x*0.39);
            let shards: F32 = (sin(t*14482.9)+sin(t*22907.0)+y)*0.105*pane*(0.67+0.33*cos(t*82.0));
            let echo: F32 = 0.46*stone*a.low+stone*1.19*a.wind+stone*stone*0.26*y;
            let snap: F32 = latch*(0.43*x+0.115*sin(t*2371.0))+ping*(0.23*x+0.094*sin(t*6579.0));
            let hostile: F32 = a.remote*(x*0.49+a.low*2.35+0.29*sin(t*1068.14));
            let chirp: F32 = a.radio*(0.14*sin(t*4178.31)+0.085*sin(t*6272.62));
            a.remote = a.remote*0.99951; a.radio = a.radio*0.99967;
            let mixed: F32 = hostile+chirp+air+crack+thump+sub+shards+echo+snap+shoe*(a.low*0.49+0.048*x);
            let side: F32 = hostile*a.pan*0.79+(pane*0.085+stone*0.065+boom*0.07+rifle*0.1)*(y-x);
            write_le<U16>(&mut a.pcm,i*4,ft_pcm(mixed-side));
            write_le<U16>(&mut a.pcm,i*4+2,ft_pcm(mixed+side));
            for k in 0..8 {
                let v: F32 = a.tones[k]*fade[k];
                a.tones[k] = v; if v < 0.00001 { a.tones[k] = 0.0; }
            }
            a.phase = a.phase+0.000020833333;
            if a.phase > 9.0 { a.phase = a.phase-9.0; }
        }
        if send_ && !a.muted && a.output.status == 0 { ak_output_send(&mut a.output,slice(&a.pcm,0,3200)); }
    }

    trust "faultline.mouse";
    extern "C" fn GetCursorPos(p: Ptr<I32>) -> I32 from "faultline.mouse" guarantees(NoUnwind);
    extern "C" fn SetCursorPos(x: I32, y: I32) -> I32 from "faultline.mouse" guarantees(NoUnwind);
    extern "C" fn ClientToScreen(hwnd: USize, p: Ptr<I32>) -> I32 from "faultline.mouse" guarantees(NoUnwind);
    extern "C" fn GetForegroundWindow() -> USize from "faultline.mouse" guarantees(NoUnwind);
    extern "C" fn ShowCursor(visible: I32) -> I32 from "faultline.mouse" guarantees(NoUnwind);
    record FtMouse repr(C) {
        lib: Buffer<OsLibrary>; read: RawFnPtr; warp: RawFnPtr; convert: RawFnPtr; focus: RawFnPtr; show: RawFnPtr;
        point: Buffer<I32>; center: Buffer<I32>; hidden: Bool; ready: Bool; hwnd: USize;
    }
    unsafe fn ft_pointer(hwnd: USize) -> FtMouse {
        let mut p: FtMouse = zero<FtMouse>();
        p.hwnd = hwnd;
        if !os_path_separator(U8(92)) { return move p; }
        push(&mut p.lib,os_open_system_library(utf8_bytes("user32.dll")));
        if !os_library_is_open(&p.lib[0]) { return move p; }
        p.read = os_library_procedure(&p.lib[0],utf8_bytes("GetCursorPos"));
        p.warp = os_library_procedure(&p.lib[0],utf8_bytes("SetCursorPos"));
        p.convert = os_library_procedure(&p.lib[0],utf8_bytes("ClientToScreen"));
        p.focus = os_library_procedure(&p.lib[0],utf8_bytes("GetForegroundWindow"));
        p.show = os_library_procedure(&p.lib[0],utf8_bytes("ShowCursor"));
        let none: RawFnPtr = zero<RawFnPtr>();
        p.ready = p.read != none && p.warp != none && p.convert != none && p.show != none && p.focus != none;
        resize(&mut p.point,2); resize(&mut p.center,2);
        return move p;
    }
    unsafe fn ft_release(p: &mut FtMouse) -> Unit {
        if p.hidden { call_trusted(ShowCursor,p.show,1); p.hidden = false; }
    }
    unsafe fn ft_look(p: &mut FtMouse, size: VkExtent2D, input: &mut FtInput) -> Bool {
        if !p.ready || call_trusted(GetForegroundWindow,p.focus) != p.hwnd { return false; }
        p.center[0] = cast<I32>(size.width/2); p.center[1] = cast<I32>(size.height/2);
        if call_trusted(ClientToScreen,p.convert,p.hwnd,data(&mut p.center)) == 0 ||
            call_trusted(GetCursorPos,p.read,data(&mut p.point)) == 0 { return false; }
        if call_trusted(SetCursorPos,p.warp,p.center[0],p.center[1]) == 0 { return false; }
        if !p.hidden { call_trusted(ShowCursor,p.show,0); p.hidden = true; return true; }
        input.dx = input.dx+cast<F32>(p.point[0]-p.center[0])*0.128;
        input.dy = input.dy+cast<F32>(p.point[1]-p.center[1])*0.128;
        return true;
    }
    fn ft_key(keys: &AkInputState, id: U64) -> Bool {
        let k: AkInputKey = ak_input_key(keys,id);
        return k.down || k.pressed;
    }
    fn ft_controls(keys: &AkInputState, command: &mut FtInput) -> Unit {
        command.interact = ft_key(keys,102);
        command.forward = 0.0; command.right = 0.0;
        if ft_key(keys,119) { command.forward = 1.0; }
        if ft_key(keys,115) { command.forward = command.forward-1.0; }
        if ft_key(keys,97) { command.right = -1.0; }
        if ft_key(keys,100) { command.right = command.right+1.0; }
        if ft_key(keys,0x1ff51) { command.dx = command.dx-1.85; }
        if ft_key(keys,0x1ff53) { command.dx = command.dx+1.85; }
        if ft_key(keys,0x1ff52) { command.dy = command.dy-1.85; }
        if ft_key(keys,0x1ff54) { command.dy = command.dy+1.85; }
        command.run = (ak_input_modifiers(keys) & 2) != 0;
        command.jump = ak_input_key(keys,32).pressed;
        command.fire = ft_key(keys,0x30001);
        command.aim = ft_key(keys,0x30003);
        command.reload = ak_input_key(keys,114).pressed;
        if ak_input_key(keys,49).pressed { command.select_ = 1; }
        if ak_input_key(keys,50).pressed { command.select_ = 2; }
    }

    unsafe fn ft_loop(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, lib: &mut AkMeshLibrary,
        source: &OsRead, gpu: &mut AkVkWindow, window: &Window, initial: VkExtent2D, mouse: &mut FtMouse, solver: &mut AkVkStructure, edge_test: Bool) -> I32 {
        let mut size: VkExtent2D = initial;
        let mut keys: AkInputState = zero<AkInputState>();
        let mut controls: AkControlState = zero<AkControlState>();
        let mut command: FtInput = zero<FtInput>();
        let mut hud: FtOverlay = zero<FtOverlay>();
        let mut paused: Bool = false; let mut visible: Bool = true;
        let mut dirty: Bool = true; let mut wait: USize = 0;
        let mut prev: U64 = os_monotonic_ns(); let mut epoch: U64 = prev; let mut count: USize = 0;
        let step: F64 = 1.0/60.0;
        let mut delta: F64 = step; let mut quarter: USize = 0;
        let timer: AkFrameWait = ak_frame_wait_open();
        let mut deadline: U64 = 0; let mut batch: USize = 0;
        let mut sample_ticks: U64 = f.ticks; let mut polls: U64 = solver.fence_polls;
        let mut sim_ns: U64 = 0; let mut draw_ns: U64 = 0; let mut stats: Bool = edge_test;
        let mut peak: U64 = 0; let mut retries: U64 = 0;
        if edge_test { bt_edge_start(f,s); }
        while true {
            let mut reset: Bool = false; let mut retry: Bool = false;
            for i in 0..256 {
                let event: Array<U64,4> = ak_frame_poll(window,&timer,wait,deadline);
                wait = 0; deadline = 0;
                let kind: U64 = event[0];
                if kind == 0 { break; }
                if kind == 1 { return 0; }
                if kind == 6 {
                    visible = event[1] != 0 && event[2] != 0;
                    if visible { size = VkExtent2D(cast<U32>(event[1]),cast<U32>(event[2])); }
                    dirty = true;
                }
                if kind == 7 { dirty = true; }
                ak_input_event(&mut keys,&event);
                if kind == 12 || kind == 13 || !visible {
                    command = zero<FtInput>(); controls = zero<AkControlState>();
                    resize(&mut keys.keys,0);
                    if !visible || keys.unfocused || kind == 13 { paused = true; ft_release(mouse); }
                    else if edge_test { paused = false; }
                    dirty = true; prev = os_monotonic_ns(); batch = 0; delta = 0.0; continue;
                }
                if keys.unfocused { continue; }
                let press: Bool = kind == 10 && event[2] == 0;
                let code: U64 = event[1];
                if edge_test {
                    if press && (code == 0x1ff1b || code == 113) { return 0; }
                    if !keys.unfocused && visible { paused = false; }
                    continue;
                }
                if press && code == 0x1ffc2 { reset = true; break; }
                if f.op.outcome != 0 {
                    if press && code == 113 { return 0; }
                    if press && code == 0x1ff0d { reset = true; retry = f.op.outcome == 2; break; }
                    continue;
                }
                if (press && code == 0x1ff1b) || (paused && kind == 2 && event[3] == 1) {
                    paused = !paused;
                    if paused { ft_release(mouse); }
                    command = zero<FtInput>(); controls = zero<AkControlState>();
                    resize(&mut keys.keys,0); prev = os_monotonic_ns();
                    delta = 0.0; batch = 0; dirty = true; continue;
                }
                if paused {
                    if press && code == 113 { return 0; }
                    continue;
                }
                if press && code == 0x1ffbe { f.hud = !f.hud; dirty = true; }
                if press && code == 0x1ffbf { stats = !stats; }
                if press && code == 116 && f.op.depart == 0 { f.slow = !f.slow; quarter = 0; }
                if press && code == 109 { f.audio.muted = !f.audio.muted; }
                if kind == 8 { command.select_ = 2-f.selected; }
                ak_control_pointer(&mut controls,&mut keys,&event);
            }
            if reset {
                let quiet: Bool = f.audio.muted; let last: FtProgress = f.op.check_;
                if !ak_vk_structure_wait(solver) { return ft_error("Structure fence failed."); }
                solver.rounds = zero<AkVkFlightBatch>();
                resize(&mut solver.topology,0); solver.changing = false; solver.feedback = ak_vk_null();
                if !ft_load(s,g,f,source) { return ft_error("Mission reset failed.\n"); }
                bt_path_init(&mut f.op);
                if retry { f.op.check_ = last; bt_deploy(f,s); }
                hud.valid = false; dirty = true; f.audio.muted = quiet;
                paused = false; command = zero<FtInput>(); controls = zero<AkControlState>();
                resize(&mut keys.keys,0); quarter = 0; delta = step; prev = os_monotonic_ns();
                batch = 0; sample_ticks = f.ticks; count = 0; epoch = prev;
                sim_ns = 0; draw_ns = 0; polls = solver.fence_polls;
                ft_release(mouse);
            }
            if edge_test && f.op.outcome != 0 { return ft_error("Edge test stopped before the last view.\n"); }
            if !visible { wait = 60; continue; }
            let now: U64 = os_monotonic_ns();
            let elapsed: F64 = cast<F64>(saturating_sub(now,prev))/1000000000.0;
            prev = now;
            if !paused && f.op.outcome == 0 {
                // Keep simulation debt across presentations. Only bound long
                // discontinuities, e.g. dragging a window or debugger pauses.
                delta = delta+elapsed;
                if delta > 0.5 { delta = 0.5; }
                let mut pending_step: Bool = false;
                while delta >= step && batch < 6 {
                    if quarter == 0 && solver.pending {
                        let ready: I32 = ak_vk_structure_poll(solver);
                        if ready == 2 { pending_step = true; break; }
                        if ready != 0 { return ft_error("Vulkan physics fence failed.\n"); }
                    }
                    delta = delta-step;
                    batch = batch+1;
                    if quarter == 0 {
                        if !edge_test && !ft_look(mouse,size,&mut command) {
                            command.dx = command.dx+controls.dx*0.15; command.dy = command.dy+controls.dy*0.15;
                        }
                        controls.dx = 0.0; controls.dy = 0.0;
                        let t0: U64 = os_monotonic_ns();
                        if edge_test { let tick: USize = cast<USize>(f.ticks); bt_edge_input(f,s,g,tick,&mut command); }
                        else { ft_controls(&keys,&mut command); }
                        if !ft_tick(f,s,g,&lib.workers,command,solver) { return ft_error("Simulation failed.\n"); }
                        sim_ns = sim_ns+saturating_sub(os_monotonic_ns(),t0);
                        ak_input_finish(&mut keys); command = zero<FtInput>();
                        dirty = true;
                        if edge_test && (f.ticks == 640 || f.ticks == 1000 || f.ticks == 1360 || f.ticks == 1720) {
                            ft_report(&*f,&*g,&*s);
                            if f.ticks == 1720 { return 0; }
                            if f.ticks == 1000 { os_console(utf8_bytes("View=away\n"),false); }
                            else { os_console(utf8_bytes("View=house\n"),false); }
                            count = 0; epoch = os_monotonic_ns(); sample_ticks = f.ticks;
                            sim_ns = 0; draw_ns = 0; polls = solver.fence_polls; retries = 0; peak = 0;
                        }
                        if f.op.outcome != 0 { ft_release(mouse); delta = 0.0; break; }
                    }
                    if f.slow { quarter = (quarter+1)%4; }
                    ft_sound(&mut f.audio,true);
                }
                // A pending asynchronous step is not a request to render.
                // Sleep with a short input-aware timer, then resume this batch.
                if pending_step { wait = 1; deadline = os_monotonic_ns()+250000; continue; }
            }
            batch = 0;
            if !dirty {
                if paused || f.op.outcome != 0 { wait = 40; }
                else if delta < step { wait = 17; deadline = now+cast<U64>(ceil((step-delta)*1000000000.0)); }
                continue;
            }
            let draw_start: U64 = os_monotonic_ns();
            let w: USize = cast<USize>(size.width); let h: USize = cast<USize>(size.height);
            lib.canvas_time = g.elapsed;
            let eye: AkRasterCamera = ft_view(&*f,&*s,w,h);
            if !ft_draw_hud(&mut hud,&*f,&*s,&*lib,w,h,paused) { return ft_error("HUD failed.\n"); }
            // The window owns this device buffer. Invalidate before any draw
            // that could recreate the swapchain. No contact array visits RAM.
            solver.feedback = ak_vk_null();
            let status: AkVkStatus = ak_vk_window_draw_ui(gpu,size,&s.world,eye,&*lib,false,&hud.hud.layer);
            if solver.ready && status.result == 0 && len(&gpu.swap) != 0 && gpu.swap[0].rubble_cache.piles &&
                gpu.swap[0].rubble_cache.session == s.world.grains.rubble.session {
                solver.feedback = gpu.swap[0].rubble_cache.handle_;
            }
            dirty = status.result != 0;
            if dirty && status.result != 1 && status.result != 2 && status.result != 1000001003 && status.result != -1000001004 {
                return ft_error(status.operation);
            }
            if dirty { wait = 1; retries = retries+1; }
            else if !paused { count = count+1; }
            let end_frame: U64 = os_monotonic_ns();
            let draw_time: U64 = saturating_sub(end_frame,draw_start);
            draw_ns = draw_ns+draw_time;
            if draw_time > peak { peak = draw_time; }
            let span: U64 = saturating_sub(end_frame,epoch);
            if span >= 1000000000 {
                f.fps = cast<USize>((cast<U64>(count)*1000000000+span/2)/span);
                f.sim_hz = (saturating_sub(f.ticks,sample_ticks)*1000000000+span/2)/span;
                if stats {
                    ft_num("FPS=",cast<U64>(f.fps)); ft_num(" SIM_Hz=",f.sim_hz);
                    ft_num(" span_ms=",span/1000000); ft_num(" sim_ms=",sim_ns/1000000);
                    ft_num(" draw_ms=",draw_ns/1000000); ft_num(" debt_ms=",cast<U64>(delta*1000.0));
                    ft_num(" peak_draw_us=",peak/1000); ft_num(" retries=",retries);
                    ft_num(" pending_polls=",saturating_sub(solver.fence_polls,polls));
                    os_console(utf8_bytes("\n"),false);
                }
                polls = solver.fence_polls; count = 0; epoch = end_frame;
                sample_ticks = f.ticks; sim_ns = 0; draw_ns = 0; retries = 0; peak = 0;
            }
        }
    }
    fn ft_play(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, lib: &mut AkMeshLibrary, source: &OsRead, edge_test: Bool) -> I32 {
        let window: Window = window_open("FAULTLINE   /   BLACK TIDE",1280,720);
        window_key_events(&window);
        let mut swap: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        unsafe {
            let surface: Array<USize,5> = window_surface(&window);
            let opened: AkVkStatus = ak_vk_window_open(&mut swap,surface,&*lib);
            if opened.result != 0 { return ft_error(opened.operation); }
            let live: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
            live.limit = 2;
            let size: VkExtent2D = VkExtent2D(cast<U32>(surface[3]),cast<U32>(surface[4]));
            let mut mouse: FtMouse = ft_pointer(surface[2]);
            let mut solver: AkVkStructure = zero<AkVkStructure>();
            let started: AkVkStatus = ak_vk_structure_open(&mut solver,&live.loader.api,resource_get(&live.device));
            if started.result != 0 { os_console(utf8_bytes("Vulkan structure unavailable. Using CPU fallback.\n"),true); }
            if edge_test && !solver.ready { return ft_error("Edge test requires Vulkan Compute.\n"); }
            let rc: I32 = ft_loop(f,s,g,lib,source,live,&window,size,&mut mouse,&mut solver,edge_test);
            ft_release(&mut mouse);
            if !ak_vk_structure_wait(&mut solver) { return ft_error("Structure fence failed."); }
            if solver.ready { ft_solver_report(&solver,&*g); }
            return rc;
        }
    }

    fn bt_coord(label: Utf8, value: F32) -> Unit {
        os_console(utf8_bytes(label),false);
        if value < 0.0 { os_console(utf8_bytes("-"),false); }
        ft_num("",cast<U64>(floor(abs(value)*100.0)));
    }

    fn ft_report(f: &FtState, g: &AkGameState, s: &AkScene) -> Unit {
        ft_num("stage=",cast<U64>(f.op.stage)); ft_num(" alive=",cast<U64>(f.op.remaining));
        ft_num(" hp=",cast<U64>(floor(f.op.health))); ft_num(" enemyShots=",f.op.incoming);
        ft_num(" playerShots=",f.op.shots); ft_num(" contacts=",f.op.hits); ft_num(" ticks=",f.ticks); ft_num(" shots=",g.arsenal.fired); ft_num(" hits=",g.arsenal.hits);
        ft_num(" cuts=",g.arsenal.fracture.hits); ft_num(" blasts=",cast<U64>(f.blast));
        ft_num(" released=",cast<U64>(f.detached)); ft_num(" shattered=",cast<U64>(f.broken));
        ft_num(" chips=",cast<U64>(len(&s.world.pieces))); ft_num(" overflow=",g.arsenal.fracture.overflow);
        ft_num(" GPUlaunches=",cast<U64>(s.world.grains.rubble.serial)); ft_num(" bursts=",cast<U64>(s.world.grains.serial));
        ft_num(" hulls=",cast<U64>(len(&s.world.grains.rubble.hulls)/16));
        ft_num(" clipped=",cast<U64>(s.world.grains.rubble.clipped));
        ft_num(" reloads=",g.arsenal.reloads);
        ft_num(" builds=",g.arsenal.impacts.rebuilds); ft_num(" refits=",g.arsenal.impacts.refits); ft_num(" reuse=",g.arsenal.impacts.reused);
        ft_num(" targets=",g.arsenal.impacts.affected); ft_num(" cover=",g.arsenal.impacts.covered);
        ft_num(" split=",g.arsenal.impacts.separated); ft_num(" wake=",g.arsenal.impacts.reawakened);
        ft_num(" meshes=",g.arsenal.impacts.refreshed); ft_num(" kicks=",g.arsenal.impacts.kicked);
        let at: AkVec3 = ak_world_relative(s.physics.bodies[f.body].position,zero<AkWorldPosition>(),1024.0);
        ft_num(" down=",cast<U64>(f.op.kills)); ft_num(" state=",cast<U64>(f.op.outcome));
        bt_coord(" xCm=",at.x); bt_coord(" zCm=",at.z);
        bt_coord(" goalX=",f.op.target.x); bt_coord(" goalZ=",f.op.target.z);
        ft_num(" heightCm=",cast<U64>(floor(ak_pc_max(0.0,100.0*at.y))));
        os_console(utf8_bytes("\n"),false);
    }
    fn ft_example(tick: USize, mode: USize) -> FtInput {
        let mut a: FtInput = zero<FtInput>();
        if mode == 0 || mode == 6 { return a; }
        if mode == 1 || mode == 5 {
            a.fire = tick < 219; a.aim = mode == 5;
            if tick == 0 { a.dx = -2.0; a.dy = 1.7; }
        } else if mode == 4 {
            a.forward = 1.0; a.jump = tick == 23; a.run = tick < 70;
        } else {
            if mode == 3 { a.aim = true; }
            if tick == 0 { a.select_ = 2; a.dx = -20.54; a.dy = 1.53; }
            a.fire = tick == 14 || tick == 133 || tick == 250 || tick == 360;
            if tick == 120 { a.dx = -8.79; a.dy = 0.4; }
            if tick == 235 { a.dx = 45.22; a.dy = -0.6; }
            if tick == 349 { a.dx = 12.9; a.dy = 1.1; }
        }
        return a;
    }
    fn ft_check_input() -> Bool {
        let mut keys: AkInputState = zero<AkInputState>(); let mut controls: AkControlState = zero<AkControlState>();
        let mut cmd: FtInput = zero<FtInput>();
        let pressed: Array<U64,5> = array<Array<U64,5>>(119,0x1ffe1,32,50,114);
        for j in 0..5 {
            let ev: Array<U64,4> = array<Array<U64,4>>(10,pressed[j],0,0);
            ak_input_event(&mut keys,&ev);
        }
        let mut lmb: Array<U64,4> = array<Array<U64,4>>(2,100,100,1);
        ak_control_pointer(&mut controls,&mut keys,&lmb);
        ft_controls(&keys,&mut cmd);
        if cmd.select_ != 2 || !cmd.fire || !cmd.jump || !cmd.run || !cmd.reload || cmd.forward != 1.0 { return false; }
        ak_input_finish(&mut keys);
        lmb[0] = 3; ak_control_pointer(&mut controls,&mut keys,&lmb);
        cmd = zero<FtInput>(); ft_controls(&keys,&mut cmd);
        if cmd.fire || cmd.jump || !cmd.run || cmd.select_ != 0 || cmd.reload { return false; }
        let lost: Array<U64,4> = array<Array<U64,4>>(12,0,0,0);
        ak_input_event(&mut keys,&lost);
        return keys.unfocused && len(&keys.keys) == 0;
    }

    fn ft_snapshot(f: &FtState, s: &AkScene, lib: &AkMeshLibrary, paused: Bool, out: Slice<U8>) -> Bool {
        let mut hud: FtOverlay = zero<FtOverlay>();
        let mut profile: AkProfile = zero<AkProfile>();
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,1280,720) { return false; }
        let eye: AkRasterCamera = ft_view(f,s,1280,720);
        if !ft_draw_hud(&mut hud,f,s,lib,1280,720,paused) { return false; }
        let status: AkVkStatus = ak_vk_render_series(&mut frame,&s.world,eye,lib,false,&hud.hud.layer,&mut profile,3);
        if status.result != 0 { os_console(utf8_bytes(status.operation),true); return false; }
        ft_num("GPUjobs=",cast<U64>(frame.fx_jobs)); ft_num(" GPUbillboards=",cast<U64>(frame.fx_particles));
        os_console(utf8_bytes("\n"),false);
        return ak_raster_save(&frame,out) == 0;
    }

    fn ft_count(value: Slice<U8>) -> USize {
        let mut n: USize = 0;
        for i in 0..len(value) {
            if value[i] < 48 || value[i] > 57 || n > 3600 { return 0; }
            n = n*10+cast<USize>(value[i]-48);
        }
        return n;
    }
    // Run the same save/restore path under a dedicated diagnostics directory.
    fn bt_probe_path(o: &mut FtOp) -> Unit {
        let dir: Buffer<U8> = ak_install_user(utf8_bytes("."),utf8_bytes("Faultline-BlackTide/Diagnostics"),false);
        o.saveFile = ak_asset_join(slice(&dir,0,len(&dir)),utf8_bytes("Route.akcp"));
        o.live = true;
    }
    fn bt_resume_test(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,lib: &mut AkMeshLibrary,source: &OsRead) -> Bool {
        let last: FtProgress = f.op.check_;
        if !f.op.saved || last.stage != 4 || last.shots == 0 { return false; }
        if !ft_load(s,g,f,source) { return false; }
        bt_probe_path(&mut f.op);
        let id: U64 = f.op.key;
        f.op.key = id ^ U64(1);
        if bt_restore(&mut f.op) { return false; }
        f.op.key = id;
        if !bt_restore(&mut f.op) || f.op.check_.stage != last.stage || f.op.check_.time != last.time { return false; }
        if !bt_save(&f.op,last) { return false; }
        // Model an interrupted write. Only the diagnostic slot can be changed here.
        if os_file_write_atomic(slice(&f.op.saveFile,0,len(&f.op.saveFile)),utf8_bytes("AKTIDE01")) != 0 { return false; }
        f.op.check_ = zero<FtProgress>();
        if !bt_restore(&mut f.op) || f.op.check_.stage != last.stage || f.op.check_.time != last.time ||
            f.op.check_.shots != last.shots || f.op.check_.hits != last.hits || f.op.check_.deaths != last.deaths ||
            f.op.check_.fuel != last.fuel || f.op.check_.boxes != last.boxes { return false; }
        for j in 0..16 { if last.removed[j] != f.op.check_.removed[j] { return false; } }
        if !bt_save(&f.op,last) { return false; }
        bt_deploy(f,s);
        if f.op.kills != 16 || f.op.remaining != 3 || f.op.stage != 4 { return false; }
        for i in 1..len(&f.parts) {
            let removed: Bool = (last.removed[(i-1)/32] & (U32(1) << cast<U32>((i-1)%32))) != 0;
            if removed != (f.parts[i].state == 3) { return false; }
        }
        for j in 0..8 {
            if f.op.fuel[j].spent != ((last.fuel & (U32(1) << cast<U32>(j))) != 0) { return false; }
            if j < 6 && f.op.boxes[j].spent != ((last.boxes & (U32(1) << cast<U32>(j))) != 0) { return false; }
        }
        os_console(utf8_bytes("Backup and deployment passed. Replaying last defence.\n"),false);
        return bt_sim(f,s,g,lib,1650,7) && f.op.outcome == 1 && f.op.kills == 19;
    }

    // Exercise the production dispatch with the map's AR and a detached
    // wall, well clear of other targets. Query both sides of each cut.
    fn bt_wall_ray(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, solver: &mut AkVkStructure,
        target: USize, start: AkWorldPosition, direction: AkVec3, blocked: Bool) -> Bool {
        if len(&g.arsenal.flights) != 0 { return false; }
        let mut flight: AkFlight = zero<AkFlight>();
        flight.owner = ak_pool_id(&s.world,f.ar); flight.position = start;
        flight.velocity = ak_geo_scale(direction,680.0);
        let weapon: AkWeaponProfile = s.world.entities[f.ar].weapon;
        if weapon.rotor.length > 0.0 {
            flight.axis = direction; flight.kelvin = 298.0;
            flight.momentum = ak_geo_scale(direction,0.78539816*weapon.mass*weapon.diameter*weapon.diameter*weapon.rotor.rate);
        }
        s.world.entities[f.ar].weapon.range = 2.0; s.world.entities[f.ar].weapon.gravity = 0.0;
        push(&mut g.arsenal.flights,flight);
        g.arsenal.deferred = true;
        let revision: U32 = wrapping_add(solver.rounds.revision,U32(1));
        if !ak_launch_queue(&mut solver.rounds,&*s,g,revision) { return false; }
        unsafe {
            if ak_vk_structure_send(solver,false,false,1.0/60.0).result != 0 ||
                !ak_vk_structure_read(solver,&mut f.frame) { return false; }
        }
        s.world.entities[f.ar].weapon = weapon;
        resize(&mut g.arsenal.flights,0); g.arsenal.deferred = false;
        solver.rounds.count = 0;
        let data_: &Buffer<U32> = &solver.rounds.output;
        if !blocked { return data_[9] == 0 && abs(from_bits<F32>(data_[3])-2.0) < 0.001; }
        // The flight header includes the rotor state, followed by hit records.
        let hit: USize = 20;
        if len(&*data_) < hit+28 || data_[9] != 1 || cast<USize>(data_[hit+3]) != target ||
            abs(from_bits<F32>(data_[hit+11])-1.0) > 0.002 { return false; }
        let impulse: AkVec3 = ak_launch_vec(data_,hit+16);
        let energy: F32 = from_bits<F32>(data_[hit+15]);
        return is_finite(energy) && energy > 0.0 && energy <= 0.5*weapon.mass*680.0*680.0+0.1 &&
            ak_geo_dot(impulse,direction) > 0.0;
    }

    fn bt_wall_geometry(s: &AkScene, index: USize, style: U32) -> Bool {
        let v: &AkCutVolume = &s.physics.cuts[index];
        let m: &AkMesh = &s.world.broken[index].mesh;
        let mut at: USize = 0;
        for z in 0..v.nz {
            let reference: AkMesh = ak_cut_slice(z,v,style);
            if at+len(&reference.vertices) > len(&m.vertices) { return false; }
            for k in 0..len(&reference.vertices) {
                let a: AkMeshVertex = m.vertices[at+k]; let b: AkMeshVertex = reference.vertices[k];
                if !ak_geo_vec_finite(a.position) || !ak_geo_vec_finite(a.normal) || !is_finite(a.u) || !is_finite(a.v) ||
                    ak_geo_length_squared(ak_geo_subtract(a.position,b.position)) > 0.00000001 ||
                    ak_geo_length_squared(ak_geo_subtract(a.normal,b.normal)) > 0.000001 ||
                    abs(a.u-b.u)+abs(a.v-b.v) > 0.0001 { return false; }
            }
            at = at+len(&reference.vertices);
        }
        if at == 0 || at != len(&m.vertices) || len(&m.indices)*2 != at*3 { return false; }
        // Boxes must cover every remaining voxel exactly once and no empty voxel.
        for k in 0..len(&v.bits_) {
            for z in 0..v.nz {
                let p: AkVec3 = ak_cut_point(v,k%v.nx,k/v.nx,z);
                let mut hits: USize = 0;
                for j in 0..len(&v.blocks) {
                    let h: AkCutBlock = v.blocks[j];
                    let q: AkVec3 = ak_geo_subtract(p,h.center);
                    if abs(q.x)<h.half.x && abs(q.y)<h.half.y && abs(q.z)<h.half.z { hits = hits+1; }
                }
                if hits > 1 || (hits == 1) != ((v.bits_[k] & ak_cut_bit(z)) != 0) { return false; }
            }
        }
        return true;
    }

    fn bt_rehit(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers,
        solver: &mut AkVkStructure, expected: &mut Buffer<U32>) -> Bool {
        let m: FtMember = f.parts[25];
        let h: AkVec3 = s.physics.colliders[m.col].extent;
        let mut b: AkPhysicsBody = s.physics.bodies[m.body];
        b.kind = 2; b.driven = true; b.inverse_mass = 0.0; b.mass = 860.0;
        b.rotation = ak_transform_quat_from_euler(AkVec3(46.0,24.0,8.0));
        b.position = ak_world_add_offset(b.position,AkVec3(0.0,64.0,0.0),1024.0);
        s.physics.bodies[m.body] = b;
        let ray: AkVec3 = ak_geo_rotate(b.rotation,AkVec3(0.0,0.0,1.0));
        if !ak_body_vector(&mut s.physics,m.body,2,ak_geo_scale(ray,8.6)) ||
            abs(ak_geo_dot(ray,s.physics.bodies[m.body].velocity)-0.01) > 0.00001 { return false; }
        if solver.ready && !ak_structure_packet(&mut solver.topology,&f.frame,&s.physics) { return false; }
        let mut remaining: USize = 0;
        for j in 0..2 {
            let offset: AkVec3 = ak_geo_rotate(b.rotation,AkVec3((cast<F32>(j)-0.5)*h.x,0.0,-h.z));
            let hit: AkWorldPosition = ak_world_add_offset(b.position,offset,1024.0);
            let src: AkVec3 = ak_geo_subtract(offset,ray);
            let path: AkVec3 = ak_geo_scale(ray,2.0);
            let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
            if !ak_cut_cast(&s.physics,b,s.physics.colliders[m.col],zero<AkVec3>(),src,path,0.0,1.0,&mut shape).hit { return false; }
            let start: AkWorldPosition = ak_world_add_offset(b.position,src,1024.0);
            if solver.ready && !bt_wall_ray(f,s,g,solver,m.col,start,ray,true) {
                os_console(utf8_bytes("Solid face ray mismatch\n"),true); return false;
            }
            let at: USize = len(&s.world.pieces);
            ak_cut_queue(&mut g.arsenal,AkStrike(m.col,hit,ray,ak_geo_scale(ray,-1.0),1680.0,2));
            if solver.ready {
                ak_structure_strikes(solver,s,g);
                if len(&solver.plans) != 1 { return false; }
                unsafe {
                    if ak_vk_structure_send(solver,j==0,false,1.0/60.0).result != 0 { return false; }
                }
                if !ft_receive(f,s,g,workers,solver) { return false; }
            } else { ak_cut_flush(s,g,workers); }
            if len(&s.physics.cuts) != 1 || s.physics.colliders[m.col].cut != 1 || len(&s.world.pieces) <= at { return false; }
            let v: &AkCutVolume = &s.physics.cuts[0];
            if j == 0 { remaining = v.initial; }
            if v.remaining >= remaining || v.remaining == 0 || len(&s.world.grains.events) <= j { return false; }
            remaining = v.remaining;
            if ak_cut_cast(&s.physics,b,s.physics.colliders[m.col],zero<AkVec3>(),src,path,0.0,1.0,&mut shape).hit { return false; }
            if solver.ready {
                if solver.surfaces != cast<U64>(j+1) || !bt_wall_geometry(&*s,0,s.physics.colliders[m.col].fracture.style) {
                    os_console(utf8_bytes("Cut mesh or collider mismatch\n"),true); return false;
                }
                if !bt_wall_ray(f,s,g,solver,m.col,start,ray,false) {
                    os_console(utf8_bytes("Ray through hole mismatch\n"),true); return false;
                }
            }
            let burst: AkGrainBurst = s.world.grains.events[j];
            if ak_geo_dot(burst.normal,ray) < 0.998 || ak_geo_dot(ak_world_relative(burst.origin,hit,1024.0),ray) < h.z ||
                ak_geo_dot(s.world.pieces[at].velocity,ray) <= 0.01 { return false; }
            for k in 0..len(&v.bits_) {
                if !solver.ready { push(expected,v.bits_[k]); }
                else {
                    let pos: USize = j*len(&v.bits_)+k;
                    if pos >= len(&*expected) || expected[pos] != v.bits_[k] { return false; }
                }
            }
            ft_num("Removed cells=",cast<U64>(v.initial-v.remaining)); os_console(utf8_bytes("\n"),false);
        }
        let surface: AkBreakProfile = s.physics.colliders[m.col].fracture;
        if surface.threshold <= 0.0 || surface.heat <= 0.0 { return false; }
        let weak: F32 = surface.threshold*0.05;
        let warm: AkWorldPosition = ak_world_add_offset(b.position,ak_geo_scale(ray,-h.z),1024.0);
        let total: F64 = g.arsenal.fracture.heat;
        ak_cut_queue(&mut g.arsenal,AkStrike(m.col,warm,ray,ak_geo_scale(ray,-1.0),weak,1));
        if solver.ready {
            ak_structure_strikes(solver,s,g);
            if len(&solver.plans) != 1 { return false; }
            unsafe {
                if ak_vk_structure_send(solver,false,false,1.0/60.0).result != 0 { return false; }
            }
            if !ft_receive(f,s,g,workers,solver) || solver.surfaces != 2 || solver.cpu_meshes != 0 { return false; }
        } else { ak_cut_flush(s,g,workers); }
        let volume: &AkCutVolume = &s.physics.cuts[0];
        if volume.remaining != remaining || volume.strikes != 3 || g.arsenal.fracture.heat <= total { return false; }
        if !solver.ready {
            push(expected,bits(volume.peak));
            push(expected,bits(cast<F32>(g.arsenal.fracture.heat)));
        } else {
            let off: USize = 2*len(&volume.bits_);
            if len(&*expected) != off+2 || abs(volume.peak-from_bits<F32>(expected[off])) > 0.001 ||
                abs(cast<F32>(g.arsenal.fracture.heat)-from_bits<F32>(expected[off+1])) > 0.001 { return false; }
        }
        return true;
    }

    fn bt_gpu_test(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers, solver: &mut AkVkStructure) -> Bool {
        let mut expected: Buffer<U32> = zero<Buffer<U32>>();
        let mut scalar: AkVkStructure = zero<AkVkStructure>();
        if !bt_rehit(f,s,g,workers,&mut scalar,&mut expected) { os_console(utf8_bytes("Scalar re-hit failed\n"),true); return false; }
        let source: OsRead = os_file_read(utf8_bytes("BlackTide.akscene"),536870912);
        if !ft_load(s,g,f,&source) || !bt_rehit(f,s,g,workers,solver,&mut expected) { os_console(utf8_bytes("Compute re-hit failed\n"),true); return false; }
        os_console(utf8_bytes("Rotated detached wall, impulse, matching cut masks, heat, weak impact, GPU rays, UVs, normals and collider coverage OK\n"),false);
        let slab: FtMember = f.parts[15];
        for k in 0..3 {
            ak_structure_check(&mut f.frame,&s.physics,slab.links[k],false);
            if !ak_structure_packet(&mut solver.topology,&f.frame,&s.physics) { return false; }
            unsafe {
                if ak_vk_structure_send(solver,true,false,1.0/60.0).result != 0 ||
                    !ak_vk_structure_read(solver,&mut f.frame) { return false; }
            }
            let risk: F32 = f.frame.nodes[15].risk;
            if (k == 0 && risk > 1.0) || (k == 2 && risk <= 1.0) { return false; }
        }
        os_console(utf8_bytes("Three bearings hold, one fails OK\n"),false);
        // Drive an actual floor member onto an isolated flat receiver.
        let a: USize = cast<USize>(solver.topology[2]);
        resize(&mut solver.topology,a+16); solver.topology[3] = 1;
        ak_rubble_row(&mut solver.topology,a,AkVec3(0.0,-0.5,0.0),bits(F32(0.42)));
        ak_rubble_row(&mut solver.topology,a+4,AkVec3(9.0,0.5,9.0),0);
        ak_rubble_row(&mut solver.topology,a+8,zero<AkVec3>(),bits(F32(1.0)));
        ak_rubble_row(&mut solver.topology,a+12,AkVec3(9.0,0.5,9.0),0);
        for k in 0..3 {
            resize(&mut solver.ids,0); resize(&mut solver.motion,0); resize(&mut solver.offsets,0);
            let mut b: AkPhysicsBody = s.physics.bodies[slab.body];
            b.position = bt_world(AkVec3(0.0,s.physics.colliders[slab.col].extent.y+0.004,0.0));
            b.rotation = ak_geo_quat_identity(); b.velocity = AkVec3(3.2,-0.5,0.0);
            if k == 1 { b.velocity = AkVec3(0.0,-9.2,0.0); }
            if k == 2 {
                b.position = bt_world(AkVec3(0.0,2.0,0.0)); b.velocity = zero<AkVec3>(); b.mass = 200.0;
                // Feed an isolated member impulse from a disjoint staging range
                // through the exact transfer and first-substep path used in Play.
                unsafe {
                    let upload: &AkVkMemory = resource_get(&solver.buffers[1]);
                    let mut table: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&solver.mappings[0]).address_),2097152);
                    let base: USize = 1704976/4+14*8;
                    for j in 0..8 { table[base+j] = 0; }
                    table[base] = 51200; table[base+6] = 25600;
                    if ak_vk_mapped_sync(&solver.api,upload,false).result != 0 { return false; }
                    solver.feedback = upload.buffer_;
                }
            }
            s.physics.bodies[slab.body] = b;
            ak_structure_body(solver,15,&s.physics,slab.col,zero<AkVec3>(),slab.capacity,b.mass);
            unsafe {
                if ak_vk_structure_send(solver,k==0,false,1.0/60.0).result != 0 ||
                    !ak_vk_structure_read(solver,&mut f.frame) { return false; }
            }
            let force: F32 = from_bits<F32>(solver.motion[28]);
            if k == 0 && (from_bits<F32>(solver.motion[0]) < 0.02 || from_bits<F32>(solver.motion[8]) >= 3.2 || force < slab.capacity) { return false; }
            if k == 1 && force >= 0.0 { return false; }
            if k == 2 && (abs(from_bits<F32>(solver.motion[8])-1.0) > 0.0001 ||
                from_bits<F32>(solver.motion[14]) <= 0.0 || solver.feedback != ak_vk_null()) { return false; }
        }
        os_console(utf8_bytes("Sliding, impact fracture and GPU impulse transfer OK\n"),false);
        return true;
    }

    fn bt_frame_test(f: &mut FtState, s: &mut AkScene) -> Bool {
        // Exercise a full four-corner bay, including the live upper storey.
        for j in 1..len(&f.frame.nodes) {
            if f.frame.nodes[j].risk > 1.0 { return false; }
        }
        let bay: USize = 15;
        let links: Array<USize,4> = f.parts[bay].links;
        let before: F32 = f.frame.nodes[links[1]].load;
        ak_structure_check(&mut f.frame,&s.physics,links[0],false);
        ak_structure_solve(&mut f.frame,&s.physics,false);
        ft_num("Three bearings, utilisation %=",cast<U64>(floor(f.frame.nodes[bay].risk*100.0)));
        os_console(utf8_bytes("\n"),false);
        if f.frame.nodes[bay].risk > 1.0 || f.frame.nodes[links[1]].load <= before { return false; }
        for k in 1..3 { ak_structure_check(&mut f.frame,&s.physics,links[k],false); }
        ak_structure_solve(&mut f.frame,&s.physics,false);
        if f.frame.nodes[bay].risk <= 1.0 { return false; }
        let mut pier: AkStructureNode = f.frame.nodes[links[3]];
        let mut v: AkCutVolume = ak_cut_volume(pier.collider,&s.world.entities[f.parts[links[3]].at],22);
        if v.initial == 0 { return false; }
        v.bits_[v.nx*3] = v.bits_[v.nx*3] & U32(4294967294); v.remaining = v.remaining-1;
        ak_structure_section(&mut pier,&v);
        if pier.neck < 0.90 || pier.neck >= 1.0 { return false; }
        for x in 0..v.nx { v.bits_[x] = 0; }
        v.remaining = v.remaining-v.nx*v.nz;
        ak_structure_section(&mut pier,&v);
        return pier.foot == 0.0;
    }

    fn bt_tests(f: &mut FtState,s: &mut AkScene,g: &mut AkGameState,lib: &mut AkMeshLibrary,source: &OsRead) -> I32 {
        if !bt_frame_test(f,s) || !ft_load(s,g,f,source) { return ft_error("Structural reactions failed.\n"); }
        if !bt_sim(f,s,g,lib,96,8) || f.parts[25].state != 0 || f.frame.nodes[25].fraction >= 1.0 ||
            f.parts[25].strength != f.parts[25].capacity { return ft_error("Local masonry damage failed.\n"); }
        if !ft_load(s,g,f,source) { return ft_error("Wall reset failed.\n"); }
        if !ft_check_input() { return ft_error("Input test failed.\n"); }
        if !bt_sim(f,s,g,lib,295,5) || f.op.shots < 36 || g.arsenal.reloads == 0 || g.arsenal.hits == 0 {
            return ft_error("Rifle test failed.\n");
        }
        if !ft_load(s,g,f,source) || f.broken != 0 || len(&s.world.pieces) != 0 { return ft_error("Reset failed.\n"); }
        let origin: AkWorldPosition = s.physics.bodies[f.body].position;
        if !bt_sim(f,s,g,lib,46,4) { return ft_error("Controller failed.\n"); }
        let pos: AkVec3 = ak_world_relative(s.physics.bodies[f.body].position,origin,1024.0);
        if pos.y < 0.5 || pos.z < 1.5 { return ft_error("Jump or movement failed.\n"); }
        if !ft_load(s,g,f,source) || !bt_sim(f,s,g,lib,480,2) { return ft_error("RPG simulation failed.\n"); }
        if f.blast < 2 || f.detached == 0 || f.broken < 5 || g.arsenal.fracture.overflow != 0 { return ft_error("Collapse test failed.\n"); }
        if s.world.grains.rubble.serial < 50 || s.world.grains.serial == 0 || len(&s.world.pieces) != 0 ||
            s.world.grains.rubble.clipped != 0 || len(&s.world.grains.rubble.hulls) == 0 { return ft_error("GPU input test failed.\n"); }
        return 0;
    }
    fn main() -> I32 {
        let mut s: AkScene = zero<AkScene>(); let mut g: AkGameState = zero<AkGameState>();
        let mut f: FtState = zero<FtState>();
        let source: OsRead = os_file_read(utf8_bytes("BlackTide.akscene"),536870912);
        if !ft_load(&mut s,&mut g,&mut f,&source) { return ft_error("Could not initialize BlackTide.akscene.\n"); }
        let n: USize = os_arg_count();
        let mut edge_test: Bool = false;
        if n == 1 {
            let what: Buffer<U8> = os_arg(0);
            let name: Slice<U8> = slice(&what,0,len(&what));
            if ak_text_equal(name,utf8_bytes("--edge-live")) {
                edge_test = true; bt_probe_path(&mut f.op);
            } else if ak_text_equal(name,utf8_bytes("--continue")) {
                bt_path_init(&mut f.op);
                if !bt_restore(&mut f.op) { return ft_error("No valid checkpoint for this level. Use Play.cmd to start a new mission.\n"); }
                bt_deploy(&mut f,&mut s);
            } else {
                let mut test: AkMeshLibrary = zero<AkMeshLibrary>();
                ak_jobs_prepare(&mut test.workers,4,len(&s.world.entities));
                let gpu_route: Bool = ak_text_equal(name,utf8_bytes("--gpu-playthrough"));
                if gpu_route || ak_text_equal(name,utf8_bytes("--playthrough")) {
                    bt_probe_path(&mut f.op);
                    let mut finished: Bool = false;
                    if gpu_route { finished = bt_compute(&mut f,&mut s,&mut g,&mut test,5200,7); }
                    else { finished = bt_sim(&mut f,&mut s,&mut g,&mut test,5200,7); }
                    if !finished || f.op.outcome != 1 || f.op.kills != 19 {
                        return ft_error("Patrol route failed.\n");
                    }
                    if !bt_resume_test(&mut f,&mut s,&mut g,&mut test,&source) {
                        return ft_error("Checkpoint test failed.\n");
                    }
                    os_console(utf8_bytes("Victory, recovery and replay passed.\n"),false);
                    return 0;
                }
                if ak_text_equal(name,utf8_bytes("--hold")) {
                    if !bt_sim(&mut f,&mut s,&mut g,&mut test,2100,0) || f.op.outcome != 2 { return ft_error("Defeat simulation failed.\n"); }
                    return 0;
                }
                if ak_text_equal(name,utf8_bytes("--cpu-sim")) || ak_text_equal(name,utf8_bytes("--gpu-sim")) {
                    if ak_text_equal(name,utf8_bytes("--cpu-sim")) { s.world.grains = zero<AkGrainPool>(); }
                    let started: U64 = os_monotonic_ns();
                    if s.world.grains.rubble.enabled {
                        if !bt_compute(&mut f,&mut s,&mut g,&mut test,480,2) { return ft_error("Vulkan structure simulation failed.\n"); }
                    } else if !bt_sim(&mut f,&mut s,&mut g,&mut test,480,2) { return ft_error("Simulation failed.\n"); }
                    ft_num("simulation_us=",saturating_sub(os_monotonic_ns(),started)/1000);
                    os_console(utf8_bytes("\n"),false);
                    if f.blast != 4 || f.broken == 0 { return 1; }
                    return 0;
                }
                if ak_text_equal(name,utf8_bytes("--gpu-test")) {
                    if !bt_compute(&mut f,&mut s,&mut g,&mut test,0,13) { return ft_error("GPU destruction regression failed.\n"); }
                    return 0;
                }
                if ak_text_equal(name,utf8_bytes("--test")) { return bt_tests(&mut f,&mut s,&mut g,&mut test,&source); }
                return ft_error("Usage: Faultline [--test | --continue | --playthrough | --gpu-playthrough | --hold | --cpu-sim | --gpu-sim | --gpu-test | --edge-live | mode ticks output.bmp]\n");
            }
        }
        if n == 0 { bt_path_init(&mut f.op); }
        os_console(utf8_bytes("Loading harbour, materials and unit meshes...\n"),false);
        let mut store_: AkRenderStore = ft_make_store(&s);
        if store_.issue.status != 0 { return ft_error("  asset unavailable.\n"); }
        if n < 2 { return ft_play(&mut f,&mut s,&mut g,&mut store_.library,&source,edge_test); }
        if n == 3 {
            let a: Buffer<U8> = os_arg(0); let b: Buffer<U8> = os_arg(1); let out: Buffer<U8> = os_arg(2);
            let mode: USize = ft_count(slice(&a,0,len(&a)));
            let steps: USize = ft_count(slice(&b,0,len(&b)));
            if mode > 10 || steps > 5200 || steps == 0 || !bt_compute(&mut f,&mut s,&mut g,&mut store_.library,steps,mode) { return ft_error("Simulation failed.\n"); }
            if mode == 9 {
                s.physics.bodies[f.body].position = bt_world(AkVec3(-7.4,0.96,-4.2));
                f.pitch = 12.0; f.yaw = -5.0; f.shake = 0.0;
                ft_hands(&mut f,&mut s,&mut g,false);
            }
            store_.library.canvas_time = g.elapsed;
            if !ft_snapshot(&f,&s,&store_.library,mode == 6,slice(&out,0,len(&out))) { return ft_error("Rendering failed.\n"); }
            return 0;
        }
        return ft_error("Use Play.cmd, Continue.cmd or --test.\n");
    }
}
