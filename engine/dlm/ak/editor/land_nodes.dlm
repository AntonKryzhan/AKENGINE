module ak.editor.land_nodes
import ak.editor.shader_canvas

native {
    fn ak_land_name(k: USize) -> Utf8 {
        let names: Array<Utf8,71> = array<Array<Utf8,71>>("","Noise","Ridged","Blend","Multiply","Terrace","Erosion","Smooth",
            "Levels","Slope","Power","Warp","Height","Layer","Scatter",
            "Voronoi","Island","Range","Cavity","Convexity","Invert","Curve","Max","Min","Subtract","Contour","Mask",
            "Constant","Gradient","Direction","Normalize","Add","Overlay","Difference","Beach","Ledge","Hydraulic","Sediment","Runoff","Expand","Shrink","Climate","Forest","Avoid","Spots","Borders","Flatten","Route","Spread","Grade","Point","Knot","Stroke","Grass","Trees",
            "Position","Rarefy","Slide","Adjust","Interlink","Pathfind","Relax","Optimize","Spot","Move","Divide","Normalize","Curve key","Scatter","Read height","Read layer");
        return names[k];
    }

    fn ak_land_field_name(s: &AkLandStudio, i: USize) -> Utf8 {
        let names: Array<Utf8,15> = array<Array<Utf8,15>>("Radius (m)","Strength","Hardness","Spacing","Height (m)","Max count","Max slope",
            "Min height","Max height","Min scale","Max scale","Size (m)","Cells","Relief (m)","Seed");
        if i < 15 { return names[i]; }
        if s.selected == 0 || s.selected > len(&s.nodes) { return ""; }
        let k: USize = s.nodes[s.selected-1].kind;
        let a: Array<Utf8,71> = array<Array<Utf8,71>>("","Frequency","Frequency","Balance","Mix","Steps","Iterations","Passes","Gain",
            "Threshold","Exponent","Warp X","Relief (m)","Opacity","Threshold",
            "Frequency","Radius","Minimum","Gain","Gain","Mix","Contrast","Mix","Mix","Strength","Level","Threshold",
            "Value","Angle","Azimuth","Black","Gain","Mix","Gain","Level","Level","Steps","Steps","Steps","Radius","Radius","Heat","Years","Distance","Frequency","Margin","Elevation","Start Z","Radius","Width","X","X","Radius","Threshold","Threshold",
            "X","Distance","Steps","Scale min","Neighbors","Elevation","Passes","Stride","Radius","Offset X","Mix","Gain A","Input","Count","Relief (m)","Gain");
        let b: Array<Utf8,71> = array<Array<Utf8,71>>("","Octaves","Octaves","Bias","Bias","Softness","Talus","Amount","Offset",
            "Transition","Bias","Warp Z","Offset (m)","Layer 0-3","Max count",
            "Jitter","Falloff","Maximum","Threshold","Threshold","Bias","Bias","Bias","Bias","Bias","Width","Softness",
            "Variation","Offset","Gain","White","Bias","Bias","Bias","Width","Rise","Rain","Rain","Gain","Strength","Strength","Moisture","Spread","Threshold","Jitter","Falloff","Strength","End Z","Falloff","Depth","Z","Z","Falloff","Max count","Max count",
            "Z","Threshold","Min drop","Scale max","Max span","Straighten","Blur","Tolerance","Hardness","Offset Z","Bias","Gain B","Output","Jitter","Offset (m)","Layer 0-3");
        if i == 15 { return a[k]; }
        return b[k];
    }

    fn ak_land_field(c: &mut AkCanvas, app: &AkEditor, r: AkRect, i: USize) -> Unit {
        let f: USize = 800+i;
        let value: Buffer<U8> = ak_property_decimal(cast<F64>(app.terrain.values[i]),true);
        let half: I32 = r.w/2;
        ak_ui_text(c,AkRect(r.x+4,r.y,half-5,r.h),utf8_bytes(ak_land_field_name(&app.terrain,i)),13,0xffc7d4e4);
        let box_: AkRect = AkRect(r.x+half,r.y+1,r.w-half,r.h-2);
        if app.field_ == f { ak_ui_field(c,box_,app); return; }
        ak_rect(&mut c.frame,box_,0xff101720);
        ak_ui_text(c,AkRect(box_.x+5,box_.y,box_.w-10,box_.h),slice(&value,0,len(&value)),14,0xff9ee4d4);
    }

    fn ak_land_focus(app: &mut AkEditor, i: USize) -> Unit {
        app.field_ = 800+i;
        app.text = ak_property_decimal(cast<F64>(app.terrain.values[i]),true);
        app.caret = AkCaret(len(&app.text),0);
        ak_editor_reset_message(app);
    }

    fn ak_land_board(vp: AkRect) -> AkRect { return AkRect(vp.x+186,vp.y+73,vp.w-194,vp.h-81); }
    fn ak_land_category(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+12+cast<I32>(i)*34,vp.y+75,32,22);
    }
    fn ak_land_clip(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+348+cast<I32>(i)*88,vp.y+39,85,27);
    }
    fn ak_land_palette(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+12+cast<I32>(i%2)*85,vp.y+99+cast<I32>(i/2)*22,82,20);
    }
    fn ak_land_action(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+12+cast<I32>(i%2)*85,vp.y+255+cast<I32>(i/2)*26,82,24);
    }
    fn ak_land_knob(vp: AkRect, i: USize) -> AkRect {
        if i == 0 { return AkRect(vp.x+12,vp.y+307,167,24); }
        return AkRect(vp.x+12,vp.y+332,167,24);
    }
    fn ak_land_grid_box(vp: AkRect) -> AkRect { return AkRect(vp.x+12,vp.y+359,167,25); }
    fn ak_land_node_box(s: &AkLandStudio, board: AkRect, n: AkLandNode) -> AkRect {
        let x: I32 = board.x+s.pan_x+cast<I32>(floor(cast<F32>(n.x)*s.zoom));
        let y: I32 = board.y+s.pan_y+cast<I32>(floor(cast<F32>(n.y)*s.zoom));
        let w: I32 = cast<I32>(floor(ak_geo_max_scalar(2.0,s.zoom*118.0)));
        let h: I32 = cast<I32>(floor(ak_geo_max_scalar(2.0,s.zoom*94.0)));
        if x < board.x || y < board.y || x+w > board.x+board.w || y+h > board.y+board.h { return zero<AkRect>(); }
        return AkRect(x,y,w,h);
    }
    fn ak_land_port(r: AkRect, port: USize) -> AkRect {
        if r.h < 45 {
            if port == 2 { return AkRect(r.x+r.w-7,r.y+r.h/2-8,14,16); }
            return AkRect(r.x-7,r.y+r.h/2-8,14,16);
        }
        if port == 2 { return AkRect(r.x+r.w-14,r.y+r.h/2-5,14,16); }
        return AkRect(r.x,r.y+r.h/2-6+cast<I32>(port)*r.h/4,14,16);
    }

    fn ak_land_thumbnail(c: &mut AkCanvas, maps: &AkLandMaps, id: USize, x: I32, y: I32, size: I32) -> Unit {
        if size <= 0 || id == 0 || id > 192 || !maps.ready[id] || maps.side != 32 { return; }
        for j in 0..cast<USize>(size) {
            for i in 0..cast<USize>(size) {
                let v: F32 = maps.data[id*1024+j*32/cast<USize>(size)*32+i*32/cast<USize>(size)];
                let b: U32 = cast<U32>(floor(v*237.0+12.0));
                ak_pixel(&mut c.frame,x+cast<I32>(i),y+cast<I32>(j),U32(0xff000000) | b*U32(0x010101));
            }
        }
    }

    fn ak_land_nodes_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let board: AkRect = ak_land_board(vp);
        ak_rect(&mut c.frame,AkRect(vp.x+8,board.y,176,board.h),0xff202732);
        ak_rect(&mut c.frame,board,0xff171d25);
        for col in 0..cast<USize>(board.w/24) {
            ak_rect(&mut c.frame,AkRect(board.x+cast<I32>(col)*24+(s.pan_x%24+24)%24,board.y,1,board.h),0xff202935);
        }
        for row in 0..cast<USize>(board.h/24) {
            ak_rect(&mut c.frame,AkRect(board.x,board.y+cast<I32>(row)*24+(s.pan_y%24+24)%24,board.w,1),0xff202935);
        }
        let tabs: Array<Utf8,5> = array<Array<Utf8,5>>("Map","Bio","FX","Life","MM");
        for i in 0..5 { ak_ui_button(c,ak_land_category(vp,i),tabs[i],s.category == i,true); }
        if vp.w >= 706 {
            ak_ui_button(c,ak_land_clip(vp,2),"Open graph",false,app.native_window != 0);
            ak_ui_button(c,ak_land_clip(vp,3),"Save graph",false,app.native_window != 0 && len(&s.nodes) != 0);
        }
        if vp.w >= 970 { ak_ui_button(c,ak_land_clip(vp,6),"+ Valley",false,true); }
        if vp.w >= 1056 { ak_ui_button(c,ak_land_clip(vp,7),"Mix biome",false,len(&s.exchange) != 0); }
        if vp.w >= 880 {
            ak_ui_button(c,ak_land_clip(vp,4),"Undo",false,s.cursor > 1);
            ak_ui_button(c,ak_land_clip(vp,5),"Redo",false,s.cursor < len(&s.history));
        }
        if vp.w >= 530 {
            ak_ui_button(c,ak_land_clip(vp,0),"Copy",false,len(&s.nodes) != 0);
            ak_ui_button(c,ak_land_clip(vp,1),"Swap",false,len(&s.exchange) != 0);
        }
        for i in 0..14 {
            let r: AkRect = ak_land_palette(vp,i);
            let mut k: USize = i+1;
            if s.category >= 2 { k = k+26+(s.category-2)*14; }
            else if s.category == 1 {
                if i == 12 { ak_ui_button(c,r,"+ Coast",true,true); continue; }
                if i == 13 { ak_ui_button(c,r,"+ Alpine",true,true); continue; }
                k = k+14;
            }
            ak_ui_button(c,r,ak_land_name(k),false,len(&s.nodes) < 192);
            if ak_land_output(k) { ak_rect(&mut c.frame,AkRect(r.x,r.y,3,r.h),0xff60d2b3); }
        }
        let actions: Array<Utf8,4> = array<Array<Utf8,4>>("Apply","Populate","Remove","Fit");
        for i in 0..4 { ak_ui_button(c,ak_land_action(vp,i),actions[i],i == 0,i != 2 || s.selected != 0); }
        if vp.h >= 392 { ak_ui_button(c,ak_land_grid_box(vp),"Apply to 3 x 3 tiles",false,len(&s.adjacent) > 0); }
        if s.selected > 0 && s.selected <= len(&s.nodes) {
            ak_land_field(c,app,ak_land_knob(vp,0),15);
            ak_land_field(c,app,ak_land_knob(vp,1),16);
            if vp.h >= 536 { ak_land_thumbnail(c,&s.preview,s.selected,vp.x+33,vp.y+391,122); }
        }
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            let dst: AkRect = ak_land_node_box(s,board,n);
            if dst.w == 0 { continue; }
            for j in 0..ak_land_ports(n.kind) {
                let mut id: USize = n.a;
                if j == 1 { id = n.b; }
                if id == 0 || id > len(&s.nodes) { continue; }
                let src: AkRect = ak_land_node_box(s,board,s.nodes[id-1]);
                if src.w == 0 { continue; }
                let a: AkRect = ak_land_port(src,2);
                let b: AkRect = ak_land_port(dst,j);
                ak_graph_link(&mut c.frame,a.x+7,a.y+8,b.x+7,b.y+8,0xff70bcdf);
            }
        }
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            let r: AkRect = ak_land_node_box(s,board,n);
            if r.w == 0 { continue; }
            let mut color: U32 = 0xff45566b;
            if ak_land_output(n.kind) { color = 0xff2a695a; }
            if !s.preview.ready[i+1] { color = 0xff924e39; }
            if i+1 == s.selected { color = 0xff346fb0; }
            ak_rect(&mut c.frame,r,color);
            if r.h < 45 {
                if r.w > 40 { ak_ink_center(c,r,utf8_bytes(ak_land_name(n.kind)),11,0xffdbecff); }
                continue;
            }
            ak_rect(&mut c.frame,AkRect(r.x+2,r.y+21,r.w-4,r.h-23),0xff26303f);
            ak_ui_text(c,AkRect(r.x+5,r.y,r.w-8,20),utf8_bytes(ak_land_name(n.kind)),13,0xfff0f7ff);
            let size: I32 = r.h-27;
            ak_land_thumbnail(c,&s.preview,i+1,r.x+(r.w-size)/2,r.y+23,size);
            for j in 0..3 {
                if (j < 2 && j >= ak_land_ports(n.kind)) || (j == 2 && ak_land_output(n.kind)) { continue; }
                let pin: AkRect = ak_land_port(r,j);
                let mut tint: U32 = 0xff84cdf3;
                if j == 2 { tint = 0xff6ae4b8; if s.wire == i+1 { tint = 0xffffc369; } }
                ak_rect(&mut c.frame,AkRect(pin.x+2,pin.y+3,10,10),tint);
                if j == 2 && s.wire == i+1 && ak_rect_hit(board,s.x,s.y) {
                    ak_graph_link(&mut c.frame,pin.x+7,pin.y+8,s.x,s.y,tint);
                }
            }
        }
        if vp.h > 545 { ak_ui_text(c,AkRect(vp.x+14,vp.y+519,166,19),utf8_bytes("0 Base  1 Rock  2 Sand  3 Snow"),12,0xffbfcee0); }
        if board.w > 440 && board.h > 290 {
            ak_ui_text(c,AkRect(board.x+6,board.y+board.h-22,board.w-12,20),utf8_bytes("RMB  Add or insert on wire     F  Focus     Home  Fit     M  Map     Ctrl+L  Arrange"),13,0xff99acc0);
        }
    }

    fn ak_land_fit(s: &mut AkLandStudio, vp: AkRect) -> Unit {
        let board: AkRect = ak_land_board(vp);
        let mut l: F32 = 8192.0; let mut r: F32 = -8192.0;
        let mut a: F32 = 8192.0; let mut b: F32 = -8192.0;
        if len(&s.nodes) == 0 { s.pan_x = 0; s.pan_y = 0; s.zoom = 1.0; return; }
        for i in 0..len(&s.nodes) {
            let x: F32 = cast<F32>(s.nodes[i].x);
            let y: F32 = cast<F32>(s.nodes[i].y);
            l = ak_geo_min_scalar(l,x); a = ak_geo_min_scalar(a,y);
            r = ak_geo_max_scalar(r,x+118.0); b = ak_geo_max_scalar(b,y+94.0);
        }
        s.zoom = ak_math_clamp(ak_geo_min_scalar(cast<F32>(board.w-24)/(r-l),cast<F32>(board.h-40)/(b-a)),0.005,1.25);
        s.pan_x = 12-cast<I32>(floor(l*s.zoom)); s.pan_y = 12-cast<I32>(floor(a*s.zoom));
    }

    fn ak_land_zoom(s: &mut AkLandStudio, board: AkRect, x: I32, y: I32, up: Bool) -> Unit {
        let mut zoom: F32 = s.zoom/1.125;
        if up { zoom = s.zoom*1.125; }
        zoom = ak_math_clamp(zoom,0.005,1.5);
        let ratio: F32 = zoom/s.zoom;
        s.pan_x = x-board.x-cast<I32>(floor(cast<F32>(x-board.x-s.pan_x)*ratio));
        s.pan_y = y-board.y-cast<I32>(floor(cast<F32>(y-board.y-s.pan_y)*ratio));
        s.zoom = zoom;
    }

    fn ak_land_connect(app: &mut AkEditor, board: AkRect, x: I32, y: I32, unlink: Bool) -> Bool {
        let count: USize = len(&app.terrain.nodes);
        for k in 0..count {
            let id: USize = count-k;
            let n: AkLandNode = app.terrain.nodes[id-1];
            let r: AkRect = ak_land_node_box(&app.terrain,board,n);
            if r.w == 0 || r.h < 45 { continue; }
            for port in 0..ak_land_ports(n.kind) {
                if !ak_rect_hit(ak_land_port(r,port),x,y) { continue; }
                let mut source: USize = app.terrain.wire;
                if unlink { source = 0; }
                if !unlink && source == 0 { ak_land_select_node(&mut app.terrain,id); return true; }
                if ak_land_link(&mut app.terrain,source,id,port) {
                    ak_land_preview(&mut app.terrain); ak_editor_reset_message(app);
                } else { app.doc.error = ak_text_copy(utf8_bytes("Incompatible ports or cyclic link")); }
                app.terrain.wire = 0; return true;
            }
        }
        return false;
    }

    fn ak_land_nodes_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Unit {
        let board: AkRect = ak_land_board(vp);
        if !ak_rect_hit(board,x,y) {
            if button != 1 { return; }
            for i in 0..5 {
                if ak_rect_hit(ak_land_category(vp,i),x,y) {
                    app.terrain.category = i;
                    app.terrain.wire = 0;
                    return;
                }
            }
            for i in 0..14 {
                if !ak_rect_hit(ak_land_palette(vp,i),x,y) { continue; }
                let mut k: USize = i+1;
                if app.terrain.category >= 2 { k = k+26+(app.terrain.category-2)*14; }
                else if app.terrain.category == 1 {
                    if i >= 12 {
                        ak_land_recipe(&mut app.terrain,i == 12);
                        ak_land_fit(&mut app.terrain,vp);
                        app.notice = ak_text_copy(utf8_bytes("Preview ready. Apply to write terrain or Swap to restore the previous graph."));
                        return;
                    }
                    k = k+14;
                }
                let shift: I32 = cast<I32>(len(&app.terrain.nodes)%5)*15;
                let px: I32 = cast<I32>(floor(ak_math_clamp(cast<F32>(board.w/2-app.terrain.pan_x+shift)/app.terrain.zoom-90.0,-8192.0,8192.0)));
                let py: I32 = cast<I32>(floor(ak_math_clamp(cast<F32>(board.h/2-app.terrain.pan_y+shift)/app.terrain.zoom-85.0,-8192.0,8192.0)));
                if ak_land_add_node(&mut app.terrain,k,px,py) { ak_land_preview(&mut app.terrain); }
                return;
            }
            if vp.h >= 392 && ak_rect_hit(ak_land_grid_box(vp),x,y) && len(&app.terrain.adjacent) > 0 {
                ak_editor_reset_message(app);
                if ak_land_bake(&mut app.doc,&app.terrain,false,true) {
                    ak_land_rebase(&app.doc,&mut app.terrain); app.terrain.focused = false;
                    app.notice = ak_text_copy(utf8_bytes("Updated terrain and adjacent tiles"));
                }
                return;
            }
            for i in 0..2 {
                if ak_rect_hit(ak_land_knob(vp,i),x,y) && app.terrain.selected != 0 { ak_land_focus(app,15+i); return; }
                if ak_rect_hit(ak_land_action(vp,i),x,y) {
                    ak_editor_reset_message(app);
                    if ak_land_bake(&mut app.doc,&app.terrain,i == 1,false) {
                        ak_land_rebase(&app.doc,&mut app.terrain); app.terrain.focused = false;
                        app.notice = ak_text_copy(utf8_bytes("Terrain updated"));
                    }
                    return;
                }
            }
            if ak_rect_hit(ak_land_action(vp,2),x,y) { ak_land_remove_node(&mut app.terrain); ak_land_preview(&mut app.terrain); }
            if ak_rect_hit(ak_land_action(vp,3),x,y) { ak_land_fit(&mut app.terrain,vp); }
            return;
        }
        app.terrain.x = x; app.terrain.y = y; app.terrain.button = button;
        if ak_land_connect(app,board,x,y,button != 1) { return; }
        let count: USize = len(&app.terrain.nodes);
        for k in 0..count {
            let id: USize = count-k;
            let n: AkLandNode = app.terrain.nodes[id-1];
            let r: AkRect = ak_land_node_box(&app.terrain,board,n);
            if button != 1 || r.w == 0 || !ak_rect_hit(r,x,y) { continue; }
            ak_land_select_node(&mut app.terrain,id);
            if r.h < 45 {
                app.terrain.zoom = 1.0; app.terrain.pan_x = board.w/2-59-n.x; app.terrain.pan_y = board.h/2-47-n.y;
                app.terrain.wire = 0; return;
            }
            if !ak_land_output(n.kind) && ak_rect_hit(ak_land_port(r,2),x,y) {
                app.terrain.wire = id; app.terrain.drag = 4;
            } else {
                app.terrain.wire = 0; app.terrain.drag = 2;
                app.terrain.old_x = n.x; app.terrain.old_y = n.y;
            }
            return;
        }
        app.terrain.wire = 0; app.terrain.drag = 3;
        app.terrain.old_x = app.terrain.pan_x; app.terrain.old_y = app.terrain.pan_y;
    }

    fn ak_land_nodes_motion(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, finish: Bool) -> Unit {
        let id: USize = app.terrain.selected;
        let dx: F32 = cast<F32>(x)-cast<F32>(app.terrain.x);
        let dy: F32 = cast<F32>(y)-cast<F32>(app.terrain.y);
        if app.terrain.drag == 2 && id != 0 && id <= len(&app.terrain.nodes) {
            let zoom: F32 = app.terrain.zoom;
            app.terrain.nodes[id-1].x = cast<I32>(floor(ak_math_clamp(cast<F32>(app.terrain.old_x)+dx/zoom,-8192.0,8192.0)));
            app.terrain.nodes[id-1].y = cast<I32>(floor(ak_math_clamp(cast<F32>(app.terrain.old_y)+dy/zoom,-8192.0,8192.0)));
        } else if app.terrain.drag == 3 {
            app.terrain.pan_x = cast<I32>(floor(ak_math_clamp(cast<F32>(app.terrain.old_x)+dx,-16384.0,16384.0)));
            app.terrain.pan_y = cast<I32>(floor(ak_math_clamp(cast<F32>(app.terrain.old_y)+dy,-16384.0,16384.0)));
        } else if app.terrain.wire != 0 {
            app.terrain.x = x; app.terrain.y = y;
            if finish { ak_land_connect(app,ak_land_board(vp),x,y,false); }
        }
        if finish {
            if app.terrain.drag == 2 { ak_land_checkpoint(&mut app.terrain); }
            app.terrain.drag = 0;
        }
    }
}
