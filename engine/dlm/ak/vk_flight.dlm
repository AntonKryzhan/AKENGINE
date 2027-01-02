module ak.vk_flight
import ak.ballistics
import ak.rubble
import ak.vk_rt

native {
    // Word addresses relative to binding 4. Static shape rows are retained
    // until geometry changes. Only live poses, wear and hot cells are staged.
    record AkVkFlightBatch repr(C) {
        solids: Buffer<U32>; dynamic_: Buffer<U32>; output: Buffer<U32>;
        inputs: Buffer<AkBlastRequest>; owners: Buffer<USize>;
        count: USize; stride: USize; columns: USize; revision: U32; masks: USize; changed: Bool;
        traces: U64; hits: U64; waves: U64; uploads: U64; downloads: U64; packets: U64;
    }

    unsafe fn ak_vk_flight_pipeline(api: &AkVkApi, target: &mut AkVkRenderTarget, layout: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,19370> = ak_vk_flight_shader();
        return ak_vk_compute_program(api,target,layout,slice(&code,0,len(&code)));
    }

    fn ak_launch_pose(rows: &mut Buffer<U32>, at: USize, w: &AkPhysicsWorld, i: USize) -> Unit {
        let c: AkPhysicsCollider = w.colliders[i];
        let b: AkPhysicsBody = w.bodies[c.body];
        let mut q: AkQuat = ak_physics_collider_rotation(b,c);
        let mut center: AkVec3 = ak_geo_add(ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0),ak_geo_rotate(b.rotation,c.center));
        if c.kind == 2 { q = ak_geo_quat_identity(); }
        if c.cut != 0 && w.cuts[c.cut-1].initial != w.cuts[c.cut-1].remaining {
            center = ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0); q = b.rotation;
        }
        let mut motion: AkVec3 = zero<AkVec3>();
        if b.kind != 0 && !b.sleeping { motion = b.velocity; }
        ak_rubble_row(rows,at,center,0);
        ak_rubble_row(rows,at+4,AkVec3(q.x,q.y,q.z),bits(q.w));
        ak_rubble_row(rows,at+8,motion,bits(b.mass));
    }

    fn ak_launch_shapes(rows: &mut Buffer<U32>, w: &AkPhysicsWorld) -> Bool {
        let length: USize = len(&w.colliders)*48;
        resize(rows,length);
        for j in 0..length { rows[j] = 0; }
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i]; let a: USize = 48*i;
            let b: AkPhysicsBody = w.bodies[c.body];
            let mat: AkBarrier = c.barrier;
            ak_launch_pose(rows,a,w,i);
            let mut half: AkVec3 = c.extent; let mut kind: U32 = c.kind;
            let mut radius: F32 = ak_geo_length(half);
            if kind == 0 || kind == 3 {
                half = AkVec3(c.radius,0.0,0.0); if kind == 3 { half.y = c.half_height; }
                radius = half.x+half.y;
            }
            let mut style: U32 = c.fracture.style;
            if style == 0 && mat.preset != 0 { style = ak_break_default(mat.preset).style; }
            let mut transmission: F32 = 0.0;
            if style == 9 { transmission = 1.0; }
            else if style == 4 { transmission = 0.54; }
            else if style == 2 || style == 7 { transmission = 0.22; }
            else if style == 5 || style == 8 { transmission = 0.32; }
            else if c.fracture.cells > 0 { transmission = 0.06; }
            ak_rubble_row(rows,a+16,AkVec3(c.material.density,c.material.restitution,c.material.friction),mat.preset);
            ak_rubble_row(rows,a+20,AkVec3(mat.strength,mat.modulus,mat.loss),bits(mat.deformation));
            ak_rubble_row(rows,a+24,AkVec3(mat.sound,mat.dissipation,mat.thickness),c.layer);
            rows[a+28] = b.entity.index; rows[a+29] = b.entity.generation;
            rows[a+30] = bits(transmission); rows[a+31] = c.flags;
            if c.cut != 0 {
                let cut: &AkCutVolume = &w.cuts[c.cut-1];
                rows[a+32] = cast<U32>(cut.nx); rows[a+33] = cast<U32>(cut.ny); rows[a+34] = cast<U32>(cut.nz);
                ak_rubble_row(rows,a+36,cut.step,0);
                ak_rubble_row(rows,a+42,AkVec3(c.fracture.specific,c.fracture.soften,c.fracture.latent),c.barrier.preset);
                if cut.remaining != cut.initial {
                    kind = 1; half = cut.extent; radius = ak_geo_length(half);
                    let begin: USize = len(&*rows); let first: USize = begin+len(&cut.bits_);
                    if first+8*len(&cut.blocks) > 655360 { return false; }
                    rows[a+35] = cast<U32>(1179648+begin);
                    rows[a+40] = cast<U32>(len(&cut.blocks)); rows[a+41] = cast<U32>(1179648+first);
                    resize(rows,first+8*len(&cut.blocks));
                    for j in 0..len(&cut.bits_) { rows[begin+j] = cut.bits_[j]; }
                    for j in 0..len(&cut.blocks) {
                        ak_rubble_row(rows,first+8*j,cut.blocks[j].center,0);
                        ak_rubble_row(rows,first+8*j+4,cut.blocks[j].half,0);
                    }
                }
            }
            rows[a+3] = bits(radius+0.00001);
            ak_rubble_row(rows,a+12,half,kind);
        }
        return true;
    }

    fn ak_launch_queue(r: &mut AkVkFlightBatch, s: &AkScene, g: &mut AkGameState, revision: U32) -> Bool {
        let w: &AkPhysicsWorld = &s.physics;
        r.count = 0; r.stride = 0; r.changed = false;
        resize(&mut r.owners,0); resize(&mut r.inputs,0);
        if g.arsenal.deferred { r.count = len(&g.arsenal.flights); }
        let extra: USize = len(&g.arsenal.external_blasts);
        if r.count == 0 && extra == 0 { return true; }
        if r.count > 64 || extra > 8 || len(&w.colliders) > 1024 || len(&w.colliders) == 0 { return false; }
        if revision != r.revision || len(&w.cuts) != r.masks || len(&r.solids) == 0 || r.columns != len(&w.colliders) {
            if !ak_launch_shapes(&mut r.solids,w) { return false; }
            r.revision = revision; r.masks = len(&w.cuts); r.changed = true;
            r.columns = len(&w.colliders);
        }
        let words: &mut Buffer<U32> = &mut r.dynamic_;
        resize(words,4096+4*r.columns);
        ak_rubble_row(words,0,w.config.gravity,0);
        for i in 0..r.count+extra {
            let b: USize = 16+i*48;
            let mut charge: AkBlastRequest = zero<AkBlastRequest>();
            if i < r.count {
                let f: AkFlight = g.arsenal.flights[i];
                let p: AkWeaponProfile = s.world.entities[cast<USize>(f.owner.index)-1].weapon;
                // Up to eight passes, eight rebounds and one terminal segment.
                // Reserve only the longest path in this batch of at most 64 rounds.
                if p.passes > 8 || p.bounces > 8 { return false; }
                let pitch: USize = 20+28*(1+cast<USize>(p.passes+p.bounces));
                if pitch > r.stride { r.stride = pitch; }
                ak_rubble_row(words,b,ak_world_relative(f.position,zero<AkWorldPosition>(),1024.0),bits(f.distance));
                ak_rubble_row(words,b+4,f.velocity,bits(f.age));
                ak_rubble_row(words,b+8,AkVec3(f.delay,p.range,p.mass),bits(p.diameter));
                words[b+12] = bits(p.drag); words[b+13] = bits(p.gravity); words[b+14] = p.instant; words[b+15] = p.layers;
                ak_rubble_row(words,b+16,p.wind,bits(p.air));
                words[b+20] = p.passes; words[b+21] = p.bounces; words[b+22] = f.passes; words[b+23] = f.bounces;
                for j in 0..f.count {
                    let col: USize = f.inside[j]; words[b+24+j] = 4294967295;
                    if col < r.columns && w.bodies[w.colliders[col].body].entity.generation == f.generation[j] { words[b+24+j] = cast<U32>(col); }
                }
                words[b+32] = f.owner.index;
                words[b+34] = bits(p.rotor.length);
                if p.rotor.length > 0.0 {
                    words[b+35] = bits(p.rotor.align); words[b+36] = bits(p.rotor.damping);
                    words[b+37] = bits(p.rotor.lift); words[b+38] = bits(p.rotor.specific); words[b+39] = bits(p.rotor.cooling);
                    ak_rubble_row(words,b+40,f.axis,bits(f.kelvin)); ak_rubble_row(words,b+44,f.momentum,0);
                }
                charge.owner = f.owner; charge.profile = p;
            } else {
                charge = g.arsenal.external_blasts[i-r.count];
                ak_rubble_row(words,b,ak_world_relative(charge.point,zero<AkWorldPosition>(),1024.0),0);
                ak_rubble_row(words,b+4,charge.normal,0); words[b+15] = charge.profile.layers;
            }
            if charge.profile.blast > 0.0 {
                let slot: USize = len(&r.inputs);
                if slot >= 12 { return false; }
                words[3800+slot] = cast<U32>(i);
                words[b+33] = bits(charge.profile.blast);
                push(&mut r.inputs,charge); push(&mut r.owners,i);
            }
        }
        words[3] = cast<U32>(r.stride);
        for i in 0..r.columns {
            let c: AkPhysicsCollider = w.colliders[i]; let b: AkPhysicsBody = w.bodies[c.body];
            let a: USize = 4096+4*i; words[a] = 0; words[a+3] = 0;
            if (c.flags & U32(3)) != 1 || !ak_physics_enabled(b) || c.layer == 0 { continue; }
            words[a+1] = bits(c.barrier.wear);
            if c.cut != 0 {
                let cut: &AkCutVolume = &w.cuts[c.cut-1];
                if cut.remaining == 0 { continue; }
                let n: USize = len(&cut.active);
                if n > 0 {
                    let first: USize = len(&*words);
                    if first+n*2 > 131072 { return false; }
                    resize(words,first+2*n);
                    words[a+2] = cast<U32>(1048576+first); words[a+3] = cast<U32>(n);
                    for j in 0..n {
                        let k: USize = cut.active[j];
                        words[first+j*2] = cast<U32>(k); words[first+j*2+1] = bits(cut.heat[k]);
                    }
                }
            }
            if b.kind == 0 { words[a] = cast<U32>(1179648+48*i); }
            else {
                let pos: USize = len(&*words);
                if pos+12 > 131072 { return false; }
                resize(words,pos+12); words[a] = cast<U32>(1048576+pos);
                ak_launch_pose(words,pos,w,i);
            }
        }
        resize(&mut g.arsenal.external_blasts,0);
        return true;
    }
    unsafe fn ak_launch_upload(r: &mut AkVkFlightBatch, api: &AkVkApi, cmd: OpaqueHandle, src: OpaqueHandle, dst: OpaqueHandle,
        mapped: &mut ForeignBuffer<U32>) -> Unit {
        for j in 0..2 {
            let mut bytes: U64 = cast<U64>(len(&r.dynamic_))*4;
            let mut offset: U64 = 4194304;
            if j == 0 { ak_vk_stage_words(mapped,1048576,slice(&r.dynamic_,0,len(&r.dynamic_))); }
            else {
                if !r.changed { break; }
                ak_vk_stage_words(mapped,1179648,slice(&r.solids,0,len(&r.solids)));
                bytes = cast<U64>(len(&r.solids))*4; offset = 4718592;
            }
            let copy: VkBufferCopy = VkBufferCopy(offset,offset,bytes);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,src,dst,1,as_raw(borrowed_ptr(&copy)));
            r.uploads = wrapping_add(r.uploads,bytes);
        }
        r.packets = wrapping_add(r.packets,U64(1));
    }

    unsafe fn ak_launch_dispatch(r: &AkVkFlightBatch, api: &AkVkApi, cmd: OpaqueHandle,
        pipeline: &AkVkRenderTarget, dt: F32) -> Unit {
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,pipeline.pipeline);
        for j in 0..2 {
            if j == 0 && r.count == 0 { continue; }
            if j == 1 && len(&r.inputs) == 0 { continue; }
            let args: Array<U32,4> = array<Array<U32,4>>(cast<U32>(r.count),cast<U32>(j),cast<U32>(r.columns),bits(dt));
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,pipeline.layout,32,0,16,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&args)))));
            if j == 0 { call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(r.count),1,1); }
            else {
                ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(r.columns),cast<U32>(len(&r.inputs)),1);
            }
        }
    }

    unsafe fn ak_launch_copy(r: &mut AkVkFlightBatch, api: &AkVkApi, cmd: OpaqueHandle, src: OpaqueHandle, dst: OpaqueHandle) -> Unit {
        let flights: USize = r.count*r.stride;
        let blast: USize = len(&r.inputs)*r.columns*16;
        if flights > 0 {
            let a: VkBufferCopy = VkBufferCopy(7340032,524288,cast<U64>(flights)*4);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,src,dst,1,as_raw(borrowed_ptr(&a)));
        }
        if blast > 0 {
            let b: VkBufferCopy = VkBufferCopy(7471104,524288+cast<U64>(flights)*4,cast<U64>(blast)*4);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,src,dst,1,as_raw(borrowed_ptr(&b)));
        }
        resize(&mut r.output,flights+blast);
        r.downloads = wrapping_add(r.downloads,cast<U64>(flights+blast)*4);
    }

    fn ak_launch_vec(words: &Buffer<U32>, a: USize) -> AkVec3 {
        return AkVec3(from_bits<F32>(words[a]),from_bits<F32>(words[a+1]),from_bits<F32>(words[a+2]));
    }

    fn ak_launch_point(words: &Buffer<U32>, a: USize) -> AkWorldPosition {
        return ak_world_add_offset(zero<AkWorldPosition>(),ak_launch_vec(words,a),1024.0);
    }

    fn ak_launch_accept(r: &mut AkVkFlightBatch, s: &mut AkScene, g: &mut AkGameState) -> Bool {
        return ak_launch_publish(r,s,g,true);
    }

    fn ak_launch_publish(r: &mut AkVkFlightBatch, s: &mut AkScene, g: &mut AkGameState, delayed: Bool) -> Bool {
        if r.count == 0 && len(&r.inputs) == 0 { return true; }
        if len(&g.arsenal.flights) < r.count || len(&s.physics.colliders) != r.columns { return false; }
        let words: &Buffer<U32> = &r.output;
        if delayed {
            resize(&mut g.arsenal.events,0); resize(&mut g.arsenal.pulses,0); g.arsenal.received = true;
        }
        let mut kept: USize = 0;
        for i in 0..r.count {
            let a: USize = i*r.stride;
            let mut f: AkFlight = g.arsenal.flights[i];
            let p: AkWeaponProfile = s.world.entities[cast<USize>(f.owner.index)-1].weapon;
            if words[a+9] > 17 || words[a+10] > 17 || 20+28*cast<USize>(words[a+10]) > r.stride || words[a+9] > words[a+10] || words[a+8] > 1 { return false; }
            r.traces = wrapping_add(r.traces,cast<U64>(words[a+10]));
            g.arsenal.casts = wrapping_add(g.arsenal.casts,cast<U64>(words[a+10]));
            for j in 0..cast<USize>(words[a+10]) {
                let before: AkWorldPosition = f.position;
                let mut code: U32 = 0;
                if j < cast<USize>(words[a+9]) {
                    let b: USize = a+20+j*28; let col: USize = cast<USize>(words[b+3]);
                    if col >= r.columns || words[b+7] < 1 || words[b+7] > 3 { return false; }
                    let c: AkPhysicsCollider = s.physics.colliders[col];
                    let id: AkEntityId = s.physics.bodies[c.body].entity;
                    if id.index != words[b+22] || id.generation != words[b+23] { return false; }
                    f.position = ak_launch_point(words,b); f.velocity = ak_launch_vec(words,b+8); f.distance = from_bits<F32>(words[b+11]);
                    let hit: AkFlightHit = AkFlightHit(true,col,id,0.0,ak_launch_vec(words,b+4),from_bits<F32>(words[b+21]));
                    let next: AkVec3 = ak_launch_vec(words,b+12);
                    let answer: AkImpactResult = AkImpactResult(words[b+7],zero<AkVec3>(),from_bits<F32>(words[b+19]),
                        from_bits<F32>(words[b+15]),hit.path,from_bits<F32>(words[b+20]));
                    if !is_finite(answer.spent) || !ak_geo_vec_finite(next) || !ak_world_is_finite(f.position) { return false; }
                    code = ak_flight_apply(s,g,&mut f,p,hit,c,answer,next,ak_launch_vec(words,b+16),true);
                    r.hits = wrapping_add(r.hits,U64(1));
                } else { f.position = ak_launch_point(words,a); }
                if p.tracer > 0.0 && len(&s.world.tracers) < 4096 {
                    push(&mut s.world.tracers,AkShotPath(before,f.position,p.tracer,0.06+1.0/60.0,code));
                }
            }
            if p.rotor.length > 0.0 {
                f.axis = ak_launch_vec(words,a+12); f.momentum = ak_launch_vec(words,a+16); f.kelvin = from_bits<F32>(words[a+15]);
                if !ak_geo_vec_finite(f.axis) || !ak_geo_vec_finite(f.momentum) || !is_finite(f.kelvin) { return false; }
                g.arsenal.fracture.temperature = f.kelvin;
                g.arsenal.fracture.rotation = ak_geo_dot(f.axis,f.momentum)/(0.78539816*p.mass*p.diameter*p.diameter);
            }
            if words[a+8] != 0 {
                f.position = ak_launch_point(words,a); f.velocity = ak_launch_vec(words,a+4);
                f.age = from_bits<F32>(words[a+7]); f.distance = from_bits<F32>(words[a+3]); f.delay = 0.0;
                if !ak_geo_vec_finite(f.velocity) || !ak_world_is_finite(f.position) || !is_finite(f.distance) { return false; }
                g.arsenal.flights[kept] = f; kept = kept+1;
            }
        }
        if r.count != 0 { resize(&mut g.arsenal.flights,kept); }
        for i in 0..len(&r.inputs) {
            let mut request: AkBlastRequest = r.inputs[i];
            let mut direct: USize = r.columns;
            let id: USize = r.owners[i];
            if id < r.count {
                let a: USize = id*r.stride;
                if words[a+11] == 0 || words[a+9] == 0 { continue; }
                let j: USize = a+20+(cast<USize>(words[a+9])-1)*28;
                direct = cast<USize>(words[j+3]); request.point = ak_launch_point(words,j); request.normal = ak_launch_vec(words,j+4);
            }
            let p: AkWeaponProfile = request.profile;
            let center: AkWorldPosition = ak_world_add_offset(request.point,ak_geo_scale(request.normal,ak_pc_min(0.012,p.blast*0.01)),1024.0);
            r.waves = wrapping_add(r.waves,U64(1));
            g.arsenal.impacts.blasts = wrapping_add(g.arsenal.impacts.blasts,U64(1));
            for j in 0..r.columns {
                let a: USize = r.stride*r.count+(i*r.columns+j)*16;
                let cover: F32 = from_bits<F32>(words[a+15]);
                if cover < 0.0 { continue; }
                if cover < 1.0 { g.arsenal.impacts.covered = wrapping_add(g.arsenal.impacts.covered,U64(1)); }
                if cover == 0.0 { continue; }
                let target: AkEntityId = s.physics.bodies[s.physics.colliders[j].body].entity;
                if target.index != words[a+12] || target.generation != words[a+13] { return false; }
                let dir: AkVec3 = ak_launch_vec(words,a+4);
                let h: AkBlastContact = AkBlastContact(request.owner,target,j,ak_launch_point(words,a),ak_geo_scale(dir,-1.0),
                    dir,ak_launch_vec(words,a+8),from_bits<F32>(words[a+7]),from_bits<F32>(words[a+3]));
                if !ak_geo_vec_finite(h.velocity) || !is_finite(h.weight) { return false; }
                ak_blast_apply(s,g,request.owner,p,h,direct,from_bits<F32>(words[a+11]));
            }
            ak_rubble_pulse(&mut s.world.grains.rubble,center,p.blast,p.layers);
        }
        r.count = 0; resize(&mut r.inputs,0);
        return true;
    }
}
