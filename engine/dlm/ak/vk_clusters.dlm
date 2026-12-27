module ak.vk_clusters
import ak.vk_instances

native {
    record AkGpuEmit repr(C) {
        source: USize; count: USize; choices: USize; command: USize; visible: USize; first: USize;
        range: AkGpuRange; lod: USize; masks: Bool; cluster: Bool; bounds: AkAabb;
    }
    record AkGpuStream repr(C) { jobs: Buffer<AkGpuEmit>; pairs: USize; clusters: USize; }

    record AkGrassTile repr(C) { center: AkVec3; radius: F32; stamp: U64; live: Bool; }
    record AkGrassOrder repr(C) {
        layout_: U64; sorts: U64; fits: U64; stamp: U64; origin: AkWorldPosition; order: Buffer<USize>; tiles: Buffer<AkGrassTile>;
    }

    // Interleave X and Z in four-metre cells. Equal keys retain source order.
    fn ak_grass_spread(position: F64) -> U32 {
        let mut x: U32 = 0;
        if position >= 131072.0 { x = 65535; }
        else if position > -131072.0 { x = cast<U32>(floor(position*0.25)+32768.0); }
        x = (x | (x << 8)) & 0x00ff00ff;
        x = (x | (x << 4)) & 0x0f0f0f0f;
        x = (x | (x << 2)) & 0x33333333;
        return (x | (x << 1)) & 0x55555555;
    }

    fn ak_grass_order(g: &mut AkGrassOrder, bucket: &AkGpuBucket, bounds: AkAabb, origin: AkWorldPosition) -> Unit {
        let n: USize = len(&bucket.objects);
        let mut h: U64 = ak_sun_vec(ak_sun_vec(1,bounds.minimum),bounds.maximum);
        let mut layout_: U64 = h;
        for i in 0..n {
            let item: AkGpuObject = bucket.objects[i];
            h = ak_sun_mix(h,item.stamp);
            if item.site != 0 { layout_ = ak_sun_mix(layout_,item.site); }
            else { layout_ = ak_sun_mix(layout_,item.stamp); }
        }
        let reuse: Bool = layout_ == g.layout_ && n == len(&g.order) && ak_world_cells_equal(origin.cell,g.origin.cell);
        if reuse && h == g.stamp { return; }
        g.stamp = h;
        if !reuse {
            g.layout_ = layout_; g.origin = origin;
            g.sorts = saturating_add(g.sorts,U64(1));
            ak_grass_sort(g,bucket,origin);
        }
        // Keep untouched bounds in their original coordinate frame. A bend
        // changes the pose stamp but never forces a new Morton permutation.
        let delta: AkVec3 = ak_world_relative(origin,g.origin,1024.0);
        resize(&mut g.tiles,(n+63)/64);
        let center: AkVec3 = ak_geo_center(bounds);
        for j in 0..len(&g.tiles) {
            let mut end: USize = (j+1)*64;
            if end > n { end = n; }
            let mut stamp: U64 = 1;
            let mut live: Bool = false;
            for k in j*64..end {
                let id: USize = g.order[k];
                stamp = ak_sun_mix(stamp,bucket.objects[id].stamp);
                if bucket.objects[id].bent { live = true; }
            }
            if reuse && stamp == g.tiles[j].stamp && live == g.tiles[j].live { continue; }
            g.fits = saturating_add(g.fits,U64(1));
            if live {
                // Dynamic subclusters use the actual posed centres on device.
                g.tiles[j] = AkGrassTile(zero<AkVec3>(),0.0,stamp,true);
                continue;
            }
            let mut box: AkAabb = ak_geo_empty_aabb();
            let mut padding: F32 = 0.0;
            for k in j*64..end {
                let obj: AkGpuObject = bucket.objects[g.order[k]];
                let offset: AkVec3 = ak_geo_rotate(obj.caster.orientation,ak_raster_product(center,obj.scale));
                box = ak_geo_expand(box,ak_geo_add(obj.caster.origin,offset));
                padding = ak_geo_max_scalar(padding,obj.radius+0.22*ak_geo_length(obj.scale));
            }
            let c: AkVec3 = ak_geo_add(ak_geo_center(box),delta);
            let r: F32 = ak_geo_length(ak_geo_extents(box))+padding+0.01+ak_geo_length(c)*0.00001;
            g.tiles[j] = AkGrassTile(c,r,stamp,false);
        }
    }

    fn ak_grass_sort(g: &mut AkGrassOrder, bucket: &AkGpuBucket, origin: AkWorldPosition) -> Unit {
        let n: USize = len(&bucket.objects);
        resize(&mut g.order,n);
        let mut keys: Buffer<U32> = buffer<U32>(n);
        let mut scratch: Buffer<USize> = buffer<USize>(n);
        for i in 0..n {
            let p: AkVec3 = bucket.objects[i].caster.origin;
            keys[i] = ak_grass_spread(origin.x+cast<F64>(p.x)) | (ak_grass_spread(origin.z+cast<F64>(p.z)) << 1);
            g.order[i] = i;
        }
        for pass_ in 0..4 {
            let shift: U32 = cast<U32>(pass_*8);
            let mut counts: Array<USize,256> = zero<Array<USize,256>>();
            for i in 0..n {
                let k: USize = cast<USize>((keys[i] >> shift) & 255);
                counts[k] = counts[k]+1;
            }
            let mut base: USize = 0;
            for k in 0..256 {
                let size: USize = counts[k];
                counts[k] = base; base = base+size;
            }
            for i in 0..n {
                let id: USize = g.order[i];
                let k: USize = cast<USize>((keys[id] >> shift) & 255);
                scratch[counts[k]] = id; counts[k] = counts[k]+1;
            }
            let old: Buffer<USize> = move g.order;
            g.order = move scratch; scratch = move old;
        }
    }

    fn ak_grass_bounds(packet: &mut AkGpuPacket, g: &AkGrassOrder, group: USize, camera: AkRasterCamera) -> Unit {
        let delta: AkVec3 = ak_world_relative(g.origin,camera.position,1024.0);
        for i in 0..len(&g.tiles) {
            let tile: AkGrassTile = g.tiles[i];
            let at: USize = 6352+(group+i)*16;
            if tile.live {
                packet.words[at+7] = 2;
                packet.live_groups = packet.live_groups+1;
                continue;
            }
            let p: AkVec3 = ak_geo_rotate(camera.view,ak_geo_add(tile.center,delta));
            if !is_finite(tile.radius) || !ak_geo_vec_finite(p) { continue; }
            packet.words[at+7] = 1;
            packet.words[at+11] = bits(p.x); packet.words[at+12] = bits(p.y);
            packet.words[at+13] = bits(p.z); packet.words[at+14] = bits(tile.radius);
        }
    }

    fn ak_gpu_lod_error(mesh: &AkMesh, index: USize, level: USize) -> F32 {
        if index >= 4 && index <= 6 {
            let mut segments: F32 = 12.0;
            let mut rings: F32 = 8.0;
            if level == 2 { segments = 8.0; rings = 6.0; }
            let mut chord: F32 = cos(3.141592653589793/segments);
            if index != 5 { chord = chord*cos(1.5707963267948966/rings); }
            return 0.5*(1.0-chord);
        }
        if level > len(&mesh.levels) { return 0.0; }
        return mesh.levels[level-1].error;
    }

    fn ak_gpu_tiles(packet: &mut AkGpuPacket, group: USize, objects: USize, count: USize, choices: USize,
        mesh: &AkMesh, index: USize, levels: USize, mode: U32, stride: USize) -> USize {
        let e: AkVec3 = ak_geo_extents(mesh.bounds);
        let low: F32 = ak_gpu_lod_error(mesh,index,1);
        let mut high: F32 = ak_gpu_lod_error(mesh,index,2);
        if mode == 3 { high = 0.34; }
        let tiles: USize = (count+63)/64;
        for i in 0..tiles {
            let at: USize = 6352+(group+i)*16;
            let mut size: USize = count-i*64;
            if size > 64 { size = 64; }
            packet.words[at] = cast<U32>(objects+i*1024);
            packet.words[at+1] = cast<U32>(size);
            packet.words[at+2] = cast<U32>(levels);
            packet.words[at+3] = cast<U32>(choices+i*64);
            if stride != 0 { packet.words[at+3] = cast<U32>(choices+i*2); }
            packet.words[at+15] = cast<U32>(stride);
            packet.words[at+4] = bits(low); packet.words[at+5] = bits(high);
            packet.words[at+6] = mode;
            packet.words[at+8] = bits(e.x); packet.words[at+9] = bits(e.y); packet.words[at+10] = bits(e.z);
        }
        packet.words[3110] = packet.words[3110]+cast<U32>(count);
        return group+tiles;
    }

    fn ak_gpu_section(geometry: AkGpuGeometry, mesh: &AkMesh, section: USize, lod: USize) -> AkGpuRange {
        let mut range: AkGpuRange = geometry.ranges[lod];
        if mesh.canopy.key != 0 && lod > len(&mesh.levels) {
            if section != 0 && section < len(&mesh.ranges) { range.count = 0; }
            return range;
        }
        if section < len(&mesh.ranges) {
            let mut span: AkMeshRange = mesh.ranges[section];
            if lod != 0 && lod <= len(&mesh.levels) { span = mesh.levels[lod-1].ranges[section]; }
            range.first = range.first+cast<U32>(span.first);
            range.count = cast<U32>(span.count);
        }
        return range;
    }

    // Only partition a complete, contiguous LOD0 section. Bound the scratch
    // product for heavily instanced meshes and retain the whole draw otherwise.
    fn ak_gpu_cluster_count(mesh: &AkMesh, range: AkGpuRange, base: U32, begin: USize, end: USize,
        instances: USize, remaining: USize) -> USize {
        if instances == 0 || range.first < base || end > len(&mesh.meshlets) || end <= begin+1 || end-begin > 2048 || end-begin > remaining/instances { return 0; }
        let mut at: USize = cast<USize>(range.first-base);
        for i in begin..end {
            let part: AkMeshlet = mesh.meshlets[i];
            if part.first != at || part.count == 0 || part.count > 288 || part.count%3 != 0 ||
                part.vertices == 0 || part.vertices > 64 || !ak_geo_valid_aabb(part.bounds) { return 0; }
            at = at+part.count;
        }
        if at != cast<USize>(range.first-base)+cast<USize>(range.count) { return 0; }
        return end-begin;
    }

    fn ak_gpu_emit(packet: &mut AkGpuPacket, stream: &mut AkGpuStream, mesh: &AkMesh, geometry: AkGpuGeometry,
        section: USize, begin: USize, end: USize, split: Bool, objects: USize, count: USize, choices: USize, stride: USize) -> AkGpuCall {
        let full: AkGpuRange = ak_gpu_section(geometry,mesh,section,0);
        // Dense single-LOD grass uses one contiguous command array per
        // material. Keep the 2048-instance compute jobs and fallback stride.
        if count > 2048 && geometry.levels == 1 && !split {
            let jobs: USize = (count+2047)/2048;
            let header: USize = len(&packet.words);
            let visible: USize = header+jobs*5;
            if visible+count > 268435455 { return zero<AkGpuCall>(); }
            resize(&mut packet.words,visible+count);
            for j in 0..jobs {
                let first: USize = j*2048;
                let mut n: USize = count-first;
                if n > 2048 { n = 2048; }
                let mut from_: USize = choices+first;
                if stride != 0 { from_ = choices+first/32; }
                push(&mut stream.jobs,AkGpuEmit(objects+first*16,n,from_,header+j*5,
                    visible+first,first,full,0,stride != 0,false,zero<AkAabb>()));
            }
            return AkGpuCall(header,visible,objects,2048,jobs);
        }
        let mut clusters: USize = 0;
        if split {
            clusters = ak_gpu_cluster_count(mesh,full,geometry.ranges[0].first,begin,end,count,2097152-stream.pairs);
        }
        let mut commands: USize = geometry.levels;
        if clusters != 0 {
            stream.pairs = stream.pairs+clusters*count;
            stream.clusters = stream.clusters+clusters;
            commands = commands+clusters-1;
        }
        let start: USize = len(&packet.words);
        let list: USize = start+commands*5;
        let finish: USize = list+commands*count;
        if finish > 268435455 { return zero<AkGpuCall>(); }
        resize(&mut packet.words,finish);
        for i in 0..commands {
            let mut lod: USize = i;
            let mut range: AkGpuRange = full;
            let mut bounds: AkAabb = zero<AkAabb>();
            if i < clusters {
                let part: AkMeshlet = mesh.meshlets[begin+i];
                range.first = geometry.ranges[0].first+cast<U32>(part.first);
                range.count = cast<U32>(part.count); bounds = part.bounds; lod = 0;
            } else {
                if clusters != 0 { lod = i-clusters+1; }
                range = ak_gpu_section(geometry,mesh,section,lod);
            }
            let plane: USize = choices+stride*lod;
            // 3 and 4 are reserved for frustum and occlusion rejects.
            if lod >= 3 { lod = lod+2; }
            push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+i*5,list+i*count,i*count,range,lod,stride != 0,i<clusters,bounds));
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),commands);
    }

    fn ak_gpu_finish(packet: &mut AkGpuPacket, stream: &AkGpuStream, camera: AkRasterCamera, policy: AkGpuPolicy) -> Bool {
        let table: USize = len(&packet.words);
        let depth: USize = table+20*len(&stream.jobs);
        let mut end: USize = depth;
        if len(&packet.seeds) != 0 { end = end+128*96+64*48+32*24+16*12; }
        packet.terrain_metrics = end;
        end = end+8;
        if end > 268435455 { return false; }
        resize(&mut packet.words,end);
        packet.single_draw = policy.single_draw;
        packet.emits = len(&stream.jobs);
        // An occluder must use exactly the depth-prepass geometry. Pin only
        // the final shortlist, after the lowest-scoring entries were replaced.
        for i in 0..len(&packet.seeds) {
            let pos: USize = cast<USize>(packet.words[6224+i])+11;
            packet.words[pos] = packet.words[pos] | U32(1);
        }
        packet.words[1] = cast<U32>(len(&packet.seeds));
        packet.words[3108] = packet.words[1];
        packet.words[3109] = cast<U32>(stream.clusters);
        packet.words[3111] = cast<U32>(packet.emits+packet.terrain_patches-packet.terrain_jobs);
        packet.words[3112] = cast<U32>(depth);
        packet.words[3113] = bits(F32(1.5));
        if policy.lod_override { packet.words[3113] = bits(policy.error_px); }
        packet.words[3114] = cast<U32>(table);
        if camera.reversed_z { packet.words[3115] = 1; }
        let projection: Array<F32,4> = ak_vk_camera_projection(camera);
        packet.words[3116] = bits(projection[2]); packet.words[3117] = bits(projection[3]);
        for i in 0..len(&stream.jobs) {
            let job: AkGpuEmit = stream.jobs[i];
            let at: USize = table+i*20;
            packet.words[at] = cast<U32>(job.source);
            packet.words[at+1] = cast<U32>(job.count);
            packet.words[at+2] = cast<U32>(job.choices);
            packet.words[at+3] = cast<U32>(job.command);
            packet.words[at+4] = cast<U32>(job.visible);
            packet.words[at+5] = cast<U32>(job.first);
            packet.words[at+6] = job.range.first;
            packet.words[at+7] = job.range.count;
            packet.words[at+8] = cast<U32>(job.range.base);
            packet.words[at+9] = cast<U32>(job.lod);
            if job.lod == 4294967295 { packet.words[at+12] = cast<U32>(packet.terrain_metrics); }
            if job.masks { packet.words[at+11] = 1; }
            if job.cluster {
                let center: AkVec3 = ak_geo_center(job.bounds);
                let extent: AkVec3 = ak_geo_extents(job.bounds);
                packet.words[at+10] = 1;
                packet.words[at+12] = bits(center.x); packet.words[at+13] = bits(center.y); packet.words[at+14] = bits(center.z);
                packet.words[at+16] = bits(extent.x); packet.words[at+17] = bits(extent.y); packet.words[at+18] = bits(extent.z);
            }
        }
        return true;
    }
}
