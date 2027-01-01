module ak.tiledprobe
import ak.world
import ak.mesh
import std.native_os

native {
    // Interior edges must occur once in each direction, including across
    // variable-size leaves and across the last clipped row of tiles.
    fn tiled_edge(edges: &mut Buffer<U64>, a: USize, b: USize) -> Bool {
        let mut lo: USize = a; let mut hi: USize = b; let mut bit: U64 = 1;
        if a > b { lo = b; hi = a; bit = 2; }
        let key: U64 = cast<U64>((lo*33554432+hi)*4);
        let mut i: USize = (lo*2654435761+hi*40503)%len(edges);
        while (*edges)[i] != 0 && (*edges)[i]/4 != key/4 { i = (i+1)%len(edges); }
        if ((*edges)[i]&bit) != 0 { return false; }
        (*edges)[i] = (*edges)[i] | key | bit;
        return true;
    }

    fn tiled_closed(m: &AkMesh, t: &AkTerrain) -> Bool {
        let mut edges: Buffer<U64> = buffer<U64>(len(&m.indices)*2+1);
        let half: F32 = t.span*0.5;
        let mut area: F64 = 0.0;
        let mut count: USize = 0;
        for j in 0..len(&m.patches) {
            let p: AkTerrainPatch = m.patches[j];
            if p.first[0] != count || p.count[0] == 0 || p.end_block-p.begin_block > 64 { return false; }
            for k in p.begin_block..p.end_block {
                if m.blocks[k].first != count { return false; }
                count = count+m.blocks[k].count;
            }
            if count != p.first[0]+p.count[0] { return false; }
        }
        if count != len(&m.indices) || count%3 != 0 { return false; }
        // These fixtures have unit pitch. Original samples must stay exact,
        // fractional vertices must stay inside their cell or shared edge.
        let side: USize = t.cells+1;
        for i in 0..len(&m.vertices) {
            let p: AkVec3 = m.vertices[i].position;
            if !ak_geo_vec_finite(p) || abs(p.x) > half || abs(p.z) > half { return false; }
            let x: USize = cast<USize>(floor(p.x+half)); let r: USize = cast<USize>(ceil(p.x+half));
            let z: USize = cast<USize>(floor(p.z+half)); let b: USize = cast<USize>(ceil(p.z+half));
            let a: F32 = t.heights[z*side+x];
            if x == r && z == b {
                if a != p.y { return false; }
                continue;
            }
            let h: F32 = t.heights[z*side+r]; let j: F32 = t.heights[b*side+x]; let d: F32 = t.heights[b*side+r];
            let lo: F32 = ak_geo_min_scalar(ak_geo_min_scalar(a,h),ak_geo_min_scalar(j,d));
            let hi: F32 = ak_geo_max_scalar(ak_geo_max_scalar(a,h),ak_geo_max_scalar(j,d));
            if p.y < lo-0.00001 || p.y > hi+0.00001 { return false; }
        }
        for j in 0..count/3 {
            let a: USize = cast<USize>(m.indices[3*j]);
            let b: USize = cast<USize>(m.indices[3*j+1]);
            let c: USize = cast<USize>(m.indices[3*j+2]);
            if !tiled_edge(&mut edges,a,b) || !tiled_edge(&mut edges,b,c) || !tiled_edge(&mut edges,c,a) { return false; }
            let p: AkVec3 = m.vertices[a].position;
            let ab: AkVec3 = ak_geo_subtract(m.vertices[b].position,p);
            let ac: AkVec3 = ak_geo_subtract(m.vertices[c].position,p);
            let y: F32 = ak_geo_cross(ab,ac).y;
            if !(y > 0.0) { return false; }
            area = area+cast<F64>(y);
        }
        if area != cast<F64>(2*t.cells*t.cells) { return false; }
        for i in 0..len(&edges) {
            let k: U64 = edges[i];
            if k == 0 || k%4 == 3 { continue; }
            let a: AkVec3 = m.vertices[cast<USize>(k/4/33554432)].position;
            let b: AkVec3 = m.vertices[cast<USize>((k/4)%33554432)].position;
            if !(a.x == b.x && abs(a.x) == half) && !(a.z == b.z && abs(a.z) == half) { return false; }
        }
        return true;
    }

    fn tiled_case(n: USize) -> I32 {
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = n; t.span = cast<F32>(n);
        resize(&mut t.heights,(n+1)*(n+1));
        let mut m: AkMesh = ak_mesh_terrain(&t);
        let across: USize = (n+255)/256;
        if len(&m.patches) != across*across || !tiled_closed(&m,&t) { return 1; }
        let flat: USize = len(&m.indices);
        let at: F32 = 256.0-t.span*0.5;
        if !ak_terrain_brush(&mut t,1,at,at,21.0,11.0) { return 2; }
        for j in 255..258 {
            for i in 255..258 { if !(t.heights[j*(n+1)+i] > 0.0) { return 3; } }
        }
        for z in 0..n+1 {
            for x in 0..n+1 {
                if x < n/2 || z < n/2 { continue; }
                let k: USize = z*(n+1)+x;
                t.heights[k] = t.heights[k]+cast<F32>((x*71+z*13)%23)*0.07;
            }
        }
        m = ak_mesh_terrain(&t);
        let scale: AkVec3 = AkVec3(1.0,1.0,1.0);
        let policy: AkGpuPolicy = zero<AkGpuPolicy>();
        if !tiled_closed(&m,&t) || len(&m.indices) <= flat || ak_tile_mesh(&mut m,&t,zero<AkVec3>(),scale,policy) { return 4; }
        let near_: USize = len(&m.indices);
        if !ak_tile_mesh(&mut m,&t,AkVec3(0.0,8000.0,0.0),scale,policy) || !tiled_closed(&m,&t) || len(&m.indices) >= near_ { return 5; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Side / flat / near / far: "));
        ak_text_unsigned(&mut line,cast<U64>(n+1)); push(&mut line,32);
        ak_text_unsigned(&mut line,cast<U64>(flat/3)); push(&mut line,32);
        ak_text_unsigned(&mut line,cast<U64>(near_/3)); push(&mut line,32);
        ak_text_unsigned(&mut line,cast<U64>(len(&m.indices)/3)); push(&mut line,10);
        os_console(slice(&line,0,len(&line)),false);
        if n == 4095 {
            // Scaling the same map and camera by 1000 must reproduce the
            // 8 km cut with an 8000 km radius, without forcing a full grid.
            let eye: AkVec3 = AkVec3(0.0,900.0,0.0);
            let mut p: AkGpuPolicy = policy;
            p.terrain_override = true; p.terrain_error_px = 1.0; p.terrain_range = 512.0;
            ak_tile_mesh(&mut m,&t,eye,scale,p);
            let short: USize = len(&m.indices);
            p.terrain_range = 8000.0;
            if !ak_tile_mesh(&mut m,&t,eye,scale,p) { return 6; }
            let long: USize = len(&m.indices);
            if long <= short || long >= near_ { return 7; }
            let mut indices: Buffer<U32> = buffer<U32>(long);
            for i in 0..long { indices[i] = m.indices[i]; }
            let large: AkVec3 = AkVec3(1000.0,1000.0,1000.0);
            if !ak_tile_mesh(&mut m,&t,eye,large,p) || len(&m.indices) >= long { return 8; }
            p.terrain_range = 8000000.0;
            if !ak_tile_mesh(&mut m,&t,eye,large,p) || len(&m.indices) != long ||
                m.tiles.view.near_ != 8000.0 || !tiled_closed(&m,&t) { return 9; }
            for i in 0..long { if indices[i] != m.indices[i] { return 10; } }
            let mut detail: Buffer<U8> = ak_text_copy(utf8_bytes("4K at 900 m, 512 m / 8000 m triangles: "));
            ak_text_unsigned(&mut detail,cast<U64>(short/3)); push(&mut detail,32);
            ak_text_unsigned(&mut detail,cast<U64>(long/3));
            ak_text_append(&mut detail,utf8_bytes(", scaled 8000 km indices identical\n"));
            os_console(slice(&detail,0,len(&detail)),false);
        }
        return 0;
    }

    // A curved slope crossing four draw tiles. Switch detail off, restore
    // defaults with a paint layer and retreat well above the same grid.
    fn tiled_closeup() -> I32 {
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = 512; t.span = 512.0;
        resize(&mut t.heights,513*513);
        for z in 128..385 {
            for x in 128..385 {
                t.heights[z*513+x] = cos((cast<F32>(x)-256.0)*0.61)+sin((cast<F32>(z)-256.0)*0.39);
            }
        }
        let src: AkTerrain = ak_terrain_copy(&t);
        let mut m: AkMesh = zero<AkMesh>();
        let scale: AkVec3 = AkVec3(1.0,1.0,1.0);
        for k in 0..4 {
            let mut eye: AkVec3 = AkVec3(0.0,4.0,0.0);
            if k == 2 { push(&mut t.layers,AkLandLayer(0,buffer<U32>(16384),8,buffer<U8>(0),buffer<U32>(0))); }
            if k == 3 { eye.y = 7000.0; }
            let mut policy: AkGpuPolicy = zero<AkGpuPolicy>();
            policy.terrain_override = k != 2; policy.terrain_error_px = 7.75;
            if k != 1 { policy.terrain_range = 64000.0; }
            if !ak_tile_mesh(&mut m,&t,eye,scale,policy) || !tiled_closed(&m,&src) { return 82; }
            let mut middle: Bool = false; let mut rim: Bool = false;
            let mut quarter: Bool = false; let mut transition: Bool = false;
            for i in 0..len(&m.vertices) {
                let v: AkMeshVertex = m.vertices[i];
                let p: AkVec3 = v.position;
                if floor(p.x) == p.x && floor(p.z) == p.z { continue; }
                if k == 1 || k == 3 || abs(p.x) >= 120.0 || abs(p.z) >= 120.0 { return 83; }
                let mut span: F32 = 512.0;
                if k == 2 { span = 513.0; }
                if !(v.normal.y > 0.0 && abs(ak_geo_length_squared(v.normal)-1.0) < 0.0001) ||
                    !(abs(v.u-(0.5+p.x/span)) < 0.00001 && abs(v.v-(0.5-p.z/span)) < 0.00001) { return 84; }
                if p.x == 0.5 && p.z == 0.5 {
                    let diagonal: F32 = (src.heights[256*513+257]+src.heights[257*513+256])*0.5;
                    middle = abs(p.y-diagonal) > 0.0001;
                }
                if p.x == 48.5 && p.z == 0.5 { rim = true; }
                if p.x == 48.25 && p.z == 0.5 { quarter = true; }
                if p.x == 70.5 && p.z == 0.5 { transition = true; }
                if p.x == 70.25 && p.z == 0.5 { return 87; }
            }
            if (k == 0 || k == 2) && (!middle || !rim || !quarter || !transition) { return 85; }
        }
        for i in 0..len(&src.heights) { if src.heights[i] != t.heights[i] { return 86; } }
        os_console(utf8_bytes("Near terrain: 4x at 48 m, 2x at 70 m, UV, bounded heights, shared seams, off and retreat passed\n"),false);
        return 0;
    }

    // Camera movement, a change of policy in flight, and a sculpt edit
    // racing a pending cut must all converge to the serial geometry.
    fn tiled_async() -> I32 {
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = 1024; t.span = 1024.0;
        resize(&mut t.heights,1025*1025);
        resize(&mut t.paint,1025*1025);
        for z in 393..627 {
            for x in 255..523 {
                t.heights[z*1025+x] = sin(cast<F32>(x)*0.15)*cos(cast<F32>(z)*0.043)*12.0;
            }
        }
        // A ridge between the coarse grid lines vanishes on the old far cut.
        for z in 448..512 {
            for x in 489..496 {
                t.heights[z*1025+x] = 36.0-abs(cast<F32>(x)-492.0)*9.0;
            }
        }
        let mut m: AkMesh = ak_mesh_terrain(&t);
        let mut lane: AkTileLane = zero<AkTileLane>();
        let mut workers: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_frame_workers(&mut workers,128,32);
        let mut p: AkGpuPolicy = zero<AkGpuPolicy>();
        p.terrain_override = true; p.terrain_range = 512.0; p.terrain_error_px = 1.0;
        let scale: AkVec3 = AkVec3(1.0,1.0,1.0);
        let mut distant: Buffer<U32> = buffer<U32>(0);
        for pass_ in 0..14 {
            let mut eye: AkVec3 = AkVec3(-115.0,38.0,0.0);
            if pass_ == 1 || pass_ == 3 { eye = AkVec3(298.0,255.0,135.0); }
            let mut phase: USize = 0;
            if pass_ >= 4 {
                // Approach, retreat, pan, leave the detail radius, return.
                phase = (pass_-4)%5;
                p.terrain_range = 64000.0; p.terrain_error_px = -1.0;
                if pass_ >= 9 { p.terrain_error_px = 7.75; }
                if phase == 1 || phase == 4 { eye = AkVec3(0.0,1200.0,7000.0); }
                if phase == 2 { eye = AkVec3(120.0,1200.0,12000.0); }
                if phase == 3 { eye = AkVec3(120.0,1200.0,129000.0); }
            }
            let require_change: Bool = pass_ < 4 || phase >= 3;
            if ak_tile_stream(&mut m,&t,eye,scale,p,&workers,&mut lane) || (require_change && len(&lane.flight) != 1) { return 71; }
            if phase == 2 && len(&lane.flight) != 0 { return 81; }
            if pass_ == 1 { p.terrain_error_px = 3.0; }
            if pass_ == 2 {
                t.heights[512*1025+512] = 53.0;
                ak_tile_revise(&mut m,&t,512,512,1,1);
            }
            let start: U64 = os_monotonic_ns();
            let mut changed: Bool = false;
            while len(&lane.flight) != 0 {
                if ak_tile_stream(&mut m,&t,eye,scale,p,&workers,&mut lane) { changed = true; }
                if os_monotonic_ns()-start > 30000000000 { return 72; }
            }
            if (require_change && !changed) || !tiled_closed(&m,&t) || !ak_tile_matches(m.tiles.view,ak_tile_view(&t,eye,scale,p)) { return 73; }
            let mut reference: AkMesh = zero<AkMesh>();
            if !ak_tile_mesh(&mut reference,&t,eye,scale,p) || len(&reference.vertices) != len(&m.vertices) ||
                len(&reference.indices) != len(&m.indices) { return 74; }
            for k in 0..len(&m.indices) { if reference.indices[k] != m.indices[k] { return 75; } }
            for k in 0..len(&m.vertices) {
                let a: AkMeshVertex = reference.vertices[k]; let b: AkMeshVertex = m.vertices[k];
                if a.u != b.u || a.v != b.v || a.position.y != b.position.y ||
                    a.normal.x != b.normal.x || a.normal.y != b.normal.y || a.normal.z != b.normal.z { return 76; }
            }
            if pass_ == 0 {
                t.heights[512*1025+480] = 32.0;
                ak_tile_revise(&mut m,&t,480,512,1,1);
            }
            if pass_ >= 4 {
                let mut ridge: Bool = false;
                for k in 0..len(&m.vertices) {
                    let v: AkVec3 = m.vertices[k].position;
                    if v.x == -20.0 && v.y == 36.0 && v.z == -32.0 { ridge = true; break; }
                }
                if phase == 3 {
                    if ridge || len(&m.indices) >= len(&distant) { return 80; }
                } else if !ridge { return 77; }
                if phase == 1 {
                    resize(&mut distant,len(&m.indices));
                    for k in 0..len(&distant) { distant[k] = m.indices[k]; }
                }
                if phase == 2 || phase == 4 {
                    if len(&distant) != len(&m.indices) { return 78; }
                    for k in 0..len(&distant) { if distant[k] != m.indices[k] { return 79; } }
                }
            }
        }
        os_console(utf8_bytes("Async cut, settings, stale sculpt rejection, UV, seams and normals passed\n"),false);
        os_console(utf8_bytes("64 km detail: 7 km, 12 km, 129 km and back, stable ridge at Auto and 7.75 px\n"),false);
        return 0;
    }

    fn main() -> I32 {
        let closeup: I32 = tiled_closeup();
        if closeup != 0 { return closeup; }
        let threaded: I32 = tiled_async();
        if threaded != 0 { return threaded; }
        let sizes: Array<USize,6> = array<Array<USize,6>>(257,258,273,512,997,4095);
        for i in 0..6 {
            let code: I32 = tiled_case(sizes[i]);
            if code != 0 { return code+cast<I32>(10*i); }
        }
        return 0;
    }
}
