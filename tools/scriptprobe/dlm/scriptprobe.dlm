module ak.scriptprobe
import ak.simulation

native {
    fn probe_swap(game: &mut AkGameState, scene: &AkScene, index: USize) -> I32 {
        let path: Buffer<U8> = os_arg(index);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),64);
        if file.status != 0 { return -100; }
        if os_file_write_atomic(slice(&game.host.path,0,len(&game.host.path)),slice(&file.bytes,0,len(&file.bytes))) != 0 { return -101; }
        let tick: U64 = game.ticks;
        let elapsed: F64 = game.elapsed;
        return ak_script_poll(&mut game.host,scene,tick,elapsed,true);
    }

    fn probe_tick(game: &mut AkGameState, scene: &mut AkScene) -> Bool {
        return ak_simulation_frame(scene,game,zero<AkCharacterInput>(),1.0/60.0);
    }

    fn main() -> I32 {
        if os_arg_count() != 5 { return 1; }
        let file: Buffer<U8> = os_arg(0);
        let path: Buffer<U8> = os_arg(1);
        let mut loaded: AkSceneLoad = ak_scene_load(slice(&file,0,len(&file)));
        if loaded.status != 0 { return 2; }
        let mut scene: AkScene = move loaded.scene;
        let mut game: AkGameState = ak_scripts_start(&mut scene);
        if !ak_scripts_open(&mut game,&scene,slice(&path,0,len(&path))) || len(&game.host.instances) != 2 { return 3; }
        let first: U64 = game.host.revision;
        game.host.break_event = true; game.host.break_code = 22;
        game.host.held = 24; game.host.pressed = 8;
        if !probe_tick(&mut game,&mut scene) || !game.host.pause || game.host.instances[0].state[0] != 11.0 ||
            game.host.instances[1].state[0] != 3.0 || game.host.instances[0].state[3] != 0.0 ||
            game.host.instances[0].state[6] != 1.0 || len(&game.host.pending) != 1 { return 4; }
        if probe_swap(&mut game,&scene,2) != -23 || game.host.revision != first || game.host.reloads != 0 { return 5; }
        if !probe_tick(&mut game,&mut scene) || game.host.pause || game.host.instances[0].state[0] != 12.0 ||
            game.host.instances[0].state[3] != 7.0 || game.host.instances[0].state[6] != 1.0 { return 6; }
        if probe_swap(&mut game,&scene,3) != 91 || game.host.revision != first ||
            game.host.instances[0].state[1] != 0.0 || game.host.instances[0].state[0] != 12.0 { return 7; }
        if probe_swap(&mut game,&scene,4) != 0 || game.host.revision == first || game.host.reloads != 1 ||
            game.host.instances[0].state[1] != 1.0 || game.host.instances[0].state[0] != 12.0 { return 8; }
        game.host.break_tick = 3;
        if !probe_tick(&mut game,&mut scene) || game.ticks != 3 || !game.host.pause ||
            game.host.instances[0].state[0] != 14.0 || game.host.instances[0].state[2] != 5.0 { return 9; }
        if probe_swap(&mut game,&scene,4) != 0 || game.host.reloads != 1 { return 10; }
        for i in 0..100 {
            if !probe_tick(&mut game,&mut scene) || game.host.pause { return 11; }
        }
        if game.host.instances[0].state[0] != 214.0 || game.host.instances[0].state[2] != 255.0 ||
            game.host.written != 208 || game.host.instances[0].state[5] != 0.0 { return 12; }
        if !ak_scripts_close(&mut game,&mut scene) || !ak_scripts_close(&mut game,&mut scene) ||
            game.host.instances[0].state[5] != 1.0 || len(&game.host.images) != 0 { return 13; }
        os_console(utf8_bytes("DLM lifecycle, events, migration, rollback, timers and breakpoints passed\n"),false);
        return 0;
    }
}
