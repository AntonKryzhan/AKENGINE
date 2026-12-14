module ak.vk_clusters
import ak.vk_instances

native {
    record AkGpuEmit repr(C) {
        source: USize; count: USize; choices: USize; command: USize; visible: USize; first: USize;
        range: AkGpuRange; lod: USize; cluster: Bool; bounds: AkAabb;
    }
    record AkGpuStream repr(C) { jobs: Buffer<AkGpuEmit>; pairs: USize; clusters: USize; }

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
        mesh: &AkMesh, index: USize, levels: USize, mode: U32) -> USize {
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
            packet.words[at+4] = bits(low); packet.words[at+5] = bits(high);
            packet.words[at+6] = mode;
            packet.words[at+8] = bits(e.x); packet.words[at+9] = bits(e.y); packet.words[at+10] = bits(e.z);
        }
        packet.words[3110] = packet.words[3110]+cast<U32>(count);
        return group+tiles;
    }

    fn ak_gpu_section(geometry: AkGpuGeometry, mesh: &AkMesh, section: USize, lod: USize) -> AkGpuRange {
        let mut range: AkGpuRange = geometry.ranges[lod];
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
        section: USize, begin: USize, end: USize, split: Bool, objects: USize, count: USize, choices: USize) -> AkGpuCall {
        let full: AkGpuRange = ak_gpu_section(geometry,mesh,section,0);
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
            push(&mut stream.jobs,AkGpuEmit(objects,count,choices,start+i*5,list+i*count,i*count,range,lod,i<clusters,bounds));
        }
        return AkGpuCall(start,list,objects,cast<U32>(count),commands);
    }

    fn ak_gpu_finish(packet: &mut AkGpuPacket, stream: &AkGpuStream, camera: AkRasterCamera, policy: AkGpuPolicy) -> Bool {
        let table: USize = len(&packet.words);
        let depth: USize = table+20*len(&stream.jobs);
        let mut end: USize = depth;
        if len(&packet.seeds) != 0 { end = end+128*96+64*48+32*24+16*12; }
        if end > 268435455 { return false; }
        resize(&mut packet.words,end);
        packet.single_draw = policy.single_draw;
        packet.emits = len(&stream.jobs);
        packet.words[1] = cast<U32>(len(&packet.seeds));
        packet.words[3108] = packet.words[1];
        packet.words[3109] = cast<U32>(stream.clusters);
        packet.words[3111] = cast<U32>(packet.emits);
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
