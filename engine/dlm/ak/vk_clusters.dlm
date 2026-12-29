module ak.vk_clusters
import ak.vk_instances

native {
    record AkGpuEmit repr(C) {
        source: USize; count: USize; choices: USize; command: USize; visible: USize; first: USize;
        range: AkGpuRange; lod: USize; masks: Bool; cluster: Bool; bounds: AkAabb; detail: U32; error: F32;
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
            // Keep exact four-metre boundaries stable across independent views.
            let item: &AkGpuObject = &bucket.objects[i];
            if item.cell_space {
                keys[i] = ak_grass_spread(cast<F64>(item.cell_origin.x)) | (ak_grass_spread(cast<F64>(item.cell_origin.z)) << 1);
            } else {
                let p: AkVec3 = item.caster.origin;
                keys[i] = ak_grass_spread(origin.x+cast<F64>(p.x)) | (ak_grass_spread(origin.z+cast<F64>(p.z)) << 1);
            }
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
        mesh: &AkMesh, index: USize, levels: USize, mode: U32, stride: USize, largest: F32) -> USize {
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
            if mode == 4 {
                let mut pad: F32 = 0.21;
                if (packet.words[objects+11] & U32(2)) != 0 { pad = ak_geo_max_scalar(pad,mesh.canopy.padding); }
                packet.words[at+4] = bits(pad);
                if pad > 0.22 && packet.words[at+7] == 1 {
                    let r: F32 = from_bits<F32>(packet.words[at+14]);
                    packet.words[at+14] = bits(r+1.733*largest*(pad-0.22));
                }
            }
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

    // Expand only the selected patch tier. A contiguous run and its root
    // bounds are shared by all instances, including the short final tile.
    fn ak_gpu_meadow_emit(packet: &mut AkGpuPacket, stream: &mut AkGpuStream, mesh: &AkMesh,
        geometry: AkGpuGeometry, section: USize, objects: USize, count: USize, choices: USize, stride: USize) -> AkGpuCall {
        let runs: &Buffer<AkMeadowCluster> = &mesh.canopy.meadow;
        let n: USize = len(runs);
        if section != 0 || count == 0 || count > 2048 || n == 0 || n > 128 || len(&mesh.ranges) != 1 ||
            geometry.levels != 1+len(&mesh.levels) || stream.pairs+n*count > 2097152 { return zero<AkGpuCall>(); }
        let start: USize = len(&packet.words);
        let list: USize = start+n*5;
        let finish: USize = list+n*count;
        if finish > 268435455 { return zero<AkGpuCall>(); }
        let mut expected: USize = 0;
        let mut level: USize = 0;
        for i in 0..n {
            let run: AkMeadowCluster = (*runs)[i];
            if level >= geometry.levels || run.level != level || run.first != expected || run.count == 0 { return zero<AkGpuCall>(); }
            expected = expected+run.count;
            if expected == cast<USize>(geometry.ranges[level].count) { level = level+1; expected = 0; }
        }
        if level != geometry.levels || expected != 0 { return zero<AkGpuCall>(); }
        resize(&mut packet.words,finish);
        stream.pairs = stream.pairs+n*count;
        stream.clusters = stream.clusters+n;
        for i in 0..n {
            let run: AkMeadowCluster = (*runs)[i];
            let mut range: AkGpuRange = geometry.ranges[run.level];
            range.first = range.first+cast<U32>(run.first);
            range.count = cast<U32>(run.count);
            let mut lod: USize = run.level;
            if lod >= 3 { lod = lod+2; }
            push(&mut stream.jobs,AkGpuEmit(objects,count,choices+stride*run.level,start+i*5,list+i*count,
                i*count,range,lod,stride != 0,true,run.roots,run.kind,run.reach));
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),n,0);
    }

    // Keep one indirect array per original material. Each authored tier is
    // either complete or fully covered by ordered children. A signed error
    // selects one member of each fine/coarse pair in the visibility shader.
    fn ak_gpu_crown_emit(packet: &mut AkGpuPacket, stream: &mut AkGpuStream, mesh: &AkMesh,
        geometry: AkGpuGeometry, section: USize, objects: USize, count: USize, choices: USize, stride: USize) -> AkGpuCall {
        let nodes: &Buffer<AkCrownCluster> = &mesh.canopy.crown;
        let real: USize = 1+len(&mesh.levels);
        if count == 0 || count > 2048 || section >= len(&mesh.ranges) || len(nodes) == 0 ||
            geometry.levels < real || real > 8 { return zero<AkGpuCall>(); }
        let mut first: Array<USize,9> = zero<Array<USize,9>>();
        let mut sizes: Array<USize,9> = zero<Array<USize,9>>();
        let mut jobs: USize = geometry.levels;
        let mut active: USize = 0;
        for i in 0..len(nodes) {
            let node: AkCrownCluster = (*nodes)[i];
            if node.section != section { continue; }
            let k: USize = node.level;
            if k >= real || node.count == 0 || node.coarse+node.size > len(&mesh.canopy.reduced) { return zero<AkGpuCall>(); }
            if sizes[k] == 0 { first[k] = i; jobs = jobs-1; }
            sizes[k] = sizes[k]+1;
            jobs = jobs+1;
            active = active+1;
            if node.size != 0 { jobs = jobs+1; active = active+1; }
        }
        if active == 0 || stream.pairs+active*count > 2097152 { return zero<AkGpuCall>(); }
        let start: USize = len(&packet.words);
        let list: USize = start+jobs*5;
        let finish: USize = list+jobs*count;
        if finish > 268435455 { return zero<AkGpuCall>(); }
        resize(&mut packet.words,finish);
        stream.pairs = stream.pairs+active*count;
        stream.clusters = stream.clusters+active;
        let coarse: U32 = geometry.ranges[real].first-cast<U32>(len(&mesh.canopy.reduced));
        let mut j: USize = 0;
        for k in 0..geometry.levels {
            let plane: USize = choices+stride*k;
            let mut lod: USize = k;
            if k >= 3 { lod = k+2; }
            if sizes[k] == 0 {
                let range: AkGpuRange = ak_gpu_section(geometry,mesh,section,k);
                push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+j*5,list+j*count,j*count,
                    range,lod,stride != 0,false,zero<AkAabb>(),0,0.0));
                j = j+1;
                continue;
            }
            for m in 0..sizes[k] {
                let node: AkCrownCluster = (*nodes)[first[k]+m];
                let mut range: AkGpuRange = geometry.ranges[k];
                range.first = range.first+cast<U32>(node.first);
                range.count = cast<U32>(node.count);
                push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+j*5,list+j*count,j*count,
                    range,lod,stride != 0,true,node.bounds,2,node.error));
                j = j+1;
                if node.size != 0 {
                    range.first = coarse+cast<U32>(node.coarse);
                    range.count = cast<U32>(node.size);
                    push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+j*5,list+j*count,j*count,
                        range,lod,stride != 0,true,node.bounds,2,-node.error));
                    j = j+1;
                }
            }
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),jobs,0);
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
                    visible+first,first,full,0,stride != 0,false,zero<AkAabb>(),0,0.0));
            }
            return AkGpuCall(header,visible,objects,2048,jobs,0);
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
            push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+i*5,list+i*count,i*count,range,lod,stride != 0,i<clusters,bounds,0,0.0));
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),commands,0);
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
                if job.detail != 0 {
                    packet.words[at+10] = job.detail;
                    packet.words[at+15] = bits(job.error);
                }
                packet.words[at+12] = bits(center.x); packet.words[at+13] = bits(center.y); packet.words[at+14] = bits(center.z);
                packet.words[at+16] = bits(extent.x); packet.words[at+17] = bits(extent.y); packet.words[at+18] = bits(extent.z);
            }
        }
        return true;
    }
}
