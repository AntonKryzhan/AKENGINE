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
