module ak.editor
import ak.editor.interaction
import ak.frame_wait
import std.native_os

native {
    record AkEditorArgs repr(C) {
        trace: Buffer<U8>; profiler: Bool; viewport: U32; workers: USize; gpu: AkGpuPolicy;
        project: Buffer<U8>; new_project: Bool; safe: Bool;
        publish: Buffer<U8>; options: AkPublishOptions;
        scene: Buffer<U8>; assets: Buffer<U8>; scripts: Buffer<U8>; save: Buffer<U8>; image: Buffer<U8>;
        package_: Buffer<U8>; edits: Buffer<USize>; interval: U64; create: U32; headless: Bool; help: Bool; valid: Bool;
    }

    fn ak_editor_args() -> AkEditorArgs {
        let mut args: AkEditorArgs = zero<AkEditorArgs>();
        args.interval = 120000000000;
        let mut i: USize = 0;
        while i < os_arg_count() {
            let item: Buffer<U8> = os_arg(i);
            i = i+1;
            let shadow_option: U32 = ak_shadow_option(slice(&item,0,len(&item)));
            if shadow_option != 0 {
                if !ak_shadow_parse(&mut args.gpu,shadow_option,&mut i) { return move args; }
                continue;
            }
            let vt_option: U32 = ak_vt_option(slice(&item,0,len(&item)));
            if vt_option != 0 {
                if !ak_vt_parse(&mut args.gpu,vt_option,&mut i) { return move args; }
                continue;
            }
            if ak_edit_equal(&item,utf8_bytes("--help")) { args.help = true; break; }
            if ak_edit_equal(&item,utf8_bytes("--safe")) && !args.safe { args.safe = true; continue; }
            if ak_edit_equal(&item,utf8_bytes("--new-2d")) || ak_edit_equal(&item,utf8_bytes("--new-3d")) {
                if args.create != 0 { return move args; }
                args.create = 3;
                if ak_edit_equal(&item,utf8_bytes("--new-2d")) { args.create = 2; }
                continue;
            }
            if ak_edit_equal(&item,utf8_bytes("--no-hiz")) { args.gpu.no_hiz = true; continue; }
            if ak_edit_equal(&item,utf8_bytes("--no-meshlets")) { args.gpu.no_clusters = true; continue; }
            if ak_edit_equal(&item,utf8_bytes("--no-mdi")) { args.gpu.single_draw = true; continue; }
            if ak_edit_equal(&item,utf8_bytes("--profiler")) { args.profiler = true; continue; }
            if ak_edit_equal(&item,utf8_bytes("--headless")) { args.headless = true; continue; }
            if len(&item) != 0 && item[0] != 45 && len(&args.scene) == 0 { args.scene = move item; continue; }
            if i == os_arg_count() { return move args; }
            let value: Buffer<U8> = os_arg(i);
            if len(&value) == 0 { return move args; }
            if ak_edit_equal(&item,utf8_bytes("--edit")) { push(&mut args.edits,i); }
            else if ak_edit_equal(&item,utf8_bytes("--profile")) && len(&args.trace) == 0 {
                if !ak_asset_has_extension(slice(&value,0,len(&value)),utf8_bytes(".json")) { return move args; }
                args.trace = move value;
            }
            else if ak_edit_equal(&item,utf8_bytes("--lod-error-px")) && !args.gpu.lod_override {
                let px: F32 = parse_decimal_f32(slice(&value,0,len(&value)));
                if !is_finite(px) || px < 0.0 || px > 8.0 { return move args; }
                args.gpu.lod_override = true; args.gpu.error_px = px;
            }
            else if ak_edit_equal(&item,utf8_bytes("--workers")) && args.workers == 0 {
                let n: AkTextNumber = ak_text_number(slice(&value,0,len(&value)),10);
                if !n.valid || n.value > 16 { return move args; }
                args.workers = cast<USize>(n.value)+1;
            }
            else if ak_edit_equal(&item,utf8_bytes("--autosave")) {
                let seconds: AkTextNumber = ak_text_number(slice(&value,0,len(&value)),10);
                if !seconds.valid || seconds.value > 86400 { return move args; }
                args.interval = seconds.value*1000000000;
            }
            else if (ak_edit_equal(&item,utf8_bytes("--project")) || ak_edit_equal(&item,utf8_bytes("--new-project"))) && len(&args.project) == 0 {
                args.new_project = ak_edit_equal(&item,utf8_bytes("--new-project"));
                args.project = move value;
            }
            else if ak_edit_equal(&item,utf8_bytes("--scripts")) && len(&args.scripts) == 0 { args.scripts = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--assets")) && len(&args.assets) == 0 { args.assets = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--export")) && len(&args.package_) == 0 { args.package_ = move value; }
            else if (ak_edit_equal(&item,utf8_bytes("--publish")) || ak_edit_equal(&item,utf8_bytes("--windows"))) && len(&args.publish) == 0 {
                args.publish = move value;
                args.options.windows = os_path_separator(U8(92)) || ak_edit_equal(&item,utf8_bytes("--windows"));
                args.headless = true;
            }
            else if ak_edit_equal(&item,utf8_bytes("--runtime")) && len(&args.options.runtime) == 0 { args.options.runtime = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--dll-dir")) && len(&args.options.dll_dir) == 0 { args.options.dll_dir = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--include-dll")) && len(&args.options.libraries) < 256 {
                push(&mut args.options.libraries,AkLevel(move value));
            }
            else if ak_edit_equal(&item,utf8_bytes("--windows-scripts")) && len(&args.options.windows_scripts) == 0 { args.options.windows_scripts = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--save")) && len(&args.save) == 0 { args.save = move value; }
            else if ak_edit_equal(&item,utf8_bytes("--viewport")) && args.viewport == 0 {
                if ak_edit_equal(&value,utf8_bytes("auto")) { args.viewport = 1; }
                else if ak_edit_equal(&value,utf8_bytes("vulkan")) { args.viewport = 2; }
                else if ak_edit_equal(&value,utf8_bytes("cpu")) { args.viewport = 3; }
                else { return move args; }
            }
            else if ak_edit_equal(&item,utf8_bytes("--render")) && len(&args.image) == 0 { args.image = move value; }
            else { return move args; }
            i = i+1;
        }
        if args.safe {
            if len(&args.scene) != 0 || len(&args.project) != 0 || len(&args.scripts) != 0 || args.create != 0 ||
                args.viewport != 0 || args.workers != 0 || len(&args.edits) != 0 { return move args; }
            args.create = 3; args.viewport = 3; args.workers = 1;
        }
        if args.create == 0 && len(&args.scene) != 0 && len(&args.project) == 0 && len(&args.assets) == 0 {
            let file: Buffer<U8> = ak_edit_copy(&args.scene);
            let path: Slice<U8> = slice(&file,0,len(&file));
            if ak_asset_has_extension(path,utf8_bytes(".akproject")) {
                args.project = move args.scene;
                args.scene = buffer<U8>(0);
            } else {
                let mut at: USize = 0;
                let found: AkProject = ak_project_for_scene(path,&mut at);
                if found.valid {
                    args.project = ak_edit_copy(&found.root);
                    args.scene = ak_edit_copy(&found.levels[at].path);
                }
            }
        }
        if len(&args.publish) != 0 && len(&args.project) == 0 { return move args; }
        if len(&args.options.runtime) != 0 && len(&args.publish) == 0 { return move args; }
        if (len(&args.options.dll_dir) != 0 || len(&args.options.libraries) != 0) && !args.options.windows { return move args; }
        if len(&args.options.windows_scripts) != 0 && (!args.options.windows || os_path_separator(U8(92))) { return move args; }
        if len(&args.project) != 0 {
            if len(&args.assets) != 0 || (!args.new_project && args.create != 0) || (args.new_project && len(&args.scene) != 0) { return move args; }
            if args.new_project && args.create == 0 { args.create = 3; }
            args.valid = true;
            return move args;
        }
        if args.create != 0 && len(&args.scene) == 0 { args.scene = ak_text_copy(utf8_bytes("Untitled.akscene")); }
        if len(&args.scene) == 0 {
            let sandbox: Slice<U8> = utf8_bytes("projects/Sandbox/scene.akscene");
            let info: OsFileSize = os_file_size(sandbox);
            if (info.status == 2 || info.status == 3) && !args.headless && len(&args.edits) == 0 &&
                len(&args.save) == 0 && len(&args.image) == 0 && len(&args.package_) == 0 {
                args.create = 3;
                args.scene = ak_text_copy(utf8_bytes("Untitled.akscene"));
            } else { args.scene = ak_text_copy(sandbox); }
        }
        if len(&args.assets) == 0 { args.assets = ak_text_copy(utf8_bytes("assets")); }
        args.valid = true;
        return move args;
    }

    fn ak_editor_window(app: &mut AkEditor, canvas: &mut AkCanvas, target: &mut AkViewport) -> I32 {
        let window: Window = window_open("AK Engine   /   Scene Editor",canvas.frame.width,canvas.frame.height);
        window_key_events(&window);
        // Paint before filesystem enumeration, thread pool creation or driver work.
        let bounds: AkRect = AkRect(0,0,cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height));
        ak_rect(&mut canvas.frame,bounds,0xff181c23);
        let caption: AkRect = AkRect(0,cast<I32>(canvas.frame.height)/2-18,cast<I32>(canvas.frame.width),36);
        ak_ink_center(canvas,caption,utf8_bytes("AK Engine    /    Opening workspace"),15,0xffb5c3d6);
        window_pixels(&window,&canvas.frame.pixels,canvas.frame.width,canvas.frame.height);
        os_console(utf8_bytes("AK startup: opening workspace\n"),false);
        if os_path_separator(U8(92)) {
            unsafe {
                let surface: Array<USize,5> = window_surface(&window);
                app.native_window = surface[2];
            }
        }
        if target.mode == 1 || target.mode == 2 {
            unsafe { ak_view_attach(target,window_surface(&window)); }
        }
        target.background = true;
        let status: I32 = ak_editor_loop(app,canvas,target,&window);
        while len(&target.tex_assets) != 0 || (app.tex.browser.save && app.tex.browser.state == 2) {
            if len(&target.tex_assets) != 0 { ak_tex_bank_poll(&mut target.tex_assets,&mut app.tex); }
            if app.tex.browser.save && app.tex.browser.state == 2 { ak_tex_bank_start(&mut target.tex_assets,&mut app.tex); }
            if len(&target.tex_assets) != 0 { window_poll(&window,10); }
        }
        // WSI calls may send synchronous messages to the window owner.
        while len(&target.startup) != 0 {
            ak_view_boot_poll(target);
            if resource_get(&target.startup[0]).token == 0 { break; }
            window_poll(&window,10);
        }
        while target.first_submit {
            ak_view_ready(target,&mut app.perf);
            if target.first_submit { window_poll(&window,10); }
        }
        ak_view_attach(target,zero<Array<USize,5>>());
        return status;
    }

    fn ak_editor_loop(app: &mut AkEditor, canvas: &mut AkCanvas, target: &mut AkViewport, window: &Window) -> I32 {
        let mut layout: AkWorkspace = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
        let windows: Bool = os_path_separator(U8(92));
        let mut cards: Buffer<Resource<AkBootThread,ak_boot_drop>> = buffer<Resource<AkBootThread,ak_boot_drop>>(0);
        let frame_wait: AkFrameWait = ak_frame_wait_open();
        ak_editor_event("Editor window ready",cast<I32>(target.mode));
        let mut first_canvas: Bool = true;
        let mut visible: Bool = true;
        let mut redraw: Bool = true;
        let mut retry: Bool = false;
        let mut tex_canvas: Bool = false;
        let mut waiting: Bool = false;
        let mut refresh: Bool = false;
        let mut reading: Bool = false;
        let mut click: Array<U64,4> = zero<Array<U64,4>>();
        let mut queue: Buffer<Array<U64,4>> = buffer<Array<U64,4>>(0);
        let mut cursor: USize = 0;
        let mut flight: AkSceneMotion = zero<AkSceneMotion>();
        let mut deadline: U64 = 0;
        let mut period: U64 = 0;
        let mut report_at: U64 = 0;
        let mut mode: U32 = 0xffffffff;
        let mut detail: USize = 0;
        while !app.quit {
            let now: U64 = os_monotonic_ns();
            if ak_view_boot_poll(target) { redraw = true; }
            let design: Bool = app.ui.open && !app.play.active;
            let tex: Bool = (app.tex.open && !app.play.active) || design;
            let mut path: U32 = 0;
            if design { path = 1; }
            else if tex { path = 10+cast<U32>(app.tex.tab); }
            if app.play.active { path = 20+app.play.flow.mode; }
            if mode != path {
                mode = path; detail = 4; report_at = 0;
                ak_editor_event("View 0=edit 1=UI 10+=tex 20+=play",cast<I32>(path));
                ak_editor_event("Frame slots",cast<I32>(len(&target.gpu.live)));
                ak_editor_event("RT flags",cast<I32>(target.policy.rays));
            }
            if now >= report_at {
                report_at = now+2000000000;
                ak_editor_event("Present count",cast<I32>(target.gpu.presents%2147483647));
                ak_editor_event("Active entities",cast<I32>(len(&app.doc.live.scene.world.order)));
                ak_editor_event("Play ticks",cast<I32>(app.play.ticks%2147483647));
                ak_editor_event("TEXGEN queued",cast<I32>(len(&target.tex_jobs)+len(&target.tex_assets)));
            }
            if ak_cards_tick(app,&mut cards) { redraw = true; }
            if ak_tex_poll(&mut target.tex_jobs,&mut app.tex) && tex { redraw = true; }
            if ak_tex_bank_poll(&mut target.tex_assets,&mut app.tex) && tex { redraw = true; }
            if app.tex.browser.save && app.tex.browser.state == 2 { ak_tex_bank_start(&mut target.tex_assets,&mut app.tex); }
            let switching: Bool = tex || tex_canvas || app.play.active || detail != 0;
            let priming: Bool = target.first_submit;
            // Keep the CPU canvas while the scene starts. Once a swapchain
            // owns the window, present the same pixels through that surface.
            let surface: Bool = !tex || (target.gpu.chains != 0 && len(&target.gpu.live) != 0 && !priming);
            let mut ready: AkVkStatus = ak_vk_ok();
            if surface || reading { ready = ak_view_ready(target,&mut app.perf); }
            else { retry = false; }
            if tex { deadline = 0; }
            if priming && !target.first_submit { redraw = true; }
            let mut busy: Bool = ready.result == 1 || ready.result == 2;
            if ready.result == -1000001004 { retry = true; busy = true; }
            else if !busy && ready.result != 0 {
                if !ak_editor_present_failed(target,app,ready,switching) { return 1; }
                reading = false; refresh = waiting; redraw = true;
            }
            if !busy && !waiting && app.studio != zero<RawFnPtr>() && ak_studio_poll(app) { redraw = true; }
            // Esc must be able to restore the scene while an older submission
            // is still in flight. Use the same CPU preview as at startup.
            if busy && target.gpu.chains == 0 && tex_canvas && !tex && !reading && !waiting && redraw {
                target.first_submit = true; target.stamp.valid = false; target.active = false;
                busy = false; retry = false; deadline = 0;
            }
            if reading && !busy {
                if !ak_view_resolve_id(target) { return 1; }
                ak_editor_pointer(app,layout,&*target,&click);
                waiting = false; reading = false; redraw = true;
            }
            if ak_editor_autosave(app,now) { redraw = true; }
            if !tex && visible && !busy && !waiting && !retry && ak_view_light_ready(target) { redraw = true; }
            let terrain_pending: Bool = !tex && visible && app.media.panel == 0 && app.desk.split == 0 &&
                target.resize_at == 0 && layout.viewport.w >= 150 && layout.viewport.h >= 125 && app.doc.library.terrain_waiting;
            if terrain_pending && !redraw && !busy && !waiting && !retry && ak_ground_tiles_ready(&app.doc.library) { redraw = true; }
            if target.resize_at != 0 && now >= target.resize_at { target.resize_at = 0; redraw = true; }
            if !tex && target.detail_at != 0 && now >= target.detail_at && app.media.panel == 0 && !app.ui.open && app.desk.split == 0 { redraw = true; }
            let moving: Bool = visible && !waiting && ak_scene_motion_tick(app,layout.viewport,&mut flight,now);
            if moving { redraw = true; }
            if visible && ak_fx_tick(app,now) { redraw = true; }
            if app.play.active { app.doc.live.scene.world.grains.gpu = ak_view_direct(&*target) && app.play.game.arsenal.cutting; }
            if visible && app.play.active && ak_view_direct(&*target) && len(&target.gpu.live) != 0 {
                unsafe {
                    let session: &mut AkViewSession = resource_get_mut(&mut target.gpu.live[0]);
                    let live: &AkVkWindow = resource_get(&session.host[0]);
                    ak_vk_physics_open(&mut session.physics_,&live.loader.api,resource_get(&live.device),&app.play.game);
                    session.physics_.solver.feedback = ak_vk_null();
                    if len(&session.frames) != 0 {
                        let frame_: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                        if frame_.rubble_cache.piles && frame_.rubble_cache.session == app.doc.live.scene.world.grains.rubble.session {
                            session.physics_.solver.feedback = frame_.rubble_cache.handle_;
                        }
                    }
                    if ak_editor_play_frame_device(app,now,&mut session.physics_) { redraw = true; }
                }
            } else if visible && ak_editor_play_frame(app,now) { redraw = true; }
            if !tex && !busy && !waiting && !retry && target.gpu.refine && target.passes < 4 && app.media.panel == 0 &&
                !app.ui.open && app.desk.split == 0 && target.resize_at == 0 { redraw = true; }
            let running: Bool = visible && ((app.play.active && !app.play.paused && !app.input.unfocused) ||
                app.fx.last != 0 || moving || ak_view_navigating(&*app));
            if !running || waiting || retry || target.resize_at != 0 || period != target.policy.target_ns ||
                !ak_view_direct(&*target) { deadline = 0; }
            let available: Bool = !busy || (detail == 0 && target.gpu.ahead && !waiting && !retry && !reading);
            // Never write GDI pixels into the HWND while WSI owns that window.
            // Keep pumping input and retire old composites before switching views.
            let immediate: Bool = tex && !surface && redraw && !available && !reading && !waiting;
            if (available || immediate) && visible && now >= deadline && ((redraw && (!waiting || refresh)) || retry) {
                // Retry a busy swapchain with the same canvas unless input superseded it.
                if redraw && (!waiting || refresh) {
                    layout = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
                    if detail != 0 { ak_editor_event("Draw begin",cast<I32>(detail)); }
                    if !ak_studio_draw(canvas,target,app,layout) {
                        ak_editor_event("Editor draw failed",target.gpu.failure.result);
                        if target.gpu.failure.result == 0 || !target.gpu.disabled || target.mode != 2 { return 1; }
                        ak_editor_event(target.gpu.failure.operation,target.gpu.failure.result);
                        target.mode = 1; target.stamp.valid = false; target.active = false;
                        app.doc.error = ak_text_copy(utf8_bytes("Vulkan draw failed. CPU view active. See AKEditor logs in Temp."));
                        redraw = true; retry = false; reading = false; waiting = false;
                        continue;
                    }
                    if tex != tex_canvas {
                        if design { ak_editor_event("UI Designer canvas",cast<I32>(len(&app.doc.live.scene.world.widgets))); }
                        else if tex { ak_editor_event("TEXGEN first canvas",cast<I32>(app.tex.width)); }
                        else { ak_editor_event("TEXGEN returned to scene",0); }
                    }
                    tex_canvas = tex;
                    if first_canvas { os_console(utf8_bytes("AK startup: presenting workspace\n"),false); }
                }
                let mut shown: AkVkStatus = AkVkStatus(3,"TEXGEN canvas");
                if surface && !immediate {
                    let deferred: Bool = target.gpu.defer_present;
                    if tex { target.gpu.defer_present = true; }
                    shown = ak_view_present(target,app,&canvas.frame);
                    if detail != 0 { ak_editor_event("Present result",shown.result); }
                    if tex { target.gpu.defer_present = deferred; }
                }
                if detail != 0 { detail = detail-1; }
                retry = false; refresh = false; redraw = !waiting && app.desk.pending_thumb;
                if shown.result == 3 {
                    window_pixels(window,&canvas.frame.pixels,canvas.frame.width,canvas.frame.height);
                    if app.perf.active { ak_prof_present(&mut app.perf,os_monotonic_ns()); }
                    retry = immediate;
                    if first_canvas {
                        first_canvas = false;
                        os_console(utf8_bytes("AK startup: workspace visible\n"),false);
                    }
                } else if shown.result == 1 || shown.result == 2 || shown.result == -1000001004 {
                    retry = true; busy = true;
                } else if shown.result != 0 && shown.result != 1000001003 {
                    if !ak_editor_present_failed(target,app,shown,switching) { return 1; }
                    refresh = waiting; redraw = true; busy = true;
                } else {
                    busy = true;
                    period = target.policy.target_ns;
                    if running && !waiting && ak_view_direct(&*target) { deadline = ak_view_deadline(deadline,now,period); }
                }
            }
            if waiting && !busy && !reading {
                if ak_view_needs_id(&*target,&*app,layout,&click) {
                    let pick: AkVkStatus = ak_view_request_id(target,cast<I32>(click[1])-layout.viewport.x,cast<I32>(click[2])-layout.viewport.y);
                    if pick.result != 0 {
                        if !ak_editor_present_failed(target,app,pick,switching) { return 1; }
                        refresh = true; redraw = true;
                    } else { reading = true; busy = true; }
                } else {
                    if ak_editor_pointer(app,layout,&*target,&click) { redraw = true; }
                    waiting = false;
                }
            }
            let mut timeout: USize = 100;
            if visible && (redraw || moving || (app.play.active && !app.play.paused && !app.input.unfocused) || app.fx.last != 0) { timeout = 8; }
            if design && busy && timeout > 8 { timeout = 8; }
            if terrain_pending && timeout > 16 { timeout = 16; }
            if deadline > now && (redraw || running) { timeout = ak_view_delay(deadline,os_monotonic_ns()); }
            if ((!tex && (ak_view_starting(&*target) || len(&target.lighting) != 0)) || (tex && (len(&target.tex_jobs) != 0 ||
                len(&target.tex_assets) != 0 || (app.tex.tab == 2 && app.tex.browser.state == 0)))) && timeout > 16 { timeout = 16; }
            if (len(&cards) != 0 || app.desk.card_request != 0 || app.browser.check != 0) && !app.play.active && timeout > 16 { timeout = 16; }
            if busy || waiting { timeout = 1; }
            if !waiting && cursor < len(&queue) { timeout = 0; }
            let mut wake: U64 = 0;
            if !busy && !waiting && running {
                if (redraw || moving) && deadline > now { wake = deadline; }
                if app.play.active && !app.play.paused && !app.input.unfocused && app.play.flow.mode == 0 {
                    let tick: U64 = ak_frame_tick_deadline(app.play.previous,app.play.timing,app.play.flow.rate);
                    if wake == 0 || (tick != 0 && tick < wake) { wake = tick; }
                }
            }
            let mut motion: Array<U64,4> = zero<Array<U64,4>>();
            for batch in 0..64 {
                let mut event: Array<U64,4> = zero<Array<U64,4>>();
                if !waiting && cursor < len(&queue) {
                    event = queue[cursor]; cursor = cursor+1;
                    if cursor == len(&queue) { resize(&mut queue,0); cursor = 0; }
                } else if busy && timeout != 0 && !retry {
                    event = window_poll(window,0);
                    if event[0] == 0 {
                        if !design && ak_view_wait(&*target,&mut app.perf) { event = window_poll(window,0); }
                        else { event = ak_frame_poll(window,&frame_wait,timeout,wake); }
                    }
                } else {
                    let start: U64 = ak_prof_start(&app.perf);
                    event = ak_frame_poll(window,&frame_wait,timeout,wake);
                    if timeout != 0 {
                        let mut kind: USize = 2;
                        if (redraw || moving) && deadline > now && wake == deadline { kind = 1; }
                        let serial: U64 = ak_prof_serial(&app.perf);
                        ak_prof_pacing(&mut app.perf,serial,kind,start);
                    }
                }
                timeout = 0;
                let kind: U64 = event[0];
                if kind == 0 { break; }
                if kind == 2 || kind == 6 || kind == 8 {
                    ak_editor_event("Input 2=down 6=resize 8=wheel",cast<I32>(kind));
                    ak_editor_event("x",cast<I32>(event[1]));
                    ak_editor_event("y",cast<I32>(event[2]));
                    ak_editor_event("selection",cast<I32>(app.doc.live.selected.index));
                }
                if waiting && kind == 1 {
                    // Closing a minimized or out-of-date surface cannot depend on a future acquire.
                    waiting = false; reading = false; retry = false;
                    resize(&mut queue,0); cursor = 0;
                }
                if waiting {
                    let n: USize = len(&queue);
                    if kind == 4 && n > cursor && queue[n-1][0] == 4 { queue[n-1] = event; }
                    else { push(&mut queue,event); }
                    continue;
                }
                if kind == 2 || kind == 3 || kind == 4 || kind == 8 {
                    flight.x = -1; flight.y = -1;
                    if event[1] <= 2147483647 && event[2] <= 2147483647 {
                        flight.x = cast<I32>(event[1]); flight.y = cast<I32>(event[2]);
                    }
                    if (kind == 2 && event[3] != 3) || (flight.held != 0 && !ak_scene_motion_allowed(&*app,layout.viewport,flight)) {
                        flight.held = 0;
                    }
                }
                // Orbit and pan use absolute positions relative to the initial press.
                // Keep button, wheel and key boundaries in the original event order.
                if kind == 4 && visible && (app.scroll.target != 0 || app.grade.drag != 0 ||
                    (!app.desk.game && app.media.panel == 0 && ak_view_navigating(&*app))) {
                    motion = event; continue;
                }
                if motion[0] != 0 {
                    if ak_editor_pointer(app,layout,&*target,&motion) { redraw = true; }
                    motion[0] = 0;
                }
                if kind == 1 {
                    ak_editor_cancel_drag(app);
                    ak_editor_command(app,0,utf8_bytes(""),true);
                    redraw = true;
                } else if kind == 6 {
                    flight = zero<AkSceneMotion>();
                    app.desk.split = 0; app.desk.menu = 0;
                    app.tex.browser.capture = 0;
                    app.ui.hud.capture = 0; app.ui.hud.held = 0; app.ui.hud.dirty = true;
                    ak_editor_cancel_drag(app);
                    visible = event[1] > 0 && event[2] > 0;
                    deadline = 0;
                    app.play.previous = os_monotonic_ns();
                    if visible {
                        if target.active { target.resize_at = saturating_add(os_monotonic_ns(),U64(120000000)); }
                        if !ak_frame_resize(&mut canvas.frame,cast<USize>(event[1]),cast<USize>(event[2])) { return 1; }
                        layout = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
                    }
                    redraw = true;
                } else if kind == 7 {
                    // Win32 already repaints its retained CPU bitmap in WM_PAINT.
                    // Another window_pixels here would invalidate it again.
                    if !windows || (!tex && target.gpu.presents != 0) { redraw = true; }
                } else if kind == 2 || kind == 3 || kind == 4 || kind == 8 {
                    if (kind == 2 || (kind == 3 && app.drop.active)) && target.resize_at != 0 {
                        target.resize_at = 0; redraw = true;
                    }
                    if visible && ((!app.tex.open && !app.ui.open) || app.play.active) && (ak_view_needs_id(&*target,&*app,layout,&event) ||
                        (kind == 2 && event[3] == 1 && redraw && app.desk.menu == 0 && !app.grade.open && !app.importer.open && !app.graphics.open && !app.project_panel &&
                         !app.desk.game && app.media.panel == 0 && app.scroll.target == 0 &&
                         event[1] <= 2147483647 && event[2] <= 2147483647 && ak_rect_hit(layout.viewport,cast<I32>(event[1]),cast<I32>(event[2])))) {
                        click = event; waiting = true; refresh = redraw;
                    } else {
                        if visible && ak_editor_pointer(app,layout,&*target,&event) { redraw = true; }
                    }
                } else if (visible && ak_scene_motion_key(app,layout.viewport,&mut flight,&event,os_monotonic_ns())) ||
                    ak_shell_key(app,layout,&event) { redraw = true; }
                if app.quit { break; }
            }
            if motion[0] != 0 && ak_editor_pointer(app,layout,&*target,&motion) { redraw = true; }
        }
        return 0;
    }

    fn ak_editor_error(doc: &AkDocument, context: Slice<U8>) -> I32 {
        os_console(context,true);
        if len(&doc.error) != 0 {
            os_console(utf8_bytes("  "),true);
            os_console(slice(&doc.error,0,len(&doc.error)),true);
        }
        os_console(utf8_bytes("\n"),true);
        return 1;
    }

    fn main() -> I32 {
        if ak_tex_preview_host() { return ak_tex_preview_slave(); }
        if os_arg_count() == 2 {
            let command: Buffer<U8> = os_arg(0);
            if ak_edit_equal(&command,utf8_bytes("--verify-build")) {
                let folder: Buffer<U8> = os_arg(1);
                if len(&folder) != 0 && ak_publish_verify(slice(&folder,0,len(&folder))) { return 0; }
                return 1;
            }
        }
        let args: AkEditorArgs = ak_editor_args();
        if args.help || !args.valid {
            os_console(utf8_bytes("Usage: ak_editor [--safe | scene.akscene] [--project directory|--new-project directory] [--new-2d|--new-3d] [--assets directory] [--scripts module.akdlm] [--autosave seconds] [--profile trace.json] [--workers 0..16] [--shadow-pages 64..256] [--no-shadows] [--no-shadow-cache] [--no-pcss] [--no-contact-shadows] [--local-shadow-faces 6..64] [--forward-plus] [--rt|--rt-shadows|--rt-reflections] [--rt-distance 1..8192] [--rtgi] [--rtgi-rays 1..8] [--rtgi-history 1..64] [--no-restir] [--no-svgf] [--ddgi|--irradiance-probes|--reflection-probes] [--probe-spacing 1|2|4|8] [--probe-budget 1..256] [--no-probe-denoise] [--no-local-shadows] [--no-clustered] [--volume-slices 16..64] [--no-volumetrics] [--vt|--no-vt] [--vram-mb 1..8192] [--texture-upload-kb 67..65536] [--auto-quality|--target-fps 15..360] [--lod-error-px 0..8] [--no-hiz] [--no-meshlets] [--no-mdi] [--profiler] [--edit command]... [--save path.akscene] [--export game.akpak] [--publish directory | --windows directory] [--runtime ak_player] [--dll-dir directory] [--include-dll name.dll]... [--windows-scripts module.akdlm] [--viewport auto|vulkan|cpu] [--render path.bmp] [--headless]\n       ak_editor --verify-build directory\n"),!args.valid);
            if args.help { return 0; }
            return 2;
        }
        let mut app: AkEditor = zero<AkEditor>();
        if len(&args.trace) != 0 || args.profiler {
            if ak_text_equal(slice(&args.trace,0,len(&args.trace)),slice(&args.image,0,len(&args.image))) && len(&args.trace) != 0 { return 2; }
            ak_prof_open(&mut app.perf,0); app.perf.visible = args.profiler; app.capture = len(&args.trace) != 0;
        }
        if !args.headless { ak_editor_event("Editor document load begin",cast<I32>(args.viewport)); }
        let init: U64 = ak_prof_start(&app.perf);
        app.workers = args.workers; app.gpu = args.gpu;
        app.play.scripts = move args.scripts;
        if len(&args.project) == 0 { app.doc.path = ak_edit_copy(&args.scene); }
        app.doc.root = ak_asset_root(slice(&args.assets,0,len(&args.assets)));
        app.bindings = ak_input_defaults();
        app.view = ak_view_default();
        let layout: AkWorkspace = ak_workspace(1280,800);
        app.view.aspect = cast<F32>(layout.viewport.w)/cast<F32>(layout.viewport.h);
        if len(&args.project) != 0 {
            app.recovery.interval = args.interval;
            if !ak_editor_load_project(&mut app,slice(&args.project,0,len(&args.project)),slice(&args.scene,0,len(&args.scene)),args.create) {
                return ak_editor_error(&app.doc,utf8_bytes("Project"));
            }
        } else if args.create != 0 {
            if !ak_edit_new(&mut app.doc,args.create == 2) { return ak_editor_error(&app.doc,utf8_bytes("New scene")); }
            if args.create == 2 { ak_editor_frame_scene(&mut app); }
            if os_arg_count() == 0 { app.project_panel = true; }
        } else {
            if !ak_edit_reload(&mut app.doc) { return ak_editor_error(&app.doc,slice(&app.doc.path,0,len(&app.doc.path))); }
            ak_editor_frame_scene(&mut app);
        }
        if args.safe {
            for i in 0..2 { app.graphics.stored[i] = ak_graphics_defaults(); }
            app.graphics.draft = app.graphics.stored;
            app.desk.attempted = true;
            ak_editor_recovery(&mut app,args.interval);
            os_console(utf8_bytes("AK startup: safe mode, default graphics and layout, manual asset scan\n"),false);
        } else if !app.project.valid {
            ak_editor_watch(&mut app,args.interval);
            if !args.headless { ak_editor_layout(&mut app,false); }
        }
        if !args.headless { ak_editor_event("Editor document loaded",cast<I32>(len(&app.doc.live.scene.world.order))); }
        ak_prof_end(&mut app.perf,0,init); ak_prof_commit(&mut app.perf,3);
        for i in 0..len(&args.edits) {
            let line: Buffer<U8> = os_arg(args.edits[i]);
            if app.quit || !ak_editor_line(&mut app,&line) { return ak_editor_error(&app.doc,slice(&line,0,len(&line))); }
        }
        if len(&args.save) != 0 && !ak_editor_save(&mut app,slice(&args.save,0,len(&args.save))) {
            return ak_editor_error(&app.doc,utf8_bytes("Cannot save scene"));
        }
        if len(&args.package_) != 0 && !ak_editor_build_game(&mut app,slice(&args.package_,0,len(&args.package_))) {
            return ak_editor_error(&app.doc,slice(&args.package_,0,len(&args.package_)));
        }
        if len(&args.publish) != 0 && !ak_editor_publish(&mut app,&args.options,slice(&args.publish,0,len(&args.publish))) {
            return ak_editor_error(&app.doc,utf8_bytes("Publish"));
        }
        if len(&args.image) == 0 && (args.headless || app.quit) {
            if app.play.active && !ak_play_stop(&mut app.play,&mut app.doc,false) { return 1; }
            if !ak_prof_save(&app.perf,slice(&args.trace,0,len(&args.trace))) { return 1; }
            return 0;
        }
        let mut canvas: AkCanvas = ak_canvas_new();
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = args.viewport;
        if target.mode == 0 && !args.headless { target.mode = 1; }
        if !ak_frame_resize(&mut canvas.frame,1280,800) { return 1; }
        if app.scanned && (args.headless || len(&args.image) != 0) { ak_cards_capture(&mut app); }
        if len(&args.image) != 0 {
            let preview: AkWorkspace = ak_workspace_for(1280,800,app.desk.dock);
            if !ak_studio_draw(&mut canvas,&mut target,&mut app,preview) { return 1; }
            let image: Slice<U8> = slice(&args.image,0,len(&args.image));
            let result: I32 = ak_raster_save(&canvas.frame,image);
            if result != 0 {
                ak_edit_fail(&mut app.doc,"Cannot write viewport",image,result);
                return ak_editor_error(&app.doc,utf8_bytes("Render failed"));
            }
        }
        let mut status: I32 = 0;
        if !args.headless && !app.quit {
            status = ak_editor_window(&mut app,&mut canvas,&mut target);
            ak_editor_event("Editor window closed",status);
        } else if len(&target.gpu.live) != 0 { ak_view_attach(&mut target,zero<Array<USize,5>>()); }
        if app.play.active && !ak_play_stop(&mut app.play,&mut app.doc,false) { return 1; }
        if status == 0 && !ak_prof_save(&app.perf,slice(&args.trace,0,len(&args.trace))) { return 1; }
        return status;
    }
}
