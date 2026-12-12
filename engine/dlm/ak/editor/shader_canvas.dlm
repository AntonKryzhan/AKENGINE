module ak.editor.shader_canvas
import ak.editor.material

native {
    fn ak_graph_box(vp: AkRect) -> AkRect {
        let mut h: I32 = vp.h-95;
        if h > 412 { h = 412; }
        return AkRect(vp.x+5,vp.y+vp.h-45-h,vp.w-10,h);
    }
    fn ak_graph_button(vp: AkRect) -> AkRect { return AkRect(vp.x+vp.w-198,vp.y+7,80,29); }
    fn ak_graph_value(box_: AkRect, i: USize) -> AkRect { return AkRect(box_.x+133+cast<I32>(i)*85,box_.y+box_.h-35,79,28); }
    fn ak_graph_node_box(app: &AkEditor, box_: AkRect, node: AkShaderNode, id: USize) -> AkRect {
        let mut x: I32 = box_.x+132+app.graph.pan_x+node.x;
        let mut y: I32 = box_.y+8+app.graph.pan_y+node.y;
        if app.drag.axis == 6 && id == app.graph.selected { x = x+app.graph.dx; y = y+app.graph.dy; }
        let mut h: I32 = 29+cast<I32>(ak_shader_inputs(node.op))*21;
        if h == 29 { h = 49; }
        if x < box_.x+126 || x+118 > box_.x+box_.w || y < box_.y || y+h > box_.y+box_.h-40 { return zero<AkRect>(); }
        return AkRect(x,y,116,h);
    }
    fn ak_graph_get(nodes: &Buffer<AkShaderNode>, i: USize) -> AkShaderNode {
        if i >= len(nodes) { return ak_shader_node(0,395,28); }
        return nodes[i];
    }
    fn ak_graph_link(frame: &mut AkFrameBuffer, a: I32, b: I32, c: I32, d: I32, color: U32) -> Unit {
        let mut x: F32 = cast<F32>(a);
        let mut y: F32 = cast<F32>(b);
        for i in 1..19 {
            let t: F32 = cast<F32>(i)/18.0;
            let s: F32 = t*t*(3.0-2.0*t);
            let u: F32 = cast<F32>(a)+cast<F32>(c-a)*t;
            let v: F32 = cast<F32>(b)+cast<F32>(d-b)*s;
            ak_line(frame,x,y,u,v,color);
            ak_line(frame,x,y+1.0,u,v+1.0,color);
            x = u; y = v;
        }
    }

    fn ak_graph_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let box_: AkRect = ak_graph_box(vp);
        let x: I32 = box_.x;
        let y: I32 = box_.y;
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let nodes: &Buffer<AkShaderNode> = &app.doc.live.scene.world.entities[slot].shader;
        if y-vp.y >= 140 {
            let preview: AkRect = AkRect(x+6,y-100,108,97);
            let lib: &AkMeshLibrary = &app.doc.library;
            ak_rect(&mut canvas.frame,preview,0xff101b26);
            ak_mat_sphere(&mut canvas.frame,preview,lib,ak_edit_material(lib,slot),ak_edit_surface_base(lib,slot));
        }
        let mut count: USize = len(nodes);
        if count == 0 { count = 1; }
        ak_rect(&mut canvas.frame,box_,0xff0f1924);
        for j in 0..cast<USize>((box_.h-43)/22) {
            for i in 0..cast<USize>((box_.w-128)/22) {
                ak_pixel(&mut canvas.frame,x+135+cast<I32>(i)*22,y+12+cast<I32>(j)*22,0xff3d5066);
            }
        }
        ak_rect(&mut canvas.frame,AkRect(x,y,122,box_.h),0xff1a2938);
        ak_ui_button(canvas,AkRect(x+4,y+4,30,26),"<",false,true);
        ak_ui_button(canvas,AkRect(x+85,y+4,31,26),">",false,true);
        let per: USize = cast<USize>((box_.h-37)/26);
        let pages: USize = (49+per-1)/per;
        let mut page: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut page,cast<U64>(app.graph.page%pages+1));
        push(&mut page,U8(47));
        ak_text_unsigned(&mut page,cast<U64>(pages));
        ak_ui_text(canvas,AkRect(x+42,y+4,42,26),slice(&page,0,len(&page)),14,0xff9eead8);
        for j in 0..per {
            let op: USize = app.graph.page%pages*per+j+1;
            if op <= 49 {
                let r: AkRect = AkRect(x+5,y+35+cast<I32>(j)*26,111,24);
                ak_rect(&mut canvas.frame,r,0xff26394c);
                ak_ui_text(canvas,AkRect(r.x+7,r.y,102,24),utf8_bytes(ak_shader_name(cast<U32>(op))),14,0xffd0e0ec);
            }
        }
        let selected: USize = app.graph.selected;
        for i in 0..count {
            let node: AkShaderNode = ak_graph_get(nodes,i);
            let rect: AkRect = ak_graph_node_box(app,box_,node,i);
            if rect.w == 0 { continue; }
            for j in 0..ak_shader_inputs(node.op) {
                let id: USize = cast<USize>(node.pins[j]);
                if id == 0 { continue; }
                let src: AkRect = ak_graph_node_box(app,box_,nodes[id],id);
                if src.w != 0 { ak_graph_link(&mut canvas.frame,src.x+110,src.y+13,rect.x+7,rect.y+36+cast<I32>(j)*21,0xff4dd7c1); }
            }
        }
        let labels: Array<Utf8,7> = array<Array<Utf8,7>>("Base RGB","Roughness","Metallic","Emission","Occlusion","Opacity","Normal TS");
        let inputs: Array<Utf8,3> = array<Array<Utf8,3>>("A","B","C");
        for i in 0..count {
            let node: AkShaderNode = ak_graph_get(nodes,i);
            let rect: AkRect = ak_graph_node_box(app,box_,node,i);
            if rect.w == 0 { continue; }
            let mut color: U32 = 0xff344c66;
            if i == 0 { color = 0xff614784; }
            if selected == i { color = 0xff126658; }
            ak_rect(&mut canvas.frame,rect,0xff213143);
            ak_rect(&mut canvas.frame,AkRect(rect.x,rect.y,rect.w,25),color);
            ak_ui_text(canvas,AkRect(rect.x+7,rect.y,97,25),utf8_bytes(ak_shader_name(node.op)),14,0xffe6f3ff);
            if i != 0 {
                ak_rect(&mut canvas.frame,AkRect(rect.x+105,rect.y+8,10,10),0xff71f5d6);
                if i == selected && app.drag.axis == 7 {
                    ak_graph_link(&mut canvas.frame,rect.x+110,rect.y+13,app.graph.start_x+app.graph.dx,app.graph.start_y+app.graph.dy,0xfff8b96d);
                }
            }
            if node.op == 1 || node.op == 41 {
                let mut v: AkVec3 = node.value;
                if node.op == 41 { v = ak_shader_splat(v.x); }
                ak_rect(&mut canvas.frame,AkRect(rect.x+6,rect.y+30,104,13),ak_raster_mix(0,v,1.0,&app.doc.library.linear));
            }
            for j in 0..ak_shader_inputs(node.op) {
                let py: I32 = rect.y+36+cast<I32>(j)*21;
                let mut tint: U32 = 0xff7c91a9;
                if node.pins[j] != 0 { tint = 0xff62e3c9; }
                ak_rect(&mut canvas.frame,AkRect(rect.x+3,py-5,10,10),tint);
                let label: AkRect = AkRect(rect.x+20,py-10,94,20);
                if i == 0 { ak_ui_text(canvas,label,utf8_bytes(labels[j]),14,0xffdce7f1); }
                else { ak_ui_text(canvas,label,utf8_bytes(inputs[j]),14,0xffcbdbe9); }
            }
        }
        if selected != 0 && selected < len(nodes) {
            for i in 0..3 {
                let r: AkRect = ak_graph_value(box_,i);
                let text: Buffer<U8> = ak_property_decimal(cast<F64>(ak_edit_axis(nodes[selected].value,i)),true);
                ak_rect(&mut canvas.frame,r,0xff293a4c);
                ak_ui_text(canvas,AkRect(r.x+6,r.y,r.w-10,r.h),slice(&text,0,len(&text)),15,0xffadead8);
            }
            ak_ui_button(canvas,AkRect(x+392,y+box_.h-35,72,28),"Delete",false,true);
        } else {
            ak_ui_text(canvas,AkRect(x+131,y+box_.h-35,box_.w-135,28),utf8_bytes("Drag output to input    /    RMB disconnect    /    Drag grid to pan"),14,0xffa4becf);
        }
    }

    fn ak_graph_drag(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, release: Bool) -> Unit {
        let box_: AkRect = ak_graph_box(vp);
        app.graph.dx = x-app.graph.start_x;
        app.graph.dy = y-app.graph.start_y;
        let axis: USize = app.drag.axis;
        if axis == 8 {
            app.graph.pan_x = cast<I32>(ak_math_clamp(cast<F32>(app.graph.pan_x+app.graph.dx),-8192.0,8192.0));
            app.graph.pan_y = cast<I32>(ak_math_clamp(cast<F32>(app.graph.pan_y+app.graph.dy),-8192.0,8192.0));
            app.graph.start_x = x; app.graph.start_y = y;
        }
        if !release { return; }
        app.drag = zero<AkDrag>();
        if !ak_mat_visible(&*app) || axis == 8 { return; }
        let id: USize = app.graph.selected;
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let count: USize = len(&app.doc.live.scene.world.entities[slot].shader);
        if axis == 6 && (app.graph.dx != 0 || app.graph.dy != 0) {
            let node: AkShaderNode = ak_graph_get(&app.doc.live.scene.world.entities[slot].shader,id);
            let dx: I32 = app.graph.dx;
            let dy: I32 = app.graph.dy;
            ak_graph_change(&mut app.doc,4,id,0,0,zero<AkVec3>(),node.x+dx,node.y+dy);
        }
        if axis != 7 || id == 0 || id >= count { return; }
        for k in 0..count {
            let i: USize = count-1-k;
            let n: AkShaderNode = app.doc.live.scene.world.entities[slot].shader[i];
            let r: AkRect = ak_graph_node_box(&*app,box_,n,i);
            if r.w == 0 { continue; }
            for j in 0..ak_shader_inputs(n.op) {
                if ak_rect_hit(AkRect(r.x,r.y+26+cast<I32>(j)*21,38,21),x,y) {
                    ak_graph_change(&mut app.doc,2,i,j,cast<U32>(id),zero<AkVec3>(),0,0);
                    return;
                }
            }
        }
    }

    fn ak_graph_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        if vp.w < 490 || vp.h < 468 || !ak_mat_visible(&*app) { return false; }
        if ak_rect_hit(ak_graph_button(vp),x,y) {
            app.sky_panel = false;
            app.land.open = false;
            app.graph.open = !app.graph.open;
            app.material_panel = false;
            return true;
        }
        let box_: AkRect = ak_graph_box(vp);
        if !app.graph.open || !ak_rect_hit(box_,x,y) { return false; }
        let px: I32 = x-box_.x;
        let py: I32 = y-box_.y;
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let mut count: USize = len(&app.doc.live.scene.world.entities[slot].shader);
        if count == 0 { count = 1; }
        if px < 122 {
            let per: USize = cast<USize>((box_.h-37)/26);
            let pages: USize = (49+per-1)/per;
            if py < 35 {
                if px < 60 { app.graph.page = (app.graph.page+pages-1)%pages; }
                else { app.graph.page = (app.graph.page+1)%pages; }
                return true;
            }
            let op: USize = app.graph.page%pages*per+cast<USize>((py-35)/26)+1;
            if op <= 49 && py < 35+cast<I32>(per)*26 {
                let n: AkShaderNode = ak_shader_node(cast<U32>(op),16+cast<I32>((count-1)%3)*130-app.graph.pan_x,
                    12+cast<I32>(((count-1)/3)%3)*100-app.graph.pan_y);
                if ak_graph_change(&mut app.doc,1,0,0,n.op,n.value,n.x,n.y) { app.graph.selected = count; }
            }
            return true;
        }
        let selected: USize = app.graph.selected;
        if selected > 0 && selected < count && py >= box_.h-39 {
            if px >= 392 && px < 464 {
                if ak_graph_change(&mut app.doc,5,selected,0,0,zero<AkVec3>(),0,0) { app.graph.selected = 0; }
                return true;
            }
            for i in 0..3 {
                if ak_rect_hit(ak_graph_value(box_,i),x,y) {
                    let v: AkVec3 = app.doc.live.scene.world.entities[slot].shader[selected].value;
                    app.field_ = 154+i;
                    app.text = ak_property_decimal(cast<F64>(ak_edit_axis(v,i)),false);
                    app.caret = AkCaret(len(&app.text),0);
                    return true;
                }
            }
        }
        app.graph.start_x = x; app.graph.start_y = y; app.graph.dx = 0; app.graph.dy = 0;
        app.drag = zero<AkDrag>();
        app.drag.axis = 8;
        app.drag.button = button;
        for k in 0..count {
            let i: USize = count-1-k;
            let n: AkShaderNode = ak_graph_get(&app.doc.live.scene.world.entities[slot].shader,i);
            let r: AkRect = ak_graph_node_box(&*app,box_,n,i);
            if !ak_rect_hit(r,x,y) { continue; }
            app.graph.selected = i;
            if button != 1 {
                app.drag = zero<AkDrag>();
                for j in 0..ak_shader_inputs(n.op) {
                    if ak_rect_hit(AkRect(r.x,r.y+26+cast<I32>(j)*21,38,21),x,y) { ak_graph_change(&mut app.doc,2,i,j,0,zero<AkVec3>(),0,0); }
                }
            } else if i > 0 && px+box_.x >= r.x+95 && y < r.y+26 { app.drag.axis = 7; }
            else { app.drag.axis = 6; }
            return true;
        }
        app.graph.selected = 0;
        return true;
    }
}
