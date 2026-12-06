module ak.material
import ak.import_text
import ak.mesh

native {
    record AkMtlEntry repr(C) { name: Buffer<U8>; value: AkMeshMaterial; texture: Buffer<U8>; }
    record AkMtlData repr(C) { entries: Buffer<AkMtlEntry>; offset: USize; valid: Bool; }

    fn ak_mtl_optional_float(line: Slice<U8>, cursor: &mut AkImportCursor, default_: F32) -> F32 {
        let mut probe: AkImportCursor = AkImportCursor(cursor.at,true);
        let span: AkImportSpan = ak_import_word(line,&mut probe);
        if span.count == 0 { return default_; }
        let value: F64 = parse_decimal_f64(slice(&line,span.at,span.count));
        if !is_finite(value) { return default_; }
        return ak_import_float(line,cursor);
    }

    fn ak_mtl_diffuse_map(entry: &mut AkMtlEntry, line: Slice<U8>, cursor: &mut AkImportCursor) -> Bool {
        let mut map: AkTextureMap = ak_texture_map();
        while cursor.valid {
            let token: AkImportSpan = ak_import_word(line,cursor);
            if token.count == 0 { break; }
            if line[token.at] != 45 {
                cursor.at = token.at;
                let path: AkImportSpan = ak_import_rest(line,cursor);
                let mut start: USize = path.at;
                let mut count: USize = path.count;
                if line[start] == 34 {
                    if count < 3 || line[start+count-1] != 34 { return false; }
                    start = start+1;
                    count = count-2;
                }
                entry.texture = ak_text_copy(slice(&line,start,count));
                entry.value.texture = map;
                return true;
            }
            let option: Slice<U8> = slice(&line,token.at,token.count);
            let scale: Bool = ak_text_equal(option,utf8_bytes("-s"));
            if scale || ak_text_equal(option,utf8_bytes("-o")) {
                let u: F32 = ak_import_float(line,cursor);
                let mut default_: F32 = 0.0;
                if scale { default_ = 1.0; }
                let v: F32 = ak_mtl_optional_float(line,cursor,default_);
                ak_mtl_optional_float(line,cursor,default_);
                if scale { map.scale_u = u; map.scale_v = v; }
                else { map.offset_u = u; map.offset_v = v; }
            } else if ak_text_equal(option,utf8_bytes("-clamp")) {
                let word: AkImportSpan = ak_import_word(line,cursor);
                let value: Slice<U8> = slice(&line,word.at,word.count);
                map.clamp_ = ak_text_equal(value,utf8_bytes("on"));
                if !map.clamp_ && !ak_text_equal(value,utf8_bytes("off")) { return false; }
            } else { return false; }
        }
        return false;
    }

    fn ak_mtl_line(data_: &mut AkMtlData, line: Slice<U8>) -> Bool {
        let mut cursor: AkImportCursor = AkImportCursor(0,true);
        let token: AkImportSpan = ak_import_word(line,&mut cursor);
        let kind: Slice<U8> = slice(&line,token.at,token.count);
        if ak_text_equal(kind,utf8_bytes("newmtl")) {
            let name: AkImportSpan = ak_import_rest(line,&mut cursor);
            if name.count == 0 { return false; }
            let material: AkMeshMaterial = AkMeshMaterial(AkVec3(0.8,0.8,0.8),ak_texture_map());
            push(&mut data_.entries,AkMtlEntry(ak_text_copy(slice(&line,name.at,name.count)),material,buffer<U8>(0)));
        } else if ak_text_equal(kind,utf8_bytes("Kd")) {
            if len(&data_.entries) == 0 { return false; }
            let r: F32 = ak_import_float(line,&mut cursor);
            let gt: AkImportSpan = ak_import_word(line,&mut cursor);
            let mut g: F32 = r;
            let mut b: F32 = r;
            if gt.count != 0 {
                cursor.at = gt.at;
                g = ak_import_float(line,&mut cursor);
                b = ak_import_float(line,&mut cursor);
            }
            if !cursor.valid || r < 0.0 || g < 0.0 || b < 0.0 { return false; }
            data_.entries[len(&data_.entries) - 1].value.diffuse = AkVec3(r,g,b);
        } else if ak_text_equal(kind,utf8_bytes("map_Kd")) {
            let count: USize = len(&data_.entries);
            if count == 0 { return false; }
            return ak_mtl_diffuse_map(&mut data_.entries[count-1],line,&mut cursor);
        }
        return true;
    }

    fn ak_mtl_parse(input: Slice<U8>) -> AkMtlData {
        let mut data_: AkMtlData = zero<AkMtlData>();
        let mut line: Buffer<U8> = buffer<U8>(0);
        let mut at: USize = 0;
        while at < len(input) {
            data_.offset = at;
            at = ak_import_line(input,&mut line,at);
            if !ak_mtl_line(&mut data_,slice(&line,0,len(&line))) { return move data_; }
        }
        data_.valid = len(&data_.entries) != 0;
        return move data_;
    }
}
