module ak.vk_probes
import ak.vk_akari
import ak.vk_compute
import ak.vk_probe_shader

native {
    unsafe fn ak_probe_pipeline(api: &AkVkApi, target: &mut AkVkRenderTarget, binding: OpaqueHandle) -> AkVkStatus {
        let code: Array<U32,14845> = ak_vk_probes_shader();
        return ak_vk_compute_program(api,target,binding,slice(&code,0,len(&code)));
    }

    record AkProbeCache repr(C) {
        rebuild: Bool; capacity: USize; occupied: AkAabb;
        center: AkWorldPosition; pitch: F32; frame: USize; cursor: USize;
        geometry: U64; lighting: U64; authored: U64; motion: U64; seconds: F64; seen: F64; stats: AkPerfProbes; surfaces: AkVoxelCache;
    }

    record AkVkProbes repr(C) {
        field: Resource<AkVkMemory,ak_vk_memory_destroy>;
        kernel: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        bytes: U64; cache: AkProbeCache;
    }
    record AkProbePlan repr(C) {
        field: USize; ids: Array<USize,4>; groups: Array<USize,4>;
    }

    fn ak_probe_plan(graph: &mut AkVkGraph, state: &AkVkProbes, lights: USize) -> AkProbePlan {
        let mut plan: AkProbePlan = zero<AkProbePlan>();
        let c: &AkProbeCache = &state.cache;
        if c.stats.count == 0 { return plan; }
        let mut initial: AkVkAccess = zero<AkVkAccess>();
        if c.frame > 1 { initial = AkVkAccess(0x880,0x60,0,true,true); }
        plan.field = ak_vk_graph_buffer(graph,resource_get(&state.field).buffer_,initial);
        if c.rebuild { plan.groups[0] = 8000; }
        if c.stats.relight { plan.groups[1] = (c.stats.voxels+63)/64; }
        plan.groups[2] = c.stats.updates;
        plan.groups[3] = c.stats.updates;
        for i in 0..4 {
            if plan.groups[i] == 0 { continue; }
            plan.ids[i] = ak_vk_graph_pass(graph)+1;
            ak_vk_graph_use(graph,lights,AkVkAccess(0x800,0x20,0,false,true));
            ak_vk_graph_use(graph,plan.field,AkVkAccess(0x800,0x60,0,true,i != 0 || c.stats.history != 0));
        }
        return plan;
    }

    fn ak_probe_pitch(p: AkGpuPolicy) -> F32 {
        if p.probe_spacing == 1 || p.probe_spacing == 4 || p.probe_spacing == 8 { return cast<F32>(p.probe_spacing); }
        return 2.0;
    }

    fn ak_probe_center(eye: AkWorldPosition, pitch: F32) -> AkWorldPosition {
        let step: F64 = cast<F64>(pitch);
        return ak_world_normalize(AkWorldPosition(eye.cell,floor(eye.x/step+0.5)*step,
            floor(eye.y/step+0.5)*step,floor(eye.z/step+0.5)*step),1024.0);
    }

    // Hash only participating surfaces. Camera rotations, jitter, light edits
    // and screen-space LOD must not cause another geometry upload.
    fn ak_probe_geometry(world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary, items: &Buffer<AkVoxelItem>, motion: &mut U64) -> U64 {
        let mut hash: U64 = ak_sun_mix(lib.generation,lib.geometry_epoch);
        for row in 0..len(items) {
            let e: &AkEntity = &world.entities[items[row].slot];
            let item: AkRasterInstance = items[row].instance;
            let mesh: &AkMesh = &lib.meshes[item.binding.mesh];
            let placement: U64 = ak_sun_stamp(ak_ecs_position(e),e.transform.value,camera.position.cell,item.binding);
            // Entering/leaving the grid is also motion. Keep a short-lived tracer
            // out of the static signature, including its mesh counts.
            if ak_ecs_has_behaviour(e) {
                *motion = ak_sun_mix(ak_sun_mix(*motion,cast<U64>(items[row].slot)),placement);
                if len(&mesh.rig.weights) != 0 { *motion = ak_sun_mix(*motion,bits(lib.canvas_time)); }
                continue;
            }
            if e.script.kind != 0 {
                hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(item.binding.mesh)),cast<U64>(item.binding.material));
                *motion = ak_sun_mix(*motion,placement);
            } else { hash = ak_sun_mix(hash,placement); }
            hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(len(&mesh.indices))),cast<U64>(len(&mesh.vertices)));
            if len(&mesh.rig.weights) != 0 {
                *motion = ak_sun_mix(*motion,bits(lib.canvas_time));
                hash = ak_sun_mix(hash,cast<U64>(e.playback.clip));
                hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(bits(e.playback.rate))),cast<U64>(bits(e.playback.start)));
            }
        }
        for i in 0..len(&lib.materials) {
            let m: AkMeshMaterial = lib.materials[i];
            hash = ak_sun_vec(ak_sun_vec(hash,m.diffuse),m.surface.emission);
            hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(bits(m.surface.metallic))),cast<U64>(bits(m.surface.opacity)));
            hash = ak_sun_mix(hash,cast<U64>(m.texture.index));
            hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(bits(m.texture.offset_u))),cast<U64>(bits(m.texture.offset_v)));
            hash = ak_sun_mix(ak_sun_mix(hash,cast<U64>(bits(m.texture.scale_u))),cast<U64>(bits(m.texture.scale_v)));
            if m.texture.clamp_ { hash = ak_sun_mix(hash,3); }
            if ak_material_blends(m.surface) || m.surface.particle { hash = ak_sun_mix(hash,7); }
        }
        return hash;
    }

    fn ak_probe_build(words: &mut Buffer<U32>, items: &Buffer<AkVoxelItem>, lib: &AkMeshLibrary,
        box_: AkFrustum, pitch: F32, bounds: &mut AkAabb, cache: &mut AkVoxelCache, world: &AkWorld) -> USize {
        let mut g: AkAkariVolume = zero<AkAkariVolume>();
        g.size = 80;
        g.cell = pitch*0.125;
        g.start = ak_akari_grey(-5.0*pitch);
        g.index = buffer<U32>(512000);
        g.geometry = ak_voxel_pop(cache);
        ak_voxel_incremental(&mut g,items,lib,box_,world);
        *cache = move g.geometry;
        let start: USize = len(&*words);
        words[6345] = cast<U32>(start);
        // DLM resize grows to the exact requested length. Leave room for all
        // 256 update tags and the film header so the first push does not
        // allocate and copy the entire occupancy grid on each probe scroll.
        let end: USize = start+512000+12*len(&g.voxels);
        resize(words,end+320);
        resize(words,end);
        // The newly extended words are zeroed. Scatter only occupied cells
        // in the original order, without copying all 512000 indices.
        *bounds = AkAabb(ak_akari_grey(80.0),zero<AkVec3>());
        for i in 0..len(&g.voxels) {
            let v: AkAkariVoxel = g.voxels[i];
            bounds.minimum = ak_geo_min(bounds.minimum,v.point);
            bounds.maximum = ak_geo_max(bounds.maximum,v.point);
            let at: USize = start+512000+12*i;
            words[start+ak_akari_index(v.point,g.size)] = cast<U32>(i+1);
            words[at] = bits(v.point.x); words[at+1] = bits(v.point.y); words[at+2] = bits(v.point.z);
            words[at+3] = ak_vk_akari_oct(v.normal);
            words[at+4] = bits(v.rho.x); words[at+5] = bits(v.rho.y); words[at+6] = bits(v.rho.z);
            words[at+8] = bits(v.direct.x); words[at+9] = bits(v.direct.y); words[at+10] = bits(v.direct.z);
        }
        return len(&g.voxels);
    }

    // A donor can be behind the eye, so the view's clustered lists cannot
    // be used for injection. Keep every light intersecting the probe volume.
    fn ak_probe_lights(words: &mut Buffer<U32>, world: &AkWorld, center: AkWorldPosition, lib: &AkMeshLibrary, pitch: F32, authored: &mut U64) -> U64 {
        let sources: Buffer<AkRasterLight> = ak_raster_sun(world,center,lib);
        let mut hash: U64 = 1;
        let w: AkWeather = world.weather;
        if w.enabled {
            *authored = ak_sun_vec(U64(1),AkVec3(w.hour,w.cycle,w.haze));
            *authored = ak_sun_mix(*authored,cast<U64>(bits(w.clouds)));
        }
        words[6347] = cast<U32>(len(&*words));
        for i in 0..len(&sources) {
            let light: AkRasterLight = sources[i];
            let l: AkEntityLight = light.data_;
            let mut p: AkVec3 = zero<AkVec3>();
            if l.kind != 0 {
                p = light.position;
                let extent: F32 = pitch*5.0;
                let d: AkVec3 = ak_geo_max(zero<AkVec3>(),AkVec3(abs(p.x)-extent,abs(p.y)-extent,abs(p.z)-extent));
                if !ak_geo_vec_finite(p) || l.range <= 0.0 || ak_geo_length_squared(d) >= l.range*l.range { continue; }
            }
            if l.intensity <= 0.0 { continue; }
            let outer: F32 = ak_math_clamp(l.outer,0.0,179.0);
            let inner: F32 = ak_math_clamp(l.inner,0.0,outer);
            // Position for shading is relative to the snapped grid. The
            // cache key must remain stable when only the camera scrolls.
            if l.kind != 0 {
                hash = ak_sun_vec(hash,ak_world_cell_delta(center.cell,light.origin.cell,1024.0));
                hash = ak_sun_mix(ak_sun_mix(ak_sun_mix(hash,bits(light.origin.x)),bits(light.origin.y)),bits(light.origin.z));
            }
            if !light.solar {
                let mut stable: U64 = ak_sun_mix(*authored,cast<U64>(l.kind));
                if !light.moving {
                    if l.kind != 0 {
                        stable = ak_sun_vec(stable,ak_world_cell_delta(center.cell,light.origin.cell,1024.0));
                        stable = ak_sun_mix(ak_sun_mix(ak_sun_mix(stable,bits(light.origin.x)),bits(light.origin.y)),bits(light.origin.z));
                    }
                    stable = ak_sun_vec(stable,light.forward);
                }
                stable = ak_sun_vec(ak_sun_vec(stable,l.color),AkVec3(l.range,inner,outer));
                *authored = ak_sun_mix(stable,cast<U64>(bits(l.intensity)));
            }
            ak_vk_akari_append(words,p,bits(l.range));
            ak_vk_akari_append(words,light.forward,bits(cast<F32>(l.kind)));
            ak_vk_akari_append(words,l.color,bits(l.intensity));
            ak_vk_akari_append(words,AkVec3(cos(inner*0.017453293),cos(outer*0.017453293),0.0),0);
            words[6348] = words[6348]+1;
        }
        let first: USize = cast<USize>(words[6347]);
        for i in first..len(&*words) {
            if (i-first)%16 >= 3 { hash = ak_sun_mix(hash,cast<U64>(words[i])); }
        }
        for i in 6300..6310 { hash = ak_sun_mix(hash,cast<U64>(words[i])); }
        return hash;
    }

    // The volume uses 10^3 light lists, one per 8^3 voxel brick. Two
    // passes preserve scene order, including for directional lights.
    fn ak_probe_brick(x: F32) -> USize {
        return cast<USize>(ak_math_clamp(floor(5.0+x),0.0,9.0));
    }

    fn ak_probe_bins(words: &mut Buffer<U32>, pitch: F32) -> Unit {
        let n: USize = cast<USize>(words[6348]);
        if n < 32 { return; }
        let base: USize = cast<USize>(words[6347]);
        let table: USize = len(&*words);
        let mut counts: Array<USize,1000> = zero<Array<USize,1000>>();
        for pass_ in 0..2 {
            let mut size: USize = 0;
            for i in 0..n {
                let at: USize = base+i*16;
                let mut low: Array<USize,3> = zero<Array<USize,3>>();
                let mut high: Array<USize,3> = array<Array<USize,3>>(10,10,10);
                if words[at+7] != 0 {
                    let r: F32 = from_bits<F32>(words[at+3])/pitch+0.0001;
                    for k in 0..3 {
                        let p: F32 = from_bits<F32>(words[at+k])/pitch;
                        low[k] = ak_probe_brick(p-r);
                        high[k] = ak_probe_brick(p+r)+1;
                    }
                }
                size = size+(high[2]-low[2])*(high[1]-low[1])*(high[0]-low[0]);
                // A dense list costs more than direct traversal. In that
                // case retain the entire input, without truncating lights.
                if size > 1048576 || size > 750*n { return; }
                for z in low[2]..high[2] {
                    for y in low[1]..high[1] {
                        for x in low[0]..high[0] {
                            let cell: USize = x+10*y+100*z;
                            if pass_ == 1 { words[counts[cell]] = cast<U32>(i); }
                            counts[cell] = counts[cell]+1;
                        }
                    }
                }
            }
            if pass_ == 0 {
                resize(words,table+1001+size);
                words[6351] = cast<U32>(table);
                let mut cursor: USize = table+1001;
                for i in 0..1000 {
                    let count: USize = counts[i];
                    words[table+i] = cast<U32>(cursor);
                    counts[i] = cursor;
                    cursor = cursor+count;
                }
                words[table+1000] = cast<U32>(cursor);
            }
        }
    }

    fn ak_probe_near_edit(i: USize, bounds: AkAabb) -> Bool {
        if !ak_geo_valid_aabb(bounds) { return false; }
        let p: AkVec3 = AkVec3(12.0+cast<F32>(i%8)*8.0,28.0+cast<F32>((i/8)%4)*8.0,12.0+cast<F32>(i/32)*8.0);
        let delta: AkVec3 = ak_geo_max(zero<AkVec3>(),ak_geo_max(ak_geo_subtract(bounds.minimum,p),ak_geo_subtract(p,bounds.maximum)));
        return ak_geo_length_squared(delta) <= 256.0;
    }

    fn ak_probe_resident(i: USize, delta: AkVec3) -> Bool {
        let x: F32 = cast<F32>(i%8)+delta.x;
        let y: F32 = cast<F32>((i/8)%4)+delta.y;
        let z: F32 = cast<F32>(i/32)+delta.z;
        return x >= 0.0 && y >= 0.0 && z >= 0.0 && x < 8.0 && y < 4.0 && z < 8.0;
    }

    fn ak_probe_pack(words: &mut Buffer<U32>, cache: &mut AkProbeCache, world: &AkWorld, eye: AkRasterCamera,
        lib: &AkMeshLibrary, quality: USize) -> Unit {
        let mut prep: AkPerfPrep = zero<AkPerfPrep>();
        ak_probe_pack_timed(words,cache,world,eye,lib,quality,&mut prep,0);
    }

    fn ak_probe_pack_timed(words: &mut Buffer<U32>, cache: &mut AkProbeCache, world: &AkWorld, eye: AkRasterCamera,
        lib: &AkMeshLibrary, quality: USize, prep: &mut AkPerfPrep, begin: U64) -> U64 {
        let policy: AkGpuPolicy = lib.policy;
        if eye.canvas || policy.probes == 0 {
            *cache = zero<AkProbeCache>();
            return ak_prep_end(prep,3,begin);
        }
        let pitch: F32 = ak_probe_pitch(policy);
        let center: AkWorldPosition = ak_probe_center(eye.position,pitch);
        let relative: AkVec3 = ak_world_relative(center,eye.position,1024.0);
        let shift: AkVec3 = ak_geo_scale(ak_world_relative(center,cache.center,1024.0),1.0/pitch);
        let cell: AkVec3 = ak_geo_scale(ak_world_local_float(center),1.0/pitch);
        let mut camera: AkRasterCamera = eye;
        camera.position = center;
        camera.view = ak_geo_quat_identity();
        let box_: AkFrustum = ak_vis_orthographic(ak_akari_grey(-5.0*pitch),ak_akari_grey(5.0*pitch));
        let items: Buffer<AkVoxelItem> = ak_voxel_items(world,camera,lib,box_);
        let mut motion: U64 = 1;
        let mut authored: U64 = 0;
        let geometry: U64 = ak_probe_geometry(world,camera,lib,&items,&mut motion);
        let start: USize = len(&*words);
        let lighting: U64 = ak_probe_lights(words,world,center,lib,pitch,&mut authored);
        let cold: Bool = cache.frame == 0 || cache.pitch != pitch || cache.stats.mode != policy.probes ||
            cache.stats.filtered == policy.raw_probes;
        let scroll: Bool = ak_geo_length_squared(shift) > 0.0;
        // Refresh moving surfaces at 12 Hz. Edits, rewinds, scrolling and
        // newly exposed cells still take effect on the first affected frame.
        let elapsed: F64 = lib.canvas_time-cache.seconds;
        let pose: Bool = cache.motion != motion && (lib.canvas_time <= cache.seen || elapsed >= 1.0/12.0);
        cache.seen = lib.canvas_time;
        let rebuild: Bool = cold || scroll || cache.geometry != geometry || pose;
        let mut changed: Bool = cache.authored != authored || cache.geometry != geometry || pose;
        let mut stats: AkPerfProbes = zero<AkPerfProbes>();
        stats.mode = policy.probes;
        stats.count = 256;
        stats.filtered = !policy.raw_probes;
        stats.voxels = cache.stats.voxels;
        stats.lights = cast<USize>(words[6348]);
        stats.relight = rebuild || changed || cache.lighting != lighting;
        if stats.relight { ak_probe_bins(words,pitch); }
        else {
            // The stored surfaces already contain shadowed radiance.
            resize(words,start);
            words[6347] = 0; words[6348] = 0;
        }
        prep.probe_build = rebuild; prep.scroll = scroll;
        let mut mark: U64 = ak_prep_end(prep,3,begin);
        if rebuild {
            if cold || scroll { cache.surfaces = zero<AkVoxelCache>(); }
            let mut bounds: AkAabb = zero<AkAabb>();
            stats.voxels = ak_probe_build(words,&items,lib,box_,pitch,&mut bounds,&mut cache.surfaces,world);
            cache.occupied = bounds; cache.motion = motion; cache.seconds = lib.canvas_time;
            mark = ak_prep_end(prep,4,mark);
        }
        cache.rebuild = rebuild;
        if cache.capacity < 4096 { cache.capacity = 4096; }
        let partial: Bool = rebuild && !cold && !scroll && stats.voxels <= cache.capacity &&
            cache.authored == authored && cache.surfaces.hits != 0 && stats.voxels != 0;
        while stats.voxels > cache.capacity {
            cache.capacity = cache.capacity*2;
            changed = true;
        }
        // std430 capture atlas, ray scratch, 80^3 occupancy, then four
        // vec4 records per occupied voxel. Grow only at a fenced boundary.
        stats.bytes = 3366912+cast<U64>(cache.capacity)*64;
        words[6338] = policy.probes;
        if stats.filtered { words[6338] = words[6338] | U32(4); }
        words[6339] = bits(pitch);
        words[6340] = bits(relative.x); words[6341] = bits(relative.y); words[6342] = bits(relative.z);
        // 1024 m world cells contain an integer number of toroidal grids.
        words[6343] = (cast<U32>(cell.x+1024.0) & 7) | ((cast<U32>(cell.y+1024.0) & 3) << 3) |
            ((cast<U32>(cell.z+1024.0) & 7) << 5);
        if cold { cache.frame = 0; cache.cursor = 0; }
        words[6344] = cast<U32>(cache.frame%65536);
        words[6346] = cast<U32>(stats.voxels);
        // A one-voxel guard includes the entire cell of each refined surfel.
        ak_vk_akari_append(words,cache.occupied.minimum,0);
        ak_vk_akari_append(words,cache.occupied.maximum,0);
        words[6349] = cast<U32>(len(&*words));
        if !stats.relight { words[6350] = 1; }
        let mut budget: USize = policy.probe_budget;
        if budget == 0 || budget > 256 { budget = 64; }
        if quality >= 2 && budget > 32 { budget = 32; }
        if quality >= 4 && budget > 16 { budget = 16; }
        // A coprime stride distributes updates across the volume. Always
        // populate exposed planes and update all donors on lighting edits.
        for k in 0..256 {
            let i: USize = ((k+cache.cursor)*73)%256;
            let valid: Bool = !cold && ak_probe_resident(i,shift);
            // Refresh the old and new neighborhoods immediately. The coprime
            // sweep still visits every distant donor after a local edit.
            let dirty: Bool = changed && (!partial || ak_probe_near_edit(i,cache.surfaces.dirty));
            if valid && !dirty && k >= budget { continue; }
            let mut tag: U32 = cast<U32>(i);
            if valid && !dirty && stats.filtered {
                tag = tag | U32(256);
                stats.history = stats.history+1;
            }
            push(words,tag);
            stats.updates = stats.updates+1;
        }
        cache.cursor = (cache.cursor+budget)%256;
        cache.frame = cache.frame+1;
        cache.center = center; cache.pitch = pitch;
        cache.geometry = geometry; cache.lighting = lighting; cache.authored = authored;
        stats.uploaded = cast<U64>(len(&*words)-start)*4;
        cache.stats = stats;
        return ak_prep_end(prep,5,mark);
    }
}
