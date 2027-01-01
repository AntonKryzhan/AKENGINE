module ak.meadowprobe
import ak.editor.interaction
import ak.scene
import ak.residency
import ak.vk_deferred
import ak.profile_export
import std.native_os

native {
    fn meadow_number(v: USize) -> Unit {
        let mut line: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut line,cast<U64>(v)); push(&mut line,U8(32));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn meadow_run(words: &Buffer<U32>, row: USize, run: AkMeadowCluster, source: &Buffer<U32>) -> Bool {
        let start: USize = cast<USize>((*words)[row]);
        let groups: USize = cast<USize>((*words)[row+1]);
        if groups == 0 || groups > 2048 || start+groups*65 > len(words) { return false; }
        let mut next: USize = run.first;
        for i in 0..groups {
            let at: USize = start+65*i;
            let n: USize = cast<USize>((*words)[at] & 255);
            let triangles: USize = cast<USize>((*words)[at] >> 8);
            if n == 0 || n > 32 || triangles == 0 || triangles > 32 { return false; }
            for j in 0..triangles {
                let face: U32 = (*words)[at+33+j];
                for k in 0..3 {
                    let local_: USize = cast<USize>((face >> cast<U32>(k*8)) & 255);
                    if local_ >= n || next >= len(source) || (*words)[at+1+local_] != (*source)[next] { return false; }
                    next = next+1;
                }
            }
        }
        return next == run.first+run.count;
    }

    fn meadow_commands(mesh: &AkMesh, words: &Buffer<U32>, enabled: Bool) -> Bool {
        let lib: AkMeshLibrary = ak_mesh_library();
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        cache.mesh_grass = enabled;
        let mut packet: AkGpuPacket = zero<AkGpuPacket>();
        resize(&mut packet.words,16);
        let mut geometry: AkGpuGeometry = zero<AkGpuGeometry>();
        geometry.canopy = ak_vk_plant_packet(&mut packet.words,&mut cache,mesh,&lib,0,zero<AkWeather>());
        geometry.levels = 1+len(&mesh.levels);
        geometry.ranges[0].count = cast<U32>(len(&mesh.indices));
        for i in 0..len(&mesh.levels) { geometry.ranges[1+i].count = cast<U32>(len(&mesh.levels[i].indices)); }
        let mut stream: AkGpuStream = zero<AkGpuStream>();
        let gpu: AkGpuCall = ak_gpu_meadow_emit(&mut packet,&mut stream,mesh,geometry,0,1,65,2,4);
        if gpu.commands != len(&mesh.canopy.meadow) || len(&stream.jobs) != gpu.commands { return false; }
        if !enabled { return gpu.mesh_commands == 0 && packet.mesh_runs == 0 && packet.words[geometry.canopy+14] == 0; }
        if gpu.mesh_commands == 0 || packet.mesh_runs != gpu.commands { return false; }
        for i in 0..gpu.commands {
            let at: USize = gpu.mesh_commands+3*i;
            if stream.jobs[i].detail_offset != cast<U32>(at) || packet.words[at] != (*words)[2+2*i] ||
                packet.words[at+1] != 0 || packet.words[at+2] != 1 { return false; }
        }
        return true;
    }

    fn main() -> I32 {
        if os_arg_count() != 1 { return 1; }
        let path: Buffer<U8> = os_arg(0);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),268435456);
        if file.status != 0 || len(&file.bytes) < 10 { return 2; }
        let tree: AkGlModel = ak_treegen_load(slice(&file.bytes,0,len(&file.bytes)));
        if tree.status != 0 || !tree.mesh.canopy.ground_cover { return 3; }
        let mesh: &AkMesh = &tree.mesh;
        let words: Buffer<U32> = ak_meadow_packets(mesh);
        let n: USize = len(&mesh.canopy.meadow);
        if n == 0 || len(&words) == 0 || cast<USize>(words[0]) != 1+2*n { return 4; }
        for i in 0..len(&mesh.vertices) {
            let v: AkMeshVertex = mesh.vertices[i];
            let at: USize = 1+2*n+5*i;
            if words[at] != bits(v.position.x) || words[at+1] != bits(v.position.y) || words[at+2] != bits(v.position.z) ||
                words[at+3] != bits(v.u) || words[at+4] != bits(v.v) { return 5; }
        }
        let mut groups: USize = 0;
        let mut indices: USize = 0;
        for i in 0..n {
            let run: AkMeadowCluster = mesh.canopy.meadow[i];
            groups = groups+cast<USize>(words[2+2*i]);
            indices = indices+run.count;
            if run.level == 0 {
                if !meadow_run(&words,1+2*i,run,&mesh.indices) { return 6; }
            } else if !meadow_run(&words,1+2*i,run,&mesh.levels[run.level-1].indices) { return 7; }
        }
        if !meadow_commands(mesh,&words,true) || !meadow_commands(mesh,&words,false) { return 8; }
        os_console(utf8_bytes("levels / runs / meshlets / vertices / triangles / bytes: "),false);
        meadow_number(1+len(&mesh.levels)); meadow_number(n); meadow_number(groups);
        meadow_number(len(&mesh.vertices)); meadow_number(indices/3); meadow_number(len(&words)*4);
        os_console(utf8_bytes("\n"),false);
        return 0;
    }
}
