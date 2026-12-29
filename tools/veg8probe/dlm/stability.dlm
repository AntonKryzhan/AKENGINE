module ak.veg8_stability
import ak.world
import ak.treegen
import std.json

native {
    // Synthetic TGE1 part with a one-byte prefix, three vertices and 18 indices.
    // Cover both the first SIMD packet and the scalar tail, with a nonzero base.
    fn part(bad: USize, truncated: Bool) -> Bool {
        let doc: JsonDocument = json_parse(utf8_bytes("{\"n\":3,\"i\":18}"),JsonLimits(128,32,8));
        if doc.error.code != 0 { return false; }
        let mut file: Buffer<U8> = buffer<U8>(1+3*48+4*18);
        for i in 0..18 { file[145+4*i] = cast<U8>(i%3); }
        if bad < 18 { file[145+4*bad+3] = 128; }
        if truncated { resize(&mut file,3*48+4*18); }
        let mut out: AkGlModel = zero<AkGlModel>();
        out.offset = 1; out.mesh.canopy.ground_cover = true;
        resize(&mut out.mesh.vertices,2);
        let mut level: AkMeshLod = zero<AkMeshLod>();
        resize(&mut level.ranges,1);
        push(&mut level.indices,U32(1));
        let ok: Bool = ak_tree_part(&doc,doc.root,slice(&file,0,len(&file)),&mut out,&mut level,0);
        if bad < 18 || truncated { return !ok; }
        if !ok || out.offset != len(&file) || len(&level.indices) != 19 || level.indices[0] != 1 { return false; }
        for i in 0..18 { if level.indices[1+i] != cast<U32>(2+i%3) { return false; } }
        return true;
    }

    fn main() -> I32 {
        for bad in 0..19 { if !part(bad,false) { return 1; } }
        if !part(18,true) { return 2; }
        let mut t: AkTerrain = ak_terrain_generate(16,180.0,2.0,34);
        if !ak_terrain_sample(&t,90.0,90.0).hit { return 3; }
        resize(&mut t.paint,289);
        resize(&mut t.layers,1);
        t.layers[0].channel = 4;
        for n in 0..194 {
            resize(&mut t.layers[0].mask,n);
            resize(&mut t.layers[0].pixels,n);
            resize(&mut t.layers[0].pbr,n);
            for i in 0..n {
                t.layers[0].mask[i] = cast<U8>(i+1);
                t.layers[0].pixels[i] = cast<U32>(n+i);
                t.layers[0].pbr[i] = U32(0x80000000) | cast<U32>(i);
            }
            t.paint[n] = cast<U32>(n+1);
            let mut copy: AkTerrain = ak_terrain_copy(&t);
            for j in 0..289 {
                if copy.paint[j] != t.paint[j] || bits(copy.heights[j]) != bits(t.heights[j]) { return 4; }
            }
            for j in 0..n {
                if copy.layers[0].mask[j] != t.layers[0].mask[j] || copy.layers[0].pixels[j] != t.layers[0].pixels[j] ||
                    copy.layers[0].pbr[j] != t.layers[0].pbr[j] { return 5; }
            }
            copy.paint[n] = 0;
            if t.paint[n] == 0 { return 6; }
        }
        if ak_terrain_stamp(&mut t,4,0.0,0.0,from_bits<F32>(U32(1)),1.0,0.0,1.0,0,false) { return 7; }
        resize(&mut t.heights,0);
        if ak_terrain_sample(&t,0.0,0.0).hit { return 8; }
        return 0;
    }
}
