module ak.ui_events
import ak.ui_paint
import ak.script_runtime

native {
    fn ak_ui_message(hud: &mut AkHud, host: &mut AkScriptHost, world: &AkWorld, key: USize,
                     kind: U32, detail: U32, x: I32, y: I32) -> Unit {
        if key == 0 || key > len(&world.entities) { return; }
        let e: &AkEntity = &world.entities[key-1];
        if kind == 6 && (e.widget.flags & 32) == 0 { return; }
        let mut msg: AkMessage = zero<AkMessage>();
        msg.kind = kind; msg.code = e.widget.code; msg.age = detail; msg.channel = e.widget.channel;
        msg.source = AkScriptRef(cast<U32>(key),world.slots[key-1].generation);
        msg.point = AkVec3(cast<F32>(x),cast<F32>(y),0.0);
        msg.value = cast<F64>(e.widget.value);
        if e.widget.kind == 4 { msg.value = 1.0; }
        if e.widget.kind == 8 {
            msg.value = cast<F64>(len(&e.caption));
            if kind == 5 && len(&e.caption) != 0 {
                let v: F64 = parse_decimal_f64(slice(&e.caption,0,len(&e.caption)));
                if is_finite(v) { msg.value = v; }
            }
        }
        if kind == 5 { hud.events = wrapping_add(hud.events,U64(1)); hud.last_code = msg.code; }
        if len(&host.instances) == 0 { return; }
        if !ak_script_send(host,ak_script_ref(e.receiver),msg) {
            hud.dropped = wrapping_add(hud.dropped,U64(1));
            ak_script_fault(host,0,4,-28);
        }
    }

    fn ak_ui_focus(hud: &mut AkHud, host: &mut AkScriptHost, world: &AkWorld, key: USize) -> Unit {
        if hud.focus == key { return; }
        let prev: USize = hud.focus;
        hud.focus = key; hud.held = 0; hud.dirty = true;
        if prev != 0 { ak_ui_message(hud,host,world,prev,6,6,0,0); }
        if key != 0 {
            let at: USize = len(&world.entities[key-1].caption);
            hud.caret = AkCaret(at,at);
            ak_ui_message(hud,host,world,key,6,5,0,0);
        }
    }

    fn ak_ui_tab(hud: &mut AkHud, host: &mut AkScriptHost, world: &AkWorld, reverse: Bool) -> Bool {
        let n: USize = len(&world.widgets);
        let mut at: USize = 0;
        for i in 0..n {
            if cast<USize>(world.widgets[i]) == hud.focus {
                at = (i+1)%n;
                if reverse { at = i; }
                break;
            }
        }
        for i in 0..n {
            let mut j: USize = (at+i)%n;
            if reverse { j = (at+n-1-i)%n; }
            let key: USize = cast<USize>(world.widgets[j]);
            if !ak_ui_live(&*hud,key) || !ak_widget_interactive(world.entities[key-1].widget.kind) { continue; }
            let area: AkRect = ak_ui_clip(hud.boxes[key].rect,hud.boxes[key].clip);
            if area.w == 0 || area.h == 0 { continue; }
            ak_ui_focus(hud,host,world,key);
            return true;
        }
        return false;
    }

    fn ak_ui_activate(hud: &mut AkHud, host: &mut AkScriptHost, world: &mut AkWorld, key: USize, x: I32, y: I32) -> Bool {
        if !ak_ui_live(&*hud,key) { return false; }
        let u: AkWidget = world.entities[key-1].widget;
        if !ak_widget_interactive(u.kind) { return false; }
        if u.kind == 5 {
            let mut value: F32 = u.low;
            if u.value < (u.high+u.low)*0.5 { value = u.high; }
            world.entities[key-1].widget.value = value;
            hud.dirty = true;
        }
        ak_ui_message(hud,host,&*world,key,5,0,x,y);
        return true;
    }

    fn ak_ui_slide(hud: &mut AkHud, host: &mut AkScriptHost, world: &mut AkWorld, key: USize, x: I32, delta: I32) -> Unit {
        let u: AkWidget = world.entities[key-1].widget;
        let r: AkRect = hud.boxes[key].rect;
        let thumb: I32 = ak_ui_min(r.w,r.h);
        let t: F32 = ak_math_saturate((cast<F32>(x-r.x)-0.5*cast<F32>(thumb))/cast<F32>(ak_ui_max(1,r.w-thumb)));
        let mut value: F32 = u.low+(u.high-u.low)*t;
        if delta != 0 {
            let mut step: F32 = u.step;
            if step == 0.0 { step = (u.high-u.low)/100.0; }
            value = u.value+cast<F32>(delta)*step;
        }
        if u.step > 0.000001 && value < u.high { value = u.low+floor((value-u.low)/u.step+0.5)*u.step; }
        value = ak_geo_max_scalar(u.low,ak_geo_min_scalar(u.high,value));
        if value == u.value { return; }
        world.entities[key-1].widget.value = value; hud.dirty = true;
        ak_ui_message(hud,host,&*world,key,5,0,x,r.y+r.h/2);
    }

    fn ak_ui_place_caret(hud: &mut AkHud, world: &AkWorld, key: USize, x: I32, y: I32, drag: Bool) -> Unit {
        if len(&hud.paint) == 0 { push(&mut hud.paint,ak_canvas_new()); }
        let pos: USize = ak_ui_hit_text(&mut hud.paint[0],hud.boxes[key],&world.entities[key-1],x,y,hud.caret);
        if pos != hud.caret.at || (!drag && hud.caret.anchor != pos) { hud.dirty = true; }
        hud.caret.at = pos;
        if !drag { hud.caret.anchor = pos; }
    }

    fn ak_ui_pointer(hud: &mut AkHud, host: &mut AkScriptHost, world: &mut AkWorld, kind: U64, x: I32, y: I32, button: U64) -> Bool {
        let key: USize = ak_ui_pick(&*hud,&*world,x,y,false);
        let interactive: Bool = ak_ui_live(&*hud,key) && ak_widget_interactive(world.entities[key-1].widget.kind);
        let mut hot: USize = 0;
        if interactive { hot = key; }
        if hot != hud.hover {
            let previous: USize = hud.hover;
            hud.hover = hot; hud.dirty = true;
            ak_ui_message(hud,host,&*world,previous,6,2,x,y);
            ak_ui_message(hud,host,&*world,hot,6,1,x,y);
        }
        if kind == 2 && button == 1 {
            ak_ui_focus(hud,host,&*world,hot);
            hud.capture = hot; hud.dirty = true;
            if hot != 0 {
                ak_ui_message(hud,host,&*world,hot,6,3,x,y);
                if world.entities[hot-1].widget.kind == 8 { ak_ui_place_caret(hud,&*world,hot,x,y,false); }
                if world.entities[hot-1].widget.kind == 6 { ak_ui_slide(hud,host,world,hot,x,0); }
            }
        } else if (kind == 4 || (kind == 3 && button == 1)) && hud.capture != 0 {
            let held: USize = hud.capture;
            let slider: Bool = world.entities[held-1].widget.kind == 6;
            if world.entities[held-1].widget.kind == 8 { ak_ui_place_caret(hud,&*world,held,x,y,true); }
            if slider { ak_ui_slide(hud,host,world,held,x,0); }
            if kind == 3 {
                hud.capture = 0; hud.dirty = true;
                ak_ui_message(hud,host,&*world,held,6,4,x,y);
                if hot == held && !slider && world.entities[held-1].widget.kind != 8 { ak_ui_activate(hud,host,world,held,x,y); }
            }
            return true;
        }
        if kind == 8 && hot != 0 && world.entities[hot-1].widget.kind == 6 {
            let mut step: I32 = -1;
            if button == 1 { step = 1; }
            ak_ui_slide(hud,host,world,hot,x,step);
        }
        return key != 0;
    }

    fn ak_ui_key(hud: &mut AkHud, host: &mut AkScriptHost, world: &mut AkWorld, event: &Array<U64,4>, mods: U32) -> Bool {
        let kind: U64 = event[0]; let code: U64 = event[1];
        if kind == 13 || (kind == 12 && code == 0) || kind == 6 {
            hud.capture = 0; hud.hover = 0; hud.held = 0; hud.dirty = true;
            if kind != 6 { ak_ui_focus(hud,host,&*world,0); }
            return false;
        }
        if kind == 10 && code >= 0x1ffe1 && code <= 0x1ffe4 { return false; }
        if kind == 10 && code == 0x1ff09 { return ak_ui_tab(hud,host,&*world,(mods & 2) != 0); }
        let key: USize = hud.focus;
        if !ak_ui_live(&*hud,key) { return false; }
        let u: AkWidget = world.entities[key-1].widget;
        if kind == 10 && code == 0x1ff1b {
            hud.capture = 0; ak_ui_focus(hud,host,&*world,0); return true;
        }
        if (code == 0x1ff0d || (code == 32 && u.kind != 8)) && (kind == 10 || kind == 11) {
            if kind == 10 && event[2] == 0 { hud.held = code; hud.dirty = true; }
            if kind == 11 && hud.held == code {
                hud.held = 0; hud.dirty = true;
                ak_ui_activate(hud,host,world,key,0,0);
            }
            return true;
        }
        if u.kind == 6 && kind == 10 && code >= 0x1ff51 && code <= 0x1ff54 {
            let mut step: I32 = 1;
            if code == 0x1ff51 || code == 0x1ff54 { step = -1; }
            ak_ui_slide(hud,host,world,key,0,step);
            return true;
        }
        if u.kind == 8 && (kind == 5 || kind == 10) && (code < 0x1ffbe || code > 0x1ffc9) {
            let n: USize = len(&world.entities[key-1].caption);
            if hud.caret.at > n || hud.caret.anchor > n { hud.caret = AkCaret(n,n); }
            let before: AkCaret = hud.caret;
            let begin: I32 = ak_ui_min(cast<I32>(before.at),cast<I32>(before.anchor));
            let end: I32 = ak_ui_max(cast<I32>(before.at),cast<I32>(before.anchor));
            if kind == 5 {
                let mut bytes: USize = 1;
                if code >= 128 { bytes = 2; }
                if code >= 2048 { bytes = 3; }
                if code >= 65536 { bytes = 4; }
                if n-cast<USize>(end-begin)+bytes > 16384 { return true; }
            }
            let actions: AkInputActions = AkInputActions(0,0,(mods & 1) != 0,(mods & 2) != 0);
            if ak_text_key(&mut world.entities[key-1].caption,&mut hud.caret,event,actions) {
                hud.dirty = true;
                if kind == 5 || ((code == 0x1ff08 || code == 0x1ffff) && n != len(&world.entities[key-1].caption)) {
                    let mut a: I32 = begin; let mut b: I32 = end;
                    if kind == 10 { a = cast<I32>(hud.caret.at); b = a+cast<I32>(n-len(&world.entities[key-1].caption)); }
                    ak_ui_message(hud,host,&*world,key,7,cast<U32>(code),a,b);
                }
            }
            return true;
        }
        return false;
    }

    fn ak_ui_click(hud: &mut AkHud, host: &mut AkScriptHost, world: &mut AkWorld, name: Slice<U8>) -> Bool {
        let mut key: USize = 0;
        for i in 0..len(&world.widgets) {
            let at: USize = cast<USize>(world.widgets[i]);
            let e: &AkEntity = &world.entities[at-1];
            if !ak_text_equal(slice(&e.name,0,len(&e.name)),name) { continue; }
            if key != 0 { return false; }
            key = at;
        }
        if !ak_ui_live(&*hud,key) || !ak_widget_interactive(world.entities[key-1].widget.kind) { return false; }
        let r: AkRect = ak_ui_clip(hud.boxes[key].rect,hud.boxes[key].clip);
        let x: I32 = r.x+r.w/2; let y: I32 = r.y+r.h/2;
        if r.w == 0 || r.h == 0 || ak_ui_pick(&*hud,&*world,x,y,false) != key { return false; }
        return ak_ui_pointer(hud,host,world,2,x,y,1) && ak_ui_pointer(hud,host,world,3,x,y,1);
    }
}
