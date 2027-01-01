module ak.relieftopologyprobe
import ak.world
import ak.mesh

native {
    fn relief_point(m: &AkMesh, i: USize) -> AkMeshVertex {
        if i < len(&m.vertices) { return m.vertices[i]; }
        return m.relief.vertices[i-len(&m.vertices)];
    }

    // One bit per direction. The same directed edge twice is non-manifold.
    fn relief_edge(edges: &mut Buffer<USize>, a: USize, b: USize) -> Bool {
        let mut lo: USize = a; let mut hi: USize = b; let mut bit: USize = 1;
        if a > b { lo = b; hi = a; bit = 2; }
        let key: USize = (lo*1048576+hi)*4;
        let mut i: USize = (lo*2654435761+hi*40503)%len(edges);
        while (*edges)[i] != 0 && (*edges)[i]/4 != key/4 { i = (i+1)%len(edges); }
        if ((*edges)[i]&bit) != 0 { return false; }
        (*edges)[i] = (*edges)[i] | key | bit;
        return true;
    }

    fn relief_region(m: &AkMesh, ids: &Buffer<U32>, first: USize, count: USize, side: USize,
        start: USize, end_: USize) -> Bool {
        if count == 0 || count%3 != 0 || first+count > len(ids) || end_ >= len(&m.vertices) ||
            start%side >= end_%side || start/side >= end_/side { return false; }
        let width: USize = end_%side-start%side;
        let height: USize = end_/side-start/side;
        let mut edges: Buffer<USize> = buffer<USize>(count*2+4*(width+height)+1);
        // Close this region with reversed unit edges from the authoring grid.
        // Any missed sample, T-junction or internal slit leaves an unpaired edge.
        for i in 0..width {
            let a: USize = start+i; let b: USize = end_-i;
            if !relief_edge(&mut edges,a,a+1) || !relief_edge(&mut edges,b,b-1) { return false; }
        }
        for i in 0..height {
            let a: USize = start+i*side; let b: USize = end_-i*side;
            if !relief_edge(&mut edges,a+side,a) || !relief_edge(&mut edges,b-side,b) { return false; }
        }
        let total: USize = len(&m.vertices)+len(&m.relief.vertices);
        let mut area: F32 = 0.0;
        for j in 0..count/3 {
            let at: USize = first+3*j;
            let a: USize = cast<USize>((*ids)[at]);
            let b: USize = cast<USize>((*ids)[at+1]);
            let c: USize = cast<USize>((*ids)[at+2]);
            if a >= total || b >= total || c >= total || !relief_edge(&mut edges,a,b) ||
                !relief_edge(&mut edges,b,c) || !relief_edge(&mut edges,c,a) { return false; }
            let p: AkVec3 = relief_point(m,a).position;
            let ab: AkVec3 = ak_geo_subtract(relief_point(m,b).position,p);
            let ac: AkVec3 = ak_geo_subtract(relief_point(m,c).position,p);
            let y: F32 = ak_geo_cross(ab,ac).y;
            if !(y > 0.0) { return false; }
            area = area+y;
        }
        for i in 0..len(&edges) { if edges[i] != 0 && edges[i]%4 != 3 { return false; } }
        let span: AkVec3 = ak_geo_subtract(m.vertices[end_].position,m.vertices[start].position);
        return abs(area-2.0*span.x*span.z) < 0.0001;
    }

    fn relief_case(n: USize, cell: F32, kind: USize) -> I32 {
        let mut t: AkTerrain = ak_terrain_generate(n,cast<F32>(n)*cell,0.0,17);
        let side: USize = n+1;
        for i in 0..side*side {
            let x: F32 = cast<F32>(i%side); let z: F32 = cast<F32>(i/side);
            if kind == 1 { t.heights[i] = x*0.125-z*0.25; }
            if kind == 2 { t.heights[i] = 2.0*sin(x*0.33)+cos(z*0.51); }
            if kind == 3 && i%side >= n/2 { t.heights[i] = 7.0+sin(x*0.28+z*0.53); }
        }
        if kind == 2 { resize(&mut t.paint,side*side); }
        if kind == 3 { push(&mut t.layers,AkLandLayer(0,buffer<U32>(16384),8,buffer<U8>(0),buffer<U32>(0))); }
        let m: AkMesh = ak_mesh_terrain(&t);
        if len(&m.vertices) != side*side || len(&m.indices) != 6*n*n || len(&m.blocks) == 0 || len(&m.levels) == 0 { return 1; }
        let limit: F32 = ak_geo_min_scalar(0.08,cell*0.12);
        for i in 0..len(&m.vertices)+len(&m.relief.vertices) {
            let v: AkMeshVertex = relief_point(&m,i);
            let p: AkTerrainPoint = ak_terrain_sample(&t,v.position.x,v.position.z);
            if !p.hit || !(abs(v.position.y-p.p.y) <= limit+0.0001) || !(v.normal.y > 0.0) { return 2; }
            if i < len(&m.vertices) && v.position.y != t.heights[i] { return 3; }
            let mut u: F32 = v.position.x/t.span+0.5; let mut w: F32 = v.position.z/t.span+0.5;
            let mut grid: F32 = 0.0;
            if kind == 2 { grid = cast<F32>(n); }
            if kind == 3 { grid = 512.0; }
            if grid > 0.0 { u = (u*grid+0.5)/(grid+1.0); w = (w*grid+0.5)/(grid+1.0); }
            if !(abs(v.u-u) < 0.000001 && abs(v.v-(1.0-w)) < 0.000001) { return 4; }
        }
        let mut source: USize = 0; let mut detail: USize = 0;
        let mut less: Bool = false; let mut more: Bool = false;
        for k in 0..len(&m.blocks) {
            let b: AkTerrainBlock = m.blocks[k];
            if b.first != source || b.fine != detail || b.count == 0 || b.first+b.count > len(&m.indices) { return 5; }
            let a: USize = cast<USize>(m.indices[b.first]);
            let d: USize = cast<USize>(m.indices[b.first+b.count-1]);
            if !relief_region(&m,&m.indices,b.first,b.count,side,a,d) { return 6; }
            if !relief_region(&m,&m.relief.indices,b.fine,b.detail,side,a,d) { return 7; }
            if b.detail < b.count { less = true; }
            if b.detail > b.count { more = true; }
            source = source+b.count; detail = detail+b.detail;
        }
        if source != len(&m.indices) || detail != len(&m.relief.indices) { return 8; }
        if (kind < 2 && detail >= source) || (kind == 2 && detail <= source) || (kind == 3 && (!less || !more)) { return 9; }
        for k in 0..len(&m.patches) {
            let p: &AkTerrainPatch = &m.patches[k];
            let a: USize = p.z*side+p.x;
            for j in 0..len(&m.levels) {
                if !relief_region(&m,&m.levels[j].indices,p.first[j+1],p.count[j+1],side,a,a+p.height*side+p.width) { return 10; }
            }
        }
        return 0;
    }

    fn main() -> I32 {
        let sizes: Array<USize,6> = array<Array<USize,6>>(4,11,16,65,127,256);
        let kinds: Array<USize,6> = array<Array<USize,6>>(0,1,2,3,2,3);
        for i in 0..6 {
            let mut cell: F32 = 1.0;
            if i >= 4 { cell = 0.25; }
            let result: I32 = relief_case(sizes[i],cell,kinds[i]);
            if result != 0 { return cast<I32>(i)*16+result; }
        }
        os_console(utf8_bytes("Terrain winding, area, paired edges, LOD borders, UVs, displacement and triangle counts passed\n"),false);
        return 0;
    }
}
