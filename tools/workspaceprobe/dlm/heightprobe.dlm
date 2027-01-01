module ak.heightprobe
import ak.editor.land_height

native {
    fn main() -> I32 {
        // All 65,536 sample codes, including values separated by a single
        // low byte. The maximum tile also spans multiple DEFLATE blocks.
        let path: Slice<U8> = utf8_bytes("heightprobe-ramp.png");
        let mut source: AkTerrain = ak_terrain_generate(256,100.0,0.0,12);
        for i in 0..len(&source.heights) { source.heights[i] = cast<F32>(i%65536)-32768.0; }
        if ak_height_export(&source,path,0.0,128.0,true) != 0 { return 1; }
        let mut target: AkTerrain = ak_terrain_generate(256,19.0,0.0,9);
        resize(&mut target.paint,len(&target.heights)); target.paint[10] = 254;
        if ak_height_import(&mut target,path,0.0,128.0,true) != 0 { return 2; }
        if target.seed != 9 || target.paint[10] != 254 || target.span != 19.0 { return 3; }
        for i in 0..len(&target.heights) { if target.heights[i] != source.heights[i] { return 4; } }
        let mut file: OsRead = os_file_read(path,200000);
        if file.status != 0 || len(&file.bytes) < 100 || file.bytes[24] != 16 || file.bytes[25] != 0 { return 5; }
        let image: AkImage = ak_image_png(slice(&file.bytes,0,len(&file.bytes)));
        if !image.valid || image.width != 257 || image.height != 257 || (image.pixels[65535]&255) != 255 { return 6; }
        file.bytes[99] = file.bytes[99] ^ 1;
        let bad: Slice<U8> = utf8_bytes("heightprobe-damaged.png");
        if os_file_write_atomic(bad,slice(&file.bytes,0,len(&file.bytes))) != 0 ||
            ak_height_import(&mut target,bad,-1.0,1.0,true) != -4 { return 7; }
        for i in 0..len(&target.heights) { if target.heights[i] != source.heights[i] { return 8; } }

        let small: Slice<U8> = utf8_bytes("heightprobe-small.png");
        let mut input: AkTerrain = ak_terrain_generate(4,10.0,0.0,0);
        for i in 0..25 { input.heights[i] = -7.25; }
        if ak_height_export(&input,small,0.0,128.0,true) != 0 ||
            ak_height_import(&mut target,small,0.0,128.0,true) != 0 { return 9; }
        for i in 0..len(&target.heights) { if target.heights[i] != -7.25 { return 10; } }

        // Manual export clips black and white. Import can override the embedded
        // range. A 2x enlargement interpolates between the original vertices.
        for i in 0..25 { input.heights[i] = cast<F32>(i%5)-2.0; }
        let mut output: AkTerrain = ak_terrain_generate(8,21.0,0.0,0);
        if ak_height_export(&input,small,-1.0,1.0,false) != 0 ||
            ak_height_import(&mut output,small,0.0,8.0,false) != 0 { return 11; }
        if output.heights[0] != 0.0 || output.heights[8] != 8.0 ||
            abs(output.heights[3]-2.0) > 0.0001 || abs(output.heights[49]-4.0) > 0.0001 { return 12; }
        if ak_height_import(&mut output,small,1.0,1.0,false) != -2 ||
            ak_height_export(&input,small,3.0,1.0,false) != -2 || output.heights[8] != 8.0 { return 13; }
        if ak_height_import(&mut output,small,0.0,128.0,true) != 0 ||
            output.heights[0] != -1.0 || output.heights[80] != 1.0 { return 14; }
        if ak_height_import(&mut input,path,0.0,128.0,true) != 0 ||
            input.heights[0] != source.heights[0] || input.heights[24] != source.heights[66048] { return 15; }
        os_console(utf8_bytes("16-bit PNG, signed/flat ranges, clipping, resampling and damaged heightmaps passed\n"),false);
        return 0;
    }
}
