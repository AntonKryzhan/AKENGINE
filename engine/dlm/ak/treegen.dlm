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
        return cast<U32>(floor(ak_geo_max_scalar(0.0,ak_geo_min_scalar(x,4.0))*255.75+0.5));
    }
    fn ak_tree_settings(doc: &JsonDocument, canopy: &mut AkCanopy) -> Bool {
        let w: USize = ak_gl_get(doc,doc.root,"wind");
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
                    if m == 2 { rgba = (rgba & U32(65280)) | U32(0xff0000ff); }
                    pixels[i] = rgba;
                }
                out.offset = out.offset+w*h*4;
                let image: AkTexture = ak_texture_build_semantic(AkImage(w,h,move pixels,true),&linear,m != 0,m == 1);
                out.materials.bytes = out.materials.bytes+len(&image.pixels)*4+len(&image.levels)*size_of<AkTextureLevel>();
                if out.materials.bytes > 268435456 || len(&image.levels) == 0 { return false; }
                push(&mut out.materials.images,move image);
            }
            push(&mut out.materials.entries,mat);
        }
        return true;
    }

    fn ak_tree_part(doc: &JsonDocument, id: USize, data_: Slice<U8>, out: &mut AkGlModel, level: &mut AkMeshLod, mat: USize) -> Bool {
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
            out.mesh.canopy.tint[base+i] = ak_tree_channel(color.x) | (ak_tree_channel(color.y)<<10) | (ak_tree_channel(color.z)<<20);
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
        out.mesh.canopy.key = ak_asset_hash(data_,U64(0x5645473300000001)) | U64(1);
        out.status = 0;
        return move out;
    }
}
