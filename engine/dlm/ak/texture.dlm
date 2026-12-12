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
        let mut texture: AkTexture = zero<AkTexture>();
        if !image.valid { return move texture; }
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
                    texture.pixels[dst.offset+y*dst.width+x] = texel;
                }
            }
        }
        return move texture;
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
