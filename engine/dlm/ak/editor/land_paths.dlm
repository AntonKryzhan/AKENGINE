module ak.editor.land_paths
import ak.editor.graph

native {
    fn ak_path_cell(p: AkVec3, side: USize) -> USize {
        let hi: F32 = cast<F32>(side-1);
        let x: USize = cast<USize>(ak_math_clamp(floor(p.x+0.5),0.0,hi));
        let z: USize = cast<USize>(ak_math_clamp(floor(p.z+0.5),0.0,hi));
        return x+side*z;
    }

    fn ak_path_point(i: USize, side: USize) -> AkVec3 {
        return AkVec3(cast<F32>(i%side),0.0,cast<F32>(i/side));
    }

    fn ak_path_dist(a: AkVec3, b: AkVec3) -> F32 {
        return (a.x-b.x)*(a.x-b.x)+(a.z-b.z)*(a.z-b.z);
    }

    fn ak_path_line(m: &mut Buffer<F32>, off: USize, side: USize, a: AkVec3, b: AkVec3) -> Unit {
        let steps: USize = 1+cast<USize>(ceil(ak_geo_max_scalar(abs(b.x-a.x),abs(b.z-a.z))));
        for i in 0..steps+1 {
            let t: F32 = cast<F32>(i)/cast<F32>(steps);
            let p: AkVec3 = AkVec3(a.x+(b.x-a.x)*t,0.0,a.z+(b.z-a.z)*t);
            m[off+ak_path_cell(p,side)] = 1.0;
        }
    }

    fn ak_path_adjacent(i: USize, side: USize, d: USize) -> USize {
        let x: USize = i%side+d%3;
        let z: USize = i/side+d/3;
        if x == 0 || z == 0 || x > side || z > side { return i; }
        return (z-1)*side+(x-1);
    }

    // One point per peak. Resolve a flat top in scan order, keeping equal peaks in separate regions.
    fn ak_path_peak(m: &Buffer<F32>, a: USize, i: USize, side: USize) -> Bool {
        for d in 0..9 {
            let j: USize = ak_path_adjacent(i,side,d);
            if m[a+j] > m[a+i] || (m[a+j] == m[a+i] && j < i) { return false; }
        }
        return true;
    }

    fn ak_path_objects(m: &mut Buffer<F32>, off: USize, side: USize, n: AkLandNode, tmp: &mut Buffer<F32>) -> Unit {
        let count: USize = side*side;
        let a: USize = count*n.a; let b: USize = count*n.b;
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(0);
        if n.kind == 56 { for i in 0..count { tmp[i] = 0.0; } }
        for i in 0..count {
            let value: F32 = m[a+i];
            if value <= 0.0 { continue; }
            if n.kind == 57 {
                let mut at: USize = i;
                for pass in 0..cast<USize>(n.amount) {
                    let mut low: USize = at;
                    for d in 0..9 {
                        let j: USize = ak_path_adjacent(at,side,d);
                        if m[b+j] < m[b+low] { low = j; }
                    }
                    if m[b+at]-m[b+low] <= n.detail { break; }
                    at = low;
                }
                m[off+at] = ak_geo_max_scalar(m[off+at],value);
                continue;
            }
            if n.kind == 56 && (value < n.detail || tmp[i] != 0.0) { continue; }
            if !ak_path_peak(&*m,a,i,side) { continue; }
            let p: AkVec3 = ak_path_point(i,side);
            if n.kind == 59 {
                push(&mut points,p);
                if len(&points) == 256 { break; }
                continue;
            }
            m[off+i] = value;
            let r: I32 = cast<I32>(ceil(n.amount));
            for dz in 0..cast<USize>(r*2+1) {
                let z: I32 = cast<I32>(p.z)+cast<I32>(dz)-r;
                if z < 0 || z >= cast<I32>(side) { continue; }
                for dx in 0..cast<USize>(r*2+1) {
                    let x: I32 = cast<I32>(p.x)+cast<I32>(dx)-r;
                    if x < 0 || x >= cast<I32>(side) { continue; }
                    let j: USize = cast<USize>(z)*side+cast<USize>(x);
                    if ak_path_dist(ak_path_point(j,side),p) < n.amount*n.amount { tmp[j] = 1.0; }
                }
            }
        }
        if n.kind != 59 { return; }
        // Keep a minimum spanning forest, then add short local connections.
        let size: USize = len(&points);
        let mut cost: Buffer<F32> = buffer<F32>(size);
        let mut parent: Buffer<USize> = buffer<USize>(size);
        let span: F32 = n.detail*cast<F32>(side-1);
        for i in 0..size { cost[i] = span*span+0.001; parent[i] = i; }
        for pass in 0..size {
            let mut k: USize = size;
            for i in 0..size {
                if cost[i] >= 0.0 && (k == size || cost[i] < cost[k]) { k = i; }
            }
            if k == size { break; }
            cost[k] = -1.0;
            ak_path_line(m,off,side,points[k],points[parent[k]]);
            let mut rank: Array<F32,6> = zero<Array<F32,6>>();
            let mut indices: Array<USize,6> = zero<Array<USize,6>>();
            let limit: USize = cast<USize>(n.amount);
            for j in 0..limit { rank[j] = span*span+0.001; indices[j] = k; }
            for i in 0..size {
                if k == i { continue; }
                let mut dist: F32 = ak_path_dist(points[k],points[i]);
                if dist < cost[i] { cost[i] = dist; parent[i] = k; }
                let mut at: USize = i;
                for j in 0..limit {
                    if dist >= rank[j] { continue; }
                    let old: F32 = rank[j]; let oldIndex: USize = indices[j];
                    rank[j] = dist; indices[j] = at; dist = old; at = oldIndex;
                }
            }
            for j in 0..limit { if indices[j] != k { ak_path_line(m,off,side,points[k],points[indices[j]]); } }
        }
    }

    fn ak_path_energy(m: &Buffer<F32>, b: USize, side: USize, a: AkVec3, p: AkVec3, c: AkVec3, n: AkLandNode) -> F32 {
        let h: F32 = m[b+ak_path_cell(p,side)];
        let climb: F32 = abs(m[b+ak_path_cell(a,side)]-h)+abs(m[b+ak_path_cell(c,side)]-h);
        let bend: F32 = ak_path_dist(p,AkVec3((a.x+c.x)*0.5,0.0,(a.z+c.z)*0.5));
        return sqrt(ak_path_dist(a,p))+sqrt(ak_path_dist(c,p))+climb*n.amount*cast<F32>(side)+bend*n.detail;
    }

    fn ak_path_segment(m: &mut Buffer<F32>, off: USize, side: USize, n: AkLandNode, path: &mut Buffer<AkVec3>) -> Unit {
        let last: USize = len(&*path)-1;
        if n.kind == 62 {
            let mut start: USize = 0;
            while start < last {
                let mut stop: USize = start+cast<USize>(n.amount);
                if stop > last { stop = last; }
                let a: AkVec3 = path[start];
                while stop > start+1 {
                    let c: AkVec3 = path[stop];
                    let mut valid: Bool = true;
                    for j in start+1..stop {
                        let p: AkVec3 = path[j];
                        let d: F32 = (c.x-a.x)*(p.z-a.z)-(c.z-a.z)*(p.x-a.x);
                        if d*d > n.detail*n.detail*ak_path_dist(a,c) { valid = false; break; }
                    }
                    if valid { break; }
                    stop = stop-1;
                }
                ak_path_line(m,off,side,a,path[stop]);
                start = stop;
            }
            return;
        }
        let mut steps: USize = 6;
        if n.kind == 61 { steps = cast<USize>(n.amount); }
        let b: USize = n.b*side*side;
        for pass in 0..steps {
            let mut previous: AkVec3 = path[0];
            for j in 1..last {
                let p: AkVec3 = path[j]; let c: AkVec3 = path[j+1];
                if n.kind == 61 {
                    path[j].x = p.x+(0.5*(previous.x+c.x)-p.x)*n.detail;
                    path[j].z = p.z+(0.5*(previous.z+c.z)-p.z)*n.detail;
                } else {
                    let mut best: F32 = ak_path_energy(&*m,b,side,previous,p,c,n);
                    for d in 0..9 {
                        let q: AkVec3 = ak_path_point(ak_path_adjacent(ak_path_cell(p,side),side,d),side);
                        if ak_path_dist(q,previous) > 10.0 || ak_path_dist(q,c) > 10.0 { continue; }
                        let energy: F32 = ak_path_energy(&*m,b,side,previous,q,c,n);
                        if energy < best { path[j] = q; best = energy; }
                    }
                }
                previous = p;
                if n.kind == 60 { previous = path[j]; }
            }
        }
        for i in 0..last { ak_path_line(m,off,side,path[i],path[i+1]); }
    }

    // Trace chains between junctions first. A second pass consumes closed loops.
    fn ak_path_network(m: &mut Buffer<F32>, off: USize, side: USize, n: AkLandNode) -> Unit {
        let count: USize = side*side;
        let a: USize = n.a*count;
        let mut links: Buffer<U32> = buffer<U32>(count);
        let mut degree: Buffer<U32> = buffer<U32>(count);
        let mut chain: Buffer<AkVec3> = buffer<AkVec3>(0);
        for i in 0..count {
            if m[a+i] < 0.5 { continue; }
            for d in 0..9 {
                let j: USize = ak_path_adjacent(i,side,d);
                if j == i || m[a+j] < 0.5 { continue; }
                if d%2 == 0 && (m[a+i/side*side+j%side] >= 0.5 || m[a+j/side*side+i%side] >= 0.5) { continue; }
                links[i] = links[i] | (U32(1) << cast<U32>(d));
                degree[i] = degree[i]+1;
            }
            if degree[i] == 0 { m[off+i] = m[a+i]; }
        }
        for pass in 0..2 {
            for i in 0..count {
                if links[i] == 0 || (pass == 0 && degree[i] == 2) { continue; }
                while links[i] != 0 {
                    resize(&mut chain,0); push(&mut chain,ak_path_point(i,side));
                    let mut at: USize = i;
                    while links[at] != 0 {
                        let mut dir: U32 = 0;
                        while (links[at] & (U32(1) << dir)) == 0 { dir = dir+1; }
                        let j: USize = ak_path_adjacent(at,side,cast<USize>(dir));
                        links[at] = links[at] ^ (U32(1) << dir);
                        links[j] = links[j] ^ (U32(1) << (U32(8)-dir));
                        push(&mut chain,ak_path_point(j,side));
                        at = j;
                        if degree[j] != 2 { break; }
                    }
                    ak_path_segment(m,off,side,n,&mut chain);
                }
            }
        }
    }
}
