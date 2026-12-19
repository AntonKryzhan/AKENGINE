module ak.editor.media_canvas
import ak.editor.designer

native {
    fn ak_mix_strip(vp: AkRect, i: USize) -> AkRect {
        let w: I32 = (vp.w-12)/6;
        return AkRect(vp.x+8+cast<I32>(i)*w,vp.y+46,w-4,vp.h-96);
    }
    fn ak_mix_rail(strip: AkRect) -> AkRect {
        return AkRect(strip.x+8,strip.y+60,strip.w-37,strip.h-112);
    }
    fn ak_mix_meter(canvas: &mut AkCanvas, r: AkRect, level: F32, peak: F32) -> Unit {
        ak_rect(&mut canvas.frame,r,0xff0a131c);
        let h: I32 = ak_ui_round(sqrt(ak_audio_clamp(level,0.0,1.0))*cast<F32>(r.h));
        let p: I32 = ak_ui_round(sqrt(ak_audio_clamp(peak,0.0,1.0))*cast<F32>(r.h-2));
        if h > 0 { ak_rect(&mut canvas.frame,AkRect(r.x,r.y+r.h-h,r.w,h),0xff39c59c); }
        let mut color: U32 = 0xff8ff8d8;
        if peak >= 0.9 { color = 0xffffb467; }
        if peak > 0.0 { ak_rect(&mut canvas.frame,AkRect(r.x,r.y+r.h-2-p,r.w,2),color); }
    }

    fn ak_mix_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let m: &AkMixer = &app.play.media.mixer;
        let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("AUDIO MIXER    /    48 kHz   Stereo"));
        if app.play.active {
            ak_text_append(&mut info,utf8_bytes("     Voices  ")); ak_text_unsigned(&mut info,cast<U64>(m.active));
            if m.output.status != 0 { ak_text_append(&mut info,utf8_bytes("     Device unavailable")); }
        }
        ak_ui_text(canvas,AkRect(vp.x+16,vp.y+4,vp.w-24,36),slice(&info,0,len(&info)),16,0xff8ce5d2);
        for i in 0..6 {
            let b: AkBus = ak_bus_resolve(app.doc.live.scene.world.buses[i]);
            let c: AkChannelState = m.strip[i];
            let r: AkRect = ak_mix_strip(vp,i);
            let rail: AkRect = ak_mix_rail(r);
            let selected: Bool = app.media.bus == i;
            ak_rect(&mut canvas.frame,r,0xff1a2939);
            ak_ui_button(canvas,AkRect(r.x,r.y,r.w,28),ak_bus_name(i),selected,true);
            let mut gain: F32 = b.gain;
            if selected && app.media.drag == 1 { gain = app.media.gain; }
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(gain),true);
            ak_ui_text(canvas,AkRect(r.x+9,r.y+29,r.w-12,24),slice(&text,0,len(&text)),15,0xffd5e7ee);
            let center: I32 = rail.x+rail.w/2;
            let y: I32 = rail.y+rail.h-ak_ui_round(sqrt(ak_audio_clamp(gain*0.5,0.0,1.0))*cast<F32>(rail.h));
            ak_rect(&mut canvas.frame,AkRect(center-2,rail.y,4,rail.h),0xff09131f);
            for j in 0..11 {
                let t: I32 = rail.y+cast<I32>(j)*rail.h/10;
                ak_rect(&mut canvas.frame,AkRect(rail.x,t,5,1),0xff5a7487);
            }
            let unity: I32 = rail.y+rail.h-ak_ui_round(0.707107*cast<F32>(rail.h));
            ak_rect(&mut canvas.frame,AkRect(rail.x,unity,rail.w,1),0xff57748f);
            ak_rect(&mut canvas.frame,AkRect(center-10,y-7,20,14),0xff91aabb);
            ak_rect(&mut canvas.frame,AkRect(center-10,y-1,20,2),0xff102636);
            ak_mix_meter(canvas,AkRect(r.x+r.w-24,rail.y,7,rail.h),c.rms.left,c.peak.left);
            ak_mix_meter(canvas,AkRect(r.x+r.w-14,rail.y,7,rail.h),c.rms.right,c.peak.right);
            let reduction: I32 = ak_ui_round(c.reduced*cast<F32>(r.w-10));
            if reduction > 0 { ak_rect(&mut canvas.frame,AkRect(r.x+5,r.y+r.h-41,reduction,3),0xffefa457); }
            ak_ui_button(canvas,AkRect(r.x+4,r.y+r.h-32,r.w/2-5,26),"M",(b.flags & 1) != 0,true);
            ak_ui_button(canvas,AkRect(r.x+r.w/2+1,r.y+r.h-32,r.w/2-5,26),"S",(b.flags & 2) != 0,i != 0);
        }
        let bottom: I32 = vp.y+vp.h-40;
        ak_ui_button(canvas,AkRect(vp.x+8,bottom,92,28),"Clip...",false,!app.play.active);
        ak_ui_button(canvas,AkRect(vp.x+105,bottom,94,28),"Remove",false,!app.play.active);
        ak_label(canvas,AkRect(vp.x+215,bottom,vp.w-220,28),"Drop a WAV on the selected object",0xff8da8bd);
    }

    fn ak_track_graph(vp: AkRect) -> AkRect { return AkRect(vp.x+18,vp.y+vp.h-113,vp.w-36,82); }
    fn ak_track_button(vp: AkRect, i: USize) -> AkRect {
        let unit: I32 = (vp.w-14)/8;
        return AkRect(vp.x+8+cast<I32>(i)*unit,vp.y+vp.h-175,unit-4,28);
    }
    fn ak_track_duration(world: &AkWorld) -> U64 {
        if world.sequence.duration == 0 { return 240000; }
        return world.sequence.duration;
    }
    fn ak_track_x(graph: AkRect, tick: U64, duration: U64) -> I32 {
        return graph.x+cast<I32>((tick*cast<U64>(graph.w)+duration/2)/duration);
    }

    fn ak_track_limits(keys: &Buffer<AkSequenceKey>, first: USize, last: USize) -> Array<F64,2> {
        let mut low: F64 = keys[first].value; let mut high: F64 = low;
        for i in first..last {
            if keys[i].value < low { low = keys[i].value; }
            if keys[i].value > high { high = keys[i].value; }
        }
        if low == high { low = low-1.0; high = high+1.0; }
        return array<Array<F64,2>>(low,high);
    }

    fn ak_track_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let g: AkRect = ak_track_graph(vp);
        let world: &AkWorld = &app.doc.live.scene.world;
        let duration: U64 = ak_track_duration(world);
        let lane: U32 = app.media.lane;
        let mut tick: U64 = app.media.tick;
        if app.play.active { tick = app.play.media.cursor; }
        if tick > duration { tick = duration; }
        let buttons: Array<Utf8,8> = array<Array<Utf8,8>>("< Track",ak_lane_name(lane),ak_curve_name(app.media.curve),"+ Key","Delete","Prev","Next","Loop");
        for i in 0..8 {
            let on: Bool = i == 1 || (i == 7 && (world.sequence.flags & 2) != 0);
            ak_ui_button(canvas,ak_track_button(vp,i),buttons[i],on,!app.play.active && (i != 2 || lane < 14));
        }
        ak_rect(&mut canvas.frame,g,0xff152333);
        for i in 0..11 {
            let x: I32 = g.x+g.w*cast<I32>(i)/10;
            ak_rect(&mut canvas.frame,AkRect(x,g.y,1,g.h),0xff2a4156);
            if i%2 == 0 {
                let t: Buffer<U8> = ak_property_decimal(cast<F64>(duration)*cast<F64>(i)/480000.0,true);
                ak_ui_text(canvas,AkRect(ak_ui_min(x-3,g.x+g.w-40),g.y+g.h+3,g.w/6,22),slice(&t,0,len(&t)),13,0xff93adc0);
            }
        }
        let mut status: Buffer<U8> = ak_text_copy(utf8_bytes("TIMELINE     "));
        let seconds: Buffer<U8> = ak_property_decimal(cast<F64>(tick)/48000.0,true);
        ak_text_append(&mut status,slice(&seconds,0,len(&seconds))); ak_text_append(&mut status,utf8_bytes(" s     /     "));
        if ak_ecs_row(world,app.doc.live.selected) != 0 {
            let e: &AkEntity = &world.entities[cast<USize>(app.doc.live.selected.index)-1];
            ak_text_append(&mut status,slice(&e.name,0,len(&e.name)));
            let first: USize = ak_key_lower(&e.keys,lane,0);
            let last: USize = ak_key_lower(&e.keys,lane+1,0);
            ak_text_append(&mut status,utf8_bytes("     Keys  ")); ak_text_unsigned(&mut status,cast<U64>(last-first));
            if lane == 5 && ak_sprite_opacity_track(e) { ak_text_append(&mut status,utf8_bytes("   Sprite alpha 0..1   + Key creates track")); }
            if last > first {
                let limits: Array<F64,2> = ak_track_limits(&e.keys,first,last);
                let low: F64 = limits[0]; let high: F64 = limits[1];
                let mut previous: F32 = 0.0;
                for i in 0..cast<USize>(g.w)+1 {
                    let t: U64 = duration*cast<U64>(i)/cast<U64>(g.w);
                    let value: F64 = ak_key_sample(&e.keys,lane,t,0.0);
                    let height: F32 = ak_audio_clamp(cast<F32>((value-low)/(high-low)),0.0,1.0);
                    let y: F32 = cast<F32>(g.y+g.h-8)-height*cast<F32>(g.h-16);
                    let x: F32 = cast<F32>(g.x)+cast<F32>(i);
                    if lane < 14 && i != 0 { ak_line(&mut canvas.frame,x-1.0,previous,x,y,0xff58d5b9); }
                    previous = y;
                }
                for i in first..last {
                    let k: AkSequenceKey = e.keys[i];
                    let x: I32 = ak_track_x(g,k.tick,duration);
                    let y: I32 = g.y+g.h-8-ak_ui_round(cast<F32>((k.value-low)/(high-low))*cast<F32>(g.h-16));
                    ak_rect(&mut canvas.frame,AkRect(x-4,y-4,9,9),0xffb8fff0);
                    if app.media.drag == 3 && k.tick == app.media.held.tick {
                        let head: I32 = ak_track_x(g,tick,duration);
                        ak_rect(&mut canvas.frame,AkRect(head-5,y-5,11,11),0xffffb868);
                    }
                }
            }
        } else { ak_text_append(&mut status,utf8_bytes("Select an object")); }
        ak_ui_text(canvas,AkRect(g.x,g.y-30,g.w,27),slice(&status,0,len(&status)),15,0xff91e8d7);
        let head: I32 = ak_track_x(g,tick,duration);
        ak_rect(&mut canvas.frame,AkRect(head-1,g.y,2,g.h),0xffffb868);
        ak_rect(&mut canvas.frame,AkRect(head-5,g.y,10,5),0xffffb868);
    }

    fn ak_track_preview(canvas: &mut AkCanvas, app: &mut AkEditor, vp: AkRect) -> Bool {
        let r: AkRect = AkRect(vp.x+8,vp.y+8,vp.w-16,vp.h-193);
        let world: &mut AkWorld = &mut app.doc.live.scene.world;
        resize(&mut app.media.originals,0);
        if !app.play.active {
            for i in 0..len(&world.widgets) {
                let slot: USize = cast<USize>(world.widgets[i])-1;
                let u: AkWidget = world.entities[slot].widget;
                push(&mut app.media.originals,u);
                world.entities[slot].widget = ak_widget_pose(&world.entities[slot].keys,app.media.tick,u);
            }
        }
        ak_rect(&mut canvas.frame,r,0xff1b2a3a);
        let ok: Bool = ak_ui_layout(&mut app.media.hud,&*world,cast<USize>(r.w),cast<USize>(r.h),app.doc.live.revision,app.play.active);
        if ok {
            ak_ui_paint(&mut app.media.hud,&*world,&app.doc.library);
            ak_ui_compose(&mut canvas.frame,&app.media.hud.layer,r.x,r.y);
        }
        for i in 0..len(&app.media.originals) { world.entities[cast<USize>(world.widgets[i])-1].widget = app.media.originals[i]; }
        return ok;
    }

    fn ak_media_draw(canvas: &mut AkCanvas, app: &mut AkEditor, vp: AkRect) -> Bool {
        ak_rect(&mut canvas.frame,vp,0xff0e1824);
        if vp.h < 275 || vp.w < 455 {
            ak_label(canvas,AkRect(vp.x+10,vp.y+8,vp.w-20,28),"Enlarge the viewport",0xff99b4c9); return true;
        }
        if app.media.panel == 1 { ak_mix_draw(canvas,&*app,vp); return true; }
        if !ak_track_preview(canvas,app,vp) { return false; }
        ak_track_draw(canvas,&*app,vp); return true;
    }

    fn ak_track_cursor(app: &mut AkEditor, tick: U64) -> Unit {
        app.media.tick = tick; app.media.hud.invalid = true;
        if ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) == 0 { return; }
        let keys: &Buffer<AkSequenceKey> = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].keys;
        let i: USize = ak_key_lower(keys,app.media.lane,tick);
        if i < len(keys) && keys[i].lane == app.media.lane && keys[i].tick == tick { app.media.curve = keys[i].curve; }
    }

    fn ak_media_drag(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, finish: Bool) -> Unit {
        if vp.h < 275 || vp.w < 455 { app.media.drag = 0; return; }
        if app.media.drag == 1 {
            let rail: AkRect = ak_mix_rail(ak_mix_strip(vp,app.media.bus));
            let t: F32 = ak_audio_clamp(cast<F32>(rail.y+rail.h-y)/cast<F32>(rail.h),0.0,1.0);
            let mut gain: F32 = floor(2000.0*t*t+0.5)/1000.0;
            if abs(gain-1.0) < 0.02 { gain = 1.0; }
            app.media.gain = gain;
            if app.play.active {
                let mut b: AkBus = ak_bus_resolve(app.doc.live.scene.world.buses[app.media.bus]);
                b.gain = gain; app.doc.live.scene.world.buses[app.media.bus] = b;
            } else if finish {
                let text: Buffer<U8> = ak_property_decimal(cast<F64>(gain),false);
                ak_media_set(&mut app.doc,&mut app.media,420,slice(&text,0,len(&text)));
            }
        } else if app.media.drag == 2 || app.media.drag == 3 {
            let g: AkRect = ak_track_graph(vp);
            let duration: U64 = ak_track_duration(&app.doc.live.scene.world);
            let pixel: U64 = cast<U64>(ak_ui_max(0,ak_ui_min(g.w,x-g.x)));
            let width: U64 = cast<U64>(g.w);
            let mut tick: U64 = (pixel*duration+width/2)/width;
            if ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 {
                let keys: &Buffer<AkSequenceKey> = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].keys;
                let k: USize = ak_key_lower(keys,app.media.lane,tick);
                if k < len(keys) && keys[k].lane == app.media.lane && keys[k].tick-tick <= duration*5/width { tick = keys[k].tick; }
                else if k != 0 && keys[k-1].lane == app.media.lane && tick-keys[k-1].tick <= duration*5/width { tick = keys[k-1].tick; }
            }
            if app.media.drag == 3 {
                if x >= app.media.anchor-3 && x <= app.media.anchor+3 { tick = app.media.held.tick; }
                app.media.tick = tick; app.media.hud.invalid = true;
                if finish && !ak_media_retime(&mut app.doc,&mut app.media) { app.media.tick = app.media.held.tick; }
            } else { ak_track_cursor(app,tick); }
            if app.play.active { ak_timeline_seek_to(&mut app.play.media,&mut app.doc.live.scene.world,tick,false); }
        }
        if finish { app.media.drag = 0; }
    }

    fn ak_track_press(app: &mut AkEditor, i: USize) -> Unit {
        let tick: U64 = app.media.tick;
        if i <= 1 {
            let mut lane: U32 = app.media.lane;
            for step in 0..16 {
                if i == 0 { lane = (lane+14)%16+1; } else { lane = lane%16+1; }
                if lane == 16 || app.doc.live.selected.index == 0 { break; }
                let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
                if lane >= 11 && len(&e.clip) != 0 { break; }
                if lane == 5 && ak_sprite_opacity_track(e) { break; }
                if lane <= 10 && (e.widget.kind > 1 || (e.widget.kind == 1 && lane > 4)) { break; }
            }
            app.media.lane = lane;
            if lane >= 14 { app.media.curve = 0; } else { app.media.curve = 1; }
            ak_track_cursor(app,tick);
        } else if i == 7 {
            ak_media_set(&mut app.doc,&mut app.media,432,utf8_bytes(""));
        } else if ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 {
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            let lane: U32 = app.media.lane;
            let mut k: AkSequenceKey = AkSequenceKey(lane,tick,app.media.curve,ak_media_default_key(&app.doc.live.scene.world.entities[slot],lane,tick));
            if i == 2 && lane < 14 {
                app.media.curve = (app.media.curve+1)%6; k.curve = app.media.curve;
                let j: USize = ak_key_lower(&app.doc.live.scene.world.entities[slot].keys,lane,tick);
                if j < len(&app.doc.live.scene.world.entities[slot].keys) &&
                    app.doc.live.scene.world.entities[slot].keys[j].lane == lane && app.doc.live.scene.world.entities[slot].keys[j].tick == tick {
                    ak_media_key(&mut app.doc,&mut app.media,k,false);
                }
            } else if i == 3 || i == 4 { ak_media_key(&mut app.doc,&mut app.media,k,i == 4); }
            else if i == 5 || i == 6 {
                let mut dest: U64 = tick;
                if i == 5 { dest = 0; } else { dest = ak_track_duration(&app.doc.live.scene.world); }
                for j in 0..len(&app.doc.live.scene.world.entities[slot].keys) {
                    let key: AkSequenceKey = app.doc.live.scene.world.entities[slot].keys[j];
                    if key.lane != lane { continue; }
                    if i == 5 && key.tick < tick { dest = key.tick; }
                    if i == 6 && key.tick > tick { dest = key.tick; break; }
                }
                ak_track_cursor(app,dest);
            }
        }
    }

    fn ak_track_grab(app: &mut AkEditor, g: AkRect, x: I32, y: I32) -> Unit {
        let world: &AkWorld = &app.doc.live.scene.world;
        if app.play.active || ak_ecs_row(world,app.doc.live.selected) == 0 { return; }
        let keys: &Buffer<AkSequenceKey> = &world.entities[cast<USize>(app.doc.live.selected.index)-1].keys;
        let lane: U32 = app.media.lane; let tick: U64 = app.media.tick;
        let k: USize = ak_key_lower(keys,lane,tick);
        if k == len(keys) || keys[k].lane != lane || keys[k].tick != tick { return; }
        let limits: Array<F64,2> = ak_track_limits(keys,ak_key_lower(keys,lane,0),ak_key_lower(keys,lane+1,0));
        let py: I32 = g.y+g.h-8-ak_ui_round(cast<F32>((keys[k].value-limits[0])/(limits[1]-limits[0]))*cast<F32>(g.h-16));
        if y < py-6 || y > py+6 { return; }
        app.media.held = keys[k]; app.media.anchor = x; app.media.entity = app.doc.live.selected;
        app.media.revision = app.doc.live.revision; app.media.drag = 3;
    }

    fn ak_media_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        if vp.h < 275 || vp.w < 455 { return; }
        ak_editor_reset_message(app);
        if app.media.panel == 2 {
            let g: AkRect = ak_track_graph(vp);
            if ak_rect_hit(AkRect(g.x-5,g.y,g.w+11,g.h),x,y) && (!app.play.active || app.doc.live.scene.world.sequence.duration != 0) {
                app.media.drag = 2;
                ak_media_drag(app,vp,x,y,false);
                ak_track_grab(app,g,x,y);
            } else if !app.play.active {
                for i in 0..8 { if ak_rect_hit(ak_track_button(vp,i),x,y) { ak_track_press(app,i); return; } }
            }
            return;
        }
        if !app.play.active && y >= vp.y+vp.h-40 && y < vp.y+vp.h-12 {
            if x >= vp.x+8 && x < vp.x+100 { ak_editor_begin_text(app,400); }
            if x >= vp.x+105 && x < vp.x+199 { ak_media_set(&mut app.doc,&mut app.media,417,utf8_bytes("")); }
            return;
        }
        for i in 0..6 {
            let r: AkRect = ak_mix_strip(vp,i);
            if !ak_rect_hit(r,x,y) { continue; }
            app.media.bus = i; app.inspector = 0;
            if y >= r.y+r.h-32 && y < r.y+r.h-6 {
                let mut f: USize = 427;
                if x >= r.x+r.w/2 { if i == 0 { return; } f = 428; }
                if app.play.active {
                    let mut b: AkBus = ak_bus_resolve(app.doc.live.scene.world.buses[i]);
                    b.flags = ak_media_flags(b.flags,f-427,utf8_bytes(""));
                    app.doc.live.scene.world.buses[i] = b;
                } else { ak_media_set(&mut app.doc,&mut app.media,f,utf8_bytes("")); }
            } else if ak_rect_hit(ak_mix_rail(r),x,y) {
                app.media.drag = 1;
                ak_media_drag(app,vp,x,y,false);
            }
            return;
        }
    }
}
