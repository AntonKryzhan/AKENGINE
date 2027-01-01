module ak.editor.land_height
import ak.world
import ak.terrain
import ak.asset_source
import ak.image_png
import std.native_os

native {
    record AkHeightRange repr(C) { low: F32; high: F32; embedded: Bool; }

    fn ak_height_status(code: I32) -> Utf8 {
        if code == 0 { return "Heightmap ready"; }
        if code == -1 { return "Invalid terrain grid or elevation"; }
        if code == -2 { return "Set black below white within +/-32768 m"; }
        if code == -3 { return "Cannot read heightmap"; }
        if code == -4 { return "Invalid or unsupported heightmap"; }
        if code == -5 { return "Save heightmaps as PNG"; }
        return "Cannot save heightmap";
    }

    fn ak_height_grid(t: &AkTerrain) -> Bool {
        return ak_terrain_valid(t.cells,t.span) && len(&t.heights) == (t.cells+1)*(t.cells+1);
    }

    fn ak_height_limits(r: AkHeightRange) -> Bool {
        return r.low >= -32768.0 && r.high <= 32768.0 && (r.low < r.high || (r.embedded && r.low == r.high));
    }

    fn ak_height_word(bytes: &mut Buffer<U8>, v: U32) -> Unit {
        push(bytes,cast<U8>(v >> 24)); push(bytes,cast<U8>((v >> 16)&255));
        push(bytes,cast<U8>((v >> 8)&255)); push(bytes,cast<U8>(v&255));
    }

    fn ak_height_chunk(bytes: &mut Buffer<U8>, table: &Array<U32,256>, name: U32, data_: Slice<U8>) -> Unit {
        ak_height_word(bytes,cast<U32>(len(data_)));
        let start: USize = len(bytes);
        ak_height_word(bytes,name);
        ak_text_append(bytes,data_);
        let crc: U32 = ak_png_crc(table,slice(bytes,0,len(bytes)),start,len(bytes));
        ak_height_word(bytes,crc);
    }

    // Split complete scanlines and partial rows at the stored DEFLATE limit.
    fn ak_height_deflate(data_: Slice<U8>) -> Buffer<U8> {
        let mut out: Buffer<U8> = buffer<U8>(0);
        push(&mut out,120); push(&mut out,1);
        let mut at: USize = 0;
        while at < len(data_) {
            let mut n: USize = len(data_)-at;
            if n > 65535 { n = 65535; push(&mut out,0); }
            else { push(&mut out,1); }
            push(&mut out,cast<U8>(n%256)); push(&mut out,cast<U8>(n/256));
            push(&mut out,cast<U8>(255-n%256)); push(&mut out,cast<U8>(255-n/256));
            ak_text_append(&mut out,slice(&data_,at,n));
            at = at+n;
        }
        ak_height_word(&mut out,ak_deflate_adler(data_));
        return move out;
    }

    fn ak_height_export(t: &AkTerrain, path: Slice<U8>, low: F32, high: F32, automatic: Bool) -> I32 {
        if !ak_height_grid(t) { return -1; }
        if !ak_asset_has_extension(path,utf8_bytes(".png")) { return -5; }
        let mut limits: AkHeightRange = AkHeightRange(low,high,false);
        if automatic { limits = AkHeightRange(t.heights[0],t.heights[0],true); }
        for i in 0..len(&t.heights) {
            let y: F32 = t.heights[i];
            if !(y >= -32768.0 && y <= 32768.0) { return -1; }
            if automatic && y < limits.low { limits.low = y; }
            if automatic && y > limits.high { limits.high = y; }
        }
        if !ak_height_limits(limits) { return -2; }
        let base: F64 = cast<F64>(limits.low);
        let span: F64 = cast<F64>(limits.high)-base;
        let side: USize = t.cells+1;
        let mut rows: Buffer<U8> = buffer<U8>(side*(1+2*side));
        for z in 0..side {
            let start: USize = z*(1+2*side);
            rows[start] = 0;
            for x in 0..side {
                let delta: F64 = cast<F64>(t.heights[z*side+x])-base;
                let mut sample: U32 = 0;
                if delta > 0.0 {
                    if delta >= span { sample = 65535; }
                    else { sample = cast<U32>(floor(delta*65535.0/span+0.5)); }
                }
                rows[start+1+2*x] = cast<U8>(sample >> 8);
                rows[start+2+2*x] = cast<U8>(sample&255);
            }
        }
        let packed: Buffer<U8> = ak_height_deflate(slice(&rows,0,len(&rows)));
        let table: Array<U32,256> = ak_png_crc_table();
        let mut out: Buffer<U8> = buffer<U8>(0);
        ak_height_word(&mut out,U32(0x89504e47)); ak_height_word(&mut out,U32(0x0d0a1a0a));
        let mut chunk: Buffer<U8> = buffer<U8>(0);
        ak_height_word(&mut chunk,cast<U32>(side)); ak_height_word(&mut chunk,cast<U32>(side));
        push(&mut chunk,16); ak_height_word(&mut chunk,0);
        ak_height_chunk(&mut out,&table,U32(0x49484452),slice(&chunk,0,len(&chunk)));
        // Private ancillary akHT v1. Heights are local metres, IEEE-754 big endian.
        resize(&mut chunk,0);
        ak_height_word(&mut chunk,1);
        ak_height_word(&mut chunk,bits(limits.low)); ak_height_word(&mut chunk,bits(limits.high));
        ak_height_chunk(&mut out,&table,U32(0x616b4854),slice(&chunk,0,len(&chunk)));
        ak_height_chunk(&mut out,&table,U32(0x49444154),slice(&packed,0,len(&packed)));
        ak_height_chunk(&mut out,&table,U32(0x49454e44),utf8_bytes(""));
        if os_file_write_atomic(path,slice(&out,0,len(&out))) != 0 { return -6; }
        return 0;
    }

    // The ordinary texture path rounds 16-bit samples to RGBA8. Preserve
    // the source precision here, including interlaced and filtered PNGs.
    fn ak_height_rows(input: Slice<U8>, header: AkPngHeader) -> AkImage {
        let mut image: AkImage = zero<AkImage>();
        let mut passes: USize = 1;
        if header.adam7 { passes = 7; }
        let mut expected: USize = 0;
        for i in 0..passes {
            let pass: AkPngPass = ak_png_pass(header,i);
            expected = expected+(pass.row+1)*pass.height;
        }
        let mut raw: AkDeflateResult = ak_deflate_zlib(input,expected);
        if !raw.valid { return move image; }
        image.width = header.width; image.height = header.height;
        resize(&mut image.pixels,image.width*image.height);
        let stride: USize = header.channels*2;
        let mut at: USize = 0;
        for i in 0..passes {
            let pass: AkPngPass = ak_png_pass(header,i);
            for y in 0..pass.height {
                if !ak_png_unfilter(&mut raw.bytes,at+1,pass,stride,y) { return move image; }
                let line: Slice<U8> = slice(&raw.bytes,at+1,pass.row);
                let out: USize = (pass.y+y*pass.dy)*image.width+pass.x;
                for x in 0..pass.width {
                    let src: USize = x*stride;
                    let mut v: U32 = ak_png_short(line,src);
                    if header.channels >= 3 {
                        v = (v*54+ak_png_short(line,src+2)*183+ak_png_short(line,src+4)*19+128)/256;
                    }
                    image.pixels[out+x*pass.dx] = v;
                }
                at = at+pass.row+1;
            }
        }
        image.valid = true;
        return move image;
    }

    fn ak_height_png16(bytes: Slice<U8>, limits: &mut AkHeightRange, automatic: Bool) -> AkImage {
        if len(bytes) < 33 || ak_png_word(bytes,0) != U32(0x89504e47) || ak_png_word(bytes,4) != U32(0x0d0a1a0a) {
            return zero<AkImage>();
        }
        let crc: Array<U32,256> = ak_png_crc_table();
        let mut header: AkPngHeader = zero<AkPngHeader>();
        let mut color: AkPngColor = zero<AkPngColor>();
        let mut payload: Buffer<U8> = buffer<U8>(0);
        let mut started: Bool = false;
        let mut closed: Bool = false;
        let mut at: USize = 8;
        while len(bytes)-at >= 12 {
            let n: USize = cast<USize>(ak_png_word(bytes,at));
            if n > len(bytes)-at-12 { break; }
            let kind: U32 = ak_png_word(bytes,at+4);
            let end: USize = at+8+n;
            if ak_png_crc(&crc,bytes,at+4,end) != ak_png_word(bytes,end) { break; }
            let chunk: Slice<U8> = slice(&bytes,at+8,n);
            if at == 8 {
                if kind != U32(0x49484452) || n != 13 { break; }
                header = ak_png_header(chunk);
                if header.channels == 0 || header.bits != 16 { break; }
            } else if kind == U32(0x49444154) {
                if closed { break; }
                started = true;
                ak_text_append(&mut payload,chunk);
            } else {
                if started { closed = true; }
                if kind == U32(0x49454e44) {
                    if n != 0 || !started || end+4 != len(bytes) { break; }
                    return ak_height_rows(slice(&payload,0,len(&payload)),header);
                } else if kind == U32(0x504c5445) {
                    if started || color.keyed || !ak_png_palette(header,&mut color,chunk) { break; }
                } else if kind == U32(0x74524e53) {
                    if started || color.keyed || !ak_png_transparency(header,&mut color,chunk) { break; }
                } else if (bytes[at+4]&32) == 0 { break; }
                else if automatic && kind == U32(0x616b4854) && n == 12 && ak_png_word(chunk,0) == 1 {
                    if limits.embedded { break; }
                    *limits = AkHeightRange(from_bits<F32>(ak_png_word(chunk,4)),from_bits<F32>(ak_png_word(chunk,8)),true);
                }
            }
            at = end+4;
        }
        return zero<AkImage>();
    }

    fn ak_height_image(path: Slice<U8>, bytes: Slice<U8>, limits: &mut AkHeightRange, automatic: Bool) -> AkImage {
        let mut image: AkImage = zero<AkImage>();
        if ak_asset_has_extension(path,utf8_bytes(".png")) {
            if len(bytes) >= 33 && bytes[24] == 16 { return ak_height_png16(bytes,limits,automatic); }
            image = ak_image_png(bytes);
        } else if ak_asset_has_extension(path,utf8_bytes(".bmp")) { image = ak_image_bmp(bytes); }
        else if ak_asset_has_extension(path,utf8_bytes(".tga")) { image = ak_image_tga(bytes); }
        else if ak_composite_path(path) { image = ak_image_composite(bytes); }
        if image.valid {
            for i in 0..len(&image.pixels) {
                let rgb: U32 = image.pixels[i];
                let gray: U32 = (rgb&255)*54+((rgb >> 8)&255)*183+((rgb >> 16)&255)*19;
                image.pixels[i] = (gray*257+128)/256;
            }
        }
        return move image;
    }

    // A one-pixel footprint gives bilinear interpolation. Widen it for
    // minification to average the source area, preserving exact tile edges.
    record AkHeightFootprint repr(C) { first: USize; end: USize; left: F64; right: F64; }

    fn ak_height_footprint(i: USize, cells: USize, size: USize) -> AkHeightFootprint {
        let step: F64 = cast<F64>(size-1)/cast<F64>(cells);
        if i == 0 || size == 1 { return AkHeightFootprint(0,1,1.0,1.0); }
        if i == cells { return AkHeightFootprint(size-1,size,1.0,1.0); }
        let center: F64 = 0.5+cast<F64>(i)*step;
        let mut half: F64 = 0.5;
        if step > 1.0 { half = step*0.5; }
        let first: USize = cast<USize>(floor(center-half));
        let end: USize = cast<USize>(ceil(center+half));
        return AkHeightFootprint(first,end,1.0+cast<F64>(first)-(center-half),center+half+1.0-cast<F64>(end));
    }

    fn ak_height_sample(image: &AkImage, u: AkHeightFootprint, v: AkHeightFootprint) -> F64 {
        let mut sum: F64 = 0.0;
        let mut total: F64 = 0.0;
        for y in v.first..v.end {
            let mut wy: F64 = 1.0;
            if y == v.first { wy = v.left; }
            else if y+1 == v.end { wy = v.right; }
            for x in u.first..u.end {
                let mut w: F64 = wy;
                if x == u.first { w = w*u.left; }
                else if x+1 == u.end { w = w*u.right; }
                sum = sum+w*cast<F64>(image.pixels[y*image.width+x]);
                total = total+w;
            }
        }
        return sum/(65535.0*total);
    }

    fn ak_height_import(t: &mut AkTerrain, path: Slice<U8>, low: F32, high: F32, automatic: Bool) -> I32 {
        if !ak_height_grid(&*t) { return -1; }
        let mut limits: AkHeightRange = AkHeightRange(low,high,false);
        let mut image: AkImage = zero<AkImage>();
        let code: I32 = ak_height_read(path,&mut limits,automatic,&mut image);
        if code != 0 { return code; }
        ak_height_write(t,&image,limits);
        return 0;
    }

    fn ak_height_read(path: Slice<U8>, limits: &mut AkHeightRange, automatic: Bool, image: &mut AkImage) -> I32 {
        let bytes: OsRead = os_file_read(path,134217728);
        if bytes.status != 0 { return -3; }
        *image = ak_height_image(path,slice(&bytes.bytes,0,len(&bytes.bytes)),limits,automatic);
        if !image.valid { return -4; }
        if !ak_height_limits(*limits) { return -2; }
        return 0;
    }

    fn ak_height_write(t: &mut AkTerrain, image: &AkImage, limits: AkHeightRange) -> Unit {
        let side: USize = t.cells+1;
        let base: F64 = cast<F64>(limits.low);
        let span: F64 = cast<F64>(limits.high)-base;
        if image.width == side && image.height == side {
            for i in 0..side*side { t.heights[i] = cast<F32>(base+span*cast<F64>(image.pixels[i])/65535.0); }
            return;
        }
        let mut columns: Buffer<AkHeightFootprint> = buffer<AkHeightFootprint>(side);
        for i in 0..side { columns[i] = ak_height_footprint(i,t.cells,image.width); }
        for z in 0..side {
            let row: AkHeightFootprint = ak_height_footprint(z,t.cells,image.height);
            for x in 0..side {
                t.heights[z*side+x] = cast<F32>(base+span*ak_height_sample(image,columns[x],row));
            }
        }
    }
}
