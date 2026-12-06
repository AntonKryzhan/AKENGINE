module ak.vk_scene
import ak.raster
import ak.vk_pipeline

native {
    record AkVkVertex repr(C) { p: AkVec3; light: AkVec3; u: F32; v: F32; }
    record AkVkDraw repr(C) { first: U32; count: U32; base: I32; material: AkMeshMaterial; }
    record AkVkScene repr(C) {
        vertices: Buffer<AkVkVertex>; indices: Buffer<U32>; draws: Buffer<AkVkDraw>; status: AkVkStatus;
    }
    record AkVkUpload repr(C) {
        index_offset: U64; geometry: U64; offsets: Buffer<U64>; size: U64; max_texture: U32;
    }

    fn ak_vk_scene(world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkScene {
        let mut scene: AkVkScene = zero<AkVkScene>();
        let lights: Buffer<AkRasterLight> = ak_raster_lights(world,camera.position);
        let frustum: AkFrustum = ak_raster_frustum(camera);
        let view: AkMat4 = ak_geo_mat_from_quat(camera.view);
        let white: AkVec3 = AkVec3(1.0,1.0,1.0);
        for row in 0..len(&world.order) {
            let slot: USize = cast<USize>(world.order[row])-1;
            let instance: AkRasterInstance = ak_raster_instance(&world.entities[slot],slot,camera,library,frustum,view);
            if !instance.visible { continue; }
            let mesh: &AkMesh = &library.meshes[instance.binding.mesh];
            let base: USize = len(&scene.vertices);
            let start: USize = len(&scene.indices);
            let vertices: USize = len(&mesh.vertices);
            let indices: USize = len(&mesh.indices);
            if indices == 0 { continue; }
            if vertices > USize(2147483647)-base || indices > USize(4294967295)-start {
                scene.status = AkVkStatus(-1003,"Vulkan vertex and index limits");
                return move scene;
            }
            let material: USize = instance.binding.material;
            let ranges: Bool = material == 0 && len(&mesh.ranges) != 0;
            let mut shading: AkRasterObject = instance.object;
            if ranges { shading.color = white; }
            else if material != 0 { shading.color = library.materials[material].diffuse; }
            resize(&mut scene.vertices,base+vertices);
            for i in 0..vertices {
                let v: AkRasterVertex = ak_raster_vertex(mesh.vertices[i],shading,camera,&lights);
                scene.vertices[base+i] = AkVkVertex(v.p,v.light,cast<F32>(v.u),cast<F32>(v.v));
            }
            resize(&mut scene.indices,start+indices);
            for i in 0..indices { scene.indices[start+i] = mesh.indices[i]; }
            let vertex_offset: I32 = cast<I32>(base);
            if ranges {
                for i in 0..len(&mesh.ranges) {
                    let range: AkMeshRange = mesh.ranges[i];
                    let call: AkVkDraw = AkVkDraw(cast<U32>(start+range.first),cast<U32>(range.count),vertex_offset,
                        library.materials[range.material]);
                    push(&mut scene.draws,call);
                }
            } else {
                let surface: AkMeshMaterial = AkMeshMaterial(white,library.materials[material].texture);
                push(&mut scene.draws,AkVkDraw(cast<U32>(start),cast<U32>(indices),vertex_offset,surface));
            }
        }
        scene.status = ak_vk_ok();
        return move scene;
    }

    fn ak_vk_upload_plan(scene: &AkVkScene, library: &AkMeshLibrary) -> AkVkUpload {
        let index_offset: U64 = cast<U64>(len(&scene.vertices))*32;
        let geometry: U64 = index_offset+cast<U64>(len(&scene.indices))*4;
        let mut plan: AkVkUpload = AkVkUpload(index_offset,geometry,buffer<U64>(len(&library.textures)),geometry+4,1);
        plan.offsets[0] = geometry;
        for i in 1..len(&library.textures) {
            let texture: &AkTexture = &library.textures[i];
            plan.offsets[i] = plan.size;
            plan.size = plan.size+cast<U64>(len(&texture.pixels))*4;
            let base: AkTextureLevel = texture.levels[0];
            if cast<U32>(base.width) > plan.max_texture { plan.max_texture = cast<U32>(base.width); }
            if cast<U32>(base.height) > plan.max_texture { plan.max_texture = cast<U32>(base.height); }
        }
        return move plan;
    }

    unsafe fn ak_vk_staging_write(api: &AkVkApi, staging: &AkVkMemory, plan: &AkVkUpload, scene: &AkVkScene,
        library: &AkMeshLibrary) -> AkVkStatus {
        let mut owner: Resource<AkVkMapping,ak_vk_unmap> = ak_vk_map_owner(api,staging);
        let status: AkVkStatus = ak_vk_map(api,resource_get_mut(&mut owner));
        if status.result != 0 { return status; }
        let mapped: OpaqueHandle = resource_get(&owner).address_;
        let base: Ptr<U8> = handle_ptr<U8>(mapped);
        if plan.geometry != 0 {
            let mut vertices: ForeignBuffer<AkVkVertex> = foreign(handle_ptr<AkVkVertex>(mapped),len(&scene.vertices));
            let index_address: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.index_offset)));
            let mut indices: ForeignBuffer<U32> = foreign(handle_ptr<U32>(index_address),len(&scene.indices));
            for i in 0..len(&scene.vertices) { vertices[i] = scene.vertices[i]; }
            for i in 0..len(&scene.indices) { indices[i] = scene.indices[i]; }
        }
        let white_address: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.offsets[0])));
        let white: Ptr<U32> = handle_ptr<U32>(white_address);
        *white = U32(4294967295);
        for i in 1..len(&library.textures) {
            let source: &Buffer<U32> = &library.textures[i].pixels;
            let start: OpaqueHandle = handle(ptr_offset(base,cast<USize>(plan.offsets[i])));
            let mut target: ForeignBuffer<U32> = foreign(handle_ptr<U32>(start),len(source));
            for j in 0..len(source) {
                let rgba: U32 = source[j];
                let alpha: U32 = rgba >> 24;
                if alpha == 255 { target[j] = rgba; }
                else {
                    let texel: AkTextureSample = ak_texture_unpack(rgba,&library.linear);
                    target[j] = ak_image_rgba(ak_texture_srgb(texel.color.x),ak_texture_srgb(texel.color.y),
                        ak_texture_srgb(texel.color.z),alpha);
                }
            }
        }
        return ak_vk_mapped_sync(api,staging,false);
    }

    unsafe fn ak_vk_texture_images(api: &AkVkApi, device: &AkVkDevice, library: &AkMeshLibrary,
        images: &mut Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> AkVkStatus {
        for i in 0..len(&library.textures) {
            let mut owner: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
            let mut size: VkExtent3D = VkExtent3D(1,1,1);
            let mut levels: U32 = 1;
            if i != 0 {
                let texture: &AkTexture = &library.textures[i];
                let base: AkTextureLevel = texture.levels[0];
                size = VkExtent3D(cast<U32>(base.width),cast<U32>(base.height),1);
                levels = cast<U32>(len(&texture.levels));
            }
            let status: AkVkStatus = ak_vk_image(api,device,resource_get_mut(&mut owner),size,43,levels,6,1);
            if status.result != 0 { return status; }
            push(images,move owner);
        }
        return ak_vk_ok();
    }

    unsafe fn ak_vk_buffer_barrier(api: &AkVkApi, command: OpaqueHandle, buffer_: OpaqueHandle,
        source_stage: U32, target_stage: U32, source_access: U32, target_access: U32) -> Unit {
        let ignored: U32 = 4294967295;
        let barrier: VkBufferMemoryBarrier = VkBufferMemoryBarrier(44,null<U8>(),source_access,target_access,
            ignored,ignored,buffer_,0,U64(18446744073709551615));
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,command,source_stage,target_stage,0,
            0,null<U8>(),1,as_raw(borrowed_ptr(&barrier)),0,null<VkImageMemoryBarrier>());
    }

    unsafe fn ak_vk_texture_upload(api: &AkVkApi, command: OpaqueHandle, staging: OpaqueHandle,
        image: OpaqueHandle, regions: &Buffer<VkBufferImageCopy>) -> Unit {
        let ignored: U32 = 4294967295;
        let levels: U32 = cast<U32>(len(regions));
        let barrier: VkImageMemoryBarrier = VkImageMemoryBarrier(45,null<U8>(),0,0x1000,0,7,ignored,ignored,image,
            VkImageSubresourceRange(1,0,levels,0,1));
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,command,1,0x1000,0,
            0,null<U8>(),0,null<VkBufferMemoryBarrier>(),1,as_raw(borrowed_ptr(&barrier)));
        call_trusted(vkCmdCopyBufferToImage,api.cmdCopyBufferToImage,command,staging,image,7,levels,data(regions));
        let sampled: VkImageMemoryBarrier = VkImageMemoryBarrier(45,null<U8>(),0x1000,0x20,7,5,ignored,ignored,image,
            VkImageSubresourceRange(1,0,levels,0,1));
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,command,0x1000,0x80,0,
            0,null<U8>(),0,null<VkBufferMemoryBarrier>(),1,as_raw(borrowed_ptr(&sampled)));
    }

    unsafe fn ak_vk_record_upload(api: &AkVkApi, command: OpaqueHandle, plan: &AkVkUpload, staging: OpaqueHandle,
        geometry: OpaqueHandle, library: &AkMeshLibrary, images: &Buffer<Resource<AkVkMemory,ak_vk_memory_destroy>>) -> Unit {
        if plan.geometry != 0 {
            let region: VkBufferCopy = VkBufferCopy(0,0,plan.geometry);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,command,staging,geometry,1,as_raw(borrowed_ptr(&region)));
            ak_vk_buffer_barrier(api,command,geometry,0x1000,4,0x1000,6);
        }
        let mut regions: Buffer<VkBufferImageCopy> = buffer<VkBufferImageCopy>(1);
        for i in 0..len(images) {
            let start: U64 = plan.offsets[i];
            let zero_offset: VkOffset3D = VkOffset3D(0,0,0);
            if i == 0 {
                regions[0] = VkBufferImageCopy(start,0,0,VkImageSubresourceLayers(1,0,0,1),zero_offset,VkExtent3D(1,1,1));
            } else {
                let levels: &Buffer<AkTextureLevel> = &library.textures[i].levels;
                resize(&mut regions,len(levels));
                for j in 0..len(levels) {
                    let mip: AkTextureLevel = levels[j];
                    let extent: VkExtent3D = VkExtent3D(cast<U32>(mip.width),cast<U32>(mip.height),1);
                    regions[j] = VkBufferImageCopy(start+cast<U64>(mip.offset)*4,0,0,
                        VkImageSubresourceLayers(1,cast<U32>(j),0,1),zero_offset,extent);
                }
            }
            ak_vk_texture_upload(api,command,staging,resource_get(&images[i]).image,&regions);
        }
    }
}
