module ak.vk_rt_scene
import ak.vk_scene

native {
    record AkRayShape repr(C) {
        vertex: USize; index: USize; vertices: USize; primitives: USize;
        topology: U64; points: U64; dynamic_: Bool; wind: Bool; procedural: Bool;
    }
    // VkAccelerationStructureInstanceKHR, row-major object-to-view transform.
    record AkRayInstance repr(C) { matrix: Array<F32,12>; custom: U32; flags: U32; reference: U64; }
    record AkRaySection repr(C) {
        bucket: USize; shape: USize; material: USize; opaque: Bool;
        first: USize; count: USize; effect: U32; rest: USize;
    }
    record AkRayPoseJob repr(C) { source: U32; time: U32; palette: U32; count: U32; dest: U32; }
    record AkRayPacket repr(C) {
        sections: Buffer<AkRaySection>;
        words: Buffer<U32>; shapes: Buffer<AkRayShape>; objects: Buffer<AkRayInstance>;
        images: Buffer<USize>; shared: Buffer<USize>; transforms: U64; content: U64;
        rest: Buffer<USize>; bends: Buffer<U32>; wind_base: USize; room: USize; clusters: USize;
    }

    fn ak_ray_transform(item: AkGpuObject, shape: USize, material: USize, opaque: Bool) -> AkRayInstance {
        // Scaled basis columns of ak_geo_rotate. Normalize once per instance
        // and keep the multiplication order of each nonzero component.
        let q: AkQuat = ak_geo_quat_normalize(item.rotation);
        let u: AkVec3 = AkVec3(q.x,q.y,q.z);
        let d: F32 = q.w*q.w-ak_geo_dot(u,u);
        let w: F32 = 2.0*q.w;
        let s: AkVec3 = item.scale;
        let a: F32 = 2.0*(q.x*s.x); let b: F32 = 2.0*(q.y*s.y); let c: F32 = 2.0*(q.z*s.z);
        let x: AkVec3 = AkVec3(q.x*a+s.x*d,q.y*a+(q.z*s.x)*w,q.z*a-(q.y*s.x)*w);
        let y: AkVec3 = AkVec3(q.x*b-(q.z*s.y)*w,q.y*b+s.y*d,q.z*b+(q.x*s.y)*w);
        let z: AkVec3 = AkVec3(q.x*c+(q.y*s.z)*w,q.y*c-(q.x*s.z)*w,q.z*c+s.z*d);
        let p: AkVec3 = item.position;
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
            let mut h: U64 = ak_sun_mix(*placement,cast<U64>(len(&group.objects)));
            for j in 0..len(&group.objects) {
                let obj: AkGpuObject = group.objects[j];
                let s: AkVec3 = obj.scale;
                h = ak_sun_vec(ak_sun_vec(h,obj.position),s);
                let q: AkQuat = obj.rotation;
                h = ak_sun_mix(ak_sun_vec(h,AkVec3(q.x,q.y,q.z)),cast<U64>(bits(q.w)));
                if abs(s.x) < 0.0000001 || abs(s.y) < 0.0000001 || abs(s.z) < 0.0000001 { return 0; }
                if len(&batch.poses) != 0 {
                    // Only the palette assignment belongs to the layout. The
                    // actual deformed vertices have their own dirty ranges.
                    key = ak_sun_mix(key,cast<U64>(obj.pose));
                }
                if wind { key = ak_sun_mix(key,cast<U64>(bits(s.y))); }
                if !lib.policy.no_clusters && (k.mesh == 8 || k.mesh == 9) && len(&group.objects) >= 96 {
                    key = ak_sun_mix(key,obj.stamp);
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
        for j in 0..n { packet.words[at+2+j] = tex.pixels[mip.offset+j]; }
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
        if map.clamp_ { packet.words[at+16] = 1; }
        packet.words[at+17] = m.maps.clamp_mask;
        return at;
    }

    fn ak_ray_vertices(words: &mut Buffer<U32>, vertex: USize, mesh: &AkMesh, effect: U32, size: F32, time: F64) -> U64 {
        let mut positions: U64 = 1;
        for j in 0..len(&mesh.vertices) {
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
        let vertex: USize = len(&packet.words);
        let n: USize = len(&mesh.vertices);
        let index: USize = vertex+n*8;
        ak_ray_extend(packet,index+count);
        let positions: U64 = ak_ray_vertices(&mut packet.words,vertex,mesh,effect,size,time);
        let mut topology: U64 = cast<U64>(n);
        for j in 0..count {
            let k: U32 = mesh.indices[first+j];
            packet.words[index+j] = k;
            topology = ak_sun_mix(topology,cast<U64>(k));
        }
        push(&mut packet.shapes,AkRayShape(vertex,index,n,count/3,topology,positions,dynamic_,false,false));
        return len(&packet.shapes)-1;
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
            if obj.pose != 0 || !(obj.scale.y >= 0.125 && obj.scale.y <= 4.0) { return false; }
        }
        return true;
    }

    // Reconstruct a translation-only cluster in world axes. The TLAS applies
    // the view rotation once, so a camera pan does not refit the local BLAS.
    fn ak_ray_cluster_root(anchor: AkGpuObject) -> AkGpuObject {
        let mut item: AkGpuObject = anchor;
        item.rotation = ak_geo_quat_multiply(anchor.rotation,ak_akari_inverse(anchor.caster.orientation));
        item.scale = AkVec3(1.0,1.0,1.0);
        return item;
    }

    fn ak_ray_cluster(packet: &mut AkRayPacket, group: &AkGpuBucket, bucket: USize, order: &AkGrassOrder,
        first: USize, n: USize, lib: &AkMeshLibrary, material: AkMeshMaterial) -> Bool {
        let index: USize = order.order[first];
        let anchor: AkGpuObject = group.objects[index];
        let start: USize = (len(&packet.words)+1)/2*2;
        let data_: USize = start+6*n;
        ak_ray_extend(packet,data_+12*n);
        let mut bounds: AkAabb = AkAabb(AkVec3(-0.85,-0.1,-0.85),AkVec3(0.85,1.15,0.85));
        if material.effect == 2 { bounds = AkAabb(AkVec3(-1.55,-0.3,-1.55),AkVec3(1.55,5.35,1.55)); }
        let mut points: U64 = 1;
        for i in 0..n {
            let obj: AkGpuObject = group.objects[order.order[first+i]];
            let pos: AkVec3 = ak_geo_subtract(obj.caster.origin,anchor.caster.origin);
            let q: AkQuat = ak_geo_quat_normalize(obj.caster.orientation);
            let m: AkMat4 = ak_transform_trs(pos,q,obj.scale);
            let box_: AkAabb = ak_transform_aabb(m,bounds);
            if !ak_geo_valid_aabb(box_) { return false; }
            ak_ray_vec(&mut packet.words,start+6*i,box_.minimum);
            ak_ray_vec(&mut packet.words,start+6*i+3,box_.maximum);
            points = ak_sun_vec(ak_sun_vec(points,box_.minimum),box_.maximum);
            let at: USize = data_+i*12;
            ak_ray_vec(&mut packet.words,at,pos);
            ak_ray_vec(&mut packet.words,at+4,obj.scale);
            ak_ray_vec(&mut packet.words,at+8,AkVec3(q.x,q.y,q.z));
            packet.words[at+11] = bits(q.w);
        }
        let shape: AkRayShape = AkRayShape(start,data_,n,n,U64(0xaabb0000)+cast<U64>(n),points,true,false,true);
        let id: USize = len(&packet.shapes);
        push(&mut packet.shapes,shape);
        let desc: USize = ak_ray_material(packet,shape,lib,material);
        if desc/4 > 0xffffff { return false; }
        packet.words[desc+18] = material.effect;
        let part: AkRaySection = AkRaySection(bucket,id,desc,false,index,n,0,0);
        push(&mut packet.sections,part);
        ak_ray_instance(packet,ak_ray_cluster_root(anchor),part);
        packet.clusters = packet.clusters+1;
        return true;
    }

    fn ak_ray_forest(packet: &mut AkRayPacket, group: &AkGpuBucket, bucket: USize, mesh: &AkMesh,
        lib: &AkMeshLibrary, material: AkMeshMaterial, limit: U64) -> Bool {
        let mut order: AkGrassOrder = zero<AkGrassOrder>();
        let root: AkVec3 = group.objects[0].caster.origin;
        let origin: AkWorldPosition = ak_world_make(-cast<F64>(root.x),-cast<F64>(root.y),-cast<F64>(root.z),1024.0);
        ak_grass_order(&mut order,group,mesh.bounds,origin);
        let mut first: USize = 0;
        while first < len(&group.objects) {
            let mut n: USize = len(&group.objects)-first;
            if n > 128 { n = 128; }
            if !ak_ray_cluster(packet,group,bucket,&order,first,n,lib,material) ||
                cast<U64>(len(&packet.words))*4 > limit { return false; }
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

    fn ak_ray_pack(packet: &mut AkRayPacket, batch: &AkGpuCollector, lib: &AkMeshLibrary,
        limit: U64, gpu_wind: Bool) -> AkVkStatus {
        let header: Array<U32,4> = ak_ray_header(lib.policy);
        packet.words = buffer<U32>(4);
        for k in 0..4 { packet.words[k] = header[k]; }
        packet.images = buffer<USize>(len(&lib.textures));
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
        for b in 0..len(&batch.buckets) {
            let bucket: &AkGpuBucket = &batch.buckets[b];
            let key: AkMeshBinding = bucket.binding;
            let mesh: &AkMesh = &lib.meshes[key.mesh];
            let sections: Bool = key.material == 0 && len(&mesh.ranges) != 0;
            let mut parts: USize = 1;
            if sections { parts = len(&mesh.ranges); }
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
                    let mut valid: Bool = true;
                    for k in 0..len(&bucket.objects) {
                        let scale: AkVec3 = bucket.objects[k].scale;
                        if abs(scale.x) < 0.00001 || abs(scale.z) < 0.00001 { valid = false; break; }
                    }
                    if valid {
                        if !ak_ray_forest(packet,bucket,b,mesh,lib,m,limit) { return AkVkStatus(-1003,"Vulkan forest range"); }
                        continue;
                    }
                }
                let mut lane: USize = 0;
                let mut materials: Array<USize,257> = zero<Array<USize,257>>();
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
                        if stand && materials[phase] != 0 { desc = materials[phase]; }
                        else {
                            let geometry: AkRayShape = packet.shapes[shape];
                            desc = ak_ray_material(packet,geometry,lib,m);
                            if stand { materials[phase] = desc; }
                        }
                        if desc/4 > 0xffffff || cast<U64>(len(&packet.words))*4 > limit {
                            return AkVkStatus(-1003,"Vulkan ray hit buffer range");
                        }
                        push(&mut packet.sections,AkRaySection(b,shape,desc,packet.words[desc+2] == 0,i,0,m.effect,rest));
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
        let mut hash: U64 = cast<U64>(len(&packet.words));
        for i in 4..len(&packet.words) { hash = ak_sun_mix(hash,cast<U64>(packet.words[i])); }
        packet.content = hash;
        return ak_vk_ok();
    }
}
