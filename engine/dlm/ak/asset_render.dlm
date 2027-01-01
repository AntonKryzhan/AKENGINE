module ak.asset_render
import ak.asset_source
import ak.ecs
import ak.obj
import ak.material
import ak.image_png
import ak.mesh_lod
import ak.gltf
import ak.stream_io

native {
    record AkRenderMaterialEntry repr(C) { name: Buffer<U8>; index: USize; texture: Buffer<U8>; normal: Buffer<U8>; orm: Buffer<U8>; }
    record AkRenderMaterialFile repr(C) { path: Buffer<U8>; entries: Buffer<AkRenderMaterialEntry>; }
    record AkRenderFileIndex repr(C) { path: Buffer<U8>; index: USize; normal: Bool; }
    record AkRenderIssue repr(C) { path: Buffer<U8>; offset: USize; status: I32; }
    record AkRenderGlMap repr(C) {
        key: AkAssetGuid; path: Buffer<U8>; cost: AkGlCost; index: USize; next: USize;
    }
    record AkRenderStore repr(C) {
        library: AkMeshLibrary;
        materials: Buffer<AkRenderMaterialFile>;
        meshes: Buffer<AkRenderFileIndex>; orders: Buffer<AkMeshOrder>;
        textures: Buffer<AkRenderFileIndex>;
        dependencies: Buffer<AkGlBlob>;
        gl_maps: Buffer<AkRenderGlMap>; gl_buckets: Buffer<USize>;
        issue: AkRenderIssue;
    }

    fn ak_render_fail(store_: &mut AkRenderStore, path: Slice<U8>, offset: USize, status: I32) -> USize {
        store_.issue = AkRenderIssue(ak_text_copy(path),offset,status);
        return 0;
    }

    fn ak_render_texture(store_: &mut AkRenderStore, source: &mut AkAssetSource, owner: Slice<U8>,
        reference: Slice<U8>) -> USize {
        return ak_render_texture_mode(store_,source,owner,reference,false);
    }

    fn ak_render_texture_mode(store_: &mut AkRenderStore, source: &mut AkAssetSource, owner: Slice<U8>,
        reference: Slice<U8>, raw: Bool) -> USize {
        return ak_render_texture_semantic(store_,source,owner,reference,raw,false);
    }

    fn ak_render_texture_semantic(store_: &mut AkRenderStore, source: &mut AkAssetSource, owner: Slice<U8>,
        reference: Slice<U8>, raw: Bool, normal: Bool) -> USize {
        let logical: Buffer<U8> = ak_model_reference(owner,reference);
        let path: Slice<U8> = slice(&logical,0,len(&logical));
        if len(path) == 0 { return ak_render_fail(store_,reference,0,-14); }
        for i in 0..len(&store_.textures) {
            let cached: &AkRenderFileIndex = &store_.textures[i];
            if cached.normal == normal && (store_.library.textures[cached.index].raw == raw || store_.library.textures[cached.index].options.normal || store_.library.textures[cached.index].options.codec == 4 || store_.library.textures[cached.index].options.codec == 5) &&
                ak_text_equal(slice(&cached.path,0,len(&cached.path)),path) { return cached.index; }
        }
        let png: Bool = ak_asset_has_extension(path,utf8_bytes(".png"));
        let bmp: Bool = ak_asset_has_extension(path,utf8_bytes(".bmp"));
        let tga: Bool = ak_asset_has_extension(path,utf8_bytes(".tga"));
        if !png && !bmp && !tga && !ak_composite_path(path) { return ak_render_fail(store_,path,0,-20); }
        let bytes: OsRead = ak_asset_source_read(source,path,268435456);
        if bytes.status != 0 { return ak_render_fail(store_,path,0,bytes.status); }
        let content: Slice<U8> = slice(&bytes.bytes,0,len(&bytes.bytes));
        let mut image: AkImage = zero<AkImage>();
        if png { image = ak_image_png(content); }
        else if bmp { image = ak_image_bmp(content); }
        else if tga { image = ak_image_tga(content); }
        else { image = ak_image_composite(content); }
        if !image.valid { return ak_render_fail(store_,path,0,-19); }
        let index: USize = len(&store_.library.textures);
        let loaded: AkTexture = ak_texture_import(move image,&store_.library.linear,raw,normal,ak_texture_options(source,path));
        push(&mut store_.library.textures,move loaded);
        push(&mut store_.textures,AkRenderFileIndex(ak_text_copy(path),index,normal));
        return index;
    }

    fn ak_render_material_file(store_: &mut AkRenderStore, source: &mut AkAssetSource, owner: Slice<U8>,
        reference: Slice<U8>) -> USize {
        let logical: Buffer<U8> = ak_model_reference(owner,reference);
        let path: Slice<U8> = slice(&logical,0,len(&logical));
        if len(path) == 0 { return ak_render_fail(store_,reference,0,-14); }
        for i in 0..len(&store_.materials) {
            let cached: &AkRenderMaterialFile = &store_.materials[i];
            if ak_text_equal(slice(&cached.path,0,len(&cached.path)),path) { return i + 1; }
        }
        let bytes: OsRead = ak_asset_source_read(source,path,16777216);
        if bytes.status != 0 { return ak_render_fail(store_,path,0,bytes.status); }
        let parsed: AkMtlData = ak_mtl_parse(slice(&bytes.bytes,0,len(&bytes.bytes)));
        if !parsed.valid { return ak_render_fail(store_,path,parsed.offset,-16); }
        let mut file: AkRenderMaterialFile = AkRenderMaterialFile(ak_text_copy(path),buffer<AkRenderMaterialEntry>(0));
        for i in 0..len(&parsed.entries) {
            let entry: &AkMtlEntry = &parsed.entries[i];
            let index: USize = len(&store_.library.materials);
            push(&mut store_.library.materials,entry.value);
            push(&mut file.entries,AkRenderMaterialEntry(ak_text_copy(slice(&entry.name,0,len(&entry.name))),index,
                ak_text_copy(slice(&entry.texture,0,len(&entry.texture))),ak_text_copy(slice(&entry.normal,0,len(&entry.normal))),
                ak_text_copy(slice(&entry.orm,0,len(&entry.orm)))));
        }
        push(&mut store_.materials,move file);
        return len(&store_.materials);
    }

    fn ak_render_material_named(file: &AkRenderMaterialFile, name: Slice<U8>) -> USize {
        for i in 0..len(&file.entries) {
            let entry: &AkRenderMaterialEntry = &file.entries[i];
            if ak_text_equal(slice(&entry.name,0,len(&entry.name)),name) { return i+1; }
        }
        return 0;
    }

    fn ak_render_material_slot(store_: &mut AkRenderStore, source: &mut AkAssetSource, file: USize, slot: USize) -> USize {
        let index: USize = store_.materials[file].entries[slot].index;
        for i in 0..3 {
            if ak_material_image(store_.library.materials[index],i) != 0 { continue; }
            let entry: &AkRenderMaterialEntry = &store_.materials[file].entries[slot];
            let mut reference: Buffer<U8> = buffer<U8>(0);
            if i == 0 { reference = ak_text_copy(slice(&entry.texture,0,len(&entry.texture))); }
            else if i == 1 { reference = ak_text_copy(slice(&entry.normal,0,len(&entry.normal))); }
            else { reference = ak_text_copy(slice(&entry.orm,0,len(&entry.orm))); }
            if len(&reference) == 0 { continue; }
            let owner: &Buffer<U8> = &store_.materials[file].path;
            let logical: Buffer<U8> = ak_text_copy(slice(owner,0,len(owner)));
            let texture: USize = ak_render_texture_semantic(store_,source,slice(&logical,0,len(&logical)),
                slice(&reference,0,len(&reference)),i != 0,i == 1);
            if texture == 0 { return 0; }
            if i == 0 { store_.library.materials[index].texture.index = texture; }
            else { store_.library.materials[index].maps.images[i-1] = texture; }
            if i == 2 { store_.library.materials[index].maps.images[2] = texture; }
        }
        return index;
    }

    fn ak_render_material_reference(store_: &mut AkRenderStore, source: &mut AkAssetSource, reference: Slice<U8>) -> USize {
        if len(reference) == 0 || ak_text_equal(reference,utf8_bytes("builtin:default")) { return 0; }
        let mut end: USize = 0;
        while end < len(reference) && reference[end] != 35 { end = end + 1; }
        let file: USize = ak_render_material_file(store_,source,utf8_bytes(""),slice(&reference,0,end));
        if file == 0 { return 0; }
        if end == len(reference) && len(&store_.materials[file - 1].entries) == 1 {
            return ak_render_material_slot(store_,source,file-1,0);
        }
        if end < len(reference) {
            let name: Slice<U8> = slice(&reference,end + 1,len(reference)-end-1);
            let slot: USize = ak_render_material_named(&store_.materials[file - 1],name);
            if slot != 0 { return ak_render_material_slot(store_,source,file-1,slot-1); }
        }
        return ak_render_fail(store_,reference,0,-17);
    }

    fn ak_render_mesh_materials(store_: &mut AkRenderStore, source: &mut AkAssetSource, path: Slice<U8>,
        model: &mut AkObjModel) -> Bool {
        if len(&model.libraries) == 0 {
            for i in 0..len(&model.mesh.ranges) { model.mesh.ranges[i].material = 0; }
            return true;
        }
        let mut files: Buffer<USize> = buffer<USize>(0);
        for i in 0..len(&model.libraries) {
            let dependency: &Buffer<U8> = &model.libraries[i].text;
            let file: USize = ak_render_material_file(store_,source,path,slice(dependency,0,len(dependency)));
            if file == 0 { return false; }
            push(&mut files,file - 1);
        }
        let mut indices: Buffer<USize> = buffer<USize>(len(&model.names) + 1);
        for i in 0..len(&model.mesh.ranges) {
            let slot: USize = model.mesh.ranges[i].material;
            if slot == 0 { continue; }
            let mut resolved: USize = indices[slot];
            if resolved == 0 {
                let name: &Buffer<U8> = &model.names[slot - 1].text;
                for library_index in 0..len(&files) {
                    let file: USize = files[library_index];
                    let entry: USize = ak_render_material_named(&store_.materials[file],slice(name,0,len(name)));
                    if entry != 0 {
                        resolved = ak_render_material_slot(store_,source,file,entry-1);
                        if resolved == 0 { return false; }
                        break;
                    }
                }
                if resolved == 0 {
                    ak_render_fail(store_,slice(name,0,len(name)),0,-17);
                    return false;
                }
                indices[slot] = resolved;
            }
            model.mesh.ranges[i].material = resolved;
        }
        return true;
    }

    fn ak_render_gl_bucket(key: AkAssetGuid, count: USize) -> USize {
        let hash: U64 = key.high ^ (key.low >> 32) ^ key.low;
        return cast<USize>(hash ^ (hash >> 16)) & (count-1);
    }

    // One cache per render load, including its import sidecars. Reloading a
    // scene replaces the store, so no reference can alias a previous mount.
    fn ak_render_gl_map(store_: &mut AkRenderStore, source: &mut AkAssetSource, ref_: &mut AkGlMapRef,
        limit: USize, available: USize) -> Bool {
        let path: Slice<U8> = slice(&ref_.path,0,len(&ref_.path));
        let key: AkAssetGuid = ak_gl_map_key(ak_asset_guid(path),ref_.usage);
        let mut count: USize = len(&store_.gl_buckets);
        if count != 0 {
            let mut id: USize = store_.gl_buckets[ak_render_gl_bucket(key,count)];
            while id != 0 {
                let entry: &AkRenderGlMap = &store_.gl_maps[id-1];
                if ak_asset_same_guid(entry.key,key) && ak_text_equal(slice(&entry.path,0,len(&entry.path)),path) {
                    ref_.resolved = entry.index;
                    ref_.cost = entry.cost;
                    return true;
                }
                id = entry.next;
            }
        }
        let bytes: OsRead = ak_asset_source_read(source,path,limit);
        if bytes.status != 0 { return false; }
        ref_.cost.encoded = len(&bytes.bytes);
        let mut pending: AkImportWrite = zero<AkImportWrite>();
        let map: AkTexture = ak_gl_map_import(path,slice(&bytes.bytes,0,len(&bytes.bytes)),ref_.usage,
            ak_texture_options(source,path),&store_.library.linear,
            &mut ref_.cost,available,&mut pending);
        ak_import_commit(&pending);
        if len(&map.levels) == 0 { return false; }
        if len(&store_.gl_maps) >= count {
            count = count*2;
            if count < 16 { count = 16; }
            store_.gl_buckets = buffer<USize>(count);
            for i in 0..len(&store_.gl_maps) {
                let slot: USize = ak_render_gl_bucket(store_.gl_maps[i].key,count);
                store_.gl_maps[i].next = store_.gl_buckets[slot];
                store_.gl_buckets[slot] = i+1;
            }
        }
        let bucket: USize = ak_render_gl_bucket(key,count);
        ref_.resolved = len(&store_.library.textures);
        push(&mut store_.library.textures,move map);
        push(&mut store_.gl_maps,AkRenderGlMap(key,ak_text_copy(path),ref_.cost,ref_.resolved,store_.gl_buckets[bucket]));
        store_.gl_buckets[bucket] = len(&store_.gl_maps);
        return true;
    }

    // Preserve both triangle orders until the last material override is known.
    fn ak_render_prepare_model(store_: &mut AkRenderStore, cache: &mut AkMeshCache, model: &mut AkObjModel, hit: Bool) -> Unit {
        let slot: USize = len(&store_.library.meshes);
        resize(&mut store_.orders,slot+1);
        if hit {
            store_.orders[slot] = move cache.order;
        } else {
            ak_stream_prepare_mesh(&mut model.mesh,&mut store_.orders[slot],true);
            if len(&cache.path) != 0 {
                let mut pending: AkImportWrite = zero<AkImportWrite>();
                ak_mesh_cache_save(&*cache,&*model,&store_.orders[slot],&mut pending);
                ak_import_commit(&pending);
            }
        }
        store_.orders[slot].prepared = true;
    }

    fn ak_render_mesh_reference(store_: &mut AkRenderStore, source: &mut AkAssetSource, reference: Slice<U8>) -> USize {
        let builtin: U32 = ak_mesh_kind(reference);
        if builtin != 0 { return cast<USize>(builtin); }
        let logical: Buffer<U8> = ak_asset_reference(utf8_bytes(""),reference);
        let path: Slice<U8> = slice(&logical,0,len(&logical));
        if len(path) == 0 { return ak_render_fail(store_,reference,0,-14); }
        if !ak_gl_path(path) && !ak_asset_has_extension(path,utf8_bytes(".obj")) { return ak_render_fail(store_,path,0,-18); }
        for i in 0..len(&store_.meshes) {
            let cached: &AkRenderFileIndex = &store_.meshes[i];
            if ak_text_equal(slice(&cached.path,0,len(&cached.path)),path) { return cached.index; }
        }
        let bytes: OsRead = ak_asset_source_read(source,path,268435456);
        if bytes.status != 0 { return ak_render_fail(store_,path,0,bytes.status); }
        let input: Slice<U8> = slice(&bytes.bytes,0,len(&bytes.bytes));
        let prepare: Bool = len(&store_.orders) != 0;
        let mut cache: AkMeshCache = zero<AkMeshCache>();
        if ak_gl_path(path) {
            if prepare { cache = ak_mesh_cache_open(input,&logical,0,&logical,true); }
            let mut pending: AkImportWrite = zero<AkImportWrite>();
            let mut eligible: Bool = false;
            let mut gl: AkGlModel = ak_gl_load_prepared(source,path,input,true,&mut pending,prepare,&mut cache.model.mesh,&mut eligible);
            if gl.status == 0 { ak_import_commit(&pending); }
            if gl.status != 0 { return ak_render_fail(store_,path,gl.offset,gl.status); }
            let mut left: USize = 268435456;
            for i in 0..len(&gl.materials.refs) {
                let ref_: &mut AkGlMapRef = &mut gl.materials.refs[i];
                if ref_.embedded == 0 && !ak_render_gl_map(store_,source,ref_,gl.materials.limit,left) {
                    return ak_render_fail(store_,path,0,-43);
                }
                if ref_.cost.encoded > gl.materials.limit || ref_.cost.expanded > left || ref_.cost.bytes > left {
                    return ak_render_fail(store_,path,0,-43);
                }
                left = left-ref_.cost.bytes;
            }
            if eligible {
                let hit: Bool = cache.model.valid && len(&gl.mesh.meshlets) != 0;
                let mut rigid: AkObjModel = zero<AkObjModel>();
                rigid.mesh = move gl.mesh;
                ak_render_prepare_model(store_,&mut cache,&mut rigid,hit);
                gl.mesh = move rigid.mesh;
            }
            let empty: Buffer<USize> = buffer<USize>(0);
            ak_gl_bind(&mut store_.library,&mut gl.mesh,&mut gl.materials,&empty);
            let slot: USize = len(&store_.library.meshes);
            push(&mut store_.library.meshes,move gl.mesh);
            for i in 0..len(&gl.dependencies) {
                let name: Buffer<U8> = ak_gl_take(&mut gl.dependencies[i]);
                push(&mut store_.dependencies,AkGlBlob(move name));
            }
            push(&mut store_.meshes,AkRenderFileIndex(ak_text_copy(path),slot,false));
            return slot;
        }
        if prepare {
            let physical: Buffer<U8> = ak_asset_join(slice(&source.root,0,len(&source.root)),path);
            let empty: Buffer<U8> = buffer<U8>(0);
            cache = ak_mesh_cache_open(input,&physical,0,&empty,true);
        }
        let mut model: AkObjModel = zero<AkObjModel>();
        let hit: Bool = cache.model.valid;
        if hit { model = ak_mesh_cache_take(&mut cache); }
        else { model = ak_obj_parse(input); }
        if !model.valid || !ak_mesh_validate(&model.mesh,len(&model.names)+1) { return ak_render_fail(store_,path,model.offset,-15); }
        if prepare { ak_render_prepare_model(store_,&mut cache,&mut model,hit); }
        if !ak_render_mesh_materials(store_,source,path,&mut model) { return 0; }
        let index: USize = len(&store_.library.meshes);
        push(&mut store_.library.meshes,move model.mesh);
        push(&mut store_.meshes,AkRenderFileIndex(ak_text_copy(path),index,false));
        return index;
    }

    fn ak_render_ui(world: &AkWorld, source: &mut AkAssetSource) -> AkRenderStore {
        let mut store_: AkRenderStore = zero<AkRenderStore>();
        store_.library = ak_mesh_library();
        for i in 0..len(&world.widgets) {
            let at: USize = cast<USize>(world.widgets[i])-1;
            let e: &AkEntity = &world.entities[at];
            if e.widget.kind != 9 || len(&e.caption) == 0 { continue; }
            if len(&store_.library.ui_images) == 0 { resize(&mut store_.library.ui_images,len(&world.entities)); }
            let index: USize = ak_render_texture(&mut store_,source,utf8_bytes(""),slice(&e.caption,0,len(&e.caption)));
            if index == 0 { return move store_; }
            store_.library.ui_images[at] = index;
        }
        return move store_;
    }

    fn ak_render_rotation(library: &mut AkMeshLibrary, slot: USize, angles: AkVec3) -> Unit {
        if !ak_mesh_rotation_matches(library.rotations[slot],angles) {
            library.rotations[slot] = AkMeshRotation(true,angles,ak_transform_quat_from_euler(angles));
        }
    }

    fn ak_render_load(world: &AkWorld, source: &mut AkAssetSource) -> AkRenderStore {
        let mut store_: AkRenderStore = ak_render_ui(world,source);
        store_.library.generation = os_monotonic_ns();
        resize(&mut store_.orders,len(&store_.library.meshes));
        if store_.issue.status != 0 { return move store_; }
        if world.weather.enabled { store_.library.animated = true; }
        resize(&mut store_.library.bindings,len(&world.entities));
        resize(&mut store_.library.rotations,len(&world.entities));
        for row in 0..len(&world.order) {
            let slot: USize = cast<USize>(world.order[row])-1;
            let entity: &AkEntity = &world.entities[slot];
            if (entity.components & U32(17)) != U32(17) { continue; }
            let mut mesh: USize = 0;
            if entity.terrain.cells != 0 {
                mesh = len(&store_.library.meshes);
                push(&mut store_.library.meshes,ak_mesh_terrain(&entity.terrain));
            } else { mesh = ak_render_mesh_reference(&mut store_,source,slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh))); }
            if mesh == 0 { return move store_; }
            if entity.family.detail >= 3 && len(&store_.library.meshes[mesh].rig.weights) != 0 {
                let owner: USize = cast<USize>(entity.family.parent.index);
                if entity.family.detail >= 4 || (owner > 0 && owner <= len(&world.entities) &&
                    ak_palette_references(&world.entities[owner-1].terrain,cast<U32>(slot+1),world.slots[slot].generation)) {
                    ak_render_fail(&mut store_,slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh)),0,-49);
                    return move store_;
                }
            }
            let reference: Slice<U8> = slice(&entity.mesh.material,0,len(&entity.mesh.material));
            let mut material: USize = 0;
            if (entity.components & U32(64)) != 0 {
                let mut texture: USize = 0;
                if len(reference) != 0 && !ak_text_equal(reference,utf8_bytes("builtin:default")) {
                    texture = ak_render_texture(&mut store_,source,utf8_bytes(""),reference);
                    if texture == 0 { return move store_; }
                }
                material = ak_mesh_sprite(&mut store_.library,texture,entity.sprite.frames > 1 && entity.sprite.fps != 0);
            } else { material = ak_render_material_reference(&mut store_,source,reference); }
            if store_.issue.status != 0 { return move store_; }
            let mut images: Array<USize,5> = zero<Array<USize,5>>();
            for j in 0..len(&entity.maps) {
                let file: &Buffer<U8> = &entity.maps[j].path;
                if len(file) == 0 { continue; }
                images[j] = ak_render_texture_semantic(&mut store_,source,utf8_bytes(""),slice(file,0,len(file)),j > 0 && j < 4,j == 1);
                if images[j] == 0 { return move store_; }
            }
            let paint: USize = ak_mesh_land_texture(&mut store_.library,&entity.terrain,entity.surface.color);
            if paint != 0 { images[0] = paint; }
            let binding: AkMeshBinding = ak_mesh_bind_effects(&mut store_.library,mesh,material,entity.surface,entity.emitter,images);
            ak_mesh_land_material(&mut store_.library,binding,paint);
            let shaded: AkMeshBinding = ak_mesh_shader(&mut store_.library,binding,&entity.shader);
            store_.library.bindings[slot] = shaded;
            ak_render_rotation(&mut store_.library,slot,entity.transform.value.rotation);
        }
        for row in 0..len(&world.order) {
            let slot: USize = cast<USize>(world.order[row])-1;
            if world.entities[slot].terrain.cells != 0 { ak_mesh_land_opaque(&mut store_.library,slot); }
        }
        ak_mesh_workers(&mut store_.library,len(&world.order),64);
        if !ak_mesh_prepare_orders(&mut store_.library,&mut store_.orders) {
            ak_render_fail(&mut store_,utf8_bytes("Invalid indexed geometry"),0,-19);
        } else {
            for i in 10..len(&store_.library.meshes) {
                if i < len(&store_.orders) && store_.orders[i].prepared { continue; }
                if len(&store_.library.meshes[i].rig.weights) == 0 { ak_mesh_lods(&mut store_.library.meshes[i]); }
            }
        }
        store_.orders = buffer<AkMeshOrder>(0);
        return move store_;
    }
}
