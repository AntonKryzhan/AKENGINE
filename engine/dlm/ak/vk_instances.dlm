module ak.vk_instances
import ak.raster
import ak.vk_pipeline

native {
    record AkCasterPose repr(C) { orientation: AkQuat; origin: AkVec3; }
    record AkGpuObject repr(C) {
        caster: AkCasterPose;
        rotation: AkQuat; position: AkVec3; radius: F32; scale: AkVec3; center: AkVec3;
        // Reuse the alignment gaps in the 128-byte row. Direct packet callers
        // can still supply a transform without a world-space caster.
        cell_origin: AkVec3; pose: USize; key: U32; moving: Bool; bent: Bool; cell_space: Bool; stamp: U64; site: U64;
    }
    record AkGpuRange repr(C) { first: U32; count: U32; base: I32; }
    record AkGpuGeometry repr(C) { levels: USize; ranges: Array<AkGpuRange,9>; canopy: USize; bucket: USize; mixed: Bool; skin: USize; sets: USize; morph: USize; }
    record AkGpuBucket repr(C) { binding: AkMeshBinding; next: USize; objects: Buffer<AkGpuObject>; ray_order: Buffer<USize>; }
    // One bit per 8x8 block inside a patch of at most 64x64 cells.
    record AkTerrainChoice repr(C) { level: USize; detail: U64; }
    record AkGpuCollector repr(C) {
        terrain: Buffer<AkTerrainChoice>;
        lookup: Buffer<USize>; geometry: Buffer<AkGpuGeometry>; buckets: Buffer<AkGpuBucket>; groups: USize; poses: Buffer<AkPose>;
        palettes: Buffer<U32>; resident: Bool;
    }
    record AkGpuCall repr(C) {
        command: USize; visible: USize; source: USize; casters: U32; commands: USize; count_slot: USize; mesh_commands: USize;
    }
    record AkGpuSeed repr(C) { range: AkGpuRange; slot: USize; score: F32; }
    record AkGpuPacket repr(C) {
        terrain_patches: USize; terrain_jobs: USize; terrain_metrics: USize;
        compact_first: USize; compactions: USize; mesh_runs: USize;
        words: Buffer<U32>; groups: USize; shadow: U32; quality: U32;
        live_groups: USize; mask_groups: USize; mask_words: USize; seeds: Buffer<AkGpuSeed>; weakest: USize; emits: USize; emit_map: USize; emit_groups: USize; pack_lanes: USize; single_draw: Bool;
    }

    // Keep insertion order in buckets. The table stores one-based indices, never pointers.
    fn ak_gpu_lookup(c: &AkGpuCollector, binding: AkMeshBinding) -> USize {
        let mask: USize = len(&c.lookup)-1;
        let mix: U64 = wrapping_mul(cast<U64>(binding.mesh),U64(0x9e3779b97f4a7c15)) ^
            wrapping_mul(cast<U64>(binding.material),U64(0xc2b2ae3d27d4eb4f));
        let mut at: USize = cast<USize>(mix ^ (mix >> 32)) & mask;
        while c.lookup[at] != 0 {
            let item: AkMeshBinding = c.buckets[c.lookup[at]-1].binding;
            if item.mesh == binding.mesh && item.material == binding.material { break; }
            at = (at+1) & mask;
        }
        return at;
    }

    fn ak_gpu_bucket(c: &mut AkGpuCollector, binding: AkMeshBinding) -> USize {
        let previous: USize = c.geometry[binding.mesh].bucket;
        if previous != 0 && c.buckets[previous-1].binding.material == binding.material { return previous; }
        let count: USize = len(&c.buckets);
        if count >= 16 && count*2 >= len(&c.lookup) {
            c.lookup = buffer<USize>(count*4);
            for i in 0..count {
                let key: USize = ak_gpu_lookup(&*c,c.buckets[i].binding);
                c.lookup[key] = i+1;
            }
        }
        let mut at: USize = 0;
        if len(&c.lookup) == 0 {
            let mut item: USize = previous;
            while item != 0 {
                if c.buckets[item-1].binding.material == binding.material { return item; }
                item = c.buckets[item-1].next;
            }
        } else {
            at = ak_gpu_lookup(&*c,binding);
            if c.lookup[at] != 0 { return c.lookup[at]; }
        }
        push(&mut c.buckets,AkGpuBucket(binding,previous,buffer<AkGpuObject>(0),buffer<USize>(0)));
        c.geometry[binding.mesh].bucket = count+1;
        if len(&c.lookup) != 0 { c.lookup[at] = count+1; }
        return count+1;
    }

    record AkGpuReady repr(C) { binding: AkMeshBinding; object: AkGpuObject; mode: U32; pivot: AkVec3; }

    record AkGpuHistory repr(C) {
        position: AkWorldPosition; view: AkQuat; moved: Bool; turned: Bool; bounds: Buffer<AkAabb>; rows: Buffer<AkGpuReady>;
    }

    fn ak_gpu_same_vec(a: AkVec3, b: AkVec3) -> Bool {
        return bits(a.x) == bits(b.x) && bits(a.y) == bits(b.y) && bits(a.z) == bits(b.z);
    }

    fn ak_gpu_history_begin(h: &mut AkGpuHistory, camera: AkRasterCamera, meshes: &Buffer<AkMesh>) -> Unit {
        let a: AkWorldPosition = h.position;
        let b: AkWorldPosition = camera.position;
        let q: AkQuat = camera.view;
        if !ak_world_cells_equal(a.cell,b.cell) { resize(&mut h.rows,0); }
        h.moved = bits(a.x) != bits(b.x) || bits(a.y) != bits(b.y) || bits(a.z) != bits(b.z);
        h.turned = bits(h.view.x) != bits(q.x) || bits(h.view.y) != bits(q.y) || bits(h.view.z) != bits(q.z) || bits(h.view.w) != bits(q.w);
        h.position = b; h.view = q;
        if len(&h.bounds) != len(meshes) { resize(&mut h.rows,0); resize(&mut h.bounds,len(meshes)); }
        for i in 0..len(meshes) {
            let next: AkAabb = meshes[i].bounds;
            let old: AkAabb = h.bounds[i];
            if !ak_gpu_same_vec(old.minimum,next.minimum) || !ak_gpu_same_vec(old.maximum,next.maximum) {
                resize(&mut h.rows,0);
                h.bounds[i] = next;
            }
        }
    }

    fn ak_sun_mix(key: U64, word: U64) -> U64 {
        return wrapping_mul(key ^ word,U64(0x9e3779b185ebca87));
    }

    fn ak_sun_vec(key: U64, value: AkVec3) -> U64 {
        let xy: U64 = (cast<U64>(bits(value.x)) << 32) | cast<U64>(bits(value.y));
        return ak_sun_mix(ak_sun_mix(key,xy),cast<U64>(bits(value.z)));
    }

    // Hash the authoritative transform, independently of camera view, jitter
    // and screen-space LOD. Rebase cell coordinates before converting to float.
    fn ak_sun_stamp(p: AkWorldPosition, t: AkEulerTransform, cell: AkWorldCell, binding: AkMeshBinding) -> U64 {
        let mut h: U64 = ak_sun_mix(cast<U64>(binding.mesh),cast<U64>(binding.material));
        if ak_world_cells_equal(cell,p.cell) { h = ak_sun_vec(h,zero<AkVec3>()); }
        else { h = ak_sun_vec(h,ak_world_cell_delta(cell,p.cell,1024.0)); }
        h = ak_sun_mix(ak_sun_mix(ak_sun_mix(h,bits(p.x)),bits(p.y)),bits(p.z));
        return ak_sun_vec(ak_sun_vec(h,t.rotation),t.scale);
    }

    fn ak_gpu_object(entity: &AkEntity, slot: USize, binding: AkMeshBinding, bounds: AkAabb, camera: AkRasterCamera, pose: USize) -> AkGpuReady {
        return ak_gpu_rotated_object(entity,slot,binding,bounds,camera,pose,ak_transform_quat_from_euler(entity.transform.value.rotation));
    }

    fn ak_gpu_rotated_object(entity: &AkEntity, slot: USize, binding: AkMeshBinding, bounds: AkAabb, camera: AkRasterCamera,
        pose: USize, orientation: AkQuat) -> AkGpuReady {
        let t: AkEulerTransform = entity.transform.value;
        let origin: AkWorldPosition = ak_ecs_position(entity);
        return ak_gpu_transform(slot,binding,bounds,camera,pose,orientation,t,origin,ak_ecs_driven(entity),0);
    }

    fn ak_gpu_transform(slot: USize, binding: AkMeshBinding, bounds: AkAabb, camera: AkRasterCamera,
        pose: USize, orientation: AkQuat, t: AkEulerTransform, origin: AkWorldPosition, moving: Bool, site: U64) -> AkGpuReady {
        let caster: AkCasterPose = AkCasterPose(orientation,ak_world_relative(origin,camera.position,1024.0));
        let rotation: AkQuat = ak_geo_quat_normalize(ak_geo_quat_multiply(camera.view,caster.orientation));
        let position: AkVec3 = ak_geo_rotate(camera.view,caster.origin);
        let pivot: AkVec3 = ak_geo_rotate(rotation,ak_raster_product(ak_geo_center(bounds),t.scale));
        let center: AkVec3 = ak_geo_add(position,pivot);
        let radius: F32 = ak_geo_length(ak_raster_product(ak_geo_extents(bounds),t.scale))*1.00001+0.00001;
        if !is_finite(radius) || !ak_geo_vec_finite(center) || !ak_geo_vec_finite(position) { return zero<AkGpuReady>(); }
        let mut key: U32 = 0;
        // The low byte stores visibility. Film still accepts only the first
        // 2048 exact FP16 keys, but the editor can identify the full 24-bit range.
        if slot < 16777214 { key = cast<U32>(slot+2); }
        // Derive the TLAS translation directly from the authoritative pose.
        // Adding the eye back to a rounded view vector would drift on a pan.
        let mut cell: AkVec3 = ak_world_local_float(origin);
        if !ak_world_cells_equal(origin.cell,camera.position.cell) {
            cell = ak_world_relative(origin,AkWorldPosition(camera.position.cell,0.0,0.0,0.0),1024.0);
        }
        return AkGpuReady(binding,AkGpuObject(caster,rotation,position,radius,t.scale,center,cell,pose,key,moving,false,true,
            ak_sun_stamp(origin,t,camera.position.cell,binding),site),1,pivot);
    }

    // The rotated pivot is independent of the eye translation. Keep it explicitly:
    // subtracting the previous position from the rounded center loses precision.
    fn ak_gpu_reproject(old: &AkGpuReady, history: &AkGpuHistory, bounds: AkAabb, origin: AkWorldPosition) -> AkGpuReady {
        if !history.moved && !history.turned { return *old; }
        let mut o: AkGpuObject = old.object;
        let mut pivot: AkVec3 = old.pivot;
        if history.moved { o.caster.origin = ak_world_relative(origin,history.position,1024.0); }
        if history.turned {
            o.rotation = ak_geo_quat_normalize(ak_geo_quat_multiply(history.view,o.caster.orientation));
            pivot = ak_geo_rotate(o.rotation,ak_raster_product(ak_geo_center(bounds),o.scale));
        }
        o.position = ak_geo_rotate(history.view,o.caster.origin);
        o.center = ak_geo_add(o.position,pivot);
        if !ak_geo_vec_finite(o.center) || !ak_geo_vec_finite(o.position) { return zero<AkGpuReady>(); }
        return AkGpuReady(old.binding,o,1,pivot);
    }

    fn ak_gpu_prepare(entity: &AkEntity, slot: USize, meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>,
        bindings: &Buffer<AkMeshBinding>, geometry: &Buffer<AkGpuGeometry>, camera: AkRasterCamera) -> AkGpuReady {
        return ak_gpu_prepare_rotation(entity,slot,meshes,materials,bindings,geometry,camera,zero<AkMeshRotation>());
    }

    fn ak_gpu_prepare_rotation(entity: &AkEntity, slot: USize, meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>,
        bindings: &Buffer<AkMeshBinding>, geometry: &Buffer<AkGpuGeometry>, camera: AkRasterCamera, entry: AkMeshRotation) -> AkGpuReady {
        let empty: AkGpuHistory = zero<AkGpuHistory>();
        return ak_gpu_prepare_row(entity,slot,meshes,materials,bindings,geometry,camera,entry,&empty,0);
    }

    fn ak_gpu_prepare_row(entity: &AkEntity, slot: USize, meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>,
        bindings: &Buffer<AkMeshBinding>, geometry: &Buffer<AkGpuGeometry>, camera: AkRasterCamera, entry: AkMeshRotation,
        history: &AkGpuHistory, row: USize) -> AkGpuReady {
        if entity.decal.kind == 4 || entity.emitter.mode != 0 || !ak_ecs_visible(entity) ||
            (entity.components & U32(81)) != U32(17) { return zero<AkGpuReady>(); }
        let mut binding: AkMeshBinding = zero<AkMeshBinding>();
        if slot < len(bindings) { binding = bindings[slot]; }
        else { binding.mesh = cast<USize>(ak_mesh_kind(slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh)))); }
        let index: USize = binding.mesh;
        if index == 0 || index >= len(meshes) || binding.material >= len(materials) { return zero<AkGpuReady>(); }
        let mesh: &AkMesh = &meshes[index];
        if len(&mesh.indices) == 0 || !ak_geo_valid_aabb(mesh.bounds) { return zero<AkGpuReady>(); }
        if ak_material_blends(materials[binding.material].surface) || (binding.material == 0 && geometry[index].mixed) {
            return AkGpuReady(binding,zero<AkGpuObject>(),2,zero<AkVec3>());
        }
        if len(&mesh.rig.weights) != 0 { return AkGpuReady(binding,zero<AkGpuObject>(),3,zero<AkVec3>()); }
        // Check visibility, binding, geometry and pose eligibility before reuse.
        // Jitter, projection, wind and lighting are applied downstream.
        if row < len(&history.rows) && slot < 16777214 {
            let old: &AkGpuReady = &history.rows[row];
            if old.mode == 1 && old.object.key == cast<U32>(slot+2) && old.binding.mesh == index &&
                old.binding.material == binding.material && old.object.moving == ak_ecs_driven(entity) {
                let p: AkWorldPosition = ak_ecs_position(entity);
                if old.object.stamp == ak_sun_stamp(p,entity.transform.value,camera.position.cell,binding) {
                    return ak_gpu_reproject(old,history,mesh.bounds,p);
                }
            }
        }
        if ak_mesh_rotation_matches(entry,entity.transform.value.rotation) {
            return ak_gpu_rotated_object(entity,slot,binding,mesh.bounds,camera,0,entry.q);
        }
        return ak_gpu_object(entity,slot,binding,mesh.bounds,camera,0);
    }

    fn ak_gpu_job(row: USize, world: &AkWorld, order: &Buffer<U32>, meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>,
        bindings: &Buffer<AkMeshBinding>, geometry: &Buffer<AkGpuGeometry>, camera: AkRasterCamera) -> AkGpuReady guarantees(ThreadSafe) {
        let slot: USize = cast<USize>(order[row])-1;
        return ak_gpu_prepare(&world.entities[slot],slot,meshes,materials,bindings,geometry,camera);
    }

    fn ak_gpu_job_rotation(row: USize, world: &AkWorld, order: &Buffer<U32>, meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>,
        bindings: &Buffer<AkMeshBinding>, geometry: &Buffer<AkGpuGeometry>, camera: AkRasterCamera,
        rotations: &Buffer<AkMeshRotation>, history: &AkGpuHistory) -> AkGpuReady guarantees(ThreadSafe) {
        let slot: USize = cast<USize>(order[row])-1;
        let mut entry: AkMeshRotation = zero<AkMeshRotation>();
        if slot < len(rotations) { entry = rotations[slot]; }
        return ak_gpu_prepare_row(&world.entities[slot],slot,meshes,materials,bindings,geometry,camera,entry,history,row);
    }

    fn ak_gpu_dispatch(world: &AkWorld, library: &AkMeshLibrary, collector: &AkGpuCollector, camera: AkRasterCamera,
        jobs: &mut AkJobStats, history: &AkGpuHistory) -> Buffer<AkGpuReady> {
        let count: USize = ak_raster_instance_count(world,&library.selection);
        let grain: USize = ak_jobs_grain(&library.workers,count,64);
        if count < 512 || !ak_jobs_parallel(&library.workers,count,grain) { return zero<Buffer<AkGpuReady>>(); }
        ak_jobs_record(jobs,&library.workers,count,grain);
        if library.selection.enabled {
            return parallel_map(&library.workers.pool[0],0,count,grain,ak_gpu_job_rotation,world,&library.selection.meshes,
                &library.meshes,&library.materials,&library.bindings,&collector.geometry,camera,&library.rotations,history);
        }
        return parallel_map(&library.workers.pool[0],0,count,grain,ak_gpu_job_rotation,world,&world.order,
            &library.meshes,&library.materials,&library.bindings,&collector.geometry,camera,&library.rotations,history);
    }

    // Only the owner assigns palette offsets and bucket numbers, in source order.
    fn ak_gpu_commit(collector: &mut AkGpuCollector, entity: &AkEntity, slot: USize,
        library: &AkMeshLibrary, camera: AkRasterCamera, item: AkGpuReady) -> Bool {
        if item.mode == 0 { return true; }
        if item.mode == 2 { return false; }
        let binding: AkMeshBinding = item.binding;
        let mesh: &AkMesh = &library.meshes[binding.mesh];
        let mut object: AkGpuObject = item.object;
        if item.mode == 3 {
            let skin: AkPose = ak_pose_sample(&mesh.rig,entity.playback,library.canvas_time);
            if !ak_geo_valid_aabb(skin.bounds) { return true; }
            let ready: AkGpuReady = ak_gpu_object(entity,slot,binding,skin.bounds,camera,len(&collector.poses)+1);
            if ready.mode == 0 { return true; }
            object = ready.object;
            push(&mut collector.poses,move skin);
        }
        ak_gpu_append(collector,binding,object);
        return true;
    }

    fn ak_gpu_append(collector: &mut AkGpuCollector, binding: AkMeshBinding, object: AkGpuObject) -> Unit {
        let bucket: USize = ak_gpu_bucket(collector,binding);
        if len(&collector.buckets[bucket-1].objects)%64 == 0 { collector.groups = collector.groups+1; }
        push(&mut collector.buckets[bucket-1].objects,object);
    }

    // One contiguous dispatch for all tiles. Publish buckets on the owner thread
    // in the original order, including tile surfaces, scars and extra stumps.
    record AkGroundRange repr(C) { row: USize; first: USize; slot: USize; }
    fn ak_gpu_ground_row(tile: &AkGroundTile, foliage: &AkFoliage, meshes: &Buffer<AkMesh>,
        camera: AkRasterCamera, range: AkGroundRange, row: USize, history: &AkGpuHistory) -> AkGpuReady {
        let mut j: USize = row-range.first;
        if tile.static_owner != 0 { j = j+1; }
        let mut item: AkGroundItem = tile.shape;
        if j != 0 { item = ak_stem_item(foliage,range.row,j-1,tile); }
        let p: AkWorldPosition = item.position;
        let t: AkEulerTransform = AkEulerTransform(zero<AkVec3>(),item.rotation,item.scale);
        let mut orientation: AkQuat = zero<AkQuat>();
        let bent: Bool = j != 0 && j <= len(&tile.objects) && !ak_gpu_same_vec(tile.objects[j-1].rotation,item.rotation);
        // Resolve live poses and extra stumps before consulting the static tile cache.
        // A ring slot may now refer to a different species or another world position.
        if !bent && row < len(&history.rows) && range.slot < 16777214 {
            let old: &AkGpuReady = &history.rows[row];
            if old.mode == 1 && !old.object.bent && old.object.key == cast<U32>(range.slot+2) &&
                old.binding.mesh == item.binding.mesh && old.binding.material == item.binding.material &&
                old.object.stamp == ak_sun_stamp(p,t,camera.position.cell,item.binding) {
                return ak_gpu_reproject(old,history,meshes[item.binding.mesh].bounds,p);
            }
        }
        if j != 0 && j <= len(&tile.rotations) && !bent {
            orientation = tile.rotations[j-1];
        } else { orientation = ak_transform_quat_from_euler(item.rotation); }
        // Wind, contacts and a falling trunk do not change XZ membership.
        let site: U64 = ak_sun_mix(ak_sun_mix(ak_sun_vec(1,ak_world_cell_delta(camera.position.cell,p.cell,1024.0)),bits(p.x)),bits(p.z)) | U64(1);
        let mut ready: AkGpuReady = ak_gpu_transform(range.slot,item.binding,meshes[item.binding.mesh].bounds,camera,0,orientation,t,p,false,site);
        ready.object.bent = bent;
        return ready;
    }

    fn ak_gpu_ground_job(row: USize, tiles: &Buffer<AkGroundTile>, foliage: &AkFoliage, meshes: &Buffer<AkMesh>,
        camera: AkRasterCamera, spans: &Buffer<AkGroundRange>, history: &AkGpuHistory) -> AkGpuReady guarantees(ThreadSafe) {
        let mut low: USize = 0;
        let mut high: USize = len(spans);
        while low+1 < high {
            let mid: USize = (low+high)/2;
            if spans[mid].first <= row { low = mid; }
            else { high = mid; }
        }
        let range: AkGroundRange = spans[low];
        return ak_gpu_ground_row(&(*tiles)[range.row],foliage,meshes,camera,range,row,history);
    }

    fn ak_gpu_ground(collector: &mut AkGpuCollector, f: &AkFoliage, lib: &AkMeshLibrary,
        camera: AkRasterCamera, jobs: &mut AkJobStats) -> Unit {
        let mut fresh: AkGpuHistory = zero<AkGpuHistory>();
        ak_gpu_ground_cached(collector,f,lib,camera,jobs,&mut fresh,false);
    }

    fn ak_gpu_ground_cached(collector: &mut AkGpuCollector, f: &AkFoliage, lib: &AkMeshLibrary,
        camera: AkRasterCamera, jobs: &mut AkJobStats, history: &mut AkGpuHistory, persistent: Bool) -> Unit {
        let mut spans: Buffer<AkGroundRange> = buffer<AkGroundRange>(0);
        let mut count: USize = 0;
        for i in 0..len(&lib.ground.tiles) {
            let t: &AkGroundTile = &lib.ground.tiles[i];
            let mut owner: USize = t.static_owner;
            let mut n: USize = len(&t.objects)+ak_stem_extras(f,i);
            if owner == 0 { owner = lib.ground.owner; n = n+1; }
            if n == 0 { continue; }
            push(&mut spans,AkGroundRange(i,count,owner-1));
            count = count+n;
        }
        // Cap persistent history per frame slot. Larger streams still use the normal parallel path.
        let keep: Bool = persistent && count >= 32 && count <= 65536;
        if keep { ak_gpu_history_begin(history,camera,&lib.meshes); }
        else if len(&history.rows) != 0 { *history = zero<AkGpuHistory>(); }
        let grain: USize = ak_jobs_grain(&lib.workers,count,128);
        if count >= 1024 && ak_jobs_parallel(&lib.workers,count,grain) {
            ak_jobs_record(jobs,&lib.workers,count,grain);
            let rows: Buffer<AkGpuReady> = parallel_map(&lib.workers.pool[0],0,count,grain,ak_gpu_ground_job,
                &lib.ground.tiles,f,&lib.meshes,camera,&spans,&*history);
            for j in 0..count {
                if rows[j].mode != 0 { ak_gpu_append(collector,rows[j].binding,rows[j].object); }
            }
            if keep { history.rows = move rows; }
        } else {
            if keep && len(&history.rows) != count { resize(&mut history.rows,count); }
            for i in 0..len(&spans) {
                let b: AkGroundRange = spans[i];
                let mut end: USize = count;
                if i+1 < len(&spans) { end = spans[i+1].first; }
                for j in b.first..end {
                    let item: AkGpuReady = ak_gpu_ground_row(&lib.ground.tiles[b.row],f,&lib.meshes,camera,b,j,&*history);
                    if keep { history.rows[j] = item; }
                    if item.mode != 0 { ak_gpu_append(collector,item.binding,item.object); }
                }
            }
        }
    }

    fn ak_gpu_collect(collector: &mut AkGpuCollector, entity: &AkEntity, slot: USize,
        library: &AkMeshLibrary, camera: AkRasterCamera) -> Bool {
        let mut entry: AkMeshRotation = zero<AkMeshRotation>();
        if slot < len(&library.rotations) { entry = library.rotations[slot]; }
        let item: AkGpuReady = ak_gpu_prepare_rotation(entity,slot,&library.meshes,&library.materials,&library.bindings,&collector.geometry,camera,entry);
        return ak_gpu_commit(collector,entity,slot,library,camera,item);
    }

    fn ak_gpu_collector(library: &AkMeshLibrary) -> AkGpuCollector {
        let mut collector: AkGpuCollector = zero<AkGpuCollector>();
        resize(&mut collector.geometry,len(&library.meshes));
        for i in 0..len(&library.meshes) {
            let mesh: &AkMesh = &library.meshes[i];
            for j in 0..len(&mesh.ranges) {
                if ak_material_blends(library.materials[mesh.ranges[j].material].surface) {
                    collector.geometry[i].mixed = true;
                    break;
                }
            }
        }
        return move collector;
    }

    // OR the high bits across all lanes while copying. A single wide
    // index in any mesh, LOD or tail forces the entire packet to U32.
    fn ak_gpu_copy_indices(dst: &mut Buffer<U32>, at: USize, src: &Buffer<U32>, wide: &mut U32) -> Unit {
        let groups: USize = len(src)/16;
        let mut mask: Simd<U32,16> = simd_splat(U32(0));
        for i in 0..groups {
            let ids: Simd<U32,16> = simd_load(src,i*16);
            simd_store(dst,at+i*16,ids);
            mask = simd_or(mask,ids);
        }
        if simd_reduce_max(mask) > 65535 { *wide = 1; }
        for i in (groups*16)..len(src) {
            let id: U32 = (*src)[i];
            if id > 65535 { *wide = 1; }
            (*dst)[at+i] = id;
        }
    }

    fn ak_gpu_copy_mesh(vertices: &mut Buffer<AkVkVertex>, indices: &mut Buffer<U32>, mesh: &AkMesh,
        index_type: &mut U32) -> AkGpuRange {
        let first: USize = len(indices);
        let base: USize = len(vertices);
        if len(&mesh.vertices) > USize(2147483647)-base || len(&mesh.indices) > USize(4294967295)-first {
            return zero<AkGpuRange>();
        }
        resize(vertices,base+len(&mesh.vertices));
        for i in 0..len(&mesh.vertices) {
            let v: AkMeshVertex = mesh.vertices[i];
            vertices[base+i] = AkVkVertex(v.position,v.normal,v.u,v.v);
        }
        resize(indices,first+len(&mesh.indices));
        ak_gpu_copy_indices(indices,first,&mesh.indices,index_type);
        return AkGpuRange(cast<U32>(first),cast<U32>(len(&mesh.indices)),cast<I32>(base));
    }

    // The depth vertex shader indexes the contiguous seed list with
    // gl_InstanceIndex. Never reorder ties or cross a geometry/material boundary.
    fn ak_gpu_seed_end(seeds: &Buffer<AkGpuSeed>, first: USize) -> USize {
        if first >= len(seeds) { return len(seeds); }
        let seed: AkGpuSeed = seeds[first];
        let mut end: USize = first+1;
        while end < len(seeds) {
            let other: AkGpuSeed = seeds[end];
            if other.slot != seed.slot || other.range.first != seed.range.first ||
                other.range.count != seed.range.count || other.range.base != seed.range.base { break; }
            end = end+1;
        }
        return end;
    }

    // Prepass candidates affect cost only. Visibility comes from rasterized
    // triangles at the actual sample locations, including texture alpha tests.
    fn ak_gpu_seed(packet: &mut AkGpuPacket, item: AkGpuObject, offset: USize, camera: AkRasterCamera,
        range: AkGpuRange, material: USize) -> Unit {
        let p: AkVec3 = item.center;
        let r: F32 = item.radius;
        if p.z <= camera.near || p.z-r >= camera.far || r < p.z*camera.tangent_y*0.10 ||
            abs(p.x) > (p.z+r)*camera.tangent_x+r || abs(p.y) > (p.z+r)*camera.tangent_y+r { return; }
        let score: F32 = r/(p.z*sqrt(1.0+cast<F32>(range.count)/1536.0));
        let mut at: USize = len(&packet.seeds);
        let seed: AkGpuSeed = AkGpuSeed(range,material,score);
        if at < 64 {
            push(&mut packet.seeds,seed);
            if score < packet.seeds[packet.weakest].score { packet.weakest = at; }
        } else {
            at = packet.weakest;
            if packet.seeds[at].score >= score { return; }
            packet.seeds[at] = seed;
            for i in 0..64 {
                if packet.seeds[i].score < packet.seeds[packet.weakest].score { packet.weakest = i; }
            }
        }
        packet.words[6224+at] = cast<U32>(offset);
    }

    fn ak_gpu_weights(words: &mut Buffer<U32>, rig: &AkRig, sets: USize) -> USize {
        let start: USize = len(&*words);
        let stride: USize = sets*8;
        if start > 268435455 || len(&rig.weights) > (268435455-start)/stride { return 0; }
        resize(words,start+len(&rig.weights)*stride);
        for i in 0..len(&rig.weights) {
            for j in 0..sets {
                let mut vertex: AkSkinVertex = rig.weights[i];
                if j == 1 { vertex = rig.extra[i]; }
                let at: USize = start+i*stride+j*8;
                for k in 0..4 {
                    words[at+k] = vertex.joints[k];
                    words[at+k+4] = bits(vertex.weights[k]);
                }
            }
        }
        return start;
    }

    fn ak_gpu_shapes(words: &mut Buffer<U32>, rig: &AkRig) -> USize {
        let start: USize = len(&*words);
        let data_: &AkMorphData = &rig.morph;
        let base: USize = start+len(&rig.weights)*2;
        let end: USize = base+len(&data_.deltas)*7;
        if end > 268435455 { return 0; }
        resize(words,end);
        for i in 0..len(&data_.vertices) {
            let span: AkMorphVertex = data_.vertices[i];
            words[start+i*2] = cast<U32>(base+span.start*7);
            words[start+i*2+1] = cast<U32>(span.count);
        }
        for i in 0..len(&data_.deltas) {
            let d: AkMorphDelta = data_.deltas[i];
            let at: USize = base+i*7;
            words[at] = d.index;
            words[at+1] = bits(d.position.x); words[at+2] = bits(d.position.y); words[at+3] = bits(d.position.z);
            words[at+4] = bits(d.normal.x); words[at+5] = bits(d.normal.y); words[at+6] = bits(d.normal.z);
        }
        return start;
    }

    fn ak_gpu_palette(words: &mut Buffer<U32>, at: USize, geometry: AkGpuGeometry, pose: &AkPose) -> Bool {
        let row: USize = len(&*words);
        let weights: USize = row+5+len(&pose.joints)*16;
        if weights+len(&pose.weights) > 268435455 || geometry.skin == 0 { return false; }
        resize(words,weights+len(&pose.weights));
        words[row+4] = cast<U32>(geometry.morph);
        for j in 0..len(&pose.weights) { words[weights+j] = bits(pose.weights[j]); }
        words[at+15] = cast<U32>(row);
        words[row] = cast<U32>(geometry.skin);
        words[row+1] = cast<U32>(geometry.ranges[0].base);
        words[row+2] = cast<U32>(len(&pose.joints));
        words[row+3] = cast<U32>(geometry.sets);
        for i in 0..len(&pose.joints) {
            let m: AkMat4 = pose.joints[i];
            for k in 0..16 { words[row+5+i*16+k] = bits(m.values[k]); }
        }
        return true;
    }

    // Pack the same 64-byte ABI as ak_gpu_write_object. Word 15 is patched
    // by the owner for canopy and joint data after all worker lanes join.
    fn ak_gpu_object_words(o: AkGpuObject) -> Simd<U32,16> guarantees(ThreadSafe) {
        let row: Array<U32,16> = array<Array<U32,16>>(bits(o.rotation.x),bits(o.rotation.y),bits(o.rotation.z),bits(o.rotation.w),
            bits(o.position.x),bits(o.position.y),bits(o.position.z),bits(o.radius),
            bits(o.scale.x),bits(o.scale.y),bits(o.scale.z),o.key << 8,
            bits(o.center.x),bits(o.center.y),bits(o.center.z),0);
        return simd_load(&row,0);
    }

    fn ak_gpu_pack_row(i: USize, items: &Buffer<AkGpuObject>, order: &Buffer<USize>,
        first: USize, sorted: Bool) -> Simd<U32,16> guarantees(ThreadSafe) {
        let mut row: USize = first+i;
        if sorted { row = order[row]; }
        return ak_gpu_object_words(items[row]);
    }

    fn ak_gpu_pack_parallel(words: &mut Buffer<U32>, offsets: &mut Buffer<U32>, start: USize, n: USize,
        items: &Buffer<AkGpuObject>, order: &Buffer<USize>, first: USize, sorted: Bool,
        workers: &AkFrameWorkers, jobs: &mut AkJobStats) -> Bool {
        let grain: USize = ak_jobs_grain(workers,n,64);
        if n < 512 || !ak_jobs_parallel(workers,n,grain) { return false; }
        assert(start <= 4294967295 && n <= (USize(4294967295)-start)/16);
        if len(offsets) < n+1 { resize(offsets,n+1); }
        let step: Simd<U32,8> = simd_iota<Simd<U32,8>>() * simd_splat(16);
        for j in 0..((n+1)/8) {
            let at: USize = j*8;
            simd_store(offsets,at,step+simd_splat(U32(start+at*16)));
        }
        for j in ((n+1)/8*8)..(n+1) { offsets[j] = U32(start+j*16); }
        parallel_scatter_into(&workers.pool[0],&*offsets,n,grain,ak_gpu_pack_row,words,items,order,first,sorted);
        ak_jobs_record(jobs,workers,n,grain);
        return true;
    }

    fn ak_gpu_write_object(words: &mut Buffer<U32>, at: USize, o: AkGpuObject) -> Unit {
        words[at] = bits(o.rotation.x); words[at+1] = bits(o.rotation.y);
        words[at+2] = bits(o.rotation.z); words[at+3] = bits(o.rotation.w);
        words[at+4] = bits(o.position.x); words[at+5] = bits(o.position.y); words[at+6] = bits(o.position.z);
        words[at+7] = bits(o.radius);
        words[at+8] = bits(o.scale.x); words[at+9] = bits(o.scale.y); words[at+10] = bits(o.scale.z);
        words[at+11] = o.key << 8;
        words[at+12] = bits(o.center.x); words[at+13] = bits(o.center.y); words[at+14] = bits(o.center.z);
    }

    fn ak_vk_camera_projection(camera: AkRasterCamera) -> Array<F32,4> {
        let scale: F64 = 1.0-cast<F64>(camera.near)/cast<F64>(camera.far);
        let near: F64 = cast<F64>(camera.near);
        let mut a: F64 = 1.0/scale;
        let mut b: F64 = -near/scale;
        if camera.reversed_z {
            a = -near/cast<F64>(camera.far)/scale;
            b = near/scale;
        }
        return array<Array<F32,4>>(1.0/camera.tangent_x,1.0/camera.tangent_y,cast<F32>(a),cast<F32>(b));
    }

    fn ak_gpu_begin(packet: &mut AkGpuPacket, groups: USize, camera: AkRasterCamera) -> Unit {
        // Keep the packet layout stable. Visibility counters start at 3104.
        resize(&mut packet.words,6352+groups*16);
        ak_gpu_header(packet,groups,camera);
    }

    fn ak_gpu_header(packet: &mut AkGpuPacket, groups: USize, camera: AkRasterCamera) -> Unit {
        packet.groups = groups;
        packet.words[0] = cast<U32>(groups);
        packet.words[2] = 6224;
        packet.words[3] = 6352;
        packet.words[4] = bits(camera.tangent_x);
        packet.words[5] = bits(camera.tangent_y);
        packet.words[6] = bits(camera.near);
        packet.words[7] = bits(camera.far);
    }
}
