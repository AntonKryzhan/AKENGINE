module ak.vk_render
import ak.vk_scene

native {
    record AkVkPush repr(C) { projection: Array<F32,4>; tint: Array<F32,4>; transform: Array<F32,4>; }

    fn ak_vk_camera_projection(camera: AkRasterCamera) -> Array<F32,4> {
        let scale: F64 = 1.0-cast<F64>(camera.near)/cast<F64>(camera.far);
        let near: F64 = cast<F64>(camera.near);
        let mut a: F64 = 1.0/scale;
        let mut b: F64 = -near/scale;
        if camera.reversed_z {
            a = -near/cast<F64>(camera.far)/scale;
            b = near/scale;
        }
        return array<Array<F32,4>>(1.0/camera.tangent_x,1.0/camera.tangent_y,cast<F32>(a),cast<F32>(b));
    }

    unsafe fn ak_vk_record_draw(api: &AkVkApi, frame: &AkVkFrame, size: VkExtent2D, scene: &AkVkScene, plan: &AkVkUpload,
        camera: AkRasterCamera, library: &AkMeshLibrary, sets: &Buffer<OpaqueHandle>, geometry: OpaqueHandle) -> Unit {
        let command: OpaqueHandle = frame.commands;
        let mut clear_depth: F32 = 1.0;
        if camera.reversed_z { clear_depth = 0.0; }
        let clear: Array<VkClearValue,2> = array<Array<VkClearValue,2>>(
            VkClearValue(array<Array<U32,4>>(bits(library.linear[22]),bits(library.linear[28]),bits(library.linear[32]),bits(F32(1.0)))),
            VkClearValue(array<Array<U32,4>>(bits(clear_depth),0,0,0)));
        let begin: VkRenderPassBeginInfo = VkRenderPassBeginInfo(43,null<U8>(),frame.render_pass,frame.framebuffer,
            VkRect2D(VkOffset2D(0,0),size),2,data(&clear));
        call_trusted(vkCmdBeginRenderPass,api.cmdBeginRenderPass,command,as_raw(borrowed_ptr(&begin)),0);
        if len(&scene.draws) != 0 {
            call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,frame.pipeline);
            let zero_offset: U64 = 0;
            call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,command,0,1,as_raw(borrowed_ptr(&geometry)),
                as_raw(borrowed_ptr(&zero_offset)));
            call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,geometry,plan.index_offset,1);
            let projection: Array<F32,4> = ak_vk_camera_projection(camera);
            let mut active: USize = len(sets);
            for i in 0..len(&scene.draws) {
                let draw: AkVkDraw = scene.draws[i];
                let map: AkTextureMap = draw.material.texture;
                let mut slot: USize = map.index*2;
                if map.clamp_ { slot = slot+1; }
                if slot != active {
                    let descriptor: OpaqueHandle = sets[slot];
                    call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,frame.pipeline_layout,0,1,
                        as_raw(borrowed_ptr(&descriptor)),0,null<U32>());
                    active = slot;
                }
                let tint: AkVec3 = draw.material.diffuse;
                let push_: AkVkPush = AkVkPush(projection,array<Array<F32,4>>(tint.x,tint.y,tint.z,0.0),
                    array<Array<F32,4>>(map.scale_u,map.scale_v,map.offset_u,map.offset_v));
                call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,frame.pipeline_layout,17,0,48,
                    handle_ptr<U8>(handle(as_raw(borrowed_ptr(&push_)))));
                call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,command,draw.count,1,draw.first,draw.base,0);
            }
        }
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    unsafe fn ak_vk_submit_frame(api: &AkVkApi, device: &AkVkDevice, frame: &AkVkFrame) -> AkVkStatus {
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,frame.commands);
        if ended != 0 { return AkVkStatus(ended,"vkEndCommandBuffer"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4;
        info.commandBufferCount = 1;
        info.pCommandBuffers = as_raw(borrowed_ptr(&frame.commands));
        let sent: I32 = call_trusted(vkQueueSubmit,api.queueSubmit,device.queue,1,as_raw(borrowed_ptr(&info)),frame.fence);
        if sent != 0 { return AkVkStatus(sent,"vkQueueSubmit"); }
        let waited: I32 = call_trusted(vkWaitForFences,api.waitForFences,device.logical,1,as_raw(borrowed_ptr(&frame.fence)),
            1,U64(18446744073709551615));
        if waited != 0 { call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical); }
        return AkVkStatus(waited,"vkWaitForFences");
    }

    unsafe fn ak_vk_read_frame(api: &AkVkApi, staging: &AkVkMemory, frame: &mut AkFrameBuffer) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let mapped: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if mapped.result != 0 { return mapped; }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        let pixels: ForeignBuffer<U32> = foreign(handle_ptr<U32>(resource_get(&owner).address_),len(&frame.pixels));
        for i in 0..len(&frame.pixels) {
            let rgba: U32 = pixels[i];
            frame.pixels[i] = (rgba & U32(0xff00ff00)) | ((rgba & U32(0x000000ff)) << 16) | ((rgba & U32(0x00ff0000)) >> 16);
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_render_frame(api: &AkVkApi, device: &AkVkDevice, output: &mut AkFrameBuffer, scene: &AkVkScene,
        plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let mut color: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut depth: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut stage: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut geometry: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut readback: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut textures: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>> = buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>(0);
        let mut frame: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,device);
        let vk: &mut AkVkFrame = resource_get_mut(&mut frame);

        let mut status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut color),extent,43,1,0x11,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut depth),extent,device.adapter.depth_format,1,0x20,2);
        if status.result != 0 { return status; }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut stage),plan.size,1,true);
        if status.result != 0 { return status; }
        if plan.geometry != 0 {
            status = ak_vk_buffer(api,device,resource_get_mut(&mut geometry),plan.geometry,0xc2,false);
            if status.result != 0 { return status; }
        }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut readback),cast<U64>(len(&output.pixels))*4,2,true);
        if status.result != 0 { return status; }
        status = ak_vk_staging_write(api,resource_get(&stage),plan,scene,library);
        if status.result != 0 { return status; }
        status = ak_vk_texture_images(api,device,library,&mut textures);
        if status.result != 0 { return status; }
        status = ak_vk_create_commands(api,device,vk);
        if status.result != 0 { return status; }
        status = ak_vk_pass(api,device,vk,size,resource_get(&color).view,resource_get(&depth).view);
        if status.result != 0 { return status; }
        status = ak_vk_layout(api,vk);
        if status.result != 0 { return status; }
        status = ak_vk_shader_modules(api,vk);
        if status.result != 0 { return status; }
        status = ak_vk_graphics(api,vk,size,camera.reversed_z);
        if status.result != 0 { return status; }

        let count: USize = len(&textures)*2;
        status = ak_vk_descriptor_pool(api,vk,cast<U32>(count));
        if status.result != 0 { return status; }
        let mut sets: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_descriptor_sets(api,vk,&mut sets,count);
        if status.result != 0 { return status; }
        for i in 0..len(&textures) {
            let view: OpaqueHandle = resource_get(&textures[i]).view;
            ak_vk_update_texture(api,vk,sets[i*2],view,false);
            ak_vk_update_texture(api,vk,sets[i*2+1],view,true);
        }

        let commands: OpaqueHandle = vk.commands;
        let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let started: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,commands,as_raw(borrowed_ptr(&begin)));
        if started != 0 { return AkVkStatus(started,"vkBeginCommandBuffer"); }
        let gpu_geometry: OpaqueHandle = resource_get(&geometry).buffer_;
        ak_vk_record_upload(api,commands,plan,resource_get(&stage).buffer_,gpu_geometry,library,&textures);
        ak_vk_record_draw(api,vk,size,scene,plan,camera,library,&sets,gpu_geometry);
        let copy: VkBufferImageCopy = VkBufferImageCopy(0,0,0,VkImageSubresourceLayers(1,0,0,1),VkOffset3D(0,0,0),extent);
        let destination: OpaqueHandle = resource_get(&readback).buffer_;
        call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,commands,resource_get(&color).image,6,destination,
            1,as_raw(borrowed_ptr(&copy)));
        ak_vk_buffer_barrier(api,commands,destination,0x1000,0x4000,0x1000,0x2000);
        status = ak_vk_submit_frame(api,device,vk);
        if status.result != 0 { return status; }
        return ak_vk_read_frame(api,resource_get(&readback),output);
    }

    fn ak_vk_render(output: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let mut loader: OsLibrary = os_open_system_library(utf8_bytes("libvulkan.so.1"));
        if !os_library_is_open(&loader) { loader = os_open_system_library(utf8_bytes("vulkan-1.dll")); }
        if !os_library_is_open(&loader) { return AkVkStatus(-1000,"Vulkan loader"); }
        let api: AkVkApi = ak_vk_api(&loader);
        let missing: Utf8 = ak_vk_missing(&api);
        if len(utf8_bytes(missing)) != 0 { return AkVkStatus(-1004,missing); }
        let scene: AkVkScene = ak_vk_scene(world,camera,library);
        if scene.status.result != 0 { return scene.status; }
        if len(&library.textures) > 2147483647 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library);
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        unsafe {
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(&api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            let initialized: AkVkStatus = ak_vk_device_open(&api,device,size,plan.max_texture);
            if initialized.result != 0 { return initialized; }
            return ak_vk_render_frame(&api,device,output,&scene,&plan,camera,library);
        }
    }
}
