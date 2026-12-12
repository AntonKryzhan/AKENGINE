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

    fn ak_mesh_lods(mesh: &mut AkMesh) -> Unit {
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
