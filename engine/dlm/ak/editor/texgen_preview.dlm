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

    // Match Apply PBR. The graph and all map buffers here belong to the worker.
    fn ak_tex_build_material(t: &mut AkTexGen) -> Bool {
        let channels: Array<USize,4> = array<Array<USize,4>>(0,2,7,5);
        let mut pixels: Buffer<AkTexSample> = buffer<AkTexSample>(65536);
        for i in 0..4 {
            let channel: USize = channels[i];
            if channel == 2 && t.graph.outputs[2] == 0 && t.graph.outputs[1] == 0 { continue; }
            if channel == 5 && t.graph.outputs[5] == 0 { continue; }
            t.channel = channel;
            if !ak_tex_render(t,256) || len(&t.image) != 65536 { return false; }
            for j in 0..65536 {
                if i == 0 { pixels[j] = AkTexSample(t.image[j],0xffff8080,0,0); }
                else if i == 1 { pixels[j].normal = t.image[j]; }
                else if i == 2 { pixels[j].mra = t.image[j]; }
                else { pixels[j].emission = t.image[j]; }
            }
        }
        t.browser.material = move pixels;
        return true;
    }

    fn ak_tex_preview_build(t: &mut AkTexGen) -> Unit {
        if t.browser.request != 0 {
            if !ak_tex_decode(&mut t.graph,slice(&t.catalog,0,len(&t.catalog))) { return; }
            if t.browser.material_id != 0 {
                if !ak_tex_build_material(t) { t.browser.offline = len(&t.gpu) == 0; }
            } else if !ak_tex_render(t,96) { t.browser.offline = len(&t.gpu) == 0; }
        } else if t.board { ak_tex_thumbnails(t); }
        else if !ak_tex_render(t,256) { t.width = 1; resize(&mut t.image,0); }
    }

    unsafe fn ak_tex_job_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkTexGen> = handle_ptr<AkTexGen>(user);
        ak_tex_preview_build(&mut *work);
        return 0;
    }

    unsafe fn ak_tex_job_linux(user: OpaqueHandle) -> OpaqueHandle {
        ak_tex_job_windows(user);
        return ak_vk_null();
    }

    fn ak_tex_take_gpu(gpu: &mut Buffer<AkTexGpu>) -> Buffer<AkTexGpu> { return move *gpu; }
    fn ak_tex_take_pixels(pixels: &mut Buffer<U32>) -> Buffer<U32> { return move *pixels; }

    fn ak_tex_take_material(pixels: &mut Buffer<AkTexSample>) -> Buffer<AkTexSample> { return move *pixels; }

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
            if id == ak_tex_choice(&*t) && ak_tex_has_tile(&*t,id-1) { work.browser.material_id = id; }
        } else { work = ak_tex_snapshot(&*t); }
        work.gpu = ak_tex_take_gpu(&mut t.gpu);
        let mut data_: Buffer<AkTexGen> = buffer<AkTexGen>(0);
        push(&mut data_,move work);
        unsafe {
            let started: AkVkStatus = ak_worker_launch(pending,buffer<AkBootWork>(0),move data_,
                fn_ptr(ak_tex_job_windows),fn_ptr(ak_tex_job_linux));
            if started.result == 0 { t.preview_current = true; return; }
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
                if work.browser.material_id != 0 {
                    // A completed selection must not replace a newer choice or a different catalog.
                    if t.open && t.tab == 2 && t.browser.key == work.browser.key &&
                        ak_tex_choice(&*t) == work.browser.material_id {
                        t.browser.material = ak_tex_take_material(&mut work.browser.material);
                        t.browser.material_id = work.browser.material_id;
                        if work.browser.offline { t.browser.offline = true; }
                    }
                } else if t.browser.key == work.browser.key && id < len(&t.browser.tiles) {
                    if len(&work.image) == 9216 { t.browser.tiles[id] = ak_tex_take_pixels(&mut work.image); }
                    else if work.browser.offline { t.browser.offline = true; }
                    else { resize(&mut t.browser.tiles[id],1); }
                }
                t.browser.request = 0;
            } else if t.open && t.preview_current && t.board == work.board && t.channel == work.channel {
                if t.board && ak_tex_thumb_port(&*t) == ak_tex_thumb_port(&*work) {
                    t.thumbs = ak_tex_take_pixels(&mut work.thumbs);
                    t.thumb_channel = t.channel+1; t.thumb_port = ak_tex_thumb_port(&*work);
                } else if !t.board && t.width == 0 && t.preview_node == work.preview_node &&
                    (!t.preview_node || (t.selected == work.selected && t.port == work.port)) {
                    t.image = ak_tex_take_pixels(&mut work.image);
                    t.width = work.width;
                    if t.width == 0 { t.width = 1; }
                }
            }
        }
        t.preview_current = false;
        resize(pending,0);
        return true;
    }
}
