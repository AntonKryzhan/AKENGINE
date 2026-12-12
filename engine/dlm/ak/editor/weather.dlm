module ak.editor.weather
import ak.editor.land

native {
    fn ak_weather_value(w: AkWeather, i: USize) -> F32 {
        let v: Array<F32,11> = array<Array<F32,11>>(w.hour,w.cycle,w.haze,w.clouds,w.wind,w.fog,w.falloff,w.floor_,w.level,w.waves,w.absorption);
        return v[i];
    }

    fn ak_weather_edit(doc: &mut AkDocument, key: USize, value: F32) -> Bool {
        if !is_finite(value) { return false; }
        let mut w: AkWeather = doc.live.scene.world.weather;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); }
        if key == 11 { w.enabled = value != 0.0; }
        else {
            w.enabled = true;
            if key == 12 { w.water = value != 0.0; }
            else if key == 0 { w.hour = value; }
            else if key == 1 { w.cycle = value; }
            else if key == 2 { w.haze = value; }
            else if key == 3 { w.clouds = value; }
            else if key == 4 { w.wind = value; }
            else if key == 5 { w.fog = value; }
            else if key == 6 { w.falloff = value; }
            else if key == 7 { w.floor_ = value; }
            else if key == 8 { w.level = value; }
            else if key == 9 { w.waves = value; }
            else if key == 10 { w.absorption = value; }
            else { return false; }
        }
        if !ak_weather_valid(w) { return ak_edit_fail(doc,"Environment value out of range",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather = w;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let cmd: AkSceneSpan = ak_scene_word(input,&mut cursor);
        let names: Array<Utf8,13> = array<Array<Utf8,13>>("hour","cycle","haze","clouds","wind","fog","falloff","floor",
            "level","waves","absorption","sky","water");
        let value: F32 = ak_scene_f32(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        if !cursor.valid || cursor.next != len(input) { return false; }
        for i in 0..13 {
            if ak_scene_equals(input,cmd,utf8_bytes(names[i])) { return ak_weather_edit(doc,i,value); }
        }
        return false;
    }
}
