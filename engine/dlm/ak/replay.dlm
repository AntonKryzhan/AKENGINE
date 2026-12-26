module ak.replay
import ak.controls
import ak.scene
import std.native_os

native {
    record AkReplayRun repr(C) { end_tick: USize; held: U64; }
    record AkReplay repr(C) { runs: Buffer<AkReplayRun>; ticks: USize; }
    record AkReplayCursor repr(C) { run: USize; previous: U64; samples: U64; hash: U64; }

    // Use logical actions, independent of the host keyboard layout, preferences and render rate.
    fn ak_replay_button(word: Slice<U8>) -> U64 {
        for i in 0..22 {
            let name: Slice<U8> = utf8_bytes(ak_control_name(i));
            if len(name) != len(word) { continue; }
            let mut ok: Bool = true;
            for k in 0..len(name) {
                let mut code: U8 = name[k];
                if code == 32 { code = 45; }
                if code >= 65 && code <= 90 { code = code+32; }
                if code != word[k] { ok = false; break; }
            }
            if ok { return U64(1) << cast<U64>(ak_control_id(i)); }
        }
        return 0;
    }

    fn ak_replay_read(r: &mut AkReplay, path: Slice<U8>) -> Bool {
        let data_: OsRead = os_file_read(path,1048576);
        if data_.status != 0 { return false; }
        let input: Slice<U8> = slice(&data_.bytes,0,len(&data_.bytes));
        let mut p: AkSceneCursor = AkSceneCursor(0,true);
        if !ak_scene_equals(input,ak_scene_word(input,&mut p),utf8_bytes("AKREPLAY")) ||
            !ak_scene_equals(input,ak_scene_word(input,&mut p),utf8_bytes("1")) { return false; }
        let mut parsed: AkReplay = zero<AkReplay>();
        ak_scene_skip_space(input,&mut p);
        while p.next < len(input) {
            let time: AkSceneSpan = ak_scene_word(input,&mut p);
            let count: AkTextNumber = ak_text_number(slice(&input,time.start,time.count),10);
            let word: AkSceneSpan = ak_scene_word(input,&mut p);
            if !p.valid || !count.valid || count.value == 0 || count.value > 10000000-cast<U64>(parsed.ticks) ||
                len(&parsed.runs) >= 65536 { return false; }
            let mut mask: U64 = 0;
            if !ak_scene_equals(input,word,utf8_bytes("idle")) {
                let mut start: USize = word.start;
                let end_: USize = start+word.count;
                for i in start..end_+1 {
                    if i != end_ && input[i] != 43 { continue; }
                    let bit: U64 = ak_replay_button(slice(&input,start,i-start));
                    if bit == 0 || (mask & bit) != 0 { return false; }
                    mask = mask | bit; start = i+1;
                }
            }
            parsed.ticks = parsed.ticks+cast<USize>(count.value);
            push(&mut parsed.runs,AkReplayRun(parsed.ticks,mask));
            ak_scene_skip_space(input,&mut p);
        }
        if parsed.ticks == 0 { return false; }
        *r = move parsed;
        return true;
    }

    fn ak_replay_controls(r: &AkReplay, at: &mut AkReplayCursor, tick: USize) -> AkControls {
        while at.run < len(&r.runs) && tick >= r.runs[at.run].end_tick { at.run = at.run+1; }
        let mut c: AkControls = zero<AkControls>();
        if at.run < len(&r.runs) { c.buttons.active = r.runs[at.run].held; }
        c.buttons.pressed = c.buttons.active & ~at.previous;
        c.released = at.previous & ~c.buttons.active; at.previous = c.buttons.active;
        let mut v: Array<F32,10> = zero<Array<F32,10>>();
        for i in 0..10 {
            if (at.previous & (U64(1) << cast<U64>(ak_control_id(i)))) != 0 { v[i] = 1.0; }
        }
        c.x = v[3]-v[2]; c.y = v[5]-v[4]; c.z = v[0]-v[1];
        c.yaw = v[7]-v[6]; c.pitch = v[9]-v[8];
        return c;
    }

    // Compare the trajectory, including the level reached after each blocking load.
    fn ak_replay_sample(at: &mut AkReplayCursor, world: &AkWorld, level: USize, mode: U32) -> Unit {
        at.samples = at.samples+1;
        let mut h: U64 = wrapping_mul(at.hash ^ cast<U64>(level) ^ (cast<U64>(mode) << 32) ^ at.samples,U64(1099511628211));
        for i in 0..len(&world.order) {
            let e: &AkEntity = &world.entities[cast<USize>(world.order[i])-1];
            let t: AkEulerTransform = e.transform.value;
            h = wrapping_mul(h ^ cast<U64>(e.components) ^ (cast<U64>(e.life.state) << 32),U64(1099511628211));
            let values: Array<AkVec3,3> = array<Array<AkVec3,3>>(t.position,t.rotation,t.scale);
            for k in 0..3 {
                h = wrapping_mul(h ^ cast<U64>(bits(values[k].x)),U64(1099511628211));
                h = wrapping_mul(h ^ cast<U64>(bits(values[k].y)),U64(1099511628211));
                h = wrapping_mul(h ^ cast<U64>(bits(values[k].z)),U64(1099511628211));
            }
        }
        at.hash = h;
    }
    fn ak_replay_report(at: &AkReplayCursor) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Replay samples="));
        ak_text_unsigned(&mut line,at.samples);
        ak_text_append(&mut line,utf8_bytes(" trajectory=")); ak_text_unsigned(&mut line,at.hash);
        ak_text_append(&mut line,utf8_bytes("\n")); os_console(slice(&line,0,len(&line)),false);
    }
}
