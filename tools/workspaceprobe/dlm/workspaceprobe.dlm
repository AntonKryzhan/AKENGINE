module ak.workspaceprobe
import ak.editor.studio

native {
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

    fn main() -> I32 {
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
