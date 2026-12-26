module ak.editor.workbench
import ak.editor.asset_cards
import ak.editor.recovery

native {
    record AkDock repr(C) {
        left: I32; right: I32; bottom: I32; tab: U32;
        hidden: Bool; list: Bool; maximized: Bool;
    }
    record AkSelectionTrail repr(C) { items: Array<AkEntityId,32>; used: USize; at: USize; }
    record AkDeskMessage repr(C) { text: Buffer<U8>; error: Bool; ms: U64; }
    record AkThumb repr(C) { key: USize; stamp: U64; image: AkFrameBuffer; }
    record AkDesk repr(C) {
        card_request: USize;
        dock: AkDock; split: U32; before: AkDock; offset: I32;
        hand: Bool; game: Bool; no_grid: Bool; no_gizmos: Bool; gizmo_flags: U32;
        menu: USize; item: USize; x: I32; y: I32; hover: U32;
        filter: Buffer<U8>; properties: Buffer<U8>; groups: U32;
        line: USize; folder_line: USize; history_line: USize; console_line: USize;
        last_click: U64; click: USize; last_action: U32;
        trail: AkSelectionTrail; paste: Bool; copied: AkEulerTransform; point: AkWorldPosition;
        log: Buffer<AkDeskMessage>; head: USize; digest: U64; revision: U64; error_only: Bool; playing: Bool; design: Bool;
        thumbs: Buffer<AkThumb>; clock: U64; attempted: Bool; pending_thumb: Bool; folder_hash: U64;
    }

    fn ak_card_cached(d: &mut AkDesk, key: USize) -> USize {
        for i in 0..len(&d.thumbs) {
            if d.thumbs[i].key == key {
                d.clock = wrapping_add(d.clock,U64(1)); d.thumbs[i].stamp = d.clock;
                return i;
            }
        }
        return len(&d.thumbs);
    }

    fn ak_card_cache(d: &mut AkDesk, key: USize, frame: AkFrameBuffer) -> USize {
        let mut at: USize = ak_card_cached(d,key);
        d.clock = wrapping_add(d.clock,U64(1));
        let sample: AkThumb = AkThumb(key,d.clock,move frame);
        if at == len(&d.thumbs) && at < 192 { push(&mut d.thumbs,move sample); return at; }
        if at == len(&d.thumbs) {
            at = 0;
            for i in 1..len(&d.thumbs) { if d.thumbs[i].stamp < d.thumbs[at].stamp { at = i; } }
        }
        d.thumbs[at] = move sample;
        return at;
    }

    // Store deviations from the default set. Old layouts have zero in bytes 22..23.
    // 0..7 are particle, camera, light, sound, decal, empty, mesh and sprite markers.
    // 8..10 are transform handles, the orientation widget and emission guides.
    fn ak_gizmo_visible(d: &AkDesk, kind: U32) -> Bool {
        return !d.no_gizmos && ((d.gizmo_flags ^ U32(0x73f)) & (U32(1) << kind)) != 0;
    }

    fn ak_desk_name(id: U32) -> Utf8 {
        if id == 90 { return "project.settings"; }
        if id == 91 { return "edit.select_all"; }
        if id == 92 { return "edit.copy"; }
        if id == 93 { return "edit.paste"; }
        if id == 94 { return "edit.cut"; }
        let options: Array<Utf8,48> = array<Array<Utf8,48>>(
            "tools.hand","view.grid","view.gizmos","view.maximize",
            "view.scene","view.game","view.ui","view.audio",
            "view.timeline","view.navigation","view.behavior","view.vfx",
            "dock.project","dock.console","dock.history","dock.hierarchy",
            "dock.inspector","layout.default","layout.wide","layout.hide_bottom",
            "project.manage","assets.import_dialog","prefab.save_dialog","selection.root",
            "selection.back","selection.forward","transform.reset","transform.copy",
            "transform.paste","component.camera","component.light","component.mesh",
            "component.body","component.script","component.character","assets.find",
            "inspector.find","scene.find","simulation.toggle","simulation.step",
            "layout.save","layout.restore","selection.expand","selection.fold",
            "tools.toggle_space","view.toggle_2d","tools.commands","assets.toggle_list");
        return options[cast<USize>(id)-42];
    }

    fn ak_desk_title(id: U32) -> Utf8 {
        if id == 90 { return "Project Settings"; }
        if id == 91 { return "Select all"; }
        if id == 92 { return "Copy"; }
        if id == 93 { return "Paste"; }
        if id == 94 { return "Cut"; }
        let options: Array<Utf8,48> = array<Array<Utf8,48>>(
            "Pan view","Show grid","Show gizmos","Maximize view",
            "Scene","Game preview","UI Designer","Audio Mixer",
            "Timeline","NavMesh","Behavior Tree","VFX Graph",
            "Project assets","Console","Edit history","Hierarchy",
            "Inspector","Default layout","Wide viewport","Toggle bottom dock",
            "Manage project","Import asset","Save as prefab","Move to root",
            "Previous selection","Next selection","Reset transform","Copy transform",
            "Paste transform","Camera","Point light","Mesh renderer",
            "Rigidbody","Spin behaviour","Character controller","Find assets",
            "Filter properties","Find object","Play / Stop","Step",
            "Save layout","Load saved layout","Expand hierarchy","Collapse hierarchy",
            "Toggle local / world","Toggle 2D / 3D","Command palette","Toggle list / tiles");
        return options[cast<USize>(id)-42];
    }

    fn ak_desk_key(id: U32) -> Utf8 {
        if id == 90 { return "Ctrl+,"; }
        if id == 91 { return "Ctrl+A"; }
        if id == 92 { return "Ctrl+C"; }
        if id == 93 { return "Ctrl+V"; }
        if id == 94 { return "Ctrl+X"; }
        let options: Array<Utf8,48> = array<Array<Utf8,48>>(
            "Q","","","Shift+Space",
            "Ctrl+1","Ctrl+2","","",
            "","","","",
            "Ctrl+9","Ctrl+Shift+C","","Ctrl+4",
            "Ctrl+3","","","Ctrl+`",
            "","","","",
            "Alt+Left","Alt+Right","","",
            "","","","",
            "","","","Ctrl+Shift+F",
            "","Ctrl+F","Ctrl+P","F6",
            "","","","",
            "X","","Ctrl+K","");
        return options[cast<USize>(id)-42];
    }

    fn ak_trail_push(t: &mut AkSelectionTrail, id: AkEntityId) -> Unit {
        if id.index == 0 { return; }
        if t.used != 0 {
            if t.items[t.at].index == id.index && t.items[t.at].generation == id.generation { return; }
            if t.at == 31 { for i in 0..31 { t.items[i] = t.items[i+1]; } }
            else { t.at = t.at+1; }
        }
        t.items[t.at] = id;
        t.used = t.at+1;
    }

    fn ak_trail_target(t: &AkSelectionTrail, world: &AkWorld, forward: Bool) -> USize {
        let mut i: USize = t.at;
        while true {
            if forward {
                if i+1 >= t.used { break; }
                i = i+1;
            } else {
                if i == 0 { break; }
                i = i-1;
            }
            if ak_ecs_row(world,t.items[i]) != 0 { return i; }
        }
        return 32;
    }

    fn ak_desk_note(d: &mut AkDesk, value: Slice<U8>, error: Bool) -> Unit {
        let mut n: USize = len(value);
        if n > 1024 { n = 1024; }
        let entry: AkDeskMessage = AkDeskMessage(ak_text_copy(slice(&value,0,n)),error,os_monotonic_ns()/1000000);
        if len(&d.log) < 128 { push(&mut d.log,move entry); }
        else { d.log[d.head] = move entry; d.head = (d.head+1)%128; }
        d.console_line = 0;
    }

    fn ak_desk_layout_path(project: &AkProject, doc: &AkDocument) -> Buffer<U8> {
        if project.valid { return ak_asset_join(slice(&project.root,0,len(&project.root)),utf8_bytes(".akcache/editor.layout")); }
        let path: Slice<U8> = slice(&doc.path,0,len(&doc.path));
        let mut file: Buffer<U8> = ak_text_copy(slice(&path,0,ak_settings_parent(path)));
        ak_text_append(&mut file,utf8_bytes(".akcache/editor.layout"));
        return move file;
    }

    fn ak_dock_encode(d: AkDock) -> Buffer<U8> {
        return ak_dock_pack(d,0);
    }

    fn ak_dock_pack(d: AkDock, options: U16) -> Buffer<U8> {
        let mut bytes: Buffer<U8> = buffer<U8>(32);
        write_le<U32>(&mut bytes,0,U32(0x31444b41));
        write_le<I32>(&mut bytes,4,d.left); write_le<I32>(&mut bytes,8,d.right);
        write_le<I32>(&mut bytes,12,d.bottom); write_le<U32>(&mut bytes,16,d.tab);
        if d.hidden { bytes[20] = 1; }
        if d.list { bytes[21] = 1; }
        write_le<U16>(&mut bytes,22,options);
        let hash: U64 = ak_asset_hash(slice(&bytes,0,24),U64(14695981039346656037));
        write_le<U64>(&mut bytes,24,hash);
        return move bytes;
    }

    fn ak_dock_decode(d: &mut AkDock, b: &Buffer<U8>) -> Bool {
        if len(b) != 32 || read_le<U32>(b,0) != U32(0x31444b41) || b[20] > 1 || b[21] > 1 ||
            ak_asset_hash(slice(b,0,24),U64(14695981039346656037)) != read_le<U64>(b,24) { return false; }
        let next: AkDock = AkDock(read_le<I32>(b,4),read_le<I32>(b,8),read_le<I32>(b,12),read_le<U32>(b,16),b[20] == 1,b[21] == 1,false);
        if next.tab > 2 || next.left < 0 || next.right < 0 || next.bottom < 0 ||
            next.left > 16384 || next.right > 16384 || next.bottom > 16384 { return false; }
        *d = next;
        return true;
    }

    fn ak_dock_store(d: &mut AkDock, project: &AkProject, doc: &AkDocument, save: Bool) -> Bool {
        let mut options: U16 = 0;
        return ak_dock_transfer(d,project,doc,save,&mut options);
    }

    fn ak_dock_transfer(d: &mut AkDock, project: &AkProject, doc: &AkDocument, save: Bool, options: &mut U16) -> Bool {
        let file: Buffer<U8> = ak_desk_layout_path(project,doc);
        let path: Slice<U8> = slice(&file,0,len(&file));
        if save {
            let bytes: Buffer<U8> = ak_dock_pack(*d,*options);
            return os_make_directories(slice(&file,0,ak_settings_parent(path))) == 0 &&
                os_file_write_atomic(path,slice(&bytes,0,len(&bytes))) == 0;
        }
        let data_: OsRead = os_file_read(path,32);
        if data_.status != 0 || !ak_dock_decode(d,&data_.bytes) { return false; }
        *options = read_le<U16>(&data_.bytes,22);
        return true;
    }

    fn ak_desk_component(doc: &mut AkDocument, id: U32) -> Bool {
        let at: USize = cast<USize>(doc.live.selected.index)-1;
        if id == 74 { return ak_body_edit(doc,37,utf8_bytes("dynamic")); }
        if id == 75 { return ak_edit_property(doc,69,utf8_bytes("spin")); }
        if id == 76 { return ak_body_edit(doc,132,utf8_bytes("player")); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if id == 71 {
            let mut primary: Bool = true;
            for i in 0..len(&next.scene.world.order) {
                let key: USize = cast<USize>(next.scene.world.order[i])-1;
                if (next.scene.world.entities[key].components & 4) != 0 { primary = false; break; }
            }
            ak_ecs_set_camera(&mut next.scene.world.entities[at],AkEntityCamera(60.0,0.05,1000.0,primary));
        } else if id == 72 {
            ak_ecs_set_light(&mut next.scene.world.entities[at],AkEntityLight(1,10.0,AkVec3(1.0,0.96,0.86),10.0,20.0,35.0));
        } else if id == 73 {
            let mesh: AkEntityMesh = AkEntityMesh(ak_text_copy(utf8_bytes("builtin:cube")),ak_text_copy(utf8_bytes("builtin:default")));
            ak_ecs_set_mesh(&mut next.scene.world.entities[at],move mesh);
        } else { return false; }
        return ak_edit_apply(doc,move next,id == 73,false);
    }

    fn ak_desk_transform(doc: &mut AkDocument, d: &mut AkDesk, id: U32) -> Bool {
        let at: USize = cast<USize>(doc.live.selected.index)-1;
        if id == 69 {
            d.copied = doc.live.scene.world.entities[at].transform.value;
            d.point = ak_ecs_position(&doc.live.scene.world.entities[at]); d.paste = true;
            return true;
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut t: AkEulerTransform = AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0));
        let mut p: AkWorldPosition = zero<AkWorldPosition>();
        if id == 70 { t = d.copied; p = d.point; }
        ak_ecs_set_transform(&mut next.scene.world.entities[at],t);
        ak_edit_position(&mut next.scene.world.entities[at],p);
        return ak_edit_apply(doc,move next,false,false);
    }
}
