module ak.image_deflate

native {
    record AkDeflateBits repr(C) { at: USize; end: USize; pending: U64; count: U64; valid: Bool; }
    record AkDeflateCodes repr(C) { counts: Array<USize,16>; symbols: Array<USize,288>; fast: Array<U16,256>; valid: Bool; }
    record AkDeflateTrees repr(C) { literal: AkDeflateCodes; distance: AkDeflateCodes; valid: Bool; }
    record AkDeflateResult repr(C) { bytes: Buffer<U8>; valid: Bool; }

    fn ak_deflate_bits(input: Slice<U8>, bits: &mut AkDeflateBits, n: U64) -> U64 {
        if !bits.valid { return 0; }
        while bits.count < n {
            if bits.at == bits.end { bits.valid = false; return 0; }
            bits.pending = bits.pending | (cast<U64>(input[bits.at]) << bits.count);
            bits.at = bits.at + 1;
            bits.count = bits.count + 8;
        }
        let value: U64 = bits.pending & ((U64(1) << n) - 1);
        bits.pending = bits.pending >> n;
        bits.count = bits.count - n;
        return value;
    }

    fn ak_deflate_codes(lengths: Slice<U8>, allow_single: Bool) -> AkDeflateCodes {
        let mut result: AkDeflateCodes = zero<AkDeflateCodes>();
        for i in 0..len(lengths) {
            let count: USize = cast<USize>(lengths[i]);
            if count > 15 { return result; }
            if count != 0 { result.counts[count] = result.counts[count] + 1; }
        }
        let mut available: USize = 1;
        let mut offsets: Array<USize,16> = zero<Array<USize,16>>();
        for size in 1..16 {
            available = available*2;
            if result.counts[size] > available { return result; }
            available = available - result.counts[size];
            offsets[size] = offsets[size-1] + result.counts[size-1];
        }
        let used: USize = offsets[15]+result.counts[15];
        if available != 0 && (!allow_single || used > 1 || (used == 1 && result.counts[1] == 0)) { return result; }
        for i in 0..len(lengths) {
            let size: USize = cast<USize>(lengths[i]);
            if size == 0 { continue; }
            result.symbols[offsets[size]] = i;
            offsets[size] = offsets[size]+1;
        }
        // Prefixes are canonical in symbol order, but the bit reader
        // consumes the low end of each byte first.
        let mut first: USize = 0;
        let mut symbol: USize = 0;
        for width in 1..9 {
            for j in 0..result.counts[width] {
                let mut key: USize = 0;
                for bit in 0..width { key = (key << 1) | (((first+j) >> bit) & 1); }
                let value: U16 = cast<U16>(result.symbols[symbol]*16+width);
                symbol = symbol+1;
                while key < 256 {
                    result.fast[key] = value;
                    key = key+(USize(1) << width);
                }
            }
            first = (first+result.counts[width]) << 1;
        }
        result.valid = true;
        return result;
    }

    fn ak_deflate_symbol(input: Slice<U8>, bits: &mut AkDeflateBits, table: &AkDeflateCodes) -> USize {
        // Peek without advancing. Stored blocks and the final checksum
        // still see the exact input cursor, even at byte boundaries.
        if bits.valid && bits.at < bits.end {
            let look: U64 = bits.pending | (cast<U64>(input[bits.at]) << bits.count);
            let hit: U16 = table.fast[cast<USize>(look & 255)];
            if hit != 0 {
                let width: U64 = cast<U64>(hit & 15);
                if bits.count < width {
                    bits.pending = look;
                    bits.at = bits.at+1;
                    bits.count = bits.count+8;
                }
                bits.pending = bits.pending >> width;
                bits.count = bits.count-width;
                return cast<USize>(hit >> 4);
            }
        }
        let mut code: USize = 0;
        let mut first: USize = 0;
        let mut index: USize = 0;
        for size in 1..16 {
            code = code | cast<USize>(ak_deflate_bits(input,bits,1));
            if !bits.valid { return 0; }
            let count: USize = table.counts[size];
            if code >= first && code - first < count { return table.symbols[index+code-first]; }
            index = index + count;
            first = (first+count) << 1;
            code = code << 1;
        }
        bits.valid = false;
        return 0;
    }

    fn ak_deflate_fixed() -> AkDeflateTrees {
        let mut literals: Array<U8,288> = zero<Array<U8,288>>();
        let mut distances: Array<U8,32> = zero<Array<U8,32>>();
        for i in 0..144 { literals[i] = 8; }
        for i in 144..256 { literals[i] = 9; }
        for i in 256..280 { literals[i] = 7; }
        for i in 280..288 { literals[i] = 8; }
        for i in 0..32 { distances[i] = 5; }
        return AkDeflateTrees(ak_deflate_codes(slice(&literals,0,288),false),ak_deflate_codes(slice(&distances,0,32),false),true);
    }

    fn ak_deflate_dynamic(input: Slice<U8>, bits: &mut AkDeflateBits) -> AkDeflateTrees {
        let literals: USize = cast<USize>(ak_deflate_bits(input,bits,5))+257;
        let distances: USize = cast<USize>(ak_deflate_bits(input,bits,5))+1;
        let alphabet_length: USize = cast<USize>(ak_deflate_bits(input,bits,4))+4;
        if !bits.valid || literals > 286 { return zero<AkDeflateTrees>(); }
        let order: Array<USize,19> = array<Array<USize,19>>(16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15);
        let mut alphabet: Array<U8,19> = zero<Array<U8,19>>();
        for i in 0..alphabet_length { alphabet[order[i]] = cast<U8>(ak_deflate_bits(input,bits,3)); }
        let table: AkDeflateCodes = ak_deflate_codes(slice(&alphabet,0,19),false);
        if !bits.valid || !table.valid { return zero<AkDeflateTrees>(); }

        let total: USize = literals+distances;
        let mut lengths: Array<U8,320> = zero<Array<U8,320>>();
        let mut at: USize = 0;
        while at < total {
            let symbol: USize = ak_deflate_symbol(input,bits,&table);
            if !bits.valid { return zero<AkDeflateTrees>(); }
            if symbol <= 15 {
                lengths[at] = cast<U8>(symbol);
                at = at+1;
                continue;
            }
            let mut repeat: USize = 0;
            let mut size: U8 = 0;
            if symbol == 16 {
                if at == 0 { return zero<AkDeflateTrees>(); }
                size = lengths[at-1];
                repeat = cast<USize>(ak_deflate_bits(input,bits,2))+3;
            } else if symbol == 17 { repeat = cast<USize>(ak_deflate_bits(input,bits,3))+3; }
            else { repeat = cast<USize>(ak_deflate_bits(input,bits,7))+11; }
            if !bits.valid || repeat > total-at { return zero<AkDeflateTrees>(); }
            for i in at..at+repeat { lengths[i] = size; }
            at = at+repeat;
        }
        if lengths[256] == 0 { return zero<AkDeflateTrees>(); }
        let literal: AkDeflateCodes = ak_deflate_codes(slice(&lengths,0,literals),true);
        let distance: AkDeflateCodes = ak_deflate_codes(slice(&lengths,literals,distances),true);
        return AkDeflateTrees(literal,distance,literal.valid && distance.valid);
    }

    fn ak_deflate_block(input: Slice<U8>, bits: &mut AkDeflateBits, trees: &AkDeflateTrees,
        output: &mut Buffer<U8>, start: USize, window: USize) -> USize {
        let length_base: Array<USize,29> = array<Array<USize,29>>(3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,
            43,51,59,67,83,99,115,131,163,195,227,258);
        let length_bits: Array<U64,29> = array<Array<U64,29>>(0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0);
        let distance_base: Array<USize,30> = array<Array<USize,30>>(1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,
            257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577);
        let mut at: USize = start;
        while bits.valid {
            let code: USize = ak_deflate_symbol(input,bits,&trees.literal);
            if !bits.valid { break; }
            if code == 256 { return at; }
            if code < 256 {
                if at == len(output) { break; }
                output[at] = cast<U8>(code);
                at = at+1;
                continue;
            }
            if code > 285 { break; }
            let index: USize = code-257;
            let amount: USize = length_base[index]+cast<USize>(ak_deflate_bits(input,bits,length_bits[index]));
            let symbol: USize = ak_deflate_symbol(input,bits,&trees.distance);
            if !bits.valid || symbol >= 30 { break; }
            let mut extra: U64 = 0;
            if symbol >= 4 { extra = cast<U64>(symbol/2-1); }
            let distance: USize = distance_base[symbol]+cast<USize>(ak_deflate_bits(input,bits,extra));
            if !bits.valid || distance > at || distance > window || amount > len(output)-at { break; }
            for i in 0..amount { output[at+i] = output[at+i-distance]; }
            at = at+amount;
        }
        bits.valid = false;
        return at;
    }

    fn ak_deflate_adler(bytes: Slice<U8>) -> U32 {
        let mut a: U32 = 1;
        let mut b: U32 = 0;
        let mut at: USize = 0;
        while at < len(bytes) {
            let mut count: USize = len(bytes)-at;
            if count > 5552 { count = 5552; }
            for i in at..at+count {
                a = a+cast<U32>(bytes[i]);
                b = b+a;
            }
            a = a%65521;
            b = b%65521;
            at = at+count;
        }
        return (b << 16) | a;
    }

    fn ak_deflate_zlib(input: Slice<U8>, expected: USize) -> AkDeflateResult {
        let mut result: AkDeflateResult = zero<AkDeflateResult>();
        if len(input) < 6 { return move result; }
        let method: U32 = cast<U32>(input[0]);
        let flags: U32 = cast<U32>(input[1]);
        if (method & 15) != 8 || method >> 4 > 7 || ((method << 8) | flags)%31 != 0 ||
            (flags & 32) != 0 { return move result; }
        let window: USize = USize(1) << cast<USize>((method >> 4)+8);
        let end: USize = len(input)-4;
        let mut bits: AkDeflateBits = AkDeflateBits(2,end,0,0,true);
        resize(&mut result.bytes,expected);
        let mut used: USize = 0;
        let mut last: Bool = false;
        let fixed: AkDeflateTrees = ak_deflate_fixed();
        while bits.valid && !last {
            last = ak_deflate_bits(input,&mut bits,1) != 0;
            let kind: U64 = ak_deflate_bits(input,&mut bits,2);
            if !bits.valid { break; }
            if kind == 0 {
                let align: U64 = bits.count%8;
                ak_deflate_bits(input,&mut bits,align);
                let count: USize = cast<USize>(ak_deflate_bits(input,&mut bits,16));
                let complement: USize = cast<USize>(ak_deflate_bits(input,&mut bits,16));
                if !bits.valid || (count ^ complement) != 65535 || count > expected-used || count > end-bits.at {
                    bits.valid = false;
                    break;
                }
                for i in 0..count { result.bytes[used+i] = cast<U8>(ak_deflate_bits(input,&mut bits,8)); }
                used = used+count;
            } else if kind == 1 {
                used = ak_deflate_block(input,&mut bits,&fixed,&mut result.bytes,used,window);
            } else if kind == 2 {
                let trees: AkDeflateTrees = ak_deflate_dynamic(input,&mut bits);
                if !trees.valid { bits.valid = false; break; }
                used = ak_deflate_block(input,&mut bits,&trees,&mut result.bytes,used,window);
            } else { bits.valid = false; }
        }
        let checksum: U32 = (cast<U32>(input[end]) << 24) | (cast<U32>(input[end+1]) << 16) |
            (cast<U32>(input[end+2]) << 8) | cast<U32>(input[end+3]);
        result.valid = bits.valid && last && used == expected && bits.at == end &&
            ak_deflate_adler(slice(&result.bytes,0,used)) == checksum;
        return move result;
    }
}
