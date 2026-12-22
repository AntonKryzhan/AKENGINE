module ak.editor.studio
import ak.editor.graphics_panel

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
        let name: Buffer<U8> = ak_browser_path(&app.manifest,key);
        let path: Slice<U8> = slice(&name,0,len(&name));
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
            if app.terrain.page == 1 {
                for i in 0..8 {
                    if ak_rect_hit(ak_layer_rect(vp,i),x,y) { return ak_land_import(app,drag.key,i+4); }
                }
                for i in 0..4 {
                    if ak_rect_hit(ak_land_row(vp,i/2,i%2,2),x,y) { return ak_land_import(app,drag.key,i); }
                }
            }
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
        if !drag.active {
            if drag.kind == 2 && ak_ecs_row(&app.doc.live.scene.world,drag.id) != 0 && ak_desk_click(app,cast<USize>(drag.id.index)) {
                return ak_editor_command(app,12,utf8_bytes(""),true);
            }
            if drag.kind == 1 && ak_rect_hit(layout.contents,drag.origin_x,drag.origin_y) && ak_desk_click(app,100000000+drag.key) {
                let name: Buffer<U8> = ak_browser_path(&app.manifest,drag.key);
                let path: Slice<U8> = slice(&name,0,len(&name));
                if ak_tree_path(path) { return ak_stage_open(app,path); }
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

    fn ak_studio_project_click(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32) -> Unit {
        let box_: AkRect = ak_studio_box(layout);
        if !ak_rect_hit(box_,x,y) { app.project_panel = false; return; }
        if ak_rect_hit(AkRect(box_.x+box_.w-126,box_.y+70,112,26),x,y) {
            ak_editor_command(app,90,utf8_bytes(""),true); return;
        }
        let levels: AkRect = ak_studio_levels(box_);
        let count: USize = ak_panel_capacity(levels);
        let first: USize = (app.project_row/count)*count;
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
            else if i == 16 { ak_editor_project_action(app,utf8_bytes("build"),utf8_bytes("")); }
            else if i == 17 && ak_editor_project_action(app,utf8_bytes("publish"),utf8_bytes("")) { app.project_panel = false; }
            return;
        }
    }

    fn ak_studio_press(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32, button: U32) -> Bool {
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
        for i in 0..3 {
            if ak_rect_hit(ak_studio_cell(layout.tools,i),x,y) {
                ak_editor_reset_message(app);
                if app.files {
                    if app.browser.browse {
                        app.browser.browse = false;
                        if i == 0 { ak_browser_enter(&mut app.browser,&app.manifest,0); }
                        if i == 1 { ak_editor_begin_text(app,279); }
                    } else if i == 0 { app.browser.kind = (app.browser.kind+1)%13; }
                    else if i == 1 { app.browser.sort = (app.browser.sort+1)%4; ak_browser_order(&mut app.browser,&app.manifest); }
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
            else { ak_label(canvas,AkRect(r.x+8,r.y+43,r.w-16,21),"Drag to parent or Root",0xff859cb5); }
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
            if at == current { ak_label(canvas,AkRect(x+w-56,top,51,28),"Open",0xffc8b6ff); }
        }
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
        for i in 0..8 { ak_ui_button(c,ak_cc_control(r,8+i),spaces[i],g.space==i,true); }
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
        if g.before { caption = "Before   /   SDR"; }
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
        let count: USize = g.samples;
        if count != 0 {
            ak_text_unsigned(&mut line,cast<U64>(g.black*100/count)); ak_text_append(&mut line,utf8_bytes("%      Highlights clipped  "));
            ak_text_unsigned(&mut line,cast<U64>(g.white*100/count)); ak_text_append(&mut line,utf8_bytes("%"));
        }
        ak_ui_text(c,AkRect(r.x+14,r.y+475,740,26),slice(&line,0,len(&line)),13,0xff98adbf);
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
        let ok: Bool = ak_workspace_draw(canvas,target,app,layout);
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
        ak_shelf_draw(canvas,app,layout);
        ak_shell_draw(canvas,layout,&*app);
        let tex_tab: AkRect = ak_tex_tab(layout);
        if tex_tab.w > 0 { ak_ui_button(canvas,tex_tab,"TEXGEN",app.tex.open,!app.play.active); }
        if target.gpu.disabled && target.reported != 2 {
            let mut reason: Buffer<U8> = ak_text_copy(utf8_bytes("CPU fallback. Vulkan viewport unavailable at "));
            ak_text_append(&mut reason,utf8_bytes(target.gpu.failure.operation));
            ak_text_append(&mut reason,utf8_bytes(" ("));
            ak_text_signed(&mut reason,cast<I64>(target.gpu.failure.result));
            push(&mut reason,U8(41));
            ak_desk_note(&mut app.desk,slice(&reason,0,len(&reason)),true);
            target.reported = 2;
        } else if target.active && target.reported == 0 {
            let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("Vulkan viewport on "));
            for i in 0..256 {
                if target.gpu.adapter[i] == 0 { break; }
                push(&mut name,target.gpu.adapter[i]);
            }
            ak_desk_note(&mut app.desk,slice(&name,0,len(&name)),false);
            target.reported = 1;
        }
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
            let mut backend: Utf8 = "CPU";
            let mut tint: U32 = 0xffb5c3d6;
            if target.active {
                backend = "Vulkan GPU"; tint = 0xff7adbc5;
                if ak_view_direct(&*target) { backend = "Vulkan Direct"; }
                if target.gpu.software { backend = "Vulkan CPU"; tint = 0xffffc578; }
            } else if ak_view_starting(&*target) { backend = "Vulkan starting"; tint = 0xffffc578; }
            else if target.scaled { backend = "CPU preview"; tint = 0xffffc578; }
            else if target.gpu.disabled { backend = "CPU fallback"; tint = 0xffffc578; }
            ak_ink(canvas,AkRect(406,32,110,27),backend,tint);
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
        return true;
    }
}
