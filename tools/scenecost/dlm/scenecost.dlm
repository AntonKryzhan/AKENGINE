module ak.scenecost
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
            if !ak_view_wait(&*target,&mut app.perf) { return false; }
        }
        return false;
    }

    fn run_case(setting: USize, terrain: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.view.aspect = 320.0/180.0;
        app.scanned = true; app.workers = 5;
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,64,10.0,17) { return 171; }
        ak_editor_frame_scene(&mut app);
        app.view.distance = 9.0; app.view.focus = origin;
        ak_jobs_prepare(&mut app.doc.library.workers,5,8120);
        app.doc.live.scene.world.weather = ak_weather_default();app.doc.live.scene.world.weather.water = true;
        app.doc.live.scene.world.post.enabled = false;
        if setting != 0 {
            app.doc.live.scene.world.post.values[10] = 1.0; app.doc.live.scene.world.post.akari[3] = 1.0;
            app.doc.live.scene.world.post.akari[13] = cast<F32>(setting-1);
        }
        app.gpu.rays = 0; app.gpu.probes = 3; app.gpu.gi_rays = 4;
        if !terrain { app.doc.live.selected = AkEntityId(1,1); }

        if app.play.active || app.desk.game || app.doc.live.selected.index == 0 { return 173; }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,1000,620);
        ak_view_attach(&mut target,surface);
        let r: AkWorkspace = ak_workspace(1000,620);
        if !ak_frame_resize(&mut canvas.frame,1000,620) { return 182; }
        ak_prof_open(&mut app.perf,0);
        for i in 0..32 {
            let frame_start: U64 = os_monotonic_ns();
            app.view.yaw = app.view.yaw+2.5; app.view.focus.x = app.view.focus.x-0.52;
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,r) || !ak_view_direct(&target) || !target.active { return 184; }
            let result: AkVkStatus = ak_view_present(&mut target,&mut app,&canvas.frame);
            if (result.result != 0 && result.result != 1000001003) || !probe_retire(&mut target,&mut app) { return 198; }
            if app.perf.total != cast<U64>(i+1) || app.perf.samples[i].cpu[5] == 0 { return 199; }
            let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("select "));
            ak_text_unsigned(&mut line,cast<U64>(app.doc.live.selected.index));
            ak_prof_value(&mut line," frame ",cast<U64>(i));
            ak_prof_value(&mut line," ns ",app.perf.samples[i].cpu[5]); ak_prof_value(&mut line," total ",os_monotonic_ns()-frame_start);push(&mut line,U8(10));
            os_console(slice(&line,0,len(&line)),true);
        }
        let mut path: Utf8 = "Camera.json";
        if terrain { path = "Terrain.json"; }
        if !ak_prof_save(&app.perf,utf8_bytes(path)) { return 200; }
        return 0;
    }
    fn main() -> I32 {
        let status: I32 = run_case(0,false);
        if status != 0 { return status; }
        return run_case(0,true);
    }
}
