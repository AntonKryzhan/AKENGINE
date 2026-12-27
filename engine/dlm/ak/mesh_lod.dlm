module ak.mesh_lod
import ak.mesh_opt

native {
    record AkLodVertex repr(C) {
        head: U32; section: U32; target: U32; error: F32; locked: Bool;
    }
    record AkLodRing repr(C) { next: Array<U32,32>; prev: Array<U32,32>; count: USize; }
    record AkLodWork repr(C) {
        points: Buffer<AkLodVertex>; links: Buffer<U32>; indices: Buffer<U32>;
        ranges: Buffer<AkMeshRange>; error: F32;
    }

    fn ak_lod_graph(work: &mut AkLodWork) -> Unit {
        for i in 0..len(&work.points) {
            let error: F32 = work.points[i].error;
            work.points[i] = AkLodVertex(0,0,cast<U32>(i),error,false);
        }
        for j in 0..len(&work.ranges) {
            let section_: AkMeshRange = work.ranges[j];
            let tag: U32 = cast<U32>(j+1);
            for k in 0..section_.count {
                let at: USize = section_.first+k;
                let id: USize = cast<USize>(work.indices[at]);
                let p: &mut AkLodVertex = &mut work.points[id];
                if p.section != 0 && p.section != tag { p.locked = true; }
                p.section = tag;
                work.links[at] = p.head;
                p.head = cast<U32>(at+1);
            }
        }
    }

    fn ak_lod_ring(work: &AkLodWork, id: USize, ring: &mut AkLodRing) -> Bool {
        let mut link: U32 = work.points[id].head;
        ring.count = 0;
        while link != 0 {
            if ring.count >= 32 { return false; }
            let at: USize = cast<USize>(link)-1;
            let tri: USize = at-at%3;
            let a: U32 = work.indices[tri+(at+1)%3];
            let b: U32 = work.indices[tri+(at+2)%3];
            if a == b || cast<USize>(a) == id || cast<USize>(b) == id { return false; }
            for i in 0..ring.count {
                if ring.next[i] == a || ring.prev[i] == b { return false; }
            }
            ring.next[ring.count] = a;
            ring.prev[ring.count] = b;
            ring.count = ring.count+1;
            link = work.links[at];
        }
        if ring.count < 4 { return false; }
        let mut cursor: U32 = ring.next[0];
        for i in 0..ring.count {
            let mut j: USize = 0;
            while j < ring.count && ring.next[j] != cursor { j = j+1; }
            if j == ring.count { return false; }
            cursor = ring.prev[j];
            if cursor == ring.next[0] { return i+1 == ring.count; }
        }
        return false;
    }

    fn ak_lod_link_valid(work: &AkLodWork, destination: USize, ring: &AkLodRing) -> Bool {
        let mut other: AkLodRing = zero<AkLodRing>();
        if !ak_lod_ring(work,destination,&mut other) { return false; }
        let mut common: USize = 0;
        for i in 0..ring.count {
            for j in 0..other.count {
                if ring.next[i] == other.next[j] { common = common+1; }
            }
        }
        return common == 2;
    }

    fn ak_lod_face_valid(a: AkMeshVertex, b: AkMeshVertex, from: AkMeshVertex, to: AkMeshVertex) -> Bool {
        let edge: AkVec3 = ak_geo_subtract(b.position,a.position);
        let before: AkVec3 = ak_geo_cross(edge,ak_geo_subtract(from.position,a.position));
        let after: AkVec3 = ak_geo_cross(edge,ak_geo_subtract(to.position,a.position));
        let area: F32 = ak_geo_length_squared(before);
        let result: F32 = ak_geo_length_squared(after);
        let cosine: F32 = ak_geo_dot(before,after);
        if area <= 0.0 || !is_finite(area) || !is_finite(result) || result < area*0.04 || cosine <= 0.0 ||
            cosine*cosine < area*result*0.85 { return false; }
        let du: F32 = b.u-a.u;
        let dv: F32 = b.v-a.v;
        let old_uv: F32 = du*(from.v-a.v)-dv*(from.u-a.u);
        let new_uv: F32 = du*(to.v-a.v)-dv*(to.u-a.u);
        if abs(old_uv) > 0.000000001 {
            if old_uv*new_uv <= 0.0 { return false; }
            let ratio: F32 = abs(new_uv/old_uv)*sqrt(area/result);
            if !is_finite(ratio) || ratio < 0.4 || ratio > 2.5 { return false; }
        }
        return true;
    }

    fn ak_lod_target(mesh: &AkMesh, work: &AkLodWork, source: USize, ring: &AkLodRing, limit: F32) -> USize {
        let from: AkMeshVertex = mesh.vertices[source];
        let mut best: USize = source;
        let mut cost: F32 = limit;
        for i in 0..ring.count {
            let id: USize = cast<USize>(ring.next[i]);
            if work.points[id].locked { return source; }
            let to: AkMeshVertex = mesh.vertices[id];
            if ak_geo_dot(from.normal,to.normal) < 0.92 { continue; }
            let distance: F32 = ak_geo_length(ak_geo_subtract(to.position,from.position));
            let error: F32 = work.points[source].error+distance;
            if !is_finite(error) || distance <= 0.0 || error >= cost { continue; }
            best = id;
            cost = error;
        }
        if best == source || !ak_lod_link_valid(work,best,ring) { return source; }
        for i in 0..ring.count {
            let a: USize = cast<USize>(ring.next[i]);
            let b: USize = cast<USize>(ring.prev[i]);
            if a == best || b == best { continue; }
            if !ak_lod_face_valid(mesh.vertices[a],mesh.vertices[b],from,mesh.vertices[best]) { return source; }
        }
        return best;
    }

    fn ak_lod_reduce(mesh: &AkMesh, work: &mut AkLodWork, limit: F32, minimum: USize) -> Bool {
        ak_lod_graph(work);
        let mut count: USize = len(&work.indices);
        let mut ring: AkLodRing = zero<AkLodRing>();
        for i in 0..len(&work.points) {
            if count <= minimum || count < 9 { break; }
            if work.points[i].locked || work.points[i].head == 0 || !ak_lod_ring(&*work,i,&mut ring) { continue; }
            let target: USize = ak_lod_target(mesh,&*work,i,&ring,limit);
            if target == i { continue; }
            let distance: F32 = ak_geo_length(ak_geo_subtract(mesh.vertices[target].position,mesh.vertices[i].position));
            let error: F32 = work.points[i].error+distance;
            work.points[target].error = ak_geo_max_scalar(work.points[target].error,error);
            work.error = ak_geo_max_scalar(work.error,error);
            work.points[i].target = cast<U32>(target);
            work.points[i].locked = true;
            for k in 0..ring.count { work.points[cast<USize>(ring.next[k])].locked = true; }
            count = count-6;
        }
        if count == len(&work.indices) { return false; }
        let mut dest: USize = 0;
        for j in 0..len(&work.ranges) {
            let span: AkMeshRange = work.ranges[j];
            let offset: USize = dest;
            for k in 0..span.count/3 {
                let at: USize = span.first+k*3;
                let a: U32 = work.points[cast<USize>(work.indices[at])].target;
                let b: U32 = work.points[cast<USize>(work.indices[at+1])].target;
                let c: U32 = work.points[cast<USize>(work.indices[at+2])].target;
                if a == b || b == c || a == c { continue; }
                work.indices[dest] = a;
                work.indices[dest+1] = b;
                work.indices[dest+2] = c;
                dest = dest+3;
            }
            if dest == offset { work.error = -1.0; return false; }
            work.ranges[j] = AkMeshRange(offset,dest-offset,span.material);
        }
        if dest != count { work.error = -1.0; return false; }
        resize(&mut work.indices,dest);
        return true;
    }

    // Open cards and split-normal imports can have no closed ring to collapse.
    // A cell owns an existing vertex, separately for every material section.
    fn ak_lod_cluster(mesh: &AkMesh, radius: F32, bins: USize) -> AkMeshLod {
        let mut result: AkMeshLod = zero<AkMeshLod>();
        let cells: USize = bins*bins*bins;
        let mut owners: Buffer<U32> = buffer<U32>(cells);
        let mut touched: Buffer<USize> = buffer<USize>(0);
        let step: F32 = cast<F32>(bins)/(radius*2.0);
        let top: F32 = cast<F32>(bins-1);
        let mut error: F32 = 0.0;
        for j in 0..ak_mesh_sections(mesh) {
            let part: AkMeshRange = ak_mesh_section(mesh,j);
            let first: USize = len(&result.indices);
            for k in 0..part.count/3 {
                let at: USize = part.first+3*k;
                let mut tri: Array<U32,3> = zero<Array<U32,3>>();
                let mut src: Array<AkVec3,3> = zero<Array<AkVec3,3>>();
                let mut dst: Array<AkVec3,3> = zero<Array<AkVec3,3>>();
                for v in 0..3 {
                    let id: U32 = mesh.indices[at+v];
                    let a: AkMeshVertex = mesh.vertices[cast<USize>(id)];
                    let q: AkVec3 = ak_geo_scale(ak_geo_subtract(a.position,mesh.bounds.minimum),step);
                    let cell: USize = cast<USize>(floor(ak_math_clamp(q.x,0.0,top)))+bins*(cast<USize>(floor(ak_math_clamp(q.y,0.0,top)))+
                        bins*cast<USize>(floor(ak_math_clamp(q.z,0.0,top))));
                    if owners[cell] == 0 { owners[cell] = id+1; push(&mut touched,cell); }
                    let b: AkMeshVertex = mesh.vertices[cast<USize>(owners[cell]-1)];
                    tri[v] = id;
                    src[v] = a.position; dst[v] = a.position;
                    if ak_geo_dot(a.normal,b.normal) > 0.55 && abs(a.u-b.u) < 0.48 && abs(a.v-b.v) < 0.48 {
                        tri[v] = owners[cell]-1;
                        dst[v] = b.position;
                        error = ak_geo_max_scalar(error,ak_geo_length_squared(ak_geo_subtract(a.position,b.position)));
                    }
                }
                if tri[0] == tri[1] || tri[1] == tri[2] || tri[0] == tri[2] { continue; }
                let before: AkVec3 = ak_geo_cross(ak_geo_subtract(src[1],src[0]),ak_geo_subtract(src[2],src[0]));
                let after: AkVec3 = ak_geo_cross(ak_geo_subtract(dst[1],dst[0]),ak_geo_subtract(dst[2],dst[0]));
                if ak_geo_dot(before,after) <= 0.0 {
                    for v in 0..3 { tri[v] = mesh.indices[at+v]; }
                }
                for v in 0..3 { push(&mut result.indices,tri[v]); }
            }
            if first == len(&result.indices) {
                for k in 0..part.count { push(&mut result.indices,mesh.indices[part.first+k]); }
            }
            push(&mut result.ranges,AkMeshRange(first,len(&result.indices)-first,part.material));
            for k in 0..len(&touched) { owners[touched[k]] = 0; }
            resize(&mut touched,0);
        }
        result.error = sqrt(error);
        return move result;
    }

    fn ak_mesh_lods(mesh: &mut AkMesh) -> Unit {
        if mesh.canopy.key != 0 || len(&mesh.patches) != 0 { return; }
        if len(&mesh.rig.weights) != 0 || len(&mesh.levels) != 0 { return; }
        ak_mesh_ring_lods(mesh);
        if len(&mesh.levels) == 2 || len(&mesh.indices) < 96 || len(&mesh.indices) > 4294967294 { return; }
        let radius: F32 = ak_geo_length(ak_geo_extents(mesh.bounds));
        if !is_finite(radius) || radius <= 0.000001 { return; }
        let bins: Array<USize,5> = array<Array<USize,5>>(32,20,12,8,5);
        for i in 0..5 {
            let n: USize = len(&mesh.levels);
            let mut last: USize = len(&mesh.indices);
            if n != 0 { last = len(&mesh.levels[n-1].indices); }
            let mut level: AkMeshLod = ak_lod_cluster(&*mesh,radius,bins[i]);
            if !is_finite(level.error) || len(&level.indices)*10 > last*9 ||
                len(&level.indices)*12 < len(&mesh.indices) || level.error > radius*0.48 { continue; }
            if n != 0 { level.error = ak_geo_max_scalar(level.error,mesh.levels[n-1].error); }
            level.error = ak_geo_max_scalar(level.error,0.00001);
            push(&mut mesh.levels,move level);
            if len(&mesh.levels) == 2 { break; }
        }
    }

    fn ak_mesh_ring_lods(mesh: &mut AkMesh) -> Unit {
        let n: USize = len(&mesh.vertices);
        let count: USize = len(&mesh.indices);
        if n < 48 || count < 192 || count > 4294967294 || len(&mesh.levels) != 0 { return; }
        let radius: F32 = ak_geo_length(ak_geo_extents(mesh.bounds));
        if !is_finite(radius) || radius <= 0.000001 { return; }
        let mut work: AkLodWork = zero<AkLodWork>();
        resize(&mut work.points,n);
        resize(&mut work.links,count);
        resize(&mut work.indices,count);
        for i in 0..count { work.indices[i] = mesh.indices[i]; }
        for j in 0..ak_mesh_sections(&*mesh) { push(&mut work.ranges,ak_mesh_section(&*mesh,j)); }
        for level in 0..2 {
            let previous: USize = len(&work.indices);
            let mut limit: F32 = radius*0.085;
            let mut minimum: USize = count*3/5;
            if level == 1 { limit = radius*0.19; minimum = count*3/10; }
            for sweep in 0..6 {
                if len(&work.indices) <= minimum || !ak_lod_reduce(&*mesh,&mut work,limit,minimum) { break; }
            }
            if work.error < 0.0 { return; }
            let size: USize = len(&work.indices);
            if size*10 > previous*9 { continue; }
            let mut lod: AkMeshLod = zero<AkMeshLod>();
            resize(&mut lod.indices,size);
            for i in 0..size { lod.indices[i] = work.indices[i]; }
            resize(&mut lod.ranges,len(&work.ranges));
            for i in 0..len(&work.ranges) { lod.ranges[i] = work.ranges[i]; }
            lod.error = work.error;
            push(&mut mesh.levels,move lod);
        }
    }
}
