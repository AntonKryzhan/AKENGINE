module ak.editor.workspace
import ak.editor.node_menu

native {
    record AkPanelRows repr(C) { entries: Buffer<USize>; fields: Buffer<USize>; }

    fn ak_tool_active(app: &AkEditor, id: USize) -> Bool {
        if id == 14 { return app.view.snap; }
        if id == 21 { return !app.view.local; }
        if id == 22 { return app.view.local; }
        if id == 23 { return app.view.ortho; }
        if id == 24 { return !app.view.ortho; }
        return cast<USize>(app.view.tool) == id || app.pending == cast<U32>(id)+1;
    }

    fn ak_ui_field(canvas: &mut AkCanvas, r: AkRect, app: &AkEditor) -> Unit {
        ak_rect(&mut canvas.frame,r,0xff162236);
        ak_rect(&mut canvas.frame,AkRect(r.x,r.y+r.h-2,r.w,2),0xff68aaff);
        let mut start: USize = app.caret.at;
        let mut width: I32 = 0;
        let text: Slice<U8> = slice(&app.text,0,len(&app.text));
        while start > 0 {
            let k: USize = ak_text_before(&app.text,start);
            let cp: Utf8Step = utf8_next(text,k);
            let at: USize = ak_ui_glyph(canvas,cp.codepoint,16);
            width = width+canvas.glyphs[at].glyph.advance64;
            if width/64 > r.w-16 { break; }
            start = k;
        }
        let mut end: USize = start;
        let mut x: I32 = 0;
        let mut caret: I32 = r.x+6;
        while end < len(text) && x/64 < r.w-12 {
            let cp: Utf8Step = utf8_next(text,end);
            let at: USize = ak_ui_glyph(canvas,cp.codepoint,16);
            let before: I32 = (x+32)/64;
            x = x+canvas.glyphs[at].glyph.advance64;
            let mut after: I32 = (x+32)/64;
            if after > r.w-10 { after = r.w-10; }
            if (end < app.caret.anchor) != (end < app.caret.at) {
                ak_rect(&mut canvas.frame,AkRect(r.x+6+before,r.y+3,after-before,r.h-6),0xff2e5e9c);
            }
            if cp.valid { end = cp.next; } else { end = end+1; }
            if end == app.caret.at { caret = r.x+6+after; }
        }
        ak_ui_text(canvas,AkRect(r.x+6,r.y,r.w-10,r.h),slice(&app.text,start,end-start),16,0xffffffff);
        ak_rect(&mut canvas.frame,AkRect(caret,r.y+5,1,r.h-10),0xff68aaff);
    }

    fn ak_palette_rect(layout: AkWorkspace) -> AkRect {
        let mut width: I32 = layout.width-56;
        if width > 620 { width = 620; }
        let mut rows: I32 = (layout.height-150)/30;
        if rows > 10 { rows = 10; }
        if rows < 1 { rows = 1; }
        return AkRect((layout.width-width)/2,42,width,rows*30+84);
    }

    fn ak_palette_first(box_: AkRect, palette: AkPalette) -> USize {
        let capacity: USize = cast<USize>((box_.h-84)/30);
        return saturating_sub(palette.selected+1,capacity);
    }

    fn ak_palette_draw(canvas: &mut AkCanvas, layout: AkWorkspace, app: &AkEditor) -> Unit {
        let box_: AkRect = ak_palette_rect(layout);
        ak_rect(&mut canvas.frame,AkRect(box_.x-3,box_.y-3,box_.w+6,box_.h+6),0xff0a131b);
        ak_rect(&mut canvas.frame,box_,0xff262b34);
        ak_label(canvas,AkRect(box_.x+16,box_.y,box_.w-32,35),"COMMANDS      Ctrl+K",0xff94beff);
        ak_ui_field(canvas,AkRect(box_.x+12,box_.y+35,box_.w-24,31),app);
        let first: USize = ak_palette_first(box_,app.palette);
        if app.palette.count == 0 { ak_label(canvas,AkRect(box_.x+18,box_.y+74,box_.w-36,28),"No commands found",0xff9aa9be); }
        for row in 0..cast<USize>((box_.h-84)/30) {
            let index: USize = first+row;
            if index >= app.palette.count { break; }
            let y: I32 = box_.y+74+cast<I32>(row)*30;
            let id: U32 = app.palette.ids[index];
            if index == app.palette.selected {
                ak_rect(&mut canvas.frame,AkRect(box_.x+12,y,box_.w-24,29),0xff2f578a);
            }
            ak_label(canvas,AkRect(box_.x+20,y,167,29),ak_palette_title(id),0xfff0f7ff);
            ak_label(canvas,AkRect(box_.x+190,y,box_.w-322,29),ak_command_name(id),0xffa6bfd0);
            ak_label(canvas,AkRect(box_.x+box_.w-126,y,110,29),ak_palette_shortcut(id),0xffaee6dd);
        }
    }

    fn ak_palette_press(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32) -> Unit {
        let box_: AkRect = ak_palette_rect(layout);
        if !ak_rect_hit(box_,x,y) { app.field_ = 0; return; }
        if y >= box_.y+74 && y < box_.y+box_.h-10 {
            let row: USize = cast<USize>((y-box_.y-74)/30);
            let index: USize = ak_palette_first(box_,app.palette)+row;
            ak_palette_execute(app,index);
        }
    }

    fn ak_panel_match(name: Slice<U8>, app: &AkEditor) -> Bool {
        if app.field_ == 34 { return ak_text_contains(name,slice(&app.text,0,len(&app.text))); }
        return ak_text_contains(name,slice(&app.filter,0,len(&app.filter)));
    }

    fn ak_tree_match(e: &AkEntity, q: &Buffer<U8>) -> Bool {
        let name: Slice<U8> = slice(&e.name,0,len(&e.name));
        if len(q) < 3 || (q[0] != 116 && q[0] != 84) || q[1] != 58 { return ak_text_contains(name,slice(q,0,len(q))); }
        let mut end: USize = 2;
        while end < len(q) && q[end] != 32 { end = end+1; }
        let kind: Slice<U8> = slice(q,2,end-2);
        while end < len(q) && q[end] == 32 { end = end+1; }
        if !ak_text_contains(name,slice(q,end,len(q)-end)) { return false; }
        return (e.life.profile.capacity != 0 && ak_text_contains(utf8_bytes("Pool"),kind)) ||
            ((e.components & 16) != 0 && ak_text_contains(utf8_bytes("MeshRenderer"),kind)) ||
            ((e.components & 4) != 0 && ak_text_contains(utf8_bytes("Camera"),kind)) ||
            ((e.components & 8) != 0 && ak_text_contains(utf8_bytes("Light"),kind)) ||
            ((e.components & 64) != 0 && ak_text_contains(utf8_bytes("Sprite"),kind)) ||
            (e.widget.kind != 0 && ak_text_contains(utf8_bytes("UI"),kind)) ||
            (len(&e.prefab) != 0 && ak_text_contains(utf8_bytes("Prefab"),kind)) ||
            (e.script.kind != 0 && ak_text_contains(utf8_bytes("Script"),kind));
    }

    fn ak_family_folded(app: &AkEditor, key: U32) -> Bool {
        let i: USize = cast<USize>(key);
        return i != 0 && i < len(&app.folded) && app.folded[i].index == key &&
            app.folded[i].generation == app.doc.live.scene.world.slots[i-1].generation;
    }

    fn ak_family_indent(depth: U32, width: I32) -> I32 {
        let mut offset: I32 = cast<I32>(depth)*14;
        if offset > width/2 { offset = width/2; }
        return offset;
    }

    fn ak_section(id: USize) -> Utf8 {
        let names: Array<Utf8,19> = array<Array<Utf8,19>>("Object","Transform","Mesh Renderer","Camera","Light","Sprite",
            "Material","Animation","Particles","Behaviour","Physics","World cell","Bounds","Rect Transform","Health","Weapon","Object Pool","Scripts","World Region");
        return names[id];
    }

    fn ak_field_section(f: USize) -> USize {
        if f == 1 { return 0; }
        if f <= 10 { return 1; }
        if f <= 13 { return 11; }
        if f <= 17 || f == 66 { return 3; }
        if f <= 25 { return 4; }
        if f <= 27 { return 2; }
        if f <= 33 { return 12; }
        if f <= 48 || (f >= 132 && f <= 146) { return 10; }
        if f <= 65 { return 5; }
        if f <= 76 { return 9; }
        if f <= 80 || (f >= 112 && f <= 131) { return 7; }
        if f <= 101 { return 8; }
        return 6;
    }

    fn ak_inspect_match(app: &AkEditor, label: Utf8) -> Bool {
        if app.field_ == 701 { return ak_text_contains(utf8_bytes(label),slice(&app.text,0,len(&app.text))); }
        return ak_text_contains(utf8_bytes(label),slice(&app.desk.properties,0,len(&app.desk.properties)));
    }

    fn ak_property_caption(f: USize) -> Utf8 {
        if f == 2 { return "Position"; }
        if f == 5 { return "Rotation"; }
        if f == 8 { return "Scale"; }
        if (f >= 37 && f <= 48) || (f >= 132 && f <= 146) { return ak_body_label(f); }
        return ak_property_label(f);
    }

    fn ak_inspect_filtering(app: &AkEditor) -> Bool {
        if app.field_ == 701 { return len(&app.text) != 0; }
        return len(&app.desk.properties) != 0;
    }

    fn ak_inspect_groups(app: &AkEditor, rows: &mut AkPanelRows) -> Unit {
        let mut result: Buffer<USize> = buffer<USize>(0);
        let filter: Bool = ak_inspect_filtering(app);
        if ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) == 0 { return; }
        let entity: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        for section in 0..19 {
            if section == 7 && (entity.modules & U32(262144)) != 0 { continue; }
            if section == 13 && entity.widget.kind != 0 {
                if !filter || ak_inspect_match(app,"Rect Transform") { push(&mut result,USize(913)); }
                continue;
            }
            if section == 9 && entity.script.kind == 0 { continue; }
            if section == 8 && entity.emitter.mode == 0 { continue; }
            if section == 6 && !entity.surface.enabled { continue; }
            if section == 10 && ak_physics_body_slot(&app.doc.live.scene.physics,app.doc.live.selected) >= len(&app.doc.live.scene.physics.bodies) { continue; }
            if (section == 11 || section == 12) && (entity.modules & (U32(1) << cast<U32>(section))) == 0 { continue; }
            if section >= 14 {
                if section == 14 || section == 15 || section == 18 {
                    if section == 18 && entity.region.mode == 0 { continue; }
                    if (section == 14 && entity.health.maximum == 0.0) || (section == 15 && entity.weapon.magazine == 0) { continue; }
                    let mut first: USize = 282; let mut count: USize = 12;
                    if section == 15 { first = 850; count = 25; }
                    if section == 18 { first = 820; count = 7; }
                    let all: Bool = !filter || ak_inspect_match(app,ak_section(section));
                    let mut shown: Bool = false;
                    for k in 0..count {
                        let mut f: USize = first+k;
                        if section == 18 && k != 0 {
                            let kind: U32 = entity.region.mode & ~U32(8);
                            if kind == 4 || (kind == 1 && (f == 824 || f == 825)) || (kind == 2 && f <= 823) { continue; }
                        }
                        if k == 24 { f = 886; }
                        if !all && !ak_inspect_match(app,ak_stat_label(f)) { continue; }
                        if !shown { push(&mut result,900+section); shown = true; }
                        if filter || (app.desk.groups & (U32(1) << cast<U32>(section))) == 0 { push(&mut result,f); }
                    }
                    continue;
                }
                if ((section == 16 && entity.life.profile.capacity != 0) || (section == 17 && len(&entity.behaviours) != 0)) &&
                    (!filter || ak_inspect_match(app,ak_section(section))) { push(&mut result,900+section); }
                continue;
            }
            let mut shown: Bool = false;
            let closed: Bool = !filter && (app.desk.groups & (U32(1) << cast<U32>(section))) != 0;
            let all: Bool = !filter || ak_inspect_match(app,ak_section(section));
            for i in 0..len(&rows.fields) {
                let f: USize = rows.fields[i];
                if ak_field_section(f) != section || (section == 1 && (f-2)%3 != 0) { continue; }
                if !all && !ak_inspect_match(app,ak_property_caption(f)) {
                    if section != 1 || (!ak_inspect_match(app,ak_property_label(f)) &&
                        !ak_inspect_match(app,ak_property_label(f+1)) && !ak_inspect_match(app,ak_property_label(f+2))) { continue; }
                }
                if !shown && section != 0 { push(&mut result,900+section); }
                shown = true;
                if !closed { push(&mut result,f); }
            }
            if section == 3 && shown && !closed && !filter {
                for j in 0..4 { push(&mut result,896+j); }
            }
        }
        rows.fields = move result;
    }

    fn ak_axis_box(row: AkRect, i: USize) -> AkRect {
        let label: I32 = ak_desk_clamp(row.w/4,62,86);
        let w: I32 = (row.w-label-5)/3;
        return AkRect(row.x+label+cast<I32>(i)*w,row.y+2,w-2,24);
    }

    fn ak_transform_row(c: &mut AkCanvas, app: &AkEditor, e: &AkEntity, row: AkRect, f: USize) -> Unit {
        let colors: Array<U32,3> = array<Array<U32,3>>(0xffff8588,0xff8ad99b,0xff75b9ff);
        let axes: Array<Utf8,3> = array<Array<Utf8,3>>("X","Y","Z");
        ak_ink(c,AkRect(row.x+4,row.y,row.w/4,28),ak_property_caption(f),0xffbdc4d1);
        for i in 0..3 {
            let box_: AkRect = ak_axis_box(row,i);
            let input: AkRect = AkRect(box_.x+16,box_.y,box_.w-16,box_.h);
            ak_chrome_box(c,box_,0xff171a20);
            ak_ink(c,AkRect(box_.x+4,box_.y,13,24),axes[i],colors[i]);
            if app.field_ == f+i { ak_ui_field(c,input,app); }
            else {
                let value: Buffer<U8> = ak_property_text(e,f+i,true);
                ak_ui_text(c,AkRect(input.x+2,input.y,input.w-4,24),slice(&value,0,len(&value)),14,0xffe6ebf4);
            }
        }
    }

    fn ak_transform_press(app: &mut AkEditor, row: AkRect, x: I32, f: USize) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return; }
        for i in 0..3 {
            let r: AkRect = ak_axis_box(row,i);
            if x < r.x || x >= r.x+r.w { continue; }
            if x >= r.x+16 { ak_editor_begin_text(app,f+i); return; }
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            let mut drag: AkDrag = ak_drag_begin(app.view,1,cast<F32>(x),0.0);
            drag.id = id; drag.axis = 10+f+i;
            drag.view.tool = 18+cast<U32>((f-2)/3);
            drag.transform = e.transform; drag.position = e.position; drag.bounds = e.bounds; drag.components = e.components;
            app.drag = drag;
            return;
        }
    }

    fn ak_transform_slide(app: &mut AkEditor, x: I32, finish: Bool) -> Unit {
        let old: AkDrag = app.drag;
        if ak_ecs_row(&app.doc.live.scene.world,old.id) == 0 { app.drag = zero<AkDrag>(); return; }
        let f: USize = old.axis-10;
        {
        let e: &mut AkEntity = &mut app.doc.live.scene.world.entities[cast<USize>(old.id.index)-1];
        ak_drag_restore(e,old);
        let mut speed: F64 = 0.02;
        if f >= 5 && f <= 7 { speed = 0.5; }
        if f >= 8 { speed = 0.01; }
        let mods: U32 = ak_input_modifiers(&app.input);
        if (mods & 2) != 0 { speed = speed*0.1; }
        if (mods & 1) != 0 { speed = speed*10.0; }
        let delta: F64 = cast<F64>(x)-cast<F64>(old.x);
        let mut value: F64 = ak_property_real(&*e,f)+delta*speed;
        if f >= 8 && abs(value) < 0.0001 { value = 0.0001; }
        let s: Buffer<U8> = ak_property_decimal(value,false);
        app.drag.changed = delta != 0.0 && ak_property_write(e,f,slice(&s,0,len(&s)));
        }
        if finish { ak_editor_finish_drag(app); }
    }

    fn ak_search_box(c: &mut AkCanvas, app: &AkEditor, r: AkRect, id: USize, value: &Buffer<U8>, hint: Utf8) -> Unit {
        if r.w < 32 { return; }
        if app.field_ == id { ak_ui_field(c,r,app); return; }
        ak_chrome_box(c,r,0xff171a20);
        ak_symbol(c,r.x+5,r.y+(r.h-16)/2,91,0xff8e99a9);
        let text: AkRect = AkRect(r.x+27,r.y,r.w-50,r.h);
        if len(value) == 0 { ak_ink(c,text,hint,0xff96a0b0); }
        else {
            ak_ui_text(c,text,slice(value,0,len(value)),15,0xffdce6f4);
            ak_symbol(c,r.x+r.w-19,r.y+4,92,0xffa4afbe);
        }
    }

    fn ak_panel_rows(app: &AkEditor) -> AkPanelRows {
        let mut rows: AkPanelRows = zero<AkPanelRows>();
        let world: &AkWorld = &app.doc.live.scene.world;
        if app.files && app.browser.browse {
            push(&mut rows.entries,USize(0));
            if len(&app.browser.folder) != 0 { push(&mut rows.entries,USize(1)); }
            for i in 0..len(&app.browser.folders) { push(&mut rows.entries,i+2); }
        } else if app.files {
            if (app.browser.filter == 0 || app.browser.filter == 3) && len(&app.browser.folder) == 0 && (app.browser.kind == 0 || app.browser.kind == 2) {
                for i in 0..7 {
                    if ak_panel_match(utf8_bytes(ak_asset_primitive(i)),app) { push(&mut rows.entries,i); }
                }
            }
            for i in 0..len(&app.browser.order) {
                let key: USize = app.browser.order[i];
                let asset: &AkAsset = &app.manifest.records[key];
                if !ak_browser_in_folder(&app.browser,asset) || !ak_card_visible(&app.browser,key) { continue; }
                let mut matched: Bool = false;
                if app.field_ == 34 { matched = ak_card_matches(asset,slice(&app.text,0,len(&app.text))); }
                else { matched = ak_card_matches(asset,slice(&app.filter,0,len(&app.filter))); }
                if matched {
                    push(&mut rows.entries,key+7);
                }
            }
        } else {
            let mut hidden: U32 = 0;
            let filtered: Bool = (app.field_ == 34 && len(&app.text) != 0) || (app.field_ != 34 && len(&app.filter) != 0);
            for i in 0..len(&world.order) {
                let key: U32 = ak_tree_key(world,i);
                let at: USize = cast<USize>(key)-1;
                let family: AkFamily = world.entities[at].family;
                if family.detail != 0 || !ak_life_known(&world.entities[at]) { continue; }
                if !filtered && hidden != 0 && family.depth >= hidden { continue; }
                hidden = 0;
                if !filtered && ak_tree_children(family) != 0 && ak_family_folded(app,key) { hidden = family.depth+1; }
                if filtered {
                    if app.field_ == 34 {
                        if !ak_tree_match(&world.entities[at],&app.text) { continue; }
                    } else if !ak_tree_match(&world.entities[at],&app.filter) { continue; }
                }
                push(&mut rows.entries,cast<USize>(world.slots[at].row)-1);
            }
        }
        if app.media.panel != 0 {
            if app.media.panel == 5 {
                if ak_ecs_row(world,app.doc.live.selected) != 0 {
                    ak_fx_fields(&mut rows.fields,&world.entities[cast<USize>(app.doc.live.selected.index)-1],app.fx.tab);
                }
            } else if app.media.panel == 3 && app.ai.simulation {
                for f in 550..560 { push(&mut rows.fields,f); }
            } else if app.media.panel == 3 {
                for f in 500..506 { push(&mut rows.fields,f); }
                for f in 511..515 { push(&mut rows.fields,f); }
                if ak_ecs_row(world,app.doc.live.selected) != 0 {
                    push(&mut rows.fields,USize(506));
                    let source: U32 = world.entities[cast<USize>(app.doc.live.selected.index)-1].surface_nav.kind;
                    if source >= 1 && source <= 3 {
                        push(&mut rows.fields,USize(507)); push(&mut rows.fields,USize(508));
                        if source != 1 { push(&mut rows.fields,USize(509)); }
                    }
                    if source == 1 || source == 3 || source == 4 { push(&mut rows.fields,USize(510)); }
                }
            } else if app.media.panel == 4 {
                if ak_ai_selected(&app.doc,&app.ai) != 0 {
                    for f in 540..549 { push(&mut rows.fields,f); }
                    for f in 520..531 { push(&mut rows.fields,f); }
                }
            } else if app.media.panel == 1 {
                for f in 420..429 { if f != 428 || app.media.bus != 0 { push(&mut rows.fields,f); } }
                push(&mut rows.fields,USize(400));
                if ak_ecs_row(world,app.doc.live.selected) != 0 && len(&world.entities[cast<USize>(app.doc.live.selected.index)-1].clip) != 0 {
                    for f in 401..417 { push(&mut rows.fields,f); }
                }
            } else {
                for f in 430..436 { push(&mut rows.fields,f); }
            }
            return move rows;
        }
        if ak_ecs_row(world,app.doc.live.selected) != 0 {
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            if app.ui.open && !app.play.active && world.entities[slot].widget.kind != 0 {
                ak_widget_fields(&mut rows.fields,world.entities[slot].widget.kind);
                let n: USize = len(&rows.fields);
                resize(&mut rows.fields,n+1);
                for i in 1..n { rows.fields[n+1-i] = rows.fields[n-i]; }
                rows.fields[1] = 913;
                if (app.desk.groups & U32(8192)) != 0 { resize(&mut rows.fields,2); }
                return move rows;
            }
            for f in 1..34 {
                if f == 11 {
                    let mesh: USize = ak_edit_mesh(&app.doc,slot);
                    if mesh != 0 && len(&app.doc.library.meshes[mesh].rig.clips) != 0 {
                        for key in 77..81 { push(&mut rows.fields,key); }
                        for key in 112..122 {
                            if ak_property_present(&world.entities[slot],key) { push(&mut rows.fields,key); }
                        }
                    }
                    if mesh != 0 && len(&app.doc.library.meshes[mesh].rig.nodes) >= 3 {
                        for key in 122..130 {
                            if ak_property_present(&world.entities[slot],key) { push(&mut rows.fields,key); }
                        }
                    }
                    if mesh != 0 && len(&app.doc.library.meshes[mesh].rig.morph.targets) != 0 {
                        push(&mut rows.fields,USize(130)); push(&mut rows.fields,USize(131));
                    }
                    for key in 81..112 {
                        if ak_property_present(&world.entities[slot],key) { push(&mut rows.fields,key); }
                    }
                    if world.entities[slot].surface.enabled {
                        for key in 147..154 { push(&mut rows.fields,key); }
                    }
                    for key in 69..77 {
                        if ak_property_present(&world.entities[slot],key) { push(&mut rows.fields,key); }
                    }
                    for key in 49..67 {
                        if ak_property_present(&world.entities[slot],key) { push(&mut rows.fields,key); }
                    }
                    if (world.entities[slot].components & U32(64)) == 0 { push(&mut rows.fields,USize(132)); }
                    push(&mut rows.fields,USize(37));
                    let body: USize = ak_physics_body_slot(&app.doc.live.scene.physics,app.doc.live.selected);
                    if body < len(&app.doc.live.scene.physics.bodies) {
                        if ak_body_controller(&app.doc.live.scene,body) < len(&app.doc.live.scene.characters.controllers) {
                            for id in 133..147 { push(&mut rows.fields,id); }
                        }
                        for id in 38..49 { push(&mut rows.fields,id); }
                    }
                }
                if ak_property_present(&world.entities[slot],f) { push(&mut rows.fields,f); }
            }
        }
        ak_inspect_groups(app,&mut rows);
        return move rows;
    }

    fn ak_panel_capacity(rect: AkRect) -> USize {
        if rect.h < 29 { return 0; }
        return cast<USize>(rect.h/29);
    }

    fn ak_panel_limit(count: USize, rect: AkRect) -> USize {
        return saturating_sub(count,ak_panel_capacity(rect));
    }

    fn ak_panel_scroll(app: &mut AkEditor, layout: AkWorkspace, rows: &AkPanelRows) -> Unit {
        let limit: USize = ak_panel_limit(len(&rows.entries),layout.list);
        let property_limit: USize = ak_panel_limit(len(&rows.fields),layout.properties);
        if app.hierarchy > limit { app.hierarchy = limit; }
        if app.inspector > property_limit { app.inspector = property_limit; }
        if app.reveal && !app.files {
            let capacity: USize = ak_panel_capacity(layout.list);
            let selected: USize = cast<USize>(ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected));
            for i in 0..len(&rows.entries) {
                if rows.entries[i]+1 != selected { continue; }
                if i < app.hierarchy { app.hierarchy = i; }
                else if i >= app.hierarchy+capacity { app.hierarchy = i+1-capacity; }
                break;
            }
            app.reveal = false;
        }
    }

    fn ak_scroll_thumb(r: AkRect, at: USize, count: USize, visible: USize) -> AkRect {
        if count <= visible || visible == 0 || r.w < 18 || r.h < 29 { return zero<AkRect>(); }
        let h: I32 = ak_desk_clamp(cast<I32>(visible*cast<USize>(r.h)/count),24,r.h-3);
        let y: I32 = ak_desk_clamp(cast<I32>(at*cast<USize>(r.h-h)/(count-visible)),0,r.h-h);
        return AkRect(r.x+r.w-14,r.y+y,14,h);
    }

    fn ak_scroll_draw(frame: &mut AkFrameBuffer, r: AkRect, at: USize, count: USize, visible: USize) -> Unit {
        let thumb: AkRect = ak_scroll_thumb(r,at,count,visible);
        if thumb.w == 0 { return; }
        ak_rect(frame,AkRect(thumb.x,r.y,14,r.h),0xff171c24);
        ak_rect(frame,AkRect(thumb.x+2,thumb.y,10,thumb.h),0xff65788d);
        for j in 0..3 {
            ak_rect(frame,AkRect(thumb.x+4,thumb.y+thumb.h/2-3+cast<I32>(j)*3,6,1),0xffc7d6e5);
        }
    }

    fn ak_panel_bar(frame: &mut AkFrameBuffer, r: AkRect, at: USize, count: USize) -> Unit {
        ak_scroll_draw(frame,r,at,count,ak_panel_capacity(r));
    }

    fn ak_panel_hierarchy(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace, rows: &AkPanelRows) -> Unit {
        let mut a: U32 = 0xff272b33; let mut b: U32 = 0xff1d2027;
        if app.files { a = 0xff1d2027; b = 0xff272b33; }
        ak_rect(&mut canvas.frame,layout.scene,a); ak_rect(&mut canvas.frame,layout.files,b);
        ak_ink_center(canvas,layout.scene,utf8_bytes("Hierarchy"),15,0xffe2e7ee);
        ak_ink_center(canvas,layout.files,utf8_bytes("Assets"),15,0xffc6cdda);
        if app.files { ak_rect(&mut canvas.frame,AkRect(layout.files.x,64,layout.files.w,2),0xff589eff); }
        else { ak_rect(&mut canvas.frame,AkRect(0,64,layout.scene.w,2),0xff589eff); }
        ak_search_box(canvas,app,layout.search,34,&app.filter,"Search   Ctrl+F");
        let r: AkRect = layout.list;
        for i in 0..ak_panel_capacity(r) {
            if i+app.hierarchy >= len(&rows.entries) { break; }
            let key: USize = rows.entries[i+app.hierarchy];
            let y: I32 = r.y+cast<I32>(i)*29;
            let mut name: AkRect = AkRect(r.x+31,y,r.w-38,28);
            let mut color: U32 = 0xffc7d4e4;
            if app.files && app.browser.browse {
                if key == 0 { ak_label(canvas,name,"All assets",0xff94beff); }
                else if key == 1 { ak_label(canvas,name,"..   Parent folder",0xff94beff); }
                else {
                    let entry: AkFolderRow = app.browser.folders[key-2];
                    let mut start: USize = len(&app.browser.folder);
                    if start != 0 { start = start+1; }
                    ak_label(canvas,AkRect(10,y,19,28),">",0xfff0cc88);
                    ak_ui_text(canvas,AkRect(name.x,y,name.w-38,28),slice(&app.manifest.records[entry.index].source,start,entry.end-start),15,0xfff0cc88);
                    let mut count: Buffer<U8> = buffer<U8>(0);
                    ak_text_unsigned(&mut count,cast<U64>(entry.count));
                    ak_ui_text(canvas,AkRect(r.x+r.w-41,y,37,28),slice(&count,0,len(&count)),14,0xff91a9c1);
                }
            } else if app.files {
                if key+1 == app.browser.selected { ak_rect(&mut canvas.frame,AkRect(r.x,y,r.w,28),0xff275589); }
                if key < 7 { ak_label(canvas,name,ak_asset_primitive(key),0xff77e3c9); ak_label(canvas,AkRect(10,y,19,28),"M",0xff77e3c9); }
                else {
                    let asset: &AkAsset = &app.manifest.records[key-7];
                    if asset.kind == 2 || asset.kind == 4 { color = 0xff8fc8fe; }
                    if asset.kind == 11 { color = 0xffc6a9ff; }
                    if asset.kind == 3 { color = 0xffffc480; }
                    if asset.risk || asset.duplicate { color = 0xffffb565; }
                    let icons: Array<Utf8,14> = array<Array<Utf8,14>>("?","S","M","T","A","W","G","D","F","C","B","P","?","PC");
                    let mut icon: USize = cast<USize>(asset.kind);
                    if icon >= len(&icons) { icon = 0; }
                    ak_label(canvas,AkRect(10,y,19,28),icons[icon],color);
                    let mut skip: USize = 0;
                    if len(&app.browser.folder) != 0 { skip = len(&app.browser.folder)+1; }
                    ak_ui_text(canvas,name,slice(&asset.source,skip,len(&asset.source)-skip),15,color);
                }
            } else {
                let id: U32 = app.doc.live.scene.world.order[key];
                let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id)-1];
                if ak_selected(&app.selection,&app.doc.live,id) {
                    ak_rect(&mut canvas.frame,AkRect(r.x,y,r.w,28),0xff275589);
                    ak_rect(&mut canvas.frame,AkRect(r.x,y,3,28),0xff77bcff);
                    color = 0xfff3f8ff;
                }
                let indent: I32 = ak_family_indent(e.family.depth,r.w);
                name.x = r.x+41+indent; name.w = r.w-48-indent;
                let icon: AkRect = AkRect(r.x+22+indent,y,18,28);
                if ak_tree_children(e.family) != 0 {
                    let mut arrow: U32 = 93;
                    if ak_family_folded(app,id) { arrow = 111; }
                    ak_symbol(canvas,r.x+5+indent,y+6,arrow,0xffaec0d6);
                } else if indent > 0 { ak_rect(&mut canvas.frame,AkRect(r.x+11+indent,y+13,6,1),0xff59728b); }
                let mut shape: U32 = 95; let mut tint: U32 = 0xffa1abba;
                if len(&e.prefab) != 0 { shape = 114; tint = 0xff9cadff; }
                else if e.widget.kind != 0 { shape = 98; tint = 0xff82dfa9; }
                else if (e.components & 64) != 0 { shape = 113; tint = 0xffffc786; }
                else if (e.components & 16) != 0 { tint = 0xff80d2cf; }
                else if (e.components & 4) != 0 { shape = 96; tint = 0xff91bcff; }
                else if (e.components & 8) != 0 { shape = 97; tint = 0xffffd477; }
                if e.life.profile.capacity != 0 { tint = 0xff78c2ff; }
                if e.life.state == 4 { tint = 0xffffbd73; }
                ak_symbol(canvas,icon.x-2,y+6,shape,tint);
                ak_ui_text(canvas,name,slice(&e.name,0,len(&e.name)),15,color);
            }
        }
        ak_panel_bar(&mut canvas.frame,r,app.hierarchy,len(&rows.entries));
    }

    fn ak_camera_mini(c: &mut AkCanvas, app: &mut AkEditor, r: AkRect, row: USize) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        let now: U64 = os_monotonic_ns();
        let delta: U64 = saturating_sub(now,app.preview_time);
        let world: &AkWorld = &app.doc.live.scene.world;
        let stale: Bool = app.preview_id.index != id.index || app.preview_id.generation != id.generation ||
            app.preview_asset != app.doc.library.generation || app.preview_revision != app.doc.live.revision;
        if stale || (app.play.active && !app.play.paused && delta >= 300000000) {
            if !ak_frame_resize(&mut app.preview,192,108) { return; }
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            let angle: F32 = ak_math_clamp(e.camera.fov,1.0,179.0)*0.00872664626;
            let t: F32 = sin(angle)/cos(angle);
            let q: AkQuat = ak_transform_quat_from_euler(e.transform.value.rotation);
            let mut camera: AkRasterCamera = AkRasterCamera(ak_ecs_position(e),ak_akari_inverse(q),t*1.7777778,t,e.camera.near,e.camera.far,true,false,0);
            let mut pass_: AkRasterPass = zero<AkRasterPass>();
            if e.ortho_height > 0.0 {
                camera.view = AkQuat(-0.70710678,0.0,0.0,0.70710678);
                camera.tangent_y = e.ortho_height*0.5; camera.tangent_x = camera.tangent_y*1.7777778;
                camera.canvas = true; pass_.orthographic = true;
            }
            ak_raster_scene_layers(&mut app.preview,world,camera,&app.doc.library,&mut pass_,false);
            app.preview_id = id; app.preview_time = now;
            app.preview_asset = app.doc.library.generation; app.preview_revision = app.doc.live.revision;
        }
        ak_rect(&mut c.frame,r,0xff12161e);
        let start: USize = saturating_sub(row*29,USize(4));
        let end: USize = (row+1)*29-4;
        let mut h: USize = end-start;
        if end > 108 { h = 108-start; }
        let mut top: I32 = r.y; if row == 0 { top = top+4; }
        ak_editor_bitmap(&mut c.frame,r.x+(r.w-192)/2,top,192,h,&app.preview.pixels,start*192);
    }

    fn ak_panel_inspector(canvas: &mut AkCanvas, app: &mut AkEditor, layout: AkWorkspace, rows: &AkPanelRows) -> Unit {
        let mut r: AkRect = layout.properties;
        r.w = r.w-13;
        ak_ink(canvas,AkRect(r.x+5,64,r.w-70,29),"Inspector",0xffecf1f8);
        ak_rect(&mut canvas.frame,AkRect(r.x-7,64,92,2),0xff609fff);
        if app.media.panel == 0 && !app.ui.open {
            ak_search_box(canvas,app,layout.inspect,701,&app.desk.properties,"Filter properties");
        } else if app.media.panel == 3 && app.ai.simulation { ak_ink(canvas,layout.inspect,"Scene   /   Simulation LOD",0xff92aac4); }
        else { ak_ink(canvas,layout.inspect,"Component properties",0xff92aac4); }
        if app.media.panel == 0 && !app.ui.open && ak_command_enabled(&app.doc,17) {
            ak_chrome_box(canvas,layout.add,0xff373e49);
            ak_ink_center(canvas,layout.add,utf8_bytes("+    Add Component"),15,0xffe1e9f5);
        }
        if len(&rows.fields) == 0 {
            let mut empty: Utf8 = "Select an object to inspect";
            if ak_inspect_filtering(app) { empty = "No matching properties"; }
            ak_ink(canvas,AkRect(r.x+4,r.y,r.w-8,28),empty,0xff93a2b8);
            return;
        }
        if app.media.panel != 0 {
            for i in 0..ak_panel_capacity(r) {
                if i+app.inspector >= len(&rows.fields) { break; }
                let f: USize = rows.fields[i+app.inspector];
                let y: I32 = r.y+cast<I32>(i)*29;
                let box_: AkRect = AkRect(r.x+90,y,r.w-95,26);
                let mut color: U32 = 0xff90ddc9;
                if f < 420 { color = 0xffffc38e; }
                if app.media.panel == 5 { ak_label(canvas,AkRect(r.x+4,y,85,26),ak_fx_label(f),color); }
                else if f >= 500 { ak_label(canvas,AkRect(r.x+4,y,85,26),ak_ai_label(f),color); }
                else { ak_label(canvas,AkRect(r.x+4,y,85,26),ak_media_label(f),color); }
                if app.field_ == f { ak_ui_field(canvas,box_,app); }
                else {
                    let mut value: Buffer<U8> = buffer<U8>(0);
                    if app.media.panel == 5 { value = ak_fx_field(&app.doc,f,true); }
                    else if f >= 500 { value = ak_ai_field(&app.doc,&app.ai,f,true); }
                    else if app.play.active && f == 433 {
                        value = ak_property_decimal(cast<F64>(app.play.media.cursor)/48000.0,true);
                    } else if app.play.active && f == 434 && ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 {
                        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
                        value = ak_property_decimal(ak_media_default_key(&app.doc.live.scene.world.entities[at],app.media.lane,app.play.media.cursor),true);
                    } else { value = ak_media_text(&app.doc,&app.media,f,true); }
                    ak_chrome_box(canvas,box_,0xff171a20);
                    ak_ui_text(canvas,AkRect(box_.x+6,y,box_.w-10,26),slice(&value,0,len(&value)),16,0xffedf5f9);
                }
            }
            ak_panel_bar(&mut canvas.frame,layout.properties,app.inspector,len(&rows.fields));
            return;
        }
        let entity: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        for i in 0..ak_panel_capacity(r) {
            if i+app.inspector >= len(&rows.fields) { break; }
            let field_: USize = rows.fields[i+app.inspector];
            let y: I32 = r.y+cast<I32>(i)*29;
            let box_: AkRect = AkRect(r.x+90,y,r.w-95,26);
            if field_ >= 900 {
                let section: USize = field_-900;
                ak_rect(&mut canvas.frame,AkRect(r.x-6,y,r.w+9,27),0xff303640);
                let mut shape: U32 = 93;
                if !ak_inspect_filtering(app) && (app.desk.groups & (U32(1) << cast<U32>(section))) != 0 { shape = 111; }
                ak_symbol(canvas,r.x,y+6,shape,0xffbdc7d7);
                if ak_module_header(section) {
                    let mut right: I32 = r.x+r.w-25;
                    ak_ink_center(canvas,AkRect(right,y,24,27),utf8_bytes("x"),16,0xffffa992);
                    if ak_module_panel(section) {
                        right = right-42;
                        ak_ink_center(canvas,AkRect(right,y,41,27),utf8_bytes("Edit"),14,0xff8bcaff);
                    }
                    if ak_module_switch(section) {
                        right = right-39;
                        let mut off: Bool = (entity.modules & (U32(1) << cast<U32>(section))) != 0;
                        if section == 18 { off = (entity.region.mode & U32(8)) != 0; }
                        if off { ak_ink_center(canvas,AkRect(right,y,38,27),utf8_bytes("Off"),14,0xffffad83); }
                        else { ak_ink_center(canvas,AkRect(right,y,38,27),utf8_bytes("On"),14,0xff80e2c6); }
                    }
                    ak_ink(canvas,AkRect(r.x+23,y,right-r.x-25,27),ak_section(section),0xffe4ebf6);
                } else { ak_ink(canvas,AkRect(r.x+23,y,r.w-59,27),ak_section(section),0xffe4ebf6); }
                if section == 1 { ak_ink(canvas,AkRect(r.x+r.w-29,y-2,27,26),"...",0xffced7e5); }
                continue;
            }
            if field_ >= 896 && field_ <= 899 {
                ak_camera_mini(canvas,app,AkRect(r.x,y,r.w,29),field_-896);
                continue;
            }
            if ak_inspect_stat(field_) {
                let title: I32 = ak_desk_clamp(r.w/2,98,133);
                ak_ink(canvas,AkRect(r.x+4,y,title-5,26),ak_stat_label(field_),0xffb5c6db);
                let cell: AkRect = AkRect(r.x+title,y,r.w-title-5,26);
                if app.field_ == field_ { ak_ui_field(canvas,cell,app); }
                else {
                    let stat: Buffer<U8> = ak_stat_text(entity,field_);
                    ak_chrome_box(canvas,cell,0xff19202a);
                    let mut width: I32 = cell.w-8;
                    if field_ == 820 { width = width-18; ak_symbol(canvas,cell.x+cell.w-20,y+5,93,0xff9bddd7); }
                    ak_ui_text(canvas,AkRect(cell.x+6,y,width,26),slice(&stat,0,len(&stat)),15,0xff9bddd7);
                }
                continue;
            }
            if field_ >= 2 && field_ <= 10 { ak_transform_row(canvas,app,entity,AkRect(r.x,y,r.w,29),field_); continue; }
            let label: AkRect = AkRect(r.x+4,y,85,26);
            if field_ == 300 && entity.widget.kind == 9 { ak_ink(canvas,label,"Source",0xff90ddc9); }
            else if field_ >= 300 { ak_ink(canvas,label,ak_widget_label(field_),0xff90ddc9); }
            else if (field_ >= 37 && field_ <= 48) || (field_ >= 132 && field_ <= 146) { ak_ink(canvas,label,ak_body_label(field_),0xff90ddc9); }
            else { ak_ink(canvas,label,ak_property_label(field_),0xffaebed0); }
            if app.field_ == field_ { ak_ui_field(canvas,box_,app); }
            else {
                let mut value: Buffer<U8> = buffer<U8>(0);
                if field_ >= 300 { value = ak_widget_edit_text(entity,field_,true); }
                else if (field_ >= 37 && field_ <= 48) || (field_ >= 132 && field_ <= 146) { value = ak_body_text(&app.doc,field_,true); }
                else { value = ak_property_text(entity,field_,true); }
                if field_ == 78 {
                    let mesh: USize = ak_edit_mesh(&app.doc,cast<USize>(app.doc.live.selected.index)-1);
                    let clip: USize = cast<USize>(entity.playback.clip);
                    if mesh != 0 && clip < len(&app.doc.library.meshes[mesh].rig.clips) {
                        let track: &AkClip = &app.doc.library.meshes[mesh].rig.clips[clip];
                        ak_text_append(&mut value,utf8_bytes("  "));
                        ak_text_append(&mut value,slice(&track.name,0,len(&track.name)));
                        ak_text_append(&mut value,utf8_bytes("  "));
                        let duration: Buffer<U8> = ak_property_decimal(cast<F64>(track.duration),true);
                        ak_text_append(&mut value,slice(&duration,0,len(&duration)));
                        push(&mut value,U8(115));
                    }
                }
                ak_chrome_box(canvas,box_,0xff171a20);
                if field_ >= 334 && field_ <= 339 {
                    let colors: Array<U32,13> = ak_widget_options(entity.widget);
                    ak_rect(&mut canvas.frame,AkRect(box_.x+box_.w-23,y+4,18,18),colors[field_-327] | 0xff000000);
                }
                let mut span: I32 = box_.w-10;
                if field_ == 37 || field_ == 69 || field_ == 18 || field_ == 132 || field_ == 38 {
                    ak_symbol(canvas,box_.x+box_.w-22,y+5,93,0xff98a9c4);
                    span = span-18;
                }
                if field_ >= 334 && field_ <= 339 { span = span-23; }
                let mut left: I32 = 6;
                if field_ >= 149 && field_ <= 153 {
                    let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                    if ak_edit_mesh(&app.doc,slot) != 0 && ak_material_thumbnail(canvas,box_.x+2,y+1,24,&app.doc.library,ak_edit_material(&app.doc.library,slot),field_-149) {
                        left = 32; span = span-26;
                    }
                }
                ak_ui_text(canvas,AkRect(box_.x+left,y,span,26),slice(&value,0,len(&value)),16,0xffecf2fa);
            }
        }
        ak_panel_bar(&mut canvas.frame,layout.properties,app.inspector,len(&rows.fields));
    }

    fn ak_workspace_status(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let path: AkRect = layout.path;
        let status: AkRect = layout.status;
        ak_rect(&mut canvas.frame,AkRect(0,path.y,layout.width,24),0xff191c22);
        if app.field_ == 35 || app.field_ == 67 || app.field_ == 68 { ak_ui_field(canvas,path,app); }
        else {
            let mut color: U32 = 0xff8fabc2;
            if ak_edit_dirty(&app.doc) {
                color = 0xffffc979;
                ak_label(canvas,AkRect(5,path.y,12,24),"*",color);
            }
            ak_ui_text(canvas,AkRect(19,path.y,path.w-9,24),slice(&app.doc.path,0,len(&app.doc.path)),16,color);
        }
        if len(&app.doc.error) != 0 {
            ak_ui_text(canvas,status,slice(&app.doc.error,0,len(&app.doc.error)),16,0xffff998b);
        } else if len(&app.notice) != 0 {
            ak_ui_text(canvas,status,slice(&app.notice,0,len(&app.notice)),16,0xffffd285);
        } else if app.field_ == 81 {
            ak_label(canvas,status,"Particles    off   /   stream   /   burst   /   repeat",0xff83e7cd);
        } else if app.field_ == 83 {
            ak_label(canvas,status,"Stream rate per second   /   Burst count per emission",0xff83e7cd);
        } else if app.field_ == 102 {
            ak_label(canvas,status,"Surface    asset   /   custom    Apply a single material to this object",0xff83e7cd);
        } else if app.field_ == 130 || app.field_ == 131 {
            ak_label(canvas,status,"Morph ID starts at 0    /    Weight   number or auto to follow the clip",0xff83e7cd);
        } else if app.field_ == 112 {
            ak_label(canvas,status,"Animator   off   /   manual   /   locomotion",0xff83e7cd);
        } else if app.field_ == 113 {
            ak_label(canvas,status,"State   idle   /   walk   /   run   /   jump   /   fall",0xff83e7cd);
        } else if app.field_ == 122 {
            ak_label(canvas,status,"IK tip   glTF node index, starting at 0   /   off",0xff83e7cd);
        } else if app.field_ == 77 {
            ak_label(canvas,status,"Playback    auto   /   loop   /   once   /   pingpong   /   bind",0xff83e7cd);
        } else if (app.field_ == 78 || (app.field_ >= 114 && app.field_ <= 118)) && app.doc.live.selected.index != 0 {
            let mesh: USize = ak_edit_mesh(&app.doc,cast<USize>(app.doc.live.selected.index)-1);
            let mut names: Buffer<U8> = buffer<U8>(0);
            if mesh != 0 {
                for i in 0..len(&app.doc.library.meshes[mesh].rig.clips) {
                    let name: &Buffer<U8> = &app.doc.library.meshes[mesh].rig.clips[i].name;
                    ak_text_unsigned(&mut names,cast<U64>(i));
                    push(&mut names,U8(32));
                    ak_text_append(&mut names,slice(name,0,len(name)));
                    ak_text_append(&mut names,utf8_bytes("    "));
                    if len(&names) > 1024 { break; }
                }
            }
            ak_ui_text(canvas,status,slice(&names,0,len(&names)),16,0xff83e7cd);
        } else if app.field_ == 69 {
            ak_label(canvas,status,"none   spin   patrol   player   pickup   gate   goal   hazard   follow   seek   checkpoint",0xff83e7cd);
        } else if app.field_ == 132 {
            ak_label(canvas,status,"Character   none   /   player   /   npc      Uses a kinematic capsule",0xff83e7cd);
        } else if app.field_ == 37 {
            ak_label(canvas,status,"Body    none   /   static   /   kinematic   /   dynamic",0xff83e7cd);
        } else if app.field_ == 38 {
            ak_label(canvas,status,"Fit first collider    none   /   box   /   sphere   /   capsule   /   aabb",0xff83e7cd);
        } else if app.play.active && len(&app.play.game.nodes) != 0 {
            let mut hud: Buffer<U8> = ak_text_copy(utf8_bytes("Score  "));
            ak_text_unsigned(&mut hud,app.play.game.score);
            ak_text_append(&mut hud,utf8_bytes("     Goals  "));
            ak_text_unsigned(&mut hud,app.play.game.goals);
            ak_text_append(&mut hud,utf8_bytes("     Respawns  "));
            ak_text_unsigned(&mut hud,app.play.game.respawns);
            ak_text_append(&mut hud,utf8_bytes("     Esc  Restore    F8  Apply"));
            ak_ui_text(canvas,status,slice(&hud,0,len(&hud)),16,0xff83e7cd);
        } else if app.play.active {
            ak_label(canvas,status,"WASD   Move      Space   Jump      Esc   Restore scene      F8   Apply simulation",0xff83e7cd);
        } else if app.field_ == 67 { ak_label(canvas,status,"Enter   Build AKPAK      Esc   Cancel",0xff83e7cd); }
        else if app.field_ == 68 { ak_label(canvas,status,"Enter   Open scene      Esc   Cancel",0xff83e7cd); }
        else if app.field_ == 34 && !app.files { ak_label(canvas,status,"Search by name or type     t:mesh    t:camera    t:light    t:script    t:prefab",0xffaebed0); }
        else if ak_number_field(app.field_) { ak_label(canvas,status,"Drag left/right     Shift  Fine     Ctrl  Fast     Enter  Apply     Esc  Cancel",0xff83e7cd); }
        else if app.field_ != 0 { ak_label(canvas,status,"Enter   Apply      Esc   Cancel      Ctrl+A   Select all",0xff83e7cd); }
        else if app.desk.game { ak_label(canvas,status,"Game camera preview     Ctrl+P   Play     Ctrl+1   Scene",0xffaebed0); }
        else if app.drag.button == 3 && app.drag.id.index == 0 && !app.view.ortho && app.media.panel == 0 && !app.ui.open && !app.tex.open {
            let fast: Bool = (ak_input_modifiers(&app.input)&2) != 0;
            let speed: F32 = ak_view_flight_speed(app.view.distance,app.flight_step,fast);
            let mut rate: Buffer<U8> = ak_property_decimal(floor(cast<F64>(speed)*100.0+0.5)/100.0,true);
            ak_text_append(&mut rate,utf8_bytes(" m/s    Wheel   Flight speed    WASD   Fly    Q/E   Down/Up    Shift   Fast"));
            ak_ui_text(canvas,status,slice(&rate,0,len(&rate)),16,0xff83e7cd);
        }
        else if app.files { ak_label(canvas,status,"PNG / BMP / TGA    sprite      OBJ / glTF / GLB    mesh      MTL    material",0xffaebed0); }
        else if app.media.panel == 3 && app.ai.simulation {
            ak_label(canvas,status,"Inspector   Set distances, tick intervals and budgets     /     Play   Monitor simulation",0xffaebed0);
        }
        else if app.media.panel == 3 {
            let mode: U32 = app.doc.live.scene.world.routing.mode;
            if mode == 3 {
                ak_label(canvas,status,"Path   Preview destination field   /   Mint   Flow direction   /   Gold   Selected route   /   Pink   Target",0xffaebed0);
            } else if mode == 2 {
                ak_label(canvas,status,"Violet   HPA* entrances   /   Cyan   Open seams   /   Gold   Selected route   /   Pink   Target",0xffaebed0);
            } else if ak_nav_tiled(&app.doc.live.scene.world) {
                ak_label(canvas,status,"Grid   Tile borders   /   Cyan   Open seams   /   Orange   High cost   /   Pink   Dirty tile",0xffaebed0);
            } else { ak_label(canvas,status,"Path   Preview route to agent target     /     Orange   High traversal cost",0xffaebed0); }
        }
        else if app.media.panel == 5 { ak_label(canvas,status,"Drag to orbit   /   Wheel to zoom   /   F5 Play   /   F7 Stop",0xffaebed0); }
        else if app.media.panel == 4 { ak_label(canvas,status,"Choose a type, then + Child     /     Up and Down change execution order",0xffaebed0); }
        else if app.view.ortho { ak_label(canvas,status,"WASD / MMB   Pan    Shift   Fast    Wheel   Zoom    Drag sprite   Move    G   Snap    F5   Play",0xffaebed0); }
        else { ak_label(canvas,status,"WASD   Fly   Q/E  Down/Up   RMB+Wheel  Speed   Shift  Fast   RMB  Orbit   MMB  Pan   Wheel  Zoom   F  Focus   G  Snap",0xffaebed0); }
    }

    fn ak_workspace_preview(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.play.active || vp.w < 310 { return; }
        let info: AkPreview = ak_view_preview(&app.doc);
        if !info.skeleton && info.span <= 0.0 { return; }
        let y: I32 = vp.y+vp.h-40;
        ak_rect(&mut canvas.frame,AkRect(vp.x,y,vp.w,40),0xff121c27);
        let toggle: AkRect = AkRect(vp.x+6,y+6,56,28);
        if info.skeleton { ak_ui_button(canvas,toggle,"Rig",app.skeleton,true); }
        else { ak_ui_button(canvas,toggle,"Reset",false,true); }
        if info.clips > 1 {
            ak_ui_button(canvas,AkRect(vp.x+68,y+6,30,28),"<",false,true);
            ak_ui_button(canvas,AkRect(vp.x+102,y+6,30,28),">",false,true);
        } else if info.skeleton { ak_label(canvas,AkRect(vp.x+74,y,62,40),"Pose",0xffaebed0); }
        else { ak_label(canvas,AkRect(vp.x+74,y,62,40),"Time",0xffaebed0); }
        let x: I32 = vp.x+144;
        let width: I32 = vp.w-250;
        let second: F64 = app.doc.library.canvas_time;
        let mut fraction: F32 = 0.0;
        if info.span > 0.0 { fraction = ak_math_saturate(cast<F32>(second)/info.span); }
        let cursor: I32 = cast<I32>(floor(cast<F32>(width)*fraction+0.5));
        ak_rect(&mut canvas.frame,AkRect(x,y+18,width,4),0xff334758);
        ak_rect(&mut canvas.frame,AkRect(x,y+18,cursor,4),0xff49c9ad);
        for i in 0..11 {
            let mark: I32 = x+cast<I32>(i)*width/10;
            ak_rect(&mut canvas.frame,AkRect(mark,y+13,1,14),0xff6d8294);
        }
        ak_rect(&mut canvas.frame,AkRect(x+cursor-2,y+9,5,22),0xffa2f6d5);
        let mut value: Buffer<U8> = ak_property_decimal(floor(second*1000.0+0.5)/1000.0,true);
        ak_text_append(&mut value,utf8_bytes(" s"));
        ak_ui_text(canvas,AkRect(x+width+12,y,92,40),slice(&value,0,len(&value)),16,0xffd0edeb);
    }

    fn ak_compass_visible(app: &AkEditor, vp: AkRect) -> Bool {
        return vp.w >= 360 && vp.h >= 232 && !app.play.active && !app.desk.game && !app.ui.open && app.media.panel == 0 &&
            ak_gizmo_visible(&app.desk,9) && !app.material_panel && !app.sky_panel && !app.graph.open && !app.play.panel && !app.land.open;
    }

    fn ak_compass_nodes(view: AkView, vp: AkRect) -> Array<AkRect,7> {
        let q: AkQuat = ak_view_rotation(view);
        let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let cx: I32 = vp.x+vp.w-57;
        let cy: I32 = vp.y+92;
        let mut nodes: Array<AkRect,7> = zero<Array<AkRect,7>>();
        nodes[6] = AkRect(cx-7,cy-7,15,15);
        for i in 0..6 {
            let mut dir: AkVec3 = AkVec3(1.0,0.0,0.0);
            if i%3 == 1 { dir = AkVec3(0.0,1.0,0.0); }
            if i%3 == 2 { dir = AkVec3(0.0,0.0,1.0); }
            let p: AkVec3 = ak_geo_rotate(inv,dir);
            let mut dist: F32 = 38.0;
            let mut radius: I32 = 9;
            if i >= 3 { dist = -38.0; radius = 4; }
            let dx: I32 = cast<I32>(floor(dist*p.x+0.5));
            let dy: I32 = cast<I32>(floor(-dist*p.y+0.5));
            if dx*dx+dy*dy > 224 { nodes[i] = AkRect(cx+dx-radius,cy+dy-radius,2*radius+1,2*radius+1); }
        }
        return nodes;
    }

    fn ak_compass_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        if !ak_compass_visible(&*app,vp) || x < vp.x+vp.w-110 || y > vp.y+148 { return false; }
        let nodes: Array<AkRect,7> = ak_compass_nodes(app.view,vp);
        for i in 0..7 {
            if !ak_rect_hit(nodes[i],x,y) { continue; }
            let yaw: Array<F32,7> = array<Array<F32,7>>(-90.0,0.0,180.0,90.0,0.0,0.0,-24.0);
            let pitch: Array<F32,7> = array<Array<F32,7>>(0.0,90.0,0.0,0.0,-90.0,0.0,24.0);
            app.view.ortho = false; app.view.yaw = yaw[i]; app.view.pitch = pitch[i];
            ak_editor_reset_message(app);
            return true;
        }
        return false;
    }

    fn ak_compass_draw(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if !ak_compass_visible(app,vp) { return; }
        let nodes: Array<AkRect,7> = ak_compass_nodes(app.view,vp);
        let colors: Array<U32,6> = array<Array<U32,6>>(0xffff7880,0xff78df94,0xff72b3ff,0xff995058,0xff44805e,0xff3f6594);
        let letters: Array<Utf8,3> = array<Array<Utf8,3>>("X","Y","Z");
        let cx: I32 = nodes[6].x+7;
        let cy: I32 = nodes[6].y+7;
        for j in 0..6 {
            let i: USize = 5-j;
            let r: AkRect = nodes[i];
            if r.w == 0 { continue; }
            ak_icon_stroke(c,cx,cy,0,0,r.x+r.w/2-cx,r.y+r.h/2-cy,colors[i]);
        }
        for j in 0..6 {
            let i: USize = 5-j;
            let r: AkRect = nodes[i];
            if r.w == 0 { continue; }
            let radius: I32 = r.w/2;
            for k in 0..cast<USize>(r.h) {
                let v: I32 = cast<I32>(k)-radius;
                let half: I32 = cast<I32>(floor(sqrt(cast<F32>(radius*radius-v*v))));
                ak_rect(&mut c.frame,AkRect(r.x+radius-half,r.y+cast<I32>(k),2*half+1,1),colors[i]);
            }
            if i < 3 { ak_ink_center(c,r,utf8_bytes(letters[i]),14,0xff101923); }
        }
        ak_chrome_box(c,nodes[6],0xff212733);
        ak_symbol(c,cx-8,cy-8,95,0xffd7dfed);
    }

    fn ak_workspace_ground(app: &mut AkEditor, vp: AkRect) -> Bool {
        // During Play the physics field follows the shot even in the Scene tab.
        // Moving the editor's orbit must never pull the ground away from the player.
        let mut eye: AkWorldPosition = app.view.focus;
        let mut enabled: Bool = true;
        if app.desk.game || app.play.active {
            let cam: AkRasterCamera = ak_shot_camera(&app.doc.live.scene.world,cast<USize>(vp.w),cast<USize>(vp.h),
                !app.play.active || app.play.camera.reversed_z,app.doc.library.canvas_time);
            eye = cam.position; enabled = !cam.canvas;
        } else if !app.view.ortho {
            let cam: AkRasterCamera = ak_view_camera(app.view);
            eye = cam.position;
        }
        let orbit: Bool = !app.desk.game && !app.play.active && !app.view.ortho && !ak_view_matched(app.view);
        let changed: Bool = ak_ground_update(&mut app.doc.library,&app.doc.live.scene.world,eye,enabled,app.view.focus,orbit);
        if app.play.active {
            ak_forest_sync(&mut app.doc.live.scene.world,&app.doc.library,eye);
            ak_ground_support_scene(&app.doc.library,&mut app.doc.live.scene);
        }
        return changed;
    }

    fn ak_workspace_draw(canvas: &mut AkCanvas, target: &mut AkViewport, app: &mut AkEditor, layout: AkWorkspace) -> Bool {
        canvas.frame.paint.active = false;
        let vp: AkRect = layout.viewport;
        let batch: Bool = target.gpu.native_[0] != 0 && vp.h >= 125 && vp.w >= 150 && app.media.panel == 0 &&
            (!app.ui.open || app.play.active) && (!app.tex.open || app.play.active) && !app.material_panel &&
            // Keep direct overlays through camera motion in Landscape. The large
            // graph previews and dense sculpt wireframes still use the pixel path.
            !app.graph.open && (!app.land.open || app.terrain.page == 2 || app.terrain.page == 3 ||
                app.terrain.page == 6 || (app.terrain.page < 2 && (app.terrain.drag != 1 || app.land.brush == 11))) &&
            app.desk.split == 0 && target.resize_at == 0;
        if !batch { ak_rect(&mut canvas.frame,AkRect(0,0,layout.width,layout.height),0xff242830); }
        if vp.h < 125 || vp.w < 150 {
            ak_label(canvas,AkRect(12,6,layout.width-16,30),"Enlarge the editor window",0xffd6e5f5);
            ak_workspace_status(canvas,app,layout);
            return true;
        }
        app.view.aspect = cast<F32>(vp.w)/cast<F32>(vp.h);
        let design: Bool = app.ui.open && !app.play.active;
        if app.tex.open && !app.play.active {
            ak_tex_draw(canvas,app,vp,target);
        } else if app.media.panel == 5 {
            if !ak_fx_draw(canvas,app,vp,target) { return false; }
        } else if app.media.panel >= 3 { ak_ai_draw(canvas,app,vp); }
        else if app.media.panel != 0 {
            if !ak_media_draw(canvas,app,vp) { return false; }
        } else if design {
            if !ak_designer_draw(canvas,app,vp) { return false; }
        } else if (app.desk.split != 0 || target.resize_at != 0) && target.active && target.frame.width != 0 && target.frame.height != 0 {
            if ak_view_direct(&*target) { target.region = vp; }
            // Defer image and pipeline recreation until the layout settles.
            if target.frame.paint.active {
                ak_paint_freeze(&mut target.frame);
                target.stamp.valid = false;
            }
            let w: USize = cast<USize>(vp.w);
            let h: USize = cast<USize>(vp.h);
            for y in 0..h {
                let dst: USize = (y+cast<USize>(vp.y))*canvas.frame.width+cast<USize>(vp.x);
                let src: USize = (y*target.frame.height/h)*target.frame.width;
                for x in 0..w { canvas.frame.pixels[dst+x] = target.frame.pixels[src+x*target.frame.width/w]; }
            }
        } else {
            let post: AkPost = app.doc.live.scene.world.post;
            let weather: AkWeather = app.doc.live.scene.world.weather;
            let mut effect: AkPost = post;
            let mut sky: AkWeather = weather;
            let f: USize = app.field_;
            let preview: Bool = app.number.moved && f == app.number.field_ && ((f >= 157 && f < 222) || (f >= 830 && f < 850) || ak_sky_number(f));
            if preview {
                let n: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
                if f < 168 { sky = ak_weather_adjust(weather,f-157,ak_weather_bound(f-157,n)); }
                else if f >= 940 { sky = ak_weather_adjust(weather,13+(f-940),ak_number_bound(&app.doc,f,n)); }
                else if f >= 830 { effect = ak_post_adjust(post,f-768,ak_post_bound(&app.doc,f-768,n)); }
                else { effect = ak_post_adjust(post,f-168,ak_post_bound(&app.doc,f-168,n)); }
                if !ak_weather_valid(sky) { sky = weather; }
                if !ak_post_valid(effect) { effect = post; }
                target.stamp.valid = false;
            }
            app.doc.live.scene.world.post = ak_graphics_post(&target.graphics,effect);
            if app.sky_panel && app.sky_page != 0 && !app.play.active && app.fx_solo != 0 {
                app.doc.live.scene.world.post = ak_fx_isolate(app.doc.live.scene.world.post,app.fx_solo);
            }
            // Scene gizmos, picking and the construction grid share a rectilinear projection.
            if !app.desk.game || app.media.panel != 0 { app.doc.live.scene.world.post.optics[3] = 0.0; }
            app.doc.live.scene.world.weather = ak_graphics_weather(&target.graphics,sky);
            if ak_workspace_ground(app,vp) { target.stamp.valid = false; }
            let rendered: Bool = ak_view_layers(target,app,cast<USize>(vp.w),cast<USize>(vp.h),batch);
            if preview { target.stamp.valid = false; }
            app.doc.live.scene.world.post = post;
            app.doc.live.scene.world.weather = weather;
            if !rendered { return false; }
            if ak_view_direct(&*target) { target.region = vp; }
            if batch && ak_view_direct(&*target) {
                ak_paint_open(&mut canvas.frame.paint,vp,&target.frame);
            } else {
                if batch { ak_rect(&mut canvas.frame,AkRect(0,0,layout.width,layout.height),0xff242830); }
                for y in 0..target.frame.height {
                    let dst: USize = (y+cast<USize>(vp.y))*canvas.frame.width+cast<USize>(vp.x);
                    let src: USize = y*target.frame.width;
                    ak_view_copy_pixels(&mut canvas.frame.pixels,dst,slice(&target.frame.pixels,src,target.frame.width));
                }
            }
            if (app.desk.game || (app.play.active && app.play.flow.mode >= 2)) && (len(&app.doc.live.scene.world.widgets) != 0 || app.play.flow.mode >= 2) {
                if !ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,cast<USize>(vp.w),cast<USize>(vp.h),app.doc.live.revision,true) { return false; }
                if app.play.flow.mode >= 2 { app.ui.hud.dirty = true; }
                if app.play.flow.activated == 0 { ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library); }
                else { ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.play.images.library); }
                if app.play.flow.mode >= 2 { ak_flow_paint(&mut app.ui.hud,&app.play.flow); }
                ak_ui_compose(&mut canvas.frame,&app.ui.hud.layer,vp.x,vp.y);
            }
        }
        if (!app.tex.open || app.play.active) && !design && app.media.panel == 0 && (!app.desk.game || app.play.active) {
            ak_workspace_preview(canvas,app,vp);
            ak_compass_draw(canvas,&*app,vp);
            if app.land.open && !app.play.active {
                ak_land_preset(&app.doc,&mut app.terrain);
                app.land.radius = app.terrain.values[0]; app.land.strength = app.terrain.values[1];
            }
            ak_land_draw(canvas,&*app,vp);
            let mut fsr: USize = 0;
            if !target.active { fsr = 1; }
            let mut focus: F32 = target.frame.film.focus;
            if target.active && len(&target.gpu.live) != 0 {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                if len(&session.frames) != 0 {
                    let current: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                    focus = current.post.focus;
                    if ak_fsr_mode(current.post.settings) != 0 {
                        if len(&current.post.fsr) == 0 { fsr = 2; }
                        else if resource_get(&current.post.fsr[0]).started { fsr = 3; }
                    }
                }
            } else if target.scaled { focus = target.preview.film.focus; }
            ak_sky_draw_runtime(canvas,&*app,vp,focus,fsr);
            if app.sky_panel && app.sky_volume == 0 && app.field_ >= 157 && app.field_ <= 167 {
                ak_ui_field(canvas,ak_sky_control(vp,app.field_-157),&*app);
            }
            let panel: AkRect = ak_mat_layout(vp);
            if panel.w != 0 && ak_mat_visible(&*app) {
                ak_ui_button(canvas,ak_mat_toggle(panel),"Material",app.material_panel,true);
                if vp.w >= 490 {
                    if ak_land_selected(&app.doc) { ak_ui_button(canvas,ak_graph_button(vp),"Shader",app.graph.open,true); }
                    else { ak_ui_button(canvas,ak_graph_button(vp),"Graph",app.graph.open,true); }
                    if app.graph.open {
                        ak_graph_draw(canvas,&*app,vp);
                        if app.field_ >= 154 && app.field_ <= 156 { ak_ui_field(canvas,ak_graph_value(ak_graph_box(vp),app.field_-154),&*app); }
                    }
                }
                if app.material_panel {
                    ak_mat_panel(canvas,app,panel);
                    if app.field_ == 149+app.material_map { ak_ui_field(canvas,ak_mat_input(panel),app); }
                }
            }
            ak_component_draw(canvas,&*app,vp);
            if app.play.panel && app.arms.open && app.field_ >= 850 && app.field_ <= 911 && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_arms_field(ak_component_box(vp),app.field_-850),&*app);
            }
            if app.play.panel && app.health.open && app.field_ >= 282 && app.field_ <= 295 && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_health_field(ak_component_box(vp),app.field_-282),&*app);
            }
            if app.play.panel && app.pools.open && app.field_ >= 266 && app.field_ <= 268 && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_pool_field(ak_component_box(vp),app.field_-266),&*app);
            }
            if app.play.panel && app.query.open && (app.field_ == 264 || app.field_ == 265) && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_query_rect(ak_component_box(vp),app.field_-254),&*app);
            }
            if app.field_ >= 231 && app.field_ < 264 && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_component_field(ak_component_box(vp),app.field_),&*app);
            }
        }
        if app.reveal && !app.files && len(&app.folded) != 0 {
            let mut id: AkEntityId = app.doc.live.selected;
            while ak_ecs_row(&app.doc.live.scene.world,id) != 0 {
                id = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].family.parent;
                if id.index != 0 && ak_family_folded(&*app,id.index) { app.folded[cast<USize>(id.index)] = zero<AkEntityId>(); }
            }
        }
        if layout.list.w != 0 {
            let rows: AkPanelRows = ak_panel_rows(app);
            ak_panel_scroll(app,layout,&rows);
            ak_panel_hierarchy(canvas,app,layout,&rows);
            ak_panel_inspector(canvas,app,layout,&rows);
        }
        ak_workspace_status(canvas,app,layout);
        ak_nodes_overlay(canvas,&*app,vp);

        return true;
    }
}
