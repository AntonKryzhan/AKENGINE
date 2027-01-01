module ak.paintmapsprobe
import ak.editor.interaction

native {
    fn paintmaps_tga(path: Slice<U8>, width: USize, height: USize, rgb: U32) -> Bool {
        let mut tga: Buffer<U8> = buffer<U8>(18+width*height*3);
        tga[2] = 2; tga[12] = cast<U8>(width&255); tga[13] = cast<U8>(width>>8);
        tga[14] = cast<U8>(height&255); tga[15] = cast<U8>(height>>8);
        tga[16] = 24; tga[17] = 32;
        for i in 0..width*height {
            tga[18+i*3] = cast<U8>((rgb>>16)&255);
            tga[19+i*3] = cast<U8>((rgb>>8)&255);
            tga[20+i*3] = cast<U8>(rgb&255);
        }
        return os_file_write_atomic(path,slice(&tga,0,len(&tga))) == 0;
    }

    fn paintmaps_pointer(app: &mut AkEditor, layout: AkWorkspace, box_: AkRect, kind: U64, button: U64) -> Unit {
        let target: AkViewport = zero<AkViewport>();
        let event: Array<U64,4> = array<Array<U64,4>>(kind,cast<U64>(box_.x+box_.w/2),cast<U64>(box_.y+box_.h/2),button);
        ak_editor_pointer(app,layout,&target,&event);
    }

    fn paintmaps_click(app: &mut AkEditor, layout: AkWorkspace, box_: AkRect) -> Unit {
        paintmaps_pointer(app,layout,box_,2,1);
        paintmaps_pointer(app,layout,box_,3,1);
    }

    fn paintmaps_drop(app: &mut AkEditor, layout: AkWorkspace, box_: AkRect, key: USize) -> Bool {
        let mut drop_: AkDrop = zero<AkDrop>();
        drop_.kind = 1; drop_.active = true; drop_.key = key;
        drop_.guid = app.manifest.records[key-7].guid;
        drop_.x = box_.x+8; drop_.y = box_.y+6;
        let target: AkViewport = zero<AkViewport>();
        return ak_studio_place(app,layout,&target,drop_);
    }

    fn paintmaps_panel(app: &mut AkEditor, key: USize, bump: USize, mtl: USize, glow: USize) -> I32 {
        app.view = ak_view_default(); app.bindings = ak_input_defaults();
        let r: AkWorkspace = ak_workspace(1600,960);
        let vp: AkRect = r.viewport;
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        app.view.aspect = cast<F32>(vp.w)/cast<F32>(vp.h);
        let add: AkRect = ak_paint_header(vp,2);
        paintmaps_click(app,r,ak_land_tab(vp,1));
        let initial: U64 = app.doc.live.revision;
        paintmaps_click(app,r,add);
        if app.terrain.layer != 1 || app.terrain.paint_tab != 1 || app.doc.live.revision != initial ||
            !paintmaps_drop(app,r,ak_paint_row(vp,1),key) || app.terrain.paint_pending != 0 { return 21; }
        let mut p: AkRect = ak_paint_panel(&app.terrain,vp);
        if !paintmaps_drop(app,r,ak_paint_box(p,2,0,1),bump) || app.terrain.paint_map != 1 { return 22; }
        paintmaps_click(app,r,ak_paint_box(p,5,2,3));
        let at: USize = ak_layer_slot(&app.doc.live.scene.world.entities[slot].terrain,1);
        if at >= len(&app.doc.live.scene.world.entities[slot].terrain.layers) ||
            app.doc.live.scene.world.entities[slot].terrain.layers[at].repeats != 5 { return 23; }
        if !paintmaps_drop(app,r,add,mtl) || app.terrain.layer != 3 { return 24; }
        p = ak_paint_panel(&app.terrain,vp);
        paintmaps_click(app,r,ak_paint_box(p,4,0,1));
        app.browser.selected = glow+1;
        paintmaps_click(app,r,ak_paint_box(p,6,0,3));
        let index: USize = ak_layer_slot(&app.doc.live.scene.world.entities[slot].terrain,3);
        if index >= len(&app.doc.live.scene.world.entities[slot].terrain.layers) ||
            !ak_paint_map_set(&app.doc.live.scene.world.entities[slot].terrain.layers[index],3) { return 25; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,360,540) { return 26; }
        let panel: AkRect = AkRect(0,0,360,540);
        for mode in 0..4 {
            paintmaps_click(app,r,ak_paint_box(p,0,mode,4));
            if app.terrain.paint_tab != mode { return 27; }
            if mode == 3 {
                let values: Array<Utf8,3> = array<Array<Utf8,3>>("48","7","384");
                for j in 0..3 {
                    paintmaps_click(app,r,ak_paint_box(p,j+1,0,1));
                    if app.field_ != 785+j { return 41; }
                    app.text = ak_text_copy(utf8_bytes(values[j]));
                    if !ak_editor_commit_text(app) { return 42; }
                }
                if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.distant[3] != 16391 ||
                    !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[slot].terrain.distant[3] != 98311 ||
                    app.doc.live.scene.world.entities[slot].terrain.distant[1] != 0 ||
                    app.doc.live.scene.world.entities[slot].terrain.layers[index].repeats != 48 { return 43; }
                let b: AkMeshBinding = app.doc.library.bindings[slot];
                let atlas: USize = app.doc.library.materials[b.material].land_detail;
                if atlas == 0 || app.doc.library.textures[atlas].pixels[17] != 384 ||
                    (app.doc.library.textures[atlas].pixels[4]>>24) != 7 { return 44; }
                let near_: Array<Utf8,3> = array<Array<Utf8,3>>("4","300","75");
                for j in 0..3 {
                    paintmaps_click(app,r,ak_paint_box(p,j+4,0,1));
                    if app.field_ != 817+j { return 48; }
                    app.text = ak_text_copy(utf8_bytes(near_[j]));
                    if !ak_editor_commit_text(app) { return 49; }
                }
                let packed: U32 = ak_land_close_pack(4,300,75);
                if app.doc.library.textures[atlas].pixels[29] != packed ||
                    (app.doc.library.textures[atlas].pixels[4]>>24) != 135 ||
                    app.doc.library.textures[atlas].pixels[17] != 384 ||
                    app.doc.live.scene.world.entities[slot].terrain.close_tiling[1] != 0 ||
                    !ak_edit_history(&mut app.doc,false) || app.doc.library.textures[atlas].pixels[29] != ak_land_close_pack(4,300,50) ||
                    !ak_edit_history(&mut app.doc,true) || app.doc.library.textures[atlas].pixels[29] != packed { return 50; }
                if !ak_paint_scale(&mut app.doc,3,3,1) || app.doc.library.textures[atlas].pixels[29] != 0 ||
                    (app.doc.library.textures[atlas].pixels[4]>>24) != 7 || !ak_edit_history(&mut app.doc,false) ||
                    app.doc.live.scene.world.entities[slot].terrain.close_tiling[3] != packed { return 51; }
                if ak_paint_scale(&mut app.doc,3,3,0) || ak_paint_scale(&mut app.doc,3,3,65) ||
                    ak_paint_scale(&mut app.doc,3,4,49) || ak_paint_scale(&mut app.doc,3,4,301) ||
                    ak_paint_scale(&mut app.doc,3,5,0) || ak_paint_scale(&mut app.doc,3,5,301) { return 52; }
                let mut bytes: Buffer<U8> = buffer<U8>(0);
                if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return 45; }
                let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
                if parsed.status != 0 || !ak_paint_matches(&app.doc.live.scene.world.entities[slot].terrain,
                    &parsed.scene.world.entities[slot].terrain) { return 46; }
                if ak_paint_scale(&mut app.doc,3,0,0) || ak_paint_scale(&mut app.doc,3,1,65) ||
                    ak_paint_scale(&mut app.doc,3,2,0) || ak_paint_scale(&mut app.doc,3,2,65536) { return 47; }
            }
            ak_rect(&mut canvas.frame,panel,0xff111720);
            ak_land_draw(&mut canvas,&*app,panel);
            if os_arg_count() > 0 {
                let files: Array<Utf8,4> = array<Array<Utf8,4>>("Brush.bmp","Material.bmp","Limits.bmp","Tiling.bmp");
                if ak_raster_save(&canvas.frame,utf8_bytes(files[mode])) != 0 { return 28; }
            }
        }
        paintmaps_click(app,r,ak_paint_box(p,0,2,4));
        paintmaps_click(app,r,ak_paint_box(p,2,0,1));
        if app.field_ != 796 { return 29; }
        app.text = ak_text_copy(utf8_bytes("-12.5"));
        if !ak_editor_commit_text(app) || !app.terrain.paint_filter || app.terrain.paint_low != -12.5 { return 30; }
        paintmaps_click(app,r,ak_paint_row(vp,1));
        if app.terrain.paint_filter || app.terrain.paint_low != -32768.0 { return 31; }
        paintmaps_click(app,r,ak_paint_row(vp,3));
        if !app.terrain.paint_filter || app.terrain.paint_low != -12.5 { return 32; }
        paintmaps_click(app,r,ak_paint_box(p,7,0,3));
        let before: U64 = app.doc.live.revision;
        if app.terrain.paint_confirm != 1 { return 33; }
        paintmaps_click(app,r,ak_paint_box(p,7,2,3));
        if app.doc.live.revision != before || app.terrain.paint_confirm != 0 { return 34; }
        paintmaps_click(app,r,ak_paint_box(p,7,0,3));
        paintmaps_click(app,r,ak_paint_box(p,7,1,3));
        if app.doc.live.revision == before || len(&app.doc.live.scene.world.entities[slot].terrain.paint) != 1089 ||
            (app.doc.live.scene.world.entities[slot].terrain.paint[544]&0xff0000) != 0xff0000 { return 35; }
        paintmaps_click(app,r,ak_paint_box(p,7,1,3));
        paintmaps_click(app,r,ak_paint_box(p,7,1,3));
        if (app.doc.live.scene.world.entities[slot].terrain.paint[544]&0xff0000) != 0 { return 36; }
        paintmaps_click(app,r,ak_paint_box(p,7,2,3));
        paintmaps_click(app,r,ak_paint_box(p,7,1,3));
        if ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,3) ||
            app.doc.live.scene.world.entities[slot].terrain.close_tiling[3] != 0 ||
            app.doc.live.scene.world.entities[slot].terrain.distant[3] != 0 || !ak_edit_history(&mut app.doc,false) ||
            app.doc.live.scene.world.entities[slot].terrain.close_tiling[3] != ak_land_close_pack(4,300,75) ||
            app.doc.live.scene.world.entities[slot].terrain.distant[3] != 98311 ||
            !ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,3) { return 37; }
        ak_land_preset(&app.doc,&mut app.terrain);
        let old: U64 = app.doc.live.revision;
        for i in 0..9 { paintmaps_click(app,r,add); }
        let list: AkPaintList = ak_paint_list(&app.terrain,vp);
        if list.count != 12 || list.free != 12 || list.first == 0 || app.doc.live.revision != old { return 38; }
        paintmaps_pointer(app,r,ak_paint_row(vp,0),8,1);
        if app.terrain.paint_start >= list.first { return 39; }
        let small: AkRect = AkRect(0,0,360,365);
        let box_: AkRect = ak_paint_panel(&app.terrain,small);
        if box_.y+box_.h > small.h || ak_land_inside(&app.terrain,small,box_.x+8,box_.y+8) ||
            !ak_land_inside(&app.terrain,small,small.w-10,150) { return 40; }
        os_console(utf8_bytes("Layer UI, drops, PBR selection, limits, fill, clear, delete, paging and compact view passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        if os_make_directories(utf8_bytes("paintmaps/Assets")) != 0 ||
            !paintmaps_tga(utf8_bytes("paintmaps/Assets/Base.tga"),3,2,0x8d7c61) ||
            !paintmaps_tga(utf8_bytes("paintmaps/Assets/Bump.tga"),3,4,0xface88) ||
            !paintmaps_tga(utf8_bytes("paintmaps/Assets/Glow.tga"),128,128,0x564111) ||
            !paintmaps_tga(utf8_bytes("paintmaps/Assets/Orm.tga"),256,192,0x765432) ||
            os_file_write_atomic(utf8_bytes("paintmaps/Assets/Broken.png"),utf8_bytes("error")) != 0 ||
            os_file_write_atomic(utf8_bytes("paintmaps/Assets/Complete.mtl"),utf8_bytes("newmtl test\nKd 1.0 1.0 1.0\nmap_Kd Base.tga\n")) != 0 { return 13; }
        let mut app: AkEditor = zero<AkEditor>();
        app.doc.root = ak_text_copy(utf8_bytes("paintmaps/Assets"));
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),32.0,32,2.0,17) ||
            !ak_editor_index(&mut app,false) { return 1; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_land_preset(&app.doc,&mut app.terrain);
        app.land.open = true; app.terrain.page = 1; app.land.brush = 8;
        let key: USize = ak_browser_find(&app.manifest,utf8_bytes("Base.tga"));
        let orm: USize = ak_browser_find(&app.manifest,utf8_bytes("Orm.tga"));
        let glow: USize = ak_browser_find(&app.manifest,utf8_bytes("Glow.tga"));
        let bump: USize = ak_browser_find(&app.manifest,utf8_bytes("Bump.tga"));
        let mtl: USize = ak_browser_find(&app.manifest,utf8_bytes("Complete.mtl"));
        let invalid: USize = ak_browser_find(&app.manifest,utf8_bytes("Broken.png"));
        if key < 7 || orm < 7 || glow < 7 || bump < 7 || mtl < 7 || invalid < 7 { return 2; }
        if ak_paint_import(&mut app,bump,11,1) || ak_paint_import(&mut app,key,12,0) || ak_paint_import(&mut app,invalid,0,0) ||
            len(&app.doc.live.scene.world.entities[slot].terrain.layers) != 0 { return 3; }
        if !ak_paint_import(&mut app,key,11,0) || app.terrain.layer != 11 || app.terrain.revision != app.doc.live.revision ||
            app.doc.live.scene.world.entities[slot].terrain.layers[0].pixels[124] != 0x8d7c61 { return 4; }
        app.doc.live.scene.world.entities[slot].terrain.layers[0].mask[48] = 190;
        app.doc.live.scene.world.entities[slot].terrain.layers[0].repeats = 7;
        if !ak_paint_import(&mut app,orm,11,2) || !ak_paint_import(&mut app,glow,11,3) ||
            !ak_paint_import(&mut app,bump,11,1) || !ak_paint_import(&mut app,glow,11,0) { return 5; }
        {
            let l: &AkLandLayer = &app.doc.live.scene.world.entities[slot].terrain.layers[0];
            if len(&l.pbr) != 49152 || l.pbr[0] != 0xface88 || l.pbr[32767] != 0x765432 || l.pbr[49151] != 0x564111 ||
                l.pixels[0] != 0x564111 || l.repeats != 7 || l.mask[48] != 190 || l.channel != 11 { return 6; }
        }
        if !ak_paint_reset_map(&mut app,11,2) || ak_paint_map_set(&app.doc.live.scene.world.entities[slot].terrain.layers[0],2) ||
            app.doc.live.scene.world.entities[slot].terrain.layers[0].pbr[49151] != 0x564111 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[0].pbr[0] != 0xface88 { return 7; }
        if !ak_paint_reset_map(&mut app,11,1) || !ak_paint_reset_map(&mut app,11,3) ||
            len(&app.doc.live.scene.world.entities[slot].terrain.layers[0].pbr) != 0 { return 8; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.layers[0].pbr[49151] != 0x564111 ||
            !ak_edit_history(&mut app.doc,true) || len(&app.doc.live.scene.world.entities[slot].terrain.layers[0].pbr) != 0 { return 9; }
        if ak_paint_import(&mut app,mtl,11,1) || !ak_paint_import(&mut app,mtl,11,0) { return 10; }
        if app.doc.live.scene.world.entities[slot].terrain.layers[0].mask[48] != 190 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[0].pixels[0] != 0x8d7c61 { return 11; }
        if !ak_land_import(&mut app,key,0) || !ak_land_import(&mut app,glow,2) || !ak_paint_import(&mut app,bump,2,1) ||
            app.doc.live.scene.world.entities[slot].terrain.layers[2].pbr[0] != 0xface88 { return 12; }
        os_console(utf8_bytes("Terrain color, PBR, MTL, reset, reuse, history, masks and invalid input passed\n"),false);
        return paintmaps_panel(&mut app,key,bump,mtl,glow);
    }
}
