module ak.cacheprobe
import ak.vk_render
import ak.vk_compute
import ak.vk_oct_shader

native {
    unsafe fn ak_probe_pipeline_cache(api: &AkVkApi, warm: Bool) -> I32 {
        let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut owner);
        let size: VkExtent2D = VkExtent2D(64,64);
        if ak_vk_device_open(api,device,size,1,16).result != 0 { return 2; }
        if device.cache.handle_ == ak_vk_null() || (warm && device.cache.seed_bytes < 32) { return 3; }

        let extent: VkExtent3D = VkExtent3D(64,64,1);
        let mut color: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        let mut depth: Resource<AkVkMemory,ak_vk_memory_destroy> = ak_vk_memory_owner(api,device);
        if ak_vk_image(api,device,resource_get_mut(&mut color),extent,43,1,0x11,1).result != 0 ||
            ak_vk_image(api,device,resource_get_mut(&mut depth),extent,device.adapter.depth_format,1,0x20,2).result != 0 { return 4; }
        let mut frame: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,device);
        let vk: &mut AkVkFrame = resource_get_mut(&mut frame);
        if vk.pipeline_cache != device.cache.handle_ ||
            ak_vk_pass(api,device,vk,size,resource_get(&color).view,resource_get(&depth).view).result != 0 ||
            ak_vk_layout(api,vk).result != 0 || ak_vk_shader_modules(api,vk).result != 0 ||
            ak_vk_graphics(api,vk,size,false).result != 0 { return 5; }

        let mut compute: Resource<AkVkFrame,ak_vk_frame_destroy> = ak_vk_frame_owner(api,device);
        let slot: &mut AkVkFrame = resource_get_mut(&mut compute);
        let map: Array<VkDescriptorSetLayoutBinding,1> = array<Array<VkDescriptorSetLayoutBinding,1>>(
            VkDescriptorSetLayoutBinding(0,7,1,32,null<OpaqueHandle>()));
        if ak_vk_set_layout(api,device.logical,slice(&map,0,1),&mut slot.set_layout).result != 0 { return 6; }
        let mut program: Resource<AkVkRenderTarget,ak_vk_target_destroy> = ak_vk_target_owner(api,device);
        let code: Array<U32,7206> = ak_vk_oct_shader();
        if resource_get(&program).pipeline_cache != device.cache.handle_ { return 7; }
        if ak_vk_compute_program(api,resource_get_mut(&mut program),slot.set_layout,slice(&code,0,len(&code))).result != 0 { return 7; }
        if !ak_vk_cache_store(api,device.logical,&device.cache) { return 8; }

        let path: Buffer<U8> = ak_vk_cache_path(&device.cache,false);
        let mut read: OsRead = os_file_read(slice(&path,0,len(&path)),67108888);
        let n: USize = len(&read.bytes);
        if read.status != 0 || !ak_vk_cache_valid(&device.cache,slice(&read.bytes,0,n)) { return 9; }
        if ak_vk_cache_valid(&device.cache,slice(&read.bytes,0,n-1)) { return 10; }
        let mut wrong: AkVkCache = device.cache;
        wrong.driver = wrong.driver ^ 1;
        if ak_vk_cache_valid(&wrong,slice(&read.bytes,0,n)) { return 11; }
        wrong = device.cache; wrong.uuid[0] = wrong.uuid[0] ^ 1;
        if ak_vk_cache_valid(&wrong,slice(&read.bytes,0,n)) { return 12; }
        wrong = device.cache; wrong.chip = wrong.chip ^ 1;
        if ak_vk_cache_valid(&wrong,slice(&read.bytes,0,n)) { return 13; }
        read.bytes[16] = read.bytes[16] ^ 1;
        if ak_vk_cache_valid(&device.cache,slice(&read.bytes,0,n)) { return 14; }
        return 0;
    }

    fn main() -> I32 {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 1; }
        unsafe {
            let first: I32 = ak_probe_pipeline_cache(&loader.api,false);
            if first != 0 { return first; }
            let second: I32 = ak_probe_pipeline_cache(&loader.api,true);
            if second != 0 { return second+20; }
        }
        print("Vulkan pipeline cache OK");
        return 0;
    }
}
