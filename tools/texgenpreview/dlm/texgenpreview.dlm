module ak.texgenpreview
import ak.editor.texgen_bake

native {
    // AKP1 stores top-down RGB thumbnails in original recipe order. Hash both
    // the uncompressed catalog and the pixels to reject stale or partial banks.
    fn main() -> I32 {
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
