module ak.editor.workspace
import ak.editor.vfx_canvas

native {
    record AkWorkspace repr(C) {
        width: I32; height: I32; buttons: Array<AkRect,39>;
        palette: AkRect; play: Array<AkRect,4>; colliders: AkRect; designer: AkRect; mixer: AkRect; timeline: AkRect; nav: AkRect; behavior: AkRect; vfx: AkRect; stats: AkRect; scene: AkRect; files: AkRect; search: AkRect; list: AkRect; properties: AkRect;
        project: AkRect; tools: AkRect; footer: AkRect;
        viewport: AkRect; status: AkRect; path: AkRect;
    }
    record AkPanelRows repr(C) { entries: Buffer<USize>; fields: Buffer<USize>; }

    fn ak_workspace(width: I32, height: I32) -> AkWorkspace {
        let mut layout: AkWorkspace = zero<AkWorkspace>();
        layout.width = width;
        layout.height = height;
        let ids: Array<USize,35> = array<Array<USize,35>>(36,37,38,6,29,7,35,9,10,1,2,3,4,33,34,11,5,17,8,
            18,19,20,21,22,14,23,24,12,25,26,27,28,13,15,16);
        let widths: Array<I32,39> = array<Array<I32,39>>(0,83,74,95,75,68,58,72,78,61,60,88,64,61,58,51,55,80,61,73,61,65,57,41,41,90,45,58,60,83,
            0,0,0,82,94,62,74,74,60);
        let mut x: I32 = 12;
        let mut y: I32 = 8;
        for i in 0..len(&ids) {
            let id: USize = ids[i];
            if i == 3 || i == 7 || i == 9 || i == 15 || i == 22 || i == 25 || i == 27 || i == 33 { x = x+9; }
            if (i == 19 && y == 8) || x+widths[id] > width-10 { y = y+33; x = 12; }
            layout.buttons[id] = AkRect(x,y,widths[id],28);
            x = x+widths[id]+4;
        }
        if x+125 > width-10 { y = y+33; x = 12; }
        layout.palette = AkRect(x+5,y,120,28);
        x = x+138;
        if x+1044 > width { y = y+33; x = 12; }
        for i in 0..4 {
            layout.play[i] = AkRect(x,y,94,28);
            x = x+98;
        }
        layout.colliders = AkRect(x,y,122,28);
        layout.designer = AkRect(x+126,y,88,28);
        if x+654 > width { y = y+33; x = -206; }
        layout.mixer = AkRect(x+218,y,72,28);
        layout.timeline = AkRect(x+294,y,90,28);
        layout.nav = AkRect(x+388,y,88,28);
        layout.behavior = AkRect(x+480,y,96,28);
        layout.vfx = AkRect(x+580,y,62,28);
        layout.stats = AkRect(x+652,y,width-x-664,28);
        let top: I32 = y+36;
        let bottom: I32 = height-34;
        let mut left: I32 = 240;
        let mut right: I32 = width-294;
        if width < 1050 { left = 185; right = width-236; }
        if width < 750 { left = 144; right = width-204; }
        let third: I32 = (left-22)/3;
        layout.scene = AkRect(7,top+9,third,28);
        layout.files = AkRect(11+third,top+9,third,28);
        layout.project = AkRect(15+third*2,top+9,third,28);
        layout.search = AkRect(8,top+44,left-16,28);
        layout.tools = AkRect(8,top+79,left-16,26);
        layout.list = AkRect(0,top+111,left,bottom-top-111);
        if layout.list.h >= 190 {
            layout.list.h = layout.list.h-109;
            layout.footer = AkRect(8,bottom-106,left-16,99);
        }
        layout.properties = AkRect(right+8,top+44,width-right-16,bottom-top-44);
        layout.viewport = AkRect(left,top,right-left,bottom-top);
        layout.path = AkRect(12,bottom,width/3-14,34);
        layout.status = AkRect(width/3+6,bottom,width-width/3-14,34);
        return layout;
    }

    fn ak_tool_label(id: USize) -> Utf8 {
        if id >= 33 && id <= 38 {
            let extra: Array<Utf8,6> = array<Array<Utf8,6>>("+ Sprite","+ 2D Cam","Build","New 2D","New 3D","Open");
            return extra[id-33];
        }
        let labels: Array<Utf8,30> = array<Array<Utf8,30>>("","+ Entity","+ Mesh","+ Camera","+ Light",
            "Delete","Save","Reload","Rescan","Undo","Redo","Duplicate","Focus","Reset","Snap","Prev",
            "Next","Rename","Move","Rotate","Scale","World","Local","2D","3D","Frame all","Top","Front","Right","Save as");
        return labels[id];
    }

    fn ak_tool_active(app: &AkEditor, id: USize) -> Bool {
        if id == 14 { return app.view.snap; }
        if id == 21 { return !app.view.local; }
        if id == 22 { return app.view.local; }
        if id == 23 { return app.view.ortho; }
        if id == 24 { return !app.view.ortho; }
        return cast<USize>(app.view.tool) == id || app.pending == cast<U32>(id)+1;
    }

    fn ak_ui_field(canvas: &mut AkCanvas, r: AkRect, app: &AkEditor) -> Unit {
        ak_rect(&mut canvas.frame,r,0xff0c2028);
        ak_rect(&mut canvas.frame,AkRect(r.x,r.y+r.h-2,r.w,2),0xff67e8c5);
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
                ak_rect(&mut canvas.frame,AkRect(r.x+6+before,r.y+3,after-before,r.h-6),0xff246d67);
            }
            if cp.valid { end = cp.next; } else { end = end+1; }
            if end == app.caret.at { caret = r.x+6+after; }
        }
        ak_ui_text(canvas,AkRect(r.x+6,r.y,r.w-10,r.h),slice(&app.text,start,end-start),16,0xffffffff);
        ak_rect(&mut canvas.frame,AkRect(caret,r.y+5,1,r.h-10),0xff67e8c5);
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
        ak_rect(&mut canvas.frame,box_,0xff202d3b);
        ak_label(canvas,AkRect(box_.x+16,box_.y,box_.w-32,35),"COMMANDS      Ctrl+K",0xff8ce7cd);
        ak_ui_field(canvas,AkRect(box_.x+12,box_.y+35,box_.w-24,31),app);
        let first: USize = ak_palette_first(box_,app.palette);
        if app.palette.count == 0 { ak_label(canvas,AkRect(box_.x+18,box_.y+74,box_.w-36,28),"No commands found",0xff9aa9be); }
        for row in 0..cast<USize>((box_.h-84)/30) {
            let index: USize = first+row;
            if index >= app.palette.count { break; }
            let y: I32 = box_.y+74+cast<I32>(row)*30;
            let id: U32 = app.palette.ids[index];
            if index == app.palette.selected {
                ak_rect(&mut canvas.frame,AkRect(box_.x+12,y,box_.w-24,29),0xff156557);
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

    fn ak_family_folded(app: &AkEditor, key: U32) -> Bool {
        let i: USize = cast<USize>(key);
        return i < len(&app.folded) && app.folded[i].index == key &&
            app.folded[i].generation == app.doc.live.scene.world.slots[i-1].generation;
    }

    fn ak_family_indent(depth: U32, width: I32) -> I32 {
        let mut offset: I32 = cast<I32>(depth)*14;
        if offset > width/2 { offset = width/2; }
        return offset;
    }

    fn ak_panel_rows(app: &AkEditor) -> AkPanelRows {
        let mut rows: AkPanelRows = zero<AkPanelRows>();
        let world: &AkWorld = &app.doc.live.scene.world;
        if app.files && app.browser.browse {
            push(&mut rows.entries,USize(0));
            if len(&app.browser.folder) != 0 { push(&mut rows.entries,USize(1)); }
            for i in 0..len(&app.browser.folders) { push(&mut rows.entries,i+2); }
        } else if app.files {
            if len(&app.browser.folder) == 0 && (app.browser.kind == 0 || app.browser.kind == 2) {
                for i in 0..7 {
                    if ak_panel_match(utf8_bytes(ak_asset_primitive(i)),app) { push(&mut rows.entries,i); }
                }
            }
            for i in 0..len(&app.browser.order) {
                let key: USize = app.browser.order[i];
                let asset: &AkAsset = &app.manifest.records[key];
                if ak_browser_in_folder(&app.browser,asset) && ak_panel_match(slice(&asset.source,0,len(&asset.source)),app) {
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
                if !filtered && hidden != 0 && family.depth >= hidden { continue; }
                hidden = 0;
                if !filtered && family.children != 0 && ak_family_folded(app,key) { hidden = family.depth+1; }
                let name: &Buffer<U8> = &world.entities[at].name;
                if ak_panel_match(slice(name,0,len(name)),app) { push(&mut rows.entries,cast<USize>(world.slots[at].row)-1); }
            }
        }
        if app.media.panel != 0 {
            if app.media.panel == 5 {
                if ak_ecs_row(world,app.doc.live.selected) != 0 {
                    ak_fx_fields(&mut rows.fields,&world.entities[cast<USize>(app.doc.live.selected.index)-1],app.fx.tab);
                }
            } else if app.media.panel == 3 {
                for f in 500..506 { push(&mut rows.fields,f); }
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

    fn ak_panel_bar(frame: &mut AkFrameBuffer, r: AkRect, at: USize, count: USize) -> Unit {
        let capacity: USize = ak_panel_capacity(r);
        if capacity >= count || capacity == 0 { return; }
        let mut height: I32 = cast<I32>(capacity*cast<USize>(r.h)/count);
        if height < 12 { height = 12; }
        let y: I32 = r.y+cast<I32>(at*cast<USize>(r.h-height)/(count-capacity));
        ak_rect(frame,AkRect(r.x+r.w-3,y,3,height),0xff60758c);
    }

    fn ak_panel_hierarchy(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace, rows: &AkPanelRows) -> Unit {
        ak_ui_button(canvas,layout.scene,"Scene",!app.files,true);
        ak_ui_button(canvas,layout.files,"Assets",app.files,true);
        ak_ui_button(canvas,layout.project,"Project",app.project_panel,!app.play.active);
        let search: AkRect = layout.search;
        if app.field_ == 34 { ak_ui_field(canvas,search,app); }
        else {
            ak_rect(&mut canvas.frame,search,0xff111a25);
            let box_: AkRect = AkRect(search.x+8,search.y,search.w-14,search.h);
            if len(&app.filter) == 0 { ak_label(canvas,box_,"Filter   Ctrl+F",0xff8c9caf); }
            else { ak_ui_text(canvas,box_,slice(&app.filter,0,len(&app.filter)),16,0xffb2ecdf); }
        }
        let r: AkRect = layout.list;
        for i in 0..ak_panel_capacity(r) {
            if i+app.hierarchy >= len(&rows.entries) { break; }
            let key: USize = rows.entries[i+app.hierarchy];
            let y: I32 = r.y+cast<I32>(i)*29;
            let mut name: AkRect = AkRect(r.x+31,y,r.w-38,28);
            let mut color: U32 = 0xffc7d4e4;
            if app.files && app.browser.browse {
                if key == 0 { ak_label(canvas,name,"All assets",0xff8ce7cd); }
                else if key == 1 { ak_label(canvas,name,"..   Parent folder",0xff8ce7cd); }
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
                if key+1 == app.browser.selected { ak_rect(&mut canvas.frame,AkRect(r.x,y,r.w,28),0xff19463f); }
                if key < 7 { ak_label(canvas,name,ak_asset_primitive(key),0xff77e3c9); ak_label(canvas,AkRect(10,y,19,28),"M",0xff77e3c9); }
                else {
                    let asset: &AkAsset = &app.manifest.records[key-7];
                    if asset.kind == 2 || asset.kind == 4 { color = 0xff8fc8fe; }
                    if asset.kind == 11 { color = 0xffc6a9ff; }
                    if asset.kind == 3 { color = 0xffffc480; }
                    if asset.risk || asset.duplicate { color = 0xffffb565; }
                    let icons: Array<Utf8,12> = array<Array<Utf8,12>>("?","S","M","T","A","W","G","D","F","C","B","P");
                    ak_label(canvas,AkRect(10,y,19,28),icons[cast<USize>(asset.kind)],color);
                    let mut skip: USize = 0;
                    if len(&app.browser.folder) != 0 { skip = len(&app.browser.folder)+1; }
                    ak_ui_text(canvas,name,slice(&asset.source,skip,len(&asset.source)-skip),15,color);
                }
            } else {
                let id: U32 = app.doc.live.scene.world.order[key];
                let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id)-1];
                if app.doc.live.selected.index == id {
                    ak_rect(&mut canvas.frame,AkRect(r.x,y,r.w,28),0xff19463f);
                    ak_rect(&mut canvas.frame,AkRect(r.x,y,3,28),0xff61edc8);
                    color = 0xffd2fff3;
                }
                let indent: I32 = ak_family_indent(e.family.depth,r.w);
                name.x = r.x+41+indent; name.w = r.w-48-indent;
                let icon: AkRect = AkRect(r.x+22+indent,y,18,28);
                if e.family.children != 0 {
                    let mut arrow: Utf8 = "-";
                    if ak_family_folded(app,id) { arrow = "+"; }
                    ak_label(canvas,AkRect(r.x+7+indent,y,14,28),arrow,0xff85e5ce);
                } else if indent > 0 { ak_rect(&mut canvas.frame,AkRect(r.x+11+indent,y+13,6,1),0xff59728b); }
                if len(&e.prefab) != 0 { ak_label(canvas,icon,"P",0xffc6a9ff); }
                else if e.agent.mode != 0 { ak_label(canvas,icon,"A",0xffffc36f); }
                else if e.widget.kind != 0 { ak_label(canvas,icon,"U",0xff85e5ce); }
                else if (e.components & U32(64)) != 0 { ak_label(canvas,icon,"S",0xffffbc76); }
                else if (e.components & 16) != 0 { ak_label(canvas,icon,"M",0xff7ee8d0); }
                else if (e.components & 4) != 0 { ak_label(canvas,icon,"C",0xff94c6ff); }
                else if (e.components & 8) != 0 { ak_label(canvas,icon,"L",0xffffd477); }
                else { ak_label(canvas,icon,"+",0xff9aa9be); }
                ak_ui_text(canvas,name,slice(&e.name,0,len(&e.name)),16,color);
            }
        }
        ak_panel_bar(&mut canvas.frame,r,app.hierarchy,len(&rows.entries));
    }

    fn ak_panel_inspector(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace, rows: &AkPanelRows) -> Unit {
        let r: AkRect = layout.properties;
        ak_label(canvas,AkRect(r.x+4,r.y-44,r.w,44),"INSPECTOR",0xff85e5ce);
        if len(&rows.fields) == 0 {
            ak_label(canvas,AkRect(r.x+4,r.y,r.w-8,28),"No selection",0xff93a2b8);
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
                    ak_rect(&mut canvas.frame,box_,0xff111a25);
                    ak_ui_text(canvas,AkRect(box_.x+6,y,box_.w-10,26),slice(&value,0,len(&value)),16,0xffedf5f9);
                }
            }
            ak_panel_bar(&mut canvas.frame,r,app.inspector,len(&rows.fields));
            return;
        }
        let entity: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
        for i in 0..ak_panel_capacity(r) {
            if i+app.inspector >= len(&rows.fields) { break; }
            let field_: USize = rows.fields[i+app.inspector];
            let y: I32 = r.y+cast<I32>(i)*29;
            let box_: AkRect = AkRect(r.x+90,y,r.w-95,26);
            let label: AkRect = AkRect(r.x+4,y,85,26);
            if field_ == 300 && entity.widget.kind == 9 { ak_label(canvas,label,"Source",0xff90ddc9); }
            else if field_ >= 300 { ak_label(canvas,label,ak_widget_label(field_),0xff90ddc9); }
            else if (field_ >= 37 && field_ <= 48) || (field_ >= 132 && field_ <= 146) { ak_label(canvas,label,ak_body_label(field_),0xff90ddc9); }
            else { ak_label(canvas,label,ak_property_label(field_),0xffaebed0); }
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
                ak_rect(&mut canvas.frame,box_,0xff111a25);
                if field_ >= 334 && field_ <= 339 {
                    let colors: Array<U32,13> = ak_widget_options(entity.widget);
                    ak_rect(&mut canvas.frame,AkRect(box_.x+box_.w-23,y+4,18,18),colors[field_-327] | 0xff000000);
                }
                ak_ui_text(canvas,AkRect(box_.x+6,y,box_.w-10,26),slice(&value,0,len(&value)),16,0xffecf2fa);
            }
        }
        ak_panel_bar(&mut canvas.frame,r,app.inspector,len(&rows.fields));
    }

    fn ak_workspace_status(canvas: &mut AkCanvas, app: &AkEditor, layout: AkWorkspace) -> Unit {
        let path: AkRect = layout.path;
        let status: AkRect = layout.status;
        ak_rect(&mut canvas.frame,AkRect(0,path.y,layout.width,34),0xff0e1620);
        if app.field_ == 35 || app.field_ == 67 || app.field_ == 68 { ak_ui_field(canvas,path,app); }
        else {
            let mut color: U32 = 0xff8fabc2;
            if ak_edit_dirty(&app.doc) {
                color = 0xffffc979;
                ak_label(canvas,AkRect(5,path.y,12,34),"*",color);
            }
            ak_ui_text(canvas,AkRect(19,path.y,path.w-9,34),slice(&app.doc.path,0,len(&app.doc.path)),16,color);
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
        else if app.field_ != 0 { ak_label(canvas,status,"Enter   Apply      Esc   Cancel      Ctrl+A   Select all",0xff83e7cd); }
        else if app.files { ak_label(canvas,status,"PNG / BMP / TGA    sprite      OBJ / glTF / GLB    mesh      MTL    material",0xffaebed0); }
        else if app.media.panel == 3 { ak_label(canvas,status,"Path   Preview route to agent target     /     Orange   High traversal cost",0xffaebed0); }
        else if app.media.panel == 5 { ak_label(canvas,status,"Drag to orbit   /   Wheel to zoom   /   F5 Play   /   F7 Stop",0xffaebed0); }
        else if app.media.panel == 4 { ak_label(canvas,status,"Choose a type, then + Child     /     Up and Down change execution order",0xffaebed0); }
        else if app.view.ortho { ak_label(canvas,status,"Drag sprite   Move      MMB   Pan      Wheel   Zoom      G   Snap      F5   Play",0xffaebed0); }
        else { ak_label(canvas,status,"RMB   Orbit      MMB   Pan      Wheel   Zoom      F   Focus      G   Snap",0xffaebed0); }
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

    fn ak_workspace_draw(canvas: &mut AkCanvas, target: &mut AkViewport, app: &mut AkEditor, layout: AkWorkspace) -> Bool {
        ak_rect(&mut canvas.frame,AkRect(0,0,layout.width,layout.height),0xff1a2330);
        let vp: AkRect = layout.viewport;
        if vp.h < 125 || vp.w < 150 {
            ak_label(canvas,AkRect(12,6,layout.width-16,30),"Enlarge the editor window",0xffd6e5f5);
            ak_workspace_status(canvas,app,layout);
            return true;
        }
        app.view.aspect = cast<F32>(vp.w)/cast<F32>(vp.h);
        let design: Bool = app.ui.open && !app.play.active;
        if app.media.panel == 5 {
            if !ak_fx_draw(canvas,app,vp,target) { return false; }
        } else if app.media.panel >= 3 { ak_ai_draw(canvas,app,vp); }
        else if app.media.panel != 0 {
            if !ak_media_draw(canvas,app,vp) { return false; }
        } else if design {
            if !ak_designer_draw(canvas,app,vp) { return false; }
        } else {
            if !ak_view_render(target,app,cast<USize>(vp.w),cast<USize>(vp.h)) { return false; }
            if app.play.active && (len(&app.doc.live.scene.world.widgets) != 0 || app.play.flow.mode >= 2) {
                if !ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,cast<USize>(vp.w),cast<USize>(vp.h),app.doc.live.revision,true) { return false; }
                if app.play.flow.mode >= 2 { app.ui.hud.dirty = true; }
                if app.play.flow.activated == 0 { ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.doc.library); }
                else { ak_ui_paint(&mut app.ui.hud,&app.doc.live.scene.world,&app.play.images.library); }
                if app.play.flow.mode >= 2 { ak_flow_paint(&mut app.ui.hud,&app.play.flow); }
                ak_ui_compose(&mut target.frame,&app.ui.hud.layer,0,0);
            }
            for y in 0..target.frame.height {
                let dst: USize = (y+cast<USize>(vp.y))*canvas.frame.width+cast<USize>(vp.x);
                let src: USize = y*target.frame.width;
                for x in 0..target.frame.width { canvas.frame.pixels[dst+x] = target.frame.pixels[src+x]; }
            }
        }
        ak_rect(&mut canvas.frame,AkRect(0,0,layout.width,vp.y),0xff0e1620);
        for id in 1..39 {
            if id >= 30 && id <= 32 { continue; }
            let enabled: Bool = !app.play.active && (id == 29 || ak_command_enabled(&app.doc,cast<U32>(id)));
            ak_ui_button(canvas,layout.buttons[id],ak_tool_label(id),ak_tool_active(app,id),enabled);
        }
        if !design && app.media.panel == 0 {
            ak_workspace_preview(canvas,app,vp);
            ak_land_draw(canvas,&*app,vp);
            ak_sky_draw(canvas,&*app,vp);
            if app.sky_panel && app.field_ >= 157 && app.field_ <= 167 {
                ak_ui_field(canvas,ak_sky_control(vp,app.field_-157),&*app);
            }
            let panel: AkRect = ak_mat_layout(vp);
            if panel.w != 0 && ak_mat_visible(&*app) {
                ak_ui_button(canvas,ak_mat_toggle(panel),"Material",app.material_panel,true);
                if vp.w >= 490 {
                    ak_ui_button(canvas,ak_graph_button(vp),"Graph",app.graph.open,true);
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
            if app.field_ >= 231 && app.field_ < 264 && vp.w >= 388 && vp.h >= 490 {
                ak_ui_field(canvas,ak_component_field(ak_component_box(vp),app.field_),&*app);
            }
        }
        ak_ui_button(canvas,layout.palette,"Find   Ctrl+K",app.field_ == 36,!app.play.active);
        if app.play.active && !app.play.paused { ak_ui_button(canvas,layout.play[0],"F5  Pause",true,true); }
        else { ak_ui_button(canvas,layout.play[0],"F5  Play",app.play.active,true); }
        ak_ui_button(canvas,layout.play[1],"F6  Step",false,true);
        ak_ui_button(canvas,layout.play[2],"F7  Stop",false,app.play.active);
        ak_ui_button(canvas,layout.play[3],"F8  Apply",false,app.play.active && app.play.ticks != 0);
        ak_ui_button(canvas,layout.nav,"NavMesh",app.media.panel == 3,true);
        ak_ui_button(canvas,layout.vfx,"VFX",app.media.panel == 5,true);
        ak_ui_button(canvas,layout.behavior,"Behavior",app.media.panel == 4,true);
        ak_ui_button(canvas,layout.mixer,"Mixer",app.media.panel == 1,true);
        ak_ui_button(canvas,layout.timeline,"Timeline",app.media.panel == 2,true);
        ak_ui_button(canvas,layout.designer,"Game UI",app.ui.open,!app.play.active);
        ak_ui_button(canvas,layout.colliders,"F4  Colliders",app.colliders,true);
        let mut stats: Buffer<U8> = ak_text_copy(utf8_bytes("Bodies  "));
        ak_text_unsigned(&mut stats,cast<U64>(len(&app.doc.live.scene.physics.bodies)));
        ak_text_append(&mut stats,utf8_bytes("      Colliders  "));
        ak_text_unsigned(&mut stats,cast<U64>(len(&app.doc.live.scene.physics.colliders)));
        if app.play.active {
            ak_text_append(&mut stats,utf8_bytes("      Tick  "));
            ak_text_unsigned(&mut stats,app.play.ticks);
            ak_text_append(&mut stats,utf8_bytes("      Contacts  "));
            ak_text_unsigned(&mut stats,cast<U64>(app.doc.live.scene.physics.stats.contacts));
        }
        if layout.stats.w >= 90 { ak_ui_text(canvas,layout.stats,slice(&stats,0,len(&stats)),16,0xff85e5ce); }
        if app.reveal && !app.files && len(&app.folded) != 0 {
            let mut id: AkEntityId = app.doc.live.selected;
            while ak_ecs_row(&app.doc.live.scene.world,id) != 0 {
                id = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].family.parent;
                if id.index != 0 && ak_family_folded(&*app,id.index) { app.folded[cast<USize>(id.index)] = zero<AkEntityId>(); }
            }
        }
        let rows: AkPanelRows = ak_panel_rows(app);
        ak_panel_scroll(app,layout,&rows);
        ak_panel_hierarchy(canvas,app,layout,&rows);
        ak_panel_inspector(canvas,app,layout,&rows);
        ak_workspace_status(canvas,app,layout);
        if app.field_ == 36 { ak_palette_draw(canvas,layout,app); }
        return true;
    }
}
