module ak.fx9panel
import ak.editor.interaction

native {
    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let vp: AkRect = AkRect(281,114,920,530);
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1230,720) { return 2; }
        app.doc.live.scene.world.post = ak_post_defaults();
        if !ak_sky_click(&mut app,vp,vp.x+212,vp.y+19,1) || app.sky_page != 1 { return 3; }
        let pages: Array<USize,4> = array<Array<USize,4>>(2,4,7,12);
        let rows: Array<USize,4> = array<Array<USize,4>>(2,0,5,6);
        let keys: Array<USize,4> = array<Array<USize,4>>(10,20,11,51);
        for i in 0..4 {
            let cell: AkRect = ak_fx_cell(vp,i+3);
            let revision: U64 = app.doc.live.revision;
            if !ak_sky_click(&mut app,vp,cell.x+20,cell.y+8,1) || app.sky_page != pages[i] ||
                app.doc.live.revision != revision { return 4; }
            let r: AkRect = ak_fx_track(vp,rows[i]);
            if !ak_sky_click(&mut app,vp,r.x+8,r.y+4,1) || app.field_ != 168+keys[i] { return 5; }
            ak_number_begin(&mut app,r.x+8);
            ak_number_slide(&mut app,r.x+r.w+50,false);
            ak_sky_draw(&mut canvas,&app,vp,0.0);
            if app.doc.live.revision != revision || !app.number.moved { return 6; }
            ak_number_slide(&mut app,r.x+r.w+50,true);
            let p: AkPost = app.doc.live.scene.world.post;
            if !p.enabled || app.doc.live.revision <= revision ||
               abs(ak_post_control_value(&app.doc,p,keys[i])-ak_post_bound(&app.doc,keys[i],1000.0)) > 0.0001 { return 7; }
            if !ak_edit_history(&mut app.doc,false) || app.doc.live.revision != revision ||
                !ak_edit_history(&mut app.doc,true) { return 8; }
        }
        if !ak_post_edit(&mut app.doc,10,0.0) || !ak_post_edit(&mut app.doc,20,0.7) ||
            app.doc.live.scene.world.post.values[10] != 1.0 { return 9; }
        let mut words: Buffer<U32> = buffer<U32>(6352);
        resize(&mut words,6352);
        words[6291] = 1;
        let mut clock: AkFilmClock = zero<AkFilmClock>();
        clock.valid = true;
        app.doc.live.scene.world.post.values[11] = 0.85;
        app.doc.live.scene.world.post.values[12] = 59.7;
        ak_vk_film_pack(&mut words,&app.doc.live.scene.world,&clock);
        if ((words[6291] >> 1) & 4095) != 3481 || ((words[6291] >> 13) & 32767) != 1910 { return 10; }
        let end: USize = len(&words);
        app.doc.live.scene.world.post.enabled = false;
        ak_vk_film_pack(&mut words,&app.doc.live.scene.world,&clock);
        if words[6291] != 1 || words[6324] != 0 || len(&words) != end { return 11; }
        os_console(utf8_bytes("FX9 panel, preview, undo/redo and fractional water controls passed\n"),false);
        return 0;
    }
}
