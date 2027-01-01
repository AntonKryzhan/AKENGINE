module ak.treeedit
import ak.editor.interaction
import std.native_os

native {
    // Arguments: original and edited TGE1 files, then an empty scratch Assets directory.
    fn treeedit_file(index: USize) -> OsRead {
        let path: Buffer<U8> = os_arg(index);
        return os_file_read(slice(&path,0,len(&path)),268435456);
    }

    fn treeedit_target(app: &AkEditor, expected: Slice<U8>) -> Bool {
        let target: Buffer<U8> = ak_treegen_target(app);
        return ak_edit_equal(&target,expected);
    }

    fn treeedit_click(app: &mut AkEditor, key: USize, shelf: Bool) -> Bool {
        let mut layout: AkWorkspace = zero<AkWorkspace>();
        let target: AkViewport = zero<AkViewport>();
        if shelf { layout.contents = AkRect(10,10,100,100); }
        else { app.files = true; layout.list = AkRect(10,10,100,100); }
        ak_editor_reset_message(app);
        for i in 0..2 {
            app.drop.kind = 1; app.drop.key = key; app.drop.guid = app.manifest.records[key-7].guid;
            app.drop.revision = app.doc.live.revision;
            app.drop.origin_x = 20; app.drop.origin_y = 20;
            ak_studio_drop(app,layout,&target,20,20,true);
            if i == 0 && len(&app.doc.error) != 0 { return false; }
        }
        return ak_text_contains(slice(&app.doc.error,0,len(&app.doc.error)),utf8_bytes("Invalid TreeGen asset"));
    }

    fn main() -> I32 {
        if os_arg_count() != 3 { return 1; }
        let a: OsRead = treeedit_file(0);
        let b: OsRead = treeedit_file(1);
        let dir: Buffer<U8> = os_arg(2);
        let root: Slice<U8> = slice(&dir,0,len(&dir));
        if a.status != 0 || b.status != 0 || len(root) == 0 { return 2; }
        let input: Slice<U8> = slice(&a.bytes,0,len(&a.bytes));
        let output: Slice<U8> = slice(&b.bytes,0,len(&b.bytes));
        let original: AkGlModel = ak_treegen_load(input);
        let edited: AkGlModel = ak_treegen_load(output);
        if original.status != 0 || edited.status != 0 || original.mesh.canopy.key == edited.mesh.canopy.key { return 3; }
        let path: Slice<U8> = utf8_bytes("Tree 01.treegen");
        let name: Buffer<U8> = ak_asset_join(root,path);
        let file: Slice<U8> = slice(&name,0,len(&name));
        let bad: Buffer<U8> = ak_asset_join(root,utf8_bytes("Broken.treegen"));
        if ak_import_create(file,input) != 0 || ak_import_create(slice(&bad,0,len(&bad)),utf8_bytes("TGE1")) != 0 { return 4; }
        let mut app: AkEditor = zero<AkEditor>();
        app.doc.root = ak_text_copy(root);
        if !ak_edit_new(&mut app.doc,false) || !ak_editor_index(&mut app,false) { return 5; }
        let key: USize = ak_browser_find(&app.manifest,path);
        let broken: USize = ak_browser_find(&app.manifest,utf8_bytes("Broken.treegen"));
        if key >= len(&app.manifest.records)+7 || broken >= len(&app.manifest.records)+7 { return 6; }
        let guid: AkAssetGuid = app.manifest.records[key-7].guid;
        let camera: AkEntityId = app.doc.live.selected;
        let count: USize = len(&app.doc.live.scene.world.order);
        if !treeedit_click(&mut app,broken,true) || !treeedit_click(&mut app,broken,false) ||
            len(&app.doc.live.scene.world.order) != count { return 7; }
        ak_editor_reset_message(&mut app);
        let point: AkWorldPosition = ak_world_make(4.0,0.0,1.0,1024.0);
        if !ak_studio_use(&mut app,key,point,0) { return 8; }
        let first: AkEntityId = app.doc.live.selected;
        if !ak_studio_use(&mut app,key,ak_world_make(7.0,0.0,2.0,1024.0),0) { return 9; }
        let second: AkEntityId = app.doc.live.selected;
        if !ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,broken) ||
            !treeedit_target(&app,utf8_bytes("Broken.treegen")) { return 10; }
        ak_editor_select(&mut app,first);
        if !ak_studio_tree_button(&app) || !treeedit_target(&app,path) { return 11; }
        if !ak_editor_index(&mut app,false) || !treeedit_target(&app,path) { return 12; }
        ak_editor_select(&mut app,camera);
        if ak_studio_tree_button(&app) || !treeedit_target(&app,utf8_bytes("")) { return 13; }
        if !ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,key) || !treeedit_target(&app,path) { return 14; }
        ak_editor_select(&mut app,second);
        let header: Buffer<U8> = ak_treegen_header(input,path);
        let json: JsonDocument = json_parse(slice(&header,0,len(&header)),JsonLimits(len(&header),262144,96));
        if json.error.code != 0 || !ak_text_equal(json_text(&json,ak_gl_get(&json,json.root,"akEditName")),path) ||
            json_node(&json,ak_gl_get(&json,json.root,"recipe")).kind != 6 { return 15; }
        app.studio_source = original.mesh.canopy.key;
        app.studio_path = ak_text_copy(path);
        let revision: U64 = app.doc.live.revision;
        let generation: U64 = app.doc.library.generation;
        let mut before: Buffer<U8> = buffer<U8>(0);
        let mut after: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut before) != 0 { return 16; }
        if ak_studio_write(&mut app,output,root,utf8_bytes("../invalid.treegen"),&edited) { return 17; }
        ak_editor_reset_message(&mut app);
        if !ak_studio_write(&mut app,output,root,file,&edited) { return 18; }
        if app.doc.live.revision != revision || app.doc.library.generation == generation ||
            app.doc.live.selected.index != second.index || len(&app.doc.live.scene.world.order) != count+2 ||
            ak_scene_encode(&app.doc.live.scene,&mut after) != 0 || !ak_edit_equal(&after,slice(&before,0,len(&before))) { return 19; }
        let mesh: USize = app.doc.library.bindings[cast<USize>(first.index)-1].mesh;
        if mesh == 0 || mesh != app.doc.library.bindings[cast<USize>(second.index)-1].mesh ||
            app.doc.library.meshes[mesh].canopy.key != edited.mesh.canopy.key { return 20; }
        let index: USize = ak_browser_find(&app.manifest,path);
        if index >= len(&app.manifest.records)+7 || !ak_asset_same_guid(guid,app.manifest.records[index-7].guid) { return 21; }
        // Simulate a second editor still holding the original fingerprint.
        if ak_studio_write(&mut app,input,root,file,&original) { return 22; }
        let check: OsRead = os_file_read(file,268435456);
        if check.status != 0 || !ak_edit_equal(&check.bytes,output) { return 23; }
        let reopened: AkGlModel = ak_treegen_load(slice(&check.bytes,0,len(&check.bytes)));
        if reopened.status != 0 || reopened.mesh.canopy.key != edited.mesh.canopy.key { return 24; }
        os_console(utf8_bytes("TreeGen selection, double-click routing, reimport, shared instances, GUID and stale-save checks passed\n"),false);
        return 0;
    }
}
