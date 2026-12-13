module ak.sound_device
import std.native_library
import std.native_os

native {
    trust "ak.pcm";
    record AkWaveHeader repr(C) {
        data_: OpaqueHandle; bytes: U32; recorded: U32; user: USize; flags: U32;
        loops: U32; next: OpaqueHandle; reserved: USize;
    }
    extern "C" fn waveOutOpen(out: Ptr<OpaqueHandle>, id: U32, fmt: Ptr<U8>, callback: USize, user: USize, flags: U32) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn waveOutPrepareHeader(dev: OpaqueHandle, h: Ptr<AkWaveHeader>, bytes: U32) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn waveOutUnprepareHeader(dev: OpaqueHandle, h: Ptr<AkWaveHeader>, bytes: U32) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn waveOutWrite(dev: OpaqueHandle, h: Ptr<AkWaveHeader>, bytes: U32) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn waveOutReset(dev: OpaqueHandle) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn waveOutClose(dev: OpaqueHandle) -> U32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn snd_pcm_open(out: Ptr<OpaqueHandle>, name: Ptr<U8>, stream: I32, flags: I32) -> I32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn snd_pcm_set_params(dev: OpaqueHandle, fmt: I32, access: I32, channels: U32, rate: U32, resample: I32, latency: U32) -> I32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn snd_pcm_writei(dev: OpaqueHandle, pcm: Ptr<U8>, frames: USize) -> I64 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn snd_pcm_recover(dev: OpaqueHandle, status: I32, silent: I32) -> I32 from "ak.pcm" guarantees(NoUnwind);
    extern "C" fn snd_pcm_close(dev: OpaqueHandle) -> I32 from "ak.pcm" guarantees(NoUnwind);

    // Buffer storage is stable until unprepare, including when a session moves.
    record AkPcmSlot repr(C) { header: Buffer<AkWaveHeader>; bytes: Buffer<U8>; prepared: Bool; }
    record AkWinClose repr(C) {
        reset: FnPtr<OpaqueHandle,U32>; unprepare: FnPtr<OpaqueHandle,Ptr<AkWaveHeader>,U32,U32>;
        close: FnPtr<OpaqueHandle,U32>; size: U32;
    }
    record AkPcmDriver repr(C) {
        library: OsLibrary; dev: OpaqueHandle; win: Bool; ring: Buffer<AkPcmSlot>; at: USize;
        prepare: RawFnPtr; release: RawFnPtr; write: RawFnPtr; reset: RawFnPtr; close: RawFnPtr;
        windows: Buffer<AkWinClose>; alsa: Buffer<FnPtr<OpaqueHandle,I32>>;
        pending: USize; dropped: U64; recovered: U64;
    }
    fn ak_pcm_unprepare(win: AkWinClose, dev: OpaqueHandle, slot: &mut AkPcmSlot) -> Unit guarantees(NoUnwind) {
        if slot.prepared {
            unsafe { call_trusted(waveOutUnprepareHeader,win.unprepare,dev,data(&mut slot.header),win.size); }
        }
    }
    fn ak_pcm_release_ring(win: AkWinClose, dev: OpaqueHandle, ring: &mut Buffer<AkPcmSlot>) -> Unit guarantees(NoUnwind) {
        unsafe { call_trusted(waveOutReset,win.reset,dev); }
        for i in 0..len(&*ring) { ak_pcm_unprepare(win,dev,&mut (*ring)[i]); }
        unsafe { call_trusted(waveOutClose,win.close,dev); }
    }
    fn ak_pcm_release_alsa(close: FnPtr<OpaqueHandle,I32>, dev: OpaqueHandle) -> Unit guarantees(NoUnwind) {
        unsafe { call_trusted(snd_pcm_close,close,dev); }
    }
    fn ak_pcm_release(d: &mut AkPcmDriver) -> Unit guarantees(NoUnwind) {
        for j in 0..len(&d.windows) { ak_pcm_release_ring(d.windows[j],d.dev,&mut d.ring); }
        for j in 0..len(&d.alsa) { ak_pcm_release_alsa(d.alsa[j],d.dev); }
    }
    unsafe fn ak_pcm_close(d: &mut AkPcmDriver) -> Unit guarantees(NoUnwind) {
        if d.dev != handle(null<U8>()) { ak_pcm_release(d); d.dev = handle(null<U8>()); }
    }
    record AkOutput repr(C) { devices: Buffer<Resource<AkPcmDriver,ak_pcm_close>>; status: I32; }

    unsafe fn ak_pcm_open(out: &mut AkOutput) -> I32 {
        if len(&out.devices) != 0 { return 0; }
        let win: Bool = os_path_separator(U8(92));
        let mut name: Utf8 = "libasound.so.2";
        if win { name = "winmm.dll"; }
        let lib: OsLibrary = os_open_system_library(utf8_bytes(name));
        if !os_library_is_open(&lib) { return -71; }
        let none: RawFnPtr = zero<RawFnPtr>();
        let mut d: AkPcmDriver = AkPcmDriver(move lib,handle(null<U8>()),win,buffer<AkPcmSlot>(0),0,none,none,none,none,none,buffer<AkWinClose>(0),buffer<FnPtr<OpaqueHandle,I32>>(0),0,0,0);
        let mut dev: OpaqueHandle = handle(null<U8>());
        if win {
            let open_: RawFnPtr = os_library_procedure(&d.library,utf8_bytes("waveOutOpen"));
            d.prepare = os_library_procedure(&d.library,utf8_bytes("waveOutPrepareHeader"));
            d.release = os_library_procedure(&d.library,utf8_bytes("waveOutUnprepareHeader"));
            d.write = os_library_procedure(&d.library,utf8_bytes("waveOutWrite"));
            d.reset = os_library_procedure(&d.library,utf8_bytes("waveOutReset"));
            d.close = os_library_procedure(&d.library,utf8_bytes("waveOutClose"));
            if open_ == none || d.prepare == none || d.release == none || d.write == none || d.reset == none || d.close == none { return -72; }
            push(&mut d.windows,AkWinClose(fn_ptr_cast<FnPtr<OpaqueHandle,U32>>(d.reset),
                fn_ptr_cast<FnPtr<OpaqueHandle,Ptr<AkWaveHeader>,U32,U32>>(d.release),fn_ptr_cast<FnPtr<OpaqueHandle,U32>>(d.close),cast<U32>(size_of<AkWaveHeader>())));
            for i in 0..12 { push(&mut d.ring,AkPcmSlot(buffer<AkWaveHeader>(1),buffer<U8>(4096),false)); }
            let mut fmt: Buffer<U8> = buffer<U8>(18);
            write_le<U16>(&mut fmt,0,1); write_le<U16>(&mut fmt,2,2);
            write_le<U32>(&mut fmt,4,48000); write_le<U32>(&mut fmt,8,192000);
            write_le<U16>(&mut fmt,12,4); write_le<U16>(&mut fmt,14,16);
            let result: U32 = call_trusted(waveOutOpen,open_,as_raw(borrowed_ptr(&mut dev)),4294967295,data(&mut fmt),0,0,0);
            if result != 0 { return cast<I32>(result); }
        } else {
            let open_: RawFnPtr = os_library_procedure(&d.library,utf8_bytes("snd_pcm_open"));
            d.prepare = os_library_procedure(&d.library,utf8_bytes("snd_pcm_set_params"));
            d.write = os_library_procedure(&d.library,utf8_bytes("snd_pcm_writei"));
            d.reset = os_library_procedure(&d.library,utf8_bytes("snd_pcm_recover"));
            d.close = os_library_procedure(&d.library,utf8_bytes("snd_pcm_close"));
            if open_ == none || d.prepare == none || d.write == none || d.reset == none || d.close == none { return -72; }
            push(&mut d.alsa,fn_ptr_cast<FnPtr<OpaqueHandle,I32>>(d.close));
            push(&mut d.ring,AkPcmSlot(buffer<AkWaveHeader>(0),buffer<U8>(32768),false));
            let result: I32 = call_trusted(snd_pcm_open,open_,as_raw(borrowed_ptr(&mut dev)),data(utf8_bytes("default\0")),0,1);
            if result < 0 { return result; }
            let status: I32 = call_trusted(snd_pcm_set_params,d.prepare,dev,2,3,2,48000,1,64000);
            if status < 0 { call_trusted(snd_pcm_close,d.close,dev); return status; }
        }
        d.dev = dev;
        let owner: Resource<AkPcmDriver,ak_pcm_close> = resource(move d);
        push(&mut out.devices,move owner);
        return 0;
    }

    unsafe fn ak_pcm_submit(d: &mut AkPcmDriver, bytes: Slice<U8>) -> I32 {
        if len(bytes) == 0 { return 0; }
        if len(bytes)%4 != 0 || len(bytes) > 4096 { return -73; }
        let slot: &mut AkPcmSlot = &mut d.ring[d.at];
        if d.win {
            let size: U32 = cast<U32>(size_of<AkWaveHeader>());
            if slot.prepared {
                let r: U32 = call_trusted(waveOutUnprepareHeader,d.release,d.dev,data(&mut slot.header),size);
                if r == 33 { d.dropped = d.dropped+cast<U64>(len(bytes)/4); return 0; }
                if r != 0 { return cast<I32>(r); }
                slot.prepared = false;
            }
            for i in 0..len(bytes) { slot.bytes[i] = bytes[i]; }
            slot.header[0] = zero<AkWaveHeader>();
            slot.header[0].data_ = handle(data(&mut slot.bytes)); slot.header[0].bytes = cast<U32>(len(bytes));
            let r: U32 = call_trusted(waveOutPrepareHeader,d.prepare,d.dev,data(&mut slot.header),size);
            if r != 0 { return cast<I32>(r); }
            slot.prepared = true;
            d.at = (d.at+1)%12;
            return cast<I32>(call_trusted(waveOutWrite,d.write,d.dev,data(&mut slot.header),size));
        }
        if d.pending+len(bytes) <= len(&slot.bytes) {
            for i in 0..len(bytes) { slot.bytes[d.pending+i] = bytes[i]; }
            d.pending = d.pending+len(bytes);
        } else { d.dropped = d.dropped+cast<U64>(len(bytes)/4); }
        for attempt in 0..3 {
            let n: I64 = call_trusted(snd_pcm_writei,d.write,d.dev,data(&mut slot.bytes),d.pending/4);
            if n == -11 || n == 0 { break; }
            if n < 0 {
                let code: I32 = call_trusted(snd_pcm_recover,d.reset,d.dev,cast<I32>(n),1);
                if code < 0 { return code; }
                d.recovered = d.recovered+1;
            } else {
                if cast<USize>(n) > d.pending/4 { return -74; }
                let done: USize = cast<USize>(n)*4;
                d.pending = d.pending-done;
                if d.pending == 0 { break; }
                for i in 0..d.pending { slot.bytes[i] = slot.bytes[done+i]; }
            }
        }
        return 0;
    }

    fn ak_output_send(out: &mut AkOutput, bytes: Slice<U8>) -> Bool {
        if out.status != 0 { return false; }
        unsafe {
            if len(&out.devices) == 0 { out.status = ak_pcm_open(out); }
            let mut i: USize = 0;
            while out.status == 0 && i < len(bytes) {
                let mut n: USize = len(bytes)-i;
                if n > 4096 { n = 4096; }
                out.status = ak_pcm_submit(resource_get_mut(&mut out.devices[0]),slice(&bytes,i,n));
                i = i+n;
            }
        }
        if out.status != 0 {
            resize(&mut out.devices,0);
            os_console(utf8_bytes("Audio output unavailable. Continuing with the software mixer.\n"),true);
            return false;
        }
        return true;
    }
}
