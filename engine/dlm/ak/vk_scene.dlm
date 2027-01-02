module ak.vk_scene
import ak.raster
import ak.vk_pipeline
import ak.vk_clusters
import ak.vk_lights
import ak.vk_impostor

native {
    record AkVkLight repr(C) {
        position_range: Array<F32,4>; direction_kind: Array<F32,4>; color_strength: Array<F32,4>; cones: Array<F32,4>;
    }
    record AkVkDraw repr(C) { first: U32; count: U32; base: I32; material: AkMeshMaterial; gpu: AkGpuCall; slot: USize; }
    record AkSunCaster repr(C) {
        pose: AkCasterPose; center: AkVec3; x: F32; y: F32; radius: F32; rx: F32; ry: F32; stamp: U64; animated: Bool; visible: Bool;
        object: USize; first: USize; count: USize;
    }
    record AkShadowLods repr(C) {
        ranges: Array<AkGpuRange,5>; errors: Array<F32,5>;
    }
    record AkTerrainShadow repr(C) { draw: AkVkDraw; levels: AkShadowLods; begin: USize; end: USize; }
    record AkTerrainShadowBlock repr(C) { first: U32; count: U32; x: F32; y: F32; rx: F32; ry: F32; stamp: U64; }
    record AkHorizonDraw repr(C) { draw: AkVkDraw; object: USize; instances: USize; }
    record AkSunFrame repr(C) {
        ridge: Buffer<AkHorizonDraw>; ridge_key: U64; landscape: Bool; ray: Bool;
        distant: Buffer<U32>;
        terrain: Buffer<AkTerrainShadow>; blocks: Buffer<AkTerrainShadowBlock>;
        x: AkVec3; y: AkVec3; eye_x: F32; eye_y: F32; basis: U64;
        casters: Buffer<AkSunCaster>; levels: Buffer<AkShadowLods>;
    }
    // Describes the combined device-local buffer owned by one fenced frame.
    // Retain rigid view transforms separately from the device geometry layout.
    record AkPlantAtlas repr(C) { key: U64; built_mesh: Bool; blocks: Buffer<U32>; attributes: Buffer<U32>; }
    // CPU storage belongs to one frame slot. Only the plant prefix survives
    // reuse. All camera, weather, simulation and GPU scratch data is rebuilt.
    record AkPlantPage repr(C) { mesh: USize; key: U64; start: USize; end: USize; }
    record AkHostPacket repr(C) {
        words: Buffer<U32>; plants: Buffer<AkPlantPage>; header: USize; end: USize;
        grass: Bool; rigid: Bool; reserve: USize;
    }
    record AkVkCutRange repr(C) { revision: U64; owner: USize; range_: AkGpuRange; }
    record AkVkCutDraw repr(C) { index: USize; draw: USize; object: AkGpuObject; }
    record AkVkMeshCache repr(C) {
        cut_session: U32; cuts: Buffer<AkVkCutRange>;
        host: AkHostPacket;
        height: USize; quality: USize; plants: Buffer<AkPlantAtlas>;
        ray_shadows: Bool; mesh_grass: Bool;
        ground_history: AkGpuHistory;
        history: AkGpuHistory; grass: Buffer<AkGrassOrder>; pack_offsets: Buffer<U32>; pack_trial: AkGpuPackTrial;
        ready: Bool; generation: U64; epoch: U64; pine: Bool; particles: Bool; rubble: Bool; atlas: Buffer<U32>; pine_key: U64;
        slots: Buffer<USize>; ranges: Buffer<AkGpuGeometry>;
        vertices: USize; indices: USize; index_type: U32;
        direct_vertices: USize; direct_indices: USize;
        terrain_epoch: U64; next_terrain: U64; terrain_end_v: USize; terrain_end_i: USize;
    }
    // Packet indices are in U32s. Only host-authored, GPU-read-only ranges
    // may persist. Kind 5 is a write-only destination regenerated on device.
    record AkVkSpan repr(C) { at: USize; count: USize; mesh: USize; kind: U32; key: U64; }
    record AkVkPacketCache repr(C) {
        valid: Bool; lights: USize; spans: Buffer<AkVkSpan>; objects: Buffer<U32>;
        holes: Buffer<AkVkSpan>; copies: Buffer<VkBufferCopy>; saved: U64; instances: U64; descriptors: U64;
    }
    record AkVkScene repr(C) {
        cut_draws: Buffer<AkVkCutDraw>; cut_reused: USize;
        host_reused: USize; spans: Buffer<AkVkSpan>;
        keep_meshes: Bool; resident_vertices: USize; resident_indices: USize;
        ribbon_vertices: Buffer<AkVkVertex>; ribbon_indices: Buffer<U32>;
        direct_ids: Buffer<U32>;
        ray_objects: AkGpuCollector; gi_lighting: U64; gi_sun: AkVec3; gi_energy: AkVec3;
        sun: AkSunFrame; lamps: AkLightFrame;
        jobs: AkJobStats;
        gpu: AkGpuPacket; fx_offset: USize; fx_jobs: USize; fx_particles: USize;
        grain_offset: USize; grain_jobs: USize; grain_mask: U64; particle_quad: Bool;
        rubble: Bool; rubble_at: USize; rubble_count: USize; rubble_hulls: USize; rubble_history: USize;
        rubble_session: U32; rubble_revision: U32; rubble_moving: Bool;
        vertices: Buffer<AkVkVertex>; indices: Buffer<U32>; draws: Buffer<AkVkDraw>; lights: Buffer<AkVkLight>; index_type: U32; status: AkVkStatus;
    }
    record AkVkUpload repr(C) {
        ribbon_start: U64; ribbon_indices: U64;
        index_offset: U64; index_type: U32; geometry: U64; offsets: Buffer<U64>; lights_offset: U64; lights_bytes: U64; size: U64; max_texture: U32;
        staged_indices: U64;
    }

    fn ak_vk_append_geometry(scene: &mut AkVkScene, mesh: &AkMesh, instance: AkRasterInstance, camera: AkRasterCamera,
        library: &AkMeshLibrary, lights: &Buffer<AkRasterLight>, deferred: Bool) -> Bool {
        let white: AkVec3 = AkVec3(1.0,1.0,1.0);
        let base: USize = len(&scene.vertices);
        let start: USize = len(&scene.indices);
        let vertices: USize = len(&mesh.vertices);
        let indices: USize = len(&mesh.indices);
        if indices == 0 { return true; }
        if vertices > USize(2147483647)-base || indices > USize(4294967295)-start {
            scene.status = AkVkStatus(-1003,"Vulkan vertex and index limits");
            return false;
        }
        let material: USize = instance.binding.material;
        let ranges: Bool = material == 0 && len(&mesh.ranges) != 0;
        let mut shading: AkRasterObject = instance.object;
        if ranges { shading.color = white; }
        else if material != 0 { shading.color = library.materials[material].diffuse; }
        resize(&mut scene.vertices,base+vertices);
        for i in 0..vertices {
            let vertex: AkMeshVertex = ak_plant_wind(mesh.vertices[i],library.materials[material].effect,shading.scale.y,library.canvas_time);
            if deferred {
                let position: AkVec3 = ak_geo_rotate(camera.view,ak_raster_position(vertex,shading));
                let normal: AkVec3 = ak_geo_rotate(camera.view,ak_raster_normal(vertex,shading));
                scene.vertices[base+i] = AkVkVertex(position,normal,vertex.u,vertex.v);
            } else {
                let v: AkRasterVertex = ak_raster_vertex(vertex,shading,camera,lights);
                scene.vertices[base+i] = AkVkVertex(v.p,v.light,vertex.u,vertex.v);
            }
        }
        resize(&mut scene.indices,start+indices);
        ak_gpu_copy_indices(&mut scene.indices,start,&mesh.indices,&mut scene.index_type);
        let vertex_offset: I32 = cast<I32>(base);
        if ranges {
            for i in 0..len(&mesh.ranges) {
                let range: AkMeshRange = mesh.ranges[i];
                let call: AkVkDraw = AkVkDraw(cast<U32>(start+range.first),cast<U32>(range.count),vertex_offset,
                    library.materials[range.material],zero<AkGpuCall>(),range.material);
                push(&mut scene.draws,call);
            }
        } else {
            let mut surface: AkMeshMaterial = library.materials[material];
            if instance.binding.mesh < len(&library.meshes) && len(&library.meshes[instance.binding.mesh].patches) != 0 { surface.terrain = true; }
            if !deferred { surface.diffuse = white; }
            push(&mut scene.draws,AkVkDraw(cast<U32>(start),cast<U32>(indices),vertex_offset,surface,zero<AkGpuCall>(),material));
        }
        return true;
    }

    fn ak_vk_canvas_vertex(quad: AkSpriteQuad, camera: AkRasterCamera, u: F32, v: F32) -> AkVkVertex {
        let x: F32 = (quad.x+quad.ux*u+quad.vx*v)/camera.tangent_x;
        let y: F32 = -(quad.y+quad.uy*u+quad.vy*v)/camera.tangent_y;
        let mut opacity: F32 = quad.opacity;
        if quad.additive { opacity = -opacity; }
        if quad.radial { return AkVkVertex(AkVec3(x,y,opacity),quad.tint,u-2.0,v); }
        return AkVkVertex(AkVec3(x,y,opacity),quad.tint,cast<F32>(quad.u0)+u*cast<F32>(quad.width),
            cast<F32>(quad.v0)+v*cast<F32>(quad.height));
    }

    fn ak_vk_quad_job(i: USize, items: &Buffer<AkSpriteQuad>, camera: AkRasterCamera) -> AkVkVertex guarantees(ThreadSafe) {
        let corner: USize = i%4;
        let mut u: F32 = 0.0; let mut v: F32 = 0.0;
        if corner == 1 || corner == 2 { u = 1.0; }
        if corner > 1 { v = 1.0; }
        return ak_vk_canvas_vertex(items[i/4],camera,u,v);
    }

    fn ak_vk_canvas_scene(world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkScene {
        let mut scene: AkVkScene = zero<AkVkScene>();
        let items: Buffer<AkSpriteQuad> = ak_canvas_quads(world,library,camera.position,camera.tangent_x,camera.tangent_y);
        if len(&items) > 536870911 {
            scene.status = AkVkStatus(-1003,"Vulkan sprite count");
            return move scene;
        }
        let grain: USize = ak_jobs_grain(&library.workers,len(&items)*4,512);
        let parallel: Bool = len(&items) >= 1024 && ak_jobs_parallel(&library.workers,len(&items)*4,grain);
        if parallel {
            scene.vertices = parallel_map(&library.workers.pool[0],0,len(&items)*4,grain,ak_vk_quad_job,&items,camera);
            ak_jobs_record(&mut scene.jobs,&library.workers,len(&items)*4,grain);
        } else { resize(&mut scene.vertices,len(&items)*4); }
        resize(&mut scene.indices,len(&items)*6);
        let mut first: USize = 0;
        for i in 0..len(&items) {
            let item: AkSpriteQuad = items[i];
            if i == 0 || item.texture != items[first].texture || i-first == 16384 {
                first = i;
                let material: USize = library.sprite_slots[item.texture];
                push(&mut scene.draws,AkVkDraw(cast<U32>(i*6),0,cast<I32>(i*4),library.materials[material],zero<AkGpuCall>(),material));
            }
            let at: USize = len(&scene.draws)-1;
            scene.draws[at].count = scene.draws[at].count+6;
            if !parallel {
                scene.vertices[i*4] = ak_vk_canvas_vertex(item,camera,0.0,0.0);
                scene.vertices[i*4+1] = ak_vk_canvas_vertex(item,camera,1.0,0.0);
                scene.vertices[i*4+2] = ak_vk_canvas_vertex(item,camera,1.0,1.0);
                scene.vertices[i*4+3] = ak_vk_canvas_vertex(item,camera,0.0,1.0);
            }
            let base: U32 = cast<U32>((i-first)*4);
            scene.indices[i*6] = base;
            scene.indices[i*6+1] = base+1;
            scene.indices[i*6+2] = base+2;
            scene.indices[i*6+3] = base;
            scene.indices[i*6+4] = base+2;
            scene.indices[i*6+5] = base+3;
        }
        scene.status = ak_vk_ok();
        return move scene;
    }

    fn ak_vk_shadow_row(packet: &mut AkGpuPacket, start: USize, axis: AkVec3, shift: F32) -> Unit {
        packet.words[start] = bits(axis.x);
        packet.words[start+1] = bits(axis.y);
        packet.words[start+2] = bits(axis.z);
        packet.words[start+3] = bits(shift);
    }

    fn ak_sun_extent(radius: F32) -> F32 {
        if radius <= 0.0 { return 4352.0; }
        // Include off-screen casters along the light axis and a filter guard.
        return ak_geo_max_scalar(152.0,radius*1.025);
    }

    fn ak_vk_sun(library: &AkMeshLibrary, ray_shadows: Bool, scene: &mut AkVkScene, collector: &AkGpuCollector, camera: AkRasterCamera, lights: &Buffer<AkRasterLight>) -> Unit {
        if collector.groups == 0 { return; }
        let mut strongest: F32 = 0.0;
        let mut sun: USize = 0;
        for i in 0..len(&scene.lights) {
            let light: AkVkLight = scene.lights[i];
            if light.direction_kind[3] != 0.0 { continue; }
            let rgb: Array<F32,4> = light.color_strength;
            let energy: F32 = rgb[3]*(0.2126*rgb[0]+0.7152*rgb[1]+0.0722*rgb[2]);
            if energy > strongest { strongest = energy; sun = i; }
        }
        if strongest == 0.0 { return; }
        // Keep the near virtual pages unchanged. Distant terrain uses complete
        // landscape draws, including ridges outside the camera frustum.
        scene.sun.ray = ray_shadows;
        if ray_shadows { scene.gpu.shadow = cast<U32>(sun+1); }
        scene.sun.ridge_key = ak_sun_mix(library.generation,library.geometry_epoch);
        let world: AkVec3 = ak_geo_normalize(lights[scene.lamps.sources[sun]].forward,AkVec3(0.0,-1.0,0.0));
        let q: AkQuat = camera.view;
        let forward: AkVec3 = ak_geo_rotate(q,world);
        let mut up: AkVec3 = AkVec3(0.0,1.0,0.0);
        if abs(world.y) > 0.97 { up = AkVec3(0.0,0.0,1.0); }
        let right: AkVec3 = ak_geo_normalize(ak_geo_cross(up,world),AkVec3(1.0,0.0,0.0));
        let vertical: AkVec3 = ak_geo_cross(world,right);
        let x: AkVec3 = ak_geo_rotate(q,right);
        let y: AkVec3 = ak_geo_rotate(q,vertical);
        let mut low: F32 = 1.0e30;
        let mut high: F32 = -1.0e30;
        let radius: F32 = library.policy.shadow_range;
        let extent: F32 = ak_sun_extent(radius);
        for i in 0..len(&collector.buckets) {
            let bucket: &AkGpuBucket = &collector.buckets[i];
            let mesh: &AkMesh = &library.meshes[bucket.binding.mesh];
            let terrain: Bool = len(&mesh.patches) != 0;
            let rigid: Bool = radius > 84.0 && len(&mesh.rig.weights) == 0 && mesh.canopy.key == 0 &&
                library.materials[bucket.binding.material].effect == 0;
            if ray_shadows && !terrain && !rigid { continue; }
            for j in 0..len(&bucket.objects) {
                let item: AkGpuObject = bucket.objects[j];
                let offset: F32 = ak_geo_max_scalar(abs(ak_geo_dot(x,item.center)),abs(ak_geo_dot(y,item.center)));
                if terrain {
                    if offset > extent+item.radius { continue; }
                    if (radius == 0.0 || radius > 84.0 || ray_shadows) && offset+item.radius > 84.0 { scene.sun.landscape = true; }
                } else if rigid {
                    if offset > extent+item.radius { continue; }
                } else if offset > 152.0+item.radius { continue; }
                let z: F32 = ak_geo_dot(forward,item.center);
                low = ak_geo_min_scalar(low,z-item.radius);
                high = ak_geo_max_scalar(high,z+item.radius);
            }
        }
        if high < low || !is_finite(high-low) { return; }
        // A cell-local grid avoids losing low bits at distant world cells.
        // Quantize the depth interval too, so camera motion within a page
        // does not change the meaning of its cached depth samples.
        let eye: AkVec3 = ak_world_local_float(camera.position);
        let eye_z: F32 = ak_geo_dot(world,eye);
        low = 16.0*floor((low+eye_z-2.0)/16.0);
        high = -16.0*floor(-(high+eye_z+2.0)/16.0);
        if high <= low || !is_finite(high-low) { return; }
        let unit: F32 = 1.0/(high-low);
        scene.sun.x = x; scene.sun.y = y;
        scene.sun.eye_x = ak_geo_dot(right,eye);
        scene.sun.eye_y = ak_geo_dot(vertical,eye);
        scene.sun.basis = ak_sun_mix(ak_sun_mix(ak_sun_vec(1,world),cast<U64>(bits(low))),cast<U64>(bits(high)));
        scene.gpu.shadow = cast<U32>(sun+1);
        ak_vk_shadow_row(&mut scene.gpu,8,x,0.0);
        ak_vk_shadow_row(&mut scene.gpu,12,y,0.0);
        ak_vk_shadow_row(&mut scene.gpu,16,ak_geo_scale(forward,unit),(eye_z-low)*unit);
        scene.gpu.words[20] = bits(unit);
    }

    fn ak_vk_sun_object(sun: &mut AkSunFrame, item: AkGpuObject, camera: AkRasterCamera, mode: U32,
        object: USize, draw: USize, count: USize, local_: Bool) -> Unit {
        let x: F32 = ak_geo_dot(sun.x,item.center);
        let y: F32 = ak_geo_dot(sun.y,item.center);
        let mut r: F32 = item.radius;
        if mode >= 2 { r = r+0.25*ak_geo_length(item.scale); }
        if !local_ && (abs(x) > 152.0+r || abs(y) > 152.0+r) { return; }
        let p: AkVec3 = item.center;
        let visible: Bool = p.z+r >= camera.near && p.z-r <= camera.far &&
            abs(p.x) <= (p.z+r)*camera.tangent_x+r && abs(p.y) <= (p.z+r)*camera.tangent_y+r;
        let mut center: AkVec3 = item.center;
        if local_ {
            let q: AkQuat = camera.view;
            center = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),item.center);
        }
        push(&mut sun.casters,AkSunCaster(item.caster,center,x,y,r,r,r,item.stamp,mode==0,visible,object,draw,count));
    }

    fn ak_vk_plant_copy(dst: &mut Buffer<U32>, offset: USize, src: Slice<U32>) -> Unit {
        let blocks: USize = len(src)/16;
        for i in 0..blocks {
            let values: Simd<U32,16> = simd_load(&src,i*16);
            simd_store(dst,offset+i*16,values);
        }
        for i in (blocks*16)..len(src) { (*dst)[offset+i] = src[i]; }
    }

    fn ak_vk_plant_header(words: &mut Buffer<U32>, at: USize, mesh: &AkMesh, base: I32, w: AkWeather) -> Unit {
        let c: &AkCanopy = &mesh.canopy;
        let count: USize = len(&c.tint)+len(&c.splats);
        (*words)[at+1] = cast<U32>(base);
        (*words)[at+2] = cast<U32>(count); (*words)[at+3] = bits(c.height);
        let center: AkVec3 = ak_geo_center(mesh.bounds);
        (*words)[at+4] = bits(center.x); (*words)[at+5] = bits(center.y); (*words)[at+6] = bits(center.z);
        (*words)[at+7] = bits(c.strength); (*words)[at+8] = bits(c.direction); (*words)[at+9] = bits(c.speed);
        (*words)[at+10] = bits(c.flutter); (*words)[at+11] = bits(c.hz);
        (*words)[at+12] = cast<U32>(1+len(&mesh.levels));
        for j in 0..8 { (*words)[at+16+j] = bits(c.below[j]); }
        if !c.ground_cover {
            (*words)[at+14] = ak_texture_byte(c.transmission*ak_leaf_light(w,0)*0.25) |
                (ak_texture_byte(ak_leaf_light(w,1)*0.5) << 8) | (ak_texture_byte(ak_leaf_light(w,2)*0.5) << 16) |
                (ak_texture_byte(ak_leaf_light(w,3)*0.5) << 24);
        }
        (*words)[at+15] = c.underside;
    }

    // DLM resize grows to the requested length. Reserve the complete static
    // packet before filling it so every indirect group keeps its original offsets.
    // Per-frame offsets are relative to the visibility packet. The compressed
    // species table lives across frames and survives changes to the camera.
    fn ak_vk_plant_packet(words: &mut Buffer<U32>, cache: &mut AkVkMeshCache, mesh: &AkMesh, lib: &AkMeshLibrary, base: I32, w: AkWeather) -> USize {
        let loader: AkVkLoader = ak_vk_loader();
        let mut devices: Buffer<Resource<AkVkDevice,ak_vk_device_destroy>> = buffer<Resource<AkVkDevice,ak_vk_device_destroy>>(0);
        return ak_vk_plant_packet_batch(words,cache,mesh,lib,base,w,&loader,&mut devices);
    }

    fn ak_vk_plant_packet_batch(words: &mut Buffer<U32>, cache: &mut AkVkMeshCache, mesh: &AkMesh, lib: &AkMeshLibrary,
        base: I32, w: AkWeather, loader: &AkVkLoader, devices: &mut Buffer<Resource<AkVkDevice,ak_vk_device_destroy>>) -> USize {
        let c: &AkCanopy = &mesh.canopy;
        let original: USize = len(&c.tint);
        if original != len(&c.wind) { return 0; }
        let count: USize = original+len(&c.splats);
        let mut slot: USize = len(&cache.plants);
        for i in 0..len(&cache.plants) { if cache.plants[i].key == c.key { slot = i; break; } }
        let reused: Bool = slot < len(&cache.plants);
        if !reused {
            if slot >= 128 { slot = cast<USize>(c.key%128); }
            else { resize(&mut cache.plants,slot+1); }
            cache.plants[slot].key = c.key;
            cache.plants[slot].built_mesh = false;
            cache.plants[slot].attributes = buffer<U32>(0);
            if c.ground_cover { cache.plants[slot].blocks = buffer<U32>(0); }
            else { cache.plants[slot].blocks = ak_oct_cached(mesh,lib,c.key,buffer<U32>(0),loader,devices); }
        }
        let generate: Bool = cache.mesh_grass && c.ground_cover && !lib.policy.no_clusters && !lib.policy.single_draw;
        if generate && !cache.plants[slot].built_mesh {
            cache.plants[slot].built_mesh = true;
            // At most 16 MiB of mesh packets per cache. A species that does
            // not fit retains the original indexed runs and every LOD.
            let mut used: USize = 0;
            for i in 0..len(&cache.plants) {
                if i != slot && cache.plants[i].built_mesh { used = used+len(&cache.plants[i].blocks); }
            }
            let packed: Buffer<U32> = ak_meadow_packets(mesh);
            if len(&packed) != 0 && used+len(&packed) <= 4194304 {
                cache.plants[slot].blocks = buffer<U32>(len(&packed));
                resize(&mut cache.plants[slot].blocks,len(&packed));
                ak_vk_plant_copy(&mut cache.plants[slot].blocks,0,slice(&packed,0,len(&packed)));
            }
        }
        let mut block_count: USize = len(&cache.plants[slot].blocks);
        if c.ground_cover && !generate { block_count = 0; }
        let at: USize = len(words);
        let page: USize = at+24+2*count;
        let atlas: USize = page+len(&c.assemblies);
        if atlas+block_count > 268435455 { return 0; }
        resize(words,atlas+block_count);
        if block_count != 0 && !c.ground_cover { (*words)[at] = cast<U32>(atlas); }
        ak_vk_plant_header(words,at,mesh,base,w);
        if c.ground_cover && block_count != 0 { (*words)[at+14] = cast<U32>(atlas); }
        // Attributes, assembly pages and the atlas share the immutable TreeGen key.
        // Keep per-frame offsets, weather and material controls out of the cache.
        if len(&cache.plants[slot].attributes) == 2*count {
            ak_vk_plant_copy(words,at+24,slice(&cache.plants[slot].attributes,0,2*count));
        } else {
            for j in 0..original {
                (*words)[at+24+2*j] = c.tint[j];
                (*words)[at+25+2*j] = c.wind[j];
            }
            for j in 0..len(&c.splats) {
                (*words)[at+24+2*(original+j)] = c.splats[j].tint;
                (*words)[at+25+2*(original+j)] = c.splats[j].wind;
            }
            // Admit large, recurring species only. A single-use capture should
            // not pay for a second copy. Cap packed attributes at 32 MiB.
            if reused && count >= 4096 && cache.host.header == 0 {
                let mut total: USize = 2*count;
                for i in 0..len(&cache.plants) {
                    if i != slot { total = total+len(&cache.plants[i].attributes); }
                }
                if total <= 8388608 {
                    cache.plants[slot].attributes = buffer<U32>(2*count);
                    ak_vk_plant_copy(&mut cache.plants[slot].attributes,0,slice(&*words,at+24,2*count));
                }
            }
        }
        ak_vk_plant_copy(words,page,slice(&c.assemblies,0,len(&c.assemblies)));
        ak_vk_plant_copy(words,atlas,slice(&cache.plants[slot].blocks,0,block_count));
        return at;
    }

    fn ak_vk_packet_words(collector: &AkGpuCollector, lib: &AkMeshLibrary) -> USize {
        let mut words: USize = 6352+collector.groups*16;
        if lib.pine_enabled { words = words+186625; }
        let mut remaining: USize = 2097152;
        let mut assembly_words: USize = 1048576;
        for i in 0..len(&collector.buckets) {
            let bucket: &AkGpuBucket = &collector.buckets[i];
            let index: USize = bucket.binding.mesh;
            let mesh: &AkMesh = &lib.meshes[index];
            let n: USize = len(&bucket.objects);
            if len(&mesh.patches) != 0 {
                words = words+n*(37+43*len(&mesh.patches));
                if words > 268435455 { return 0; }
                continue;
            }
            let mut sections: USize = 1;
            if bucket.binding.material == 0 && len(&mesh.ranges) != 0 { sections = len(&mesh.ranges); }
            let mut levels: USize = 1+len(&mesh.levels);
            if mesh.canopy.key != 0 {
                levels = levels+1;
                if bucket.next == 0 { words = words+len(&mesh.canopy.assemblies); }
                if bucket.next == 0 { words = words+24+(len(&mesh.vertices)+len(&mesh.canopy.splats))*2+93312; }
            } else if levels > 3 || (index >= 4 && index <= 6) { levels = 3; }
            let chunks: USize = (n+2047)/2048;
            words = words+n*17+sections*levels*(n+25*chunks);
            if bucket.next == 0 && len(&mesh.rig.weights) != 0 {
                words = words+len(&mesh.rig.weights)*8;
                if len(&mesh.rig.extra) != 0 { words = words+len(&mesh.rig.weights)*8; }
                if len(&mesh.rig.morph.deltas) != 0 {
                    words = words+len(&mesh.rig.weights)*2+len(&mesh.rig.morph.deltas)*7;
                }
            }
            if !lib.policy.no_clusters && len(&mesh.canopy.crown) != 0 && bucket.binding.material == 0 {
                let mut rows: USize = (len(&mesh.canopy.assemblies)/12)*(n+25*chunks);
                if rows > assembly_words { rows = assembly_words; }
                assembly_words = assembly_words-rows;
                words = words+rows;
                let extra: USize = 2*len(&mesh.canopy.crown);
                let mut pairs: USize = extra*n;
                if pairs > remaining { pairs = remaining; }
                remaining = remaining-pairs;
                words = words+pairs+extra*25*chunks;
            }
            if !lib.policy.no_clusters && mesh.canopy.ground_cover && bucket.binding.material == 0 {
                let jobs: USize = len(&mesh.canopy.meadow);
                let mut pairs: USize = jobs*n;
                if pairs > remaining { pairs = remaining; }
                words = words+pairs+25*jobs*chunks;
                remaining = remaining-pairs;
            }
            if mesh.canopy.key == 0 && !lib.policy.no_clusters && len(&mesh.meshlets) > sections && remaining > 0 && len(&mesh.rig.weights) == 0 {
                let extra: USize = len(&mesh.meshlets)-sections;
                let mut pairs: USize = n*extra;
                if pairs > remaining { pairs = remaining; }
                remaining = remaining-pairs;
                let mut jobs: USize = chunks*extra;
                if jobs > pairs { jobs = pairs; }
                words = words+pairs+25*jobs;
            }
            if words > 268435455 { return 0; }
        }
        for i in 0..len(&collector.poses) {
            words = words+5+len(&collector.poses[i].joints)*16+len(&collector.poses[i].weights);
            if words > 268435455 { return 0; }
        }
        return words;
    }

    fn ak_vk_static_epoch(lib: &AkMeshLibrary) -> U64 {
        // The two clocks advance together only for a terrain cut.
        return wrapping_sub(lib.geometry_epoch,lib.terrain_epoch);
    }

    fn ak_vk_mesh_reusable(cache: &AkVkMeshCache, collector: &AkGpuCollector, lib: &AkMeshLibrary, quad: Bool) -> Bool {
        if !cache.ready || cache.generation != lib.generation || cache.epoch != ak_vk_static_epoch(lib) ||
            cache.particles != quad || cache.pine != lib.pine_enabled || len(&cache.slots) != len(&collector.buckets) ||
            len(&cache.ranges) != len(&lib.meshes) { return false; }
        for i in 0..len(&collector.buckets) {
            let index: USize = collector.buckets[i].binding.mesh;
            if cache.slots[i] != index { return false; }
        }
        return true;
    }

    fn ak_vk_vertex_count(scene: &AkVkScene) -> USize {
        return scene.resident_vertices+len(&scene.vertices);
    }

    fn ak_vk_index_count(scene: &AkVkScene) -> USize {
        return scene.resident_indices+len(&scene.indices);
    }

    // Depth depends on the shape, wind and opacity mask, never on the
    // color variation used by different patches of the same grass or tree.
    // Shadow-only patch ranges are disjoint from compact camera draw indices.
    fn ak_shadow_draw_at(scene: &AkVkScene, j: USize) -> AkVkDraw {
        if j >= 2147483648 { return scene.sun.terrain[j-2147483648].draw; }
        return scene.draws[j];
    }

    fn ak_shadow_levels(sun: &AkSunFrame, j: USize) -> AkShadowLods {
        if j >= 2147483648 { return sun.terrain[j-2147483648].levels; }
        return sun.levels[j];
    }

    fn ak_shadow_lod(sun: &AkSunFrame, draw: AkVkDraw, slot: USize, budget: F32) -> AkGpuRange {
        if (slot >= 2147483648 || slot < len(&sun.levels)) && budget > 0.0 {
            let lod: AkShadowLods = ak_shadow_levels(sun,slot);
            for j in 0..5 {
                if lod.ranges[4-j].count != 0 && lod.errors[4-j] <= budget { return lod.ranges[4-j]; }
            }
        }
        return AkGpuRange(draw.first,draw.count,draw.base);
    }

    fn ak_vk_shadow_compatible(a: AkVkDraw, shape: AkGpuRange, m: AkMeshMaterial, slot: USize) -> Bool {
        if a.first != shape.first || a.count != shape.count || a.base != shape.base ||
            a.material.effect != m.effect { return false; }
        if a.slot == slot { return true; }
        return a.material.texture.index == 0 && m.texture.index == 0;
    }

    // Grow once per upload. A bucket with no predecessor is the first material of a mesh.
    fn ak_vk_reserve_geometry(scene: &mut AkVkScene, collector: &AkGpuCollector, lib: &AkMeshLibrary) -> Unit {
        let base: USize = len(&scene.vertices);
        let first: USize = len(&scene.indices);
        let mut vertices: USize = base;
        let mut indices: USize = first;
        for i in 0..len(&collector.buckets) {
            if collector.buckets[i].next != 0 { continue; }
            let index: USize = collector.buckets[i].binding.mesh;
            let mesh: &AkMesh = &lib.meshes[index];
            if collector.geometry[index].levels != 0 { continue; }
            vertices = vertices+len(&mesh.vertices)+len(&mesh.canopy.splats)+len(&mesh.relief.vertices);
            indices = indices+len(&mesh.indices)+len(&mesh.canopy.reduced)+len(&mesh.relief.indices);
            if index >= 4 && index <= 6 {
                // Upper bounds for the two generated LODs (capsule, sphere or cylinder).
                vertices = vertices+13*10+9*8;
                indices = indices+(12*9+8*7)*6;
            } else {
                if mesh.canopy.key != 0 || ak_vk_rigid_card_mesh(index,mesh) || (index == 9 && lib.pine_enabled) { vertices = vertices+4; indices = indices+6; }
                for j in 0..len(&mesh.levels) {
                    if j >= 2 && mesh.canopy.key == 0 && len(&mesh.patches) == 0 { break; }
                    indices = indices+len(&mesh.levels[j].indices);
                }
            }
        }
        if scene.rubble { vertices = vertices+192; indices = indices+192; }
        if scene.particle_quad { vertices = vertices+4; indices = indices+6; }
        if vertices > 2147483647 || indices > 4294967295 { return; }
        resize(&mut scene.vertices,vertices); resize(&mut scene.vertices,base);
        resize(&mut scene.indices,indices); resize(&mut scene.indices,first);
    }

    fn ak_vk_vfx_quad(scene: &mut AkVkScene, p: AkVec3, color: AkVec3) -> Unit {
        push(&mut scene.vertices,AkVkVertex(p,color,0.0,0.0));
        push(&mut scene.vertices,AkVkVertex(p,color,1.0,0.0));
        push(&mut scene.vertices,AkVkVertex(p,color,1.0,1.0));
        push(&mut scene.vertices,AkVkVertex(p,color,0.0,1.0));
        push(&mut scene.indices,0); push(&mut scene.indices,1); push(&mut scene.indices,2);
        push(&mut scene.indices,0); push(&mut scene.indices,2); push(&mut scene.indices,3);
    }

    fn ak_vk_terrain_abs(v: AkVec3) -> AkVec3 { return AkVec3(abs(v.x),abs(v.y),abs(v.z)); }

    fn ak_vk_terrain_extent(q: AkQuat, span: AkVec3) -> AkVec3 {
        let a: AkVec3 = ak_vk_terrain_abs(ak_geo_rotate(q,AkVec3(span.x,0.0,0.0)));
        let b: AkVec3 = ak_vk_terrain_abs(ak_geo_rotate(q,AkVec3(0.0,span.y,0.0)));
        let c: AkVec3 = ak_vk_terrain_abs(ak_geo_rotate(q,AkVec3(0.0,0.0,span.z)));
        return ak_geo_add(ak_geo_add(a,b),c);
    }

    // Project local boxes onto the light axes once, outside the per-page loop.
    fn ak_vk_terrain_caster(sun: &mut AkSunFrame, mesh: &AkMesh, patch: AkTerrainPatch, piece: AkGpuObject,
        camera: AkRasterCamera, at: USize, local_: Bool, proxy: AkTerrainShadow, geometry: &AkGpuGeometry,
        selected: AkTerrainChoice) -> Unit {
        let prior: USize = len(&sun.casters);
        let id: USize = 2147483648+len(&sun.terrain);
        ak_vk_sun_object(sun,piece,camera,1,at,id,1,local_);
        if prior == len(&sun.casters) { return; }
        let q: AkQuat = piece.rotation;
        let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let u: AkVec3 = ak_raster_product(ak_geo_rotate(inv,sun.x),piece.scale);
        let v: AkVec3 = ak_raster_product(ak_geo_rotate(inv,sun.y),piece.scale);
        let a: AkVec3 = ak_vk_terrain_abs(u);
        let b: AkVec3 = ak_vk_terrain_abs(v);
        let x: F32 = ak_geo_dot(sun.x,piece.position);
        let y: F32 = ak_geo_dot(sun.y,piece.position);
        let pad: F32 = 0.001+0.000002*(ak_geo_length(piece.position)+piece.radius);
        let span: AkVec3 = ak_geo_extents(patch.bounds);
        sun.casters[prior].rx = ak_geo_dot(a,span)+pad;
        sun.casters[prior].ry = ak_geo_dot(b,span)+pad;
        let mut entry: AkTerrainShadow = proxy;
        // Coarse indices cross block boundaries. Emit the complete selected
        // patch on each intersecting page instead of cutting it into base blocks.
        if selected.level != 0 {
            push(&mut sun.terrain,entry);
            return;
        }
        entry.begin = len(&sun.blocks);
        for k in patch.begin_block..patch.end_block {
            let block: AkTerrainBlock = mesh.blocks[k];
            let center: AkVec3 = ak_geo_center(block.bounds);
            let half: AkVec3 = ak_geo_extents(block.bounds);
            let mut first: U32 = geometry.ranges[0].first+cast<U32>(block.first);
            let mut count: U32 = cast<U32>(block.count);
            if (selected.detail & (U64(1) << cast<U64>(k-patch.begin_block))) != 0 {
                first = geometry.ranges[6].first+cast<U32>(block.fine);
                count = cast<U32>(block.detail);
            }
            push(&mut sun.blocks,AkTerrainShadowBlock(first,count,
                x+ak_geo_dot(u,center),y+ak_geo_dot(v,center),ak_geo_dot(a,half)+pad,ak_geo_dot(b,half)+pad,block.stamp));
        }
        entry.end = len(&sun.blocks);
        push(&mut sun.terrain,entry);
    }

    // Both ranges remain resident. Camera motion changes only the small
    // indirect packet. Ray queries track topology changes per patch.
    fn ak_vk_relief_upload(scene: &mut AkVkScene, geometry: &mut AkGpuGeometry, mesh: &AkMesh) -> Bool {
        let nv: USize = len(&scene.vertices);
        let ni: USize = len(&scene.indices);
        if len(&mesh.relief.vertices) > USize(2147483647)-nv || len(&mesh.relief.indices) > USize(4294967295)-ni { return false; }
        resize(&mut scene.vertices,nv+len(&mesh.relief.vertices));
        for j in 0..len(&mesh.relief.vertices) {
            let v: AkMeshVertex = mesh.relief.vertices[j];
            scene.vertices[nv+j] = AkVkVertex(v.position,v.normal,v.u,v.v);
        }
        resize(&mut scene.indices,ni+len(&mesh.relief.indices));
        ak_gpu_copy_indices(&mut scene.indices,ni,&mesh.relief.indices,&mut scene.index_type);
        geometry.ranges[6] = AkGpuRange(cast<U32>(ni),cast<U32>(len(&mesh.relief.indices)),geometry.ranges[0].base);
        return true;
    }

    // A distant patch uses the ordinary six GPU-selected levels. Within
    // range, combine consecutive blocks of the same density into one command.
    record AkVkTerrainRun repr(C) { patch: USize; bounds: AkAabb; first: USize; count: USize; fine: Bool; detail: U64; }

    fn ak_vk_relief_runs(runs: &mut Buffer<AkVkTerrainRun>, mesh: &AkMesh, item: AkGpuObject, radius: F32) -> Unit {
        resize(runs,0);
        let eye: AkVec3 = ak_relief_eye(item.position,item.rotation);
        for i in 0..len(&mesh.patches) {
            let p: &AkTerrainPatch = &mesh.patches[i];
            let begin: USize = len(runs);
            let mut detail: U64 = 0;
            if len(&mesh.relief.indices) != 0 && ak_relief_near(p.bounds,eye,item.scale,radius) {
                for j in p.begin_block..p.end_block {
                    let b: AkTerrainBlock = mesh.blocks[j];
                    let fine: Bool = b.detail != 0 && ak_relief_near(b.bounds,eye,item.scale,radius);
                    let mut first: USize = b.first; let mut count: USize = b.count;
                    if fine {
                        first = b.fine; count = b.detail;
                        detail = detail | (U64(1) << cast<U64>(j-p.begin_block));
                    }
                    let n: USize = len(runs);
                    if n > begin && (*runs)[n-1].fine == fine && (*runs)[n-1].first+(*runs)[n-1].count == first {
                        (*runs)[n-1].bounds = ak_geo_union((*runs)[n-1].bounds,b.bounds);
                        (*runs)[n-1].count = (*runs)[n-1].count+count;
                    } else { push(runs,AkVkTerrainRun(i,b.bounds,first,count,fine,0)); }
                }
            }
            if len(runs) == begin { push(runs,AkVkTerrainRun(i,p.bounds,0,0,false,0)); }
            else if detail == 0 { (*runs)[begin].count = 0; }
            (*runs)[begin].detail = detail;
        }
    }

    fn ak_vk_terrain_draw(scene: &mut AkVkScene, stream: &mut AkGpuStream, mesh: &AkMesh, geometry: AkGpuGeometry,
        item: AkGpuObject, object: USize, choice: USize, material: AkMeshMaterial, slot: USize,
        camera: AkRasterCamera, seed: Bool, shadow: Bool, policy: AkGpuPolicy, runs: &mut Buffer<AkVkTerrainRun>,
        height: USize, quality: USize, terrain: &mut Buffer<AkTerrainChoice>) -> Bool {
        if len(&mesh.patches) == 0 || geometry.levels > 6 || geometry.levels != len(&mesh.levels)+1 { return false; }
        ak_vk_relief_runs(runs,mesh,item,ak_relief_distance(policy));
        let root: AkGpuRange = geometry.ranges[0];
        let local_: Bool = len(&scene.lamps.faces) != 0;
        let mut ground: AkMeshMaterial = material; ground.terrain = true;
        let mut budget: F32 = -1.0;
        if policy.terrain_override { budget = policy.terrain_error_px; }
        let caster: Bool = shadow && (scene.gpu.shadow != 0 || local_);
        let linked: Bool = caster || policy.rays != 0;
        let extent_: F32 = ak_sun_extent(policy.shadow_range)+item.radius;
        let ridge: Bool = scene.sun.landscape && scene.gpu.shadow != 0 &&
            abs(ak_geo_dot(scene.sun.x,item.center)) <= extent_ &&
            abs(ak_geo_dot(scene.sun.y,item.center)) <= extent_;
        let whole_ridge: Bool = ridge && geometry.levels == 1 && len(&mesh.relief.indices) == 0;
        if ridge {
            scene.sun.ridge_key = ak_sun_mix(scene.sun.ridge_key,item.stamp);
            // The tiled quadtree is already a single crack-free LOD. Submit it
            // once per dirty cascade instead of one command per 32-cell patch.
            if whole_ridge {
                push(&mut scene.sun.ridge,AkHorizonDraw(AkVkDraw(root.first,root.count,root.base,material,zero<AkGpuCall>(),slot),object,0));
            }
        }
        let mut tolerance: F32 = budget;
        if tolerance < 0.0 {
            tolerance = ak_vk_lod_budget(policy,quality);
        }
        let mut start: USize = 0;
        for i in 0..len(runs) {
            // Each compute group has 64 lanes. Keep the packet and draw ABI.
            if i%64 == 0 {
                let mut n: USize = len(runs)-i;
                if n > 64 { n = 64; }
                start = len(&scene.gpu.words);
                let commands: USize = start+n*37;
                let list: USize = commands+n*5;
                if list+n > 268435455 { return false; }
                resize(&mut scene.gpu.words,list+n);
                ak_vk_span(scene,start,n*37,slot,4,0);
                ak_vk_device_span(scene,commands,list+n);
                let gpu: AkGpuCall = AkGpuCall(commands,list,object,1,n,0,0);
                push(&mut stream.jobs,AkGpuEmit(object,n,choice,commands,list,start,AkGpuRange(cast<U32>(geometry.levels),0,root.base),
                    4294967295,false,false,zero<AkAabb>(),0,0.0,0));
                push(&mut scene.draws,AkVkDraw(root.first,root.count,root.base,ground,gpu,slot));
                scene.gpu.terrain_patches = scene.gpu.terrain_patches+n;
                scene.gpu.terrain_jobs = scene.gpu.terrain_jobs+1;
            }
            let run: AkVkTerrainRun = (*runs)[i];
            let patch: AkTerrainPatch = mesh.patches[run.patch];
            let at: USize = start+i%64*37;
            let mut piece: AkGpuObject = item;
            piece.center = ak_geo_add(item.position,ak_geo_rotate(item.rotation,ak_raster_product(ak_geo_center(run.bounds),item.scale)));
            let span: AkVec3 = ak_raster_product(ak_geo_extents(run.bounds),item.scale);
            piece.radius = ak_geo_length(span)*1.00001+0.00001;
            piece.stamp = ak_sun_mix(item.stamp,cast<U64>(run.patch));
            ak_gpu_write_object(&mut scene.gpu.words,at,piece);
            let extent: AkVec3 = ak_vk_terrain_extent(item.rotation,span);
            scene.gpu.words[at+16] = bits(extent.x);
            scene.gpu.words[at+17] = bits(extent.y);
            scene.gpu.words[at+18] = bits(extent.z);
            // Pin exactly one screen-space level when the same surface
            // participates in shadow mapping or ray queries. Selection is
            // independent of visibility so off-camera casters are retained.
            let first_run: Bool = i == 0 || (*runs)[i-1].patch != run.patch;
            let mut selected: AkTerrainChoice = AkTerrainChoice(0,run.detail);
            if linked && first_run {
                if run.count == 0 {
                    let box_: AkAabb = AkAabb(ak_geo_subtract(piece.center,extent),ak_geo_add(piece.center,extent));
                    selected.level = ak_raster_terrain_lod(&patch,box_,item.scale,camera,false,height,tolerance);
                }
                if policy.rays != 0 { push(terrain,selected); }
            }
            let mut proxy: AkTerrainShadow = zero<AkTerrainShadow>();
            for l in 0..geometry.levels {
                let whole: AkGpuRange = geometry.ranges[l];
                if patch.first[l]+patch.count[l] > cast<USize>(whole.count) { return false; }
                let part: AkGpuRange = AkGpuRange(whole.first+cast<U32>(patch.first[l]),cast<U32>(patch.count[l]),whole.base);
                let pos: USize = at+19+l*3;
                scene.gpu.words[pos] = part.first;
                scene.gpu.words[pos+1] = part.count;
                scene.gpu.words[pos+2] = bits(patch.errors[l]);
                if l == selected.level {
                    proxy.draw = AkVkDraw(part.first,part.count,part.base,material,zero<AkGpuCall>(),slot);
                }
            }
            // Level zero's unused error word carries the terrain-only budget.
            scene.gpu.words[at+21] = bits(budget);
            if linked || run.count != 0 {
                scene.gpu.words[at+11] = scene.gpu.words[at+11] | U32(1) | (cast<U32>(selected.level) << 1);
            }
            let mut visible: AkGpuRange = AkGpuRange(proxy.draw.first,proxy.draw.count,root.base);
            if run.count != 0 {
                let mut source: AkGpuRange = root;
                if run.fine { source = geometry.ranges[6]; }
                if run.first+run.count > cast<USize>(source.count) { return false; }
                visible = AkGpuRange(source.first+cast<U32>(run.first),cast<U32>(run.count),root.base);
                scene.gpu.words[at+19] = visible.first;
                scene.gpu.words[at+20] = visible.count;
            }
            // Legacy terrains can mix relief and coarse indices. Coalesce
            // adjacent visible ranges without substituting a different LOD.
            if ridge && !whole_ridge && visible.count != 0 {
                let n: USize = len(&scene.sun.ridge);
                if n != 0 && scene.sun.ridge[n-1].object == object && scene.sun.ridge[n-1].draw.base == visible.base &&
                    scene.sun.ridge[n-1].draw.first+scene.sun.ridge[n-1].draw.count == visible.first {
                    scene.sun.ridge[n-1].draw.count = scene.sun.ridge[n-1].draw.count+visible.count;
                } else {
                    push(&mut scene.sun.ridge,AkHorizonDraw(AkVkDraw(visible.first,visible.count,visible.base,material,zero<AkGpuCall>(),slot),object,0));
                }
            }
            if seed && piece.center.z-extent.z <= camera.near { ak_gpu_seed(&mut scene.gpu,piece,at,camera,visible,slot); }
            // Equal triangle counts need not mean equal coverage. Invalidate
            // cached directional and local pages on the precise topology change.
            if caster && first_run {
                piece.stamp = ak_sun_mix(ak_sun_mix(piece.stamp,cast<U64>(selected.level)),selected.detail);
                piece.center = ak_geo_add(item.position,ak_geo_rotate(item.rotation,ak_raster_product(ak_geo_center(patch.bounds),item.scale)));
                piece.radius = ak_geo_length(ak_raster_product(ak_geo_extents(patch.bounds),item.scale))*1.00001+0.00001;
                ak_vk_terrain_caster(&mut scene.sun,mesh,patch,piece,camera,at,local_,proxy,&geometry,selected);
            }
        }
        return true;
    }

    // Shared by every patch. The vertex pass interpolates the same two
    // triangles per cell as character grounding, including the shoreline.
    fn ak_meadow_grid(world: &AkWorld, words: &mut Buffer<U32>) -> USize {
        for j in 0..len(&world.entities) {
            let e: &AkEntity = &world.entities[j];
            let t: &AkTerrain = &e.terrain;
            if t.cells == 0 || !ak_terrain_valid(t.cells,t.span) || len(&t.heights) != (t.cells+1)*(t.cells+1) { continue; }
            let at: USize = len(words);
            let p: AkVec3 = e.transform.value.position;
            resize(words,at+5+2*len(&t.heights));
            (*words)[at] = cast<U32>(t.cells);
            (*words)[at+1] = bits(cast<F32>(t.cells)/t.span);
            (*words)[at+2] = bits(p.x-t.span*0.5);
            (*words)[at+3] = bits(p.y);
            (*words)[at+4] = bits(p.z-t.span*0.5);
            let count: USize = len(&t.heights);
            let blocks: USize = count/16;
            for k in 0..blocks {
                let h: Simd<F32,16> = simd_load(&t.heights,k*16);
                let packed: Simd<U32,16> = simd_bitcast(h);
                simd_store(words,at+5+k*16,packed);
            }
            for k in (blocks*16)..count { (*words)[at+5+k] = bits(t.heights[k]); }
            // resize zero-initializes the optional paint plane.
            if len(&t.paint) == count { ak_vk_plant_copy(words,at+5+count,slice(&t.paint,0,count)); }
            return at;
        }
        return 0;
    }

    fn ak_vk_take_words(host: &mut AkHostPacket) -> Buffer<U32> {
        let words: Buffer<U32> = move host.words;
        host.words = buffer<U32>(0);
        return move words;
    }

    fn ak_vk_return_packet(cache: &mut AkVkMeshCache, scene: &mut AkVkScene) -> Unit {
        // No command or staging map refers to the CPU array after recording.
        // Keep at most 64 MiB of logical packet data per slot.
        let n: USize = len(&scene.gpu.words);
        if n == 0 || n > 16777216 || !scene.keep_meshes { return; }
        cache.host.words = move scene.gpu.words;
        if cache.host.reserve < n { cache.host.reserve = n; }
    }

    // The atlas stores diffuse colour and normals. Animated, reflective,
    // translucent and scripted materials stay on their authored geometry.
    fn ak_vk_rigid_card_mesh(index: USize, mesh: &AkMesh) -> Bool {
        return index >= 10 && mesh.canopy.key == 0 && len(&mesh.rig.weights) == 0 && len(&mesh.patches) == 0 &&
            len(&mesh.relief.indices) == 0 && len(&mesh.levels) <= 2 && len(&mesh.indices) >= 1200 &&
            len(&mesh.indices) <= 180000 && len(&mesh.ranges) != 0 && len(&mesh.ranges) <= 32;
    }

    fn ak_vk_rigid_card_materials(mesh: &AkMesh, lib: &AkMeshLibrary) -> Bool {
        let mut cursor: USize = 0;
        for j in 0..len(&mesh.ranges) {
            let r: AkMeshRange = mesh.ranges[j];
            if r.first != cursor || r.count == 0 || r.count%3 != 0 || r.material >= len(&lib.materials) { return false; }
            cursor = cursor+r.count;
            let m: AkMeshMaterial = lib.materials[r.material];
            if m.effect != 0 || m.shader != 0 || m.terrain || m.surface.opacity < 1.0 || m.surface.metallic > 0.25 ||
                m.surface.roughness < 0.35 || ak_material_blends(m.surface) || m.maps.images[3] != 0 ||
                ak_geo_length(m.surface.emission) > 0.0 || m.texture.index >= len(&lib.textures) ||
                m.texture.clamp_ || m.texture.scale_u != 1.0 || m.texture.scale_v != 1.0 ||
                m.texture.offset_u != 0.0 || m.texture.offset_v != 0.0 { return false; }
        }
        return cursor == len(&mesh.indices);
    }

    fn ak_vk_rigid_pages(lib: &AkMeshLibrary) -> Bool {
        return !lib.policy.no_clusters && lib.policy.visibility != 1 && lib.policy.rays == 0 &&
            ak_vk_lod_budget(lib.policy,0) > 0.0;
    }

    fn ak_vk_prefix_match(cache: &AkVkMeshCache, lib: &AkMeshLibrary, header: USize, grass: Bool) -> Bool {
        let host: &AkHostPacket = &cache.host;
        if host.header != header || host.end < header || host.end > len(&host.words) || grass != host.grass { return false; }
        // A rigid-card policy change cannot affect a tree-only packet.
        if host.rigid != ak_vk_rigid_pages(lib) {
            for i in 0..len(&cache.slots) {
                let index: USize = cache.slots[i];
                if index >= len(&lib.meshes) || ak_vk_rigid_card_mesh(index,&lib.meshes[index]) { return false; }
            }
        }
        for i in 0..len(&host.plants) {
            let p: AkPlantPage = host.plants[i];
            if p.mesh >= len(&lib.meshes) || p.end > host.end ||
                (lib.meshes[p.mesh].canopy.key != 0 && lib.meshes[p.mesh].canopy.key != p.key) { return false; }
        }
        return true;
    }

    // Group immutable species tables ahead of the dynamic packet. Offsets used
    // by the shaders stay absolute, even if the number of visible jobs changes.
    fn ak_vk_plant_pages(scene: &mut AkVkScene, collector: &mut AkGpuCollector, lib: &AkMeshLibrary,
        cache: &mut AkVkMeshCache, w: AkWeather, hot: Bool) -> Bool {
        if hot {
            for i in 0..len(&cache.host.plants) {
                let p: AkPlantPage = cache.host.plants[i];
                collector.geometry[p.mesh].canopy = p.start;
                ak_vk_plant_header(&mut scene.gpu.words,p.start,&lib.meshes[p.mesh],0,w);
                ak_vk_span(scene,p.start+24,p.end-p.start-24,p.mesh,3,p.key);
                scene.host_reused = scene.host_reused+p.end-p.start-24;
            }
        } else {
            resize(&mut cache.host.plants,0);
            let loader: AkVkLoader = ak_vk_loader();
            let mut devices: Buffer<Resource<AkVkDevice,ak_vk_device_destroy>> = buffer<Resource<AkVkDevice,ak_vk_device_destroy>>(0);
            let mut cards: USize = 0;
            for i in 0..len(&collector.buckets) {
                let index: USize = collector.buckets[i].binding.mesh;
                let mesh: &AkMesh = &lib.meshes[index];
                if len(&mesh.patches) != 0 || collector.geometry[index].canopy != 0 { continue; }
                if mesh.canopy.key == 0 {
                    // The atlas budget is per mesh. A single distant building can save
                    // thousands of triangles; projection and motion still gate each object.
                    if cards >= 8 || !ak_vk_rigid_pages(lib) ||
                        collector.buckets[i].binding.material != 0 || len(&collector.buckets[i].objects) == 0 ||
                        !ak_vk_rigid_card_mesh(index,mesh) || !ak_vk_rigid_card_materials(mesh,lib) { continue; }
                    let start: USize = len(&scene.gpu.words);
                    if start+93336 > 268435455 { continue; }
                    let input: Buffer<U32> = ak_oct_mesh_input(mesh,lib,true);
                    if len(&input) == 0 { continue; }
                    let key: U64 = ak_oct_key(&input);
                    let atlas: Buffer<U32> = ak_oct_cached(mesh,lib,key,move input,&loader,&mut devices);
                    if len(&atlas) != 93312 { continue; }
                    cards = cards+1;
                    resize(&mut scene.gpu.words,start+93336);
                    ak_vk_plant_header(&mut scene.gpu.words,start,mesh,0,w);
                    scene.gpu.words[start] = cast<U32>(start+24);
                    scene.gpu.words[start+13] = 0;
                    ak_vk_plant_copy(&mut scene.gpu.words,start+24,slice(&atlas,0,93312));
                    collector.geometry[index].canopy = start;
                    push(&mut cache.host.plants,AkPlantPage(index,key,start,start+93336));
                    ak_vk_span(scene,start+24,93312,index,3,key);
                    continue;
                }
                let at: USize = ak_vk_plant_packet_batch(&mut scene.gpu.words,cache,mesh,lib,0,w,&loader,&mut devices);
                if at == 0 { return false; }
                collector.geometry[index].canopy = at;
                let end: USize = len(&scene.gpu.words);
                push(&mut cache.host.plants,AkPlantPage(index,mesh.canopy.key,at,end));
                ak_vk_span(scene,at+24,end-at-24,index,3,mesh.canopy.key);
            }
            cache.host.end = len(&scene.gpu.words);
        }
        return true;
    }

    // Direct objects, tiled terrain, then immutable meshes. Only a changed
    // surface is staged; the index buffer still begins after ALL vertices.
    fn ak_vk_tile_prefix(scene: &mut AkVkScene, collector: &mut AkGpuCollector, library: &AkMeshLibrary,
        cache: &mut AkVkMeshCache, reuse: &mut Bool) -> Bool {
        if *reuse && cache.terrain_epoch == library.terrain_epoch { return true; }
        let mut base: USize = len(&scene.vertices);
        let mut first: USize = len(&scene.indices);
        if *reuse { base = cache.direct_vertices; first = cache.direct_indices; }
        let mut tiled: Bool = false;
        for i in 0..len(&collector.buckets) {
            let index: USize = collector.buckets[i].binding.mesh;
            let mesh: &AkMesh = &library.meshes[index];
            if len(&mesh.tiles.nodes) == 0 || collector.geometry[index].levels != 0 { continue; }
            if !tiled {
                resize(&mut scene.vertices,base); resize(&mut scene.indices,first);
                tiled = true;
            }
            let mut g: AkGpuGeometry = zero<AkGpuGeometry>();
            g.levels = 1;
            g.ranges[0] = ak_gpu_copy_mesh(&mut scene.vertices,&mut scene.indices,mesh,&mut scene.index_type);
            if g.ranges[0].count == 0 { return false; }
            for j in 0..len(&mesh.levels) {
                let at: USize = len(&scene.indices);
                let lod: &AkMeshLod = &mesh.levels[j];
                if j >= 5 || len(&lod.indices) > USize(4294967295)-at { return false; }
                resize(&mut scene.indices,at+len(&lod.indices));
                ak_gpu_copy_indices(&mut scene.indices,at,&lod.indices,&mut scene.index_type);
                g.ranges[j+1] = AkGpuRange(cast<U32>(at),cast<U32>(len(&lod.indices)),g.ranges[0].base);
                g.levels = j+2;
            }
            if len(&mesh.relief.indices) != 0 && !ak_vk_relief_upload(scene,&mut g,mesh) { return false; }
            collector.geometry[index] = g;
        }
        if !tiled {
            if !*reuse { cache.terrain_end_v = base; cache.terrain_end_i = first; }
            return true;
        }
        let nv: USize = len(&scene.vertices);
        let ni: USize = len(&scene.indices);
        if ni%2 != 0 { scene.index_type = 1; }
        if *reuse && nv <= cache.terrain_end_v && ni <= cache.terrain_end_i && scene.index_type <= cache.index_type {
            return true;
        }
        // Capacity growth or a wider index type requires a new layout. Bound
        // the unused space and leave index alignment intact for partial copies.
        *reuse = false;
        let mut spare_v: USize = 4096+(nv-base)/4;
        let mut spare_i: USize = 24576+(ni-first)/4;
        if spare_v > 131072 { spare_v = 131072; }
        if spare_i > 786432 { spare_i = 786432; }
        spare_i = (spare_i/6)*6;
        if nv+spare_v > 2147483647 || ni+spare_i > 4294967295 { return false; }
        cache.terrain_end_v = nv+spare_v; cache.terrain_end_i = ni+spare_i;
        resize(&mut scene.vertices,cache.terrain_end_v);
        resize(&mut scene.indices,cache.terrain_end_i);
        return true;
    }

    // Opaque fracture surfaces use the same vertex transform as an ordinary
    // rigid instance. Positions and normals remain local across camera moves.
    // Append them behind the direct/terrain prefix in the fenced geometry slot.
    fn ak_vk_cut_reusable(scene: &AkVkScene, world: &AkWorld, cache: &AkVkMeshCache) -> Bool {
        if len(&scene.cut_draws) == 0 { return true; }
        if cache.cut_session == 0 || cache.cut_session != world.grains.rubble.session { return false; }
        for i in 0..len(&scene.cut_draws) {
            let k: USize = scene.cut_draws[i].index;
            if k >= len(&cache.cuts) { return false; }
            let old: AkVkCutRange = cache.cuts[k];
            let d: &AkBreakView = &world.broken[k];
            if old.range_.count == 0 || old.owner != d.owner || old.revision != d.revision ||
                cast<USize>(old.range_.count) != len(&d.mesh.indices) { return false; }
        }
        return true;
    }

    fn ak_vk_cut_geometry(scene: &mut AkVkScene, world: &AkWorld, cache: &mut AkVkMeshCache, reuse: Bool) -> Bool {
        if !reuse {
            cache.cut_session = world.grains.rubble.session;
            resize(&mut cache.cuts,0);
            if len(&scene.cut_draws) != 0 {
                resize(&mut cache.cuts,len(&world.broken));
                for i in 0..len(&cache.cuts) { cache.cuts[i] = zero<AkVkCutRange>(); }
            }
        }
        for i in 0..len(&scene.cut_draws) {
            let item: AkVkCutDraw = scene.cut_draws[i];
            let k: USize = item.index;
            if !reuse {
                let d: &AkBreakView = &world.broken[k];
                let r: AkGpuRange = ak_gpu_copy_mesh(&mut scene.vertices,&mut scene.indices,&d.mesh,&mut scene.index_type);
                if r.count == 0 { return false; }
                cache.cuts[k] = AkVkCutRange(d.revision,d.owner,r);
            } else { scene.cut_reused = scene.cut_reused+1; }
            let range_: AkGpuRange = cache.cuts[k].range_;
            scene.draws[item.draw].first = range_.first;
            scene.draws[item.draw].base = range_.base;
        }
        return true;
    }

    fn ak_vk_cut_instances(scene: &mut AkVkScene) -> Unit {
        if len(&scene.cut_draws) == 0 { return; }
        let base: USize = len(&scene.gpu.words);
        resize(&mut scene.gpu.words,base+len(&scene.cut_draws)*17);
        for i in 0..len(&scene.cut_draws) {
            let row: USize = base+i*17;
            let item: AkVkCutDraw = scene.cut_draws[i];
            scene.draws[item.draw].gpu.visible = row;
            scene.gpu.words[row] = cast<U32>(row+1);
            simd_store(&mut scene.gpu.words,row+1,ak_gpu_object_words(item.object));
        }
    }

    fn ak_vk_gpu_pack(scene: &mut AkVkScene, collector: &mut AkGpuCollector, camera: AkRasterCamera, world: &AkWorld,
        library: &AkMeshLibrary, lights: &Buffer<AkRasterLight>, cache: &mut AkVkMeshCache) -> AkVkStatus {
        if collector.groups > 4194304 { return AkVkStatus(-1003,"Vulkan indirect batch count"); }
        let mut words: USize = ak_vk_packet_words(&*collector,library);
        if words == 0 { return AkVkStatus(-1003,"Vulkan packet size"); }
        if cache.mesh_grass && !library.policy.no_clusters && !library.policy.single_draw {
            for i in 0..len(&collector.buckets) {
                let bucket: &AkGpuBucket = &collector.buckets[i];
                let mesh: &AkMesh = &library.meshes[bucket.binding.mesh];
                if !mesh.canopy.ground_cover { continue; }
                let chunks: USize = (len(&bucket.objects)+2047)/2048;
                let extra: USize = 3*chunks*len(&mesh.canopy.meadow);
                if extra <= 268435455-words { words = words+extra; }
                if bucket.next != 0 { continue; }
                for j in 0..len(&cache.plants) {
                    if cache.plants[j].key != mesh.canopy.key { continue; }
                    let span: USize = len(&cache.plants[j].blocks);
                    if span <= 268435455-words { words = words+span; }
                    break;
                }
            }
        }
        // Direct meshes occupy a changing prefix in each array. Keep the
        // suffix at its original offsets even when a direct mesh disappears.
        let direct_v: USize = len(&scene.vertices);
        let direct_i: USize = len(&scene.indices);
        // Padding a 16-bit prefix must not overwrite the first resident index.
        if scene.keep_meshes && direct_i%2 != 0 { scene.index_type = 1; }
        let mut reuse: Bool = scene.keep_meshes && direct_v <= cache.direct_vertices && direct_i <= cache.direct_indices &&
            scene.rubble == cache.rubble && scene.index_type <= cache.index_type && ak_vk_mesh_reusable(&*cache,&*collector,library,scene.particle_quad) &&
            ak_vk_cut_reusable(&*scene,world,&*cache);
        cache.next_terrain = library.terrain_epoch;
        if scene.keep_meshes && !ak_vk_tile_prefix(scene,collector,library,cache,&mut reuse) {
            return AkVkStatus(-1003,"Vulkan tiled terrain range");
        }
        if !ak_vk_cut_geometry(scene,world,cache,reuse) { return AkVkStatus(-1003,"Vulkan fracture geometry range"); }
        let header: USize = 6352+collector.groups*16;
        let grass_path: Bool = cache.mesh_grass && !library.policy.no_clusters && !library.policy.single_draw;
        let hot: Bool = reuse && ak_vk_prefix_match(&*cache,library,header,grass_path);
        // Account for the shared height/paint grid, optional Hi-Z scratch
        // and the tail appended after the indirect table. resize() otherwise
        // reallocates the entire visibility packet for each small extension.
        // The emit map needs at most one word per job. Reserve it
        // separately so this optional optimization never rejects a valid scene.
        let mut extra: USize = 4096+len(&library.programs)+words/25;
        if !library.policy.no_hiz { extra = extra+16321; }
        for i in 0..len(&collector.buckets) {
            if library.meshes[collector.buckets[i].binding.mesh].canopy.ground_cover {
                for j in 0..len(&world.entities) {
                    let t: &AkTerrain = &world.entities[j].terrain;
                    if t.cells != 0 && ak_terrain_valid(t.cells,t.span) && len(&t.heights) == (t.cells+1)*(t.cells+1) {
                        extra = extra+5+2*len(&t.heights); break;
                    }
                }
                break;
            }
        }
        if extra <= 268435455-words { words = words+extra; }
        cache.host.header = header;
        cache.host.grass = grass_path;
        cache.host.rigid = ak_vk_rigid_pages(library);
        if hot {
            scene.gpu.words = ak_vk_take_words(&mut cache.host);
            resize(&mut scene.gpu.words,cache.host.end);
            let clear: Simd<U32,16> = simd_splat(U32(0));
            for i in 0..(header/16) { simd_store(&mut scene.gpu.words,i*16,clear); }
            ak_gpu_header(&mut scene.gpu,collector.groups,camera);
        } else {
            if len(&cache.host.words) != 0 && cache.host.reserve >= words && cache.host.reserve <= words*3 {
                scene.gpu.words = ak_vk_take_words(&mut cache.host);
                resize(&mut scene.gpu.words,0);
            } else {
                cache.host.words = buffer<U32>(0);
                cache.host.reserve = words;
                scene.gpu.words = buffer<U32>(words);
            }
            ak_gpu_begin(&mut scene.gpu,collector.groups,camera);
        }
        let mut meadow: USize = 0;
        if library.policy.rays != 0 {
            resize(&mut collector.palettes,len(&collector.poses));
            collector.resident = scene.keep_meshes;
        }
        cache.ready = false;
        if reuse {
            scene.resident_vertices = cache.vertices-len(&scene.vertices);
            scene.resident_indices = cache.indices-len(&scene.indices);
            scene.index_type = cache.index_type;
            for i in 0..len(&cache.slots) {
                let index: USize = cache.slots[i];
                if len(&library.meshes[index].tiles.nodes) != 0 && collector.geometry[index].levels != 0 {
                    cache.ranges[index] = collector.geometry[index];
                }
                collector.geometry[index].levels = cache.ranges[index].levels;
                collector.geometry[index].ranges = cache.ranges[index].ranges;
            }
        } else { ak_vk_reserve_geometry(scene,&*collector,library); }
        let mut pine: AkGpuRange = zero<AkGpuRange>();
        if library.pine_enabled {
            for i in 0..len(&collector.buckets) {
                if collector.buckets[i].binding.mesh != 9 { continue; }
                // Place the shared table immediately after visibility metadata.
                let at: USize = header;
                if hot {
                    ak_vk_span(scene,at+1,len(&cache.atlas),9,1,cache.pine_key);
                    scene.host_reused = scene.host_reused+len(&cache.atlas);
                    pine = AkGpuRange(0,6,0);
                    break;
                }
                if len(&cache.atlas) == 0 || cache.generation != library.generation || cache.epoch != ak_vk_static_epoch(library) {
                    // A ring shift changes the terrain epoch, not the pine.
                    let data_: Buffer<U32> = ak_oct_input(&library.meshes[9]);
                    let key: U64 = ak_oct_key(&data_);
                    if len(&cache.atlas) == 0 || cache.pine_key != key {
                        cache.atlas = ak_oct_atlas(&library.meshes[9]);
                        cache.pine_key = key;
                    }
                }
                resize(&mut scene.gpu.words,at+1+len(&cache.atlas));
                scene.gpu.words[at] = cast<U32>(len(&cache.atlas));
                ak_vk_plant_copy(&mut scene.gpu.words,at+1,slice(&cache.atlas,0,len(&cache.atlas)));
                ak_vk_span(scene,at+1,len(&cache.atlas),9,1,cache.pine_key);
                pine = AkGpuRange(cast<U32>(len(&scene.indices)),6,cast<I32>(len(&scene.vertices)));
                if reuse { break; }
                for k in 0..4 {
                    let u: F32 = cast<F32>(k%2); let v: F32 = cast<F32>(k/2);
                    push(&mut scene.vertices,AkVkVertex(AkVec3(5.76*u-2.88,5.76*v-0.44,0.0),AkVec3(0.0,1.0,0.0),u+2.0,v));
                }
                let ids: Array<U32,6> = array<Array<U32,6>>(0,2,1,1,2,3);
                for k in 0..6 { push(&mut scene.indices,ids[k]); }
                break;
            }
        }
        if !ak_vk_plant_pages(scene,collector,library,cache,world.weather,hot) {
            return AkVkStatus(-1003,"Vulkan plant descriptor");
        }
        if !library.policy.no_shadows { ak_vk_sun(library,cache.ray_shadows,scene,collector,camera,lights); }
        let mut group: USize = 0;
        let mut stream: AkGpuStream = zero<AkGpuStream>();
        let mut depth_draw: USize = 0;
        let mut runs: Buffer<AkVkTerrainRun> = buffer<AkVkTerrainRun>(0);
        let mut terrain: Buffer<AkTerrainChoice> = buffer<AkTerrainChoice>(0);
        for i in 0..len(&collector.buckets) {
            let bucket: &mut AkGpuBucket = &mut collector.buckets[i];
            let index: USize = bucket.binding.mesh;
            let material: USize = bucket.binding.material;
            let mesh: &AkMesh = &library.meshes[index];
            let mut geometry: AkGpuGeometry = collector.geometry[index];
            if geometry.levels == 0 {
                geometry.levels = 1;
                geometry.ranges[0] = ak_gpu_copy_mesh(&mut scene.vertices,&mut scene.indices,mesh,&mut scene.index_type);
                if geometry.ranges[0].count == 0 { return AkVkStatus(-1003,"Vulkan geometry range"); }
                if index >= 4 && index <= 6 {
                    for lod in 1..3 {
                        let coarse: AkMesh = ak_mesh_detail(cast<U32>(index),lod);
                        geometry.ranges[lod] = ak_gpu_copy_mesh(&mut scene.vertices,&mut scene.indices,&coarse,&mut scene.index_type);
                        if geometry.ranges[lod].count == 0 { return AkVkStatus(-1003,"Vulkan LOD range"); }
                    }
                    geometry.levels = 3;
                } else {
                    for lod in 0..len(&mesh.levels) {
                        let level: &AkMeshLod = &mesh.levels[lod];
                        let start: USize = len(&scene.indices);
                        if (lod >= 2 && mesh.canopy.key == 0 && len(&mesh.patches) == 0) || len(&level.indices) > USize(4294967295)-start { break; }
                        resize(&mut scene.indices,start+len(&level.indices));
                        // Imported levels can reference vertices past the entire base mesh.
                        ak_gpu_copy_indices(&mut scene.indices,start,&level.indices,&mut scene.index_type);
                        geometry.ranges[lod+1] = AkGpuRange(cast<U32>(start),cast<U32>(len(&level.indices)),geometry.ranges[0].base);
                        geometry.levels = lod+2;
                    }
                }
                if len(&mesh.relief.indices) != 0 && !ak_vk_relief_upload(scene,&mut geometry,mesh) {
                    return AkVkStatus(-1003,"Vulkan terrain detail range");
                }
                if mesh.canopy.key != 0 || ak_vk_rigid_card_mesh(index,mesh) {
                    // Optional cluster indices follow all authored LODs. Keep the
                    // billboard last so the vertex shader can identify it by ID.
                    let nv: USize = len(&scene.vertices);
                    let ni: USize = len(&scene.indices);
                    if nv+len(&mesh.canopy.splats)+4 > 2147483647 || ni+len(&mesh.canopy.reduced)+6 > 4294967295 {
                        return AkVkStatus(-1003,"Vulkan canopy range");
                    }
                    resize(&mut scene.vertices,nv+len(&mesh.canopy.splats));
                    for k in 0..len(&mesh.canopy.splats) {
                        let v: AkMeshVertex = mesh.canopy.splats[k].point;
                        scene.vertices[nv+k] = AkVkVertex(v.position,v.normal,v.u,v.v);
                    }
                    resize(&mut scene.indices,ni+len(&mesh.canopy.reduced));
                    ak_gpu_copy_indices(&mut scene.indices,ni,&mesh.canopy.reduced,&mut scene.index_type);
                    geometry.ranges[geometry.levels] = AkGpuRange(cast<U32>(len(&scene.indices)),6,cast<I32>(len(&scene.vertices)));
                    let span: F32 = ak_oct_span(mesh);
                    for k in 0..4 {
                        let u: F32 = cast<F32>(k%2); let v: F32 = cast<F32>(k/2);
                        push(&mut scene.vertices,AkVkVertex(AkVec3(span*(u-0.5),span*(v-0.5),0.0),AkVec3(0.0,1.0,0.0),u+2.0,v));
                    }
                    let ids: Array<U32,6> = array<Array<U32,6>>(0,2,1,1,2,3);
                    for k in 0..6 { push(&mut scene.indices,ids[k]); }
                }
                collector.geometry[index] = geometry;
            }
            // Skin and morph offsets belong to this frame even when the data is resident.
            if geometry.skin == 0 && len(&mesh.rig.weights) != 0 {
                let rig_start: USize = len(&scene.gpu.words);
                if len(&mesh.rig.morph.deltas) != 0 {
                    geometry.morph = ak_gpu_shapes(&mut scene.gpu.words,&mesh.rig);
                    if geometry.morph == 0 { return AkVkStatus(-1003,"Vulkan morph storage"); }
                }
                geometry.sets = 1;
                if len(&mesh.rig.extra) != 0 { geometry.sets = 2; }
                geometry.skin = ak_gpu_weights(&mut scene.gpu.words,&mesh.rig,geometry.sets);
                if geometry.skin == 0 { return AkVkStatus(-1003,"Vulkan skin weights"); }
                let rig_words: USize = len(&scene.gpu.words)-rig_start;
                ak_vk_span(scene,rig_start,rig_words,index,2,ak_vk_static_epoch(library));
                collector.geometry[index] = geometry;
            }
            if len(&mesh.patches) != 0 {
                let n: USize = len(&bucket.objects);
                let objects: USize = len(&scene.gpu.words);
                let choices: USize = objects+n*16;
                if choices+n > 268435455 { return AkVkStatus(-1003,"Vulkan terrain objects"); }
                resize(&mut scene.gpu.words,choices+n);
                for k in 0..n { ak_gpu_write_object(&mut scene.gpu.words,objects+16*k,bucket.objects[k]); }
                ak_vk_span(scene,objects,n*16,index,0,0);
                group = ak_gpu_tiles(&mut scene.gpu,group,objects,n,choices,mesh,index,1,1,0,0.0);
                for k in 0..n {
                    if !ak_vk_terrain_draw(scene,&mut stream,mesh,geometry,bucket.objects[k],objects+k*16,choices+k,
                        library.materials[material],material,camera,!library.policy.no_hiz,!cache.ray_shadows && !library.policy.no_shadows,
                        library.policy,&mut runs,cache.height,cache.quality,&mut terrain) {
                        return AkVkStatus(-1003,"Vulkan terrain range");
                    }
                }
                depth_draw = 0;
                continue;
            }
            let sections: Bool = material == 0 && len(&mesh.ranges) != 0;
            let mut parts: USize = 1;
            if sections { parts = len(&mesh.ranges); }
            let mut mode: U32 = 1;
            if len(&mesh.rig.weights) != 0 { mode = 0; }
            else if library.materials[material].effect != 0 { mode = 2; }
            else if sections {
                for j in 0..parts { if library.materials[mesh.ranges[j].material].effect != 0 { mode = 2; } }
            }
            if index == 9 && pine.count == 6 && !sections && library.materials[material].effect == 2 &&
                library.materials[material].texture.index == 0 && library.materials[material].shader == 0 {
                geometry.ranges[2] = pine;
                mode = 3;
            }
            if mesh.canopy.key != 0 {
                if geometry.canopy == 0 { return AkVkStatus(-1003,"Vulkan plant layout"); }
                scene.gpu.words[geometry.canopy+1] = cast<U32>(geometry.ranges[0].base);
                if mesh.canopy.ground_cover {
                    if meadow == 0 {
                        meadow = ak_meadow_grid(world,&mut scene.gpu.words);
                        let grid: USize = len(&scene.gpu.words)-meadow;
                        if meadow != 0 { ak_vk_span(scene,meadow,grid,index,4,0); }
                    }
                    if meadow == 0 { return AkVkStatus(-1003,"Meadow needs a terrain"); }
                    scene.gpu.words[geometry.canopy+13] = cast<U32>(meadow);
                }
                mode = 4;
                if sections && scene.gpu.words[geometry.canopy] != 0 { geometry.levels = geometry.levels+1; }
            }
            let budget: F32 = ak_vk_lod_budget(library.policy,0);
            let cards: Bool = mode == 1 && sections && geometry.canopy != 0 && geometry.levels <= 3 &&
                geometry.ranges[geometry.levels].count == 6 && !library.policy.no_clusters &&
                library.policy.visibility != 1 && library.policy.rays == 0 && budget > 0.0 && cache.height != 0;
            let mut choice_mode: U32 = mode;
            if cards { geometry.levels = geometry.levels+1; choice_mode = 5; }
            let grass: Bool = index == 8 && mode == 2 && !sections && !library.policy.no_clusters &&
                len(&bucket.objects) >= 128 && library.materials[material].effect == 1 &&
                library.materials[material].shader == 0 && library.materials[material].texture.index == 0;
            // Reuse the stable four-pass Morton sort for tree stands and
            // repeated rigid imports. Each 64-lane tile owns conservative bounds.
            let mut ground_cover: Bool = false;
            if mode == 2 && index >= 10 {
                for k in 0..6 {
                    if library.ground.cover_assets[k].mesh == index { ground_cover = true; break; }
                }
            }
            let forest: Bool = !library.policy.no_clusters && (!sections || mode == 4) && len(&bucket.objects) >= 32 &&
                (mode == 4 || ground_cover || (index == 9 && mode >= 2) || (index >= 10 && mode == 1)) &&
                !ak_material_blends(library.materials[material].surface);
            if grass || forest {
                if i >= len(&cache.grass) { resize(&mut cache.grass,i+1); }
                ak_grass_order(&mut cache.grass[i],&*bucket,mesh.bounds,camera.position);
                if library.policy.rays != 0 && (index == 8 || index == 9) && len(&bucket.objects) >= 96 {
                    resize(&mut bucket.ray_order,len(&bucket.objects));
                    for k in 0..len(&bucket.ray_order) { bucket.ray_order[k] = cache.grass[i].order[k]; }
                }
                ak_grass_bounds(&mut scene.gpu,&cache.grass[i],group,camera);
            }
            let seed: Bool = !library.policy.no_hiz && mode == 1 && parts == 1 && (geometry.levels == 1 || index >= 10);
            let distant: Bool = library.policy.shadow_range > 84.0 && scene.gpu.shadow != 0 && mode == 1;
            let extent: F32 = ak_sun_extent(library.policy.shadow_range);
            let mut first: USize = 0;
            while first < len(&bucket.objects) {
                let start_far: USize = len(&scene.sun.distant);
                let mut count: USize = len(&bucket.objects)-first;
                if count > 2048 && (!grass || geometry.levels != 1) { count = 2048; }
                let mut caster: USize = len(&scene.draws);
                if !sections && depth_draw != 0 &&
                    ak_vk_shadow_compatible(scene.draws[depth_draw-1],geometry.ranges[0],library.materials[material],material) {
                    caster = depth_draw-1;
                } else {
                    depth_draw = caster+1;
                    if sections { depth_draw = 0; }
                }
                let mut largest: F32 = 0.0;
                let mut cover: F32 = 0.0;
                let objects: USize = len(&scene.gpu.words);
                if objects > 268435455 { return AkVkStatus(-1003,"Vulkan instance storage"); }
                resize(&mut scene.gpu.words,objects+count*16);
                let cpu_pack: Bool = library.policy.visibility == 1;
                let mut packed: Bool = false;
                if cpu_pack && count >= 512 {
                    if grass || forest {
                        packed = ak_gpu_pack_parallel(&mut scene.gpu.words,&mut cache.pack_offsets,objects,count,
                            &bucket.objects,&cache.grass[i].order,first,true,&library.workers,&mut scene.jobs);
                    } else {
                        packed = ak_gpu_pack_parallel(&mut scene.gpu.words,&mut cache.pack_offsets,objects,count,
                            &bucket.objects,&bucket.ray_order,first,false,&library.workers,&mut scene.jobs);
                    }
                }
                for k in 0..count {
                    let mut row: USize = first+k;
                    if grass || forest { row = cache.grass[i].order[row]; }
                    let item: AkGpuObject = bucket.objects[row];
                    largest = ak_geo_max_scalar(largest,ak_geo_max_scalar(abs(item.scale.x),ak_geo_max_scalar(abs(item.scale.y),abs(item.scale.z))));
                    if !packed {
                        simd_store(&mut scene.gpu.words,objects+k*16,ak_gpu_object_words(item));
                    }
                    if cards || (mode == 4 && !mesh.canopy.ground_cover) {
                        let p: AkVec3 = item.center;
                        let z: F32 = p.z-item.radius;
                        if z <= camera.near || camera.tangent_y <= 0.0 { cover = 1000.0; }
                        else {
                            let axis: F32 = (sqrt(p.x*p.x+p.y*p.y)+item.radius)/z;
                            let projection: F32 = sqrt(1.0+axis*axis)/(camera.tangent_y*z);
                            if cards {
                                if !item.moving && !item.bent && item.pose == 0 && item.scale.x > 0.0001 &&
                                    abs(item.scale.x-item.scale.y) < 0.025*item.scale.x &&
                                    abs(item.scale.x-item.scale.z) < 0.025*item.scale.x &&
                                    item.radius*1.05*cast<F32>(cache.height)*projection <= ak_geo_min_scalar(22.0,budget*12.0) {
                                    scene.gpu.words[objects+k*16+15] = U32(0x80000000) | cast<U32>(geometry.canopy);
                                }
                            } else {
                                cover = ak_geo_max_scalar(cover,0.5*mesh.canopy.height*largest*projection);
                            }
                        }
                    }
                    if mode == 4 {
                        scene.gpu.words[objects+k*16+15] = U32(0x80000000) | cast<U32>(geometry.canopy);
                        if !library.policy.no_clusters && sections {
                            scene.gpu.words[objects+k*16+11] = scene.gpu.words[objects+k*16+11] | U32(2);
                        }
                    }
                    if item.pose != 0 && !ak_gpu_palette(&mut scene.gpu.words,objects+k*16,geometry,&collector.poses[item.pose-1]) {
                        return AkVkStatus(-1003,"Vulkan joint palette");
                    }
                    if item.pose != 0 && item.pose <= len(&collector.palettes) {
                        collector.palettes[item.pose-1] = scene.gpu.words[objects+k*16+15];
                    }
                    let local_: Bool = len(&scene.lamps.faces) != 0;
                    if !mesh.canopy.ground_cover && !cache.ray_shadows && (scene.gpu.shadow != 0 || local_) {
                        ak_vk_sun_object(&mut scene.sun,item,camera,mode,objects+k*16,caster,parts,local_);
                    }
                    // Batch rigid casters by mesh. Skip sub-texel objects and
                    // keep animated foliage out of the long-lived depth cache.
                    if distant {
                        let d: F32 = ak_geo_max_scalar(abs(ak_geo_dot(scene.sun.x,item.center)),abs(ak_geo_dot(scene.sun.y,item.center)));
                        if d+item.radius > 84.0 && d <= extent+item.radius && item.radius >= d*0.0015 {
                            push(&mut scene.sun.distant,cast<U32>(objects+k*16));
                            scene.sun.ridge_key = ak_sun_mix(scene.sun.ridge_key,item.stamp);
                        }
                    }
                    if seed && (!cards || scene.gpu.words[objects+k*16+15] == 0) {
                        let mut slot: USize = material;
                        if sections { slot = mesh.ranges[0].material; }
                        ak_gpu_seed(&mut scene.gpu,item,objects+k*16,camera,geometry.ranges[0],slot);
                    }
                }
                ak_vk_span(scene,objects,count*16,index,0,0);
                let choices: USize = len(&scene.gpu.words);
                // Two U32 masks per 64 plants and real LOD. All sections consume
                // the same ordered lanes, including the final partial group.
                let mut stride: USize = 0;
                let mut scratch: USize = count;
                if (grass || forest) && mode >= 2 && geometry.levels <= 9 {
                    stride = ((count+63)/64)*2;
                    scratch = stride*geometry.levels;
                    scene.gpu.mask_groups = scene.gpu.mask_groups+stride/2;
                    scene.gpu.mask_words = scene.gpu.mask_words+scratch;
                }
                resize(&mut scene.gpu.words,choices+scratch);
                group = ak_gpu_tiles(&mut scene.gpu,group,objects,count,choices,mesh,index,geometry.levels,choice_mode,stride,largest);
                // Levels finer than every projected crown need just a single
                // fallback command. Keep all choices valid across camera cuts.
                let mut finest: USize = 0;
                if mode == 4 && !mesh.canopy.ground_cover && budget > 0.0 {
                    for l in 1..len(&mesh.levels)+1 {
                        if l < 8 && cover*1.84 <= mesh.canopy.below[l] { finest = l; }
                    }
                }
                // Cull fills every choice or bit plane, including rejected tiles.
                // Emit overwrites every command and the live prefix of each list.
                let mut output: USize = choices;
                let mut cursor: USize = 0;
                for j in 0..parts {
                    let begin: USize = cursor;
                    let mut section: USize = len(&mesh.ranges);
                    let mut slot: USize = material;
                    if sections {
                        section = j; slot = mesh.ranges[j].material;
                        while cursor < len(&mesh.meshlets) && mesh.meshlets[cursor].section == j { cursor = cursor+1; }
                    } else { cursor = len(&mesh.meshlets); }
                    let range: AkGpuRange = ak_gpu_section(geometry,mesh,section,0);
                    let split: Bool = mode == 1 && !library.policy.no_clusters;
                    let mut gpu: AkGpuCall = zero<AkGpuCall>();
                    if mode == 4 && !library.policy.no_clusters && sections && !ak_material_blends(library.materials[slot].surface) {
                        if mesh.canopy.ground_cover {
                            gpu = ak_gpu_meadow_emit(&mut scene.gpu,&mut stream,mesh,geometry,section,objects,count,choices,stride);
                        } else {
                            gpu = ak_gpu_crown_emit_from(&mut scene.gpu,&mut stream,mesh,geometry,section,objects,count,choices,stride,finest);
                        }
                    }
                    if gpu.command == 0 {
                        gpu = ak_gpu_emit(&mut scene.gpu,&mut stream,mesh,geometry,section,begin,cursor,split,objects,count,choices,stride);
                    }
                    if gpu.command == 0 { return AkVkStatus(-1003,"Vulkan indirect storage"); }
                    if gpu.mesh_commands != 0 {
                        // Meadow mesh groups have host-authored X and Z dimensions.
                        ak_vk_device_span(scene,output,gpu.mesh_commands);
                        output = len(&scene.gpu.words);
                    }
                    if mode != 0 && !mesh.canopy.ground_cover && geometry.levels > 1 && !library.policy.no_shadows {
                        let id: USize = caster+j;
                        if id >= len(&scene.sun.levels) { resize(&mut scene.sun.levels,id+1); }
                        for l in 1..geometry.levels {
                            // Shadow maps never use camera-facing geometry.
                            if cards && l > len(&mesh.levels) { break; }
                            if mode == 4 {
                                if l > len(&mesh.levels) || l > 5 { break; }
                            } else if l > 2 || (l == 2 && mode == 3) { break; }
                            let lod: AkGpuRange = ak_gpu_section(geometry,mesh,section,l);
                            let mut err: F32 = ak_gpu_lod_error(mesh,index,l)*largest;
                            if mode == 4 && range.count > 18000 {
                                // Dense leaf layers overlap. Choose the light-space LOD
                                // per shadow texel, independently of the camera's LOD.
                                let radii: Array<F32,5> = array<Array<F32,5>>(0.00088,0.0025,0.0065,0.013,0.028);
                                err = mesh.canopy.height*largest*radii[l-1];
                            }
                            if lod.count >= range.count || err <= 0.0 { continue; }
                            let old: F32 = scene.sun.levels[id].errors[l-1];
                            scene.sun.levels[id].ranges[l-1] = lod;
                            scene.sun.levels[id].errors[l-1] = ak_geo_max_scalar(old,err);
                        }
                    }
                    push(&mut scene.draws,AkVkDraw(range.first,range.count,range.base,library.materials[slot],gpu,slot));
                    if len(&scene.sun.distant) > start_far && !ak_material_blends(library.materials[slot].surface) {
                        push(&mut scene.sun.ridge,AkHorizonDraw(scene.draws[len(&scene.draws)-1],start_far,len(&scene.sun.distant)-start_far));
                    }
                }
                let output_end: USize = len(&scene.gpu.words);
                ak_vk_device_span(scene,output,output_end);
                first = first+count;
            }
        }
        if scene.keep_meshes && !reuse {
            cache.generation = library.generation; cache.epoch = ak_vk_static_epoch(library);
            cache.pine = library.pine_enabled;
            cache.particles = scene.particle_quad; cache.rubble = scene.rubble;
            if scene.rubble { ak_vk_rubble_mesh(scene); }
            // The forward shader reads only UVs from this quad. Compute supplies positions and colors.
            if scene.particle_quad {
                if len(&scene.vertices) > 2147483643 || len(&scene.indices) > 4294967289 {
                    return AkVkStatus(-1003,"Vulkan particle range");
                }
                ak_vk_vfx_quad(scene,zero<AkVec3>(),zero<AkVec3>());
            }
            cache.vertices = len(&scene.vertices); cache.indices = len(&scene.indices); cache.index_type = scene.index_type;
            cache.direct_vertices = direct_v; cache.direct_indices = direct_i;
            resize(&mut cache.ranges,len(&collector.geometry));
            resize(&mut cache.slots,len(&collector.buckets));
            for i in 0..len(&collector.buckets) {
                let index: USize = collector.buckets[i].binding.mesh;
                cache.slots[i] = index; cache.ranges[index] = collector.geometry[index];
            }
        }
        collector.terrain = move terrain;
        ak_light_packet(&mut scene.gpu,&scene.lamps,library.policy,camera.view);
        scene.gpu.words[6288] = cast<U32>(len(&scene.gpu.words));
        scene.gpu.words[6289] = bits(cast<F32>(library.canvas_time-floor(library.canvas_time/65536.0)*65536.0));
        for i in 0..len(&library.programs) { push(&mut scene.gpu.words,library.programs[i]); }
        if group != collector.groups || !ak_gpu_finish_frame(&mut scene.gpu,&stream,camera,library.policy,
            &library.workers,&mut cache.pack_offsets,&mut scene.jobs,&mut cache.pack_trial) {
            return AkVkStatus(-1003,"Vulkan visibility storage");
        }
        scene.gpu.words[29] = cast<U32>(group);
        // The descriptor table is read-only. Counters and indirect commands
        // referenced by its rows must still be reset on every submission.
        let table: USize = cast<USize>(scene.gpu.words[3114]);
        let jobs: USize = scene.gpu.emits;
        let schedule: USize = scene.gpu.emit_map;
        let dispatches: USize = scene.gpu.emit_groups;
        ak_vk_span(scene,table,jobs*20,0,4,0);
        // The depth pyramid is generated by the seed pass. Its following
        // terrain counters still need a fresh zero on every submission.
        if len(&scene.gpu.seeds) != 0 {
            let depth_end: USize = scene.gpu.terrain_metrics;
            ak_vk_device_span(scene,table+jobs*20,depth_end);
        }
        if schedule != 0 { ak_vk_span(scene,schedule,dispatches,0,4,0); }
        // Only the opaque pass consumes these spans. Every command (including
        // firstInstance) is regenerated by emit before the in-place scan.
        scene.gpu.compact_first = len(&scene.gpu.words);
        scene.gpu.compactions = 0;
        if !scene.gpu.single_draw && scene.gpu.emits != 0 {
            for i in 0..len(&scene.draws) {
                let gpu: AkGpuCall = scene.draws[i].gpu;
                if gpu.command == 0 || gpu.mesh_commands != 0 || gpu.commands < 8 || gpu.commands > 2048 ||
                    ak_material_blends(scene.draws[i].material.surface) { continue; }
                let slot: USize = len(&scene.gpu.words);
                if slot > 268435452 { break; }
                push(&mut scene.gpu.words,cast<U32>(gpu.command));
                push(&mut scene.gpu.words,cast<U32>(gpu.commands));
                push(&mut scene.gpu.words,U32(0));
                scene.draws[i].gpu.count_slot = slot+2;
                scene.gpu.compactions = scene.gpu.compactions+1;
            }
        }
        return ak_vk_ok();
    }

    fn ak_vk_particle_vertex(b: AkBillboard, c: F32, s: F32, u: F32, v: F32, opacity: F32) -> AkVkVertex {
        let mut x: F32 = u*2.0-1.0;
        if b.flame { x = x*0.68; }
        let y: F32 = 1.0-v*2.0;
        let point: AkVec3 = AkVec3(b.center.x+c*x-s*y,b.center.y+s*x+c*y,b.center.z);
        if b.flame { return AkVkVertex(point,b.color,2.5+0.5*x,opacity+v); }
        return AkVkVertex(point,b.color,u,opacity+v);
    }

    fn ak_vk_particles(scene: &mut AkVkScene, items: &Buffer<AkBillboard>, library: &AkMeshLibrary) -> Bool {
        let base: USize = len(&scene.vertices);
        let start: USize = len(&scene.indices);
        let n: USize = len(items);
        if n*4 > USize(2147483647)-base || n*6 > USize(4294967295)-start { return false; }
        resize(&mut scene.vertices,base+n*4);
        resize(&mut scene.indices,start+n*6);
        let mut first: USize = 0;
        for i in 0..n {
            let b: AkBillboard = items[i];
            if i == 0 || items[first].material != b.material || items[first].additive != b.additive || i-first >= 256 {
                first = i;
                let mut m: AkMeshMaterial = library.materials[b.material];
                m.effect = 0;
                if b.additive { m.effect = 1; }
                m.surface.particle = true;
                m.surface.blend = true;
                m.surface.opacity = 1.0;
                push(&mut scene.draws,AkVkDraw(cast<U32>(start+6*i),0,cast<I32>(base+4*i),m,zero<AkGpuCall>(),b.material));
            }
            let at: USize = len(&scene.draws)-1;
            scene.draws[at].count = scene.draws[at].count+6;
            let c: F32 = b.half*cos(b.angle);
            let s: F32 = b.half*sin(b.angle);
            let opacity: F32 = floor(b.alpha*255.0+0.5)*2.0;
            let vertex: USize = base+i*4;
            scene.vertices[vertex] = ak_vk_particle_vertex(b,c,s,0.0,0.0,opacity);
            scene.vertices[vertex+1] = ak_vk_particle_vertex(b,c,s,1.0,0.0,opacity);
            scene.vertices[vertex+2] = ak_vk_particle_vertex(b,c,s,1.0,1.0,opacity);
            scene.vertices[vertex+3] = ak_vk_particle_vertex(b,c,s,0.0,1.0,opacity);
            let index: U32 = cast<U32>((i-first)*4);
            let offset: USize = start+i*6;
            scene.indices[offset] = index;
            scene.indices[offset+1] = index+1;
            scene.indices[offset+2] = index+2;
            scene.indices[offset+3] = index;
            scene.indices[offset+4] = index+2;
            scene.indices[offset+5] = index+3;
        }
        return true;
    }

    fn ak_vk_decals(scene: &mut AkVkScene, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        let batch: AkDecalSet = ak_decal_batch(world,lib,camera,false,true);
        if len(&batch.items) == 0 { return; }
        let start: USize = len(&scene.gpu.words);
        let items: USize = start+2+len(&batch.bins);
        resize(&mut scene.gpu.words,items+28*len(&batch.items));
        scene.gpu.words[6325] = cast<U32>(start);
        scene.gpu.words[start] = cast<U32>(batch.stride);
        scene.gpu.words[start+1] = cast<U32>(items);
        for i in 0..len(&batch.bins) { scene.gpu.words[start+2+i] = batch.bins[i]; }
        for i in 0..len(&batch.items) {
            let item: AkProjector = batch.items[i];
            let d: AkDecal = item.paint;
            let at: USize = items+28*i;
            ak_vk_shadow_row(&mut scene.gpu,at,item.center,item.half);
            ak_vk_shadow_row(&mut scene.gpu,at+4,item.x,cast<F32>(d.kind));
            ak_vk_shadow_row(&mut scene.gpu,at+8,item.y,d.cutoff);
            ak_vk_shadow_row(&mut scene.gpu,at+12,item.z,d.feather);
            ak_vk_shadow_row(&mut scene.gpu,at+16,d.color,d.opacity);
            ak_vk_shadow_row(&mut scene.gpu,at+20,AkVec3(d.glow,d.rough,d.metal),0.0);
            if item.texture == 0 { continue; }
            let mip: AkTextureLevel = lib.textures[item.texture].levels[item.level];
            scene.gpu.words[at+24] = cast<U32>(mip.width);
            scene.gpu.words[at+25] = cast<U32>(mip.height);
            for j in 0..i {
                if batch.items[j].texture == item.texture {
                    scene.gpu.words[at+23] = scene.gpu.words[items+28*j+23]; break;
                }
            }
            if scene.gpu.words[at+23] != 0 { continue; }
            let base: USize = len(&scene.gpu.words);
            scene.gpu.words[at+23] = cast<U32>(base);
            resize(&mut scene.gpu.words,base+mip.width*mip.height);
            for j in 0..mip.width*mip.height { scene.gpu.words[base+j] = lib.textures[item.texture].pixels[mip.offset+j]; }
        }
    }

    fn ak_vk_append_ribbons(draws: &mut Buffer<AkVkDraw>, vertices: &mut Buffer<AkVkVertex>, indices: &mut Buffer<U32>,
        world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        if len(&world.tracers) != 0 {
            let base: USize = len(&*vertices); let start: USize = len(&*indices);
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            m.surface.particle = true; m.surface.blend = true; m.effect = 2;
            push(draws,AkVkDraw(cast<U32>(start),cast<U32>(6*len(&world.tracers)),cast<I32>(base),m,zero<AkGpuCall>(),0));
            for i in 0..len(&world.tracers) {
                let quad: Array<AkRibbonVertex,4> = ak_tracer_quad(world.tracers[i],camera,false);
                for j in 0..4 {
                    let v: AkRibbonVertex = quad[j];
                    push(vertices,AkVkVertex(v.p,v.color,v.side,v.opacity));
                }
                let n: U32 = cast<U32>(i*4);
                push(indices,n); push(indices,n+1); push(indices,n+2);
                push(indices,n+2); push(indices,n+1); push(indices,n+3);
            }
        }
        let mut strip: AkRibbon = zero<AkRibbon>();
        for i in 0..len(&world.trails) {
            let e: &AkEntity = &world.entities[world.trails[i]];
            ak_ribbon(&mut strip,e,camera,lib.canvas_time,false);
            let n: USize = len(&strip.vertices);
            if n < 4 { continue; }
            let base: USize = len(&*vertices); let start: USize = len(&*indices);
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            m.surface.particle = true; m.surface.blend = true; m.effect = 1+e.trail.kind;
            push(draws,AkVkDraw(cast<U32>(start),cast<U32>((n-2)*3),cast<I32>(base),m,zero<AkGpuCall>(),0));
            for j in 0..n {
                let v: AkRibbonVertex = strip.vertices[j];
                push(vertices,AkVkVertex(v.p,v.color,v.side,v.opacity));
                if j < 2 { continue; }
                let index: U32 = cast<U32>(j);
                push(indices,index-2+index%2);
                push(indices,index-1-index%2);
                push(indices,index);
            }
        }
    }

    fn ak_vk_ribbons(scene: &mut AkVkScene, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        if len(&world.trails) == 0 && len(&world.tracers) == 0 { return; }
        if scene.keep_meshes {
            // Only this frame's trail strips change. They never enter the resident mesh ranges.
            ak_vk_append_ribbons(&mut scene.draws,&mut scene.ribbon_vertices,&mut scene.ribbon_indices,world,camera,lib);
        } else {
            ak_vk_append_ribbons(&mut scene.draws,&mut scene.vertices,&mut scene.indices,world,camera,lib);
        }
    }

    fn ak_vk_streamed_ribbon(scene: &AkVkScene, draw: AkVkDraw) -> Bool {
        return len(&scene.ribbon_indices) != 0 && draw.material.surface.particle &&
            draw.gpu.visible == 0 && draw.material.effect >= 2;
    }

    record AkVkEmitterRoute repr(C) { cpu: Bool; point: Bool; }

    // The compute shader sorts within an emitter. Keep cross-emitter and
    // transparent geometry ordering on the existing global billboard path.
    fn ak_vk_emitter_route(scene: &AkVkScene, world: &AkWorld, lib: &AkMeshLibrary) -> AkVkEmitterRoute {
        let count: USize = ak_raster_instance_count(world,&lib.selection);
        let mut point: Bool = false;
        let mut other: Bool = false;
        for row in 0..count {
            let slot: USize = cast<USize>(ak_raster_instance_id(world,&lib.selection,row))-1;
            let e: &AkEntity = &world.entities[slot];
            if e.emitter.mode == 0 || (e.components & U32(81)) != 17 || !ak_ecs_visible(e) ||
                slot >= len(&lib.bindings) || lib.bindings[slot].mesh == 0 { continue; }
            // Untextured and textured additive jobs need no inter-emitter alpha sort.
            if e.vfx.cpu == 0 && e.vfx.blend == 1 { continue; }
            if e.vfx.cpu != 0 || point { return AkVkEmitterRoute(true,false); }
            if e.vfx.shape != 0 { other = true; continue; }
            if other || len(&world.trails) != 0 || len(&world.tracers) != 0 { return AkVkEmitterRoute(true,false); }
            for i in 0..len(&scene.draws) {
                if ak_material_blends(scene.draws[i].material.surface) { return AkVkEmitterRoute(true,false); }
            }
            point = true;
        }
        return AkVkEmitterRoute(false,point);
    }

    fn ak_vk_vfx_pack(scene: &mut AkVkScene, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        ak_vk_vfx_jobs(scene,world,camera,lib,false);
    }

    // One 68-word job per emitter. Compute owns the tail of the device buffer.
    fn ak_vk_vfx_jobs(scene: &mut AkVkScene, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary, point: Bool) -> Unit {
        scene.fx_offset = len(&scene.gpu.words);
        let count: USize = ak_raster_instance_count(world,&lib.selection);
        for row in 0..count {
            let slot: USize = cast<USize>(ak_raster_instance_id(world,&lib.selection,row))-1;
            let entity: &AkEntity = &world.entities[slot];
            if (entity.vfx.shape == 0 && entity.vfx.blend != 1 && !point) || entity.vfx.cpu != 0 || entity.emitter.mode == 0 ||
                (entity.components & U32(81)) != 17 || !ak_ecs_visible(entity) ||
                slot >= len(&lib.bindings) || lib.bindings[slot].mesh == 0 { continue; }
            let span: AkParticleSpan = ak_vfx_span(entity,lib.canvas_time);
            if span.count == 0 { continue; }
            let mut n: USize = span.count;
            if n > 65536-scene.fx_particles { n = 65536-scene.fx_particles; }
            let e: AkEmitter = entity.emitter; let mut f: AkVfx = entity.vfx;
            if f.shape == 0 {
                // Shape 1 is a point with unit curves, no wind and no noise.
                f = ak_vfx_default();
                f.blend = entity.vfx.blend;
            }
            let t: AkEulerTransform = entity.transform.value;
            let p: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(ak_ecs_position(entity),camera.position,1024.0));
            let q: AkQuat = ak_geo_quat_multiply(camera.view,ak_transform_quat_from_euler(t.rotation));
            let scale: F32 = ak_geo_max_scalar(abs(t.scale.x),ak_geo_max_scalar(abs(t.scale.y),abs(t.scale.z)));
            if !ak_geo_vec_finite(p) || scale <= 0.000001 { continue; }
            let material: USize = lib.bindings[slot].material;
            let mut m: AkMeshMaterial = lib.materials[material];
            if material == 0 { m = ak_mesh_material(AkVec3(1.0,1.0,1.0)); }
            let at: USize = len(&scene.gpu.words);
            resize(&mut scene.gpu.words,at+68);
            scene.gpu.words[at] = cast<U32>(scene.fx_particles);
            scene.gpu.words[at+1] = cast<U32>(n);
            scene.gpu.words[at+2] = cast<U32>(span.first & U64(4294967295));
            scene.gpu.words[at+3] = cast<U32>(span.first >> 32);
            scene.gpu.words[at+4] = e.seed; scene.gpu.words[at+5] = e.mode;
            scene.gpu.words[at+6] = f.shape; scene.gpu.words[at+7] = f.blend;
            let mut age: F64 = span.time;
            if e.mode == 1 { age = age-cast<F64>(span.first)/cast<F64>(e.rate); }
            ak_vk_shadow_row(&mut scene.gpu,at+8,AkVec3(cast<F32>(age),e.rate,e.lifetime),e.speed);
            ak_vk_shadow_row(&mut scene.gpu,at+12,AkVec3(e.spread,e.drag,e.spin),e.opacity);
            ak_vk_shadow_row(&mut scene.gpu,at+16,e.acceleration,e.size);
            ak_vk_shadow_row(&mut scene.gpu,at+20,e.color,e.end_size);
            ak_vk_shadow_row(&mut scene.gpu,at+24,e.end_color,f.noise);
            ak_vk_shadow_row(&mut scene.gpu,at+28,f.extent,f.frequency);
            ak_vk_shadow_row(&mut scene.gpu,at+32,f.wind,0.0);
            ak_vk_shadow_row(&mut scene.gpu,at+36,p,scale);
            ak_vk_shadow_row(&mut scene.gpu,at+40,t.scale,0.0);
            ak_vk_shadow_row(&mut scene.gpu,at+44,AkVec3(q.x,q.y,q.z),q.w);
            ak_vk_shadow_row(&mut scene.gpu,at+48,m.diffuse,m.surface.opacity);
            ak_vk_shadow_row(&mut scene.gpu,at+52,m.surface.emission,0.0);
            for i in 0..12 { scene.gpu.words[at+56+i] = bits(f.curves[i]); }
            let mut base: USize = len(&scene.vertices); let mut start: USize = len(&scene.indices);
            if scene.keep_meshes { base = ak_vk_vertex_count(&*scene)-4; start = ak_vk_index_count(&*scene)-6; }
            m.surface.particle = true; m.surface.blend = true; m.surface.opacity = 1.0; m.effect = f.blend;
            push(&mut scene.draws,AkVkDraw(cast<U32>(start),6,cast<I32>(base),m,AkGpuCall(0,at,n,0,0,0,0),material));
            if !scene.keep_meshes { ak_vk_vfx_quad(scene,p,m.diffuse); }
            scene.fx_particles = scene.fx_particles+n; scene.fx_jobs = scene.fx_jobs+1;
            if scene.fx_particles == 65536 { break; }
        }
        scene.gpu.words[6326] = cast<U32>(scene.fx_particles);
    }

    fn ak_vk_rubble_face(scene: &mut AkVkScene, base: USize, a: AkVec3, b: AkVec3, c: AkVec3) -> Unit {
        let n: AkVec3 = ak_geo_normalize(ak_geo_cross(ak_geo_subtract(b,a),ak_geo_subtract(c,a)),AkVec3(0.0,1.0,0.0));
        let start: USize = len(&scene.vertices)-base;
        push(&mut scene.vertices,AkVkVertex(a,n,0.0,0.0)); push(&mut scene.vertices,AkVkVertex(b,n,1.0,0.0));
        push(&mut scene.vertices,AkVkVertex(c,n,0.0,1.0));
        for j in 0..3 { push(&mut scene.indices,cast<U32>(start+j)); }
    }

    fn ak_vk_rubble_mesh(scene: &mut AkVkScene) -> Unit {
        // Four uneven rings form a fractured core with two chipped rims. 64 triangles.
        let base: USize = len(&scene.vertices);
        let mut ring: Array<AkVec3,32> = zero<Array<AkVec3,32>>();
        for j in 0..4 {
            for k in 0..8 {
                let a: F32 = cast<F32>(k)*0.78539816;
                let mut y: F32 = -0.68+cast<F32>(j)*0.465;
                let mut radius: F32 = 1.0;
                if j == 0 { y = -0.98; radius = 0.72; }
                if j == 3 { y = 0.98; radius = 0.69; }
                let d: F32 = sin(cast<F32>(j*17+k*61))*0.085;
                ring[8*j+k] = AkVec3((radius+d)*cos(a),y+d,(radius-d)*sin(a));
            }
        }
        for k in 0..8 {
            let next: USize = (k+1)%8;
            ak_vk_rubble_face(scene,base,AkVec3(0.05,-1.02,0.0),ring[k],ring[next]);
            ak_vk_rubble_face(scene,base,AkVec3(-0.1,1.02,0.0),ring[24+next],ring[24+k]);
            for j in 0..3 {
                let a: USize = j*8+k; let b: USize = j*8+next;
                ak_vk_rubble_face(scene,base,ring[a],ring[a+8],ring[b]);
                ak_vk_rubble_face(scene,base,ring[b],ring[a+8],ring[b+8]);
            }
        }
    }

    fn ak_vk_rubble_pack(scene: &mut AkVkScene, r: &AkRubblePool, camera: AkRasterCamera, lib: &AkMeshLibrary, fine: USize) -> Unit {
        // Resolve real texture and PBR sets, also for a source that has just been removed.
        let mut palette: Array<USize,24> = zero<Array<USize,24>>();
        let mut groups: USize = 1;
        let mut lookup: Buffer<U32> = zero<Buffer<U32>>();
        resize(&mut lookup,len(&lib.bindings)+1);
        for i in 0..len(&r.sources) {
            let id: USize = cast<USize>(r.sources[i]);
            if id == 0 || id > len(&lib.bindings) { continue; }
            let slot: USize = lib.bindings[id-1].material;
            if slot >= len(&lib.materials) { continue; }
            let m: AkMeshMaterial = lib.materials[slot];
            if m.texture.index == 0 || m.terrain || m.effect != 0 || m.surface.particle { continue; }
            let mut group: USize = 1;
            while group < groups {
                let ref_: AkMeshMaterial = lib.materials[palette[group]];
                if m.texture.index == ref_.texture.index && m.maps.images[0] == ref_.maps.images[0] &&
                    m.maps.images[1] == ref_.maps.images[1] && m.maps.images[2] == ref_.maps.images[2] { break; }
                group = group+1;
            }
            if group >= 24 { continue; }
            if group == groups { palette[group] = slot; groups = groups+1; }
            lookup[id] = cast<U32>(group);
        }
        let at: USize = len(&scene.gpu.words);
        let n: USize = len(&r.launch)/28;
        let boxes: USize = len(&r.hulls)/16;
        let width: USize = (boxes+31)/32;
        let table: USize = at+32+16*groups;
        let seeds: USize = table+len(&lookup);
        let hulls: USize = seeds+len(&r.launch);
        let blasts: USize = hulls+len(&r.hulls);
        let grid: USize = blasts+len(&r.pulses);
        // Device-only hash heads and immutable sphere snapshots. The last four
        // words of each snapshot accumulate fixed-point contact impulses.
        let history: USize = grid+1024*width+8192+12*(n+16384)+4096;
        let heaps: USize = history+16*n;
        let instances: USize = heaps+4+20*16384;
        let list: USize = instances+16*(n+16384+fine);
        let end: USize = list+(n+16384+fine)*groups;
        scene.rubble_session = r.session; scene.rubble_revision = r.revision; scene.rubble_moving = r.moving;
        scene.rubble_at = at; scene.rubble_count = n; scene.rubble_hulls = boxes; scene.rubble_history = history;
        resize(&mut scene.gpu.words,end);
        let head: Array<U32,16> = array<Array<U32,16>>(cast<U32>(n),cast<U32>(boxes),cast<U32>(width),r.tick,
            cast<U32>(seeds),cast<U32>(hulls),cast<U32>(grid),cast<U32>(history),cast<U32>(blasts),
            cast<U32>(len(&r.pulses)/8),cast<U32>(at+32),cast<U32>(fine),cast<U32>(instances),r.epoch,cast<U32>(heaps),cast<U32>(table));
        for i in 0..16 { scene.gpu.words[at+i] = head[i]; }
        let q: AkQuat = camera.view;
        ak_vk_shadow_row(&mut scene.gpu,at+16,r.gravity,0.0);
        ak_vk_shadow_row(&mut scene.gpu,at+20,ak_world_relative(camera.position,r.anchor,1024.0),0.0);
        ak_vk_shadow_row(&mut scene.gpu,at+24,AkVec3(q.x,q.y,q.z),q.w);
        ak_vk_shadow_row(&mut scene.gpu,at+28,AkVec3(camera.tangent_x,camera.tangent_y,camera.near),camera.far);
        scene.gpu.words[at+19] = cast<U32>(groups);
        scene.gpu.words[at+23] = cast<U32>(len(&lookup));
        ak_vk_plant_copy(&mut scene.gpu.words,table,slice(&lookup,0,len(&lookup)));
        ak_vk_plant_copy(&mut scene.gpu.words,seeds,slice(&r.launch,0,len(&r.launch)));
        ak_vk_plant_copy(&mut scene.gpu.words,hulls,slice(&r.hulls,0,len(&r.hulls)));
        ak_vk_plant_copy(&mut scene.gpu.words,blasts,slice(&r.pulses,0,len(&r.pulses)));
        if blasts > seeds && len(&scene.spans) < 1024 { push(&mut scene.spans,AkVkSpan(seeds,blasts-seeds,0,4,0)); }
        ak_vk_device_span(scene,grid,end);
        let mut base: USize = len(&scene.vertices); let mut first: USize = len(&scene.indices);
        if scene.keep_meshes {
            base = ak_vk_vertex_count(&*scene)-196; first = ak_vk_index_count(&*scene)-198;
        } else { ak_vk_rubble_mesh(scene); }
        for group in 0..groups {
            let slot: USize = palette[group];
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            m.surface.roughness = 0.58;
            if slot != 0 {
                let source: AkMeshMaterial = lib.materials[slot];
                m.texture = source.texture; m.maps = source.maps;
                m.surface.roughness = ak_pc_max(0.32,source.surface.roughness);
                m.surface.metallic = source.surface.metallic;
            }
            for kind in 0..2 {
                let command: USize = at+32+16*group+kind*8;
                let count: U32 = 192;
                let mut visible: USize = list+group*(n+16384+fine);
                if kind == 1 { visible = visible+n+fine; }
                else if n+fine == 0 { continue; }
                scene.gpu.words[command] = count; scene.gpu.words[command+1] = 0;
                scene.gpu.words[command+2] = cast<U32>(first);
                scene.gpu.words[command+3] = cast<U32>(base);
                scene.gpu.words[command+4] = 0; scene.gpu.words[command+5] = cast<U32>(visible);
                // One GPU-visible command per occupied material and sleep state.
                scene.gpu.words[command+6] = 0;
                push(&mut scene.draws,AkVkDraw(cast<U32>(first),count,cast<I32>(base),m,
                    AkGpuCall(command,visible,instances,1,1,command+6,0),slot));
            }
        }
    }

    // 40 words per impact, 128 solids + 32 dust sprites + 16 flecks per workgroup.
    fn ak_vk_grain_pack(scene: &mut AkVkScene, pool: &AkGrainPool, camera: AkRasterCamera) -> Unit {
        scene.grain_offset = len(&scene.gpu.words);
        let q: AkQuat = camera.view;
        let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        m.surface.particle = true; m.surface.blend = true; m.surface.opacity = 1.0;
        let mut base: USize = len(&scene.vertices); let mut start: USize = len(&scene.indices);
        if scene.keep_meshes { base = ak_vk_vertex_count(&*scene)-4; start = ak_vk_index_count(&*scene)-6; }
        for i in 0..len(&pool.events) {
            if i >= 64 || scene.fx_particles+176 > 65536 { break; }
            let b: AkGrainBurst = pool.events[i];
            if b.stamp == 0 { continue; }
            let p: AkVec3 = ak_geo_rotate(q,ak_world_relative(b.origin,camera.position,1024.0));
            if !ak_geo_vec_finite(p) || (p.z < -24.0 && scene.rubble_at == 0) { continue; }
            let at: USize = len(&scene.gpu.words);
            resize(&mut scene.gpu.words,at+40);
            scene.gpu.words[at] = cast<U32>(scene.fx_particles); scene.gpu.words[at+1] = 176;
            scene.gpu.words[at+2] = b.seed; scene.gpu.words[at+3] = b.stamp;
            scene.gpu.words[at+4] = b.style; scene.gpu.words[at+5] = cast<U32>(i);
            scene.gpu.words[at+6] = 7; scene.gpu.words[at+7] = cast<U32>(floor(b.age*60.0+0.0001));
            ak_vk_shadow_row(&mut scene.gpu,at+8,b.normal,b.radius);
            ak_vk_shadow_row(&mut scene.gpu,at+12,b.gravity,b.speed);
            ak_vk_shadow_row(&mut scene.gpu,at+16,b.color,b.friction);
            ak_vk_shadow_row(&mut scene.gpu,at+20,b.plane,b.bounce);
            ak_vk_shadow_row(&mut scene.gpu,at+24,AkVec3(q.x,q.y,q.z),q.w);
            ak_vk_shadow_row(&mut scene.gpu,at+28,AkVec3(b.age,b.clearance,0.0),0.0);
            scene.gpu.words[at+30] = cast<U32>(scene.rubble_at);
            scene.gpu.words[at+31] = b.source;
            ak_vk_shadow_row(&mut scene.gpu,at+32,ak_world_relative(b.origin,pool.rubble.anchor,1024.0),0.0);
            ak_vk_shadow_row(&mut scene.gpu,at+36,p,1.0);
            if !scene.keep_meshes && scene.grain_jobs == 0 { ak_vk_vfx_quad(scene,p,m.diffuse); }
            push(&mut scene.draws,AkVkDraw(cast<U32>(start),6,cast<I32>(base),m,AkGpuCall(0,at,176,0,0,0,0),0));
            scene.grain_mask = scene.grain_mask | (U64(1) << cast<U64>(i));
            scene.grain_jobs = scene.grain_jobs+1; scene.fx_jobs = scene.fx_jobs+1;
            scene.fx_particles = scene.fx_particles+176;
        }
        scene.gpu.words[6326] = cast<U32>(scene.fx_particles);
    }

    fn ak_vk_scene(world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary, deferred: Bool) -> AkVkScene {
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        return ak_vk_collect_scene(world,camera,library,deferred,false,&mut cache);
    }

    fn ak_vk_collect_scene(world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary, deferred: Bool,
        persistent: Bool, cache: &mut AkVkMeshCache) -> AkVkScene {
        if camera.canvas && deferred { return ak_vk_canvas_scene(world,camera,library); }
        let mut scene: AkVkScene = zero<AkVkScene>();
        let lights: Buffer<AkRasterLight> = ak_raster_sun(world,camera.position,library);
        if deferred {
            ak_light_select(&mut scene.lamps,&lights,camera,library.policy);
            // Preserve ranked light admission for ray queries, omit the raster atlas.
            if cache.ray_shadows { resize(&mut scene.lamps.faces,0); }
            let mut solar: USize = len(&lights);
            if world.weather.enabled && (library.policy.rays & 4) != 0 {
                // ak_raster_sun replaces only the first directional light.
                for i in 0..len(&lights) {
                    if lights[i].data_.kind == 0 { solar = i; break; }
                }
            }
            for i in 0..len(&scene.lamps.sources) {
                let light: AkRasterLight = lights[scene.lamps.sources[i]];
                let p: AkVec3 = ak_geo_rotate(camera.view,light.position);
                let direction: AkVec3 = ak_geo_rotate(camera.view,light.forward);
                let data_: AkEntityLight = light.data_;
                if scene.lamps.sources[i] == solar {
                    scene.gi_sun = light.forward;
                    scene.gi_energy = ak_geo_scale(data_.color,data_.intensity);
                } else if (library.policy.rays & 4) != 0 {
                    let mut h: U64 = ak_sun_mix(scene.gi_lighting,cast<U64>(data_.kind));
                    if data_.kind != 0 && !light.moving {
                        h = ak_sun_vec(h,ak_world_cell_delta(camera.position.cell,light.origin.cell,1024.0));
                        h = ak_sun_mix(ak_sun_mix(ak_sun_mix(h,bits(light.origin.x)),bits(light.origin.y)),bits(light.origin.z));
                    }
                    if !light.moving { h = ak_sun_vec(h,light.forward); }
                    h = ak_sun_vec(h,data_.color);
                    h = ak_sun_vec(h,AkVec3(data_.inner,data_.outer,data_.range));
                    scene.gi_lighting = ak_sun_mix(h,cast<U64>(bits(data_.intensity)));
                }
                let outer: F32 = ak_math_clamp(data_.outer,0.0,179.0);
                let inner: F32 = ak_math_clamp(data_.inner,0.0,outer);
                let color: AkVec3 = AkVec3(ak_math_clamp(data_.color.x,0.0,65504.0),ak_math_clamp(data_.color.y,0.0,65504.0),
                    ak_math_clamp(data_.color.z,0.0,65504.0));
                push(&mut scene.lights,AkVkLight(array<Array<F32,4>>(p.x,p.y,p.z,data_.range),
                    array<Array<F32,4>>(direction.x,direction.y,direction.z,cast<F32>(data_.kind)),
                    array<Array<F32,4>>(color.x,color.y,color.z,ak_math_clamp(data_.intensity,0.0,1000000.0)),
                    array<Array<F32,4>>(cos(inner*0.0174532925199433),cos(outer*0.0174532925199433),
                        cast<F32>(scene.lamps.first[i]),cast<F32>(scene.lamps.count[i]))));
            }
        }
        let frustum: AkFrustum = ak_raster_frustum(camera);
        let view: AkMat4 = ak_geo_mat_from_quat(camera.view);
        let count: USize = ak_raster_instance_count(world,&library.selection);
        let mut batch: Buffer<AkRasterInstance> = buffer<AkRasterInstance>(0);
        let mut collector: AkGpuCollector = zero<AkGpuCollector>();
        let mut ready: Buffer<AkGpuReady> = buffer<AkGpuReady>(0);
        let remember: Bool = deferred && persistent && count >= 128;
        let mut serial_history: Bool = false;
        if deferred {
            collector = ak_gpu_collector(library);
            if remember { ak_gpu_history_begin(&mut cache.history,camera,&library.meshes); }
            else { resize(&mut cache.history.rows,0); }
            ready = ak_gpu_dispatch(world,library,&collector,camera,&mut scene.jobs,&cache.history);
            serial_history = remember && len(&ready) == 0;
            if serial_history && len(&cache.history.rows) != count { resize(&mut cache.history.rows,count); }
        } else {
            batch = ak_raster_batch(world,library,camera,frustum,view);
            if len(&batch) != 0 { ak_jobs_record(&mut scene.jobs,&library.workers,count,library.workers.grain); }
        }
        for row in 0..count {
            let id: U32 = ak_raster_instance_id(world,&library.selection,row);
            let slot: USize = cast<USize>(id)-1;
            if deferred && library.ground.active && library.ground.streamed && slot+1 == library.ground.owner {
                if serial_history { cache.history.rows[row].mode = 0; }
                continue;
            }
            let cut: USize = ak_cut_visible(world,slot);
            if cut != 0 {
                // A skipped row must never carry the previous eye into a later frame.
                if serial_history { cache.history.rows[row].mode = 0; }
                let item: AkRasterInstance = ak_raster_instance(&world.entities[slot],slot,camera,library,frustum,view);
                if !item.visible { continue; }
                let first: USize = len(&scene.draws);
                let damaged: &AkMesh = &world.broken[cut-1].mesh;
                if len(&damaged.indices) == 0 { continue; }
                let material: AkMeshMaterial = library.materials[item.binding.material];
                if deferred && material.effect == 0 && !material.surface.particle && !ak_material_blends(material.surface) &&
                    len(&damaged.ranges) == 0 {
                    let obj: AkGpuReady = ak_gpu_rotated_object(&world.entities[slot],slot,item.binding,damaged.bounds,camera,0,item.object.rotation);
                    if obj.mode == 0 { continue; }
                    push(&mut scene.cut_draws,AkVkCutDraw(cut-1,first,obj.object));
                    push(&mut scene.draws,AkVkDraw(0,cast<U32>(len(&damaged.indices)),0,material,zero<AkGpuCall>(),item.binding.material));
                } else if !ak_vk_append_geometry(&mut scene,damaged,item,camera,library,&lights,deferred) { return move scene; }
                if deferred { for j in first..len(&scene.draws) { push(&mut scene.direct_ids,id); } }
                continue;
            }
            if row < len(&ready) {
                if ak_gpu_commit(&mut collector,&world.entities[slot],slot,library,camera,ready[row]) { continue; }
            } else if remember {
                let mut entry: AkMeshRotation = zero<AkMeshRotation>();
                if slot < len(&library.rotations) { entry = library.rotations[slot]; }
                let item: AkGpuReady = ak_gpu_prepare_row(&world.entities[slot],slot,&library.meshes,&library.materials,
                    &library.bindings,&collector.geometry,camera,entry,&cache.history,row);
                cache.history.rows[row] = item;
                if ak_gpu_commit(&mut collector,&world.entities[slot],slot,library,camera,item) { continue; }
            } else if deferred && ak_gpu_collect(&mut collector,&world.entities[slot],slot,library,camera) { continue; }
            let mut instance: AkRasterInstance = zero<AkRasterInstance>();
            if row < len(&batch) { instance = batch[row]; }
            else { instance = ak_raster_instance(&world.entities[slot],slot,camera,library,frustum,view); }
            if !instance.visible { continue; }
            let mesh: &AkMesh = &library.meshes[instance.binding.mesh];
            let mut subset: AkMeshSubset = zero<AkMeshSubset>();
            if len(&mesh.patches) != 0 && cache.height != 0 {
                subset = ak_raster_terrain_subset(mesh,instance.object,frustum,view,camera,false,cache.height,library.policy);
            } else {
                subset = ak_raster_pose(mesh,instance.object,frustum,view,world.entities[slot].playback,library.canvas_time);
            }
            let first_draw: USize = len(&scene.draws);
            if subset.filtered {
                if len(&subset.data_.indices) == 0 { continue; }
                if !ak_vk_append_geometry(&mut scene,&subset.data_,instance,camera,library,&lights,deferred) { return move scene; }
            } else if !ak_vk_append_geometry(&mut scene,mesh,instance,camera,library,&lights,deferred) { return move scene; }
            if deferred {
                for j in first_draw..len(&scene.draws) { push(&mut scene.direct_ids,id); }
            }
        }
        if len(&world.pieces) != 0 {
            let pieces: Buffer<AkChipDraw> = ak_chip_draws(world,camera);
            for i in 0..len(&pieces) {
                if !pieces[i].instance.visible { continue; }
                let first: USize = len(&scene.draws);
                if !ak_vk_append_geometry(&mut scene,&pieces[i].mesh,pieces[i].instance,camera,library,&lights,deferred) { return move scene; }
                if deferred {
                    for j in first..len(&scene.draws) {
                        scene.draws[j].material.diffuse = pieces[i].instance.object.color;
                        scene.draws[j].material.surface.roughness = 0.76;
                        if i == 3 {
                            scene.draws[j].material.surface.metallic = 0.92;
                            scene.draws[j].material.surface.roughness = 0.27;
                        }
                        if i == 4 || i == 9 { scene.draws[j].material.surface.roughness = 0.15; }
                        push(&mut scene.direct_ids,U32(0));
                    }
                }
            }
        }
        if deferred && library.ground.active {
            ak_gpu_ground_cached(&mut collector,&world.foliage,library,camera,&mut scene.jobs,&mut cache.ground_history,persistent);
        } else if len(&cache.ground_history.rows) != 0 {
            cache.ground_history = zero<AkGpuHistory>();
        }
        scene.status = ak_vk_ok();
        let mut route: AkVkEmitterRoute = zero<AkVkEmitterRoute>();
        if deferred && library.particles { route = ak_vk_emitter_route(&scene,world,library); }
        if route.cpu {
            let particles: Buffer<AkBillboard> = ak_billboard_batch(world,library,camera,false,true);
            if !ak_vk_particles(&mut scene,&particles,library) {
                scene.status = AkVkStatus(-1003,"Vulkan particle range");
                return move scene;
            }
        }
        if deferred {
            if remember && len(&ready) != 0 { cache.history.rows = move ready; }
            if remember && len(&cache.history.rows) > count { resize(&mut cache.history.rows,count); }
            if len(&cache.grass) > len(&collector.buckets) { resize(&mut cache.grass,len(&collector.buckets)); }
            scene.keep_meshes = persistent && (library.generation != 0 || library.geometry_epoch != 0) &&
                len(&collector.buckets) != 0 && !route.cpu;
            scene.rubble = world.grains.rubble.enabled;
            scene.particle_quad = scene.rubble || library.particles || world.grains.gpu || len(&world.grains.events) != 0;
            scene.status = ak_vk_gpu_pack(&mut scene,&mut collector,camera,world,library,&lights,cache);
            if scene.status.result != 0 { return move scene; }
            if library.policy.rays != 0 {
                // Mixed meshes bypass the GPU opaque batches. Collect their
                // opaque sections even when the object is behind the camera.
                for row in 0..count {
                    let slot: USize = cast<USize>(ak_raster_instance_id(world,&library.selection,row))-1;
                    if slot >= len(&library.bindings) { continue; }
                    let b: AkMeshBinding = library.bindings[slot];
                    if b.mesh == 0 || b.material != 0 || b.mesh >= len(&collector.geometry) || !collector.geometry[b.mesh].mixed { continue; }
                    let entity: &AkEntity = &world.entities[slot];
                    if ak_gpu_prepare(entity,slot,&library.meshes,&library.materials,&library.bindings,&collector.geometry,camera).mode != 2 { continue; }
                    let mesh: &AkMesh = &library.meshes[b.mesh];
                    let mut extra: AkGpuReady = ak_gpu_object(entity,slot,b,mesh.bounds,camera,0);
                    if len(&mesh.rig.weights) != 0 { extra.mode = 3; }
                    ak_gpu_commit(&mut collector,entity,slot,library,camera,extra);
                }
                scene.ray_objects = move collector;
            }
            ak_vk_cut_instances(&mut scene);
            if route.point { ak_vk_vfx_jobs(&mut scene,world,camera,library,true); }
            else if library.particles { ak_vk_vfx_pack(&mut scene,world,camera,library); }
            if scene.rubble && (len(&world.grains.rubble.sources) != 0 || len(&world.grains.rubble.launch) != 0 || len(&world.grains.events) != 0) {
                ak_vk_rubble_pack(&mut scene,&world.grains.rubble,camera,library,len(&world.grains.events)*128);
            }
            if len(&world.grains.events) != 0 { ak_vk_grain_pack(&mut scene,&world.grains,camera); }
            ak_vk_ribbons(&mut scene,world,camera,library);
            ak_vk_decals(&mut scene,world,camera,library);
            scene.gpu.words[23] = bits(library.policy.shadow_range);
            scene.gpu.words[30] = cast<U32>(len(&scene.draws));
            scene.gpu.words[31] = cast<U32>(ak_vk_vertex_count(&scene));
            if library.policy.rays != 0 {
                // The ray scene uses world axes relative to the current 1024 m cell.
                // Keep the eye next to the projection, independent of weather.
                let local_eye: AkVec3 = ak_world_local_float(camera.position);
                scene.gpu.words[3118] = bits(local_eye.x);
                scene.gpu.words[3119] = bits(local_eye.y);
                scene.gpu.words[3120] = bits(local_eye.z);
            }
            if world.weather.enabled || library.policy.rays != 0 || library.policy.probes != 0 || len(&library.programs) != 0 {
                let q: AkQuat = AkQuat(-camera.view.x,-camera.view.y,-camera.view.z,camera.view.w);
                let eye: AkVec3 = ak_world_relative(camera.position,zero<AkWorldPosition>(),1024.0);
                scene.gpu.words[6320] = bits(eye.x);
                scene.gpu.words[6321] = bits(eye.y);
                scene.gpu.words[6322] = bits(eye.z);
                scene.gpu.words[6292] = bits(q.x);
                scene.gpu.words[6293] = bits(q.y);
                scene.gpu.words[6294] = bits(q.z);
                scene.gpu.words[6295] = bits(q.w);
            }
            if scene.status.result == 0 && world.weather.enabled {
                let w: AkWeather = world.weather;
                let sky: AkSkyFrame = ak_sky_frame(w,camera.position,library.canvas_time);
                scene.gpu.words[6290] = 1;
                for i in 0..len(&library.meshes) {
                    if library.meshes[i].canopy.ground_cover { scene.gpu.words[6290] = 2; break; }
                }
                if w.water { scene.gpu.words[6291] = 1; }
                scene.gpu.words[6296] = bits(sky.eye.x);
                scene.gpu.words[6297] = bits(sky.eye.y);
                scene.gpu.words[6298] = bits(sky.eye.z);
                scene.gpu.words[6299] = bits(sky.seconds);
                scene.gpu.words[6300] = bits(sky.sun.x);
                scene.gpu.words[6301] = bits(sky.sun.y);
                scene.gpu.words[6302] = bits(sky.sun.z);
                scene.gpu.words[6303] = bits(sky.day);
                scene.gpu.words[6333] = 0;
                if w.geo.active {
                    let az: F32 = atan2(sky.moon.x,sky.moon.z);
                    let el: F32 = atan2(sky.moon.y,sqrt(sky.moon.x*sky.moon.x+sky.moon.z*sky.moon.z));
                    let lon: U32 = cast<U32>(floor(ak_math_saturate(az*0.159154943+0.5)*65534.0+0.5));
                    let lat: U32 = cast<U32>(floor(ak_math_saturate(el*0.318309886+0.5)*65534.0+0.5));
                    scene.gpu.words[6333] = (lon+1) | (lat << 16);
                }
                scene.gpu.words[6304] = bits(sky.tint.x);
                scene.gpu.words[6305] = bits(sky.tint.y);
                scene.gpu.words[6306] = bits(sky.tint.z);
                scene.gpu.words[6307] = bits(sky.strength);
                scene.gpu.words[6308] = bits(w.haze);
                scene.gpu.words[6309] = bits(w.clouds);
                scene.gpu.words[6310] = bits(w.wind);
                scene.gpu.words[6311] = bits(w.fog);
                scene.gpu.words[6312] = bits(w.falloff);
                scene.gpu.words[6313] = bits(w.floor_);
                scene.gpu.words[6314] = bits(w.level);
                scene.gpu.words[6315] = bits(w.waves);
                scene.gpu.words[6316] = bits(w.absorption);
                let ambient: AkVec3 = ak_sky_ambient(sky);
                scene.gpu.words[6317] = bits(ambient.x);
                scene.gpu.words[6318] = bits(ambient.y);
                scene.gpu.words[6319] = bits(ambient.z);
                // Spare packet slots before the visibility counters. A zero
                // offset retains the old path without loading any parameters.
                if !w.volume.enabled { scene.gpu.words[22] = 1; }
                else if ak_volume_custom(w) {
                    scene.gpu.words[21] = cast<U32>(len(&scene.gpu.words));
                    scene.gpu.words[22] = cast<U32>(w.volume.values[13]);
                    for k in 0..13 { push(&mut scene.gpu.words,bits(w.volume.values[k])); }
                }
            }
        }
        return move scene;
    }

    fn ak_vk_max_texture(library: &AkMeshLibrary) -> U32 {
        let mut size: U32 = 1;
        for i in 1..len(&library.textures) {
            let base: AkTextureLevel = library.textures[i].levels[0];
            if cast<U32>(base.width) > size { size = cast<U32>(base.width); }
            if cast<U32>(base.height) > size { size = cast<U32>(base.height); }
        }
        return size;
    }

    fn ak_vk_span(scene: &mut AkVkScene, at: USize, count: USize, mesh: USize, kind: U32, key: U64) -> Unit {
        if scene.keep_meshes && (count >= 512 || (kind == 0 && count >= 128)) && len(&scene.spans) < 1024 {
            push(&mut scene.spans,AkVkSpan(at,count,mesh,kind,key));
        }
    }

    // Skip large GPU outputs even on cold frames. Keep short intervals
    // inside the contiguous copy rather than inflating the region list.
    fn ak_vk_device_span(scene: &mut AkVkScene, at: USize, end: USize) -> Unit {
        if end >= at+128 && end <= len(&scene.gpu.words) && len(&scene.spans) < 1024 {
            push(&mut scene.spans,AkVkSpan(at,end-at,0,5,0));
        }
    }

    // A page is 64 transforms. Compare the encoded words, including previous
    // poses and camera-relative offsets, so neither a hash collision nor a
    // moving origin can leave stale transforms in device memory.
    fn ak_vk_page_equal(src: &Buffer<U32>, at: USize, old: &Buffer<U32>, offset: USize, count: USize) -> Bool {
        let mut difference: Simd<U32,16> = simd_splat(U32(0));
        for i in 0..(count/16) {
            let a: Simd<U32,16> = simd_load(src,at+i*16);
            let b: Simd<U32,16> = simd_load(old,offset+i*16);
            let changed: Simd<U32,16> = simd_xor(a,b);
            if i == 0 && simd_reduce_max(changed) != 0 { return false; }
            difference = simd_or(difference,changed);
        }
        if simd_reduce_max(difference) != 0 { return false; }
        for k in ((count/16)*16)..count {
            if src[at+k] != old[offset+k] { return false; }
        }
        return true;
    }

    fn ak_vk_keep_span(c: &mut AkVkPacketCache, at: USize, count: USize, kind: U32) -> Unit {
        let n: USize = len(&c.holes);
        if n != 0 && c.holes[n-1].at+c.holes[n-1].count == at {
            c.holes[n-1].count = c.holes[n-1].count+count;
        } else if n < 256 { push(&mut c.holes,AkVkSpan(at,count,0,0,0)); }
        else { return; }
        if kind == 0 { c.instances = c.instances+cast<U64>(count)*4; }
        if kind == 4 { c.descriptors = c.descriptors+cast<U64>(count)*4; }
    }

    // One history per fenced allocation. An unsuccessful encode or submit
    // must leave it invalid even if all CPU copies were already prepared.
    fn ak_vk_packet_ranges(c: &mut AkVkPacketCache, scene: &AkVkScene, base: U64, bytes: U64, same_buffer: Bool) -> Unit {
        let reuse: Bool = c.valid && same_buffer && scene.resident_vertices != 0 && c.lights == len(&scene.lights);
        c.valid = false;
        c.saved = 0; c.instances = 0; c.descriptors = 0;
        c.lights = len(&scene.lights);
        resize(&mut c.holes,0);
        resize(&mut c.copies,0);
        let previous: USize = len(&c.spans);
        resize(&mut c.spans,len(&scene.spans));
        let mut needed: USize = 0;
        for i in 0..len(&scene.spans) {
            let r: AkVkSpan = scene.spans[i];
            if (r.kind == 0 || r.kind == 4) && needed+r.count <= 4194304 { needed = needed+r.count; }
        }
        let old: USize = len(&c.objects);
        resize(&mut c.objects,needed);
        let mut offset: USize = 0;
        for i in 0..len(&scene.spans) {
            let r: AkVkSpan = scene.spans[i];
            let last: AkVkSpan = c.spans[i];
            c.spans[i] = r;
            let match_: Bool = reuse && i < previous && last.at == r.at && last.count == r.count &&
                last.mesh == r.mesh && last.kind == r.kind && last.key == r.key;
            if r.kind == 5 {
                ak_vk_keep_span(c,r.at,r.count,r.kind);
            } else if r.kind != 0 && r.kind != 4 {
                if match_ { ak_vk_keep_span(c,r.at,r.count,r.kind); }
            } else if offset+r.count <= needed {
                // Remember the previous CPU shadow offset as well as the GPU
                // address. Earlier buckets may have changed size independently.
                c.spans[i].key = cast<U64>(offset);
                let check: Bool = reuse && i < previous && last.at == r.at && last.count == r.count &&
                    last.kind == r.kind && last.key == cast<U64>(offset) && offset+r.count <= old;
                for j in 0..((r.count+1023)/1024) {
                    let pos: USize = j*1024;
                    let mut n: USize = r.count-pos;
                    if n > 1024 { n = 1024; }
                    if check && ak_vk_page_equal(&scene.gpu.words,r.at+pos,&c.objects,offset+pos,n) {
                        ak_vk_keep_span(c,r.at+pos,n,r.kind);
                    } else {
                        // Limit a sparse transform change to its dirty row interval.
                        // Two end tests suffice on a fully moving page.
                        let mut low: USize = 0;
                        let mut high: USize = n;
                        if check && r.kind == 0 && n%16 == 0 {
                            while low < high && ak_vk_page_equal(&scene.gpu.words,r.at+pos+low,&c.objects,offset+pos+low,16) {
                                low = low+16;
                            }
                            while high > low && ak_vk_page_equal(&scene.gpu.words,r.at+pos+high-16,&c.objects,offset+pos+high-16,16) {
                                high = high-16;
                            }
                            if low != 0 { ak_vk_keep_span(c,r.at+pos,low,0); }
                            if high != n { ak_vk_keep_span(c,r.at+pos+high,n-high,0); }
                        }
                        ak_vk_plant_copy(&mut c.objects,offset+pos+low,slice(&scene.gpu.words,r.at+pos+low,high-low));
                    }
                }
                offset = offset+r.count;
            } else { c.spans[i].key = ak_vk_no_copy(); }
        }
        let prefix: U64 = 16+cast<U64>(c.lights)*64;
        let mut from_: U64 = 0;
        for i in 0..len(&c.holes) {
            let skip: U64 = prefix+cast<U64>(c.holes[i].at)*4;
            let size: U64 = cast<U64>(c.holes[i].count)*4;
            if skip > from_ { push(&mut c.copies,VkBufferCopy(base+from_,from_,skip-from_)); }
            from_ = skip+size;
            c.saved = c.saved+size;
        }
        if bytes > from_ { push(&mut c.copies,VkBufferCopy(base+from_,from_,bytes-from_)); }
    }

    fn ak_vk_upload_plan(scene: &AkVkScene, library: &AkMeshLibrary, deferred: Bool, textures: Bool) -> AkVkUpload {
        return ak_vk_upload_masked(scene,library,deferred,textures,utf8_bytes(""));
    }

    // Zero after source 0 denotes an atlas entry. A resident direct image
    // consumes a physical descriptor slot but has no staging range.
    fn ak_vk_no_copy() -> U64 { return U64(18446744073709551615); }

    fn ak_vk_upload_masked(scene: &AkVkScene, library: &AkMeshLibrary, deferred: Bool, textures: Bool, ready: Slice<U8>) -> AkVkUpload {
        let index_offset: U64 = cast<U64>(ak_vk_vertex_count(scene))*cast<U64>(size_of<AkVkVertex>());
        let mut element: U64 = 2;
        if scene.index_type != 0 { element = 4; }
        let bytes: U64 = cast<U64>(len(&scene.indices))*element;
        // Stage only the direct prefix on reuse. The device index offset
        // remains after all vertices, including the resident suffix.
        let staged: U64 = cast<U64>(len(&scene.vertices))*cast<U64>(size_of<AkVkVertex>());
        let geometry: U64 = staged+((bytes+3)/4)*4;
        let mut plan: AkVkUpload = AkVkUpload(0,0,index_offset,scene.index_type,geometry,buffer<U64>(0),0,0,geometry,1,staged);
        if textures {
            plan.max_texture = ak_vk_max_texture(library);
            resize(&mut plan.offsets,len(&library.textures));
            plan.offsets[0] = geometry;
            if len(ready) != 0 && ready[0] != 0 { plan.offsets[0] = ak_vk_no_copy(); }
            plan.size = geometry+4;
            for i in 1..len(&library.textures) {
                if i < len(ready) && ready[i] != 0 { plan.offsets[i] = ak_vk_no_copy(); continue; }
                plan.offsets[i] = plan.size;
                plan.size = plan.size+cast<U64>(len(&library.textures[i].pixels))*4;
            }
        }
        if len(&scene.ribbon_indices) != 0 {
            plan.ribbon_start = plan.size;
            plan.ribbon_indices = plan.size+cast<U64>(len(&scene.ribbon_vertices))*cast<U64>(size_of<AkVkVertex>());
            plan.size = plan.ribbon_indices+4*cast<U64>(len(&scene.ribbon_indices));
        }
        if deferred {
            plan.lights_offset = plan.size;
            plan.lights_bytes = 16+cast<U64>(len(&scene.lights))*cast<U64>(size_of<AkVkLight>())+
                cast<U64>(len(&scene.gpu.words))*4;
            plan.size = plan.size+plan.lights_bytes;
            plan.lights_bytes = plan.lights_bytes+cast<U64>(scene.fx_particles)*48;
        }
        return move plan;
    }

    unsafe fn ak_vk_staging_write(api: &AkVkApi, staging: &AkVkMemory, plan: &AkVkUpload, scene: &AkVkScene,
        library: &AkMeshLibrary) -> AkVkStatus {
        return ak_vk_stage_packet(api,staging,plan,scene,library,slice(&scene.gpu.words,0,0),0);
    }

    unsafe fn ak_vk_stage_packet(api: &AkVkApi, staging: &AkVkMemory, plan: &AkVkUpload, scene: &AkVkScene,
        library: &AkMeshLibrary, extra: Slice<U32>, slices: USize) -> AkVkStatus {
        let empty: Buffer<AkVkSpan> = buffer<AkVkSpan>(0);
        return ak_vk_stage_ranges(api,staging,plan,scene,library,extra,slices,&empty);
    }

    unsafe fn ak_vk_stage_ranges(api: &AkVkApi, staging: &AkVkMemory, plan: &AkVkUpload, scene: &AkVkScene,
        library: &AkMeshLibrary, extra: Slice<U32>, slices: USize, holes: &Buffer<AkVkSpan>) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        ak_vk_stage_write(resource_get(&owner).address_,staging.bc3,plan,scene,library,extra,slices,holes);
        return ak_vk_mapped_sync(api,staging,false);
    }

    unsafe fn ak_vk_stage_write(mapped: OpaqueHandle, bc3: Bool, plan: &AkVkUpload, scene: &AkVkScene,
        library: &AkMeshLibrary, extra: Slice<U32>, slices: USize, holes: &Buffer<AkVkSpan>) -> Unit {
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        if plan.geometry != 0 {
            let mut vertices: ForeignBuffer<AkVkVertex> = foreign(handle_ptr<AkVkVertex>(mapped),len(&scene.vertices));
            let index_address: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.staged_indices)));
            for i in 0..len(&scene.vertices) { vertices[i] = scene.vertices[i]; }
            let count: USize = len(&scene.indices);
            if plan.index_type == 0 {
                let mut narrow: ForeignBuffer<U16> = foreign(handle_ptr<U16>(index_address),count+count%2);
                for i in 0..count { narrow[i] = cast<U16>(scene.indices[i]); }
                if count%2 != 0 { narrow[count] = 0; }
            } else {
                let mut indices: ForeignBuffer<U32> = foreign(handle_ptr<U32>(index_address),count);
                ak_vk_stage_words(&mut indices,0,slice(&scene.indices,0,count));
            }
        }
        if len(&scene.ribbon_indices) != 0 {
            let vp: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.ribbon_start)));
            let ip: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.ribbon_indices)));
            let mut points: ForeignBuffer<AkVkVertex> = foreign(handle_ptr<AkVkVertex>(vp),len(&scene.ribbon_vertices));
            let mut strip: ForeignBuffer<U32> = foreign(handle_ptr<U32>(ip),len(&scene.ribbon_indices));
            for i in 0..len(&scene.ribbon_vertices) { points[i] = scene.ribbon_vertices[i]; }
            for i in 0..len(&scene.ribbon_indices) { strip[i] = scene.ribbon_indices[i]; }
        }
        if len(&plan.offsets) != 0 && plan.offsets[0] != ak_vk_no_copy() {
            let white_address: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.offsets[0])));
            let white: Ptr<U32> = handle_ptr<U32>(white_address);
            *white = U32(4294967295);
        }
        for i in 1..len(&plan.offsets) {
            if plan.offsets[i] == 0 || plan.offsets[i] == ak_vk_no_copy() { continue; }
            let format: U32 = ak_bc_format(&library.textures[i],library.policy.bc3,bc3);
            if format != 0 {
                let t: &AkTexture = &library.textures[i];
                let aligned: USize = (cast<USize>(plan.offsets[i])+15)/16*16;
                let dst: OpaqueHandle = handle(ptr_offset(base,aligned));
                let mut compressed: ForeignBuffer<U32> = foreign(handle_ptr<U32>(dst),len(&t.pixels)-4);
                let mut pos: USize = 0;
                for l in 0..len(&t.levels) {
                    let m: AkTextureLevel = t.levels[l];
                    for y in 0..(m.height+3)/4 {
                        for x in 0..(m.width+3)/4 {
                            let block: Array<U32,16> = ak_bc3_texels(t,m,x*4,y*4,&library.linear);
                            let words: Array<U32,4> = ak_bc_encode(&block,format,t.raw,&library.linear);
                            for k in 0..ak_bc_words(format) { compressed[pos+k] = words[k]; }
                            pos = pos+ak_bc_words(format);
                        }
                    }
                }
                continue;
            }
            let source: &Buffer<U32> = &library.textures[i].pixels;
            let start: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.offsets[i])));
            let mut target: ForeignBuffer<U32> = foreign(handle_ptr<U32>(start),len(source));
            // Raw maps store independent data in all four channels.
            if library.textures[i].raw {
                ak_vk_stage_words(&mut target,0,slice(source,0,len(source)));
                continue;
            }
            for j in 0..len(source) {
                let rgba: U32 = source[j];
                let alpha: U32 = rgba >> 24;
                if alpha == 255 { target[j] = rgba; }
                else {
                    let texel: AkTextureSample = ak_texture_unpack(rgba,&library.linear);
                    target[j] = ak_image_rgba(ak_texture_srgb(texel.color.x),ak_texture_srgb(texel.color.y),
                        ak_texture_srgb(texel.color.z),alpha);
                }
            }
        }
        if plan.lights_bytes != 0 {
            let header_start: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.lights_offset)));
            let mut header: ForeignBuffer<U32> = foreign(handle_ptr<U32>(header_start),4);
            header[0] = cast<U32>(len(&scene.lights));
            let start: USize = 4+len(&scene.lights)*16;
            header[1] = cast<U32>(start);
            header[2] = scene.gpu.quality;
            header[3] = scene.gpu.shadow;
            let address_: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.lights_offset)+start*4));
            let total: USize = len(&scene.gpu.words)+len(extra);
            let mut storage: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address_),total);
            let mut packet: MutSlice<U32> = mut_slice(&mut storage,0,total);
            let mut begin: USize = 0;
            for j in 0..(len(holes)+1) {
                let mut end: USize = len(&scene.gpu.words);
                if j < len(holes) { end = (*holes)[j].at; }
                let blocks: USize = (end-begin)/16;
                for i in 0..blocks {
                    let v: Simd<U32,16> = simd_load(&scene.gpu.words,begin+i*16);
                    simd_store(&mut packet,begin+i*16,v);
                }
                for i in (begin+blocks*16)..end { packet[i] = scene.gpu.words[i]; }
                if j < len(holes) { begin = end+(*holes)[j].count; }
            }
            if len(&scene.gpu.words) >= 6352 {
                packet[6329] = cast<U32>(len(&scene.gpu.words)+len(extra));
                packet[6332] = cast<U32>(slices);
                packet[6334] = 0;
                packet[6335] = 0;
            }
            if len(extra) != 0 {
                let base_: USize = len(&scene.gpu.words);
                packet[6327] = cast<U32>(base_);
                let full: USize = len(extra)/16;
                for i in 0..full {
                    let v: Simd<U32,16> = simd_load(&extra,i*16);
                    simd_store(&mut packet,base_+i*16,v);
                }
                for i in (full*16)..len(extra) { packet[base_+i] = extra[i]; }
            }
            let light_start: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.lights_offset)+16));
            let mut target: ForeignBuffer<AkVkLight> = foreign(handle_ptr<AkVkLight>(light_start),len(&scene.lights));
            for i in 0..len(&scene.lights) { target[i] = scene.lights[i]; }
        }
    }

    unsafe fn ak_vk_texture_images(api: &AkVkApi, device: &AkVkDevice, library: &AkMeshLibrary,
        images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> AkVkStatus {
        for i in 0..len(&library.textures) {
            let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let mut size: VkExtent3D = VkExtent3D(1,1,1);
            let mut levels: U32 = 1;
            if i != 0 {
                let texture: &AkTexture = &library.textures[i];
                let base: AkTextureLevel = texture.levels[0];
                size = VkExtent3D(cast<U32>(base.width),cast<U32>(base.height),1);
                levels = cast<U32>(len(&texture.levels));
            }
            let mut format: U32 = 43;
            if i != 0 && library.textures[i].raw { format = 37; }
            if i != 0 { let bc: U32 = ak_bc_format(&library.textures[i],library.policy.bc3,device.adapter.bc3); if bc != 0 { format = bc; } }
            let status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut owner),size,format,levels,6,1);
            if status.result != 0 { return status; }
            push(images,move owner);
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_record_upload(api: &AkVkApi, command: OpaqueHandle, plan: &AkVkUpload, staging: OpaqueHandle,
        geometry: OpaqueHandle, library: &AkMeshLibrary, images: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> Unit {
        if plan.geometry != 0 && plan.staged_indices < plan.index_offset {
            let parts: Array<VkBufferCopy,2> = array<Array<VkBufferCopy,2>>(
                VkBufferCopy(0,0,plan.staged_indices),
                VkBufferCopy(plan.staged_indices,plan.index_offset,plan.geometry-plan.staged_indices));
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,command,staging,geometry,2,as_raw(borrowed_ptr(&parts[0])));
        } else if plan.geometry != 0 {
            let region: VkBufferCopy = VkBufferCopy(0,0,plan.geometry);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,command,staging,geometry,1,as_raw(borrowed_ptr(&region)));
        }
        if len(&plan.offsets) == 0 { return; }
        let mut regions: Buffer<VkBufferImageCopy> = buffer<VkBufferImageCopy>(1);
        let mut physical: USize = 0;
        for i in 0..len(&plan.offsets) {
            let start: U64 = plan.offsets[i];
            if start == ak_vk_no_copy() { physical = physical+1; continue; }
            if i != 0 && start == 0 { continue; }
            let zero_offset: VkOffset3D = VkOffset3D(0,0,0);
            if i == 0 {
                regions[0] = VkBufferImageCopy(start,0,0,VkImageSubresourceLayers(1,0,0,1),zero_offset,VkExtent3D(1,1,1));
            } else {
                let levels: &Buffer<AkTextureLevel> = &library.textures[i].levels;
                let bc: U32 = ak_bc_format(&library.textures[i],library.policy.bc3,resource_get(&images[physical]).bc3);
                let mut block_at: U64 = ((start+15)/16)*16;
                resize(&mut regions,len(levels));
                for j in 0..len(levels) {
                    let mip: AkTextureLevel = levels[j];
                    let extent: VkExtent3D = VkExtent3D(cast<U32>(mip.width),cast<U32>(mip.height),1);
                    let mut at: U64 = start+cast<U64>(mip.offset)*4;
                    if bc != 0 { at = block_at; block_at = block_at+cast<U64>(ak_bc3_size(mip)/4*ak_bc_words(bc)); }
                    regions[j] = VkBufferImageCopy(at,0,0,
                        VkImageSubresourceLayers(1,cast<U32>(j),0,1),zero_offset,extent);
                }
            }
            call_trusted(vkCmdCopyBufferToImage,api.cmdCopyBufferToImage,command,staging,resource_get(&images[physical]).image,7,
                cast<U32>(len(&regions)),data(&regions));
            physical = physical+1;
        }
    }
}
