module rayprobe
import ak.scene
import ak.vk_window
import ak.treegen
import std.native_os

native {
    fn ray_load(lib: &mut AkMeshLibrary, batch: &mut AkGpuCollector, index: USize) -> Bool {
        let path: Buffer<U8> = os_arg(index);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),268435456);
        if file.status != 0 { return false; }
        let mut tree: AkGlModel = ak_treegen_load(slice(&file.bytes,0,len(&file.bytes)));
        if tree.status != 0 || tree.mesh.canopy.ground_cover != (index == 0) { return false; }
        let empty: Buffer<USize> = buffer<USize>(0);
        ak_gl_bind(lib,&mut tree.mesh,&mut tree.materials,&empty);
        let mut obj: AkGpuObject = zero<AkGpuObject>();
        obj.rotation = ak_geo_quat_identity();
        obj.scale = AkVec3(1.0,1.0,1.0);
        let mut bucket: AkGpuBucket = zero<AkGpuBucket>();
        bucket.binding = AkMeshBinding(len(&lib.meshes),0);
        push(&mut bucket.objects,obj);
        push(&mut batch.buckets,move bucket);
        push(&mut lib.meshes,move tree.mesh);
        return true;
    }

    fn main() -> I32 {
        if os_arg_count() != 2 { return 1; }
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut batch: AkGpuCollector = zero<AkGpuCollector>();
        batch.resident = true;
        if !ray_load(&mut lib,&mut batch,0) || !ray_load(&mut lib,&mut batch,1) { return 2; }
        let mut key0: U64 = 1;
        let key: U64 = ak_ray_keys(&batch,&lib,&mut key0);
        batch.buckets[0].objects[0].position.x = 4.0;
        let mut key1: U64 = 1;
        if ak_ray_keys(&batch,&lib,&mut key1) != key || key1 != key0 { return 3; }
        batch.buckets[1].objects[0].position.x = 4.0;
        let mut key2: U64 = 1;
        if ak_ray_keys(&batch,&lib,&mut key2) != key || key2 == key0 { return 4; }
        let mut packet: AkRayPacket = zero<AkRayPacket>();
        if ak_ray_pack(&mut packet,&batch,&lib,134217728,true).result != 0 { return 5; }
        if len(&packet.shapes) != 1 || len(&packet.objects) != 1 || len(&packet.sections) != 1 ||
            packet.sections[0].bucket != 1 || packet.sections[0].opaque || !packet.shapes[0].thin { return 6; }
        let mesh: &AkMesh = &lib.meshes[batch.buckets[1].binding.mesh];
        let table: USize = cast<USize>(packet.words[packet.sections[0].material+19]);
        if table == 0 || packet.shapes[0].primitives != len(&mesh.indices)/3 { return 7; }
        let mut thin: USize = 0;
        for j in 0..len(&mesh.ranges) {
            let part: AkMeshRange = mesh.ranges[j];
            if part.count == 0 { continue; }
            let at: USize = cast<USize>(packet.words[table+part.first/3]);
            let tagged: U32 = packet.words[at+18];
            let vertex: USize = cast<USize>(mesh.indices[part.first]);
            if (mesh.canopy.tint[vertex] >> 30) == 1 && mesh.canopy.transmission > 0.0 {
                if tagged != (U32(0x80000000) | bits(mesh.canopy.transmission)) { return 8; }
                thin = thin+1;
            } else if tagged != 0 { return 9; }
        }
        if thin == 0 || thin == packet.tree_sections { return 10; }
        let mut out: Buffer<U8> = buffer<U8>(0);
        ak_text_append(&mut out,utf8_bytes("TreeGen RT packet passed, triangles "));
        ak_text_unsigned(&mut out,cast<U64>(packet.shapes[0].primitives));
        ak_text_append(&mut out,utf8_bytes(", bytes "));
        ak_text_unsigned(&mut out,cast<U64>(len(&packet.words))*4);
        push(&mut out,U8(10));
        os_console(slice(&out,0,len(&out)),false);
        return 0;
    }
}
