module ak.texture
import ak.image
import ak.geometry

native {
    record AkTextureLevel repr(C) { offset: USize; width: USize; height: USize; }
    record AkTexture repr(C) { pixels: Buffer<U32>; levels: Buffer<AkTextureLevel>; raw: Bool; }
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
        let mut texture: AkTexture = zero<AkTexture>();
        if !image.valid || image.width == 0 || image.height == 0 || image.height > len(&image.pixels)/image.width ||
            len(&image.pixels) != image.width*image.height { return move texture; }
        let mut width: USize = image.width;
        let mut height: USize = image.height;
        let mut total: USize = 0;
        while true {
            push(&mut texture.levels,AkTextureLevel(total,width,height));
            total = total+width*height;
            if width == 1 && height == 1 { break; }
            width = ak_texture_down_size(width);
            height = ak_texture_down_size(height);
        }
        texture.pixels = move image.pixels;
        texture.raw = raw;
        if raw {
            for i in 0..len(&texture.pixels) { texture.pixels[i] = texture.pixels[i] | U32(0xff000000); }
        }
        resize(&mut texture.pixels,total);
        for level in 1..len(&texture.levels) {
            let src: AkTextureLevel = texture.levels[level-1];
            let dst: AkTextureLevel = texture.levels[level];
            for y in 0..dst.height {
                for x in 0..dst.width {
                    let texel: U32 = ak_texture_mip_pixel(&texture.pixels,src,dst,x,y,linear,raw);
                    if normal {
                        let v: AkVec3 = ak_texture_raw_pixel(texel).color;
                        let n: AkVec3 = ak_geo_normalize(ak_geo_subtract(ak_geo_scale(v,2.0),AkVec3(1.0,1.0,1.0)),AkVec3(0.0,0.0,1.0));
                        texture.pixels[dst.offset+y*dst.width+x] = ak_image_rgba(ak_texture_byte(0.5+0.5*n.x),
                            ak_texture_byte(0.5+0.5*n.y),ak_texture_byte(0.5+0.5*n.z),255);
                    } else { texture.pixels[dst.offset+y*dst.width+x] = texel; }
                }
            }
        }
        return move texture;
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
        if lod >= cast<F64>(last) { return ak_texture_bilinear(texture,last,s,t,map.clamp_,linear); }
        let level: USize = cast<USize>(floor(lod));
        let base: AkTextureSample = ak_texture_bilinear(texture,level,s,t,map.clamp_,linear);
        let amount: F32 = cast<F32>(lod-cast<F64>(level));
        if amount == 0.0 { return base; }
        return ak_texture_mix(base,ak_texture_bilinear(texture,level+1,s,t,map.clamp_,linear),amount);
    }
}
