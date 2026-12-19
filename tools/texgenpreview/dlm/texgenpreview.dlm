module ak.texgenpreview
import ak.editor.texgen_bake

native {
    // AKP1 stores top-down RGB thumbnails in original recipe order. Hash both
    // the uncompressed catalog and the pixels to reject stale or partial banks.
    fn startup_image(path: Slice<U8>) -> I32 {
        let mut t: AkTexGen = zero<AkTexGen>();
        if !ak_asset_has_extension(path,utf8_bytes(".aktfirst")) || os_file_size(path).status == 0 { return 2; }
        if !ak_tex_select(&mut t,0) || !ak_tex_render(&mut t,256) || t.width != 256 { return 3; }
        let mut out: Buffer<U8> = buffer<U8>(24+65536*4);
        write_le<U32>(&mut out,0,U32(0x31464b41));
        write_le<U32>(&mut out,4,U32(256));
        write_le<U64>(&mut out,8,t.browser.key);
        for i in 0..65536 { write_le<U32>(&mut out,24+4*i,t.image[i]); }
        let digest: U64 = ak_asset_hash(slice(&out,24,65536*4),U64(14695981039346656037));
        write_le<U64>(&mut out,16,digest);
        if !ak_tex_first_image(&mut t,&out) { return 4; }
        for i in 0..65536 { if t.image[i] != read_le<U32>(&out,24+4*i) { return 5; } }
        out[24] = out[24]^U8(1);
        if ak_tex_first_image(&mut t,&out) { return 6; }
        out[24] = out[24]^U8(1);
        t.browser.key = wrapping_add(t.browser.key,U64(1));
        if ak_tex_first_image(&mut t,&out) { return 7; }
        if os_file_write_atomic(path,slice(&out,0,len(&out))) != 0 { return 8; }
        os_console(utf8_bytes("First TEXGEN image, pixel parity and invalidation passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        if os_arg_count() == 2 {
            let cmd: Buffer<U8> = os_arg(0);
            let file: Buffer<U8> = os_arg(1);
            if ak_text_equal(slice(&cmd,0,len(&cmd)),utf8_bytes("--first")) { return startup_image(slice(&file,0,len(&file))); }
        }
        if os_arg_count() != 1 { os_console(utf8_bytes("Usage: texgenpreview TexGen.aktpreview\n"),true); return 2; }
        let path: Buffer<U8> = os_arg(0);
        let mut t: AkTexGen = zero<AkTexGen>();
        if !ak_asset_has_extension(slice(&path,0,len(&path)),utf8_bytes(".aktpreview")) || !ak_tex_catalog(&mut t) { return 3; }
        let count: USize = len(&t.entries);
        if count == 0 || count > 2048 { return 4; }
        let mut bank: Buffer<U8> = buffer<U8>(24+count*96*96*3);
        write_le<U32>(&mut bank,0,U32(0x31504b41));
        write_le<U32>(&mut bank,4,cast<U32>(count));
        write_le<U64>(&mut bank,8,ak_asset_hash(slice(&t.catalog,0,len(&t.catalog)),U64(14695981039346656037)));
        for i in 0..count {
            if !ak_tex_select(&mut t,i) || !ak_tex_render(&mut t,96) {
                let item: AkTexEntry = t.entries[i];
                os_console(slice(&t.catalog,item.start,item.name),true);
                return 5;
            }
            for y in 0..96 {
                for x in 0..96 {
                    let p: U32 = t.image[(95-y)*96+x];
                    let pos: USize = 24+((i*96+y)*96+x)*3;
                    bank[pos] = cast<U8>(p&255); bank[pos+1] = cast<U8>((p>>8)&255); bank[pos+2] = cast<U8>((p>>16)&255);
                }
            }
        }
        let hash: U64 = ak_asset_hash(slice(&bank,24,len(&bank)-24),U64(14695981039346656037));
        write_le<U64>(&mut bank,16,hash);
        if os_file_write_atomic(slice(&path,0,len(&path)),slice(&bank,0,len(&bank))) != 0 { return 6; }
        os_console(utf8_bytes("TEXGEN previews baked\n"),false);
        return 0;
    }
}
