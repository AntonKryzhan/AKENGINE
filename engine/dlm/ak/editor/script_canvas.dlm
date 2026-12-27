module ak.editor.script_canvas
import ak.editor.sky_canvas
import ak.editor.arms

native {
    fn ak_component_button(vp: AkRect) -> AkRect {
        if vp.w < 846 { return AkRect(vp.x+8,vp.y+38,60,26); }
        return AkRect(vp.x+283,vp.y+7,60,26);
    }

    fn ak_query_button(vp: AkRect) -> AkRect {
        let r: AkRect = ak_component_button(vp);
        return AkRect(r.x+r.w+4,r.y,62,r.h);
    }

    fn ak_pool_button(vp: AkRect) -> AkRect {
        let r: AkRect = ak_query_button(vp);
        return AkRect(r.x+r.w+4,r.y,49,r.h);
    }

    fn ak_physics_button(vp: AkRect) -> AkRect {
        let r: AkRect = ak_pool_button(vp);
        return AkRect(r.x+r.w+4,r.y,60,r.h);
    }

    fn ak_module_button(vp: AkRect) -> AkRect {
        let r: AkRect = ak_physics_button(vp);
        return AkRect(r.x+r.w+4,r.y,80,r.h);
    }

    fn ak_choose_scripts(app: &mut AkEditor) -> Unit {
        if app.play.active { return; }
        let choice: AkFileChoice = ak_file_pick(app.native_window,utf8_bytes(""),false,6);
        if choice.error != 0 { ak_edit_fail(&mut app.doc,"Cannot open module picker",utf8_bytes(""),cast<I32>(choice.error)); }
        if len(&choice.path) != 0 && ak_file_trust_scripts(app.native_window,slice(&choice.path,0,len(&choice.path))) {
            app.play.scripts = move choice.path;
            app.notice = ak_edit_copy(&app.play.scripts);
        }
        ak_control_reset(&mut app.play.controls,&mut app.input);
    }

    fn ak_component_box(vp: AkRect) -> AkRect {
        let tab: AkRect = ak_component_button(vp);
        return AkRect(vp.x+8,tab.y+32,368,418);
    }

    fn ak_component_field(r: AkRect, key: USize) -> AkRect {
        if key >= 248 {
            let slot: I32 = cast<I32>(key-248);
            return AkRect(r.x+50+(slot%2)*176,r.y+100+(slot/2)*21,127,21);
        }
        if key == 231 { return AkRect(r.x+10,r.y+47,348,27); }
        if key == 232 { return AkRect(r.x+84,r.y+121,94,26); }
        if key == 233 { return AkRect(r.x+263,r.y+121,95,26); }
        if key == 242 { return AkRect(r.x+85,r.y+380,93,26); }
        if key == 243 { return AkRect(r.x+264,r.y+380,94,26); }
        let i: I32 = cast<I32>(key-234);
        return AkRect(r.x+47+(i%2)*176,r.y+161+(i/2)*33,135,27);
    }

    fn ak_component_text(canvas: &mut AkCanvas, r: AkRect, text: &Buffer<U8>, color: U32) -> Unit {
        ak_ui_text(canvas,r,slice(text,0,len(text)),15,color);
    }

    fn ak_component_value(app: &AkEditor, key: USize, compact: Bool) -> Buffer<U8> {
        let mut out: Buffer<U8> = buffer<U8>(0);
        if key >= 248 { return ak_property_decimal(app.play.game.host.instances[app.play.inspect].state[key-248],compact); }
        if key == 242 { ak_text_unsigned(&mut out,app.play.break_tick); }
        else if key == 243 {
            if app.play.break_event { ak_text_unsigned(&mut out,cast<U64>(app.play.break_code)); }
            else { ak_text_append(&mut out,utf8_bytes("off")); }
        } else if key > 231 && ak_component_count(&app.doc) > 0 {
            let at: USize = ak_component_slot(&app.doc,&app.play);
            let b: AkBehaviour = app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].behaviours[at];
            if key == 232 { ak_text_unsigned(&mut out,cast<U64>(b.channel)); }
            else if key == 233 { ak_text_unsigned(&mut out,cast<U64>(b.target.index)); }
            else { return ak_property_decimal(b.params[key-234],compact); }
        }
        return move out;
    }

    fn ak_component_header(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect, n: USize) -> Unit {
        ak_ui_button(canvas,AkRect(r.x+10,r.y+9,32,28),"<",false,n > 1);
        ak_ui_button(canvas,AkRect(r.x+326,r.y+9,32,28),">",false,n > 1);
        if n == 0 {
            if app.play.active { ak_label(canvas,AkRect(r.x+53,r.y+9,260,28),"No active DLM components",0xff9fbbd6); }
            else { ak_label(canvas,AkRect(r.x+53,r.y+9,260,28),"Game scripts   /   DLM",0xff9fbbd6); }
            return;
        }
        let mut id: AkEntityId = app.doc.live.selected;
        let mut at: USize = ak_component_slot(&app.doc,&app.play);
        let mut slot: USize = at;
        if app.play.active {
            at = app.play.inspect;
            if at >= n { return; }
            id = app.play.game.host.instances[at].id;
            slot = app.play.game.host.instances[at].slot;
        }
        let mut line: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut line,cast<U64>(at+1)); push(&mut line,U8(47)); ak_text_unsigned(&mut line,cast<U64>(n));
        ak_text_append(&mut line,utf8_bytes("    #")); ak_text_unsigned(&mut line,cast<U64>(id.index));
        if ak_ecs_row(&app.doc.live.scene.world,id) != 0 && slot < len(&app.doc.live.scene.world.entities[cast<USize>(id.index)-1].behaviours) {
            let b: AkBehaviour = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].behaviours[slot];
            ak_text_append(&mut line,utf8_bytes("    ")); ak_text_append(&mut line,slice(&b.name,0,b.length));
        } else { ak_text_append(&mut line,utf8_bytes("    Removed")); }
        ak_component_text(canvas,AkRect(r.x+53,r.y+9,268,28),&line,0xff85e5ce);
    }

    fn ak_component_editor(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect, n: USize) -> Unit {
        let selected: Bool = ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0;
        ak_ui_button(canvas,ak_component_field(r,231),"+   Attach component by name",false,selected && n < 32);
        if n == 0 {
            ak_label(canvas,AkRect(r.x+12,r.y+95,346,26),"Select an entity and enter a DLM class.",0xffc2d8ea);
            ak_label(canvas,AkRect(r.x+12,r.y+124,346,26),"Use the name before _start, _fixed or _event.",0xff9fbbd6);
        } else {
            let at: USize = ak_component_slot(&app.doc,&app.play);
            let b: AkBehaviour = app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].behaviours[at];
            let mut toggle: Utf8 = "Disabled";
            if b.enabled { toggle = "Enabled"; }
            ak_ui_button(canvas,AkRect(r.x+10,r.y+83,100,27),toggle,b.enabled,true);
            ak_ui_button(canvas,AkRect(r.x+116,r.y+83,58,27),"Up",false,at != 0);
            ak_ui_button(canvas,AkRect(r.x+180,r.y+83,68,27),"Down",false,at+1 < n);
            ak_ui_button(canvas,AkRect(r.x+254,r.y+83,104,27),"Remove",false,true);
            ak_label(canvas,AkRect(r.x+12,r.y+121,70,26),"Channel",0xffa9bfd5);
            ak_label(canvas,AkRect(r.x+190,r.y+121,72,26),"Target ID",0xffa9bfd5);
            for j in 0..8 {
                let box: AkRect = ak_component_field(r,234+j);
                let mut key: Buffer<U8> = ak_text_copy(utf8_bytes("P"));
                ak_text_unsigned(&mut key,cast<U64>(j));
                ak_component_text(canvas,AkRect(box.x-34,box.y,32,box.h),&key,0xffa9bfd5);
            }
        }
        if len(&app.play.scripts) == 0 {
            ak_label(canvas,AkRect(r.x+11,r.y+305,346,26),"Start editor with --scripts module.akdlm",0xffffbf84);
        } else {
            ak_component_text(canvas,AkRect(r.x+11,r.y+305,346,26),&app.play.scripts,0xff8cdfc8);
        }
        ak_label(canvas,AkRect(r.x+11,r.y+333,346,26),"F5   Play / pause        F6   Step        F7   Stop",0xffb5cbe0);
    }

    fn ak_component_stat(line: &mut Buffer<U8>, label: Utf8, value: U64) -> Unit {
        ak_text_append(line,utf8_bytes(label)); ak_text_unsigned(line,value);
    }

    fn ak_component_debug(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let h: &AkScriptHost = &app.play.game.host;
        let at: USize = app.play.inspect;
        let mut info: Buffer<U8> = buffer<U8>(0);
        ak_component_stat(&mut info,"Tick ",app.play.ticks);
        ak_component_stat(&mut info,"     Calls ",h.calls);
        ak_component_stat(&mut info,"     Events ",h.delivered);
        ak_component_text(canvas,AkRect(r.x+11,r.y+42,349,21),&info,0xffb5cbe0);
        resize(&mut info,0);
        if app.play.paused { ak_text_append(&mut info,utf8_bytes("Paused")); }
        else { ak_text_append(&mut info,utf8_bytes("Running")); }
        ak_component_stat(&mut info,"     Reloads ",h.reloads);
        ak_component_text(canvas,AkRect(r.x+11,r.y+65,237,26),&info,0xff85e5ce);
        ak_ui_button(canvas,AkRect(r.x+256,r.y+64,102,27),"Reload",false,at < len(&h.instances) && !app.play.invalid);
        if at >= len(&h.instances) { return; }
        for j in 0..16 {
            let x: I32 = r.x+11+cast<I32>(j%2)*176;
            let y: I32 = r.y+100+cast<I32>(j/2)*21;
            let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("S"));
            ak_text_unsigned(&mut name,cast<U64>(j));
            ak_component_text(canvas,AkRect(x,y,38,21),&name,0xff86a6c2);
            let value: Buffer<U8> = ak_property_decimal(h.instances[at].state[j],true);
            ak_component_text(canvas,AkRect(x+42,y,127,21),&value,0xffe6f4fa);
        }
        ak_rect(&mut canvas.frame,AkRect(r.x+10,r.y+273,348,1),0xff33485e);
        let mut shown: I32 = 0;
        let mut j: U64 = 0;
        let mut phase: U32 = h.instances[at].last_phase;
        let mut armed: U32 = 0;
        if h.break_instance == at { armed = h.break_phase; }
        if armed != 0 { phase = armed; }
        if h.hit == at+1 { phase = h.hit_phase; }
        if h.fault != 0 && h.failed == at { phase = h.phase; }
        let source: Buffer<U8> = ak_script_source(h,at,phase);
        resize(&mut info,0); ak_text_append(&mut info,utf8_bytes(ak_component_phase(phase)));
        ak_text_append(&mut info,utf8_bytes("    ")); ak_text_append(&mut info,slice(&source,0,len(&source)));
        ak_component_text(canvas,AkRect(r.x+11,r.y+278,345,21),&info,0xff85e5ce);
        while j < h.written && j < 64 && shown < 2 {
            let mark: AkScriptTrace = h.history[cast<USize>((h.written-1-j)%64)]; j = j+1;
            if mark.instance != at { continue; }
            resize(&mut info,0);
            ak_component_stat(&mut info,"t ",mark.tick);
            ak_text_append(&mut info,utf8_bytes("    ")); ak_text_append(&mut info,utf8_bytes(ak_component_phase(mark.phase)));
            ak_component_stat(&mut info,"    #",cast<U64>(mark.tag));
            ak_text_append(&mut info,utf8_bytes("    "));
            let sample: Buffer<U8> = ak_property_decimal(mark.value,true);
            ak_text_append(&mut info,slice(&sample,0,len(&sample)));
            ak_component_text(canvas,AkRect(r.x+11,r.y+299+shown*21,345,21),&info,0xff9bc5e8);
            shown = shown+1;
        }
        let area: AkRect = AkRect(r.x+11,r.y+343,346,24);
        if h.fault != 0 || h.reload_error != 0 {
            let mut code: I32 = h.reload_error;
            if h.fault != 0 { code = h.fault; }
            resize(&mut info,0);
            ak_text_signed(&mut info,cast<I64>(code));
            ak_text_append(&mut info,utf8_bytes("  ")); ak_text_append(&mut info,utf8_bytes(ak_script_reason(code)));
            if h.fault != 0 { ak_text_append(&mut info,utf8_bytes("  ")); ak_text_append(&mut info,utf8_bytes(ak_component_phase(h.phase))); }
            ak_component_text(canvas,area,&info,0xffff9881);
        } else if len(&h.diagnostics) != 0 { ak_component_text(canvas,area,&h.diagnostics,0xffffba85); }
        else {
            ak_ui_text(canvas,AkRect(area.x,area.y,82,24),utf8_bytes("Break on"),14,0xffb5cbe0);
            for k in 0..5 {
                let key: U32 = cast<U32>(k);
                let enabled: Bool = key == 0 || (h.instances[at].hooks & (U32(1) << key)) != 0;
                ak_ui_button(canvas,AkRect(r.x+88+cast<I32>(k)*55,area.y,52,24),ak_component_phase(key),armed == key,enabled);
            }
        }
    }

    fn ak_component_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if vp.w < 388 || vp.h < 490 || ((app.land.open || app.sky_panel) && !app.play.active && vp.w < 846) { return; }
        if !app.play.panel {
            ak_ui_button(canvas,ak_component_button(vp),"Systems",false,true);
            return;
        }
        ak_ui_button(canvas,ak_component_button(vp),"Scripts",app.play.panel && !app.query.open && !app.pools.open && !app.play.physics_panel.open && !app.health.open && !app.arms.open,true);
        ak_ui_button(canvas,ak_query_button(vp),"Queries",app.play.panel && app.query.open,true);
        ak_ui_button(canvas,ak_module_button(vp),"Module...",len(&app.play.scripts) != 0,!app.play.active);
        ak_ui_button(canvas,ak_physics_button(vp),"Physics",app.play.panel && app.play.physics_panel.open,true);
        ak_ui_button(canvas,ak_pool_button(vp),"Pools",app.play.panel && app.pools.open,true);
        if !app.play.panel { return; }
        let r: AkRect = ak_component_box(vp);
        ak_rect(&mut canvas.frame,r,0xff101b26);
        if app.arms.open { ak_arms_draw(canvas,app,r); return; }
        if app.health.open { ak_health_draw(canvas,app,r); return; }
        if app.play.physics_panel.open { ak_contacts_draw(canvas,app,r); return; }
        if app.pools.open { ak_pool_draw(canvas,app,r); return; }
        if app.query.open { ak_query_draw(canvas,app,r); return; }
        let mut n: USize = ak_component_count(&app.doc);
        if app.play.active { n = len(&app.play.game.host.instances); }
        ak_component_header(canvas,app,r,n);
        if app.play.active { ak_component_debug(canvas,app,r); }
        else { ak_component_editor(canvas,app,r,n); }
        ak_rect(&mut canvas.frame,AkRect(r.x+10,r.y+370,348,1),0xff33485e);
        ak_label(canvas,AkRect(r.x+10,r.y+380,74,26),"Break tick",0xffa9bfd5);
        ak_label(canvas,AkRect(r.x+187,r.y+380,75,26),"On event",0xffa9bfd5);
        for key in 232..244 {
            if key < 242 && (app.play.active || n == 0) { continue; }
            let box: AkRect = ak_component_field(r,key);
            let value: Buffer<U8> = ak_component_value(app,key,true);
            ak_rect(&mut canvas.frame,box,0xff213346);
            ak_component_text(canvas,AkRect(box.x+6,box.y,box.w-10,box.h),&value,0xffa4efda);
        }
    }

    fn ak_component_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        if vp.w < 388 || vp.h < 490 || ((app.land.open || app.sky_panel) && !app.play.active && vp.w < 846) { return false; }
        if button == 1 && ak_rect_hit(ak_module_button(vp),x,y) { ak_choose_scripts(app); return true; }
        if button == 1 && ak_rect_hit(ak_physics_button(vp),x,y) { ak_editor_physics_panel(app); return true; }
        if button == 1 && ak_rect_hit(ak_pool_button(vp),x,y) { ak_editor_pool_panel(app); return true; }
        let query: Bool = ak_rect_hit(ak_query_button(vp),x,y);
        if button == 1 && (query || ak_rect_hit(ak_component_button(vp),x,y)) {
            ak_editor_script_panel(app,query);
            return true;
        }
        if !app.play.panel { return false; }
        let r: AkRect = ak_component_box(vp);
        if !ak_rect_hit(r,x,y) {
            if !app.play.active && button == 1 && y < vp.y+38 && ak_rect_hit(vp,x,y) { app.play.panel = false; }
            return false;
        }
        if button != 1 { return true; }
        ak_editor_reset_message(app);
        if app.arms.open { ak_arms_click(app,r,x,y); return true; }
        if app.health.open { ak_health_click(app,r,x,y); return true; }
        if app.play.physics_panel.open { ak_contacts_click(app,r,x,y); return true; }
        if app.pools.open { ak_pool_click(app,r,x,y); return true; }
        if app.query.open { ak_query_click(app,r,x,y); return true; }
        let mut n: USize = ak_component_count(&app.doc);
        let mut at: USize = ak_component_slot(&app.doc,&app.play);
        if app.play.active { n = len(&app.play.game.host.instances); at = app.play.inspect; }
        if n > 1 && (ak_rect_hit(AkRect(r.x+10,r.y+9,32,28),x,y) || ak_rect_hit(AkRect(r.x+326,r.y+9,32,28),x,y)) {
            if x < r.x+50 { at = (at+n-1)%n; } else { at = (at+1)%n; }
            if app.play.active { app.play.inspect = at; } else { app.play.focus = at; }
            return true;
        }
        for key in 231..244 {
            if key < 242 && (app.play.active || (n == 0 && key != 231)) { continue; }
            if key == 231 && (n >= 32 || ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) == 0) { continue; }
            if !ak_rect_hit(ak_component_field(r,key),x,y) { continue; }
            if app.play.active { app.play.paused = true; }
            app.text = ak_component_value(&*app,key,false);
            app.caret = AkCaret(len(&app.text),0); app.field_ = key;
            return true;
        }
        if app.play.active {
            if ak_rect_hit(AkRect(r.x+256,r.y+64,102,27),x,y) { ak_component_refresh(&mut app.doc,&mut app.play,true); }
            if at >= n || app.play.invalid { return true; }
            for key in 248..264 {
                if !ak_rect_hit(ak_component_field(r,key),x,y) { continue; }
                app.play.paused = true;
                app.text = ak_component_value(&*app,key,false);
                app.caret = AkCaret(len(&app.text),0); app.field_ = key;
                return true;
            }
            if app.play.game.host.reload_error == 0 && len(&app.play.game.host.diagnostics) == 0 {
                for k in 0..5 {
                    if ak_rect_hit(AkRect(r.x+88+cast<I32>(k)*55,r.y+343,52,24),x,y) { ak_component_break(&mut app.play,cast<U32>(k)); }
                }
            }
        } else if n > 0 {
            if ak_rect_hit(AkRect(r.x+10,r.y+83,100,27),x,y) {
                let on: Bool = app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].behaviours[at].enabled;
                if on { ak_component_change(&mut app.doc,&mut app.play,247,utf8_bytes("0")); }
                else { ak_component_change(&mut app.doc,&mut app.play,247,utf8_bytes("1")); }
            } else if at > 0 && ak_rect_hit(AkRect(r.x+116,r.y+83,58,27),x,y) { ak_component_change(&mut app.doc,&mut app.play,245,utf8_bytes("")); }
            else if at+1 < n && ak_rect_hit(AkRect(r.x+180,r.y+83,68,27),x,y) { ak_component_change(&mut app.doc,&mut app.play,246,utf8_bytes("")); }
            else if ak_rect_hit(AkRect(r.x+254,r.y+83,104,27),x,y) { ak_component_change(&mut app.doc,&mut app.play,244,utf8_bytes("")); }
        }
        return true;
    }
}
