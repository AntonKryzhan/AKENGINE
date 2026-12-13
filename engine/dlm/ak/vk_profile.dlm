module ak.vk_profile
import ak.profile
import ak.vk_memory

native {
    record AkVkTimer repr(C) {
        device: OpaqueHandle; pool: OpaqueHandle; bits: U32; period: F32;
        destroy: FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>;
    }
    unsafe fn ak_vk_timer_destroy(timer: &mut AkVkTimer) -> Unit guarantees(NoUnwind) {
        call_trusted(vkDestroyQueryPool,timer.destroy,timer.device,timer.pool,null<U8>());
    }
    fn ak_vk_timer_delta(a: U64, b: U64, width: U32, period: F32) -> U64 {
        if width == 0 || width > 64 || !is_finite(period) || period <= 0.0 { return 0; }
        let mut ticks: U64 = wrapping_sub(b,a);
        if width < 64 { ticks = ticks & ((U64(1) << cast<U64>(width))-1); }
        let ns: F64 = cast<F64>(ticks)*cast<F64>(period);
        if ns >= 18446744073709551616.0 { return 0; }
        return cast<U64>(floor(ns+0.5));
    }
    unsafe fn ak_vk_timer_begin(api: &AkVkApi, device: &AkVkDevice, timers: &mut Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>,
        cmd: OpaqueHandle, perf: &mut AkPerfDraw, steps: USize) -> Unit {
        ak_vk_timer_begin_auto(api,device,timers,cmd,perf,steps,false);
    }

    unsafe fn ak_vk_timer_begin_auto(api: &AkVkApi, device: &AkVkDevice, timers: &mut Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>,
        cmd: OpaqueHandle, perf: &mut AkPerfDraw, steps: USize, auto_: Bool) -> Unit {
        if perf.serial == 0 && !auto_ { return; }
        let g: &mut AkPerfGpu = &mut perf.gpu;
        g.serial = perf.serial; g.status = 1; g.count = 0; g.total = 0;
        if steps == 0 || steps > 64 { g.status = -1; return; }
        let adapter: AkVkAdapter = device.adapter;
        if adapter.timestamp_bits == 0 || adapter.timestamp_bits > 64 || !is_finite(adapter.timestamp_period) ||
            adapter.timestamp_period <= 0.0 || api.createQueryPool == zero<RawFnPtr>() || api.destroyQueryPool == zero<RawFnPtr>() ||
            api.cmdResetQueryPool == zero<RawFnPtr>() || api.cmdWriteTimestamp == zero<RawFnPtr>() ||
            api.getQueryPoolResults == zero<RawFnPtr>() { return; }
        if len(&*timers) == 0 {
            let info: VkQueryPoolCreateInfo = VkQueryPoolCreateInfo(11,null<U8>(),0,2,65,0);
            let mut pool: OpaqueHandle = ak_vk_null();
            let status: I32 = call_trusted(vkCreateQueryPool,api.createQueryPool,device.logical,as_raw(borrowed_ptr(&info)),
                null<U8>(),as_raw(borrowed_ptr(&mut pool)));
            if status != 0 { g.status = -2; return; }
            push(timers,resource(AkVkTimer(device.logical,pool,adapter.timestamp_bits,adapter.timestamp_period,
                fn_ptr_cast<FnPtr<OpaqueHandle,OpaqueHandle,Ptr<U8>,Unit>>(api.destroyQueryPool))));
        }
        let pool: OpaqueHandle = resource_get(&timers[0]).pool;
        call_trusted(vkCmdResetQueryPool,api.cmdResetQueryPool,cmd,pool,0,cast<U32>(steps+1));
        call_trusted(vkCmdWriteTimestamp,api.cmdWriteTimestamp,cmd,1,pool,0);
        g.status = 2;
    }
    unsafe fn ak_vk_timer_mark(api: &AkVkApi, cmd: OpaqueHandle, timers: &Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>,
        g: &mut AkPerfGpu, group: USize) -> Unit {
        if g.status != 2 || g.count >= 64 { return; }
        g.ids[g.count] = group;
        g.count = g.count+1;
        call_trusted(vkCmdWriteTimestamp,api.cmdWriteTimestamp,cmd,0x2000,resource_get(&timers[0]).pool,cast<U32>(g.count));
    }

    // Only read after the submission fence has completed, without VK_QUERY_RESULT_WAIT_BIT.
    unsafe fn ak_vk_timer_collect(api: &AkVkApi, timers: &Buffer<Resource<AkVkTimer,ak_vk_timer_destroy>>, g: &mut AkPerfGpu) -> Unit {
        if g.status != 2 || len(timers) == 0 { return; }
        let timer: &AkVkTimer = resource_get(&timers[0]);
        let mut stamps: Array<U64,65> = zero<Array<U64,65>>();
        let count: USize = g.count+1;
        let status: I32 = call_trusted(vkGetQueryPoolResults,api.getQueryPoolResults,timer.device,timer.pool,0,cast<U32>(count),
            count*8,as_raw(borrowed_ptr(&mut stamps[0])),8,1);
        if status != 0 { g.status = -3; return; }
        g.total = 0;
        for i in 0..g.count {
            g.ns[i] = ak_vk_timer_delta(stamps[i],stamps[i+1],timer.bits,timer.period);
            g.total = saturating_add(g.total,g.ns[i]);
        }
        g.status = 3;
    }
    fn ak_vk_prof_allocation(m: &mut AkPerfMemory, a: &AkVkMemory) -> Unit {
        if a.bytes == 0 { return; }
        m.blocks = m.blocks+1; m.vk = m.vk+a.bytes;
        if (a.flags & U32(1)) != 0 { m.local = m.local+a.bytes; }
        if (a.flags & U32(2)) != 0 { m.host = m.host+a.bytes; }
        if a.image != ak_vk_null() { m.images = m.images+a.bytes; }
        else { m.buffers = m.buffers+a.bytes; }
    }
}
