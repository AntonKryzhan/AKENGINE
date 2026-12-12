module ak.editor.commands
import ak.editor.scripts
import ak.editor.weather
import ak.editor.recovery
import ak.input
import ak.assets
import ak.editor.text_input

native {
    record AkPalette repr(C) { ids: Array<U32,41>; count: USize; selected: USize; }

    record AkEditor repr(C) {
        doc: AkDocument; play: AkPlaySession; colliders: Bool; recovery: AkRecovery; view: AkView; drag: AkDrag;
        input: AkInputState; bindings: Buffer<AkInputBinding>;
        field_: USize; text: Buffer<U8>; caret: AkCaret; palette: AkPalette; filter: Buffer<U8>;
        notice: Buffer<U8>; pending: U32; quit: Bool;
        hierarchy: USize; inspector: USize; reveal: Bool;
        files: Bool; scanned: Bool; manifest: AkAssetManifest;
        skeleton: Bool;
        sky_panel: Bool; sky_page: USize;
        land: AkLandTools;
        graph: AkGraphUI;
        material_panel: Bool; material_map: USize; material_field: USize; material_draft: AkSurfaceEdit;
    }

    fn ak_command_name(id: U32) -> Utf8 {
        let names: Array<Utf8,41> = array<Array<Utf8,41>>("editor.close","scene.new_entity","scene.new_mesh",
            "scene.new_camera","scene.new_light","scene.delete_selection","scene.save","scene.load","assets.rescan",
            "edit.undo","edit.redo","edit.duplicate_selection","viewport.focus_selection","viewport.reset",
            "viewport.toggle_grid_snap","selection.previous","selection.next","selection.rename","tools.translate",
            "tools.rotate","tools.scale","tools.space_world","tools.space_local","view.scene_2d","view.scene_3d",
            "view.frame_all","view.axis_top","view.axis_front","view.axis_right",
            "scene.save_as","scene.checkpoint","scene.recover","view.colliders","scene.new_sprite","scene.new_camera2d",
            "scene.export_game","scene.new_2d","scene.new_3d","scene.open","scene.new_particles2d","scene.new_particles3d");
        return names[cast<USize>(id)];
    }

    fn ak_command_enabled(doc: &AkDocument, id: U32) -> Bool {
        if id == 5 || id == 11 || id == 12 || id == 17 {
            return ak_ecs_row(&doc.live.scene.world,doc.live.selected) != 0;
        }
        if id == 9 { return doc.cursor > 0; }
        if id == 10 { return doc.cursor < doc.count; }
        if id == 15 || id == 16 || id == 25 { return len(&doc.live.scene.world.order) != 0; }
        return id <= 40;
    }

    fn ak_editor_reset_message(app: &mut AkEditor) -> Unit {
        app.pending = 0;
        resize(&mut app.doc.error,0);
        resize(&mut app.notice,0);
    }

    fn ak_editor_select(app: &mut AkEditor, id: AkEntityId) -> Unit {
        app.doc.live.selected = id;
        app.play.focus = 0;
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

    fn ak_editor_watch(app: &mut AkEditor, interval: U64) -> Unit {
        ak_recovery_open(&mut app.recovery,&app.doc,interval);
        if !app.recovery.valid {
            app.doc.error = ak_text_copy(utf8_bytes("Recovery index is unreadable. Autosave suspended"));
        } else if app.recovery.index.pending != 0 {
            let at: USize = cast<USize>((app.recovery.index.sequence-1)%8);
            app.notice = ak_text_copy(utf8_bytes("Recovery available. Ctrl+R to restore the previous session"));
            if app.recovery.index.slots[at].base != app.doc.source_hash {
                app.notice = ak_text_copy(utf8_bytes("Scene changed on disk. Ctrl+R to inspect the older recovery copy"));
            }
        }
    }

    fn ak_editor_save(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop or apply Play before saving",path,0); }
        let same: Bool = ak_edit_equal(&app.doc.path,path);
        if !ak_edit_save(&mut app.doc,path) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Scene saved"));
        if !same {
            let interval: U64 = app.recovery.interval;
            ak_editor_watch(app,interval);
        } else if !ak_recovery_ack(&mut app.recovery,&app.doc) {
            app.doc.error = ak_text_copy(utf8_bytes("Saved scene, could not update recovery index"));
        }
        return true;
    }

    fn ak_editor_autosave(app: &mut AkEditor, now: U64) -> Bool {
        if app.play.active || app.recovery.interval == 0 || !app.recovery.valid || now < app.recovery.due ||
            app.drag.button != 0 || app.field_ != 0 || app.pending != 0 { return false; }
        app.recovery.due = saturating_add(now,app.recovery.interval);
        if !ak_edit_dirty(&app.doc) || app.doc.live.revision == app.recovery.revision { return false; }
        if ak_recovery_write(&mut app.recovery,&mut app.doc) {
            app.notice = ak_text_copy(utf8_bytes("Recovery snapshot saved"));
        }
        return true;
    }

    fn ak_editor_begin_text(app: &mut AkEditor, field_: USize) -> Bool {
        if app.play.active { return false; }
        if (field_ >= 37 && field_ <= 48) || (field_ >= 132 && field_ <= 146) {
            if !ak_command_enabled(&app.doc,17) { return false; }
            app.text = ak_body_text(&app.doc,field_,false);
        } else if field_ == 36 { resize(&mut app.text,0); }
        else if field_ == 34 { app.text = ak_edit_copy(&app.filter); }
        else if field_ == 35 || field_ == 68 { app.text = ak_edit_copy(&app.doc.path); }
        else if field_ == 67 { app.text = ak_text_copy(utf8_bytes("game.akpak")); }
        else {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if !ak_property_present(e,field_) { return false; }
            app.text = ak_property_text(e,field_,false);
        }
        app.field_ = field_;
        app.caret = AkCaret(len(&app.text),0);
        ak_editor_reset_message(app);
        return true;
    }

    fn ak_editor_commit_text(app: &mut AkEditor) -> Bool {
        if app.field_ == 0 { return true; }
        if app.field_ == 36 { app.field_ = 0; return true; }
        ak_editor_reset_message(app);
        if app.field_ == 34 {
            app.filter = move app.text;
            app.hierarchy = 0;
        } else if app.field_ == 67 || app.field_ == 68 {
            let path: Buffer<U8> = ak_edit_copy(&app.text);
            let name: Slice<U8> = slice(&path,0,len(&path));
            if app.field_ == 67 {
                if !ak_editor_build_game(app,name) { return false; }
            } else if !ak_editor_switch_scene(app,38,name) { return false; }
        } else if app.field_ == 35 {
            let path: Buffer<U8> = ak_edit_copy(&app.text);
            if !ak_edit_string(slice(&path,0,len(&path))) {
                return ak_edit_fail(&mut app.doc,"Invalid scene path",utf8_bytes(""),0);
            }
            if !ak_editor_save(app,slice(&path,0,len(&path))) { return false; }
        } else if app.field_ >= 231 && app.field_ < 264 {
            if !ak_component_change(&mut app.doc,&mut app.play,app.field_,slice(&app.text,0,len(&app.text))) { return false; }
        } else if app.field_ == 230 {
            if !ak_lut_edit(&mut app.doc,slice(&app.text,0,len(&app.text)),false) { return false; }
        } else if app.field_ >= 168 && app.field_ < 230 {
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_post_edit(&mut app.doc,app.field_-168,number) { return false; }
        } else if app.field_ >= 157 && app.field_ <= 167 {
            let key: USize = app.field_-157;
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_weather_edit(&mut app.doc,key,number) { return false; }
        } else if app.field_ >= 154 && app.field_ <= 156 {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            let id: USize = app.graph.selected;
            if id == 0 || id >= len(&app.doc.live.scene.world.entities[slot].shader) { return false; }
            let mut v: AkVec3 = app.doc.live.scene.world.entities[slot].shader[id].value;
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !is_finite(number) { return false; }
            ak_edit_set_axis(&mut v,app.field_-154,number);
            if !ak_graph_change(&mut app.doc,3,id,0,0,v,0,0) { return false; }
        } else if (app.field_ >= 37 && app.field_ <= 48) || (app.field_ >= 132 && app.field_ <= 146) {
            if !ak_body_edit(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) { return false; }
        } else if !ak_edit_property(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) {
            if len(&app.doc.error) == 0 { app.doc.error = ak_text_copy(utf8_bytes("Invalid property value")); }
            return false;
        }
        app.field_ = 0;
        return true;
    }

    fn ak_editor_frame_scene(app: &mut AkEditor) -> Unit {
        let camera: AkRasterCamera = ak_raster_camera(&app.doc.live.scene.world,1,1,true);
        app.view.ortho = camera.canvas;
        if camera.canvas {
            app.view.focus = camera.position;
            app.view.distance = camera.tangent_y/0.466307658;
        } else { ak_view_frame(&mut app.view,&app.doc,false); }
    }

    fn ak_editor_build_game(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop or apply Play before export",path,0); }
        if !ak_edit_string(path) || !ak_asset_has_extension(path,utf8_bytes(".akpak")) {
            return ak_edit_fail(&mut app.doc,"Expected an .akpak output path",path,0);
        }
        if !ak_component_export(&mut app.doc,slice(&app.play.scripts,0,len(&app.play.scripts)),path) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Game built   /   "));
        ak_text_append(&mut app.notice,path);
        return true;
    }

    fn ak_editor_switch_scene(app: &mut AkEditor, id: U32, path: Slice<U8>) -> Bool {
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_edit_copy(&app.doc.root);
        if id == 38 {
            if !ak_edit_string(path) { return ak_edit_fail(&mut app.doc,"Invalid scene path",path,0); }
            doc.path = ak_text_copy(path);
            if !ak_edit_reload(&mut doc) { app.doc.error = move doc.error; return false; }
        } else {
            doc.path = ak_text_copy(utf8_bytes("Untitled.akscene"));
            if !ak_edit_new(&mut doc,id == 36) { app.doc.error = move doc.error; return false; }
        }
        let interval: U64 = app.recovery.interval;
        let aspect: F32 = app.view.aspect;
        app.doc = move doc;
        app.view = ak_view_default();
        app.view.aspect = aspect;
        app.files = false;
        app.hierarchy = 0;
        app.inspector = 0;
        app.reveal = true;
        resize(&mut app.filter,0);
        if id != 37 { ak_editor_frame_scene(app); }
        ak_editor_watch(app,interval);
        return true;
    }

    fn ak_editor_execute(app: &mut AkEditor, id: U32, argument: Slice<U8>) -> Bool {
        if !ak_command_enabled(&app.doc,id) { return false; }
        if id == 0 {
            if ak_edit_dirty(&app.doc) && app.doc.live.revision == app.recovery.revision {
                ak_recovery_ack(&mut app.recovery,&app.doc);
            }
            app.quit = true;
            return true;
        }
        if id == 35 {
            if len(argument) == 0 { return ak_editor_begin_text(app,67); }
            return ak_editor_build_game(app,argument);
        }
        if id == 38 && len(argument) == 0 { return ak_editor_begin_text(app,68); }
        if id >= 36 && id <= 38 { return ak_editor_switch_scene(app,id,argument); }
        if id == 39 || id == 40 {
            let mut created: Bool = false;
            if len(argument) == 0 { created = ak_edit_create(&mut app.doc,id-32,app.view.focus,utf8_bytes("builtin:default")); }
            else { created = ak_edit_create(&mut app.doc,id-32,app.view.focus,argument); }
            if created { app.view.ortho = id == 39; }
            return created;
        }
        if id == 33 || id == 34 {
            let mut created: Bool = false;
            if id == 33 && len(argument) == 0 {
                created = ak_edit_create(&mut app.doc,5,app.view.focus,utf8_bytes("builtin:default"));
            } else { created = ak_edit_create(&mut app.doc,id-28,app.view.focus,argument); }
            if created { app.view.ortho = true; }
            return created;
        }
        if id == 32 { app.colliders = !app.colliders; return true; }
        if id == 29 {
            if len(argument) == 0 { return ak_editor_begin_text(app,35); }
            return ak_editor_save(app,argument);
        }
        if id == 30 {
            if !ak_recovery_write(&mut app.recovery,&mut app.doc) { return false; }
            app.notice = ak_text_copy(utf8_bytes("Recovery snapshot saved"));
            return true;
        }
        if id == 31 {
            let mut offset: U32 = 0;
            if len(argument) != 0 {
                let n: AkTextNumber = ak_text_number(argument,10);
                if !n.valid || n.value > 7 { return false; }
                offset = cast<U32>(n.value);
            }
            if !ak_recovery_restore(&mut app.recovery,&mut app.doc,offset) { return false; }
            app.inspector = 0;
            app.reveal = true;
            ak_view_frame(&mut app.view,&app.doc,false);
            app.notice = ak_text_copy(utf8_bytes("Recovered. Ctrl+S to save or Ctrl+Z to return"));
            return true;
        }
        if id <= 4 {
            if id == 2 && len(argument) == 0 { return ak_edit_create(&mut app.doc,id,app.view.focus,utf8_bytes("builtin:cube")); }
            return ak_edit_create(&mut app.doc,id,app.view.focus,argument);
        }
        if id == 5 { return ak_edit_delete(&mut app.doc); }
        if id == 6 {
            if app.doc.saved == 0 && app.doc.source_hash == 0 { return ak_editor_begin_text(app,35); }
            let path: Buffer<U8> = ak_edit_copy(&app.doc.path);
            return ak_editor_save(app,slice(&path,0,len(&path)));
        }
        if id == 7 {
            if !ak_edit_reload(&mut app.doc) { return false; }
            ak_editor_frame_scene(app);
            app.notice = ak_text_copy(utf8_bytes("Scene reloaded"));
            let interval: U64 = app.recovery.interval;
            ak_editor_watch(app,interval);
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
        if app.play.active {
            if id != 0 { return false; }
            ak_play_stop(&mut app.play,&mut app.doc,false);
        }
        if app.drag.button != 0 || !ak_editor_commit_text(app) { return false; }
        let confirmed: Bool = app.pending == id+1;
        ak_editor_reset_message(app);
        if interactive && !confirmed && ((ak_edit_dirty(&app.doc) && (id == 0 || id == 7 || (id >= 36 && id <= 38))) ||
            (id == 5 && ak_command_enabled(&app.doc,5))) {
            app.pending = id+1;
            app.notice = ak_text_copy(utf8_bytes("Repeat to delete selection  /  Esc to cancel"));
            if id == 0 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Close again to discard  /  Ctrl+S to save")); }
            if id >= 36 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Repeat to switch scene  /  Ctrl+S to save")); }
            if id == 7 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Reload again to discard  /  Esc to cancel")); }
            return false;
        }
        if !ak_editor_execute(app,id,argument) {
            if len(&app.doc.error) != 0 { return false; }
            return ak_edit_fail(&mut app.doc,"Unavailable command",utf8_bytes(ak_command_name(id)),0);
        }
        if id == 39 || id == 40 || id == 33 || id == 34 || (id >= 1 && id <= 5) || id == 7 || (id >= 9 && id <= 11) {
            app.inspector = 0;
            app.reveal = true;
        }
        return true;
    }

    fn ak_editor_simulate(app: &mut AkEditor, ticks: U64) -> Bool {
        if ticks == 0 || !ak_play_start(&mut app.play,&mut app.doc) { return false; }
        while app.play.ticks < ticks {
            if !ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>()) { return false; }
        }
        return ak_play_stop(&mut app.play,&mut app.doc,true);
    }

    fn ak_editor_play_control(app: &mut AkEditor, button: USize) -> Bool {
        if app.drag.button != 0 || !ak_editor_commit_text(app) { return false; }
        ak_editor_reset_message(app);
        if button == 0 {
            if !app.play.active { return ak_play_start(&mut app.play,&mut app.doc); }
            if app.play.invalid { return ak_edit_fail(&mut app.doc,"Stop the failed simulation first",utf8_bytes(""),0); }
            app.play.paused = !app.play.paused;
            app.play.previous = os_monotonic_ns();
            return true;
        }
        if button == 1 {
            if !app.play.active && !ak_play_start(&mut app.play,&mut app.doc) { return false; }
            app.play.paused = true;
            return ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>());
        }
        if button == 2 || button == 3 {
            if !app.play.active || (button == 3 && app.play.ticks == 0) { return false; }
            ak_input_finish(&mut app.input);
            return ak_play_stop(&mut app.play,&mut app.doc,button == 3);
        }
        return false;
    }

    fn ak_editor_play_frame(app: &mut AkEditor, now: U64) -> Bool {
        if !app.play.active || app.input.unfocused { return false; }
        if app.play.paused { return ak_component_refresh(&mut app.doc,&mut app.play,false); }
        let seconds: F64 = cast<F64>(saturating_sub(now,app.play.previous))/1000000000.0;
        app.play.previous = now;
        app.play.timing = ak_clock_begin(app.play.timing,app.play.config,seconds);
        let mut redraw: Bool = false;
        while app.play.timing.pending != 0 {
            let actions: AkInputActions = ak_input_evaluate(&app.input,&app.bindings,4);
            let input: AkCharacterInput = ak_simulation_input(app.play.camera,actions);
            if app.play.camera.canvas {
                ak_simulation_sprites(&mut app.doc.live.scene,&app.play.players,actions,app.play.config.fixed_delta);
            }
            app.play.game.host.pressed = actions.pressed; app.play.game.host.held = actions.active;
            ak_input_finish(&mut app.input);
            if !ak_play_advance(&mut app.play,&mut app.doc,input) { return true; }
            if app.play.paused { return true; }
            app.play.timing = ak_clock_consume(app.play.timing,app.play.config);
            redraw = true;
        }
        return redraw;
    }

    fn ak_editor_line(app: &mut AkEditor, line: &Buffer<U8>) -> Bool {
        let input: Slice<U8> = slice(line,0,len(line));
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let command: AkSceneSpan = ak_scene_word(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        let arg: Slice<U8> = slice(line,cursor.next,len(line)-cursor.next);
        ak_editor_reset_message(app);
        if ak_scene_equals(input,command,utf8_bytes("view.scripts")) {
            if len(arg) != 0 { return false; }
            app.play.panel = !app.play.panel;
            return true;
        }
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("script.")) {
            let name: Slice<U8> = slice(&input,command.start+7,command.count-7);
            if ak_text_equal(name,utf8_bytes("run")) {
                let count: AkTextNumber = ak_text_number(arg,10);
                if !count.valid || count.value == 0 || count.value > 10000000 || !ak_play_start(&mut app.play,&mut app.doc) { return false; }
                app.play.paused = false;
                for i in 0..cast<USize>(count.value) {
                    if !ak_play_advance(&mut app.play,&mut app.doc,zero<AkCharacterInput>()) { return false; }
                    if app.play.paused { break; }
                }
                app.play.paused = true;
                return true;
            }
            let keys: Array<Utf8,4> = array<Array<Utf8,4>>("play","step","stop","apply");
            for i in 0..4 {
                if ak_text_equal(name,utf8_bytes(keys[i])) { return len(arg) == 0 && ak_editor_play_control(app,i); }
            }
            return ak_component_line(&mut app.doc,&mut app.play,name,arg);
        }
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop or apply Play before editing",arg,0); }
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
        if ak_scene_equals(input,command,utf8_bytes("environment")) { return ak_weather_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("shot")) { return ak_shot_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("lut.load")) { return ak_lut_edit(&mut app.doc,arg,false); }
        if ak_scene_equals(input,command,utf8_bytes("lut.clear")) { return len(arg) == 0 && ak_lut_edit(&mut app.doc,arg,true); }
        if ak_scene_equals(input,command,utf8_bytes("post")) { return ak_post_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("view.lens")) || ak_scene_equals(input,command,utf8_bytes("view.shot")) ||
            ak_scene_equals(input,command,utf8_bytes("view.akari")) || ak_scene_equals(input,command,utf8_bytes("view.post")) ||
            ak_scene_equals(input,command,utf8_bytes("view.sky")) {
            let mut page: USize = 0;
            if ak_scene_equals(input,command,utf8_bytes("view.post")) { page = 1; }
            if ak_scene_equals(input,command,utf8_bytes("view.akari")) { page = 2; }
            if ak_scene_equals(input,command,utf8_bytes("view.lens")) { page = 5; }
            if ak_scene_equals(input,command,utf8_bytes("view.shot")) { page = 8; }
            app.sky_panel = !app.sky_panel || app.sky_page != page;
            app.sky_page = page;
            app.material_panel = false; app.graph.open = false; app.land.open = false;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("scene.new_terrain")) {
            let point: AkWorldPosition = app.view.focus;
            return ak_land_line(&mut app.doc,point,arg,true);
        }
        if ak_scene_equals(input,command,utf8_bytes("foliage")) { return ak_land_foliage(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("terrain")) {
            let point: AkWorldPosition = app.view.focus;
            return ak_land_line(&mut app.doc,point,arg,false);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.land")) {
            app.sky_panel = false; app.graph.open = false; app.material_panel = false;
            app.land = AkLandTools(!app.land.open,0,3.0,0.7);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("graph")) { return ak_graph_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("view.graph")) {
            app.graph.open = !app.graph.open;
            app.sky_panel = false; app.land.open = false; app.material_panel = false;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.material")) {
            app.graph.open = false;
            if !ak_command_enabled(&app.doc,17) || app.play.active { return false; }
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            if ak_edit_mesh(&app.doc,slot) == 0 || (app.doc.live.scene.world.entities[slot].components & U32(80)) != 16 { return false; }
            app.sky_panel = false; app.land.open = false;
            app.material_panel = !app.material_panel;
            app.material_map = 0;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("preview")) {
            let time: F32 = parse_decimal_f32(arg);
            if !is_finite(time) || time < 0.0 || time > 100000000.0 || app.play.active { return false; }
            app.doc.library.canvas_time = cast<F64>(time);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.skeleton")) {
            if len(arg) != 0 { return false; }
            app.skeleton = !app.skeleton;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("simulate")) {
            let count: AkTextNumber = ak_text_number(arg,10);
            if !count.valid { return false; }
            return ak_editor_simulate(app,count.value);
        }
        if ak_scene_equals(input,command,utf8_bytes("set")) {
            let field_: AkSceneSpan = ak_scene_word(input,&mut cursor);
            ak_scene_skip_space(input,&mut cursor);
            for f in 132..147 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_body_key(f))) {
                    return ak_body_edit(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            for f in 37..49 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_body_key(f))) {
                    return ak_body_edit(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            for f in 1..154 {
                if f >= 132 && f <= 146 { continue; }
                if (f >= 34 && f <= 48) || f == 67 || f == 68 { continue; }
                if ak_scene_equals(input,field_,utf8_bytes(ak_property_key(f))) {
                    return ak_edit_property(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            return false;
        }
        for i in 0..41 {
            let id: U32 = cast<U32>(i);
            if !ak_scene_equals(input,command,utf8_bytes(ak_command_name(id))) { continue; }
            if (id == 17 || id == 29 || id == 35 || id == 38) && len(arg) == 0 { return false; }
            if id != 17 && id != 2 && id != 33 && id != 35 && id != 38 && id != 39 && id != 40 && id != 31 && id != 29 && len(arg) != 0 { return false; }
            return ak_editor_command(app,id,arg,false);
        }
        return false;
    }

    fn ak_palette_title(id: U32) -> Utf8 {
        let titles: Array<Utf8,41> = array<Array<Utf8,41>>("Close editor","New entity","New mesh","New camera",
            "New light","Delete selection","Save scene","Reload scene","Rescan assets","Undo","Redo","Duplicate",
            "Focus selection","Reset view","Toggle snap","Previous entity","Next entity","Rename selection","Move",
            "Rotate","Scale","World space","Local space","2D view","3D view","Frame all","View top","View front",
            "View right","Save as","Create snapshot","Recover scene","Show colliders","New sprite","New 2D camera",
            "Build game package","New 2D scene","New 3D scene","Open scene","New 2D particles","New 3D particles");
        return titles[cast<USize>(id)];
    }

    fn ak_palette_shortcut(id: U32) -> Utf8 {
        let keys: Array<Utf8,41> = array<Array<Utf8,41>>("Esc","N","","","","Del","Ctrl+S","Ctrl+L","R",
            "Ctrl+Z","Ctrl+Y","Ctrl+D","F","Home","G","Up","Down","F2","","","","","","","","","","","",
            "Ctrl+Shift+S","Ctrl+Shift+R","Ctrl+R","F4","","","","","","","","");
        return keys[cast<USize>(id)];
    }

    fn ak_palette_score(value: Slice<U8>, query: Slice<U8>) -> USize {
        let mut i: USize = 0;
        let mut score: USize = 1;
        let mut run: USize = 0;
        for j in 0..len(query) {
            let letter: U8 = ak_asset_lower(query[j]);
            if letter == 32 { run = 0; continue; }
            while i < len(value) && ak_asset_lower(value[i]) != letter { i = i+1; run = 0; }
            if i == len(value) { return 0; }
            if i == 0 { score = score+20; }
            else if value[i-1] == 32 || value[i-1] == 46 || value[i-1] == 95 { score = score+12; }
            run = run+1;
            score = score+run*4;
            i = i+1;
        }
        if i == len(value) { score = score+4; }
        return score;
    }

    fn ak_palette_search(app: &mut AkEditor) -> Unit {
        let mut palette: AkPalette = zero<AkPalette>();
        let mut scores: Array<USize,41> = zero<Array<USize,41>>();
        let query: Slice<U8> = slice(&app.text,0,len(&app.text));
        for i in 0..41 {
            let id: U32 = cast<U32>((i+1)%41);
            if !ak_command_enabled(&app.doc,id) || (id == 31 && app.recovery.index.count == 0) { continue; }
            let mut score: USize = ak_palette_score(utf8_bytes(ak_palette_title(id)),query);
            let by_name: USize = ak_palette_score(utf8_bytes(ak_command_name(id)),query);
            if by_name > score { score = by_name; }
            if score == 0 { continue; }
            let mut at: USize = palette.count;
            while at > 0 && scores[at-1] < score {
                palette.ids[at] = palette.ids[at-1];
                scores[at] = scores[at-1];
                at = at-1;
            }
            scores[at] = score;
            palette.ids[at] = id;
            palette.count = palette.count+1;
        }
        app.palette = palette;
    }

    fn ak_palette_open(app: &mut AkEditor) -> Unit {
        if ak_editor_begin_text(app,36) { ak_palette_search(app); }
    }

    fn ak_palette_execute(app: &mut AkEditor, index: USize) -> Unit {
        if index >= app.palette.count { return; }
        let id: U32 = app.palette.ids[index];
        app.field_ = 0;
        ak_editor_command(app,id,utf8_bytes(""),true);
    }

    fn ak_palette_step(palette: &mut AkPalette, down: Bool) -> Unit {
        if palette.count == 0 { return; }
        if down { palette.selected = (palette.selected+1)%palette.count; }
        else if palette.selected == 0 { palette.selected = palette.count-1; }
        else { palette.selected = palette.selected-1; }
    }

    fn ak_editor_cancel_drag(app: &mut AkEditor) -> Unit {
        if app.drag.button == 0 { return; }
        if app.drag.axis < 5 { app.view = app.drag.view; }
        ak_drag_finish(&mut app.doc,&mut app.drag,false);
    }

    fn ak_editor_key(app: &mut AkEditor, event: &Array<U64,4>) -> Bool {
        ak_input_event(&mut app.input,event);
        if event[0] == 12 { app.play.previous = os_monotonic_ns(); }
        if event[0] == 10 && event[2] == 0 && event[1] == 0x1ffc1 && app.field_ == 0 {
            app.colliders = !app.colliders;
            ak_input_finish(&mut app.input);
            return true;
        }
        if event[0] == 10 && event[2] == 0 && event[1] >= 0x1ffc2 && event[1] <= 0x1ffc5 && app.field_ == 0 {
            ak_editor_play_control(app,cast<USize>(event[1]-0x1ffc2));
            ak_input_finish(&mut app.input);
            return true;
        }
        if app.play.active && app.field_ == 0 {
            if event[0] == 13 || (event[0] == 12 && event[1] == 0) { ak_editor_cancel_drag(app); return true; }
            if event[0] == 10 && event[1] == 0x1ff1b && event[2] == 0 {
                ak_editor_cancel_drag(app);
                ak_editor_play_control(app,2);
                return true;
            }
            if app.play.paused { ak_input_finish(&mut app.input); }
            return false;
        }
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
            if app.field_ == 36 && event[0] == 10 && (event[1] == 0x1ff52 || event[1] == 0x1ff54) {
                ak_palette_step(&mut app.palette,event[1] == 0x1ff54);
                return true;
            }
            if ak_input_triggered(actions.pressed,1) {
                let at: USize = app.palette.selected;
                if app.field_ == 36 { ak_palette_execute(app,at); }
                else { ak_editor_commit_text(app); }
                return true;
            }
            if !ak_text_key(&mut app.text,&mut app.caret,event,actions) { return false; }
            if app.field_ == 36 { ak_palette_search(app); }
            if app.field_ == 34 { app.hierarchy = 0; }
            resize(&mut app.doc.error,0);
            return true;
        }
        if event[0] != 10 { return false; }
        if actions.ctrl && event[1] == ak_input_ascii("k") && event[2] == 0 { ak_palette_open(app); return true; }
        if actions.ctrl && event[1] == ak_input_ascii("f") { return ak_editor_begin_text(app,34); }
        if actions.ctrl && event[2] == 0 {
            if event[1] == ak_input_ascii("r") {
                if actions.shift { ak_editor_command(app,30,utf8_bytes(""),true); }
                else { ak_editor_command(app,31,utf8_bytes(""),true); }
                return true;
            }
            if actions.shift && event[1] == ak_input_ascii("s") { return ak_editor_begin_text(app,35); }
        }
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
