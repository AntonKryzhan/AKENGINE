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
