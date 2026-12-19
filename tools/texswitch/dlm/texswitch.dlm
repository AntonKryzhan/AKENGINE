module ak.texswitch
import ak.editor.interaction
native {
    fn probe_retire(target: &mut AkViewport, app: &mut AkEditor) -> Bool {
        let start: U64 = os_monotonic_ns();
        let mut timeout: U64 = 10000000000;
        if target.gpu.presents == 0 { timeout = 120000000000; }
        while os_monotonic_ns()-start < timeout {
            let status: AkVkStatus = ak_view_ready(target,&mut app.perf);
            if status.result == 0 { return true; }
            if status.result != 1 && status.result != 2 { ak_view_failed(target,status); return false; }
            if !ak_screen_wait(&target.gpu) { return false; }
        }
        return false;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults(); app.scanned = true; app.workers = 4;
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),64.0,64,10.0,17) { return 1; }
        let original: U64 = app.doc.live.revision;
        let line: Buffer<U8> = ak_text_copy(utf8_bytes("view.vfx"));
        if !ak_editor_line(&mut app,&line) { return 2; }
        let r: AkWorkspace = ak_workspace(1450,850);
        let vp: AkRect = r.viewport;
        let add: AkRect = ak_fx_tool(vp,3);
        let fire: AkRect = ak_fx_tool(vp,9);
        ak_fx_press(&mut app,vp,add.x+4,add.y+4);
        ak_fx_press(&mut app,vp,fire.x+4,fire.y+4);
        if app.doc.live.revision == original { return 3; }
        let mut count: USize = 0;
        while app.doc.live.revision != original {
            if count > 8 || !ak_edit_history(&mut app.doc,false) { return 4; }
            count = count+1;
        }
        app.media.panel = 0;
        ak_editor_frame_scene(&mut app);
        app.gpu.rays = 0;
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        ak_view_attach(&mut target,array<Array<USize,5>>(3,0,0,1450,850));
        if !ak_frame_resize(&mut canvas.frame,1450,850) { return 5; }
        ak_prof_open(&mut app.perf,0);
        for cycle in 0..3 {
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || !ak_view_direct(&target) { return 6; }
            if ak_view_present(&mut target,&mut app,&canvas.frame).result != 0 { return 7; }
            target.background = true;
            let tab: AkRect = ak_tex_tab(r);
            let click: Array<U64,4> = array<Array<U64,4>>(2,cast<U64>(tab.x+4),cast<U64>(tab.y+4),1);
            let start: U64 = os_monotonic_ns();
            if !ak_editor_pointer(&mut app,r,&target,&click) || !app.tex.open || len(&app.tex.entries) != 530 { return 8; }
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) { return 9; }
            if !probe_retire(&mut target,&mut app) { return 10; }
            target.gpu.defer_present = true;
            if ak_view_present(&mut target,&mut app,&canvas.frame).result != 0 { return 11; }
            if !probe_retire(&mut target,&mut app) { return 12; }
            if cycle == 0 { ak_tex_key(&mut app.tex,0x1ff1b,false,false,0); }
            while len(&target.tex_jobs) != 0 {
                if ak_tex_poll(&mut target.tex_jobs,&mut app.tex) { break; }
                if os_monotonic_ns()-start > 120000000000 { return 13; }
            }
            if cycle != 0 {
                if app.tex.width != 256 || len(&app.tex.image) != 65536 { return 14; }
                if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) { return 15; }
                ak_tex_key(&mut app.tex,0x1ff1b,false,false,0);
            }
            if app.tex.open || app.doc.live.revision != original { return 16; }
            target.background = false;
        }
        if !ak_editor_present_failed(&mut target,&mut app,AkVkStatus(-1003,"Injected composite error"),true) ||
            target.mode != 1 || !target.gpu.disabled || app.doc.live.revision != original || len(&app.doc.error) == 0 { return 17; }
        if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) { return 18; }
        os_console(utf8_bytes("VFX edits, Undo, landscape, Vulkan frame in flight, TEXGEN, Esc and reopen passed\n"),false);
        return 0;
    }
}
