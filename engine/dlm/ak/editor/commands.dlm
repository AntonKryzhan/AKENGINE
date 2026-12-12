module ak.editor.commands
import ak.editor.view
import ak.input
import ak.assets
import std.native_xml

native {
    record AkEditor repr(C) {
        doc: AkDocument; view: AkView; drag: AkDrag;
        input: AkInputState; bindings: Buffer<AkInputBinding>;
        field_: USize; text: Buffer<U8>; replace: Bool; filter: Buffer<U8>;
        notice: Buffer<U8>; pending: U32; quit: Bool;
        hierarchy: USize; inspector: USize; reveal: Bool;
        files: Bool; scanned: Bool; manifest: AkAssetManifest;
    }

    fn ak_command_name(id: U32) -> Utf8 {
        let names: Array<Utf8,29> = array<Array<Utf8,29>>("editor.close","scene.new_entity","scene.new_mesh",
            "scene.new_camera","scene.new_light","scene.delete_selection","scene.save","scene.load","assets.rescan",
            "edit.undo","edit.redo","edit.duplicate_selection","viewport.focus_selection","viewport.reset",
            "viewport.toggle_grid_snap","selection.previous","selection.next","selection.rename","tools.translate",
            "tools.rotate","tools.scale","tools.space_world","tools.space_local","view.scene_2d","view.scene_3d",
            "view.frame_all","view.axis_top","view.axis_front","view.axis_right");
        return names[cast<USize>(id)];
    }

    fn ak_command_enabled(doc: &AkDocument, id: U32) -> Bool {
        if id == 5 || id == 11 || id == 12 || id == 17 {
            return ak_ecs_row(&doc.live.scene.world,doc.live.selected) != 0;
        }
        if id == 9 { return doc.cursor > 0; }
        if id == 10 { return doc.cursor < doc.count; }
        if id == 15 || id == 16 || id == 25 { return len(&doc.live.scene.world.order) != 0; }
        return id <= 28;
    }

    fn ak_editor_reset_message(app: &mut AkEditor) -> Unit {
        app.pending = 0;
        resize(&mut app.doc.error,0);
        resize(&mut app.notice,0);
    }

    fn ak_editor_select(app: &mut AkEditor, id: AkEntityId) -> Unit {
        app.doc.live.selected = id;
        app.inspector = 0;
        app.reveal = true;
        ak_editor_reset_message(app);
    }

    fn ak_editor_scan(app: &mut AkEditor) -> Bool {
        let files: AkAssetManifest = ak_asset_manifest(slice(&app.doc.root,0,len(&app.doc.root)));
        if files.status != 0 {
            return ak_edit_fail(&mut app.doc,"Asset scan failed",slice(&files.error,0,len(&files.error)),files.status);
        }
        if !ak_edit_assets(&app.doc.live.scene.world,&app.doc.root,&mut app.doc.library,&mut app.doc.error) { return false; }
        app.manifest = move files;
        app.scanned = true;
        app.hierarchy = 0;
        ak_text_unsigned(&mut app.notice,cast<U64>(len(&app.manifest.records)));
        ak_text_append(&mut app.notice,utf8_bytes(" assets scanned"));
        if app.manifest.truncated { ak_text_append(&mut app.notice,utf8_bytes(" (limit reached)")); }
        return true;
    }

    fn ak_editor_begin_text(app: &mut AkEditor, field_: USize) -> Bool {
        if field_ == 34 { app.text = ak_edit_copy(&app.filter); }
        else if field_ == 35 { app.text = ak_edit_copy(&app.doc.path); }
        else {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if !ak_property_present(e,field_) { return false; }
            app.text = ak_property_text(e,field_,false);
        }
        app.field_ = field_;
        app.replace = true;
        ak_editor_reset_message(app);
        return true;
    }

    fn ak_editor_commit_text(app: &mut AkEditor) -> Bool {
        if app.field_ == 0 { return true; }
        ak_editor_reset_message(app);
        if app.field_ == 34 {
            app.filter = move app.text;
            app.hierarchy = 0;
        } else if app.field_ == 35 {
            if !ak_edit_string(slice(&app.text,0,len(&app.text))) ||
                !ak_edit_save(&mut app.doc,slice(&app.text,0,len(&app.text))) { return false; }
            app.notice = ak_text_copy(utf8_bytes("Scene saved"));
        } else if !ak_edit_property(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) {
            if len(&app.doc.error) == 0 { app.doc.error = ak_text_copy(utf8_bytes("Invalid property value")); }
            return false;
        }
        app.field_ = 0;
        return true;
    }

    fn ak_editor_execute(app: &mut AkEditor, id: U32, argument: Slice<U8>) -> Bool {
        if !ak_command_enabled(&app.doc,id) { return false; }
        if id == 0 { app.quit = true; return true; }
        if id <= 4 {
            if id == 2 && len(argument) == 0 { return ak_edit_create(&mut app.doc,id,app.view.focus,utf8_bytes("builtin:cube")); }
            return ak_edit_create(&mut app.doc,id,app.view.focus,argument);
        }
        if id == 5 { return ak_edit_delete(&mut app.doc); }
        if id == 6 {
            let path: Buffer<U8> = ak_edit_copy(&app.doc.path);
            if !ak_edit_save(&mut app.doc,slice(&path,0,len(&path))) { return false; }
            app.notice = ak_text_copy(utf8_bytes("Scene saved"));
            return true;
        }
        if id == 7 {
            if !ak_edit_reload(&mut app.doc) { return false; }
            ak_view_frame(&mut app.view,&app.doc,false);
            app.notice = ak_text_copy(utf8_bytes("Scene reloaded"));
            return true;
        }
        if id == 8 { return ak_editor_scan(app); }
        if id == 9 || id == 10 { return ak_edit_history(&mut app.doc,id == 10); }
        if id == 11 { return ak_edit_duplicate(&mut app.doc); }
        if id == 12 || id == 25 { return ak_view_frame(&mut app.view,&app.doc,id == 12); }
        if id == 13 {
            let aspect: F32 = app.view.aspect;
            app.view = ak_view_default();
            app.view.aspect = aspect;
        } else if id == 14 { app.view.snap = !app.view.snap; }
        else if id == 15 || id == 16 {
            let count: USize = len(&app.doc.live.scene.world.order);
            let row: USize = cast<USize>(ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected));
            let mut next: USize = row%count;
            if id == 15 {
                next = count-1;
                if row > 1 { next = row-2; }
            }
            let target: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,next);
            ak_editor_select(app,target);
        } else if id == 17 {
            if len(argument) != 0 { return ak_edit_property(&mut app.doc,1,argument); }
            app.inspector = 0;
            return ak_editor_begin_text(app,1);
        } else if id <= 20 { app.view.tool = id; }
        else if id <= 22 { app.view.local = id == 22; }
        else if id <= 24 { app.view.ortho = id == 23; }
        else {
            app.view.ortho = false;
            app.view.pitch = 0.0;
            app.view.yaw = 0.0;
            if id == 26 { app.view.pitch = 90.0; }
            if id == 28 { app.view.yaw = -90.0; }
        }
        return true;
    }

    fn ak_editor_command(app: &mut AkEditor, id: U32, argument: Slice<U8>, interactive: Bool) -> Bool {
        if app.drag.button != 0 || !ak_editor_commit_text(app) { return false; }
        let confirmed: Bool = app.pending == id+1;
        ak_editor_reset_message(app);
        if interactive && !confirmed && ((ak_edit_dirty(&app.doc) && (id == 0 || id == 7)) ||
            (id == 5 && ak_command_enabled(&app.doc,5))) {
            app.pending = id+1;
            app.notice = ak_text_copy(utf8_bytes("Repeat to delete selection  /  Esc to cancel"));
            if id == 0 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Close again to discard  /  Ctrl+S to save")); }
            if id == 7 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Reload again to discard  /  Esc to cancel")); }
            return false;
        }
        if !ak_editor_execute(app,id,argument) {
            if len(&app.doc.error) != 0 { return false; }
            return ak_edit_fail(&mut app.doc,"Unavailable command",utf8_bytes(ak_command_name(id)),0);
        }
        if (id >= 1 && id <= 5) || id == 7 || (id >= 9 && id <= 11) {
            app.inspector = 0;
            app.reveal = true;
        }
        return true;
    }

    fn ak_editor_line(app: &mut AkEditor, line: &Buffer<U8>) -> Bool {
        let input: Slice<U8> = slice(line,0,len(line));
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let command: AkSceneSpan = ak_scene_word(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        let arg: Slice<U8> = slice(line,cursor.next,len(line)-cursor.next);
        ak_editor_reset_message(app);
        if ak_scene_equals(input,command,utf8_bytes("select")) || ak_scene_equals(input,command,utf8_bytes("select.id")) {
            let by_id: Bool = command.count == 9;
            let number: AkTextNumber = ak_text_number(arg,10);
            let mut id: AkEntityId = zero<AkEntityId>();
            for i in 0..len(&app.doc.live.scene.world.order) {
                let item: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,i);
                if by_id {
                    if !number.valid || cast<U64>(item.index) != number.value { continue; }
                } else if !ak_edit_equal(&app.doc.live.scene.world.entities[cast<USize>(item.index)-1].name,arg) { continue; }
                if id.index != 0 { return ak_edit_fail(&mut app.doc,"Ambiguous selection",arg,0); }
                id = item;
            }
            if id.index == 0 { return ak_edit_fail(&mut app.doc,"Entity not found",arg,0); }
            ak_editor_select(app,id);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("set")) {
            let field_: AkSceneSpan = ak_scene_word(input,&mut cursor);
            ak_scene_skip_space(input,&mut cursor);
            for f in 1..34 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_property_key(f))) {
                    return ak_edit_property(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            return false;
        }
        for i in 0..29 {
            let id: U32 = cast<U32>(i);
            if !ak_scene_equals(input,command,utf8_bytes(ak_command_name(id))) { continue; }
            if id == 17 && len(arg) == 0 { return false; }
            if id != 17 && id != 2 && len(arg) != 0 { return false; }
            return ak_editor_command(app,id,arg,false);
        }
        return false;
    }

    fn ak_editor_cancel_drag(app: &mut AkEditor) -> Unit {
        if app.drag.button == 0 { return; }
        app.view = app.drag.view;
        ak_drag_finish(&mut app.doc,&mut app.drag,false);
    }

    fn ak_editor_key(app: &mut AkEditor, event: &Array<U64,4>) -> Bool {
        ak_input_event(&mut app.input,event);
        let mut context: U32 = 1;
        if app.field_ != 0 { context = 2; }
        let actions: AkInputActions = ak_input_evaluate(&app.input,&app.bindings,context);
        ak_input_finish(&mut app.input);
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) {
            ak_editor_cancel_drag(app);
            ak_editor_reset_message(app);
            return true;
        }
        if app.input.unfocused { return false; }
        if ak_input_triggered(actions.pressed,0) {
            if app.drag.button != 0 { ak_editor_cancel_drag(app); }
            else if app.field_ != 0 || (app.pending != 0 && app.pending != 1) {
                app.field_ = 0;
                ak_editor_reset_message(app);
            } else { ak_editor_command(app,0,utf8_bytes(""),true); }
            return true;
        }
        if app.drag.button != 0 { return false; }
        if app.field_ != 0 {
            if event[0] == 5 && !actions.ctrl && event[1] >= 32 && event[1] != 127 && event[1] <= 0x10ffff &&
                (event[1] < 0xd800 || event[1] > 0xdfff) {
                if app.replace { resize(&mut app.text,0); }
                app.replace = false;
                xml_append_scalar(&mut app.text,cast<U32>(event[1]));
                resize(&mut app.doc.error,0);
                return true;
            }
            if event[0] != 10 { return false; }
            if actions.ctrl && event[1] == ak_input_ascii("a") { app.replace = true; }
            else if event[1] == 0x1ff08 {
                let mut end: USize = len(&app.text);
                if app.replace { end = 0; }
                while end > 0 {
                    end = end-1;
                    if (app.text[end] & 192) != 128 { break; }
                }
                resize(&mut app.text,end);
                app.replace = false;
            } else if event[1] == 0x1ff57 || event[1] == 0x1ff53 { app.replace = false; }
            else if ak_input_triggered(actions.pressed,1) { ak_editor_commit_text(app); }
            else { return false; }
            return true;
        }
        if event[0] != 10 { return false; }
        if actions.ctrl && event[1] == ak_input_ascii("f") { return ak_editor_begin_text(app,34); }
        for i in 3..17 {
            let action: U32 = cast<U32>(i);
            if !ak_input_triggered(actions.pressed,action) { continue; }
            let mut id: U32 = action+1;
            if action == 3 { id = 1; }
            ak_editor_command(app,id,utf8_bytes(""),true);
            return true;
        }
        return false;
    }
}
