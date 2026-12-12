module ak.gltf_access
import ak.gltf_data

native {
    fn ak_gl_width(doc: &JsonDocument, id: USize) -> USize {
        if ak_gl_eq(doc,id,"SCALAR") { return 1; }
        if ak_gl_eq(doc,id,"VEC2") { return 2; }
        if ak_gl_eq(doc,id,"VEC3") { return 3; }
        if ak_gl_eq(doc,id,"VEC4") { return 4; }
        if ak_gl_eq(doc,id,"MAT4") { return 16; }
        return 0;
    }
    fn ak_gl_size(kind: USize) -> USize {
        if kind == 5120 || kind == 5121 { return 1; }
        if kind == 5122 || kind == 5123 { return 2; }
        if kind == 5125 || kind == 5126 { return 4; }
        return 0;
    }
    fn ak_gl_read(file: &AkGlFile, a: AkGlAccess, i: USize, c: USize) -> U32 {
        let bytes: &Buffer<U8> = &file.blobs[a.blob].bytes;
        let pos: USize = a.start+a.stride*i+c*a.size;
        if a.size == 1 { return cast<U32>(bytes[pos]); }
        if a.size == 2 { return ak_image_le16(slice(bytes,0,len(bytes)),pos); }
        return ak_image_le32(slice(bytes,0,len(bytes)),pos);
    }
    fn ak_gl_float(file: &AkGlFile, a: AkGlAccess, i: USize, c: USize) -> F32 {
        let raw: U32 = ak_gl_read(file,a,i,c);
        if a.kind == 5126 { return from_bits<F32>(raw); }
        let mut v: F32 = cast<F32>(raw);
        if a.kind == 5120 && raw >= 128 { v = v-256.0; }
        if a.kind == 5122 && raw >= 32768 { v = v-65536.0; }
        if !a.normalized { return v; }
        if a.kind == 5121 { return v/255.0; }
        if a.kind == 5123 { return v/65535.0; }
        if a.kind == 5120 { return ak_geo_max_scalar(-1.0,v/127.0); }
        return ak_geo_max_scalar(-1.0,v/32767.0);
    }
    fn ak_gl_vec(file: &AkGlFile, a: AkGlAccess, i: USize) -> AkVec3 {
        return AkVec3(ak_gl_float(file,a,i,0),ak_gl_float(file,a,i,1),ak_gl_float(file,a,i,2));
    }
    fn ak_gl_span(file: &AkGlFile, view: USize, offset: USize, a: &mut AkGlAccess, packed: Bool) -> Bool {
        if view >= len(&file.views) || offset > 268435456 { return false; }
        let v: AkGlView = file.views[view];
        let step: USize = a.width*a.size;
        if step == 0 || a.count == 0 || offset > v.length || offset%a.size != 0 ||
            (v.start+offset)%a.size != 0 || (packed && v.stride != 0) { return false; }
        a.start = v.start+offset;
        a.blob = v.blob;
        a.stride = step;
        if v.stride != 0 { a.stride = v.stride; }
        return a.stride >= step && (a.count-1)*a.stride+step <= v.length-offset;
    }
    fn ak_gl_sparse(file: &mut AkGlFile, a: &mut AkGlAccess, id: USize, base: Bool) -> Bool {
        let doc: &JsonDocument = &file.json;
        let step: USize = a.width*a.size;
        let bytes: USize = step*a.count;
        if bytes > 268435456-file.used { return false; }
        let mut result: AkGlBlob = AkGlBlob(buffer<U8>(bytes));
        if base {
            let src: &Buffer<U8> = &file.blobs[a.blob].bytes;
            for i in 0..a.count {
                for j in 0..step { result.bytes[i*step+j] = src[a.start+i*a.stride+j]; }
            }
        }
        if id != 0 {
            let n: USize = ak_gl_uint(doc,id,"count",0);
            let ix: USize = ak_gl_get(doc,id,"indices");
            let values: USize = ak_gl_get(doc,id,"values");
            let kind: USize = ak_gl_uint(doc,ix,"componentType",0);
            if n == 0 || n > a.count || (kind != 5121 && kind != 5123 && kind != 5125) { return false; }
            let mut ids: AkGlAccess = AkGlAccess(0,0,0,n,1,ak_gl_size(kind),kind,false);
            let mut items: AkGlAccess = *a;
            items.count = n;
            if !ak_gl_span(&*file,ak_gl_uint(doc,ix,"bufferView",4294967296),ak_gl_uint(doc,ix,"byteOffset",0),&mut ids,true) ||
                !ak_gl_span(&*file,ak_gl_uint(doc,values,"bufferView",4294967296),ak_gl_uint(doc,values,"byteOffset",0),&mut items,true) {
                return false;
            }
            let mut last: USize = 0;
            for i in 0..n {
                let key: USize = cast<USize>(ak_gl_read(&*file,ids,i,0));
                if key >= a.count || (i != 0 && key <= last) { return false; }
                last = key;
                for j in 0..step { result.bytes[key*step+j] = file.blobs[items.blob].bytes[items.start+i*step+j]; }
            }
        }
        a.start = 0;
        a.stride = step;
        a.blob = len(&file.blobs);
        file.used = file.used+bytes;
        push(&mut file.blobs,move result);
        return true;
    }
    fn ak_gl_accessors(file: &mut AkGlFile) -> Bool {
        let list: Buffer<USize> = ak_gl_array(&file.json,ak_gl_get(&file.json,file.json.root,"accessors"));
        for i in 0..len(&list) {
            let id: USize = list[i];
            let mut a: AkGlAccess = zero<AkGlAccess>();
            a.kind = ak_gl_uint(&file.json,id,"componentType",0);
            a.width = ak_gl_width(&file.json,ak_gl_get(&file.json,id,"type"));
            a.size = ak_gl_size(a.kind);
            a.count = ak_gl_uint(&file.json,id,"count",0);
            let flag: JsonNode = json_node(&file.json,ak_gl_get(&file.json,id,"normalized"));
            a.normalized = flag.kind == 2 && flag.offset != 0;
            if a.size == 0 || a.width == 0 || a.count == 0 || a.count > 16777216 ||
                (flag.kind != 0 && flag.kind != 2) || (a.normalized && a.size == 4) { return false; }
            let view: USize = ak_gl_get(&file.json,id,"bufferView");
            let offset: USize = ak_gl_uint(&file.json,id,"byteOffset",0);
            if view != 0 && !ak_gl_span(&*file,ak_gl_index(&file.json,view),offset,&mut a,false) { return false; }
            if view == 0 && offset != 0 { return false; }
            let sparse: USize = ak_gl_get(&file.json,id,"sparse");
            if (sparse != 0 || view == 0) && !ak_gl_sparse(file,&mut a,sparse,view != 0) { return false; }
            push(&mut file.access,a);
        }
        return true;
    }

    fn ak_gl_field(file: &AkGlFile, id: USize, name: Utf8) -> AkGlAccess {
        let i: USize = ak_gl_uint(&file.json,id,name,len(&file.access));
        if i >= len(&file.access) { return zero<AkGlAccess>(); }
        return file.access[i];
    }
}
