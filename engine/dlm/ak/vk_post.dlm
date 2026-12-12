module ak.vk_post
import ak.vk_deferred_pipeline
import ak.vk_render
import ak.vk_post_shaders

native {
    record AkVkPostPass repr(C) {
        image: Resource<AkVkMemory,ak_vk_memory_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        size: VkExtent2D; kind: USize; set: OpaqueHandle;
    }
    record AkVkPostState repr(C) {
        settings: AkPost; passes: Buffer<AkVkPostPass>;
    }
    record AkVkPostPlan repr(C) { ids: Array<USize,7>; }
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
        p.projection = ak_vk_camera_projection(camera);
        p.size = array<Array<F32,4>>(1.0/cast<F32>(size.width),1.0/cast<F32>(size.height),cast<F32>(kind),camera.far);
        return p;
    }

    unsafe fn ak_vk_post_allocate(api: &AkVkApi, frame: &AkVkFrame, state: &mut AkVkPostState) -> AkVkStatus {
        for i in 0..len(&state.passes) {
            let code: I32 = ak_vk_one_descriptor_set(api,frame,frame.set_layout,&mut state.passes[i].set);
            if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets post"); }
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_post_bind(api: &AkVkApi, frame: &AkVkFrame, post: &AkVkPostState, tone: OpaqueHandle,
        hdr: OpaqueHandle, views: Array<OpaqueHandle,4>) -> Unit {
        let mut main: OpaqueHandle = hdr;
        let mut prev: OpaqueHandle = main;
        let mut glow: Array<OpaqueHandle,4> = array<Array<OpaqueHandle,4>>(hdr,hdr,hdr,hdr);
        for i in 0..len(&post.passes) {
            let pass_: &AkVkPostPass = &post.passes[i];
            let out: OpaqueHandle = resource_get(&pass_.image).view;
            for j in 0..5 {
                ak_vk_write_image_descriptor(api,frame.logical,pass_.set,cast<U32>(j),frame.clamp_sampler,prev,5);
            }
            glow[pass_.kind] = out;
            prev = out;
        }
        ak_vk_write_image_descriptor(api,frame.logical,tone,0,frame.clamp_sampler,main,5);
        for i in 0..4 {
            ak_vk_write_image_descriptor(api,frame.logical,tone,cast<U32>(i+1),frame.clamp_sampler,glow[i],5);
        }
    }

    fn ak_vk_post_plan(graph: &mut AkVkGraph, post: &AkVkPostState, hdr: USize, base: USize, normal: USize,
        depth: USize, emission: USize, display: USize, tone: &mut USize) -> AkVkPostPlan {
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        let color: AkVkAccess = AkVkAccess(0x400,0x100,2,true,false);
        let mut main: USize = hdr;
        let mut prev: USize = main;
        let mut glow: Array<USize,4> = zero<Array<USize,4>>();
        let mut result: AkVkPostPlan = zero<AkVkPostPlan>();
        for i in 0..len(&post.passes) {
            let layer: &AkVkPostPass = &post.passes[i];
            let out: USize = ak_vk_graph_image(graph,resource_get(&layer.image).image,1,1);
            result.ids[i] = ak_vk_graph_pass(graph)+1;
            ak_vk_graph_use(graph,prev,sampled);
            ak_vk_graph_use(graph,out,color);
            glow[layer.kind] = out;
            prev = out;
        }
        *tone = ak_vk_graph_pass(graph);
        ak_vk_graph_use(graph,main,sampled);
        if post.settings.enabled && post.settings.values[2] > 0.0 {
            for i in 0..4 { ak_vk_graph_use(graph,glow[i],sampled); }
        }
        ak_vk_graph_use(graph,display,color);
        return result;
    }
}
