module ak.vfxprobe
import ak.editor.studio

native {
    fn fx_line(app: &mut AkEditor, text: Utf8) -> Bool {
        let line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        return ak_editor_line(app,&line);
    }
    fn fx_button(app: &mut AkEditor, vp: AkRect, i: USize) -> Unit {
        let hit: AkRect = ak_fx_tool(vp,i);
        ak_fx_press(app,vp,hit.x+4,hit.y+4);
    }
    fn probe_emission() -> I32 {
        let mut a: AkEmitter = ak_emitter_default();
        let mut f: AkVfx = ak_vfx_default();
        a.mode = 2; a.lifetime = 2.0; a.rate = 4096.0; a.delay = 1.0; a.speed = 0.0; a.acceleration = zero<AkVec3>();
        if ak_emission(a,0.999).count != 0 || ak_emission(a,1.0).count != 4096 || ak_emission(a,3.0).count != 0 { return 1; }
        a.mode = 3;
        let span: AkParticleSpan = ak_emission(a,20000002.0);
        if span.first < U64(4294967296) || span.count != 4096 { return 2; }
        f.extent = AkVec3(1.0,1.0,1.0);
        for k in 1..6 {
            f.shape = cast<U32>(k);
            for i in 0..span.count {
                let p: AkParticle = ak_vfx_sample(a,f,span,i,false);
                let d: AkVec3 = p.offset;
                if !ak_geo_vec_finite(d) || p.age != 1.0 || abs(d.x) > 1.00001 || abs(d.y) > 1.00001 || abs(d.z) > 1.00001 { return 3; }
                let radius: F32 = ak_geo_length_squared(d);
                if (k == 1 && radius != 0.0) || (k >= 3 && radius > 1.00001) || (k == 4 && radius < 0.99999) ||
                    (k >= 4 && d.y != 0.0) || ak_vfx_sample(a,f,span,i,false).offset.z != d.z { return 4; }
            }
        }
        f.curves[0] = 0.0; f.curves[1] = 4.0; f.curves[2] = 2.0; f.curves[3] = 0.5;
        if ak_vfx_curve(f,0,-0.1) != 0.0 || ak_vfx_curve(f,0,0.5) != 3.0 || ak_vfx_curve(f,0,1.2) != 0.5 { return 5; }
        f.wind = AkVec3(2.0,0.0,0.0); f.shape = 1; f.curves[5] = 0.0; f.curves[6] = 0.0;
        let p: AkParticle = ak_vfx_sample(a,f,span,0,false);
        if p.offset.x != 2.0 || p.alpha != 0.0 { return 6; }
        a.mode = 1;
        if ak_emitter_valid(a) { return 7; }
        f.curves[11] = 16.1;
        if ak_vfx_valid(f) { return 8; }
        return 0;
    }
    fn probe_trace() -> I32 {
        let mut t: AkTrail = ak_trail_default(); t.life = 50.0; t.spacing = 0.1;
        let mut state: AkVfxState = zero<AkVfxState>();
        for i in 0..300 {
            let pos: AkWorldPosition = ak_world_make(cast<F64>(i)+10000000.0,0.0,0.0,1024.0);
            ak_trail_sample(&mut state,t,pos,cast<F64>(i)*0.01);
        }
        if state.first != 44 || state.count != 256 || len(&state.points) != 256 { return 10; }
        let here: AkWorldPosition = ak_world_make(-1024.02,0.0,0.0,1024.0);
        ak_trail_sample(&mut state,t,here,4.0);
        if state.count != 1 { return 11; }
        ak_trail_sample(&mut state,t,ak_world_make(-1023.99,0.0,0.0,1024.0),4.01);
        ak_trail_sample(&mut state,t,ak_world_make(-1023.96,0.0,0.0,1024.0),4.02);
        if state.count != 2 || state.points[1].stamp != 4.02 { return 12; }
        ak_trail_sample(&mut state,t,here,3.0);
        if state.count != 1 || state.points[0].stamp != 3.0 { return 13; }
        state.stopped = true;
        ak_trail_sample(&mut state,t,here,53.0);
        if state.count != 0 { return 14; }
        t.teleport = 0.01;
        if ak_trail_valid(t) { return 15; }
        return 0;
    }
    fn probe_panel(app: &mut AkEditor) -> I32 {
        if !ak_edit_new(&mut app.doc,false) || !fx_line(app,"view.vfx") || app.media.panel != 5 { return 20; }
        let vp: AkRect = AkRect(12,13,920,650);
        fx_button(app,vp,3);
        let id: AkEntityId = app.doc.live.selected;
        if id.index < 2 { return 21; }
        let slot: USize = cast<USize>(id.index)-1;
        if app.doc.live.scene.world.entities[slot].vfx.shape != 5 { return 22; }
        fx_button(app,vp,9);
        if app.doc.live.scene.world.entities[slot].vfx.shape != 4 || app.doc.live.scene.world.entities[slot].emitter.rate != 200.0 { return 23; }
        let graph: AkRect = ak_fx_graph(vp);
        let channel: AkRect = ak_fx_channel(graph,2);
        ak_fx_press(app,vp,channel.x+1,channel.y+1);
        let yaw: F32 = app.view.yaw;
        ak_fx_press(app,vp,vp.x+50,vp.y+120);
        ak_fx_drag(app,vp,vp.x+90,vp.y+140,true);
        if app.view.yaw == yaw || app.fx.drag != 0 { return 36; }
        let old: U64 = app.doc.live.revision;
        ak_fx_press(app,vp,graph.x+graph.w/3,graph.y);
        ak_fx_drag(app,vp,graph.x,graph.y+30,false);
        if app.fx.lane != 2 || app.fx.drag != 2 || app.doc.live.revision != old { return 24; }
        ak_fx_drag(app,vp,graph.x,graph.y+graph.h,true);
        if app.doc.live.scene.world.entities[slot].vfx.curves[9] != 0.0 || !ak_edit_history(&mut app.doc,false) ||
            app.doc.live.revision != old || app.doc.live.scene.world.entities[slot].vfx.curves[9] != 2.0 ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[slot].vfx.curves[9] != 0.0 { return 25; }
        if !ak_fx_toggle(&mut app.doc,602) || app.doc.live.scene.world.entities[slot].vfx.cpu != 1 ||
            !ak_editor_begin_text(app,609) { return 26; }
        app.text = ak_text_copy(utf8_bytes("0.75"));
        if !ak_editor_commit_text(app) || app.doc.live.scene.world.entities[slot].vfx.noise != 0.75 { return 27; }
        let time: AkRect = ak_fx_time(vp);
        ak_fx_press(app,vp,time.x+10,time.y+2);
        ak_fx_drag(app,vp,time.x+time.w,time.y,true);
        if !app.fx.paused || app.doc.library.canvas_time != 4.5 { return 28; }
        fx_button(app,vp,2); fx_button(app,vp,3);
        if len(&app.doc.live.scene.world.trails) != 1 || !fx_line(app,"trail.set Life 3") ||
            fx_line(app,"trail.set Spacing 9") || fx_line(app,"vfx.curve Alpha 0 1 4 -1") { return 29; }
        let mut c: AkScriptContext = zero<AkScriptContext>();
        let target: AkScriptRef = ak_script_ref(id);
        ak_vfx_stop(&mut c,target);
        if !ak_script_output_valid(&app.doc.live.scene,&c.output) || !ak_script_apply_at(&mut app.doc.live.scene.world,&c.output,2.0) ||
            ak_vfx_span(&app.doc.live.scene.world.entities[slot],2.0).count != 0 { return 30; }
        c.output.count = 0;
        ak_vfx_play(&mut c,target);
        if !ak_script_output_valid(&app.doc.live.scene,&c.output) || !ak_script_apply_at(&mut app.doc.live.scene.world,&c.output,5.0) ||
            ak_vfx_span(&app.doc.live.scene.world.entities[slot],5.0).count != 1 { return 31; }
        ak_simulation_trails(&mut app.doc.live.scene.world,5.25);
        if app.doc.live.scene.world.entities[slot].fx_state.count != 1 { return 32; }
        c.output.count = 0; ak_vfx_clear_trail(&mut c,target);
        if !ak_script_output_valid(&app.doc.live.scene,&c.output) || !ak_script_apply_at(&mut app.doc.live.scene.world,&c.output,5.25) ||
            app.doc.live.scene.world.entities[slot].fx_state.count != 0 { return 33; }
        c.output.signals[0].target.generation = id.generation+1;
        if ak_script_output_valid(&app.doc.live.scene,&c.output) { return 34; }
        fx_button(app,vp,1); fx_button(app,vp,3);
        if len(&app.doc.live.scene.world.decals) != 1 || !ak_fx_toggle(&mut app.doc,630) || !fx_line(app,"decal.set Glow 2") ||
            fx_line(app,"decal.set Metal 2") || !fx_line(app,"decal.remove") || len(&app.doc.live.scene.world.decals) != 0 { return 35; }
        app.view.ortho = true;
        fx_button(app,vp,0); fx_button(app,vp,3);
        if !app.view.ortho || (app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].components & 64) == 0 { return 37; }
        return 0;
    }
    fn main() -> I32 {
        let emission: I32 = probe_emission(); if emission != 0 { return emission; }
        let trace: I32 = probe_trace(); if trace != 0 { return trace; }
        let mut app: AkEditor = zero<AkEditor>();
        let panel: I32 = probe_panel(&mut app); if panel != 0 { return panel; }
        os_console(utf8_bytes("VFX shapes, timing, curves, trace history, inspector, undo and script commands passed\n"),false);
        return 0;
    }
}
