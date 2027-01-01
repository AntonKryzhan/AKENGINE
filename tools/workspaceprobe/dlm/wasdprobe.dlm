module ak.wasdprobe
import ak.editor.interaction

native {
    fn wasd_key(app: &mut AkEditor, r: AkWorkspace, m: &mut AkSceneMotion, kind: U64, key: U64, repeat_: U64, now: U64) -> Bool {
        let event: Array<U64,4> = array<Array<U64,4>>(kind,key,repeat_,0);
        if ak_scene_motion_key(app,r.viewport,m,&event,now) { return true; }
        ak_shell_key(app,r,&event);
        return false;
    }

    fn wasd_distance(app: &mut AkEditor, r: AkWorkspace, steps: USize) -> Bool {
        let mut m: AkSceneMotion = AkSceneMotion(r.viewport.x+100,r.viewport.y+100,0,0);
        let start: AkRasterCamera = ak_view_camera(app.view);
        let stamp: AkViewStamp = ak_view_stamp(&*app,1);
        if !wasd_key(app,r,&mut m,10,ak_input_ascii("w"),0,0) { return false; }
        for i in 0..steps {
            let now: U64 = 1000000000*cast<U64>(i+1)/cast<U64>(steps);
            if !ak_scene_motion_tick(app,r.viewport,&mut m,now) { return false; }
        }
        if !wasd_key(app,r,&mut m,11,ak_input_ascii("w"),0,1000000000) || m.held != 0 ||
            ak_scene_motion_tick(app,r.viewport,&mut m,1100000000) || ak_view_same(stamp,ak_view_stamp(&*app,1)) { return false; }
        let delta: AkVec3 = ak_world_relative(ak_view_camera(app.view).position,start.position,1024.0);
        let local: AkVec3 = ak_geo_rotate(start.view,delta);
        return abs(local.x) < 0.0001 && abs(local.y) < 0.0001 && abs(local.z-6.0) < 0.0001;
    }

    fn wasd_flight(app: &mut AkEditor, r: AkWorkspace) -> I32 {
        let vp: AkRect = r.viewport;
        let mut m: AkSceneMotion = AkSceneMotion(vp.x+vp.w/2,vp.y+vp.h/2,0,0);
        let q: U64 = ak_input_ascii("q"); let e: U64 = ak_input_ascii("e");
        let x: U64 = cast<U64>(m.x); let y: U64 = cast<U64>(m.y);
        let press: Array<U64,4> = array<Array<U64,4>>(2,x,y,3);
        let release: Array<U64,4> = array<Array<U64,4>>(3,x,y,3);
        let faster: Array<U64,4> = array<Array<U64,4>>(8,x,y,1);
        let slower: Array<U64,4> = array<Array<U64,4>>(8,x,y,2);
        let mut target: AkViewport = zero<AkViewport>();
        if !ak_frame_resize(&mut target.frame,cast<USize>(vp.w),cast<USize>(vp.h)) { return 24; }
        app.view = ak_view_default();
        app.view.focus = ak_world_make(1.0,511.9,-3.0,1024.0);
        let start: AkWorldPosition = app.view.focus;
        if !ak_editor_pointer(app,r,&target,&press) || app.drag.button != 3 { return 25; }
        for i in 0..3 { if !ak_editor_pointer(app,r,&target,&faster) { return 26; } }
        if app.flight_step != 3 || app.view.distance != 12.0 || !ak_editor_pointer(app,r,&target,&release) ||
            app.drag.button != 0 || app.flight_step != 3 { return 27; }
        if !wasd_key(app,r,&mut m,10,e,0,0) || !ak_scene_motion_tick(app,vp,&mut m,50000000) { return 28; }
        let lift: AkVec3 = ak_world_relative(app.view.focus,start,1024.0);
        if abs(lift.y-0.6) > 0.0001 || abs(lift.x)+abs(lift.z) > 0.0001 || ak_world_cells_equal(app.view.focus.cell,start.cell) { return 29; }
        if !wasd_key(app,r,&mut m,10,q,0,50000000) || ak_scene_motion_tick(app,vp,&mut m,100000000) ||
            !wasd_key(app,r,&mut m,11,e,0,100000000) || !wasd_key(app,r,&mut m,11,q,0,150000000) ||
            ak_geo_length(ak_world_relative(app.view.focus,start,1024.0)) > 0.0001 { return 30; }
        let d: U64 = ak_input_ascii("d");
        if !wasd_key(app,r,&mut m,10,d,0,150000000) || !wasd_key(app,r,&mut m,10,q,0,150000000) ||
            !wasd_key(app,r,&mut m,11,d,0,200000000) || !wasd_key(app,r,&mut m,11,q,0,200000000) ||
            abs(ak_geo_length(ak_world_relative(app.view.focus,start,1024.0))-0.6) > 0.0001 { return 31; }
        if !ak_editor_pointer(app,r,&target,&press) { return 32; }
        for i in 0..3 { ak_editor_pointer(app,r,&target,&slower); }
        if app.flight_step != 0 { return 33; }
        for i in 0..32 { ak_editor_pointer(app,r,&target,&slower); }
        if app.flight_step != -12 || abs(ak_view_flight_speed(12.0,app.flight_step,false)-0.375) > 0.0001 { return 34; }
        for i in 0..32 { ak_editor_pointer(app,r,&target,&faster); }
        if app.flight_step != 12 || abs(ak_view_flight_speed(12.0,app.flight_step,true)-384.0) > 0.001 { return 35; }
        if !ak_editor_pointer(app,r,&target,&release) || app.view.distance != 12.0 ||
            !ak_editor_pointer(app,r,&target,&faster) || abs(app.view.distance-10.0) > 0.0001 || app.flight_step != 12 { return 36; }
        app.view.ortho = true;
        if wasd_key(app,r,&mut m,10,q,0,0) || wasd_key(app,r,&mut m,11,q,0,0) || wasd_key(app,r,&mut m,10,e,0,0) ||
            wasd_key(app,r,&mut m,11,e,0,0) || m.held != 0 { return 37; }
        return 0;
    }

    fn main() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.bindings = ak_input_defaults();
        if !ak_edit_new(&mut app.doc,false) { return 1; }
        let revision: U64 = app.doc.live.revision;
        let selected: AkEntityId = app.doc.live.selected;
        let r: AkWorkspace = ak_workspace(1440,900);
        let vp: AkRect = r.viewport;
        let mut m: AkSceneMotion = AkSceneMotion(vp.x+vp.w/2,vp.y+vp.h/2,0,0);
        let w: U64 = ak_input_ascii("w"); let a: U64 = ak_input_ascii("a");
        let s: U64 = ak_input_ascii("s"); let d: U64 = ak_input_ascii("d");
        app.view.tool = 19;
        if !wasd_distance(&mut app,r,30) || !wasd_distance(&mut app,r,144) || app.view.tool != 19 { return 2; }
        app.view.yaw = 0.0; app.view.pitch = 0.0;
        app.view.focus = ak_world_make(511.9,0.0,0.0,1024.0);
        let origin: AkWorldPosition = app.view.focus;
        if !wasd_key(&mut app,r,&mut m,10,d,0,0) || !wasd_key(&mut app,r,&mut m,10,w,0,0) ||
            !wasd_key(&mut app,r,&mut m,10,w,1,50000000) || !ak_scene_motion_tick(&mut app,vp,&mut m,100000000) { return 3; }
        let delta: AkVec3 = ak_world_relative(app.view.focus,origin,1024.0);
        if abs(ak_geo_length(delta)-0.6) > 0.0001 || abs(delta.x-delta.z) > 0.0001 || delta.x <= 0.0 ||
            ak_world_cells_equal(app.view.focus.cell,origin.cell) { return 4; }
        wasd_key(&mut app,r,&mut m,10,a,0,100000000);
        wasd_key(&mut app,r,&mut m,10,s,0,100000000);
        if ak_scene_motion_tick(&mut app,vp,&mut m,200000000) { return 5; }
        wasd_key(&mut app,r,&mut m,11,w,0,200000000);
        wasd_key(&mut app,r,&mut m,11,d,0,200000000);
        if !ak_scene_motion_tick(&mut app,vp,&mut m,300000000) ||
            ak_geo_length(ak_world_relative(app.view.focus,origin,1024.0)) > 0.0001 { return 6; }
        wasd_key(&mut app,r,&mut m,11,s,0,300000000);
        wasd_key(&mut app,r,&mut m,10,0x1ffe1,0,300000000);
        if !ak_scene_motion_tick(&mut app,vp,&mut m,2300000000) ||
            abs(ak_world_relative(app.view.focus,origin,1024.0).x+2.4) > 0.0001 { return 7; }
        wasd_key(&mut app,r,&mut m,12,0,0,2300000000);
        if m.held != 0 || !app.input.unfocused || wasd_key(&mut app,r,&mut m,10,w,0,2400000000) { return 8; }
        wasd_key(&mut app,r,&mut m,12,1,0,2500000000);
        if wasd_key(&mut app,r,&mut m,10,w,1,2500000000) || m.held != 0 { return 9; }
        wasd_key(&mut app,r,&mut m,11,w,0,2500000000);
        app.field_ = 34;
        if wasd_key(&mut app,r,&mut m,10,a,0,0) || wasd_key(&mut app,r,&mut m,5,a,0,0) ||
            len(&app.text) != 1 || m.held != 0 { return 10; }
        wasd_key(&mut app,r,&mut m,11,a,0,0);
        app.field_ = 0;
        wasd_key(&mut app,r,&mut m,10,0x1ffe3,0,0);
        if ak_scene_motion_allowed(&app,vp,m) { return 11; }
        wasd_key(&mut app,r,&mut m,11,0x1ffe3,0,0);
        app.desk.game = true;
        if ak_scene_motion_allowed(&app,vp,m) { return 12; }
        app.play.active = true;
        if wasd_key(&mut app,r,&mut m,10,w,0,0) || !ak_input_key(&app.input,w).down { return 13; }
        wasd_key(&mut app,r,&mut m,11,w,0,0);
        app.desk.game = false; app.play.active = false;
        m.x = 0;
        if wasd_key(&mut app,r,&mut m,10,w,0,0) || app.view.tool != 18 { return 14; }
        wasd_key(&mut app,r,&mut m,11,w,0,0);
        m.x = vp.x+vp.w/2;
        if !wasd_key(&mut app,r,&mut m,10,w,0,0) { return 15; }
        app.graphics.open = true;
        if ak_scene_motion_tick(&mut app,vp,&mut m,10000000) || m.held != 0 { return 16; }
        app.graphics.open = false;
        app.view.ortho = true;
        if !wasd_key(&mut app,r,&mut m,10,w,0,0) || !wasd_key(&mut app,r,&mut m,11,w,0,50000000) ||
            abs(app.view.focus.z-0.3) > 0.0001 || abs(app.view.focus.y) > 0.0001 || app.view.distance != 12.0 { return 17; }
        app.view.ortho = false;
        let target: AkViewport = zero<AkViewport>();
        let wheel: Array<U64,4> = array<Array<U64,4>>(8,cast<U64>(m.x),cast<U64>(m.y),1);
        if !ak_editor_pointer(&mut app,r,&target,&wheel) || abs(app.view.distance-10.0) > 0.0001 { return 18; }
        let mut cam: AkRasterCamera = ak_view_camera(app.view);
        cam.tangent_y = 0.35;
        cam.view = ak_geo_axis_angle(AkVec3(0.0,0.0,1.0),0.75);
        if !ak_view_match(&mut app.view,cam,10.0,1.5) || !ak_view_travel(&mut app.view,1.0,0.0,0.1,false) ||
            !ak_view_matched(app.view) { return 19; }
        let after: AkRasterCamera = ak_view_camera(app.view);
        let shift: AkVec3 = ak_geo_rotate(cam.view,ak_world_relative(after.position,cam.position,1024.0));
        if after.tangent_y != cam.tangent_y || after.view.z != cam.view.z || abs(shift.x-0.5) > 0.0001 || abs(shift.y) > 0.0001 { return 20; }
        app.drag = ak_drag_begin(app.view,3,200.0,200.0);
        if !wasd_key(&mut app,r,&mut m,10,w,0,0) || !ak_scene_motion_tick(&mut app,vp,&mut m,50000000) { return 21; }
        let moved: AkWorldPosition = app.view.focus;
        ak_drag_move(&mut app.drag,&mut app.view,&mut app.doc,150.0,200.0,600.0);
        if ak_geo_length(ak_world_relative(app.view.focus,moved,1024.0)) > 0.0001 ||
            !ak_scene_motion_tick(&mut app,vp,&mut m,100000000) || app.view.focus.x <= moved.x { return 22; }
        wasd_key(&mut app,r,&mut m,13,0,0,100000000);
        if m.held != 0 || app.doc.live.revision != revision || app.doc.live.selected.index != selected.index { return 23; }
        let flight: I32 = wasd_flight(&mut app,r);
        if flight != 0 { return flight; }
        if app.doc.live.revision != revision || app.doc.live.selected.index != selected.index { return 38; }
        os_console(utf8_bytes("Scene WASD/QE, timing, views, wheel speed and mouse controls passed\n"),false);
        return 0;
    }
}
