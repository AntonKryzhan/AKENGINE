module ak.editor
import ak.editor.interaction
import std.native_os

native {
    record AkEditorArgs repr(C) {
        trace: Buffer<U8>; profiler: Bool; viewport: U32; workers: USize; gpu: AkGpuPolicy;
        project: Buffer<U8>; new_project: Bool;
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
        let mut layout: AkWorkspace = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
        let mut visible: Bool = true;
        let mut redraw: Bool = true;
        while !app.quit {
            let now: U64 = os_monotonic_ns();
            if ak_editor_autosave(app,now) { redraw = true; }
            if target.resize_at != 0 && now >= target.resize_at { target.resize_at = 0; redraw = true; }
            if target.detail_at != 0 && now >= target.detail_at && app.media.panel == 0 && !app.ui.open && app.desk.split == 0 { redraw = true; }
            if visible && ak_fx_tick(app,now) { redraw = true; }
            if visible && ak_editor_play_frame(app,now) { redraw = true; }
            if redraw && visible {
                layout = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
                if !ak_studio_draw(canvas,target,app,layout) { return 1; }
                window_pixels(&window,&canvas.frame.pixels,canvas.frame.width,canvas.frame.height);
                redraw = app.desk.pending_thumb || (target.gpu.refine && app.media.panel == 0 && !app.ui.open &&
                    app.desk.split == 0 && target.resize_at == 0);
            }
            let mut timeout: USize = 100;
            if visible && (redraw || (app.play.active && !app.play.paused && !app.input.unfocused) || app.fx.last != 0) { timeout = 8; }
            for batch in 0..64 {
                let event: Array<U64,4> = window_poll(&window,timeout);
                timeout = 0;
                let kind: U64 = event[0];
                if kind == 0 { break; }
                if kind == 1 {
                    ak_editor_cancel_drag(app);
                    ak_editor_command(app,0,utf8_bytes(""),true);
                    redraw = true;
                } else if kind == 6 {
                    app.desk.split = 0; app.desk.menu = 0;
                    app.ui.hud.capture = 0; app.ui.hud.held = 0; app.ui.hud.dirty = true;
                    ak_editor_cancel_drag(app);
                    visible = event[1] > 0 && event[2] > 0;
                    app.play.previous = os_monotonic_ns();
                    if visible {
                        if target.active { target.resize_at = saturating_add(os_monotonic_ns(),U64(120000000)); }
                        if !ak_frame_resize(&mut canvas.frame,cast<USize>(event[1]),cast<USize>(event[2])) { return 1; }
                        layout = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
                    }
                    redraw = true;
                } else if kind == 7 { redraw = true; }
                else if kind == 2 || kind == 3 || kind == 4 || kind == 8 {
                    if kind == 2 && target.resize_at != 0 { target.resize_at = 0; redraw = true; }
                    if visible && kind == 2 && redraw {
                        layout = ak_workspace_for(cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height),app.desk.dock);
                        if !ak_studio_draw(canvas,target,app,layout) { return 1; }
                    }
                    if visible && ak_editor_pointer(app,layout,target,&event) { redraw = true; }
                } else if ak_shell_key(app,layout,&event) { redraw = true; }
                if app.quit { break; }
            }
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
            os_console(utf8_bytes("Usage: ak_editor [scene.akscene] [--project directory|--new-project directory] [--new-2d|--new-3d] [--assets directory] [--scripts module.akdlm] [--autosave seconds] [--profile trace.json] [--workers 0..16] [--shadow-pages 64..256] [--no-shadows] [--no-shadow-cache] [--no-pcss] [--no-contact-shadows] [--local-shadow-faces 6..64] [--forward-plus] [--rt|--rt-shadows|--rt-reflections] [--rt-distance 1..8192] [--rtgi] [--rtgi-rays 1..8] [--rtgi-history 1..64] [--no-restir] [--no-svgf] [--ddgi|--irradiance-probes|--reflection-probes] [--probe-spacing 1|2|4|8] [--probe-budget 1..256] [--no-probe-denoise] [--no-local-shadows] [--no-clustered] [--volume-slices 16..64] [--no-volumetrics] [--vt|--no-vt] [--vram-mb 1..8192] [--texture-upload-kb 67..65536] [--auto-quality|--target-fps 15..360] [--lod-error-px 0..8] [--no-hiz] [--no-meshlets] [--no-mdi] [--profiler] [--edit command]... [--save path.akscene] [--export game.akpak] [--publish directory | --windows directory] [--runtime ak_player] [--dll-dir directory] [--include-dll name.dll]... [--windows-scripts module.akdlm] [--viewport auto|vulkan|cpu] [--render path.bmp] [--headless]\n       ak_editor --verify-build directory\n"),!args.valid);
            if args.help { return 0; }
            return 2;
        }
        let mut app: AkEditor = zero<AkEditor>();
        if len(&args.trace) != 0 || args.profiler {
            if ak_text_equal(slice(&args.trace,0,len(&args.trace)),slice(&args.image,0,len(&args.image))) && len(&args.trace) != 0 { return 2; }
            ak_prof_open(&mut app.perf,0); app.perf.visible = args.profiler; app.capture = len(&args.trace) != 0;
        }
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
        if !app.project.valid {
            ak_editor_watch(&mut app,args.interval);
            if !args.headless { ak_dock_store(&mut app.desk.dock,&app.project,&app.doc,false); }
        }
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
        if !args.headless && !app.quit { status = ak_editor_window(&mut app,&mut canvas,&mut target); }
        if app.play.active && !ak_play_stop(&mut app.play,&mut app.doc,false) { return 1; }
        if status == 0 && !ak_prof_save(&app.perf,slice(&args.trace,0,len(&args.trace))) { return 1; }
        return status;
    }
}
