module ak.terrainhdprobe
import ak.editor.interaction

native {
    fn hd_source(side: USize, mark: U32) -> AkImage {
        let mut image: AkImage = AkImage(side,side,buffer<U32>(side*side),true);
        image.pixels[side*side-1] = mark;
        return move image;
    }

    fn hd_check_plane(linear: &Array<F32,256>, raw: Bool, normal: Bool) -> Bool {
        let side: USize = 128;
        let pitch: USize = 208;
        let mut src: Buffer<U32> = buffer<U32>(side*side);
        let mut ref_: AkImage = AkImage(side,side,buffer<U32>(side*side),true);
        for i in 0..side*side {
            src[i] = wrapping_mul(cast<U32>(i),U32(2654435761));
            ref_.pixels[i] = src[i] | U32(0xff000000);
        }
        let chain: AkTexture = ak_texture_build_semantic(move ref_,linear,raw,normal);
        let mut sheet: Buffer<U32> = buffer<U32>(pitch*160);
        let mut origin: USize = 5;
        ak_land_detail_plane(&mut sheet,pitch,origin,&src,0,side,linear,raw,normal);
        for i in 0..len(&chain.levels) {
            let mip: AkTextureLevel = chain.levels[i];
            let n: USize = mip.width;
            for y in 0..n+2 {
                let row: USize = mip.offset+((y+n-1)%n)*n;
                for x in 0..n+2 {
                    if sheet[origin+y*pitch+x] != chain.pixels[row+(x+n-1)%n] { return false; }
                }
            }
            if i == 0 { origin = origin+side+2; }
            else { origin = origin+(n+2)*pitch; }
        }
        return true;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),32.0,32,2.0,17) { return 1; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let color: AkImage = hd_source(512,0xff783459);
        let bump: AkImage = hd_source(256,0xffff8080);
        let old: AkImage = hd_source(128,0xff123456);
        if !ak_paint_layer_image(&mut app.doc,&color,0,0) || !ak_paint_layer_image(&mut app.doc,&bump,0,1) ||
            !ak_paint_layer_image(&mut app.doc,&old,1,0) { return 2; }
        let mut data: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut data) != 0 { return 3; }
        let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&data,0,len(&data)),true);
        if parsed.status != 0 || len(&parsed.scene.world.entities) <= slot { return 4; }
        let t: &AkTerrain = &parsed.scene.world.entities[slot].terrain;
        if len(&t.layers) != 2 || ak_land_hd_code(&t.layers[0]) != 137 || ak_land_hd_code(&t.layers[1]) != 0 ||
            t.layers[0].pixels[16384+512*512] != 0x783459 || t.layers[0].pixels[16384+512*512+256*256] != 0xff8080 { return 5; }
        let plan: AkLandSheet = ak_land_sheet(t,t);
        if !plan.valid || !plan.hd || plan.side[0] != 512 || plan.side[1] != 256 || plan.side[4] != 128 { return 6; }
        let mut atlas: AkTexture = ak_land_detail_atlas(t,t,zero<AkVec3>(),&app.doc.library.linear);
        if len(&atlas.pixels) != plan.pitch*plan.height || atlas.pixels[38] != bits(t.span) ||
            atlas.pixels[41] != 131072+65536+512 || atlas.pixels[43] != 256 ||
            atlas.pixels[plan.origin[0]] != 0xff783459 || atlas.pixels[plan.origin[1]] != 0xffff8080 { return 7; }
        let stamp: AkTexStamp = atlas.stamp;
        atlas.stamp = zero<AkTexStamp>();
        let checked: AkTexStamp = ak_texture_stamp(&atlas);
        if stamp.a != checked.a || stamp.b != checked.b { return 13; }
        if !hd_check_plane(&app.doc.library.linear,false,false) ||
            !hd_check_plane(&app.doc.library.linear,true,false) ||
            !hd_check_plane(&app.doc.library.linear,true,true) { return 14; }
        if !ak_paint_reset_map(&mut app,0,1) { return 8; }
        let l: &AkLandLayer = &app.doc.live.scene.world.entities[slot].terrain.layers[0];
        if ak_land_hd_code(l) != 9 || len(&l.pixels) != 16385+512*512 || l.pixels[16384+512*512] != 0x783459 { return 9; }
        if ak_land_hd_valid(13,true) || ak_land_hd_valid(128,false) || ak_land_hd_side(12,0) != 4096 { return 10; }
        let mut layer: AkLandLayer = AkLandLayer(0,buffer<U32>(16384),64,buffer<U8>(0),buffer<U32>(0));
        let full: AkImage = hd_source(4096,0xff123456);
        ak_paint_hd(&mut layer,0,&full);
        if !ak_land_pixels_valid(&layer) || ak_land_hd_code(&layer) != 12 ||
            layer.pixels[16384+4096*4096] != 0x123456 { return 11; }
        ak_paint_hd(&mut layer,0,&old);
        if !ak_land_pixels_valid(&layer) || len(&layer.pixels) != 16384 { return 12; }
        os_console(utf8_bytes("Terrain HD import, mixed atlas, wrap, reload and reset passed\n"),false);
        return 0;
    }
}
