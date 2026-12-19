module ak.editor.texgen
import ak.editor.texgen_shader
import ak.editor.graph
import ak.install_os
import ak.image_deflate
import ak.editor.text_input

native {
    // A reference is 1 + 8 * node + output port. Zero is disconnected.
    record AkTexNode repr(C) {
        kind: USize; pins: Array<USize,13>; p: Array<F32,516>; count: USize; source: USize;
    }
    record AkTexGraph repr(C) {
        seed: I32; tint: Array<F32,3>; tinted: Bool; fallback: USize; outputs: Array<USize,9>; defaults: Array<F32,3>; nodes: Buffer<AkTexNode>;
    }
    record AkTexEntry repr(C) {
        start: USize; name: USize; offset: USize; count: USize; nodes: USize; category: USize;
    }
    record AkTexMaterialPreview repr(C) {
        id: USize; albedo: AkTexture; normal: AkTexture; mra: AkTexture; emission: AkTexture;
    }
    record AkTexBrowser repr(C) {
        bank: Buffer<U8>; state: USize; key: U64; path: Buffer<U8>; stars: Buffer<U8>; recent: Buffer<USize>;
        filter: USize; sort: USize; group: USize; menu: Bool; list: Bool; saved: Buffer<U8>;
        focus: USize; first: USize; replace: Bool; last: USize;
        shape: USize; zoom: I32; yaw: F32; pitch: F32; capture: USize; x: I32; y: I32;
        initialized: Bool; pan_x: F32; pan_y: F32; light_yaw: F32; light_pitch: F32;
        key_light: F32; ambient: F32; tint: USize; applied: USize; apply_error: Bool;
        material: AkTexMaterialPreview;
        raster: Buffer<U32>; raster_id: USize; raster_shape: USize; raster_pbr: Bool; raster_size: USize;
        save: Bool; write_error: Bool; error: Bool; hover: USize;
        tiles: Buffer<Buffer<U32>>; request: USize; offline: Bool;
    }
    record AkTexGpu repr(C) {
        loader: AkVkLoader; device: Resource<AkVkDevice,ak_vk_device_destroy>;
        program: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
    }
    record AkTexGen repr(C) {
        open: Bool; dirty: Bool; graph: AkTexGraph; catalog: Buffer<U8>; entries: Buffer<AkTexEntry>;
        browser: AkTexBrowser;
        wire: USize; tab: USize; offset: USize; query: Buffer<U8>; matches: Buffer<USize>;
        board: Bool; pan_x: I32; pan_y: I32; grip: USize; mouse_x: I32; mouse_y: I32; old_x: I32; old_y: I32; zoom: I32;
        index: USize; selected: USize; channel: USize; size: USize; port: USize; pin: USize;
        scroll: USize; gpu: Buffer<AkTexGpu>;
        preview_current: Bool;
        thumbs: Buffer<U32>; thumb_channel: USize; thumb_port: USize;
        editing: USize; typed: Buffer<U8>; replace: Bool; invalid: Bool; before_count: USize;
        image: Buffer<U32>; width: USize; images: Buffer<AkImage>; history: Buffer<Buffer<U8>>; cursor: USize;
        drag: USize; origin: I32; value: F32; tiled: Bool; preview_node: Bool; copied: AkTexNode; has_copy: Bool;
    }
    record AkTexPass repr(C) { node: USize; port: USize; kind: USize; inputs: Array<USize,6>; last: USize; slot: USize; texture: USize; }
    record AkTexPlan repr(C) {
        tiles: Bool; passes: Buffer<AkTexPass>; sources: Buffer<USize>; seen: Array<USize,2049>; slots: USize; final_: USize;
    }

    fn ak_tex_pins(k: USize) -> USize {
        if k == 82 { return 13; }
        if k == 51 { return 8; }
        return 3;
    }

    fn ak_tex_ports(k: USize) -> USize {
        if k == 76 || k == 82 { return 7; }
        if k == 50 || k == 77 || k == 86 { return 5; }
        if k == 84 { return 4; }
        if k == 87 { return 3; }
        if k == 80 { return 2; }
        return 1;
    }

    fn ak_tex_node(kind: USize) -> AkTexNode {
        let mut n: AkTexNode = zero<AkTexNode>();
        n.kind = kind;
        for i in 0..4 { n.p[i] = 1.0; n.p[8+i] = 0.5; }
        n.p[7] = 1.0; n.p[11] = 1.0; n.p[14] = 8.0; n.p[15] = 8.0;
        n.p[16] = 0.35; n.p[17] = 0.08; n.p[19] = 1.0; n.p[20] = 1.0;
        n.p[22] = 1.0; n.p[23] = 1.0; n.p[24] = 0.5; n.p[25] = 0.15;
        n.p[26] = 4.0; n.p[27] = 1.0; n.p[34] = 4.0; n.p[41] = 1.0;
        n.p[43] = 1.0; n.p[44] = 2.0; n.p[46] = 2.0;
        if kind == 78 || kind == 79 {
            n.p[64] = 2.0; n.p[65] = 2.0; n.p[66] = 16.0; n.count = 128;
            for i in 0..16 {
                let v: F32 = cast<F32>(i)/15.0;
                let mut color: F32 = v; if i == 1 { color = 1.0; }
                for j in 0..3 { n.p[68+i*4+j] = color; }
                n.p[71+i*4] = 1.0;
                n.p[132+i*4] = v; n.p[133+i*4] = v;
            }
            n.p[136] = 1.0;
        }
        if kind == 87 {
            n.count = 12; n.p[64] = 3.0; n.p[26] = 0.04;
            n.p[68] = 0.1; n.p[69] = 0.15; n.p[72] = 0.5; n.p[73] = 0.85; n.p[76] = 0.9; n.p[77] = 0.15;
        }
        if kind == 88 {
            n.count = 7; n.p[64] = 1.0; n.p[65] = 7.0;
            n.p[68] = 14.0; n.p[71] = 31.0;
            for i in 1..7 { if i != 3 { n.p[68+i] = 17.0; } }
        }
        return n;
    }

    fn ak_tex_valid(g: &AkTexGraph) -> Bool {
        let n: USize = len(&g.nodes);
        if n == 0 || n > 256 { return false; }
        for i in 0..9 {
            let r: USize = g.outputs[i];
            if r > n*8 || (r != 0 && (r-1)%8 >= ak_tex_ports(g.nodes[(r-1)/8].kind)) { return false; }
        }
        let mut done: Array<Bool,256> = zero<Array<Bool,256>>();
        let mut remaining: USize = n;
        while remaining != 0 {
            let before: USize = remaining;
            for i in 0..n {
                if done[i] { continue; }
                let node: &AkTexNode = &g.nodes[i];
                if node.kind > 91 || node.count > 448 || (node.kind != 11 && node.source != 0) { return false; }
                let mut ready: Bool = true;
                for j in 0..ak_tex_pins(node.kind) {
                    let r: USize = node.pins[j];
                    if r == 0 { continue; }
                    if r > n*8 || (r-1)%8 >= ak_tex_ports(g.nodes[(r-1)/8].kind) { return false; }
                    if !done[(r-1)/8] { ready = false; }
                }
                if ready { done[i] = true; remaining = remaining-1; }
            }
            if remaining == before { return false; }
        }
        return true;
    }

    fn ak_tex_decode(g: &mut AkTexGraph, bytes: Slice<U8>) -> Bool {
        let mut c: AkSceneCursor = AkSceneCursor(0,true);
        let tag: AkSceneSpan = ak_scene_word(bytes,&mut c);
        let version: U32 = ak_scene_u32(bytes,&mut c);
        if !ak_scene_equals(bytes,tag,utf8_bytes("AKTEX")) || (version != 1 && version != 2) { return false; }
        let seed: I64 = ak_scene_i64(bytes,&mut c);
        let n: USize = cast<USize>(ak_scene_u32(bytes,&mut c));
        if !c.valid || seed < -2147483648 || seed > 2147483647 || n == 0 || n > 256 { return false; }
        let mut graph: AkTexGraph = zero<AkTexGraph>();
        graph.seed = cast<I32>(seed);
        for i in 0..9 { graph.outputs[i] = cast<USize>(ak_scene_u32(bytes,&mut c)); }
        for i in 0..3 {
            let v: F32 = ak_scene_f32(bytes,&mut c);
            if !(v >= 0.0 && v <= 1.0) { return false; }
            graph.defaults[i] = v;
        }
        if version == 2 {
            graph.fallback = cast<USize>(ak_scene_u32(bytes,&mut c));
            for j in 0..3 {
                graph.tint[j] = ak_scene_f32(bytes,&mut c);
                if !(graph.tint[j] >= 0.0 && graph.tint[j] <= 65536.0) { return false; }
                if graph.tint[j] != 1.0 { graph.tinted = true; }
            }
        }
        resize(&mut graph.nodes,n);
        for i in 0..n {
            let a: &mut AkTexNode = &mut graph.nodes[i];
            a.kind = cast<USize>(ak_scene_u32(bytes,&mut c));
            let pins: USize = cast<USize>(ak_scene_u32(bytes,&mut c));
            if !c.valid || a.kind > 91 || pins != ak_tex_pins(a.kind) { return false; }
            for j in 0..pins { a.pins[j] = cast<USize>(ak_scene_u32(bytes,&mut c)); }
            if version == 2 { a.source = cast<USize>(ak_scene_u32(bytes,&mut c)); }
            for j in 0..68 {
                a.p[j] = ak_scene_f32(bytes,&mut c);
                if !c.valid || abs(a.p[j]) > 16777216.0 { return false; }
            }
            if a.p[31] > 0.0 && (abs(a.p[29]) > 16000.0 || abs(a.p[30]) > 16000.0) { return false; }
            a.count = cast<USize>(ak_scene_u32(bytes,&mut c));
            if !c.valid || a.count > 448 { return false; }
            for j in 0..a.count {
                a.p[68+j] = ak_scene_f32(bytes,&mut c);
                if !c.valid || abs(a.p[68+j]) > 65536.0 { return false; }
            }
        }
        ak_scene_skip_space(bytes,&mut c);
        if !c.valid || c.next != len(bytes) || !ak_tex_valid(&graph) { return false; }
        *g = move graph;
        return true;
    }

    fn ak_tex_encode(g: &AkTexGraph) -> Buffer<U8> {
        if !ak_tex_valid(g) { return buffer<U8>(0); }
        let mut bound: Bool = g.tinted || g.fallback != 0;
        for i in 0..len(&g.nodes) { if g.nodes[i].source != 0 { bound = true; } }
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("AKTEX 1"));
        if bound { out[6] = 50; }
        ak_scene_emit_signed(&mut out,cast<I64>(g.seed));
        ak_scene_emit_signed(&mut out,cast<I64>(len(&g.nodes)));
        for i in 0..9 { ak_scene_emit_signed(&mut out,cast<I64>(g.outputs[i])); }
        for i in 0..3 { if !ak_scene_emit_real(&mut out,cast<F64>(g.defaults[i])) { return buffer<U8>(0); } }
        if bound {
            ak_scene_emit_signed(&mut out,cast<I64>(g.fallback));
            for j in 0..3 {
                let mut v: F32 = 1.0;
                if g.tinted { v = g.tint[j]; }
                if !ak_scene_emit_real(&mut out,cast<F64>(v)) { return buffer<U8>(0); }
            }
        }
        for i in 0..len(&g.nodes) {
            let a: &AkTexNode = &g.nodes[i];
            push(&mut out,U8(10)); ak_text_signed(&mut out,cast<I64>(a.kind));
            let pins: USize = ak_tex_pins(a.kind);
            ak_scene_emit_signed(&mut out,cast<I64>(pins));
            for j in 0..pins { ak_scene_emit_signed(&mut out,cast<I64>(a.pins[j])); }
            if bound { ak_scene_emit_signed(&mut out,cast<I64>(a.source)); }
            for j in 0..68 { if !ak_scene_emit_real(&mut out,cast<F64>(a.p[j])) { return buffer<U8>(0); } }
            ak_scene_emit_signed(&mut out,cast<I64>(a.count));
            for j in 0..a.count { if !ak_scene_emit_real(&mut out,cast<F64>(a.p[68+j])) { return buffer<U8>(0); } }
        }
        push(&mut out,U8(10));
        return move out;
    }

    trust "ak.texgen.resources";
    extern "C" fn FindResourceW(module_: USize, name: USize, kind: USize) -> USize from "ak.texgen.resources" guarantees(NoUnwind);
    extern "C" fn SizeofResource(module_: USize, info: USize) -> U32 from "ak.texgen.resources" guarantees(NoUnwind);
    extern "C" fn LoadResource(module_: USize, info: USize) -> USize from "ak.texgen.resources" guarantees(NoUnwind);
    extern "C" fn LockResource(item: USize) -> Ptr<U8> from "ak.texgen.resources" guarantees(NoUnwind);

    // Standard Win32 RCDATA. The executable owns the mapping until process exit.
    fn ak_tex_embedded(id: USize, limit: USize) -> Buffer<U8> {
        if !os_path_separator(U8(92)) { return buffer<U8>(0); }
        unsafe {
            let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
            if !os_library_is_open(&kernel) { return buffer<U8>(0); }
            let find: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("FindResourceW"));
            let size: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("SizeofResource"));
            let load: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("LoadResource"));
            let lock: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("LockResource"));
            if find == zero<RawFnPtr>() || size == zero<RawFnPtr>() || load == zero<RawFnPtr>() ||
                lock == zero<RawFnPtr>() { return buffer<U8>(0); }
            let info: USize = call_trusted(FindResourceW,find,0,id,10);
            if info == 0 { return buffer<U8>(0); }
            let n: USize = cast<USize>(call_trusted(SizeofResource,size,0,info));
            if n == 0 || n > limit { return buffer<U8>(0); }
            let item: USize = call_trusted(LoadResource,load,0,info);
            if item == 0 { return buffer<U8>(0); }
            let address_: Ptr<U8> = call_trusted(LockResource,lock,item);
            if address_ == null<U8>() { return buffer<U8>(0); }
            let src: ForeignBuffer<U8> = foreign(address_,n);
            let mut out: Buffer<U8> = buffer<U8>(n);
            for i in 0..n { out[i] = src[i]; }
            return move out;
        }
    }

    fn ak_tex_asset(name: Utf8, limit: USize) -> Buffer<U8> {
        let path: Buffer<U8> = ak_install_image();
        let mut end: USize = len(&path);
        while end != 0 && !os_path_separator(path[end-1]) { end = end-1; }
        let mut file: Buffer<U8> = ak_text_copy(slice(&path,0,end));
        ak_text_append(&mut file,utf8_bytes(name));
        let mut pack: OsRead = os_file_read(slice(&file,0,len(&file)),limit);
        if pack.status != 0 {
            let mut local: Buffer<U8> = ak_text_copy(utf8_bytes("assets/"));
            ak_text_append(&mut local,utf8_bytes(name));
            pack = os_file_read(slice(&local,0,len(&local)),limit);
        }
        if pack.status != 0 { return buffer<U8>(0); }
        return move pack.bytes;
    }

    fn ak_tex_group(name: Slice<U8>, emission: Bool, organic: Bool, panel: Bool) -> USize {
        if emission { return 1; }
        let words: Array<Utf8,49> = array<Array<Utf8,49>>(
            "glow","neon","light","emiss","lamp","cyan","strip",
            "organic","vein","flesh","moss","grass","bark","wood",
            "xen","alien","bio","crater","hive","chitin","fung",
            "panel","industrial","vent","grate","cable","pipe","tech",
            "metal","rust","iron","steel","copper","brass","oxide",
            "rock","wall","stone","concrete","brick","granite","formwork",
            "mask","utility","normal","debug","height","test","roughness");
        let categories: Array<USize,7> = array<Array<USize,7>>(1,3,2,6,4,5,7);
        let mut folded: Array<U8,255> = zero<Array<U8,255>>();
        for i in 0..len(name) {
            folded[i] = name[i];
            if name[i] >= 65 && name[i] <= 90 { folded[i] = name[i]+32; }
        }
        for i in 0..49 {
            if i == 14 && organic { return 2; }
            if i == 21 && panel { return 6; }
            let word: Slice<U8> = utf8_bytes(words[i]);
            if len(word) > len(name) { continue; }
            for j in 0..len(name)-len(word)+1 {
                if folded[j] != word[0] { continue; }
                let mut k: USize = 1;
                while k < len(word) && folded[j+k] == word[k] { k = k+1; }
                if k == len(word) { return categories[i/7]; }
            }
        }
        return 8;
    }

    fn ak_tex_index(t: &mut AkTexGen, bytes: &Buffer<U8>) -> Bool {
        if len(bytes) < 14 || !ak_text_equal(slice(bytes,0,4),utf8_bytes("AKTL")) { return false; }
        let mut size: USize = 0;
        for i in 0..4 { size = size*256+cast<USize>((*bytes)[7-i]); }
        if size == 0 || size > 33554432 { return false; }
        let mut blob: AkDeflateResult = ak_deflate_zlib(slice(bytes,8,len(bytes)-8),size);
        if !blob.valid { return false; }
        let mut index: Buffer<AkTexEntry> = buffer<AkTexEntry>(0);
        let mut pos: USize = 0;
        while pos < size {
            let name: USize = pos;
            while pos < size && blob.bytes[pos] != 10 { pos = pos+1; }
            if pos == size || pos == name || pos-name > 255 { return false; }
            let begin: USize = pos+1;
            let mut cursor: AkSceneCursor = AkSceneCursor(begin,true);
            let input: Slice<U8> = slice(&blob.bytes,0,size);
            let header: AkSceneSpan = ak_scene_word(input,&mut cursor);
            let version: U32 = ak_scene_u32(input,&mut cursor);
            if !ak_scene_equals(input,header,utf8_bytes("AKTEX")) || (version != 1 && version != 2) { return false; }
            let seed: I64 = ak_scene_i64(input,&mut cursor);
            let n: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
            if !cursor.valid || n == 0 || n > 256 { return false; }
            for j in 0..5 { ak_scene_u32(input,&mut cursor); }
            let mut emission: Bool = ak_scene_u32(input,&mut cursor) != 0;
            let mut organic: Bool = false; let mut panel: Bool = false;
            if !cursor.valid { return false; }
            pos = cursor.next;
            for j in 0..n+1 {
                if j != 0 {
                    cursor.next = pos;
                    let kind: U32 = ak_scene_u32(input,&mut cursor);
                    if !cursor.valid { return false; }
                    if kind == 5 || kind == 60 { emission = true; }
                    if kind == 61 { organic = true; }
                    if kind == 53 || kind == 55 { panel = true; }
                }
                while pos < size && blob.bytes[pos] != 10 { pos = pos+1; }
                if pos == size { return false; }
                pos = pos+1;
            }
            push(&mut index,AkTexEntry(name,begin-name-1,begin,pos-begin,n,ak_tex_group(slice(&blob.bytes,name,begin-name-1),emission,organic,panel)));
        }
        if len(&index) == 0 { return false; }
        t.browser.key = ak_asset_hash(slice(&blob.bytes,0,size),U64(14695981039346656037));
        resize(&mut t.browser.stars,len(&index));
        t.entries = move index; t.catalog = move blob.bytes;
        return true;
    }

    fn ak_tex_catalog(t: &mut AkTexGen) -> Bool {
        if len(&t.entries) != 0 { return true; }
        let bytes: Buffer<U8> = ak_tex_asset("TexGen.aktlib",16777216);
        if ak_tex_index(t,&bytes) { return true; }
        let built_in: Buffer<U8> = ak_tex_embedded(461,16777216);
        return ak_tex_index(t,&built_in);
    }

    fn ak_tex_take(item: &mut Buffer<U8>) -> Buffer<U8> { return move *item; }

    fn ak_tex_changed(t: &mut AkTexGen) -> Unit {
        t.preview_current = false; t.index = 0;
        t.dirty = true; t.width = 0; t.thumb_channel = 0; t.editing = 0;
        let mut bytes: Buffer<U8> = ak_tex_encode(&t.graph);
        if len(&bytes) == 0 { return; }
        if t.cursor < len(&t.history) { resize(&mut t.history,t.cursor); }
        if t.cursor == 32 {
            for i in 1..32 { let saved: Buffer<U8> = ak_tex_take(&mut t.history[i]); t.history[i-1] = move saved; }
            resize(&mut t.history,31);
        }
        push(&mut t.history,move bytes);
        t.cursor = len(&t.history);
    }

    fn ak_tex_recipe(g: &mut AkTexGraph, bytes: Slice<U8>) -> Bool {
        if !ak_tex_decode(g,bytes) || g.fallback != 0 { return false; }
        for j in 0..len(&g.nodes) { if g.nodes[j].source != 0 { return false; } }
        return true;
    }

    // Exact 256x256 RGBA result of the shipped initial recipe, never a thumbnail.
    // Consume only during initial selection. Every edit still invalidates the preview.
    fn ak_tex_first_image(t: &mut AkTexGen, bank: &Buffer<U8>) -> Bool {
        if len(bank) != 24+65536*4 || read_le<U32>(bank,0) != U32(0x31464b41) ||
            read_le<U32>(bank,4) != 256 || read_le<U64>(bank,8) != t.browser.key || t.index != 1 ||
            t.board || t.preview_node || t.channel != 0 || t.tab == 2 ||
            read_le<U64>(bank,16) != ak_asset_hash(slice(bank,24,65536*4),U64(14695981039346656037)) { return false; }
        resize(&mut t.image,65536);
        for i in 0..65536 { t.image[i] = read_le<U32>(bank,24+4*i); }
        t.width = 256;
        return true;
    }

    fn ak_tex_select(t: &mut AkTexGen, id: USize) -> Bool {
        if !ak_tex_catalog(t) || id >= len(&t.entries) { return false; }
        let item: AkTexEntry = t.entries[id];
        let mut next: AkTexGraph = zero<AkTexGraph>();
        if !ak_tex_recipe(&mut next,slice(&t.catalog,item.offset,item.count)) { return false; }
        t.graph = move next;
        t.wire = 0; t.offset = 0; t.drag = 0; t.grip = 0; t.pan_x = 0; t.pan_y = 0; t.zoom = 0;
        t.selected = 0; t.channel = 0; t.port = 0; t.pin = 0; t.scroll = 0;
        t.preview_node = false;
        ak_tex_changed(t); t.index = id+1;
        return true;
    }

    // The file contains only RGBA8 pixels. No file names from the graph are opened.
    fn ak_tex_put(bytes: &mut Buffer<U8>, value: U32) -> Unit {
        for j in 0..4 { push(bytes,cast<U8>((value >> (cast<U32>(j)*8))&255)); }
    }

    fn ak_tex_image_id(ids: &mut Buffer<USize>, id: USize) -> USize {
        if id == 0 { return 0; }
        for j in 0..len(&*ids) { if (*ids)[j] == id { return j+1; } }
        push(ids,id);
        return len(&*ids);
    }

    fn ak_tex_image_refs(g: &AkTexGraph, ids: &mut Buffer<USize>) -> Unit {
        ak_tex_image_id(ids,g.fallback);
        for i in 0..len(&g.nodes) { ak_tex_image_id(ids,g.nodes[i].source); }
    }

    // Undo snapshots share immutable pixels. Release only entries no longer reachable.
    fn ak_tex_collect(t: &mut AkTexGen) -> Unit {
        if len(&t.images) == 0 { return; }
        let mut used: Buffer<USize> = buffer<USize>(0);
        ak_tex_image_refs(&t.graph,&mut used);
        if t.has_copy { ak_tex_image_id(&mut used,t.copied.source); }
        for j in 0..len(&t.history) {
            let mut g: AkTexGraph = zero<AkTexGraph>();
            if !ak_tex_decode(&mut g,slice(&t.history[j],0,len(&t.history[j]))) { return; }
            ak_tex_image_refs(&g,&mut used);
        }
        for i in 0..len(&t.images) {
            let mut kept: Bool = false;
            for k in 0..len(&used) { if used[k] == i+1 { kept = true; break; } }
            if !kept { t.images[i] = zero<AkImage>(); }
        }
    }

    fn ak_tex_reserve_images(t: &mut AkTexGen, pixels: USize) -> Unit {
        // Keep 256 MiB or less of image data across live, copied and undo states.
        ak_tex_collect(t);
        while t.cursor > 1 {
            let mut size: USize = pixels;
            for i in 0..len(&t.images) { size = size+len(&t.images[i].pixels); }
            if size <= 67108864 { break; }
            for i in 1..t.cursor {
                let item: Buffer<U8> = ak_tex_take(&mut t.history[i]);
                t.history[i-1] = move item;
            }
            t.cursor = t.cursor-1; resize(&mut t.history,t.cursor);
            ak_tex_collect(t);
        }
    }

    fn ak_tex_store(t: &mut AkTexGen, image: &mut AkImage) -> USize {
        for i in 0..len(&t.images) {
            if !t.images[i].valid { t.images[i] = move *image; return i+1; }
        }
        push(&mut t.images,move *image);
        return len(&t.images);
    }

    fn ak_tex_pixels(t: &AkTexGen, skip: USize) -> USize {
        let mut ids: Buffer<USize> = buffer<USize>(0);
        let mut count: USize = 0;
        for j in 0..len(&t.graph.nodes) {
            if j != skip { ak_tex_image_id(&mut ids,t.graph.nodes[j].source); }
        }
        if skip == 257 { ak_tex_image_id(&mut ids,t.graph.fallback); }
        for j in 0..len(&ids) { count = count+len(&t.images[ids[j]-1].pixels); }
        return count;
    }

    fn ak_tex_pack(t: &AkTexGen) -> Buffer<U8> {
        let mut g: AkTexGraph = zero<AkTexGraph>();
        g.tinted = t.graph.tinted; g.tint = t.graph.tint;
        g.seed = t.graph.seed; g.outputs = t.graph.outputs; g.defaults = t.graph.defaults;
        let mut ids: Buffer<USize> = buffer<USize>(0);
        let mut missing: Bool = false;
        g.fallback = ak_tex_image_id(&mut ids,t.graph.fallback);
        for j in 0..len(&t.graph.nodes) {
            let mut node: AkTexNode = t.graph.nodes[j];
            node.source = ak_tex_image_id(&mut ids,node.source);
            if node.kind == 11 && node.source == 0 { missing = true; }
            push(&mut g.nodes,node);
        }
        let multi: Bool = len(&ids) > 1 || (len(&ids) == 1 && (missing || g.tinted));
        if !multi {
            g.fallback = 0;
            for j in 0..len(&g.nodes) { g.nodes[j].source = 0; }
        }
        let mut data_: Buffer<U8> = ak_tex_encode(&g);
        if len(&data_) == 0 || len(&data_) > 4194304 || len(&ids) > 256 { return buffer<U8>(0); }
        let mut total: USize = 0;
        for i in 0..len(&ids) {
            if ids[i] > len(&t.images) { return buffer<U8>(0); }
            let src: &AkImage = &t.images[ids[i]-1];
            total = total+len(&src.pixels);
            if !src.valid || total > 16777216 { return buffer<U8>(0); }
            for j in 0..len(&src.pixels) { ak_tex_put(&mut data_,src.pixels[j]); }
            ak_tex_put(&mut data_,cast<U32>(src.width)); ak_tex_put(&mut data_,cast<U32>(src.height));
            ak_text_append(&mut data_,utf8_bytes("AKTI"));
        }
        if multi {
            ak_tex_put(&mut data_,cast<U32>(len(&ids)));
            ak_text_append(&mut data_,utf8_bytes("AKTM"));
        }
        return move data_;
    }

    fn ak_tex_unpack(t: &mut AkTexGen, bytes: Slice<U8>) -> Bool {
        let mut size: USize = len(bytes);
        let multi: Bool = size > 8 && ak_text_equal(slice(&bytes,size-4,4),utf8_bytes("AKTM"));
        let mut n: USize = 0;
        if multi {
            n = cast<USize>(ak_image_le32(bytes,size-8));
            if n == 0 || n > 256 { return false; }
            size = size-8;
        } else if size > 12 && ak_text_equal(slice(&bytes,size-4,4),utf8_bytes("AKTI")) { n = 1; }
        let mut bank: Buffer<AkImage> = buffer<AkImage>(0);
        resize(&mut bank,n);
        let mut total: USize = 0;
        for j in 0..n {
            if size <= 12 || !ak_text_equal(slice(&bytes,size-4,4),utf8_bytes("AKTI")) { return false; }
            let src: &mut AkImage = &mut bank[n-1-j];
            src.width = cast<USize>(ak_image_le32(bytes,size-12));
            src.height = cast<USize>(ak_image_le32(bytes,size-8));
            if !ak_image_size(src.width,src.height) { return false; }
            let count: USize = src.width*src.height;
            total = total+count;
            if total > 16777216 || 12+4*count >= size { return false; }
            size = size-12-4*count;
            resize(&mut src.pixels,count);
            for i in 0..count { src.pixels[i] = ak_image_le32(bytes,size+4*i); }
            src.valid = true;
        }
        let mut g: AkTexGraph = zero<AkTexGraph>();
        if size > 4194304 || !ak_tex_decode(&mut g,slice(&bytes,0,size)) { return false; }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        ak_scene_word(bytes,&mut cursor);
        if (ak_scene_u32(bytes,&mut cursor) == 2) != (multi || (n == 0 && g.tinted)) { return false; }
        if !multi && n == 1 {
            g.fallback = 1;
            for j in 0..len(&g.nodes) {
                if g.nodes[j].kind == 11 { g.nodes[j].source = 1; g.fallback = 0; }
            }
        }
        let mut ids: Buffer<USize> = buffer<USize>(0);
        ak_tex_image_refs(&g,&mut ids);
        if len(&ids) != n { return false; }
        for j in 0..n { if ids[j] > n { return false; } }
        t.graph = move g; t.images = move bank; t.has_copy = false;
        resize(&mut t.history,0); t.cursor = 0;
        t.wire = 0; t.offset = 0; t.drag = 0; t.grip = 0; t.pan_x = 0; t.pan_y = 0; t.zoom = 0;
        t.index = 0; t.selected = 0; t.scroll = 0; t.channel = 0; t.preview_node = false; t.port = 0; t.pin = 0;
        ak_tex_changed(t); t.dirty = false;
        return true;
    }

    fn ak_tex_file(t: &mut AkTexGen, path: Slice<U8>, save: Bool) -> Bool {
        if !ak_asset_has_extension(path,utf8_bytes(".aktex")) { return false; }
        if !save {
            let file: OsRead = os_file_read(path,71306248);
            return file.status == 0 && ak_tex_unpack(t,slice(&file.bytes,0,len(&file.bytes)));
        }
        let data_: Buffer<U8> = ak_tex_pack(&*t);
        if len(&data_) == 0 || os_file_write_atomic(path,slice(&data_,0,len(&data_))) != 0 { return false; }
        t.dirty = false;
        return true;
    }
}
