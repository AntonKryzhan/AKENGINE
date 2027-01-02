module ak.player
import ak.replay
import ak.resume
import ak.editor.land_stream
import ak.editor.text_input
import ak.clock
import ak.frame_wait
import ak.profile_view
import ak.timeline
import ak.ui_events
import ak.asset_render
import ak.simulation
import ak.vk_physics
import ak.input
import ak.level_runtime
import ak.level_overlay
import ak.settings
import ak.project
import ak.distribution
import ak.scene
import ak.raster
import ak.residency
import ak.vk_render
import ak.vk_graphics
import ak.vk_window
import std.native_os
import std.native_library

native {
    record AkFlowOrder repr(C) { tick: USize; index: USize; }
    record AkPlayerArgs repr(C) {
        trace: Buffer<U8>; profiler: Bool; profile_frames: USize; budget: U64; workers: USize; gpu: AkGpuPolicy;
        orders: Buffer<AkFlowOrder>; loading_frame: Buffer<U8>; flow_stats: Bool; fracture_show: Bool;
        scene: Buffer<U8>;
        package_: Buffer<U8>;
        title: Buffer<U8>; level: Buffer<U8>;
        verify: Bool; list_levels: Bool; portable: Bool;
        assets: Buffer<U8>;
        scripts: Buffer<U8>;
        settings: Buffer<U8>;
        save_settings: Buffer<U8>;
        save: Buffer<U8>;
        image: Buffer<U8>;
        audio_out: Buffer<U8>;
        clicks: Buffer<USize>;
        directory: Buffer<U8>; save_game: Buffer<U8>; load_game: Buffer<U8>;
        save_slot: USize; load_slot: USize; menu: USize; held: Buffer<U32>;
        ticks: USize;
        has_ticks: Bool; replay: AkReplay; resume: Bool;
        renderer: U8;
        headless: Bool; walk: Bool;
        stream_stats: Bool;
        help: Bool;
        valid: Bool;
    }
    record AkPlayerMotion repr(C) { x: F32; y: F32; z: F32; yaw: F32; pitch: F32; }

    trust "ak.walk";
    extern "C" fn GetForegroundWindow() -> USize from "ak.walk" guarantees(NoUnwind);
    extern "C" fn ClientToScreen(hwnd: USize, point: Ptr<AkWalkPoint>) -> I32 from "ak.walk" guarantees(NoUnwind);
    extern "C" fn GetCursorPos(point: Ptr<AkWalkPoint>) -> I32 from "ak.walk" guarantees(NoUnwind);
    extern "C" fn SetCursorPos(x: I32, y: I32) -> I32 from "ak.walk" guarantees(NoUnwind);
    extern "C" fn ShowCursor(show: I32) -> I32 from "ak.walk" guarantees(NoUnwind);
    extern "C" fn ClipCursor(box_: Ptr<AkWalkRect>) -> I32 from "ak.walk" guarantees(NoUnwind);

    record AkWalkPoint repr(C) { x: I32; y: I32; }
    record AkWalkRect repr(C) { left: I32; top: I32; right: I32; bottom: I32; }
    record AkWalkCursor repr(C) {
        gui: OsLibrary; hwnd: USize; foreground: RawFnPtr; convert: RawFnPtr; sample: RawFnPtr; warp: RawFnPtr;
        show: FnPtr<I32,I32>; clip: FnPtr<Ptr<AkWalkRect>,I32>;
        captured: Bool; x: I32; y: I32; width: I32; height: I32;
    }

    unsafe fn ak_walk_release(p: &mut AkWalkCursor) -> Unit guarantees(NoUnwind) {
        if p.captured {
            call_trusted(ClipCursor,p.clip,null<AkWalkRect>());
            call_trusted(ShowCursor,p.show,1);
            p.captured = false;
        }
    }

    record AkWalkPointer repr(C) { owners: Buffer<Resource<AkWalkCursor,ak_walk_release>>; }

    fn ak_walk_pointer(window: &Window, enabled: Bool) -> AkWalkPointer {
        let mut out: AkWalkPointer = zero<AkWalkPointer>();
        if !enabled || !os_path_separator(U8(92)) { return move out; }
        let gui: OsLibrary = os_open_system_library(utf8_bytes("user32.dll"));
        if !os_library_is_open(&gui) { return move out; }
        unsafe {
            let info: Array<USize,5> = window_surface(window);
            let fg: RawFnPtr = os_library_procedure(&gui,utf8_bytes("GetForegroundWindow"));
            let screen: RawFnPtr = os_library_procedure(&gui,utf8_bytes("ClientToScreen"));
            let read: RawFnPtr = os_library_procedure(&gui,utf8_bytes("GetCursorPos"));
            let set: RawFnPtr = os_library_procedure(&gui,utf8_bytes("SetCursorPos"));
            let show: RawFnPtr = os_library_procedure(&gui,utf8_bytes("ShowCursor"));
            let clip: RawFnPtr = os_library_procedure(&gui,utf8_bytes("ClipCursor"));
            if info[2] == 0 || fg == zero<RawFnPtr>() || screen == zero<RawFnPtr>() || read == zero<RawFnPtr>() ||
                set == zero<RawFnPtr>() || show == zero<RawFnPtr>() || clip == zero<RawFnPtr>() { return move out; }
            let p: AkWalkCursor = AkWalkCursor(move gui,info[2],fg,screen,read,set,
                fn_ptr_cast<FnPtr<I32,I32>>(show),fn_ptr_cast<FnPtr<Ptr<AkWalkRect>,I32>>(clip),false,0,0,0,0);
            let owner: Resource<AkWalkCursor,ak_walk_release> = resource(move p);
            push(&mut out.owners,move owner);
        }
        return move out;
    }

    // Sample once per poll cycle. Synthetic move events from recentering are
    // not input; the regular button and wheel bindings are still available.
    fn ak_walk_pointer_tick(pointer: &mut AkWalkPointer, controls: &mut AkControlState, size: VkExtent2D, active: Bool) -> Unit {
        if len(&pointer.owners) == 0 { return; }
        unsafe {
            let p: &mut AkWalkCursor = resource_get_mut(&mut pointer.owners[0]);
            if !active || size.width < 2 || size.height < 2 || call_trusted(GetForegroundWindow,p.foreground) != p.hwnd {
                ak_walk_release(p); controls.dx = 0.0; controls.dy = 0.0; return;
            }
            let mut start: AkWalkPoint = zero<AkWalkPoint>();
            let mut pos: AkWalkPoint = zero<AkWalkPoint>();
            if call_trusted(ClientToScreen,p.convert,p.hwnd,as_raw(borrowed_ptr(&mut start))) == 0 ||
                call_trusted(GetCursorPos,p.sample,as_raw(borrowed_ptr(&mut pos))) == 0 { ak_walk_release(p); return; }
            let width: I32 = cast<I32>(size.width); let height: I32 = cast<I32>(size.height);
            let x: I32 = start.x+width/2; let y: I32 = start.y+height/2;
            if !p.captured || p.x != x || p.y != y || p.width != width || p.height != height {
                let box_: AkWalkRect = AkWalkRect(start.x,start.y,start.x+width,start.y+height);
                if call_trusted(ClipCursor,p.clip,as_raw(borrowed_ptr(&box_))) == 0 { ak_walk_release(p); return; }
                if !p.captured { call_trusted(ShowCursor,p.show,0); }
                p.captured = true; p.x = x; p.y = y; p.width = width; p.height = height;
                controls.dx = 0.0; controls.dy = 0.0;
            } else {
                if pos.x == x && pos.y == y { return; }
                controls.dx = controls.dx+cast<F32>(pos.x-x); controls.dy = controls.dy+cast<F32>(pos.y-y);
            }
            if call_trusted(SetCursorPos,p.warp,x,y) == 0 { ak_walk_release(p); }
        }
    }

    record AkWalkState repr(C) {
        enabled: Bool; controller: USize; body: USize; hull: USize;
        speed: F32; center: F32; half: F32; standing: F32; range_: F32; drop: F32;
    }

    fn ak_walk_bind(enabled: Bool, scene: &AkScene, view: AkSaveView) -> AkWalkState {
        let mut a: AkWalkState = zero<AkWalkState>();
        if !enabled { return a; }
        let body: USize = ak_character_controlled(&scene.characters,&scene.physics);
        if body == len(&scene.physics.bodies) { return a; }
        for i in 0..len(&scene.characters.controllers) {
            let c: AkCharacterController = scene.characters.controllers[i];
            if c.body != body { continue; }
            let hull: AkPhysicsCollider = scene.physics.colliders[c.collider];
            let ctx: AkCharacterContext = ak_character_context(&scene.physics,c);
            if ctx.up.y < 0.99999 { return a; }
            a.enabled = true; a.controller = i; a.body = body; a.hull = c.collider; a.speed = c.config.speed;
            a.center = hull.center.y; a.half = hull.half_height;
            a.standing = a.center+a.half+hull.radius-0.16;
            a.range_ = ak_math_clamp((a.half-0.04)*2.0,0.0,0.64);
            if view.free {
                let relative: AkVec3 = ak_world_relative(view.position,scene.physics.bodies[body].position,1024.0);
                a.drop = ak_math_clamp(a.standing-relative.y,0.0,a.range_);
            }
            break;
        }
        return a;
    }

    // Lower both the capsule midpoint and its half-axis. The bottom cap
    // stays fixed, so the terrain solver and the eye share one foot point.
    fn ak_walk_shape(scene: &mut AkScene, a: AkWalkState) -> Unit {
        let shape: &mut AkPhysicsCollider = &mut scene.physics.colliders[a.hull];
        shape.center.y = a.center-a.drop*0.5;
        shape.half_height = a.half-a.drop*0.5;
    }

    fn ak_walk_command(scene: &mut AkScene, a: &mut AkWalkState, eye: &mut AkRasterCamera, c: AkControls, dt: F64) -> AkCharacterInput {
        let low: Bool = c.buttons.ctrl || ak_input_triggered(c.buttons.active,33);
        let fast: Bool = c.buttons.shift || ak_input_triggered(c.buttons.active,32);
        let step: F32 = cast<F32>(dt)*3.2;
        if low {
            a.drop = ak_pc_min(a.range_,a.drop+step);
        } else if a.drop > 0.0 {
            // Moving the current capsule straight up tests the volume swept
            // by the top hemisphere. Only downward-facing contacts obstruct it.
            ak_walk_shape(scene,*a);
            let rise: F32 = ak_pc_min(a.drop,step);
            let config: AkCharacterConfig = scene.characters.controllers[a.controller].config;
            let cast_: AkPhysicsCapsuleSweep = ak_physics_sweep_capsule(&scene.physics,scene.physics.colliders[a.hull],
                scene.physics.bodies[a.body].position,AkVec3(0.0,rise+config.skin,0.0),config.query_flags,AkVec3(0.0,-1.0,0.0),0.0001);
            let mut amount: F32 = rise;
            if cast_.value.hit { amount = ak_math_clamp(cast_.value.time*(rise+config.skin)-config.skin,0.0,rise); }
            a.drop = a.drop-amount;
        }
        ak_walk_shape(scene,*a);
        let mut factor: F32 = 1.0;
        if fast { factor = 1.88; }
        if low || a.drop > 0.0001 { factor = 0.47; }
        scene.characters.controllers[a.controller].config.speed = a.speed*factor;
        let mut motion: AkPlayerMotion = ak_player_motion(c,dt);
        if motion.yaw != 0.0 || motion.pitch != 0.0 {
            let v: AkQuat = eye.view;
            let dir: AkVec3 = ak_geo_rotate(AkQuat(-v.x,-v.y,-v.z,v.w),AkVec3(0.0,0.0,1.0));
            let pitch: F32 = atan2(-dir.y,sqrt(dir.x*dir.x+dir.z*dir.z))*57.29577951308232;
            motion.pitch = ak_math_clamp(motion.pitch,-86.0-pitch,86.0-pitch);
            motion.x = 0.0; motion.y = 0.0; motion.z = 0.0;
            ak_player_move(eye,motion);
        }
        let q: AkQuat = eye.view;
        let axis: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),AkVec3(0.0,0.0,1.0));
        let f: AkVec3 = ak_geo_normalize(AkVec3(axis.x,0.0,axis.z),AkVec3(0.0,0.0,1.0));
        let direction: AkVec3 = ak_character_limit(AkVec3(f.x*c.z+f.z*c.x,0.0,f.z*c.z-f.x*c.x),1.0);
        return AkCharacterInput(direction,!low && a.drop <= 0.0001 && ak_input_triggered(c.buttons.pressed,30),true);
    }

    fn ak_walk_eye(scene: &AkScene, a: AkWalkState, eye: &mut AkRasterCamera) -> Unit {
        eye.position = ak_world_add_offset(scene.physics.bodies[a.body].position,AkVec3(0.0,a.standing-a.drop,0.0),1024.0);
    }

    fn ak_walk_report(a: AkWalkState, eye: AkRasterCamera) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Walk dropMm="));
        ak_text_unsigned(&mut line,cast<U64>(floor(cast<F64>(a.drop)*1000.0+0.5)));
        ak_player_metric(&mut line,utf8_bytes(" capsuleMm="),cast<U64>(floor(cast<F64>(a.standing-a.center+0.16)*2000.0-cast<F64>(a.drop)*1000.0+0.5)));
        ak_text_append(&mut line,utf8_bytes(" eyeYmm=")); ak_text_signed(&mut line,cast<I64>(floor(eye.position.y*1000.0+0.5)));
        ak_text_append(&mut line,utf8_bytes(" eyeZmm=")); ak_text_signed(&mut line,cast<I64>(floor(eye.position.z*1000.0+0.5)));
        push(&mut line,10); os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_boot(args: &mut AkPlayerArgs, flow: &mut AkFlow) -> Bool {
        let required: Bool = args.verify || args.list_levels || args.portable || len(&args.level) != 0;
        if args.help { return true; }
        if len(&args.scene) != 0 || len(&args.package_) != 0 || len(&args.assets) != 0 { return !required; }
        let exe: Buffer<U8> = ak_install_image();
        let parent: USize = ak_settings_parent(slice(&exe,0,len(&exe)));
        if parent == 0 { return !required; }
        let root: Slice<U8> = slice(&exe,0,parent);
        let path: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akgame"));
        let stat: OsFileSize = os_file_size(slice(&path,0,len(&path)));
        if (stat.status == 2 || stat.status == 3) && !required {
            let leaf: Slice<U8> = slice(&exe,parent,len(&exe)-parent);
            if ak_settings_folded(leaf,utf8_bytes("ak_player")) || ak_settings_folded(leaf,utf8_bytes("ak_player.exe")) { return true; }
            let adjacent: Buffer<U8> = ak_asset_join(root,utf8_bytes("game.akpak"));
            let local: OsFileSize = os_file_size(slice(&adjacent,0,len(&adjacent)));
            if local.status == 0 { return ak_dist_bad(utf8_bytes("game.akgame")); }
            return true;
        }
        let d: AkDistribution = ak_dist_read(root);
        if !d.valid || d.windows != os_path_separator(U8(92)) ||
            !ak_text_equal(slice(&exe,parent,len(&exe)-parent),slice(&d.files[0].name,0,len(&d.files[0].name))) {
            return ak_dist_bad(utf8_bytes("game.akgame"));
        }
        if len(&args.scripts) != 0 || (args.portable && len(&args.directory) != 0) { return false; }
        if !ak_dist_check(root,&d,args.verify,args.verify) { return false; }
        let mut slot: USize = d.project.start;
        if len(&args.level) != 0 { slot = ak_project_index(&d.project,slice(&args.level,0,len(&args.level))); }
        if slot >= len(&d.project.levels) { os_console(utf8_bytes("Unknown game level\n"),true); return false; }
        if args.list_levels {
            for j in 0..len(&d.project.levels) {
                if j == d.project.start { os_console(utf8_bytes("* "),false); }
                else { os_console(utf8_bytes("  "),false); }
                let name: &Buffer<U8> = &d.project.levels[j].path;
                os_console(slice(name,0,len(name)),false); os_console(utf8_bytes("\n"),false);
            }
        }
        if slot != d.project.start {
            let level: &Buffer<U8> = &d.project.levels[slot].path;
            args.scene = ak_text_copy(slice(level,0,len(level)));
        }
        if !ak_flow_project(flow,&d.project,slot,true) { return false; }
        args.package_ = ak_asset_join(root,utf8_bytes("game.akpak"));
        if d.scripted { args.scripts = ak_asset_join(root,utf8_bytes("game.akpak.akdlm")); }
        args.title = ak_text_copy(slice(&d.project.name,0,len(&d.project.name)));
        if len(&args.directory) == 0 {
            args.directory = ak_install_user(root,slice(&d.project.name,0,len(&d.project.name)),args.portable);
        }
        return true;
    }

    fn ak_player_args(flow: &mut AkFlow) -> AkPlayerArgs {
        let mut args: AkPlayerArgs = zero<AkPlayerArgs>();
        let mut location: Buffer<U8> = buffer<U8>(0);
        let count: USize = os_arg_count();
        let mut visibility_set: Bool = false;
        let mut i: USize = 0;
        while i < count {
            let item: Buffer<U8> = os_arg(i);
            let text: Slice<U8> = slice(&item, 0, len(&item));
            i = i + 1;
            let shadow_option: U32 = ak_shadow_option(text);
            if shadow_option != 0 {
                if !ak_shadow_parse(&mut args.gpu,shadow_option,&mut i) { return move args; }
                continue;
            }
            let vt_option: U32 = ak_vt_option(slice(&item,0,len(&item)));
            if vt_option != 0 {
                if !ak_vt_parse(&mut args.gpu,vt_option,&mut i) { return move args; }
                continue;
            }
            if ak_text_equal(text, utf8_bytes("--help")) {
                args.help = true;
            } else if ak_text_equal(text, utf8_bytes("--headless")) {
                args.headless = true;
            } else if ak_text_equal(text,utf8_bytes("--verify-game")) {
                args.verify = true; args.headless = true;
            } else if ak_text_equal(text,utf8_bytes("--list-levels")) {
                args.list_levels = true; args.headless = true;
            } else if ak_text_equal(text,utf8_bytes("--portable")) {
                args.portable = true;
            } else if ak_text_equal(text,utf8_bytes("--level")) {
                if i == count || len(&args.level) != 0 { return move args; }
                args.level = os_arg(i); i = i+1;
                if len(&args.level) == 0 { return move args; }
            } else if ak_text_equal(text,utf8_bytes("--fracture-show")) {
                args.fracture_show = true;
            } else if ak_text_equal(text,utf8_bytes("--walk")) {
                args.walk = true;
            } else if ak_text_equal(text,utf8_bytes("--stream-stats")) {
                args.stream_stats = true;
            } else if ak_text_equal(text,utf8_bytes("--user-dir")) {
                if i == count || len(&args.directory) != 0 { return move args; }
                args.directory = os_arg(i); i = i+1; if len(&args.directory) == 0 { return move args; }
            } else if ak_text_equal(text,utf8_bytes("--save-game")) || ak_text_equal(text,utf8_bytes("--load-game")) {
                if i == count { return move args; }
                let path: Buffer<U8> = os_arg(i); i = i+1;
                if len(&path) == 0 { return move args; }
                if ak_text_equal(text,utf8_bytes("--save-game")) {
                    if len(&args.save_game) != 0 || args.save_slot != 0 { return move args; }
                    args.save_game = move path; args.headless = true;
                } else {
                    if len(&args.load_game) != 0 || args.load_slot != 0 { return move args; }
                    args.load_game = move path;
                }
            } else if ak_text_equal(text,utf8_bytes("--save-slot")) || ak_text_equal(text,utf8_bytes("--load-slot")) ||
                ak_text_equal(text,utf8_bytes("--resume-slot")) {
                if i == count { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let slot: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                if !slot.valid || slot.value > 6 { return move args; }
                if ak_text_equal(text,utf8_bytes("--save-slot")) {
                    if len(&args.save_game) != 0 || args.save_slot != 0 { return move args; }
                    args.save_slot = cast<USize>(slot.value)+1; args.headless = true;
                } else {
                    if len(&args.load_game) != 0 || args.load_slot != 0 { return move args; }
                    args.resume = ak_text_equal(text,utf8_bytes("--resume-slot"));
                    args.load_slot = cast<USize>(slot.value)+1;
                }
            } else if ak_text_equal(text,utf8_bytes("--menu")) {
                if i == count || args.menu != 0 { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                for j in 0..6 {
                    if ak_text_equal(slice(&raw,0,len(&raw)),utf8_bytes(ak_pause_name(j))) { args.menu = j+1; }
                }
                if args.menu == 0 { return move args; }
            } else if ak_text_equal(text,utf8_bytes("--replay")) {
                if i == count || args.replay.ticks != 0 { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                if !ak_replay_read(&mut args.replay,slice(&raw,0,len(&raw))) {
                    os_console(utf8_bytes("Invalid AKREPLAY\n"),true); return move args;
                }
                args.headless = true;
            } else if ak_text_equal(text,utf8_bytes("--hold")) {
                if i == count || len(&args.held) >= 64 { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let mut code: U32 = 0;
                if len(&raw) == 1 { code = cast<U32>(raw[0]); if code >= 65 && code <= 90 { code = code+32; } }
                else {
                    let k: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                    if !k.valid || k.value > 0x30007 { return move args; }
                    code = cast<U32>(k.value);
                }
                if code == 0 || !ak_control_valid(0,code) { return move args; }
                push(&mut args.held,code);
            } else if ak_text_equal(text,utf8_bytes("--at")) {
                if i+1 >= count { return move args; }
                let raw: Buffer<U8> = os_arg(i);
                let at: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                let n: USize = len(&args.orders);
                if !at.valid || (n != 0 && args.orders[n-1].tick > cast<USize>(at.value)) { return move args; }
                push(&mut args.orders,AkFlowOrder(cast<USize>(at.value),i+1));
                args.headless = true; i = i+2;
            } else if ak_text_equal(text,utf8_bytes("--flow-stats")) {
                args.flow_stats = true;
            } else if ak_text_equal(text,utf8_bytes("--loading-frame")) {
                if i == count || len(&args.loading_frame) != 0 { return move args; }
                args.loading_frame = os_arg(i);
                if !ak_asset_has_extension(slice(&args.loading_frame,0,len(&args.loading_frame)),utf8_bytes(".bmp")) { return move args; }
                args.headless = true; i = i+1;
            } else if ak_text_equal(text,utf8_bytes("--ticks")) {
                if i == count || args.has_ticks { return move args; }
                let raw: Buffer<U8> = os_arg(i);
                let ticks: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                if !ticks.valid { return move args; }
                args.ticks = cast<USize>(ticks.value);
                args.has_ticks = true;
                i = i + 1;
            } else if ak_text_equal(text, utf8_bytes("--pak")) {
                if i == count || len(&args.package_) != 0 { return move args; }
                args.package_ = os_arg(i);
                if len(&args.package_) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text,utf8_bytes("--ui-click")) {
                if i == count { return move args; }
                push(&mut args.clicks,i); i = i+1;
            } else if ak_text_equal(text,utf8_bytes("--project")) {
                if i == count || len(&location) != 0 { return move args; }
                location = os_arg(i);
                if len(&location) == 0 { return move args; }
                i = i+1;
            } else if ak_text_equal(text,utf8_bytes("--scripts")) {
                if i == count || len(&args.scripts) != 0 { return move args; }
                args.scripts = os_arg(i);
                if len(&args.scripts) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text,utf8_bytes("--assets")) {
                if i == count || len(&args.assets) != 0 { return move args; }
                args.assets = os_arg(i);
                if len(&args.assets) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text, utf8_bytes("--settings")) {
                if i == count || len(&args.settings) != 0 { return move args; }
                args.settings = os_arg(i);
                if len(&args.settings) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text, utf8_bytes("--save-settings")) {
                if i == count || len(&args.save_settings) != 0 { return move args; }
                args.save_settings = os_arg(i);
                if len(&args.save_settings) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text,utf8_bytes("--audio-out")) {
                if i == count || len(&args.audio_out) != 0 { return move args; }
                args.audio_out = os_arg(i);
                if len(&args.audio_out) == 0 { return move args; }
                args.headless = true; i = i+1;
            } else if ak_text_equal(text, utf8_bytes("--save")) {
                if i == count || len(&args.save) != 0 { return move args; }
                args.save = os_arg(i);
                if len(&args.save) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text,utf8_bytes("--profile")) {
                if i == count || len(&args.trace) != 0 { return move args; }
                args.trace = os_arg(i); i = i+1;
                if !ak_asset_has_extension(slice(&args.trace,0,len(&args.trace)),utf8_bytes(".json")) { return move args; }
            } else if ak_text_equal(text,utf8_bytes("--visibility")) {
                if i == count || visibility_set { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let path: Slice<U8> = slice(&raw,0,len(&raw));
                if ak_text_equal(path,utf8_bytes("reference")) { args.gpu.visibility = 0; }
                else if ak_text_equal(path,utf8_bytes("cpu")) { args.gpu.visibility = 1; }
                else if ak_text_equal(path,utf8_bytes("shared")) { args.gpu.visibility = 2; }
                else if ak_text_equal(path,utf8_bytes("subgroup")) { args.gpu.visibility = 3; }
                else if ak_text_equal(path,utf8_bytes("auto")) { args.gpu.visibility = 4; }
                else { return move args; }
                visibility_set = true;
            } else if ak_text_equal(text,utf8_bytes("--no-hiz")) {
                args.gpu.no_hiz = true;
            } else if ak_text_equal(text,utf8_bytes("--no-meshlets")) {
                args.gpu.no_clusters = true;
            } else if ak_text_equal(text,utf8_bytes("--no-mdi")) {
                args.gpu.single_draw = true;
            } else if ak_text_equal(text,utf8_bytes("--lod-error-px")) {
                if i == count || args.gpu.lod_override { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let px: F32 = parse_decimal_f32(slice(&raw,0,len(&raw)));
                if len(&raw) == 0 || !is_finite(px) || px < 0.0 || px > 8.0 { return move args; }
                args.gpu.lod_override = true; args.gpu.error_px = px;
            } else if ak_text_equal(text,utf8_bytes("--workers")) {
                if i == count || args.workers != 0 { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let n: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                if !n.valid || n.value > 16 { return move args; }
                args.workers = cast<USize>(n.value)+1;
            } else if ak_text_equal(text,utf8_bytes("--profiler")) {
                args.profiler = true;
            } else if ak_text_equal(text,utf8_bytes("--profile-frames")) || ak_text_equal(text,utf8_bytes("--frame-budget-us")) {
                if i == count { return move args; }
                let raw: Buffer<U8> = os_arg(i); i = i+1;
                let n: AkTextNumber = ak_text_number(slice(&raw,0,len(&raw)),10);
                if !n.valid || n.value == 0 { return move args; }
                if ak_text_equal(text,utf8_bytes("--profile-frames")) {
                    if n.value > 10000 || args.profile_frames != 0 { return move args; }
                    args.profile_frames = cast<USize>(n.value);
                } else {
                    if n.value > 1000000 || args.budget != 0 { return move args; }
                    args.budget = n.value*1000;
                }
            } else if ak_text_equal(text, utf8_bytes("--render")) {
                if i == count || len(&args.image) != 0 { return move args; }
                args.image = os_arg(i);
                if len(&args.image) == 0 { return move args; }
                i = i + 1;
            } else if ak_text_equal(text,utf8_bytes("--renderer")) {
                if i == count || args.renderer != 0 { return move args; }
                let raw: Buffer<U8> = os_arg(i);
                let kind: Slice<U8> = slice(&raw,0,len(&raw));
                if ak_text_equal(kind,utf8_bytes("software")) { args.renderer = 1; }
                else if ak_text_equal(kind,utf8_bytes("vulkan")) { args.renderer = 2; }
                else if ak_text_equal(kind,utf8_bytes("vulkan-deferred")) { args.renderer = 3; }
                else if ak_text_equal(kind,utf8_bytes("vulkan-hybrid")) { args.renderer = 4; }
                else if ak_text_equal(kind,utf8_bytes("vulkan-forward-plus")) { args.renderer = 4; args.gpu.forward_plus = true; }
                else { return move args; }
                i = i + 1;
            } else {
                if len(text) == 0 || text[0] == 45 || len(&args.scene) != 0 { return move args; }
                args.scene = ak_text_copy(text);
            }
        }
        if args.replay.ticks != 0 {
            if len(&args.held) != 0 || len(&args.orders) != 0 || len(&args.clicks) != 0 || len(&args.loading_frame) != 0 ||
                args.ticks > args.replay.ticks { return move args; }
            if !args.has_ticks { args.ticks = args.replay.ticks; args.has_ticks = true; }
        }
        if args.resume && (len(&args.level) != 0 || (len(&location) != 0 && len(&args.scene) != 0)) { return move args; }
        if len(&location) != 0 {
            if len(&args.package_) != 0 || len(&args.assets) != 0 { return move args; }
            let project: AkProject = ak_project_load(slice(&location,0,len(&location)));
            if !project.valid { os_console(utf8_bytes("Invalid AKPROJECT or settings\n"),true); return move args; }
            if len(&args.level) != 0 {
                if len(&args.scene) != 0 { return move args; }
                args.scene = move args.level; args.level = buffer<U8>(0);
            }
            let mut slot: USize = project.start;
            if len(&args.scene) != 0 { slot = ak_project_index(&project,slice(&args.scene,0,len(&args.scene))); }
            if slot >= len(&project.levels) { os_console(utf8_bytes("Unknown project scene\n"),true); return move args; }
            if !ak_flow_project(flow,&project,slot,false) { return move args; }
            args.scene = ak_project_level(&project,slot);
            args.assets = ak_project_assets(&project);
            if len(&args.settings) == 0 { args.settings = ak_project_file(&project,utf8_bytes("project.aksettings")); }
        }
        if len(&args.package_) == 0 && ak_asset_has_extension(slice(&args.scene,0,len(&args.scene)),utf8_bytes(".akpak")) {
            args.package_ = move args.scene;
            args.scene = buffer<U8>(0);
        }
        if len(&args.orders) != 0 && args.orders[len(&args.orders)-1].tick > args.ticks { return move args; }
        if !ak_player_boot(&mut args,flow) { return move args; }
        if len(&args.scene) == 0 {
            if len(&args.package_) == 0 && len(&args.assets) == 0 && !args.help {
                let game: OsFileSize = os_file_size(utf8_bytes("game.akpak"));
                if game.status == 0 { args.package_ = ak_text_copy(utf8_bytes("game.akpak")); }
            }
            if len(&args.package_) != 0 { args.scene = ak_text_copy(utf8_bytes("game.akscene")); }
            else { args.scene = ak_text_copy(utf8_bytes("projects/Sandbox/scene.akscene")); }
        }
        if len(&args.assets) == 0 && len(&args.package_) == 0 { args.assets = ak_text_copy(utf8_bytes("assets")); }
        if len(&args.held) != 0 && args.ticks == 0 { return move args; }
        if len(&args.save_game) != 0 && (ak_text_equal(slice(&args.save_game,0,len(&args.save_game)),slice(&args.scene,0,len(&args.scene))) ||
            ak_text_equal(slice(&args.save_game,0,len(&args.save_game)),slice(&args.package_,0,len(&args.package_)))) { return move args; }
        if args.renderer == 2 && len(&args.image) == 0 { return move args; }
        if len(&args.audio_out) != 0 && args.ticks == 0 { return move args; }
        if args.profile_frames != 0 && (len(&args.image) == 0 || len(&args.trace) == 0) { return move args; }
        if args.profile_frames == 0 { args.profile_frames = 1; }
        if len(&args.trace) != 0 && ak_text_equal(slice(&args.trace,0,len(&args.trace)),slice(&args.image,0,len(&args.image))) { return move args; }
        args.valid = true;
        return move args;
    }

    fn ak_player_error(action: Slice<U8>, path: Slice<U8>, status: I32, offset: USize) -> Unit {
        let mut message: Buffer<U8> = ak_text_copy(action);
        ak_text_append(&mut message, utf8_bytes(" "));
        ak_text_quoted(&mut message, path);
        if status == -2 { ak_text_append(&mut message, utf8_bytes(" uses an unsupported AKSCENE version or header")); }
        else if status == -3 {
            ak_text_append(&mut message, utf8_bytes(" has an invalid AKSCENE record near byte "));
            ak_text_unsigned(&mut message, cast<U64>(offset));
        } else if status == -4 { ak_text_append(&mut message, utf8_bytes(" exhausted the entity index")); }
        else if status == -5 { ak_text_append(&mut message, utf8_bytes(" contains a nonfinite component value")); }
        else if status == -7 { ak_text_append(&mut message, utf8_bytes(" has invalid AKPAK metadata or payload bounds")); }
        else if status == -8 { ak_text_append(&mut message, utf8_bytes(" was not found in the package")); }
        else if status == -9 { ak_text_append(&mut message, utf8_bytes(" failed package payload hash verification")); }
        else if status == -13 {
            ak_text_append(&mut message,utf8_bytes(" has an invalid physics record near byte "));
            ak_text_unsigned(&mut message,cast<U64>(offset));
        }
        else if status == -14 { ak_text_append(&mut message,utf8_bytes(" is an invalid logical asset path")); }
        else if status == -15 || status == -16 {
            if status == -15 { ak_text_append(&mut message,utf8_bytes(" has invalid OBJ data near byte ")); }
            else { ak_text_append(&mut message,utf8_bytes(" has invalid MTL data near byte ")); }
            ak_text_unsigned(&mut message,cast<U64>(offset));
        }
        else if status == -17 { ak_text_append(&mut message,utf8_bytes(" does not resolve to a named material")); }
        else if status == -18 { ak_text_append(&mut message,utf8_bytes(" uses an unsupported mesh format")); }
        else if status == -19 { ak_text_append(&mut message,utf8_bytes(" has invalid texture data")); }
        else if status == -20 { ak_text_append(&mut message,utf8_bytes(" uses an unsupported texture format")); }
        else if status == -22 { ak_text_append(&mut message,utf8_bytes(" exceeds the available streaming budget")); }
        else if status == -23 { ak_text_append(&mut message,utf8_bytes(" failed in the streaming worker")); }
        else if status == -1 { ak_text_append(&mut message, utf8_bytes(" exceeds the file size limit")); }
        else {
            ak_text_append(&mut message, utf8_bytes(" returned OS error "));
            ak_text_signed(&mut message, cast<I64>(status));
        }
        push(&mut message, U8(10));
        os_console(slice(&message, 0, len(&message)), true);
    }

    fn ak_player_scene_info(scene: &AkScene) -> Unit {
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("AKSCENE "));
        ak_text_quoted(&mut message, slice(&scene.name, 0, len(&scene.name)));
        ak_text_append(&mut message, utf8_bytes(" entities="));
        ak_text_unsigned(&mut message, cast<U64>(len(&scene.world.order)));
        let mut meshes: U64 = 0;
        let mut cameras: U64 = 0;
        let mut lights: U64 = 0;
        for row in 0..len(&scene.world.order) {
            let slot: USize = cast<USize>(scene.world.order[row]) - 1;
            let mask: U32 = scene.world.entities[slot].components;
            if (mask & U32(16)) != 0 { meshes = meshes + 1; }
            if (mask & U32(4)) != 0 { cameras = cameras + 1; }
            if (mask & U32(8)) != 0 { lights = lights + 1; }
        }
        ak_text_append(&mut message, utf8_bytes(" meshes="));
        ak_text_unsigned(&mut message, meshes);
        ak_text_append(&mut message, utf8_bytes(" cameras="));
        ak_text_unsigned(&mut message, cameras);
        ak_text_append(&mut message, utf8_bytes(" lights="));
        ak_text_unsigned(&mut message, lights);
        push(&mut message, U8(10));
        os_console(slice(&message, 0, len(&message)), false);
    }

    fn ak_player_physics_info(physics: &AkPhysicsWorld) -> Unit {
        if len(&physics.bodies) == 0 { return; }
        let stats: AkPhysicsStats = physics.stats;
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("AKPHYS"));
        let keys: Array<Utf8,10> = array<Array<Utf8,10>>(" tick="," bodies="," colliders="," pairs="," contacts=",
            " points="," sleeping="," sweeps="," impacts="," events=");
        let values: Array<U64,10> = array<Array<U64,10>>(stats.tick,cast<U64>(len(&physics.bodies)),cast<U64>(len(&physics.colliders)),
            cast<U64>(stats.pairs),cast<U64>(stats.contacts),cast<U64>(stats.points),cast<U64>(stats.sleeping),
            cast<U64>(stats.sweeps),cast<U64>(stats.impacts),cast<U64>(len(&physics.events)));
        for i in 0..10 {
            ak_text_append(&mut message,utf8_bytes(keys[i]));
            ak_text_unsigned(&mut message,values[i]);
        }
        push(&mut message,U8(10));
        os_console(slice(&message,0,len(&message)),false);
    }

    fn ak_player_character_info(system: &AkCharacterSystem) -> Unit {
        if len(&system.controllers) == 0 { return; }
        let stats: AkCharacterStats = system.stats;
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("AKCHAR"));
        let keys: Array<Utf8,6> = array<Array<Utf8,6>>(" controllers="," grounded="," sliding="," sweeps="," hits="," steps=");
        let values: Array<U64,6> = array<Array<U64,6>>(cast<U64>(len(&system.controllers)),cast<U64>(stats.grounded),
            cast<U64>(stats.sliding),stats.sweeps,stats.hits,stats.steps);
        for i in 0..6 {
            ak_text_append(&mut message,utf8_bytes(keys[i]));
            ak_text_unsigned(&mut message,values[i]);
        }
        push(&mut message,U8(10));
        os_console(slice(&message,0,len(&message)),false);
    }

    // Optional fixed-clock test sequence. Drive the existing scene weapons in
    // mounting order, then sweep the target faces with synchronized volleys.
    fn ak_player_fracture_show(scene: &AkScene, game: &mut AkGameState, dt: F64) -> Unit {
        let count: USize = len(&game.arsenal.members);
        if count == 0 || !game.arsenal.cutting || game.elapsed > 24.0 { return; }
        let phase: F64 = (game.elapsed+dt-0.8)/0.48;
        if phase < 0.0 || floor(phase) == floor((game.elapsed-0.8)/0.48) { return; }
        let cue: USize = cast<USize>(floor(phase));
        if cue >= count+16 { return; }
        for i in 0..count {
            if cue < count && i != cue { continue; }
            if len(&game.arsenal.commands) >= 4096 { break; }
            let at: USize = game.arsenal.members[i];
            let e: &AkEntity = &scene.world.entities[at];
            if e.weapon.input == 0 { continue; }
            let mut aim: AkVec3 = zero<AkVec3>();
            if cue >= count {
                let wave: USize = cue-count;
                let angle: F32 = cast<F32>(wave)*2.399963+cast<F32>(i)*0.81;
                let reach: F32 = 0.105+0.012*cast<F32>(wave);
                let local: AkVec3 = AkVec3(cos(angle)*reach,sin(angle)*reach,1.0);
                aim = ak_geo_rotate(ak_transform_quat_from_euler(e.transform.value.rotation),local);
            }
            push(&mut game.arsenal.commands,AkWeaponCommand(ak_pool_id(&scene.world,at),0,aim,0));
        }
    }

    fn ak_player_physics_step(physics_: &mut AkVkPhysics, scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64,
        workers: &AkFrameWorkers) -> Bool {
        if ak_vk_simulation_jobs(physics_,scene,game,command,seconds,workers) { return true; }
        if game.host.fault != 0 { ak_player_script_error(&*game); return false; }
        os_console(utf8_bytes("Gameplay or physics could not advance the configured fixed timestep\n"),true);
        return false;
    }

    fn ak_player_settings_path(args: &AkPlayerArgs) -> Buffer<U8> {
        if len(&args.settings) != 0 { return ak_text_copy(slice(&args.settings,0,len(&args.settings))); }
        if len(&args.package_) != 0 { return buffer<U8>(0); }
        return ak_settings_scene_path(slice(&args.scene,0,len(&args.scene)),slice(&args.assets,0,len(&args.assets)));
    }

    fn ak_player_settings_diagnostics(path: Slice<U8>, config: &AkSettingsLoad) -> Unit {
        if config.status == 0 && config.report.warnings == 0 { return; }
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("Settings "));
        ak_text_quoted(&mut message,path);
        if config.status == -10 { ak_text_append(&mut message,utf8_bytes(" requires AKSETTINGS 1")); }
        else if config.status == -11 { ak_text_append(&mut message,utf8_bytes(" is missing '='")); }
        else if config.status == -1 { ak_text_append(&mut message,utf8_bytes(" exceeds the file size limit")); }
        else if config.status > 0 {
            ak_text_append(&mut message,utf8_bytes(" returned OS error "));
            ak_text_signed(&mut message,cast<I64>(config.status));
        }
        if config.line != 0 {
            ak_text_append(&mut message,utf8_bytes(" at line "));
            ak_text_unsigned(&mut message,cast<U64>(config.line));
        }
        push(&mut message,U8(10));

        let errors: Array<Utf8,8> = array<Array<Utf8,8>>(
            "schemaVersion must be positive","metersPerUnit must be finite and positive",
            "secondsPerUnit must be finite and positive","kilogramsPerUnit must be finite and positive",
            "cameraRelativeRendering must be enabled","fixedDeltaSeconds must be finite and positive",
            "maxFrameDeltaSeconds must be finite and positive","maxFixedStepsPerFrame must be positive");
        let warnings: Array<Utf8,6> = array<Array<Utf8,6>>(
            "projectName is empty","metersPerUnit applies to imports","reversedZ is disabled",
            "maxFrameDeltaSeconds is smaller than fixedDeltaSeconds","maxFramesInFlight is outside 1..4",
            "maxResidentStreamingBytes is smaller than maxStreamingBytesPerUpdate");
        for i in 0..8 {
            if (config.report.errors & (U32(1) << cast<U32>(i))) != 0 {
                ak_settings_field(&mut message,utf8_bytes("  "),utf8_bytes(errors[i]));
            }
        }
        for i in 0..6 {
            if (config.report.warnings & (U32(1) << cast<U32>(i))) != 0 {
                ak_settings_field(&mut message,utf8_bytes("  "),utf8_bytes(warnings[i]));
            }
        }
        os_console(slice(&message,0,len(&message)),true);
    }

    fn ak_player_motion(c: AkControls, seconds: F64) -> AkPlayerMotion {
        let distance: F32 = cast<F32>(seconds * 24.0);
        let angle: F32 = cast<F32>(seconds * 180.0);
        return AkPlayerMotion(c.x*distance,c.y*distance,c.z*distance,c.yaw*angle+c.dx,c.pitch*angle+c.dy);
    }

    fn ak_player_move(camera: &mut AkRasterCamera, motion: AkPlayerMotion) -> Bool {
        if motion.x == 0.0 && motion.y == 0.0 && motion.z == 0.0 && motion.yaw == 0.0 && motion.pitch == 0.0 { return false; }
        if camera.canvas {
            let shift: AkVec3 = AkVec3(motion.x,0.0,motion.z);
            camera.position = ak_world_add_offset(camera.position,shift,1024.0);
            let height: F32 = ak_math_clamp(camera.tangent_y-motion.y,0.0005,500000.0);
            camera.tangent_x = (camera.tangent_x/camera.tangent_y)*height;
            camera.tangent_y = height;
            return true;
        }
        let q: AkQuat = camera.view;
        let mut orientation: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let yaw: AkQuat = ak_geo_axis_angle(AkVec3(0.0,1.0,0.0), motion.yaw * 0.0174532925199433);
        let pitch: AkQuat = ak_geo_axis_angle(AkVec3(1.0,0.0,0.0), motion.pitch * 0.0174532925199433);
        orientation = ak_geo_quat_normalize(ak_geo_quat_multiply(yaw,ak_geo_quat_multiply(orientation,pitch)));
        let offset: AkVec3 = ak_geo_rotate(orientation, AkVec3(motion.x,motion.y,motion.z));
        camera.position = ak_world_add_offset(camera.position, offset, 1024.0);
        camera.view = AkQuat(-orientation.x,-orientation.y,-orientation.z,orientation.w);
        return true;
    }

    fn ak_player_stream_error(state: &AkResidency) -> Bool {
        if state.issue.status == 0 { return false; }
        ak_player_error(utf8_bytes("Asset"),slice(&state.issue.path,0,len(&state.issue.path)),
            state.issue.status,state.issue.offset);
        return true;
    }

    fn ak_player_metric(message: &mut Buffer<U8>, label: Slice<U8>, value: U64) -> Unit {
        ak_text_append(message,label);
        ak_text_unsigned(message,value);
    }

    fn ak_player_script_error(game: &AkGameState) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(ak_script_reason(game.host.fault)));
        if game.host.failed < len(&game.host.instances) {
            ak_player_metric(&mut line,utf8_bytes(" entity="),cast<U64>(game.host.instances[game.host.failed].id.index));
        }
        ak_player_metric(&mut line,utf8_bytes(" tick="),game.ticks);
        ak_player_metric(&mut line,utf8_bytes(" phase="),cast<U64>(game.host.phase));
        let source: Buffer<U8> = ak_script_source(&game.host,game.host.failed,game.host.phase);
        if len(&source) != 0 { push(&mut line,U8(32)); ak_text_append(&mut line,slice(&source,0,len(&source))); }
        ak_text_append(&mut line,utf8_bytes(" code="));
        ak_text_signed(&mut line,cast<I64>(game.host.fault));
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),true);
    }

    fn ak_player_game_info(game: &AkGameState, chips: USize) -> Unit {
        if !ak_game_active(game) && game.ai.mesh.side == 0 { return; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Game"));
        ak_player_metric(&mut line,utf8_bytes(" scripts="),cast<U64>(len(&game.nodes)));
        if game.actions.applied != 0 || game.actions.rejected != 0 {
            ak_player_metric(&mut line,utf8_bytes(" bodyActions="),game.actions.applied);
            ak_player_metric(&mut line,utf8_bytes(" bodyRejected="),game.actions.rejected);
            ak_player_metric(&mut line,utf8_bytes(" radialHits="),game.actions.radial_hits);
        }
        if len(&game.arsenal.members) != 0 || game.arsenal.rejected != 0 || game.arsenal.cutting {
            ak_player_metric(&mut line,utf8_bytes(" shots="),game.arsenal.fired);
            ak_player_metric(&mut line,utf8_bytes(" shotHits="),game.arsenal.hits);
            ak_player_metric(&mut line,utf8_bytes(" penetrated="),game.arsenal.pierced);
            ak_player_metric(&mut line,utf8_bytes(" ricochets="),game.arsenal.bounced);
            ak_player_metric(&mut line,utf8_bytes(" reloads="),game.arsenal.reloads);
            ak_player_metric(&mut line,utf8_bytes(" emptyShots="),game.arsenal.empty);
            ak_player_metric(&mut line,utf8_bytes(" shotRejected="),game.arsenal.rejected);
            ak_player_metric(&mut line,utf8_bytes(" sweeps="),game.arsenal.casts);
            ak_player_metric(&mut line,utf8_bytes(" shapeTests="),game.arsenal.narrow);
            ak_player_metric(&mut line,utf8_bytes(" flightBuilds="),game.arsenal.impacts.rebuilds);
            ak_player_metric(&mut line,utf8_bytes(" flightRefits="),game.arsenal.impacts.refits);
            ak_player_metric(&mut line,utf8_bytes(" flightReuse="),game.arsenal.impacts.reused);
            ak_player_metric(&mut line,utf8_bytes(" blasts="),game.arsenal.impacts.blasts);
            ak_player_metric(&mut line,utf8_bytes(" blastTargets="),game.arsenal.impacts.affected);
            ak_player_metric(&mut line,utf8_bytes(" blastCover="),game.arsenal.impacts.covered);
            if game.arsenal.cutting || game.arsenal.thermo {
                let fs: AkCutStats = game.arsenal.fracture;
                ak_player_metric(&mut line,utf8_bytes(" cuts="),cast<U64>(fs.hits));
                ak_player_metric(&mut line,utf8_bytes(" removed="),cast<U64>(fs.removed));
                ak_player_metric(&mut line,utf8_bytes(" dents="),cast<U64>(fs.dents));
                ak_player_metric(&mut line,utf8_bytes(" shed="),cast<U64>(fs.shed));
                ak_player_metric(&mut line,utf8_bytes(" visualFallback="),fs.fallback);
                ak_player_metric(&mut line,utf8_bytes(" cutOverflow="),cast<U64>(fs.overflow));
                ak_player_metric(&mut line,utf8_bytes(" pendingCuts="),cast<U64>(len(&game.arsenal.strikes)));
                ak_player_metric(&mut line,utf8_bytes(" cutJobs="),cast<U64>(fs.jobs));
                ak_player_metric(&mut line,utf8_bytes(" cutMeshes="),game.arsenal.impacts.refreshed);
                ak_player_metric(&mut line,utf8_bytes(" splitParts="),game.arsenal.impacts.separated);
                ak_player_metric(&mut line,utf8_bytes(" detachedCells="),game.arsenal.impacts.detached);
                ak_player_metric(&mut line,utf8_bytes(" chipKicks="),game.arsenal.impacts.kicked);
                ak_player_metric(&mut line,utf8_bytes(" chipWake="),game.arsenal.impacts.reawakened);
                ak_player_metric(&mut line,utf8_bytes(" activeChips="),cast<U64>(fs.physical));
                ak_player_metric(&mut line,utf8_bytes(" sleepingChips="),cast<U64>(fs.sleeping));
                ak_player_metric(&mut line,utf8_bytes(" peakK="),cast<U64>(floor(fs.peak)));
                ak_player_metric(&mut line,utf8_bytes(" projectileK="),cast<U64>(floor(fs.temperature)));
                ak_player_metric(&mut line,utf8_bytes(" spinHz="),cast<U64>(floor(ak_pc_min(1.0e12,abs(fs.rotation)))));
                ak_player_metric(&mut line,utf8_bytes(" heatJ="),cast<U64>(floor(ak_pc_min(1.0e15,cast<F32>(fs.heat)))));
                ak_player_metric(&mut line,utf8_bytes(" chips="),cast<U64>(chips));
            }
            ak_player_metric(&mut line,utf8_bytes(" inFlight="),cast<U64>(len(&game.arsenal.flights)));
        }
        if len(&game.damage.members) != 0 || game.damage.rejected != 0 {
            ak_player_metric(&mut line,utf8_bytes(" healthTargets="),cast<U64>(len(&game.damage.members)));
            ak_player_metric(&mut line,utf8_bytes(" damageHits="),game.damage.hits);
            ak_player_metric(&mut line,utf8_bytes(" defeated="),game.damage.defeated);
            ak_player_metric(&mut line,utf8_bytes(" debrisSpawned="),game.damage.fragments);
            ak_player_metric(&mut line,utf8_bytes(" debrisMissed="),game.damage.missed);
            ak_player_metric(&mut line,utf8_bytes(" damageRejected="),game.damage.rejected);
        }
        if len(&game.pools.templates) != 0 || game.pools.rejected != 0 {
            ak_player_metric(&mut line,utf8_bytes(" pools="),cast<U64>(len(&game.pools.templates)));
            ak_player_metric(&mut line,utf8_bytes(" spawned="),game.pools.spawned);
            ak_player_metric(&mut line,utf8_bytes(" released="),game.pools.returned);
            ak_player_metric(&mut line,utf8_bytes(" rejectedCommands="),game.pools.rejected);
        }
        if len(&game.host.instances) != 0 {
            ak_player_metric(&mut line,utf8_bytes(" components="),cast<U64>(len(&game.host.instances)));
            ak_player_metric(&mut line,utf8_bytes(" calls="),game.host.calls);
            ak_player_metric(&mut line,utf8_bytes(" delivered="),game.host.delivered);
            ak_player_metric(&mut line,utf8_bytes(" reloads="),game.host.reloads);
            ak_player_metric(&mut line,utf8_bytes(" traces="),game.host.written);
        }
        if len(&game.ai.minds) != 0 || game.ai.mesh.side != 0 || game.ai.mesh.routing.mode != 0 {
            let ai: &AkAiWorld = &game.ai;
            ak_player_metric(&mut line,utf8_bytes(" agents="),cast<U64>(len(&ai.minds)));
            ak_player_metric(&mut line,utf8_bytes(" navPolys="),cast<U64>(len(&ai.mesh.polys)));
            ak_player_metric(&mut line,utf8_bytes(" navRegions="),cast<U64>(ai.mesh.regions));
            ak_prof_nav_metrics(&mut line,ak_prof_nav_snapshot(&ai.mesh,&ai.search),false);
            ak_prof_ai_metrics(&mut line,ak_prof_ai_snapshot(ai),false);
            ak_player_metric(&mut line,utf8_bytes(" bakes="),ai.builds);
            ak_player_metric(&mut line,utf8_bytes(" paths="),ai.search.queries);
            ak_player_metric(&mut line,utf8_bytes(" unreachable="),ai.search.failed);
            ak_player_metric(&mut line,utf8_bytes(" expanded="),ai.search.expanded);
            let mut visits: U64 = 0; let mut emitted: U64 = 0;
            for i in 0..len(&ai.minds) { visits = visits+ai.minds[i].visits; emitted = emitted+ai.minds[i].emitted; }
            ak_player_metric(&mut line,utf8_bytes(" btVisits="),visits);
            ak_player_metric(&mut line,utf8_bytes(" btEvents="),emitted);
        }
        ak_player_metric(&mut line,utf8_bytes(" ticks="),game.ticks);
        ak_player_metric(&mut line,utf8_bytes(" score="),game.score);
        ak_player_metric(&mut line,utf8_bytes(" pickups="),game.pickups);
        ak_player_metric(&mut line,utf8_bytes(" goals="),game.goals);
        ak_player_metric(&mut line,utf8_bytes(" respawns="),game.respawns);
        push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_spatial_info(physics: &AkPhysicsWorld, ai: &AkAiWorld) -> Unit {
        let s: AkPerfSpatial = ak_prof_spatial_snapshot(physics,ai);
        if !ak_prof_spatial_active(s) { return; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Spatial"));
        ak_prof_spatial_metrics(&mut line,s,false);
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_forest_info(f: &AkFoliage) -> Unit {
        if !f.active { return; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Forest"));
        ak_player_metric(&mut line,utf8_bytes(" plants="),cast<U64>(len(&f.grid.plants)));
        ak_player_metric(&mut line,utf8_bytes(" cells="),cast<U64>(f.stats.cells));
        ak_player_metric(&mut line,utf8_bytes(" builds="),f.stats.builds);
        ak_player_metric(&mut line,utf8_bytes(" wind="),cast<U64>(f.stats.wind));
        ak_player_metric(&mut line,utf8_bytes(" awake="),cast<U64>(f.stats.awake));
        ak_player_metric(&mut line,utf8_bytes(" sweeps="),f.stats.tests);
        ak_player_metric(&mut line,utf8_bytes(" contacts="),f.stats.touches);
        ak_player_metric(&mut line,utf8_bytes(" impacts="),f.stats.shots);
        ak_player_metric(&mut line,utf8_bytes(" blasts="),f.stats.blasts);
        ak_player_metric(&mut line,utf8_bytes(" felled="),f.stats.breaks);
        ak_player_metric(&mut line,utf8_bytes(" falling="),cast<U64>(len(&f.falling)));
        ak_player_metric(&mut line,utf8_bytes(" logs="),cast<U64>(len(&f.grid.logs)));
        ak_player_metric(&mut line,utf8_bytes(" overflow="),f.stats.overflow);
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_regional_stream(world: &AkWorld) -> Bool {
        if ak_forest_pending(world) { return true; }
        if len(&world.regions) == 0 && !ak_nav_tiled(world) { return false; }
        for i in 0..len(&world.regions) {
            let at: USize = cast<USize>(world.regions[i])-1;
            if (world.entities[at].region.mode & U32(1)) != 0 { return true; }
        }
        for i in 0..len(&world.order) {
            if world.entities[cast<USize>(world.order[i])-1].terrain.streaming { return true; }
        }
        return false;
    }

    fn ak_player_region_info(scene: &AkScene) -> Unit {
        if scene.world.sim_policy.mode != 0 {
            let mut lod: Buffer<U8> = ak_text_copy(utf8_bytes("SimulationLOD"));
            ak_prof_lod_metrics(&mut lod,ak_prof_lod_snapshot(&scene.world),false);
            push(&mut lod,U8(10)); os_console(slice(&lod,0,len(&lod)),false);
        }
        if len(&scene.world.regions) == 0 { return; }
        let a: AkSimRegionStats = scene.world.simulation.stats;
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("SimulationRegions"));
        ak_player_metric(&mut line,utf8_bytes(" sources="),cast<U64>(a.sources));
        ak_player_metric(&mut line,utf8_bytes(" active="),cast<U64>(a.active));
        ak_player_metric(&mut line,utf8_bytes(" dormant="),cast<U64>(a.dormant));
        ak_player_metric(&mut line,utf8_bytes(" woken="),cast<U64>(a.woken));
        ak_player_metric(&mut line,utf8_bytes(" suspended="),cast<U64>(a.suspended));
        ak_player_metric(&mut line,utf8_bytes(" tests="),cast<U64>(a.tests));
        let n: USize = len(&scene.characters.field.patches);
        ak_player_metric(&mut line,utf8_bytes(" remoteCollision="),cast<U64>(saturating_sub(n,scene.characters.field.visible)));
        ak_player_metric(&mut line,utf8_bytes(" collisionOverflow="),cast<U64>(scene.characters.field.overflow));
        push(&mut line,U8(10)); os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_stream_info(state: &AkResidency) -> Unit {
        let grid: AkPartitionStats = state.grid.stats;
        let io: AkStreamingStats = state.stream.stats;
        let resources: AkResourceStats = state.stream.manager.stats;
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("WorldPartition"));
        ak_player_metric(&mut line,utf8_bytes(" populated="),cast<U64>(grid.populated));
        ak_player_metric(&mut line,utf8_bytes(" active="),cast<U64>(grid.active));
        ak_player_metric(&mut line,utf8_bytes(" preloaded="),cast<U64>(grid.resident));
        ak_player_metric(&mut line,utf8_bytes(" queued="),cast<U64>(grid.queued));
        ak_player_metric(&mut line,utf8_bytes(" meshes="),cast<U64>(len(&state.bound)));
        if grid.origins != 0 {
            ak_player_metric(&mut line,utf8_bytes(" streamSources="),cast<U64>(grid.origins));
            ak_player_metric(&mut line,utf8_bytes(" sharedCells="),cast<U64>(grid.shared));
            ak_player_metric(&mut line,utf8_bytes(" retainedCells="),cast<U64>(grid.retained));
            ak_player_metric(&mut line,utf8_bytes(" activated="),cast<U64>(grid.activated));
            ak_player_metric(&mut line,utf8_bytes(" evicted="),cast<U64>(grid.evicted));
        }
        ak_player_metric(&mut line,utf8_bytes("\nStreaming updates="),state.stream.frame);
        ak_player_metric(&mut line,utf8_bytes(" loaded="),io.loaded);
        ak_player_metric(&mut line,utf8_bytes(" shared="),io.shared);
        ak_player_metric(&mut line,utf8_bytes(" cancelled="),io.cancelled);
        ak_player_metric(&mut line,utf8_bytes(" failed="),io.failed);
        ak_player_metric(&mut line,utf8_bytes(" blocked="),cast<U64>(io.blocked));
        ak_player_metric(&mut line,utf8_bytes(" readBytes="),io.read);
        ak_player_metric(&mut line,utf8_bytes("\nResources live="),cast<U64>(resources.live));
        ak_player_metric(&mut line,utf8_bytes(" pending="),cast<U64>(resources.pending));
        ak_player_metric(&mut line,utf8_bytes(" released="),resources.released);
        ak_player_metric(&mut line,utf8_bytes(" residentBytes="),resources.bytes);
        ak_player_metric(&mut line,utf8_bytes(" peakBytes="),resources.peak);
        ak_player_metric(&mut line,utf8_bytes(" stagingPeakBytes="),state.stream.manager.memory.stats.peak);
        ak_player_metric(&mut line,utf8_bytes(" arenaPeakBytes="),cast<U64>(state.scratch.peak));
        if state.library.ground.active && state.library.ground.streamed {
            let w: &AkGroundWindow = &state.library.ground.window;
            ak_player_metric(&mut line,utf8_bytes("\nTerrain sampled="),w.sampled);
            ak_player_metric(&mut line,utf8_bytes(" parallel="),w.parallel_);
            ak_player_metric(&mut line,utf8_bytes(" prefetched="),w.prepared);
            ak_player_metric(&mut line,utf8_bytes(" reused="),w.reused);
            ak_player_metric(&mut line,utf8_bytes(" rebuilt="),w.rebuilt);
            ak_player_metric(&mut line,utf8_bytes(" baked="),w.baked);
            if grid.origins != 0 {
                ak_player_metric(&mut line,utf8_bytes(" extraTiles="),cast<U64>(state.library.ground.extra));
                ak_player_metric(&mut line,utf8_bytes(" clippedTiles="),cast<U64>(state.library.ground.clipped));
                ak_player_metric(&mut line,utf8_bytes(" remoteBuilt="),state.library.ground.remote_built);
                ak_player_metric(&mut line,utf8_bytes(" remoteReused="),state.library.ground.remote_reused);
            }
            ak_player_metric(&mut line,utf8_bytes(" adopted="),w.adopted);
            ak_player_metric(&mut line,utf8_bytes(" pending="),cast<U64>(len(&w.flight)));
        }
        ak_player_metric(&mut line,utf8_bytes("\nAFE frames="),state.costs.total);
        ak_player_metric(&mut line,utf8_bytes(" p95ns="),ak_frame_percentile(&state.costs,95));
        ak_player_metric(&mut line,utf8_bytes(" p99ns="),ak_frame_percentile(&state.costs,99));
        ak_player_metric(&mut line,utf8_bytes(" peakNs="),state.costs.maximum);
        ak_player_metric(&mut line,utf8_bytes(" overBudget="),state.costs.misses);
        ak_player_metric(&mut line,utf8_bytes(" pressure="),cast<U64>(state.costs.load));
        ak_player_metric(&mut line,utf8_bytes(" grain="),cast<U64>(state.library.workers.grain));
        ak_player_metric(&mut line,utf8_bytes(" simd="),cast<U64>(simd_cpu_profile()));
        push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn ak_player_media_info(media: &AkMediaState) -> Unit {
        let mut msg: Buffer<U8> = ak_text_copy(utf8_bytes("audio frames="));
        ak_text_unsigned(&mut msg,media.frames);
        ak_text_append(&mut msg,utf8_bytes(" clips=")); ak_text_unsigned(&mut msg,cast<U64>(len(&media.mixer.bank.clips)));
        ak_text_append(&mut msg,utf8_bytes(" voices=")); ak_text_unsigned(&mut msg,cast<U64>(media.mixer.active));
        ak_text_append(&mut msg,utf8_bytes(" starts=")); ak_text_unsigned(&mut msg,media.mixer.started);
        ak_text_append(&mut msg,utf8_bytes(" stolen=")); ak_text_unsigned(&mut msg,media.mixer.stolen);
        ak_text_append(&mut msg,utf8_bytes(" rejected=")); ak_text_unsigned(&mut msg,media.mixer.rejected);
        ak_text_append(&mut msg,utf8_bytes(" limited=")); ak_text_unsigned(&mut msg,media.mixer.limited);
        ak_text_append(&mut msg,utf8_bytes(" timeline=")); ak_text_unsigned(&mut msg,media.cursor);
        ak_text_append(&mut msg,utf8_bytes(" markers=")); ak_text_unsigned(&mut msg,media.markers);
        push(&mut msg,10); os_console(slice(&msg,0,len(&msg)),false);
    }

    fn ak_player_run(scene: &mut AkScene, game: &mut AkGameState, media: &mut AkMediaState, source: &mut AkAssetSource, state: &mut AkResidency,
        settings: &AkProjectSettings, renderer: U8, report: Bool, args: &AkPlayerArgs, u: &mut AkPlayerUser, flow: &mut AkFlow, stage: &mut AkLevelStage,
        profile: &mut AkProfile) -> I32 {
        let mut hud: AkHud = zero<AkHud>();
        media.mixer.live = true;
        let mut images: AkRenderStore = zero<AkRenderStore>();
        if len(&scene.world.widgets) != 0 { images = ak_render_ui(&scene.world,source); }
        if images.issue.status != 0 { ak_player_error(utf8_bytes("UI image"),slice(&images.issue.path,0,len(&images.issue.path)),images.issue.status,0); return 1; }
        let width: USize = ak_user_width(&u.preferences); let height: USize = width*9/16;
        let mut caption: Utf8 = "AK Engine";
        if args.walk { caption = "Alderwater  |  AK Engine"; }
        let window: Window = window_open(caption,width,height);
        if len(&args.title) != 0 && os_path_separator(U8(92)) {
            unsafe {
                let info: Array<USize,5> = window_surface(&window);
                ak_install_title(info[2],slice(&args.title,0,len(&args.title)));
            }
        }
        window_key_events(&window);
        let mut pointer: AkWalkPointer = ak_walk_pointer(&window,args.walk);
        let mut walker: AkWalkState = ak_walk_bind(args.walk,&*scene,u.view);
        let mut gpu: Bool = renderer >= 3;
        let mut swap: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let mut physics_: AkVkPhysics = zero<AkVkPhysics>();
        let mut size: VkExtent2D = VkExtent2D(cast<U32>(width),cast<U32>(height));
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if gpu {
            unsafe {
                let surface: Array<USize,5> = window_surface(&window);
                let opened: AkVkStatus = ak_vk_window_open(&mut swap,surface,&state.library);
                if opened.result != 0 {
                    ak_player_vulkan_error(opened);
                    if args.renderer != 0 || u.preferences.value[1] != 0 { return 1; }
                    os_console(utf8_bytes("Project Vulkan renderer unavailable. Using software rendering.\n"),true);
                    gpu = false;
                } else {
                    let live: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
                    live.limit = settings.frames_in_flight;
                    size = VkExtent2D(cast<U32>(surface[3]),cast<U32>(surface[4]));
                }
            }
        }
        if !gpu { assert(ak_frame_resize(&mut frame,width,height)); }
        let mut camera: AkRasterCamera = ak_shot_camera(&scene.world,width,height,settings.reversed_z,state.library.canvas_time);
        ak_player_camera(&mut camera,u.view);
        let clock: AkClockConfig = ak_clock_config(settings.clock);
        let mut timing: AkFrameTiming = ak_clock_reset(clock);
        let mut pad_device: AkPadDevice = zero<AkPadDevice>();
        let mut controls: AkControlState = zero<AkControlState>();
        let frame_wait: AkFrameWait = ak_frame_wait_open();
        let mut next_draw: U64 = 0;
        let mut animated_view: Bool = false;
        let mut input: AkInputState = zero<AkInputState>();
        let mut previous: U64 = os_monotonic_ns();
        let mut redraw: Bool = true;
        let mut visible: Bool = size.width != 0 && size.height != 0;
        let mut controlled: USize = ak_character_controlled(&scene.characters,&scene.physics);
        let mut following: Bool = controlled < len(&scene.physics.bodies);
        let mut players: Buffer<AkEntityId> = ak_simulation_players(&scene.world);
        let mut initial_tick: F64 = floor(state.library.canvas_time/clock.fixed_delta+0.5);
        let mut sequence: Bool = false;
        if flow.mode == 1 && !u.menu.open { ak_pause_open(u,0); }
        for i in 0..len(&scene.world.order) {
            if scene.world.entities[cast<USize>(scene.world.order[i])-1].shot.enabled { sequence = true; break; }
        }
        // Terrain can finish streaming in either the simulation or the draw tick.
        // Only a material generation change needs a descriptor/atlas refresh.
        let mut ground_generation: U64 = state.library.generation;
        while true {
            let frame_start: U64 = os_monotonic_ns();
            if gpu && (profile.total != 0 || !redraw) {
                unsafe {
                    let poll: AkVkStatus = ak_vk_window_poll(resource_get_mut(&mut swap[0]),profile,flow.mode == 6);
                    if poll.result != 0 && poll.result != 2 && poll.result != 1 { ak_player_vulkan_error(poll); return 1; }
                    if !redraw && ak_vk_window_refine(resource_get(&swap[0])) { redraw = true; }
                }
            }
            if flow.mode == 6 {
                if gpu { ak_vk_physics_report(&physics_); ak_vk_window_store(resource_get(&swap[0])); }
                return 0;
            }
            let level_start: U64 = ak_prof_start(&*profile);
            let last_progress: U32 = flow.progress;
            let last_mode: U32 = flow.mode;
            ak_level_pump(flow,stage,source,settings,slice(&args.scripts,0,len(&args.scripts)),len(&args.title) != 0,false,false);
            if flow.mode == 2 && flow.phase == 5 {
                if !ak_level_commit(flow,stage,scene,game,media,state,&mut images,u,clock.fixed_delta) { ak_player_script_error(&*game); return 1; }
                controlled = ak_character_controlled(&scene.characters,&scene.physics);
                following = controlled < len(&scene.physics.bodies);
                walker = ak_walk_bind(args.walk,&*scene,u.view);
                players = ak_simulation_players(&scene.world);
                sequence = false;
                for i in 0..len(&scene.world.order) {
                    if scene.world.entities[cast<USize>(scene.world.order[i])-1].shot.enabled { sequence = true; break; }
                }
                camera = ak_shot_camera(&scene.world,width,height,settings.reversed_z,0.0);
                if visible { camera.tangent_x = camera.tangent_y*cast<F32>(size.width)/cast<F32>(size.height); }
                initial_tick = 0.0; timing = ak_clock_reset(clock); previous = os_monotonic_ns();
                hud = zero<AkHud>(); ak_control_reset(&mut controls,&mut input);
                frame.akari.history.frame = 0; frame.film = zero<AkFilmScreen>();
                if gpu {
                    unsafe {
                        let device: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
                        if len(&device.swap) != 0 { device.swap[0].dirty = true; }
                        device.budget = zero<AkFilmBudget>(); device.last_frame = 0;
                    }
                }
            }
            if !ak_flow_notify(flow,&mut game.host) { return 1; }
            if last_mode != flow.mode || (flow.mode == 2 && last_progress != flow.progress) {
                redraw = true; hud.dirty = true; next_draw = 0;
            }
            ak_prof_end(profile,0,level_start);
            let stream_start: U64 = ak_prof_start(&*profile);
            ak_jobs_prepare(&mut state.library.workers,args.workers,ak_cut_work(game.arsenal.cutting,len(&scene.world.order)));
            state.library.policy = args.gpu;
            if ak_residency_update(state,source,&scene.world,camera.position,false) {
                redraw = true;
                if gpu && state.textures_changed {
                    unsafe {
                        let device: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
                        if len(&device.swap) != 0 { device.swap[0].reload_textures = true; }
                    }
                }
                if report { ak_player_stream_info(state); }
            }
            if ak_player_stream_error(state) { return 1; }
            ak_prof_end(profile,1,stream_start);
            let running: Bool = visible && !input.unfocused && !u.menu.open && flow.mode == 0 && flow.rate > 0.0;
            if running && (animated_view || (profile.visible && !profile.frozen)) { redraw = true; }
            if u.toast != 0 && frame_start >= u.until { u.toast = 0; redraw = true; hud.dirty = true; }
            if visible && !redraw && !camera.canvas && ak_ground_tiles_ready(&state.library) { redraw = true; }
            if redraw && visible && frame_start >= next_draw {
                let ui_start: U64 = ak_prof_start(&*profile);
                let overlay: Bool = u.menu.open || u.toast != 0 || flow.mode >= 2;
                if len(&scene.world.widgets) != 0 || overlay || profile.visible || hud.layer.bounds.w != 0 {
                    if overlay || profile.visible { hud.dirty = true; }
                    if !ak_ui_layout(&mut hud,&scene.world,cast<USize>(size.width),cast<USize>(size.height),0,true) { return 1; }
                    ak_ui_paint(&mut hud,&scene.world,&images.library);
                    if flow.mode >= 2 { ak_flow_paint(&mut hud,&*flow); }
                    else if overlay { ak_user_paint(&mut hud,u,cast<USize>(size.width),cast<USize>(size.height)); }
                }
                ak_prof_end(profile,4,ui_start);
                if profile.visible { ak_prof_paint(&mut hud,&*profile); }
                let scene_post: AkPost = scene.world.post;
                let weather: AkWeather = scene.world.weather;
                scene.world.weather = ak_graphics_weather(&settings.graphics,weather);
                scene.world.post = ak_user_post(&u.preferences,ak_graphics_post(&settings.graphics,scene_post));
                let ground_start: U64 = ak_prof_start(&*profile);
                ak_ground_tick(&mut state.library,&scene.world,camera.position,!camera.canvas);
                ak_forest_sync(&mut scene.world,&state.library,camera.position);
                ak_ground_support_scene(&state.library,scene);
                ak_prof_end(profile,1,ground_start);
                if gpu {
                    // Present animated 3D views independently of the fixed simulation clock.
                    // Advance only the renderer within this tick. Physics, saves, input and
                    // audio continue to see the exact tick time and authoritative camera.
                    let post: AkPost = scene.world.post;
                    animated_view = !camera.canvas && (state.library.animated || camera.cut != 0 ||
                        (ak_film_active(post) && (post.values[13] > 0.0 || post.film[1] > 0.0 || post.film[8] > 0.0)));
                    let tick_time: F64 = state.library.canvas_time;
                    let mut view: AkRasterCamera = camera;
                    if animated_view && running && timing.accumulator > 0.0 {
                        state.library.canvas_time = tick_time+timing.accumulator;
                        if sequence && camera.cut != 0 {
                            view = ak_shot_camera(&scene.world,cast<USize>(size.width),cast<USize>(size.height),
                                settings.reversed_z,state.library.canvas_time);
                        }
                    }
                    if ground_generation != state.library.generation {
                        ground_generation = state.library.generation;
                        unsafe {
                            let streamer: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
                            if len(&streamer.swap) != 0 { streamer.swap[0].reload_textures = true; }
                        }
                    }
                    unsafe {
                        let drawn: AkVkStatus = ak_vk_window_draw_profile(resource_get_mut(&mut swap[0]),size,&scene.world,view,&state.library,renderer == 4,&hud.layer,profile);
                        state.library.canvas_time = tick_time;
                        if drawn.result == 0 { redraw = false; }
                        else if drawn.result != 1 && drawn.result != 2 && drawn.result != 1000001003 && drawn.result != -1000001004 {
                            scene.world.post = scene_post;
                            scene.world.weather = weather;
                            ak_player_vulkan_error(drawn);
                            return 1;
                        }
                    }
                } else {
                    if profile.active || frame.perf.serial != 0 { frame.perf = zero<AkPerfDraw>(); frame.perf.serial = ak_prof_serial(&*profile); }
                    if flow.mode < 2 { ak_raster_scene(&mut frame,&scene.world,camera,&state.library); }
                    ak_prof_draw(profile,&frame.perf);
                    let composite: U64 = ak_prof_start(&*profile);
                    ak_ui_compose(&mut frame,&hud.layer,0,0);
                    ak_prof_end(profile,4,composite);
                    let present: U64 = ak_prof_start(&*profile);
                    window_pixels(&window,&frame.pixels,frame.width,frame.height);
                    if profile.active { ak_prof_present(profile,os_monotonic_ns()); }
                    ak_prof_end(profile,12,present);
                    redraw = false;
                }
                scene.world.post = scene_post;
                scene.world.weather = weather;
                let interval: U64 = ak_user_interval(&u.preferences);
                if !redraw || profile.current.status == 2 {
                    if profile.active && !profile.frozen { profile.current.limit_ns = interval; }
                    ak_prof_stream(profile,&*state); ak_prof_regions(profile,&scene.world);
                    ak_prof_ai(profile,&game.ai); ak_prof_spatial(profile,&scene.physics,&game.ai); ak_prof_commit(profile,1);
                }
                if !redraw {
                    next_draw = saturating_add(frame_start,interval);
                    ak_frame_sample(&mut state.costs,saturating_sub(os_monotonic_ns(),frame_start));
                    if report && state.costs.total%120 == 0 {
                        ak_player_stream_info(state); ak_player_region_info(&*scene); ak_player_forest_info(&scene.world.foliage);
                        ak_player_spatial_info(&scene.physics,&game.ai);
                    }
                }
            }
            let mut timeout: USize = 8;
            if u.menu.open || input.unfocused || !visible { timeout = 16; }
            if gpu && redraw && visible && frame_start >= next_draw { timeout = 1; }
            let was_open: Bool = u.menu.open;
            let modal: Bool = flow.mode >= 2;
            let mut wake: U64 = 0;
            let mut wait_kind: USize = 2;
            if running {
                wake = ak_frame_tick_deadline(previous,timing,flow.rate);
                // A ready view may draw again before the next tick. A failed
                // swapchain attempt still keeps its short retry delay.
                if !redraw && animated_view && next_draw <= frame_start { timeout = 0; }
                if (redraw || animated_view) && next_draw > frame_start && (wake == 0 || next_draw < wake) {
                    wake = next_draw; wait_kind = 1;
                }
            }
            let old_port: U32 = controls.port;
            let wait_serial: U64 = ak_prof_serial(&*profile);
            let wait_start: U64 = ak_prof_clock(wait_serial);
            for i in 0..256 {
                if u.menu.request != 0 { break; }
                let event: Array<U64,4> = ak_frame_poll(&window,&frame_wait,timeout,wake);
                if timeout != 0 { ak_prof_pacing(profile,wait_serial,wait_kind,wait_start); }
                timeout = 0;
                if event[0] == 0 { break; }
                if event[0] == 1 { flow.mode = 6; break; }
                if event[0] == 10 && event[2] == 0 && !input.unfocused && !u.menu.open && !modal &&
                    ak_prof_key(profile,cast<U32>(event[1]),len(&args.trace) != 0) {
                    hud.dirty = true; redraw = true; next_draw = 0; continue;
                }
                if event[0] == 12 || event[0] == 13 {
                    ak_control_reset(&mut controls,&mut input);
                    controls.port = 0; u.menu.drag = false; previous = os_monotonic_ns();
                }
                if modal && event[0] != 6 && event[0] != 7 && event[0] != 12 && event[0] != 13 {
                    if input.unfocused || !visible { continue; }
                    if event[0] == 10 && event[2] == 0 && ak_flow_keypress(flow,cast<U32>(event[1])) { redraw = true; break; }
                    if event[0] == 2 && event[3] == 1 && event[1] < 2147483647 && event[2] < 2147483647 &&
                        ak_flow_pointer(flow,cast<USize>(size.width),cast<USize>(size.height),cast<I32>(event[1]),cast<I32>(event[2])) {
                        redraw = true; break;
                    }
                    continue;
                }
                if event[0] == 3 { ak_control_pointer(&mut controls,&mut input,&event); }
                if u.menu.open && event[0] != 6 && event[0] != 7 && event[0] != 12 && event[0] != 13 {
                    if !input.unfocused && ak_pause_event(u,&event,ak_pause_layout(cast<USize>(size.width),cast<USize>(size.height))) {
                        redraw = true;
                    }
                    if !u.menu.open || u.menu.request != 0 { break; }
                    continue;
                }
                if len(&scene.world.widgets) != 0 {
                    let mut used: Bool = false;
                    if visible && (event[0] == 2 || event[0] == 3 || event[0] == 4 || event[0] == 8) {
                        if !ak_ui_layout(&mut hud,&scene.world,cast<USize>(size.width),cast<USize>(size.height),0,true) { return 1; }
                        let mut x: I32 = -1; let mut y: I32 = -1;
                        if event[1] < 2147483647 && event[2] < 2147483647 { x = cast<I32>(event[1]); y = cast<I32>(event[2]); }
                        used = ak_ui_pointer(&mut hud,&mut game.host,&mut scene.world,event[0],x,y,event[3]);
                    } else { used = ak_ui_key(&mut hud,&mut game.host,&mut scene.world,&event,ak_input_modifiers(&input)); }
                    if hud.dirty { redraw = true; }
                    if used && event[0] != 11 { continue; }
                }
                if event[0] == 10 && event[1] == 0x1ff1b && event[2] == 0 && !input.unfocused {
                    ak_pause_open(u,0); redraw = true; break;
                }
                ak_input_event(&mut input,&event);
                if event[0] != 3 && (event[0] != 4 || !walker.enabled || len(&pointer.owners) == 0) {
                    ak_control_pointer(&mut controls,&mut input,&event);
                }
                if event[0] == 6 {
                    visible = event[1] > 0 && event[2] > 0;
                    size = VkExtent2D(cast<U32>(event[1]),cast<U32>(event[2]));
                    if visible { camera.tangent_x = camera.tangent_y*cast<F32>(size.width)/cast<F32>(size.height); }
                    if gpu {
                        redraw = visible;
                    } else if visible && ak_frame_resize(&mut frame,cast<USize>(event[1]),cast<USize>(event[2])) {
                        camera.tangent_x = camera.tangent_y * cast<F32>(frame.width) / cast<F32>(frame.height);
                        redraw = true;
                    }
                }
                if event[0] == 7 { redraw = true; }
            }
            if flow.mode == 6 { continue; }
            let now: U64 = os_monotonic_ns();
            ak_walk_pointer_tick(&mut pointer,&mut controls,size,
                walker.enabled && !modal && !u.menu.open && visible && !input.unfocused && flow.mode == 0);
            let sample: AkPadSample = ak_pad_poll(&mut pad_device,u.preferences.value[17],now);
            ak_control_pad(&mut controls,sample,u.preferences.value[13],visible && !input.unfocused);
            if modal {
                if flow.mode == last_mode && controls.edges != 0 {
                    for i in 0..24 {
                        if (controls.edges & (U32(1) << cast<U32>(i))) != 0 &&
                            ak_flow_keypress(flow,0x40000+cast<U32>(i)) { redraw = true; break; }
                    }
                }
                if flow.mode < 2 { ak_control_reset(&mut controls,&mut input); }
                controls.edges = 0;
                if redraw { hud.dirty = true; next_draw = 0; }
                previous = now; continue;
            }
            u.menu.port = sample.port;
            if u.menu.open {
                if controls.edges != 0 && was_open && u.menu.request == 0 { ak_pause_pad(u,controls.edges); redraw = true; }
                if controls.port != old_port { redraw = true; }
                controls.edges = 0;
            } else if !was_open && u.menu.request == 0 && (controls.edges & 128) != 0 { ak_pause_open(u,0); redraw = true; }
            if was_open != u.menu.open {
                if u.menu.open { flow.mode = 1; } else { flow.mode = 0; }
                ak_control_reset(&mut controls,&mut input);
                hud.capture = 0; hud.held = 0; hud.hover = 0; hud.focus = 0; hud.invalid = true; hud.dirty = true;
                ak_preferences_mixer(&u.preferences,&mut media.mixer);
                previous = now; next_draw = 0; redraw = true;
            }
            if u.menu.request == 15 { flow.mode = 6; continue; }
            if u.menu.request == 16 || u.menu.request == 17 {
                let mut order: U32 = 334;
                if u.menu.request == 17 { order = 336; }
                u.menu = zero<AkPause>(); flow.mode = 0;
                ak_flow_command(flow,order); redraw = true; next_draw = 0; continue;
            }
            if u.menu.request != 0 {
                let op: U32 = u.menu.request; u.menu.request = 0;
                u.view = AkSaveView(state.library.canvas_time,true,camera.position,camera.view,camera.tangent_y);
                let ok: Bool = ak_player_slot(op,&*flow,args,source,u,scene,game,media,clock.fixed_delta);
                if ok && op > 7 {
                    ak_flow_cancel(flow); flow.mode = 0; flow.rate = 1.0;
                    initial_tick = floor(u.view.time/clock.fixed_delta+0.5); state.library.canvas_time = u.view.time; timing = ak_clock_reset(clock);
                    camera = ak_shot_camera(&scene.world,cast<USize>(size.width),cast<USize>(size.height),settings.reversed_z,u.view.time);
                    ak_player_camera(&mut camera,u.view);
                    if walker.enabled {
                        let rel: AkVec3 = ak_world_relative(camera.position,scene.physics.bodies[walker.body].position,1024.0);
                        walker.drop = ak_math_clamp(walker.standing-rel.y,0.0,walker.range_);
                        ak_walk_shape(scene,walker);
                    }
                    for i in 0..len(&scene.world.order) { ak_partition_track(&mut state.grid,&scene.world,ak_ecs_id_at(&scene.world,i)); }
                    hud.invalid = true; hud.capture = 0; hud.hover = 0; hud.held = 0; hud.focus = 0;
                    ak_control_reset(&mut controls,&mut input);
                    frame.akari.history.frame = 0; frame.film = zero<AkFilmScreen>();
                    if gpu {
                        unsafe {
                            let device_: &mut AkVkWindow = resource_get_mut(&mut swap[0]);
                            if len(&device_.swap) != 0 {
                                for slot in 0..len(&device_.swap[0].frames) {
                                    let target: &mut AkVkDeferredFrame = resource_get_mut(&mut device_.swap[0].frames[slot]);
                                    target.akari.history.frame = 0; target.post.clock.history.frame = 0;
                                }
                            }
                        }
                    }
                }
                previous = os_monotonic_ns(); hud.dirty = true; next_draw = 0; redraw = true; continue;
            }
            if u.menu.open || !visible || input.unfocused { previous = now; continue; }
            if ak_control_widgets(&mut controls,&u.preferences,&mut hud,&mut game.host,&mut scene.world) { redraw = true; }
            let delta: F64 = cast<F64>(saturating_sub(now,previous)) / 1000000000.0;
            previous = now;
            timing = ak_clock_begin(timing,clock,delta*flow.rate);
            while timing.pending > 0 {
                let c: AkControls = ak_control_evaluate(&controls,&input,&u.preferences);
                let actions: AkInputActions = c.buttons;
                if ak_input_triggered(actions.pressed,40) || ak_input_triggered(actions.pressed,41) {
                    u.menu.request = 7; if ak_input_triggered(actions.pressed,41) { u.menu.request = 14; }
                    ak_control_finish(&mut controls,&mut input,actions.active); break;
                }
                let sim_start: U64 = ak_prof_start(&*profile);
                let mut motion: AkPlayerMotion = ak_player_motion(c,clock.fixed_delta);
                if camera.canvas && len(&players) != 0 {
                    motion.x = 0.0;
                    motion.z = 0.0;
                    if ak_simulation_sprite_axes(scene,&players,c.x,c.z,clock.fixed_delta) {
                        for i in 0..len(&players) { ak_partition_track(&mut state.grid,&scene.world,players[i]); }
                        redraw = true;
                    }
                }
                if len(&scene.physics.bodies) != 0 || len(&scene.world.tree) != 0 || scene.world.foliage.active ||
                    scene.world.sim_policy.mode != 0 || ak_game_active(&*game) {
                    let mut before: AkWorldPosition = zero<AkWorldPosition>();
                    let mut command: AkCharacterInput = zero<AkCharacterInput>();
                    if following { before = scene.physics.bodies[controlled].position; }
                    if following || game.controlled || len(&game.host.instances) != 0 {
                        if walker.enabled {
                            let old: F32 = walker.drop;
                            command = ak_walk_command(scene,&mut walker,&mut camera,c,clock.fixed_delta);
                            if old != walker.drop || motion.yaw != 0.0 || motion.pitch != 0.0 { redraw = true; }
                            motion = zero<AkPlayerMotion>();
                        } else { command = ak_simulation_controls(camera,c); }
                        motion.x = 0.0;
                        motion.y = 0.0;
                        motion.z = 0.0;
                    }
                    game.host.pressed = actions.pressed; game.host.held = actions.active;
                    if len(&scene.world.regions) != 0 || ak_nav_tiled(&scene.world) {
                        if ak_ground_tick(&mut state.library,&scene.world,camera.position,!camera.canvas) { redraw = true; }
                        ak_forest_sync(&mut scene.world,&state.library,camera.position);
                        ak_ground_support_scene(&state.library,scene);
                    }
                    if args.fracture_show { ak_player_fracture_show(&*scene,game,clock.fixed_delta); }
                    if len(&scene.world.grains.events) != 0 { redraw = true; }
                    scene.world.grains.gpu = gpu && !camera.canvas && game.arsenal.cutting;
                    if gpu && !camera.canvas && ak_vk_physics_needed(&*game) {
                        let live: &AkVkWindow = resource_get(&swap[0]);
                        ak_vk_physics_open(&mut physics_,&live.loader.api,resource_get(&live.device),&*game);
                        if len(&live.swap) != 0 && live.swap[0].rubble_cache.piles &&
                            live.swap[0].rubble_cache.session == scene.world.grains.rubble.session {
                            physics_.solver.feedback = live.swap[0].rubble_cache.handle_;
                        }
                    }
                    if !ak_player_physics_step(&mut physics_,scene,game,command,clock.fixed_delta,&state.library.workers) { return 1; }
                    if scene.world.foliage.active { redraw = true; }
                    if report && len(&game.events) != 0 { ak_player_game_info(&*game,len(&scene.world.pieces)); }
                    if game.camera.index != 0 {
                        let eye: AkRasterCamera = ak_raster_camera(&scene.world,1,1,settings.reversed_z);
                        camera.position = eye.position;
                        camera.view = eye.view;
                        motion = zero<AkPlayerMotion>();
                    } else if walker.enabled {
                        ak_walk_eye(&*scene,walker,&mut camera);
                        scene.characters.controllers[walker.controller].config.speed = walker.speed;
                    } else if following {
                        let offset: AkVec3 = ak_world_relative(scene.physics.bodies[controlled].position,before,1024.0);
                        camera.position = ak_world_add_offset(camera.position,offset,1024.0);
                    }
                    if game.changed || ak_physics_write_jobs(&scene.physics,&mut scene.world,&state.library.workers,&mut game.jobs) {
                        ak_player_track_game(state,&*scene,&*game);
                        ak_player_stream_bodies(state,&*scene);
                        redraw = true;
                    }
                    ak_prof_ecs(profile,game.jobs);
                }
                if ak_player_move(&mut camera,motion) { redraw = true; }
                ak_control_finish(&mut controls,&mut input,actions.active);
                timing = ak_clock_consume(timing,clock);
                state.library.canvas_time = (initial_tick+cast<F64>(timing.tick))*clock.fixed_delta;
                if sequence {
                    let shot: AkRasterCamera = ak_shot_camera(&scene.world,cast<USize>(size.width),cast<USize>(size.height),settings.reversed_z,state.library.canvas_time);
                    if shot.cut != 0 {
                        camera = shot;
                        if !gpu { camera.tangent_x = camera.tangent_y*cast<F32>(frame.width)/cast<F32>(frame.height); }
                        redraw = true;
                    }
                }
                ak_prof_end(profile,2,sim_start);
                let media_start: U64 = ak_prof_start(&*profile);
                let revision: U64 = scene.world.ui_revision;
                if !ak_media_advance(media,&mut scene.world,&mut game.host,camera,clock.fixed_delta) { return 1; }
                ak_prof_end(profile,3,media_start);
                if revision != scene.world.ui_revision { redraw = true; }
                u.menu.request = ak_player_request(game,&u.preferences);
                flow.ticks = flow.ticks+1;
                if ak_flow_script(flow,&mut game.host) && flow.mode != 0 {
                    u.menu.request = 0;
                    if flow.mode == 1 { ak_pause_open(u,0); }
                    ak_control_reset(&mut controls,&mut input);
                    hud.capture = 0; hud.held = 0; hud.hover = 0; hud.focus = 0;
                    hud.invalid = true; hud.dirty = true; redraw = true; next_draw = 0; break;
                }
                if u.menu.request != 0 { break; }
                let active_post: AkPost = ak_user_post(&u.preferences,ak_graphics_post(&settings.graphics,scene.world.post));
                if state.library.animated || (ak_film_active(active_post) &&
                    (active_post.values[13] > 0.0 || active_post.film[1] > 0.0 || active_post.film[8] > 0.0)) { redraw = true; }
            }
        }
    }

    fn ak_player_data(args: &AkPlayerArgs, source: &mut AkAssetSource, active: &Buffer<U8>) -> OsRead {
        let scene: Slice<U8> = slice(active,0,len(active));
        if len(&args.package_) == 0 { return os_file_read(scene,536870912); }
        let logical: Buffer<U8> = ak_asset_reference(utf8_bytes(""),scene);
        return ak_asset_source_read(source,slice(&logical,0,len(&logical)),536870912);
    }

    fn ak_player_profile(args: &AkPlayerArgs, u: &mut AkPlayerUser, settings: Slice<U8>, key: U64) -> Unit {
        let mut directory: Buffer<U8> = ak_text_copy(slice(&args.directory,0,len(&args.directory)));
        if len(&directory) == 0 {
            if len(&args.package_) != 0 { directory = ak_preferences_directory(slice(&args.package_,0,len(&args.package_))); }
            else { directory = ak_preferences_directory(settings); }
        }
        let profile: I32 = ak_user_init(u,slice(&directory,0,len(&directory)),key);
        if profile == 1 { os_console(utf8_bytes("Player profile recovered from backup\n"),true); }
        else if profile != 0 && profile != 2 { os_console(utf8_bytes("Player profile unavailable, using defaults\n"),true); }
    }

    fn ak_player_load(args: &AkPlayerArgs, source: &mut AkAssetSource, u: &mut AkPlayerUser, dt: F64, settings: Slice<U8>) -> AkSceneLoad {
        let data_: OsRead = ak_player_data(args,source,&u.scene_path);
        if data_.status != 0 { return AkSceneLoad(zero<AkScene>(),data_.status,0); }
        let bytes: Slice<U8> = slice(&data_.bytes,0,len(&data_.bytes));
        ak_player_profile(args,u,settings,ak_archive_hash(bytes)^bits(dt));
        return ak_scene_parse(bytes);
    }

    fn ak_player_archive(path: Slice<U8>, load_: Bool, args: &AkPlayerArgs, source: &mut AkAssetSource,
        u: &mut AkPlayerUser, s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, dt: F64) -> I32 {
        if !load_ { return ak_save_write(path,u.key,s,g,media,u.view); }
        let data_: OsRead = ak_player_data(args,source,&u.scene_path);
        if data_.status != 0 { return -84; }
        let bytes: Slice<U8> = slice(&data_.bytes,0,len(&data_.bytes));
        if (ak_archive_hash(bytes)^bits(dt)) != u.key { return -84; }
        let result: I32 = ak_save_load(path,u.key,bytes,source,s,g,media,&mut u.view);
        if len(&args.title) != 0 { g.host.poll_at = U64(18446744073709551615); }
        return result;
    }

    fn ak_player_slot(op: U32, flow: &AkFlow, args: &AkPlayerArgs, source: &mut AkAssetSource,
        u: &mut AkPlayerUser, s: &mut AkScene, g: &mut AkGameState, media: &mut AkMediaState, dt: F64) -> Bool {
        let path: Buffer<U8> = ak_user_slot(&*u,cast<USize>((op-1)%7));
        let name: Slice<U8> = slice(&path,0,len(&path));
        let load_: Bool = op > 7;
        let mut status: I32 = ak_player_archive(name,load_,args,source,u,s,g,media,dt);
        if !load_ && status == 0 { status = ak_resume_commit(flow,&*u,cast<USize>(op-1)); }
        let ok: Bool = status == 0 || (load_ && status == 1);
        let mut notice: U32 = 6;
        if !ok {
            notice = 11; if load_ { notice = 12; }
            ak_player_error(utf8_bytes("Game slot"),name,status,0);
        } else if load_ {
            u.menu.open = false; notice = 14; if status == 1 { notice = 13; }
        }
        if u.menu.open {
            u.menu.notice = notice;
            if u.menu.tab == 5 { ak_pause_scan(u); }
        } else {
            u.toast = notice; u.until = os_monotonic_ns()+2200000000;
        }
        return ok;
    }

    fn ak_player_request(game: &mut AkGameState, p: &AkPreferences) -> U32 {
        let op: U32 = game.host.slot_request; game.host.slot_request = 0;
        if op != 0 { return op; }
        if p.value[18] != 0 {
            for i in 0..len(&game.events) { if game.events[i].kind == 10 { return 1; } }
        }
        return 0;
    }
    fn ak_player_camera(camera: &mut AkRasterCamera, view: AkSaveView) -> Unit {
        if !view.free { return; }
        camera.position = view.position; camera.view = view.view;
        if camera.canvas && view.tangent >= 0.0005 && view.tangent <= 500000.0 {
            camera.tangent_x = (camera.tangent_x/camera.tangent_y)*view.tangent;
            camera.tangent_y = view.tangent;
        }
    }

    fn ak_player_vulkan_error(error: AkVkStatus) -> Unit {
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes(error.operation));
        ak_text_append(&mut message,utf8_bytes(" failed ("));
        ak_text_signed(&mut message,cast<I64>(error.result));
        ak_text_append(&mut message,utf8_bytes(")\n"));
        os_console(slice(&message,0,len(&message)),true);
    }

    fn ak_player_loading(f: &AkFlow, path: Slice<U8>) -> Bool {
        let mut hud: AkHud = zero<AkHud>();
        let world: AkWorld = zero<AkWorld>();
        let library: AkMeshLibrary = zero<AkMeshLibrary>();
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,1280,720) || !ak_ui_layout(&mut hud,&world,1280,720,0,true) { return false; }
        ak_ui_paint(&mut hud,&world,&library);
        ak_flow_paint(&mut hud,f);
        ak_ui_compose(&mut frame,&hud.layer,0,0);
        return ak_raster_save(&frame,path) == 0;
    }

    fn main() -> I32 {
        let mut profile: AkProfile = zero<AkProfile>();
        let mut trace: Buffer<U8> = buffer<U8>(0);
        let result: I32 = ak_player_main(&mut profile,&mut trace);
        if result == 0 && !ak_prof_save(&profile,slice(&trace,0,len(&trace))) { return 1; }
        return result;
    }

    fn ak_player_main(profile: &mut AkProfile, trace: &mut Buffer<U8>) -> I32 {
        let mut flow: AkFlow = zero<AkFlow>();
        let mut args: AkPlayerArgs = ak_player_args(&mut flow);
        if args.help || !args.valid {
            os_console(utf8_bytes("AKENGINE_PLAYER_ABI_1\nUsage: ak_player [scene.akscene|game.akpak] [--verify-game] [--list-levels] [--level scene.akscene] [--portable] [--project directory] [--pak path.akpak] [--assets directory] [--scripts module.akdlm] [--settings path.aksettings] [--save-settings path.aksettings] [--headless] [--walk] [--fracture-show] [--stream-stats] [--workers 0..16] [--shadow-pages 64..256] [--no-shadows] [--no-shadow-cache] [--no-pcss] [--no-contact-shadows] [--local-shadow-faces 6..64] [--forward-plus] [--rt|--rt-shadows|--rt-reflections] [--rt-distance 1..8192] [--rtgi] [--rtgi-rays 1..8] [--rtgi-history 1..64] [--no-restir] [--no-svgf] [--ddgi|--irradiance-probes|--reflection-probes] [--probe-spacing 1|2|4|8] [--probe-budget 1..256] [--no-probe-denoise] [--no-local-shadows] [--no-clustered] [--volume-slices 16..64] [--no-volumetrics] [--vt|--no-vt] [--vram-mb 1..8192] [--texture-upload-kb 67..65536] [--auto-quality|--target-fps 15..360] [--lod-error-px 0..8] [--visibility reference|cpu|shared|subgroup|auto] [--no-hiz] [--no-meshlets] [--no-mdi] [--profiler] [--profile trace.json] [--profile-frames count] [--frame-budget-us us] [--ticks count] [--at tick action] [--flow-stats] [--loading-frame image.bmp] [--audio-out mix.wav] [--ui-click name] [--save path.akscene] [--save-game path | --save-slot 0..6] [--load-game path | --load-slot 0..6 | --resume-slot 0..6] [--replay path.akreplay] [--user-dir directory] [--hold key] [--menu Main|Video|Audio|Controls|Gamepad|Saves] [--render path.bmp] [--renderer software|vulkan|vulkan-deferred|vulkan-hybrid|vulkan-forward-plus]\n"), !args.valid);
            if args.help && args.valid { return 0; }
            return 2;
        }
        if (args.verify || args.list_levels) && !args.has_ticks && !args.stream_stats && len(&args.image) == 0 &&
            len(&args.save) == 0 && len(&args.save_settings) == 0 && len(&args.save_game) == 0 && args.save_slot == 0 &&
            len(&args.load_game) == 0 && args.load_slot == 0 && len(&args.clicks) == 0 && args.menu == 0 && len(&args.orders) == 0 && !args.flow_stats && len(&args.loading_frame) == 0 { return 0; }
        profile.budget = args.budget;
        if len(&args.trace) != 0 || args.profiler {
            *trace = ak_text_copy(slice(&args.trace,0,len(&args.trace)));
            ak_prof_open(profile,args.budget); profile.visible = args.profiler;
        }
        let init: U64 = ak_prof_start(&*profile);
        let mut source: AkAssetSource = ak_asset_source_open(slice(&args.assets,0,len(&args.assets)),
            slice(&args.package_,0,len(&args.package_)));
        let settings_path: Buffer<U8> = ak_player_settings_path(&args);
        let config_path: Slice<U8> = slice(&settings_path,0,len(&settings_path));
        let mut config: AkSettingsLoad = AkSettingsLoad(ak_settings_default(),0,0,zero<AkSettingsReport>());
        if len(config_path) != 0 {
            config = ak_settings_load(config_path,len(&args.settings) == 0);
            ak_player_settings_diagnostics(config_path,&config);
        } else if len(&source.packages) != 0 && source.packages[0].status == 0 {
            let path: Slice<U8> = utf8_bytes("project.aksettings");
            let index: USize = ak_pak_find(&source.packages[0],path);
            if index < len(&source.packages[0].entries) {
                let content: OsRead = ak_pak_read(&mut source.packages[0],index,67108864);
                if content.status != 0 { ak_player_error(utf8_bytes("Packaged settings"),path,content.status,0); return 1; }
                config = ak_settings_parse(slice(&content.bytes,0,len(&content.bytes)));
                ak_player_settings_diagnostics(path,&config);
            }
        }
        if config.status != 0 { return 1; }
        let cli: AkGpuPolicy = args.gpu;
        args.gpu = ak_graphics_policy(&config.value.graphics,cli);
        let scene_path: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        if !ak_flow_open(&mut flow,&source,scene_path) { return 1; }
        let mut user: AkPlayerUser = zero<AkPlayerUser>();
        user.scene_path = ak_text_copy(scene_path);
        if args.resume {
            ak_player_profile(&args,&mut user,config_path,0);
            if !ak_resume_select(&mut flow,&mut user,args.load_slot-1) {
                os_console(utf8_bytes("Missing or invalid resume index\n"),true); return 1;
            }
        }
        let resume_key: U64 = user.key;
        let dt: F64 = config.value.clock.fixed_delta;
        let mut scene: AkScene = zero<AkScene>();
        let mut state: AkResidency = zero<AkResidency>();
        let mut game: AkGameState = zero<AkGameState>();
        let mut media: AkMediaState = zero<AkMediaState>();
        // Open the window before reading the first level. CLI snapshots and save restores
        // explicitly requesting initial scene data keep their synchronous ordering.
        let boot: Bool = ((!args.headless && !args.has_ticks && len(&args.image) == 0 && len(&args.save) == 0 &&
            len(&args.save_settings) == 0) || (len(&args.loading_frame) != 0 && len(&args.orders) == 0)) &&
            len(&args.load_game) == 0 && args.load_slot == 0 && len(&args.clicks) == 0 && args.menu == 0;
        if boot {
            ak_player_profile(&args,&mut user,config_path,0);
            let first: USize = flow.current;
            ak_flow_request(&mut flow,first,false,zero<AkScriptRef>());
            flow.back = 6;
        } else {
            let loaded: AkSceneLoad = ak_player_load(&args,&mut source,&mut user,dt,config_path);
            if loaded.status != 0 {
                ak_player_error(utf8_bytes("Scene"),slice(&user.scene_path,0,len(&user.scene_path)),loaded.status,loaded.offset);
                return 1;
            }
            if args.resume && len(&flow.routes) > 1 && resume_key != user.key {
                os_console(utf8_bytes("Resume level has changed\n"),true); return 1;
            }
            scene = move loaded.scene;
            game = ak_scripts_start(&mut scene);
            if !ak_scripts_open(&mut game,&scene,slice(&args.scripts,0,len(&args.scripts))) {
                ak_player_script_error(&game); return 1;
            }
            if len(&args.title) != 0 { game.host.poll_at = U64(18446744073709551615); }
            if !ak_media_open(&mut media,&mut scene.world,&mut game.host,&mut source) {
                ak_player_error(utf8_bytes("Scene audio"),slice(&media.mixer.bank.error,0,len(&media.mixer.bank.error)),media.mixer.bank.status,0);
                ak_scripts_close(&mut game,&mut scene); return 1;
            }
            ak_preferences_mixer(&user.preferences,&mut media.mixer);
            if len(&args.load_game) != 0 || args.load_slot != 0 {
                let mut file: Buffer<U8> = ak_text_copy(slice(&args.load_game,0,len(&args.load_game)));
                if args.load_slot != 0 { file = ak_user_slot(&user,args.load_slot-1); }
                let name: Slice<U8> = slice(&file,0,len(&file));
                let status: I32 = ak_player_archive(name,true,&args,&mut source,&mut user,&mut scene,&mut game,&mut media,dt);
                if status == 1 { os_console(utf8_bytes("Game recovered from backup\n"),true); }
                else if status != 0 { ak_player_error(utf8_bytes("Game load"),name,status,0); return 1; }
            }
            if args.stream_stats || profile.active { state = ak_residency_create(&scene.world,&config.value); }
        }
        let mut renderer: U8 = args.renderer;
        if renderer == 0 {
            renderer = cast<U8>(user.preferences.value[1]);
            if renderer > 1 { renderer = renderer+1; }
            if renderer == 0 && config.value.graphics.configured { renderer = 4; }
        }
        if (args.renderer == 3 || args.renderer == 4 || (args.renderer == 0 && user.preferences.value[1] != 0)) &&
            !cli.forward_plus { args.gpu.forward_plus = false; }
        ak_prof_end(profile,0,init); ak_prof_commit(profile,3);
        let mut base_tick: F64 = floor(user.view.time/dt+0.5);
        let mut start_tick: USize = 0;
        let mut samples: U64 = 0;
        let mut writers: Buffer<OsWriter> = buffer<OsWriter>(0);
        let expected: F64 = floor(media.fraction+cast<F64>(args.ticks)*dt*48000.0+0.5);
        if len(&args.audio_out) != 0 {
            if expected < 1.0 || expected > 1073741814.0 { return 1; }
            media.mixer.record_ = true;
            push(&mut writers,os_open_writer(slice(&args.audio_out,0,len(&args.audio_out))));
            let header: Buffer<U8> = ak_wave_header(cast<U64>(expected));
            if os_write_chunk(&mut writers[0],slice(&header,0,len(&header))) != 0 { return 1; }
        }
        if len(&args.clicks) != 0 {
            let mut input_ui: AkHud = zero<AkHud>();
            if !ak_ui_layout(&mut input_ui,&scene.world,1280,720,0,true) { return 1; }
            for i in 0..len(&args.clicks) {
                let name: Buffer<U8> = os_arg(args.clicks[i]);
                if !ak_ui_click(&mut input_ui,&mut game.host,&mut scene.world,slice(&name,0,len(&name))) {
                    ak_player_error(utf8_bytes("UI click"),slice(&name,0,len(&name)),-1,0); ak_scripts_close(&mut game,&mut scene); return 1;
                }
            }
        }
        let mut input: AkInputState = zero<AkInputState>();
        let mut controls: AkControlState = zero<AkControlState>();
        for i in 0..len(&args.held) {
            let event: Array<U64,4> = array<Array<U64,4>>(10,cast<U64>(args.held[i]),0,0);
            ak_input_event(&mut input,&event);
        }
        let mut stage: AkLevelStage = zero<AkLevelStage>();
        let mut previews: AkRenderStore = zero<AkRenderStore>();
        let mut captured: Bool = false;
        let mut next: USize = 0;
        let mut replay_at: AkReplayCursor = zero<AkReplayCursor>();
        let mut living: Bool = ak_player_regional_stream(&scene.world);
        let mut bind_ground: Bool = living;
        let mut walk: AkWalkState = ak_walk_bind(args.walk,&scene,user.view);
        let mut pov: AkRasterCamera = zero<AkRasterCamera>();
        if walk.enabled {
            pov = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time);
            ak_player_camera(&mut pov,user.view);
        }
        if living && !args.stream_stats && !profile.active { state = ak_residency_create(&scene.world,&config.value); }
        if (boot && args.headless) || ((args.ticks != 0 || len(&args.orders) != 0) && (profile.active || len(&args.orders) != 0 ||
            living || len(&scene.world.regions) != 0 || scene.world.sim_policy.mode != 0 || args.replay.ticks != 0 || len(&args.held) != 0 ||
            len(&scene.world.tree) != 0 || len(&scene.physics.bodies) != 0 || ak_game_active(&game) || media.running ||
            media.mixer.record_ || len(&media.mixer.emitters) != 0)) {
            let mut loaders: Buffer<AkVkLoader> = zero<Buffer<AkVkLoader>>();
            let mut devices: Buffer<Resource<AkVkDevice,ak_vk_device_destroy>> = zero<Buffer<Resource<AkVkDevice,ak_vk_device_destroy>>>();
            let mut physics_: AkVkPhysics = zero<AkVkPhysics>();
            let mut players: Buffer<AkEntityId> = ak_simulation_players(&scene.world);
            let mut step: USize = 0;
            while true {
                let tick: USize = step;
                let level_start: U64 = ak_prof_start(&*profile);
                ak_flow_script(&mut flow,&mut game.host);
                while next < len(&args.orders) && args.orders[next].tick == tick && flow.mode != 6 {
                    let order: Buffer<U8> = os_arg(args.orders[next].index);
                    if !ak_level_order(&mut flow,slice(&order,0,len(&order))) {
                        ak_player_error(utf8_bytes("Flow order"),slice(&order,0,len(&order)),-1,tick); return 2;
                    }
                    next = next+1;
                }
                if flow.mode == 6 { break; }
                if flow.phase != 0 || len(&flow.flight) != 0 {
                    let scripts: Slice<U8> = slice(&args.scripts,0,len(&args.scripts));
                    if flow.mode == 2 && !captured && len(&args.loading_frame) != 0 {
                        ak_flow_poll(&mut flow,&source,false,false);
                        if !ak_player_loading(&flow,slice(&args.loading_frame,0,len(&args.loading_frame))) { return 1; }
                        captured = true;
                    }
                    // CLI ticks are deterministic even if the worker has not been scheduled yet.
                    ak_level_pump(&mut flow,&mut stage,&mut source,&config.value,scripts,len(&args.title) != 0,false,true);
                    if flow.phase == 5 && flow.mode == 2 {
                        if !ak_level_commit(&mut flow,&mut stage,&mut scene,&mut game,&mut media,&mut state,&mut previews,&mut user,dt) {
                            ak_player_script_error(&game); return 1;
                        }
                        living = ak_player_regional_stream(&scene.world); bind_ground = living;
                        start_tick = tick; base_tick = 0.0;
                        walk = ak_walk_bind(args.walk,&scene,user.view);
                        if walk.enabled { pov = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time); }
                        players = ak_simulation_players(&scene.world);
                        controls = zero<AkControlState>();
                    }
                }
                if !ak_flow_notify(&mut flow,&mut game.host) { return 1; }
                ak_prof_end(profile,0,level_start);
                if args.replay.ticks != 0 && tick > 0 {
                    ak_replay_sample(&mut replay_at,&scene.world,flow.current,flow.mode);
                    if flow.mode != 0 { break; }
                }
                if tick == args.ticks { break; }
                step = step+1;
                if flow.mode != 0 {
                    ak_prof_stream(profile,&state); ak_prof_regions(profile,&scene.world);
                    ak_prof_ai(profile,&game.ai); ak_prof_spatial(profile,&scene.physics,&game.ai); ak_prof_commit(profile,0);
                    start_tick = start_tick+1;
                    if media.mixer.record_ {
                        let exact: F64 = media.fraction+dt*48000.0;
                        let frames: USize = cast<USize>(floor(exact+0.5));
                        media.fraction = exact-cast<F64>(frames);
                        let silence: Buffer<U8> = buffer<U8>(frames*4);
                        if os_write_chunk(&mut writers[0],slice(&silence,0,len(&silence))) != 0 { return 1; }
                        samples = samples+cast<U64>(frames);
                    }
                    continue;
                }
                flow.ticks = flow.ticks+1;
                let sim_start: U64 = ak_prof_start(&*profile);
                user.view.time = (base_tick+cast<F64>(tick+1-start_tick))*dt;
                let mut command: AkCharacterInput = zero<AkCharacterInput>();
                if walk.enabled || len(&args.held) != 0 || args.replay.ticks != 0 {
                    let mut c: AkControls = zero<AkControls>();
                    if args.replay.ticks != 0 { c = ak_replay_controls(&args.replay,&mut replay_at,tick); }
                    else { c = ak_control_evaluate(&controls,&input,&user.preferences); }
                    let camera: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time-dt);
                    if camera.canvas { ak_simulation_sprite_axes(&mut scene,&players,c.x,c.z,dt); }
                    game.host.pressed = c.buttons.pressed; game.host.held = c.buttons.active;
                    if walk.enabled { command = ak_walk_command(&mut scene,&mut walk,&mut pov,c,dt); }
                    else { command = ak_simulation_controls(camera,c); }
                    ak_control_finish(&mut controls,&mut input,c.buttons.active);
                }
                if living {
                    let mut eye: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time-dt);
                    if walk.enabled { eye = pov; }
                    if bind_ground {
                        ak_residency_drain(&mut state,&source,&scene.world,eye.position); bind_ground = false;
                        if ak_player_stream_error(&state) { ak_scripts_close(&mut game,&mut scene); return 1; }
                    }
                    ak_ground_tick(&mut state.library,&scene.world,eye.position,!eye.canvas);
                    ak_forest_sync(&mut scene.world,&state.library,eye.position);
                    ak_ground_support_scene(&state.library,&mut scene);
                }
                ak_jobs_prepare(&mut state.library.workers,args.workers,ak_cut_work(game.arsenal.cutting,len(&scene.world.order)));
                if args.fracture_show { ak_player_fracture_show(&scene,&mut game,dt); }
                scene.world.grains.gpu = renderer >= 3 && game.arsenal.cutting;
                if renderer >= 3 && len(&loaders) == 0 && ak_vk_physics_needed(&game) {
                    push(&mut loaders,ak_vk_loader());
                    let loader: &AkVkLoader = &loaders[0];
                    if loader.status.result == 0 {
                        unsafe {
                            push(&mut devices,ak_vk_device_owner(&loader.api));
                            let opened: AkVkStatus = ak_vk_device_open(&loader.api,resource_get_mut(&mut devices[0]),VkExtent2D(128,128),1,16);
                            if opened.result == 0 {
                                ak_vk_physics_open(&mut physics_,&loader.api,resource_get(&devices[0]),&game);
                            } else { os_console(utf8_bytes(opened.operation),true); }
                        }
                    } else { os_console(utf8_bytes(loader.status.operation),true); }
                }
                if !ak_player_physics_step(&mut physics_,&mut scene,&mut game,command,dt,&state.library.workers) { ak_scripts_close(&mut game,&mut scene); return 1; }
                if walk.enabled {
                    ak_walk_eye(&scene,walk,&mut pov);
                    user.view = AkSaveView(user.view.time,true,pov.position,pov.view,pov.tangent_y);
                    scene.characters.controllers[walk.controller].config.speed = walk.speed;
                }
                ak_prof_end(profile,2,sim_start);
                let media_start: U64 = ak_prof_start(&*profile);
                if media.running || media.mixer.record_ || len(&media.mixer.emitters) != 0 || len(&scene.world.requests) != 0 {
                    if !ak_game_active(&game) { ak_physics_write_transforms(&scene.physics,&mut scene.world); }
                    let eye: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time);
                    if !ak_media_advance(&mut media,&mut scene.world,&mut game.host,eye,config.value.clock.fixed_delta) {
                        ak_scripts_close(&mut game,&mut scene); return 1;
                    }
                    if media.mixer.record_ { samples = samples+cast<U64>(len(&media.mixer.pcm)/4); }
                    if media.mixer.record_ && os_write_chunk(&mut writers[0],slice(&media.mixer.pcm,0,len(&media.mixer.pcm))) != 0 { return 1; }
                }
                ak_prof_end(profile,3,media_start);
                let op: U32 = ak_player_request(&mut game,&user.preferences);
                if op != 0 {
                    if !ak_player_slot(op,&flow,&args,&mut source,&mut user,&mut scene,&mut game,&mut media,dt) { return 1; }
                    if op > 7 {
                        ak_flow_cancel(&mut flow); flow.mode = 0; flow.rate = 1.0;
                        start_tick = tick+1; base_tick = floor(user.view.time/dt+0.5);
                        living = ak_player_regional_stream(&scene.world); bind_ground = living;
                        if living || args.stream_stats || profile.active { state = ak_residency_create(&scene.world,&config.value); }
                    }
                }
                if args.stream_stats || profile.active || (living && (len(&scene.world.regions) != 0 || ak_nav_tiled(&scene.world))) {
                    let stream_start: U64 = ak_prof_start(&*profile);
                    if game.changed || ak_physics_write_jobs(&scene.physics,&mut scene.world,&state.library.workers,&mut game.jobs) {
                        ak_player_track_game(&mut state,&scene,&game);
                        ak_player_stream_bodies(&mut state,&scene);
                    }
                    let mut view: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,user.view.time);
                    if walk.enabled { view = pov; }
                    ak_prof_ecs(profile,game.jobs);
                    ak_residency_update(&mut state,&source,&scene.world,view.position,false);
                    ak_prof_end(profile,1,stream_start);
                    ak_prof_stream(profile,&state); ak_prof_regions(profile,&scene.world);
                    ak_prof_ai(profile,&game.ai); ak_prof_spatial(profile,&scene.physics,&game.ai); ak_prof_commit(profile,0);
                    if ak_player_stream_error(&state) { ak_scripts_close(&mut game,&mut scene); return 1; }
                }
            }
            ak_vk_physics_report(&physics_);
            if walk.enabled {
                if args.stream_stats { ak_walk_report(walk,pov); }
                walk.drop = 0.0;
                ak_walk_shape(&mut scene,walk);
            }
            ak_physics_write_transforms(&scene.physics,&mut scene.world);
        } else {
            user.view.time = (base_tick+cast<F64>(args.ticks))*dt;
            flow.ticks = cast<U64>(args.ticks);
        }
        if args.flow_stats && (args.headless || len(&args.image) != 0 || len(&args.save) != 0 || len(&args.save_settings) != 0) { ak_flow_info(&flow); }
        if (len(&args.loading_frame) != 0 && !captured) || (flow.mode == 3 && len(&args.image) == 0) {
            ak_scripts_close(&mut game,&mut scene); return 1;
        }
        if args.replay.ticks != 0 { ak_replay_report(&replay_at); }
        if len(&args.save_game) != 0 || args.save_slot != 0 {
            let mut file: Buffer<U8> = ak_text_copy(slice(&args.save_game,0,len(&args.save_game)));
            if args.save_slot != 0 { file = ak_user_slot(&user,args.save_slot-1); }
            let name: Slice<U8> = slice(&file,0,len(&file));
            let mut status: I32 = ak_player_archive(name,false,&args,&mut source,&mut user,&mut scene,&mut game,&mut media,dt);
            if status == 0 && args.save_slot != 0 { status = ak_resume_commit(&flow,&user,args.save_slot-1); }
            if status != 0 { ak_player_error(utf8_bytes("Game save"),name,status,0); return 1; }
        }
        if args.menu != 0 { ak_pause_open(&mut user,args.menu-1); }
        if args.headless || len(&args.image) != 0 || len(&args.save) != 0 || len(&args.save_settings) != 0 {
            if !ak_scripts_close(&mut game,&mut scene) { ak_player_script_error(&game); return 1; }
        }
        if flow.mode == 6 && media.mixer.record_ {
            let silence: Buffer<U8> = buffer<U8>(65536);
            while samples < cast<U64>(expected) {
                let mut n: U64 = cast<U64>(expected)-samples;
                if n > 16384 { n = 16384; }
                if os_write_chunk(&mut writers[0],slice(&silence,0,cast<USize>(n)*4)) != 0 { return 1; }
                samples = samples+n;
            }
        }
        if media.mixer.record_ && (samples != cast<U64>(expected) || os_commit_writer(&mut writers[0]) != 0) { return 1; }
        if args.stream_stats {
            ak_player_game_info(&game,len(&scene.world.pieces));
            ak_player_spatial_info(&scene.physics,&game.ai);
            ak_player_region_info(&scene);
            ak_player_forest_info(&scene.world.foliage);
            if media.frames != 0 { ak_player_media_info(&media); }
        }
        if len(&args.save_settings) != 0 {
            let path: Slice<U8> = slice(&args.save_settings,0,len(&args.save_settings));
            let status: I32 = ak_settings_save(&config.value,path);
            if status != 0 {
                let error: AkSettingsLoad = AkSettingsLoad(zero<AkProjectSettings>(),status,0,ak_settings_validate(&config.value));
                ak_player_settings_diagnostics(path,&error);
                return 1;
            }
        }
        if len(&args.save) != 0 {
            let path: Slice<U8> = slice(&args.save,0,len(&args.save));
            let status: I32 = ak_scene_save(&scene,path);
            if status != 0 { ak_player_error(utf8_bytes("Scene save"),path,status,0); return 1; }
        }
        let summary: Bool = args.headless && len(&args.image) == 0;
        if summary {
            ak_player_scene_info(&scene);
            ak_player_physics_info(&scene.physics);
            ak_player_character_info(&scene.characters);
            if !args.stream_stats && !profile.active { return 0; }
        }
        let save_only: Bool = len(&args.image) == 0 && (len(&args.save) != 0 || len(&args.save_settings) != 0);
        if save_only && !args.stream_stats && !profile.active { return 0; }
        if ((!args.stream_stats && !profile.active) || boot) && !living && flow.activated == 0 { state = ak_residency_create(&scene.world,&config.value); }
        ak_jobs_prepare(&mut state.library.workers,args.workers,ak_cut_work(game.arsenal.cutting,len(&scene.world.order)));
        state.library.policy = args.gpu;
        state.library.canvas_time = user.view.time;
        if summary || save_only || len(&args.image) != 0 {
            let mut view: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,state.library.canvas_time);
            ak_player_camera(&mut view,user.view);
            let stream_start: U64 = ak_prof_start(&*profile);
            ak_residency_drain(&mut state,&source,&scene.world,view.position);
            ak_prof_end(profile,1,stream_start); ak_prof_stream(profile,&state); ak_prof_regions(profile,&scene.world);
            ak_prof_ai(profile,&game.ai); ak_prof_spatial(profile,&scene.physics,&game.ai); ak_prof_commit(profile,3);
            if ak_player_stream_error(&state) { return 1; }
            if args.stream_stats && (summary || save_only) {
                if len(&scene.world.regions) != 0 && len(&state.terrain_owners) != 0 {
                    ak_ground_tick(&mut state.library,&scene.world,view.position,!view.canvas);
                }
                ak_player_stream_info(&state);
            }
            if summary || save_only { return 0; }
        }
        if len(&args.image) != 0 {
            let ui_start: U64 = ak_prof_start(&*profile);
            let mut hud: AkHud = zero<AkHud>();
            let width: USize = ak_user_width(&user.preferences); let height: USize = width*9/16;
            if len(&scene.world.widgets) != 0 || user.menu.open || flow.mode >= 2 {
                let images: AkRenderStore = ak_render_ui(&scene.world,&mut source);
                if images.issue.status != 0 { ak_player_error(utf8_bytes("UI image"),slice(&images.issue.path,0,len(&images.issue.path)),images.issue.status,0); return 1; }
                if !ak_ui_layout(&mut hud,&scene.world,width,height,0,true) { return 1; }
                ak_ui_paint(&mut hud,&scene.world,&images.library);
                if flow.mode >= 2 { ak_flow_paint(&mut hud,&flow); }
                else if user.menu.open { ak_pause_paint(&mut hud,&mut user.menu,width,height); }
            }
            ak_prof_end(profile,4,ui_start);
            scene.world.weather = ak_graphics_weather(&config.value.graphics,scene.world.weather);
            scene.world.post = ak_user_post(&user.preferences,ak_graphics_post(&config.value.graphics,scene.world.post));
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            assert(ak_frame_resize(&mut frame,width,height));
            let mut camera: AkRasterCamera = ak_shot_camera(&scene.world,frame.width,frame.height,config.value.reversed_z,state.library.canvas_time);
            ak_player_camera(&mut camera,user.view);
            ak_ground_tick(&mut state.library,&scene.world,camera.position,!camera.canvas);
            ak_forest_sync(&mut scene.world,&state.library,camera.position);
            let frame_start: U64 = os_monotonic_ns();
            frame.perf.serial = ak_prof_serial(&*profile);
            if renderer >= 3 || (renderer == 2 && (state.library.ground.active || camera.canvas || state.library.particles || len(&scene.world.decals) != 0 || len(&scene.world.trails) != 0 || ak_akari_enabled(scene.world.post))) {
                let rendered: AkVkStatus = ak_vk_render_series(&mut frame,&scene.world,camera,&state.library,renderer == 4,&hud.layer,profile,args.profile_frames);
                if rendered.result != 0 { ak_player_vulkan_error(rendered); return 1; }
                ak_prof_draw(profile,&frame.perf); ak_prof_commit(profile,1);
            } else {
                for i in 0..args.profile_frames {
                    if i != 0 { frame.perf = zero<AkPerfDraw>(); frame.perf.serial = ak_prof_serial(&*profile); }
                    if renderer == 2 {
                        let rendered: AkVkStatus = ak_vk_render(&mut frame,&scene.world,camera,&state.library);
                        if rendered.result != 0 { ak_player_vulkan_error(rendered); return 1; }
                    } else { ak_raster_scene(&mut frame,&scene.world,camera,&state.library); }
                    ak_prof_draw(profile,&frame.perf);
                    let composite: U64 = ak_prof_start(&*profile);
                    ak_ui_compose(&mut frame,&hud.layer,0,0);
                    ak_prof_end(profile,4,composite); ak_prof_commit(profile,1);
                }
            }
            ak_frame_sample(&mut state.costs,saturating_sub(os_monotonic_ns(),frame_start)/cast<U64>(args.profile_frames));
            if profile.visible {
                ak_prof_overlay(&mut hud,&*profile,width,height); ak_ui_compose(&mut frame,&hud.layer,0,0);
            }
            if args.stream_stats {
                ak_player_stream_info(&state);
                if renderer >= 3 && !camera.canvas {
                    let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("GPU"));
                    let keys: Array<Utf8,16> = array<Array<Utf8,16>>(" lod0="," lod1="," lod2="," frustum="," occluded="," batches="," commands="," vertices=",
                        " meshlets="," rejected="," nonempty="," triangles="," hiz="," clusterDraws="," instances="," indirect=");
                    for i in 0..16 { ak_player_metric(&mut line,utf8_bytes(keys[i]),cast<U64>(frame.gpu_stats[i])); }
                    let terrain: Array<Utf8,8> = array<Array<Utf8,8>>(" terrainLod0="," terrainLod1="," terrainLod2="," terrainLod3=",
                        " terrainLod4="," terrainLod5="," terrainCulled="," terrainTriangles=");
                    for i in 0..8 { ak_player_metric(&mut line,utf8_bytes(terrain[i]),cast<U64>(frame.terrain_stats[i])); }
                    ak_player_metric(&mut line,utf8_bytes(" fxJobs="),cast<U64>(frame.fx_jobs));
                    ak_player_metric(&mut line,utf8_bytes(" fxGPU="),cast<U64>(frame.fx_particles));
                    let sun: AkPerfShadows = frame.perf.memory.shadows;
                    ak_player_metric(&mut line,utf8_bytes(" shadowCapacity="),cast<U64>(sun.capacity));
                    ak_player_metric(&mut line,utf8_bytes(" shadowRequested="),cast<U64>(sun.pages));
                    ak_player_metric(&mut line,utf8_bytes(" shadowResident="),cast<U64>(sun.selected));
                    ak_player_metric(&mut line,utf8_bytes(" shadowCacheHits="),cast<U64>(sun.hits));
                    ak_player_metric(&mut line,utf8_bytes(" shadowRedrawn="),cast<U64>(sun.dirty));
                    ak_player_metric(&mut line,utf8_bytes(" shadowFeedback="),cast<U64>(sun.feedback));
                    ak_player_metric(&mut line,utf8_bytes(" shadowDraws="),cast<U64>(sun.batches));
                    let lamps: AkPerfLighting = sun.lighting;
                    ak_player_metric(&mut line,utf8_bytes(" localLights="),cast<U64>(lamps.visible));
                    ak_player_metric(&mut line,utf8_bytes(" localCulled="),cast<U64>(lamps.culled));
                    ak_player_metric(&mut line,utf8_bytes(" localShadowLights="),cast<U64>(lamps.shadowed));
                    ak_player_metric(&mut line,utf8_bytes(" localFaces="),cast<U64>(lamps.faces));
                    ak_player_metric(&mut line,utf8_bytes(" localFaceHits="),cast<U64>(lamps.reused));
                    ak_player_metric(&mut line,utf8_bytes(" localShadowDraws="),cast<U64>(lamps.draws));
                    ak_player_metric(&mut line,utf8_bytes(" lightClusters="),cast<U64>(lamps.grid));
                    ak_player_metric(&mut line,utf8_bytes(" volumeSlices="),cast<U64>(lamps.slices));
                    ak_player_metric(&mut line,utf8_bytes(" rtMode="),cast<U64>(lamps.rays.mode));
                    ak_player_metric(&mut line,utf8_bytes(" rtBlas="),cast<U64>(lamps.rays.blas));
                    ak_player_metric(&mut line,utf8_bytes(" rtInstances="),cast<U64>(lamps.rays.instances));
                    ak_player_metric(&mut line,utf8_bytes(" rtTlas="),cast<U64>(lamps.rays.tlas));
                    if lamps.rays.gi.bytes != 0 {
                        ak_player_metric(&mut line,utf8_bytes(" rtGiRays="),cast<U64>(lamps.rays.gi.samples));
                        ak_player_metric(&mut line,utf8_bytes(" rtGiHistory="),cast<U64>(lamps.rays.gi.history));
                        ak_player_metric(&mut line,utf8_bytes(" rtGiBytes="),lamps.rays.gi.bytes);
                    }
                    ak_player_metric(&mut line,utf8_bytes(" probeUpdates="),cast<U64>(lamps.probes.updates));
                    ak_player_metric(&mut line,utf8_bytes(" probeHistory="),cast<U64>(lamps.probes.history));
                    ak_player_metric(&mut line,utf8_bytes(" probeBytes="),lamps.probes.bytes);
                    ak_player_metric(&mut line,utf8_bytes(" lightingBufferBytes="),cast<U64>(lamps.bytes));
                    ak_player_metric(&mut line,utf8_bytes(" clusterLinks="),cast<U64>(lamps.links));
                    ak_player_metric(&mut line,utf8_bytes(" clusterPeak="),cast<U64>(lamps.maximum));
                    let vt: AkPerfTextures = frame.perf.memory.textures;
                    ak_player_metric(&mut line,utf8_bytes(" textureBytes="),vt.bytes);
                    ak_player_metric(&mut line,utf8_bytes(" textureReused="),cast<U64>(vt.reused_images));
                    ak_player_metric(&mut line,utf8_bytes(" textureCreated="),cast<U64>(vt.new_images));
                    ak_player_metric(&mut line,utf8_bytes(" textureSharedBytes="),vt.shared_bytes);
                    ak_player_metric(&mut line,utf8_bytes(" textureDescriptorWrites="),cast<U64>(vt.writes));
                    ak_player_metric(&mut line,utf8_bytes(" textureBudget="),vt.limit);
                    ak_player_metric(&mut line,utf8_bytes(" virtual="),cast<U64>(vt.virtual_count));
                    ak_player_metric(&mut line,utf8_bytes(" residentPages="),cast<U64>(vt.resident));
                    ak_player_metric(&mut line,utf8_bytes(" pageRequests="),cast<U64>(vt.requests));
                    ak_player_metric(&mut line,utf8_bytes(" pageMisses="),cast<U64>(vt.missed));
                    ak_player_metric(&mut line,utf8_bytes(" pageUploads="),cast<U64>(vt.streamed));
                    ak_player_metric(&mut line,utf8_bytes(" evicted="),cast<U64>(vt.evictions));
                    ak_player_metric(&mut line,utf8_bytes(" qualityStep="),cast<U64>(vt.quality));
                    push(&mut line,U8(10));
                    os_console(slice(&line,0,len(&line)),false);
                }
            }
            let path: Slice<U8> = slice(&args.image,0,len(&args.image));
            let status: I32 = ak_raster_save(&frame,path);
            if status != 0 { ak_player_error(utf8_bytes("Frame save"),path,status,0); return 1; }
            if flow.mode == 3 { return 1; }
            return 0;
        }
        let result: I32 = ak_player_run(&mut scene,&mut game,&mut media,&mut source,&mut state,&config.value,renderer,args.stream_stats,&args,&mut user,&mut flow,&mut stage,profile);
        if args.flow_stats { ak_flow_info(&flow); }
        if !ak_scripts_close(&mut game,&mut scene) && result == 0 { ak_player_script_error(&game); return 1; }
        return result;
    }
}
