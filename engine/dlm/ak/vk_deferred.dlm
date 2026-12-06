module ak.vk_deferred
import ak.vk_deferred_pipeline
import ak.vk_deferred_shaders
import ak.vk_render
import ak.vk_transparency
import ak.vk_transparent_shaders

native {
    record AkVkDeferredImages repr(C) {
        base: Resource<AkVkMemory,ak_vk_memory_destroy>;
        normal: Resource<AkVkMemory,ak_vk_memory_destroy>;
        emission: Resource<AkVkMemory,ak_vk_memory_destroy>;
        depth: Resource<AkVkMemory,ak_vk_memory_destroy>;
        hdr: Resource<AkVkMemory,ak_vk_memory_destroy>;
        display: Resource<AkVkMemory,ak_vk_memory_destroy>;
    }
    record AkVkDeferredGraph repr(C) {
        schedule: AkVkGraphPlan; upload: USize; opaque: USize; lighting: USize; transparent: USize; tone: USize; download: USize;
    }
    record AkVkSurfacePush repr(C) {
        projection: Array<F32,4>; base: Array<F32,4>; transform: Array<F32,4>; factors: Array<F32,4>; emission: Array<F32,4>;
    }
    record AkVkViewPush repr(C) { projection: Array<F32,4>; dimensions: Array<F32,4>; background: Array<F32,4>; }

    unsafe fn ak_vk_deferred_images(api: &AkVkApi, device: &AkVkDevice, images: &mut AkVkDeferredImages,
        extent: VkExtent3D) -> AkVkStatus {
        let mut status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut images.base),extent,43,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.normal),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.emission),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.depth),extent,device.adapter.depth_format,1,0x24,2);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.hdr),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        return ak_vk_image(api,device,resource_get_mut(&mut images.display),extent,43,1,0x11,1);
    }

    fn ak_vk_gbuffer_views(images: &AkVkDeferredImages) -> Array<OpaqueHandle,4> {
        return array<Array<OpaqueHandle,4>>(resource_get(&images.base).view,resource_get(&images.normal).view,
            resource_get(&images.emission).view,resource_get(&images.depth).view);
    }

    fn ak_vk_color_attachment(format: U32) -> VkAttachmentDescription {
        return VkAttachmentDescription(0,format,1,1,0,2,1,2,2);
    }

    unsafe fn ak_vk_gbuffer_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        views: Array<OpaqueHandle,4>, depth_format: U32, reversed: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,4> = array<Array<VkAttachmentDescription,4>>(
            ak_vk_color_attachment(43),ak_vk_color_attachment(97),ak_vk_color_attachment(97),
            VkAttachmentDescription(0,depth_format,1,1,0,2,1,3,3));
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,4),slice(&views,0,4),3,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,476> = ak_vk_surface_vertex_shader();
        let fragment: Array<U32,798> = ak_vk_gbuffer_fragment_shader();
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(frame.set_layout);
        return ak_vk_target_program(api,target,slice(&sets,0,1),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,3,2,true,true,false,reversed,17,cast<U32>(size_of<AkVkSurfacePush>())));
    }

    unsafe fn ak_vk_screen_target(api: &AkVkApi, target: &mut AkVkRenderTarget, size: VkExtent2D, format: U32,
        view: OpaqueHandle, layout: OpaqueHandle, fragment: Slice<U32>, bytes: U32) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(ak_vk_color_attachment(format));
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(view);
        let pass_: AkVkStatus = ak_vk_target_pass(api,target.logical,size,slice(&attachments,0,1),slice(&views,0,1),1,0,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,273> = ak_vk_screen_vertex_shader();
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(layout);
        return ak_vk_target_program(api,target,slice(&sets,0,1),slice(&vertex,0,len(&vertex)),fragment,
            AkVkProgram(size,1,0,false,false,false,false,16,bytes));
    }

    unsafe fn ak_vk_transparent_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        views: Array<OpaqueHandle,2>, light_layout: OpaqueHandle, depth_format: U32, reversed: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            VkAttachmentDescription(0,97,1,0,0,2,1,2,2),VkAttachmentDescription(0,depth_format,1,0,0,2,1,3,3));
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,498> = ak_vk_forward_vertex_shader();
        let fragment: Array<U32,2052> = ak_vk_forward_fragment_shader();
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,light_layout);
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,1,2,true,false,true,reversed,17,cast<U32>(size_of<AkVkSurfacePush>())));
    }

    fn ak_vk_deferred_graph(targets: AkVkFrameTargets, images: &AkVkDeferredImages, depth_format: U32,
        light_buffer: OpaqueHandle, library: &AkMeshLibrary,
        textures: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>, blends: Bool) -> AkVkDeferredGraph {
        let mut graph: AkVkGraph = zero<AkVkGraph>();
        let undefined: AkVkAccess = zero<AkVkAccess>();
        let staging: USize = ak_vk_graph_buffer(&mut graph,targets.staging,AkVkAccess(0x4000,0x4000,0,true,false));
        let readback: USize = ak_vk_graph_buffer(&mut graph,targets.readback,undefined);
        let lights: USize = ak_vk_graph_buffer(&mut graph,light_buffer,undefined);
        let base: USize = ak_vk_graph_image(&mut graph,resource_get(&images.base).image,1,1);
        let normal: USize = ak_vk_graph_image(&mut graph,resource_get(&images.normal).image,1,1);
        let emission: USize = ak_vk_graph_image(&mut graph,resource_get(&images.emission).image,1,1);
        let hdr: USize = ak_vk_graph_image(&mut graph,resource_get(&images.hdr).image,1,1);
        let display: USize = ak_vk_graph_image(&mut graph,targets.color,1,1);
        let mut depth_aspect: U32 = 2;
        if depth_format == 129 { depth_aspect = 6; }
        let depth: USize = ak_vk_graph_image(&mut graph,targets.depth,depth_aspect,1);
        let drawable: Bool = targets.geometry != ak_vk_null();
        let mut geometry: USize = 0;
        if drawable { geometry = ak_vk_graph_buffer(&mut graph,targets.geometry,undefined); }
        let mut maps: Buffer<USize> = buffer<USize>(len(textures));
        for i in 0..len(textures) {
            let mut levels: U32 = 1;
            if i != 0 { levels = cast<U32>(len(&library.textures[i].levels)); }
            maps[i] = ak_vk_graph_image(&mut graph,resource_get(&textures[i]).image,1,levels);
        }

        let upload: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,staging,AkVkAccess(0x1000,0x800,0,false,true));
        ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x1000,0x1000,0,true,false));
        if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(0x1000,0x1000,0,true,false)); }
        for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],AkVkAccess(0x1000,0x1000,7,true,false)); }

        let opaque: USize = ak_vk_graph_pass(&mut graph);
        let color: AkVkAccess = AkVkAccess(0x400,0x100,2,true,false);
        ak_vk_graph_use(&mut graph,base,color);
        ak_vk_graph_use(&mut graph,normal,color);
        ak_vk_graph_use(&mut graph,emission,color);
        ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,false));
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        if drawable {
            ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
            for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
        }

        let lighting: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,base,sampled);
        ak_vk_graph_use(&mut graph,normal,sampled);
        ak_vk_graph_use(&mut graph,emission,sampled);
        ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x80,0x20,4,false,true));
        ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x80,0x20,0,false,true));
        ak_vk_graph_use(&mut graph,hdr,color);

        let mut transparent: USize = USize(18446744073709551615);
        if blends {
            transparent = ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,hdr,AkVkAccess(0x400,0x180,2,true,true));
            ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,true));
            ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x80,0x20,0,false,true));
            ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
            for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
        }

        let tone: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,hdr,sampled);
        ak_vk_graph_use(&mut graph,display,color);

        let download: USize = ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,display,AkVkAccess(0x1000,0x800,6,false,true));
        ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x1000,0x1000,0,true,false));
        ak_vk_graph_pass(&mut graph);
        ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x4000,0x2000,0,false,true));
        return AkVkDeferredGraph(ak_vk_graph_compile(&graph),upload,opaque,lighting,transparent,tone,download);
    }

    unsafe fn ak_vk_begin_target(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        clear: Slice<VkClearValue>) -> Unit {
        let info: VkRenderPassBeginInfo = VkRenderPassBeginInfo(43,null<U8>(),target.pass_,target.framebuffer,
            VkRect2D(VkOffset2D(0,0),size),cast<U32>(len(clear)),data(clear));
        call_trusted(vkCmdBeginRenderPass,api.cmdBeginRenderPass,command,as_raw(borrowed_ptr(&info)),0);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,target.pipeline);
    }

    unsafe fn ak_vk_surface_draws(api: &AkVkApi, command: OpaqueHandle, layout: OpaqueHandle, geometry: OpaqueHandle,
        plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>, sets: &Buffer<OpaqueHandle>, camera: AkRasterCamera) -> Unit {
        if len(order) == 0 { return; }
        let offset: U64 = 0;
        call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,command,0,1,as_raw(borrowed_ptr(&geometry)),
            as_raw(borrowed_ptr(&offset)));
        call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,geometry,plan.index_offset,1);
        let projection: Array<F32,4> = ak_vk_camera_projection(camera);
        let mut active: USize = len(sets);
        for i in 0..len(order) {
            let draw: AkVkDraw = scene.draws[order[i]];
            let map: AkTextureMap = draw.material.texture;
            let mut slot: USize = map.index*2;
            if map.clamp_ { slot = slot+1; }
            if slot != active {
                let set: OpaqueHandle = sets[slot];
                call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,layout,0,1,as_raw(borrowed_ptr(&set)),
                    0,null<U32>());
                active = slot;
            }
            let tint: AkVec3 = draw.material.diffuse;
            let surface: AkMaterialSurface = draw.material.surface;
            let mut halo: F32 = 0.0;
            if surface.halo { halo = 1.0; }
            let material: AkVkSurfacePush = AkVkSurfacePush(projection,array<Array<F32,4>>(tint.x,tint.y,tint.z,1.0),
                array<Array<F32,4>>(map.scale_u,map.scale_v,map.offset_u,map.offset_v),
                array<Array<F32,4>>(surface.roughness,surface.metallic,surface.opacity,halo),
                array<Array<F32,4>>(surface.emission.x,surface.emission.y,surface.emission.z,0.0));
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,layout,17,0,cast<U32>(size_of<AkVkSurfacePush>()),
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&material)))));
            call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,command,draw.count,1,draw.first,draw.base,0);
        }
    }

    unsafe fn ak_vk_gbuffer_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>,
        sets: &Buffer<OpaqueHandle>, camera: AkRasterCamera) -> Unit {
        let mut depth: F32 = 1.0;
        if camera.reversed_z { depth = 0.0; }
        let clear: Array<VkClearValue,4> = array<Array<VkClearValue,4>>(zero<VkClearValue>(),zero<VkClearValue>(),
            zero<VkClearValue>(),VkClearValue(array<Array<U32,4>>(bits(depth),0,0,0)));
        ak_vk_begin_target(api,command,target,size,slice(&clear,0,4));
        ak_vk_surface_draws(api,command,target.layout,geometry,plan,scene,order,sets,camera);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    unsafe fn ak_vk_transparent_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>, sets: &Buffer<OpaqueHandle>,
        lighting: OpaqueHandle, camera: AkRasterCamera) -> Unit {
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,command,target,size,slice(&clear,0,0));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,1,1,
            as_raw(borrowed_ptr(&lighting)),0,null<U32>());
        ak_vk_surface_draws(api,command,target.layout,geometry,plan,scene,order,sets,camera);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    fn ak_vk_view_constants(size: VkExtent2D, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkViewPush {
        let background: AkVec3 = AkVec3(library.linear[22],library.linear[28],library.linear[32]);
        let luma: F32 = 0.2126*background.x+0.7152*background.y+0.0722*background.z;
        let unmap: AkVec3 = ak_geo_scale(background,1.0/(1.0-luma));
        return AkVkViewPush(ak_vk_camera_projection(camera),
            array<Array<F32,4>>(1.0/cast<F32>(size.width),1.0/cast<F32>(size.height),camera.far,camera.near),
            array<Array<F32,4>>(unmap.x,unmap.y,unmap.z,1.0));
    }

    unsafe fn ak_vk_screen_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        set: OpaqueHandle, camera: &AkVkViewPush, lighting: Bool) -> Unit {
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,command,target,size,slice(&clear,0,1));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        if lighting {
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,target.layout,16,0,cast<U32>(size_of<AkVkViewPush>()),
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(camera)))));
        }
        call_trusted(vkCmdDraw,api.cmdDraw,command,3,1,0,0);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    unsafe fn ak_vk_deferred_frame(api: &AkVkApi, device: &AkVkDevice, output: &mut AkFrameBuffer,
        scene: &AkVkScene, order: &AkVkDrawOrder, plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let mut images: AkVkDeferredImages = AkVkDeferredImages(ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),
            ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device));
        let mut staging: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut geometry: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut readback: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut lights: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut textures: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>> = buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>(0);
        let mut descriptors: Resource<AkVkLightDescriptors,ak_vk_light_descriptors_destroy> = ak_vk_light_descriptor_owner(api,device.logical);
        let mut commands: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,device);
        let mut gbuffer: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device.logical);
        let mut lighting: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device.logical);
        let mut transparent: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device.logical);
        let mut tone: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device.logical);
        let frame: &mut AkVkFrame = resource_get_mut(&mut commands);
        let bindings: &mut AkVkLightDescriptors = resource_get_mut(&mut descriptors);

        let mut status: AkVkStatus = ak_vk_deferred_images(api,device,&mut images,extent);
        if status.result != 0 { return status; }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut staging),plan.size,1,true);
        if status.result != 0 { return status; }
        if plan.geometry != 0 {
            status = ak_vk_buffer(api,device,resource_get_mut(&mut geometry),plan.geometry,0xc2,false);
            if status.result != 0 { return status; }
        }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut lights),plan.lights_bytes,0x22,false);
        if status.result != 0 { return status; }
        status = ak_vk_buffer(api,device,resource_get_mut(&mut readback),cast<U64>(len(&output.pixels))*4,2,true);
        if status.result != 0 { return status; }
        status = ak_vk_staging_write(api,resource_get(&staging),plan,scene,library);
        if status.result != 0 { return status; }
        status = ak_vk_texture_images(api,device,library,&mut textures);
        if status.result != 0 { return status; }
        status = ak_vk_create_commands(api,device,frame);
        if status.result != 0 { return status; }
        status = ak_vk_material_layout(api,frame);
        if status.result != 0 { return status; }
        status = ak_vk_light_layout(api,bindings);
        if status.result != 0 { return status; }
        let views: Array<OpaqueHandle,4> = ak_vk_gbuffer_views(&images);
        status = ak_vk_gbuffer_target(api,frame,resource_get_mut(&mut gbuffer),size,views,device.adapter.depth_format,camera.reversed_z);
        if status.result != 0 { return status; }
        let deferred: Array<U32,2050> = ak_vk_deferred_fragment_shader();
        status = ak_vk_screen_target(api,resource_get_mut(&mut lighting),size,97,resource_get(&images.hdr).view,bindings.layout,
            slice(&deferred,0,len(&deferred)),cast<U32>(size_of<AkVkViewPush>()));
        if status.result != 0 { return status; }
        let blends: Bool = len(&order.transparent) != 0;
        if blends {
            let targets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(resource_get(&images.hdr).view,views[3]);
            status = ak_vk_transparent_target(api,frame,resource_get_mut(&mut transparent),size,targets,bindings.layout,
                device.adapter.depth_format,camera.reversed_z);
            if status.result != 0 { return status; }
        }
        let mapped: Array<U32,272> = ak_vk_tonemap_fragment_shader();
        status = ak_vk_screen_target(api,resource_get_mut(&mut tone),size,43,resource_get(&images.display).view,frame.set_layout,
            slice(&mapped,0,len(&mapped)),0);
        if status.result != 0 { return status; }

        let count: USize = len(&textures)*2;
        status = ak_vk_descriptor_pool(api,frame,cast<U32>(count+2),cast<U32>(count+5),1);
        if status.result != 0 { return status; }
        let mut sets: Buffer<OpaqueHandle> = buffer<OpaqueHandle>(0);
        status = ak_vk_descriptor_sets(api,frame,&mut sets,count);
        if status.result != 0 { return status; }
        for i in 0..len(&textures) {
            let view: OpaqueHandle = resource_get(&textures[i]).view;
            ak_vk_update_texture(api,frame,sets[i*2],view,false);
            ak_vk_update_texture(api,frame,sets[i*2+1],view,true);
        }
        let light_buffer: OpaqueHandle = resource_get(&lights).buffer_;
        status = ak_vk_set_screen_descriptors(api,frame,bindings,views,resource_get(&images.hdr).view,light_buffer,plan.lights_bytes);
        if status.result != 0 { return status; }

        let targets: AkVkFrameTargets = AkVkFrameTargets(resource_get(&staging).buffer_,resource_get(&geometry).buffer_,
            resource_get(&images.display).image,resource_get(&images.depth).image,resource_get(&readback).buffer_);
        let graph: AkVkDeferredGraph = ak_vk_deferred_graph(targets,&images,device.adapter.depth_format,light_buffer,library,&textures,blends);
        if graph.schedule.status.result != 0 { return graph.schedule.status; }
        let cmd: OpaqueHandle = frame.commands;
        let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let start: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&begin)));
        if start != 0 { return AkVkStatus(start,"vkBeginCommandBuffer"); }
        let view: AkVkViewPush = ak_vk_view_constants(size,camera,library);
        for i in 0..len(&graph.schedule.steps) {
            let step: AkVkGraphStep = graph.schedule.steps[i];
            ak_vk_graph_transition(api,cmd,&graph.schedule,step);
            if step.pass_ == graph.upload {
                ak_vk_record_upload(api,cmd,plan,targets.staging,targets.geometry,library,&textures);
                let copy: VkBufferCopy = VkBufferCopy(plan.lights_offset,0,plan.lights_bytes);
                call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,targets.staging,light_buffer,1,as_raw(borrowed_ptr(&copy)));
            } else if step.pass_ == graph.opaque {
                ak_vk_gbuffer_draw(api,cmd,resource_get(&gbuffer),size,targets.geometry,plan,scene,
                    slice(&order.opaque,0,len(&order.opaque)),&sets,camera);
            } else if step.pass_ == graph.lighting {
                ak_vk_screen_draw(api,cmd,resource_get(&lighting),size,bindings.lighting,&view,true);
            } else if step.pass_ == graph.transparent {
                ak_vk_transparent_draw(api,cmd,resource_get(&transparent),size,targets.geometry,plan,scene,
                    slice(&order.transparent,0,len(&order.transparent)),&sets,bindings.lighting,camera);
            } else if step.pass_ == graph.tone {
                ak_vk_screen_draw(api,cmd,resource_get(&tone),size,bindings.tone,&view,false);
            } else if step.pass_ == graph.download {
                let copy: VkBufferImageCopy = VkBufferImageCopy(0,0,0,VkImageSubresourceLayers(1,0,0,1),VkOffset3D(0,0,0),extent);
                call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,cmd,targets.color,6,targets.readback,
                    1,as_raw(borrowed_ptr(&copy)));
            }
        }
        status = ak_vk_submit_frame(api,device,frame);
        if status.result != 0 { return status; }
        return ak_vk_read_frame(api,resource_get(&readback),output);
    }

    fn ak_vk_render_deferred(output: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary,
        hybrid: Bool) -> AkVkStatus {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: &AkVkApi = &loader.api;
        let scene: AkVkScene = ak_vk_scene(world,camera,library,true);
        if scene.status.result != 0 { return scene.status; }
        if len(&library.textures) > 2147483645 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,true);
        let order: AkVkDrawOrder = ak_vk_draw_order(&scene,hybrid);
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        unsafe {
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            let initialized: AkVkStatus = ak_vk_device_open(api,device,size,plan.max_texture,plan.lights_bytes);
            if initialized.result != 0 { return initialized; }
            return ak_vk_deferred_frame(api,device,output,&scene,&order,&plan,camera,library);
        }
    }
}
