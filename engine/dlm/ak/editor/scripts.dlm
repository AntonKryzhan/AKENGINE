module ak.editor.scripts
import ak.editor.dynamics
import ak.editor.export_game

native {
    fn ak_component_count(doc: &AkDocument) -> USize {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return 0; }
        return len(&doc.live.scene.world.entities[cast<USize>(id.index)-1].behaviours);
    }

    fn ak_component_slot(doc: &AkDocument, session: &AkPlaySession) -> USize {
        if session.focus >= ak_component_count(doc) { return 0; }
        return session.focus;
    }

    fn ak_component_phase(phase: U32) -> Utf8 {
        let names: Array<Utf8,7> = array<Array<Utf8,7>>("off","start","fixed","after","event","reload","stop");
        if phase > 6 { return "unknown"; }
        return names[cast<USize>(phase)];
    }

    fn ak_component_break(session: &mut AkPlaySession, phase: U32) -> Bool {
        let i: USize = session.inspect;
        if !session.active || session.invalid || phase > 4 || i >= len(&session.game.host.instances) { return false; }
        if phase != 0 && (session.game.host.instances[i].hooks & (U32(1) << phase)) == 0 { return false; }
        session.game.host.break_instance = i; session.game.host.break_phase = phase;
        return true;
    }

    fn ak_component_change(doc: &mut AkDocument, session: &mut AkPlaySession, field_: USize, arg: Slice<U8>) -> Bool {
        if field_ >= 248 && field_ < 264 {
            if !session.active || session.invalid || !session.paused || session.inspect >= len(&session.game.host.instances) { return false; }
            let v: F64 = parse_decimal_f64(arg);
            if len(arg) == 0 || !is_finite(v) { return ak_edit_fail(doc,"Expected a finite state value",arg,0); }
            session.game.host.instances[session.inspect].state[field_-248] = v;
            return true;
        }
        if field_ == 242 || field_ == 243 {
            let n: AkTextNumber = ak_text_number(arg,10);
            if field_ == 242 {
                if !n.valid { return ak_edit_fail(doc,"Expected tick number",arg,0); }
                session.break_tick = n.value;
                session.game.host.break_tick = n.value;
            } else {
                if ak_text_equal(arg,utf8_bytes("off")) || len(arg) == 0 { session.break_event = false; }
                else {
                    if !n.valid || n.value > 4294967295 { return ak_edit_fail(doc,"Expected event code or off",arg,0); }
                    session.break_code = cast<U32>(n.value); session.break_event = true;
                }
                session.game.host.break_code = session.break_code;
                session.game.host.break_event = session.break_event;
            }
            return true;
        }
        let id: AkEntityId = doc.live.selected;
        if session.active || ak_ecs_row(&doc.live.scene.world,id) == 0 { return ak_edit_fail(doc,"Select an entity in edit mode",arg,0); }
        let index: USize = cast<USize>(id.index)-1;
        let mut position: USize = ak_component_slot(&*doc,&*session);
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_component_update(doc,&mut next.scene.world.entities[index].behaviours,&mut position,field_,arg) { return false; }
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        session.focus = position;
        return true;
    }

    fn ak_component_update(doc: &mut AkDocument, items: &mut Buffer<AkBehaviour>, position: &mut USize,
                           field_: USize, arg: Slice<U8>) -> Bool {
        let mut i: USize = *position;
        let n: USize = len(&*items);
        if field_ == 231 {
            if !ak_behaviour_add(items,ak_behaviour_new(arg)) {
                return ak_edit_fail(doc,"Invalid or duplicate DLM component (max 32)",arg,0);
            }
            i = n;
        } else if n == 0 { return ak_edit_fail(doc,"No script component",arg,0); }
        else if field_ == 244 {
            for j in i+1..n { (*items)[j-1] = (*items)[j]; }
            resize(items,n-1);
            if i != 0 && i == n-1 { i = i-1; }
        } else if field_ == 245 || field_ == 246 {
            let mut j: USize = i;
            if field_ == 245 && i > 0 { j = i-1; }
            if field_ == 246 && i+1 < n { j = i+1; }
            if j == i { return false; }
            let old: AkBehaviour = (*items)[i];
            (*items)[i] = (*items)[j]; (*items)[j] = old; i = j;
        } else if field_ == 247 {
            if !ak_text_equal(arg,utf8_bytes("0")) && !ak_text_equal(arg,utf8_bytes("1")) { return false; }
            (*items)[i].enabled = arg[0] == 49;
        } else if field_ == 232 || field_ == 233 {
            let number: AkTextNumber = ak_text_number(arg,10);
            if !number.valid { return ak_edit_fail(doc,"Expected a number",arg,0); }
            if field_ == 232 {
                if number.value > 255 { return ak_edit_fail(doc,"Channel must be 0..255",arg,0); }
                (*items)[i].channel = cast<U32>(number.value);
            } else {
                let mut target: AkEntityId = zero<AkEntityId>();
                if number.value != 0 {
                    for j in 0..len(&doc.live.scene.world.order) {
                        let found: AkEntityId = ak_ecs_id_at(&doc.live.scene.world,j);
                        if cast<U64>(found.index) == number.value { target = found; break; }
                    }
                    if target.index == 0 { return ak_edit_fail(doc,"Unknown target ID",arg,0); }
                }
                (*items)[i].target = target;
            }
        } else if field_ >= 234 && field_ <= 241 {
            let v: F64 = parse_decimal_f64(arg);
            if len(arg) == 0 || !is_finite(v) { return ak_edit_fail(doc,"Expected a finite parameter",arg,0); }
            (*items)[i].params[field_-234] = v;
        } else { return false; }
        *position = i;
        return true;
    }

    fn ak_component_refresh(doc: &mut AkDocument, session: &mut AkPlaySession, force: Bool) -> Bool {
        if !session.active || session.invalid || len(&session.game.host.instances) == 0 { return false; }
        let revision: U64 = session.game.host.revision;
        let previous: I32 = session.game.host.reload_error;
        if !force && os_monotonic_ns() < session.game.host.poll_at { return false; }
        let previous_message: U64 = ak_edit_digest(&session.game.host.diagnostics);
        let tick: U64 = session.game.ticks;
        let elapsed: F64 = session.game.elapsed;
        let code: I32 = ak_script_poll(&mut session.game.host,&doc.live.scene,tick,elapsed,force);
        if force && code != 0 { return ak_edit_fail(doc,ak_script_reason(code),utf8_bytes(""),code); }
        return force || revision != session.game.host.revision || previous != code || previous_message != ak_edit_digest(&session.game.host.diagnostics);
    }

    fn ak_component_line(doc: &mut AkDocument, session: &mut AkPlaySession, name: Slice<U8>, arg: Slice<U8>) -> Bool {
        if ak_text_equal(name,utf8_bytes("inspect")) {
            let at: AkTextNumber = ak_text_number(arg,10);
            if !session.active || !at.valid || at.value == 0 || at.value > cast<U64>(len(&session.game.host.instances)) { return false; }
            session.inspect = cast<USize>(at.value)-1;
            return true;
        }
        if ak_text_equal(name,utf8_bytes("on")) {
            for j in 0..5 {
                if ak_text_equal(arg,utf8_bytes(ak_component_phase(cast<U32>(j)))) { return ak_component_break(session,cast<U32>(j)); }
            }
            return false;
        }
        if ak_text_equal(name,utf8_bytes("select")) {
            if session.active || ak_component_count(&*doc) == 0 { return false; }
            let items: &Buffer<AkBehaviour> = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].behaviours;
            let at: USize = ak_behaviour_find(items,ak_behaviour_id(arg));
            if at == len(items) { return false; }
            session.focus = at; return true;
        }
        if ak_text_equal(name,utf8_bytes("reload")) { return len(arg) == 0 && ak_component_refresh(doc,session,true); }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        if ak_text_equal(name,utf8_bytes("send")) {
            if !session.active || session.invalid || len(&session.game.host.instances) == 0 { return false; }
            let mut msg: AkMessage = zero<AkMessage>(); msg.kind = 1;
            msg.channel = ak_scene_u32(arg,&mut cursor); msg.code = ak_scene_u32(arg,&mut cursor);
            msg.value = ak_scene_f64(arg,&mut cursor);
            ak_scene_skip_space(arg,&mut cursor);
            return cursor.valid && cursor.next == len(arg) && ak_script_send(&mut session.game.host,zero<AkScriptRef>(),msg);
        }
        if ak_text_equal(name,utf8_bytes("state")) {
            let slot: U32 = ak_scene_u32(arg,&mut cursor);
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || slot >= 16 || cursor.next == len(arg) { return false; }
            return ak_component_change(doc,session,248+cast<USize>(slot),slice(&arg,cursor.next,len(arg)-cursor.next));
        }
        if ak_text_equal(name,utf8_bytes("param")) {
            let i: U32 = ak_scene_u32(arg,&mut cursor);
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || i >= 8 || cursor.next == len(arg) { return false; }
            return ak_component_change(doc,session,234+cast<USize>(i),slice(&arg,cursor.next,len(arg)-cursor.next));
        }
        let fields: Array<Utf8,9> = array<Array<Utf8,9>>("add","channel","target","break","break_event","remove","up","down","enabled");
        for j in 0..9 {
            if ak_text_equal(name,utf8_bytes(fields[j])) {
                if j >= 5 && j < 8 && len(arg) != 0 { return false; }
                let mut field_: USize = 231+j;
                if j >= 3 { field_ = field_+8; }
                return ak_component_change(doc,session,field_,arg);
            }
        }
        return false;
    }

    fn ak_component_image(path: Slice<U8>, token: Slice<U8>) -> Buffer<U8> {
        let mut out: Buffer<U8> = ak_text_copy(path);
        push(&mut out,U8(46)); ak_text_append(&mut out,token);
        if os_path_separator(U8(92)) { ak_text_append(&mut out,utf8_bytes(".dll")); }
        else { ak_text_append(&mut out,utf8_bytes(".so")); }
        return move out;
    }

    fn ak_component_prepare(doc: &mut AkDocument, source: Slice<U8>, path: Slice<U8>, file: &mut OsRead, host: &mut AkScriptHost) -> Bool {
        ak_script_collect(host,&doc.live.scene.world);
        for i in 0..len(&doc.levels) {
            let level: AkSceneLoad = ak_scene_parse_mode(slice(&doc.levels[i].bytes,0,len(&doc.levels[i].bytes)),true);
            if level.status != 0 { return ak_edit_fail(doc,"Invalid project scene",path,level.status); }
            let mut other: AkScriptHost = zero<AkScriptHost>();
            ak_script_collect(&mut other,&level.scene.world);
            for j in 0..len(&other.instances) { push(&mut host.instances,other.instances[j]); }
        }
        if len(&host.instances) == 0 { return true; }
        if len(source) == 0 { return ak_edit_fail(doc,ak_script_reason(-25),source,-25); }
        let mut errors: Buffer<U8> = ak_text_copy(source);
        ak_text_append(&mut errors,utf8_bytes(".error"));
        let diagnostics: OsRead = os_file_read(slice(&errors,0,len(&errors)),32768);
        if len(&diagnostics.bytes) != 0 { return ak_edit_fail(doc,"Fix script build errors before export",source,0); }
        *file = os_file_read(source,64);
        if file.status != 0 || ak_script_revision(&file.bytes) == 0 { return ak_edit_fail(doc,ak_script_reason(-20),source,-20); }
        return true;
    }

    fn ak_component_check(doc: &mut AkDocument, host: &mut AkScriptHost, source: Slice<U8>, file: &OsRead) -> Bool {
        host.path = ak_text_copy(source);
        let code: I32 = ak_script_replace(host,&doc.live.scene,0,0.0,&file.bytes);
        if code != 0 { return ak_edit_fail(doc,ak_script_reason(code),source,code); }
        return true;
    }

    fn ak_component_export(doc: &mut AkDocument, source: Slice<U8>, path: Slice<U8>) -> Bool {
        let mut file: OsRead = zero<OsRead>();
        let mut host: AkScriptHost = zero<AkScriptHost>();
        if !ak_component_prepare(doc,source,path,&mut file,&mut host) { return false; }
        if len(&file.bytes) == 0 { return ak_edit_export_game(doc,path); }
        if !ak_component_check(doc,&mut host,source,&file) { return false; }
        let mut sidecar: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut sidecar,utf8_bytes(".akdlm"));
        if ak_text_equal(source,slice(&sidecar,0,len(&sidecar))) { return ak_edit_export_game(doc,path); }
        let token: Slice<U8> = slice(&file.bytes,8,16);
        let src: Buffer<U8> = ak_component_image(source,token);
        let dst: Buffer<U8> = ak_component_image(slice(&sidecar,0,len(&sidecar)),token);
        let image: OsRead = os_file_read(slice(&src,0,len(&src)),268435456);
        if image.status != 0 { return ak_edit_fail(doc,"Cannot read script binary",source,image.status); }
        let mut writer: OsWriter = os_open_writer(slice(&sidecar,0,len(&sidecar)));
        let staged: I32 = os_write_chunk(&mut writer,slice(&file.bytes,0,len(&file.bytes)));
        if staged != 0 { return ak_edit_fail(doc,"Cannot stage script manifest",path,staged); }
        let existing: OsRead = os_file_read(slice(&dst,0,len(&dst)),268435456);
        if existing.status != 0 || !ak_text_equal(slice(&existing.bytes,0,len(&existing.bytes)),slice(&image.bytes,0,len(&image.bytes))) {
            let code_: I32 = os_file_write_atomic(slice(&dst,0,len(&dst)),slice(&image.bytes,0,len(&image.bytes)));
            if code_ != 0 { return ak_edit_fail(doc,"Cannot export script image",path,code_); }
        }
        if !ak_edit_export_game(doc,path) { return false; }
        let status: I32 = os_commit_writer(&mut writer);
        if status != 0 { return ak_edit_fail(doc,"Cannot publish script manifest",path,status); }
        return true;
    }
}
