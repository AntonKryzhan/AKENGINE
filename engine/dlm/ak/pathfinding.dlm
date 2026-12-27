module ak.pathfinding
import ak.navmesh

native {
    record AkNavHit repr(C) { poly: USize; point: AkVec3; distance: F32; }
    record AkRoute repr(C) {
        tiles: Buffer<AkNavStamp>; epoch: U64; partial: Bool;
        points: Buffer<AkVec3>; cursor: USize; status: U32; expanded: USize; cost: F32; length: F32;
    }
    record AkSearchNode repr(C) {
        stamp: U64; parent: USize; edge: USize; heap: USize; g: F32; f: F32; closed: Bool;
    }
    record AkSearch repr(C) {
        nodes: Buffer<AkSearchNode>; heap: Buffer<USize>; corridor: Buffer<USize>; stamp: U64;
        queries: U64; expanded: U64; failed: U64;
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
        resize(&mut route.points,0); route.cursor = 0; route.length = 0.0; route.cost = 0.0; route.expanded = 0;
        route.partial = false; route.epoch = m.epoch; resize(&mut route.tiles,0);
        let a: AkNavHit = ak_nav_project(m,start,m.profile.snap);
        let b: AkNavHit = ak_nav_project(m,goal,m.profile.snap);
        let status: U32 = ak_nav_search(m,q,a,b,route);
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
