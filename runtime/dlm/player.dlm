module ak.player
import ak.clock
import ak.timeline
import ak.ui_events
import ak.asset_render
import ak.simulation
import ak.input
import ak.settings
import ak.project
import ak.scene
import ak.raster
import ak.residency
import ak.vk_render
import ak.vk_window
import std.native_os

native {
    record AkPlayerArgs repr(C) {
        scene: Buffer<U8>;
        package_: Buffer<U8>;
        assets: Buffer<U8>;
        scripts: Buffer<U8>;
        settings: Buffer<U8>;
        save_settings: Buffer<U8>;
        save: Buffer<U8>;
        image: Buffer<U8>;
        audio_out: Buffer<U8>;
        clicks: Buffer<USize>;
        ticks: USize;
        has_ticks: Bool;
        renderer: U8;
        headless: Bool;
        stream_stats: Bool;
        help: Bool;
        valid: Bool;
    }
    record AkPlayerMotion repr(C) { x: F32; y: F32; z: F32; yaw: F32; pitch: F32; }

    fn ak_player_args() -> AkPlayerArgs {
        let mut args: AkPlayerArgs = zero<AkPlayerArgs>();
        let mut location: Buffer<U8> = buffer<U8>(0);
        let count: USize = os_arg_count();
        let mut i: USize = 0;
        while i < count {
            let item: Buffer<U8> = os_arg(i);
            let text: Slice<U8> = slice(&item, 0, len(&item));
            i = i + 1;
            if ak_text_equal(text, utf8_bytes("--help")) {
                args.help = true;
            } else if ak_text_equal(text, utf8_bytes("--headless")) {
                args.headless = true;
            } else if ak_text_equal(text,utf8_bytes("--stream-stats")) {
                args.stream_stats = true;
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
                else { return move args; }
                i = i + 1;
            } else {
                if len(text) == 0 || text[0] == 45 || len(&args.scene) != 0 { return move args; }
                args.scene = ak_text_copy(text);
            }
        }
        if len(&location) != 0 {
            if len(&args.package_) != 0 || len(&args.assets) != 0 { return move args; }
            let project: AkProject = ak_project_load(slice(&location,0,len(&location)));
            if !project.valid { os_console(utf8_bytes("Invalid AKPROJECT or settings\n"),true); return move args; }
            let mut slot: USize = project.start;
            if len(&args.scene) != 0 { slot = ak_project_index(&project,slice(&args.scene,0,len(&args.scene))); }
            if slot >= len(&project.levels) { os_console(utf8_bytes("Unknown project scene\n"),true); return move args; }
            args.scene = ak_project_level(&project,slot);
            args.assets = ak_project_assets(&project);
            if len(&args.settings) == 0 { args.settings = ak_project_file(&project,utf8_bytes("project.aksettings")); }
        }
        if len(&args.package_) == 0 && ak_asset_has_extension(slice(&args.scene,0,len(&args.scene)),utf8_bytes(".akpak")) {
            args.package_ = move args.scene;
            args.scene = buffer<U8>(0);
        }
        if len(&args.scene) == 0 {
            if len(&args.package_) == 0 && len(&args.assets) == 0 && !args.help {
                let game: OsFileSize = os_file_size(utf8_bytes("game.akpak"));
                if game.status == 0 { args.package_ = ak_text_copy(utf8_bytes("game.akpak")); }
            }
            if len(&args.package_) != 0 { args.scene = ak_text_copy(utf8_bytes("game.akscene")); }
            else { args.scene = ak_text_copy(utf8_bytes("projects/Sandbox/scene.akscene")); }
        }
        if len(&args.assets) == 0 && len(&args.package_) == 0 { args.assets = ak_text_copy(utf8_bytes("assets")); }
        if args.renderer == 2 && len(&args.image) == 0 { return move args; }
        if len(&args.audio_out) != 0 && args.ticks == 0 { return move args; }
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

    fn ak_player_physics_step(scene: &mut AkScene, game: &mut AkGameState, command: AkCharacterInput, seconds: F64) -> Bool {
        if ak_simulation_frame(scene,game,command,seconds) { return true; }
        if game.host.fault != 0 { ak_player_script_error(&*game); return false; }
        os_console(utf8_bytes("Gameplay or physics could not advance the configured fixed timestep\n"),true);
        return false;
    }

    fn ak_player_settings_path(args: &AkPlayerArgs) -> Buffer<U8> {
        if len(&args.settings) != 0 { return ak_text_copy(slice(&args.settings,0,len(&args.settings))); }
        if len(&args.package_) != 0 { return buffer<U8>(0); }
        let scene: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        let mut path: Buffer<U8> = ak_text_copy(slice(&scene,0,ak_settings_parent(scene)));
        ak_text_append(&mut path,utf8_bytes("project.aksettings"));
        return move path;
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

    fn ak_player_motion(actions: AkInputActions, seconds: F64) -> AkPlayerMotion {
        let distance: F32 = cast<F32>(seconds * 24.0);
        let angle: F32 = cast<F32>(seconds * 180.0);
        return AkPlayerMotion(ak_input_axis(actions,19,20) * distance,
            ak_input_axis(actions,21,22) * distance,ak_input_axis(actions,18,17) * distance,
            ak_input_axis(actions,23,24) * angle,ak_input_axis(actions,25,26) * angle);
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

    fn ak_player_stream_bodies(state: &mut AkResidency, scene: &AkScene) -> Unit {
        for i in 0..len(&scene.physics.bodies) {
            let body: AkPhysicsBody = scene.physics.bodies[i];
            if body.kind != 0 && ak_physics_enabled(body) {
                ak_partition_track(&mut state.grid,&scene.world,body.entity);
            }
        }
    }

    fn ak_player_metric(message: &mut Buffer<U8>, label: Slice<U8>, value: U64) -> Unit {
        ak_text_append(message,label);
        ak_text_unsigned(message,value);
    }

    fn ak_player_track_game(state: &mut AkResidency, scene: &AkScene, game: &AkGameState) -> Unit {
        for j in 0..len(&scene.world.tree) {
            let key: U32 = scene.world.tree[j];
            if scene.world.entities[cast<USize>(key)-1].family.moved {
                ak_partition_track(&mut state.grid,&scene.world,AkEntityId(key,scene.world.slots[cast<USize>(key)-1].generation));
            }
        }
        for i in 0..len(&game.host.instances) {
            if game.host.instances[i].moved { ak_partition_track(&mut state.grid,&scene.world,game.host.instances[i].id); }
        }
        for i in 0..len(&game.ai.minds) {
            if game.ai.minds[i].moved { ak_partition_track(&mut state.grid,&scene.world,game.ai.minds[i].id); }
        }
        for i in 0..len(&game.nodes) {
            let node: AkGameNode = game.nodes[i];
            if ak_ecs_row(&scene.world,node.id) == 0 { continue; }
            let pos: AkWorldPosition = ak_game_position(scene,node.id);
            if !ak_world_cells_equal(pos.cell,node.previous.cell) || pos.x != node.previous.x ||
                pos.y != node.previous.y || pos.z != node.previous.z {
                ak_partition_track(&mut state.grid,&scene.world,node.id);
            }
        }
        for i in 0..len(&game.channels) {
            let c: AkGameChannel = game.channels[i];
            if c.respawned { ak_partition_track(&mut state.grid,&scene.world,c.actor); }
        }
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

    fn ak_player_game_info(game: &AkGameState) -> Unit {
        if !ak_game_active(game) { return; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Game"));
        ak_player_metric(&mut line,utf8_bytes(" scripts="),cast<U64>(len(&game.nodes)));
        if len(&game.host.instances) != 0 {
            ak_player_metric(&mut line,utf8_bytes(" components="),cast<U64>(len(&game.host.instances)));
            ak_player_metric(&mut line,utf8_bytes(" calls="),game.host.calls);
            ak_player_metric(&mut line,utf8_bytes(" delivered="),game.host.delivered);
            ak_player_metric(&mut line,utf8_bytes(" reloads="),game.host.reloads);
            ak_player_metric(&mut line,utf8_bytes(" traces="),game.host.written);
        }
        if len(&game.ai.minds) != 0 {
            let ai: &AkAiWorld = &game.ai;
            ak_player_metric(&mut line,utf8_bytes(" agents="),cast<U64>(len(&ai.minds)));
            ak_player_metric(&mut line,utf8_bytes(" navPolys="),cast<U64>(len(&ai.mesh.polys)));
            ak_player_metric(&mut line,utf8_bytes(" navRegions="),cast<U64>(ai.mesh.regions));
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
        settings: &AkProjectSettings, renderer: U8, report: Bool) -> I32 {
        let mut hud: AkHud = zero<AkHud>();
        media.mixer.live = true;
        let mut images: AkRenderStore = zero<AkRenderStore>();
        if len(&scene.world.widgets) != 0 { images = ak_render_ui(&scene.world,source); }
        if images.issue.status != 0 { ak_player_error(utf8_bytes("UI image"),slice(&images.issue.path,0,len(&images.issue.path)),images.issue.status,0); return 1; }
        let window: Window = window_open("AK Engine",1280,720);
        window_key_events(&window);
        let gpu: Bool = renderer >= 3;
        let mut swap: Buffer<Resource<AkVkWindow,ak_vk_window_finish>> = buffer<Resource<AkVkWindow,ak_vk_window_finish>>(0);
        let mut size: VkExtent2D = VkExtent2D(1280,720);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if gpu {
            unsafe {
                let surface: Array<USize,5> = window_surface(&window);
                let opened: AkVkStatus = ak_vk_window_open(&mut swap,surface,&state.library);
                if opened.result != 0 { ak_player_vulkan_error(opened); return 1; }
                size = VkExtent2D(cast<U32>(surface[3]),cast<U32>(surface[4]));
            }
        } else {
            assert(ak_frame_resize(&mut frame,1280,720));
        }
        let mut camera: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,settings.reversed_z,state.library.canvas_time);
        let clock: AkClockConfig = ak_clock_config(settings.clock);
        let mut timing: AkFrameTiming = ak_clock_reset(clock);
        let bindings: Buffer<AkInputBinding> = ak_input_defaults();
        let mut input: AkInputState = zero<AkInputState>();
        let mut previous: U64 = os_monotonic_ns();
        let mut redraw: Bool = true;
        let mut visible: Bool = size.width != 0 && size.height != 0;
        let controlled: USize = ak_character_controlled(&scene.characters,&scene.physics);
        let following: Bool = controlled < len(&scene.physics.bodies);
        let players: Buffer<AkEntityId> = ak_simulation_players(&scene.world);
        let initial_time: F64 = state.library.canvas_time;
        let mut sequence: Bool = false;
        for i in 0..len(&scene.world.order) {
            if scene.world.entities[cast<USize>(scene.world.order[i])-1].shot.enabled { sequence = true; break; }
        }
        while true {
            let frame_start: U64 = os_monotonic_ns();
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
            if redraw && visible {
                if len(&scene.world.widgets) != 0 {
                    if !ak_ui_layout(&mut hud,&scene.world,cast<USize>(size.width),cast<USize>(size.height),0,true) { return 1; }
                    ak_ui_paint(&mut hud,&scene.world,&images.library);
                }
                if gpu {
                    unsafe {
                        let drawn: AkVkStatus = ak_vk_window_draw_ui(resource_get_mut(&mut swap[0]),size,&scene.world,camera,&state.library,renderer == 4,&hud.layer);
                        if drawn.result == 0 { redraw = false; }
                        else if drawn.result != 1 && drawn.result != 2 && drawn.result != 1000001003 && drawn.result != -1000001004 {
                            ak_player_vulkan_error(drawn);
                            return 1;
                        }
                    }
                } else {
                    ak_raster_scene(&mut frame,&scene.world,camera,&state.library);
                    ak_ui_compose(&mut frame,&hud.layer,0,0);
                    window_pixels(&window,&frame.pixels,frame.width,frame.height);
                    redraw = false;
                }
                if !redraw {
                    ak_frame_sample(&mut state.costs,saturating_sub(os_monotonic_ns(),frame_start));
                    if report && state.costs.total%120 == 0 { ak_player_stream_info(state); }
                }
            }
            let mut timeout: USize = 16;
            for i in 0..256 {
                let event: Array<U64,4> = window_poll(&window,timeout);
                timeout = 0;
                if event[0] == 0 { break; }
                if event[0] == 1 { return 0; }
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
                ak_input_event(&mut input,&event);
                if event[0] == 6 {
                    visible = event[1] > 0 && event[2] > 0;
                    size = VkExtent2D(cast<U32>(event[1]),cast<U32>(event[2]));
                    if gpu {
                        redraw = visible;
                    } else if visible && ak_frame_resize(&mut frame,cast<USize>(event[1]),cast<USize>(event[2])) {
                        camera.tangent_x = camera.tangent_y * cast<F32>(frame.width) / cast<F32>(frame.height);
                        redraw = true;
                    }
                }
                if event[0] == 7 { redraw = true; }
            }
            let mut actions: AkInputActions = ak_input_evaluate(&input,&bindings,4);
            if ak_input_triggered(actions.pressed,0) { return 0; }
            let now: U64 = os_monotonic_ns();
            let delta: F64 = cast<F64>(saturating_sub(now,previous)) / 1000000000.0;
            previous = now;
            timing = ak_clock_begin(timing,clock,delta);
            while timing.pending > 0 {
                let mut motion: AkPlayerMotion = ak_player_motion(actions,clock.fixed_delta);
                if camera.canvas && len(&players) != 0 {
                    motion.x = 0.0;
                    motion.z = 0.0;
                    if ak_simulation_sprites(scene,&players,actions,clock.fixed_delta) {
                        for i in 0..len(&players) { ak_partition_track(&mut state.grid,&scene.world,players[i]); }
                        redraw = true;
                    }
                }
                if len(&scene.physics.bodies) != 0 || len(&scene.world.tree) != 0 || ak_game_active(&*game) {
                    let mut before: AkWorldPosition = zero<AkWorldPosition>();
                    let mut command: AkCharacterInput = zero<AkCharacterInput>();
                    if following { before = scene.physics.bodies[controlled].position; }
                    if following || game.controlled || len(&game.host.instances) != 0 {
                        command = ak_simulation_input(camera,actions);
                        motion.x = 0.0;
                        motion.y = 0.0;
                        motion.z = 0.0;
                    }
                    game.host.pressed = actions.pressed; game.host.held = actions.active;
                    if !ak_player_physics_step(scene,game,command,clock.fixed_delta) { return 1; }
                    if report && len(&game.events) != 0 { ak_player_game_info(&*game); }
                    if game.camera.index != 0 {
                        let eye: AkRasterCamera = ak_raster_camera(&scene.world,1,1,settings.reversed_z);
                        camera.position = eye.position;
                        camera.view = eye.view;
                        motion = zero<AkPlayerMotion>();
                    } else if following {
                        let offset: AkVec3 = ak_world_relative(scene.physics.bodies[controlled].position,before,1024.0);
                        camera.position = ak_world_add_offset(camera.position,offset,1024.0);
                    }
                    if game.changed || ak_physics_write_transforms(&scene.physics,&mut scene.world) {
                        ak_player_track_game(state,&*scene,&*game);
                        ak_player_stream_bodies(state,&*scene);
                        redraw = true;
                    }
                }
                if ak_player_move(&mut camera,motion) { redraw = true; }
                ak_input_finish(&mut input);
                actions = ak_input_evaluate(&input,&bindings,4);
                timing = ak_clock_consume(timing,clock);
                state.library.canvas_time = initial_time+timing.simulation_time;
                if sequence {
                    let shot: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,settings.reversed_z,state.library.canvas_time);
                    if shot.cut != 0 {
                        camera = shot;
                        if !gpu { camera.tangent_x = camera.tangent_y*cast<F32>(frame.width)/cast<F32>(frame.height); }
                        redraw = true;
                    }
                }
                let revision: U64 = scene.world.ui_revision;
                if !ak_media_advance(media,&mut scene.world,&mut game.host,camera,clock.fixed_delta) { return 1; }
                if revision != scene.world.ui_revision { redraw = true; }
                if state.library.animated || (ak_film_active(scene.world.post) &&
                    (scene.world.post.values[13] > 0.0 || scene.world.post.film[1] > 0.0 || scene.world.post.film[8] > 0.0)) { redraw = true; }
            }
        }
    }

    fn ak_player_load(args: &AkPlayerArgs, source: &mut AkAssetSource) -> AkSceneLoad {
        let scene: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        if len(&args.package_) == 0 { return ak_scene_load(scene); }
        let logical: Buffer<U8> = ak_asset_reference(utf8_bytes(""),scene);
        let data_: OsRead = ak_asset_source_read(source,slice(&logical,0,len(&logical)),536870912);
        if data_.status != 0 { return AkSceneLoad(zero<AkScene>(),data_.status,0); }
        return ak_scene_parse(slice(&data_.bytes,0,len(&data_.bytes)));
    }

    fn ak_player_vulkan_error(error: AkVkStatus) -> Unit {
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes(error.operation));
        ak_text_append(&mut message,utf8_bytes(" failed ("));
        ak_text_signed(&mut message,cast<I64>(error.result));
        ak_text_append(&mut message,utf8_bytes(")\n"));
        os_console(slice(&message,0,len(&message)),true);
    }

    fn main() -> I32 {
        let args: AkPlayerArgs = ak_player_args();
        if args.help || !args.valid {
            os_console(utf8_bytes("Usage: ak_player [scene.akscene|game.akpak] [--project directory] [--pak path.akpak] [--assets directory] [--scripts module.akdlm] [--settings path.aksettings] [--save-settings path.aksettings] [--headless] [--stream-stats] [--ticks count] [--audio-out mix.wav] [--ui-click name] [--save path.akscene] [--render path.bmp] [--renderer software|vulkan|vulkan-deferred|vulkan-hybrid]\n"), !args.valid);
            if args.help && args.valid { return 0; }
            return 2;
        }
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
        let scene_path: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        let loaded: AkSceneLoad = ak_player_load(&args,&mut source);
        if loaded.status != 0 {
            ak_player_error(utf8_bytes("Scene"),scene_path,loaded.status,loaded.offset);
            return 1;
        }
        let mut scene: AkScene = move loaded.scene;
        let mut state: AkResidency = zero<AkResidency>();
        if args.stream_stats { state = ak_residency_create(&scene.world,&config.value); }
        let mut game: AkGameState = ak_scripts_start(&mut scene);
        if !ak_scripts_open(&mut game,&scene,slice(&args.scripts,0,len(&args.scripts))) {
            ak_player_script_error(&game); return 1;
        }
        let mut media: AkMediaState = zero<AkMediaState>();
        if !ak_media_open(&mut media,&mut scene.world,&mut game.host,&mut source) {
            ak_player_error(utf8_bytes("Scene audio"),slice(&media.mixer.bank.error,0,len(&media.mixer.bank.error)),media.mixer.bank.status,0);
            ak_scripts_close(&mut game,&mut scene); return 1;
        }
        let mut writers: Buffer<OsWriter> = buffer<OsWriter>(0);
        let expected: F64 = floor(cast<F64>(args.ticks)*config.value.clock.fixed_delta*48000.0+0.5);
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
        if args.ticks != 0 && (len(&scene.physics.bodies) != 0 || ak_game_active(&game) || media.running || media.mixer.record_ || len(&media.mixer.emitters) != 0) {
            for tick in 0..args.ticks {
                if !ak_player_physics_step(&mut scene,&mut game,zero<AkCharacterInput>(),config.value.clock.fixed_delta) { ak_scripts_close(&mut game,&mut scene); return 1; }
                if media.running || media.mixer.record_ || len(&media.mixer.emitters) != 0 || len(&scene.world.requests) != 0 {
                    if !ak_game_active(&game) { ak_physics_write_transforms(&scene.physics,&mut scene.world); }
                    let eye: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,cast<F64>(tick+1)*config.value.clock.fixed_delta);
                    if !ak_media_advance(&mut media,&mut scene.world,&mut game.host,eye,config.value.clock.fixed_delta) {
                        ak_scripts_close(&mut game,&mut scene); return 1;
                    }
                    if media.mixer.record_ && os_write_chunk(&mut writers[0],slice(&media.mixer.pcm,0,len(&media.mixer.pcm))) != 0 { return 1; }
                }
                if args.stream_stats {
                    if game.changed || ak_physics_write_transforms(&scene.physics,&mut scene.world) {
                        ak_player_track_game(&mut state,&scene,&game);
                        ak_player_stream_bodies(&mut state,&scene);
                    }
                    let view: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,cast<F64>(tick+1)*config.value.clock.fixed_delta);
                    ak_residency_update(&mut state,&source,&scene.world,view.position,false);
                    if ak_player_stream_error(&state) { ak_scripts_close(&mut game,&mut scene); return 1; }
                }
            }
            ak_physics_write_transforms(&scene.physics,&mut scene.world);
        }
        if args.headless || len(&args.image) != 0 || len(&args.save) != 0 || len(&args.save_settings) != 0 {
            if !ak_scripts_close(&mut game,&mut scene) { ak_player_script_error(&game); return 1; }
        }
        if media.mixer.record_ && (media.frames != cast<U64>(expected) || os_commit_writer(&mut writers[0]) != 0) { return 1; }
        if args.stream_stats {
            ak_player_game_info(&game);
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
            if !args.stream_stats { return 0; }
        }
        let save_only: Bool = len(&args.image) == 0 && (len(&args.save) != 0 || len(&args.save_settings) != 0);
        if save_only && !args.stream_stats { return 0; }
        if !args.stream_stats { state = ak_residency_create(&scene.world,&config.value); }
        state.library.canvas_time = cast<F64>(args.ticks)*config.value.clock.fixed_delta;
        if summary || save_only || len(&args.image) != 0 {
            let view: AkRasterCamera = ak_shot_camera(&scene.world,1280,720,config.value.reversed_z,state.library.canvas_time);
            ak_residency_drain(&mut state,&source,&scene.world,view.position);
            if args.stream_stats && (summary || save_only) { ak_player_stream_info(&state); }
            if ak_player_stream_error(&state) { return 1; }
            if summary || save_only { return 0; }
        }
        if len(&args.image) != 0 {
            let mut hud: AkHud = zero<AkHud>();
            if len(&scene.world.widgets) != 0 {
                let images: AkRenderStore = ak_render_ui(&scene.world,&mut source);
                if images.issue.status != 0 { ak_player_error(utf8_bytes("UI image"),slice(&images.issue.path,0,len(&images.issue.path)),images.issue.status,0); return 1; }
                if !ak_ui_layout(&mut hud,&scene.world,1280,720,0,true) { return 1; }
                ak_ui_paint(&mut hud,&scene.world,&images.library);
            }
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            assert(ak_frame_resize(&mut frame,1280,720));
            let camera: AkRasterCamera = ak_shot_camera(&scene.world,frame.width,frame.height,config.value.reversed_z,state.library.canvas_time);
            let frame_start: U64 = os_monotonic_ns();
            if args.renderer >= 3 || (args.renderer == 2 && (camera.canvas || state.library.particles || len(&scene.world.decals) != 0 || len(&scene.world.trails) != 0 || ak_akari_enabled(scene.world.post))) {
                let rendered: AkVkStatus = ak_vk_render_deferred_ui(&mut frame,&scene.world,camera,&state.library,args.renderer == 4,&hud.layer);
                if rendered.result != 0 { ak_player_vulkan_error(rendered); return 1; }
            } else if args.renderer == 2 {
                let rendered: AkVkStatus = ak_vk_render(&mut frame,&scene.world,camera,&state.library);
                ak_ui_compose(&mut frame,&hud.layer,0,0);
                if rendered.result != 0 { ak_player_vulkan_error(rendered); return 1; }
            } else {
                ak_raster_scene(&mut frame,&scene.world,camera,&state.library);
                ak_ui_compose(&mut frame,&hud.layer,0,0);
            }
            ak_frame_sample(&mut state.costs,saturating_sub(os_monotonic_ns(),frame_start));
            if args.stream_stats {
                ak_player_stream_info(&state);
                if args.renderer >= 3 && !camera.canvas {
                    let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("GPU"));
                    let keys: Array<Utf8,8> = array<Array<Utf8,8>>(" lod0="," lod1="," lod2="," frustum="," occluded="," batches="," commands="," vertices=");
                    for i in 0..8 { ak_player_metric(&mut line,utf8_bytes(keys[i]),cast<U64>(frame.gpu_stats[i])); }
                    ak_player_metric(&mut line,utf8_bytes(" fxJobs="),cast<U64>(frame.fx_jobs));
                    ak_player_metric(&mut line,utf8_bytes(" fxGPU="),cast<U64>(frame.fx_particles));
                    push(&mut line,U8(10));
                    os_console(slice(&line,0,len(&line)),false);
                }
            }
            let path: Slice<U8> = slice(&args.image,0,len(&args.image));
            let status: I32 = ak_raster_save(&frame,path);
            if status != 0 { ak_player_error(utf8_bytes("Frame save"),path,status,0); return 1; }
            return 0;
        }
        let result: I32 = ak_player_run(&mut scene,&mut game,&mut media,&mut source,&mut state,&config.value,args.renderer,args.stream_stats);
        if !ak_scripts_close(&mut game,&mut scene) && result == 0 { ak_player_script_error(&game); return 1; }
        return result;
    }
}
