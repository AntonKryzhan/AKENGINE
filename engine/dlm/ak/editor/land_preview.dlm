module ak.editor.land_preview
import ak.editor.land_tree

native {
    // Orthographic orbit preview of the actual indexed mesh. Rebuild only on edits or orbit.
    fn ak_grove_view(out: &mut Buffer<U32>, mesh: &AkMesh, atlas: &Buffer<U32>, angle: F32) -> Unit {
        resize(out,0);
        if len(&mesh.indices) == 0 || len(atlas) != 32768 { return; }
        resize(out,50176);
        let mut zbuf: Buffer<F32> = buffer<F32>(50176);
        for i in 0..50176 {
            zbuf[i] = -100000.0;
            (*out)[i] = U32(0xff1c2631)+cast<U32>(i/3136)*U32(0x010101);
        }
        let center: AkVec3 = ak_geo_scale(ak_geo_add(mesh.bounds.minimum,mesh.bounds.maximum),0.5);
        let d: AkVec3 = ak_geo_subtract(mesh.bounds.maximum,mesh.bounds.minimum);
        let scale: F32 = 195.0/ak_geo_max_scalar(0.1,ak_geo_max_scalar(d.y+0.15*d.z,sqrt(d.x*d.x+d.z*d.z)));
        let mut vertices: Buffer<AkVec3> = buffer<AkVec3>(len(&mesh.vertices));
        let s: F32 = sin(angle); let c: F32 = cos(angle);
        for i in 0..len(&vertices) {
            let p: AkVec3 = ak_geo_subtract(mesh.vertices[i].position,center);
            let z: F32 = p.z*c-p.x*s;
            vertices[i] = AkVec3(112.0+scale*(p.x*c+p.z*s),112.0-scale*(p.y*0.989-z*0.148),z*0.989+p.y*0.148);
        }
        for i in 0..len(&mesh.indices)/3 {
            let ia: USize = cast<USize>(mesh.indices[3*i]); let ib: USize = cast<USize>(mesh.indices[3*i+1]);
            let ic: USize = cast<USize>(mesh.indices[3*i+2]);
            let a: AkVec3 = vertices[ia]; let b: AkVec3 = vertices[ib]; let p: AkVec3 = vertices[ic];
            let det: F32 = (b.x-a.x)*(p.y-a.y)-(p.x-a.x)*(b.y-a.y);
            if abs(det) < 0.00001 { continue; }
            let x0: USize = cast<USize>(floor(ak_math_clamp(ak_geo_min_scalar(a.x,ak_geo_min_scalar(b.x,p.x)),0.0,223.0)));
            let x1: USize = cast<USize>(floor(ak_math_clamp(ak_geo_max_scalar(a.x,ak_geo_max_scalar(b.x,p.x)),0.0,223.0)))+1;
            let y0: USize = cast<USize>(floor(ak_math_clamp(ak_geo_min_scalar(a.y,ak_geo_min_scalar(b.y,p.y)),0.0,223.0)));
            let y1: USize = cast<USize>(floor(ak_math_clamp(ak_geo_max_scalar(a.y,ak_geo_max_scalar(b.y,p.y)),0.0,223.0)))+1;
            let va: AkMeshVertex = mesh.vertices[ia]; let vb: AkMeshVertex = mesh.vertices[ib]; let vc: AkMeshVertex = mesh.vertices[ic];
            let light: F32 = 0.48+0.52*abs(ak_geo_dot(va.normal,AkVec3(-0.4,0.8,0.44)));
            for y in y0..y1 {
                for x in x0..x1 {
                    let dx: F32 = cast<F32>(x)+0.5-a.x; let dy: F32 = cast<F32>(y)+0.5-a.y;
                    let f: F32 = (dx*(p.y-a.y)-dy*(p.x-a.x))/det;
                    let g: F32 = ((b.x-a.x)*dy-(b.y-a.y)*dx)/det;
                    let t: F32 = 1.0-f-g;
                    if f < 0.0 || g < 0.0 || t < 0.0 { continue; }
                    let at: USize = y*224+x; let z: F32 = a.z*t+b.z*f+p.z*g;
                    if z <= zbuf[at] { continue; }
                    zbuf[at] = z;
                    let u: USize = cast<USize>(floor(F32(255.0)*ak_math_saturate(va.u*t+vb.u*f+vc.u*g)));
                    let v: USize = cast<USize>(floor(F32(127.0)*ak_math_saturate(va.v*t+vb.v*f+vc.v*g)));
                    let col: AkVec3 = ak_geo_scale(ak_texture_raw_pixel((*atlas)[v*256+u]).color,light);
                    (*out)[at] = ak_image_rgba(ak_texture_byte(col.z),ak_texture_byte(col.y),ak_texture_byte(col.x),255);
                }
            }
        }
    }
}
