module ak.flow
import ak.level_io
import ak.timeline
import game.scripts

native {
    record AkLevelRoute repr(C) { name: Buffer<U8>; file: Buffer<U8>; key: U64; }

    // mode: playing, paused, loading, error, won, lost, quit.
    // phase: idle, queued, reading, decoded, streaming, ready. Preload keeps playing.
    record AkFlow repr(C) {
        routes: Buffer<AkLevelRoute>; current: USize; startup: USize; target: USize;
        mode: U32; back: U32; phase: U32; progress: U32; choice: USize;
        serial: U64; activated: U64; cancelled: U64; failed: U64; started: U64;
        bytes: U64; ticks: U64; rate: F64; status: I32; offset: USize; error: Buffer<U8>;
        owner: AkScriptRef; event: U32; pool: Buffer<Executor>; flight: Buffer<AkLevelFlight>;
        data_: AkLevelData;
    }

    fn ak_flow_state(mode: U32) -> Utf8 {
        let names: Array<Utf8,7> = array<Array<Utf8,7>>("playing","paused","loading","error","won","lost","quit");
        return names[cast<USize>(mode)];
    }

    fn ak_flow_add(f: &mut AkFlow, name: Slice<U8>, file: Buffer<U8>) -> Bool {
        let key: U64 = ak_level_key(name);
        if len(name) == 0 || len(&file) == 0 || len(&f.routes) >= 1024 { return false; }
        for i in 0..len(&f.routes) { if f.routes[i].key == key { return false; } }
        push(&mut f.routes,AkLevelRoute(ak_text_copy(name),move file,key));
        return true;
    }

    fn ak_flow_project(f: &mut AkFlow, project: &AkProject, slot: USize, packed: Bool) -> Bool {
        f.rate = 1.0; f.current = slot; f.startup = project.start;
        if slot >= len(&project.levels) || project.start >= len(&project.levels) { return false; }
        for i in 0..len(&project.levels) {
            let item: &Buffer<U8> = &project.levels[i].path;
            let name: Slice<U8> = slice(item,0,len(item));
            let mut file: Buffer<U8> = buffer<U8>(0);
            if !packed { file = ak_project_level(project,i); }
            else if i == project.start { file = ak_text_copy(utf8_bytes("game.akscene")); }
            else { file = ak_text_copy(name); }
            if !ak_flow_add(f,name,move file) { return false; }
        }
        return true;
    }

    fn ak_flow_open(f: &mut AkFlow, source: &AkAssetSource, scene: Slice<U8>) -> Bool {
        f.rate = 1.0;
        if len(&f.routes) != 0 { return true; }
        if len(&source.packages) == 0 { return ak_flow_add(f,scene,ak_text_copy(scene)); }
        let pak: &AkPak = &source.packages[0];
        let main: Slice<U8> = utf8_bytes("game.akscene");
        if ak_pak_find(pak,main) < len(&pak.entries) { ak_flow_add(f,main,ak_text_copy(main)); }
        for i in 0..len(&pak.entries) {
            let item: &AkPakEntry = &pak.entries[i];
            let name: Slice<U8> = slice(&item.source,0,len(&item.source));
            if (item.flags & U32(8)) != 0 || !ak_project_safe(name) || !ak_asset_has_extension(name,utf8_bytes(".akscene")) ||
                ak_text_equal(name,main) { continue; }
            if !ak_flow_add(f,name,ak_text_copy(name)) { return false; }
        }
        let logical: Buffer<U8> = ak_asset_reference(utf8_bytes(""),scene);
        let id: U64 = ak_level_key(slice(&logical,0,len(&logical)));
        for i in 0..len(&f.routes) {
            if f.routes[i].key == id { f.current = i; return true; }
        }
        return ak_flow_add_missing(f,scene);
    }

    fn ak_flow_add_missing(f: &mut AkFlow, scene: Slice<U8>) -> Bool {
        f.current = len(&f.routes);
        return ak_flow_add(f,scene,ak_text_copy(scene));
    }

    fn ak_flow_path(f: &AkFlow, slot: USize) -> Buffer<U8> {
        if slot >= len(&f.routes) { return buffer<U8>(0); }
        let file: &Buffer<U8> = &f.routes[slot].file;
        return ak_text_copy(slice(file,0,len(file)));
    }

    fn ak_flow_info(f: &AkFlow) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Flow state="));
        ak_text_append(&mut line,utf8_bytes(ak_flow_state(f.mode)));
        ak_text_append(&mut line,utf8_bytes(" level="));
        if f.current < len(&f.routes) {
            let item: &Buffer<U8> = &f.routes[f.current].name;
            ak_text_quoted(&mut line,slice(item,0,len(item)));
        }
        let keys: Array<Utf8,8> = array<Array<Utf8,8>>(" ticks="," loads="," activated="," cancelled="," failed="," bytes="," phase="," progress=");
        let values: Array<U64,8> = array<Array<U64,8>>(f.ticks,f.started,f.activated,f.cancelled,f.failed,f.bytes,cast<U64>(f.phase),cast<U64>(f.progress));
        for i in 0..8 { ak_text_append(&mut line,utf8_bytes(keys[i])); ak_text_unsigned(&mut line,values[i]); }
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_flow_drop(f: &mut AkFlow) -> Unit {
        if len(&f.flight) != 0 { try_send(&f.flight[0].cancel,true); }
        f.data_ = zero<AkLevelData>(); f.phase = 0; f.progress = 0;
        f.serial = wrapping_add(f.serial,U64(1));
    }

    fn ak_flow_cancel(f: &mut AkFlow) -> Unit {
        if f.phase != 0 {
            f.cancelled = f.cancelled+1; f.event = 3;
            ak_flow_drop(f);
        }
        if f.mode == 2 || f.mode == 3 { f.mode = f.back; }
        f.choice = 0; f.status = 0; f.error = buffer<U8>(0);
    }

    fn ak_flow_fail(f: &mut AkFlow, code: I32, offset: USize, error: Buffer<U8>) -> Unit {
        f.failed = f.failed+1; f.status = code; f.offset = offset; f.error = move error;
        if len(&f.error) == 0 { f.error = ak_flow_path(&*f,f.target); }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Level load failed "));
        ak_text_quoted(&mut line,slice(&f.error,0,len(&f.error)));
        ak_text_append(&mut line,utf8_bytes(" status=")); ak_text_signed(&mut line,cast<I64>(code));
        ak_text_append(&mut line,utf8_bytes(" offset=")); ak_text_unsigned(&mut line,cast<U64>(offset));
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),true);
        f.event = 2; f.choice = 0;
        if f.mode == 2 { f.mode = 3; }
        ak_flow_drop(f);
    }

    fn ak_flow_request(f: &mut AkFlow, slot: USize, preload: Bool, owner: AkScriptRef) -> Unit {
        if !preload {
            if f.mode != 2 && f.mode != 3 { f.back = f.mode; }
            f.mode = 2; f.choice = 0;
        }
        if f.phase != 0 && slot == f.target { return; }
        if f.phase != 0 { f.cancelled = f.cancelled+1; }
        ak_flow_drop(f);
        f.target = slot; f.owner = owner; f.event = 0; f.status = 0; f.offset = 0; f.error = buffer<U8>(0);
        if slot >= len(&f.routes) { ak_flow_fail(f,-92,0,ak_text_copy(utf8_bytes("unregistered level"))); return; }
        f.phase = 1;
    }

    fn ak_flow_key(f: &mut AkFlow, key: U64, preload: Bool, owner: AkScriptRef) -> Unit {
        let mut slot: USize = len(&f.routes);
        for i in 0..len(&f.routes) { if f.routes[i].key == key { slot = i; break; } }
        ak_flow_request(f,slot,preload,owner);
    }

    fn ak_flow_command(f: &mut AkFlow, op: U32) -> Unit {
        if f.mode == 6 { return; }
        let none: AkScriptRef = zero<AkScriptRef>();
        let current: USize = f.current; let startup: USize = f.startup; let target: USize = f.target;
        f.choice = 0;
        if op == 332 {
            if f.phase == 0 {
                f.back = 0; f.mode = 2;
                ak_flow_fail(f,-93,0,ak_text_copy(utf8_bytes("no preload")));
            } else { f.back = 0; f.mode = 2; }
        } else if op == 333 { ak_flow_cancel(f); }
        else if op == 334 { ak_flow_request(f,current,false,none); }
        else if op == 335 {
            if current+1 < len(&f.routes) { ak_flow_request(f,current+1,false,none); }
            else { ak_flow_cancel(f); f.mode = 4; }
        } else if op == 336 { ak_flow_request(f,startup,false,none); }
        else if op == 337 && f.mode == 0 { f.mode = 1; }
        else if op == 338 || op == 339 || op == 340 { ak_flow_cancel(f); f.mode = op-334; }
        else if op == 342 && f.mode == 1 { f.mode = 0; }
        else if op == 343 && f.mode == 3 { ak_flow_request(f,target,false,none); }
    }

    fn ak_flow_script(f: &mut AkFlow, host: &mut AkScriptHost) -> Bool {
        if host.rate != 0.0 { f.rate = host.rate; host.rate = 0.0; }
        let signal: AkScriptSignal = host.level_request;
        host.level_request = zero<AkScriptSignal>();
        if signal.channel == 0 { return false; }
        if signal.channel == 330 || signal.channel == 331 {
            let key: U64 = cast<U64>(signal.code) | (cast<U64>(signal.value) << 32);
            ak_flow_key(f,key,signal.channel == 331,signal.target);
        } else { ak_flow_command(f,signal.channel); }
        return true;
    }

    fn ak_flow_notify(f: &mut AkFlow, host: &mut AkScriptHost) -> Bool {
        if f.event == 0 { return true; }
        let code: U32 = f.event; f.event = 0;
        if f.owner.index == 0 { return true; }
        let mut message: AkMessage = zero<AkMessage>();
        message.kind = 7; message.code = code; message.value = cast<F64>(f.target);
        if code == 2 { message.value = cast<F64>(f.status); }
        return ak_script_send(host,f.owner,message);
    }

    fn ak_flow_ready(f: &mut AkFlow) -> Unit {
        f.phase = 5; f.progress = 100;
        if f.mode != 2 { f.event = 1; }
    }

    fn ak_flow_enter(f: &mut AkFlow) -> Unit {
        f.current = f.target; f.mode = 0; f.back = 0; f.phase = 0; f.event = 0; f.rate = 1.0;
        f.activated = f.activated+1; f.data_ = zero<AkLevelData>(); f.owner = zero<AkScriptRef>();
    }

    // At most one worker and one pending generation. Superseded completions cannot commit.
    fn ak_flow_poll(f: &mut AkFlow, source: &AkAssetSource, strict: Bool, wait: Bool) -> Unit {
        while true {
            if len(&f.flight) != 0 {
                let mut value: U32 = 0;
                while try_receive(&f.flight[0].progress,&mut value) {
                    if f.flight[0].serial == f.serial { f.progress = value; }
                }
                let mut state: U32 = task_status(&f.flight[0].task);
                if wait && state < 2 { state = task_wait(&f.flight[0].task,4294967295); }
                if state < 2 { return; }
                let mut result: AkLevelData = zero<AkLevelData>();
                let got: Bool = state == 2 && try_receive(&f.flight[0].output,&mut result);
                let current: Bool = f.flight[0].serial == f.serial;
                f.flight = buffer<AkLevelFlight>(0);
                if current {
                    if !got || result.serial != f.serial { ak_flow_fail(f,-23,0,buffer<U8>(0)); return; }
                    if result.status != 0 { ak_flow_fail(f,result.status,result.offset,move result.error); return; }
                    f.bytes = saturating_add(f.bytes,result.bytes);
                    f.data_ = move result; f.progress = 70; f.phase = 3;
                    return;
                }
            }
            if f.phase != 1 { return; }
            let file: Buffer<U8> = ak_flow_path(&*f,f.target);
            let mut job: AkLevelJob = zero<AkLevelJob>();
            job.serial = f.serial; job.strict = strict;
            let code: I32 = ak_level_plan(&mut job,source,slice(&file,0,len(&file)));
            if code != 0 { ak_flow_fail(f,code,0,move file); return; }
            if len(&f.pool) == 0 { push(&mut f.pool,executor(1,1)); }
            push(&mut f.flight,ak_level_launch(&f.pool[0],move job));
            f.started = f.started+1; f.phase = 2; f.progress = 1;
            if !wait { return; }
        }
    }

    fn ak_flow_prepare(f: &mut AkFlow, source: &mut AkAssetSource, scripts: Slice<U8>, game: &mut AkGameState, media: &mut AkMediaState) -> Bool {
        *game = ak_scripts_start(&mut f.data_.scene);
        if !ak_scripts_open(game,&f.data_.scene,scripts) {
            let status: I32 = game.host.fault;
            ak_flow_fail(f,status,0,ak_text_copy(utf8_bytes(ak_script_reason(status))));
            return false;
        }
        media.mixer.bank = move f.data_.audio; f.data_.audio = zero<AkWaveBank>();
        if !ak_media_open(media,&mut f.data_.scene.world,&mut game.host,source) {
            let code: I32 = media.mixer.bank.status;
            let name: Buffer<U8> = ak_text_copy(slice(&media.mixer.bank.error,0,len(&media.mixer.bank.error)));
            ak_flow_fail(f,code,0,move name); return false;
        }
        return true;
    }

    fn ak_level_order(f: &mut AkFlow, command: Slice<U8>) -> Bool {
        let ops: Array<Utf8,11> = array<Array<Utf8,11>>("activate","cancel","restart","next","startup","pause","win","lose","quit","resume","retry");
        for i in 0..len(&ops) {
            if !ak_text_equal(command,utf8_bytes(ops[i])) { continue; }
            let mut op: U32 = 332+cast<U32>(i);
            if i >= 9 { op = op+1; }
            ak_flow_command(f,op); return true;
        }
        let mut start: USize = 0;
        if len(command) > 5 && ak_text_equal(slice(&command,0,5),utf8_bytes("load ")) { start = 5; }
        if len(command) > 8 && ak_text_equal(slice(&command,0,8),utf8_bytes("preload ")) { start = 8; }
        if start == 0 { return false; }
        let path: Slice<U8> = slice(&command,start,len(command)-start);
        if !ak_project_safe(path) { return false; }
        ak_flow_key(f,ak_level_key(path),start == 8,zero<AkScriptRef>());
        return true;
    }
}
