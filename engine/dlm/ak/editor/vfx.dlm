module ak.editor.vfx
import ak.editor.ai

native {
    record AkFxEditor repr(C) {
        tab: USize; lane: USize; preset: USize; drag: USize; value: F32; ceiling: F32;
        id: AkEntityId; focus: AkEntityId; revision: U64; paused: Bool; last: U64;
        x: I32; y: I32; yaw: F32; pitch: F32;
    }

    fn ak_fx_label(f: USize) -> Utf8 {
        if f == 149 { return "Texture"; }
        if f < 600 { return ak_property_label(f); }
        let emitter: Array<Utf8,23> = array<Array<Utf8,23>>("Shape","Blend","Backend","ExtentX","ExtentY","ExtentZ",
            "WindX","WindY","WindZ","Noise","Frequency","Size0","Size1","Size2","Size3","Alpha0","Alpha1","Alpha2","Alpha3",
            "Glow0","Glow1","Glow2","Glow3");
        let decal: Array<Utf8,11> = array<Array<Utf8,11>>("Kind","Red","Green","Blue","Opacity","Glow","Rough","Metal","Feather","Cutoff","Image");
        let trail: Array<Utf8,13> = array<Array<Utf8,13>>("Blend","Red","Green","Blue","EndRed","EndGreen","EndBlue",
            "Width","EndWidth","Life","Spacing","Teleport","Opacity");
        if f < 630 { return emitter[f-600]; }
        if f < 650 { return decal[f-630]; }
        return trail[f-650];
    }
    fn ak_fx_choice(f: USize, n: U32) -> Utf8 {
        let shapes: Array<Utf8,7> = array<Array<Utf8,7>>("Legacy","Cone","Box","Sphere","Ring","Disk","Flame");
        let kinds: Array<Utf8,5> = array<Array<Utf8,5>>("Off","Box","Disc","Ring","Image");
        if f == 600 { return shapes[cast<USize>(n)]; }
        if f == 630 { return kinds[cast<USize>(n)]; }
        if f == 602 {
            if n == 0 { return "Auto"; }
            return "CPU";
        }
        if n == 0 { return "Alpha"; }
        return "Add";
    }
    fn ak_fx_fields(entries: &mut Buffer<USize>, e: &AkEntity, tab: USize) -> Unit {
        if tab == 0 && e.emitter.mode != 0 {
            push(entries,USize(600));
            if e.vfx.shape != 0 {
                for f in 601..611 { push(entries,f); }
            }
            for f in 81..102 { push(entries,f); }
            if e.vfx.shape != 0 { for f in 611..623 { push(entries,f); } }
            if (e.components & U32(64)) == 0 { push(entries,USize(149)); }
        } else if tab == 1 && e.decal.kind != 0 {
            for f in 630..641 { push(entries,f); }
            for f in 2..11 { push(entries,f); }
        } else if tab == 2 && e.trail.kind != 0 {
            for f in 650..663 { push(entries,f); }
        }
    }

    fn ak_fx_field(doc: &AkDocument, f: USize, compact: Bool) -> Buffer<U8> {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return buffer<U8>(0); }
        let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1];
        if f < 600 { return ak_property_text(e,f,compact); }
        if f == 600 { return ak_text_copy(utf8_bytes(ak_fx_choice(f,e.vfx.shape))); }
        if f == 601 { return ak_text_copy(utf8_bytes(ak_fx_choice(f,e.vfx.blend))); }
        if f == 602 { return ak_text_copy(utf8_bytes(ak_fx_choice(f,e.vfx.cpu))); }
        if f == 630 { return ak_text_copy(utf8_bytes(ak_fx_choice(f,e.decal.kind))); }
        if f == 640 {
            if e.decal.kind == 4 { return ak_edit_copy(&e.maps[0].path); }
            return buffer<U8>(0);
        }
        if f == 650 && e.trail.kind != 0 { return ak_text_copy(utf8_bytes(ak_fx_choice(f,e.trail.kind-1))); }
        let mut v: F32 = 0.0;
        if f >= 603 && f < 611 {
            let values: Array<F32,8> = array<Array<F32,8>>(
                e.vfx.extent.x,e.vfx.extent.y,e.vfx.extent.z,e.vfx.wind.x,
                e.vfx.wind.y,e.vfx.wind.z,e.vfx.noise,e.vfx.frequency);
            v = values[f-603];
        }
        if f >= 631 && f < 640 {
            let values: Array<F32,9> = array<Array<F32,9>>(
                e.decal.color.x,e.decal.color.y,e.decal.color.z,e.decal.opacity,
                e.decal.glow,e.decal.rough,e.decal.metal,e.decal.feather,
                e.decal.cutoff);
            v = values[f-631];
        }
        if f >= 651 && f < 663 {
            let values: Array<F32,12> = array<Array<F32,12>>(
                e.trail.color.x,e.trail.color.y,e.trail.color.z,e.trail.end_color.x,
                e.trail.end_color.y,e.trail.end_color.z,e.trail.width,e.trail.end_width,
                e.trail.life,e.trail.spacing,e.trail.teleport,e.trail.opacity);
            v = values[f-651];
        }
        if f >= 611 && f <= 622 { v = e.vfx.curves[f-611]; }
        return ak_property_decimal(cast<F64>(v),compact);
    }

    fn ak_fx_detach_image(e: &mut AkEntity) -> Unit {
        if e.decal.kind != 4 { return; }
        e.components = e.components & ~U32(16);
        e.mesh = zero<AkEntityMesh>(); e.surface = zero<AkSurfaceEdit>(); resize(&mut e.maps,0);
    }
    fn ak_fx_image(e: &mut AkEntity, path: Slice<U8>) -> Bool {
        if len(path) == 0 || (e.decal.kind != 4 && (e.components & U32(16)) != 0) { return false; }
        if e.decal.kind == 0 { e.decal = ak_decal_default(); }
        if e.decal.kind != 4 {
            ak_ecs_set_mesh(e,AkEntityMesh(ak_text_copy(utf8_bytes("builtin:plane")),ak_text_copy(utf8_bytes("builtin:default"))));
            e.surface = AkSurfaceEdit(true,AkVec3(1.0,1.0,1.0),0.6,0.0,zero<AkVec3>(),1.0,1.0,1.0);
            e.decal.kind = 4;
            e.decal.color = AkVec3(1.0,1.0,1.0);
        }
        return ak_property_write(e,149,path);
    }
    fn ak_fx_write(e: &mut AkEntity, f: USize, value: Slice<U8>) -> Bool {
        if f == 640 { return ak_fx_image(e,value); }
        if f < 600 || (f <= 622 && e.emitter.mode == 0) || (f >= 630 && f <= 639 && e.decal.kind == 0) ||
            (f >= 650 && e.trail.kind == 0) { return false; }
        if f == 600 || f == 601 || f == 602 || f == 630 || f == 650 {
            let mut first: USize = 0; let mut end: USize = 2;
            if f == 600 { end = 7; }
            if f == 630 { first = 1; end = 4; }
            for i in first..end {
                let k: U32 = cast<U32>(i);
                if !ak_widget_match(value,ak_fx_choice(f,k)) { continue; }
                if f <= 602 && e.vfx.shape == 0 { e.vfx = ak_vfx_default(); }
                if f == 600 {
                    e.vfx.shape = k;
                    if k == 0 { e.vfx = zero<AkVfx>(); }
                }
                if f == 601 { e.vfx.blend = k; }
                if f == 602 { e.vfx.cpu = k; }
                if f == 630 { ak_fx_detach_image(e); e.decal.kind = k; }
                if f == 650 { e.trail.kind = k+1; }
                return true;
            }
            return false;
        }
        if len(value) == 0 { return false; }
        let n: F32 = parse_decimal_f32(value);
        if !is_finite(n) { return false; }
        if f <= 622 && e.vfx.shape == 0 { e.vfx = ak_vfx_default(); }
        if f >= 611 && f <= 622 { e.vfx.curves[f-611] = n; }
        else if f == 603 { e.vfx.extent.x = n; }
        else if f == 604 { e.vfx.extent.y = n; }
        else if f == 605 { e.vfx.extent.z = n; }
        else if f == 606 { e.vfx.wind.x = n; }
        else if f == 607 { e.vfx.wind.y = n; }
        else if f == 608 { e.vfx.wind.z = n; }
        else if f == 609 { e.vfx.noise = n; }
        else if f == 610 { e.vfx.frequency = n; }
        else if f == 631 { e.decal.color.x = n; }
        else if f == 632 { e.decal.color.y = n; }
        else if f == 633 { e.decal.color.z = n; }
        else if f == 634 { e.decal.opacity = n; }
        else if f == 635 { e.decal.glow = n; }
        else if f == 636 { e.decal.rough = n; }
        else if f == 637 { e.decal.metal = n; }
        else if f == 638 { e.decal.feather = n; }
        else if f == 639 { e.decal.cutoff = n; }
        else if f == 651 { e.trail.color.x = n; }
        else if f == 652 { e.trail.color.y = n; }
        else if f == 653 { e.trail.color.z = n; }
        else if f == 654 { e.trail.end_color.x = n; }
        else if f == 655 { e.trail.end_color.y = n; }
        else if f == 656 { e.trail.end_color.z = n; }
        else if f == 657 { e.trail.width = n; }
        else if f == 658 { e.trail.end_width = n; }
        else if f == 659 { e.trail.life = n; }
        else if f == 660 { e.trail.spacing = n; }
        else if f == 661 { e.trail.teleport = n; }
        else if f == 662 { e.trail.opacity = n; }
        else { return false; }
        return ak_vfx_entity_valid(&*e);
    }
    fn ak_fx_set(doc: &mut AkDocument, f: USize, value: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let slot: USize = cast<USize>(next.selected.index)-1;
        if !ak_fx_write(&mut next.scene.world.entities[slot],f,value) { return false; }
        return ak_edit_apply(doc,move next,f == 630 || f == 640,false);
    }

    fn ak_fx_preset_name(index: USize) -> Utf8 {
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Fire","Smoke","Sparks","Magic");
        return names[index];
    }
    fn ak_fx_preset(e: &mut AkEntity, index: USize) -> Bool {
        if e.emitter.mode == 0 { return false; }
        let seed: U32 = e.emitter.seed;
        let mut a: AkEmitter = ak_emitter_default();
        let mut f: AkVfx = ak_vfx_default();
        f.cpu = e.vfx.cpu; a.seed = seed;
        if index == 0 {
            a.rate = 168.0; a.lifetime = 1.48; a.speed = 2.25; a.spread = 12.0; a.drag = 1.15;
            a.size = 0.66; a.end_size = 0.46; a.acceleration.y = 0.64; a.opacity = 0.61; a.spin = 12.0;
            a.color = AkVec3(3.2,1.52,0.28); a.end_color = AkVec3(1.6,0.11,0.015);
            f.shape = 6; f.extent = AkVec3(0.37,0.0,0.37); f.noise = 0.071; f.frequency = 1.12; f.blend = 1;
            f.curves = array<Array<F32,12>>(0.53,1.22,0.88,1.26,0.75,1.0,1.0,0.0,1.3,1.0,0.78,0.32);
        } else if index == 1 {
            a.rate = 32.0; a.lifetime = 3.5; a.speed = 0.95; a.spread = 28.0; a.drag = 0.45;
            a.size = 0.38; a.end_size = 2.3; a.spin = 48.0; a.acceleration.y = 0.45; a.opacity = 0.4;
            a.color = AkVec3(0.18,0.2,0.25); a.end_color = AkVec3(0.7,0.74,0.8);
            f.shape = 3; f.extent = AkVec3(0.22,0.16,0.22); f.noise = 0.19; f.frequency = 0.37; f.wind.x = 0.25;
            f.curves = array<Array<F32,12>>(0.6,1.0,1.0,1.0,0.0,1.0,0.8,0.0,1.0,1.0,1.0,1.0);
        } else if index == 2 {
            a.mode = 3; a.rate = 256.0; a.lifetime = 1.35; a.speed = 5.0; a.spread = 85.0;
            a.size = 0.105; a.end_size = 0.025; a.acceleration.y = -7.0;
            a.color = AkVec3(6.0,3.0,0.55); a.end_color = AkVec3(1.4,0.05,0.01);
            f.blend = 1; f.noise = 0.025; f.frequency = 2.0;
        } else if index == 3 {
            a.rate = 200.0; a.lifetime = 2.25; a.speed = 0.75; a.spread = 9.0;
            a.size = 0.19; a.end_size = 0.08; a.acceleration.y = 0.15;
            a.color = AkVec3(0.04,1.4,3.5); a.end_color = AkVec3(1.7,0.09,2.0);
            f.shape = 4; f.extent = AkVec3(1.15,0.0,1.15); f.blend = 1; f.noise = 0.19; f.frequency = 0.68;
            f.curves = array<Array<F32,12>>(0.15,1.4,0.6,0.0,0.0,1.0,1.0,0.0,1.0,2.0,0.7,1.0);
        } else { return false; }
        e.emitter = a; e.vfx = f;
        return true;
    }

    fn ak_fx_curve_set(doc: &mut AkDocument, lane: USize, values: Array<F32,4>) -> Bool {
        if lane > 2 || ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let at: USize = cast<USize>(next.selected.index)-1;
        if next.scene.world.entities[at].emitter.mode == 0 { return false; }
        let mut v: AkVfx = next.scene.world.entities[at].vfx;
        if v.shape == 0 { v = ak_vfx_default(); }
        for i in 0..4 { v.curves[lane*4+i] = values[i]; }
        if !ak_vfx_valid(v) { return false; }
        next.scene.world.entities[at].vfx = v;
        return ak_edit_apply(doc,move next,false,false);
    }
    fn ak_fx_lane(i: USize) -> Utf8 {
        let labels: Array<Utf8,3> = array<Array<Utf8,3>>("Size","Alpha","Glow"); return labels[i];
    }
    fn ak_fx_command(doc: &mut AkDocument, view: &mut AkFxEditor, cmd: Slice<U8>, arg: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        if ak_widget_match(cmd,"vfx.curve") {
            let label: AkSceneSpan = ak_scene_word(arg,&mut cursor);
            let mut values: Array<F32,4> = zero<Array<F32,4>>();
            for j in 0..4 { values[j] = ak_scene_f32(arg,&mut cursor); }
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next != len(arg) { return false; }
            for i in 0..3 {
                if ak_widget_match(slice(&arg,label.start,label.count),ak_fx_lane(i)) {
                    if !ak_fx_curve_set(doc,i,values) { return false; }
                    view.tab = 0; view.lane = i; return true;
                }
            }
            return false;
        }
        if ak_widget_match(cmd,"vfx.set") || ak_widget_match(cmd,"decal.set") || ak_widget_match(cmd,"trail.set") {
            let word: AkSceneSpan = ak_scene_word(arg,&mut cursor); ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next >= len(arg) { return false; }
            let mut first: USize = 600; let mut end: USize = 623;
            if ak_widget_match(cmd,"decal.set") { first = 630; end = 641; }
            if ak_widget_match(cmd,"trail.set") { first = 650; end = 663; }
            for f in first..end {
                if ak_widget_match(slice(&arg,word.start,word.count),ak_fx_label(f)) {
                    return ak_fx_set(doc,f,slice(&arg,cursor.next,len(arg)-cursor.next));
                }
            }
            return false;
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut result: AkFxEditor = *view;
        if !ak_fx_component(&mut next.scene.world.entities[cast<USize>(next.selected.index)-1],&mut result,cmd,arg) { return false; }
        if !ak_edit_apply(doc,move next,true,false) { return false; }
        *view = result;
        return true;
    }

    fn ak_fx_component(e: &mut AkEntity, view: &mut AkFxEditor, cmd: Slice<U8>, arg: Slice<U8>) -> Bool {
        let mut tab: USize = 0;
        if ak_widget_match(cmd,"vfx.preset") {
            let mut index: USize = 4;
            for i in 0..4 { if ak_widget_match(arg,ak_fx_preset_name(i)) { index = i; } }
            if !ak_fx_preset(e,index) { return false; }
            view.preset = index; view.focus = zero<AkEntityId>();
        } else if ak_widget_match(cmd,"vfx.remove") && len(arg) == 0 && e.vfx.shape != 0 {
            e.vfx = zero<AkVfx>();
        } else if ak_widget_match(cmd,"decal.image") {
            if !ak_fx_image(e,arg) { return false; }
            tab = 1;
        } else if ak_widget_match(cmd,"decal.add") {
            if e.decal.kind == 0 { e.decal = ak_decal_default(); }
            if len(arg) != 0 && !ak_fx_write(e,630,arg) { return false; }
            tab = 1;
        } else if ak_widget_match(cmd,"decal.remove") && len(arg) == 0 && e.decal.kind != 0 {
            ak_fx_detach_image(e); e.decal = zero<AkDecal>(); tab = 1;
        } else if ak_widget_match(cmd,"trail.add") {
            if e.trail.kind == 0 { e.trail = ak_trail_default(); }
            if len(arg) != 0 && !ak_fx_write(e,650,arg) { return false; }
            tab = 2;
        } else if ak_widget_match(cmd,"trail.remove") && len(arg) == 0 && e.trail.kind != 0 {
            e.trail = zero<AkTrail>(); tab = 2;
        } else { return false; }
        view.tab = tab; return ak_vfx_entity_valid(&*e);
    }
}
