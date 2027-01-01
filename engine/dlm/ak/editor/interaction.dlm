module ak.editor.interaction
import ak.editor.studio

native {
    // Only keys first pressed over Scene belong to the camera. A later
    // modifier release or auto-repeat must not turn a shortcut into travel.
    record AkSceneMotion repr(C) { x: I32; y: I32; held: U32; last: U64; }

    fn ak_scene_motion_allowed(app: &AkEditor, vp: AkRect, motion: AkSceneMotion) -> Bool {
        if app.input.unfocused || app.play.active || app.desk.game || app.media.panel != 0 || app.ui.open || app.tex.open ||
            app.field_ != 0 || app.number.field_ != 0 || app.pending != 0 || app.desk.menu != 0 || app.desk.split != 0 ||
            app.scroll.target != 0 || app.drop.kind != 0 || app.browser.info || app.importer.open || app.grade.open ||
            app.project_panel || app.graphics.open || app.graph.open || app.nodes_menu.mode != 0 || app.terrain.drag != 0 ||
            (app.land.open && (app.terrain.page == 4 || app.terrain.page == 5)) || (ak_input_modifiers(&app.input)&1) != 0 ||
            ak_input_key(&app.input,0x1ffe9).down || ak_input_key(&app.input,0x1ffea).down { return false; }
        // Perspective orbit changes only the angles. Pan restores the initial
        // pivot on each mouse move, so it must own the camera exclusively.
        if app.drag.button != 0 { return app.drag.button == 3 && !app.view.ortho && ak_view_navigating(app); }
        return vp.w >= 150 && vp.h >= 125 && ak_rect_hit(vp,motion.x,motion.y);
    }

    fn ak_scene_motion_tick(app: &mut AkEditor, vp: AkRect, motion: &mut AkSceneMotion, now: U64) -> Bool {
        if app.view.ortho { motion.held = motion.held&15; }
        if motion.held == 0 { return false; }
        if !ak_scene_motion_allowed(&*app,vp,*motion) { motion.held = 0; return false; }
        let elapsed: U64 = saturating_sub(now,motion.last);
        motion.last = now;
        let mut right: F32 = 0.0;
        let mut forward: F32 = 0.0;
        let mut up: F32 = 0.0;
        if (motion.held&1) != 0 { forward = forward+1.0; }
        if (motion.held&2) != 0 { forward = forward-1.0; }
        if (motion.held&4) != 0 { right = right-1.0; }
        if (motion.held&8) != 0 { right = right+1.0; }
        if (motion.held&16) != 0 { up = up-1.0; }
        if (motion.held&32) != 0 { up = up+1.0; }
        let fast: Bool = (ak_input_modifiers(&app.input)&2) != 0;
        let step: I32 = app.flight_step;
        let seconds: F32 = ak_geo_min_scalar(0.1,cast<F32>(elapsed)*0.000000001);
        return ak_view_fly(&mut app.view,right,forward,up,seconds,fast,step);
    }

    fn ak_scene_motion_key(app: &mut AkEditor, vp: AkRect, motion: &mut AkSceneMotion, event: &Array<U64,4>, now: U64) -> Bool {
        if event[0] == 12 || event[0] == 13 { motion.held = 0; return false; }
        if event[0] != 10 && event[0] != 11 { return false; }
        let key: U64 = event[1];
        if event[0] == 10 && (key == 0x1ff1b || key == 0x1ffe3 || key == 0x1ffe4 || key == 0x1ffe9 || key == 0x1ffea) {
            motion.held = 0; return false;
        }
        let mut bit: U32 = 0;
        if key == ak_input_ascii("w") { bit = 1; }
        else if key == ak_input_ascii("s") { bit = 2; }
        else if key == ak_input_ascii("a") { bit = 4; }
        else if key == ak_input_ascii("d") { bit = 8; }
        else if key == ak_input_ascii("q") { bit = 16; }
        else if key == ak_input_ascii("e") { bit = 32; }
        else { return false; }
        if event[0] == 11 {
            if (motion.held&bit) == 0 { return false; }
            ak_scene_motion_tick(app,vp,motion,now);
            motion.held = motion.held & ~bit;
            return true;
        }
        if app.view.ortho && bit >= 16 { return false; }
        if event[2] != 0 { return (motion.held&bit) != 0; }
        if !ak_scene_motion_allowed(&*app,vp,*motion) { motion.held = 0; return false; }
        ak_scene_motion_tick(app,vp,motion,now);
        motion.held = motion.held|bit;
        motion.last = now;
        return true;
    }

    // Keep the cadence independent of render time and the OS timer quantum.
    // Rebase after a missed interval instead of issuing catch-up frames.
    fn ak_view_deadline(previous: U64, now: U64, period: U64) -> U64 {
        if period == 0 { return 0; }
        if previous == 0 || previous > now || now-previous >= period {
            return saturating_add(now,period);
        }
        return saturating_add(previous,period);
    }

    fn ak_view_delay(deadline: U64, now: U64) -> USize {
        if deadline <= now { return 0; }
        if deadline-now >= 100000000 { return 100; }
        return cast<USize>((deadline-now+999999)/1000000);
    }

    fn ak_view_attach(target: &mut AkViewport, surface: Array<USize,5>) -> Unit {
        // Retire any prior offscreen capture before attaching or releasing the native window.
        if len(&target.gpu.live) != 0 {
            let session: &AkViewSession = resource_get(&target.gpu.live[0]);
            if len(&session.host) != 0 { ak_vk_window_store(resource_get(&session.host[0])); }
        }
        target.gpu.live = buffer<Resource<AkViewSession,ak_view_finish>>(0);
        target.first_submit = false;
        resize(&mut target.startup,0);
        target.gpu.native_ = surface;
        target.stamp.valid = false;
        target.active = false;
        target.reported = 0;
    }

    fn ak_view_wait(target: &AkViewport, profile: &mut AkProfile) -> Bool {
        let mut serial: U64 = ak_prof_serial(&*profile);
        if serial != 0 && len(&target.gpu.live) != 0 {
            unsafe {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                if len(&session.screens) != 0 && session.screens[0].count != 0 && !session.screens[0].reading {
                    let screen: &AkEditorScreen = &session.screens[0];
                    serial = screen.ring[screen.head].serial;
                } else if len(&session.frames) != 0 && resource_get(&session.frames[0]).pending {
                    serial = resource_get(&session.frames[0]).perf.serial;
                }
            }
        }
        let start: U64 = ak_prof_clock(serial);
        let ok: Bool = ak_screen_wait(&target.gpu);
        if ok { ak_prof_pacing(profile,serial,0,start); }
        return ok;
    }

    fn ak_view_ready(target: &mut AkViewport, profile: &mut AkProfile) -> AkVkStatus {
        unsafe {
            let status: AkVkStatus = ak_screen_poll(&mut target.gpu,profile);
            if target.first_submit {
                if status.result == 1 || status.result == 2 { return ak_vk_ok(); }
                target.first_submit = false;
                target.stamp.valid = false;
                if status.result == 0 { os_console(utf8_bytes("AK startup: first Vulkan frame ready\n"),false); }
            }
            return status;
        }
    }

    fn ak_view_present(target: &mut AkViewport, app: &mut AkEditor, canvas: &AkFrameBuffer) -> AkVkStatus {
        if target.first_submit || target.gpu.native_[0] == 0 || len(&target.gpu.live) == 0 { return AkVkStatus(3,"CPU canvas"); }
        unsafe {
            {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                if len(&session.frames) == 0 { return AkVkStatus(3,"CPU canvas"); }
            }
            let scene: Bool = target.region.w > 0 && !target.stamp.game && !(app.sky_panel && app.sky_page != 0) &&
                (app.media.panel != 5 || app.fx.tab != 0);
            let mut selected: U32 = 0;
            if scene { selected = target.stamp.selected.index; }
            let started: U64 = ak_prof_start(&app.perf);
            target.gpu.limit = app.graphics.limit;
            app.perf.current.limit_ns = target.policy.target_ns;
            let before: U64 = target.gpu.presents;
            let shown: AkVkStatus = ak_screen_show(&mut target.gpu,canvas,target.region,target.stamp.view,
                scene && target.stamp.grid,selected,target.frame.perf.serial,&mut app.perf);
            if app.perf.active && target.gpu.presents != before { ak_prof_present(&mut app.perf,os_monotonic_ns()); }
            if started != 0 && target.frame.perf.serial == ak_prof_serial(&app.perf) {
                ak_prof_end(&mut app.perf,12,started);
                if shown.result == 0 || shown.result == 1000001003 {
                    let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                    let screen: &AkEditorScreen = &session.screens[0];
                    let m: &mut AkPerfMemory = &mut app.perf.current.memory;
                    if m.vk == 0 { ak_vk_frame_allocations(resource_get(&session.frames[0]),m); }
                    for j in 0..len(&screen.ring) { ak_vk_prof_allocation(m,resource_get(&screen.ring[j].ui)); }
                    ak_vk_prof_allocation(m,resource_get(&screen.hit));
                    m.slots = len(&screen.ring);
                    m.upload = m.upload+target.gpu.ui_bytes;
                }
                ak_prof_commit(&mut app.perf,2);
            }
            return shown;
        }
    }

    // A composite failure during a tool switch must not terminate the editor
    // or throw away an unsaved session, even in forced Vulkan mode.
    fn ak_editor_present_failed(target: &mut AkViewport, app: &mut AkEditor, status: AkVkStatus, switching: Bool) -> Bool {
        ak_editor_event(status.operation,status.result);
        if switching {
            target.mode = 1;
            app.doc.error = ak_text_copy(utf8_bytes("Vulkan presentation failed. Using CPU viewport for this session. Check AKEditor log in Temp."));
            ak_editor_event("Editor presentation fallback",status.result);
        }
        return ak_view_failed(target,status);
    }

    fn ak_view_failed(target: &mut AkViewport, status: AkVkStatus) -> Bool {
        target.first_submit = false;
        target.gpu.failure = status;
        target.gpu.live = buffer<Resource<AkViewSession,ak_view_finish>>(0);
        target.gpu.disabled = true; target.active = false;
        target.stamp.valid = false; target.gpu.refine = false;
        ak_view_log_failure("Vulkan editor presentation failed: ",status);
        return target.mode != 2;
    }

    fn ak_view_needs_id(target: &AkViewport, app: &AkEditor, r: AkWorkspace, event: &Array<U64,4>) -> Bool {
        if app.browser.info || app.importer.open || app.grade.open || (app.tex.open && !app.play.active) || !ak_view_direct(target) || app.graphics.open || app.project_panel || app.desk.menu != 0 ||
            app.desk.split != 0 || app.ui.open || app.media.panel != 0 || app.desk.game ||
            event[1] > 2147483647 || event[2] > 2147483647 || event[3] != 1 { return false; }
        if event[0] == 2 {
            if app.desk.hand || app.field_ != 0 || app.drag.button != 0 || ak_input_key(&app.input,0x1ffe9).down ||
                ak_input_key(&app.input,0x1ffea).down { return false; }
        } else if event[0] != 3 || !app.drop.active { return false; }
        let x: I32 = cast<I32>(event[1]);
        let y: I32 = cast<I32>(event[2]);
        return ak_rect_hit(r.viewport,x,y) && ak_marker_index(target,x-r.viewport.x,y-r.viewport.y) == 0;
    }

    fn ak_view_request_id(target: &mut AkViewport, x: I32, y: I32) -> AkVkStatus {
        if !ak_view_direct(&*target) || len(&target.gpu.live) == 0 || x < 0 || y < 0 { return AkVkStatus(-1003,"Editor pick unavailable"); }
        target.hit = AkViewHit(x,y,0);
        unsafe {
            {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                if len(&session.frames) == 0 || len(&session.screens) == 0 { return AkVkStatus(-1003,"Editor pick before present"); }
            }
            return ak_screen_pick(&mut target.gpu,cast<USize>(x),cast<USize>(y));
        }
    }

    fn ak_view_resolve_id(target: &mut AkViewport) -> Bool {
        if len(&target.gpu.live) == 0 { return false; }
        unsafe {
            let session: &AkViewSession = resource_get(&target.gpu.live[0]);
            if len(&session.screens) == 0 || session.screens[0].reading { return false; }
            target.hit.id = session.screens[0].object;
        }
        return true;
    }

    fn ak_editor_press(app: &mut AkEditor, layout: AkWorkspace, target: &AkViewport, x: I32, y: I32, button: U32) -> Unit {
        if app.drag.button != 0 || app.drop.kind != 0 || app.ui.drag.id.index != 0 || (app.field_ >= 270 && app.field_ <= 281) { return; }
        if app.field_ == 36 { ak_palette_press(app,layout,x,y); return; }
        if app.field_ == 67 || app.field_ == 68 { app.field_ = 0; return; }
        if app.field_ != 0 {
            let overlay: Bool = (app.arms.open && app.play.panel && app.field_ >= 850 && app.field_ <= 911) ||
                (app.health.open && app.play.panel && app.field_ >= 282 && app.field_ <= 295) ||
                (app.pools.open && app.play.panel && app.field_ >= 266 && app.field_ <= 268) ||
                (app.query.open && app.play.panel && (app.field_ == 264 || app.field_ == 265)) ||
                (app.sky_panel && (ak_sky_number(app.field_) || (app.field_ >= 920 && app.field_ < 930) || (app.field_ >= 157 && app.field_ < 230) || (app.field_ >= 830 && app.field_ < 850))) ||
                (app.land.open && app.field_ >= 785 && app.field_ <= 819);
            if !ak_editor_commit_text(app) { return; }
            if ak_rect_hit(layout.viewport,x,y) {
                if !overlay { return; }
                if app.sky_panel && !ak_rect_hit(AkRect(layout.viewport.x+8,layout.viewport.y+7,270,400),x,y) &&
                    !(app.sky_page == 0 && ak_sky_panel_hit(&*app,layout.viewport,x,y)) { return; }
                if app.land.open && y >= layout.viewport.y+70 && x >= layout.viewport.x+253 &&
                    !(app.terrain.page == 1 && ak_rect_hit(ak_paint_panel(&app.terrain,layout.viewport),x,y)) &&
                    !(ak_land_palette_inside(&app.terrain,layout.viewport,x,y) && ak_land_selected(&app.doc)) { return; }
            }
        }
        app.terrain.focused = false;
        if button == 1 && !app.project_panel && ak_scroll_press(app,layout,x,y) { return; }
        if ak_studio_press(app,layout,x,y,button) { return; }
        if app.desk.game && !app.play.active && ak_rect_hit(layout.viewport,x,y) { return; }
        if app.media.panel != 0 && ak_rect_hit(layout.viewport,x,y) {
            if button == 1 && app.media.panel == 5 { ak_fx_press(app,layout.viewport,x,y); }
            else if button == 1 && app.media.panel >= 3 { ak_ai_press(app,layout.viewport,x,y); }
            else if button == 1 { ak_media_press(app,layout.viewport,x,y); }
            return;
        }
        if !app.play.active && app.ui.open && ak_rect_hit(layout.viewport,x,y) {
            if button == 1 { ak_designer_press(app,layout.viewport,x,y); }
            return;
        }
        if (app.play.panel || ak_rect_hit(ak_component_button(layout.viewport),x,y)) &&
            ak_component_click(app,layout.viewport,x,y,button) { return; }
        if app.play.active {
            if !app.desk.game && app.play.flow.mode == 0 && ak_rect_hit(layout.viewport,x,y) {
                if button == 1 && ak_compass_press(app,layout.viewport,x,y) { return; }
                ak_view_press(app,target,x-layout.viewport.x,y-layout.viewport.y,button);
            } else if button == 1 && ak_rect_hit(layout.properties,x,y) {
                let rows: AkPanelRows = ak_panel_rows(&*app);
                let row: USize = cast<USize>((y-layout.properties.y)/29);
                if row < ak_panel_capacity(layout.properties) && row+app.inspector < len(&rows.fields) {
                    let f: USize = rows.fields[row+app.inspector];
                    if (f >= 2 && f <= 10 && ak_editor_live_ready(&*app,app.doc.live.selected)) || f >= 900 {
                        ak_inspect_press(app,layout,x,y,row,f);
                    }
                }
            }
            return;
        }
        if ak_rect_hit(layout.viewport,x,y) {
            if button == 1 && ak_compass_press(app,layout.viewport,x,y) { return; }
            if ak_sky_click(app,layout.viewport,x,y,button) { return; }
            if ak_graph_press(app,layout.viewport,x,y,button) { return; }
            if ak_mat_press(app,layout.viewport,x,y,button) { return; }
            if ak_land_click(app,layout.viewport,x,y,button) { return; }
            ak_view_press(app,target,x-layout.viewport.x,y-layout.viewport.y,button);
            return;
        }
        if button != 1 { return; }
        ak_editor_reset_message(app);
        if ak_rect_hit(layout.path,x,y) { ak_editor_command(app,38,utf8_bytes(""),true); return; }
        if ak_rect_hit(layout.search,x,y) { ak_editor_begin_text(app,34); return; }
        if ak_rect_hit(layout.scene,x,y) || ak_rect_hit(layout.files,x,y) {
            app.files = ak_rect_hit(layout.files,x,y);
            app.browser.browse = false;
            app.hierarchy = 0;
            app.reveal = true;
            resize(&mut app.filter,0);
            if app.files && !app.scanned { ak_editor_scan(app); }
            return;
        }
        let rows: AkPanelRows = ak_panel_rows(app);
        if ak_rect_hit(layout.properties,x,y) {
            let row: USize = cast<USize>((y-layout.properties.y)/29);
            if row >= ak_panel_capacity(layout.properties) || row+app.inspector >= len(&rows.fields) { return; }
            let field_: USize = rows.fields[row+app.inspector];
            if ak_inspect_press(app,layout,x,y,row,field_) { return; }
            if (field_ >= 600 && field_ <= 602) || field_ == 630 || field_ == 650 {
                ak_fx_toggle(&mut app.doc,field_);
            } else if field_ == 520 { ak_ai_set_field(&mut app.doc,&app.ai,field_,utf8_bytes("")); }
            else if (field_ >= 403 && field_ <= 405) || field_ == 427 || field_ == 428 || field_ == 431 || field_ == 432 {
                ak_media_set(&mut app.doc,&mut app.media,field_,utf8_bytes(""));
            } else if field_ == 435 { ak_track_press(app,2); }
            else if field_ == 327 || field_ == 329 || field_ == 330 || (field_ >= 340 && field_ <= 346) {
                ak_editor_reset_message(app);
                ak_widget_set(&mut app.doc,field_,utf8_bytes(""));
            } else { ak_editor_begin_text(app,field_); }
        }
    }

    fn ak_number_begin(app: &mut AkEditor, x: I32) -> Unit {
        if !ak_number_field(app.field_) || app.drag.button != 0 || app.number.track != 0 { return; }
        let mut start: F64 = 0.0;
        if !ak_number_parse(&mut app.text,&mut start) {
            if app.field_ != 717 && app.field_ != 764 { return; }
            start = 8.0;
        }
        app.number = AkNumberDrag(app.field_,x,start,false,0);
    }

    fn ak_number_slide(app: &mut AkEditor, x: I32, finish: Bool) -> Unit {
        let f: USize = app.number.field_;
        if app.number.track != 0 {
            if f == app.field_ {
                if f >= 168 && f < 222 { ak_fx_track_update(app,x); }
                else { ak_leaf_track(app,x); }
                if finish {
                    let n: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
                    if n == cast<F32>(app.number.start) { app.field_ = 0; }
                    else { ak_editor_commit_text(app); }
                }
            }
            if finish { app.number = zero<AkNumberDrag>(); }
            return;
        }
        let dx: F64 = cast<F64>(x)-cast<F64>(app.number.x);
        if f == app.field_ && (abs(dx) >= 3.0 || app.number.moved) {
            let mods: U32 = ak_input_modifiers(&app.input);
            let mut step: F64 = ak_number_step(f);
            if f >= 815 && f <= 816 && app.terrain.selected > 0 && app.terrain.selected <= len(&app.terrain.nodes) {
                let kind: USize = app.terrain.nodes[app.terrain.selected-1].kind;
                if (f == 815 && (kind <= 2 || kind == 12 || kind == 15 || kind == 18 || kind == 19 || (kind >= 5 && kind <= 7))) || (f == 816 && (kind <= 2 || ak_land_output(kind))) { step = 0.125; }
                if ak_land_integer(kind,f == 816) { step = 0.125; }
                if (kind == 14 || kind == 53 || kind == 54) && f == 816 { step = 2.0; }
                if (kind == 28 || kind == 29) && f == 815 { step = 0.5; }
            }
            if (mods & 2) != 0 { step = step*0.1; }
            if (mods & 1) != 0 { step = step*10.0; }
            let mut n: F64 = app.number.start+step*dx;
            let scale_index: USize = ak_paint_scale_index(f);
            if scale_index < 6 { n = cast<F64>(ak_paint_scale_limit(scale_index,cast<F32>(n))); }
            else if f >= 788 && f < 796 { n = cast<F64>(ak_land_size_limit(f-788,cast<F32>(n))); }
            else if f >= 796 && f < 800 { n = cast<F64>(ak_paint_limit(&app.terrain,f-796,cast<F32>(n))); }
            else if f >= 800 && f <= 816 { n = cast<F64>(ak_land_limit(&app.terrain,f-800,cast<F32>(n))); }
            else if abs(n) <= 1.0e30 && !ak_number_wide(f) && f != 82 && f != 332 && f != 50 {
                n = cast<F64>(ak_number_bound(&app.doc,f,cast<F32>(n)));
            }
            if ak_number_integer(f) { n = floor(n+0.5); }
            app.number.moved = true;
            app.text = ak_property_decimal(n,step >= 0.0001);
            app.caret = AkCaret(len(&app.text),0);
            if finish {
                if dx == 0.0 || n == app.number.start { app.field_ = 0; }
                else { ak_editor_commit_text(app); }
            }
        }
        if finish { app.number = zero<AkNumberDrag>(); }
    }

    fn ak_editor_pointer(app: &mut AkEditor, layout: AkWorkspace, target: &AkViewport, event: &Array<U64,4>) -> Bool {
        let vp: AkRect = layout.viewport;
        if vp.h < 125 || vp.w < 150 || event[1] > 2147483647 || event[2] > 2147483647 {
            if event[0] == 3 {
                app.desk.split = 0; app.ui.hud.capture = 0; app.ui.hud.hover = 0; app.ui.hud.dirty = true;
                ak_editor_cancel_drag(app); return true;
            }
            return false;
        }
        let x: I32 = cast<I32>(event[1]);
        let y: I32 = cast<I32>(event[2]);
        if app.browser.info { return ak_card_info_mouse(app,layout,x,y,event); }
        if app.importer.open { return ak_import_mouse(app,layout,x,y,event); }
        if app.grade.open { return ak_cc_mouse(app,layout,x,y,event[0],event[3]); }
        if app.tex.open && app.tex.editing != 0 && (event[0] == 2 || event[0] == 8) {
            if !ak_tex_accept_value(&mut app.tex) { return true; }
        }
        if app.scroll.target != 0 {
            if event[0] == 4 || event[0] == 3 { ak_scroll_move(app,y); }
            if event[0] == 3 { app.scroll = zero<AkScrollDrag>(); }
            return true;
        }
        if ak_nodes_pointer(app,vp,x,y,event[0],event[3]) { return true; }
        if !app.play.active && !app.graphics.open && !app.project_panel && app.desk.menu == 0 {
            if event[0] == 2 && ak_rect_hit(ak_studio_tab(layout),x,y) {
                if app.field_ != 0 && !ak_editor_commit_text(app) { return true; }
                if event[3] == 3 { ak_treegen_begin(app,utf8_bytes("")); }
                else if event[3] == 1 { ak_treegen_selected(app); }
                return true;
            }
            if event[0] == 2 && ak_rect_hit(ak_tex_tab(layout),x,y) {
                if app.field_ != 0 && !ak_editor_commit_text(app) { return true; }
                ak_editor_event("TEXGEN tab pressed, selection",cast<I32>(app.doc.live.selected.index));
                if app.tex.open { app.tex.open = false; app.tex.browser.capture = 0; }
                else if !ak_tex_begin(&mut app.tex) { app.doc.error = ak_text_copy(utf8_bytes("TEXGEN library missing. Open a recipe or create a node.")); }
                return true;
            }
            if app.tex.open {
                if app.tex.tab == 2 && app.tex.browser.capture != 0 {
                    return ak_tex_browser_pointer(app,vp,x,y,event[0],event[3]);
                }
                if event[0] == 2 && y >= 64 && y < 94 { app.tex.open = false; }
                else if app.tex.drag != 0 || app.tex.grip != 0 || ak_rect_hit(vp,x,y) {
                    if event[0] == 2 && app.field_ != 0 && !ak_editor_commit_text(app) { return true; }
                    return ak_tex_pointer(app,vp,x,y,event[0],event[3]);
                }
            }
        }
        if app.terrain.drag != 0 {
            if event[0] == 4 || (event[0] == 3 && event[3] == cast<U64>(app.terrain.button)) {
                if app.terrain.drag == 1 { ak_land_motion(app,vp,x,y,event[0] == 3); }
                else if app.terrain.drag == 6 { ak_land_gully_slide(&mut app.terrain,vp,x,event[0] == 3); }
                else { ak_land_nodes_motion(app,vp,x,y,event[0] == 3); }
            }
            return true;
        }
        if app.number.field_ != 0 && (event[0] == 4 || (event[0] == 3 && event[3] == 1)) {
            ak_number_slide(app,x,event[0] == 3); return true;
        }
        if app.graphics.open {
            let handled: Bool = ak_gfx_pointer(app,layout,x,y,event[0],event[3]);
            if handled && event[0] == 2 && event[3] == 1 { ak_number_begin(app,x); }
            return handled;
        }
        if app.desk.menu != 0 {
            if event[0] == 2 || event[0] == 4 { return ak_menu_hit(app,layout,x,y,event[0] == 2); }
            return false;
        }
        if app.desk.split != 0 {
            if event[0] == 4 || event[0] == 3 { ak_shell_split(app,layout,x,y,event[0] == 3); }
            return true;
        }
        if app.drag.button != 0 && app.drag.axis >= 12 {
            if event[0] == 4 || event[0] == 3 { ak_transform_slide(app,x,event[0] == 3); }
            return true;
        }
        if app.fx.drag != 0 {
            if event[0] == 4 || event[0] == 3 { ak_fx_drag(app,vp,x,y,event[0] == 3); }
            return true;
        }
        if app.ai.drag != 0 {
            if event[0] == 4 || event[0] == 3 { ak_ai_drag(app,x,y,event[0] == 3); }
            return true;
        }
        if app.media.drag != 0 {
            if event[0] == 4 || event[0] == 3 { ak_media_drag(app,vp,x,y,event[0] == 3); }
            return true;
        }
        if app.ui.drag.id.index != 0 {
            if event[0] == 4 || (event[0] == 3 && event[3] == 1) { ak_designer_drag(app,x,y,event[0] == 3); }
            return true;
        }
        if app.play.active && app.play.flow.mode >= 2 && app.media.panel == 0 && ak_rect_hit(vp,x,y) {
            if event[0] == 2 && event[3] == 1 && ak_flow_pointer(&mut app.play.flow,cast<USize>(vp.w),cast<USize>(vp.h),x-vp.x,y-vp.y) {
                app.ui.hud.dirty = true; app.play.previous = os_monotonic_ns(); return true;
            }
            return false;
        }
        if app.play.active && app.desk.game && event[0] == 3 { ak_control_pointer(&mut app.play.controls,&mut app.input,event); }
        if app.play.active && app.desk.game && app.media.panel == 0 && len(&app.doc.live.scene.world.widgets) != 0 {
            let debug: Bool = vp.w >= 388 && vp.h >= 490 && (ak_rect_hit(ak_component_button(vp),x,y) || (app.play.panel && (ak_rect_hit(ak_query_button(vp),x,y) || ak_rect_hit(ak_pool_button(vp),x,y) || ak_rect_hit(ak_module_button(vp),x,y) || ak_rect_hit(ak_physics_button(vp),x,y) ||
                ak_rect_hit(ak_component_box(vp),x,y))));
            if !ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,cast<USize>(vp.w),cast<USize>(vp.h),app.doc.live.revision,true) { return false; }
            let mut px: I32 = x-vp.x;
            if debug { px = -1; }
            if ak_ui_pointer(&mut app.ui.hud,&mut app.play.game.host,&mut app.doc.live.scene.world,event[0],px,y-vp.y,event[3]) { return true; }
            if event[0] == 4 && app.ui.hud.dirty { return true; }
        }
        if app.play.active && app.desk.game && !app.play.paused && app.drag.button == 0 && app.media.panel == 0 && ak_rect_hit(vp,x,y) &&
            !(vp.w >= 388 && vp.h >= 490 && (ak_rect_hit(ak_component_button(vp),x,y) || (app.play.panel && (ak_rect_hit(ak_query_button(vp),x,y) || ak_rect_hit(ak_pool_button(vp),x,y) || ak_rect_hit(ak_module_button(vp),x,y) || ak_rect_hit(ak_physics_button(vp),x,y) ||
            ak_rect_hit(ak_component_box(vp),x,y))))) {
            if event[0] != 3 { ak_control_pointer(&mut app.play.controls,&mut app.input,event); }
            return true;
        }
        let dx: F32 = cast<F32>(x-vp.x);
        let dy: F32 = cast<F32>(y-vp.y);
        if event[0] == 2 {
            ak_editor_press(app,layout,target,x,y,cast<U32>(event[3]));
            if event[3] == 1 { ak_number_begin(app,x); }
            return true;
        }
        if app.drop.kind != 0 && (event[0] == 4 || (event[0] == 3 && event[3] == 1)) {
            ak_studio_drop(app,layout,target,x,y,event[0] == 3);
            return true;
        }
        if app.drag.button != 0 && (event[0] == 4 || (event[0] == 3 && event[3] == cast<U64>(app.drag.button))) {
            if app.drag.axis >= 6 && app.drag.axis <= 8 { ak_graph_drag(app,vp,x,y,event[0] == 3); return true; }
            if app.drag.axis == 5 { ak_mat_drag(app,vp,x,event[0] == 3); return true; }
            ak_drag_move(&mut app.drag,&mut app.view,&mut app.doc,dx,dy,cast<F32>(vp.h));
            if event[0] == 3 { ak_editor_finish_drag(app); }
            return true;
        }
        if app.land.open && !app.play.active && !app.project_panel && !app.desk.game && !app.ui.open && app.media.panel == 0 &&
            app.field_ == 0 && app.drag.button == 0 && vp.w >= 360 && vp.h >= 365 && ak_land_selected(&app.doc) {
            if app.terrain.page == 1 && event[0] == 8 && ak_rect_hit(ak_paint_panel(&app.terrain,vp),x,y) {
                ak_paint_scroll(app,vp,event[3] == 1); return true;
            }
            if app.terrain.page == 5 && event[0] == 8 && ak_rect_hit(vp,x,y) {
                let mut direction: I32 = -1; if event[3] == 1 { direction = 1; }
                if ak_forest_press(app,vp,x,y,direction) { return true; }
            }
            if app.terrain.page == 4 && event[0] == 8 && ak_rect_hit(vp,x,y) {
                ak_land_zoom(&mut app.terrain,ak_land_board(vp),x,y,event[3] == 1); return true;
            }
            if event[0] == 4 && app.terrain.page == 4 && app.terrain.wire != 0 {
                app.terrain.x = x; app.terrain.y = y; return true;
            }
            if event[0] == 4 && app.land.brush != 0 && app.terrain.page < 3 {
                let hit: AkTerrainPoint = ak_land_hit(&*app,vp,x,y);
                let redraw: Bool = hit.hit || app.terrain.hover.hit;
                app.terrain.hover = hit;
                if redraw { return true; }
            }
        }
        if event[0] == 4 && !app.project_panel && app.field_ == 0 {
            let hit: U32 = ak_shell_hit(layout,x,y);
            if hit == app.desk.hover { return false; }
            app.desk.hover = hit; return true;
        }
        if event[0] == 8 && app.field_ == 36 { ak_palette_step(&mut app.palette,event[3] != 1); return true; }
        if event[0] == 8 && app.drag.button == 3 && (event[3] == 1 || event[3] == 2) &&
            ak_scene_motion_allowed(&*app,vp,AkSceneMotion(x,y,0,0)) {
            if event[3] == 1 && app.flight_step < 12 { app.flight_step = app.flight_step+1; }
            if event[3] == 2 && app.flight_step > -12 { app.flight_step = app.flight_step-1; }
            return true;
        }
        if event[0] != 8 || app.drag.button != 0 || (app.field_ != 0 && app.field_ != 34 && app.field_ != 701 && app.field_ != 700) { return false; }
        let up: Bool = event[3] == 1;
        if app.project_panel {
            ak_studio_page(app,!up,1);
        } else if ak_rect_hit(layout.shelf,x,y) { ak_shelf_scroll(app,layout,x,y,up); }
        else if ak_rect_hit(layout.list,x,y) {
            if up { app.hierarchy = saturating_sub(app.hierarchy,USize(3)); }
            else { app.hierarchy = app.hierarchy+3; }
        } else if ak_rect_hit(layout.properties,x,y) {
            if up { app.inspector = saturating_sub(app.inspector,USize(3)); }
            else { app.inspector = app.inspector+3; }
        } else if app.media.panel == 4 && ak_rect_hit(ak_ai_zone(vp),x,y) {
            ak_ai_zoom(&mut app.ai,ak_ai_zone(vp),x,y,up);
        } else if app.media.panel == 5 && ak_rect_hit(vp,x,y) && !app.play.active {
            ak_view_zoom(&mut app.view,0.0,0.0,cast<F32>(vp.h),up);
        } else if ak_rect_hit(vp,x,y) && app.media.panel == 0 && !app.ui.open && !app.desk.game {
            ak_view_scroll(&mut app.view,dx-cast<F32>(vp.w)*0.5,dy-cast<F32>(vp.h)*0.5,cast<F32>(vp.h),up,ak_input_modifiers(&app.input));
        }
        return true;
    }
}
