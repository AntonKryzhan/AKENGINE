module ak.gltf_rig
import ak.gltf_access

native {
    record AkGlSkin repr(C) { start: USize; count: USize; }
    record AkGlTree repr(C) { nodes: Buffer<USize>; active: Buffer<U8>; skins: Buffer<AkGlSkin>; keys: USize; }

    fn ak_gl_local(doc: &JsonDocument, id: USize, node: &mut AkRigNode) -> Bool {
        let matrix: USize = ak_gl_get(doc,id,"matrix");
        let p: USize = ak_gl_get(doc,id,"translation");
        let q: USize = ak_gl_get(doc,id,"rotation");
        let s: USize = ak_gl_get(doc,id,"scale");
        if matrix != 0 {
            node.fixed = true;
            return p == 0 && q == 0 && s == 0 && ak_gl_vector(doc,matrix,16,&mut node.matrix.values) &&
                node.matrix.values[3] == 0.0 && node.matrix.values[7] == 0.0 && node.matrix.values[11] == 0.0 &&
                node.matrix.values[15] == 1.0;
        }
        let mut v: Array<F32,16> = zero<Array<F32,16>>();
        node.trs.rotation = ak_geo_quat_identity();
        node.trs.scale = AkVec3(1.0,1.0,1.0);
        if p != 0 {
            if !ak_gl_vector(doc,p,3,&mut v) { return false; }
            node.trs.position = AkVec3(v[0],v[1],v[2]);
        }
        if q != 0 {
            if !ak_gl_vector(doc,q,4,&mut v) { return false; }
            node.trs.rotation = ak_geo_quat_normalize(AkQuat(v[0],v[1],v[2],v[3]));
        }
        if s != 0 {
            if !ak_gl_vector(doc,s,3,&mut v) { return false; }
            node.trs.scale = AkVec3(v[0],v[1],v[2]);
        }
        return true;
    }

    fn ak_gl_hierarchy(doc: &JsonDocument, tree: &mut AkGlTree, rig: &mut AkRig) -> Bool {
        tree.nodes = ak_gl_array(doc,ak_gl_get(doc,doc.root,"nodes"));
        let n: USize = len(&tree.nodes);
        if n == 0 || n > 131072 { return false; }
        resize(&mut rig.nodes,n);
        resize(&mut tree.active,n);
        for i in 0..n {
            if !ak_gl_local(doc,tree.nodes[i],&mut rig.nodes[i]) { return false; }
            let children: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,tree.nodes[i],"children"));
            for j in 0..len(&children) {
                let child: USize = ak_gl_index(doc,children[j]);
                if child >= n || child == i || rig.nodes[child].parent != 0 { return false; }
                rig.nodes[child].parent = i+1;
            }
        }
        let scenes: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"scenes"));
        if len(&scenes) != 0 {
            let at: USize = ak_gl_uint(doc,doc.root,"scene",0);
            if at >= len(&scenes) { return false; }
            let roots: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,scenes[at],"nodes"));
            for j in 0..len(&roots) {
                let index: USize = ak_gl_index(doc,roots[j]);
                if index >= n || rig.nodes[index].parent != 0 || tree.active[index] != 0 { return false; }
                tree.active[index] = 1;
            }
        }
        for i in 0..n {
            if rig.nodes[i].parent == 0 {
                if len(&scenes) == 0 { tree.active[i] = 1; }
                push(&mut rig.order,i);
            }
        }
        let mut row: USize = 0;
        while row < len(&rig.order) {
            let parent: USize = rig.order[row];
            let children: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,tree.nodes[parent],"children"));
            for j in 0..len(&children) {
                let child: USize = ak_gl_index(doc,children[j]);
                tree.active[child] = tree.active[parent];
                push(&mut rig.order,child);
            }
            row = row+1;
        }
        return len(&rig.order) == n;
    }

    fn ak_gl_skins(file: &AkGlFile, tree: &mut AkGlTree, rig: &mut AkRig) -> Bool {
        let doc: &JsonDocument = &file.json;
        let skins: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"skins"));
        for i in 0..len(&skins) {
            let skin: USize = skins[i];
            let nodes: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,skin,"joints"));
            let count: USize = len(&nodes);
            if count == 0 || count > 65536 || len(&rig.bones)+count > 262144 { return false; }
            let matrices: AkGlAccess = ak_gl_field(file,skin,"inverseBindMatrices");
            if ak_gl_get(doc,skin,"inverseBindMatrices") != 0 &&
                (matrices.width != 16 || matrices.count < count || matrices.kind != 5126) { return false; }
            push(&mut tree.skins,AkGlSkin(len(&rig.bones),count));
            for j in 0..count {
                let node: USize = ak_gl_index(doc,nodes[j]);
                if node >= len(&rig.nodes) { return false; }
                let mut m: AkMat4 = ak_geo_mat_identity();
                if matrices.count != 0 {
                    for k in 0..16 {
                        m.values[k] = ak_gl_float(file,matrices,j,k);
                        if !is_finite(m.values[k]) { return false; }
                    }
                    if m.values[3] != 0.0 || m.values[7] != 0.0 || m.values[11] != 0.0 || m.values[15] != 1.0 { return false; }
                }
                push(&mut rig.bones,AkBone(node,m,ak_geo_empty_aabb()));
            }
        }
        return true;
    }

    fn ak_gl_key(file: &AkGlFile, values: AkGlAccess, i: USize, stride: USize, lane: USize) -> AkQuat {
        if values.width == 1 { return AkQuat(ak_gl_float(file,values,i*stride+lane,0),0.0,0.0,0.0); }
        let v: AkVec3 = ak_gl_vec(file,values,i);
        let mut w: F32 = 0.0;
        if values.width == 4 { w = ak_gl_float(file,values,i,3); }
        return AkQuat(v.x,v.y,v.z,w);
    }
    fn ak_gl_key_finite(q: AkQuat) -> Bool { return is_finite(q.x) && is_finite(q.y) && is_finite(q.z) && is_finite(q.w); }

    fn ak_gl_track(file: &AkGlFile, sampler: USize, track: &mut AkTrack, tree: &mut AkGlTree, stride: USize, lane: USize) -> Bool {
        let times: AkGlAccess = ak_gl_field(file,sampler,"input");
        let values: AkGlAccess = ak_gl_field(file,sampler,"output");
        let doc: &JsonDocument = &file.json;
        let interpolation: USize = ak_gl_get(doc,sampler,"interpolation");
        let mut mult: USize = 1;
        if ak_gl_eq(doc,interpolation,"STEP") { track.interpolation = 1; }
        else if ak_gl_eq(doc,interpolation,"CUBICSPLINE") { track.interpolation = 2; mult = 3; }
        else if interpolation != 0 && !ak_gl_eq(doc,interpolation,"LINEAR") { return false; }
        if times.width != 1 || times.kind != 5126 || values.count != times.count*mult*stride || times.count == 0 ||
            times.count > 2097152-tree.keys || (values.kind != 5126 && !values.normalized) { return false; }
        if track.path == 1 {
            if values.width != 4 { return false; }
        } else if track.path == 3 {
            if values.width != 1 || (values.kind != 5126 && values.kind > 5123) { return false; }
        } else if values.width != 3 || values.kind != 5126 { return false; }
        tree.keys = tree.keys+times.count;
        let mut previous: F32 = -1.0;
        resize(&mut track.keys,times.count);
        for i in 0..times.count {
            let t: F32 = ak_gl_float(file,times,i,0);
            if !is_finite(t) || t < 0.0 || t <= previous { return false; }
            previous = t;
            let mut k: AkKeyframe = zero<AkKeyframe>();
            k.time = t;
            k.value = ak_gl_key(file,values,i*mult+mult/2,stride,lane);
            if !ak_gl_key_finite(k.value) { return false; }
            if track.path == 1 { k.value = ak_geo_quat_normalize(k.value); }
            if mult == 3 {
                k.incoming = ak_gl_key(file,values,i*3,stride,lane);
                k.outgoing = ak_gl_key(file,values,i*3+2,stride,lane);
                if !ak_gl_key_finite(k.incoming) || !ak_gl_key_finite(k.outgoing) { return false; }
            }
            track.keys[i] = k;
        }
        return true;
    }

    fn ak_gl_clips(file: &AkGlFile, tree: &mut AkGlTree, rig: &mut AkRig) -> Bool {
        let doc: &JsonDocument = &file.json;
        let animations: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"animations"));
        let mut seen: Buffer<USize> = buffer<USize>(len(&rig.nodes)*4);
        if len(&animations) > 65535 { return false; }
        for i in 0..len(&animations) {
            let animation: USize = animations[i];
            let mut clip: AkClip = zero<AkClip>();
            clip.name = json_copy_text(doc,ak_gl_get(doc,animation,"name"));
            let channels: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,animation,"channels"));
            let samplers: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,animation,"samplers"));
            if len(&channels) == 0 { return false; }
            for j in 0..len(&channels) {
                let target: USize = ak_gl_get(doc,channels[j],"target");
                let path: USize = ak_gl_get(doc,target,"path");
                let index: USize = ak_gl_uint(doc,channels[j],"sampler",len(&samplers));
                let mut track: AkTrack = zero<AkTrack>();
                track.node = ak_gl_uint(doc,target,"node",len(&rig.nodes));
                if track.node >= len(&rig.nodes) || index >= len(&samplers) { return false; }
                if ak_gl_eq(doc,path,"rotation") { track.path = 1; }
                else if ak_gl_eq(doc,path,"scale") { track.path = 2; }
                else if ak_gl_eq(doc,path,"weights") { track.path = 3; }
                else if !ak_gl_eq(doc,path,"translation") { return false; }
                let node: AkRigNode = rig.nodes[track.node];
                let key: USize = track.node*4+cast<USize>(track.path);
                if seen[key] == i+1 { return false; }
                seen[key] = i+1;
                let mut stride: USize = 1;
                if track.path == 3 { stride = node.shapes; if stride == 0 { return false; } }
                else if node.fixed { return false; }
                for k in 0..stride {
                    let mut lane: AkTrack = zero<AkTrack>();
                    lane.node = track.node;
                    lane.path = track.path;
                    if lane.path == 3 { lane.node = node.morph+k; }
                    if !ak_gl_track(file,samplers[index],&mut lane,tree,stride,k) { return false; }
                    clip.duration = ak_geo_max_scalar(clip.duration,lane.keys[len(&lane.keys)-1].time);
                    push(&mut clip.tracks,move lane);
                }
            }
            push(&mut rig.clips,move clip);
        }
        return true;
    }
}
