module ak.gltf_material
import ak.gltf_data

native {
    record AkGlUsage repr(C) { mode: USize; cutoff: F32; alpha: F32; }
    record AkGlCost repr(C) { encoded: USize; expanded: USize; bytes: USize; }
    record AkGlMapRef repr(C) {
        path: Buffer<U8>; usage: AkGlUsage; cost: AkGlCost; embedded: USize; resolved: USize;
    }
    record AkGlMaterials repr(C) {
        entries: Buffer<AkMeshMaterial>; images: Buffer<AkTexture>; bytes: USize;
        refs: Buffer<AkGlMapRef>; limit: USize; defer_images: Bool;
    }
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

    // A logical path belongs to one source mount. Its exact bytes are checked after
    // hashing. Sampler state remains on the material, never on a shared image.
    fn ak_gl_usage(mode: USize, cutoff: F32, alpha: F32) -> AkGlUsage {
        if mode == 1 { return AkGlUsage(mode,cutoff,alpha); }
        return AkGlUsage(mode,0.0,0.0);
    }

    fn ak_gl_map_key(key: AkAssetGuid, usage: AkGlUsage) -> AkAssetGuid {
        let mask: U64 = (cast<U64>(bits(usage.cutoff)) << 32) | cast<U64>(bits(usage.alpha));
        return AkAssetGuid(key.high ^ U64(0x4000000000000000) ^ cast<U64>(usage.mode),key.low ^ mask);
    }

    fn ak_gl_prepare_image(image: AkImage, usage: AkGlUsage, options: AkTextureImport, linear: &Array<F32,256>,
        cost: &mut AkGlCost, available: USize) -> AkTexture {
        cost.expanded = len(&image.pixels)*6;
        if !image.valid || cost.expanded > available { return zero<AkTexture>(); }
        let mut bitmap: AkImage = move image;
        if usage.mode != 2 {
            for i in 0..len(&bitmap.pixels) {
                let v: U32 = bitmap.pixels[i];
                let mut a: U32 = 0xff000000;
                if usage.mode == 1 && cast<F32>(v >> 24)*usage.alpha < 255.0*usage.cutoff { a = 0; }
                bitmap.pixels[i] = (v & U32(0xffffff)) | a;
            }
        }
        let map: AkTexture = ak_texture_import(move bitmap,linear,usage.mode >= 3,usage.mode == 4,options);
        cost.bytes = len(&map.pixels)*4+len(&map.levels)*size_of<AkTextureLevel>();
        if cost.bytes > available { return zero<AkTexture>(); }
        return move map;
    }

    // Preserve the per-file decode limits even if a different model paid for
    // the pixels, and account for references in their original material order.
    fn ak_gl_maps_fit(refs: &Buffer<AkGlMapRef>, limit: USize) -> Bool {
        let mut left: USize = 268435456;
        for i in 0..len(refs) {
            let cost: AkGlCost = refs[i].cost;
            if cost.encoded > limit || cost.expanded > left || cost.bytes > left { return false; }
            left = left-cost.bytes;
        }
        return true;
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
        let mut ref_: AkGlMapRef = zero<AkGlMapRef>();
        ref_.usage = ak_gl_usage(mode,cutoff,alpha);
        let node: USize = table.images[image_id];
        let uri: USize = ak_gl_get(&file.json,node,"uri");
        if out.defer_images && uri != 0 {
            let name: Slice<U8> = json_text(&file.json,uri);
            if len(name) < 5 || !ak_text_equal(slice(&name,0,5),utf8_bytes("data:")) {
                ref_.path = ak_gl_uri_path(owner,name);
                if len(&ref_.path) == 0 { return false; }
                push(&mut file.names,AkGlBlob(ak_text_copy(slice(&ref_.path,0,len(&ref_.path)))));
            }
        }
        if len(&ref_.path) == 0 {
            let before: USize = len(&file.names);
            let image: AkImage = ak_gl_image(file,source,owner,node);
            let linear: Array<F32,256> = ak_texture_linear();
            let mut options: AkTextureImport = zero<AkTextureImport>();
            if len(&file.names) > before { options = ak_texture_options(source,slice(&file.names[before].bytes,0,len(&file.names[before].bytes))); }
            else { options = ak_texture_options(source,owner); }
            let map: AkTexture = ak_gl_prepare_image(move image,ref_.usage,options,&linear,&mut ref_.cost,268435456-out.bytes);
            if len(&map.levels) == 0 { return false; }
            out.bytes = out.bytes+ref_.cost.bytes;
            push(&mut out.images,move map);
            ref_.embedded = len(&out.images);
        }
        if out.defer_images {
            push(&mut out.refs,move ref_);
            item.texture.index = len(&out.refs);
        } else { item.texture.index = len(&out.images); }
        if mode == 4 { slot.normal = item.texture.index; }
        else if mode == 3 { slot.raw = item.texture.index; }
        else if mode == 0 { slot.opaque = item.texture.index; }
        else if mode == 2 { slot.blend = item.texture.index; }
        else { slot.mask = item.texture.index; slot.cutoff = cutoff; slot.alpha = alpha; }
        table.cache[image_id] = slot;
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

    fn ak_gl_bound_index(materials: &AkGlMaterials, local: USize, base: USize) -> USize {
        if local == 0 { return 0; }
        if !materials.defer_images { return base+local; }
        let ref_: &AkGlMapRef = &materials.refs[local-1];
        if ref_.embedded != 0 { return base+ref_.embedded; }
        return ref_.resolved;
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
            m.texture.index = ak_gl_bound_index(&*materials,m.texture.index,texture_base);
            for j in 0..4 {
                m.maps.images[j] = ak_gl_bound_index(&*materials,m.maps.images[j],texture_base);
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
