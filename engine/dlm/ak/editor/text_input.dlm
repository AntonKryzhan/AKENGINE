module ak.editor.text_input
import ak.typing

native {
    fn ak_text_fold(cp: U32) -> U32 {
        if (cp >= 65 && cp <= 90) || (cp >= 0x410 && cp <= 0x42f) { return cp+32; }
        if cp >= 0x400 && cp <= 0x40f { return cp+80; }
        return cp;
    }

    fn ak_text_contains(value: Slice<U8>, query: Slice<U8>) -> Bool {
        if len(query) == 0 { return true; }
        let mut start: USize = 0;
        while start < len(value) {
            let mut i: USize = start;
            let mut j: USize = 0;
            while i < len(value) && j < len(query) {
                let left: Utf8Step = utf8_next(value,i);
                let right: Utf8Step = utf8_next(query,j);
                if !left.valid || !right.valid || ak_text_fold(left.codepoint) != ak_text_fold(right.codepoint) { break; }
                i = left.next;
                j = right.next;
            }
            if j == len(query) { return true; }
            start = start+1;
            while start < len(value) && (value[start] & 192) == 128 { start = start+1; }
        }
        return false;
    }
}
