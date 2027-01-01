module ak.mesh_cache
import ak.gltf
import ak.obj

native {
    record AkMeshCache repr(C) {
        path: Buffer<U8>; key: U64; model: AkObjModel; order: AkMeshOrder;
    }

    // AKLOD001 stores local material slots only. Image and MTL dependencies are resolved on each load.
    fn ak_mesh_cache_names(a: &mut AkArchive, names: &Buffer<AkObjName>) -> Unit {
        ak_put32(a,cast<U32>(len(names)));
        for i in 0..len(names) {
            let src: &Buffer<U8> = &(*names)[i].text;
            let n: USize = len(src);
            ak_put32(a,cast<U32>(n));
            if !ak_archive_room(a,n) { return; }
            for j in 0..n { a.bytes[a.at+j] = (*src)[j]; }
            a.at = a.at+n;
        }
    }

    fn ak_mesh_cache_read_names(a: &mut AkArchive, names: &mut Buffer<AkObjName>) -> Bool {
        let count: USize = cast<USize>(ak_take32(a));
        if a.bad || count > 65536 || count > (len(&a.bytes)-a.at)/5 { return false; }
        for i in 0..count {
            let n: USize = cast<USize>(ak_take32(a));
            if a.bad || n == 0 || n > len(&a.bytes)-a.at { return false; }
            push(names,AkObjName(ak_text_copy(slice(&a.bytes,a.at,n))));
            a.at = a.at+n;
        }
        return true;
    }

    fn ak_mesh_cache_clusters(a: &mut AkArchive, groups: &Buffer<AkMeshlet>) -> Unit {
        ak_put32(a,cast<U32>(len(groups)));
        for i in 0..len(groups) {
            let g: AkMeshlet = (*groups)[i];
            ak_put32(a,cast<U32>(g.count)); ak_put32(a,cast<U32>(g.vertices));
            let lo: AkVec3 = g.bounds.minimum;
            let hi: AkVec3 = g.bounds.maximum;
            ak_put_float(a,lo.x); ak_put_float(a,lo.y); ak_put_float(a,lo.z);
            ak_put_float(a,hi.x); ak_put_float(a,hi.y); ak_put_float(a,hi.z);
        }
    }

    fn ak_mesh_cache_read_clusters(a: &mut AkArchive, ranges: &Buffer<AkMeshRange>, size: USize,
        groups: &mut Buffer<AkMeshlet>) -> Bool {
        let count: USize = cast<USize>(ak_take32(a));
        if a.bad || count == 0 || count > size/3 || count > (len(&a.bytes)-a.at)/32 { return false; }
        let mut first: USize = 0;
        let mut part: USize = 0;
        for i in 0..count {
            let n: USize = cast<USize>(ak_take32(a));
            let vertices: USize = cast<USize>(ak_take32(a));
            if part >= len(ranges) || n == 0 || n%3 != 0 || n > 288 || vertices == 0 || vertices > 64 || vertices > n { return false; }
            let span: AkMeshRange = (*ranges)[part];
            if first+n > span.first+span.count { return false; }
            let mut box_: AkAabb = zero<AkAabb>();
            box_.minimum.x = ak_take_float(a); box_.minimum.y = ak_take_float(a); box_.minimum.z = ak_take_float(a);
            box_.maximum.x = ak_take_float(a); box_.maximum.y = ak_take_float(a); box_.maximum.z = ak_take_float(a);
            if a.bad || !ak_geo_valid_aabb(box_) { return false; }
            push(groups,AkMeshlet(first,n,vertices,part,box_));
            first = first+n;
            if first == span.first+span.count { part = part+1; }
        }
        return first == size && part == len(ranges);
    }

    fn ak_mesh_cache_save(cache: &AkMeshCache, model: &AkObjModel, order: &AkMeshOrder, pending: &mut AkImportWrite) -> Unit {
        let mesh: &AkMesh = &model.mesh;
        let size: USize = 68+32*len(&mesh.vertices)+4*len(&mesh.indices)+12*len(&mesh.ranges);
        if size > 67108864 || len(&mesh.ranges) == 0 || len(&mesh.meshlets) == 0 || len(&mesh.rig.weights) != 0 ||
            order.original || len(&mesh.levels) > 2 { return; }
        let mut a: AkArchive = ak_archive_new("AKLOD001",cache.key);
        ak_gl_mesh_write(&mut a,mesh,size);
        ak_mesh_cache_names(&mut a,&model.libraries);
        ak_mesh_cache_names(&mut a,&model.names);
        ak_mesh_cache_clusters(&mut a,&mesh.meshlets);
        ak_put_flag(&mut a,len(&order.indices) != 0);
        if len(&order.indices) != 0 {
            ak_geometry_put(&mut a,&order.indices,0);
            ak_mesh_cache_clusters(&mut a,&order.meshlets);
        }
        ak_put32(&mut a,cast<U32>(len(&mesh.levels)));
        for i in 0..len(&mesh.levels) {
            let lod: &AkMeshLod = &mesh.levels[i];
            if len(&lod.ranges) != len(&mesh.ranges) { return; }
            ak_put_float(&mut a,lod.error);
            ak_put32(&mut a,cast<U32>(len(&lod.indices)));
            ak_geometry_put(&mut a,&lod.indices,0);
            for j in 0..len(&lod.ranges) { ak_put32(&mut a,cast<U32>(lod.ranges[j].count)); }
        }
        if a.at <= 67108864 && ak_archive_end(&mut a) {
            *pending = AkImportWrite(ak_text_copy(slice(&cache.path,0,len(&cache.path))),move a.bytes,false);
        }
    }

    fn ak_mesh_cache_indices(a: &mut AkArchive, out: &mut Buffer<U32>, n: USize, vertices: USize) -> Bool {
        if n == 0 || n%3 != 0 || !ak_tree_take(a,out,0,n) { return false; }
        for i in 0..n { if cast<USize>((*out)[i]) >= vertices { return false; } }
        return true;
    }

    fn ak_mesh_cache_read(a: &mut AkArchive, glb: Bool, cache: &mut AkMeshCache) -> Bool {
        let mut model: AkObjModel = zero<AkObjModel>();
        let mut order: AkMeshOrder = zero<AkMeshOrder>();
        if !ak_gl_mesh_read(a,4294967295,&mut model.mesh) || !ak_mesh_cache_read_names(a,&mut model.libraries) ||
            !ak_mesh_cache_read_names(a,&mut model.names) { return false; }
        if glb && (len(&model.names) != 0 || len(&model.libraries) != 0) { return false; }
        if !glb && !ak_mesh_validate(&model.mesh,len(&model.names)+1) { return false; }
        let vertices: USize = len(&model.mesh.vertices);
        let mut count: USize = len(&model.mesh.indices);
        if !ak_mesh_cache_read_clusters(a,&model.mesh.ranges,count,&mut model.mesh.meshlets) { return false; }
        if ak_take_flag(a) {
            if !ak_mesh_cache_indices(a,&mut order.indices,count,vertices) ||
                !ak_mesh_cache_read_clusters(a,&model.mesh.ranges,count,&mut order.meshlets) { return false; }
        }
        let levels: USize = cast<USize>(ak_take32(a));
        if a.bad || levels > 2 { return false; }
        let mut error: F32 = 0.0;
        for i in 0..levels {
            let mut lod: AkMeshLod = zero<AkMeshLod>();
            lod.error = ak_take_float(a);
            let size: USize = cast<USize>(ak_take32(a));
            if a.bad || lod.error < error || size >= count || !ak_mesh_cache_indices(a,&mut lod.indices,size,vertices) { return false; }
            let mut first: USize = 0;
            for j in 0..len(&model.mesh.ranges) {
                let n: USize = cast<USize>(ak_take32(a));
                if n == 0 || n%3 != 0 || n > size-first { return false; }
                push(&mut lod.ranges,AkMeshRange(first,n,model.mesh.ranges[j].material));
                first = first+n;
            }
            if first != size { return false; }
            error = lod.error;
            count = size;
            push(&mut model.mesh.levels,move lod);
        }
        if a.bad || a.at != len(&a.bytes) { return false; }
        model.valid = true;
        cache.model = move model;
        cache.order = move order;
        return true;
    }

    fn ak_mesh_cache_take(cache: &mut AkMeshCache) -> AkObjModel {
        return move cache.model;
    }

    fn ak_mesh_cache_open(input: Slice<U8>, file: &Buffer<U8>, offset: U64, logical: &Buffer<U8>, overrides: Bool) -> AkMeshCache {
        let mut cache: AkMeshCache = zero<AkMeshCache>();
        let glb: Bool = len(logical) != 0;
        if len(input) < 1024 || len(input) > 67108864 || (glb && !ak_asset_has_extension(slice(logical,0,len(logical)),utf8_bytes(".glb"))) {
            return move cache;
        }
        let mut variant: U64 = 14695981039346656037;
        if overrides && !glb { variant = variant ^ U64(1); }
        if glb { cache.path = ak_gl_cache_file(slice(logical,0,len(logical)),variant,utf8_bytes(".aklod")); }
        else { cache.path = ak_gl_cache_file(slice(file,0,len(file)),variant ^ offset,utf8_bytes(".aklod")); }
        cache.key = ak_asset_hash(input,variant);
        let mut saved: OsRead = os_file_read(slice(&cache.path,0,len(&cache.path)),67108864);
        if saved.status == 0 && ak_archive_check(&saved.bytes,"AKLOD001",cache.key) {
            let mut a: AkArchive = AkArchive(move saved.bytes,32,false,true);
            ak_mesh_cache_read(&mut a,glb,&mut cache);
        }
        return move cache;
    }
}
