module ak.material
import ak.import_text
import ak.mesh

native {
    record AkMtlEntry repr(C) { name: Buffer<U8>; value: AkMeshMaterial; }
    record AkMtlData repr(C) { entries: Buffer<AkMtlEntry>; offset: USize; valid: Bool; }

    fn ak_mtl_line(data_: &mut AkMtlData, line: Slice<U8>) -> Bool {
        let mut cursor: AkImportCursor = AkImportCursor(0,true);
        let token: AkImportSpan = ak_import_word(line,&mut cursor);
        let kind: Slice<U8> = slice(&line,token.at,token.count);
        if ak_text_equal(kind,utf8_bytes("newmtl")) {
            let name: AkImportSpan = ak_import_rest(line,&mut cursor);
            if name.count == 0 { return false; }
            push(&mut data_.entries,AkMtlEntry(ak_text_copy(slice(&line,name.at,name.count)),AkMeshMaterial(AkVec3(0.8,0.8,0.8))));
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
