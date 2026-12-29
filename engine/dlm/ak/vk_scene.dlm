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
    record AkTerrainShadowBlock repr(C) { first: U32; count: U32; x: F32; y: F32; rx: F32; ry: F32; }
    record AkSunFrame repr(C) {
        terrain: Buffer<AkTerrainShadow>; blocks: Buffer<AkTerrainShadowBlock>;
        x: AkVec3; y: AkVec3; eye_x: F32; eye_y: F32; basis: U64;
        casters: Buffer<AkSunCaster>; levels: Buffer<AkShadowLods>;
    }
    // Describes the combined device-local buffer owned by one fenced frame.
    // Retain rigid view transforms separately from the device geometry layout.
    record AkPlantAtlas repr(C) { key: U64; blocks: Buffer<U32>; attributes: Buffer<U32>; }
    record AkVkMeshCache repr(C) {
        height: USize; plants: Buffer<AkPlantAtlas>;
        ray_shadows: Bool;
        history: AkGpuHistory; grass: Buffer<AkGrassOrder>; pack_offsets: Buffer<U32>;
        ready: Bool; generation: U64; epoch: U64; pine: Bool; particles: Bool; atlas: Buffer<U32>; pine_key: U64;
        slots: Buffer<USize>; ranges: Buffer<AkGpuGeometry>;
        vertices: USize; indices: USize; index_type: U32;
    }
    // Packet indices are in U32s. Only host-authored, GPU-read-only ranges
    // may persist. Visibility masks, indirect commands and FX scratch never do.
    record AkVkSpan repr(C) { at: USize; count: USize; mesh: USize; kind: U32; key: U64; }
    record AkVkPacketCache repr(C) {
        valid: Bool; lights: USize; spans: Buffer<AkVkSpan>; objects: Buffer<U32>;
        holes: Buffer<AkVkSpan>; copies: Buffer<VkBufferCopy>; saved: U64;
    }
    record AkVkScene repr(C) {
        spans: Buffer<AkVkSpan>;
        keep_meshes: Bool; resident_vertices: USize; resident_indices: USize;
        ribbon_vertices: Buffer<AkVkVertex>; ribbon_indices: Buffer<U32>;
        direct_ids: Buffer<U32>;
        ray_objects: AkGpuCollector; gi_lighting: U64; gi_sun: AkVec3; gi_energy: AkVec3;
        sun: AkSunFrame; lamps: AkLightFrame;
        jobs: AkJobStats;
        gpu: AkGpuPacket; fx_offset: USize; fx_jobs: USize; fx_particles: USize;
        vertices: Buffer<AkVkVertex>; indices: Buffer<U32>; draws: Buffer<AkVkDraw>; lights: Buffer<AkVkLight>; index_type: U32; status: AkVkStatus;
    }
    record AkVkUpload repr(C) {
        ribbon_start: U64; ribbon_indices: U64;
        index_offset: U64; index_type: U32; geometry: U64; offsets: Buffer<U64>; lights_offset: U64; lights_bytes: U64; size: U64; max_texture: U32;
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
        for i in 0..indices {
            let index: U32 = mesh.indices[i];
            if index > 65535 { scene.index_type = 1; }
            scene.indices[start+i] = index;
        }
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

    fn ak_vk_sun(ray_shadows: Bool, scene: &mut AkVkScene, collector: &AkGpuCollector, camera: AkRasterCamera, lights: &Buffer<AkRasterLight>) -> Unit {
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
        if ray_shadows { scene.gpu.shadow = cast<U32>(sun+1); return; }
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
        for i in 0..len(&collector.buckets) {
            let bucket: &AkGpuBucket = &collector.buckets[i];
            for j in 0..len(&bucket.objects) {
                let item: AkGpuObject = bucket.objects[j];
                if abs(ak_geo_dot(x,item.center)) > 152.0+item.radius ||
                    abs(ak_geo_dot(y,item.center)) > 152.0+item.radius { continue; }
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

    // DLM resize grows to the requested length. Reserve the complete static
    // packet before filling it so every indirect group keeps its original offsets.
    // Per-frame offsets are relative to the visibility packet. The compressed
    // species table lives across frames and survives changes to the camera.
    fn ak_vk_plant_packet(words: &mut Buffer<U32>, cache: &mut AkVkMeshCache, mesh: &AkMesh, lib: &AkMeshLibrary, base: I32, w: AkWeather) -> USize {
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
            cache.plants[slot].attributes = buffer<U32>(0);
            if c.ground_cover { resize(&mut cache.plants[slot].blocks,0); }
            else { cache.plants[slot].blocks = ak_oct_tree(mesh,lib); }
        }
        let block_count: USize = len(&cache.plants[slot].blocks);
        let at: USize = len(words);
        let atlas: USize = at+24+2*count;
        if atlas+block_count > 268435455 { return 0; }
        resize(words,atlas+block_count);
        if block_count != 0 { (*words)[at] = cast<U32>(atlas); }
        (*words)[at+1] = cast<U32>(base);
        (*words)[at+2] = cast<U32>(count); (*words)[at+3] = bits(c.height);
        let center: AkVec3 = ak_geo_center(mesh.bounds);
        (*words)[at+4] = bits(center.x); (*words)[at+5] = bits(center.y); (*words)[at+6] = bits(center.z);
        (*words)[at+7] = bits(c.strength); (*words)[at+8] = bits(c.direction); (*words)[at+9] = bits(c.speed);
        (*words)[at+10] = bits(c.flutter); (*words)[at+11] = bits(c.hz);
        (*words)[at+12] = cast<U32>(1+len(&mesh.levels));
        for j in 0..8 { (*words)[at+16+j] = bits(c.below[j]); }
        (*words)[at+14] = ak_texture_byte(c.transmission*ak_leaf_light(w,0)*0.25) |
            (ak_texture_byte(ak_leaf_light(w,1)*0.5) << 8) | (ak_texture_byte(ak_leaf_light(w,2)*0.5) << 16) |
            (ak_texture_byte(ak_leaf_light(w,3)*0.5) << 24);
        (*words)[at+15] = c.underside;
        // Only the attributes are immutable under the TreeGen content key.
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
            if reused && count >= 4096 {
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
        ak_vk_plant_copy(words,atlas,slice(&cache.plants[slot].blocks,0,block_count));
        return at;
    }

    fn ak_vk_packet_words(collector: &AkGpuCollector, lib: &AkMeshLibrary) -> USize {
        let mut words: USize = 6352+collector.groups*16;
        if lib.pine_enabled { words = words+186625; }
        let mut remaining: USize = 2097152;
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

    fn ak_vk_mesh_reusable(cache: &AkVkMeshCache, collector: &AkGpuCollector, lib: &AkMeshLibrary) -> Bool {
        if !cache.ready || cache.generation != lib.generation || cache.epoch != lib.geometry_epoch ||
            cache.particles != lib.particles || cache.pine != lib.pine_enabled || len(&cache.slots) != len(&collector.buckets) ||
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
            vertices = vertices+len(&mesh.vertices)+len(&mesh.canopy.splats);
            indices = indices+len(&mesh.indices)+len(&mesh.canopy.reduced);
            if index >= 4 && index <= 6 {
                // Upper bounds for the two generated LODs (capsule, sphere or cylinder).
                vertices = vertices+13*10+9*8;
                indices = indices+(12*9+8*7)*6;
            } else {
                if mesh.canopy.key != 0 || (index == 9 && lib.pine_enabled) { vertices = vertices+4; indices = indices+6; }
                for j in 0..len(&mesh.levels) {
                    if j >= 2 && mesh.canopy.key == 0 && len(&mesh.patches) == 0 { break; }
                    indices = indices+len(&mesh.levels[j].indices);
                }
            }
        }
        if lib.particles { vertices = vertices+4; indices = indices+6; }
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
        camera: AkRasterCamera, at: USize, local_: Bool, proxy: AkTerrainShadow, base: U32) -> Unit {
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
        entry.begin = len(&sun.blocks);
        for k in patch.begin_block..patch.end_block {
            let block: AkTerrainBlock = mesh.blocks[k];
            let center: AkVec3 = ak_geo_center(block.bounds);
            let half: AkVec3 = ak_geo_extents(block.bounds);
            push(&mut sun.blocks,AkTerrainShadowBlock(base+cast<U32>(block.first),cast<U32>(block.count),
                x+ak_geo_dot(u,center),y+ak_geo_dot(v,center),ak_geo_dot(a,half)+pad,ak_geo_dot(b,half)+pad));
        }
        entry.end = len(&sun.blocks);
        push(&mut sun.terrain,entry);
    }

    // A tile is one visibility group job, with a fixed indirect slot per patch.
    // 16 object words, three view extents and six (first, count, error) triples.
    fn ak_vk_terrain_draw(scene: &mut AkVkScene, stream: &mut AkGpuStream, mesh: &AkMesh, geometry: AkGpuGeometry,
        item: AkGpuObject, object: USize, choice: USize, material: AkMeshMaterial, slot: USize,
        camera: AkRasterCamera, seed: Bool, shadow: Bool) -> Bool {
        let n: USize = len(&mesh.patches);
        if n == 0 || n > 64 || geometry.levels > 6 || geometry.levels != len(&mesh.levels)+1 { return false; }
        let start: USize = len(&scene.gpu.words);
        let commands: USize = start+n*37;
        let list: USize = commands+n*5;
        if list+n > 268435455 { return false; }
        resize(&mut scene.gpu.words,list+n);
        let root: AkGpuRange = geometry.ranges[0];
        let gpu: AkGpuCall = AkGpuCall(commands,list,object,1,n,0);
        push(&mut stream.jobs,AkGpuEmit(object,n,choice,commands,list,start,AkGpuRange(cast<U32>(geometry.levels),0,root.base),
            4294967295,false,false,zero<AkAabb>(),0,0.0));
        push(&mut scene.draws,AkVkDraw(root.first,root.count,root.base,material,gpu,slot));
        scene.gpu.terrain_patches = scene.gpu.terrain_patches+n;
        scene.gpu.terrain_jobs = scene.gpu.terrain_jobs+1;
        let local_: Bool = len(&scene.lamps.faces) != 0;
        for i in 0..n {
            let patch: AkTerrainPatch = mesh.patches[i];
            let at: USize = start+i*37;
            let mut piece: AkGpuObject = item;
            piece.center = ak_geo_add(item.position,ak_geo_rotate(item.rotation,ak_raster_product(ak_geo_center(patch.bounds),item.scale)));
            let span: AkVec3 = ak_raster_product(ak_geo_extents(patch.bounds),item.scale);
            piece.radius = ak_geo_length(span)*1.00001+0.00001;
            piece.stamp = ak_sun_mix(item.stamp,cast<U64>(i));
            ak_gpu_write_object(&mut scene.gpu.words,at,piece);
            let extent: AkVec3 = ak_vk_terrain_extent(item.rotation,span);
            scene.gpu.words[at+16] = bits(extent.x);
            scene.gpu.words[at+17] = bits(extent.y);
            scene.gpu.words[at+18] = bits(extent.z);
            let mut proxy: AkTerrainShadow = zero<AkTerrainShadow>();
            for l in 0..geometry.levels {
                let whole: AkGpuRange = geometry.ranges[l];
                if patch.first[l]+patch.count[l] > cast<USize>(whole.count) { return false; }
                let part: AkGpuRange = AkGpuRange(whole.first+cast<U32>(patch.first[l]),cast<U32>(patch.count[l]),whole.base);
                let pos: USize = at+19+l*3;
                scene.gpu.words[pos] = part.first;
                scene.gpu.words[pos+1] = part.count;
                scene.gpu.words[pos+2] = bits(patch.errors[l]);
                if l == 0 {
                    proxy.draw = AkVkDraw(part.first,part.count,part.base,material,zero<AkGpuCall>(),slot);
                    if seed && piece.center.z-extent.z <= camera.near { ak_gpu_seed(&mut scene.gpu,piece,at,camera,part,slot); }
                } else {
                    proxy.levels.ranges[l-1] = part;
                    proxy.levels.errors[l-1] = patch.errors[l]*abs(item.scale.y);
                }
            }
            if shadow && (scene.gpu.shadow != 0 || local_) {
                ak_vk_terrain_caster(&mut scene.sun,mesh,patch,piece,camera,at,local_,proxy,root.first);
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
            for k in 0..count { (*words)[at+5+k] = bits(t.heights[k]); }
            if len(&t.paint) == count {
                for k in 0..count { (*words)[at+5+count+k] = t.paint[k]; }
            } else {
                for k in 0..count { (*words)[at+5+count+k] = 0; }
            }
            return at;
        }
        return 0;
    }

    fn ak_vk_gpu_pack(scene: &mut AkVkScene, collector: &mut AkGpuCollector, camera: AkRasterCamera, world: &AkWorld,
        library: &AkMeshLibrary, lights: &Buffer<AkRasterLight>, cache: &mut AkVkMeshCache) -> AkVkStatus {
        if collector.groups > 4194304 { return AkVkStatus(-1003,"Vulkan indirect batch count"); }
        let words: USize = ak_vk_packet_words(&*collector,library);
        if words == 0 { return AkVkStatus(-1003,"Vulkan packet size"); }
        scene.gpu.words = buffer<U32>(words);
        ak_gpu_begin(&mut scene.gpu,collector.groups,camera);
        let mut meadow: USize = 0;
        if library.policy.rays != 0 {
            resize(&mut collector.palettes,len(&collector.poses));
            collector.resident = scene.keep_meshes;
        }
        let reuse: Bool = scene.keep_meshes && ak_vk_mesh_reusable(&*cache,&*collector,library);
        cache.ready = false;
        if reuse {
            scene.resident_vertices = cache.vertices; scene.resident_indices = cache.indices;
            scene.index_type = cache.index_type;
            for i in 0..len(&cache.slots) {
                let index: USize = cache.slots[i];
                collector.geometry[index].levels = cache.ranges[index].levels;
                collector.geometry[index].ranges = cache.ranges[index].ranges;
            }
        } else { ak_vk_reserve_geometry(scene,&*collector,library); }
        let mut pine: AkGpuRange = zero<AkGpuRange>();
        if library.pine_enabled {
            for i in 0..len(&collector.buckets) {
                if collector.buckets[i].binding.mesh != 9 { continue; }
                // Place the shared table immediately after visibility metadata.
                let at: USize = len(&scene.gpu.words);
                if len(&cache.atlas) == 0 || cache.generation != library.generation || cache.epoch != library.geometry_epoch {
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
        if !library.policy.no_shadows { ak_vk_sun(cache.ray_shadows,scene,collector,camera,lights); }
        let mut group: USize = 0;
        let mut stream: AkGpuStream = zero<AkGpuStream>();
        let mut depth_draw: USize = 0;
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
                        for j in 0..len(&level.indices) {
                            let id: U32 = level.indices[j];
                            if id > 65535 { scene.index_type = 1; }
                            scene.indices[start+j] = id;
                        }
                        geometry.ranges[lod+1] = AkGpuRange(cast<U32>(start),cast<U32>(len(&level.indices)),geometry.ranges[0].base);
                        geometry.levels = lod+2;
                    }
                }
                if mesh.canopy.key != 0 {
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
                    for k in 0..len(&mesh.canopy.reduced) {
                        let id: U32 = mesh.canopy.reduced[k];
                        if id > 65535 { scene.index_type = 1; }
                        scene.indices[ni+k] = id;
                    }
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
                ak_vk_span(scene,rig_start,rig_words,index,2,library.geometry_epoch);
                collector.geometry[index] = geometry;
            }
            if len(&mesh.patches) != 0 {
                let n: USize = len(&bucket.objects);
                let objects: USize = len(&scene.gpu.words);
                let choices: USize = objects+n*16;
                if choices+n > 268435455 { return AkVkStatus(-1003,"Vulkan terrain objects"); }
                resize(&mut scene.gpu.words,choices+n);
                for k in 0..n { ak_gpu_write_object(&mut scene.gpu.words,objects+16*k,bucket.objects[k]); }
                group = ak_gpu_tiles(&mut scene.gpu,group,objects,n,choices,mesh,index,1,1,0,0.0);
                for k in 0..n {
                    if !ak_vk_terrain_draw(scene,&mut stream,mesh,geometry,bucket.objects[k],objects+k*16,choices+k,
                        library.materials[material],material,camera,!library.policy.no_hiz,!cache.ray_shadows && !library.policy.no_shadows) {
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
                if geometry.canopy == 0 {
                    geometry.canopy = ak_vk_plant_packet(&mut scene.gpu.words,cache,mesh,library,geometry.ranges[0].base,world.weather);
                    if geometry.canopy == 0 { return AkVkStatus(-1003,"Vulkan plant descriptor"); }
                    let attributes: USize = geometry.canopy+24;
                    let plant_words: USize = len(&scene.gpu.words)-attributes;
                    ak_vk_span(scene,attributes,plant_words,index,3,mesh.canopy.key);
                    if mesh.canopy.ground_cover {
                        if meadow == 0 { meadow = ak_meadow_grid(world,&mut scene.gpu.words); }
                        if meadow == 0 { return AkVkStatus(-1003,"Meadow needs a terrain"); }
                        scene.gpu.words[geometry.canopy+13] = cast<U32>(meadow);
                    } else { scene.gpu.words[geometry.canopy+13] = 0; }
                    collector.geometry[index] = geometry;
                }
                mode = 4;
                if sections && scene.gpu.words[geometry.canopy] != 0 { geometry.levels = geometry.levels+1; }
            }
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
            let mut first: USize = 0;
            while first < len(&bucket.objects) {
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
                        if cpu_pack { simd_store(&mut scene.gpu.words,objects+k*16,ak_gpu_object_words(item)); }
                        else { ak_gpu_write_object(&mut scene.gpu.words,objects+k*16,item); }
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
                    if seed {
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
                group = ak_gpu_tiles(&mut scene.gpu,group,objects,count,choices,mesh,index,geometry.levels,mode,stride,largest);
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
                            gpu = ak_gpu_crown_emit(&mut scene.gpu,&mut stream,mesh,geometry,section,objects,count,choices,stride);
                        }
                    }
                    if gpu.command == 0 {
                        gpu = ak_gpu_emit(&mut scene.gpu,&mut stream,mesh,geometry,section,begin,cursor,split,objects,count,choices,stride);
                    }
                    if gpu.command == 0 { return AkVkStatus(-1003,"Vulkan indirect storage"); }
                    if mode != 0 && !mesh.canopy.ground_cover && geometry.levels > 1 && !library.policy.no_shadows {
                        let id: USize = caster+j;
                        if id >= len(&scene.sun.levels) { resize(&mut scene.sun.levels,id+1); }
                        for l in 1..geometry.levels {
                            // Shadow maps never use camera-facing geometry.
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
                }
                first = first+count;
            }
        }
        if scene.keep_meshes && !reuse {
            cache.generation = library.generation; cache.epoch = library.geometry_epoch;
            cache.pine = library.pine_enabled;
            cache.particles = library.particles;
            // The forward shader reads only UVs from this quad. Compute supplies positions and colors.
            if library.particles {
                if len(&scene.vertices) > 2147483643 || len(&scene.indices) > 4294967289 {
                    return AkVkStatus(-1003,"Vulkan particle range");
                }
                ak_vk_vfx_quad(scene,zero<AkVec3>(),zero<AkVec3>());
            }
            cache.vertices = len(&scene.vertices); cache.indices = len(&scene.indices); cache.index_type = scene.index_type;
            resize(&mut cache.ranges,len(&collector.geometry));
            resize(&mut cache.slots,len(&collector.buckets));
            for i in 0..len(&collector.buckets) {
                let index: USize = collector.buckets[i].binding.mesh;
                cache.slots[i] = index; cache.ranges[index] = collector.geometry[index];
            }
        }
        ak_light_packet(&mut scene.gpu,&scene.lamps,library.policy,camera.view);
        scene.gpu.words[6288] = cast<U32>(len(&scene.gpu.words));
        scene.gpu.words[6289] = bits(cast<F32>(library.canvas_time-floor(library.canvas_time/65536.0)*65536.0));
        for i in 0..len(&library.programs) { push(&mut scene.gpu.words,library.programs[i]); }
        if group != collector.groups || !ak_gpu_finish(&mut scene.gpu,&stream,camera,library.policy) {
            return AkVkStatus(-1003,"Vulkan visibility storage");
        }
        scene.gpu.words[29] = cast<U32>(group);
        // Only the opaque pass consumes these spans. Every command (including
        // firstInstance) is regenerated by emit before the in-place scan.
        scene.gpu.compact_first = len(&scene.gpu.words);
        scene.gpu.compactions = 0;
        if !scene.gpu.single_draw && scene.gpu.emits != 0 {
            for i in 0..len(&scene.draws) {
                let gpu: AkGpuCall = scene.draws[i].gpu;
                if gpu.command == 0 || gpu.commands < 8 || gpu.commands > 2048 ||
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
            if (entity.vfx.shape == 0 && !point) || entity.vfx.cpu != 0 || entity.emitter.mode == 0 ||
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
            push(&mut scene.draws,AkVkDraw(cast<U32>(start),6,cast<I32>(base),m,AkGpuCall(0,at,n,0,0,0),material));
            if !scene.keep_meshes { ak_vk_vfx_quad(scene,p,m.diffuse); }
            scene.fx_particles = scene.fx_particles+n; scene.fx_jobs = scene.fx_jobs+1;
            if scene.fx_particles == 65536 { break; }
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
        if deferred {
            collector = ak_gpu_collector(library);
            if remember { ak_gpu_history_begin(&mut cache.history,camera,&library.meshes); }
            else { resize(&mut cache.history.rows,0); }
            ready = ak_gpu_dispatch(world,library,&collector,camera,&mut scene.jobs,&cache.history);
        } else {
            batch = ak_raster_batch(world,library,camera,frustum,view);
            if len(&batch) != 0 { ak_jobs_record(&mut scene.jobs,&library.workers,count,library.workers.grain); }
        }
        for row in 0..count {
            let id: U32 = ak_raster_instance_id(world,&library.selection,row);
            let slot: USize = cast<USize>(id)-1;
            if deferred && library.ground.active && library.ground.streamed && slot+1 == library.ground.owner { continue; }
            let cut: USize = ak_cut_visible(world,slot);
            if cut != 0 {
                let item: AkRasterInstance = ak_raster_instance(&world.entities[slot],slot,camera,library,frustum,view);
                if !item.visible { continue; }
                let first: USize = len(&scene.draws);
                if !ak_vk_append_geometry(&mut scene,&world.broken[cut-1].mesh,item,camera,library,&lights,deferred) { return move scene; }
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
                if row < len(&cache.history.rows) { cache.history.rows[row] = item; }
                else { push(&mut cache.history.rows,item); }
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
            ak_gpu_ground(&mut collector,&world.foliage,library,camera,&mut scene.jobs);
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
                len(&scene.vertices) == 0 && len(&collector.buckets) != 0 && !route.cpu;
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
            if route.point { ak_vk_vfx_jobs(&mut scene,world,camera,library,true); }
            else if library.particles { ak_vk_vfx_pack(&mut scene,world,camera,library); }
            ak_vk_ribbons(&mut scene,world,camera,library);
            ak_vk_decals(&mut scene,world,camera,library);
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
        if scene.keep_meshes && count >= 512 && len(&scene.spans) < 1024 {
            push(&mut scene.spans,AkVkSpan(at,count,mesh,kind,key));
        }
    }

    // A page is 64 transforms. Compare the encoded words, including previous
    // poses and camera-relative offsets, so neither a hash collision nor a
    // moving origin can leave stale transforms in device memory.
    fn ak_vk_page_equal(src: &Buffer<U32>, at: USize, old: &Buffer<U32>, offset: USize, count: USize) -> Bool {
        for i in 0..(count/16) {
            let a: Simd<U32,16> = simd_load(src,at+i*16);
            let b: Simd<U32,16> = simd_load(old,offset+i*16);
            if simd_reduce_max(simd_xor(a,b)) != 0 { return false; }
        }
        return count%16 == 0;
    }

    fn ak_vk_keep_span(c: &mut AkVkPacketCache, at: USize, count: USize) -> Unit {
        let n: USize = len(&c.holes);
        if n != 0 && c.holes[n-1].at+c.holes[n-1].count == at {
            c.holes[n-1].count = c.holes[n-1].count+count;
        } else if n < 256 { push(&mut c.holes,AkVkSpan(at,count,0,0,0)); }
    }

    // One history per fenced allocation. An unsuccessful encode or submit
    // must leave it invalid even if all CPU copies were already prepared.
    fn ak_vk_packet_ranges(c: &mut AkVkPacketCache, scene: &AkVkScene, base: U64, bytes: U64, same_buffer: Bool) -> Unit {
        let reuse: Bool = c.valid && same_buffer && scene.resident_vertices != 0 && c.lights == len(&scene.lights);
        c.valid = false;
        c.saved = 0;
        c.lights = len(&scene.lights);
        resize(&mut c.holes,0);
        resize(&mut c.copies,0);
        let previous: USize = len(&c.spans);
        resize(&mut c.spans,len(&scene.spans));
        let mut needed: USize = 0;
        for i in 0..len(&scene.spans) {
            let r: AkVkSpan = scene.spans[i];
            if r.kind == 0 && needed+r.count <= 4194304 { needed = needed+r.count; }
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
            if r.kind != 0 {
                if match_ { ak_vk_keep_span(c,r.at,r.count); }
            } else if offset+r.count <= needed {
                // Remember the previous CPU shadow offset as well as the GPU
                // address. Earlier buckets may have changed size independently.
                c.spans[i].key = cast<U64>(offset);
                let check: Bool = reuse && i < previous && last.at == r.at && last.count == r.count &&
                    last.kind == 0 && last.key == cast<U64>(offset) && offset+r.count <= old;
                for j in 0..((r.count+1023)/1024) {
                    let pos: USize = j*1024;
                    let mut n: USize = r.count-pos;
                    if n > 1024 { n = 1024; }
                    if check && ak_vk_page_equal(&scene.gpu.words,r.at+pos,&c.objects,offset+pos,n) {
                        ak_vk_keep_span(c,r.at+pos,n);
                    } else {
                        ak_vk_plant_copy(&mut c.objects,offset+pos,slice(&scene.gpu.words,r.at+pos,n));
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
        let mut geometry: U64 = index_offset+((bytes+3)/4)*4;
        // A resident draw still binds the original index offset and format.
        if scene.resident_vertices != 0 { geometry = 0; }
        let mut plan: AkVkUpload = AkVkUpload(0,0,index_offset,scene.index_type,geometry,buffer<U64>(0),0,0,geometry,1);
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
            let index_address: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.index_offset)));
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
        if plan.geometry != 0 {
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
