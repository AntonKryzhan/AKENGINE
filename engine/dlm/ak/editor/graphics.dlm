module ak.editor.graphics
import ak.editor.document
import ak.vk_graphics

native {
    record AkGraphicsPanel repr(C) {
        open: Bool; scope: USize; tab: USize; first: USize; hot: USize;
        limit: U32; stored: Array<AkGraphics,2>; draft: Array<AkGraphics,2>;
    }

    fn ak_fsr_name(mode: USize) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Off","Native AA","Quality","Balanced","Performance","Ultra Perf.");
        return names[mode];
    }

    fn ak_graphics_path(doc: &AkDocument, scope: USize) -> Buffer<U8> {
        let path: Buffer<U8> = ak_edit_settings(doc);
        if scope == 1 { return move path; }
        let all: Slice<U8> = slice(&path,0,len(&path));
        let mut file: Buffer<U8> = ak_text_copy(slice(&all,0,ak_settings_parent(all)));
        ak_text_append(&mut file,utf8_bytes(".akcache/editor.graphics"));
        return move file;
    }

    fn ak_graphics_load(panel: &mut AkGraphicsPanel, doc: &AkDocument) -> Bool {
        let mut ok: Bool = true;
        *panel = zero<AkGraphicsPanel>();
        for i in 0..2 {
            let path: Buffer<U8> = ak_graphics_path(doc,i);
            let config: AkSettingsLoad = ak_settings_load(slice(&path,0,len(&path)),true);
            panel.stored[i] = ak_graphics_defaults();
            if config.status == 0 {
                panel.stored[i] = config.value.graphics;
                if i == 1 { panel.limit = config.value.frames_in_flight; }
            }
            else if config.status != 3 { ok = false; }
        }
        panel.draft = panel.stored;
        return ok;
    }

    fn ak_graphics_dirty(panel: &AkGraphicsPanel, scope: USize) -> Bool {
        return !ak_graphics_same(&panel.draft[scope],&panel.stored[scope]);
    }

    // Keep comments, third-party keys and unrelated edits in project.aksettings.
    fn ak_graphics_replace(raw: Slice<U8>, next: &AkGraphics) -> Buffer<U8> {
        let mut out: Buffer<U8> = buffer<U8>(0);
        let mut at: USize = 0;
        while at < len(raw) {
            let start: USize = at;
            while at < len(raw) && raw[at] != 10 { at = at+1; }
            let mut eq: USize = start;
            while eq < at && raw[eq] != 61 { eq = eq+1; }
            let key: AkSettingsRange = ak_settings_trim(raw,start,eq);
            if at < len(raw) { at = at+1; }
            if key.count >= 9 && ak_text_equal(slice(&raw,key.at,9),utf8_bytes("graphics.")) &&
                ak_graphics_index(slice(&raw,key.at+9,key.count-9)) < 56 { continue; }
            ak_text_append(&mut out,slice(&raw,start,at-start));
        }
        if len(&out) == 0 { ak_text_append(&mut out,utf8_bytes("AKSETTINGS 1\n")); }
        if out[len(&out)-1] != 10 { push(&mut out,U8(10)); }
        ak_graphics_write(&mut out,next);
        return move out;
    }

    fn ak_graphics_save(panel: &mut AkGraphicsPanel, doc: &mut AkDocument) -> Bool {
        let scope: USize = panel.scope;
        let path: Buffer<U8> = ak_graphics_path(&*doc,scope);
        let file: Slice<U8> = slice(&path,0,len(&path));
        let old: OsRead = os_file_read(file,67108864);
        let mut previous: AkGraphics = ak_graphics_defaults();
        if old.status == 0 {
            let config: AkSettingsLoad = ak_settings_parse(slice(&old.bytes,0,len(&old.bytes)));
            if config.status != 0 { return ak_edit_fail(doc,"Cannot replace invalid settings",file,config.status); }
            previous = config.value.graphics;
        } else if old.status != 2 && old.status != 3 {
            return ak_edit_fail(doc,"Cannot read graphics settings",file,old.status);
        }
        if !ak_graphics_same(&previous,&panel.stored[scope]) {
            return ak_edit_fail(doc,"Graphics changed on disk. Reload settings",file,0);
        }
        if !ak_graphics_dirty(&*panel,scope) { return true; }
        let next: AkGraphics = panel.draft[scope];
        let output: Buffer<U8> = ak_graphics_replace(slice(&old.bytes,0,len(&old.bytes)),&next);
        let text: Slice<U8> = slice(&output,0,len(&output));
        let check: AkSettingsLoad = ak_settings_parse(text);
        if check.status != 0 || !ak_graphics_same(&check.value.graphics,&next) || len(text) > 67108864 {
            return ak_edit_fail(doc,"Invalid graphics settings",file,check.status);
        }
        let parent: USize = ak_settings_parent(file);
        let mut status: I32 = 0;
        if parent != 0 { status = os_make_directories(slice(&file,0,parent)); }
        if status == 0 { status = os_file_write_atomic(file,text); }
        if status != 0 { return ak_edit_fail(doc,"Cannot save graphics settings",file,status); }
        panel.stored[scope] = next;
        return true;
    }

    fn ak_graphics_preset(i: USize) -> AkGraphics {
        let mut g: AkGraphics = ak_graphics_defaults();
        if i >= 4 { return g; }
        g.configured = true;
        let pages: Array<U32,4> = array<Array<U32,4>>(64,128,192,256);
        let faces: Array<U32,4> = array<Array<U32,4>>(6,16,32,64);
        let slices: Array<U32,4> = array<Array<U32,4>>(16,32,48,64);
        let budget: Array<U32,4> = array<Array<U32,4>>(16,32,64,128);
        let upload: Array<U32,4> = array<Array<U32,4>>(512,2048,4096,8192);
        g.values[3] = slices[i]; g.values[10] = upload[i];
        g.values[13] = pages[i]; g.values[18] = faces[i]; g.values[23] = budget[i];
        if i < 2 { g.values[11] = 60; g.values[28] = 1; g.values[29] = 12; }
        if i == 0 {
            g.values[2] = 0; g.values[14] = 0; g.values[15] = 0; g.values[17] = 0;
            for k in 38..45 { g.values[k] = 1; }
        }
        if i == 1 { g.values[40] = 1; g.values[43] = 1; }
        if i == 3 {
            g.values[19] = 1; g.values[20] = 1; g.values[28] = 4;
            g.values[29] = 48; g.values[7] = 75;
        }
        return g;
    }

    fn ak_graphics_assign(g: &mut AkGraphics, i: USize, n: U64) -> Bool {
        if !ak_graphics_valid(i,n) { return false; }
        if !g.configured { *g = ak_graphics_defaults(); g.configured = true; }
        g.values[i] = cast<U32>(n);
        if i == 12 && n != 0 { g.values[24] = 0; }
        if i == 24 && n != 0 { g.values[12] = 0; }
        return true;
    }

    // Buttons visit common distances. Direct input retains every whole metre.
    fn ak_graphics_distance(v: U32, up: Bool) -> U32 {
        let stops: Array<U32,36> = array<Array<U32,36>>(
            0,16,32,48,64,96,128,192,256,384,512,768,1000,1024,1500,2000,2048,3000,
            4000,4096,6000,8000,8192,12000,16000,16384,24000,32000,32768,64000,
            125000,250000,500000,1000000,2000000,4000000);
        let mut prev: U32 = 0;
        for j in 0..36 {
            if up && stops[j] > v { return stops[j]; }
            if !up && stops[j] >= v { return prev; }
            prev = stops[j];
        }
        if up { return 8000000; }
        return prev;
    }

    fn ak_graphics_change(g: &mut AkGraphics, i: USize, up: Bool) -> Unit {
        let r: AkGraphicsRange = ak_graphics_range(i);
        let v: U32 = g.values[i];
        let mut n: U32 = saturating_sub(v,r.step);
        if up { n = v+r.step; }
        if r.high <= 2 {
            if up { n = (v+1)%(r.high+1); }
            else { n = (v+r.high)%(r.high+1); }
        }
        if i == 55 || (i == 53 && (v > 64 || (up && v == 64))) { n = ak_graphics_distance(v,up); }
        if i == 22 { n = v/2; if up { n = v*2; } }
        if (i == 7 || i == 54) && v == 801 && !up { n = 800; }
        if i == 11 && n < 15 { n = 0; if up { n = 15; } }
        if i == 48 && n < 25 { n = 0; if up { n = 25; } }
        if n < r.low { n = r.low; }
        if n > r.high { n = r.high; }
        if n != v { ak_graphics_assign(g,i,cast<U64>(n)); }
    }

    fn ak_graphics_preview(panel: &AkGraphicsPanel, game: Bool) -> AkGraphics {
        if panel.open { return panel.draft[panel.scope]; }
        if game { return panel.stored[1]; }
        return panel.stored[0];
    }

    fn ak_graphics_open(panel: &mut AkGraphicsPanel, game: Bool) -> Unit {
        if !panel.open {
            for i in 0..2 {
                if !panel.stored[i].configured { panel.stored[i] = ak_graphics_defaults(); }
            }
            panel.open = true; panel.draft = panel.stored; panel.scope = 0;
            if game { panel.scope = 1; }
            panel.first = 0; panel.hot = 0;
        }
    }

    fn ak_graphics_line(panel: &mut AkGraphicsPanel, doc: &mut AkDocument, action: Slice<U8>, args: Slice<U8>) -> Bool {
        if ak_text_equal(action,utf8_bytes("close")) && len(args) == 0 {
            panel.open = false; panel.draft = panel.stored; return true;
        }
        ak_graphics_open(panel,false);
        if ak_text_equal(action,utf8_bytes("tab")) {
            let tabs: Array<Utf8,8> = array<Array<Utf8,8>>("graphics","quality","shadows","probes","rt","environment","post","scene");
            for i in 0..8 {
                if ak_text_equal(args,utf8_bytes(tabs[i])) { panel.tab = i; panel.first = 0; return true; }
            }
            return false;
        }
        if ak_text_equal(action,utf8_bytes("save")) && len(args) == 0 { return ak_graphics_save(panel,doc); }
        if ak_text_equal(action,utf8_bytes("revert")) && len(args) == 0 {
            panel.draft[panel.scope] = panel.stored[panel.scope]; return true;
        }
        if ak_text_equal(action,utf8_bytes("game")) { panel.scope = 1; }
        else if ak_text_equal(action,utf8_bytes("editor")) { panel.scope = 0; }
        else { return false; }
        if len(args) == 0 { return true; }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let key: AkSceneSpan = ak_scene_word(args,&mut cursor);
        let value: AkSceneSpan = ak_scene_word(args,&mut cursor);
        ak_scene_skip_space(args,&mut cursor);
        if !cursor.valid || cursor.next != len(args) || value.count == 0 { return false; }
        if ak_scene_equals(args,key,utf8_bytes("preset")) {
            let names: Array<Utf8,5> = array<Array<Utf8,5>>("low","medium","high","ultra","default");
            for i in 0..5 {
                if ak_scene_equals(args,value,utf8_bytes(names[i])) { panel.draft[panel.scope] = ak_graphics_preset(i); return true; }
            }
            return false;
        }
        let index: USize = ak_graphics_index(slice(&args,key.start,key.count));
        let n: AkTextNumber = ak_text_number(slice(&args,value.start,value.count),10);
        return n.valid && ak_graphics_assign(&mut panel.draft[panel.scope],index,n.value);
    }
}
