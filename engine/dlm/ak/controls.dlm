module ak.controls
import ak.input
import ak.script_api
import ak.settings
import ak.mixer
import ak.ui_events
import ak.gamepad
import ak.archive

native {
    record AkPreferences repr(C) { value: Array<U32,19>; keys: Array<U32,66>; }
    record AkControlState repr(C) {
        values: Array<F32,24>; port: U32; down: U32; edges: U32; suppressed: U32;
        previous: U64; mouse: Bool; x: I32; y: I32; dx: F32; dy: F32;
    }
    record AkControls repr(C) {
        buttons: AkInputActions; released: U64; x: F32; y: F32; z: F32;
        yaw: F32; pitch: F32; dx: F32; dy: F32;
    }

    fn ak_control_limit(i: USize) -> U32 {
        let limits: Array<U32,19> = array<Array<U32,19>>(4,3,2,40,200,4,5,100,100,100,100,100,100,90,300,1,300,4,1);
        return limits[i];
    }
    fn ak_preferences_default() -> AkPreferences {
        let mut p: AkPreferences = zero<AkPreferences>();
        p.value = array<Array<U32,19>>(0,0,0,20,100,0,0,100,100,100,100,100,100,18,100,0,100,0,1);
        let primary: Array<U32,22> = array<Array<U32,22>>(119,115,97,100,113,101,0x1ff51,0x1ff53,0x1ff52,0x1ff54,
            32,102,0x1ffe1,99,0x30001,0x30003,98,109,49,50,0x1ffc2,0x1ffc6);
        let pad: Array<U32,22> = array<Array<U32,22>>(18,19,16,17,4,5,20,21,22,23,0,2,8,1,15,14,3,6,10,11,0,0);
        for i in 0..22 {
            p.keys[i*3] = primary[i];
            if i < 20 { p.keys[i*3+2] = 0x40000+pad[i]; }
        }
        p.keys[19] = 106; p.keys[22] = 108; p.keys[25] = 105; p.keys[28] = 107;
        return p;
    }
    fn ak_control_valid(slot: USize, key: U32) -> Bool {
        if slot >= 66 { return false; }
        if key == 0 { return true; }
        if slot%3 == 2 { return key >= 0x40000 && key < 0x40018 && key != 0x40007; }
        return (key >= 32 && key <= 126) || (key >= 0x1ff00 && key <= 0x1ffff && key != 0x1ff1b) ||
            (key >= 0x30001 && key <= 0x30007);
    }
    fn ak_control_bind(p: &mut AkPreferences, slot: USize, key: U32) -> Bool {
        if !ak_control_valid(slot,key) { return false; }
        if key != 0 {
            for j in 0..66 {
                if p.keys[j] == key { p.keys[j] = p.keys[slot]; break; }
            }
        }
        p.keys[slot] = key;
        return true;
    }
    fn ak_preferences_valid(p: &AkPreferences) -> Bool {
        for i in 0..19 { if p.value[i] > ak_control_limit(i) { return false; } }
        for i in 0..66 {
            if !ak_control_valid(i,p.keys[i]) { return false; }
            if p.keys[i] == 0 { continue; }
            for j in 0..i { if p.keys[i] == p.keys[j] { return false; } }
        }
        return true;
    }
    fn ak_preferences_save(p: &AkPreferences, path: Slice<U8>) -> I32 {
        if !ak_preferences_valid(p) { return -82; }
        let mut a: AkArchive = ak_archive_new("AKUSER01",0);
        for i in 0..19 { ak_put32(&mut a,p.value[i]); }
        for i in 0..66 { ak_put32(&mut a,p.keys[i]); }
        return ak_archive_write(path,&mut a,"AKUSER01",0);
    }
    fn ak_preferences_read(p: &mut AkPreferences, path: Slice<U8>) -> I32 {
        let file: OsRead = os_file_read(path,4096);
        if file.status != 0 { return file.status; }
        if !ak_archive_check(&file.bytes,"AKUSER01",0) { return -82; }
        let mut a: AkArchive = AkArchive(move file.bytes,32,false,true);
        let mut next: AkPreferences = zero<AkPreferences>();
        for i in 0..19 { next.value[i] = ak_take32(&mut a); }
        for i in 0..66 { next.keys[i] = ak_take32(&mut a); }
        if a.bad || a.at != len(&a.bytes) || !ak_preferences_valid(&next) { return -82; }
        *p = next;
        return 0;
    }
    fn ak_preferences_load(p: &mut AkPreferences, path: Slice<U8>) -> I32 {
        let status: I32 = ak_preferences_read(p,path);
        if status == 0 { return 0; }
        let safe: Buffer<U8> = ak_archive_backup(path);
        if ak_preferences_read(p,slice(&safe,0,len(&safe))) == 0 { return 1; }
        return status;
    }

    fn ak_preferences_directory(file: Slice<U8>) -> Buffer<U8> {
        return ak_asset_join(slice(&file,0,ak_settings_parent(file)),utf8_bytes("UserData"));
    }
    fn ak_preferences_mixer(p: &AkPreferences, mixer: &mut AkMixer) -> Unit {
        mixer.custom_gain = true;
        for i in 0..6 { mixer.user_gain[i] = cast<F32>(p.value[i+7])*0.01; }
    }

    fn ak_control_key_name(code: U32) -> Buffer<U8> {
        if code == 0 { return ak_text_copy(utf8_bytes("-")); }
        if code >= 0x40000 && code < 0x40018 {
            let names: Array<Utf8,24> = array<Array<Utf8,24>>("A","B","X","Y","LB","RB","Back","Start","LS","RS","D Left","D Right",
                "D Up","D Down","LT","RT","LS Left","LS Right","LS Up","LS Down","RS Left","RS Right","RS Up","RS Down");
            return ak_text_copy(utf8_bytes(names[cast<USize>(code-0x40000)]));
        }
        let ids: Array<U32,22> = array<Array<U32,22>>(32,0x1ff0d,0x1ff09,0x1ff08,0x1ffff,0x1ff51,0x1ff53,0x1ff52,0x1ff54,
            0x1ffe1,0x1ffe2,0x1ffe3,0x1ffe4,0x1ffe9,0x1ffea,0x30001,0x30002,0x30003,0x30004,0x30005,0x30006,0x30007);
        let keys: Array<Utf8,22> = array<Array<Utf8,22>>("Space","Enter","Tab","Bksp","Delete","Left","Right","Up","Down",
            "L Shift","R Shift","L Ctrl","R Ctrl","L Alt","R Alt","Mouse 1","Mouse 2","Mouse 3","Mouse 4","Mouse 5","Wheel +","Wheel -");
        for i in 0..22 { if ids[i] == code { return ak_text_copy(utf8_bytes(keys[i])); } }
        let mut out: Buffer<U8> = buffer<U8>(0);
        if code >= 33 && code <= 126 {
            let mut c: U32 = code; if c >= 97 && c <= 122 { c = c-32; }
            push(&mut out,cast<U8>(c));
        } else if code >= 0x1ffbe && code <= 0x1ffd5 {
            push(&mut out,U8(70)); ak_text_unsigned(&mut out,cast<U64>(code-0x1ffbd));
        } else { ak_text_unsigned(&mut out,cast<U64>(code)); }
        return move out;
    }
    fn ak_control_code(event: &Array<U64,4>) -> U32 {
        if event[0] == 10 && event[2] == 0 && event[1] <= 0x1ffff { return cast<U32>(event[1]); }
        if event[0] == 2 && event[3] >= 1 && event[3] <= 5 { return 0x30000+cast<U32>(event[3]); }
        if event[0] == 8 && (event[3] == 1 || event[3] == 2) {
            if event[3] == 1 { return 0x30006; }
            return 0x30007;
        }
        return 0;
    }
    fn ak_control_pointer(state: &mut AkControlState, keys: &mut AkInputState, event: &Array<U64,4>) -> Unit {
        let kind: U64 = event[0];
        if keys.unfocused { return; }
        if kind == 2 || kind == 3 || kind == 8 {
            let mut key: U32 = ak_control_code(event);
            let mut op: U64 = 10;
            if kind == 3 && event[3] >= 1 && event[3] <= 5 { op = 11; key = 0x30000+cast<U32>(event[3]); }
            if key != 0 {
                let mut mapped: Array<U64,4> = array<Array<U64,4>>(op,cast<U64>(key),0,0);
                ak_input_event(keys,&mapped);
                if kind == 8 { mapped[0] = 11; ak_input_event(keys,&mapped); }
            }
        }
        if kind != 2 && kind != 3 && kind != 4 { return; }
        if event[1] > 2147483647 || event[2] > 2147483647 { state.mouse = false; return; }
        let x: I32 = cast<I32>(event[1]); let y: I32 = cast<I32>(event[2]);
        if kind == 4 && state.mouse && ak_input_key(&*keys,0x30003).down {
            state.dx = state.dx+cast<F32>(x-state.x); state.dy = state.dy+cast<F32>(y-state.y);
        }
        state.mouse = true; state.x = x; state.y = y;
    }

    fn ak_control_stick(s: &mut AkControlState, i: USize, x: F32, y: F32, dead: F32) -> Unit {
        let length: F32 = sqrt(x*x+y*y);
        if !(length > dead) || !is_finite(length) { return; }
        let scale: F32 = ak_math_saturate((length-dead)/(F32(1.0)-dead))/length;
        if x < 0.0 { s.values[i] = -x*scale; } else { s.values[i+1] = x*scale; }
        if y > 0.0 { s.values[i+2] = y*scale; } else { s.values[i+3] = -y*scale; }
    }
    fn ak_control_pad(s: &mut AkControlState, sample: AkPadSample, dead: U32, focused: Bool) -> Unit {
        s.values = zero<Array<F32,24>>();
        let mut next: U32 = 0;
        if sample.port != 0 {
            let zone: F32 = cast<F32>(dead)*0.01;
            ak_control_stick(s,16,sample.lx,sample.ly,zone);
            ak_control_stick(s,20,sample.rx,sample.ry,zone);
            s.values[14] = ak_math_saturate((sample.lt-0.1)/0.9);
            s.values[15] = ak_math_saturate((sample.rt-0.1)/0.9);
            for i in 0..24 {
                let bit: U32 = U32(1) << cast<U32>(i);
                if i < 14 && (sample.buttons & bit) != 0 { s.values[i] = 1.0; }
                let v: F32 = s.values[i];
                if v >= 0.55 || ((s.down & bit) != 0 && v > 0.38) { next = next | bit; }
            }
        }
        if s.port != sample.port || !focused {
            s.edges = 0; s.down = 0; s.suppressed = next; s.port = sample.port;
        }
        s.suppressed = s.suppressed & next;
        for i in 0..24 {
            if (s.suppressed & (U32(1) << cast<U32>(i))) != 0 || !focused { s.values[i] = 0.0; }
        }
        next = next & ~s.suppressed;
        s.edges = s.edges | (next & ~s.down); s.down = next;
    }
    fn ak_control_reset(s: &mut AkControlState, keys: &mut AkInputState) -> Unit {
        s.suppressed = s.suppressed | s.down;
        s.down = 0; s.edges = 0; s.previous = 0; s.dx = 0.0; s.dy = 0.0;
        s.values = zero<Array<F32,24>>(); s.mouse = false; resize(&mut keys.keys,0);
    }
    fn ak_control_evaluate(s: &AkControlState, keys: &AkInputState, p: &AkPreferences) -> AkControls {
        let mut c: AkControls = zero<AkControls>();
        if keys.unfocused { return c; }
        let mods: U32 = ak_input_modifiers(keys);
        c.buttons.ctrl = (mods & 1) != 0; c.buttons.shift = (mods & 2) != 0;
        let mut v: Array<F32,22> = zero<Array<F32,22>>();
        for i in 0..22 {
            let bit: U64 = U64(1) << cast<U64>(ak_control_id(i));
            let mut edge: Bool = false; let mut held: Bool = false;
            for k in 0..2 {
                let code: U32 = p.keys[i*3+k];
                if code == 0 { continue; }
                let key: AkInputKey = ak_input_key(keys,cast<U64>(code));
                if key.pressed { edge = true; }
                if key.down { held = true; }
            }
            let digital: Bool = held;
            let pad: U32 = p.keys[i*3+2];
            if pad != 0 {
                let index: U32 = pad-0x40000;
                let mask: U32 = U32(1) << index;
                v[i] = s.values[cast<USize>(index)];
                if (s.down & mask) != 0 { held = true; }
                if (s.edges & mask) != 0 { edge = true; }
            }
            if held || edge { c.buttons.active = c.buttons.active | bit; }
            if edge { c.buttons.pressed = c.buttons.pressed | bit; }
            if digital { v[i] = 1.0; }
            if edge && !held { v[i] = 1.0; }
        }
        c.released = s.previous & ~c.buttons.active;
        c.x = v[3]-v[2]; c.y = v[5]-v[4]; c.z = v[0]-v[1];
        let sensitivity: F32 = cast<F32>(p.value[14])*0.01;
        c.yaw = (v[7]-v[6])*sensitivity; c.pitch = (v[9]-v[8])*sensitivity;
        let mouse: F32 = cast<F32>(p.value[16])*0.0015;
        c.dx = s.dx*mouse; c.dy = s.dy*mouse;
        if p.value[15] != 0 { c.pitch = -c.pitch; c.dy = -c.dy; }
        return c;
    }
    fn ak_control_widgets(s: &mut AkControlState, p: &AkPreferences, hud: &mut AkHud,
        host: &mut AkScriptHost, world: &mut AkWorld) -> Bool {
        if len(&world.widgets) == 0 || s.edges == 0 || hud.capture != 0 { return false; }
        let mut used: U32 = 0;
        for i in 12..14 {
            let bit: U32 = U32(1) << cast<U32>(i);
            if (s.edges & bit) == 0 { continue; }
            let mut bound: Bool = false;
            if hud.focus == 0 {
                for j in 0..22 { if p.keys[j*3+2] == 0x40000+cast<U32>(i) { bound = true; break; } }
            }
            if !bound && ak_ui_tab(hud,host,world,i == 12) { used = used | bit; }
        }
        let key: USize = hud.focus;
        if ak_ui_live(&*hud,key) && key <= len(&world.entities) {
            if (s.edges & 2) != 0 { ak_ui_focus(hud,host,world,0); used = used | 2; }
            else if (s.edges & 1) != 0 {
                ak_ui_activate(hud,host,world,key,0,0); used = used | 1;
            } else if world.entities[key-1].widget.kind == 6 {
                if (s.edges & 1024) != 0 { ak_ui_slide(hud,host,world,key,0,-1); used = used | 1024; }
                if (s.edges & 2048) != 0 { ak_ui_slide(hud,host,world,key,0,1); used = used | 2048; }
            }
        }
        s.down = s.down & ~used; s.edges = s.edges & ~used; s.suppressed = s.suppressed | used;
        return used != 0;
    }
    fn ak_control_finish(s: &mut AkControlState, keys: &mut AkInputState, active: U64) -> Unit {
        s.edges = 0; s.previous = active; s.dx = 0.0; s.dy = 0.0; ak_input_finish(keys);
    }
}
