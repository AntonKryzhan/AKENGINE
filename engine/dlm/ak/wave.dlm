module ak.wave
import ak.asset_source
import std.native_binary

native {
    record AkWave repr(C) {
        guid: AkAssetGuid; path: Buffer<U8>; rate: U32; channels: USize; frames: USize; samples: Buffer<F32>;
    }
    record AkWaveBank repr(C) { clips: Buffer<AkWave>; samples: USize; error: Buffer<U8>; status: I32; }

    fn ak_wave_signed(v: U32, sign: U32) -> F32 {
        if v < sign { return cast<F32>(v)/cast<F32>(sign); }
        return cast<F32>(v-sign)/cast<F32>(sign)-1.0;
    }

    fn ak_wave_decode(wave: &mut AkWave, bytes: &Buffer<U8>, budget: USize) -> Bool {
        if len(bytes) < 44 || read_le<U32>(bytes,0) != 0x46464952 || read_le<U32>(bytes,8) != 0x45564157 { return false; }
        let end: USize = cast<USize>(read_le<U32>(bytes,4))+8;
        if end > len(bytes) || end < 44 { return false; }
        let mut fmt: USize = 0; let mut start: USize = 0; let mut size: USize = 0;
        let mut at: USize = 12; let mut ext: USize = 0;
        while at < end {
            if end-at < 8 { return false; }
            let tag: U32 = read_le<U32>(bytes,at);
            let n: USize = cast<USize>(read_le<U32>(bytes,at+4));
            at = at+8;
            if n > end-at { return false; }
            if tag == 0x20746d66 {
                if fmt != 0 || n < 16 { return false; }
                fmt = at; ext = n;
            } else if tag == 0x61746164 {
                if start != 0 || n == 0 { return false; }
                start = at; size = n;
            }
            at = at+n;
            if at < end { at = at+n%2; }
        }
        if fmt == 0 || start == 0 { return false; }
        let mut codec: U32 = cast<U32>(read_le<U16>(bytes,fmt));
        let channels: USize = cast<USize>(read_le<U16>(bytes,fmt+2));
        let rate: U32 = read_le<U32>(bytes,fmt+4);
        let stride: USize = cast<USize>(read_le<U16>(bytes,fmt+12));
        let bits: USize = cast<USize>(read_le<U16>(bytes,fmt+14));
        if codec == 65534 {
            if ext < 40 || read_le<U16>(bytes,fmt+16) < 22 || read_le<U32>(bytes,fmt+28) != 0x00100000 ||
                read_le<U32>(bytes,fmt+32) != 0xaa000080 || read_le<U32>(bytes,fmt+36) != 0x719b3800 { return false; }
            codec = read_le<U32>(bytes,fmt+24);
        }
        if (codec != 1 && codec != 3) || (codec == 3 && bits != 32) || (bits != 8 && bits != 16 && bits != 24 && bits != 32) ||
            channels < 1 || channels > 2 || rate < 8000 || rate > 192000 || stride != channels*(bits/8) ||
            read_le<U32>(bytes,fmt+8) != rate*cast<U32>(stride) || size%stride != 0 { return false; }
        let count: USize = size/(bits/8);
        if count > budget { return false; }
        let mut pcm: Buffer<F32> = buffer<F32>(count);
        for i in 0..count {
            let p: USize = start+i*(bits/8);
            if bits == 8 { pcm[i] = (cast<F32>(bytes[p])-128.0)/128.0; }
            else if bits == 16 { pcm[i] = ak_wave_signed(cast<U32>(read_le<U16>(bytes,p)),32768); }
            else if bits == 24 {
                let v: U32 = cast<U32>(read_le<U16>(bytes,p)) | (cast<U32>(bytes[p+2]) << 16);
                pcm[i] = ak_wave_signed(v,8388608);
            } else if codec == 1 { pcm[i] = ak_wave_signed(read_le<U32>(bytes,p),2147483648); }
            else {
                let sample: F32 = from_bits<F32>(read_le<U32>(bytes,p));
                if !is_finite(sample) || abs(sample) > 16.0 { return false; }
                pcm[i] = sample;
            }
        }
        wave.rate = rate; wave.channels = channels; wave.frames = count/channels; wave.samples = move pcm;
        return true;
    }

    fn ak_wave_load(bank: &mut AkWaveBank, source: &mut AkAssetSource, path: Slice<U8>) -> USize {
        let guid: AkAssetGuid = ak_asset_guid(path);
        for i in 0..len(&bank.clips) {
            if ak_asset_same_guid(guid,bank.clips[i].guid) && ak_text_equal(path,slice(&bank.clips[i].path,0,len(&bank.clips[i].path))) { return i+1; }
        }
        let bytes: OsRead = ak_asset_source_read(source,path,268435456);
        let mut wave: AkWave = zero<AkWave>();
        if bytes.status != 0 || !ak_wave_decode(&mut wave,&bytes.bytes,67108864-bank.samples) {
            bank.error = ak_text_copy(path); bank.status = bytes.status;
            if bank.status == 0 { bank.status = -61; }
            return 0;
        }
        bank.samples = bank.samples+len(&wave.samples);
        wave.guid = guid; wave.path = ak_text_copy(path);
        push(&mut bank.clips,move wave);
        return len(&bank.clips);
    }

    fn ak_wave_header(frames: U64) -> Buffer<U8> {
        if frames > 1073741814 { return buffer<U8>(0); }
        let bytes: U32 = cast<U32>(frames*4);
        let mut h: Buffer<U8> = buffer<U8>(44);
        write_le<U32>(&mut h,0,0x46464952); write_le<U32>(&mut h,4,36+bytes);
        write_le<U32>(&mut h,8,0x45564157); write_le<U32>(&mut h,12,0x20746d66);
        write_le<U32>(&mut h,16,16); write_le<U16>(&mut h,20,1); write_le<U16>(&mut h,22,2);
        write_le<U32>(&mut h,24,48000); write_le<U32>(&mut h,28,192000);
        write_le<U16>(&mut h,32,4); write_le<U16>(&mut h,34,16);
        write_le<U32>(&mut h,36,0x61746164); write_le<U32>(&mut h,40,bytes);
        return move h;
    }
}
