module ak.editor.texgen_preview
import ak.editor.startup
import ak.editor.texgen_library
import ak.editor.texgen_tools

native {
    // At most one in flight. Its allocation and Vulkan session belong to the
    // worker until join. Editor input never touches or waits on that allocation.

    fn ak_tex_preview_needed(t: &mut AkTexGen) -> Bool {
        if t.drag != 0 { return false; }
        if t.tab == 2 {
            return t.browser.request != 0 && !t.browser.offline;
        }
        if !t.board { return t.width == 0; }
        if t.zoom < -50 || t.grip != 0 { return false; }
        if t.thumb_channel == t.channel+1 && t.thumb_port == ak_tex_thumb_port(&*t) { return false; }
        t.thumb_channel = 0;
        return true;
    }

    // The graph and its GPU belong to the existing worker. Keep the output in
    // native bottom-up order, so the same UV can sample all four maps.
    fn ak_tex_preview_map(t: &mut AkTexGen, channel: USize) -> AkTexture {
        let mut map: AkTexture = zero<AkTexture>();
        t.channel = channel;
        if ak_tex_render(t,256) {
            map.raw = channel == 2 || channel == 7;
            map.pixels = ak_tex_take_pixels(&mut t.image);
            push(&mut map.levels,AkTextureLevel(0,t.width,t.width));
        }
        return move map;
    }

    fn ak_tex_preview_material(t: &mut AkTexGen) -> Unit {
        let mut maps: AkTexMaterialPreview = zero<AkTexMaterialPreview>();
        maps.id = t.browser.request;
        maps.albedo = ak_tex_preview_map(t,0);
        if len(&maps.albedo.levels) == 0 { return; }
        if t.graph.outputs[2] != 0 || t.graph.outputs[1] != 0 {
            maps.normal = ak_tex_preview_map(t,2);
            if len(&maps.normal.levels) == 0 { return; }
        }
        maps.mra = ak_tex_preview_map(t,7);
        if len(&maps.mra.levels) == 0 { return; }
        if t.graph.outputs[5] != 0 {
            maps.emission = ak_tex_preview_map(t,5);
            if len(&maps.emission.levels) == 0 { return; }
        }
        t.browser.material = move maps;
    }

    fn ak_tex_preview_build(t: &mut AkTexGen) -> Unit {
        if t.browser.request != 0 {
            if !ak_tex_recipe(&mut t.graph,slice(&t.catalog,0,len(&t.catalog))) { return; }
            if t.browser.material.id != 0 { ak_tex_preview_material(t); }
            else if !ak_tex_render(t,96) { t.browser.offline = len(&t.gpu) == 0; }
        } else if t.board { ak_tex_thumbnails(t); }
        else if !ak_tex_render(t,256) { t.width = 1; resize(&mut t.image,0); }
    }

    unsafe fn ak_tex_job_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkTexGen> = handle_ptr<AkTexGen>(user);
        let trace: Bool = (*work).browser.request == 0;
        if trace { ak_editor_event("TEXGEN worker begin",cast<I32>(len(&(*work).graph.nodes))); }
        ak_tex_preview_build(&mut *work);
        if trace { ak_editor_event("TEXGEN worker returned, width",cast<I32>((*work).width)); }
        return 0;
    }

    unsafe fn ak_tex_job_linux(user: OpaqueHandle) -> OpaqueHandle {
        ak_tex_job_windows(user);
        return ak_vk_null();
    }

    fn ak_tex_take_gpu(gpu: &mut Buffer<AkTexGpu>) -> Buffer<AkTexGpu> { return move *gpu; }
    fn ak_tex_take_pixels(pixels: &mut Buffer<U32>) -> Buffer<U32> { return move *pixels; }

    fn ak_tex_snapshot(t: &AkTexGen) -> AkTexGen {
        let mut work: AkTexGen = zero<AkTexGen>();
        work.board = t.board; work.channel = t.channel; work.preview_node = t.preview_node;
        work.selected = t.selected; work.port = t.port;
        work.graph.seed = t.graph.seed; work.graph.tint = t.graph.tint; work.graph.tinted = t.graph.tinted;
        work.graph.outputs = t.graph.outputs; work.graph.defaults = t.graph.defaults; work.graph.fallback = t.graph.fallback;
        resize(&mut work.graph.nodes,len(&t.graph.nodes));
        resize(&mut work.images,len(&t.images));
        // Keep only referenced inputs. Sample large axes exactly as ak_tex_parameters
        // does, so a 4K source costs at most 256*256 pixels and remains editable.
        let mut size: USize = 256;
        if t.board { size = 48; }
        for i in 0..len(&t.graph.nodes) {
            work.graph.nodes[i] = t.graph.nodes[i];
            let id: USize = t.graph.nodes[i].source;
            if id == 0 || id > len(&t.images) || work.images[id-1].valid { continue; }
            let src: &AkImage = &t.images[id-1];
            if !src.valid { continue; }
            let dst: &mut AkImage = &mut work.images[id-1];
            dst.width = src.width; dst.height = src.height;
            if dst.width > size { dst.width = size; }
            if dst.height > size { dst.height = size; }
            resize(&mut dst.pixels,dst.width*dst.height);
            for y in 0..dst.height {
                let row: USize = (y*src.height/dst.height)*src.width;
                for x in 0..dst.width { dst.pixels[y*dst.width+x] = src.pixels[row+x*src.width/dst.width]; }
            }
            dst.valid = true;
        }
        return move work;
    }

    fn ak_tex_schedule(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, t: &mut AkTexGen) -> Unit {
        if len(&*pending) != 0 { return; }
        let mut work: AkTexGen = zero<AkTexGen>();
        if t.tab == 2 {
            let id: USize = t.browser.request;
            if id == 0 || id > len(&t.entries) { return; }
            let e: AkTexEntry = t.entries[id-1];
            work.catalog = ak_text_copy(slice(&t.catalog,e.offset,e.count));
            work.browser.request = id; work.browser.key = t.browser.key;
            if id == ak_tex_choice(&*t) && ak_tex_has_tile(&*t,id-1) { work.browser.material.id = id; }
        } else { work = ak_tex_snapshot(&*t); }
        work.gpu = ak_tex_take_gpu(&mut t.gpu);
        let mut data_: Buffer<AkTexGen> = buffer<AkTexGen>(0);
        push(&mut data_,move work);
        unsafe {
            let started: AkVkStatus = ak_worker_launch(pending,buffer<AkBootWork>(0),move data_,
                fn_ptr(ak_tex_job_windows),fn_ptr(ak_tex_job_linux));
            if started.result == 0 { t.preview_current = true; return; }
            ak_editor_event(started.operation,started.result);
            os_console(utf8_bytes(started.operation),true);
        }
        if t.tab == 2 {
            t.browser.offline = true;
        } else if t.board {
            t.thumb_channel = t.channel+1; t.thumb_port = ak_tex_thumb_port(&*t); resize(&mut t.thumbs,0);
        } else { t.width = 1; resize(&mut t.image,0); }
    }

    fn ak_tex_poll(pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, t: &mut AkTexGen) -> Bool {
        if len(&*pending) == 0 { return false; }
        unsafe {
            let job: &mut AkBootThread = resource_get_mut(&mut (*pending)[0]);
            if !ak_boot_poll(job) { return false; }
            let work: &mut AkTexGen = &mut job.preview[0];
            // Edits, undo and project replacement invalidate the snapshot. Only
            // the next draw schedules a replacement, coalescing rapid input.
            if len(&t.gpu) == 0 { t.gpu = ak_tex_take_gpu(&mut work.gpu); }
            if work.browser.request != 0 {
                let id: USize = work.browser.request-1;
                if t.browser.key == work.browser.key {
                    if work.browser.material.id != 0 {
                        if t.open && t.tab == 2 && ak_tex_choice(&*t) == id+1 {
                            t.browser.material = move work.browser.material;
                        }
                    } else if id < len(&t.browser.tiles) {
                        if len(&work.image) == 9216 { t.browser.tiles[id] = ak_tex_take_pixels(&mut work.image); }
                        else if work.browser.offline { t.browser.offline = true; }
                        else { resize(&mut t.browser.tiles[id],1); }
                    }
                    t.browser.request = 0;
                }
            } else if t.open && t.preview_current && t.board == work.board && t.channel == work.channel {
                if t.board && ak_tex_thumb_port(&*t) == ak_tex_thumb_port(&*work) {
                    t.thumbs = ak_tex_take_pixels(&mut work.thumbs);
                    t.thumb_channel = t.channel+1; t.thumb_port = ak_tex_thumb_port(&*work);
                } else if !t.board && t.width == 0 && t.preview_node == work.preview_node &&
                    (!t.preview_node || (t.selected == work.selected && t.port == work.port)) {
                    if work.width == 256 && len(&work.image) == 65536 {
                        t.image = ak_tex_take_pixels(&mut work.image);
                        t.width = work.width;
                    } else {
                        t.width = 1; resize(&mut t.image,0);
                        ak_editor_event("TEXGEN preview rejected",cast<I32>(work.width));
                    }
                }
            }
        }
        t.preview_current = false;
        resize(pending,0);
        return true;
    }
}
