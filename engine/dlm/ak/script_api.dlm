module ak.script_api
import ak.geometry

native {
    record AkScriptOrigin repr(C) { file: Array<U8,160>; length: USize; line: U32; }
    fn ak_script_location(out: &mut AkScriptOrigin, path: Slice<U8>, line: U32) -> I32 {
        let mut start: USize = 0;
        if len(path) > 160 { start = len(path)-160; }
        out.length = len(path)-start; out.line = line;
        for i in 0..out.length { out.file[i] = path[start+i]; }
        return 1;
    }

    record AkScriptRef repr(C) { index: U32; generation: U32; }
    record AkMessage repr(C) {
        kind: U32; code: U32; channel: U32; source: AkScriptRef; peer: AkScriptRef;
        value: F64; point: AkVec3; normal: AkVec3; age: U32;
    }
    record AkScriptSignal repr(C) { code: U32; channel: U32; value: F64; target: AkScriptRef; }
    record AkScriptTimer repr(C) { delay: U64; period: U64; code: U32; value: F64; }
    record AkScriptOutput repr(C) {
        flags: U32; delta: AkVec3; velocity: AkVec3; spin: AkVec3; scale: AkVec3; force: AkVec3;
        signals: Array<AkScriptSignal,8>; count: U32; timers: Array<AkScriptTimer,4>; timer_mask: U32;
        trace: U32; sample: F64; fault: I32;
    }

    // Only fixed-layout values cross the dynamic module boundary. References expire on return.
    record AkScriptContext repr(C,version=1) {
        type_id: U64; phase: U32; hooks: U32; tick: U64; elapsed: F64; dt: F32; channel: U32;
        entity: AkScriptRef; target: AkScriptRef; cell_x: I64; cell_y: I64; cell_z: I64;
        position: AkVec3; rotation: AkVec3; scale: AkVec3; velocity: AkVec3; target_delta: AkVec3;
        direction: AkVec3; jump: U32; pressed: U64; held: U64; score: U64;
        params: Array<F64,8>; state: Array<F64,16>; event: AkMessage; output: AkScriptOutput;
    }

    fn ak_control_name(i: USize) -> Utf8 {
        let names: Array<Utf8,22> = array<Array<Utf8,22>>("Forward","Back","Left","Right","Descend","Ascend",
            "Look left","Look right","Look up","Look down","Jump","Interact","Sprint","Crouch","Primary","Secondary",
            "Inventory","Map","Action 1","Action 2","Quick save","Quick load");
        return names[i];
    }
    fn ak_control_id(i: USize) -> U32 {
        if i < 10 { return 17+cast<U32>(i); }
        return 30+cast<U32>(i-10);
    }
    fn ak_action_pressed(c: &AkScriptContext, id: U32) -> Bool {
        return id < 64 && (c.pressed & (U64(1) << cast<U64>(id))) != 0;
    }
    fn ak_action_held(c: &AkScriptContext, id: U32) -> Bool {
        return id < 64 && (c.held & (U64(1) << cast<U64>(id))) != 0;
    }

    fn ak_move(c: &mut AkScriptContext, offset: AkVec3) -> Unit {
        c.output.delta = ak_geo_add(c.output.delta,offset);
        c.output.flags = c.output.flags | U32(1);
    }
    fn ak_velocity(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.velocity = value;
        c.output.flags = c.output.flags | U32(2);
    }
    fn ak_rotate(c: &mut AkScriptContext, degrees: AkVec3) -> Unit {
        c.output.spin = ak_geo_add(c.output.spin,degrees);
        c.output.flags = c.output.flags | U32(4);
    }
    fn ak_scale(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.scale = value;
        c.output.flags = c.output.flags | U32(8);
    }
    fn ak_force(c: &mut AkScriptContext, value: AkVec3) -> Unit {
        c.output.force = ak_geo_add(c.output.force,value);
        c.output.flags = c.output.flags | U32(16);
    }
    fn ak_send(c: &mut AkScriptContext, target: AkScriptRef, channel: U32, code: U32, value: F64) -> Unit {
        if c.output.count >= 8 || channel > 255 || !is_finite(value) { c.output.fault = -11; return; }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(code,channel,value,target);
        c.output.count = c.output.count+1;
    }
    fn ak_broadcast(c: &mut AkScriptContext, channel: U32, code: U32, value: F64) -> Unit {
        ak_send(c,zero<AkScriptRef>(),channel,code,value);
    }
    // Keep the v1 module ABI. Slots above the gameplay channel range carry widget and playback commands.
    fn ak_ui_write(c: &mut AkScriptContext, target: AkScriptRef, op: U32, data_: U32, value: F64) -> Unit {
        if c.output.count >= 8 || target.index == 0 || target.generation == 0 || !is_finite(value) {
            c.output.fault = -11; return;
        }
        c.output.signals[cast<USize>(c.output.count)] = AkScriptSignal(data_,op,value,target);
        c.output.count = c.output.count+1;
    }

    fn ak_save_slot(c: &mut AkScriptContext, slot: U32) -> Unit { let id: AkScriptRef = c.entity; ak_ui_write(c,id,320,slot,0.0); }
    fn ak_load_slot(c: &mut AkScriptContext, slot: U32) -> Unit { let id: AkScriptRef = c.entity; ak_ui_write(c,id,321,slot,0.0); }

    // Split a case-folded logical path ID into two exact 32-bit words in the v1 signal.
    fn ak_level_key(path: Slice<U8>) -> U64 {
        let mut key: U64 = 14695981039346656037;
        for i in 0..len(path) {
            let mut b: U8 = path[i];
            if b >= 65 && b <= 90 { b = b+32; }
            if b == 92 { b = 47; }
            key = wrapping_mul(key ^ cast<U64>(b),U64(1099511628211));
        }
        return key;
    }
    fn ak_level_signal(c: &mut AkScriptContext, op: U32, path: Slice<U8>) -> Unit {
        if len(path) == 0 || len(path) > 1024 { c.output.fault = -11; return; }
        let key: U64 = ak_level_key(path);
        let id: AkScriptRef = c.entity;
        ak_ui_write(c,id,op,cast<U32>(key & U64(0xffffffff)),cast<F64>(key >> 32));
    }
    fn ak_load_level(c: &mut AkScriptContext, path: Slice<U8>) -> Unit { ak_level_signal(c,330,path); }
    fn ak_preload_level(c: &mut AkScriptContext, path: Slice<U8>) -> Unit { ak_level_signal(c,331,path); }
    fn ak_level_command(c: &mut AkScriptContext, op: U32) -> Unit {
        let id: AkScriptRef = c.entity; ak_ui_write(c,id,op,0,0.0);
    }
    fn ak_activate_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,332); }
    fn ak_cancel_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,333); }
    fn ak_restart_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,334); }
    fn ak_next_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,335); }
    fn ak_startup_level(c: &mut AkScriptContext) -> Unit { ak_level_command(c,336); }
    fn ak_pause_game(c: &mut AkScriptContext) -> Unit { ak_level_command(c,337); }
    fn ak_finish_game(c: &mut AkScriptContext, won: Bool) -> Unit {
        if won { ak_level_command(c,338); } else { ak_level_command(c,339); }
    }
    fn ak_quit_game(c: &mut AkScriptContext) -> Unit { ak_level_command(c,340); }
    fn ak_time_scale(c: &mut AkScriptContext, scale: F64) -> Unit {
        let id: AkScriptRef = c.entity; ak_ui_write(c,id,341,0,scale);
    }

    fn ak_vfx_play(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,310,0,0.0); }
    fn ak_vfx_stop(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,311,0,0.0); }
    fn ak_vfx_clear_trail(c: &mut AkScriptContext, target: AkScriptRef) -> Unit { ak_ui_write(c,target,312,0,0.0); }

    fn ak_ai_set(c: &mut AkScriptContext, target: AkScriptRef, slot: U32, value: F64) -> Unit {
        ak_ui_write(c,target,300,slot,value);
    }
    fn ak_ai_enable(c: &mut AkScriptContext, target: AkScriptRef, enabled: Bool) -> Unit {
        let mut bit: U32 = 0; if enabled { bit = 1; }
        ak_ui_write(c,target,301,bit,0.0);
    }
    fn ak_ai_target(c: &mut AkScriptContext, agent: AkScriptRef, goal: AkScriptRef) -> Unit {
        ak_ui_write(c,agent,302,goal.index,cast<F64>(goal.generation));
    }

    fn ak_audio_play(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,280,0,0.0);
    }
    fn ak_audio_stop(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,281,0,0.0);
    }
    fn ak_audio_pause(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,282,0,0.0);
    }
    fn ak_audio_resume(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,283,0,0.0);
    }
    fn ak_audio_once(c: &mut AkScriptContext, target: AkScriptRef) -> Unit {
        ak_ui_write(c,target,284,0,0.0);
    }
    fn ak_audio_gain(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,285,0,value);
    }
    fn ak_audio_pitch(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,286,0,value);
    }
    fn ak_timeline_play(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,287,0,0.0);
    }
    fn ak_timeline_pause(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,288,0,0.0);
    }
    fn ak_timeline_seek(c: &mut AkScriptContext, value: F64) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,289,0,value);
    }
    fn ak_timeline_stop(c: &mut AkScriptContext) -> Unit {
        let target: AkScriptRef = c.entity;
        ak_ui_write(c,target,290,0,0.0);
    }
    fn ak_mixer_gain(c: &mut AkScriptContext, bus: U32, value: F64) -> Unit {
        let target: AkScriptRef = c.entity;
        if bus >= 6 { c.output.fault = -11; return; }
        ak_ui_write(c,target,291+bus,0,value);
    }

    fn ak_ui_set_value(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,256,0,value);
    }

    fn ak_ui_set_visible(c: &mut AkScriptContext, target: AkScriptRef, show: Bool) -> Unit {
        let mut bit: U32 = 0;
        if show { bit = 1; }
        ak_ui_write(c,target,257,bit,0.0);
    }

    fn ak_ui_set_enabled(c: &mut AkScriptContext, target: AkScriptRef, enabled: Bool) -> Unit {
        let mut bit: U32 = 0;
        if enabled { bit = 1; }
        ak_ui_write(c,target,258,bit,0.0);
    }

    fn ak_ui_set_number(c: &mut AkScriptContext, target: AkScriptRef, value: F64) -> Unit {
        ak_ui_write(c,target,259,0,value);
    }

    fn ak_ui_set_text(c: &mut AkScriptContext, target: AkScriptRef, text: Slice<U8>) -> Unit {
        if len(text) > 72 || cast<USize>(c.output.count)+(len(text)+8)/9 > 8 { c.output.fault = -11; return; }
        let mut at: USize = 0;
        while true {
            let mut n: USize = len(text)-at;
            if n > 9 { n = 9; }
            let mut head: U32 = 0; let mut tail: U64 = 0;
            for j in 0..n {
                if j < 4 { head = head | (cast<U32>(text[at+j]) << cast<U32>(j*8)); }
                else { tail = tail | (cast<U64>(text[at+j]) << cast<U64>((j-4)*8)); }
            }
            let mut op: U32 = 260+cast<U32>(n);
            if at != 0 { op = op+10; }
            ak_ui_write(c,target,op,head,cast<F64>(tail));
            at = at+n;
            if at == len(text) { break; }
        }
    }

    fn ak_timer(c: &mut AkScriptContext, slot: USize, ticks: U64, period: U64, code: U32, value: F64) -> Unit {
        if slot >= 4 || !is_finite(value) { c.output.fault = -12; return; }
        c.output.timers[slot] = AkScriptTimer(ticks,period,code,value);
        c.output.timer_mask = c.output.timer_mask | (U32(1) << cast<U32>(slot));
    }
    fn ak_trace(c: &mut AkScriptContext, tag: U32, value: F64) -> Unit {
        c.output.flags = c.output.flags | U32(32);
        c.output.trace = tag; c.output.sample = value;
    }
    fn ak_break(c: &mut AkScriptContext) -> Unit { c.output.flags = c.output.flags | U32(64); }
    fn ak_fail(c: &mut AkScriptContext, status: I32) -> Unit {
        c.output.fault = status;
        if status == 0 { c.output.fault = -1; }
    }
}
