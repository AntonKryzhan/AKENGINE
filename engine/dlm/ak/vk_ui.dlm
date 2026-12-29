module ak.vk_ui
import ak.vk_deferred_pipeline
import ak.vk_ui_shaders
import ak.ui_layout

native {
    record AkVkUi repr(C) {
        frame: Resource<AkVkFrame,ak_vk_frame_destroy>; memory: Resource<AkVkMemory,ak_vk_memory_destroy>;
        descriptor: OpaqueHandle; capacity: U64; serial: U64; params: Array<U32,8>;
    }

    unsafe fn ak_vk_ui_create(api: &AkVkApi, device: &AkVkDevice, ui: &mut AkVkUi, size: VkExtent2D,
                               pass_: OpaqueHandle) -> AkVkStatus {
        let f: &mut AkVkFrame = resource_get_mut(&mut ui.frame);
        let bindings: Array<VkDescriptorSetLayoutBinding,1> = array<Array<VkDescriptorSetLayoutBinding,1>>(
            VkDescriptorSetLayoutBinding(0,7,1,16,null<OpaqueHandle>()));
        let mut status: AkVkStatus = ak_vk_set_layout(api,f.logical,slice(&bindings,0,1),&mut f.set_layout);
        if status.result != 0 { return status; }
        let layouts: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(f.set_layout);
        status = ak_vk_pipeline_layout(api,f.logical,slice(&layouts,0,1),17,32,&mut f.pipeline_layout);
        if status.result != 0 { return status; }
        let vs: Array<U32,340> = ak_vk_ui_vert();
        let fs: Array<U32,617> = ak_vk_ui_frag();
        status = ak_vk_shader_module(api,f.logical,slice(&vs,0,len(&vs)),&mut f.vertex);
        if status.result != 0 { return status; }
        status = ak_vk_shader_module(api,f.logical,slice(&fs,0,len(&fs)),&mut f.fragment);
        if status.result != 0 { return status; }
        let info: AkVkGraphicsInfo = AkVkGraphicsInfo(size,pass_,f.pipeline_layout,f.vertex,f.fragment,0,1,false,false,true,false);
        status = ak_vk_graphics_pipeline(api,device.logical,device.cache.handle_,info,&mut f.pipeline);
        if status.result != 0 { return status; }
        status = ak_vk_descriptor_pool(api,f,1,1,1);
        if status.result != 0 { return status; }
        let code: I32 = ak_vk_one_descriptor_set(api,&*f,f.set_layout,&mut ui.descriptor);
        return AkVkStatus(code,"vkAllocateDescriptorSets UI");
    }

    // Only called after the previous submission fence. An unchanged layer needs no map or copy.
    unsafe fn ak_vk_ui_prepare(api: &AkVkApi, device: &AkVkDevice, list: &mut Buffer<AkVkUi>, layer: &AkUiLayer,
                                size: VkExtent2D, format: U32, pass_: OpaqueHandle) -> AkVkStatus {
        let r: AkRect = layer.bounds;
        if r.w == 0 || r.h == 0 {
            if len(&*list) != 0 { (*list)[0].params[2] = 0; (*list)[0].serial = 0; }
            return ak_vk_ok();
        }
        if r.x < 0 || r.y < 0 || r.w < 0 || r.h < 0 || cast<USize>(r.x+r.w) > layer.width ||
            cast<USize>(r.y+r.h) > layer.height || len(&layer.pixels) != layer.width*layer.height { return AkVkStatus(-1003,"UI bounds"); }
        let count: USize = cast<USize>(r.w)*cast<USize>(r.h);
        let bytes: U64 = cast<U64>(count)*4;
        if bytes > cast<U64>(device.adapter.storage_range) { return AkVkStatus(-1003,"UI storage buffer range"); }
        if len(&*list) == 0 {
            let mut item: AkVkUi = AkVkUi(ak_vk_frame_owner(api,device),ak_vk_memory_owner(api,device),
                ak_vk_null(),0,0,zero<Array<U32,8>>());
            let status: AkVkStatus = ak_vk_ui_create(api,device,&mut item,size,pass_);
            if status.result != 0 { return status; }
            push(list,move item);
        }
        let ui: &mut AkVkUi = &mut (*list)[0];
        if ui.serial == layer.serial && ui.serial != 0 { return ak_vk_ok(); }
        if ui.capacity < bytes {
            let mut fresh: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let created: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut fresh),bytes,32,true);
            if created.result != 0 { return created; }
            ui.memory = move fresh; ui.capacity = bytes;
            ak_vk_ssbo_descriptor(api,device.logical,ui.descriptor,0,resource_get(&ui.memory).buffer_,bytes);
        }
        let gpu: &AkVkMemory = resource_get(&ui.memory);
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,gpu);
        let mapped: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if mapped.result != 0 { return mapped; }
        let mut dst: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&owner).address_),count);
        for j in 0..cast<USize>(r.h) {
            let offset: USize = (cast<USize>(r.y)+j)*layer.width+cast<USize>(r.x);
            for i in 0..cast<USize>(r.w) { dst[j*cast<USize>(r.w)+i] = layer.pixels[offset+i]; }
        }
        let flushed: AkVkStatus = ak_vk_mapped_sync(api,gpu,false);
        if flushed.result != 0 { return flushed; }
        let mut h: U32 = size.height;
        if format != 37 && format != 44 { h = h | U32(0x80000000); }
        ui.params = array<Array<U32,8>>(cast<U32>(r.x),cast<U32>(r.y),cast<U32>(r.w),cast<U32>(r.h),
            cast<U32>(layer.width),cast<U32>(layer.height),size.width,h);
        ui.serial = layer.serial;
        return ak_vk_ok();
    }

    unsafe fn ak_vk_ui_draw(api: &AkVkApi, cmd: OpaqueHandle, list: &Buffer<AkVkUi>) -> Unit {
        if len(list) == 0 || (*list)[0].params[2] == 0 { return; }
        let ui: &AkVkUi = &(*list)[0];
        let f: &AkVkFrame = resource_get(&ui.frame);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,0,f.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,f.pipeline_layout,0,1,
            as_raw(borrowed_ptr(&ui.descriptor)),0,null<U32>());
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,f.pipeline_layout,17,0,32,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&ui.params)))));
        call_trusted(vkCmdDraw,api.cmdDraw,cmd,6,1,0,0);
    }
}
