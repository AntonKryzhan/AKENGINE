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
    fn ak_ai_tile_tool(r: AkRect, i: USize) -> AkRect {
        if r.w < 736 {
            if i < 3 { return AkRect(r.x+cast<I32>(i)*(r.w/3),r.y,r.w/3-4,27); }
            return AkRect(r.x+cast<I32>(i-3)*(r.w/5),r.y+31,r.w/5-4,27);
        }
        let w: I32 = (r.w-16)/8;
        let mut x: I32 = r.x+cast<I32>(i)*w;
        if i >= 3 { x = x+8; }
        if i >= 6 { x = x+8; }
        return AkRect(x,r.y,w-4,27);
    }
    fn ak_ai_routing_tool(r: AkRect, i: USize) -> AkRect {
        let w: I32 = ak_ui_min(r.w/6,80);
        return AkRect(r.x+cast<I32>(i)*w,ak_ai_tile_tool(r,7).y+31,w-4,27);
    }
    fn ak_ai_routing_enabled(app: &AkEditor, i: USize) -> Bool {
        if i == 5 { return true; }
        if i == 4 { return app.doc.live.scene.world.routing.mode != 1; }
        return !app.play.active && (i != 2 || app.doc.live.scene.world.nav_tiles.mode != 2);
    }
    fn ak_ai_routing_controls(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let mut labels: Array<Utf8,6> = array<Array<Utf8,6>>("Auto route","A*","HPA*","Flow Fields","Overlay","Sim LOD");
        if r.w < 480 { labels[0] = "Auto"; labels[3] = "Flow"; labels[4] = "View"; }
        if r.w < 432 { labels[5] = "LOD"; }
        let mode: U32 = app.doc.live.scene.world.routing.mode;
        for i in 0..6 {
            let b: AkRect = ak_ai_routing_tool(r,i);
            let enabled: Bool = ak_ai_routing_enabled(app,i);
            let active: Bool = mode == cast<U32>(i) || (i == 4 && enabled && !app.ai.hide_routing);
            ak_ui_button(canvas,b,labels[i],active,enabled);
            if active && !enabled { ak_designer_outline(&mut canvas.frame,b,r,0xff558bc4); }
        }
    }
    fn ak_ai_routing_press(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        for i in 0..6 {
            if !ak_rect_hit(ak_ai_routing_tool(r,i),x,y) || !ak_ai_routing_enabled(&*app,i) { continue; }
            if i == 5 { app.ai.simulation = true; app.inspector = 0; return; }
            if i == 4 { app.ai.hide_routing = !app.ai.hide_routing; return; }
            let mut routing: AkNavRouting = ak_nav_routing(app.doc.live.scene.world.routing);
            if routing.mode == cast<U32>(i) { return; }
            routing.mode = cast<U32>(i);
            let agent: AkEntityId = app.doc.live.selected;
            let target: AkEntityId = app.ai.preview_goal;
            let keep: Bool = app.ai.revision == app.doc.live.revision && app.ai.route_agent.index == agent.index &&
                app.ai.route_agent.generation == agent.generation && ak_ecs_row(&app.doc.live.scene.world,target) != 0;
            if !ak_ai_routing_apply(&mut app.doc,routing) { return; }
            // Switching strategies should keep the selected corridor, including
            // an explicit nav.path destination that differs from the AI target.
            if keep {
                let name: Buffer<U8> = ak_ai_number(cast<USize>(target.index));
                ak_ai_preview_path(&mut app.doc,&mut app.ai,slice(&name,0,len(&name)));
            } else if ak_ecs_row(&app.doc.live.scene.world,agent) != 0 {
                let goal: AkEntityId = app.doc.live.scene.world.entities[cast<USize>(agent.index)-1].goal;
                if ak_ecs_row(&app.doc.live.scene.world,goal) != 0 { ak_ai_preview_path(&mut app.doc,&mut app.ai,utf8_bytes("")); }
            }
            return;
        }
    }
    fn ak_ai_sim_zone(vp: AkRect) -> AkRect {
        let width: I32 = ak_ui_min(vp.w-12,904);
        return AkRect(vp.x+(vp.w-width)/2,vp.y+6,width,vp.h-12);
    }
    fn ak_ai_sim_tool(r: AkRect, i: USize) -> AkRect {
        let w: I32 = ak_ui_min(r.w/5,114);
        let mut x: I32 = r.x+cast<I32>(i)*w;
        if i == 4 { x = r.x+r.w-w; }
        return AkRect(x,r.y,w-4,27);
    }
    fn ak_ai_sim_press(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        for i in 0..5 {
            if !ak_rect_hit(ak_ai_sim_tool(r,i),x,y) { continue; }
            if i == 0 { app.ai.simulation = false; app.inspector = 0; return; }
            if app.play.active { return; }
            let mut p: AkSimPolicy = ak_sim_policy(app.doc.live.scene.world.sim_policy);
            if i == 4 { p = ak_sim_policy(zero<AkSimPolicy>()); }
            else { p.mode = cast<U32>(i-1); }
            ak_ai_sim_apply(&mut app.doc,&mut app.ai,p);
            return;
        }
    }
    fn ak_ai_sim_selected(world: &AkWorld, id: AkEntityId, text: &mut Buffer<U8>) -> Unit {
        let slot: USize = ak_sim_slot(world,id);
        if slot == 0 || ak_ecs_row(world,id) == 0 { return; }
        let m: &AkSimSlot = &world.schedule.members[slot-1];
        if m.id.index != id.index || m.tier > 3 { return; }
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Near","Mid","Far","Background");
        ak_text_append(text,utf8_bytes("Selected #")); ak_text_unsigned(text,cast<U64>(id.index));
        ak_text_append(text,utf8_bytes("    /    ")); ak_text_append(text,utf8_bytes(names[cast<USize>(m.tier)]));
        if m.pinned { ak_text_append(text,utf8_bytes("    /    Pinned")); }
    }
    fn ak_ai_sim_draw(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let world: &AkWorld = &app.doc.live.scene.world;
        let p: AkSimPolicy = ak_sim_policy(world.sim_policy);
        let mut labels: Array<Utf8,5> = array<Array<Utf8,5>>("< Nav map","Off","AI","AI + scripts","Defaults");
        if r.w < 440 { labels[0] = "Nav"; labels[3] = "All"; labels[4] = "Reset"; }
        for i in 0..5 {
            let b: AkRect = ak_ai_sim_tool(r,i);
            let active: Bool = i == cast<USize>(p.mode)+1;
            ak_ui_button(canvas,b,labels[i],active,i == 0 || !app.play.active);
            if active && app.play.active { ak_designer_outline(&mut canvas.frame,b,r,0xff558bc4); }
        }
        let live: Bool = app.play.active && p.mode != 0 && world.schedule.tick != 0;
        let mut s: AkSimStats = zero<AkSimStats>();
        let mut text: Buffer<U8> = ak_text_copy(utf8_bytes("Simulation LOD    /    "));
        if p.mode == 0 { ak_text_append(&mut text,utf8_bytes("Off")); }
        else if live {
            s = world.schedule.stats;
            ak_text_append(&mut text,utf8_bytes("Tick ")); ak_text_unsigned(&mut text,world.schedule.tick);
        } else { ak_text_append(&mut text,utf8_bytes("Preview")); }
        ak_ui_text(canvas,AkRect(r.x+5,r.y+31,r.w-10,28),slice(&text,0,len(&text)),16,0xff89e4d7);
        let mut cols: I32 = 4;
        if r.w < 520 { cols = 3; }
        if r.w < 390 { cols = 2; }
        let h: I32 = ak_ui_min(38,ak_ui_max(18,(r.h-71)/(6+12/cols)));
        let wide: Bool = r.w >= 440;
        let mut w: I32 = r.w/4;
        if wide { w = ak_ui_min(144,r.w/5); }
        let mut y: I32 = r.y+61;
        if y+h > r.y+r.h { return; }
        let mut headers: Array<Utf8,4> = array<Array<Utf8,4>>("Tier","Edge (m)","Ticks","Count");
        let mut legend: Utf8 = "Population share";
        if !live { headers[3] = "Rate"; legend = "Relative rate"; }
        if w < 118 && live { legend = "Share"; }
        for i in 0..4 {
            ak_ui_text(canvas,AkRect(r.x+5+cast<I32>(i)*w,y,w-6,h),utf8_bytes(headers[i]),14,0xff93adbf);
        }
        if wide { ak_ui_text(canvas,AkRect(r.x+4*w,y,r.w-4*w,h),utf8_bytes(legend),14,0xff93adbf); }
        let mut tiers: Array<Utf8,4> = array<Array<Utf8,4>>("Near","Mid","Far","Background");
        if w < 100 { tiers[3] = "BG"; }
        let colors: Array<U32,4> = array<Array<U32,4>>(0xff82e2c6,0xff8acbff,0xffbaa2f1,0xffb3bdcc);
        let edges: Array<F32,3> = array<Array<F32,3>>(p.near_,p.mid,p.far_);
        let intervals: Array<U32,4> = array<Array<U32,4>>(1,p.medium,p.distant,p.background);
        let counts: Array<USize,4> = array<Array<USize,4>>(s.near_,s.medium,s.distant,s.background);
        let total: USize = s.near_+s.medium+s.distant+s.background;
        for i in 0..4 {
            y = y+h;
            if y+h > r.y+r.h { return; }
            ak_rect(&mut canvas.frame,AkRect(r.x,y,r.w,h-2),0xff192e41);
            ak_ui_text(canvas,AkRect(r.x+5,y,w-6,h),utf8_bytes(tiers[i]),14,colors[i]);
            if i < 3 { text = ak_property_decimal(cast<F64>(edges[i]),true); }
            else { text = ak_text_copy(utf8_bytes("-")); }
            ak_ui_text(canvas,AkRect(r.x+w+5,y,w-6,h),slice(&text,0,len(&text)),14,0xffd5e7ee);
            resize(&mut text,0); ak_text_unsigned(&mut text,cast<U64>(intervals[i]));
            ak_ui_text(canvas,AkRect(r.x+w*2+5,y,w-6,h),slice(&text,0,len(&text)),14,0xffd5e7ee);
            resize(&mut text,0);
            if live { ak_text_unsigned(&mut text,cast<U64>(counts[i])); }
            else {
                text = ak_property_decimal(floor(10000.0/cast<F64>(intervals[i])+0.5)/100.0,true);
                push(&mut text,U8(37));
            }
            ak_ui_text(canvas,AkRect(r.x+w*3+5,y,w-6,h),slice(&text,0,len(&text)),14,colors[i]);
            if wide {
                let bar: AkRect = AkRect(r.x+4*w,y+h/2-4,r.w-4*w-10,7);
                ak_rect(&mut canvas.frame,bar,0xff101f2c);
                if !live || (total != 0 && counts[i] != 0) {
                    let mut fill: I32 = ak_ui_max(1,bar.w/cast<I32>(intervals[i]));
                    if live { fill = ak_ui_max(1,cast<I32>(cast<USize>(bar.w)*counts[i]/total)); }
                    ak_rect(&mut canvas.frame,AkRect(bar.x,bar.y,fill,bar.h),colors[i]);
                }
            }
        }
        y = y+h+10;
        if !live {
            let mut hints: Array<Utf8,4> = array<Array<Utf8,4>>("AI schedules agent updates.","All includes scripts.",
                "Edit scene settings in Inspector.","Press Play to see live counts.");
            if p.mode == 0 { hints[3] = "Select AI or All to enable LOD."; }
            if r.w >= 440 {
                hints[1] = "AI + scripts also schedules script updates.";
                if p.mode == 0 { hints[3] = "Select AI or AI + scripts to enable LOD."; }
            }
            for i in 0..4 {
                if y+h > r.y+r.h { return; }
                ak_ui_text(canvas,AkRect(r.x+5,y,r.w-10,h),utf8_bytes(hints[i]),14,0xffbed3e3);
                y = y+h;
            }
            return;
        }
        let metrics: Array<Utf8,12> = array<Array<Utf8,12>>("Due","Ran","Deferred","Forced","Work","Over","Paths","Waiting","Oldest","Pinned","Tests","Total");
        let values: Array<USize,12> = array<Array<USize,12>>(s.due,s.ran,s.deferred,s.forced,s.spent,s.over,s.paths,s.waiting,s.oldest,s.pinned,s.tests,total);
        let cell: I32 = r.w/cols;
        for i in 0..12 {
            if y+h > r.y+r.h { return; }
            let x: I32 = r.x+cast<I32>(i)%cols*cell;
            let mut tint: U32 = 0xffc7dae3;
            if (i == 2 || i == 3 || i == 5 || i == 7) && values[i] != 0 { tint = 0xffffc38e; }
            ak_ui_text(canvas,AkRect(x+5,y,64,h),utf8_bytes(metrics[i]),14,0xff93adbf);
            resize(&mut text,0); ak_text_unsigned(&mut text,cast<U64>(values[i]));
            if cell >= 210 && (i == 4 || i == 6 || i == 8) {
                let mut cap: U32 = p.budget;
                if i == 6 { cap = p.paths; }
                if i == 8 { cap = p.delay; }
                ak_text_append(&mut text,utf8_bytes(" / ")); ak_text_unsigned(&mut text,cast<U64>(cap));
            }
            ak_ui_text(canvas,AkRect(x+70,y,cell-71,h),slice(&text,0,len(&text)),14,tint);
            if cast<I32>(i)%cols == cols-1 { y = y+h; }
        }
        if y+h <= r.y+r.h {
            resize(&mut text,0); ak_ai_sim_selected(world,app.doc.live.selected,&mut text);
            ak_ui_text(canvas,AkRect(r.x+5,y,r.w-10,h),slice(&text,0,len(&text)),14,0xff89e4d7);
        }
    }
    fn ak_ai_tile_enabled(app: &AkEditor, tiled: Bool, i: USize) -> Bool {
        if i < 6 { return !app.play.active && (i != 2 || app.doc.live.scene.world.routing.mode != 2); }
        return tiled && (i == 6 || ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0);
    }
    fn ak_ai_tile_controls(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect) -> AkRect {
        let t: AkNavTiling = ak_nav_tiling(app.doc.live.scene.world.nav_tiles);
        let tiled: Bool = ak_nav_tiled(&app.doc.live.scene.world);
        let mut labels: Array<Utf8,8> = array<Array<Utf8,8>>("Auto tiles","Streaming","Single","16 cells","32 cells","64 cells","Grid","Focus");
        if r.w < 350 { labels[3] = "16"; labels[4] = "32"; labels[5] = "64"; }
        let active: Array<Bool,8> = array<Array<Bool,8>>(t.mode == 0,t.mode == 1,t.mode == 2,t.side == 16,t.side == 32,t.side == 64,
            tiled && !app.ai.hide_grid,tiled && app.ai.local_view);
        for i in 0..8 {
            let b: AkRect = ak_ai_tile_tool(r,i);
            let enabled: Bool = ak_ai_tile_enabled(app,tiled,i);
            ak_ui_button(canvas,b,labels[i],active[i],enabled);
            if i < 6 && active[i] && !enabled { ak_designer_outline(&mut canvas.frame,b,r,0xff558bc4); }
        }
        ak_ai_routing_controls(canvas,app,r);
        let y: I32 = ak_ai_routing_tool(r,4).y+32;
        return AkRect(r.x,y,r.w,r.y+r.h-y);
    }
    fn ak_ai_tile_press(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        let tiled: Bool = ak_nav_tiled(&app.doc.live.scene.world);
        for i in 0..8 {
            if !ak_rect_hit(ak_ai_tile_tool(r,i),x,y) || !ak_ai_tile_enabled(&*app,tiled,i) { continue; }
            if i == 6 { app.ai.hide_grid = !app.ai.hide_grid; return; }
            if i == 7 { app.ai.local_view = !app.ai.local_view; return; }
            let mut t: AkNavTiling = ak_nav_tiling(app.doc.live.scene.world.nav_tiles);
            if i < 3 { t.mode = cast<U32>(i); }
            else { t.side = U32(16) << cast<U32>(i-3); }
            ak_ai_tile_apply(&mut app.doc,t);
            return;
        }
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
    // Focus can leave either end of a route segment outside the panel.
    fn ak_ai_clip_axis(a: F32, delta: F32, low: F32, high: F32, start: &mut F32, end: &mut F32) -> Bool {
        if delta == 0.0 { return a >= low && a <= high; }
        let t0: F32 = (low-a)/delta; let t1: F32 = (high-a)/delta;
        *start = ak_pc_max(*start,ak_pc_min(t0,t1));
        *end = ak_pc_min(*end,ak_pc_max(t0,t1));
        return *start <= *end;
    }
    fn ak_ai_route_segment(canvas: &mut AkCanvas, r: AkRect, a: AkRect, b: AkRect) -> Unit {
        let x: F32 = cast<F32>(a.x); let y: F32 = cast<F32>(a.y);
        let dx: F32 = cast<F32>(b.x-a.x); let dy: F32 = cast<F32>(b.y-a.y);
        let mut start: F32 = 0.0; let mut end: F32 = 1.0;
        let left: F32 = cast<F32>(r.x); let right: F32 = cast<F32>(r.x+r.w-1);
        let top: F32 = cast<F32>(r.y); let bottom: F32 = cast<F32>(r.y+r.h-2);
        if !ak_ai_clip_axis(x,dx,left,right,&mut start,&mut end) || !ak_ai_clip_axis(y,dy,top,bottom,&mut start,&mut end) { return; }
        let x0: F32 = ak_math_clamp(x+dx*start,left,right); let y0: F32 = ak_math_clamp(y+dy*start,top,bottom);
        let x1: F32 = ak_math_clamp(x+dx*end,left,right); let y1: F32 = ak_math_clamp(y+dy*end,top,bottom);
        ak_line(&mut canvas.frame,x0,y0,x1,y1,0xffffc366);
        ak_line(&mut canvas.frame,x0,y0+1.0,x1,y1+1.0,0xffffc366);
    }
    fn ak_ai_route_draw(canvas: &mut AkCanvas, map: AkNavMap, r: AkRect, path: &AkRoute) -> Unit {
        for i in 0..len(&path.points) {
            let p: AkRect = ak_ai_map_point(map,path.points[i]);
            if i != 0 {
                let a: AkRect = ak_ai_map_point(map,path.points[i-1]);
                ak_ai_route_segment(canvas,r,a,p);
            }
            ak_ai_map_mark(canvas,r,p,3,0xffffedaa);
        }
    }
    fn ak_ai_tile_stats(canvas: &mut AkCanvas, r: AkRect, m: &AkNavMesh, capacity: U32) -> AkRect {
        let stats: AkNavTileStats = m.tile_stats;
        let names: Array<Utf8,8> = array<Array<Utf8,8>>("Ready ","Queued ","Dirty ","Clipped ","Built ","Reused ","Evicted ","Seams ");
        let counts: Array<U64,8> = array<Array<U64,8>>(cast<U64>(stats.resident),cast<U64>(stats.queued),cast<U64>(stats.dirty),
            cast<U64>(stats.clipped),stats.built,stats.reused,stats.evicted,cast<U64>(stats.seams));
        let mut cols: USize = 4;
        if r.w < 456 { cols = 2; }
        if r.w >= 928 { cols = 8; }
        let w: I32 = r.w/cast<I32>(cols);
        let h: I32 = cast<I32>(8/cols)*22;
        if r.h < h+40 { return r; }
        ak_rect(&mut canvas.frame,AkRect(r.x,r.y,r.w,h),0xff192c3c);
        let mut text: Buffer<U8> = buffer<U8>(0);
        for i in 0..8 {
            let at: AkRect = AkRect(r.x+5+w*cast<I32>(i%cols),r.y+22*cast<I32>(i/cols),w-6,22);
            let mut color: U32 = 0xffc7dae3;
            if i == 0 { color = 0xff8ce6c1; }
            if i == 7 { color = 0xff57effa; }
            if i == 2 && stats.dirty != 0 { color = 0xffff8890; }
            if i == 3 && stats.clipped != 0 { color = 0xffffc366; }
            resize(&mut text,0); ak_text_append(&mut text,utf8_bytes(names[i])); ak_text_unsigned(&mut text,counts[i]);
            if i == 0 { push(&mut text,U8(47)); ak_text_unsigned(&mut text,cast<U64>(capacity)); }
            ak_ui_text(canvas,at,slice(&text,0,len(&text)),14,color);
        }
        return AkRect(r.x,r.y+h,r.w,r.h-h);
    }
    fn ak_ai_map_polys(canvas: &mut AkCanvas, r: AkRect, map: AkNavMap, m: &AkNavMesh, start: USize, end: USize) -> Unit {
        for i in start..end {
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
    }
    fn ak_ai_map_tiles(canvas: &mut AkCanvas, r: AkRect, map: AkNavMap, m: &AkNavMesh, size: F32, grid: Bool) -> Unit {
        for i in 0..len(&m.tiles) {
            let t: &AkNavTile = &m.tiles[i];
            let x: F32 = cast<F32>(t.x)*size; let z: F32 = cast<F32>(t.z)*size;
            let a: AkRect = ak_ai_map_point(map,AkVec3(x,0.0,z+size));
            let b: AkRect = ak_ai_map_point(map,AkVec3(x+size,0.0,z));
            let box_: AkRect = AkRect(a.x,a.y,b.x-a.x+1,b.y-a.y+1);
            let clipped: AkRect = ak_ui_clip(box_,r);
            if clipped.w == 0 || clipped.h == 0 { continue; }
            if t.dirty {
                ak_rect(&mut canvas.frame,clipped,0xff402735);
                if box_.w > 3 && box_.h > 3 { ak_designer_outline(&mut canvas.frame,ak_ui_inset(box_,1),r,0xffff8890); }
                continue;
            }
            if t.base <= len(&m.polys) && len(&t.polys) <= len(&m.polys)-t.base {
                ak_ai_map_polys(canvas,r,map,m,t.base,t.base+len(&t.polys));
            }
            if grid { ak_designer_outline(&mut canvas.frame,box_,r,0xff6887ab); }
        }
        // Each opening appends a reciprocal pair after all internal portals.
        if !grid || m.tile_stats.seams > len(&m.edges)/2 { return; }
        let first: USize = len(&m.edges)-m.tile_stats.seams*2;
        for i in 0..m.tile_stats.seams {
            let edge: AkNavPortal = m.edges[first+i*2];
            let a: AkRect = ak_ai_map_point(map,edge.left); let b: AkRect = ak_ai_map_point(map,edge.right);
            let seam: AkRect = AkRect(ak_ui_min(a.x,b.x)-1,ak_ui_min(a.y,b.y)-1,ak_ui_max(a.x-b.x,b.x-a.x)+2,ak_ui_max(a.y-b.y,b.y-a.y)+2);
            ak_rect(&mut canvas.frame,ak_ui_clip(seam,r),0xff57effa);
        }
    }
    // Sample at screen-space intervals. Drawing is read-only and bounded by
    // viewport area, independent of world size and unselected agent count.
    fn ak_ai_flow_arrows(canvas: &mut AkCanvas, r: AkRect, map: AkNavMap, m: &AkNavMesh, q: &AkSearch, goal: AkNavHit) -> Unit {
        if goal.poly == 0 || map.scale <= 0.0 || r.w < 24 || r.h < 24 { return; }
        let gap: I32 = ak_ui_max(24,ak_ui_max(r.w/52,r.h/36));
        let height: USize = cast<USize>(r.h/gap); let width: USize = cast<USize>(r.w/gap);
        let x0: I32 = r.x+(r.w%gap+gap)/2; let y0: I32 = r.y+(r.h%gap+gap)/2;
        for row in 0..height {
            let y: F32 = cast<F32>(y0+cast<I32>(row)*gap);
            for col in 0..width {
                let x: F32 = cast<F32>(x0+cast<I32>(col)*gap);
                let spot: AkVec3 = AkVec3((x-map.x)/map.scale,goal.point.y,(map.y-y)/map.scale);
                let hit: AkNavHit = ak_nav_ground(m,spot);
                if hit.poly == 0 { continue; }
                let dir: AkVec3 = ak_flow_vector(m,&q.flow,hit.poly,hit.point,goal);
                if dir.x*dir.x+dir.z*dir.z < 0.5 { continue; }
                let u: F32 = dir.x; let v: F32 = -dir.z;
                let tx: F32 = x+u*6.0; let ty: F32 = y+v*6.0;
                ak_line(&mut canvas.frame,x-u*6.0,y-v*6.0,tx,ty,0xff64b79e);
                ak_line(&mut canvas.frame,tx,ty,tx-4.0*u+3.0*v,ty-4.0*v-3.0*u,0xff93efbe);
                ak_line(&mut canvas.frame,tx,ty,tx-4.0*u-3.0*v,ty-4.0*v+3.0*u,0xff93efbe);
            }
        }
    }

    fn ak_ai_map_gate(canvas: &mut AkCanvas, r: AkRect, a: AkRect, b: AkRect) -> Unit {
        let x: I32 = ak_ui_min(a.x,b.x); let y: I32 = ak_ui_min(a.y,b.y);
        let w: I32 = ak_ui_max(a.x,b.x)-x; let h: I32 = ak_ui_max(a.y,b.y)-y;
        ak_rect(&mut canvas.frame,ak_ui_clip(AkRect(x-1,y-1,w+3,h+3),r),0xffc399ff);
        ak_ai_map_mark(canvas,r,a,2,0xffe6d6ff);
        ak_ai_map_mark(canvas,r,b,2,0xffe6d6ff);
    }
    fn ak_ai_map_gates(canvas: &mut AkCanvas, r: AkRect, map: AkNavMap, m: &AkNavMesh, q: &AkSearch) -> Unit {
        if m.tile_stats.seams > len(&m.edges)/2 { return; }
        let first: USize = len(&m.edges)-m.tile_stats.seams*2;
        for i in 0..len(&q.corridor) {
            let via: USize = q.corridor[i];
            if via <= first || via > len(&m.edges) { continue; }
            let e: AkNavPortal = m.edges[via-1];
            ak_ai_map_gate(canvas,r,ak_ai_map_point(map,e.left),ak_ai_map_point(map,e.right));
        }
    }

    // Play shares search scratch across agents. Derive crossings from the
    // selected route's stable stamps instead of reading another agent's edges.
    fn ak_ai_live_gates(canvas: &mut AkCanvas, r: AkRect, map: AkNavMap, route: &AkRoute, size: F32) -> Unit {
        if len(&route.tiles) < 2 || size <= 0.0 { return; }
        let mut j: USize = 1;
        for i in 1..len(&route.tiles) {
            let a: AkNavKey = route.tiles[i-1].key; let b: AkNavKey = route.tiles[i].key;
            let x: F32 = cast<F32>(ak_ui_max(a.x,b.x))*size;
            let z: F32 = cast<F32>(ak_ui_max(a.z,b.z))*size;
            while j < len(&route.points) {
                let p: AkVec3 = route.points[j-1]; let d: AkVec3 = ak_geo_subtract(route.points[j],p);
                let mut t: F32 = -1.0;
                if a.x != b.x && d.x != 0.0 { t = (x-p.x)/d.x; }
                if a.z != b.z && d.z != 0.0 { t = (z-p.z)/d.z; }
                if t >= -0.00001 && t <= 1.00001 {
                    let v: AkVec3 = ak_geo_add(p,ak_geo_scale(d,t));
                    if v.x >= x-0.001 && v.z >= z-0.001 && v.x <= x+size+0.001 && v.z <= z+size+0.001 {
                        let mark: AkRect = ak_ai_map_point(map,v);
                        ak_ai_map_mark(canvas,r,mark,4,0xffc399ff);
                        break;
                    }
                }
                j = j+1;
            }
        }
    }

    fn ak_ai_routing_stats(canvas: &mut AkCanvas, area: AkRect, q: &AkSearch, mode: U32) -> AkRect {
        let mut r: AkRect = area;
        let mut line: AkRect = AkRect(r.x+486,r.y-32,r.w-490,27);
        if r.w < 728 {
            if r.h < 70 { return area; }
            line = AkRect(r.x+5,r.y,r.w-10,22);
            r.y = r.y+22; r.h = r.h-22;
        }
        let mut labels: Array<Utf8,5> = array<Array<Utf8,5>>("Queries ","Expanded ","Failed ","","");
        let mut counts: Array<U64,5> = array<Array<U64,5>>(q.queries,q.expanded,q.failed,0,0);
        let mut tint: U32 = 0xffc7dae3;
        if mode == 2 || (mode == 0 && q.hpa.searches != 0 && q.flow.uses == 0) {
            labels = array<Array<Utf8,5>>("HPA* ","Expanded ","Refined ","Built ","Hits ");
            counts = array<Array<U64,5>>(q.hpa.searches,q.hpa.expanded,q.hpa.refined,q.hpa.builds,q.hpa.hits);
            tint = 0xffd5baff;
        } else if mode == 3 || (mode == 0 && q.flow.uses != 0 && q.hpa.searches == 0) {
            labels = array<Array<Utf8,5>>("Fields ","Hits ","Uses ","Expanded ","KiB ");
            counts = array<Array<U64,5>>(q.flow.builds,q.flow.hits,q.flow.uses,q.flow.expanded,(q.flow.bytes+1023)/1024);
            tint = 0xff93efbe;
        } else if mode == 0 && q.flow.uses != 0 {
            labels = array<Array<Utf8,5>>("HPA* ","Flow ","Fields ","Hits ","Expanded ");
            counts = array<Array<U64,5>>(q.hpa.searches,q.flow.uses,q.flow.builds,q.flow.hits,q.expanded);
        }
        let mut text: Buffer<U8> = buffer<U8>(0);
        for i in 0..5 {
            if len(utf8_bytes(labels[i])) == 0 { break; }
            resize(&mut text,0); ak_text_append(&mut text,utf8_bytes(labels[i])); ak_text_unsigned(&mut text,counts[i]);
            let mut width: I32 = 0;
            for k in 0..len(&text) {
                let at: USize = ak_ui_glyph(canvas,cast<U32>(text[k]),14);
                width = width+canvas.glyphs[at].glyph.advance64;
            }
            if width > line.w*64 { break; }
            let step: I32 = ak_ui_text(canvas,line,slice(&text,0,len(&text)),14,tint)+18;
            line.x = line.x+step; line.w = line.w-step;
        }
        return r;
    }

    fn ak_ai_map(canvas: &mut AkCanvas, app: &AkEditor, area: AkRect, m: &AkNavMesh) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        let scene: &AkScene = &app.doc.live.scene;
        let t: AkNavTiling = ak_nav_tiling(scene.world.nav_tiles);
        let mut r: AkRect = area;
        if app.play.active { r = ak_ai_routing_stats(canvas,area,&app.play.game.ai.search,scene.world.routing.mode); }
        else { r = ak_ai_routing_stats(canvas,area,&app.ai.search,scene.world.routing.mode); }
        let size: F32 = cast<F32>(m.side)*m.profile.cell;
        if size > 0.0 { r = ak_ai_tile_stats(canvas,r,m,t.capacity); }
        let mut left: F32 = 0.0; let mut right: F32 = 0.0;
        let mut low: F32 = 0.0; let mut high: F32 = 0.0;
        if size > 0.0 && len(&m.tiles) != 0 {
            if app.ai.local_view && ak_ecs_row(&scene.world,id) != 0 {
                let p: AkVec3 = ak_ai_foot(scene,m,id);
                let reach: F32 = 1.5*size;
                left = p.x-reach; right = p.x+reach; low = p.z-reach; high = p.z+reach;
            } else {
                for i in 0..len(&m.tiles) {
                    let x: F32 = cast<F32>(m.tiles[i].x)*size; let z: F32 = cast<F32>(m.tiles[i].z)*size;
                    if i == 0 { left = x; right = x+size; low = z; high = z+size; }
                    left = ak_pc_min(left,x); right = ak_pc_max(right,x+size);
                    low = ak_pc_min(low,z); high = ak_pc_max(high,z+size);
                }
            }
        } else if len(&m.polys) != 0 {
            left = m.polys[0].center.x; right = left; low = m.polys[0].center.z; high = low;
            for i in 0..len(&m.polys) {
                let p: AkNavPoly = m.polys[i];
                left = ak_pc_min(left,p.center.x-p.half_x); right = ak_pc_max(right,p.center.x+p.half_x);
                low = ak_pc_min(low,p.center.z-p.half_z); high = ak_pc_max(high,p.center.z+p.half_z);
            }
        }
        if right <= left || high <= low {
            if m.tile_stats.queued > 0 { ak_label(canvas,r,"Building navigation tiles",0xffa7d6e5); }
            else { ak_label(canvas,AkRect(r.x+18,r.y+12,r.w-36,36),"No walkable surface. Select a floor or add a surface.",0xffc7dae3); }
            return;
        }
        let scale: F32 = ak_pc_min(cast<F32>(r.w-32)/(right-left),cast<F32>(r.h-32)/(high-low));
        let map: AkNavMap = AkNavMap(cast<F32>(r.x+r.w/2)-(left+right)*0.5*scale,cast<F32>(r.y+r.h/2)+(low+high)*0.5*scale,scale);
        if size > 0.0 { ak_ai_map_tiles(canvas,r,map,m,size,!app.ai.hide_grid); }
        else { ak_ai_map_polys(canvas,r,map,m,0,len(&m.polys)); }
        let mut brain: USize = 0;
        if app.play.active { brain = ak_ai_find(&app.play.game.ai,id); }
        let mut goal: AkEntityId = zero<AkEntityId>();
        let mut distance: F32 = 0.0;
        let mut partial: Bool = false; let mut method: U32 = 0;
        if ak_ecs_row(&scene.world,id) != 0 {
            let selected: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            goal = selected.goal;
            if size > 0.0 && selected.agent.mode == 0 {
                let p: AkRect = ak_ai_map_point(map,ak_ai_foot(scene,m,id));
                ak_designer_outline(&mut canvas.frame,AkRect(p.x-5,p.y-5,11,11),r,0xff61ffbf);
            }
            if app.play.active && brain != 0 {
                let mind: &AkMind = &app.play.game.ai.minds[brain-1];
                goal = mind.target;
                if mind.route.status == 1 && ak_route_valid(m,&mind.route) {
                    distance = mind.route.length; partial = mind.route.partial; method = mind.route.method;
                    if !app.ai.hide_routing && method == 2 { ak_ai_live_gates(canvas,r,map,&mind.route,size); }
                    if !app.ai.hide_routing && method == 3 && mind.field_epoch == m.epoch {
                        ak_ai_flow_arrows(canvas,r,map,m,&app.play.game.ai.search,mind.field_goal);
                    }
                    ak_ai_route_draw(canvas,map,r,&mind.route);
                }
            } else if !app.play.active && app.ai.route_agent.index == id.index && app.ai.route_agent.generation == id.generation &&
                app.ai.route.status == 1 && ak_route_valid(m,&app.ai.route) {
                goal = app.ai.preview_goal; distance = app.ai.route.length; method = app.ai.route.method;
                if !app.ai.hide_routing && app.ai.route.epoch == m.epoch {
                    if method == 2 { ak_ai_map_gates(canvas,r,map,m,&app.ai.search); }
                    if method == 3 { ak_ai_flow_arrows(canvas,r,map,m,&app.ai.search,app.ai.preview_hit); }
                }
                ak_ai_route_draw(canvas,map,r,&app.ai.route);
            }
            if ak_ecs_row(&scene.world,goal) != 0 {
                ak_ai_map_mark(canvas,r,ak_ai_map_point(map,ak_ai_foot(scene,m,goal)),5,0xffff8890);
            }
        }
        let mut count: USize = len(&app.ai.agents);
        if app.play.active { count = len(&app.play.game.ai.minds); }
        for row in 0..count {
            let mut agent: AkEntityId = zero<AkEntityId>();
            if app.play.active { agent = app.play.game.ai.minds[row].id; }
            else { agent = app.ai.agents[row]; }
            if ak_ecs_row(&scene.world,agent) == 0 { continue; }
            let p: AkRect = ak_ai_map_point(map,ak_ai_foot(scene,m,agent));
            ak_ai_map_mark(canvas,r,p,5,0xff112231);
            let mut tint: U32 = 0xff85c4ff;
            if id.index == agent.index { tint = 0xff61ffbf; }
            ak_ai_map_mark(canvas,r,p,4,tint);
        }
        let mut info: Buffer<U8> = buffer<U8>(0);
        if size > 0.0 {
            if app.play.active { ak_text_append(&mut info,utf8_bytes("Live    ")); }
            else { ak_text_append(&mut info,utf8_bytes("Preview    ")); }
            let width: Buffer<U8> = ak_property_decimal(cast<F64>(size),true);
            ak_text_append(&mut info,slice(&width,0,len(&width))); ak_text_append(&mut info,utf8_bytes(" m / tile     "));
        }
        if distance > 0.0 {
            let value: Buffer<U8> = ak_property_decimal(cast<F64>(distance),true);
            if method == 1 { ak_text_append(&mut info,utf8_bytes("A*  ")); }
            if method == 2 { ak_text_append(&mut info,utf8_bytes("HPA*  ")); }
            if method == 3 { ak_text_append(&mut info,utf8_bytes("Flow  ")); }
            if partial { ak_text_append(&mut info,utf8_bytes("Current leg  ")); }
            else { ak_text_append(&mut info,utf8_bytes("Route  ")); }
            ak_text_append(&mut info,slice(&value,0,len(&value))); ak_text_append(&mut info,utf8_bytes(" m     "));
        }
        // Fit each count as a whole so a clipped digit cannot change its meaning.
        let labels: Array<Utf8,4> = array<Array<Utf8,4>>("Polygons  ","Portals  ","Regions  ","Spans  ");
        let counts: Array<USize,4> = array<Array<USize,4>>(len(&m.polys),len(&m.edges)/2,m.regions,m.walked);
        let mut line: AkRect = AkRect(r.x+5,r.y+r.h+3,r.w-10,32);
        let mut advance: I32 = ak_ui_text(canvas,line,slice(&info,0,len(&info)),14,0xffa7d6e5);
        for i in 0..4 {
            if i == 3 && size == 0.0 { break; }
            line.x = line.x+advance; line.w = line.w-advance;
            resize(&mut info,0); ak_text_append(&mut info,utf8_bytes(labels[i])); ak_text_unsigned(&mut info,cast<U64>(counts[i]));
            let mut width: I32 = 0;
            for k in 0..len(&info) {
                let at: USize = ak_ui_glyph(canvas,cast<U32>(info[k]),14);
                width = width+canvas.glyphs[at].glyph.advance64;
            }
            if width > line.w*64 { break; }
            advance = ak_ui_text(canvas,line,slice(&info,0,len(&info)),14,0xffa7d6e5)+20;
        }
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
        if nav && app.ai.simulation { ak_ai_sim_draw(canvas,&*app,ak_ai_sim_zone(vp)); return; }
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
        else if ak_ai_routing_tool(r,4).y+72 > r.y+r.h { ak_label(canvas,r,"Enlarge the viewport",0xffd5e7ee); }
        else {
            let area: AkRect = ak_ai_tile_controls(canvas,&*app,r);
            if app.play.active {
                if app.play.game.ai.builds != 0 || app.play.game.ai.mesh.side > 0 { ak_ai_map(canvas,&*app,area,&app.play.game.ai.mesh); }
                else { ak_label(canvas,area,"Navigation idle. Add or enable an agent.",0xffc7dae3); }
            }
            else if ak_ai_preview(&mut app.doc,&mut app.ai,false) { ak_ai_map(canvas,&*app,area,&app.ai.mesh); }
            else { ak_label(canvas,area,"Unable to bake navigation",0xffff8890); }
        }
    }

    fn ak_ai_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        let r: AkRect = ak_ai_zone(vp);
        if r.h < 55 || r.w < 260 { return; }
        ak_editor_reset_message(app);
        if app.media.panel == 3 && app.ai.simulation { ak_ai_sim_press(app,ak_ai_sim_zone(vp),x,y); return; }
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
        if app.media.panel == 3 && ak_ai_routing_tool(r,4).y+72 <= r.y+r.h {
            ak_ai_tile_press(app,r,x,y);
            ak_ai_routing_press(app,r,x,y);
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
