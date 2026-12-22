module ak.fbx
import ak.gltf_material
import ak.mesh_opt

native {
    record AkGlModel repr(C) {
        mesh: AkMesh; materials: AkGlMaterials; dependencies: Buffer<AkGlBlob>; status: I32; offset: USize;
    }

    // The codec supplies a bounded, process-local stream. All object ownership stays in DLM.
    record AkFbxReader repr(C) { data_: Buffer<U32>; at: USize; }
    fn ak_fbx_word(r: &mut AkFbxReader) -> USize {
        let i: USize = r.at; r.at = i+1;
        return cast<USize>(r.data_[i]);
    }
    fn ak_fbx_real(r: &mut AkFbxReader) -> F32 {
        let i: USize = r.at; r.at = i+1;
        return from_bits<F32>(r.data_[i]);
    }
    fn ak_fbx_vec(r: &mut AkFbxReader) -> AkVec3 {
        let x: F32 = ak_fbx_real(r);
        let y: F32 = ak_fbx_real(r);
        return AkVec3(x,y,ak_fbx_real(r));
    }
    fn ak_fbx_string(r: &mut AkFbxReader) -> Buffer<U8> {
        let count: USize = ak_fbx_word(r);
        let mut out: Buffer<U8> = buffer<U8>(count);
        for i in 0..count { out[i] = cast<U8>((r.data_[r.at+i/4] >> cast<U32>((i%4)*8)) & U32(255)); }
        r.at = r.at+(count+3)/4;
        return move out;
    }
    fn ak_fbx_trs(r: &mut AkFbxReader) -> AkJointLocal {
        let p: AkVec3 = ak_fbx_vec(r);
        let q: AkVec3 = ak_fbx_vec(r);
        let w: F32 = ak_fbx_real(r);
        return AkJointLocal(p,ak_geo_quat_normalize(AkQuat(q.x,q.y,q.z,w)),ak_fbx_vec(r));
    }

    fn ak_fbx_materials(r: &mut AkFbxReader, out: &mut AkGlModel, source: &mut AkAssetSource, owner: Slice<U8>) -> Bool {
        let n: USize = ak_fbx_word(r);
        push(&mut out.materials.entries,ak_mesh_material(AkVec3(1.0,1.0,1.0)));
        let linear: Array<F32,256> = ak_texture_linear();
        for i in 0..n {
            let mut item: AkMeshMaterial = ak_mesh_material(ak_fbx_vec(r));
            let file: Buffer<U8> = ak_fbx_string(r);
            let mut blob: Buffer<U8> = ak_fbx_string(r);
            let name: Slice<U8> = slice(&file,0,len(&file));
            let embedded: Bool = len(&blob) != 0;
            if len(name) != 0 && !embedded {
                let logical: Buffer<U8> = ak_model_reference(owner,name);
                if len(&logical) == 0 { return false; }
                let read_: OsRead = ak_asset_source_read(source,slice(&logical,0,len(&logical)),67108864);
                push(&mut out.dependencies,AkGlBlob(move logical));
                if read_.status != 0 { return false; }
                blob = move read_.bytes;
            }
            if len(&blob) != 0 {
                let data_: Slice<U8> = slice(&blob,0,len(&blob));
                let mut image: AkImage = zero<AkImage>();
                if ak_asset_has_extension(name,utf8_bytes(".bmp")) { image = ak_image_bmp(data_); }
                else if ak_asset_has_extension(name,utf8_bytes(".tga")) { image = ak_image_tga(data_); }
                else if ak_asset_has_extension(name,utf8_bytes(".psd")) { image = ak_image_composite(data_); }
                else { image = ak_gl_bitmap(data_); }
                if !image.valid { return false; }
                let mut options: AkTextureImport = zero<AkTextureImport>();
                if embedded { options = ak_texture_options(source,owner); }
                else {
                    let dep: &Buffer<U8> = &out.dependencies[len(&out.dependencies)-1].bytes;
                    options = ak_texture_options(source,slice(dep,0,len(dep)));
                }
                let map: AkTexture = ak_texture_import(move image,&linear,false,false,options);
                out.materials.bytes = out.materials.bytes+len(&map.pixels)*4+len(&map.levels)*size_of<AkTextureLevel>();
                if out.materials.bytes > 268435456 { return false; }
                push(&mut out.materials.images,move map);
                item.texture.index = len(&out.materials.images);
            }
            push(&mut out.materials.entries,item);
        }
        return true;
    }

    fn ak_fbx_part(r: &mut AkFbxReader, mesh: &mut AkMesh, materials: USize) -> Bool {
        let base: USize = len(&mesh.vertices);
        let n: USize = ak_fbx_word(r);
        if base+n > 4194304 { return false; }
        for i in 0..n {
            let mut v: AkMeshVertex = zero<AkMeshVertex>();
            v.position = ak_fbx_vec(r);
            v.normal = ak_geo_normalize(ak_fbx_vec(r),AkVec3(0.0,1.0,0.0));
            v.u = ak_fbx_real(r); v.v = ak_fbx_real(r);
            let count: USize = ak_fbx_word(r);
            let mut w: AkSkinVertex = zero<AkSkinVertex>();
            let mut extra: AkSkinVertex = zero<AkSkinVertex>();
            for j in 0..count {
                let bone: USize = ak_fbx_word(r);
                let weight: F32 = ak_fbx_real(r);
                if bone >= len(&mesh.rig.bones) { return false; }
                if weight > 0.0 { mesh.rig.bones[bone].bounds = ak_geo_expand(mesh.rig.bones[bone].bounds,v.position); }
                if j < 4 { w.joints[j] = cast<U32>(bone); w.weights[j] = weight; }
                else { extra.joints[j-4] = cast<U32>(bone); extra.weights[j-4] = weight; }
            }
            if count > 4 || len(&mesh.rig.extra) != 0 {
                if len(&mesh.rig.extra) == 0 { resize(&mut mesh.rig.extra,len(&mesh.rig.weights)); }
                push(&mut mesh.rig.extra,extra);
            }
            push(&mut mesh.rig.weights,w); push(&mut mesh.vertices,v);
        }
        let triangles: USize = ak_fbx_word(r);
        if len(&mesh.indices)+triangles*3 > 16777216 { return false; }
        for i in 0..triangles {
            let slot: USize = ak_fbx_word(r);
            let a: USize = ak_fbx_word(r);
            let b: USize = ak_fbx_word(r);
            let c: USize = ak_fbx_word(r);
            if slot >= materials || a >= n || b >= n || c >= n { return false; }
            let size: USize = len(&mesh.ranges);
            if size == 0 || mesh.ranges[size-1].material != slot {
                push(&mut mesh.ranges,AkMeshRange(len(&mesh.indices),3,slot));
            } else { mesh.ranges[size-1].count = mesh.ranges[size-1].count+3; }
            ak_mesh_triangle(mesh,cast<U32>(base+a),cast<U32>(base+c),cast<U32>(base+b));
        }
        return true;
    }

    fn ak_fbx_clips(r: &mut AkFbxReader, rig: &mut AkRig) -> Unit {
        let count: USize = ak_fbx_word(r);
        let n: USize = len(&rig.nodes);
        for i in 0..count {
            let mut clip: AkClip = zero<AkClip>();
            clip.name = ak_fbx_string(r);
            clip.duration = ak_fbx_real(r);
            let steps: USize = ak_fbx_word(r);
            for k in 0..n*3 { push(&mut clip.tracks,AkTrack(k/3,cast<U32>(k%3),0,buffer<AkKeyframe>(steps+1))); }
            for frame in 0..steps+1 {
                let t: F32 = clip.duration*(cast<F32>(frame)/cast<F32>(steps));
                for j in 0..n {
                    let v: AkJointLocal = ak_fbx_trs(r);
                    let mut key: AkKeyframe = zero<AkKeyframe>();
                    key.time = t; key.value = AkQuat(v.position.x,v.position.y,v.position.z,0.0);
                    clip.tracks[j*3].keys[frame] = key;
                    key.value = v.rotation; clip.tracks[j*3+1].keys[frame] = key;
                    key.value = AkQuat(v.scale.x,v.scale.y,v.scale.z,0.0);
                    clip.tracks[j*3+2].keys[frame] = key;
                }
            }
            push(&mut rig.clips,move clip);
        }
    }

    fn ak_fbx_load(source: &mut AkAssetSource, path: Slice<U8>, input: Slice<U8>) -> AkGlModel {
        let mut out: AkGlModel = zero<AkGlModel>();
        let mut r: AkFbxReader = zero<AkFbxReader>();
        let mut unused: USize = 0;
        out.status = -45;
        r.data_ = ak_codec_decode(input,3,&mut out.offset,&mut unused);
        if len(&r.data_) == 0 { return move out; }
        out.status = -46;
        if !ak_fbx_materials(&mut r,&mut out,source,path) { return move out; }
        out.status = -47;
        let n: USize = ak_fbx_word(&mut r);
        for i in 0..n {
            let trs: AkJointLocal = ak_fbx_trs(&mut r);
            let mut inv: AkMat4 = ak_geo_mat_identity();
            for j in 0..12 { inv.values[j/3*4+j%3] = ak_fbx_real(&mut r); }
            push(&mut out.mesh.rig.nodes,AkRigNode(0,trs,ak_geo_mat_identity(),false,0,0));
            push(&mut out.mesh.rig.order,i);
            push(&mut out.mesh.rig.bones,AkBone(i,inv,ak_geo_empty_aabb()));
        }
        let parts: USize = ak_fbx_word(&mut r);
        for i in 0..parts { if !ak_fbx_part(&mut r,&mut out.mesh,len(&out.materials.entries)) { return move out; } }
        ak_fbx_clips(&mut r,&mut out.mesh.rig);
        if r.at != len(&r.data_) { return move out; }
        let pose: AkPose = ak_pose_sample(&out.mesh.rig,zero<AkPlayback>(),0.0);
        if !ak_geo_valid_aabb(pose.bounds) { return move out; }
        out.mesh.bounds = pose.bounds;
        if len(&out.mesh.rig.clips) == 0 { out.mesh = ak_mesh_deform(&out.mesh,&pose); }
        if ak_mesh_validate(&out.mesh,len(&out.materials.entries)) { out.status = 0; }
        return move out;
    }
}
