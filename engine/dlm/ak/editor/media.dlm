module ak.editor.media
import ak.editor.widgets
import ak.timeline

native {
    record AkMediaEditor repr(C) {
        panel: U32; bus: USize; lane: U32; curve: U32; tick: U64;
        drag: U32; gain: F32; hud: AkHud; originals: Buffer<AkWidget>;
        held: AkSequenceKey; anchor: I32; entity: AkEntityId; revision: U64;
    }

    fn ak_media_label(field_: USize) -> Utf8 {
        let audio: Array<Utf8,17> = array<Array<Utf8,17>>("Clip","Bus","Priority","Auto","Loop","Mute",
            "Gain","Pitch","Pan","Spatial","Near","Far","Rolloff","Doppler","Spread","Start","Cutoff");
        let bus: Array<Utf8,9> = array<Array<Utf8,9>>("Gain","Pan","Cutoff","Send","Threshold","Ratio","Duck","Mute","Solo");
        let keys: Array<Utf8,6> = array<Array<Utf8,6>>("Length","Auto","Loop","Time","Value","Curve");
        if field_ < 420 { return audio[field_-400]; }
        if field_ < 430 { return bus[field_-420]; }
        return keys[field_-430];
    }
    fn ak_media_bus(value: Slice<U8>) -> USize {
        for i in 0..6 { if ak_widget_match(value,ak_bus_name(i)) { return i; } }
        let n: AkTextNumber = ak_text_number(value,10);
        if n.valid && n.value < 6 { return cast<USize>(n.value); }
        return 6;
    }
    fn ak_media_curve(value: Slice<U8>) -> U32 {
        for i in 0..6 { if ak_widget_match(value,ak_curve_name(cast<U32>(i))) { return cast<U32>(i); } }
        return 6;
    }
    fn ak_media_time(value: F64) -> U64 {
        if !is_finite(value) || value < 0.0 || value > 86400.0 { return 4147200001; }
        return cast<U64>(floor(value*48000.0+0.5));
    }
    fn ak_media_flags(old: U32, bit: USize, value: Slice<U8>) -> U32 {
        let mask: U32 = U32(1) << cast<U32>(bit);
        if len(value) == 0 { return old ^ mask; }
        if ak_widget_match(value,"on") || ak_widget_match(value,"1") { return old | mask; }
        if ak_widget_match(value,"off") || ak_widget_match(value,"0") { return old & ~mask; }
        return 255;
    }
    fn ak_media_flag_text(flags: U32, bit: USize) -> Buffer<U8> {
        if ((flags >> cast<U32>(bit)) & 1) != 0 { return ak_text_copy(utf8_bytes("On")); }
        return ak_text_copy(utf8_bytes("Off"));
    }

    fn ak_media_attach(doc: &mut AkDocument, file: Slice<U8>) -> Bool {
        if !ak_asset_logical_path(file) || !ak_widget_utf8(file) || !ak_asset_has_extension(file,utf8_bytes(".wav")) {
            return ak_edit_fail(doc,"Choose a project WAV",file,0);
        }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
        let mut bank: AkWaveBank = zero<AkWaveBank>();
        if ak_wave_load(&mut bank,&mut source,file) == 0 { return ak_edit_fail(doc,"Cannot decode WAV",file,bank.status); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if ak_ecs_row(&next.scene.world,next.selected) == 0 {
            let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Audio Source"),0);
            next.selected = ak_ecs_create(&mut next.scene.world,move name);
            if next.selected.index == 0 { return false; }
        }
        let at: USize = cast<USize>(next.selected.index)-1;
        if len(&next.scene.world.entities[at].clip) == 0 { next.scene.world.entities[at].sound = ak_sound_default(); }
        if cast<F64>(next.scene.world.entities[at].sound.start)*cast<F64>(bank.clips[0].rate) >= cast<F64>(bank.clips[0].frames) {
            return ak_edit_fail(doc,"Clip shorter than Start",file,0);
        }
        next.scene.world.entities[at].clip = ak_text_copy(file);
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_media_default_key(e: &AkEntity, lane: U32, tick: U64) -> F64 {
        if lane == 5 && ak_sprite_opacity_track(e) { return ak_key_sample(&e.keys,5,tick,cast<F64>(e.sprite.opacity)); }
        let u: AkWidget = e.widget;
        let v: Array<F64,17> = array<Array<F64,17>>(0.0,cast<F64>(u.x),cast<F64>(u.y),cast<F64>(u.w),cast<F64>(u.h),
            cast<F64>(u.opacity),cast<F64>(u.value),cast<F64>(u.radius),cast<F64>(u.size),cast<F64>(u.background),
            cast<F64>(u.foreground),cast<F64>(e.sound.gain),cast<F64>(e.sound.pitch),cast<F64>(e.sound.pan),0.0,0.0,1.0);
        return ak_key_sample(&e.keys,lane,tick,v[cast<USize>(lane)]);
    }

    fn ak_media_text(doc: &AkDocument, view: &AkMediaEditor, f: USize, compact: Bool) -> Buffer<U8> {
        let world: &AkWorld = &doc.live.scene.world;
        if f == 430 { return ak_property_decimal(cast<F64>(world.sequence.duration)/48000.0,compact); }
        if f == 431 || f == 432 { return ak_media_flag_text(world.sequence.flags,f-431); }
        if f == 433 { return ak_property_decimal(cast<F64>(view.tick)/48000.0,compact); }
        if f == 435 { return ak_text_copy(utf8_bytes(ak_curve_name(view.curve))); }
        if f >= 420 && f <= 428 {
            let b: AkBus = ak_bus_resolve(world.buses[view.bus]);
            if f >= 427 { return ak_media_flag_text(b.flags,f-427); }
            let v: Array<F32,7> = ak_bus_values(b);
            return ak_property_decimal(cast<F64>(v[f-420]),compact);
        }
        if ak_ecs_row(world,doc.live.selected) == 0 { return buffer<U8>(0); }
        let e: &AkEntity = &world.entities[cast<USize>(doc.live.selected.index)-1];
        if f == 434 { return ak_property_decimal(ak_media_default_key(e,view.lane,view.tick),compact); }
        if f == 400 { return ak_edit_copy(&e.clip); }
        if f == 401 { return ak_text_copy(utf8_bytes(ak_bus_name(cast<USize>(e.sound.bus)))); }
        if f == 402 { return ak_property_decimal(cast<F64>(e.sound.priority),false); }
        if f <= 405 { return ak_media_flag_text(e.sound.flags,f-403); }
        let v: Array<F32,11> = ak_sound_values(e.sound);
        return ak_property_decimal(cast<F64>(v[f-406]),compact);
    }

    fn ak_media_key(doc: &mut AkDocument, view: &mut AkMediaEditor, k: AkSequenceKey, remove: Bool) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if next.scene.world.sequence.duration == 0 { next.scene.world.sequence = AkSequence(240000,1); }
        let at: USize = cast<USize>(next.selected.index)-1;
        if !remove && !ak_entity_key_valid(&next.scene.world.entities[at],k,next.scene.world.sequence) {
            let mut message: Utf8 = "Check key time, curve and value";
            if k.lane <= 10 && next.scene.world.entities[at].widget.kind == 0 { message = "Select a UI widget or use Sprite Opacity / Event"; }
            if k.lane == 5 && (k.value < 0.0 || k.value > 1.0) { message = "Opacity requires a value from 0 to 1"; }
            if k.lane >= 11 && k.lane <= 15 && len(&next.scene.world.entities[at].clip) == 0 { message = "Select an audio source with a project WAV"; }
            if k.lane == 16 { message = "Event requires Step and an unsigned integer"; }
            return ak_edit_fail(doc,message,utf8_bytes(ak_lane_name(k.lane)),0);
        }
        if !ak_key_edit(&mut next.scene.world.entities[at].keys,k,remove) { return ak_edit_fail(doc,"Invalid Timeline key or track",utf8_bytes(ak_lane_name(k.lane)),0); }
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        view.lane = k.lane; view.tick = k.tick; view.curve = k.curve; view.hud.invalid = true;
        return true;
    }

    fn ak_media_retime(doc: &mut AkDocument, view: &mut AkMediaEditor) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if doc.live.revision != view.revision || id.index != view.entity.index || id.generation != view.entity.generation ||
            ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        let mut key: AkSequenceKey = view.held;
        if view.tick == key.tick { return true; }
        let i: USize = ak_key_lower(&doc.live.scene.world.entities[at].keys,key.lane,view.tick);
        if i < len(&doc.live.scene.world.entities[at].keys) && doc.live.scene.world.entities[at].keys[i].lane == key.lane &&
            doc.live.scene.world.entities[at].keys[i].tick == view.tick {
            return ak_edit_fail(doc,"Key already exists at that time",utf8_bytes(""),0);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_key_edit(&mut next.scene.world.entities[at].keys,key,true) { return false; }
        key.tick = view.tick;
        if !ak_key_edit(&mut next.scene.world.entities[at].keys,key,false) { return false; }
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_media_set(doc: &mut AkDocument, view: &mut AkMediaEditor, f: USize, value: Slice<U8>) -> Bool {
        if f == 400 { return ak_media_attach(doc,value); }
        if f == 435 {
            let curve: U32 = ak_media_curve(value);
            if curve > 5 || (view.lane >= 14 && curve != 0) { return false; }
            view.curve = curve; return true;
        }
        let mut v: F64 = 0.0;
        if (f >= 406 && f <= 416) || (f >= 420 && f <= 426) || f == 430 || f == 433 || f == 434 {
            v = parse_decimal_f64(value);
            if !is_finite(v) || abs(v) > 4294967295.0 { return false; }
        }
        if f == 433 {
            if ak_media_time(v) > doc.live.scene.world.sequence.duration { return false; }
            view.tick = ak_media_time(v); view.hud.invalid = true;
            return true;
        }
        if f == 434 {
            let k: AkSequenceKey = AkSequenceKey(view.lane,view.tick,view.curve,v);
            return ak_media_key(doc,view,k,false);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if f >= 430 && f <= 432 {
            let mut t: AkSequence = next.scene.world.sequence;
            if t.duration == 0 { t = AkSequence(240000,1); }
            if f == 430 { t.duration = ak_media_time(v); }
            else { t.flags = ak_media_flags(t.flags,f-431,value); }
            if !ak_sequence_valid(t) { return false; }
            next.scene.world.sequence = t;
        } else if f >= 420 && f <= 428 {
            let mut b: AkBus = ak_bus_resolve(next.scene.world.buses[view.bus]);
            if f >= 427 { b.flags = ak_media_flags(b.flags,f-427,value); }
            else { ak_bus_property(&mut b,f-420,cast<F32>(v)); }
            if !ak_bus_valid(b) || (view.bus == 0 && (b.flags & 2) != 0) { return false; }
            next.scene.world.buses[view.bus] = b;
        } else {
            if ak_ecs_row(&next.scene.world,next.selected) == 0 { return false; }
            let e: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(next.selected.index)-1];
            if len(&e.clip) == 0 { return false; }
            if f == 417 {
                let first: USize = ak_key_lower(&e.keys,11,0);
                let last: USize = ak_key_lower(&e.keys,16,0);
                for i in last..len(&e.keys) { e.keys[first+(i-last)] = e.keys[i]; }
                let count: USize = len(&e.keys)-(last-first);
                resize(&mut e.keys,count);
                resize(&mut e.clip,0); e.sound = zero<AkSound>();

            }
            else if f == 401 { e.sound.bus = cast<U32>(ak_media_bus(value)); }
            else if f == 402 {
                let n: AkTextNumber = ak_text_number(value,10);
                if !n.valid || n.value > 255 { return false; }
                e.sound.priority = cast<U32>(n.value);
            } else if f <= 405 { e.sound.flags = ak_media_flags(e.sound.flags,f-403,value); }
            else { ak_sound_property(&mut e.sound,f-406,cast<F32>(v)); }
            if f != 417 && !ak_sound_valid(e.sound) { return false; }
            if f == 415 {
                let mut bank: AkWaveBank = zero<AkWaveBank>();
                let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
                if ak_wave_load(&mut bank,&mut source,slice(&e.clip,0,len(&e.clip))) == 0 ||
                    cast<F64>(e.sound.start)*cast<F64>(bank.clips[0].rate) >= cast<F64>(bank.clips[0].frames) { return false; }
            }
        }
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        if view.tick > doc.live.scene.world.sequence.duration { view.tick = doc.live.scene.world.sequence.duration; }
        view.hud.invalid = true;
        return true;
    }

    fn ak_media_command(doc: &mut AkDocument, view: &mut AkMediaEditor, command: Slice<U8>, arg: Slice<U8>) -> Bool {
        if ak_widget_match(command,"audio.add") { return ak_media_attach(doc,arg); }
        if ak_widget_match(command,"audio.remove") { return len(arg) == 0 && ak_media_set(doc,view,417,arg); }
        if ak_widget_match(command,"timeline.seek") { return ak_media_set(doc,view,433,arg); }
        if ak_widget_match(command,"timeline.length") { return ak_media_set(doc,view,430,arg); }
        if ak_widget_match(command,"timeline.loop") { return ak_media_set(doc,view,432,arg); }
        if ak_widget_match(command,"timeline.auto") { return ak_media_set(doc,view,431,arg); }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let first: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let item: Slice<U8> = slice(&arg,first.start,first.count);
        ak_scene_skip_space(arg,&mut cursor);
        if !cursor.valid { return false; }
        if ak_widget_match(command,"audio.set") {
            for i in 400..417 {
                if ak_widget_match(item,ak_media_label(i)) { return ak_media_set(doc,view,i,slice(&arg,cursor.next,len(arg)-cursor.next)); }
            }
            return false;
        }
        if ak_widget_match(command,"mixer.set") {
            let bus: USize = ak_media_bus(item);
            let name: AkSceneSpan = ak_scene_word(arg,&mut cursor);
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || bus >= 6 { return false; }
            for i in 420..429 {
                if ak_widget_match(slice(&arg,name.start,name.count),ak_media_label(i)) {
                    view.bus = bus;
                    return ak_media_set(doc,view,i,slice(&arg,cursor.next,len(arg)-cursor.next));
                }
            }
            return false;
        }
        let remove: Bool = ak_widget_match(command,"timeline.delete");
        if !remove && !ak_widget_match(command,"timeline.key") { return false; }
        let mut k: AkSequenceKey = zero<AkSequenceKey>();
        for i in 1..17 { if ak_widget_match(item,ak_lane_name(cast<U32>(i))) { k.lane = cast<U32>(i); } }
        if k.lane == 0 { return false; }
        k.tick = ak_media_time(ak_scene_f64(arg,&mut cursor));
        if !remove && k.lane != 14 && k.lane != 15 {
            k.value = ak_scene_f64(arg,&mut cursor);
            if k.lane < 14 { k.curve = 1; }
            ak_scene_skip_space(arg,&mut cursor);
            if cursor.next < len(arg) {
                let curve: AkSceneSpan = ak_scene_word(arg,&mut cursor);
                k.curve = ak_media_curve(slice(&arg,curve.start,curve.count));
            }
        }
        ak_scene_skip_space(arg,&mut cursor);
        return cursor.valid && cursor.next == len(arg) && ak_media_key(doc,view,k,remove);
    }
}
