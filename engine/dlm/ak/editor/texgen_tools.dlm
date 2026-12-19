module ak.editor.texgen_tools
import ak.editor.texgen_bake
import ak.editor.platform
import ak.input

native {
    fn ak_tex_apply(t: &mut AkTexGen, doc: &mut AkDocument) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 || !ak_tex_valid(&t.graph) || t.graph.outputs[0] == 0 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        if ak_edit_mesh(&*doc,slot) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let unit: AkVec3 = AkVec3(1.0,1.0,1.0);
        {
            let e: &mut AkEntity = &mut next.scene.world.entities[slot];
            e.surface = AkSurfaceEdit(true,unit,1.0,1.0,zero<AkVec3>(),1.0,1.0,1.0);
            resize(&mut e.maps,5);
            for i in 0..5 { resize(&mut e.maps[i].path,0); }
            let channels: Array<USize,4> = array<Array<USize,4>>(0,2,7,5);
            let old: USize = t.channel;
            let size: USize = t.size;
            t.preview_node = false;
            for i in 0..4 {
                let channel: USize = channels[i];
                if channel == 2 && t.graph.outputs[2] == 0 && t.graph.outputs[1] == 0 { continue; }
                if channel == 5 && t.graph.outputs[5] == 0 { continue; }
                t.channel = channel;
                if !ak_tex_render(t,size) { t.channel = old; return false; }
                let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("TexGen_"));
                let mut hash: U64 = U64(1469598103934665603)+cast<U64>(channel);
                for j in 0..len(&t.image) { hash = wrapping_mul(hash ^ cast<U64>(t.image[j]),U64(1099511628211)); }
                ak_asset_hex(&mut name,hash,16);
                ak_text_append(&mut name,utf8_bytes(".tga"));
                let path: Buffer<U8> = ak_asset_join(slice(&doc.root,0,len(&doc.root)),slice(&name,0,len(&name)));
                if !ak_tex_write(&*t,slice(&path,0,len(&path)),channel == 7) { t.channel = old; return false; }
                if i == 2 { e.maps[3].path = ak_text_copy(slice(&name,0,len(&name))); }
                if i == 3 { e.surface.emission = unit; e.maps[4].path = move name; }
                else { e.maps[i].path = move name; }
            }
            t.channel = old; t.width = 0;
        }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_tex_restore(t: &mut AkTexGen, redo: Bool) -> Bool {
        let mut next: USize = t.cursor;
        if redo {
            if next >= len(&t.history) { return false; }
            next = next+1;
        } else {
            if next < 2 { return false; }
            next = next-1;
        }
        if !ak_tex_decode(&mut t.graph,slice(&t.history[next-1],0,len(&t.history[next-1]))) { return false; }
        t.preview_current = false;
        t.cursor = next; t.thumb_channel = 0; t.editing = 0; t.width = 0; t.dirty = true; t.index = 0;
        t.grip = 0; t.drag = 0; t.pin = 0; t.port = 0; t.scroll = 0; t.selected = 0; t.wire = 0; t.offset = 0;
        return true;
    }

    fn ak_tex_unlink(link: USize, index: USize) -> USize {
        if link == 0 || (link-1)/8 == index { return 0; }
        if (link-1)/8 > index { return link-8; }
        return link;
    }

    fn ak_tex_delete(t: &mut AkTexGen) -> Unit {
        let id: USize = t.selected;
        let n: USize = len(&t.graph.nodes);
        if n <= 1 || id >= n { return; }
        for i in id..n-1 { t.graph.nodes[i] = t.graph.nodes[i+1]; }
        resize(&mut t.graph.nodes,n-1);
        for i in 0..n-1 {
            for j in 0..13 { t.graph.nodes[i].pins[j] = ak_tex_unlink(t.graph.nodes[i].pins[j],id); }
        }
        for j in 0..9 { t.graph.outputs[j] = ak_tex_unlink(t.graph.outputs[j],id); }
        if id == n-1 { t.selected = id-1; }
        t.port = 0; t.pin = 0; t.wire = 0; t.offset = 0;
        ak_tex_changed(t);
    }

    fn ak_tex_add(t: &mut AkTexGen, node: AkTexNode) -> Bool {
        let i: USize = len(&t.graph.nodes);
        if i >= 256 { return false; }
        push(&mut t.graph.nodes,node); t.selected = i;
        if node.kind == 11 && t.graph.fallback != 0 {
            if node.source == 0 { t.graph.nodes[i].source = t.graph.fallback; }
            t.graph.fallback = 0;
        }
        t.scroll = i-i%7; t.pin = 0; t.port = 0; t.offset = 0; t.wire = 0;
        t.preview_node = true; ak_tex_changed(t); return true;
    }

    fn ak_tex_connect(t: &mut AkTexGen, link: USize) -> Bool {
        if t.selected >= len(&t.graph.nodes) || t.pin >= ak_tex_pins(t.graph.nodes[t.selected].kind) { return false; }
        let old: USize = t.graph.nodes[t.selected].pins[t.pin];
        t.graph.nodes[t.selected].pins[t.pin] = link;
        if !ak_tex_valid(&t.graph) { t.graph.nodes[t.selected].pins[t.pin] = old; return false; }
        t.wire = 0; ak_tex_changed(t); return true;
    }

    fn ak_tex_assign(t: &mut AkTexGen) -> Unit {
        if t.selected >= len(&t.graph.nodes) { return; }
        if t.graph.nodes[t.selected].kind == 51 {
            for i in 0..8 {
                let mut out: USize = i;
                if i == 7 { out = 8; }
                t.graph.outputs[out] = t.graph.nodes[t.selected].pins[i];
            }
        } else { t.graph.outputs[t.channel] = t.selected*8+1+t.port; }
        t.preview_node = false;
        ak_tex_changed(t);
    }

    fn ak_tex_source(t: &mut AkTexGen, path: Slice<U8>) -> Bool {
        let file: OsRead = os_file_read(path,67108864);
        if file.status != 0 { return false; }
        let bytes: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
        let mut image: AkImage = zero<AkImage>();
        if ak_composite_path(path) { image = ak_image_composite(bytes); }
        else if ak_asset_has_extension(path,utf8_bytes(".png")) { image = ak_image_png(bytes); }
        else if ak_asset_has_extension(path,utf8_bytes(".bmp")) { image = ak_image_bmp(bytes); }
        else if ak_asset_has_extension(path,utf8_bytes(".tga")) { image = ak_image_tga(bytes); }
        if !image.valid { return false; }
        let single: Bool = t.selected < len(&t.graph.nodes) && t.graph.nodes[t.selected].kind == 11;
        if single && ak_tex_pixels(&*t,t.selected)+len(&image.pixels) > 16777216 { return false; }
        ak_tex_reserve_images(t,len(&image.pixels));
        let id: USize = ak_tex_store(t,&mut image);
        t.graph.fallback = id;
        for i in 0..len(&t.graph.nodes) {
            if t.graph.nodes[i].kind == 11 && (!single || t.selected == i) {
                t.graph.nodes[i].source = id; t.graph.fallback = 0;
            }
        }
        ak_tex_changed(t); return true;
    }

    fn ak_tex_merge(t: &mut AkTexGen, path: Slice<U8>) -> Bool {
        let mut part: AkTexGen = zero<AkTexGen>();
        if !ak_tex_file(&mut part,path,false) { return false; }
        let n: USize = len(&t.graph.nodes);
        let out: USize = part.graph.outputs[t.channel];
        if out == 0 || n+len(&part.graph.nodes)+1 > 256 { return false; }
        if ak_tex_pixels(&*t,257)+ak_tex_pixels(&part,257) > 16777216 { return false; }
        ak_tex_reserve_images(t,ak_tex_pixels(&part,257));
        let mut remap: Array<USize,257> = zero<Array<USize,257>>();
        for i in 0..len(&part.images) { remap[i+1] = ak_tex_store(t,&mut part.images[i]); }
        for i in 0..len(&part.graph.nodes) {
            let mut node: AkTexNode = part.graph.nodes[i];
            if node.kind == 11 { node.source = remap[node.source]; t.graph.fallback = 0; }
            for j in 0..13 { if node.pins[j] > 0 { node.pins[j] = node.pins[j]+8*n; } }
            if node.kind == 74 && n != 0 { node.pins[0] = t.selected*8+t.port+1; }
            push(&mut t.graph.nodes,node);
        }
        let mut result: AkTexNode = ak_tex_node(52); result.pins[0] = n*8+out;
        return ak_tex_add(t,result);
    }

    fn ak_tex_dialog(t: &mut AkTexGen, hwnd: USize, action: USize) -> Bool {
        let mut kind: USize = 2;
        if action == 2 { kind = 3; }
        if action == 3 { kind = 4; }
        let file: AkFileChoice = ak_file_pick(hwnd,utf8_bytes(""),action == 1 || action == 2,kind);
        if len(&file.path) == 0 { return file.error == 0; }
        let path: Slice<U8> = slice(&file.path,0,len(&file.path));
        if action == 4 { return ak_tex_merge(t,path); }
        if action == 3 {
            if t.selected < len(&t.graph.nodes) && t.graph.nodes[t.selected].kind == 11 { return ak_tex_source(t,path); }
            let mut count: USize = 0;
            for i in 0..len(&t.graph.nodes) {
                if t.graph.nodes[i].kind == 11 { count = count+1; }
            }
            if count > 1 { return false; }
            if count == 1 { return ak_tex_source(t,path); }
            if len(&t.graph.nodes) >= 256 { return false; }
            let prev: USize = t.selected;
            t.selected = len(&t.graph.nodes);
            push(&mut t.graph.nodes,ak_tex_node(11));
            if !ak_tex_source(t,path) { resize(&mut t.graph.nodes,t.selected); t.selected = prev; return false; }
            t.scroll = t.selected-t.selected%7; t.pin = 0; t.port = 0; t.offset = 0; t.wire = 0;
            t.preview_node = true; t.tab = 0; return true;
        }
        if action == 2 { return ak_tex_export(t,path); }
        return ak_tex_file(t,path,action == 1);
    }

    trust "ak.editor.log.v1";
    extern "C" fn ak_editor_event_v1(event: Ptr<U8>, n: USize, code: I32) -> Unit from "ak.editor.log.v1" guarantees(NoUnwind);
    fn ak_editor_event(label: Utf8, code: I32) -> Unit {
        let text: Slice<U8> = utf8_bytes(label);
        unsafe { ak_editor_event_v1(data(text),len(text),code); }
    }

    fn ak_tex_begin(t: &mut AkTexGen) -> Bool {
        if !t.open {
            if t.width == 1 { t.width = 0; }
            if len(&t.thumbs) == 0 { t.thumb_channel = 0; }
        }
        t.open = true;
        if t.size == 0 { t.size = 512; }
        if len(&t.graph.nodes) != 0 { return true; }
        ak_editor_event("TEXGEN first catalog selection",0);
        if ak_tex_select(t,0) {
            t.dirty = false;
            let first: Buffer<U8> = ak_tex_embedded(463,24+65536*4);
            if ak_tex_first_image(t,&first) { ak_editor_event("TEXGEN first RGBA preview ready",256); }
            else { ak_editor_event("TEXGEN cache unavailable, generating preview",0); }
            return true;
        }
        ak_editor_event("TEXGEN catalog unavailable",-1);
        let mut n: AkTexNode = ak_tex_node(21);
        t.graph.outputs[0] = 1; t.graph.defaults[1] = 0.62; t.graph.defaults[2] = 1.0;
        ak_tex_add(t,n);
        return false;
    }

    fn ak_tex_key(t: &mut AkTexGen, key: U64, ctrl: Bool, shift: Bool, hwnd: USize) -> Bool {
        if key == 0x1ff1b { t.open = false; t.drag = 0; return true; }
        if key == 0x1ffff { ak_tex_delete(t); return true; }
        if !ctrl { return false; }
        if key == ak_input_ascii("s") { return ak_tex_dialog(t,hwnd,1); }
        if key == ak_input_ascii("o") { return ak_tex_dialog(t,hwnd,0); }
        if key == ak_input_ascii("z") || key == ak_input_ascii("y") { return ak_tex_restore(t,shift || key == ak_input_ascii("y")); }
        if key == ak_input_ascii("c") || key == ak_input_ascii("x") || key == ak_input_ascii("d") {
            if t.selected >= len(&t.graph.nodes) { return false; }
            t.copied = t.graph.nodes[t.selected]; t.has_copy = true;
            if key == ak_input_ascii("x") { ak_tex_delete(t); }
            if key == ak_input_ascii("d") { let mut n: AkTexNode = t.copied; n.p[31] = 0.0; return ak_tex_add(t,n); }
            return true;
        }
        if key == ak_input_ascii("v") && t.has_copy {
            let mut n: AkTexNode = t.copied; n.p[31] = 0.0; n.pins = zero<Array<USize,13>>();
            return ak_tex_add(t,n);
        }
        return false;
    }

    fn ak_tex_line(t: &mut AkTexGen, doc: &mut AkDocument, action: Slice<U8>, arg: Slice<U8>) -> Bool {
        if t.size == 0 { t.size = 512; }
        t.open = true;
        if ak_text_equal(action,utf8_bytes("begin")) { return ak_tex_begin(t); }
        if ak_text_equal(action,utf8_bytes("board")) { t.board = true; return true; }
        if ak_text_equal(action,utf8_bytes("open")) { return ak_tex_file(t,arg,false); }
        if ak_text_equal(action,utf8_bytes("save")) { return ak_tex_file(t,arg,true); }
        if ak_text_equal(action,utf8_bytes("source")) { return ak_tex_source(t,arg); }
        if ak_text_equal(action,utf8_bytes("merge")) { return ak_tex_merge(t,arg); }
        if ak_text_equal(action,utf8_bytes("export")) { return ak_tex_export(t,arg); }
        if ak_text_equal(action,utf8_bytes("apply")) { return ak_tex_apply(t,doc); }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let id: USize = cast<USize>(ak_scene_u32(arg,&mut cursor));
        if !cursor.valid || cursor.next != len(arg) { return false; }
        if ak_text_equal(action,utf8_bytes("select")) && id < len(&t.graph.nodes) {
            t.selected = id; t.scroll = id-id%7; t.pin = 0; t.port = 0; t.offset = 0; t.width = 0; return true;
        }
        if ak_text_equal(action,utf8_bytes("recipe")) { return ak_tex_select(t,id); }
        if ak_text_equal(action,utf8_bytes("channel")) && id < 9 { t.channel = id; t.preview_node = false; t.width = 0; return true; }
        if ak_text_equal(action,utf8_bytes("size")) && id >= 32 && id <= 2048 && (id & (id-1)) == 0 { t.size = id; return true; }
        return false;
    }
}
