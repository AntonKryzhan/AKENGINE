module ak.material
import ak.import_text
import ak.mesh
import ak.asset_path

native {
    record AkMtlEntry repr(C) {
        name: Buffer<U8>; value: AkMeshMaterial; texture: Buffer<U8>; has_roughness: Bool; has_dissolve: Bool;
        normal: Buffer<U8>; orm: Buffer<U8>; has_metallic: Bool;
    }
    record AkMtlData repr(C) { entries: Buffer<AkMtlEntry>; offset: USize; valid: Bool; }

    fn ak_mtl_optional_float(line: Slice<U8>, cursor: &mut AkImportCursor, default_: F32) -> F32 {
        let mut probe: AkImportCursor = AkImportCursor(cursor.at,true);
        let span: AkImportSpan = ak_import_word(line,&mut probe);
        if span.count == 0 { return default_; }
        let value: F64 = parse_decimal_f64(slice(&line,span.at,span.count));
        if !is_finite(value) { return default_; }
        return ak_import_float(line,cursor);
    }

    fn ak_mtl_keyword(kind: Slice<U8>, name: Utf8) -> Bool {
        let text: Slice<U8> = utf8_bytes(name);
        if len(kind) != len(text) { return false; }
        for i in 0..len(kind) { if ak_asset_lower(kind[i]) != text[i] { return false; } }
        return true;
    }

    fn ak_mtl_map_kind(kind: Slice<U8>) -> U32 {
        if ak_mtl_keyword(kind,"map_kd") { return 1; }
        if ak_mtl_keyword(kind,"norm") || ak_mtl_keyword(kind,"map_kn") || ak_mtl_keyword(kind,"map_normal") ||
            ak_mtl_keyword(kind,"map_norm") || ak_mtl_keyword(kind,"map_bump") || ak_mtl_keyword(kind,"bump") { return 2; }
        if ak_mtl_keyword(kind,"map_orm") || ak_mtl_keyword(kind,"orm") { return 3; }
        return 0;
    }

    fn ak_mtl_diffuse_map(entry: &mut AkMtlEntry, line: Slice<U8>, cursor: &mut AkImportCursor) -> Bool {
        return ak_mtl_map(entry,line,cursor,1);
    }

    fn ak_mtl_map(entry: &mut AkMtlEntry, line: Slice<U8>, cursor: &mut AkImportCursor, slot: U32) -> Bool {
        let mut strength: F32 = 1.0;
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
                if slot == 1 {
                    entry.texture = ak_text_copy(slice(&line,start,count));
                    entry.value.texture = map;
                } else {
                    let mut mask: U32 = 1;
                    if slot == 2 {
                        entry.normal = ak_text_copy(slice(&line,start,count));
                        entry.value.maps.normal_scale = strength;
                    } else {
                        mask = 6;
                        entry.orm = ak_text_copy(slice(&line,start,count));
                        if !entry.has_roughness { entry.value.surface.roughness = 1.0; }
                        if !entry.has_metallic { entry.value.surface.metallic = 1.0; }
                    }
                    entry.value.maps.clamp_mask = entry.value.maps.clamp_mask & (U32(7) ^ mask);
                    if map.clamp_ { entry.value.maps.clamp_mask = entry.value.maps.clamp_mask | mask; }
                }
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
            } else if slot == 2 && ak_text_equal(option,utf8_bytes("-bm")) {
                strength = ak_import_float(line,cursor);
            } else if ak_text_equal(option,utf8_bytes("-clamp")) {
                let word: AkImportSpan = ak_import_word(line,cursor);
                let value: Slice<U8> = slice(&line,word.at,word.count);
                map.clamp_ = ak_text_equal(value,utf8_bytes("on"));
                if !map.clamp_ && !ak_text_equal(value,utf8_bytes("off")) { return false; }
            } else { return false; }
        }
        return false;
    }

    fn ak_mtl_color(line: Slice<U8>, cursor: &mut AkImportCursor) -> AkVec3 {
        let r: F32 = ak_import_float(line,cursor);
        let green: AkImportSpan = ak_import_word(line,cursor);
        let mut g: F32 = r;
        let mut b: F32 = r;
        if green.count != 0 {
            cursor.at = green.at;
            g = ak_import_float(line,cursor);
            b = ak_import_float(line,cursor);
        }
        if r < 0.0 || g < 0.0 || b < 0.0 { cursor.valid = false; }
        return AkVec3(r,g,b);
    }

    fn ak_mtl_opacity(entry: &mut AkMtlEntry, line: Slice<U8>, cursor: &mut AkImportCursor, dissolve: Bool) -> Bool {
        let word: AkImportSpan = ak_import_word(line,cursor);
        let halo: Bool = dissolve && ak_text_equal(slice(&line,word.at,word.count),utf8_bytes("-halo"));
        if !halo { cursor.at = word.at; }
        let raw: F32 = ak_import_float(line,cursor);
        if !cursor.valid { return false; }
        let value: F32 = ak_math_saturate(raw);
        if dissolve {
            entry.value.surface.opacity = value;
            entry.value.surface.halo = halo;
            entry.has_dissolve = true;
        } else if !entry.has_dissolve {
            entry.value.surface.opacity = 1.0-value;
        }
        return true;
    }

    fn ak_mtl_line(data_: &mut AkMtlData, line: Slice<U8>) -> Bool {
        let mut cursor: AkImportCursor = AkImportCursor(0,true);
        let token: AkImportSpan = ak_import_word(line,&mut cursor);
        let kind: Slice<U8> = slice(&line,token.at,token.count);
        if ak_text_equal(kind,utf8_bytes("newmtl")) {
            let name: AkImportSpan = ak_import_rest(line,&mut cursor);
            if name.count == 0 { return false; }
            let material: AkMeshMaterial = ak_mesh_material(AkVec3(0.8,0.8,0.8));
            push(&mut data_.entries,AkMtlEntry(ak_text_copy(slice(&line,name.at,name.count)),material,buffer<U8>(0),false,false,
                buffer<U8>(0),buffer<U8>(0),false));
        } else if ak_text_equal(kind,utf8_bytes("Kd")) || ak_text_equal(kind,utf8_bytes("Ke")) {
            let count: USize = len(&data_.entries);
            if count == 0 { return false; }
            let value: AkVec3 = ak_mtl_color(line,&mut cursor);
            if !cursor.valid { return false; }
            if kind[1] == 100 { data_.entries[count-1].value.diffuse = value; }
            else { data_.entries[count-1].value.surface.emission = value; }
        } else if ak_text_equal(kind,utf8_bytes("Pr")) || ak_text_equal(kind,utf8_bytes("Pm")) ||
            ak_text_equal(kind,utf8_bytes("Ns")) {
            let count: USize = len(&data_.entries);
            if count == 0 { return false; }
            let value: F32 = ak_import_float(line,&mut cursor);
            if !cursor.valid || value < 0.0 { return false; }
            let entry: &mut AkMtlEntry = &mut data_.entries[count-1];
            if kind[1] == 114 {
                entry.value.surface.roughness = ak_math_saturate(value);
                entry.has_roughness = true;
            } else if kind[1] == 109 { entry.value.surface.metallic = ak_math_saturate(value); entry.has_metallic = true; }
            else if !entry.has_roughness { entry.value.surface.roughness = sqrt(2.0/(value+2.0)); }
        } else if ak_text_equal(kind,utf8_bytes("d")) || ak_text_equal(kind,utf8_bytes("Tr")) {
            let count: USize = len(&data_.entries);
            if count == 0 { return false; }
            return ak_mtl_opacity(&mut data_.entries[count-1],line,&mut cursor,kind[0] == 100);
        } else if ak_mtl_map_kind(kind) != 0 {
            let count: USize = len(&data_.entries);
            if count == 0 { return false; }
            return ak_mtl_map(&mut data_.entries[count-1],line,&mut cursor,ak_mtl_map_kind(kind));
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
