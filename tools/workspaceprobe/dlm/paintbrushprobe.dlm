module ak.paintbrushprobe
import ak.editor.interaction

native {
    fn paint_masks(t: &mut AkTerrain) -> I32 {
        if !ak_terrain_paint_sample(t,0,1,1.0,false) || !ak_terrain_paint_sample(t,0,2,0.5,false) ||
            !ak_terrain_paint_sample(t,0,11,0.4,false) || !ak_terrain_paint_sample(t,0,4,0.5,false) { return 11; }
        let packed: U32 = t.paint[0];
        let extra: U8 = t.layers[4].mask[0];
        if (packed&255) == 0 || (packed&65280) == 0 || extra == 0 || t.layers[11].mask[0] == 0 { return 12; }
        if !ak_terrain_paint_sample(t,0,11,1.0,true) || t.layers[11].mask[0] != 0 ||
            t.layers[4].mask[0] != extra || t.paint[0] != packed { return 13; }
        if !ak_terrain_paint_sample(t,0,2,1.0,true) || t.layers[4].mask[0] != extra ||
            t.paint[0] != (packed&255) || ak_terrain_paint_sample(t,0,2,1.0,true) { return 14; }
        if !ak_terrain_paint_sample(t,0,0,1.0,false) || t.paint[0] != 0 || t.layers[4].mask[0] != 0 { return 15; }
        return 0;
    }

    fn paint_dab(app: &mut AkEditor, slot: USize, channel: USize, erase: Bool) -> Bool {
        ak_land_abort(&mut app.terrain);
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.page = 1; app.terrain.layer = channel; app.terrain.erase = erase;
        app.terrain.values[0] = 4.0; app.terrain.values[1] = 1.0; app.terrain.values[2] = 1.0;
        app.terrain.stroke = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        ak_land_dab(&mut app.terrain,&app.doc.live.scene.world,8,AkVec3(0.0,4.0,0.0));
        return ak_land_finish_stroke(&mut app.doc,&app.terrain);
    }

    fn paint_roundtrip(app: &AkEditor, slot: USize) -> Bool {
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return false; }
        let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if parsed.status != 0 || slot >= len(&parsed.scene.world.entities) { return false; }
        let t: &AkTerrain = &parsed.scene.world.entities[slot].terrain;
        let src: &AkTerrain = &app.doc.live.scene.world.entities[slot].terrain;
        if !ak_paint_matches(src,t) || len(&src.paint) != len(&t.paint) { return false; }
        for i in 0..len(&src.paint) { if src.paint[i] != t.paint[i] { return false; } }
        for i in 0..len(&src.layers) {
            let at: USize = ak_layer_slot(t,src.layers[i].channel);
            if len(&src.layers[i].mask) != len(&t.layers[at].mask) { return false; }
            for j in 0..len(&src.layers[i].mask) { if src.layers[i].mask[j] != t.layers[at].mask[j] { return false; } }
        }
        return true;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) ||
            !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),32.0,32,0.0,17) { return 1; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        if paint_dab(&mut app,slot,3,false) || paint_dab(&mut app,slot,11,false) { return 2; }
        let mut legacy: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        if !ak_terrain_paint_sample(&mut legacy,0,3,0.8,false) || !ak_land_publish_paint(&mut app.doc,move legacy) ||
            !ak_paint_delete(&mut app.doc,3) || len(&app.doc.live.scene.world.entities[slot].terrain.paint) != 0 ||
            !ak_edit_history(&mut app.doc,false) || !ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,3) ||
            !ak_edit_history(&mut app.doc,true) { return 3; }
        let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        // A flat apron followed by a 45-degree ramp. Sample 544 is its centre.
        for i in 0..1089 { t.heights[i] = ak_geo_max_scalar(0.0,cast<F32>(i%33)-12.0); }
        for ch in 0..12 {
            let mut part: AkLandLayer = AkLandLayer(ch,buffer<U32>(16384),ch+1,buffer<U8>(0),buffer<U32>(0));
            for j in 0..16384 { part.pixels[j] = cast<U32>(ch+1)*100; }
            if ch >= 4 { resize(&mut part.mask,len(&t.heights)); }
            push(&mut t.layers,move part);
            if ch == 4 {
                t.layers[4].mask[0] = 123;
                if ak_terrain_paint_sample(&mut t,0,11,1.0,false) || t.layers[4].mask[0] != 123 { return 4; }
                t.layers[4].mask[0] = 0;
            }
        }
        let status: I32 = paint_masks(&mut t);
        if status != 0 { return status; }
        let mut neighbor: AkTerrain = ak_terrain_copy(&t);
        neighbor.layers[11].mask[0] = 130;
        if !ak_paint_matches(&t,&neighbor) { return 16; }
        neighbor.layers[11].pixels[16383] = 1;
        if ak_paint_matches(&t,&neighbor) || !ak_land_publish(&mut app.doc,move t) { return 17; }
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.page = 1; app.terrain.layer = 11; app.terrain.paint_filter = true;
        app.terrain.paint_low = 3.0; app.terrain.paint_high = 5.0;
        app.terrain.paint_min = 44.0; app.terrain.paint_max = 46.0;
        if !ak_paint_fill(&mut app.doc,&app.terrain,false) { return 20; }
        let rev: U64 = app.doc.live.revision;
        if ak_paint_fill(&mut app.doc,&app.terrain,false) || app.doc.live.revision != rev { return 21; }
        for i in 0..1089 {
            let mut want: U8 = 0;
            if i%33 >= 15 && i%33 <= 17 { want = 255; }
            if app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[i] != want { return 22; }
        }
        if !paint_dab(&mut app,slot,11,true) || app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[544] != 0 ||
            !paint_dab(&mut app,slot,11,false) || app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[544] != 255 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[546] != 0 { return 23; }
        app.terrain.layer = 1;
        app.terrain.paint_low = -32768.0; app.terrain.paint_high = 32768.0;
        app.terrain.paint_min = 0.0; app.terrain.paint_max = 1.0;
        if !ak_paint_fill(&mut app.doc,&app.terrain,false) ||
            app.doc.live.scene.world.entities[slot].terrain.paint[0] != 255 ||
            app.doc.live.scene.world.entities[slot].terrain.paint[544] != 0 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[544] != 255 { return 24; }
        if !paint_roundtrip(&app,slot) { return 25; }
        app.terrain.layer = 11;
        if !ak_paint_fill(&mut app.doc,&app.terrain,true) ||
            app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[544] != 0 ||
            app.doc.live.scene.world.entities[slot].terrain.paint[0] != 255 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.layers[11].mask[544] != 255 { return 26; }
        if !ak_paint_delete(&mut app.doc,1) || ak_paint_delete(&mut app.doc,1) || ak_paint_delete(&mut app.doc,12) ||
            ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,1) ||
            app.doc.live.scene.world.entities[slot].terrain.layers[10].channel != 11 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[10].mask[544] != 255 { return 27; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.paint[0] != 255 ||
            !ak_edit_history(&mut app.doc,true) || ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,1) ||
            !ak_paint_delete(&mut app.doc,11) || ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,11) ||
            !paint_roundtrip(&app,slot) { return 28; }
        let mut source: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        let at: USize = ak_layer_slot(&source,10);
        source.layers[at].mask[35] = 94;
        if !ak_land_publish_paint(&mut app.doc,move source) || !ak_land_neighbor(&mut app.doc,2) { return 29; }
        let right: USize = cast<USize>(app.doc.live.selected.index)-1;
        if right == slot || app.doc.live.scene.world.entities[right].terrain.layers[at].mask[63] != 94 ||
            app.doc.live.scene.world.entities[right].terrain.layers[at].mask[35] != 0 ||
            app.doc.live.scene.world.entities[slot].terrain.layers[at].mask[35] != 94 { return 30; }
        os_console(utf8_bytes("Terrain paint: 12 channels, filters, brush, erase, clear, delete, undo/redo, save/load and mirrored tiles passed\n"),false);
        return 0;
    }
}
