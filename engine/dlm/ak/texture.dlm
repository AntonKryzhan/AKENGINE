module ak.texture
import ak.image
import ak.asset_source
import ak.geometry

native {
    record AkTextureLevel repr(C) { offset: USize; width: USize; height: USize; }
    record AkTextureImport repr(C) { codec: U8; limit: U8; single: Bool; point: Bool; normal: Bool; }
    record AkTexStamp repr(C) { a: U64; b: U64; }
    record AkTexture repr(C) { pixels: Buffer<U32>; levels: Buffer<AkTextureLevel>; raw: Bool; options: AkTextureImport; stamp: AkTexStamp; }

    // Imported mip chains are immutable. Generated previews leave the stamp
    // empty so an in-place edit is inspected at the next texture refresh.
    fn ak_texture_stamp(t: &AkTexture) -> AkTexStamp {
        if t.stamp.a != 0 || t.stamp.b != 0 { return t.stamp; }
        let mut a: U64 = U64(14695981039346656037);
        let mut b: U64 = U64(11400714819323198485);
        for i in 0..len(&t.levels) {
            let m: AkTextureLevel = t.levels[i];
            a = wrapping_mul(a ^ cast<U64>(m.offset),U64(1099511628211));
            b = wrapping_mul(b ^ (cast<U64>(m.width) << 32) ^ cast<U64>(m.height),U64(14029467366897019727));
        }
        for i in 0..len(&t.pixels) {
            let word: U64 = cast<U64>(t.pixels[i]);
            a = wrapping_mul(a ^ word,U64(1099511628211));
            b = wrapping_mul(wrapping_add(b,word),U64(14029467366897019727));
        }
        return AkTexStamp(a,b);
    }

    fn ak_texture_meta(path: Slice<U8>) -> Buffer<U8> {
        let mut file: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut file,utf8_bytes(".akimport"));
        return move file;
    }

    fn ak_texture_settings(o: AkTextureImport) -> Buffer<U8> {
        let mut bytes: Buffer<U8> = ak_text_copy(utf8_bytes("AKTX"));
        push(&mut bytes,1);
        push(&mut bytes,o.codec);
        push(&mut bytes,o.limit);
        let mut flags_: U8 = 0;
        if o.single { flags_ = flags_ | 1; }
        if o.point { flags_ = flags_ | 2; }
        if o.normal { flags_ = flags_ | 4; }
        push(&mut bytes,flags_);
        return move bytes;
    }

    fn ak_texture_options(source: &mut AkAssetSource, path: Slice<U8>) -> AkTextureImport {
        let file: Buffer<U8> = ak_texture_meta(path);
        let d: OsRead = ak_asset_source_read(source,slice(&file,0,len(&file)),8);
        return ak_texture_parse(&d);
    }

    fn ak_texture_parse(d: &OsRead) -> AkTextureImport {
        if d.status != 0 || len(&d.bytes) != 8 || !ak_text_equal(slice(&d.bytes,0,4),utf8_bytes("AKTX")) ||
            d.bytes[4] != 1 || d.bytes[5] > 7 || d.bytes[6] > 8 || d.bytes[7] > 7 { return zero<AkTextureImport>(); }
        return AkTextureImport(d.bytes[5],d.bytes[6],(d.bytes[7] & 1) != 0,(d.bytes[7] & 2) != 0,(d.bytes[7] & 4) != 0);
    }

    // A worker reads only its own eight bytes. No live package handle crosses threads.
    record AkTextureSide repr(C) { path: Buffer<U8>; offset: U64; hash: U64; }

    fn ak_texture_side(source: &AkAssetSource, name: Slice<U8>) -> AkTextureSide {
        let file: Buffer<U8> = ak_texture_meta(name);
        let path: Slice<U8> = slice(&file,0,len(&file));
        if len(&source.packages) != 0 {
            let pak: &AkPak = &source.packages[0];
            let at: USize = ak_pak_find(pak,path);
            if at < len(&pak.entries) {
                let item: &AkPakEntry = &pak.entries[at];
                if item.bytes != 8 || (item.flags & U32(8)) != 0 { return zero<AkTextureSide>(); }
                return AkTextureSide(ak_text_copy(slice(&source.package_path,0,len(&source.package_path))),pak.payload+item.offset,item.hash);
            }
            if len(&source.root) == 0 { return zero<AkTextureSide>(); }
        }
        return AkTextureSide(ak_asset_join(slice(&source.root,0,len(&source.root)),path),0,0);
    }

    fn ak_texture_read_side(side: &AkTextureSide) -> AkTextureImport {
        if len(&side.path) == 0 { return zero<AkTextureImport>(); }
        let path: Slice<U8> = slice(&side.path,0,len(&side.path));
        if side.offset == 0 {
            let d: OsRead = os_file_read(path,8);
            return ak_texture_parse(&d);
        }
        let mut d: OsRead = OsRead(buffer<U8>(8),0);
        let read_: OsReadStep = os_file_read_at(path,side.offset,&mut d.bytes,0,8);
        if read_.status != 0 || read_.count != 8 || ak_asset_hash(slice(&d.bytes,0,8),14695981039346656037) != side.hash {
            return zero<AkTextureImport>();
        }
        return ak_texture_parse(&d);
    }

    fn ak_texture_limit(level: U8) -> USize {
        if level == 0 { return 0; }
        return USize(32) << cast<USize>(level);
    }
    record AkTextureMap repr(C) {
        index: USize; scale_u: F32; scale_v: F32; offset_u: F32; offset_v: F32; clamp_: Bool;
    }
    record AkTextureSample repr(C) { color: AkVec3; alpha: F32; }
    record AkTextureAxis repr(C) { first: USize; second: USize; weight: F32; }

    fn ak_texture_map() -> AkTextureMap { return AkTextureMap(0,1.0,1.0,0.0,0.0,false); }

    fn ak_texture_linear() -> Array<F32,256> {
        let mut table: Array<F32,256> = zero<Array<F32,256>>();
        for i in 0..256 {
            let code: F32 = cast<F32>(i)/255.0;
            if code <= 0.04045 { table[i] = code/12.92; }
            else { table[i] = exp(log((code+0.055)/1.055)*2.4); }
        }
        return table;
    }

    fn ak_texture_srgb(value: F32) -> U32 {
        if !is_finite(value) { return 0; }
        let mut v: F32 = ak_math_saturate(value);
        if v <= 0.0031308 { v = 12.92 * v; }
        else { v = 1.055 * exp(log(v) / 2.4) - 0.055; }
        return cast<U32>(floor(ak_math_saturate(v) * 255.0 + 0.5));
    }

    fn ak_texture_unpack(rgba: U32, linear: &Array<F32,256>) -> AkTextureSample {
        let a: F32 = cast<F32>(rgba >> 24)/255.0;
        return AkTextureSample(AkVec3(linear[cast<USize>(rgba & 255)]*a,
            linear[cast<USize>((rgba >> 8) & 255)]*a,linear[cast<USize>((rgba >> 16) & 255)]*a),a);
    }

    fn ak_texture_raw_pixel(rgba: U32) -> AkTextureSample {
        return AkTextureSample(AkVec3(cast<F32>(rgba & 255)/255.0,cast<F32>((rgba >> 8) & 255)/255.0,
            cast<F32>((rgba >> 16) & 255)/255.0),1.0);
    }

    fn ak_texture_read(rgba: U32, linear: &Array<F32,256>, raw: Bool) -> AkTextureSample {
        if raw { return ak_texture_raw_pixel(rgba); }
        return ak_texture_unpack(rgba,linear);
    }

    fn ak_texture_byte(v: F32) -> U32 { return cast<U32>(floor(ak_math_saturate(v)*255.0+0.5)); }

    fn ak_texture_down_size(size: USize) -> USize {
        if size > 1 { return size/2; }
        return 1;
    }

    fn ak_texture_overlap(pixel: USize, scale: USize, low: USize, high: USize) -> USize {
        let mut first: USize = pixel*scale;
        let mut last: USize = first+scale;
        if first < low { first = low; }
        if last > high { last = high; }
        return last-first;
    }

    // Exact 2x2 box on opaque power-of-two levels. A common area weight
    // cancels with the divisor. Keep the same addition order as the area filter.
    fn ak_texture_box_channel(a: U32, b: U32, c: U32, d: U32, table: &Array<F32,256>, raw: Bool) -> U32 {
        let mean: F32 = (table[cast<USize>(a & 255)]+table[cast<USize>(b & 255)]+
            table[cast<USize>(c & 255)]+table[cast<USize>(d & 255)])*0.25;
        if raw { return ak_texture_byte(mean); }
        return ak_texture_srgb(mean);
    }

    fn ak_texture_box(a: U32, b: U32, c: U32, d: U32, table: &Array<F32,256>, raw: Bool) -> U32 {
        return ak_image_rgba(ak_texture_box_channel(a,b,c,d,table,raw),
            ak_texture_box_channel(a>>8,b>>8,c>>8,d>>8,table,raw),
            ak_texture_box_channel(a>>16,b>>16,c>>16,d>>16,table,raw),255);
    }

    fn ak_texture_mip_pixel(pixels: &Buffer<U32>, src: AkTextureLevel, dst: AkTextureLevel, x: USize, y: USize,
        linear: &Array<F32,256>, raw: Bool) -> U32 {
        let left: USize = x*src.width;
        let right: USize = left+src.width;
        let top: USize = y*src.height;
        let bottom: USize = top+src.height;
        let mut rgb: AkVec3 = zero<AkVec3>();
        let mut alpha: F32 = 0.0;
        for row in top/dst.height..(bottom+dst.height-1)/dst.height {
            let height: USize = ak_texture_overlap(row,dst.height,top,bottom);
            for col in left/dst.width..(right+dst.width-1)/dst.width {
                let weight: F32 = cast<F32>(height*ak_texture_overlap(col,dst.width,left,right));
                let texel: AkTextureSample = ak_texture_read(pixels[src.offset+row*src.width+col],linear,raw);
                rgb = ak_geo_add(rgb,ak_geo_scale(texel.color,weight));
                alpha = alpha+texel.alpha*weight;
            }
        }
        if alpha <= 0.0 { return 0; }
        rgb = ak_geo_scale(rgb,1.0/alpha);
        if raw { return ak_image_rgba(ak_texture_byte(rgb.x),ak_texture_byte(rgb.y),ak_texture_byte(rgb.z),255); }
        return ak_image_rgba(ak_texture_srgb(rgb.x),ak_texture_srgb(rgb.y),ak_texture_srgb(rgb.z),
            cast<U32>(floor(ak_math_saturate(alpha/cast<F32>(src.width*src.height))*255.0+0.5)));
    }

    fn ak_texture_build(image: AkImage, linear: &Array<F32,256>) -> AkTexture {
        return ak_texture_build_mode(move image,linear,false);
    }

    fn ak_texture_build_mode(image: AkImage, linear: &Array<F32,256>, raw: Bool) -> AkTexture {
        return ak_texture_build_semantic(move image,linear,raw,false);
    }

    fn ak_texture_build_semantic(image: AkImage, linear: &Array<F32,256>, raw: Bool, normal: Bool) -> AkTexture {
        return ak_texture_import(move image,linear,raw,normal,zero<AkTextureImport>());
    }

    fn ak_texture_import(image: AkImage, linear: &Array<F32,256>, data_: Bool, normals: Bool, options: AkTextureImport) -> AkTexture {
        let normal: Bool = normals || options.normal;
        let raw: Bool = data_ || normal || options.codec == 4 || options.codec == 5;
        let limit: USize = ak_texture_limit(options.limit);
        let mut texture: AkTexture = zero<AkTexture>();
        texture.options = options;
        if !image.valid || image.width == 0 || image.height == 0 || image.height > len(&image.pixels)/image.width ||
            len(&image.pixels) != image.width*image.height { return move texture; }
        let mut width: USize = image.width;
        let mut height: USize = image.height;
        let mut total: USize = 0;
        while true {
            push(&mut texture.levels,AkTextureLevel(total,width,height));
            total = total+width*height;
            if (width == 1 && height == 1) || (options.single && (limit == 0 || (width <= limit && height <= limit))) { break; }
            width = ak_texture_down_size(width);
            height = ak_texture_down_size(height);
        }
        texture.pixels = move image.pixels;
        texture.raw = raw;
        if raw {
            let alpha: Simd<U32,16> = simd_splat(U32(0xff000000));
            let blocks: USize = len(&texture.pixels)/16;
            for b in 0..blocks {
                let rgba: Simd<U32,16> = simd_load(&texture.pixels,b*16);
                simd_store(&mut texture.pixels,b*16,rgba | alpha);
            }
            for i in (blocks*16)..len(&texture.pixels) { texture.pixels[i] = texture.pixels[i] | U32(0xff000000); }
        }
        resize(&mut texture.pixels,total);
        let mut codes: Array<F32,256> = zero<Array<F32,256>>();
        let regular: Bool = total >= 256 && (texture.levels[0].width & (texture.levels[0].width-1)) == 0 &&
            (texture.levels[0].height & (texture.levels[0].height-1)) == 0;
        if regular && raw {
            for i in 0..256 { codes[i] = cast<F32>(i)/255.0; }
        }
        for level in 1..len(&texture.levels) {
            let src: AkTextureLevel = texture.levels[level-1];
            let dst: AkTextureLevel = texture.levels[level];
            let paired: Bool = regular && src.width > 1 && src.height > 1;
            for y in 0..dst.height {
                for x in 0..dst.width {
                    let mut texel: U32 = 0;
                    if paired {
                        let i: USize = src.offset+(y*src.width+x)*2;
                        let a: U32 = texture.pixels[i];
                        let b: U32 = texture.pixels[i+1];
                        let c: U32 = texture.pixels[i+src.width];
                        let d: U32 = texture.pixels[i+src.width+1];
                        if raw { texel = ak_texture_box(a,b,c,d,&codes,true); }
                        else if (a & b & c & d) >> 24 == 255 { texel = ak_texture_box(a,b,c,d,linear,false); }
                        else { texel = ak_texture_mip_pixel(&texture.pixels,src,dst,x,y,linear,false); }
                    } else { texel = ak_texture_mip_pixel(&texture.pixels,src,dst,x,y,linear,raw); }
                    if normal {
                        let v: AkVec3 = ak_texture_raw_pixel(texel).color;
                        let n: AkVec3 = ak_geo_normalize(ak_geo_subtract(ak_geo_scale(v,2.0),AkVec3(1.0,1.0,1.0)),AkVec3(0.0,0.0,1.0));
                        texture.pixels[dst.offset+y*dst.width+x] = ak_image_rgba(ak_texture_byte(0.5+0.5*n.x),
                            ak_texture_byte(0.5+0.5*n.y),ak_texture_byte(0.5+0.5*n.z),255);
                    } else { texture.pixels[dst.offset+y*dst.width+x] = texel; }
                }
            }
        }
        if limit != 0 {
            let mut first: USize = 0;
            while first+1 < len(&texture.levels) && (texture.levels[first].width > limit || texture.levels[first].height > limit) { first = first+1; }
            if first != 0 {
                let skip: USize = texture.levels[first].offset;
                let mut trimmed: Buffer<U32> = buffer<U32>(total-skip);
                for i in 0..total-skip { trimmed[i] = texture.pixels[skip+i]; }
                texture.pixels = move trimmed;
                for i in first..len(&texture.levels) {
                    let l: AkTextureLevel = texture.levels[i];
                    texture.levels[i-first] = AkTextureLevel(l.offset-skip,l.width,l.height);
                }
                let count: USize = len(&texture.levels)-first;
                resize(&mut texture.levels,count);
            }
        }
        texture.stamp = ak_texture_stamp(&texture);
        return move texture;
    }

    // Match leaf area at a 0.5 cutout on every independent box-filtered level.
    // RGB is straight here. Both Vulkan upload paths premultiply after this step.
    fn ak_texture_leaf_coverage(texture: &mut AkTexture) -> Unit {
        if texture.raw || len(&texture.levels) < 2 { return; }
        let base: AkTextureLevel = texture.levels[0];
        let size: USize = len(&texture.pixels);
        if base.offset != 0 || base.width == 0 || base.height == 0 || base.height > size/base.width { return; }
        let total: USize = base.width*base.height;
        let mut covered: USize = 0;
        let cut: Simd<U32,16> = simd_splat(U32(0x80000000));
        for b in 0..(total/16) {
            let rgba: Simd<U32,16> = simd_load(&texture.pixels,b*16);
            covered = covered+mask_count(rgba >= cut);
        }
        for i in (total-total%16)..total {
            if texture.pixels[i] >> 24 >= 128 { covered = covered+1; }
        }
        if covered == 0 || covered == total { return; }
        let mut changed: Bool = false;
        let mut end_: USize = total;
        for l in 1..len(&texture.levels) {
            let m: AkTextureLevel = texture.levels[l];
            if m.offset < end_ || m.offset >= size || m.width == 0 || m.height == 0 || m.height > (size-m.offset)/m.width { break; }
            let count: USize = m.width*m.height;
            end_ = m.offset+count;
            // A single texel cannot represent a fractional silhouette. Keep its mean.
            if count == 1 { break; }
            let goal: USize = cast<USize>(floor(cast<F64>(count)*cast<F64>(covered)/cast<F64>(total)+0.5));
            let mut bins: Array<USize,256> = zero<Array<USize,256>>();
            let mut visible: USize = 0;
            for i in m.offset..end_ {
                let a: USize = cast<USize>(texture.pixels[i] >> 24);
                bins[a] = bins[a]+1;
                if a >= 128 { visible = visible+1; }
            }
            if visible == goal { continue; }
            // Clamp gain for very faint borders. Never grow a fully transparent
            // texel or erase an opaque one, even on a sparse or tiny atlas.
            let mut pivot: USize = 223;
            let mut above: USize = 0;
            for j in 224..256 { above = above+bins[j]; }
            while pivot > 32 && above+bins[pivot] < goal {
                above = above+bins[pivot];
                pivot = pivot-1;
            }
            let mut take: USize = 0;
            if goal > above { take = goal-above; }
            if take > bins[pivot] { take = bins[pivot]; }
            if above+take == visible { continue; }
            let mut remap: Array<U32,256> = zero<Array<U32,256>>();
            let low: USize = pivot-31;
            let high: USize = 224-pivot;
            for j in 0..32 { remap[j] = cast<U32>(j); }
            for j in 32..pivot { remap[j] = cast<U32>(31+((j-31)*92+low/2)/low); }
            for j in pivot+1..224 { remap[j] = cast<U32>(132+((j-pivot)*92+high/2)/high); }
            for j in 224..256 { remap[j] = cast<U32>(j); }
            // Resolve identical alpha quantiles deterministically in serpentine
            // order. Splitting the tie avoids a whole cluster popping together.
            let mut carry: USize = bins[pivot]/2;
            for y in 0..m.height {
                let start: USize = m.offset+y*m.width;
                for x in 0..m.width {
                    let mut i: USize = start+x;
                    if y%2 == 1 { i = start+m.width-1-x; }
                    let rgba: U32 = texture.pixels[i];
                    let a: USize = cast<USize>(rgba >> 24);
                    let mut alpha: U32 = remap[a];
                    if a == pivot {
                        carry = carry+take;
                        alpha = 123;
                        if carry >= bins[pivot] { carry = carry-bins[pivot]; alpha = 132; }
                    }
                    texture.pixels[i] = (rgba & U32(0x00ffffff)) | (alpha << 24);
                }
            }
            changed = true;
        }
        if changed {
            texture.stamp = zero<AkTexStamp>();
            texture.stamp = ak_texture_stamp(&*texture);
        }
    }

    // BC3 color endpoints are RGB565. Pick the diagonal with the largest
    // weighted range and fit the indices against the quantized palette.
    fn ak_bc_color(p: U32) -> U32 {
        return (((p & 255)*31+127)/255 << 11) | ((((p >> 8) & 255)*63+127)/255 << 5) | ((((p >> 16) & 255)*31+127)/255);
    }

    fn ak_bc_decode(p: U32) -> AkVec3 {
        return AkVec3(cast<F32>((p >> 11) & 31)*(255.0/31.0),cast<F32>((p >> 5) & 63)*(255.0/63.0),cast<F32>(p & 31)*(255.0/31.0));
    }

    fn ak_bc3_block(texels: &Array<U32,16>) -> Array<U32,4> {
        let mut low: U32 = 255; let mut high: U32 = 0;
        let mut colors: Array<AkVec3,16> = zero<Array<AkVec3,16>>();
        let mut lo: Array<F32,4> = array<Array<F32,4>>(2048.0,2048.0,2048.0,2048.0);
        let mut hi: Array<F32,4> = array<Array<F32,4>>(-2048.0,-2048.0,-2048.0,-2048.0);
        let mut a: Array<U32,4> = zero<Array<U32,4>>();
        let mut b: Array<U32,4> = zero<Array<U32,4>>();
        for i in 0..16 {
            let p: U32 = texels[i];
            let alpha: U32 = p >> 24;
            if alpha < low { low = alpha; }
            if alpha > high { high = alpha; }
            let r: F32 = cast<F32>(p & 255);
            let g: F32 = cast<F32>((p >> 8) & 255);
            let z: F32 = cast<F32>((p >> 16) & 255);
            colors[i] = AkVec3(r,g,z);
            let v: Array<F32,4> = array<Array<F32,4>>(r+2.0*g+z,r+2.0*g-z,r-2.0*g+z,r-2.0*g-z);
            for j in 0..4 {
                if v[j] < lo[j] { lo[j] = v[j]; a[j] = p; }
                if v[j] > hi[j] { hi[j] = v[j]; b[j] = p; }
            }
        }
        let mut axis: USize = 0;
        for i in 1..4 { if hi[i]-lo[i] > hi[axis]-lo[axis] { axis = i; } }
        let first: U32 = ak_bc_color(b[axis]);
        let second: U32 = ak_bc_color(a[axis]);
        let c0: AkVec3 = ak_bc_decode(first);
        let c1: AkVec3 = ak_bc_decode(second);
        let palette: Array<AkVec3,4> = array<Array<AkVec3,4>>(c0,c1,
            ak_geo_scale(ak_geo_add(ak_geo_scale(c0,2.0),c1),0.333333333),
            ak_geo_scale(ak_geo_add(c0,ak_geo_scale(c1,2.0)),0.333333333));
        let mut indices: U32 = 0;
        let mut opacity: U64 = cast<U64>(high | (low << 8));
        for i in 0..16 {
            let mut nearest: F32 = 300000.0;
            let mut index: U32 = 0;
            for j in 0..4 {
                let d: AkVec3 = ak_geo_subtract(palette[j],colors[i]);
                let err: F32 = d.x*d.x+2.0*d.y*d.y+d.z*d.z;
                if err < nearest { nearest = err; index = cast<U32>(j); }
            }
            indices = indices | (index << cast<U32>(i*2));
            if high != low {
                let rank: U32 = ((high-(texels[i] >> 24))*7+(high-low)/2)/(high-low);
                let mut k: U32 = rank+1;
                if rank == 0 { k = 0; }
                if rank == 7 { k = 1; }
                opacity = opacity | (cast<U64>(k) << cast<U64>(16+3*i));
            }
        }
        return array<Array<U32,4>>(cast<U32>(opacity & U64(4294967295)),cast<U32>(opacity >> 32),first | (second << 16),indices);
    }

    fn ak_bc3_size(l: AkTextureLevel) -> USize { return ((l.width+3)/4)*((l.height+3)/4)*16; }

    fn ak_bc3_eligible(t: &AkTexture, requested: Bool, supported: Bool) -> Bool {
        if !requested || !supported || t.raw || len(&t.levels) == 0 { return false; }
        let mut bytes: USize = 15;
        for i in 0..len(&t.levels) { bytes = bytes+ak_bc3_size(t.levels[i]); }
        // The aligned stream fits within the existing staging reservation even
        // after adding the shadow tables. Tiny textures stay uncompressed.
        return bytes <= len(&t.pixels)*4;
    }

    fn ak_bc_words(format: U32) -> USize {
        if format == 131 || format == 132 || format == 139 { return 2; }
        return 4;
    }

    fn ak_bc_format(t: &AkTexture, requested: Bool, supported: Bool) -> U32 {
        if !supported || len(&t.levels) == 0 { return 0; }
        let codec: U8 = t.options.codec;
        if codec == 0 {
            if ak_bc3_eligible(t,requested,supported) { return 138; }
            return 0;
        }
        if codec == 1 { return 0; }
        let mut fmt: U32 = 0;
        if codec == 2 { fmt = 131; }
        if codec == 3 { fmt = 137; }
        if codec == 4 { fmt = 139; }
        if codec == 5 { fmt = 141; }
        if codec == 6 { fmt = 143; }
        if codec == 7 { fmt = 145; }
        if !t.raw && (codec == 2 || codec == 3 || codec == 7) { fmt = fmt+1; }
        let mut words: USize = 4;
        for i in 0..len(&t.levels) { words = words+(ak_bc3_size(t.levels[i])/16)*ak_bc_words(fmt); }
        if words > len(&t.pixels) { return 0; }
        return fmt;
    }

    fn ak_bc_bits(dst: &mut Array<U32,4>, pos: USize, width: USize, value: U32) -> Unit {
        let w: USize = pos/32;
        let shift: U32 = cast<U32>(pos%32);
        let mask: U32 = (U32(1) << cast<U32>(width))-1;
        dst[w] = dst[w] | ((value & mask) << shift);
        if pos%32+width > 32 { dst[w+1] = dst[w+1] | ((value & mask) >> (32-shift)); }
    }

    fn ak_bc_half(v: F32) -> U32 {
        if v < 0.00006103515625 { return cast<U32>(floor(v*16777216.0+0.5)); }
        let mut m: F32 = v;
        let mut e: U32 = 15;
        while m < 1.0 { m = m*2.0; e = e-1; }
        return e*1024+cast<U32>(floor((m-1.0)*1024.0+0.5));
    }

    // One subset, independent endpoints. BC6H mode 11 interpolates in half-bit space.
    // BC7 mode 6 uses two endpoint parity bits. Texel zero is the 3-bit anchor.
    fn ak_bc_high(src: &Array<U32,16>, hdr: Bool, raw: Bool, linear: &Array<F32,256>) -> Array<U32,4> {
        let mut dst: Array<U32,4> = zero<Array<U32,4>>();
        let mut v: Array<F32,64> = zero<Array<F32,64>>();
        let mut channels: USize = 4;
        if hdr { channels = 3; }
        for i in 0..16 {
            for c in 0..channels {
                let k: USize = cast<USize>((src[i] >> cast<U32>(c*8)) & 255);
                let mut x: F32 = cast<F32>(k);
                if hdr {
                    if raw { x = x/255.0; } else { x = linear[k]; }
                    x = cast<F32>(ak_bc_half(x))/31.0;
                }
                v[i*4+c] = x;
            }
        }
        let mut first: USize = 0;
        let mut last: USize = 0;
        let mut span: F32 = 0.0;
        for pass in 0..3 {
            first = last;
            span = 0.0;
            for i in 0..16 {
                let mut d: F32 = 0.0;
                for c in 0..channels { let a: F32 = v[i*4+c]-v[first*4+c]; d = d+a*a; }
                if d > span { span = d; last = i; }
            }
        }
        let mut indices: Array<U32,16> = zero<Array<U32,16>>();
        for i in 0..16 {
            let mut d: F32 = 0.0;
            for c in 0..channels { d = d+(v[i*4+c]-v[first*4+c])*(v[last*4+c]-v[first*4+c]); }
            if span > 0.0 { indices[i] = cast<U32>(floor(ak_math_saturate(d/span)*15.0+0.5)); }
        }
        if indices[0] > 7 {
            let a: USize = first;
            first = last; last = a;
            for i in 0..16 { indices[i] = 15-indices[i]; }
        }
        if hdr {
            dst[0] = 3;
            for c in 0..3 {
                ak_bc_bits(&mut dst,5+c*10,10,cast<U32>(floor(v[first*4+c])));
                ak_bc_bits(&mut dst,35+c*10,10,cast<U32>(floor(v[last*4+c])));
            }
        } else {
            dst[0] = 64;
            for c in 0..4 {
                ak_bc_bits(&mut dst,7+c*14,7,cast<U32>(floor(v[first*4+c])) >> 1);
                ak_bc_bits(&mut dst,14+c*14,7,cast<U32>(floor(v[last*4+c])) >> 1);
            }
            ak_bc_bits(&mut dst,63,1,src[first] >> 24);
            ak_bc_bits(&mut dst,64,1,src[last] >> 24);
        }
        ak_bc_bits(&mut dst,65,3,indices[0]);
        for i in 1..16 { ak_bc_bits(&mut dst,64+4*i,4,indices[i]); }
        return dst;
    }

    fn ak_bc_encode(block: &Array<U32,16>, format: U32, raw: Bool, linear: &Array<F32,256>) -> Array<U32,4> {
        if format >= 143 { return ak_bc_high(block,format == 143,raw,linear); }
        let mut dst: Array<U32,4> = zero<Array<U32,4>>();
        if format == 139 || format == 141 {
            for c in 0..ak_bc_words(format)/2 {
                let mut channel: Array<U32,16> = zero<Array<U32,16>>();
                for j in 0..16 { channel[j] = ((block[j] >> cast<U32>(c*8)) & 255) << 24; }
                let alpha: Array<U32,4> = ak_bc3_block(&channel);
                dst[c*2] = alpha[0]; dst[c*2+1] = alpha[1];
            }
            return dst;
        }
        dst = ak_bc3_block(block);
        if format == 131 || format == 132 { dst[0] = dst[2]; dst[1] = dst[3]; }
        return dst;
    }

    fn ak_bc3_texels(t: &AkTexture, m: AkTextureLevel, x: USize, y: USize, linear: &Array<F32,256>) -> Array<U32,16> {
        let mut block: Array<U32,16> = zero<Array<U32,16>>();
        for j in 0..4 {
            let mut row: USize = y+j;
            if row >= m.height { row = m.height-1; }
            for i in 0..4 {
                let mut col: USize = x+i;
                if col >= m.width { col = m.width-1; }
                let p: U32 = t.pixels[m.offset+row*m.width+col];
                let alpha: U32 = p >> 24;
                if alpha == 255 { block[j*4+i] = p; }
                else {
                    let texel: AkTextureSample = ak_texture_unpack(p,linear);
                    block[j*4+i] = ak_image_rgba(ak_texture_srgb(texel.color.x),ak_texture_srgb(texel.color.y),
                        ak_texture_srgb(texel.color.z),alpha);
                }
            }
        }
        return block;
    }

    fn ak_texture_address(index: I64, size: USize, clamp_: Bool) -> USize {
        if index < 0 {
            if clamp_ { return 0; }
            return size-1;
        }
        if cast<USize>(index) >= size {
            if clamp_ { return size-1; }
            return 0;
        }
        return cast<USize>(index);
    }

    fn ak_texture_axis(coordinate: F64, size: USize, clamp_: Bool) -> AkTextureAxis {
        let pos: F64 = coordinate*cast<F64>(size)-0.5;
        let low: F64 = floor(pos);
        let index: I64 = cast<I64>(low);
        return AkTextureAxis(ak_texture_address(index,size,clamp_),ak_texture_address(index+1,size,clamp_),cast<F32>(pos-low));
    }

    fn ak_texture_normalize(coordinate: F64, clamp_: Bool) -> F64 {
        if !is_finite(coordinate) { return 0.0; }
        if !clamp_ { return coordinate-floor(coordinate); }
        if coordinate < 0.0 { return 0.0; }
        if coordinate > 1.0 { return 1.0; }
        return coordinate;
    }

    fn ak_texture_mix(a: AkTextureSample, b: AkTextureSample, t: F32) -> AkTextureSample {
        return AkTextureSample(ak_geo_add(a.color,ak_geo_scale(ak_geo_subtract(b.color,a.color),t)),a.alpha+(b.alpha-a.alpha)*t);
    }

    fn ak_texture_bilinear(texture: &AkTexture, level: USize, u: F64, v: F64, clamp_: Bool,
        linear: &Array<F32,256>) -> AkTextureSample {
        let mip: AkTextureLevel = texture.levels[level];
        let x: AkTextureAxis = ak_texture_axis(u,mip.width,clamp_);
        let y: AkTextureAxis = ak_texture_axis(v,mip.height,clamp_);
        if texture.options.point {
            let mut ix: USize = x.first;
            let mut iy: USize = y.first;
            if x.weight >= 0.5 { ix = x.second; }
            if y.weight >= 0.5 { iy = y.second; }
            return ak_texture_read(texture.pixels[mip.offset+iy*mip.width+ix],linear,texture.raw);
        }
        let top: USize = mip.offset+y.first*mip.width;
        let bottom: USize = mip.offset+y.second*mip.width;
        let a: AkTextureSample = ak_texture_read(texture.pixels[top+x.first],linear,texture.raw);
        let b: AkTextureSample = ak_texture_read(texture.pixels[top+x.second],linear,texture.raw);
        let c: AkTextureSample = ak_texture_read(texture.pixels[bottom+x.first],linear,texture.raw);
        let d: AkTextureSample = ak_texture_read(texture.pixels[bottom+x.second],linear,texture.raw);
        return ak_texture_mix(ak_texture_mix(a,b,x.weight),ak_texture_mix(c,d,x.weight),y.weight);
    }

    fn ak_texture_sample(texture: &AkTexture, map: AkTextureMap, u: F64, v: F64, footprint_squared: F64,
        linear: &Array<F32,256>) -> AkTextureSample {
        let s: F64 = ak_texture_normalize(u*cast<F64>(map.scale_u)+cast<F64>(map.offset_u),map.clamp_);
        let t: F64 = ak_texture_normalize(1.0-(v*cast<F64>(map.scale_v)+cast<F64>(map.offset_v)),map.clamp_);
        let last: USize = len(&texture.levels)-1;
        let mut lod: F64 = 0.0;
        if footprint_squared > 1.0 { lod = log(footprint_squared)*0.7213475204444817; }
        if texture.options.point { lod = floor(lod+0.5); }
        if lod >= cast<F64>(last) { return ak_texture_bilinear(texture,last,s,t,map.clamp_,linear); }
        let level: USize = cast<USize>(floor(lod));
        let base: AkTextureSample = ak_texture_bilinear(texture,level,s,t,map.clamp_,linear);
        let amount: F32 = cast<F32>(lod-cast<F64>(level));
        if amount == 0.0 { return base; }
        return ak_texture_mix(base,ak_texture_bilinear(texture,level+1,s,t,map.clamp_,linear),amount);
    }
}
