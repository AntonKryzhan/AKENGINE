module ak.mesh_opt
import ak.mesh
import ak.visibility

native {
    record AkMeshSubset repr(C) { filtered: Bool; data_: AkMesh; }
    record AkMeshOrder repr(C) { indices: Buffer<U32>; meshlets: Buffer<AkMeshlet>; original: Bool; prepared: Bool; }
    record AkVertexCache repr(C) { stamp: USize; events: Buffer<USize>; }

    fn ak_mesh_validate(mesh: &AkMesh, materials: USize) -> Bool {
        let n: USize = len(&mesh.vertices);
        let count: USize = len(&mesh.indices);
        if n == 0 || count == 0 || count%3 != 0 || n > 2147483647 || count > 4294967295 { return false; }
        for i in 0..n {
            let v: AkMeshVertex = mesh.vertices[i];
            if !ak_geo_vec_finite(v.position) || !ak_geo_vec_finite(v.normal) || !is_finite(v.u) || !is_finite(v.v) { return false; }
        }
        for i in 0..count {
            if cast<USize>(mesh.indices[i]) >= n { return false; }
        }
        let mut next: USize = 0;
        for i in 0..len(&mesh.ranges) {
            let span: AkMeshRange = mesh.ranges[i];
            if span.first != next || span.count == 0 || span.count%3 != 0 || span.count > count-next ||
                span.material >= materials { return false; }
            next = next+span.count;
        }
        return next == 0 || next == count;
    }

    fn ak_mesh_hash_vertex(v: AkMeshVertex) -> U32 {
        let data_: Array<F32,8> = array<Array<F32,8>>(v.position.x,v.position.y,v.position.z,v.normal.x,v.normal.y,v.normal.z,v.u,v.v);
        let mut key: U32 = 2166136261;
        for i in 0..8 { key = wrapping_mul(key ^ bits(data_[i]),U32(16777619)); }
        key = wrapping_mul(key ^ (key >> 16),U32(0x7feb352d));
        key = wrapping_mul(key ^ (key >> 15),U32(0x846ca68b));
        return key ^ (key >> 16);
    }

    fn ak_mesh_same_vertex(a: AkMeshVertex, b: AkMeshVertex) -> Bool {
        return bits(a.position.x) == bits(b.position.x) && bits(a.position.y) == bits(b.position.y) &&
            bits(a.position.z) == bits(b.position.z) && bits(a.normal.x) == bits(b.normal.x) &&
            bits(a.normal.y) == bits(b.normal.y) && bits(a.normal.z) == bits(b.normal.z) &&
            bits(a.u) == bits(b.u) && bits(a.v) == bits(b.v);
    }

    fn ak_mesh_weld(mesh: &mut AkMesh) -> Unit {
        let n: USize = len(&mesh.vertices);
        let mut size: USize = 16;
        while size < n+n/2 { size = size*2; }
        let mut keys: Buffer<U32> = buffer<U32>(size);
        let mut remap: Buffer<U32> = buffer<U32>(n);
        let mut compact: Buffer<AkMeshVertex> = buffer<AkMeshVertex>(0);
        let mut bounds: AkAabb = ak_geo_empty_aabb();
        for i in 0..len(&mesh.indices) {
            let src: USize = cast<USize>(mesh.indices[i]);
            if remap[src] == 0 {
                let v: AkMeshVertex = mesh.vertices[src];
                let mut at: USize = cast<USize>(ak_mesh_hash_vertex(v)) & (size-1);
                while keys[at] != 0 {
                    if ak_mesh_same_vertex(compact[cast<USize>(keys[at])-1],v) { break; }
                    at = (at+1) & (size-1);
                }
                if keys[at] == 0 {
                    push(&mut compact,v);
                    bounds = ak_geo_expand(bounds,v.position);
                    keys[at] = cast<U32>(len(&compact));
                }
                remap[src] = keys[at];
            }
            mesh.indices[i] = remap[src]-1;
        }
        ak_mesh_remap_levels(mesh,&remap);
        mesh.vertices = move compact;
        mesh.bounds = bounds;
    }

    fn ak_mesh_misses(cache: &mut AkVertexCache, indices: &Buffer<U32>, start: USize, end: USize) -> USize {
        cache.stamp = cache.stamp+33;
        let initial: USize = cache.stamp;
        for i in start..end {
            let vertex: USize = cast<USize>(indices[i]);
            if cache.stamp-cache.events[vertex] >= 32 {
                cache.events[vertex] = cache.stamp;
                cache.stamp = cache.stamp+1;
            }
        }
        return cache.stamp-initial;
    }

    fn ak_mesh_section(mesh: &AkMesh, section: USize) -> AkMeshRange {
        if len(&mesh.ranges) == 0 { return AkMeshRange(0,len(&mesh.indices),0); }
        return mesh.ranges[section];
    }

    fn ak_mesh_sections(mesh: &AkMesh) -> USize {
        if len(&mesh.ranges) == 0 { return 1; }
        return len(&mesh.ranges);
    }

    fn ak_mesh_spread(v: F32, low: F32, extent: F32) -> U32 {
        if extent <= 0.000001 || !is_finite(extent) || !is_finite(v) { return 0; }
        let mut x: U32 = cast<U32>(floor(ak_geo_max_scalar(0.0,ak_geo_min_scalar(255.0,(v-low)/extent*256.0))));
        x = (x | (x << 16)) & U32(0x030000ff);
        x = (x | (x << 8)) & U32(0x0300f00f);
        x = (x | (x << 4)) & U32(0x030c30c3);
        return (x | (x << 2)) & U32(0x09249249);
    }

    // With no shared vertices, adjacency cannot build compact clusters. Stable
    // Morton order groups nearby triangles without crossing a material boundary.
    fn ak_mesh_spatial(mesh: &mut AkMesh) -> Bool {
        let low: AkVec3 = mesh.bounds.minimum;
        let size: AkVec3 = ak_geo_size(mesh.bounds);
        let mut changed: Bool = false;
        let mut keys: Buffer<U32> = buffer<U32>(0);
        let mut faces: Buffer<U32> = buffer<U32>(0);
        let mut temp: Buffer<U32> = buffer<U32>(0);
        let mut result: Buffer<U32> = buffer<U32>(0);
        for j in 0..ak_mesh_sections(&*mesh) {
            let span: AkMeshRange = ak_mesh_section(&*mesh,j);
            let n: USize = span.count/3;
            if n < 64 { continue; }
            resize(&mut keys,n); resize(&mut faces,n); resize(&mut temp,n);
            for i in 0..n {
                let mut p: AkVec3 = zero<AkVec3>();
                for k in 0..3 {
                    let v: USize = cast<USize>(mesh.indices[span.first+i*3+k]);
                    p = ak_geo_add(p,ak_geo_scale(mesh.vertices[v].position,0.3333333333333333));
                }
                keys[i] = ak_mesh_spread(p.x,low.x,size.x) | (ak_mesh_spread(p.y,low.y,size.y) << 1) |
                    (ak_mesh_spread(p.z,low.z,size.z) << 2);
                faces[i] = cast<U32>(i);
            }
            for pass_ in 0..3 {
                let shift: U32 = cast<U32>(pass_*8);
                let mut offsets: Array<USize,256> = zero<Array<USize,256>>();
                for i in 0..n {
                    let bin: USize = cast<USize>((keys[i] >> shift) & U32(255));
                    offsets[bin] = offsets[bin]+1;
                }
                let mut start: USize = 0;
                for i in 0..256 {
                    let count: USize = offsets[i]; offsets[i] = start; start = start+count;
                }
                for i in 0..n {
                    let face: USize = cast<USize>(faces[i]);
                    let bin: USize = cast<USize>((keys[face] >> shift) & U32(255));
                    temp[offsets[bin]] = faces[i]; offsets[bin] = offsets[bin]+1;
                }
                let saved: Buffer<U32> = move faces;
                faces = move temp; temp = move saved;
            }
            resize(&mut result,span.count);
            for i in 0..n {
                let face: USize = cast<USize>(faces[i]);
                if face != i { changed = true; }
                for k in 0..3 { result[i*3+k] = mesh.indices[span.first+face*3+k]; }
            }
            for i in 0..span.count { mesh.indices[span.first+i] = result[i]; }
        }
        return changed;
    }

    // Consume each incident edge once. Restart at the next source triangle for disconnected islands.
    fn ak_mesh_reorder(mesh: &mut AkMesh) -> Bool {
        let n: USize = len(&mesh.vertices);
        let count: USize = len(&mesh.indices);
        if count <= 96 || n <= 32 { return false; }
        if count == n && count >= 192 { return ak_mesh_spatial(mesh); }
        let mut changed: Bool = false;
        let mut heads: Buffer<U32> = buffer<U32>(n);
        let mut links: Buffer<U32> = buffer<U32>(count);
        let mut done: Buffer<U8> = buffer<U8>(count/3);
        let mut frontier: Buffer<U32> = buffer<U32>(0);
        let mut order: Buffer<U32> = buffer<U32>(0);
        let mut cache: AkVertexCache = AkVertexCache(0,buffer<USize>(n));
        let sections: USize = ak_mesh_sections(&*mesh);
        for section in 0..sections {
            let range: AkMeshRange = ak_mesh_section(&*mesh,section);
            if range.count <= 96 { continue; }
            let end: USize = range.first+range.count;
            let mut k: USize = end;
            while k > range.first {
                k = k-1;
                let v: USize = cast<USize>(mesh.indices[k]);
                links[k] = heads[v];
                heads[v] = cast<U32>(k+1);
            }
            resize(&mut order,0);
            resize(&mut frontier,0);
            let mut seed: USize = range.first;
            let mut read: USize = 0;
            while len(&order) < range.count {
                if read == len(&frontier) {
                    while seed < end && done[seed/3] != 0 { seed = seed+3; }
                    if seed == end { break; }
                    push(&mut frontier,mesh.indices[seed]);
                }
                let v: USize = cast<USize>(frontier[read]);
                read = read+1;
                let mut edge: U32 = heads[v];
                heads[v] = 0;
                while edge != 0 {
                    let at: USize = cast<USize>(edge)-1;
                    edge = links[at];
                    let face: USize = at/3;
                    if done[face] != 0 { continue; }
                    done[face] = 1;
                    for corner in 0..3 {
                        let id: U32 = mesh.indices[face*3+corner];
                        push(&mut order,id);
                        if heads[cast<USize>(id)] != 0 { push(&mut frontier,id); }
                    }
                }
            }
            for i in range.first..end { heads[cast<USize>(mesh.indices[i])] = 0; }
            if len(&order) != range.count { continue; }
            let original: USize = ak_mesh_misses(&mut cache,&mesh.indices,range.first,end);
            if ak_mesh_misses(&mut cache,&order,0,range.count) >= original { continue; }
            for i in 0..range.count { mesh.indices[range.first+i] = order[i]; }
            changed = true;
        }
        return changed;
    }

    fn ak_mesh_fetch_order(mesh: &mut AkMesh) -> Unit {
        let mut other: Buffer<U32> = buffer<U32>(0);
        ak_mesh_fetch_pair(mesh,&mut other);
    }

    fn ak_mesh_remap_levels(mesh: &mut AkMesh, remap: &Buffer<U32>) -> Unit {
        for i in 0..len(&mesh.levels) {
            for j in 0..len(&mesh.levels[i].indices) {
                let old: USize = cast<USize>(mesh.levels[i].indices[j]);
                mesh.levels[i].indices[j] = remap[old]-1;
            }
        }
    }

    fn ak_mesh_fetch_pair(mesh: &mut AkMesh, other: &mut Buffer<U32>) -> Unit {
        let mut remap: Buffer<U32> = buffer<U32>(len(&mesh.vertices));
        let mut vertices: Buffer<AkMeshVertex> = buffer<AkMeshVertex>(0);
        for i in 0..len(&mesh.indices) {
            let v: USize = cast<USize>(mesh.indices[i]);
            if remap[v] == 0 {
                push(&mut vertices,mesh.vertices[v]);
                remap[v] = cast<U32>(len(&vertices));
            }
            mesh.indices[i] = remap[v]-1;
        }
        for i in 0..len(other) { other[i] = remap[cast<USize>(other[i])]-1; }
        ak_mesh_remap_levels(mesh,&remap);
        mesh.vertices = move vertices;
    }

    fn ak_mesh_partition(mesh: &mut AkMesh) -> Unit {
        resize(&mut mesh.meshlets,0);
        let mut stamps: Buffer<U32> = buffer<U32>(len(&mesh.vertices));
        let sections: USize = ak_mesh_sections(&*mesh);
        let mut group: U32 = 0;
        for section in 0..sections {
            let range: AkMeshRange = ak_mesh_section(&*mesh,section);
            let end: USize = range.first+range.count;
            let mut start: USize = range.first;
            while start < end {
                group = group+1;
                let mut cluster: AkMeshlet = AkMeshlet(start,0,0,section,ak_geo_empty_aabb());
                while start < end && cluster.count < 288 {
                    let a: USize = cast<USize>(mesh.indices[start]);
                    let b: USize = cast<USize>(mesh.indices[start+1]);
                    let c: USize = cast<USize>(mesh.indices[start+2]);
                    let mut extra: USize = 0;
                    if stamps[a] != group { extra = extra+1; }
                    if b != a && stamps[b] != group { extra = extra+1; }
                    if c != a && c != b && stamps[c] != group { extra = extra+1; }
                    if cluster.vertices+extra > 64 { break; }
                    for corner in 0..3 {
                        let v: USize = cast<USize>(mesh.indices[start+corner]);
                        if stamps[v] != group {
                            stamps[v] = group;
                            cluster.bounds = ak_geo_expand(cluster.bounds,mesh.vertices[v].position);
                        }
                    }
                    cluster.vertices = cluster.vertices+extra;
                    cluster.count = cluster.count+3;
                    start = start+3;
                }
                push(&mut mesh.meshlets,cluster);
            }
        }
    }

    fn ak_stream_choose_order(mesh: &mut AkMesh, order: &mut AkMeshOrder, original: Bool) -> Unit {
        // Materials are bound after geometry import. Every LOD uses the
        // same section order but the library slots are local to this load.
        for level in 0..len(&mesh.levels) {
            if len(&mesh.levels[level].ranges) != len(&mesh.ranges) { continue; }
            for j in 0..len(&mesh.ranges) { mesh.levels[level].ranges[j].material = mesh.ranges[j].material; }
        }
        if original == order.original || len(&order.indices) == 0 { return; }
        let indices: Buffer<U32> = move mesh.indices;
        let clusters: Buffer<AkMeshlet> = move mesh.meshlets;
        mesh.indices = move order.indices;
        mesh.meshlets = move order.meshlets;
        order.indices = move indices;
        order.meshlets = move clusters;
        order.original = original;
    }

    fn ak_mesh_prepare(library: &mut AkMeshLibrary) -> Bool {
        let mut orders: Buffer<AkMeshOrder> = buffer<AkMeshOrder>(0);
        return ak_mesh_prepare_orders(library,&mut orders);
    }

    fn ak_mesh_prepare_orders(library: &mut AkMeshLibrary, orders: &mut Buffer<AkMeshOrder>) -> Bool {
        let count: USize = len(&library.meshes);
        let material_count: USize = len(&library.materials);
        let mut ordered: Buffer<U8> = buffer<U8>(count);
        for i in 0..len(&library.bindings) {
            let binding: AkMeshBinding = library.bindings[i];
            if binding.mesh >= count || binding.material >= material_count { return false; }
            if ak_material_blends(library.materials[binding.material].surface) { ordered[binding.mesh] = 1; }
        }
        for i in 1..count {
            if !ak_mesh_validate(&library.meshes[i],material_count) { return false; }
            for j in 0..len(&library.meshes[i].ranges) {
                let material: USize = library.meshes[i].ranges[j].material;
                if ak_material_blends(library.materials[material].surface) { ordered[i] = 1; }
            }
        }
        for i in 1..count {
            if i < len(orders) && (*orders)[i].prepared {
                ak_stream_choose_order(&mut library.meshes[i],&mut (*orders)[i],ordered[i] != 0);
                continue;
            }
            // Terrain already owns spatial index ranges and shared grid IDs.
            if len(&library.meshes[i].rig.weights) != 0 || len(&library.meshes[i].patches) != 0 { continue; }
            if library.meshes[i].canopy.key != 0 { ak_mesh_partition(&mut library.meshes[i]); continue; }
            ak_mesh_weld(&mut library.meshes[i]);
            if ordered[i] == 0 && ak_mesh_reorder(&mut library.meshes[i]) {
                ak_mesh_fetch_order(&mut library.meshes[i]);
            }
            ak_mesh_partition(&mut library.meshes[i]);
        }
        return true;
    }

    fn ak_mesh_visible(mesh: &AkMesh, frustum: AkFrustum, model_view: AkMat4) -> AkMeshSubset {
        let mut subset: AkMeshSubset = zero<AkMeshSubset>();
        let count: USize = len(&mesh.meshlets);
        if count <= 1 || ak_vis_classify(frustum,ak_transform_aabb(model_view,mesh.bounds)) == 2 { return move subset; }
        let mut visible: Buffer<U8> = buffer<U8>(count);
        let mut kept: USize = 0;
        for i in 0..count {
            let bounds: AkAabb = ak_transform_aabb(model_view,mesh.meshlets[i].bounds);
            if ak_vis_classify(frustum,bounds) != 0 {
                visible[i] = 1;
                kept = kept+mesh.meshlets[i].count;
            }
        }
        if kept == len(&mesh.indices) { return move subset; }
        subset.filtered = true;
        if kept == 0 { return move subset; }
        let mut lookup: Buffer<U32> = buffer<U32>(len(&mesh.vertices));
        let mut previous: USize = len(&mesh.ranges);
        {
            let dst: &mut AkMesh = &mut subset.data_;
            dst.bounds = ak_geo_empty_aabb();
            for i in 0..count {
                if visible[i] == 0 { continue; }
                let part: AkMeshlet = mesh.meshlets[i];
                let base: USize = len(&dst.indices);
                if len(&mesh.ranges) != 0 {
                    if previous != part.section {
                        push(&mut dst.ranges,AkMeshRange(base,0,mesh.ranges[part.section].material));
                        previous = part.section;
                    }
                    let j: USize = len(&dst.ranges)-1;
                    dst.ranges[j].count = dst.ranges[j].count+part.count;
                }
                dst.bounds = ak_geo_union(dst.bounds,part.bounds);
                for k in part.first..part.first+part.count {
                    let src: USize = cast<USize>(mesh.indices[k]);
                    if lookup[src] == 0 {
                        push(&mut dst.vertices,mesh.vertices[src]);
                        lookup[src] = cast<U32>(len(&dst.vertices));
                    }
                    push(&mut dst.indices,lookup[src]-1);
                }
            }
        }
        return move subset;
    }
}
