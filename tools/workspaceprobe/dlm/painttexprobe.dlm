module ak.painttexprobe
import ak.editor.interaction

native {
    fn painttex_files() -> Bool {
        if os_make_directories(utf8_bytes("painttex/Assets")) != 0 { return false; }
        let mut t: AkTexGen = zero<AkTexGen>();
        t.graph.seed = 31;
        t.graph.defaults = array<Array<F32,3>>(0.2,0.4,0.8);
        push(&mut t.graph.nodes,ak_tex_node(14));
        push(&mut t.graph.nodes,ak_tex_node(2));
        t.graph.outputs[0] = 1; t.graph.outputs[1] = 9; t.graph.outputs[5] = 1;
        if !ak_tex_file(&mut t,utf8_bytes("painttex/Assets/Ground.aktex"),true) { return false; }

        // The second graph carries a TextureInput and an explicit packed MRA.
        let mut src: AkImage = AkImage(2,2,buffer<U32>(4),true);
        src.pixels[0] = 0xff1560bc; src.pixels[1] = 0xff62b673;
        src.pixels[2] = 0xffac44d8; src.pixels[3] = 0xff8080fc;
        let mut node: AkTexNode = ak_tex_node(11);
        node.source = ak_tex_store(&mut t,&mut src);
        node.p[14] = 1.0; node.p[15] = 1.0;
        push(&mut t.graph.nodes,node);
        let mut mra: AkTexNode = ak_tex_node(0);
        mra.p[0] = 0.6; mra.p[1] = 0.2; mra.p[2] = 0.4;
        push(&mut t.graph.nodes,mra);
        t.graph.outputs[2] = 1; t.graph.outputs[5] = 17; t.graph.outputs[7] = 25;
        t.graph.tinted = true; t.graph.tint = array<Array<F32,3>>(0.25,1.0,0.5);
        return ak_tex_file(&mut t,utf8_bytes("painttex/Assets/Detail.aktex"),true) &&
            os_file_write_atomic(utf8_bytes("painttex/Assets/Invalid.aktex"),utf8_bytes("AKTEX 2 1")) == 0;
    }

    // Compare the direct transfer with TEXGEN's existing export and the image
    // importer. This catches a flipped Y axis or swapped AO and metallic bytes.
    fn painttex_matches(t: &mut AkTexGen, layer: &AkLandLayer, map_: USize) -> Bool {
        let channels: Array<USize,4> = array<Array<USize,4>>(0,2,7,5);
        t.channel = channels[map_];
        let out: Slice<U8> = utf8_bytes("painttex/Reference.tga");
        if !ak_tex_render(t,128) || !ak_tex_write(&*t,out,map_ == 2) { return false; }
        let bytes: OsRead = os_file_read(out,131072);
        if bytes.status != 0 { return false; }
        let image: AkImage = ak_image_tga(slice(&bytes.bytes,0,len(&bytes.bytes)));
        if !image.valid || len(&image.pixels) != 16384 || len(&layer.pixels) != 16384 || len(&layer.pbr) != 49152 { return false; }
        for i in 0..16384 {
            let mut actual: U32 = layer.pixels[i];
            if map_ != 0 { actual = layer.pbr[(map_-1)*16384+i]; }
            if actual != (image.pixels[i]&0xffffff) { return false; }
        }
        return true;
    }

    fn painttex_drop(app: &mut AkEditor, key: USize) -> Bool {
        let r: AkWorkspace = ak_workspace(1600,960);
        let add: AkRect = ak_paint_header(r.viewport,2);
        let mut drag: AkDrop = zero<AkDrop>();
        drag.kind = 1; drag.active = true; drag.key = key;
        drag.guid = app.manifest.records[key-7].guid;
        drag.x = add.x+8; drag.y = add.y+6;
        let target: AkViewport = zero<AkViewport>();
        return ak_studio_place(app,r,&target,drag);
    }

    fn painttex_preview(t: &AkTexGen, pixels: &Buffer<U32>) -> Bool {
        if t.channel != 6 || !t.preview_node || t.selected != 1 || !t.dirty ||
            t.width != 16 || len(&t.image) != 256 || len(&t.graph.nodes) != 3 { return false; }
        for i in 0..256 { if t.image[i] != (*pixels)[i] { return false; } }
        return true;
    }

    fn painttex_apply(app: &mut AkEditor, slot: USize, ground: &AkTerrain) -> I32 {
        ak_land_preset(&app.doc,&mut app.terrain);
        ak_paint_select(&mut app.terrain,11);
        if ak_paint_tex_target(&*app) != 12 { return 31; }
        app.play.active = true;
        if ak_paint_tex_target(&*app) != 0 { return 32; }
        app.play.active = false;
        let mut color: AkTexNode = ak_tex_node(0);
        color.p[0] = 0.8; color.p[1] = 0.2; color.p[2] = 0.4;
        push(&mut app.tex.graph.nodes,color);
        push(&mut app.tex.graph.nodes,ak_tex_node(14));
        push(&mut app.tex.graph.nodes,ak_tex_node(11));
        app.tex.graph.outputs[0] = 1; app.tex.graph.outputs[5] = 17;
        app.tex.preview_node = true; app.tex.selected = 1;
        if !ak_tex_render(&mut app.tex,16) { return 33; }
        let mut pixels: Buffer<U32> = buffer<U32>(256);
        for i in 0..256 { pixels[i] = app.tex.image[i]; }
        // The last output has a missing TextureInput. Earlier output renders
        // must not publish a partial material or take over the node preview.
        let rev: U64 = app.doc.live.revision;
        if ak_paint_tex_apply(app,0) || app.doc.live.revision != rev || !painttex_preview(&app.tex,&pixels) { return 34; }
        app.tex.graph.outputs[5] = 0;
        if !ak_paint_tex_apply(app,0) || !painttex_preview(&app.tex,&pixels) { return 35; }
        {
            let terrain: &AkTerrain = &app.doc.live.scene.world.entities[slot].terrain;
            let at: USize = ak_layer_slot(terrain,11);
            if at >= len(&terrain.layers) || terrain.layers[at].repeats != 38 || len(&terrain.layers[at].mask) != 1089 ||
                terrain.layers[at].mask[544] != 255 || len(&terrain.layers[at].pixels) != 16384 ||
                terrain.layers[at].pixels[0] != 0x6633cc || ak_paint_map_set(&terrain.layers[at],1) ||
                ak_paint_map_set(&terrain.layers[at],3) { return 36; }
        }
        let item: OsRead = os_file_read(utf8_bytes("painttex/Assets/Ground.aktex"),4194304);
        if item.status != 0 { return 37; }
        app.tex.catalog = move item.bytes;
        push(&mut app.tex.entries,AkTexEntry(0,0,0,len(&app.tex.catalog),2,0));
        if ak_paint_tex_apply(app,2) || !ak_paint_tex_apply(app,1) || !painttex_preview(&app.tex,&pixels) ||
            !ak_paint_matches(ground,&app.doc.live.scene.world.entities[slot].terrain) { return 38; }
        return 0;
    }

    fn main() -> I32 {
        if !painttex_files() { return 1; }
        let mut app: AkEditor = zero<AkEditor>();
        app.doc.root = ak_text_copy(utf8_bytes("painttex/Assets"));
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),32.0,32,2.0,17) ||
            !ak_editor_index(&mut app,false) { return 2; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let ground: USize = ak_browser_find(&app.manifest,utf8_bytes("Ground.aktex"));
        let detail: USize = ak_browser_find(&app.manifest,utf8_bytes("Detail.aktex"));
        let bad: USize = ak_browser_find(&app.manifest,utf8_bytes("Invalid.aktex"));
        let end_: USize = len(&app.manifest.records)+7;
        if ground < 7 || detail < 7 || bad < 7 || ground >= end_ || detail >= end_ || bad >= end_ { return 3; }
        app.view = ak_view_default(); app.bindings = ak_input_defaults();
        ak_land_preset(&app.doc,&mut app.terrain);
        app.land.open = true; app.terrain.page = 1; app.land.brush = 8;
        app.tex.dirty = true; app.tex.graph.seed = 141; app.tex.channel = 6;
        let rev: U64 = app.doc.live.revision;
        if painttex_drop(&mut app,bad) || ak_paint_import(&mut app,ground,11,1) || ak_land_import(&mut app,ground,12) ||
            app.doc.live.revision != rev || len(&app.doc.live.scene.world.entities[slot].terrain.layers) != 0 { return 4; }
        if !painttex_drop(&mut app,ground) || app.terrain.layer != 1 || app.terrain.revision != app.doc.live.revision { return 5; }
        let applied: U64 = app.doc.live.revision;
        if !ak_paint_import(&mut app,ground,1,0) || app.doc.live.revision != applied { return 39; }
        let mut t: AkTexGen = zero<AkTexGen>();
        if !ak_tex_file(&mut t,utf8_bytes("painttex/Assets/Ground.aktex"),false) { return 6; }
        {
            let tile: &AkTerrain = &app.doc.live.scene.world.entities[slot].terrain;
            if len(&tile.layers) != 1 || tile.layers[0].channel != 1 || tile.layers[0].repeats != 4 { return 7; }
            for i in 0..4 { if !painttex_matches(&mut t,&tile.layers[0],i) { return 8+cast<I32>(i); } }
            if tile.layers[0].pbr[16384] != 0x3366cc || tile.layers[0].pixels[0] == tile.layers[0].pixels[16256] { return 12; }
        }
        let layer: AkLandLayer = AkLandLayer(11,buffer<U32>(16384),38,buffer<U8>(0),buffer<U32>(0));
        if !ak_layer_replace(&mut app.doc,move layer) { return 13; }
        let mut painted: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        if !ak_terrain_paint_sample(&mut painted,544,11,1.0,false) || !ak_land_publish_paint(&mut app.doc,move painted) { return 14; }
        let cursor: USize = app.doc.cursor;
        if !ak_paint_import(&mut app,ground,11,0) || app.doc.cursor != cursor+1 { return 15; }
        let before: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        if len(&before.layers) != 2 || before.layers[1].channel != 11 || len(&before.layers[1].mask) != 1089 ||
            before.layers[1].mask[544] != 255 || before.layers[1].repeats != 38 || len(&before.layers[1].pbr) != 49152 ||
            !ak_tex_file(&mut t,utf8_bytes("painttex/Assets/Detail.aktex"),false) { return 16; }
        for i in 1..4 {
            if !ak_paint_import(&mut app,detail,11,i) || len(&app.doc.live.scene.world.entities[slot].terrain.layers) != 2 { return 17; }
            let l: &AkLandLayer = &app.doc.live.scene.world.entities[slot].terrain.layers[1];
            if l.repeats != 38 || len(&l.mask) != 1089 || l.mask[544] != 255 || !painttex_matches(&mut t,l,i) { return 18+cast<I32>(i); }
            for j in 0..16384 {
                if l.pixels[j] != before.layers[1].pixels[j] { return 22; }
                for k in 1..4 {
                    let at: USize = (k-1)*16384+j;
                    if k > i && l.pbr[at] != before.layers[1].pbr[at] { return 23; }
                }
            }
        }
        let after: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        if after.layers[1].pbr[16384] != 0x993366 || !app.tex.dirty || app.tex.graph.seed != 141 || app.tex.channel != 6 { return 24; }
        let committed: U64 = app.doc.live.revision;
        if ak_paint_import(&mut app,bad,11,0) || app.doc.live.revision != committed ||
            !ak_paint_matches(&after,&app.doc.live.scene.world.entities[slot].terrain) { return 25; }
        for i in 0..3 { if !ak_edit_history(&mut app.doc,false) { return 26; } }
        if !ak_paint_matches(&before,&app.doc.live.scene.world.entities[slot].terrain) { return 27; }
        for i in 0..3 { if !ak_edit_history(&mut app.doc,true) { return 28; } }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return 29; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if loaded.status != 0 || slot >= len(&loaded.scene.world.entities) ||
            !ak_paint_matches(&after,&loaded.scene.world.entities[slot].terrain) ||
            len(&loaded.scene.world.entities[slot].terrain.layers[1].mask) != 1089 ||
            loaded.scene.world.entities[slot].terrain.layers[1].mask[544] != 255 { return 30; }
        let result: I32 = painttex_apply(&mut app,slot,&before);
        if result != 0 { return result; }
        os_console(utf8_bytes("TEXGEN terrain drop, PBR pixels, map replacement, masks, repeats, history, scene reload, graph and library Apply passed\n"),false);
        return 0;
    }
}
