module ak.leafprobe
import ak.editor.interaction

native {
    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let vp: AkRect = AkRect(281,114,395,418);
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1024,720) { return 2; }
        app.doc.live.scene.world.weather = ak_weather_default();
        let mut legacy: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut legacy) != 0 ||
            ak_scene_read_header(slice(&legacy,0,len(&legacy))).version >= 43 { return 3; }
        let old: AkSceneLoad = ak_scene_parse_mode(slice(&legacy,0,len(&legacy)),true);
        if old.status != 0 || ak_leaf_custom(old.scene.world.weather) { return 4; }
        if !ak_sky_click(&mut app,vp,vp.x+141,vp.y+20,1) ||
            !ak_sky_click(&mut app,vp,vp.x+326,vp.y+54,1) || app.sky_volume != 3 { return 5; }
        ak_sky_draw(&mut canvas,&app,vp,0.0);
        for i in 0..4 {
            if ak_leaf_light(zero<AkWeather>(),i) != 1.0 { return 6; }
            let r: AkRect = ak_leaf_control(vp,i);
            let rev: U64 = app.doc.live.revision;
            if !ak_sky_click(&mut app,vp,r.x+35,r.y+4,1) || app.field_ != 955+i { return 7; }
            ak_number_begin(&mut app,r.x+35);
            ak_number_slide(&mut app,r.x+r.w-1,false);
            ak_sky_draw(&mut canvas,&app,vp,0.0);
            if !app.number.moved || app.doc.live.revision != rev { return 8; }
            ak_number_slide(&mut app,r.x+r.w-1,true);
            if ak_leaf_light(app.doc.live.scene.world.weather,i) != 2.0 || app.doc.live.revision != rev+1 ||
                !ak_edit_history(&mut app.doc,false) || ak_leaf_light(app.doc.live.scene.world.weather,i) != 1.0 ||
                !ak_edit_history(&mut app.doc,true) || ak_leaf_light(app.doc.live.scene.world.weather,i) != 2.0 { return 9; }
            if !ak_sky_click(&mut app,vp,r.x+r.w+16,r.y+3,1) || app.field_ != 955+i { return 10; }
            app.text = ak_text_copy(utf8_bytes("0.25"));
            if !ak_editor_commit_text(&mut app) || ak_leaf_light(app.doc.live.scene.world.weather,i) != 0.25 { return 11; }
        }
        if ak_weather_line(&mut app.doc,utf8_bytes("canopy_ao -0.01")) ||
            ak_weather_line(&mut app.doc,utf8_bytes("bounce 2.1")) ||
            !ak_weather_line(&mut app.doc,utf8_bytes("transmission 0")) ||
            !ak_weather_line(&mut app.doc,utf8_bytes("bark_lift 1.5")) { return 12; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 ||
            ak_scene_read_header(slice(&encoded,0,len(&encoded))).version != 43 { return 13; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&encoded,0,len(&encoded)),true);
        if loaded.status != 0 { return 14; }
        for i in 0..4 {
            if ak_leaf_light(loaded.scene.world.weather,i) != ak_leaf_light(app.doc.live.scene.world.weather,i) { return 15; }
        }
        ak_text_append(&mut encoded,utf8_bytes("leaflight 1 1 1 1\n"));
        let duplicate: AkSceneLoad = ak_scene_parse_mode(slice(&encoded,0,len(&encoded)),true);
        if duplicate.status == 0 { return 16; }
        let reset: AkRect = ak_volume_action(vp,4);
        if !ak_sky_click(&mut app,vp,reset.x+7,reset.y+7,1) || ak_leaf_custom(app.doc.live.scene.world.weather) ||
            ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 ||
            !ak_text_equal(slice(&legacy,0,len(&legacy)),slice(&encoded,0,len(&encoded))) { return 17; }
        if !ak_sky_click(&mut app,vp,vp.x+293,vp.y+54,1) || app.sky_volume != 1 { return 18; }
        os_console(utf8_bytes("TreeGen sliders, history, numeric entry, AKSCENE 43, validation and legacy reset passed\n"),false);
        return 0;
    }
}
