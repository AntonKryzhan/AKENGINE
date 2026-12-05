module ak.text

native {
    fn ak_text_append(output: &mut Buffer<U8>, input: Slice<U8>) -> Unit {
        for i in 0..len(input) { push(output, input[i]); }
    }

    fn ak_text_copy(input: Slice<U8>) -> Buffer<U8> {
        let mut copy: Buffer<U8> = buffer<U8>(len(input));
        for i in 0..len(input) { copy[i] = input[i]; }
        return move copy;
    }

    fn ak_text_equal(a: Slice<U8>, b: Slice<U8>) -> Bool {
        if len(a) != len(b) { return false; }
        for i in 0..len(a) { if a[i] != b[i] { return false; } }
        return true;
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
