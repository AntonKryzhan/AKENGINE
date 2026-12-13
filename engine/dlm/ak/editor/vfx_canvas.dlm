module ak.editor.vfx_canvas
import ak.editor.ai_canvas

native {
    fn ak_fx_tick(app: &mut AkEditor, now: U64) -> Bool {
        if app.media.panel != 5 || app.play.active || app.fx.paused || app.input.unfocused || app.field_ != 0 {
            app.fx.last = 0; return false;
        }
        let info: AkPreview = ak_view_preview(&app.doc);
        if info.span <= 0.0 { app.fx.last = 0; return false; }
        if app.fx.last == 0 { app.fx.last = now; return false; }
        let delta: U64 = saturating_sub(now,app.fx.last);
        if delta < 16666666 { return false; }
        app.fx.last = now;
        let time: F64 = app.doc.library.canvas_time+cast<F64>(delta)*0.000000001;
        let span: F64 = cast<F64>(info.span);
        app.doc.library.canvas_time = time-floor(time/span)*span;
        return true;
    }

    fn ak_fx_tool(vp: AkRect, i: USize) -> AkRect {
        let mut cols: USize = 6;
        if vp.w < 506 { cols = 3; }
        let w: I32 = (vp.w-10)/cast<I32>(cols);
        if i >= 6 {
            let width: I32 = (vp.w-10)/4;
            return AkRect(vp.x+7+cast<I32>(i-6)*width,vp.y+6+cast<I32>(6/cols)*31,width-4,27);
        }
        return AkRect(vp.x+7+cast<I32>(i%cols)*w,vp.y+6+cast<I32>(i/cols)*31,w-4,27);
    }
    fn ak_fx_graph(vp: AkRect) -> AkRect {
        let mut height: I32 = vp.h/5;
        if height > 148 { height = 148; }
        return AkRect(vp.x+34,vp.y+vp.h-height-48,vp.w-56,height);
    }
    fn ak_fx_time(vp: AkRect) -> AkRect { return AkRect(vp.x+90,vp.y+vp.h-34,vp.w-176,24); }
    fn ak_fx_channel(g: AkRect, i: USize) -> AkRect {
        return AkRect(g.x-25+cast<I32>(i)*72,g.y-38,68,26);
    }
    fn ak_fx_values(f: AkVfx, lane: USize) -> Array<F32,4> {
        let mut v: Array<F32,4> = array<Array<F32,4>>(1.0,1.0,1.0,1.0);
        if f.shape != 0 { for i in 0..4 { v[i] = f.curves[4*lane+i]; } }
        return v;
    }
    fn ak_fx_limit(values: Array<F32,4>) -> F32 {
        let mut top: F32 = 2.0;
        for i in 0..4 { while values[i] > top { top = top*2.0; } }
        return top;
    }
    fn ak_fx_drag(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, release: Bool) -> Unit {
        let drag: USize = app.fx.drag;
        if drag == 0 { return; }
        if release { app.fx.drag = 0; }
        let id: AkEntityId = app.doc.live.selected;
        if app.play.active || app.media.panel != 5 || app.doc.live.revision != app.fx.revision ||
            app.fx.id.index != id.index || app.fx.id.generation != id.generation || ak_ecs_row(&app.doc.live.scene.world,id) == 0 {
            app.fx.drag = 0; return;
        }
        if drag == 6 {
            app.view.yaw = ak_math_wrap_angle(app.fx.yaw-cast<F32>(x-app.fx.x)*0.3);
            app.view.pitch = ak_math_clamp(app.fx.pitch+cast<F32>(y-app.fx.y)*0.3,-89.9,89.9);
            return;
        }
        if drag == 5 {
            let time: AkRect = ak_fx_time(vp);
            let info: AkPreview = ak_view_preview(&app.doc);
            if time.w > 0 {
                let v: F32 = ak_math_saturate(cast<F32>(x-time.x)/cast<F32>(time.w));
                app.doc.library.canvas_time = cast<F64>(v)*cast<F64>(info.span);
            }
            return;
        }
        let g: AkRect = ak_fx_graph(vp);
        app.fx.value = ak_math_saturate(cast<F32>(g.y+g.h-y)/cast<F32>(g.h))*app.fx.ceiling;
        if release {
            let f: AkVfx = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].vfx;
            let mut values: Array<F32,4> = ak_fx_values(f,app.fx.lane);
            if values[drag-1] == app.fx.value { return; }
            values[drag-1] = app.fx.value;
            ak_fx_curve_set(&mut app.doc,app.fx.lane,values);
        }
    }

    fn ak_fx_toggle(doc: &mut AkDocument, field_: USize) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let at: USize = cast<USize>(doc.live.selected.index)-1;
        let f: AkVfx = doc.live.scene.world.entities[at].vfx;
        let mut n: U32 = 0;
        if field_ == 600 { n = f.shape%5+1; }
        else if field_ == 601 { n = 1-f.blend; }
        else if field_ == 602 { n = 1-f.cpu; }
        else if field_ == 630 { n = doc.live.scene.world.entities[at].decal.kind%3+1; }
        else if field_ == 650 { n = doc.live.scene.world.entities[at].trail.kind%2; }
        else { return false; }
        return ak_fx_set(doc,field_,utf8_bytes(ak_fx_choice(field_,n)));
    }

    fn ak_fx_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        if app.play.active || vp.w < 300 || vp.h < 268 { return; }
        let id: AkEntityId = app.doc.live.selected;
        let selected: Bool = ak_ecs_row(&app.doc.live.scene.world,id) != 0;
        let mut emitter: Bool = false; let mut decal: Bool = false; let mut trail: Bool = false;
        if selected {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            emitter = e.emitter.mode != 0; decal = e.decal.kind != 0; trail = e.trail.kind != 0;
        }
        let mut tools: USize = 6;
        if app.fx.tab == 0 { tools = 10; }
        for i in 0..tools {
            if !ak_rect_hit(ak_fx_tool(vp,i),x,y) { continue; }
            app.inspector = 0;
            if i < 3 { app.fx.tab = i; return; }
            if i == 3 {
                if app.fx.tab == 0 {
                    let mut command: U32 = 40;
                    if app.view.ortho { command = 39; }
                    if !ak_editor_command(app,command,utf8_bytes(""),true) { return; }
                    let preset: USize = app.fx.preset;
                    ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("vfx.preset"),utf8_bytes(ak_fx_preset_name(preset)));
                    app.doc.library.canvas_time = 0.65;
                } else if app.fx.tab == 1 {
                    if !ak_editor_command(app,1,utf8_bytes(""),true) { return; }
                    ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("decal.add"),utf8_bytes("Disc"));
                } else if selected {
                    ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("trail.add"),utf8_bytes("Alpha"));
                }
                return;
            }
            if i == 4 && selected {
                if app.fx.tab == 0 && emitter { ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("vfx.remove"),utf8_bytes("")); }
                if app.fx.tab == 1 {
                    if decal { ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("decal.remove"),utf8_bytes("")); }
                    else { ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("decal.add"),utf8_bytes("Disc")); }
                }
                if app.fx.tab == 2 && trail { ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("trail.remove"),utf8_bytes("")); }
                return;
            }
            if i == 5 { ak_view_frame(&mut app.view,&app.doc,true); return; }
            if i >= 6 && app.fx.tab == 0 && emitter {
                if ak_fx_command(&mut app.doc,&mut app.fx,utf8_bytes("vfx.preset"),utf8_bytes(ak_fx_preset_name(i-6))) {
                    app.doc.library.canvas_time = 0.65;
                }
            }
            return;
        }
        let g: AkRect = ak_fx_graph(vp);
        let mut bottom: I32 = vp.y+vp.h-32;
        if emitter && app.fx.tab == 0 { bottom = g.y-45; }
        if selected && !app.view.ortho && y >= ak_fx_tool(vp,tools-1).y+28 && y < bottom {
            app.fx.x = x; app.fx.y = y; app.fx.yaw = app.view.yaw; app.fx.pitch = app.view.pitch;
            app.fx.id = id; app.fx.revision = app.doc.live.revision; app.fx.drag = 6;
            return;
        }
        if !emitter || app.fx.tab != 0 { return; }
        for i in 0..3 {
            if ak_rect_hit(ak_fx_channel(g,i),x,y) { app.fx.lane = i; return; }
        }
        let time: AkRect = ak_fx_time(vp);
        if ak_rect_hit(AkRect(vp.x+8,time.y,74,24),x,y) { app.fx.paused = !app.fx.paused; return; }
        if ak_rect_hit(time,x,y) { app.fx.drag = 5; app.fx.paused = true; }
        else if ak_rect_hit(AkRect(g.x-9,g.y-9,g.w+18,g.h+18),x,y) {
            let f: AkVfx = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].vfx;
            app.fx.ceiling = ak_fx_limit(ak_fx_values(f,app.fx.lane));
            let u: F32 = ak_math_saturate(cast<F32>(x-g.x)/cast<F32>(g.w));
            app.fx.drag = 1+cast<USize>(floor(u*3.0+0.5));
        } else { return; }
        app.fx.id = id; app.fx.revision = app.doc.live.revision;
        ak_fx_drag(app,vp,x,y,false);
    }

    fn ak_fx_plot(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, f: AkVfx) -> Unit {
        let g: AkRect = ak_fx_graph(vp);
        let mut values: Array<F32,4> = ak_fx_values(f,app.fx.lane);
        let mut top: F32 = ak_fx_limit(values);
        if app.fx.drag > 0 && app.fx.drag < 5 {
            values[app.fx.drag-1] = app.fx.value; top = app.fx.ceiling;
        }
        let colors: Array<U32,3> = array<Array<U32,3>>(0xff62e3cd,0xff80b8ff,0xffffb95b);
        let color: U32 = colors[app.fx.lane];
        ak_rect(&mut canvas.frame,AkRect(vp.x,g.y-45,vp.w,g.h+93),0xff101924);
        for i in 0..3 { ak_ui_button(canvas,ak_fx_channel(g,i),ak_fx_lane(i),app.fx.lane == i,true); }
        if g.w >= 360 { ak_label(canvas,AkRect(g.x+208,g.y-38,g.w-205,26),"Over lifetime",0xff9caec2); }
        ak_rect(&mut canvas.frame,g,0xff152333);
        for i in 0..5 { ak_rect(&mut canvas.frame,AkRect(g.x,g.y+cast<I32>(i)*g.h/4,g.w,1),0xff30445b); }
        let label: Buffer<U8> = ak_ai_number(cast<USize>(top));
        ak_ui_text(canvas,AkRect(g.x-28,g.y-6,26,18),slice(&label,0,len(&label)),14,0xffa6bdd5);
        let mut prev_x: I32 = g.x; let mut prev_y: I32 = g.y;
        for i in 0..4 {
            let px: I32 = g.x+cast<I32>(i)*g.w/3; let py: I32 = g.y+g.h-cast<I32>(floor(values[i]/top*cast<F32>(g.h)+0.5));
            ak_rect(&mut canvas.frame,AkRect(px,g.y,1,g.h),0xff334e67);
            if i > 0 {
                for j in 0..2 {
                    ak_line(&mut canvas.frame,cast<F32>(prev_x),cast<F32>(prev_y)+cast<F32>(j),cast<F32>(px),cast<F32>(py)+cast<F32>(j),color);
                }
            }
            ak_rect(&mut canvas.frame,AkRect(px-5,py-5,11,11),color);
            ak_rect(&mut canvas.frame,AkRect(px-2,py-2,5,5),0xff102433);
            let num: Buffer<U8> = ak_property_decimal(cast<F64>(values[i]),true);
            let mut pos: I32 = px+8; if i == 3 { pos = px-54; }
            let mut line: I32 = py-22; if py < g.y+20 { line = py+6; }
            ak_ui_text(canvas,AkRect(pos,line,50,18),slice(&num,0,len(&num)),14,0xffe6f4ff);
            prev_x = px; prev_y = py;
        }
        let time: AkRect = ak_fx_time(vp);
        let info: AkPreview = ak_view_preview(&app.doc);
        let mut u: F32 = 0.0;
        if info.span > 0.0 { u = ak_math_saturate(cast<F32>(app.doc.library.canvas_time)/info.span); }
        ak_rect(&mut canvas.frame,AkRect(time.x,time.y+10,time.w,4),0xff354b61);
        ak_rect(&mut canvas.frame,AkRect(time.x,time.y+10,cast<I32>(floor(u*cast<F32>(time.w))),4),color);
        ak_rect(&mut canvas.frame,AkRect(time.x+cast<I32>(floor(u*cast<F32>(time.w)))-3,time.y+4,6,16),color);
        let seconds: Buffer<U8> = ak_property_decimal(app.doc.library.canvas_time,true);
        ak_ui_text(canvas,AkRect(time.x+time.w+10,time.y,72,24),slice(&seconds,0,len(&seconds)),15,0xffe6f4ff);
        if app.fx.paused { ak_ui_button(canvas,AkRect(vp.x+8,time.y,74,24),"Resume",true,!app.play.active); }
        else { ak_ui_button(canvas,AkRect(vp.x+8,time.y,74,24),"Pause",false,!app.play.active); }
    }

    fn ak_fx_draw(canvas: &mut AkCanvas, app: &mut AkEditor, vp: AkRect, target: &mut AkViewport) -> Bool {
        ak_rect(&mut canvas.frame,vp,0xff121d2b);
        if vp.w < 300 || vp.h < 268 {
            ak_label(canvas,vp,"Enlarge VFX panel",0xffa3bed8); return true;
        }
        let id: AkEntityId = app.doc.live.selected;
        let selected: Bool = ak_ecs_row(&app.doc.live.scene.world,id) != 0;
        let mut emitter: Bool = false; let mut decal: Bool = false; let mut trail: Bool = false;
        let mut f: AkVfx = zero<AkVfx>();
        if selected {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            emitter = e.emitter.mode != 0; decal = e.decal.kind != 0; trail = e.trail.kind != 0; f = e.vfx;
        }
        let edit: Bool = !app.play.active;
        let tabs: Array<Utf8,3> = array<Array<Utf8,3>>("Particles","Decals","Trails");
        for i in 0..3 { ak_ui_button(canvas,ak_fx_tool(vp,i),tabs[i],app.fx.tab == i,edit); }
        let mut top: I32 = ak_fx_tool(vp,6).y;
        let mut bottom: I32 = vp.y+vp.h-32;
        if app.fx.tab == 0 {
            ak_ui_button(canvas,ak_fx_tool(vp,3),"+ Emitter",false,edit);
            ak_ui_button(canvas,ak_fx_tool(vp,4),"Legacy",false,edit && f.shape != 0);
            for i in 0..4 {
                ak_ui_button(canvas,ak_fx_tool(vp,6+i),ak_fx_preset_name(i),false,edit && emitter);
            }
            top = top+32;
            if emitter {
                bottom = ak_fx_graph(vp).y-45;
                ak_fx_plot(canvas,app,vp,f);
            } else { ak_label(canvas,AkRect(vp.x+8,bottom,vp.w-16,30),"Select a particle system or add an emitter",0xffa4bdcf); }
        } else if app.fx.tab == 1 {
            ak_ui_button(canvas,ak_fx_tool(vp,3),"+ Decal",false,edit);
            if decal { ak_ui_button(canvas,ak_fx_tool(vp,4),"Remove",false,edit); }
            else { ak_ui_button(canvas,ak_fx_tool(vp,4),"Attach",false,edit && selected); }
            ak_label(canvas,AkRect(vp.x+8,bottom,vp.w-16,30),"Project along local -Y   /   Scale XZ sets size, Y sets depth",0xffa4bdcf);
        } else {
            ak_ui_button(canvas,ak_fx_tool(vp,3),"+ Trail",false,edit && selected && !trail);
            ak_ui_button(canvas,ak_fx_tool(vp,4),"Remove",false,edit && trail);
            ak_label(canvas,AkRect(vp.x+8,bottom,vp.w-16,30),"Attach to a moving object and press F5 to preview",0xffa4bdcf);
        }
        ak_ui_button(canvas,ak_fx_tool(vp,5),"Frame",false,edit && selected);
        if bottom <= top { return true; }
        let h: USize = cast<USize>(bottom-top); let w: USize = cast<USize>(vp.w);
        app.view.aspect = cast<F32>(w)/cast<F32>(h);
        if emitter && edit && app.fx.tab == 0 && (app.fx.focus.index != id.index || app.fx.focus.generation != id.generation) {
            app.fx.focus = id;
            let old: F64 = app.doc.library.canvas_time;
            let a: AkEmitter = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].emitter;
            let mut t: F32 = a.lifetime*0.45;
            if a.mode == 1 { t = a.lifetime; }
            app.doc.library.canvas_time = cast<F64>(ak_geo_max_scalar(0.0,t+a.delay));
            ak_view_frame(&mut app.view,&app.doc,true);
            app.doc.library.canvas_time = old;
        }
        let dragging: Bool = emitter && edit && app.fx.drag > 0 && app.fx.drag < 5;
        if dragging {
            let mut preview: AkVfx = f;
            if preview.shape == 0 { preview = ak_vfx_default(); }
            preview.curves[app.fx.lane*4+app.fx.drag-1] = app.fx.value;
            app.doc.live.scene.world.entities[cast<USize>(id.index)-1].vfx = preview;
        }
        let ok: Bool = ak_view_render(target,&*app,w,h);
        if dragging { app.doc.live.scene.world.entities[cast<USize>(id.index)-1].vfx = f; }
        if !ok { return false; }
        if ak_view_direct(&*target) { target.region = AkRect(vp.x,top,vp.w,bottom-top); }
        for y in 0..h {
            let dst: USize = (y+cast<USize>(top))*canvas.frame.width+cast<USize>(vp.x);
            for x in 0..w { canvas.frame.pixels[dst+x] = target.frame.pixels[y*w+x]; }
        }
        return true;
    }
}
