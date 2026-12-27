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

    fn ak_gl_vertices(file: &AkGlFile, a: AkGlAttributes, skin: AkGlSkin, mesh: &mut AkMesh) -> Bool {
        if a.position.count > 4194304-len(&mesh.vertices) { return false; }
        for i in 0..a.position.count {
            let p: AkVec3 = ak_gl_vec(file,a.position,i);
            let mut v: AkMeshVertex = zero<AkMeshVertex>();
            v.position = p;
            if a.normal.count != 0 { v.normal = ak_gl_vec(file,a.normal,i); }
            if a.uv.count != 0 { v.u = ak_gl_float(file,a.uv,i,0); v.v = 1.0-ak_gl_float(file,a.uv,i,1); }
            if !ak_geo_vec_finite(p) || !ak_geo_vec_finite(v.normal) || !is_finite(v.u) || !is_finite(v.v) { return false; }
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

    fn ak_gl_primitive(file: &AkGlFile, primitive: USize, node: AkRigNode, skin: AkGlSkin, materials: USize, mesh: &mut AkMesh) -> Bool {
        let doc: &JsonDocument = &file.json;
        let mode: USize = ak_gl_uint(doc,primitive,"mode",4);
        if mode < 4 || mode > 6 { return false; }
        let mut a: AkGlAttributes = zero<AkGlAttributes>();
        if !ak_gl_attributes(file,ak_gl_get(doc,primitive,"attributes"),skin.count != 0,&mut a) { return false; }
        let base: USize = len(&mesh.vertices);
        let first: USize = len(&mesh.indices);
        if !ak_gl_vertices(file,a,skin,mesh) || !ak_gl_morph_data(file,primitive,node,base,a.position.count,&mut mesh.rig.morph) {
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
            } else {
                push(&mut mesh.rig.bones,AkBone(i,ak_geo_mat_identity(),ak_geo_empty_aabb()));
            }
            let parts: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,meshes[index],"primitives"));
            if len(&parts) == 0 { return false; }
            let current: AkRigNode = mesh.rig.nodes[i];
            for j in 0..len(&parts) { if !ak_gl_primitive(file,parts[j],current,skin,materials,mesh) { return false; } }
        }
        if len(&mesh.vertices) == 0 { return false; }
        let pose: AkPose = ak_pose_sample(&mesh.rig,zero<AkPlayback>(),0.0);
        if !ak_geo_valid_aabb(pose.bounds) { return false; }
        mesh.bounds = pose.bounds;
        if len(&mesh.rig.clips) == 0 && len(&tree.skins) == 0 && len(&mesh.rig.morph.targets) == 0 {
            let baked: AkMesh = ak_mesh_deform(&*mesh,&pose);
            *mesh = move baked;
        }
        return ak_mesh_validate(&*mesh,materials);
    }

    fn ak_gl_load(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>) -> AkGlModel {
        return ak_gl_load_mode(source,path,input,false);
    }

    fn ak_gl_load_mode(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>, defer_images: Bool) -> AkGlModel {
        if ak_asset_has_extension(path,utf8_bytes(".treegen")) { return ak_treegen_load(input); }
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
        out.status = -43;
        out.materials.defer_images = defer_images;
        out.materials.limit = 268435456-file.used;
        if !ak_gl_materials(&mut file,source,path,&mut out.materials) { return move out; }
        out.status = -44;
        if !ak_gl_geometry(&file,&tree,&mut out.mesh,len(&out.materials.entries)) { return move out; }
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
