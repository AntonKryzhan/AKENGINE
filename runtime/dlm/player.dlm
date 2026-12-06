module ak.player
import ak.clock
import ak.scene
import ak.raster
import ak.pak
import std.native_os

native {
    record AkPlayerArgs repr(C) {
        scene: Buffer<U8>;
        package_: Buffer<U8>;
        save: Buffer<U8>;
        image: Buffer<U8>;
        headless: Bool;
        help: Bool;
        valid: Bool;
    }
    record AkPlayerMotion repr(C) { x: F32; y: F32; z: F32; yaw: F32; pitch: F32; }

    fn ak_player_args() -> AkPlayerArgs {
        let mut args: AkPlayerArgs = zero<AkPlayerArgs>();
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
            } else if ak_text_equal(text, utf8_bytes("--pak")) {
                if i == count || len(&args.package_) != 0 { return move args; }
                args.package_ = os_arg(i);
                if len(&args.package_) == 0 { return move args; }
                i = i + 1;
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
            } else {
                if len(text) == 0 || text[0] == 45 || len(&args.scene) != 0 { return move args; }
                args.scene = ak_text_copy(text);
            }
        }
        if len(&args.scene) == 0 {
            if len(&args.package_) != 0 { return move args; }
            args.scene = ak_text_copy(utf8_bytes("projects/Sandbox/scene.akscene"));
        }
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
        else if status == -1 { ak_text_append(&mut message, utf8_bytes(" exceeds the scene size limit")); }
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

    fn ak_player_assets_available(world: &AkWorld) -> Bool {
        let mut ready: Bool = true;
        for row in 0..len(&world.order) {
            let entity: &AkEntity = &world.entities[cast<USize>(world.order[row]) - 1];
            if (entity.components & U32(17)) != U32(17) { continue; }
            let mesh: Slice<U8> = slice(&entity.mesh.mesh, 0, len(&entity.mesh.mesh));
            let material: Slice<U8> = slice(&entity.mesh.material, 0, len(&entity.mesh.material));
            if ak_mesh_kind(mesh) == 0 || (len(material) != 0 && !ak_text_equal(material, utf8_bytes("builtin:default"))) {
                let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("Unsupported scene asset on "));
                ak_text_quoted(&mut message, slice(&entity.name, 0, len(&entity.name)));
                ak_text_append(&mut message, utf8_bytes(" mesh="));
                ak_text_quoted(&mut message, mesh);
                ak_text_append(&mut message, utf8_bytes(" material="));
                ak_text_quoted(&mut message, material);
                push(&mut message, U8(10));
                os_console(slice(&message, 0, len(&message)), true);
                ready = false;
            }
        }
        return ready;
    }

    fn ak_player_key(motion: &mut AkPlayerMotion, key: U64) -> Unit {
        if key == 119 || key == 87 { motion.z = motion.z + 0.4; }
        else if key == 115 || key == 83 { motion.z = motion.z - 0.4; }
        else if key == 97 || key == 65 { motion.x = motion.x - 0.4; }
        else if key == 100 || key == 68 { motion.x = motion.x + 0.4; }
        else if key == 113 || key == 81 { motion.y = motion.y - 0.4; }
        else if key == 101 || key == 69 { motion.y = motion.y + 0.4; }
        else if key == 106 || key == 74 || key == 130897 { motion.yaw = motion.yaw - 3.0; }
        else if key == 108 || key == 76 || key == 130899 { motion.yaw = motion.yaw + 3.0; }
        else if key == 105 || key == 73 || key == 130898 { motion.pitch = motion.pitch - 3.0; }
        else if key == 107 || key == 75 || key == 130900 { motion.pitch = motion.pitch + 3.0; }
    }

    fn ak_player_move(camera: &mut AkRasterCamera, motion: AkPlayerMotion) -> Bool {
        if motion.x == 0.0 && motion.y == 0.0 && motion.z == 0.0 && motion.yaw == 0.0 && motion.pitch == 0.0 { return false; }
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

    fn ak_player_run(world: &AkWorld, library: &AkMeshLibrary) -> I32 {
        let window: Window = window_open("AK Engine",1280,720);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        assert(ak_frame_resize(&mut frame,1280,720));
        let mut camera: AkRasterCamera = ak_raster_camera(world, frame.width, frame.height);
        let clock: AkClockConfig = ak_clock_config(AkClockConfig(1.0/60.0,0.25,8));
        let mut timing: AkFrameTiming = ak_clock_reset(clock);
        let mut motion: AkPlayerMotion = zero<AkPlayerMotion>();
        let mut previous: U64 = os_monotonic_ns();
        let mut redraw: Bool = true;
        let mut visible: Bool = true;
        while true {
            if redraw && visible {
                ak_raster_scene(&mut frame,world,camera,library);
                window_pixels(&window,&frame.pixels,frame.width,frame.height);
                redraw = false;
            }
            let event: Array<U64,4> = window_poll(&window, 16);
            if event[0] == 1 || (event[0] == 5 && (event[1] == 27 || event[1] == 130843)) { break; }
            if event[0] == 5 { ak_player_key(&mut motion,event[1]); }
            if event[0] == 6 {
                visible = event[1] > 0 && event[2] > 0;
                if visible && ak_frame_resize(&mut frame,cast<USize>(event[1]),cast<USize>(event[2])) {
                    camera.tangent_x = camera.tangent_y * cast<F32>(frame.width) / cast<F32>(frame.height);
                    redraw = true;
                }
            }
            if event[0] == 7 { redraw = true; }
            let now: U64 = os_monotonic_ns();
            let delta: F64 = cast<F64>(saturating_sub(now,previous)) / 1000000000.0;
            previous = now;
            timing = ak_clock_begin(timing,clock,delta);
            while timing.pending > 0 {
                if ak_player_move(&mut camera,motion) { redraw = true; }
                motion = zero<AkPlayerMotion>();
                timing = ak_clock_consume(timing,clock);
            }
        }
        return 0;
    }

    fn ak_player_load(args: &AkPlayerArgs) -> AkSceneLoad {
        let scene: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        if len(&args.package_) == 0 { return ak_scene_load(scene); }
        let path: Slice<U8> = slice(&args.package_,0,len(&args.package_));
        let mut package_: AkPak = ak_pak_open(path);
        if package_.status != 0 { return AkSceneLoad(zero<AkScene>(),package_.status,0); }
        let index: USize = ak_pak_find(&package_,scene);
        let data_: OsRead = ak_pak_read(&mut package_,index,536870912);
        if data_.status != 0 { return AkSceneLoad(zero<AkScene>(),data_.status,0); }
        return ak_scene_parse(slice(&data_.bytes,0,len(&data_.bytes)));
    }

    fn main() -> I32 {
        let args: AkPlayerArgs = ak_player_args();
        if args.help || !args.valid {
            os_console(utf8_bytes("Usage: ak_player [scene.akscene] [--pak path.akpak] [--headless] [--save path.akscene] [--render path.bmp]\n"), !args.valid);
            if args.help && args.valid { return 0; }
            return 2;
        }
        let scene_path: Slice<U8> = slice(&args.scene,0,len(&args.scene));
        let loaded: AkSceneLoad = ak_player_load(&args);
        if loaded.status != 0 {
            ak_player_error(utf8_bytes("Scene"),scene_path,loaded.status,loaded.offset);
            return 1;
        }
        let scene: AkScene = move loaded.scene;
        if len(&args.save) != 0 {
            let path: Slice<U8> = slice(&args.save,0,len(&args.save));
            let status: I32 = ak_scene_save(&scene,path);
            if status != 0 { ak_player_error(utf8_bytes("Scene save"),path,status,0); return 1; }
        }
        if len(&args.image) == 0 {
            if args.headless { ak_player_scene_info(&scene); return 0; }
            if len(&args.save) != 0 { return 0; }
        }
        if !ak_player_assets_available(&scene.world) { return 1; }
        let library: AkMeshLibrary = ak_mesh_library();
        if len(&args.image) != 0 {
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            assert(ak_frame_resize(&mut frame,1280,720));
            let camera: AkRasterCamera = ak_raster_camera(&scene.world, frame.width, frame.height);
            ak_raster_scene(&mut frame,&scene.world,camera,&library);
            let path: Slice<U8> = slice(&args.image,0,len(&args.image));
            let status: I32 = ak_raster_save(&frame,path);
            if status != 0 { ak_player_error(utf8_bytes("Frame save"),path,status,0); return 1; }
            return 0;
        }
        return ak_player_run(&scene.world,&library);
    }
}
