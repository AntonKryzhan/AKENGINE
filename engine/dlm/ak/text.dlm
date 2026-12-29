module ak.text

native {
    record AkTextNumber repr(C) { value: U64; valid: Bool; }

    fn ak_text_append(output: &mut Buffer<U8>, input: Slice<U8>) -> Unit {
        for i in 0..len(input) { push(output, input[i]); }
    }

    fn ak_text_copy(input: Slice<U8>) -> Buffer<U8> {
        let mut copy: Buffer<U8> = buffer<U8>(len(input));
        let blocks: USize = len(input)/64;
        for b in 0..blocks {
            let v: Simd<U8,64> = simd_load(&input,b*64);
            simd_store(&mut copy,b*64,v);
        }
        for i in (blocks*64)..len(input) { copy[i] = input[i]; }
        return move copy;
    }

    fn ak_text_equal(a: Slice<U8>, b: Slice<U8>) -> Bool {
        if len(a) != len(b) { return false; }
        for i in 0..len(a) { if a[i] != b[i] { return false; } }
        return true;
    }

    fn ak_text_number(text: Slice<U8>, base: U64) -> AkTextNumber {
        if base != 10 && base != 16 { return AkTextNumber(0,false); }
        let mut at: USize = 0;
        if base == 16 && len(text) > 2 && text[0] == 48 && (text[1] == 120 || text[1] == 88) { at = 2; }
        if at == len(text) { return AkTextNumber(0,false); }
        let mut value: U64 = 0;
        while at < len(text) {
            let code: U8 = text[at];
            let mut digit: U64 = 255;
            if code >= 48 && code <= 57 { digit = cast<U64>(code - 48); }
            else if code >= 97 && code <= 102 { digit = cast<U64>(code - 87); }
            else if code >= 65 && code <= 70 { digit = cast<U64>(code - 55); }
            if digit >= base || value > (U64(18446744073709551615) - digit) / base { return AkTextNumber(0,false); }
            value = value * base + digit;
            at = at + 1;
        }
        return AkTextNumber(value,true);
    }

    fn ak_text_unsigned(output: &mut Buffer<U8>, value: U64) -> Unit {
        let mut digits: Array<U8,20> = zero<Array<U8,20>>();
        let mut at: USize = 19;
        let mut left: U64 = value;
        digits[at] = cast<U8>(left % 10) + 48;
        left = left / 10;
        while left != 0 {
            at = at - 1;
            digits[at] = cast<U8>(left % 10) + 48;
            left = left / 10;
        }
        ak_text_append(output, slice(&digits, at, 20 - at));
    }

    fn ak_text_signed(output: &mut Buffer<U8>, value: I64) -> Unit {
        if value < 0 {
            push(output, U8(45));
            ak_text_unsigned(output, cast<U64>(-(value + 1)) + 1);
        } else {
            ak_text_unsigned(output, cast<U64>(value));
        }
    }

    fn ak_text_quoted(output: &mut Buffer<U8>, input: Slice<U8>) -> Unit {
        push(output, U8(34));
        for i in 0..len(input) {
            if input[i] == 34 || input[i] == 92 { push(output, U8(92)); }
            push(output, input[i]);
        }
        push(output, U8(34));
    }
}
