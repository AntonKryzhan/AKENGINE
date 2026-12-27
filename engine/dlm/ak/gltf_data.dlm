module ak.gltf_data
import ak.asset_source
import ak.image_png
import ak.mesh
import std.json

native {
    record AkGlBlob repr(C) { bytes: Buffer<U8>; }
    record AkGlView repr(C) { blob: USize; start: USize; length: USize; stride: USize; }
    record AkGlAccess repr(C) {
        blob: USize; start: USize; stride: USize; count: USize; width: USize; size: USize; kind: USize; normalized: Bool;
    }
    record AkGlFile repr(C) {
        json: JsonDocument; blobs: Buffer<AkGlBlob>; views: Buffer<AkGlView>; access: Buffer<AkGlAccess>;
        names: Buffer<AkGlBlob>; used: USize;
    }

    fn ak_gl_path(path: Slice<U8>) -> Bool {
        return ak_asset_has_extension(path,utf8_bytes(".treegen")) || ak_asset_has_extension(path,utf8_bytes(".fbx")) || ak_asset_has_extension(path,utf8_bytes(".gltf")) || ak_asset_has_extension(path,utf8_bytes(".glb"));
    }
    fn ak_gl_get(doc: &JsonDocument, id: USize, name: Utf8) -> USize { return json_member(doc,id,utf8_bytes(name)); }
    fn ak_gl_eq(doc: &JsonDocument, id: USize, name: Utf8) -> Bool {
        return json_node(doc,id).kind == 4 && ak_text_equal(json_text(doc,id),utf8_bytes(name));
    }
    fn ak_gl_index(doc: &JsonDocument, id: USize) -> USize {
        let value: JsonInteger = json_integer(doc,id);
        if !value.valid || value.negative || value.magnitude > 4294967295 { return 4294967296; }
        return cast<USize>(value.magnitude);
    }
    fn ak_gl_uint(doc: &JsonDocument, id: USize, key: Utf8, fallback: USize) -> USize {
        let child: USize = ak_gl_get(doc,id,key);
        if child == 0 { return fallback; }
        return ak_gl_index(doc,child);
    }
    fn ak_gl_number(doc: &JsonDocument, id: USize, fallback: F32) -> F32 {
        if id == 0 { return fallback; }
        let value: JsonFloat = json_float(doc,id);
        if !value.valid || abs(value.value) > 3.4028234e38 { return from_bits<F32>(U32(2143289344)); }
        return cast<F32>(value.value);
    }
    fn ak_gl_array(doc: &JsonDocument, id: USize) -> Buffer<USize> {
        let node: JsonNode = json_node(doc,id);
        if node.kind != 5 { return buffer<USize>(0); }
        let mut result: Buffer<USize> = buffer<USize>(node.count);
        let mut at: USize = node.first;
        for i in 0..node.count { result[i] = at; at = json_node(doc,at).next; }
        return move result;
    }
    fn ak_gl_vector(doc: &JsonDocument, id: USize, width: USize, out: &mut Array<F32,16>) -> Bool {
        let node: JsonNode = json_node(doc,id);
        if node.kind != 5 || node.count != width || width > 16 { return false; }
        let mut at: USize = node.first;
        for i in 0..width {
            let v: F32 = ak_gl_number(doc,at,0.0);
            if !is_finite(v) { return false; }
            (*out)[i] = v;
            at = json_node(doc,at).next;
        }
        return true;
    }

    fn ak_gl_base64(input: Slice<U8>, limit: USize) -> Buffer<U8> {
        let mut start: USize = 0;
        while start < len(input) && input[start] != 44 { start = start+1; }
        if start < 7 || start >= len(input) || !ak_text_equal(slice(&input,start-7,7),utf8_bytes(";base64")) {
            return buffer<U8>(0);
        }
        start = start+1;
        if (len(input)-start)%4 != 0 || (len(input)-start)/4*3 > limit+2 { return buffer<U8>(0); }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        let mut accumulator: U32 = 0;
        let mut pending: U32 = 0;
        let mut pad: USize = 0;
        for i in start..len(input) {
            let c: U32 = cast<U32>(input[i]);
            if c == 61 { pad = pad+1; continue; }
            if pad != 0 { return buffer<U8>(0); }
            let mut v: U32 = 0;
            if c >= 65 && c <= 90 { v = c-65; }
            else if c >= 97 && c <= 122 { v = c-71; }
            else if c >= 48 && c <= 57 { v = c+4; }
            else if c == 43 { v = 62; }
            else if c == 47 { v = 63; }
            else { return buffer<U8>(0); }
            accumulator = (accumulator << 6) | v;
            pending = pending+6;
            if pending >= 8 {
                pending = pending-8;
                push(&mut bytes,cast<U8>((accumulator >> pending) & U32(255)));
                accumulator = accumulator & ((U32(1) << pending)-1);
            }
        }
        if pad > 2 || cast<USize>(pending) != pad*2 || accumulator != 0 || len(&bytes) > limit { return buffer<U8>(0); }
        return move bytes;
    }

    fn ak_gl_hex(c: U8) -> U32 {
        if c >= 48 && c <= 57 { return cast<U32>(c)-48; }
        if c >= 65 && c <= 70 { return cast<U32>(c)-55; }
        if c >= 97 && c <= 102 { return cast<U32>(c)-87; }
        return 16;
    }

    fn ak_gl_uri_path(owner: Slice<U8>, uri: Slice<U8>) -> Buffer<U8> {
        let mut path: Buffer<U8> = buffer<U8>(0);
        let mut i: USize = 0;
        while i < len(uri) {
            let mut c: U8 = uri[i];
            if c == 37 {
                if len(uri)-i < 3 { return buffer<U8>(0); }
                let a: U32 = ak_gl_hex(uri[i+1]);
                let b: U32 = ak_gl_hex(uri[i+2]);
                if a >= 16 || b >= 16 { return buffer<U8>(0); }
                c = cast<U8>(a*16+b);
                i = i+2;
            }
            if c == 0 || c == 58 || c == 92 { return buffer<U8>(0); }
            push(&mut path,c);
            i = i+1;
        }
        return ak_asset_reference(owner,slice(&path,0,len(&path)));
    }

    fn ak_gl_uri(source: &mut AkAssetSource, owner: Slice<U8>, uri: Slice<U8>, limit: USize,
        names: &mut Buffer<AkGlBlob>) -> Buffer<U8> {
        if len(uri) >= 5 && ak_text_equal(slice(&uri,0,5),utf8_bytes("data:")) { return ak_gl_base64(uri,limit); }
        let logical: Buffer<U8> = ak_gl_uri_path(owner,uri);
        if len(&logical) == 0 { return buffer<U8>(0); }
        let data_: OsRead = ak_asset_source_read(source,slice(&logical,0,len(&logical)),limit);
        if data_.status != 0 { return buffer<U8>(0); }
        push(names,AkGlBlob(move logical));
        return move data_.bytes;
    }

    fn ak_gl_chunk(file: &mut AkGlFile, input: Slice<U8>, bin: &mut AkGlBlob) -> Bool {
        let mut start: USize = 0;
        let mut size: USize = len(input);
        if size >= 4 && ak_image_le32(input,0) == U32(0x46546c67) {
            if size < 20 || ak_image_le32(input,4) != 2 || cast<USize>(ak_image_le32(input,8)) != size { return false; }
            let mut at: USize = 12;
            while at < len(input) {
                if len(input)-at < 8 { return false; }
                let n: USize = cast<USize>(ak_image_le32(input,at));
                let kind: U32 = ak_image_le32(input,at+4);
                at = at+8;
                if n%4 != 0 || n > len(input)-at { return false; }
                if at == 20 {
                    if kind != 0x4e4f534a || n == 0 { return false; }
                    start = at;
                    size = n;
                } else if kind == 0x004e4942 {
                    if at != start+size+8 || n > 268435456 { return false; }
                    bin.bytes = ak_text_copy(slice(&input,at,n));
                } else if kind == 0x4e4f534a { return false; }
                at = at+n;
            }
        }
        if size == 0 || size > 16777216 { return false; }
        let mut nodes: USize = size/2+1;
        if nodes > 262144 { nodes = 262144; }
        file.json = json_parse(slice(&input,start,size),JsonLimits(size,nodes,96));
        let doc: &JsonDocument = &file.json;
        let asset: USize = ak_gl_get(doc,doc.root,"asset");
        return doc.error.code == 0 && ak_gl_eq(doc,ak_gl_get(doc,asset,"version"),"2.0") &&
            json_node(doc,ak_gl_get(doc,doc.root,"extensionsRequired")).count == 0;
    }

    fn ak_gl_take(blob: &mut AkGlBlob) -> Buffer<U8> { return move blob.bytes; }

    fn ak_gl_bytes(file: &mut AkGlFile, source: &mut AkAssetSource, owner: Slice<U8>, input: Slice<U8>) -> Bool {
        let mut bin: AkGlBlob = zero<AkGlBlob>();
        if !ak_gl_chunk(file,input,&mut bin) { return false; }
        let doc: &JsonDocument = &file.json;
        let buffers: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"buffers"));
        for i in 0..len(&buffers) {
            let length: USize = ak_gl_uint(doc,buffers[i],"byteLength",0);
            if length == 0 || length > 268435456-file.used { return false; }
            let uri: USize = ak_gl_get(doc,buffers[i],"uri");
            let mut item: AkGlBlob = zero<AkGlBlob>();
            if uri == 0 {
                if i != 0 || len(&bin.bytes) < length || len(&bin.bytes) > length+3 { return false; }
                item.bytes = ak_gl_take(&mut bin);
            } else {
                item.bytes = ak_gl_uri(source,owner,json_text(doc,uri),268435456-file.used,&mut file.names);
            }
            if len(&item.bytes) < length { return false; }
            resize(&mut item.bytes,length);
            file.used = file.used+length;
            push(&mut file.blobs,move item);
        }
        let views: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"bufferViews"));
        for i in 0..len(&views) {
            let at: USize = views[i];
            let blob: USize = ak_gl_uint(doc,at,"buffer",len(&buffers));
            if blob >= len(&buffers) { return false; }
            let n: USize = len(&file.blobs[blob].bytes);
            let start: USize = ak_gl_uint(doc,at,"byteOffset",0);
            let length: USize = ak_gl_uint(doc,at,"byteLength",0);
            let stride: USize = ak_gl_uint(doc,at,"byteStride",0);
            if start > n || length == 0 || length > n-start || stride%4 != 0 || stride > 252 { return false; }
            push(&mut file.views,AkGlView(blob,start,length,stride));
        }
        return true;
    }
}
