module ak.gltf_morph
import ak.gltf_rig

native {
    record AkGlShape repr(C) { positions: AkGlAccess; normals: AkGlAccess; }

    fn ak_gl_morph_layout(file: &AkGlFile, tree: &AkGlTree, rig: &mut AkRig) -> Bool {
        let doc: &JsonDocument = &file.json;
        let meshes: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"meshes"));
        for i in 0..len(&tree.nodes) {
            let node: USize = tree.nodes[i];
            if ak_gl_get(doc,node,"mesh") == 0 { continue; }
            let index: USize = ak_gl_uint(doc,node,"mesh",len(&meshes));
            if index >= len(&meshes) { return false; }
            let mesh: USize = meshes[index];
            let parts: JsonNode = json_node(doc,ak_gl_get(doc,mesh,"primitives"));
            if parts.kind != 5 || parts.count == 0 { return false; }
            let targets: JsonNode = json_node(doc,ak_gl_get(doc,parts.first,"targets"));
            let count: USize = targets.count;
            if count > 256 || count > 65536-len(&rig.morph.targets) { return false; }
            let mut list: USize = ak_gl_get(doc,node,"weights");
            if list == 0 { list = ak_gl_get(doc,mesh,"weights"); }
            let initial: Buffer<USize> = ak_gl_array(doc,list);
            if list != 0 && len(&initial) != count { return false; }
            rig.nodes[i].morph = len(&rig.morph.targets);
            rig.nodes[i].shapes = count;
            for k in 0..count {
                let mut weight: F32 = 0.0;
                if list != 0 { weight = ak_gl_number(doc,initial[k],0.0); }
                if !is_finite(weight) { return false; }
                push(&mut rig.morph.targets,AkMorphTarget(weight,zero<AkVec3>()));
            }
        }
        return true;
    }

    fn ak_gl_delta_valid(a: AkGlAccess, n: USize) -> Bool {
        return a.width == 3 && a.kind == 5126 && a.count == n;
    }

    fn ak_gl_morph_data(file: &AkGlFile, id: USize, node: AkRigNode, base: USize, n: USize, data_: &mut AkMorphData) -> Bool {
        let doc: &JsonDocument = &file.json;
        let targets: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,id,"targets"));
        if len(&targets) != node.shapes { return false; }
        if node.shapes == 0 { return true; }
        if n > 16777216/node.shapes { return false; }
        let mut arrays: Buffer<AkGlShape> = buffer<AkGlShape>(node.shapes);
        for k in 0..node.shapes {
            let at: USize = targets[k];
            let p: AkGlAccess = ak_gl_field(file,at,"POSITION");
            let normal: AkGlAccess = ak_gl_field(file,at,"NORMAL");
            if ak_gl_get(doc,at,"POSITION") != 0 && !ak_gl_delta_valid(p,n) { return false; }
            if ak_gl_get(doc,at,"NORMAL") != 0 && !ak_gl_delta_valid(normal,n) { return false; }
            if p.count == 0 && normal.count == 0 { return false; }
            arrays[k] = AkGlShape(p,normal);
        }
        resize(&mut data_.vertices,base+n);
        for i in 0..n {
            let start: USize = len(&data_.deltas);
            for k in 0..node.shapes {
                let a: AkGlShape = arrays[k];
                let mut p: AkVec3 = zero<AkVec3>();
                let mut normal: AkVec3 = zero<AkVec3>();
                if a.positions.count != 0 { p = ak_gl_vec(file,a.positions,i); }
                if a.normals.count != 0 { normal = ak_gl_vec(file,a.normals,i); }
                if !ak_geo_vec_finite(p) || !ak_geo_vec_finite(normal) { return false; }
                if p.x == 0.0 && p.y == 0.0 && p.z == 0.0 && normal.x == 0.0 && normal.y == 0.0 && normal.z == 0.0 { continue; }
                if len(&data_.deltas) >= 8388608 { return false; }
                let index: USize = node.morph+k;
                let extent: AkVec3 = data_.targets[index].extent;
                data_.targets[index].extent = AkVec3(ak_geo_max_scalar(extent.x,abs(p.x)),
                    ak_geo_max_scalar(extent.y,abs(p.y)),ak_geo_max_scalar(extent.z,abs(p.z)));
                push(&mut data_.deltas,AkMorphDelta(cast<U32>(index),p,normal));
            }
            data_.vertices[base+i] = AkMorphVertex(start,len(&data_.deltas)-start);
        }
        return true;
    }
}
