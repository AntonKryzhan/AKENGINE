module ak.rendercost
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

    fn run_case(setting: USize, full: Bool) -> I32 {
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
        if full {
            if !ak_land_scatter(&mut app.doc,AkPlantBand(false,4000,8,38.0,-32768.0,32768.0,0.6,1.3)) ||
                !ak_land_scatter(&mut app.doc,AkPlantBand(false,4000,22,38.0,-32768.0,32768.0,0.6,1.3)) ||
                !ak_land_scatter(&mut app.doc,AkPlantBand(true,120,31,38.0,-32768.0,32768.0,0.6,1.3)) { return 182; }
        }
        app.gpu.probes = cast<U32>(setting & 3); app.gpu.no_shadows = setting == 4;
        app.doc.live.selected = AkEntityId(1,1);
        if app.play.active || app.desk.game || app.doc.live.selected.index == 0 { return 173; }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let surface: Array<USize,5> = array<Array<USize,5>>(3,0,0,920,560);
        ak_view_attach(&mut target,surface);
        let r: AkWorkspace = ak_workspace(920,560);
        if !ak_frame_resize(&mut canvas.frame,920,560) { return 182; }
        ak_prof_open(&mut app.perf,0);
        for i in 0..14 {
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
        let mut path: Buffer<U8> = ak_text_copy(utf8_bytes("run-"));
        if full { ak_text_append(&mut path,utf8_bytes("plants-")); }
        ak_text_unsigned(&mut path,cast<U64>(setting));
        ak_text_append(&mut path,utf8_bytes(".json"));
        if !ak_prof_save(&app.perf,slice(&path,0,len(&path))) { return 200; }
        return 0;
    }
    fn main() -> I32 {
        for i in 0..6 {
            let status: I32 = run_case(i%5,i==3 || i==5);
            if status != 0 { return status; }
        }
        return run_case(3,false);
    }
}
