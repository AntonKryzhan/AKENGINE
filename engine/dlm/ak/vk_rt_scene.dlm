module ak.vk_rt_scene
import ak.vk_scene

native {
    record AkRayShape repr(C) {
        vertex: USize; index: USize; vertices: USize; primitives: USize;
        topology: U64; points: U64; dynamic_: Bool; wind: Bool; procedural: Bool; thin: Bool;
        source: USize; revision: U64;
        boundary: USize; solid_first: Bool; capacity: USize;
    }
    // VkAccelerationStructureInstanceKHR, row-major object-to-cell transform.
    record AkRayInstance repr(C) { matrix: Array<F32,12>; custom: U32; flags: U32; reference: U64; }
    record AkRaySection repr(C) {
        bucket: USize; shape: USize; material: USize; opaque: Bool;
        first: USize; count: USize; effect: U32; rest: USize;
    }
    record AkRayPoseJob repr(C) { source: U32; time: U32; palette: U32; count: U32; dest: U32; }
    record AkRayCoverage repr(C) { uniform_: U32; head: USize; }
    record AkRayMask repr(C) { material: USize; first: USize; count: USize; next: USize; }
    record AkRayPacket repr(C) {
        tree_sections: USize; wind_instances: USize; wind_variants: USize;
        sections: Buffer<AkRaySection>;
        words: Buffer<U32>; shapes: Buffer<AkRayShape>; objects: Buffer<AkRayInstance>;
        coverage: Buffer<AkRayCoverage>; masks: Buffer<AkRayMask>;
        images: Buffer<USize>; shared: Buffer<USize>; transforms: U64; content: U64;
        rest: Buffer<USize>; bends: Buffer<U32>; wind_base: USize; room: USize; clusters: USize;
    }

    fn ak_ray_origin(item: &AkGpuObject) -> AkVec3 {
        if item.cell_space { return item.cell_origin; }
        return item.position;
    }

    fn ak_ray_orientation(item: &AkGpuObject) -> AkQuat {
        if item.cell_space { return item.caster.orientation; }
        return item.rotation;
    }

    fn ak_ray_transform(item: AkGpuObject, shape: USize, material: USize, opaque: Bool) -> AkRayInstance {
        // Scaled basis columns of ak_geo_rotate. Normalize once per instance
        // and keep the multiplication order of each nonzero component.
        let q: AkQuat = ak_geo_quat_normalize(ak_ray_orientation(&item));
        let u: AkVec3 = AkVec3(q.x,q.y,q.z);
        let d: F32 = q.w*q.w-ak_geo_dot(u,u);
        let w: F32 = 2.0*q.w;
        let s: AkVec3 = item.scale;
        let a: F32 = 2.0*(q.x*s.x); let b: F32 = 2.0*(q.y*s.y); let c: F32 = 2.0*(q.z*s.z);
        let x: AkVec3 = AkVec3(q.x*a+s.x*d,q.y*a+(q.z*s.x)*w,q.z*a-(q.y*s.x)*w);
        let y: AkVec3 = AkVec3(q.x*b-(q.z*s.y)*w,q.y*b+s.y*d,q.z*b+(q.x*s.y)*w);
        let z: AkVec3 = AkVec3(q.x*c+(q.y*s.z)*w,q.y*c-(q.x*s.z)*w,q.z*c+s.z*d);
        let p: AkVec3 = ak_ray_origin(&item);
        let mut flags: U32 = 0x01000000;
        if opaque { flags = flags | 0x04000000; }
        return AkRayInstance(array<Array<F32,12>>(x.x,y.x,z.x,p.x,x.y,y.y,z.y,p.y,x.z,y.z,z.z,p.z),
            cast<U32>(material/4) | 0xff000000,flags,cast<U64>(shape));
    }

    fn ak_ray_instance(packet: &mut AkRayPacket, obj: AkGpuObject, part: AkRaySection) -> Unit {
        let instance: AkRayInstance = ak_ray_transform(obj,part.shape,part.material,part.opaque);
        let mut h: U64 = ak_sun_mix(packet.transforms,instance.reference);
        for k in 0..12 { h = ak_sun_mix(h,cast<U64>(bits(instance.matrix[k]))); }
        packet.transforms = ak_sun_mix(ak_sun_mix(h,cast<U64>(instance.custom)),cast<U64>(instance.flags));
        push(&mut packet.objects,instance);
    }

    // Texture content follows descriptor reloads. Hash the mesh itself so an
    // in-place edit with the same vertex/index counts also invalidates the BLAS.
    fn ak_ray_signature(batch: &AkGpuCollector, lib: &AkMeshLibrary) -> U64 {
        let mut placement: U64 = 1;
        return ak_ray_keys(batch,lib,&mut placement);
    }

    fn ak_ray_keys(batch: &AkGpuCollector, lib: &AkMeshLibrary, placement: &mut U64) -> U64 {
        let mut key: U64 = 1;
        if lib.policy.no_clusters { key = 2; }
        key = ak_sun_mix(key,cast<U64>(len(&batch.palettes)));
        key = ak_sun_mix(ak_sun_mix(key,lib.generation),lib.geometry_epoch);
        if batch.resident { key = ak_sun_mix(key,3); }
        let mut seen: Buffer<Bool> = buffer<Bool>(len(&lib.meshes));
        for b in 0..len(&batch.buckets) {
            let group: &AkGpuBucket = &batch.buckets[b];
            let k: AkMeshBinding = group.binding;
            let mesh: &AkMesh = &lib.meshes[k.mesh];
            key = ak_sun_mix(ak_sun_mix(key,cast<U64>(k.mesh)),cast<U64>(k.material));
            // A section stores the bucket index, so retain even the skipped
            // slots in the layout key. Meadow placement does not dirty the TLAS.
            if mesh.canopy.ground_cover { key = ak_sun_mix(key,U64(0x4D445739)); continue; }
            let terrain: Bool = len(&batch.terrain) != 0 && len(&mesh.patches) != 0;
            if terrain {
                // One section per instance and patch. A change of view selects
                // indices inside that layout and must not evict the whole BLAS pool.
                key = ak_sun_mix(ak_sun_mix(key,U64(0x54455252)),cast<U64>(len(&group.objects)));
                key = ak_sun_mix(ak_sun_mix(key,cast<U64>(len(&mesh.patches))),cast<U64>(len(&mesh.relief.vertices)));
            }
            if mesh.canopy.key != 0 {
                key = ak_sun_mix(ak_sun_mix(key,mesh.canopy.key),cast<U64>(bits(mesh.canopy.transmission)));
            }
            let mut count: USize = 1;
            if k.material == 0 && len(&mesh.ranges) != 0 { count = len(&mesh.ranges); }
            key = ak_sun_mix(key,cast<U64>(count));
            let mut wind: Bool = false;
            for j in 0..count {
                let mut slot: USize = k.material;
                if k.material == 0 && len(&mesh.ranges) != 0 {
                    let r: AkMeshRange = mesh.ranges[j];
                    slot = r.material;
                    key = ak_sun_mix(ak_sun_mix(key,cast<U64>(r.first)),cast<U64>(r.count));
                }
                let m: AkMeshMaterial = lib.materials[slot];
                key = ak_sun_mix(key,cast<U64>(slot));
                key = ak_sun_mix(ak_sun_mix(key,cast<U64>(m.effect)),cast<U64>(m.shader));
                if m.effect == 1 || m.effect == 2 { wind = true; }
                let map: AkTextureMap = m.texture;
                key = ak_sun_vec(ak_sun_vec(key,m.diffuse),m.surface.emission);
                key = ak_sun_vec(key,AkVec3(m.surface.roughness,m.surface.metallic,m.surface.opacity));
                key = ak_sun_vec(key,AkVec3(map.scale_u,map.scale_v,map.offset_u));
                key = ak_sun_mix(ak_sun_mix(key,cast<U64>(bits(map.offset_v))),cast<U64>(map.index));
                key = ak_sun_mix(ak_sun_mix(key,cast<U64>(m.maps.images[3])),cast<U64>(m.maps.clamp_mask));
                let mut flags: U64 = 0;
                if map.clamp_ { flags = 1; }
                if m.surface.particle || m.surface.blend { flags = flags+2; }
                key = ak_sun_mix(key,flags);
            }
            if len(&batch.poses) != 0 || wind || k.mesh == 8 || k.mesh == 9 || len(&group.objects) == 0 {
                key = ak_sun_mix(key,cast<U64>(len(&group.objects)));
            }
            let mapped: Bool = !lib.policy.no_clusters && (k.mesh == 8 || k.mesh == 9) &&
                len(&group.objects) >= 96 && len(&group.ray_order) == len(&group.objects) &&
                (k.material != 0 || len(&mesh.ranges) == 0) && ak_ray_stand(group,mesh,lib.materials[k.material]);
            if mapped { key = ak_sun_mix(key,U64(0x56454737)); }
            let mut h: U64 = ak_sun_mix(*placement,cast<U64>(len(&group.objects)));
            for j in 0..len(&group.objects) {
                let obj: AkGpuObject = group.objects[j];
                let s: AkVec3 = obj.scale;
                h = ak_sun_vec(ak_sun_vec(h,ak_ray_origin(&obj)),s);
                let q: AkQuat = ak_ray_orientation(&obj);
                h = ak_sun_mix(ak_sun_vec(h,AkVec3(q.x,q.y,q.z)),cast<U64>(bits(q.w)));
                if abs(s.x) < 0.0000001 || abs(s.y) < 0.0000001 || abs(s.z) < 0.0000001 { return 0; }
                if len(&batch.poses) != 0 {
                    // Only the palette assignment belongs to the layout. The
                    // actual deformed vertices have their own dirty ranges.
                    key = ak_sun_mix(key,cast<U64>(obj.pose));
                }
                if mapped {
                    // Stable membership owns the BLAS layout. Changes to the
                    // local pose belong to the per-cluster dirty test.
                    key = ak_sun_mix(key,cast<U64>(group.ray_order[j]));
                    h = ak_sun_mix(h,obj.stamp);
                } else {
                    if wind { key = ak_sun_mix(key,cast<U64>(bits(s.y))); }
                    if !lib.policy.no_clusters && (k.mesh == 8 || k.mesh == 9) && len(&group.objects) >= 96 {
                        key = ak_sun_mix(key,obj.stamp);
                    }
                }
            }
            *placement = h;
            if seen[k.mesh] { continue; }
            seen[k.mesh] = true;
            key = ak_sun_mix(ak_sun_mix(key,cast<U64>(len(&mesh.vertices))),cast<U64>(len(&mesh.indices)));
            // The raster mesh cache owns the generation of resident vertex/index data.
            if batch.resident { continue; }
            for j in 0..len(&mesh.vertices) {
                let v: AkMeshVertex = mesh.vertices[j];
                key = ak_sun_vec(ak_sun_vec(key,v.position),v.normal);
                key = ak_sun_mix(key,(cast<U64>(bits(v.u)) << 32) | cast<U64>(bits(v.v)));
            }
            for j in 0..len(&mesh.indices) { key = ak_sun_mix(key,cast<U64>(mesh.indices[j])); }
            if terrain {
                for j in 0..len(&mesh.relief.vertices) {
                    let v: AkMeshVertex = mesh.relief.vertices[j];
                    key = ak_sun_vec(ak_sun_vec(key,v.position),v.normal);
                    key = ak_sun_mix(key,(cast<U64>(bits(v.u)) << 32) | cast<U64>(bits(v.v)));
                }
                for j in 0..len(&mesh.relief.indices) { key = ak_sun_mix(key,cast<U64>(mesh.relief.indices[j])); }
                for j in 0..len(&mesh.levels) {
                    for k_ in 0..len(&mesh.levels[j].indices) { key = ak_sun_mix(key,cast<U64>(mesh.levels[j].indices[k_])); }
                }
            }
            if k.mesh == 8 || k.mesh == 9 { key = ak_sun_mix(key,cast<U64>(len(&mesh.rig.weights))); }
            if k.mesh == 9 && len(&mesh.levels) != 0 {
                for j in 0..len(&mesh.levels[0].indices) { key = ak_sun_mix(key,cast<U64>(mesh.levels[0].indices[j])); }
            }
        }
        return key;
    }

    // DLM resize grows to the exact length. Reserve in blocks so appending
    // hundreds of BLASes never copies the entire prefix per material or mesh.
    fn ak_ray_extend(packet: &mut AkRayPacket, size: USize) -> Unit {
        if size > packet.room {
            let mut room: USize = packet.room+packet.room/2+1024;
            if room < size { room = size; }
            resize(&mut packet.words,room);
            packet.room = room;
        }
        resize(&mut packet.words,size);
    }

    fn ak_ray_image(packet: &mut AkRayPacket, lib: &AkMeshLibrary, id: USize) -> USize {
        if id == 0 || id >= len(&lib.textures) { return 0; }
        if packet.images[id] != 0 { return packet.images[id]; }
        let tex: &AkTexture = &lib.textures[id];
        if len(&tex.levels) == 0 { return 0; }
        let mut mip: AkTextureLevel = tex.levels[0];
        for i in 1..len(&tex.levels) {
            if mip.width <= 1024 && mip.height <= 1024 { break; }
            mip = tex.levels[i];
        }
        let n: USize = mip.width*mip.height;
        if n == 0 || mip.offset+n > len(&tex.pixels) { return 0; }
        let at: USize = len(&packet.words);
        packet.images[id] = at;
        ak_ray_extend(packet,at+2+n);
        packet.words[at] = cast<U32>(mip.width); packet.words[at+1] = cast<U32>(mip.height);
        let mut filled: USize = 0;
        for j in 0..n {
            let rgba: U32 = tex.pixels[mip.offset+j];
            packet.words[at+2+j] = rgba;
            filled = filled+cast<USize>(rgba >> 31);
        }
        if filled == n { packet.coverage[id].uniform_ = 1; }
        else if filled == 0 { packet.coverage[id].uniform_ = 2; }
        return at;
    }

    fn ak_ray_vec(words: &mut Buffer<U32>, at: USize, v: AkVec3) -> Unit {
        words[at] = bits(v.x); words[at+1] = bits(v.y); words[at+2] = bits(v.z);
    }

    fn ak_ray_material(packet: &mut AkRayPacket, shape: AkRayShape, lib: &AkMeshLibrary, m: AkMeshMaterial) -> USize {
        let map: AkTextureMap = m.texture;
        let color: USize = ak_ray_image(packet,lib,map.index);
        let glow: USize = ak_ray_image(packet,lib,m.maps.images[3]);
        let at: USize = (len(&packet.words)+3)/4*4;
        ak_ray_extend(packet,at+20);
        packet.words[at] = cast<U32>(shape.vertex); packet.words[at+1] = cast<U32>(shape.index);
        packet.words[at+2] = cast<U32>(color); packet.words[at+3] = cast<U32>(glow);
        ak_ray_vec(&mut packet.words,at+4,m.diffuse);
        packet.words[at+7] = bits(m.surface.metallic);
        ak_ray_vec(&mut packet.words,at+8,m.surface.emission);
        packet.words[at+11] = bits(m.surface.roughness);
        packet.words[at+12] = bits(map.scale_u); packet.words[at+13] = bits(map.scale_v);
        packet.words[at+14] = bits(map.offset_u); packet.words[at+15] = bits(map.offset_v);
        let mut mask: U32 = 0;
        if color != 0 { mask = packet.coverage[map.index].uniform_ << 1; }
        if map.clamp_ { mask = mask | 1; }
        packet.words[at+16] = mask;
        packet.words[at+17] = m.maps.clamp_mask;
        packet.words[at+18] = 0;
        packet.words[at+19] = 0;
        return at;
    }

    fn ak_ray_solid(packet: &AkRayPacket, material: USize) -> Bool {
        return packet.words[material+2] == 0 || (packet.words[material+16] >> 1) == 1;
    }

    // Group pending jobs by the actual mip stored in the ray buffer. All
    // variants with the same UVs and index stream can share one map.
    fn ak_ray_mask_job(packet: &mut AkRayPacket, m: USize, id: USize, first: USize, count: USize) -> Unit {
        if packet.words[m+2] == 0 || packet.coverage[id].uniform_ != 0 || count == 0 { return; }
        let next: USize = packet.coverage[id].head;
        push(&mut packet.masks,AkRayMask(m,first,count,next));
        packet.coverage[id].head = len(&packet.masks);
    }

    record AkRayAlpha repr(C) { width: USize; height: USize; sums: Buffer<U32>; }

    // Binary summed area table with a one-texel repeat border. A bilinear
    // combination cannot cross 127.5 if every tap is on the same side.
    fn ak_ray_alpha(words: &Buffer<U32>, start: USize, alpha: &mut AkRayAlpha) -> Unit {
        let w: USize = cast<USize>(words[start]);
        let h: USize = cast<USize>(words[start+1]);
        alpha.width = w; alpha.height = h;
        let stride: USize = w+3;
        resize(&mut alpha.sums,stride*(h+3));
        for x in 0..stride { alpha.sums[x] = 0; }
        for y in 0..h+2 {
            alpha.sums[(y+1)*stride] = 0;
            let row: USize = start+2+((y+h-1)%h)*w;
            let mut sum: U32 = 0;
            for x in 0..w+2 {
                sum = sum+(words[row+(x+w-1)%w] >> 31);
                let prev: USize = y*stride+x+1;
                alpha.sums[prev+stride] = alpha.sums[prev]+sum;
            }
        }
    }

    // Return [first,last) in bordered texels. Keep the whole bilinear
    // footprint, padded for FP32 interpolation, UV scale/offset and flips.
    // Reject any wrap interval that cannot fit in the repeat border.
    fn ak_ray_span(low: F32, high: F32, extent: USize, edge: Bool) -> U32 {
        let n: F32 = cast<F32>(extent);
        let mut shift: F32 = 0.0;
        if !edge { shift = floor((low+high)*0.5); }
        let mut a: F32 = floor((low-shift-0.0001)*n-0.5)+1.0;
        let mut b: F32 = floor((high-shift+0.0001)*n-0.5)+3.0;
        if edge {
            a = ak_math_clamp(a,1.0,n);
            b = ak_math_clamp(b,2.0,n+1.0);
        } else if a < 0.0 || b > n+2.0 { return 0; }
        return cast<U32>(a) | (cast<U32>(b) << 16);
    }

    fn ak_ray_footprint(alpha: &AkRayAlpha, a: AkVec3, b: AkVec3, c: AkVec3, edge: Bool) -> U32 {
        let u: U32 = ak_ray_span(ak_raster_min(a.x,b.x,c.x),ak_raster_max(a.x,b.x,c.x),alpha.width,edge);
        let v: U32 = ak_ray_span(ak_raster_min(a.y,b.y,c.y),ak_raster_max(a.y,b.y,c.y),alpha.height,edge);
        if u == 0 || v == 0 { return 0; }
        let x0: USize = cast<USize>(u & 65535); let x1: USize = cast<USize>(u >> 16);
        let y0: USize = cast<USize>(v & 65535); let y1: USize = cast<USize>(v >> 16);
        let top: USize = y0*(alpha.width+3); let bottom: USize = y1*(alpha.width+3);
        let sum: U32 = (alpha.sums[bottom+x1]-alpha.sums[top+x1])-(alpha.sums[bottom+x0]-alpha.sums[top+x0]);
        if sum == 0 { return 2; }
        if sum == cast<U32>((x1-x0)*(y1-y0)) { return 1; }
        return 0;
    }

    // Four edge segments form rows of 7,5,3,1 microtriangles. Pack two
    // bits each in shader order: 0 exact test, 1 covered, 2 cut out.
    fn ak_ray_mask_triangle(words: &Buffer<U32>, alpha: &AkRayAlpha, m: USize, tri: USize) -> U32 {
        let edge: Bool = (words[m+16] & 1) != 0;
        let index: USize = cast<USize>(words[m+1])+3*tri;
        let su: F32 = from_bits<F32>(words[m+12]); let sv: F32 = from_bits<F32>(words[m+13]);
        let ou: F32 = from_bits<F32>(words[m+14]); let ov: F32 = from_bits<F32>(words[m+15]);
        if !(abs(su) <= 16.0 && abs(sv) <= 16.0 && abs(ou) <= 16.0 && abs(ov) <= 16.0) { return 0; }
        let mut uv: Array<AkVec3,3> = zero<Array<AkVec3,3>>();
        for i in 0..3 {
            let at: USize = cast<USize>(words[m])+8*cast<USize>(words[index+i])+6;
            if at+1 >= len(words) { return 0; }
            let u: F32 = from_bits<F32>(words[at]); let v: F32 = from_bits<F32>(words[at+1]);
            if !(abs(u) <= 16.0 && abs(v) <= 16.0 && abs(u*su) <= 16.0 && abs(v*sv) <= 16.0) { return 0; }
            uv[i] = AkVec3(u*su+ou,1.0-(v*sv+ov),0.0);
        }
        let whole: U32 = ak_ray_footprint(alpha,uv[0],uv[1],uv[2],edge);
        if whole != 0 { return whole*U32(0x55555555); }
        let dx: AkVec3 = ak_geo_scale(ak_geo_subtract(uv[1],uv[0]),0.25);
        let dy: AkVec3 = ak_geo_scale(ak_geo_subtract(uv[2],uv[0]),0.25);
        let mut mask: U32 = 0;
        for y in 0..4 {
            let row: AkVec3 = ak_geo_add(uv[0],ak_geo_scale(dy,cast<F32>(y)));
            for x in 0..(4-y) {
                let a: AkVec3 = ak_geo_add(row,ak_geo_scale(dx,cast<F32>(x)));
                let b: AkVec3 = ak_geo_add(a,dx); let c: AkVec3 = ak_geo_add(a,dy);
                let shift: U32 = cast<U32>(2*(y*(8-y)+2*x));
                mask = mask | (ak_ray_footprint(alpha,a,b,c,edge) << shift);
                if x+y < 3 {
                    mask = mask | (ak_ray_footprint(alpha,b,c,ak_geo_add(b,dy),edge) << (shift+2));
                }
            }
        }
        return mask;
    }

    // Append only after the mandatory payload. Bound scratch space to one
    // mip and the extra SSBO and cold build work to one million triangles.
    // If the device has no room, leave the original per-hit alpha test.
    fn ak_ray_micromaps(packet: &mut AkRayPacket, limit: U64) -> Unit {
        let mut budget: USize = 1048576;
        let mut alpha: AkRayAlpha = zero<AkRayAlpha>();
        for i in 0..len(&packet.coverage) {
            let mut job: USize = packet.coverage[i].head;
            if job == 0 { continue; }
            let image: USize = packet.images[i];
            if packet.words[image] > 1024 || packet.words[image+1] > 1024 { continue; }
            let mut ready: Bool = false;
            let mut last: AkRayMask = zero<AkRayMask>();
            while job != 0 {
                let item: AkRayMask = packet.masks[job-1];
                job = item.next;
                let m: USize = item.material;
                let old: USize = last.material;
                if old != 0 && last.first == item.first && last.count == item.count && packet.words[m+1] == packet.words[old+1] &&
                    (packet.words[m+16] & 1) == (packet.words[old+16] & 1) {
                    let mut same: Bool = true;
                    for k in 12..16 { if packet.words[m+k] != packet.words[old+k] { same = false; } }
                    if same { packet.words[m+16] = packet.words[old+16]; continue; }
                }
                let at: USize = len(&packet.words);
                let end: USize = at+item.count;
                if item.count > budget || end >= 0x80000000 || cast<U64>((end+3)/4)*16 > limit { continue; }
                if !ready { ak_ray_alpha(&packet.words,image,&mut alpha); ready = true; }
                budget = budget-item.count;
                ak_ray_extend(packet,end);
                let mut used: U32 = 0;
                for k in 0..item.count {
                    let mask: U32 = ak_ray_mask_triangle(&packet.words,&alpha,m,item.first+k);
                    packet.words[at+k] = mask;
                    used = used | mask;
                }
                if used == 0 { resize(&mut packet.words,at); }
                else { packet.words[m+16] = (cast<U32>(at-item.first) << 1) | (packet.words[m+16] & 1); }
                last = item;
            }
        }
    }

    fn ak_ray_vertices(words: &mut Buffer<U32>, vertex: USize, mesh: &AkMesh, effect: U32, size: F32, time: F64) -> U64 {
        return ak_ray_vertex_range(words,vertex,mesh,effect,size,time,len(&mesh.vertices));
    }

    fn ak_ray_vertex_range(words: &mut Buffer<U32>, vertex: USize, mesh: &AkMesh,
        effect: U32, size: F32, time: F64, n: USize) -> U64 {
        let mut positions: U64 = 1;
        for j in 0..n {
            let v: AkMeshVertex = ak_plant_wind(mesh.vertices[j],effect,size,time);
            let at: USize = vertex+8*j;
            ak_ray_vec(words,at,v.position);
            ak_ray_vec(words,at+3,v.normal);
            words[at+6] = bits(v.u); words[at+7] = bits(v.v);
            positions = ak_sun_vec(ak_sun_vec(positions,v.position),v.normal);
        }
        return positions;
    }

    fn ak_ray_shape(packet: &mut AkRayPacket, mesh: &AkMesh, first: USize, count: USize,
        effect: U32, size: F32, time: F64, dynamic_: Bool) -> USize {
        return ak_ray_shape_range(packet,mesh,first,count,effect,size,time,dynamic_,len(&mesh.vertices));
    }

    fn ak_ray_shape_range(packet: &mut AkRayPacket, mesh: &AkMesh, first: USize, count: USize,
        effect: U32, size: F32, time: F64, dynamic_: Bool, n: USize) -> USize {
        let vertex: USize = len(&packet.words);
        let index: USize = vertex+n*8;
        ak_ray_extend(packet,index+count);
        let positions: U64 = ak_ray_vertex_range(&mut packet.words,vertex,mesh,effect,size,time,n);
        let mut topology: U64 = cast<U64>(n);
        for j in 0..count {
            let k: U32 = mesh.indices[first+j];
            packet.words[index+j] = k;
            topology = ak_sun_mix(topology,cast<U64>(k));
        }
        push(&mut packet.shapes,AkRayShape(vertex,index,n,count/3,topology,positions,dynamic_,false,false,false,0,0,0,false,0));
        return len(&packet.shapes)-1;
    }

    fn ak_ray_terrain_capacity(mesh: &AkMesh, p: &AkTerrainPatch) -> USize {
        let mut n: USize = 0;
        for j in p.begin_block..p.end_block {
            let block: AkTerrainBlock = mesh.blocks[j];
            if block.detail > block.count { n = n+block.detail; }
            else { n = n+block.count; }
        }
        for l in 0..6 { if p.count[l] > n { n = p.count[l]; } }
        return n/3;
    }

    fn ak_ray_terrain_revision(choice: AkTerrainChoice) -> U64 {
        return ak_sun_mix(ak_sun_mix(1,cast<U64>(choice.level)),choice.detail);
    }

    // The hit descriptor and the acceleration structure point to the same
    // index stream. Only the live prefix is submitted to the Vulkan build.
    fn ak_ray_terrain_indices(packet: &mut AkRayPacket, mesh: &AkMesh, shape: &mut AkRayShape,
        choice: AkTerrainChoice, hot: Bool) -> Bool {
        if shape.source >= len(&mesh.patches) || choice.level >= 6 || choice.level > len(&mesh.levels) { return false; }
        let p: &AkTerrainPatch = &mesh.patches[shape.source];
        let start: USize = len(&packet.words);
        let end: USize = start+shape.capacity*3;
        ak_ray_extend(packet,end);
        let mut at: USize = start;
        let l: USize = choice.level;
        if l != 0 || choice.detail == 0 {
            let first: USize = p.first[l];
            let n: USize = p.count[l];
            if n > end-at { return false; }
            if l == 0 {
                if first+n > len(&mesh.indices) { return false; }
                ak_vk_plant_copy(&mut packet.words,at,slice(&mesh.indices,first,n));
            } else {
                if first+n > len(&mesh.levels[l-1].indices) { return false; }
                ak_vk_plant_copy(&mut packet.words,at,slice(&mesh.levels[l-1].indices,first,n));
            }
            at = at+n;
        } else {
            if p.end_block > p.begin_block+64 { return false; }
            for j in p.begin_block..p.end_block {
                let block: AkTerrainBlock = mesh.blocks[j];
                if (choice.detail & (U64(1) << cast<U64>(j-p.begin_block))) != 0 {
                    if block.detail == 0 || block.detail > end-at || block.fine+block.detail > len(&mesh.relief.indices) { return false; }
                    ak_vk_plant_copy(&mut packet.words,at,slice(&mesh.relief.indices,block.fine,block.detail));
                    at = at+block.detail;
                } else {
                    if block.count > end-at || block.first+block.count > len(&mesh.indices) { return false; }
                    ak_vk_plant_copy(&mut packet.words,at,slice(&mesh.indices,block.first,block.count));
                    at = at+block.count;
                }
            }
        }
        if at == start || (at-start)%3 != 0 { return false; }
        let mut topology: U64 = cast<U64>(shape.vertices);
        for i in start..at { topology = ak_sun_mix(topology,cast<U64>(packet.words[i])); }
        shape.primitives = (at-start)/3;
        shape.topology = topology;
        shape.revision = ak_ray_terrain_revision(choice);
        if hot { resize(&mut packet.words,at); }
        return true;
    }

    fn ak_ray_terrain_pack(packet: &mut AkRayPacket, batch: &AkGpuCollector, b: USize,
        lib: &AkMeshLibrary, first: USize, limit: U64) -> Bool {
        let group: &AkGpuBucket = &batch.buckets[b];
        let id: USize = group.binding.mesh;
        let mesh: &AkMesh = &lib.meshes[id];
        let material: AkMeshMaterial = lib.materials[group.binding.material];
        let patches: USize = len(&mesh.patches);
        if first+patches*len(&group.objects) > len(&batch.terrain) { return false; }
        if ak_material_blends(material.surface) || material.surface.particle { return true; }
        let n: USize = len(&mesh.vertices)+len(&mesh.relief.vertices);
        let mut vertex: USize = len(&packet.words);
        let mut points: U64 = 1;
        if packet.shared[id] != 0 {
            let shared: AkRayShape = packet.shapes[packet.shared[id]-1];
            vertex = shared.vertex; points = shared.points;
        } else {
            if cast<U64>(vertex+8*n)*4 > limit { return false; }
            ak_ray_extend(packet,vertex+8*n);
            points = ak_ray_vertices(&mut packet.words,vertex,mesh,0,1.0,0.0);
            for j in 0..len(&mesh.relief.vertices) {
                let v: AkMeshVertex = mesh.relief.vertices[j];
                let at: USize = vertex+8*(len(&mesh.vertices)+j);
                ak_ray_vec(&mut packet.words,at,v.position);
                ak_ray_vec(&mut packet.words,at+3,v.normal);
                packet.words[at+6] = bits(v.u); packet.words[at+7] = bits(v.v);
                points = ak_sun_vec(ak_sun_vec(points,v.position),v.normal);
            }
        }
        for i in 0..len(&group.objects) {
            let obj: AkGpuObject = group.objects[i];
            if abs(obj.scale.x) < 0.0000001 || abs(obj.scale.y) < 0.0000001 || abs(obj.scale.z) < 0.0000001 { continue; }
            for k in 0..patches {
                let cap: USize = ak_ray_terrain_capacity(mesh,&mesh.patches[k]);
                let index: USize = len(&packet.words);
                if cap == 0 || cast<U64>(index+cap*3)*4 > limit { return false; }
                let mut shape: AkRayShape = AkRayShape(vertex,index,n,0,0,points,true,false,false,false,k,0,0,false,cap);
                if !ak_ray_terrain_indices(packet,mesh,&mut shape,batch.terrain[first+i*patches+k],false) { return false; }
                let which: USize = len(&packet.shapes);
                if packet.shared[id] == 0 { packet.shared[id] = which+1; }
                push(&mut packet.shapes,shape);
                // A primitive micromap would become stale on a topology change.
                // Uniform coverage or exact per-hit UV testing remains valid.
                let desc: USize = ak_ray_material(packet,shape,lib,material);
                if desc/4 > 0xffffff || cast<U64>(len(&packet.words))*4 > limit { return false; }
                let solid: Bool = ak_ray_solid(packet,desc);
                let part: AkRaySection = AkRaySection(b,which,desc,solid,i,1,0,0);
                push(&mut packet.sections,part);
                ak_ray_instance(packet,obj,part);
            }
        }
        return true;
    }

    // A moving eye need not move any world-space TLAS instance. Check patch
    // selection even on stationary frames, appending only changed live indices.
    fn ak_ray_terrain_update(packet: &mut AkRayPacket, copies: &mut Buffer<VkBufferCopy>,
        sections: &Buffer<AkRaySection>, batch: &AkGpuCollector, lib: &AkMeshLibrary) -> Bool {
        if len(&batch.terrain) == 0 { return true; }
        let mut b: USize = 0;
        let mut first: USize = 0;
        for j in 0..len(sections) {
            let part: AkRaySection = sections[j];
            let mut shape: AkRayShape = packet.shapes[part.shape];
            if shape.capacity == 0 { continue; }
            while b < part.bucket {
                let prev: &AkGpuBucket = &batch.buckets[b];
                first = first+len(&prev.objects)*len(&lib.meshes[prev.binding.mesh].patches);
                b = b+1;
            }
            let mesh: &AkMesh = &lib.meshes[batch.buckets[b].binding.mesh];
            let cursor: USize = first+part.first*len(&mesh.patches)+shape.source;
            if cursor >= len(&batch.terrain) { return false; }
            let choice: AkTerrainChoice = batch.terrain[cursor];
            if shape.revision == ak_ray_terrain_revision(choice) { continue; }
            if !ak_ray_terrain_indices(packet,mesh,&mut shape,choice,true) { return false; }
            packet.shapes[part.shape] = shape;
            let offset: U64 = cast<U64>(shape.index)*4;
            push(copies,VkBufferCopy(offset,offset,cast<U64>(shape.primitives)*12));
        }
        return true;
    }

    // Hot path. Keep vertex destinations and material offsets from the cold
    // pack. Stage only changed vertex runs, including normal-only edits.
    fn ak_ray_skin(packet: &mut AkRayPacket, copies: &mut Buffer<VkBufferCopy>, sections: &Buffer<AkRaySection>,
        batch: &AkGpuCollector, lib: &AkMeshLibrary) -> Unit {
        for k in 0..len(sections) {
            let part: AkRaySection = sections[k];
            let group: &AkGpuBucket = &batch.buckets[part.bucket];
            let obj: AkGpuObject = group.objects[part.first];
            if obj.pose == 0 || part.rest != 0 { continue; }
            let mesh: &AkMesh = &lib.meshes[group.binding.mesh];
            let skin: AkMesh = ak_mesh_deform(mesh,&batch.poses[obj.pose-1]);
            let shape: AkRayShape = packet.shapes[part.shape];
            let start: USize = len(&packet.words);
            ak_ray_extend(packet,start+shape.vertices*8);
            let points: U64 = ak_ray_vertices(&mut packet.words,start,&skin,part.effect,obj.scale.y,lib.canvas_time);
            if points == shape.points { resize(&mut packet.words,start); continue; }
            packet.shapes[part.shape].points = points;
            let offset: U64 = cast<U64>(shape.vertex)*4;
            push(copies,VkBufferCopy(offset,offset,cast<U64>(shape.vertices)*32));
        }
    }

    // Palette offsets can move in the light buffer independently of the AS layout.
    // Compare actual skinning inputs, so a paused animation needs no dispatch or refit.
    fn ak_ray_pose_jobs(shapes: &mut Buffer<AkRayShape>, sections: &Buffer<AkRaySection>, batch: &AkGpuCollector,
        jobs: &mut Buffer<AkRayPoseJob>, force: Bool) -> Unit {
        for k in 0..len(sections) {
            let part: AkRaySection = sections[k];
            if part.rest == 0 { continue; }
            let i: USize = batch.buckets[part.bucket].objects[part.first].pose-1;
            let pose: &AkPose = &batch.poses[i];
            let mut tag: U64 = cast<U64>(len(&pose.joints));
            for j in 0..len(&pose.joints) {
                let m: AkMat4 = pose.joints[j];
                for c in 0..16 { tag = ak_sun_mix(tag,cast<U64>(bits(m.values[c]))); }
            }
            for j in 0..len(&pose.weights) { tag = ak_sun_mix(tag,cast<U64>(bits(pose.weights[j]))); }
            let shape: AkRayShape = shapes[part.shape];
            if !force && tag == shape.points { continue; }
            shapes[part.shape].points = tag;
            push(jobs,AkRayPoseJob(cast<U32>(part.rest),0,batch.palettes[i],cast<U32>(shape.vertices),cast<U32>(shape.vertex)));
        }
    }

    // Skinning and wind always start from the same immutable bind pose.
    fn ak_ray_rest(packet: &mut AkRayPacket, mesh: &AkMesh, id: USize) -> USize {
        let n: USize = len(&mesh.vertices);
        if packet.rest[id] == 0 {
            let src: USize = len(&packet.words);
            packet.rest[id] = src;
            ak_ray_extend(packet,src+n*6);
            for i in 0..n {
                ak_ray_vec(&mut packet.words,src+i*6,mesh.vertices[i].position);
                ak_ray_vec(&mut packet.words,src+i*6+3,mesh.vertices[i].normal);
            }
        }
        return packet.rest[id];
    }

    fn ak_ray_wind(packet: &mut AkRayPacket, mesh: &AkMesh, id: USize, shape: USize, effect: U32, size: F32) -> Unit {
        let n: USize = len(&mesh.vertices);
        let rest: USize = ak_ray_rest(packet,mesh,id);
        packet.shapes[shape].wind = true;
        let dst: USize = packet.shapes[shape].vertex;
        for i in 0..((n+63)/64) {
            let mut count: USize = n-i*64;
            if count > 64 { count = 64; }
            push(&mut packet.bends,cast<U32>(rest+i*384));
            push(&mut packet.bends,cast<U32>(dst+i*512));
            push(&mut packet.bends,cast<U32>(count) | (effect << 8));
            push(&mut packet.bends,bits(size));
        }
    }

    // Dense built-in stands only. Imported meshes, painted alpha cards,
    // custom shaders, skinned objects and partial ranges keep their exact path.
    fn ak_ray_stand(bucket: &AkGpuBucket, mesh: &AkMesh, m: AkMeshMaterial) -> Bool {
        if m.texture.index != 0 || m.shader != 0 || len(&mesh.rig.weights) != 0 { return false; }
        if bucket.binding.mesh == 8 && m.effect == 1 {
            if len(&mesh.vertices) != 77 || len(&mesh.indices) != 165 { return false; }
        } else if bucket.binding.mesh == 9 && m.effect == 2 {
            if len(&mesh.vertices) != 675 || len(&mesh.indices) != 2100 || len(&mesh.levels) == 0 ||
                len(&mesh.levels[0].indices) != 336 { return false; }
            for i in 0..336 { if mesh.levels[0].indices[i] >= 675 { return false; } }
        } else { return false; }
        for i in 0..len(&bucket.objects) {
            let obj: AkGpuObject = bucket.objects[i];
            if obj.pose != 0 || !(obj.scale.y >= 0.125 && obj.scale.y <= 4.0) ||
                abs(obj.scale.x) < 0.00001 || abs(obj.scale.z) < 0.00001 { return false; }
        }
        return true;
    }

    // The BLAS already contains the per-plant rotations in world axes.
    // Place it at the anchor without applying the anchor's own rotation.
    fn ak_ray_cluster_root(anchor: AkGpuObject) -> AkGpuObject {
        let mut item: AkGpuObject = anchor;
        if item.cell_space { item.caster.orientation = ak_geo_quat_identity(); }
        else { item.rotation = ak_geo_quat_multiply(anchor.rotation,ak_akari_inverse(anchor.caster.orientation)); }
        item.scale = AkVec3(1.0,1.0,1.0);
        return item;
    }

    fn ak_ray_revision(group: &AkGpuBucket, order: &Buffer<USize>, first: USize, n: USize) -> U64 {
        let mut h: U64 = 1;
        for i in 0..n { h = ak_sun_mix(h,group.objects[(*order)[first+i]].stamp); }
        return h;
    }

    fn ak_ray_boxes(packet: &mut AkRayPacket, group: &AkGpuBucket, order: &Buffer<USize>,
        first: USize, n: USize, start: USize, effect: U32, points: &mut U64) -> Bool {
        let anchor: AkGpuObject = group.objects[(*order)[first]];
        let data_: USize = start+6*n;
        let mut bounds: AkAabb = AkAabb(AkVec3(-0.85,-0.1,-0.85),AkVec3(0.85,1.15,0.85));
        if effect == 2 { bounds = AkAabb(AkVec3(-1.55,-0.3,-1.55),AkVec3(1.55,5.35,1.55)); }
        *points = 1;
        for i in 0..n {
            let obj: AkGpuObject = group.objects[(*order)[first+i]];
            let mut pos: AkVec3 = ak_geo_subtract(obj.caster.origin,anchor.caster.origin);
            if anchor.cell_space && obj.cell_space { pos = ak_geo_subtract(obj.cell_origin,anchor.cell_origin); }
            let q: AkQuat = ak_geo_quat_normalize(obj.caster.orientation);
            let m: AkMat4 = ak_transform_trs(pos,q,obj.scale);
            let box_: AkAabb = ak_transform_aabb(m,bounds);
            if !ak_geo_valid_aabb(box_) { return false; }
            ak_ray_vec(&mut packet.words,start+6*i,box_.minimum);
            ak_ray_vec(&mut packet.words,start+6*i+3,box_.maximum);
            *points = ak_sun_vec(ak_sun_vec(*points,box_.minimum),box_.maximum);
            let at: USize = data_+i*12;
            ak_ray_vec(&mut packet.words,at,pos);
            ak_ray_vec(&mut packet.words,at+4,obj.scale);
            ak_ray_vec(&mut packet.words,at+8,AkVec3(q.x,q.y,q.z));
            packet.words[at+11] = bits(q.w);
        }
        return true;
    }

    // Runs after the palette copies. A dirty group contributes one contiguous
    // AABB + local TRS upload to the same staging stream as deformed vertices.
    fn ak_ray_refit_forest(packet: &mut AkRayPacket, copies: &mut Buffer<VkBufferCopy>, sections: &Buffer<AkRaySection>,
        batch: &AkGpuCollector) -> Bool {
        for j in 0..len(sections) {
            let part: AkRaySection = sections[j];
            let shape: AkRayShape = packet.shapes[part.shape];
            if !shape.procedural { continue; }
            let group: &AkGpuBucket = &batch.buckets[part.bucket];
            if len(&group.ray_order) == 0 { continue; }
            if shape.source+part.count > len(&group.ray_order) || group.ray_order[shape.source] != part.first { return false; }
            let revision: U64 = ak_ray_revision(group,&group.ray_order,shape.source,part.count);
            if revision == shape.revision { continue; }
            let start: USize = len(&packet.words);
            ak_ray_extend(packet,start+18*part.count);
            let mut points: U64 = 1;
            if !ak_ray_boxes(packet,group,&group.ray_order,shape.source,part.count,start,part.effect,&mut points) { return false; }
            packet.shapes[part.shape].points = points;
            packet.shapes[part.shape].revision = revision;
            let at: U64 = cast<U64>(shape.vertex)*4;
            push(copies,VkBufferCopy(at,at,cast<U64>(part.count)*72));
        }
        return true;
    }

    fn ak_ray_cluster(packet: &mut AkRayPacket, group: &AkGpuBucket, bucket: USize, order: &Buffer<USize>,
        first: USize, n: USize, lib: &AkMeshLibrary, material: AkMeshMaterial) -> Bool {
        let index: USize = (*order)[first];
        let anchor: AkGpuObject = group.objects[index];
        let start: USize = (len(&packet.words)+1)/2*2;
        let data_: USize = start+6*n;
        ak_ray_extend(packet,data_+12*n);
        let mut points: U64 = 1;
        if !ak_ray_boxes(packet,group,order,first,n,start,material.effect,&mut points) { return false; }
        let revision: U64 = ak_ray_revision(group,order,first,n);
        let shape: AkRayShape = AkRayShape(start,data_,n,n,U64(0xaabb0000)+cast<U64>(n),points,true,false,true,false,first,revision,0,false,0);
        let id: USize = len(&packet.shapes);
        push(&mut packet.shapes,shape);
        let desc: USize = ak_ray_material(packet,shape,lib,material);
        if desc/4 > 0xffffff { return false; }
        packet.words[desc+18] = material.effect;
        let part: AkRaySection = AkRaySection(bucket,id,desc,false,index,n,material.effect,0);
        push(&mut packet.sections,part);
        ak_ray_instance(packet,ak_ray_cluster_root(anchor),part);
        packet.clusters = packet.clusters+1;
        return true;
    }

    fn ak_ray_forest(packet: &mut AkRayPacket, group: &AkGpuBucket, bucket: USize,
        lib: &AkMeshLibrary, material: AkMeshMaterial, limit: U64) -> Bool {
        let mut order: AkGrassOrder = zero<AkGrassOrder>();
        let root: AkVec3 = group.objects[0].caster.origin;
        let origin: AkWorldPosition = ak_world_make(-cast<F64>(root.x),-cast<F64>(root.y),-cast<F64>(root.z),1024.0);
        let sorted: Bool = len(&group.ray_order) == len(&group.objects);
        if !sorted { ak_grass_sort(&mut order,group,origin); }
        let mut first: USize = 0;
        while first < len(&group.objects) {
            let mut n: USize = len(&group.objects)-first;
            if n > 128 { n = 128; }
            let mut ok: Bool = false;
            if sorted { ok = ak_ray_cluster(packet,group,bucket,&group.ray_order,first,n,lib,material); }
            else { ok = ak_ray_cluster(packet,group,bucket,&order.order,first,n,lib,material); }
            if !ok || cast<U64>(len(&packet.words))*4 > limit { return false; }
            first = first+n;
        }
        return true;
    }

    fn ak_ray_proxy(mesh: &AkMesh, kind: U32) -> AkMesh {
        let mut proxy: AkMesh = zero<AkMesh>();
        if kind == 1 {
            // Retain every blade, its roots, bend and tip.
            for j in 0..11 {
                let k: U32 = cast<U32>(j*5);
                for i in 0..7 {
                    if i != 2 && i != 3 { push(&mut proxy.vertices,mesh.vertices[j*7+i]); }
                }
                ak_mesh_triangle(&mut proxy,k,k+2,k+1);
                ak_mesh_triangle(&mut proxy,k+1,k+2,k+3);
                ak_mesh_triangle(&mut proxy,k+2,k+4,k+3);
            }
        } else {
            // Compact the trunk and all seven crowns of the first pine LOD.
            let mut remap: Buffer<U32> = buffer<U32>(len(&mesh.vertices));
            for i in 0..len(&mesh.levels[0].indices) {
                let k: USize = cast<USize>(mesh.levels[0].indices[i]);
                if remap[k] == 0 {
                    push(&mut proxy.vertices,mesh.vertices[k]);
                    remap[k] = cast<U32>(len(&proxy.vertices));
                }
                push(&mut proxy.indices,remap[k]-1);
            }
        }
        return move proxy;
    }

    fn ak_ray_packet(packet: &mut AkRayPacket, batch: &AkGpuCollector, lib: &AkMeshLibrary,
        limit: U64) -> AkVkStatus {
        return ak_ray_pack(packet,batch,lib,limit,false);
    }

    fn ak_ray_header(p: AkGpuPolicy) -> Array<U32,4> {
        let mut words: Array<U32,4> = zero<Array<U32,4>>();
        let mut reach: USize = p.ray_range;
        if reach == 0 { reach = 128; }
        words[0] = p.rays; words[1] = bits(cast<F32>(reach));
        if p.no_shadows { words[0] = p.rays & 6; words[2] = 1; }
        else if p.rt_soft && (p.rays & 1) != 0 { words[0] = words[0] | (p.rt_penumbra << 8); }
        if p.no_local { words[3] = 1; }
        return words;
    }

    // TreeGen stores other LODs in the same vertex buffer after LOD0. Keep
    // all LOD0 triangles, one BLAS per recipe and one TLAS instance per tree.
    fn ak_ray_tree_size(group: &AkGpuBucket, mesh: &AkMesh, lib: &AkMeshLibrary) -> USize {
        if mesh.canopy.key == 0 || len(&mesh.rig.weights) != 0 || len(&group.objects) == 0 { return 0; }
        let mut count: USize = 0;
        for i in 0..len(&mesh.ranges) {
            let r: AkMeshRange = mesh.ranges[i];
            if r.count == 0 { continue; }
            if r.first != count || r.count%3 != 0 || r.material >= len(&lib.materials) { return 0; }
            let m: AkMeshMaterial = lib.materials[r.material];
            if m.effect != 0 || m.shader != 0 || m.surface.particle || ak_material_blends(m.surface) { return 0; }
            count = count+r.count;
        }
        if count == 0 || count != len(&mesh.indices) { return 0; }
        for i in 0..len(&group.objects) {
            let s: AkVec3 = group.objects[i].scale;
            if group.objects[i].pose != 0 || abs(s.x) < 0.0000001 || abs(s.y) < 0.0000001 || abs(s.z) < 0.0000001 { return 0; }
        }
        let mut n: USize = 0;
        for i in 0..count {
            let end: USize = cast<USize>(mesh.indices[i])+1;
            if end > n { n = end; }
        }
        if n > len(&mesh.vertices) { return 0; }
        return n;
    }

    // +18 carries 1/2 for procedural stands. Tagged TreeGen leaf
    // sections store a separate flag and their authored optical gain.
    fn ak_ray_leaf(packet: &mut AkRayPacket, mesh: &AkMesh, shape: USize, first: USize, material: USize) -> Bool {
        if mesh.canopy.key == 0 || mesh.canopy.transmission <= 0.0 { return false; }
        let vertex: USize = cast<USize>(mesh.indices[first]);
        if vertex >= len(&mesh.canopy.tint) || (mesh.canopy.tint[vertex] >> 30) != 1 { return false; }
        packet.words[material+18] = U32(0x80000000) | bits(mesh.canopy.transmission);
        packet.shapes[shape].thin = true;
        return true;
    }

    fn ak_ray_tree(packet: &mut AkRayPacket, group: &AkGpuBucket, b: USize, mesh: &AkMesh,
        lib: &AkMeshLibrary, n: USize, limit: U64) -> Bool {
        let count: USize = len(&mesh.indices);
        let bytes: U64 = cast<U64>(len(&packet.words)+n*8+count+count/3)*4;
        if bytes > limit { return false; }
        let shape: USize = ak_ray_shape_range(packet,mesh,0,count,0,1.0,0.0,false,n);
        let table: USize = len(&packet.words);
        ak_ray_extend(packet,table+count/3);
        let mut descriptor: USize = 0;
        let mut opaque: Bool = true;
        let mut prefix: USize = 0; let mut suffix: USize = 0;
        for i in 0..len(&mesh.ranges) {
            let r: AkMeshRange = mesh.ranges[i];
            if r.count == 0 { continue; }
            let geometry: AkRayShape = packet.shapes[shape];
            let material: USize = ak_ray_material(packet,geometry,lib,lib.materials[r.material]);
            if material/4 > 0xffffff || cast<U64>(len(&packet.words))*4 > limit { return false; }
            if descriptor == 0 { descriptor = material; }
            ak_ray_mask_job(packet,material,lib.materials[r.material].texture.index,r.first/3,r.count/3);
            let leaf: Bool = ak_ray_leaf(packet,mesh,shape,r.first,material);
            if !leaf && ak_ray_solid(packet,material) {
                if opaque { prefix = prefix+r.count/3; }
                suffix = suffix+r.count/3;
            } else { opaque = false; suffix = 0; }
            let at: USize = table+r.first/3;
            for k in 0..(r.count/3) { packet.words[at+k] = cast<U32>(material); }
            packet.tree_sections = packet.tree_sections+1;
        }
        // Expose the longest contiguous opaque end to hardware traversal.
        // Preserve every index and the original triangle-to-material lookup.
        // +17 low bits select texture clamp modes. Its upper bits restore
        // the original primitive ID for geometry 1 in the query shaders.
        if !opaque && (prefix != 0 || suffix != 0) && count/3 <= 0x0fffffff {
            let mut boundary: USize = prefix;
            if suffix > prefix { boundary = count/3-suffix; }
            packet.shapes[shape].boundary = boundary;
            packet.shapes[shape].solid_first = prefix >= suffix;
            packet.words[descriptor+17] = (packet.words[descriptor+17] & 15) | (cast<U32>(boundary) << 4);
        }
        packet.words[descriptor+19] = cast<U32>(table);
        let part: AkRaySection = AkRaySection(b,shape,descriptor,opaque,0,0,0,0);
        push(&mut packet.sections,part);
        for i in 0..len(&group.objects) { ak_ray_instance(packet,group.objects[i],part); }
        return true;
    }

    // Only the engine's own dense cover and meadow bindings are eligible.
    // Preserve all triangles, UVs, alpha textures and full precision TLAS scales.
    fn ak_ray_cover(group: &AkGpuBucket, mesh: &AkMesh, lib: &AkMeshLibrary, m: AkMeshMaterial) -> Bool {
        if m.effect != 1 || m.shader != 0 || len(&group.objects) < 32 || len(&mesh.rig.weights) != 0 { return false; }
        let k: AkMeshBinding = group.binding;
        let mut known: Bool = false;
        for i in 0..6 {
            let b: AkMeshBinding = lib.ground.cover_assets[i];
            if b.mesh == k.mesh && b.material == k.material { known = true; break; }
        }
        for i in 0..4 {
            if k.mesh == lib.ground.blades[i] && k.material == lib.ground.grass+i { known = true; break; }
        }
        if !known { return false; }
        for i in 0..len(&group.objects) {
            let item: AkGpuObject = group.objects[i];
            if item.pose != 0 || !(item.scale.y > 0.0 && item.scale.y <= 4.0) { return false; }
        }
        return true;
    }

    fn ak_ray_pack(packet: &mut AkRayPacket, batch: &AkGpuCollector, lib: &AkMeshLibrary,
        limit: U64, gpu_wind: Bool) -> AkVkStatus {
        let header: Array<U32,4> = ak_ray_header(lib.policy);
        packet.words = buffer<U32>(4);
        for k in 0..4 { packet.words[k] = header[k]; }
        packet.images = buffer<USize>(len(&lib.textures));
        packet.coverage = buffer<AkRayCoverage>(len(&lib.textures));
        packet.shared = buffer<USize>(len(&lib.meshes));
        if gpu_wind { packet.rest = buffer<USize>(len(&lib.meshes)+2); }
        // Terrain tint splits each species across material buckets. Decide
        // density once per species and share geometry across all its tints.
        let mut grass: USize = 0; let mut pine: USize = 0;
        for i in 0..len(&batch.buckets) {
            let group: &AkGpuBucket = &batch.buckets[i];
            if group.binding.mesh == 8 { grass = grass+len(&group.objects); }
            if group.binding.mesh == 9 { pine = pine+len(&group.objects); }
        }
        let mut proxies: Buffer<AkMesh> = buffer<AkMesh>(2);
        let mut variants: Array<USize,514> = zero<Array<USize,514>>();
        let mut terrain: USize = 0;
        for b in 0..len(&batch.buckets) {
            let bucket: &AkGpuBucket = &batch.buckets[b];
            let key: AkMeshBinding = bucket.binding;
            let mesh: &AkMesh = &lib.meshes[key.mesh];
            // As in the raster shadow pass, akMeadow is a receiver only.
            // Its camera-facing, terrain-displaced vertices do not represent
            // world-space geometry before meadowTransform runs on the GPU.
            if mesh.canopy.ground_cover { continue; }
            if len(&batch.terrain) != 0 && len(&mesh.patches) != 0 {
                if !ak_ray_terrain_pack(packet,batch,b,lib,terrain,limit) { return AkVkStatus(-1003,"Vulkan terrain hit buffer range"); }
                terrain = terrain+len(&bucket.objects)*len(&mesh.patches);
                continue;
            }
            let sections: Bool = key.material == 0 && len(&mesh.ranges) != 0;
            let mut parts: USize = 1;
            if sections { parts = len(&mesh.ranges); }
            if sections && !lib.policy.no_clusters {
                let n: USize = ak_ray_tree_size(bucket,mesh,lib);
                if n != 0 {
                    if !ak_ray_tree(packet,bucket,b,mesh,lib,n,limit) { return AkVkStatus(-1003,"Vulkan tree hit buffer range"); }
                    continue;
                }
            }
            for j in 0..parts {
                let mut range: AkMeshRange = AkMeshRange(0,len(&mesh.indices),key.material);
                if sections { range = mesh.ranges[j]; }
                let m: AkMeshMaterial = lib.materials[range.material];
                if ak_material_blends(m.surface) || m.surface.particle || range.count < 3 { continue; }
                let wind: Bool = m.effect == 1 || m.effect == 2;
                let shared: Bool = range.first == 0 && range.count == len(&mesh.indices) && !wind;
                let dense: Bool = (key.mesh == 8 && grass >= 32) || (key.mesh == 9 && pine >= 32);
                let stand: Bool = dense && wind && !sections && ak_ray_stand(bucket,mesh,m);
                if gpu_wind && stand && !lib.policy.no_clusters && len(&bucket.objects) >= 96 {
                    if !ak_ray_forest(packet,bucket,b,lib,m,limit) { return AkVkStatus(-1003,"Vulkan forest range"); }
                    continue;
                }
                let mut lane: USize = 0;
                let cover: Bool = !sections && !stand && !lib.policy.no_clusters && ak_ray_cover(bucket,mesh,lib,m);
                let mut materials: Array<USize,513> = zero<Array<USize,513>>();
                let mut shapes: Array<USize,513> = zero<Array<USize,513>>();
                let mut first_shape: USize = 0;
                if stand {
                    lane = cast<USize>(m.effect)-1;
                    if len(&proxies[lane].vertices) == 0 { proxies[lane] = ak_ray_proxy(mesh,m.effect); }
                }
                let mut shape: USize = 0;
                let mut desc: USize = 0;
                let mut height: F32 = 0.0;
                for i in 0..len(&bucket.objects) {
                    let obj: AkGpuObject = bucket.objects[i];
                    if abs(obj.scale.x) < 0.0000001 || abs(obj.scale.y) < 0.0000001 || abs(obj.scale.z) < 0.0000001 { continue; }
                    // Quantize only the wind phase driver, by at most 1/128.
                    let mut size: F32 = obj.scale.y;
                    if stand { size = floor(size*64.0+0.5)/64.0; }
                    if cover {
                        // Only the wind driver is rounded, by at most 1/256.
                        size = floor(size*128.0+0.5)/128.0;
                        packet.wind_instances = packet.wind_instances+1;
                    }
                    if desc == 0 || obj.pose != 0 || (i != 0 && bucket.objects[i-1].pose != 0) || (wind && height != size) {
                        height = size;
                        let mut phase: USize = 0;
                        let mut rest: USize = 0;
                        if stand {
                            phase = cast<USize>(size*64.0);
                            let slot: USize = lane*257+phase;
                            if variants[slot] == 0 {
                                let proxy: &AkMesh = &proxies[lane];
                                let n: USize = len(&proxy.indices);
                                if gpu_wind {
                                    shape = ak_ray_shape(packet,proxy,0,n,0,size,0.0,true);
                                    ak_ray_wind(packet,proxy,len(&lib.meshes)+lane,shape,m.effect,size);
                                } else { shape = ak_ray_shape(packet,proxy,0,n,m.effect,size,lib.canvas_time,true); }
                                variants[slot] = shape+1;
                            }
                            shape = variants[slot]-1;
                        } else if cover {
                            phase = cast<USize>(size*128.0);
                            if shapes[phase] == 0 {
                                let mut effect: U32 = m.effect;
                                if gpu_wind { effect = 0; }
                                if first_shape == 0 {
                                    shape = ak_ray_shape(packet,mesh,range.first,range.count,effect,size,lib.canvas_time,true);
                                    first_shape = shape+1;
                                } else {
                                    // Share topology across phases, only positions and normals bend.
                                    let mut variant: AkRayShape = packet.shapes[first_shape-1];
                                    variant.vertex = len(&packet.words);
                                    ak_ray_extend(packet,variant.vertex+8*variant.vertices);
                                    variant.points = ak_ray_vertices(&mut packet.words,variant.vertex,mesh,effect,size,lib.canvas_time);
                                    shape = len(&packet.shapes);
                                    push(&mut packet.shapes,variant);
                                }
                                if gpu_wind { ak_ray_wind(packet,mesh,key.mesh,shape,m.effect,size); }
                                shapes[phase] = shape+1;
                                packet.wind_variants = packet.wind_variants+1;
                            }
                            shape = shapes[phase]-1;
                        } else if obj.pose != 0 && !wind && gpu_wind && obj.pose <= len(&batch.palettes) &&
                            batch.palettes[obj.pose-1] != 0 && len(&mesh.vertices) <= 4194240 {
                            shape = ak_ray_shape(packet,mesh,range.first,range.count,0,height,0.0,true);
                            rest = ak_ray_rest(packet,mesh,key.mesh);
                        } else if obj.pose != 0 {
                            let skin: AkMesh = ak_mesh_deform(mesh,&batch.poses[obj.pose-1]);
                            shape = ak_ray_shape(packet,&skin,range.first,range.count,m.effect,height,lib.canvas_time,true);
                        } else if shared && packet.shared[key.mesh] != 0 {
                            shape = packet.shared[key.mesh]-1;
                        } else if wind && gpu_wind {
                            shape = ak_ray_shape(packet,mesh,range.first,range.count,0,height,0.0,true);
                            ak_ray_wind(packet,mesh,key.mesh,shape,m.effect,height);
                        } else {
                            shape = ak_ray_shape(packet,mesh,range.first,range.count,m.effect,height,lib.canvas_time,wind);
                            if shared { packet.shared[key.mesh] = shape+1; }
                        }
                        if (stand || cover) && materials[phase] != 0 { desc = materials[phase]; }
                        else {
                            let geometry: AkRayShape = packet.shapes[shape];
                            desc = ak_ray_material(packet,geometry,lib,m);
                            ak_ray_mask_job(packet,desc,m.texture.index,0,geometry.primitives);
                            if stand || cover { materials[phase] = desc; }
                        }
                        if desc/4 > 0xffffff || cast<U64>(len(&packet.words))*4 > limit {
                            return AkVkStatus(-1003,"Vulkan ray hit buffer range");
                        }
                        let leaf: Bool = sections && ak_ray_leaf(packet,mesh,shape,range.first,desc);
                        let solid: Bool = !leaf && ak_ray_solid(packet,desc);
                        push(&mut packet.sections,AkRaySection(b,shape,desc,solid,i,0,m.effect,rest));
                    }
                    if wind || len(&batch.poses) != 0 {
                        let at: USize = len(&packet.sections)-1;
                        packet.sections[at].count = packet.sections[at].count+1;
                    }
                    let part: AkRaySection = packet.sections[len(&packet.sections)-1];
                    ak_ray_instance(packet,obj,part);
                }
            }
        }
        if len(&packet.bends) != 0 {
            let at: USize = len(&packet.words);
            packet.wind_base = at;
            let end: USize = at+len(&packet.bends);
            ak_ray_extend(packet,end);
            for i in 0..len(&packet.bends) { packet.words[at+i] = packet.bends[i]; }
        }
        if cast<U64>((len(&packet.words)+3)/4)*16 > limit { return AkVkStatus(-1003,"Vulkan ray hit buffer range"); }
        ak_ray_micromaps(packet,limit);
        let mut hash: U64 = cast<U64>(len(&packet.words));
        for i in 4..len(&packet.words) { hash = ak_sun_mix(hash,cast<U64>(packet.words[i])); }
        packet.content = hash;
        return ak_vk_ok();
    }
}
