module ak.editor.shell
import ak.editor.shelf

native {
    fn ak_menu_entry(menu: USize, index: USize) -> U32 {
        if menu == 19 {
            if index == 0 { return 4; }
            return 204+cast<U32>(index);
        }
        if menu == 9 && (index == 0 || index >= 16) {
            if index == 0 { return 21; }
            if index == 21 { return 204; }
            return 198+cast<U32>(index-16);
        }
        let map_: Array<U32,304> = array<Array<U32,304>>(
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
            11,37,36,38,6,29,7,30,31,35,62,0,0,0,0,0,
            14,9,10,94,92,93,11,5,17,91,69,70,68,88,90,0,
            11,1,2,3,4,33,34,39,40,64,65,196,0,0,0,0,
            15,42,18,19,20,86,14,43,300,32,12,25,26,27,28,13,
            15,46,47,48,49,50,51,52,53,54,55,56,41,62,90,180,
            6,59,60,45,61,82,83,0,0,0,0,0,0,0,0,0,
            14,12,17,94,92,93,11,64,65,69,70,68,5,1,2,0,
            3,68,69,70,0,0,0,0,0,0,0,0,0,0,0,0,
            15,71,72,73,74,76,75,191,188,189,190,192,193,194,195,197,
            14,100,101,102,103,104,105,106,107,108,109,110,111,112,113,0,
            4,120,121,122,123,0,0,0,0,0,0,0,0,0,0,0,
            11,130,131,132,133,134,135,136,137,138,139,140,0,0,0,0,
            3,150,151,152,0,0,0,0,0,0,0,0,0,0,0,0,
            3,160,161,162,0,0,0,0,0,0,0,0,0,0,0,0,
            8,1,2,3,4,33,34,39,40,0,0,0,0,0,0,0,
            5,170,171,172,173,174,0,0,0,0,0,0,0,0,0,0,
            8,181,182,183,184,185,186,187,203,0,0,0,0,0,0,0,
            15,44,301,302,303,304,305,306,307,308,32,309,310,311,312,313);
        return map_[menu*16+index];
    }

    fn ak_menu_count(menu: USize) -> USize { return cast<USize>(ak_menu_entry(menu,0)); }

    fn ak_menu_title(id: U32) -> Utf8 {
        if id < 95 { return ak_palette_title(id); }
        if id >= 300 && id <= 313 {
            let names: Array<Utf8,14> = array<Array<Utf8,14>>("Gizmos...","Particles","Cameras","Lights",
                "Audio sources","Decals","Empty objects","Mesh centers","Sprites","Transform handles",
                "Scene compass","Emission guides","Enable all","Reset defaults");
            return names[cast<USize>(id)-300];
        }
        if id == 203 { return "TreeGen Studio"; }
        if id == 204 { return ak_section(18); }
        if id >= 205 && id <= 208 { return ak_region_name(id-204,true); }
        if id == 187 { return "TEXGEN"; }
        if id == 197 { return "Physics Queries..."; }
        if id == 201 { return "Create prefab variant"; }
        if id == 202 { return "Sync linked prefabs"; }
        if id == 198 { return "Sprite"; }
        if id == 199 { return "Animation"; }
        if id == 200 { return "Rect Transform"; }
        if id >= 188 && id <= 196 {
            let titles: Array<Utf8,9> = array<Array<Utf8,9>>("Health","Weapon","Object Pool","Scripts...","Particles","Material","World cell","Bounds","Instantiate prefab...");
            return titles[cast<USize>(id)-188];
        }
        if id < 120 { return ak_browser_label(id-100); }
        if id < 130 {
            let b: Array<Utf8,4> = array<Array<Utf8,4>>("none","static","kinematic","dynamic");
            return b[cast<USize>(id)-120];
        }
        if id < 150 {
            let a: Array<Utf8,11> = array<Array<Utf8,11>>("none","spin","patrol","player","pickup","gate","goal","hazard","follow","seek","checkpoint");
            return a[cast<USize>(id)-130];
        }
        if id < 160 { return ak_property_light(id-150); }
        if id < 170 {
            let v: Array<Utf8,3> = array<Array<Utf8,3>>("none","player","npc"); return v[cast<USize>(id)-160];
        }
        if id >= 180 {
            let scenes: Array<Utf8,7> = array<Array<Utf8,7>>("Scene tools    >","Landscape","Sky","Post FX","Scripts","Material","Shader Graph");
            return scenes[cast<USize>(id)-180];
        }
        let shapes: Array<Utf8,5> = array<Array<Utf8,5>>("none","box","sphere","capsule","aabb");
        return shapes[cast<USize>(id)-170];
    }

    fn ak_menu_active(app: &AkEditor, id: U32) -> Bool {
        if id >= 205 && id <= 208 && ak_command_enabled(&app.doc,17) {
            return (app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].region.mode & ~U32(8)) == id-204;
        }
        if id >= 46 && id <= 53 && app.tex.open { return false; }
        if id >= 100 && id <= 113 { return app.browser.kind == id-100; }
        if id >= 301 && id <= 311 { return ak_gizmo_visible(&app.desk,id-301); }
        if id == 187 { return app.tex.open; }
        if id == 181 { return app.land.open; }
        if id == 182 || id == 183 { return app.sky_panel && app.sky_page == cast<USize>(id)-182; }
        if id == 184 { return app.play.panel; }
        if id == 185 { return app.material_panel && ak_mat_visible(app); }
        if id == 186 { return app.graph.open && ak_mat_visible(app); }
        if id == 32 { return app.colliders; }
        if id == 41 { return app.perf.visible; }
        if id == 42 { return app.desk.hand; }
        if id == 43 { return !app.desk.no_grid; }
        if id == 44 { return !app.desk.no_gizmos; }
        if id == 45 { return app.desk.dock.maximized; }
        if id == 46 || id == 47 {
            let game: Bool = app.desk.game;
            return app.media.panel == 0 && (!app.ui.open || app.play.active) && (game == (id == 47));
        }
        if id == 48 { return !app.play.active && app.ui.open; }
        if id >= 49 && id <= 53 { return app.media.panel == id-48; }
        if id >= 54 && id <= 56 { return !app.desk.dock.hidden && app.desk.dock.tab == id-54; }
        if id == 61 { return app.desk.dock.hidden; }
        if id == 86 { return app.view.local; }
        if id == 87 { return app.view.ortho; }
        if id == 90 { return app.graphics.open; }
        if id >= 18 && id <= 20 { return !app.desk.hand && app.view.tool == id; }
        return id <= 29 && ak_tool_active(app,cast<USize>(id));
    }

    fn ak_menu_open(app: &mut AkEditor, menu: USize, x: I32, y: I32) -> Unit {
        app.desk.menu = menu; app.desk.item = 0; app.desk.x = x; app.desk.y = y;
    }

    fn ak_menu_line(r: AkWorkspace, menu: USize) -> I32 {
        return ak_desk_clamp((r.height-42)/cast<I32>(ak_menu_count(menu)),14,26);
    }

    fn ak_menu_rect(r: AkWorkspace, d: &AkDesk) -> AkRect {
        let h: I32 = ak_menu_line(r,d.menu)*cast<I32>(ak_menu_count(d.menu))+10;
        let mut w: I32 = 284;
        if d.menu >= 9 && d.menu != 15 { w = 212; }
        return AkRect(ak_desk_clamp(d.x,3,r.width-w-3),ak_desk_clamp(d.y,28,r.height-h-3),w,h);
    }

    fn ak_module_available(app: &AkEditor, id: U32) -> Bool {
        if app.play.active { return false; }
        if id == 196 { return true; }
        if !ak_command_enabled(&app.doc,17) { return false; }
        let item: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        if id == 201 { return !app.stage.active && len(&item.prefab) != 0; }
        if id == 202 { return !app.stage.active; }
        if id >= 205 && id <= 208 { return item.region.mode != 0 && (id == 208 || item.life.profile.capacity == 0); }
        if item.widget.kind != 0 { return false; }
        if id == 204 { return item.region.mode == 0 && (item.components & U32(1)) != 0 && item.family.detail == 0; }
        if id == 198 {
            return item.terrain.cells == 0 && item.emitter.mode == 0 && !item.surface.enabled &&
                ((item.components & U32(16)) == 0 || ((item.components & U32(64)) == 0 && ak_edit_equal(&item.mesh.mesh,utf8_bytes("builtin:plane"))));
        }
        if id == 199 { return (item.modules & U32(262144)) != 0 && (item.components & U32(16)) != 0; }
        if id == 200 { return (item.components & U32(92)) == 0 && item.family.children == 0 && item.family.parent.index == 0; }
        if id == 188 { return item.health.maximum == 0.0; }
        if id == 189 { return item.weapon.magazine == 0; }
        if id == 190 { return item.life.profile.capacity == 0 && ak_pool_allowed(&app.doc.live.scene,app.doc.live.selected); }
        if id == 191 || id == 197 { return true; }
        if id == 192 { return item.emitter.mode == 0 && (item.components & U32(16)) != 0; }
        if id == 193 { return !item.surface.enabled && (item.components & U32(80)) == 16; }
        if id == 194 { return (item.modules & U32(2048)) == 0; }
        if id == 195 { return (item.modules & U32(4096)) == 0 && (item.components & U32(32)) != 0; }
        return false;
    }

    fn ak_module_add(app: &mut AkEditor, id: U32) -> Unit {
        let target: AkEntityId = app.doc.live.selected;
        app.inspector = 0; app.desk.groups = 0; resize(&mut app.desk.properties,0);
        if id == 202 { ak_link_refresh(&mut app.doc); return; }
        if id == 201 && ak_module_available(&*app,id) {
            let mut name: Buffer<U8> = ak_edit_copy(&app.doc.live.scene.world.entities[cast<USize>(target.index)-1].name);
            ak_text_append(&mut name,utf8_bytes("_Variant"));
            let path: Buffer<U8> = ak_prefab_unique(&*app,slice(&name,0,len(&name)));
            if ak_prefab_publish(&mut app.doc,slice(&path,0,len(&path)),false,true) {
                app.scanned = false; app.desk.attempted = false;
                app.notice = ak_text_copy(utf8_bytes("Variant created  /  ")); ak_text_append(&mut app.notice,slice(&path,0,len(&path)));
            }
            return;
        }
        if id >= 198 && id <= 200 {
            if !ak_module_available(&*app,id) { return; }
            let mut next: AkEditState = ak_edit_branch(&app.doc.live);
            {
            let e: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(target.index)-1];
            if id == 198 {
                if (e.components & U32(16)) == 0 {
                    ak_ecs_set_mesh(e,AkEntityMesh(ak_text_copy(utf8_bytes("builtin:plane")),ak_text_copy(utf8_bytes("builtin:default"))));
                }
                if !ak_ecs_set_sprite(e,ak_sprite_default()) { return; }
            } else if id == 199 { e.modules = e.modules & ~U32(262272); }
            else { e.widget = ak_widget_default(1); next.scene.world.ui_revision = next.scene.world.ui_revision+1; }
            }
            if ak_edit_apply(&mut app.doc,move next,id != 199,false) && id == 200 { ak_desk_action(app,48); }
            return;
        }
        if id == 196 { ak_editor_dialog(app,2820); return; }
        if id == 204 && ak_module_available(&*app,id) {
            let mut mode: U32 = 3;
            if app.doc.live.scene.world.entities[cast<USize>(target.index)-1].life.profile.capacity != 0 { mode = 4; }
            else if len(&app.doc.live.scene.world.regions) >= 32 { mode = 11; }
            if !ak_edit_region(&mut app.doc,ak_region_default(mode)) { return; }
            app.play.panel = false;
            let fields: AkPanelRows = ak_panel_rows(&*app);
            for j in 0..len(&fields.fields) { if fields.fields[j] == 918 { app.inspector = j; break; } }
            if mode == 11 { app.notice = ak_text_copy(utf8_bytes("32 active anchors. Added disabled World Region.")); }
            return;
        }
        if (id == 188 && ak_editor_health_preset(app,0)) || (id == 189 && ak_editor_weapon_write(app,ak_weapon_default(0))) {
            app.play.panel = false;
            let fields: AkPanelRows = ak_panel_rows(&*app);
            for j in 0..len(&fields.fields) { if fields.fields[j] == 914+cast<USize>(id)-188 { app.inspector = j; break; } }
        }
        if id == 190 && ak_editor_pool_set(app,target,ak_pool_preset(2)) { ak_module_open(app,16); }
        if id == 191 { ak_module_open(app,17); }
        if id == 197 { app.play.panel = false; ak_editor_script_panel(app,true); }
        if id == 192 { ak_edit_property(&mut app.doc,81,utf8_bytes("stream")); }
        if id == 193 { ak_edit_property(&mut app.doc,102,utf8_bytes("custom")); }
        if id == 194 { ak_module_change(app,11,false); }
        if id == 195 { ak_module_change(app,12,false); }
    }

    fn ak_menu_draw(c: &mut AkCanvas, r: AkWorkspace, app: &AkEditor) -> Unit {
        let d: &AkDesk = &app.desk;
        let box_: AkRect = ak_menu_rect(r,d);
        let step: I32 = ak_menu_line(r,d.menu);
        ak_chrome_box(c,AkRect(box_.x-2,box_.y-1,box_.w+4,box_.h+4),0xff101218);
        ak_chrome_box(c,box_,0xff2c323b);
        for i in 0..ak_menu_count(d.menu) {
            let id: U32 = ak_menu_entry(d.menu,i+1);
            let y: I32 = box_.y+5+cast<I32>(i)*step;
            let mut enabled: Bool = (id < 95 && ak_desk_enabled(app,id)) ||
                (id >= 100 && !app.play.active && (id < 185 || id == 187 || ak_mat_visible(app)));
            if id >= 300 { enabled = true; }
            else if id == 203 { enabled = !app.play.active; }
            else if id >= 188 { enabled = ak_module_available(app,id); }
            let mut color: U32 = 0xffe3e8f1; let mut key: U32 = 0xffa4afbf;
            if !enabled { color = 0xff7c8697; key = color; }
            else if id == 5 || id == 0 { color = 0xffffa697; }
            if d.item == i && enabled {
                ak_chrome_box(c,AkRect(box_.x+5,y,box_.w-10,step),0xff2f6099);
                color = 0xffffffff; key = 0xffdae8ff;
            }
            if d.menu == 18 && id < 312 {
                let mut live: Bool = ak_menu_active(app,id);
                if id == 32 && d.no_gizmos { live = false; }
                let mut bg: U32 = 0xff171d25;
                if live { bg = 0xff356ead; }
                ak_chrome_box(c,AkRect(box_.x+10,y+(step-14)/2,14,14),bg);
                if live { ak_symbol(c,box_.x+9,y+(step-16)/2,104,0xffedf8ff); }
                if id == 44 || id == 311 { ak_rect(&mut c.frame,AkRect(box_.x+6,y+step-1,box_.w-12,1),0xff48505b); }
            } else if ak_menu_active(app,id) { ak_symbol(c,box_.x+9,y+(step-16)/2,104,0xff87c5ff); }
            let mut space: I32 = box_.w-116;
            if id >= 100 || d.menu == 9 || d.menu == 18 { space = box_.w-40; }
            ak_ink(c,AkRect(box_.x+32,y,space,step),ak_menu_title(id),color);
            if d.menu == 18 && id == 32 { ak_ui_text(c,AkRect(box_.x+box_.w-32,y,28,step),utf8_bytes(ak_palette_shortcut(id)),13,key); }
            else if id < 95 && d.menu != 18 { ak_ui_text(c,AkRect(box_.x+box_.w-93,y,88,step),utf8_bytes(ak_palette_shortcut(id)),13,key); }
        }
    }

    fn ak_scene_tool(app: &mut AkEditor, r: AkWorkspace, id: U32) -> Unit {
        if id == 180 { ak_menu_open(app,17,r.menus[4].x,28); return; }
        if id == 187 {
            if r.viewport.w < 630 || r.viewport.h < 340 { app.desk.dock.maximized = true; }
            ak_tex_begin(&mut app.tex); return;
        }
        if id >= 185 && !ak_mat_visible(&*app) { return; }
        app.tex.open = false;
        let widths: Array<I32,6> = array<Array<I32,6>>(360,395,395,388,322,490);
        let heights: Array<I32,6> = array<Array<I32,6>>(365,418,418,490,468,468);
        let i: USize = cast<USize>(id)-181;
        let mut vp: AkRect = r.viewport;
        let expand: Bool = vp.w < widths[i] || vp.h < heights[i];
        if expand {
            let mut dock: AkDock = app.desk.dock;
            dock.maximized = true;
            let full: AkWorkspace = ak_workspace_for(r.width,r.height,dock);
            vp = full.viewport;
            if vp.w < widths[i] || vp.h < heights[i] {
                ak_edit_fail(&mut app.doc,"Enlarge the editor window for this panel",utf8_bytes(ak_menu_title(id)),0);
                return;
            }
            app.desk.dock = dock;
        }
        let show: Bool = expand || app.ui.open || app.media.panel != 0 || app.desk.game || !ak_menu_active(&*app,id);
        ak_editor_media_panel(app,0); app.desk.game = false;
        app.sky_panel = false; app.play.panel = false; app.graph.open = false; app.land.open = false; app.material_panel = false;
        app.land.brush = 0;
        if !show { return; }
        if id == 181 { app.land = AkLandTools(true,0,3.0,0.7); }
        if id == 182 || id == 183 { app.sky_panel = true; app.sky_page = i-1; }
        if id == 184 { app.play.panel = true; app.query.open = false; app.pools.open = false; app.play.physics_panel.open = false; app.health.open = false; app.arms.open = false; }
        if id == 185 { app.material_panel = true; app.material_map = 0; }
        if id == 186 { app.graph.open = true; }
    }

    fn ak_menu_run(app: &mut AkEditor, r: AkWorkspace) -> Unit {
        let menu: USize = app.desk.menu;
        if menu == 0 || app.desk.item >= ak_menu_count(menu) { app.desk.menu = 0; return; }
        let id: U32 = ak_menu_entry(menu,app.desk.item+1);
        if id == 300 {
            app.desk.menu = 18; app.desk.item = 0;
            return;
        }
        if menu == 18 {
            // Keep the list open for multiple changes. A hidden layer can be re-enabled in one click.
            if id == 44 { ak_desk_action(app,44); }
            else if id == 32 {
                if app.desk.no_gizmos { app.colliders = true; }
                else { ak_editor_command(app,32,utf8_bytes(""),true); }
                app.desk.no_gizmos = false;
            } else if id >= 301 && id <= 311 {
                let hidden: Bool = app.desk.no_gizmos;
                app.desk.no_gizmos = false;
                if !hidden || !ak_gizmo_visible(&app.desk,id-301) {
                    app.desk.gizmo_flags = app.desk.gizmo_flags ^ (U32(1) << (id-301));
                }
            } else if id == 312 || id == 313 {
                app.desk.gizmo_flags = 0; app.desk.no_gizmos = false; app.colliders = id == 312;
                if id == 312 { app.desk.gizmo_flags = 192; }
            }
            return;
        }
        app.desk.menu = 0; app.desk.hover = 0;
        if id < 95 {
            if id >= 46 && id <= 53 { app.tex.open = false; }
            if ak_desk_enabled(&*app,id) { ak_editor_command(app,id,utf8_bytes(""),true); }
            return;
        }
        if app.play.active { return; }
        if id < 120 { app.browser.kind = id-100; app.hierarchy = 0; app.desk.line = 0; return; }
        ak_editor_reset_message(app);
        if id == 203 { ak_treegen_selected(app); return; }
        if id >= 205 && id <= 208 {
            if ak_module_available(&*app,id) { ak_edit_property(&mut app.doc,820,utf8_bytes(ak_region_name(id-204,false))); }
            return;
        }
        if id >= 188 {
            if ak_module_available(&*app,id) { ak_module_add(app,id); }
            return;
        }
        if id >= 180 { ak_scene_tool(app,r,id); return; }
        let value: Slice<U8> = utf8_bytes(ak_menu_title(id));
        if id < 130 { ak_body_edit(&mut app.doc,37,value); }
        else if id < 150 { ak_edit_property(&mut app.doc,69,value); }
        else if id < 160 { ak_edit_property(&mut app.doc,18,value); }
        else if id < 170 { ak_body_edit(&mut app.doc,132,value); }
        else { ak_body_edit(&mut app.doc,38,value); }
    }

    fn ak_menu_hit(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, press: Bool) -> Bool {
        let menu: USize = app.desk.menu;
        if menu == 0 { return false; }
        for i in 0..6 {
            if ak_rect_hit(r.menus[i],x,y) && (press || menu <= 6) {
                if press && menu == i+1 { app.desk.menu = 0; }
                else { ak_menu_open(app,i+1,r.menus[i].x,28); }
                return true;
            }
        }
        let box_: AkRect = ak_menu_rect(r,&app.desk);
        let before: USize = app.desk.item;
        if ak_rect_hit(box_,x,y) && y >= box_.y+5 && y < box_.y+box_.h-5 {
            app.desk.item = cast<USize>((y-box_.y-5)/ak_menu_line(r,menu));
            if press { ak_menu_run(app,r); }
        } else if press { app.desk.menu = 0; }
        return press || app.desk.item != before;
    }

    fn ak_tree_navigate(app: &mut AkEditor, key: U64) -> Unit {
        let rows: AkPanelRows = ak_panel_rows(&*app);
        let count: USize = len(&rows.entries);
        if count == 0 { return; }
        let current: AkEntityId = app.doc.live.selected;
        let mut at: USize = count;
        for i in 0..count {
            if app.doc.live.scene.world.order[rows.entries[i]] == current.index { at = i; break; }
        }
        if at == count { at = 0; if key == 0x1ff52 { at = count-1; } }
        else if key == 0x1ff52 { if at == 0 { return; } at = at-1; }
        else if key == 0x1ff54 { if at+1 == count { return; } at = at+1; }
        else {
            if len(&app.filter) != 0 { return; }
            let id: USize = cast<USize>(current.index);
            let family: AkFamily = app.doc.live.scene.world.entities[id-1].family;
            let left: Bool = key == 0x1ff51;
            if ak_tree_children(family) != 0 && ak_family_folded(&*app,current.index) != left {
                if id >= len(&app.folded) { resize(&mut app.folded,len(&app.doc.live.scene.world.entities)+1); }
                if left { app.folded[id] = current; } else { app.folded[id] = zero<AkEntityId>(); }
                return;
            }
            if left {
                if ak_ecs_row(&app.doc.live.scene.world,family.parent) != 0 { ak_editor_select(app,family.parent); }
                return;
            }
            if ak_tree_children(family) == 0 || at+1 >= count { return; }
            at = at+1;
        }
        let next: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,rows.entries[at]);
        ak_editor_select(app,next);
    }

    fn ak_shell_key(app: &mut AkEditor, r: AkWorkspace, event: &Array<U64,4>) -> Bool {
        if app.browser.info || app.grade.open || app.importer.open { return ak_editor_key(app,event); }
        if app.tex.open && app.tex.tab == 2 && !app.play.active && !app.graphics.open && !app.project_panel &&
            app.field_ == 0 && app.desk.menu == 0 && ak_tex_browser_key(app,r.viewport,event) { return true; }
        if app.tex.open && ak_tex_number_key(&mut app.tex,event) { return true; }
        if ak_nodes_key(app,r.viewport,event) { return true; }
        if app.tex.open && !app.play.active && !app.graphics.open && !app.project_panel && app.field_ == 0 && app.desk.menu == 0 {
            if event[0] == 13 || (event[0] == 12 && event[1] == 0) { app.tex.drag = 0; app.tex.grip = 0; }
            if event[0] == 10 && event[2] == 0 {
                let mods: U32 = ak_input_modifiers(&app.input);
                if (mods&1) == 0 && ak_tex_search(&mut app.tex,event[1]) { return true; }
                if event[1] == 0x1ff1b || event[1] == 0x1ffff || ((mods&1) != 0 &&
                    (event[1] == ak_input_ascii("s") || event[1] == ak_input_ascii("o") || event[1] == ak_input_ascii("z") ||
                     event[1] == ak_input_ascii("c") || event[1] == ak_input_ascii("x") || event[1] == ak_input_ascii("v") ||
                     event[1] == ak_input_ascii("d") || event[1] == ak_input_ascii("y"))) {
                    if !ak_tex_key(&mut app.tex,event[1],(mods&1)!=0,(mods&2)!=0,app.native_window) {
                        app.notice = ak_text_copy(utf8_bytes("TEXGEN command unavailable"));
                    } else if (mods&1) != 0 && event[1] == ak_input_ascii("s") && !app.tex.dirty {
                        app.scanned = false; app.desk.attempted = false;
                    }
                    return true;
                }
            }
        }
        if app.graphics.open || app.terrain.drag != 0 || app.number.field_ != 0 { return ak_editor_key(app,event); }
        let menu: USize = app.desk.menu;
        if app.scroll.target != 0 && (event[0] == 13 || (event[0] == 12 && event[1] == 0) || (event[0] == 10 && event[1] == 0x1ff1b)) {
            app.scroll = zero<AkScrollDrag>();
        }
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) {
            if app.desk.split != 0 { app.desk.dock = app.desk.before; }
            app.desk.split = 0; app.desk.menu = 0; app.desk.hover = 0;
        }
        if app.desk.split != 0 {
            if event[0] == 10 && event[1] == 0x1ff1b { app.desk.dock = app.desk.before; app.desk.split = 0; }
            return true;
        }
        if app.desk.menu == 0 {
            if event[0] == 10 && event[1] >= 0x1ff51 && event[1] <= 0x1ff54 && (!app.play.active || !app.desk.game) && !app.files &&
                app.field_ == 0 && !app.project_panel && !app.perf.visible && !app.ui.open && app.media.panel == 0 &&
                app.drag.button == 0 && app.drop.kind == 0 && app.pending == 0 && !app.input.unfocused && r.list.w > 0 &&
                !ak_input_key(&app.input,0x1ffe9).down && !ak_input_key(&app.input,0x1ffea).down && ak_input_modifiers(&app.input) == 0 {
                ak_tree_navigate(app,event[1]); return true;
            }
            if event[0] == 10 && event[1] == 0x1ff09 && app.field_ >= 2 && app.field_ <= 10 {
                let mut next: USize = app.field_+1;
                if (ak_input_modifiers(&app.input) & 2) != 0 { next = app.field_-1; }
                if next > 10 { next = 2; } if next < 2 { next = 10; }
                if ak_editor_commit_text(app) { ak_editor_begin_text(app,next); }
                return true;
            }
            return ak_editor_key(app,event);
        }
        ak_input_event(&mut app.input,event); ak_input_finish(&mut app.input);
        if event[0] != 10 { return false; }
        let count: USize = ak_menu_count(menu);
        if event[1] == 0x1ff1b { app.desk.menu = 0; }
        else if event[1] == 0x1ff0d { ak_menu_run(app,r); }
        else if event[1] == 0x1ff52 { app.desk.item = (app.desk.item+count-1)%count; }
        else if event[1] == 0x1ff54 { app.desk.item = (app.desk.item+1)%count; }
        else if menu <= 6 && (event[1] == 0x1ff51 || event[1] == 0x1ff53) {
            let mut i: USize = menu%6;
            if event[1] == 0x1ff51 { i = (menu+4)%6; }
            ak_menu_open(app,i+1,r.menus[i].x,28);
        }
        return true;
    }

    fn ak_shell_hit(r: AkWorkspace, x: I32, y: I32) -> U32 {
        for i in 0..6 { if ak_rect_hit(r.menus[i],x,y) { return 200+cast<U32>(i); } }
        for i in 0..4 { if ak_rect_hit(r.play[i],x,y) { return 210+cast<U32>(i); } }
        for i in 0..3 { if ak_rect_hit(r.divide[i],x,y) { return 220+cast<U32>(i); } }
        for i in 0..91 { if ak_rect_hit(r.controls[i],x,y) { return cast<U32>(i); } }
        if ak_rect_hit(r.project,x,y) { return 62; }
        if ak_rect_hit(r.palette,x,y) { return 88; }
        return 0;
    }

    fn ak_shell_split(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, done: Bool) -> Unit {
        let split: U32 = app.desk.split;
        if split == 1 { app.desk.dock.left = ak_desk_clamp(x-app.desk.offset,172,r.width/3); }
        if split == 2 { app.desk.dock.right = ak_desk_clamp(r.width-x-5+app.desk.offset,238,r.width-r.list.w-240); }
        if split == 3 { app.desk.dock.bottom = ak_desk_clamp(r.height-29-y+app.desk.offset,122,r.height-368); }
        if done { app.desk.split = 0; app.desk.hover = 0; }
    }

    fn ak_shell_press(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, button: U32) -> Bool {
        if button == 1 && ak_rect_hit(ak_snap_box(r),x,y) {
            app.field_ = 930;
            app.text = ak_property_decimal(cast<F64>(ak_grid_step(app.view)),true);
            app.caret = AkCaret(len(&app.text),0);
            return true;
        }
        let hit: U32 = ak_shell_hit(r,x,y);
        if button == 1 && hit != 0 {
            if hit >= 220 {
                app.desk.split = hit-219;
                app.desk.before = app.desk.dock;
                let b: AkRect = r.divide[cast<USize>(hit)-220];
                app.desk.offset = x-b.x; if hit == 222 { app.desk.offset = y-b.y; }
            } else if hit >= 210 {
                if hit <= 211 || (app.play.active && (hit == 212 || app.play.ticks != 0)) {
                    ak_editor_play_control(app,cast<USize>(hit)-210);
                }
            } else if hit >= 200 { ak_menu_open(app,cast<USize>(hit)-199,r.menus[cast<USize>(hit)-200].x,28); }
            else if hit == 44 {
                let b: AkRect = r.controls[44];
                ak_menu_open(app,18,b.x+b.w-212,b.y+b.h+3);
            }
            else if ak_desk_enabled(&*app,hit) {
                if hit == 46 && ak_desk_click(app,200000000) { app.desk.dock.maximized = !app.desk.dock.maximized; }
                ak_editor_command(app,hit,utf8_bytes(""),true);
            }
            return true;
        }
        if ak_rect_hit(r.shelf,x,y) { if button == 1 { ak_shelf_press(app,r,x,y); } return true; }
        if app.play.active { return false; }
        if button == 3 && !app.files && ak_rect_hit(r.list,x,y) {
            let row: USize = cast<USize>((y-r.list.y)/29);
            let rows: AkPanelRows = ak_panel_rows(&*app);
            if row+app.hierarchy < len(&rows.entries) && row < ak_panel_capacity(r.list) {
                let id: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,rows.entries[row+app.hierarchy]);
                if !ak_selected(&app.selection,&app.doc.live,id.index) { ak_editor_select(app,id); }
                ak_menu_open(app,7,x,y);
            } else { ak_menu_open(app,15,x,y); }
            return true;
        }
        if button == 1 && !app.ui.open && app.media.panel == 0 {
            if ak_rect_hit(r.add,x,y) && ak_command_enabled(&app.doc,17) { ak_menu_open(app,9,x,y); return true; }
            if ak_rect_hit(r.inspect,x,y) {
                if x > r.inspect.x+r.inspect.w-22 { resize(&mut app.desk.properties,0); app.inspector = 0; }
                else { ak_editor_begin_text(app,701); }
                return true;
            }
        }
        if button == 1 && ak_rect_hit(r.search,x,y) && x > r.search.x+r.search.w-22 {
            resize(&mut app.filter,0); app.hierarchy = 0; return true;
        }
        return false;
    }

    fn ak_inspect_press(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, row: USize, f: USize) -> Bool {
        if f < 896 && !app.play.active && (ak_input_key(&app.input,0x1ffe9).down || ak_input_key(&app.input,0x1ffea).down) {
            if ak_link_revert_field(&mut app.doc,f) { app.notice = ak_text_copy(utf8_bytes("Field restored from prefab")); return true; }
        }
        if f >= 896 && f <= 899 { app.preview_revision = 0; return true; }
        if f >= 900 {
            let section: USize = f-900;
            if ak_module_header(section) {
                let edge: I32 = r.properties.x+r.properties.w-13-x;
                if edge <= 25 {
                    if !app.play.active {
                        if ak_module_change(app,section,true) { app.play.panel = false; app.inspector = 0; }
                    }
                    return true;
                }
                let mut n: I32 = 25;
                if ak_module_panel(section) {
                    n = 67;
                    if edge <= n || (section >= 16 && edge >= n+39) { ak_module_open(app,section); return true; }
                }
                if edge <= n+39 && ak_module_switch(section) { ak_module_change(app,section,false); return true; }
            }
            if section == 13 && !app.ui.open { ak_desk_action(app,48); return true; }
            if section == 1 && x >= r.properties.x+r.properties.w-53 { ak_menu_open(app,8,x,y); }
            else {
                if ak_inspect_filtering(&*app) { resize(&mut app.desk.properties,0); app.inspector = 0; }
                app.desk.groups = app.desk.groups ^ (U32(1) << cast<U32>(section));
            }
            return true;
        }
        if f >= 2 && f <= 10 {
            ak_transform_press(app,AkRect(r.properties.x,r.properties.y+cast<I32>(row)*29,r.properties.w-13,29),x,f);
            return true;
        }
        if f == 820 { ak_menu_open(app,19,x,y); return true; }
        if f == 37 || f == 69 || f == 18 || f == 132 || f == 38 {
            let mut k: USize = 11;
            if f == 69 { k = 12; } if f == 18 { k = 13; } if f == 132 { k = 14; } if f == 38 { k = 16; }
            ak_menu_open(app,k,x,y);
            return true;
        }
        return false;
    }
    fn ak_desk_toggle(c: &mut AkCanvas, r: AkRect, label: Utf8, icon: U32, hot: Bool, active: Bool, enabled: Bool) -> Unit {
        if r.w == 0 { return; }
        let mut bg: U32 = 0xff343b46; let mut fg: U32 = 0xffd9e0ed;
        if hot { bg = 0xff434d5c; }
        if active { bg = 0xff2a588e; fg = 0xffe6f4ff; }
        if !enabled { bg = 0xff2a2f38; fg = 0xff697486; }
        ak_chrome_box(c,r,bg);
        if icon != 0 {
            let mut dx: I32 = (r.w-16)/2;
            if len(utf8_bytes(label)) != 0 { dx = 7; }
            ak_symbol(c,r.x+dx,r.y+(r.h-16)/2,icon,fg);
            if len(utf8_bytes(label)) != 0 { ak_ink(c,AkRect(r.x+29,r.y,r.w-30,r.h),label,fg); }
        } else { ak_ink_center(c,r,utf8_bytes(label),15,fg); }
    }

    fn ak_shell_draw(c: &mut AkCanvas, r: AkWorkspace, app: &AkEditor) -> Unit {
        let w: I32 = r.width;
        let h: U32 = app.desk.hover;
        ak_rect(&mut c.frame,AkRect(0,0,w,28),0xff191c22);
        ak_rect(&mut c.frame,AkRect(0,28,w,35),0xff272c34);
        ak_rect(&mut c.frame,AkRect(0,63,w,1),0xff0f1217);
        ak_rect(&mut c.frame,AkRect(r.viewport.x,64,r.viewport.w,30),0xff1d2027);
        ak_chrome_box(c,AkRect(8,4,29,20),0xff3369ad);
        ak_ink_center(c,AkRect(8,4,29,20),utf8_bytes("AK"),15,0xffffffff);
        let menus: Array<Utf8,6> = array<Array<Utf8,6>>("File","Edit","GameObject","View","Window","Layout");
        for i in 0..6 {
            if h == cast<U32>(i)+200 || app.desk.menu == i+1 { ak_rect(&mut c.frame,r.menus[i],0xff353f4d); }
            ak_ink_center(c,r.menus[i],utf8_bytes(menus[i]),15,0xffd4dbe6);
        }
        if w > 916 {
            let mut title: Buffer<U8> = ak_edit_copy(&app.doc.live.scene.name);
            if ak_edit_dirty(&app.doc) { ak_text_append(&mut title,utf8_bytes("  *")); }
            ak_text_append(&mut title,utf8_bytes("    /    AK Engine"));
            ak_ink_center(c,AkRect(425,0,w-850,28),slice(&title,0,len(&title)),15,0xff99a6ba);
        }
        if r.palette.w != 0 {
            ak_desk_toggle(c,r.palette,"Commands     Ctrl+K",91,h == 88,app.field_ == 36,!app.play.active);
        }
        for i in 0..91 {
            let b: AkRect = r.controls[i];
            if b.w == 0 || (i >= 54 && i <= 56) { continue; }
            let id: U32 = cast<U32>(i);
            let active: Bool = ak_menu_active(app,id);
            let enabled: Bool = ak_desk_enabled(app,id);
            let hot: Bool = h == id;
            if i >= 46 && i <= 53 {
                let names: Array<Utf8,8> = array<Array<Utf8,8>>("Scene","Game","UI","Mixer","Timeline","Nav","AI","VFX");
                let mut color: U32 = 0xffaab5c4;
                if hot { ak_rect(&mut c.frame,b,0xff2a2f38); }
                if active {
                    color = 0xfff0f3f8;
                    ak_rect(&mut c.frame,b,0xff303641);
                    ak_rect(&mut c.frame,AkRect(b.x,b.y,b.w,2),0xff579dff);
                }
                if i < 48 {
                    let mut icon: U32 = 95; if i == 47 { icon = 100; }
                    ak_symbol(c,b.x+9,b.y+7,icon,color);
                    ak_ink(c,AkRect(b.x+31,b.y,b.w-31,29),names[i-46],color);
                } else { ak_ink_center(c,b,utf8_bytes(names[i-46]),15,color); }
            } else if i == 44 {
                if b.w < 74 { ak_desk_toggle(c,b,"Gizmos",0,hot,active,enabled); }
                else {
                    ak_desk_toggle(c,b,"Gizmos    ",0,hot,active,enabled);
                    for j in 0..4 {
                        let k: I32 = cast<I32>(j);
                        ak_rect(&mut c.frame,AkRect(b.x+b.w-16+k,b.y+10+k,7-2*k,1),0xffd9e0ed);
                    }
                }
            } else if i == 86 {
                let mut space: Utf8 = "World"; if active { space = "Local"; }
                ak_desk_toggle(c,b,space,0,hot,active,enabled);
            } else if i == 87 { ak_desk_toggle(c,b,"2D",0,hot,active,enabled); }
            else if i == 32 { ak_desk_toggle(c,b,"Colliders",32,hot,active,enabled); }
            else if i == 41 { ak_desk_toggle(c,b,"Profiler",41,hot,active,enabled); }
            else if i == 90 { ak_desk_toggle(c,b,"Graphics",0,hot,active,enabled); }
            else if i == 61 {
                let mut icon: U32 = 94; if r.shelf.h == 0 { icon = 99; }
                ak_symbol(c,b.x+6,b.y+4,icon,0xffb6c5dc);
            } else { ak_desk_toggle(c,b,"",id,hot,active,enabled); }
        }
        ak_desk_toggle(c,r.project,"Projects",54,h == 62,app.project_panel,!app.play.active);
        for i in 0..4 {
            let icons: Array<U32,4> = array<Array<U32,4>>(100,103,102,104);
            let mut icon: U32 = icons[i];
            if i == 0 && app.play.active && !app.play.paused { icon = 101; }
            let enabled: Bool = i < 2 || (app.play.active && (i == 2 || app.play.ticks > 0));
            ak_desk_toggle(c,r.play[i],"",icon,h == 210+cast<U32>(i),i == 0 && app.play.active,enabled);
        }
        if app.play.active { ak_rect(&mut c.frame,AkRect(0,62,w,2),0xff69b1ff); }
        for i in 0..3 {
            let b: AkRect = r.divide[i];
            if b.w == 0 { continue; }
            let mut color: U32 = 0xff14171c;
            if h == 220+cast<U32>(i) || app.desk.split == cast<U32>(i)+1 { color = 0xff4a91ef; }
            ak_rect(&mut c.frame,b,color);
        }
        if h != 0 && h < 220 && (h < 91 || h >= 210) && app.field_ == 0 && app.pending == 0 && len(&app.doc.error) == 0 {
            let mut line: Buffer<U8> = buffer<U8>(0);
            if h < 91 {
                line = ak_text_copy(utf8_bytes(ak_palette_title(h)));
                ak_text_append(&mut line,utf8_bytes("      "));
                ak_text_append(&mut line,utf8_bytes(ak_palette_shortcut(h)));
            } else {
                let play: Array<Utf8,4> = array<Array<Utf8,4>>("Play / Pause    F5","Step one tick    F6","Stop and restore    F7","Apply simulation    F8");
                line = ak_text_copy(utf8_bytes(play[cast<USize>(h)-210]));
            }
            ak_rect(&mut c.frame,r.status,0xff191c22);
            ak_ui_text(c,r.status,slice(&line,0,len(&line)),15,0xffafd0ff);
        }
    }
}
