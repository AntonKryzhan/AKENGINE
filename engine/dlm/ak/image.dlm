module ak.image
import ak.codecs

native {
    record AkImage repr(C) { width: USize; height: USize; pixels: Buffer<U32>; valid: Bool; }
    record AkImagePixel repr(C) { rgba: U32; valid: Bool; }
    record AkBmpChannel repr(C) { mask: U32; shift: U32; maximum: U32; }

    fn ak_image_composite(bytes: Slice<U8>) -> AkImage {
        let mut out: AkImage = zero<AkImage>();
        out.pixels = ak_codec_decode(bytes,1,&mut out.width,&mut out.height);
        out.valid = ak_image_size(out.width,out.height) && len(&out.pixels) == out.width*out.height;
        return move out;
    }

    fn ak_image_size(width: USize, height: USize) -> Bool {
        return width != 0 && height != 0 && width <= 16384 && height <= 16384 && width*height <= 16777216;
    }

    fn ak_image_rgba(r: U32, g: U32, b: U32, a: U32) -> U32 { return r | (g << 8) | (b << 16) | (a << 24); }

    fn ak_image_le16(bytes: Slice<U8>, at: USize) -> U32 {
        return cast<U32>(bytes[at]) | (cast<U32>(bytes[at+1]) << 8);
    }

    fn ak_image_le32(bytes: Slice<U8>, at: USize) -> U32 {
        return ak_image_le16(bytes,at) | (ak_image_le16(bytes,at+2) << 16);
    }

    fn ak_bmp_channel(mask: U32, depth: U32) -> AkBmpChannel {
        if mask == 0 || (depth < 32 && mask >> depth != 0) { return zero<AkBmpChannel>(); }
        let mut shift: U32 = 0;
        let mut maximum: U32 = mask;
        while (maximum & 1) == 0 { maximum = maximum >> 1; shift = shift+1; }
        if (maximum & wrapping_add(maximum,U32(1))) != 0 { return zero<AkBmpChannel>(); }
        return AkBmpChannel(mask,shift,maximum);
    }

    fn ak_bmp_sample(pixel: U32, channel: AkBmpChannel) -> U32 {
        let value: U64 = cast<U64>((pixel & channel.mask) >> channel.shift);
        let maximum: U64 = cast<U64>(channel.maximum);
        return cast<U32>((value*255+maximum/2)/maximum);
    }

    fn ak_image_bmp(bytes: Slice<U8>) -> AkImage {
        let mut image: AkImage = zero<AkImage>();
        if len(bytes) < 54 || bytes[0] != 66 || bytes[1] != 77 { return move image; }
        let data_: USize = cast<USize>(ak_image_le32(bytes,10));
        let info: USize = cast<USize>(ak_image_le32(bytes,14));
        let w: U32 = ak_image_le32(bytes,18);
        let h: U32 = ak_image_le32(bytes,22);
        let top_down: Bool = (h & U32(2147483648)) != 0;
        let depth: U32 = ak_image_le16(bytes,28);
        let encoding: U32 = ak_image_le32(bytes,30);
        let indexed: Bool = depth == 1 || depth == 4 || depth == 8;
        if info < 40 || info > len(bytes)-14 || data_ < 14+info || data_ > len(bytes) || w > 2147483647 ||
            h == 0 || ak_image_le16(bytes,26) != 1 || (encoding != 0 && encoding != 3 && encoding != 6) ||
            (!indexed && depth != 16 && depth != 24 && depth != 32) ||
            (encoding != 0 && depth != 16 && depth != 32) { return move image; }
        let width: USize = cast<USize>(w);
        let mut height: USize = cast<USize>(h);
        if top_down { height = cast<USize>((~h)+1); }
        if !ak_image_size(width,height) { return move image; }
        let bits: USize = cast<USize>(depth);
        let stride: USize = ((width*bits+31)/32)*4;
        if height > (len(bytes)-data_)/stride { return move image; }

        let mut masks: Array<U32,4> = array<Array<U32,4>>(0x7c00,0x03e0,0x001f,0);
        if encoding != 0 {
            let mut size: USize = 12;
            if encoding == 6 || info >= 56 { size = 16; }
            if data_ < 54+size || (info != 40 && info < 40+size) { return move image; }
            for i in 0..size/4 { masks[i] = ak_image_le32(bytes,54+i*4); }
            if encoding == 6 && masks[3] == 0 { return move image; }
        }
        let mut channels: Array<AkBmpChannel,4> = zero<Array<AkBmpChannel,4>>();
        let packed: Bool = encoding != 0 || depth == 16;
        if packed {
            let mut seen: U32 = 0;
            for i in 0..4 {
                if i == 3 && masks[i] == 0 { break; }
                let channel: AkBmpChannel = ak_bmp_channel(masks[i],depth);
                if channel.maximum == 0 || (seen & channel.mask) != 0 { return move image; }
                channels[i] = channel;
                seen = seen | channel.mask;
            }
        }
        let mut palette: Array<U32,256> = zero<Array<U32,256>>();
        let mut colors: USize = 0;
        if indexed {
            let maximum: USize = USize(1) << bits;
            colors = cast<USize>(ak_image_le32(bytes,46));
            if colors == 0 { colors = maximum; }
            let first: USize = 14+info;
            if colors > maximum || colors > (data_-first)/4 { return move image; }
            for i in 0..colors {
                let at: USize = first+i*4;
                palette[i] = ak_image_rgba(cast<U32>(bytes[at+2]),cast<U32>(bytes[at+1]),cast<U32>(bytes[at]),255);
            }
        }
        image.width = width;
        image.height = height;
        resize(&mut image.pixels,width*height);
        for y in 0..height {
            let mut row: USize = y;
            if !top_down { row = height-y-1; }
            for x in 0..width {
                let bit: USize = x*bits;
                let at: USize = data_+row*stride+bit/8;
                let out: USize = y*width+x;
                if indexed {
                    let index: USize = (cast<USize>(bytes[at]) >> (8-bits-bit%8)) & ((USize(1) << bits)-1);
                    if index >= colors { return move image; }
                    image.pixels[out] = palette[index];
                } else if packed {
                    let mut pixel: U32 = ak_image_le16(bytes,at);
                    if depth == 32 { pixel = ak_image_le32(bytes,at); }
                    let mut alpha: U32 = 255;
                    if channels[3].maximum != 0 { alpha = ak_bmp_sample(pixel,channels[3]); }
                    image.pixels[out] = ak_image_rgba(ak_bmp_sample(pixel,channels[0]),ak_bmp_sample(pixel,channels[1]),
                        ak_bmp_sample(pixel,channels[2]),alpha);
                } else {
                    image.pixels[out] = ak_image_rgba(cast<U32>(bytes[at+2]),cast<U32>(bytes[at+1]),cast<U32>(bytes[at]),255);
                }
            }
        }
        image.valid = true;
        return move image;
    }

    fn ak_image_tga_pixel(bytes: Slice<U8>, at: USize, depth: USize, gray: Bool, alpha: Bool) -> U32 {
        if gray {
            let value: U32 = cast<U32>(bytes[at]);
            let mut opacity: U32 = 255;
            if depth == 16 { opacity = cast<U32>(bytes[at+1]); }
            return ak_image_rgba(value,value,value,opacity);
        }
        if depth == 15 || depth == 16 {
            let word: U32 = ak_image_le16(bytes,at);
            let mut opacity: U32 = 255;
            if alpha && depth == 16 && (word & 32768) == 0 { opacity = 0; }
            return ak_image_rgba((((word >> 10)&31)*255+15)/31,(((word >> 5)&31)*255+15)/31,
                ((word&31)*255+15)/31,opacity);
        }
        let mut opacity: U32 = 255;
        if alpha && depth == 32 { opacity = cast<U32>(bytes[at+3]); }
        return ak_image_rgba(cast<U32>(bytes[at+2]),cast<U32>(bytes[at+1]),cast<U32>(bytes[at]),opacity);
    }

    fn ak_image_tga_put(image: &mut AkImage, index: USize, flags: U8, rgba: U32) -> Unit {
        let mut x: USize = index%image.width;
        let mut y: USize = index/image.width;
        if (flags & U8(16)) != 0 { x = image.width-x-1; }
        if (flags & U8(32)) == 0 { y = image.height-y-1; }
        image.pixels[y*image.width+x] = rgba;
    }

    fn ak_image_tga(bytes: Slice<U8>) -> AkImage {
        let mut image: AkImage = zero<AkImage>();
        if len(bytes) < 18 || bytes[1] > 1 { return move image; }
        let kind: U8 = bytes[2];
        let indexed: Bool = kind == 1 || kind == 9;
        let gray: Bool = kind == 3 || kind == 11;
        let rle: Bool = kind == 9 || kind == 10 || kind == 11;
        let width: USize = cast<USize>(ak_image_le16(bytes,12));
        let height: USize = cast<USize>(ak_image_le16(bytes,14));
        let depth: USize = cast<USize>(bytes[16]);
        let flags: U8 = bytes[17];
        let alpha: Bool = (flags & U8(15)) != 0;
        let mut at: USize = 18+cast<USize>(bytes[0]);
        if (!indexed && !gray && kind != 2 && kind != 10) || !ak_image_size(width,height) ||
            (flags & U8(192)) != 0 || at > len(bytes) ||
            (indexed && bytes[1] != 1) || ((indexed || gray) && depth != 8 && depth != 16) ||
            (!indexed && !gray && depth != 15 && depth != 16 && depth != 24 && depth != 32) { return move image; }
        let base: USize = cast<USize>(ak_image_le16(bytes,3));
        let colors: USize = cast<USize>(ak_image_le16(bytes,5));
        let mut palette: Buffer<U32> = buffer<U32>(0);
        if bytes[1] == 1 {
            let bits: USize = cast<USize>(bytes[7]);
            if bits != 15 && bits != 16 && bits != 24 && bits != 32 { return move image; }
            let size: USize = (bits+7)/8;
            if colors == 0 || colors > 65536-base || colors > (len(bytes)-at)/size { return move image; }
            if indexed {
                resize(&mut palette,colors);
                for i in 0..colors { palette[i] = ak_image_tga_pixel(bytes,at+i*size,bits,false,alpha); }
            }
            at = at+colors*size;
        }
        image.width = width;
        image.height = height;
        let total: USize = width*height;
        let stride: USize = (depth+7)/8;
        resize(&mut image.pixels,total);
        let mut written: USize = 0;
        while written < total {
            let mut count: USize = 1;
            let mut repeat: Bool = false;
            if rle {
                if at == len(bytes) { return move image; }
                let packet: U8 = bytes[at];
                at = at+1;
                count = cast<USize>(packet & U8(127))+1;
                repeat = (packet & U8(128)) != 0;
            }
            if count > total-written { return move image; }
            let mut rgba: U32 = 0;
            for i in 0..count {
                if !repeat || i == 0 {
                    if stride > len(bytes)-at { return move image; }
                    if indexed {
                        let mut index: USize = cast<USize>(bytes[at]);
                        if depth == 16 { index = cast<USize>(ak_image_le16(bytes,at)); }
                        if index < base || index-base >= colors { return move image; }
                        rgba = palette[index-base];
                    } else { rgba = ak_image_tga_pixel(bytes,at,depth,gray,alpha); }
                    at = at+stride;
                }
                ak_image_tga_put(&mut image,written+i,flags,rgba);
            }
            written = written+count;
        }
        image.valid = true;
        return move image;
    }
}
