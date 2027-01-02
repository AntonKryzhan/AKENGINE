module ak.vk_deferred
import ak.vk_deferred_pipeline
import ak.vk_ui
import ak.vk_deferred_shaders
import ak.vk_id_shaders
import ak.vk_land_shaders
import ak.vk_ownership_shaders
import ak.vk_render
import ak.vk_transparency
import ak.vk_transparent_shaders
import ak.vk_present_shaders
import ak.vk_sprite_shaders
import ak.vk_compute
import ak.vk_batch
import ak.vk_sun
import ak.vk_vt_shaders
import ak.vk_tiles
import ak.vk_post
import ak.vk_akari
import ak.vk_probes
import ak.vk_rt
import ak.vk_rtgi
import ak.vk_rtgi_resolve_shaders
import ak.vk_rt_surface_shaders
import ak.vk_rt_resolve_shaders
import ak.vk_rt_blend_shaders

native {
    record AkVkDeferredImages repr(C) {
        base: Resource<AkVkMemory,ak_vk_memory_destroy>;
        normal: Resource<AkVkMemory,ak_vk_memory_destroy>;
        emission: Resource<AkVkMemory,ak_vk_memory_destroy>;
        depth: Resource<AkVkMemory,ak_vk_memory_destroy>;
        shadow: Resource<AkVkMemory,ak_vk_memory_destroy>;
        hdr: Resource<AkVkMemory,ak_vk_memory_destroy>;
        display: Resource<AkVkMemory,ak_vk_memory_destroy>;
    }
    record AkVkPick repr(C) {
        image: Resource<AkVkMemory,ak_vk_memory_destroy>;
        target: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        enabled: Bool; preview: Bool;
    }
    record AkVkMaterialView repr(C) { view: OpaqueHandle; sampler: OpaqueHandle; }
    // Shared across swap slots on the same graphics queue. No host mapping.
    record AkVkRubbleHistory repr(C) { handle_: OpaqueHandle; slots: USize; grains: U64; piles: Bool; session: U32; revision: U32; }

    record AkVkDeferredFrame repr(C) {
        rt: AkRayFrame; indirect: AkRtGi;
        probes: AkVkProbes;
        volume: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        sun: AkSunCache; gather: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        vt: AkVkTiles; cache: AkVkImageCache; quality: AkVkQuality; submitted_ns: U64;
        table: Resource<AkVkMemory,ak_vk_memory_destroy>;
        timers: Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>;
        perf: AkPerfDraw;
        ui: Buffer<AkVkUi>;
        images: AkVkDeferredImages;
        pick: AkVkPick;
        staging: Resource<AkVkMemory,ak_vk_memory_destroy>;
        geometry: Resource<AkVkMemory,ak_vk_memory_destroy>;
        readback: Resource<AkVkMemory,ak_vk_memory_destroy>;
        read_map: AkVkMapping;
        lights: Resource<AkVkMemory,ak_vk_memory_destroy>;
        textures: Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>;
        descriptors: Resource<AkVkLightDescriptors,ak_vk_light_descriptors_destroy>;
        batch: AkVkBatch;
        commands: Resource<AkVkFrame,ak_vk_frame_destroy>;
        shadow: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        gbuffer: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        ownership: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        lighting: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        transparent: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        compute: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        seed: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        hiz: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        grains: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        grain_base: U64; grain_mask: U64; grain_next: U64;
        rubble: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        rubble_store: Resource<AkVkMemory,ak_vk_memory_destroy>; rubble_cache: AkVkRubbleHistory;
        vfx: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        tone: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        post: AkVkPostState;
        akari: AkVkAkari;
        sets: Buffer<OpaqueHandle>; material_views: Buffer<AkVkMaterialView>;
        size: VkExtent2D;
        present_format: U32;
        canvas: Bool;
        reversed: Bool;
        pending: Bool;
        resident: Bool;
        staging_bytes: U64; arena: AkVkUploadArena;
        geometry_bytes: U64;
        mesh_cache: AkVkMeshCache; keep_meshes: Bool; packet_cache: AkVkPacketCache;
        light_bytes: U64;
        light_range: U64;
        device: OpaqueHandle;
        wait_idle: FnPtr<OpaqueHandle,I32>;
    }
    record AkVkDeferredGraph repr(C) {
        probes: AkProbePlan; indirect: AkRtGiPlan; ownership: USize;
        schedule: AkVkGraphPlan; post: AkVkPostPlan; akari: AkVkAkariPlan; upload: USize; feedback: USize; gather: USize; volume: USize; coverage: USize; seed: USize; hiz: USize; cull: USize; emit: USize; shadow: USize; opaque: USize; lighting: USize; transparent: USize; tone: USize; download: USize; pick: USize;
    }
    record AkVkSurfacePush repr(C) {
        projection: Array<F32,4>; base: Array<F32,4>; transform: Array<F32,4>; factors: Array<F32,4>; emission: Array<F32,4>; maps: Array<F32,4>; pages: Array<U32,4>;
    }

    unsafe fn ak_vk_deferred_images(api: &AkVkApi, device: &AkVkDevice, images: &mut AkVkDeferredImages,
        extent: VkExtent3D, output: VkExtent2D, display_usage: U32, atlas: VkExtent2D) -> AkVkStatus {
        let mut status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut images.base),extent,43,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.normal),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.emission),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.depth),extent,device.adapter.depth_format,1,0x24,2);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.shadow),VkExtent3D(atlas.width,atlas.height,1),device.adapter.depth_format,1,0x24,2);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut images.hdr),extent,97,1,0x14,1);
        if status.result != 0 { return status; }
        if display_usage == 0 { return ak_vk_ok(); }
        return ak_vk_image(api,device,resource_get_mut(&mut images.display),VkExtent3D(output.width,output.height,1),43,1,display_usage,1);
    }

    fn ak_vk_gbuffer_views(images: &AkVkDeferredImages) -> Array<OpaqueHandle,4> {
        return array<Array<OpaqueHandle,4>>(resource_get(&images.base).view,resource_get(&images.normal).view,
            resource_get(&images.emission).view,resource_get(&images.depth).view);
    }

    fn ak_vk_color_attachment(format: U32) -> VkAttachmentDescription {
        return VkAttachmentDescription(0,format,1,1,0,2,1,2,2);
    }

    unsafe fn ak_vk_shadow_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, view: OpaqueHandle,
        depth_format: U32, instances: OpaqueHandle, virtual_: Bool, size: VkExtent2D) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(
            VkAttachmentDescription(0,depth_format,1,0,0,2,1,3,3));
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(view);
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,1),slice(&views,0,1),0,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,4002> = ak_vk_shadow_vertex_shader();
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,instances);
        if virtual_ {
            let fragment: Array<U32,1835> = ak_vk_vt_shadow_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
                AkVkProgram(size,0,3,true,true,false,false,17,cast<U32>(size_of<AkVkSurfacePush>())));
        }
        let fragment: Array<U32,390> = ak_vk_shadow_fragment_shader();
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,0,3,true,true,false,false,17,cast<U32>(size_of<AkVkSurfacePush>())));
    }

    // Editor only. R32_UINT is written by the same fragments as the three
    // material attachments. The player keeps its three-output pipelines.
    unsafe fn ak_vk_id_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        views: Array<OpaqueHandle,4>, ids: OpaqueHandle, depth_format: U32, reversed: Bool,
        instances: OpaqueHandle, virtual_: Bool, rays: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,5> = array<Array<VkAttachmentDescription,5>>(
            ak_vk_color_attachment(43),ak_vk_color_attachment(97),ak_vk_color_attachment(97),ak_vk_color_attachment(98),
            VkAttachmentDescription(0,depth_format,1,1,0,2,1,3,3));
        let outputs: Array<OpaqueHandle,5> = array<Array<OpaqueHandle,5>>(views[0],views[1],views[2],ids,views[3]);
        let status: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,5),slice(&outputs,0,5),4,3,
            &mut target.pass_,&mut target.framebuffer);
        if status.result != 0 { return status; }
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,instances);
        let program: AkVkProgram = AkVkProgram(size,4,2,true,true,false,reversed,17,cast<U32>(size_of<AkVkSurfacePush>()));
        let vs: Array<U32,11352> = ak_vk_id_vertex_shader();
        if rays {
            if virtual_ {
                let fs: Array<U32,36978> = ak_vk_id_ray_tiles_shader();
                return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
            }
            let fs: Array<U32,35642> = ak_vk_id_rays_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
        }
        if virtual_ {
            let fs: Array<U32,31118> = ak_vk_id_tiles_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
        }
        let fs: Array<U32,38261> = ak_vk_id_opaque_shader();
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vs,0,len(&vs)),slice(&fs,0,len(&fs)),program);
    }

    unsafe fn ak_vk_gbuffer_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        views: Array<OpaqueHandle,4>, depth_format: U32, reversed: Bool, instances: OpaqueHandle, virtual_: Bool, rays: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,4> = array<Array<VkAttachmentDescription,4>>(
            ak_vk_color_attachment(43),ak_vk_color_attachment(97),ak_vk_color_attachment(97),
            VkAttachmentDescription(0,depth_format,1,1,0,2,1,3,3));
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,4),slice(&views,0,4),3,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        if rays {
            if virtual_ {
                let fs: Array<U32,36939> = ak_vk_ray_tiles_shader();
                return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fs,0,len(&fs)),3);
            }
            let fs: Array<U32,35603> = ak_vk_ray_gbuffer_shader();
            return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fs,0,len(&fs)),3);
        }
        if virtual_ {
            let fragment: Array<U32,31079> = ak_vk_vt_gbuffer_shader();
            return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fragment,0,len(&fragment)),3);
        }
        let fragment: Array<U32,38222> = ak_vk_gbuffer_fragment_shader();
        return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fragment,0,len(&fragment)),3);
    }

    unsafe fn ak_vk_seed_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        depth: OpaqueHandle, format: U32, reversed: Bool, instances: OpaqueHandle, virtual_: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(
            VkAttachmentDescription(0,format,1,1,0,2,1,3,3));
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(depth);
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,1),slice(&views,0,1),0,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        if virtual_ {
            let fragment: Array<U32,1866> = ak_vk_vt_depth_shader();
            return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fragment,0,len(&fragment)),0);
        }
        let fragment: Array<U32,476> = ak_vk_depth_shader();
        return ak_vk_geometry_program(api,frame,target,size,reversed,instances,slice(&fragment,0,len(&fragment)),0);
    }

    unsafe fn ak_vk_geometry_program(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        reversed: Bool, instances: OpaqueHandle, fragment: Slice<U32>, colors: U32) -> AkVkStatus {
        let vertex: Array<U32,11266> = ak_vk_surface_vertex_shader();
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,instances);
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),fragment,
            AkVkProgram(size,colors,2,true,true,false,reversed,17,cast<U32>(size_of<AkVkSurfacePush>())));
    }

    unsafe fn ak_vk_land_pipeline(api: &AkVkApi, target: &mut AkVkRenderTarget, size: VkExtent2D,
        reversed: Bool, ids: Bool) -> AkVkStatus {
        let mut shader: OpaqueHandle = ak_vk_null();
        let mut status: AkVkStatus = ak_vk_ok();
        let mut colors: U32 = 3;
        if ids {
            colors = 4;
            let code: Array<U32,16487> = ak_vk_land_id_shader();
            status = ak_vk_shader_module(api,target.logical,slice(&code,0,len(&code)),&mut shader);
        } else {
            let code: Array<U32,16441> = ak_vk_land_shader();
            status = ak_vk_shader_module(api,target.logical,slice(&code,0,len(&code)),&mut shader);
        }
        if status.result != 0 { return status; }
        let info: AkVkGraphicsInfo = AkVkGraphicsInfo(size,target.pass_,target.layout,target.vertex,shader,2,colors,true,true,false,reversed);
        let mut pipeline: OpaqueHandle = ak_vk_null();
        status = ak_vk_graphics_pipeline(api,target.logical,target.pipeline_cache,info,&mut pipeline);
        call_trusted(vkDestroyShaderModule,target.drop_shader,target.logical,shader,null<U8>());
        if status.result == 0 { target.land = pipeline; }
        return status;
    }

    unsafe fn ak_vk_screen_target(api: &AkVkApi, target: &mut AkVkRenderTarget, size: VkExtent2D, format: U32,
        view: OpaqueHandle, layout: OpaqueHandle, fragment: Slice<U32>, bytes: U32) -> AkVkStatus {
        return ak_vk_screen_program(api,target,size,format,view,layout,ak_vk_null(),fragment,bytes);
    }

    unsafe fn ak_vk_screen_program(api: &AkVkApi, target: &mut AkVkRenderTarget, size: VkExtent2D, format: U32,
        view: OpaqueHandle, layout: OpaqueHandle, extra: OpaqueHandle, fragment: Slice<U32>, bytes: U32) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(ak_vk_color_attachment(format));
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(view);
        let mut image_count: USize = 1;
        if view == ak_vk_null() { image_count = 0; }
        let pass_: AkVkStatus = ak_vk_target_pass(api,target.logical,size,slice(&attachments,0,1),slice(&views,0,image_count),1,0,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,273> = ak_vk_screen_vertex_shader();
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(layout,extra);
        let mut count: USize = 1;
        if extra != ak_vk_null() { count = 2; }
        return ak_vk_target_program(api,target,slice(&sets,0,count),slice(&vertex,0,len(&vertex)),fragment,
            AkVkProgram(size,1,0,false,false,false,false,16,bytes));
    }

    unsafe fn ak_vk_sprite_target(api: &AkVkApi, target: &mut AkVkRenderTarget, size: VkExtent2D, format: U32,
        view: OpaqueHandle, layout: OpaqueHandle) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,1> = array<Array<VkAttachmentDescription,1>>(ak_vk_color_attachment(format));
        let views: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(view);
        let mut count: USize = 1;
        if view == ak_vk_null() { count = 0; }
        let pass_: AkVkStatus = ak_vk_target_pass(api,target.logical,size,slice(&attachments,0,1),slice(&views,0,count),1,0,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,337> = ak_vk_sprite_vertex_shader();
        let fragment: Array<U32,678> = ak_vk_sprite_fragment_shader();
        let sets: Array<OpaqueHandle,1> = array<Array<OpaqueHandle,1>>(layout);
        return ak_vk_target_program(api,target,slice(&sets,0,1),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,1,1,false,false,true,false,16,4));
    }

    unsafe fn ak_vk_transparent_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget, size: VkExtent2D,
        views: Array<OpaqueHandle,2>, light_layout: OpaqueHandle, depth_format: U32, reversed: Bool, virtual_: Bool, rays: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            VkAttachmentDescription(0,97,1,0,0,2,1,2,2),VkAttachmentDescription(0,depth_format,1,0,0,2,1,3,3));
        let pass_: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut target.pass_,&mut target.framebuffer);
        if pass_.result != 0 { return pass_; }
        let vertex: Array<U32,2018> = ak_vk_forward_vertex_shader();
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,light_layout);
        if rays {
            let program: AkVkProgram = AkVkProgram(size,1,2,true,false,true,reversed,17,cast<U32>(size_of<AkVkSurfacePush>()));
            if virtual_ {
                let fs: Array<U32,43129> = ak_vk_ray_virtual_shader();
                return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fs,0,len(&fs)),program);
            }
            let fs: Array<U32,41574> = ak_vk_ray_glass_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fs,0,len(&fs)),program);
        }
        if virtual_ {
            let fragment: Array<U32,30890> = ak_vk_vt_transparent_shader();
            return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
                AkVkProgram(size,1,2,true,false,true,reversed,17,cast<U32>(size_of<AkVkSurfacePush>())));
        }
        let fragment: Array<U32,30669> = ak_vk_forward_fragment_shader();
        return ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&fragment,0,len(&fragment)),
            AkVkProgram(size,1,2,true,false,true,reversed,17,cast<U32>(size_of<AkVkSurfacePush>())));
    }

    fn ak_vk_deferred_graph(targets: AkVkFrameTargets, images: &AkVkDeferredImages, depth_format: U32,
        light_buffer: OpaqueHandle, scene: &AkVkScene, library: &AkMeshLibrary, post: &AkVkPostState, akari: &AkVkAkari,
        textures: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>, vt: &AkVkTiles, page_table: OpaqueHandle, sun: &AkSunCache,
        probes: &AkVkProbes, indirect: &AkRtGi, blends: Bool, resident: Bool, present: Bool, partition: Bool, pick_image: OpaqueHandle, read_ids: Bool, owners: Bool) -> AkVkDeferredGraph {
        let mut graph: AkVkGraph = zero<AkVkGraph>();
        let undefined: AkVkAccess = zero<AkVkAccess>();
        let canvas: Bool = light_buffer == ak_vk_null();
        let skipped: USize = USize(18446744073709551615);
        let mut readback: USize = 0;
        if !present && targets.readback != ak_vk_null() { readback = ak_vk_graph_buffer(&mut graph,targets.readback,undefined); }
        let mut lights: USize = skipped;
        if !canvas { lights = ak_vk_graph_buffer(&mut graph,light_buffer,undefined); }
        let display: USize = ak_vk_graph_image(&mut graph,targets.color,1,1);
        let drawable: Bool = targets.geometry != ak_vk_null();
        let mut geometry: USize = 0;
        if drawable {
            let mut prior: AkVkAccess = undefined;
            if scene.resident_vertices != 0 { prior = AkVkAccess(4,6,0,false,true); }
            geometry = ak_vk_graph_buffer(&mut graph,targets.geometry,prior);
        }
        let sampled: AkVkAccess = AkVkAccess(0x80,0x20,5,false,true);
        let mut initial: AkVkAccess = undefined;
        if resident { initial = sampled; }
        let mut maps: Buffer<USize> = buffer<USize>(len(textures));
        for i in 0..len(textures) {
            let mut levels: U32 = 1;
            if vt.active { levels = vt.levels[i]; }
            else if i != 0 { levels = cast<U32>(len(&library.textures[i].levels)); }
            let mut prior: AkVkAccess = initial;
            if (i < len(&vt.ready) && vt.ready[i] != 0) || (vt.warm && i >= len(&vt.ready)) { prior = sampled; }
            maps[i] = ak_vk_graph_image_import(&mut graph,resource_get(&textures[i]).image,1,levels,prior);
        }

        let mut staging: USize = skipped;
        let mut table: USize = skipped;
        if vt.active { table = ak_vk_graph_buffer(&mut graph,page_table,undefined); }
        let mut upload: USize = skipped;
        if !canvas || drawable || !resident {
            staging = ak_vk_graph_buffer(&mut graph,targets.staging,AkVkAccess(0x4000,0x4000,0,true,false));
            upload = ak_vk_graph_pass(&mut graph);
            graph.passes[upload].priority = 3;
            graph.passes[upload].deadline = 0;
            ak_vk_graph_use(&mut graph,staging,AkVkAccess(0x1000,0x800,0,false,true));
            if !canvas { ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x1000,0x1000,0,true,false)); }
            if drawable && len(&scene.vertices) != 0 { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(0x1000,0x1000,0,true,false)); }
            if vt.active {
                ak_vk_graph_use(&mut graph,table,AkVkAccess(0x1000,0x1000,0,true,false));
                if resident || vt.warm {
                    for i in 0..2 {
                        if len(&vt.pools[i].copies) != 0 {
                            ak_vk_graph_use(&mut graph,maps[vt.pools[i].physical],AkVkAccess(0x1000,0x1000,7,true,false));
                        }
                    }
                }
            }
            if !resident {
                for i in 0..len(&maps) {
                    if (i < len(&vt.ready) && vt.ready[i] != 0) || (vt.warm && i >= len(&vt.ready)) { continue; }
                    ak_vk_graph_use(&mut graph,maps[i],AkVkAccess(0x1000,0x1000,7,true,false));
                }
            }
        }
        let color: AkVkAccess = AkVkAccess(0x400,0x100,2,true,false);
        let mut coverage: USize = skipped;
        let mut seed: USize = skipped;
        let mut hiz: USize = skipped;
        let mut cull: USize = skipped;
        let mut emit: USize = skipped;
        let mut shadow: USize = skipped;
        let mut gather: USize = skipped;
        let mut volume: USize = skipped;
        let mut pick: USize = skipped;
        let mut ids: USize = skipped;
        let mut ownership: USize = skipped;
        let mut opaque: USize = skipped;
        let mut lighting: USize = skipped;
        let mut transparent: USize = skipped;
        let mut tone: USize = skipped;
        let mut bounce: AkRtGiPlan = zero<AkRtGiPlan>();
        let mut field: AkProbePlan = zero<AkProbePlan>();
        let mut gi: AkVkAkariPlan = zero<AkVkAkariPlan>();
        let mut fx: AkVkPostPlan = zero<AkVkPostPlan>();
        if canvas {
            tone = ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,display,color);
            if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true)); }
            for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
        } else {
            let base: USize = ak_vk_graph_image(&mut graph,resource_get(&images.base).image,1,1);
            let normal: USize = ak_vk_graph_image(&mut graph,resource_get(&images.normal).image,1,1);
            let emission: USize = ak_vk_graph_image(&mut graph,resource_get(&images.emission).image,1,1);
            let hdr: USize = ak_vk_graph_image(&mut graph,resource_get(&images.hdr).image,1,1);
            let mut depth_aspect: U32 = 2;
            if depth_format == 129 { depth_aspect = 6; }
            let depth: USize = ak_vk_graph_image(&mut graph,targets.depth,depth_aspect,1);
            if partition {
                seed = ak_vk_graph_pass(&mut graph);
                if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x20,0,false,true)); }
                ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(8,0x20,0,false,true));
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,false));
                for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
                hiz = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x800,0x20,4,false,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            if sun.stats.lighting.grid != 0 {
                coverage = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            if scene.gpu.groups != 0 {
                cull = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            if scene.gpu.emits != 0 || scene.fx_jobs != 0 || scene.rubble_at != 0 {
                emit = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            let mut cached: AkVkAccess = undefined;
            if sun.initialized { cached = AkVkAccess(0x880,0x20,4,false,true); }
            let atlas: USize = ak_vk_graph_image_import(&mut graph,resource_get(&images.shadow).image,depth_aspect,1,cached);
            if !sun.initialized || len(&sun.dirty) != 0 {
                shadow = ak_vk_graph_pass(&mut graph);
                if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x20,0,false,true)); }
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(8,0x20,0,false,true));
                ak_vk_graph_use(&mut graph,atlas,AkVkAccess(0x300,0x600,3,true,sun.initialized));
                if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true)); }
                for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
            }
            if pick_image != ak_vk_null() { ids = ak_vk_graph_image(&mut graph,pick_image,1,1); }
            if owners {
                // HDR is still uninitialized. Its second write (lighting)
                // follows the last visibility read through the graph.
                ownership = ak_vk_graph_pass(&mut graph);
                if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x20,0,false,true)); }
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x0a,0x21,0,false,true));
                ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
                ak_vk_graph_use(&mut graph,hdr,color);
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,false));
                for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
            }
            opaque = ak_vk_graph_pass(&mut graph);
            if owners { ak_vk_graph_use(&mut graph,hdr,sampled); }
            if ids != skipped { ak_vk_graph_use(&mut graph,ids,color); }
            ak_vk_graph_use(&mut graph,atlas,AkVkAccess(0x80,0x20,4,false,true));
            if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x60,0,true,true)); }
            let mut consumers: U32 = 0x8a;
            if scene.gpu.mesh_runs != 0 { consumers = consumers | 0x100000; }
            ak_vk_graph_use(&mut graph,lights,AkVkAccess(consumers,0x21,0,false,true));
            ak_vk_graph_use(&mut graph,base,color);
            ak_vk_graph_use(&mut graph,normal,color);
            ak_vk_graph_use(&mut graph,emission,color);
            ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,false));
            if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true)); }
            for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }

            if sun.trace {
                gather = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x800,0x20,4,false,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            if sun.stats.lighting.slices != 0 || sun.stats.lighting.ocean || sun.stats.lighting.clouds {
                volume = ak_vk_graph_pass(&mut graph);
                ak_vk_graph_use(&mut graph,atlas,AkVkAccess(0x800,0x20,4,false,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x800,0x60,0,true,true));
            }
            field = ak_probe_plan(&mut graph,probes,lights);
            gi = ak_vk_akari_plan(&mut graph,akari,post.settings,base,normal,emission,depth,atlas,lights);
            bounce = ak_rtgi_plan(&mut graph,indirect,base,normal,emission,depth,lights);
            lighting = ak_vk_graph_pass(&mut graph);
            if bounce.ids[0] != 0 { ak_vk_graph_use(&mut graph,bounce.field,AkVkAccess(0x80,0x20,0,false,true)); }
            if field.ids[3] != 0 { ak_vk_graph_use(&mut graph,field.field,AkVkAccess(0x80,0x20,0,false,true)); }
            if akari.bytes != 0 && ak_akari_enabled(post.settings) { ak_vk_graph_use(&mut graph,gi.buffer_,AkVkAccess(0x80,0x20,0,false,true)); }
            ak_vk_graph_use(&mut graph,atlas,AkVkAccess(0x80,0x20,4,false,true));
            ak_vk_graph_use(&mut graph,base,sampled);
            ak_vk_graph_use(&mut graph,normal,sampled);
            ak_vk_graph_use(&mut graph,emission,sampled);
            ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x80,0x20,4,false,true));
            ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x80,0x20,0,false,true));
            ak_vk_graph_use(&mut graph,hdr,color);

            if blends {
                transparent = ak_vk_graph_pass(&mut graph);
                if len(&scene.ribbon_indices) != 0 { ak_vk_graph_use(&mut graph,staging,AkVkAccess(4,6,0,false,true)); }
                if field.ids[3] != 0 { ak_vk_graph_use(&mut graph,field.field,AkVkAccess(0x80,0x20,0,false,true)); }
                if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x60,0,true,true)); }
                ak_vk_graph_use(&mut graph,atlas,AkVkAccess(0x80,0x20,4,false,true));
                ak_vk_graph_use(&mut graph,hdr,AkVkAccess(0x400,0x180,2,true,true));
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x88,0x20,0,false,true));
                ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true));
                for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
            }

            fx = ak_vk_post_plan(&mut graph,post,hdr,base,normal,depth,emission,lights,field.field,field.ids[3] != 0,display,&mut tone);
            if ids != skipped && blends && read_ids {
                pick = ak_vk_graph_pass(&mut graph);
                if len(&scene.ribbon_indices) != 0 { ak_vk_graph_use(&mut graph,staging,AkVkAccess(4,6,0,false,true)); }
                ak_vk_graph_use(&mut graph,ids,AkVkAccess(0x400,0x180,2,true,true));
                ak_vk_graph_use(&mut graph,depth,AkVkAccess(0x300,0x600,3,true,true));
                ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x8a,0x21,0,false,true));
                if drawable { ak_vk_graph_use(&mut graph,geometry,AkVkAccess(4,6,0,false,true)); }
                if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x80,0x20,0,false,true)); }
                for i in 0..len(&maps) { ak_vk_graph_use(&mut graph,maps[i],sampled); }
            }
        }

        let mut feedback: USize = skipped;
        if vt.active || sun.trace || post.lens_offset != 0 {
            feedback = ak_vk_graph_pass(&mut graph);
            if vt.active { ak_vk_graph_use(&mut graph,table,AkVkAccess(0x1000,0x800,0,false,true)); }
            if sun.trace { ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x1000,0x800,0,false,true)); }
            if post.lens_offset != 0 { ak_vk_graph_use(&mut graph,fx.meter,AkVkAccess(0x1000,0x800,6,false,true)); }
            ak_vk_graph_use(&mut graph,staging,AkVkAccess(0x1000,0x1000,0,true,false));
            ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,staging,AkVkAccess(0x4000,0x2000,0,false,true));
            if post.lens_offset != 0 { ak_vk_graph_use(&mut graph,fx.meter,sampled); }
        }
        let mut download: USize = USize(18446744073709551615);
        if present {
            ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,display,AkVkAccess(0x2000,0,1000001002,false,true));
        } else if targets.readback != ak_vk_null() {
            download = ak_vk_graph_pass(&mut graph);
            if ids != skipped && read_ids { ak_vk_graph_use(&mut graph,ids,AkVkAccess(0x1000,0x800,6,false,true)); }
            ak_vk_graph_use(&mut graph,display,AkVkAccess(0x1000,0x800,6,false,true));
            if !canvas { ak_vk_graph_use(&mut graph,lights,AkVkAccess(0x1000,0x800,0,false,true)); }
            ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x1000,0x1000,0,true,false));
            ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,readback,AkVkAccess(0x4000,0x2000,0,false,true));
        } else if ids != skipped {
            // The editor samples both attachments on the graphics queue.
            ak_vk_graph_pass(&mut graph);
            ak_vk_graph_use(&mut graph,display,sampled);
            ak_vk_graph_use(&mut graph,ids,sampled);
        }
        return AkVkDeferredGraph(field,bounce,ownership,ak_vk_graph_compile(&graph),fx,gi,upload,feedback,gather,volume,coverage,seed,hiz,cull,emit,shadow,opaque,lighting,transparent,tone,download,pick);
    }

    unsafe fn ak_vk_begin_target(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        framebuffer: OpaqueHandle, clear: Slice<VkClearValue>) -> Unit {
        let info: VkRenderPassBeginInfo = VkRenderPassBeginInfo(43,null<U8>(),target.pass_,framebuffer,
            VkRect2D(VkOffset2D(0,0),size),cast<U32>(len(clear)),data(clear));
        call_trusted(vkCmdBeginRenderPass,api.cmdBeginRenderPass,command,as_raw(borrowed_ptr(&info)),0);
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,target.pipeline);
    }

    unsafe fn ak_vk_seed_draw(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, library: &AkMeshLibrary, sets: &Buffer<OpaqueHandle>,
        camera: AkRasterCamera, instances: OpaqueHandle) -> Unit {
        let mut depth: F32 = 1.0;
        if camera.reversed_z { depth = 0.0; }
        let clear: Array<VkClearValue,1> = array<Array<VkClearValue,1>>(VkClearValue(array<Array<U32,4>>(bits(depth),0,0,0)));
        ak_vk_begin_target(api,cmd,target,size,target.framebuffer,slice(&clear,0,1));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,1,1,as_raw(borrowed_ptr(&instances)),0,null<U32>());
        let offset: U64 = 0;
        call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,cmd,0,1,as_raw(borrowed_ptr(&geometry)),as_raw(borrowed_ptr(&offset)));
        call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,cmd,geometry,plan.index_offset,plan.index_type);
        let mut constants: AkVkSurfacePush = zero<AkVkSurfacePush>();
        constants.projection = ak_vk_camera_projection(camera);
        let mut active: USize = len(sets);
        let mut i: USize = 0;
        while i < len(&scene.gpu.seeds) {
            let item: AkGpuSeed = scene.gpu.seeds[i];
            let end: USize = ak_gpu_seed_end(&scene.gpu.seeds,i);
            if item.slot != active {
                let set: OpaqueHandle = sets[item.slot];
                call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
                active = item.slot;
                let map: AkTextureMap = library.materials[active].texture;
                constants.transform = array<Array<F32,4>>(map.scale_u,map.scale_v,map.offset_u,map.offset_v);
            }
            constants.pages[0] = cast<U32>(item.slot);
            constants.base[3] = from_bits<F32>(cast<U32>(6224+i));
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,17,0,cast<U32>(size_of<AkVkSurfacePush>()),
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&constants)))));
            call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,cmd,item.range.count,cast<U32>(end-i),item.range.first,item.range.base,0);
            i = end;
        }
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
    }

    unsafe fn ak_vk_surface_draws(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, geometry: OpaqueHandle, staging: OpaqueHandle,
        plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>, sets: &Buffer<OpaqueHandle>, camera: AkRasterCamera,
        indirect: OpaqueHandle, limit: USize, counted: RawFnPtr, owners: Bool) -> Unit {
        if len(order) == 0 { return; }
        let offset: U64 = 0;
        call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,command,0,1,as_raw(borrowed_ptr(&geometry)),
            as_raw(borrowed_ptr(&offset)));
        call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,geometry,plan.index_offset,plan.index_type);
        let projection: Array<F32,4> = ak_vk_camera_projection(camera);
        let mut active: USize = len(sets);
        let layout: OpaqueHandle = target.layout;
        let mut stages: U32 = 17;
        if target.mesh_draw != zero<RawFnPtr>() { stages = stages | 128; }
        let mut using_land: Bool = false;
        let mut using_ribbon: Bool = false;
        for i in 0..len(order) {
            let draw: AkVkDraw = scene.draws[order[i]];
            let ribbon: Bool = ak_vk_streamed_ribbon(scene,draw);
            if ribbon != using_ribbon {
                let mut source: OpaqueHandle = geometry;
                let mut vertex_at: U64 = 0;
                let mut index_at: U64 = plan.index_offset;
                let mut kind: U32 = plan.index_type;
                if ribbon { source = staging; vertex_at = plan.ribbon_start; index_at = plan.ribbon_indices; kind = 1; }
                call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,command,0,1,as_raw(borrowed_ptr(&source)),as_raw(borrowed_ptr(&vertex_at)));
                call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,source,index_at,kind);
                using_ribbon = ribbon;
            }
            let list: USize = draw.gpu.visible;
            let map: AkTextureMap = draw.material.texture;
            let slot: USize = draw.slot;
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
            if surface.particle {
                halo = 2.0;
                if map.index != 0 { halo = 3.0; }
                if draw.material.effect >= 2 { halo = 4.0; }
            }
            let maps: AkPbrMaps = draw.material.maps;
            let mut mask: U32 = 0;
            for j in 0..4 {
                if maps.images[j] != 0 { mask = mask | (U32(1) << cast<U32>(j)); }
            }
            if ak_vk_land_detail(draw.material) {
                mask = mask | 16;
                if maps.images[2] != 0 { mask = mask | 32; }
            }
            if draw.material.terrain { mask = mask | 64; }
            let mut material: AkVkSurfacePush = AkVkSurfacePush(projection,array<Array<F32,4>>(tint.x,tint.y,tint.z,from_bits<F32>(cast<U32>(list))),
                array<Array<F32,4>>(map.scale_u,map.scale_v,map.offset_u,map.offset_v),
                array<Array<F32,4>>(surface.roughness,surface.metallic,surface.opacity,halo),
                array<Array<F32,4>>(surface.emission.x,surface.emission.y,surface.emission.z,cast<F32>(draw.material.effect)),
                array<Array<F32,4>>(maps.normal_scale,maps.occlusion,cast<F32>(mask),from_bits<F32>(draw.material.shader)),
                array<Array<U32,4>>(cast<U32>(slot),0,0,0));
            if order[i] < len(&scene.direct_ids) { material.pages[1] = scene.direct_ids[order[i]]; }
            let land: Bool = target.land != ak_vk_null() && ak_vk_opaque_land(draw);
            if land != using_land {
                let mut pipeline: OpaqueHandle = target.pipeline;
                if land { pipeline = target.land; }
                call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,pipeline);
                using_land = land;
            }
            if !land && owners && ak_vk_ownership_candidate(scene,order[i]) { material.pages[3] = cast<U32>(order[i]+1); }
            let meadow: Bool = draw.gpu.mesh_commands != 0 && target.meadow != ak_vk_null() && draw.gpu.commands <= limit;
            if meadow { material.pages[2] = draw.gpu.casters; }
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,layout,stages,0,cast<U32>(size_of<AkVkSurfacePush>()),
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&material)))));
            if meadow {
                let offset_: U64 = 16+cast<U64>(len(&scene.lights))*64+cast<U64>(draw.gpu.mesh_commands)*4;
                call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,target.meadow);
                call_trusted(vkCmdDrawMeshTasksIndirectEXT,target.mesh_draw,command,indirect,offset_,cast<U32>(draw.gpu.commands),12);
                call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,command,0,target.pipeline);
            } else if surface.particle && list != 0 {
                call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,command,draw.count,cast<U32>(draw.gpu.source),draw.first,draw.base,0);
            } else if draw.gpu.command != 0 {
                let offset_: U64 = 16+cast<U64>(len(&scene.lights))*64+cast<U64>(draw.gpu.command)*4;
                if counted != zero<RawFnPtr>() && draw.gpu.count_slot != 0 && draw.gpu.commands <= limit {
                    let count_at: U64 = 16+cast<U64>(len(&scene.lights))*64+cast<U64>(draw.gpu.count_slot)*4;
                    call_trusted(vkCmdDrawIndexedIndirectCountKHR,counted,command,indirect,offset_,indirect,count_at,
                        cast<U32>(draw.gpu.commands),20);
                    continue;
                }
                let mut first: USize = 0;
                while first < draw.gpu.commands {
                    let mut n: USize = draw.gpu.commands-first;
                    if n > limit { n = limit; }
                    if first != 0 && limit == 1 {
                        material.base[3] = from_bits<F32>(cast<U32>(list+first*cast<USize>(draw.gpu.casters)));
                        call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,layout,stages,0,cast<U32>(size_of<AkVkSurfacePush>()),
                            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&material)))));
                    }
                    call_trusted(vkCmdDrawIndexedIndirect,api.cmdDrawIndexedIndirect,command,indirect,offset_+cast<U64>(first)*20,cast<U32>(n),20);
                    first = first+n;
                }
            } else { call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,command,draw.count,1,draw.first,draw.base,0); }
        }
    }

    fn ak_shadow_rect(c: &AkSunCache, page: USize) -> VkRect2D {
        if page >= 896 {
            if page == 898 { return VkRect2D(VkOffset2D(0,cast<I32>(c.horizon_row)),VkExtent2D(1024,1024)); }
            return VkRect2D(VkOffset2D(1024,cast<I32>(c.horizon_row)+cast<I32>(page-896)*768),VkExtent2D(768,768));
        }
        if page >= 832 {
            let face: USize = page-832;
            let y: USize = cast<USize>(c.face_rows)+(face/8)*256;
            return VkRect2D(VkOffset2D(cast<I32>((face%8)*256),cast<I32>(y)),VkExtent2D(256,256));
        }
        let slot: USize = c.tiles[page].slot-1;
        return VkRect2D(VkOffset2D(cast<I32>((slot%16)*128),cast<I32>((slot/16)*128)),VkExtent2D(128,128));
    }

    unsafe fn ak_vk_shadow_draw(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, geometry: OpaqueHandle,
        plan: &AkVkUpload, scene: &AkVkScene, c: &AkSunCache, sets: &Buffer<OpaqueHandle>, instances: OpaqueHandle) -> Unit {
        let value: VkClearValue = VkClearValue(array<Array<U32,4>>(bits(F32(1.0)),0,0,0));
        let clear: VkClearAttachment = VkClearAttachment(2,0,value);
        let empty: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,cmd,target,c.extent,target.framebuffer,slice(&empty,0,0));
        if !c.initialized {
            let all: VkClearRect = VkClearRect(VkRect2D(VkOffset2D(0,0),c.extent),0,1);
            call_trusted(vkCmdClearAttachments,api.cmdClearAttachments,cmd,1,as_raw(borrowed_ptr(&clear)),1,as_raw(borrowed_ptr(&all)));
        } else if len(&c.dirty) != 0 {
            let mut rects: Buffer<VkClearRect> = buffer<VkClearRect>(len(&c.dirty));
            for i in 0..len(&c.dirty) {
                rects[i] = VkClearRect(ak_shadow_rect(c,cast<USize>(c.dirty[i])),0,1);
            }
            call_trusted(vkCmdClearAttachments,api.cmdClearAttachments,cmd,1,as_raw(borrowed_ptr(&clear)),cast<U32>(len(&rects)),data(&rects));
        }
        if len(&c.batches) == 0 {
            call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
            return;
        }
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,1,1,as_raw(borrowed_ptr(&instances)),0,null<U32>());
        let offset: U64 = 0;
        call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,cmd,0,1,as_raw(borrowed_ptr(&geometry)),as_raw(borrowed_ptr(&offset)));
        call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,cmd,geometry,plan.index_offset,plan.index_type);
        let mut active: USize = len(sets);
        let mut constants: AkVkSurfacePush = zero<AkVkSurfacePush>();
        for i in 0..len(&c.dirty) {
            let page: USize = cast<USize>(c.dirty[i]);
            let mut tile: AkSunTile = zero<AkSunTile>();
            if page >= 896 { tile = c.ridge[page-896]; }
            else { tile = c.tiles[page]; }
            if tile.begin == 0 { continue; }
            let rect: VkRect2D = ak_shadow_rect(c,page);
            let side: F32 = cast<F32>(rect.extent.width);
            let viewport: VkViewport = VkViewport(cast<F32>(rect.offset.x),cast<F32>(rect.offset.y),side,side,0.0,1.0);
            call_trusted(vkCmdSetViewport,api.cmdSetViewport,cmd,0,1,as_raw(borrowed_ptr(&viewport)));
            call_trusted(vkCmdSetScissor,api.cmdSetScissor,cmd,0,1,as_raw(borrowed_ptr(&rect)));
            let mut tolerance: F32 = 0.0;
            if page >= 896 {
                let at: USize = 880+(page-896)*4;
                constants.projection = array<Array<F32,4>>(from_bits<F32>(c.words[at]),from_bits<F32>(c.words[at+1]),
                    2.0*from_bits<F32>(c.words[at+3]),0.0);
            } else if page >= 832 {
                constants.projection = array<Array<F32,4>>(0.0,0.0,0.0,cast<F32>(page-831));
            } else {
                let level: USize = page/256;
                let grid: AkSunGrid = c.grid[level];
                tolerance = 1.5*grid.pitch/side;
                let x: F32 = cast<F32>(page%grid.side)+0.5;
                let y: F32 = cast<F32>((page%256)/grid.side)+0.5;
                constants.projection = array<Array<F32,4>>(from_bits<F32>(c.words[level*4])+x*grid.pitch,
                    from_bits<F32>(c.words[level*4+1])+y*grid.pitch,1.75/grid.pitch,0.0);
            }
            let mut cursor: USize = tile.begin;
            while cursor != 0 {
                let batch: AkSunBatch = c.batches[cursor-1];
                cursor = batch.next;
                constants.base[3] = from_bits<F32>(cast<U32>(batch.list));
                for j in batch.first..batch.first+batch.count {
                    let mut draw: AkVkDraw = zero<AkVkDraw>();
                    if page >= 896 { draw = scene.sun.ridge[j].draw; }
                    else { draw = ak_shadow_draw_at(scene,j); }
                    if active != draw.slot {
                        active = draw.slot;
                        let set: OpaqueHandle = sets[active];
                        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
                        let map: AkTextureMap = draw.material.texture;
                        constants.transform = array<Array<F32,4>>(map.scale_u,map.scale_v,map.offset_u,map.offset_v);
                        constants.pages[0] = cast<U32>(active);
                        constants.emission[3] = cast<F32>(draw.material.effect);
                    }
                    call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,17,0,cast<U32>(size_of<AkVkSurfacePush>()),
                        handle_ptr<U8>(handle(as_raw(borrowed_ptr(&constants)))));
                    let range: AkGpuRange = ak_shadow_lod(&scene.sun,draw,j,tolerance);
                    if j >= 2147483648 {
                        let entry: AkTerrainShadow = scene.sun.terrain[j-2147483648];
                        if entry.begin == entry.end {
                            call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,cmd,range.count,batch.instances,range.first,range.base,0);
                            continue;
                        }
                        let mut reach: F32 = 0.0;
                        if page < 832 { reach = 1.001/constants.projection[2]; }
                        let mut first: U32 = 0;
                        let mut count: U32 = 0;
                        for k in entry.begin..entry.end {
                            let block: AkTerrainShadowBlock = scene.sun.blocks[k];
                            if page < 832 && (abs(block.x-constants.projection[0]) > block.rx+reach ||
                                abs(block.y-constants.projection[1]) > block.ry+reach) { continue; }
                            if count != 0 && first+count != block.first {
                                call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,cmd,count,batch.instances,first,range.base,0);
                                count = 0;
                            }
                            if count == 0 { first = block.first; }
                            count = count+block.count;
                        }
                        if count != 0 { call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,cmd,count,batch.instances,first,range.base,0); }
                        continue;
                    }
                    call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,cmd,range.count,batch.instances,range.first,range.base,0);
                }
            }
        }
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
    }

    // RGBA16F can represent each key exactly. Skipping a candidate only
    // removes it from the prepass, never from the original material draw.
    fn ak_vk_ownership_candidate(scene: &AkVkScene, id: USize) -> Bool {
        if id >= 2048 || id >= len(&scene.draws) { return false; }
        let draw: AkVkDraw = scene.draws[id];
        let s: AkMaterialSurface = draw.material.surface;
        if s.particle || s.halo || ak_material_blends(s) || draw.material.effect != 0 || draw.gpu.mesh_commands != 0 { return false; }
        // These transforms are generated on the GPU after ownership selection.
        if scene.rubble_at != 0 && draw.gpu.command >= scene.rubble_at+32 && draw.gpu.command < scene.rubble_at+416 { return false; }
        if draw.gpu.visible != 0 {
            let at: USize = draw.gpu.source;
            if at >= len(&scene.gpu.words) || len(&scene.gpu.words)-at < 16 || scene.gpu.words[at+15] != 0 { return false; }
        }
        return true;
    }

    fn ak_vk_opaque_land(draw: AkVkDraw) -> Bool {
        let m: AkMeshMaterial = draw.material;
        return m.terrain && m.shader == 0 && m.effect == 0 && !m.surface.particle && !m.surface.halo &&
            draw.gpu.mesh_commands == 0 && m.maps.images[2] != 0 && ak_vk_land_detail(m);
    }

    fn ak_vk_ownership_list(scene: &AkVkScene, order: &AkVkDrawOrder) -> Buffer<USize> {
        return ak_vk_ownership_select(scene,order,false);
    }

    fn ak_vk_ownership_select(scene: &AkVkScene, order: &AkVkDrawOrder, land: Bool) -> Buffer<USize> {
        let mut list: Buffer<USize> = buffer<USize>(0);
        let mut expensive: USize = 0;
        // Skip allocations and the second raster on simple materials.
        for i in 0..len(&order.opaque) {
            let id: USize = order.opaque[i];
            if id >= 2048 || id >= len(&scene.draws) { continue; }
            if land && ak_vk_opaque_land(scene.draws[id]) { continue; }
            let m: AkMeshMaterial = scene.draws[id].material;
            let mut maps: USize = 0;
            for j in 0..4 { if m.maps.images[j] != 0 { maps = maps+1; } }
            if (m.shader != 0 || maps >= 2) && ak_vk_ownership_candidate(scene,id) { expensive = expensive+1; }
            if expensive >= 2 { break; }
        }
        if expensive >= 2 {
            for i in 0..len(&order.opaque) {
                let id: USize = order.opaque[i];
                if id >= 2048 || id >= len(&scene.draws) { continue; }
                if land && ak_vk_opaque_land(scene.draws[id]) { continue; }
                if ak_vk_ownership_candidate(scene,id) { push(&mut list,id); }
            }
        }
        return move list;
    }

    unsafe fn ak_vk_ownership_target(api: &AkVkApi, frame: &AkVkFrame, target: &mut AkVkRenderTarget,
        size: VkExtent2D, images: &AkVkDeferredImages, format: U32, reversed: Bool, instances: OpaqueHandle,
        vertex: OpaqueHandle, virtual_: Bool) -> AkVkStatus {
        let attachments: Array<VkAttachmentDescription,2> = array<Array<VkAttachmentDescription,2>>(
            ak_vk_color_attachment(97),VkAttachmentDescription(0,format,1,1,1,2,1,3,3));
        let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(resource_get(&images.hdr).view,resource_get(&images.depth).view);
        let mut status: AkVkStatus = ak_vk_target_pass(api,frame.logical,size,slice(&attachments,0,2),slice(&views,0,2),1,3,
            &mut target.pass_,&mut target.framebuffer);
        if status.result != 0 { return status; }
        let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(frame.set_layout,instances);
        status = ak_vk_pipeline_layout(api,frame.logical,slice(&sets,0,2),17,cast<U32>(size_of<AkVkSurfacePush>()),&mut target.layout);
        if status.result != 0 { return status; }
        if virtual_ {
            let code: Array<U32,1892> = ak_vk_ownership_vt_shader();
            status = ak_vk_shader_module(api,frame.logical,slice(&code,0,len(&code)),&mut target.fragment);
        } else {
            let code: Array<U32,489> = ak_vk_ownership_shader();
            status = ak_vk_shader_module(api,frame.logical,slice(&code,0,len(&code)),&mut target.fragment);
        }
        if status.result != 0 { return status; }
        // Reuse the exact compiled stage (including picking and FSR jitter).
        // The G-buffer remains its only owner.
        let info: AkVkGraphicsInfo = AkVkGraphicsInfo(size,target.pass_,target.layout,vertex,target.fragment,2,1,true,true,false,reversed);
        return ak_vk_graphics_pipeline(api,target.logical,target.pipeline_cache,info,&mut target.pipeline);
    }

    unsafe fn ak_vk_gbuffer_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>,
        sets: &Buffer<OpaqueHandle>, camera: AkRasterCamera, instances: OpaqueHandle, indirect: OpaqueHandle, limit: USize,
        ids: Bool, counted: RawFnPtr, owners: Bool) -> Unit {
        let mut depth: F32 = 1.0;
        if camera.reversed_z { depth = 0.0; }
        let mut clear: Array<VkClearValue,5> = zero<Array<VkClearValue,5>>();
        let mut slot: USize = 3;
        if ids { slot = 4; }
        clear[slot] = VkClearValue(array<Array<U32,4>>(bits(depth),0,0,0));
        ak_vk_begin_target(api,command,target,size,target.framebuffer,slice(&clear,0,slot+1));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,1,1,
            as_raw(borrowed_ptr(&instances)),0,null<U32>());
        ak_vk_surface_draws(api,command,target,geometry,ak_vk_null(),plan,scene,order,sets,camera,indirect,limit,counted,owners);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    unsafe fn ak_vk_pick_draw(api: &AkVkApi, cmd: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, staging: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, order: &AkVkDrawOrder,
        sets: &Buffer<OpaqueHandle>, camera: AkRasterCamera, instances: OpaqueHandle, indirect: OpaqueHandle, limit: USize) -> Unit {
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,cmd,target,size,target.framebuffer,slice(&clear,0,0));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,1,1,as_raw(borrowed_ptr(&instances)),0,null<U32>());
        ak_vk_surface_draws(api,cmd,target,geometry,staging,plan,scene,slice(&order.transparent,0,len(&order.transparent)),sets,camera,indirect,limit,zero<RawFnPtr>(),false);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
    }

    unsafe fn ak_vk_transparent_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        geometry: OpaqueHandle, staging: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene, order: Slice<USize>, sets: &Buffer<OpaqueHandle>,
        lighting: OpaqueHandle, camera: AkRasterCamera) -> Unit {
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,command,target,size,target.framebuffer,slice(&clear,0,0));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,1,1,
            as_raw(borrowed_ptr(&lighting)),0,null<U32>());
        ak_vk_surface_draws(api,command,target,geometry,staging,plan,scene,order,sets,camera,ak_vk_null(),1,zero<RawFnPtr>(),false);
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

    unsafe fn ak_vk_sprite_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        framebuffer: OpaqueHandle, format: U32, geometry: OpaqueHandle, plan: &AkVkUpload, scene: &AkVkScene,
        sets: &Buffer<OpaqueHandle>, library: &AkMeshLibrary) -> Unit {
        let mut unorm: U32 = 0;
        let mut background: AkVec3 = AkVec3(library.linear[22],library.linear[28],library.linear[32]);
        if format == 37 || format == 44 {
            unorm = 1;
            background = AkVec3(22.0/255.0,28.0/255.0,32.0/255.0);
        }
        let clear: Array<VkClearValue,1> = array<Array<VkClearValue,1>>(
            VkClearValue(array<Array<U32,4>>(bits(background.x),bits(background.y),bits(background.z),bits(F32(1.0)))));
        ak_vk_begin_target(api,command,target,size,framebuffer,slice(&clear,0,1));
        if len(&scene.draws) != 0 {
            let offset: U64 = 0;
            call_trusted(vkCmdBindVertexBuffers,api.cmdBindVertexBuffers,command,0,1,as_raw(borrowed_ptr(&geometry)),
                as_raw(borrowed_ptr(&offset)));
            call_trusted(vkCmdBindIndexBuffer,api.cmdBindIndexBuffer,command,geometry,plan.index_offset,plan.index_type);
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,target.layout,16,0,4,
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(&unorm)))));
            for i in 0..len(&scene.draws) {
                let draw: AkVkDraw = scene.draws[i];
                let set: OpaqueHandle = sets[draw.material.texture.index*2+1];
                call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),
                    0,null<U32>());
                call_trusted(vkCmdDrawIndexed,api.cmdDrawIndexed,command,draw.count,1,draw.first,draw.base,0);
            }
        }
    }

    unsafe fn ak_vk_screen_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        framebuffer: OpaqueHandle, set: OpaqueHandle, camera: &AkVkViewPush, lighting: Bool) -> Unit {
        let clear: Array<VkClearValue,1> = zero<Array<VkClearValue,1>>();
        ak_vk_begin_target(api,command,target,size,framebuffer,slice(&clear,0,1));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        if lighting {
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,target.layout,16,0,cast<U32>(size_of<AkVkViewPush>()),
                handle_ptr<U8>(handle(as_raw(borrowed_ptr(camera)))));
        }
        call_trusted(vkCmdDraw,api.cmdDraw,command,3,1,0,0);
        call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,command);
    }

    unsafe fn ak_vk_deferred_finish(frame: &mut AkVkDeferredFrame) -> Unit guarantees(NoUnwind) {
        if frame.pending {
            let fence: OpaqueHandle = resource_get(&frame.commands).fence;
            let status: I32 = call_trusted(vkWaitForFences,frame.arena.wait,frame.device,1,
                as_raw(borrowed_ptr(&fence)),1,U64(18446744073709551615));
            if status != 0 { call_trusted(vkDeviceWaitIdle,frame.wait_idle,frame.device); }
        }
        ak_vk_unmap(&mut frame.arena.mapping);
        ak_vk_unmap(&mut frame.read_map);
    }

    unsafe fn ak_vk_deferred_owner(api: &AkVkApi, device: &AkVkDevice, size: VkExtent2D, reversed: Bool, present_format: U32) ->
        Resource<AkVkDeferredFrame,ak_vk_deferred_finish> {
        return resource(AkVkDeferredFrame(
            ak_ray_owner(api,device),ak_rtgi_owner(api,device),
            AkVkProbes(ak_vk_memory_owner(api,device),ak_vk_target_owner(api,device),0,zero<AkProbeCache>()),
            ak_vk_target_owner(api,device),zero<AkSunCache>(),ak_vk_target_owner(api,device),zero<AkVkTiles>(),zero<AkVkImageCache>(),zero<AkVkQuality>(),0,ak_vk_memory_owner(api,device),
            buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>(0),zero<AkPerfDraw>(),buffer<AkVkUi>(0),
            AkVkDeferredImages(ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),
                ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device)),
            AkVkPick(ak_vk_memory_owner(api,device),ak_vk_target_owner(api,device),false,false),
            ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),ak_vk_memory_owner(api,device),
            ak_vk_mapping(api,device.logical,ak_vk_null()),ak_vk_memory_owner(api,device),
            buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>(0),ak_vk_light_descriptor_owner(api,device.logical),
            ak_vk_batch_owner(api,device),ak_vk_frame_owner(api,device),ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),
            ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),
            ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),
            ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),0,0,0,
            ak_vk_target_owner(api,device),ak_vk_memory_owner(api,device),zero<AkVkRubbleHistory>(),
            ak_vk_target_owner(api,device),ak_vk_target_owner(api,device),zero<AkVkPostState>(),
            AkVkAkari(ak_vk_memory_owner(api,device),buffer<Resource<AkVkRenderTarget,ak_vk_target_destroy>>(0),
                zero<VkExtent2D>(),0,zero<AkAkariVolume>(),zero<AkAkariHistory>()),buffer<OpaqueHandle>(0),buffer<AkVkMaterialView>(0),
            size,present_format,false,reversed,false,false,0,ak_vk_upload_arena(api,device.logical),0,zero<AkVkMeshCache>(),false,zero<AkVkPacketCache>(),0,0,device.logical,device.wait_idle));
    }

    unsafe fn ak_vk_post_layer(api: &AkVkApi, device: &AkVkDevice, post: &mut AkVkPostState, size: VkExtent2D,
        kind: USize, layout: OpaqueHandle, extra: OpaqueHandle, shader: Slice<U32>) -> AkVkStatus {
        let mut image: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut target: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let mut usage: U32 = 0x14;
        if kind == 6 && post.report_lens { usage = 0x15; }
        let created: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut image),extent,97,1,usage,1);
        if created.result != 0 { return created; }
        let ready: AkVkStatus = ak_vk_screen_program(api,resource_get_mut(&mut target),size,97,resource_get(&image).view,
            layout,extra,shader,cast<U32>(size_of<AkVkPostPush>()));
        if ready.result != 0 { return ready; }
        push(&mut post.passes,AkVkPostPass(move image,move target,size,kind,ak_vk_null()));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_fsr_prepare(api: &AkVkApi, device: &AkVkDevice, post: &mut AkVkPostState,
        size: VkExtent2D, reversed: Bool) -> Bool {
        if !device.fsr {
            os_console(utf8_bytes("AMD FSR: Vulkan device features unavailable, using native resolution\n"),true);
            return false;
        }
        let mut ctx: Resource<AkFsrContext,ak_fsr_destroy> = resource(zero<AkFsrContext>());
        let status: AkVkStatus = ak_fsr_create(api,device,resource_get_mut(&mut ctx),size,post.output,reversed);
        if status.result != 0 { return false; }
        push(&mut post.fsr,move ctx);
        return true;
    }

    unsafe fn ak_vk_fsr_targets(api: &AkVkApi, device: &AkVkDevice, post: &mut AkVkPostState, size: VkExtent2D,
        layout: OpaqueHandle, extra: OpaqueHandle) -> AkVkStatus {
        let mut motion: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut depth: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut mask: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut out: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let display: VkExtent3D = VkExtent3D(post.output.width,post.output.height,1);
        let mut status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut motion),extent,83,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut depth),extent,100,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut mask),extent,9,1,0x14,1);
        if status.result != 0 { return status; }
        status = ak_vk_image(api,device,resource_get_mut(&mut out),display,97,1,0xC,1);
        if status.result != 0 { return status; }
        let mut owner: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        {
            let target: &mut AkVkRenderTarget = resource_get_mut(&mut owner);
            let attachments: Array<VkAttachmentDescription,3> = array<Array<VkAttachmentDescription,3>>(
                ak_vk_color_attachment(83),ak_vk_color_attachment(100),ak_vk_color_attachment(9));
            let views: Array<OpaqueHandle,3> = array<Array<OpaqueHandle,3>>(
                resource_get(&motion).view,resource_get(&depth).view,resource_get(&mask).view);
            status = ak_vk_target_pass(api,target.logical,size,slice(&attachments,0,3),slice(&views,0,3),3,0,
                &mut target.pass_,&mut target.framebuffer);
            if status.result != 0 { return status; }
            let vertex: Array<U32,273> = ak_vk_screen_vertex_shader();
            let vectors: Array<U32,3154> = ak_vk_film_fsr_shader();
            let sets: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(layout,extra);
            status = ak_vk_target_program(api,target,slice(&sets,0,2),slice(&vertex,0,len(&vertex)),slice(&vectors,0,len(&vectors)),
                AkVkProgram(size,3,0,false,false,false,false,16,cast<U32>(size_of<AkVkPostPush>())));
            if status.result != 0 { return status; }
        }
        let empty: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        push(&mut post.inputs,move depth);
        push(&mut post.inputs,move mask);
        push(&mut post.passes,AkVkPostPass(move motion,move owner,size,16,ak_vk_null()));
        push(&mut post.passes,AkVkPostPass(move out,move empty,post.output,5,ak_vk_null()));
        return ak_vk_ok();
    }

    unsafe fn ak_vk_fsr_record(post: &mut AkVkPostState, cmd: OpaqueHandle, hdr: OpaqueHandle,
        camera: AkRasterCamera, index: USize) -> AkVkStatus {
        let mut source: OpaqueHandle = hdr;
        if post.settings.values[11] > 0.0 {
            for i in 0..len(&post.passes) {
                if post.passes[i].kind == 4 { source = resource_get(&post.passes[i].image).image; }
            }
        }
        let depth: OpaqueHandle = resource_get(&post.inputs[0]).image;
        let motion: OpaqueHandle = resource_get(&post.passes[index-1].image).image;
        let mask: OpaqueHandle = resource_get(&post.inputs[1]).image;
        let output: OpaqueHandle = resource_get(&post.passes[index].image).image;
        let x: F32 = ak_vk_fsr_jitter(&*post,2);
        let y: F32 = ak_vk_fsr_jitter(&*post,3);
        let mut dt: F32 = post.clock.dt;
        if dt <= 0.0 { dt = 1.0/60.0; }
        return ak_fsr_dispatch(resource_get_mut(&mut post.fsr[0]),cmd,source,depth,motion,mask,output,
            x,y,dt,!post.clock.valid,camera,post.settings.film[13]);
    }

    unsafe fn ak_vk_post_targets(api: &AkVkApi, device: &AkVkDevice, post: &mut AkVkPostState, internal: VkExtent2D,
        layout: OpaqueHandle, extra: OpaqueHandle) -> AkVkStatus {
        let mut size: VkExtent2D = internal;
        let active: Bool = ak_film_active(post.settings);
        if active || post.prewarm {
            let mut status: AkVkStatus = ak_vk_ok();
            if (post.prewarm || post.settings.values[11] > 0.0) && !ak_vk_post_has(&*post,4) {
                if device.rt.enabled {
                    let ssr: Array<U32,11474> = ak_vk_ray_film_shader();
                    status = ak_vk_post_layer(api,device,post,size,4,layout,extra,slice(&ssr,0,len(&ssr)));
                } else {
                    let ssr: Array<U32,11362> = ak_vk_film_ssr_shader();
                    status = ak_vk_post_layer(api,device,post,size,4,layout,extra,slice(&ssr,0,len(&ssr)));
                }
                if status.result != 0 { return status; }
            }
            if active && ak_fsr_mode(post.settings) != 0 && len(&post.fsr) != 0 {
                if !ak_vk_post_has(&*post,5) {
                    status = ak_vk_fsr_targets(api,device,post,size,layout,extra);
                    if status.result != 0 { return status; }
                }
                size = post.output;
            }
            if active && ak_film_metered(post.settings) && !ak_vk_post_has(&*post,6) {
                let meter: Array<U32,3139> = ak_vk_film_meter_shader();
                for i in 0..2 {
                    status = ak_vk_post_layer(api,device,post,VkExtent2D(1,1),6,layout,extra,slice(&meter,0,len(&meter)));
                    if status.result != 0 { return status; }
                }
            }
            if active && ak_film_dof(post.settings) && !ak_vk_post_has(&*post,8) {
                let half: VkExtent2D = VkExtent2D((size.width+1)/2,(size.height+1)/2);
                let seed: Array<U32,2215> = ak_vk_film_seed_shader();
                for i in 8..10 {
                    status = ak_vk_post_layer(api,device,post,half,i,layout,extra,slice(&seed,0,len(&seed)));
                    if status.result != 0 { return status; }
                }
                let tiles: VkExtent2D = VkExtent2D((half.width+7)/8,(half.height+7)/8);
                let support: Array<U32,704> = ak_vk_film_support_shader();
                status = ak_vk_post_layer(api,device,post,tiles,15,layout,extra,slice(&support,0,len(&support)));
                if status.result != 0 { return status; }
                let bokeh: Array<U32,2965> = ak_vk_film_bokeh_shader();
                for i in 10..12 {
                    status = ak_vk_post_layer(api,device,post,half,i,layout,extra,slice(&bokeh,0,len(&bokeh)));
                    if status.result != 0 { return status; }
                }
            }
            if active && ak_film_lens(post.settings) && !ak_vk_post_has(&*post,7) {
                let lens: Array<U32,5007> = ak_vk_film_lens_shader();
                status = ak_vk_post_layer(api,device,post,size,7,layout,extra,slice(&lens,0,len(&lens)));
                if status.result != 0 { return status; }
            }
            if active && ak_film_scatter(post.settings) && !ak_vk_post_has(&*post,12) {
                let quarter: VkExtent2D = VkExtent2D((size.width+3)/4,(size.height+3)/4);
                let shine: Array<U32,1245> = ak_vk_film_shine_shader();
                status = ak_vk_post_layer(api,device,post,quarter,12,layout,extra,slice(&shine,0,len(&shine)));
                if status.result != 0 { return status; }
                let glare: Array<U32,2718> = ak_vk_film_glare_shader();
                status = ak_vk_post_layer(api,device,post,quarter,13,layout,extra,slice(&glare,0,len(&glare)));
                if status.result != 0 { return status; }
                let compose: Array<U32,879> = ak_vk_film_compose_shader();
                status = ak_vk_post_layer(api,device,post,size,14,layout,extra,slice(&compose,0,len(&compose)));
                if status.result != 0 { return status; }
            }
        }
        let bloom: AkVkStatus = ak_vk_post_bloom(api,device,post,size,layout);
        if bloom.result == 0 { ak_vk_post_select(post); }
        return bloom;
    }

    unsafe fn ak_vk_post_bloom(api: &AkVkApi, device: &AkVkDevice, post: &mut AkVkPostState, size: VkExtent2D,
        layout: OpaqueHandle) -> AkVkStatus {
        if post.settings.enabled && post.settings.values[2] > 0.0 && !ak_vk_post_has(&*post,0) {
            let bloom: Array<U32,2302> = ak_vk_bloom_shader();
            let mut extent: VkExtent2D = size;
            for i in 0..4 {
                extent = VkExtent2D((extent.width+1)/2,(extent.height+1)/2);
                let result: AkVkStatus = ak_vk_post_layer(api,device,post,extent,i,layout,ak_vk_null(),slice(&bloom,0,len(&bloom)));
                if result.result != 0 { return result; }
            }
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_post_draw(api: &AkVkApi, command: OpaqueHandle, target: &AkVkRenderTarget, size: VkExtent2D,
        framebuffer: OpaqueHandle, set: OpaqueHandle, extra: OpaqueHandle, params: AkVkPostPush) -> Unit {
        let clear: Array<VkClearValue,3> = zero<Array<VkClearValue,3>>();
        let mut count: USize = 1;
        if params.size[2] == 16.0 { count = 3; }
        ak_vk_begin_target(api,command,target,size,framebuffer,slice(&clear,0,count));
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,0,1,as_raw(borrowed_ptr(&set)),0,null<U32>());
        if extra != ak_vk_null() {
            call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,command,0,target.layout,1,1,as_raw(borrowed_ptr(&extra)),0,null<U32>());
        }
        call_trusted(vkCmdPushConstants,api.cmdPushConstants,command,target.layout,16,0,cast<U32>(size_of<AkVkPostPush>()),
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&params)))));
        call_trusted(vkCmdDraw,api.cmdDraw,command,3,1,0,0);
    }

    unsafe fn ak_vk_deferred_setup(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary) -> AkVkStatus {
        let status: AkVkStatus = ak_vk_deferred_prepare(api,device,state,library,false);
        if status.result != 0 { return status; }
        return ak_vk_deferred_descriptors(api,state,library);
    }

    // The editor can compile targets against a texture layout snapshot. Bind the
    // current scene's images and descriptors only after joining the worker.
    unsafe fn ak_vk_deferred_prepare(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary, defer_images: Bool) -> AkVkStatus {
        state.post.output = state.size;
        state.rt.active = !state.canvas && device.rt.enabled && library.policy.rays != 0;
        state.post.ray_film = state.rt.active && (library.policy.rays & 2) != 0;
        if state.vt.slots == 0 { state.vt.slots = 1; }
        if !state.canvas { state.quality.target = library.policy.target_ns; }
        if !state.canvas && ak_film_active(state.post.settings) {
            let internal: VkExtent2D = ak_vk_film_extent(state.size,ak_vk_render_scale(state.post.settings));
            if ak_fsr_mode(state.post.settings) == 0 || ak_vk_fsr_prepare(api,device,&mut state.post,internal,state.reversed) {
                state.size = internal;
            }
        }
        return ak_vk_deferred_targets_mode(api,device,state,library,defer_images);
    }

    unsafe fn ak_vk_deferred_targets(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary) -> AkVkStatus {
        return ak_vk_deferred_targets_mode(api,device,state,library,false);
    }

    unsafe fn ak_vk_deferred_targets_mode(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary, defer_images: Bool) -> AkVkStatus {
        let size: VkExtent2D = state.size;
        let output: VkExtent2D = state.post.output;
        let extent: VkExtent3D = VkExtent3D(size.width,size.height,1);
        let frame: &mut AkVkFrame = resource_get_mut(&mut state.commands);
        let bindings: &mut AkVkLightDescriptors = resource_get_mut(&mut state.descriptors);
        let capture: Bool = state.present_format == 0;
        let mut status: AkVkStatus = ak_vk_ok();
        if !state.canvas {
            state.sun.extent = ak_shadow_size(library.policy);
            if state.rt.active && (library.policy.rays & 1) != 0 { state.sun.extent = VkExtent2D(1,1); }
            let mut display_usage: U32 = 0;
            if capture { display_usage = 0x15; }
            if state.pick.preview { display_usage = 0x14; }
            status = ak_vk_deferred_images(api,device,&mut state.images,extent,output,display_usage,state.sun.extent);
        }
        else if capture { status = ak_vk_image(api,device,resource_get_mut(&mut state.images.display),extent,43,1,0x11,1); }
        if status.result != 0 { return status; }
        if capture && !state.pick.preview {
            let mut bytes: U64 = cast<U64>(output.width)*cast<U64>(output.height)*4+104;
            if state.pick.enabled { bytes = bytes+cast<U64>(size.width)*cast<U64>(size.height)*4; }
            status = ak_vk_buffer(api,device,resource_get_mut(&mut state.readback),bytes,2,true);
            if status.result != 0 { return status; }
            state.read_map.memory = resource_get(&state.readback).memory;
            status = ak_vk_map(api,&mut state.read_map);
            if status.result != 0 { return status; }
        }
        if defer_images {
            state.vt.active = ak_vt_device_wanted(library,state.canvas,device,state.vt.slots);
        } else {
            let slots: USize = state.vt.slots;
            status = ak_vt_open(api,device,library,&mut state.vt,&mut state.table,&mut state.textures,state.canvas,slots,&mut state.cache,1);
            if status.result != 0 { return status; }
        }
        status = ak_vk_create_commands(api,device,frame);
        if status.result != 0 { return status; }
        if state.canvas { status = ak_vk_material_layout(api,frame); }
        else {
            let mut maps: Array<VkDescriptorSetLayoutBinding,6> = zero<Array<VkDescriptorSetLayoutBinding,6>>();
            for i in 0..5 { maps[i] = VkDescriptorSetLayoutBinding(cast<U32>(i),1,1,16,null<OpaqueHandle>()); }
            let mut count: USize = 5;
            if state.vt.active {
                maps[5] = VkDescriptorSetLayoutBinding(5,7,1,16,null<OpaqueHandle>());
                count = 6;
            }
            status = ak_vk_set_layout(api,frame.logical,slice(&maps,0,count),&mut frame.set_layout);
        }
        if status.result != 0 { return status; }
        if state.canvas {
            let mut format: U32 = state.present_format;
            if capture { format = 43; }
            return ak_vk_sprite_target(api,resource_get_mut(&mut state.tone),size,format,
                resource_get(&state.images.display).view,frame.set_layout);
        }
        // During asynchronous viewport setup reserve AKARI, SSR and optional film targets
        // only within a small fraction of the device-local heap. A runtime
        // player, or a smaller adapter, still allocates effects on demand.
        state.post.editor = state.pick.enabled;
        let mut gi: Bool = ak_akari_enabled(state.post.settings);
        if state.post.editor {
            let heap: U64 = ak_vt_budget(&device.memory,library.policy,1).heap;
            let stride: U32 = cast<U32>(ak_akari_stride(cast<USize>(size.width),cast<USize>(size.height)));
            let bytes: U64 = cast<U64>((size.width+stride-1)/stride)*cast<U64>((size.height+stride-1)/stride)*224+331776;
            if bytes <= heap/64 && bytes <= cast<U64>(device.adapter.storage_range) { gi = true; }
            state.post.prewarm = state.pick.preview && cast<U64>(size.width)*cast<U64>(size.height)*24 <= heap/64;
        }
        let indirect: Bool = state.rt.active && (library.policy.rays & 4) != 0;
        status = ak_vk_light_layout_gi(api,bindings,gi,state.rt.active,indirect,device.adapter.mesh_draw != zero<RawFnPtr>());
        if status.result != 0 { return status; }
        let views: Array<OpaqueHandle,4> = ak_vk_gbuffer_views(&state.images);
        status = ak_vk_compute_create(api,resource_get_mut(&mut state.compute),bindings.layout,device.adapter.subgroups);
        if status.result != 0 { return status; }
        status = ak_vk_batch_prepare(api,device,&mut state.batch,bindings.layout,library.policy.visibility);
        if status.result != 0 { return status; }
        status = ak_vk_shadow_target(api,frame,resource_get_mut(&mut state.shadow),resource_get(&state.images.shadow).view,
            device.adapter.depth_format,bindings.layout,state.vt.active,state.sun.extent);
        if status.result != 0 { return status; }
        let rays: Bool = state.rt.active && library.policy.forward_plus && (library.policy.rays & 1) != 0;
        {
            let target: &mut AkVkRenderTarget = resource_get_mut(&mut state.gbuffer);
            target.mesh_draw = device.adapter.mesh_draw;
        }
        if state.pick.enabled {
            let mut usage: U32 = 0x11;
            if state.pick.preview { usage = 0x15; }
            status = ak_vk_image(api,device,resource_get_mut(&mut state.pick.image),extent,98,1,usage,1);
            if status.result != 0 { return status; }
            status = ak_vk_id_target(api,frame,resource_get_mut(&mut state.gbuffer),size,views,resource_get(&state.pick.image).view,
                device.adapter.depth_format,state.reversed,bindings.layout,state.vt.active,rays);
        } else {
            status = ak_vk_gbuffer_target(api,frame,resource_get_mut(&mut state.gbuffer),size,views,device.adapter.depth_format,
                state.reversed,bindings.layout,state.vt.active,rays);
        }
        if status.result != 0 { return status; }
        // The editor boot worker has only texture descriptors here. Only
        // create the optional pipeline when a direct atlas can be present.
        if !rays && !state.canvas {
            for i in 1..len(&library.textures) {
                if !library.textures[i].raw || !library.textures[i].options.single || library.textures[i].options.codec != 1 { continue; }
                let land: AkVkStatus = ak_vk_land_pipeline(api,resource_get_mut(&mut state.gbuffer),size,state.reversed,state.pick.enabled);
                if land.result == -4 { return land; }
                if land.result != 0 { os_console(utf8_bytes("AKENGINE: using general terrain pipeline\n"),true); }
                break;
            }
        }
        state.mesh_cache.mesh_grass = resource_get(&state.gbuffer).meadow != ak_vk_null();
        if gi {
            status = ak_vk_akari_setup(api,device,&mut state.akari,bindings.layout,size);
            if status.result != 0 { return status; }
        }
        if indirect {
            status = ak_rtgi_setup(api,device,&mut state.indirect,bindings.layout,size);
            if status.result != 0 { return status; }
            if gi {
                let fs: Array<U32,67217> = ak_vk_gi_akari_shader();
                status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                    slice(&fs,0,len(&fs)),cast<U32>(size_of<AkVkViewPush>()));
            } else {
                let fs: Array<U32,61675> = ak_vk_gi_resolve_shader();
                status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                    slice(&fs,0,len(&fs)),cast<U32>(size_of<AkVkViewPush>()));
            }
        } else if state.rt.active {
            if gi {
                let fs: Array<U32,65224> = ak_vk_ray_akari_shader();
                status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                    slice(&fs,0,len(&fs)),cast<U32>(size_of<AkVkViewPush>()));
            } else {
                let fs: Array<U32,59677> = ak_vk_ray_resolve_shader();
                status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                    slice(&fs,0,len(&fs)),cast<U32>(size_of<AkVkViewPush>()));
            }
        } else if gi {
            let deferred: Array<U32,46390> = ak_vk_akari_resolve_shader();
            status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                slice(&deferred,0,len(&deferred)),cast<U32>(size_of<AkVkViewPush>()));
        } else {
            let deferred: Array<U32,40800> = ak_vk_deferred_fragment_shader();
            status = ak_vk_screen_target(api,resource_get_mut(&mut state.lighting),size,97,resource_get(&state.images.hdr).view,bindings.layout,
                slice(&deferred,0,len(&deferred)),cast<U32>(size_of<AkVkViewPush>()));
        }
        if status.result != 0 { return status; }
        if state.pick.enabled { state.post.report_lens = true; }
        status = ak_vk_post_targets(api,device,&mut state.post,size,frame.set_layout,bindings.layout);
        if status.result != 0 { return status; }
        let mut output_format: U32 = state.present_format;
        if capture { output_format = 43; }
        if state.post.editor || ak_film_active(state.post.settings) {
            if output_format == 37 || output_format == 44 {
                let mapped: Array<U32,4036> = ak_vk_film_unorm_shader();
                return ak_vk_screen_program(api,resource_get_mut(&mut state.tone),output,output_format,
                    resource_get(&state.images.display).view,frame.set_layout,bindings.layout,slice(&mapped,0,len(&mapped)),cast<U32>(size_of<AkVkPostPush>()));
            }
            let mapped: Array<U32,3932> = ak_vk_film_tone_shader();
            return ak_vk_screen_program(api,resource_get_mut(&mut state.tone),output,output_format,
                resource_get(&state.images.display).view,frame.set_layout,bindings.layout,slice(&mapped,0,len(&mapped)),cast<U32>(size_of<AkVkPostPush>()));
        }
        if output_format == 37 || output_format == 44 {
            let mapped: Array<U32,1630> = ak_vk_unorm_shader();
            status = ak_vk_screen_target(api,resource_get_mut(&mut state.tone),size,output_format,
                resource_get(&state.images.display).view,frame.set_layout,slice(&mapped,0,len(&mapped)),cast<U32>(size_of<AkVkPostPush>()));
        } else {
            let mapped: Array<U32,1555> = ak_vk_tonemap_fragment_shader();
            status = ak_vk_screen_target(api,resource_get_mut(&mut state.tone),size,output_format,
                resource_get(&state.images.display).view,frame.set_layout,slice(&mapped,0,len(&mapped)),cast<U32>(size_of<AkVkPostPush>()));
        }
        return status;
    }

    unsafe fn ak_vk_refresh_materials(api: &AkVkApi, state: &mut AkVkDeferredFrame, library: &AkMeshLibrary,
        reuse: Bool) -> AkVkStatus {
        let frame: &AkVkFrame = resource_get(&state.commands);
        let count: USize = len(&library.materials);
        resize(&mut state.material_views,count*5);
        state.vt.stats.writes = 0;
        for i in 0..count {
            let m: AkMeshMaterial = library.materials[i];
            if state.vt.active && (!reuse || !state.vt.warm) {
                ak_vk_ssbo_descriptor(api,state.device,state.sets[i],5,resource_get(&state.table).buffer_,state.vt.stats.table);
            }
            for j in 0..5 {
                let mut index: USize = ak_vk_material_image(m,j);
                if state.vt.active {
                    if index >= len(&state.vt.maps) { return AkVkStatus(-1003,"Vulkan virtual map index"); }
                    index = state.vt.maps[index].physical;
                }
                if index >= len(&state.textures) { return AkVkStatus(-1003,"Vulkan material map index"); }
                let view: OpaqueHandle = resource_get(&state.textures[index]).view;
                let mut sampler: OpaqueHandle = frame.repeat_sampler;
                if ak_material_clamp(m,j) { sampler = frame.clamp_sampler; }
                if frame.fsr_repeat != ak_vk_null() {
                    sampler = frame.fsr_repeat;
                    if ak_material_clamp(m,j) { sampler = frame.fsr_clamp; }
                }
                let original: USize = ak_vk_material_image(m,j);
                if original < len(&library.textures) && library.textures[original].options.point {
                    sampler = frame.point_repeat_sampler;
                    if ak_material_clamp(m,j) { sampler = frame.point_clamp_sampler; }
                }
                let binding: USize = i*5+j;
                let old: AkVkMaterialView = state.material_views[binding];
                // A driver can recycle a just-freed image view handle. Require
                // a live cache entry or retained atlas as well as equality.
                let kept: Bool = (index < len(&state.vt.ready) && state.vt.ready[index] != 0) ||
                    (state.vt.warm && index >= len(&state.vt.ready));
                if reuse && kept && old.view == view && old.sampler == sampler { continue; }
                state.material_views[binding] = AkVkMaterialView(view,sampler);
                state.vt.stats.writes = state.vt.stats.writes+1;
                ak_vk_write_image_descriptor(api,frame.logical,state.sets[i],cast<U32>(j),sampler,view,5);
            }
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_deferred_descriptors(api: &AkVkApi, state: &mut AkVkDeferredFrame, library: &AkMeshLibrary) -> AkVkStatus {
        let allocated: AkVkStatus = ak_vk_deferred_alloc_sets(api,state,library);
        if allocated.result != 0 || state.canvas { return allocated; }
        let status: AkVkStatus = ak_vk_refresh_materials(api,state,library,false);
        if status.result != 0 { return status; }
        return ak_vk_deferred_screen_sets(api,state);
    }

    unsafe fn ak_vk_deferred_alloc_sets(api: &AkVkApi, state: &mut AkVkDeferredFrame, library: &AkMeshLibrary) -> AkVkStatus {
        let frame: &mut AkVkFrame = resource_get_mut(&mut state.commands);
        let mut count: USize = len(&library.materials);
        if state.canvas { count = len(&state.textures)*2; }
        else if count > 858993450 { return AkVkStatus(-1003,"Vulkan material descriptor count"); }
        let mut status: AkVkStatus = ak_vk_ok();
        if state.canvas { status = ak_vk_descriptor_pool(api,frame,cast<U32>(count),cast<U32>(count),0); }
        else {
            if len(&state.post.fsr) != 0 && frame.fsr_repeat == ak_vk_null() && !state.vt.active {
                // Recover material detail at display scale. Thin plant atlases already
                // bias coverage, so avoid another full negative mip at native size.
                let ratio: F32 = cast<F32>(state.size.width)/cast<F32>(state.post.output.width);
                let bias: F32 = ak_geo_max_scalar(-1.5,log2(ratio)-0.25);
                let repeat_: I32 = ak_vk_sampler_lod(api,frame.logical,false,1,bias,&mut frame.fsr_repeat);
                if repeat_ != 0 { return AkVkStatus(repeat_,"vkCreateSampler FSR repeat"); }
                let clamp_: I32 = ak_vk_sampler_lod(api,frame.logical,true,1,bias,&mut frame.fsr_clamp);
                if clamp_ != 0 { return AkVkStatus(clamp_,"vkCreateSampler FSR clamp"); }
            }
            let mut total: USize = count+2+len(&state.post.passes);
            if state.post.editor { total = count+2+len(&state.post.order); }
            let mut buffers: U32 = 2;
            if state.akari.bytes != 0 { buffers = 3; }
            if state.vt.active { buffers = buffers+cast<U32>(total-1); }
            if state.rt.active { buffers = buffers+1; }
            if state.indirect.stats.bytes != 0 { buffers = buffers+1; }
            status = ak_vk_descriptor_pool_ex(api,frame,cast<U32>(total),cast<U32>(total*5+1),buffers,state.rt.active);
        }
        if status.result != 0 { return status; }
        status = ak_vk_descriptor_sets(api,frame,&mut state.sets,count);
        if status.result != 0 { return status; }
        if state.canvas {
            for i in 0..len(&state.textures) {
                let view: OpaqueHandle = resource_get(&state.textures[i]).view;
                ak_vk_update_texture(api,frame,state.sets[i*2],view,false,i < len(&library.textures) && library.textures[i].options.point);
                ak_vk_update_texture(api,frame,state.sets[i*2+1],view,true,i < len(&library.textures) && library.textures[i].options.point);
            }
            return ak_vk_ok();
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_deferred_screen_sets(api: &AkVkApi, state: &mut AkVkDeferredFrame) -> AkVkStatus {
        let frame: &mut AkVkFrame = resource_get_mut(&mut state.commands);
        let bindings: &mut AkVkLightDescriptors = resource_get_mut(&mut state.descriptors);
        let views: Array<OpaqueHandle,4> = ak_vk_gbuffer_views(&state.images);
        let mut status: AkVkStatus = ak_vk_ok();
        status = ak_vk_set_screen_descriptors(api,frame,bindings,views,resource_get(&state.images.hdr).view);
        if status.result != 0 { return status; }
        if state.akari.bytes != 0 {
            ak_vk_ssbo_descriptor(api,state.device,bindings.lighting,6,resource_get(&state.akari.field).buffer_,state.akari.bytes);
        }
        if state.indirect.stats.bytes != 0 {
            ak_vk_ssbo_descriptor(api,state.device,bindings.lighting,10,resource_get(&state.indirect.field).buffer_,state.indirect.stats.bytes);
        }
        status = ak_vk_post_allocate(api,frame,&mut state.post);
        if status.result != 0 { return status; }
        ak_vk_write_image_descriptor(api,frame.logical,bindings.lighting,5,bindings.sampler,resource_get(&state.images.shadow).view,4);
        return ak_vk_ok();
    }

    unsafe fn ak_vk_drop_sets(state: &mut AkVkDeferredFrame) -> Unit {
        {
            let frame: &mut AkVkFrame = resource_get_mut(&mut state.commands);
            if frame.descriptors != ak_vk_null() {
                call_trusted(vkDestroyDescriptorPool,frame.drop_descriptorPool,frame.logical,frame.descriptors,null<U8>());
                frame.descriptors = ak_vk_null();
            }
        }
        state.light_range = 0;
        state.rt.bound = ak_vk_null();
    }

    // Called after retirement. The film chain owns its images independently
    // of the G-buffer, shadow atlas, acceleration structures and texture cache.
    unsafe fn ak_vk_deferred_post(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary, post: AkPost, reload: Bool) -> AkVkStatus {
        let old: AkPost = state.post.settings;
        let film: Bool = !ak_vk_film_compatible(old,post);
        state.post.ray_film = state.rt.active && (library.policy.rays & 2) != 0;
        if state.pending { return AkVkStatus(1,"Vulkan post update pending"); }
        if ak_akari_enabled(old) != ak_akari_enabled(post) {
            state.akari.history.frame = 0;
            state.post.clock.history.frame = 0;
        }
        let bloom: Bool = old.enabled && old.values[2] > 0.0;
        if !film && bloom == (post.enabled && post.values[2] > 0.0) { return ak_vk_ok(); }
        let frame: &AkVkFrame = resource_get(&state.commands);
        let extra: OpaqueHandle = resource_get(&state.descriptors).layout;
        state.post.settings = post;
        if film { state.post.clock.history.frame = 0; }
        let first: USize = len(&state.post.passes);
        let status: AkVkStatus = ak_vk_post_targets(api,device,&mut state.post,state.size,frame.set_layout,extra);
        if status.result != 0 || (reload && len(&state.sets) != len(&library.materials)) { return status; }
        // The viewport pool has one set per possible layer. Reuse all other
        // descriptors, including when switching back to a cached effect.
        for i in first..len(&state.post.passes) {
            let code: I32 = ak_vk_one_descriptor_set(api,frame,frame.set_layout,&mut state.post.passes[i].set);
            if code != 0 { return AkVkStatus(code,"vkAllocateDescriptorSets post update"); }
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_deferred_textures(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary) -> AkVkStatus {
        let mut cache: AkVkImageCache = ak_vk_cache_take(&mut state.cache);
        let status: AkVkStatus = ak_vk_deferred_textures_cached(api,device,state,library,&mut cache,1);
        state.cache = move cache;
        return status;
    }

    unsafe fn ak_vk_deferred_textures_cached(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        library: &AkMeshLibrary, cache: &mut AkVkImageCache, bit: U32) -> AkVkStatus {
        if state.pending { return AkVkStatus(1,"Vulkan texture upload pending"); }
        if len(&library.textures) > 2147483645 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let reuse: Bool = !state.canvas && resource_get(&state.commands).descriptors != ak_vk_null() &&
            len(&state.sets) == len(&library.materials);
        if !reuse { ak_vk_drop_sets(state); }
        let warm: Bool = state.resident && ak_vt_compatible(&state.vt,library,device.adapter.bc3);
        state.resident = false;
        state.rt.signature = 0;
        state.indirect.clock = zero<AkRtGiClock>();
        resize(&mut state.sun.saved,0);
        state.sun.ridge_valid = false;
        resize(&mut state.sun.face_keys,0);
        if warm {
            if !ak_vt_materials(&mut state.vt,library) { return AkVkStatus(-1003,"Vulkan virtual map index"); }
            state.vt.warm = true;
            ak_vt_invalidate(&mut state.vt,library);
            let bind: AkVkStatus = ak_vk_cache_bind(api,device,library,&mut state.vt,&mut state.textures,cache,bit);
            if bind.result != 0 { return bind; }
        } else {
            state.textures = buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>(0);
            let slots: USize = state.vt.slots;
            state.table = ak_vk_memory_owner(api,device);
            let status: AkVkStatus = ak_vt_open(api,device,library,&mut state.vt,&mut state.table,&mut state.textures,state.canvas,slots,cache,bit);
            if status.result != 0 { return status; }
        }
        if reuse { return ak_vk_refresh_materials(api,state,library,true); }
        return ak_vk_deferred_descriptors(api,state,library);
    }

    unsafe fn ak_vk_frame_reserve(api: &AkVkApi, device: &AkVkDevice, owner: &mut Resource<AkVkMemory,ak_vk_memory_destroy>,
        capacity: &mut U64, bytes: U64, usage: U32, host: Bool) -> AkVkStatus {
        if bytes <= *capacity { return ak_vk_ok(); }
        // Only add headroom on incremental growth. First allocations and
        // large jumps remain exact, and memory pressure can still fall back.
        if *capacity != 0 {
            let mut spare: U64 = *capacity/4;
            if spare < 4096 { spare = 4096; }
            if spare > 1048576 { spare = 1048576; }
            let target: U64 = saturating_add(*capacity,spare);
            if target > bytes {
                let mut larger: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
                let attempt: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut larger),target,usage,host);
                if attempt.result == 0 {
                    *owner = move larger;
                    *capacity = target;
                    return ak_vk_ok();
                }
                if attempt.result != -1 && attempt.result != -2 { return attempt; }
            }
        }
        let mut replacement: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let status: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut replacement),bytes,usage,host);
        if status.result != 0 { return status; }
        *owner = move replacement;
        *capacity = bytes;
        return ak_vk_ok();
    }

    fn ak_vk_profile_pass(graph: &AkVkDeferredGraph, id: USize, canvas: Bool, post: &AkVkPostState) -> USize {
        if id == graph.upload || id == graph.feedback { return 0; }
        if id == graph.coverage { return 30; }
        if id == graph.seed || id == graph.hiz { return 1; }
        if id == graph.cull || id == graph.emit { return 2; }
        if id == graph.shadow || id == graph.gather { return 3; }
        if id == graph.ownership || id == graph.opaque || id == graph.pick { return 4; }
        if id == graph.lighting { return 5; }
        if id == graph.volume { return 19; }
        for i in 0..6 { if graph.indirect.ids[i] == id+1 { return 17; } }
        for i in 0..4 { if graph.probes.ids[i] == id+1 { return 18; } }
        if id == graph.transparent { return 6; }
        if id == graph.tone { if canvas { return 11; } return 10; }
        if id == graph.download { return 12; }
        let akari: Array<USize,7> = array<Array<USize,7>>(26,7,7,7,27,28,29);
        for i in 0..7 { if graph.akari.ids[i] == id+1 { return akari[i]; } }
        for i in 0..len(&post.passes) {
            if graph.post.ids[i] != id+1 { continue; }
            let kind: USize = post.passes[i].kind;
            if kind < 4 { return 8; }
            if kind == 16 { return 21; }
            if kind <= 7 { return 16+kind; }
            if kind <= 11 || kind == 15 { return 24; }
            if kind <= 14 { return 25; }
            return 9;
        }
        return 13;
    }

    unsafe fn ak_vk_profile_memory(state: &AkVkDeferredFrame, scene: &AkVkScene, plan: &AkVkUpload, adapter: &AkVkAdapter) -> AkPerfMemory {
        let mut m: AkPerfMemory = zero<AkPerfMemory>();
        ak_vk_prof_scene(&mut m,scene,plan);
        m.visibility.path = state.batch.path;
        m.visibility.device_type = adapter.device_type;
        m.visibility.vendor_id = adapter.vendor_id;
        m.visibility.device_id = adapter.device_id;
        m.visibility.driver_version = adapter.driver_version;
        let mut feedback: U64 = 0;
        if state.post.lens_offset != 0 { feedback = 8; }
        if state.sun.trace { feedback = feedback+96; }
        if state.vt.active { feedback = feedback+U64(len(&state.vt.requests))*4; }
        m.visibility.readback_bytes = feedback;
        m.shadows = state.sun.stats;
        m.shadows.bytes = resource_get(&state.images.shadow).bytes;
        m.textures = state.vt.stats;
        m.textures.quality = state.quality.level;
        m.textures.average = state.quality.filtered;
        m.textures.target_ns = state.quality.target;
        m.upload = m.upload+cast<U64>(len(&state.sun.words))*4;
        if state.vt.active { m.upload = state.vt.data_offset+state.vt.stats.table+state.vt.stats.uploaded; }
        m.visibility.host_reused = 4*cast<U64>(scene.host_reused);
        if !state.canvas && state.packet_cache.saved <= m.upload {
            m.visibility.packet_saved = state.packet_cache.saved;
            m.visibility.instance_saved = state.packet_cache.instances;
            m.visibility.descriptor_saved = state.packet_cache.descriptors;
            m.upload = m.upload-state.packet_cache.saved;
        }
        m.upload = m.upload+state.rt.stats.upload;
        if scene.gpu.emits != 0 {
            if adapter.subgroups { m.visibility.wave = 1; }
            let mut limit: USize = cast<USize>(adapter.indirect_limit);
            if scene.gpu.single_draw || limit == 0 { limit = 1; }
            m.visibility.seeds = len(&scene.gpu.seeds);
            m.visibility.clusters = cast<USize>(scene.gpu.words[3109]);
            m.visibility.instances = cast<USize>(scene.gpu.words[3110]);
            m.visibility.indirect = scene.gpu.emits+scene.gpu.terrain_patches-scene.gpu.terrain_jobs;
            m.visibility.patches = scene.gpu.terrain_patches;
            m.visibility.mesh_runs = scene.gpu.mesh_runs;
            m.visibility.emit_jobs = scene.gpu.emits;
            m.visibility.emit_groups = scene.gpu.emit_groups;
            m.visibility.pack_lanes = scene.gpu.pack_lanes;
            for i in 0..len(&scene.draws) {
                let jobs: USize = scene.draws[i].gpu.commands;
                if jobs != 0 { m.visibility.calls = m.visibility.calls+1+(jobs-1)/limit; }
                if adapter.draw_count != zero<RawFnPtr>() && scene.draws[i].gpu.count_slot != 0 && jobs <= limit {
                    m.visibility.counted_calls = m.visibility.counted_calls+1;
                    m.visibility.counted_slots = m.visibility.counted_slots+jobs;
                }
            }
        }
        ak_vk_frame_allocations(state,&mut m);
        return m;
    }

    unsafe fn ak_vk_frame_allocations(state: &AkVkDeferredFrame, m: &mut AkPerfMemory) -> Unit {
        ak_vk_prof_allocation(m,resource_get(&state.images.base));
        ak_vk_prof_allocation(m,resource_get(&state.images.normal));
        ak_vk_prof_allocation(m,resource_get(&state.images.emission));
        ak_vk_prof_allocation(m,resource_get(&state.images.depth));
        ak_vk_prof_allocation(m,resource_get(&state.images.shadow));
        ak_vk_prof_allocation(m,resource_get(&state.images.hdr));
        ak_vk_prof_allocation(m,resource_get(&state.images.display));
        ak_vk_prof_allocation(m,resource_get(&state.pick.image));
        ak_vk_prof_allocation(m,resource_get(&state.staging));
        ak_vk_prof_allocation(m,resource_get(&state.rubble_store));
        ak_vk_prof_allocation(m,resource_get(&state.table));
        ak_vk_prof_allocation(m,resource_get(&state.geometry));
        ak_vk_prof_allocation(m,resource_get(&state.readback));
        ak_vk_prof_allocation(m,resource_get(&state.lights));
        ak_vk_prof_allocation(m,resource_get(&state.akari.field));
        ak_vk_prof_allocation(m,resource_get(&state.probes.field));
        ak_vk_prof_allocation(m,resource_get(&state.indirect.field));
        if len(&state.rt.pool) != 0 {
            ak_vk_prof_allocation(m,resource_get(&state.rt.pool[0].storage));
            if len(&state.rt.compaction.live) != 0 { ak_vk_prof_allocation(m,resource_get(&state.rt.compaction.live[0].storage)); }
            if len(&state.rt.compaction.retired) != 0 { ak_vk_prof_allocation(m,resource_get(&state.rt.compaction.retired[0].storage)); }
            ak_vk_prof_allocation(m,resource_get(&state.rt.input_.owner));
            ak_vk_prof_allocation(m,resource_get(&state.rt.stage.owner));
            ak_vk_prof_allocation(m,resource_get(&state.rt.scratch.owner));
        }
        for i in 0..len(&state.textures) { ak_vk_prof_allocation(m,resource_get(&state.textures[i])); }
        for i in 0..len(&state.ui) { ak_vk_prof_allocation(m,resource_get(&state.ui[i].memory)); }
        for i in 0..len(&state.post.inputs) { ak_vk_prof_allocation(m,resource_get(&state.post.inputs[i])); }
        for i in 0..len(&state.post.passes) { ak_vk_prof_allocation(m,resource_get(&state.post.passes[i].image)); }
    }

    unsafe fn ak_vk_deferred_wait(api: &AkVkApi, state: &mut AkVkDeferredFrame, timeout: U64) -> AkVkStatus {
        return ak_vk_deferred_retire(api,state,timeout,true);
    }

    unsafe fn ak_vk_deferred_retire(api: &AkVkApi, state: &mut AkVkDeferredFrame, timeout: U64,
        consume: Bool) -> AkVkStatus {
        if !state.pending { return ak_vk_ok(); }
        let fence: OpaqueHandle = resource_get(&state.commands).fence;
        let status: I32 = call_trusted(vkWaitForFences,api.waitForFences,state.device,1,as_raw(borrowed_ptr(&fence)),1,timeout);
        if status == 0 {
            state.pending = false;
            if state.perf.serial != 0 || state.quality.target != 0 || state.batch.trial.marker != 0 {
                ak_vk_timer_collect(api,&state.timers,&mut state.perf.gpu);
                if consume { ak_visibility_sample(&mut state.batch.trial,state.batch.variants,&state.perf.gpu); }
                else { state.batch.trial = zero<AkVisibilityTrial>(); }
            }
            if state.quality.target != 0 {
                let mut duration: U64 = state.perf.gpu.total;
                if state.perf.gpu.status != 3 || duration == 0 { duration = os_monotonic_ns()-state.submitted_ns; }
                state.submitted_ns = duration;
            }
            if !consume { return ak_vk_ok(); }
            let mut first: U64 = state.arena.used;
            let mut end: U64 = 0;
            if state.post.lens_offset != 0 {
                if !ak_vk_stage_fits(&state.arena,state.post.lens_offset,8) { return AkVkStatus(-1002,"Vulkan lens range"); }
                first = state.post.lens_offset;
                end = first+8;
            }
            if state.sun.trace {
                let at: U64 = state.sun.destination;
                if !ak_vk_stage_fits(&state.arena,at,96) { return AkVkStatus(-1002,"Vulkan shadow range"); }
                if at < first { first = at; }
                if at+96 > end { end = at+96; }
            }
            if state.vt.active && len(&state.vt.requests) != 0 {
                let at: U64 = state.vt.feedback_offset;
                let bytes: U64 = cast<U64>(len(&state.vt.requests))*4;
                if !ak_vk_stage_fits(&state.arena,at,bytes) { return AkVkStatus(-1002,"Vulkan feedback range"); }
                if at < first { first = at; }
                if at+bytes > end { end = at+bytes; }
            }
            if end == 0 { return ak_vk_ok(); }
            let sync: AkVkStatus = ak_vk_stage_sync(api,&state.arena,resource_get(&state.staging),first,end,true);
            if sync.result != 0 { return sync; }
            let mapped: OpaqueHandle = state.arena.mapping.address_;
            if state.post.lens_offset != 0 {
                let read: AkVkStatus = ak_vk_lens_mapped(&mut state.post,mapped);
                if read.result != 0 { return read; }
            }
            if state.sun.trace {
                let read: AkVkStatus = ak_shadow_mapped(&mut state.sun,mapped);
                if read.result != 0 { return read; }
            }
            if state.vt.active { return ak_vt_mapped_feedback(&mut state.vt,mapped); }
        }
        return AkVkStatus(status,"vkWaitForFences");
    }

    // Local shadows use rows of eight faces. Grow immediately, but retain
    // extra rows across short camera turns so the depth cache remains useful.
    unsafe fn ak_vk_local_atlas(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        policy: AkGpuPolicy, faces: USize) -> AkVkStatus {
        let mut size: VkExtent2D = ak_shadow_size(policy);
        if faces > ak_light_limit(policy) { return AkVkStatus(-1003,"Vulkan local shadow face budget"); }
        size.height = size.height+cast<U32>((faces+7)/8)*256;
        if state.sun.horizon {
            if policy.no_shadows { size = VkExtent2D(2048,0); }
            state.sun.horizon_row = size.height;
            size.height = size.height+1536;
        }
        let fits: Bool = size.width == state.sun.extent.width && size.height <= state.sun.extent.height &&
            (faces == 0 || state.sun.face_rows == 0 || state.sun.face_rows == ak_shadow_rows(policy));
        if fits && size.height == state.sun.extent.height { state.sun.spare_frames = 0; return ak_vk_ok(); }
        if fits {
            state.sun.spare_frames = state.sun.spare_frames+1;
            if state.sun.spare_frames < 120 { return ak_vk_ok(); }
        }
        state.sun.spare_frames = 0;
        let mut image: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let created: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut image),VkExtent3D(size.width,size.height,1),
            device.adapter.depth_format,1,0x24,2);
        if created.result != 0 {
            if fits && (created.result == -1 || created.result == -2) { return ak_vk_ok(); }
            return created;
        }
        let mut target: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        let bindings: &AkVkLightDescriptors = resource_get(&state.descriptors);
        let ready: AkVkStatus = ak_vk_shadow_target(api,resource_get(&state.commands),resource_get_mut(&mut target),
            resource_get(&image).view,device.adapter.depth_format,bindings.layout,state.vt.active,size);
        if ready.result != 0 {
            if fits && (ready.result == -1 || ready.result == -2) { return ak_vk_ok(); }
            return ready;
        }
        ak_vk_write_image_descriptor(api,device.logical,bindings.lighting,5,bindings.sampler,resource_get(&image).view,4);
        state.shadow = move target;
        state.images.shadow = move image;
        state.sun.extent = size;
        state.sun.initialized = false;
        return ak_vk_ok();
    }

    unsafe fn ak_vk_deferred_record(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        scene: &AkVkScene, order: &AkVkDrawOrder, plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary,
        output_image: OpaqueHandle, output_framebuffer: OpaqueHandle, capture: Bool) -> AkVkStatus {
        if state.pending { return AkVkStatus(-1006,"Vulkan frame still in use"); }
        state.post.lens_offset = 0;
        if state.canvas {
            return ak_vk_deferred_encode(api,device,state,scene,order,plan,camera,library,output_image,output_framebuffer,capture);
        }
        let mut work: AkVkUpload = zero<AkVkUpload>();
        if state.vt.active {
            let first: Bool = !state.resident;
            ak_vt_prepare_upload(&mut state.vt,capture && first,cast<F32>(state.quality.level)*0.5);
            work = ak_vt_plan(&mut state.vt,library,scene,first);
        } else { work = ak_vk_upload_masked(scene,library,true,len(&plan.offsets)!=0,slice(&state.vt.ready,0,len(&state.vt.ready))); }
        let mut raster: AkGpuPolicy = library.policy;
        let mut faces: USize = len(&scene.lamps.faces);
        if state.rt.active && (raster.rays & 1) != 0 {
            raster.no_shadows = true; raster.no_local = true; faces = 0;
        }
        state.sun.horizon = scene.gpu.shadow != 0 && len(&scene.sun.ridge) != 0 && (!raster.no_shadows || scene.sun.ray);
        let atlas: AkVkStatus = ak_vk_local_atlas(api,device,state,raster,faces);
        if atlas.result != 0 { return atlas; }
        let prepared: AkVkStatus = ak_shadow_plan(&mut state.sun,scene,camera,raster,&state.vt,state.quality.level,&mut work);
        if prepared.result != 0 { return prepared; }
        let local_: AkVkStatus = ak_local_plan(&mut state.sun,scene,camera,raster,&state.vt,state.quality.level,&mut work);
        if local_.result != 0 { return local_; }
        state.sun.stats.lighting.probes = state.probes.cache.stats;
        state.sun.stats.lighting.rays.requested = library.policy.rays;
        if state.rt.active {
            let ray_start: U64 = ak_prof_clock(state.perf.serial);
            let traced: AkVkStatus = ak_ray_prepare(api,device,&mut state.rt,resource_get(&state.descriptors).lighting,
                resource_get(&state.descriptors).layout,&scene.ray_objects,library);
            if traced.result != 0 { return traced; }
            let gi_start: U64 = ak_prep_end(&mut state.perf.prep,14,ray_start);
            if state.indirect.stats.bytes != 0 {
                let mut content: U64 = state.rt.content;
                for k in 0..4 { content = ak_sun_mix(content,cast<U64>(state.rt.header[k])); }
                ak_rtgi_prepare(&mut state.indirect,camera,scene,content,library.policy);
                state.rt.stats.gi = state.indirect.stats;
            }
            state.sun.stats.lighting.rays = state.rt.stats;
            ak_prep_end(&mut state.perf.prep,15,gi_start);
            ak_prof_draw_end(&mut state.perf,5,ray_start);
        }
        if state.vt.active {
            let extra: U64 = cast<U64>(len(&state.sun.words))*4;
            ak_vt_shadow_space(&mut state.vt,&mut work,extra);
        }
        if state.post.report_lens && state.post.settings.autofocus && ak_film_active(state.post.settings) {
            state.post.lens_offset = ((work.size+7)/8)*8;
            work.size = state.post.lens_offset+8;
        } else { state.post.focus = 0.0; }
        return ak_vk_deferred_encode(api,device,state,scene,order,&work,camera,library,output_image,output_framebuffer,capture);
    }

    unsafe fn ak_vk_deferred_encode(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        scene: &AkVkScene, order: &AkVkDrawOrder, plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary,
        output_image: OpaqueHandle, output_framebuffer: OpaqueHandle, capture: Bool) -> AkVkStatus {
        let record_: U64 = ak_prof_clock(state.perf.serial);
        if state.pending { return AkVkStatus(-1006,"Vulkan frame still in use"); }
        state.mesh_cache.ready = false;
        state.keep_meshes = scene.keep_meshes;
        if plan.lights_bytes > cast<U64>(device.adapter.storage_range) { return AkVkStatus(-1003,"Vulkan light buffer range"); }
        let frame: &AkVkFrame = resource_get(&state.commands);
        let bindings: &AkVkLightDescriptors = resource_get(&state.descriptors);
        let size: VkExtent2D = state.size;
        let output: VkExtent2D = state.post.output;
        let extent: VkExtent3D = VkExtent3D(output.width,output.height,1);
        let blends: Bool = len(&order.transparent) != 0;
        let prepass: Bool = len(&scene.gpu.seeds) != 0;
        let mut limit: USize = cast<USize>(device.adapter.indirect_limit);
        if scene.gpu.single_draw || limit == 0 { limit = 1; }
        let mut counted: RawFnPtr = device.adapter.draw_count;
        if (limit == 1 || scene.gpu.compactions == 0) && scene.rubble_at == 0 { counted = zero<RawFnPtr>(); }
        let weather: AkPerfLighting = state.sun.stats.lighting;
        if (weather.slices != 0 || weather.ocean || weather.clouds) && resource_get(&state.volume).pipeline == ak_vk_null() {
            let made: AkVkStatus = ak_vk_volume_create(api,resource_get_mut(&mut state.volume),bindings.layout);
            if made.result != 0 { return made; }
        }
        if state.sun.trace && resource_get(&state.gather).pipeline == ak_vk_null() {
            let made: AkVkStatus = ak_shadow_create(api,resource_get_mut(&mut state.gather),bindings.layout);
            if made.result != 0 { return made; }
        }
        if prepass && resource_get(&state.seed).pipeline == ak_vk_null() {
            let depth: OpaqueHandle = resource_get(&state.images.depth).view;
            let made: AkVkStatus = ak_vk_seed_target(api,frame,resource_get_mut(&mut state.seed),size,depth,
                device.adapter.depth_format,state.reversed,bindings.layout,state.vt.active);
            if made.result != 0 { return made; }
        }
        if prepass && resource_get(&state.hiz).pipeline == ak_vk_null() {
            let made: AkVkStatus = ak_vk_hiz_create(api,resource_get_mut(&mut state.hiz),bindings.layout);
            if made.result != 0 { return made; }
        }
        if scene.rubble_at != 0 && resource_get(&state.rubble).pipeline == ak_vk_null() {
            let status: AkVkStatus = ak_vk_rubble_create(api,resource_get_mut(&mut state.rubble),bindings.layout);
            if status.result != 0 { return status; }
        }
        if scene.grain_jobs != 0 && resource_get(&state.grains).pipeline == ak_vk_null() {
            let status: AkVkStatus = ak_vk_grains_create(api,resource_get_mut(&mut state.grains),bindings.layout);
            if status.result != 0 { return status; }
        }
        if scene.fx_jobs > scene.grain_jobs && resource_get(&state.vfx).pipeline == ak_vk_null() {
            let status: AkVkStatus = ak_vk_vfx_create(api,resource_get_mut(&mut state.vfx),bindings.layout);
            if status.result != 0 { return status; }
        }
        if blends && resource_get(&state.transparent).pipeline == ak_vk_null() {
            let views: Array<OpaqueHandle,2> = array<Array<OpaqueHandle,2>>(resource_get(&state.images.hdr).view,resource_get(&state.images.depth).view);
            let status: AkVkStatus = ak_vk_transparent_target(api,frame,resource_get_mut(&mut state.transparent),size,views,bindings.layout,
                device.adapter.depth_format,state.reversed,state.vt.active,state.rt.active);
            if status.result != 0 { return status; }
        }
        let mut usage: U32 = 1;
        // This per-frame, fence-protected buffer also holds transient trail vertices and indices.
        if !state.canvas { usage = 0xc3; }
        let mut reserved: AkVkStatus = ak_vk_stage_reserve(api,device,&mut state.arena,&mut state.staging,
            &mut state.staging_bytes,plan.size,usage,state.pending);
        if reserved.result != 0 { return reserved; }
        reserved = ak_vk_frame_reserve(api,device,&mut state.geometry,&mut state.geometry_bytes,plan.geometry,0xc2,false);
        if reserved.result != 0 { return reserved; }
        // Keep the optional fine pyramid on the device between the lighting
        // scratch space and the end-relative particle array. Never upload it.
        let mut light_span: U64 = plan.lights_bytes;
        let mut fine_depth: USize = 0;
        if prepass && light_span+196608 <= cast<U64>(device.adapter.storage_range) {
            fine_depth = cast<USize>(light_span/4)-scene.fx_particles*12;
            light_span = light_span+196608;
        }
        // Separate fenced history per frame in flight. Place it after all compute
        // scratch, before the end-relative sprite output. No staging or readback.
        let mut history: U64 = 0;
        let mut ready_grains: U64 = 0;
        if scene.grain_jobs != 0 {
            let sprite_bytes: U64 = cast<U64>(scene.fx_particles)*48;
            let aligned: U64 = ((light_span-sprite_bytes+262143)/262144)*262144;
            let end: U64 = aligned+64*1028*4+sprite_bytes;
            if end <= cast<U64>(device.adapter.storage_range) {
                light_span = end; history = aligned;
                if light_span <= state.light_bytes && state.grain_base == history { ready_grains = state.grain_mask; }
            }
        }
        let mut reuse_pieces: USize = 0;
        let gpu_pool: Bool = scene.rubble_at != 0;
        let store: OpaqueHandle = state.rubble_cache.handle_;
        let piece_start: U64 = 16+cast<U64>(len(&scene.lights))*64+cast<U64>(scene.rubble_history)*4;
        let pile_start: U64 = piece_start+cast<U64>(scene.rubble_count)*64;
        let reuse_piles: Bool = gpu_pool && state.rubble_cache.piles && state.rubble_cache.session == scene.rubble_session;
        if reuse_piles {
            reuse_pieces = state.rubble_cache.slots;
            if reuse_pieces > scene.rubble_count { reuse_pieces = scene.rubble_count; }
            ready_grains = 0;
            if history != 0 { ready_grains = state.rubble_cache.grains; }
        }
        state.grain_mask = 0; state.grain_next = 0; state.grain_base = history;
        if history != 0 { state.grain_next = scene.grain_mask; }
        let retained: Bool = light_span <= state.light_bytes;
        reserved = ak_vk_frame_reserve(api,device,&mut state.lights,&mut state.light_bytes,light_span,0x123,false);
        if reserved.result != 0 { return reserved; }
        let mut transfer: U64 = 0;
        if !state.canvas { transfer = plan.lights_bytes-cast<U64>(scene.fx_particles)*48-state.sun.stats.lighting.bytes; }
        ak_vk_packet_ranges(&mut state.packet_cache,scene,plan.lights_offset,transfer,retained);
        if plan.size != 0 {
            let memory: &AkVkMemory = resource_get(&state.staging);
            let mapped: OpaqueHandle = state.arena.mapping.address_;
            ak_vk_stage_write(mapped,memory.bc3,plan,scene,library,
                slice(&state.sun.words,0,len(&state.sun.words)),state.sun.stats.lighting.slices,&state.packet_cache.holes);
            if state.vt.active {
                if !ak_vk_stage_fits(&state.arena,state.vt.data_offset,state.vt.stats.table+state.vt.stats.uploaded) {
                    return AkVkStatus(-1002,"Vulkan tile upload range");
                }
                ak_vt_stage_write(&state.vt,mapped,library);
            }
            let written: AkVkStatus = ak_vk_stage_sync(api,&state.arena,memory,0,plan.size,false);
            if written.result != 0 { return written; }
        }

        let light_buffer: OpaqueHandle = resource_get(&state.lights).buffer_;
        if state.light_range != light_span {
            ak_vk_ssbo_descriptor(api,state.device,bindings.lighting,4,light_buffer,light_span);
            state.light_range = light_span;
        }
        if !state.canvas {
            let bytes: U64 = state.probes.cache.stats.bytes;
            if bytes != 0 {
                if bytes > cast<U64>(device.adapter.storage_range) { return AkVkStatus(-1003,"Vulkan DDGI field range"); }
                if resource_get(&state.probes.kernel).pipeline == ak_vk_null() {
                    let created: AkVkStatus = ak_probe_pipeline(api,resource_get_mut(&mut state.probes.kernel),bindings.layout);
                    if created.result != 0 { return created; }
                }
                let allocated: AkVkStatus = ak_vk_frame_reserve(api,device,&mut state.probes.field,&mut state.probes.bytes,bytes,0x20,false);
                if allocated.result != 0 { return allocated; }
                ak_vk_ssbo_descriptor(api,state.device,bindings.lighting,7,resource_get(&state.probes.field).buffer_,bytes);
            } else {
                // Inactive receivers branch before sampling. Keep the static
                // descriptor valid without allocating a separate probe field.
                ak_vk_ssbo_descriptor(api,state.device,bindings.lighting,7,light_buffer,plan.lights_bytes);
            }
        }
        let mut geometry: OpaqueHandle = ak_vk_null();
        if plan.geometry != 0 || scene.resident_vertices != 0 { geometry = resource_get(&state.geometry).buffer_; }
        let mut targets: AkVkFrameTargets = AkVkFrameTargets(resource_get(&state.staging).buffer_,geometry,
            output_image,resource_get(&state.images.depth).image,resource_get(&state.readback).buffer_);
        if !capture { targets.readback = ak_vk_null(); }
        let pick_image: OpaqueHandle = resource_get(&state.pick.image).image;
        let mut owner_list: Buffer<USize> = buffer<USize>(0);
        let land: Bool = resource_get(&state.gbuffer).land != ak_vk_null();
        if !state.canvas && geometry != ak_vk_null() { owner_list = ak_vk_ownership_select(scene,order,land); }
        if state.perf.serial != 0 {
            state.perf.prep.terrain_epoch = library.terrain_epoch;
            state.perf.prep.land_draws = 0;
            if land {
                for i in 0..len(&order.opaque) {
                    if ak_vk_opaque_land(scene.draws[order.opaque[i]]) { state.perf.prep.land_draws = state.perf.prep.land_draws+1; }
                }
            }
        }
        let owners: Bool = len(&owner_list) != 0;
        if owners {
            if resource_get(&state.ownership).pipeline == ak_vk_null() {
                let mut temp: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
                let made: AkVkStatus = ak_vk_ownership_target(api,frame,resource_get_mut(&mut temp),size,&state.images,
                    device.adapter.depth_format,state.reversed,bindings.layout,resource_get(&state.gbuffer).vertex,state.vt.active);
                if made.result != 0 { return made; }
                state.ownership = move temp;
            }
            ak_vk_write_image_descriptor(api,state.device,bindings.lighting,11,bindings.sampler,resource_get(&state.images.hdr).view,5);
        } else if !state.canvas {
            // A statically referenced binding still needs a valid read layout.
            ak_vk_write_image_descriptor(api,state.device,bindings.lighting,11,bindings.sampler,resource_get(&state.images.shadow).view,4);
        }
        let graph: AkVkDeferredGraph = ak_vk_deferred_graph(targets,&state.images,device.adapter.depth_format,light_buffer,
            scene,library,&state.post,&state.akari,&state.textures,&state.vt,resource_get(&state.table).buffer_,&state.sun,&state.probes,&state.indirect,blends,state.resident,state.present_format != 0,prepass,pick_image,state.pick.enabled,owners);
        if graph.schedule.status.result != 0 { return graph.schedule.status; }
        let reset: I32 = call_trusted(vkResetCommandPool,api.resetCommandPool,state.device,frame.pool,0);
        if reset != 0 { return AkVkStatus(reset,"vkResetCommandPool"); }
        let cmd: OpaqueHandle = frame.commands;
        let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let start: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&begin)));
        if start != 0 { return AkVkStatus(start,"vkBeginCommandBuffer"); }
        if !state.canvas && ak_vk_post_refresh(&mut state.post) {
            ak_vk_post_bind(api,frame,&state.post,bindings.tone,resource_get(&state.images.hdr).view);
        }
        let steps: USize = len(&graph.schedule.steps);
        let mut trial: Bool = false;
        if state.batch.variants != 0 && scene.gpu.emits != 0 {
            state.batch.path = ak_visibility_choose(&mut state.batch.trial,state.batch.variants,library.generation,scene.gpu.emits);
            trial = !state.batch.trial.done;
        }
        let detail: Bool = state.perf.serial != 0 && steps <= 62;
        let trace_build: Bool = detail && state.rt.active && (state.rt.stats.tlas != 0 || state.rt.copy.size != 0 || state.rt.prefix);
        let caustics: Bool = detail && weather.ocean && from_bits<F32>(scene.gpu.words[6301]) > 0.0;
        let mut stamps: USize = steps;
        if trace_build { stamps = stamps+1; }
        if caustics { stamps = stamps+1; }
        let split_vfx: Bool = trial && scene.fx_jobs != 0;
        if split_vfx {
            if stamps < 64 { stamps = stamps+1; }
            else {
                state.batch.trial.done = true;
                state.batch.path = 0;
                trial = false;
            }
        }
        ak_vk_timer_begin_auto(api,device,&mut state.timers,cmd,&mut state.perf,stamps,state.quality.target != 0 || trial);
        let view: AkVkViewPush = ak_vk_view_constants(size,camera,library);
        for i in 0..len(&graph.schedule.steps) {
            let step: AkVkGraphStep = graph.schedule.steps[i];
            ak_vk_graph_transition(api,cmd,&graph.schedule,step);
            if step.pass_ == graph.upload {
                ak_vk_record_upload(api,cmd,plan,targets.staging,targets.geometry,library,&state.textures);
                if state.vt.active {
                    ak_vt_record_regions(api,cmd,&state.vt,resource_get(&state.table).buffer_,targets.staging,
                        &state.textures,&mut state.arena.regions);
                }
                if state.canvas {
                    if state.perf.serial != 0 { ak_vk_timer_mark(api,cmd,&state.timers,&mut state.perf.gpu,0); }
                    continue;
                }
                call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,targets.staging,light_buffer,
                    cast<U32>(len(&state.packet_cache.copies)),data(&state.packet_cache.copies));
                if reuse_piles {
                    // Previous submit writes the shared history. The staging pass may
                    // also cover small scratch ranges, so order both transfer writes.
                    ak_ray_barrier(api,cmd,0x1000,0x1000,0x1000,0x1800);
                    let stored: VkBufferCopy = VkBufferCopy(394240,pile_start,1310736);
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,store,light_buffer,1,as_raw(borrowed_ptr(&stored)));
                    if reuse_pieces != 0 {
                        let span: VkBufferCopy = VkBufferCopy(0,piece_start,cast<U64>(reuse_pieces)*64);
                        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,store,light_buffer,1,as_raw(borrowed_ptr(&span)));
                    }
                    if ready_grains != 0 {
                        let span: VkBufferCopy = VkBufferCopy(131072,history,263168);
                        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,store,light_buffer,1,as_raw(borrowed_ptr(&span)));
                    }
                }
                if trace_build { ak_vk_timer_mark(api,cmd,&state.timers,&mut state.perf.gpu,0); }
                if state.rt.active { ak_ray_record(api,device,cmd,&mut state.rt,bindings.lighting); }
            } else if step.pass_ == graph.seed {
                ak_vk_seed_draw(api,cmd,resource_get(&state.seed),size,targets.geometry,plan,scene,library,&state.sets,camera,bindings.lighting);
            } else if step.pass_ == graph.hiz {
                ak_vk_compute_visibility(api,cmd,resource_get(&state.hiz),bindings.lighting,size,fine_depth,4);
            } else if step.pass_ == graph.coverage {
                if state.sun.stats.lighting.grid != 0 {
                    ak_vk_compute_visibility(api,cmd,resource_get(&state.compute),bindings.lighting,size,scene.gpu.groups,0);
                }
            } else if step.pass_ == graph.cull {
                ak_vk_compute_visibility(api,cmd,resource_get(&state.compute),bindings.lighting,size,scene.gpu.groups,1);
            } else if step.pass_ == graph.emit {
                let mut phase: U32 = 2;
                if limit > 1 { phase = 3; }
                if trial { state.batch.trial.marker = state.perf.gpu.count+1; }
                if state.batch.path == 3 {
                    ak_vk_compute_mapped(api,cmd,resource_get(&state.batch.wave),bindings.lighting,size,scene.gpu.emit_groups,phase,scene.gpu.emit_map);
                } else if state.batch.path == 2 {
                    ak_vk_compute_mapped(api,cmd,resource_get(&state.batch.plain),bindings.lighting,size,scene.gpu.emit_groups,phase,scene.gpu.emit_map);
                } else {
                    ak_vk_compute_mapped(api,cmd,resource_get(&state.compute),bindings.lighting,size,scene.gpu.emit_groups,phase,scene.gpu.emit_map);
                }
                if counted != zero<RawFnPtr>() && scene.gpu.compactions != 0 && limit > 1 {
                    ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    let lists: VkExtent2D = VkExtent2D(cast<U32>(limit),cast<U32>(scene.gpu.compact_first));
                    ak_vk_compute_visibility(api,cmd,resource_get(&state.compute),bindings.lighting,lists,scene.gpu.compactions,9);
                }
                if gpu_pool {
                    let kernel: &AkVkRenderTarget = resource_get(&state.rubble);
                    let words: USize = (scene.rubble_hulls+31)/32;
                    if !reuse_piles {
                        ak_vk_rubble_dispatch(api,cmd,kernel,bindings.lighting,scene.rubble_at,4,16384,0);
                        ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    }
                    ak_vk_rubble_dispatch(api,cmd,kernel,bindings.lighting,scene.rubble_at,0,1024*words+8192,0);
                    ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    ak_vk_rubble_dispatch(api,cmd,kernel,bindings.lighting,scene.rubble_at,5,scene.rubble_count+16384,reuse_pieces);
                    if words != 0 {
                        ak_vk_rubble_dispatch(api,cmd,kernel,bindings.lighting,scene.rubble_at,1,scene.rubble_hulls,0);
                    }
                    ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    ak_vk_rubble_dispatch(api,cmd,kernel,bindings.lighting,scene.rubble_at,2,scene.rubble_count,reuse_pieces);
                }
                if scene.fx_jobs != 0 {
                    if split_vfx && trial { ak_vk_timer_mark(api,cmd,&state.timers,&mut state.perf.gpu,2); }
                    if scene.fx_jobs > scene.grain_jobs {
                        ak_vk_compute_vfx(api,cmd,resource_get(&state.vfx),bindings.lighting,scene.fx_offset,scene.fx_jobs-scene.grain_jobs);
                    }
                    if scene.grain_jobs != 0 {
                        if gpu_pool || ready_grains != 0 { ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60); }
                        ak_vk_compute_grains(api,cmd,resource_get(&state.grains),bindings.lighting,
                            scene.grain_offset,scene.grain_jobs,history,ready_grains);
                    }
                }
                if gpu_pool {
                    ak_ray_barrier(api,cmd,0x1800,0x800,0x1040,0x60);
                    if scene.grain_jobs != 0 && scene.rubble_count != 0 {
                        ak_vk_rubble_dispatch(api,cmd,resource_get(&state.rubble),bindings.lighting,scene.rubble_at,6,scene.rubble_count,0);
                    }
                    let mut check: USize = 0;
                    if scene.rubble_moving { check = 2; }
                    if scene.rubble_revision != state.rubble_cache.revision { check = 1; }
                    ak_vk_rubble_dispatch(api,cmd,resource_get(&state.rubble),bindings.lighting,scene.rubble_at,3,16384,check);
                    ak_ray_barrier(api,cmd,0x1800,0x100a,0x1840,0x1821);
                    let reaction: VkBufferCopy = VkBufferCopy(piece_start-16384,1704976,16384);
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,store,1,as_raw(borrowed_ptr(&reaction)));
                    let stored: VkBufferCopy = VkBufferCopy(pile_start,394240,1310736);
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,store,1,as_raw(borrowed_ptr(&stored)));
                    if scene.rubble_count != 0 {
                        let span: VkBufferCopy = VkBufferCopy(piece_start,0,cast<U64>(scene.rubble_count)*64);
                        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,store,1,as_raw(borrowed_ptr(&span)));
                    }
                    if history != 0 {
                        let span: VkBufferCopy = VkBufferCopy(history,131072,263168);
                        call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,store,1,as_raw(borrowed_ptr(&span)));
                    }
                }
            } else if step.pass_ == graph.shadow {
                ak_vk_shadow_draw(api,cmd,resource_get(&state.shadow),targets.geometry,plan,scene,
                    &state.sun,&state.sets,bindings.lighting);
            } else if step.pass_ == graph.volume {
                let mut groups: USize = 0;
                if weather.ocean {
                    ak_vk_compute_visibility(api,cmd,resource_get(&state.volume),bindings.lighting,size,256,6);
                    ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    groups = 256;
                }
                if weather.slices != 0 { groups = groups+192; }
                if weather.clouds { groups = groups+1600; }
                ak_vk_compute_visibility(api,cmd,resource_get(&state.volume),bindings.lighting,size,groups,5);
                if weather.ocean && from_bits<F32>(scene.gpu.words[6301]) > 0.0 {
                    if caustics { ak_vk_timer_mark(api,cmd,&state.timers,&mut state.perf.gpu,19); }
                    ak_ray_barrier(api,cmd,0x800,0x800,0x40,0x60);
                    ak_vk_compute_visibility(api,cmd,resource_get(&state.volume),bindings.lighting,size,4096,8);
                }
            } else if step.pass_ == graph.gather {
                ak_shadow_trace(api,cmd,resource_get(&state.gather),bindings.lighting,size);
            } else if step.pass_ == graph.pick {
                ak_vk_pick_draw(api,cmd,resource_get(&state.pick.target),size,targets.geometry,targets.staging,plan,scene,order,
                    &state.sets,camera,bindings.lighting,light_buffer,limit);
            } else if step.pass_ == graph.ownership {
                let target: &AkVkRenderTarget = resource_get(&state.ownership);
                let mut clear: Array<VkClearValue,2> = zero<Array<VkClearValue,2>>();
                if !camera.reversed_z { clear[1].words[0] = bits(F32(1.0)); }
                ak_vk_begin_target(api,cmd,target,size,target.framebuffer,slice(&clear,0,2));
                call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,0,target.layout,1,1,
                    as_raw(borrowed_ptr(&bindings.lighting)),0,null<U32>());
                ak_vk_surface_draws(api,cmd,target,targets.geometry,ak_vk_null(),plan,scene,slice(&owner_list,0,len(&owner_list)),
                    &state.sets,camera,light_buffer,limit,counted,true);
                call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
            } else if step.pass_ == graph.opaque {
                ak_vk_gbuffer_draw(api,cmd,resource_get(&state.gbuffer),size,targets.geometry,plan,scene,
                    slice(&order.opaque,0,len(&order.opaque)),&state.sets,camera,bindings.lighting,light_buffer,limit,pick_image != ak_vk_null(),counted,owners);
            } else if step.pass_ == graph.lighting {
                let target: &AkVkRenderTarget = resource_get(&state.lighting);
                ak_vk_screen_draw(api,cmd,target,size,target.framebuffer,bindings.lighting,&view,true);
            } else if step.pass_ == graph.transparent {
                ak_vk_transparent_draw(api,cmd,resource_get(&state.transparent),size,targets.geometry,targets.staging,plan,scene,
                    slice(&order.transparent,0,len(&order.transparent)),&state.sets,bindings.lighting,camera);
            } else if step.pass_ == graph.tone {
                if state.canvas {
                    ak_vk_sprite_draw(api,cmd,resource_get(&state.tone),size,output_framebuffer,state.present_format,
                        targets.geometry,plan,scene,&state.sets,library);
                } else {
                    let mut extra: OpaqueHandle = ak_vk_null();
                    if state.post.editor || ak_film_active(state.post.settings) { extra = bindings.lighting; }
                    ak_vk_post_draw(api,cmd,resource_get(&state.tone),output,output_framebuffer,bindings.tone,extra,
                        ak_vk_post_push(&state.post,camera,output,8));
                }
                ak_vk_ui_draw(api,cmd,&state.ui);
                call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
            } else if step.pass_ == graph.feedback {
                if state.post.lens_offset != 0 {
                    let copy: VkBufferImageCopy = VkBufferImageCopy(state.post.lens_offset,0,0,VkImageSubresourceLayers(1,0,0,1),
                        VkOffset3D(0,0,0),VkExtent3D(1,1,1));
                    let image: OpaqueHandle = resource_get(&state.post.passes[graph.post.bank].image).image;
                    call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,cmd,image,6,targets.staging,1,as_raw(borrowed_ptr(&copy)));
                }
                if state.sun.trace {
                    let copy: VkBufferCopy = VkBufferCopy(state.sun.source,state.sun.destination,96);
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,targets.staging,1,as_raw(borrowed_ptr(&copy)));
                }
                if state.vt.active && len(&state.vt.requests) != 0 {
                    let copy: VkBufferCopy = VkBufferCopy(cast<U64>(state.vt.words[1])*4,state.vt.feedback_offset,
                        cast<U64>(len(&state.vt.requests))*4);
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,resource_get(&state.table).buffer_,targets.staging,
                        1,as_raw(borrowed_ptr(&copy)));
                }
            } else if step.pass_ == graph.download {
                if pick_image != ak_vk_null() && state.pick.enabled {
                    let offset: U64 = cast<U64>(output.width)*cast<U64>(output.height)*4+104;
                    let ids: VkBufferImageCopy = VkBufferImageCopy(offset,0,0,VkImageSubresourceLayers(1,0,0,1),
                        VkOffset3D(0,0,0),VkExtent3D(size.width,size.height,1));
                    call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,cmd,pick_image,6,targets.readback,1,as_raw(borrowed_ptr(&ids)));
                }
                if !state.canvas {
                    let src: U64 = 16+cast<U64>(len(&scene.lights))*64;
                    let dst: U64 = cast<U64>(output.width)*cast<U64>(output.height)*4;
                    let stats: Array<VkBufferCopy,4> = array<Array<VkBufferCopy,4>>(
                        VkBufferCopy(src+96,dst,32),VkBufferCopy(src+3104*4,dst+32,32),VkBufferCopy(src+6334*4,dst+64,8),
                        VkBufferCopy(src+cast<U64>(scene.gpu.terrain_metrics)*4,dst+72,32));
                    call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,light_buffer,targets.readback,4,as_raw(borrowed_ptr(&stats[0])));
                }
                let copy: VkBufferImageCopy = VkBufferImageCopy(0,0,0,VkImageSubresourceLayers(1,0,0,1),VkOffset3D(0,0,0),extent);
                call_trusted(vkCmdCopyImageToBuffer,api.cmdCopyImageToBuffer,cmd,targets.color,6,targets.readback,
                    1,as_raw(borrowed_ptr(&copy)));
            } else {
                for j in 0..4 {
                    if graph.probes.ids[j] == step.pass_+1 {
                        ak_vk_compute_visibility(api,cmd,resource_get(&state.probes.kernel),bindings.lighting,size,
                            graph.probes.groups[j],cast<U32>(6+j));
                        break;
                    }
                }
                for j in 0..6 {
                    if graph.indirect.ids[j] == step.pass_+1 {
                        ak_rtgi_dispatch(api,cmd,&state.indirect,bindings.lighting,view,j);
                        break;
                    }
                }
                for j in 0..7 {
                    if graph.akari.ids[j] == step.pass_+1 {
                        ak_vk_akari_dispatch(api,cmd,&state.akari,bindings.lighting,view,j);
                        break;
                    }
                }
                for j in 0..len(&state.post.passes) {
                    if graph.post.ids[j] != step.pass_+1 { continue; }
                    if state.post.passes[j].kind == 5 {
                        let fsr: AkVkStatus = ak_vk_fsr_record(&mut state.post,cmd,resource_get(&state.images.hdr).image,camera,j);
                        if fsr.result != 0 { return fsr; }
                        continue;
                    }
                    let pass_: &AkVkPostPass = &state.post.passes[j];
                    let target: &AkVkRenderTarget = resource_get(&pass_.target);
                    let mut extra: OpaqueHandle = ak_vk_null();
                    if pass_.kind >= 4 { extra = bindings.lighting; }
                    ak_vk_post_draw(api,cmd,target,pass_.size,target.framebuffer,pass_.set,extra,
                        ak_vk_post_push(&state.post,camera,pass_.size,pass_.kind));
                    call_trusted(vkCmdEndRenderPass,api.cmdEndRenderPass,cmd);
                }
            }
            if state.perf.serial != 0 || state.quality.target != 0 || trial {
                let mut group: USize = ak_vk_profile_pass(&graph,step.pass_,state.canvas,&state.post);
                if trace_build && step.pass_ == graph.upload { group = 16; }
                if caustics && step.pass_ == graph.volume { group = 31; }
                ak_vk_timer_mark(api,cmd,&state.timers,&mut state.perf.gpu,group);
            }
        }
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,cmd);
        ak_prof_draw_end(&mut state.perf,6,record_);
        return AkVkStatus(ended,"vkEndCommandBuffer");
    }

    unsafe fn ak_vk_deferred_submit(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame,
        available: OpaqueHandle, rendered: OpaqueHandle) -> AkVkStatus {
        let frame: &AkVkFrame = resource_get(&state.commands);
        let reset: I32 = call_trusted(vkResetFences,api.resetFences,state.device,1,as_raw(borrowed_ptr(&frame.fence)));
        if reset != 0 { return AkVkStatus(reset,"vkResetFences"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4;
        info.commandBufferCount = 1;
        info.pCommandBuffers = as_raw(borrowed_ptr(&frame.commands));
        let stages: U32 = 0x10000;
        if available != ak_vk_null() {
            info.waitSemaphoreCount = 1;
            info.pWaitSemaphores = as_raw(borrowed_ptr(&available));
            info.pWaitDstStageMask = as_raw(borrowed_ptr(&stages));
            info.signalSemaphoreCount = 1;
            info.pSignalSemaphores = as_raw(borrowed_ptr(&rendered));
        }
        let submit: U64 = ak_prof_clock(state.perf.serial);
        state.perf.gpu.anchor = submit;
        if state.quality.target != 0 { state.submitted_ns = os_monotonic_ns(); }
        let sent: I32 = call_trusted(vkQueueSubmit,api.queueSubmit,device.queue,1,as_raw(borrowed_ptr(&info)),frame.fence);
        ak_prof_draw_end(&mut state.perf,7,submit);
        if sent == 0 {
            if state.akari.bytes != 0 && ak_akari_enabled(state.post.settings) { ak_akari_end(&mut state.akari.history); }
            if !state.canvas && ak_film_active(state.post.settings) { ak_akari_end(&mut state.post.clock.history); }
            state.pending = true;
            state.vt.unsubmitted = false;
            // A speculative collection may be abandoned before submission.
            state.grain_mask = state.grain_next;
            state.mesh_cache.terrain_epoch = state.mesh_cache.next_terrain;
            state.mesh_cache.ready = state.keep_meshes;
            state.packet_cache.valid = state.keep_meshes;
            if !state.resident && len(&state.cache.entries) != 0 { ak_vk_cache_submitted(&mut state.cache,&state.vt); }
            state.resident = true;
            if !state.canvas && state.rt.active { state.rt.valid = true; }
            if state.indirect.stats.bytes != 0 { state.indirect.clock = state.indirect.next; }
            if !state.canvas { state.sun.initialized = true; }
        }
        return AkVkStatus(sent,"vkQueueSubmit");
    }

    unsafe fn ak_vk_deferred_capture(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame, output: &mut AkFrameBuffer,
        scene: &AkVkScene, order: &AkVkDrawOrder, plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let sent: AkVkStatus = ak_vk_deferred_kick(api,device,state,output,scene,order,plan,camera,library,true);
        if sent.result != 0 { return sent; }
        return ak_vk_deferred_join(api,state,output,true);
    }

    unsafe fn ak_vk_deferred_kick(api: &AkVkApi, device: &AkVkDevice, state: &mut AkVkDeferredFrame, output: &mut AkFrameBuffer,
        scene: &AkVkScene, order: &AkVkDrawOrder, plan: &AkVkUpload, camera: AkRasterCamera, library: &AkMeshLibrary, capture: Bool) -> AkVkStatus {
        if output.perf.serial != 0 { state.perf = output.perf; } else { state.perf.serial = 0; }
        let image: OpaqueHandle = resource_get(&state.images.display).image;
        let framebuffer: OpaqueHandle = resource_get(&state.tone).framebuffer;
        if scene.rubble_at != 0 && state.rubble_cache.handle_ == ak_vk_null() {
            let made: AkVkStatus = ak_vk_buffer(api,device,resource_get_mut(&mut state.rubble_store),1721360,3,false);
            if made.result != 0 { return made; }
            state.rubble_cache.handle_ = resource_get(&state.rubble_store).buffer_;
        }
        let mut status: AkVkStatus = ak_vk_deferred_record(api,device,state,scene,order,plan,camera,library,image,framebuffer,capture);
        if status.result != 0 { return status; }
        if state.perf.serial != 0 {
            state.perf.memory = ak_vk_profile_memory(&*state,scene,plan,&device.adapter);
            state.perf.memory.prepared = output.perf.memory.prepared;
            if capture {
                let mut bytes: U64 = U64(output.width)*U64(output.height)*4;
                if !state.canvas { bytes = bytes+104; }
                if state.pick.enabled && resource_get(&state.pick.image).image != ak_vk_null() {
                    bytes = bytes+U64(state.size.width)*U64(state.size.height)*4;
                }
                state.perf.memory.visibility.readback_bytes = state.perf.memory.visibility.readback_bytes+bytes;
            }
        }
        status = ak_vk_deferred_submit(api,device,state,ak_vk_null(),ak_vk_null());
        if status.result == 0 {
            state.rubble_cache.piles = scene.rubble_at != 0;
            state.rubble_cache.session = scene.rubble_session;
            state.rubble_cache.revision = scene.rubble_revision;
            state.rubble_cache.slots = scene.rubble_count;
            state.rubble_cache.grains = state.grain_mask;
        }
        return status;
    }

    unsafe fn ak_vk_deferred_join(api: &AkVkApi, state: &mut AkVkDeferredFrame, output: &mut AkFrameBuffer,
        readback: Bool) -> AkVkStatus {
        let wait: U64 = ak_prof_clock(state.perf.serial);
        let mut status: AkVkStatus = ak_vk_deferred_wait(api,state,U64(18446744073709551615));
        if status.result != 0 { return status; }
        ak_quality_sample(&mut state.quality,state.submitted_ns,state.vt.stats.pressure);
        let read: U64 = ak_prof_draw_end(&mut state.perf,8,wait);
        if readback {
            status = ak_vk_read_mapped(api,resource_get(&state.readback),state.read_map.address_,output,!state.canvas);
            if !state.canvas && status.result == 0 && state.sun.stats.lighting.grid != 0 {
                state.sun.stats.lighting.measured = true;
                state.sun.stats.lighting.links = output.light_stats[0];
                state.sun.stats.lighting.maximum = output.light_stats[1];
                state.perf.memory.shadows.lighting = state.sun.stats.lighting;
            }
            if !state.canvas && status.result == 0 && state.perf.serial != 0 {
                state.perf.memory.visibility.measured = true;
                state.perf.memory.visibility.counts = output.gpu_stats;
                state.perf.memory.visibility.terrain = output.terrain_stats;
            }
            ak_prof_draw_end(&mut state.perf,9,read);
        }
        if state.perf.serial != 0 { output.perf = state.perf; }
        else {
            output.perf.memory.shadows = state.sun.stats;
            output.perf.memory.shadows.bytes = resource_get(&state.images.shadow).bytes;
            output.perf.memory.textures = state.vt.stats;
            output.perf.memory.textures.quality = state.quality.level;
        }
        return status;
    }

    fn ak_vk_render_deferred(output: &mut AkFrameBuffer, world: &AkWorld, source: AkRasterCamera, library: &AkMeshLibrary,
        hybrid: Bool) -> AkVkStatus {
        let empty: AkUiLayer = zero<AkUiLayer>();
        return ak_vk_render_deferred_ui(output,world,source,library,hybrid,&empty);
    }

    fn ak_vk_render_deferred_ui(output: &mut AkFrameBuffer, world: &AkWorld, source: AkRasterCamera, library: &AkMeshLibrary,
        hybrid: Bool, layer: &AkUiLayer) -> AkVkStatus {
        let mut disabled: AkProfile = zero<AkProfile>();
        return ak_vk_render_series(output,world,source,library,hybrid,layer,&mut disabled,1);
    }

    fn ak_vk_render_series(output: &mut AkFrameBuffer, world: &AkWorld, source: AkRasterCamera, library: &AkMeshLibrary,
        hybrid: Bool, layer: &AkUiLayer, profile: &mut AkProfile, count: USize) -> AkVkStatus {
        let init: U64 = ak_prof_clock(output.perf.serial);
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: &AkVkApi = &loader.api;
        let prepare: U64 = ak_prof_draw_end(&mut output.perf,15,init);
        let mut scale: F32 = 1.0;
        if !source.canvas && ak_film_active(world.post) { scale = ak_vk_render_scale(world.post); }
        let w: USize = ak_film_size(output.width,scale);
        let h: USize = ak_film_size(output.height,scale);
        let mut clock: AkFilmClock = zero<AkFilmClock>();
        let camera: AkRasterCamera = ak_film_begin(&mut clock,world,source,w,h,library.canvas_time);
        let mut mesh_cache: AkVkMeshCache = zero<AkVkMeshCache>();
        mesh_cache.height = h;
        let mut scene: AkVkScene = ak_vk_collect_scene(world,camera,library,true,count > 1,&mut mesh_cache);
        output.fx_jobs = scene.fx_jobs; output.fx_particles = scene.fx_particles;
        if scene.status.result != 0 { return scene.status; }
        if len(&library.textures) > 2147483645 { return AkVkStatus(-1003,"Vulkan descriptor set count"); }
        let size: VkExtent2D = VkExtent2D(cast<U32>(output.width),cast<U32>(output.height));
        let mut probes: AkProbeCache = zero<AkProbeCache>();
        ak_probe_pack(&mut scene.gpu.words,&mut probes,world,camera,library,0);
        let mut volume: AkAkariVolume = zero<AkAkariVolume>();
        let mut history: AkAkariHistory = zero<AkAkariHistory>();
        ak_vk_akari_pack(&mut scene.gpu.words,world,camera,library,ak_vk_film_extent(size,scale),&mut volume,&mut history);
        if !camera.canvas { ak_vk_film_pack(&mut scene.gpu.words,world,&clock); }
        let plan: AkVkUpload = ak_vk_upload_plan(&scene,library,!camera.canvas,true);
        let mut order: AkVkDrawOrder = ak_vk_draw_order(&scene,hybrid || ak_akari_enabled(world.post));
        if !camera.canvas && ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut order.transparent,0); }
        unsafe {
            let create: U64 = ak_prof_draw_end(&mut output.perf,5,prepare);
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            let mut dimension: U32 = plan.max_texture;
            if ak_vt_wanted(library,camera.canvas,true) { dimension = 1; }
            if !camera.canvas { ak_ray_request(&mut device.rt,&loader.library,library.policy.rays); }
            let initialized: AkVkStatus = ak_vk_device_open(api,device,size,dimension,plan.lights_bytes);
            if initialized.result != 0 { return initialized; }
            let mut owner_: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,camera.reversed_z,0);
            let state: &mut AkVkDeferredFrame = resource_get_mut(&mut owner_);
            state.canvas = camera.canvas;
            state.post.settings = world.post;
            state.post.clock = move clock;
            state.mesh_cache = move mesh_cache;
            state.probes.cache = move probes;
            state.akari.volume = move volume;
            state.akari.history = move history;
            let setup: AkVkStatus = ak_vk_deferred_setup(api,device,state,library);
            if setup.result != 0 { return setup; }
            // Offscreen capture collects its first packet before device selection.
            // Apply the actual ray mode to it and to subsequent frames as in WSI.
            if state.rt.active && (library.policy.rays & 1) != 0 && !library.policy.no_shadows {
                scene.sun.ray = true;
                state.mesh_cache.ray_shadows = true;
            }
            ak_vk_fsr_pack(&mut scene.gpu.words,&state.post);
            let ui: AkVkStatus = ak_vk_ui_prepare(api,device,&mut state.ui,layer,state.post.output,0,resource_get(&state.tone).pass_);
            if ui.result != 0 { return ui; }
            ak_prof_draw_end(&mut output.perf,15,create);
            let first: AkVkStatus = ak_vk_deferred_kick(api,device,state,output,&scene,&order,&plan,camera,library,count <= 1);
            if first.result != 0 { return first; }
            if count > 1 { ak_vk_return_packet(&mut state.mesh_cache,&mut scene); }
            for i in 1..count {
                // History advanced at submit. Build CPU packets before reusing fenced GPU storage.
                let mut next: AkPerfDraw = zero<AkPerfDraw>();
                let start: U64 = ak_prof_clock(output.perf.serial);
                let view: AkRasterCamera = ak_film_begin(&mut state.post.clock,world,source,w,h,library.canvas_time);
                let packets: U64 = ak_prof_clock(output.perf.serial);
                state.mesh_cache.quality = state.quality.level;
                let mut batch: AkVkScene = ak_vk_collect_scene(world,view,library,true,true,&mut state.mesh_cache);
                ak_prep_end(&mut next.prep,1,packets);
                if batch.status.result != 0 { return batch.status; }
                ak_probe_pack(&mut batch.gpu.words,&mut state.probes.cache,world,view,library,state.quality.level);
                ak_vk_akari_pack(&mut batch.gpu.words,world,view,library,state.size,&mut state.akari.volume,&mut state.akari.history);
                if !view.canvas { ak_vk_film_pack(&mut batch.gpu.words,world,&state.post.clock); ak_vk_fsr_pack(&mut batch.gpu.words,&state.post); }
                let upload: AkVkUpload = ak_vk_upload_plan(&batch,library,!view.canvas,false);
                let mut draws: AkVkDrawOrder = ak_vk_draw_order(&batch,hybrid || state.akari.bytes != 0);
                if !view.canvas && ak_akari_enabled(world.post) && world.post.akari[7] > 1.0 { resize(&mut draws.transparent,0); }
                ak_prof_draw_end(&mut next,5,start);
                next.memory.prepared = next.ns[0];
                let joined: AkVkStatus = ak_vk_deferred_join(api,state,output,false);
                if joined.result != 0 { return joined; }
                if !view.canvas { ak_quality_lod(state.quality,library.policy,&mut batch.gpu); }
                ak_prof_draw(profile,&output.perf);
                ak_prof_commit(profile,1);
                output.perf = next; output.perf.serial = ak_prof_serial(&*profile);
                let again: AkVkStatus = ak_vk_deferred_kick(api,device,state,output,&batch,&draws,&upload,view,library,i+1 == count);
                if again.result != 0 { return again; }
                ak_vk_return_packet(&mut state.mesh_cache,&mut batch);
            }
            let completed: AkVkStatus = ak_vk_deferred_join(api,state,output,true);
            if completed.result == 0 { ak_vk_cache_store(api,device.logical,&device.cache); }
            return completed;
        }
    }
}
