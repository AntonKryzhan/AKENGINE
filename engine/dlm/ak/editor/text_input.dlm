module ak.editor.text_input
import ak.input
import std.native_binary

native {
    record AkCaret repr(C) { at: USize; anchor: USize; }

    fn ak_text_before(value: &Buffer<U8>, index: USize) -> USize {
        if index == 0 { return 0; }
        let mut i: USize = index-1;
        while i > 0 && (value[i] & 192) == 128 { i = i-1; }
        return i;
    }

    fn ak_text_after(value: &Buffer<U8>, index: USize) -> USize {
        if index == len(value) { return index; }
        let mut i: USize = index+1;
        while i < len(value) && (value[i] & 192) == 128 { i = i+1; }
        return i;
    }

    fn ak_text_word_class(c: U8) -> U8 {
        if c <= 32 { return 0; }
        if c >= 128 || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 95 { return 1; }
        return 2;
    }

    fn ak_text_step(value: &Buffer<U8>, index: USize, forward: Bool, word: Bool) -> USize {
        let mut i: USize = index;
        if !word {
            if forward { return ak_text_after(value,i); }
            return ak_text_before(value,i);
        }
        if forward {
            if i == len(value) { return i; }
            let group: U8 = ak_text_word_class(value[i]);
            while i < len(value) && ak_text_word_class(value[i]) == group { i = ak_text_after(value,i); }
            while i < len(value) && ak_text_word_class(value[i]) == 0 { i = ak_text_after(value,i); }
        } else {
            while i > 0 && ak_text_word_class(value[ak_text_before(value,i)]) == 0 { i = ak_text_before(value,i); }
            if i == 0 { return i; }
            let group: U8 = ak_text_word_class(value[ak_text_before(value,i)]);
            while i > 0 && ak_text_word_class(value[ak_text_before(value,i)]) == group { i = ak_text_before(value,i); }
        }
        return i;
    }

    fn ak_text_splice(value: &mut Buffer<U8>, cursor: &mut AkCaret, cp: U32) -> Unit {
        let mut first: USize = cursor.anchor;
        let mut last: USize = cursor.at;
        if first > last { first = cursor.at; last = cursor.anchor; }
        let mut n: USize = 0;
        if cp != 0 {
            n = 1;
            if cp >= 128 { n = 2; }
            if cp >= 2048 { n = 3; }
            if cp >= 65536 { n = 4; }
        }
        let tail: USize = len(value)-last;
        let next: USize = first+n;
        if next > last {
            resize(value,next+tail);
            let mut k: USize = tail;
            while k > 0 { k = k-1; value[next+k] = value[last+k]; }
        } else if next < last {
            for i in 0..tail { value[next+i] = value[last+i]; }
            resize(value,next+tail);
        }
        if n == 1 { value[first] = cast<U8>(cp); }
        if n > 1 {
            let mut code: U32 = cp;
            let mut i: USize = next;
            while i > first+1 {
                i = i-1;
                value[i] = cast<U8>(U32(128) | (code & 63));
                code = code >> 6;
            }
            let mut prefix: U32 = 192;
            if n == 3 { prefix = 224; }
            if n == 4 { prefix = 240; }
            value[first] = cast<U8>(prefix | code);
        }
        *cursor = AkCaret(next,next);
    }

    fn ak_text_key(value: &mut Buffer<U8>, cursor: &mut AkCaret, event: &Array<U64,4>, actions: AkInputActions) -> Bool {
        let key: U64 = event[1];
        if event[0] == 5 && !actions.ctrl && key >= 32 && key != 127 && key <= 0x10ffff &&
            (key < 0xd800 || key > 0xdfff) {
            ak_text_splice(value,cursor,cast<U32>(key));
            return true;
        }
        if event[0] != 10 { return false; }
        if actions.ctrl && key == ak_input_ascii("a") { *cursor = AkCaret(len(value),0); return true; }
        if key == 0x1ff08 || key == 0x1ffff {
            if cursor.at == cursor.anchor {
                cursor.at = ak_text_step(&*value,cursor.at,key == 0x1ffff,actions.ctrl);
            }
            ak_text_splice(value,cursor,0);
            return true;
        }
        if key == 0x1ff50 { cursor.at = 0; }
        else if key == 0x1ff57 { cursor.at = len(value); }
        else if key == 0x1ff51 || key == 0x1ff53 {
            let forward: Bool = key == 0x1ff53;
            if !actions.shift && cursor.at != cursor.anchor {
                if (cursor.at < cursor.anchor) == forward { cursor.at = cursor.anchor; }
            } else { cursor.at = ak_text_step(&*value,cursor.at,forward,actions.ctrl); }
        } else { return false; }
        if !actions.shift { cursor.anchor = cursor.at; }
        return true;
    }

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
