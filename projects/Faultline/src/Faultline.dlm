module faultline
import ak.simulation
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
    record FtMember repr(C) {
        at: USize; body: USize; col: USize; links: Array<USize,4>; minimum: USize;
        strength: F32; capacity: F32; delay: F32; spin: AkVec3; push_: AkVec3;
        state: U32; time: F32; previous: AkVec3; profile: U32;
    }
    record FtTrim repr(C) { at: USize; parent: USize; local: AkVec3; facing: AkQuat; }
    record FtInput repr(C) {
        fire: Bool; reload: Bool; aim: Bool; jump: Bool; run: Bool; select_: USize;
        right: F32; forward: F32; dx: F32; dy: F32;
    }
    record FtAudio repr(C) {
        tones: Array<F32,8>; seed: U32; low: F32; wind: F32; phase: F32; muted: Bool;
        output: AkOutput; pcm: Buffer<U8>;
    }
    record FtState repr(C) {
        parts: Buffer<FtMember>; trim: Buffer<FtTrim>; map_: Buffer<USize>;
        body: USize; controller: USize; ar: USize; rpg: USize; flash: USize; firelight: USize;
        rifles: Array<USize,2>; fx: Array<USize,44>; cycle: Array<USize,7>;
        yaw: F32; pitch: F32; selected: USize; scope: F32; recoil: F32; shift: F32; hit: F32;
        stride: F32; walking: F32; shake: F32; burn: F32; rng: U32; ticks: U64;
        broken: USize; detached: USize; blast: USize; total: USize; hitcount: USize;
        slow: Bool; hud: Bool; fps: USize;
        audio: FtAudio;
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
    fn ft_bind(f: &mut FtState, s: &mut AkScene) -> Bool {
        f.rng = 738949; f.audio.seed = 9113; f.hud = true;
        f.body = ak_character_controlled(&s.characters,&s.physics);
        if f.body >= len(&s.physics.bodies) || len(&s.characters.controllers) == 0 { return false; }
        for i in 0..len(&s.characters.controllers) { if s.characters.controllers[i].body == f.body { f.controller = i; } }
        resize(&mut f.parts,129); resize(&mut f.map_,len(&s.world.entities));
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
            if tag == 0 || tag > 128 || f.parts[tag].profile != 0 || name[16] < 48 || name[16] > 52 { return false; }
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
        for i in 1..len(&f.parts) {
            let m: FtMember = f.parts[i];
            for j in 0..4 { if m.links[j] != 0 && f.parts[m.links[j]].profile == 0 { return false; } }
        }
        for i in 0..len(&s.world.entities) {
            let e: &AkEntity = &s.world.entities[i];
            let name: Slice<U8> = slice(&e.name,0,len(&e.name));
            if len(name) < 5 || name[0] != 68 || name[4] != 32 { continue; }
            let tag: USize = ft_tag(name,1);
            if tag == 0 { continue; }
            if tag > 128 || f.parts[tag].profile == 0 { return false; }
            let body: AkPhysicsBody = s.physics.bodies[f.parts[tag].body];
            let rel: AkVec3 = ak_cut_inverse(body.rotation,ak_world_relative(ak_ecs_position(e),body.position,1024.0));
            let inv: AkQuat = AkQuat(-body.rotation.x,-body.rotation.y,-body.rotation.z,body.rotation.w);
            push(&mut f.trim,FtTrim(i,tag,rel,ak_geo_quat_multiply(inv,ak_transform_quat_from_euler(e.transform.value.rotation))));
        }
        return true;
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
            ak_cut_chip(&mut s.world.pieces,&mut g.arsenal.fracture,b,c,cluster,pitch,f.rng,tint,axis,e,i%2 == 0);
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
        let radius: F32 = ak_pc_max(0.25,s.world.entities[f.rpg].weapon.blast);
        for j in 1..len(&f.parts) {
            let m: FtMember = f.parts[j];
            if m.profile == 0 || m.state == 3 { continue; }
            let b: AkPhysicsBody = s.physics.bodies[m.body];
            let c: AkPhysicsCollider = s.physics.colliders[m.col];
            let toward: AkVec3 = ak_world_relative(center,b.position,1024.0);
            let near: AkVec3 = ak_pc_closest_box(ak_cut_inverse(b.rotation,toward),c.extent);
            let offset: AkVec3 = ak_geo_rotate(b.rotation,near);
            let gap: F32 = ak_geo_length(ak_geo_subtract(toward,offset));
            if gap > radius { continue; }
            let dir: AkVec3 = ak_geo_normalize(ak_geo_subtract(AkVec3(0.0,0.48,0.0),toward),n);
            let power: F32 = (1.0-gap/radius);
            let falloff: F32 = power*power;
            // Blast impulse over the visible projected area. Use the local box inertia about its centre.
            let v: AkVec3 = ak_cut_inverse(b.rotation,dir);
            let h: AkVec3 = c.extent;
            let area: F32 = 4.0*(abs(v.x)*h.y*h.z+abs(v.y)*h.x*h.z+abs(v.z)*h.x*h.y);
            let dv: F32 = ak_pc_min(12.0,falloff*area*820.0/ak_pc_max(1.0,b.mass));
            let impulse: AkVec3 = ak_geo_scale(dir,dv);
            let torque: AkVec3 = ak_cut_inverse(b.rotation,ak_geo_cross(offset,impulse));
            let angular: AkVec3 = AkVec3(3.0*torque.x/ak_pc_max(0.01,h.y*h.y+h.z*h.z),
                3.0*torque.y/ak_pc_max(0.01,h.x*h.x+h.z*h.z),3.0*torque.z/ak_pc_max(0.01,h.x*h.x+h.y*h.y));
            f.parts[j].spin = ak_character_limit(ak_geo_add(m.spin,ak_geo_rotate(b.rotation,angular)),4.0);
            ft_wound(&mut f.parts[j],2.52*falloff,impulse);
            if m.state == 2 {
                ak_physics_wake(&mut s.physics,m.body);
                s.physics.bodies[m.body].velocity = ak_geo_add(b.velocity,impulse);
            } else if falloff > 0.075 && f.parts[j].strength > 0.0 {
                let point: AkWorldPosition = ak_world_add_offset(b.position,offset,1024.0);
                ak_cut_queue(&mut g.arsenal,AkStrike(m.col,point,dir,ak_geo_scale(dir,-1.0),2700.0*falloff,1));
            }
        }
        for j in 1..4 { ft_fx(f,s,j,center,g.elapsed,1.0); }
        let eye: AkWorldPosition = s.physics.bodies[f.body].position;
        let distance: F32 = ak_geo_length(ak_world_relative(center,eye,1024.0));
        f.blast = f.blast+1; f.shake = 1.15/(1.0+0.043*distance); f.burn = 1.0;
        f.audio.tones[2] = 1.0;
        ft_place(&mut s.world.entities[f.firelight],center,zero<AkVec3>());
    }

    fn ft_shots(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState) -> Unit {
        for j in 0..len(&g.arsenal.events) {
            let shot: AkShotEvent = g.arsenal.events[j];
            let rocket: Bool = shot.owner.index == cast<U32>(f.rpg+1);
            if shot.code == 0 {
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
                ft_wound(&mut f.parts[part],amount,ak_geo_scale(shot.normal,-5.6*amount));
                f.hit = 1.0;
            }
            if rocket && shot.code == 1 { ft_explode(f,s,g,shot.point,shot.normal); }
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

    fn ft_frame(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, dt: F32) -> Unit {
        for j in 1..len(&f.parts) {
            let mut m: FtMember = f.parts[j];
            if m.profile == 0 || m.state == 3 { continue; }
            let mut b: AkPhysicsBody = s.physics.bodies[m.body];
            if m.state == 2 {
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
            } else if m.state == 0 && m.minimum != 0 {
                let mut live: USize = 0;
                let mut deficit: AkVec3 = zero<AkVec3>();
                for k in 0..4 {
                    let link: USize = m.links[k];
                    if link == 0 { continue; }
                    let parent: FtMember = f.parts[link];
                    if parent.state < 2 { live = live+1; }
                    else {
                        let lever: AkVec3 = ak_world_relative(s.physics.bodies[parent.body].position,b.position,1024.0);
                        deficit = ak_geo_add(deficit,AkVec3(lever.x,0.0,lever.z));
                    }
                }
                if live < m.minimum {
                    m.state = 1; m.delay = 0.084+0.048*ft_rand(&mut f.rng);
                    let torque: AkVec3 = ak_geo_cross(deficit,AkVec3(0.0,-1.0,0.0));
                    m.spin = ak_geo_add(m.spin,ak_geo_scale(ak_geo_normalize(torque,AkVec3(0.43,0.15,0.32)),1.43));
                    f.audio.tones[3] = 0.8;
                }
            } else if m.state == 1 {
                m.delay = m.delay-dt;
                if m.delay <= 0.0 {
                    m.state = 2; f.detached = f.detached+1;
                    b.kind = 2; b.sleeping = false; b.inverse_mass = 1.0/ak_pc_max(1.0,b.mass);
                    b.velocity = ak_geo_add(ak_geo_scale(m.push_,0.46),AkVec3(ft_rand(&mut f.rng)*0.39,-0.35,ft_rand(&mut f.rng)*0.59));
                    m.previous = b.velocity;
                    s.physics.bodies[m.body] = b;
                    ft_fx(f,s,0,b.position,g.elapsed,0.58);
                }
            }
            f.parts[j] = m;
        }
        // Stagger support checks. A sleeping chip can lose its floor during a later collapse.
        let phase: USize = cast<USize>(f.ticks%20);
        let mut piece: USize = phase;
        while piece < len(&s.world.pieces) {
            let p: AkPiece = s.world.pieces[piece];
            if p.flags == 2 {
                let radius: F32 = ak_pc_min(p.half.x,ak_pc_min(p.half.y,p.half.z))*0.72;
                let contact: AkPhysicsHit = ak_physics_sweep(&s.physics,p.origin,AkVec3(0.0,-0.047,0.0),
                    radius,10,zero<AkEntityId>());
                if !contact.hit && g.arsenal.fracture.physical < 96 {
                    s.world.pieces[piece].flags = 1;
                    s.world.pieces[piece].velocity = AkVec3(0.0,-0.28,0.0);
                    g.arsenal.fracture.physical = g.arsenal.fracture.physical+1;
                    if g.arsenal.fracture.sleeping != 0 { g.arsenal.fracture.sleeping = g.arsenal.fracture.sleeping-1; }
                } else if contact.hit && g.arsenal.fracture.sleeping < 384 && p.life < 45.0 {
                    s.world.pieces[piece].life = 45.0;
                }
            }
            piece = piece+20;
        }
        for k in 0..len(&f.trim) {
            let d: FtTrim = f.trim[k]; let parent: FtMember = f.parts[d.parent];
            if parent.state < 2 { continue; }
            if parent.state == 3 { s.world.entities[d.at].life.state = 4; s.world.entities[d.at].light.intensity = 0.0; continue; }
            let b: AkPhysicsBody = s.physics.bodies[parent.body];
            let center: AkWorldPosition = ak_world_add_offset(b.position,ak_geo_rotate(b.rotation,d.local),1024.0);
            ft_place(&mut s.world.entities[d.at],center,ak_tree_euler(ak_geo_quat_multiply(b.rotation,d.facing)));
        }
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
    fn ft_view(f: &FtState, s: &AkScene, w: USize, h: USize) -> AkRasterCamera {
        let q: AkQuat = ft_head(f);
        let half: F32 = (57.0-18.0*f.scope)*0.00872664626;
        let ty: F32 = sin(half)/cos(half);
        return AkRasterCamera(ft_eye(f,s),AkQuat(-q.x,-q.y,-q.z,q.w),ty*cast<F32>(w)/cast<F32>(h),ty,0.008,185.0,true,false,0);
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

    fn ft_tick(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers, key: FtInput) -> Bool {
        let seconds: F64 = 1.0/60.0;
        let dt: F32 = cast<F32>(seconds);
        f.ticks = wrapping_add(f.ticks,U64(1));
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
        let fired: U64 = g.arsenal.fired;
        if !ak_simulation_jobs(s,g,AkCharacterInput(motion,key.jump,true),seconds,workers) { return false; }
        if m.loading != 0.0 && s.world.magazines[hand].loading == 0.0 { f.audio.tones[6] = 1.0; }
        ft_shots(f,s,g); ft_frame(f,s,g,dt);
        let mut velocity: AkVec3 = s.physics.bodies[f.body].velocity;
        velocity.y = 0.0;
        let mut actual: F32 = ak_geo_length(velocity);
        if s.characters.controllers[f.controller].ground_state != 1 { actual = 0.0; }
        let before: F32 = f.stride;
        f.walking = f.walking*0.79+ak_math_saturate(actual/5.0)*0.21;
        f.stride = f.stride+dt*actual*2.54;
        if sin(before)*sin(f.stride) < 0.0 { f.audio.tones[7] = 1.0; }
        if f.stride > 6.2831853 { f.stride = f.stride-6.2831853; }
        let flash: Bool = g.arsenal.fired > fired;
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
        if !ak_scripts_open(g,&*s,utf8_bytes("")) || !ft_bind(f,s) { return false; }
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
        hud: AkHud; valid: Bool; paused: Bool; show: Bool; slow: Bool; muted: Bool; hint: Bool;
        rounds: U32; reserve: U32; load: F32; weapon: USize; hit: Bool; scoped: Bool;
        gap: I32; broken: USize; fps: USize;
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
        if cache.valid && cache.hud.layer.width == width && cache.hud.layer.height == height &&
            cache.hud.revision == s.world.ui_revision && cache.paused == pause && cache.show == show &&
            (!show || (cache.rounds == m.rounds && cache.reserve == m.spare && cache.load == fill &&
                cache.weapon == slot && cache.hit == (f.hit > 0.0) && cache.scoped == (f.scope >= 0.92) &&
                cache.hint == hint && cache.gap == gap && cache.broken == f.broken && cache.fps == f.fps &&
                cache.slow == f.slow && cache.muted == f.audio.muted)) { return true; }
        cache.valid = true; cache.paused = pause; cache.show = show; cache.hint = hint;
        cache.rounds = m.rounds; cache.reserve = m.spare; cache.load = fill; cache.weapon = slot;
        cache.hit = f.hit > 0.0; cache.scoped = f.scope >= 0.92; cache.gap = gap;
        cache.broken = f.broken; cache.fps = f.fps; cache.slow = f.slow; cache.muted = f.audio.muted;
        let h: &mut AkHud = &mut cache.hud;
        h.dirty = true;
        if !ak_ui_layout(h,&s.world,width,height,1,true) { return false; }
        ak_ui_paint(h,&s.world,lib);
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let w: I32 = cast<I32>(width); let d: I32 = cast<I32>(height);
        let x: I32 = w/2; let y: I32 = d/2;
        let white: U32 = 0xfff8f7ec; let gray: U32 = 0xffbfd0d4;
        let gold: U32 = 0xffffb343; let ink: U32 = 0xca0b141b;
        if pause {
            ft_rect(h,0,0,w,d,0x7a040b12);
            ft_rect(h,x-203,y-180,406,360,0xf30d1921);
            ft_rect(h,x-203,y-180,406,4,gold);
            ft_text(h,x-174,y-157,330,13,gold,"FAULTLINE     /     VILLA  07");
            ft_text(h,x-174,y-132,345,28,white,"Range paused");
            let left: Array<Utf8,8> = array<Array<Utf8,8>>("WASD","Shift / Space","LMB / RMB","1 / 2 / Wheel","R","T","F1 / M / F5","Q");
            let right: Array<Utf8,8> = array<Array<Utf8,8>>("Move","Sprint / Jump","Fire / Aim","Rifle / RPG","Reload","Slow motion","HUD / Mute / Reset","Exit");
            for j in 0..8 {
                let v: I32 = y-80+cast<I32>(j)*24;
                ft_text(h,x-174,v,141,15,gray,left[j]); ft_text(h,x-12,v,200,15,white,right[j]);
            }
            ft_rect(h,x-176,y+124,352,34,0xfff7af47);
            ft_text(h,x-86,y+131,240,15,0xff121d26,"ESC   /   CLICK TO RESUME");
        } else if f.hud {
            let mut color: U32 = white;
            if m.rounds == 0 { color = gold; }
            if w >= 534 && d >= 300 {
                ft_rect(h,24,24,205,33,ink);
                ft_rect(h,24,24,4,33,gold);
                ft_text(h,42,31,127,15,white,"FAULTLINE");
                ft_text(h,140,32,86,13,gold,"VILLA 07");
                if f.slow { ft_rect(h,24,62,129,28,ink); ft_text(h,34,65,117,14,gold,"TIME   x 0.25"); }
                if f.audio.muted { ft_rect(h,158,62,71,28,ink); ft_text(h,168,65,60,14,white,"MUTED"); }
                if f.fps != 0 {
                    ft_rect(h,w-110,24,86,29,ink);
                    ft_value(h,w-96,29,68,13,gray,cast<U64>(f.fps)," FPS");
                }
                ft_rect(h,24,d-91,198,65,ink);
                let pct: USize = (100*f.broken)/f.total;
                ft_text(h,39,d-80,135,13,gray,"DESTRUCTION");
                ft_value(h,162,d-81,60,15,gold,cast<U64>(pct),"%");
                for i in 0..21 {
                    let mut c: U32 = 0xff455058;
                    if i*100 < 21*pct { c = gold; }
                    ft_rect(h,40+cast<I32>(i)*8,d-48,6,9,c);
                }
                if hint {
                    ft_rect(h,x-154,d-59,308,32,ink);
                    ft_text(h,x-138,d-53,290,13,white,"1   RIFLE       2   RPG       R   RELOAD       ESC   HELP");
                }
            }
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
                ft_rect(h,x-50,y+48,100,25,ink); ft_text(h,x-38,y+51,90,13,gold,"RELOADING");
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
                for j in 0..4 {
                    let sx: I32 = cast<I32>(j%2)*2-1;
                    let sy: I32 = cast<I32>(j/2)*2-1;
                    for k in 9..16 { ft_rect(h,x+sx*cast<I32>(k)-1,y+sy*cast<I32>(k)-1,2,2,gold); }
                }
            }
        }
        if pause || f.hud { h.layer.bounds = AkRect(0,0,w,d); }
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
            let mixed: F32 = air+crack+thump+sub+shards+echo+snap+shoe*(a.low*0.49+0.048*x);
            let side: F32 = (pane*0.085+stone*0.065+boom*0.07+rifle*0.1)*(y-x);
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
        source: &OsRead, gpu: &mut AkVkWindow, window: &Window, initial: VkExtent2D, mouse: &mut FtMouse) -> I32 {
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
        while true {
            let mut reset: Bool = false;
            for i in 0..256 {
                let event: Array<U64,4> = window_poll(window,wait);
                wait = 0;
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
                    dirty = true; prev = os_monotonic_ns(); continue;
                }
                if keys.unfocused { continue; }
                let press: Bool = kind == 10 && event[2] == 0;
                let code: U64 = event[1];
                if press && code == 0x1ffc2 { reset = true; break; }
                if (press && code == 0x1ff1b) || (paused && kind == 2 && event[3] == 1) {
                    paused = !paused;
                    if paused { ft_release(mouse); }
                    command = zero<FtInput>(); controls = zero<AkControlState>();
                    resize(&mut keys.keys,0); prev = os_monotonic_ns();
                    delta = 0.0; dirty = true; continue;
                }
                if paused {
                    if press && code == 113 { return 0; }
                    continue;
                }
                if press && code == 0x1ffbe { f.hud = !f.hud; dirty = true; }
                if press && code == 116 { f.slow = !f.slow; quarter = 0; }
                if press && code == 109 { f.audio.muted = !f.audio.muted; }
                if kind == 8 { command.select_ = 2-f.selected; }
                ak_control_pointer(&mut controls,&mut keys,&event);
            }
            if reset {
                let quiet: Bool = f.audio.muted;
                if !ft_load(s,g,f,source) { return ft_error("Villa reset failed.\n"); }
                f.audio.muted = quiet;
                paused = false; command = zero<FtInput>(); controls = zero<AkControlState>();
                resize(&mut keys.keys,0); quarter = 0; delta = step; prev = os_monotonic_ns();
                ft_release(mouse);
            }
            if !visible { wait = 60; continue; }
            let now: U64 = os_monotonic_ns();
            let elapsed: F64 = cast<F64>(saturating_sub(now,prev))/1000000000.0;
            prev = now;
            if !paused {
                delta = delta+elapsed;
                if delta > 0.1 { delta = 0.1; }
                if delta >= step {
                    if !ft_look(mouse,size,&mut command) {
                        command.dx = command.dx+controls.dx*0.15; command.dy = command.dy+controls.dy*0.15;
                    }
                    controls.dx = 0.0; controls.dy = 0.0;
                }
                while delta >= step {
                    delta = delta-step;
                    if quarter == 0 {
                        ft_controls(&keys,&mut command);
                        if !ft_tick(f,s,g,&lib.workers,command) { return ft_error("Simulation failed.\n"); }
                        ak_input_finish(&mut keys); command = zero<FtInput>();
                        dirty = true;
                    }
                    if f.slow { quarter = (quarter+1)%4; }
                    ft_sound(&mut f.audio,true);
                }
            }
            if !dirty { wait = 1; if paused { wait = 40; } continue; }
            let w: USize = cast<USize>(size.width); let h: USize = cast<USize>(size.height);
            lib.canvas_time = g.elapsed;
            let eye: AkRasterCamera = ft_view(&*f,&*s,w,h);
            if !ft_draw_hud(&mut hud,&*f,&*s,&*lib,w,h,paused) { return ft_error("HUD failed.\n"); }
            let status: AkVkStatus = ak_vk_window_draw_ui(gpu,size,&s.world,eye,&*lib,false,&hud.hud.layer);
            dirty = status.result != 0;
            if dirty && status.result != 1 && status.result != 2 && status.result != 1000001003 && status.result != -1000001004 {
                return ft_error(status.operation);
            }
            if dirty { wait = 2; }
            else if !paused { count = count+1; }
            let span: U64 = saturating_sub(now,epoch);
            if span >= 1000000000 {
                f.fps = cast<USize>(cast<U64>(count)*1000000000/span);
                count = 0; epoch = now;
            }
        }
    }
    fn ft_play(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, lib: &mut AkMeshLibrary, source: &OsRead) -> I32 {
        let window: Window = window_open("FAULTLINE   /   VILLA 07",1280,720);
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
            let rc: I32 = ft_loop(f,s,g,lib,source,live,&window,size,&mut mouse);
            ft_release(&mut mouse);
            return rc;
        }
    }

    fn ft_report(f: &FtState, g: &AkGameState, s: &AkScene) -> Unit {
        ft_num("ticks=",f.ticks); ft_num(" shots=",g.arsenal.fired); ft_num(" hits=",g.arsenal.hits);
        ft_num(" cuts=",g.arsenal.fracture.hits); ft_num(" blasts=",cast<U64>(f.blast));
        ft_num(" released=",cast<U64>(f.detached)); ft_num(" shattered=",cast<U64>(f.broken));
        ft_num(" chips=",cast<U64>(len(&s.world.pieces))); ft_num(" overflow=",g.arsenal.fracture.overflow);
        ft_num(" reloads=",g.arsenal.reloads);
        let at: AkVec3 = ak_world_relative(s.physics.bodies[f.body].position,zero<AkWorldPosition>(),1024.0);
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
            if tick == 0 { a.select_ = 2; a.dx = 4.7; a.dy = -0.62; }
            a.fire = tick == 14 || tick == 133 || tick == 250 || tick == 360;
            if tick == 120 { a.dx = -16.0; a.dy = 1.0; }
            if tick == 235 { a.dx = 33.0; a.dy = -6.0; }
            if tick == 349 { a.dx = -28.0; a.dy = -3.0; }
        }
        return a;
    }
    fn ft_exercise(f: &mut FtState, s: &mut AkScene, g: &mut AkGameState, lib: &mut AkMeshLibrary,
        frames: USize, mode: USize) -> Bool {
        for j in 0..frames {
            if !ft_tick(f,s,g,&lib.workers,ft_example(j,mode)) { return false; }
            ft_sound(&mut f.audio,false);
            if j%60 == 59 { ft_report(&*f,&*g,&*s); }
        }
        lib.canvas_time = g.elapsed;
        ft_report(&*f,&*g,&*s);
        return true;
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
        let status: AkVkStatus = ak_vk_render_series(&mut frame,&s.world,eye,lib,false,&hud.hud.layer,&mut profile,1);
        if status.result != 0 { os_console(utf8_bytes(status.operation),true); return false; }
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
    fn main() -> I32 {
        let mut s: AkScene = zero<AkScene>(); let mut g: AkGameState = zero<AkGameState>();
        let mut f: FtState = zero<FtState>();
        let source: OsRead = os_file_read(utf8_bytes("Villa.akscene"),536870912);
        if !ft_load(&mut s,&mut g,&mut f,&source) { return ft_error("Could not initialize Villa.akscene.\n"); }
        let mut store_: AkRenderStore = ft_make_store(&s);
        if store_.issue.status != 0 { return ft_error("  asset unavailable.\n"); }
        let n: USize = os_arg_count();
        if n == 0 { return ft_play(&mut f,&mut s,&mut g,&mut store_.library,&source); }
        if n == 3 {
            let a: Buffer<U8> = os_arg(0); let b: Buffer<U8> = os_arg(1); let out: Buffer<U8> = os_arg(2);
            let mode: USize = ft_count(slice(&a,0,len(&a)));
            let steps: USize = ft_count(slice(&b,0,len(&b)));
            if mode > 6 || steps > 3600 || steps == 0 || !ft_exercise(&mut f,&mut s,&mut g,&mut store_.library,steps,mode) { return ft_error("Simulation failed.\n"); }
            if !ft_snapshot(&f,&s,&store_.library,mode == 6,slice(&out,0,len(&out))) { return ft_error("Rendering failed.\n"); }
            return 0;
        }
        let arg: Buffer<U8> = os_arg(0);
        if n != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--test")) {
            return ft_error("Usage: Faultline [--test | mode ticks output.bmp]\n");
        }
        if !ft_check_input() { return ft_error("Keyboard or mouse mapping failed.\n"); }
        if !ft_exercise(&mut f,&mut s,&mut g,&mut store_.library,295,5) || g.arsenal.fired != 36 ||
            g.arsenal.reloads == 0 || g.arsenal.hits == 0 || f.scope < 0.99 || s.world.magazines[f.ar].rounds != 36 {
            return ft_error("Rifle test failed.\n");
        }
        if !ft_load(&mut s,&mut g,&mut f,&source) || f.broken != 0 || len(&s.world.pieces) != 0 { return ft_error("Reset failed.\n"); }
        let origin: AkWorldPosition = s.physics.bodies[f.body].position;
        if !ft_exercise(&mut f,&mut s,&mut g,&mut store_.library,46,4) { return ft_error("Controller failed.\n"); }
        let pos: AkVec3 = ak_world_relative(s.physics.bodies[f.body].position,origin,1024.0);
        if pos.y < 0.5 || pos.z < 1.5 { return ft_error("Jump or movement failed.\n"); }
        if !ft_load(&mut s,&mut g,&mut f,&source) { return ft_error("Reset failed.\n"); }
        if !ft_exercise(&mut f,&mut s,&mut g,&mut store_.library,600,2) { return ft_error("Simulation failed.\n"); }
        if f.blast < 4 || g.arsenal.reloads < 3 || f.detached == 0 || f.broken < 8 || g.arsenal.fracture.overflow != 0 { return ft_error("Collapse test failed.\n"); }
        return 0;
    }
}
