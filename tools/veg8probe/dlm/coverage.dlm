module ak.veg8_coverage
import ak.texture

native {
    fn check_chain(w: USize, h: USize, mask: USize, data_: Bool) -> I32 {
        let linear: Array<F32,256> = ak_texture_linear();
        let mut pixels: Buffer<U32> = buffer<U32>(w*h);
        let mut covered: USize = 0;
        for y in 0..h {
            for x in 0..w {
                let mut a: U32 = 0;
                if (x%2)+2*(y%2) < mask { a = 255; covered = covered+1; }
                pixels[y*w+x] = ak_image_rgba(cast<U32>(x),87,cast<U32>(y),a);
            }
        }
        let mut texture: AkTexture = ak_texture_build_mode(AkImage(w,h,move pixels,true),&linear,data_);
        let before: AkTexStamp = texture.stamp;
        let mut ref_: Buffer<U32> = buffer<U32>(len(&texture.pixels));
        for i in 0..len(&ref_) { ref_[i] = texture.pixels[i]; }
        ak_texture_leaf_coverage(&mut texture);
        if len(&ref_) != len(&texture.pixels) { return 1; }
        for l in 0..len(&texture.levels) {
            let m: AkTextureLevel = texture.levels[l];
            let count: USize = m.width*m.height;
            let mut visible: USize = 0;
            for j in 0..count {
                let k: USize = m.offset+j;
                let p: U32 = texture.pixels[k];
                if p >> 24 >= 128 { visible = visible+1; }
                if (p & U32(0x00ffffff)) != (ref_[k] & U32(0x00ffffff)) { return 2; }
                if l == 0 || count == 1 || data_ || mask == 0 || mask == 4 || ref_[k] >> 24 == 0 || ref_[k] >> 24 == 255 {
                    if p != ref_[k] { return 3; }
                }
            }
            if !data_ && count > 1 && visible != (count*covered+w*h/2)/(w*h) { return 4; }
            if l == 1 {
                let block: Array<U32,16> = ak_bc3_texels(&texture,m,0,0,&linear);
                if block[0] >> 24 != texture.pixels[m.offset] >> 24 { return 5; }
            }
        }
        let after: AkTexStamp = texture.stamp;
        if w == 64 && mask == 1 && !data_ && after.a == before.a && after.b == before.b { return 6; }
        texture.stamp = zero<AkTexStamp>();
        let computed: AkTexStamp = ak_texture_stamp(&texture);
        if computed.a != after.a || computed.b != after.b { return 7; }
        ak_texture_leaf_coverage(&mut texture);
        let repeated: AkTexStamp = ak_texture_stamp(&texture);
        if repeated.a != after.a || repeated.b != after.b { return 8; }
        return 0;
    }

    fn check_sparse(invert: Bool) -> Bool {
        let linear: Array<F32,256> = ak_texture_linear();
        let mut pixels: Buffer<U32> = buffer<U32>(32*32);
        for i in 0..len(&pixels) {
            let mut a: U32 = 0;
            if i%4 == 0 && (i/32)%4 == 0 { a = 255; }
            if invert { a = 255-a; }
            pixels[i] = ak_image_rgba(75,141,93,a);
        }
        let mut t: AkTexture = ak_texture_build(AkImage(32,32,move pixels,true),&linear);
        ak_texture_leaf_coverage(&mut t);
        // One 4x4 sample is too faint to make a silhouette out of an atlas cell.
        for i in t.levels[2].offset..len(&t.pixels) {
            let a: U32 = t.pixels[i] >> 24;
            if (invert && a < 224) || (!invert && a > 31) { return false; }
        }
        let stamp: AkTexStamp = t.stamp;
        ak_texture_leaf_coverage(&mut t);
        return stamp.a == t.stamp.a && stamp.b == t.stamp.b;
    }

    fn main() -> I32 {
        let mut empty: AkTexture = zero<AkTexture>();
        ak_texture_leaf_coverage(&mut empty);
        if !check_sparse(false) || !check_sparse(true) { return 51; }
        for i in 0..5 {
            let square: I32 = check_chain(64,64,i,false);
            if square != 0 { return square; }
            let rect: I32 = check_chain(25,15,i,false);
            if rect != 0 { return 10+rect; }
            let strip: I32 = check_chain(1,17,i,false);
            if strip != 0 { return 20+strip; }
            let raw: I32 = check_chain(16,16,i,true);
            if raw != 0 { return 30+raw; }
            let point: I32 = check_chain(1,1,i,false);
            if point != 0 { return 40+point; }
        }
        os_console(utf8_bytes("TreeGen alpha coverage, color, endpoints, mip upload and content stamps passed\n"),false);
        return 0;
    }
}
