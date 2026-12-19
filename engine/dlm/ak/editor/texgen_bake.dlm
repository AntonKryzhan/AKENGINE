module ak.editor.texgen_bake
import ak.editor.texgen

native {
    fn ak_tex_push(plan: &mut AkTexPlan, pass_: AkTexPass) -> USize {
        let i: USize = len(&plan.passes)+1;
        for j in 0..6 {
            let from_: USize = pass_.inputs[j];
            if from_ != 0 { plan.passes[from_-1].last = i; }
        }
        push(&mut plan.passes,pass_);
        return i;
    }

    fn ak_tex_visit(plan: &mut AkTexPlan, g: &AkTexGraph, link: USize) -> USize {
        if link == 0 { return 0; }
        if plan.seen[link] != 0 { return plan.seen[link]; }
        let mut step: AkTexPass = zero<AkTexPass>();
        step.node = (link-1)/8;
        step.port = (link-1)%8;
        let n: &AkTexNode = &g.nodes[step.node];
        step.kind = n.kind;
        if n.kind == 82 {
            let mut k: USize = step.port;
            if k == 0 { k = 1; step.port = 1; }
            step.inputs[0] = ak_tex_visit(plan,g,n.pins[k]);
            step.inputs[1] = ak_tex_visit(plan,g,n.pins[6+k]);
            step.inputs[3] = ak_tex_visit(plan,g,n.pins[2]);
            step.inputs[4] = ak_tex_visit(plan,g,n.pins[8]);
            step.inputs[5] = ak_tex_visit(plan,g,n.pins[0]);
        } else {
            for j in 0..3 { step.inputs[j] = ak_tex_visit(plan,g,n.pins[j]); }
        }
        if n.kind == 43 {
            step.inputs[0] = ak_tex_push(plan,step);
            step.kind = 92;
        }
        let id: USize = ak_tex_push(plan,step);
        plan.seen[link] = id;
        return id;
    }

    fn ak_tex_plan(g: &AkTexGraph, channel: USize, node: USize) -> AkTexPlan {
        let mut plan: AkTexPlan = zero<AkTexPlan>();
        if !ak_tex_valid(g) || channel > 8 || node > len(&g.nodes)*8 { return move plan; }
        if node != 0 && (node-1)%8 >= ak_tex_ports(g.nodes[(node-1)/8].kind) { return move plan; }
        let mut final_: AkTexPass = zero<AkTexPass>();
        final_.kind = 93;
        if node != 0 {
            plan.final_ = ak_tex_visit(&mut plan,g,node);
        } else if channel == 7 && g.outputs[7] == 0 {
            final_.kind = 94;
            let order: Array<USize,4> = array<Array<USize,4>>(4,3,8,1);
            for j in 0..4 { final_.inputs[j] = ak_tex_visit(&mut plan,g,g.outputs[order[j]]); }
            plan.final_ = ak_tex_push(&mut plan,final_);
        } else {
            let mut link: USize = g.outputs[channel];
            if channel == 2 && link == 0 { final_.kind = 7; link = g.outputs[1]; }
            if link == 0 { return move plan; }
            final_.inputs[0] = ak_tex_visit(&mut plan,g,link);
            plan.final_ = ak_tex_push(&mut plan,final_);
        }
        ak_tex_slots(&mut plan,g);
        return move plan;
    }

    fn ak_tex_slots(plan: &mut AkTexPlan, g: &AkTexGraph) -> Unit {
        // No dispatch can overwrite a texture still needed by another port or branch.
        for i in 0..len(&plan.passes) {
            if plan.passes[i].kind == 11 {
                let id: USize = g.nodes[plan.passes[i].node].source;
                plan.passes[i].texture = ak_tex_image_id(&mut plan.sources,id);
            }
        }
        let reserved: USize = 1+len(&plan.sources);
        let mut until: Buffer<USize> = buffer<USize>(0);
        for i in 0..len(&plan.passes) {
            let mut k: USize = 0;
            while k < len(&until) && until[k] > i { k = k+1; }
            if k == len(&until) { push(&mut until,USize(0)); }
            until[k] = plan.passes[i].last; plan.passes[i].slot = k+reserved;
        }
        plan.slots = len(&until)+reserved;
    }

    fn ak_tex_limit(x: F32, low: F32, high: F32) -> F32 {
        if x < low { return low; }
        if x > high { return high; }
        return x;
    }

    unsafe fn ak_tex_parameters(words: &mut ForeignBuffer<U32>, g: &AkTexGraph, images: &Buffer<AkImage>, channel: USize, preview: Bool, plan: &AkTexPlan, size: USize, first: USize) -> Unit {
        let pixels: USize = size*size;
        for j in 0..pixels { (*words)[first+j] = 0; }
        for k in 0..len(&plan.sources) {
            let src: &AkImage = &(*images)[plan.sources[k]-1];
            for y in 0..size {
                for x in 0..size {
                    (*words)[first+(k+1)*pixels+y*size+x] = src.pixels[(y*src.height/size)*src.width+x*src.width/size];
                }
            }
        }
        for i in 0..len(&plan.passes) {
            let at: USize = i*552;
            let step: AkTexPass = plan.passes[i];
            let n: &AkTexNode = &g.nodes[step.node];
            for j in 0..552 { (*words)[at+j] = 0; }
            for j in 0..68 { (*words)[at+8+j] = bits(n.p[j]); }
            for j in 0..n.count { (*words)[at+104+j] = bits(n.p[68+j]); }
            for j in 0..6 {
                let mut slot: USize = 0;
                if step.inputs[j] != 0 { slot = plan.passes[step.inputs[j]-1].slot; }
                if step.kind == 11 && j == 0 && step.texture != 0 { slot = step.texture; }
                (*words)[at+j] = cast<U32>(first+slot*pixels);
                let mut flag: F32 = 0.0;
                if slot != 0 { flag = 1.0; }
                (*words)[at+64+j] = bits(flag);
                if j < 4 { (*words)[at+92+j] = bits(flag); }
            }
            (*words)[at+47] = (*words)[at+66];
            (*words)[at+36] = bits(cast<F32>(n.kind));
            (*words)[at+63] = bits(cast<F32>(step.port));
            (*words)[at+42] = bits(ak_tex_limit(n.p[34],1.0,12.0));
            (*words)[at+34] = bits(ak_tex_limit(n.p[26],0.0,32.0));
            (*words)[at+72] = bits(ak_tex_limit(n.p[64],0.0,64.0));
            (*words)[at+76] = bits(cast<F32>(size));
            (*words)[at+78] = (*words)[at+76]; (*words)[at+79] = (*words)[at+76];
            (*words)[at+83] = bits(cast<F32>(channel));
            (*words)[at+84] = bits(cast<F32>(g.seed));
            (*words)[at+85] = bits(F32(3.0));
            for j in 0..3 { (*words)[at+88+j] = bits(g.defaults[j]); }
            (*words)[at+91] = bits(F32(0.5));
            for j in 0..4 { (*words)[at+96+j] = bits(F32(1.0)); }
            if g.tinted { for j in 0..3 { (*words)[at+96+j] = bits(g.tint[j]); } }
            if step.kind == 7 && step.inputs[0] != 0 && i+1 == plan.final_ && !preview {
                (*words)[at+27] = bits(F32(3.0)); (*words)[at+44] = 0;
            }
        }
    }

    trust "ak.texgen.graph.v1";
    extern "C" fn ak_editor_graph_v1(op: I32, words: Ptr<U32>, n: USize, out: Ptr<U32>, capacity: USize) -> I32 from "ak.texgen.graph.v1" guarantees(NoUnwind);

    // Preserve parameter bits and source sampling exactly. The worker compiles
    // its own validated graph. No GPU addresses, commands or paths are shared.
    fn ak_tex_packet(t: &AkTexGen, plan: &AkTexPlan, size: USize) -> Buffer<U32> {
        let count: USize = len(&t.graph.nodes);
        let inputs: USize = len(&plan.sources);
        let start: USize = 24+532*count;
        let mut w: Buffer<U32> = buffer<U32>(start+inputs*size*size);
        w[0] = cast<U32>(count); w[1] = cast<U32>(size); w[2] = cast<U32>(t.channel);
        if t.preview_node { w[3] = 1; }
        if plan.tiles { w[3] = 2; }
        w[4] = cast<U32>(count);
        if t.selected < count {
            w[4] = cast<U32>(t.selected);
            if w[3] != 0 { w[5] = cast<U32>(t.port); }
        }
        w[6] = cast<U32>(inputs); w[7] = cast<U32>(cast<I64>(t.graph.seed)+2147483648);
        if t.graph.tinted { w[8] = 1; }
        for j in 0..9 { w[9+j] = cast<U32>(t.graph.outputs[j]); }
        for j in 0..3 { w[18+j] = bits(t.graph.defaults[j]); w[21+j] = bits(t.graph.tint[j]); }
        for i in 0..count {
            let at: USize = 24+i*532;
            let node: &AkTexNode = &t.graph.nodes[i];
            w[at] = cast<U32>(node.kind); w[at+1] = cast<U32>(node.count);
            for j in 0..inputs {
                if node.source == plan.sources[j] { w[at+2] = cast<U32>(j+1); break; }
            }
            for j in 0..ak_tex_pins(node.kind) { w[at+3+j] = cast<U32>(node.pins[j]); }
            for j in 0..68+node.count { w[at+16+j] = bits(node.p[j]); }
        }
        for i in 0..inputs {
            let src: &AkImage = &t.images[plan.sources[i]-1];
            for y in 0..size {
                let row: USize = (y*src.height/size)*src.width;
                for x in 0..size { w[start+(i*size+y)*size+x] = src.pixels[row+x*src.width/size]; }
            }
        }
        return move w;
    }

    fn ak_tex_packet_read(t: &mut AkTexGen, w: &Buffer<U32>) -> Bool {
        if len(&*w) < 24 { return false; }
        let count: USize = cast<USize>((*w)[0]);
        let size: USize = cast<USize>((*w)[1]);
        let inputs: USize = cast<USize>((*w)[6]);
        if count == 0 || count > 256 || inputs > count || size < 8 || size > 2048 || (*w)[2] > 8 ||
            (*w)[3] > 2 || ((*w)[3] == 2 && size != 48) || (*w)[4] > (*w)[0] || (*w)[5] > 7 { return false; }
        let start: USize = 24+532*count;
        if len(&*w) != start+inputs*size*size { return false; }
        t.size = size; t.channel = cast<USize>((*w)[2]);
        t.preview_node = (*w)[3] == 1; t.board = (*w)[3] == 2;
        t.selected = cast<USize>((*w)[4]); t.port = cast<USize>((*w)[5]);
        t.graph.seed = cast<I32>(cast<I64>((*w)[7])-2147483648);
        t.graph.tinted = (*w)[8] != 0;
        for j in 0..9 { t.graph.outputs[j] = cast<USize>((*w)[9+j]); }
        for j in 0..3 {
            t.graph.defaults[j] = from_bits<F32>((*w)[18+j]); t.graph.tint[j] = from_bits<F32>((*w)[21+j]);
            if !is_finite(t.graph.defaults[j]) || !is_finite(t.graph.tint[j]) { return false; }
        }
        resize(&mut t.graph.nodes,count);
        for i in 0..count {
            let at: USize = 24+i*532;
            let node: &mut AkTexNode = &mut t.graph.nodes[i];
            node.kind = cast<USize>((*w)[at]); node.count = cast<USize>((*w)[at+1]);
            node.source = cast<USize>((*w)[at+2]);
            if node.kind > 91 || node.count > 448 || node.source > inputs { return false; }
            for j in 0..ak_tex_pins(node.kind) { node.pins[j] = cast<USize>((*w)[at+3+j]); }
            for j in 0..68+node.count {
                node.p[j] = from_bits<F32>((*w)[at+16+j]);
                if !is_finite(node.p[j]) { return false; }
            }
        }
        if !ak_tex_valid(&t.graph) || (t.selected < count && t.port >= ak_tex_ports(t.graph.nodes[t.selected].kind)) { return false; }
        resize(&mut t.images,inputs);
        for i in 0..inputs {
            let dst: &mut AkImage = &mut t.images[i];
            dst.valid = true; dst.width = size; dst.height = size;
            resize(&mut dst.pixels,size*size);
            for j in 0..size*size { dst.pixels[j] = (*w)[start+i*size*size+j]; }
        }
        return true;
    }

    unsafe fn ak_tex_remote(t: &mut AkTexGen, plan: &AkTexPlan, size: USize) -> AkVkStatus {
        let mut packet: Buffer<U32> = ak_tex_packet(&*t,plan,size);
        let mut n: USize = size*size;
        if plan.tiles { n = n*len(&t.graph.nodes); }
        let mut result: Buffer<U32> = buffer<U32>(n);
        let count: USize = len(&packet);
        let rc: I32 = ak_editor_graph_v1(1,data(&mut packet),count,data(&mut result),n);
        if rc != 1 { return AkVkStatus(-1,"TEXGEN graph worker failed, see AKEditor log"); }
        if plan.tiles { t.thumbs = move result; }
        else { t.image = move result; t.width = size; }
        return ak_vk_ok();
    }

    unsafe fn ak_tex_open_gpu(t: &mut AkTexGen) -> AkVkStatus {
        if len(&t.gpu) != 0 { return ak_vk_ok(); }
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: AkVkApi = loader.api;
        let mut device: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&api);
        let mut status: AkVkStatus = ak_vk_device_open(&api,resource_get_mut(&mut device),VkExtent2D(128,128),1,16);
        if status.result != 0 { return status; }
        let target: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(&api,resource_get(&device).logical);
        push(&mut t.gpu,AkTexGpu(move loader,move device,move target));
        return ak_vk_ok();
    }

    unsafe fn ak_tex_run(t: &mut AkTexGen, plan: &AkTexPlan, size: USize) -> AkVkStatus {
        for i in 0..len(&plan.sources) {
            let id: USize = plan.sources[i];
            if id == 0 || id > len(&t.images) || !t.images[id-1].valid { return AkVkStatus(-1,"Missing TextureInput"); }
        }
        let first: USize = len(&plan.passes)*552;
        let count: USize = first+plan.slots*size*size;
        if count > 33554432 { return AkVkStatus(-1,"TEXGEN exceeds 128 MiB scratch budget"); }
        if os_path_separator(U8(92)) && ak_editor_graph_v1(0,null<U32>(),0,null<U32>(),0) == 1 {
            return ak_tex_remote(t,plan,size);
        }
        let mut status: AkVkStatus = ak_tex_open_gpu(t);
        if status.result != 0 { return status; }
        let api: &AkVkApi = &t.gpu[0].loader.api;
        let dev: &AkVkDevice = resource_get(&t.gpu[0].device);
        let mut owner: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,dev);
        let f: &mut AkVkFrame = resource_get_mut(&mut owner);
        status = ak_vk_create_commands(api,dev,f);
        if status.result != 0 { return status; }
        let map: Array<VkDescriptorSetLayoutBinding,1> = array<Array<VkDescriptorSetLayoutBinding,1>>(
            VkDescriptorSetLayoutBinding(0,7,1,32,null<OpaqueHandle>()));
        status = ak_vk_set_layout(api,dev.logical,slice(&map,0,1),&mut f.set_layout);
        if status.result != 0 { return status; }
        if resource_get(&t.gpu[0].program).pipeline == ak_vk_null() {
            status = ak_tex_program(api,resource_get_mut(&mut t.gpu[0].program),f.set_layout);
            if status.result != 0 { return status; }
        }
        let target: &AkVkRenderTarget = resource_get(&t.gpu[0].program);
        status = ak_vk_descriptor_pool(api,f,1,1,1);
        if status.result != 0 { return status; }
        let mut sets: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_descriptor_sets(api,f,&mut sets,1);
        if status.result != 0 { return status; }
        let mut storage: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,dev);
        let bytes: U64 = cast<U64>(count)*4;
        status = ak_vk_buffer(api,dev,resource_get_mut(&mut storage),bytes,32,true);
        if status.result != 0 { return status; }
        let mem: &AkVkMemory = resource_get(&storage);
        let mut mapping: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,mem);
        status = ak_vk_map(api,resource_get_mut(&mut mapping));
        if status.result != 0 { return status; }
        let mut words: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&mapping).address_),count);
        ak_tex_parameters(&mut words,&t.graph,&t.images,t.channel,t.preview_node,plan,size,first);
        status = ak_vk_mapped_sync(api,mem,false);
        if status.result != 0 { return status; }
        ak_vk_ssbo_descriptor(api,dev.logical,sets[0],0,mem.buffer_,bytes);
        let cmd: OpaqueHandle = f.commands;
        let start: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let result: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&start)));
        if result != 0 { return AkVkStatus(result,"vkBeginCommandBuffer"); }
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,data(&sets),0,null<U32>());
        let groups: U32 = cast<U32>((size+7)/8);
        for i in 0..len(&plan.passes) {
            let step: AkTexPass = plan.passes[i];
            let constants: Array<U32,4> = array<Array<U32,4>>(cast<U32>(i*552),cast<U32>(size),
                cast<U32>(first+step.slot*size*size),cast<U32>(step.kind));
            if i != 0 { ak_ray_barrier(api,cmd,0x800,0x800,0x60,0x60); }
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&constants)))));
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,groups,groups,1);
        }
        ak_ray_barrier(api,cmd,0x800,0x4000,0x40,0x2000);
        status = ak_vk_submit_frame(api,dev,f);
        if status.result != 0 { return status; }
        status = ak_vk_mapped_sync(api,mem,true);
        if status.result != 0 { return status; }
        if plan.tiles {
            resize(&mut t.thumbs,len(&t.graph.nodes)*size*size);
            for j in 0..len(&t.graph.nodes) {
                let mut id: USize = j*8+1;
                if j == t.selected { id = id+t.port; }
                let index: USize = plan.seen[id];
                if index == 0 { return AkVkStatus(-1,"Missing TEXGEN thumbnail"); }
                let offset: USize = first+plan.passes[index-1].slot*size*size;
                for i in 0..size*size { t.thumbs[j*size*size+i] = words[offset+i]; }
            }
            return ak_vk_ok();
        }
        let base: USize = first+plan.passes[plan.final_-1].slot*size*size;
        resize(&mut t.image,size*size);
        for i in 0..size*size { t.image[i] = words[base+i]; }
        t.width = size;
        return ak_vk_ok();
    }

    fn ak_tex_thumb_port(t: &AkTexGen) -> USize {
        if t.selected < len(&t.graph.nodes) && t.port > 0 { return t.selected*8+t.port; }
        return 0;
    }

    // All previews share one dispatch list and one readback. Pin final slots until the fence.
    fn ak_tex_thumbnails(t: &mut AkTexGen) -> Unit {
        let active: USize = ak_tex_thumb_port(&*t);
        if active != 0 && t.port >= ak_tex_ports(t.graph.nodes[t.selected].kind) { return; }
        if t.thumb_channel == t.channel+1 && t.thumb_port == active { return; }
        t.thumb_channel = t.channel+1; t.thumb_port = active;
        resize(&mut t.thumbs,0);
        if !ak_tex_valid(&t.graph) { return; }
        let mut plan: AkTexPlan = zero<AkTexPlan>();
        plan.tiles = true;
        for i in 0..len(&t.graph.nodes) {
            let mut id: USize = i*8+1;
            if i == t.selected { id = id+t.port; }
            ak_tex_visit(&mut plan,&t.graph,id);
        }
        for j in 0..len(&plan.passes) { plan.passes[j].last = len(&plan.passes); }
        ak_tex_slots(&mut plan,&t.graph);
        unsafe {
            let result: AkVkStatus = ak_tex_run(t,&plan,48);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); resize(&mut t.thumbs,0); }
        }
    }

    fn ak_tex_render(t: &mut AkTexGen, size: USize) -> Bool {
        t.width = 0;
        if size < 8 || size > 2048 { return false; }
        let mut id: USize = 0;
        if t.preview_node && t.selected < len(&t.graph.nodes) { id = t.selected*8+1+t.port; }
        let plan: AkTexPlan = ak_tex_plan(&t.graph,t.channel,id);
        if plan.final_ == 0 { return false; }
        unsafe {
            let result: AkVkStatus = ak_tex_run(t,&plan,size);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); return false; }
        }
        return true;
    }

    fn ak_tex_export(t: &mut AkTexGen, path: Slice<U8>) -> Bool {
        let dim: USize = t.size;
        if !ak_asset_has_extension(path,utf8_bytes(".tga")) || !ak_tex_render(t,dim) { return false; }
        return ak_tex_write(&*t,path,false);
    }

    fn ak_tex_write(t: &AkTexGen, path: Slice<U8>, orm: Bool) -> Bool {
        let size: USize = t.width;
        if size == 0 || size*size != len(&t.image) { return false; }
        let mut pixels: Buffer<U8> = buffer<U8>(18+size*size*4);
        pixels[2] = 2; pixels[12] = cast<U8>(size%256); pixels[13] = cast<U8>(size/256);
        pixels[14] = pixels[12]; pixels[15] = pixels[13]; pixels[16] = 32; pixels[17] = 8;
        for i in 0..size*size {
            let p: U32 = t.image[i];
            pixels[18+4*i] = cast<U8>((p >> 16)&255); pixels[19+4*i] = cast<U8>((p >> 8)&255);
            pixels[20+4*i] = cast<U8>(p&255); pixels[21+4*i] = cast<U8>(p >> 24);
            if orm {
                pixels[18+4*i] = cast<U8>(p&255);
                pixels[20+4*i] = cast<U8>((p >> 16)&255);
                pixels[21+4*i] = 255;
            }
        }
        return os_file_write_atomic(path,slice(&pixels,0,len(&pixels))) == 0;
    }
}
