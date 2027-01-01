module ak.gltf
import ak.gltf_morph
import ak.fbx
import ak.treegen
import ak.mesh_opt

native {
    record AkGlAttributes repr(C) {
        position: AkGlAccess; normal: AkGlAccess; uv: AkGlAccess; joints: AkGlAccess; weights: AkGlAccess;
        joints1: AkGlAccess; weights1: AkGlAccess;
    }

    fn ak_gl_influence_pair(joints: AkGlAccess, weights: AkGlAccess, n: USize) -> Bool {
        return joints.count == n && joints.width == 4 && !joints.normalized &&
            (joints.kind == 5121 || joints.kind == 5123) && weights.count == n && weights.width == 4 &&
            (weights.kind == 5126 || (weights.normalized && (weights.kind == 5121 || weights.kind == 5123)));
    }

    fn ak_gl_attributes(file: &AkGlFile, id: USize, skin: Bool, out: &mut AkGlAttributes) -> Bool {
        out.position = ak_gl_field(file,id,"POSITION");
        let n: USize = out.position.count;
        if out.position.width != 3 || out.position.kind != 5126 || n == 0 { return false; }
        if ak_gl_get(&file.json,id,"NORMAL") != 0 {
            out.normal = ak_gl_field(file,id,"NORMAL");
            if out.normal.width != 3 || out.normal.kind != 5126 || out.normal.count != n { return false; }
        }
        if ak_gl_get(&file.json,id,"TEXCOORD_0") != 0 {
            out.uv = ak_gl_field(file,id,"TEXCOORD_0");
            if out.uv.width != 2 || out.uv.count != n || (!out.uv.normalized && out.uv.kind != 5126) { return false; }
        }
        if !skin { return true; }
        out.joints = ak_gl_field(file,id,"JOINTS_0");
        out.weights = ak_gl_field(file,id,"WEIGHTS_0");
        if !ak_gl_influence_pair(out.joints,out.weights,n) || ak_gl_get(&file.json,id,"JOINTS_2") != 0 ||
            ak_gl_get(&file.json,id,"WEIGHTS_2") != 0 { return false; }
        if ak_gl_get(&file.json,id,"JOINTS_1") != 0 || ak_gl_get(&file.json,id,"WEIGHTS_1") != 0 {
            out.joints1 = ak_gl_field(file,id,"JOINTS_1");
            out.weights1 = ak_gl_field(file,id,"WEIGHTS_1");
            if !ak_gl_influence_pair(out.joints1,out.weights1,n) { return false; }
        }
        return true;
    }

    fn ak_gl_influences(file: &AkGlFile, j: AkGlAccess, weights: AkGlAccess, skin: AkGlSkin, vertex: USize,
        out: &mut AkSkinVertex) -> F32 {
        let mut total: F32 = 0.0;
        for k in 0..4 {
            let joint: USize = cast<USize>(ak_gl_read(file,j,vertex,k));
            let weight: F32 = ak_gl_float(file,weights,vertex,k);
            if joint >= skin.count || !ak_gl_unit(weight) { return -1.0; }
            out.joints[k] = cast<U32>(skin.start+joint);
            out.weights[k] = weight;
            total = total+weight;
        }
        return total;
    }

    fn ak_gl_weight_bounds(rig: &mut AkRig, influences: AkSkinVertex, p: AkVec3) -> Unit {
        for k in 0..4 {
            if influences.weights[k] == 0.0 { continue; }
            let index: USize = cast<USize>(influences.joints[k]);
            rig.bones[index].bounds = ak_geo_expand(rig.bones[index].bounds,p);
        }
    }

    fn ak_gl_vertices(file: &AkGlFile, a: AkGlAttributes, skin: AkGlSkin, rigid: Bool, mesh: &mut AkMesh) -> Bool {
        if a.position.count > 4194304-len(&mesh.vertices) { return false; }
        for i in 0..a.position.count {
            let p: AkVec3 = ak_gl_vec(file,a.position,i);
            let mut v: AkMeshVertex = zero<AkMeshVertex>();
            v.position = p;
            if a.normal.count != 0 { v.normal = ak_gl_vec(file,a.normal,i); }
            if a.uv.count != 0 { v.u = ak_gl_float(file,a.uv,i,0); v.v = 1.0-ak_gl_float(file,a.uv,i,1); }
            if !ak_geo_vec_finite(p) || !ak_geo_vec_finite(v.normal) || !is_finite(v.u) || !is_finite(v.v) { return false; }
            if rigid { push(&mut mesh.vertices,v); continue; }
            let mut influences: AkSkinVertex = zero<AkSkinVertex>();
            let mut extra: AkSkinVertex = zero<AkSkinVertex>();
            if skin.count == 0 {
                influences.joints[0] = cast<U32>(skin.start);
                influences.weights[0] = 1.0;
            } else {
                let mut total: F32 = ak_gl_influences(file,a.joints,a.weights,skin,i,&mut influences);
                if total < 0.0 { return false; }
                if a.joints1.count != 0 {
                    let additional: F32 = ak_gl_influences(file,a.joints1,a.weights1,skin,i,&mut extra);
                    if additional < 0.0 { return false; }
                    total = total+additional;
                }
                if total < 0.000001 { return false; }
                for k in 0..4 {
                    influences.weights[k] = influences.weights[k]/total;
                    extra.weights[k] = extra.weights[k]/total;
                }
            }
            ak_gl_weight_bounds(&mut mesh.rig,influences,p);
            if a.joints1.count != 0 || len(&mesh.rig.extra) != 0 {
                if len(&mesh.rig.extra) == 0 { resize(&mut mesh.rig.extra,len(&mesh.rig.weights)); }
                ak_gl_weight_bounds(&mut mesh.rig,extra,p);
                push(&mut mesh.rig.extra,extra);
            }
            push(&mut mesh.rig.weights,influences);
            push(&mut mesh.vertices,v);
        }
        return true;
    }

    fn ak_gl_primitive(file: &AkGlFile, primitive: USize, node: AkRigNode, skin: AkGlSkin, materials: USize, rigid: Bool, mesh: &mut AkMesh) -> Bool {
        let doc: &JsonDocument = &file.json;
        let mode: USize = ak_gl_uint(doc,primitive,"mode",4);
        if mode < 4 || mode > 6 { return false; }
        let mut a: AkGlAttributes = zero<AkGlAttributes>();
        if !ak_gl_attributes(file,ak_gl_get(doc,primitive,"attributes"),skin.count != 0,&mut a) { return false; }
        let base: USize = len(&mesh.vertices);
        let first: USize = len(&mesh.indices);
        if !ak_gl_vertices(file,a,skin,rigid,mesh) || !ak_gl_morph_data(file,primitive,node,base,a.position.count,&mut mesh.rig.morph) {
            return false;
        }
        let mut count: USize = a.position.count;
        let indices: AkGlAccess = ak_gl_field(file,primitive,"indices");
        if ak_gl_get(doc,primitive,"indices") != 0 {
            if indices.width != 1 || indices.normalized ||
                (indices.kind != 5121 && indices.kind != 5123 && indices.kind != 5125) { return false; }
            count = indices.count;
        }
        if count < 3 || (mode == 4 && count%3 != 0) { return false; }
        let mut triangles: USize = count-2;
        if mode == 4 { triangles = count/3; }
        if triangles*3 > 16777216-first { return false; }
        for i in 0..triangles {
            let mut ids: Array<USize,3> = array<Array<USize,3>>(i*3,i*3+1,i*3+2);
            if mode == 5 { ids = array<Array<USize,3>>(i+i%2,i+1-i%2,i+2); }
            if mode == 6 { ids = array<Array<USize,3>>(0,i+1,i+2); }
            for j in 0..3 {
                if indices.count != 0 { ids[j] = cast<USize>(ak_gl_read(file,indices,ids[j],0)); }
                if ids[j] >= a.position.count { return false; }
                ids[j] = ids[j]+base;
            }
            let x: USize = ids[0];
            let y: USize = ids[1];
            let z: USize = ids[2];
            if x == y || y == z || x == z { continue; }
            if a.normal.count == 0 {
                let point: AkVec3 = mesh.vertices[x].position;
                let n: AkVec3 = ak_geo_cross(ak_geo_subtract(mesh.vertices[y].position,point),ak_geo_subtract(mesh.vertices[z].position,point));
                for j in 0..3 { mesh.vertices[ids[j]].normal = ak_geo_add(mesh.vertices[ids[j]].normal,n); }
            }
            ak_mesh_triangle(mesh,cast<U32>(x),cast<U32>(z),cast<U32>(y));
        }
        if first == len(&mesh.indices) { return false; }
        for i in base..len(&mesh.vertices) {
            mesh.vertices[i].normal = ak_geo_normalize(mesh.vertices[i].normal,AkVec3(0.0,1.0,0.0));
        }
        let mut material: USize = 0;
        if ak_gl_get(doc,primitive,"material") != 0 {
            material = 1+ak_gl_uint(doc,primitive,"material",materials);
            if material >= materials { return false; }
        }
        push(&mut mesh.ranges,AkMeshRange(first,len(&mesh.indices)-first,material));
        return true;
    }

    fn ak_gl_geometry(file: &AkGlFile, tree: &AkGlTree, mesh: &mut AkMesh, materials: USize) -> Bool {
        let doc: &JsonDocument = &file.json;
        let meshes: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"meshes"));
        let rigid: Bool = len(&mesh.rig.clips) == 0 && len(&tree.skins) == 0 && len(&mesh.rig.morph.targets) == 0;
        let mut globals: Buffer<AkMat4> = buffer<AkMat4>(0);
        if rigid {
            globals = ak_pose_nodes(&mesh.rig,zero<AkPlayback>(),0.0);
            mesh.bounds = ak_geo_empty_aabb();
        }
        for i in 0..len(&tree.nodes) {
            let node: USize = tree.nodes[i];
            if tree.active[i] == 0 || ak_gl_get(doc,node,"mesh") == 0 { continue; }
            let index: USize = ak_gl_uint(doc,node,"mesh",len(&meshes));
            if index >= len(&meshes) { return false; }
            let mut skin: AkGlSkin = AkGlSkin(len(&mesh.rig.bones),0);
            if ak_gl_get(doc,node,"skin") != 0 {
                let at: USize = ak_gl_uint(doc,node,"skin",len(&tree.skins));
                if at >= len(&tree.skins) { return false; }
                skin = tree.skins[at];
            } else if !rigid {
                push(&mut mesh.rig.bones,AkBone(i,ak_geo_mat_identity(),ak_geo_empty_aabb()));
            }
            let parts: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,meshes[index],"primitives"));
            if len(&parts) == 0 { return false; }
            let current: AkRigNode = mesh.rig.nodes[i];
            let start: USize = len(&mesh.vertices);
            for j in 0..len(&parts) { if !ak_gl_primitive(file,parts[j],current,skin,materials,rigid,mesh) { return false; } }
            // Finish generated normals in object space before baking this node in place.
            if rigid {
                let matrix: AkMat4 = globals[i];
                let mut bounds: AkAabb = ak_geo_empty_aabb();
                for k in start..len(&mesh.vertices) {
                    let v: &mut AkMeshVertex = &mut mesh.vertices[k];
                    bounds = ak_geo_expand(bounds,v.position);
                    v.position = ak_geo_transform_point(matrix,v.position);
                    v.normal = ak_skin_normal(matrix,v.normal);
                }
                mesh.bounds = ak_geo_union(mesh.bounds,ak_pose_bounds(matrix,bounds));
            }
        }
        if len(&mesh.vertices) == 0 { return false; }
        if rigid {
            mesh.rig = zero<AkRig>();
        } else {
            let pose: AkPose = ak_pose_sample(&mesh.rig,zero<AkPlayback>(),0.0);
            mesh.bounds = pose.bounds;
        }
        if !ak_geo_valid_aabb(mesh.bounds) { return false; }
        return ak_mesh_validate(&*mesh,materials);
    }

    // Decoded rigid geometry is independent of sampler and material bindings.
    // Only self-contained buffers qualify. The material graph and external
    // images are resolved against the current mount on every load.
    fn ak_gl_cache_file(path: Slice<U8>, variant: U64, extension: Slice<U8>) -> Buffer<U8> {
        let mut name: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/models/"));
        ak_text_unsigned(&mut name,ak_asset_hash(path,variant));
        ak_text_append(&mut name,extension);
        return move name;
    }

    fn ak_gl_mesh_restore(path: Slice<U8>, key: U64, materials: USize, dst: &mut AkMesh) -> Bool {
        let mut read: OsRead = os_file_read(path,16777216);
        if read.status != 0 || !ak_archive_check(&read.bytes,"AKMESH01",key) { return false; }
        let mut a: AkArchive = AkArchive(move read.bytes,32,false,true);
        let mut mesh: AkMesh = zero<AkMesh>();
        if !ak_gl_mesh_read(&mut a,materials,&mut mesh) || a.at != len(&a.bytes) { return false; }
        *dst = move mesh;
        return true;
    }

    fn ak_gl_mesh_read(a: &mut AkArchive, materials: USize, dst: &mut AkMesh) -> Bool {
        let vertices: USize = cast<USize>(ak_take32(a));
        let indices: USize = cast<USize>(ak_take32(a));
        let parts: USize = cast<USize>(ak_take32(a));
        if a.bad || vertices == 0 || indices == 0 || parts == 0 || parts > indices/3 ||
            68+32*vertices+4*indices+12*parts > len(&a.bytes) { return false; }
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds.minimum.x = ak_take_float(a); mesh.bounds.minimum.y = ak_take_float(a); mesh.bounds.minimum.z = ak_take_float(a);
        mesh.bounds.maximum.x = ak_take_float(a); mesh.bounds.maximum.y = ak_take_float(a); mesh.bounds.maximum.z = ak_take_float(a);
        if a.bad || !ak_geo_valid_aabb(mesh.bounds) { return false; }
        resize(&mut mesh.vertices,vertices);
        for i in 0..vertices {
            let at: USize = 68+i*32;
            let p: AkVec3 = AkVec3(from_bits<F32>(read_le<U32>(&a.bytes,at)),from_bits<F32>(read_le<U32>(&a.bytes,at+4)),from_bits<F32>(read_le<U32>(&a.bytes,at+8)));
            let n: AkVec3 = AkVec3(from_bits<F32>(read_le<U32>(&a.bytes,at+12)),from_bits<F32>(read_le<U32>(&a.bytes,at+16)),from_bits<F32>(read_le<U32>(&a.bytes,at+20)));
            mesh.vertices[i] = AkMeshVertex(p,n,from_bits<F32>(read_le<U32>(&a.bytes,at+24)),from_bits<F32>(read_le<U32>(&a.bytes,at+28)));
        }
        a.at = 68+32*vertices;
        if !ak_tree_take(a,&mut mesh.indices,0,indices) { return false; }
        for i in 0..parts {
            let first: USize = cast<USize>(ak_take32(a));
            let count: USize = cast<USize>(ak_take32(a));
            let mat: USize = cast<USize>(ak_take32(a));
            push(&mut mesh.ranges,AkMeshRange(first,count,mat));
        }
        if a.bad || !ak_mesh_validate(&mesh,materials) { return false; }
        *dst = move mesh;
        return true;
    }

    fn ak_gl_mesh_save(path: Slice<U8>, key: U64, mesh: &AkMesh, pending: &mut AkImportWrite) -> Unit {
        let size: USize = 68+32*len(&mesh.vertices)+4*len(&mesh.indices)+12*len(&mesh.ranges);
        if size > 16777216 { return; }
        let mut a: AkArchive = ak_archive_new("AKMESH01",key);
        ak_gl_mesh_write(&mut a,mesh,size);
        if ak_archive_end(&mut a) { *pending = AkImportWrite(ak_text_copy(path),move a.bytes,false); }
    }

    fn ak_gl_mesh_write(a: &mut AkArchive, mesh: &AkMesh, size: USize) -> Unit {
        resize(&mut a.bytes,size);
        ak_put32(a,cast<U32>(len(&mesh.vertices)));
        ak_put32(a,cast<U32>(len(&mesh.indices)));
        ak_put32(a,cast<U32>(len(&mesh.ranges)));
        let lo: AkVec3 = mesh.bounds.minimum; let hi: AkVec3 = mesh.bounds.maximum;
        ak_put_float(a,lo.x); ak_put_float(a,lo.y); ak_put_float(a,lo.z);
        ak_put_float(a,hi.x); ak_put_float(a,hi.y); ak_put_float(a,hi.z);
        for i in 0..len(&mesh.vertices) {
            let v: AkMeshVertex = mesh.vertices[i];
            let at: USize = 68+i*32;
            write_le<U32>(&mut a.bytes,at,bits(v.position.x)); write_le<U32>(&mut a.bytes,at+4,bits(v.position.y));
            write_le<U32>(&mut a.bytes,at+8,bits(v.position.z)); write_le<U32>(&mut a.bytes,at+12,bits(v.normal.x));
            write_le<U32>(&mut a.bytes,at+16,bits(v.normal.y)); write_le<U32>(&mut a.bytes,at+20,bits(v.normal.z));
            write_le<U32>(&mut a.bytes,at+24,bits(v.u)); write_le<U32>(&mut a.bytes,at+28,bits(v.v));
        }
        a.at = 68+32*len(&mesh.vertices);
        ak_geometry_put(a,&mesh.indices,0);
        for i in 0..len(&mesh.ranges) {
            ak_put32(a,cast<U32>(mesh.ranges[i].first));
            ak_put32(a,cast<U32>(mesh.ranges[i].count));
            ak_put32(a,cast<U32>(mesh.ranges[i].material));
        }
    }

    fn ak_gl_map_restore(path: Slice<U8>, key: U64, options: AkTextureImport, usage: AkGlUsage,
        cost: &mut AkGlCost, available: USize) -> AkTexture {
        let mut read: OsRead = os_file_read(path,16777216);
        if read.status != 0 || !ak_archive_check(&read.bytes,"AKGMAP01",key) { return zero<AkTexture>(); }
        let mut a: AkArchive = AkArchive(move read.bytes,32,false,true);
        let expanded: USize = cast<USize>(ak_take32(&mut a));
        let mut w: USize = cast<USize>(ak_take32(&mut a));
        let mut h: USize = cast<USize>(ak_take32(&mut a));
        if a.bad || expanded > available || w == 0 || h == 0 || w > 65536 || h > 65536 ||
            w*h*6 > expanded { return zero<AkTexture>(); }
        let mut out: AkTexture = zero<AkTexture>();
        out.options = options;
        out.raw = usage.mode >= 3 || options.normal || options.codec == 4 || options.codec == 5;
        let mut n: USize = 0;
        while true {
            push(&mut out.levels,AkTextureLevel(n,w,h));
            n = n+w*h;
            if (w == 1 && h == 1) || options.single { break; }
            w = ak_texture_down_size(w);
            h = ak_texture_down_size(h);
        }
        let bytes: USize = n*4+len(&out.levels)*size_of<AkTextureLevel>();
        if a.at+n*4 != len(&a.bytes) || bytes > available || !ak_tree_take(&mut a,&mut out.pixels,0,n) {
            return zero<AkTexture>();
        }
        cost.expanded = expanded;
        cost.bytes = bytes;
        out.stamp = ak_texture_stamp(&out);
        return move out;
    }

    fn ak_gl_map_import(path: Slice<U8>, bytes: Slice<U8>, usage: AkGlUsage, options: AkTextureImport,
        linear: &Array<F32,256>, cost: &mut AkGlCost, available: USize, pending: &mut AkImportWrite) -> AkTexture {
        if len(path) == 0 || len(bytes) < 4096 {
            return ak_gl_prepare_image(ak_gl_bitmap(bytes),usage,options,linear,cost,available);
        }
        let id: AkAssetGuid = ak_gl_map_key(zero<AkAssetGuid>(),usage);
        let mut variant: U64 = cast<U64>(options.codec) | (cast<U64>(options.limit) << 8);
        if options.normal { variant = variant | U64(65536); }
        if options.single { variant = variant | U64(131072); }
        if options.point { variant = variant | U64(262144); }
        let key: U64 = ak_asset_hash(bytes,wrapping_mul(id.high ^ (variant << 8),U64(1099511628211)) ^ id.low);
        let name: Buffer<U8> = ak_gl_cache_file(path,id.high,utf8_bytes(".akmap"));
        let hit: AkTexture = ak_gl_map_restore(slice(&name,0,len(&name)),key,options,usage,cost,available);
        if len(&hit.levels) != 0 { return move hit; }
        let map: AkTexture = ak_gl_prepare_image(ak_gl_bitmap(bytes),usage,options,linear,cost,available);
        if len(&map.levels) != 0 && len(&map.pixels) <= (16777216-44)/4 {
            let mut a: AkArchive = ak_archive_new("AKGMAP01",key);
            ak_put32(&mut a,cast<U32>(cost.expanded));
            ak_put32(&mut a,cast<U32>(map.levels[0].width));
            ak_put32(&mut a,cast<U32>(map.levels[0].height));
            ak_tree_put(&mut a,&map.pixels,0);
            if ak_archive_end(&mut a) { *pending = AkImportWrite(move name,move a.bytes,false); }
        }
        return move map;
    }

    fn ak_gl_load(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>) -> AkGlModel {
        return ak_gl_load_mode(source,path,input,false);
    }

    fn ak_gl_load_mode(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>, defer_images: Bool) -> AkGlModel {
        let mut pending: AkImportWrite = zero<AkImportWrite>();
        let out: AkGlModel = ak_gl_load_stage(source,path,input,defer_images,&mut pending);
        if out.status == 0 { ak_import_commit(&pending); }
        return move out;
    }

    fn ak_gl_load_stage(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>, defer_images: Bool,
        pending: &mut AkImportWrite) -> AkGlModel {
        let mut prepared: AkMesh = zero<AkMesh>();
        let mut eligible: Bool = false;
        return ak_gl_load_prepared(source,path,input,defer_images,pending,false,&mut prepared,&mut eligible);
    }

    fn ak_gl_load_prepared(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>, defer_images: Bool,
        pending: &mut AkImportWrite, stream: Bool, prepared: &mut AkMesh, eligible: &mut Bool) -> AkGlModel {
        *eligible = false;
        if ak_asset_has_extension(path,utf8_bytes(".treegen")) {
            if defer_images { return ak_treegen_stage(path,input,pending); }
            return ak_treegen_load(input);
        }
        if ak_asset_has_extension(path,utf8_bytes(".fbx")) { return ak_fbx_load(source,path,input); }
        let mut file: AkGlFile = zero<AkGlFile>();
        let mut out: AkGlModel = zero<AkGlModel>();
        out.status = -41;
        if !ak_gl_bytes(&mut file,source,path,input) || !ak_gl_accessors(&mut file) {
            out.offset = file.json.error.offset;
            return move out;
        }
        let mut tree: AkGlTree = zero<AkGlTree>();
        out.status = -42;
        if !ak_gl_hierarchy(&file.json,&mut tree,&mut out.mesh.rig) || !ak_gl_skins(&file,&mut tree,&mut out.mesh.rig) ||
            !ak_gl_morph_layout(&file,&tree,&mut out.mesh.rig) || !ak_gl_clips(&file,&mut tree,&mut out.mesh.rig) { return move out; }
        // Check external vertex/index buffers before resolving images. An
        // external texture never makes an embedded mesh stale.
        let rigid: Bool = defer_images && len(&file.names) == 0 && len(&out.mesh.rig.clips) == 0 &&
            len(&tree.skins) == 0 && len(&out.mesh.rig.morph.targets) == 0 && ak_asset_has_extension(path,utf8_bytes(".glb"));
        let cacheable: Bool = rigid && len(input) >= 65536 && len(input) <= 16777216;
        *eligible = stream && rigid;
        out.status = -43;
        out.materials.defer_images = defer_images;
        out.materials.limit = 268435456-file.used;
        if !ak_gl_materials(&mut file,source,path,&mut out.materials) { return move out; }
        out.status = -44;
        if *eligible && len(&prepared.vertices) != 0 && ak_mesh_validate(&*prepared,len(&out.materials.entries)) {
            out.mesh = move *prepared;
        } else if cacheable {
            let key: U64 = ak_archive_hash(input);
            let name: Buffer<U8> = ak_gl_cache_file(path,14695981039346656037,utf8_bytes(".akmesh"));
            let entry: Slice<U8> = slice(&name,0,len(&name));
            if !ak_gl_mesh_restore(entry,key,len(&out.materials.entries),&mut out.mesh) {
                if !ak_gl_geometry(&file,&tree,&mut out.mesh,len(&out.materials.entries)) { return move out; }
                if !stream { ak_gl_mesh_save(entry,key,&out.mesh,pending); }
            }
        } else if !ak_gl_geometry(&file,&tree,&mut out.mesh,len(&out.materials.entries)) { return move out; }
        out.dependencies = move file.names;
        out.status = 0;
        return move out;
    }

    fn ak_gl_rig_size(rig: &AkRig) -> USize {
        let mut bytes: USize = len(&rig.nodes)*size_of<AkRigNode>()+len(&rig.order)*size_of<USize>()+
            len(&rig.bones)*size_of<AkBone>()+(len(&rig.weights)+len(&rig.extra))*size_of<AkSkinVertex>()+len(&rig.clips)*size_of<AkClip>();
        bytes = bytes+len(&rig.morph.targets)*size_of<AkMorphTarget>()+len(&rig.morph.vertices)*size_of<AkMorphVertex>()+
            len(&rig.morph.deltas)*size_of<AkMorphDelta>();
        for i in 0..len(&rig.clips) {
            let clip: &AkClip = &rig.clips[i];
            bytes = bytes+len(&clip.name)+len(&clip.tracks)*size_of<AkTrack>();
            for j in 0..len(&clip.tracks) { bytes = bytes+len(&clip.tracks[j].keys)*size_of<AkKeyframe>(); }
        }
        return bytes;
    }
}
