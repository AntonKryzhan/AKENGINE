module ak.fsrpanel
import ak.editor.interaction

native {
    fn fsr_roundtrip(scene: &AkScene) -> Bool {
        let mut bytes: Buffer<U8> = zero<Buffer<U8>>();
        if ak_scene_encode(scene,&mut bytes) != 0 { return false; }
        let decoded: AkSceneLoad = ak_scene_parse(slice(&bytes,0,len(&bytes)));
        let p: AkPost = decoded.scene.world.post;
        return decoded.status == 0 && p.values[13] == scene.world.post.values[13] &&
            p.enabled == scene.world.post.enabled && p.film[13] == scene.world.post.film[13] &&
            ak_fsr_mode(p) == ak_fsr_mode(scene.world.post);
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let vp: AkRect = AkRect(281,114,920,530);
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1230,720) { return 2; }
        app.doc.live.scene.world.post = ak_post_defaults();
        if !ak_sky_click(&mut app,vp,vp.x+212,vp.y+19,1) || app.sky_page != 1 { return 3; }
        let cell: AkRect = ak_fx_cell(vp,6);
        if !ak_sky_click(&mut app,vp,cell.x+20,cell.y+8,1) || app.sky_page != 12 { return 4; }
        let ratios: Array<F32,6> = array<Array<F32,6>>(1.0,1.0,1.5,1.7,2.0,3.0);
        for i in 0..6 {
            let r: AkRect = ak_fsr_row(vp,i);
            let revision: U64 = app.doc.live.revision;
            if !ak_sky_click(&mut app,vp,r.x+32,r.y+10,1) { return 5; }
            ak_sky_draw(&mut canvas,&app,vp,0.0);
            let p: AkPost = app.doc.live.scene.world.post;
            if ak_fsr_mode(p) != i || abs(ak_fsr_scale(p)*ratios[i]-1.0) > 0.0001 { return 6; }
            if !fsr_roundtrip(&app.doc.live.scene) { return 7; }
            if i != 0 {
                if !ak_edit_history(&mut app.doc,false) || app.doc.live.revision != revision ||
                   ak_fsr_mode(app.doc.live.scene.world.post) != i-1 ||
                   !ak_edit_history(&mut app.doc,true) || ak_fsr_mode(app.doc.live.scene.world.post) != i { return 8; }
            }
        }
        app.sky_page = 6;
        let scale: AkRect = ak_fx_track(vp,5);
        if !ak_sky_click(&mut app,vp,scale.x+20,scale.y+5,1) || app.field_ != 0 { return 9; }
        if !ak_post_line(&mut app.doc,utf8_bytes("sharpen 0.65")) || !fsr_roundtrip(&app.doc.live.scene) ||
            !ak_fx_reset(&mut app,12) || ak_fsr_mode(app.doc.live.scene.world.post) != 0 ||
            app.doc.live.scene.world.post.film[13] != 0.0 { return 10; }
        if !ak_post_line(&mut app.doc,utf8_bytes("taa 0.911")) || ak_fsr_mode(app.doc.live.scene.world.post) != 1 ||
            !fsr_roundtrip(&app.doc.live.scene) || !ak_post_line(&mut app.doc,utf8_bytes("taa 0.97")) ||
            ak_post_line(&mut app.doc,utf8_bytes("taa 0.98")) || ak_post_line(&mut app.doc,utf8_bytes("fsr 2.5")) ||
            !ak_post_line(&mut app.doc,utf8_bytes("fsr 3")) || ak_fsr_mode(app.doc.live.scene.world.post) != 3 { return 11; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        p.enabled = false;
        if ak_fsr_mode(p) != 0 { return 12; }
        p.enabled = true;
        p.akari[7] = 2.0;
        if ak_fsr_mode(p) != 0 { return 13; }
        p.values[13] = 2.5;
        if ak_post_valid(p) { return 14; }
        let legacy: AkSettingsLoad = ak_settings_parse(utf8_bytes("AKSETTINGS 1\ngraphics.taa=2\n"));
        let duplicate: AkSettingsLoad = ak_settings_parse(utf8_bytes("AKSETTINGS 1\ngraphics.taa=2\ngraphics.fsr=3\n"));
        if legacy.status != 0 || duplicate.status != -13 ||
            ak_fsr_mode(ak_graphics_post(&legacy.value.graphics,ak_post_defaults())) != 1 { return 15; }
        let mut settings: AkProjectSettings = ak_settings_default();
        if !ak_graphics_assign(&mut settings.graphics,48,75) || ak_graphics_assign(&mut settings.graphics,42,8) { return 16; }
        for i in 0..8 {
            if !ak_graphics_assign(&mut settings.graphics,42,cast<U64>(i)) { return 17; }
            let text: Buffer<U8> = ak_settings_text(&settings);
            let loaded: AkSettingsLoad = ak_settings_parse(slice(&text,0,len(&text)));
            if loaded.status != 0 || loaded.value.graphics.values[42] != cast<U32>(i) { return 18; }
            let actual: AkPost = ak_graphics_post(&loaded.value.graphics,app.doc.live.scene.world.post);
            let mut expected: USize = 3;
            if i == 1 { expected = 0; }
            if i >= 3 { expected = i-2; }
            if ak_fsr_mode(actual) != expected || (i == 1 && actual.film[6] != 0.75) ||
               (i != 1 && actual.film[6] != 1.0) { return 19; }
        }
        os_console(utf8_bytes("AMD FSR panel, history, modes, scene round-trips and graphics profiles passed\n"),false);
        return 0;
    }
}
