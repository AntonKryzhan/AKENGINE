module ak.editor.land_canvas
import ak.editor.forest_panel

native {
    fn ak_land_button(vp: AkRect, i: USize) -> AkRect { return AkRect(vp.x+8,vp.y+7+cast<I32>(i)*29,113,26); }
    fn ak_land_tab(vp: AkRect, i: USize) -> AkRect { return AkRect(vp.x+8+cast<I32>(i)*56,vp.y+39,54,27); }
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

    fn ak_land_inside(vp: AkRect, x: I32, y: I32) -> Bool {
        return ak_rect_hit(vp,x,y) && y >= vp.y+70 && !(x < vp.x+253 && y < vp.y+360);
    }
    fn ak_land_control(page: USize, row: USize) -> USize {
        if page == 3 && row < 4 { return row+11; }
        if row < 2 { return 17; }
        if page == 0 && row < 7 { return row-2; }
        if page == 1 && row < 6 { return row-2; }
        if page == 2 && row < 10 {
            let keys: Array<USize,8> = array<Array<USize,8>>(0,1,5,6,7,8,9,10);
            return keys[row-2];
        }
        return 17;
    }

    fn ak_land_hit(app: &AkEditor, vp: AkRect, x: I32, y: I32) -> AkTerrainPoint {
        if !ak_land_selected(&app.doc) || !ak_land_inside(vp,x,y) { return zero<AkTerrainPoint>(); }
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
        if s.page == 2 { return; }
        let side: USize = e.terrain.cells+1;
        let prior: USize = ak_layer_slot(&e.terrain,s.layer);
        let marked: USize = ak_layer_slot(&s.stroke,s.layer);
        for i in 0..len(&s.stroke.heights) {
            if s.page == 0 && e.terrain.heights[i] == s.stroke.heights[i] { continue; }
            if s.page == 1 {
                let mut before: U32 = 0;
                if len(&e.terrain.paint) != 0 { before = e.terrain.paint[i]; }
                if s.layer < 4 && (len(&s.stroke.paint) == 0 || s.stroke.paint[i] == before) { continue; }
                if s.layer >= 4 && !s.erase {
                    if marked == len(&s.stroke.layers) || i >= len(&s.stroke.layers[marked].mask) { continue; }
                    let mut old: U8 = 0;
                    if prior < len(&e.terrain.layers) && i < len(&e.terrain.layers[prior].mask) { old = e.terrain.layers[prior].mask[i]; }
                    if old == s.stroke.layers[marked].mask[i] { continue; }
                }
            }
            let v: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side,i/side));
            if !v.visible { continue; }
            if s.page == 1 {
                let colors: Array<U32,4> = array<Array<U32,4>>(0xff89b653,0xffa4978a,0xffdeb276,0xffe6f4ff);
                let mut tint: U32 = colors[s.layer%4]; if s.erase { tint = colors[0]; }
                ak_rect(&mut c.frame,AkRect(cast<I32>(floor(v.x))-2,cast<I32>(floor(v.y))-2,5,5),tint);
            } else {
                if i%side != 0 {
                    let u: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side-1,i/side));
                    if u.visible { ak_line(&mut c.frame,u.x,u.y,v.x,v.y,color); }
                }
                if i >= side {
                    let u: AkViewPoint = ak_land_project(e,camera,app.view.ortho,vp,ak_terrain_at(&s.stroke,i%side,i/side-1));
                    if u.visible { ak_line(&mut c.frame,u.x,u.y,v.x,v.y,color); }
                }
            }
        }
    }

    fn ak_land_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.play.active || vp.w < 360 || vp.h < 365 { return; }
        ak_ui_button(c,ak_land_button(vp,0),"Landscape",app.land.open,true);
        if !app.land.open { return; }
        let selected: Bool = ak_land_selected(&app.doc);
        let s: &AkLandStudio = &app.terrain;
        let mut page: USize = s.page;
        if !selected { page = 3; } else { ak_land_cursor(c,app,vp); }
        let tabs: Array<Utf8,6> = array<Array<Utf8,6>>("Sculpt","Paint","Plants","Tiles","Graph","Forests");
        for i in 0..6 { ak_ui_button(c,ak_land_tab(vp,i),tabs[i],page == i,i == 3 || selected); }
        if page == 2 && vp.w < 505 && ak_land_palette_open(s,vp) { ak_land_palette_draw(c,app,vp); return; }
        if page == 5 { ak_forest_panel(c,app,vp); return; }
        if page == 4 { ak_land_nodes_draw(c,app,vp); return; }
        ak_rect(&mut c.frame,AkRect(vp.x+8,vp.y+71,242,288),0xff1a212b);
        for row in 0..10 {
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
            } else {
                let layers: Array<Utf8,4> = array<Array<Utf8,4>>("Base","Rock","Sand","Snow");
                let tints: Array<U32,4> = array<Array<U32,4>>(0xff89b653,0xffa4978a,0xffdeb276,0xffe6f4ff);
                for i in 0..4 {
                    let box_: AkRect = ak_land_row(vp,i/2,i%2,2);
                    ak_ui_button(c,box_,layers[i],s.layer == i && app.land.brush == 8,true);
                    ak_rect(&mut c.frame,AkRect(box_.x+box_.w-23,box_.y+5,16,15),tints[i]);
                }
                ak_ui_button(c,ak_land_row(vp,6,0,2),"Use asset",false,true);
                ak_ui_button(c,ak_land_row(vp,6,1,2),"Reset image",false,true);
                ak_ui_button(c,ak_land_row(vp,9,0,1),"Clear painted weights",false,true);
                let t: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain;
                ak_soil_controls(c,app,vp,t);
                for j in 0..len(&t.layers) {
                    let layer: USize = t.layers[j].channel;
                    if layer >= 4 { continue; }
                    let box_: AkRect = ak_land_row(vp,layer/2,layer%2,2);
                    for y in 0..16 {
                        for x in 0..16 {
                            let rgb: U32 = t.layers[j].pixels[y*1024+x*8];
                            ak_pixel(&mut c.frame,box_.x+box_.w-23+cast<I32>(x),box_.y+5+cast<I32>(y),
                                U32(0xff000000) | ((rgb & 255) << 16) | (rgb & 65280) | (rgb >> 16));
                        }
                    }
                }
            }
            ak_ui_button(c,ak_land_row(vp,7,0,2),"Round",!s.square,true);
            ak_ui_button(c,ak_land_row(vp,7,1,2),"Square",s.square,true);
            let mut action: Utf8 = "Stamp graph";
            if app.land.brush == 10 { action = "Esc to exit"; }
            ak_ui_button(c,ak_land_row(vp,8,0,2),action,app.land.brush == 10,true);
            if app.land.brush == 10 { ak_label(c,ak_land_row(vp,8,1,2),"Click to stamp",0xff6bf2ce); }
            else if page == 0 { ak_label(c,ak_land_row(vp,8,1,2),"Shift  Reverse",0xffa9bacd); }
            else { ak_label(c,ak_land_row(vp,8,1,2),"Shift  Erase",0xffa9bacd); }
            if page == 0 {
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
        if s.page == 2 { s.changed = true; return; }
        let mut kind: U32 = 1;
        let mut value: F32 = s.values[1];
        let mut opacity: F32 = 1.0;
        let mut layer: USize = s.layer;
        if (tool == 2) != s.erase { value = -value; }
        if tool == 3 { kind = 2; value = s.values[4]; opacity = ak_math_saturate(s.values[1]); }
        if tool == 4 { kind = 3; value = s.values[1]; }
        if tool == 5 { kind = 5; }
        if tool == 8 { kind = 4; opacity = ak_math_saturate(s.values[1]); if s.erase { layer = 0; } }
        if kind == 4 { ak_soil_ensure(&mut s.stroke,layer); }
        if ak_terrain_stamp(&mut s.stroke,kind,p.x,p.z,radius,value,s.values[2],opacity,layer,s.square) { s.changed = true; }
        let reach: F32 = s.stroke.span*0.5+radius;
        for i in 0..len(&s.adjacent) {
            let part: &mut AkLandNeighbor = &mut s.adjacent[i];
            let u: F32 = p.x-part.offset.x;
            let v: F32 = p.z-part.offset.z;
            if abs(u) > reach || abs(v) > reach || part.slot >= len(&world.entities) { continue; }
            if part.stroke.cells == 0 { part.stroke = ak_terrain_copy(&world.entities[part.slot].terrain); }
            if ak_terrain_stamp(&mut part.stroke,kind,u,v,radius,value,s.values[2],opacity,layer,s.square) { s.changed = true; }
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
        let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
        ak_land_trace(&mut app.terrain,&app.doc.live.scene.world,app.land.brush,hit);
        if !finish { return; }
        if app.terrain.changed {
            if app.terrain.page == 2 { ak_land_vegetation(&mut app.doc,&app.terrain); }
            else { ak_land_finish_stroke(&mut app.doc,&app.terrain); }
            ak_land_rebase(&app.doc,&mut app.terrain);
        }
        ak_land_abort(&mut app.terrain); app.terrain.hover = hit;
    }


    fn ak_soil_x(vp: AkRect) -> I32 {
        if vp.w < 475 { return vp.x+253; }
        return vp.x+vp.w-222;
    }

    fn ak_layer_rect(vp: AkRect, i: USize) -> AkRect {
        return AkRect(ak_soil_x(vp)+5+cast<I32>(i%2)*104,vp.y+79+cast<I32>(i/2)*29,101,26);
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
        if !ak_land_selected(&*doc) || item.channel >= 12 || len(&item.pixels) != 16384 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let at: USize = ak_layer_slot(&t,item.channel);
        let mut layer: AkLandLayer = move item;
        if at == len(&t.layers) {
            if layer.channel >= 4 { resize(&mut layer.mask,len(&t.heights)); }
            push(&mut t.layers,move layer);
        } else {
            layer.repeats = t.layers[at].repeats;
            resize(&mut layer.mask,len(&t.layers[at].mask));
            for i in 0..len(&layer.mask) { layer.mask[i] = t.layers[at].mask[i]; }
            t.layers[at] = move layer;
        }
        return ak_land_publish(doc,move t);
    }

    fn ak_soil_controls(c: &mut AkCanvas, app: &AkEditor, vp: AkRect, t: &AkTerrain) -> Unit {
        ak_rect(&mut c.frame,AkRect(ak_soil_x(vp),vp.y+71,217,264),0xff121c28);
        for i in 0..8 {
            let box_: AkRect = ak_layer_rect(vp,i);
            let slot: USize = ak_layer_slot(t,i+4);
            let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("Layer "));
            if slot == len(&t.layers) { name = ak_text_copy(utf8_bytes("+ Layer ")); }
            ak_text_unsigned(&mut name,cast<U64>(i+5));
            let mut bg: U32 = 0xff253442;
            if app.terrain.layer == i+4 { bg = 0xff225a80; }
            ak_rect(&mut c.frame,box_,bg);
            ak_ui_text(c,box_,slice(&name,0,len(&name)),14,0xffd0e4f6);
            if slot < len(&t.layers) {
                for j in 0..144 {
                    let rgb: U32 = t.layers[slot].pixels[(j/12)*1280+(j%12)*10];
                    ak_pixel(&mut c.frame,box_.x+83+cast<I32>(j%12),box_.y+7+cast<I32>(j/12),
                        U32(0xff000000) | ((rgb&255)<<16) | (rgb&65280) | (rgb>>16));
                }
            }
        }
        let k: USize = ak_layer_slot(t,app.terrain.layer);
        ak_ui_button(c,ak_layer_rect(vp,8),"Scale -",false,k<len(&t.layers) || app.terrain.layer >= 4);
        ak_ui_button(c,ak_layer_rect(vp,9),"Scale +",false,k<len(&t.layers) || app.terrain.layer >= 4);
        let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("Repeats / tile   "));
        if k < len(&t.layers) { ak_text_unsigned(&mut info,cast<U64>(t.layers[k].repeats)); }
        else if app.terrain.layer >= 4 { ak_text_unsigned(&mut info,4); }
        ak_ui_text(c,AkRect(ak_soil_x(vp)+10,vp.y+225,197,23),slice(&info,0,len(&info)),15,0xffb8d7e9);
        ak_ui_button(c,ak_layer_rect(vp,12),"Base PBR",false,true);
        ak_ui_button(c,ak_layer_rect(vp,13),"Layer PBR",false,true);
        ak_label(c,AkRect(ak_soil_x(vp)+6,vp.y+283,204,21),"Drop MTL or image on slot",0xff9ec5dc);
        ak_label(c,AkRect(ak_soil_x(vp)+6,vp.y+306,204,21),"PBR takes Inspector material",0xff9ec5dc);
    }

    // The displayed terrain binding may already be a composite. Re-resolve the
    // Inspector inputs so replacing one layer never captures all the other layers.
    fn ak_soil_from_inspector(doc: &mut AkDocument, slot: USize, channel: USize) -> Bool {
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

    fn ak_soil_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        if !ak_rect_hit(AkRect(ak_soil_x(vp),vp.y+71,217,264),x,y) { return false; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        for i in 0..14 {
            if !ak_rect_hit(ak_layer_rect(vp,i),x,y) { continue; }
            if i < 8 {
                app.terrain.layer = i+4; app.land.brush = 8;
                // Defer material allocation and mesh baking until an actual edit.
            } else if i < 10 {
                let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
                ak_soil_ensure(&mut t,app.terrain.layer);
                let k: USize = ak_layer_slot(&t,app.terrain.layer);
                if k < len(&t.layers) {
                    if i == 8 && t.layers[k].repeats > 1 { t.layers[k].repeats = t.layers[k].repeats-1; }
                    if i == 9 && t.layers[k].repeats < 64 { t.layers[k].repeats = t.layers[k].repeats+1; }
                    ak_land_publish(&mut app.doc,move t);
                }
            } else if i >= 12 && slot < len(&app.doc.library.bindings) {
                let mut channel: USize = app.terrain.layer;
                if i == 12 { channel = 0; }
                ak_soil_from_inspector(&mut app.doc,slot,channel);
            }
            app.terrain.revision = app.doc.live.revision;
            break;
        }
        return true;
    }

    fn ak_land_import(app: &mut AkEditor, key: USize, layer: USize) -> Bool {
        if key < 7 || key-7 >= len(&app.manifest.records) || app.manifest.records[key-7].risk || app.manifest.records[key-7].duplicate {
            return ak_edit_fail(&mut app.doc,"Select an image in Project",utf8_bytes(""),0);
        }
        let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
        let path: Slice<U8> = slice(&name,0,len(&name));
        if layer < 12 && ak_asset_has_extension(path,utf8_bytes(".mtl")) {
            let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
            let mut store_: AkRenderStore = zero<AkRenderStore>();
            store_.library = ak_mesh_library();
            let mat: USize = ak_render_material_reference(&mut store_,&mut source,path);
            if mat == 0 { return ak_edit_fail(&mut app.doc,"Use a single named MTL with its maps",path,store_.issue.status); }
            let tile: AkLandLayer = ak_soil_material(&store_.library,store_.library.materials[mat],layer);
            if !ak_layer_replace(&mut app.doc,move tile) { return false; }
            app.terrain.layer = layer; app.land.brush = 8; app.terrain.revision = app.doc.live.revision;
            return true;
        }
        if !ak_browser_texture(path) { return ak_edit_fail(&mut app.doc,"Select an image or single MTL",path,0); }
        let file: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),path);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),67108864);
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
            let mut tile: AkLandLayer = AkLandLayer(layer,buffer<U32>(16384),4,buffer<U8>(0),buffer<U32>(0));
            for j in 0..16384 {
                let u: USize = (2*(j%128)+1)*image.width/256;
                let v: USize = (2*(j/128)+1)*image.height/256;
                tile.pixels[j] = image.pixels[u+v*image.width]&16777215;
            }
            if !ak_layer_replace(&mut app.doc,move tile) { return false; }
            app.terrain.layer = layer; app.land.brush = 8;
        }
        app.terrain.revision = app.doc.live.revision;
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
            for i in 0..6 {
                if !ak_rect_hit(ak_land_tab(vp,i),x,y) { continue; }
                if !selected && i != 3 { return true; }
                let forest: Bool = app.terrain.page == 5 || i == 5;
                app.terrain.page = i; app.terrain.wire = 0; app.land.brush = 0;
                app.terrain.forest.pick = false;
                if forest { ak_land_preview(&mut app.terrain); }
                if i == 0 { app.land.brush = 1; }
                if i == 1 { app.land.brush = 8; }
                if i == 2 { app.land.brush = 7; }
                if i == 4 { ak_land_fit(&mut app.terrain,vp); }
                return true;
            }
        }
        let mut page: USize = app.terrain.page;
        if !selected { page = 3; }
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
        if page == 1 && selected && ak_soil_press(app,vp,x,y) { return true; }
        if ak_rect_hit(AkRect(vp.x+8,vp.y+70,243,290),x,y) {
            for row in 0..10 {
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
                    if ak_land_palette_scatter(&mut app.doc,&app.terrain) { ak_land_rebase(&app.doc,&mut app.terrain); }
                }
                return true;
            }
            if ak_rect_hit(ak_land_row(vp,8,0,2),x,y) {
                if app.land.brush == 10 { app.land.brush = 0; }
                else {
                    app.land.brush = 10;
                    app.notice = ak_text_copy(utf8_bytes("Click to stamp graph height and layers. Adjust radius, strength and hardness. Esc to exit."));
                }
                app.terrain.hover = zero<AkTerrainPoint>(); return true;
            }
            if page == 0 {
                if ak_rect_hit(ak_land_row(vp,9,0,1),x,y) {
                    if app.land.brush == 9 { app.land.brush = 0; } else { app.land.brush = 9; }
                    app.terrain.hover = zero<AkTerrainPoint>(); return true;
                }
                for i in 0..6 {
                    if ak_rect_hit(ak_land_row(vp,i/3,i%3,3),x,y) {
                        if app.land.brush == cast<U32>(i+1) { app.land.brush = 0; } else { app.land.brush = cast<U32>(i+1); }
                    }
                }
            } else {
                for i in 0..4 {
                    if ak_rect_hit(ak_land_row(vp,i/2,i%2,2),x,y) { app.terrain.layer = i; app.land.brush = 8; }
                }
                if ak_rect_hit(ak_land_row(vp,6,0,2),x,y) {
                    let key: USize = saturating_sub(app.browser.selected,USize(1));
                    let layer: USize = app.terrain.layer;
                    ak_land_import(app,key,layer); return true;
                }
                if ak_rect_hit(ak_land_row(vp,6,1,2),x,y) { ak_land_reset_layer(&mut app.doc,app.terrain.layer); return true; }
                if ak_rect_hit(ak_land_row(vp,9,0,1),x,y) {
                    let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                    let mut t: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
                    for j in 0..len(&t.layers) {
                        for k in 0..len(&t.layers[j].mask) { t.layers[j].mask[k] = 0; }
                    }
                    resize(&mut t.paint,0); ak_land_publish(&mut app.doc,move t);
                }
            }
            if ak_rect_hit(ak_land_row(vp,7,0,2),x,y) { app.terrain.square = false; }
            if ak_rect_hit(ak_land_row(vp,7,1,2),x,y) { app.terrain.square = true; }
            return true;
        }
        if page >= 3 || !selected || app.land.brush == 0 || !ak_land_inside(vp,x,y) { return false; }
        let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
        if !hit.hit { return true; }
        let shift: Bool = (ak_input_modifiers(&app.input) & 2) != 0;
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
        if page < 2 { app.terrain.stroke = ak_terrain_copy(&app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].terrain); }
        ak_land_trace(&mut app.terrain,&app.doc.live.scene.world,app.land.brush,hit);
        return true;
    }
}
