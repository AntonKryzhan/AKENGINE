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
        ak_editor_event("Library rendering channel",cast<I32>(channel));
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

    extern "C" fn ak_editor_preview_v1(op: I32, bytes: Ptr<U8>, n: USize, pixels: Ptr<U32>) -> I32 from "ak.editor.log.v1" guarantees(NoUnwind);

    fn ak_tex_preview_pack(out: &mut Buffer<U32>, part: USize, src: &AkTexture) -> USize {
        if len(&src.pixels) != 65536 { return 0; }
        for i in 0..65536 { (*out)[part*65536+i] = src.pixels[i]; }
        return USize(1)<<part;
    }

    fn ak_tex_graph_reply(context: &mut Buffer<AkTexGpu>, count: USize) -> Bool {
        let mut t: AkTexGen = zero<AkTexGen>();
        let mut packet: Buffer<U32> = buffer<U32>(count);
        let mut pixels: Buffer<U32> = buffer<U32>(0);
        unsafe {
            if ak_editor_graph_v1(-1,data(&mut packet),count,null<U32>(),0) == 1 && ak_tex_packet_read(&mut t,&packet) {
                ak_editor_event("Graph worker nodes",cast<I32>(len(&t.graph.nodes)));
                t.gpu = ak_tex_take_gpu(context);
                if t.board {
                    ak_tex_thumbnails(&mut t);
                    pixels = ak_tex_take_pixels(&mut t.thumbs);
                } else {
                    let size: USize = t.size;
                    if ak_tex_render(&mut t,size) { pixels = ak_tex_take_pixels(&mut t.image); }
                }
                *context = ak_tex_take_gpu(&mut t.gpu);
            }
            let n: USize = len(&pixels);
            ak_editor_event("Graph worker pixels",cast<I32>(n));
            if n == 0 { return ak_editor_graph_v1(-2,null<U32>(),0,null<U32>(),0) == 1; }
            return ak_editor_graph_v1(-2,data(&mut pixels),n,null<U32>(),0) == 1;
        }
    }

    fn ak_tex_preview_slave() -> I32 {
        let mut data_: Buffer<U8> = buffer<U8>(1048576);
        let mut pixels: Buffer<U32> = buffer<U32>(262144);
        let mut context: Buffer<AkTexGpu> = buffer<AkTexGpu>(0);
        ak_editor_event("Library isolated preview process",1);
        while true {
            let mut request: I32 = 0;
            unsafe { request = ak_editor_preview_v1(-1,data(&mut data_),1048576,null<U32>()); }
            if request <= 0 { break; }
            if request > 2097152 {
                if !ak_tex_graph_reply(&mut context,cast<USize>(request-2097152)) { return 1; }
                continue;
            }
            let full: Bool = request > 1048576;
            if full { request = request-1048576; }
            let mut t: AkTexGen = zero<AkTexGen>();
            t.browser.request = 1;
            if full { t.browser.material.id = 1; }
            t.catalog = ak_text_copy(slice(&data_,0,cast<USize>(request)));
            t.gpu = ak_tex_take_gpu(&mut context);
            ak_tex_preview_build(&mut t);
            context = ak_tex_take_gpu(&mut t.gpu);
            let mut mask: USize = 0;
            if full {
                mask = ak_tex_preview_pack(&mut pixels,0,&t.browser.material.albedo);
                mask = mask | ak_tex_preview_pack(&mut pixels,1,&t.browser.material.normal);
                mask = mask | ak_tex_preview_pack(&mut pixels,2,&t.browser.material.mra);
                mask = mask | ak_tex_preview_pack(&mut pixels,3,&t.browser.material.emission);
            } else if len(&t.image) == 9216 {
                for i in 0..9216 { pixels[i] = t.image[i]; }
                mask = 1;
            }
            unsafe { if ak_editor_preview_v1(-2,null<U8>(),mask,data(&mut pixels)) != 0 { return 1; } }
        }
        return 0;
    }

    fn ak_tex_preview_host() -> Bool {
        if !os_path_separator(U8(92)) { return false; }
        if os_arg_count() == 2 {
            let command: Buffer<U8> = os_arg(0);
            if ak_edit_equal(&command,utf8_bytes("--ak-preview-worker")) { return true; }
        }
        unsafe { ak_editor_preview_v1(0,null<U8>(),0,null<U32>()); }
        ak_editor_event("TEXGEN isolation Library and Graph",1);
        return false;
    }

    fn ak_tex_preview_unpack(dst: &mut AkTexture, src: &Buffer<U32>, part: USize, mask: USize) -> Unit {
        if (mask & (USize(1)<<part)) == 0 { return; }
        dst.raw = part == 1 || part == 2;
        resize(&mut dst.pixels,65536);
        for i in 0..65536 { dst.pixels[i] = (*src)[part*65536+i]; }
        push(&mut dst.levels,AkTextureLevel(0,256,256));
    }

    fn ak_tex_isolated(t: &mut AkTexGen) -> Bool {
        if !os_path_separator(U8(92)) || t.browser.request == 0 { return false; }
        let mut mode: I32 = 1;
        if t.browser.material.id != 0 { mode = 2; }
        let mut pixels: Buffer<U32> = buffer<U32>(262144);
        let mut code: I32 = 0;
        let n: USize = len(&t.catalog);
        unsafe { code = ak_editor_preview_v1(mode,data(&mut t.catalog),n,data(&mut pixels)); }
        if code == -2 { return false; }
        ak_editor_event("Library preview channel mask",code);
        if code <= 0 { t.browser.offline = mode == 1; return true; }
        if mode == 1 {
            resize(&mut pixels,9216);
            t.image = move pixels;
            t.width = 96;
        } else {
            let mask: USize = cast<USize>(code);
            if (mask & 5) != 5 { return true; }
            ak_tex_preview_unpack(&mut t.browser.material.albedo,&pixels,0,mask);
            ak_tex_preview_unpack(&mut t.browser.material.normal,&pixels,1,mask);
            ak_tex_preview_unpack(&mut t.browser.material.mra,&pixels,2,mask);
            ak_tex_preview_unpack(&mut t.browser.material.emission,&pixels,3,mask);
            t.width = 256;
        }
        return true;
    }

    unsafe fn ak_tex_job_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkTexGen> = handle_ptr<AkTexGen>(user);
        let trace: Bool = (*work).browser.request == 0;
        if trace { ak_editor_event("TEXGEN worker begin",cast<I32>(len(&(*work).graph.nodes))); }
        else { ak_editor_event("Library preview begin",cast<I32>((*work).browser.request)); }
        if !ak_tex_isolated(&mut *work) { ak_tex_preview_build(&mut *work); }
        if trace && (*work).board { ak_editor_event("Graph returned tiles",cast<I32>(len(&(*work).thumbs)/2304)); }
        else if trace { ak_editor_event("TEXGEN worker returned, width",cast<I32>((*work).width)); }
        else { ak_editor_event("Library preview end, width",cast<I32>((*work).width)); }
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
