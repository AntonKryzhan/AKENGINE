module ak.asset_path
import ak.text
import std.native_os

native {
    record AkAssetGuid repr(C) { high: U64; low: U64; }

    fn ak_asset_lower(value: U8) -> U8 {
        if value >= 65 && value <= 90 { return value + 32; }
        return value;
    }

    fn ak_asset_compare(left: Slice<U8>, right: Slice<U8>) -> I32 {
        let mut count: USize = len(left);
        if count > len(right) { count = len(right); }
        for i in 0..count {
            if left[i] < right[i] { return -1; }
            if left[i] > right[i] { return 1; }
        }
        if len(left) < len(right) { return -1; }
        if len(left) > len(right) { return 1; }
        return 0;
    }

    fn ak_asset_join(parent: Slice<U8>, child: Slice<U8>) -> Buffer<U8> {
        if len(child) == 0 { return ak_text_copy(parent); }
        if len(parent) == 0 || ak_text_equal(parent,utf8_bytes(".")) { return ak_text_copy(child); }
        let mut path: Buffer<U8> = ak_text_copy(parent);
        let last: U8 = path[len(&path) - 1];
        if last != 47 && !(os_path_separator(U8(92)) && len(&path) == 2 && last == 58) { push(&mut path,U8(47)); }
        ak_text_append(&mut path,child);
        return move path;
    }

    fn ak_asset_root(path: Slice<U8>) -> Buffer<U8> {
        let mut output: Buffer<U8> = buffer<U8>(0);
        let mut parents: Buffer<USize> = buffer<USize>(0);
        let mut at: USize = 0;
        let mut rooted: Bool = false;
        let mut fixed: USize = 0;
        if os_path_separator(U8(92)) && len(path) >= 2 && path[1] == 58 {
            ak_text_append(&mut output,slice(&path,0,2));
            at = 2;
        }
        if at < len(path) && os_path_separator(path[at]) {
            at = at + 1;
            push(&mut output,U8(47));
            rooted = true;
            if os_path_separator(U8(92)) && at == 1 && len(path) > 1 && os_path_separator(path[1]) {
                push(&mut output,U8(47));
                at = 2;
                fixed = 2;
            }
        }
        let prefix: USize = len(&output);
        while at < len(path) {
            let begin: USize = at;
            while at < len(path) && !os_path_separator(path[at]) { at = at + 1; }
            let part: Slice<U8> = slice(&path,begin,at - begin);
            if at < len(path) { at = at + 1; }
            if len(part) == 0 || ak_text_equal(part,utf8_bytes(".")) { continue; }
            if ak_text_equal(part,utf8_bytes("..")) {
                if len(&parents) != 0 {
                    let index: USize = len(&parents) - 1;
                    let end: USize = parents[index];
                    resize(&mut parents,index);
                    resize(&mut output,end);
                } else if !rooted { return buffer<U8>(0); }
                continue;
            }
            if fixed == 0 { push(&mut parents,len(&output)); }
            else { fixed = fixed - 1; }
            if len(&output) > prefix && output[len(&output) - 1] != 47 { push(&mut output,U8(47)); }
            ak_text_append(&mut output,part);
        }
        if len(&output) == 0 { push(&mut output,U8(46)); }
        return move output;
    }

    fn ak_asset_logical_path(path: Slice<U8>) -> Bool {
        if len(path) == 0 { return false; }
        let mut start: USize = 0;
        for i in 0..len(path) + 1 {
            if i != len(path) && path[i] != 47 {
                if path[i] == 0 || (os_path_separator(U8(92)) && (path[i] == 92 || path[i] == 58)) { return false; }
                continue;
            }
            let component: Slice<U8> = slice(&path,start,i - start);
            if len(component) == 0 || ak_text_equal(component,utf8_bytes(".")) ||
                ak_text_equal(component,utf8_bytes("..")) { return false; }
            start = i + 1;
        }
        return true;
    }

    fn ak_asset_guid(path: Slice<U8>) -> AkAssetGuid {
        let mut high: U64 = 14695981039346656037;
        let mut low: U64 = U64(1099511628211) ^ U64(0x9e3779b97f4a7c15);
        for i in 0..len(path) {
            let byte: U64 = cast<U64>(ak_asset_lower(path[i]));
            high = wrapping_mul(high ^ byte,U64(1099511628211));
            low = wrapping_mul(low ^ byte,U64(1099511628211));
        }
        return AkAssetGuid(high,low);
    }

    fn ak_asset_same_guid(a: AkAssetGuid, b: AkAssetGuid) -> Bool {
        return a.high == b.high && a.low == b.low;
    }

    fn ak_asset_hex(output: &mut Buffer<U8>, value: U64, width: USize) -> Unit {
        let mut at: USize = 16;
        let mut left: U64 = value;
        let mut digits: Array<U8,16> = zero<Array<U8,16>>();
        let hex: Slice<U8> = utf8_bytes("0123456789abcdef");
        while left > 0 || 16 - at < width || at == 16 {
            at = at - 1;
            digits[at] = hex[cast<USize>(left & U64(15))];
            left = left >> 4;
        }
        ak_text_append(output,slice(&digits,at,16 - at));
    }

    fn ak_asset_write_guid(output: &mut Buffer<U8>, guid: AkAssetGuid) -> Unit {
        ak_asset_hex(output,guid.high,16);
        ak_asset_hex(output,guid.low,16);
    }

    fn ak_asset_quote(output: &mut Buffer<U8>, input: Slice<U8>) -> Unit {
        push(output,U8(34));
        for i in 0..len(input) {
            let value: U8 = input[i];
            if value == 10 { ak_text_append(output,utf8_bytes("\\n")); }
            else if value == 13 { ak_text_append(output,utf8_bytes("\\r")); }
            else {
                if value == 34 || value == 92 { push(output,U8(92)); }
                push(output,value);
            }
        }
        push(output,U8(34));
    }

    fn ak_asset_yesno(value: Bool) -> Utf8 {
        if value { return "yes"; }
        return "no";
    }

    fn ak_asset_path_risk(path: Slice<U8>) -> Bool {
        if len(path) >= 240 { return true; }
        for i in 0..len(path) { if path[i] >= 128 { return true; } }
        return false;
    }

    fn ak_asset_hash(bytes: Slice<U8>, seed: U64) -> U64 {
        let mut hash: U64 = seed;
        for i in 0..len(bytes) { hash = wrapping_mul(hash ^ cast<U64>(bytes[i]),U64(1099511628211)); }
        return hash;
    }
}
