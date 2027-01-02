module ak.fracture
import ak.damage
import ak.rubble

native {
    fn ak_cut_work(enabled: Bool, count: USize) -> USize {
        if enabled && count < 128 { return 128; }
        return count;
    }

    fn ak_cut_random(seed: U32) -> F32 {
        let mut x: U32 = seed;
        x = wrapping_mul(x ^ (x >> 16),U32(2146121005));
        x = wrapping_mul(x ^ (x >> 15),U32(2221713035));
        return cast<F32>((x ^ (x >> 16)) & U32(16777215))*(1.0/16777216.0);
    }

    fn ak_cut_inverse(q: AkQuat, v: AkVec3) -> AkVec3 {
        return ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),v);
    }

    fn ak_cut_point(v: &AkCutVolume, x: USize, y: USize, z: USize) -> AkVec3 {
        return AkVec3((cast<F32>(x)+0.5)*v.step.x-v.extent.x,(cast<F32>(y)+0.5)*v.step.y-v.extent.y,
            (cast<F32>(z)+0.5)*v.step.z-v.extent.z);
    }

    fn ak_cut_bit(z: USize) -> U32 { return U32(1) << cast<U32>(z); }

    fn ak_cut_cell(v: &AkCutVolume, x: I32, y: I32, z: I32) -> Bool {
        if x < 0 || y < 0 || z < 0 || x >= cast<I32>(v.nx) || y >= cast<I32>(v.ny) || z >= cast<I32>(v.nz) { return false; }
        return (v.bits_[cast<USize>(x)+cast<USize>(y)*v.nx] & ak_cut_bit(cast<USize>(z))) != 0;
    }

    fn ak_cut_axis(n: U32, size: F32, extent: F32) -> USize {
        return cast<USize>(floor(ak_math_clamp(cast<F32>(n)*(size/extent)+0.5,6.0,32.0)));
    }

    fn ak_cut_kind(e: &AkEntity) -> U32 {
        let k: U32 = ak_mesh_kind(slice(&e.mesh.mesh,0,len(&e.mesh.mesh)));
        if k < 3 || k > 6 { return 0; }
        return k;
    }

    // One word per XY column. The volume is allocated only on first contact.
    fn ak_cut_volume(index: USize, e: &AkEntity, cells: U32) -> AkCutVolume {
        let mut v: AkCutVolume = zero<AkCutVolume>();
        v.kind = ak_cut_kind(e); v.collider = index;
        let scale: AkVec3 = e.transform.value.scale;
        v.extent = AkVec3(abs(scale.x)*0.5,abs(scale.y)*0.5,abs(scale.z)*0.5);
        if v.kind == 6 { v.extent.y = abs(scale.y); }
        let size: F32 = ak_pc_max(v.extent.x,ak_pc_max(v.extent.y,v.extent.z));
        if v.kind == 0 || size > 10000.0 || ak_pc_min(v.extent.x,ak_pc_min(v.extent.y,v.extent.z)) < 0.001 { return zero<AkCutVolume>(); }
        v.nx = ak_cut_axis(cells,v.extent.x,size); v.ny = ak_cut_axis(cells,v.extent.y,size);
        v.nz = ak_cut_axis(cells,v.extent.z,size);
        v.step = AkVec3(v.extent.x*2.0/cast<F32>(v.nx),v.extent.y*2.0/cast<F32>(v.ny),v.extent.z*2.0/cast<F32>(v.nz));
        resize(&mut v.bits_,v.nx*v.ny);
        if v.kind == 3 {
            resize(&mut v.flat,v.nx*v.ny);
            for i in 0..len(&v.flat) { v.flat[i] = 1; }
        }
        for y in 0..v.ny {
            for x in 0..v.nx {
                let mut mask: U32 = 0;
                for z in 0..v.nz {
                    if v.kind != 3 {
                        let q: AkVec3 = ak_cut_point(&v,x,y,z);
                        let dx: F32 = q.x/v.extent.x;
                        let dz: F32 = q.z/v.extent.z;
                        let mut dy: F32 = q.y/v.extent.y;
                        if v.kind == 5 { dy = 0.0; }
                        if v.kind == 6 { dy = ak_pc_max(0.0,abs(dy)*2.0-1.0); }
                        if dx*dx+dy*dy+dz*dz > 1.0 { continue; }
                    }
                    mask = mask | ak_cut_bit(z); v.remaining = v.remaining+1;
                }
                v.bits_[x+y*v.nx] = mask;
            }
        }
        v.low = 0; v.high = v.nz; v.initial = v.remaining;
        return move v;
    }

    fn ak_cut_attach(s: &mut AkScene, index: USize) -> USize {
        let c: AkPhysicsCollider = s.physics.colliders[index];
        let owner: USize = cast<USize>(s.physics.bodies[c.body].entity.index)-1;
        if c.cut != 0 { return c.cut; }
        if len(&s.world.cut_map) == 0 { resize(&mut s.world.cut_map,len(&s.world.entities)); }
        if owner >= len(&s.world.cut_map) || s.world.cut_map[owner] != 0 || len(&s.physics.cuts) >= 512 { return 0; }
        let v: AkCutVolume = ak_cut_volume(index,&s.world.entities[owner],c.fracture.cells);
        if v.nx == 0 { return 0; }
        let mut draw: AkBreakView = zero<AkBreakView>();
        draw.owner = owner;
        push(&mut s.world.broken,move draw); push(&mut s.physics.cuts,move v);
        let handle: USize = len(&s.physics.cuts);
        s.world.cut_map[owner] = handle; s.physics.colliders[index].cut = handle;
        return handle;
    }

    // Combine Z runs into disjoint boxes. The solver still sees a single broad-phase proxy.
    fn ak_cut_boxes(v: &mut AkCutVolume) -> Unit {
        resize(&mut v.blocks,0);
        let mut free: Array<U32,1024> = zero<Array<U32,1024>>();
        for i in 0..len(&v.bits_) { free[i] = v.bits_[i]; }
        for y in 0..v.ny {
            for x in 0..v.nx {
                let i: USize = x+y*v.nx;
                while free[i] != 0 {
                    let mut z: USize = 0;
                    while (free[i] & ak_cut_bit(z)) == 0 { z = z+1; }
                    let mut end: USize = z;
                    let mut mask: U32 = 0;
                    while end < v.nz && (free[i] & ak_cut_bit(end)) != 0 { mask = mask | ak_cut_bit(end); end = end+1; }
                    let mut right: USize = x+1;
                    while right < v.nx && (free[right+y*v.nx] & mask) == mask { right = right+1; }
                    let mut next: USize = y;
                    while next < v.ny {
                        let mut fits: Bool = true;
                        for j in x..right { if (free[j+next*v.nx] & mask) != mask { fits = false; break; } }
                        if !fits { break; }
                        for j in x..right { free[j+next*v.nx] = free[j+next*v.nx] ^ mask; }
                        next = next+1;
                    }
                    let half: AkVec3 = AkVec3(cast<F32>(right-x)*v.step.x*0.5,cast<F32>(next-y)*v.step.y*0.5,cast<F32>(end-z)*v.step.z*0.5);
                    let origin: AkVec3 = AkVec3(cast<F32>(x)*v.step.x-v.extent.x,cast<F32>(y)*v.step.y-v.extent.y,cast<F32>(z)*v.step.z-v.extent.z);
                    push(&mut v.blocks,AkCutBlock(ak_geo_add(origin,half),half));
                }
            }
        }
    }

    fn ak_cut_vertex(v: &AkCutVolume, x: I32, y: I32, z: I32, style: U32) -> AkVec3 {
        let mut p: AkVec3 = AkVec3(cast<F32>(x),cast<F32>(y),cast<F32>(z));
        // All faces sharing a corner use the same dual vertex. Keep planar faces and original box corners.
        let mut sum: AkVec3 = zero<AkVec3>();
        let mut n: F32 = 0.0;
        for i in 0..8 {
            let ix: I32 = cast<I32>(i%2);
            let iy: I32 = cast<I32>((i/2)%2);
            let iz: I32 = cast<I32>(i/4);
            if ak_cut_cell(v,x-ix,y-iy,z-iz) {
                sum = ak_geo_add(sum,AkVec3(0.5-cast<F32>(ix),0.5-cast<F32>(iy),0.5-cast<F32>(iz)));
                n = n+1.0;
            }
        }
        if n != 4.0 && n > 0.0 {
            let mut factor: F32 = 0.65;
            if style == 3 || v.kind != 3 { factor = 0.95; }
            if v.kind == 3 {
                let mut edges: USize = 0;
                if x == 0 || x == cast<I32>(v.nx) { edges = edges+1; }
                if y == 0 || y == cast<I32>(v.ny) { edges = edges+1; }
                if z == 0 || z == cast<I32>(v.nz) { edges = edges+1; }
                if edges > 1 { factor = 0.0; }
            }
            p = ak_geo_add(p,ak_geo_scale(sum,factor/n));
            // Jitter only fracture corners. Shared voxel coordinates give matching
            // seams on both slices, even when the two jobs run concurrently.
            if factor > 0.0 && v.kind == 3 && style != 3 {
                let seed: U32 = cast<U32>(x+y*43+z*1879);
                let rough: F32 = 0.32*factor;
                p.x = p.x+(ak_cut_random(seed ^ 79)-0.5)*rough;
                p.y = p.y+(ak_cut_random(seed ^ 951)-0.5)*rough;
                p.z = p.z+(ak_cut_random(seed ^ 131)-0.5)*rough;
            }
        }
        p = AkVec3(p.x/cast<F32>(v.nx)-0.5,p.y/cast<F32>(v.ny)-0.5,p.z/cast<F32>(v.nz)-0.5);
        if v.kind == 6 { p.y = p.y*2.0; }
        return p;
    }

    fn ak_cut_slice(z: USize, v: &AkCutVolume, style: U32) -> AkMesh guarantees(ThreadSafe) {
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds = ak_geo_empty_aabb();
        let pitch: USize = v.nx+1;
        let area: USize = pitch*(v.ny+1);
        let mut ready: Buffer<U8> = buffer<U8>(area*2);
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(area*2);
        let corners: Array<USize,24> = array<Array<USize,24>>(0,4,6,2,1,3,7,5,0,1,5,4,2,6,7,3,0,2,3,1,4,5,7,6);
        let ox: Array<I32,6> = array<Array<I32,6>>(-1,1,0,0,0,0);
        let oy: Array<I32,6> = array<Array<I32,6>>(0,0,-1,1,0,0);
        let oz: Array<I32,6> = array<Array<I32,6>>(0,0,0,0,-1,1);
        for y in 0..v.ny {
            let mut skip: USize = 0;
            for x in 0..v.nx {
                if x < skip { continue; }
                if (v.bits_[x+v.nx*y] & ak_cut_bit(z)) == 0 { continue; }
                // Collapse intact planar runs in the same row. Keep a one-cell ring at the cut for bevels.
                skip = x+1;
                if v.kind == 3 && v.flat[x+v.nx*y] != 0 {
                    while skip < v.nx && v.flat[skip+v.nx*y] != 0 { skip = skip+1; }
                    if x > 0 && skip < v.nx && y > 0 && y+1 < v.ny && z > 0 && z+1 < v.nz { continue; }
                }
                for face in 0..6 {
                    let mut column: USize = x;
                    if face == 1 { column = skip-1; }
                    if ak_cut_cell(v,cast<I32>(column)+ox[face],cast<I32>(y)+oy[face],cast<I32>(z)+oz[face]) { continue; }
                    let mut quad: Array<AkVec3,4> = zero<Array<AkVec3,4>>();
                    for j in 0..4 {
                        let key: USize = corners[face*4+j];
                        let cx: USize = x+(skip-x)*(key%2); let cy: USize = y+(key/2)%2; let cz: USize = key/4;
                        let at: USize = cx+cy*pitch+cz*area;
                        if ready[at] == 0 {
                            points[at] = ak_cut_vertex(v,cast<I32>(cx),cast<I32>(cy),cast<I32>(cz+z),style);
                            ready[at] = 1;
                        }
                        quad[j] = points[at];
                    }
                    let n: AkVec3 = ak_geo_cross(ak_geo_subtract(quad[2],quad[0]),ak_geo_subtract(quad[3],quad[1]));
                    let normal: AkVec3 = ak_geo_normalize(n,AkVec3(cast<F32>(ox[face]),cast<F32>(oy[face]),cast<F32>(oz[face])));
                    let base: U32 = cast<U32>(len(&mesh.vertices));
                    for j in 0..4 {
                        let q: AkVec3 = quad[j];
                        let mut u: F32 = q.x; let mut t: F32 = q.y;
                        if face < 2 { u = q.z; }
                        if face == 2 || face == 3 { t = q.z; }
                        let inner: Bool = (face == 0 && x > 0) || (face == 1 && skip < v.nx) ||
                            (face == 2 && y > 0) || (face == 3 && y+1 < v.ny) ||
                            (face == 4 && z > 0) || (face == 5 && z+1 < v.nz);
                        if inner && v.kind == 3 {
                            u = u*v.extent.x*2.0; t = t*v.extent.y*2.0;
                            if face < 2 { u = q.z*v.extent.z*2.0; }
                            if face == 2 || face == 3 { t = q.z*v.extent.z*2.0; }
                        }
                        ak_mesh_vertex(&mut mesh,q,normal,u+0.5,t+0.5);
                    }
                    ak_mesh_triangle(&mut mesh,base,base+1,base+2);
                    ak_mesh_triangle(&mut mesh,base,base+2,base+3);
                }
            }
        }
        return move mesh;
    }

    fn ak_cut_take(m: &mut AkMesh) -> AkMesh { return move *m; }

    fn ak_cut_refresh(s: &mut AkScene, g: &mut AkGameState, i: USize, workers: &AkFrameWorkers) -> Unit {
        let v: &mut AkCutVolume = &mut s.physics.cuts[i];
        if !v.dirty { return; }
        ak_cut_boxes(v);
        let style: U32 = s.physics.colliders[v.collider].fracture.style;
        let d: &mut AkBreakView = &mut s.world.broken[i];
        d.revision = wrapping_add(d.revision,U64(1));
        if len(&d.parts) != v.nz { v.low = 0; v.high = v.nz; }
        resize(&mut d.parts,v.nz);
        let lo: USize = v.low;
        let hi: USize = v.high;
        if ak_jobs_parallel(workers,hi-lo,2) {
            let mut built: Buffer<AkMesh> = parallel_map(&workers.pool[0],lo,hi,2,ak_cut_slice,&*v,style);
            for k in lo..hi { d.parts[k] = ak_cut_take(&mut built[k-lo]); }
            ak_jobs_record(&mut g.jobs,workers,hi-lo,2);
            g.arsenal.fracture.jobs = wrapping_add(g.arsenal.fracture.jobs,cast<U64>(hi-lo));
        } else {
            for k in lo..hi { d.parts[k] = ak_cut_slice(k,&*v,style); }
        }
        let dst: &mut AkMesh = &mut d.mesh;
        resize(&mut dst.vertices,0); resize(&mut dst.indices,0);
        dst.bounds = AkAabb(AkVec3(-0.5,-1.0,-0.5),AkVec3(0.5,1.0,0.5));
        for k in 0..v.nz {
            let part: &AkMesh = &d.parts[k];
            let base: U32 = cast<U32>(len(&dst.vertices));
            for j in 0..len(&part.vertices) { push(&mut dst.vertices,part.vertices[j]); }
            for j in 0..len(&part.indices) { push(&mut dst.indices,part.indices[j]+base); }
        }
        v.low = v.nz; v.high = 0; v.dirty = false;
    }

    fn ak_cut_index(x: F32, h: F32, step: F32, count: USize) -> USize {
        return cast<USize>(floor(ak_math_clamp((x+h)/step,0.0,cast<F32>(count-1))));
    }

    fn ak_cut_address(v: &AkCutVolume, q: AkVec3) -> USize {
        return ak_cut_index(q.x,v.extent.x,v.step.x,v.nx)+v.nx*(ak_cut_index(q.y,v.extent.y,v.step.y,v.ny)+
            v.ny*ak_cut_index(q.z,v.extent.z,v.step.z,v.nz));
    }

    // Enthalpy above ambient in J/kg. The latent interval consumes heat without raising temperature.
    fn ak_cut_temp(c: AkPhysicsCollider, energy: F32) -> F32 {
        let p: AkBreakProfile = c.fracture;
        let ref: F32 = ak_heat_curve(c.barrier.preset,298.0);
        let trial: F32 = ak_pc_min(p.soften,298.0+energy/p.specific);
        let cp: F32 = p.specific*(ak_heat_curve(c.barrier.preset,(trial+298.0)*0.5)/ref);
        let sensible: F32 = (p.soften-298.0)*cp;
        if energy <= sensible { return 298.0+energy/cp; }
        return ak_pc_min(10000.0,p.soften+ak_pc_max(0.0,energy-sensible-p.latent)/cp);
    }

    fn ak_cut_heat(v: &mut AkCutVolume, k: USize, amount: F32) -> Unit {
        if amount <= 0.0 { return; }
        if len(&v.heat) == 0 { resize(&mut v.heat,v.nx*v.ny*v.nz); }
        if v.heat[k] == 0.0 { push(&mut v.active,k); }
        v.heat[k] = ak_pc_min(1.0e9,v.heat[k]+amount);
    }

    fn ak_cut_cool(v: &mut AkCutVolume, c: AkPhysicsCollider, seconds: F32) -> Unit {
        if len(&v.active) == 0 { return; }
        v.clock = v.clock+seconds;
        if v.clock < 0.05 { return; }
        let p: AkBreakProfile = c.fracture;
        let area: USize = v.nx*v.ny;
        let h: Array<F32,3> = array<Array<F32,3>>(v.step.x,v.step.y,v.step.z);
        let stride: Array<USize,3> = array<Array<USize,3>>(1,v.nx,area);
        let lengths: Array<USize,3> = array<Array<USize,3>>(v.nx,v.ny,v.nz);
        let alpha: F32 = p.conductivity/(c.material.density*p.specific);
        let mut rates: Array<F32,3> = zero<Array<F32,3>>();
        for j in 0..3 { rates[j] = ak_pc_min(0.15,alpha*v.clock/(h[j]*h[j])); }
        let count: USize = len(&v.active);
        // Conservative pair exchange. New sites join on the next conduction step.
        for i in 0..count {
            let k: USize = v.active[i];
            if (v.bits_[k%area] & ak_cut_bit(k/area)) == 0 { continue; }
            for j in 0..3 {
                let axis: USize = (k/stride[j])%lengths[j];
                for side in 0..2 {
                    let mut v2: USize = k;
                    if side == 0 {
                        if axis == 0 { continue; }
                        v2 = k-stride[j];
                    } else {
                        if axis+1 == lengths[j] { continue; }
                        v2 = k+stride[j];
                    }
                    if v.heat[k] <= v.heat[v2] || (v.bits_[v2%area] & ak_cut_bit(v2/area)) == 0 { continue; }
                    let diff: F32 = ak_cut_temp(c,v.heat[k])-ak_cut_temp(c,v.heat[v2]);
                    let delta: F32 = ak_pc_min((v.heat[k]-v.heat[v2])*0.25,p.specific*diff*rates[j]);
                    if delta < 0.01 { continue; }
                    v.heat[k] = v.heat[k]-delta;
                    ak_cut_heat(v,v2,delta);
                }
            }
        }
        let mut kept: USize = 0;
        v.peak = 298.0;
        let decay: F32 = 1.0/(1.0+v.clock*0.035);
        for i in 0..len(&v.active) {
            let k: USize = v.active[i];
            // Ejected mass leaves the thermal domain after its contact impulse.
            if (v.bits_[k%area] & ak_cut_bit(k/area)) == 0 { v.heat[k] = 0.0; continue; }
            v.heat[k] = v.heat[k]*decay;
            if v.heat[k] < 0.05 { v.heat[k] = 0.0; continue; }
            v.peak = ak_pc_max(v.peak,ak_cut_temp(c,v.heat[k]));
            v.active[kept] = k; kept = kept+1;
        }
        resize(&mut v.active,kept);
        v.clock = 0.0;
    }

    fn ak_cut_softness(w: &AkPhysicsWorld, c: AkPhysicsCollider, point: AkWorldPosition) -> F32 {
        if c.cut == 0 || c.fracture.cells == 0 { return 0.0; }
        let v: &AkCutVolume = &w.cuts[c.cut-1];
        if len(&v.heat) == 0 { return 0.0; }
        let b: AkPhysicsBody = w.bodies[c.body];
        let q: AkVec3 = ak_cut_inverse(b.rotation,ak_world_relative(point,b.position,1024.0));
        let t: F32 = ak_cut_temp(c,v.heat[ak_cut_address(v,q)]);
        return ak_math_saturate((t-298.0)/(c.fracture.soften-298.0));
    }

    record AkChip repr(C) {
        tips: Array<AkVec3,8>; site: AkVec3; sum: AkVec3; lo: AkVec3; hi: AkVec3; count: USize; cut: Bool;
    }
    fn ak_cut_grain(q: AkVec3, p: AkBreakProfile) -> AkVec3 {
        if p.grain == 0 { return AkVec3(q.x/p.stretch,q.y,q.z); }
        if p.grain == 1 { return AkVec3(q.x,q.y/p.stretch,q.z); }
        return AkVec3(q.x,q.y,q.z/p.stretch);
    }

    fn ak_chip_add(chip: &mut AkChip, point: AkVec3) -> Unit {
        // Retain diagonal support points of the actual Voronoi cluster for the close-up hull.
        for j in 0..8 {
            let sign: AkVec3 = AkVec3(cast<F32>(j%2)*2.0-1.0,cast<F32>((j/2)%2)*2.0-1.0,cast<F32>(j/4)*2.0-1.0);
            if chip.count == 0 || ak_geo_dot(sign,ak_geo_subtract(point,chip.tips[j])) > 0.0 { chip.tips[j] = point; }
        }
        if chip.count == 0 { chip.lo = point; chip.hi = point; }
        chip.lo = ak_geo_min(chip.lo,point); chip.hi = ak_geo_max(chip.hi,point);
        chip.sum = ak_geo_add(chip.sum,point); chip.count = chip.count+1;
    }

    fn ak_cut_chip(pieces: &mut Buffer<AkPiece>, stats: &mut AkCutStats, b: AkPhysicsBody, c: AkPhysicsCollider,
        chip: AkChip, step: AkVec3, seed: U32, color: AkVec3, axis: AkVec3, energy: F32, physical: Bool) -> Unit {
        if chip.count == 0 { return; }
        if len(&*pieces) >= 1536 { stats.overflow = wrapping_add(stats.overflow,U64(1)); return; }
        let p: AkBreakProfile = c.fracture;
        let mass: F32 = cast<F32>(chip.count)*step.x*step.y*step.z*c.material.density;
        let speed: F32 = ak_pc_min(30.0,sqrt(ak_pc_max(0.0,energy)*2.0/ak_pc_max(mass,0.00001)));
        let mut item: AkPiece = zero<AkPiece>();
        let center: AkVec3 = ak_geo_scale(chip.sum,1.0/cast<F32>(chip.count));
        item.source = b.entity; item.origin = ak_world_add_offset(b.position,ak_geo_rotate(b.rotation,center),1024.0);
        item.half = ak_geo_scale(ak_geo_add(ak_geo_subtract(chip.hi,chip.lo),step),0.47);
        let rnd: AkVec3 = AkVec3(ak_cut_random(seed)-0.5,ak_cut_random(seed ^ 93)-0.24,ak_cut_random(seed ^ 32)-0.5);
        item.velocity = ak_geo_add(b.velocity,ak_geo_scale(ak_geo_normalize(ak_geo_add(axis,ak_geo_scale(rnd,0.64)),axis),speed));
        item.rotation = b.rotation; item.spin = ak_geo_scale(rnd,ak_pc_min(22.0,1.0+speed*4.0));
        item.color = ak_geo_scale(color,0.55+ak_cut_random(seed ^ 12)*0.55); item.style = p.style;
        item.bounce = c.material.restitution; item.friction = c.material.friction;
        item.life = p.life*(0.6+ak_cut_random(seed ^ 123)*0.4);
        if physical && stats.physical < 96 {
            item.flags = 1; stats.physical = stats.physical+1;
            for j in 0..8 {
                let sign: AkVec3 = AkVec3(cast<F32>(j%2)*2.0-1.0,cast<F32>((j/2)%2)*2.0-1.0,cast<F32>(j/4)*2.0-1.0);
                let corner: AkVec3 = AkVec3(sign.x*step.x*0.44,sign.y*step.y*0.44,sign.z*step.z*0.44);
                let support: AkVec3 = ak_geo_add(ak_geo_subtract(chip.tips[j],center),corner);
                let box_: AkVec3 = AkVec3(sign.x*item.half.x,sign.y*item.half.y,sign.z*item.half.z);
                item.tips[j] = ak_geo_add(ak_geo_scale(support,0.76),ak_geo_scale(box_,0.24));
            }
        } else {
            item.life = ak_pc_min(item.life,1.35);
            if physical { stats.fallback = wrapping_add(stats.fallback,U64(1)); }
        }
        push(pieces,item);
        stats.shed = wrapping_add(stats.shed,U64(1));
    }

    fn ak_cut_edge(v: &mut AkCutVolume, k: USize) -> Unit {
        if v.kind != 3 { return; }
        let x: USize = k%v.nx;
        let y: USize = k/v.nx;
        let mut x0: USize = x;
        let mut y0: USize = y;
        if x > 0 { x0 = x-1; }
        if y > 0 { y0 = y-1; }
        for j in y0..y+2 {
            if j >= v.ny { break; }
            for i in x0..x+2 {
                if i >= v.nx { break; }
                v.flat[i+j*v.nx] = 0;
            }
        }
    }

    fn ak_cut_mark(v: &mut AkCutVolume, k: USize, z: USize) -> Unit {
        if v.kind == 3 && v.bits_[k] == (U32(4294967295) >> cast<U32>(32-v.nz)) { ak_cut_edge(v,k); }
        v.bits_[k] = v.bits_[k] ^ ak_cut_bit(z);
        v.remaining = v.remaining-1;
        v.dirty = true;
        if z <= v.low { v.low = 0; if z > 0 { v.low = z-1; } }
        if z+2 > v.high { v.high = z+2; if v.high > v.nz { v.high = v.nz; } }
    }

    fn ak_cut_color(surface: AkSurfaceEdit, style: U32) -> AkVec3 {
        let mut color: AkVec3 = AkVec3(0.58,0.55,0.52);
        if style == 2 { color = AkVec3(0.62,0.36,0.16); }
        if style == 3 { color = AkVec3(0.68,0.72,0.78); }
        if style == 4 || style == 9 { color = AkVec3(0.49,0.83,0.93); }
        if surface.enabled { color = ak_geo_scale(ak_geo_add(surface.color,color),0.5); }
        return color;
    }

    // Voronoi ownership is evaluated in the material frame. A common core keeps through holes open.
    fn ak_grain_impact(pool: &mut AkGrainPool, w: &AkPhysicsWorld, c: AkPhysicsCollider, hit: AkStrike,
        color: AkVec3, seed: U32, radius: F32, speed: F32) -> Unit {
        let mut burst: AkGrainBurst = zero<AkGrainBurst>();
        burst.normal = ak_geo_normalize(hit.normal,AkVec3(0.0,1.0,0.0));
        burst.origin = ak_world_add_offset(hit.point,ak_geo_scale(burst.normal,0.012),1024.0);
        burst.color = color; burst.style = c.fracture.style; burst.gravity = w.config.gravity;
        burst.radius = ak_pc_max(0.025,ak_pc_min(radius,0.48));
        burst.speed = speed;
        burst.friction = ak_math_saturate(c.material.friction);
        burst.bounce = ak_math_saturate(c.material.restitution);
        burst.source = w.bodies[c.body].entity.index;
        ak_rubble_source(&mut pool.rubble,burst.source);
        if !pool.rubble.enabled {
            let mut sample: AkPiece = zero<AkPiece>();
            sample.origin = burst.origin; sample.source = w.bodies[c.body].entity;
            let down: AkVec3 = ak_geo_scale(ak_geo_normalize(burst.gravity,AkVec3(0.0,-1.0,0.0)),32.0);
            let floor_hit: AkPhysicsShapeHit = ak_piece_sweep(w,sample,down,0.001);
            if floor_hit.hit {
                burst.plane = floor_hit.normal;
                burst.clearance = -ak_geo_dot(down,burst.plane)*floor_hit.time;
            }
        }
        pool.serial = wrapping_add(pool.serial,U32(1));
        if pool.serial == 0 { pool.serial = 1; }
        burst.stamp = pool.serial; burst.seed = seed ^ wrapping_mul(pool.serial,U32(2654435761));
        let mut oldest: USize = 0;
        for i in 0..len(&pool.events) {
            if pool.events[i].stamp == 0 { pool.events[i] = burst; return; }
            if pool.events[i].age > pool.events[oldest].age { oldest = i; }
        }
        if len(&pool.events) < 64 { push(&mut pool.events,burst); }
        else {
            if pool.events[oldest].age == 0.0 { oldest = cast<USize>((pool.serial-1)%64); }
            pool.events[oldest] = burst; pool.replaced = wrapping_add(pool.replaced,U32(1));
        }
    }

    fn ak_cut_strike(s: &mut AkScene, g: &mut AkGameState, hit: AkStrike) -> Unit {
        let mut event: AkGrainBurst = zero<AkGrainBurst>();
        ak_cut_modify(s,g,hit,&mut event);
        ak_cut_burst(s,hit,event);
    }

    fn ak_cut_burst(s: &mut AkScene, hit: AkStrike, event: AkGrainBurst) -> Unit {
        if event.radius > 0.0 {
            let c: AkPhysicsCollider = s.physics.colliders[hit.collider];
            let mut jet: AkStrike = hit;
            jet.point = event.origin; jet.normal = event.normal;
            ak_grain_impact(&mut s.world.grains,&s.physics,c,jet,event.color,event.seed,event.radius,event.speed);
        }
    }

    record AkCutPlan repr(C) {
        hit: AkStrike; handle: USize; seed: U32; local: AkVec3; axis: AkVec3; radius: F32; budget: F32;
    }
    fn ak_cut_stage(s: &mut AkScene, g: &mut AkGameState, hit: AkStrike, plan: &mut AkCutPlan) -> Bool {
        if hit.collider >= len(&s.physics.colliders) { return false; }
        let c: AkPhysicsCollider = s.physics.colliders[hit.collider];
        let p: AkBreakProfile = c.fracture;
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        if p.cells == 0 || !ak_physics_fracturable(b) || hit.joules <= 0.0 || !is_finite(hit.joules) || !ak_physics_enabled(b) { return false; }
        let stats: &mut AkCutStats = &mut g.arsenal.fracture;
        let handle: USize = ak_cut_attach(s,hit.collider);
        if handle == 0 { stats.overflow = wrapping_add(stats.overflow,U64(1)); return false; }
        let v: &mut AkCutVolume = &mut s.physics.cuts[handle-1];
        if v.remaining == 0 { return false; }
        let local: AkVec3 = ak_cut_inverse(b.rotation,ak_world_relative(hit.point,b.position,1024.0));
        let axis: AkVec3 = ak_geo_normalize(ak_cut_inverse(b.rotation,hit.direction),AkVec3(0.0,0.0,1.0));
        let seed: U32 = p.seed ^ wrapping_mul(wrapping_add(v.strikes,U32(1)),U32(599));
        *plan = AkCutPlan(hit,handle,seed,local,axis,0.0,0.0);
        return true;
    }

    fn ak_cut_prepare(s: &mut AkScene, g: &mut AkGameState, hit: AkStrike, plan: &mut AkCutPlan) -> Bool {
        if !ak_cut_stage(s,g,hit,plan) { return false; }
        let c: AkPhysicsCollider = s.physics.colliders[hit.collider];
        let p: AkBreakProfile = c.fracture;
        let stats: &mut AkCutStats = &mut g.arsenal.fracture;
        let v: &mut AkCutVolume = &mut s.physics.cuts[plan.handle-1];
        let local: AkVec3 = plan.local;
        let volume: F32 = v.step.x*v.step.y*v.step.z;
        let deposited: F32 = hit.joules*p.heat;
        let address: USize = ak_cut_address(&*v,local);
        ak_cut_heat(v,address,deposited/ak_pc_max(0.000001,volume*c.material.density));
        let mut temp: F32 = 298.0;
        if len(&v.heat) != 0 { temp = ak_cut_temp(c,v.heat[address]); }
        v.peak = ak_pc_max(v.peak,temp); stats.peak = ak_pc_max(stats.peak,temp);
        stats.heat = stats.heat+cast<F64>(deposited);
        stats.hits = wrapping_add(stats.hits,U64(1));
        v.strikes = wrapping_add(v.strikes,U32(1));
        let soften: F32 = ak_math_saturate((temp-298.0)/(p.soften-298.0));
        let budget: F32 = (hit.joules-deposited)-p.threshold*(1.0-0.8*soften);
        let pierce: Bool = hit.code == 2;
        if budget <= 0.0 && !pierce { return false; }
        let cell: F32 = ak_pc_max(v.step.x,ak_pc_max(v.step.y,v.step.z));
        let work: F32 = ak_pc_max(0.0,budget)*0.9;
        let size: F32 = sqrt(work/(3141.59265*p.toughness*(1.0-0.8*soften)));
        let r: F32 = ak_pc_max(cell*0.88,ak_pc_min(size,p.radius));
        plan.radius = r; plan.budget = budget;
        return true;
    }

    fn ak_cut_modify(s: &mut AkScene, g: &mut AkGameState, hit: AkStrike, event: &mut AkGrainBurst) -> Unit {
        let mut plan: AkCutPlan = zero<AkCutPlan>();
        if !ak_cut_prepare(s,g,hit,&mut plan) { return; }
        let mut chips: Array<AkChip,16> = zero<Array<AkChip,16>>();
        let mut eject_depth: F32 = 0.0;
        let removed: USize = ak_cut_scalar(s,plan,&mut chips,&mut eject_depth);
        ak_cut_emit(s,g,plan,event,chips,removed,eject_depth);
    }

    fn ak_cut_scalar(s: &mut AkScene, plan: AkCutPlan, chips: &mut Array<AkChip,16>, eject_depth: &mut F32) -> USize {
        let hit: AkStrike = plan.hit;
        let c: AkPhysicsCollider = s.physics.colliders[hit.collider];
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        let p: AkBreakProfile = c.fracture;
        let v: &mut AkCutVolume = &mut s.physics.cuts[plan.handle-1];
        let local: AkVec3 = plan.local; let axis: AkVec3 = plan.axis;
        let r: F32 = plan.radius; let seed: U32 = plan.seed;
        let cell: F32 = ak_pc_max(v.step.x,ak_pc_max(v.step.y,v.step.z));
        let pierce: Bool = hit.code == 2; let dent: Bool = p.style == 3 && !pierce;
        for i in 0..16 {
            let key: U32 = seed ^ (cast<U32>(i)*811);
            let sample: AkVec3 = AkVec3(ak_cut_random(key)-0.5,ak_cut_random(key ^ 159)-0.5,ak_cut_random(key ^ 431)-0.5);
            chips[i].site = ak_geo_scale(sample,r*2.25);
            chips[i].cut = ak_geo_length_squared(chips[i].site) < r*r;
        }
        chips[0].site = zero<AkVec3>(); chips[0].cut = true;
        let mut length: F32 = r*0.24;
        if pierce { length = 2.1*ak_geo_length(v.extent); }
        let reach: F32 = r*p.stretch*1.42;
        let end: AkVec3 = ak_geo_add(local,ak_geo_scale(axis,length));
        let spread: AkVec3 = AkVec3(reach,reach,reach);
        let lo: AkVec3 = ak_geo_subtract(ak_geo_min(local,end),spread);
        let hi: AkVec3 = ak_geo_add(ak_geo_max(local,end),spread);
        let x0: USize = ak_cut_index(lo.x,v.extent.x,v.step.x,v.nx);
        let y0: USize = ak_cut_index(lo.y,v.extent.y,v.step.y,v.ny);
        let z0: USize = ak_cut_index(lo.z,v.extent.z,v.step.z,v.nz);
        let x1: USize = ak_cut_index(hi.x,v.extent.x,v.step.x,v.nx)+1;
        let y1: USize = ak_cut_index(hi.y,v.extent.y,v.step.y,v.ny)+1;
        let z1: USize = ak_cut_index(hi.z,v.extent.z,v.step.z,v.nz)+1;
        let before: USize = v.remaining;
        for y in y0..y1 {
            for x in x0..x1 {
                let k: USize = x+y*v.nx;
                if v.bits_[k] == 0 { continue; }
                for z in z0..z1 {
                    if (v.bits_[k] & ak_cut_bit(z)) == 0 { continue; }
                    let q: AkVec3 = ak_cut_point(&*v,x,y,z);
                    let diff: AkVec3 = ak_geo_subtract(q,local);
                    let along: F32 = ak_math_clamp(ak_geo_dot(diff,axis),0.0,length);
                    let rel: AkVec3 = ak_geo_subtract(diff,ak_geo_scale(axis,along));
                    let mut scaled: AkVec3 = ak_cut_grain(rel,p);
                    if p.style == 7 {
                        // Laminate delamination spreads in the plane of a ply.
                        if p.grain == 0 { scaled = AkVec3(rel.x*p.stretch,rel.y,rel.z); }
                        if p.grain == 1 { scaled = AkVec3(rel.x,rel.y*p.stretch,rel.z); }
                        if p.grain == 2 { scaled = AkVec3(rel.x,rel.y,rel.z*p.stretch); }
                    }
                    let d2: F32 = ak_geo_length_squared(scaled)/(r*r);
                    let core: Bool = ak_geo_length_squared(rel) <= cell*cell*0.77;
                    if d2 > 1.96 && !core { continue; }
                    if dent {
                        let depth: F32 = ak_pc_max(0.0,-ak_geo_dot(diff,ak_cut_inverse(b.rotation,hit.normal)));
                        let thickness: F32 = abs(axis.x)*v.extent.x+abs(axis.y)*v.extent.y+abs(axis.z)*v.extent.z;
                        let thin: F32 = abs(axis.x)*v.step.x+abs(axis.y)*v.step.y+abs(axis.z)*v.step.z;
                        // Keep the back skin intact until the energy solver actually reports penetration.
                        if ak_geo_dot(q,axis) > thickness-thin || d2 >= 1.0 || depth > ak_pc_min(thickness*0.8,ak_pc_max(thin*0.60,r*0.58*(1.0-d2))) { continue; }
                    }
                    let mut nearest: F32 = 1.0e20;
                    let mut site: USize = 0;
                    for i in 0..16 {
                        let dist: F32 = ak_geo_length_squared(ak_geo_subtract(scaled,chips[i].site));
                        if dist < nearest { site = i; nearest = dist; }
                    }
                    if !core {
                        if p.style == 4 {
                            let ray: AkVec3 = ak_geo_normalize(scaled,axis);
                            let shard: F32 = abs(ak_geo_dot(ray,ak_geo_normalize(chips[site].site,axis)));
                            if d2 > 0.57+shard*shard*shard*1.35 { continue; }
                        } else if p.style == 3 || p.style == 8 || p.style == 5 { if d2 > 1.0 { continue; } }
                        else if p.style == 6 {
                            if d2 > 0.28+ak_cut_random(seed ^ cast<U32>(k+z*1024)) { continue; }
                        } else if (!chips[site].cut && d2 > 0.42) || d2 > 1.52 { continue; }
                    }
                    if p.style != 9 {
                        *eject_depth = ak_pc_max(*eject_depth,ak_geo_dot(diff,axis));
                        ak_cut_mark(v,k,z);
                        if !dent { ak_chip_add(&mut chips[site],q); }
                    } else if d2 < 0.4 && chips[site].count < 2 { ak_chip_add(&mut chips[site],q); }
                }
            }
        }
        return before-v.remaining;
    }

    fn ak_cut_emit(s: &mut AkScene, g: &mut AkGameState, plan: AkCutPlan, event: &mut AkGrainBurst,
        clusters: Array<AkChip,16>, removed: USize, eject_depth: F32) -> Unit {
        let mut chips: Array<AkChip,16> = clusters;
        let hit: AkStrike = plan.hit;
        let c: AkPhysicsCollider = s.physics.colliders[hit.collider];
        let p: AkBreakProfile = c.fracture;
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        let stats: &mut AkCutStats = &mut g.arsenal.fracture;
        let v: &AkCutVolume = &s.physics.cuts[plan.handle-1];
        let local: AkVec3 = plan.local; let axis: AkVec3 = plan.axis;
        let budget: F32 = plan.budget; let r: F32 = plan.radius; let seed: U32 = plan.seed;
        let volume: F32 = v.step.x*v.step.y*v.step.z;
        let pierce: Bool = hit.code == 2; let dent: Bool = p.style == 3 && !pierce;
        stats.removed = wrapping_add(stats.removed,cast<U64>(removed));
        if dent && removed != 0 { stats.dents = wrapping_add(stats.dents,U64(1)); }
        let color: AkVec3 = ak_cut_color(s.world.entities[cast<USize>(b.entity.index)-1].surface,p.style);
        let grains: Bool = s.world.grains.gpu && removed != 0;
        // Measure along the actual shot from the entry point in local space.
        // A shallow crater throws back spall. A perforation has an exit jet.
        let ray: AkVec3 = ak_geo_rotate(b.rotation,axis);
        let shell: F32 = 0.5*(abs(axis.x)*v.step.x+abs(axis.y)*v.step.y+abs(axis.z)*v.step.z);
        let exit: AkVec3 = ak_geo_add(local,ak_geo_scale(axis,eject_depth+1.12*shell));
        let through: Bool = hit.code != 3 && (pierce || abs(exit.x) >= v.extent.x ||
            abs(exit.y) >= v.extent.y || abs(exit.z) >= v.extent.z);
        let spall: AkVec3 = ak_geo_normalize(ak_geo_add(hit.normal,ak_geo_scale(ray,0.32)),hit.normal);
        let kinetic: F32 = ak_pc_max(0.0,budget)*0.10;
        let mass: F32 = ak_pc_max(0.0001,volume*cast<F32>(removed)*c.material.density);
        if grains {
            event.color = color; event.seed = seed; event.radius = r;
            event.speed = ak_pc_min(21.0,sqrt(2.0*kinetic*0.12/(mass*0.035)));
            event.origin = hit.point; event.normal = spall;
            if through {
                event.origin = ak_world_add_offset(hit.point,ak_geo_scale(ray,eject_depth+shell),1024.0);
                event.normal = ray;
            }
        }
        if dent { return; }
        // Spend collision budget on the largest detached regions first.
        let mut used: U32 = 0;
        for i in 0..16 {
            if grains && used >= p.budget { break; }
            let mut largest: USize = i;
            for j in i+1..16 { if chips[j].count > chips[largest].count { largest = j; } }
            if chips[largest].count == 0 { break; }
            if largest != i {
                let tmp: AkChip = chips[i]; chips[i] = chips[largest]; chips[largest] = tmp;
            }
            let center: AkVec3 = ak_geo_scale(chips[i].sum,1.0/cast<F32>(chips[i].count));
            let along: F32 = ak_geo_dot(ak_geo_subtract(center,local),axis);
            let forward: Bool = through && (i == 0 || along >= eject_depth*0.21 || i%4 != 3);
            let mut launch: AkVec3 = spall;
            if forward { launch = ray; }
            let mut fraction: F32 = cast<F32>(chips[i].count)/ak_pc_max(1.0,cast<F32>(removed));
            if p.style == 9 { fraction = cast<F32>(chips[i].count)/32.0; }
            let slot: USize = len(&s.world.pieces);
            let mut share: F32 = kinetic*fraction;
            if grains { share = share*0.88; }
            ak_cut_chip(&mut s.world.pieces,stats,b,c,chips[i],v.step,seed ^ cast<U32>(i),color,launch,share,used < p.budget);
            if slot < len(&s.world.pieces) {
                let item: &mut AkPiece = &mut s.world.pieces[slot];
                let gap: F32 = 0.9*ak_pc_min(item.half.x,ak_pc_min(item.half.y,item.half.z));
                let mut offset: F32 = -ak_pc_max(0.0,along+gap);
                if forward { offset = ak_pc_max(0.0,eject_depth+shell+gap-along); }
                item.origin = ak_world_add_offset(item.origin,ak_geo_scale(ray,offset),1024.0);
            }
            used = used+1;
        }
    }

    fn ak_cut_popcount(mask: U32) -> USize {
        let mut v: U32 = mask-((mask >> 1) & U32(1431655765));
        v = (v & U32(858993459))+((v >> 2) & U32(858993459));
        v = (v+(v >> 4)) & U32(252645135);
        return cast<USize>(wrapping_mul(v,U32(16843009)) >> 24);
    }

    // Visit entire contiguous Z runs. A gap in a column must not join its two sides.
    fn ak_cut_enter(w: &mut AkCutSearch, column: USize, contact: U32, full: U32) -> USize {
        let mut open: U32 = w.free_[column];
        let mut count: USize = 0;
        while (open & contact) != 0 {
            let mut run: U32 = open;
            if open != full {
                let overlap: U32 = open & contact;
                let bit: U32 = overlap & ~(overlap-U32(1));
                let lower: U32 = bit-U32(1);
                let mut holes: U32 = lower & ~open;
                holes = holes | (holes >> 1); holes = holes | (holes >> 2);
                holes = holes | (holes >> 4); holes = holes | (holes >> 8); holes = holes | (holes >> 16);
                run = (lower & ~holes) | ((wrapping_add(open,bit) ^ open) & open);
            }
            push(&mut w.runs,AkCutRun(column,run));
            open = open ^ run;
            count = count+ak_cut_popcount(run);
        }
        w.free_[column] = open;
        return count;
    }

    // Face connectivity only. Reuse the scratch buffers across all changed colliders this tick.
    fn ak_cut_regions(v: &AkCutVolume, w: &mut AkCutSearch) -> Unit {
        let n: USize = len(&v.bits_);
        resize(&mut w.runs,0); resize(&mut w.regions,0);
        if v.remaining == 0 || n == 0 { return; }
        resize(&mut w.free_,n);
        for k in 0..n { w.free_[k] = v.bits_[k]; }
        let full: U32 = U32(4294967295) >> cast<U32>(32-v.nz);
        for k in 0..n {
            while w.free_[k] != 0 {
                let start: USize = len(&w.runs);
                let seed: U32 = w.free_[k];
                let mut size: USize = ak_cut_enter(w,k,seed & ~(seed-U32(1)),full);
                let mut read: USize = start;
                while read < len(&w.runs) {
                    let r: AkCutRun = w.runs[read];
                    let j: USize = r.column;
                    let x: USize = j%v.nx;
                    if x > 0 && (w.free_[j-1] & r.mask) != 0 { size = size+ak_cut_enter(w,j-1,r.mask,full); }
                    if x+1 < v.nx && (w.free_[j+1] & r.mask) != 0 { size = size+ak_cut_enter(w,j+1,r.mask,full); }
                    if j >= v.nx && (w.free_[j-v.nx] & r.mask) != 0 { size = size+ak_cut_enter(w,j-v.nx,r.mask,full); }
                    if j+v.nx < n && (w.free_[j+v.nx] & r.mask) != 0 { size = size+ak_cut_enter(w,j+v.nx,r.mask,full); }
                    read = read+1;
                }
                push(&mut w.regions,AkCutRegion(start,read,size));
                if size == v.remaining { return; }
            }
        }
    }

    fn ak_cut_split(s: &mut AkScene, g: &mut AkGameState, index: USize) -> Unit {
        let v: &mut AkCutVolume = &mut s.physics.cuts[index];
        if v.remaining < 2 { return; }
        let w: &mut AkCutSearch = &mut g.arsenal.search;
        ak_cut_regions(&*v,w);
        let n: USize = len(&w.regions);
        if n <= 1 { return; }
        let c: AkPhysicsCollider = s.physics.colliders[v.collider];
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        let color: AkVec3 = ak_cut_color(s.world.entities[cast<USize>(b.entity.index)-1].surface,c.fracture.style);
        let axis: AkVec3 = ak_geo_normalize(s.physics.config.gravity,AkVec3(0.0,-1.0,0.0));
        let before: USize = v.remaining;
        // The largest component keeps the original entity. Limit expensive hulls even for a checkerboard.
        for i in 0..n {
            if i <= 32 {
                let mut best: USize = i;
                for j in i+1..n { if w.regions[j].size > w.regions[best].size { best = j; } }
                let tmp: AkCutRegion = w.regions[i]; w.regions[i] = w.regions[best]; w.regions[best] = tmp;
            }
            if i == 0 { continue; }
            let region: AkCutRegion = w.regions[i];
            let mut chip: AkChip = zero<AkChip>();
            for j in region.first..region.last {
                let r: AkCutRun = w.runs[j];
                let k: USize = r.column;
                for z in 0..v.nz {
                    if (r.mask & ak_cut_bit(z)) == 0 { continue; }
                    ak_cut_mark(v,k,z);
                    if i <= 32 { ak_chip_add(&mut chip,ak_cut_point(&*v,k%v.nx,k/v.nx,z)); }
                }
            }
            if i <= 32 {
                let seed: U32 = c.fracture.seed ^ v.strikes ^ cast<U32>(region.first);
                let mass: F32 = cast<F32>(chip.count)*v.step.x*v.step.y*v.step.z*c.material.density;
                ak_cut_chip(&mut s.world.pieces,&mut g.arsenal.fracture,b,c,chip,v.step,seed,color,axis,
                    0.02*mass,i <= cast<USize>(c.fracture.budget));
            }
        }
        let removed: U64 = cast<U64>(before-v.remaining);
        g.arsenal.fracture.removed = wrapping_add(g.arsenal.fracture.removed,removed);
        g.arsenal.impacts.detached = wrapping_add(g.arsenal.impacts.detached,removed);
        g.arsenal.impacts.separated = wrapping_add(g.arsenal.impacts.separated,cast<U64>(n-1));
        if n > 33 { g.arsenal.fracture.fallback = wrapping_add(g.arsenal.fracture.fallback,cast<U64>(n-33)); }
    }

    fn ak_cut_queue(g: &mut AkArsenal, strike: AkStrike) -> Unit {
        if len(&g.strikes) < 4096 { push(&mut g.strikes,strike); }
        else { g.fracture.overflow = wrapping_add(g.fracture.overflow,U64(1)); }
    }

    fn ak_cut_flush(s: &mut AkScene, g: &mut AkGameState, workers: &AkFrameWorkers) -> Unit {
        if s.world.grains.compute_cuts { return; }
        // One shared budget per fixed tick, including contacts and script phases. Keep excess work FIFO.
        let count: USize = len(&g.arsenal.strikes);
        if count == 0 || g.arsenal.processed >= 32 { return; }
        let mut take: USize = 32-g.arsenal.processed;
        if take > count { take = count; }
        g.arsenal.processed = g.arsenal.processed+take;
        for i in 0..take {
            let event: AkStrike = g.arsenal.strikes[i];
            ak_cut_strike(s,g,event);
        }
        for i in take..count { g.arsenal.strikes[i-take] = g.arsenal.strikes[i]; }
        resize(&mut g.arsenal.strikes,count-take);
        for i in 0..len(&s.physics.cuts) {
            if s.physics.cuts[i].dirty {
                ak_cut_split(s,g,i);
                ak_cut_refresh(s,g,i,workers);
                g.arsenal.impacts.refreshed = wrapping_add(g.arsenal.impacts.refreshed,U64(1));
                g.changed = true;
            }
        }
    }

    // Query the existing sorted broad phase. Chips never insert chip-chip pairs into the solver.
    fn ak_piece_sweep(w: &AkPhysicsWorld, p: AkPiece, travel: AkVec3, radius: F32) -> AkPhysicsShapeHit {
        let mut best: AkPhysicsShapeHit = zero<AkPhysicsShapeHit>();
        best.time = 1.0;
        let r: AkVec3 = AkVec3(radius,radius,radius);
        let lo: AkWorldPosition = ak_world_add_offset(p.origin,ak_geo_subtract(ak_geo_min(zero<AkVec3>(),travel),r),1024.0);
        let hi: AkWorldPosition = ak_world_add_offset(p.origin,ak_geo_add(ak_geo_max(zero<AkVec3>(),travel),r),1024.0);
        for j in 0..len(&w.proxies) {
            let box_: AkPhysicsProxy = w.proxies[j];
            if ak_physics_axis_before(hi.cell.x,hi.x,box_.low.cell.x,box_.low.x) { break; }
            if ak_physics_axis_before(box_.high.cell.x,box_.high.x,lo.cell.x,lo.x) ||
                ak_physics_axis_before(hi.cell.y,hi.y,box_.low.cell.y,box_.low.y) ||
                ak_physics_axis_before(box_.high.cell.y,box_.high.y,lo.cell.y,lo.y) ||
                ak_physics_axis_before(hi.cell.z,hi.z,box_.low.cell.z,box_.low.z) ||
                ak_physics_axis_before(box_.high.cell.z,box_.high.z,lo.cell.z,lo.z) { continue; }
            let c: AkPhysicsCollider = w.colliders[box_.collider];
            let b: AkPhysicsBody = w.bodies[c.body];
            if !ak_physics_enabled(b) || (c.flags & U32(7)) != 1 || (p.age < 0.05 && p.source.index == b.entity.index) { continue; }
            let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
            let h: AkPhysicsShapeHit = ak_physics_cast_body(w,b,c,p.origin,zero<AkVec3>(),travel,radius,best.time,&mut shape);
            if h.hit && ak_geo_dot(travel,h.normal) < 0.0 { best = h; }
        }
        return best;
    }

    fn ak_piece_job(i: USize, items: &Buffer<AkPiece>, w: &AkPhysicsWorld, dt: F32) -> AkPiece guarantees(ThreadSafe) {
        let mut p: AkPiece = items[i];
        p.age = p.age+dt;
        if p.age >= p.life || p.flags == 2 { return p; }
        p.velocity = ak_geo_add(p.velocity,ak_geo_scale(w.config.gravity,dt));
        let mut travel: AkVec3 = ak_geo_scale(p.velocity,dt);
        if p.flags == 1 {
            let radius: F32 = ak_pc_min(p.half.x,ak_pc_min(p.half.y,p.half.z))*0.72;
            let hit: AkPhysicsShapeHit = ak_piece_sweep(w,p,travel,radius);
            if hit.hit {
                let normal: AkVec3 = ak_geo_scale(hit.normal,ak_geo_dot(p.velocity,hit.normal));
                let friction: F32 = ak_math_saturate(1.0-0.55*p.friction);
                travel = ak_geo_add(ak_geo_scale(travel,hit.time),ak_geo_scale(hit.normal,0.0005));
                p.velocity = ak_geo_subtract(ak_geo_scale(ak_geo_subtract(p.velocity,normal),friction),ak_geo_scale(normal,p.bounce));
                p.spin = ak_geo_scale(p.spin,friction);
                if ak_geo_length_squared(p.velocity) < 0.0225 && ak_geo_dot(hit.normal,w.config.gravity) < 0.0 { p.flags = 2; }
            }
        }
        p.origin = ak_world_add_offset(p.origin,travel,1024.0);
        let rate: F32 = ak_geo_length(p.spin);
        if rate > 0.0001 { p.rotation = ak_geo_quat_normalize(ak_geo_quat_multiply(ak_geo_axis_angle(ak_geo_scale(p.spin,1.0/rate),rate*dt),p.rotation)); }
        return p;
    }

    // Gravity may point in any direction. Use the same swept radius as integration and
    // restart only an affordable subset of sleeping contacts each fixed tick.
    fn ak_cut_support(s: &mut AkScene, g: &mut AkGameState) -> Unit {
        if g.arsenal.fracture.sleeping == 0 || ak_geo_length_squared(s.physics.config.gravity) < 0.000001 { return; }
        let down: AkVec3 = ak_geo_normalize(s.physics.config.gravity,zero<AkVec3>());
        let probe: AkVec3 = ak_geo_scale(down,0.038);
        let mut i: USize = cast<USize>(g.ticks%20);
        while i < len(&s.world.pieces) && g.arsenal.fracture.physical < 96 {
            let p: AkPiece = s.world.pieces[i];
            if p.flags == 2 {
                let r: F32 = ak_pc_min(p.half.x,ak_pc_min(p.half.y,p.half.z))*0.72;
                let hit: AkPhysicsShapeHit = ak_piece_sweep(&s.physics,p,probe,r);
                if !hit.hit {
                    s.world.pieces[i].flags = 1;
                    s.world.pieces[i].velocity = ak_geo_scale(down,0.12);
                    g.arsenal.fracture.physical = g.arsenal.fracture.physical+1;
                    if g.arsenal.fracture.sleeping > 0 { g.arsenal.fracture.sleeping = g.arsenal.fracture.sleeping-1; }
                    g.arsenal.impacts.reawakened = wrapping_add(g.arsenal.impacts.reawakened,U64(1));
                }
            }
            i = i+20;
        }
    }

    // Splinters share the fracture pool, lifetime management and parallel update.
    fn ak_timber_chips(world: &mut AkWorld) -> Unit {
        let wood: AkSolidProfile = ak_solid_profile(2);
        for j in 0..len(&world.foliage.grid.cuts) {
            if len(&world.pieces) >= 1536 { break; }
            let s: &AkLivingStem = &world.foliage.grid.plants[world.foliage.grid.cuts[j]];
            let scar: AkStemScar = world.foliage.scars[s.scar-1];
            let h: F32 = ak_stump_height(s);
            let scale: F32 = ak_math_clamp(s.width,0.038,0.37);
            let base: U32 = cast<U32>(ak_stem_hash(scar.key,4294967295));
            let amount: USize = 5+cast<USize>(floor(scale*24.0));
            for i in 0..amount {
                if len(&world.pieces) >= 1536 { break; }
                let seed: U32 = wrapping_add(base,wrapping_mul(cast<U32>(i),U32(0x9e3779b9)));
                let phi: F32 = ak_cut_random(seed)*6.28318531;
                let ray: AkVec3 = AkVec3(cos(phi),0.0,sin(phi));
                let mut chip: AkPiece = zero<AkPiece>();
                chip.source = AkEntityId(scar.key.owner,scar.key.generation);
                chip.origin = ak_world_add_offset(s.rest.position,ak_geo_add(ak_geo_scale(ray,s.width*0.86),AkVec3(0.0,h,0.0)),1024.0);
                chip.velocity = ak_geo_add(ak_geo_scale(ray,1.2+ak_cut_random(seed ^ 26)*3.1),ak_geo_scale(scar.direction,1.7));
                chip.velocity.y = 1.3+ak_cut_random(seed ^ 51)*3.3;
                chip.rotation = ak_geo_axis_angle(ray,phi);
                chip.spin = ak_geo_scale(ray,6.0+ak_cut_random(seed ^ 77)*13.0);
                chip.half = ak_geo_scale(AkVec3(0.07,0.22+ak_cut_random(seed ^ 65)*0.43,0.09),scale);
                chip.color = ak_geo_scale(AkVec3(0.51,0.28,0.11),0.58+ak_cut_random(seed ^ 36)*0.62);
                chip.bounce = wood.restitution; chip.friction = wood.friction;
                chip.life = 0.43+0.12*chip.velocity.y; chip.style = 2;
                push(&mut world.pieces,chip);
            }
        }
        resize(&mut world.foliage.grid.cuts,0);
    }

    fn ak_cut_tick(s: &mut AkScene, g: &mut AkGameState, dt: F32, workers: &AkFrameWorkers) -> Unit {
        let mut live: USize = 0;
        for i in 0..len(&s.world.grains.events) {
            let burst: &mut AkGrainBurst = &mut s.world.grains.events[i];
            if burst.stamp == 0 { continue; }
            burst.age = burst.age+dt;
            if burst.age >= 2.0 { burst.stamp = 0; }
            else { live = i+1; }
        }
        if live < len(&s.world.grains.events) { resize(&mut s.world.grains.events,live); }
        if s.world.grains.rubble.enabled { ak_rubble_collect(s,g); }
        let count: USize = len(&s.world.pieces);
        if count != 0 {
            ak_cut_support(s,g);
            let mut next: Buffer<AkPiece> = zero<Buffer<AkPiece>>();
            if ak_jobs_parallel(workers,count,16) {
                next = parallel_map(&workers.pool[0],0,count,16,ak_piece_job,&s.world.pieces,&s.physics,dt);
                ak_jobs_record(&mut g.jobs,workers,count,16);
                g.arsenal.fracture.jobs = wrapping_add(g.arsenal.fracture.jobs,cast<U64>(count));
            }
            let mut active: USize = 0;
            g.arsenal.fracture.physical = 0; g.arsenal.fracture.sleeping = 0;
            for i in 0..count {
                let mut p: AkPiece = zero<AkPiece>();
                if len(&next) != 0 { p = next[i]; }
                else { p = ak_piece_job(i,&s.world.pieces,&s.physics,dt); }
                if p.age >= p.life { continue; }
                s.world.pieces[active] = p; active = active+1;
                if p.flags == 1 { g.arsenal.fracture.physical = g.arsenal.fracture.physical+1; }
                if p.flags == 2 { g.arsenal.fracture.sleeping = g.arsenal.fracture.sleeping+1; }
            }
            resize(&mut s.world.pieces,active); g.changed = true;
        }
        for i in 0..len(&s.physics.cuts) {
            let c: AkPhysicsCollider = s.physics.colliders[s.physics.cuts[i].collider];
            ak_cut_cool(&mut s.physics.cuts[i],c,dt);
        }
        for i in 0..len(&s.physics.events) {
            let e: AkPhysicsEvent = s.physics.events[i];
            if e.kind != 0 && e.kind != 8 { continue; }
            let m: AkPhysicsMeasure = ak_physics_event_measure(&s.physics,i);
            let energy: F32 = 0.5*abs(m.speed)*m.impulse;
            if energy <= 0.0 { continue; }
            for side in 0..2 {
                let mut n: AkVec3 = e.normal;
                let mut index: USize = e.collider_a;
                if side == 1 { index = e.collider_b; n = ak_geo_scale(n,-1.0); }
                if index < len(&s.physics.colliders) && s.physics.colliders[index].fracture.cells != 0 {
                    ak_cut_queue(&mut g.arsenal,AkStrike(index,e.point,ak_geo_scale(n,-1.0),n,energy,1));
                }
            }
        }
        ak_cut_flush(s,g,workers);
    }
}
