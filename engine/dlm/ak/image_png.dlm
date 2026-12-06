module ak.image_png
import ak.image
import ak.image_deflate
import ak.text

native {
    record AkPngHeader repr(C) { width: USize; height: USize; bits: USize; channels: USize; kind: U8; adam7: Bool; }
    record AkPngPass repr(C) { x: USize; y: USize; dx: USize; dy: USize; width: USize; height: USize; row: USize; }
    record AkPngColor repr(C) {
        palette: Array<U32,256>; count: USize; transparent: Array<U32,3>; keyed: Bool;
    }

    fn ak_png_word(bytes: Slice<U8>, at: USize) -> U32 {
        return (cast<U32>(bytes[at]) << 24) | (cast<U32>(bytes[at+1]) << 16) |
            (cast<U32>(bytes[at+2]) << 8) | cast<U32>(bytes[at+3]);
    }

    fn ak_png_short(bytes: Slice<U8>, at: USize) -> U32 {
        return (cast<U32>(bytes[at]) << 8) | cast<U32>(bytes[at+1]);
    }

    fn ak_png_crc_table() -> Array<U32,256> {
        let mut table: Array<U32,256> = zero<Array<U32,256>>();
        for i in 0..256 {
            let mut crc: U32 = cast<U32>(i);
            for j in 0..8 {
                let carry: U32 = crc & 1;
                crc = crc >> 1;
                if carry != 0 { crc = crc ^ U32(3988292384); }
            }
            table[i] = crc;
        }
        return table;
    }

    fn ak_png_crc(table: &Array<U32,256>, bytes: Slice<U8>, first: USize, end: USize) -> U32 {
        let mut crc: U32 = U32(4294967295);
        for at in first..end { crc = (crc >> 8) ^ table[cast<USize>((crc ^ cast<U32>(bytes[at])) & 255)]; }
        return ~crc;
    }

    fn ak_png_header(bytes: Slice<U8>) -> AkPngHeader {
        let width: USize = cast<USize>(ak_png_word(bytes,0));
        let height: USize = cast<USize>(ak_png_word(bytes,4));
        let bits: USize = cast<USize>(bytes[8]);
        let kind: U8 = bytes[9];
        if !ak_image_size(width,height) || bytes[10] != 0 || bytes[11] != 0 || bytes[12] > 1 {
            return zero<AkPngHeader>();
        }
        let mut channels: USize = 0;
        if kind == 0 || kind == 3 {
            if bits == 1 || bits == 2 || bits == 4 || bits == 8 || (kind == 0 && bits == 16) { channels = 1; }
        } else if bits == 8 || bits == 16 {
            if kind == 2 { channels = 3; }
            else if kind == 4 { channels = 2; }
            else if kind == 6 { channels = 4; }
        }
        return AkPngHeader(width,height,bits,channels,kind,bytes[12] == 1);
    }

    fn ak_png_palette(header: AkPngHeader, color: &mut AkPngColor, bytes: Slice<U8>) -> Bool {
        if color.count != 0 || len(bytes) == 0 || len(bytes)%3 != 0 || len(bytes) > 768 ||
            header.kind == 0 || header.kind == 4 { return false; }
        color.count = len(bytes)/3;
        if header.kind == 3 && color.count > (USize(1) << header.bits) { return false; }
        for i in 0..color.count {
            let j: USize = i*3;
            color.palette[i] = ak_image_rgba(cast<U32>(bytes[j]),cast<U32>(bytes[j+1]),cast<U32>(bytes[j+2]),255);
        }
        return true;
    }

    fn ak_png_transparency(header: AkPngHeader, color: &mut AkPngColor, bytes: Slice<U8>) -> Bool {
        if header.kind == 3 {
            if color.count == 0 || len(bytes) > color.count { return false; }
            for i in 0..len(bytes) { color.palette[i] = (color.palette[i] & U32(16777215)) | (cast<U32>(bytes[i]) << 24); }
            return true;
        }
        if (header.kind != 0 && header.kind != 2) || len(bytes) != header.channels*2 { return false; }
        let maximum: U32 = (U32(1) << cast<U32>(header.bits))-1;
        for i in 0..header.channels {
            let sample: U32 = ak_png_short(bytes,i*2);
            if sample > maximum { return false; }
            color.transparent[i] = sample;
        }
        color.keyed = true;
        return true;
    }

    fn ak_png_pass(header: AkPngHeader, i: USize) -> AkPngPass {
        let mut pass: AkPngPass = AkPngPass(0,0,1,1,0,0,0);
        if header.adam7 {
            let xs: Array<USize,7> = array<Array<USize,7>>(0,4,0,2,0,1,0);
            let ys: Array<USize,7> = array<Array<USize,7>>(0,0,4,0,2,0,1);
            let dx: Array<USize,7> = array<Array<USize,7>>(8,8,4,4,2,2,1);
            let dy: Array<USize,7> = array<Array<USize,7>>(8,8,8,4,4,2,2);
            pass = AkPngPass(xs[i],ys[i],dx[i],dy[i],0,0,0);
        }
        if pass.x >= header.width || pass.y >= header.height { return pass; }
        pass.width = (header.width-pass.x+pass.dx-1)/pass.dx;
        pass.height = (header.height-pass.y+pass.dy-1)/pass.dy;
        pass.row = (pass.width*header.channels*header.bits+7)/8;
        return pass;
    }

    fn ak_png_abs(value: I32) -> I32 {
        if value < 0 { return -value; }
        return value;
    }

    fn ak_png_paeth(left: U8, up: U8, corner: U8) -> U8 {
        let a: I32 = cast<I32>(left);
        let b: I32 = cast<I32>(up);
        let c: I32 = cast<I32>(corner);
        let da: I32 = ak_png_abs(b-c);
        let db: I32 = ak_png_abs(a-c);
        let dc: I32 = ak_png_abs(a+b-2*c);
        if da <= db && da <= dc { return left; }
        if db <= dc { return up; }
        return corner;
    }

    fn ak_png_unfilter(raw: &mut Buffer<U8>, at: USize, pass: AkPngPass, stride: USize, y: USize) -> Bool {
        let kind: U8 = raw[at-1];
        if kind == 0 { return true; }
        if kind > 4 { return false; }
        for x in 0..pass.row {
            let mut left: U8 = 0;
            let mut up: U8 = 0;
            let mut corner: U8 = 0;
            if x >= stride { left = raw[at+x-stride]; }
            if y != 0 {
                let above: USize = at-pass.row-1+x;
                up = raw[above];
                if x >= stride { corner = raw[above-stride]; }
            }
            let mut predict: U8 = left;
            if kind == 2 { predict = up; }
            else if kind == 3 { predict = cast<U8>((cast<U32>(left)+cast<U32>(up))/2); }
            else if kind == 4 { predict = ak_png_paeth(left,up,corner); }
            raw[at+x] = wrapping_add(raw[at+x],predict);
        }
        return true;
    }

    fn ak_png_sample(row: Slice<U8>, bits: USize, index: USize) -> U32 {
        if bits == 8 { return cast<U32>(row[index]); }
        if bits == 16 { return ak_png_short(row,index*2); }
        let bit: USize = index*bits;
        return (cast<U32>(row[bit/8]) >> cast<U32>(8-bits-bit%8)) & ((U32(1) << cast<U32>(bits))-1);
    }

    fn ak_png_pixel(row: Slice<U8>, x: USize, header: AkPngHeader, color: &AkPngColor) -> AkImagePixel {
        let at: USize = x*header.channels;
        let r: U32 = ak_png_sample(row,header.bits,at);
        if header.kind == 3 {
            if cast<USize>(r) >= color.count { return zero<AkImagePixel>(); }
            return AkImagePixel(color.palette[cast<USize>(r)],true);
        }
        let maximum: U32 = (U32(1) << cast<U32>(header.bits))-1;
        let mut g: U32 = r;
        let mut b: U32 = r;
        let mut a: U32 = maximum;
        if header.kind == 2 || header.kind == 6 {
            g = ak_png_sample(row,header.bits,at+1);
            b = ak_png_sample(row,header.bits,at+2);
        }
        if header.kind == 4 || header.kind == 6 { a = ak_png_sample(row,header.bits,at+header.channels-1); }
        else if color.keyed && r == color.transparent[0] &&
            (header.kind == 0 || (g == color.transparent[1] && b == color.transparent[2])) { a = 0; }
        let half: U32 = maximum/2;
        return AkImagePixel(ak_image_rgba((r*255+half)/maximum,(g*255+half)/maximum,
            (b*255+half)/maximum,(a*255+half)/maximum),true);
    }

    fn ak_png_decode(input: Slice<U8>, header: AkPngHeader, color: &AkPngColor) -> AkImage {
        let mut image: AkImage = zero<AkImage>();
        let mut passes: USize = 1;
        if header.adam7 { passes = 7; }
        let mut expected: USize = 0;
        for i in 0..passes {
            let pass: AkPngPass = ak_png_pass(header,i);
            expected = expected + (pass.row+1)*pass.height;
        }
        let mut raw: AkDeflateResult = ak_deflate_zlib(input,expected);
        if !raw.valid { return move image; }
        image.width = header.width;
        image.height = header.height;
        resize(&mut image.pixels,image.width*image.height);
        let stride: USize = (header.channels*header.bits+7)/8;
        let mut at: USize = 0;
        for i in 0..passes {
            let pass: AkPngPass = ak_png_pass(header,i);
            for y in 0..pass.height {
                if !ak_png_unfilter(&mut raw.bytes,at+1,pass,stride,y) { return move image; }
                let line: Slice<U8> = slice(&raw.bytes,at+1,pass.row);
                let out: USize = (pass.y+y*pass.dy)*image.width+pass.x;
                for x in 0..pass.width {
                    let pixel: AkImagePixel = ak_png_pixel(line,x,header,color);
                    if !pixel.valid { return move image; }
                    image.pixels[out+x*pass.dx] = pixel.rgba;
                }
                at = at+pass.row+1;
            }
        }
        image.valid = true;
        return move image;
    }

    fn ak_image_png(bytes: Slice<U8>) -> AkImage {
        if len(bytes) < 33 || ak_png_word(bytes,0) != U32(0x89504e47) || ak_png_word(bytes,4) != U32(0x0d0a1a0a) {
            return zero<AkImage>();
        }
        let crc: Array<U32,256> = ak_png_crc_table();
        let mut header: AkPngHeader = zero<AkPngHeader>();
        let mut color: AkPngColor = zero<AkPngColor>();
        let mut data_: Buffer<U8> = buffer<U8>(0);
        let mut started: Bool = false;
        let mut closed: Bool = false;
        let mut transparency: Bool = false;
        let mut at: USize = 8;
        while len(bytes)-at >= 12 {
            let count: USize = cast<USize>(ak_png_word(bytes,at));
            if count > 2147483647 || count > len(bytes)-at-12 { break; }
            let kind: U32 = ak_png_word(bytes,at+4);
            let start: USize = at+8;
            let end: USize = start+count;
            if ak_png_crc(&crc,bytes,at+4,end) != ak_png_word(bytes,end) { break; }
            let chunk: Slice<U8> = slice(&bytes,start,count);
            if at == 8 {
                if kind != U32(0x49484452) || count != 13 { break; }
                header = ak_png_header(chunk);
                if header.channels == 0 { break; }
            } else if kind == U32(0x49444154) {
                if closed || (header.kind == 3 && color.count == 0) { break; }
                started = true;
                ak_text_append(&mut data_,chunk);
            } else {
                if started { closed = true; }
                if kind == U32(0x49454e44) {
                    if count != 0 || !started || end+4 != len(bytes) { break; }
                    return ak_png_decode(slice(&data_,0,len(&data_)),header,&color);
                } else if kind == U32(0x504c5445) {
                    if started || transparency || !ak_png_palette(header,&mut color,chunk) { break; }
                } else if kind == U32(0x74524e53) {
                    if started || transparency || !ak_png_transparency(header,&mut color,chunk) { break; }
                    transparency = true;
                } else if (bytes[at+4] & U8(32)) == 0 { break; }
            }
            at = end+4;
        }
        return zero<AkImage>();
    }
}
