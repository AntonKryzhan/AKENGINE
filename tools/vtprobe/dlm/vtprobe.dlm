module ak.vtprobe
import ak.scene
import ak.vk_window
import std.native_os

native {
    fn vt_pattern(lib: &mut AkMeshLibrary, width: USize, height: USize, raw: Bool) -> Unit {
        let mut image: AkImage = AkImage(width,height,buffer<U32>(width*height),true);
        for y in 0..height {
            for x in 0..width {
                image.pixels[y*width+x] = ak_image_rgba(cast<U32>(x%256),cast<U32>(y%256),255,255);
            }
        }
        let tex: AkTexture = ak_texture_build_mode(move image,&lib.linear,raw);
        push(&mut lib.textures,move tex);
    }

    fn vt_quality() -> Bool {
        let mut q: AkVkQuality = zero<AkVkQuality>();
        q.target = 10000000;
        for i in 0..12 { ak_quality_sample(&mut q,10000000,false); }
        if q.level != 0 { return false; }
        ak_quality_sample(&mut q,90000000,false);
        if q.level != 0 { return false; }
        for i in 0..3 { ak_quality_sample(&mut q,23000000,false); }
        if q.level != 1 { return false; }
        for i in 0..8 { ak_quality_sample(&mut q,23000000,false); }
        if q.level != 1 { return false; }
        for i in 0..80 { ak_quality_sample(&mut q,16000000,true); }
        if q.level != 4 { return false; }
        let mut packet: AkGpuPacket = zero<AkGpuPacket>();
        resize(&mut packet.words,3114);
        let mut policy: AkGpuPolicy = zero<AkGpuPolicy>();
        ak_quality_lod(q,policy,&mut packet);
        if packet.words[3113] != bits(F32(5.0)) { return false; }
        policy.lod_override = true; packet.words[3113] = 0;
        ak_quality_lod(q,policy,&mut packet);
        if packet.words[3113] != 0 { return false; }
        for i in 0..240 { ak_quality_sample(&mut q,3000000,false); }
        return q.level == 0;
    }

    fn vt_pages() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.policy.virtual_mode = 1; lib.policy.upload_kb = 133;
        vt_pattern(&mut lib,257,131,false);
        vt_pattern(&mut lib,260,5,true);
        lib.materials[0].texture.index = 1;
        lib.materials[0].texture.clamp_ = true;
        lib.materials[0].maps.images[0] = 2;
        if !ak_vt_wanted(&lib,false,true) || ak_vt_wanted(&lib,true,true) || ak_vt_wanted(&lib,false,false) { return false; }
        let mut v: AkVkTiles = zero<AkVkTiles>();
        if !ak_vt_catalog(&mut v,&lib) || v.stats.virtual_count != 2 || v.upload_limit != 2 ||
            v.pools[0].demand != 7 || v.pools[1].demand != 6 || (v.words[4] >> 31) != 1 || v.words[5] == 0 { return false; }
        for i in 0..2 {
            v.pools[i].physical = i+1; v.pools[i].columns = 3;
            resize(&mut v.pools[i].owners,2);
        }
        v.stats.capacity = 4;
        ak_vt_pin(&mut v,&lib);
        ak_vt_schedule(&mut v,false,0.0);
        if v.stats.uploaded != 135200 || v.stats.streamed != 0 || v.maps[1].tail != 2 ||
            v.maps[2].tail != 3 || v.words[v.maps[1].meta+6] != ak_vt_address(0,3,0,0) { return false; }
        v.requests[0] = 7;
        ak_vt_schedule(&mut v,false,0.0);
        if v.stats.requests != 3 || v.stats.queued != 1 || v.stats.resident != 2 ||
            v.pages[0].slot == 0 || v.pages[1].slot == 0 || v.pages[2].slot != 0 { return false; }
        let keep: USize = v.pages[1].slot;
        v.requests[0] = 6;
        ak_vt_schedule(&mut v,false,0.0);
        if v.stats.hits != 1 || v.stats.evictions != 1 || v.pages[1].slot != keep || v.pages[2].slot == 0 ||
            v.pages[0].slot != 0 || v.words[cast<USize>(v.words[0])] != 0 { return false; }
        v.requests[0] = 7;
        ak_vt_schedule(&mut v,false,0.0);
        if !v.stats.pressure || v.stats.evictions != 0 || v.stats.queued != 1 || v.floor_mip == 0 { return false; }
        v.requests[0] = 128;
        ak_vt_schedule(&mut v,false,0.0);
        if len(&v.pools[0].copies) != 0 || len(&v.pools[1].copies) != 1 || v.stats.resident != 3 { return false; }
        let mut memory: VkPhysicalDeviceMemoryProperties = zero<VkPhysicalDeviceMemoryProperties>();
        memory.memoryHeapCount = 1; memory.memoryHeaps[0] = VkMemoryHeap(1073741824,1);
        let stats: AkPerfTextures = ak_vt_budget(&memory,lib.policy,2);
        return stats.limit == 67108864 && stats.heap == 1073741824;
    }

    unsafe fn vt_window() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        let mut t: AkEulerTransform = zero<AkEulerTransform>();
        t.position = AkVec3(0.0,1.5,0.0); t.scale = AkVec3(4.0,4.0,0.1);
        ak_ecs_set_transform(&mut world.entities[0],t);
        world.entities[0].components = 17;
        push(&mut lib.bindings,AkMeshBinding(3,0));
        lib.policy.virtual_mode = 1; lib.policy.texture_mb = 4; lib.policy.upload_kb = 133;
        vt_pattern(&mut lib,515,513,false);
        vt_pattern(&mut lib,263,259,true);
        lib.materials[0].texture.index = 1; lib.materials[0].maps.images[0] = 2;
        let mut owner: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let native_: Array<USize,5> = array<Array<USize,5>>(3,0,0,384,256);
        if ak_vk_window_open(&mut owner,native_,&lib).result != 0 { return false; }
        let live: &mut AkVkWindow = resource_get_mut(&mut owner[0]);
        let mut profile: AkProfile = zero<AkProfile>();
        ak_prof_open(&mut profile,0);
        let layer: AkUiLayer = zero<AkUiLayer>();
        let mut size: VkExtent2D = VkExtent2D(384,256);
        let camera: AkRasterCamera = ak_raster_camera(&world,384,256,true);
        let mut streamed: USize = 0;
        for frame in 0..22 {
            if frame == 7 {
                lib.materials[0].texture.clamp_ = true;
                live.swap[0].reload_textures = true;
            }
            if frame == 11 { size = VkExtent2D(352,241); }
            if frame == 14 {
                lib.policy.virtual_mode = 2;
                lib.policy.texture_mb = 8;
                live.swap[0].reload_textures = true;
            }
            if frame == 16 {
                lib.policy.virtual_mode = 1;
                live.swap[0].reload_textures = true;
            }
            let start: U64 = os_monotonic_ns();
            while true {
                let status: AkVkStatus = ak_vk_window_draw_profile(live,size,&world,camera,&lib,true,&layer,&mut profile);
                if status.result == 0 || status.result == 1000001003 { break; }
                if (status.result != 1 && status.result != 2) || os_monotonic_ns()-start > 10000000000 { return false; }
            }
            let stats: AkPerfTextures = profile.current.memory.textures;
            if stats.bytes > stats.limit || stats.streamed > 2 || stats.resident > stats.capacity { return false; }
            if frame == 14 || frame == 15 {
                if stats.virtual_count != 0 { return false; }
            } else if stats.virtual_count != 2 { return false; }
            streamed = streamed+stats.streamed;
            ak_prof_commit(&mut profile,1);
        }
        return ak_vk_window_poll(live,&mut profile,true).result == 0 && streamed > 0;
    }

    fn main() -> I32 {
        if !vt_quality() { return 3; }
        if !vt_pages() { return 4; }
        os_console(utf8_bytes("VT page tables, eviction, heap budgets, mip tails and adaptive quality OK\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--surface")) { return 2; }
            unsafe { if !vt_window() { return 5; } }
            os_console(utf8_bytes("VT color and raw maps, 22 WSI frames, hot reload, resize and mode changes OK\n"),false);
        }
        return 0;
    }
}
