module ak.editor.designer
import ak.editor.script_canvas

native {
    fn ak_designer_tool(vp: AkRect, i: USize) -> AkRect {
        if i >= 9 {
            let w: I32 = ak_ui_min(94,(vp.w-18)/2);
            return AkRect(vp.x+6+cast<I32>(i-9)*(w+5),vp.y+vp.h-31,w,26);
        }
        let mut cols: USize = 9;
        if vp.w < 700 { cols = 5; }
        if vp.w < 380 { cols = 3; }
        let w: I32 = (vp.w-8)/cast<I32>(cols);
        return AkRect(vp.x+6+cast<I32>(i%cols)*w,vp.y+5+cast<I32>(i/cols)*30,w-4,26);
    }

    fn ak_designer_screen(vp: AkRect, preview: USize) -> AkRect {
        let top: I32 = ak_designer_tool(vp,8).y+36;
        let width: I32 = vp.w-24; let height: I32 = ak_ui_max(1,vp.y+vp.h-top-42);
        let mut w: I32 = width; let mut h: I32 = height;
        if preview != 0 {
            let mut aspect: F32 = 1.0;
            if preview == 1 { aspect = 16.0/9.0; }
            if preview == 2 { aspect = 9.0/16.0; }
            w = ak_ui_max(1,ak_ui_min(width,ak_ui_round(cast<F32>(height)*aspect)));
            h = ak_ui_max(1,ak_ui_min(height,ak_ui_round(cast<F32>(width)/aspect)));
        }
        return AkRect(vp.x+(vp.w-w)/2,top+(height-h)/2,w,h);
    }

    fn ak_designer_outline(frame: &mut AkFrameBuffer, r: AkRect, clip: AkRect, color: U32) -> Unit {
        ak_rect(frame,ak_ui_clip(AkRect(r.x,r.y,r.w,1),clip),color);
        ak_rect(frame,ak_ui_clip(AkRect(r.x,r.y+r.h-1,r.w,1),clip),color);
        ak_rect(frame,ak_ui_clip(AkRect(r.x,r.y,1,r.h),clip),color);
        ak_rect(frame,ak_ui_clip(AkRect(r.x+r.w-1,r.y,1,r.h),clip),color);
    }

    // Handle mask: left, right, top, bottom. Zero moves a free-layout child.
    fn ak_designer_handle(r: AkRect, mask: U32, size: I32) -> AkRect {
        let mut x: I32 = r.x+r.w/2; let mut y: I32 = r.y+r.h/2;
        if (mask & 1) != 0 { x = r.x; } else if (mask & 2) != 0 { x = r.x+r.w; }
        if (mask & 4) != 0 { y = r.y; } else if (mask & 8) != 0 { y = r.y+r.h; }
        return AkRect(x-size,y-size,size*2+1,size*2+1);
    }

    fn ak_designer_free(app: &AkEditor, key: USize) -> Bool {
        if key == 0 || key >= len(&app.ui.hud.boxes) || !app.ui.hud.boxes[key].shown { return false; }
        let k: U32 = app.doc.live.scene.world.entities[key-1].widget.kind;
        let parent: USize = app.ui.hud.boxes[key].parent;
        return k > 1 && (parent == 0 || app.doc.live.scene.world.entities[parent-1].widget.flow == 0);
    }

    fn ak_designer_select(canvas: &mut AkCanvas, app: &AkEditor, screen: AkRect) -> Unit {
        let key: USize = cast<USize>(app.doc.live.selected.index);
        if key == 0 || key >= len(&app.ui.hud.boxes) || !app.ui.hud.boxes[key].shown { return; }
        let box_: AkUiBox = app.ui.hud.boxes[key];
        let r: AkRect = AkRect(screen.x+box_.rect.x,screen.y+box_.rect.y,box_.rect.w,box_.rect.h);
        let clip: AkRect = AkRect(screen.x-6,screen.y-6,screen.w+12,screen.h+12);
        ak_designer_outline(&mut canvas.frame,r,clip,0xff69f1d0);
        if !ak_designer_free(app,key) { return; }
        let p: AkRect = app.ui.hud.boxes[box_.parent].content;
        let u: AkWidget = app.doc.live.scene.world.entities[key-1].widget;
        let anchors: Array<F32,4> = array<Array<F32,4>>(u.left,u.top,u.right,u.bottom);
        for i in 0..4 {
            let x: I32 = screen.x+p.x+ak_ui_round(anchors[(i%2)*2]*cast<F32>(p.w));
            let y: I32 = screen.y+p.y+ak_ui_round(anchors[(i/2)*2+1]*cast<F32>(p.h));
            ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(x-5,y,11,1),clip),0xffffc875);
            ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(x,y-5,1,11),clip),0xffffc875);
        }
        for i in 1..11 {
            if i == 3 || i == 7 { continue; }
            ak_rect(&mut canvas.frame,ak_ui_clip(ak_designer_handle(r,cast<U32>(i),3),clip),0xff69f1d0);
            ak_rect(&mut canvas.frame,ak_ui_clip(ak_designer_handle(r,cast<U32>(i),2),clip),0xff11332e);
        }
    }

    fn ak_designer_draw(canvas: &mut AkCanvas, app: &mut AkEditor, vp: AkRect) -> Bool {
        ak_rect(&mut canvas.frame,vp,0xff0c141e);
        for i in 0..9 { ak_ui_button(canvas,ak_designer_tool(vp,i),ak_widget_name(cast<U32>(i+1)),false,true); }
        let modes: Array<Utf8,4> = array<Array<Utf8,4>>("Free","16 : 9","9 : 16","1 : 1");
        ak_ui_button(canvas,ak_designer_tool(vp,9),modes[app.ui.preview],true,true);
        ak_ui_button(canvas,ak_designer_tool(vp,10),"Snap 8",app.view.snap,true);
        let screen: AkRect = ak_designer_screen(vp,app.ui.preview);
        if screen.h < 4 || screen.w < 4 { return true; }
        ak_rect(&mut canvas.frame,screen,0xff172332);
        for x in 0..cast<USize>(screen.w/24+1) {
            ak_rect(&mut canvas.frame,AkRect(screen.x+cast<I32>(x)*24,screen.y,1,screen.h),0xff1d2c3e);
        }
        for y in 0..cast<USize>(screen.h/24+1) {
            ak_rect(&mut canvas.frame,AkRect(screen.x,screen.y+cast<I32>(y)*24,screen.w,1),0xff1d2c3e);
        }
        ak_designer_outline(&mut canvas.frame,screen,screen,0xff35495f);
        let drag: AkUiDrag = app.ui.drag;
        let moving: Bool = ak_ecs_row(&app.doc.live.scene.world,drag.id) != 0;
        if moving {
            app.doc.live.scene.world.entities[cast<USize>(drag.id.index)-1].widget = drag.current;
            app.ui.hud.invalid = true;
        }
        if len(&app.doc.live.scene.world.widgets) == 0 {
            app.ui.hud.capture = 0; app.ui.hud.held = 0;
            ak_ink_center(canvas,screen,utf8_bytes("Create a Canvas or choose a UI element above"),16,0xff8ba2b4);
            return true;
        }
        let ok: Bool = ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,cast<USize>(screen.w),cast<USize>(screen.h),app.doc.live.revision,false);
        if ok && len(&app.doc.live.scene.world.widgets) != 0 {
            ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library);
            ak_ui_compose(&mut canvas.frame,&app.ui.hud.layer,screen.x,screen.y);
            ak_designer_select(canvas,&*app,screen);
        }
        if moving { app.doc.live.scene.world.entities[cast<USize>(drag.id.index)-1].widget = drag.start; }
        if vp.w > 320 {
            let mut info: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut info,cast<U64>(screen.w)); ak_text_append(&mut info,utf8_bytes(" x "));
            ak_text_unsigned(&mut info,cast<U64>(screen.h));
            let key: USize = cast<USize>(app.doc.live.selected.index);
            if key != 0 && key < len(&app.ui.hud.boxes) && app.ui.hud.boxes[key].shown {
                let b: AkUiBox = app.ui.hud.boxes[key];
                ak_text_append(&mut info,utf8_bytes("    /    "));
                ak_text_append(&mut info,utf8_bytes(ak_widget_name(app.doc.live.scene.world.entities[key-1].widget.kind)));
                ak_text_append(&mut info,utf8_bytes("    "));
                ak_text_unsigned(&mut info,cast<U64>(b.rect.w)); ak_text_append(&mut info,utf8_bytes(" x "));
                ak_text_unsigned(&mut info,cast<U64>(b.rect.h));
                if b.parent != 0 && !ak_designer_free(&*app,key) { ak_text_append(&mut info,utf8_bytes("   Auto layout")); }
            }
            ak_ui_text(canvas,AkRect(vp.x+215,vp.y+vp.h-31,vp.w-224,26),slice(&info,0,len(&info)),15,0xffa4bdd3);
        }
        return ok;
    }

    fn ak_designer_pick(app: &mut AkEditor, screen: AkRect, x: I32, y: I32) -> USize {
        if !ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,cast<USize>(screen.w),cast<USize>(screen.h),app.doc.live.revision,false) { return 0; }
        return ak_ui_pick(&app.ui.hud,&app.doc.live.scene.world,x-screen.x,y-screen.y,true);
    }

    fn ak_designer_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        ak_editor_reset_message(app);
        for i in 0..11 {
            if !ak_rect_hit(ak_designer_tool(vp,i),x,y) { continue; }
            if i == 9 { app.ui.preview = (app.ui.preview+1)%4; }
            else if i == 10 { app.view.snap = !app.view.snap; }
            else if ak_widget_add(&mut app.doc,cast<U32>(i+1),utf8_bytes(""),utf8_bytes("")) {
                app.inspector = 0; app.reveal = true;
            }
            return;
        }
        let screen: AkRect = ak_designer_screen(vp,app.ui.preview);
        let old: USize = cast<USize>(app.doc.live.selected.index);
        let mut key: USize = ak_designer_pick(app,screen,x,y);
        let mut mask: U32 = 0;
        if ak_designer_free(&*app,old) {
            let r: AkRect = app.ui.hud.boxes[old].rect;
            let order: Array<U32,8> = array<Array<U32,8>>(5,6,9,10,1,2,4,8);
            for i in 0..8 {
                if ak_rect_hit(ak_designer_handle(r,order[i],5),x-screen.x,y-screen.y) {
                    mask = order[i]; key = old; break;
                }
            }
        }
        if key == 0 { return; }
        let id: AkEntityId = AkEntityId(cast<U32>(key),app.doc.live.scene.world.slots[key-1].generation);
        app.doc.live.selected = id;
        if old != key { app.inspector = 0; app.reveal = true; }
        if !ak_designer_free(&*app,key) { return; }
        let b: AkUiBox = app.ui.hud.boxes[key];
        let u: AkWidget = app.doc.live.scene.world.entities[key-1].widget;
        app.ui.drag = AkUiDrag(id,mask,x,y,u,u,b.scale,cast<F32>(b.rect.w)/b.scale,cast<F32>(b.rect.h)/b.scale,false);
    }

    fn ak_designer_drag(app: &mut AkEditor, x: I32, y: I32, finish: Bool) -> Unit {
        let d: AkUiDrag = app.ui.drag;
        if d.id.index == 0 || d.scale <= 0.0 || ak_ecs_row(&app.doc.live.scene.world,d.id) == 0 { ak_editor_cancel_drag(app); return; }
        let mut u: AkWidget = d.start;
        let mut dx: F32 = cast<F32>(x-d.x)/d.scale; let mut dy: F32 = cast<F32>(y-d.y)/d.scale;
        if app.view.snap { dx = floor(dx/8.0+0.5)*8.0; dy = floor(dy/8.0+0.5)*8.0; }
        let mask: U32 = d.handle_;
        if mask == 0 { u.x = u.x+dx; u.y = u.y+dy; }
        else {
            if (mask & 3) != 0 && dx != 0.0 {
                if (mask & 1) != 0 { dx = -dx; }
                let dw: F32 = ak_ui_limit(d.width+dx,ak_geo_max_scalar(1.0,u.min_w),u.max_w)-d.width;
                u.w = u.w+dw; u.x = u.x+dw*u.pivot_x;
                if (mask & 1) != 0 { u.x = u.x-dw; }
            }
            if (mask & 12) != 0 && dy != 0.0 {
                if (mask & 4) != 0 { dy = -dy; }
                let dh: F32 = ak_ui_limit(d.height+dy,ak_geo_max_scalar(1.0,u.min_h),u.max_h)-d.height;
                u.h = u.h+dh; u.y = u.y+dh*u.pivot_y;
                if (mask & 4) != 0 { u.y = u.y-dh; }
            }
        }
        if ak_widget_valid(u) {
            app.ui.drag.current = u;
            app.ui.drag.changed = u.x != d.start.x || u.y != d.start.y || u.w != d.start.w || u.h != d.start.h;
        }
        if !finish { return; }
        let done: AkUiDrag = app.ui.drag;
        app.ui.drag = zero<AkUiDrag>(); app.ui.hud.invalid = true;
        if !done.changed { return; }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        next.scene.world.entities[cast<USize>(done.id.index)-1].widget = done.current;
        ak_edit_apply(&mut app.doc,move next,false,false);
    }
}
