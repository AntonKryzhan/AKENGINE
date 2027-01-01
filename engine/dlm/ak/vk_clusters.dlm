module ak.vk_clusters
import ak.vk_instances

native {
    record AkGpuEmit repr(C) {
        source: USize; count: USize; choices: USize; command: USize; visible: USize; first: USize;
        range: AkGpuRange; lod: USize; masks: Bool; cluster: Bool; bounds: AkAabb; detail: U32; error: F32; detail_offset: U32;
    }
    record AkGpuStream repr(C) { jobs: Buffer<AkGpuEmit>; pairs: USize; clusters: USize; assembly_words: USize; }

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
        if (mesh.canopy.key != 0 || geometry.canopy != 0) && lod > len(&mesh.levels) {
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

    // Preserve triangle order, all seams and the exact F32 authored data.
    // Mesh shader lanes generate the deformed vertex once per local index.
    // The table starts with pairs of (first meshlet, meshlet count) per run.
    fn ak_meadow_packet_run(words: &mut Buffer<U32>, indices: &Buffer<U32>, run: AkMeadowCluster,
        vertices: USize, row: USize) -> Bool {
        if run.first > len(indices) || run.count > len(indices)-run.first || run.count%3 != 0 || run.count == 0 { return false; }
        let first: USize = len(words);
        let mut i: USize = run.first;
        let mut groups: USize = 0;
        while i < run.first+run.count {
            let at: USize = len(words);
            if at > 2097152-65 || groups >= 2048 { return false; }
            resize(words,at+65);
            let mut unique: USize = 0;
            let mut triangles: USize = 0;
            while triangles < 32 && i < run.first+run.count {
                let mut face: U32 = 0;
                let before: USize = unique;
                for corner in 0..3 {
                    let id: U32 = (*indices)[i+corner];
                    if cast<USize>(id) >= vertices { return false; }
                    let mut local_: USize = 0;
                    while local_ < unique && (*words)[at+1+local_] != id { local_ = local_+1; }
                    if local_ == 32 { unique = 33; break; }
                    if local_ == unique {
                        (*words)[at+1+unique] = id;
                        unique = unique+1;
                    }
                    face = face | (cast<U32>(local_) << cast<U32>(corner*8));
                }
                if unique > 32 { unique = before; break; }
                (*words)[at+33+triangles] = face;
                triangles = triangles+1;
                i = i+3;
            }
            (*words)[at] = cast<U32>(unique+triangles*256);
            groups = groups+1;
        }
        (*words)[row] = cast<U32>(first);
        (*words)[row+1] = cast<U32>(groups);
        return true;
    }

    fn ak_meadow_packets(mesh: &AkMesh) -> Buffer<U32> {
        let n: USize = len(&mesh.canopy.meadow);
        let vertices: USize = len(&mesh.vertices);
        if n == 0 || n > 128 || vertices == 0 || vertices > 393216 { return buffer<U32>(0); }
        let start: USize = 1+2*n;
        let mut capacity: USize = start+vertices*5;
        for i in 0..n {
            let run: AkMeadowCluster = mesh.canopy.meadow[i];
            if run.level > len(&mesh.levels) || run.count > 196608 { return buffer<U32>(0); }
            capacity = capacity+65*((run.count+29)/30);
        }
        if capacity > 2097152 { capacity = 2097152; }
        let mut words: Buffer<U32> = buffer<U32>(capacity);
        resize(&mut words,start+vertices*5);
        words[0] = cast<U32>(start);
        for i in 0..vertices {
            let v: AkMeshVertex = mesh.vertices[i];
            let at: USize = start+i*5;
            words[at] = bits(v.position.x); words[at+1] = bits(v.position.y); words[at+2] = bits(v.position.z);
            words[at+3] = bits(v.u); words[at+4] = bits(v.v);
        }
        for i in 0..n {
            let run: AkMeadowCluster = mesh.canopy.meadow[i];
            if run.level == 0 {
                if !ak_meadow_packet_run(&mut words,&mesh.indices,run,vertices,1+2*i) { return buffer<U32>(0); }
            } else if !ak_meadow_packet_run(&mut words,&mesh.levels[run.level-1].indices,run,vertices,1+2*i) {
                return buffer<U32>(0);
            }
        }
        return move words;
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
        let mut finish: USize = list+n*count;
        let mut indirect: USize = 0;
        let mut tile: USize = 0;
        if geometry.canopy != 0 && geometry.canopy+14 < len(&packet.words) {
            tile = cast<USize>(packet.words[geometry.canopy+14]);
            if tile != 0 && tile+2*n < len(&packet.words) {
                indirect = finish;
                finish = finish+n*3;
            }
        }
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
            let mut address: U32 = 0;
            if indirect != 0 {
                let offset: USize = indirect+i*3;
                address = cast<U32>(offset);
                packet.words[offset] = packet.words[tile+2+i*2];
                packet.words[offset+1] = 0;
                packet.words[offset+2] = 1;
            }
            push(&mut stream.jobs,AkGpuEmit(objects,count,choices+stride*run.level,start+i*5,list+i*count,
                i*count,range,lod,stride != 0,true,run.roots,run.kind,run.reach,address));
        }
        if indirect != 0 { packet.mesh_runs = packet.mesh_runs+n; }
        return AkGpuCall(start,list,objects,cast<U32>(count),n,0,indirect);
    }

    // Keep one indirect array per original material. Each authored tier is
    // either complete or fully covered by ordered children. A signed error
    // selects one member of each fine/coarse pair in the visibility shader.
    fn ak_gpu_crown_emit(packet: &mut AkGpuPacket, stream: &mut AkGpuStream, mesh: &AkMesh,
        geometry: AkGpuGeometry, section: USize, objects: USize, count: USize, choices: USize, stride: USize) -> AkGpuCall {
        return ak_gpu_crown_emit_from(packet,stream,mesh,geometry,section,objects,count,choices,stride,0);
    }

    fn ak_gpu_crown_emit_from(packet: &mut AkGpuPacket, stream: &mut AkGpuStream, mesh: &AkMesh,
        geometry: AkGpuGeometry, section: USize, objects: USize, count: USize, choices: USize, stride: USize, finest: USize) -> AkGpuCall {
        let nodes: &Buffer<AkCrownCluster> = &mesh.canopy.crown;
        let real: USize = 1+len(&mesh.levels);
        if count == 0 || count > 2048 || section >= len(&mesh.ranges) || len(nodes) == 0 ||
            geometry.levels < real || real > 8 { return zero<AkGpuCall>(); }
        let mut first: Array<USize,9> = zero<Array<USize,9>>();
        let mut sizes: Array<USize,9> = zero<Array<USize,9>>();
        let mut jobs: USize = geometry.levels;
        let mut active: USize = 0;
        let mut children: USize = 0;
        for i in 0..len(nodes) {
            let node: AkCrownCluster = (*nodes)[i];
            if node.section != section || node.level < finest { continue; }
            let k: USize = node.level;
            if k >= real || node.count == 0 || node.coarse+node.size > len(&mesh.canopy.reduced) { return zero<AkGpuCall>(); }
            if node.pieces == 0 || (node.size == 0) != (node.proxies == 0) ||
                (node.assembly+node.pieces+node.proxies)*12 > len(&mesh.canopy.assemblies) { return zero<AkGpuCall>(); }
            children = children+node.pieces+node.proxies;
            if sizes[k] == 0 { first[k] = i; jobs = jobs-1; }
            sizes[k] = sizes[k]+1;
            jobs = jobs+1;
            active = active+1;
            if node.size != 0 { jobs = jobs+1; active = active+1; }
        }
        if active == 0 || stream.pairs+active*count > 2097152 { return zero<AkGpuCall>(); }
        // Keep expansion independent of the original 2M instance/meshlet
        // budget. A full page uses the same parent ranges and error decisions.
        let page: USize = geometry.canopy+24+2*(len(&mesh.canopy.tint)+len(&mesh.canopy.splats));
        let extra: USize = (children-active)*(count+25);
        let expand: Bool = finest == 0 && stream.assembly_words+extra <= 1048576 &&
            geometry.canopy != 0 && page+len(&mesh.canopy.assemblies) <= len(&packet.words);
        if expand { jobs = jobs+children-active; }
        let start: USize = len(&packet.words);
        let list: USize = start+jobs*5;
        let finish: USize = list+jobs*count;
        if finish > 268435455 { return zero<AkGpuCall>(); }
        resize(&mut packet.words,finish);
        stream.pairs = stream.pairs+active*count;
        if expand {
            stream.clusters = stream.clusters+children;
            stream.assembly_words = stream.assembly_words+extra;
        } else { stream.clusters = stream.clusters+active; }
        let coarse: U32 = geometry.ranges[real].first-cast<U32>(len(&mesh.canopy.reduced));
        let mut j: USize = 0;
        for k in 0..geometry.levels {
            let plane: USize = choices+stride*k;
            let mut lod: USize = k;
            if k >= 3 { lod = k+2; }
            if sizes[k] == 0 {
                let range: AkGpuRange = ak_gpu_section(geometry,mesh,section,k);
                push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+j*5,list+j*count,j*count,
                    range,lod,stride != 0,false,zero<AkAabb>(),0,0.0,0));
                j = j+1;
                continue;
            }
            for m in 0..sizes[k] {
                let node: AkCrownCluster = (*nodes)[first[k]+m];
                for tier in 0..2 {
                    if tier == 1 && node.size == 0 { break; }
                    let mut parent: AkGpuRange = geometry.ranges[k];
                    let mut piece: USize = node.assembly;
                    let mut pieces: USize = node.pieces;
                    let mut error: F32 = node.error;
                    if tier == 0 {
                        parent.first = parent.first+cast<U32>(node.first);
                        parent.count = cast<U32>(node.count);
                    } else {
                        parent.first = coarse+cast<U32>(node.coarse);
                        parent.count = cast<U32>(node.size);
                        error = -node.error;
                        piece = piece+node.pieces;
                        pieces = node.proxies;
                    }
                    if !expand { pieces = 1; }
                    for child in 0..pieces {
                        let mut range: AkGpuRange = parent;
                        let mut address: U32 = 0;
                        if expand {
                            let row: USize = (piece+child)*12;
                            range.first = range.first+mesh.canopy.assemblies[row+10];
                            range.count = mesh.canopy.assemblies[row+11];
                            address = cast<U32>(page+row);
                        }
                        push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+j*5,list+j*count,j*count,
                            range,lod,stride != 0,true,node.bounds,2,error,address));
                        j = j+1;
                    }
                }
            }
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),jobs,0,0);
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
                    visible+first,first,full,0,stride != 0,false,zero<AkAabb>(),0,0.0,0));
            }
            return AkGpuCall(header,visible,objects,2048,jobs,0,0);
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
            push(&mut stream.jobs,AkGpuEmit(objects,count,plane,start+i*5,list+i*count,i*count,range,lod,stride != 0,i<clusters,bounds,0,0.0,0));
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),commands,0,0);
    }

    // Three contiguous 80-byte dispatch descriptors per lane. The final
    // scatter copies only the occupied words, without padding the GPU table.
    fn ak_gpu_command_rows(i: USize, entries: &Buffer<AkGpuEmit>, metrics: U32) -> Simd<U32,64> guarantees(ThreadSafe) {
        let mut row: Array<U32,64> = zero<Array<U32,64>>();
        for j in 0..3 {
            let index: USize = i*3+j;
            if index >= len(entries) { break; }
            let job: &AkGpuEmit = &entries[index];
            let at: USize = j*20;
            row[at] = cast<U32>(job.source);
            row[at+1] = cast<U32>(job.count);
            row[at+2] = cast<U32>(job.choices);
            row[at+3] = cast<U32>(job.command);
            row[at+4] = cast<U32>(job.visible);
            row[at+5] = cast<U32>(job.first);
            row[at+6] = job.range.first;
            row[at+7] = job.range.count;
            row[at+8] = cast<U32>(job.range.base);
            row[at+9] = cast<U32>(job.lod);
            if job.lod == 4294967295 { row[at+12] = metrics; }
            if job.masks { row[at+11] = 1; }
            if job.cluster {
                let center: AkVec3 = ak_geo_center(job.bounds);
                let extent: AkVec3 = ak_geo_extents(job.bounds);
                row[at+10] = 1;
                if job.detail != 0 {
                    row[at+10] = job.detail;
                    row[at+15] = bits(job.error);
                    row[at+19] = job.detail_offset;
                }
                row[at+12] = bits(center.x); row[at+13] = bits(center.y); row[at+14] = bits(center.z);
                row[at+16] = bits(extent.x); row[at+17] = bits(extent.y); row[at+18] = bits(extent.z);
            }
        }
        return simd_load(&row,0);
    }

    // Remap workgroups only. Job rows, lists, indirect commands and stable
    // source IDs stay in their original order. At 20 words per job and a
    // 28-bit packet limit the job index always fits the low 24 bits.
    fn ak_gpu_emit_width(job: &AkGpuEmit) -> USize {
        if job.lod == 4294967295 || job.count == 0 || job.count > 16 { return 1; }
        if job.count == 1 { return 64; }
        return 4;
    }

    fn ak_gpu_emit_groups(packet: &mut AkGpuPacket, stream: &AkGpuStream) -> Unit {
        let count: USize = len(&stream.jobs);
        let at: USize = len(&packet.words);
        packet.emit_map = 0;
        packet.emit_groups = count;
        if count < 8 || at+count > 268435455 { return; }
        resize(&mut packet.words,at+count);
        let mut i: USize = 0;
        let mut groups: USize = 0;
        while i < count {
            let width: USize = ak_gpu_emit_width(&stream.jobs[i]);
            let mut run: USize = 1;
            while run < width && i+run < count && ak_gpu_emit_width(&stream.jobs[i+run]) == width {
                run = run+1;
            }
            let mut id: U32 = cast<U32>(i);
            if run > 1 {
                id = id | (cast<U32>(run-1) << 24);
                if width == 64 { id = id | U32(2147483648); }
                else { id = id | U32(1073741824); }
            }
            packet.words[at+groups] = id;
            i = i+run;
            groups = groups+1;
        }
        if groups == count { resize(&mut packet.words,at); return; }
        packet.emit_map = at;
        packet.emit_groups = groups;
        resize(&mut packet.words,at+groups);
    }

    // Sample real tables once per slot. No duplicate packing or worker launch
    // for small tables. Compare median ns per descriptor, including scatter.
    record AkGpuPackTrial repr(C) {
        size: USize; lanes: USize; step: USize; times: Array<F64,6>; workers: Bool;
    }

    fn ak_gpu_pack_median(x: F64, y: F64, z: F64) -> F64 {
        if (x <= y && y <= z) || (z <= y && y <= x) { return y; }
        if (y <= x && x <= z) || (z <= x && x <= y) { return x; }
        return z;
    }

    fn ak_gpu_pack_choose(t: &mut AkGpuPackTrial, count: USize, lanes: USize) -> Bool {
        if t.lanes != lanes || t.step >= 600 || count/2 >= t.size || t.size/2 >= count {
            t.size = count; t.lanes = lanes; t.step = 0; t.workers = false;
        }
        if t.step < 6 { return t.step%2 == 1; }
        t.step = t.step+1;
        return t.workers;
    }

    fn ak_gpu_pack_sample(t: &mut AkGpuPackTrial, count: USize, ns: U64) -> Unit {
        if t.step >= 6 || count == 0 { return; }
        if ns == 0 { t.step = 6; t.workers = false; return; }
        t.times[t.step] = cast<F64>(ns)/cast<F64>(count);
        t.step = t.step+1;
        if t.step == 6 {
            let serial: F64 = ak_gpu_pack_median(t.times[0],t.times[2],t.times[4]);
            let pooled: F64 = ak_gpu_pack_median(t.times[1],t.times[3],t.times[5]);
            t.workers = pooled < serial*0.95;
        }
    }

    fn ak_gpu_finish(packet: &mut AkGpuPacket, stream: &AkGpuStream, camera: AkRasterCamera, policy: AkGpuPolicy) -> Bool {
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let mut offsets: Buffer<U32> = buffer<U32>(0);
        let mut jobs: AkJobStats = zero<AkJobStats>();
        let mut trial: AkGpuPackTrial = zero<AkGpuPackTrial>();
        return ak_gpu_finish_frame(packet,stream,camera,policy,&workers,&mut offsets,&mut jobs,&mut trial);
    }

    fn ak_vk_lod_budget(policy: AkGpuPolicy, quality: USize) -> F32 {
        if policy.lod_override { return policy.error_px; }
        return F32(1.5)+cast<F32>(quality)*0.875;
    }

    fn ak_gpu_finish_frame(packet: &mut AkGpuPacket, stream: &AkGpuStream, camera: AkRasterCamera, policy: AkGpuPolicy,
        workers: &AkFrameWorkers, offsets: &mut Buffer<U32>, jobs: &mut AkJobStats, trial: &mut AkGpuPackTrial) -> Bool {
        let table: USize = len(&packet.words);
        let depth: USize = table+20*len(&stream.jobs);
        let mut end: USize = depth;
        if len(&packet.seeds) != 0 { end = end+128*96+64*48+32*24+16*12+1; }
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
        packet.words[3113] = bits(ak_vk_lod_budget(policy,0));
        packet.words[3114] = cast<U32>(table);
        if camera.reversed_z { packet.words[3115] = 1; }
        let projection: Array<F32,4> = ak_vk_camera_projection(camera);
        packet.words[3116] = bits(projection[2]); packet.words[3117] = bits(projection[3]);
        // One dispatch across every mesh and material. Reuse the completed
        // instance packing workspace. The owner retains order and allocation.
        let mut start: U64 = 0;
        packet.pack_lanes = 0;
        if packet.emits >= 8192 {
            let rows: USize = (packet.emits+2)/3;
            let grain: USize = ak_jobs_grain(workers,rows,64);
            let can: Bool = ak_jobs_parallel(workers,rows,grain);
            let use_pool: Bool = can && ak_gpu_pack_choose(trial,packet.emits,workers.lanes);
            if can && trial.step < 6 { start = os_monotonic_ns(); }
            if use_pool {
                if len(offsets) <= rows { resize(offsets,rows+1); }
                let step: Simd<U32,8> = simd_iota<Simd<U32,8>>() * simd_splat(60);
                for i in 0..(rows/8) {
                    let at: USize = i*8;
                    simd_store(offsets,at,step+simd_splat(U32(table+at*60)));
                }
                for i in (rows/8*8)..rows { offsets[i] = U32(table+i*60); }
                offsets[rows] = U32(depth);
                let metrics: U32 = cast<U32>(packet.terrain_metrics);
                parallel_scatter_into(&workers.pool[0],&*offsets,rows,grain,ak_gpu_command_rows,&mut packet.words,&stream.jobs,metrics);
                ak_jobs_record(jobs,workers,rows,grain);
                packet.pack_lanes = workers.lanes;
                if start != 0 { ak_gpu_pack_sample(trial,packet.emits,saturating_sub(os_monotonic_ns(),start)); }
                ak_gpu_emit_groups(packet,stream);
                return true;
            }
        }
        for i in 0..len(&stream.jobs) {
            let job: &AkGpuEmit = &stream.jobs[i];
            let at: USize = table+i*20;
            let head: Array<U32,8> = array<Array<U32,8>>(cast<U32>(job.source),cast<U32>(job.count),
                cast<U32>(job.choices),cast<U32>(job.command),cast<U32>(job.visible),cast<U32>(job.first),
                job.range.first,job.range.count);
            let packed: Simd<U32,8> = simd_load(&head,0);
            simd_store(&mut packet.words,at,packed);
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
                    packet.words[at+19] = job.detail_offset;
                }
                packet.words[at+12] = bits(center.x); packet.words[at+13] = bits(center.y); packet.words[at+14] = bits(center.z);
                packet.words[at+16] = bits(extent.x); packet.words[at+17] = bits(extent.y); packet.words[at+18] = bits(extent.z);
            }
        }
        if start != 0 { ak_gpu_pack_sample(trial,packet.emits,saturating_sub(os_monotonic_ns(),start)); }
        ak_gpu_emit_groups(packet,stream);
        return true;
    }
}
