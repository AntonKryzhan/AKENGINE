module ak.editor.studio
import ak.editor.graphics_panel
import ak.editor.scope_shader

native {
    fn ak_studio_cell(row: AkRect, i: USize) -> AkRect {
        let w: I32 = (row.w-8)/3;
        return AkRect(row.x+(w+4)*cast<I32>(i),row.y,w,26);
    }

    fn ak_studio_bottom(layout: AkWorkspace) -> AkRect {
        let r: AkRect = layout.footer;
        if r.h == 0 { return r; }
        return AkRect(r.x,r.y+r.h-26,r.w,26);
    }

    fn ak_studio_use(app: &mut AkEditor, key: USize, point: AkWorldPosition, field_: USize) -> Bool {
        if key >= len(&app.manifest.records)+7 { return false; }
        if key >= 7 && app.manifest.records[key-7].duplicate {
            return ak_edit_fail(&mut app.doc,"Resolve duplicate asset GUID before use",utf8_bytes(""),0);
        }
        let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
        let path: Slice<U8> = slice(&name,0,len(&name));
        if field_ == 0 && ak_browser_recipe(path) {
            if app.play.active || app.desk.game || !app.land.open || app.terrain.page != 1 || !ak_land_selected(&app.doc) {
                return ak_edit_fail(&mut app.doc,"Select a Landscape Paint layer to use this TEXGEN recipe",path,0);
            }
            ak_land_preset(&app.doc,&mut app.terrain);
            let layer: USize = app.terrain.layer;
            return ak_paint_import(app,key,layer,0);
        }
        if (field_ == 0 || field_ == 400) && ak_asset_has_extension(path,utf8_bytes(".wav")) {
            if app.play.active || !ak_media_attach(&mut app.doc,path) { return false; }
            ak_editor_media_panel(app,1); app.reveal = true;
            return true;
        }
        if field_ == 300 && ak_browser_texture(path) && ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 &&
            app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].widget.kind == 9 {
            return ak_widget_set(&mut app.doc,300,path);
        }
        if field_ == 0 && ak_asset_has_extension(path,utf8_bytes(".akscene")) {
            let file: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),path);
            if app.native_window == 0 && ak_edit_dirty(&app.doc) { return ak_edit_fail(&mut app.doc,"Save changes before opening a scene",path,0); }
            return ak_editor_command(app,38,slice(&file,0,len(&file)),true);
        }
        let mut dest: USize = field_;
        if dest == 0 && ak_browser_texture(path) && app.material_panel && ak_mat_visible(&*app) { dest = 149+app.material_map; }
        if !ak_browser_use(&mut app.doc,path,point,dest) { return false; }
        if dest == 0 { app.inspector = 0; app.reveal = true; }
        app.notice = ak_text_copy(path);
        return true;
    }

    fn ak_studio_begin(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32) -> Unit {
        let rows: AkPanelRows = ak_panel_rows(&*app);
        let row: USize = cast<USize>((y-layout.list.y)/29);
        if row >= ak_panel_capacity(layout.list) || row+app.hierarchy >= len(&rows.entries) { return; }
        let key: USize = rows.entries[row+app.hierarchy];
        let mut drag: AkDrop = zero<AkDrop>();
        drag.revision = app.doc.live.revision;
        drag.origin_x = x; drag.origin_y = y; drag.x = x; drag.y = y;
        ak_editor_reset_message(app);
        if app.files && app.browser.browse {
            if ak_browser_enter(&mut app.browser,&app.manifest,key) {
                resize(&mut app.filter,0); app.hierarchy = 0;
            }
            return;
        }
        if app.files {
            if !ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,key) { return; }
            drag.kind = 1; drag.key = key;
            if key >= 7 {
                drag.guid = app.manifest.records[key-7].guid;
                ak_asset_write_guid(&mut app.notice,drag.guid);
                ak_text_append(&mut app.notice,utf8_bytes("    /    "));
                ak_text_append(&mut app.notice,slice(&app.manifest.records[key-7].source,0,len(&app.manifest.records[key-7].source)));
            }
        } else {
            let id: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,key);
            let at: USize = cast<USize>(id.index);
            let family: AkFamily = app.doc.live.scene.world.entities[at-1].family;
            if ak_tree_children(family) != 0 && x < layout.list.x+24+ak_family_indent(family.depth,layout.list.w) {
                if at >= len(&app.folded) { resize(&mut app.folded,len(&app.doc.live.scene.world.entities)+1); }
                if ak_family_folded(&*app,id.index) { app.folded[at] = zero<AkEntityId>(); }
                else { app.folded[at] = id; }
                return;
            }
            let mods: U32 = ak_input_modifiers(&app.input);
            ak_editor_pick(app,id,mods);
            if mods != 0 || app.play.active { return; }
            drag.kind = 2; drag.id = id;
        }
        app.drop = drag;
    }

    fn ak_studio_reparent(app: &mut AkEditor, layout: AkWorkspace, child: AkEntityId, x: I32, y: I32) -> Bool {
        let mut parent: AkEntityId = zero<AkEntityId>();
        if ak_rect_hit(layout.list,x,y) {
            let rows: AkPanelRows = ak_panel_rows(&*app);
            let row: USize = cast<USize>((y-layout.list.y)/29);
            if row+app.hierarchy < len(&rows.entries) {
                if row >= ak_panel_capacity(layout.list) { return false; }
                parent = ak_ecs_id_at(&app.doc.live.scene.world,rows.entries[row+app.hierarchy]);
                if parent.index == child.index { return false; }
            }
        } else if !ak_rect_hit(ak_studio_cell(layout.tools,1),x,y) { return false; }
        if !ak_family_parent(&mut app.doc,child,parent) { return false; }
        let at: USize = cast<USize>(parent.index);
        if at < len(&app.folded) { app.folded[at] = zero<AkEntityId>(); }
        app.reveal = true;
        return true;
    }

    fn ak_studio_place(app: &mut AkEditor, layout: AkWorkspace, target: &AkViewport, drag: AkDrop) -> Bool {
        let x: I32 = drag.x; let y: I32 = drag.y;
        if drag.key >= len(&app.manifest.records)+7 ||
            (drag.key >= 7 && !ak_asset_same_guid(drag.guid,app.manifest.records[drag.key-7].guid)) { return false; }
        if ak_rect_hit(layout.properties,x,y) {
            let rows: AkPanelRows = ak_panel_rows(&*app);
            let row: USize = cast<USize>((y-layout.properties.y)/29);
            if row >= ak_panel_capacity(layout.properties) || row+app.inspector >= len(&rows.fields) { return false; }
            let field_: USize = rows.fields[row+app.inspector];
            if field_ >= 900 { return false; }
            let focus: AkWorldPosition = app.view.focus;
            return ak_studio_use(app,drag.key,focus,field_);
        }
        let vp: AkRect = layout.viewport;
        if !ak_rect_hit(vp,x,y) { return false; }
        let asset: Buffer<U8> = ak_browser_path(&app.manifest,drag.key);
        if app.media.panel == 0 && !app.desk.game && app.land.open && !app.ui.open && ak_land_selected(&app.doc) {
            if app.terrain.page == 1 && vp.w >= 360 && vp.h >= 365 && ak_rect_hit(ak_paint_panel(&app.terrain,vp),x,y) {
                return ak_paint_drop(app,vp,x,y,drag.key);
            }
            let plants: Bool = ak_land_palette_target(&app.terrain,vp,x,y);
            let forest: Bool = app.terrain.page == 5 && ak_rect_hit(AkRect(vp.x+8,vp.y+71,341,288),x,y);
            if (plants || forest) && drag.key >= 7 && app.manifest.records[drag.key-7].risk {
                return ak_edit_fail(&mut app.doc,"Check this mesh in Project",slice(&asset,0,len(&asset)),0);
            }
            if plants { return ak_land_palette_drop(app,vp,x,y,slice(&asset,0,len(&asset))); }
            if forest { return ak_forest_drop_at(app,vp,x,y,slice(&asset,0,len(&asset))); }
        }
        if ak_asset_has_extension(slice(&asset,0,len(&asset)),utf8_bytes(".wav")) {
            let point: AkWorldPosition = app.view.focus;
            return ak_studio_use(app,drag.key,point,0);
        }
        if app.media.panel != 0 || app.desk.game { return false; }
        if app.land.open && !app.ui.open && ak_land_selected(&app.doc) && app.terrain.page == 3 &&
            ak_rect_hit(AkRect(vp.x+258,vp.y+104,181,107),x,y) {
            return ak_land_scatter_asset(&mut app.doc,slice(&asset,0,len(&asset)));
        }
        if app.land.open && !app.ui.open && ak_land_selected(&app.doc) &&
            (ak_browser_texture(slice(&asset,0,len(&asset))) || ak_asset_has_extension(slice(&asset,0,len(&asset)),utf8_bytes(".mtl"))) {
            if app.terrain.page == 3 && ak_rect_hit(ak_land_row(vp,5,0,1),x,y) { return ak_land_import(app,drag.key,12); }
        }
        if app.ui.open {
            let name: Buffer<U8> = ak_browser_path(&app.manifest,drag.key);
            let path: Slice<U8> = slice(&name,0,len(&name));
            if ak_asset_has_extension(path,utf8_bytes(".akprefab")) {
                let point: AkWorldPosition = app.view.focus;
                return ak_studio_use(app,drag.key,point,0);
            }
            if !ak_browser_texture(path) { return false; }
            let screen: AkRect = ak_designer_screen(vp,app.ui.preview);
            if !ak_rect_hit(screen,x,y) { return false; }
            let hit: USize = ak_designer_pick(app,screen,x,y);
            let old: AkEntityId = app.doc.live.selected;
            let mut ok: Bool = false;
            if hit != 0 { app.doc.live.selected = AkEntityId(cast<U32>(hit),app.doc.live.scene.world.slots[hit-1].generation); }
            if hit != 0 && app.doc.live.scene.world.entities[hit-1].widget.kind == 9 { ok = ak_widget_set(&mut app.doc,300,path); }
            else {
                let p: AkEntityId = ak_widget_parent(&app.doc.live.scene.world,app.doc.live.selected);
                let mut box_: AkUiBox = app.ui.hud.boxes[cast<USize>(p.index)];
                if p.index == 0 { box_.scale = ak_ui_scale(ak_widget_default(1),box_.rect); }
                ok = ak_widget_place(&mut app.doc,9,utf8_bytes(""),path,box_,x-screen.x,y-screen.y);
            }
            if !ok { app.doc.live.selected = old; } else { app.inspector = 0; app.reveal = true; }
            return ok;
        }
        let units: F32 = ak_view_units(app.view,cast<F32>(vp.h));
        let offset: AkVec3 = ak_geo_rotate(ak_view_rotation(app.view),
            AkVec3((cast<F32>(x-vp.x)-cast<F32>(vp.w)*0.5)*units,(cast<F32>(vp.h)*0.5-cast<F32>(y-vp.y))*units,0.0));
        let point: AkWorldPosition = ak_world_add_offset(app.view.focus,offset,1024.0);
        if !ak_edit_position_valid(point) { return false; }
        let old: AkEntityId = app.doc.live.selected;
        if drag.key >= 7 {
            let path: &Buffer<U8> = &app.manifest.records[drag.key-7].source;
            if ak_asset_has_extension(slice(path,0,len(path)),utf8_bytes(".mtl")) {
                let px: USize = cast<USize>(x-vp.x); let py: USize = cast<USize>(y-vp.y);
                if px >= target.frame.width || py >= target.frame.height { return false; }
                let index: U32 = ak_view_index(target,x-vp.x,y-vp.y);
                if index == 0 || cast<USize>(index) > len(&app.doc.live.scene.world.slots) {
                    return ak_edit_fail(&mut app.doc,"Drop the material on a mesh",utf8_bytes(""),0);
                }
                app.doc.live.selected = AkEntityId(index,app.doc.live.scene.world.slots[cast<USize>(index)-1].generation);
            }
        }
        if ak_studio_use(app,drag.key,point,0) { return true; }
        app.doc.live.selected = old;
        return false;
    }

    fn ak_studio_drop(app: &mut AkEditor, layout: AkWorkspace, target: &AkViewport, x: I32, y: I32, release: Bool) -> Bool {
        if app.drop.kind == 0 { return false; }
        app.drop.x = x; app.drop.y = y;
        let dx: I32 = x-app.drop.origin_x; let dy: I32 = y-app.drop.origin_y;
        if dx >= 4 || dx <= -4 || dy >= 4 || dy <= -4 { app.drop.active = true; }
        if !release { return app.drop.active; }
        let drag: AkDrop = app.drop;
        app.drop = zero<AkDrop>();
        if drag.revision != app.doc.live.revision || app.play.active || app.project_panel { return false; }
        if drag.kind == 1 && drag.key >= 7 && (drag.key-7 >= len(&app.manifest.records) ||
            app.manifest.records[drag.key-7].duplicate || !ak_asset_same_guid(drag.guid,app.manifest.records[drag.key-7].guid)) { return false; }
        if !drag.active {
            if drag.kind == 2 && ak_ecs_row(&app.doc.live.scene.world,drag.id) != 0 && ak_desk_click(app,cast<USize>(drag.id.index)) {
                return ak_editor_command(app,12,utf8_bytes(""),true);
            }
            let shelf: Bool = ak_rect_hit(layout.contents,drag.origin_x,drag.origin_y);
            let list: Bool = app.files && !app.browser.browse && ak_rect_hit(layout.list,drag.origin_x,drag.origin_y);
            if drag.kind == 1 && (shelf || list) {
                let mut click: USize = 100000000+drag.key;
                if list { click = 300000000+drag.key; }
                if !ak_desk_click(app,click) { return false; }
                let name: Buffer<U8> = ak_browser_path(&app.manifest,drag.key);
                let path: Slice<U8> = slice(&name,0,len(&name));
                if ak_asset_has_extension(path,utf8_bytes(".treegen")) { return ak_treegen_begin(app,path); }
                if !shelf { return false; }
                if ak_tree_path(path) { return ak_stage_open(app,path); }
                if ak_browser_texture(path) { return ak_import_open(app,path); }
                let focus: AkWorldPosition = app.view.focus;
                return ak_studio_use(app,drag.key,focus,0);
            }
            return false;
        }
        app.desk.last_click = 0;
        ak_editor_reset_message(app);
        if app.desk.dock.tab == 0 && ak_rect_hit(layout.contents,x,y) {
            let rows: AkShelfRows = ak_shelf_rows(&*app,layout.contents);
            let mut dest: Buffer<U8> = buffer<U8>(0);
            for i in 0..rows.visible*rows.cols {
                let at: USize = app.desk.line*rows.cols+i;
                if at >= len(&rows.entries) { break; }
                if ak_rect_hit(ak_shelf_cell(layout.contents,&rows,i),x,y) {
                    dest = ak_browser_path(&app.manifest,rows.entries[at]);
                    if !ak_tree_path(slice(&dest,0,len(&dest))) { return ak_edit_fail(&mut app.doc,"Drop on empty space or a prefab",utf8_bytes(""),0); }
                    break;
                }
            }
            let mut source: Buffer<U8> = buffer<U8>(0);
            if drag.kind == 2 { app.doc.live.selected = drag.id; }
            else { source = ak_browser_path(&app.manifest,drag.key); }
            return ak_prefab_drop(app,slice(&source,0,len(&source)),slice(&dest,0,len(&dest)));
        }
        if drag.kind == 2 && !app.files {
            if (ak_rect_hit(layout.files,x,y) || (app.desk.dock.tab == 0 && ak_rect_hit(layout.shelf,x,y))) && ak_ecs_row(&app.doc.live.scene.world,drag.id) != 0 {
                app.doc.live.selected = drag.id;
                return ak_editor_begin_text(app,277);
            }
            return ak_studio_reparent(app,layout,drag.id,x,y);
        }
        if drag.kind == 1 { return ak_studio_place(app,layout,target,drag); }
        return false;
    }

    fn ak_studio_box(layout: AkWorkspace) -> AkRect {
        let mut w: I32 = layout.width-36;
        if w > 588 { w = 588; }
        let mut h: I32 = layout.height-72;
        if h > 478 { h = 478; }
        if h < 326 { h = 326; }
        return AkRect((layout.width-w)/2,(layout.height-h)/2,w,h);
    }

    fn ak_studio_control(box_: AkRect, index: USize) -> AkRect {
        let mut y: I32 = box_.y+39;
        if index >= 3 { y = box_.y+105; }
        if index >= 6 { y = box_.y+139; }
        if index >= 9 { y = box_.y+box_.h-105; }
        if index >= 12 { y = box_.y+box_.h-72; }
        if index >= 15 {
            let width: I32 = (box_.w-40)/4;
            return AkRect(box_.x+14+(width+4)*cast<I32>(index-15),box_.y+box_.h-39,width,26);
        }
        return ak_studio_cell(AkRect(box_.x+14,y,box_.w-28,26),index%3);
    }

    fn ak_studio_levels(box_: AkRect) -> AkRect {
        return AkRect(box_.x+14,box_.y+172,box_.w-28,box_.h-282);
    }

    fn ak_studio_page(app: &mut AkEditor, next: Bool, count: USize) -> Unit {
        if next {
            if app.project_row+count < len(&app.project.levels) { app.project_row = app.project_row+count; }
        } else { app.project_row = saturating_sub(app.project_row,count); }
    }

    fn ak_project_output(app: &mut AkEditor, publish: Bool) -> Bool {
        let mut action: Utf8 = "build";
        if publish { action = "publish"; }
        if app.native_window == 0 { return ak_editor_project_action(app,utf8_bytes(action),utf8_bytes("")); }
        let mut choice: AkFileChoice = zero<AkFileChoice>();
        if publish {
            choice = ak_folder_caption(app.native_window,"Choose a destination. The game will be published in a Windows subfolder.");
        } else {
            let path: Buffer<U8> = ak_project_file(&app.project,utf8_bytes("Build/game.akpak"));
            choice = ak_file_pick(app.native_window,slice(&path,0,len(&path)),true,8);
        }
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"Build destination picker failed",utf8_bytes(""),cast<I32>(choice.error)); }
        if len(&choice.path) == 0 { return false; }
        if publish {
            let dst: Buffer<U8> = ak_asset_join(slice(&choice.path,0,len(&choice.path)),utf8_bytes("Windows"));
            return ak_editor_project_action(app,utf8_bytes(action),slice(&dst,0,len(&dst)));
        }
        return ak_editor_project_action(app,utf8_bytes(action),slice(&choice.path,0,len(&choice.path)));
    }

    fn ak_studio_project_click(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32) -> Unit {
        let box_: AkRect = ak_studio_box(layout);
        if !ak_rect_hit(box_,x,y) { app.project_panel = false; return; }
        if ak_rect_hit(AkRect(box_.x+box_.w-126,box_.y+70,112,26),x,y) {
            ak_editor_command(app,90,utf8_bytes(""),true); return;
        }
        let levels: AkRect = ak_studio_levels(box_);
        let count: USize = ak_panel_capacity(levels);
        let first: USize = (app.project_row/count)*count;
        if ak_rect_hit(levels,x,y) && x >= levels.x+levels.w-15 && len(&app.project.levels) > count {
            let thumb: AkRect = ak_scroll_thumb(levels,first,len(&app.project.levels),count);
            let mut grab: I32 = thumb.h/2;
            if y >= thumb.y && y < thumb.y+thumb.h { grab = y-thumb.y; }
            app.scroll = AkScrollDrag(8,levels.y,levels.h-thumb.h,grab,len(&app.project.levels)-1);
            ak_scroll_move(app,y);
            return;
        }
        if ak_rect_hit(levels,x,y) {
            let at: USize = first+cast<USize>((y-levels.y)/29);
            if at < first+count && at < len(&app.project.levels) { app.project_row = at; }
            return;
        }
        let fields: Array<USize,9> = array<Array<USize,9>>(270,271,281,275,276,280,272,273,274);
        let names: Array<Utf8,3> = array<Array<Utf8,3>>("scene","start","remove");
        for i in 0..19 {
            if !ak_rect_hit(ak_studio_control(box_,i),x,y) { continue; }
            ak_editor_reset_message(app);
            if i == 18 { app.project_panel = false; return; }
            if i >= 3 && !app.project.valid { return; }
            if i < 9 { ak_editor_begin_text(app,fields[i]); }
            else if i == 9 { app.project_row = saturating_sub(first,count); }
            else if i == 10 { app.project_row = app.project.start; }
            else if i == 11 {
                if first+count < len(&app.project.levels) { app.project_row = first+count; }
            } else if i < 15 && app.project_row < len(&app.project.levels) {
                let path: Buffer<U8> = ak_edit_copy(&app.project.levels[app.project_row].path);
                if ak_editor_project_action(app,utf8_bytes(names[i-12]),slice(&path,0,len(&path))) && i == 12 { app.project_panel = false; }
            } else if i == 15 { ak_editor_project_action(app,utf8_bytes("save"),utf8_bytes("")); }
            else if i == 16 { ak_project_output(app,false); }
            else if i == 17 && ak_project_output(app,true) { app.project_panel = false; }
            return;
        }
    }

    fn ak_studio_press(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32, button: U32) -> Bool {
        if button == 3 && !app.project_panel && app.desk.dock.tab == 0 && ak_rect_hit(layout.contents,x,y) {
            let rows: AkShelfRows = ak_shelf_rows(&*app,layout.contents);
            for i in 0..rows.visible*rows.cols {
                let at: USize = app.desk.line*rows.cols+i;
                if at >= len(&rows.entries) { break; }
                if ak_rect_hit(ak_shelf_cell(layout.contents,&rows,i),x,y) {
                    let name: Buffer<U8> = ak_browser_path(&app.manifest,rows.entries[at]);
                    if ak_asset_has_extension(slice(&name,0,len(&name)),utf8_bytes(".treegen")) {
                        ak_treegen_begin(app,slice(&name,0,len(&name)));
                        return true;
                    }
                    if ak_import_open(app,slice(&name,0,len(&name))) { return true; }
                    let key: USize = rows.entries[at];
                    if key >= 7 && key-7 < len(&app.browser.cards) &&
                        ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,key) {
                        app.drop = zero<AkDrop>(); app.browser.info = true;
                        return true;
                    }
                }
            }
        }
        if app.project_panel && button == 1 && ak_rect_hit(layout.play[0],x,y) {
            app.project_panel = false;
            return ak_shell_press(app,layout,x,y,button);
        }
        if app.project_panel {
            if button == 1 { ak_studio_project_click(app,layout,x,y); }
            return true;
        }
        if ak_shell_press(app,layout,x,y,button) { return true; }
        if button != 1 { return false; }
        if ak_rect_hit(layout.list,x,y) && (!app.play.active || !app.files) { ak_studio_begin(app,layout,x,y); return true; }
        if app.play.active { return false; }
        if !app.files && layout.footer.h != 0 && ak_rect_hit(ak_studio_bottom(layout),x,y) && ak_studio_tree_button(&*app) {
            ak_editor_reset_message(app);
            let path: Buffer<U8> = ak_edit_copy(&app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].mesh.mesh);
            ak_treegen_begin(app,slice(&path,0,len(&path)));
            return true;
        }
        for i in 0..3 {
            if ak_rect_hit(ak_studio_cell(layout.tools,i),x,y) {
                ak_editor_reset_message(app);
                if app.files {
                    if app.browser.browse {
                        app.browser.browse = false;
                        if i == 0 { ak_browser_enter(&mut app.browser,&app.manifest,0); }
                        if i == 1 { ak_editor_begin_text(app,279); }
                    } else if i == 0 { app.browser.kind = (app.browser.kind+1)%14; }
                    else if i == 1 { app.browser.sort = (app.browser.sort+1)%5; ak_browser_order(&mut app.browser,&app.manifest); }
                    else { ak_browser_folders(&mut app.browser,&app.manifest); }
                    app.hierarchy = 0;
                } else if app.stage.active {
                    if i == 0 { ak_stage_save(app); } else { ak_stage_exit(app,i == 2); }
                } else if i == 0 {
                    if ak_input_modifiers(&app.input) != 0 { ak_editor_begin_text(app,277); }
                    else { ak_prefab_drop(app,utf8_bytes(""),utf8_bytes("")); }
                } else if i == 1 {
                    let child: AkEntityId = app.doc.live.selected;
                    if ak_ecs_row(&app.doc.live.scene.world,child) != 0 && app.doc.live.scene.world.entities[cast<USize>(child.index)-1].family.parent.index != 0 {
                        ak_family_parent(&mut app.doc,child,zero<AkEntityId>());
                    } else { ak_editor_command(app,1,utf8_bytes(""),true); }
                } else {
                    resize(&mut app.filter,0);
                    if len(&app.folded) == 0 { ak_editor_command(app,85,utf8_bytes(""),true); }
                    else { ak_editor_command(app,84,utf8_bytes(""),true); }
                }
                return true;
            }
            if layout.footer.h != 0 && ak_rect_hit(ak_studio_cell(ak_studio_bottom(layout),i),x,y) {
                ak_editor_reset_message(app);
                if app.files {
                    if i == 0 && !app.browser.browse && app.browser.selected != 0 {
                        let key: USize = app.browser.selected-1; let point: AkWorldPosition = app.view.focus;
                        ak_studio_use(app,key,point,0);
                    }
                    if i == 1 { ak_editor_import_dialog(app); }
                    if i == 2 { ak_editor_scan(app); }
                } else if ak_command_enabled(&app.doc,17) && len(&app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].prefab) != 0 &&
                    ak_prefab_action(&mut app.doc,i) {
                    if i == 0 { app.scanned = false; app.desk.attempted = false; }
                    app.notice = ak_text_copy(utf8_bytes("Prefab updated"));
                    app.reveal = true;
                }
                return true;
            }
        }
        return false;
    }

    fn ak_studio_text(canvas: &mut AkCanvas, r: AkRect, text: &Buffer<U8>, color: U32) -> Unit {
        ak_ui_text(canvas,r,slice(text,0,len(text)),15,color);
    }

    fn ak_studio_assets(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let active: Bool = !app.play.active;
        let mut selected: USize = app.browser.selected;
        if app.browser.browse {
            selected = 0;
            ak_ui_button(canvas,ak_studio_cell(layout.tools,0),"All",false,active);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,1),"Path",false,active);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,2),"Back",true,active);
        } else {
            ak_ui_button(canvas,ak_studio_cell(layout.tools,0),ak_browser_label(app.browser.kind),app.browser.kind != 0,active);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,1),ak_browser_sort_name(app.browser.sort),app.browser.sort != 0,active);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,2),"Folder",len(&app.browser.folder) != 0,active);
        }
        let r: AkRect = layout.footer;
        if r.h == 0 { return; }
        ak_rect(&mut canvas.frame,AkRect(r.x,r.y,r.w,66),0xff101924);
        if selected == 0 {
            let mut label: Utf8 = "Drag into scene or inspector";
            if app.browser.browse { label = "Select a folder"; }
            ak_label(canvas,AkRect(r.x+8,r.y+4,r.w-16,26),label,0xff8ce7cd);
            if len(&app.browser.folder) == 0 { ak_label(canvas,AkRect(r.x+8,r.y+32,r.w-16,24),"All folders",0xff92aac3); }
            else { ak_studio_text(canvas,AkRect(r.x+8,r.y+32,r.w-16,24),&app.browser.folder,0xff92aac3); }
        } else {
            let mut left: I32 = 8;
            if app.browser.preview.width == 64 && app.browser.preview.height == 64 {
                if canvas.frame.paint.active {
                    ak_paint_image(&mut canvas.frame.paint,cast<USize>(r.x+1),cast<USize>(r.y+1),64,64,&app.browser.preview.pixels,0,64);
                } else {
                    for j in 0..64 {
                        for i in 0..64 {
                            ak_pixel(&mut canvas.frame,r.x+1+cast<I32>(i),r.y+1+cast<I32>(j),app.browser.preview.pixels[j*64+i]);
                        }
                    }
                }
                left = 73;
            }
            let name: Buffer<U8> = ak_browser_path(&app.manifest,selected-1);
            let start: USize = ak_settings_parent(slice(&name,0,len(&name)));
            ak_ui_text(canvas,AkRect(r.x+left,r.y+2,r.w-left-3,21),slice(&name,start,len(&name)-start),15,0xffb7fff0);
            let mut info: Buffer<U8> = buffer<U8>(0);
            if selected > 7 {
                let item: &AkAsset = &app.manifest.records[selected-8];
                ak_text_append(&mut info,utf8_bytes(ak_browser_label(item.kind)));
                ak_text_append(&mut info,utf8_bytes("  "));
                ak_text_unsigned(&mut info,item.bytes);
                ak_text_append(&mut info,utf8_bytes(" B"));
            } else { ak_text_append(&mut info,utf8_bytes("Primitive")); }
            ak_studio_text(canvas,AkRect(r.x+left,r.y+23,r.w-left-3,20),&info,0xff9faec2);
            ak_studio_text(canvas,AkRect(r.x+left,r.y+43,r.w-left-3,20),&app.browser.status,0xff9faec2);
        }
        let bottom: AkRect = ak_studio_bottom(layout);
        ak_ui_button(canvas,ak_studio_cell(bottom,0),"Use",false,active && selected != 0);
        ak_ui_button(canvas,ak_studio_cell(bottom,1),"Import",false,active);
        ak_ui_button(canvas,ak_studio_cell(bottom,2),"Scan",false,active);
    }

    fn ak_studio_tree_button(app: &AkEditor) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
        return len(&e.prefab) == 0 && ak_treegen_mesh(e);
    }

    fn ak_studio_tree(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let selected: Bool = ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0;
        let active: Bool = selected && !app.play.active;
        if app.stage.active {
            ak_ui_button(canvas,ak_studio_cell(layout.tools,0),"Save",ak_edit_dirty(&app.doc),true);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,1),"Scene",true,true);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,2),"Discard",false,true);
        } else {
            ak_ui_button(canvas,ak_studio_cell(layout.tools,0),"+Prefab",false,active);
            ak_ui_button(canvas,ak_studio_cell(layout.tools,1),"Root",false,!app.play.active);
            if len(&app.folded) == 0 { ak_ui_button(canvas,ak_studio_cell(layout.tools,2),"Collapse",false,!app.play.active); }
            else { ak_ui_button(canvas,ak_studio_cell(layout.tools,2),"Expand",false,!app.play.active); }
        }
        let r: AkRect = layout.footer;
        if r.h == 0 { return; }
        let mut linked: Bool = false;
        ak_rect(&mut canvas.frame,AkRect(r.x,r.y,r.w,66),0xff101924);
        if selected {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("Children  "));
            ak_text_unsigned(&mut info,cast<U64>(ak_tree_children(e.family)));
            if e.terrain.cells != 0 {
                info = ak_text_copy(utf8_bytes("Grass  ")); ak_text_unsigned(&mut info,cast<U64>(e.family.grass));
                ak_text_append(&mut info,utf8_bytes("    Trees  ")); ak_text_unsigned(&mut info,cast<U64>(e.family.trees));
            }
            if e.family.parent.index != 0 {
                let parent: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(e.family.parent.index)-1];
                ak_text_append(&mut info,utf8_bytes("    /    "));
                ak_text_append(&mut info,slice(&parent.name,0,len(&parent.name)));
            }
            ak_studio_text(canvas,AkRect(r.x+8,r.y+1,r.w-16,21),&e.name,0xffb7fff0);
            ak_studio_text(canvas,AkRect(r.x+8,r.y+22,r.w-16,21),&info,0xffa4b8c5);
            linked = len(&e.prefab) != 0;
            if linked { ak_studio_text(canvas,AkRect(r.x+8,r.y+43,r.w-16,21),&e.prefab,0xffc6a9ff); }
            else if ak_studio_tree_button(app) {
                ak_studio_text(canvas,AkRect(r.x+8,r.y+43,r.w-16,21),&e.mesh.mesh,0xff859cb5);
                ak_ui_button(canvas,ak_studio_bottom(layout),"Edit in TreeGen",false,active);
                return;
            } else { ak_label(canvas,AkRect(r.x+8,r.y+43,r.w-16,21),"Drag to parent or Root",0xff859cb5); }
        } else { ak_label(canvas,AkRect(r.x+8,r.y+12,r.w-16,30),"Select a scene object",0xff859cb5); }
        let labels: Array<Utf8,3> = array<Array<Utf8,3>>("Apply","Revert","Unpack");
        for i in 0..3 {
            ak_ui_button(canvas,ak_studio_cell(ak_studio_bottom(layout),i),labels[i],false,linked && active);
        }
    }

    fn ak_studio_project_draw(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let box_: AkRect = ak_studio_box(layout);
        let x: I32 = box_.x+14; let w: I32 = box_.w-28; let y: I32 = box_.y;
        ak_rect(&mut canvas.frame,AkRect(x-18,y-4,w+36,box_.h+8),0xff0a131b);
        ak_rect(&mut canvas.frame,box_,0xff202d3b);
        ak_label(canvas,AkRect(x,y+3,100,32),"PROJECT",0xff8ce7cd);
        ak_studio_text(canvas,AkRect(x+102,y+3,w-306,32),&app.project.name,0xffe6f4ff);
        if app.project.valid {
            let mut profile: Buffer<U8> = ak_property_decimal(app.project.hz,true);
            ak_text_append(&mut profile,utf8_bytes(" Hz    /    "));
            ak_text_append(&mut profile,utf8_bytes(ak_settings_profile_name(app.project.profile)));
            ak_studio_text(canvas,AkRect(x+w-194,y+3,194,32),&profile,0xff9ec4d7);
        }
        if app.project.valid { ak_studio_text(canvas,AkRect(x,y+69,w-118,30),&app.project.root,0xffa5bccd); }
        else { ak_label(canvas,AkRect(x,y+69,w-118,30),"Open a folder or create a project",0xffa5bccd); }
        ak_ui_button(canvas,AkRect(x+w-112,y+70,112,26),"Settings",false,true);
        let labels: Array<Utf8,19> = array<Array<Utf8,19>>("Open project","New 3D project","New 2D project","Rename","Fixed Hz","Build profile",
            "New 3D scene","New 2D scene","Register scene","Previous","Find startup","Next","Open scene","Set startup","Unregister","Save scene","Build package","Publish game","Close");
        let levels: AkRect = ak_studio_levels(box_);
        let count: USize = ak_panel_capacity(levels);
        let first: USize = (app.project_row/count)*count;
        for i in 0..19 {
            let mut enabled: Bool = i < 3 || i == 18 || app.project.valid;
            if i == 9 { enabled = first != 0; }
            if i == 11 { enabled = first+count < len(&app.project.levels); }
            ak_ui_button(canvas,ak_studio_control(box_,i),labels[i],i == 17 && enabled,enabled);
        }
        let current: USize = ak_project_current(&app.project,&app.doc);
        ak_rect(&mut canvas.frame,levels,0xff111a25);
        for i in 0..count {
            let at: USize = first+i;
            if at >= len(&app.project.levels) { break; }
            let top: I32 = levels.y+cast<I32>(i)*29;
            if at == app.project_row { ak_rect(&mut canvas.frame,AkRect(x,top,w,28),0xff19594e); }
            if at == app.project.start { ak_label(canvas,AkRect(x+9,top,70,28),"Startup",0xff8ce7cd); }
            ak_studio_text(canvas,AkRect(x+83,top,w-152,28),&app.project.levels[at].path,0xffd5deef);
            if at == current { ak_label(canvas,AkRect(x+w-69,top,51,28),"Open",0xffc8b6ff); }
        }
        ak_scroll_draw(&mut canvas.frame,levels,first,len(&app.project.levels),count);
    }

    fn ak_studio_hint(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let drag: AkDrop = app.drop;
        let mut label: Utf8 = "Cancel";
        let mut r: AkRect = zero<AkRect>();
        if drag.kind == 2 && ak_rect_hit(layout.list,drag.x,drag.y) {
            let row: I32 = (drag.y-layout.list.y)/29;
            let rows: AkPanelRows = ak_panel_rows(app);
            r = AkRect(layout.list.x,layout.list.y+row*29,layout.list.w,28);
            label = "Move to root";
            if cast<USize>(row)+app.hierarchy < len(&rows.entries) { label = "Set parent"; }
        } else if app.desk.dock.tab == 0 && ak_rect_hit(layout.contents,drag.x,drag.y) {
            let path: Buffer<U8> = ak_browser_path(&app.manifest,drag.key);
            if drag.kind == 2 || ak_tree_path(slice(&path,0,len(&path))) {
                r = layout.contents; label = "Copy prefab";
                if drag.kind == 2 { label = "Save prefab"; }
                let tiles: AkShelfRows = ak_shelf_rows(app,layout.contents);
                for i in 0..tiles.visible*tiles.cols {
                    let at: USize = app.desk.line*tiles.cols+i;
                    if at >= len(&tiles.entries) { break; }
                    let b: AkRect = ak_shelf_cell(layout.contents,&tiles,i);
                    if !ak_rect_hit(b,drag.x,drag.y) { continue; }
                    let file: Buffer<U8> = ak_browser_path(&app.manifest,tiles.entries[at]);
                    r = zero<AkRect>(); label = "Use empty space";
                    if ak_tree_path(slice(&file,0,len(&file))) && (drag.kind == 2 || drag.key != tiles.entries[at]) {
                        label = "Replace prefab"; r = b;
                    }
                    break;
                }
            }
        } else if drag.kind == 2 && (ak_rect_hit(layout.files,drag.x,drag.y) ||
            (app.desk.dock.tab == 0 && ak_rect_hit(layout.shelf,drag.x,drag.y))) {
            label = "Save prefab"; r = layout.files;
        } else if drag.kind == 2 && ak_rect_hit(ak_studio_cell(layout.tools,1),drag.x,drag.y) {
            label = "Move to root"; r = ak_studio_cell(layout.tools,1);
        } else if drag.kind == 1 && ak_rect_hit(layout.properties,drag.x,drag.y) {
            r = AkRect(layout.properties.x,layout.properties.y+(drag.y-layout.properties.y)/29*29,layout.properties.w,28);
            label = "Assign asset";
        } else if drag.kind == 1 && ak_rect_hit(layout.viewport,drag.x,drag.y) {
            label = "Use in scene";
            ak_rect(&mut canvas.frame,AkRect(drag.x-7,drag.y,15,1),0xff83ffe0);
            ak_rect(&mut canvas.frame,AkRect(drag.x,drag.y-7,1,15),0xff83ffe0);
        }
        if r.w != 0 {
            ak_rect(&mut canvas.frame,AkRect(r.x,r.y,r.w,2),0xff83ffe0);
            ak_rect(&mut canvas.frame,AkRect(r.x,r.y+r.h-2,r.w,2),0xff83ffe0);
        }
        if drag.x >= layout.width || drag.y >= layout.height { return; }
        let mut x: I32 = drag.x+16;
        if x+137 > layout.width { x = drag.x-148; }
        ak_rect(&mut canvas.frame,AkRect(x,drag.y-11,132,27),0xff13232e);
        ak_label(canvas,AkRect(x+10,drag.y-11,114,27),label,0xffa8f4e0);
    }

    record AkStudioPose repr(C) {
        at: USize; transform: AkEntityTransform; position: AkEntityPosition; bounds: AkEntityBounds; components: U32; family: AkFamily;
    }

    fn ak_card_info_rect(layout: AkWorkspace, index: USize) -> AkRect {
        let w: I32 = ak_desk_clamp(layout.width-24,320,580);
        let x: I32 = (layout.width-w)/2; let y: I32 = (layout.height-378)/2;
        if index < 4 {
            let step: I32 = (w-24)/4;
            return AkRect(x+14+cast<I32>(index)*step,y+331,step-5,31);
        }
        return AkRect(x,y,w,378);
    }

    fn ak_card_info_value(app: &AkEditor, i: USize, row: USize) -> Buffer<U8> {
        let file: &AkAsset = &app.manifest.records[i];
        let state: &AkCardState = &app.browser.cards[i];
        let mut out: Buffer<U8> = buffer<U8>(0);
        if row == 0 { return ak_edit_copy(&file.source); }
        if row == 1 { ak_asset_write_guid(&mut out,file.guid); }
        if row == 2 {
            if len(&file.cooked) != 0 { return ak_edit_copy(&file.cooked); }
            return ak_text_copy(utf8_bytes("No cook target"));
        }
        if row == 3 {
            ak_text_unsigned(&mut out,file.bytes);
            ak_text_append(&mut out,utf8_bytes(" bytes"));
            if state.hash != 0 { ak_text_append(&mut out,utf8_bytes("     /     ")); ak_asset_hex(&mut out,state.hash,16); }
        }
        if row == 4 { return ak_text_copy(utf8_bytes(ak_card_check_title(state.check))); }
        if row == 5 { return ak_text_copy(utf8_bytes(ak_card_pack_title(state.pack.state))); }
        if row == 6 {
            if len(&app.browser.archive) != 0 { return ak_edit_copy(&app.browser.archive); }
            if app.project.valid { return ak_project_file(&app.project,utf8_bytes("Build/game.akpak")); }
            return ak_text_copy(utf8_bytes("Build the game first"));
        }
        if row == 7 {
            if len(&state.detail) != 0 { return ak_edit_copy(&state.detail); }
            if state.check == 0 { return ak_text_copy(utf8_bytes("Waiting for preview")); }
            if state.check == 3 { return ak_text_copy(utf8_bytes("Duplicate GUID. Rename one of the source files.")); }
            if state.check == 4 { return ak_text_copy(utf8_bytes("Over 64 MiB. Preview and hashing skipped.")); }
            if state.check == 5 { return ak_text_copy(utf8_bytes("File indexed. No preview available.")); }
            if state.pack.state == 2 { return ak_text_copy(utf8_bytes("Source or import settings differ from the build.")); }
            if state.pack.state == 5 { return ak_text_copy(utf8_bytes("Cannot read the package index. Rebuild the game.")); }
            if file.risk { return ak_text_copy(utf8_bytes("Check source path portability.")); }
            return ak_text_copy(utf8_bytes("Preview decoded from source"));
        }
        return move out;
    }

    fn ak_card_info_title(row: USize) -> Utf8 {
        let labels: Array<Utf8,8> = array<Array<Utf8,8>>("Source","GUID","Cook target","Size / hash","Preview","Package","Build path","Details");
        return labels[row];
    }

    fn ak_card_info_draw(c: &mut AkCanvas, layout: AkWorkspace, app: &AkEditor) -> Unit {
        let b: &AkBrowser = &app.browser;
        if b.selected < 8 || b.selected-8 >= len(&b.cards) { return; }
        let i: USize = b.selected-8;
        let file: &AkAsset = &app.manifest.records[i];
        let path: Slice<U8> = slice(&file.source,0,len(&file.source));
        let r: AkRect = ak_card_info_rect(layout,4);
        ak_rect(&mut c.frame,AkRect(r.x-4,r.y-4,r.w+8,r.h+8),0xff080c13);
        ak_rect(&mut c.frame,r,0xff19212d);
        ak_rect(&mut c.frame,AkRect(r.x,r.y,r.w,66),0xff243548);
        if b.preview.width == 64 { ak_shelf_image(c,AkRect(r.x+10,r.y+5,58,56),&b.preview); }
        else { ak_symbol(c,r.x+31,r.y+25,ak_shelf_icon(file.kind),0xff88bbef); }
        ak_ink(c,AkRect(r.x+77,r.y+7,157,24),"Project   /   Asset info",0xff9ec2e9);
        let mut kind: U32 = file.kind;
        if kind == 0 { kind = 12; }
        ak_ink(c,AkRect(r.x+242,r.y+7,120,24),ak_browser_label(kind),0xff82ddc9);
        let start: USize = ak_settings_parent(path);
        ak_ui_text(c,AkRect(r.x+77,r.y+31,r.w-90,26),slice(&path,start,len(path)-start),17,0xfff0f6ff);
        for row in 0..8 {
            let y: I32 = r.y+74+cast<I32>(row)*30;
            let value: Buffer<U8> = ak_card_info_value(app,i,row);
            if row%2 == 0 { ak_rect(&mut c.frame,AkRect(r.x+10,y,r.w-20,29),0xff202b39); }
            ak_ink(c,AkRect(r.x+18,y,108,29),ak_card_info_title(row),0xff99afc9);
            let mut color: U32 = 0xffe1e9f1;
            if row == 4 { color = ak_card_tint(b.cards[i].check,0); }
            if row == 5 {
                let packed: U32 = b.cards[i].pack.state;
                if packed == 1 || packed == 2 || packed == 5 { color = ak_card_tint(1,packed); }
                else if packed != 0 { color = 0xff9ec2e9; }
            }
            ak_ui_text(c,AkRect(r.x+129,y,r.w-147,29),slice(&value,0,len(&value)),14,color);
        }
        ak_ui_button(c,ak_card_info_rect(layout,0),"Copy info",false,true);
        ak_ui_button(c,ak_card_info_rect(layout,1),"Retry",false,!app.play.active && b.cards[i].check != 3);
        let mut action: Utf8 = "Import settings";
        if ak_asset_has_extension(path,utf8_bytes(".treegen")) { action = "Edit in TreeGen"; }
        ak_ui_button(c,ak_card_info_rect(layout,2),action,false,!app.play.active && (ak_browser_texture(path) || ak_gl_path(path)));
        ak_ui_button(c,ak_card_info_rect(layout,3),"Close",true,true);
    }

    fn ak_card_info_mouse(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32, event: &Array<U64,4>) -> Bool {
        if event[0] != 2 { return true; }
        if app.browser.selected < 8 || app.browser.selected-8 >= len(&app.browser.cards) ||
            !ak_rect_hit(ak_card_info_rect(layout,4),x,y) || ak_rect_hit(ak_card_info_rect(layout,3),x,y) {
            app.browser.info = false; return true;
        }
        let i: USize = app.browser.selected-8;
        if ak_rect_hit(ak_card_info_rect(layout,0),x,y) {
            let mut report: Buffer<U8> = buffer<U8>(0);
            for row in 0..8 {
                let value: Buffer<U8> = ak_card_info_value(&*app,i,row);
                ak_text_append(&mut report,utf8_bytes(ak_card_info_title(row)));
                ak_text_append(&mut report,utf8_bytes("   "));
                ak_text_append(&mut report,slice(&value,0,len(&value)));
                ak_text_append(&mut report,utf8_bytes("\r\n"));
            }
            app.text_clip = move report;
            if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                app.doc.error = ak_text_copy(utf8_bytes("Cannot copy asset info to Windows clipboard"));
            } else { app.notice = ak_text_copy(utf8_bytes("Asset info copied")); }
        } else if !app.play.active && ak_rect_hit(ak_card_info_rect(layout,1),x,y) && app.browser.cards[i].check != 3 {
            // Invalidate any in-flight result. Revisit unfinished entries in this scan.
            app.browser.generation = wrapping_add(app.browser.generation,U64(1)); app.browser.cursor = 0;
            app.browser.cards[i].check = 0;
            app.browser.cards[i].hash = 0;
            resize(&mut app.browser.cards[i].detail,0);
            app.browser.preview = zero<AkFrameBuffer>();
            app.browser.status = ak_text_copy(utf8_bytes("Unchecked"));
            for j in 0..len(&app.desk.thumbs) {
                if app.desk.thumbs[j].key == i+7 { app.desk.thumbs[j].image = zero<AkFrameBuffer>(); break; }
            }
        } else if !app.play.active && ak_rect_hit(ak_card_info_rect(layout,2),x,y) {
            let path: Buffer<U8> = ak_browser_path(&app.manifest,i+7);
            if ak_import_open(app,slice(&path,0,len(&path))) { app.browser.info = false; }
        }
        return true;
    }

    fn ak_import_rect(layout: AkWorkspace, index: USize) -> AkRect {
        let x: I32 = (layout.width-496)/2; let y: I32 = (layout.height-342)/2;
        if index < 8 { return AkRect(x+16+cast<I32>(index%4)*117,y+98+cast<I32>(index/4)*34,111,29); }
        if index < 12 { return AkRect(x+16+cast<I32>(index%2)*234,y+178+cast<I32>((index-8)/2)*34,228,29); }
        if index < 15 { return AkRect(x+16+cast<I32>(index-12)*156,y+295,150,32); }
        return AkRect(x,y,496,342);
    }

    fn ak_import_draw(c: &mut AkCanvas, layout: AkWorkspace, panel: &AkImportPanel) -> Unit {
        let r: AkRect = ak_import_rect(layout,15);
        let opt: AkTextureImport = panel.settings;
        let codecs: Array<Utf8,8> = array<Array<Utf8,8>>("Auto","RGBA 8","BC1  RGB","BC3  RGBA","BC4  R","BC5  RG","BC6H  UF16","BC7  RGBA");
        let sizes: Array<Utf8,9> = array<Array<Utf8,9>>("Original","64","128","256","512","1024","2048","4096","8192");
        ak_rect(&mut c.frame,AkRect(r.x-4,r.y-4,r.w+8,r.h+8),0xff080c13);
        ak_rect(&mut c.frame,r,0xff19212d);
        ak_rect(&mut c.frame,AkRect(r.x,r.y,r.w,40),0xff243548);
        ak_ink(c,AkRect(r.x+16,r.y+6,460,28),"Texture import    /    Vulkan compression",0xffdeeeff);
        ak_ui_text(c,AkRect(r.x+16,r.y+45,464,24),slice(&panel.path,0,len(&panel.path)),14,0xff8adbc9);
        ak_ink(c,AkRect(r.x+16,r.y+68,464,25),"Format    /    alpha requires RGBA, BC3 or BC7",0xffb0bfd0);
        for i in 0..8 { ak_ui_button(c,ak_import_rect(layout,i),codecs[i],cast<USize>(opt.codec) == i,true); }
        let size: AkRect = ak_import_rect(layout,8);
        ak_ui_button(c,size,"",false,true);
        ak_ink(c,AkRect(size.x+10,size.y,114,29),"Max size",0xffecf4ff);
        ak_ink(c,AkRect(size.x+122,size.y,93,29),sizes[cast<USize>(opt.limit)],0xff8adbc9);
        let mut filter: Utf8 = "Filter    /    Trilinear";
        if opt.point { filter = "Filter    /    Nearest"; }
        ak_ui_button(c,ak_import_rect(layout,9),filter,opt.point,true);
        ak_ui_button(c,ak_import_rect(layout,10),"Generate mipmaps",!opt.single,true);
        ak_ui_button(c,ak_import_rect(layout,11),"Force normal map",opt.normal,true);
        let mut info: Utf8 = "Click to cycle. Normal slots use normalized mip levels.";
        if opt.codec == 6 { info = "Unsigned RGB. LDR input is converted to linear."; }
        if panel.failed { info = "Reimport failed. Check path and dependencies."; }
        ak_ink(c,AkRect(r.x+16,r.y+250,464,28),info,0xffb2ccde);
        ak_ui_button(c,ak_import_rect(layout,12),"Defaults",false,true);
        ak_ui_button(c,ak_import_rect(layout,13),"Cancel",false,true);
        ak_ui_button(c,ak_import_rect(layout,14),"Reimport",true,true);
    }

    fn ak_import_mouse(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32, event: &Array<U64,4>) -> Bool {
        if event[0] != 2 { return true; }
        for i in 0..15 {
            if !ak_rect_hit(ak_import_rect(layout,i),x,y) { continue; }
            app.importer.failed = false;
            if i < 8 { app.importer.settings.codec = cast<U8>(i); }
            if i == 8 {
                let mut step: U8 = 1;
                if event[3] == 3 { step = 8; }
                app.importer.settings.limit = (app.importer.settings.limit+step)%9;
            }
            if i == 9 { app.importer.settings.point = !app.importer.settings.point; }
            if i == 10 { app.importer.settings.single = !app.importer.settings.single; }
            if i == 11 { app.importer.settings.normal = !app.importer.settings.normal; }
            if i == 12 { app.importer.settings = zero<AkTextureImport>(); }
            if i == 13 { app.importer.open = false; }
            if i == 14 { ak_import_apply(app); }
            break;
        }
        return true;
    }

    unsafe fn ak_cc_transition(api: &AkVkApi, cmd: OpaqueHandle, image: OpaqueHandle, read: Bool) -> Unit {
        let ignored: U32 = 4294967295;
        let range: VkImageSubresourceRange = VkImageSubresourceRange(1,0,1,0,1);
        let mut barrier: VkImageMemoryBarrier = VkImageMemoryBarrier(45,null<U8>(),0x800,0x20,6,5,ignored,ignored,image,range);
        let mut from_: U32 = 0x1000; let mut to_: U32 = 0x800;
        if !read {
            barrier = VkImageMemoryBarrier(45,null<U8>(),0x20,0x800,5,6,ignored,ignored,image,range);
            from_ = 0x800; to_ = 0x1000;
        }
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,cmd,from_,to_,0,0,null<U8>(),0,null<VkBufferMemoryBarrier>(),1,as_raw(borrowed_ptr(&barrier)));
    }

    unsafe fn ak_cc_gpu(gpu: &mut AkViewGpu, g: &mut AkGradePanel) -> AkVkStatus {
        if len(&gpu.live) == 0 { return AkVkStatus(-1,"Vulkan view unavailable"); }
        let session: &mut AkViewSession = resource_get_mut(&mut gpu.live[0]);
        if len(&session.frames) == 0 { return AkVkStatus(-1,"Vulkan frame unavailable"); }
        let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
        if frame.canvas { return AkVkStatus(-1,"2D canvas"); }
        let host: &AkVkWindow = resource_get(&session.host[0]);
        let api: &AkVkApi = &host.loader.api;
        let dev: &AkVkDevice = resource_get(&host.device);
        let n: USize = 4*180*124;
        let count: USize = 4+n+256*144;
        let mut status: AkVkStatus = ak_vk_ok();
        let mut owner: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,dev);
        let f: &mut AkVkFrame = resource_get_mut(&mut owner);
        status = ak_vk_create_commands(api,dev,f);
        if status.result != 0 { return status; }
        let map: Array<VkDescriptorSetLayoutBinding,3> = array<Array<VkDescriptorSetLayoutBinding,3>>(
            VkDescriptorSetLayoutBinding(0,7,1,32,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(1,1,1,32,null<OpaqueHandle>()),
            VkDescriptorSetLayoutBinding(2,1,1,32,null<OpaqueHandle>()));
        status = ak_vk_set_layout(api,dev.logical,slice(&map,0,3),&mut f.set_layout);
        if status.result != 0 { return status; }
        if len(&session.scopes) == 0 {
            let mut program: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,dev);
            let code: Array<U32,1450> = ak_vk_editor_scopes_shader();
            status = ak_vk_compute_program(api,resource_get_mut(&mut program),f.set_layout,slice(&code,0,len(&code)));
            if status.result != 0 { return status; }
            push(&mut session.scopes,move program);
        }
        let target: &AkVkRenderTarget = resource_get(&session.scopes[0]);
        status = ak_vk_descriptor_pool(api,f,1,2,1);
        if status.result != 0 { return status; }
        let mut sets: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_descriptor_sets(api,f,&mut sets,1);
        if status.result != 0 { return status; }
        let mut storage: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,dev);
        let bytes: U64 = cast<U64>(count)*4;
        status = ak_vk_buffer(api,dev,resource_get_mut(&mut storage),bytes,32,true);
        if status.result != 0 { return status; }
        let mem: &AkVkMemory = resource_get(&storage);
        let mut mapping: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,mem);
        status = ak_vk_map(api,resource_get_mut(&mut mapping));
        if status.result != 0 { return status; }
        let mut words: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&mapping).address_),count);
        for i in 0..count { words[i] = 0; }
        ak_vk_write_image_descriptor(api,dev.logical,sets[0],1,f.clamp_sampler,resource_get(&frame.images.display).view,5);
        ak_vk_write_image_descriptor(api,dev.logical,sets[0],2,f.clamp_sampler,resource_get(&frame.images.hdr).view,5);
        status = ak_vk_mapped_sync(api,mem,false);
        if status.result != 0 { return status; }
        ak_vk_ssbo_descriptor(api,dev.logical,sets[0],0,mem.buffer_,bytes);
        let cmd: OpaqueHandle = f.commands;
        let start: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let result: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&start)));
        if result != 0 { return AkVkStatus(result,"vkBeginCommandBuffer"); }
        let image: OpaqueHandle = resource_get(&frame.images.display).image;
        if !frame.pick.preview { ak_cc_transition(api,cmd,image,true); }
        ak_ray_barrier(api,cmd,0x10000,0x800,0x10000,0x20);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,data(&sets),0,null<U32>());
        let mut size: VkExtent2D = frame.post.output;
        let mut hdr: U32 = 0;
        if g.hdr { hdr = 1; size = frame.size; }
        let constants: Array<U32,4> = array<Array<U32,4>>(hdr,size.width,size.height,0);
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&constants)))));
        let mut gx: U32 = (size.width+7)/8; let mut gy: U32 = (size.height+7)/8;
        if gx < 32 { gx = 32; } if gy < 18 { gy = 18; }
        call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,gx,gy,1);
        if !frame.pick.preview { ak_cc_transition(api,cmd,image,false); }
        ak_ray_barrier(api,cmd,0x800,0x4000,0x40,0x2000);
        status = ak_vk_submit_frame(api,dev,f);
        if status.result != 0 { return status; }
        status = ak_vk_mapped_sync(api,mem,true);
        if status.result != 0 { return status; }
        let mut bins: Buffer<U32> = buffer<U32>(n);
        for i in 0..n { bins[i] = words[i+4]; }
        let mut top: U32 = 1;
        let mut total: USize = 0;
        for i in 0..180 {
            if bins[i] > top { top = bins[i]; }
            total = total+cast<USize>(bins[i]);
        }
        if total == 0 || total != cast<USize>(size.width)*cast<USize>(size.height) { return AkVkStatus(-1,"Incomplete scope readback"); }
        g.samples = total; g.black = cast<USize>(words[0]); g.white = cast<USize>(words[1]);
        resize(&mut g.result,256*144);
        for i in 0..256*144 { g.result[i] = words[4+n+i]; }
        ak_cc_dial(g);
        ak_cc_plot(g,move bins,top);
        return ak_vk_ok();
    }

    fn ak_cc_take(lut: &mut AkColorLut) -> AkColorLut { return move *lut; }

    fn ak_cc_view(canvas: &mut AkCanvas, target: &mut AkViewport, app: &mut AkEditor, layout: AkWorkspace) -> Bool {
        if !app.grade.open { return ak_workspace_draw(canvas,target,app,layout); }
        let post: AkPost = app.doc.live.scene.world.post;
        let preview: Bool = !app.grade.before;
        if app.grade.dirty {
            target.stamp.valid = false;
            if preview {
                if ak_cc_changed(&app.grade) { app.grade.preview = ak_cc_cube(&app.grade,&app.grade.base,33); }
                else { app.grade.preview = ak_cc_copy(&app.grade.base); }
            }
        }
        let mut saved: AkColorLut = zero<AkColorLut>();
        if preview {
            saved = ak_cc_take(&mut app.doc.live.scene.world.lut);
            app.doc.live.scene.world.lut = ak_cc_take(&mut app.grade.preview);
            if !ak_post_valid(post) { app.doc.live.scene.world.post = ak_post_defaults(); }
            app.doc.live.scene.world.post.film[5] = app.grade.values[10];
            if app.doc.live.scene.world.lut.edge >= 2 && app.grade.values[10] > 0.0 { app.doc.live.scene.world.post.enabled = true; }
        }
        let ok: Bool = ak_workspace_draw(canvas,target,app,layout);
        if preview {
            app.grade.preview = ak_cc_take(&mut app.doc.live.scene.world.lut);
            app.doc.live.scene.world.lut = move saved;
            app.doc.live.scene.world.post = post;
        }
        if ok && (app.grade.dirty || app.grade.frame != target.renders) {
            app.grade.frame = target.renders;
            app.grade.gpu = false;
            if target.active {
                unsafe {
                    let result: AkVkStatus = ak_cc_gpu(&mut target.gpu,&mut app.grade);
                    app.grade.gpu = result.result == 0;
                }
            }
            if app.grade.gpu { app.grade.dirty = false; }
            else {
                if len(&app.grade.input) == 0 { ak_cc_capture(app); }
                app.grade.dirty = true;
            }
        }
        return ok;
    }

    fn ak_cc_draw(c: &mut AkCanvas, layout: AkWorkspace, app: &mut AkEditor) -> Unit {
        ak_cc_update(&mut app.grade,&app.doc.live.scene.world);
        let g: &AkGradePanel = &app.grade;
        let r: AkRect = ak_cc_box(layout);
        let spaces: Array<Utf8,8> = array<Array<Utf8,8>>("sRGB","Rec.709","NTSC '53","Gamma 2.2","Linear","ACEScg","Rec.2020","Lab D65");
        let heads: Array<Utf8,3> = array<Array<Utf8,3>>("Shadows","Midtones","Highlights");
        let sliders: Array<Utf8,5> = array<Array<Utf8,5>>("Saturation","Gamma","Gain","Offset","LUT mix");
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Histogram  /  Y' log","Waveform  /  Y'","Vectorscope  /  75%","RGB parade");
        let buttons: Array<Utf8,5> = array<Array<Utf8,5>>("Before","Refresh","Reset","Cancel","Apply");
        ak_rect(&mut c.frame,AkRect(r.x-5,r.y-5,r.w+10,r.h+10),0xff080d15);
        ak_rect(&mut c.frame,r,0xff161f2c);
        ak_rect(&mut c.frame,AkRect(r.x,r.y,r.w,44),0xff1e2d3e);
        ak_ink(c,AkRect(r.x+15,r.y+8,170,28),"Color correction",0xffe6f4ff);
        ak_ink(c,AkRect(r.x+172,r.y+8,161,28),"3D LUT   /   33 cubed",0xff87d8cf);
        for i in 0..5 { ak_ui_button(c,ak_cc_control(r,16+i),buttons[i],i == 4 || (i == 0 && g.before),true); }
        for i in 0..8 {
            let mut label: Utf8 = spaces[i];
            if i == 5 && g.space == 5 { label = "ACEScg >"; }
            if i == 5 && g.space == 8 { label = "ACEScct >"; }
            if i == 5 && g.space == 9 { label = "ACES AP0 >"; }
            ak_ui_button(c,ak_cc_control(r,8+i),label,g.space==i || (i == 5 && g.space > 7),true);
        }
        for i in 0..3 {
            let b: AkRect = ak_cc_control(r,i);
            ak_ink_center(c,AkRect(b.x,b.y-30,b.w,25),utf8_bytes(heads[i]),15,0xffc7d7e8);
            ak_editor_bitmap(&mut c.frame,b.x,b.y,128,128,&g.disk,0);
            let cx: I32 = b.x+64+cast<I32>(floor(g.values[i*2]*62.0+0.5));
            let cy: I32 = b.y+64-cast<I32>(floor(g.values[i*2+1]*62.0+0.5));
            ak_rect(&mut c.frame,AkRect(cx-5,cy-5,11,11),0xff0a131d);
            ak_rect(&mut c.frame,AkRect(cx-3,cy-3,7,7),0xfff0fcff);
            ak_rect(&mut c.frame,AkRect(cx-1,cy-1,3,3),0xff0a131d);
        }
        ak_editor_bitmap(&mut c.frame,r.x+498,r.y+89,256,144,&g.result,0);
        let mut caption: Utf8 = "Scene preview   /   SDR";
        if g.gpu { caption = "Vulkan    /    Final frame"; }
        if g.before { caption = "Before   /   SDR"; }
        let mut label_: Utf8 = "Scopes    /    Display sRGB";
        if g.hdr && g.gpu { label_ = "HDR    /    -10 to +6 EV"; }
        if !g.gpu { label_ = "Scopes    /    CPU preview"; }
        ak_ui_button(c,AkRect(r.x+518,r.y+290,230,26),label_,g.hdr && g.gpu,g.gpu);
        ak_ink_center(c,AkRect(r.x+498,r.y+233,256,22),utf8_bytes(caption),13,0xffa0bdcc);
        for i in 0..5 {
            let p: AkRect = ak_cc_control(r,i+3);
            let range: AkVec3 = ak_cc_range(i+3);
            let t: F32 = (g.values[i+6]-range.x)/(range.y-range.x);
            let w: I32 = cast<I32>(floor(ak_math_saturate(t)*110.0+0.5));
            ak_ui_text(c,AkRect(p.x,p.y,72,p.h),utf8_bytes(sliders[i]),14,0xffdbe5f4);
            ak_rect(&mut c.frame,AkRect(p.x+72,p.y+11,110,4),0xff354965);
            ak_rect(&mut c.frame,AkRect(p.x+72,p.y+11,w,4),0xff62c5cd);
            ak_rect(&mut c.frame,AkRect(p.x+69+w,p.y+5,6,16),0xffd6f7ff);
            let label: Buffer<U8> = ak_property_decimal(cast<F64>(g.values[i+6]),true);
            ak_ink_center(c,AkRect(p.x+186,p.y,54,26),slice(&label,0,len(&label)),14,0xffaaddff);
        }
        ak_ui_text(c,AkRect(r.x+514,r.y+290,248,26),utf8_bytes("Right-click a control to reset"),14,0xffa6bdce);
        ak_rect(&mut c.frame,AkRect(r.x+12,r.y+321,744,1),0xff354960);
        for i in 0..4 {
            let x: I32 = r.x+12+cast<I32>(i)*188;
            ak_ui_text(c,AkRect(x,r.y+324,180,24),utf8_bytes(names[i]),14,0xffbad5e6);
            ak_editor_bitmap(&mut c.frame,x,r.y+350,180,124,&g.plots,i*180*124);
        }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Rec.709 luma   /   sRGB preview      Shadows clipped  "));
        if g.gpu && g.hdr { line = ak_text_copy(utf8_bytes("Scene HDR   /   log2 Y'    Below range  ")); }
        let count: USize = g.samples;
        if count != 0 {
            ak_text_unsigned(&mut line,cast<U64>(g.black*100/count)); ak_text_append(&mut line,utf8_bytes("%      Highlights clipped  "));
            ak_text_unsigned(&mut line,cast<U64>(g.white*100/count)); ak_text_append(&mut line,utf8_bytes("%"));
        }
        ak_ui_text(c,AkRect(r.x+14,r.y+475,740,26),slice(&line,0,len(&line)),13,0xff98adbf);
    }

    fn ak_studio_report(target: &mut AkViewport, desk: &mut AkDesk) -> Unit {
        if ak_view_fallback(&*target) && target.reported != 2 {
            let mut reason: Buffer<U8> = ak_text_copy(utf8_bytes("CPU fallback ("));
            ak_text_signed(&mut reason,cast<I64>(target.gpu.failure.result));
            ak_text_append(&mut reason,utf8_bytes(")   "));
            ak_text_append(&mut reason,utf8_bytes(target.gpu.failure.operation));
            ak_desk_note(desk,slice(&reason,0,len(&reason)),true);
            target.fallback = move reason;
            target.reported = 2;
        } else if target.active && target.reported == 0 {
            let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("Vulkan viewport on "));
            for i in 0..256 {
                if target.gpu.adapter[i] == 0 { break; }
                push(&mut name,target.gpu.adapter[i]);
            }
            ak_desk_note(desk,slice(&name,0,len(&name)),false);
            target.reported = 1;
        }
    }

    fn ak_studio_backend(target: &AkViewport) -> Utf8 {
        if target.active {
            if target.gpu.software { return "Vulkan CPU"; }
            if ak_view_direct(target) { return "Vulkan Direct"; }
            return "Vulkan GPU";
        }
        if ak_view_starting(target) { return "Vulkan starting"; }
        if ak_view_fallback(target) { return "CPU fallback"; }
        if target.scaled { return "CPU preview"; }
        return "CPU";
    }

    fn ak_studio_draw(canvas: &mut AkCanvas, target: &mut AkViewport, app: &mut AkEditor, layout: AkWorkspace) -> Bool {
        let opening: Bool = target.background && app.desk.revision == 0 && target.renders == 0;
        if opening { os_console(utf8_bytes("AK startup: preparing project panel\n"),false); }
        ak_shelf_update(app);
        if layout.shelf.h > 0 && app.desk.dock.tab == 0 { ak_shelf_index(app); }
        let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
        app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
        if (!app.tex.open && !app.ui.open) || app.play.active { ak_view_graphics(target,g,app.doc.library.policy); }
        let mut work: USize = len(&app.doc.live.scene.world.order);
        if work < 128 && target.mode != 0 && app.media.panel == 0 && (!app.ui.open || app.play.active) &&
            ((!app.desk.no_grid && layout.viewport.w*layout.viewport.h >= 131072) ||
            app.doc.live.scene.world.weather.enabled || app.doc.live.scene.world.post.enabled) { work = 128; }
        if opening { os_console(utf8_bytes("AK startup: preparing frame jobs\n"),false); }
        if (!app.tex.open && !app.ui.open) || app.play.active { ak_jobs_prepare(&mut app.doc.library.workers,app.workers,ak_cut_work(app.play.active && app.play.game.arsenal.cutting,work)); }
        let started: U64 = ak_prof_start(&app.perf);
        if started != 0 || target.frame.perf.serial != 0 {
            target.frame.perf = zero<AkPerfDraw>();
            target.frame.perf.serial = ak_prof_serial(&app.perf);
        }
        let mut poses: Buffer<AkStudioPose> = buffer<AkStudioPose>(0);
        if app.drag.changed && app.drag.id.index != 0 && len(&app.doc.live.scene.world.tree) != 0 {
            let ids: Buffer<AkEntityId> = ak_family_group(&app.doc.live.scene.world,app.drag.id);
            for i in 0..len(&ids) {
                let at: USize = cast<USize>(ids[i].index)-1;
                let e: &AkEntity = &app.doc.live.scene.world.entities[at];
                push(&mut poses,AkStudioPose(at,e.transform,e.position,e.bounds,e.components,e.family));
            }
            ak_tree_sync(&mut app.doc.live.scene.world);
        }
        target.region = zero<AkRect>();
        if opening { os_console(utf8_bytes("AK startup: drawing viewport\n"),false); }
        let ok: Bool = ak_cc_view(canvas,target,app,layout);
        if opening { os_console(utf8_bytes("AK startup: drawing panels\n"),false); }
        for i in 0..len(&poses) {
            let p: AkStudioPose = poses[i];
            let e: &mut AkEntity = &mut app.doc.live.scene.world.entities[p.at];
            e.transform = p.transform; e.position = p.position; e.bounds = p.bounds; e.components = p.components; e.family = p.family;
        }
        if !ok || layout.viewport.w < 150 || layout.viewport.h < 125 { return ok; }
        if layout.list.w != 0 {
            if app.files { ak_studio_assets(canvas,&*app,layout); }
            else { ak_studio_tree(canvas,&*app,layout); }
        }
        ak_studio_report(target,&mut app.desk);
        // Keep the reason visible on narrow windows too. Field hints, tooltips,
        // gameplay HUD and document errors retain their normal priority.
        if ak_view_fallback(&*target) && app.media.panel == 0 && !app.tex.open && !app.ui.open && !app.play.active &&
            app.field_ == 0 && app.pending == 0 && len(&app.doc.error) == 0 && len(&app.notice) == 0 {
            ak_rect(&mut canvas.frame,layout.status,0xff191c22);
            ak_studio_text(canvas,layout.status,&target.fallback,0xffff998b);
        }
        ak_shelf_draw(canvas,app,layout);
        ak_shell_draw(canvas,layout,&*app);
        let tex_tab: AkRect = ak_tex_tab(layout);
        if tex_tab.w > 0 { ak_ui_button(canvas,tex_tab,"TEXGEN",app.tex.open,!app.play.active); }
        let plant: AkRect = ak_studio_tab(layout);
        if plant.w > 0 { ak_ui_button(canvas,plant,"TreeGen",app.studio != zero<RawFnPtr>(),!app.play.active); }
        let snap: AkRect = ak_snap_box(layout);
        if snap.w > 0 && app.desk.menu == 0 {
            if app.field_ == 930 { ak_ui_field(canvas,snap,&*app); }
            else {
                let mut value: Buffer<U8> = ak_property_decimal(cast<F64>(ak_grid_step(app.view)),true);
                ak_text_append(&mut value,utf8_bytes(" m"));
                let mut bg: U32 = 0xff343b46;
                if app.view.snap { bg = 0xff2a588e; }
                ak_chrome_box(canvas,snap,bg);
                ak_ink_center(canvas,snap,slice(&value,0,len(&value)),15,0xffeeeeff);
            }
        }
        if target.mode != 0 && layout.width >= 1200 && app.desk.menu == 0 && app.media.panel == 0 && (!app.ui.open || app.play.active) {
            let mut tint: U32 = 0xffb5c3d6;
            if target.active && !target.gpu.software { tint = 0xff7adbc5; }
            else if ak_view_fallback(&*target) { tint = 0xffff998b; }
            else if target.active || ak_view_starting(&*target) || target.scaled { tint = 0xffffc578; }
            ak_ink(canvas,AkRect(406,32,110,27),ak_studio_backend(&*target),tint);
        }
        if app.drop.active { ak_studio_hint(canvas,&*app,layout); }
        if app.project_panel { ak_studio_project_draw(canvas,&*app,layout); }
        if app.field_ >= 270 && app.field_ <= 281 {
            let box_: AkRect = ak_studio_box(layout);
            let y: I32 = layout.height/2-57;
            ak_rect(&mut canvas.frame,AkRect(box_.x-4,y-4,box_.w+8,122),0xff0a131b);
            ak_rect(&mut canvas.frame,AkRect(box_.x,y,box_.w,114),0xff243547);
            ak_label(canvas,AkRect(box_.x+16,y+2,box_.w-32,34),ak_editor_input_title(app.field_),0xffa8f4e0);
            ak_ui_field(canvas,AkRect(box_.x+12,y+38,box_.w-24,33),&*app);
            ak_label(canvas,AkRect(box_.x+16,y+75,box_.w-32,31),"Enter   Confirm          Esc   Cancel",0xffb9c9dd);
        }
        if started != 0 {
            let mut cursor: U64 = started;
            let d: &AkPerfDraw = &target.frame.perf;
            for i in 0..d.used {
                if d.starts[i] > cursor { ak_prof_cpu(&mut app.perf,11,cursor,d.starts[i]-cursor); }
                cursor = d.starts[i]+d.ns[i];
            }
            ak_prof_draw(&mut app.perf,d);
            app.perf.current.prep.selection = app.doc.live.selected.index;
            app.perf.current.prep.play = app.play.active;
            app.perf.current.prep.view = 1;
            if app.desk.game { app.perf.current.prep.view = 2; }
            ak_prof_end(&mut app.perf,11,cursor);
            if !ak_view_direct(&*target) { ak_prof_commit(&mut app.perf,2); }
        }
        if app.perf.visible && app.field_ == 0 && !app.project_panel && !app.tex.open {
            let vp: AkRect = layout.viewport;
            ak_prof_overlay(&mut app.meter,&app.perf,cast<USize>(vp.w),cast<USize>(vp.h));
            ak_ui_compose(&mut canvas.frame,&app.meter.layer,vp.x,vp.y);
            if vp.w >= 324 && vp.h >= 292 {
                ak_label(canvas,AkRect(vp.x+vp.w-212,vp.y+261,201,23),"F9   Capture Vulkan 720p",0xff99dbff);
            }
        }
        if app.field_ == 36 { ak_palette_draw(canvas,layout,&*app); }
        if app.desk.menu != 0 { ak_menu_draw(canvas,layout,&*app); }
        if app.graphics.open { ak_gfx_draw(canvas,layout,&*app,&*target); }
        if app.grade.open { ak_cc_draw(canvas,layout,app); }
        if app.browser.info { ak_card_info_draw(canvas,layout,&*app); }
        if app.importer.open { ak_import_draw(canvas,layout,&app.importer); }
        return true;
    }
}
