module ak.akari_world
import ak.akari_weights
import ak.ecs
import ak.mesh

native {
    record AkAkariVoxel repr(C) {
        point: AkVec3; normal: AkVec3; rho: AkVec3; emission: AkVec3; direct: AkVec3; incident: AkVec3;
        sky: F32; visibility: F32; directions: U32; error: F32;
    }
    record AkVoxelBlock repr(C) { first: USize; key: U64; surfaces: Buffer<AkAkariVoxel>; }
    record AkVoxelCache repr(C) {
        blocks: Buffer<AkVoxelBlock>; hits: USize; misses: USize; dirty: AkAabb;
    }
    record AkAkariVolume repr(C) {
        anchor: AkWorldPosition; size: USize; cell: F32; start: AkVec3; seconds: F64; stamp: U64;
        index: Buffer<U32>; voxels: Buffer<AkAkariVoxel>;
        links: Buffer<U32>; animated: Bool; sky_key: U64;
        look: AkVec3; transport: U64;
        geometry: AkVoxelCache; link_limit: F32; lighting: U64; motion: U64; light_motion: U64; pose_time: F64; seen: F64;
    }
    record AkAkariCache repr(C) { light: AkVec3; sky: F32; open: F32; weight: F32; }

    fn ak_akari_inverse(q: AkQuat) -> AkQuat { return AkQuat(-q.x,-q.y,-q.z,q.w); }

    fn ak_akari_tangent(n: AkVec3) -> AkVec3 {
        let mut helper: AkVec3 = AkVec3(0.0,0.0,1.0);
        if abs(n.z) >= 0.99 { helper = AkVec3(0.0,1.0,0.0); }
        return ak_geo_normalize(ak_geo_cross(helper,n),AkVec3(1.0,0.0,0.0));
    }

    fn ak_akari_direction(n: AkVec3, i: USize, count: USize, angle: F32) -> AkVec3 {
        let t: AkVec3 = ak_akari_tangent(n);
        let b: AkVec3 = ak_geo_cross(n,t);
        return ak_akari_sample_basis(n,t,b,i,count,angle);
    }

    fn ak_akari_sample_basis(n: AkVec3, t: AkVec3, b: AkVec3, i: USize, count: USize, angle: F32) -> AkVec3 {
        let radial: F32 = (cast<F32>(i)+0.5)/cast<F32>(count);
        let phi: F32 = angle+cast<F32>(i)*2.39996323;
        return ak_geo_add(ak_geo_scale(n,sqrt(1.0-radial)),
            ak_geo_scale(ak_geo_add(ak_geo_scale(t,cos(phi)),ak_geo_scale(b,sin(phi))),sqrt(radial)));
    }

    fn ak_akari_axis(p: AkVec3, k: USize) -> F32 {
        if k == 0 { return p.x; }
        if k == 1 { return p.y; }
        return p.z;
    }

    fn ak_akari_inside(p: AkVec3, size: F32) -> Bool {
        return p.x >= 0.0 && p.y >= 0.0 && p.z >= 0.0 && p.x < size && p.y < size && p.z < size;
    }

    fn ak_akari_index(p: AkVec3, size: USize) -> USize {
        return cast<USize>(floor(p.x))+size*(cast<USize>(floor(p.y))+size*cast<USize>(floor(p.z)));
    }

    fn ak_akari_voxelize(g: &mut AkAkariVolume, mesh: &AkMesh, matrix: AkMat4, slot: USize, lib: &AkMeshLibrary) -> Unit {
        ak_akari_voxel_mesh(g,mesh,matrix,slot,&lib.materials,&lib.textures,&lib.linear);
    }

    fn ak_akari_voxel_mesh(g: &mut AkAkariVolume, mesh: &AkMesh, matrix: AkMat4, slot: USize,
        materials: &Buffer<AkMeshMaterial>, textures: &Buffer<AkTexture>, linear: &Array<F32,256>) -> Unit {
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(0);
        ak_akari_voxel_batch(g,mesh,matrix,slot,materials,textures,linear,&mut points);
    }

    fn ak_akari_voxel_batch(g: &mut AkAkariVolume, mesh: &AkMesh, matrix: AkMat4, slot: USize,
        materials: &Buffer<AkMeshMaterial>, textures: &Buffer<AkTexture>, linear: &Array<F32,256>,
        points: &mut Buffer<AkVec3>) -> Unit {
        if len(&mesh.indices) == 0 { return; }
        if slot != 0 || len(&mesh.ranges) == 0 {
            if ak_material_blends(materials[slot].surface) || materials[slot].surface.particle { return; }
        }
        let extent: F32 = cast<F32>(g.size);
        let inverse: F32 = 1.0/g.cell;
        // A worker reuses this scratch across the whole vegetation range.
        let shared: Bool = len(&mesh.vertices) < len(&mesh.indices) && len(&mesh.vertices) <= 262144;
        if shared {
            resize(points,len(&mesh.vertices));
            for i in 0..len(&mesh.vertices) {
                points[i] = ak_geo_scale(ak_geo_subtract(ak_geo_transform_point(matrix,mesh.vertices[i].position),g.start),inverse);
            }
        }
        let mut section: USize = 0;
        for tri in 0..len(&mesh.indices)/3 {
            let at: USize = tri*3;
            let mut material: USize = slot;
            if slot == 0 && len(&mesh.ranges) != 0 {
                while section+1 < len(&mesh.ranges) && at >= mesh.ranges[section+1].first { section = section+1; }
                material = mesh.ranges[section].material;
            }
            let m: &AkMeshMaterial = &materials[material];
            if ak_material_blends(m.surface) || m.surface.particle { continue; }
            let ia: USize = cast<USize>(mesh.indices[at]);
            let ib: USize = cast<USize>(mesh.indices[at+1]);
            let ic: USize = cast<USize>(mesh.indices[at+2]);
            let mut p: AkVec3 = zero<AkVec3>(); let mut q: AkVec3 = zero<AkVec3>(); let mut r: AkVec3 = zero<AkVec3>();
            if shared { p = points[ia]; q = points[ib]; r = points[ic]; }
            else {
                p = ak_geo_scale(ak_geo_subtract(ak_geo_transform_point(matrix,mesh.vertices[ia].position),g.start),inverse);
                q = ak_geo_scale(ak_geo_subtract(ak_geo_transform_point(matrix,mesh.vertices[ib].position),g.start),inverse);
                r = ak_geo_scale(ak_geo_subtract(ak_geo_transform_point(matrix,mesh.vertices[ic].position),g.start),inverse);
            }
            let low: AkVec3 = ak_geo_min(p,ak_geo_min(q,r));
            let high: AkVec3 = ak_geo_max(p,ak_geo_max(q,r));
            if ak_akari_peak(low) >= extent || high.x < 0.0 || high.y < 0.0 || high.z < 0.0 { continue; }
            let u: AkVec3 = ak_geo_subtract(q,p);
            let v: AkVec3 = ak_geo_subtract(r,p);
            let cross_: AkVec3 = ak_geo_cross(u,v);
            let a: AkVec3 = AkVec3(abs(cross_.x),abs(cross_.y),abs(cross_.z));
            if ak_akari_peak(a) < 0.0000001 || !ak_geo_vec_finite(a) { continue; }
            let mut axis: USize = 0;
            if a.y > a.x { axis = 1; }
            if a.z > ak_geo_max_scalar(a.x,a.y) { axis = 2; }
            let x: USize = (axis+1)%3;
            let y: USize = (axis+2)%3;
            let mut n: AkVec3 = zero<AkVec3>();
            let mut shaded: Bool = false;
            let inv: F32 = 1.0/ak_akari_axis(cross_,axis);
            let x0: USize = cast<USize>(floor(ak_math_clamp(ak_akari_axis(low,x),0.0,extent)));
            let x1: USize = cast<USize>(floor(ak_math_clamp(ak_akari_axis(high,x)+1.0,0.0,extent)));
            let y0: USize = cast<USize>(floor(ak_math_clamp(ak_akari_axis(low,y),0.0,extent)));
            let y1: USize = cast<USize>(floor(ak_math_clamp(ak_akari_axis(high,y)+1.0,0.0,extent)));
            let px: F32 = ak_akari_axis(p,x);
            let py: F32 = ak_akari_axis(p,y);
            let ux: F32 = ak_akari_axis(u,x); let uy: F32 = ak_akari_axis(u,y);
            let vx: F32 = ak_akari_axis(v,x); let vy: F32 = ak_akari_axis(v,y);
            for j in y0..y1 {
                let dy: F32 = cast<F32>(j)+0.5-py;
                let bx: F32 = dy*vx; let cx: F32 = dy*ux;
                for i in x0..x1 {
                    let dx: F32 = cast<F32>(i)+0.5-px;
                    let mut b: F32 = ak_geo_max_scalar(0.0,(dx*vy-bx)*inv);
                    let mut c: F32 = ak_geo_max_scalar(0.0,(cx-dx*uy)*inv);
                    let scale: F32 = 1.0/ak_geo_max_scalar(1.0,b+c);
                    b = b*scale; c = c*scale;
                    let hit: AkVec3 = ak_geo_add(p,ak_geo_add(ak_geo_scale(u,b),ak_geo_scale(v,c)));
                    if !ak_akari_inside(hit,extent) { continue; }
                    let cell: AkVec3 = AkVec3(floor(hit.x),floor(hit.y),floor(hit.z));
                    if cast<USize>(ak_akari_axis(cell,x)) != i || cast<USize>(ak_akari_axis(cell,y)) != j { continue; }
                    let local: AkVec3 = AkVec3(hit.x-cell.x-0.5,hit.y-cell.y-0.5,hit.z-cell.z-0.5);
                    let error: F32 = ak_geo_length_squared(local);
                    let id: USize = cast<USize>(cell.x)+g.size*(cast<USize>(cell.y)+g.size*cast<USize>(cell.z));
                    let old: USize = cast<USize>(g.index[id]);
                    if old != 0 && g.voxels[old-1].error <= error { continue; }
                    let va: AkMeshVertex = mesh.vertices[ia];
                    let vb: AkMeshVertex = mesh.vertices[ib];
                    let vc: AkMeshVertex = mesh.vertices[ic];
                    let mut base: AkVec3 = m.diffuse;
                    let s: F64 = cast<F64>((F32(1.0)-b-c)*va.u+b*vb.u+c*vc.u);
                    let t: F64 = cast<F64>((F32(1.0)-b-c)*va.v+b*vb.v+c*vc.v);
                    if m.texture.index != 0 {
                        let texel: AkTextureSample = ak_texture_sample(&textures[m.texture.index],m.texture,s,t,1.0,linear);
                        if texel.alpha < 0.5 { continue; }
                        base = ak_akari_rgb(base,ak_geo_scale(texel.color,1.0/texel.alpha));
                    }
                    // Most sub-cell blades never win a voxel. Transform
                    // the normal once, only after the first accepted hit.
                    if !shaded {
                        n = ak_geo_normalize(cross_,zero<AkVec3>());
                        let ref_n: AkVec3 = ak_skin_normal(matrix,ak_geo_add(va.normal,ak_geo_add(vb.normal,vc.normal)));
                        if ak_geo_dot(n,ref_n) < 0.0 { n = ak_geo_scale(n,-1.0); }
                        shaded = true;
                    }
                    let rho: AkVec3 = ak_geo_min(ak_akari_grey(0.9),ak_geo_scale(base,1.0-ak_math_saturate(m.surface.metallic)));
                    // DDGI consumes direct before the AKARI light solve.
                    let voxel: AkAkariVoxel = AkAkariVoxel(hit,n,rho,m.surface.emission,m.surface.emission,zero<AkVec3>(),0.0,0.0,0,error);
                    if old == 0 {
                        push(&mut g.voxels,voxel);
                        g.index[id] = cast<U32>(len(&g.voxels));
                    } else { g.voxels[old-1] = voxel; }
                }
            }
        }
    }

    // Traverse cells in ray order. A back face blocks the ray even when it cannot supply light.
    fn ak_akari_dda(g: &AkAkariVolume, origin: AkVec3, ray: AkVec3, limit: F32, skip: USize) -> USize {
        let s: I32 = cast<I32>(g.size);
        if !ak_akari_inside(origin,cast<F32>(s)) { return 0; }
        let mut p: Array<I32,3> = zero<Array<I32,3>>();
        let mut sign: Array<I32,3> = zero<Array<I32,3>>();
        let mut delta: Array<F32,3> = zero<Array<F32,3>>();
        let mut edge: Array<F32,3> = zero<Array<F32,3>>();
        for k in 0..3 {
            let start: F32 = ak_akari_axis(origin,k);
            let d: F32 = ak_akari_axis(ray,k);
            p[k] = cast<I32>(floor(start));
            delta[k] = 1.0/ak_geo_max_scalar(abs(d),0.00000001);
            if d < 0.0 { sign[k] = -1; edge[k] = (start-floor(start))*delta[k]; }
            else { sign[k] = 1; edge[k] = (floor(start)+1.0-start)*delta[k]; }
            if abs(d) < 0.00000001 { edge[k] = 1.0e20; }
        }
        for i in 0..3*g.size {
            let cell: USize = cast<USize>(p[0]+s*(p[1]+s*p[2]));
            let hit: USize = cast<USize>(g.index[cell]);
            if hit != 0 && hit != skip { return hit; }
            let mut k: USize = 0;
            if edge[1] < edge[0] { k = 1; }
            if edge[2] < edge[k] { k = 2; }
            if edge[k] >= limit { break; }
            p[k] = p[k]+sign[k];
            if p[k] < 0 || p[k] >= s { break; }
            edge[k] = edge[k]+delta[k];
        }
        return 0;
    }

    fn ak_akari_oct_bit(dir: AkVec3) -> U32 {
        let inv: F32 = 1.0/ak_geo_max_scalar(0.00001,abs(dir.x)+abs(dir.y)+abs(dir.z));
        let mut x: F32 = dir.x*inv;
        let mut y: F32 = dir.y*inv;
        if dir.z < 0.0 {
            let px: F32 = x;
            x = 1.0-abs(y); y = 1.0-abs(px);
            if dir.x < 0.0 { x = -x; }
            if dir.y < 0.0 { y = -y; }
        }
        let bit: U32 = cast<U32>(floor(ak_math_clamp((x+1.0)*4.0,0.0,7.0)))+8*cast<U32>(floor(ak_math_clamp((y+1.0)*2.0,0.0,3.0)));
        return U32(1) << bit;
    }

    // Ray queries read only immutable voxel positions, normals and cell IDs.
    // One block owns its complete output, independent of execution order.
    record AkVoxelMask repr(C) { visibility: F32; sky: F32; directions: U32; }
    record AkAkariLinks repr(C) { hits: Buffer<U32>; masks: Buffer<AkVoxelMask>; }

    fn ak_akari_link_block(block: USize, g: &AkAkariVolume, rays: USize, limit: F32,
        grain: USize) -> AkAkariLinks guarantees(ThreadSafe) {
        let first: USize = block*grain;
        let mut end: USize = first+grain;
        if end > len(&g.voxels) { end = len(&g.voxels); }
        let mut links: Buffer<U32> = buffer<U32>((end-first)*rays);
        let mut masks: Buffer<AkVoxelMask> = buffer<AkVoxelMask>(end-first);
        for i in first..end {
            let v: AkAkariVoxel = g.voxels[i];
            let start: AkVec3 = ak_geo_add(v.point,ak_geo_scale(v.normal,0.08));
            let mut open: F32 = 0.0;
            let mut sky: F32 = 0.0;
            let mut mask: U32 = 0;
            let phase: F32 = cast<F32>((ak_akari_index(v.point,g.size)*1597)%4093)*0.00153515;
            let t: AkVec3 = ak_akari_tangent(v.normal);
            let b: AkVec3 = ak_geo_cross(v.normal,t);
            for k in 0..rays {
                let ray: AkVec3 = ak_akari_sample_basis(v.normal,t,b,k,rays,phase);
                let hit: USize = ak_akari_dda(g,start,ray,limit,i+1);
                if hit == 0 {
                    open = open+1.0;
                    if ray.y > 0.0 { sky = sky+1.0; }
                } else {
                    let other: AkAkariVoxel = g.voxels[hit-1];
                    mask = mask | ak_akari_oct_bit(ray);
                    if ak_geo_dot(other.normal,ray) < -0.001 { links[(i-first)*rays+k] = cast<U32>(hit); }
                }
            }
            masks[i-first] = AkVoxelMask(open/cast<F32>(rays),sky/cast<F32>(rays),mask);
        }
        return AkAkariLinks(move links,move masks);
    }

    fn ak_akari_link_store(g: &mut AkAkariVolume, block: &AkAkariLinks, first: USize) -> Unit {
        for i in 0..len(&block.masks) {
            g.voxels[first+i].visibility = block.masks[i].visibility;
            g.voxels[first+i].sky = block.masks[i].sky;
            g.voxels[first+i].directions = block.masks[i].directions;
        }
    }

    fn ak_akari_links(g: &mut AkAkariVolume, settings: AkPost, rays: USize) -> Unit {
        let mut block: AkAkariLinks = ak_akari_link_block(0,&*g,rays,settings.values[12]/g.cell,len(&g.voxels));
        ak_akari_link_store(g,&block,0);
        g.links = move block.hits;
    }

    fn ak_akari_link_jobs(g: &mut AkAkariVolume, settings: AkPost, workers: &AkFrameWorkers) -> Unit {
        let count: USize = len(&g.voxels);
        let rays: USize = 8+cast<USize>(settings.akari[0])*6;
        if count < 256 || len(&workers.pool) == 0 || workers.lanes < 2 {
            ak_akari_links(g,settings,rays);
            return;
        }
        let grain: USize = 128;
        let jobs: USize = (count+grain-1)/grain;
        let limit: F32 = settings.values[12]/g.cell;
        resize(&mut g.links,count*rays);
        let mut first: USize = 0;
        while first < jobs {
            let mut end: USize = first+128;
            if end > jobs { end = jobs; }
            let blocks: Buffer<AkAkariLinks> = parallel_map(&workers.pool[0],first,end,1,ak_akari_link_block,&*g,rays,limit,grain);
            for i in 0..len(&blocks) {
                let row: USize = (first+i)*grain;
                ak_akari_link_store(g,&blocks[i],row);
                for j in 0..len(&blocks[i].hits) { g.links[row*rays+j] = blocks[i].hits[j]; }
            }
            first = end;
        }
    }

    fn ak_akari_solve(g: &mut AkAkariVolume, settings: AkPost, net: &AkAkariNet) -> Unit {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_akari_solve_jobs(g,settings,net,&serial);
    }

    fn ak_akari_solve_jobs(g: &mut AkAkariVolume, settings: AkPost, net: &AkAkariNet, workers: &AkFrameWorkers) -> Unit {
        let count: USize = len(&g.voxels);
        let rays: USize = 8+cast<USize>(settings.akari[0])*6;
        let reuse: Bool = len(&g.links) == count*rays;
        // Newly traced visibility must be filtered exactly once, even when
        // all link blocks completed in parallel.
        if !reuse { ak_akari_link_jobs(g,settings,workers); }
        ak_akari_bounces(g,settings,net,workers,reuse);
    }

    fn ak_akari_bounces(g: &mut AkAkariVolume, settings: AkPost, net: &AkAkariNet, workers: &AkFrameWorkers, reuse: Bool) -> Unit {
        let count: USize = len(&g.voxels);
        let rays: USize = 8+cast<USize>(settings.akari[0])*6;
        let mut orders: Buffer<AkVec3> = buffer<AkVec3>(count*3);
        for order in 0..3 {
            for i in 0..count {
                let mut incident: AkVec3 = zero<AkVec3>();
                for k in 0..rays {
                    let id: USize = cast<USize>(g.links[i*rays+k]);
                    if id == 0 { continue; }
                    let donor: AkAkariVoxel = g.voxels[id-1];
                    let mut outgoing: AkVec3 = donor.direct;
                    if order != 0 { outgoing = ak_akari_rgb(orders[(order-1)*count+id-1],donor.rho); }
                    incident = ak_geo_add(incident,outgoing);
                }
                orders[order*count+i] = ak_geo_scale(incident,1.0/cast<F32>(rays));
            }
        }
        // Bound additional resident memory to 16 MiB per rigid volume.
        if g.animated || len(&g.links) > 4194304 { g.links = buffer<U32>(0); }
        let parallel: Bool = count >= 1024 && workers.lanes >= 2 && len(&workers.pool) != 0;
        if parallel {
            let indirect: Buffer<AkVec3> = parallel_map(&workers.pool[0],0,count,128,ak_akari_indirect,&*g,&orders,net,settings.akari[2]);
            for i in 0..count { g.voxels[i].incident = indirect[i]; }
        } else {
            for i in 0..count {
                let value: AkVec3 = ak_akari_indirect(i,&*g,&orders,net,settings.akari[2]);
                g.voxels[i].incident = value;
            }
        }
        // Filter from a completed order, keeping each voxel's tap order unchanged.
        let mut smoothed: Buffer<AkAkariCache> = buffer<AkAkariCache>(0);
        if parallel { smoothed = parallel_map(&workers.pool[0],0,count,128,ak_akari_smooth,&*g); }
        else {
            resize(&mut smoothed,count);
            for i in 0..count { smoothed[i] = ak_akari_smooth(i,&*g); }
        }
        for i in 0..count {
            let avg: AkAkariCache = smoothed[i];
            g.voxels[i].incident = ak_geo_scale(avg.light,1.0/avg.weight);
            // These are already filtered when only the lighting changed.
            if !reuse {
                g.voxels[i].sky = avg.sky/avg.weight;
                g.voxels[i].visibility = avg.open/avg.weight;
            }
        }
    }

    fn ak_akari_indirect(i: USize, g: &AkAkariVolume, orders: &Buffer<AkVec3>, net: &AkAkariNet,
        bounce: F32) -> AkVec3 guarantees(ThreadSafe) {
        let count: USize = len(&g.voxels);
        let a: AkVec3 = orders[i];
        let b: AkVec3 = orders[count+i];
        let c: AkVec3 = orders[2*count+i];
        let tail: AkVec3 = ak_akari_tail(net,a,b,c,g.voxels[i].rho,true);
        return ak_geo_add(a,ak_geo_scale(ak_geo_add(ak_geo_add(b,c),tail),bounce));
    }

    fn ak_akari_smooth(i: USize, g: &AkAkariVolume) -> AkAkariCache guarantees(ThreadSafe) {
        let extent: F32 = cast<F32>(g.size);
        let v: AkAkariVoxel = g.voxels[i];
        let mut avg: AkAkariCache = AkAkariCache(v.incident,v.sky,v.visibility,1.0);
        for k in 0..27 {
            if k == 13 { continue; }
            let offset: AkVec3 = AkVec3(cast<F32>(k%3)-1.0,cast<F32>((k/3)%3)-1.0,cast<F32>(k/9)-1.0);
            let tap: AkVec3 = ak_geo_add(v.point,offset);
            if !ak_akari_inside(tap,extent) { continue; }
            let j: USize = cast<USize>(g.index[ak_akari_index(tap,g.size)]);
            if j == 0 { continue; }
            let other: AkAkariVoxel = g.voxels[j-1];
            let plane: F32 = abs(ak_geo_dot(v.normal,ak_geo_subtract(other.point,v.point)));
            let normal: F32 = ak_geo_dot(v.normal,other.normal);
            if plane >= 0.35 || normal <= 0.75 { continue; }
            let w: F32 = (1.0-plane/0.35)*normal*normal*0.65/ak_geo_length_squared(offset);
            avg.light = ak_geo_add(avg.light,ak_geo_scale(other.incident,w));
            avg.open = avg.open+w*other.visibility;
            avg.sky = avg.sky+w*other.sky;
            avg.weight = avg.weight+w;
        }
        return avg;
    }

    fn ak_akari_cache(g: &AkAkariVolume, point: AkVec3, n: AkVec3) -> AkAkariCache {
        let mut result: AkAkariCache = AkAkariCache(zero<AkVec3>(),1.0,1.0,0.0);
        if g.size == 0 { return result; }
        let p: AkVec3 = ak_geo_scale(ak_geo_subtract(point,g.start),1.0/g.cell);
        let base: AkVec3 = AkVec3(floor(p.x-0.5),floor(p.y-0.5),floor(p.z-0.5));
        let cone: U32 = ak_akari_oct_bit(ak_geo_add(n,AkVec3(0.0,1.0,0.0)));
        let mut sum: F32 = 0.0;
        let mut sky: F32 = 0.0;
        let mut open: F32 = 0.0;
        for i in 0..8 {
            let q: AkVec3 = ak_geo_add(base,AkVec3(cast<F32>(i%2),cast<F32>((i/2)%2),cast<F32>(i/4)));
            if !ak_akari_inside(q,cast<F32>(g.size)) { continue; }
            let id: USize = cast<USize>(g.index[ak_akari_index(q,g.size)]);
            if id == 0 { continue; }
            let v: AkAkariVoxel = g.voxels[id-1];
            let delta: AkVec3 = ak_geo_subtract(p,v.point);
            let plane: F32 = abs(ak_geo_dot(n,delta));
            let facing: F32 = ak_geo_dot(n,v.normal);
            if facing < 0.6 || plane >= 0.4 { continue; }
            let d: AkVec3 = ak_geo_subtract(p,ak_geo_add(q,ak_akari_grey(0.5)));
            let kernel: F32 = ak_math_saturate(1.0-abs(d.x))*ak_math_saturate(1.0-abs(d.y))*ak_math_saturate(1.0-abs(d.z));
            let w: F32 = (1.0-2.5*plane)*facing*facing*kernel;
            result.light = ak_geo_add(result.light,ak_geo_scale(v.incident,w));
            let mut visible: F32 = v.sky;
            if (v.directions & cone) != 0 { visible = visible*0.75; }
            sky = sky+visible*w;
            open = open+v.visibility*w;
            sum = sum+w;
        }
        if sum > 0.00001 {
            result.light = ak_geo_scale(result.light,1.0/sum);
            result.open = open/sum; result.sky = sky/sum; result.weight = ak_math_saturate(sum*2.0);
        }
        return result;
    }
}
