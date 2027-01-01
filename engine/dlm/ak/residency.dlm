module ak.residency
import ak.world_partition
import ak.streaming
import ak.asset_render
import ak.settings

native {
    record AkDrawLink repr(C) { index: USize; resolved: Bool; visible: Bool; }
    record AkCellDemand repr(C) { priority: U32; draw: Bool; }
    record AkForestStream repr(C) {
        slots: Buffer<USize>; demand: Buffer<U8>; eye: AkWorldPosition; ready: Bool; far: F32;
        observers: Buffer<AkWorldPosition>;
    }

    fn ak_forest_asset(path: Slice<U8>) -> Bool {
        if ak_text_equal(path,utf8_bytes("builtin:pine")) || ak_text_equal(path,utf8_bytes("builtin:grass")) { return true; }
        let folder: Slice<U8> = utf8_bytes("vegetation");
        let mut first: USize = 0;
        for i in 0..len(path) {
            if path[i] == 47 || path[i] == 92 {
                if i-first == len(folder) {
                    let mut match_: Bool = true;
                    for j in 0..len(folder) { if ak_asset_lower(path[first+j]) != folder[j] { match_ = false; break; } }
                    if match_ { return true; }
                }
                first = i+1;
            }
        }
        return false;
    }

    // Guard the shadow clipmaps even for a short far plane. Keep one extra
    // band on retreat so a camera moving across a boundary does not thrash.
    fn ak_forest_demand(distance2: F32, far: F32, previous: U8) -> U8 {
        let mut draw: F32 = far+224.0;
        let mut warm: F32 = far+352.0;
        if previous == 2 { draw = draw+64.0; }
        if previous != 0 { warm = warm+64.0; }
        if distance2 <= draw*draw { return 2; }
        if distance2 <= warm*warm { return 1; }
        return 0;
    }

    fn ak_forest_update(f: &mut AkForestStream, world: &AkWorld, camera: AkWorldPosition, dirty: Bool) -> Bool {
        if len(&f.slots) == 0 { return false; }
        let mut refresh: Bool = dirty || !f.ready || ak_geo_length_squared(ak_world_relative(camera,f.eye,1024.0)) >= 1024.0;
        let mut count: USize = 0;
        for i in 0..len(&world.regions) {
            let anchor: &AkEntity = &world.entities[cast<USize>(world.regions[i])-1];
            if (anchor.region.mode & U32(9)) != 1 || !ak_life_active(anchor) { continue; }
            let point: AkWorldPosition = ak_ecs_position(anchor);
            if count == len(&f.observers) { push(&mut f.observers,point); refresh = true; }
            else if dirty || ak_geo_length_squared(ak_world_relative(point,f.observers[count],1024.0)) >= 1024.0 {
                f.observers[count] = point; refresh = true;
            }
            count = count+1;
        }
        if count != len(&f.observers) { resize(&mut f.observers,count); refresh = true; }
        if !refresh { return false; }
        f.ready = true; f.eye = camera;
        let mut changed: Bool = false;
        for i in 0..len(&f.slots) {
            let slot: USize = f.slots[i];
            if slot >= len(&world.entities) { continue; }
            let e: &AkEntity = &world.entities[slot];
            let delta: AkVec3 = ak_world_relative(ak_ecs_position(e),camera,1024.0);
            let scale: AkVec3 = e.transform.value.scale;
            let range: F32 = f.far+8.0*ak_geo_length(scale);
            let old: U8 = f.demand[slot];
            let mut level: U8 = ak_forest_demand(delta.x*delta.x+delta.z*delta.z,range,old);
            for j in 0..count {
                if level == 2 { break; }
                let d: AkVec3 = ak_world_relative(ak_ecs_position(e),f.observers[j],1024.0);
                let next: U8 = ak_forest_demand(d.x*d.x+d.z*d.z,range,old);
                if next > level { level = next; }
            }
            if old != level { changed = true; f.demand[slot] = level; }
        }
        return changed;
    }

    record AkResidency repr(C) {
        forest: AkForestStream;
        grid: AkWorldPartition; stream: AkStreaming; library: AkMeshLibrary; issue: AkRenderIssue;
        links: Buffer<AkDrawLink>; bound: Buffer<USize>; meshes: Buffer<USize>; textures: Buffer<USize>; texture_parts: Buffer<USize>;
        texture_ids: Buffer<AkResourceHandle>; material_keys: Buffer<USize>; builtin_orders: Buffer<AkMeshOrder>; scratch: AkArena;
        terrain_owners: Buffer<USize>; terrain_slots: Buffer<USize>; terrain_paint: Buffer<USize>; permanent_textures: USize;
        costs: AkFrameCosts;
        textures_changed: Bool; pressure: Bool; waiting: Bool; refresh: Bool;
    }

    fn ak_residency_create(world: &AkWorld, settings: &AkProjectSettings) -> AkResidency {
        let mut state: AkResidency = zero<AkResidency>();
        let mut budget: AkStreamingBudget = ak_stream_default();
        budget.bytes = settings.streaming_update;
        budget.resident = settings.streaming_resident;
        budget.critical_override = false;
        let mut lag: U64 = cast<U64>(settings.frames_in_flight);
        if lag < 1 { lag = 1; }
        if lag > 4 { lag = 4; }
        state.stream = ak_stream_create(budget,lag);
        state.grid = ak_partition_create(ak_partition_default());
        state.library = ak_mesh_library();
        ak_residency_sync(&mut state,world);
        resize(&mut state.terrain_slots,len(&world.entities));
        resize(&mut state.terrain_paint,len(&world.entities));
        for row in 0..len(&world.order) {
            let slot: USize = cast<USize>(world.order[row])-1;
            if world.entities[slot].terrain.cells == 0 { continue; }
            state.terrain_slots[slot] = len(&state.library.meshes);
            push(&mut state.library.meshes,ak_mesh_terrain(&world.entities[slot].terrain));
            state.terrain_paint[slot] = ak_mesh_land_texture(&mut state.library,&world.entities[slot].terrain,world.entities[slot].surface.color);
        }
        state.permanent_textures = len(&state.library.textures);
        let mut overrides: Buffer<U8> = buffer<U8>(len(&state.library.meshes));
        state.stream.overrides = false;
        for row in 0..len(&world.order) {
            let entity: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
            if (entity.components & U32(17)) != U32(17) { continue; }
            let material: Slice<U8> = slice(&entity.mesh.material,0,len(&entity.mesh.material));
            if len(material) == 0 || ak_text_equal(material,utf8_bytes("builtin:default")) { continue; }
            let builtin: USize = cast<USize>(ak_mesh_kind(slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh))));
            if builtin == 0 { state.stream.overrides = true; }
            else { overrides[builtin] = 1; }
        }
        resize(&mut state.builtin_orders,len(&state.library.meshes));
        for i in 1..len(&state.library.meshes) {
            ak_stream_prepare_mesh(&mut state.library.meshes[i],&mut state.builtin_orders[i],overrides[i] != 0);
        }
        state.scratch = ak_arena_create(4096);
        return move state;
    }

    fn ak_residency_sync(state: &mut AkResidency, world: &AkWorld) -> Unit {
        ak_partition_sync(&mut state.grid,world);
        state.forest = zero<AkForestStream>();
        state.forest.demand = buffer<U8>(len(&world.entities));
        state.library.selection.enabled = true;
        resize(&mut state.library.selection.lights,0);
        resize(&mut state.terrain_owners,0);
        for i in 0..len(&world.order) {
            let id: U32 = world.order[i];
            let slot: USize = cast<USize>(id)-1;
            let e: &AkEntity = &world.entities[slot];
            if (e.components & U32(5)) == 5 { state.forest.far = ak_geo_max_scalar(state.forest.far,e.camera.far); }
            if e.terrain.cells != 0 { push(&mut state.terrain_owners,slot); }
            state.forest.demand[slot] = 3;
            if (e.components & U32(17)) == 17 && e.script.kind == 0 && e.terrain.cells == 0 &&
                ak_forest_asset(slice(&e.mesh.mesh,0,len(&e.mesh.mesh))) {
                push(&mut state.forest.slots,slot);
            }
            if (world.entities[cast<USize>(id)-1].components & U32(9)) == U32(9) {
                push(&mut state.library.selection.lights,id);
            }
        }
        if state.forest.far <= 0.0 { state.forest.far = 1024.0; }
    }

    fn ak_residency_radix(input: &Buffer<U32>, output: &mut Buffer<U32>, shift: U32) -> Unit {
        let mut bins: Array<USize,256> = zero<Array<USize,256>>();
        for i in 0..len(input) {
            let key: USize = cast<USize>((input[i] >> shift) & U32(255));
            bins[key] = bins[key]+1;
        }
        let mut pos: USize = 0;
        for i in 0..256 {
            let count: USize = bins[i];
            bins[i] = pos;
            pos = pos+count;
        }
        for i in 0..len(input) {
            let key: USize = cast<USize>((input[i] >> shift) & U32(255));
            output[bins[key]] = input[i];
            bins[key] = bins[key]+1;
        }
    }

    fn ak_residency_draw_list(world: &AkWorld, bound: &Buffer<USize>, meshes: &mut Buffer<U32>) -> Unit {
        let count: USize = len(bound);
        resize(meshes,count);
        let mut sorted: Bool = true;
        for i in 0..count {
            meshes[i] = world.slots[bound[i]].row;
            if i != 0 && meshes[i-1] > meshes[i] { sorted = false; }
        }
        if !sorted {
            let mut work: Buffer<U32> = buffer<U32>(count);
            ak_residency_radix(&*meshes,&mut work,0);
            ak_residency_radix(&work,meshes,8);
            if len(&world.order) > 65535 {
                ak_residency_radix(&*meshes,&mut work,16);
                ak_residency_radix(&work,meshes,24);
            }
        }
        for i in 0..count { meshes[i] = world.order[cast<USize>(meshes[i])-1]; }
    }

    fn ak_residency_error(state: &mut AkResidency, demand: AkCellDemand, path: Slice<U8>, status: I32,
        offset: USize) -> USize {
        if demand.draw && state.issue.status == 0 { state.issue = AkRenderIssue(ak_text_copy(path),offset,status); }
        return 0;
    }

    fn ak_residency_need(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        path: Slice<U8>, kind: U32) -> USize {
        let mut limit: U64 = 268435456;
        if kind == 3 { limit = 16777216; }
        let id: USize = ak_stream_request(&mut state.stream,source,path,kind,demand.priority,limit);
        return ak_residency_ready(state,demand,path,id);
    }

    fn ak_residency_ready(state: &mut AkResidency, demand: AkCellDemand, path: Slice<U8>, id: USize) -> USize {
        if id == 0 { return ak_residency_error(state,demand,path,-14,0); }
        if id > len(&state.links) {
            let mut size: USize = len(&state.links)*2;
            if size < 16 { size = 16; }
            if size < id { size = id; }
            resize(&mut state.links,size);
        }
        let status: I32 = state.stream.jobs[id-1].status;
        if status != 0 {
            let at: USize = state.stream.jobs[id-1].error_at;
            return ak_residency_error(state,demand,path,status,at);
        }
        if !state.stream.jobs[id-1].ready { return 0; }
        return id;
    }

    fn ak_residency_asset(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        reference: Slice<U8>, kind: U32) -> USize {
        let path: Buffer<U8> = ak_asset_reference(utf8_bytes(""),reference);
        if len(&path) == 0 { return ak_residency_error(state,demand,reference,-14,0); }
        return ak_residency_need(state,source,demand,slice(&path,0,len(&path)),kind);
    }

    fn ak_residency_take_mesh(model: &mut AkObjModel) -> AkMesh { return move model.mesh; }
    fn ak_residency_take_texture(asset: &mut AkDecodedAsset) -> AkTexture { return move asset.texture; }

    fn ak_residency_return_mesh(asset: &mut AkDecodedAsset, mesh: &mut AkMesh) -> Unit {
        asset.model.mesh = move *mesh;
    }

    fn ak_residency_return_texture(asset: &mut AkDecodedAsset, texture: &mut AkTexture) -> Unit {
        asset.texture = move *texture;
    }

    fn ak_residency_park(state: &mut AkResidency, slots: USize) -> Unit {
        // Streamed geometry lives past the resident asset ranges. Its indices
        // are no longer valid after the resident meshes have been compacted.
        state.library.ground = zero<AkGroundField>();
        for i in 0..len(&state.meshes) {
            let at: USize = state.meshes[i];
            ak_residency_return_mesh(&mut state.stream.jobs[at].decoded,&mut state.library.meshes[i+len(&state.builtin_orders)]);
        }
        for i in 0..len(&state.textures) {
            let at: USize = state.textures[i];
            let part: USize = state.texture_parts[i];
            if part == 0 { ak_residency_return_texture(&mut state.stream.jobs[at].decoded,&mut state.library.textures[i+state.permanent_textures]); }
            else {
                let image: AkTexture = ak_gl_pop(&mut state.library.textures[i+state.permanent_textures]);
                state.stream.jobs[at].decoded.gl.images[part-1] = move image;
            }
        }
        for i in 0..len(&state.bound) { state.library.bindings[state.bound[i]] = zero<AkMeshBinding>(); }
        resize(&mut state.library.bindings,slots);
        resize(&mut state.library.rotations,slots);
        resize(&mut state.library.meshes,len(&state.builtin_orders));
        resize(&mut state.library.textures,state.permanent_textures);
        resize(&mut state.library.materials,1);
        // The procedural pine override indexes the just-retired material table.
        state.library.pine_default = 0; state.library.pine_enabled = false;
        resize(&mut state.library.sprite_slots,0);
        state.library.animated = false;
        state.library.particles = false;
        resize(&mut state.library.overrides,0);
        resize(&mut state.library.programs,0);
        resize(&mut state.bound,0);
        resize(&mut state.meshes,0);
        resize(&mut state.textures,0);
        resize(&mut state.texture_parts,0);
        resize(&mut state.links,0);
        resize(&mut state.links,len(&state.stream.jobs));
        ak_arena_reset(&mut state.scratch);
    }

    fn ak_residency_texture(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        logical: Slice<U8>) -> USize {
        return ak_residency_texture_mode(state,source,demand,logical,2);
    }

    fn ak_residency_texture_mode(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        logical: Slice<U8>, kind: U32) -> USize {
        let id: USize = ak_residency_need(state,source,demand,logical,kind);
        if id == 0 { return 0; }
        if !demand.draw { return 1; }
        return ak_residency_bind_texture(state,id-1);
    }

    fn ak_residency_bind_texture(state: &mut AkResidency, at: USize) -> USize {
        if state.links[at].index != 0 { return state.links[at].index; }
        let index: USize = len(&state.library.textures);
        let texture: AkTexture = ak_residency_take_texture(&mut state.stream.jobs[at].decoded);
        push(&mut state.library.textures,move texture);
        push(&mut state.textures,at);
        push(&mut state.texture_parts,USize(0));
        state.links[at].index = index;
        return index;
    }

    fn ak_residency_map(job: &AkStreamJob, entry: USize, slot: USize) -> Buffer<U8> {
        let m: &AkMtlEntry = &job.decoded.materials.entries[entry];
        let owner: Slice<U8> = slice(&job.path,0,len(&job.path));
        if slot == 1 { return ak_model_reference(owner,slice(&m.normal,0,len(&m.normal))); }
        if slot == 2 { return ak_model_reference(owner,slice(&m.orm,0,len(&m.orm))); }
        return ak_model_reference(owner,slice(&m.texture,0,len(&m.texture)));
    }

    fn ak_residency_material(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        file: USize, entry: USize) -> USize {
        let mut images: Array<USize,3> = zero<Array<USize,3>>();
        let kinds: Array<U32,3> = array<Array<U32,3>>(2,0xc0000002,0x80000002);
        let mut loaded: Bool = true;
        for i in 0..3 {
            let m: &AkMtlEntry = &state.stream.jobs[file].decoded.materials.entries[entry];
            if (i == 0 && len(&m.texture) == 0) || (i == 1 && len(&m.normal) == 0) || (i == 2 && len(&m.orm) == 0) { continue; }
            let logical: Buffer<U8> = ak_residency_map(&state.stream.jobs[file],entry,i);
            images[i] = ak_residency_texture_mode(state,source,demand,slice(&logical,0,len(&logical)),kinds[i]);
            if images[i] == 0 { loaded = false; }
        }
        if !loaded { return 0; }
        if !demand.draw { return 1; }
        if state.links[file].index == 0 {
            state.links[file].index = len(&state.library.materials);
            let materials: &AkMtlData = &state.stream.jobs[file].decoded.materials;
            for i in 0..len(&materials.entries) { push(&mut state.library.materials,materials.entries[i].value); }
        }
        let index: USize = state.links[file].index+entry;
        state.library.materials[index].texture.index = images[0];
        state.library.materials[index].maps.images[0] = images[1];
        state.library.materials[index].maps.images[1] = images[2];
        state.library.materials[index].maps.images[2] = images[2];
        return index;
    }

    fn ak_residency_named(file: &AkMtlData, name: Slice<U8>) -> USize {
        for i in 0..len(&file.entries) {
            let candidate: &Buffer<U8> = &file.entries[i].name;
            if ak_text_equal(slice(candidate,0,len(candidate)),name) { return i+1; }
        }
        return 0;
    }

    fn ak_residency_sprite(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        reference: Slice<U8>, sprite: AkSprite) -> USize {
        let mut texture: USize = 0;
        if len(reference) != 0 && !ak_text_equal(reference,utf8_bytes("builtin:default")) {
            let path: Buffer<U8> = ak_asset_reference(utf8_bytes(""),reference);
            if len(&path) == 0 { return ak_residency_error(state,demand,reference,-14,0); }
            texture = ak_residency_texture(state,source,demand,slice(&path,0,len(&path)));
            if texture == 0 { return 0; }
        }
        if !demand.draw { return 1; }
        return ak_mesh_sprite(&mut state.library,texture,sprite.frames > 1 && sprite.fps != 0)+1;
    }

    fn ak_residency_override(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        reference: Slice<U8>) -> USize {
        if len(reference) == 0 || ak_text_equal(reference,utf8_bytes("builtin:default")) { return 1; }
        let mut end: USize = 0;
        while end < len(reference) && reference[end] != 35 { end = end+1; }
        let id: USize = ak_residency_asset(state,source,demand,slice(&reference,0,end),3);
        if id == 0 { return 0; }
        let mut slot: USize = 0;
        if end == len(reference) {
            if len(&state.stream.jobs[id-1].decoded.materials.entries) == 1 { slot = 1; }
        } else {
            slot = ak_residency_named(&state.stream.jobs[id-1].decoded.materials,slice(&reference,end+1,len(reference)-end-1));
        }
        if slot == 0 { return ak_residency_error(state,demand,reference,-17,0); }
        let index: USize = ak_residency_material(state,source,demand,id-1,slot-1);
        if index == 0 { return 0; }
        return index+1;
    }

    fn ak_residency_mtl_path(job: &AkStreamJob, library: USize) -> Buffer<U8> {
        let reference: &Buffer<U8> = &job.decoded.model.libraries[library].text;
        return ak_model_reference(slice(&job.path,0,len(&job.path)),slice(reference,0,len(reference)));
    }

    fn ak_residency_section(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        files: &Buffer<USize>, mesh: USize, name: USize) -> USize {
        let mut file: USize = 0;
        let mut entry: USize = 0;
        {
            let text: &Buffer<U8> = &state.stream.jobs[mesh].decoded.model.names[name].text;
            for i in 0..len(files) {
                file = files[i];
                entry = ak_residency_named(&state.stream.jobs[file].decoded.materials,slice(text,0,len(text)));
                if entry != 0 { break; }
            }
        }
        if entry == 0 {
            let bytes: &Buffer<U8> = &state.stream.jobs[mesh].decoded.model.names[name].text;
            let missing: Buffer<U8> = ak_text_copy(slice(bytes,0,len(bytes)));
            return ak_residency_error(state,demand,slice(&missing,0,len(&missing)),-17,0);
        }
        return ak_residency_material(state,source,demand,file,entry-1);
    }

    fn ak_residency_sections(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        at: USize) -> Bool {
        let count: USize = len(&state.stream.jobs[at].decoded.model.libraries);
        let mut files: Buffer<USize> = buffer<USize>(0);
        for i in 0..count {
            let path: Buffer<U8> = ak_residency_mtl_path(&state.stream.jobs[at],i);
            let id: USize = ak_residency_need(state,source,demand,slice(&path,0,len(&path)),3);
            if id != 0 { push(&mut files,id-1); }
        }
        if len(&files) != count { return false; }
        let names: USize = len(&state.stream.jobs[at].decoded.model.names);
        let bytes: USize = (names+1)*size_of<USize>();
        if bytes > len(&state.scratch.bytes) { state.scratch = ak_arena_create(bytes); }
        let marker: USize = state.scratch.used;
        let table: AkArenaRange = ak_arena_alloc(&mut state.scratch,bytes,align_of<USize>());
        if table.size == 0 { ak_residency_error(state,demand,utf8_bytes("Mesh materials"),-22,0); return false; }
        for i in 0..names+1 { write_le<USize>(&mut state.scratch.bytes,table.offset+i*size_of<USize>(),USize(0)); }
        let mut ready: Bool = true;
        let sections: USize = len(&state.stream.jobs[at].decoded.sections);
        for i in 0..sections {
            let slot: USize = state.stream.jobs[at].decoded.sections[i];
            let mut index: USize = 0;
            if slot != 0 && count != 0 {
                let offset: USize = table.offset+slot*size_of<USize>();
                index = read_le<USize>(&state.scratch.bytes,offset);
                if index == 0 {
                    index = ak_residency_section(state,source,demand,&files,at,slot-1);
                    write_le<USize>(&mut state.scratch.bytes,offset,index);
                }
                if index == 0 { ready = false; }
            }
            if demand.draw { state.stream.jobs[at].decoded.model.mesh.ranges[i].material = index; }
        }
        ak_arena_rewind(&mut state.scratch,marker);
        return ready;
    }

    fn ak_residency_take_refs(gl: &mut AkGlMaterials) -> Buffer<AkGlMapRef> { return move gl.refs; }

    fn ak_residency_gl_maps(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand, at: USize) -> Bool {
        if len(&state.stream.jobs[at].decoded.gl.refs) == 0 { return true; }
        // Inserting a dependency can relocate jobs. Keep only the parent index
        // and move its reference list out until all requests have been issued.
        let mut refs: Buffer<AkGlMapRef> = ak_residency_take_refs(&mut state.stream.jobs[at].decoded.gl);
        let mut ready: Bool = true;
        for i in 0..len(&refs) {
            if refs[i].embedded != 0 { continue; }
            let path: Slice<U8> = slice(&refs[i].path,0,len(&refs[i].path));
            let id: USize = ak_stream_request_variant(&mut state.stream,source,path,0x40000002,demand.priority,268435456,refs[i].usage);
            if ak_residency_ready(state,demand,path,id) == 0 { ready = false; continue; }
            refs[i].cost = state.stream.jobs[id-1].decoded.gl_cost;
            refs[i].resolved = id;
        }
        if ready && !ak_gl_maps_fit(&refs,state.stream.jobs[at].decoded.gl.limit) {
            let path: Buffer<U8> = ak_text_copy(slice(&state.stream.jobs[at].path,0,len(&state.stream.jobs[at].path)));
            ak_residency_error(state,demand,slice(&path,0,len(&path)),-43,0);
            ready = false;
        }
        // Publish only complete meshes. A prefetch never consumes a library
        // slot or removes pixels from the decoded job.
        if ready && demand.draw {
            for i in 0..len(&refs) {
                if refs[i].embedded != 0 { continue; }
                let index: USize = ak_residency_bind_texture(state,refs[i].resolved-1);
                refs[i].resolved = index;
            }
        }
        state.stream.jobs[at].decoded.gl.refs = move refs;
        return ready;
    }

    fn ak_residency_mesh(state: &mut AkResidency, source: &AkAssetSource, demand: AkCellDemand,
        reference: Slice<U8>) -> USize {
        let builtin: U32 = ak_mesh_kind(reference);
        if builtin != 0 { return cast<USize>(builtin); }
        let id: USize = ak_residency_asset(state,source,demand,reference,1);
        if id == 0 { return 0; }
        let at: USize = id-1;
        let link: AkDrawLink = state.links[at];
        if link.resolved && (link.visible || !demand.draw) { return link.index; }
        let gl: Bool = len(&state.stream.jobs[at].decoded.gl.entries) != 0;
        let mut ready: Bool = false;
        if gl { ready = ak_residency_gl_maps(state,source,demand,at); }
        else { ready = ak_residency_sections(state,source,demand,at); }
        let mut index: USize = 0;
        if ready && demand.draw {
            index = len(&state.library.meshes);
            let mut mesh: AkMesh = ak_residency_take_mesh(&mut state.stream.jobs[at].decoded.model);
            if gl {
                let asset: &mut AkDecodedAsset = &mut state.stream.jobs[at].decoded;
                for i in 0..len(&asset.gl.images) {
                    push(&mut state.textures,at);
                    push(&mut state.texture_parts,i+1);
                }
                ak_gl_bind(&mut state.library,&mut mesh,&mut asset.gl,&asset.sections);
            }
            push(&mut state.library.meshes,move mesh);
            push(&mut state.meshes,at);
        } else if ready { index = 1; }
        state.links[at] = AkDrawLink(index,true,demand.draw);
        return index;
    }

    fn ak_residency_member(state: &mut AkResidency, source: &AkAssetSource, world: &AkWorld,
        slot: USize, demand: AkCellDemand) -> Bool {
        let mut ready: Bool = true;
        let entity: &AkEntityMesh = &world.entities[slot].mesh;
        let mut mesh: USize = 0;
        if slot < len(&state.terrain_slots) { mesh = state.terrain_slots[slot]; }
        if mesh == 0 { mesh = ak_residency_mesh(state,source,demand,slice(&entity.mesh,0,len(&entity.mesh))); }
        let reference: Slice<U8> = slice(&entity.material,0,len(&entity.material));
        let mut material: USize = 0;
        if (world.entities[slot].components & U32(64)) != 0 {
            material = ak_residency_sprite(state,source,demand,reference,world.entities[slot].sprite);
        } else { material = ak_residency_override(state,source,demand,reference); }
        let mut images: Array<USize,5> = zero<Array<USize,5>>();
        for j in 0..len(&world.entities[slot].maps) {
            let file: &Buffer<U8> = &world.entities[slot].maps[j].path;
            if len(file) == 0 { continue; }
            let path: Buffer<U8> = ak_asset_reference(utf8_bytes(""),slice(file,0,len(file)));
            if len(&path) == 0 {
                ak_residency_error(state,demand,slice(file,0,len(file)),-14,0);
                return false;
            }
            let mut kind: U32 = 2;
            if j == 1 { kind = 0xc0000002; }
            else if j == 2 || j == 3 { kind = 0x80000002; }
            images[j] = ak_residency_texture_mode(state,source,demand,slice(&path,0,len(&path)),kind);
            if images[j] == 0 { material = 0; }
        }
        if state.issue.status != 0 { return false; }
        if mesh == 0 || material == 0 { ready = false; }
        else if demand.draw {
            let mut paint: USize = 0;
            if slot < len(&state.terrain_paint) { paint = state.terrain_paint[slot]; }
            if paint != 0 { images[0] = paint; }
            let binding: AkMeshBinding = ak_mesh_bind_effects(&mut state.library,mesh,material-1,
                world.entities[slot].surface,world.entities[slot].emitter,images);
            ak_mesh_land_material(&mut state.library,binding,paint);
            let shaded: AkMeshBinding = ak_mesh_shader(&mut state.library,binding,&world.entities[slot].shader);
            state.library.bindings[slot] = shaded;
            ak_render_rotation(&mut state.library,slot,world.entities[slot].transform.value.rotation);
            push(&mut state.bound,slot);
        }
        return ready;
    }

    fn ak_residency_cell(state: &mut AkResidency, source: &AkAssetSource, world: &AkWorld, at: USize) -> Bool {
        let demand: AkCellDemand = AkCellDemand(state.grid.cells[at].priority,state.grid.cells[at].active);
        if state.pressure && !demand.draw { return false; }
        let mut ready: Bool = true;
        let count: USize = len(&state.grid.cells[at].members);
        for i in 0..count {
            let id: AkEntityId = state.grid.cells[at].members[i];
            if ak_ecs_row(world,id) == 0 { continue; }
            let slot: USize = cast<USize>(id.index)-1;
            if slot < len(&state.forest.demand) {
                let level: U8 = state.forest.demand[slot];
                if level == 0 { continue; }
                if level == 1 {
                    // A speculative fetch must never block the active cell.
                    if !state.pressure { ak_residency_member(state,source,world,slot,AkCellDemand(3,false)); }
                    continue;
                }
            }
            if !ak_residency_member(state,source,world,slot,demand) {
                if state.issue.status != 0 { return false; }
                ready = false;
            }
        }
        return ready;
    }

    fn ak_residency_order(state: &mut AkResidency) -> Unit {
        let count: USize = len(&state.library.meshes);
        if count > len(&state.scratch.bytes) { state.scratch = ak_arena_create(count); }
        let flags: AkArenaRange = ak_arena_alloc(&mut state.scratch,count,1);
        for i in 0..count { state.scratch.bytes[flags.offset+i] = 0; }
        for i in 0..len(&state.bound) {
            let binding: AkMeshBinding = state.library.bindings[state.bound[i]];
            if ak_material_blends(state.library.materials[binding.material].surface) {
                state.scratch.bytes[flags.offset+binding.mesh] = 1;
            }
        }
        for i in 1..count {
            let mut original: Bool = state.scratch.bytes[flags.offset+i] != 0;
            for j in 0..len(&state.library.meshes[i].ranges) {
                let material: USize = state.library.meshes[i].ranges[j].material;
                if ak_material_blends(state.library.materials[material].surface) { original = true; break; }
            }
            if i < len(&state.builtin_orders) {
                ak_stream_choose_order(&mut state.library.meshes[i],&mut state.builtin_orders[i],original);
            } else {
                let at: USize = state.meshes[i-len(&state.builtin_orders)];
                ak_stream_choose_order(&mut state.library.meshes[i],&mut state.stream.jobs[at].decoded.order,original);
            }
        }
        ak_arena_rewind(&mut state.scratch,0);
    }

    fn ak_residency_textures(state: &mut AkResidency) -> Unit {
        let count: USize = len(&state.textures);
        if len(&state.texture_ids) != count { state.textures_changed = true; }
        resize(&mut state.texture_ids,count);
        for i in 0..count {
            let id: AkResourceHandle = state.stream.jobs[state.textures[i]].handle_;
            if state.texture_ids[i].index != id.index || state.texture_ids[i].generation != id.generation {
                state.textures_changed = true;
            }
            state.texture_ids[i] = id;
        }
        let slots: USize = len(&state.library.materials)*5;
        if len(&state.material_keys) != slots { state.textures_changed = true; }
        resize(&mut state.material_keys,slots);
        for i in 0..len(&state.library.materials) {
            let m: AkMeshMaterial = state.library.materials[i];
            for j in 0..5 {
                let mut key: USize = ak_material_image(m,j)*2;
                if ak_material_clamp(m,j) { key = key+1; }
                if key != state.material_keys[i*5+j] { state.textures_changed = true; }
                state.material_keys[i*5+j] = key;
            }
        }
    }

    fn ak_residency_bind(state: &mut AkResidency, source: &AkAssetSource, world: &AkWorld) -> Unit {
        ak_residency_park(state,len(&world.entities));
        if world.weather.enabled { state.library.animated = true; }
        ak_stream_begin(&mut state.stream);
        state.waiting = false;
        let count: USize = len(&state.grid.live);
        for i in 0..count {
            let at: USize = state.grid.live[i];
            let ready: Bool = ak_residency_cell(state,source,world,at);
            if state.issue.status != 0 { return; }
            state.grid.cells[at].ready = ready;
            if !ready && state.grid.cells[at].active { state.waiting = true; }
        }
        // An active tile may reference several species outside the camera grid.
        // Keep their resource bindings alive, never the entire authoring cell.
        for row in 0..len(&state.terrain_owners) {
            let root: USize = state.terrain_owners[row];
            let t: &AkTerrain = &world.entities[root].terrain;
            if !t.streaming && (state.library.bindings[root].mesh == 0 || !ak_forest_present(t)) { continue; }
            for k in 0..len(&t.nodes)+2 {
                let mut slot: USize = root;
                if k == 1 {
                    if t.scatter == 0 || ak_ecs_row(world,AkEntityId(t.scatter,t.scatter_generation)) == 0 { continue; }
                    slot = cast<USize>(t.scatter)-1;
                } else if k >= 2 {
                    let ref_: AkLandNode = t.nodes[k-2];
                    if ref_.kind != 77 || ref_.amount == 0.0 || ref_.detail == 0.0 { continue; }
                    let id: AkEntityId = AkEntityId(cast<U32>(ref_.amount),cast<U32>(ref_.detail));
                    if ak_ecs_row(world,id) == 0 { continue; }
                    slot = cast<USize>(id.index)-1;
                    if world.entities[slot].terrain.cells != 0 || (world.entities[slot].components & U32(17)) != 17 { continue; }
                }
                if state.library.bindings[slot].mesh != 0 { continue; }
                if !ak_residency_member(state,source,world,slot,AkCellDemand(0,true)) {
                    if state.issue.status != 0 { return; }
                    state.waiting = true;
                }
            }
        }
        for j in 0..len(&state.bound) {
            let slot: USize = state.bound[j];
            if world.entities[slot].terrain.cells != 0 { ak_mesh_land_opaque(&mut state.library,slot); }
        }
        ak_partition_summary(&mut state.grid);
        ak_residency_draw_list(world,&state.bound,&mut state.library.selection.meshes);
        ak_residency_order(state);
        // Mesh slots and optimized index order may change without a texture reload.
        state.library.geometry_epoch = os_monotonic_ns();
        ak_residency_textures(state);
        ak_stream_sweep(&mut state.stream);
    }

    fn ak_residency_blocked(state: &mut AkResidency) -> Unit {
        if !state.pressure {
            state.pressure = true;
            state.refresh = true;
            return;
        }
        if state.stream.manager.stats.pending != 0 { return; }
        for i in 0..len(&state.stream.order) {
            let job: &AkStreamJob = &state.stream.jobs[state.stream.order[i]];
            if !job.ready && job.status == 0 {
                state.issue = AkRenderIssue(ak_text_copy(slice(&job.path,0,len(&job.path))),0,-22);
                return;
            }
        }
    }

    fn ak_residency_update(state: &mut AkResidency, source: &AkAssetSource, world: &AkWorld,
        camera: AkWorldPosition, wait: Bool) -> Bool {
        let completed: Bool = ak_stream_poll(&mut state.stream,wait);
        ak_partition_sources(&mut state.grid,world);
        let forest: Bool = ak_forest_update(&mut state.forest,world,camera,state.grid.dirty);
        let moved: Bool = ak_partition_update(&mut state.grid,camera,state.stream.frame) || forest;
        if moved { state.pressure = false; }
        // Coalesce partial completions only while synchronously opening a
        // scene. Interactive frames still publish ready objects immediately.
        let defer_bind: Bool = wait && !moved && state.waiting && state.stream.stats.in_flight != 0 &&
            (completed || state.refresh);
        let changed: Bool = !defer_bind && (completed || moved || state.refresh);
        state.refresh = defer_bind;
        state.textures_changed = false;
        if changed { ak_residency_bind(state,source,world); }
        if state.issue.status != 0 { return false; }
        let limits: AkWorkBudget = ak_frame_admit(&state.costs,state.stream.budget.loads,state.stream.budget.bytes,len(&state.bound));
        if changed { ak_mesh_workers(&mut state.library,len(&state.bound),limits.grain); }
        else { ak_frame_workers(&mut state.library.workers,len(&state.bound),limits.grain); }
        if ak_stream_dispatch_budget(&mut state.stream,limits) { state.refresh = true; }
        if state.waiting && !state.refresh && state.stream.stats.in_flight == 0 && !state.grid.stats.limited {
            ak_residency_blocked(state);
        }
        return changed;
    }

    fn ak_residency_drain(state: &mut AkResidency, source: &AkAssetSource, world: &AkWorld,
        camera: AkWorldPosition) -> Unit {
        while state.issue.status == 0 {
            ak_residency_update(state,source,world,camera,true);
            if !state.waiting && !state.grid.stats.limited && !state.refresh && state.stream.stats.in_flight == 0 { return; }
        }
    }
}
