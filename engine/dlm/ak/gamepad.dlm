module ak.gamepad
import ak.numerics
import std.native_library
import std.native_os

native {
    trust "ak.controller";
    extern "C" fn XInputGetState(user: U32, out: Ptr<U8>) -> U32 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_InitSubSystem(flags: U32) -> I32 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_QuitSubSystem(flags: U32) -> Unit from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_NumJoysticks() -> I32 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_IsGameController(index: I32) -> I32 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerOpen(index: I32) -> OpaqueHandle from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerClose(pad: OpaqueHandle) -> Unit from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerGetAttached(pad: OpaqueHandle) -> I32 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerUpdate() -> Unit from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerGetButton(pad: OpaqueHandle, button: I32) -> U8 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_GameControllerGetAxis(pad: OpaqueHandle, axis: I32) -> I16 from "ak.controller" guarantees(NoUnwind);
    extern "C" fn SDL_PumpEvents() -> Unit from "ak.controller" guarantees(NoUnwind);

    record AkPadSample repr(C) { port: U32; buttons: U32; lx: F32; ly: F32; rx: F32; ry: F32; lt: F32; rt: F32; }
    record AkPadCleanup repr(C) { close: FnPtr<OpaqueHandle,Unit>; quit: FnPtr<U32,Unit>; }
    record AkPadDriver repr(C) {
        library: OsLibrary; pad: OpaqueHandle; port: U32; wanted: U32; refresh: U64;
        api: Array<RawFnPtr,11>; bytes: Buffer<U8>; teardown: Buffer<AkPadCleanup>;
    }

    fn ak_pad_release(api: AkPadCleanup, pad: OpaqueHandle) -> Unit guarantees(NoUnwind) {
        unsafe {
            if pad != handle(null<U8>()) { call_trusted(SDL_GameControllerClose,api.close,pad); }
            call_trusted(SDL_QuitSubSystem,api.quit,0x2000);
        }
    }
    fn ak_pad_teardown(d: &mut AkPadDriver) -> Unit guarantees(NoUnwind) {
        for i in 0..len(&d.teardown) { ak_pad_release(d.teardown[i],d.pad); }
    }
    unsafe fn ak_pad_close(d: &mut AkPadDriver) -> Unit guarantees(NoUnwind) { ak_pad_teardown(d); }
    record AkPadDevice repr(C) { driver: Buffer<Resource<AkPadDriver,ak_pad_close>>; attempted: Bool; }

    unsafe fn ak_pad_open(device: &mut AkPadDevice) -> Bool {
        let win: Bool = os_path_separator(U8(92));
        let libraries: Array<Utf8,4> = array<Array<Utf8,4>>("xinput1_4.dll","xinput1_3.dll","xinput9_1_0.dll","libSDL2-2.0.so.0");
        for i in 0..4 {
            if (i < 3) != win { continue; }
            let lib: OsLibrary = os_open_system_library(utf8_bytes(libraries[i]));
            if !os_library_is_open(&lib) { continue; }
            let mut d: AkPadDriver = AkPadDriver(move lib,handle(null<U8>()),0,0,0,zero<Array<RawFnPtr,11>>(),buffer<U8>(16),buffer<AkPadCleanup>(0));
            if win {
                d.api[0] = os_library_procedure(&d.library,utf8_bytes("XInputGetState"));
                if d.api[0] == zero<RawFnPtr>() { continue; }
            } else {
                let names: Array<Utf8,11> = array<Array<Utf8,11>>("SDL_InitSubSystem","SDL_QuitSubSystem","SDL_NumJoysticks",
                    "SDL_IsGameController","SDL_GameControllerOpen","SDL_GameControllerClose","SDL_GameControllerGetAttached",
                    "SDL_GameControllerUpdate","SDL_GameControllerGetButton","SDL_GameControllerGetAxis","SDL_PumpEvents");
                for j in 0..11 {
                    d.api[j] = os_library_procedure(&d.library,utf8_bytes(names[j]));
                    if d.api[j] == zero<RawFnPtr>() { return false; }
                }
                if call_trusted(SDL_InitSubSystem,d.api[0],0x2000) != 0 { return false; }
                push(&mut d.teardown,AkPadCleanup(fn_ptr_cast<FnPtr<OpaqueHandle,Unit>>(d.api[5]),fn_ptr_cast<FnPtr<U32,Unit>>(d.api[1])));
            }
            let owner: Resource<AkPadDriver,ak_pad_close> = resource(move d);
            push(&mut device.driver,move owner);
            return true;
        }
        return false;
    }

    fn ak_pad_axis(v: I16) -> F32 {
        if v < 0 { return cast<F32>(v)/32768.0; }
        return cast<F32>(v)/32767.0;
    }
    fn ak_pad_xinput(port: U32, bytes: &Buffer<U8>) -> AkPadSample {
        if len(bytes) < 16 { return zero<AkPadSample>(); }
        let bits_: U32 = cast<U32>(read_le<U16>(bytes,4));
        let buttons: U32 = ((bits_ >> 12) & 15) | ((bits_ >> 4) & 48) | ((bits_ & 32) << 1) |
            ((bits_ & 16) << 3) | ((bits_ & 192) << 2) | ((bits_ & 12) << 8) | ((bits_ & 3) << 12);
        return AkPadSample(port,buttons,ak_pad_axis(read_le<I16>(bytes,8)),ak_pad_axis(read_le<I16>(bytes,10)),
            ak_pad_axis(read_le<I16>(bytes,12)),ak_pad_axis(read_le<I16>(bytes,14)),cast<F32>(bytes[6])/255.0,cast<F32>(bytes[7])/255.0);
    }

    unsafe fn ak_pad_sample(d: &mut AkPadDriver, wanted: U32, now: U64) -> AkPadSample {
        if wanted != d.wanted {
            d.wanted = wanted; d.port = 0; d.refresh = 0;
            if d.pad != handle(null<U8>()) { call_trusted(SDL_GameControllerClose,d.api[5],d.pad); d.pad = handle(null<U8>()); }
        }
        if d.port == 0 && now < d.refresh { return zero<AkPadSample>(); }
        if len(&d.teardown) == 0 {
            for i in 1..5 {
                let port: U32 = cast<U32>(i);
                if (d.port != 0 && d.port != port) || (wanted != 0 && wanted != port) { continue; }
                if call_trusted(XInputGetState,d.api[0],port-1,data(&mut d.bytes)) == 0 {
                    d.port = port; return ak_pad_xinput(port,&d.bytes);
                }
            }
            d.port = 0; d.refresh = now+500000000;
            return zero<AkPadSample>();
        }
        call_trusted(SDL_PumpEvents,d.api[10]);
        call_trusted(SDL_GameControllerUpdate,d.api[7]);
        if d.port != 0 && call_trusted(SDL_GameControllerGetAttached,d.api[6],d.pad) == 0 {
            call_trusted(SDL_GameControllerClose,d.api[5],d.pad); d.pad = handle(null<U8>()); d.port = 0;
        }
        if d.port == 0 {
            let count: I32 = call_trusted(SDL_NumJoysticks,d.api[2]);
            let mut index: I32 = 0; let mut port: U32 = 0;
            while index < count && port < 4 {
                if call_trusted(SDL_IsGameController,d.api[3],index) != 0 {
                    port = port+1;
                    if wanted == 0 || wanted == port {
                        d.pad = call_trusted(SDL_GameControllerOpen,d.api[4],index);
                        if d.pad != handle(null<U8>()) { d.port = port; break; }
                    }
                }
                index = index+1;
            }
            if d.port == 0 { d.refresh = now+500000000; return zero<AkPadSample>(); }
        }
        let map_: Array<I32,14> = array<Array<I32,14>>(0,1,2,3,9,10,4,6,7,8,13,14,11,12);
        let mut buttons: U32 = 0;
        for i in 0..14 {
            if call_trusted(SDL_GameControllerGetButton,d.api[8],d.pad,map_[i]) != 0 { buttons = buttons | (U32(1) << cast<U32>(i)); }
        }
        let mut axes: Array<F32,6> = zero<Array<F32,6>>();
        for i in 0..6 { axes[i] = ak_pad_axis(call_trusted(SDL_GameControllerGetAxis,d.api[9],d.pad,cast<I32>(i))); }
        return AkPadSample(d.port,buttons,axes[0],-axes[1],axes[2],-axes[3],axes[4],axes[5]);
    }

    fn ak_pad_poll(device: &mut AkPadDevice, wanted: U32, now: U64) -> AkPadSample {
        unsafe {
            if !device.attempted { device.attempted = true; ak_pad_open(device); }
            if len(&device.driver) > 0 { return ak_pad_sample(resource_get_mut(&mut device.driver[0]),wanted,now); }
        }
        return zero<AkPadSample>();
    }
}
