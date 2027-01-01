module ak.editor.browser
import ak.editor.import_assets

native {
    record AkFolderRow repr(C) { index: USize; end: USize; count: USize; }
    record AkPackageMark repr(C) {
        state: U32; bytes: U64; hash: U64; side: Bool; side_hash: U64;
    }
    record AkCardState repr(C) {
        check: U32; pack: AkPackageMark; detail: Buffer<U8>; hash: U64;
    }
    record AkBrowser repr(C) {
        cards: Buffer<AkCardState>; generation: U64; filter: U32; info: Bool; reorder: Bool;
        check: U32; cursor: USize; archive: Buffer<U8>; base: Buffer<U8>;
        folders: Buffer<AkFolderRow>; browse: Bool; scene_pick: Bool;
        kind: U32; sort: U32; order: Buffer<USize>; selected: USize;
        folder: Buffer<U8>; preview: AkFrameBuffer; status: Buffer<U8>;
    }
    record AkDrop repr(C) {
        kind: U32; key: USize; guid: AkAssetGuid; id: AkEntityId; revision: U64;
        origin_x: I32; origin_y: I32; x: I32; y: I32; active: Bool;
    }

    fn ak_asset_primitive(index: USize) -> Utf8 {
        let names: Array<Utf8,7> = array<Array<Utf8,7>>("builtin:cube","builtin:sphere","builtin:plane","builtin:triangle",
            "builtin:cylinder","builtin:capsule","builtin:grid");
        return names[index];
    }

    // TEXGEN recipes belong in Images but are graphs, not bitmap sources.
    // Keep this editor-only. The asset compiler uses .aktex for cooked images.
    fn ak_browser_recipe(path: Slice<U8>) -> Bool {
        return ak_asset_has_extension(path,utf8_bytes(".aktex"));
    }

    fn ak_browser_kind(path: Slice<U8>) -> U32 {
        if ak_tree_path(path) { return 11; }
        if ak_browser_recipe(path) { return 3; }
        if ak_asset_has_extension(path,utf8_bytes(".dlm")) { return 7; }
        let kind: U32 = ak_asset_kind_path(path);
        if kind != 0 { return kind; }
        let cloud: Array<Utf8,7> = array<Array<Utf8,7>>(".xyz",".pts",".ply",".las",".laz",".e57",".uds");
        for i in 0..7 { if ak_asset_has_extension(path,utf8_bytes(cloud[i])) { return 13; } }
        return 0;
    }

    fn ak_browser_label(kind: U32) -> Utf8 {
        if kind == 0 { return "All"; }
        if kind == 11 { return "Prefab"; }
        if kind == 12 { return "Other"; }
        if kind == 13 { return "Cloud"; }
        return ak_asset_kind_name(kind);
    }

    fn ak_browser_sort_name(sort: U32) -> Utf8 {
        let options: Array<Utf8,5> = array<Array<Utf8,5>>("Name","Type","Size","Recent","Status");
        return options[cast<USize>(sort)];
    }

    fn ak_card_matches(asset: &AkAsset, query: Slice<U8>) -> Bool {
        if ak_text_contains(slice(&asset.source,0,len(&asset.source)),query) { return true; }
        if len(query) != 32 { return false; }
        let mut guid: Buffer<U8> = buffer<U8>(0);
        ak_asset_write_guid(&mut guid,asset.guid);
        return ak_text_contains(slice(&guid,0,len(&guid)),query);
    }

    fn ak_card_filter_title(filter: U32) -> Utf8 {
        let labels: Array<Utf8,7> = array<Array<Utf8,7>>("All states","Issues","Changed","Ready","Unchecked","Packed","Not packed");
        return labels[cast<USize>(filter)];
    }

    fn ak_card_check_title(code: U32) -> Utf8 {
        let labels: Array<Utf8,7> = array<Array<Utf8,7>>("Unchecked","Ready","Error","Duplicate","Size limit","Indexed","Sampled");
        return labels[cast<USize>(code)];
    }

    fn ak_card_pack_title(code: U32) -> Utf8 {
        let labels: Array<Utf8,6> = array<Array<Utf8,6>>("Not checked","Packed","Changed","Not packed","Not verified","Bad package");
        return labels[cast<USize>(code)];
    }

    fn ak_card_problem(code: U32, packed: U32) -> Bool {
        return code == 2 || code == 3 || packed == 2 || packed == 5;
    }

    fn ak_card_visible(browser: &AkBrowser, idx: USize) -> Bool {
        if browser.filter == 0 { return true; }
        if idx >= len(&browser.cards) { return browser.filter == 4; }
        let card: &AkCardState = &browser.cards[idx];
        if browser.filter == 1 { return ak_card_problem(card.check,card.pack.state); }
        if browser.filter == 2 { return card.pack.state == 2; }
        if browser.filter == 3 { return card.check == 1; }
        if browser.filter == 4 { return card.check == 0; }
        if browser.filter == 5 { return card.pack.state == 1; }
        return card.pack.state == 3;
    }

    fn ak_card_rank(browser: &AkBrowser, idx: USize) -> U32 {
        if idx >= len(&browser.cards) { return 4; }
        let card: &AkCardState = &browser.cards[idx];
        if card.check == 2 || card.check == 3 { return 0; }
        if card.pack.state == 2 || card.pack.state == 5 { return 1; }
        if card.check == 4 { return 2; }
        if card.check == 0 { return 3; }
        return 4+card.check;
    }

    fn ak_browser_compare(browser: &AkBrowser, records: &Buffer<AkAsset>, a: USize, b: USize) -> Bool {
        if browser.sort == 4 {
            let first: U32 = ak_card_rank(browser,a);
            let second: U32 = ak_card_rank(browser,b);
            if first != second { return first < second; }
        }
        return ak_browser_before(records,a,b,browser.sort);
    }

    fn ak_browser_before(records: &Buffer<AkAsset>, a: USize, b: USize, sort: U32) -> Bool {
        let left: &AkAsset = &records[a];
        let right: &AkAsset = &records[b];
        if sort == 1 && left.kind != right.kind { return left.kind < right.kind; }
        if sort == 2 && left.bytes != right.bytes { return left.bytes > right.bytes; }
        if sort == 3 && left.stamp != right.stamp { return left.stamp > right.stamp; }
        return ak_asset_before(records,a,b,false);
    }

    fn ak_browser_order(browser: &mut AkBrowser, files: &AkAssetManifest) -> Unit {
        let n: USize = len(&files.records);
        browser.reorder = false;
        resize(&mut browser.order,n);
        for i in 0..n { browser.order[i] = files.source_order[i]; }
        if browser.sort == 0 { return; }
        let mut scratch: Buffer<USize> = buffer<USize>(n);
        let mut width: USize = 1;
        while width < n {
            let mut lo: USize = 0;
            while lo < n {
                let mut mid: USize = lo+width;
                let mut end: USize = mid+width;
                if mid > n { mid = n; }
                if end > n { end = n; }
                let mut a: USize = lo; let mut b: USize = mid;
                for i in lo..end {
                    if b == end || (a < mid && ak_browser_compare(&*browser,&files.records,browser.order[a],browser.order[b])) {
                        scratch[i] = browser.order[a]; a = a+1;
                    } else { scratch[i] = browser.order[b]; b = b+1; }
                }
                lo = end;
            }
            let old: Buffer<USize> = move browser.order; browser.order = move scratch; scratch = move old;
            width = width*2;
        }
    }

    fn ak_browser_path(files: &AkAssetManifest, key: USize) -> Buffer<U8> {
        if key < 7 { return ak_text_copy(utf8_bytes(ak_asset_primitive(key))); }
        if key-7 >= len(&files.records) { return buffer<U8>(0); }
        return ak_edit_copy(&files.records[key-7].source);
    }

    fn ak_browser_find(files: &AkAssetManifest, path: Slice<U8>) -> USize {
        for i in 0..7 { if ak_text_equal(path,utf8_bytes(ak_asset_primitive(i))) { return i; } }
        for i in 0..len(&files.records) { if ak_edit_equal(&files.records[i].source,path) { return i+7; } }
        return len(&files.records)+7;
    }

    fn ak_browser_in_folder(browser: &AkBrowser, asset: &AkAsset) -> Bool {
        let n: USize = len(&browser.folder);
        if n != 0 && (len(&asset.source) <= n || asset.source[n] != 47 ||
            !ak_edit_equal(&browser.folder,slice(&asset.source,0,n))) { return false; }
        return browser.kind == 0 || browser.kind == asset.kind || (browser.kind == 12 && asset.kind == 0);
    }

    fn ak_browser_folders(browser: &mut AkBrowser, files: &AkAssetManifest) -> Unit {
        resize(&mut browser.folders,0);
        let n: USize = len(&browser.folder);
        let mut start: USize = n;
        if n != 0 { start = n+1; }
        for i in 0..len(&files.source_order) {
            let at: USize = files.source_order[i];
            let name: &Buffer<U8> = &files.records[at].source;
            if len(name) <= start || (n != 0 && ((*name)[n] != 47 || !ak_edit_equal(&browser.folder,slice(name,0,n)))) { continue; }
            let mut end: USize = start;
            while end < len(name) && (*name)[end] != 47 { end = end+1; }
            if end == len(name) || end == start { continue; }
            let count: USize = len(&browser.folders);
            if count > 0 {
                let prev: AkFolderRow = browser.folders[count-1];
                if prev.end == end && ak_text_equal(slice(name,0,end),slice(&files.records[prev.index].source,0,end)) {
                    browser.folders[count-1].count = prev.count+1;
                    continue;
                }
            }
            if ak_project_safe(slice(name,0,end)) { push(&mut browser.folders,AkFolderRow(at,end,1)); }
        }
        browser.browse = true;
    }

    fn ak_browser_enter(browser: &mut AkBrowser, files: &AkAssetManifest, key: USize) -> Bool {
        if key == 0 { resize(&mut browser.folder,0); }
        else if key == 1 {
            let at: USize = ak_settings_parent(slice(&browser.folder,0,len(&browser.folder)));
            resize(&mut browser.folder,saturating_sub(at,USize(1)));
        } else {
            if key-2 >= len(&browser.folders) { return false; }
            let item: AkFolderRow = browser.folders[key-2];
            if item.index >= len(&files.records) || item.end >= len(&files.records[item.index].source) { return false; }
            browser.folder = ak_text_copy(slice(&files.records[item.index].source,0,item.end));
        }
        browser.browse = false;
        browser.selected = 0;
        return true;
    }

    fn ak_browser_texture(path: Slice<U8>) -> Bool {
        return ak_asset_has_extension(path,utf8_bytes(".png")) || ak_asset_has_extension(path,utf8_bytes(".bmp")) ||
            ak_asset_has_extension(path,utf8_bytes(".tga")) || ak_composite_path(path);
    }

    fn ak_browser_bitmap(frame: &mut AkFrameBuffer, root: &Buffer<U8>, path: Slice<U8>) -> Bool {
        let file: Buffer<U8> = ak_asset_join(slice(root,0,len(root)),path);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),67108864);
        if bytes.status != 0 { return false; }
        let data_: Slice<U8> = slice(&bytes.bytes,0,len(&bytes.bytes));
        let mut image: AkImage = zero<AkImage>();
        if ak_composite_path(path) { image = ak_image_composite(data_); }
        else if ak_asset_has_extension(path,utf8_bytes(".png")) { image = ak_image_png(data_); }
        else if ak_asset_has_extension(path,utf8_bytes(".bmp")) { image = ak_image_bmp(data_); }
        else { image = ak_image_tga(data_); }
        if !image.valid || !ak_frame_resize(frame,64,64) { return false; }
        let mut w: USize = 64; let mut h: USize = 64;
        if image.width > image.height { h = 1+63*image.height/image.width; }
        else { w = 1+63*image.width/image.height; }
        for y in 0..h {
            for x in 0..w {
                let rgba: U32 = image.pixels[((2*y+1)*image.height/(2*h))*image.width+((2*x+1)*image.width/(2*w))];
                let alpha: U32 = rgba >> 24;
                let bg: U32 = U32(46)+cast<U32>(((x/8)+(y/8))%2)*U32(26);
                let shade: U32 = bg*(255-alpha);
                let r: U32 = ((rgba & U32(255))*alpha+shade)/255;
                let g: U32 = (((rgba >> 8) & U32(255))*alpha+shade)/255;
                let b: U32 = (((rgba >> 16) & U32(255))*alpha+shade)/255;
                frame.pixels[(y+(64-h)/2)*64+x+(64-w)/2] = U32(0xff000000) | (r << 16) | (g << 8) | b;
            }
        }
        return true;
    }

    fn ak_browser_model(frame: &mut AkFrameBuffer, root: &Buffer<U8>, path: Slice<U8>, prefab: Bool, error: &mut Buffer<U8>) -> Bool {
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_edit_copy(root);
        if !ak_edit_new(&mut doc,false) { return false; }
        for i in 0..len(&doc.live.scene.world.entities) {
            let e: &mut AkEntity = &mut doc.live.scene.world.entities[i];
            if (e.components & 8) != 0 { e.light.intensity = 0.88; e.light.color = AkVec3(0.87,0.93,1.0); }
        }
        if prefab {
            if !ak_prefab_spawn(&mut doc,path,zero<AkWorldPosition>(),false) { return false; }
        } else if ak_asset_has_extension(path,utf8_bytes(".mtl")) {
            if !ak_edit_create(&mut doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:sphere")) ||
                !ak_edit_property(&mut doc,27,path) { *error = move doc.error; return false; }
        } else if !ak_edit_create(&mut doc,2,zero<AkWorldPosition>(),path) { *error = move doc.error; return false; }
        let mut view: AkView = ak_view_default();
        view.aspect = 1.0;
        if !ak_view_frame(&mut view,&doc,true) || !ak_frame_resize(frame,64,64) { return false; }
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_scene_pass(frame,&doc.live.scene.world,ak_view_camera(view),&doc.library,&mut pass_);
        return true;
    }

    fn ak_browser_select(browser: &mut AkBrowser, files: &AkAssetManifest, root: &Buffer<U8>, key: USize) -> Bool {
        if key >= len(&files.records)+7 { return false; }
        browser.scene_pick = false;
        if browser.selected == key+1 && browser.preview.width != 0 { return true; }
        browser.selected = key+1;
        browser.preview = zero<AkFrameBuffer>();
        if key >= 7 {
            let mut state: U32 = 0;
            if key-7 < len(&browser.cards) { state = browser.cards[key-7].check; }
            browser.status = ak_text_copy(utf8_bytes(ak_card_check_title(state)));
            return true;
        }
        let text: Buffer<U8> = ak_browser_path(files,key);
        let path: Slice<U8> = slice(&text,0,len(&text));
        let mut error: Buffer<U8> = buffer<U8>(0);
        if ak_browser_model(&mut browser.preview,root,path,false,&mut error) { browser.status = ak_text_copy(utf8_bytes("Ready")); }
        else { browser.status = ak_text_copy(utf8_bytes("Preview failed")); }
        return true;
    }

    fn ak_browser_import(doc: &mut AkDocument, browser: &AkBrowser, source: Slice<U8>) -> Bool {
        if !ak_edit_string(source) { return false; }
        let at: USize = ak_settings_parent(source);
        let name: Slice<U8> = slice(&source,at,len(source)-at);
        let logical: Buffer<U8> = ak_asset_join(slice(&browser.folder,0,len(&browser.folder)),name);
        let path: Slice<U8> = slice(&logical,0,len(&logical));
        if !ak_project_safe(path) || ak_browser_kind(path) == 0 { return ak_edit_fail(doc,"Unsupported file",name,0); }
        let mut batch: AkIncoming = zero<AkIncoming>();
        batch.source = ak_text_copy(slice(&source,0,at));
        batch.destination = ak_asset_join(slice(&doc.root,0,len(&doc.root)),slice(&browser.folder,0,len(&browser.folder)));
        return ak_import_stage(doc,&mut batch,name);
    }

    fn ak_browser_use(doc: &mut AkDocument, path: Slice<U8>, point: AkWorldPosition, field_: USize) -> Bool {
        if len(path) == 0 { return false; }
        let builtin: Bool = len(path) >= 8 && ak_text_equal(slice(&path,0,8),utf8_bytes("builtin:"));
        let mesh: Bool = builtin || ak_asset_has_extension(path,utf8_bytes(".obj")) || ak_gl_path(path);
        let image: Bool = ak_browser_texture(path);
        let material: Bool = ak_asset_has_extension(path,utf8_bytes(".mtl"));
        if field_ == 0 {
            if ak_tree_path(path) { return ak_prefab_spawn(doc,path,point,false); }
            if mesh { return ak_edit_create(doc,2,point,path); }
            if image { return ak_edit_create(doc,5,point,path); }
            if material { return ak_edit_property(doc,27,path); }
        }
        if (mesh && field_ == 26) || (material && field_ == 27) ||
            (image && (field_ == 49 || (field_ >= 149 && field_ <= 153))) { return ak_edit_property(doc,field_,path); }
        return ak_edit_fail(doc,"Incompatible asset or drop target",path,0);
    }
}
