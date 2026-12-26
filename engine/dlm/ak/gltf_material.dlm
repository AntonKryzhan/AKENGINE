module ak.gltf_material
import ak.gltf_data

native {
    record AkGlMaterials repr(C) { entries: Buffer<AkMeshMaterial>; images: Buffer<AkTexture>; bytes: USize; }
    record AkGlImageSlot repr(C) { opaque: USize; raw: USize; normal: USize; blend: USize; mask: USize; cutoff: F32; alpha: F32; }
    record AkGlTextureTable repr(C) { images: Buffer<USize>; textures: Buffer<USize>; samplers: Buffer<USize>; cache: Buffer<AkGlImageSlot>; }

    fn ak_gl_bitmap(bytes: Slice<U8>) -> AkImage {
        if len(bytes) >= 2 && bytes[0] == 255 && bytes[1] == 216 { return ak_image_composite(bytes); }
        return ak_image_png(bytes);
    }

    fn ak_gl_image(file: &mut AkGlFile, source: &mut AkAssetSource, owner: Slice<U8>, id: USize) -> AkImage {
        let uri: USize = ak_gl_get(&file.json,id,"uri");
        if uri != 0 {
            let bytes: Buffer<U8> = ak_gl_uri(source,owner,json_text(&file.json,uri),268435456-file.used,&mut file.names);
            return ak_gl_bitmap(slice(&bytes,0,len(&bytes)));
        }
        let index: USize = ak_gl_uint(&file.json,id,"bufferView",len(&file.views));
        if index >= len(&file.views) { return zero<AkImage>(); }
        let v: AkGlView = file.views[index];
        return ak_gl_bitmap(slice(&file.blobs[v.blob].bytes,v.start,v.length));
    }

    fn ak_gl_texture(file: &mut AkGlFile, source: &mut AkAssetSource, owner: Slice<U8>, table: &mut AkGlTextureTable,
        texture: USize, mode: USize, cutoff: F32, alpha: F32, out: &mut AkGlMaterials, item: &mut AkMeshMaterial) -> Bool {
        let index: USize = ak_gl_uint(&file.json,texture,"index",len(&table.textures));
        if index >= len(&table.textures) || ak_gl_uint(&file.json,texture,"texCoord",0) != 0 { return false; }
        let id: USize = table.textures[index];
        let image_id: USize = ak_gl_uint(&file.json,id,"source",len(&table.images));
        if image_id >= len(&table.images) { return false; }
        let sampler: USize = ak_gl_uint(&file.json,id,"sampler",len(&table.samplers));
        if sampler < len(&table.samplers) {
            item.texture.clamp_ = ak_gl_uint(&file.json,table.samplers[sampler],"wrapS",10497) == 33071 &&
                ak_gl_uint(&file.json,table.samplers[sampler],"wrapT",10497) == 33071;
        }
        let mut slot: AkGlImageSlot = table.cache[image_id];
        if mode == 4 { item.texture.index = slot.normal; }
        else if mode == 3 { item.texture.index = slot.raw; }
        else if mode == 0 { item.texture.index = slot.opaque; }
        else if mode == 2 { item.texture.index = slot.blend; }
        else if slot.cutoff == cutoff && slot.alpha == alpha { item.texture.index = slot.mask; }
        if item.texture.index != 0 { return true; }
        let before: USize = len(&file.names);
        let mut image: AkImage = ak_gl_image(file,source,owner,table.images[image_id]);
        if !image.valid || len(&image.pixels)*6 > 268435456-out.bytes { return false; }
        if mode != 2 {
            for i in 0..len(&image.pixels) {
                let v: U32 = image.pixels[i];
                let mut a: U32 = 0xff000000;
                if mode == 1 && cast<F32>(v >> 24)*alpha < 255.0*cutoff { a = 0; }
                image.pixels[i] = (v & U32(0xffffff)) | a;
            }
        }
        let linear: Array<F32,256> = ak_texture_linear();
        let mut options: AkTextureImport = zero<AkTextureImport>();
        if len(&file.names) > before { options = ak_texture_options(source,slice(&file.names[before].bytes,0,len(&file.names[before].bytes))); }
        else { options = ak_texture_options(source,owner); }
        let map: AkTexture = ak_texture_import(move image,&linear,mode >= 3,mode == 4,options);
        let size: USize = len(&map.pixels)*4+len(&map.levels)*size_of<AkTextureLevel>();
        if size > 268435456-out.bytes { return false; }
        out.bytes = out.bytes+size;
        item.texture.index = len(&out.images)+1;
        if mode == 4 { slot.normal = item.texture.index; }
        else if mode == 3 { slot.raw = item.texture.index; }
        else if mode == 0 { slot.opaque = item.texture.index; }
        else if mode == 2 { slot.blend = item.texture.index; }
        else { slot.mask = item.texture.index; slot.cutoff = cutoff; slot.alpha = alpha; }
        table.cache[image_id] = slot;
        push(&mut out.images,move map);
        return true;
    }

    fn ak_gl_unit(v: F32) -> Bool { return is_finite(v) && v >= 0.0 && v <= 1.0; }

    fn ak_gl_materials(file: &mut AkGlFile, source: &mut AkAssetSource, owner: Slice<U8>, out: &mut AkGlMaterials) -> Bool {
        let root: USize = file.json.root;
        let materials: Buffer<USize> = ak_gl_array(&file.json,ak_gl_get(&file.json,root,"materials"));
        let mut table: AkGlTextureTable = AkGlTextureTable(ak_gl_array(&file.json,ak_gl_get(&file.json,root,"images")),
            ak_gl_array(&file.json,ak_gl_get(&file.json,root,"textures")),ak_gl_array(&file.json,ak_gl_get(&file.json,root,"samplers")),
            buffer<AkGlImageSlot>(0));
        let count: USize = len(&table.images);
        resize(&mut table.cache,count);
        let mut base: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        base.surface.roughness = 1.0;
        base.surface.metallic = 1.0;
        push(&mut out.entries,base);
        for i in 0..len(&materials) {
            let id: USize = materials[i];
            let pbr: USize = ak_gl_get(&file.json,id,"pbrMetallicRoughness");
            let mut item: AkMeshMaterial = base;
            item.surface.roughness = ak_gl_number(&file.json,ak_gl_get(&file.json,pbr,"roughnessFactor"),1.0);
            item.surface.metallic = ak_gl_number(&file.json,ak_gl_get(&file.json,pbr,"metallicFactor"),1.0);
            if !ak_gl_unit(item.surface.roughness) || !ak_gl_unit(item.surface.metallic) { return false; }
            let mut v: Array<F32,16> = zero<Array<F32,16>>();
            let color: USize = ak_gl_get(&file.json,pbr,"baseColorFactor");
            let mut alpha: F32 = 1.0;
            if color != 0 {
                if !ak_gl_vector(&file.json,color,4,&mut v) { return false; }
                for j in 0..4 { if !ak_gl_unit(v[j]) { return false; } }
                item.diffuse = AkVec3(v[0],v[1],v[2]);
                alpha = v[3];
            }
            let emission: USize = ak_gl_get(&file.json,id,"emissiveFactor");
            if emission != 0 {
                if !ak_gl_vector(&file.json,emission,3,&mut v) { return false; }
                if !ak_gl_unit(v[0]) || !ak_gl_unit(v[1]) || !ak_gl_unit(v[2]) { return false; }
                item.surface.emission = AkVec3(v[0],v[1],v[2]);
            }
            let mode_id: USize = ak_gl_get(&file.json,id,"alphaMode");
            let mut mode: USize = 0;
            if ak_gl_eq(&file.json,mode_id,"BLEND") { mode = 2; item.surface.blend = true; item.surface.opacity = alpha; }
            else if ak_gl_eq(&file.json,mode_id,"MASK") { mode = 1; }
            else if mode_id != 0 && !ak_gl_eq(&file.json,mode_id,"OPAQUE") { return false; }
            let cutoff: F32 = ak_gl_number(&file.json,ak_gl_get(&file.json,id,"alphaCutoff"),0.5);
            if !is_finite(cutoff) || cutoff < 0.0 { return false; }
            let map: USize = ak_gl_get(&file.json,pbr,"baseColorTexture");
            if map != 0 {
                if !ak_gl_texture(file,source,owner,&mut table,map,mode,cutoff,alpha,out,&mut item) { return false; }
            } else if mode == 1 && alpha < cutoff { item.surface.opacity = 0.0; item.surface.blend = true; }
            let maps: Array<USize,4> = array<Array<USize,4>>(ak_gl_get(&file.json,id,"normalTexture"),
                ak_gl_get(&file.json,pbr,"metallicRoughnessTexture"),ak_gl_get(&file.json,id,"occlusionTexture"),
                ak_gl_get(&file.json,id,"emissiveTexture"));
            for j in 0..4 {
                if maps[j] == 0 { continue; }
                let mut sample: AkMeshMaterial = base;
                let mut usage: USize = 3;
                if j == 0 { usage = 4; }
                if j == 3 { usage = 0; }
                if !ak_gl_texture(file,source,owner,&mut table,maps[j],usage,0.0,1.0,out,&mut sample) { return false; }
                item.maps.images[j] = sample.texture.index;
                if sample.texture.clamp_ { item.maps.clamp_mask = item.maps.clamp_mask | (U32(1) << cast<U32>(j)); }
                if j == 0 {
                    item.maps.normal_scale = ak_gl_number(&file.json,ak_gl_get(&file.json,maps[j],"scale"),1.0);
                    if !is_finite(item.maps.normal_scale) { return false; }
                }
                if j == 2 {
                    item.maps.occlusion = ak_gl_number(&file.json,ak_gl_get(&file.json,maps[j],"strength"),1.0);
                    if !ak_gl_unit(item.maps.occlusion) { return false; }
                }
            }
            push(&mut out.entries,item);
        }
        return true;
    }

    fn ak_gl_pop(texture: &mut AkTexture) -> AkTexture { return move *texture; }
    fn ak_gl_bind(library: &mut AkMeshLibrary, mesh: &mut AkMesh, materials: &mut AkGlMaterials, sections: &Buffer<USize>) -> Unit {
        let texture_base: USize = len(&library.textures)-1;
        let first: USize = len(&library.materials);
        for i in 0..len(&materials.images) {
            let texture: AkTexture = ak_gl_pop(&mut materials.images[i]);
            push(&mut library.textures,move texture);
        }
        for i in 0..len(&materials.entries) {
            let mut m: AkMeshMaterial = materials.entries[i];
            if m.texture.index != 0 { m.texture.index = m.texture.index+texture_base; }
            for j in 0..4 {
                if m.maps.images[j] != 0 { m.maps.images[j] = m.maps.images[j]+texture_base; }
            }
            push(&mut library.materials,m);
        }
        for j in 0..len(&mesh.ranges) {
            let mut local: USize = mesh.ranges[j].material;
            if j < len(sections) { local = sections[j]; }
            mesh.ranges[j].material = first+local;
            if mesh.canopy.key != 0 {
                for k in 0..len(&mesh.levels) { mesh.levels[k].ranges[j].material = first+local; }
            }
        }
        if len(&mesh.rig.clips) != 0 { library.animated = true; }
    }
}
