module ak.editor.weather
import ak.editor.land

native {
    fn ak_shot_available(doc: &AkDocument) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(id.index)-1];
        return (e.components & U32(5)) == U32(5) && e.ortho_height == 0.0;
    }

    fn ak_shot_value(doc: &AkDocument, key: USize) -> F32 {
        if key >= 8 || !ak_shot_available(doc) { return 0.0; }
        let s: AkShot = doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].shot;
        let values: Array<F32,8> = array<Array<F32,8>>(0.0,s.start,s.blend,cast<F32>(s.target.index),
            s.offset.x,s.offset.y,s.offset.z,s.orbit);
        if key == 0 && s.enabled { return 1.0; }
        return values[key];
    }

    fn ak_shot_edit(doc: &mut AkDocument, key: USize, value: F32) -> Bool {
        if !ak_shot_available(&*doc) || !is_finite(value) { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut s: AkShot = doc.live.scene.world.entities[slot].shot;
        s.enabled = true;
        if key == 0 { s.enabled = value > 0.0; }
        else if key == 1 { s.start = value; }
        else if key == 2 { s.blend = value; }
        else if key == 3 {
            if value < 0.0 || value > cast<F32>(len(&doc.live.scene.world.slots)) || floor(value) != value { return false; }
            let index: U32 = cast<U32>(value);
            s.target = zero<AkEntityId>();
            if index != 0 {
                s.target = AkEntityId(index,doc.live.scene.world.slots[cast<USize>(index)-1].generation);
                if index == doc.live.selected.index || ak_ecs_row(&doc.live.scene.world,s.target) == 0 {
                    return ak_edit_fail(doc,"Choose another live entity ID",utf8_bytes(""),0);
                }
            }
        }
        else if key == 4 { s.offset.x = value; }
        else if key == 5 { s.offset.y = value; }
        else if key == 6 { s.offset.z = value; }
        else if key == 7 { s.orbit = value; }
        else { return false; }
        if !ak_shot_valid(s) { return ak_edit_fail(doc,"Invalid camera rig value",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[slot].shot = s;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_shot_step(doc: &AkDocument, value: F32, forward: Bool) -> F32 {
        let id: USize = cast<USize>(value);
        let count: USize = len(&doc.live.scene.world.slots)+1;
        for i in 1..count {
            let mut j: USize = (id+i)%count;
            if !forward { j = (id+count-i)%count; }
            if j == 0 { return 0.0; }
            if j != cast<USize>(doc.live.selected.index) && doc.live.scene.world.slots[j-1].row != 0 { return cast<F32>(j); }
        }
        return 0.0;
    }

    fn ak_shot_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if !ak_shot_available(&*doc) { return false; }
        let mut s: AkShot = zero<AkShot>();
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let first: AkSceneSpan = ak_scene_word(input,&mut cursor);
        if !ak_scene_equals(input,first,utf8_bytes("off")) {
            cursor.next = 0;
            s.enabled = true;
            s.start = ak_scene_f32(input,&mut cursor);
            s.blend = ak_scene_f32(input,&mut cursor);
            let index: U32 = ak_scene_u32(input,&mut cursor);
            if index != 0 {
                if index == id.index || cast<USize>(index) > len(&doc.live.scene.world.slots) { return false; }
                s.target = AkEntityId(index,doc.live.scene.world.slots[cast<USize>(index)-1].generation);
                if ak_ecs_row(&doc.live.scene.world,s.target) == 0 { return false; }
            }
            s.offset = ak_scene_read_vec3(input,&mut cursor);
            s.orbit = ak_scene_f32(input,&mut cursor);
        }
        ak_scene_skip_space(input,&mut cursor);
        if !cursor.valid || cursor.next != len(input) || !ak_shot_valid(s) { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[cast<USize>(id.index)-1].shot = s;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_lut_parse(bytes: &Buffer<U8>, lut: &mut AkColorLut) -> Bool {
        let mut i: USize = 0;
        if len(bytes) >= 3 && bytes[0] == 239 && bytes[1] == 187 && bytes[2] == 191 { i = 3; }
        lut.high = AkVec3(1.0,1.0,1.0);
        let mut low: Bool = false;
        let mut high: Bool = false;
        while i < len(bytes) {
            let start: USize = i;
            while i < len(bytes) && bytes[i] != 10 && bytes[i] != 13 && bytes[i] != 35 { i = i+1; }
            let line: Slice<U8> = slice(bytes,start,i-start);
            while i < len(bytes) && bytes[i] != 10 && bytes[i] != 13 { i = i+1; }
            if i < len(bytes) { i = i+1; }
            let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
            ak_scene_skip_space(line,&mut cursor);
            if cursor.next == len(line) { continue; }
            let key: AkSceneSpan = ak_scene_word(line,&mut cursor);
            if ak_scene_equals(line,key,utf8_bytes("TITLE")) { continue; }
            if ak_scene_equals(line,key,utf8_bytes("LUT_3D_SIZE")) {
                if lut.edge != 0 { return false; }
                lut.edge = cast<USize>(ak_scene_u32(line,&mut cursor));
                if lut.edge < 2 || lut.edge > 33 { return false; }
            } else if ak_scene_equals(line,key,utf8_bytes("DOMAIN_MIN")) {
                if low || len(&lut.colors) != 0 { return false; }
                low = true; lut.low = ak_scene_read_vec3(line,&mut cursor);
            } else if ak_scene_equals(line,key,utf8_bytes("DOMAIN_MAX")) {
                if high || len(&lut.colors) != 0 { return false; }
                high = true; lut.high = ak_scene_read_vec3(line,&mut cursor);
            } else {
                if len(&lut.colors) >= lut.edge*lut.edge*lut.edge { return false; }
                cursor.next = 0;
                let rgb: AkVec3 = ak_scene_read_vec3(line,&mut cursor);
                push(&mut lut.colors,rgb);
            }
            ak_scene_skip_space(line,&mut cursor);
            if !cursor.valid || cursor.next != len(line) { return false; }
        }
        return ak_lut_valid(&*lut);
    }

    fn ak_lut_edit(doc: &mut AkDocument, path: Slice<U8>, clear: Bool) -> Bool {
        let mut lut: AkColorLut = zero<AkColorLut>();
        if !clear {
            let file: OsRead = os_file_read(path,8388608);
            if file.status != 0 || !ak_lut_parse(&file.bytes,&mut lut) {
                return ak_edit_fail(doc,"Cannot load 3D .cube LUT",path,file.status);
            }
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.lut = move lut;
        if !ak_post_valid(next.scene.world.post) { next.scene.world.post = ak_post_defaults(); }
        next.scene.world.post.film[5] = 0.0;
        if !clear { next.scene.world.post.enabled = true; next.scene.world.post.film[5] = 1.0; }
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_post_adjust(original: AkPost, key: USize, value: F32) -> AkPost {
        let mut p: AkPost = original;
        if !ak_post_valid(p) { p = ak_post_defaults(); }
        if key == 16 { p.enabled = value != 0.0; }
        else if key == 37 {
            if value != 0.0 { p.enabled = true; p.values[8] = 1.0; p.values[10] = 1.0; }
            else { p.values[8] = 0.0; p.values[10] = 0.0; p.akari[7] = 0.0; }
        }
        else if key >= 17 && key < 37 {
            p.enabled = true;
            if key == 20 && value > 0.0 && p.values[10] == 0.0 { p.values[10] = 1.0; }
            p.akari[key-17] = value;
        }
        else if key >= 38 && key < 54 { p.enabled = true; p.film[key-38] = value; }
        else if key == 62 {
            p.enabled = true;
            let defaults: AkPost = ak_post_defaults();
            for i in 0..7 { p.optics[i] = defaults.optics[i]; }
            p.optics[0] = value;
            if value == 1.0 {
                p.optics[2] = 2.0; p.optics[3] = 0.12; p.optics[5] = 0.32; p.optics[6] = 0.26;
            }
            if value == 2.0 {
                p.optics[4] = 0.86; p.optics[5] = 0.81; p.optics[6] = 0.68;
                p.values[15] = 4.0;
            }
            if p.values[15] == 0.0 { p.values[15] = 4.0; }
        }
        else if key >= 63 && key < 82 { p.enabled = true; p.optics[key-62] = value; }
        else if key == 82 || key == 83 {
            p.enabled = true;
            let defaults: AkPost = ak_post_defaults();
            if key == 82 {
                if value > 0.0 {
                    for i in 7..15 { p.optics[i] = defaults.optics[i]; }
                    p.optics[7] = 0.55; p.optics[11] = 0.32;
                } else { p.optics[7] = 0.0; p.optics[11] = 0.0; }
            } else if value > 0.0 {
                for i in 15..20 { p.optics[i] = defaults.optics[i]; }
                p.optics[15] = 0.65;
            } else { p.optics[15] = 0.0; }
        }
        else if key == 84 {
            p.autofocus = value == 1.0;
            if p.autofocus { p.enabled = true; }
        }
        else if key < 16 {
            if key == 15 && value == 0.0 { p.autofocus = false; }
            p.enabled = true; p.values[key] = value;
        }
        else { return original; }
        return p;
    }

    fn ak_post_edit(doc: &mut AkDocument, key: USize, value: F32) -> Bool {
        if !is_finite(value) || key > 84 || (key == 84 && value != 0.0 && value != 1.0) { return false; }
        if key >= 54 && key < 62 { return ak_shot_edit(doc,key-54,value); }
        let p: AkPost = ak_post_adjust(doc.live.scene.world.post,key,value);
        return ak_edit_post_commit(doc,p);
    }

    fn ak_post_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let cmd: AkSceneSpan = ak_scene_word(input,&mut cursor);
        let value: F32 = ak_scene_f32(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        if !cursor.valid || !is_finite(value) || cursor.next != len(input) { return false; }
        if ak_scene_equals(input,cmd,utf8_bytes("enabled")) { return ak_post_edit(doc,16,value); }
        if ak_scene_equals(input,cmd,utf8_bytes("autofocus")) { return ak_post_edit(doc,84,value); }
        if ak_scene_equals(input,cmd,utf8_bytes("akari")) { return ak_post_edit(doc,37,value); }
        if ak_scene_equals(input,cmd,utf8_bytes("fsr")) {
            if value < 0.0 || value > 5.0 || floor(value) != value { return false; }
            return ak_post_edit(doc,13,ak_fsr_value(cast<USize>(value)));
        }
        if ak_scene_equals(input,cmd,utf8_bytes("taa")) && (value < 0.0 || value > 0.97) { return false; }
        for i in 0..20 {
            if ak_scene_equals(input,cmd,utf8_bytes(ak_optic_key(i))) { return ak_post_edit(doc,62+i,value); }
            if ak_scene_equals(input,cmd,utf8_bytes(ak_akari_key(i))) { return ak_post_edit(doc,17+i,value); }
        }
        for i in 0..16 {
            if ak_scene_equals(input,cmd,utf8_bytes(ak_film_key(i))) { return ak_post_edit(doc,38+i,value); }
            if ak_scene_equals(input,cmd,utf8_bytes(ak_post_key(i))) { return ak_post_edit(doc,i,value); }
        }
        return false;
    }

    fn ak_weather_value(w: AkWeather, i: USize) -> F32 {
        if i >= 28 && i < 32 { return ak_leaf_light(w,i-28); }
        if i >= 13 && i < 27 { return w.volume.values[i-13]; }
        if i >= 11 { return 0.0; }
        let v: Array<F32,11> = array<Array<F32,11>>(w.hour,w.cycle,w.haze,w.clouds,w.wind,w.fog,w.falloff,w.floor_,w.level,w.waves,w.absorption);
        return v[i];
    }

    fn ak_weather_clock(w: AkWeather) -> AkGeoClock {
        if w.geo.values[3] != 0.0 { return w.geo; }
        let mut c: AkGeoClock = zero<AkGeoClock>();
        c.values = array<Array<F32,10>>(55.7558,37.6173,180.0,2026.0,6.0,21.0,12.0,0.0,0.0,0.0);
        if w.enabled {
            let sec: U32 = cast<U32>(floor(w.hour*3600.0+0.5))%86400;
            c.values[6] = cast<F32>(sec/3600);
            c.values[7] = cast<F32>((sec/60)%60);
            c.values[8] = cast<F32>(sec%60);
        }
        return c;
    }

    fn ak_weather_geo(doc: &mut AkDocument, key: USize, value: F32) -> Bool {
        let mut w: AkWeather = doc.live.scene.world.weather;
        if !ak_weather_valid(w) { w = ak_weather_default(); }
        let mut c: AkGeoClock = ak_weather_clock(w);
        if key == 10 { c.active = !c.active; }
        else if key < 10 {
            c.values[key] = value;
            if key == 3 || key == 4 {
                while c.values[5] > 28.0 && !ak_geo_clock_valid(c) { c.values[5] = c.values[5]-1.0; }
            }
            if key != 9 { c.active = true; }
        } else { return false; }
        if !ak_geo_clock_valid(c) { return ak_edit_fail(doc,"Check coordinates, UTC minutes, date (1901-2099) and time",utf8_bytes(""),0); }
        if c.active && !w.geo.active { w.cycle = 0.0; }
        w.geo = c; w.enabled = true;
        if c.active { w.hour = c.values[6]+c.values[7]/60.0+c.values[8]/3600.0; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather = w;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_adjust(original: AkWeather, key: USize, value: F32) -> AkWeather {
        let mut w: AkWeather = original;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); }
        if key == 11 { w.enabled = value != 0.0; }
        else {
            w.enabled = true;
            if key == 12 { w.water = value != 0.0; }
            else if key == 0 {
                w.hour = value;
                if w.geo.values[3] != 0.0 {
                    let sec: U32 = cast<U32>(floor(ak_math_clamp(value,0.0,24.0)*3600.0+0.5))%86400;
                    w.geo.values[6] = cast<F32>(sec/3600);
                    w.geo.values[7] = cast<F32>((sec/60)%60);
                    w.geo.values[8] = cast<F32>(sec%60);
                }
            }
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
            else if key >= 13 && key < 27 { w.volume.values[key-13] = value; }
            else if key >= 28 && key < 32 {
                if !w.leaf_custom { w.leaf = array<Array<F32,4>>(1.0,1.0,1.0,1.0); }
                w.leaf_custom = true;
                w.leaf[key-28] = value;
                w.leaf_custom = ak_leaf_custom(w);
            }
            else if key == 27 {
                w.volume.enabled = value != 0.0;
                if w.volume.enabled && w.fog == 0.0 { w.fog = 0.007; }
            }
            else { return original; }
        }
        return w;
    }

    fn ak_weather_edit(doc: &mut AkDocument, key: USize, value: F32) -> Bool {
        if key > 31 || !is_finite(value) || (key == 27 && value != 0.0 && value != 1.0) { return false; }
        let w: AkWeather = ak_weather_adjust(doc.live.scene.world.weather,key,value);
        if !ak_weather_valid(w) { return ak_edit_fail(doc,"Environment value out of range",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather = w;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_leaf_reset(doc: &mut AkDocument) -> Bool {
        if !ak_leaf_custom(doc.live.scene.world.weather) { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather.leaf_custom = false;
        next.scene.world.weather.leaf = zero<Array<F32,4>>();
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_rays(doc: &mut AkDocument, reset: Bool) -> Bool {
        let mut w: AkWeather = doc.live.scene.world.weather;
        if reset && !ak_volume_custom(w) { return true; }
        if !ak_weather_valid(w) { w = ak_weather_default(); }
        w.enabled = true;
        w.volume = ak_volume_defaults();
        if !reset {
            // Keep the author's time, sky colour and nonzero fog density.
            if w.fog == 0.0 { w.fog = 0.007; }
            w.volume.values[0] = 0.85; w.volume.values[1] = 1.45; w.volume.values[3] = 0.76;
            w.volume.values[7] = 0.94; w.volume.values[8] = 0.81;
            w.volume.values[10] = 240.0; w.volume.values[11] = 3.0; w.volume.values[12] = 0.65;
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather = w;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_sea(doc: &mut AkDocument, preset: USize) -> Bool {
        let mut w: AkWeather = doc.live.scene.world.weather;
        if preset > 2 { return false; }
        if !ak_weather_valid(w) { w = ak_weather_default(); }
        w.enabled = true; w.water = true;
        if preset == 0 {
            w.waves = 0.045; w.wind = 0.9; w.clouds = 0.23; w.absorption = 0.21; w.haze = 0.65; w.fog = 0.0015;
        } else if preset == 1 {
            w.waves = 0.16; w.wind = 4.2; w.clouds = 0.43; w.absorption = 0.38; w.haze = 1.1; w.fog = 0.003;
        } else {
            w.waves = 0.53; w.wind = 12.5; w.clouds = 0.77; w.absorption = 0.61; w.haze = 2.4; w.fog = 0.009;
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.weather = w;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_weather_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let cmd: AkSceneSpan = ak_scene_word(input,&mut cursor);
        if ak_text_equal(input,utf8_bytes("sea calm")) { return ak_weather_sea(doc,0); }
        if ak_text_equal(input,utf8_bytes("sea swell")) { return ak_weather_sea(doc,1); }
        if ak_text_equal(input,utf8_bytes("sea gale")) { return ak_weather_sea(doc,2); }
        if ak_text_equal(input,utf8_bytes("rays god")) { return ak_weather_rays(doc,false); }
        if ak_text_equal(input,utf8_bytes("rays reset")) { return ak_weather_rays(doc,true); }
        if ak_text_equal(input,utf8_bytes("treegen reset")) { return ak_weather_leaf_reset(doc); }
        let names: Array<Utf8,32> = array<Array<Utf8,32>>("hour","cycle","haze","clouds","wind","fog","falloff","floor",
            "level","waves","absorption","sky","water","scattering","sun_gain","local_gain","sun_g","local_g","shadow_weight",
            "ray_red","ray_green","ray_blue","ray_start","ray_end","ray_fade","cloud_shadow","volume_slices","volumetric",
            "transmission","canopy_ao","bounce","bark_lift");
        let value: F32 = ak_scene_f32(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        if !cursor.valid || cursor.next != len(input) { return false; }
        for i in 0..32 {
            if ak_scene_equals(input,cmd,utf8_bytes(names[i])) { return ak_weather_edit(doc,i,value); }
        }
        return false;
    }
}
