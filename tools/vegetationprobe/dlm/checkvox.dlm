module ak.checkvox
import ak.scene
import ak.residency
import ak.treegen
import std.native_os

native {
    // Derive the cell from the normalized position independently of the
    // encoder. Degenerate extents belong to the uppermost cell.
    fn offset(c: F32, r: F32) -> U32 {
        if r == 0.0 { return 3; }
        return cast<U32>(ak_math_clamp(floor(2.0*c/r+2.0),0.0,3.0));
    }

    // Check each corner and the centroid against the encoded occupancy.
    // Derive maximum displacements from the coefficients in ak_instance.glsl.
    fn verify(mesh: &AkMesh, ids: &Buffer<U32>, start: USize, n: USize, first: USize) -> Bool {
        let words: &Buffer<U32> = &mesh.canopy.assemblies;
        let nv: USize = len(&mesh.vertices);
        for i in 0..n {
            let pos: USize = (start+i)*12;
            let center: AkVec3 = AkVec3(from_bits<F32>((*words)[pos]),from_bits<F32>((*words)[pos+1]),from_bits<F32>((*words)[pos+2]));
            let extent: AkVec3 = AkVec3(from_bits<F32>((*words)[pos+4]),from_bits<F32>((*words)[pos+5]),from_bits<F32>((*words)[pos+6]));
            let p: F32 = from_bits<F32>((*words)[pos+3]);
            let h: F32 = from_bits<F32>((*words)[pos+7]);
            let base: USize = first+cast<USize>((*words)[pos+10]);
            let size: USize = cast<USize>((*words)[pos+11]);
            for j in 0..(size/3) {
                let mut a: AkVec3 = zero<AkVec3>();
                for k in 0..4 {
                    let mut v: AkMeshVertex = zero<AkMeshVertex>();
                    let mut w: U32 = 0;
                    if k == 3 {
                        v.position = ak_geo_scale(a,1.0/3.0);
                    } else {
                        let id: USize = cast<USize>(ids[base+j*3+k]);
                        if id < nv {
                            v = mesh.vertices[id]; w = mesh.canopy.wind[id];
                        } else {
                            v = mesh.canopy.splats[id-nv].point; w = mesh.canopy.splats[id-nv].wind;
                        }
                        a = ak_geo_add(a,v.position);
                    }
                    let diff: AkVec3 = ak_geo_subtract(v.position,center);
                    let x: U32 = offset(diff.x,extent.x);
                    let y: U32 = offset(diff.y,extent.y);
                    let z: U32 = offset(diff.z,extent.z);
                    let mask: U32 = (*words)[pos+8+cast<USize>(z/2)];
                    if (mask & (U32(1) << (x+4*y+16*(z%2)))) == 0 { return false; }
                    let f: F32 = ak_math_clamp(v.position.y/ak_geo_max_scalar(0.001,mesh.canopy.height),0.0,1.0);
                    let gust: F32 = 1.42;
                    let tip: F32 = cast<F32>(w & 255)/255.0;
                    let bend: F32 = mesh.canopy.strength*ak_geo_min_scalar(1.0,mesh.canopy.height*0.55)*(0.084+0.112*gust+0.047)*f*f;
                    let flutter: F32 = mesh.canopy.strength*mesh.canopy.flutter*tip*tip*cast<F32>(w>>24)/255.0*
                        (0.055+0.13*cast<F32>((w>>16)&255)/255.0)*(0.78+0.27*gust)*(1.34*ak_geo_length(v.normal)+0.48);
                    if abs(diff.x)+bend+flutter > extent.x+p || abs(diff.y)+flutter > extent.y+h ||
                        abs(diff.z)+bend+flutter > extent.z+p { return false; }
                }
            }
        }
        return true;
    }

    // Input is one TGE1 path. On success print the total number of children.
    // Exit codes 4, 5 and 6 identify source, authored tier and proxy failures.
    fn main() -> I32 {
        if os_arg_count() != 1 { return 1; }
        let path: Buffer<U8> = os_arg(0);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),268435456);
        if file.status != 0 || len(&file.bytes) < 10 { return 2; }
        let bytes: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
        let tree: AkGlModel = ak_treegen_load(bytes);
        if tree.status != 0 { return 3; }
        let mesh: &AkMesh = &tree.mesh;
        for i in 0..len(&mesh.canopy.crown) {
            let node: AkCrownCluster = mesh.canopy.crown[i];
            if node.level == 0 {
                if !verify(mesh,&mesh.indices,node.assembly,node.pieces,node.first) { return 4; }
            } else {
                if !verify(mesh,&mesh.levels[node.level-1].indices,node.assembly,node.pieces,node.first) { return 5; }
            }
            if !verify(mesh,&mesh.canopy.reduced,node.assembly+node.pieces,node.proxies,node.coarse) { return 6; }
        }
        let mut line: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut line,cast<U64>(len(&tree.mesh.canopy.assemblies)/12));
        os_console(slice(&line,0,len(&line)),true);
        return 0;
    }
}
