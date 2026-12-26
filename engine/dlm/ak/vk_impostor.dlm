module ak.vk_impostor
import ak.mesh
import ak.vk_compute
import ak.vk_oct_shader

native {
    unsafe fn ak_oct_barrier(api: &AkVkApi, cmd: OpaqueHandle, from_: U32, to: U32, source: U32, target: U32) -> Unit {
        let barrier: VkRtBarrier = VkRtBarrier(46,null<U8>(),source,target);
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,cmd,from_,to,0,1,
            handle_ptr<U8>(handle(as_raw(borrowed_ptr(&barrier)))),0,null<VkBufferMemoryBarrier>(),0,null<VkImageMemoryBarrier>());
    }

    unsafe fn ak_oct_bake(input: &Buffer<U32>, out: &mut Buffer<U32>) -> AkVkStatus {
        if len(input) == 0 || len(input)%21 != 0 || len(input)/21 > 50000 { return AkVkStatus(-1,"Invalid atlas geometry"); }
        return ak_oct_dispatch(input,out,len(input)/21,0);
    }

    unsafe fn ak_oct_dispatch(input: &Buffer<U32>, out: &mut Buffer<U32>, faces: USize, mode: USize) -> AkVkStatus {
        if faces == 0 || faces > 4194304 || len(input) > 32768000 { return AkVkStatus(-1,"Atlas limits"); }
        let first: USize = len(input);
        let count: USize = first+186624+93312;
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return loader.status; }
        let api: &AkVkApi = &loader.api;
        let mut device: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let mut status: AkVkStatus = ak_vk_device_open(api,resource_get_mut(&mut device),VkExtent2D(128,128),1,16);
        if status.result != 0 { return status; }
        let mut program: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,resource_get(&device).logical);
        let dev: &AkVkDevice = resource_get(&device);
        let mut owner: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,dev);
        let f: &mut AkVkFrame = resource_get_mut(&mut owner);
        status = ak_vk_create_commands(api,dev,f);
        if status.result != 0 { return status; }
        let map: Array<VkDescriptorSetLayoutBinding,1> = array<Array<VkDescriptorSetLayoutBinding,1>>(
            VkDescriptorSetLayoutBinding(0,7,1,32,null<OpaqueHandle>()));
        status = ak_vk_set_layout(api,dev.logical,slice(&map,0,1),&mut f.set_layout);
        if status.result != 0 { return status; }
        let code: Array<U32,6817> = ak_vk_oct_shader();
        status = ak_vk_compute_program(api,resource_get_mut(&mut program),f.set_layout,slice(&code,0,len(&code)));
        if status.result != 0 { return status; }
        let target: &AkVkRenderTarget = resource_get(&program);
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
        for i in 0..first { words[i] = input[i]; }
        for i in first..first+186624 { words[i] = 0; }
        status = ak_vk_mapped_sync(api,mem,false);
        if status.result != 0 { return status; }
        ak_vk_ssbo_descriptor(api,dev.logical,sets[0],0,mem.buffer_,bytes);
        let cmd: OpaqueHandle = f.commands;
        let start: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
        let result: I32 = call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&start)));
        if result != 0 { return AkVkStatus(result,"vkBeginCommandBuffer"); }
        call_trusted(vkCmdBindPipeline,api.cmdBindPipeline,cmd,1,target.pipeline);
        call_trusted(vkCmdBindDescriptorSets,api.cmdBindDescriptorSets,cmd,1,target.layout,0,1,data(&sets),0,null<U32>());
        for pass_ in 0..2 {
            let mut n: USize = faces*81;
            if pass_ == 1 { n = 11664; ak_oct_barrier(api,cmd,0x800,0x800,0x40,0x60); }
            let constants: Array<U32,4> = array<Array<U32,4>>(cast<U32>(faces),cast<U32>(first),
                cast<U32>(first+186624),cast<U32>(mode+pass_));
            call_trusted(vkCmdPushConstants,api.cmdPushConstants,cmd,target.layout,32,0,16,handle_ptr<U8>(handle(as_raw(borrowed_ptr(&constants)))));
            let rows: USize = (n+4194239)/4194240;
            call_trusted(vkCmdDispatch,api.cmdDispatch,cmd,cast<U32>((n+64*rows-1)/(64*rows)),cast<U32>(rows),1);
        }
        ak_oct_barrier(api,cmd,0x800,0x4000,0x40,0x2000);
        let ended: I32 = call_trusted(vkEndCommandBuffer,api.endCommandBuffer,f.commands);
        if ended != 0 { return AkVkStatus(ended,"vkEndCommandBuffer"); }
        let mut info: VkSubmitInfo = zero<VkSubmitInfo>();
        info.sType = 4;
        info.commandBufferCount = 1;
        info.pCommandBuffers = as_raw(borrowed_ptr(&f.commands));
        let sent: I32 = call_trusted(vkQueueSubmit,api.queueSubmit,dev.queue,1,as_raw(borrowed_ptr(&info)),f.fence);
        if sent != 0 { return AkVkStatus(sent,"vkQueueSubmit"); }
        let waited: I32 = call_trusted(vkWaitForFences,api.waitForFences,dev.logical,1,as_raw(borrowed_ptr(&f.fence)),
            1,U64(18446744073709551615));
        if waited != 0 { call_trusted(vkDeviceWaitIdle,dev.wait_idle,dev.logical); }
        if waited != 0 { return AkVkStatus(waited,"vkWaitForFences"); }
        status = ak_vk_mapped_sync(api,mem,true);
        if status.result != 0 { return status; }
        resize(out,93312);
        for i in 0..93312 { (*out)[i] = words[first+186624+i]; }
        return ak_vk_ok();
    }

    fn ak_oct_key(words: &Buffer<U32>) -> U64 {
        let mut key: U64 = 0x414b4f4300000001;
        for i in 0..len(words) { key = wrapping_mul(key ^ cast<U64>(words[i]),U64(1099511628211)); }
        return key;
    }

    fn ak_oct_encode(blocks: &Buffer<U32>, key: U64) -> Buffer<U8> {
        let mut bytes: Buffer<U8> = buffer<U8>(16+len(blocks)*4);
        let sum: U64 = ak_oct_key(blocks);
        for i in 0..8 {
            bytes[i] = cast<U8>((key >> cast<U64>(i*8)) & 255);
            bytes[i+8] = cast<U8>((sum >> cast<U64>(i*8)) & 255);
        }
        for i in 0..len(blocks) {
            let w: U32 = blocks[i];
            for j in 0..4 { bytes[16+4*i+j] = cast<U8>((w >> cast<U32>(8*j)) & 255); }
        }
        return move bytes;
    }

    fn ak_oct_decode(bytes: &Buffer<U8>, key: U64) -> Buffer<U32> {
        if len(bytes) != 373264 { return buffer<U32>(0); }
        let mut sum: U64 = 0;
        for i in 0..8 {
            if bytes[i] != cast<U8>((key >> cast<U64>(i*8)) & 255) { return buffer<U32>(0); }
            sum = sum | (cast<U64>(bytes[i+8]) << cast<U64>(8*i));
        }
        let mut words: Buffer<U32> = buffer<U32>(93312);
        for i in 0..93312 {
            let mut w: U32 = 0;
            for j in 0..4 { w = w | (cast<U32>(bytes[16+i*4+j]) << cast<U32>(8*j)); }
            words[i] = w;
        }
        if ak_oct_key(&words) != sum { return buffer<U32>(0); }
        return move words;
    }

    fn ak_oct_input(mesh: &AkMesh) -> Buffer<U32> {
        let mut input: Buffer<U32> = buffer<U32>(len(&mesh.indices)*7);
        for i in 0..len(&mesh.indices) {
            let v: AkMeshVertex = mesh.vertices[cast<USize>(mesh.indices[i])];
            input[i*7] = bits(v.position.x); input[i*7+1] = bits(v.position.y); input[i*7+2] = bits(v.position.z);
            input[i*7+3] = bits(v.normal.x); input[i*7+4] = bits(v.normal.y); input[i*7+5] = bits(v.normal.z);
            input[i*7+6] = bits(v.v);
        }
        return move input;
    }

    fn ak_oct_span(mesh: &AkMesh) -> F32 {
        return ak_geo_max_scalar(0.001,ak_geo_length(ak_geo_extents(mesh.bounds))*2.08);
    }

    // Vertex references are shared across triangles. A 256px mip already
    // oversamples each 48px view, bounding the size of the temporary SSBO.
    fn ak_oct_tree_input(mesh: &AkMesh, lib: &AkMeshLibrary) -> Buffer<U32> {
        let start: USize = len(&mesh.indices)/3*4;
        let mut words: Buffer<U32> = buffer<U32>(0);
        if start+len(&mesh.vertices)*9 > 31457280 { return move words; }
        resize(&mut words,start+len(&mesh.vertices)*9);
        let center: AkVec3 = ak_geo_center(mesh.bounds);
        let scale: F32 = 5.76/ak_oct_span(mesh);
        for i in 0..len(&mesh.vertices) {
            let at: USize = start+9*i;
            let v: AkMeshVertex = mesh.vertices[i];
            let p: AkVec3 = ak_geo_scale(ak_geo_subtract(v.position,center),scale);
            words[at] = bits(p.x); words[at+1] = bits(p.y+2.44); words[at+2] = bits(p.z);
            words[at+3] = bits(v.normal.x); words[at+4] = bits(v.normal.y); words[at+5] = bits(v.normal.z);
            words[at+6] = bits(v.u); words[at+7] = bits(F32(1.0)-v.v); words[at+8] = mesh.canopy.tint[i];
        }
        for j in 0..len(&mesh.ranges) {
            let r: AkMeshRange = mesh.ranges[j];
            let mat: AkMeshMaterial = lib.materials[r.material];
            let texture: &AkTexture = &lib.textures[mat.texture.index];
            if len(&texture.levels) == 0 { return buffer<U32>(0); }
            let mut mip: USize = 0;
            while mip+1 < len(&texture.levels) && (texture.levels[mip].width > 256 || texture.levels[mip].height > 256) { mip = mip+1; }
            let dim: AkTextureLevel = texture.levels[mip];
            let table: USize = len(&words);
            resize(&mut words,table+3+dim.width*dim.height);
            words[table] = cast<U32>(dim.width); words[table+1] = cast<U32>(dim.height); words[table+2] = bits(mat.surface.opacity);
            for k in 0..dim.width*dim.height { words[table+3+k] = texture.pixels[dim.offset+k]; }
            for k in 0..r.count/3 {
                let t: USize = r.first/3+k;
                for u in 0..3 { words[4*t+u] = cast<U32>(start)+mesh.indices[t*3+u]*9; }
                words[4*t+3] = cast<U32>(table);
            }
        }
        return move words;
    }

    fn ak_oct_tree(mesh: &AkMesh, lib: &AkMeshLibrary) -> Buffer<U32> {
        let key: U64 = mesh.canopy.key;
        let mut path: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/oct/tge1-"));
        ak_text_unsigned(&mut path,key);
        ak_text_append(&mut path,utf8_bytes(".akbc"));
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),373264);
        if file.status == 0 {
            let saved: Buffer<U32> = ak_oct_decode(&file.bytes,key);
            if len(&saved) != 0 { return move saved; }
        }
        let input: Buffer<U32> = ak_oct_tree_input(mesh,lib);
        let mut out: Buffer<U32> = buffer<U32>(0);
        if len(&input) == 0 { return move out; }
        unsafe {
            let status: AkVkStatus = ak_oct_dispatch(&input,&mut out,len(&mesh.indices)/3,2);
            if status.result != 0 { return buffer<U32>(0); }
        }
        if os_make_directories(utf8_bytes(".akcache/oct")) == 0 {
            let bytes: Buffer<U8> = ak_oct_encode(&out,key);
            os_file_write_atomic(slice(&path,0,len(&path)),slice(&bytes,0,len(&bytes)));
        }
        return move out;
    }

    fn ak_oct_atlas(mesh: &AkMesh) -> Buffer<U32> {
        let input: Buffer<U32> = ak_oct_input(mesh);
        let key: U64 = ak_oct_key(&input);
        let mut path: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/oct/"));
        ak_text_unsigned(&mut path,key);
        ak_text_append(&mut path,utf8_bytes(".akbc"));
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),373264);
        if file.status == 0 {
            let saved: Buffer<U32> = ak_oct_decode(&file.bytes,key);
            if len(&saved) != 0 { return move saved; }
        }
        let mut out: Buffer<U32> = buffer<U32>(0);
        unsafe {
            let status: AkVkStatus = ak_oct_bake(&input,&mut out);
            if status.result != 0 { return ak_pine_atlas(mesh); }
        }
        if os_make_directories(utf8_bytes(".akcache/oct")) == 0 {
            let bytes: Buffer<U8> = ak_oct_encode(&out,key);
            os_file_write_atomic(slice(&path,0,len(&path)),slice(&bytes,0,len(&bytes)));
        }
        return move out;
    }
}
