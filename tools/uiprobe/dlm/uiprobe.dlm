module ak.uiprobe
import ak.editor.studio

native {
    fn ui_line(app: &mut AkEditor, text: Utf8) -> Bool {
        let line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        return ak_editor_line(app,&line);
    }

    fn ui_layout(app: &mut AkEditor, w: USize, h: USize) -> Bool {
        return ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,w,h,app.doc.live.revision,true);
    }

    fn ui_key(app: &mut AkEditor, kind: U64, key: U64, mods: U32) -> Bool {
        let e: Array<U64,4> = array<Array<U64,4>>(kind,key,0,0);
        return ak_ui_key(&mut app.ui.hud,&mut app.play.game.host,&mut app.doc.live.scene.world,&e,mods);
    }

    fn ui_pointer(app: &mut AkEditor, kind: U64, x: I32, y: I32) -> Bool {
        return ak_ui_pointer(&mut app.ui.hud,&mut app.play.game.host,&mut app.doc.live.scene.world,kind,x,y,1);
    }

    fn probe_design(app: &mut AkEditor) -> I32 {
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        app.ui.open = true;
        let vp: AkRect = AkRect(0,0,900,620);
        let b: AkRect = ak_designer_tool(vp,3);
        ak_designer_press(app,vp,b.x+2,b.y+2);
        if len(&app.doc.live.scene.world.widgets) != 2 || app.doc.live.selected.index != 4 { return 2; }
        if !ui_line(app,"select Canvas") || !ui_line(app,"ui.set fit pixels") || !ui_line(app,"select Button") { return 3; }
        let screen: AkRect = ak_designer_screen(vp,0);
        let x: I32 = screen.x+screen.w/2; let y: I32 = screen.y+screen.h/2;
        let revision: U64 = app.doc.live.revision;
        ak_designer_press(app,vp,x,y);
        ak_designer_drag(app,x+24,y-12,false);
        if app.ui.drag.current.x != 24.0 || app.doc.live.scene.world.entities[3].widget.x != 0.0 { return 4; }
        ak_editor_cancel_drag(app);
        if app.doc.live.revision != revision || app.ui.drag.id.index != 0 { return 5; }
        ak_designer_press(app,vp,x,y);
        ak_designer_drag(app,x+16,y-12,true);
        if app.doc.live.scene.world.entities[3].widget.y != -12.0 { return 6; }
        ak_designer_press(app,vp,x+16+110,y-12+26);
        ak_designer_drag(app,x+16+130,y-12+36,true);
        let u: AkWidget = app.doc.live.scene.world.entities[3].widget;
        if u.w != 240.0 || u.h != 62.0 || u.x != 26.0 || u.y != -7.0 { return 7; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[3].widget.x != 16.0 { return 8; }
        if !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[3].widget.h != 62.0 { return 9; }
        if !ak_editor_begin_text(app,300) { return 10; }
        app.text = ak_text_copy(utf8_bytes("Играть"));
        if !ak_editor_commit_text(app) || !ak_edit_equal(&app.doc.live.scene.world.entities[3].caption,utf8_bytes("Играть")) { return 11; }
        if !ui_line(app,"ui.set preset bottom right") || !ui_line(app,"ui.set rect -10 -12 240 62") ||
            !ui_layout(app,1280,720) || app.ui.hud.boxes[4].rect.x != 1030 { return 12; }
        if !ui_layout(app,360,760) || app.ui.hud.boxes[4].rect.x != 110 || app.ui.hud.boxes[4].rect.y != 686 { return 13; }
        if !ui_line(app,"ui.set preset stretch") || !ui_layout(app,361,721) ||
            app.ui.hud.boxes[4].rect.w != 361 || app.ui.hud.boxes[4].rect.h != 721 { return 14; }
        if !ui_line(app,"ui.set preset center") || !ui_line(app,"ui.set rect 0 0 220 52") { return 15; }
        return 0;
    }

    fn probe_interaction(app: &mut AkEditor) -> I32 {
        if !ui_layout(app,800,600) || !ui_pointer(app,2,400,300) || !ui_pointer(app,3,200,300) ||
            app.ui.hud.events != 0 || app.ui.hud.capture != 0 { return 20; }
        if !ui_pointer(app,2,400,300) || !ui_pointer(app,3,400,300) || app.ui.hud.events != 1 { return 21; }
        if !ui_key(app,10,32,0) || !ui_key(app,11,32,0) || app.ui.hud.events != 2 { return 22; }
        if !ui_line(app,"ui.set enabled off") || !ui_layout(app,800,600) || app.ui.hud.focus != 0 { return 23; }
        if !ui_pointer(app,2,400,300) || app.ui.hud.capture != 0 { return 24; }
        if !ui_line(app,"ui.slider Volume") || !ui_line(app,"ui.set rect 0 60 220 26") ||
            !ui_line(app,"ui.set range 50 0 100 5") || !ui_line(app,"ui.input Name") ||
            !ui_line(app,"ui.set rect 0 120 220 52") || !ui_layout(app,800,600) { return 25; }
        if !ui_key(app,10,0x1ff09,0) || app.ui.hud.focus != 5 || !ui_key(app,10,0x1ff53,0) ||
            app.doc.live.scene.world.entities[4].widget.value != 55.0 { return 26; }
        if !ui_pointer(app,2,400,360) || !ui_pointer(app,4,910,600) || !ui_pointer(app,3,910,600) ||
            app.doc.live.scene.world.entities[4].widget.value != 100.0 { return 27; }
        if !ui_key(app,10,0x1ff09,0) || app.ui.hud.focus != 6 || !ui_key(app,5,0x416,0) ||
            !ui_key(app,5,0x1f642,0) || len(&app.doc.live.scene.world.entities[5].caption) != 6 { return 28; }
        if !ui_key(app,10,0x1ff08,0) || len(&app.doc.live.scene.world.entities[5].caption) != 2 { return 29; }
        if !ui_pointer(app,2,295,420) || !ui_pointer(app,4,500,420) || !ui_pointer(app,3,500,420) ||
            app.ui.hud.caret.at != 2 || app.ui.hud.caret.anchor != 0 || !ui_key(app,5,65,0) ||
            !ak_edit_equal(&app.doc.live.scene.world.entities[5].caption,utf8_bytes("A")) { return 30; }
        if !ui_key(app,10,0x1ff09,2) || app.ui.hud.focus != 5 || !ui_pointer(app,2,400,360) { return 31; }
        ui_key(app,12,0,0);
        if app.ui.hud.focus != 0 || app.ui.hud.capture != 0 { return 32; }
        ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library);
        let serial: U64 = app.ui.hud.layer.serial;
        if serial == 0 || !ui_layout(app,800,600) { return 33; }
        ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library);
        if app.ui.hud.layer.serial != serial { return 34; }
        if !ui_line(app,"select Canvas") || !ui_line(app,"ui.set visible off") || !ui_layout(app,800,600) ||
            ak_ui_pick(&app.ui.hud,&app.doc.live.scene.world,400,360,false) != 0 { return 35; }
        ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library);
        if app.ui.hud.layer.bounds.w != 0 || app.ui.hud.layer.pixels[360*800+400] != 0 { return 36; }
        return 0;
    }

    fn probe_flow(app: &mut AkEditor) -> I32 {
        if !ui_line(app,"ui.set visible on") || !ui_line(app,"ui.set flow row") ||
            !ui_line(app,"select Volume") || !ui_line(app,"ui.set weight 1") ||
            !ui_line(app,"select Name") || !ui_line(app,"ui.set weight 2") || !ui_layout(app,840,600) { return 40; }
        if app.ui.hud.boxes[4].rect.w != 220 || app.ui.hud.boxes[5].rect.w != 200 ||
            app.ui.hud.boxes[6].rect.w != 400 || app.ui.hud.boxes[6].rect.x != 440 { return 41; }
        if !ui_line(app,"select Canvas") || !ui_line(app,"ui.set flow grid") || !ui_layout(app,810,610) { return 42; }
        if app.ui.hud.boxes[6].rect.x != 0 || app.ui.hud.boxes[6].rect.y != 310 ||
            app.ui.hud.boxes[5].rect.w != 400 || app.ui.hud.boxes[5].rect.h != 300 { return 43; }
        if !ui_line(app,"ui.set flow column") || !ui_layout(app,810,672) ||
            app.ui.hud.boxes[5].rect.h != 200 || app.ui.hud.boxes[6].rect.h != 400 { return 44; }
        let before: U64 = app.doc.live.revision;
        if ui_line(app,"ui.set columns 0") || ui_line(app,"ui.set anchors 1 1 0 0") ||
            ui_line(app,"ui.set width 0") || ui_line(app,"ui.set receiver Missing") || app.doc.live.revision != before { return 45; }
        return 0;
    }

    fn probe_commits(app: &mut AkEditor) -> I32 {
        if !ui_line(app,"ui.set flow free") || !ui_line(app,"ui.panel Mask") || !ui_line(app,"ui.set rect 0 0 120 90") ||
            !ui_line(app,"ui.button Inside") || !ui_line(app,"ui.set rect 0 0 250 140") || !ui_layout(app,800,600) { return 50; }
        let id: AkEntityId = app.doc.live.selected;
        let key: USize = cast<USize>(id.index);
        if ak_ui_pick(&app.ui.hud,&app.doc.live.scene.world,400,300,false) != key ||
            ak_ui_pick(&app.ui.hud,&app.doc.live.scene.world,500,300,false) == key { return 51; }
        let handle_: AkScriptRef = ak_script_ref(id);
        let mut c: AkScriptContext = zero<AkScriptContext>();
        ak_ui_set_text(&mut c,handle_,utf8_bytes("123456789012345678901234567890123456789012345678901234567890123456789012"));
        if c.output.count != 8 || c.output.fault != 0 || !ak_script_output_valid(&app.doc.live.scene,&c.output) ||
            !ak_script_ui_apply(&mut app.doc.live.scene.world,&c.output) ||
            len(&app.doc.live.scene.world.entities[key-1].caption) != 72 { return 52; }
        ak_ui_set_number(&mut c,handle_,3.0);
        if c.output.fault == 0 { return 53; }
        c.output = zero<AkScriptOutput>();
        ak_ui_set_visible(&mut c,handle_,false);
        if !ak_script_ui_apply(&mut app.doc.live.scene.world,&c.output) || !ui_layout(app,800,600) ||
            ak_ui_pick(&app.ui.hud,&app.doc.live.scene.world,400,300,false) == key { return 54; }
        let revision: U64 = app.doc.live.scene.world.ui_revision;
        if !ak_script_ui_apply(&mut app.doc.live.scene.world,&c.output) || revision != app.doc.live.scene.world.ui_revision { return 55; }
        if !ak_ecs_destroy(&mut app.doc.live.scene.world,id) || ak_script_output_valid(&app.doc.live.scene,&c.output) ||
            !ui_layout(app,800,600) || ak_ui_live(&app.ui.hud,key) { return 56; }
        return 0;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let a: I32 = probe_design(&mut app);
        if a != 0 { return a; }
        let b: I32 = probe_interaction(&mut app);
        if b != 0 { return b; }
        let c: I32 = probe_flow(&mut app);
        if c != 0 { return c; }
        let d: I32 = probe_commits(&mut app);
        if d != 0 { return d; }
        os_console(utf8_bytes("Canvas layout, pointer capture, keyboard, UTF-8 selection, cache, inspector and undo passed\n"),false);
        return 0;
    }
}
