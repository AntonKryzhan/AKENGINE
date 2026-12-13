module ak.mediaprobe
import ak.editor.studio

native {
    fn media_line(app: &mut AkEditor, text: Utf8) -> Bool {
        let line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        return ak_editor_line(app,&line);
    }

    fn media_author(app: &mut AkEditor) -> I32 {
        if !ak_edit_new(&mut app.doc,false) || !media_line(app,"ui.button Start") || !media_line(app,"timeline.length 2") ||
            !media_line(app,"timeline.key opacity 2 1") || !media_line(app,"timeline.key opacity 0 0 smooth") ||
            !media_line(app,"view.timeline") { return 1; }
        let vp: AkRect = AkRect(0,0,800,540);
        let g: AkRect = ak_track_graph(vp);
        ak_media_press(app,vp,g.x+1,g.y+10);
        ak_media_drag(app,vp,g.x+g.w/2,g.y+10,true);
        if app.media.tick != 48000 || app.media.drag != 0 { return 2; }
        let at: USize = cast<USize>(app.doc.live.selected.index)-1;
        if ak_media_default_key(&app.doc.live.scene.world.entities[at],5,48000) != 0.5 { return 3; }
        let add: AkRect = ak_track_button(vp,3);
        ak_media_press(app,vp,add.x+1,add.y+1);
        if len(&app.doc.live.scene.world.entities[at].keys) != 3 { return 4; }
        ak_media_press(app,vp,g.x+g.w/2,g.y+g.h/2);
        if app.media.drag != 3 { return 28; }
        ak_media_drag(app,vp,g.x+g.w/4,g.y+g.h/2,true);
        if app.doc.live.scene.world.entities[at].keys[1].tick != 24000 || !media_line(app,"edit.undo") ||
            app.doc.live.scene.world.entities[at].keys[1].tick != 48000 { return 29; }
        ak_track_cursor(app,48000);
        ak_track_press(app,4);
        if len(&app.doc.live.scene.world.entities[at].keys) != 2 || !media_line(app,"edit.undo") ||
            len(&app.doc.live.scene.world.entities[at].keys) != 3 || !media_line(app,"edit.redo") ||
            !media_line(app,"view.mixer") { return 5; }
        let r: AkRect = ak_mix_strip(vp,2);
        let rail: AkRect = ak_mix_rail(r);
        ak_media_press(app,vp,rail.x+2,rail.y+10);
        ak_media_drag(app,vp,rail.x+2,rail.y+rail.h/2,true);
        if app.media.bus != 2 || abs(app.doc.live.scene.world.buses[2].gain-0.5) > 0.01 { return 6; }
        ak_media_press(app,vp,r.x+10,r.y+r.h-15);
        if app.doc.live.scene.world.buses[2].flags != 1 || !media_line(app,"edit.undo") ||
            app.doc.live.scene.world.buses[2].flags != 0 { return 7; }
        if !media_line(app,"timeline.key event 0.1 12") || !media_line(app,"script.run 30") { return 8; }
        if app.play.media.cursor != 24000 || app.play.media.markers != 1 ||
            abs(app.doc.live.scene.world.entities[at].widget.opacity-0.15625) > 0.00001 { return 9; }
        if !media_line(app,"script.stop") || app.doc.live.scene.world.entities[at].widget.opacity != 1.0 { return 10; }
        return 0;
    }

    fn media_spatial(app: &mut AkEditor) -> I32 {
        let mut m: AkMixer = zero<AkMixer>();
        let mut w: AkWave = zero<AkWave>();
        w.frames = 8; w.channels = 1; w.rate = 48000; resize(&mut w.samples,8);
        for i in 0..8 { w.samples[i] = 0.25; }
        push(&mut m.bank.clips,move w);
        let mut a: AkEmitterState = zero<AkEmitterState>();
        a.sound = ak_sound_default(); a.sound.spatial = 1.0; a.sound.flags = 2;
        a.id = app.doc.live.selected; a.bus = 2;
        push(&mut m.emitters,a);
        let mut eye: AkRasterCamera = zero<AkRasterCamera>();
        eye.view = ak_geo_quat_identity();
        eye.position = ak_world_make(120000000.0,0.0,0.0,1024.0);
        let world: &mut AkWorld = &mut app.doc.live.scene.world;
        let slot: USize = cast<USize>(a.id.index)-1;
        ak_ecs_set_position(&mut world.entities[slot],ak_world_make(120000001.0,0.0,0.0,1024.0),true);
        ak_mixer_spatial(&mut m,&*world,eye,0.01);
        if abs(m.emitters[0].pan-1.0) > 0.0001 || m.emitters[0].attenuation != 1.0 { return 11; }
        ak_ecs_set_position(&mut world.entities[slot],ak_world_make(119999998.0,0.0,0.0,1024.0),true);
        ak_mixer_spatial(&mut m,&*world,eye,0.01);
        if m.emitters[0].pan > -0.999 || m.emitters[0].doppler >= 1.0 || m.emitters[0].attenuation > 0.51 { return 12; }
        ak_ecs_set_position(&mut world.entities[slot],ak_world_make(120000080.0,0.0,0.0,1024.0),true);
        ak_mixer_spatial(&mut m,&*world,eye,0.01);
        if m.emitters[0].attenuation != 0.0 || m.emitters[0].doppler != 1.0 { return 13; }
        for i in 0..128 { if !ak_voice_play(&mut m,0,true,0) { return 14; } }
        a.sound.priority = 2; push(&mut m.emitters,a);
        if ak_voice_play(&mut m,1,true,0) || m.rejected != 1 { return 15; }
        m.emitters[1].sound.priority = 250;
        if !ak_voice_play(&mut m,1,true,0) || m.stolen != 1 || m.voices[0].emitter != 1 || len(&m.voices) != 128 { return 16; }
        ak_voice_control(&mut m,1,2);
        if !m.voices[0].paused { return 17; }
        ak_voice_control(&mut m,1,3);
        if m.voices[0].paused { return 18; }
        ak_voice_control(&mut m,1,1);
        if m.voices[0].active || !ak_voice_play(&mut m,1,false,10) || m.voices[0].cursor != 2.0 { return 19; }
        return 0;
    }

    fn media_clock() -> I32 {
        let mut state: AkMediaState = zero<AkMediaState>();
        let mut world: AkWorld = zero<AkWorld>(); let mut host: AkScriptHost = zero<AkScriptHost>();
        let camera: AkRasterCamera = zero<AkRasterCamera>();
        world.sequence = AkSequence(48000,3); state.running = true;
        for i in 0..137 {
            if !ak_media_advance(&mut state,&mut world,&mut host,camera,1.0/137.0) { return 20; }
        }
        if state.frames != 48000 || state.cursor != 0 { return 21; }
        push(&mut world.requests,AkMediaRequest(1,1,288,0.0));
        push(&mut world.requests,AkMediaRequest(1,1,289,0.375));
        if !ak_media_advance(&mut state,&mut world,&mut host,camera,0.25) || state.cursor != 18000 { return 22; }
        push(&mut world.requests,AkMediaRequest(1,1,287,0.0));
        if !ak_media_advance(&mut state,&mut world,&mut host,camera,0.25) || state.cursor != 30000 { return 23; }
        push(&mut world.requests,AkMediaRequest(1,1,290,0.0));
        if !ak_media_advance(&mut state,&mut world,&mut host,camera,0.25) || state.cursor != 0 || state.running { return 24; }
        let mut k: Buffer<AkSequenceKey> = buffer<AkSequenceKey>(0);
        if !ak_key_edit(&mut k,AkSequenceKey(9,0,1,0.0),false) ||
            !ak_key_edit(&mut k,AkSequenceKey(9,100,1,4294967295.0),false) ||
            cast<U32>(ak_key_sample(&k,9,50,0.0)) != 0x80808080 { return 25; }
        for curve in 0..6 {
            if !ak_key_edit(&mut k,AkSequenceKey(12,21,cast<U32>(curve),0.5),false) ||
                !ak_key_edit(&mut k,AkSequenceKey(12,874,cast<U32>(curve),1.75),false) ||
                !ak_key_edit(&mut k,AkSequenceKey(12,1134,0,1.0),false) { return 26; }
            let mut sum: F64 = 0.0;
            for t in 103..1290 { sum = sum+ak_key_sample(&k,12,cast<U64>(t),1.0); }
            if abs(ak_pitch_frames(&k,103,1290,1.0)-sum) > 0.00001 { return 27; }
        }
        return 0;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let a: I32 = media_author(&mut app); if a != 0 { return a; }
        let b: I32 = media_spatial(&mut app); if b != 0 { return b; }
        let c: I32 = media_clock(); if c != 0 { return c; }
        os_console(utf8_bytes("Mixer controls, Timeline editing, UI curves, clock, large-world Doppler and voice priority passed\n"),false);
        return 0;
    }
}
