module ak.micromap
import ak.scene
import ak.vk_window

native {
    // A 127/128 step catches off-by-one errors at the bilinear cutoff.
    fn probe_cutout(lib: &mut AkMeshLibrary, variant: USize) -> USize {
        let mut image: AkTexture = zero<AkTexture>();
        push(&mut image.levels,AkTextureLevel(0,16,16));
        for i in 0..256 {
            let mut alpha: U32 = 127;
            if (variant < 2 && i%16 >= 8) || variant == 2 { alpha = 128; }
            push(&mut image.pixels,(alpha << 24) | 0x00ffffff);
        }
        let mut material: AkMeshMaterial = ak_mesh_material(AkVec3(0.4,0.8,0.3));
        material.texture = AkTextureMap(len(&lib.textures),1.0,1.0,0.0,0.0,true);
        if variant == 1 { material.texture = AkTextureMap(len(&lib.textures),-1.0,1.0,0.875,0.125,false); }
        let slot: USize = len(&lib.materials);
        push(&mut lib.textures,move image);
        push(&mut lib.materials,material);
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.canopy.key = 17;
        if variant < 2 { mesh.canopy.transmission = 0.65; }
        let n: AkVec3 = AkVec3(0.0,0.0,-1.0);
        for j in 0..2 {
            let x: F32 = cast<F32>(j)-1.0;
            push(&mut mesh.vertices,AkMeshVertex(AkVec3(x,0.0,0.0),n,0.0,0.0));
            push(&mut mesh.vertices,AkMeshVertex(AkVec3(x+1.0,0.0,0.0),n,1.0,0.0));
            push(&mut mesh.vertices,AkMeshVertex(AkVec3(x,1.0,0.0),n,0.0,1.0));
            let mut m: USize = 0;
            let mut tint: U32 = 0;
            if (j == 1) != (variant == 1) { m = slot; tint = 0x40000000; }
            push(&mut mesh.ranges,AkMeshRange(j*3,3,m));
            for k in 0..3 {
                push(&mut mesh.indices,cast<U32>(j*3+k));
                push(&mut mesh.canopy.tint,tint);
            }
        }
        push(&mut lib.meshes,move mesh);
        return len(&lib.meshes)-1;
    }

    fn probe_micromaps() -> Bool {
        for i in 0..4 {
            let mut lib: AkMeshLibrary = ak_mesh_library();
            let mesh: USize = probe_cutout(&mut lib,i);
            let mut obj: AkGpuObject = zero<AkGpuObject>();
            obj.scale = AkVec3(1.0,1.0,1.0);
            obj.rotation = ak_geo_quat_identity();
            let mut bucket: AkGpuBucket = zero<AkGpuBucket>();
            bucket.binding = AkMeshBinding(mesh,0);
            push(&mut bucket.objects,obj);
            let mut batch: AkGpuCollector = zero<AkGpuCollector>();
            push(&mut batch.buckets,move bucket);
            let mut p: AkRayPacket = zero<AkRayPacket>();
            if ak_ray_pack(&mut p,&batch,&lib,1048576,true).result != 0 || len(&p.shapes) != 1 ||
                len(&p.objects) != 1 || p.sections[0].opaque != (i == 2) { return false; }
            let shape: AkRayShape = p.shapes[0];
            let root: USize = p.sections[0].material;
            let table: USize = cast<USize>(p.words[root+19]);
            let mut tri: USize = 1;
            if i == 1 { tri = 0; }
            let m: USize = cast<USize>(p.words[table+tri]);
            let map: USize = cast<USize>(p.words[m+16] >> 1);
            if i == 2 || i == 3 {
                if map != i-1 || shape.thin || (shape.boundary == 0) != (i == 2) { return false; }
                continue;
            }
            let a: VkRtGeometry = ak_ray_geometry_part(shape,4096,0,false);
            let b: VkRtGeometry = ak_ray_geometry_part(shape,4096,0,true);
            if !shape.thin || shape.boundary != 1 || (p.words[root+17] >> 4) != 1 || ak_ray_info(shape).count != 2 ||
                ak_ray_part_count(shape,true) != 1 || ak_ray_part_count(shape,false) != 1 ||
                a.flags != cast<U32>(1+i) || b.flags != cast<U32>(2-i) || b.payload.index_data != a.payload.index_data+12 ||
                map < 4 || map+tri >= len(&p.words) || (p.words[m+18] >> 31) == 0 { return false; }
            let mask: U32 = p.words[map+tri];
            let mut seen: U32 = 0;
            for y in 0..128 {
                for x in 0..(128-y) {
                    let cell: USize = y/32;
                    let mut bit: USize = cell*(8-cell)+2*(x/32);
                    if x%32+y%32 > 32 { bit = bit+1; }
                    let state: U32 = (mask >> cast<U32>(2*bit)) & 3;
                    seen = seen | (U32(1) << state);
                    let sample: AkTextureSample = ak_texture_sample(&lib.textures[1],lib.materials[1].texture,
                        cast<F64>(x)/128.0,cast<F64>(y)/128.0,0.0,&lib.linear);
                    if state != 0 && (state == 1) != (sample.alpha >= 0.5) { return false; }
                }
            }
            if seen != 7 { return false; }
            let mut exact: AkRayPacket = zero<AkRayPacket>();
            let limit: U64 = cast<U64>(len(&p.words)-1)*4;
            if ak_ray_pack(&mut exact,&batch,&lib,limit,true).result != 0 || len(&exact.words)+1 != len(&p.words) ||
                (exact.words[m+16] >> 1) != 0 || exact.words[m+18] != p.words[m+18] { return false; }
        }
        return true;
    }
}
