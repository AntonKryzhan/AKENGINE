module ak.editor.texgen_library
import ak.editor.startup
import ak.editor.texgen_tools

native {
    fn ak_tex_choice(t: &AkTexGen) -> USize {
        if t.browser.focus >= len(&t.matches) { return 0; }
        return t.matches[t.browser.focus]+1;
    }

    fn ak_tex_has_tile(t: &AkTexGen, id: USize) -> Bool {
        return len(&t.browser.bank) >= 24+(id+1)*27648 ||
            (id < len(&t.browser.tiles) && len(&t.browser.tiles[id]) == 9216);
    }

    fn ak_tex_library_name(t: &AkTexGen, id: USize) -> Buffer<U8> {
        let item: AkTexEntry = t.entries[id];
        let mut name: Buffer<U8> = ak_text_copy(slice(&t.catalog,item.start,item.name));
        for i in 0..len(&name) { if name[i] == 95 { name[i] = 32; } }
        return move name;
    }

    fn ak_tex_matches(t: &AkTexGen, id: USize) -> Bool {
        let item: AkTexEntry = t.entries[id];
        if t.browser.group != 0 && item.category != t.browser.group { return false; }
        if t.browser.filter == 1 && t.browser.stars[id] == 0 { return false; }
        let n: USize = len(&t.query);
        if n == 0 { return true; }
        if t.query[0] == 35 {
            let mut k: USize = 0;
            for i in 1..n {
                if t.query[i] < 48 || t.query[i] > 57 || k > len(&t.entries) { return false; }
                k = k*10+cast<USize>(t.query[i]-48);
            }
            return k == id+1;
        }
        let name: Slice<U8> = slice(&t.catalog,item.start,item.name);
        let mut begin: USize = 0;
        for i in 0..n+1 {
            if i != n && t.query[i] != 32 && t.query[i] != 95 { continue; }
            if i > begin && !ak_text_contains(name,slice(&t.query,begin,i-begin)) { return false; }
            begin = i+1;
        }
        return true;
    }

    fn ak_tex_precedes(t: &AkTexGen, left: USize, right: USize) -> Bool {
        let a: AkTexEntry = t.entries[left]; let b: AkTexEntry = t.entries[right];
        if t.browser.sort == 2 && a.nodes != b.nodes { return a.nodes > b.nodes; }
        for i in 0..a.name {
            if i == b.name { return false; }
            let x: U32 = ak_text_fold(cast<U32>(t.catalog[a.start+i]));
            let y: U32 = ak_text_fold(cast<U32>(t.catalog[b.start+i]));
            if x != y { return x < y; }
        }
        if a.name != b.name { return a.name < b.name; }
        return left < right;
    }

    // Sort only when the filter changes. Keep the original index for duplicate names.
    fn ak_tex_refilter(t: &mut AkTexGen, keep: USize) -> Unit {
        resize(&mut t.matches,0);
        let mut count: USize = len(&t.entries);
        if t.browser.filter == 2 { count = len(&t.browser.recent); }
        for j in 0..count {
            let mut id: USize = j;
            if t.browser.filter == 2 { id = t.browser.recent[j]; }
            if id < len(&t.entries) && ak_tex_matches(&*t,id) { push(&mut t.matches,id); }
        }
        let n: USize = len(&t.matches);
        if t.browser.sort != 0 && n > 1 {
            let mut out: Buffer<USize> = buffer<USize>(n);
            let mut width: USize = 1;
            while width < n {
                let mut start: USize = 0;
                while start < n {
                    let mut mid: USize = start+width;
                    let mut end: USize = mid+width;
                    if mid > n { mid = n; }
                    if end > n { end = n; }
                    let mut i: USize = start; let mut j: USize = mid;
                    for k in start..end {
                        if j == end || (i < mid && ak_tex_precedes(&*t,t.matches[i],t.matches[j])) {
                            out[k] = t.matches[i]; i = i+1;
                        } else { out[k] = t.matches[j]; j = j+1; }
                    }
                    start = end;
                }
                for k in 0..n { t.matches[k] = out[k]; }
                width = width*2;
            }
        }
        t.browser.first = 0; t.browser.focus = 0; t.browser.hover = 0; t.browser.applied = 0; t.browser.error = false;
        if keep != 0 {
            for j in 0..n { if t.matches[j]+1 == keep { t.browser.focus = j; t.browser.first = j; break; } }
        }
    }

    fn ak_tex_reset_view(b: &mut AkTexBrowser) -> Unit {
        b.raster_id = 0; b.zoom = 0; b.pan_x = 0.0; b.pan_y = 0.0;
        b.yaw = 0.48869219; b.pitch = 0.31415927;
        b.light_yaw = 0.66322512; b.light_pitch = 0.48869219;
        b.key_light = 1.35; b.ambient = 0.22; b.tint = 0;
    }

    fn ak_tex_library_open(t: &mut AkTexGen) -> Unit {
        ak_editor_event("Library open, bank state",cast<I32>(t.browser.state));
        if !t.browser.initialized {
            t.browser.initialized = true; t.browser.shape = 1;
            ak_tex_reset_view(&mut t.browser);
        }
        if t.tab == 1 { t.scroll = 0; }
        t.tab = 2; t.wire = 0; t.browser.capture = 0; t.browser.menu = false;
        t.browser.offline = false; t.browser.request = 0;
        if t.browser.state == 3 { t.browser.state = 0; }
        t.query = ak_tex_take(&mut t.browser.saved);
        let mut keep: USize = t.browser.last;
        if keep == 0 { keep = t.index; }
        ak_tex_refilter(t,keep);
    }

    fn ak_tex_library_leave(t: &mut AkTexGen) -> Unit {
        ak_editor_event("Library leave, selection",cast<I32>(ak_tex_choice(&*t)));
        t.browser.last = ak_tex_choice(&*t); t.browser.saved = ak_tex_take(&mut t.query);
        resize(&mut t.matches,0); t.tab = 0; t.browser.menu = false; t.browser.capture = 0;
        t.browser.applied = 0; t.browser.replace = false;
    }

    fn ak_tex_library_accept(t: &mut AkTexGen) -> Bool {
        let choice: USize = ak_tex_choice(&*t);
        if choice == 0 { return false; }
        let id: USize = choice-1;
        if t.index != choice && !ak_tex_select(t,id) { t.browser.error = true; return false; }
        let mut recent: Buffer<USize> = buffer<USize>(0);
        push(&mut recent,id);
        for i in 0..len(&t.browser.recent) {
            if len(&recent) >= 32 { break; }
            if t.browser.recent[i] != id { push(&mut recent,t.browser.recent[i]); }
        }
        t.browser.recent = move recent; t.browser.save = true;
        // Only an explicit Open graph/Enter changes the workspace and shows nodes.
        ak_tex_library_leave(t);
        t.board = true; t.wire = 0; t.grip = 0; t.preview_current = false;
        ak_editor_event("Open graph nodes",cast<I32>(len(&t.graph.nodes)));
        return true;
    }

    fn ak_tex_bank_valid(bank: &Buffer<U8>, count: USize, key: U64) -> Bool {
        return count != 0 && count <= 2048 && len(bank) == 24+count*96*96*3 &&
            read_le<U32>(bank,0) == U32(0x31504b41) && read_le<U32>(bank,4) == cast<U32>(count) &&
            read_le<U64>(bank,8) == key && read_le<U64>(bank,16) ==
            ak_asset_hash(slice(bank,24,len(bank)-24),U64(14695981039346656037));
    }

    fn ak_tex_preferences(b: &mut AkTexBrowser) -> Unit {
        if len(&b.path) == 0 { return; }
        let path: Slice<U8> = slice(&b.path,0,len(&b.path));
        let n: USize = len(&b.stars);
        if b.save {
            let mut bytes: Buffer<U8> = buffer<U8>(16+n+4*len(&b.recent));
            write_le<U32>(&mut bytes,0,U32(0x31425441)); write_le<U32>(&mut bytes,4,cast<U32>(n));
            write_le<U64>(&mut bytes,8,b.key);
            for i in 0..n { bytes[16+i] = b.stars[i]; }
            for i in 0..len(&b.recent) { write_le<U32>(&mut bytes,16+n+4*i,cast<U32>(b.recent[i])); }
            b.write_error = os_make_directories(slice(&b.path,0,ak_settings_parent(path))) != 0 ||
                os_file_write_atomic(path,slice(&bytes,0,len(&bytes))) != 0;
            return;
        }
        let file: OsRead = os_file_read(path,144+n);
        let size: USize = len(&file.bytes);
        if file.status != 0 || size < 16+n || (size-16-n)%4 != 0 || read_le<U32>(&file.bytes,0) != U32(0x31425441) ||
            read_le<U32>(&file.bytes,4) != cast<U32>(n) || read_le<U64>(&file.bytes,8) != b.key { return; }
        for i in 0..n { if file.bytes[16+i] == 1 { b.stars[i] = 1; } }
        for i in 0..(size-16-n)/4 {
            let id: USize = cast<USize>(read_le<U32>(&file.bytes,16+n+i*4));
            if id >= n { continue; }
            let mut found: Bool = false;
            for j in 0..len(&b.recent) { if b.recent[j] == id { found = true; break; } }
            if !found { push(&mut b.recent,id); }
        }
    }

    // Independent from compute. A slow shader build must never hold up the catalog.
    unsafe fn ak_tex_bank_windows(arg: OpaqueHandle) -> U32 {
        let work: Ptr<AkTexGen> = handle_ptr<AkTexGen>(arg);
        ak_editor_event("Library worker, items",cast<I32>(len(&(*work).browser.stars)));
        if (*work).browser.save { ak_tex_preferences(&mut (*work).browser); return 0; }
        if len(&(*work).browser.stars) == 0 && !ak_tex_catalog(&mut *work) { return 1; }
        let b: &mut AkTexBrowser = &mut (*work).browser;
        ak_tex_preferences(b);
        ak_editor_event("Library preferences loaded",cast<I32>(len(&b.recent)));
        let mut bank: Buffer<U8> = ak_tex_embedded(462,56623128);
        if !ak_tex_bank_valid(&bank,len(&b.stars),b.key) {
            bank = ak_tex_asset("TexGen.aktpreview",56623128);
            if !ak_tex_bank_valid(&bank,len(&b.stars),b.key) { return 0; }
        }
        ak_editor_event("Library verified bank bytes",cast<I32>(len(&bank)));
        b.bank = move bank;
        return 0;
    }

    unsafe fn ak_tex_bank_linux(arg: OpaqueHandle) -> OpaqueHandle {
        ak_tex_bank_windows(arg);
        return ak_vk_null();
    }

    fn ak_tex_bank_start(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, t: &mut AkTexGen) -> Unit {
        if len(&*pending) != 0 { return; }
        let b: &mut AkTexBrowser = &mut t.browser;
        let save: Bool = b.save && b.state == 2;
        if save && len(&b.path) == 0 { b.save = false; return; }
        if !save && (b.state != 0 || !t.open || t.tab != 2) { return; }
        let mut work: AkTexGen = zero<AkTexGen>();
        work.browser.key = b.key;
        work.browser.path = ak_text_copy(slice(&b.path,0,len(&b.path)));
        resize(&mut work.browser.stars,len(&b.stars));
        if save {
            work.browser.save = true; b.save = false;
            for i in 0..len(&b.stars) { work.browser.stars[i] = b.stars[i]; }
            for i in 0..len(&b.recent) { push(&mut work.browser.recent,b.recent[i]); }
        } else { b.state = 1; }
        let mut data_: Buffer<AkTexGen> = buffer<AkTexGen>(0);
        push(&mut data_,move work);
        unsafe {
            let status: AkVkStatus = ak_worker_launch(pending,buffer<AkBootWork>(0),move data_,
                fn_ptr(ak_tex_bank_windows),fn_ptr(ak_tex_bank_linux));
            if status.result != 0 {
                if save { b.write_error = true; } else { b.state = 3; }
                os_console(utf8_bytes(status.operation),true);
            }
        }
    }

    fn ak_tex_take_job(t: &mut AkTexGen) -> AkTexGen { return move *t; }

    fn ak_tex_bank_poll(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, t: &mut AkTexGen) -> Bool {
        if len(&*pending) == 0 { return false; }
        let mut work: AkTexGen = zero<AkTexGen>();
        unsafe {
            let thread: &mut AkBootThread = resource_get_mut(&mut (*pending)[0]);
            if !ak_boot_poll(thread) { return false; }
            work = ak_tex_take_job(&mut thread.preview[0]);
            ak_editor_event("Library worker joined, bytes",cast<I32>(len(&work.browser.bank)));
        }
        resize(pending,0);
        if work.browser.save {
            if t.browser.key == work.browser.key { t.browser.write_error = work.browser.write_error; }
            return true;
        }
        if t.browser.state != 1 { return true; }
        if len(&t.entries) == 0 && len(&work.entries) != 0 {
            t.catalog = move work.catalog; t.entries = move work.entries; t.browser.key = work.browser.key;
            resize(&mut t.browser.stars,len(&t.entries));
        }
        if len(&t.entries) == 0 || t.browser.key != work.browser.key || len(&work.browser.stars) != len(&t.entries) {
            t.browser.state = 3; return true;
        }
        t.browser.state = 2; t.browser.bank = move work.browser.bank;
        if len(&t.browser.bank) == 0 { resize(&mut t.browser.tiles,len(&t.entries)); }
        for i in 0..len(&t.entries) { t.browser.stars[i] = t.browser.stars[i] ^ work.browser.stars[i]; }
        for i in 0..len(&work.browser.recent) {
            if len(&t.browser.recent) == 32 { break; }
            let mut found: Bool = false;
            for j in 0..len(&t.browser.recent) { if t.browser.recent[j] == work.browser.recent[i] { found = true; break; } }
            if !found { push(&mut t.browser.recent,work.browser.recent[i]); }
        }
        if t.tab == 2 && (t.browser.filter != 0 || len(&t.matches) == 0) {
            let keep: USize = ak_tex_choice(&*t);
            ak_tex_refilter(t,keep);
        }
        return true;
    }
}
