module ak.workspaceprobe
import ak.editor.interaction

native {
    fn probe_palette_drop(app: &mut AkEditor, vp: AkRect, box_: AkRect, asset: Utf8) -> Bool {
        let target: AkViewport = zero<AkViewport>();
        let mut layout: AkWorkspace = zero<AkWorkspace>(); layout.viewport = vp;
        let key: USize = ak_browser_find(&app.manifest,utf8_bytes(asset));
        if key < 7 || key-7 >= len(&app.manifest.records) { return false; }
        app.drop = zero<AkDrop>(); app.drop.kind = 1; app.drop.key = key; app.drop.revision = app.doc.live.revision;
        app.drop.guid = app.manifest.records[key-7].guid;
        return ak_studio_drop(app,layout,&target,box_.x+box_.w/2,box_.y+box_.h/2,true);
    }

    fn probe_palette(app: &mut AkEditor) -> I32 {
        let vp: AkRect = AkRect(0,0,720,400);
        app.view = ak_view_default(); app.doc.root = ak_text_copy(utf8_bytes("Plants"));
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),64.0,32,1.0,17) ||
            !ak_editor_index(app,false) { return 1; }
        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_land_preset(&app.doc,&mut app.terrain);
        app.land.open = true; app.land.brush = 7; app.terrain.page = 2; app.terrain.trees = true;
        let mut asset: Utf8 = "Plant20.obj";
        if os_file_size(utf8_bytes("Plants/Oak.treegen")).status == 0 { asset = "Oak.treegen"; }
        if !probe_palette_drop(app,vp,ak_land_palette_box(vp,20),asset) || app.terrain.tree_slot != 20 ||
            !probe_palette_drop(app,vp,ak_land_row(vp,0,0,2),asset) || app.terrain.grass_slot != 1 || app.terrain.trees { return 2; }
        let src: AkEntityId = ak_land_palette_id(&app.doc,true,20);
        if src.index == 0 || src.index != ak_land_palette_id(&app.doc,false,1).index { return 3; }
        let mesh: USize = app.doc.library.bindings[cast<USize>(src.index)-1].mesh;
        let gen: U64 = app.doc.library.generation;
        if mesh == 0 || (ak_asset_has_extension(utf8_bytes(asset),utf8_bytes(".treegen")) &&
            len(&app.doc.library.meshes[mesh].canopy.capsules) == 0) { return 4; }
        app.terrain.values[5] = 8.0; app.terrain.values[6] = 90.0;
        push(&mut app.terrain.stamps,AkVec3(0.0,6.0,0.0));
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || app.doc.live.scene.world.entities[at].family.grass == 0 { return 5; }
        app.terrain.trees = true;
        if !ak_land_palette_scatter(&mut app.doc,&app.terrain) || app.doc.live.scene.world.entities[at].family.trees == 0 ||
            app.doc.library.generation != gen { return 6; }
        for i in 0..len(&app.doc.live.scene.world.order) {
            let k: USize = cast<USize>(app.doc.live.scene.world.order[i])-1;
            if app.doc.live.scene.world.entities[k].family.detail >= 4 &&
                (app.doc.library.bindings[k].mesh != mesh || app.doc.live.scene.world.entities[k].surface.enabled) { return 7; }
        }
        app.terrain.trees = false; app.terrain.erase = true;
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || app.doc.live.scene.world.entities[at].family.grass != 0 ||
            app.doc.live.scene.world.entities[at].family.trees == 0 || !ak_edit_history(&mut app.doc,false) ||
            app.doc.live.scene.world.entities[at].family.grass == 0 || !ak_edit_history(&mut app.doc,true) { return 8; }
        if !ak_family_duplicate(&mut app.doc) || ak_land_palette_id(&app.doc,true,20).index == src.index ||
            !ak_edit_history(&mut app.doc,false) || !ak_land_neighbor(&mut app.doc,2) ||
            ak_land_palette_id(&app.doc,true,20).index == src.index || !ak_edit_history(&mut app.doc,false) { return 9; }
        if !ak_land_palette_set(&mut app.doc,false,1,utf8_bytes("")) ||
            !ak_land_palette_set(&mut app.doc,true,20,utf8_bytes("Plant1.obj")) ||
            ak_ecs_row(&app.doc.live.scene.world,src) != 0 || app.doc.live.scene.world.entities[at].family.trees == 0 { return 10; }
        app.terrain.trees = true;
        app.browser.selected = ak_browser_find(&app.manifest,utf8_bytes("Plant2.obj"))+1;
        let plus: AkRect = ak_land_palette_box(vp,21);
        if !ak_land_click(app,vp,plus.x+plus.w/2,plus.y+plus.h/2,1) || app.terrain.tree_slot != 1 { return 11; }
        for i in 3..21 {
            let mut file: Buffer<U8> = ak_text_copy(utf8_bytes("Plant"));
            ak_text_unsigned(&mut file,cast<U64>(i)); ak_text_append(&mut file,utf8_bytes(".obj"));
            if !ak_land_palette_set(&mut app.doc,true,0,slice(&file,0,len(&file))) { return 12; }
        }
        let rev: U64 = app.doc.live.revision;
        if ak_land_palette_free(&app.doc,true) != 0 || ak_land_palette_set(&mut app.doc,true,0,utf8_bytes("Plant21.obj")) ||
            ak_land_palette_set(&mut app.doc,true,1,utf8_bytes("Plant1.obj")) ||
            ak_land_palette_set(&mut app.doc,false,1,utf8_bytes("../Plant1.obj")) ||
            ak_land_palette_set(&mut app.doc,false,20,utf8_bytes("Missing.obj")) ||
            rev != app.doc.live.revision || !ak_land_palette_set(&mut app.doc,false,20,utf8_bytes("Plant21.obj")) { return 13; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 { return 14; }
        let mut restored: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        if restored.status != 0 || len(&restored.scene.world.entities[at].terrain.palette) != 21 ||
            !ak_palette_valid(&restored.scene.world,at) || restored.scene.world.entities[at].family.trees == 0 { return 15; }
        restored.scene.world.entities[at].terrain.palette[0].generation = 0;
        if ak_tree_build(&mut restored.scene.world) || ak_scene_encode(&restored.scene,&mut encoded) == 0 { return 16; }
        return 0;
    }

    fn probe_click(app: &mut AkEditor, layout: AkWorkspace, r: AkRect) -> Bool {
        return ak_studio_press(app,layout,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn probe_drag(app: &mut AkEditor, layout: AkWorkspace, row: USize, x: I32, y: I32) -> Bool {
        let target: AkViewport = zero<AkViewport>();
        if !ak_studio_press(app,layout,65,layout.list.y+cast<I32>(row)*29+12,1) || app.drop.kind == 0 { return false; }
        if !ak_studio_drop(app,layout,&target,x,y,false) || !app.drop.active { return false; }
        return ak_studio_drop(app,layout,&target,x,y,true);
    }

    fn probe_family(app: &mut AkEditor, layout: AkWorkspace) -> I32 {
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let p: AkWorldPosition = ak_world_make(1023.0,0.0,0.0,1024.0);
        let q: AkWorldPosition = ak_world_make(1025.0,0.0,0.0,1024.0);
        if !ak_edit_create(&mut app.doc,2,p,utf8_bytes("builtin:cube")) ||
            !ak_edit_create(&mut app.doc,2,q,utf8_bytes("builtin:sphere")) { return 2; }
        let item: AkEntityId = app.doc.live.selected;
        let y: I32 = layout.list.y+2*29+12;
        if !probe_drag(app,layout,3,65,y) || app.doc.live.scene.world.entities[3].family.parent.index != 3 ||
            abs(app.doc.live.scene.world.entities[3].family.local.x-2.0) > 0.0001 { return 3; }
        let revision: U64 = app.doc.live.revision;
        if probe_drag(app,layout,2,65,y+29) || app.doc.live.revision != revision || app.drop.kind != 0 { return 4; }
        if !ak_studio_press(app,layout,11,y,1) || !ak_family_folded(&*app,3) { return 5; }
        let rows: AkPanelRows = ak_panel_rows(&*app);
        if len(&rows.entries) != 3 || !probe_click(app,layout,ak_studio_cell(layout.tools,2)) || ak_family_folded(&*app,3) { return 6; }
        if !ak_studio_press(app,layout,65,y+29,1) { return 7; }
        let event: Array<U64,4> = array<Array<U64,4>>(10,0x1ff1b,0,0);
        if !ak_editor_key(app,&event) || app.drop.kind != 0 || app.doc.live.revision != revision { return 8; }
        let root: AkRect = ak_studio_cell(layout.tools,1);
        if !probe_drag(app,layout,3,root.x+10,root.y+4) || app.doc.live.scene.world.entities[3].family.parent.index != 0 { return 9; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[3].family.parent.index != 3 { return 10; }
        if !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[3].family.parent.index != 0 { return 11; }
        if !ak_edit_history(&mut app.doc,false) || ak_ecs_row(&app.doc.live.scene.world,item) == 0 { return 12; }
        app.doc.live.selected = AkEntityId(3,1);
        desk_key(app,layout,0x1ff51);
        if !ak_family_folded(&*app,3) { return 70; }
        desk_key(app,layout,0x1ff53); desk_key(app,layout,0x1ff53);
        if app.doc.live.selected.index != 4 { return 71; }
        desk_key(app,layout,0x1ff51);
        if app.doc.live.selected.index != 3 { return 72; }
        app.filter = ak_text_copy(utf8_bytes("T:Mesh"));
        desk_key(app,layout,0x1ff54);
        if app.doc.live.selected.index != 4 { return 73; }
        desk_key(app,layout,0x1ff52); desk_key(app,layout,0x1ff52);
        if app.doc.live.selected.index != 3 { return 74; }
        resize(&mut app.filter,0);
        if !ak_edit_property(&mut app.doc,2,utf8_bytes("4")) { return 13; }
        let a: AkWorldPosition = ak_ecs_position(&app.doc.live.scene.world.entities[2]);
        let b: AkWorldPosition = ak_ecs_position(&app.doc.live.scene.world.entities[3]);
        if abs(ak_world_relative(b,a,1024.0).x-2.0) > 0.0001 { return 14; }
        if !ak_family_duplicate(&mut app.doc) || len(&app.doc.live.scene.world.order) != 6 ||
            app.doc.live.scene.world.entities[5].family.parent.index != 5 { return 15; }
        if !ak_family_delete(&mut app.doc) || len(&app.doc.live.scene.world.order) != 4 ||
            !ak_edit_history(&mut app.doc,false) || len(&app.doc.live.scene.world.order) != 6 { return 16; }
        if !probe_drag(app,layout,2,layout.files.x+10,layout.files.y+10) || app.field_ != 277 ||
            !ak_tree_path(slice(&app.text,0,len(&app.text))) { return 17; }
        app.field_ = 0;
        return 0;
    }

    fn probe_assets(app: &mut AkEditor, layout: AkWorkspace) -> I32 {
        app.files = true;
        let vp: AkRect = layout.viewport;
        let x: I32 = vp.x+vp.w/2+68; let y: I32 = vp.y+vp.h/2;
        let revision: U64 = app.doc.live.revision;
        if !ak_studio_press(app,layout,68,layout.list.y+10,1) || app.drop.kind != 1 || app.browser.preview.width != 64 { return 20; }
        let target: AkViewport = zero<AkViewport>();
        if ak_studio_drop(app,layout,&target,69,layout.list.y+11,true) || app.doc.live.revision != revision { return 21; }
        if !probe_drag(app,layout,0,x,y) || len(&app.doc.live.scene.world.order) != 7 { return 22; }
        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
        let camera: AkRasterCamera = ak_view_camera(app.view);
        let p: AkViewPoint = ak_view_project(camera,false,cast<F32>(vp.w),cast<F32>(vp.h),ak_ecs_position(&app.doc.live.scene.world.entities[at]));
        if !p.visible || abs(p.x-cast<F32>(x-vp.x)) > 0.01 || abs(p.y-cast<F32>(y-vp.y)) > 0.01 { return 23; }
        let rows: AkPanelRows = ak_panel_rows(&*app);
        let mut mesh: USize = len(&rows.fields);
        for i in 0..len(&rows.fields) { if rows.fields[i] == 26 { mesh = i; } }
        if mesh == len(&rows.fields) { return 24; }
        app.inspector = mesh;
        if !probe_drag(app,layout,1,layout.properties.x+25,layout.properties.y+12) ||
            !ak_edit_equal(&app.doc.live.scene.world.entities[at].mesh.mesh,utf8_bytes("builtin:sphere")) { return 25; }
        let changed: U64 = app.doc.live.revision;
        if probe_drag(app,layout,2,layout.properties.x+25,layout.properties.y+41) || app.doc.live.revision != changed { return 26; }
        if !ak_studio_press(app,layout,55,layout.list.y+12,1) || !ak_edit_history(&mut app.doc,false) ||
            ak_studio_drop(app,layout,&target,x,y,true) || app.drop.kind != 0 { return 27; }
        if !probe_click(app,layout,layout.project) || !app.project_panel { return 28; }
        let box_: AkRect = ak_studio_box(layout);
        if !probe_click(app,layout,ak_studio_control(box_,2)) || app.field_ != 281 { return 29; }
        return 0;
    }

    fn probe_folders(app: &mut AkEditor, layout: AkWorkspace) -> I32 {
        app.project_panel = false; app.field_ = 0;
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Art/Icons/a.png","Art/Icons/b.png","Art/Trees/a.glb","Maps/World.akscene");
        for i in 0..len(&names) {
            let mut item: AkAsset = zero<AkAsset>();
            item.source = ak_text_copy(utf8_bytes(names[i]));
            item.kind = ak_browser_kind(utf8_bytes(names[i]));
            item.bytes = cast<U64>(i+1);
            push(&mut app.manifest.records,move item);
            push(&mut app.manifest.source_order,i);
        }
        let menu: AkRect = ak_studio_cell(layout.tools,2);
        if !probe_click(app,layout,menu) || len(&app.browser.folders) != 2 || app.browser.folders[0].count != 3 { return 31; }
        if !ak_studio_press(app,layout,69,layout.list.y+40,1) || !ak_edit_equal(&app.browser.folder,utf8_bytes("Art")) { return 32; }
        if !probe_click(app,layout,menu) || !ak_studio_press(app,layout,69,layout.list.y+71,1) ||
            !ak_edit_equal(&app.browser.folder,utf8_bytes("Art/Icons")) { return 33; }
        app.browser.sort = 2;
        ak_browser_order(&mut app.browser,&app.manifest);
        let rows: AkPanelRows = ak_panel_rows(&*app);
        if len(&rows.entries) != 2 || rows.entries[0] != 8 || rows.entries[1] != 7 { return 34; }
        if !probe_click(app,layout,menu) || !ak_studio_press(app,layout,69,layout.list.y+40,1) ||
            !ak_edit_equal(&app.browser.folder,utf8_bytes("Art")) { return 35; }
        return 0;
    }

    fn desk_pointer(app: &mut AkEditor, r: AkWorkspace, kind: U64, x: I32, y: I32, button: U64) -> Bool {
        let target: AkViewport = zero<AkViewport>();
        let event: Array<U64,4> = array<Array<U64,4>>(kind,cast<U64>(x),cast<U64>(y),button);
        return ak_editor_pointer(app,r,&target,&event);
    }

    fn desk_click(app: &mut AkEditor, r: AkWorkspace, b: AkRect) -> Unit {
        desk_pointer(app,r,2,b.x+b.w/2,b.y+b.h/2,1);
        desk_pointer(app,r,3,b.x+b.w/2,b.y+b.h/2,1);
    }

    fn desk_key(app: &mut AkEditor, r: AkWorkspace, k: U64) -> Unit {
        let down: Array<U64,4> = array<Array<U64,4>>(10,k,0,0);
        let up: Array<U64,4> = array<Array<U64,4>>(11,k,0,0);
        ak_shell_key(app,r,&down); ak_shell_key(app,r,&up);
    }

    fn probe_desk() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults();
        if !ak_edit_new(&mut app.doc,false) { return 40; }
        let r: AkWorkspace = ak_workspace(1280,800);
        if r.viewport.h < 490 || r.list.w <= 0 || r.contents.w <= 0 || r.viewport.x < r.list.w ||
            r.viewport.x+r.viewport.w > r.properties.x { return 41; }
        let mut pref: AkDock = AkDock(240,360,195,2,true,true,false);
        let mut bytes: Buffer<U8> = ak_dock_encode(pref);
        pref = zero<AkDock>();
        if !ak_dock_decode(&mut pref,&bytes) || !pref.list || !pref.hidden || pref.left != 240 || pref.tab != 2 { return 42; }
        bytes[4] = 3;
        if ak_dock_decode(&mut pref,&bytes) || pref.left != 240 { return 43; }
        let b: AkRect = r.divide[0];
        desk_pointer(&mut app,r,2,b.x+2,170,1);
        desk_pointer(&mut app,r,4,b.x+42,170,1);
        desk_pointer(&mut app,r,3,b.x+42,170,1);
        if app.desk.dock.left != b.x+40 || app.desk.split != 0 { return 44; }
        desk_click(&mut app,r,r.controls[45]);
        let full: AkWorkspace = ak_workspace_for(1280,800,app.desk.dock);
        if full.viewport.w != 1280 || full.list.w != 0 || full.contents.w != 0 { return 45; }
        desk_key(&mut app,full,0x1ff1b);
        if app.quit || app.desk.dock.maximized { return 46; }
        app.desk.dock = zero<AkDock>();
        desk_key(&mut app,r,ak_input_ascii("q"));
        if !app.desk.hand { return 47; }
        desk_key(&mut app,r,ak_input_ascii("e"));
        if app.view.tool != 19 || app.desk.hand { return 48; }
        desk_key(&mut app,r,ak_input_ascii("r"));
        if app.view.tool != 20 || app.scanned { return 49; }
        desk_key(&mut app,r,ak_input_ascii("w"));
        if app.view.tool != 18 { return 50; }
        desk_click(&mut app,r,r.menus[2]);
        desk_key(&mut app,r,0x1ff54); desk_key(&mut app,r,0x1ff0d);
        if app.desk.menu != 0 || app.doc.live.selected.index != 3 || (app.doc.live.scene.world.entities[2].components & 16) == 0 { return 51; }
        let fields: AkPanelRows = ak_panel_rows(&app);
        if fields.fields[1] != 901 || fields.fields[2] != 2 || fields.fields[3] != 5 || fields.fields[4] != 8 { return 52; }
        let axis: AkRect = ak_axis_box(AkRect(r.properties.x,r.properties.y+58,r.properties.w,29),0);
        let cursor: USize = app.doc.cursor;
        for i in 0..2 {
            desk_pointer(&mut app,r,2,axis.x+5,axis.y+8,1);
            desk_pointer(&mut app,r,4,axis.x+55,axis.y+8,1);
            if i == 0 { desk_key(&mut app,r,0x1ff1b); }
            else { desk_pointer(&mut app,r,3,axis.x+55,axis.y+8,1); }
            if app.drag.button != 0 || app.doc.cursor != cursor+i ||
                abs(ak_property_real(&app.doc.live.scene.world.entities[2],2)-cast<F64>(i)) > 0.00001 { return 53; }
        }
        desk_click(&mut app,r,r.controls[9]);
        if app.doc.cursor != cursor || ak_property_real(&app.doc.live.scene.world.entities[2],2) != 0.0 { return 54; }
        desk_click(&mut app,r,r.controls[10]);
        desk_click(&mut app,r,axis);
        if app.field_ != 2 { return 55; }
        desk_key(&mut app,r,0x1ff09);
        if app.field_ != 3 { return 56; }
        desk_key(&mut app,r,0x1ff1b);
        desk_click(&mut app,r,AkRect(r.properties.x,r.properties.y+29,64,28));
        let compact: AkPanelRows = ak_panel_rows(&app);
        if len(&compact.fields)+3 != len(&fields.fields) { return 57; }
        desk_click(&mut app,r,r.add);
        if app.desk.menu != 9 { return 58; }
        desk_key(&mut app,r,0x1ff54); desk_key(&mut app,r,0x1ff0d);
        if (app.doc.live.scene.world.entities[2].components & 8) == 0 || ak_desk_enabled(&app,72) { return 59; }
        ak_shelf_update(&mut app);
        desk_click(&mut app,r,AkRect(50,r.list.y,40,26));
        if app.doc.live.selected.index != 1 { return 60; }
        desk_click(&mut app,r,r.controls[66]);
        if app.doc.live.selected.index != 3 { return 61; }
        desk_click(&mut app,r,r.controls[67]);
        if app.doc.live.selected.index != 1 { return 62; }
        desk_pointer(&mut app,r,2,70,r.list.y+35,3);
        if app.desk.menu != 7 || app.doc.live.selected.index != 2 { return 63; }
        desk_key(&mut app,r,0x1ff1b);
        desk_click(&mut app,r,r.query);
        let letter: Array<U64,4> = array<Array<U64,4>>(5,119,0,0);
        ak_shell_key(&mut app,r,&letter); desk_key(&mut app,r,ak_input_ascii("e"));
        if app.field_ != 700 || app.view.tool != 18 { return 64; }
        desk_key(&mut app,r,0x1ff1b);
        let shelf: AkShelfRows = ak_shelf_rows(&app,r.contents);
        let tile: AkRect = ak_shelf_cell(r.contents,&shelf,0);
        let px: I32 = r.viewport.x+r.viewport.w/2; let py: I32 = r.viewport.y+r.viewport.h/2;
        desk_pointer(&mut app,r,2,tile.x+25,tile.y+22,1);
        desk_pointer(&mut app,r,4,px,py,1);
        desk_pointer(&mut app,r,3,px,py,1);
        if app.drop.kind != 0 || len(&app.doc.live.scene.world.order) != 4 || app.files { return 65; }
        desk_click(&mut app,r,r.controls[56]);
        desk_click(&mut app,r,AkRect(10,r.shelf.y+57,80,24));
        if len(&app.doc.live.scene.world.order) != 3 { return 66; }
        desk_click(&mut app,r,r.controls[47]);
        if !app.desk.game || app.play.active { return 67; }
        desk_click(&mut app,r,r.controls[46]);
        if app.desk.game || app.play.active { return 68; }
        for i in 0..140 { ak_desk_note(&mut app.desk,utf8_bytes("entry"),i%3 == 0); }
        if len(&app.desk.log) != 128 { return 69; }
        app.desk.last_click = 0;
        desk_click(&mut app,r,r.controls[54]);
        desk_click(&mut app,r,tile);
        if len(&app.doc.live.scene.world.order) != 3 || app.drop.kind != 0 { return 75; }
        app.desk.last_click = os_monotonic_ns();
        desk_click(&mut app,r,tile);
        if len(&app.doc.live.scene.world.order) != 4 || app.drop.kind != 0 { return 76; }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        app.scanned = true;
        let widths: Array<I32,7> = array<Array<I32,7>>(486,573,640,759,932,1366,1280);
        let heights: Array<I32,7> = array<Array<I32,7>>(314,480,528,564,650,768,800);
        for i in 0..7 {
            let frame: AkWorkspace = ak_workspace_for(widths[i],heights[i],app.desk.dock);
            if frame.viewport.w < 150 || frame.viewport.h < 125 || frame.viewport.x+frame.viewport.w > widths[i] { return 77; }
            if !ak_frame_resize(&mut canvas.frame,cast<USize>(widths[i]),cast<USize>(heights[i])) ||
                !ak_studio_draw(&mut canvas,&mut target,&mut app,frame) { return 78; }
        }
        let pointer: Array<U64,4> = array<Array<U64,4>>(2,cast<U64>(px),cast<U64>(py),1);
        let alt: Array<U64,4> = array<Array<U64,4>>(10,0x1ffe9,0,0);
        let up: Array<U64,4> = array<Array<U64,4>>(11,0x1ffe9,0,0);
        ak_shell_key(&mut app,r,&alt);
        let yaw: F32 = app.view.yaw;
        ak_editor_pointer(&mut app,r,&target,&pointer);
        if app.drag.axis != 11 { return 79; }
        desk_pointer(&mut app,r,3,px+23,py,1);
        ak_shell_key(&mut app,r,&up);
        if app.view.yaw == yaw || app.drag.button != 0 { return 80; }
        desk_key(&mut app,r,ak_input_ascii("q"));
        ak_editor_pointer(&mut app,r,&target,&pointer);
        if app.drag.axis != 10 { return 81; }
        desk_pointer(&mut app,r,3,px+20,py+10,1);
        if app.drag.button != 0 { return 82; }
        let rev: U64 = app.doc.live.revision;
        let laptop: AkWorkspace = ak_workspace(1280,720);
        ak_menu_open(&mut app,5,220,28);
        desk_key(&mut app,laptop,0x1ff52); desk_key(&mut app,laptop,0x1ff0d);
        if app.desk.menu != 17 { return 86; }
        for i in 0..3 { desk_key(&mut app,laptop,0x1ff54); }
        desk_key(&mut app,laptop,0x1ff0d);
        if !app.play.panel || !app.desk.dock.maximized { return 87; }
        desk_key(&mut app,laptop,0x1ff1b); desk_key(&mut app,laptop,0x1ff1b);
        if app.play.panel || app.desk.dock.maximized { return 88; }
        let nodes: Array<AkRect,7> = ak_compass_nodes(app.view,r.viewport);
        desk_click(&mut app,r,nodes[0]);
        if app.view.yaw != -90.0 || app.view.pitch != 0.0 { return 84; }
        desk_click(&mut app,r,nodes[6]);
        if app.view.yaw != -24.0 || app.view.pitch != 24.0 { return 85; }
        for i in 46..54 {
            if !ak_editor_command(&mut app,cast<U32>(i),utf8_bytes(""),true) ||
                !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || app.doc.live.revision != rev { return 83; }
        }
        return 0;
    }

    fn probe_graphics() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults(); app.scanned = true;
        if !ak_edit_new(&mut app.doc,false) { return 120; }
        let rev: U64 = app.doc.live.revision;
        app.graphics.stored[0] = ak_graphics_defaults(); app.graphics.stored[1] = ak_graphics_defaults();
        let r: AkWorkspace = ak_workspace(1280,800);
        desk_click(&mut app,r,r.controls[90]);
        if !app.graphics.open || app.graphics.scope != 0 { return 121; }
        let mut l: AkGraphicsLayout = ak_gfx_layout(r,&app.graphics);
        desk_click(&mut app,r,ak_gfx_button(l,11));
        l = ak_gfx_layout(r,&app.graphics);
        if app.graphics.tab != 1 || l.visible < 6 || ak_gfx_order(1,4) != 53 || ak_gfx_order(1,5) != 54 { return 151; }
        desk_click(&mut app,r,ak_gfx_value(ak_gfx_row(l,4),53,1));
        if app.field_ != 763 { return 152; }
        app.text = ak_text_copy(utf8_bytes("48"));
        if !ak_editor_commit_text(&mut app) { return 153; }
        desk_click(&mut app,r,ak_gfx_value(ak_gfx_row(l,5),54,1));
        if app.field_ != 764 || !ak_edit_equal(&app.text,utf8_bytes("Auto")) { return 154; }
        app.text = ak_text_copy(utf8_bytes("0.75"));
        if !ak_editor_commit_text(&mut app) { return 155; }
        let legacy: Slice<U8> = utf8_bytes("AKSETTINGS 1\ngraphics.lodCentiPx=100\ngraphics.extra=23\n");
        let old: AkSettingsLoad = ak_settings_parse(legacy);
        let base: AkGpuPolicy = ak_graphics_policy(&old.value.graphics,zero<AkGpuPolicy>());
        if old.status != 0 || !base.terrain_override || base.terrain_range != 50.0 || base.terrain_error_px != -1.0 ||
            !base.lod_override || base.error_px != 1.0 || base.shadow_range != 0.0 { return 156; }
        let first: Buffer<U8> = ak_graphics_replace(legacy,&app.graphics.draft[0]);
        let again: Buffer<U8> = ak_graphics_replace(slice(&first,0,len(&first)),&app.graphics.draft[0]);
        let restored: AkSettingsLoad = ak_settings_parse(slice(&again,0,len(&again)));
        let terrain: AkGpuPolicy = ak_graphics_policy(&restored.value.graphics,zero<AkGpuPolicy>());
        if restored.status != 0 || !ak_graphics_same(&restored.value.graphics,&app.graphics.draft[0]) ||
            !terrain.terrain_override || terrain.terrain_range != 48.0 || terrain.terrain_error_px != 0.75 ||
            terrain.lod_override || !ak_text_contains(slice(&again,0,len(&again)),utf8_bytes("graphics.extra=23")) { return 157; }
        desk_click(&mut app,r,ak_gfx_value(ak_gfx_row(l,5),54,1));
        app.text = ak_text_copy(utf8_bytes("Auto"));
        if !ak_editor_commit_text(&mut app) || app.graphics.draft[0].values[54] != 801 ||
            !ak_graphics_valid(53,512) || !ak_graphics_valid(53,8000000) || ak_graphics_valid(53,8000001) ||
            !ak_graphics_valid(54,0) || ak_graphics_valid(54,802) || !ak_graphics_valid(55,0) || ak_graphics_valid(55,15) ||
            !ak_graphics_valid(55,16) || !ak_graphics_valid(55,32768) || ak_graphics_valid(55,32769) { return 158; }
        let detail: AkRect = ak_gfx_row(l,4);
        desk_click(&mut app,r,ak_gfx_value(detail,53,1));
        app.text = ak_text_copy(utf8_bytes("8000000"));
        if !ak_editor_commit_text(&mut app) || app.graphics.draft[0].values[53] != 8000000 { return 159; }
        desk_click(&mut app,r,ak_gfx_value(detail,53,0));
        if app.graphics.draft[0].values[53] >= 8000000 { return 160; }
        desk_click(&mut app,r,ak_gfx_value(detail,53,2));
        desk_click(&mut app,r,ak_gfx_button(l,12));
        l = ak_gfx_layout(r,&app.graphics);
        if app.graphics.tab != 2 || ak_gfx_order(2,1) != 55 { return 161; }
        let distance: AkRect = ak_gfx_row(l,1);
        desk_click(&mut app,r,ak_gfx_value(distance,55,2));
        if app.graphics.draft[0].values[55] != 16 { return 162; }
        desk_click(&mut app,r,ak_gfx_value(distance,55,0));
        if app.graphics.draft[0].values[55] != 0 { return 163; }
        desk_click(&mut app,r,ak_gfx_value(distance,55,1));
        if app.field_ != 765 { return 164; }
        app.text = ak_text_copy(utf8_bytes("8137"));
        if !ak_editor_commit_text(&mut app) || ak_graphics_dirty(&app.graphics,1) { return 165; }
        let edited: Buffer<U8> = ak_graphics_replace(slice(&again,0,len(&again)),&app.graphics.draft[0]);
        let checked: AkSettingsLoad = ak_settings_parse(slice(&edited,0,len(&edited)));
        let ranges: AkGpuPolicy = ak_graphics_policy(&checked.value.graphics,zero<AkGpuPolicy>());
        if checked.status != 0 || ranges.terrain_range != 8000000.0 || ranges.shadow_range != 8137.0 ||
            !ak_graphics_same(&checked.value.graphics,&app.graphics.draft[0]) { return 166; }
        desk_click(&mut app,r,ak_gfx_button(l,6));
        desk_click(&mut app,r,ak_gfx_button(l,14));
        if app.graphics.tab != 4 { return 122; }
        l = ak_gfx_layout(r,&app.graphics);
        desk_click(&mut app,r,ak_gfx_row(l,0));
        desk_click(&mut app,r,ak_gfx_row(l,1));
        if app.graphics.draft[0].values[12] != 0 || app.graphics.draft[0].values[49] != 1 { return 141; }
        desk_click(&mut app,r,ak_gfx_row(l,3)); desk_click(&mut app,r,ak_gfx_row(l,4));
        desk_click(&mut app,r,ak_gfx_value(ak_gfx_row(l,6),28,1));
        if app.field_ != 738 { return 123; }
        app.text = ak_text_copy(utf8_bytes("9"));
        if !ak_editor_commit_text(&mut app) || app.field_ != 0 || app.graphics.draft[0].values[28] != 8 { return 124; }
        desk_click(&mut app,r,ak_gfx_value(ak_gfx_row(l,6),28,1));
        app.text = ak_text_copy(utf8_bytes("5"));
        desk_key(&mut app,r,0x1ff0d);
        if app.field_ != 0 || !ak_graphics_dirty(&app.graphics,0) || ak_graphics_dirty(&app.graphics,1) { return 125; }
        let mut cli: AkGpuPolicy = zero<AkGpuPolicy>();
        cli.gi_history = 9; cli.no_restir = true;
        let p: AkGpuPolicy = ak_graphics_policy(&app.graphics.draft[0],cli);
        if !p.rt_soft || p.rt_penumbra != 5 || p.rays != 7 || p.gi_rays != 5 || p.gi_history != 9 || !p.no_restir || p.no_svgf { return 126; }
        desk_key(&mut app,r,0x1ff09);
        if app.graphics.scope != 1 || app.graphics.draft[1].values[24] != 0 { return 127; }
        desk_click(&mut app,r,ak_gfx_button(l,5));
        if !ak_graphics_same(&app.graphics.draft[0],&app.graphics.draft[1]) { return 128; }
        desk_click(&mut app,r,ak_gfx_button(l,6));
        if ak_graphics_dirty(&app.graphics,1) || !ak_graphics_dirty(&app.graphics,0) { return 129; }
        desk_key(&mut app,r,0x1ff1b);
        if app.graphics.open || ak_graphics_dirty(&app.graphics,0) { return 130; }
        let small: AkWorkspace = ak_workspace(486,314);
        ak_menu_open(&mut app,2,70,25);
        desk_key(&mut app,small,0x1ff52); desk_key(&mut app,small,0x1ff0d);
        if !app.graphics.open { return 131; }
        let mut seen: Array<Bool,56> = zero<Array<Bool,56>>();
        for tab in 0..8 {
            l = ak_gfx_layout(small,&app.graphics);
            desk_click(&mut app,small,ak_gfx_button(l,10+tab));
            if app.graphics.tab != tab { return 132; }
            l = ak_gfx_layout(small,&app.graphics);
            if l.visible == 0 || l.first != 0 { return 133; }
            for j in 0..l.count {
                let i: USize = ak_gfx_order(tab,j);
                if i < 56 { seen[i] = true; }
            }
            if l.count > l.visible {
                desk_pointer(&mut app,small,8,l.rows.x,l.rows.y,2);
                if app.graphics.first == 0 { return 134; }
            }
        }
        for i in 0..56 { if !seen[i] || ak_graphics_index(utf8_bytes(ak_graphics_key(i))) != i { return 135; } }
        for j in 0..5 {
            let mut cfg: AkProjectSettings = ak_settings_default();
            cfg.graphics = ak_graphics_preset(j);
            let data_: Buffer<U8> = ak_settings_text(&cfg);
            let parsed: AkSettingsLoad = ak_settings_parse(slice(&data_,0,len(&data_)));
            if parsed.status != 0 || !ak_graphics_same(&cfg.graphics,&parsed.value.graphics) { return 136; }
        }
        let invalid: AkSettingsLoad = ak_settings_parse(utf8_bytes("AKSETTINGS 1\ngraphics.rtgi=1\ngraphics.rtgi=0\n"));
        if invalid.status == 0 { return 137; }
        let mut g: AkGraphics = ak_graphics_defaults();
        for i in 32..48 { if !ak_graphics_assign(&mut g,i,2) { return 138; } }
        let post: AkPost = ak_graphics_post(&g,zero<AkPost>());
        let weather: AkWeather = ak_graphics_weather(&g,zero<AkWeather>());
        if !ak_post_valid(post) || !ak_akari_enabled(post) || !ak_film_active(post) || !weather.water || !ak_weather_valid(weather) { return 139; }
        g.values[32] = 1; g.values[36] = 1;
        if ak_graphics_post(&g,post).enabled || ak_graphics_weather(&g,weather).enabled || app.doc.live.revision != rev { return 140; }
        return 0;
    }

    fn probe_readback() -> Bool {
        let mut memory: VkPhysicalDeviceMemoryProperties = zero<VkPhysicalDeviceMemoryProperties>();
        memory.memoryTypeCount = 5;
        memory.memoryTypes[0].propertyFlags = 7;
        memory.memoryTypes[1].propertyFlags = 10;
        memory.memoryTypes[2].propertyFlags = 14;
        memory.memoryTypes[3].propertyFlags = 46;
        memory.memoryTypes[4].propertyFlags = 1;
        let read: U32 = ak_vk_host_preference(2);
        if ak_vk_memory_slot(&memory,31,2,read) != 2 || ak_vk_memory_slot(&memory,3,2,read) != 1 ||
            ak_vk_memory_slot(&memory,1,2,read) != 0 || ak_vk_memory_slot(&memory,24,2,read) != 32 ||
            ak_vk_memory_slot(&memory,31,2,ak_vk_host_preference(1)) != 0 { return false; }
        let mut src: Buffer<U32> = buffer<U32>(65);
        let mut dst: Buffer<U32> = buffer<U32>(65);
        let mut row: Buffer<U32> = buffer<U32>(68);
        resize(&mut row,68);
        for i in 0..65 { push(&mut src,wrapping_mul(cast<U32>(i+1),U32(0xb7235d19))); }
        for n in 1..66 {
            resize(&mut dst,n);
            ak_vk_unpack_rgba(slice(&src,0,n),&mut dst);
            row[n+2] = 123;
            ak_view_copy_pixels(&mut row,2,slice(&src,0,n));
            if row[1] != 0 || row[n+2] != 123 { return false; }
            for i in 0..n {
                let c: U32 = src[i];
                if dst[i] != ((c & 0xff00ff00) | ((c & 255) << 16) | ((c >> 16) & 255)) || row[i+2] != c { return false; }
            }
        }
        return true;
    }

    fn probe_view(view: &mut AkViewport, app: &AkEditor, width: USize) -> Bool {
        if !ak_view_render(view,app,width,144) { return false; }
        if view.mode == 2 && !view.active { return false; }
        if len(&view.pass_.ids) != width*144 { return false; }
        let mut hits: USize = 0;
        for i in 0..len(&view.pass_.ids) {
            let id: U32 = view.pass_.ids[i];
            if id == app.doc.live.selected.index { hits = hits+1; }
            if id != 0 && cast<USize>(id) > len(&app.doc.live.scene.world.slots) { return false; }
        }
        return hits > 64;
    }

    fn probe_volume_ready(target: &mut AkViewport) -> Bool {
        if len(&target.lighting) != 1 { return false; }
        let start: U64 = os_monotonic_ns();
        while os_monotonic_ns()-start < 10000000000 {
            if ak_view_light_ready(target) { return true; }
        }
        return false;
    }

    fn probe_volume_scroll() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let mut target: AkViewport = zero<AkViewport>();
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,32.0,32,5.0,17) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(false,512,8,19.0,-32768.0,32768.0,0.6,1.3)) { return 141; }
        ak_jobs_prepare(&mut app.doc.library.workers,5,512);
        let lib: &AkMeshLibrary = &app.doc.library;
        let world: &mut AkWorld = &mut app.doc.live.scene.world;
        world.post = ak_post_defaults(); world.post.values[10] = 1.0; world.post.akari[3] = 1.0;
        let mut cam: AkRasterCamera = ak_view_camera(ak_view_default());
        cam.position = origin;
        let mut g: AkAkariVolume = zero<AkAkariVolume>();
        let mut prep: AkPerfPrep = zero<AkPerfPrep>();
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,os_monotonic_ns());
        if prep.action != 2 || len(&g.voxels) == 0 { return 142; }
        cam.position.x = 4.25;
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,os_monotonic_ns());
        if prep.action != 5 || g.anchor.x != 0.0 { return 143; }
        unsafe { ak_volume_launch(&mut target.volume,&mut target.lighting); }
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,os_monotonic_ns());
        if prep.action != 6 || len(&target.volume.request) != 0 || !probe_volume_ready(&mut target) { return 144; }
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,os_monotonic_ns());
        if prep.action != 7 || g.anchor.x != cam.position.x || prep.worker.finish <= prep.worker.start { return 145; }
        // The published field must be bit-identical to a blocking build at the same anchor.
        let mut reference: AkAkariVolume = zero<AkAkariVolume>();
        let mut h1: AkAkariHistory = zero<AkAkariHistory>();
        let mut h2: AkAkariHistory = zero<AkAkariHistory>();
        let mut a: Buffer<U32> = buffer<U32>(6352); let mut b: Buffer<U32> = buffer<U32>(6352);
        ak_vk_akari_pack(&mut a,&*world,cam,lib,VkExtent2D(320,180),&mut g,&mut h1);
        ak_vk_akari_pack(&mut b,&*world,cam,lib,VkExtent2D(320,180),&mut reference,&mut h2);
        if len(&a) != len(&b) { return 146; }
        for i in 0..len(&a) { if a[i] != b[i] { return 147; } }
        cam.position.x = 8.5;
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,0);
        if prep.action != 5 { return 148; }
        unsafe { ak_volume_launch(&mut target.volume,&mut target.lighting); }
        let lighting: U64 = g.lighting;
        world.entities[1].light.intensity = world.entities[1].light.intensity+1.0;
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,0);
        // Changing light energy keeps the geometry stamp. The displaced grid must
        // scroll immediately and the background result with stale lighting must be discarded.
        if prep.action != 3 || g.anchor.x != cam.position.x || g.lighting == lighting || !probe_volume_ready(&mut target) { return 149; }
        let stamp: U64 = g.stamp;
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,0);
        if prep.action != 1 || g.stamp != stamp || len(&target.volume.ready) != 0 { return 150; }
        cam.position.x = 22.0;
        ak_volume_update(&mut g,&*world,cam,lib,&mut target.volume,true,&mut prep,0);
        if prep.action != 3 || g.anchor.x != 22.0 || target.volume.pending { return 151; }
        return 0;
    }

    fn probe_gpu_cache() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default();
        app.view.aspect = 256.0/144.0;
        app.desk.no_gizmos = true;
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,64,8.0,17) { return 201; }
        ak_editor_frame_scene(&mut app);
        let mut view: AkViewport = zero<AkViewport>();
        view.mode = 2;
        let mut cold: U64 = 0;
        let mut vertices: U64 = 0;
        let mut saved: U64 = 0;
        for i in 0..6 {
            if i == 2 && !ak_land_sculpt(&mut app.doc,1,0.0,0.0,9.0,4.0) { return 202; }
            if i == 4 { app.doc.library.geometry_epoch = os_monotonic_ns(); }
            view.stamp.valid = false;
            view.frame.perf = zero<AkPerfDraw>();
            view.frame.perf.serial = cast<U64>(i+1);
            if !probe_view(&mut view,&app,256) { return 203; }
            let perf: AkPerfMemory = view.frame.perf.memory;
            let mut image: U64 = 0;
            for j in 0..len(&view.pass_.ids) {
                image = ak_sun_mix(image,cast<U64>(view.frame.pixels[j]) | (cast<U64>(view.pass_.ids[j]) << 32));
            }
            if i == 0 { cold = perf.upload; vertices = perf.vertices; }
            if vertices == 0 || vertices != perf.vertices { return 204; }
            if i%2 == 0 {
                if perf.upload < cold/2 || (i == 2 && image == saved) || (i == 4 && image != saved) { return 205; }
                saved = image;
            } else if perf.upload >= cold/2 || image != saved { return 206; }
        }
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 207; }
        ak_editor_frame_scene(&mut app);
        let selected: U32 = app.doc.live.selected.index;
        let slot: USize = app.doc.library.bindings[cast<USize>(selected)-1].material;
        let mut post: AkPost = ak_post_defaults();
        for i in 0..4 {
            if i == 1 { app.doc.library.materials[slot].surface.opacity = 0.45; }
            if i == 2 { app.doc.library.materials[slot].surface.opacity = 1.0; post.akari[7] = 2.0; }
            if i == 3 { post.akari[7] = 0.0; }
            if ak_vk_use_bloom(post) == (i == 2) { return 208; }
            app.doc.live.scene.world.post = post;
            view.stamp.valid = false;
            if !probe_view(&mut view,&app,256) || view.pass_.ids[72*256+128] != selected { return 209; }
        }
        os_console(utf8_bytes("Vulkan geometry reuse, sculpt, streaming, blended picking and bloom passed\n"),false);
        return 0;
    }

    // A changed camera can request up to four additional Vulkan passes for
    // shadow pages, virtual textures or GI history. Only requested passes may
    // render again. The next identical frame must hit the cache.
    fn probe_settled_view(target: &mut AkViewport, app: &AkEditor) -> Bool {
        let builds: U64 = target.gpu.builds;
        for i in 0..5 {
            let count: U64 = target.renders;
            let pending: Bool = target.gpu.refine;
            let passes: U32 = target.passes;
            if !ak_view_render(target,app,288,144) || target.gpu.builds != builds { return false; }
            if !pending { return target.renders == count && !target.gpu.refine; }
            if !target.active || target.renders != count+1 || target.passes != passes+1 { return false; }
        }
        return false;
    }

    // Geometry IDs are sampled before the FSR resolve. Only a silhouette
    // may cross a pixel center under a subpixel shift in either direction.
    fn probe_near_id(ids: &Buffer<U32>, width: USize, i: USize, id: U32) -> Bool {
        let x: USize = i%width;
        let y: USize = i/width;
        for v in saturating_sub(y,USize(1))..(y+2) {
            if v >= len(ids)/width { break; }
            for u in saturating_sub(x,USize(1))..(x+2) {
                if u < width && (*ids)[v*width+u] == id { return true; }
            }
        }
        return false;
    }

    fn probe_viewport(mode: U32) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default();
        app.view.aspect = 256.0/144.0;
        app.desk.no_gizmos = true;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 90; }
        ak_editor_frame_scene(&mut app);
        let id: AkEntityId = app.doc.live.selected;
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = mode;
        if !probe_view(&mut target,&app,256) || target.pass_.ids[72*256+128] != id.index { return 91; }
        if !probe_view(&mut target,&app,256) || target.renders != 1 { return 92; }
        app.doc.live.selected = zero<AkEntityId>();
        ak_view_press(&mut app,&target,128,72,1);
        if app.doc.live.selected.index != id.index { return 93; }
        app.view.yaw = app.view.yaw+15.0;
        if !probe_view(&mut target,&app,256) || target.renders != 2 { return 94; }
        if !ak_weather_edit(&mut app.doc,12,1.0) || !probe_view(&mut target,&app,256) || target.renders != 3 { return 95; }
        if mode == 2 && target.gpu.builds != 1 { return 96; }
        if !ak_post_edit(&mut app.doc,16,1.0) || !probe_view(&mut target,&app,256) || target.renders != 4 { return 97; }
        if !ak_post_edit(&mut app.doc,44,0.75) || !probe_view(&mut target,&app,256) { return 98; }
        if !ak_edit_history(&mut app.doc,false) || !probe_view(&mut target,&app,256) || target.renders != 6 { return 99; }
        if !ak_land_create(&mut app.doc,origin,64.0,64,10.0,17) { return 100; }
        ak_editor_frame_scene(&mut app);
        if !probe_view(&mut target,&app,256) { return 101; }
        app.view.aspect = 2.0;
        if !probe_view(&mut target,&app,288) || target.renders != 8 { return 102; }
        app.desk.game = true;
        if !ak_view_render(&mut target,&app,288,144) || target.renders != 9 || !probe_settled_view(&mut target,&app) { return 103; }
        let game_frames: U64 = target.renders;
        app.desk.game = false;
        if !probe_view(&mut target,&app,288) || target.renders != game_frames+1 || !probe_settled_view(&mut target,&app) { return 104; }
        if mode == 2 {
            let builds: U64 = target.gpu.builds;
            let yaw: F32 = app.view.yaw;
            ak_view_press(&mut app,&target,144,72,3);
            let scene_frames: U64 = target.renders;
            if !probe_view(&mut target,&app,288) || target.renders != scene_frames { return 112; }
            ak_drag_move(&mut app.drag,&mut app.view,&mut app.doc,157.0,75.0,144.0);
            if app.view.yaw == yaw || !probe_view(&mut target,&app,288) || target.renders != scene_frames+1 { return 113; }
            if !probe_settled_view(&mut target,&app) { return 114; }
            let moved_frames: U64 = target.renders;
            ak_drag_finish(&mut app.doc,&mut app.drag,true);
            if !probe_view(&mut target,&app,288) || target.renders != moved_frames || target.gpu.builds != builds { return 115; }
            app.drag = ak_drag_begin(app.view,1,144.0,72.0);
            app.drag.id = app.doc.live.selected;
            if ak_view_stamp(&app,mode).valid { return 116; }
            app.drag = zero<AkDrag>();
            let mut g: AkGraphics = ak_graphics_defaults();
            if !ak_graphics_assign(&mut g,13,96) { return 141; }
            app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
            ak_view_graphics(&mut target,g,app.doc.library.policy);
            if !probe_view(&mut target,&app,288) || target.gpu.builds != builds+1 { return 142; }
            if !ak_graphics_assign(&mut g,24,1) { return 143; }
            app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
            ak_view_graphics(&mut target,g,app.doc.library.policy);
            if !probe_view(&mut target,&app,288) || target.gpu.rt_enabled != target.gpu.rt_supported { return 144; }
            if !ak_graphics_assign(&mut g,26,1) { return 146; }
            app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
            ak_view_graphics(&mut target,g,app.doc.library.policy);
            if !probe_view(&mut target,&app,288) { return 147; }
            let rt_builds: U64 = target.gpu.builds;
            if !ak_graphics_assign(&mut g,27,84) || !ak_graphics_assign(&mut g,28,1) || !ak_graphics_assign(&mut g,31,0) { return 148; }
            app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
            ak_view_graphics(&mut target,g,app.doc.library.policy);
            for frame in 0..6 { if !probe_view(&mut target,&app,288) { return 149; } }
            if target.gpu.builds != rt_builds || target.gpu.refine { return 150; }
            app.doc.library.policy = app.gpu;
            ak_view_graphics(&mut target,ak_graphics_defaults(),app.gpu);
            if !probe_view(&mut target,&app,288) || target.gpu.rt_enabled { return 145; }
        }
        if mode == 3 {
            let mut parallel: AkViewport = zero<AkViewport>();
            parallel.mode = 3;
            ak_jobs_prepare(&mut app.doc.library.workers,5,144);
            if !probe_view(&mut parallel,&app,288) { return 106; }
            for i in 0..288*144 {
                if target.pass_.ids[i] != parallel.pass_.ids[i] || target.frame.pixels[i] != parallel.frame.pixels[i] { return 107; }
            }
            parallel.mode = 1;
            parallel.gpu.disabled = true;
            parallel.gpu.failure = AkVkStatus(-1003,"Vulkan virtual texture pool exhausted");
            if !probe_view(&mut parallel,&app,288) || !parallel.scaled || parallel.detail_at == 0 { return 108; }
            if !ak_text_equal(utf8_bytes(ak_studio_backend(&parallel)),utf8_bytes("CPU fallback")) { return 246; }
            let mut notices: AkDesk = zero<AkDesk>();
            ak_studio_report(&mut parallel,&mut notices);
            ak_studio_report(&mut parallel,&mut notices);
            if len(&notices.log) != 1 || !notices.log[0].error ||
                !ak_edit_equal(&notices.log[0].text,utf8_bytes("CPU fallback (-1003)   Vulkan virtual texture pool exhausted")) ||
                !ak_edit_equal(&parallel.fallback,slice(&notices.log[0].text,0,len(&notices.log[0].text))) { return 247; }
            parallel.detail_at = 1;
            if !probe_view(&mut parallel,&app,288) || parallel.scaled || parallel.detail_at != 0 { return 109; }
            if !probe_view(&mut parallel,&app,288) || parallel.renders != 3 { return 110; }
            parallel.pass_.orthographic = true;
            if ak_view_fallback(&parallel) { return 248; }
            parallel.pass_.orthographic = false;
            parallel.mode = 3;
            if ak_view_fallback(&parallel) { return 249; }
            parallel.mode = 1;
            parallel.first_submit = true;
            if !ak_text_equal(utf8_bytes(ak_studio_backend(&parallel)),utf8_bytes("Vulkan starting")) { return 250; }
            parallel.first_submit = false;
            let mut quality: AkGraphics = ak_graphics_defaults();
            if !ak_graphics_assign(&mut quality,9,512) { return 251; }
            ak_view_graphics(&mut parallel,quality,ak_graphics_policy(&quality,zero<AkGpuPolicy>()));
            if parallel.gpu.disabled || parallel.reported != 0 || len(&parallel.fallback) != 0 { return 252; }
        }
        if !ak_post_edit(&mut app.doc,62,1.0) || !probe_view(&mut target,&app,288) { return 240; }
        if !ak_post_edit(&mut app.doc,82,1.0) || !probe_view(&mut target,&app,288) { return 241; }
        if !ak_post_edit(&mut app.doc,83,1.0) || !ak_post_edit(&mut app.doc,62,2.0) ||
            !probe_view(&mut target,&app,288) { return 242; }
        if !ak_post_edit(&mut app.doc,15,0.0) || !probe_view(&mut target,&app,288) { return 243; }
        if !ak_post_edit(&mut app.doc,82,0.0) || !ak_post_edit(&mut app.doc,83,0.0) ||
            !probe_view(&mut target,&app,288) { return 244; }
        // A Game profile can enable FSR Native AA on an unfiltered scene.
        // Compare every ID again after a full eight-phase Halton cycle.
        let mut profile: AkGraphics = ak_graphics_defaults();
        let authored: AkPost = ak_post_defaults();
        if authored.values[13] != 0.0 || !ak_graphics_assign(&mut profile,42,2) { return 231; }
        let mut stable: Buffer<U32> = buffer<U32>(288*144);
        let mut phase: Buffer<U32> = buffer<U32>(288*144);
        let mut jitter: Bool = false;
        for k in 0..10 {
            if k == 0 { app.doc.live.scene.world.post = authored; }
            if k == 1 {
                app.doc.live.scene.world.post = ak_graphics_post(&profile,authored);
                if app.doc.live.scene.world.post.values[13] <= 0.0 { return 232; }
            }
            app.doc.library.canvas_time = cast<F64>(k)/60.0;
            target.stamp.valid = false;
            if !probe_view(&mut target,&app,288) { return 233; }
            if target.active && k != 0 {
                if len(&target.gpu.live) == 0 { return 234; }
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                if len(&session.frames) == 0 { return 234; }
                let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                let active: Bool = len(&frame.post.fsr) != 0 && ak_fsr_mode(frame.post.settings) == 1;
                if k == 1 { jitter = active; }
                if jitter != active { return 234; }
            } else if jitter { return 234; }
            for i in 0..len(&stable) {
                let current: U32 = target.pass_.ids[i];
                if k == 0 { stable[i] = current; }
                else if stable[i] != current && (!jitter || !probe_near_id(&stable,288,i,current) ||
                    !probe_near_id(&target.pass_.ids,288,i,stable[i])) { return 234; }
                if k == 1 { phase[i] = current; }
                if k == 9 && phase[i] != current { return 234; }
            }
        }
        app.view.yaw = app.view.yaw+10.0;
        if !probe_view(&mut target,&app,288) { return 235; }
        let mut moved: Bool = false;
        for i in 0..len(&stable) {
            if !probe_near_id(&stable,288,i,target.pass_.ids[i]) { moved = true; break; }
        }
        if !moved { return 236; }
        app.view.ortho = true;
        if !ak_view_render(&mut target,&app,288,144) || target.active || len(&target.pass_.ids) != 288*144 { return 105; }
        os_console(utf8_bytes("DLM viewport reuse, object IDs, sky, water, post, terrain, history, resize, Game and ortho passed\n"),false);
        return 0;
    }

    fn probe_retire(target: &mut AkViewport, app: &mut AkEditor) -> Bool {
        let start: U64 = os_monotonic_ns();
        let mut timeout: U64 = 10000000000;
        if target.gpu.presents == 0 { timeout = 120000000000; }
        while os_monotonic_ns()-start < timeout {
            let status: AkVkStatus = ak_view_ready(target,&mut app.perf);
            if status.result == 0 { return true; }
            if status.result != 1 && status.result != 2 { ak_view_failed(target,status); return false; }
            if !ak_screen_wait(&target.gpu) { return false; }
        }
        return false;
    }

    fn probe_scene_motion(terrain: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.view.aspect = 320.0/180.0;
        app.scanned = true; app.workers = 5;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,64,10.0,17) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(false,4000,8,38.0,-32768.0,32768.0,0.6,1.3)) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(false,4000,22,38.0,-32768.0,32768.0,0.6,1.3)) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(true,120,9,32.0,-32768.0,32768.0,0.65,1.35)) { return 171; }
        ak_editor_frame_scene(&mut app);
        app.view.distance = 9.0; app.view.focus = origin;
        ak_jobs_prepare(&mut app.doc.library.workers,5,8120);
        app.doc.live.scene.world.weather = ak_weather_default(); app.doc.live.scene.world.weather.water = true;
        app.doc.live.scene.world.post = ak_post_defaults();
        app.doc.live.scene.world.post.values[10] = 1.0; app.doc.live.scene.world.post.akari[3] = 1.0;
        app.doc.live.scene.world.post.akari[13] = 1.0;
        app.gpu.probes = 3;
        if !terrain { app.doc.live.selected = AkEntityId(1,1); }

        if app.play.active || app.desk.game || app.doc.live.selected.index == 0 { return 173; }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,1000,620);
        ak_view_attach(&mut target,surface);
        let r: AkWorkspace = ak_workspace(1000,620);
        if !ak_frame_resize(&mut canvas.frame,1000,620) { return 182; }
        ak_prof_open(&mut app.perf,0);
        for i in 0..24 {
            app.view.yaw = app.view.yaw+2.5; app.view.focus.x = app.view.focus.x-0.52;
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || !ak_view_direct(&target) || !target.active { return 184; }
            let result: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
            if (result.result != 0 && result.result != 1000001003) || !probe_retire(&mut target,&mut app) { return 198; }
            if app.perf.total != cast<U64>(i+1) || app.perf.samples[i].cpu[5] == 0 { return 199; }
            let s: &AkPerfSample = &app.perf.samples[i];
            if s.prep.view != 1 || s.prep.play || s.prep.selection != app.doc.live.selected.index ||
                s.prep.grid != 96 || s.prep.voxels == 0 { return 200; }
            let mut sum: U64 = 0;
            for k in 0..16 { sum = sum+s.prep.ns[k]; }
            if sum == 0 || sum > s.cpu[5] { return 201; }
        }
        let name: Buffer<U8> = ak_prof_filename(os_monotonic_ns());
        os_console(slice(&name,0,len(&name)),false); os_console(utf8_bytes("\n"),false);
        if !ak_prof_save(&app.perf,slice(&name,0,len(&name))) { return 202; }
        return 0;
    }

    fn probe_startup(resize_: Bool, fallback: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true;
        if !ak_edit_new(&mut app.doc,false) { return 214; }
        if fallback {
            let mut profile: AkGraphics = ak_graphics_defaults();
            profile.configured = true;
            for i in 32..47 { profile.values[i] = 2; }
            app.graphics.stored[0] = profile;
        }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2; target.background = true;
        let mut surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,1280,800);
        if fallback { surface[0] = 4; target.mode = 1; }
        ak_view_attach(&mut target,surface);
        let mut r: AkWorkspace = ak_workspace(1280,800);
        if !ak_frame_resize(&mut canvas.frame,1280,800) { return 215; }
        let begin: U64 = os_monotonic_ns();
        if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || len(&target.startup) != 1 ||
            target.active || len(&target.pass_.ids) == 0 || target.gpu.presents != 0 { return 216; }
        if fallback && (!target.scaled || len(&target.preview.hdr) != 0 || len(&target.preview.akari.pixels) != 0 ||
            app.doc.live.scene.world.post.enabled || app.doc.live.scene.world.weather.enabled) { return 230; }
        let first: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
        if first.result != 3 { return 217; }
        let mut log_: Buffer<U8> = ak_text_copy(utf8_bytes("Interactive preview ms "));
        ak_text_unsigned(&mut log_,(os_monotonic_ns()-begin)/1000000);
        // Input can change both the viewport and the scene while the job owns
        // a frozen layout. Never pass the new mesh library to the worker.
        let b: AkRect = r.divide[0];
        let dx: I32 = b.x+2;
        desk_pointer(&mut app,r,2,dx,170,1);
        desk_pointer(&mut app,r,4,dx+40,170,1);
        desk_pointer(&mut app,r,3,dx+40,170,1);
        if app.desk.dock.left != b.x+40 || app.desk.split != 0 { return 218; }
        if resize_ { r = ak_workspace_for(1280,800,app.desk.dock); }
        else { app.desk.dock = zero<AkDock>(); }
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 219; }
        ak_editor_frame_scene(&mut app);
        if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || len(&target.startup) != 1 { return 220; }
        let mut jobs: USize = 0;
        while len(&target.startup) != 0 {
            if os_monotonic_ns()-begin > 120000000000 { return 221; }
            if !ak_view_boot_poll(&mut target) { continue; }
            jobs = jobs+1;
            if jobs > 2 || target.stamp.valid || !ak_studio_draw(&mut canvas,&mut target,&mut app,r) { return 222; }
        }
        ak_text_append(&mut log_,utf8_bytes("  Startup ms "));
        ak_text_unsigned(&mut log_,(os_monotonic_ns()-begin)/1000000); push(&mut log_,U8(10));
        os_console(slice(&log_,0,len(&log_)),false);
        if fallback {
            if target.active || !target.gpu.disabled || target.gpu.failure.result != -1007 || jobs != 1 { return 223; }
            if !target.scaled || len(&target.preview.hdr) == 0 || target.preview.width*target.preview.height > 20480 ||
                app.doc.live.scene.world.post.enabled || app.doc.live.scene.world.weather.enabled { return 231; }
            return 0;
        }
        if !target.first_submit || target.active || target.gpu.presents != 0 { return 227; }
        app.view.yaw = app.view.yaw+7.0;
        if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || target.active || len(&target.pass_.ids) == 0 ||
            ak_view_present(&mut target,&mut app,&canvas.frame).result != 3 { return 228; }
        os_console(utf8_bytes("Camera edit drawn while first frame pending\n"),false);
        while target.first_submit {
            if os_monotonic_ns()-begin > 120000000000 || ak_view_ready(&mut target,&mut app.perf).result != 0 { return 229; }
        }
        if target.stamp.valid || !ak_studio_draw(&mut canvas,&mut target,&mut app,r) ||
            !ak_view_direct(&target) || target.gpu.builds != 1 || resize_ != (jobs == 2) { return 224; }
        let shown: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
        if shown.result != 0 || !probe_retire(&mut target,&mut app) || target.gpu.presents != 1 { return 225; }
        let pick: AkVkStatus = ak_view_request_id(&mut target,r.viewport.w/2,r.viewport.h/2);
        if pick.result != 0 || !probe_retire(&mut target,&mut app) || !ak_view_resolve_id(&mut target) ||
            ak_view_index(&target,r.viewport.w/2,r.viewport.h/2) != app.doc.live.selected.index { return 226; }
        ak_view_attach(&mut target,zero<Array<USize,5>>());
        return 0;
    }

    fn probe_pipeline(limit: U32) -> I32 {
        if ak_view_deadline(0,40,16) != 56 || ak_view_deadline(56,58,16) != 72 ||
            ak_view_deadline(72,150,16) != 166 || ak_view_deadline(166,170,0) != 0 ||
            ak_view_delay(33000001,32000000) != 2 || ak_view_delay(123,456) != 0 { return 180; }
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.graphics.limit = limit;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 181; }
        ak_editor_frame_scene(&mut app);
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,1280,800);
        ak_view_attach(&mut target,surface);
        let r: AkWorkspace = ak_workspace(1280,800);
        if !ak_frame_resize(&mut canvas.frame,1280,800) { return 182; }
        let full: U64 = 1280*800*4;
        let mut submitted: U64 = 0;
        target.gpu.defer_present = true;
        for i in 0..11 {
            for j in 0..cast<USize>(limit) {
                if j != 0 {
                    // Retire only the scene, leaving the first composite in the FIFO.
                    unsafe {
                        let session: &mut AkViewSession = resource_get_mut(&mut target.gpu.live[0]);
                        let host: &AkVkWindow = resource_get(&session.host[0]);
                        let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
                        if ak_vk_deferred_wait(&host.loader.api,frame,10000000000).result != 0 { return 183; }
                    }
                }
                app.view.yaw = app.view.yaw+0.9;
                if i == 1 { target.resize_at = 1; } else { target.resize_at = 0; }
                if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || canvas.frame.paint.active == (i == 1) { return 184; }
                if target.frame.paint.active != canvas.frame.paint.active || len(&target.frame.paint.rows) != 0 ||
                    (i != 1 && len(&target.frame.paint.draws) == 0) { return 210; }
                let start: U64 = os_monotonic_ns();
                while true {
                    let result: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
                    if result.result == 0 || result.result == 1000001003 { break; }
                    if (result.result != 1 && result.result != 2) || os_monotonic_ns()-start > 10000000000 { return 185; }
                }
                submitted = submitted+1;
                if i == 1 {
                    if target.gpu.ui_bytes != full || target.gpu.ui_quads != 0 { return 186; }
                } else if target.gpu.ui_bytes >= full/4 || target.gpu.ui_quads == 0 { return 187; }
            }
            if ak_view_present(&mut target,&mut app,&canvas.frame).result != 2 ||
                ak_view_request_id(&mut target,r.viewport.w/2,r.viewport.h/2).result == 0 { return 188; }
            if !probe_retire(&mut target,&mut app) || target.gpu.presents != submitted || target.gpu.builds != 1 { return 189; }
        }
        let mut capacity: U64 = 0;
        unsafe {
            let session: &AkViewSession = resource_get(&target.gpu.live[0]);
            let screen: &AkEditorScreen = &session.screens[0];
            if len(&screen.ring) != cast<USize>(limit) || screen.count != 0 || len(&session.frames) != 1 { return 190; }
            for i in 0..len(&screen.ring) { capacity = capacity+resource_get(&screen.ring[i].ui).bytes; }
            if capacity >= full { return 191; }
        }
        let point: AkViewPoint = ak_view_project(ak_view_camera(app.view),false,cast<F32>(r.viewport.w),cast<F32>(r.viewport.h),origin);
        if !point.visible || ak_view_request_id(&mut target,cast<I32>(floor(point.x)),cast<I32>(floor(point.y))).result != 0 { return 192; }
        if !probe_retire(&mut target,&mut app) || !ak_view_resolve_id(&mut target) ||
            target.hit.id != app.doc.live.selected.index { return 193; }
        if limit == 2 {
            unsafe {
                let session: &mut AkViewSession = resource_get_mut(&mut target.gpu.live[0]);
                let host: &AkVkWindow = resource_get(&session.host[0]);
                let device: &AkVkDevice = resource_get(&host.device);
                let api: &AkVkApi = &host.loader.api;
                let frame: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
                let policy: AkGpuPolicy = zero<AkGpuPolicy>();
                let base_: U32 = ak_shadow_rows(policy);
                if ak_vk_local_atlas(api,device,frame,policy,6).result != 0 || frame.sun.extent.height != base_+256 { return 194; }
                let small: U64 = resource_get(&frame.images.shadow).bytes;
                if ak_vk_local_atlas(api,device,frame,policy,32).result != 0 || frame.sun.extent.height != base_+1024 { return 195; }
                let large: U64 = resource_get(&frame.images.shadow).bytes;
                for i in 0..119 {
                    if ak_vk_local_atlas(api,device,frame,policy,1).result != 0 || frame.sun.extent.height != base_+1024 { return 196; }
                }
                if ak_vk_local_atlas(api,device,frame,policy,1).result != 0 || frame.sun.extent.height != base_+256 ||
                    resource_get(&frame.images.shadow).bytes != small { return 197; }
                let mut sizes: Buffer<U8> = ak_text_copy(utf8_bytes("Shadow atlas bytes 32 faces="));
                ak_text_unsigned(&mut sizes,large);
                ak_text_append(&mut sizes,utf8_bytes(" 6 faces=")); ak_text_unsigned(&mut sizes,small);
                push(&mut sizes,U8(10)); os_console(slice(&sizes,0,len(&sizes)),false);
            }
        }
        let last: U64 = target.gpu.ui_bytes;
        for i in 0..cast<USize>(limit) {
            let result: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
            if (result.result != 0 && result.result != 1000001003) || !probe_retire(&mut target,&mut app) { return 198; }
        }
        if target.gpu.ui_bytes != 0 { return 199; }
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("Vulkan UI slots="));
        ak_text_unsigned(&mut message,cast<U64>(limit));
        ak_text_append(&mut message,utf8_bytes(" presents=")); ak_text_unsigned(&mut message,target.gpu.presents);
        ak_text_append(&mut message,utf8_bytes(" quads=")); ak_text_unsigned(&mut message,cast<U64>(target.gpu.ui_quads));
        ak_text_append(&mut message,utf8_bytes(" upload=")); ak_text_unsigned(&mut message,last);
        ak_text_append(&mut message,utf8_bytes(" repeated=")); ak_text_unsigned(&mut message,target.gpu.ui_bytes);
        ak_text_append(&mut message,utf8_bytes(" reserved=")); ak_text_unsigned(&mut message,capacity);
        push(&mut message,U8(10)); os_console(slice(&message,0,len(&message)),false);
        // A live swapchain must display the CPU library canvas. Handle Esc
        // before retiring its submission, then resume the same scene.
        let prior: U64 = target.gpu.presents; let chains: U64 = target.gpu.chains;
        desk_click(&mut app,r,ak_tex_tab(r));
        let side: I32 = ak_tex_side(r.viewport);
        desk_click(&mut app,r,AkRect(r.viewport.x+3+2*(side/3),r.viewport.y+68,side/3-4,25));
        if app.tex.tab != 2 || !ak_studio_draw(&mut canvas,&mut target,&mut app,r) ||
            canvas.frame.paint.active || target.region.w != 0 { return 200; }
        let library: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
        if library.result != 0 || target.gpu.ui_bytes != full || target.gpu.presents != prior { return 201; }
        desk_key(&mut app,r,0x1ff1b);
        if app.tex.tab != 0 || !app.tex.open || !probe_retire(&mut target,&mut app) || target.gpu.presents != prior+1 { return 202; }
        desk_key(&mut app,r,0x1ff1b);
        if app.tex.open || !ak_studio_draw(&mut canvas,&mut target,&mut app,r) ||
            ak_view_present(&mut target,&mut app,&canvas.frame).result != 0 || !probe_retire(&mut target,&mut app) ||
            target.gpu.presents != prior+2 || target.gpu.chains != chains { return 203; }
        ak_view_attach(&mut target,zero<Array<USize,5>>());
        return 0;
    }

    fn probe_present() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.desk.no_gizmos = true; app.scanned = true;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 151; }
        ak_editor_frame_scene(&mut app);
        let id: AkEntityId = app.doc.live.selected;
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        ak_prof_open(&mut app.perf,0);
        let surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,960,640);
        ak_view_attach(&mut target,surface);
        for i in 0..20 {
            let mut r: AkWorkspace = ak_workspace(960,640);
            if i >= 12 { r = ak_workspace(1003,653); }
            if !ak_frame_resize(&mut canvas.frame,cast<USize>(r.width),cast<USize>(r.height)) { return 152; }
            if i < 10 { app.view.yaw = app.view.yaw+0.9; }
            if i == 2 { target.gpu.defer_present = true; }
            if i == 13 { app.desk.game = true; }
            if i == 14 { app.desk.game = false; app.view.ortho = true; }
            if i == 15 { app.view.ortho = false; app.desk.no_grid = true; }
            if i == 16 {
                app.doc.live.scene.world.post = ak_post_defaults();
                app.doc.live.scene.world.post.film[6] = 0.625;
                app.doc.live.scene.world.post.values[13] = 0.9;
                app.doc.live.scene.world.post.values[15] = 5.0;
                app.doc.live.scene.world.post.optics[7] = 0.35;
                app.doc.live.scene.world.post.optics[11] = 0.17;
                app.doc.live.scene.world.post.optics[15] = 0.42;
                app.doc.live.scene.world.weather = ak_weather_default();
                app.doc.live.scene.world.weather.water = true;
                target.stamp.valid = false;
            }
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) { return 153; }
            if i != 14 && (!ak_view_direct(&target) || len(&target.pass_.ids) != 0 || target.region.w < 1) { return 154; }
            if i == 14 && (target.active || target.region.w != 0) { return 155; }
            if i < 10 && target.gpu.builds != 1 { return 156; }
            if i == 10 && target.renders != 10 { return 157; }
            unsafe {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                if !frame.pick.preview || resource_get(&frame.readback).buffer_ != ak_vk_null() || frame.read_map.address_ != ak_vk_null() { return 158; }
            }
            let previous: U64 = app.perf.rate.last;
            let start: U64 = os_monotonic_ns();
            while true {
                let status: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
                if status.result == 0 || status.result == 1000001003 { break; }
                if (status.result != 1 && status.result != 2 && status.result != -1000001004) ||
                    os_monotonic_ns()-start > 10000000000 { ak_view_failed(&mut target,status); return 159; }
            }
            if !probe_retire(&mut target,&mut app) { return 160; }
            if target.gpu.presents != cast<U64>(i)+1 { return 169; }
            if !app.perf.rate.started || app.perf.rate.last <= previous { return 170; }
            if i == 10 || i == 11 || i == 17 {
                let mut x: I32 = r.viewport.w/2; let mut y: I32 = r.viewport.h/2;
                let mut expected: U32 = id.index;
                if i == 11 { x = 0; y = 0; expected = 0; }
                if ak_view_request_id(&mut target,x,y).result != 0 || ak_view_resolve_id(&mut target) { return 161; }
                if !probe_retire(&mut target,&mut app) || !ak_view_resolve_id(&mut target) { return 162; }
                if ak_view_index(&target,x,y) != expected { return 163; }
                ak_view_press(&mut app,&target,x,y,1);
                if app.doc.live.selected.index != expected { return 164; }
            }
        }
        if target.gpu.presents != 20 || target.gpu.picks != 3 || target.gpu.chains != 2 { return 165; }
        if app.perf.frames != 20 { return 167; }
        for i in 0..len(&app.perf.samples) {
            let s: &AkPerfSample = &app.perf.samples[i];
            if s.cpu[8] != 0 || s.cpu[9] != 0 || (i != 14 && s.cpu[12] == 0) { return 168; }
        }
        ak_view_attach(&mut target,zero<Array<USize,5>>());
        os_console(utf8_bytes("20 Vulkan presents, 2 swapchains, camera reuse, 3 asynchronous texels, Film, 2D and Game passed\n"),false);
        return 0;
    }

    // Exercise the same Game profile and draft edits as the Graphics panel.
    // Use resource and upload invariants instead of machine-dependent timings.
    fn probe_pine() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default();
        app.view.aspect = 256.0/144.0;
        app.view.distance = 13.0; app.view.pitch = 0.0;
        app.view.focus = ak_world_make(0.0,2.4,0.0,1024.0);
        app.desk.no_gizmos = true;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:pine")) { return 240; }
        app.doc.library.policy.lod_override = true;
        app.doc.library.policy.error_px = 8.0;
        let tree: U32 = app.doc.live.selected.index;
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        for i in 0..16 {
            app.view.yaw = cast<F32>(i)*22.5;
            if !probe_view(&mut target,&app,256) || target.pass_.ids[72*256+128] != tree { return 241; }
            if target.pass_.ids[51*256+115] != 0 || target.pass_.ids[51*256+141] != 0 { return 242; }
            let mut covered: USize = 0;
            for j in 0..len(&target.pass_.ids) { if target.pass_.ids[j] == tree { covered = covered+1; } }
            if covered < 380 || covered > 1220 { return 243; }
        }
        app.doc.live.selected = zero<AkEntityId>();
        ak_view_press(&mut app,&target,128,72,1);
        if app.doc.live.selected.index != tree || target.gpu.builds != 1 { return 244; }
        os_console(utf8_bytes("Pine picking, coverage and empty corners at 16 azimuths passed\n"),false);
        return 0;
    }

    fn probe_foliage(clustered: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.gpu.no_clusters = !clustered;
        app.view = ak_view_default(); app.scanned = true; app.desk.game = true;
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let mut canvas: AkCanvas = ak_canvas_new();
        let r: AkWorkspace = ak_workspace(960,640);
        if !ak_frame_resize(&mut canvas.frame,960,640) || !ak_edit_new(&mut app.doc,false) { return 170; }
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_land_create(&mut app.doc,origin,64.0,64,10.0,17) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(false,480,8,38.0,-32768.0,32768.0,0.6,1.3)) ||
            !ak_land_scatter(&mut app.doc,AkPlantBand(true,80,9,32.0,-32768.0,32768.0,0.65,1.35)) { return 171; }
        ak_editor_frame_scene(&mut app);
        app.doc.live.scene.world.weather = ak_weather_default();
        let mut g: AkGraphics = ak_graphics_defaults();
        g.configured = true; g.values[0] = 1; g.values[8] = 1; g.values[19] = 1; g.values[20] = 1;
        for i in 24..27 { g.values[i] = 1; }
        for i in 32..48 { g.values[i] = 2; }
        g.values[37] = 1; g.values[43] = 1; g.values[45] = 1; g.values[47] = 1;
        app.graphics.stored[1] = g;
        ak_graphics_open(&mut app.graphics,true);
        let mut passes: USize = 0;
        for i in 0..16 {
            if i != 1 && i < 13 { app.doc.library.canvas_time = cast<F64>(i)*0.016; }
            if i == 3 { app.graphics.draft[1].values[25] = 0; }
            if i == 4 { app.graphics.draft[1].values[25] = 1; }
            if i == 5 { app.graphics.draft[1].values[37] = 2; }
            if i == 6 { app.graphics.draft[1].values[37] = 1; }
            if i == 7 { app.graphics.draft[1].values[42] = 1; }
            if i == 8 { app.graphics.draft[1].values[42] = 2; }
            if i == 9 { app.graphics.draft[1].values[14] = 0; }
            if i == 11 { app.doc.live.scene.world.weather.hour = 7.0; }
            if i == 13 { app.graphics.draft[1].values[27] = 84; }
            if i == 14 { app.doc.live.scene.world.entities[0].transform.value.rotation.y = 1.0; }
            if i == 15 { app.doc.library.canvas_time = 1.1; }
            target.stamp.valid = false;
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || !target.active || target.gpu.builds != 1 { return 172; }
            if !target.gpu.gi_supported { os_console(utf8_bytes("RTGI device required\n"),true); return 173; }
            unsafe {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                let state: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                let stats: AkPerfRays = state.rt.stats;
                // Count wind phases independently of the ray packet.
                let mut used: Array<Bool,514> = zero<Array<Bool,514>>();
                let mut grass: USize = 0; let mut pine: USize = 0;
                for row in 0..len(&app.doc.library.bindings) {
                    let mesh: USize = app.doc.library.bindings[row].mesh;
                    if mesh != 8 && mesh != 9 { continue; }
                    let y: F32 = app.doc.live.scene.world.entities[row].transform.value.scale.y;
                    let phase: USize = (mesh-8)*257+cast<USize>(floor(y*64.0+0.5));
                    if used[phase] { continue; }
                    used[phase] = true;
                    if mesh == 8 { grass = grass+1; } else { pine = pine+1; }
                }
                if i == 0 {
                    let mut line: Buffer<U8> = buffer<U8>(0);
                    ak_prof_value(&mut line,"Foliage BLAS with terrain ",cast<U64>(stats.blas));
                    ak_prof_value(&mut line," grass ",cast<U64>(grass)); ak_prof_value(&mut line," pine ",cast<U64>(pine));
                    push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
                }
                let mut moving: USize = grass+pine;
                let mut instances: USize = 561;
                if grass == 0 || pine == 0 { return 174; }
                if clustered {
                    // Four grass materials (119,113,129,119) form five procedural
                    // batches of at most 128 boxes. All 80 pines still use wind.
                    let mut boxes: USize = 0;
                    let mut clusters: USize = 0;
                    let mut trees: USize = 0;
                    let mut terrain: USize = 0;
                    for k in 0..stats.blas {
                        let shape: AkRayShape = state.rt.builds[k].shape;
                        if shape.procedural {
                            if shape.wind || shape.primitives == 0 || shape.primitives > 128 { return 183; }
                            clusters = clusters+1;
                            boxes = boxes+shape.primitives;
                        } else if shape.wind {
                            if shape.primitives != 112 { return 184; }
                            trees = trees+1;
                        } else {
                            if shape.primitives != 64*64*2 { return 185; }
                            terrain = terrain+1;
                        }
                    }
                    if clusters != 5 || boxes != 480 || trees != pine || terrain != 1 { return 186; }
                    instances = 1+clusters+80;
                    moving = pine;
                    if stats.blas != 1+clusters+pine || state.rt.groups != cast<U32>(2*pine) { return 174; }
                } else if stats.blas != grass+pine+1 || state.rt.groups != cast<U32>(grass+2*pine) { return 174; }
                if stats.instances != instances { return 174; }
                if (i == 3 && stats.mode != 5) || (i != 3 && stats.mode != 7) || state.post.ray_film != (i != 3) { return 175; }
                if i == 0 { passes = len(&state.post.passes); }
                else {
                    let parked: Bool = i == 1 || i == 13 || i == 14;
                    if stats.builds != 0 || (parked && stats.refits != 0) || (!parked && stats.refits != moving) { return 176; }
                    if stats.upload > cast<U64>(instances)*64+16 || state.rt.prefix != (i == 3 || i == 4 || i == 13) { return 177; }
                }
                if (i == 2 || i == 10 || i == 12 || i >= 14) && stats.gi.history == 0 { return 178; }
                if i == 11 && (stats.gi.history != 0 || stats.gi.reset != 3) { return 179; }
                let mut expected: USize = passes;
                if i == 5 { expected = expected+4; }
                if i == 7 { expected = expected-2; }
                if len(&state.post.passes) != expected { return 180; }
                // Frame 14 turns only the camera. The TLAS stays in cell space.
                if i == 14 && (stats.tlas != 0 || stats.upload != 0) { return 181; }
                if i == 15 && (len(&state.akari.volume.links) == 0 || state.akari.volume.seconds != 1.1) { return 182; }
            }
        }
        os_console(utf8_bytes("Foliage refits, RTGI history, daylight cut and live graphics edits passed\n"),false);
        return 0;
    }

    fn probe_number(app: &mut AkEditor, f: USize, raw: Utf8) -> Bool {
        app.field_ = f; app.text = ak_text_copy(utf8_bytes(raw));
        return ak_editor_commit_text(app);
    }

    fn probe_numbers() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults();
        if !ak_edit_new(&mut app.doc,false) { return 180; }
        for k in 0..62 {
            if k == 57 { continue; }
            if !probe_number(&mut app,168+k,"1e20") || !probe_number(&mut app,168+k,"-999999.25") ||
                !probe_number(&mut app,168+k,"1,58") || !ak_post_valid(app.doc.live.scene.world.post) { return 181; }
        }
        if !probe_number(&mut app,181,"0.85") || app.doc.live.scene.world.post.values[13] != 0.85 ||
            !probe_number(&mut app,181,"1") || app.doc.live.scene.world.post.values[13] != ak_fsr_value(1) ||
            !probe_number(&mut app,181,"1,58") || app.doc.live.scene.world.post.values[13] != ak_fsr_value(2) { return 181; }
        for k in 0..11 {
            if !probe_number(&mut app,157+k,"1e20") || !probe_number(&mut app,157+k,"-999999.25") ||
                !ak_weather_valid(app.doc.live.scene.world.weather) { return 182; }
        }
        if !probe_number(&mut app,169,"1.7") || app.doc.live.scene.world.post.values[1] != 2.0 ||
            !probe_number(&mut app,208,"12") || !probe_number(&mut app,209,"-12") ||
            !ak_post_valid(app.doc.live.scene.world.post) { return 183; }
        if !probe_number(&mut app,15,"10000") || !probe_number(&mut app,16,"-1") ||
            app.doc.live.scene.world.entities[0].camera.near >= app.doc.live.scene.world.entities[0].camera.far { return 184; }
        let rev: U64 = app.doc.live.revision;
        let bad: Array<Utf8,8> = array<Array<Utf8,8>>("","-","1e","NaN","Inf","2.1,2","1.2m","1e9999");
        for j in 0..8 {
            if probe_number(&mut app,168,bad[j]) || app.field_ != 0 || app.doc.live.revision != rev { return 185; }
        }
        if probe_number(&mut app,225,"1") || app.field_ != 0 || app.doc.live.revision != rev { return 186; }
        let r: AkWorkspace = ak_workspace(1440,900);
        app.sky_panel = true; app.sky_page = 1;
        let box_: AkRect = ak_sky_control(r.viewport,0);
        let x: I32 = box_.x+8;
        let y: I32 = box_.y+8;
        let start: F32 = app.doc.live.scene.world.post.values[0];
        for i in 0..2 {
            desk_pointer(&mut app,r,2,x,y,1);
            if app.number.field_ != 168 { return 187; }
            desk_pointer(&mut app,r,4,x+23,y,1);
            desk_pointer(&mut app,r,4,x+48,y,1);
            if app.doc.live.revision != rev || !app.number.moved { return 188; }
            if i == 0 { desk_key(&mut app,r,0x1ff1b); }
            else { desk_pointer(&mut app,r,3,x+48,y,1); }
            if app.field_ != 0 || app.doc.live.revision != rev+cast<U64>(i) { return 189; }
        }
        if app.doc.live.scene.world.post.values[0] <= start || !ak_edit_history(&mut app.doc,false) ||
            app.doc.live.scene.world.post.values[0] != start { return 190; }
        let vp: AkRect = r.viewport;
        if !ak_post_click(&mut app,vp,vp.x+210,vp.y+326) || app.sky_page != 9 { return 211; }
        if !ak_post_click(&mut app,vp,vp.x+115,vp.y+326) || app.doc.live.scene.world.post.optics[2] <= 1.0 ||
            app.doc.live.scene.world.post.optics[3] <= 0.0 { return 212; }
        if !ak_post_click(&mut app,vp,vp.x+213,vp.y+326) || app.doc.live.scene.world.post.optics[0] != 2.0 ||
            app.doc.live.scene.world.post.optics[1] != 1.5 || app.doc.live.scene.world.post.optics[3] != 0.0 { return 213; }
        if !ak_post_click(&mut app,vp,vp.x+140,vp.y+60) || app.sky_page != 10 ||
            !ak_post_click(&mut app,vp,vp.x+83,vp.y+320) || app.doc.live.scene.world.post.optics[7] <= 0.0 { return 214; }
        if !ak_post_click(&mut app,vp,vp.x+180,vp.y+60) || app.sky_page != 11 ||
            !ak_post_click(&mut app,vp,vp.x+83,vp.y+320) || app.doc.live.scene.world.post.optics[15] <= 0.0 { return 215; }
        if !ak_post_click(&mut app,vp,vp.x+230,vp.y+320) || app.doc.live.scene.world.post.optics[15] != 0.0 ||
            app.doc.live.scene.world.post.optics[7] <= 0.0 { return 216; }
        for k in 0..20 {
            if !probe_number(&mut app,830+k,"1e20") || app.doc.live.scene.world.post.optics[k] != ak_optic_limit(k,true) ||
                !probe_number(&mut app,830+k,"-999999.25") || app.doc.live.scene.world.post.optics[k] != ak_optic_limit(k,false) ||
                !probe_number(&mut app,830+k,"1,58") || !ak_post_valid(app.doc.live.scene.world.post) { return 217; }
        }
        app.sky_page = 5;
        let manual: AkPost = app.doc.live.scene.world.post;
        let r_: AkRect = ak_sky_control(vp,2);
        if !ak_post_click(&mut app,vp,vp.x+40,r_.y+8) || !app.doc.live.scene.world.post.autofocus { return 218; }
        if !ak_post_click(&mut app,vp,r_.x+92,r_.y+8) || app.doc.live.scene.world.post.values[14] != manual.values[14] { return 219; }
        app.sky_page = 9;
        if !ak_post_click(&mut app,vp,vp.x+40,r_.y-20) || app.doc.live.scene.world.post.autofocus ||
            app.doc.live.scene.world.post.values[14] != manual.values[14] ||
            app.doc.live.scene.world.post.values[15] != manual.values[15] { return 220; }
        app.sky_page = 1;
        return 0;
    }

    fn probe_land(mode: U32) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults(); app.scanned = true;
        let r: AkWorkspace = ak_workspace(1600,960);
        let vp: AkRect = r.viewport;
        app.view.aspect = cast<F32>(vp.w)/cast<F32>(vp.h);
        if !ak_edit_new(&mut app.doc,false) { return 191; }
        desk_click(&mut app,r,ak_land_button(vp,0));
        desk_click(&mut app,r,ak_land_row(vp,4,1,2));
        if !app.land.open || !ak_land_selected(&app.doc) || app.terrain.preview.height != 5 { return 192; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let center: USize = 32*65+32;
        let x: I32 = vp.x+vp.w/2;
        let y: I32 = vp.y+vp.h/2;
        let before: U64 = app.doc.live.revision;
        for i in 0..2 {
            desk_pointer(&mut app,r,2,x,y,1);
            desk_pointer(&mut app,r,4,x+60,y,1);
            if !app.terrain.changed || len(&app.terrain.stamps) < 3 || app.doc.live.revision != before { return 193; }
            if i == 0 { desk_key(&mut app,r,0x1ff1b); }
            else { desk_pointer(&mut app,r,3,x+60,y,1); }
            if app.terrain.drag != 0 || app.doc.live.revision != before+cast<U64>(i) { return 194; }
        }
        if app.doc.live.scene.world.entities[slot].terrain.heights[center] <= 0.0 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.heights[center] != 0.0 { return 195; }
        desk_click(&mut app,r,ak_land_tab(vp,1));
        let initial: U64 = app.doc.live.revision;
        desk_click(&mut app,r,ak_paint_header(vp,2));
        if app.terrain.layer != 1 || app.terrain.paint_pending != 2 || app.doc.live.revision != initial { return 196; }
        let mut soil: AkImage = AkImage(1,1,buffer<U32>(1),true);
        soil.pixels[0] = 0xff1a3898;
        if !ak_paint_layer_image(&mut app.doc,&soil,1,0) { return 196; }
        ak_land_rebase(&app.doc,&mut app.terrain);
        desk_click(&mut app,r,ak_paint_row(vp,1));
        if app.terrain.paint_pending != 0 || app.terrain.layer != 1 { return 196; }
        desk_pointer(&mut app,r,2,x,y,1); desk_pointer(&mut app,r,3,x,y,1);
        if len(&app.doc.live.scene.world.entities[slot].terrain.paint) != 4225 ||
            app.doc.live.scene.world.entities[slot].terrain.paint[center] == 0 { return 196; }
        let b: AkMeshBinding = app.doc.library.bindings[slot];
        let image: USize = app.doc.library.materials[b.material].texture.index;
        if image == 0 || len(&app.doc.library.textures[image].levels) < 2 { return 197; }
        let old_pixel: U32 = app.doc.library.textures[image].pixels[256*513+256];
        let old_assets: U64 = app.doc.live.assets;
        desk_click(&mut app,r,ak_paint_row(vp,0));
        desk_pointer(&mut app,r,2,x,y,1); desk_pointer(&mut app,r,3,x,y,1);
        if app.doc.live.assets == old_assets || app.doc.library.textures[image].pixels[256*513+256] == old_pixel ||
            !ak_edit_history(&mut app.doc,false) || app.doc.library.textures[image].pixels[256*513+256] != old_pixel { return 233; }
        if len(&app.doc.library.meshes[9].levels) != 2 || len(&app.doc.library.meshes[b.mesh].levels) != 5 ||
            len(&app.doc.library.meshes[b.mesh].patches) != 1 || len(&app.doc.library.meshes[b.mesh].blocks) != 64 { return 198; }
        for m in 9..len(&app.doc.library.meshes) {
            let mesh: &AkMesh = &app.doc.library.meshes[m];
            for i in 0..len(&mesh.levels) {
                if len(&mesh.levels[i].indices) >= len(&mesh.indices) { return 199; }
                for j in 0..len(&mesh.levels[i].indices) {
                    if cast<USize>(mesh.levels[i].indices[j]) >= len(&mesh.vertices) { return 200; }
                }
            }
        }
        desk_click(&mut app,r,ak_land_tab(vp,4));
        if app.terrain.page != 4 || ak_land_link(&mut app.terrain,4,3,0) || app.terrain.nodes[2].a != 1 { return 201; }
        let board: AkRect = ak_land_board(vp);
        let src: AkRect = ak_land_port(ak_land_node_box(&app.terrain,board,app.terrain.nodes[1]),2);
        let dst: AkRect = ak_land_port(ak_land_node_box(&app.terrain,board,app.terrain.nodes[2]),0);
        desk_pointer(&mut app,r,2,src.x+6,src.y+7,1);
        desk_pointer(&mut app,r,3,dst.x+6,dst.y+7,1);
        if app.terrain.nodes[2].a != 2 || !ak_land_link(&mut app.terrain,1,3,0) { return 202; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1600,960) { return 203; }
        ak_land_draw(&mut canvas,&app,vp);
        desk_click(&mut app,r,ak_land_action(vp,0));
        if len(&app.doc.live.scene.world.entities[slot].terrain.nodes) != 7 { return 204; }
        let mut image_: AkImage = AkImage(2,2,buffer<U32>(4),true);
        image_.pixels[0] = 0xff228844; image_.pixels[1] = 0xffececec;
        image_.pixels[2] = 0xff000000; image_.pixels[3] = 0xffffffff;
        if !ak_land_image(&mut app.doc,&image_,1,8.0) { return 215; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return 205; }
        let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if parsed.status != 0 || len(&parsed.scene.world.entities[slot].terrain.paint) != 4225 ||
            len(&parsed.scene.world.entities[slot].terrain.nodes) != 7 { return 206; }
        let layers: &Buffer<AkLandLayer> = &parsed.scene.world.entities[slot].terrain.layers;
        if len(layers) != 1 || layers[0].channel != 1 || len(&layers[0].pixels) != 16384 ||
            layers[0].pixels[0] != 0x228844 || layers[0].pixels[16383] != 0xffffff { return 216; }
        let mut saved: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&parsed.scene,&mut saved) != 0 || !ak_edit_equal(&bytes,slice(&saved,0,len(&saved))) { return 207; }
        let mut target: AkViewport = zero<AkViewport>(); target.mode = mode;
        if !probe_view(&mut target,&app,256) { return 208; }
        if !ak_land_neighbor(&mut app.doc,2) { return 209; }
        let other: USize = cast<USize>(app.doc.live.selected.index)-1;
        let mut tile: AkTerrain = ak_terrain_copy(&app.doc.live.scene.world.entities[other].terrain);
        tile.heights[65] = 9.0;
        if !ak_land_publish(&mut app.doc,move tile) || app.doc.live.scene.world.entities[slot].terrain.heights[129] != 9.0 { return 210; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[slot].terrain.heights[129] == 9.0 { return 211; }
        if !ak_land_neighbor(&mut app.doc,1) || app.doc.live.selected.index != cast<U32>(slot+1) { return 212; }
        app.terrain.page = 2; app.terrain.trees = false;
        push(&mut app.terrain.stamps,AkVec3(0.0,4.0,0.0));
        app.terrain.values[6] = 90.0;
        let count: USize = len(&app.doc.live.scene.world.order);
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || len(&app.doc.live.scene.world.order) <= count { return 213; }
        app.terrain.erase = true;
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || len(&app.doc.live.scene.world.order) != count { return 214; }
        if !ak_land_image(&mut app.doc,&image_,4,8.0) || app.doc.live.scene.world.entities[slot].terrain.heights[4224] != 8.0 ||
            !ak_land_reset_layer(&mut app.doc,1) || len(&app.doc.live.scene.world.entities[slot].terrain.layers) != 0 { return 217; }
        if !ak_land_neighbor(&mut app.doc,4) { return 224; }
        let north: USize = cast<USize>(app.doc.live.selected.index)-1;
        if !ak_land_neighbor(&mut app.doc,2) { return 225; }
        let diagonal: USize = cast<USize>(app.doc.live.selected.index)-1;
        if !ak_land_neighbor(&mut app.doc,3) || !ak_land_neighbor(&mut app.doc,1) ||
            app.doc.live.selected.index != cast<U32>(slot+1) { return 226; }
        ak_land_preset(&app.doc,&mut app.terrain);
        if len(&app.terrain.adjacent) != 3 || !ak_land_bake(&mut app.doc,&app.terrain,false,true) { return 227; }
        let base: F32 = app.doc.live.scene.world.entities[slot].terrain.heights[4224];
        let offset: F32 = app.doc.live.scene.world.entities[other].terrain.heights[4161];
        if app.doc.live.scene.world.entities[other].terrain.heights[center] == app.doc.live.scene.world.entities[slot].terrain.heights[center] { return 228; }
        for i in 0..65 {
            if app.doc.live.scene.world.entities[slot].terrain.heights[i*65+64] != app.doc.live.scene.world.entities[other].terrain.heights[i*65] ||
                app.doc.live.scene.world.entities[north].terrain.heights[i*65+64] != app.doc.live.scene.world.entities[diagonal].terrain.heights[i*65] { return 229; }
        }
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.page = 0; app.terrain.erase = false;
        app.terrain.stroke = ak_terrain_copy(&app.doc.live.scene.world.entities[slot].terrain);
        ak_land_dab(&mut app.terrain,&app.doc.live.scene.world,1,AkVec3(32.0,base,32.0));
        if !ak_land_finish_stroke(&mut app.doc,&app.terrain) { return 230; }
        let corner: F32 = app.doc.live.scene.world.entities[slot].terrain.heights[4224];
        let batch: USize = app.doc.library.bindings[slot].mesh;
        let mut matched: Bool = false;
        for i in 0..len(&app.doc.library.meshes[batch].vertices) {
            let v: AkMeshVertex = app.doc.library.meshes[batch].vertices[i];
            if v.position.x == 32.0 && v.position.y == corner && v.position.z == 32.0 { matched = true; break; }
        }
        if !matched { return 234; }
        if corner <= base || app.doc.live.scene.world.entities[other].terrain.heights[4161] <= offset ||
            app.doc.live.scene.world.entities[other].terrain.heights[4160] != corner ||
            app.doc.live.scene.world.entities[north].terrain.heights[64] != corner ||
            app.doc.live.scene.world.entities[diagonal].terrain.heights[0] != corner { return 231; }
        ak_land_abort(&mut app.terrain);
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[diagonal].terrain.heights[0] != base ||
            app.doc.live.scene.world.entities[other].terrain.heights[4161] != offset { return 232; }
        let mut graph: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut graph);
        for i in 1..27 {
            if !ak_land_add_node(&mut graph,i,0,0) { return 218; }
            if ak_land_ports(i) != 0 && !ak_land_link(&mut graph,1,i,0) { return 219; }
            if ak_land_ports(i) == 2 && !ak_land_link(&mut graph,2,i,1) { return 220; }
        }
        ak_land_preview(&mut graph);
        for i in 1..27 { if !graph.preview.ready[i] { return 221; } }
        for i in 0..len(&graph.preview.data) {
            if !(graph.preview.data[i] >= 0.0 && graph.preview.data[i] <= 1.0) { return 222; }
        }
        let west: AkLandMaps = ak_land_evaluate(&graph.nodes,31,17,AkVec3(-1.0,0.0,0.0));
        for z in 0..32 {
            if west.data[15*1024+z*32+31] != graph.preview.data[15*1024+z*32] { return 233; }
        }
        if ak_land_link(&mut graph,14,26,1) || ak_land_link(&mut graph,26,26,0) { return 234; }
        graph.nodes[0].detail = 1.5;
        ak_land_preview(&mut graph);
        if graph.preview.side != 0 { return 223; }
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.page = 4;
        let old_nodes: USize = len(&app.terrain.nodes);
        desk_click(&mut app,r,ak_land_category(vp,1));
        desk_click(&mut app,r,ak_land_palette(vp,12));
        if app.terrain.category != 1 || app.terrain.preview.height != 7 || !app.terrain.preview.ready[14] ||
            app.terrain.nodes[3].kind != 16 || len(&app.terrain.exchange) != old_nodes { return 235; }
        desk_click(&mut app,r,ak_land_clip(vp,1));
        if len(&app.terrain.nodes) != old_nodes { return 236; }
        desk_click(&mut app,r,ak_land_palette(vp,13));
        if app.terrain.nodes[3].kind != 15 || !ak_land_bake(&mut app.doc,&app.terrain,false,true) { return 237; }
        let mut scene28: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut scene28) != 0 || len(&scene28) < 11 ||
            scene28[9] != U8(56) { return 238; }
        let fresh: AkSceneLoad = ak_scene_parse_mode(slice(&scene28,0,len(&scene28)),true);
        if fresh.status != 0 || len(&fresh.scene.world.entities[slot].terrain.nodes) != 14 { return 239; }
        os_console(utf8_bytes("Terrain strokes, layers, graph, serialization, LODs, seams and vegetation passed\n"),false);
        return 0;
    }

    fn desk_ctrl(app: &mut AkEditor, r: AkWorkspace, letter: Utf8) -> Unit {
        let down: Array<U64,4> = array<Array<U64,4>>(10,0x1ffe3,0,0);
        let up: Array<U64,4> = array<Array<U64,4>>(11,0x1ffe3,0,0);
        ak_shell_key(app,r,&down);
        desk_key(app,r,ak_input_ascii(letter));
        ak_shell_key(app,r,&up);
    }

    fn probe_live() -> I32 {
        if size_of<AkFileRequest>() != 152 { return 100; }
        let mut a: AkEditor = zero<AkEditor>();
        a.bindings = ak_input_defaults(); a.view = ak_view_default();
        let r: AkWorkspace = ak_workspace(1380,870);
        if !ak_edit_new(&mut a.doc,false) { return 101; }
        let p: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_create(&mut a.doc,2,p,utf8_bytes("builtin:cube")) { return 102; }
        let id: AkEntityId = a.doc.live.selected;
        let slot: USize = cast<USize>(id.index)-1;
        desk_key(&mut a,r,0x1ffbf);
        if a.field_ != 1 { return 103; }
        a.text = ak_text_copy(utf8_bytes("Cube")); a.caret = AkCaret(4,4);
        desk_ctrl(&mut a,r,"a"); desk_ctrl(&mut a,r,"x");
        if len(&a.text) != 0 || len(&a.doc.live.scene.world.order) != 3 { return 104; }
        desk_ctrl(&mut a,r,"v"); desk_key(&mut a,r,0x1ff0d);
        if !ak_edit_equal(&a.doc.live.scene.world.entities[slot].name,utf8_bytes("Cube")) { return 105; }
        desk_ctrl(&mut a,r,"d");
        if len(&a.doc.live.scene.world.order) != 4 { return 106; }
        desk_key(&mut a,r,0x1ffff);
        if a.pending != 0 || len(&a.doc.live.scene.world.order) != 3 { return 107; }
        desk_ctrl(&mut a,r,"z");
        if len(&a.doc.live.scene.world.order) != 4 { return 108; }
        desk_ctrl(&mut a,r,"y");
        if len(&a.doc.live.scene.world.order) != 3 { return 109; }
        ak_editor_select(&mut a,id);
        if !ak_body_edit(&mut a.doc,37,utf8_bytes("dynamic")) { return 110; }
        if !ak_editor_save(&mut a,utf8_bytes("live-probe.akscene")) { return 111; }
        desk_ctrl(&mut a,r,"p");
        if !a.play.active || a.desk.game || !ak_menu_active(&a,46) { return 112; }
        desk_ctrl(&mut a,r,"2");
        if !a.play.active || !a.desk.game || !ak_menu_active(&a,47) { return 113; }
        if !ak_editor_play_step(&mut a) || a.play.ticks == 0 { return 114; }
        let fall: F64 = ak_ecs_position(&a.doc.live.scene.world.entities[slot]).y;
        if fall >= 0.0 { return 115; }
        desk_ctrl(&mut a,r,"1"); desk_key(&mut a,r,ak_input_ascii("w"));
        if a.desk.game || !a.play.active || a.view.tool != 18 { return 116; }
        let row: AkRect = AkRect(r.properties.x,r.properties.y,320,29);
        ak_transform_press(&mut a,row,ak_axis_box(row,0).x+4,2);
        if a.drag.axis != 12 { return 117; }
        let end: I32 = cast<I32>(a.drag.x)+100;
        ak_transform_slide(&mut a,end,true);
        if ak_ecs_position(&a.play.original.scene.world.entities[slot]).x != 2.0 ||
            ak_ecs_position(&a.play.original.scene.world.entities[slot]).y != 0.0 ||
            ak_ecs_position(&a.doc.live.scene.world.entities[slot]).y != fall { return 118; }
        if !ak_editor_begin_text(&mut a,9) { return 119; }
        a.text = ak_text_copy(utf8_bytes("1.75"));
        desk_ctrl(&mut a,r,"s");
        if a.field_ != 0 { return 120; }
        if !a.play.active || ak_edit_dirty(&a.doc) { return 121; }
        desk_key(&mut a,r,0x1ffc4);
        if a.play.active || !ak_edit_reload(&mut a.doc) || ak_ecs_position(&a.doc.live.scene.world.entities[slot]).x != 2.0 ||
            ak_ecs_position(&a.doc.live.scene.world.entities[slot]).y != 0.0 ||
            a.doc.live.scene.world.entities[slot].transform.value.scale.y != 1.75 { return 122; }
        desk_ctrl(&mut a,r,"2"); desk_ctrl(&mut a,r,"p");
        if !a.desk.game || !a.play.active { return 123; }
        desk_ctrl(&mut a,r,"p");
        if a.play.active { return 124; }
        desk_ctrl(&mut a,r,"1");
        let cube: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,2);
        ak_editor_select(&mut a,cube);
        desk_key(&mut a,r,0x1ffc2);
        desk_key(&mut a,r,ak_input_ascii("e"));
        if !a.play.active || a.view.tool != 19 { return 139; }
        desk_key(&mut a,r,ak_input_ascii("r"));
        if a.view.tool != 20 { return 140; }
        desk_key(&mut a,r,ak_input_ascii("w"));
        desk_key(&mut a,r,ak_input_ascii("g"));
        if !a.view.snap { return 141; }
        desk_key(&mut a,r,ak_input_ascii("f"));
        let mut target: AkViewport = zero<AkViewport>();
        target.frame.width = cast<USize>(r.viewport.w);
        target.frame.height = cast<USize>(r.viewport.h);
        let width: F32 = cast<F32>(r.viewport.w); let height: F32 = cast<F32>(r.viewport.h);
        a.view.aspect = width/height;
        let pivot: AkWorldPosition = ak_ecs_position(&a.doc.live.scene.world.entities[slot]);
        let screen: AkViewPoint = ak_view_project(ak_view_camera(a.view),a.view.ortho,width,height,pivot);
        let h: AkHandle = ak_view_handle(a.view,&a.doc.live.scene.world.entities[slot],0,screen,height);
        let x: I32 = r.viewport.x+cast<I32>(floor(screen.x+h.x*51.0));
        let y: I32 = r.viewport.y+cast<I32>(floor(screen.y+h.y*51.0));
        let press: Array<U64,4> = array<Array<U64,4>>(2,cast<U64>(x),cast<U64>(y),1);
        if !ak_editor_pointer(&mut a,r,&target,&press) || a.drag.id.index != cube.index { return 142; }
        desk_pointer(&mut a,r,4,x+100,y,1);
        desk_pointer(&mut a,r,3,x+100,y,1);
        let moved: F64 = ak_ecs_position(&a.doc.live.scene.world.entities[slot]).x;
        if moved == pivot.x || a.drag.button != 0 { return 143; }
        desk_key(&mut a,r,0x1ffc3);
        if !a.play.paused || a.play.ticks == 0 { return 144; }
        desk_key(&mut a,r,0x1ff1b);
        if a.play.active || ak_ecs_position(&a.doc.live.scene.world.entities[slot]).x != moved { return 145; }
        desk_ctrl(&mut a,r,"z");
        if ak_ecs_position(&a.doc.live.scene.world.entities[slot]).x != pivot.x { return 146; }
        if !ak_land_create(&mut a.doc,p,32.0,16,0.0,17) ||
            !ak_land_scatter(&mut a.doc,AkPlantBand(false,12,123,90.0,-10.0,10.0,0.5,1.0)) ||
            !ak_land_scatter(&mut a.doc,AkPlantBand(true,4,54,90.0,-10.0,10.0,0.5,1.0)) { return 125; }
        let owner: AkEntityId = a.doc.live.selected;
        let family: AkFamily = a.doc.live.scene.world.entities[cast<USize>(owner.index)-1].family;
        let rows: AkPanelRows = ak_panel_rows(&a);
        if len(&rows.entries) != 4 || family.grass != 12 || family.trees != 4 || ak_tree_children(family) != 0 { return 126; }
        let plant: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,4);
        ak_editor_select(&mut a,plant);
        if a.doc.live.selected.index != owner.index { return 127; }
        let before: F64 = ak_ecs_position(&a.doc.live.scene.world.entities[cast<USize>(plant.index)-1]).x;
        if !ak_edit_property(&mut a.doc,2,utf8_bytes("5")) ||
            abs(ak_ecs_position(&a.doc.live.scene.world.entities[cast<USize>(plant.index)-1]).x-before-5.0) > 0.00001 { return 128; }
        let mut data_: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut data_) != 0 { return 129; }
        let reload: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
        if reload.status != 0 || reload.scene.world.entities[3].family.trees != 4 { return 130; }
        desk_ctrl(&mut a,r,"a"); desk_ctrl(&mut a,r,"c");
        if len(&a.clipboard.scene.world.order) != 20 { return 131; }
        desk_key(&mut a,r,0x1ffff);
        if len(&a.doc.live.scene.world.order) != 0 { return 132; }
        desk_ctrl(&mut a,r,"v");
        if len(&a.doc.live.scene.world.order) != 20 || len(&a.doc.live.scene.physics.bodies) != 1 { return 133; }
        let pasted: AkPanelRows = ak_panel_rows(&a);
        if len(&pasted.entries) != 4 || !a.doc.live.scene.world.entities[cast<USize>(a.doc.live.scene.world.order[0])-1].camera.primary { return 134; }
        let terrain: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,3);
        ak_editor_select(&mut a,terrain);
        ak_menu_open(&mut a,7,100,100);
        for i in 0..ak_menu_count(7) { if ak_menu_entry(7,i+1) == 5 { a.desk.item = i; } }
        ak_menu_run(&mut a,r);
        if a.pending != 0 || len(&a.doc.live.scene.world.order) != 3 { return 135; }
        desk_ctrl(&mut a,r,"z");
        if len(&a.doc.live.scene.world.order) != 20 { return 136; }
        let first: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,0);
        let third: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,2);
        ak_editor_select(&mut a,first);
        ak_editor_pick(&mut a,third,1);
        desk_ctrl(&mut a,r,"x");
        if len(&a.doc.live.scene.world.order) != 18 { return 137; }
        desk_ctrl(&mut a,r,"v");
        if len(&a.doc.live.scene.world.order) != 20 { return 138; }
        os_console(utf8_bytes("Play in both views, live axes, physics isolation, save, shortcuts, selection, terrain ownership OK\n"),false);
        return 0;
    }

    fn probe_graphs() -> I32 {
        let mut graph: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut graph);
        for i in 1..69 {
            if !ak_land_add_node(&mut graph,i,0,0) { return 151; }
            let mut source: USize = 1;
            if i == 51 || i == 52 { source = i-1; }
            if ak_land_ports(i) != 0 && !ak_land_link(&mut graph,source,i,0) { return 152; }
            if ak_land_ports(i) == 2 && !ak_land_link(&mut graph,2,i,1) { return 153; }
        }
        ak_land_preview(&mut graph);
        for i in 1..69 { if !graph.preview.ready[i] { return 154; } }
        for i in 0..len(&graph.preview.data) {
            if !(graph.preview.data[i] >= 0.0 && graph.preview.data[i] <= 1.0) { return 155; }
        }
        if ak_land_link(&mut graph,1,52,0) || ak_land_link(&mut graph,51,12,0) { return 156; }
        graph.page = 4; graph.focused = true;
        if !ak_land_graph_key(&mut graph,0x1ffff,false,false) || len(&graph.nodes) != 67 ||
            !ak_land_graph_key(&mut graph,ak_input_ascii("z"),true,false) || len(&graph.nodes) != 68 ||
            !ak_land_graph_key(&mut graph,ak_input_ascii("y"),true,false) || len(&graph.nodes) != 67 ||
            !ak_land_history(&mut graph,false) { return 157; }
        for i in 68..192 { if !ak_land_add_node(&mut graph,27,0,0) { return 158; } }
        if ak_land_add_node(&mut graph,1,0,0) || !ak_land_graph_file(&mut graph,utf8_bytes("full.akgraph"),true) { return 159; }
        let mut copy: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut copy);
        if !ak_land_graph_file(&mut copy,utf8_bytes("full.akgraph"),false) || !copy.preview.ready[192] ||
            ak_land_decode(&mut copy,utf8_bytes("AKGRAPH 1 4 1 12 1 0 1 0 0 0")) ||
            ak_land_decode(&mut copy,utf8_bytes("AKGRAPH 1 4 1 36 0 0 0 0 0 0")) ||
            len(&copy.nodes) != 192 || copy.nodes[51].a != 51 { return 160; }
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) || !ak_land_create(&mut a.doc,zero<AkWorldPosition>(),32.0,16,0.0,17) ||
            !ak_land_scatter(&mut a.doc,AkPlantBand(false,3,123,90.0,-10.0,10.0,0.5,1.0)) { return 161; }
        let slot: USize = cast<USize>(a.doc.live.selected.index)-1;
        ak_land_init(&mut a.terrain);
        ak_land_preset(&a.doc,&mut a.terrain);
        if !ak_land_decode(&mut a.terrain,utf8_bytes("AKGRAPH 1 7 4 27 0 0 1 0 0 0 12 1 0 1 0 125 0 53 1 0 0 12 125 114 54 1 0 0 4 125 225")) { return 162; }
        for j in 0..3 {
            if !ak_land_bake(&mut a.doc,&a.terrain,false,false) { return 163; }
            a.terrain.revision = a.doc.live.revision;
            let f: AkFamily = a.doc.live.scene.world.entities[slot].family;
            if f.grass != 15 || f.trees != 4 { return 164; }
        }
        let mut data_: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut data_) != 0 { return 165; }
        let reload: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
        if reload.status != 0 || reload.scene.world.entities[slot].family.trees != 4 ||
            reload.scene.world.entities[slot].terrain.nodes[3].kind != 54 { return 166; }
        if !ak_land_decode(&mut a.terrain,utf8_bytes("AKGRAPH 1 7 2 27 0 0 1 0 0 0 12 1 0 1 0 125 0")) ||
            !ak_land_bake(&mut a.doc,&a.terrain,false,false) ||
            a.doc.live.scene.world.entities[slot].family.grass != 3 || a.doc.live.scene.world.entities[slot].family.trees != 0 { return 167; }
        a.terrain.revision = a.doc.live.revision;
        if !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.entities[slot].family.grass != 15 { return 167; }
        ak_land_preset(&a.doc,&mut a.terrain);
        let source: USize = len(&a.doc.live.scene.world.order);
        if !ak_land_expand(&mut a.doc,&a.terrain) { return 168; }
        ak_land_preset(&a.doc,&mut a.terrain);
        if len(&a.terrain.adjacent) != 8 || len(&a.doc.live.scene.world.order) != source+8*17 { return 169; }
        if ak_land_expand(&mut a.doc,&a.terrain) || !ak_land_bake(&mut a.doc,&a.terrain,false,true) ||
            len(&a.doc.live.scene.world.order) != source+8*17 { return 175; }
        if !ak_edit_history(&mut a.doc,false) || !ak_edit_history(&mut a.doc,false) ||
            len(&a.doc.live.scene.world.order) != source { return 170; }
        ak_land_preset(&a.doc,&mut a.terrain);
        ak_land_valley(&mut a.terrain);
        if a.terrain.preview.height != 7 || !a.terrain.preview.ready[17] { return 171; }
        ak_land_recipe(&mut a.terrain,true);
        ak_land_select_node(&mut a.terrain,4);
        if !ak_land_biome(&mut a.terrain) || len(&a.terrain.nodes) <= 31 || !a.terrain.preview.ready[31] ||
            !ak_land_bake(&mut a.doc,&a.terrain,false,false) { return 172; }
        let mut baked: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut baked) != 0 { return 173; }
        let read_: AkSceneLoad = ak_scene_parse_mode(slice(&baked,0,len(&baked)),true);
        if read_.status != 0 || len(&read_.scene.world.entities[slot].terrain.nodes) != len(&a.terrain.nodes) { return 174; }
        os_console(utf8_bytes("Terrain graphs, 68 generators, biome masks, 3x3 fill, regeneration, plant ownership and undo passed\n"),false);
        return 0;
    }

    fn desk_query(app: &mut AkEditor, r: AkWorkspace, label: Utf8) -> Unit {
        let bytes: Slice<U8> = utf8_bytes(label);
        for i in 0..len(bytes) { desk_key(app,r,cast<U64>(bytes[i])); }
    }

    fn desk_preview(app: &mut AkEditor, r: AkWorkspace, index: USize) -> Bool {
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        if !ak_frame_resize(&mut canvas.frame,cast<USize>(r.width),cast<USize>(r.height)) ||
            !ak_studio_draw(&mut canvas,&mut target,app,r) { return false; }
        if os_arg_count() <= index { return true; }
        let name: Buffer<U8> = os_arg(index);
        return ak_raster_save(&canvas.frame,slice(&name,0,len(&name))) == 0;
    }

    fn probe_player_start() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1600,960);
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true;
        if !ak_edit_new(&mut a.doc,false) { return 121; }
        desk_click(&mut a,r,ak_land_button(r.viewport,0));
        desk_click(&mut a,r,ak_land_row(r.viewport,4,1,2));
        desk_click(&mut a,r,ak_land_tab(r.viewport,0));
        let before: U64 = a.doc.live.revision;
        if !ak_land_decode(&mut a.terrain,utf8_bytes("AKGRAPH 1 77 2 27 0 0 0.75 0 0 0 12 1 0 8 0 180 0")) { return 140; }
        desk_click(&mut a,r,ak_land_row(r.viewport,8,0,2));
        if a.land.brush != 10 { return 141; }
        desk_click(&mut a,r,AkRect(r.viewport.x+r.viewport.w/2,r.viewport.y+r.viewport.h/2,1,1));
        if a.doc.live.revision == before || a.terrain.base.heights[0] != 0.0 { return 142; }
        let mut raised: USize = 0;
        for i in 0..len(&a.terrain.base.heights) { if a.terrain.base.heights[i] > 0.0 { raised = raised+1; } }
        if raised == 0 || raised > 36 || !ak_edit_history(&mut a.doc,false) { return 143; }
        ak_land_preset(&a.doc,&mut a.terrain);
        if a.doc.live.revision != before || len(&a.terrain.nodes) != 2 || a.terrain.values[14] != 77.0 { return 144; }
        for i in 0..len(&a.terrain.base.heights) { if a.terrain.base.heights[i] != 0.0 { return 145; } }
        desk_key(&mut a,r,0x1ff1b);
        if a.land.brush != 0 { return 146; }
        os_console(utf8_bytes("Local graph stamp, preview refresh, undo, brush retention and cancel passed\n"),false);
        let button: AkRect = ak_land_row(r.viewport,9,0,1);
        desk_click(&mut a,r,button);
        if a.land.brush != 9 { return 122; }
        desk_key(&mut a,r,0x1ff1b);
        if a.land.brush != 0 { return 123; }
        let rev: U64 = a.doc.live.revision;
        if ak_land_player(&mut a.doc,1000.0,0.0) || a.doc.live.revision != rev { return 124; }
        desk_click(&mut a,r,button);
        let x: I32 = r.viewport.x+r.viewport.w/2; let y: I32 = r.viewport.y+r.viewport.h/2;
        desk_click(&mut a,r,AkRect(x,y,1,1));
        if a.land.brush != 0 || len(&a.doc.live.scene.world.order) != 5 || len(&a.doc.live.scene.characters.controllers) != 1 ||
            a.doc.live.scene.world.entities[0].camera.primary || !a.doc.live.scene.world.entities[4].camera.primary ||
            a.doc.live.scene.world.entities[4].family.parent.index != 4 { return 125; }
        if !ak_land_player(&mut a.doc,2.0,3.0) || len(&a.doc.live.scene.world.order) != 5 ||
            a.doc.live.scene.world.entities[3].transform.value.position.x != 2.0 || !ak_edit_history(&mut a.doc,false) ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.revision != rev || !a.doc.live.scene.world.entities[0].camera.primary ||
            len(&a.doc.live.scene.characters.controllers) != 0 || !ak_edit_history(&mut a.doc,true) || !ak_edit_history(&mut a.doc,true) { return 126; }
        if !ak_play_start(&mut a.play,&mut a.doc) { return 127; }
        let mut max_y: F32 = 0.0;
        for i in 0..110 {
            let input: AkCharacterInput = AkCharacterInput(AkVec3(1.0,0.0,0.0),i == 9,i < 50);
            if !ak_play_advance(&mut a.play,&mut a.doc,input) { return 128; }
            let pos: AkVec3 = a.doc.live.scene.world.entities[3].transform.value.position;
            let eye: AkVec3 = a.doc.live.scene.world.entities[4].transform.value.position;
            if abs(eye.x-pos.x) > 0.001 || abs(eye.z-pos.z+5.5) > 0.001 || abs(eye.y-pos.y-2.1) > 0.001 { return 129; }
            max_y = ak_geo_max_scalar(max_y,pos.y);
        }
        let finish: AkVec3 = a.doc.live.scene.world.entities[3].transform.value.position;
        if max_y < 1.5 || finish.x <= 3.0 || abs(finish.y-0.92) > 0.01 { return 130; }
        if !ak_play_stop(&mut a.play,&mut a.doc,false) || a.doc.live.scene.world.entities[3].transform.value.position.x != 2.0 { return 131; }
        os_console(utf8_bytes("Terrain placement, camera follow, motion, jump, landing and Play rollback passed\n"),false);
        return 0;
    }

    fn probe_node_ui() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1740,960);
        let vp: AkRect = r.viewport;
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true;
        if !ak_edit_new(&mut a.doc,false) { return 100; }
        a.tex.open = true; a.tex.board = true; a.tex.size = 512;
        if !ak_tex_add(&mut a.tex,ak_tex_node(21)) { return 101; }
        let b: AkRect = ak_tex_board(vp);
        let p: AkRect = ak_tex_tile(&a.tex,b,0);
        let x: I32 = p.x+p.w-4; let y: I32 = ak_tex_socket(p,0,1);
        desk_pointer(&mut a,r,2,x,y,1);
        desk_pointer(&mut a,r,4,x+195,y,1);
        if a.tex.grip != 300 || a.tex.wire != 1 { return 102; }
        desk_pointer(&mut a,r,3,x+195,y,1);
        if a.nodes_menu.mode != 1 || a.nodes_menu.source != 1 { return 103; }
        desk_query(&mut a,r,"blur");
        if len(&a.nodes_menu.results) < 3 || a.nodes_menu.results[0] != 6 || !desk_preview(&mut a,r,1) { return 104; }
        desk_key(&mut a,r,0x1ff54); desk_key(&mut a,r,0x1ff52);
        desk_key(&mut a,r,0x1ff0d);
        if a.nodes_menu.mode != 0 || a.tex.cursor != 2 || len(&a.tex.graph.nodes) != 2 ||
            a.tex.graph.nodes[1].kind != 6 || a.tex.graph.nodes[1].pins[0] != 1 { return 105; }
        let end: AkRect = ak_tex_tile(&a.tex,b,1);
        let mx: I32 = (p.x+p.w+end.x)/2;
        let my: I32 = (y+ak_tex_socket(end,0,3))/2;
        desk_pointer(&mut a,r,2,mx,my,3);
        if a.nodes_menu.dest != 2 || a.nodes_menu.source != 1 || a.nodes_menu.pin != 0 { return 106; }
        desk_query(&mut a,r,"one minus"); desk_key(&mut a,r,0x1ff0d);
        if a.tex.cursor != 3 || a.tex.graph.nodes[1].pins[0] != 17 || a.tex.graph.nodes[2].kind != 37 ||
            a.tex.graph.nodes[2].pins[0] != 1 || !ak_tex_restore(&mut a.tex,false) ||
            a.tex.graph.nodes[1].pins[0] != 1 || len(&a.tex.graph.nodes) != 2 { return 107; }
        desk_key(&mut a,r,32); desk_query(&mut a,r,"notanode"); desk_key(&mut a,r,0x1ff0d);
        if a.nodes_menu.mode == 0 || len(&a.nodes_menu.results) != 0 { return 108; }
        desk_key(&mut a,r,0x1ff1b);
        if a.nodes_menu.mode != 0 || a.tex.cursor != 2 || !a.tex.open { return 109; }
        ak_nodes_arrange(&mut a,vp,1);
        let origin: AkRect = ak_tex_tile(&a.tex,b,0);
        let dest: AkRect = ak_tex_tile(&a.tex,b,1);
        if origin.x+origin.w >= dest.x || a.tex.graph.nodes[1].pins[0] != 1 { return 110; }
        desk_pointer(&mut a,r,2,origin.x+origin.w-4,ak_tex_socket(origin,0,1),1);
        desk_pointer(&mut a,r,3,dest.x+5,ak_tex_socket(dest,1,3),1);
        if a.tex.graph.nodes[1].pins[1] != 1 || !ak_tex_valid(&a.tex.graph) { return 111; }
        let field_: AkRect = AkRect(vp.x+vp.w-77,vp.y+158,38,22);
        let j: USize = ak_tex_field_index(a.tex.graph.nodes[a.tex.selected].kind,0);
        let old: F32 = a.tex.graph.nodes[a.tex.selected].p[j];
        desk_click(&mut a,r,field_);
        if a.tex.editing != j+1 { return 132; }
        desk_query(&mut a,r,"2,75"); desk_key(&mut a,r,0x1ff0d);
        if a.tex.editing != 0 || a.tex.graph.nodes[a.tex.selected].p[j] != 2.75 { return 133; }
        desk_click(&mut a,r,field_); desk_query(&mut a,r,"1e"); desk_key(&mut a,r,0x1ff0d);
        if !a.tex.invalid || a.tex.editing == 0 { return 134; }
        desk_key(&mut a,r,0x1ff1b);
        if a.tex.editing != 0 || a.tex.graph.nodes[a.tex.selected].p[j] != 2.75 || !a.tex.open { return 135; }
        desk_pointer(&mut a,r,2,field_.x,field_.y+4,3);
        if a.tex.graph.nodes[a.tex.selected].p[j] != old { return 136; }
        for kind in 0..92 {
            let mut used: Array<Bool,68> = zero<Array<Bool,68>>();
            for row in 0..54 {
                let idx: USize = ak_tex_field_index(kind,row);
                if idx >= 68 || used[idx] { return 137; }
                used[idx] = true;
            }
        }
        desk_key(&mut a,r,ak_input_ascii("m"));
        let mini: AkRect = ak_nodes_overview(b);
        let pan: I32 = a.tex.pan_x;
        desk_click(&mut a,r,AkRect(mini.x+6,mini.y+12,1,1));
        if !a.node_overview || pan == a.tex.pan_x { return 138; }
        desk_key(&mut a,r,0x1ff50);
        if !desk_preview(&mut a,r,3) { return 139; }
        desk_key(&mut a,r,ak_input_ascii("m"));
        a.tex.open = false;
        desk_click(&mut a,r,ak_land_button(vp,0));
        desk_click(&mut a,r,ak_land_row(vp,4,1,2));
        if !a.land.open || !ak_land_selected(&a.doc) || a.terrain.preview.height != 5 { return 112; }
        desk_click(&mut a,r,ak_land_tab(vp,4));
        let board: AkRect = ak_land_board(vp);
        let src: AkRect = ak_land_port(ak_land_node_box(&a.terrain,board,a.terrain.nodes[0]),2);
        desk_pointer(&mut a,r,2,src.x+7,src.y+8,1);
        desk_pointer(&mut a,r,4,board.x+292,board.y+308,1);
        desk_pointer(&mut a,r,3,board.x+292,board.y+308,1);
        if a.nodes_menu.mode != 2 || a.nodes_menu.source != 1 || a.terrain.drag != 0 { return 113; }
        for i in 0..len(&a.nodes_menu.results) {
            let k: USize = a.nodes_menu.results[i];
            if k == 12 || k == 51 || k == 52 || ak_land_ports(k) == 0 { return 114; }
        }
        desk_query(&mut a,r,"smooth");
        if !desk_preview(&mut a,r,2) { return 115; }
        desk_key(&mut a,r,0x1ff0d);
        if len(&a.terrain.nodes) != 8 || a.terrain.nodes[7].kind != 7 || a.terrain.nodes[7].a != 1 ||
            !a.terrain.preview.ready[8] || !ak_land_history(&mut a.terrain,false) || len(&a.terrain.nodes) != 7 { return 116; }
        let src_: AkRect = ak_land_port(ak_land_node_box(&a.terrain,board,a.terrain.nodes[2]),2);
        let dst_: AkRect = ak_land_port(ak_land_node_box(&a.terrain,board,a.terrain.nodes[3]),0);
        desk_pointer(&mut a,r,2,(src_.x+dst_.x)/2+7,(src_.y+dst_.y)/2+8,3);
        if a.nodes_menu.source != 3 || a.nodes_menu.dest != 4 { return 117; }
        desk_query(&mut a,r,"invert"); desk_key(&mut a,r,0x1ff0d);
        if len(&a.terrain.nodes) != 8 || a.terrain.nodes[3].a != 8 || a.terrain.nodes[7].a != 3 || a.terrain.nodes[7].kind != 20 ||
            !ak_land_history(&mut a.terrain,false) || a.terrain.nodes[3].a != 3 { return 118; }
        desk_key(&mut a,r,32); desk_query(&mut a,r,"read height"); desk_key(&mut a,r,0x1ff0d);
        if len(&a.terrain.nodes) != 8 || a.terrain.nodes[7].kind != 69 || !a.terrain.preview.ready[8] { return 119; }
        let slot: USize = cast<USize>(a.doc.live.selected.index)-1;
        let base: &AkTerrain = &a.doc.live.scene.world.entities[slot].terrain;
        let field: AkLandMaps = ak_land_sample_graph(&a.terrain.nodes,base.cells,17,a.terrain.domain,base);
        let count: USize = (base.cells+1)*(base.cells+1);
        for pixel in 0..count {
            let expected: F32 = ak_math_saturate(0.5+base.heights[pixel]/10.0);
            if abs(field.data[8*count+pixel]-expected) > 0.00001 { return 120; }
        }
        os_console(utf8_bytes("Node menus, filtered search, drag, insertion, cancel, undo and terrain input passed\n"),false);
        return 0;
    }

    fn probe_tex_wait(target: &mut AkViewport, t: &mut AkTexGen) -> Bool {
        let start: U64 = os_monotonic_ns();
        if len(&target.tex_jobs) != 1 { return false; }
        while !ak_tex_poll(&mut target.tex_jobs,t) {
            if os_monotonic_ns()-start > 120000000000 { return false; }
        }
        return len(&target.tex_jobs) == 0;
    }

    fn probe_tex_startup() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1740,960);
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true;
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 1; target.background = true;
        if !ak_edit_new(&mut a.doc,false) || !ak_frame_resize(&mut canvas.frame,1740,960) { return 240; }
        let start: U64 = os_monotonic_ns();
        desk_click(&mut a,r,ak_tex_tab(r));
        if !a.tex.open || len(&a.tex.entries) != 530 || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) ||
            a.tex.width != 0 || !a.tex.preview_current || len(&target.tex_jobs) != 1 { return 241; }
        let mut log_: Buffer<U8> = ak_text_copy(utf8_bytes("TEXGEN tab and first frame us "));
        ak_text_unsigned(&mut log_,(os_monotonic_ns()-start)/1000);
        desk_key(&mut a,r,0x1ff1b);
        if a.tex.open || len(&target.tex_jobs) != 1 { return 242; }
        desk_click(&mut a,r,ak_tex_tab(r));
        if !a.tex.open || !ak_tex_select(&mut a.tex,1) || !ak_tex_select(&mut a.tex,2) ||
            !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || len(&target.tex_jobs) != 1 ||
            !probe_tex_wait(&mut target,&mut a.tex) || a.tex.width != 0 || len(&a.tex.gpu) != 1 { return 243; }
        ak_text_append(&mut log_,utf8_bytes("   First job ms "));
        ak_text_unsigned(&mut log_,(os_monotonic_ns()-start)/1000000); push(&mut log_,U8(10));
        os_console(slice(&log_,0,len(&log_)),false);
        if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || !probe_tex_wait(&mut target,&mut a.tex) ||
            a.tex.width != 256 || len(&a.tex.image) != 65536 || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) ||
            len(&target.tex_jobs) != 0 { return 244; }
        let pixels: Buffer<U32> = ak_tex_take_pixels(&mut a.tex.image);
        if !ak_tex_render(&mut a.tex,256) { return 245; }
        for i in 0..65536 { if pixels[i] != a.tex.image[i] { return 246; } }
        let b: AkRect = ak_tex_board(r.viewport);
        desk_click(&mut a,r,AkRect(b.x+10,b.y-28,60,21));
        if !a.tex.board || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || !ak_tex_restore(&mut a.tex,false) ||
            !probe_tex_wait(&mut target,&mut a.tex) || a.tex.thumb_channel != 0 { return 247; }
        if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || !probe_tex_wait(&mut target,&mut a.tex) ||
            len(&a.tex.thumbs) != len(&a.tex.graph.nodes)*2304 || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) ||
            len(&target.tex_jobs) != 0 { return 248; }
        // Verify non-square image sampling and immediate edits while the worker runs.
        a.tex.board = false;
        let mut src: AkImage = zero<AkImage>();
        src.width = 513; src.height = 19; src.valid = true; resize(&mut src.pixels,513*19);
        for i in 0..len(&src.pixels) { src.pixels[i] = 0xff000000+cast<U32>(i*113); }
        let mut node: AkTexNode = ak_tex_node(11);
        node.source = ak_tex_store(&mut a.tex,&mut src);
        if !ak_tex_add(&mut a.tex,node) || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) ||
            !probe_tex_wait(&mut target,&mut a.tex) || a.tex.width != 256 { return 249; }
        let texture: Buffer<U32> = ak_tex_take_pixels(&mut a.tex.image);
        if !ak_tex_render(&mut a.tex,256) { return 250; }
        for i in 0..65536 { if texture[i] != a.tex.image[i] { return 251; } }
        a.tex.width = 0;
        if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) { return 252; }
        desk_key(&mut a,r,0x1ff1b);
        if a.tex.open || !probe_tex_wait(&mut target,&mut a.tex) || a.tex.width != 0 { return 253; }
        os_console(utf8_bytes("TEXGEN async opening, Esc, stale results, undo, thumbnails and pixel parity passed\n"),false);
        return 0;
    }

    fn probe_tex_type(app: &mut AkEditor, r: AkWorkspace, text: Utf8) -> Unit {
        let q: Slice<U8> = utf8_bytes(text);
        let mut i: USize = 0;
        while i < len(q) {
            let cp: Utf8Step = utf8_next(q,i);
            if !cp.valid { return; }
            let event: Array<U64,4> = array<Array<U64,4>>(5,cast<U64>(cp.codepoint),0,0);
            ak_shell_key(app,r,&event); i = cp.next;
        }
    }

    fn probe_tex_assets(target: &mut AkViewport, t: &mut AkTexGen) -> Bool {
        let start: U64 = os_monotonic_ns();
        if len(&target.tex_assets) != 1 { return false; }
        while !ak_tex_bank_poll(&mut target.tex_assets,t) {
            if os_monotonic_ns()-start > 15000000000 { return false; }
        }
        return t.browser.state == 2 && !t.browser.write_error;
    }

    fn probe_tex_photo(c: &mut AkCanvas, t: &mut AkTexGen, r: AkRect) -> U64 {
        let choice: USize = ak_tex_choice(&*t);
        if choice == 0 || !ak_tex_has_tile(&*t,choice-1) { return 0; }
        ak_tex_prepare_surface(&mut t.browser,choice,cast<USize>(r.w));
        ak_rect(&mut c.frame,r,0xff131b25);
        ak_tex_photo(c,&*t,choice-1,r,t.browser.shape+1);
        let mut hash: U64 = 14695981039346656037;
        for y in 0..cast<USize>(r.h) {
            let line: USize = (cast<USize>(r.y)+y)*c.frame.width+cast<USize>(r.x);
            for x in 0..cast<USize>(r.w) {
                hash = wrapping_mul(hash ^ cast<U64>(c.frame.pixels[line+x]),U64(1099511628211));
            }
        }
        return hash;
    }

    fn probe_tex_surfaces(a: &mut AkEditor, r: AkWorkspace, c: &mut AkCanvas, target: &mut AkViewport) -> I32 {
        let p: AkTexShelf = ak_tex_shelf(&a.tex,r.viewport);
        let small: AkTexShelf = ak_tex_shelf(&a.tex,AkRect(0,0,630,340));
        if small.photo.w < 64 || small.ambient.y+small.ambient.h > small.open.y ||
            small.shapes[3].x+small.shapes[3].w > small.detail.x+small.detail.w { return 239; }
        desk_click(a,r,p.filters[0]);
        // At 86 px and 50% zoom a one-pixel pan puts row 65 just below V=0.
        // Exercise wrapping on the thumbnail path before full maps are ready.
        desk_click(a,r,p.shapes[0]);
        let narrow: AkRect = AkRect(0,0,630,343);
        let tiny: AkTexShelf = ak_tex_shelf(&a.tex,narrow);
        for j in 0..4 { desk_click(a,r,p.zoom_out); }
        a.tex.browser.capture = 2; a.tex.browser.x = 0; a.tex.browser.y = 0;
        ak_tex_motion(&mut a.tex.browser,tiny,0,1); a.tex.browser.capture = 0;
        if tiny.photo.w != 86 || probe_tex_photo(c,&mut a.tex,tiny.photo) == 0 { return 239; }
        desk_click(a,r,p.reset_view); desk_click(a,r,p.shapes[1]);
        // Select a different recipe before collecting the first material job.
        if !ak_studio_draw(c,target,a,r) || a.tex.browser.request != 2 { return 240; }
        desk_click(a,r,ak_tex_card(p,0));
        if !probe_tex_wait(target,&mut a.tex) || a.tex.browser.material.id != 0 || ak_tex_choice(&a.tex) != 1 { return 241; }
        desk_click(a,r,ak_tex_card(p,1)); desk_click(a,r,p.reset_view);
        if !ak_studio_draw(c,target,a,r) || !probe_tex_wait(target,&mut a.tex) || a.tex.browser.material.id != 2 ||
            len(&a.tex.browser.material.albedo.pixels) != 65536 || len(&a.tex.browser.material.mra.pixels) != 65536 ||
            len(&a.tex.browser.material.normal.pixels) != 65536 { return 242; }
        let x: I32 = p.photo.x+p.photo.w/2; let y: I32 = p.photo.y+p.photo.h/2;
        let mut photos: Array<U64,4> = zero<Array<U64,4>>();
        for i in 0..4 {
            desk_click(a,r,p.shapes[i]);
            photos[i] = probe_tex_photo(c,&mut a.tex,p.photo);
            for j in 0..i { if photos[j] == photos[i] { return 243; } }
            let yaw: F32 = a.tex.browser.yaw; let light: F32 = a.tex.browser.light_yaw;
            desk_pointer(a,r,2,x,y,3); desk_pointer(a,r,4,x+63,y-24,0);
            desk_pointer(a,r,3,x+63,y-24,1);
            if i != 0 && (a.tex.browser.capture != 3 || probe_tex_photo(c,&mut a.tex,p.photo) == photos[i] ||
                a.tex.browser.raster_size != 144) { return 244; }
            desk_pointer(a,r,3,x+63,y-24,3);
            if a.tex.browser.yaw != yaw || a.tex.browser.capture != 0 ||
                (a.tex.browser.light_yaw == light) != (i == 0) ||
                (probe_tex_photo(c,&mut a.tex,p.photo) == photos[i]) != (i == 0) { return 245; }
            if a.tex.browser.raster_size != cast<USize>(p.photo.w) { return 245; }
            let moved: F32 = a.tex.browser.light_yaw;
            desk_pointer(a,r,2,x,y,1); desk_pointer(a,r,3,x+42,y+14,1);
            if a.tex.browser.light_yaw != moved || (a.tex.browser.yaw == yaw) != (i == 0) { return 246; }
            desk_click(a,r,p.zoom_in); desk_click(a,r,p.zoom_out);
            if a.tex.browser.zoom != 0 { return 247; }
            desk_click(a,r,p.reset_view);
            if photos[i] != probe_tex_photo(c,&mut a.tex,p.photo) { return 248; }
        }
        desk_pointer(a,r,2,x,y,3); desk_pointer(a,r,4,x,799,0);
        desk_key(a,r,0x1ff1b);
        if a.tex.tab != 2 || a.tex.browser.capture != 0 || abs(a.tex.browser.light_pitch) > 1.484 { return 249; }
        desk_click(a,r,p.tint); desk_click(a,r,p.key); desk_click(a,r,p.ambient);
        if a.tex.browser.tint != 1 || abs(a.tex.browser.key_light-2.0) > 0.05 ||
            abs(a.tex.browser.ambient-0.5) > 0.02 { return 250; }
        desk_click(a,r,p.reset_view);
        let before: U64 = a.doc.live.revision;
        desk_click(a,r,p.apply);
        if a.doc.live.revision != before || a.tex.browser.applied != 0 { return 251; }
        a.doc.root = ak_text_copy(utf8_bytes(".akcache"));
        if !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 252; }
        let slot: USize = cast<USize>(a.doc.live.selected.index)-1;
        // The editable graph intentionally differs from the Library selection.
        a.tex.graph.seed = 321; ak_tex_changed(&mut a.tex);
        let cursor: USize = a.tex.cursor; a.tex.size = 128;
        desk_click(a,r,p.apply);
        if a.tex.browser.applied != 2 || a.tex.browser.apply_error || a.tex.tab != 2 || !a.tex.open ||
            !a.tex.dirty || a.tex.cursor != cursor || a.tex.graph.seed != 321 || ak_tex_choice(&a.tex) != 2 ||
            len(&a.doc.live.scene.world.entities[slot].maps) != 5 ||
            len(&a.doc.live.scene.world.entities[slot].maps[0].path) == 0 { return 253; }
        if !ak_edit_history(&mut a.doc,false) || len(&a.doc.live.scene.world.entities[slot].maps) != 0 ||
            !ak_edit_history(&mut a.doc,true) || len(&a.doc.live.scene.world.entities[slot].maps) != 5 { return 254; }
        return 0;
    }

    fn probe_tex_library() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1280,800);
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true;
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 1; target.background = true;
        if !ak_edit_new(&mut a.doc,false) || !ak_frame_resize(&mut canvas.frame,1280,800) { return 211; }
        desk_click(&mut a,r,ak_tex_tab(r));
        if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || len(&target.tex_jobs) != 1 { return 212; }
        let v: AkRect = r.viewport;
        let side: I32 = ak_tex_side(v);
        let library: AkRect = AkRect(v.x+3+2*(side/3),v.y+68,side/3-4,25);
        a.tex.browser.path = ak_text_copy(utf8_bytes(".akcache/probe-library.texgen"));
        a.tex.browser.save = true; ak_tex_preferences(&mut a.tex.browser); a.tex.browser.save = false;
        let start: U64 = os_monotonic_ns();
        desk_click(&mut a,r,library);
        if a.tex.tab != 2 || len(&a.tex.matches) != 530 || !ak_studio_draw(&mut canvas,&mut target,&mut a,r) ||
            len(&target.tex_assets) != 1 || len(&target.tex_jobs) != 1 { return 213; }
        // Keep both jobs uncollected until the first search and Esc round-trip.
        probe_tex_type(&mut a,r,"#530");
        if ak_tex_choice(&a.tex) != 530 || len(&a.tex.matches) != 1 || a.tex.index != 1 { return 214; }
        desk_key(&mut a,r,0x1ff1b);
        if len(&a.tex.matches) != 530 || a.tex.tab != 2 { return 215; }
        desk_key(&mut a,r,0x1ff1b);
        if !a.tex.open || a.tex.tab != 0 || !a.tex.preview_current { return 216; }
        let mut log_: Buffer<U8> = ak_text_copy(utf8_bytes("Library draw, search, Esc twice us "));
        ak_text_unsigned(&mut log_,(os_monotonic_ns()-start)/1000);
        desk_click(&mut a,r,library);
        if !probe_tex_assets(&mut target,&mut a.tex) { return 217; }
        if len(&a.tex.browser.bank) != 0 {
            if !ak_tex_bank_valid(&a.tex.browser.bank,530,a.tex.browser.key) ||
                ak_tex_bank_valid(&a.tex.browser.bank,530,a.tex.browser.key ^ 1) { return 218; }
            ak_text_append(&mut log_,utf8_bytes("   AKP1"));
        } else { ak_text_append(&mut log_,utf8_bytes("   live fallback")); }
        push(&mut log_,U8(10)); os_console(slice(&log_,0,len(&log_)),false);
        let p: AkTexShelf = ak_tex_shelf(&a.tex,v);
        if a.tex.browser.shape != 1 { return 219; }
        desk_click(&mut a,r,ak_tex_card(p,1)); desk_click(&mut a,r,ak_tex_card(p,1));
        if a.tex.tab != 2 || ak_tex_choice(&a.tex) != 2 || a.tex.index != 1 || a.tex.cursor != 1 { return 219; }
        desk_click(&mut a,r,p.star); desk_click(&mut a,r,p.filters[1]);
        if len(&a.tex.matches) != 1 || ak_tex_choice(&a.tex) != 2 { return 220; }
        probe_tex_type(&mut a,r,"#0");
        desk_key(&mut a,r,0x1ff0d);
        if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || ak_tex_choice(&a.tex) != 0 || a.tex.tab != 2 { return 221; }
        desk_click(&mut a,r,p.reset);
        if len(&a.tex.matches) != 530 { return 222; }
        desk_click(&mut a,r,p.group); desk_click(&mut a,r,ak_tex_category_rect(p,4));
        if len(&a.tex.matches) == 0 || len(&a.tex.matches) == 530 { return 223; }
        for j in 0..len(&a.tex.matches) { if a.tex.entries[a.tex.matches[j]].category != 4 { return 224; } }
        desk_click(&mut a,r,p.group); desk_click(&mut a,r,ak_tex_category_rect(p,0));
        for mode in 0..2 {
            desk_click(&mut a,r,p.sort);
            for j in 1..len(&a.tex.matches) {
                if ak_tex_precedes(&a.tex,a.tex.matches[j],a.tex.matches[j-1]) { return 225; }
            }
        }
        desk_click(&mut a,r,p.sort); desk_click(&mut a,r,p.list);
        desk_key(&mut a,r,0x1ff57);
        if ak_tex_choice(&a.tex) != 530 || a.tex.browser.first == 0 { return 226; }
        desk_key(&mut a,r,0x1ff50); desk_click(&mut a,r,p.grid);
        desk_pointer(&mut a,r,2,p.thumb.x+3,p.thumb.y+3,1);
        desk_pointer(&mut a,r,4,p.thumb.x+3,799,1); desk_pointer(&mut a,r,3,p.thumb.x+3,799,1);
        if a.tex.browser.capture != 0 || a.tex.browser.first != cast<USize>(p.end*p.cols) { return 227; }
        for i in 0..4 {
            desk_click(&mut a,r,p.shapes[i]);
            desk_pointer(&mut a,r,2,p.photo.x+3,p.photo.y+3,1);
            desk_pointer(&mut a,r,3,p.photo.x+27,p.photo.y+14,1);
            desk_pointer(&mut a,r,8,p.photo.x+8,p.photo.y+8,1);
            if a.tex.browser.shape != i || a.tex.browser.zoom != 1 || a.tex.browser.yaw == 0.0 ||
                !ak_studio_draw(&mut canvas,&mut target,&mut a,r) { return 228; }
            desk_click(&mut a,r,p.reset_view);
        }
        probe_tex_type(&mut a,r,"vent Laboratory");
        if ak_tex_choice(&a.tex) != 2 { return 229; }
        desk_key(&mut a,r,0x1ff0d);
        if a.tex.tab != 0 || a.tex.index != 2 || a.tex.cursor != 2 || !probe_tex_wait(&mut target,&mut a.tex) ||
            a.tex.width != 0 || !ak_tex_restore(&mut a.tex,false) || a.tex.cursor != 1 { return 230; }
        desk_click(&mut a,r,library);
        if len(&a.tex.query) == 0 { return 231; }
        desk_key(&mut a,r,0x1ff1b); desk_click(&mut a,r,p.filters[2]);
        if len(&a.tex.matches) != 1 || ak_tex_choice(&a.tex) != 2 { return 232; }
        desk_click(&mut a,r,ak_tex_card(p,0)); desk_click(&mut a,r,ak_tex_card(p,0));
        if a.tex.tab != 2 || a.tex.cursor != 1 || ak_tex_choice(&a.tex) != 2 { return 233; }
        desk_click(&mut a,r,p.open);
        if a.tex.tab != 0 || a.tex.index != 2 || len(&a.tex.browser.recent) != 1 { return 233; }
        ak_tex_bank_start(&mut target.tex_assets,&mut a.tex);
        if !probe_tex_assets(&mut target,&mut a.tex) { return 234; }
        let mut b: AkTexBrowser = zero<AkTexBrowser>();
        b.path = ak_text_copy(utf8_bytes(".akcache/probe-library.texgen")); b.key = a.tex.browser.key;
        resize(&mut b.stars,530); ak_tex_preferences(&mut b);
        if b.stars[1] != 1 || len(&b.recent) != 1 || b.recent[0] != 1 { return 235; }
        desk_click(&mut a,r,library);
        if len(&a.tex.browser.bank) == 0 {
            if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || !probe_tex_wait(&mut target,&mut a.tex) ||
                len(&a.tex.browser.tiles[1]) != 9216 { return 236; }
        }
        let surfaces: I32 = probe_tex_surfaces(&mut a,r,&mut canvas,&mut target);
        if surfaces != 0 { return surfaces; }
        for i in 0..50 {
            desk_click(&mut a,r,p.shapes[i%4]);
            if !ak_studio_draw(&mut canvas,&mut target,&mut a,r) || a.tex.tab != 2 { return 237; }
            desk_key(&mut a,r,0x1ff1b);
            if !a.tex.open || a.tex.tab != 0 { return 238; }
            desk_click(&mut a,r,library);
        }
        return 0;
    }

    fn probe_texgen(gpu: Bool) -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let layout: AkWorkspace = ak_workspace(1740,960);
        if !ak_edit_new(&mut a.doc,false) { return 200; }
        desk_click(&mut a,layout,ak_tex_tab(layout));
        if !a.tex.open || len(&a.tex.entries) != 530 { return 201; }
        let board: AkRect = ak_tex_board(layout.viewport);
        desk_click(&mut a,layout,AkRect(board.x+10,board.y-28,60,21));
        if !a.tex.board { return 202; }
        let tile: AkRect = ak_tex_tile(&a.tex,board,0);
        desk_pointer(&mut a,layout,2,tile.x+25,tile.y+10,1);
        desk_pointer(&mut a,layout,4,tile.x+30,tile.y+32,1);
        desk_pointer(&mut a,layout,3,tile.x+30,tile.y+32,1);
        if a.tex.graph.nodes[0].p[29] != 5.0 || a.tex.graph.nodes[0].p[30] != 22.0 || a.tex.grip != 0 ||
            !ak_tex_restore(&mut a.tex,false) || a.tex.graph.nodes[0].p[31] != 0.0 || !ak_tex_restore(&mut a.tex,true) { return 203; }
        if ak_tex_connect(&mut a.tex,1) || !ak_tex_valid(&a.tex.graph) { return 204; }
        a.tex.tab = 2;
        probe_tex_type(&mut a,layout,"mo");
        if len(&a.tex.matches) == 0 || len(&a.tex.matches) == 530 { return 205; }
        a.tex.tab = 0;
        for i in 0..530 {
            if !ak_tex_select(&mut a.tex,i) { return 206; }
            let plan: AkTexPlan = ak_tex_plan(&a.tex.graph,0,0);
            if plan.final_ == 0 || plan.slots > len(&plan.passes)+2 { return 207; }
            for j in 0..len(&plan.passes) {
                for k in 0..6 {
                    let ref_: USize = plan.passes[j].inputs[k];
                    if ref_ > j || (ref_ != 0 && plan.passes[ref_-1].slot == plan.passes[j].slot) { return 208; }
                }
            }
            if gpu && (!ak_tex_render(&mut a.tex,64) || len(&a.tex.image) != 4096) { return 209; }
        }
        if gpu {
            ak_tex_thumbnails(&mut a.tex);
            if len(&a.tex.thumbs) != len(&a.tex.graph.nodes)*2304 { return 214; }
            a.tex.preview_node = true;
            for k in 0..len(&a.tex.graph.nodes) {
                a.tex.selected = k;
                if !ak_tex_render(&mut a.tex,48) { return 215; }
                for j in 0..2304 {
                    if a.tex.thumbs[k*2304+j] != a.tex.image[j] { return 216; }
                }
            }
        }
        let mut t: AkTexGen = zero<AkTexGen>();
        for i in 0..92 {
            let item: AkTexNode = ak_tex_node(i);
            if !ak_tex_add(&mut t,item) { return 210; }
            for port in 0..ak_tex_ports(i) {
                let plan: AkTexPlan = ak_tex_plan(&t.graph,0,1+i*8+port);
                if plan.final_ == 0 { return 211; }
                t.port = port;
                if gpu && !ak_tex_render(&mut t,32) { return 212; }
            }
        }
        let encoded: Buffer<U8> = ak_tex_encode(&t.graph);
        if !ak_tex_decode(&mut t.graph,slice(&encoded,0,len(&encoded))) || len(&t.graph.nodes) != 92 ||
            ak_tex_decode(&mut t.graph,utf8_bytes("AKTEX 1 4 257")) || len(&t.graph.nodes) != 92 { return 213; }
        os_console(utf8_bytes("TEXGEN catalog, board, undo, validation, 530 recipes and 92 node types passed\n"),false);
        return 0;
    }

    fn probe_query_button(app: &mut AkEditor, vp: AkRect, key: USize) -> Bool {
        let rect: AkRect = ak_query_rect(ak_component_box(vp),key);
        return ak_component_click(app,vp,rect.x+rect.w/2,rect.y+rect.h/2,1);
    }

    fn probe_queries() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let base: AkWorldPosition = ak_world_make(4.0,0.0,1024000000511.0,1024.0);
        for i in 0..3 {
            let pos: AkWorldPosition = ak_world_add_offset(base,AkVec3(0.0,0.0,cast<F32>(i)*4.0),1024.0);
            if !ak_edit_create(&mut app.doc,2,pos,utf8_bytes("builtin:cube")) { return 2; }
        }
        let owner: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,2);
        ak_editor_select(&mut app,owner);
        if !ak_component_change(&mut app.doc,&mut app.play,231,utf8_bytes("Sensor")) { return 3; }
        for i in 0..3 {
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = ak_ecs_id_at(&app.doc.live.scene.world,2+i);
            b.position = ak_ecs_position(&app.doc.live.scene.world.entities[2+i]);
            b.flags = 1; b.rotation = ak_geo_quat_identity();
            if !ak_physics_add_body(&mut app.doc.live.scene.physics,b) { return 4; }
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.body = i; c.flags = 1; c.layer = 1; c.radius = 1.0;
            if i == 1 { c.flags = 3; c.kind = 3; c.half_height = 0.7; c.layer = U32(0x80000000); }
            if i == 2 { c.kind = 1; c.extent = AkVec3(1.0,1.0,1.0); }
            if !ak_physics_add_collider(&mut app.doc.live.scene.physics,c) { return 5; }
        }
        let vp: AkRect = AkRect(0,0,960,540);
        let tab: AkRect = ak_query_button(vp);
        let revision: U64 = app.doc.live.revision;
        if !ak_component_click(&mut app,vp,tab.x+2,tab.y+3,1) || !app.query.open || !app.play.panel { return 6; }
        if !probe_query_button(&mut app,vp,10) { return 17; }
        ak_number_begin(&mut app,100);
        ak_number_slide(&mut app,110,true);
        if app.query.range != 26.0 || !probe_query_button(&mut app,vp,9) { return 18; }
        let ray: AkQueryPreview = ak_query_preview(&app);
        if !ray.valid || !ray.result.hit || ray.result.entity.index != 5 ||
            abs(ray.result.distance-7.0) > 0.0001 || abs(ray.result.point.z-7.0) > 0.0001 { return 7; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,960,540) { return 8; }
        app.view = ak_view_default();
        app.view.focus = base;
        ak_query_wire(&mut canvas.frame,&app,ak_view_camera(app.view));
        ak_component_draw(&mut canvas,&app,vp);
        if !probe_query_button(&mut app,vp,1) || abs(ak_query_preview(&app).result.distance-6.5) > 0.0001 { return 9; }
        if !probe_query_button(&mut app,vp,13) || !probe_query_button(&mut app,vp,15) || ak_query_preview(&app).result.hit { return 10; }
        if !probe_query_button(&mut app,vp,47) || !ak_query_preview(&app).result.trigger ||
            abs(ak_query_preview(&app).result.distance-2.5) > 0.0001 { return 11; }
        if !probe_query_button(&mut app,vp,14) || !probe_query_button(&mut app,vp,2) ||
            !probe_query_button(&mut app,vp,11) || app.field_ != 265 { return 12; }
        app.text = ak_text_copy(utf8_bytes("-1"));
        if ak_editor_commit_text(&mut app) || app.query.radius != 0.5 { return 13; }
        probe_query_button(&mut app,vp,11);
        app.text = ak_text_copy(utf8_bytes("10"));
        if !ak_editor_commit_text(&mut app) || ak_query_preview(&app).count != 2 ||
            !probe_query_button(&mut app,vp,49) || ak_query_preview(&app).result.entity.index != 5 { return 14; }
        if !probe_query_button(&mut app,vp,52) || len(&app.text_clip) < 30 || app.doc.live.revision != revision { return 15; }
        if !probe_query_button(&mut app,vp,51) || app.query.open ||
            app.doc.live.scene.world.entities[2].behaviours[0].target.index != 5 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[2].behaviours[0].target.index != 0 { return 16; }
        let mut scene: AkScene = zero<AkScene>();
        let source: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Source")));
        let old: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Same")));
        if !ak_ecs_destroy(&mut scene.world,old) { return 19; }
        let current: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Same")));
        let second: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Same")));
        scene.world.entities[2].family.parent = current;
        let world: AkScriptWorld = ak_script_world(&scene,ak_script_ref(source));
        let first: AkObjectInfo = ak_world_find(&world,utf8_bytes("Same"),0);
        if old.index != current.index || ak_world_get(&world,ak_script_ref(old)).valid ||
            !first.valid || first.entity.generation != current.generation ||
            ak_world_find(&world,utf8_bytes("Same"),first.next).entity.index != second.index ||
            ak_world_child(&world,first.entity,0).entity.index != second.index ||
            ak_world_child(&world,ak_script_ref(old),0).valid { return 20; }
        os_console(utf8_bytes("Queries, world cells, layer 31, trigger, cast, overlap, copy and target undo passed\n"),false);
        return 0;
    }


    fn probe_pool_click(app: &mut AkEditor, vp: AkRect, k: USize) -> Bool {
        let r: AkRect = ak_pool_rect(ak_component_box(vp),k);
        return ak_component_click(app,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn probe_pools() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) || !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 1; }
        let owner: AkEntityId = a.doc.live.selected;
        let base: USize = cast<USize>(owner.index)-1;
        let n: USize = len(&a.doc.live.scene.world.entities);
        let bindings: USize = len(&a.doc.library.bindings);
        let vp: AkRect = AkRect(0,0,720,500);
        let tab: AkRect = ak_pool_button(vp);
        if !ak_component_click(&mut a,vp,tab.x+4,tab.y+4,1) || !a.pools.open || a.query.open || !a.play.panel { return 2; }
        if !probe_pool_click(&mut a,vp,2) || !probe_pool_click(&mut a,vp,8) { return 3; }
        let field_: AkRect = ak_pool_field(ak_component_box(vp),2);
        if !ak_component_click(&mut a,vp,field_.x+6,field_.y+6,1) || a.field_ != 268 { return 4; }
        a.text = ak_text_copy(utf8_bytes("0,025"));
        if !ak_editor_commit_text(&mut a) || !probe_pool_click(&mut a,vp,11) { return 5; }
        let p: AkPoolProfile = a.doc.live.scene.world.entities[base].life.profile;
        if p.capacity != 8 || p.initial != 1 || abs(p.lifetime-0.025) > 0.00001 { return 6; }
        if !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.entities[base].life.profile.capacity != 0 ||
            !ak_edit_history(&mut a.doc,true) { return 7; }
        if !ak_play_start(&mut a.play,&mut a.doc) || len(&a.doc.live.scene.world.entities) != n+8 ||
            a.doc.live.scene.world.entities[n].life.state != 3 || len(&a.doc.library.bindings) != n+8 { return 8; }
        if !probe_pool_click(&mut a,vp,17) || a.doc.live.scene.world.entities[n].life.state != 4 { return 9; }
        let original: AkEntityId = ak_pool_id(&a.doc.live.scene.world,n);
        let mut cmd: AkCharacterInput = zero<AkCharacterInput>();
        for i in 0..5 { if !ak_play_advance(&mut a.play,&mut a.doc,cmd) { return 10; } }
        if a.doc.live.scene.world.entities[n].life.state != 4 || !probe_pool_click(&mut a,vp,17) ||
            !probe_pool_click(&mut a,vp,16) || a.doc.live.selected.index != original.index { return 11; }
        for i in 0..5 { if !ak_play_advance(&mut a.play,&mut a.doc,cmd) { return 12; } }
        if a.doc.live.selected.index != owner.index || ak_ecs_row(&a.doc.live.scene.world,original) != 0 ||
            a.doc.live.scene.world.entities[n].life.state != 2 { return 13; }
        for i in 0..8 { if !probe_pool_click(&mut a,vp,13) { return 14; } }
        if a.pools.page != 1 || !probe_pool_click(&mut a,vp,14) || a.pools.page != 0 ||
            !probe_pool_click(&mut a,vp,18) || a.doc.live.scene.world.entities[n].life.state != 2 { return 15; }
        if !ak_play_stop(&mut a.play,&mut a.doc,true) || len(&a.doc.live.scene.world.entities) != n ||
            len(&a.doc.live.scene.world.order) != n || len(&a.doc.library.bindings) != bindings ||
            a.doc.live.scene.world.entities[base].life.state != 0 { return 16; }
        if !probe_pool_click(&mut a,vp,12) || a.doc.live.scene.world.entities[base].life.profile.capacity != 0 { return 17; }
        if !ak_play_start(&mut a.play,&mut a.doc) || !probe_pool_click(&mut a,vp,11) ||
            a.doc.live.scene.world.entities[base].life.state != 4 || !probe_pool_click(&mut a,vp,11) ||
            a.doc.live.scene.world.entities[base].life.state != 0 || !probe_pool_click(&mut a,vp,12) ||
            ak_life_known(&a.doc.live.scene.world.entities[base]) || !ak_play_stop(&mut a.play,&mut a.doc,false) ||
            !ak_life_active(&a.doc.live.scene.world.entities[base]) { return 18; }
        os_console(utf8_bytes("Pool UI, numeric input, undo, pause, expiry, reuse, paging, Apply and Stop passed\n"),false);
        return 0;
    }

    fn probe_contacts_click(a: &mut AkEditor, vp: AkRect, i: USize) -> Bool {
        let box: AkRect = ak_component_box(vp);
        let mut r: AkRect = ak_contacts_rect(box,i);
        if a.play.active { r = ak_contacts_live_rect(box,i); }
        return ak_component_click(a,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn probe_contacts() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) || !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 1; }
        let vp: AkRect = AkRect(0,0,720,500);
        let tab: AkRect = ak_physics_button(vp);
        if !ak_component_click(&mut a,vp,tab.x+2,tab.y+4,1) || !a.play.panel || !a.play.physics_panel.open ||
            !probe_contacts_click(&mut a,vp,2) || !probe_contacts_click(&mut a,vp,9) { return 2; }
        let id: AkEntityId = a.doc.live.selected;
        let slot: USize = ak_physics_body_slot(&a.doc.live.scene.physics,id);
        if slot >= len(&a.doc.live.scene.physics.bodies) || a.doc.live.scene.physics.bodies[slot].kind != 2 ||
            (a.doc.live.scene.physics.bodies[slot].flags & U32(4)) == 0 { return 3; }
        if !probe_contacts_click(&mut a,vp,46) || !probe_contacts_click(&mut a,vp,44) ||
            ak_editor_collider(&a,0).layer != 2147483648 || !ak_edit_history(&mut a.doc,false) ||
            ak_editor_collider(&a,0).layer != 0 || !ak_edit_history(&mut a.doc,true) { return 4; }
        if !probe_contacts_click(&mut a,vp,12) || !probe_contacts_click(&mut a,vp,46) ||
            !probe_contacts_click(&mut a,vp,14) || !probe_contacts_click(&mut a,vp,7) { return 5; }
        let shape: AkColliderInfo = ak_editor_collider(&a,0);
        if shape.layer != 2147483648 || shape.events != 2 || shape.mask != 4294967295 || !shape.trigger { return 6; }
        if !probe_contacts_click(&mut a,vp,7) || !probe_contacts_click(&mut a,vp,8) ||
            !ak_editor_collider(&a,0).query_only || !probe_contacts_click(&mut a,vp,8) { return 7; }
        let mut duplicate: AkPhysicsCollider = a.doc.live.scene.physics.colliders[shape.index];
        duplicate.center.x = 0.25;
        if !ak_physics_add_collider(&mut a.doc.live.scene.physics,duplicate) || !probe_contacts_click(&mut a,vp,4) ||
            !probe_contacts_click(&mut a,vp,45) || ak_editor_collider(&a,1).events != 4294967295 ||
            ak_editor_collider(&a,0).events != 2 || !probe_contacts_click(&mut a,vp,3) { return 8; }
        if !ak_body_edit(&mut a.doc,39,utf8_bytes("2")) || !ak_play_start(&mut a.play,&mut a.doc) ||
            !probe_contacts_click(&mut a,vp,15) || a.play.physics_panel.affected != 1 ||
            a.doc.live.scene.physics.bodies[slot].velocity.y != 5.0 { return 9; }
        if !probe_contacts_click(&mut a,vp,16) ||
            !ak_edit_equal(&a.text_clip,utf8_bytes("let body: AkScriptRef = c.entity;\nak_impulse(c,body,AkVec3(0.0,10.0,0.0));\n")) { return 24; }
        if !probe_contacts_click(&mut a,vp,3) || !probe_contacts_click(&mut a,vp,10) || !probe_contacts_click(&mut a,vp,15) ||
            a.doc.live.scene.physics.bodies[slot].velocity.y != -5.0 || !ak_play_stop(&mut a.play,&mut a.doc,false) ||
            a.doc.live.scene.physics.bodies[slot].velocity.y != 0.0 { return 10; }
        let mut act: AkBodyActions = zero<AkBodyActions>();
        let mut cmd: AkBodyAction = zero<AkBodyAction>();
        cmd.mode = 5; cmd.strength = 8.0; cmd.radius = 4.0; cmd.layers = 2147483648;
        let mut w: AkPhysicsWorld = move a.doc.live.scene.physics;
        w.bodies[slot].position.cell.x = 6000000;
        cmd.center = ak_world_add_offset(w.bodies[slot].position,AkVec3(-2.0,0.0,0.0),1024.0);
        if ak_body_perform(&mut w,&mut act,cmd) != 1 || w.bodies[slot].velocity.x != 2.0 || act.radial_hits != 1 { return 11; }
        cmd.target = id;
        if ak_body_perform(&mut w,&mut act,cmd) != 0 { return 12; }
        cmd.target = zero<AkEntityId>(); cmd.layers = 1;
        if ak_body_perform(&mut w,&mut act,cmd) != 0 { return 13; }
        cmd.layers = 2147483648; cmd.mode = 4; cmd.strength = -4.0; act.stamp = 4294967295;
        if ak_body_perform(&mut w,&mut act,cmd) != 1 || w.bodies[slot].velocity.x != 0.0 { return 14; }
        w.colliders[shape.index].flags = 3; w.colliders[shape.index+1].flags = 5;
        if ak_body_perform(&mut w,&mut act,cmd) != 0 { return 15; }
        w.bodies[slot].flags = 0;
        if ak_body_vector(&mut w,slot,2,AkVec3(0.0,6.0,0.0)) { return 16; }

        let mut test: AkPhysicsWorld = ak_physics_default();
        let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
        b.entity = AkEntityId(1,1); b.kind = 2; b.mass = 2.0; b.flags = 7; b.sleeping = true;
        b.restitution = 1.0; b.rotation = ak_geo_quat_identity();
        if !ak_physics_add_body(&mut test,b) { return 17; }
        b.entity = AkEntityId(2,1); b.kind = 0; b.sleeping = false;
        b.position = ak_world_add_offset(b.position,AkVec3(2.0,0.0,0.0),1024.0);
        if !ak_physics_add_body(&mut test,b) { return 18; }
        duplicate.body = 0; duplicate.kind = 0; duplicate.radius = 0.25; duplicate.center = zero<AkVec3>();
        duplicate.layer = 1; duplicate.event_mask = 2;
        if !ak_physics_add_collider(&mut test,duplicate) { return 19; }
        duplicate.body = 1; duplicate.layer = 2; duplicate.event_mask = 0; duplicate.kind = 1;
        duplicate.extent = AkVec3(0.05,1.0,1.0);
        if !ak_physics_add_collider(&mut test,duplicate) || !ak_body_vector(&mut test,0,2,AkVec3(240.0,0.0,0.0)) ||
            !ak_physics_step(&mut test,0.025) { return 20; }
        if len(&test.events) != 2 || test.events[0].kind != 7 || test.events[1].kind != 8 ||
            test.bodies[0].velocity.x >= 0.0 || !ak_physics_listens(&test,test.events[1],0) ||
            ak_physics_listens(&test,test.events[1],1) || test.events[1].normal.x < 0.99 { return 21; }
        let hit: AkPhysicsMeasure = ak_physics_event_measure(&test,1);
        if !hit.swept || abs(hit.speed-120.0) > 0.001 || abs(hit.impulse-480.0) > 0.001 ||
            ak_physics_event_measure(&test,0).impulse != 0.0 { return 22; }
        if !ak_physics_step(&mut test,0.025) || len(&test.events) != 0 { return 23; }
        test.bodies[0].position = zero<AkWorldPosition>(); test.bodies[0].restitution = 0.0;
        test.bodies[0].velocity = AkVec3(120.0,0.0,0.0);
        if !ak_physics_step(&mut test,0.025) || len(&test.events) != 1 || test.events[0].kind != 0 { return 25; }
        let stopped: AkPhysicsMeasure = ak_physics_event_measure(&test,0);
        if !stopped.swept || abs(stopped.impulse-240.0) > 0.001 || abs(stopped.speed-120.0) > 0.001 { return 26; }
        resize(&mut test.events,0);
        if ak_physics_event_measure(&test,0).swept { return 27; }
        test.colliders[0].event_mask = 0;
        test.bodies[0].position = zero<AkWorldPosition>(); test.bodies[0].velocity = AkVec3(120.0,0.0,0.0);
        if !ak_physics_step(&mut test,0.025) || len(&test.events) != 0 || test.bodies[0].velocity.x != 0.0 { return 28; }
        os_console(utf8_bytes("Physics panel, masks, compound radial impulses, wake and CCD impact passed\n"),false);
        return 0;
    }


    fn probe_arms_click(a: &mut AkEditor, vp: AkRect, i: USize) -> Bool {
        let r: AkRect = ak_arms_rect(ak_component_box(vp),i);
        return ak_component_click(a,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn probe_arms_number(a: &mut AkEditor, vp: AkRect, i: USize, text: Utf8) -> Bool {
        let r: AkRect = ak_arms_field(ak_component_box(vp),i);
        if !ak_component_click(a,vp,r.x+4,r.y+4,1) || a.field_ != 850+i { return false; }
        a.text = ak_text_copy(utf8_bytes(text));
        return ak_editor_commit_text(a);
    }

    fn probe_flight_order() -> I32 {
        let mut w: AkPhysicsWorld = ak_physics_default();
        let mut cached: AkArsenal = zero<AkArsenal>();
        let dt: F32 = 1.0/60.0;
        for i in 0..24 {
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = AkEntityId(cast<U32>(i+1),1); b.kind = 2; b.mass = 8.0; b.flags = 1;
            b.position = ak_world_make(1000.0+cast<F64>(i)*2.0,0.0,0.0,1024.0);
            b.rotation = ak_geo_quat_identity();
            if !ak_physics_add_body(&mut w,b) { return 67; }
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.body = i; c.layer = 1; c.flags = 1; c.kind = 1; c.rotation = b.rotation;
            c.extent = AkVec3(1.0,0.5,0.5);
            if i == 7 { c.extent.x = 40.0; }
            if !ak_physics_add_collider(&mut w,c) { return 68; }
            if i == 0 {
                c.center.x = 0.75;
                if !ak_physics_add_collider(&mut w,c) { return 69; }
            }
        }
        for tick in 0..72 {
            for j in 0..5 {
                let x: F64 = 980.0+cast<F64>((tick*31+j*19)%100);
                w.bodies[j].position = ak_world_make(x,0.0,0.0,1024.0);
                w.bodies[j].velocity.x = cast<F32>(j+tick)-25.0;
            }
            if tick == 16 { w.colliders[8].layer = 0; }
            if tick == 31 { w.colliders[8].layer = 2; }
            if tick == 45 { w.colliders[6].rotation = ak_geo_axis_angle(AkVec3(0.0,1.0,0.0),0.7); }
            ak_flight_index(&w,&mut cached,dt);
            let mut cold: AkArsenal = zero<AkArsenal>();
            ak_flight_index(&w,&mut cold,dt);
            if len(&cold.proxies) != len(&cached.proxies) { return 70; }
            for i in 0..len(&cold.proxies) {
                let a: AkPhysicsProxy = cached.proxies[i];
                let b: AkPhysicsProxy = cold.proxies[i];
                if a.collider != b.collider || cached.stamps[a.collider].slot != i || cold.farthest[i] != cached.farthest[i] ||
                    !ak_world_cells_equal(a.low.cell,b.low.cell) || !ak_world_cells_equal(a.high.cell,b.high.cell) ||
                    a.low.x != b.low.x || a.high.x != b.high.x || a.low.z != b.low.z || a.high.z != b.high.z ||
                    ak_flight_begin(&cached,b.low) != ak_flight_begin(&cold,b.low) { return 71; }
            }
        }
        if cached.impacts.rebuilds != 3 || cached.impacts.refits != 69 { return 72; }
        return 0;
    }

    fn probe_cut_regions() -> I32 {
        let mut v: AkCutVolume = zero<AkCutVolume>();
        let mut work: AkCutSearch = zero<AkCutSearch>();
        v.nx = 2; v.ny = 2; v.nz = 32;
        resize(&mut v.bits_,4);
        v.bits_[0] = 2147483649; v.bits_[3] = 1; v.remaining = 3;
        ak_cut_regions(&v,&mut work);
        if len(&work.regions) != 3 || ak_cut_popcount(U32(4294967295)) != 32 { return 40; }
        v.bits_[1] = 4294967295; v.remaining = 35;
        ak_cut_regions(&v,&mut work);
        if len(&work.regions) != 1 || work.regions[0].size != 35 { return 41; }
        // A single incoming row can touch several disjoint runs, also from their middle.
        v.bits_[0] = 196; v.bits_[1] = 495; v.bits_[3] = 0; v.remaining = 11;
        ak_cut_regions(&v,&mut work);
        if len(&work.regions) != 2 || work.regions[0].size != 5 || work.regions[1].size != 6 { return 42; }
        v.remaining = 0;
        ak_cut_regions(&v,&mut work);
        if len(&work.regions) != 0 || len(&work.runs) != 0 { return 43; }
        return 0;
    }

    fn probe_impacts() -> I32 {
        let code: I32 = probe_cut_regions();
        if code != 0 { return code; }
        let mut s: AkScene = zero<AkScene>();
        let mut g: AkGameState = zero<AkGameState>();
        s.physics = ak_physics_default();
        resize(&mut s.world.entities,2);
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,1023.0,1024.0);
        let axis: AkVec3 = AkVec3(0.0,0.0,1.0);
        let ray: AkVec3 = ak_geo_scale(axis,3.5);
        let dt: F32 = 1.0/60.0;
        let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
        c.kind = 1; c.flags = 1; c.layer = 1; c.mask = 1; c.rotation = ak_geo_quat_identity();
        c.extent = AkVec3(0.5,0.5,0.5);
        ak_editor_solid_apply(&mut c,1);
        for i in 0..2 {
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = AkEntityId(cast<U32>(i+1),1); b.flags = 1;
            b.position = ak_world_add_offset(origin,ak_geo_scale(axis,2.0+2.0*cast<F32>(i)),1024.0);
            b.rotation = ak_geo_quat_identity(); b.mass = 8.0;
            if i == 1 { b.kind = 2; }
            if !ak_physics_add_body(&mut s.physics,b) { return 44; }
            c.body = i;
            if !ak_physics_add_collider(&mut s.physics,c) { return 45; }
        }
        c.center.z = 0.125;
        if !ak_physics_add_collider(&mut s.physics,c) { return 46; }
        ak_flight_index(&s.physics,&mut g.arsenal,dt);
        ak_flight_index(&s.physics,&mut g.arsenal,dt);
        if g.arsenal.impacts.rebuilds != 1 || g.arsenal.impacts.reused != 1 { return 47; }
        ak_blast_collect(&s.physics,&mut g.arsenal,zero<AkEntityId>(),origin,3.8,axis,1);
        if len(&g.arsenal.receivers) != 2 || g.arsenal.nearest[1] == 0 { return 48; }
        let target: AkBlastContact = g.arsenal.receivers[g.arsenal.nearest[1]-1];
        if abs(target.distance-3.5) > 0.001 || target.collider != 1 ||
            ak_blast_cover(&s.physics,&g.arsenal,origin,ray,1,1) != 0.0 { return 49; }
        ak_blast_collect(&s.physics,&mut g.arsenal,zero<AkEntityId>(),origin,5.0,axis,2);
        if len(&g.arsenal.receivers) != 0 || ak_blast_cover(&s.physics,&g.arsenal,origin,ray,1,2) != 1.0 { return 50; }
        s.physics.bodies[1].velocity.x = 2.0;
        if ak_flight_scan(&s.physics,&mut g.arsenal,dt) && len(&g.arsenal.changes) == 0 { return 51; }
        s.physics.bodies[1].velocity.x = 0.0;
        s.physics.colliders[0].flags = 0;
        if ak_flight_scan(&s.physics,&mut g.arsenal,dt) && len(&g.arsenal.changes) == 0 { return 52; }
        s.physics.colliders[0].flags = 1;
        s.physics.colliders[0].extent.x = 0.75;
        if ak_flight_scan(&s.physics,&mut g.arsenal,dt) && len(&g.arsenal.changes) == 0 { return 53; }
        s.physics.colliders[0].extent.x = 0.5;
        let saved: AkWorldPosition = s.physics.bodies[0].position;
        s.physics.bodies[0].position = ak_world_add_offset(saved,AkVec3(1024.0,0.0,0.0),1024.0);
        if ak_flight_scan(&s.physics,&mut g.arsenal,dt) && len(&g.arsenal.changes) == 0 { return 54; }
        s.physics.bodies[0].position = saved;
        if ak_flight_scan(&s.physics,&mut g.arsenal,dt*2.0) { return 55; }
        s.world.entities[0].mesh.mesh = ak_text_copy(utf8_bytes("builtin:cube"));
        s.world.entities[0].transform.value.scale = AkVec3(1.0,1.0,1.0);
        s.physics.colliders[0].fracture = ak_break_default(1);
        s.physics.colliders[0].fracture.cells = 8;
        if ak_cut_attach(&mut s,0) != 1 || s.physics.cuts[0].remaining != 512 { return 56; }
        for y in 3..5 {
            for x in 3..5 {
                for z in 0..8 { ak_cut_mark(&mut s.physics.cuts[0],x+y*8,z); }
            }
        }
        ak_cut_split(&mut s,&mut g,0);
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_cut_refresh(&mut s,&mut g,0,&workers);
        if g.arsenal.impacts.separated != 0 || !ak_flight_scan(&s.physics,&mut g.arsenal,dt) || len(&g.arsenal.changes) != 0 ||
            ak_blast_cover(&s.physics,&g.arsenal,origin,ray,1,1) != 1.0 { return 57; }
        let mut p: AkWeaponProfile = ak_weapon_default(0);
        p.power = 0.0; p.blast = 5.0; p.layers = 1;
        g.arsenal.capture_shots = true;
        ak_weapon_blast(&mut s,&mut g,zero<AkEntityId>(),p,origin,axis,0);
        if len(&g.arsenal.pulses) != 2 || s.physics.bodies[1].velocity.z <= 0.0 ||
            abs(s.physics.bodies[1].velocity.z-g.arsenal.pulses[1].velocity.z) > 0.0001 { return 58; }
        for k in 0..64 {
            if (s.physics.cuts[0].bits_[k] & U32(8)) != 0 { ak_cut_mark(&mut s.physics.cuts[0],k,3); }
        }
        ak_cut_heat(&mut s.physics.cuts[0],0,200000.0);
        ak_cut_split(&mut s,&mut g,0);
        ak_cut_refresh(&mut s,&mut g,0,&workers);
        if s.physics.cuts[0].remaining != 240 || s.physics.cuts[0].bits_[0] != 240 ||
            g.arsenal.impacts.separated != 1 || g.arsenal.impacts.detached != 180 ||
            len(&s.world.pieces) != 1 || len(&s.world.broken[0].mesh.indices) == 0 { return 59; }
        let layer: AkPhysicsCollider = s.physics.colliders[0];
        ak_cut_cool(&mut s.physics.cuts[0],layer,0.06);
        if len(&s.physics.cuts[0].active) != 0 { return 60; }
        let mut chip: AkPiece = s.world.pieces[0];
        chip.origin = ak_world_add_offset(origin,axis,1024.0); chip.flags = 2; chip.age = 0.1;
        chip.velocity = zero<AkVec3>();
        s.world.pieces[0] = chip; g.arsenal.fracture.sleeping = 1; g.arsenal.fracture.physical = 0;
        ak_cut_support(&mut s,&mut g);
        if s.world.pieces[0].flags != 1 || s.world.pieces[0].velocity.y >= 0.0 || g.arsenal.fracture.sleeping != 0 { return 61; }
        resize(&mut s.world.pieces,0);
        for k in 0..40 { push(&mut s.world.pieces,chip); }
        g.arsenal.fracture.physical = 0; g.arsenal.fracture.sleeping = 40;
        ak_blast_chips(&mut s,&mut g,origin,p);
        if g.arsenal.fracture.physical != 32 || g.arsenal.fracture.sleeping != 8 || g.arsenal.impacts.kicked != 32 { return 62; }
        g.arsenal.fracture.physical = 96;
        s.world.pieces[0].flags = 2; s.world.pieces[0].origin = origin;
        ak_blast_chips(&mut s,&mut g,origin,p);
        if s.world.pieces[0].flags != 2 || g.arsenal.fracture.physical != 96 { return 63; }
        let sample: AkFlight = ak_flight_sample(p,120.0,s.physics.config.gravity);
        if sample.distance != 120.0 || sample.age <= 0.0 || sample.velocity.z >= p.speed || sample.velocity.y >= 0.0 ||
            ak_flight_sample(p,p.range+0.1,s.physics.config.gravity).velocity.z != 0.0 { return 64; }
        p.instant = 1;
        if ak_flight_sample(p,p.range,s.physics.config.gravity).velocity.z != p.speed { return 65; }
        let fresh: AkImpactResult = ak_arms_compare(p,1,0.5,0.0);
        let worn: AkImpactResult = ak_arms_material_test(p,1,0.5,0.0,100.0);
        if worn.retained <= fresh.retained { return 66; }
        return 0;
    }

    fn probe_weapons() -> I32 {
        let order: I32 = probe_flight_order();
        if order != 0 { return order; }
        let checks: I32 = probe_impacts();
        if checks != 0 { return checks; }
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) || !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 1; }
        let id: AkEntityId = a.doc.live.selected;
        let at: USize = cast<USize>(id.index)-1;
        let vp: AkRect = AkRect(0,0,388,490);
        ak_module_open(&mut a,15);
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,388,490) || !a.arms.open || !a.play.panel { return 2; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_arms_click(&mut a,vp,15) || !probe_arms_number(&mut a,vp,0,"9") ||
            a.doc.live.scene.world.entities[at].weapon.magazine != 9 || !ak_edit_history(&mut a.doc,false) ||
            a.doc.live.scene.world.entities[at].weapon.magazine != 30 || !ak_edit_history(&mut a.doc,true) ||
            probe_arms_number(&mut a,vp,0,"9.5") || probe_arms_number(&mut a,vp,5,"33") { return 3; }
        if !probe_arms_click(&mut a,vp,6) || !probe_arms_number(&mut a,vp,3,"0,05") ||
            !probe_arms_number(&mut a,vp,2,"900") || !probe_arms_click(&mut a,vp,1) ||
            !probe_arms_number(&mut a,vp,11,"10") || !probe_arms_number(&mut a,vp,36,"5") ||
            !probe_arms_number(&mut a,vp,22,"4294967295") || probe_arms_number(&mut a,vp,10,"0") { return 4; }
        ak_component_draw(&mut canvas,&a,vp);
        let physics: AkRect = ak_physics_button(vp);
        if !ak_component_click(&mut a,vp,physics.x+2,physics.y+4,1) || !probe_contacts_click(&mut a,vp,2) { return 5; }
        ak_module_open(&mut a,15);
        if !a.arms.open || !probe_arms_click(&mut a,vp,2) ||
            !probe_arms_click(&mut a,vp,13) || !a.arms.library || !probe_arms_click(&mut a,vp,26) || a.arms.list != 4 { return 5; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_arms_click(&mut a,vp,25) || a.arms.library || a.doc.live.scene.physics.colliders[0].barrier.preset != 40 ||
            !probe_arms_click(&mut a,vp,13) || !probe_arms_click(&mut a,vp,27) || !probe_arms_click(&mut a,vp,18) ||
            !probe_arms_number(&mut a,vp,24,"2.5") || probe_arms_number(&mut a,vp,30,"1.1") ||
            probe_arms_number(&mut a,vp,25,"0") { return 6; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_arms_click(&mut a,vp,1) || !probe_arms_click(&mut a,vp,33) || !probe_arms_click(&mut a,vp,36) ||
            !probe_arms_number(&mut a,vp,54,"-250") || a.doc.live.scene.world.entities[at].weapon.rotor.rate != -250.0 ||
            probe_arms_number(&mut a,vp,53,"0") || !probe_arms_click(&mut a,vp,38) { return 30; }
        ak_component_draw(&mut canvas,&a,vp);
        if !ak_body_edit(&mut a.doc,37,utf8_bytes("static")) { return 34; }
        if !probe_arms_click(&mut a,vp,35) || !probe_arms_click(&mut a,vp,36) ||
            !probe_arms_number(&mut a,vp,39,"32") || !probe_arms_number(&mut a,vp,40,"0") ||
            probe_arms_number(&mut a,vp,39,"33") || probe_arms_number(&mut a,vp,50,"1.1") ||
            a.doc.live.scene.physics.colliders[0].fracture.cells != 32 { return 31; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_arms_click(&mut a,vp,36) || a.doc.live.scene.physics.colliders[0].fracture.style != 4 ||
            !probe_arms_click(&mut a,vp,37) || a.doc.live.scene.physics.colliders[0].fracture.style != 3 ||
            !probe_arms_click(&mut a,vp,38) || !probe_arms_click(&mut a,vp,2) { return 32; }
        if !ak_body_edit(&mut a.doc,37,utf8_bytes("dynamic")) { return 35; }
        let mut layer: AkPhysicsCollider = a.doc.live.scene.physics.colliders[0];
        if layer.barrier.preset != 1 || abs(layer.barrier.thickness-0.0025) > 0.000001 { return 7; }
        if !ak_physics_add_collider(&mut a.doc.live.scene.physics,layer) ||
            !probe_arms_click(&mut a,vp,12) || !probe_arms_click(&mut a,vp,13) || !probe_arms_click(&mut a,vp,20) ||
            a.doc.live.scene.physics.colliders[0].barrier.preset != 1 || a.doc.live.scene.physics.colliders[1].barrier.preset != 3 { return 8; }
        for i in 1..41 {
            if !ak_break_valid(ak_break_default(cast<U32>(i))) { return 33; }
            let s: AkSolidProfile = ak_solid_profile(cast<U32>(i));
            if s.density <= 0.0 || s.friction < 0.0 || s.restitution > 1.0 ||
                !ak_barrier_valid(AkBarrier(cast<U32>(i),s.sound,s.strength,s.modulus,s.loss,s.deformation,0.1,0.0,0.0)) { return 9; }
        }
        let axis: AkVec3 = AkVec3(0.0,0.0,1.0);
        let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
        shape.radius = 1.0;
        if abs(ak_flight_chord(shape,AkVec3(0.6,0.0,-0.8),axis)-1.6) > 0.001 { return 10; }
        shape.kind = 3; shape.b = AkVec3(0.0,0.0,2.0);
        if abs(ak_flight_chord(shape,AkVec3(0.0,0.0,-1.0),axis)-4.0) > 0.001 { return 11; }
        shape.kind = 1;
        shape.box_ = AkPhysicsBox(zero<AkVec3>(),AkVec3(0.8,0.0,0.6),AkVec3(0.0,1.0,0.0),AkVec3(-0.6,0.0,0.8),AkVec3(2.0,2.0,0.4));
        if abs(ak_flight_chord(shape,AkVec3(0.0,0.0,-0.5),axis)-1.0) > 0.001 { return 12; }
        let p: AkWeaponProfile = ak_weapon_default(0);
        let mut f: AkFlight = zero<AkFlight>();
        f.velocity = ak_geo_scale(axis,p.speed);
        let mut hit: AkFlightHit = AkFlightHit(true,0,id,0.0,AkVec3(0.0,0.0,-1.0),1.0);
        let mut top: AkWeaponProfile = p;
        top.rotor = ak_rotor_default(); top.air = 0.0; top.rotor.damping = 0.0;
        let mut flight: AkFlight = f;
        flight.kelvin = 298.0; flight.axis = axis; flight.momentum = AkVec3(0.00001,0.0,0.0002);
        let projection: F32 = ak_geo_dot(flight.axis,flight.momentum);
        for step in 0..600 {
            let previous: AkVec3 = flight.velocity;
            ak_rotor_advance(&mut flight,top,previous,zero<AkVec3>(),1.0/60.0);
        }
        if abs(ak_geo_dot(flight.axis,flight.momentum)-projection) > 0.0000001 ||
            abs(ak_geo_length_squared(flight.axis)-1.0) > 0.0001 || flight.kelvin != 298.0 ||
            flight.momentum.z != 0.0002 || flight.velocity.z != p.speed { return 36; }
        let mut thermal: AkPhysicsCollider = layer;
        thermal.barrier.preset = 4; thermal.fracture = ak_break_default(4);
        let h: F32 = thermal.fracture.specific*(thermal.fracture.soften-298.0);
        if ak_cut_temp(thermal,0.0) != 298.0 || ak_cut_temp(thermal,h+100.0) != thermal.fracture.soften ||
            ak_cut_temp(thermal,h+thermal.fracture.latent+1000.0) <= thermal.fracture.soften { return 37; }
        let through: AkImpactResult = ak_flight_response(layer,p,&f,hit);
        if through.code != 2 || abs(through.spent+through.retained-0.5*p.mass*p.speed*p.speed) > 0.01 { return 13; }
        hit.normal = AkVec3(0.6,0.0,-0.8);
        let slope: AkImpactResult = ak_flight_response(layer,p,&f,hit);
        if slope.spent <= through.spent || abs(slope.path*0.8-through.path) > 0.00001 { return 14; }
        layer.barrier.thickness = 0.0;
        if ak_flight_response(layer,p,&f,hit).code != 1 { return 15; }
        hit.normal = ak_geo_normalize(AkVec3(1.0,0.0,-0.05),axis);
        let bounce: AkImpactResult = ak_flight_response(layer,p,&f,hit);
        if bounce.code != 3 || ak_geo_dot(hit.normal,bounce.direction) <= 0.0 || bounce.spent <= 0.0 ||
            abs(bounce.spent+bounce.retained-0.5*p.mass*p.speed*p.speed) > 0.01 { return 16; }
        if p.bounces < 3 { return 17; }
        f.bounces = p.bounces-1;
        if ak_flight_response(layer,p,&f,hit).code != 3 { return 17; }
        f.bounces = p.bounces;
        if ak_flight_response(layer,p,&f,hit).code != 1 { return 17; }
        if !probe_arms_click(&mut a,vp,34) || !probe_arms_number(&mut a,vp,37,"8") ||
            !probe_arms_number(&mut a,vp,38,"45") || probe_arms_number(&mut a,vp,38,"91") ||
            !probe_arms_number(&mut a,vp,60,"80") || !probe_arms_number(&mut a,vp,61,"32.5") ||
            probe_arms_number(&mut a,vp,61,"101") || probe_arms_number(&mut a,vp,60,"-1") ||
            a.arms.distance != 80.0 || a.arms.wear != 32.5 ||
            a.arms.depth != 8.0 || a.arms.angle != 45.0 || !probe_arms_click(&mut a,vp,27) || a.arms.list != 1 ||
            a.doc.live.scene.physics.colliders[0].barrier.wear != 0.0 { return 25; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_arms_click(&mut a,vp,3) || !probe_arms_click(&mut a,vp,33) || len(&a.text_clip) == 0 ||
            !ak_play_start(&mut a.play,&mut a.doc) { return 18; }
        a.play.paused = true;
        if !probe_arms_click(&mut a,vp,28) || a.play.ticks != 1 || a.doc.live.scene.world.magazines[at].rounds != 8 ||
            a.doc.live.scene.physics.bodies[0].velocity.z >= 0.0 || len(&a.doc.live.scene.world.tracers) == 0 { return 19; }
        for i in 0..9 { if !ak_editor_play_step(&mut a) { return 20; } }
        if a.doc.live.scene.world.magazines[at].rounds != 6 || !probe_arms_click(&mut a,vp,31) { return 21; }
        for i in 0..3 { if !ak_editor_play_step(&mut a) { return 22; } }
        if a.doc.live.scene.world.magazines[at].rounds != 9 || a.doc.live.scene.world.magazines[at].spare != 117 ||
            !probe_arms_click(&mut a,vp,32) || a.doc.live.scene.world.magazines[at].spare != 126 { return 23; }
        ak_component_draw(&mut canvas,&a,vp);
        if !ak_play_stop(&mut a.play,&mut a.doc,false) || len(&a.doc.live.scene.world.magazines) != 0 ||
            len(&a.doc.live.scene.world.tracers) != 0 || !probe_arms_click(&mut a,vp,0) ||
            !probe_arms_click(&mut a,vp,10) || a.doc.live.scene.world.entities[at].weapon.magazine != 0 { return 24; }
        return 0;
    }


    fn probe_health_click(a: &mut AkEditor, vp: AkRect, i: USize) -> Bool {
        let r: AkRect = ak_health_rect(ak_component_box(vp),i);
        return ak_component_click(a,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn probe_health_number(a: &mut AkEditor, vp: AkRect, i: USize, text: Utf8) -> Bool {
        let r: AkRect = ak_health_field(ak_component_box(vp),i);
        if !ak_component_click(a,vp,r.x+4,r.y+4,1) || a.field_ != 282+i { return false; }
        a.text = ak_text_copy(utf8_bytes(text));
        return ak_editor_commit_text(a);
    }

    fn probe_health() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) || !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 1; }
        let target: AkEntityId = a.doc.live.selected;
        let at: USize = cast<USize>(target.index)-1;
        let vp: AkRect = AkRect(0,0,388,490);
        ak_module_open(&mut a,14);
        if !a.health.open ||
            !a.play.panel || !probe_health_click(&mut a,vp,1) || a.doc.live.scene.world.entities[at].health.armor != 50.0 { return 2; }
        if !probe_health_number(&mut a,vp,4,"12,5") || a.doc.live.scene.world.entities[at].health.resistance[0] != 12.5 ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.entities[at].health.resistance[0] != 25.0 ||
            !ak_edit_history(&mut a.doc,true) || probe_health_number(&mut a,vp,4,"101") ||
            a.doc.live.scene.world.entities[at].health.resistance[0] != 12.5 { return 3; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,388,490) { return 20; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_health_click(&mut a,vp,5) || a.doc.live.scene.world.entities[at].health.response != 1 ||
            !probe_health_number(&mut a,vp,2,"10") || !probe_health_number(&mut a,vp,3,"0.05") ||
            !ak_play_start(&mut a.play,&mut a.doc) { return 4; }
        a.play.paused = true;
        if !probe_health_number(&mut a,vp,12,"80") || !probe_health_click(&mut a,vp,14) || a.play.ticks != 1 ||
            a.doc.live.scene.world.vitals[at].health != 80.0 || a.doc.live.scene.world.vitals[at].armor != 0.0 { return 5; }
        ak_component_draw(&mut canvas,&a,vp);
        if !probe_health_click(&mut a,vp,19) ||
            !ak_edit_equal(&a.text_clip,utf8_bytes("let victim: AkScriptRef = c.entity;\nak_damage(c,victim,80.0,0);\n")) { return 6; }
        for i in 0..3 { if !ak_editor_play_step(&mut a) { return 7; } }
        if abs(a.doc.live.scene.world.vitals[at].health-80.0) > 0.0001 || !ak_editor_play_step(&mut a) ||
            a.doc.live.scene.world.vitals[at].health <= 80.1 { return 8; }
        if !probe_health_click(&mut a,vp,16) || a.doc.live.scene.world.vitals[at].armor != 50.0 ||
            !probe_health_click(&mut a,vp,15) || a.doc.live.scene.world.vitals[at].health != 100.0 { return 9; }
        if !probe_health_click(&mut a,vp,13) || !probe_health_click(&mut a,vp,18) ||
            !probe_health_number(&mut a,vp,13,"7.5") || !probe_health_number(&mut a,vp,12,"100") ||
            !probe_health_click(&mut a,vp,14) || a.doc.live.scene.world.entities[at].life.state != 4 ||
            a.doc.live.scene.world.vitals[at].health != 0.0 || a.doc.live.scene.world.vitals[at].armor != 50.0 { return 10; }
        if !probe_health_click(&mut a,vp,17) || a.doc.live.scene.world.vitals[at].health != 100.0 ||
            !ak_life_active(&a.doc.live.scene.world.entities[at]) || !ak_play_stop(&mut a.play,&mut a.doc,true) ||
            len(&a.doc.live.scene.world.vitals) != 0 { return 11; }
        if !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) ||
            !ak_body_edit(&mut a.doc,37,utf8_bytes("dynamic")) || !ak_editor_health_preset(&mut a,2) { return 12; }
        let shard: AkEntityId = a.doc.live.selected;
        if !ak_editor_pool_set(&mut a,shard,AkPoolProfile(2,0,3.0)) { return 13; }
        ak_editor_select(&mut a,target);
        if !probe_health_click(&mut a,vp,8) || a.doc.live.scene.world.entities[at].health.fragments.index != shard.index ||
            !probe_health_number(&mut a,vp,10,"1") || !probe_health_number(&mut a,vp,11,"12") { return 14; }
        if !ak_play_start(&mut a.play,&mut a.doc) { return 15; }
        let pos: AkWorldPosition = zero<AkWorldPosition>();
        let first: AkEntityId = ak_pool_acquire_at(&mut a.doc.live.scene,&mut a.play.game,shard,pos);
        if first.index == 0 || !ak_damage_queue(&mut a.play.game.damage,ak_damage_direct(target,first,4,50.0)) ||
            !ak_editor_play_step(&mut a) || ak_ecs_row(&a.doc.live.scene.world,first) != 0 { return 16; }
        let next: AkEntityId = ak_pool_acquire_at(&mut a.doc.live.scene,&mut a.play.game,shard,pos);
        if first.index != next.index || first.generation == next.generation ||
            !ak_damage_queue(&mut a.play.game.damage,ak_damage_direct(target,first,4,100.0)) ||
            !ak_editor_play_step(&mut a) || a.play.game.damage.rejected != 1 ||
            a.doc.live.scene.world.vitals[cast<USize>(next.index)-1].health != 25.0 { return 17; }
        if !ak_play_stop(&mut a.play,&mut a.doc,false) { return 18; }
        ak_editor_select(&mut a,shard);
        if !ak_edit_delete(&mut a.doc) || a.doc.live.scene.world.entities[at].health.pieces != 0 ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.entities[at].health.fragments.index != shard.index { return 19; }
        os_console(utf8_bytes("Health panel, numeric input, undo, regen, impact pool links, defeat, revival and generation reuse passed\n"),false);
        return 0;
    }


    fn probe_rounds() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        if !ak_edit_new(&mut a.doc,false) { return 61; }
        let mut p: AkWeaponProfile = ak_weapon_default(0);
        p.gravity = 0.0; p.drag = 0.0; p.diameter = 0.02;
        let mut g: AkGameState = zero<AkGameState>();
        for i in 0..2 {
            if !ak_edit_create(&mut a.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) || !ak_editor_weapon_write(&mut a,p) { return 62; }
            let mut f: AkFlight = zero<AkFlight>();
            f.owner = a.doc.live.selected;
            f.position = ak_world_make(510.0+cast<F64>(i)*4.0,0.0,0.0,1024.0);
            f.velocity = AkVec3(200.0-400.0*cast<F32>(i),0.0,0.0);
            push(&mut g.arsenal.flights,f);
        }
        let one: AkFlight = g.arsenal.flights[0];
        let two: AkFlight = g.arsenal.flights[1];
        resize(&mut a.doc.live.scene.world.magazines,len(&a.doc.live.scene.world.entities));
        g.arsenal.capture_shots = true;
        ak_round_contacts(&mut a.doc.live.scene,&mut g,0.02);
        let x: AkFlight = g.arsenal.flights[0]; let y: AkFlight = g.arsenal.flights[1];
        if g.arsenal.intercepts != 1 || g.arsenal.bounced != 2 || len(&g.arsenal.events) != 2 ||
            x.velocity.x >= 0.0 || x.velocity.x <= -200.0 || abs(x.velocity.x+y.velocity.x) > 0.001 ||
            x.delay < 0.009 || x.delay >= 0.01 || x.bounces != 1 || y.bounces != 1 { return 63; }
        g.arsenal.flights[0] = one; g.arsenal.flights[1] = two;
        g.arsenal.flights[1].delay = 0.019;
        g.arsenal.flights[1].position.y = 0.04;
        ak_round_contacts(&mut a.doc.live.scene,&mut g,0.02);
        if g.arsenal.intercepts != 1 { return 64; }
        g.arsenal.flights[1] = two;
        if !ak_edit_create(&mut a.doc,2,ak_world_make(511.0,0.0,0.0,1024.0),utf8_bytes("builtin:cube")) ||
            !ak_body_edit(&mut a.doc,37,utf8_bytes("static")) { return 65; }
        ak_flight_index(&a.doc.live.scene.physics,&mut g.arsenal,0.02);
        ak_round_contacts(&mut a.doc.live.scene,&mut g,0.02);
        if g.arsenal.intercepts != 1 { return 66; }
        return 0;
    }

    fn probe_scroll() -> I32 {
        let mut v: AkView = ak_view_default();
        v.yaw = 0.0; v.pitch = 0.0; v.distance = 1.5;
        v.focus = ak_world_make(0.0,0.0,511.9,1024.0);
        let before: AkWorldPosition = ak_view_camera(v).position;
        let target: AkWorldPosition = ak_world_add_offset(before,AkVec3(10.0*0.466307658,0.0,10.0),1024.0);
        for i in 0..24 {
            let last: AkWorldPosition = ak_view_camera(v).position;
            ak_view_zoom(&mut v,200.0,0.0,400.0,true);
            let cam: AkRasterCamera = ak_view_camera(v);
            let step: AkVec3 = ak_world_relative(cam.position,last,1024.0);
            let p: AkViewPoint = ak_view_project(cam,false,600.0,400.0,target);
            if abs(step.z-0.25) > 0.0001 || !p.visible || abs(p.x-500.0) > 0.002 || abs(p.y-200.0) > 0.002 { return 61; }
        }
        let last: AkWorldPosition = ak_view_camera(v).position;
        if ak_world_cells_equal(last.cell,before.cell) || abs(ak_world_relative(last,before,1024.0).z-6.0) > 0.001 { return 62; }
        ak_view_scroll(&mut v,0.0,0.0,400.0,true,1);
        if abs(ak_world_relative(ak_view_camera(v).position,last,1024.0).z-0.025) > 0.0001 { return 63; }
        ak_view_scroll(&mut v,0.0,0.0,400.0,true,2);
        if abs(ak_world_relative(ak_view_camera(v).position,last,1024.0).z-1.025) > 0.0001 { return 64; }
        ak_view_zoom(&mut v,0.0,0.0,400.0,false);
        if abs(ak_world_relative(ak_view_camera(v).position,last,1024.0).z-0.775) > 0.0001 { return 65; }
        v.ortho = true;
        let pivot: AkWorldPosition = v.focus;
        let d: F32 = v.distance;
        ak_view_zoom(&mut v,124.0,56.0,400.0,true);
        ak_view_zoom(&mut v,124.0,56.0,400.0,false);
        if abs(v.distance-d) > 0.0001 || ak_geo_length(ak_world_relative(v.focus,pivot,1024.0)) > 0.0001 { return 66; }
        v.distance = 0.01;
        ak_view_zoom(&mut v,0.0,0.0,400.0,true);
        if v.distance != 0.01 { return 67; }
        v.ortho = false; v.distance = 100000000.0;
        ak_view_zoom(&mut v,10.0,20.0,400.0,false);
        if v.distance != 100000000.0 || ak_geo_length(ak_world_relative(v.focus,pivot,1024.0)) > 0.0001 { return 68; }
        v.distance = 0.01;
        ak_view_zoom(&mut v,0.0,0.0,0.0,true);
        if ak_geo_length(ak_world_relative(v.focus,pivot,1024.0)) > 0.0001 { return 69; }
        ak_view_zoom(&mut v,0.0,0.0,400.0,true);
        if abs(ak_world_relative(v.focus,pivot,1024.0).z-0.25) > 0.0001 { return 70; }
        return 0;
    }

    fn probe_gizmos(mode: U32) -> I32 {
        let scroll: I32 = probe_scroll();
        if scroll != 0 { return scroll; }
        let mut a: AkEditor = zero<AkEditor>();
        a.view = ak_view_default(); a.view.distance = 6.0;
        a.scanned = true; a.bindings = ak_input_defaults();
        let r: AkWorkspace = ak_workspace(1500,840);
        for i in 0..7 {
            let size: AkWorkspace = ak_workspace(1280+cast<I32>(i)*160,800);
            if size.controls[44].w == 0 || size.controls[44].x < ak_tex_tab(size).x+ak_tex_tab(size).w ||
                size.controls[44].x+size.controls[44].w > size.controls[87].x { return 1; }
        }
        if !ak_edit_new(&mut a.doc,false) ||
            !ak_edit_create(&mut a.doc,8,zero<AkWorldPosition>(),utf8_bytes("builtin:default")) { return 2; }
        let selected: AkEntityId = a.doc.live.selected;
        let at: USize = cast<USize>(selected.index)-1;
        a.doc.live.scene.world.entities[at].vfx = ak_vfx_default();
        a.doc.live.scene.world.entities[at].vfx.shape = 4;
        a.doc.library.canvas_time = 0.72;
        let revision: U64 = a.doc.live.revision;
        let mut target: AkViewport = zero<AkViewport>(); target.mode = mode;
        let mut c: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut c.frame,1500,840) { return 3; }
        desk_click(&mut a,r,r.controls[44]);
        if a.desk.menu != 18 || !ak_studio_draw(&mut c,&mut target,&mut a,r) { return 4; }
        if os_arg_count() == 2 {
            let file: Buffer<U8> = os_arg(1);
            if ak_raster_save(&c.frame,slice(&file,0,len(&file))) != 0 { return 5; }
        }
        let x: I32 = r.viewport.w/2;
        let y: I32 = r.viewport.h/2;
        if ak_view_index(&target,x,y) != selected.index || ak_marker_index(&target,x,y) != selected.index { return 6; }
        let visible: AkViewStamp = ak_view_stamp(&a,1);
        let menu: AkRect = ak_menu_rect(r,&a.desk);
        let step: I32 = ak_menu_line(r,18);
        let particle: AkRect = AkRect(menu.x+6,menu.y+5+step,120,step);
        desk_click(&mut a,r,particle);
        if a.desk.menu != 18 || ak_gizmo_visible(&a.desk,0) || !ak_gizmo_visible(&a.desk,1) ||
            ak_view_same(visible,ak_view_stamp(&a,1)) { return 7; }
        if !ak_studio_draw(&mut c,&mut target,&mut a,r) || ak_marker_index(&target,x,y) != 0 { return 8; }
        desk_click(&mut a,r,particle);
        desk_click(&mut a,r,AkRect(menu.x+6,menu.y+5+10*step,120,step));
        if !ak_gizmo_visible(&a.desk,0) || ak_gizmo_visible(&a.desk,8) { return 9; }
        desk_key(&mut a,r,0x1ff1b);
        if a.desk.menu != 0 || !ak_studio_draw(&mut c,&mut target,&mut a,r) { return 10; }
        a.doc.live.selected = zero<AkEntityId>();
        ak_view_press(&mut a,&target,x,y,1);
        if a.doc.live.selected.index != selected.index || a.drag.button != 0 { return 11; }
        ak_view_press(&mut a,&target,x+34,y,1);
        if a.drag.button != 0 { return 12; }
        a.doc.live.selected = selected;
        let click: Array<U64,4> = array<Array<U64,4>>(2,cast<U64>(r.viewport.x+x),cast<U64>(r.viewport.y+y),1);
        let active: Bool = target.active;
        if mode == 2 && !active { return 31; }
        target.active = true; target.gpu.native_[0] = 1;
        if ak_view_needs_id(&target,&a,r,&click) || ak_view_index(&target,x,y) != selected.index { return 13; }
        target.active = active; target.gpu.native_[0] = 0;
        desk_click(&mut a,r,r.controls[44]);
        desk_click(&mut a,r,AkRect(menu.x+6,menu.y+5,120,step));
        if !a.desk.no_gizmos || !ak_studio_draw(&mut c,&mut target,&mut a,r) || len(&target.markers) != 0 { return 14; }
        desk_click(&mut a,r,AkRect(menu.x+6,menu.y+5+13*step,120,step));
        if !a.colliders || a.desk.no_gizmos || !ak_gizmo_visible(&a.desk,6) { return 15; }
        desk_click(&mut a,r,AkRect(menu.x+6,menu.y+5+14*step,120,step));
        if a.colliders || a.desk.gizmo_flags != 0 || !ak_gizmo_visible(&a.desk,8) || a.doc.live.revision != revision { return 16; }
        desk_key(&mut a,r,0x1ff1b);
        let mut e: AkEntity = zero<AkEntity>();
        for i in 0..8 {
            e = zero<AkEntity>();
            if i == 0 { e.emitter = ak_emitter_default(); e.components = 80; }
            if i == 1 { e.components = 4; }
            if i == 2 { e.components = 8; }
            if i == 3 { e.clip = ak_text_copy(utf8_bytes("source.wav")); }
            if i == 4 { e.decal = ak_decal_default(); }
            if i == 6 { e.components = 16; }
            if i == 7 { e.components = 80; }
            let bit: U32 = U32(1) << cast<U32>(i);
            a.desk.gizmo_flags = 192;
            if ak_marker_kind(&a.desk,&e) != cast<U32>(i) { return 17; }
            a.desk.gizmo_flags = a.desk.gizmo_flags ^ bit;
            if ak_marker_kind(&a.desk,&e) != 8 { return 18; }
        }
        a.desk.gizmo_flags = 0;
        let before: F32 = a.view.distance;
        a.hierarchy = 5; a.inspector = 6;
        desk_pointer(&mut a,r,8,r.list.x+24,r.list.y+14,1);
        desk_pointer(&mut a,r,8,r.properties.x+26,r.properties.y+20,1);
        if a.hierarchy != 2 || a.inspector != 3 || a.view.distance != before { return 24; }
        let small: AkWorkspace = ak_workspace(1024,768);
        desk_click(&mut a,small,small.menus[3]);
        if a.desk.menu != 4 { return 25; }
        a.desk.item = 7; desk_key(&mut a,small,0x1ff0d);
        if a.desk.menu != 18 { return 26; }
        desk_key(&mut a,small,0x1ff1b);
        a.desk.game = true;
        if !ak_studio_draw(&mut c,&mut target,&mut a,r) || len(&target.markers) != 0 { return 19; }
        let d: F32 = a.view.distance;
        desk_pointer(&mut a,r,8,r.viewport.x+x,r.viewport.y+y,1);
        if a.view.distance != d { return 20; }
        a.desk.game = false;
        desk_pointer(&mut a,r,8,r.viewport.x+x,r.viewport.y+y,1);
        if a.view.distance >= d { return 21; }
        a.view.ortho = true;
        if !ak_edit_create(&mut a.doc,7,zero<AkWorldPosition>(),utf8_bytes("builtin:default")) { return 22; }
        a.doc.live.scene.world.entities[cast<USize>(a.doc.live.selected.index)-1].emitter.spread = 180.0;
        if !ak_studio_draw(&mut c,&mut target,&mut a,r) || ak_marker_index(&target,x,y) != a.doc.live.selected.index { return 23; }
        if os_arg_count() == 3 {
            let option: Buffer<U8> = os_arg(1);
            if !ak_edit_equal(&option,utf8_bytes("--layout")) { return 30; }
            a.doc.path = os_arg(2);
            a.desk.gizmo_flags = 0x141; a.colliders = true; a.desk.no_gizmos = true;
            if !ak_editor_layout(&mut a,true) { return 27; }
            let mut other: AkEditor = zero<AkEditor>();
            other.doc.path = os_arg(2);
            if !ak_editor_layout(&mut other,false) || other.desk.gizmo_flags != 0x141 ||
                !other.colliders || !other.desk.no_gizmos { return 28; }
            if !ak_dock_store(&mut a.desk.dock,&a.project,&a.doc,true) || !ak_editor_layout(&mut other,false) ||
                other.desk.gizmo_flags != 0 || other.colliders || other.desk.no_gizmos { return 29; }
        }
        return 0;
    }


    fn probe_region_command(app: &mut AkEditor, text: Utf8) -> Bool {
        let line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        return ak_editor_line(app,&line);
    }

    fn probe_world_regions() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        let r: AkWorkspace = ak_workspace(1380,870);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) { return 90; }
        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
        let mut original: Buffer<U8> = buffer<U8>(0);
        let assets: U64 = app.doc.live.assets;
        if ak_scene_encode(&app.doc.live.scene,&mut original) != 0 || !ak_module_available(&app,204) ||
            probe_region_command(&mut app,"set region.radius 10") || probe_region_command(&mut app,"region off") { return 91; }
        ak_menu_open(&mut app,9,0,0); app.desk.item = 20;
        ak_menu_run(&mut app,r);
        let rows: AkPanelRows = ak_panel_rows(&app);
        if ak_module_available(&app,204) || app.doc.live.assets != assets || len(&app.doc.live.scene.world.regions) != 1 ||
            len(&rows.fields) != app.inspector+8 || rows.fields[app.inspector] != 918 || rows.fields[app.inspector+1] != 820 ||
            rows.fields[app.inspector+7] != 826 || !ak_menu_active(&app,207) { return 92; }
        let edge: I32 = r.properties.x+r.properties.w-13;
        if !ak_inspect_press(&mut app,r,edge-43,0,0,918) || app.doc.live.scene.world.entities[at].region.mode != 11 ||
            len(&app.doc.live.scene.world.regions) != 0 || !ak_inspect_press(&mut app,r,edge-52,29,1,820) || app.desk.menu != 19 { return 93; }
        app.desk.item = 1; ak_menu_run(&mut app,r);
        let sim: AkPanelRows = ak_panel_rows(&app);
        if app.doc.live.scene.world.entities[at].region.mode != 10 || len(&sim.fields) != app.inspector+5 ||
            sim.fields[app.inspector+2] != 824 || !ak_editor_begin_text(&mut app,824) ||
            !probe_number(&mut app,824,"235,5") || app.doc.live.scene.world.entities[at].region.radius != 235.5 { return 94; }
        if !probe_region_command(&mut app,"region on") || !ak_edit_history(&mut app.doc,false) ||
            len(&app.doc.live.scene.world.regions) != 0 || !ak_edit_history(&mut app.doc,true) ||
            len(&app.doc.live.scene.world.regions) != 1 || !probe_region_command(&mut app,"region stream") ||
            !ak_editor_begin_text(&mut app,821) { return 95; }
        ak_number_begin(&mut app,50); ak_number_slide(&mut app,150,true);
        if app.doc.live.scene.world.entities[at].region.active != 2 || !probe_region_command(&mut app,"region both 0 2 3 400.25 21 255") ||
            !probe_region_command(&mut app,"set region.margin 41.5") || !probe_region_command(&mut app,"region off") { return 96; }
        let revision: U64 = app.doc.live.revision;
        if probe_region_command(&mut app,"region sim 3 2 1 5 0 0") || probe_region_command(&mut app,"region both 0 2") ||
            probe_region_command(&mut app,"region stream 0 1 2 3 4 5 extra") || probe_region_command(&mut app,"region on extra") ||
            probe_region_command(&mut app,"set region.mode typo") || probe_number(&mut app,821,"1.5") || probe_number(&mut app,822,"4") ||
            probe_number(&mut app,823,"17") || probe_number(&mut app,824,"0") || probe_number(&mut app,825,"-1") ||
            probe_number(&mut app,826,"256") || app.doc.live.revision != revision { return 97; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 || len(&bytes) < 11 || bytes[9] != U8(57) { return 98; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if loaded.status != 0 || len(&loaded.scene.world.regions) != 0 { return 99; }
        let p: AkRegionSource = loaded.scene.world.entities[at].region;
        if p.mode != 11 || p.active != 0 || p.preload != 2 || p.retain != 3 || p.radius != 400.25 || p.margin != 41.5 || p.priority != 255 { return 100; }
        if !probe_region_command(&mut app,"region on") || !probe_region_command(&mut app,"set region.mode always") ||
            len(&app.doc.live.scene.world.regions) != 0 || !ak_menu_active(&app,208) ||
            !ak_inspect_press(&mut app,r,edge-10,0,0,918) || !ak_module_available(&app,204) ||
            !ak_edit_history(&mut app.doc,false) || !ak_menu_active(&app,208) ||
            !probe_region_command(&mut app,"region remove") || app.doc.live.assets != assets { return 101; }
        let mut restored: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut restored) != 0 || !ak_edit_equal(&original,slice(&restored,0,len(&restored))) { return 102; }
        let owner: AkEntityId = app.doc.live.selected;
        if !ak_editor_pool_set(&mut app,owner,ak_pool_preset(2)) || probe_region_command(&mut app,"region both") { return 105; }
        ak_module_add(&mut app,204);
        if !ak_menu_active(&app,208) || ak_module_available(&app,205) || !probe_region_command(&mut app,"region off") ||
            probe_region_command(&mut app,"set region.mode sim") || !ak_editor_pool_set(&mut app,owner,zero<AkPoolProfile>()) ||
            !probe_region_command(&mut app,"region stream") || ak_editor_pool_set(&mut app,owner,ak_pool_preset(2)) ||
            !probe_region_command(&mut app,"region remove") { return 106; }
        for i in 0..32 {
            if !probe_region_command(&mut app,"region sim") ||
                !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) { return 103; }
        }
        ak_module_add(&mut app,204);
        if len(&app.doc.live.scene.world.regions) != 32 || probe_region_command(&mut app,"region on") ||
            !probe_region_command(&mut app,"region always") || !probe_region_command(&mut app,"region on") ||
            probe_region_command(&mut app,"region stream") || !ak_menu_active(&app,208) { return 104; }
        os_console(utf8_bytes("World Region inspector, commands, history, bounds and legacy round trip passed\n"),false);
        return 0;
    }

    fn probe_nav_button(app: &mut AkEditor, vp: AkRect, i: USize) -> Unit {
        let b: AkRect = ak_ai_tile_tool(ak_ai_zone(vp),i);
        ak_ai_press(app,vp,b.x+b.w/2,b.y+b.h/2);
    }

    fn probe_route_mode(app: &mut AkEditor, vp: AkRect, i: USize) -> Unit {
        let b: AkRect = ak_ai_routing_tool(ak_ai_zone(vp),i);
        ak_ai_press(app,vp,b.x+b.w/2,b.y+b.h/2);
    }
    fn probe_route_ink(canvas: &AkCanvas, tint: U32) -> USize {
        let mut count: USize = 0;
        for y in 150..520 {
            for x in 12..1068 {
                if canvas.frame.pixels[y*1080+x] == tint { count = count+1; }
            }
        }
        return count;
    }
    fn probe_nav_routing() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        let wide: AkRect = AkRect(12,8,1056,570);
        let compact: AkRect = AkRect(12,8,312,532);
        if !ak_edit_new(&mut app.doc,false) || !probe_region_command(&mut app,"view.nav") { return 130; }
        let mut initial: Buffer<U8> = buffer<U8>(0);
        let rows: AkPanelRows = ak_panel_rows(&app);
        let base: U64 = app.doc.live.revision;
        if ak_scene_encode(&app.doc.live.scene,&mut initial) != 0 || len(&rows.fields) < 10 || rows.fields[9] != 514 ||
            !probe_region_command(&mut app,"nav.routing auto 4") || app.doc.live.revision != base { return 131; }
        let invalid: Array<Utf8,8> = array<Array<Utf8,8>>("nav.routing","nav.routing other","nav.routing auto 1",
            "nav.routing astar 4 5","nav.routing hpa -2","nav.routing flow 257","nav.routing flow 4.5","nav.routing flow x");
        for i in 0..len(&invalid) {
            if probe_region_command(&mut app,invalid[i]) || app.doc.live.revision != base { return 132; }
        }
        if !probe_region_command(&mut app,"nav.tiles off") || probe_region_command(&mut app,"nav.routing hpa") ||
            !probe_region_command(&mut app,"nav.tiles auto") || !probe_region_command(&mut app,"nav.routing hpa 16") ||
            !ak_nav_tiled(&app.doc.live.scene.world) || probe_region_command(&mut app,"nav.tiles off") ||
            !ak_edit_history(&mut app.doc,false) || ak_nav_tiled(&app.doc.live.scene.world) ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.routing.group != 16 { return 133; }
        if !ak_editor_begin_text(&mut app,514) { return 134; }
        ak_number_begin(&mut app,100); ak_number_slide(&mut app,108,true);
        if app.doc.live.scene.world.routing.group != 17 || !probe_number(&mut app,514,"1000") ||
            app.doc.live.scene.world.routing.group != 256 || !probe_number(&mut app,514,"1") ||
            app.doc.live.scene.world.routing.group != 2 { return 135; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 || len(&bytes) < 11 ||
            bytes[8] != U8(52) || bytes[9] != U8(49) { return 136; }
        let restored: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if restored.status != 0 || restored.scene.world.routing.mode != 2 || restored.scene.world.routing.group != 2 { return 137; }
        let mut original: Buffer<U8> = buffer<U8>(0);
        if !probe_region_command(&mut app,"nav.routing auto 4") || ak_scene_encode(&app.doc.live.scene,&mut original) != 0 ||
            !ak_edit_equal(&initial,slice(&original,0,len(&original))) { return 138; }
        if !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) ||
            !probe_region_command(&mut app,"nav.surface 64 16") || !probe_region_command(&mut app,"nav.tiles on 16 1 32 4") ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(-10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !probe_region_command(&mut app,"ai.add 4") { return 139; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1080,600) { return 140; }
        probe_route_mode(&mut app,compact,2);
        ak_ai_draw(&mut canvas,&mut app,wide);
        if app.ai.route.method != 2 || app.ai.route.status != 1 || app.ai.search.hpa.searches == 0 ||
            probe_route_ink(&canvas,0xffc399ff) == 0 { return 141; }
        probe_route_mode(&mut app,wide,1);
        if app.ai.route.method != 1 || app.ai.route.status != 1 { return 142; }
        probe_route_mode(&mut app,wide,3);
        ak_ai_draw(&mut canvas,&mut app,wide);
        if app.ai.route.method != 3 || app.ai.route.status != 1 || app.ai.search.flow.builds != 1 ||
            probe_route_ink(&canvas,0xff93efbe) == 0 || !probe_region_command(&mut app,"nav.path") ||
            app.ai.search.flow.builds != 1 || app.ai.search.flow.hits == 0 { return 143; }
        let rev: U64 = app.doc.live.revision;
        probe_route_mode(&mut app,compact,4);
        ak_ai_draw(&mut canvas,&mut app,wide);
        if !app.ai.hide_routing || app.doc.live.revision != rev || probe_route_ink(&canvas,0xff93efbe) != 0 { return 144; }
        probe_route_mode(&mut app,wide,4);
        ak_rect(&mut canvas.frame,AkRect(0,0,1080,600),0xff182536);
        ak_ai_draw(&mut canvas,&mut app,compact);
        for y in 0..600 {
            if canvas.frame.pixels[y*1080+11] != 0xff182536 || canvas.frame.pixels[y*1080+324] != 0xff182536 { return 145; }
        }
        if !ak_play_start(&mut app.play,&mut app.doc) { return 146; }
        for i in 0..10 {
            if !ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>()) { return 147; }
        }
        probe_route_mode(&mut app,wide,2);
        ak_ai_draw(&mut canvas,&mut app,wide);
        if app.doc.live.scene.world.routing.mode != 3 || ak_editor_begin_text(&mut app,514) ||
            probe_region_command(&mut app,"nav.routing auto") || app.play.game.ai.search.flow.uses == 0 ||
            probe_route_ink(&canvas,0xff93efbe) == 0 || !ak_play_stop(&mut app.play,&mut app.doc,false) { return 148; }
        os_console(utf8_bytes("Nav routing controls, group threshold, history, HPA* gates, flow arrows and Play passed\n"),false);
        return 0;
    }

    fn probe_nav_tiles() -> I32 {
        let routing: I32 = probe_nav_routing();
        if routing != 0 { return routing; }
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        let wide: AkRect = AkRect(12,8,1056,570);
        let compact: AkRect = AkRect(12,8,312,532);
        if !ak_edit_new(&mut app.doc,false) || !probe_region_command(&mut app,"view.nav") || app.media.panel != 3 { return 107; }
        let mut original: Buffer<U8> = buffer<U8>(0);
        let base: U64 = app.doc.live.revision;
        if ak_scene_encode(&app.doc.live.scene,&mut original) != 0 || ak_nav_tiled(&app.doc.live.scene.world) ||
            !probe_region_command(&mut app,"nav.tiles auto") || app.doc.live.revision != base { return 108; }
        let invalid: Array<Utf8,12> = array<Array<Utf8,12>>("nav.tiles","nav.tiles other","nav.tiles on 32 2 96",
            "nav.tiles on 32 2 96 4 more","nav.tiles on 8 2 96 4","nav.tiles on 32 9 96 4","nav.tiles on 32 -1 96 4",
            "nav.tiles auto 32 2 8 4","nav.tiles on 32 2 257 4","nav.tiles on 32 2 96 0","nav.tiles on 32 2 9 10","nav.tiles off 16 0 96 17");
        for i in 0..len(&invalid) {
            if probe_region_command(&mut app,invalid[i]) || app.doc.live.revision != base { return 109; }
        }
        let rows: AkPanelRows = ak_panel_rows(&app);
        if len(&rows.fields) < 9 || rows.fields[6] != 511 || rows.fields[7] != 512 || rows.fields[8] != 513 { return 110; }
        probe_nav_button(&mut app,wide,1); probe_nav_button(&mut app,compact,3);
        if !ak_nav_tiled(&app.doc.live.scene.world) || app.doc.live.scene.world.nav_tiles.side != 16 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.nav_tiles.side != 32 ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.nav_tiles.side != 16 ||
            !ak_editor_begin_text(&mut app,511) { return 111; }
        ak_number_begin(&mut app,50); ak_number_slide(&mut app,58,true);
        if app.doc.live.scene.world.nav_tiles.radius != 3 || !probe_number(&mut app,512,"9") || !probe_number(&mut app,513,"16") ||
            app.doc.live.scene.world.nav_tiles.builds != 9 || !probe_number(&mut app,513,"3") || !probe_number(&mut app,512,"32") ||
            !probe_region_command(&mut app,"nav.tiles off") || ak_nav_tiled(&app.doc.live.scene.world) { return 112; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 || len(&bytes) < 11 || bytes[8] != U8(52) || bytes[9] != U8(48) { return 113; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        let t: AkNavTiling = loaded.scene.world.nav_tiles;
        if loaded.status != 0 || t.mode != 2 || t.side != 16 || t.radius != 3 || t.capacity != 32 || t.builds != 3 { return 114; }
        let mut restored: Buffer<U8> = buffer<U8>(0);
        if !probe_region_command(&mut app,"nav.tiles auto 32 2 96 4") || ak_scene_encode(&app.doc.live.scene,&mut restored) != 0 ||
            !ak_edit_equal(&original,slice(&restored,0,len(&restored))) { return 115; }

        if !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) ||
            !probe_region_command(&mut app,"nav.surface 64 16") || !probe_region_command(&mut app,"nav.tiles on 16 1 32 3") ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(-10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !probe_region_command(&mut app,"ai.add 4") || !probe_region_command(&mut app,"nav.bake") ||
            app.ai.mesh.side != 16 || app.ai.mesh.tile_stats.resident < 2 || app.ai.mesh.tile_stats.seams == 0 { return 116; }
        if !probe_region_command(&mut app,"nav.path") || app.ai.route.status != 1 || app.ai.route.length < 19.9 ||
            !ak_ai_preview(&mut app.doc,&mut app.ai,false) || app.ai.route.status != 1 { return 117; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1080,600) { return 118; }
        let revision: U64 = app.doc.live.revision;
        ak_ai_draw(&mut canvas,&mut app,wide);
        let mut seams: USize = 0; let mut path: USize = 0;
        for y in 120..520 {
            for x in 12..1068 {
                let color: U32 = canvas.frame.pixels[y*1080+x];
                if color == 0xff57effa { seams = seams+1; }
                if color == 0xffffc366 { path = path+1; }
            }
        }
        if seams == 0 || path == 0 { return 119; }
        probe_nav_button(&mut app,compact,6); probe_nav_button(&mut app,wide,7);
        ak_rect(&mut canvas.frame,AkRect(0,0,1080,600),0xff182536);
        ak_ai_draw(&mut canvas,&mut app,compact);
        for y in 0..600 {
            if canvas.frame.pixels[y*1080+11] != 0xff182536 || canvas.frame.pixels[y*1080+324] != 0xff182536 { return 125; }
        }
        if !app.ai.hide_grid || !app.ai.local_view || app.doc.live.revision != revision ||
            !probe_region_command(&mut app,"select.id 4") || !ak_ai_preview(&mut app.doc,&mut app.ai,false) ||
            app.ai.focus.index != 4 || app.ai.route.status != 0 { return 120; }
        probe_nav_button(&mut app,wide,6);
        let spot: AkVec3 = ak_ai_foot(&app.doc.live.scene,&app.ai.mesh,app.doc.live.selected);
        if !ak_tile_invalidate(&mut app.ai.mesh,AkAabb(spot,spot)) { return 126; }
        ak_tile_publish(&mut app.ai.mesh);
        ak_ai_draw(&mut canvas,&mut app,wide);
        let mut dirty: USize = 0;
        for y in 120..520 {
            for x in 12..1068 { if canvas.frame.pixels[y*1080+x] == 0xff402735 { dirty = dirty+1; } }
        }
        if dirty == 0 || !probe_region_command(&mut app,"nav.bake") || app.ai.mesh.tile_stats.dirty != 0 { return 127; }
        if !ak_play_start(&mut app.play,&mut app.doc) { return 121; }
        for i in 0..8 {
            if !ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>()) { return 122; }
        }
        ak_ai_draw(&mut canvas,&mut app,wide);
        probe_nav_button(&mut app,wide,2);
        if app.play.game.ai.mesh.side != 16 || app.play.game.ai.mesh.tile_stats.resident == 0 ||
            probe_region_command(&mut app,"nav.tiles off") || ak_editor_begin_text(&mut app,512) ||
            !ak_nav_tiled(&app.doc.live.scene.world) || !ak_play_stop(&mut app.play,&mut app.doc,false) { return 123; }
        probe_nav_button(&mut app,compact,2);
        if !probe_region_command(&mut app,"nav.bake") || app.ai.mesh.side != 0 || len(&app.ai.mesh.tiles) != 0 ||
            len(&app.ai.mesh.polys) == 0 { return 124; }
        if !ak_edit_create(&mut app.doc,1,ak_world_make(29.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !probe_region_command(&mut app,"nav.tiles on 16 0 9 2") || probe_region_command(&mut app,"nav.path 4") ||
            app.ai.mesh.tile_stats.clipped == 0 || app.ai.mesh.tile_stats.resident > 9 { return 128; }
        if !probe_region_command(&mut app,"nav.tiles auto") || ak_nav_tiled(&app.doc.live.scene.world) ||
            !probe_region_command(&mut app,"region stream") || !ak_nav_tiled(&app.doc.live.scene.world) ||
            !probe_region_command(&mut app,"nav.bake") || app.ai.mesh.side != 16 ||
            !probe_region_command(&mut app,"region remove") || ak_nav_tiled(&app.doc.live.scene.world) { return 129; }
        os_console(utf8_bytes("Nav tiles controls, scene round trip, cross-tile route, grid, focus and Play passed\n"),false);
        return 0;
    }

    fn probe_sim_button(app: &mut AkEditor, vp: AkRect, i: USize) -> Unit {
        let b: AkRect = ak_ai_sim_tool(ak_ai_sim_zone(vp),i);
        ak_ai_press(app,vp,b.x+b.w/2,b.y+b.h/2);
    }

    fn probe_sim_lod() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        let wide: AkRect = AkRect(12,8,1056,570);
        let compact: AkRect = AkRect(12,8,312,532);
        let mut original: Buffer<U8> = buffer<U8>(0);
        if !ak_edit_new(&mut app.doc,false) || !probe_region_command(&mut app,"view.nav") ||
            ak_scene_encode(&app.doc.live.scene,&mut original) != 0 { return 150; }
        let base: U64 = app.doc.live.revision;
        if !probe_region_command(&mut app,"sim.lod off") || !probe_region_command(&mut app,"sim.lod off 32 96 256 4 2 6 20 256 16 12") ||
            app.doc.live.revision != base { return 151; }
        let invalid: Array<Utf8,17> = array<Array<Utf8,17>>("sim.lod","sim.lod on","sim.lod ai 32 96",
            "sim.lod all 32 96 256 4 2 6 20 256 16 12 x","sim.lod ai 1x 96 256 0 2 6 20 256 16 12",
            "sim.lod ai 32 96 256 NaN 2 6 20 256 16 12","sim.lod ai 32 32 256 4 2 6 20 256 16 12",
            "sim.lod ai 32 96 256 32 2 6 20 256 16 12","sim.lod ai 32 96 256 -1 2 6 20 256 16 12",
            "sim.lod ai 32 96 256 4 7 6 20 256 16 12","sim.lod ai 32 96 256 4 2 6 3601 256 16 12",
            "sim.lod ai 32 96 256 4 2 6 20 0 16 12","sim.lod ai 32 96 256 4 2 6 20 1048577 16 12",
            "sim.lod ai 32 96 256 4 2 6 20 256 65537 12","sim.lod ai 32 96 256 4 2 6 20 256 16 0",
            "sim.lod ai 32 96 256 4 2 6 20 256 16 2.5","sim.lod ai 32 96 256 4 2 6 20 256 16 4294967297");
        for i in 0..len(&invalid) {
            if probe_region_command(&mut app,invalid[i]) || app.doc.live.revision != base { return 152; }
        }
        if !probe_region_command(&mut app,"sim.lod all 12.5 42 100 1 4 6 9 128 3 12") ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.sim_policy.mode != 0 ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.sim_policy.mode != 2 ||
            !probe_region_command(&mut app,"sim.lod off") || app.doc.live.scene.world.sim_policy.near_ != 12.5 { return 153; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 || len(&bytes) < 11 ||
            bytes[8] != U8(52) || bytes[9] != U8(50) { return 154; }
        let restored: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        let p: AkSimPolicy = restored.scene.world.sim_policy;
        if restored.status != 0 || p.mode != 0 || p.near_ != 12.5 || p.mid != 42.0 || p.far_ != 100.0 || p.margin != 1.0 ||
            p.medium != 4 || p.distant != 6 || p.background != 9 || p.budget != 128 || p.paths != 3 || p.delay != 12 { return 155; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1080,600) { return 156; }
        ak_rect(&mut canvas.frame,AkRect(0,0,1080,600),0xff182536);
        probe_route_mode(&mut app,compact,5);
        let rows: AkPanelRows = ak_panel_rows(&app);
        if !app.ai.simulation || len(&rows.fields) != 10 { return 157; }
        for i in 0..10 {
            if rows.fields[i] != i+550 || !ak_number_field(i+550) || !ak_editor_begin_text(&mut app,i+550) ||
                len(&app.text) == 0 || !ak_editor_commit_text(&mut app) { return 158; }
        }
        probe_sim_button(&mut app,compact,2);
        if app.doc.live.scene.world.sim_policy.mode != 1 || !ak_editor_begin_text(&mut app,550) { return 159; }
        ak_number_begin(&mut app,100); ak_number_slide(&mut app,108,true);
        if app.doc.live.scene.world.sim_policy.near_ != 14.5 || !probe_number(&mut app,553,"2,5") ||
            !probe_number(&mut app,554,"25") || !probe_number(&mut app,556,"1") || !probe_number(&mut app,557,"0") ||
            !probe_number(&mut app,558,"70000") || !probe_number(&mut app,559,"3601") { return 160; }
        let changed: AkSimPolicy = app.doc.live.scene.world.sim_policy;
        if changed.margin != 2.5 || changed.medium != 6 || changed.background != 6 || changed.budget != 1 ||
            changed.paths != 65536 || changed.delay != 3600 { return 161; }
        ak_ai_draw(&mut canvas,&mut app,compact);
        for y in 0..600 {
            if canvas.frame.pixels[y*1080+11] != 0xff182536 || canvas.frame.pixels[y*1080+324] != 0xff182536 { return 162; }
        }
        probe_sim_button(&mut app,wide,4);
        let mut reset: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut reset) != 0 || !ak_edit_equal(&original,slice(&reset,0,len(&reset))) { return 163; }
        probe_sim_button(&mut app,wide,3);
        if !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) ||
            !probe_region_command(&mut app,"nav.surface 64 16") || !probe_region_command(&mut app,"nav.routing auto 5") ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(-10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !ak_edit_create(&mut app.doc,1,ak_world_make(10.0,0.0,1.0,1024.0),utf8_bytes("")) ||
            !probe_region_command(&mut app,"ai.add 4") || app.doc.live.scene.world.sim_policy.mode != 2 ||
            !probe_region_command(&mut app,"nav.path") || !probe_region_command(&mut app,"sim.lod ai") ||
            !probe_number(&mut app,557,"128") { return 164; }
        probe_sim_button(&mut app,wide,3);
        if app.ai.revision != app.doc.live.revision || !ak_ai_preview(&mut app.doc,&mut app.ai,false) ||
            app.ai.route.status != 1 || !ak_play_start(&mut app.play,&mut app.doc) { return 168; }
        for i in 0..8 {
            if !ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>()) { return 165; }
        }
        probe_sim_button(&mut app,compact,1);
        probe_sim_button(&mut app,wide,4);
        ak_ai_draw(&mut canvas,&mut app,wide);
        let mut selected: Buffer<U8> = buffer<U8>(0);
        ak_ai_sim_selected(&app.doc.live.scene.world,app.doc.live.selected,&mut selected);
        let stats: AkSimStats = app.doc.live.scene.world.schedule.stats;
        if app.doc.live.scene.world.sim_policy.mode != 2 || app.doc.live.scene.world.schedule.tick == 0 ||
            stats.near_+stats.medium+stats.distant+stats.background != 1 || stats.ran+stats.deferred != stats.due ||
            len(&selected) == 0 || ak_editor_begin_text(&mut app,557) || probe_region_command(&mut app,"sim.lod off") ||
            !ak_play_stop(&mut app.play,&mut app.doc,false) { return 166; }
        probe_sim_button(&mut app,compact,0);
        if app.ai.simulation || app.doc.live.scene.world.schedule.tick != 0 || app.doc.live.scene.world.sim_policy.mode != 2 ||
            app.doc.live.scene.world.routing.group != 5 { return 167; }
        os_console(utf8_bytes("Simulation LOD commands, inspector, history, legacy reset, live counts and Play isolation passed\n"),false);
        return 0;
    }

    fn probe_studio_modules() -> I32 {
        let lod: I32 = probe_sim_lod();
        if lod != 0 { return lod; }
        let regions: I32 = probe_world_regions();
        if regions != 0 { return regions; }
        let tiles: I32 = probe_nav_tiles();
        if tiles != 0 { return tiles; }
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,1,zero<AkWorldPosition>(),utf8_bytes("")) { return 1; }
        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
        let rows: AkPanelRows = ak_panel_rows(&app);
        if len(&rows.fields) != 5 || rows.fields[1] != 901 { return 2; }
        if !ak_desk_component(&mut app.doc,71) { return 3; }
        let camera: AkPanelRows = ak_panel_rows(&app);
        for i in 0..len(&camera.fields) {
            if camera.fields[i] >= 909 { return 4; }
        }
        ak_module_add(&mut app,194); ak_module_add(&mut app,195);
        if (app.doc.live.scene.world.entities[at].modules & U32(6144)) != 6144 { return 5; }
        ak_module_add(&mut app,188); ak_module_add(&mut app,189);
        if app.doc.live.scene.world.entities[at].health.maximum <= 0.0 || app.doc.live.scene.world.entities[at].weapon.magazine == 0 { return 6; }
        if !ak_module_change(&mut app,14,false) || !ak_module_change(&mut app,15,false) ||
            !ak_module_change(&mut app,3,false) { return 7; }
        if !ak_weather_geo(&mut app.doc,0,0.0) || !ak_weather_geo(&mut app.doc,1,0.0) ||
            !ak_weather_geo(&mut app.doc,2,0.0) || !ak_weather_geo(&mut app.doc,4,3.0) ||
            !ak_weather_geo(&mut app.doc,5,20.0) || !ak_weather_geo(&mut app.doc,6,12.0) ||
            ak_weather_geo(&mut app.doc,8,60.0) || !ak_weather_geo(&mut app.doc,8,9.0) { return 8; }
        let w: AkWeather = app.doc.live.scene.world.weather;
        let noon: AkCelestial = ak_geo_ephemeris(w.geo,0.0);
        let morn: AkCelestial = ak_geo_ephemeris(w.geo,-0.25);
        let eve: AkCelestial = ak_geo_ephemeris(w.geo,0.25);
        if noon.sun.y < 0.995 || morn.sun.x < 0.98 || eve.sun.x > -0.98 ||
            abs(ak_geo_length(noon.moon)-1.0) > 0.0001 || ak_geo_dot(noon.sun,noon.moon) < -0.999 { return 9; }
        let mut clock: AkGeoClock = w.geo;
        clock.values[2] = 180.0; clock.values[6] = 15.0;
        if ak_geo_length(ak_geo_subtract(ak_geo_ephemeris(clock,0.0).sun,noon.sun)) > 0.00001 { return 10; }
        clock.values[4] = 2.0; clock.values[5] = 29.0;
        if ak_geo_clock_valid(clock) { return 11; }
        clock.values[3] = 2024.0;
        if !ak_geo_clock_valid(clock) { return 12; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return 13; }
        let mut loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if loaded.status != 0 { os_console(slice(&bytes,0,len(&bytes)),true); return 14; }
        if loaded.scene.world.weather.geo.values[8] != 9.0 || !loaded.scene.world.weather.geo.active ||
            loaded.scene.world.entities[at].modules != app.doc.live.scene.world.entities[at].modules { return 15; }
        ak_modules_start(&mut loaded.scene);
        if loaded.scene.world.entities[at].weapon.magazine != 0 || loaded.scene.world.entities[at].health.maximum != 0.0 ||
            (loaded.scene.world.entities[at].components & 4) != 0 || app.doc.live.scene.world.entities[at].weapon.magazine == 0 { return 16; }
        if !ak_play_start(&mut app.play,&mut app.doc) || !ak_editor_play_step(&mut app) || !ak_play_stop(&mut app.play,&mut app.doc,true) ||
            app.doc.live.scene.world.entities[at].weapon.magazine == 0 || (app.doc.live.scene.world.entities[at].components & 4) == 0 { return 28; }
        if !ak_module_change(&mut app,14,true) || app.doc.live.scene.world.entities[at].health.maximum != 0.0 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[at].health.maximum <= 0.0 { return 17; }
        app.play.panel = false;
        app.view.tool = 20;
        let mut drag: AkDrag = ak_drag_begin(app.view,1,450.0,300.0);
        if !ak_drag_handle(&mut drag,&app.doc,900.0,600.0) || drag.axis != 3 { return 18; }
        ak_drag_move(&mut drag,&mut app.view,&mut app.doc,499.0,251.0,600.0);
        if !ak_drag_finish(&mut app.doc,&mut drag,true) { return 19; }
        let scale: AkVec3 = app.doc.live.scene.world.entities[at].transform.value.scale;
        if scale.x < 1.5 || scale.y != scale.x || scale.z != scale.x { return 20; }
        app.view.tool = 19; app.view.yaw = 0.0; app.view.pitch = 0.0;
        drag = ak_drag_begin(app.view,1,495.0,345.0);
        if !ak_drag_handle(&mut drag,&app.doc,900.0,600.0) || drag.axis != 2 { return 21; }
        ak_drag_move(&mut drag,&mut app.view,&mut app.doc,405.0,345.0,600.0);
        if !ak_drag_finish(&mut app.doc,&mut drag,true) ||
            abs(abs(app.doc.live.scene.world.entities[at].transform.value.rotation.z)-90.0) > 0.05 { return 22; }
        let r: AkWorkspace = ak_workspace(960,640);
        let mut target: AkViewport = zero<AkViewport>(); target.mode = 1;
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,960,640) { return 23; }
        for i in 0..6 {
            app.desk.menu = 5; app.desk.item = 2;
            ak_menu_run(&mut app,r);
            if !app.ui.open || app.desk.menu != 0 || !ak_studio_draw(&mut canvas,&mut target,&mut app,r) ||
                !ak_desk_action(&mut app,46) || app.ui.open { return 24; }
        }
        for i in 0..143 { ak_desk_note(&mut app.desk,utf8_bytes("Entry"),i == 142); }
        app.desk.dock.tab = 1;
        ak_shelf_press(&mut app,r,r.shelf_tools[4].x+3,r.shelf_tools[4].y+4);
        if len(&app.text_clip) < 1200 || !ak_text_contains(slice(&app.text_clip,0,len(&app.text_clip)),utf8_bytes("ERROR")) { return 25; }
        let mut pixels: Buffer<U32> = buffer<U32>(99);
        for i in 0..99 { pixels[i] = U32(0xff0000ff); }
        let linear: Array<F32,256> = ak_texture_linear();
        let texture: AkTexture = ak_texture_build(AkImage(11,9,move pixels,true),&linear);
        if len(&texture.levels) != 4 || texture.levels[3].width != 1 ||
            !ak_bc3_eligible(&texture,true,true) || ak_bc3_eligible(&texture,true,false) { return 26; }
        let edge: Array<U32,16> = ak_bc3_texels(&texture,texture.levels[0],8,8,&linear);
        let block: Array<U32,4> = ak_bc3_block(&edge);
        if block[2] != U32(0xf800f800) || block[0] != 65535 { return 27; }
        let mut pair: Buffer<U32> = buffer<U32>(2);
        pair[0] = ak_image_rgba(255,128,128,255);
        pair[1] = ak_image_rgba(128,255,128,255);
        let normal: AkTexture = ak_texture_build_semantic(AkImage(2,1,move pair,true),&linear,true,true);
        let n: AkVec3 = ak_texture_raw_pixel(normal.pixels[2]).color;
        if abs(n.x-0.854) > 0.01 || abs(n.y-n.x) > 0.001 || ak_bc3_eligible(&normal,true,true) { return 29; }
        return probe_rounds();
    }

    fn probe_cards_wait(app: &mut AkEditor, pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>) -> Bool {
        let start: U64 = os_monotonic_ns();
        while true {
            ak_cards_tick(app,pending);
            if len(&*pending) == 0 && app.browser.check == 0 { return true; }
            if os_monotonic_ns()-start > 30000000000 { return false; }
        }
    }

    fn probe_asset_cards() -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1440,900);
        let mut jobs: Buffer<Resource<AkBootThread,ak_boot_drop>> = buffer<Resource<AkBootThread,ak_boot_drop>>(0);
        let root: Slice<U8> = utf8_bytes("cards/Assets");
        a.doc.root = ak_text_copy(root); a.view = ak_view_default();
        if os_make_directories(utf8_bytes("cards/Assets/.akrefs")) != 0 || !ak_edit_new(&mut a.doc,false) { return 1; }
        let mesh: Slice<U8> = utf8_bytes("cards/Assets/model.obj");
        let obj: Slice<U8> = utf8_bytes("v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1 2 3\n");
        if os_file_write_atomic(mesh,obj) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/cracked.obj"),utf8_bytes("f 1 2 3\n")) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/blue.mtl"),utf8_bytes("newmtl Blue\nKd 0.1 0.2 0.9\n")) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/survey.xyz"),utf8_bytes("750000,500000,0\n750001 500002 1\n")) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/noise.pts"),utf8_bytes("1\nnot a point\n")) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/survey.las"),utf8_bytes("LAS")) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/.akrefs/ignored.obj"),obj) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/model.akgrade"),obj) != 0 { return 2; }
        let mut wav: Buffer<U8> = ak_wave_header(2);
        resize(&mut wav,52); wav[45] = 100;
        let mut tga: Buffer<U8> = buffer<U8>(21);
        tga[2] = 2; tga[12] = 1; tga[14] = 1; tga[16] = 24; tga[20] = 255;
        let side: Slice<U8> = utf8_bytes("cards/Assets/model.obj.akimport");
        let meta: Buffer<U8> = ak_texture_settings(AkTextureImport(1,0,false,false,false));
        if os_file_write_atomic(utf8_bytes("cards/Assets/pop.wav"),slice(&wav,0,len(&wav))) != 0 ||
            os_file_write_atomic(utf8_bytes("cards/Assets/chip.tga"),slice(&tga,0,len(&tga))) != 0 ||
            os_file_write_atomic(side,slice(&meta,0,len(&meta))) != 0 { return 3; }
        if !ak_edit_create(&mut a.doc,2,zero<AkWorldPosition>(),utf8_bytes("model.obj")) ||
            !ak_edit_save(&mut a.doc,utf8_bytes("cards/Assets/sample.akscene")) { return 4; }
        let pak: Slice<U8> = utf8_bytes("cards/demo.akpak");
        if !ak_edit_export_game(&mut a.doc,pak) { return 5; }
        if !ak_prefab_save(&mut a.doc,utf8_bytes("sample.akprefab"),false) { return 6; }
        if !ak_editor_index(&mut a,false) || len(&a.manifest.records) != 10 { return 7; }
        let list: Array<Utf8,10> = array<Array<Utf8,10>>("model.obj","cracked.obj","blue.mtl","survey.xyz",
            "noise.pts","survey.las","pop.wav","chip.tga","sample.akscene","sample.akprefab");
        let expected: Array<U32,10> = array<Array<U32,10>>(1,2,1,6,2,5,1,1,1,1);
        let mut idx: Array<USize,10> = zero<Array<USize,10>>();
        for i in 0..10 {
            let at: USize = ak_browser_find(&a.manifest,utf8_bytes(list[i]));
            if at < 7 || at >= 17 { return 8; }
            idx[i] = at-7;
        }
        let revision: U64 = a.doc.live.revision;
        let guid: AkAssetGuid = a.manifest.records[idx[0]].guid;
        if !ak_browser_select(&mut a.browser,&a.manifest,&a.doc.root,idx[0]+7) || a.browser.preview.width != 0 { return 9; }
        ak_cards_tick(&mut a,&mut jobs);
        if len(&jobs) == 0 { return 10; }
        ak_cards_build(&mut a,pak);
        if !probe_cards_wait(&mut a,&mut jobs) || a.doc.live.revision != revision || a.browser.preview.width != 64 { return 11; }
        for i in 0..10 {
            let state: &AkCardState = &a.browser.cards[idx[i]];
            if state.check != expected[i] {
                os_console(utf8_bytes(ak_card_check_title(state.check)),true); os_console(utf8_bytes("   "),true);
                os_console(utf8_bytes(list[i]),true); os_console(slice(&state.detail,0,len(&state.detail)),true);
                return 20+cast<I32>(i);
            }
            if state.pack.state != 3 && i != 0 { return 30+cast<I32>(i); }
        }
        if a.browser.cards[idx[0]].pack.state != 1 || len(&a.desk.thumbs) != 7 { return 40; }
        if !ak_editor_browser(&mut a,utf8_bytes("sort"),utf8_bytes("Status")) ||
            a.browser.cards[a.browser.order[0]].check != 2 || !ak_editor_browser(&mut a,utf8_bytes("state"),utf8_bytes("Issues")) { return 41; }
        let rows: AkShelfRows = ak_shelf_rows(&a,r.contents);
        if len(&rows.entries) != 2 { return 42; }
        a.browser.filter = 0;
        ak_asset_write_guid(&mut a.desk.filter,guid);
        let hits: AkShelfRows = ak_shelf_rows(&a,r.contents);
        if len(&hits.entries) != 1 || hits.entries[0] != idx[0]+7 { return 43; }
        resize(&mut a.desk.filter,0);
        if !ak_editor_browser(&mut a,utf8_bytes("type"),utf8_bytes("Cloud")) { return 44; }
        let clouds: AkShelfRows = ak_shelf_rows(&a,r.contents);
        if len(&clouds.entries) != 3 { return 45; }
        a.browser.kind = 0;
        let mut c: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut c.frame,1440,900) || r.shelf_tools[10].w == 0 { return 46; }
        ak_shelf_draw(&mut c,&mut a,r);
        let info: AkRect = r.shelf_tools[8];
        ak_shelf_press(&mut a,r,info.x+1,info.y+1);
        if !a.browser.info { return 47; }
        ak_card_info_draw(&mut c,r,&a);
        let copy: AkRect = ak_card_info_rect(r,0);
        let click: Array<U64,4> = array<Array<U64,4>>(2,0,0,1);
        if !ak_card_info_mouse(&mut a,r,copy.x+1,copy.y+1,&click) ||
            !ak_text_contains(slice(&a.text_clip,0,len(&a.text_clip)),utf8_bytes("Packed")) { return 48; }
        let other: Buffer<U8> = ak_texture_settings(AkTextureImport(2,0,false,false,false));
        if os_file_write_atomic(side,slice(&other,0,len(&other))) != 0 { return 49; }
        let retry: AkRect = ak_card_info_rect(r,1);
        if !ak_card_info_mouse(&mut a,r,retry.x+1,retry.y+1,&click) || !probe_cards_wait(&mut a,&mut jobs) ||
            a.browser.cards[idx[0]].pack.state != 2 || a.browser.cards[idx[0]].check != 1 { return 50; }
        if os_file_write_atomic(side,slice(&meta,0,len(&meta))) != 0 ||
            os_file_write_atomic(mesh,utf8_bytes("v 0 0 0\nv 2 0 0\nv 0 1 0\nf 1 2 3\n")) != 0 { return 51; }
        ak_cards_reset(&mut a,true);
        if !probe_cards_wait(&mut a,&mut jobs) || a.browser.cards[idx[0]].pack.state != 2 ||
            !ak_asset_same_guid(guid,a.manifest.records[idx[0]].guid) { return 52; }
        if os_file_write_atomic(pak,utf8_bytes("corrupt")) != 0 { return 53; }
        ak_cards_reset(&mut a,true);
        if !probe_cards_wait(&mut a,&mut jobs) || a.browser.cards[idx[0]].pack.state != 5 { return 54; }
        let check: AkRect = r.shelf_tools[10];
        ak_shelf_press(&mut a,r,check.x+1,check.y+1);
        ak_cards_tick(&mut a,&mut jobs);
        if a.browser.check != 1 || len(&jobs) != 1 { return 55; }
        ak_shelf_press(&mut a,r,check.x+1,check.y+1);
        if !probe_cards_wait(&mut a,&mut jobs) || a.browser.cards[idx[0]].pack.state != 0 { return 56; }
        // Saving the linked prefab dirtied the source scene. A real switch
        // must pass the editor's unsaved-changes guard before it can commit.
        if !ak_edit_save(&mut a.doc,utf8_bytes("cards/Before.akscene")) { return 57; }
        // Leave the corrupt archive's inventory in flight. Two projects may
        // have the same generation counter and a model with the same name.
        ak_shelf_press(&mut a,r,check.x+1,check.y+1);
        ak_cards_tick(&mut a,&mut jobs);
        if a.browser.check != 1 || len(&jobs) != 1 { return 57; }
        let epoch: U64 = a.browser.generation;
        let second: Slice<U8> = utf8_bytes("cards/Second");
        if !ak_editor_load_project(&mut a,second,utf8_bytes(""),1) {
            os_console(slice(&a.doc.error,0,len(&a.doc.error)),true);
            return 58;
        }
        if !ak_edit_equal(&a.project.root,second) || a.browser.check != 0 ||
            len(&a.browser.archive) != 0 || len(&a.desk.thumbs) != 0 { return 63; }
        if os_file_write_atomic(utf8_bytes("cards/Second/Assets/model.obj"),obj) != 0 ||
            !ak_editor_index(&mut a,false) { return 59; }
        let slot: USize = ak_browser_find(&a.manifest,utf8_bytes("model.obj"));
        if slot < 7 || slot-7 >= len(&a.browser.cards) { return 60; }
        let current: AkAssetGuid = a.manifest.records[slot-7].guid;
        ak_cards_reset(&mut a,true);
        a.browser.generation = epoch;
        if !probe_cards_wait(&mut a,&mut jobs) || a.browser.generation != epoch ||
            a.browser.cards[slot-7].pack.state == 5 || a.browser.cards[slot-7].check != 1 ||
            !ak_asset_same_guid(current,a.manifest.records[slot-7].guid) { return 61; }
        if !ak_browser_select(&mut a.browser,&a.manifest,&a.doc.root,slot) ||
            !probe_cards_wait(&mut a,&mut jobs) || a.browser.preview.width != 64 { return 62; }
        return 0;
    }

    fn probe_editor_seven() -> I32 {
        // Independent, topocentric geometric directions, no refraction. Moshier, UTC, sea level.
        let mut clock: AkGeoClock = zero<AkGeoClock>();
        clock.active = true;
        clock.values = array<Array<F32,10>>(55.755800000,37.617300000,180.000000000,2026.000000000,12.000000000,22.000000000,6.000000000,37.000000000,11.000000000,0.000000000);
        let sky0: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky0.sun,AkVec3(0.916735503,-0.307963793,-0.254468702))) > 0.00035 { return 1; }
        if ak_geo_length(ak_geo_subtract(sky0.moon,AkVec3(-0.760742457,0.068557878,0.645422909))) > 0.00035 { return 2; }
        clock.values = array<Array<F32,10>>(40.710000000,-74.000000000,-300.000000000,2024.000000000,2.000000000,29.000000000,23.000000000,59.000000000,59.000000000,0.000000000);
        let sky1: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky1.sun,AkVec3(-0.035788700,-0.835267787,0.548677403))) > 0.00035 { return 3; }
        if ak_geo_length(ak_geo_subtract(sky1.moon,AkVec3(0.820018627,0.150570068,-0.552175793))) > 0.00035 { return 4; }
        clock.values = array<Array<F32,10>>(0.000000000,0.000000000,0.000000000,2000.000000000,1.000000000,1.000000000,12.000000000,0.000000000,0.000000000,0.000000000);
        let sky2: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky2.sun,AkVec3(0.013193554,0.920182366,-0.391267610))) > 0.00035 { return 5; }
        if ak_geo_length(ak_geo_subtract(sky2.moon,AkVec3(-0.839636036,0.508586217,-0.190660397))) > 0.00035 { return 6; }
        clock.values = array<Array<F32,10>>(78.223000000,15.640000000,120.000000000,2026.000000000,6.000000000,21.000000000,0.000000000,15.000000000,12.000000000,0.000000000);
        let sky3: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky3.sun,AkVec3(-0.174800567,0.205499316,0.962919931))) > 0.00035 { return 7; }
        if ak_geo_length(ak_geo_subtract(sky3.moon,AkVec3(-0.998890210,0.042881276,0.019481908))) > 0.00035 { return 8; }
        clock.values = array<Array<F32,10>>(-33.869000000,151.210000000,600.000000000,1990.000000000,9.000000000,23.000000000,18.000000000,3.000000000,7.000000000,0.000000000);
        let sky4: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky4.sun,AkVec3(-0.997727453,-0.055778740,-0.037797649))) > 0.00035 { return 9; }
        if ak_geo_length(ak_geo_subtract(sky4.moon,AkVec3(-0.702702979,0.711002067,0.026164558))) > 0.00035 { return 10; }
        clock.values = array<Array<F32,10>>(27.717200000,85.324000000,345.000000000,2030.000000000,7.000000000,4.000000000,0.000000000,0.000000000,1.000000000,0.000000000);
        let sky5: AkCelestial = ak_geo_ephemeris(clock,0.0);
        if ak_geo_length(ak_geo_subtract(sky5.sun,AkVec3(-0.032304518,-0.633967599,0.772684607))) > 0.00035 { return 11; }
        if ak_geo_length(ak_geo_subtract(sky5.moon,AkVec3(-0.550197637,-0.622954220,0.556067083))) > 0.00035 { return 12; }
        let linear: Array<F32,256> = ak_texture_linear();
        let mut img: AkImage = AkImage(256,129,buffer<U32>(256*129),true);
        for i in 0..len(&img.pixels) { img.pixels[i] = U32(0xffff8080); }
        let mut t: AkTexture = ak_texture_import(move img,&linear,false,false,AkTextureImport(5,1,true,true,true));
        if len(&t.levels) != 1 || t.levels[0].width != 64 || t.levels[0].height != 32 || len(&t.pixels) != 2048 || !t.raw { return 13; }
        let desired: Array<U32,8> = array<Array<U32,8>>(0,0,131,137,139,141,143,145);
        let b: Array<U32,16> = ak_bc3_texels(&t,t.levels[0],60,28,&linear);
        for i in 0..8 {
            t.options.codec = cast<U8>(i);
            let format: U32 = ak_bc_format(&t,false,true);
            if format != desired[i] || ak_bc_format(&t,true,false) != 0 { return 14; }
            if i < 2 { continue; }
            let w: Array<U32,4> = ak_bc_encode(&b,format,true,&linear);
            if i == 6 && (w[0] & 31) != 3 { return 15; }
            if i == 7 && (w[0] & 127) != 64 { return 16; }
            if i == 5 && ((w[0] & 255) != 128 || (w[2] & 255) != 128) { return 17; }
        }
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.scanned = true; app.bindings = ak_input_defaults();
        app.doc.root = ak_text_copy(utf8_bytes("seven-"));
        ak_text_unsigned(&mut app.doc.root,os_monotonic_ns());
        if os_make_directories(slice(&app.doc.root,0,len(&app.doc.root))) != 0 || !ak_edit_new(&mut app.doc,false) { return 18; }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
        let test: Slice<U8> = utf8_bytes("sample.png");
        if !ak_import_open(&mut app,test) { return 19; }
        app.importer.settings = AkTextureImport(7,3,false,true,false);
        if !ak_import_apply(&mut app) { return 20; }
        let options: AkTextureImport = ak_texture_options(&mut source,test);
        if options.codec != 7 || options.limit != 3 || !options.point || options.single { return 21; }
        let zero_: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_create(&mut app.doc,1,zero_,utf8_bytes("")) { return 22; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_module_add(&mut app,198);
        if (app.doc.live.scene.world.entities[slot].components & 64) == 0 || !ak_module_change(&mut app,5,false) ||
            !ak_module_change(&mut app,5,false) || !ak_module_change(&mut app,5,true) { return 23; }
        if !ak_module_change(&mut app,7,true) || !ak_module_available(&app,199) { return 24; }
        ak_module_add(&mut app,199);
        if (app.doc.live.scene.world.entities[slot].modules & 262144) != 0 { return 25; }
        if !ak_edit_create(&mut app.doc,1,zero_,utf8_bytes("")) { return 26; }
        let ui: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_module_add(&mut app,200);
        if app.doc.live.scene.world.entities[ui].widget.kind == 0 || !ak_module_change(&mut app,13,false) ||
            !ak_module_change(&mut app,13,false) || !ak_module_change(&mut app,13,true) { return 27; }
        if !ak_edit_create(&mut app.doc,2,zero_,utf8_bytes("builtin:cube")) { return 28; }
        let base: Slice<U8> = utf8_bytes("Base.akprefab");
        let variant: Slice<U8> = utf8_bytes("Variant.akprefab");
        let root: AkEntityId = app.doc.live.selected;
        if !ak_edit_property(&mut app.doc,102,utf8_bytes("custom")) || !ak_edit_property(&mut app.doc,106,utf8_bytes("0.3")) ||
            !ak_prefab_save(&mut app.doc,base,false) || !ak_prefab_spawn(&mut app.doc,base,zero_,false) { return 29; }
        let instance: AkEntityId = app.doc.live.selected;
        if !ak_edit_property(&mut app.doc,106,utf8_bytes("0.7")) || !ak_prefab_publish(&mut app.doc,variant,false,true) { return 30; }
        app.doc.live.selected = root;
        if !ak_edit_property(&mut app.doc,106,utf8_bytes("0.4")) || !ak_edit_property(&mut app.doc,107,utf8_bytes("0.8")) ||
            !ak_prefab_action(&mut app.doc,0) { return 31; }
        app.doc.live.selected = instance;
        let index: USize = cast<USize>(instance.index)-1;
        if ak_ecs_row(&app.doc.live.scene.world,instance) == 0 { return 32; }
        if abs(ak_property_real(&app.doc.live.scene.world.entities[index],106)-0.7) > 0.001 ||
            abs(ak_property_real(&app.doc.live.scene.world.entities[index],107)-0.8) > 0.001 { return 33; }
        if !ak_edit_property(&mut app.doc,107,utf8_bytes("0.2")) || !ak_link_revert_field(&mut app.doc,107) ||
            abs(ak_property_real(&app.doc.live.scene.world.entities[index],107)-0.8) > 0.001 { return 34; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut bytes) != 0 { return 35; }
        let saved: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if saved.status != 0 || saved.scene.world.entities[index].prefab_rev == 0 { return 36; }
        let rev: U64 = app.doc.live.revision;
        if !ak_link_refresh(&mut app.doc) || app.doc.live.revision != rev { return 37; }
        if ak_prefab_publish(&mut app.doc,base,true,true) { return 38; }
        if !ak_link_refresh(&mut app.doc) || app.doc.live.revision != rev { return 39; }
        return 0;
    }

    fn probe_next_studio(mode: U32) -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1500,920);
        a.view = ak_view_default(); a.scanned = true; a.bindings = ak_input_defaults();
        a.doc.root = ak_text_copy(utf8_bytes("studio-next-"));
        ak_text_unsigned(&mut a.doc.root,os_monotonic_ns());
        if os_make_directories(slice(&a.doc.root,0,len(&a.doc.root))) != 0 || !ak_edit_new(&mut a.doc,false) { return 1; }
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_create(&mut a.doc,2,origin,utf8_bytes("builtin:cube")) { return 2; }
        let mesh: AkEntityId = a.doc.live.selected;
        let slot: USize = cast<USize>(mesh.index)-1;
        a.project_panel = true;
        desk_click(&mut a,r,r.play[0]);
        if !a.play.active || a.play.paused || a.project_panel || a.play.flow.mode != 0 { return 3; }
        desk_click(&mut a,r,r.play[2]);
        if a.play.active { return 4; }
        desk_key(&mut a,r,0x1ffc2);
        if !a.play.active || a.play.flow.mode != 0 { return 5; }
        desk_key(&mut a,r,0x1ffc4);
        if a.play.active { return 6; }
        desk_click(&mut a,r,ak_snap_box(r));
        if a.field_ != 930 { return 7; }
        a.text = ak_text_copy(utf8_bytes("0.25"));
        if !ak_editor_commit_text(&mut a) || !a.view.snap || ak_grid_delta(a.view,-0.6) != -0.5 { return 8; }
        for i in 0..3 {
            let p: AkViewPoint = ak_view_project(ak_view_camera(a.view),false,900.0,600.0,origin);
            let u: AkHandle = ak_view_handle(a.view,&a.doc.live.scene.world.entities[slot],(i+1)%3,p,600.0);
            let v: AkHandle = ak_view_handle(a.view,&a.doc.live.scene.world.entities[slot],(i+2)%3,p,600.0);
            let x: F32 = p.x+23.0*(u.x+v.x); let y: F32 = p.y+23.0*(u.y+v.y);
            let mut d: AkDrag = ak_drag_begin(a.view,1,x,y);
            if !ak_drag_handle(&mut d,&a.doc,900.0,600.0) || d.plane != i+1 { return 10+cast<I32>(i); }
            ak_drag_move(&mut d,&mut a.view,&mut a.doc,x+u.x*34.0+v.x*48.0,y+u.y*34.0+v.y*48.0,600.0);
            let dist: AkVec3 = a.doc.live.scene.world.entities[slot].transform.value.position;
            if !d.changed || ak_edit_axis(dist,i) != 0.0 || ak_edit_axis(dist,(i+1)%3) == 0.0 || ak_edit_axis(dist,(i+2)%3) == 0.0 { return 13+cast<I32>(i); }
            ak_drag_finish(&mut a.doc,&mut d,false);
        }
        let old: U64 = a.doc.library.generation;
        desk_ctrl(&mut a,r,"c"); desk_ctrl(&mut a,r,"v");
        if len(&a.clipboard.scene.world.order) != 1 { return 16; }
        if old != a.doc.library.generation || len(&a.doc.live.scene.world.order) != 4 ||
            a.doc.library.bindings[slot].mesh == 0 || a.doc.library.bindings[slot].mesh != a.doc.library.bindings[3].mesh { return 17; }
        if !ak_edit_history(&mut a.doc,false) || !ak_edit_history(&mut a.doc,true) || a.doc.library.generation != old { return 18; }
        let clone: AkEntityId = ak_ecs_id_at(&a.doc.live.scene.world,3);
        if !ak_family_parent(&mut a.doc,clone,mesh) { return 19; }
        a.doc.live.selected = mesh;
        desk_click(&mut a,r,ak_studio_cell(r.tools,2));
        if !ak_family_folded(&a,mesh.index) { return 20; }
        desk_click(&mut a,r,ak_studio_cell(r.tools,2));
        if ak_family_folded(&a,mesh.index) { return 21; }
        a.doc.live.selected = clone;
        desk_click(&mut a,r,ak_studio_cell(r.tools,1));
        if a.doc.live.scene.world.entities[3].family.parent.index != 0 || !ak_edit_history(&mut a.doc,false) { return 22; }
        a.doc.live.selected = mesh;
        desk_click(&mut a,r,ak_studio_cell(r.tools,0));
        let path: Buffer<U8> = ak_edit_copy(&a.doc.live.scene.world.entities[slot].prefab);
        let rel: Slice<U8> = slice(&path,0,len(&path));
        if !ak_tree_path(rel) || !ak_editor_index(&mut a,false) { return 23; }
        a.browser.kind = 11;
        let tiles: AkShelfRows = ak_shelf_rows(&a,r.contents);
        if len(&tiles.entries) != 1 || tiles.cols < 3 { return 57; }
        let tile: AkRect = ak_shelf_cell(r.contents,&tiles,0);
        let empty: AkRect = ak_shelf_cell(r.contents,&tiles,2);
        desk_pointer(&mut a,r,2,tile.x+18,tile.y+18,1);
        desk_pointer(&mut a,r,4,empty.x+18,empty.y+18,1);
        desk_pointer(&mut a,r,3,empty.x+18,empty.y+18,1);
        if !ak_editor_index(&mut a,false) { return 58; }
        let copied: AkShelfRows = ak_shelf_rows(&a,r.contents);
        if len(&copied.entries) != 2 { return 59; }
        let original: U64 = a.doc.live.revision;
        let mut which: USize = 0;
        if copied.entries[0] != ak_browser_find(&a.manifest,rel) { which = 1; }
        let item: AkRect = ak_shelf_cell(r.contents,&copied,which);
        desk_click(&mut a,r,item); desk_click(&mut a,r,item);
        if !a.stage.active || len(&a.doc.live.scene.world.order) != 2 { return 24; }
        a.doc.live.selected = ak_ecs_id_at(&a.doc.live.scene.world,1);
        ak_module_add(&mut a,188); ak_module_add(&mut a,189);
        if a.play.panel { return 25; }
        let rows: AkPanelRows = ak_panel_rows(&a);
        let mut health: Bool = false; let mut weapon: Bool = false;
        for i in 0..len(&rows.fields) {
            if rows.fields[i] == 282 { health = true; }
            if rows.fields[i] == 850 { weapon = true; }
        }
        if !health || !weapon || !ak_editor_begin_text(&mut a,282) || !ak_editor_commit_text(&mut a) { return 26; }
        desk_click(&mut a,r,ak_studio_cell(r.tools,0));
        if ak_edit_dirty(&a.doc) || !ak_stage_exit(&mut a,false) || a.stage.active { return 27; }
        let updated: U64 = a.doc.live.revision;
        if updated == original { return 61; }
        let linked: Buffer<AkEntityId> = ak_family_group(&a.doc.live.scene.world,mesh);
        if len(&linked) != 2 || a.doc.live.scene.world.entities[cast<USize>(linked[1].index)-1].weapon.magazine == 0 { return 62; }
        if !ak_stage_open(&mut a,rel) || a.doc.live.scene.world.entities[1].health.maximum <= 0.0 || a.doc.live.scene.world.entities[1].weapon.magazine == 0 { return 28; }
        if !ak_edit_create(&mut a.doc,1,origin,utf8_bytes("")) || ak_stage_save(&mut a) || !ak_stage_exit(&mut a,true) { return 29; }
        if !ak_edit_history(&mut a.doc,false) || !ak_edit_history(&mut a.doc,true) || a.doc.live.revision != updated { return 30; }
        a.sky_panel = true; a.sky_page = 0; a.sky_geo = true;
        if !ak_weather_geo(&mut a.doc,8,2.0) { return 31; }
        let geo_x: I32 = r.viewport.x+185; let geo_y: I32 = r.viewport.y+81+8*29+12;
        desk_pointer(&mut a,r,2,geo_x,geo_y,1);
        desk_pointer(&mut a,r,4,geo_x+45,geo_y,1);
        desk_pointer(&mut a,r,3,geo_x+45,geo_y,1);
        if a.field_ != 0 || a.doc.live.scene.world.weather.geo.values[8] <= 2.0 { return 32; }
        a.sky_panel = false;
        let mut c: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>(); target.mode = mode;
        if !ak_frame_resize(&mut c.frame,1500,920) { return 33; }
        a.doc.live.selected = ak_ecs_id_at(&a.doc.live.scene.world,0);
        a.inspector = 0; a.scanned = true;
        if !ak_studio_draw(&mut c,&mut target,&mut a,r) || len(&a.preview.pixels) != 192*108 ||
            (mode == 2 && !target.active) { return 34; }
        let mut lib: AkMeshLibrary = zero<AkMeshLibrary>();
        let mut image: AkImage = AkImage(2,2,buffer<U32>(0),true);
        for i in 0..4 { push(&mut image.pixels,U32(0xff0000ff)); }
        let linear: Array<F32,256> = ak_texture_linear();
        push(&mut lib.textures,zero<AkTexture>());
        push(&mut lib.textures,ak_texture_build(move image,&linear));
        let mut mat: AkMeshMaterial = zero<AkMeshMaterial>(); mat.texture = ak_texture_map(); mat.texture.index = 1;
        if !ak_material_thumbnail(&mut c,12,12,24,&lib,mat,0) || ak_material_thumbnail(&mut c,12,12,24,&lib,mat,2) { return 35; }
        for i in 0..10 {
            let rgb: AkVec3 = AkVec3(0.078,0.27,0.89);
            let q: AkVec3 = ak_cc_convert(ak_cc_convert(rgb,i,false),i,true);
            if ak_geo_length(ak_geo_subtract(q,rgb)) > 0.001 { return 40+cast<I32>(i); }
        }
        desk_click(&mut a,r,AkRect(r.viewport.x+348,r.viewport.y+7,74,26));
        if !a.grade.open { return 48; }
        let box_: AkRect = ak_cc_box(r);
        for i in 0..3 {
            let b: AkRect = ak_cc_control(box_,i);
            desk_pointer(&mut a,r,2,b.x+64,b.y+64,1);
            desk_pointer(&mut a,r,4,b.x+85,b.y+51,1); desk_pointer(&mut a,r,3,b.x+85,b.y+51,1);
        }
        let slider: AkRect = ak_cc_control(box_,7);
        desk_pointer(&mut a,r,2,slider.x+127,slider.y+12,1); desk_pointer(&mut a,r,3,slider.x+127,slider.y+12,1);
        if !ak_studio_draw(&mut c,&mut target,&mut a,r) || !ak_cc_changed(&a.grade) ||
            (mode == 3 && a.grade.samples != 256*144) || (mode == 2 && (!a.grade.gpu || a.grade.samples != target.frame.width*target.frame.height)) ||
            len(&a.grade.plots) != 4*180*124 || a.grade.values[10] != 0.5 { return 49; }
        if mode == 2 {
            desk_click(&mut a,r,AkRect(box_.x+518,box_.y+290,230,26));
            if !ak_studio_draw(&mut c,&mut target,&mut a,r) || !a.grade.gpu || !a.grade.hdr || a.grade.samples == 0 { return 65; }
        }
        if os_arg_count() == 2 {
            let file: Buffer<U8> = os_arg(1);
            if ak_raster_save(&c.frame,slice(&file,0,len(&file))) != 0 { return 50; }
        }
        desk_click(&mut a,r,ak_cc_control(box_,20));
        if !ak_cc_store(&a.grade,&a.doc.live.scene.world,utf8_bytes("probe.akscene")) { return 63; }
        a.grade = zero<AkGradePanel>();
        if !ak_cc_restore(&mut a.grade,&a.doc.live.scene.world,utf8_bytes("probe.akscene")) || a.grade.saved[0] <= 0.1 { return 64; }
        if a.grade.open || a.doc.live.scene.world.post.film[5] != 0.5 || !ak_lut_valid(&a.doc.live.scene.world.lut) { return 51; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut bytes) != 0 { return 52; }
        let reopened: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if reopened.status != 0 || reopened.scene.world.lut.edge != 33 || reopened.scene.world.post.film[5] != 0.5 { return 53; }
        ak_cc_open(&mut a);
        if !a.grade.open || !a.grade.resume || a.grade.values[0] <= 0.1 || a.grade.values[10] != 0.5 { return 60; }
        desk_key(&mut a,r,0x1ff1b);
        if a.grade.open || !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.lut.edge != 0 { return 54; }
        a.doc.live.selected = mesh;
        ak_module_add(&mut a,189); a.inspector = 0;
        let x: I32 = r.properties.x+r.properties.w-5;
        let y: I32 = r.properties.y+5;
        desk_pointer(&mut a,r,2,x,y,1);
        if a.scroll.target == 0 { return 55; }
        desk_pointer(&mut a,r,4,x,y+r.properties.h-10,1); desk_pointer(&mut a,r,3,x,y+r.properties.h-10,1);
        if a.scroll.target != 0 || a.inspector == 0 { return 56; }
        let prev: U64 = a.doc.live.revision;
        if !probe_drag(&mut a,r,2,empty.x+18,empty.y+18) || a.doc.live.revision == prev { return 61; }
        for i in 0..24 {
            if !ak_edit_create(&mut a.doc,1,origin,utf8_bytes("")) { return 62; }
        }
        a.hierarchy = 0;
        let hx: I32 = r.list.x+r.list.w-6;
        desk_pointer(&mut a,r,2,hx,r.list.y+4,1);
        desk_pointer(&mut a,r,4,hx,r.list.y+r.list.h-3,1);
        desk_pointer(&mut a,r,3,hx,r.list.y+r.list.h-3,1);
        if a.hierarchy == 0 || a.scroll.target != 0 { return 63; }
        return 0;
    }


    fn probe_hardware() -> I32 {
        let mut gpu: AkViewGpu = zero<AkViewGpu>();
        let meshes: AkMeshLibrary = zero<AkMeshLibrary>();
        unsafe {
            let opened: AkVkStatus = ak_view_open(&mut gpu,VkExtent2D(256,144),&meshes,false);
            let mut info: Buffer<U8> = buffer<U8>(0);
            for i in 0..256 { if gpu.adapter[i] == 0 { break; } push(&mut info,gpu.adapter[i]); }
            if opened.result != 0 {
                os_console(utf8_bytes(opened.operation),true);
                os_console(utf8_bytes("\n"),true);
                os_console(slice(&info,0,len(&info)),true);
                return 77;
            }
            if gpu.software || len(&info) == 0 { return 77; }
            os_console(utf8_bytes("Vulkan hardware: "),false);
            os_console(slice(&info,0,len(&info)),false);
            os_console(utf8_bytes("\n"),false);
        }
        return 0;
    }

    fn probe_publish_loop() -> I32 {
        if os_arg_count() != 4 { return 1; }
        let project: Buffer<U8> = os_arg(1);
        let replay: Buffer<U8> = os_arg(3);
        let mut a: AkEditor = zero<AkEditor>();
        let r: AkWorkspace = ak_workspace(1500,920);
        a.view = ak_view_default(); a.scanned = true; a.bindings = ak_input_defaults();
        a.play.scripts = os_arg(2);
        if !ak_editor_load_project(&mut a,slice(&project,0,len(&project)),utf8_bytes(""),0) ||
            len(&a.project.levels) != 2 || a.project.start != 0 || ak_project_current(&a.project,&a.doc) != 0 { return 2; }
        let mut original: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&a.doc.live.scene,&mut original) != 0 { return 3; }
        a.project_panel = true;
        desk_click(&mut a,r,r.play[0]);
        if !a.play.active || a.play.paused || a.project_panel || a.play.flow.current != 0 { return 4; }
        desk_key(&mut a,r,0x1ffc2);
        if !a.play.paused || a.play.ticks != 0 { return 5; }
        desk_click(&mut a,r,r.play[1]);
        if !a.play.paused || a.play.ticks != 1 { return 6; }
        desk_click(&mut a,r,r.play[2]);
        if a.play.active || ak_edit_dirty(&a.doc) { return 7; }
        desk_key(&mut a,r,0x1ffc2);
        if !a.play.active || a.play.paused || !ak_editor_replay(&mut a,slice(&replay,0,len(&replay))) { return 8; }
        ak_flow_info(&a.play.flow);
        if a.play.flow.mode != 4 || a.play.flow.current != 1 || a.play.flow.activated != 1 { return 9; }
        desk_click(&mut a,r,r.play[3]);
        if !a.play.active || a.play.flow.current != 1 { return 10; }
        desk_key(&mut a,r,0x1ffc4);
        let mut restored: Buffer<U8> = buffer<U8>(0);
        if a.play.active || ak_edit_dirty(&a.doc) || ak_project_current(&a.project,&a.doc) != 0 ||
            ak_scene_encode(&a.doc.live.scene,&mut restored) != 0 || !ak_edit_equal(&original,slice(&restored,0,len(&restored))) { return 11; }
        let box_: AkRect = ak_studio_box(r);
        let levels: AkRect = ak_studio_levels(box_);
        a.project_panel = true;
        desk_click(&mut a,r,AkRect(levels.x,levels.y+29,levels.w-20,29));
        desk_click(&mut a,r,ak_studio_control(box_,12));
        if a.project_panel || ak_project_current(&a.project,&a.doc) != 1 { return 12; }
        a.project_panel = true;
        desk_key(&mut a,r,0x1ffc2);
        if !a.play.active || a.project_panel || a.play.flow.current != 1 || a.play.flow.startup != 0 { return 13; }
        desk_key(&mut a,r,0x1ffc3);
        if !a.play.paused || a.play.ticks != 1 { return 14; }
        desk_key(&mut a,r,0x1ffc4);
        if a.play.active || ak_edit_dirty(&a.doc) { return 15; }
        a.project_panel = true;
        desk_click(&mut a,r,ak_studio_control(box_,17));
        if a.project_panel || ak_project_current(&a.project,&a.doc) != 1 || a.project.start != 0 { return 16; }
        os_console(utf8_bytes("Toolbar and F5/F6/F7 passed. Stop restored source. Publish from second scene passed.\n"),false);
        return 0;
    }

    fn probe_terrain_camera() -> Bool {
        let mut tile: AkTerrain = zero<AkTerrain>();
        tile.cells = 128; tile.span = 128.0;
        resize(&mut tile.heights,129*129);
        tile.heights[17*129+17] = 8.0;
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let id: USize = len(&lib.meshes);
        push(&mut lib.meshes,ak_mesh_terrain(&tile));
        push(&mut lib.bindings,AkMeshBinding(id,0));
        if !ak_mesh_prepare(&mut lib) || lib.meshes[id].vertices[17*129+17].position.y != 8.0 { return false; }
        let mut camera: AkRasterCamera = zero<AkRasterCamera>();
        camera.near = 0.1; camera.far = 10000.0; camera.reversed_z = true;
        camera.view = ak_geo_quat_identity(); camera.tangent_x = 1.0; camera.tangent_y = 1.0;
        let view: AkMat4 = ak_geo_mat_from_quat(camera.view);
        let frustum: AkFrustum = ak_raster_frustum(camera);
        let mut item: AkRasterObject = zero<AkRasterObject>();
        item.translation.z = 192.0; item.scale = AkVec3(1.0,1.0,1.0); item.rotation = camera.view;
        let mut policy: AkGpuPolicy = zero<AkGpuPolicy>();
        policy.lod_override = true;
        let mesh: &AkMesh = &lib.meshes[id];
        let full: AkMeshSubset = ak_raster_terrain_subset(mesh,item,frustum,view,camera,false,512,policy);
        if full.filtered || len(&mesh.patches) != 4 { return false; }
        let mut compact: AkMesh = zero<AkMesh>();
        let mut scratch: AkRasterTerrain = zero<AkRasterTerrain>();
        let strip: AkFrustum = ak_vis_orthographic(AkVec3(-3.0,-10.0,0.1),AkVec3(3.0,10.0,500.0));
        if !ak_raster_terrain_select(&mut scratch,&mut compact,mesh,item,strip,view,camera,true,512,policy) ||
            len(&compact.indices) != 16*128*6 || len(&compact.vertices) != 17*129 { return false; }
        policy.error_px = 1.5;
        if !ak_raster_terrain_select(&mut scratch,&mut compact,mesh,item,frustum,view,camera,false,512,policy) ||
            len(&compact.indices) != mesh.patches[0].count[0]+3*mesh.patches[1].count[5] ||
            compact.bounds.maximum.y != 8.0 || !ak_mesh_validate(&compact,1) { return false; }
        item.translation.z = 5000.0;
        let far: AkMeshSubset = ak_raster_terrain_subset(mesh,item,frustum,view,camera,false,512,policy);
        if !far.filtered || len(&far.data_.indices) != len(&mesh.levels[4].indices) ||
            len(&far.data_.vertices)*8 >= len(&mesh.vertices) { return false; }
        item.translation.x = 20000.0;
        let outside: AkMeshSubset = ak_raster_terrain_subset(mesh,item,frustum,view,camera,false,512,policy);
        if !outside.filtered || len(&outside.data_.indices) != 0 { return false; }
        // Orthographic picking must remain continuous across all four patch boundaries.
        let mut world: AkWorld = zero<AkWorld>();
        let owner: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        let mut transform: AkEulerTransform = zero<AkEulerTransform>();
        transform.scale = item.scale;
        ak_ecs_set_transform(&mut world.entities[0],transform);
        world.entities[0].components = 17;
        camera.position = ak_world_make(0.0,100.0,0.0,1024.0);
        camera.view = AkQuat(-0.70710678,0.0,0.0,0.70710678);
        camera.tangent_x = 62.0; camera.tangent_y = 62.0;
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        pass_.orthographic = true; pass_.picking = true;
        if !ak_frame_resize(&mut frame,97,97) { return false; }
        ak_raster_scene_layers(&mut frame,&world,camera,&lib,&mut pass_,false);
        for i in 0..len(&pass_.ids) { if pass_.ids[i] != owner.index { return false; } }
        return true;
    }

    fn main() -> I32 {
        if !probe_readback() { return 111; }
        if os_arg_count() != 0 {
            let mode: Buffer<U8> = os_arg(0);
            if ak_edit_equal(&mode,utf8_bytes("--publish-loop")) { return probe_publish_loop(); }
            if ak_edit_equal(&mode,utf8_bytes("--hardware")) { return probe_hardware(); }
            if ak_edit_equal(&mode,utf8_bytes("--asset-cards")) { return probe_asset_cards(); }
            if ak_edit_equal(&mode,utf8_bytes("--editor-seven")) { return probe_editor_seven(); }
            if ak_edit_equal(&mode,utf8_bytes("--studio-next")) { return probe_next_studio(3); }
            if ak_edit_equal(&mode,utf8_bytes("--studio-next-vulkan")) { return probe_next_studio(2); }
            if ak_edit_equal(&mode,utf8_bytes("--gizmos")) { return probe_gizmos(3); }
            if ak_edit_equal(&mode,utf8_bytes("--gizmos-vulkan")) { return probe_gizmos(2); }
            if ak_edit_equal(&mode,utf8_bytes("--studio-modules")) { return probe_studio_modules(); }
            if ak_edit_equal(&mode,utf8_bytes("--regions")) { return probe_world_regions(); }
            if ak_edit_equal(&mode,utf8_bytes("--nav-tiles")) { return probe_nav_tiles(); }
            if ak_edit_equal(&mode,utf8_bytes("--weapons")) { return probe_weapons(); }
            if ak_edit_equal(&mode,utf8_bytes("--health")) { return probe_health(); }
            if ak_edit_equal(&mode,utf8_bytes("--contacts")) { return probe_contacts(); }
            if ak_edit_equal(&mode,utf8_bytes("--pools")) { return probe_pools(); }
            if ak_edit_equal(&mode,utf8_bytes("--queries")) { return probe_queries(); }
            if ak_edit_equal(&mode,utf8_bytes("--graphics")) { return probe_graphics(); }
            if ak_edit_equal(&mode,utf8_bytes("--node-ui")) {
                let result: I32 = probe_node_ui();
                if result != 0 { return result; }
                return probe_player_start();
            }
            if ak_edit_equal(&mode,utf8_bytes("--texgen-library")) { return probe_tex_library(); }
            if ak_edit_equal(&mode,utf8_bytes("--texgen-startup")) { return probe_tex_startup(); }
            if ak_edit_equal(&mode,utf8_bytes("--texgen")) { return probe_texgen(false); }
            if ak_edit_equal(&mode,utf8_bytes("--texgen-vulkan")) { return probe_texgen(true); }
            if ak_edit_equal(&mode,utf8_bytes("--graphs")) { return probe_graphs(); }
            if ak_edit_equal(&mode,utf8_bytes("--live")) { return probe_live(); }
            if ak_edit_equal(&mode,utf8_bytes("--land")) {
                let numbers: I32 = probe_numbers();
                if numbers != 0 { return numbers; }
                os_console(utf8_bytes("Numeric bounds, invalid input, scrubbing and cancel passed\n"),false);
                return probe_land(3);
            }
            if ak_edit_equal(&mode,utf8_bytes("--palette")) {
                let mut app: AkEditor = zero<AkEditor>();
                let rc: I32 = probe_palette(&mut app);
                if rc != 0 { os_console(slice(&app.doc.error,0,len(&app.doc.error)),true); }
                return rc;
            }
            if ak_edit_equal(&mode,utf8_bytes("--land-vulkan")) { return probe_land(2); }
            if ak_edit_equal(&mode,utf8_bytes("--startup")) {
                let ready: I32 = probe_startup(false,false);
                if ready != 0 { return ready; }
                let resized: I32 = probe_startup(true,false);
                if resized != 0 { return resized; }
                let failed: I32 = probe_startup(false,true);
                if failed != 0 { return failed; }
                os_console(utf8_bytes("Async startup, live edit, resize, picking and failed WSI fallback passed\n"),false);
                return 0;
            }
            if ak_edit_equal(&mode,utf8_bytes("--scene-volume")) { return probe_volume_scroll(); }
            if ak_edit_equal(&mode,utf8_bytes("--scene-motion")) {
                let result: I32 = probe_scene_motion(false);
                if result != 0 { return result; }
                return probe_scene_motion(true);
            }
            if ak_edit_equal(&mode,utf8_bytes("--gpu-cache")) { return probe_gpu_cache(); }
            if ak_edit_equal(&mode,utf8_bytes("--pipeline")) {
                let single: I32 = probe_pipeline(1);
                if single != 0 { return single; }
                return probe_pipeline(2);
            }
            if ak_edit_equal(&mode,utf8_bytes("--present")) { return probe_present(); }
            if ak_edit_equal(&mode,utf8_bytes("--pine")) { return probe_pine(); }
            if ak_edit_equal(&mode,utf8_bytes("--foliage")) { return probe_foliage(true); }
            if ak_edit_equal(&mode,utf8_bytes("--foliage-unclustered")) { return probe_foliage(false); }
            if ak_edit_equal(&mode,utf8_bytes("--vulkan")) { return probe_viewport(2); }
            if ak_edit_equal(&mode,utf8_bytes("--auto")) { return probe_viewport(1); }
            return 2;
        }
        if !probe_terrain_camera() { return 237; }
        let numeric: I32 = probe_numbers();
        if numeric != 0 { return numeric; }
        let landscape: I32 = probe_land(3);
        if landscape != 0 { return landscape; }
        let graphics: I32 = probe_graphics();
        if graphics != 0 { return graphics; }
        os_console(utf8_bytes("Graphics panel, profiles, presets, scene overrides, RT and CLI priority passed\n"),false);
        let viewport: I32 = probe_viewport(3);
        if viewport != 0 { return viewport; }
        let desk: I32 = probe_desk();
        if desk != 0 { return desk; }
        os_console(utf8_bytes("DLM workspace, menus, tools, scrubbing, asset dock, selection and history passed\n"),false);
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default();
        let layout: AkWorkspace = ak_workspace(1280,800);
        app.view.aspect = cast<F32>(layout.viewport.w)/cast<F32>(layout.viewport.h);
        let family: I32 = probe_family(&mut app,layout);
        if family != 0 { return family; }
        let assets: I32 = probe_assets(&mut app,layout);
        if assets != 0 { return assets; }
        let folders: I32 = probe_folders(&mut app,layout);
        if folders != 0 { return folders; }
        os_console(utf8_bytes("DLM tree, drag/drop, focus plane, inspector, history and project controls passed\n"),false);
        return 0;
    }
}
