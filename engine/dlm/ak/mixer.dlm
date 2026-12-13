module ak.mixer
import ak.wave
import ak.sound_device
import ak.raster

native {
    record AkStereo repr(C) { left: F32; right: F32; }
    record AkEmitterState repr(C) {
        id: AkEntityId; wave: USize; bus: USize; sound: AkSound; distance: F32;
        attenuation: F32; pan: F32; doppler: F32; tracked: Bool; automated: Bool;
    }
    record AkVoice repr(C) {
        active: Bool; paused: Bool; looped: Bool; emitter: USize; cursor: F64; serial: U64;
        filter: AkStereo; gain: AkStereo; ramp: USize; fade: USize;
    }
    record AkChannelState repr(C) {
        bus: AkBus; filter: AkStereo; peak: AkStereo; rms: AkStereo; energy: AkStereo; envelope: F32;
        level: F32; target: F32; alpha: F32; pan: AkStereo; reduced: F32; ready: Bool;
    }
    record AkMixer repr(C) {
        bank: AkWaveBank; emitters: Buffer<AkEmitterState>; voices: Buffer<AkVoice>;
        strip: Array<AkChannelState,6>; block: Buffer<AkStereo>; delay: Buffer<AkStereo>; head: USize;
        pcm: Buffer<U8>; output: AkOutput; live: Bool; record_: Bool; limit: F32;
        custom_gain: Bool; user_gain: Array<F32,6>;
        started: U64; stolen: U64; rejected: U64; limited: U64; active: USize;
    }

    fn ak_mixer_source(m: &AkMixer, id: AkEntityId) -> USize {
        for i in 0..len(&m.emitters) {
            let item: AkEntityId = m.emitters[i].id;
            if id.index == item.index && id.generation == item.generation { return i+1; }
        }
        return 0;
    }

    fn ak_voice_play(m: &mut AkMixer, index: USize, once: Bool, offset: U64) -> Bool {
        if index >= len(&m.emitters) { return false; }
        let frames: F64 = cast<F64>(offset)*cast<F64>(m.emitters[index].sound.pitch);
        return ak_voice_play_at(m,index,once,frames);
    }

    fn ak_voice_play_at(m: &mut AkMixer, index: USize, once: Bool, frames: F64) -> Bool {
        if index >= len(&m.emitters) || !is_finite(frames) || frames < 0.0 { return false; }
        let source: AkEmitterState = m.emitters[index];
        let s: AkSound = source.sound;
        let wave: &AkWave = &m.bank.clips[source.wave];
        let looped: Bool = !once && (s.flags & 2) != 0;
        let length: F64 = cast<F64>(wave.frames);
        let mut cursor: F64 = (cast<F64>(s.start)+frames/48000.0)*cast<F64>(wave.rate);
        if cursor >= length {
            if !looped { return false; }
            cursor = cursor-floor(cursor/length)*length;
        }
        let mut slot: USize = len(&m.voices);
        let mut victim: USize = 0;
        for i in 0..len(&m.voices) {
            let v: AkVoice = m.voices[i];
            if !v.active { if slot == len(&m.voices) { slot = i; } continue; }
            if !once && v.emitter == index { slot = i; break; }
            let previous: AkVoice = m.voices[victim];
            let a: U32 = m.emitters[v.emitter].sound.priority;
            let b: U32 = m.emitters[previous.emitter].sound.priority;
            if a < b || (a == b && v.serial < previous.serial) { victim = i; }
        }
        if slot == len(&m.voices) {
            if slot < 128 { push(&mut m.voices,zero<AkVoice>()); }
            else {
                if m.emitters[m.voices[victim].emitter].sound.priority > s.priority { m.rejected = m.rejected+1; return false; }
                m.stolen = m.stolen+1; slot = victim;
            }
        }
        m.started = m.started+1;
        m.voices[slot] = AkVoice(true,false,looped,index,cursor,m.started,zero<AkStereo>(),zero<AkStereo>(),96,0);
        return true;
    }

    fn ak_voice_control(m: &mut AkMixer, index: USize, op: U32) -> Unit {
        for i in 0..len(&m.voices) {
            let v: &mut AkVoice = &mut m.voices[i];
            if !v.active || v.emitter != index { continue; }
            if op == 1 { v.active = false; }
            if op == 2 { v.paused = true; }
            if op == 3 { v.paused = false; v.gain = zero<AkStereo>(); v.ramp = 96; }
            if op == 4 { if v.paused { v.active = false; } else if v.fade == 0 { v.fade = 96; } }
        }
    }

    fn ak_mixer_load(m: &mut AkMixer, world: &AkWorld, source: &mut AkAssetSource) -> Bool {
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            if len(&e.clip) == 0 { continue; }
            let path: Slice<U8> = slice(&e.clip,0,len(&e.clip));
            let handle_: USize = ak_wave_load(&mut m.bank,source,path);
            if handle_ == 0 { return false; }
            let wave: &AkWave = &m.bank.clips[handle_-1];
            if cast<F64>(e.sound.start)*cast<F64>(wave.rate) >= cast<F64>(wave.frames) {
                m.bank.error = ak_text_copy(path); m.bank.status = -62; return false;
            }
            let mut item: AkEmitterState = zero<AkEmitterState>();
            item.id = id; item.wave = handle_-1; item.sound = e.sound; item.bus = cast<USize>(e.sound.bus);
            item.attenuation = 1.0; item.doppler = 1.0;
            let at: USize = ak_key_lower(&e.keys,11,0);
            item.automated = at < len(&e.keys) && e.keys[at].lane <= 13;
            push(&mut m.emitters,item);
        }
        m.limit = 1.0;
        if len(&m.emitters) == 0 { return true; }
        resize(&mut m.delay,5323); resize(&mut m.block,1536);
        for i in 0..len(&m.emitters) {
            if (m.emitters[i].sound.flags & 1) == 0 { continue; }
            if (world.sequence.flags & 1) != 0 {
                let keys: &Buffer<AkSequenceKey> = &world.entities[cast<USize>(m.emitters[i].id.index)-1].keys;
                let start: USize = ak_key_lower(keys,14,0);
                let stop: USize = ak_key_lower(keys,15,0);
                if (start < len(keys) && keys[start].lane == 14 && keys[start].tick == 0) ||
                    (stop < len(keys) && keys[stop].lane == 15 && keys[stop].tick == 0) { continue; }
            }
            ak_voice_play(m,i,false,0);
        }
        return true;
    }

    fn ak_audio_clamp(x: F32, lo: F32, hi: F32) -> F32 { return ak_geo_min_scalar(hi,ak_geo_max_scalar(lo,x)); }

    fn ak_mixer_spatial(m: &mut AkMixer, world: &AkWorld, camera: AkRasterCamera, seconds: F64) -> Unit {
        for i in 0..len(&m.emitters) {
            let a: &mut AkEmitterState = &mut m.emitters[i];
            let s: AkSound = a.sound;
            if ak_ecs_row(world,a.id) == 0 { a.attenuation = 0.0; continue; }
            if s.spatial == 0.0 { continue; }
            let pos: AkWorldPosition = ak_ecs_position(&world.entities[cast<USize>(a.id.index)-1]);
            let delta: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(pos,camera.position,1024.0));
            let distance: F32 = ak_geo_length(delta);
            if !is_finite(distance) { a.attenuation = 0.0; a.tracked = false; continue; }
            let d: F32 = ak_geo_max_scalar(distance-s.near,0.0);
            let t: F32 = ak_audio_clamp(d/(s.far-s.near),0.0,1.0);
            let fade: F32 = (1.0-t*t*(3.0-2.0*t))*s.near/(s.near+d*s.rolloff);
            a.attenuation = 1.0-s.spatial+s.spatial*fade;
            a.pan = s.spatial*(1.0-s.spread)*delta.x/ak_geo_max_scalar(distance,0.001);
            a.doppler = 1.0;
            if a.tracked && seconds > 0.0 {
                let speed: F32 = (distance-a.distance)/cast<F32>(seconds);
                if abs(speed) < 343.0 {
                    a.doppler = 343.0/(343.0+ak_audio_clamp(speed*s.doppler*s.spatial,-171.5,343.0));
                }
            }
            a.distance = distance; a.tracked = true;
        }
    }

    fn ak_mixer_begin(m: &mut AkMixer, world: &AkWorld, frames: USize) -> Unit {
        if len(&m.emitters) == 0 && !m.record_ { return; }
        resize(&mut m.pcm,frames*4);
        if len(&m.emitters) == 0 {
            for i in 0..len(&m.pcm) { m.pcm[i] = 0; }
            return;
        }
        let mut solo: Bool = false;
        for i in 1..6 { if (world.buses[i].flags & 2) != 0 { solo = true; } }
        for i in 0..6 {
            let b: AkBus = ak_bus_resolve(world.buses[i]);
            let c: &mut AkChannelState = &mut m.strip[i];
            c.bus = b; c.target = b.gain; c.energy = zero<AkStereo>();
            if m.custom_gain { c.target = c.target*m.user_gain[i]; }
            if (b.flags & 1) != 0 || (i != 0 && solo && (b.flags & 2) == 0) { c.target = 0.0; }
            if !c.ready { c.level = c.target; c.ready = true; }
            c.alpha = 1.0-exp(-6.2831853*b.cutoff/48000.0);
            if b.cutoff >= 22000.0 { c.alpha = 1.0; }
            c.pan = AkStereo(ak_geo_min_scalar(1.0,1.0-b.pan),ak_geo_min_scalar(1.0,1.0+b.pan));
            let decay: F32 = exp(-cast<F32>(frames)/9600.0);
            c.peak.left = c.peak.left*decay; c.peak.right = c.peak.right*decay;
        }
    }

    fn ak_voice_mix(v: &mut AkVoice, a: AkEmitterState, wave: &AkWave, keys: &Buffer<AkSequenceKey>, tick: U64, running: Bool,
                    block: &mut Buffer<AkStereo>, frames: USize) -> Unit {
        let s: AkSound = a.sound;
        let width: F32 = 1.0-s.spatial*(1.0-s.spread);
        let rate: F64 = cast<F64>(wave.rate)*cast<F64>(a.doppler)/48000.0;
        let end: F64 = cast<F64>(wave.frames);
        let base: USize = a.bus*256;
        let mut alpha: F32 = 1.0;
        if s.cutoff < 22000.0 { alpha = 1.0-exp(-6.2831853*s.cutoff/48000.0); }
        let mut pitch: F32 = s.pitch; let mut gain: F32 = s.gain; let mut pan: F32 = s.pan;
        let mut left: F32 = 0.0; let mut right: F32 = 0.0;
        for i in 0..frames {
            if v.cursor >= end {
                if !v.looped { v.active = false; break; }
                v.cursor = v.cursor-floor(v.cursor/end)*end;
            }
            if i == 0 || (a.automated && running) {
                if a.automated {
                    let t: U64 = tick+cast<U64>(i);
                    gain = cast<F32>(ak_key_sample(keys,11,t,cast<F64>(s.gain)));
                    pitch = cast<F32>(ak_key_sample(keys,12,t,cast<F64>(s.pitch)));
                    pan = cast<F32>(ak_key_sample(keys,13,t,cast<F64>(s.pan)));
                }
                let p: F32 = ak_audio_clamp(a.pan+pan,-1.0,1.0);
                let mut level: F32 = gain*a.attenuation;
                if (s.flags & 4) != 0 { level = 0.0; }
                left = level*sqrt(1.0-p); right = level*sqrt(1.0+p);
            }
            let at: USize = cast<USize>(floor(v.cursor));
            let frac: F32 = cast<F32>(v.cursor-cast<F64>(at));
            let k: USize = at*wave.channels;
            let mut j: USize = k+wave.channels;
            if j == len(&wave.samples) { j = k; if v.looped { j = 0; } }
            let l: F32 = wave.samples[k]+frac*(wave.samples[j]-wave.samples[k]);
            let mut r: F32 = l;
            if wave.channels == 2 { r = wave.samples[k+1]+frac*(wave.samples[j+1]-wave.samples[k+1]); }
            let mid: F32 = (l+r)*0.5;
            v.filter.left = v.filter.left+alpha*(mid+(l-mid)*width-v.filter.left);
            v.filter.right = v.filter.right+alpha*(mid+(r-mid)*width-v.filter.right);
            let mut slew: F32 = 0.025;
            if v.ramp > 0 { slew = 1.0/cast<F32>(v.ramp); v.ramp = v.ramp-1; }
            v.gain.left = v.gain.left+slew*(left-v.gain.left);
            v.gain.right = v.gain.right+slew*(right-v.gain.right);
            let mut envelope: F32 = 1.0;
            if !v.looped { envelope = ak_geo_min_scalar(1.0,cast<F32>((end-v.cursor)/rate)/(96.0*pitch)); }
            if v.fade > 0 {
                envelope = envelope*cast<F32>(v.fade)/96.0;
                v.fade = v.fade-1; if v.fade == 0 { v.active = false; }
            }
            let mut pair: AkStereo = block[base+i];
            pair.left = pair.left+v.filter.left*v.gain.left*envelope;
            pair.right = pair.right+v.filter.right*v.gain.right*envelope;
            (*block)[base+i] = pair;
            v.cursor = v.cursor+rate*cast<F64>(pitch);
            if !v.active { break; }
        }
        if v.cursor >= end && !v.looped { v.active = false; }
    }

    fn ak_bus_process(c: &mut AkChannelState, pair: AkStereo, side: F32) -> AkStereo {
        let b: AkBus = c.bus;
        c.level = c.level+0.02*(c.target-c.level);
        if abs(c.level-c.target) < 0.000001 { c.level = c.target; }
        c.filter.left = c.filter.left+c.alpha*(pair.left-c.filter.left);
        c.filter.right = c.filter.right+c.alpha*(pair.right-c.filter.right);
        let peak: F32 = ak_geo_max_scalar(abs(c.filter.left),abs(c.filter.right));
        let mut speed: F32 = 0.00018;
        if peak > c.envelope { speed = 0.012; }
        c.envelope = c.envelope+speed*(peak-c.envelope);
        let mut compression: F32 = 1.0;
        if c.envelope > b.threshold && b.ratio > 1.0 {
            compression = (b.threshold+(c.envelope-b.threshold)/b.ratio)/c.envelope;
        }
        let gain: F32 = c.level*compression/(1.0+8.0*b.duck*side);
        c.reduced = 1.0-compression;
        let y: AkStereo = AkStereo(c.filter.left*gain*c.pan.left,c.filter.right*gain*c.pan.right);
        c.peak.left = ak_geo_max_scalar(c.peak.left,abs(y.left)); c.peak.right = ak_geo_max_scalar(c.peak.right,abs(y.right));
        c.energy.left = c.energy.left+y.left*y.left; c.energy.right = c.energy.right+y.right*y.right;
        return y;
    }

    fn ak_audio_pcm(v: F32) -> U16 {
        let n: I32 = cast<I32>(floor(ak_audio_clamp(v,-1.0,1.0)*32767.0+0.5));
        if n < 0 { return cast<U16>(I32(65536)+n); }
        return cast<U16>(n);
    }

    fn ak_mixer_block(m: &mut AkMixer, world: &AkWorld, tick: U64, running: Bool, offset: USize, frames: USize) -> Unit {
        for b in 1..6 { for i in 0..frames { m.block[cast<USize>(b)*256+i] = zero<AkStereo>(); } }
        for i in 0..len(&m.voices) {
            if !m.voices[i].active || m.voices[i].paused { continue; }
            let a: AkEmitterState = m.emitters[m.voices[i].emitter];
            ak_voice_mix(&mut m.voices[i],a,&m.bank.clips[a.wave],&world.entities[cast<USize>(a.id.index)-1].keys,tick,running,&mut m.block,frames);
        }
        for i in 0..frames {
            let mut sum: AkStereo = zero<AkStereo>(); let mut send: AkStereo = zero<AkStereo>();
            for j in 0..5 {
                let bus: USize = 5-cast<USize>(j);
                let mut side: F32 = 0.0;
                if bus != 5 { side = m.strip[5].envelope*m.strip[5].level; }
                let y: AkStereo = ak_bus_process(&mut m.strip[bus],m.block[bus*256+i],side);
                let wet: F32 = m.strip[bus].bus.send;
                send.left = send.left+y.left*wet; send.right = send.right+y.right*wet;
                sum.left = sum.left+y.left; sum.right = sum.right+y.right;
            }
            let a: AkStereo = m.delay[m.head];
            let b: AkStereo = m.delay[(m.head+1296)%5323];
            let wet: F32 = m.strip[0].bus.send;
            m.delay[m.head] = AkStereo(send.left+wet*sum.left+0.36*a.right+0.19*b.left,send.right+wet*sum.right+0.36*a.left+0.19*b.right);
            m.head = (m.head+1)%5323;
            sum.left = sum.left+0.42*b.left+0.28*a.right; sum.right = sum.right+0.42*a.right+0.28*b.left;
            let out: AkStereo = ak_bus_process(&mut m.strip[0],sum,0.0);
            let peak: F32 = ak_geo_max_scalar(abs(out.left),abs(out.right));
            m.limit = m.limit+0.00035*(1.0-m.limit);
            if peak*m.limit > 0.999 { m.limit = 0.999/peak; m.limited = m.limited+1; }
            write_le<U16>(&mut m.pcm,(offset+i)*4,ak_audio_pcm(out.left*m.limit));
            write_le<U16>(&mut m.pcm,(offset+i)*4+2,ak_audio_pcm(out.right*m.limit));
        }
    }

    fn ak_mixer_span(m: &mut AkMixer, world: &AkWorld, tick: U64, running: Bool, offset: USize, frames: USize) -> Unit {
        if len(&m.emitters) == 0 { return; }
        let mut done: USize = 0;
        while done < frames {
            let mut n: USize = frames-done; if n > 256 { n = 256; }
            let mut cursor: U64 = tick;
            if running { cursor = cursor+cast<U64>(done); }
            ak_mixer_block(m,world,cursor,running,offset+done,n);
            done = done+n;
        }
    }

    fn ak_mixer_end(m: &mut AkMixer, frames: USize) -> Unit {
        if len(&m.emitters) == 0 || frames == 0 { return; }
        m.active = 0;
        for i in 0..len(&m.voices) { if m.voices[i].active && !m.voices[i].paused { m.active = m.active+1; } }
        for i in 0..6 {
            let e: AkStereo = m.strip[i].energy;
            m.strip[i].rms = AkStereo(sqrt(e.left/cast<F32>(frames)),sqrt(e.right/cast<F32>(frames)));
        }
        if m.live { ak_output_send(&mut m.output,slice(&m.pcm,0,len(&m.pcm))); }
    }
}
