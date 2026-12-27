module ak.pathfinding
import ak.navmesh

native {
    record AkNavHit repr(C) { poly: USize; point: AkVec3; distance: F32; }
    record AkRoute repr(C) {
        tiles: Buffer<AkNavStamp>; epoch: U64; partial: Bool; method: U32;
        points: Buffer<AkVec3>; cursor: USize; status: U32; expanded: USize; cost: F32; length: F32;
    }
    record AkSearchNode repr(C) {
        stamp: U64; parent: USize; edge: USize; heap: USize; g: F32; f: F32; closed: Bool;
    }
    record AkSearch repr(C) {
        nodes: Buffer<AkSearchNode>; heap: Buffer<USize>; corridor: Buffer<USize>; stamp: U64;
        queries: U64; expanded: U64; failed: U64; flat: U64; fallback: U64; samples: U64; bridges: U64;
        hpa: AkHpaCache; flow: AkFlowCache; front: AkNavFront;
        quota: USize; issued: USize; bypass: Bool; held: Bool;
    }

    fn ak_nav_ground(m: &AkNavMesh, pos: AkVec3) -> AkNavHit {
        let mut hit: AkNavHit = zero<AkNavHit>();
        if (m.side == 0 && len(&m.spans) == 0) || !ak_geo_vec_finite(pos) { return hit; }
        let size: F32 = m.profile.cell;
        if abs(pos.x) > size*4000001.0 || abs(pos.z) > size*4000001.0 { return hit; }
        let x: I32 = cast<I32>(floor(pos.x/size)); let z: I32 = cast<I32>(floor(pos.z/size));
        if m.side != 0 {
            let at: USize = ak_tile_find(m,ak_tile_div(x,m.side),ak_tile_div(z,m.side));
            if at == 0 { return hit; }
            let t: &AkNavTile = &m.tiles[at-1];
            if t.dirty { return hit; }
            let mut k: USize = ak_tile_head(t,x,z);
            while k != 0 {
                let s: AkNavSpan = t.spans[k-1]; k = s.next;
                if s.x != x || s.z != z || s.poly == 0 { continue; }
                let poly: USize = t.base+s.poly;
                let y: F32 = ak_nav_surface_y(m.polys[poly-1],pos.x,pos.z);
                let d: F32 = abs(y-pos.y);
                if hit.poly == 0 || d < hit.distance { hit = AkNavHit(poly,AkVec3(pos.x,y,pos.z),d); }
            }
            return hit;
        }
        let mut i: USize = ak_nav_head(m,x,z);
        while i != 0 {
            let s: AkNavSpan = m.spans[i-1]; i = s.next;
            if s.x != x || s.z != z || s.poly == 0 { continue; }
            let y: F32 = ak_nav_surface_y(m.polys[s.poly-1],pos.x,pos.z);
            let d: F32 = abs(y-pos.y);
            if hit.poly == 0 || d < hit.distance { hit = AkNavHit(s.poly,AkVec3(pos.x,y,pos.z),d); }
        }
        return hit;
    }
    fn ak_nav_nearest(hit: &mut AkNavHit, p: AkNavPoly, id: USize, pos: AkVec3, limit: F32) -> Unit {
        let x: F32 = ak_math_clamp(pos.x,p.center.x-p.half_x,p.center.x+p.half_x);
        let z: F32 = ak_math_clamp(pos.z,p.center.z-p.half_z,p.center.z+p.half_z);
        if abs(pos.x-x) > limit || abs(pos.z-z) > limit { return; }
        let q: AkVec3 = AkVec3(x,ak_nav_surface_y(p,x,z),z);
        let d: F32 = ak_geo_length_squared(ak_geo_subtract(q,pos));
        if d <= limit*limit && (hit.poly == 0 || d < hit.distance || (d == hit.distance && id < hit.poly)) {
            *hit = AkNavHit(id,q,d);
        }
    }
    fn ak_nav_project(m: &AkNavMesh, pos: AkVec3, limit: F32) -> AkNavHit {
        let mut hit: AkNavHit = zero<AkNavHit>();
        if len(&m.polys) == 0 || !ak_geo_vec_finite(pos) || !is_finite(limit) || limit < 0.0 { return hit; }
        let direct: AkNavHit = ak_nav_ground(m,pos);
        if direct.poly != 0 && direct.distance <= limit { return direct; }
        let size: F32 = m.profile.cell;
        if abs(pos.x) > size*4000001.0+limit || abs(pos.z) > size*4000001.0+limit { return hit; }
        let radius: I32 = cast<I32>(floor(ak_pc_min(limit/size,64.0)))+1;
        let side: USize = cast<USize>(radius*2+1);
        if m.side != 0 {
            let a: AkNavKey = ak_tile_key(m,AkVec3(pos.x-limit,0.0,pos.z-limit));
            let b: AkNavKey = ak_tile_key(m,AkVec3(pos.x+limit,0.0,pos.z+limit));
            let w: USize = cast<USize>(b.x-a.x+1); let h: USize = cast<USize>(b.z-a.z+1);
            let mut total: USize = w*h;
            let scan: Bool = total > len(&m.tiles);
            if scan { total = len(&m.tiles); }
            for k in 0..total {
                let mut at: USize = k+1;
                if !scan { at = ak_tile_find(m,a.x+cast<I32>(k%w),a.z+cast<I32>(k/w)); }
                if at == 0 { continue; }
                let t: &AkNavTile = &m.tiles[at-1];
                if t.dirty || t.x < a.x || t.x > b.x || t.z < a.z || t.z > b.z { continue; }
                for j in 0..len(&t.polys) {
                    ak_nav_nearest(&mut hit,t.polys[j],t.base+j+1,pos,limit);
                }
            }
        } else if radius <= 64 && side*side < len(&m.polys) {
            let x0: I32 = cast<I32>(floor(pos.x/size))-radius;
            let z0: I32 = cast<I32>(floor(pos.z/size))-radius;
            for j in 0..side {
                for i in 0..side {
                    let x: I32 = x0+cast<I32>(i); let z: I32 = z0+cast<I32>(j);
                    let mut k: USize = ak_nav_head(m,x,z);
                    while k != 0 {
                        let s: AkNavSpan = m.spans[k-1]; k = s.next;
                        if s.x != x || s.z != z || s.poly == 0 || s.poly == hit.poly { continue; }
                        ak_nav_nearest(&mut hit,m.polys[s.poly-1],s.poly,pos,limit);
                    }
                }
            }
        } else {
            for i in 0..len(&m.polys) { ak_nav_nearest(&mut hit,m.polys[i],i+1,pos,limit); }
        }
        if hit.poly != 0 { hit.distance = sqrt(hit.distance); }
        return hit;
    }
    fn ak_search_before(q: &AkSearch, a: USize, b: USize) -> Bool {
        let x: AkSearchNode = q.nodes[a]; let y: AkSearchNode = q.nodes[b];
        if x.f != y.f { return x.f < y.f; }
        if x.g != y.g { return x.g > y.g; }
        return a < b;
    }
    fn ak_search_push(q: &mut AkSearch, key: USize) -> Unit {
        let mut k: USize = q.nodes[key].heap;
        if k == 0 { push(&mut q.heap,key); k = len(&q.heap); }
        while k > 1 {
            let p: USize = q.heap[k/2-1];
            if !ak_search_before(&*q,key,p) { break; }
            q.heap[k-1] = p; q.nodes[p].heap = k; k = k/2;
        }
        q.heap[k-1] = key; q.nodes[key].heap = k;
    }
    fn ak_search_pop(q: &mut AkSearch) -> USize {
        let first: USize = q.heap[0];
        let count: USize = len(&q.heap)-1;
        let last: USize = q.heap[count];
        resize(&mut q.heap,count);
        q.nodes[first].heap = 0; q.nodes[first].closed = true;
        if count == 0 { return first; }
        let mut k: USize = 1;
        while k*2 <= count {
            let mut j: USize = k*2;
            if j < count && ak_search_before(&*q,q.heap[j],q.heap[j-1]) { j = j+1; }
            let child: USize = q.heap[j-1];
            if !ak_search_before(&*q,child,last) { break; }
            q.heap[k-1] = child; q.nodes[child].heap = k; k = j;
        }
        q.heap[k-1] = last; q.nodes[last].heap = k;
        return first;
    }

    fn ak_nav_equal(a: AkVec3, b: AkVec3) -> Bool {
        return abs(a.x-b.x) < 0.00001 && abs(a.z-b.z) < 0.00001;
    }
    fn ak_route_point(route: &mut AkRoute, p: AkVec3) -> Unit {
        let n: USize = len(&route.points);
        if n > 0 {
            let prev: AkVec3 = route.points[n-1];
            if ak_nav_equal(prev,p) { route.points[n-1] = p; return; }
            route.length = route.length+ak_geo_length(ak_geo_subtract(prev,p));
        }
        push(&mut route.points,p);
    }

    // Portals run from right to left in XZ. The corridor was collected from goal to start.
    fn ak_nav_funnel(m: &AkNavMesh, path: &Buffer<USize>, start: AkVec3, goal: AkVec3, route: &mut AkRoute) -> Bool {
        let count: USize = len(path);
        let mut apex: AkVec3 = start; let mut l: AkVec3 = start; let mut r: AkVec3 = start;
        let mut left: USize = 0; let mut right: USize = 0; let mut i: USize = 0;
        let mut visits: USize = 0;
        ak_route_point(route,start);
        while i <= count {
            visits = visits+1;
            if visits > 32*count+32 { return false; }
            let mut a: AkVec3 = goal; let mut b: AkVec3 = goal;
            if i < count {
                let edge: AkNavPortal = m.edges[path[count-1-i]-1];
                a = edge.left; b = edge.right;
            }
            if ak_nav_cross(apex,r,b) >= 0.0 {
                if ak_nav_equal(apex,r) || ak_nav_cross(apex,l,b) <= 0.0 { r = b; right = i; }
                else {
                    ak_route_point(route,l); apex = l; r = apex; right = left; i = left+1; continue;
                }
            }
            if ak_nav_cross(apex,l,a) <= 0.0 {
                if ak_nav_equal(apex,l) || ak_nav_cross(apex,r,a) >= 0.0 { l = a; left = i; }
                else {
                    ak_route_point(route,r); apex = r; l = apex; left = right; i = right+1; continue;
                }
            }
            i = i+1;
        }
        ak_route_point(route,goal);
        return true;
    }

    // Directed portal IDs are one-based, search slots zero-based. The integration
    // and abstract graphs must use the same crossing cost as polygon A*.
    fn ak_nav_edge_cost(m: &AkNavMesh, from_: USize, via: USize) -> F32 {
        let p: AkNavPortal = m.edges[via-1];
        let a: AkNavPoly = m.polys[from_]; let b: AkNavPoly = m.polys[p.to-1];
        let mid: AkVec3 = ak_geo_scale(ak_geo_add(p.left,p.right),0.5);
        return ak_geo_length(ak_geo_subtract(mid,a.center))*a.cost+
            ak_geo_length(ak_geo_subtract(mid,b.center))*b.cost;
    }

    fn ak_nav_search(m: &AkNavMesh, q: &mut AkSearch, start: AkNavHit, goal: AkNavHit, route: &mut AkRoute) -> U32 {
        if start.poly == 0 { return 2; }
        if goal.poly == 0 { return 3; }
        let source: USize = start.poly-1; let target: USize = goal.poly-1;
        if m.polys[source].region != m.polys[target].region { return 4; }
        if source == target {
            ak_route_point(route,start.point); ak_route_point(route,goal.point);
            route.cost = route.length*m.polys[source].cost; return 1;
        }
        let n: USize = len(&m.polys);
        if len(&q.nodes) < n { resize(&mut q.nodes,n); }
        resize(&mut q.heap,0); resize(&mut q.corridor,0);
        q.stamp = wrapping_add(q.stamp,U64(1));
        if q.stamp == 0 { q.nodes = buffer<AkSearchNode>(n); q.stamp = 1; }
        let end: AkVec3 = m.polys[target].center;
        q.nodes[source] = AkSearchNode(q.stamp,0,0,0,0.0,0.0,false);
        ak_search_push(q,source);
        while len(&q.heap) > 0 {
            let key: USize = ak_search_pop(q);
            route.expanded = route.expanded+1;
            if key == target {
                route.cost = q.nodes[key].g;
                let mut k: USize = key;
                while k != source {
                    if len(&q.corridor) >= n { return 5; }
                    push(&mut q.corridor,q.nodes[k].edge); k = q.nodes[k].parent;
                }
                if !ak_nav_funnel(m,&q.corridor,start.point,goal.point,route) { return 5; }
                return 1;
            }
            let poly: AkNavPoly = m.polys[key];
            let mut edge: USize = poly.first;
            while edge != 0 {
                let via: USize = edge;
                let portal: AkNavPortal = m.edges[edge-1]; edge = portal.next;
                let j: USize = portal.to-1;
                let seen: Bool = q.nodes[j].stamp == q.stamp;
                if seen && q.nodes[j].closed { continue; }
                let next: AkNavPoly = m.polys[j];
                let mid: AkVec3 = ak_geo_scale(ak_geo_add(portal.left,portal.right),0.5);
                let g: F32 = q.nodes[key].g+ak_geo_length(ak_geo_subtract(mid,poly.center))*poly.cost+
                    ak_geo_length(ak_geo_subtract(mid,next.center))*next.cost;
                if seen && g >= q.nodes[j].g { continue; }
                let mut slot: USize = 0; if seen { slot = q.nodes[j].heap; }
                let h: F32 = ak_geo_length(ak_geo_subtract(end,next.center));
                q.nodes[j] = AkSearchNode(q.stamp,key,via,slot,g,g+h,false);
                ak_search_push(q,j);
            }
        }
        return 4;
    }

    // HPA* clusters are the resident tiles. Keep all incident polygons of a
    // seam as separate entrances, including disjoint layers at the same XZ.
    // A cached tree is tile-local: packing the live graph into another order
    // changes neither its distances nor its predecessor portal indices.
    record AkHpaCluster repr(C) { edge_base: USize; first: USize; gates: USize; }
    record AkHpaStep repr(C) { parent: U32; edge: U32; cost: F32; }
    record AkHpaTree repr(C) {
        version: U64; root: USize; next: USize; steps: Buffer<AkHpaStep>;
    }
    record AkHpaCache repr(C) {
        identity: U64; epoch: U64; clusters: Buffer<AkHpaCluster>; next: Buffer<USize>;
        rows: Buffer<AkHpaTree>; buckets: Buffer<USize>; first: USize; count: USize; used: USize;
        scratch: Buffer<AkSearchNode>; heap: Buffer<USize>; serial: U64;
        searches: U64; expanded: U64; builds: U64; hits: U64; refined: U64;
        publications: U64; local_expanded: U64;
    }

    fn ak_hpa_publish(m: &AkNavMesh, h: &mut AkHpaCache) -> Unit {
        if h.identity == m.identity && h.epoch == m.epoch && len(&h.clusters) != 0 { return; }
        if h.identity != m.identity {
            resize(&mut h.rows,0); resize(&mut h.buckets,0);
            h.first = 0; h.count = 0; h.used = 0; h.identity = m.identity;
        }
        // Clear only the old entrance chains rather than scanning every polygon.
        for i in 0..len(&h.clusters) {
            let mut gate: USize = h.clusters[i].first;
            while gate != 0 {
                let key: USize = gate-1;
                gate = h.next[key]-1; h.next[key] = 0;
            }
        }
        if len(&h.next) < len(&m.polys) { resize(&mut h.next,len(&m.polys)); }
        resize(&mut h.clusters,len(&m.tiles));
        let mut edges: USize = 0;
        for i in 0..len(&m.tiles) {
            h.clusters[i] = AkHpaCluster(edges,0,0);
            if !m.tiles[i].dirty { edges = edges+len(&m.tiles[i].edges); }
        }
        // ak_tile_publish places all directed inter-tile portals after local edges.
        for i in edges..len(&m.edges) {
            let key: USize = m.edges[i].to-1;
            if h.next[key] != 0 { continue; }
            let tile: USize = m.poly_tiles[key];
            h.next[key] = h.clusters[tile].first+1;
            h.clusters[tile].first = key+1; h.clusters[tile].gates = h.clusters[tile].gates+1;
        }
        h.epoch = m.epoch; h.publications = h.publications+1;
    }

    fn ak_hpa_bucket(version: U64, key: USize) -> USize {
        let v: U64 = version ^ (version >> 20) ^ (version >> 40);
        return cast<USize>(wrapping_mul(v,U64(2654435761)) ^ (cast<U64>(key)*2246822519)) & USize(4095);
    }
    fn ak_hpa_retire(h: &mut AkHpaCache) -> Unit {
        let old: USize = h.first;
        let key: USize = ak_hpa_bucket(h.rows[old].version,h.rows[old].root);
        let mut link: USize = h.buckets[key];
        let tail: USize = h.rows[old].next;
        if link == old+1 { h.buckets[key] = tail; }
        else {
            while h.rows[link-1].next != old+1 { link = h.rows[link-1].next; }
            h.rows[link-1].next = tail;
        }
        h.used = h.used-len(&h.rows[old].steps);
        h.rows[old] = zero<AkHpaTree>();
        h.first = (old+1)%4096; h.count = h.count-1;
    }
    fn ak_hpa_scratch(h: &mut AkHpaCache) -> Buffer<AkSearchNode> { return move h.scratch; }
    fn ak_hpa_heap(h: &mut AkHpaCache) -> Buffer<USize> { return move h.heap; }

    // Lazy single-source Dijkstra inside one cluster. Unlike an undirected
    // shortcut, this preserves the landing height and cost of each portal.
    fn ak_hpa_tree(m: &AkNavMesh, h: &mut AkHpaCache, tile: USize, root: USize, refining: Bool) -> USize {
        let t: &AkNavTile = &m.tiles[tile];
        let bucket: USize = ak_hpa_bucket(t.version,root);
        if len(&h.buckets) == 0 { resize(&mut h.buckets,4096); }
        let mut link: USize = h.buckets[bucket];
        while link != 0 {
            let row: &AkHpaTree = &h.rows[link-1];
            if row.version == t.version && row.root == root {
                if !refining { h.hits = h.hits+1; }
                return link-1;
            }
            link = row.next;
        }
        let count: USize = len(&t.polys);
        // Keep at most 12 MiB of predecessor cells, even on densely split meshes.
        while h.count >= 4096 || h.used+count > 1048576 { ak_hpa_retire(h); }
        let index: USize = (h.first+h.count)%4096;
        let mut work: AkSearch = zero<AkSearch>();
        work.nodes = ak_hpa_scratch(h); work.heap = ak_hpa_heap(h);
        if len(&work.nodes) < count { resize(&mut work.nodes,count); }
        h.serial = wrapping_add(h.serial,U64(1));
        if h.serial == 0 { work.nodes = buffer<AkSearchNode>(count); h.serial = 1; }
        let stamp: U64 = h.serial;
        let offset: USize = h.clusters[tile].edge_base;
        work.nodes[root] = AkSearchNode(stamp,0,0,0,0.0,0.0,false);
        ak_search_push(&mut work,root);
        while len(&work.heap) != 0 {
            let key: USize = ak_search_pop(&mut work);
            h.local_expanded = h.local_expanded+1;
            let mut edge: USize = t.polys[key].first;
            while edge != 0 {
                let via: USize = edge; let portal: AkNavPortal = t.edges[via-1]; edge = portal.next;
                let next: USize = portal.to-1;
                let prev: AkSearchNode = work.nodes[next];
                let known: Bool = prev.stamp == stamp;
                if known && prev.closed { continue; }
                let cost: F32 = work.nodes[key].g+ak_nav_edge_cost(m,t.base+key,offset+via);
                if known && prev.g <= cost { continue; }
                let mut slot: USize = 0;
                if known { slot = prev.heap; }
                work.nodes[next] = AkSearchNode(stamp,key,via,slot,cost,cost,false);
                ak_search_push(&mut work,next);
            }
        }
        let mut tree: AkHpaTree = zero<AkHpaTree>();
        tree.version = t.version; tree.root = root; tree.next = h.buckets[bucket];
        tree.steps = buffer<AkHpaStep>(count);
        for i in 0..count {
            let item: AkSearchNode = work.nodes[i];
            if item.stamp == stamp { tree.steps[i] = AkHpaStep(cast<U32>(item.parent),cast<U32>(item.edge),item.g); }
            else { tree.steps[i].cost = -1.0; }
        }
        h.scratch = move work.nodes; h.heap = move work.heap;
        if index == len(&h.rows) { push(&mut h.rows,move tree); }
        else { h.rows[index] = move tree; }
        h.buckets[bucket] = index+1;
        h.builds = h.builds+1; h.count = h.count+1; h.used = h.used+count;
        return index;
    }

    fn ak_hpa_relax(m: &AkNavMesh, q: &mut AkSearch, key: USize, next: USize, edge: USize,
        cost: F32, end: AkVec3) -> Unit {
        let prev: AkSearchNode = q.nodes[next];
        let known: Bool = prev.stamp == q.stamp;
        if known && prev.closed { return; }
        let g: F32 = q.nodes[key].g+cost;
        if known && g >= prev.g { return; }
        let mut slot: USize = 0;
        if known { slot = prev.heap; }
        let h: F32 = ak_geo_length(ak_geo_subtract(end,m.polys[next].center));
        q.nodes[next] = AkSearchNode(q.stamp,key,edge,slot,g,g+h,false);
        ak_search_push(q,next);
    }

    // Expand only the selected abstract links into the original directed
    // corridor. Even an evicted tree can be rebuilt from the same tile version.
    fn ak_hpa_refine(m: &AkNavMesh, q: &mut AkSearch, source: USize, target: USize) -> Bool {
        let mut key: USize = target;
        let limit: USize = len(&m.polys);
        while key != source {
            let item: AkSearchNode = q.nodes[key];
            if item.stamp != q.stamp || item.parent == key || len(&q.corridor) >= limit { return false; }
            if item.edge != 0 { push(&mut q.corridor,item.edge); }
            else {
                let tile: USize = m.poly_tiles[key];
                let base: USize = m.tiles[tile].base;
                let local: USize = item.parent-base;
                let idx: USize = ak_hpa_tree(m,&mut q.hpa,tile,local,true);
                let mut k: USize = key-base;
                let offset: USize = q.hpa.clusters[tile].edge_base;
                while k != local {
                    let step: AkHpaStep = q.hpa.rows[idx].steps[k];
                    if step.edge == 0 || len(&q.corridor) >= limit { return false; }
                    push(&mut q.corridor,offset+cast<USize>(step.edge));
                    k = cast<USize>(step.parent);
                }
            }
            key = item.parent;
        }
        q.hpa.refined = q.hpa.refined+cast<U64>(len(&q.corridor));
        return true;
    }

    fn ak_hpa_search(m: &AkNavMesh, q: &mut AkSearch, start: AkNavHit, goal: AkNavHit, route: &mut AkRoute) -> U32 {
        if m.side == 0 || len(&m.poly_tiles) != len(&m.polys) { return 0; }
        if start.poly == 0 { return 2; }
        if goal.poly == 0 { return 3; }
        let source: USize = start.poly-1; let target: USize = goal.poly-1;
        if m.polys[source].region != m.polys[target].region { return 4; }
        if source == target { return 0; }
        ak_hpa_publish(m,&mut q.hpa);
        q.hpa.searches = q.hpa.searches+1;
        let n: USize = len(&m.polys);
        if len(&q.nodes) < n { resize(&mut q.nodes,n); }
        resize(&mut q.heap,0); resize(&mut q.corridor,0);
        q.stamp = wrapping_add(q.stamp,U64(1));
        if q.stamp == 0 { q.nodes = buffer<AkSearchNode>(n); q.stamp = 1; }
        let end: AkVec3 = m.polys[target].center;
        let last: USize = m.poly_tiles[target];
        q.nodes[source] = AkSearchNode(q.stamp,0,0,0,0.0,0.0,false);
        ak_search_push(q,source);
        while len(&q.heap) != 0 {
            let key: USize = ak_search_pop(q);
            route.expanded = route.expanded+1; q.hpa.expanded = q.hpa.expanded+1;
            if key == target {
                route.cost = q.nodes[target].g;
                if !ak_hpa_refine(m,q,source,target) { return 5; }
                if !ak_nav_funnel(m,&q.corridor,start.point,goal.point,route) { return 5; }
                return 1;
            }
            let tile: USize = m.poly_tiles[key];
            let cluster: AkHpaCluster = q.hpa.clusters[tile];
            let t: &AkNavTile = &m.tiles[tile];
            // If all polygons already touch a seam there is nothing to contract.
            let direct: Bool = cluster.gates == len(&t.polys);
            let mut edge: USize = m.polys[key].first;
            while edge != 0 {
                let via: USize = edge; let portal: AkNavPortal = m.edges[via-1]; edge = portal.next;
                let next: USize = portal.to-1;
                // Stitched portals precede the tile-local list on each polygon.
                if !direct && m.poly_tiles[next] == tile { break; }
                ak_hpa_relax(m,q,key,next,via,ak_nav_edge_cost(m,key,via),end);
            }
            if direct || (cluster.gates <= 1 && q.hpa.next[key] != 0 && tile != last) { continue; }
            let idx: USize = ak_hpa_tree(m,&mut q.hpa,tile,key-t.base,false);
            let mut gate: USize = cluster.first;
            while gate != 0 {
                let next: USize = gate-1; gate = q.hpa.next[next]-1;
                if next == key { continue; }
                let cost: F32 = q.hpa.rows[idx].steps[next-t.base].cost;
                if cost >= 0.0 { ak_hpa_relax(m,q,key,next,0,cost,end); }
            }
            // Attach a temporary goal without mutating persistent gate lists.
            if tile == last && q.hpa.next[target] == 0 {
                let cost: F32 = q.hpa.rows[idx].steps[target-t.base].cost;
                if cost >= 0.0 { ak_hpa_relax(m,q,key,target,0,cost,end); }
            }
        }
        return 4;
    }

    // A field is rooted at a polygon. All goals inside it share integration
    // distances, while the funnel and steering retain the precise goal point.
    record AkFlowCell repr(C) { cost: F32; via: U32; }
    record AkFlowField repr(C) { goal: USize; touched: U64; cells: Buffer<AkFlowCell>; }
    record AkFlowQueue repr(C) { ids: Buffer<U32>; slots: Buffer<U32>; count: USize; }
    record AkFlowCache repr(C) {
        identity: U64; epoch: U64; serial: U64; polys: USize; edges: USize; current: USize;
        fields: Buffer<AkFlowField>; queue: AkFlowQueue;
        builds: U64; hits: U64; expanded: U64; evicted: U64; uses: U64; bytes: U64;
    }

    fn ak_flow_before(cells: &Buffer<AkFlowCell>, a: USize, b: USize) -> Bool {
        let x: F32 = cells[a].cost; let y: F32 = cells[b].cost;
        return x < y || (x == y && a < b);
    }
    fn ak_flow_push(queue: &mut AkFlowQueue, cells: &Buffer<AkFlowCell>, key: USize) -> Unit {
        let mut slot: USize = cast<USize>(queue.slots[key]);
        if slot == 0 { queue.count = queue.count+1; slot = queue.count; }
        while slot > 1 {
            let parent: USize = cast<USize>(queue.ids[slot/2-1]);
            if !ak_flow_before(cells,key,parent) { break; }
            queue.ids[slot-1] = cast<U32>(parent); queue.slots[parent] = cast<U32>(slot);
            slot = slot/2;
        }
        queue.ids[slot-1] = cast<U32>(key); queue.slots[key] = cast<U32>(slot);
    }
    fn ak_flow_pop(queue: &mut AkFlowQueue, cells: &Buffer<AkFlowCell>) -> USize {
        let key: USize = cast<USize>(queue.ids[0]);
        queue.count = queue.count-1;
        queue.slots[key] = cast<U32>(len(cells)+1);
        if queue.count == 0 { return key; }
        let last: USize = cast<USize>(queue.ids[queue.count]);
        let mut slot: USize = 1;
        while slot*2 <= queue.count {
            let mut j: USize = slot*2;
            if j < queue.count && ak_flow_before(cells,cast<USize>(queue.ids[j]),cast<USize>(queue.ids[j-1])) { j = j+1; }
            let child: USize = cast<USize>(queue.ids[j-1]);
            if !ak_flow_before(cells,child,last) { break; }
            queue.ids[slot-1] = cast<U32>(child); queue.slots[child] = cast<U32>(slot);
            slot = j;
        }
        queue.ids[slot-1] = cast<U32>(last); queue.slots[last] = cast<U32>(slot);
        return key;
    }

    // Both the tile stitcher and original baker emit consecutive pairs.
    // Evaluate the forward half when expanding backwards. The twins may
    // have different Y values on a step or sloped surface.
    fn ak_flow_integrate(m: &AkNavMesh, field: &mut AkFlowField, queue: &mut AkFlowQueue, target: USize) -> USize {
        let n: USize = len(&m.polys);
        queue.count = 0;
        for i in 0..n { queue.slots[i] = 0; field.cells[i] = AkFlowCell(-1.0,0); }
        field.cells[target].cost = 0.0;
        ak_flow_push(queue,&field.cells,target);
        let mut count: USize = 0;
        while queue.count != 0 {
            let key: USize = ak_flow_pop(queue,&field.cells);
            count = count+1;
            let base: F32 = field.cells[key].cost;
            let mut edge: USize = m.polys[key].first;
            while edge != 0 {
                let mut via: USize = edge+1;
                if edge%2 == 0 { via = edge-1; }
                let p: AkNavPortal = m.edges[edge-1]; edge = p.next;
                if p.to == 0 || p.to > n || m.edges[via-1].to != key+1 { return 0; }
                let j: USize = p.to-1;
                if cast<USize>(queue.slots[j]) > n { continue; }
                let distance: F32 = base+ak_nav_edge_cost(m,j,via);
                if !is_finite(distance) || distance < base { return 0; }
                let old: AkFlowCell = field.cells[j];
                if old.cost >= 0.0 && distance >= old.cost {
                    if distance == old.cost && via < cast<USize>(old.via) { field.cells[j].via = cast<U32>(via); }
                    continue;
                }
                field.cells[j] = AkFlowCell(distance,cast<U32>(via));
                ak_flow_push(queue,&field.cells,j);
            }
        }
        return count;
    }

    fn ak_flow_lookup(m: &AkNavMesh, cache: &AkFlowCache, target: USize) -> USize {
        if target == 0 || cache.identity != m.identity || cache.epoch != m.epoch ||
            cache.polys != len(&m.polys) || cache.edges != len(&m.edges) { return 0; }
        if cache.current != 0 && cache.fields[cache.current-1].goal == target { return cache.current; }
        for i in 0..len(&cache.fields) { if cache.fields[i].goal == target { return i+1; } }
        return 0;
    }

    fn ak_flow_field_prepare(m: &AkNavMesh, cache: &mut AkFlowCache, goal: AkNavHit) -> Bool {
        let n: USize = len(&m.polys);
        if goal.poly == 0 || goal.poly > n || !ak_geo_vec_finite(goal.point) ||
            n > 4000000 || len(&m.edges) > 4294967294 || len(&m.edges)%2 != 0 { return false; }
        cache.serial = wrapping_add(cache.serial,U64(1));
        let found: USize = ak_flow_lookup(m,&*cache,goal.poly);
        if found != 0 {
            cache.current = found; cache.fields[found-1].touched = cache.serial;
            cache.hits = cache.hits+1;
            return true;
        }

        // At most 16 destination fields and 64 MiB total payload, including
        // reusable heap scratch. No entry is published until the flood ends.
        let scratch: U64 = cast<U64>(2*n*size_of<U32>());
        let bytes: U64 = cast<U64>(size_of<AkFlowField>()+n*size_of<AkFlowCell>());
        if cache.identity != m.identity || cache.epoch != m.epoch || cache.polys != n || cache.edges != len(&m.edges) {
            for i in 0..len(&cache.fields) {
                if cache.fields[i].goal != 0 { cache.evicted = cache.evicted+1; }
                cache.fields[i].goal = 0;
            }
            if cache.polys != n {
                cache.fields = buffer<AkFlowField>(0);
                cache.queue.ids = buffer<U32>(n); cache.queue.slots = buffer<U32>(n);
                resize(&mut cache.queue.ids,n); resize(&mut cache.queue.slots,n);
                cache.bytes = scratch;
            }
            cache.current = 0; cache.identity = m.identity; cache.epoch = m.epoch;
            cache.polys = n; cache.edges = len(&m.edges);
        }
        let mut at: USize = len(&cache.fields);
        for i in 0..len(&cache.fields) { if cache.fields[i].goal == 0 { at = i; break; } }
        if at == len(&cache.fields) {
            if at < 16 && cache.bytes+bytes <= 67108864 {
                let mut field: AkFlowField = zero<AkFlowField>();
                field.cells = buffer<AkFlowCell>(n); resize(&mut field.cells,n);
                push(&mut cache.fields,move field);
                cache.bytes = cache.bytes+bytes;
            } else {
                if at == 0 { return false; }
                at = 0;
                for i in 1..len(&cache.fields) {
                    if wrapping_sub(cache.serial,cache.fields[i].touched) >
                        wrapping_sub(cache.serial,cache.fields[at].touched) { at = i; }
                }
                cache.fields[at].goal = 0; cache.evicted = cache.evicted+1;
            }
        }
        let expanded: USize = ak_flow_integrate(m,&mut cache.fields[at],&mut cache.queue,goal.poly-1);
        if expanded == 0 { return false; }
        cache.fields[at].goal = goal.poly; cache.fields[at].touched = cache.serial;
        cache.current = at+1; cache.builds = cache.builds+1;
        cache.expanded = cache.expanded+cast<U64>(expanded);
        return true;
    }

    fn ak_flow_direction(point: AkVec3, target: AkVec3) -> AkVec3 {
        return ak_geo_normalize(AkVec3(target.x-point.x,0.0,target.z-point.z),zero<AkVec3>());
    }

    // Sample a continuous direction in the current convex polygon. Clip the
    // preferred heading to a short cone through the field's next openings.
    // Inset the ends to avoid balancing steering on a blocked cell corner.
    fn ak_flow_vector(m: &AkNavMesh, cache: &AkFlowCache, poly: USize, point: AkVec3, goal: AkNavHit) -> AkVec3 {
        let none: AkVec3 = zero<AkVec3>();
        if poly == 0 || poly > len(&m.polys) || !ak_geo_vec_finite(point) || !ak_geo_vec_finite(goal.point) { return none; }
        let at: USize = ak_flow_lookup(m,cache,goal.poly);
        if at == 0 { return none; }
        let field: &AkFlowField = &cache.fields[at-1];
        let mut current: USize = poly;
        let mut left: AkVec3 = point; let mut right: AkVec3 = point;
        for i in 0..6 {
            if current == goal.poly { break; }
            let via: USize = cast<USize>(field.cells[current-1].via);
            if via == 0 { return none; }
            let p: AkNavPortal = m.edges[via-1];
            let line: AkVec3 = ak_geo_subtract(p.left,p.right);
            let width: F32 = ak_geo_length(AkVec3(line.x,0.0,line.z));
            if width <= 0.000001 { return none; }
            let margin: AkVec3 = ak_geo_scale(line,ak_pc_min(0.1,0.10*m.profile.cell/width));
            let l: AkVec3 = ak_geo_subtract(p.left,margin);
            let r: AkVec3 = ak_geo_add(p.right,margin);
            if i == 0 {
                if abs(ak_nav_cross(point,l,r)) < 0.000001*width {
                    // On the edge line, approach the opening before crossing.
                    let a: AkVec3 = ak_geo_subtract(l,point); let b: AkVec3 = ak_geo_subtract(r,point);
                    if a.x*b.x+a.z*b.z > 0.0 { return ak_flow_direction(point,ak_geo_scale(ak_geo_add(l,r),0.5)); }
                    return ak_flow_direction(point,m.polys[p.to-1].center);
                }
                left = l; right = r;
            } else {
                if ak_nav_cross(point,left,r) > 0.0 { return ak_flow_direction(point,left); }
                if ak_nav_cross(point,right,l) < 0.0 { return ak_flow_direction(point,right); }
                if ak_nav_cross(point,left,l) < 0.0 { left = l; }
                if ak_nav_cross(point,right,r) > 0.0 { right = r; }
            }
            current = p.to;
        }
        let mut target: AkVec3 = m.polys[current-1].center;
        if current == goal.poly { target = goal.point; }
        if ak_nav_cross(point,left,target) > 0.0 { target = left; }
        else if ak_nav_cross(point,right,target) < 0.0 { target = right; }
        return ak_flow_direction(point,target);
    }

    fn ak_flow_search(m: &AkNavMesh, q: &mut AkSearch, start: AkNavHit, goal: AkNavHit, route: &mut AkRoute) -> U32 {
        if start.poly == 0 || start.poly > len(&m.polys) { return 2; }
        if goal.poly == 0 || goal.poly > len(&m.polys) { return 3; }
        if m.polys[start.poly-1].region != m.polys[goal.poly-1].region { return 4; }
        let before: U64 = q.flow.expanded;
        if !ak_flow_field_prepare(m,&mut q.flow,goal) { return 0; }
        route.expanded = cast<USize>(q.flow.expanded-before);
        let field: &AkFlowField = &q.flow.fields[q.flow.current-1];
        let mut current: USize = start.poly;
        route.cost = field.cells[current-1].cost;
        if route.cost < 0.0 { return 4; }
        resize(&mut q.corridor,0);
        while current != goal.poly {
            let via: USize = cast<USize>(field.cells[current-1].via);
            if via == 0 || len(&q.corridor) >= len(&m.polys) { return 5; }
            push(&mut q.corridor,via); current = m.edges[via-1].to;
        }
        let n: USize = len(&q.corridor);
        for i in 0..n/2 {
            let edge: USize = q.corridor[i];
            q.corridor[i] = q.corridor[n-1-i]; q.corridor[n-1-i] = edge;
        }
        if !ak_nav_funnel(m,&q.corridor,start.point,goal.point,route) { return 5; }
        if start.poly == goal.poly { route.cost = route.length*m.polys[start.poly-1].cost; }
        q.flow.uses = q.flow.uses+1;
        return 1;
    }

    // The abstract graph may have disconnected components simply because
    // the detour is cold. Route a request between their exposed boundaries.
    // Unknown tiles are traversable only in this request graph. Never feed an
    // optimistic edge to steering or mark the task reachable before baking.
    record AkNavGap repr(C) { key: AkNavKey; next: USize; exit_: Bool; }
    record AkNavFront repr(C) {
        buckets: Buffer<USize>; cells: Buffer<AkNavGap>; plan: Buffer<AkNavKey>;
        identity: U64; epoch: U64; start: USize; end_: USize;
    }
    fn ak_nav_gap(f: &mut AkNavFront, p: AkNavKey) -> USize {
        let hash: USize = ak_nav_hash(p.x,p.z,len(&f.buckets));
        let mut i: USize = f.buckets[hash];
        while i != 0 {
            if ak_tile_same(f.cells[i-1].key,p) { return i; }
            i = f.cells[i-1].next;
        }
        if len(&f.cells) >= len(&f.buckets) { return 0; }
        push(&mut f.cells,AkNavGap(p,f.buckets[hash],false));
        f.buckets[hash] = len(&f.cells);
        return f.buckets[hash];
    }
    fn ak_nav_cardinal(p: AkNavKey, side: USize) -> AkNavKey {
        if side == 0 { return AkNavKey(p.x-1,p.z); }
        if side == 1 { return AkNavKey(p.x+1,p.z); }
        if side == 2 { return AkNavKey(p.x,p.z-1); }
        return AkNavKey(p.x,p.z+1);
    }
    fn ak_nav_gap_open(q: &mut AkSearch, id: USize, parent: USize, cost: F32, goal: AkNavKey) -> Unit {
        let at: USize = id-1;
        if at >= len(&q.nodes) { resize(&mut q.nodes,at+1); }
        let mut heap: USize = 0;
        if q.nodes[at].stamp == q.stamp {
            if q.nodes[at].closed || q.nodes[at].g <= cost { return; }
            heap = q.nodes[at].heap;
        }
        let estimate: F32 = cast<F32>(ak_tile_distance(q.front.cells[at].key,goal));
        q.nodes[at] = AkSearchNode(q.stamp,parent,0,heap,cost,cost+estimate,false);
        ak_search_push(q,at);
    }

    fn ak_nav_bridge_plan(m: &AkNavMesh, q: &mut AkSearch, a: AkNavHit, b: AkNavHit) -> Unit {
        resize(&mut q.front.plan,0); resize(&mut q.front.cells,0);
        q.front.identity = m.identity; q.front.epoch = m.epoch; q.front.start = a.poly; q.front.end_ = b.poly;
        let mut cap: USize = 512;
        while cap < m.capacity*16 { cap = cap*2; }
        resize(&mut q.front.buckets,cap);
        for i in 0..cap { q.front.buckets[i] = 0; }
        resize(&mut q.heap,0);
        q.stamp = wrapping_add(q.stamp,U64(1));
        if q.stamp == 0 { resize(&mut q.nodes,0); q.stamp = 1; }
        let from_: USize = m.polys[a.poly-1].region; let to: USize = m.polys[b.poly-1].region;
        let start: AkNavKey = ak_tile_key(m,a.point); let goal: AkNavKey = ak_tile_key(m,b.point);
        let width: F32 = m.profile.cell*cast<F32>(m.side);
        let eps: F32 = m.profile.cell*0.25;
        let limit: I32 = 4000000/m.side;
        for i in 0..len(&m.tiles) {
            let t: &AkNavTile = &m.tiles[i];
            if t.dirty || len(&t.polys) == 0 { continue; }
            let key: AkNavKey = AkNavKey(t.x,t.z);
            let x: F32 = cast<F32>(t.x)*width; let z: F32 = cast<F32>(t.z)*width;
            for side in 0..4 {
                let p: AkNavKey = ak_nav_cardinal(key,side);
                if p.x < -limit || p.x >= limit || p.z < -limit || p.z >= limit || ak_tile_find(m,p.x,p.z) != 0 { continue; }
                let mut seed: Bool = false; let mut target: Bool = false;
                for j in 0..len(&t.polys) {
                    let poly: AkNavPoly = m.polys[t.base+j];
                    if poly.region != from_ && poly.region != to { continue; }
                    if (side == 0 && poly.center.x-poly.half_x > x+eps) ||
                        (side == 1 && poly.center.x+poly.half_x < x+width-eps) ||
                        (side == 2 && poly.center.z-poly.half_z > z+eps) ||
                        (side == 3 && poly.center.z+poly.half_z < z+width-eps) { continue; }
                    if poly.region == from_ { seed = true; } else { target = true; }
                    if seed && target { break; }
                }
                if !seed && !target { continue; }
                let id: USize = ak_nav_gap(&mut q.front,p);
                if id == 0 { return; }
                if target { q.front.cells[id-1].exit_ = true; }
                if seed { ak_nav_gap_open(q,id,0,cast<F32>(ak_tile_distance(start,p)),goal); }
            }
        }
        let mut hit: USize = 0;
        while len(&q.heap) != 0 {
            let at: USize = ak_search_pop(q);
            let c: AkNavGap = q.front.cells[at];
            if c.exit_ { hit = at+1; break; }
            let next: F32 = q.nodes[at].g+1.0;
            if next > cast<F32>(m.capacity) { continue; }
            for side in 0..4 {
                let p: AkNavKey = ak_nav_cardinal(c.key,side);
                if p.x < -limit || p.x >= limit || p.z < -limit || p.z >= limit || ak_tile_find(m,p.x,p.z) != 0 { continue; }
                let id: USize = ak_nav_gap(&mut q.front,p);
                if id != 0 { ak_nav_gap_open(q,id,at+1,next,goal); }
            }
        }
        while hit != 0 {
            push(&mut q.front.plan,q.front.cells[hit-1].key);
            hit = q.nodes[hit-1].parent;
        }
        if len(&q.front.plan) != 0 { q.bridges = q.bridges+1; }
    }
    fn ak_nav_bridge(m: &AkNavMesh, q: &mut AkSearch, start: AkVec3, goal: AkVec3,
        extra: &mut Buffer<AkNavKey>) -> Bool {
        if m.side == 0 || m.routing.mode == 1 || len(extra) >= m.capacity/2 { return false; }
        let a: AkNavHit = ak_nav_project(m,start,m.profile.snap);
        let b: AkNavHit = ak_nav_project(m,goal,m.profile.snap);
        if a.poly == 0 || b.poly == 0 || m.polys[a.poly-1].region == m.polys[b.poly-1].region { return false; }
        if q.front.identity != m.identity || q.front.epoch != m.epoch || q.front.start != a.poly || q.front.end_ != b.poly {
            ak_nav_bridge_plan(m,q,a,b);
        }
        let n: USize = len(&q.front.plan);
        if n == 0 || len(extra)+n > m.capacity/2 { return false; }
        let before: USize = len(extra);
        for i in 0..n {
            let p: AkNavKey = q.front.plan[n-i-1];
            let mut found: Bool = false;
            for j in 0..before { if ak_tile_same((*extra)[j],p) { found = true; break; } }
            if !found { push(extra,p); }
        }
        return len(extra) != before;
    }

    // A clipped leg is a hint, not a required location. A wall or hillside
    // can cover its interpolated endpoint. Select a walkable surface near it,
    // biased towards the far side, and leave the exact final goal untouched.
    fn ak_nav_checkpoint(m: &AkNavMesh, start: AkVec3, leg: AkVec3, goal: AkVec3) -> AkVec3 {
        let direct: AkNavHit = ak_nav_project(m,leg,m.profile.snap);
        if direct.poly != 0 { return leg; }
        let span: F32 = m.profile.cell*cast<F32>(m.side);
        let heading: AkVec3 = ak_geo_normalize(ak_geo_subtract(goal,start),zero<AkVec3>());
        let probe: AkVec3 = ak_geo_add(leg,ak_geo_scale(heading,span*0.75));
        let mut candidate: AkNavHit = zero<AkNavHit>();
        let at: AkNavKey = ak_tile_key(m,leg);
        for i in 0..len(&m.tiles) {
            let t: &AkNavTile = &m.tiles[i];
            if t.dirty || ak_tile_distance(AkNavKey(t.x,t.z),at) > 2 { continue; }
            for j in 0..len(&t.polys) {
                let poly: AkNavPoly = t.polys[j];
                if ak_geo_dot(ak_geo_subtract(poly.center,start),heading) <= 0.0 { continue; }
                ak_nav_nearest(&mut candidate,poly,t.base+j+1,probe,span*2.0);
            }
        }
        if candidate.poly == 0 { return leg; }
        let center: AkVec3 = m.polys[candidate.poly-1].center;
        let inside: AkVec3 = ak_geo_add(candidate.point,ak_geo_scale(ak_geo_subtract(center,candidate.point),0.05));
        if ak_geo_dot(ak_geo_subtract(inside,start),heading) < m.profile.cell { return leg; }
        return inside;
    }

    fn ak_nav_preview_path(m: &mut AkNavMesh, q: &mut AkSearch, scene: &AkScene, start: AkVec3,
        goal: AkVec3, route: &mut AkRoute) -> Bool {
        if ak_nav_path(&*m,q,start,goal,route) { return true; }
        if m.side == 0 || m.routing.mode == 1 || route.status != 4 { return false; }
        let mut s: AkNavStream = zero<AkNavStream>();
        let mut extra: Buffer<AkNavKey> = buffer<AkNavKey>(0);
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let a: AkNavKey = ak_tile_key(&*m,start); let b: AkNavKey = ak_tile_key(&*m,goal);
        s.cfg = ak_nav_tiling(scene.world.nav_tiles); s.changed = true;
        resize(&mut s.buckets,len(&m.tile_heads));
        let rings: I32 = cast<I32>(s.cfg.radius);
        while route.status == 4 && ak_nav_bridge(&*m,q,start,goal,&mut extra) {
            if s.count == 0 && !ak_tile_reindex(&mut s,m,scene) { return false; }
            s.count = 0;
            ak_tile_focus(&mut s,a,b,rings,true); ak_tile_anchors(&mut s,&*m,scene);
            for j in 0..len(&extra) { ak_tile_focus(&mut s,extra[j],extra[j],0,false); }
            s.serial = m.tile_stats.batches+1;
            if !ak_tile_pump(&mut s,m,scene,&workers,false,true) { return false; }
            q.failed = q.failed-1;
            if ak_nav_path(&*m,q,start,goal,route) { return true; }
        }
        return false;
    }

    fn ak_route_tile(m: &AkNavMesh, route: &mut AkRoute, poly: USize) -> Unit {
        let t: &AkNavTile = &m.tiles[m.poly_tiles[poly-1]];
        let n: USize = len(&route.tiles);
        if n == 0 || route.tiles[n-1].version != t.version {
            push(&mut route.tiles,AkNavStamp(AkNavKey(t.x,t.z),t.version));
        }
    }

    // Route references never contain indices into a retired polygon array.
    fn ak_route_valid(m: &AkNavMesh, route: &AkRoute) -> Bool {
        if m.side == 0 { return true; }
        if len(&route.tiles) == 0 { return false; }
        if route.epoch == m.epoch { return true; }
        for i in 0..len(&route.tiles) {
            let r: AkNavStamp = route.tiles[i];
            let at: USize = ak_tile_find(m,r.key.x,r.key.z);
            if at == 0 || m.tiles[at-1].dirty || m.tiles[at-1].version != r.version { return false; }
        }
        return true;
    }

    fn ak_nav_path(m: &AkNavMesh, q: &mut AkSearch, start: AkVec3, goal: AkVec3, route: &mut AkRoute) -> Bool {
        return ak_nav_path_mode(m,q,start,goal,route,m.routing.mode);
    }
    fn ak_nav_path_mode(m: &AkNavMesh, q: &mut AkSearch, start: AkVec3, goal: AkVec3,
        route: &mut AkRoute, mode: U32) -> Bool {
        resize(&mut route.points,0); route.cursor = 0; route.length = 0.0; route.cost = 0.0; route.expanded = 0;
        resize(&mut q.corridor,0); route.method = 0;
        route.partial = false; route.epoch = m.epoch; resize(&mut route.tiles,0);
        let a: AkNavHit = ak_nav_project(m,start,m.profile.snap);
        let b: AkNavHit = ak_nav_project(m,goal,m.profile.snap);
        let mut status: U32 = 0;
        if mode == 3 {
            route.method = 3; status = ak_flow_search(m,q,a,b,route);
            if status == 0 { q.fallback = q.fallback+1; }
        }
        if status == 0 && mode != 1 && m.side != 0 && a.poly != b.poly {
            route.method = 2; status = ak_hpa_search(m,q,a,b,route);
        }
        if status == 0 {
            route.method = 1; q.flat = q.flat+1;
            status = ak_nav_search(m,q,a,b,route);
        }
        route.status = status; q.queries = q.queries+1; q.expanded = q.expanded+cast<U64>(route.expanded);
        if status != 1 { q.failed = q.failed+1; resize(&mut route.points,0); return false; }
        if m.side != 0 {
            ak_route_tile(m,route,a.poly);
            if a.poly != b.poly {
                let n: USize = len(&q.corridor);
                for i in 0..n { ak_route_tile(m,route,m.edges[q.corridor[n-1-i]-1].to); }
            }
        }
        return true;
    }
}
