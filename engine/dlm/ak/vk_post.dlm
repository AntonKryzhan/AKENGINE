module ak.vk_post
import ak.vk_deferred_pipeline
import ak.vk_render
import ak.vk_post_shaders
import ak.vk_film_shaders
import ak.vk_akari

native {
    record AkVkPostPass repr(C) {
        image: Resource<AkVkMemory,ak_vk_memory_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        size: VkExtent2D; kind: USize; set: OpaqueHandle;
    }
    record AkVkPostState repr(C) {
        settings: AkPost; clock: AkFilmClock; output: VkExtent2D; passes: Buffer<AkVkPostPass>; ray_film: Bool;
        bound: U32; report_lens: Bool; lens_offset: U64; focus: F32;
    }
    record AkVkPostPlan repr(C) { ids: Array<USize,18>; meter: USize; bank: USize; }
    record AkVkPostPush repr(C) {
        params: Array<F32,16>; projection: Array<F32,4>; size: Array<F32,4>;
        rotation: Array<F32,4>; offset: Array<F32,4>;
    }

    fn ak_vk_post_push(state: &AkVkPostState, camera: AkRasterCamera, size: VkExtent2D, kind: USize) -> AkVkPostPush {
        let mut p: AkVkPostPush = zero<AkVkPostPush>();
        if state.settings.enabled {
            p.params = state.settings.values;
            p.params[0] = ak_post_gain(state.settings);
            if state.settings.akari[7] > 1.0 { p.params[2] = 0.0; }
        } else {
            p.params[0] = 1.0; p.params[5] = 1.0; p.params[6] = 1.0;
        }
        p.offset[0] = camera.near;
        if state.settings.autofocus {
            p.offset[2] = 1.0;
            if state.clock.tracking { p.offset[2] = 2.0; }
        }
        if state.settings.inspect == 2 { p.offset[3] = 1.0; }
        if kind == 4 && state.ray_film { p.offset[1] = 1.0; }
        p.projection = ak_vk_camera_projection(camera);
        p.size = array<Array<F32,4>>(1.0/cast<F32>(size.width),1.0/cast<F32>(size.height),cast<F32>(kind),camera.far);
        return p;
    }

    unsafe fn ak_vk_post_allocate(api: &AkVkApi, frame: &AkVkFrame, state: &mut AkVkPostState) -> AkVkStatus {
        state.bound = 0;
        for i in 0..len(&state.passes) {
            let code: I32 = ak_vk_one_descriptor_set(api,frame,frame.set_layout,&mut state.passes[i].set);
            if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets post"); }
        }
        return ak_vk_ok();
    }

    fn ak_vk_film_extent(size: VkExtent2D, scale: F32) -> VkExtent2D {
        return VkExtent2D(cast<U32>(ak_film_size(cast<USize>(size.width),scale)),cast<U32>(ak_film_size(cast<USize>(size.height),scale)));
    }

    fn ak_vk_film_compatible(a: AkPost, b: AkPost) -> Bool {
        if ak_film_active(a) != ak_film_active(b) { return false; }
        return !ak_film_active(a) || ((a.values[11] > 0.0) == (b.values[11] > 0.0) &&
            (a.values[13] > 0.0) == (b.values[13] > 0.0) && ak_film_metered(a) == ak_film_metered(b) &&
            ak_film_dof(a) == ak_film_dof(b) && ak_film_scatter(a) == ak_film_scatter(b) &&
            ak_film_lens(a) == ak_film_lens(b));
    }

    fn ak_vk_film_pack(words: &mut Buffer<U32>, world: &AkWorld, clock: &AkFilmClock) -> Unit {
        if !ak_film_active(world.post) || clock.history.next.canvas || len(&*words) < 6352 { return; }
        let start: USize = len(&*words);
        words[6324] = cast<U32>(start);
        for i in 0..16 { push(words,bits(world.post.film[i])); }
        let mut valid: U32 = 0;
        if clock.valid { valid = 1; }
        push(words,valid); push(words,bits(clock.dt));
        let mut edge: USize = 0;
        if world.post.film[5] > 0.0 { edge = world.lut.edge; }
        push(words,cast<U32>(edge)); push(words,cast<U32>(len(&clock.history.motion)));
        ak_vk_akari_append(words,world.lut.low,0);
        ak_vk_akari_append(words,world.lut.high,world.post.inspect);
        for i in 0..len(&clock.history.motion) {
            let m: AkAkariMotion = clock.history.motion[i];
            ak_vk_akari_append(words,AkVec3(m.q.x,m.q.y,m.q.z),bits(m.q.w));
            let mut active: F32 = 0.0;
            if m.valid { active = 1.0; }
            ak_vk_akari_append(words,m.offset,bits(active));
        }
        if edge > 1 {
            for i in 0..len(&world.lut.colors) { ak_vk_akari_append(words,world.lut.colors[i],0); }
        }
        // Keep the motion records and the LUT at their original offsets.
        words[start+23] = cast<U32>(len(&*words)-start);
        for i in 0..20 { push(words,bits(world.post.optics[i])); }
    }

    // Stages 5 and 6 have two images. Only one bank is written per submitted frame.
    fn ak_vk_post_bank(post: &AkVkPostState, i: USize) -> USize {
        let kind: USize = post.passes[i].kind;
        if kind != 5 && kind != 6 { return i; }
        let mut first: USize = i;
        if i > 0 && post.passes[i-1].kind == kind { first = i-1; }
        return first+cast<USize>(post.clock.history.frame%2);
    }

    fn ak_vk_post_other(post: &AkVkPostState, i: USize) -> USize {
        if i > 0 && post.passes[i-1].kind == post.passes[i].kind { return i-1; }
        return i+1;
    }

    fn ak_vk_use_bloom(settings: AkPost) -> Bool {
        return settings.enabled && settings.values[2] > 0.0 && settings.akari[7] <= 1.0;
    }

    // Set lifetime is local to one retired frame slot. Only history images
    // alternate. The layout and all image views are fixed until allocation.
    fn ak_vk_post_refresh(post: &mut AkVkPostState) -> Bool {
        let mut key: U32 = 1;
        if post.settings.akari[7] > 1.0 { key = key | U32(2); }
        if post.settings.autofocus { key = key | U32(16); }
        if post.clock.tracking { key = key | U32(32); }
        if ak_film_active(post.settings) && (post.settings.values[13] > 0.0 || ak_film_metered(post.settings)) {
            if post.clock.valid { key = key | U32(4); }
            if post.clock.history.frame%2 != 0 { key = key | U32(8); }
        }
        if key == post.bound { return false; }
        post.bound = key;
        return true;
    }

    // Bindings 0..4 are consecutive fragment samplers. Binding 5, when
    // present, holds the virtual texture table and must stay untouched.
    unsafe fn ak_vk_post_images(api: &AkVkApi, frame: &AkVkFrame, set: OpaqueHandle, views: Array<OpaqueHandle,5>) -> Unit {
        let mut images: Array<VkDescriptorImageInfo,5> = zero<Array<VkDescriptorImageInfo,5>>();
        for i in 0..5 { images[i] = VkDescriptorImageInfo(frame.clamp_sampler,views[i],5); }
        let mut write_: VkWriteDescriptorSet = zero<VkWriteDescriptorSet>();
        write_.sType = 35;
        write_.dstSet = set;
        write_.descriptorCount = 5;
        write_.descriptorType = 1;
        write_.pImageInfo = data(&images);
        call_trusted(vkUpdateDescriptorSets,api.updateDescriptorSets,frame.logical,1,as_raw(borrowed_ptr(&write_)),0,null<U8>());
    }

    unsafe fn ak_vk_post_bind(api: &AkVkApi, frame: &AkVkFrame, post: &AkVkPostState, tone: OpaqueHandle,
        hdr: OpaqueHandle) -> Unit {
        let mut main: OpaqueHandle = hdr;
        let mut prev: OpaqueHandle = main;
        let mut meter: OpaqueHandle = hdr;
        let mut aux: Array<OpaqueHandle,7> = zero<Array<OpaqueHandle,7>>();
        let mut glow: Array<OpaqueHandle,4> = array<Array<OpaqueHandle,4>>(hdr,hdr,hdr,hdr);
        for i in 0..len(&post.passes) {
            if ak_vk_post_bank(post,i) != i { continue; }
            let pass_: &AkVkPostPass = &post.passes[i];
            let out: OpaqueHandle = resource_get(&pass_.image).view;
            let k: USize = pass_.kind;
            if k < 4 && !ak_vk_use_bloom(post.settings) { continue; }
            let mut source: OpaqueHandle = main;
            if k > 0 && k < 4 { source = prev; }
            let mut old: OpaqueHandle = source;
            if ((k == 5 || k == 6) && post.clock.valid) || (k == 6 && post.clock.tracking) {
                old = resource_get(&post.passes[ak_vk_post_other(post,i)].image).view;
            }
            let mut views: Array<OpaqueHandle,5> = zero<Array<OpaqueHandle,5>>();
            for j in 0..5 {
                let mut image: OpaqueHandle = source;
                if j == 1 { image = old; }
                if j == 2 && (k == 7 || ((k == 8 || k == 9) && post.settings.autofocus)) { image = meter; }
                if k == 15 && j == 0 { image = aux[1]; }
                if (k == 10 || k == 11) && j == 0 { image = aux[6]; }
                if (k == 10 || k == 11) && (j == 1 || j == 2) { image = aux[j-1]; }
                if k == 7 && ak_film_dof(post.settings) && j >= 3 { image = aux[j-1]; }
                if k == 13 && j == 0 { image = aux[4]; }
                if k == 14 && j == 1 { image = aux[5]; }
                views[j] = image;
            }
            ak_vk_post_images(api,frame,pass_.set,views);
            if k < 4 { glow[k] = out; prev = out; }
            else if k == 6 { meter = out; }
            else if k >= 8 && k <= 13 { aux[k-8] = out; }
            else if k == 15 { aux[6] = out; }
            else { main = out; }
        }
        ak_vk_post_images(api,frame,tone,array<Array<OpaqueHandle,5>>(main,glow[0],glow[1],glow[2],glow[3]));
    }

    // Only editors consume this 1x1 RGBA16F sample, after the normal frame fence.
    unsafe fn ak_vk_lens_read(api: &AkVkApi, post: &mut AkVkPostState, staging: &AkVkMemory) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        let base: Ptr<U8> = handle_ptr<U8>(resource_get(&owner).address_);
        let ptr: Ptr<U8> = ptr_offset(base,cast<USize>(post.lens_offset));
        let src: ForeignBuffer<U32> = foreign(handle_ptr<U32>(handle(ptr)),2);
        // G stores positive normal binary16 values in [0.35, 14] metres.
        let half: U32 = src[0] >> 16;
        let focus: F32 = from_bits<F32>((half+U32(114688)) << 13);
        if focus >= 0.35 && focus <= 14.0 { post.focus = focus; }
        return ak_vk_ok();
    }

    fn ak_vk_post_plan(graph: &mut AkVkGraph, post: &AkVkPostState, hdr: USize, base: USize, normal: USize,
        depth: USize, emission: USize, lights: USize, probes: USize, indirect: Bool, display: USize, tone: &mut USize) -> AkVkPostPlan {
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        let storage: AkVkAccess = AkVkAccess(0x80,0x20,0,false,true);
        let color: AkVkAccess = AkVkAccess(0x400,0x100,2,true,false);
        let mut main: USize = hdr;
        let mut prev: USize = main;
        let mut meter: USize = hdr;
        let mut aux: Array<USize,7> = zero<Array<USize,7>>();
        let mut glow: Array<USize,4> = zero<Array<USize,4>>();
        let mut result: AkVkPostPlan = zero<AkVkPostPlan>();
        for i in 0..len(&post.passes) {
            if ak_vk_post_bank(post,i) != i { continue; }
            let layer: &AkVkPostPass = &post.passes[i];
            let k: USize = layer.kind;
            if k < 4 && !ak_vk_use_bloom(post.settings) { continue; }
            let out: USize = ak_vk_graph_image(graph,resource_get(&layer.image).image,1,1);
            result.ids[i] = ak_vk_graph_pass(graph)+1;
            if k > 0 && k < 4 { ak_vk_graph_use(graph,prev,sampled); }
            else if k == 15 { ak_vk_graph_use(graph,aux[1],sampled); }
            else if k == 10 || k == 11 {
                ak_vk_graph_use(graph,aux[6],sampled);
                ak_vk_graph_use(graph,aux[0],sampled); ak_vk_graph_use(graph,aux[1],sampled);
            } else if k == 13 { ak_vk_graph_use(graph,aux[4],sampled); }
            else { ak_vk_graph_use(graph,main,sampled); }
            if k == 14 { ak_vk_graph_use(graph,aux[5],sampled); }
            if k == 7 && ak_film_dof(post.settings) {
                ak_vk_graph_use(graph,aux[2],sampled); ak_vk_graph_use(graph,aux[3],sampled);
            }
            if ((k == 5 || k == 6) && post.clock.valid) || (k == 6 && post.clock.tracking) {
                let image: OpaqueHandle = resource_get(&post.passes[ak_vk_post_other(post,i)].image).image;
                let prior: USize = ak_vk_graph_image_import(graph,image,1,1,sampled);
                ak_vk_graph_use(graph,prior,sampled);
            }
            if k >= 4 { ak_vk_graph_use(graph,lights,storage); }
            if k == 4 && indirect { ak_vk_graph_use(graph,probes,storage); }
            if k == 4 || k == 5 || k == 6 || k == 7 || k == 8 || k == 9 {
                if k == 4 { ak_vk_graph_use(graph,base,sampled); ak_vk_graph_use(graph,normal,sampled); }
                ak_vk_graph_use(graph,emission,sampled);
                ak_vk_graph_use(graph,depth,AkVkAccess(0x80,0x20,4,false,true));
            }
            if (k == 7 && ak_film_metered(post.settings)) || ((k == 8 || k == 9) && post.settings.autofocus) {
                ak_vk_graph_use(graph,meter,sampled);
            }
            ak_vk_graph_use(graph,out,color);
            if k < 4 { glow[k] = out; prev = out; }
            else if k == 6 { meter = out; result.meter = out; result.bank = i; }
            else if k >= 8 && k <= 13 { aux[k-8] = out; }
            else if k == 15 { aux[6] = out; }
            else { main = out; }
        }
        *tone = ak_vk_graph_pass(graph);
        ak_vk_graph_use(graph,main,sampled);
        if ak_film_active(post.settings) { ak_vk_graph_use(graph,lights,storage); }
        if ak_vk_use_bloom(post.settings) {
            for i in 0..4 { ak_vk_graph_use(graph,glow[i],sampled); }
        }
        ak_vk_graph_use(graph,display,color);
        return result;
    }
}
