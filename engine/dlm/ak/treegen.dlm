module ak.treegen
import ak.fbx
import std.json

native {
    // TGE1 planes are little endian and can start at any byte after the JSON header.
    fn ak_tree_float(data_: Slice<U8>, at: USize) -> F32 { return from_bits<F32>(ak_image_le32(data_,at)); }
    fn ak_tree_vec(data_: Slice<U8>, at: USize) -> AkVec3 {
        return AkVec3(ak_tree_float(data_,at),ak_tree_float(data_,at+4),ak_tree_float(data_,at+8));
    }
    fn ak_tree_bound(p: AkVec3) -> Bool {
        return ak_geo_vec_finite(p) && abs(p.x) <= 100000.0 && abs(p.y) <= 100000.0 && abs(p.z) <= 100000.0;
    }
    fn ak_tree_channel(x: F32) -> U32 {
        return bits(F32(8388608.0)+floor(ak_math_clamp(x,0.0,4.0)*255.75+0.5)) & U32(1023);
    }
    fn ak_tree_color(x: F32) -> U32 {
        return bits(F32(8388608.0)+floor(ak_math_clamp(x,0.0,4.0)*63.75+0.5)) & U32(255);
    }
    // In TGE1 a material name identifies the section, independently of leaf colour.
    fn ak_tree_class(name: Slice<U8>) -> U32 {
        if ak_text_equal(name,utf8_bytes("leaf")) || ak_text_equal(name,utf8_bytes("needle")) ||
            ak_text_equal(name,utf8_bytes("leaves")) || ak_text_equal(name,utf8_bytes("grass")) { return U32(0x40000000); }
        if ak_text_equal(name,utf8_bytes("bark")) || ak_text_equal(name,utf8_bytes("wood")) { return U32(0x80000000); }
        return 0;
    }

    fn ak_tree_factor(doc: &JsonDocument, id: USize, fallback: F32, limit: F32) -> F32 {
        let x: F32 = ak_gl_number(doc,id,fallback);
        if !is_finite(x) { return fallback; }
        return ak_math_clamp(x,0.0,limit);
    }

    fn ak_tree_back(doc: &JsonDocument, project: USize) -> U32 {
        let text: Slice<U8> = json_text(doc,ak_gl_get(doc,project,"underside"));
        if len(text) != 7 || text[0] != 35 { return 0; }
        let mix_: F32 = ak_tree_factor(doc,ak_gl_get(doc,project,"undersideMix"),0.0,1.0);
        let mut packed: U32 = ak_texture_byte(mix_) << 24;
        for c in 0..3 {
            let hi: U32 = ak_gl_hex(text[1+c*2]);
            let lo: U32 = ak_gl_hex(text[2+c*2]);
            if hi > 15 || lo > 15 { return 0; }
            packed = packed | ((hi*16+lo) << cast<U32>(8*c));
        }
        return packed;
    }

    fn ak_tree_settings(doc: &JsonDocument, canopy: &mut AkCanopy) -> Bool {
        let w: USize = ak_gl_get(doc,doc.root,"wind");
        canopy.ground_cover = ak_gl_uint(doc,doc.root,"akMeadow",0) == 1;
        let project: USize = ak_gl_get(doc,doc.root,"akProject");
        canopy.transmission = ak_tree_factor(doc,ak_gl_get(doc,project,"transmission"),1.0,2.0);
        canopy.underside = ak_tree_back(doc,project);
        canopy.height = ak_gl_number(doc,ak_gl_get(doc,doc.root,"height"),0.0);
        canopy.strength = ak_gl_number(doc,ak_gl_get(doc,w,"strength"),0.78);
        canopy.direction = ak_gl_number(doc,ak_gl_get(doc,w,"direction"),0.0);
        canopy.speed = ak_gl_number(doc,ak_gl_get(doc,w,"speed"),1.0);
        canopy.flutter = ak_gl_number(doc,ak_gl_get(doc,w,"flutter"),1.0);
        canopy.hz = ak_gl_number(doc,ak_gl_get(doc,w,"flutterHz"),0.0);
        if !ak_tree_bound(AkVec3(canopy.height,canopy.direction,canopy.speed)) || canopy.height <= 0.0 ||
            !ak_tree_bound(AkVec3(canopy.strength,canopy.flutter,canopy.hz)) || canopy.strength < 0.0 ||
            canopy.hz < 0.0 || canopy.speed < 0.0 || canopy.flutter < 0.0 { return false; }
        let rigid: JsonNode = json_node(doc,ak_gl_get(doc,w,"rigid"));
        if rigid.kind == 2 && rigid.offset == 1 { canopy.strength = 0.0; canopy.flutter = 0.0; }
        let caps: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"capsules"));
        if len(&caps) > 8192 { return false; }
        for i in 0..len(&caps) {
            let mut xyz: Array<F32,16> = zero<Array<F32,16>>();
            if !ak_gl_vector(doc,ak_gl_get(doc,caps[i],"start"),3,&mut xyz) { return false; }
            let a: AkVec3 = AkVec3(xyz[0],xyz[1],xyz[2]);
            if !ak_gl_vector(doc,ak_gl_get(doc,caps[i],"end"),3,&mut xyz) { return false; }
            let b: AkVec3 = AkVec3(xyz[0],xyz[1],xyz[2]);
            let r: F32 = ak_gl_number(doc,ak_gl_get(doc,caps[i],"radius"),0.0);
            if !ak_tree_bound(a) || !ak_tree_bound(b) || !is_finite(r) || r <= 0.0 || r > 10000.0 { return false; }
            push(&mut canopy.capsules,AkPlantCapsule(a,b,r,ak_gl_eq(doc,ak_gl_get(doc,caps[i],"part"),"trunk")));
        }
        return true;
    }

    fn ak_tree_maps(doc: &JsonDocument, materials: &Buffer<USize>, data_: Slice<U8>, out: &mut AkGlModel) -> Bool {
        let linear: Array<F32,256> = ak_texture_linear();
        for j in 0..len(materials) {
            let id: USize = materials[j];
            let name: Slice<U8> = json_text(doc,ak_gl_get(doc,id,"name"));
            if len(name) == 0 { return false; }
            for k in 0..j {
                if ak_text_equal(name,json_text(doc,ak_gl_get(doc,materials[k],"name"))) { return false; }
            }
            let kind: U32 = ak_tree_class(name);
            let maps: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,id,"maps"));
            if len(&maps) != 3 { return false; }
            let base: USize = len(&out.materials.images)+1;
            let mut mat: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            mat.texture.index = base;
            mat.maps.images[0] = base+1; mat.maps.images[1] = base+2;
            mat.surface.roughness = 1.0;
            mat.surface.opacity = ak_gl_number(doc,ak_gl_get(doc,id,"opacity"),1.0);
            if !ak_gl_unit(mat.surface.opacity) { return false; }
            for m in 0..3 {
                let w: USize = ak_gl_uint(doc,maps[m],"width",0);
                let h: USize = ak_gl_uint(doc,maps[m],"height",0);
                if w == 0 || h == 0 || w > 8192 || h > 8192 || w*h > (len(data_)-out.offset)/4 ||
                    w*h > (268435456-out.materials.bytes)/4 { return false; }
                let mut pixels: Buffer<U32> = buffer<U32>(w*h);
                for i in 0..w*h {
                    let mut rgba: U32 = ak_image_le32(data_,out.offset+i*4);
                    if m == 2 {
                        // Keep authored occlusion (R) and roughness (G). The
                        // metallic channel stays zero for these dielectrics.
                        if kind != 0 { rgba = (rgba & U32(65535)) | U32(0xff000000); }
                        else { rgba = (rgba & U32(65280)) | U32(0xff0000ff); }
                    }
                    pixels[i] = rgba;
                }
                out.offset = out.offset+w*h*4;
                let mut image: AkTexture = ak_texture_build_semantic(AkImage(w,h,move pixels,true),&linear,m != 0,m == 1);
                if m == 0 && kind == U32(0x40000000) { ak_texture_leaf_coverage(&mut image); }
                out.materials.bytes = out.materials.bytes+len(&image.pixels)*4+len(&image.levels)*size_of<AkTextureLevel>();
                if out.materials.bytes > 268435456 || len(&image.levels) == 0 { return false; }
                push(&mut out.materials.images,move image);
            }
            push(&mut out.materials.entries,mat);
        }
        return true;
    }

    fn ak_tree_part(doc: &JsonDocument, id: USize, data_: Slice<U8>, out: &mut AkGlModel, level: &mut AkMeshLod, mat: USize) -> Bool {
        let mut kind: U32 = 0;
        if !out.mesh.canopy.ground_cover { kind = ak_tree_class(json_text(doc,ak_gl_get(doc,id,"name"))); }
        let n: USize = ak_gl_uint(doc,id,"n",0);
        let count: USize = ak_gl_uint(doc,id,"i",0);
        let base: USize = len(&out.mesh.vertices);
        let at: USize = out.offset;
        if n == 0 || count == 0 || count%3 != 0 || n > 4194304-base || count > 12582912 ||
            48*n+4*count > len(data_)-at { return false; }
        resize(&mut out.mesh.vertices,base+n);
        resize(&mut out.mesh.canopy.tint,base+n);
        resize(&mut out.mesh.canopy.wind,base+n);
        for i in 0..n {
            let p: AkVec3 = ak_tree_vec(data_,at+i*12);
            let normal: AkVec3 = ak_tree_vec(data_,at+n*12+i*12);
            let color: AkVec3 = ak_tree_vec(data_,at+n*24+i*12);
            let u: F32 = ak_tree_float(data_,at+n*36+i*8);
            let v: F32 = ak_tree_float(data_,at+n*36+i*8+4);
            if !ak_tree_bound(p) || !ak_tree_bound(normal) || !ak_tree_bound(color) || !ak_tree_bound(AkVec3(u,v,0.0)) { return false; }
            out.mesh.vertices[base+i] = AkMeshVertex(p,normal,u,1.0-v);
            // Pack once on import. Unclassified TGE1 and meadow tiles keep the RGB10 format.
            if kind == 0 {
                out.mesh.canopy.tint[base+i] = ak_tree_channel(color.x) | (ak_tree_channel(color.y)<<10) | (ak_tree_channel(color.z)<<20);
            } else {
                out.mesh.canopy.tint[base+i] = kind | U32(0x3f000000) | ak_tree_color(color.x) |
                    (ak_tree_color(color.y)<<8) | (ak_tree_color(color.z)<<16);
            }
            out.mesh.canopy.wind[base+i] = ak_image_le32(data_,at+n*44+i*4);
            out.mesh.bounds = ak_geo_expand(out.mesh.bounds,p);
        }
        let first: USize = len(&level.indices);
        resize(&mut level.indices,first+count);
        for i in 0..count {
            let index: U32 = ak_image_le32(data_,at+n*48+i*4);
            if cast<USize>(index) >= n { return false; }
            level.indices[first+i] = cast<U32>(base)+index;
        }
        level.ranges[mat] = AkMeshRange(first,count,mat);
        out.offset = at+n*48+count*4;
        return true;
    }

    fn ak_treegen_load(data_: Slice<U8>) -> AkGlModel {
        let mut out: AkGlModel = zero<AkGlModel>();
        out.status = -48;
        if len(data_) < 10 || len(data_) > 268435456 || ak_image_le32(data_,0) != U32(0x31454754) { return move out; }
        let size: USize = cast<USize>(ak_image_le32(data_,4));
        if size < 2 || size > 16777216 || size > len(data_)-8 { return move out; }
        let doc: JsonDocument = json_parse(slice(&data_,8,size),JsonLimits(size,262144,96));
        if doc.error.code != 0 || json_node(&doc,ak_gl_get(&doc,doc.root,"recipe")).kind != 6 ||
            !ak_tree_settings(&doc,&mut out.mesh.canopy) { out.offset = 8+doc.error.offset; return move out; }
        let materials: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,doc.root,"materials"));
        let levels: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,doc.root,"levels"));
        out.offset = 8+size;
        if len(&materials) == 0 || len(&materials) > 16 || len(&levels) == 0 || len(&levels) > 8 ||
            !ak_tree_maps(&doc,&materials,data_,&mut out) { return move out; }
        out.mesh.bounds = ak_geo_empty_aabb();
        for l in 0..len(&levels) {
            let below: F32 = ak_gl_number(&doc,ak_gl_get(&doc,levels[l],"below"),1.0);
            if !ak_gl_unit(below) || (l > 0 && below > out.mesh.canopy.below[l-1]) { return move out; }
            out.mesh.canopy.below[l] = below;
            let parts: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,levels[l],"parts"));
            if len(&parts) == 0 || len(&parts) > len(&materials) { return move out; }
            let mut level: AkMeshLod = zero<AkMeshLod>();
            resize(&mut level.ranges,len(&materials));
            let mut next: USize = 0;
            for j in 0..len(&parts) {
                let name: Slice<U8> = json_text(&doc,ak_gl_get(&doc,parts[j],"name"));
                while next < len(&materials) && !ak_text_equal(name,json_text(&doc,ak_gl_get(&doc,materials[next],"name"))) { next = next+1; }
                if next == len(&materials) || !ak_tree_part(&doc,parts[j],data_,&mut out,&mut level,next) { return move out; }
                next = next+1;
            }
            if l == 0 {
                if len(&parts) != len(&materials) { return move out; }
                out.mesh.indices = move level.indices;
                out.mesh.ranges = move level.ranges;
            } else {
                level.error = out.mesh.canopy.height*(1.0-below)*0.01;
                push(&mut out.mesh.levels,move level);
            }
        }
        if out.offset != len(data_) || !ak_mesh_validate(&out.mesh,len(&materials)) { return move out; }
        if out.mesh.canopy.ground_cover {
            // Culling and Morton batches see the unbent mesh. Its roots
            // are displaced vertically by the landscape in the vertex stage.
            let pad: F32 = ak_gl_number(&doc,ak_gl_get(&doc,doc.root,"terrainMargin"),0.0);
            if !is_finite(pad) || pad < 0.0 || pad > 1000.0 { return move out; }
            out.mesh.bounds.minimum.y = out.mesh.bounds.minimum.y-pad;
            out.mesh.bounds.maximum.y = out.mesh.bounds.maximum.y+pad;
        }
        if !out.mesh.canopy.ground_cover { ak_tree_exposure(&mut out.mesh); }
        out.mesh.canopy.key = ak_asset_hash(data_,U64(0x5645473300000001)) | U64(1);
        out.status = 0;
        return move out;
    }

    // Exact integers below 32768 occupy the low mantissa at 2^23.
    // Avoid three long-double checked conversions per lookup.
    fn ak_tree_cell(x: F32, y: F32, z: F32) -> USize {
        return cast<USize>(bits(F32(8388608.0)+(x+z*32.0+y*1024.0)) & U32(32767));
    }

    // Only LOD0 contributes area. Coarse cards and branch billboards can
    // receive this field without changing the transmittance when LOD switches.
    fn ak_tree_leaf_area(field_: &mut Buffer<F32>, p: AkVec3, area: F32) -> Unit {
        let idx: USize = ak_tree_cell(floor(p.x+0.5),floor(p.y+0.5),floor(p.z+0.5));
        field_[idx] = field_[idx]+area;
    }

    // Two 32x32 slices per direction. The border admits open sky. Each
    // diagonal crosses sqrt(2) times the optical length of the vertical ray.
    fn ak_tree_sweep(field_: &mut Buffer<F32>) -> Unit {
        let mut rays: Buffer<F32> = buffer<F32>(10240);
        for i in 0..10240 { rays[i] = 1.0; }
        for row in 0..30 {
            let above: USize = (row%2)*5120;
            let below: USize = 5120-above;
            for z in 1..31 {
                for x in 1..31 {
                    let cell: USize = z*32+x;
                    let at: USize = cell+(30-row)*1024;
                    let src: USize = above+cell;
                    let dst: USize = below+cell;
                    let top: F32 = rays[src];
                    let east: F32 = rays[src+1024+1];
                    let west: F32 = rays[src+2048-1];
                    let north: F32 = rays[src+3072+32];
                    let south: F32 = rays[src+4096-32];
                    // Average projected area of cutout leaf surfaces. Sample
                    // the cell midpoint before propagating through its remainder.
                    let tau: F32 = ak_geo_min_scalar(6.0,field_[at]*0.018);
                    let mut v: F32 = 1.0;
                    let mut d: F32 = 1.0;
                    if tau > 0.0 { v = exp(-tau); d = exp(-1.41421356*tau); }
                    field_[at] = top*(0.32*v)+(east+west+north+south)*(0.17*d);
                    rays[dst] = top*v*v;
                    rays[dst+1024] = east*d*d;
                    rays[dst+2048] = west*d*d;
                    rays[dst+3072] = north*d*d;
                    rays[dst+4096] = south*d*d;
                }
            }
        }
    }

    fn ak_tree_sky_sample(field_: &Buffer<F32>, p: AkVec3) -> U8 {
        let x: F32 = floor(p.x);
        let y: F32 = floor(p.y);
        let z: F32 = floor(p.z);
        let a: USize = ak_tree_cell(x,y,z);
        let b: USize = a+1024;
        let u: F32 = p.x-x;
        let v: F32 = p.z-z;
        let low: F32 = ak_math_lerp(ak_math_lerp(field_[a],field_[a+1],u),ak_math_lerp(field_[a+32],field_[a+33],u),v);
        let high: F32 = ak_math_lerp(ak_math_lerp(field_[b],field_[b+1],u),ak_math_lerp(field_[b+32],field_[b+33],u),v);
        let value: F32 = ak_math_saturate(ak_math_lerp(low,high,p.y-y));
        return cast<U8>(bits(F32(8388608.0)+floor(value*255.0+0.5)) & U32(255));
    }

    fn ak_tree_exposure(mesh: &mut AkMesh) -> Unit {
        if mesh.canopy.ground_cover || len(&mesh.vertices) != len(&mesh.canopy.tint) || len(&mesh.indices) < 3 { return; }
        let e: AkVec3 = ak_geo_subtract(mesh.bounds.maximum,mesh.bounds.minimum);
        let span: F32 = ak_geo_max_scalar(e.x,ak_geo_max_scalar(e.y,e.z));
        if !ak_geo_vec_finite(e) || span <= 0.00001 || e.x < 0.0 || e.y < 0.0 || e.z < 0.0 { return; }
        // Mesh bounds include all levels. The 1.5-cell border leaves room
        // for nearest-centre splats, neighbouring rays and trilinear reads.
        let scale: F32 = 28.0/span;
        let origin: AkVec3 = mesh.bounds.minimum;
        let bias: AkVec3 = ak_geo_subtract(AkVec3(15.5,15.5,15.5),ak_geo_scale(e,0.5*scale));
        let mut field_: Buffer<F32> = buffer<F32>(32768);
        let mut found: Bool = false;
        // Import has checked the input positions, indices and section bounds.
        for j in 0..(len(&mesh.indices)/3) {
            let i: USize = cast<USize>(mesh.indices[j*3]);
            if (mesh.canopy.tint[i] & U32(0x40000000)) == 0 { continue; }
            let a: AkVec3 = mesh.vertices[i].position;
            let ab: AkVec3 = ak_geo_subtract(mesh.vertices[cast<USize>(mesh.indices[j*3+1])].position,a);
            let ac: AkVec3 = ak_geo_subtract(mesh.vertices[cast<USize>(mesh.indices[j*3+2])].position,a);
            let area: F32 = ak_geo_length(ak_geo_cross(ab,ac))*(0.5*scale*scale);
            if area <= 0.0 { continue; }
            found = true;
            let p: AkVec3 = ak_geo_add(bias,ak_geo_scale(ak_geo_subtract(a,origin),scale));
            let q: AkVec3 = ak_geo_scale(ak_geo_add(ab,ac),scale/3.0);
            if area < 0.5 { ak_tree_leaf_area(&mut field_,ak_geo_add(p,q),area); }
            else {
                // Large leaf sprays use three interior quadrature samples.
                let s: AkVec3 = ak_geo_add(p,ak_geo_scale(q,0.5));
                ak_tree_leaf_area(&mut field_,s,area/3.0);
                ak_tree_leaf_area(&mut field_,ak_geo_add(s,ak_geo_scale(ab,scale*0.5)),area/3.0);
                ak_tree_leaf_area(&mut field_,ak_geo_add(s,ak_geo_scale(ac,scale*0.5)),area/3.0);
            }
        }
        if !found { return; }
        ak_tree_sweep(&mut field_);
        for i in 0..len(&mesh.vertices) {
            let p: AkVec3 = ak_geo_add(bias,ak_geo_scale(ak_geo_subtract(mesh.vertices[i].position,origin),scale));
            let tint: U32 = mesh.canopy.tint[i];
            if (tint >> 30) != 0 {
                let sky: U32 = cast<U32>(ak_tree_sky_sample(&field_,p)) >> 2;
                mesh.canopy.tint[i] = (tint & U32(0xc0ffffff)) | (sky << 24);
            }
        }
    }
}
