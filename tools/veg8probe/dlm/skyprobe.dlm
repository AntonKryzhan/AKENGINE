module skyprobe
import ak.world
import ak.treegen
import std.native_os
native {
    fn sky_num(v: USize) -> Unit {
        let mut line: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut line,cast<U64>(v)); push(&mut line,U8(32));
        os_console(slice(&line,0,len(&line)),false);
    }
    fn sky_meadow_level(mesh: &AkMesh, indices: &Buffer<U32>, level: USize, cursor: &mut USize) -> Bool {
        let mut next: USize = 0;
        while *cursor < len(&mesh.canopy.meadow) {
            let run: AkMeadowCluster = mesh.canopy.meadow[*cursor];
            if run.level != level { break; }
            if run.first != next || run.count == 0 || run.count%3 != 0 || next+run.count > len(indices) ||
                !ak_geo_valid_aabb(run.roots) || !is_finite(run.reach) || run.reach < 0.0 { return false; }
            for j in next..(next+run.count) {
                let v: USize = cast<USize>(indices[j]);
                let p: AkVec3 = mesh.vertices[v].position;
                let w: U32 = mesh.canopy.wind[v];
                let x: F32 = (cast<F32>(w & 255)-128.0)*0.007;
                let z: F32 = (cast<F32>((w >> 8) & 255)-128.0)*0.007;
                if ak_meadow_kind(w) != run.kind || x*x+z*z > run.reach*run.reach+0.00001 ||
                    p.x-x < run.roots.minimum.x || p.x-x > run.roots.maximum.x ||
                    p.z-z < run.roots.minimum.z || p.z-z > run.roots.maximum.z ||
                    p.y < run.roots.minimum.y || p.y > run.roots.maximum.y { return false; }
            }
            next = next+run.count;
            *cursor = *cursor+1;
        }
        return next == len(indices);
    }
    fn main() -> I32 {
        if os_arg_count() != 1 { return 1; }
        let path: Buffer<U8> = os_arg(0);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),268435456);
        if file.status != 0 { return 2; }
        let mut tree: AkGlModel = ak_treegen_load(slice(&file.bytes,0,len(&file.bytes)));
        if tree.status != 0 { return 3; }
        let n: USize = len(&tree.mesh.vertices);
        if n == 0 || len(&tree.mesh.canopy.tint) != n { return 4; }
        if tree.mesh.canopy.ground_cover {
            for j in 0..n { if (tree.mesh.canopy.tint[j] >> 30) != 0 { return 5; } }
            let count: USize = len(&tree.mesh.canopy.meadow);
            if count == 0 || count > 128 { return 10; }
            let mut cursor: USize = 0;
            if !sky_meadow_level(&tree.mesh,&tree.mesh.indices,0,&mut cursor) { return 11; }
            for i in 0..len(&tree.mesh.levels) {
                if !sky_meadow_level(&tree.mesh,&tree.mesh.levels[i].indices,i+1,&mut cursor) { return 12; }
            }
            if cursor != count { return 13; }
            // Mismatched fade classes in a triangle must keep the unsplit path.
            let v: USize = cast<USize>(tree.mesh.indices[0]);
            let mut runs: Buffer<AkMeadowCluster> = buffer<AkMeadowCluster>(0);
            if ak_meadow_kind(tree.mesh.canopy.wind[v]) == 3 { tree.mesh.canopy.wind[v] = U32(0xff000000); }
            else { tree.mesh.canopy.wind[v] = 0; }
            if ak_meadow_runs(&tree.mesh,&tree.mesh.indices,0,&mut runs) { return 14; }
            sky_num(count); os_console(utf8_bytes("meadow clusters, all tiers covered\n"),false);
            return 0;
        }
        let mut original: Buffer<U32> = buffer<U32>(n);
        for j in 0..n { original[j] = tree.mesh.canopy.tint[j]; }
        if ak_tree_class(utf8_bytes("needles_unknown")) != 0 || ak_tree_class(utf8_bytes("needle")) != U32(0x40000000) ||
            ak_tree_class(utf8_bytes("wood")) != U32(0x80000000) || ak_tree_class(utf8_bytes("grass")) != U32(0x40000000) { return 6; }
        for i in 0..2 {
            if i == 1 {
                for j in 0..n { tree.mesh.vertices[j].position = ak_geo_scale(tree.mesh.vertices[j].position,2.0); }
                tree.mesh.bounds.minimum = ak_geo_scale(tree.mesh.bounds.minimum,2.0);
                tree.mesh.bounds.maximum = ak_geo_scale(tree.mesh.bounds.maximum,2.0);
            }
            let begin: U64 = os_monotonic_ns();
            ak_tree_exposure(&mut tree.mesh);
            sky_num(cast<USize>((os_monotonic_ns()-begin)/1000000));
            let mut total: USize = 0;
            let mut lo: USize = 255;
            let mut hi: USize = 0;
            for j in 0..n {
                let level: USize = cast<USize>((tree.mesh.canopy.tint[j] >> 24) & 63);
                if tree.mesh.canopy.tint[j] != original[j] { return 8; }
                total = total+level;
                if level < lo { lo = level; }
                if level > hi { hi = level; }
            }
            sky_num(n); sky_num(lo); sky_num(total/n); sky_num(hi);
            os_console(utf8_bytes("\n"),false);
            if hi == lo || hi < 47 { return 7; }
        }
        resize(&mut tree.mesh.indices,0);
        ak_tree_exposure(&mut tree.mesh);
        for j in 0..n { if tree.mesh.canopy.tint[j] != original[j] { return 9; } }
        return 0;
    }
}
