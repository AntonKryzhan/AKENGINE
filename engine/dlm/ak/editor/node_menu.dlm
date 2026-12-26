module ak.editor.node_menu
import ak.editor.texgen_canvas

native {
    fn ak_nodes_mode(app: &AkEditor, vp: AkRect) -> USize {
        if app.play.active || app.graphics.open || app.project_panel || app.desk.menu != 0 || app.field_ != 0 ||
            app.pending != 0 || app.number.field_ != 0 || app.desk.split != 0 { return 0; }
        if app.tex.open {
            if app.tex.tab != 2 && app.tex.board && vp.w >= 630 && vp.h >= 340 { return 1; }
            return 0;
        }
        if vp.w >= 360 && vp.h >= 365 && app.land.open && app.terrain.page == 4 && ak_land_selected(&app.doc) &&
            !app.material_panel && !app.graph.open && !app.ui.open && app.media.panel == 0 { return 2; }
        return 0;
    }

    fn ak_nodes_board(mode: USize, vp: AkRect) -> AkRect {
        if mode == 1 { return ak_tex_board(vp); }
        return ak_land_board(vp);
    }

    fn ak_nodes_name(mode: USize, k: USize) -> Utf8 {
        if mode == 1 { return ak_tex_name(k); }
        return ak_land_name(k);
    }

    fn ak_nodes_allowed(app: &AkEditor, k: USize) -> Bool {
        let q: &AkNodeMenu = &app.nodes_menu;
        if q.mode == 1 {
            if k > 91 || len(&app.tex.graph.nodes) >= 256 || q.source > len(&app.tex.graph.nodes)*8 || q.dest > len(&app.tex.graph.nodes) { return false; }
            if q.dest != 0 && (q.pin >= ak_tex_pins(app.tex.graph.nodes[q.dest-1].kind) ||
                app.tex.graph.nodes[q.dest-1].pins[q.pin] != q.source || k == 51) { return false; }
            if q.source == 0 { return true; }
            return (k >= 6 && k <= 10) || k == 15 || k == 16 || (k >= 24 && k <= 52) || (k >= 63 && k <= 73) ||
                (k >= 75 && k <= 79) || (k >= 81 && k <= 83) || k == 86 || k == 89 || k == 90;
        }
        let s: &AkLandStudio = &app.terrain;
        if k == 0 || k > 127 || len(&s.nodes) >= 192 || q.source > len(&s.nodes) || q.dest > len(&s.nodes) { return false; }
        if k == 12 || k == 81 || k == 125 { for j in 0..len(&s.nodes) { if s.nodes[j].kind == k { return false; } } }
        if q.source != 0 && (ak_land_ports(k) == 0 || !ak_world_port(k,s.nodes[q.source-1].kind,false)) { return false; }
        if q.dest != 0 {
            let n: AkLandNode = s.nodes[q.dest-1];
            if q.pin >= ak_land_ports(n.kind) || !ak_world_port(n.kind,k,q.pin == 1) || (q.pin == 0 && n.a != q.source) ||
                (q.pin == 1 && n.b != q.source) { return false; }
        }
        return true;
    }

    fn ak_nodes_filter(app: &mut AkEditor) -> Unit {
        let mut results: Buffer<USize> = buffer<USize>(0);
        let mode: USize = app.nodes_menu.mode;
        let mut key: Buffer<U8> = buffer<U8>(0);
        for i in 0..len(&app.nodes_menu.query) {
            let ch: U8 = app.nodes_menu.query[i];
            if ch != 32 && ch != 95 && ch != 45 { push(&mut key,ak_asset_lower(ch)); }
        }
        let query: Slice<U8> = slice(&key,0,len(&key));
        for pass_ in 0..3 {
            for k in 0..128 {
                if !ak_nodes_allowed(&*app,k) { continue; }
                let name: Slice<U8> = utf8_bytes(ak_nodes_name(mode,k));
                let mut label: Buffer<U8> = buffer<U8>(0);
                for i in 0..len(name) { if name[i] != 32 { push(&mut label,ak_asset_lower(name[i])); } }
                if len(query) > len(&label) { continue; }
                let mut rank: USize = 2;
                if ak_text_equal(slice(&label,0,len(query)),query) {
                    rank = 1; if len(query) == len(&label) { rank = 0; }
                } else if !ak_text_contains(slice(&label,0,len(&label)),query) { continue; }
                if rank == pass_ { push(&mut results,k); }
            }
        }
        app.nodes_menu.results = move results; app.nodes_menu.selected = 0; app.nodes_menu.first = 0;
    }

    fn ak_nodes_open(app: &mut AkEditor, mode: USize, x: I32, y: I32, source: USize, dest: USize, pin: USize) -> Unit {
        app.nodes_menu = zero<AkNodeMenu>();
        app.nodes_menu.mode = mode; app.nodes_menu.x = x; app.nodes_menu.y = y;
        app.nodes_menu.source = source; app.nodes_menu.dest = dest; app.nodes_menu.pin = pin;
        if mode == 1 { app.tex.grip = 0; app.tex.wire = 0; }
        else { app.terrain.drag = 0; app.terrain.wire = 0; app.terrain.focused = true; }
        ak_nodes_filter(app);
    }

    fn ak_nodes_world(app: &AkEditor, mode: USize, at: USize) -> AkRect {
        if mode == 1 { return ak_nodes_origin(&app.tex,at); }
        return AkRect(app.terrain.nodes[at].x,app.terrain.nodes[at].y,118,94);
    }

    fn ak_nodes_distance(v: I32) -> I32 { if v < 0 { return -v; } return v; }

    fn ak_nodes_room(app: &AkEditor, mode: USize, x: I32, y: I32) -> AkRect {
        let mut limit: I32 = 8192; let mut w: I32 = 118; let mut h: I32 = 94;
        if mode == 1 { limit = 16000; w = 134; h = 77; }
        let count: USize = ak_nodes_count(app,mode);
        let mut best: AkRect = AkRect(ak_desk_clamp(x,-limit,limit),ak_desk_clamp(y,-limit,limit),w,h);
        let mut cost: I32 = 1000000;
        for row in 0..15 {
            let mut dy: I32 = cast<I32>((row+1)/2)*(h+18);
            if row%2 == 0 { dy = -dy; }
            for col in 0..15 {
                let mut dx: I32 = cast<I32>((col+1)/2)*(w+36);
                if col%2 == 0 { dx = -dx; }
                let score: I32 = ak_nodes_distance(dx)+ak_nodes_distance(dy);
                if score >= cost || ak_nodes_distance(x+dx) > limit || ak_nodes_distance(y+dy) > limit { continue; }
                let mut free_: Bool = true;
                for i in 0..count {
                    let r: AkRect = ak_nodes_world(app,mode,i);
                    if ak_nodes_distance(x+dx-r.x) < w+10 && ak_nodes_distance(y+dy-r.y) < h+10 { free_ = false; break; }
                }
                if free_ {
                    best.x = x+dx; best.y = y+dy; cost = score;
                    if score == 0 { return best; }
                }
            }
        }
        return best;
    }

    fn ak_nodes_overview(b: AkRect) -> AkRect { return AkRect(b.x+b.w-158,b.y+b.h-121,150,90); }

    fn ak_nodes_overview_bounds(app: &AkEditor, mode: USize) -> AkRect {
        let mut l: I32 = 16777216; let mut top: I32 = 16777216;
        let mut r: I32 = -16777216; let mut low: I32 = -16777216;
        for i in 0..ak_nodes_count(app,mode) {
            let box_: AkRect = ak_nodes_world(app,mode,i);
            if l > box_.x { l = box_.x; } if top > box_.y { top = box_.y; }
            if r < box_.x+box_.w { r = box_.x+box_.w; } if low < box_.y+box_.h { low = box_.y+box_.h; }
        }
        if l >= r || top >= low { return AkRect(0,0,500,300); }
        let mut unit: I32 = (r-l+64)/5+1;
        if unit*3 < low-top+64 { unit = (low-top+64)/3+1; }
        return AkRect(l+(r-l)/2-unit*5/2,top+(low-top)/2-unit*3/2,unit*5,unit*3);
    }

    fn ak_nodes_overview_draw(c: &mut AkCanvas, app: &AkEditor, mode: USize, b: AkRect) -> Unit {
        let r: AkRect = ak_nodes_overview(b);
        let area: AkRect = ak_nodes_overview_bounds(app,mode);
        let scale: F32 = cast<F32>(r.w)/cast<F32>(area.w);
        ak_rect(&mut c.frame,r,0xff0f1722);
        for i in 0..ak_nodes_count(app,mode) {
            let n: AkRect = ak_nodes_world(app,mode,i);
            let x: I32 = r.x+cast<I32>(floor(cast<F32>(n.x-area.x)*scale));
            let y: I32 = r.y+cast<I32>(floor(cast<F32>(n.y-area.y)*scale));
            let w: I32 = cast<I32>(floor(ak_geo_max_scalar(2.0,cast<F32>(n.w)*scale)));
            let h: I32 = cast<I32>(floor(ak_geo_max_scalar(2.0,cast<F32>(n.h)*scale)));
            let mut color: U32 = 0xff54748e;
            if (mode == 1 && app.tex.selected == i) || (mode == 2 && app.terrain.selected == i+1) { color = 0xffffc071; }
            else if mode == 2 && ak_land_output(app.terrain.nodes[i].kind) { color = 0xff4da389; }
            ak_rect(&mut c.frame,AkRect(x,y,w,h),color);
        }
        let mut px: I32 = app.terrain.pan_x; let mut py: I32 = app.terrain.pan_y; let mut zoom: F32 = app.terrain.zoom;
        if mode == 1 { px = app.tex.pan_x+10; py = app.tex.pan_y+8; zoom = cast<F32>(app.tex.zoom+100)*0.01; }
        let x: I32 = r.x+cast<I32>(floor((-cast<F32>(px)/zoom-cast<F32>(area.x))*scale));
        let y: I32 = r.y+cast<I32>(floor((-cast<F32>(py)/zoom-cast<F32>(area.y))*scale));
        let w: I32 = cast<I32>(floor(cast<F32>(b.w)*scale/zoom));
        let h: I32 = cast<I32>(floor(cast<F32>(b.h)*scale/zoom));
        let left: I32 = ak_desk_clamp(x,r.x,r.x+r.w-1); let top: I32 = ak_desk_clamp(y,r.y,r.y+r.h-1);
        let right: I32 = ak_desk_clamp(x+w,left+1,r.x+r.w); let bottom: I32 = ak_desk_clamp(y+h,top+1,r.y+r.h);
        ak_designer_outline(&mut c.frame,AkRect(left,top,right-left,bottom-top),r,0xff83e6dc);
    }

    fn ak_nodes_accept(app: &mut AkEditor, vp: AkRect) -> Bool {
        if !ak_nodes_commit(app,vp) { return false; }
        let mode: USize = app.nodes_menu.mode;
        let board: AkRect = ak_nodes_board(mode,vp);
        let id: USize = ak_nodes_count(&*app,mode)-1;
        let box_: AkRect = ak_nodes_box(&*app,mode,board,id);
        if box_.w == 0 || box_.x < board.x || box_.y < board.y || box_.x+box_.w > board.x+board.w || box_.y+box_.h > board.y+board.h {
            ak_nodes_fit(app,vp,mode,true);
        }
        app.nodes_menu.mode = 0;
        return true;
    }

    fn ak_nodes_commit(app: &mut AkEditor, vp: AkRect) -> Bool {
        let q: &AkNodeMenu = &app.nodes_menu;
        if q.selected >= len(&q.results) || q.mode == 0 || q.mode != ak_nodes_mode(&*app,vp) { return false; }
        let k: USize = q.results[q.selected];
        if !ak_nodes_allowed(&*app,k) { return false; }
        let board: AkRect = ak_nodes_board(q.mode,vp);
        if q.mode == 1 {
            let scale: I32 = 100+app.tex.zoom;
            let w: I32 = 134*scale/100; let h: I32 = 77*scale/100;
            let x: I32 = ak_desk_clamp(q.x-board.x-w/2,1,board.w-w-1);
            let y: I32 = ak_desk_clamp(q.y-board.y-h/2,1,board.h-h-1);
            let place: AkRect = ak_nodes_room(&*app,1,(x-10-app.tex.pan_x)*100/scale,(y-8-app.tex.pan_y)*100/scale);
            let t: &mut AkTexGen = &mut app.tex;
            let mut n: AkTexNode = ak_tex_node(k);
            n.p[29] = cast<F32>(place.x); n.p[30] = cast<F32>(place.y);
            n.p[31] = 1.0; n.pins[0] = q.source;
            if q.dest != 0 { t.graph.nodes[q.dest-1].pins[q.pin] = 1+8*len(&t.graph.nodes); }
            if !ak_tex_add(t,n) { return false; }
            t.tab = 0;
        } else {
            let x: F32 = cast<F32>(q.x-board.x-app.terrain.pan_x)/app.terrain.zoom-59.0;
            let y: F32 = cast<F32>(q.y-board.y-app.terrain.pan_y)/app.terrain.zoom-47.0;
            let place: AkRect = ak_nodes_room(&*app,2,cast<I32>(floor(x)),cast<I32>(floor(y)));
            let s: &mut AkLandStudio = &mut app.terrain;
            let old: USize = s.selected;
            if !ak_land_add_node(s,k,place.x,place.y) { return false; }
            let id: USize = len(&s.nodes);
            s.nodes[id-1].a = q.source;
            if q.dest != 0 && !ak_land_link(s,id,q.dest,q.pin) {
                resize(&mut s.nodes,id-1); ak_land_select_node(s,old); return false;
            }
            ak_land_preview(s);
        }
        return true;
    }

    fn ak_nodes_menu_box(q: &AkNodeMenu, vp: AkRect) -> AkRect {
        let w: I32 = 262; let h: I32 = 256;
        return AkRect(ak_desk_clamp(q.x+6,vp.x+6,vp.x+vp.w-w-6),ak_desk_clamp(q.y-36,vp.y+6,vp.y+vp.h-h-6),w,h);
    }

    fn ak_nodes_step(q: &mut AkNodeMenu, up: Bool) -> Unit {
        let count: USize = len(&q.results);
        if count == 0 { return; }
        if up { if q.selected == 0 { q.selected = count; } q.selected = q.selected-1; }
        else { q.selected = (q.selected+1)%count; }
        if q.first > q.selected { q.first = q.selected; }
        if q.first+7 <= q.selected { q.first = q.selected-6; }
    }

    fn ak_nodes_draw_menu(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let q: &AkNodeMenu = &app.nodes_menu;
        let r: AkRect = ak_nodes_menu_box(q,vp);
        let mut title: Utf8 = "Add node";
        if q.source != 0 { title = "Connect to"; }
        if q.dest != 0 { title = "Insert on wire"; }
        ak_rect(&mut c.frame,AkRect(r.x+3,r.y+4,r.w,r.h),0xff0a0e14);
        ak_rect(&mut c.frame,r,0xff55809a);
        ak_rect(&mut c.frame,AkRect(r.x+1,r.y+1,r.w-2,r.h-2),0xff1a2330);
        ak_ui_text(c,AkRect(r.x+12,r.y+2,r.w-94,26),utf8_bytes(title),15,0xffa3e6dc);
        let mut count: Buffer<U8> = buffer<U8>(0);
        if len(&q.results) != 0 { ak_text_unsigned(&mut count,cast<U64>(q.selected+1)); }
        else { push(&mut count,U8(48)); }
        ak_text_append(&mut count,utf8_bytes(" / ")); ak_text_unsigned(&mut count,cast<U64>(len(&q.results)));
        ak_ink_center(c,AkRect(r.x+r.w-83,r.y+2,76,26),slice(&count,0,len(&count)),13,0xff9caec2);
        ak_rect(&mut c.frame,AkRect(r.x+8,r.y+31,r.w-16,26),0xff0d1620);
        let mut search: Buffer<U8> = ak_text_copy(slice(&q.query,0,len(&q.query)));
        if len(&search) == 0 { ak_text_append(&mut search,utf8_bytes("Type to search...")); }
        else { push(&mut search,U8(124)); }
        ak_ui_text(c,AkRect(r.x+15,r.y+31,r.w-28,26),slice(&search,0,len(&search)),14,0xffc2dbef);
        if len(&q.results) == 0 { ak_ink_center(c,AkRect(r.x+4,r.y+69,r.w-8,30),utf8_bytes("No compatible nodes"),14,0xffffc17e); }
        for i in 0..7 {
            let j: USize = q.first+i;
            if j >= len(&q.results) { break; }
            let k: USize = q.results[j];
            let line: I32 = r.y+62+cast<I32>(i)*24;
            if q.selected == j { ak_rect(&mut c.frame,AkRect(r.x+7,line,r.w-14,23),0xff295680); }
            let mut color: U32 = 0xff75b9de;
            if q.mode == 2 && ak_land_output(k) { color = 0xff68dcaa; }
            if q.mode == 1 && ak_tex_ports(k) > 1 { color = 0xffffc579; }
            ak_rect(&mut c.frame,AkRect(r.x+13,line+7,4,10),color);
            ak_ui_text(c,AkRect(r.x+25,line,r.w-40,23),utf8_bytes(ak_nodes_name(q.mode,k)),14,0xffeff5fc);
        }
        ak_ink_center(c,AkRect(r.x+4,r.y+231,r.w-8,21),utf8_bytes("Enter   Select       Esc   Cancel"),12,0xffa6bace);
    }

    fn ak_nodes_count(app: &AkEditor, mode: USize) -> USize {
        if mode == 1 { return len(&app.tex.graph.nodes); }
        return len(&app.terrain.nodes);
    }

    fn ak_nodes_origin(t: &AkTexGen, i: USize) -> AkRect {
        let n: &AkTexNode = &t.graph.nodes[i];
        if n.p[31] > 0.0 { return AkRect(cast<I32>(floor(n.p[29])),cast<I32>(floor(n.p[30])),134,77); }
        return AkRect(cast<I32>(i%4)*170,cast<I32>(i/4)*112,134,77);
    }

    fn ak_nodes_fit(app: &mut AkEditor, vp: AkRect, mode: USize, focus: Bool) -> Unit {
        let board: AkRect = ak_nodes_board(mode,vp);
        if mode == 2 {
            let id: USize = app.terrain.selected;
            if focus && id > 0 && id <= len(&app.terrain.nodes) {
                let n: AkLandNode = app.terrain.nodes[id-1];
                app.terrain.zoom = 1.0; app.terrain.pan_x = board.w/2-59-n.x; app.terrain.pan_y = board.h/2-47-n.y;
            } else { ak_land_fit(&mut app.terrain,vp); }
            return;
        }
        let t: &mut AkTexGen = &mut app.tex;
        if len(&t.graph.nodes) == 0 { return; }
        let mut l: I32 = 16777216; let mut r: I32 = -16777216;
        let mut top: I32 = 16777216; let mut low: I32 = -16777216;
        for i in 0..len(&t.graph.nodes) {
            if focus && t.selected < len(&t.graph.nodes) && t.selected != i { continue; }
            let p: AkRect = ak_nodes_origin(&*t,i);
            if p.x < l { l = p.x; } if p.x+134 > r { r = p.x+134; }
            if p.y < top { top = p.y; } if p.y+77 > low { low = p.y+77; }
        }
        let mut zoom: I32 = ak_desk_clamp((board.w-24)*100/(r-l),1,100);
        zoom = ak_desk_clamp((board.h-22)*100/(low-top),1,zoom);
        t.zoom = zoom-100;
        t.pan_x = board.w/2-10-(l+(r-l)/2)*zoom/100;
        t.pan_y = board.h/2-8-(top+(low-top)/2)*zoom/100;
    }

    fn ak_nodes_link(app: &AkEditor, mode: USize, at: USize, pin: USize) -> USize {
        if mode == 1 { return app.tex.graph.nodes[at].pins[pin]; }
        if pin == 0 { return app.terrain.nodes[at].a; }
        return app.terrain.nodes[at].b;
    }

    fn ak_nodes_pins(app: &AkEditor, mode: USize, at: USize) -> USize {
        if mode == 1 { return ak_tex_pins(app.tex.graph.nodes[at].kind); }
        return ak_land_ports(app.terrain.nodes[at].kind);
    }

    // Assign a column after the deepest dependency without changing IDs or output ordering.
    fn ak_nodes_arrange(app: &mut AkEditor, vp: AkRect, mode: USize) -> Unit {
        let count: USize = ak_nodes_count(&*app,mode);
        if count == 0 { return; }
        let mut depth: Array<USize,256> = zero<Array<USize,256>>();
        let mut rows: Array<USize,257> = zero<Array<USize,257>>();
        let mut width: USize = 1; let mut height: USize = 1; let mut left: USize = count;
        while left > 0 {
            let before: USize = left;
            for i in 0..count {
                if depth[i] != 0 { continue; }
                let mut level: USize = 1;
                for j in 0..ak_nodes_pins(&*app,mode,i) {
                    let mut id: USize = ak_nodes_link(&*app,mode,i,j);
                    if id == 0 { continue; }
                    if mode == 1 { id = 1+(id-1)/8; }
                    if id > count || depth[id-1] == 0 { level = 0; break; }
                    if depth[id-1] >= level { level = depth[id-1]+1; }
                }
                if level == 0 { continue; }
                depth[i] = level; rows[level] = rows[level]+1; left = left-1;
                if width < level { width = level; } if height < rows[level] { height = rows[level]; }
            }
            if before == left { return; }
        }
        let mut taken: Array<USize,257> = zero<Array<USize,257>>();
        let mut limit: I32 = 16000; if mode == 1 { limit = 31800; }
        let dx: I32 = ak_desk_clamp(limit/cast<I32>(width),1,190);
        let dy: I32 = ak_desk_clamp(limit/cast<I32>(height),1,124);
        let mut changed: Bool = false;
        for i in 0..count {
            let level: USize = depth[i];
            let x: I32 = (2*cast<I32>(level)-cast<I32>(width)-1)*dx/2;
            let y: I32 = (2*cast<I32>(taken[level])+1-cast<I32>(rows[level]))*dy/2;
            taken[level] = taken[level]+1;
            if mode == 1 {
                let n: &mut AkTexNode = &mut app.tex.graph.nodes[i];
                if n.p[29] != cast<F32>(x) || n.p[30] != cast<F32>(y) || n.p[31] != 1.0 { changed = true; }
                n.p[29] = cast<F32>(x); n.p[30] = cast<F32>(y); n.p[31] = 1.0;
            } else { app.terrain.nodes[i].x = x; app.terrain.nodes[i].y = y; }
        }
        if mode == 1 && changed { ak_tex_changed(&mut app.tex); }
        if mode == 2 { ak_land_checkpoint(&mut app.terrain); }
        ak_nodes_fit(app,vp,mode,false);
    }

    fn ak_nodes_key(app: &mut AkEditor, vp: AkRect, event: &Array<U64,4>) -> Bool {
        let mode: USize = ak_nodes_mode(&*app,vp);
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) || mode != app.nodes_menu.mode {
            app.nodes_menu.mode = 0;
            if event[0] == 13 || event[0] == 12 { app.tex.wire = 0; app.terrain.wire = 0; }
        }
        if mode == 0 || event[0] != 10 { return false; }
        let key: U64 = event[1]; let mods: U32 = ak_input_modifiers(&app.input);
        if app.nodes_menu.mode != 0 {
            if event[2] != 0 { return true; }
            if key == 0x1ff1b { app.nodes_menu.mode = 0; }
            else if key == 0x1ff0d { ak_nodes_accept(app,vp); }
            else if key == 0x1ff52 || key == 0x1ff54 || key == 0x1ff09 { ak_nodes_step(&mut app.nodes_menu,key == 0x1ff52 || (key == 0x1ff09 && (mods&2) != 0)); }
            else {
                let count: USize = len(&app.nodes_menu.query);
                if key == 0x1ff08 && count > 0 { resize(&mut app.nodes_menu.query,count-1); }
                else if key >= 32 && key <= 126 && count < 26 && (mods&1) == 0 { push(&mut app.nodes_menu.query,cast<U8>(key)); }
                else { return true; }
                ak_nodes_filter(app);
            }
            return true;
        }
        if event[2] != 0 { return false; }
        if key == 0x1ff1b && (app.tex.grip == 300 || (mode == 1 && app.tex.wire != 0) || (mode == 2 && app.terrain.wire != 0)) {
            app.tex.grip = 0; app.tex.wire = 0; app.terrain.wire = 0; app.terrain.drag = 0; return true;
        }
        if app.tex.grip != 0 || app.tex.drag != 0 || app.terrain.drag != 0 { return false; }
        if mods == 1 && key == ak_input_ascii("l") { ak_nodes_arrange(app,vp,mode); return true; }
        if mods != 0 || (mode == 1 && app.tex.tab != 0 && key != 0x1ff50) { return false; }
        if key == ak_input_ascii("m") { app.node_overview = !app.node_overview; return true; }
        if key == 0x1ff50 || key == ak_input_ascii("f") { ak_nodes_fit(app,vp,mode,key != 0x1ff50); return true; }
        if key != 32 { return false; }
        let b: AkRect = ak_nodes_board(mode,vp);
        let mut source: USize = app.tex.wire;
        if mode == 2 { source = app.terrain.wire; }
        ak_nodes_open(app,mode,b.x+b.w/2,b.y+b.h/2,source,0,0);
        return true;
    }

    fn ak_nodes_box(app: &AkEditor, mode: USize, b: AkRect, i: USize) -> AkRect {
        if mode == 1 { return ak_tex_tile(&app.tex,b,i); }
        return ak_land_node_box(&app.terrain,b,app.terrain.nodes[i]);
    }

    fn ak_nodes_insert(app: &mut AkEditor, mode: USize, b: AkRect, x: I32, y: I32) -> Bool {
        for i in 0..ak_nodes_count(&*app,mode) {
            let dst: AkRect = ak_nodes_box(&*app,mode,b,i);
            if dst.w == 0 { continue; }
            let pins: USize = ak_nodes_pins(&*app,mode,i);
            for j in 0..pins {
                let link: USize = ak_nodes_link(&*app,mode,i,j);
                if link == 0 { continue; }
                let mut id: USize = link-1;
                if mode == 1 { id = id/8; }
                let src: AkRect = ak_nodes_box(&*app,mode,b,id);
                if src.w == 0 { continue; }
                let mut ax: I32 = src.x+src.w; let mut bx: I32 = dst.x;
                let mut ay: I32 = 0; let mut by: I32 = 0;
                if mode == 1 {
                    ay = ak_tex_socket(src,(link-1)%8,ak_tex_ports(app.tex.graph.nodes[id].kind));
                    by = ak_tex_socket(dst,j,pins);
                    ax = ak_desk_clamp(ax,b.x,b.x+b.w-1); bx = ak_desk_clamp(bx,b.x,b.x+b.w-1);
                    ay = ak_desk_clamp(ay,b.y,b.y+b.h-2); by = ak_desk_clamp(by,b.y,b.y+b.h-2);
                } else {
                    let a: AkRect = ak_land_port(src,2); let d: AkRect = ak_land_port(dst,j);
                    ax = a.x+7; ay = a.y+8; bx = d.x+7; by = d.y+8;
                }
                let mut px: F32 = cast<F32>(ax); let mut py: F32 = cast<F32>(ay);
                for k in 1..19 {
                    let t: F32 = cast<F32>(k)/18.0;
                    let u: F32 = cast<F32>(ax)+cast<F32>(bx-ax)*t;
                    let v: F32 = cast<F32>(ay)+cast<F32>(by-ay)*t*t*(3.0-2.0*t);
                    let dx: F32 = u-px; let dy: F32 = v-py;
                    let a: F32 = cast<F32>(x)-px; let d: F32 = cast<F32>(y)-py;
                    let f: F32 = ak_math_saturate((a*dx+d*dy)/ak_geo_max_scalar(0.001,dx*dx+dy*dy));
                    if (a-dx*f)*(a-dx*f)+(d-dy*f)*(d-dy*f) <= 36.0 {
                        ak_nodes_open(app,mode,x,y,link,i+1,j); return true;
                    }
                    px = u; py = v;
                }
            }
        }
        return false;
    }

    fn ak_nodes_pointer(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, type_: U64, button: U64) -> Bool {
        let mode: USize = ak_nodes_mode(&*app,vp);
        if app.nodes_menu.mode != mode { app.nodes_menu.mode = 0; }
        if mode == 0 { return false; }
        if app.nodes_menu.mode != 0 {
            let r: AkRect = ak_nodes_menu_box(&app.nodes_menu,vp);
            if type_ == 8 { ak_nodes_step(&mut app.nodes_menu,button == 1); return true; }
            let inside: Bool = ak_rect_hit(r,x,y);
            if type_ == 2 && (!inside || button != 1) { app.nodes_menu.mode = 0; return true; }
            if inside && (type_ == 2 || type_ == 4) && y >= r.y+62 && y < r.y+230 {
                let idx: USize = app.nodes_menu.first+cast<USize>((y-r.y-62)/24);
                if idx < len(&app.nodes_menu.results) {
                    app.nodes_menu.selected = idx;
                    if type_ == 2 { ak_nodes_accept(app,vp); }
                }
            }
            return true;
        }
        let b: AkRect = ak_nodes_board(mode,vp);
        let tex: Bool = mode == 1;
        let release: Bool = type_ == 3 && button == 1 && ((tex && app.tex.grip == 300) || (!tex && app.terrain.drag == 4));
        if !release && type_ != 2 { return false; }
        if !release && (app.tex.grip != 0 || app.terrain.drag != 0 || app.tex.drag != 0) { return false; }
        if tex && !release && b.w >= 294 && y >= vp.y+68 && y < vp.y+94 {
            let local: I32 = x-b.x-8;
            if local >= 83 && local < 151 { let wire: USize = app.tex.wire; ak_nodes_open(app,mode,b.x+b.w/2,b.y+b.h/2,wire,0,0); return true; }
            if local >= 154 && local < 198 { ak_nodes_fit(app,vp,mode,false); return true; }
            if local >= 201 && local < b.w-16 { ak_nodes_arrange(app,vp,mode); return true; }
        }
        if !ak_rect_hit(b,x,y) {
            if !release { return false; }
            if tex { app.tex.grip = 0; app.tex.wire = 0; } else { app.terrain.drag = 0; app.terrain.wire = 0; }
            return true;
        }
        let map_: AkRect = ak_nodes_overview(b);
        if app.node_overview && !release && button == 1 && ak_rect_hit(map_,x,y) {
            let a: AkRect = ak_nodes_overview_bounds(&*app,mode);
            let px: F32 = cast<F32>(a.x)+cast<F32>(x-map_.x)*cast<F32>(a.w)/cast<F32>(map_.w);
            let py: F32 = cast<F32>(a.y)+cast<F32>(y-map_.y)*cast<F32>(a.h)/cast<F32>(map_.h);
            if tex {
                let scale: F32 = cast<F32>(app.tex.zoom+100)*0.01;
                app.tex.pan_x = b.w/2-10-cast<I32>(floor(px*scale)); app.tex.pan_y = b.h/2-8-cast<I32>(floor(py*scale));
            } else {
                app.terrain.pan_x = b.w/2-cast<I32>(floor(px*app.terrain.zoom)); app.terrain.pan_y = b.h/2-cast<I32>(floor(py*app.terrain.zoom));
            }
            return true;
        }
        if !release && button != 3 { return false; }
        let count: USize = ak_nodes_count(&*app,mode);
        for at in 0..count {
            let i: USize = count-1-at;
            let r: AkRect = ak_nodes_box(&*app,mode,b,i);
            if r.w == 0 || r.x < b.x || r.y < b.y || r.x+r.w > b.x+b.w || r.y+r.h > b.y+b.h || !ak_rect_hit(r,x,y) { continue; }
            if !release { return false; }
            if !tex { return false; }
            app.tex.grip = 0;
            let wire: USize = app.tex.wire;
            if wire == 0 || (wire-1)/8 == i { return true; }
            app.tex.wire = 0;
            let rel: I32 = ak_desk_clamp(y-r.y-r.h/3,0,r.h-r.h/3-1);
            ak_tex_pick(&mut app.tex,i);
            app.tex.pin = cast<USize>(rel)*ak_tex_pins(app.tex.graph.nodes[i].kind)/cast<USize>(r.h-r.h/3);
            if !ak_tex_connect(&mut app.tex,wire) { app.notice = ak_text_copy(utf8_bytes("Link would create a cycle")); }
            return true;
        }
        if !release && ak_nodes_insert(app,mode,b,x,y) { return true; }
        let mut source: USize = 0;
        if release {
            if tex { source = app.tex.wire; } else { source = app.terrain.wire; }
        }
        ak_nodes_open(app,mode,x,y,source,0,0);
        return true;
    }

    fn ak_nodes_overlay(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let mode: USize = ak_nodes_mode(app,vp);
        if mode == 0 { return; }
        if mode == 1 && app.tex.grip == 300 && app.tex.wire != 0 && app.tex.wire <= len(&app.tex.graph.nodes)*8 {
            let t: &AkTexGen = &app.tex;
            let b: AkRect = ak_tex_board(vp);
            let id: USize = (t.wire-1)/8;
            let tile: AkRect = ak_tex_tile(t,b,id);
            let y: I32 = ak_tex_socket(tile,(t.wire-1)%8,ak_tex_ports(t.graph.nodes[id].kind));
            if ak_rect_hit(b,t.old_x,t.old_y) && ak_rect_hit(b,tile.x+tile.w-1,y) {
                ak_graph_link(&mut c.frame,tile.x+tile.w-1,y,t.old_x,t.old_y,0xffffc369);
            }
        }
        if app.node_overview { ak_nodes_overview_draw(c,app,mode,ak_nodes_board(mode,vp)); }
        if app.nodes_menu.mode == mode { ak_nodes_draw_menu(c,app,vp); }
    }
}
