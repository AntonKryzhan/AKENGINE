module ak.vk_structure
import ak.structure
import ak.rubble
import ak.vk_rt
import ak.vk_flight
import std.native_os

native {
    // One queue submission per active fixed step, ahead of rendering. Consume
    // only that submission's fence at the next simulation boundary.
    record AkVkStructure repr(C) {
        frames: Buffer<Resource<AkVkFrame,ak_vk_frame_destroy>>;
        programs: Buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>;
        buffers: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>;
        // DLM releases fields in reverse order. Unmap before freeing the
        // three host allocations, including on a partially opened device.
        mappings: Buffer<Resource<AkVkMapping,ak_vk_unmap>>;
        sets: Buffer<OpaqueHandle>; api: AkVkApi; queue: OpaqueHandle;
        topology: Buffer<U32>; motion: Buffer<U32>; ids: Buffer<USize>; offsets: Buffer<AkVec3>;
        plans: Buffer<AkCutPlan>; craters: Buffer<U32>; perforations: U64;
        feedback: OpaqueHandle;
        retain: Bool; retained: U64; saved: U64;
        surfaces: U64; boxes: U64; faces: U64; cpu_meshes: U64;
        rounds: AkVkFlightBatch; wait_ns: U64; fence_polls: U64; signaled: Bool;
        ready: Bool; pending: Bool; joints: Bool; changing: Bool; session: U32;
        refreshed: U64; steps: U64; solves: U64; contacts: U64; members: USize;
    }

    unsafe fn ak_vk_rebuild_pipeline(api: &AkVkApi, target: &mut AkVkRenderTarget, layout: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,6628> = ak_vk_rebuild_shader();
        return ak_vk_compute_program(api,target,layout,slice(&code,0,len(&code)));
    }

    unsafe fn ak_vk_structure_open(s: &mut AkVkStructure, api: &AkVkApi, dev: &AkVkDevice) -> AkVkStatus {
        s.api = *api; s.queue = dev.queue;
        push(&mut s.frames,ak_vk_frame_owner(api,dev));
        push(&mut s.programs,ak_vk_target_owner(api,dev));
        let f: &mut AkVkFrame = resource_get_mut(&mut s.frames[0]);
        let mut status: AkVkStatus = ak_vk_create_commands(api,dev,f);
        if status.result != 0 { return status; }
        let binding: Array<VkDescriptorSetLayoutBinding,2> = array<Array<VkDescriptorSetLayoutBinding,2>>(
            VkDescriptorSetLayoutBinding(4,7,1,32,null<OpaqueHandle>()),VkDescriptorSetLayoutBinding(5,7,1,32,null<OpaqueHandle>()));
        status = ak_vk_set_layout(api,dev.logical,slice(&binding,0,2),&mut f.set_layout);
        if status.result != 0 { return status; }
        let code: Array<U32,17116> = ak_vk_structure_shader();
        status = ak_vk_compute_program(api,resource_get_mut(&mut s.programs[0]),f.set_layout,slice(&code,0,len(&code)));
        if status.result != 0 { return status; }
        push(&mut s.programs,ak_vk_target_owner(api,dev));
        status = ak_vk_flight_pipeline(api,resource_get_mut(&mut s.programs[1]),f.set_layout);
        if status.result != 0 { return status; }
        push(&mut s.programs,ak_vk_target_owner(api,dev));
        status = ak_vk_rebuild_pipeline(api,resource_get_mut(&mut s.programs[2]),f.set_layout);
        if status.result != 0 { return status; }
        status = ak_vk_descriptor_pool(api,f,1,1,2);
        if status.result != 0 { return status; }
        status = ak_vk_descriptor_sets(api,f,&mut s.sets,1);
        if status.result != 0 { return status; }
        for i in 0..4 {
            push(&mut s.buffers,ak_vk_memory_owner(api,dev));
            let mut usage: U32 = 35; let mut bytes: U64 = 8388608;
            if i == 1 { usage = 1; }
            if i == 2 { usage = 2; bytes = 1572864; }
            if i == 3 { usage = 32; bytes = 17170432; }
            status = ak_vk_buffer(api,dev,resource_get_mut(&mut s.buffers[i]),bytes,usage,i != 0);
            if status.result != 0 { return status; }
        }
        for i in 1..4 {
            push(&mut s.mappings,ak_vk_map_owner(api,resource_get(&s.buffers[i])));
            status = ak_vk_map(api,resource_get_mut(&mut s.mappings[i-1]));
            if status.result != 0 { return status; }
        }
        ak_vk_ssbo_descriptor(api,dev.logical,s.sets[0],4,resource_get(&s.buffers[0]).buffer_,8388608);
        ak_vk_ssbo_descriptor(api,dev.logical,s.sets[0],5,resource_get(&s.buffers[3]).buffer_,17170432);
        s.ready = true;
        return ak_vk_ok();
    }

    // The four reverse links are stored in the child itself. No all-pairs scan
    // or ordering of atomic float additions is required in the reaction pass.
    fn ak_structure_packet(packet: &mut Buffer<U32>, graph: &AkStructure, w: &AkPhysicsWorld) -> Bool {
        let count: USize = len(&graph.nodes);
        if count < 2 || count > 513 { return false; }
        let first: USize = 4+count*40;
        resize(packet,first);
        for i in 0..first { packet[i] = 0; }
        packet[0] = cast<U32>(count);
        for i in 1..count {
            let n: &AkStructureNode = &graph.nodes[i];
            if !n.active { continue; }
            let a: USize = 4+i*40;
            ak_rubble_row(packet,a,n.center,bits(n.mass));
            ak_rubble_row(packet,a+4,n.half,bits(n.nominal));
            let q: AkQuat = n.orientation;
            ak_rubble_row(packet,a+8,AkVec3(q.x,q.y,q.z),bits(q.w));
            let mut level: U32 = 1;
            for k in 0..4 {
                let parent: USize = n.supports[k];
                if parent == 0 || !graph.nodes[parent].active { continue; }
                let p: USize = 4+40*parent;
                packet[a+12+k] = cast<U32>(parent);
                packet[a+32+k] = packet[p+30]; packet[p+30] = cast<U32>(i*4+k);
                if packet[p+29] >= level { level = packet[p+29]+1; }
            }
            if level > packet[1] { packet[1] = level; }
            packet[a+16] = cast<U32>(n.required); packet[a+17] = bits(n.reserve);
            packet[a+18] = bits(n.rest_arm); packet[a+19] = 1;
            packet[a+29] = level; packet[a+31] = bits(n.fatigue);
            packet[a+27] = bits(F32(1.0));
            let cut: USize = w.colliders[n.collider].cut;
            if cut == 0 { continue; }
            let v: &AkCutVolume = &w.cuts[cut-1];
            if v.remaining == v.initial { continue; }
            let at: USize = len(&*packet);
            packet[a+20] = cast<U32>(at);
            packet[a+21] = cast<U32>(v.nx); packet[a+22] = cast<U32>(v.ny); packet[a+23] = cast<U32>(v.nz);
            ak_rubble_row(packet,a+24,v.step,bits(cast<F32>(v.remaining)/cast<F32>(v.initial)));
            packet[a+28] = v.kind;
            resize(packet,at+len(&v.bits_));
            for j in 0..len(&v.bits_) { packet[at+j] = v.bits_[j]; }
        }
        packet[2] = cast<U32>(len(&*packet));
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i];
            let b: AkPhysicsBody = w.bodies[c.body];
            if b.kind != 0 || !ak_physics_running(b) || (c.flags & U32(7)) != 1 { continue; }
            let offset: AkVec3 = ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0);
            for j in 0..ak_cut_count(w,c) {
                let shape: AkPhysicsShape = ak_cut_shape(w,b,c,j,offset);
                let box_: AkAabb = ak_pc_bounds(shape);
                let size: AkVec3 = ak_geo_scale(ak_geo_subtract(box_.maximum,box_.minimum),0.5);
                let center: AkVec3 = ak_geo_scale(ak_geo_add(box_.maximum,box_.minimum),0.5);
                let mut q: AkQuat = ak_geo_quat_identity();
                let mut half: AkVec3 = size;
                if shape.kind == 1 {
                    q = ak_physics_collider_rotation(b,c); half = shape.box_.extent;
                    if c.cut != 0 { q = b.rotation; }
                }
                let at: USize = len(&*packet);
                if at+16 > 734464 { return false; }
                resize(packet,at+16);
                ak_rubble_row(packet,at,center,bits(c.material.friction));
                ak_rubble_row(packet,at+4,half,bits(c.material.restitution));
                ak_rubble_row(packet,at+8,AkVec3(q.x,q.y,q.z),bits(q.w));
                ak_rubble_row(packet,at+12,size,0);
                packet[3] = packet[3]+1;
            }
        }
        return true;
    }

    fn ak_structure_body(s: &mut AkVkStructure, id: USize, w: &AkPhysicsWorld, col: USize,
        spin: AkVec3, strength: F32, mass: F32) -> Unit {
        let c: AkPhysicsCollider = w.colliders[col];
        let b: AkPhysicsBody = w.bodies[c.body];
        let mut half: AkVec3 = c.extent; let mut delta: AkVec3 = c.center;
        if c.cut != 0 {
            let v: &AkCutVolume = &w.cuts[c.cut-1];
            if v.remaining != v.initial && len(&v.blocks) != 0 {
                let mut lo: AkVec3 = half; let mut hi: AkVec3 = ak_geo_scale(half,-1.0);
                for k in 0..len(&v.blocks) {
                    let part: AkCutBlock = v.blocks[k];
                    lo = ak_geo_min(lo,ak_geo_subtract(part.center,part.half));
                    hi = ak_geo_max(hi,ak_geo_add(part.center,part.half));
                }
                delta = ak_geo_scale(ak_geo_add(lo,hi),0.5);
                half = ak_geo_scale(ak_geo_subtract(hi,lo),0.5);
            }
        }
        let at: USize = len(&s.motion);
        resize(&mut s.motion,at+32); push(&mut s.ids,id); push(&mut s.offsets,delta);
        let q: AkQuat = b.rotation;
        let center: AkVec3 = ak_geo_add(ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0),ak_geo_rotate(q,delta));
        ak_rubble_row(&mut s.motion,at,center,bits(F32(1.0)/ak_pc_max(0.01,mass)));
        ak_rubble_row(&mut s.motion,at+4,AkVec3(q.x,q.y,q.z),bits(q.w));
        ak_rubble_row(&mut s.motion,at+8,b.velocity,0);
        ak_rubble_row(&mut s.motion,at+12,spin,bits(ak_math_clamp(c.material.friction,0.14,1.2)));
        ak_rubble_row(&mut s.motion,at+16,half,bits(c.material.restitution));
        let mut threshold: F32 = 2.85; let mut loss: F32 = 0.048;
        if c.fracture.style == 2 || c.fracture.style == 7 { threshold = 3.4; loss = 0.034; }
        if c.fracture.style == 4 || c.fracture.style == 9 { threshold = 1.2; loss = 0.14; }
        ak_rubble_row(&mut s.motion,at+20,AkVec3(b.sleep_time,threshold,loss),bits(strength));
        ak_rubble_row(&mut s.motion,at+24,ak_geo_add(w.config.gravity,ak_geo_scale(b.force,1.0/ak_pc_max(0.01,mass))),0);
        if s.feedback != ak_vk_null() { s.motion[at+27] = cast<U32>(id); }
    }

    // Submit independent cuts together. Preserve FIFO ordering if two impacts
    // share a collider, so that the next strike sees the previous hole.
    fn ak_structure_strikes(s: &mut AkVkStructure, scene: &mut AkScene, game: &mut AkGameState) -> Unit {
        ak_structure_strikes_budget(s,scene,game,32);
    }

    fn ak_structure_strikes_budget(s: &mut AkVkStructure, scene: &mut AkScene, game: &mut AkGameState, limit: USize) -> Unit {
        resize(&mut s.plans,0); resize(&mut s.craters,0);
        let count: USize = len(&game.arsenal.strikes);
        let mut take: USize = 0;
        while take < count && take < 32 && take < limit {
            let hit: AkStrike = game.arsenal.strikes[take];
            let mut duplicate: Bool = false;
            for k in 0..len(&s.plans) {
                if s.plans[k].hit.collider == hit.collider { duplicate = true; break; }
            }
            if duplicate { break; }
            take = take+1;
            let mut p: AkCutPlan = zero<AkCutPlan>();
            if !ak_cut_stage(scene,game,hit,&mut p) { continue; }
            let v: &AkCutVolume = &scene.physics.cuts[p.handle-1];
            let c: AkPhysicsCollider = scene.physics.colliders[hit.collider];
            let body: AkPhysicsBody = scene.physics.bodies[c.body];
            let address: USize = ak_cut_address(v,p.local);
            let mut heat: F32 = 0.0;
            if len(&v.heat) != 0 { heat = v.heat[address]; }
            let a: USize = len(&s.craters);
            push(&mut s.plans,p); resize(&mut s.craters,a+1536);
            ak_rubble_row(&mut s.craters,a,p.local,bits(p.radius));
            ak_rubble_row(&mut s.craters,a+4,p.axis,bits(c.fracture.stretch));
            ak_rubble_row(&mut s.craters,a+8,ak_cut_inverse(body.rotation,hit.normal),0);
            ak_rubble_row(&mut s.craters,a+12,v.step,cast<U32>(v.nx));
            ak_rubble_row(&mut s.craters,a+16,v.extent,cast<U32>(v.ny));
            s.craters[a+20] = cast<U32>(v.nz); s.craters[a+21] = c.fracture.style;
            s.craters[a+22] = c.fracture.grain; s.craters[a+23] = p.seed;
            s.craters[a+24] = hit.code; s.craters[a+27] = v.kind; s.craters[a+28] = cast<U32>(v.remaining);
            let material: AkBreakProfile = c.fracture;
            ak_rubble_row(&mut s.craters,a+1376,AkVec3(hit.joules,material.heat,material.threshold),bits(material.toughness));
            ak_rubble_row(&mut s.craters,a+1380,AkVec3(material.radius,material.soften,material.specific),bits(material.latent));
            s.craters[a+1384] = bits(c.material.density); s.craters[a+1385] = c.barrier.preset;
            s.craters[a+1386] = bits(heat); s.craters[a+1387] = cast<U32>(address);
            for k in 0..len(&v.bits_) { s.craters[a+32+k] = v.bits_[k]; }
        }
        for j in take..count { game.arsenal.strikes[j-take] = game.arsenal.strikes[j]; }
        resize(&mut game.arsenal.strikes,count-take);
    }

    fn ak_structure_changes(v: &mut AkCutVolume, data_: &Buffer<U32>, a: USize, chips: &mut Array<AkChip,16>, style: U32) -> USize {
        let was: USize = v.remaining;
        let left: USize = cast<USize>(data_[a+28]);
        if left < was {
            let full: U32 = U32(4294967295) >> cast<U32>(32-v.nz);
            for k in 0..len(&v.bits_) {
                if v.bits_[k] == data_[a+32+k] { continue; }
                if v.bits_[k] == full { ak_cut_edge(v,k); }
                v.bits_[k] = data_[a+32+k];
            }
            v.remaining = left; v.dirty = true; v.low = 0; v.high = v.nz;
        }
        for k in 0..16 {
            let at: USize = a+1056+k*20;
            let mut n: USize = cast<USize>(data_[at]);
            if n == 0 { continue; }
            if style == 9 && n > 2 { n = 2; }
            let piece: &mut AkChip = &mut chips[k];
            piece.count = n;
            let w: F32 = cast<F32>(n);
            piece.sum = ak_geo_subtract(AkVec3((cast<F32>(data_[at+1])+0.5*w)*v.step.x,
                (cast<F32>(data_[at+2])+0.5*w)*v.step.y,(cast<F32>(data_[at+3])+0.5*w)*v.step.z),ak_geo_scale(v.extent,w));
            piece.lo = ak_cut_point(&*v,cast<USize>(data_[at+4]),cast<USize>(data_[at+5]),cast<USize>(data_[at+6]));
            piece.hi = ak_cut_point(&*v,cast<USize>(data_[at+7]),cast<USize>(data_[at+8]),cast<USize>(data_[at+9]));
            for j in 0..8 {
                let tip: U32 = data_[at+10+j];
                piece.tips[j] = ak_cut_point(&*v,cast<USize>(tip & U32(31)),cast<USize>((tip >> 5) & U32(31)),cast<USize>((tip >> 10) & U32(31)));
            }
        }
        return was-v.remaining;
    }

    // A single mapped range contains only freshly published buffers. Read
    // after the batch fence. CPU query and rendering consumers share them.
    unsafe fn ak_structure_surface(address_: OpaqueHandle, scene: &mut AkScene, index: USize, job: USize,
        boxes: USize, faces: USize) -> Unit {
        let blocks: ForeignBuffer<AkCutBlock> = foreign(handle_ptr<AkCutBlock>(address_),16384);
        let vertices: ForeignBuffer<AkMeshVertex> = foreign(handle_ptr<AkMeshVertex>(address_),536576);
        let v: &mut AkCutVolume = &mut scene.physics.cuts[index];
        let d: &mut AkBreakView = &mut scene.world.broken[index];
        d.revision = wrapping_add(d.revision,U64(1));
        resize(&mut v.blocks,boxes);
        for i in 0..boxes { v.blocks[i] = blocks[job*512+i]; }
        // No per-slice CPU meshes. Keep a visibility handle, and rebuild
        // all slices if a later shot switches to the scalar path.
        resize(&mut d.parts,1);
        let mesh: &mut AkMesh = &mut d.mesh;
        resize(&mut mesh.vertices,faces*4);
        let base: USize = 12288+job*16384;
        for j in 0..faces*4 { mesh.vertices[j] = vertices[base+j]; }
        let old: USize = len(&mesh.indices)/6;
        resize(&mut mesh.indices,faces*6);
        if old < faces {
            for j in old..faces {
                let a: USize = j*6; let b: U32 = cast<U32>(j*4);
                mesh.indices[a] = b; mesh.indices[a+1] = b+1; mesh.indices[a+2] = b+2;
                mesh.indices[a+3] = b; mesh.indices[a+4] = b+2; mesh.indices[a+5] = b+3;
            }
        }
        mesh.bounds = AkAabb(AkVec3(-0.5,-1.0,-0.5),AkVec3(0.5,1.0,0.5));
        v.low = v.nz; v.high = 0; v.dirty = false;
    }

    fn ak_structure_deposit(volume: &mut AkCutVolume, stats: &mut AkCutStats, data_: &Buffer<U32>, a: USize) -> Unit {
        let temp: F32 = from_bits<F32>(data_[a+1390]);
        stats.hits = wrapping_add(stats.hits,U64(1));
        stats.peak = ak_pc_max(stats.peak,temp);
        stats.heat = stats.heat+cast<F64>(from_bits<F32>(data_[a+1388]));
        volume.strikes = wrapping_add(volume.strikes,U32(1));
        volume.peak = ak_pc_max(volume.peak,temp);
        ak_cut_heat(volume,cast<USize>(data_[a+1387]),from_bits<F32>(data_[a+1389]));
    }

    unsafe fn ak_structure_commit(s: &mut AkVkStructure, scene: &mut AkScene, game: &mut AkGameState, workers: &AkFrameWorkers) -> Unit {
        if len(&s.plans) == 0 { return; }
        let dst: &AkVkMemory = resource_get(&s.buffers[3]);
        let mapped: Bool = ak_vk_mapped_sync(&s.api,dst,true).result == 0;
        for i in 0..len(&s.plans) {
            let a: USize = i*1536;
            let mut plan: AkCutPlan = s.plans[i];
            let index: USize = plan.handle-1;
            ak_structure_deposit(&mut scene.physics.cuts[index],&mut game.arsenal.fracture,&s.craters,a);
            if s.craters[a+29] == 0 { continue; }
            plan.radius = from_bits<F32>(s.craters[a+3]); plan.budget = from_bits<F32>(s.craters[a+1391]);
            let style: U32 = scene.physics.colliders[plan.hit.collider].fracture.style;
            let mut chips: Array<AkChip,16> = zero<Array<AkChip,16>>();
            let removed: USize = ak_structure_changes(&mut scene.physics.cuts[index],&s.craters,a,&mut chips,style);
            let mut event: AkGrainBurst = zero<AkGrainBurst>();
            ak_cut_emit(scene,game,plan,&mut event,chips,removed,from_bits<F32>(s.craters[a+25]));
            ak_cut_burst(scene,plan.hit,event);
            if scene.physics.cuts[index].dirty {
                let boxes: USize = cast<USize>(s.craters[a+30]);
                let faces: USize = cast<USize>(s.craters[a+31]);
                if mapped && s.craters[a+26] == 0 && boxes <= 512 && faces <= 4096 &&
                    ((boxes > 0 && faces > 0) || scene.physics.cuts[index].remaining == 0) {
                    ak_structure_surface(resource_get(&s.mappings[2]).address_,scene,index,i,boxes,faces);
                    s.surfaces = wrapping_add(s.surfaces,U64(1));
                    s.boxes = wrapping_add(s.boxes,cast<U64>(boxes)); s.faces = wrapping_add(s.faces,cast<U64>(faces));
                } else {
                    if s.craters[a+26] != 0 { ak_cut_split(scene,game,index); }
                    ak_cut_refresh(scene,game,index,workers);
                    s.cpu_meshes = wrapping_add(s.cpu_meshes,U64(1));
                }
                game.arsenal.impacts.refreshed = wrapping_add(game.arsenal.impacts.refreshed,U64(1));
                game.changed = true;
            }
        }
        resize(&mut s.plans,0); resize(&mut s.craters,0);
    }

    unsafe fn ak_vk_structure_send(s: &mut AkVkStructure, update: Bool, fatigue: Bool, dt: F32) -> AkVkStatus {
        let n: USize = len(&s.ids);
        let size: USize = len(&s.motion);
        let joints: Bool = update || fatigue;
        let cuts: USize = len(&s.plans);
        if cuts > 32 || len(&s.craters) != cuts*1536 { return AkVkStatus(-1,"Structure cut count"); }
        let launch: Bool = s.rounds.count != 0 || len(&s.rounds.inputs) != 0;
        if !launch && !joints && n == 0 && cuts == 0 { return ak_vk_ok(); }
        if !s.ready || s.pending || n > 512 || len(&s.topology) < 4 || dt <= 0.0 { return AkVkStatus(-1,"Structure batch"); }
        let api: &AkVkApi = &s.api;
        let f: &AkVkFrame = resource_get(&s.frames[0]);
        let target: &AkVkRenderTarget = resource_get(&s.programs[0]);
        let local: OpaqueHandle = resource_get(&s.buffers[0]).buffer_;
        let upload: &AkVkMemory = resource_get(&s.buffers[1]);
        let output: OpaqueHandle = resource_get(&s.buffers[2]).buffer_;
        let cmd: OpaqueHandle = f.commands;
        let reset: I32 = call_trusted(vkResetCommandPool,api.resetCommandPool,f.logical,f.pool,0);
        if reset != 0 { return AkVkStatus(reset,"Structure command reset"); }
        let cleared: I32 = call_trusted(vkResetFences,api.resetFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)));
        if cleared != 0 { return AkVkStatus(cleared,"Structure fence reset"); }
        let start: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let result: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&start)));
        if result != 0 { return AkVkStatus(result,"Structure command begin"); }
        ak_ray_barrier(api,cmd,0x1800,0x1800,0x1840,0x1060);
        let reuse: Bool = s.retain && n > 0 && !update;
        s.retain = false;
        if n != 0 && s.feedback != ak_vk_null() {
            let reaction: VkBufferCopy = VkBufferCopy(1704976,3600000,16384);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,s.feedback,local,1,as_raw(borrowed_ptr(&reaction)));
            s.feedback = ak_vk_null();
        }
        if reuse {
            s.retained = wrapping_add(s.retained,cast<U64>(n));
            s.saved = wrapping_add(s.saved,cast<U64>(size)*4);
        }
        if launch || update || (n != 0 && !reuse) || cuts != 0 {
            let mut words: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&s.mappings[0]).address_),2097152);
            if n != 0 && !reuse {
                ak_vk_stage_words(&mut words,0,slice(&s.motion,0,size));
                let motion: VkBufferCopy = VkBufferCopy(0,0,cast<U64>(size)*4);
                call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,upload.buffer_,local,1,as_raw(borrowed_ptr(&motion)));
            }
            if update {
                ak_vk_stage_words(&mut words,65536,slice(&s.topology,0,len(&s.topology)));
                let packet: VkBufferCopy = VkBufferCopy(262144,262144,cast<U64>(len(&s.topology))*4);
                call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,upload.buffer_,local,1,as_raw(borrowed_ptr(&packet)));
            }
            if cuts != 0 {
                ak_vk_stage_words(&mut words,800000,slice(&s.craters,0,len(&s.craters)));
                let masks: VkBufferCopy = VkBufferCopy(3200000,3200000,cast<U64>(cuts)*6144);
                call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,upload.buffer_,local,1,as_raw(borrowed_ptr(&masks)));
            }
            if launch { ak_launch_upload(&mut s.rounds,api,cmd,upload.buffer_,local,&mut words); }
            let status: AkVkStatus = ak_vk_mapped_sync(api,upload,false);
            if status.result != 0 { return status; }
        }
        ak_ray_barrier(api,cmd,0x1000,0x800,0x1000,0x60);
        let count: USize = cast<USize>(s.topology[0]);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,data(&s.sets),0,null<U32>());
        for k in 0..8 {
            if k == 7 && cuts == 0 { continue; }
            if (k < 2 && !update) || (k == 6 && !joints) || (k >= 2 && k < 6 && n == 0) { continue; }
            let mut groups: USize = n;
            if k == 0 { groups = count; }
            if k == 1 { groups = 1; }
            if k == 6 { groups = (count+63)/64; }
            if k == 7 { groups = cuts; }
            let args: Array<U32,4> = array<Array<U32,4>>(cast<U32>(n),cast<U32>(k),cast<U32>(count),bits(dt));
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&args)))));
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>(groups),1,1);
            ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
        }
        if cuts != 0 {
            let build: &AkVkRenderTarget = resource_get(&s.programs[2]);
            call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,build.pipeline);
            for phase in 0..2 {
                let mut groups: U32 = 1;
                if phase == 1 { groups = 64; }
                let args: Array<U32,4> = array<Array<U32,4>>(cast<U32>(phase),cast<U32>(cuts),0,0);
                call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,build.layout,32,0,16,
                    handle_ptr<U8>(handle(as_raw(borrowed_ptr(&args)))));
                call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,groups,cast<U32>(cuts),1);
                if phase == 0 { ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60); }
            }
            ak_ray_barrier(api,cmd,0x800,0x4000,0x40,0x2000);
        }
        if launch { ak_launch_dispatch(&s.rounds,api,cmd,resource_get(&s.programs[1]),dt); }
        ak_ray_barrier(api,cmd,0x800,0x1000,0x40,0x800);
        if launch { ak_launch_copy(&mut s.rounds,api,cmd,local,output); }
        if n != 0 {
            let span: VkBufferCopy = VkBufferCopy(0,0,cast<U64>(size)*4);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,local,output,1,as_raw(borrowed_ptr(&span)));
        }
        if joints {
            let loads: VkBufferCopy = VkBufferCopy(131072,131072,cast<U64>(count)*64);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,local,output,1,as_raw(borrowed_ptr(&loads)));
        }
        if cuts != 0 {
            let changes: VkBufferCopy = VkBufferCopy(3200000,196608,cast<U64>(cuts)*6144);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,local,output,1,as_raw(borrowed_ptr(&changes)));
        }
        ak_ray_barrier(api,cmd,0x1000,0x4000,0x1000,0x2000);
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,cmd);
        if ended != 0 { return AkVkStatus(ended,"Structure command end"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4; info.commandBufferCount = 1; info.pCommandBuffers = as_raw(borrowed_ptr(&f.commands));
        let sent: I32 = call_trusted(vkQueueSubmit,api.queueSubmit,s.queue,1,as_raw(borrowed_ptr(&info)),f.fence);
        if sent != 0 { return AkVkStatus(sent,"Structure queue submit"); }
        s.pending = true; s.joints = joints; s.members = count;
        s.perforations = wrapping_add(s.perforations,cast<U64>(cuts));
        s.steps = wrapping_add(s.steps,U64(1)); s.contacts = wrapping_add(s.contacts,cast<U64>(n));
        if update { s.solves = wrapping_add(s.solves,U64(1)); }
        return ak_vk_ok();
    }

    // Poll without blocking the window thread. The caller keeps its fixed-step
    // credit and all latched input until this fence is actually ready.
    unsafe fn ak_vk_structure_poll(s: &mut AkVkStructure) -> I32 {
        if !s.pending || s.signaled { return 0; }
        let f: &AkVkFrame = resource_get(&s.frames[0]);
        let result: I32 = call_trusted(vkWaitForFences,s.api.waitForFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)),1,0);
        if result == 0 { s.signaled = true; }
        if result == 2 { s.fence_polls = wrapping_add(s.fence_polls,U64(1)); }
        return result;
    }

    unsafe fn ak_vk_structure_wait(s: &mut AkVkStructure) -> Bool {
        if !s.pending { return true; }
        if s.signaled { s.signaled = false; s.pending = false; return true; }
        let start: U64 = os_monotonic_ns();
        let f: &AkVkFrame = resource_get(&s.frames[0]);
        let result: I32 = call_trusted(vkWaitForFences,s.api.waitForFences,f.logical,1,as_raw(borrowed_ptr(&f.fence)),
            1,U64(18446744073709551615));
        s.wait_ns = wrapping_add(s.wait_ns,saturating_sub(os_monotonic_ns(),start));
        s.pending = false;
        return result == 0;
    }

    unsafe fn ak_vk_structure_read(s: &mut AkVkStructure, graph: &mut AkStructure) -> Bool {
        if !s.pending { return true; }
        if !ak_vk_structure_wait(s) || len(&graph.nodes) != s.members { return false; }
        let out: &AkVkMemory = resource_get(&s.buffers[2]);
        if ak_vk_mapped_sync(&s.api,out,true).result != 0 { return false; }
        let words: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&s.mappings[1]).address_),393216);
        for j in 0..len(&s.craters) { s.craters[j] = words[49152+j]; }
        let traces: USize = s.rounds.count*s.rounds.stride;
        for j in 0..s.rounds.count {
            let a: USize = s.rounds.stride*j;
            let hits: USize = cast<USize>(words[131072+a+9]);
            if hits > 17 || 20+28*hits > s.rounds.stride { return false; }
            for k in 0..20+28*hits { s.rounds.output[a+k] = words[131072+a+k]; }
        }
        for j in 0..len(&s.rounds.inputs) {
            let id: USize = s.rounds.owners[j];
            if id < s.rounds.count && s.rounds.output[s.rounds.stride*id+11] == 0 { continue; }
            for i in 0..s.rounds.columns {
                let a: USize = traces+(j*s.rounds.columns+i)*16;
                s.rounds.output[a+15] = words[131072+a+15];
                if from_bits<F32>(s.rounds.output[a+15]) > 0.0 {
                    for k in 0..15 { s.rounds.output[a+k] = words[131072+a+k]; }
                }
            }
        }
        for j in 0..len(&s.ids) {
            let a: USize = 32*j;
            for k in 0..16 { s.motion[a+k] = words[a+k]; }
            s.motion[a+20] = words[a+20]; s.motion[a+28] = words[a+28];
        }
        if s.joints {
            s.changing = false;
            for id in 1..s.members {
                let n: &mut AkStructureNode = &mut graph.nodes[id];
                if !n.active { continue; }
                let b: USize = 32768+id*16;
                n.load = from_bits<F32>(words[b]); n.risk = from_bits<F32>(words[b+1]);
                n.fraction = from_bits<F32>(words[b+2]); n.neck = from_bits<F32>(words[b+3]);
                n.axis = AkVec3(from_bits<F32>(words[b+4]),from_bits<F32>(words[b+5]),from_bits<F32>(words[b+6]));
                n.foot = from_bits<F32>(words[b+7]); n.fatigue = from_bits<F32>(words[b+15]);
                if !is_finite(n.risk) || !ak_geo_vec_finite(n.axis) { return false; }
                if n.fatigue > 0.0 || n.risk > 1.0 { s.changing = true; }
            }
        }
        return true;
    }
}
