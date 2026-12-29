module ak.uploadprobe
import ak.vk_deferred

native {
    fn ranges() -> Unit {
        let a: VkMappedMemoryRange = ak_vk_stage_range(4100,256,384,4097);
        assert(a.offset == 256 && a.size == 3844);
        let b: VkMappedMemoryRange = ak_vk_stage_range(8192,64,4096,4100);
        assert(b.offset == 4096 && b.size == 64);
        let c: VkMappedMemoryRange = ak_vk_stage_range(18446744073709551615,256,18446744073709551614,18446744073709551615);
        assert(c.offset == U64(18446744073709551360) && c.size == 255);
        assert(ak_vk_stage_range(4096,64,0,4097).size == 0);
        assert(ak_vk_stage_range(4096,0,0,16).size == 0);
        let mut spare: USize = 0;
        assert(ak_vk_stage_target(0,0,&mut spare) == 0);
        assert(ak_vk_stage_target(128,18446744073709551615,&mut spare) == U64(18446744073709551615));
        for i in 0..15 { assert(ak_vk_stage_target(8388608,1024,&mut spare) == 8388608); }
        assert(ak_vk_stage_target(8388608,1024,&mut spare) == 65536);
    }

    unsafe fn send(api: &AkVkApi, device: &AkVkDevice, f: &mut AkVkDeferredFrame, tag: U32, bytes: U64) -> Unit {
        assert(!f.pending);
        assert(ak_vk_stage_reserve(api,device,&mut f.arena,&mut f.staging,&mut f.staging_bytes,bytes,3,false).result == 0);
        {
            let mem: &AkVkMemory = resource_get(&f.staging);
            let mut words: ForeignBuffer<U32> = foreign(handle_ptr<U32>(f.arena.mapping.address_),96);
            for i in 0..24 { words[i] = tag+cast<U32>(i); }
            words[24] = 0x40000000;
            words[25] = 0;
            words[26] = 1;
            assert(ak_vk_stage_sync(api,&f.arena,mem,0,108,false).result == 0);
            assert(ak_vk_stage_sync(api,&f.arena,mem,0,bytes+1,false).result != 0);
            let frame: &AkVkFrame = resource_get(&f.commands);
            assert(call_trusted(vkResetCommandPool,api.resetCommandPool,device.logical,frame.pool,0) == 0);
            let cmd: OpaqueHandle = frame.commands;
            let begin: VkCommandBufferBeginInfo = VkCommandBufferBeginInfo(42,null<U8>(),1,null<U8>());
            assert(call_trusted(vkBeginCommandBuffer,api.beginCommandBuffer,cmd,as_raw(borrowed_ptr(&begin))) == 0);
            let copy: VkBufferCopy = VkBufferCopy(0,256,108);
            call_trusted(vkCmdCopyBuffer,api.cmdCopyBuffer,cmd,mem.buffer_,mem.buffer_,1,as_raw(borrowed_ptr(&copy)));
            let barrier: VkBufferMemoryBarrier = VkBufferMemoryBarrier(44,null<U8>(),0x1000,0x2000,4294967295,4294967295,mem.buffer_,256,108);
            call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,cmd,0x1000,0x4000,0,0,null<U8>(),1,
                as_raw(borrowed_ptr(&barrier)),0,null<VkImageMemoryBarrier>());
            assert(call_trusted(vkEndCommandBuffer,api.endCommandBuffer,cmd) == 0);
        }
        f.post.lens_offset = 352;
        f.sun.destination = 256; f.sun.trace = true;
        f.vt.active = true; f.vt.feedback_offset = 360;
        assert(ak_vk_deferred_submit(api,device,f,ak_vk_null(),ak_vk_null()).result == 0);
        assert(f.pending);
        assert(ak_vk_stage_reserve(api,device,&mut f.arena,&mut f.staging,&mut f.staging_bytes,bytes+128,3,f.pending).result != 0);
    }

    unsafe fn slot(api: &AkVkApi, device: &AkVkDevice, f: &mut AkVkDeferredFrame) -> Unit {
        assert(ak_vk_create_commands(api,device,resource_get_mut(&mut f.commands)).result == 0);
        resize(&mut f.sun.words,788);
        resize(&mut f.vt.requests,1);
        resize(&mut f.vt.pages,1);
        resize(&mut f.vt.words,4);
    }

    unsafe fn check(api: &AkVkApi, f: &mut AkVkDeferredFrame, tag: U32) -> Unit {
        assert(ak_vk_deferred_wait(api,f,18446744073709551615).result == 0 && !f.pending);
        assert(f.post.focus == 2.0 && f.vt.requests[0] == 1 && f.vt.refine);
        for i in 0..24 { assert(f.sun.feedback[i] == tag+cast<U32>(i)); }
    }

    fn main() -> I32 {
        ranges();
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 1; }
        let api: &AkVkApi = &loader.api;
        let size: VkExtent2D = VkExtent2D(64,64);
        unsafe {
            let mut owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
            let device: &mut AkVkDevice = resource_get_mut(&mut owner);
            ak_ray_request(&mut device.rt,&loader.library,0);
            if ak_vk_device_open(api,device,size,1,1048576).result != 0 { return 2; }
            let mut x: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,false,0);
            let mut y: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,false,0);
            let a: &mut AkVkDeferredFrame = resource_get_mut(&mut x);
            let b: &mut AkVkDeferredFrame = resource_get_mut(&mut y);
            slot(api,device,a);
            slot(api,device,b);
            send(api,device,a,100,8388608);
            send(api,device,b,200,1024);
            let address_: OpaqueHandle = b.arena.mapping.address_;
            check(api,b,200);
            check(api,a,100);
            for i in 0..16 {
                send(api,device,a,300+cast<U32>(i),1024);
                send(api,device,b,400+cast<U32>(i),1024);
                check(api,a,300+cast<U32>(i));
                check(api,b,400+cast<U32>(i));
                assert(address_ == b.arena.mapping.address_);
            }
            assert(a.staging_bytes == 65536);
            send(api,device,a,999,1048576);
            assert(ak_vk_deferred_retire(api,a,18446744073709551615,false).result == 0);
            assert(a.sun.feedback[0] == 315 && !a.pending);
            send(api,device,b,888,4096);
        }
        return 0;
    }
}
