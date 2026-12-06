module ak.import_text
import ak.text

native {
    record AkImportSpan repr(C) { at: USize; count: USize; }
    record AkImportCursor repr(C) { at: USize; valid: Bool; }

    fn ak_import_space(byte: U8) -> Bool { return byte == 32 || (byte >= 9 && byte <= 13); }

    fn ak_import_line(input: Slice<U8>, line: &mut Buffer<U8>, offset: USize) -> USize {
        resize(line,0);
        let mut at: USize = offset;
        if at == 0 && len(input) >= 3 && input[0] == 239 && input[1] == 187 && input[2] == 191 { at = 3; }
        while at < len(input) {
            let start: USize = at;
            let mut end: USize = at;
            let mut comment: Bool = false;
            while at < len(input) && input[at] != 10 {
                if input[at] == 35 { comment = true; }
                if !comment { end = at + 1; }
                at = at + 1;
            }
            if at < len(input) { at = at + 1; }
            while end > start && ak_import_space(input[end - 1]) { end = end - 1; }
            let continuation: Bool = end > start && input[end - 1] == 92 && !comment && at < len(input);
            if continuation { end = end - 1; }
            ak_text_append(line,slice(&input,start,end - start));
            if !continuation { break; }
            push(line,U8(32));
        }
        return at;
    }

    fn ak_import_word(input: Slice<U8>, cursor: &mut AkImportCursor) -> AkImportSpan {
        while cursor.at < len(input) && ak_import_space(input[cursor.at]) { cursor.at = cursor.at + 1; }
        let start: USize = cursor.at;
        while cursor.at < len(input) && !ak_import_space(input[cursor.at]) { cursor.at = cursor.at + 1; }
        return AkImportSpan(start,cursor.at - start);
    }

    fn ak_import_rest(input: Slice<U8>, cursor: &mut AkImportCursor) -> AkImportSpan {
        while cursor.at < len(input) && ak_import_space(input[cursor.at]) { cursor.at = cursor.at + 1; }
        let start: USize = cursor.at;
        cursor.at = len(input);
        return AkImportSpan(start,len(input) - start);
    }

    fn ak_import_real(input: Slice<U8>, span: AkImportSpan, cursor: &mut AkImportCursor) -> F64 {
        let value: F64 = parse_decimal_f64(slice(&input,span.at,span.count));
        if !is_finite(value) { cursor.valid = false; return 0.0; }
        return value;
    }

    fn ak_import_float(input: Slice<U8>, cursor: &mut AkImportCursor) -> F32 {
        let span: AkImportSpan = ak_import_word(input,cursor);
        let value: F64 = ak_import_real(input,span,cursor);
        let maximum: F64 = cast<F64>(from_bits<F32>(U32(2139095039)));
        if abs(value) > maximum { cursor.valid = false; return 0.0; }
        return cast<F32>(value);
    }
}
