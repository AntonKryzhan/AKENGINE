module ak.editor.land_canvas
import ak.editor.forest_panel
import ak.editor.land_size
import ak.editor.land_height
import ak.editor.land_erosion

native {
    fn ak_land_button(vp: AkRect, i: USize) -> AkRect { return AkRect(vp.x+8,vp.y+7+cast<I32>(i)*29,113,26); }
    fn ak_land_tab(vp: AkRect, i: USize) -> AkRect {
        if vp.w < 444 {
            let edges: Array<I32,8> = array<Array<I32,8>>(0,49,91,140,179,226,281,344);
            return AkRect(vp.x+8+edges[i],vp.y+39,edges[i+1]-edges[i]-2,27);
        }
        if i == 6 { return AkRect(vp.x+344,vp.y+39,92,27); }
        return AkRect(vp.x+8+cast<I32>(i)*56,vp.y+39,54,27);
    }
    fn ak_land_row(vp: AkRect, row: USize, col: USize, cols: USize) -> AkRect {
        let w: I32 = 234/cast<I32>(cols);
        return AkRect(vp.x+13+cast<I32>(col)*w,vp.y+76+cast<I32>(row)*28,w-3,25);
    }
    // The grid keeps its slot numbers after removal. Zero is always the procedural brush.
    fn ak_land_palette_box(vp: AkRect, action: USize) -> AkRect {
        let mut x: I32 = vp.x+vp.w-241;
        let y: I32 = vp.y+76;
        if action == 27 { return AkRect(x+138,y,89,25); }
        if vp.w < 505 { x = vp.x+14; }
        if action == 0 { return AkRect(x,y,78,25); }
        if action <= 20 { return AkRect(x+cast<I32>((action-1)%5)*46,y+51+cast<I32>((action-1)/5)*42,43,39); }
        if action == 21 { return AkRect(x+81,y,34,25); }
        if action == 22 { return AkRect(x,y+222,73,25); }
        if action == 23 { return AkRect(x+76,y+222,73,25); }
        if action == 24 { return AkRect(x+152,y+222,75,25); }
        if action == 25 { return AkRect(x+171,y,56,25); }
        if action == 26 { return AkRect(x+118,y,50,25); }
        return AkRect(x-6,y-5,239,288);
    }

    fn ak_land_palette_open(s: &AkLandStudio, vp: AkRect) -> Bool {
        // Start collapsed on narrow viewports to keep the brush settings accessible.
        if vp.w < 505 { return s.palette_fold; }
        return !s.palette_fold;
    }

    fn ak_land_palette_inside(s: &AkLandStudio, vp: AkRect, x: I32, y: I32) -> Bool {
        if s.page != 2 || vp.w < 360 || vp.h < 365 { return false; }
        if !ak_land_palette_open(s,vp) { return ak_rect_hit(ak_land_palette_box(vp,27),x,y); }
        return ak_rect_hit(ak_land_palette_box(vp,28),x,y);
    }

    fn ak_land_palette_target(s: &AkLandStudio, vp: AkRect, x: I32, y: I32) -> Bool {
        if s.page != 2 || vp.w < 360 || vp.h < 365 { return false; }
        return ak_land_palette_inside(s,vp,x,y) || ak_rect_hit(ak_land_row(vp,0,0,2),x,y) || ak_rect_hit(ak_land_row(vp,0,1,2),x,y);
    }

    fn ak_land_palette_choose(app: &mut AkEditor, trees: Bool, index: USize) -> Unit {
        app.terrain.trees = trees;
        if trees { app.terrain.tree_slot = index; }
        else { app.terrain.grass_slot = index; }
        app.land.brush = 7;
        app.terrain.hover = zero<AkTerrainPoint>();
    }

    fn ak_land_palette_assign(app: &mut AkEditor, trees: Bool, index: USize, path: Slice<U8>) -> Bool {
        let mut pos: USize = index;
        if pos == 0 && len(path) != 0 { pos = ak_land_palette_free(&app.doc,trees); }
        if !ak_land_palette_set(&mut app.doc,trees,pos,path) { return false; }
        if len(path) == 0 { pos = 0; }
        ak_land_palette_choose(app,trees,pos);
        ak_land_rebase(&app.doc,&mut app.terrain);
        return true;
    }

    fn ak_land_palette_drop(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, path: Slice<U8>) -> Bool {
        if app.play.active || !app.land.open || !ak_land_selected(&app.doc) || len(path) == 0 ||
            !ak_land_palette_target(&app.terrain,vp,x,y) { return false; }
        let mut trees: Bool = app.terrain.trees;
        let mut pos: USize = 0;
        if !ak_land_palette_inside(&app.terrain,vp,x,y) {
            trees = ak_rect_hit(ak_land_row(vp,0,1,2),x,y);
        } else if ak_land_palette_open(&app.terrain,vp) {
            for i in 1..21 {
                if ak_rect_hit(ak_land_palette_box(vp,i),x,y) { pos = i; break; }
            }
            if ak_rect_hit(ak_land_palette_box(vp,22),x,y) {
                pos = ak_land_palette_slot(&app.terrain);
                if pos == 0 { return ak_edit_fail(&mut app.doc,"Choose a custom slot to replace",path,0); }
            }
        }
        ak_editor_reset_message(app);
        return ak_land_palette_assign(app,trees,pos,path);
    }

    fn ak_land_palette_file(app: &mut AkEditor, trees: Bool, pos: USize) -> Bool {
        if app.native_window == 0 { return ak_edit_fail(&mut app.doc,"Select a TreeGen or mesh in Project",utf8_bytes(""),0); }
        let root: Buffer<U8> = ak_file_full(slice(&app.doc.root,0,len(&app.doc.root)));
        let initial: Buffer<U8> = ak_asset_join(slice(&root,0,len(&root)),utf8_bytes("plant"));
        let choice: AkFileChoice = ak_file_pick(app.native_window,slice(&initial,0,len(&initial)),false,13);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"Mesh dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        let path: Slice<U8> = slice(&choice.path,0,len(&choice.path));
        if len(path) == 0 { return false; }
        if !ak_gl_path(path) && !ak_asset_has_extension(path,utf8_bytes(".obj")) {
            return ak_edit_fail(&mut app.doc,"Choose a TreeGen or static mesh",path,0);
        }
        let at: USize = ak_dialog_relative(slice(&root,0,len(&root)),path);
        let mut logical: Buffer<U8> = buffer<U8>(0);
        if at == 0 {
            let start: USize = ak_settings_parent(path);
            logical = ak_asset_join(slice(&app.browser.folder,0,len(&app.browser.folder)),slice(&path,start,len(path)-start));
            if !ak_editor_browser(app,utf8_bytes("import"),path) { return false; }
        } else {
            logical = ak_text_copy(slice(&path,at,len(path)-at));
            for i in 0..len(&logical) { if logical[i] == 92 { logical[i] = 47; } }
            if !app.scanned || ak_browser_find(&app.manifest,slice(&logical,0,len(&logical))) == len(&app.manifest.records)+7 {
                if !ak_editor_index(app,false) { return false; }
            }
        }
        let name: Slice<U8> = slice(&logical,0,len(&logical));
        let key: USize = ak_browser_find(&app.manifest,name);
        if key < 7 || key-7 >= len(&app.manifest.records) || app.manifest.records[key-7].risk || app.manifest.records[key-7].duplicate {
            return ak_edit_fail(&mut app.doc,"Check this mesh in Project",name,0);
        }
        ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,key);
        return ak_land_palette_assign(app,trees,pos,name);
    }

    fn ak_land_palette_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        if !ak_land_palette_open(&app.terrain,vp) || ak_rect_hit(ak_land_palette_box(vp,25),x,y) {
            app.terrain.palette_fold = !app.terrain.palette_fold; return;
        }
        let trees: Bool = app.terrain.trees;
        let current: USize = ak_land_palette_slot(&app.terrain);
        for i in 0..27 {
            if !ak_rect_hit(ak_land_palette_box(vp,i),x,y) { continue; }
            if i == 26 && app.native_window == 0 { return; }
            ak_editor_reset_message(app);
            if i == 0 || (i <= 20 && ak_land_palette_id(&app.doc,trees,i).index != 0) {
                ak_land_palette_choose(app,trees,i); return;
            }
            if i == 23 {
                if current != 0 { ak_land_palette_assign(app,trees,current,utf8_bytes("")); }
                return;
            }
            if i == 24 {
                let id: AkEntityId = ak_land_palette_id(&app.doc,trees,current);
                if id.index == 0 { return; }
                let name: Buffer<U8> = ak_edit_copy(&app.doc.live.scene.world.entities[cast<USize>(id.index)-1].mesh.mesh);
                if ak_forest_slot(app,slice(&name,0,len(&name)),!trees,false) {
                    app.land.brush = 0; app.terrain.wire = 0; app.terrain.forest.pick = false;
                }
                return;
            }
            let mut pos: USize = i;
            if i == 22 {
                if current == 0 { return; }
                pos = current;
            } else if i > 20 {
                pos = ak_land_palette_free(&app.doc,trees);
                if pos == 0 {
                    ak_edit_fail(&mut app.doc,"Palette full. Replace or remove a slot",utf8_bytes(""),0); return;
                }
            }
            if i != 26 && app.browser.selected >= 8 {
                let key: USize = app.browser.selected-1;
                if key-7 >= len(&app.manifest.records) || app.manifest.records[key-7].risk || app.manifest.records[key-7].duplicate {
                    ak_edit_fail(&mut app.doc,"Check the selected asset in Project",utf8_bytes(""),0); return;
                }
                let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
                let path: Slice<U8> = slice(&name,0,len(&name));
                if ak_gl_path(path) || ak_asset_has_extension(path,utf8_bytes(".obj")) {
                    ak_land_palette_assign(app,trees,pos,path); return;
                }
            }
            ak_land_palette_file(app,trees,pos); return;
        }
    }

    // Only sample ready Project previews. A palette repaint must never load a mesh or touch disk.
    fn ak_land_palette_preview(c: &mut AkCanvas, app: &AkEditor, r: AkRect, path: Slice<U8>, scratch: &mut Buffer<U32>) -> Bool {
        for j in 0..len(&app.desk.thumbs) {
            let key: USize = app.desk.thumbs[j].key;
            if key < 7 || key-7 >= len(&app.manifest.records) || !ak_edit_equal(&app.manifest.records[key-7].source,path) { continue; }
            let img: &AkFrameBuffer = &app.desk.thumbs[j].image;
            if img.width != 64 || img.height != 64 || len(&img.pixels) != 4096 { return false; }
            if len(scratch) == 0 { resize(scratch,1024); }
            for y in 0..32 {
                for x in 0..32 { (*scratch)[y*32+x] = img.pixels[y*128+x*2]; }
            }
            ak_editor_bitmap(&mut c.frame,r.x+6,r.y+3,32,32,&*scratch,0);
            return true;
        }
        return false;
    }

    fn ak_land_palette_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let drag: Bool = app.drop.kind == 1 && app.drop.active;
        if !ak_land_palette_open(s,vp) {
            ak_ui_button(c,ak_land_palette_box(vp,27),"Palette +",drag,true); return;
        }
        let panel: AkRect = ak_land_palette_box(vp,28);
        let current: USize = ak_land_palette_slot(s);
        let mut count: USize = 0;
        let mut label: Buffer<U8> = buffer<U8>(0);
        let mut scratch: Buffer<U32> = buffer<U32>(0);
        let mut active: Bool = false;
        ak_rect(&mut c.frame,panel,0xff1a212b);
        for i in 1..21 {
            let r: AkRect = ak_land_palette_box(vp,i);
            let id: AkEntityId = ak_land_palette_id(&app.doc,s.trees,i);
            let mut color: U32 = 0xff303c4c;
            if id.index != 0 { color = 0xff47766d; count = count+1; }
            if i == current { color = 0xff6fb6ff; }
            if drag && ak_rect_hit(r,app.drop.x,app.drop.y) { color = 0xff7af5c3; }
            ak_rect(&mut c.frame,r,color);
            ak_rect(&mut c.frame,AkRect(r.x+2,r.y+2,r.w-4,r.h-4),0xff202a36);
            resize(&mut label,0);
            ak_text_unsigned(&mut label,cast<U64>(i));
            if id.index == 0 {
                let mut left: I32 = r.x+18;
                if i > 9 { left = r.x+14; }
                ak_ui_text(c,AkRect(left,r.y,20,r.h),slice(&label,0,len(&label)),14,0xff8699af);
                continue;
            }
            let mesh: &Buffer<U8> = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1].mesh.mesh;
            let mut start: USize = 0;
            if len(mesh) >= 6 && ak_text_equal(slice(mesh,0,6),utf8_bytes("asset:")) { start = 6; }
            let path: Slice<U8> = slice(mesh,start,len(mesh)-start);
            let base: USize = ak_settings_parent(path);
            let file: Slice<U8> = slice(&path,base,len(path)-base);
            if !ak_land_palette_preview(c,app,r,path,&mut scratch) {
                let mut end: USize = len(file);
                while end > 0 && file[end-1] != 46 { end = end-1; }
                if end > 1 { end = end-1; } else { end = len(file); }
                ak_ui_text(c,AkRect(r.x+4,r.y+2,29,15),slice(&label,0,len(&label)),12,0xff94d5c6);
                ak_ui_text(c,AkRect(r.x+4,r.y+16,35,19),slice(&file,0,end),13,0xffdce9f5);
            }
            if i == current {
                active = true;
                ak_ui_text(c,AkRect(panel.x+57,panel.y+31,176,24),file,14,0xff98cfff);
            }
        }
        resize(&mut label,0);
        ak_text_unsigned(&mut label,cast<U64>(count)); ak_text_append(&mut label,utf8_bytes(" / 20"));
        ak_ui_text(c,AkRect(panel.x+7,panel.y+31,49,24),slice(&label,0,len(&label)),14,0xff9fbbd9);
        if !active {
            let mut text: Utf8 = "Built-in grass";
            if s.trees { text = "Built-in pine"; }
            if current != 0 { text = "Slot unavailable"; }
            ak_ui_text(c,AkRect(panel.x+57,panel.y+31,176,24),utf8_bytes(text),14,0xffccdaeb);
        }
        ak_ui_button(c,ak_land_palette_box(vp,0),"Built-in",current == 0,true);
        ak_ui_button(c,ak_land_palette_box(vp,21),"+",drag,count < 20);
        ak_ui_button(c,ak_land_palette_box(vp,26),"File",false,count < 20 && app.native_window != 0);
        ak_ui_button(c,ak_land_palette_box(vp,25),"Hide",false,true);
        ak_ui_button(c,ak_land_palette_box(vp,22),"Replace",false,active);
        ak_ui_button(c,ak_land_palette_box(vp,23),"Remove",false,active);
        ak_ui_button(c,ak_land_palette_box(vp,24),"+ Forests",false,active);
        let mut hint: Utf8 = "Select in Project, then click +";
        if drag { hint = "Drop on + to add or slot to replace"; }
        else if active { hint = "Drop a mesh on a slot to replace"; }
        ak_ui_text(c,AkRect(panel.x+7,panel.y+255,225,26),utf8_bytes(hint),14,0xffa3b8cd);
    }

    // List indices are local to the panel. Graph outputs and scatter masks use stable channels.
    record AkPaintList repr(C) {
        channels: Array<USize,12>; count: USize; free: USize; first: USize; rows: USize; active: USize;
    }

    fn ak_paint_list(s: &AkLandStudio, vp: AkRect) -> AkPaintList {
        let mut list: AkPaintList = zero<AkPaintList>();
        list.free = 12;
        let mask: USize = s.paint_used | s.paint_pending | USize(1);
        for i in 0..12 {
            if (mask & (USize(1) << i)) != 0 {
                if s.layer == i { list.active = list.count; }
                list.channels[list.count] = i;
                list.count = list.count+1;
            } else if list.free == 12 { list.free = i; }
        }
        list.rows = 1;
        while list.rows < list.count && list.rows < 7 && I32(312)+cast<I32>(list.rows+1)*30 <= vp.h {
            list.rows = list.rows+1;
        }
        list.first = s.paint_start;
        if list.first > list.count-list.rows { list.first = list.count-list.rows; }
        return list;
    }

    fn ak_paint_panel(s: &AkLandStudio, vp: AkRect) -> AkRect {
        let list: AkPaintList = ak_paint_list(s,vp);
        return AkRect(vp.x+8,vp.y+71,282,237+cast<I32>(list.rows)*30);
    }

    fn ak_paint_row(vp: AkRect, row: USize) -> AkRect {
        return AkRect(vp.x+14,vp.y+103+cast<I32>(row)*30,270,28);
    }

    fn ak_paint_header(vp: AkRect, i: USize) -> AkRect {
        if i == 2 { return AkRect(vp.x+208,vp.y+76,76,23); }
        return AkRect(vp.x+152+cast<I32>(i)*28,vp.y+76,25,23);
    }

    fn ak_paint_box(panel: AkRect, row: USize, col: USize, cols: USize) -> AkRect {
        let w: I32 = 273/cast<I32>(cols);
        let y: I32 = panel.y+panel.h-201;
        if row == 0 { return AkRect(panel.x+6+cast<I32>(col)*w,y,w-3,24); }
        if row == 7 { return AkRect(panel.x+6+cast<I32>(col)*w,y+172,w-3,24); }
        return AkRect(panel.x+6+cast<I32>(col)*w,y+28+cast<I32>(row-1)*24,w-3,22);
    }

    fn ak_paint_show(s: &mut AkLandStudio, vp: AkRect) -> Unit {
        let list: AkPaintList = ak_paint_list(&*s,vp);
        s.paint_start = list.first;
        if list.active < list.first { s.paint_start = list.active; }
        if list.active >= list.first+list.rows { s.paint_start = list.active+1-list.rows; }
    }

    fn ak_paint_scroll(app: &mut AkEditor, vp: AkRect, up: Bool) -> Unit {
        let list: AkPaintList = ak_paint_list(&app.terrain,vp);
        app.terrain.paint_start = list.first;
        if up && list.first > 0 { app.terrain.paint_start = list.first-1; }
        if !up && list.first+list.rows < list.count { app.terrain.paint_start = list.first+1; }
        app.terrain.paint_confirm = 0;
        if list.active < app.terrain.paint_start || list.active >= app.terrain.paint_start+list.rows {
            let mut pos: USize = app.terrain.paint_start;
            if !up { pos = pos+list.rows-1; }
            ak_paint_select(&mut app.terrain,list.channels[pos]); app.land.brush = 8;
        }
    }

    fn ak_paint_browse_box(row: AkRect) -> AkRect { return AkRect(row.x+239,row.y,31,row.h); }

    fn ak_paint_rgb(rgb: U32) -> U32 {
        return U32(0xff000000) | ((rgb&255)<<16) | (rgb&65280) | ((rgb>>16)&255);
    }

    fn ak_paint_thumb(c: &mut AkCanvas, r: AkRect, t: &AkTerrain, slot: USize, map_: USize, size: USize) -> Unit {
        let x: I32 = r.x+6;
        let y: I32 = r.y+(r.h-cast<I32>(size))/2;
        ak_rect(&mut c.frame,AkRect(x-1,y-1,cast<I32>(size)+2,cast<I32>(size)+2),0xff0c121a);
        if slot >= len(&t.layers) || !ak_land_pixels_valid(&t.layers[slot]) ||
            (map_ != 0 && len(&t.layers[slot].pbr) != 49152) { return; }
        let item: &AkLandLayer = &t.layers[slot];
        let packed: Bool = c.frame.paint.active && x >= 0 && y >= 0 && cast<USize>(x)+size <= c.frame.width &&
            cast<USize>(y)+size <= c.frame.height;
        let start: USize = len(&c.frame.paint.atlas);
        if packed {
            ak_paint_quad(&mut c.frame.paint,cast<USize>(x),cast<USize>(y),size,size,0,U32(0x80000000) | cast<U32>(start));
            resize(&mut c.frame.paint.atlas,start+size*size);
        }
        for j in 0..size {
            for i in 0..size {
                let k: USize = ((j*128+64)/size)*128+(i*128+64)/size;
                let mut rgb: U32 = item.pixels[k];
                if map_ != 0 { rgb = item.pbr[(map_-1)*16384+k]; }
                if packed { c.frame.paint.atlas[start+j*size+i] = ak_paint_rgb(rgb); }
                else { ak_pixel(&mut c.frame,x+cast<I32>(i),y+cast<I32>(j),ak_paint_rgb(rgb)); }
            }
        }
    }

    fn ak_paint_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let t: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain;
        let list: AkPaintList = ak_paint_list(s,vp);
        let p: AkRect = ak_paint_panel(s,vp);
        ak_rect(&mut c.frame,p,0xff171e28);
        let mut title: Buffer<U8> = ak_text_copy(utf8_bytes("Layer "));
        ak_text_unsigned(&mut title,cast<U64>(s.layer+1)); ak_text_append(&mut title,utf8_bytes("     "));
        ak_text_unsigned(&mut title,cast<U64>(list.count)); ak_text_append(&mut title,utf8_bytes(" / 12"));
        ak_ui_text(c,AkRect(p.x+11,p.y+4,129,24),slice(&title,0,len(&title)),15,0xffd4e3f4);
        if list.count > list.rows {
            ak_ui_button(c,ak_paint_header(vp,0),"<",false,list.first > 0);
            ak_ui_button(c,ak_paint_header(vp,1),">",false,list.first+list.rows < list.count);
        }
        ak_ui_button(c,ak_paint_header(vp,2),"+ Layer",true,list.free < 12);
        for i in 0..list.rows {
            let channel: USize = list.channels[list.first+i];
            let row: AkRect = ak_paint_row(vp,i);
            let slot: USize = ak_layer_slot(t,channel);
            let mut bg: U32 = 0xff252e39;
            let mut tint: U32 = 0xffa5b9cc;
            if channel == s.layer { bg = 0xff23466a; tint = 0xffc2e4ff; }
            ak_rect(&mut c.frame,row,bg);
            if channel == s.layer { ak_rect(&mut c.frame,AkRect(row.x,row.y,2,row.h),0xff67bcff); }
            let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("Layer "));
            ak_text_unsigned(&mut name,cast<U64>(channel+1));
            ak_ui_text(c,AkRect(row.x+37,row.y,81,row.h),slice(&name,0,len(&name)),15,0xffedf3ff);
            let mut description: Utf8 = "Image / MTL / AKTEX";
            if slot < len(&t.layers) {
                ak_paint_thumb(c,row,t,slot,0,22);
                description = "Color";
                if len(&t.layers[slot].pbr) != 0 { description = "PBR"; }
                let mut scale: Buffer<U8> = buffer<U8>(0);
                ak_text_unsigned(&mut scale,cast<U64>(t.layers[slot].repeats)); ak_text_append(&mut scale,utf8_bytes("x"));
                ak_ui_text(c,AkRect(row.x+225,row.y,40,row.h),slice(&scale,0,len(&scale)),14,tint);
            } else {
                if channel == 0 { description = "Terrain material"; }
                else if (s.paint_used & (USize(1)<<channel)) != 0 { description = "Saved mask"; }
                ak_rect(&mut c.frame,AkRect(row.x+6,row.y+3,22,22),0xff151c24);
                ak_ui_text(c,AkRect(row.x+12,row.y,17,row.h),utf8_bytes("+"),15,tint);
            }
            ak_ui_text(c,AkRect(row.x+122,row.y,143,row.h),utf8_bytes(description),14,tint);
        }
        let tabs: Array<Utf8,4> = array<Array<Utf8,4>>("Brush","Material","Limits","Tiling");
        for j in 0..4 { ak_ui_button(c,ak_paint_box(p,0,j,4),tabs[j],s.paint_tab == j,true); }
        if s.paint_filter { let mark: AkRect = ak_paint_box(p,0,2,4); ak_rect(&mut c.frame,AkRect(mark.x+55,mark.y+9,6,6),0xff65d4b8); }
        let at: USize = ak_layer_slot(t,s.layer);
        let assigned: Bool = at < len(&t.layers);
        let ready: Bool = assigned || s.layer == 0;
        if s.paint_tab == 0 {
            for i in 0..4 { ak_land_field(c,app,ak_paint_box(p,i+1,0,1),i); }
            ak_ui_button(c,ak_paint_box(p,5,0,2),"Round",!s.square,true);
            ak_ui_button(c,ak_paint_box(p,5,1,2),"Square",s.square,true);
            ak_ui_button(c,ak_paint_box(p,6,0,2),"Stamp graph",app.land.brush == 10,true);
            let mut hint: Utf8 = "Shift + drag  Erase";
            if !ready { hint = "Assign material"; }
            if s.layer == 0 { hint = "Restore surface"; }
            if app.land.brush == 10 { hint = "Esc to exit"; }
            ak_ui_text(c,ak_paint_box(p,6,1,2),utf8_bytes(hint),13,0xffa8c7dc);
        } else if s.paint_tab == 1 {
            let labels: Array<Utf8,4> = array<Array<Utf8,4>>("Color / MTL / AKTEX","Normal","AO / Rough / Metal","Emission");
            for i in 0..4 {
                let row: AkRect = ak_paint_box(p,i+1,0,1);
                let mut bg: U32 = 0xff242d38; if i == s.paint_map { bg = 0xff244769; }
                ak_rect(&mut c.frame,row,bg);
                let mut hint: Utf8 = "Image";
                if i == 0 { hint = "Drop"; }
                if assigned && (i == 0 || ak_paint_map_set(&t.layers[at],i)) {
                    hint = "Assigned"; ak_paint_thumb(c,row,t,at,i,16);
                }
                ak_ui_text(c,AkRect(row.x+30,row.y,145,row.h),utf8_bytes(labels[i]),14,0xffd5e4f5);
                let mut side: USize = 0;
                if assigned { side = ak_land_hd_side(ak_land_hd_code(&t.layers[at]),i); }
                if side != 0 {
                    let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("HD "));
                    ak_text_unsigned(&mut info,cast<U64>(side));
                    ak_ui_text(c,AkRect(row.x+168,row.y,70,row.h),slice(&info,0,len(&info)),13,0xff9ee4d4);
                } else { ak_ui_text(c,AkRect(row.x+168,row.y,70,row.h),utf8_bytes(hint),13,0xff9dc3dd); }
                ak_ui_button(c,ak_paint_browse_box(row),"...",false,app.native_window != 0 && (assigned || i == 0));
            }
            let mut repeats: USize = 0; if assigned { repeats = t.layers[at].repeats; }
            let mut text: Buffer<U8> = ak_text_copy(utf8_bytes("Tiling  "));
            if assigned { ak_text_unsigned(&mut text,cast<U64>(repeats)); ak_text_append(&mut text,utf8_bytes("x")); }
            ak_ui_text(c,ak_paint_box(p,5,0,3),slice(&text,0,len(&text)),14,0xffc7d8e8);
            ak_ui_button(c,ak_paint_box(p,5,1,3),"-",false,repeats > 1);
            ak_ui_button(c,ak_paint_box(p,5,2,3),"+",false,assigned && repeats < 64);
            ak_ui_button(c,ak_paint_box(p,6,0,3),"Use asset",false,app.browser.selected > 7);
            ak_ui_button(c,ak_paint_box(p,6,1,3),"Inspector",false,true);
            ak_ui_button(c,ak_paint_box(p,6,2,3),"Reset map",false,assigned && ak_paint_map_set(&t.layers[at],s.paint_map));
        } else if s.paint_tab == 3 {
            if assigned {
                let values: Array<USize,6> = ak_paint_tilings(t,at);
                let labels: Array<Utf8,6> = array<Array<Utf8,6>>("Base tiling","Far tiling","Far start (m)","Near multiplier","Near range (m)","Near fade (m)");
                let hints: Array<Utf8,6> = array<Array<Utf8,6>>("1-64","0 = off","1-65535","1 = off","50-300","1-300");
                for i in 0..6 {
                    let r: AkRect = ak_paint_box(p,i+1,0,1);
                    ak_ui_text(c,AkRect(r.x+4,r.y,130,r.h),utf8_bytes(labels[i]),13,0xffc7d4e4);
                    let box_: AkRect = AkRect(r.x+135,r.y+1,70,r.h-2);
                    if ak_paint_scale_index(app.field_) == i { ak_ui_field(c,box_,app); }
                    else {
                        let value: Buffer<U8> = ak_property_decimal(cast<F64>(values[i]),true);
                        ak_rect(&mut c.frame,box_,0xff101720);
                        ak_ui_text(c,AkRect(box_.x+5,box_.y,60,box_.h),slice(&value,0,len(&value)),14,0xff9ee4d4);
                    }
                    let note: AkRect = AkRect(r.x+211,r.y,59,r.h);
                    if i == 2 && values[3] > 1 && values[1] != 0 && values[1] != values[0] && values[2] < values[4]+values[5] {
                        let mut actual: Buffer<U8> = ak_text_copy(utf8_bytes("= "));
                        ak_text_unsigned(&mut actual,cast<U64>(values[4]+values[5])); ak_text_append(&mut actual,utf8_bytes(" m"));
                        ak_ui_text(c,note,slice(&actual,0,len(&actual)),13,0xffe6c77b);
                    } else if i == 3 && values[3] != 1 {
                        let mut total: Buffer<U8> = ak_text_copy(utf8_bytes("= "));
                        ak_text_unsigned(&mut total,cast<U64>(values[0]*values[3])); ak_text_append(&mut total,utf8_bytes("x"));
                        ak_ui_text(c,note,slice(&total,0,len(&total)),13,0xff9ee4d4);
                    } else { ak_ui_text(c,note,utf8_bytes(hints[i]),13,0xffa8c7dc); }
                }
            } else {
                ak_ui_text(c,ak_paint_box(p,1,0,1),utf8_bytes("Assign a layer material first"),13,0xffa8c7dc);
            }
        } else {
            ak_ui_button(c,ak_paint_box(p,1,0,2),"Apply limits",s.paint_filter,true);
            ak_ui_button(c,ak_paint_box(p,1,1,2),"Reset limits",false,true);
            let labels: Array<Utf8,4> = array<Array<Utf8,4>>("Min height (m)","Max height (m)","Min slope (deg)","Max slope (deg)");
            let values: Array<F32,4> = array<Array<F32,4>>(s.paint_low,s.paint_high,s.paint_min,s.paint_max);
            for i in 0..4 {
                let r: AkRect = ak_paint_box(p,i+2,0,1);
                ak_ui_text(c,AkRect(r.x+4,r.y,130,r.h),utf8_bytes(labels[i]),13,0xffc7d4e4);
                let box_: AkRect = AkRect(r.x+135,r.y+1,135,r.h-2);
                if app.field_ == 796+i { ak_ui_field(c,box_,app); }
                else {
                    let value: Buffer<U8> = ak_property_decimal(cast<F64>(values[i]),true);
                    ak_rect(&mut c.frame,box_,0xff101720);
                    ak_ui_text(c,AkRect(box_.x+5,box_.y,125,box_.h),slice(&value,0,len(&value)),14,0xff9ee4d4);
                }
            }
            ak_ui_text(c,ak_paint_box(p,6,0,1),utf8_bytes("Local height and slope   /   Brush + Fill"),13,0xffa8c7dc);
        }
        if s.paint_confirm != 0 {
            let mut title_: Utf8 = "Fill tile?";
            if s.paint_confirm == 2 { title_ = "Clear mask?"; }
            if s.paint_confirm == 3 { title_ = "Delete?"; }
            ak_ui_text(c,ak_paint_box(p,7,0,3),utf8_bytes(title_),14,0xffffc984);
            ak_ui_button(c,ak_paint_box(p,7,1,3),"Confirm",true,true);
            ak_ui_button(c,ak_paint_box(p,7,2,3),"Cancel",false,true);
        } else {
            ak_ui_button(c,ak_paint_box(p,7,0,3),"Fill",false,ready);
            ak_ui_button(c,ak_paint_box(p,7,1,3),"Clear",false,s.layer > 0 && (s.paint_used & (USize(1)<<s.layer)) != 0);
            let mut label: Utf8 = "Delete"; if s.layer == 0 { label = "Unassign"; }
            ak_ui_button(c,ak_paint_box(p,7,2,3),label,false,s.layer > 0 || assigned);
        }
    }

    fn ak_paint_attach(app: &mut AkEditor, vp: AkRect, key: USize, channel: USize, map_: USize) -> Bool {
        if channel >= 12 { return false; }
        let old: USize = app.terrain.layer;
        let prior: USize = app.terrain.paint_map;
        ak_paint_select(&mut app.terrain,channel);
        ak_editor_reset_message(app);
        if !ak_paint_import(app,key,channel,map_) {
            ak_paint_select(&mut app.terrain,old); app.terrain.paint_map = prior;
            return false;
        }
        app.terrain.paint_map = map_;
        ak_paint_show(&mut app.terrain,vp);
        return true;
    }

    fn ak_paint_drop(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, key: USize) -> Bool {
        if app.play.active || !app.land.open || app.terrain.page != 1 || !ak_land_selected(&app.doc) { return false; }
        ak_land_preset(&app.doc,&mut app.terrain);
        let list: AkPaintList = ak_paint_list(&app.terrain,vp);
        if ak_rect_hit(ak_paint_header(vp,2),x,y) {
            if list.free == 12 { return ak_edit_fail(&mut app.doc,"All 12 layers are in use",utf8_bytes(""),0); }
            return ak_paint_attach(app,vp,key,list.free,0);
        }
        for i in 0..list.rows {
            if ak_rect_hit(ak_paint_row(vp,i),x,y) { return ak_paint_attach(app,vp,key,list.channels[list.first+i],0); }
        }
        if app.terrain.paint_tab == 1 {
            let p: AkRect = ak_paint_panel(&app.terrain,vp);
            let active: USize = app.terrain.layer;
            for i in 0..4 {
                if ak_rect_hit(ak_paint_box(p,i+1,0,1),x,y) { return ak_paint_attach(app,vp,key,active,i); }
            }
        }
        return ak_edit_fail(&mut app.doc,"Drop on a layer, a map or + Layer",utf8_bytes(""),0);
    }

    fn ak_paint_tiling(doc: &mut AkDocument, channel: USize, up: Bool) -> Bool {
        if !ak_land_selected(&*doc) { return false; }
        let src: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].terrain;
        let k: USize = ak_layer_slot(src,channel);
        if k == len(&src.layers) || (up && src.layers[k].repeats >= 64) || (!up && src.layers[k].repeats <= 1) { return false; }
        let mut n: USize = src.layers[k].repeats;
        if up { n = n+1; } else { n = n-1; }
        return ak_paint_scale(doc,channel,0,n);
    }

    fn ak_paint_action(app: &mut AkEditor, vp: AkRect, action: USize) -> Unit {
        let channel: USize = app.terrain.layer;
        let bit: USize = USize(1)<<channel;
        if action == 3 {
            if (app.terrain.paint_pending&bit) != 0 {
                app.terrain.paint_pending = app.terrain.paint_pending-bit;
            } else {
                if !ak_paint_delete(&mut app.doc,channel) { return; }
                ak_land_rebase(&app.doc,&mut app.terrain);
            }
            ak_paint_select(&mut app.terrain,0);
            app.terrain.paint_rules[channel] = ak_paint_default();
            if channel == 0 { ak_paint_rule(&mut app.terrain,ak_paint_default()); }
            app.land.brush = 8; ak_paint_show(&mut app.terrain,vp);
        } else if action == 1 || action == 2 {
            if ak_paint_fill(&mut app.doc,&app.terrain,action == 2) { ak_land_rebase(&app.doc,&mut app.terrain); }
            else if len(&app.doc.error) == 0 { app.notice = ak_text_copy(utf8_bytes("No mask samples changed")); }
        }
    }

    fn ak_paint_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        let p: AkRect = ak_paint_panel(&app.terrain,vp);
        if !ak_rect_hit(p,x,y) { return false; }
        let list: AkPaintList = ak_paint_list(&app.terrain,vp);
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let channel: USize = app.terrain.layer;
        let map_: USize = app.terrain.paint_map;
        let confirm: USize = app.terrain.paint_confirm;
        app.terrain.paint_confirm = 0;
        ak_editor_reset_message(app);
        if ak_rect_hit(ak_paint_header(vp,2),x,y) {
            if list.free >= 12 { return true; }
            // Empty rows belong to the editor only. An image or material creates the actual scene layer.
            app.terrain.paint_pending = app.terrain.paint_pending | (USize(1)<<list.free);
            ak_paint_select(&mut app.terrain,list.free);
            app.terrain.paint_tab = 1; app.land.brush = 8;
            ak_paint_show(&mut app.terrain,vp);
            app.notice = ak_text_copy(utf8_bytes("Drop an image or MTL on the new layer. Empty rows are not saved."));
            return true;
        }
        for j in 0..2 {
            if ak_rect_hit(ak_paint_header(vp,j),x,y) { ak_paint_scroll(app,vp,j == 0); return true; }
        }
        for i in 0..list.rows {
            if !ak_rect_hit(ak_paint_row(vp,i),x,y) { continue; }
            let id: USize = list.channels[list.first+i];
            ak_paint_select(&mut app.terrain,id); app.land.brush = 8;
            if id > 0 && ak_layer_slot(&app.doc.live.scene.world.entities[slot].terrain,id) == len(&app.doc.live.scene.world.entities[slot].terrain.layers) {
                app.terrain.paint_tab = 1;
            }
            return true;
        }
        for j in 0..4 {
            if ak_rect_hit(ak_paint_box(p,0,j,4),x,y) { app.terrain.paint_tab = j; return true; }
        }
        for j in 0..3 {
            if !ak_rect_hit(ak_paint_box(p,7,j,3),x,y) { continue; }
            if confirm > 0 {
                if j == 1 { ak_paint_action(app,vp,confirm); }
                return true;
            }
            let t: &AkTerrain = &app.doc.live.scene.world.entities[slot].terrain;
            let assigned: Bool = ak_layer_slot(t,channel) < len(&t.layers);
            if (j == 0 && (assigned || channel == 0)) || (j == 1 && channel != 0 && ak_paint_assigned(t,channel)) ||
                (j == 2 && (assigned || channel != 0)) { app.terrain.paint_confirm = j+1; }
            return true;
        }
        if app.terrain.paint_tab == 0 {
            for j in 0..4 {
                if ak_rect_hit(ak_paint_box(p,j+1,0,1),x,y) { ak_land_focus(app,j); return true; }
            }
            for j in 0..2 {
                if ak_rect_hit(ak_paint_box(p,5,j,2),x,y) { app.terrain.square = j == 1; app.land.brush = 8; }
            }
            if ak_rect_hit(ak_paint_box(p,6,0,2),x,y) {
                if app.land.brush == 10 { app.land.brush = 8; } else { app.land.brush = 10; }
                app.terrain.hover = zero<AkTerrainPoint>();
            }
        } else if app.terrain.paint_tab == 1 {
            for i in 0..4 {
                let row: AkRect = ak_paint_box(p,i+1,0,1);
                if ak_rect_hit(row,x,y) {
                    app.terrain.paint_map = i;
                    if ak_rect_hit(ak_paint_browse_box(row),x,y) && app.native_window != 0 &&
                        (i == 0 || ak_layer_slot(&app.doc.live.scene.world.entities[slot].terrain,channel) < len(&app.doc.live.scene.world.entities[slot].terrain.layers)) {
                        ak_paint_browse(app,channel,i);
                    }
                    return true;
                }
            }
            for i in 1..3 {
                if ak_rect_hit(ak_paint_box(p,5,i,3),x,y) && ak_paint_tiling(&mut app.doc,channel,i == 2) {
                    ak_paint_scale_rebase(&app.doc,&mut app.terrain); return true;
                }
            }
            if ak_rect_hit(ak_paint_box(p,6,0,3),x,y) && app.browser.selected > 7 {
                let key: USize = app.browser.selected-1;
                ak_paint_attach(app,vp,key,channel,map_);
            }
            if ak_rect_hit(ak_paint_box(p,6,1,3),x,y) && ak_soil_from_inspector(&mut app.doc,slot,channel) {
                app.land.brush = 8; app.terrain.paint_map = 0; ak_land_rebase(&app.doc,&mut app.terrain);
            }
            if ak_rect_hit(ak_paint_box(p,6,2,3),x,y) { ak_paint_reset_map(app,channel,map_); }
        } else if app.terrain.paint_tab == 3 {
            let t: &AkTerrain = &app.doc.live.scene.world.entities[slot].terrain;
            let at: USize = ak_layer_slot(t,channel);
            if at == len(&t.layers) { return true; }
            for i in 0..6 {
                if !ak_rect_hit(ak_paint_box(p,i+1,0,1),x,y) { continue; }
                let values: Array<USize,6> = ak_paint_tilings(t,at);
                app.field_ = 785+i;
                if i >= 3 { app.field_ = 817+(i-3); }
                app.text = ak_property_decimal(cast<F64>(values[i]),true);
                app.caret = AkCaret(len(&app.text),0); return true;
            }
        } else {
            if ak_rect_hit(ak_paint_box(p,1,0,2),x,y) { app.terrain.paint_filter = !app.terrain.paint_filter; }
            if ak_rect_hit(ak_paint_box(p,1,1,2),x,y) { ak_paint_rule(&mut app.terrain,ak_paint_default()); }
            for i in 0..4 {
                if !ak_rect_hit(ak_paint_box(p,i+2,0,1),x,y) { continue; }
                let values: Array<F32,4> = array<Array<F32,4>>(app.terrain.paint_low,app.terrain.paint_high,app.terrain.paint_min,app.terrain.paint_max);
                app.field_ = 796+i;
                app.text = ak_property_decimal(cast<F64>(values[i]),true);
                app.caret = AkCaret(len(&app.text),0); return true;
            }
        }
        return true;
    }

    // Keep the extra row inside short viewports without moving the brush fields.
    fn ak_land_sculpt_row(vp: AkRect, row: USize, col: USize, cols: USize, erosion: Bool) -> AkRect {
        let mut r: AkRect = ak_land_row(vp,row,col,cols);
        if erosion && vp.h < 390 && row >= 5 {
            r.y = r.y-5*cast<I32>(row-5); r.h = 21;
        }
        return r;
    }

    fn ak_land_gully_panel(vp: AkRect) -> AkRect {
        let r: AkRect = ak_land_sculpt_row(vp,10,0,1,true);
        return AkRect(vp.x+8,r.y-1,242,r.h+6);
    }

    fn ak_land_gully_track(vp: AkRect) -> AkRect {
        let r: AkRect = ak_land_sculpt_row(vp,10,0,1,true);
        return AkRect(r.x+115,r.y,78,r.h);
    }

    // Six equal octaves from 1/4x to 16x. Stop exactly at the marked powers of two.
    fn ak_land_gully_slide(s: &mut AkLandStudio, vp: AkRect, x: I32, finish: Bool) -> Unit {
        let track: AkRect = ak_land_gully_track(vp);
        let t: F32 = ak_math_saturate(cast<F32>(x-track.x)/cast<F32>(track.w));
        s.gully_size = floor(25.0*exp(t*4.15888308336)+0.5)/100.0;
        if finish { s.drag = 0; s.button = 0; }
    }

    fn ak_land_gully_draw(c: &mut AkCanvas, s: &AkLandStudio, vp: AkRect) -> Unit {
        let r: AkRect = ak_land_sculpt_row(vp,10,0,1,true);
        let track: AkRect = ak_land_gully_track(vp);
        let y: I32 = r.y+r.h/2;
        let t: F32 = ak_math_saturate(log(ak_math_clamp(s.gully_size,0.25,16.0)*4.0)/4.15888308336);
        let fill: I32 = cast<I32>(floor(t*cast<F32>(track.w)+0.5));
        let mut text: Buffer<U8> = ak_property_decimal(cast<F64>(s.gully_size),true);
        ak_text_append(&mut text,utf8_bytes("x"));
        ak_rect(&mut c.frame,ak_land_gully_panel(vp),0xff1a212b);
        ak_ui_text(c,AkRect(r.x+4,r.y,64,r.h),utf8_bytes("Gully size"),13,0xffc7d4e4);
        ak_ui_text(c,AkRect(r.x+69,r.y,44,r.h),slice(&text,0,len(&text)),12,0xff9ee4d4);
        ak_rect(&mut c.frame,AkRect(track.x,y-2,track.w,4),0xff344759);
        ak_rect(&mut c.frame,AkRect(track.x,y-2,fill,4),0xff3992c6);
        for i in 0..7 {
            let mut color: U32 = 0xff68788a;
            if i == 2 { color = 0xffa4efda; }
            ak_rect(&mut c.frame,AkRect(track.x+cast<I32>(i)*track.w/6,y+3,1,3),color);
        }
        ak_rect(&mut c.frame,AkRect(track.x+fill-2,y-6,5,12),0xffa4efda);
        ak_ui_button(c,AkRect(r.x+201,r.y,30,r.h),"1x",false,s.gully_size != 1.0);
    }

    fn ak_land_inside(s: &AkLandStudio, vp: AkRect, x: I32, y: I32) -> Bool {
        if s.page == 1 { return ak_rect_hit(vp,x,y) && y >= vp.y+70 && !ak_rect_hit(ak_paint_panel(s,vp),x,y); }
        return ak_rect_hit(vp,x,y) && y >= vp.y+70 && !(x < vp.x+253 && y < vp.y+360);
    }
    fn ak_land_control(page: USize, row: USize) -> USize {
        if page == 3 && row < 4 { return row+11; }
        if row < 2 { return 17; }
        if page == 0 && row < 7 { return row-2; }
        if page == 2 && row < 10 {
            let keys: Array<USize,8> = array<Array<USize,8>>(0,1,5,6,7,8,9,10);
            return keys[row-2];
        }
        return 17;
    }

    fn ak_land_hit(app: &AkEditor, vp: AkRect, x: I32, y: I32) -> AkTerrainPoint {
        if !ak_land_selected(&app.doc) || !ak_land_inside(&app.terrain,vp,x,y) { return zero<AkTerrainPoint>(); }
        if app.terrain.page == 0 && app.land.brush == 11 && ak_rect_hit(ak_land_gully_panel(vp),x,y) { return zero<AkTerrainPoint>(); }
        if ak_land_palette_inside(&app.terrain,vp,x,y) { return zero<AkTerrainPoint>(); }
        let camera: AkRasterCamera = ak_view_camera(app.view);
        let rotation: AkQuat = ak_view_rotation(app.view);
        let u: F32 = (cast<F32>(x-vp.x)*2.0/cast<F32>(vp.w)-1.0)*camera.tangent_x;
        let v: F32 = (1.0-cast<F32>(y-vp.y)*2.0/cast<F32>(vp.h))*camera.tangent_y;
        let mut d: AkVec3 = ak_geo_rotate(rotation,AkVec3(u,v,1.0));
        let mut eye: AkWorldPosition = camera.position;
        if app.view.ortho {
            d = ak_geo_rotate(rotation,AkVec3(0.0,0.0,1.0));
            eye = ak_world_add_offset(eye,ak_geo_rotate(rotation,AkVec3(u,v,0.0)),1024.0);
        }
        let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        let t: AkEulerTransform = e.transform.value;
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let origin: AkVec3 = ak_geo_rotate(inv,ak_world_relative(eye,ak_ecs_position(e),1024.0));
        if abs(t.scale.x) < 0.00001 || abs(t.scale.y) < 0.00001 || abs(t.scale.z) < 0.00001 { return zero<AkTerrainPoint>(); }
        let scale: AkVec3 = AkVec3(1.0/t.scale.x,1.0/t.scale.y,1.0/t.scale.z);
        let start: AkVec3 = ak_raster_product(origin,scale);
        let ray: AkVec3 = ak_raster_product(ak_geo_rotate(inv,d),scale);
        if ak_land_streamed(&app.doc) {
            let field: &AkGroundField = &app.doc.library.ground;
            let mut best: AkTerrainPoint = zero<AkTerrainPoint>();
            for i in 0..len(&field.tiles) {
                let tile: &AkGroundTile = &field.tiles[i];
                if tile.static_owner != 0 { continue; }
                // Brush strokes belong to the authored tile. A player start or a
                // height sample can use any visible procedural neighbour.
                if app.land.brush != 0 && app.land.brush != 6 && app.land.brush != 9 && (tile.x != 0 || tile.z != 0) { continue; }
                let offset: AkVec3 = AkVec3(cast<F32>(tile.x)*e.terrain.span,0.0,cast<F32>(tile.z)*e.terrain.span);
                let mut p: AkTerrainPoint = zero<AkTerrainPoint>();
                if i >= 9 { p = ak_terrain_pick(&tile.patch,ak_geo_subtract(start,offset),ray); }
                else { p = ak_terrain_pick(&field.seeds[ak_ground_index(tile.x,tile.z,field.ring)].data,ak_geo_subtract(start,offset),ray); }
                if !p.hit { continue; }
                p.p = ak_geo_add(p.p,offset);
                if !best.hit || ak_geo_length_squared(ak_geo_subtract(start,p.p)) < ak_geo_length_squared(ak_geo_subtract(start,best.p)) {
                    best = p;
                }
            }
            return best;
        }
        let mut closest: AkTerrainPoint = ak_terrain_pick(&e.terrain,start,ray);
        if app.terrain.page >= 2 || app.terrain.revision != app.doc.live.revision ||
            app.terrain.owner.index != app.doc.live.selected.index { return closest; }
        for i in 0..len(&app.terrain.adjacent) {
            let other: &AkLandNeighbor = &app.terrain.adjacent[i];
            if other.slot >= len(&app.doc.live.scene.world.entities) { continue; }
            let src: &AkTerrain = &app.doc.live.scene.world.entities[other.slot].terrain;
            let mut p: AkTerrainPoint = ak_terrain_pick(src,ak_geo_subtract(start,other.offset),ray);
            if !p.hit { continue; }
            p.p = ak_geo_add(p.p,other.offset);
            if !closest.hit || ak_geo_length_squared(ak_geo_subtract(start,p.p)) < ak_geo_length_squared(ak_geo_subtract(start,closest.p)) {
                closest = p;
            }
        }
        return closest;
    }

    fn ak_land_cursor_sample(app: &AkEditor, t: &AkTerrain, x: F32, z: F32) -> AkTerrainPoint {
        let s: &AkLandStudio = &app.terrain;
        if ak_land_streamed(&app.doc) { return ak_land_surface(&app.doc,t,x,z); }
        if abs(x) <= t.span*0.5 && abs(z) <= t.span*0.5 {
            if s.drag == 1 && s.stroke.cells != 0 { return ak_terrain_sample(&s.stroke,x,z); }
            return ak_terrain_sample(t,x,z);
        }
        if s.page < 2 {
            for i in 0..len(&s.adjacent) {
                let part: &AkLandNeighbor = &s.adjacent[i];
                let u: F32 = x-part.offset.x;
                let v: F32 = z-part.offset.z;
                if abs(u) > t.span*0.5 || abs(v) > t.span*0.5 || part.slot >= len(&app.doc.live.scene.world.entities) { continue; }
                let mut hit: AkTerrainPoint = zero<AkTerrainPoint>();
                if part.stroke.cells != 0 { hit = ak_terrain_sample(&part.stroke,u,v); }
                else { hit = ak_terrain_sample(&app.doc.live.scene.world.entities[part.slot].terrain,u,v); }
                hit.p = ak_geo_add(hit.p,part.offset);
                return hit;
            }
        }
        return zero<AkTerrainPoint>();
    }

    fn ak_land_project(e: &AkEntity, camera: AkRasterCamera, ortho: Bool, vp: AkRect, p: AkVec3) -> AkViewPoint {
        let t: AkEulerTransform = e.transform.value;
        let delta: AkVec3 = ak_geo_rotate(ak_transform_quat_from_euler(t.rotation),ak_raster_product(p,t.scale));
        let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(e),delta,1024.0);
        let mut v: AkViewPoint = ak_view_project(camera,ortho,cast<F32>(vp.w),cast<F32>(vp.h),point);
        v.x = v.x+cast<F32>(vp.x); v.y = v.y+cast<F32>(vp.y);
        return v;
    }

    fn ak_land_cursor(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        if app.land.brush == 0 || !s.hover.hit || s.page > 2 || app.drag.button != 0 { return; }
        let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        let camera: AkRasterCamera = ak_view_camera(app.view);
        let mut color: U32 = 0xff6bf2ce;
        if app.land.brush == 9 {
            if ak_land_normal(e,s.hover.n).y < 0.66913 || (!ak_land_streamed(&app.doc) &&
                (abs(s.hover.p.x) > e.terrain.span*0.5 || abs(s.hover.p.z) > e.terrain.span*0.5)) { color = 0xffff816c; }
            let bottom: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,s.hover.p);
            let top: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_geo_add(s.hover.p,AkVec3(0.0,1.8,0.0)));
            if bottom.visible && top.visible {
                ak_line(&mut c.frame,bottom.x,bottom.y,top.x,top.y,color);
                ak_line(&mut c.frame,top.x-6.0,top.y,top.x+6.0,top.y,color);
            }
        }
        if s.erase || app.land.brush == 2 { color = 0xffffb16e; }
        let mut prev: AkViewPoint = zero<AkViewPoint>();
        for i in 0..65 {
            let angle: F32 = cast<F32>(i)*0.09817477042;
            let mut radius: F32 = s.values[0];
            if app.land.brush == 9 { radius = 0.45; }
            else if s.square && s.page < 2 { radius = radius/ak_geo_max_scalar(abs(cos(angle)),abs(sin(angle))); }
            let x: F32 = s.hover.p.x+cos(angle)*radius;
            let z: F32 = s.hover.p.z+sin(angle)*radius;
            let point: AkTerrainPoint = ak_land_cursor_sample(app,&e.terrain,x,z);
            if !point.hit { prev.visible = false; continue; }
            let cur: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,point.p);
            if prev.visible && cur.visible { ak_line(&mut c.frame,prev.x,prev.y,cur.x,cur.y,color); }
            prev = cur;
        }
        if s.drag != 1 { return; }
        for i in 0..len(&s.stamps) {
            let p: AkVec3 = s.stamps[i];
            let hit: AkTerrainPoint = ak_land_cursor_sample(app,&e.terrain,p.x,p.z);
            if !hit.hit { continue; }
            let v: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,hit.p);
            if v.visible { ak_rect(&mut c.frame,AkRect(cast<I32>(floor(v.x))-1,cast<I32>(floor(v.y))-1,3,3),color); }
        }
        if s.page == 2 || app.land.brush == 11 { return; }
        let side: USize = e.terrain.cells+1;
        let prior: USize = ak_layer_slot(&e.terrain,s.layer);
        let marked: USize = ak_layer_slot(&s.stroke,s.layer);
        if len(&s.stroke.heights) != side*side { return; }
        // Limit the wire preview only. Dabs and committed heights always use
        // every sample, even when the brush covers a whole 4096-pixel map.
        let mut left: USize = 0; let mut top: USize = 0;
        let mut right: USize = side; let mut bottom: USize = side;
        let mut stride: USize = 1;
        if side > 257 && len(&s.stamps) != 0 {
            let n: F32 = cast<F32>(s.stroke.cells);
            let scale: F32 = n/s.stroke.span;
            let mut l: F32 = n; let mut b: F32 = 0.0;
            let mut a: F32 = n; let mut r: F32 = 0.0;
            for k in 0..len(&s.stamps) {
                let p: AkVec3 = s.stamps[k];
                l = ak_geo_min_scalar(l,(p.x-p.y)*scale+n*0.5);
                r = ak_geo_max_scalar(r,(p.x+p.y)*scale+n*0.5);
                a = ak_geo_min_scalar(a,(p.z-p.y)*scale+n*0.5);
                b = ak_geo_max_scalar(b,(p.z+p.y)*scale+n*0.5);
            }
            left = cast<USize>(ak_math_clamp(floor(l),0.0,n)); right = cast<USize>(ak_math_clamp(ceil(r),0.0,n))+1;
            top = cast<USize>(ak_math_clamp(floor(a),0.0,n)); bottom = cast<USize>(ak_math_clamp(ceil(b),0.0,n))+1;
            while (right-left)*(bottom-top) > 32768*stride*stride { stride = stride+1; }
        }
        let cols: USize = (right-left+stride-1)/stride;
        for sample in 0..cols*((bottom-top+stride-1)/stride) {
            let i: USize = (top+(sample/cols)*stride)*side+left+(sample%cols)*stride;
            if s.page == 0 && e.terrain.heights[i] == s.stroke.heights[i] { continue; }
            if s.page == 1 {
                let mut before: U32 = 0;
                if len(&e.terrain.paint) != 0 { before = e.terrain.paint[i]; }
                if s.layer < 4 && (len(&s.stroke.paint) == 0 || s.stroke.paint[i] == before) {
                    let mut delta: Bool = false;
                    for j in 0..len(&s.stroke.layers) {
                        if i < len(&s.stroke.layers[j].mask) && j < len(&e.terrain.layers) &&
                            i < len(&e.terrain.layers[j].mask) && s.stroke.layers[j].mask[i] != e.terrain.layers[j].mask[i] { delta = true; break; }
                    }
                    if !delta { continue; }
                }
                if s.layer >= 4 {
                    if marked == len(&s.stroke.layers) || i >= len(&s.stroke.layers[marked].mask) { continue; }
                    let mut old: U8 = 0;
                    if prior < len(&e.terrain.layers) && i < len(&e.terrain.layers[prior].mask) { old = e.terrain.layers[prior].mask[i]; }
                    if old == s.stroke.layers[marked].mask[i] { continue; }
                }
            }
            let v: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side,i/side));
            if !v.visible { continue; }
            if s.page == 1 {
                let mut tint: U32 = color;
                if !s.erase && marked < len(&s.stroke.layers) {
                    let tex: &AkLandLayer = &s.stroke.layers[marked];
                    let u: USize = ((i%side)*tex.repeats*128/s.stroke.cells)%128;
                    let w: USize = ((i/side)*tex.repeats*128/s.stroke.cells)%128;
                    if ak_land_pixels_valid(tex) { tint = ak_paint_rgb(tex.pixels[w*128+u]); }
                }
                ak_rect(&mut c.frame,AkRect(cast<I32>(floor(v.x))-2,cast<I32>(floor(v.y))-2,5,5),tint);
            } else {
                if i%side >= stride {
                    let u: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side-stride,i/side));
                    if u.visible { ak_line(&mut c.frame,u.x,u.y,v.x,v.y,color); }
                }
                if i >= side*stride {
                    let u: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side,i/side-stride));
                    if u.visible { ak_line(&mut c.frame,u.x,u.y,v.x,v.y,color); }
                }
            }
        }
    }

    fn ak_land_dimension_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect, i: USize) -> Unit {
        let labels: Array<Utf8,8> = array<Array<Utf8,8>>("Tile X/Z (m)","Cells / side","Height scale (x)","Black (m)","White (m)","Flow steps","Rock beds (m)","Talus (deg)");
        ak_ui_text(c,AkRect(r.x+4,r.y,108,r.h),utf8_bytes(labels[i]),13,0xffc7d4e4);
        let box_: AkRect = AkRect(r.x+115,r.y+1,r.w-115,r.h-2);
        if app.field_ == 788+i { ak_ui_field(c,box_,app); return; }
        let text: Buffer<U8> = ak_property_decimal(cast<F64>(app.terrain.dimensions[i]),true);
        ak_rect(&mut c.frame,box_,0xff101720);
        ak_ui_text(c,AkRect(box_.x+5,box_.y,box_.w-10,box_.h),slice(&text,0,len(&text)),14,0xff9ee4d4);
    }

    fn ak_land_dimension_focus(app: &mut AkEditor, i: USize) -> Unit {
        ak_editor_reset_message(app);
        app.field_ = 788+i;
        app.text = ak_property_decimal(cast<F64>(app.terrain.dimensions[i]),true);
        app.caret = AkCaret(len(&app.text),0);
    }

    fn ak_land_size_pending(s: &AkLandStudio) -> Bool {
        return s.dimensions[0] != s.base.span || s.dimensions[1] != cast<F32>(s.base.cells) || s.dimensions[2] != 1.0;
    }

    fn ak_land_size_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let pending: Bool = ak_land_size_pending(s);
        let stream: Bool = app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain.streaming;
        let io: Bool = app.native_window != 0 && !pending;
        ak_rect(&mut c.frame,AkRect(vp.x+8,vp.y+71,242,288),0xff1a212b);
        let mut grid: Buffer<U8> = buffer<U8>(0);
        let side: U64 = cast<U64>(s.dimensions[1])+1;
        ak_text_unsigned(&mut grid,side); ak_text_append(&mut grid,utf8_bytes(" x ")); ak_text_unsigned(&mut grid,side);
        ak_text_append(&mut grid,utf8_bytes("    /    "));
        let pitch: Buffer<U8> = ak_property_decimal(cast<F64>(s.dimensions[0])/cast<F64>(s.dimensions[1]),true);
        ak_text_append(&mut grid,slice(&pitch,0,len(&pitch))); ak_text_append(&mut grid,utf8_bytes(" m per cell"));
        ak_ui_text(c,ak_land_row(vp,0,0,1),slice(&grid,0,len(&grid)),13,0xff93d9ce);
        for i in 0..3 { ak_land_dimension_draw(c,app,ak_land_row(vp,1+i,0,1),i); }
        let mut apply: Utf8 = "Apply size";
        if len(&s.adjacent) != 0 { apply = "Resize linked"; }
        ak_ui_button(c,ak_land_row(vp,4,0,2),apply,pending,pending);
        ak_ui_button(c,ak_land_row(vp,4,1,2),"Reset",false,pending);
        let mut grid_mode: Utf8 = "Native grid";
        if s.height_fit { grid_mode = "Fit to grid"; }
        ak_ui_button(c,ak_land_row(vp,5,0,2),grid_mode,!s.height_fit,!stream);
        let mut mode: Utf8 = "Manual range";
        if s.height_auto { mode = "Auto range"; }
        ak_ui_button(c,ak_land_row(vp,5,1,2),mode,s.height_auto,true);
        for i in 0..2 { ak_land_dimension_draw(c,app,ak_land_row(vp,6+i,0,1),3+i); }
        ak_ui_button(c,ak_land_row(vp,8,0,2),"Import...",false,io && !stream);
        ak_ui_button(c,ak_land_row(vp,8,1,2),"Export PNG16",false,io);
        if pending { ak_label(c,ak_land_row(vp,9,0,1),"Apply or reset size first",0xffefc283); return; }
        if stream { ak_label(c,ak_land_row(vp,9,0,1),"Infinite mode: source export only",0xffefc283); return; }
        let mut range: Buffer<U8> = ak_text_copy(utf8_bytes("Tile   "));
        let low: Buffer<U8> = ak_property_decimal(cast<F64>(s.elevation_min),true);
        let high: Buffer<U8> = ak_property_decimal(cast<F64>(s.elevation_max),true);
        ak_text_append(&mut range,slice(&low,0,len(&low))); ak_text_append(&mut range,utf8_bytes(" ... "));
        ak_text_append(&mut range,slice(&high,0,len(&high))); ak_text_append(&mut range,utf8_bytes(" m"));
        ak_ui_text(c,ak_land_row(vp,9,0,1),slice(&range,0,len(&range)),13,0xffa8bbce);
    }

    fn ak_land_height_file(app: &mut AkEditor, path: Slice<U8>, save: Bool) -> Bool {
        if !ak_land_selected(&app.doc) || len(path) == 0 || app.play.active { return false; }
        ak_land_preset(&app.doc,&mut app.terrain);
        if ak_land_size_pending(&app.terrain) { return ak_edit_fail(&mut app.doc,"Apply or reset terrain size first",path,0); }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let low: F32 = app.terrain.dimensions[3]; let high: F32 = app.terrain.dimensions[4];
        let automatic: Bool = app.terrain.height_auto;
        if save {
            let code: I32 = ak_height_export(&app.doc.live.scene.world.entities[slot].terrain,path,low,high,automatic);
            if code != 0 { return ak_edit_fail(&mut app.doc,ak_height_status(code),path,0); }
            app.notice = ak_text_copy(utf8_bytes("Exported 16-bit grayscale PNG with height range"));
            return true;
        }
        if app.doc.live.scene.world.entities[slot].terrain.streaming {
            return ak_edit_fail(&mut app.doc,"Turn off Infinite in Tiles before importing heights",path,0);
        }
        let mut limits: AkHeightRange = AkHeightRange(low,high,false);
        let mut image: AkImage = zero<AkImage>();
        let code: I32 = ak_height_read(path,&mut limits,automatic,&mut image);
        if code != 0 { return ak_edit_fail(&mut app.doc,ak_height_status(code),path,0); }
        if !app.terrain.height_fit && (image.width != image.height || image.width < 5 || image.width > 4096) {
            return ak_edit_fail(&mut app.doc,"Native grid needs a square 5-4096 px map. Choose Fit to grid for other sizes",path,0);
        }
        if !app.terrain.height_fit && image.width != app.doc.live.scene.world.entities[slot].terrain.cells+1 {
            if len(&app.terrain.adjacent) != 0 {
                return ak_edit_fail(&mut app.doc,"Native grid needs a single landscape. Use Fit to grid for linked objects",path,0);
            }
            // Replace heights and resample only the paint masks. One document
            // transaction covers the resolution, material maps and plant heights.
            let mut next: AkEditState = ak_edit_branch(&app.doc.live);
            ak_size_resample(&app.doc.live.scene.world.entities[slot].terrain,&mut next.scene.world.entities[slot].terrain,image.width-1,false);
            ak_height_write(&mut next.scene.world.entities[slot].terrain,&image,limits);
            ak_land_refit(&app.doc,&mut next,slot);
            if !ak_edit_apply(&mut app.doc,move next,true,false) { return false; }
            ak_land_neighbors(&app.doc,&mut app.terrain);
            app.terrain.values[12] = cast<F32>(image.width-1);
            ak_land_rebase(&app.doc,&mut app.terrain);
            ak_land_preview(&mut app.terrain);
            app.terrain.hover = zero<AkTerrainPoint>();
            app.notice = ak_text_copy(utf8_bytes("Imported one height per pixel. Ctrl+Z restores the previous grid"));
            return true;
        }
        let mut tile: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        ak_height_write(&mut tile,&image,limits);
        let mut changed: Bool = false;
        for i in 0..len(&tile.heights) {
            if tile.heights[i] != app.doc.live.scene.world.entities[slot].terrain.heights[i] { changed = true; break; }
        }
        if !changed { app.notice = ak_text_copy(utf8_bytes("Heightmap already matches this tile")); return true; }
        if !ak_land_publish(&mut app.doc,move tile) { return false; }
        ak_land_rebase(&app.doc,&mut app.terrain);
        app.notice = ak_text_copy(utf8_bytes("Heightmap imported. Ctrl+Z restores previous heights"));
        return true;
    }

    fn ak_land_size_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        ak_editor_reset_message(app);
        for i in 0..5 {
            let mut row: USize = 1+i;
            if i >= 3 { row = i+3; }
            if ak_rect_hit(ak_land_row(vp,row,0,1),x,y) { ak_land_dimension_focus(app,i); return; }
        }
        if ak_rect_hit(ak_land_row(vp,4,1,2),x,y) {
            app.terrain.dimensions[0] = app.terrain.base.span;
            app.terrain.dimensions[1] = cast<F32>(app.terrain.base.cells);
            app.terrain.dimensions[2] = 1.0;
            return;
        }
        if ak_rect_hit(ak_land_row(vp,4,0,2),x,y) {
            if !ak_land_size_pending(&app.terrain) { return; }
            let span: F32 = app.terrain.dimensions[0];
            let cells: USize = cast<USize>(app.terrain.dimensions[1]);
            if ak_land_resize(&mut app.doc,span,cells,app.terrain.dimensions[2]) {
                ak_land_neighbors(&app.doc,&mut app.terrain);
                app.terrain.values[11] = span; app.terrain.values[12] = cast<F32>(cells);
                ak_land_rebase(&app.doc,&mut app.terrain);
                ak_land_preview(&mut app.terrain);
                app.terrain.hover = zero<AkTerrainPoint>();
                app.notice = ak_text_copy(utf8_bytes("Terrain resized. Ctrl+Z restores all linked tiles"));
            }
            return;
        }
        if ak_rect_hit(ak_land_row(vp,5,0,2),x,y) {
            app.terrain.height_fit = !app.terrain.height_fit;
            if app.terrain.height_fit { app.notice = ak_text_copy(utf8_bytes("Fit to grid resamples imported pixels to the current size")); }
            else { app.notice = ak_text_copy(utf8_bytes("Native grid preserves every pixel of a square map up to 4096 x 4096")); }
            return;
        }
        if ak_rect_hit(ak_land_row(vp,5,1,2),x,y) {
            app.terrain.height_auto = !app.terrain.height_auto;
            if app.terrain.height_auto { app.notice = ak_text_copy(utf8_bytes("Auto uses the tile range on export. Files without an AK range use Black and White on import")); }
            else { app.notice = ak_text_copy(utf8_bytes("Black and White set the import and export range. Values outside it are clipped")); }
            return;
        }
        let save: Bool = ak_rect_hit(ak_land_row(vp,8,1,2),x,y);
        if !save && !ak_rect_hit(ak_land_row(vp,8,0,2),x,y) { return; }
        if app.native_window == 0 || ak_land_size_pending(&app.terrain) { return; }
        if !save && app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain.streaming { return; }
        let root: Buffer<U8> = ak_file_full(slice(&app.doc.root,0,len(&app.doc.root)));
        let mut name: Utf8 = "Heightmap.png";
        if !save { name = ""; }
        let initial: Buffer<U8> = ak_asset_join(slice(&root,0,len(&root)),utf8_bytes(name));
        let choice: AkFileChoice = ak_file_pick(app.native_window,slice(&initial,0,len(&initial)),save,19);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { ak_edit_fail(&mut app.doc,"Heightmap dialog failed",utf8_bytes(""),cast<I32>(choice.error)); return; }
        if len(&choice.path) != 0 { ak_land_height_file(app,slice(&choice.path,0,len(&choice.path)),save); }
    }

    fn ak_land_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.play.active || vp.w < 360 || vp.h < 365 { return; }
        ak_ui_button(c,ak_land_button(vp,0),"Landscape",app.land.open,true);
        if !app.land.open { return; }
        let selected: Bool = ak_land_selected(&app.doc);
        let s: &AkLandStudio = &app.terrain;
        let mut page: USize = s.page;
        if !selected { page = 3; } else { ak_land_cursor(c,app,vp); }
        let mut size: Utf8 = "Terrain Size";
        if vp.w < 444 { size = "Size"; }
        let tabs: Array<Utf8,7> = array<Array<Utf8,7>>("Sculpt","Paint","Plants","Tiles","Graph","Forests",size);
        for i in 0..7 { ak_ui_button(c,ak_land_tab(vp,i),tabs[i],page == i,i == 3 || selected); }
        if page == 6 { ak_land_size_draw(c,app,vp); return; }
        if page == 2 && vp.w < 505 && ak_land_palette_open(s,vp) { ak_land_palette_draw(c,app,vp); return; }
        if page == 1 { ak_paint_draw(c,app,vp); return; }
        if page == 5 { ak_forest_panel(c,app,vp); return; }
        if page == 4 { ak_land_nodes_draw(c,app,vp); return; }
        ak_rect(&mut c.frame,AkRect(vp.x+8,vp.y+71,242,288),0xff1a212b);
        for row in 0..10 {
            if page == 0 && app.land.brush == 11 && row >= 5 && row <= 7 {
                ak_land_dimension_draw(c,app,ak_land_sculpt_row(vp,row,0,1,true),row); continue;
            }
            let field_: USize = ak_land_control(page,row);
            if field_ < 17 { ak_land_field(c,app,ak_land_row(vp,row,0,1),field_); }
        }
        if page == 3 {
            ak_ui_button(c,ak_land_row(vp,4,0,2),"+ Terrain",true,true);
            ak_ui_button(c,ak_land_row(vp,4,1,2),"+ Flat",false,true);
            if selected {
                ak_ui_button(c,ak_land_row(vp,5,0,1),"Height from selected image",false,true);
                let sides: Array<Utf8,4> = array<Array<Utf8,4>>("+ West","+ East","+ South","+ North");
                for j in 0..4 { ak_ui_button(c,ak_land_row(vp,6+j/2,j%2,2),sides[j],false,true); }
                ak_ui_button(c,ak_land_row(vp,8,0,2),"Rebuild seed",false,true);
                ak_ui_button(c,ak_land_row(vp,8,1,2),"Fill 3x3",false,len(&s.adjacent) < 8);
                ak_ui_button(c,ak_land_row(vp,9,0,1),"Flatten to set height",false,true);
                let land: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain;
                ak_ui_button(c,AkRect(vp.x+258,vp.y+76,181,26),"Infinite Scene + Game",land.streaming,true);
                ak_ui_button(c,AkRect(vp.x+258,vp.y+104,181,26),"Next scatter object",land.scatter != 0,true);
                let label: AkRect = AkRect(vp.x+258,vp.y+132,181,26);
                if land.scatter != 0 && cast<USize>(land.scatter) <= len(&app.doc.live.scene.world.entities) &&
                    app.doc.live.scene.world.slots[cast<USize>(land.scatter)-1].generation == land.scatter_generation {
                    let obj: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(land.scatter)-1];
                    ak_label(c,label,"",0xff1c2632); ak_ui_text(c,label,slice(&obj.name,0,len(&obj.name)),14,0xffcddaea);
                } else { ak_label(c,label,"Scatter off",0xffccddee); }
                ak_ui_button(c,AkRect(vp.x+258,vp.y+160,181,26),"Add mesh + scatter",false,app.browser.selected != 0);
                ak_label(c,AkRect(vp.x+258,vp.y+188,181,23),"Or drop a static mesh",0xffa8bbce);
                if land.streaming {
                    ak_ui_button(c,AkRect(vp.x+258,vp.y+216,181,26),"Match Game camera",ak_view_matched(app.view),true);
                }
            } else { ak_label(c,ak_land_row(vp,6,0,1),"Select a terrain to edit it",0xffa8bbce); }
        } else if page == 2 {
            ak_ui_button(c,ak_land_row(vp,0,0,2),"Grass",!s.trees,true);
            ak_ui_button(c,ak_land_row(vp,0,1,2),"Trees",s.trees,true);
            ak_ui_button(c,ak_land_row(vp,1,0,2),"Brush",app.land.brush == 7,true);
            ak_ui_button(c,ak_land_row(vp,1,1,2),"Scatter",false,true);
            ak_land_palette_draw(c,app,vp);
        } else {
            if page == 0 {
                let tools: Array<Utf8,6> = array<Array<Utf8,6>>("Raise","Lower","Set height","Smooth","Noise","Sample");
                for i in 0..6 {
                    ak_ui_button(c,ak_land_row(vp,i/3,i%3,3),tools[i],app.land.brush == cast<U32>(i+1),true);
                }
            }
            let mut shape: USize = 7;
            let eroding: Bool = page == 0 && app.land.brush == 11;
            if eroding { shape = 9; ak_land_gully_draw(c,s,vp); }
            ak_ui_button(c,ak_land_sculpt_row(vp,shape,0,2,eroding),"Round",!s.square,true);
            ak_ui_button(c,ak_land_sculpt_row(vp,shape,1,2,eroding),"Square",s.square,true);
            let mut action: Utf8 = "Stamp graph";
            if app.land.brush == 10 { action = "Esc to exit"; }
            ak_ui_button(c,ak_land_sculpt_row(vp,8,0,2,eroding),action,app.land.brush == 10,true);
            if app.land.brush == 10 { ak_label(c,ak_land_row(vp,8,1,2),"Click to stamp",0xff6bf2ce); }
            else { ak_ui_button(c,ak_land_sculpt_row(vp,8,1,2,eroding),"Erosion",app.land.brush == 11,true); }
            if page == 0 && app.land.brush != 11 {
                let mut label: Utf8 = "Place player + camera";
                if ak_character_controlled(&app.doc.live.scene.characters,&app.doc.live.scene.physics) < len(&app.doc.live.scene.physics.bodies) { label = "Move player start"; }
                if app.land.brush == 9 { label = "Click terrain    /    Esc cancel"; }
                ak_ui_button(c,ak_land_row(vp,9,0,1),label,app.land.brush == 9,true);
            }
        }
        if page == 2 && vp.h >= 390 { ak_ui_button(c,ak_land_row(vp,10,0,1),"Shift + drag   Erase",false,false); }
    }


    fn ak_land_dab(s: &mut AkLandStudio, world: &AkWorld, tool: U32, p: AkVec3) -> Unit {
        let radius: F32 = s.values[0];
        if len(&s.stamps) < 4096 { push(&mut s.stamps,AkVec3(p.x,radius,p.z)); }
        if tool == 11 { return; }
        if s.page == 2 { s.changed = true; return; }
        let mut kind: U32 = 1;
        let mut value: F32 = s.values[1];
        let mut opacity: F32 = 1.0;
        let mut layer: USize = 0;
        let mut filter: AkPaintFilter = zero<AkPaintFilter>();
        if (tool == 2) != s.erase { value = -value; }
        if tool == 3 { kind = 2; value = s.values[4]; opacity = ak_math_saturate(s.values[1]); }
        if tool == 4 { kind = 3; value = s.values[1]; }
        if tool == 5 { kind = 5; }
        if tool == 8 {
            layer = s.layer;
            if !ak_paint_assigned(&s.stroke,layer) || (layer == 0 && s.erase) { return; }
            kind = 4; opacity = ak_math_saturate(s.values[1]); filter = ak_paint_limits(&*s);
        }
        let seed: U32 = s.stroke.seed;
        if ak_terrain_stamp_grid(&mut s.stroke,kind,p.x,p.z,radius,value,s.values[2],opacity,layer,s.square,s.erase,filter,
            &s.base.heights,s.domain,seed) { s.changed = true; }
        let reach: F32 = s.stroke.span*0.5+radius;
        for i in 0..len(&s.adjacent) {
            let part: &mut AkLandNeighbor = &mut s.adjacent[i];
            let u: F32 = p.x-part.offset.x;
            let v: F32 = p.z-part.offset.z;
            if abs(u) > reach || abs(v) > reach || part.slot >= len(&world.entities) { continue; }
            if part.stroke.cells == 0 {
                let tile: &AkTerrain = &world.entities[part.slot].terrain;
                if kind == 4 && !ak_paint_matches(&s.stroke,tile) { continue; }
                part.stroke = ak_terrain_copy(tile);
            }
            let mut domain: AkVec3 = s.domain;
            if kind == 5 {
                domain.x = domain.x+floor(part.offset.x/s.stroke.span+0.5);
                domain.z = domain.z+floor(part.offset.z/s.stroke.span+0.5);
            }
            if ak_terrain_stamp_grid(&mut part.stroke,kind,u,v,radius,value,s.values[2],opacity,layer,s.square,s.erase,filter,
                &world.entities[part.slot].terrain.heights,domain,seed) { s.changed = true; }
        }
    }

    fn ak_land_trace(s: &mut AkLandStudio, world: &AkWorld, tool: U32, hit: AkTerrainPoint) -> Unit {
        s.hover = hit;
        if !hit.hit { s.last = hit; s.gap = 0.0; return; }
        if ak_ecs_row(world,s.owner) == 0 { return; }
        let tile: &AkTerrain = &world.entities[cast<USize>(s.owner.index)-1].terrain;
        if tile.cells == 0 { return; }
        let spacing: F32 = ak_geo_max_scalar(s.values[0]*s.values[3],tile.span/cast<F32>(tile.cells)*0.2);
        if !s.last.hit { ak_land_dab(s,world,tool,hit.p); s.gap = spacing; }
        else {
            let diff: AkVec3 = ak_geo_subtract(hit.p,s.last.p);
            let dist: F32 = sqrt(diff.x*diff.x+diff.z*diff.z);
            if dist > 0.000001 {
                let mut pos: F32 = s.gap;
                while pos <= dist && len(&s.stamps) < 4096 {
                    let point: AkVec3 = ak_geo_add(s.last.p,ak_geo_scale(diff,pos/dist));
                    ak_land_dab(s,world,tool,point);
                    pos = pos+spacing;
                }
                s.gap = ak_geo_max_scalar(0.0,pos-dist);
            }
        }
        s.last = hit;
    }

    fn ak_land_motion(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, finish: Bool) -> Unit {
        if !ak_land_selected(&app.doc) || app.terrain.revision != app.doc.live.revision ||
            app.terrain.owner.index != app.doc.live.selected.index || app.terrain.owner.generation != app.doc.live.selected.generation {
            ak_land_abort(&mut app.terrain); return;
        }
        if app.land.brush == 8 {
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            if !ak_paint_assigned(&app.doc.live.scene.world.entities[slot].terrain,app.terrain.layer) ||
                (app.terrain.layer == 0 && app.terrain.erase) { ak_land_abort(&mut app.terrain); return; }
        }
        let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
        ak_land_trace(&mut app.terrain,&app.doc.live.scene.world,app.land.brush,hit);
        if !finish { return; }
        if app.land.brush == 11 {
            let steps: USize = cast<USize>(app.terrain.dimensions[5]);
            let beds: F32 = app.terrain.dimensions[6];
            let angle: F32 = app.terrain.dimensions[7];
            let size: F32 = app.terrain.gully_size;
            app.terrain.changed = ak_land_erode_scaled(&mut app.terrain,&app.doc.live.scene.world,steps,beds,angle,size);
            if !app.terrain.changed { app.notice = ak_text_copy(utf8_bytes("No material moved. Increase radius or choose a steeper slope")); }
        }
        if app.terrain.changed {
            if app.terrain.page == 2 {
                // Only child entities changed. Keep the terrain base and graph preview.
                if ak_land_vegetation(&mut app.doc,&app.terrain) { app.terrain.revision = app.doc.live.revision; }
            } else {
                ak_land_finish_stroke(&mut app.doc,&app.terrain);
                ak_land_rebase(&app.doc,&mut app.terrain);
            }
        }
        ak_land_abort(&mut app.terrain); app.terrain.hover = hit;
    }


    fn ak_soil_material(lib: &AkMeshLibrary, mat: AkMeshMaterial, layer: USize) -> AkLandLayer {
        let mut item: AkLandLayer = AkLandLayer(layer,buffer<U32>(16384),4,buffer<U8>(0),buffer<U32>(49152));
        for k in 0..16384 {
            let u: F32 = (cast<F32>(k%128)+0.5)/128.0;
            let v: F32 = 1.0-(cast<F32>(k/128)+0.5)/128.0;
            let tex: AkTextureSample = ak_mat_texel(lib,mat,0,u,v,128.0);
            let mut base: AkVec3 = mat.diffuse;
            if tex.alpha > 0.00001 { base = ak_raster_product(base,ak_geo_scale(tex.color,1.0/tex.alpha)); }
            let mut normal: AkVec3 = AkVec3(0.5,0.5,1.0);
            if mat.maps.images[0] != 0 {
                normal = ak_mat_texel(lib,mat,1,u,v,128.0).color;
                normal.x = 0.5+(normal.x-0.5)*mat.maps.normal_scale;
                normal.y = 0.5+(normal.y-0.5)*mat.maps.normal_scale;
            }
            let rm: AkVec3 = ak_mat_texel(lib,mat,2,u,v,128.0).color;
            let ao: F32 = ak_mat_texel(lib,mat,3,u,v,128.0).color.x;
            let glow: AkVec3 = ak_raster_product(mat.surface.emission,ak_mat_texel(lib,mat,4,u,v,128.0).color);
            let packed: AkVec3 = AkVec3(F32(1.0)-mat.maps.occlusion*(1.0-ao),rm.y*mat.surface.roughness,rm.z*mat.surface.metallic);
            item.pixels[k] = ak_soil_pack(base,false);
            item.pbr[k] = ak_soil_pack(normal,true); item.pbr[k+16384] = ak_soil_pack(packed,true);
            item.pbr[k+32768] = ak_soil_pack(glow,false);
        }
        return move item;
    }

    fn ak_layer_replace(doc: &mut AkDocument, item: AkLandLayer) -> Bool {
        if !ak_land_selected(&*doc) || item.channel >= 12 || !ak_land_pixels_valid(&item) ||
            (len(&item.pbr) != 0 && len(&item.pbr) != 49152) { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let at: USize = ak_layer_slot(&t,item.channel);
        let mut layer: AkLandLayer = move item;
        if at == len(&t.layers) {
            if layer.channel >= 4 { resize(&mut layer.mask,len(&t.heights)); }
            push(&mut t.layers,move layer);
        } else {
            layer.repeats = t.layers[at].repeats;
            layer.mask = ak_text_copy(slice(&t.layers[at].mask,0,len(&t.layers[at].mask)));
            t.layers[at] = move layer;
        }
        return ak_land_publish_paint(doc,move t);
    }

    // The displayed terrain binding may already be a composite. Re-resolve the
    // Inspector inputs so replacing one layer never captures all the other layers.
    fn ak_soil_from_inspector(doc: &mut AkDocument, slot: USize, channel: USize) -> Bool {
        if !ak_land_selected(&*doc) || slot != cast<USize>(doc.live.selected.index)-1 || channel >= 12 ||
            len(&doc.live.scene.world.entities[slot].maps) > 5 { return false; }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
        let mut store_: AkRenderStore = zero<AkRenderStore>();
        store_.library = ak_mesh_library();
        let mut images: Array<USize,5> = zero<Array<USize,5>>();
        let mut layer: AkLandLayer = zero<AkLandLayer>();
        {
            let entity: &AkEntity = &doc.live.scene.world.entities[slot];
            let base: USize = ak_render_material_reference(&mut store_,&mut source,slice(&entity.mesh.material,0,len(&entity.mesh.material)));
            if store_.issue.status == 0 {
                for j in 0..len(&entity.maps) {
                    let file: &Buffer<U8> = &entity.maps[j].path;
                    if len(file) == 0 { continue; }
                    images[j] = ak_render_texture_semantic(&mut store_,&mut source,utf8_bytes(""),slice(file,0,len(file)),j > 0 && j < 4,j == 1);
                    if images[j] == 0 { break; }
                }
                if store_.issue.status == 0 {
                    let b: AkMeshBinding = ak_mesh_bind_effects(&mut store_.library,3,base,entity.surface,entity.emitter,images);
                    layer = ak_soil_material(&store_.library,store_.library.materials[b.material],channel);
                }
            }
        }
        if len(&layer.pixels) == 0 { return ak_edit_fail(doc,"Cannot resolve Inspector material maps",utf8_bytes(""),store_.issue.status); }
        return ak_layer_replace(doc,move layer);
    }

    // Embedded maps use RGB in the low bytes. Match the default inputs of ak_mesh_land_channels.
    fn ak_paint_neutral(map_: USize) -> U32 {
        if map_ == 1 { return 0xff8080; }
        if map_ == 2 { return 0x00d6ff; }
        return 0;
    }

    fn ak_paint_hd(l: &mut AkLandLayer, index: USize, image: &AkImage) -> Unit {
        let old: U32 = ak_land_hd_code(&*l);
        let mut code: U32 = old & (U32(65535) ^ (U32(15) << cast<U32>(4*index)));
        for k in 8..13 {
            if image.valid && image.width == image.height && image.width == cast<USize>(U32(1)<<cast<U32>(k)) {
                code = code | (cast<U32>(k)<<cast<U32>(4*index));
            }
        }
        if code == 0 { resize(&mut l.pixels,16384); return; }
        let mut dst: Buffer<U32> = buffer<U32>(16385+ak_land_hd_count(code,4));
        for i in 0..16384 { dst[i] = l.pixels[i]; }
        dst[16384] = code;
        let mut pos: USize = 16385;
        for j in 0..4 {
            let side: USize = ak_land_hd_side(code,j);
            if side == 0 { continue; }
            let src: USize = 16385+ak_land_hd_count(old,j);
            if j == index {
                for i in 0..side*side { dst[pos+i] = image.pixels[i]&16777215; }
            } else {
                for i in 0..side*side { dst[pos+i] = l.pixels[src+i]; }
            }
            pos = pos+side*side;
        }
        l.pixels = move dst;
    }

    fn ak_paint_map_set(layer: &AkLandLayer, map_: USize) -> Bool {
        if map_ == 0 || map_ > 3 || len(&layer.pbr) != 49152 { return false; }
        if ak_land_hd_side(ak_land_hd_code(layer),map_) != 0 { return true; }
        let value: U32 = ak_paint_neutral(map_);
        let first: USize = (map_-1)*16384;
        for i in first..first+16384 { if layer.pbr[i] != value { return true; } }
        return false;
    }

    fn ak_paint_reset_map(app: &mut AkEditor, channel: USize, map_: USize) -> Bool {
        if !ak_land_selected(&app.doc) || channel >= 12 || map_ == 0 || map_ > 3 { return false; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        let at: USize = ak_layer_slot(&t,channel);
        if at == len(&t.layers) || !ak_paint_map_set(&t.layers[at],map_) { return false; }
        let value: U32 = ak_paint_neutral(map_);
        let first: USize = (map_-1)*16384;
        for i in first..first+16384 { t.layers[at].pbr[i] = value; }
        let empty: AkImage = zero<AkImage>();
        ak_paint_hd(&mut t.layers[at],map_,&empty);
        if !ak_paint_map_set(&t.layers[at],1) && !ak_paint_map_set(&t.layers[at],2) && !ak_paint_map_set(&t.layers[at],3) {
            resize(&mut t.layers[at].pbr,0);
        }
        if !ak_land_publish_paint(&mut app.doc,move t) { return false; }
        ak_land_rebase(&app.doc,&mut app.terrain);
        return true;
    }

    fn ak_paint_layer_image(doc: &mut AkDocument, image: &AkImage, channel: USize, map_: USize) -> Bool {
        if !image.valid || !ak_image_size(image.width,image.height) || len(&image.pixels) != image.width*image.height ||
            !ak_land_selected(&*doc) || channel >= 12 || map_ > 3 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let at: USize = ak_layer_slot(&t,channel);
        if at == len(&t.layers) {
            if map_ != 0 { return ak_edit_fail(doc,"Assign the layer color texture first",utf8_bytes(""),0); }
            let mut tile: AkLandLayer = AkLandLayer(channel,buffer<U32>(16384),4,buffer<U8>(0),buffer<U32>(0));
            if channel >= 4 { resize(&mut tile.mask,len(&t.heights)); }
            push(&mut t.layers,move tile);
        }
        if map_ != 0 && len(&t.layers[at].pbr) == 0 {
            resize(&mut t.layers[at].pbr,49152);
            for plane in 1..4 {
                let value: U32 = ak_paint_neutral(plane);
                for i in 0..16384 { t.layers[at].pbr[(plane-1)*16384+i] = value; }
            }
        }
        let src: AkTextureLevel = AkTextureLevel(0,image.width,image.height);
        let dst: AkTextureLevel = AkTextureLevel(0,128,128);
        let raw: Bool = map_ == 1 || map_ == 2;
        // Area-filter color and emissive in linear light. Normal and ORM are linear data.
        for i in 0..16384 {
            let mut pixel: U32 = 0;
            if image.width == 128 && image.height == 128 { pixel = image.pixels[i]; }
            else {
                pixel = ak_texture_mip_pixel(&image.pixels,src,dst,i%128,i/128,&doc.library.linear,raw);
                if map_ == 1 && (image.width > 128 || image.height > 128) {
                    let v: AkVec3 = ak_texture_raw_pixel(pixel).color;
                    let n: AkVec3 = ak_geo_normalize(ak_geo_subtract(ak_geo_scale(v,2.0),AkVec3(1.0,1.0,1.0)),AkVec3(0.0,0.0,1.0));
                    pixel = ak_soil_pack(AkVec3(0.5+0.5*n.x,0.5+0.5*n.y,0.5+0.5*n.z),true);
                }
            }
            if map_ == 0 { t.layers[at].pixels[i] = pixel&16777215; }
            else { t.layers[at].pbr[(map_-1)*16384+i] = pixel&16777215; }
        }
        ak_paint_hd(&mut t.layers[at],map_,image);
        return ak_land_publish_paint(doc,move t);
    }

    // Reapplying a recipe can produce the same bytes. Mask and repeats belong
    // to the destination and are preserved even when the recipe changes.
    fn ak_paint_same_recipe(t: &AkTerrain, incoming: &AkLandLayer) -> Bool {
        let k: USize = ak_layer_slot(t,incoming.channel);
        if k == len(&t.layers) { return false; }
        let old: &AkLandLayer = &t.layers[k];
        if len(&old.pixels) != len(&incoming.pixels) || len(&old.pbr) != len(&incoming.pbr) { return false; }
        for i in 0..len(&old.pixels) { if old.pixels[i] != incoming.pixels[i] { return false; } }
        for i in 0..len(&old.pbr) { if old.pbr[i] != incoming.pbr[i] { return false; } }
        return true;
    }

    // Resolve a recipe once, before publishing any paint data. Map zero is a
    // complete PBR assignment. A map-row drop changes only that output.
    fn ak_paint_recipe_bake(t: &mut AkTexGen, doc: &mut AkDocument, path: Slice<U8>, channel: USize, map_: USize) -> Bool {
        if channel >= 12 || map_ > 3 || !ak_land_selected(&*doc) { return false; }
        if !ak_tex_valid(&t.graph) { return ak_edit_fail(doc,"Invalid TEXGEN graph",path,0); }
        if map_ == 0 && t.graph.outputs[0] == 0 { return ak_edit_fail(doc,"Connect Albedo in TEXGEN",path,0); }
        let mut layer: AkLandLayer = AkLandLayer(channel,buffer<U32>(16384),4,buffer<U8>(0),buffer<U32>(49152));
        if map_ != 0 {
            let terrain: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].terrain;
            let k: USize = ak_layer_slot(terrain,channel);
            if k == len(&terrain.layers) { return ak_edit_fail(doc,"Assign the layer color texture first",path,0); }
            let old: &AkLandLayer = &terrain.layers[k];
            layer.pixels = ak_land_words(&old.pixels);
            let empty: AkImage = zero<AkImage>();
            ak_paint_hd(&mut layer,map_,&empty);
            if len(&old.pbr) == 49152 {
                for i in 0..49152 { layer.pbr[i] = old.pbr[i]; }
            } else {
                for j in 1..4 {
                    let value: U32 = ak_paint_neutral(j);
                    for i in 0..16384 { layer.pbr[(j-1)*16384+i] = value; }
                }
            }
        }
        let outputs: Array<USize,4> = array<Array<USize,4>>(0,2,7,5);
        t.preview_node = false;
        for j in 0..4 {
            if map_ != 0 && map_ != j { continue; }
            t.channel = outputs[j];
            if j == 1 && t.graph.outputs[2] == 0 && t.graph.outputs[1] == 0 {
                if map_ != 0 { return ak_edit_fail(doc,"Connect Normal or Height in TEXGEN",path,0); }
                for i in 0..16384 { layer.pbr[i] = ak_paint_neutral(1); }
                continue;
            }
            if j == 3 && t.graph.outputs[5] == 0 {
                if map_ != 0 { return ak_edit_fail(doc,"Connect Emission in TEXGEN",path,0); }
                continue;
            }
            let plan: AkTexPlan = ak_tex_plan(&t.graph,t.channel,0);
            if plan.final_ == 0 { return ak_edit_fail(doc,"Invalid TEXGEN output",path,0); }
            for k in 0..len(&plan.passes) {
                if plan.passes[k].kind == 11 && plan.passes[k].texture == 0 {
                    return ak_edit_fail(doc,"Assign the missing TextureInput in TEXGEN",path,0);
                }
            }
            unsafe {
                let status: AkVkStatus = ak_tex_run(t,&plan,128);
                if status.result != 0 { return ak_edit_fail(doc,status.operation,path,status.result); }
            }
            if t.width != 128 || len(&t.image) != 16384 { return ak_edit_fail(doc,"Incomplete TEXGEN output",path,0); }
            // Match the bottom-up TEXGEN export and convert MRA to terrain ORM.
            for i in 0..16384 {
                let mut rgb: U32 = t.image[(127-i/128)*128+i%128]&0xffffff;
                if j == 2 { rgb = (rgb>>16) | (rgb&0xff00) | ((rgb&255)<<16); }
                if j == 0 { layer.pixels[i] = rgb; }
                else { layer.pbr[(j-1)*16384+i] = rgb; }
            }
        }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        if ak_paint_same_recipe(&doc.live.scene.world.entities[slot].terrain,&layer) { return true; }
        return ak_layer_replace(doc,move layer);
    }

    fn ak_paint_recipe_done(app: &mut AkEditor, channel: USize, map_: USize) -> Unit {
        ak_paint_select(&mut app.terrain,channel);
        app.terrain.paint_map = map_; app.land.brush = 8;
        ak_land_rebase(&app.doc,&mut app.terrain);
        app.notice = ak_text_copy(utf8_bytes("TEXGEN baked into Layer "));
        ak_text_unsigned(&mut app.notice,cast<U64>(channel+1));
    }

    fn ak_paint_recipe_file(app: &mut AkEditor, file: Slice<U8>, path: Slice<U8>, channel: USize, map_: USize) -> Bool {
        if app.play.active || !ak_land_selected(&app.doc) || channel >= 12 || map_ > 3 { return false; }
        let mut recipe: AkTexGen = zero<AkTexGen>();
        if !ak_tex_file(&mut recipe,file,false) { return ak_edit_fail(&mut app.doc,"Cannot open TEXGEN recipe",path,0); }
        recipe.gpu = ak_tex_take_gpu(&mut app.tex.gpu);
        let ok: Bool = ak_paint_recipe_bake(&mut recipe,&mut app.doc,path,channel,map_);
        app.tex.gpu = ak_tex_take_gpu(&mut recipe.gpu);
        if ok { ak_paint_recipe_done(app,channel,map_); }
        return ok;
    }

    // TEXGEN only targets a layer while Landscape Paint is active. Mesh Apply
    // keeps its normal Inspector behavior everywhere else.
    fn ak_paint_tex_target(app: &AkEditor) -> USize {
        if app.play.active || !app.land.open || app.terrain.page != 1 || app.terrain.layer >= 12 ||
            !ak_land_selected(&app.doc) || app.terrain.owner.index != app.doc.live.selected.index ||
            app.terrain.owner.generation != app.doc.live.selected.generation { return 0; }
        return app.terrain.layer+1;
    }

    fn ak_paint_tex_label(target: USize) -> Utf8 {
        let labels: Array<Utf8,13> = array<Array<Utf8,13>>("Apply PBR","Layer 1","Layer 2","Layer 3","Layer 4","Layer 5","Layer 6",
            "Layer 7","Layer 8","Layer 9","Layer 10","Layer 11","Layer 12");
        return labels[target];
    }

    fn ak_paint_tex_apply(app: &mut AkEditor, choice: USize) -> Bool {
        let target: USize = ak_paint_tex_target(&*app);
        if target == 0 || choice > len(&app.tex.entries) { return false; }
        let mut ok: Bool = false;
        if choice == 0 {
            let old: USize = app.tex.channel; let width: USize = app.tex.width;
            let preview: Bool = app.tex.preview_node;
            let pixels: Buffer<U32> = ak_tex_take_pixels(&mut app.tex.image);
            ok = ak_paint_recipe_bake(&mut app.tex,&mut app.doc,utf8_bytes(""),target-1,0);
            app.tex.channel = old; app.tex.width = width; app.tex.preview_node = preview;
            app.tex.image = move pixels;
        } else {
            let e: AkTexEntry = app.tex.entries[choice-1];
            let mut recipe: AkTexGen = zero<AkTexGen>();
            if !ak_tex_recipe(&mut recipe.graph,slice(&app.tex.catalog,e.offset,e.count)) {
                return ak_edit_fail(&mut app.doc,"Invalid TEXGEN library recipe",utf8_bytes(""),0);
            }
            recipe.gpu = ak_tex_take_gpu(&mut app.tex.gpu);
            ok = ak_paint_recipe_bake(&mut recipe,&mut app.doc,utf8_bytes(""),target-1,0);
            app.tex.gpu = ak_tex_take_gpu(&mut recipe.gpu);
        }
        if ok { ak_paint_recipe_done(app,target-1,0); }
        return ok;
    }

    fn ak_land_import(app: &mut AkEditor, key: USize, layer: USize) -> Bool {
        return ak_land_import_map(app,key,layer,0);
    }

    fn ak_paint_import(app: &mut AkEditor, key: USize, channel: USize, map_: USize) -> Bool {
        if channel >= 12 || map_ > 3 { return false; }
        return ak_land_import_map(app,key,channel,map_);
    }

    fn ak_land_import_map(app: &mut AkEditor, key: USize, layer: USize, map_: USize) -> Bool {
        if !ak_land_selected(&app.doc) || layer > 12 || (layer == 12 && map_ != 0) { return false; }
        if key < 7 || key-7 >= len(&app.manifest.records) || app.manifest.records[key-7].risk || app.manifest.records[key-7].duplicate {
            return ak_edit_fail(&mut app.doc,"Select an image in Project",utf8_bytes(""),0);
        }
        let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
        let path: Slice<U8> = slice(&name,0,len(&name));
        if layer < 12 && ak_asset_has_extension(path,utf8_bytes(".mtl")) {
            if map_ != 0 { return ak_edit_fail(&mut app.doc,"Drop MTL on the layer or choose an image for this map",path,0); }
            let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
            let mut store_: AkRenderStore = zero<AkRenderStore>();
            store_.library = ak_mesh_library();
            let mat: USize = ak_render_material_reference(&mut store_,&mut source,path);
            if mat == 0 { return ak_edit_fail(&mut app.doc,"Use a single named MTL with its maps",path,store_.issue.status); }
            let tile: AkLandLayer = ak_soil_material(&store_.library,store_.library.materials[mat],layer);
            if !ak_layer_replace(&mut app.doc,move tile) { return false; }
            app.terrain.layer = layer; app.land.brush = 8;
            ak_land_rebase(&app.doc,&mut app.terrain);
            return true;
        }
        if layer < 12 && ak_browser_recipe(path) {
            let recipe: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),path);
            return ak_paint_recipe_file(app,slice(&recipe,0,len(&recipe)),path,layer,map_);
        }
        if !ak_browser_texture(path) { return ak_edit_fail(&mut app.doc,"Select an image, MTL or TEXGEN recipe for Paint",path,0); }
        let file: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),path);
        return ak_paint_read_image(app,slice(&file,0,len(&file)),path,layer,map_);
    }

    fn ak_paint_browse(app: &mut AkEditor, channel: USize, map_: USize) -> Bool {
        let root: Buffer<U8> = ak_file_full(slice(&app.doc.root,0,len(&app.doc.root)));
        let initial: Buffer<U8> = ak_asset_join(slice(&root,0,len(&root)),utf8_bytes("texture"));
        let choice: AkFileChoice = ak_file_pick(app.native_window,slice(&initial,0,len(&initial)),false,18);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"Texture dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        let path: Slice<U8> = slice(&choice.path,0,len(&choice.path));
        if len(path) == 0 { return false; }
        if ak_browser_recipe(path) { return ak_paint_recipe_file(app,path,path,channel,map_); }
        if !ak_browser_texture(path) { return ak_edit_fail(&mut app.doc,"Choose an image or TEXGEN recipe",path,0); }
        return ak_paint_read_image(app,path,path,channel,map_);
    }

    fn ak_paint_read_image(app: &mut AkEditor, file: Slice<U8>, path: Slice<U8>, layer: USize, map_: USize) -> Bool {
        let bytes: OsRead = os_file_read(file,67108864);
        if bytes.status != 0 { return ak_edit_fail(&mut app.doc,"Cannot read terrain image",path,bytes.status); }
        let data_: Slice<U8> = slice(&bytes.bytes,0,len(&bytes.bytes));
        let mut image: AkImage = zero<AkImage>();
        if ak_composite_path(path) { image = ak_image_composite(data_); }
        else if ak_asset_has_extension(path,utf8_bytes(".png")) { image = ak_image_png(data_); }
        else if ak_asset_has_extension(path,utf8_bytes(".bmp")) { image = ak_image_bmp(data_); }
        else { image = ak_image_tga(data_); }
        if !image.valid { return ak_edit_fail(&mut app.doc,"Invalid terrain image",path,0); }
        if layer == 12 {
            if !ak_land_image(&mut app.doc,&image,4,app.terrain.values[13]) { return false; }
        } else {
            if !ak_paint_layer_image(&mut app.doc,&image,layer,map_) { return false; }
            app.terrain.layer = layer; app.land.brush = 8;
        }
        ak_land_rebase(&app.doc,&mut app.terrain);
        return true;
    }

    fn ak_land_tile_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Unit {
        let span: F32 = app.terrain.values[11];
        let cells: USize = cast<USize>(app.terrain.values[12]);
        let seed: U32 = cast<U32>(app.terrain.values[14]);
        let mut gain: F32 = app.terrain.values[13];
        let mut focus: Bool = false;
        if ak_rect_hit(ak_land_row(vp,4,0,1),x,y) {
            if ak_rect_hit(ak_land_row(vp,4,1,2),x,y) { gain = 0.0; }
            focus = ak_land_create(&mut app.doc,app.view.focus,span,cells,gain,seed);
        } else if ak_land_selected(&app.doc) {
            if ak_rect_hit(ak_land_row(vp,5,0,1),x,y) {
                let key: USize = saturating_sub(app.browser.selected,USize(1));
                ak_land_import(app,key,12); return;
            }
            for j in 0..4 {
                if ak_rect_hit(ak_land_row(vp,6+j/2,j%2,2),x,y) { focus = ak_land_neighbor(&mut app.doc,j+1); }
            }
            if ak_rect_hit(ak_land_row(vp,8,1,2),x,y) {
                if ak_land_expand(&mut app.doc,&app.terrain) {
                    ak_land_preset(&app.doc,&mut app.terrain);
                    app.notice = ak_text_copy(utf8_bytes("Filled missing neighbors from the graph"));
                }
                return;
            }
            if ak_rect_hit(ak_land_row(vp,8,0,2),x,y) {
                let mut t: AkTerrain = ak_terrain_generate(cells,span,gain,seed);
                let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                t.palette = ak_palette_copy(&app.doc.live.scene.world.entities[slot].terrain);
                if app.doc.live.scene.world.entities[slot].terrain.cells == cells && app.doc.live.scene.world.entities[slot].terrain.span == span {
                    focus = ak_land_publish(&mut app.doc,move t);
                } else {
                    let mut next: AkEditState = ak_edit_branch(&app.doc.live);
                    next.scene.world.entities[slot].terrain = move t;
                    ak_land_refit(&app.doc,&mut next,slot);
                    focus = ak_edit_apply(&mut app.doc,move next,true,false);
                }
            } else if ak_rect_hit(ak_land_row(vp,9,0,1),x,y) {
                let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
                for i in 0..len(&t.heights) { t.heights[i] = app.terrain.values[4]; }
                ak_land_publish(&mut app.doc,move t);
            }
        }
        if focus {
            app.view.ortho = false; app.reveal = true; app.files = false;
            app.terrain.page = 0; app.land.brush = 1;
            ak_view_frame(&mut app.view,&app.doc,true);
            ak_land_preset(&app.doc,&mut app.terrain);
        }
    }

    // Resolve the Project asset before committing. Creating the source and
    // assigning the scatter reference must be one undoable operation.
    fn ak_land_scatter_asset(doc: &mut AkDocument, path: Slice<U8>) -> Bool {
        if !ak_land_selected(&*doc) { return false; }
        let root: USize = cast<USize>(doc.live.selected.index)-1;
        if ak_mesh_kind(path) == 0 && !ak_asset_has_extension(path,utf8_bytes(".obj")) && !ak_gl_path(path) {
            return ak_edit_fail(doc,"Select a static mesh in Project",path,0);
        }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
        let mut store_: AkRenderStore = zero<AkRenderStore>();
        store_.library = ak_mesh_library();
        let mesh: USize = ak_render_mesh_reference(&mut store_,&mut source,path);
        if mesh == 0 || mesh >= len(&store_.library.meshes) {
            return ak_edit_fail(doc,"Cannot load scatter mesh",path,store_.issue.status);
        }
        if mesh == 8 || mesh == 9 || len(&store_.library.meshes[mesh].rig.weights) != 0 {
            return ak_edit_fail(doc,"Scatter requires a static mesh",path,0);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut id: AkEntityId = zero<AkEntityId>();
        for row in 0..len(&next.scene.world.order) {
            let i: USize = cast<USize>(next.scene.world.order[row])-1;
            let obj: &AkEntity = &next.scene.world.entities[i];
            if obj.terrain.cells == 0 && (obj.components & U32(17)) == 17 && ak_edit_equal(&obj.mesh.mesh,path) {
                id = ak_ecs_id_at(&next.scene.world,row); break;
            }
        }
        if id.index == 0 {
            let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Scatter"),doc.next+1);
            id = ak_ecs_create(&mut next.scene.world,move name);
            if id.index == 0 { return false; }
            let terrain: &AkEntity = &doc.live.scene.world.entities[root];
            let tr: AkEulerTransform = terrain.transform.value;
            let center: AkTerrainPoint = ak_terrain_sample(&terrain.terrain,0.0,0.0);
            let rise: F32 = center.p.y*tr.scale.y-store_.library.meshes[mesh].bounds.minimum.y;
            let pos: AkWorldPosition = ak_world_add_offset(ak_ecs_position(terrain),ak_geo_rotate(ak_transform_quat_from_euler(tr.rotation),
                AkVec3(0.0,rise,0.0)),1024.0);
            let obj: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(id.index)-1];
            ak_ecs_set_transform(obj,AkEulerTransform(zero<AkVec3>(),tr.rotation,AkVec3(1.0,1.0,1.0)));
            ak_edit_position(obj,pos);
            ak_ecs_set_mesh(obj,AkEntityMesh(ak_text_copy(path),ak_text_copy(utf8_bytes("builtin:default"))));
        }
        next.scene.world.entities[root].terrain.scatter = id.index;
        next.scene.world.entities[root].terrain.scatter_generation = id.generation;
        next.selected = doc.live.selected;
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        if app.play.active || vp.w < 360 || vp.h < 365 { return false; }
        if button == 1 && ak_rect_hit(ak_land_button(vp,0),x,y) {
            app.sky_panel = false; app.graph.open = false; app.material_panel = false;
            app.land.open = !app.land.open; app.land.brush = 0; app.terrain.wire = 0;
            ak_land_preset(&app.doc,&mut app.terrain);
            return true;
        }
        if !app.land.open { return false; }
        ak_land_preset(&app.doc,&mut app.terrain);
        let selected: Bool = ak_land_selected(&app.doc);
        if button == 1 {
            for i in 0..7 {
                if !ak_rect_hit(ak_land_tab(vp,i),x,y) { continue; }
                if !selected && i != 3 { return true; }
                let forest: Bool = app.terrain.page == 5 || i == 5;
                app.terrain.page = i; app.terrain.wire = 0; app.land.brush = 0;
                app.terrain.forest.pick = false;
                if forest { ak_land_preview(&mut app.terrain); }
                if i == 0 { app.land.brush = 1; }
                if i == 1 { app.land.brush = 8; ak_paint_show(&mut app.terrain,vp); }
                app.terrain.paint_confirm = 0;
                if i == 2 { app.land.brush = 7; }
                if i == 4 { ak_land_fit(&mut app.terrain,vp); }
                return true;
            }
        }
        let mut page: USize = app.terrain.page;
        if !selected { page = 3; }
        if page == 6 {
            if button != 1 || !ak_rect_hit(AkRect(vp.x+8,vp.y+70,243,290),x,y) { return false; }
            ak_land_size_press(app,vp,x,y); return true;
        }
        if page == 5 {
            if button == 1 && ak_forest_press(app,vp,x,y,0) { return true; }
            if app.terrain.forest.pick {
                app.terrain.forest.pick = false;
                if button == 1 {
                    let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
                    if !hit.hit || !ak_forest_clearing(&mut app.terrain,hit.p.x,hit.p.z) {
                        app.notice = ak_text_copy(utf8_bytes("Pick terrain inside the editable area with two free graph nodes"));
                    }
                }
                return true;
            }
            return false;
        }
        if page == 4 { app.terrain.focused = true; }
        if page == 4 && button == 1 && vp.w >= 530 {
            if vp.w >= 970 && ak_rect_hit(ak_land_clip(vp,6),x,y) {
                ak_land_valley(&mut app.terrain);
                ak_land_fit(&mut app.terrain,vp);
                app.notice = ak_text_copy(utf8_bytes("River valley preview. Apply creates the terrain, grass and forest"));
                return true;
            }
            if vp.w >= 1056 && ak_rect_hit(ak_land_clip(vp,7),x,y) {
                if ak_land_biome(&mut app.terrain) {
                    ak_land_fit(&mut app.terrain,vp);
                    app.notice = ak_text_copy(utf8_bytes("Blended the copied biome with the selected mask. Apply to write terrain"));
                } else {
                    app.notice = ak_text_copy(utf8_bytes("Copy a second graph with Height and select a mask. Maximum 192 nodes"));
                }
                return true;
            }
            for i in 2..6 {
                if !ak_rect_hit(ak_land_clip(vp,i),x,y) { continue; }
                if i >= 4 {
                    if vp.w >= 880 { ak_land_history(&mut app.terrain,i == 5); }
                    return true;
                }
                if app.native_window == 0 || vp.w < 706 { return true; }
                let path: Buffer<U8> = ak_editor_pick_file(app,i == 3,true);
                if len(&path) == 0 { return true; }
                if !ak_land_graph_file(&mut app.terrain,slice(&path,0,len(&path)),i == 3) {
                    ak_edit_fail(&mut app.doc,"Terrain graph file failed",slice(&path,0,len(&path)),0);
                } else if i == 2 {
                    ak_land_fit(&mut app.terrain,vp);
                    if ak_asset_has_extension(slice(&path,0,len(&path)),utf8_bytes(".asset")) {
                        app.notice = ak_text_copy(utf8_bytes("MapMagic approximation. Skipped nodes/layers/overrides "));
                        ak_text_unsigned(&mut app.notice,cast<U64>(app.terrain.omitted));
                        let mut layers: Bool = false; let mut spot: Bool = false;
                        for k in 0..len(&app.terrain.nodes) {
                            if app.terrain.nodes[k].kind == 13 { layers = true; }
                            if ak_land_spot(&app.terrain.nodes,app.terrain.nodes[k]) { spot = true; }
                        }
                        if app.terrain.preview.height == 0 && !layers { ak_text_append(&mut app.notice,utf8_bytes(". Populate plants or reconnect missing outputs")); }
                        else if spot { ak_text_append(&mut app.notice,utf8_bytes(". Sculpt or Paint > Stamp graph to place the brush")); }
                        else { ak_text_append(&mut app.notice,utf8_bytes(". Review before Apply")); }
                    } else { app.notice = ak_text_copy(utf8_bytes("Graph loaded. Apply to write the terrain")); }
                } else { app.notice = ak_text_copy(utf8_bytes("Terrain graph saved")); }
                return true;
            }
            if ak_rect_hit(ak_land_clip(vp,0),x,y) {
                if len(&app.terrain.nodes) != 0 { ak_land_copy_graph(&mut app.terrain); }
                return true;
            }
            if ak_rect_hit(ak_land_clip(vp,1),x,y) {
                if ak_land_swap_graph(&mut app.terrain) { ak_land_fit(&mut app.terrain,vp); }
                return true;
            }
        }
        if page == 4 && y >= vp.y+70 { ak_land_nodes_press(app,vp,x,y,button); return true; }
        if button != 1 { return false; }
        if page == 2 && ak_land_palette_inside(&app.terrain,vp,x,y) { ak_land_palette_press(app,vp,x,y); return true; }
        if page == 3 && selected && ak_rect_hit(AkRect(vp.x+258,vp.y+216,181,26),x,y) {
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            if app.doc.live.scene.world.entities[slot].terrain.streaming {
                let camera: AkRasterCamera = ak_shot_camera(&app.doc.live.scene.world,cast<USize>(vp.w),cast<USize>(vp.h),
                    true,app.doc.library.canvas_time);
                let distance: F32 = ak_math_clamp(app.doc.live.scene.world.entities[slot].terrain.span*0.25,1.0,24.0);
                if !ak_view_match(&mut app.view,camera,distance,cast<F32>(vp.w)/cast<F32>(vp.h)) {
                    return ak_edit_fail(&mut app.doc,"Select a perspective Game camera",utf8_bytes(""),0);
                }
                app.notice = ak_text_copy(utf8_bytes("Game camera matched. Orbit or pan to explore the terrain."));
                return true;
            }
        }
        if page == 3 && selected && ak_rect_hit(AkRect(vp.x+258,vp.y+160,181,26),x,y) {
            if app.browser.selected == 0 { return ak_edit_fail(&mut app.doc,"Select a static mesh in Project",utf8_bytes(""),0); }
            let key: USize = app.browser.selected-1;
            if key >= 7 && (key-7 >= len(&app.manifest.records) || app.manifest.records[key-7].risk || app.manifest.records[key-7].duplicate) {
                return ak_edit_fail(&mut app.doc,"Invalid scatter asset",utf8_bytes(""),0);
            }
            let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
            ak_land_scatter_asset(&mut app.doc,slice(&name,0,len(&name)));
            return true;
        }
        if page == 3 && selected && ak_rect_hit(AkRect(vp.x+258,vp.y+76,181,54),x,y) {
            let root: USize = cast<USize>(app.doc.live.selected.index)-1;
            let mut tile: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[root].terrain);
            if y < vp.y+104 {
                if tile.cells > 256 && !tile.streaming {
                    return ak_edit_fail(&mut app.doc,"Native tiles are finite. Infinite graph pages use at most 256 cells",utf8_bytes(""),0);
                }
                tile.streaming = !tile.streaming;
                if tile.streaming {
                    if app.terrain.preview.height == 0 { return ak_edit_fail(&mut app.doc,"Connect a Height output first",utf8_bytes(""),0); }
                    resize(&mut tile.nodes,len(&app.terrain.nodes)); tile.seed = cast<U32>(app.terrain.values[14]);
                    for i in 0..len(&tile.nodes) { tile.nodes[i] = app.terrain.nodes[i]; }
                }
                for i in 0..len(&tile.nodes) {
                    if tile.nodes[i].kind == 81 {
                        tile.nodes[i].amount = 0.0; if tile.streaming { tile.nodes[i].amount = 1.0; }
                    }
                }
            } else {
                let start: USize = cast<USize>(tile.scatter); tile.scatter = 0; tile.scatter_generation = 0;
                for i in start..len(&app.doc.library.bindings) {
                    if i >= len(&app.doc.live.scene.world.entities) { break; }
                    let b: AkMeshBinding = app.doc.library.bindings[i];
                    if b.mesh == 0 || b.mesh >= len(&app.doc.library.meshes) || b.mesh == 8 || b.mesh == 9 || app.doc.live.scene.world.slots[i].row == 0 ||
                        app.doc.live.scene.world.entities[i].terrain.cells != 0 || len(&app.doc.library.meshes[b.mesh].rig.weights) != 0 { continue; }
                    tile.scatter = cast<U32>(i+1); tile.scatter_generation = app.doc.live.scene.world.slots[i].generation; break;
                }
                if start == 0 && tile.scatter == 0 {
                    app.notice = ak_text_copy(utf8_bytes("No static object in this scene. Drop a Project mesh on Add mesh + scatter."));
                    return true;
                }
            }
            ak_land_publish(&mut app.doc,move tile); return true;
        }
        if page == 1 && selected && ak_paint_press(app,vp,x,y) { return true; }
        let eroding: Bool = page == 0 && app.land.brush == 11;
        if eroding && ak_rect_hit(ak_land_gully_panel(vp),x,y) {
            let r: AkRect = ak_land_sculpt_row(vp,10,0,1,true);
            let track: AkRect = ak_land_gully_track(vp);
            app.terrain.hover = zero<AkTerrainPoint>();
            if ak_rect_hit(AkRect(r.x+201,r.y,30,r.h),x,y) { app.terrain.gully_size = 1.0; }
            else if ak_rect_hit(AkRect(track.x-4,track.y,track.w+9,track.h),x,y) {
                app.terrain.gully_start = app.terrain.gully_size;
                app.terrain.drag = 6; app.terrain.button = 1;
                ak_land_gully_slide(&mut app.terrain,vp,x,false);
            }
            return true;
        }
        if page != 1 && ak_rect_hit(AkRect(vp.x+8,vp.y+70,243,290),x,y) {
            for row in 0..10 {
                if page == 0 && app.land.brush == 11 && row >= 5 && row <= 7 {
                    if ak_rect_hit(ak_land_sculpt_row(vp,row,0,1,true),x,y) { ak_land_dimension_focus(app,row); return true; }
                    continue;
                }
                let idx: USize = ak_land_control(page,row);
                if idx < 17 && ak_rect_hit(ak_land_row(vp,row,0,1),x,y) { ak_land_focus(app,idx); return true; }
            }
            ak_editor_reset_message(app);
            if page == 3 { ak_land_tile_click(app,vp,x,y); return true; }
            if page == 2 {
                for j in 0..2 {
                    if ak_rect_hit(ak_land_row(vp,0,j,2),x,y) { app.terrain.trees = j == 1; app.land.brush = 7; }
                }
                if ak_rect_hit(ak_land_row(vp,1,0,2),x,y) {
                    if app.land.brush == 7 { app.land.brush = 0; } else { app.land.brush = 7; }
                } else if ak_rect_hit(ak_land_row(vp,1,1,2),x,y) {
                    if ak_land_palette_scatter(&mut app.doc,&app.terrain) { app.terrain.revision = app.doc.live.revision; }
                }
                return true;
            }
            if ak_rect_hit(ak_land_sculpt_row(vp,8,0,2,eroding),x,y) {
                if app.land.brush == 10 { app.land.brush = 0; }
                else {
                    app.land.brush = 10;
                    app.notice = ak_text_copy(utf8_bytes("Click to stamp graph height and layers. Adjust radius, strength and hardness. Esc to exit."));
                }
                app.terrain.hover = zero<AkTerrainPoint>(); return true;
            }
            if page == 0 {
                if ak_rect_hit(ak_land_sculpt_row(vp,8,1,2,eroding),x,y) {
                    if app.land.brush == 10 { return true; }
                    if app.land.brush == 11 { app.land.brush = 0; }
                    else if app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain.streaming {
                        app.notice = ak_text_copy(utf8_bytes("Turn off Infinite in Tiles before eroding the source terrain"));
                    } else {
                        app.land.brush = 11;
                        app.notice = ak_text_copy(utf8_bytes("Drag to erode on release. Shift for dry rockfall. Use a radius of several cells"));
                    }
                    app.terrain.hover = zero<AkTerrainPoint>(); return true;
                }
                if eroding && ak_rect_hit(ak_land_sculpt_row(vp,9,0,1,true),x,y) {
                    for i in 0..2 { if ak_rect_hit(ak_land_sculpt_row(vp,9,i,2,true),x,y) { app.terrain.square = i == 1; } }
                    return true;
                }
                if !eroding && ak_rect_hit(ak_land_row(vp,9,0,1),x,y) {
                    if app.land.brush == 9 { app.land.brush = 0; } else { app.land.brush = 9; }
                    app.terrain.hover = zero<AkTerrainPoint>(); return true;
                }
                if eroding && y >= vp.y+216 { return true; }
                for i in 0..6 {
                    if ak_rect_hit(ak_land_row(vp,i/3,i%3,3),x,y) {
                        if app.land.brush == cast<U32>(i+1) { app.land.brush = 0; } else { app.land.brush = cast<U32>(i+1); }
                    }
                }
            }
            if ak_rect_hit(ak_land_row(vp,7,0,2),x,y) { app.terrain.square = false; }
            if ak_rect_hit(ak_land_row(vp,7,1,2),x,y) { app.terrain.square = true; }
            return true;
        }
        if page >= 3 || !selected || app.land.brush == 0 || !ak_land_inside(&app.terrain,vp,x,y) { return false; }
        let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
        if !hit.hit { return true; }
        let shift: Bool = (ak_input_modifiers(&app.input) & 2) != 0;
        if page == 1 {
            app.terrain.paint_confirm = 0;
            if app.land.brush == 8 {
                let t: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain;
                if app.terrain.layer != 0 && !shift && ak_layer_slot(t,app.terrain.layer) == len(&t.layers) {
                    app.terrain.paint_tab = 1;
                    app.notice = ak_text_copy(utf8_bytes("Assign an image or material to this layer before painting.")); return true;
                }
                if shift && (app.terrain.layer == 0 || !ak_paint_assigned(t,app.terrain.layer)) { return true; }
            }
        }
        if app.land.brush == 11 && app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain.streaming {
            app.notice = ak_text_copy(utf8_bytes("Turn off Infinite in Tiles before eroding the source terrain")); return true;
        }
        if app.land.brush == 10 {
            ak_editor_reset_message(app);
            let radius: F32 = app.terrain.values[0]; let strength: F32 = ak_math_saturate(app.terrain.values[1]);
            if ak_land_commit_stamp(&mut app.doc,&mut app.terrain,hit.p.x,hit.p.z,radius,strength) {
                app.notice = ak_text_copy(utf8_bytes("Graph stamped. Click again or press Esc. Ctrl+Z undoes one stamp."));
            }
            return true;
        }
        if app.land.brush == 9 {
            if ak_land_player(&mut app.doc,hit.p.x,hit.p.z) {
                app.land.brush = 0; app.terrain.revision = app.doc.live.revision;
                app.notice = ak_text_copy(utf8_bytes("Player start set. Play to test movement and jump."));
            }
            return true;
        }
        if app.land.brush == 6 || (app.land.brush == 3 && shift) {
            app.terrain.values[4] = hit.p.y; app.land.brush = 3; return true;
        }
        ak_editor_reset_message(app);
        ak_land_abort(&mut app.terrain);
        app.terrain.button = 1; app.terrain.drag = 1; app.terrain.erase = shift;
        if page < 2 {
            let src: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain;
            if page == 0 && src.cells > 256 { ak_land_sculpt_heights(&mut app.terrain.stroke,src); }
            else { app.terrain.stroke = ak_terrain_copy(src); }
        }
        ak_land_trace(&mut app.terrain,&app.doc.live.scene.world,app.land.brush,hit);
        return true;
    }
}
