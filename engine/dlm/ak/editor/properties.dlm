module ak.editor.properties
import ak.editor.document

native {
    fn ak_edit_state_name(state: U32) -> Utf8 {
        if state == 1 { return "walk"; }
        if state == 2 { return "run"; }
        if state == 3 { return "jump"; }
        if state == 4 { return "fall"; }
        return "idle";
    }

    fn ak_edit_anim_name(mode: U32) -> Utf8 {
        if mode == 1 { return "loop"; }
        if mode == 2 { return "once"; }
        if mode == 3 { return "pingpong"; }
        if mode == 4 { return "bind"; }
        return "auto";
    }

    fn ak_edit_mesh(doc: &AkDocument, slot: USize) -> USize {
        if slot >= len(&doc.library.bindings) { return 0; }
        let index: USize = doc.library.bindings[slot].mesh;
        if index >= len(&doc.library.meshes) { return 0; }
        return index;
    }

    fn ak_edit_emitter_name(mode: U32) -> Utf8 {
        if mode == 1 { return "stream"; }
        if mode == 2 { return "burst"; }
        if mode == 3 { return "repeat"; }
        return "off";
    }

    fn ak_region_name(kind: U32, display: Bool) -> Utf8 {
        if kind == 0 || kind > 4 { return ""; }
        if display {
            let names: Array<Utf8,4> = array<Array<Utf8,4>>("Streaming","Simulation","Stream + Sim","Always tick");
            return names[cast<USize>(kind)-1];
        }
        let keys: Array<Utf8,4> = array<Array<Utf8,4>>("stream","sim","both","always");
        return keys[cast<USize>(kind)-1];
    }

    fn ak_region_value(r: AkRegionSource, f: USize) -> F64 {
        if f == 821 { return cast<F64>(r.active); }
        if f == 822 { return cast<F64>(r.preload); }
        if f == 823 { return cast<F64>(r.retain); }
        if f == 824 { return cast<F64>(r.radius); }
        if f == 825 { return cast<F64>(r.margin); }
        return cast<F64>(r.priority);
    }

    fn ak_region_read_field(r: &mut AkRegionSource, f: USize, text: Slice<U8>) -> Bool {
        if f == 820 {
            for i in 1..5 {
                if ak_text_equal(text,utf8_bytes(ak_region_name(cast<U32>(i),false))) {
                    r.mode = (r.mode & U32(8)) | cast<U32>(i);
                    return true;
                }
            }
            return false;
        }
        if f == 824 || f == 825 {
            let value: F32 = parse_decimal_f32(text);
            if !is_finite(value) { return false; }
            if f == 824 { r.radius = value; }
            else { r.margin = value; }
            return true;
        }
        let n: AkTextNumber = ak_text_number(text,10);
        if !n.valid || n.value > 255 { return false; }
        if f == 821 { r.active = cast<U32>(n.value); }
        else if f == 822 { r.preload = cast<U32>(n.value); }
        else if f == 823 { r.retain = cast<U32>(n.value); }
        else if f == 826 { r.priority = cast<U32>(n.value); }
        else { return false; }
        return true;
    }

    fn ak_edit_region(doc: &mut AkDocument, r: AkRegionSource) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let slot: USize = cast<USize>(id.index)-1;
        if (doc.live.scene.world.entities[slot].components & U32(1)) == 0 || doc.live.scene.world.entities[slot].family.detail != 0 {
            return ak_edit_fail(doc,"World Region requires a transform outside terrain detail",utf8_bytes(""),0);
        }
        let old: AkRegionSource = doc.live.scene.world.entities[slot].region;
        if (r.mode & U32(3)) != 0 && doc.live.scene.world.entities[slot].life.profile.capacity != 0 {
            return ak_edit_fail(doc,"Pool templates support Always tick only",utf8_bytes(""),0);
        }
        if r.mode != 0 && !ak_region_valid(r) {
            return ak_edit_fail(doc,"World Region: 0 <= active <= preload <= retain <= 16, radius 1..1000000, margin 0..100000, priority 0..255",utf8_bytes(""),0);
        }
        if r.mode > 0 && r.mode < 4 && (old.mode == 0 || old.mode >= 4) && len(&doc.live.scene.world.regions) >= 32 {
            return ak_edit_fail(doc,"World Region limit: 32 enabled anchors",utf8_bytes(""),0);
        }
        if r.mode == old.mode && r.active == old.active && r.preload == old.preload && r.retain == old.retain &&
            r.radius == old.radius && r.margin == old.margin && r.priority == old.priority { return true; }
        let mut next: AkEditState = ak_edit_fork(&doc.live,true);
        next.scene.world.entities[slot].region = r;
        return ak_edit_apply_mode(doc,move next,false,false,true);
    }

    fn ak_region_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut r: AkRegionSource = doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].region;
        let mut c: AkSceneCursor = AkSceneCursor(0,true);
        let token: AkSceneSpan = ak_scene_word(input,&mut c);
        ak_scene_skip_space(input,&mut c);
        let remove: Bool = ak_scene_equals(input,token,utf8_bytes("remove"));
        let enabled: Bool = ak_scene_equals(input,token,utf8_bytes("on"));
        if remove || enabled || ak_scene_equals(input,token,utf8_bytes("off")) {
            if r.mode == 0 || c.next != len(input) { return false; }
            if remove { r = zero<AkRegionSource>(); }
            else if enabled { r.mode = r.mode & ~U32(8); }
            else { r.mode = r.mode | U32(8); }
            return ak_edit_region(doc,r);
        }
        if r.mode == 0 { r = ak_region_default(3); }
        if !ak_region_read_field(&mut r,820,slice(&input,token.start,token.count)) {
            return ak_edit_fail(doc,"Expected region stream|sim|both|always [active preload retain radius margin priority] or on|off|remove",input,0);
        }
        if c.next < len(input) {
            for f in 821..827 {
                let value: AkSceneSpan = ak_scene_word(input,&mut c);
                if value.count == 0 || !ak_region_read_field(&mut r,f,slice(&input,value.start,value.count)) {
                    return ak_edit_fail(doc,"Invalid or missing value for",utf8_bytes(ak_property_key(f)),0);
                }
            }
            ak_scene_skip_space(input,&mut c);
            if c.next != len(input) { return false; }
        }
        return ak_edit_region(doc,r);
    }

    fn ak_property_label(field_: USize) -> Utf8 {
        if field_ >= 820 && field_ <= 826 {
            let names: Array<Utf8,7> = array<Array<Utf8,7>>("Mode","Active cells","Preload cells","Retain cells","Sim radius (m)","Margin (m)","Priority");
            return names[field_-820];
        }
        if field_ >= 147 && field_ <= 153 {
            let names: Array<Utf8,7> = array<Array<Utf8,7>>("Normal scale","Occlusion","Base color map","Normal map","Rough / metal","Occlusion map",
                "Emission map");
            return names[field_-147];
        }
        if field_ >= 130 && field_ <= 131 {
            let names: Array<Utf8,2> = array<Array<Utf8,2>>("Morph ID","Weight");
            return names[field_-130];
        }
        if field_ >= 112 && field_ <= 129 {
            let names: Array<Utf8,18> = array<Array<Utf8,18>>("Animator","State","Idle clip","Walk clip","Run clip","Jump clip",
                "Fall clip","Run m/s","Fade s","Mix","IK tip","Target X",
                "Target Y","Target Z","Pole X","Pole Y","Pole Z","IK weight");
            return names[field_-112];
        }
        if field_ >= 81 && field_ <= 111 {
            let names: Array<Utf8,31> = array<Array<Utf8,31>>("Particles","Seed","Rate/count","Life s","Delay s",
                "Speed","Cone deg","Drag","Accel X","Accel Y","Accel Z","Start size","End size","Spin deg/s",
                "Start R","Start G","Start B","End R","End G","End B","Alpha","Surface","Base R","Base G","Base B",
                "Roughness","Metallic","Emit R","Emit G","Emit B","Opacity");
            return names[field_-81];
        }
        if field_ >= 77 && field_ <= 80 {
            let names: Array<Utf8,4> = array<Array<Utf8,4>>("Playback","Clip","Rate","Offset s");
            return names[field_-77];
        }
        if field_ >= 69 && field_ <= 76 {
            let names: Array<Utf8,8> = array<Array<Utf8,8>>("Script","Axis X","Axis Y","Axis Z","Speed","Range","Channel","Points");
            return names[field_-69];
        }
        if field_ >= 49 && field_ <= 66 {
            let canvas: Array<Utf8,18> = array<Array<Utf8,18>>("Texture","Layer","Pivot X","Pivot Y","Tint R","Tint G",
                "Tint B","Opacity","Columns","Rows","First frame","Frames","FPS","Loop","Flip X","Flip Y","Move speed","View height");
            return canvas[field_-49];
        }
        let labels: Array<Utf8,34> = array<Array<Utf8,34>>("","Name","Local X","Local Y","Local Z","Pitch","Yaw","Roll",
            "Scale X","Scale Y","Scale Z","Cell X","Cell Y","Cell Z","FOV","Near","Far","Primary","Light type",
            "Intensity","Red","Green","Blue","Range","Inner cone","Outer cone","Mesh","Material",
            "Min X","Min Y","Min Z","Max X","Max Y","Max Z");
        return labels[field_];
    }

    fn ak_property_key(field_: USize) -> Utf8 {
        if field_ >= 820 && field_ <= 826 {
            let names: Array<Utf8,7> = array<Array<Utf8,7>>("region.mode","region.active","region.preload","region.retain","region.radius","region.margin","region.priority");
            return names[field_-820];
        }
        if field_ >= 147 && field_ <= 153 {
            let names: Array<Utf8,7> = array<Array<Utf8,7>>("surface.normal_scale","surface.occlusion","map.base","map.normal","map.mr","map.ao",
                "map.emit");
            return names[field_-147];
        }
        if field_ >= 130 && field_ <= 131 {
            let names: Array<Utf8,2> = array<Array<Utf8,2>>("morph.index","morph.weight");
            return names[field_-130];
        }
        if field_ >= 112 && field_ <= 129 {
            let names: Array<Utf8,18> = array<Array<Utf8,18>>("animator","anim.state","anim.idle","anim.walk","anim.run","anim.jump",
                "anim.fall","anim.threshold","anim.fade","anim.mix","ik.tip","ik.x",
                "ik.y","ik.z","ik.pole_x","ik.pole_y","ik.pole_z","ik.weight");
            return names[field_-112];
        }
        if field_ >= 81 && field_ <= 111 {
            let names: Array<Utf8,31> = array<Array<Utf8,31>>("emitter","fx.seed","fx.rate","fx.life","fx.delay",
                "fx.speed","fx.spread","fx.drag","fx.ax","fx.ay","fx.az","fx.size","fx.end_size","fx.spin",
                "fx.r","fx.g","fx.b","fx.end_r","fx.end_g","fx.end_b","fx.alpha","surface","surface.r","surface.g",
                "surface.b","surface.roughness","surface.metallic","surface.emit_r","surface.emit_g","surface.emit_b","surface.opacity");
            return names[field_-81];
        }
        if field_ >= 77 && field_ <= 80 {
            let names: Array<Utf8,4> = array<Array<Utf8,4>>("anim.mode","anim.clip","anim.speed","anim.start");
            return names[field_-77];
        }
        if field_ >= 69 && field_ <= 76 {
            let names: Array<Utf8,8> = array<Array<Utf8,8>>("script","script.x","script.y","script.z","script.speed",
                "script.range","script.channel","script.value");
            return names[field_-69];
        }
        if field_ >= 49 && field_ <= 66 {
            let canvas: Array<Utf8,18> = array<Array<Utf8,18>>("sprite.texture","sprite.layer","sprite.pivot.x","sprite.pivot.y",
                "sprite.r","sprite.g","sprite.b","sprite.opacity","sprite.columns","sprite.rows","sprite.first","sprite.frames",
                "sprite.fps","sprite.loop","sprite.flip.x","sprite.flip.y","sprite.speed","camera.height");
            return canvas[field_-49];
        }
        let keys: Array<Utf8,34> = array<Array<Utf8,34>>("","name","position.x","position.y","position.z",
            "rotation.x","rotation.y","rotation.z","scale.x","scale.y","scale.z","cell.x","cell.y","cell.z",
            "camera.fov","camera.near","camera.far","camera.primary","light.type","light.intensity",
            "light.r","light.g","light.b","light.range","light.inner","light.outer","mesh","material",
            "bounds.min.x","bounds.min.y","bounds.min.z","bounds.max.x","bounds.max.y","bounds.max.z");
        return keys[field_];
    }

    fn ak_property_present(entity: &AkEntity, field_: USize) -> Bool {
        if field_ >= 820 && field_ <= 826 { return entity.region.mode != 0; }
        if field_ >= 149 && field_ <= 153 { return (entity.components & U32(80)) == 16; }
        if field_ == 147 || field_ == 148 { return entity.surface.enabled; }
        if field_ == 130 || field_ == 131 { return (entity.components & U32(80)) == 16; }
        if field_ == 112 || field_ == 122 { return (entity.components & U32(80)) == 16; }
        if field_ >= 113 && field_ <= 121 { return entity.playback.motion.driver != 0; }
        if field_ >= 123 && field_ <= 129 { return entity.playback.ik.tip != 0; }
        if field_ == 81 { return (entity.components & U32(16)) != 0; }
        if field_ >= 82 && field_ <= 101 { return entity.emitter.mode != 0; }
        if field_ == 102 { return (entity.components & U32(80)) == 16; }
        if field_ >= 103 && field_ <= 111 { return entity.surface.enabled; }
        if field_ >= 77 && field_ <= 80 { return (entity.components & U32(16)) != 0; }
        if field_ == 69 { return (entity.components & U32(1)) != 0; }
        if field_ >= 70 && field_ <= 76 {
            let k: U32 = entity.script.kind;
            if k == 0 { return false; }
            if field_ <= 72 { return k == 1 || k == 2 || k == 5 || k == 8; }
            if field_ == 73 { return k <= 3 || k == 5 || k == 8 || k == 9; }
            if field_ == 74 { return k == 2 || (k >= 4 && k <= 7) || k == 9 || k == 10; }
            if field_ == 75 { return k >= 3; }
            return k >= 4 && k <= 6;
        }
        if field_ == 66 { return (entity.components & 4) != 0; }
        if field_ >= 49 && field_ <= 65 { return (entity.components & U32(64)) != 0; }
        if field_ == 0 || field_ >= 34 { return false; }
        if (entity.components & U32(64)) != 0 && field_ >= 26 { return false; }
        if field_ == 1 { return true; }
        if field_ <= 13 { return (entity.components & 1) != 0; }
        if field_ <= 17 { return (entity.components & 4) != 0; }
        if field_ <= 25 { return (entity.components & 8) != 0; }
        if field_ <= 27 { return (entity.components & 16) != 0; }
        return (entity.components & 32) != 0;
    }

    fn ak_edit_axis(v: AkVec3, index: USize) -> F32 {
        if index == 0 { return v.x; }
        if index == 1 { return v.y; }
        return v.z;
    }

    fn ak_edit_set_axis(v: &mut AkVec3, index: USize, value: F32) -> Unit {
        if index == 0 { v.x = value; }
        else if index == 1 { v.y = value; }
        else { v.z = value; }
    }

    fn ak_property_real(entity: &AkEntity, field_: USize) -> F64 {
        if field_ == 147 { return cast<F64>(entity.surface.normal_scale); }
        if field_ == 148 { return cast<F64>(entity.surface.occlusion); }
        if field_ >= 114 && field_ <= 118 { return cast<F64>(entity.playback.motion.clips[field_-114]); }
        if field_ == 119 { return cast<F64>(entity.playback.motion.run); }
        if field_ == 120 { return cast<F64>(entity.playback.motion.fade); }
        if field_ == 121 { return cast<F64>(entity.playback.motion.mix); }
        if field_ >= 123 && field_ <= 125 { return cast<F64>(ak_edit_axis(entity.playback.ik.target,field_-123)); }
        if field_ >= 126 && field_ <= 128 { return cast<F64>(ak_edit_axis(entity.playback.ik.pole,field_-126)); }
        if field_ == 129 { return cast<F64>(entity.playback.ik.weight); }
        if field_ >= 83 && field_ <= 101 {
            let e: AkEmitter = entity.emitter;
            if field_ == 83 { return cast<F64>(e.rate); }
            if field_ == 84 { return cast<F64>(e.lifetime); }
            if field_ == 85 { return cast<F64>(e.delay); }
            if field_ == 86 { return cast<F64>(e.speed); }
            if field_ == 87 { return cast<F64>(e.spread); }
            if field_ == 88 { return cast<F64>(e.drag); }
            if field_ <= 91 { return cast<F64>(ak_edit_axis(e.acceleration,field_-89)); }
            if field_ == 92 { return cast<F64>(e.size); }
            if field_ == 93 { return cast<F64>(e.end_size); }
            if field_ == 94 { return cast<F64>(e.spin); }
            if field_ <= 97 { return cast<F64>(ak_edit_axis(e.color,field_-95)); }
            if field_ <= 100 { return cast<F64>(ak_edit_axis(e.end_color,field_-98)); }
            return cast<F64>(e.opacity);
        }
        if field_ >= 103 && field_ <= 111 {
            let m: AkSurfaceEdit = entity.surface;
            if field_ <= 105 { return cast<F64>(ak_edit_axis(m.color,field_-103)); }
            if field_ == 106 { return cast<F64>(m.roughness); }
            if field_ == 107 { return cast<F64>(m.metallic); }
            if field_ <= 110 { return cast<F64>(ak_edit_axis(m.emission,field_-108)); }
            return cast<F64>(m.opacity);
        }
        let point: AkWorldPosition = ak_ecs_position(entity);
        if field_ >= 70 && field_ <= 72 { return cast<F64>(ak_edit_axis(entity.script.axis,field_-70)); }
        if field_ == 78 { return cast<F64>(entity.playback.clip); }
        if field_ == 79 {
            if entity.playback.mode == 0 { return 1.0; }
            return cast<F64>(entity.playback.rate);
        }
        if field_ == 80 { return cast<F64>(entity.playback.start); }
        if field_ == 73 { return cast<F64>(entity.script.speed); }
        if field_ == 74 { return cast<F64>(entity.script.range); }
        if field_ == 75 { return cast<F64>(entity.script.channel); }
        if field_ == 76 { return cast<F64>(entity.script.value); }
        if field_ == 66 { return cast<F64>(entity.ortho_height); }
        if field_ >= 50 && field_ <= 65 {
            let s: AkSprite = entity.sprite;
            if field_ == 50 { return cast<F64>(s.layer); }
            if field_ == 51 { return cast<F64>(s.pivot_x); }
            if field_ == 52 { return cast<F64>(s.pivot_y); }
            if field_ <= 55 { return cast<F64>(ak_edit_axis(s.tint,field_-53)); }
            if field_ == 56 { return cast<F64>(s.opacity); }
            if field_ == 57 { return cast<F64>(s.columns); }
            if field_ == 58 { return cast<F64>(s.rows); }
            if field_ == 59 { return cast<F64>(s.first); }
            if field_ == 60 { return cast<F64>(s.frames); }
            if field_ == 61 { return cast<F64>(s.fps); }
            if field_ == 65 { return cast<F64>(s.speed); }
            return cast<F64>((s.flags >> cast<U32>(field_-62)) & U32(1));
        }
        if field_ == 2 { return point.x; }
        if field_ == 3 { return point.y; }
        if field_ == 4 { return point.z; }
        if field_ >= 5 && field_ <= 7 { return cast<F64>(ak_edit_axis(entity.transform.value.rotation,field_-5)); }
        if field_ >= 8 && field_ <= 10 { return cast<F64>(ak_edit_axis(entity.transform.value.scale,field_-8)); }
        if field_ == 14 { return cast<F64>(entity.camera.fov); }
        if field_ == 15 { return cast<F64>(entity.camera.near); }
        if field_ == 16 { return cast<F64>(entity.camera.far); }
        if field_ == 19 { return cast<F64>(entity.light.intensity); }
        if field_ >= 20 && field_ <= 22 { return cast<F64>(ak_edit_axis(entity.light.color,field_-20)); }
        if field_ == 23 { return cast<F64>(entity.light.range); }
        if field_ == 24 { return cast<F64>(entity.light.inner); }
        if field_ == 25 { return cast<F64>(entity.light.outer); }
        if field_ >= 28 && field_ <= 30 { return cast<F64>(ak_edit_axis(entity.bounds.local.minimum,field_-28)); }
        if field_ >= 31 && field_ <= 33 { return cast<F64>(ak_edit_axis(entity.bounds.local.maximum,field_-31)); }
        return 0.0;
    }

    fn ak_property_light(kind: U32) -> Utf8 {
        if kind == 1 { return "point"; }
        if kind == 2 { return "spot"; }
        return "directional";
    }

    fn ak_property_decimal(value: F64, compact: Bool) -> Buffer<U8> {
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if compact && abs(value) < 10000000.0 && abs(value) >= 0.0001 {
            let digits: U64 = cast<U64>(floor(abs(value)*10000.0+0.5));
            if value < 0.0 { push(&mut bytes,U8(45)); }
            ak_text_unsigned(&mut bytes,digits/10000);
            let mut fraction: U64 = digits%10000;
            if fraction > 0 { push(&mut bytes,U8(46)); }
            let mut divisor: U64 = 1000;
            while fraction != 0 {
                push(&mut bytes,cast<U8>(fraction/divisor)+48);
                fraction = fraction%divisor;
                divisor = divisor/10;
            }
        } else { os_append_decimal(&mut bytes,value); }
        return move bytes;
    }

    fn ak_property_text(entity: &AkEntity, field_: USize, compact: Bool) -> Buffer<U8> {
        if field_ == 820 { return ak_text_copy(utf8_bytes(ak_region_name(entity.region.mode & ~U32(8),compact))); }
        if field_ >= 821 && field_ <= 826 { return ak_property_decimal(ak_region_value(entity.region,field_),compact); }
        if field_ >= 149 && field_ <= 153 {
            let i: USize = field_-149;
            if i >= len(&entity.maps) || len(&entity.maps[i].path) == 0 { return ak_text_copy(utf8_bytes("-")); }
            return ak_edit_copy(&entity.maps[i].path);
        }
        if field_ == 130 || field_ == 131 {
            let edit: AkMorphEdit = entity.playback.morph;
            let mut id: U32 = edit.selected;
            if id == 0 { id = 1; }
            if field_ == 130 { return ak_property_decimal(cast<F64>(id-1),true); }
            let i: USize = ak_morph_slot(edit,id);
            if i == 8 { return ak_text_copy(utf8_bytes("auto")); }
            return ak_property_decimal(cast<F64>(edit.slots[i].value),compact);
        }
        if field_ == 112 {
            if entity.playback.motion.driver == 1 { return ak_text_copy(utf8_bytes("manual")); }
            if entity.playback.motion.driver == 2 { return ak_text_copy(utf8_bytes("locomotion")); }
            return ak_text_copy(utf8_bytes("off"));
        }
        if field_ == 113 { return ak_text_copy(utf8_bytes(ak_edit_state_name(entity.playback.motion.state))); }
        if field_ == 122 {
            if entity.playback.ik.tip == 0 { return ak_text_copy(utf8_bytes("off")); }
            return ak_property_decimal(cast<F64>(entity.playback.ik.tip-1),true);
        }
        if field_ == 81 { return ak_text_copy(utf8_bytes(ak_edit_emitter_name(entity.emitter.mode))); }
        if field_ == 82 {
            let mut seed: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut seed,cast<U64>(entity.emitter.seed));
            return move seed;
        }
        if field_ == 102 {
            if entity.surface.enabled { return ak_text_copy(utf8_bytes("custom")); }
            return ak_text_copy(utf8_bytes("asset"));
        }
        if field_ == 77 { return ak_text_copy(utf8_bytes(ak_edit_anim_name(entity.playback.mode))); }
        if field_ == 69 { return ak_text_copy(utf8_bytes(ak_script_name(entity.script.kind))); }
        if field_ == 1 { return ak_edit_copy(&entity.name); }
        if field_ == 26 { return ak_edit_copy(&entity.mesh.mesh); }
        if field_ == 27 || field_ == 49 { return ak_edit_copy(&entity.mesh.material); }
        if field_ == 17 {
            if entity.camera.primary { return ak_text_copy(utf8_bytes("1")); }
            return ak_text_copy(utf8_bytes("0"));
        }
        if field_ == 18 { return ak_text_copy(utf8_bytes(ak_property_light(entity.light.kind))); }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if field_ >= 11 && field_ <= 13 {
            let cell: AkWorldCell = ak_ecs_position(entity).cell;
            if field_ == 11 { ak_text_signed(&mut bytes,cell.x); }
            else if field_ == 12 { ak_text_signed(&mut bytes,cell.y); }
            else { ak_text_signed(&mut bytes,cell.z); }
        } else {
            return ak_property_decimal(ak_property_real(entity,field_),compact);
        }
        return move bytes;
    }

    fn ak_edit_position_valid(point: AkWorldPosition) -> Bool {
        return ak_world_is_finite(point) && point.x >= -512.0 && point.x < 512.0 &&
            point.y >= -512.0 && point.y < 512.0 && point.z >= -512.0 && point.z < 512.0;
    }

    fn ak_edit_material(library: &AkMeshLibrary, slot: USize) -> AkMeshMaterial {
        let binding: AkMeshBinding = library.bindings[slot];
        let mut source: USize = binding.material;
        if source == 0 && len(&library.meshes[binding.mesh].ranges) != 0 { source = library.meshes[binding.mesh].ranges[0].material; }
        return library.materials[source];
    }

    fn ak_edit_surface_base(library: &AkMeshLibrary, slot: USize) -> AkSurfaceEdit {
        let m: AkMeshMaterial = ak_edit_material(library,slot);
        return AkSurfaceEdit(true,m.diffuse,m.surface.roughness,m.surface.metallic,m.surface.emission,m.surface.opacity,m.maps.normal_scale,m.maps.occlusion);
    }

    fn ak_property_write(entity: &mut AkEntity, field_: USize, text: Slice<U8>) -> Bool {
        if field_ >= 147 && field_ <= 153 {
            if !entity.surface.enabled { return false; }
            if field_ < 149 {
                let v: F32 = parse_decimal_f32(text);
                if !is_finite(v) { return false; }
                if field_ == 147 { entity.surface.normal_scale = v; }
                else { entity.surface.occlusion = v; }
                return ak_surface_edit_valid(entity.surface);
            }
            let i: USize = field_-149;
            resize(&mut entity.maps,5);
            if len(text) == 0 || ak_text_equal(text,utf8_bytes("-")) { entity.maps[i].path = buffer<U8>(0); }
            else { entity.maps[i].path = ak_text_copy(text); }
            return true;
        }
        if field_ == 130 {
            let id: AkTextNumber = ak_text_number(text,10);
            if !id.valid || id.value >= 65536 { return false; }
            entity.playback.morph.selected = cast<U32>(id.value)+1;
            return true;
        }
        if field_ == 131 {
            let mut index: U32 = entity.playback.morph.selected;
            if index == 0 { index = 1; }
            if ak_text_equal(text,utf8_bytes("auto")) {
                let i: USize = ak_morph_slot(entity.playback.morph,index);
                if i < 8 { entity.playback.morph.slots[i] = zero<AkMorphSlot>(); }
                return true;
            }
            return ak_morph_set(&mut entity.playback.morph,index,parse_decimal_f32(text));
        }
        if field_ >= 112 && field_ <= 121 {
            let mut m: AkMotion = entity.playback.motion;
            if field_ == 112 {
                if ak_text_equal(text,utf8_bytes("off")) { entity.playback.motion = zero<AkMotion>(); return true; }
                if m.driver == 0 {
                    for i in 0..5 { m.clips[i] = entity.playback.clip; }
                    m.fade = 0.2; m.run = 3.5; m.mix = 1.0;
                }
                if ak_text_equal(text,utf8_bytes("manual")) { m.driver = 1; }
                else if ak_text_equal(text,utf8_bytes("locomotion")) { m.driver = 2; }
                else { return false; }
            } else if field_ == 113 {
                m.state = 5;
                for i in 0..5 {
                    if ak_text_equal(text,utf8_bytes(ak_edit_state_name(cast<U32>(i)))) { m.state = cast<U32>(i); break; }
                }
                m.active = false;
            } else if field_ <= 118 {
                let id: AkTextNumber = ak_text_number(text,10);
                if !id.valid || id.value >= 65536 { return false; }
                m.clips[field_-114] = cast<U32>(id.value);
            } else if field_ == 119 { m.run = parse_decimal_f32(text); }
            else if field_ == 120 { m.fade = parse_decimal_f32(text); }
            else { m.mix = parse_decimal_f32(text); }
            if !ak_motion_valid(m) { return false; }
            entity.playback.motion = m;
            return true;
        }
        if field_ >= 122 && field_ <= 129 {
            let mut ik: AkLimb = entity.playback.ik;
            if field_ == 122 {
                if ak_text_equal(text,utf8_bytes("off")) { entity.playback.ik = zero<AkLimb>(); return true; }
                let id: AkTextNumber = ak_text_number(text,10);
                if !id.valid || id.value >= 131072 { return false; }
                if ik.tip == 0 { ik.weight = 1.0; ik.pole = AkVec3(0.0,0.0,1.0); }
                ik.tip = cast<U32>(id.value)+1;
            } else {
                let value: F32 = parse_decimal_f32(text);
                if !is_finite(value) { return false; }
                if field_ <= 125 { ak_edit_set_axis(&mut ik.target,field_-123,value); }
                else if field_ <= 128 { ak_edit_set_axis(&mut ik.pole,field_-126,value); }
                else { ik.weight = value; }
            }
            if !ak_limb_valid(ik) { return false; }
            entity.playback.ik = ik;
            return true;
        }
        if field_ >= 102 && field_ <= 111 {
            if field_ == 102 {
                if ak_text_equal(text,utf8_bytes("asset")) { entity.surface = zero<AkSurfaceEdit>(); resize(&mut entity.maps,0); return true; }
                return ak_text_equal(text,utf8_bytes("custom")) && entity.surface.enabled && ak_surface_edit_valid(entity.surface);
            }
            let mut m: AkSurfaceEdit = entity.surface;
            let v: F32 = parse_decimal_f32(text);
            if !is_finite(v) { return false; }
            if field_ <= 105 { ak_edit_set_axis(&mut m.color,field_-103,v); }
            else if field_ == 106 { m.roughness = v; }
            else if field_ == 107 { m.metallic = v; }
            else if field_ <= 110 { ak_edit_set_axis(&mut m.emission,field_-108,v); }
            else { m.opacity = v; }
            if !ak_surface_edit_valid(m) { return false; }
            entity.surface = m;
            return true;
        }
        if field_ >= 81 && field_ <= 101 {
            let mut e: AkEmitter = entity.emitter;
            if field_ == 81 {
                if e.mode == 0 { e = ak_emitter_default(); }
                e.mode = 4;
                for i in 0..4 {
                    if ak_text_equal(text,utf8_bytes(ak_edit_emitter_name(cast<U32>(i)))) { e.mode = cast<U32>(i); break; }
                }
                if e.mode == 0 { entity.vfx = zero<AkVfx>(); entity.emitter = zero<AkEmitter>(); return true; }
            } else if field_ == 82 {
                let seed: AkTextNumber = ak_text_number(text,10);
                if !seed.valid || seed.value > 4294967295 { return false; }
                e.seed = cast<U32>(seed.value);
            } else {
                let v: F32 = parse_decimal_f32(text);
                if !is_finite(v) { return false; }
                if field_ == 83 { e.rate = v; }
                else if field_ == 84 { e.lifetime = v; }
                else if field_ == 85 { e.delay = v; }
                else if field_ == 86 { e.speed = v; }
                else if field_ == 87 { e.spread = v; }
                else if field_ == 88 { e.drag = v; }
                else if field_ <= 91 { ak_edit_set_axis(&mut e.acceleration,field_-89,v); }
                else if field_ == 92 { e.size = v; }
                else if field_ == 93 { e.end_size = v; }
                else if field_ == 94 { e.spin = v; }
                else if field_ <= 97 { ak_edit_set_axis(&mut e.color,field_-95,v); }
                else if field_ <= 100 { ak_edit_set_axis(&mut e.end_color,field_-98,v); }
                else { e.opacity = v; }
            }
            if !ak_emitter_valid(e) { return false; }
            entity.emitter = e;
            return true;
        }
        if field_ >= 77 && field_ <= 80 {
            let mut p: AkPlayback = entity.playback;
            if p.mode == 0 { p.mode = 1; p.rate = 1.0; }
            if field_ == 77 {
                p.mode = 5;
                for i in 0..5 {
                    if ak_text_equal(text,utf8_bytes(ak_edit_anim_name(cast<U32>(i)))) { p.mode = cast<U32>(i); break; }
                }
                if p.mode == 0 { p.clip = 0; p.start = 0.0; p.rate = 0.0; }
            } else if field_ == 78 {
                let v: AkTextNumber = ak_text_number(text,10);
                if !v.valid || v.value >= 65536 { return false; }
                p.clip = cast<U32>(v.value);
            } else if field_ == 79 { p.rate = parse_decimal_f32(text); }
            else { p.start = parse_decimal_f32(text); }
            if !ak_playback_valid(p) { return false; }
            entity.playback = p;
            return true;
        }
        if field_ == 69 {
            let kind: U32 = ak_script_kind(text);
            if kind == U32(4294967295) { return false; }
            let mut s: AkScript = ak_script_preset(kind);
            if kind == 8 && entity.ortho_height > 0.0 { s.axis = AkVec3(0.0,10.0,0.0); }
            if kind == 5 && (entity.components & U32(64)) != 0 { s.axis = AkVec3(0.0,0.0,1.0); }
            entity.script = s;
            return true;
        }
        if field_ >= 70 && field_ <= 76 {
            let mut s: AkScript = entity.script;
            if field_ >= 75 {
                let v: AkTextNumber = ak_text_number(text,10);
                if !v.valid || v.value > 1000000000 { return false; }
                if field_ == 75 { s.channel = cast<U32>(v.value); }
                else { s.value = cast<U32>(v.value); }
            } else {
                let v: F32 = parse_decimal_f32(text);
                if !is_finite(v) { return false; }
                if field_ <= 72 { ak_edit_set_axis(&mut s.axis,field_-70,v); }
                if field_ == 73 { s.speed = v; }
                if field_ == 74 { s.range = v; }
            }
            if !ak_script_valid(s) { return false; }
            entity.script = s;
            return true;
        }
        if field_ == 1 { entity.name = ak_text_copy(text); return true; }
        if field_ == 26 { entity.mesh.mesh = ak_text_copy(text); return true; }
        if field_ == 27 || field_ == 49 { entity.mesh.material = ak_text_copy(text); return true; }
        if field_ == 17 {
            if !ak_text_equal(text,utf8_bytes("0")) && !ak_text_equal(text,utf8_bytes("1")) { return false; }
            entity.camera.primary = text[0] == 49;
            return true;
        }
        if field_ == 18 {
            for i in 0..3 {
                if ak_text_equal(text,utf8_bytes(ak_property_light(cast<U32>(i)))) {
                    entity.light.kind = cast<U32>(i);
                    return true;
                }
            }
            return false;
        }
        if (field_ >= 2 && field_ <= 4) || (field_ >= 11 && field_ <= 13) {
            let mut point: AkWorldPosition = ak_ecs_position(&*entity);
            if field_ >= 11 {
                let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
                let cell: I64 = ak_scene_i64(text,&mut cursor);
                if !cursor.valid || cursor.next != len(text) { return false; }
                if field_ == 11 { point.cell.x = cell; }
                if field_ == 12 { point.cell.y = cell; }
                if field_ == 13 { point.cell.z = cell; }
            } else {
                let local: F64 = parse_decimal_f64(text);
                if !is_finite(local) { return false; }
                if field_ == 2 { point.x = local; }
                if field_ == 3 { point.y = local; }
                if field_ == 4 { point.z = local; }
                point = ak_world_normalize(point,1024.0);
            }
            if !ak_edit_position_valid(point) { return false; }
            ak_edit_position(entity,point);
            return true;
        }
        if field_ == 50 || (field_ >= 57 && field_ <= 64) {
            let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
            let n: I64 = ak_scene_i64(text,&mut cursor);
            if !cursor.valid || cursor.next != len(text) || n < -2147483648 || n > 2147483647 { return false; }
            let mut s: AkSprite = entity.sprite;
            if field_ == 50 { s.layer = cast<I32>(n); }
            else {
                if n < 0 { return false; }
                let v: U32 = cast<U32>(n);
                if field_ == 57 { s.columns = v; }
                else if field_ == 58 { s.rows = v; }
                else if field_ == 59 { s.first = v; }
                else if field_ == 60 { s.frames = v; }
                else if field_ == 61 { s.fps = v; }
                else {
                    if v > 1 { return false; }
                    let bit: U32 = U32(1) << cast<U32>(field_-62);
                    s.flags = (s.flags & ~bit) | (v*bit);
                }
            }
            return ak_ecs_set_sprite(entity,s);
        }
        let value: F32 = parse_decimal_f32(text);
        if !is_finite(value) { return false; }
        if field_ == 66 {
            if value == 0.0 { entity.ortho_height = 0.0; return true; }
            return ak_ecs_set_camera2d(entity,value);
        }
        if (field_ >= 51 && field_ <= 56) || field_ == 65 {
            let mut s: AkSprite = entity.sprite;
            if field_ == 51 { s.pivot_x = value; }
            else if field_ == 52 { s.pivot_y = value; }
            else if field_ <= 55 { ak_edit_set_axis(&mut s.tint,field_-53,value); }
            else if field_ == 56 { s.opacity = value; }
            else { s.speed = value; }
            return ak_ecs_set_sprite(entity,s);
        }
        if field_ >= 5 && field_ <= 10 {
            let mut t: AkEulerTransform = entity.transform.value;
            if field_ <= 7 {
                if abs(value) > 1000000000.0 { return false; }
                ak_edit_set_axis(&mut t.rotation,field_-5,ak_math_wrap_angle(value));
            } else {
                if abs(value) < 0.0001 || abs(value) > 1000000.0 { return false; }
                ak_edit_set_axis(&mut t.scale,field_-8,value);
            }
            ak_ecs_set_transform(entity,t);
            return true;
        }
        if field_ >= 14 && field_ <= 16 {
            let mut c: AkEntityCamera = entity.camera;
            if field_ == 14 { c.fov = ak_math_clamp(value,1.0,179.0); }
            if field_ == 15 { c.near = value; }
            if field_ == 16 { c.far = value; }
            if c.near < 0.0001 || c.far <= c.near { return false; }
            ak_ecs_set_camera(entity,c);
            return true;
        }
        if field_ >= 19 && field_ <= 25 {
            if value < 0.0 { return false; }
            let mut light: AkEntityLight = entity.light;
            if field_ == 19 { light.intensity = value; }
            if field_ >= 20 && field_ <= 22 { ak_edit_set_axis(&mut light.color,field_-20,value); }
            if field_ == 23 { light.range = value; }
            if field_ == 24 { light.inner = value; }
            if field_ == 25 { light.outer = value; }
            if light.outer > 180.0 || light.inner > light.outer || (light.kind != 0 && light.range <= 0.0) { return false; }
            ak_ecs_set_light(entity,light);
            return true;
        }
        if field_ >= 28 && field_ <= 33 {
            let mut box_: AkAabb = entity.bounds.local;
            if field_ <= 30 { ak_edit_set_axis(&mut box_.minimum,field_-28,value); }
            else { ak_edit_set_axis(&mut box_.maximum,field_-31,value); }
            if !ak_geo_valid_aabb(box_) { return false; }
            ak_ecs_set_bounds(entity,box_.minimum,box_.maximum);
            return true;
        }
        return false;
    }

    fn ak_edit_property(doc: &mut AkDocument, field_: USize, text: Slice<U8>) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 || !ak_edit_string(text) { return false; }
        let slot: USize = cast<USize>(id.index)-1;
        if !ak_property_present(&doc.live.scene.world.entities[slot],field_) { return false; }
        if field_ >= 820 && field_ <= 826 {
            let mut r: AkRegionSource = doc.live.scene.world.entities[slot].region;
            if !ak_region_read_field(&mut r,field_,text) { return ak_edit_fail(doc,"Invalid value for",utf8_bytes(ak_property_key(field_)),0); }
            return ak_edit_region(doc,r);
        }
        let old: Buffer<U8> = ak_property_text(&doc.live.scene.world.entities[slot],field_,false);
        if ak_edit_equal(&old,text) { return true; }
        let mut next: AkEditState = ak_edit_fork(&doc.live,true);
        if (field_ == 102 && ak_text_equal(text,utf8_bytes("custom"))) ||
            (field_ >= 149 && field_ <= 153 && !next.scene.world.entities[slot].surface.enabled) {
            if ak_edit_mesh(&*doc,slot) == 0 { return false; }
            next.scene.world.entities[slot].surface = ak_edit_surface_base(&doc.library,slot);
        }
        if !ak_property_write(&mut next.scene.world.entities[slot],field_,text) {
            return ak_edit_fail(doc,"Invalid value for",utf8_bytes(ak_property_key(field_)),0);
        }
        if field_ >= 77 && field_ <= 80 {
            let index: USize = ak_edit_mesh(&*doc,slot);
            let p: AkPlayback = next.scene.world.entities[slot].playback;
            if p.mode != 0 && p.mode != 4 && (index == 0 || cast<USize>(p.clip) >= len(&doc.library.meshes[index].rig.clips)) {
                return ak_edit_fail(doc,"Missing animation clip",text,0);
            }
        }
        if field_ >= 112 && field_ <= 129 {
            let index: USize = ak_edit_mesh(&*doc,slot);
            if index == 0 { return false; }
            let p: AkPlayback = next.scene.world.entities[slot].playback;
            let rig: &AkRig = &doc.library.meshes[index].rig;
            if p.motion.driver != 0 {
                for j in 0..5 {
                    if cast<USize>(p.motion.clips[j]) >= len(&rig.clips) { return ak_edit_fail(doc,"Missing animator clip",text,0); }
                }
            }
            if p.ik.tip != 0 {
                let tip: USize = cast<USize>(p.ik.tip)-1;
                if tip >= len(&rig.nodes) || rig.nodes[tip].parent == 0 || rig.nodes[rig.nodes[tip].parent-1].parent == 0 {
                    return ak_edit_fail(doc,"IK requires two parent nodes",text,0);
                }
            }
        }
        if field_ == 130 || field_ == 131 {
            let index: USize = ak_edit_mesh(&*doc,slot);
            let selected: USize = cast<USize>(next.scene.world.entities[slot].playback.morph.selected);
            if index == 0 || len(&doc.library.meshes[index].rig.morph.targets) == 0 ||
                selected > len(&doc.library.meshes[index].rig.morph.targets) { return ak_edit_fail(doc,"Missing morph target",text,0); }
            if field_ == 130 {
                doc.live.scene.world.entities[slot].playback.morph.selected = cast<U32>(selected);
                return true;
            }
        }
        let value: Buffer<U8> = ak_property_text(&next.scene.world.entities[slot],field_,false);
        if ak_edit_equal(&old,slice(&value,0,len(&value))) &&
            ak_world_cells_equal(ak_ecs_position(&next.scene.world.entities[slot]).cell,
                ak_ecs_position(&doc.live.scene.world.entities[slot]).cell) { return true; }
        if field_ == 17 && next.scene.world.entities[slot].camera.primary {
            for i in 0..len(&next.scene.world.order) {
                let other: USize = cast<USize>(next.scene.world.order[i])-1;
                if other != slot { next.scene.world.entities[other].camera.primary = false; }
            }
        }
        return ak_edit_apply_mode(doc,move next,field_ == 26 || field_ == 27 || field_ == 49 || field_ == 60 || field_ == 61 ||
            field_ == 81 || (field_ >= 102 && field_ <= 111) || (field_ >= 147 && field_ <= 153),false,true);
    }
}
