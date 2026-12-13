module ak.media
import ak.widget
import ak.asset_path

native {
    // All timeline times use the mixer clock, in 1/48000 s units.
    record AkSequence repr(C) { duration: U64; flags: U32; }
    record AkSequenceKey repr(C) { lane: U32; tick: U64; curve: U32; value: F64; }
    record AkMediaRequest repr(C) { index: U32; generation: U32; action: U32; value: F64; }
    record AkSound repr(C) {
        bus: U32; flags: U32; priority: U32; gain: F32; pitch: F32; pan: F32; spatial: F32;
        near: F32; far: F32; rolloff: F32; doppler: F32; spread: F32; start: F32; cutoff: F32;
    }
    record AkBus repr(C) {
        active: Bool; flags: U32; gain: F32; pan: F32; cutoff: F32; send: F32; threshold: F32; ratio: F32; duck: F32;
    }

    fn ak_bus_name(bus: USize) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Master","Music","SFX","UI","Ambient","Voice");
        return names[bus];
    }
    fn ak_sound_default() -> AkSound {
        return AkSound(2,1,128,1.0,1.0,0.0,0.0,1.0,60.0,1.0,1.0,0.0,0.0,22000.0);
    }
    fn ak_bus_resolve(b: AkBus) -> AkBus {
        if b.active { return b; }
        return AkBus(true,0,1.0,0.0,22000.0,0.0,1.0,1.0,0.0);
    }
    fn ak_sound_values(s: AkSound) -> Array<F32,11> {
        return array<Array<F32,11>>(s.gain,s.pitch,s.pan,s.spatial,s.near,s.far,s.rolloff,s.doppler,s.spread,s.start,s.cutoff);
    }
    fn ak_sound_property(s: &mut AkSound, i: USize, v: F32) -> Unit {
        if i == 0 { s.gain = v; }
        if i == 1 { s.pitch = v; }
        if i == 2 { s.pan = v; }
        if i == 3 { s.spatial = v; }
        if i == 4 { s.near = v; }
        if i == 5 { s.far = v; }
        if i == 6 { s.rolloff = v; }
        if i == 7 { s.doppler = v; }
        if i == 8 { s.spread = v; }
        if i == 9 { s.start = v; }
        if i == 10 { s.cutoff = v; }
    }
    fn ak_sound_valid(s: AkSound) -> Bool {
        let v: Array<F32,11> = ak_sound_values(s);
        for i in 0..11 { if !is_finite(v[i]) { return false; } }
        return s.bus > 0 && s.bus <= 5 && s.flags <= 7 && s.priority <= 255 && s.gain >= 0.0 && s.gain <= 8.0 &&
            s.pitch >= 0.125 && s.pitch <= 4.0 && abs(s.pan) <= 1.0 && s.spatial >= 0.0 && s.spatial <= 1.0 &&
            s.near >= 0.01 && s.far > s.near && s.far <= 1000000.0 && s.rolloff >= 0.0 && s.rolloff <= 16.0 &&
            s.doppler >= 0.0 && s.doppler <= 4.0 && s.spread >= 0.0 && s.spread <= 1.0 &&
            s.start >= 0.0 && s.start <= 86400.0 && s.cutoff >= 20.0 && s.cutoff <= 22000.0;
    }
    fn ak_bus_values(b: AkBus) -> Array<F32,7> {
        return array<Array<F32,7>>(b.gain,b.pan,b.cutoff,b.send,b.threshold,b.ratio,b.duck);
    }
    fn ak_bus_property(b: &mut AkBus, i: USize, v: F32) -> Unit {
        if i == 0 { b.gain = v; }
        if i == 1 { b.pan = v; }
        if i == 2 { b.cutoff = v; }
        if i == 3 { b.send = v; }
        if i == 4 { b.threshold = v; }
        if i == 5 { b.ratio = v; }
        if i == 6 { b.duck = v; }
    }
    fn ak_bus_valid(b: AkBus) -> Bool {
        let v: Array<F32,7> = ak_bus_values(b);
        for i in 0..7 { if !is_finite(v[i]) { return false; } }
        return b.flags <= 3 && b.gain >= 0.0 && b.gain <= 8.0 && abs(b.pan) <= 1.0 && b.cutoff >= 20.0 && b.cutoff <= 22000.0 &&
            b.send >= 0.0 && b.send <= 1.0 && b.threshold >= 0.001 && b.threshold <= 1.0 && b.ratio >= 1.0 && b.ratio <= 40.0 &&
            b.duck >= 0.0 && b.duck <= 1.0;
    }
    fn ak_sequence_valid(t: AkSequence) -> Bool {
        return t.duration >= 48 && t.duration <= 4147200000 && t.flags <= 3;
    }
    fn ak_lane_name(lane: U32) -> Utf8 {
        let names: Array<Utf8,17> = array<Array<Utf8,17>>("None","X","Y","Width","Height","Opacity","Value",
            "Radius","Font","Fill","Color","Gain","Pitch","Pan","Play","Stop","Event");
        return names[cast<USize>(lane)];
    }
    fn ak_curve_name(curve: U32) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Step","Linear","Smooth","In","Out","Smoother");
        return names[cast<USize>(curve)];
    }
    fn ak_key_valid(k: AkSequenceKey, t: AkSequence, widget: AkWidget, sound: Bool) -> Bool {
        let lane: U32 = k.lane; let v: F64 = k.value;
        if !is_finite(v) || lane == 0 || lane > 16 || k.curve > 5 || t.duration == 0 || k.tick > t.duration { return false; }
        if lane < 11 && widget.kind == 0 { return false; }
        if lane <= 4 && widget.kind == 1 { return false; }
        if lane <= 4 { return abs(v) <= 1000000.0; }
        if lane == 5 { return v >= 0.0 && v <= 1.0; }
        if lane == 6 { return v >= cast<F64>(widget.low) && v <= cast<F64>(widget.high); }
        if lane == 7 { return v >= 0.0 && v <= 1000000.0; }
        if lane == 8 { return v >= 1.0 && v <= 512.0; }
        if lane == 9 || lane == 10 || lane == 16 {
            return v >= 0.0 && v <= 4294967295.0 && v == floor(v) && (lane != 16 || k.curve == 0);
        }
        if !sound { return false; }
        if lane == 11 { return v >= 0.0 && v <= 8.0; }
        if lane == 12 { return v >= 0.125 && v <= 4.0; }
        if lane == 13 { return abs(v) <= 1.0; }
        return k.curve == 0 && v == 0.0;
    }

    fn ak_key_lower(keys: &Buffer<AkSequenceKey>, lane: U32, tick: U64) -> USize {
        let mut a: USize = 0; let mut b: USize = len(keys);
        while a < b {
            let m: USize = (a+b)/2;
            if keys[m].lane < lane || (keys[m].lane == lane && keys[m].tick < tick) { a = m+1; }
            else { b = m; }
        }
        return a;
    }
    fn ak_key_edit(keys: &mut Buffer<AkSequenceKey>, k: AkSequenceKey, remove: Bool) -> Bool {
        let i: USize = ak_key_lower(&*keys,k.lane,k.tick);
        let count: USize = len(&*keys);
        if i < count && keys[i].lane == k.lane && keys[i].tick == k.tick {
            if remove {
                for j in i+1..count { (*keys)[j-1] = keys[j]; }
                resize(keys,count-1);
            } else { (*keys)[i] = k; }
            return true;
        }
        if remove || count >= 65536 { return false; }
        push(keys,k);
        for j in 0..count-i { (*keys)[count-j] = keys[count-j-1]; }
        (*keys)[i] = k;
        return true;
    }
    fn ak_curve_value(curve: U32, t: F64) -> F64 {
        if curve == 0 { return 0.0; }
        if curve == 2 { return t*t*(3.0-2.0*t); }
        if curve == 3 { return t*t; }
        if curve == 4 { return t*(2.0-t); }
        if curve == 5 { return t*t*t*(t*(t*6.0-15.0)+10.0); }
        return t;
    }
    fn ak_key_sample(keys: &Buffer<AkSequenceKey>, lane: U32, tick: U64, base: F64) -> F64 {
        let i: USize = ak_key_lower(keys,lane,tick);
        if i < len(keys) && keys[i].lane == lane && keys[i].tick == tick { return keys[i].value; }
        if i == 0 || keys[i-1].lane != lane {
            if i < len(keys) && keys[i].lane == lane { return keys[i].value; }
            return base;
        }
        let a: AkSequenceKey = keys[i-1];
        if i == len(keys) || keys[i].lane != lane { return a.value; }
        let b: AkSequenceKey = keys[i];
        let t: F64 = ak_curve_value(a.curve,cast<F64>(tick-a.tick)/cast<F64>(b.tick-a.tick));
        if lane == 9 || lane == 10 {
            let mut color: U32 = 0;
            for j in 0..4 {
                let shift: U32 = cast<U32>(j*8);
                let x: F64 = cast<F64>((cast<U32>(a.value) >> shift) & 255);
                let y: F64 = cast<F64>((cast<U32>(b.value) >> shift) & 255);
                color = color | (cast<U32>(floor(x+(y-x)*t+0.5)) << shift);
            }
            return cast<F64>(color);
        }
        return a.value+(b.value-a.value)*t;
    }
    fn ak_widget_pose(keys: &Buffer<AkSequenceKey>, tick: U64, base: AkWidget) -> AkWidget {
        let mut u: AkWidget = base;
        if len(keys) == 0 || keys[0].lane > 10 { return u; }
        u.x = cast<F32>(ak_key_sample(keys,1,tick,cast<F64>(u.x)));
        u.y = cast<F32>(ak_key_sample(keys,2,tick,cast<F64>(u.y)));
        u.w = cast<F32>(ak_key_sample(keys,3,tick,cast<F64>(u.w)));
        u.h = cast<F32>(ak_key_sample(keys,4,tick,cast<F64>(u.h)));
        u.opacity = cast<F32>(ak_key_sample(keys,5,tick,cast<F64>(u.opacity)));
        u.value = cast<F32>(ak_key_sample(keys,6,tick,cast<F64>(u.value)));
        u.radius = cast<F32>(ak_key_sample(keys,7,tick,cast<F64>(u.radius)));
        u.size = cast<F32>(ak_key_sample(keys,8,tick,cast<F64>(u.size)));
        u.background = cast<U32>(ak_key_sample(keys,9,tick,cast<F64>(u.background)));
        u.foreground = cast<U32>(ak_key_sample(keys,10,tick,cast<F64>(u.foreground)));
        return u;
    }
}
