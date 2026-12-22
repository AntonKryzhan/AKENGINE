module ak.editor.widgets
import ak.editor.prefab
import ak.editor.properties
import ak.ui_events

native {
    record AkUiDrag repr(C) {
        id: AkEntityId; handle_: U32; x: I32; y: I32; start: AkWidget; current: AkWidget;
        scale: F32; width: F32; height: F32; changed: Bool;
    }
    record AkUiDesign repr(C) { open: Bool; preview: USize; hud: AkHud; drag: AkUiDrag; }

    fn ak_widget_parent(world: &AkWorld, selected: AkEntityId) -> AkEntityId {
        let mut id: AkEntityId = selected;
        for level in 0..len(&world.order) {
            if ak_ecs_row(world,id) == 0 { break; }
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if e.widget.kind == 1 || e.widget.kind == 2 { return id; }
            id = e.family.parent;
        }
        for i in 0..len(&world.order) {
            let item: AkEntityId = ak_ecs_id_at(world,i);
            if world.entities[cast<USize>(item.index)-1].widget.kind == 1 { return item; }
        }
        return zero<AkEntityId>();
    }

    fn ak_widget_spawn(world: &mut AkWorld, kind: U32, label: Slice<U8>, parent: AkEntityId, image: Slice<U8>) -> AkEntityId {
        let mut name: Buffer<U8> = buffer<U8>(0);
        if len(label) == 0 { name = ak_edit_unique_name(world,utf8_bytes(ak_widget_name(kind)),0); }
        else { name = ak_edit_unique_name(world,label,0); }
        let mut caption: Buffer<U8> = buffer<U8>(0);
        if kind >= 3 && kind <= 5 { caption = ak_edit_copy(&name); }
        if kind == 9 { caption = ak_text_copy(image); }
        let mut u: AkWidget = ak_widget_default(kind);
        if parent.index != 0 {
            let p: AkWidget = world.entities[cast<USize>(parent.index)-1].widget;
            if p.flow == 0 {
                let mut count: USize = 0;
                for i in 0..len(&world.order) {
                    let e: &AkEntity = &world.entities[cast<USize>(world.order[i])-1];
                    if e.family.parent.index == parent.index && e.widget.kind != 0 { count = count+1; }
                }
                let offset: F32 = cast<F32>((count+1)/2)*(u.h+10.0);
                if count != 0 { if count%2 == 0 { u.y = -offset; } else { u.y = offset; } }
                if abs(u.y)*2.0+u.h > p.h { u.y = 0.0; u.x = cast<F32>(count%8)*12.0; }
            }
        }
        let id: AkEntityId = ak_ecs_create(world,move name);
        if id.index == 0 { return id; }
        if ak_widget_interactive(kind) { u.code = id.index; }
        let e: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        e.family.parent = parent; e.widget = u; e.caption = move caption;
        return id;
    }

    fn ak_widget_add(doc: &mut AkDocument, kind: U32, name: Slice<U8>, image: Slice<U8>) -> Bool {
        return ak_widget_place(doc,kind,name,image,zero<AkUiBox>(),0,0);
    }

    fn ak_widget_place(doc: &mut AkDocument, kind: U32, name: Slice<U8>, image: Slice<U8>, box_: AkUiBox, x: I32, y: I32) -> Bool {
        if kind < 1 || kind > 9 || (len(name) != 0 && !ak_edit_string(name)) || !ak_widget_utf8(image) { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut parent: AkEntityId = zero<AkEntityId>();
        if kind != 1 {
            parent = ak_widget_parent(&next.scene.world,next.selected);
            if parent.index == 0 {
                parent = ak_widget_spawn(&mut next.scene.world,1,utf8_bytes(""),parent,utf8_bytes(""));
                if parent.index == 0 { return false; }
            }
        }
        next.selected = ak_widget_spawn(&mut next.scene.world,kind,name,parent,image);
        if next.selected.index == 0 { return false; }
        if box_.scale > 0.0 && parent.index != 0 && next.scene.world.entities[cast<USize>(parent.index)-1].widget.flow == 0 {
            let r: AkRect = box_.content;
            let u: &mut AkWidget = &mut next.scene.world.entities[cast<USize>(next.selected.index)-1].widget;
            u.x = (cast<F32>(x-r.x)-0.5*cast<F32>(r.w))/box_.scale;
            u.y = (cast<F32>(y-r.y)-0.5*cast<F32>(r.h))/box_.scale;
        }
        return ak_edit_apply(doc,move next,kind == 9,false);
    }

    fn ak_widget_label(key: USize) -> Utf8 {
        let names: Array<Utf8,47> = array<Array<Utf8,47>>(
            "Text","Receiver","X","Y","Width","Height","Left","Top","Right","Bottom","Pivot X","Pivot Y",
            "Min W","Min H","Max W","Max H","Weight","Padding","Gap","Font","Radius","Border","Opacity",
            "Value","Low","High","Step","Flow","Columns","Fit","Align","Flags","Code","Channel",
            "Fill","Color","Accent","Hover","Pressed","Stroke","Visible","Enabled","Clip","Wrap","Block","Events","Anchors");
        return names[key-300];
    }

    fn ak_widget_fields(fields: &mut Buffer<USize>, kind: U32) -> Unit {
        push(fields,USize(1));
        if (kind >= 3 && kind <= 5) || kind >= 8 { push(fields,USize(300)); }
        push(fields,USize(340)); push(fields,USize(341));
        if kind != 1 {
            push(fields,USize(346)); push(fields,USize(302)); push(fields,USize(303));
        } else { push(fields,USize(329)); }
        push(fields,USize(304)); push(fields,USize(305));
        if kind == 9 { push(fields,USize(329)); }
        if kind <= 2 { push(fields,USize(327)); push(fields,USize(328)); push(fields,USize(318)); }
        if kind >= 5 && kind <= 7 { for i in 323..327 { push(fields,i); } }
        if ak_widget_interactive(kind) {
            push(fields,USize(301)); push(fields,USize(332)); push(fields,USize(333)); push(fields,USize(345));
        }
        if (kind >= 3 && kind <= 5) || kind == 8 {
            push(fields,USize(319)); push(fields,USize(330)); push(fields,USize(343));
        }
        push(fields,USize(317)); push(fields,USize(342)); push(fields,USize(344));
        for i in 320..323 { push(fields,i); }
        for i in 334..340 { push(fields,i); }
        if kind != 1 { for i in 306..317 { push(fields,i); } }
    }

    fn ak_widget_preset(u: AkWidget) -> U32 {
        if u.left == 0.0 && u.top == 0.0 && u.right == 1.0 && u.bottom == 1.0 { return 9; }
        for i in 0..9 {
            if u.left == u.right && u.top == u.bottom && u.left == cast<F32>(i%3)*0.5 && u.top == cast<F32>(i/3)*0.5 { return cast<U32>(i); }
        }
        return 10;
    }

    fn ak_widget_choice(key: USize, n: U32) -> Utf8 {
        let i: USize = cast<USize>(n);
        if key == 327 {
            let modes: Array<Utf8,4> = array<Array<Utf8,4>>("Free","Row","Column","Grid");
            return modes[i];
        }
        if key == 329 {
            let modes: Array<Utf8,5> = array<Array<Utf8,5>>("Fit","Pixels","Width","Height","Fill");
            return modes[i];
        }
        let names: Array<Utf8,11> = array<Array<Utf8,11>>("Top left","Top","Top right","Left","Center","Right","Bottom left","Bottom","Bottom right","Stretch","Custom");
        return names[i];
    }

    fn ak_widget_edit_text(e: &AkEntity, key: USize, compact: Bool) -> Buffer<U8> {
        let u: AkWidget = e.widget;
        if key == 300 { return ak_edit_copy(&e.caption); }
        if key == 329 && u.kind == 9 && u.fit == 1 { return ak_text_copy(utf8_bytes("Stretch")); }
        if key == 346 { return ak_text_copy(utf8_bytes(ak_widget_choice(key,ak_widget_preset(u)))); }
        if key >= 340 {
            if (u.flags & (U32(1) << cast<U32>(key-340))) != 0 { return ak_text_copy(utf8_bytes("On")); }
            return ak_text_copy(utf8_bytes("Off"));
        }
        if key >= 302 && key < 327 {
            let values: Array<F32,25> = ak_widget_numbers(u);
            return ak_property_decimal(cast<F64>(values[key-302]),compact);
        }
        let mut text: Buffer<U8> = buffer<U8>(0);
        let mut n: U32 = e.receiver.index;
        if key >= 327 { let options: Array<U32,13> = ak_widget_options(u); n = options[key-327]; }
        if key == 327 || key == 329 || key == 330 { return ak_text_copy(utf8_bytes(ak_widget_choice(key,n))); }
        if key >= 334 { ak_asset_hex(&mut text,cast<U64>(n),8); }
        else { ak_text_unsigned(&mut text,cast<U64>(n)); }
        return move text;
    }

    fn ak_widget_match(value: Slice<U8>, name: Utf8) -> Bool {
        let bytes: Slice<U8> = utf8_bytes(name);
        if len(value) != len(bytes) { return false; }
        for i in 0..len(value) { if ak_asset_lower(value[i]) != ak_asset_lower(bytes[i]) { return false; } }
        return true;
    }

    fn ak_widget_change(u: &mut AkWidget, key: USize, value: Slice<U8>) -> Bool {
        if (key >= 302 && key < 327) || key >= 347 {
            let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
            let mut start: USize = key-302; let mut count: USize = 1;
            if key == 347 { start = 0; count = 4; }
            if key == 348 { start = 4; count = 4; }
            if key == 349 { start = 21; count = 4; }
            for i in 0..count { ak_widget_number(u,start+i,ak_scene_f32(value,&mut cursor)); }
            ak_scene_skip_space(value,&mut cursor);
            if !cursor.valid || cursor.next != len(value) { return false; }
        } else if key >= 340 && key <= 345 {
            let mask: U32 = U32(1) << cast<U32>(key-340);
            if len(value) == 0 { u.flags = u.flags ^ mask; }
            else if ak_widget_match(value,"on") || ak_widget_match(value,"1") { u.flags = u.flags | mask; }
            else if ak_widget_match(value,"off") || ak_widget_match(value,"0") { u.flags = u.flags & (63-mask); }
            else { return false; }
        } else if key == 327 || key == 329 || key == 330 || key == 346 {
            let mut count: U32 = 10; let mut n: U32 = ak_widget_preset(*u);
            if key == 327 { count = 4; n = u.flow; }
            if key == 329 { count = 5; n = u.fit; }
            if key == 330 { count = 9; n = u.align; }
            if len(value) == 0 { n = (n+1)%count; }
            else {
                let num: AkTextNumber = ak_text_number(value,10);
                n = count;
                if num.valid && num.value < cast<U64>(count) { n = cast<U32>(num.value); }
                else if key == 329 && u.kind == 9 && ak_widget_match(value,"stretch") { n = 1; }
                else { for i in 0..cast<USize>(count) { if ak_widget_match(value,ak_widget_choice(key,cast<U32>(i))) { n = cast<U32>(i); } } }
                if n >= count { return false; }
            }
            if key == 346 {
                u.x = 0.0; u.y = 0.0;
                if n == 9 {
                    u.left = 0.0; u.top = 0.0; u.right = 1.0; u.bottom = 1.0;
                    u.w = 0.0; u.h = 0.0; u.pivot_x = 0.5; u.pivot_y = 0.5;
                } else {
                    if u.right > u.left && u.w <= 0.0 { u.w = ak_widget_default(u.kind).w; }
                    if u.bottom > u.top && u.h <= 0.0 { u.h = ak_widget_default(u.kind).h; }
                    u.left = cast<F32>(n%3)*0.5; u.top = cast<F32>(n/3)*0.5;
                    u.right = u.left; u.bottom = u.top; u.pivot_x = u.left; u.pivot_y = u.top;
                }
            } else { ak_widget_option(u,key-327,n); }
        } else {
            let mut num: AkTextNumber = ak_text_number(value,10);
            if key >= 334 { num = ak_text_number(value,16); }
            if !num.valid || num.value > 4294967295 { return false; }
            ak_widget_option(u,key-327,cast<U32>(num.value));
        }
        return ak_widget_valid(*u);
    }

    fn ak_widget_set(doc: &mut AkDocument, key: USize, value: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 || key < 300 || key > 349 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let kind: U32 = doc.live.scene.world.entities[slot].widget.kind;
        if kind == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if key == 300 {
            if !ak_widget_utf8(value) { return false; }
            next.scene.world.entities[slot].caption = ak_text_copy(value);
        } else if key == 301 {
            let mut id: AkEntityId = zero<AkEntityId>();
            if len(value) != 0 && !ak_widget_match(value,"none") && !ak_widget_match(value,"0") {
                id = ak_family_find(&next.scene.world,value,ak_text_number(value,10).valid);
                if id.index == 0 { return ak_edit_fail(doc,"Missing UI receiver",value,0); }
            }
            next.scene.world.entities[slot].receiver = id;
        } else if !ak_widget_change(&mut next.scene.world.entities[slot].widget,key,value) {
            return ak_edit_fail(doc,"Invalid UI property",value,0);
        }
        return ak_edit_apply(doc,move next,kind == 9 && key == 300,false);
    }

    fn ak_widget_command(doc: &mut AkDocument, command: Slice<U8>, arg: Slice<U8>) -> Bool {
        for i in 1..10 {
            if ak_widget_match(command,ak_widget_name(cast<U32>(i))) { return ak_widget_add(doc,cast<U32>(i),arg,utf8_bytes("")); }
        }
        if !ak_widget_match(command,"set") { return false; }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let prop: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let key: Slice<U8> = slice(&arg,prop.start,prop.count);
        ak_scene_skip_space(arg,&mut cursor);
        let value: Slice<U8> = slice(&arg,cursor.next,len(arg)-cursor.next);
        if ak_widget_match(key,"rect") { return ak_widget_set(doc,347,value); }
        if ak_widget_match(key,"anchors") { return ak_widget_set(doc,348,value); }
        if ak_widget_match(key,"range") { return ak_widget_set(doc,349,value); }
        if ak_widget_match(key,"preset") { return ak_widget_set(doc,346,value); }
        if ak_widget_match(key,"image") { return ak_widget_set(doc,300,value); }
        for i in 300..346 {
            let mut label: Buffer<U8> = ak_text_copy(utf8_bytes(ak_widget_label(i)));
            for j in 0..len(&label) { if label[j] == 32 { label[j] = 95; } }
            if len(key) != len(&label) { continue; }
            let mut same: Bool = true;
            for j in 0..len(key) { if ak_asset_lower(key[j]) != ak_asset_lower(label[j]) { same = false; break; } }
            if same { return ak_widget_set(doc,i,value); }
        }
        return false;
    }
}
