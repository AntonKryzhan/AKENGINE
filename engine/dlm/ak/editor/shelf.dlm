module ak.editor.shelf
import ak.editor.workspace

native {
    record AkShelfRows repr(C) { entries: Buffer<USize>; cols: USize; count: USize; visible: USize; step: I32; }

    fn ak_desk_click(app: &mut AkEditor, key: USize) -> Bool {
        let now: U64 = os_monotonic_ns();
        let twice: Bool = app.desk.click == key && app.desk.last_click != 0 && now-app.desk.last_click < 370000000;
        app.desk.last_click = now; app.desk.click = key;
        if twice { app.desk.last_click = 0; }
        return twice;
    }

    fn ak_shelf_update(app: &mut AkEditor) -> Unit {
        if !app.play.active { ak_trail_push(&mut app.desk.trail,app.doc.live.selected); }
        if app.desk.revision == 0 || (app.doc.live.revision != app.desk.revision && !app.play.active) {
            let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Opened  "));
            if app.desk.revision == 0 { ak_text_append(&mut line,slice(&app.doc.path,0,len(&app.doc.path))); }
            else {
                line = ak_text_copy(utf8_bytes("Revision "));
                ak_text_unsigned(&mut line,app.doc.live.revision);
                if ak_command_enabled(&app.doc,17) {
                    let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
                    ak_text_append(&mut line,utf8_bytes("    ")); ak_text_append(&mut line,slice(&e.name,0,len(&e.name)));
                }
            }
            ak_desk_note(&mut app.desk,slice(&line,0,len(&line)),false);
            app.desk.revision = app.doc.live.revision; app.desk.history_line = 0;
        }
        if app.desk.playing != app.play.active || app.desk.design != app.ui.open {
            let mut context: Buffer<U8> = ak_text_copy(utf8_bytes("Edit"));
            if app.ui.open { context = ak_text_copy(utf8_bytes("UI Designer")); }
            if app.play.active { context = ak_text_copy(utf8_bytes("Play")); }
            ak_text_append(&mut context,utf8_bytes("   Entities ")); ak_text_unsigned(&mut context,cast<U64>(len(&app.doc.live.scene.world.order)));
            ak_text_append(&mut context,utf8_bytes("   Bodies ")); ak_text_unsigned(&mut context,cast<U64>(len(&app.doc.live.scene.physics.bodies)));
            ak_text_append(&mut context,utf8_bytes("   Widgets ")); ak_text_unsigned(&mut context,cast<U64>(len(&app.doc.live.scene.world.widgets)));
            ak_desk_note(&mut app.desk,slice(&context,0,len(&context)),false);
            app.desk.playing = app.play.active; app.desk.design = app.ui.open;
        }
        let error: Bool = len(&app.doc.error) != 0;
        let mut digest: U64 = 0;
        if error { digest = ak_edit_digest(&app.doc.error); }
        else if len(&app.notice) != 0 { digest = ak_edit_digest(&app.notice); }
        if digest != 0 && digest != app.desk.digest {
            if error { ak_desk_note(&mut app.desk,slice(&app.doc.error,0,len(&app.doc.error)),true); }
            else { ak_desk_note(&mut app.desk,slice(&app.notice,0,len(&app.notice)),false); }
        }
        app.desk.digest = digest;
        app.desk.pending_thumb = false;
    }

    fn ak_shelf_index(app: &mut AkEditor) -> Unit {
        if !app.scanned && !app.desk.attempted && !app.play.active {
            app.desk.attempted = true;
            ak_editor_index(app,false);
        }
        let stamp: U64 = ak_edit_digest(&app.browser.folder);
        if stamp != app.desk.folder_hash {
            let previous: Bool = app.browser.browse;
            ak_browser_folders(&mut app.browser,&app.manifest);
            app.browser.browse = previous;
            app.desk.folder_hash = stamp; app.desk.folder_line = 0; app.desk.line = 0;
        }
    }

    fn ak_shelf_match(app: &AkEditor, name: Slice<U8>) -> Bool {
        if app.field_ == 700 { return ak_text_contains(name,slice(&app.text,0,len(&app.text))); }
        return ak_text_contains(name,slice(&app.desk.filter,0,len(&app.desk.filter)));
    }

    fn ak_shelf_rows(app: &AkEditor, r: AkRect) -> AkShelfRows {
        let mut rows: AkShelfRows = zero<AkShelfRows>();
        rows.cols = 1; rows.step = 23;
        if !app.desk.dock.list && r.h >= 80 {
            rows.step = 80;
            rows.cols = cast<USize>(r.w/88);
            if rows.cols == 0 { rows.cols = 1; }
        }
        if r.h < rows.step { return move rows; }
        rows.visible = cast<USize>(r.h/rows.step);
        if (app.browser.filter == 0 || app.browser.filter == 3) && len(&app.browser.folder) == 0 && (app.browser.kind == 0 || app.browser.kind == 2) {
            for i in 0..7 {
                if ak_shelf_match(app,utf8_bytes(ak_asset_primitive(i))) { push(&mut rows.entries,i); }
            }
        }
        for i in 0..len(&app.browser.order) {
            let k: USize = app.browser.order[i];
            let asset: &AkAsset = &app.manifest.records[k];
            if !ak_browser_in_folder(&app.browser,asset) || !ak_card_visible(&app.browser,k) { continue; }
            let mut matched: Bool = false;
            if app.field_ == 700 { matched = ak_card_matches(asset,slice(&app.text,0,len(&app.text))); }
            else { matched = ak_card_matches(asset,slice(&app.desk.filter,0,len(&app.desk.filter))); }
            if matched {
                push(&mut rows.entries,k+7);
            }
        }
        rows.count = (len(&rows.entries)+rows.cols-1)/rows.cols;
        return move rows;
    }

    fn ak_shelf_cell(r: AkRect, rows: &AkShelfRows, i: USize) -> AkRect {
        let w: I32 = (r.w-4)/cast<I32>(rows.cols);
        return AkRect(r.x+cast<I32>(i%rows.cols)*w,r.y+cast<I32>(i/rows.cols)*rows.step,w-2,rows.step-2);
    }

    fn ak_shelf_thumb(app: &mut AkEditor, k: USize, allow: Bool) -> USize {
        let at: USize = ak_card_cached(&mut app.desk,k);
        if at < len(&app.desk.thumbs) { return at; }
        if k >= 7 {
            if allow && !app.play.active && app.browser.check == 0 && app.desk.card_request == 0 &&
                k-7 < len(&app.browser.cards) && app.manifest.records[k-7].bytes <= 8388608 {
                let code: U32 = app.browser.cards[k-7].check;
                if code == 0 || code == 1 || code == 6 { app.desk.card_request = k; }
            }
            return 192;
        }
        let mut item: AkBrowser = zero<AkBrowser>();
        ak_browser_select(&mut item,&app.manifest,&app.doc.root,k);
        return ak_card_cache(&mut app.desk,k,move item.preview);
    }

    fn ak_card_tint(check: U32, packed: U32) -> U32 {
        if check == 2 || check == 3 || packed == 5 { return 0xffff867e; }
        if packed == 2 || check == 4 { return 0xffffbd65; }
        if check == 1 { return 0xff70debb; }
        if check == 6 || check == 5 { return 0xff8cbefa; }
        return 0xff8895a6;
    }

    fn ak_shelf_image(c: &mut AkCanvas, r: AkRect, frame: &AkFrameBuffer) -> Unit {
        if frame.width != 64 || frame.height != 64 { return; }
        let left: I32 = r.x+(r.w-50)/2;
        if c.frame.paint.active && left >= 0 && r.y+3 >= 0 && left+50 <= cast<I32>(c.frame.width) && r.y+53 <= cast<I32>(c.frame.height) {
            let at: USize = len(&c.frame.paint.atlas);
            ak_paint_quad(&mut c.frame.paint,cast<USize>(left),cast<USize>(r.y+3),50,50,0,U32(0x80000000) | cast<U32>(at));
            resize(&mut c.frame.paint.atlas,at+2500);
            for y in 0..50 {
                for x in 0..50 { c.frame.paint.atlas[at+y*50+x] = frame.pixels[(y*64/50)*64+x*64/50]; }
            }
            return;
        }
        for j in 0..50 {
            for i in 0..50 {
                let v: U32 = frame.pixels[(j*64/50)*64+i*64/50];
                if v != 0 { ak_pixel(&mut c.frame,r.x+(r.w-50)/2+cast<I32>(i),r.y+3+cast<I32>(j),v); }
            }
        }
    }

    fn ak_shelf_icon(kind: U32) -> U32 {
        if kind == 2 || kind == 11 { return 95; }
        if kind == 3 { return 113; }
        if kind == 4 { return 97; }
        if kind == 5 { return 41; }
        if kind == 1 { return 98; }
        if kind == 13 { return 118; }
        if kind == 6 || kind == 7 { return 55; }
        return 112;
    }

    fn ak_shelf_tile(c: &mut AkCanvas, app: &AkEditor, r: AkRect, k: USize, at: USize) -> Unit {
        let mut kind: U32 = 2;
        let mut color: U32 = 0xffcbd3df;
        let mut start: USize = 8;
        let path: Buffer<U8> = ak_browser_path(&app.manifest,k);
        if k >= 7 {
            let file: &AkAsset = &app.manifest.records[k-7];
            kind = file.kind;
            if file.risk || file.duplicate { color = 0xffffb466; }
            start = ak_settings_parent(slice(&path,0,len(&path)));
        }
        let name: Slice<U8> = slice(&path,start,len(&path)-start);
        if app.browser.selected == k+1 { ak_chrome_box(c,r,0xff2a5689); color = 0xffffffff; }
        let mut check: U32 = 1; let mut packed: U32 = 0;
        if k >= 7 && k-7 < len(&app.browser.cards) {
            check = app.browser.cards[k-7].check; packed = app.browser.cards[k-7].pack.state;
        }
        let tint: U32 = ak_card_tint(check,packed);
        let mut icon: U32 = 0xff8dbffa;
        if kind == 3 || kind == 4 { icon = 0xff76d3b6; }
        if kind == 6 || kind == 7 { icon = 0xffcda3fb; }
        if r.h > 60 {
            if at < len(&app.desk.thumbs) && app.desk.thumbs[at].image.width == 64 {
                ak_shelf_image(c,r,&app.desk.thumbs[at].image);
            } else {
                ak_chrome_box(c,AkRect(r.x+r.w/2-22,r.y+5,44,44),0xff2f3541);
                ak_symbol(c,r.x+r.w/2-8,r.y+19,ak_shelf_icon(kind),icon);
            }
            if k >= 7 {
                let x: I32 = r.x+r.w-12;
                ak_chrome_box(c,AkRect(x-2,r.y+4,11,11),0xff19212d);
                ak_chrome_box(c,AkRect(x,r.y+6,7,7),tint);
                if packed == 1 { ak_chrome_box(c,AkRect(x,r.y+16,7,2),0xff70debb); }
            }
            ak_ink_center(c,AkRect(r.x+2,r.y+54,r.w-4,23),name,14,color);
        } else {
            ak_symbol(c,r.x+6,r.y+2,ak_shelf_icon(kind),icon);
            let mut end: I32 = r.x+r.w;
            if r.w > 520 {
                end = end-112;
                if k >= 7 { ak_ink(c,AkRect(end,r.y,110,r.h),ak_card_pack_title(packed),ak_card_tint(0,packed)); }
                else { ak_ink(c,AkRect(end,r.y,110,r.h),"Built in",0xff8cbefa); }
            }
            if r.w > 315 {
                end = end-95;
                ak_ink(c,AkRect(end,r.y,91,r.h),ak_card_check_title(check),tint);
            }
            if r.w > 200 {
                end = end-88;
                if kind == 0 { kind = 12; }
                ak_ink(c,AkRect(end,r.y,84,r.h),ak_browser_label(kind),0xff9caabf);
            }
            ak_ui_text(c,AkRect(r.x+29,r.y,end-r.x-34,r.h),slice(&path,0,len(&path)),15,color);
        }
    }

    fn ak_shelf_folders(c: &mut AkCanvas, app: &mut AkEditor, r: AkRect) -> Unit {
        if r.w == 0 { return; }
        let count: USize = len(&app.browser.folders)+2;
        let visible: USize = cast<USize>(r.h/24);
        if app.desk.folder_line+visible > count { app.desk.folder_line = saturating_sub(count,visible); }
        ak_rect(&mut c.frame,r,0xff23272e);
        for i in 0..visible {
            let k: USize = app.desk.folder_line+i;
            if k >= count { break; }
            let y: I32 = r.y+cast<I32>(i)*24;
            let row: AkRect = AkRect(32,y,r.w-37,24);
            let root: Bool = len(&app.browser.folder) == 0;
            if (k == 0 && root && app.browser.kind == 0) || (k == 1 && root && app.browser.kind == 2) {
                ak_rect(&mut c.frame,AkRect(2,y+1,r.w-4,22),0xff34465d);
            }
            if k == 0 {
                ak_symbol(c,9,y+4,54,0xffe6bc76); ak_ink(c,row,"All assets",0xffdce2ed);
            } else if k == 1 && root {
                ak_symbol(c,9,y+4,95,0xff90bff9); ak_ink(c,row,"Meshes",0xffbcc8d8);
            } else if k == 1 {
                ak_symbol(c,9,y+4,66,0xffa4afbf); ak_ink(c,row,"Parent folder",0xffbcc8d8);
            } else {
                let f: AkFolderRow = app.browser.folders[k-2];
                let mut skip: USize = len(&app.browser.folder);
                if skip != 0 { skip = skip+1; }
                ak_symbol(c,9,y+4,54,0xffe6bc76);
                if f.index < len(&app.manifest.records) && f.end >= skip && f.end < len(&app.manifest.records[f.index].source) {
                    ak_ui_text(c,row,slice(&app.manifest.records[f.index].source,skip,f.end-skip),15,0xffccd5e2);
                }
            }
        }
    }
    fn ak_console_report(app: &AkEditor) -> Buffer<U8> {
        let d: &AkDesk = &app.desk;
        let s: &AkScene = &app.doc.live.scene;
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("AK Engine / Editor\r\nScene  "));
        ak_text_append(&mut line,slice(&app.doc.path,0,len(&app.doc.path)));
        ak_text_append(&mut line,utf8_bytes("\r\nRevision ")); ak_text_unsigned(&mut line,app.doc.live.revision);
        ak_text_append(&mut line,utf8_bytes("   entities ")); ak_text_unsigned(&mut line,cast<U64>(len(&s.world.order)));
        ak_text_append(&mut line,utf8_bytes("   bodies ")); ak_text_unsigned(&mut line,cast<U64>(len(&s.physics.bodies)));
        ak_text_append(&mut line,utf8_bytes("   widgets ")); ak_text_unsigned(&mut line,cast<U64>(len(&s.world.widgets)));
        ak_text_append(&mut line,utf8_bytes("   ticks ")); ak_text_unsigned(&mut line,cast<U64>(app.play.ticks));
        if app.play.active {
            ak_text_append(&mut line,utf8_bytes("   PLAY\r\nFlights ")); ak_text_unsigned(&mut line,cast<U64>(len(&app.play.game.arsenal.flights)));
            ak_text_append(&mut line,utf8_bytes("   ricochets ")); ak_text_unsigned(&mut line,app.play.game.arsenal.bounced);
            ak_text_append(&mut line,utf8_bytes("   projectile pairs ")); ak_text_unsigned(&mut line,app.play.game.arsenal.intercepts);
            ak_text_append(&mut line,utf8_bytes("   pair caps ")); ak_text_unsigned(&mut line,app.play.game.arsenal.pair_limits);
        }
        if app.ui.open { ak_text_append(&mut line,utf8_bytes("   UI Designer")); }
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&s.world,id) != 0 {
            let e: &AkEntity = &s.world.entities[cast<USize>(id.index)-1];
            ak_text_append(&mut line,utf8_bytes("\r\nSelected #")); ak_text_unsigned(&mut line,cast<U64>(id.index));
            push(&mut line,U8(47)); ak_text_unsigned(&mut line,cast<U64>(id.generation));
            push(&mut line,U8(32)); ak_text_append(&mut line,slice(&e.name,0,len(&e.name)));
            ak_text_append(&mut line,utf8_bytes("   components ")); ak_text_unsigned(&mut line,cast<U64>(e.components));
            ak_text_append(&mut line,utf8_bytes("   modules ")); ak_text_unsigned(&mut line,cast<U64>(e.modules));
        }
        for i in 0..len(&d.log) {
            let entry: &AkDeskMessage = &d.log[(d.head+i)%len(&d.log)];
            ak_text_append(&mut line,utf8_bytes("\r\n+")); ak_text_unsigned(&mut line,entry.ms-d.log[d.head].ms);
            if entry.error { ak_text_append(&mut line,utf8_bytes(" ms  ERROR  ")); }
            else { ak_text_append(&mut line,utf8_bytes(" ms  Info   ")); }
            ak_text_append(&mut line,slice(&entry.text,0,len(&entry.text)));
        }
        return move line;
    }

    fn ak_shelf_history(c: &mut AkCanvas, app: &mut AkEditor, r: AkWorkspace) -> Unit {
        let d: &AkDesk = &app.desk;
        let doc: &AkDocument = &app.doc;
        let history: Bool = d.dock.tab == 2;
        let n: USize = cast<USize>((r.shelf.h-34)/24);
        if !history {
            ak_ui_button(c,r.shelf_tools[4],"Copy",false,true);
            ak_ui_button(c,r.shelf_tools[1],"Clear",false,true);
            ak_ui_button(c,r.shelf_tools[2],"Errors",d.error_only,true);
        }
        let mut row: USize = 0;
        let mut total: USize = len(&d.log);
        if history { total = doc.count+1; }
        for i in 0..total {
            if row >= n { break; }
            let y: I32 = r.shelf.y+33+cast<I32>(row)*24;
            if history {
                if i < d.history_line { continue; }
                let index: USize = doc.count-i;
                let mut rev: U64 = doc.live.revision;
                let mut color: U32 = 0xffc7d0de;
                let mut label: Utf8 = "Restore";
                if index == doc.cursor {
                    ak_rect(&mut c.frame,AkRect(3,y,r.shelf.w-6,23),0xff2a4d77);
                    label = "Current"; color = 0xffffffff;
                } else {
                    let mut j: USize = index;
                    if j > doc.cursor { j = j-1; color = 0xff8994a6; label = "Redo"; }
                    rev = doc.history[(doc.head+j)%len(&doc.history)].revision;
                }
                ak_ink(c,AkRect(12,y,80,24),label,color);
                let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Revision "));
                ak_text_unsigned(&mut line,rev);
                if rev == doc.saved { ak_text_append(&mut line,utf8_bytes("     Saved")); }
                ak_ui_text(c,AkRect(104,y,r.shelf.w-115,24),slice(&line,0,len(&line)),15,color);
            } else {
                if i < d.console_line { continue; }
                let entry: &AkDeskMessage = &d.log[(d.head+total-i-1)%total];
                if d.error_only && !entry.error { continue; }
                let mut color: U32 = 0xffcbd4df;
                let mut title: Utf8 = "Info";
                if entry.error { color = 0xffff9692; title = "Error"; }
                ak_ink(c,AkRect(13,y,58,24),title,color);
                ak_ui_text(c,AkRect(78,y,r.shelf.w-365,24),slice(&entry.text,0,len(&entry.text)),15,color);
            }
            row = row+1;
        }
        if row == 0 { ak_ink(c,AkRect(14,r.shelf.y+34,230,25),"No matching messages",0xff9aa7ba); }
    }

    fn ak_shelf_draw(c: &mut AkCanvas, app: &mut AkEditor, r: AkWorkspace) -> Unit {
        let dock: AkDock = app.desk.dock;
        if r.shelf.h == 0 { return; }
        ak_rect(&mut c.frame,r.shelf,0xff1e2229);
        ak_rect(&mut c.frame,AkRect(0,r.shelf.y,r.shelf.w,30),0xff282d36);
        for i in 0..3 {
            let item: AkRect = r.controls[54+i];
            let labels: Array<Utf8,3> = array<Array<Utf8,3>>("Project","Console","History");
            let mut color: U32 = 0xffadb7c7;
            if i == cast<USize>(dock.tab) {
                color = 0xfff0f3f9;
                ak_rect(&mut c.frame,item,0xff1e2229);
                ak_rect(&mut c.frame,AkRect(item.x,item.y,item.w,2),0xff569aff);
            }
            ak_symbol(c,item.x+9,item.y+7,cast<U32>(i)+54,color);
            ak_ink(c,AkRect(item.x+31,item.y+1,60,28),labels[i],color);
        }
        if dock.tab != 0 {
            ak_shelf_history(c,app,r);
            let bar: AkRect = ak_scroll_track(r);
            let n: USize = cast<USize>(bar.h/24);
            if dock.tab == 2 { ak_scroll_draw(&mut c.frame,bar,app.desk.history_line,app.doc.count+1,n); }
            else { ak_scroll_draw(&mut c.frame,bar,app.desk.console_line,len(&app.desk.log),n); }
            return;
        }
        ak_search_box(c,app,r.query,700,&app.desk.filter,"Search assets   Ctrl+Shift+F");
        ak_shelf_folders(c,app,r.folders);
        let mut end: I32 = r.shelf.w;
        for i in 0..11 {
            let b: AkRect = r.shelf_tools[i];
            if b.w == 0 { break; }
            end = b.x;
            let mut icon: U32 = 0;
            if i == 0 { icon = 107; if dock.list { icon = 106; } }
            if i == 3 { icon = 108; }
            if i == 6 { icon = 54; }
            if i == 7 { icon = 66; }
            if icon != 0 { ak_symbol(c,b.x+6,b.y+3,icon,0xffb5c3d6); }
            else {
                let mut label: Utf8 = "Import";
                if i == 1 { label = ak_browser_sort_name(app.browser.sort); }
                if i == 2 { label = ak_browser_label(app.browser.kind); }
                if i == 5 { label = "Use"; }
                if i == 8 { label = "Info"; }
                if i == 9 { label = ak_card_filter_title(app.browser.filter); }
                if i == 10 {
                    label = "Check all";
                    if app.browser.check != 0 {
                        let mut progress: Buffer<U8> = ak_text_copy(utf8_bytes("Stop  "));
                        if len(&app.browser.cards) != 0 {
                            ak_text_unsigned(&mut progress,cast<U64>(100*app.browser.cursor/len(&app.browser.cards)));
                            push(&mut progress,U8(37));
                        }
                        ak_chrome_box(c,b,0xff754932);
                        ak_ink_center(c,b,slice(&progress,0,len(&progress)),14,0xffffdfaa);
                        continue;
                    }
                }
                let mut tint: U32 = 0xff333944;
                if (i == 9 && app.browser.filter != 0) || (i == 2 && app.browser.kind != 0) { tint = 0xff2b578b; }
                ak_chrome_box(c,b,tint);
                ak_ink_center(c,b,utf8_bytes(label),14,0xffe1e6ee);
            }
        }
        let path: AkRect = AkRect(r.contents.x+6,r.shelf.y+33,end-r.contents.x-8,23);
        if len(&app.browser.folder) == 0 { ak_ink(c,path,"Assets",0xffccd7e5); }
        else { ak_ui_text(c,path,slice(&app.browser.folder,0,len(&app.browser.folder)),15,0xffccd7e5); }
        let rows: AkShelfRows = ak_shelf_rows(app,r.contents);
        let limit: USize = saturating_sub(rows.count,rows.visible);
        if app.desk.line > limit { app.desk.line = limit; }
        app.desk.card_request = 0;
        for i in 0..rows.visible*rows.cols {
            let offset: USize = app.desk.line*rows.cols+i;
            if offset >= len(&rows.entries) { break; }
            let k: USize = rows.entries[offset];
            let mut at: USize = 192;
            if i < 160 && (rows.step > 30 || k >= 7) { at = ak_shelf_thumb(app,k,true); }
            ak_shelf_tile(c,app,ak_shelf_cell(r.contents,&rows,i),k,at);
        }
        if len(&rows.entries) == 0 { ak_ink(c,AkRect(path.x,path.y+30,260,25),"No assets match your filters",0xff99a6ba); }
        ak_scroll_draw(&mut c.frame,r.contents,app.desk.line,rows.count,rows.visible);
        if r.folders.w != 0 { ak_scroll_draw(&mut c.frame,r.folders,app.desk.folder_line,len(&app.browser.folders)+2,cast<USize>(r.folders.h/24)); }
    }

    fn ak_scroll_move(app: &mut AkEditor, y: I32) -> Unit {
        let s: AkScrollDrag = app.scroll;
        if s.travel <= 0 { return; }
        let pos: I32 = ak_desk_clamp(y-s.top-s.offset,0,s.travel);
        let at: USize = (cast<USize>(pos)*s.limit+cast<USize>(s.travel/2))/cast<USize>(s.travel);
        if s.target == 1 { app.hierarchy = at; app.reveal = false; }
        if s.target == 2 { app.inspector = at; }
        if s.target == 3 { app.desk.line = at; }
        if s.target == 4 { app.desk.folder_line = at; }
        if s.target == 5 { app.desk.console_line = at; }
        if s.target == 6 { app.desk.history_line = at; }
        if s.target == 7 { app.graphics.first = at; }
        if s.target == 8 && at < len(&app.project.levels) { app.project_row = at; }
    }

    fn ak_scroll_track(r: AkWorkspace) -> AkRect {
        return AkRect(0,r.shelf.y+33,r.shelf.w,r.shelf.h-34);
    }

    fn ak_scroll_press(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32) -> Bool {
        let areas: Array<AkRect,5> = array<Array<AkRect,5>>(r.list,r.properties,r.contents,r.folders,ak_scroll_track(r));
        for i in 0..5 {
            let b: AkRect = areas[i];
            if b.w < 18 || x < b.x+b.w-14 || !ak_rect_hit(b,x,y) { continue; }
            let mut count: USize = 0; let mut at: USize = 0;
            let mut visible: USize = ak_panel_capacity(b);
            let mut target: USize = i+1;
            if i < 2 {
                let rows: AkPanelRows = ak_panel_rows(&*app);
                if i == 0 { count = len(&rows.entries); at = app.hierarchy; }
                else { count = len(&rows.fields); at = app.inspector; }
            } else if i == 4 {
                if app.desk.dock.tab == 0 { continue; }
                visible = cast<USize>(b.h/24);
                count = len(&app.desk.log); at = app.desk.console_line;
                if app.desk.dock.tab == 2 { target = 6; count = app.doc.count+1; at = app.desk.history_line; }
            } else if app.desk.dock.tab != 0 { continue; }
            else if i == 2 {
                let rows: AkShelfRows = ak_shelf_rows(&*app,b);
                visible = rows.visible; count = rows.count; at = app.desk.line;
            } else { visible = cast<USize>(b.h/24); count = len(&app.browser.folders)+2; at = app.desk.folder_line; }
            let h: AkRect = ak_scroll_thumb(b,at,count,visible);
            if h.w == 0 { continue; }
            let mut offset: I32 = y-h.y;
            let outside: Bool = offset < 0 || offset >= h.h;
            if outside { offset = h.h/2; }
            app.scroll = AkScrollDrag(target,b.y,b.h-h.h,offset,count-visible);
            if outside { ak_scroll_move(app,y); }
            return true;
        }
        return false;
    }

    fn ak_shelf_scroll(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, up: Bool) -> Unit {
        if app.desk.dock.tab == 0 {
            if ak_rect_hit(r.folders,x,y) {
                if up { app.desk.folder_line = saturating_sub(app.desk.folder_line,USize(2)); }
                else { app.desk.folder_line = app.desk.folder_line+2; }
            } else if up { app.desk.line = saturating_sub(app.desk.line,USize(1)); }
            else { app.desk.line = app.desk.line+1; }
        } else {
            let n: USize = cast<USize>((r.shelf.h-34)/24);
            let history: Bool = app.desk.dock.tab == 2;
            let mut total: USize = len(&app.desk.log); let mut line: USize = app.desk.console_line;
            if history { total = app.doc.count+1; line = app.desk.history_line; }
            if up { line = saturating_sub(line,USize(2)); }
            else { line = line+2; }
            if line+n > total { line = saturating_sub(total,n); }
            if history { app.desk.history_line = line; } else { app.desk.console_line = line; }
        }
    }

    fn ak_shelf_press(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32) -> Unit {
        if app.desk.dock.tab == 2 {
            if app.play.active || y < r.shelf.y+33 { return; }
            let row: USize = cast<USize>((y-r.shelf.y-33)/24);
            let offset: USize = app.desk.history_line+row;
            if offset > app.doc.count || row >= cast<USize>((r.shelf.h-34)/24) { return; }
            let target: USize = app.doc.count-offset;
            while app.doc.cursor != target {
                let redo: Bool = app.doc.cursor < target;
                if !ak_edit_history(&mut app.doc,redo) { break; }
            }
            app.inspector = 0; app.reveal = true; app.ui.hud.invalid = true;
            return;
        }
        if app.desk.dock.tab == 1 {
            if ak_rect_hit(r.shelf_tools[4],x,y) {
                app.text_clip = ak_console_report(&*app);
                if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                    app.doc.error = ak_text_copy(utf8_bytes("Cannot copy console to Windows clipboard"));
                } else { app.notice = ak_text_copy(utf8_bytes("Diagnostics copied")); }
            }
            if ak_rect_hit(r.shelf_tools[1],x,y) { resize(&mut app.desk.log,0); app.desk.head = 0; app.desk.console_line = 0; }
            if ak_rect_hit(r.shelf_tools[2],x,y) { app.desk.error_only = !app.desk.error_only; app.desk.console_line = 0; }
            return;
        }
        if app.play.active { return; }
        if ak_rect_hit(r.query,x,y) {
            if x >= r.query.x+r.query.w-23 { resize(&mut app.desk.filter,0); app.desk.line = 0; }
            else { ak_editor_begin_text(app,700); }
            return;
        }
        if ak_rect_hit(r.folders,x,y) {
            let key: USize = app.desk.folder_line+cast<USize>((y-r.folders.y)/24);
            if key >= len(&app.browser.folders)+2 { return; }
            if key == 1 && len(&app.browser.folder) == 0 { app.browser.kind = 2; }
            else if ak_browser_enter(&mut app.browser,&app.manifest,key) { app.browser.kind = 0; }
            app.hierarchy = 0; app.desk.line = 0; resize(&mut app.desk.filter,0);
            return;
        }
        for i in 0..11 {
            if !ak_rect_hit(r.shelf_tools[i],x,y) { continue; }
            if i == 0 { ak_editor_command(app,89,utf8_bytes(""),true); }
            if i == 1 { app.browser.sort = (app.browser.sort+1)%5; ak_browser_order(&mut app.browser,&app.manifest); }
            if i == 2 { app.desk.menu = 10; app.desk.x = x; app.desk.y = y; app.desk.item = 0; }
            if i == 3 { ak_editor_command(app,8,utf8_bytes(""),true); }
            if i == 4 { ak_editor_import_dialog(app); }
            if i == 5 && app.browser.selected != 0 {
                let key: USize = app.browser.selected-1; let point: AkWorldPosition = app.view.focus;
                ak_studio_use(app,key,point,0);
            }
            if i == 6 { ak_editor_begin_text(app,279); }
            if i == 7 { ak_browser_enter(&mut app.browser,&app.manifest,1); }
            if i == 8 {
                if app.browser.selected >= 8 && app.browser.selected-8 < len(&app.browser.cards) { app.browser.info = true; }
                else { app.notice = ak_text_copy(utf8_bytes("Select a project file to inspect its import and package status")); }
                return;
            }
            if i == 9 { app.browser.filter = (app.browser.filter+1)%7; app.hierarchy = 0; }
            if i == 10 && !app.play.active {
                if app.browser.check == 0 { ak_cards_reset(app,true); }
                else {
                    app.browser.generation = wrapping_add(app.browser.generation,U64(1)); app.browser.check = 0;
                    app.browser.reorder = app.browser.sort == 4;
                }
                return;
            }
            app.desk.line = 0;
            return;
        }
        if !ak_rect_hit(r.contents,x,y) { return; }
        let rows: AkShelfRows = ak_shelf_rows(&*app,r.contents);
        for i in 0..rows.visible*rows.cols {
            let at: USize = app.desk.line*rows.cols+i;
            if at >= len(&rows.entries) { break; }
            if !ak_rect_hit(ak_shelf_cell(r.contents,&rows,i),x,y) { continue; }
            let k: USize = rows.entries[at];
            if !ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,k) { return; }
            ak_editor_reset_message(app);
            let path: Buffer<U8> = ak_browser_path(&app.manifest,k);
            app.notice = ak_edit_copy(&path);
            ak_text_append(&mut app.notice,utf8_bytes("    /    "));
            ak_text_append(&mut app.notice,slice(&app.browser.status,0,len(&app.browser.status)));
            let mut drag: AkDrop = zero<AkDrop>();
            drag.revision = app.doc.live.revision; drag.kind = 1; drag.key = k;
            drag.x = x; drag.y = y; drag.origin_x = x; drag.origin_y = y;
            if k >= 7 { drag.guid = app.manifest.records[k-7].guid; }
            app.drop = drag;
            return;
        }
    }
}
