module ak.vk_render
import ak.vk_scene
import ak.vk_graph
import ak.vk_profile

native {
    record AkVkPush repr(C) { projection: Array<F32,4>; tint: Array<F32,4>; transform: Array<F32,4>; }
    record AkVkFrameTargets repr(C) {
        staging: OpaqueHandle; geometry: OpaqueHandle; color: OpaqueHandle; depth: OpaqueHandle; readback: OpaqueHandle;
    }
    record AkVkFrameGraph repr(C) { schedule: AkVkGraphPlan; upload: USize; draw: USize; download: USize; }
    record AkVkLoader repr(C) { library: OsLibrary; api: AkVkApi; status: AkVkStatus; }

    fn ak_vk_frame_graph(targets: AkVkFrameTargets, depth_format: U32, library: &AkMeshLibrary,
        textures: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> AkVkFrameGraph {
        let mut graph: AkVkGraph = zero<AkVkGraph>();
        let undefined: AkVkAccess = zero<AkVkAccess>();
        let staging: USize = ak_vk_graph_buffer(&mut graph,targets.staging,AkVkAccess(0x4000,0x4000,0,true,false));
        let readback: USize = ak_vk_graph_buffer(&mut graph,targets.readback,undefined);
        let color: USize = ak_vk_graph_image(&mut graph,targets.color,1,1);
        let mut depth_aspect: U32 = 2;
        if depth_format == 129 { depth_aspect = 6; }
        let depth: USize = ak_vk_graph_image(&mut graph,targets.depth,depth_aspect,1);
        let drawable: Bool = targets.geometry != ak_vk_null();
        let mut geometry: USize = 0;
        if drawable { geometry = ak_vk_graph_buffer(&mut graph,targets.geometry,undefined); }

        let mut images: Buffer<USize> = buffer<USize>(len(textures));
        for i in 0..len(textures) {
            let mut levels: U32 = 1;
            if i != 0 { levels = cast<U32>(len(&library.textures[i].levels)); }
            images[i] = ak_vk_graph_image(&mut graph,resource_get(&textures[i]).image,1,levels);
        }

        let upload: USize = ak_vk_graph_pass(&mut graph);
        graph.passes[upload].priority = 3;
        graph.passes[upload].deadline = 0;
        ak_vk_graph_use(&mut graph,staging,AkVkAccess(0x1000,0x800,0,false,true));
        if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(0x1000,0x1000,0,true,false)); }
        for i in 0..len(&images) { ak_vk_graph_use(&mut graph,images[i],AkVkAccess(0x1000,0x1000,7,true,false)); }

        let draw: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,color,AkVkAccess(0x400,0x100,2,true,false));
        ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,false));
        if drawable {
            ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
            for i in 0..len(&images) { ak_vk_graph_use(&mut graph,images[i],AkVkAccess(0x80,0x20,5,false,true)); }
        }

        let download: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,color,AkVkAccess(0x1000,0x800,6,false,true));
        ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x1000,0x1000,0,true,false));

        ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x4000,0x2000,0,false,true));
        return AkVkFrameGraph(ak_vk_graph_compile(&graph),upload,draw,download);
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
            call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,geometry,plan.index_offset,plan.index_type);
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
        let mut perf: AkPerfDraw = zero<AkPerfDraw>();
        return ak_vk_profile_submit(api,device,frame,&mut perf);
    }

    unsafe fn ak_vk_profile_submit(api: &AkVkApi, device: &AkVkDevice, frame: &AkVkFrame, perf: &mut AkPerfDraw) -> AkVkStatus {
        let submit: U64 = ak_prof_clock(perf.serial);
        perf.gpu.anchor = submit;
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,frame.commands);
        if ended != 0 { return AkVkStatus(ended,"vkEndCommandBuffer"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4;
        info.commandBufferCount = 1;
        info.pCommandBuffers = as_raw(borrowed_ptr(&frame.commands));
        let sent: I32 = call_trusted(vkQueueSubmit,api.queueSubmit,device.queue,1,as_raw(borrowed_ptr(&info)),frame.fence);
        if sent != 0 { return AkVkStatus(sent,"vkQueueSubmit"); }
        let wait: U64 = ak_prof_draw_end(perf,7,submit);
        let waited: I32 = call_trusted(vkWaitForFences,api.waitForFences,device.logical,1,as_raw(borrowed_ptr(&frame.fence)),
            1,U64(18446744073709551615));
        ak_prof_draw_end(perf,8,wait);
        if waited != 0 { call_trusted(vkDeviceWaitIdle,device.wait_idle,device.logical); }
        return AkVkStatus(waited,"vkWaitForFences");
    }

    unsafe fn ak_vk_read_frame(api: &AkVkApi, staging: &AkVkMemory, frame: &mut AkFrameBuffer) -> AkVkStatus {
        return ak_vk_read_capture(api,staging,frame,false);
    }

    unsafe fn ak_vk_read_capture(api: &AkVkApi, staging: &AkVkMemory, frame: &mut AkFrameBuffer, stats: Bool) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let mapped: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if mapped.result != 0 { return mapped; }
        return ak_vk_read_mapped(api,staging,resource_get(&owner).address_,frame,stats);
    }

    fn ak_vk_unpack_rgba(src: Slice<U32>, dst: &mut Buffer<U32>) -> Unit {
        let rb: Simd<U32,16> = simd_splat(U32(0x00ff00ff));
        let shift: Simd<U32,16> = simd_splat(U32(16));
        let blocks: USize = len(dst)/16;
        for i in 0..blocks {
            let rgba: Simd<U32,16> = simd_load(&src,i*16);
            let swap: Simd<U32,16> = simd_and(simd_rotl(rgba,shift),rb);
            simd_store(dst,i*16,simd_or(simd_and(rgba,simd_not(rb)),swap));
        }
        for i in (blocks*16)..len(dst) {
            let rgba: U32 = src[i];
            (*dst)[i] = (rgba & U32(0xff00ff00)) | ((rgba & U32(0x000000ff)) << 16) | ((rgba & U32(0x00ff0000)) >> 16);
        }
    }

    unsafe fn ak_vk_read_mapped(api: &AkVkApi, staging: &AkVkMemory, address_: OpaqueHandle, frame: &mut AkFrameBuffer,
        stats: Bool) -> AkVkStatus {
        let mut count: USize = len(&frame.pixels);
        if stats { count = count+26; }
        if address_ == ak_vk_null() || cast<U64>(count) > staging.bytes/4 { return AkVkStatus(-1002,"Vulkan readback range"); }
        let sync: AkVkStatus = ak_vk_mapped_sync(api,staging,true);
        if sync.result != 0 { return sync; }
        let pixels: ForeignBuffer<U32> = foreign(handle_ptr<U32>(address_),count);
        ak_vk_unpack_rgba(slice(&pixels,0,len(&frame.pixels)),&mut frame.pixels);
        if stats {
            for i in 0..16 { frame.gpu_stats[i] = pixels[len(&frame.pixels)+i]; }
            for i in 0..8 { frame.terrain_stats[i] = pixels[len(&frame.pixels)+18+i]; }
            for i in 0..2 { frame.light_stats[i] = pixels[len(&frame.pixels)+16+i]; }
        }
        return ak_vk_ok();
    }

    fn ak_vk_prof_scene(m: &mut AkPerfMemory, scene: &AkVkScene, plan: &AkVkUpload) -> Unit {
        m.jobs = scene.jobs; m.slots = 1; m.upload = plan.size;
        m.vertices = cast<U64>(ak_vk_vertex_count(scene)); m.triangles = cast<U64>(ak_vk_index_count(scene)/3);
        m.batches = cast<U64>(len(&scene.draws));
    }

    unsafe fn ak_vk_render_frame(api: &AkVkApi, device: &AkVkDevice, output: &mut AkFrameBuffer, scene: &AkVkScene,
        plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let mut timers: Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>> = buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>(0);
        let setup: U64 = ak_prof_clock(output.perf.serial);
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
        status = ak_vk_descriptor_pool(api,vk,cast<U32>(count),cast<U32>(count),0);
        if status.result != 0 { return status; }
        let mut sets: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_descriptor_sets(api,vk,&mut sets,count);
        if status.result != 0 { return status; }
        for i in 0..len(&textures) {
            let view: OpaqueHandle = resource_get(&textures[i]).view;
            ak_vk_update_texture(api,vk,sets[i*2],view,false,i < len(&library.textures) && library.textures[i].options.point);
            ak_vk_update_texture(api,vk,sets[i*2+1],view,true,i < len(&library.textures) && library.textures[i].options.point);
        }

        if output.perf.serial != 0 {
            let m: &mut AkPerfMemory = &mut output.perf.memory;
            ak_vk_prof_scene(m,scene,plan);
            ak_vk_prof_allocation(m,resource_get(&color)); ak_vk_prof_allocation(m,resource_get(&depth));
            ak_vk_prof_allocation(m,resource_get(&stage)); ak_vk_prof_allocation(m,resource_get(&geometry));
            ak_vk_prof_allocation(m,resource_get(&readback));
            for i in 0..len(&textures) { ak_vk_prof_allocation(m,resource_get(&textures[i])); }
        }
        let record_: U64 = ak_prof_draw_end(&mut output.perf,15,setup);
        let targets: AkVkFrameTargets = AkVkFrameTargets(resource_get(&stage).buffer_,resource_get(&geometry).buffer_,
            resource_get(&color).image,resource_get(&depth).image,resource_get(&readback).buffer_);
        let graph: AkVkFrameGraph = ak_vk_frame_graph(targets,device.adapter.depth_format,library,&textures);
        if graph.schedule.status.result != 0 { return graph.schedule.status; }
        let commands: OpaqueHandle = vk.commands;
        let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let started: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,commands,as_raw(borrowed_ptr(&begin)));
        if started != 0 { return AkVkStatus(started,"vkBeginCommandBuffer"); }
        ak_vk_timer_begin(api,device,&mut timers,commands,&mut output.perf,len(&graph.schedule.steps));
        for i in 0..len(&graph.schedule.steps) {
            let step: AkVkGraphStep = graph.schedule.steps[i];
            ak_vk_graph_transition(api,commands,&graph.schedule,step);
            if step.pass_ == graph.upload {
                ak_vk_record_upload(api,commands,plan,targets.staging,targets.geometry,library,&textures);
            } else if step.pass_ == graph.draw {
                ak_vk_record_draw(api,vk,size,scene,plan,camera,library,&sets,targets.geometry);
            } else if step.pass_ == graph.download {
                let copy: VkBufferImageCopy = VkBufferImageCopy(0,0,0,VkImageSubresourceLayers(1,0,0,1),VkOffset3D(0,0,0),extent);
                call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,commands,targets.color,6,targets.readback,
                    1,as_raw(borrowed_ptr(&copy)));
            }
            if output.perf.serial != 0 {
                let mut id: USize = 13;
                if step.pass_ == graph.upload { id = 0; }
                else if step.pass_ == graph.draw { id = 14; }
                else if step.pass_ == graph.download { id = 12; }
                ak_vk_timer_mark(api,commands,&timers,&mut output.perf.gpu,id);
            }
        }
        ak_prof_draw_end(&mut output.perf,6,record_);
        status = ak_vk_profile_submit(api,device,vk,&mut output.perf);
        if status.result != 0 { return status; }
        let read: U64 = ak_prof_clock(output.perf.serial);
        ak_vk_timer_collect(api,&timers,&mut output.perf.gpu);
        status = ak_vk_read_frame(api,resource_get(&readback),output);
        ak_prof_draw_end(&mut output.perf,9,read);
        return status;
    }

    fn ak_vk_loader() -> AkVkLoader {
        let mut loader: OsLibrary = os_open_system_library(utf8_bytes("libvulkan.so.1"));
        if !os_library_is_open(&loader) { loader = os_open_system_library(utf8_bytes("vulkan-1.dll")); }
        if !os_library_is_open(&loader) { return AkVkLoader(move loader,zero<AkVkApi>(),AkVkStatus(-1000,"Vulkan loader")); }
        let api: AkVkApi = ak_vk_api(&loader);
        let missing: Utf8 = ak_vk_missing(&api);
        let mut status: AkVkStatus = ak_vk_ok();
        if len(utf8_bytes(missing)) != 0 { status = AkVkStatus(-1004,missing); }
        return AkVkLoader(move loader,api,status);
    }

    fn ak_vk_render(output: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let init: U64 = ak_prof_clock(output.perf.serial);
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: &AkVkApi = &loader.api;
        let prepare: U64 = ak_prof_draw_end(&mut output.perf,15,init);
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        cache.height = output.height;
        let scene: AkVkScene = ak_vk_collect_scene(world,camera,library,false,false,&mut cache);
        if scene.status.result != 0 { return scene.status; }
        if len(&library.textures) > 2147483647 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,false,true);
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        unsafe {
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            let create: U64 = ak_prof_draw_end(&mut output.perf,5,prepare);
            let initialized: AkVkStatus = ak_vk_device_open(api,device,size,plan.max_texture,0);
            if initialized.result != 0 { return initialized; }
            ak_prof_draw_end(&mut output.perf,15,create);
            let completed: AkVkStatus = ak_vk_render_frame(api,device,output,&scene,&plan,camera,library);
            if completed.result == 0 { ak_vk_cache_store(api,device.logical,&device.cache); }
            return completed;
        }
    }
}
