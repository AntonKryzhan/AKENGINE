module game.bindings
import ak.geometry
import ak.text

native {
    record AkScript repr(C) {
        kind: U32; axis: AkVec3; speed: F32; range: F32; channel: U32; value: U32;
        progress: F64; flags: U32;
    }

    fn ak_script_name(kind: U32) -> Utf8 {
        let names: Array<Utf8,11> = array<Array<Utf8,11>>("none","spin","patrol","player","pickup",
            "gate","goal","hazard","follow","seek","checkpoint");
        if cast<USize>(kind) >= len(&names) { return ""; }
        return names[cast<USize>(kind)];
    }

    fn ak_script_kind(text: Slice<U8>) -> U32 {
        for i in 0..11 {
            if ak_text_equal(text,utf8_bytes(ak_script_name(cast<U32>(i)))) { return cast<U32>(i); }
        }
        return U32(4294967295);
    }

    fn ak_script_preset(kind: U32) -> AkScript {
        if kind == 0 { return zero<AkScript>(); }
        let mut s: AkScript = AkScript(kind,AkVec3(0.0,1.0,0.0),2.0,1.0,0,1,0.0,0);
        if kind == 1 { s.speed = 90.0; }
        if kind == 2 { s.axis = AkVec3(1.0,0.0,0.0); s.range = 4.0; }
        if kind == 3 { s.speed = 5.0; }
        if kind == 5 { s.range = 3.0; }
        if kind == 8 { s.axis = AkVec3(0.0,3.0,-6.0); s.speed = 9.0; }
        if kind == 9 { s.range = 0.75; }
        return s;
    }

    fn ak_script_valid(s: AkScript) -> Bool {
        if s.kind == 0 || s.kind > 10 || s.channel > 255 || s.value > 1000000000 ||
            !ak_geo_vec_finite(s.axis) || ak_geo_length_squared(s.axis) > 1.0e12 ||
            !is_finite(s.speed) || abs(s.speed) > 1000000.0 || (s.speed < 0.0 && s.kind != 1 && s.kind != 2) ||
            !is_finite(s.range) || s.range < 0.0001 || s.range > 1000000.0 ||
            !is_finite(s.progress) || s.progress < 0.0 || s.progress > 1.0 { return false; }
        if s.flags != 0 && (s.flags != 1 || (s.kind != 4 && s.kind != 6 && s.kind != 10)) { return false; }
        return true;
    }

    fn ak_script_visible(s: AkScript) -> Bool { return s.kind != 4 || s.flags == 0; }
}
