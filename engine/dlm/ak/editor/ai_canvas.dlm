module ak.editor.ai_canvas
import ak.editor.media_canvas

native {
    fn ak_ai_tool(vp: AkRect, i: USize) -> AkRect {
        let mut cols: USize = 9;
        if vp.w < 810 { cols = 5; }
        if vp.w < 466 { cols = 3; }
        let w: I32 = (vp.w-10)/cast<I32>(cols);
        return AkRect(vp.x+7+cast<I32>(i%cols)*w,vp.y+6+cast<I32>(i/cols)*31,w-4,27);
    }
    fn ak_ai_zone(vp: AkRect) -> AkRect {
        let y: I32 = ak_ai_tool(vp,8).y+34;
        return AkRect(vp.x+6,y,vp.w-12,ak_ui_max(0,vp.y+vp.h-38-y));
    }
    fn ak_ai_footer(canvas: &mut AkCanvas, r: AkRect, info: &Buffer<U8>) -> Unit {
        ak_ui_text(canvas,AkRect(r.x+5,r.y+r.h+3,r.w-10,32),slice(info,0,len(info)),14,0xffa7d6e5);
    }
    fn ak_ai_node_rect(view: &AkAiEditor, r: AkRect, node: AkTask, key: USize) -> AkRect {
        let mut x: I32 = r.x+ak_ui_round(view.pan_x+node.x*view.zoom);
        let mut y: I32 = r.y+ak_ui_round(view.pan_y+node.y*view.zoom);
        if view.drag == 1 && key == view.selected { x = x+view.x-view.start_x; y = y+view.y-view.start_y; }
        return AkRect(x,y,ak_ui_round(146.0*view.zoom),ak_ui_round(55.0*view.zoom));
    }
    fn ak_ai_link(canvas: &mut AkCanvas, r: AkRect, a: AkRect, b: AkRect, color: U32) -> Unit {
        let x: I32 = a.x+a.w; let y: I32 = a.y+a.h/2; let z: I32 = b.y+b.h/2;
        let mid: I32 = (x+b.x)/2;
        ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(ak_ui_min(x,mid),y,ak_ui_max(mid-x,x-mid)+2,2),r),color);
        ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(mid,ak_ui_min(y,z),2,ak_ui_max(z-y,y-z)+2),r),color);
        ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(ak_ui_min(mid,b.x),z,ak_ui_max(b.x-mid,mid-b.x)+1,2),r),color);
    }
    fn ak_ai_node_color(state: U32) -> U32 {
        if state == 1 { return 0xffffc36f; }
        if state == 2 { return 0xff62e5af; }
        if state == 3 { return 0xffff8797; }
        return 0xff7992b6;
    }
    fn ak_ai_graph(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect, selected: USize) -> Unit {
        let view: &AkAiEditor = &app.ai;
        if selected == 0 {
            ak_label(canvas,AkRect(r.x+18,r.y+12,r.w-36,36),"Select an object and attach an agent",0xffa1bdcc);
            return;
        }
        let nodes: &Buffer<AkTask> = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].tasks;
        let mut brain: USize = 0;
        if app.play.active { brain = ak_ai_find(&app.play.game.ai,app.doc.live.selected); }
        let mut boxes: Array<AkRect,128> = zero<Array<AkRect,128>>();
        let mut states: Array<U32,128> = zero<Array<U32,128>>();
        for i in 0..len(nodes) {
            boxes[i] = ak_ai_node_rect(view,r,(*nodes)[i],i+1);
            if brain != 0 { states[i] = app.play.game.ai.minds[brain-1].states[i].status; }
        }
        for i in 1..len(nodes) {
            ak_ai_link(canvas,r,boxes[cast<USize>((*nodes)[i].parent)-1],boxes[i],ak_ai_node_color(states[i]));
        }
        for j in 0..len(nodes) {
            let mut i: USize = j;
            if j+1 == len(nodes) { i = selected-1; } else if j+1 == selected { i = len(nodes)-1; }
            let t: AkTask = (*nodes)[i]; let b: AkRect = boxes[i]; let visible: AkRect = ak_ui_clip(b,r);
            if visible.w == 0 || visible.h == 0 { continue; }
            let mut bg: U32 = 0xff1a3043; let mut line: U32 = 0xff3f5b73;
            if ak_task_children(t.kind) > 0 { bg = 0xff283857; }
            if selected == i+1 { bg = 0xff16484b; line = 0xff6bf2ce; }
            if view.link == i+1 { line = 0xffffc36f; }
            let stripe: U32 = ak_ai_node_color(states[i]);
            ak_rect(&mut canvas.frame,visible,bg);
            ak_designer_outline(&mut canvas.frame,b,r,line);
            ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(b.x+1,b.y+1,3,b.h-2),r),stripe);
            if ak_task_children(t.kind) != 0 {
                ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(b.x+b.w-10,b.y+b.h/2-5,10,11),r),0xff8be2d3);
            }
            if b.x < r.x || visible.h != b.h || visible.w < 28 { continue; }
            let mut label: Buffer<U8> = ak_ai_number(i+1);
            ak_text_append(&mut label,utf8_bytes("  ")); ak_text_append(&mut label,utf8_bytes(ak_task_name(t.kind)));
            let mut h: I32 = b.h;
            if b.h >= 40 { h = b.h/2; }
            ak_ui_text(canvas,AkRect(b.x+9,b.y+1,visible.w-19,h),slice(&label,0,len(&label)),cast<U32>(ak_ui_min(18,h-5)),0xffeff9fe);
            if h == b.h { continue; }
            let mut sub: Buffer<U8> = buffer<U8>(0);
            if brain != 0 { ak_text_append(&mut sub,utf8_bytes(ak_ai_status(states[i]))); }
            else if t.kind >= 16 && t.kind <= 19 {
                ak_text_append(&mut sub,utf8_bytes("B")); ak_text_unsigned(&mut sub,cast<U64>(t.slot)); ak_text_append(&mut sub,utf8_bytes("   "));
                let value: Buffer<U8> = ak_property_decimal(t.value,true); ak_text_append(&mut sub,slice(&value,0,len(&value)));
            } else if t.value != 0.0 { sub = ak_property_decimal(t.value,true); }
            else if ak_task_children(t.kind) != 0 { ak_text_append(&mut sub,utf8_bytes("Branch")); }
            else { ak_text_append(&mut sub,utf8_bytes("Leaf")); }
            ak_ui_text(canvas,AkRect(b.x+9,b.y+h,visible.w-19,h-1),slice(&sub,0,len(&sub)),13,stripe);
        }
        let mut info: Buffer<U8> = buffer<U8>(0);
        if brain != 0 {
            let m: &AkMind = &app.play.game.ai.minds[brain-1];
            ak_text_append(&mut info,utf8_bytes(ak_ai_status(m.status)));
            ak_text_append(&mut info,utf8_bytes("    Active  ")); ak_text_unsigned(&mut info,cast<U64>(m.active));
            ak_text_append(&mut info,utf8_bytes("    Events  ")); ak_text_unsigned(&mut info,m.emitted);
            let slot: USize = cast<USize>((*nodes)[selected-1].slot);
            ak_text_append(&mut info,utf8_bytes("    Blackboard  B")); ak_text_unsigned(&mut info,cast<U64>(slot));
            ak_text_append(&mut info,utf8_bytes(" = ")); os_append_decimal(&mut info,m.board[slot]);
        } else if view.link != 0 {
            ak_text_append(&mut info,utf8_bytes("Choose a child for node  ")); ak_text_unsigned(&mut info,cast<U64>(view.link));
        } else { ak_text_append(&mut info,utf8_bytes("Drag to move or pan    /    Wheel to zoom    /    Click an output, then its child to link")); }
        ak_ai_footer(canvas,r,&info);
    }

    record AkNavMap repr(C) { x: F32; y: F32; scale: F32; }
    fn ak_ai_map_point(map: AkNavMap, point: AkVec3) -> AkRect {
        return AkRect(ak_ui_round(map.x+point.x*map.scale),ak_ui_round(map.y-point.z*map.scale),1,1);
    }
    fn ak_ai_map_mark(canvas: &mut AkCanvas, r: AkRect, p: AkRect, size: I32, color: U32) -> Unit {
        ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(p.x-size,p.y-size,2*size+1,2*size+1),r),color);
    }
    fn ak_ai_route_draw(canvas: &mut AkCanvas, map: AkNavMap, r: AkRect, path: &AkRoute) -> Unit {
        for i in 0..len(&path.points) {
            let p: AkRect = ak_ai_map_point(map,path.points[i]);
            if i != 0 {
                let a: AkRect = ak_ai_map_point(map,path.points[i-1]);
                for j in 0..2 {
                    ak_line(&mut canvas.frame,cast<F32>(a.x),cast<F32>(a.y)+cast<F32>(j),cast<F32>(p.x),cast<F32>(p.y)+cast<F32>(j),0xffffc366);
                }
            }
            ak_ai_map_mark(canvas,r,p,3,0xffffedaa);
        }
    }
    fn ak_ai_map(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect, m: &AkNavMesh) -> Unit {
        if len(&m.polys) == 0 {
            ak_label(canvas,AkRect(r.x+18,r.y+12,r.w-36,36),"No walkable surface. Select a floor or add a surface.",0xffc7dae3);
            return;
        }
        let mut left: F32 = m.polys[0].center.x; let mut right: F32 = left;
        let mut low: F32 = m.polys[0].center.z; let mut high: F32 = low;
        for i in 0..len(&m.polys) {
            let p: AkNavPoly = m.polys[i];
            left = ak_pc_min(left,p.center.x-p.half_x); right = ak_pc_max(right,p.center.x+p.half_x);
            low = ak_pc_min(low,p.center.z-p.half_z); high = ak_pc_max(high,p.center.z+p.half_z);
        }
        let scale: F32 = ak_pc_min(cast<F32>(r.w-32)/(right-left),cast<F32>(r.h-32)/(high-low));
        let map: AkNavMap = AkNavMap(cast<F32>(r.x+r.w/2)-(left+right)*0.5*scale,cast<F32>(r.y+r.h/2)+(low+high)*0.5*scale,scale);
        for i in 0..len(&m.polys) {
            let p: AkNavPoly = m.polys[i];
            let a: AkRect = ak_ai_map_point(map,AkVec3(p.center.x-p.half_x,0.0,p.center.z+p.half_z));
            let b: AkRect = ak_ai_map_point(map,AkVec3(p.center.x+p.half_x,0.0,p.center.z-p.half_z));
            let box_: AkRect = AkRect(a.x,a.y,ak_ui_max(1,b.x-a.x),ak_ui_max(1,b.y-a.y));
            let mut fill: U32 = 0xff175351;
            if p.region%2 == 0 { fill = 0xff243f67; }
            if p.cost > 1.0 { fill = 0xff704a2a; }
            ak_rect(&mut canvas.frame,ak_ui_clip(box_,r),fill);
            if box_.w >= 4 && box_.h >= 4 { ak_designer_outline(&mut canvas.frame,box_,r,0xff3d8d91); }
        }
        let id: AkEntityId = app.doc.live.selected;
        let brain: USize = ak_ai_find(&app.play.game.ai,id);
        let mut goal: AkEntityId = zero<AkEntityId>();
        let mut distance: F32 = 0.0;
        let scene: &AkScene = &app.doc.live.scene;
        if ak_ecs_row(&scene.world,id) != 0 {
            goal = scene.world.entities[cast<USize>(id.index)-1].goal;
            if app.play.active && brain != 0 {
                let mind: &AkMind = &app.play.game.ai.minds[brain-1];
                goal = mind.target; distance = mind.route.length;
                ak_ai_route_draw(canvas,map,r,&mind.route);
            } else if !app.play.active && app.ai.route_agent.index == id.index && app.ai.route_agent.generation == id.generation {
                distance = app.ai.route.length;
                ak_ai_route_draw(canvas,map,r,&app.ai.route);
            }
            if ak_ecs_row(&scene.world,goal) != 0 {
                ak_ai_map_mark(canvas,r,ak_ai_map_point(map,ak_ai_foot(scene,m,goal)),5,0xffff8890);
            }
        }
        for row in 0..len(&scene.world.order) {
            let agent: AkEntityId = ak_ecs_id_at(&scene.world,row);
            if scene.world.entities[cast<USize>(agent.index)-1].agent.mode == 0 { continue; }
            let p: AkRect = ak_ai_map_point(map,ak_ai_foot(scene,m,agent));
            ak_ai_map_mark(canvas,r,p,5,0xff112231);
            let mut tint: U32 = 0xff85c4ff;
            if id.index == agent.index { tint = 0xff61ffbf; }
            ak_ai_map_mark(canvas,r,p,4,tint);
        }
        let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("Polygons  ")); ak_text_unsigned(&mut info,cast<U64>(len(&m.polys)));
        ak_text_append(&mut info,utf8_bytes("     Portals  ")); ak_text_unsigned(&mut info,cast<U64>(len(&m.edges)/2));
        ak_text_append(&mut info,utf8_bytes("     Regions  ")); ak_text_unsigned(&mut info,cast<U64>(m.regions));
        if distance > 0.0 {
            let value: Buffer<U8> = ak_property_decimal(cast<F64>(distance),true);
            ak_text_append(&mut info,utf8_bytes("     Route  ")); ak_text_append(&mut info,slice(&value,0,len(&value))); ak_text_append(&mut info,utf8_bytes(" m"));
        }
        ak_ai_footer(canvas,r,&info);
    }
    fn ak_ai_palette_item(r: AkRect, i: USize) -> AkRect {
        let mut cols: USize = 4;
        if r.w < 424 { cols = 3; }
        let w: I32 = ak_ui_min(135,(r.w-8)/cast<I32>(cols));
        let h: I32 = ak_ui_min(32,(r.h-6)/cast<I32>(24/cols));
        return AkRect(r.x+5+cast<I32>(i%cols)*w,r.y+4+cast<I32>(i/cols)*h,w-3,h-3);
    }
    fn ak_ai_draw(canvas: &mut AkCanvas, app: &mut AkEditor, vp: AkRect) -> Unit {
        let r: AkRect = ak_ai_zone(vp);
        ak_rect(&mut canvas.frame,vp,0xff142231);
        if r.h < 55 || r.w < 260 {
            ak_label(canvas,vp,"Enlarge the viewport",0xffd5e7ee); return;
        }
        let nav: Bool = app.media.panel == 3;
        let selected: USize = ak_ai_selected(&app.doc,&app.ai);
        let has: Bool = ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0;
        let mut labels: Array<Utf8,9> = array<Array<Utf8,9>>("Surface","Block","Area","Terrain","Ignore","Auto","Bake","Path","Behavior");
        if !nav {
            labels = array<Array<Utf8,9>>("+ Agent","<",ak_task_name(app.ai.choice),">","+ Child","Delete","Up","Down","Layout");
            if selected != 0 { labels[0] = "- Agent"; }
        }
        for i in 0..9 {
            let mut active: Bool = false; let mut enabled: Bool = !app.play.active && has;
            if nav {
                if i < 6 && has { active = app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].surface_nav.kind == cast<U32>((i+1)%6); }
                if i == 6 { enabled = !app.play.active; }
                if i == 8 { enabled = true; }
            } else {
                if i != 0 && selected == 0 { enabled = false; }
                if i >= 5 && i <= 7 && selected < 2 { enabled = false; }
                if i == 2 { active = true; }
            }
            ak_ui_button(canvas,ak_ai_tool(vp,i),labels[i],active,enabled);
        }
        ak_rect(&mut canvas.frame,r,0xff0d1824);
        if !nav {
            ak_ai_graph(canvas,&*app,r,selected);
            if app.ai.palette && !app.play.active {
                let last: AkRect = ak_ai_palette_item(r,23);
                ak_rect(&mut canvas.frame,AkRect(r.x,r.y,last.x+last.w-r.x+5,last.y+last.h-r.y+5),0xff112333);
                for i in 0..23 { ak_ui_button(canvas,ak_ai_palette_item(r,i),ak_task_name(cast<U32>(i+1)),app.ai.choice == cast<U32>(i+1),true); }
            }
        }
        else if app.play.active && app.play.game.ai.builds != 0 { ak_ai_map(canvas,&*app,r,&app.play.game.ai.mesh); }
        else if ak_ai_preview(&mut app.doc,&mut app.ai,false) { ak_ai_map(canvas,&*app,r,&app.ai.mesh); }
        else { ak_label(canvas,r,"Unable to bake navigation",0xffff8890); }
    }

    fn ak_ai_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        let r: AkRect = ak_ai_zone(vp);
        if r.h < 55 || r.w < 260 { return; }
        ak_editor_reset_message(app);
        if app.ai.palette {
            app.ai.palette = false;
            if !app.play.active {
                for i in 0..23 {
                    if ak_rect_hit(ak_ai_palette_item(r,i),x,y) { app.ai.choice = cast<U32>(i+1); return; }
                }
            }
            return;
        }
        let key: USize = ak_ai_selected(&app.doc,&app.ai);
        let id: AkEntityId = app.doc.live.selected;
        for i in 0..9 {
            if !ak_rect_hit(ak_ai_tool(vp,i),x,y) { continue; }
            app.ai.link = 0;
            if app.media.panel == 3 && i == 8 { ak_editor_media_panel(app,4); return; }
            if app.play.active { return; }
            if app.media.panel == 3 {
                if i == 6 { ak_ai_preview(&mut app.doc,&mut app.ai,true); }
                else if i == 7 { ak_ai_preview_path(&mut app.doc,&mut app.ai,utf8_bytes("")); }
                else { ak_ai_source(&mut app.doc,cast<U32>((i+1)%6),utf8_bytes("")); }
            } else if i == 0 {
                ak_ai_attach(&mut app.doc,&mut app.ai,utf8_bytes(""),key != 0);
                app.inspector = 0;
            } else if key != 0 {
                if i == 1 { app.ai.choice = (app.ai.choice+21)%23+1; }
                else if i == 2 && r.h >= 208 { app.ai.palette = true; }
                else if i == 2 || i == 3 { app.ai.choice = app.ai.choice%23+1; }
                else {
                    let ops: Array<U32,5> = array<Array<U32,5>>(1,2,5,6,4);
                    let t: AkTask = ak_task_default(app.ai.choice,cast<U32>(key));
                    if ak_ai_tree_edit(&mut app.doc,&mut app.ai,ops[i-4],key,t) {
                        app.inspector = 0;
                        if i == 8 { app.ai.pan_x = 0.0; app.ai.pan_y = 0.0; app.ai.zoom = 1.0; }
                    }
                }
            }
            return;
        }
        if app.media.panel != 4 || !ak_rect_hit(r,x,y) || key == 0 { return; }
        if app.ai.primary.index != id.index || app.ai.primary.generation != id.generation { app.ai.link = 0; }
        app.ai.primary = id; app.ai.drag_revision = app.doc.live.revision;
        app.ai.start_x = x; app.ai.start_y = y; app.ai.x = x; app.ai.y = y;
        let at: USize = cast<USize>(id.index)-1;
        let n: USize = len(&app.doc.live.scene.world.entities[at].tasks);
        for j in 0..n {
            let mut hit: USize = n-j;
            if j == 0 { hit = key; } else if hit == key { hit = n; }
            let mut t: AkTask = app.doc.live.scene.world.entities[at].tasks[hit-1];
            let b: AkRect = ak_ai_node_rect(&app.ai,r,t,hit);
            if !ak_rect_hit(b,x,y) { continue; }
            app.inspector = 0; app.ai.selected = hit;
            if app.play.active { return; }
            if app.ai.link != 0 {
                t.parent = cast<U32>(app.ai.link); app.ai.link = 0;
                ak_ai_tree_edit(&mut app.doc,&mut app.ai,3,hit,t);
            } else if x >= b.x+b.w-15 && ak_task_children(t.kind) != 0 { app.ai.link = hit; }
            else { app.ai.drag = 1; }
            return;
        }
        app.ai.link = 0; app.ai.drag = 2;
    }
    fn ak_ai_drag(app: &mut AkEditor, x: I32, y: I32, finish: Bool) -> Unit {
        if app.ai.drag == 2 {
            app.ai.pan_x = ak_audio_clamp(app.ai.pan_x+cast<F32>(x-app.ai.x),-65536.0,65536.0);
            app.ai.pan_y = ak_audio_clamp(app.ai.pan_y+cast<F32>(y-app.ai.y),-65536.0,65536.0);
        }
        app.ai.x = x; app.ai.y = y;
        if !finish { return; }
        let drag: U32 = app.ai.drag; app.ai.drag = 0;
        let id: AkEntityId = app.doc.live.selected; let key: USize = ak_ai_selected(&app.doc,&app.ai);
        if drag != 1 || app.play.active || key == 0 || key != app.ai.selected || app.ai.drag_revision != app.doc.live.revision ||
            app.ai.primary.index != id.index || app.ai.primary.generation != id.generation || (x == app.ai.start_x && y == app.ai.start_y) { return; }
        let mut t: AkTask = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].tasks[key-1];
        t.x = t.x+cast<F32>(x-app.ai.start_x)/app.ai.zoom;
        t.y = t.y+cast<F32>(y-app.ai.start_y)/app.ai.zoom;
        ak_ai_tree_edit(&mut app.doc,&mut app.ai,3,key,t);
    }
    fn ak_ai_zoom(view: &mut AkAiEditor, r: AkRect, x: I32, y: I32, up: Bool) -> Unit {
        let mut factor: F32 = 0.8;
        if up { factor = 1.25; }
        let next: F32 = ak_audio_clamp(view.zoom*factor,0.42,1.9);
        let dx: F32 = cast<F32>(x-r.x); let dy: F32 = cast<F32>(y-r.y);
        view.pan_x = dx-(dx-view.pan_x)*(next/view.zoom);
        view.pan_y = dy-(dy-view.pan_y)*(next/view.zoom);
        view.zoom = next;
    }
}
