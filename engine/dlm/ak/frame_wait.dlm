module ak.frame_wait
import ak.clock
import std.native_os
import std.native_library

native {
    trust "ak.frame_wait";
    extern "C" fn CreateWaitableTimerExW(attrs: Ptr<U8>, name: Ptr<U8>, flags: U32, access: U32) -> OpaqueHandle from "ak.frame_wait" guarantees(NoUnwind);
    extern "C" fn SetWaitableTimer(timer: OpaqueHandle, due: Ptr<I64>, period: I32, apc: Ptr<U8>, context: Ptr<U8>, resume: I32) -> I32 from "ak.frame_wait" guarantees(NoUnwind);
    extern "C" fn MsgWaitForMultipleObjectsEx(count: U32, list: Ptr<OpaqueHandle>, ms: U32, mask: U32, flags: U32) -> U32 from "ak.frame_wait" guarantees(NoUnwind);
    extern "C" fn AkTimerCloseHandle(timer: OpaqueHandle) -> I32 from "ak.frame_wait" guarantees(NoUnwind);

    record AkFrameTimer repr(C) {
        kernel: OsLibrary; ui: OsLibrary; token: OpaqueHandle;
        arm: RawFnPtr; wait: RawFnPtr; close: FnPtr<OpaqueHandle,I32>;
    }

    unsafe fn ak_frame_timer_close(timer: &mut AkFrameTimer) -> Unit guarantees(NoUnwind) {
        call_trusted(AkTimerCloseHandle,timer.close,timer.token);
    }
    record AkFrameWait repr(C) { timers: Buffer<Resource<AkFrameTimer,ak_frame_timer_close>>; }

    // The DLM Win32 timed poll waits for a GetTickCount change even for 1 ms.
    // Use one auto-reset timer per window. Never change system timer resolution.
    fn ak_frame_wait_open() -> AkFrameWait {
        let mut result: AkFrameWait = zero<AkFrameWait>();
        if !os_path_separator(U8(92)) { return move result; }
        let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
        let ui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
        if !os_library_is_open(&kernel) || !os_library_is_open(&ui) { return move result; }
        unsafe {
            let create: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("CreateWaitableTimerExW"));
            let arm: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("SetWaitableTimer"));
            let close: RawFnPtr = os_library_procedure(&kernel,utf8_bytes("CloseHandle"));
            let wait: RawFnPtr = os_library_procedure(&ui,utf8_bytes("MsgWaitForMultipleObjectsEx"));
            if create == zero<RawFnPtr>() || arm == zero<RawFnPtr>() || wait == zero<RawFnPtr>() ||
                close == zero<RawFnPtr>() { return move result; }
            let mut token: OpaqueHandle = call_trusted(CreateWaitableTimerExW,create,null<U8>(),null<U8>(),2,0x100002);
            if token == handle(null<U8>()) {
                token = call_trusted(CreateWaitableTimerExW,create,null<U8>(),null<U8>(),0,0x100002);
            }
            if token != handle(null<U8>()) {
                let timer: AkFrameTimer = AkFrameTimer(move kernel,move ui,token,arm,wait,fn_ptr_cast<FnPtr<OpaqueHandle,I32>>(close));
                let owner: Resource<AkFrameTimer,ak_frame_timer_close> = resource(move timer);
                push(&mut result.timers,move owner);
            }
        }
        return move result;
    }

    // Respect the next fixed step without adding a full sleep after rendering.
    fn ak_frame_tick_deadline(last: U64, timing: AkFrameTiming, rate: F64) -> U64 {
        if rate <= 0.0 || timing.fixed_delta <= 0.0 { return 0; }
        let left: F64 = (timing.fixed_delta-timing.accumulator)/rate;
        if !is_finite(left) || left > 0.1 { return 0; }
        if left <= 0.0 { return last; }
        // DLM checks for an exact integer on cast. Round the remaining interval
        // up to a whole nanosecond so the timer never wakes before the tick.
        return saturating_add(last,cast<U64>(ceil(left*1000000000.0)));
    }

    fn ak_frame_wait_ns(ms: USize, deadline: U64, now: U64) -> U64 {
        let delay: U64 = cast<U64>(ms)*1000000;
        if deadline == 0 { return delay; }
        let left: U64 = saturating_sub(deadline,now);
        if left < delay { return left; }
        return delay;
    }

    fn ak_frame_poll(window: &Window, clock: &AkFrameWait, ms: USize, deadline: U64) -> Array<U64,4> {
        if ms == 0 { return window_poll(window,0); }
        // Drain DLM's buffered events before waiting on the Win32 queue.
        let event: Array<U64,4> = window_poll(window,0);
        if event[0] != 0 { return event; }
        let ns: U64 = ak_frame_wait_ns(ms,deadline,os_monotonic_ns());
        if ns == 0 { return event; }
        let timeout: USize = cast<USize>((ns+999999)/1000000);
        if len(&clock.timers) != 0 {
            unsafe {
                let timer: &AkFrameTimer = resource_get(&clock.timers[0]);
                let due: I64 = -cast<I64>((ns+99)/100);
                let token: OpaqueHandle = timer.token;
                if call_trusted(SetWaitableTimer,timer.arm,token,as_raw(borrowed_ptr(&due)),0,null<U8>(),null<U8>(),0) != 0 {
                    // QS_ALLINPUT | MWMO_INPUTAVAILABLE also catches input that arrived while arming.
                    let rc: U32 = call_trusted(MsgWaitForMultipleObjectsEx,timer.wait,1,as_raw(borrowed_ptr(&token)),
                        cast<U32>(timeout)+2,0x04ff,4);
                    if rc != 0xffffffff { return window_poll(window,0); }
                }
            }
        }
        return window_poll(window,timeout);
    }
}
