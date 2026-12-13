module ak.playprobe
import ak.pause

native {
    fn play_input() -> I32 {
        let mut p: AkPreferences = ak_preferences_default();
        if !ak_preferences_valid(&p) || ak_control_bind(&mut p,0,0x1ff1b) ||
            ak_control_bind(&mut p,2,0x40007) || ak_control_bind(&mut p,66,119) { return 1; }
        if !ak_control_bind(&mut p,0,115) || p.keys[3] != 119 || !ak_preferences_valid(&p) { return 2; }
        if !ak_control_bind(&mut p,1,118) || !ak_control_bind(&mut p,31,0x30006) { return 3; }
        let mut input: AkInputState = zero<AkInputState>();
        let mut s: AkControlState = zero<AkControlState>();
        let mut event: Array<U64,4> = array<Array<U64,4>>(10,118,0,0);
        ak_input_event(&mut input,&event);
        let mut c: AkControls = ak_control_evaluate(&s,&input,&p);
        if c.z != 1.0 || !ak_input_triggered(c.buttons.pressed,17) { return 4; }
        ak_control_finish(&mut s,&mut input,c.buttons.active);
        event[2] = 1; ak_input_event(&mut input,&event);
        c = ak_control_evaluate(&s,&input,&p);
        if c.z != 1.0 || c.buttons.pressed != 0 { return 5; }
        event[0] = 11; ak_input_event(&mut input,&event);
        event[0] = 10; event[2] = 0; ak_input_event(&mut input,&event);
        c = ak_control_evaluate(&s,&input,&p);
        if !ak_input_triggered(c.buttons.pressed,17) { return 6; }
        ak_control_finish(&mut s,&mut input,c.buttons.active);
        event[0] = 11; ak_input_event(&mut input,&event);
        event = array<Array<U64,4>>(8,0,0,1); ak_control_pointer(&mut s,&mut input,&event);
        c = ak_control_evaluate(&s,&input,&p);
        if !ak_input_triggered(c.released,17) || !ak_input_triggered(c.buttons.pressed,30) { return 7; }
        ak_control_finish(&mut s,&mut input,c.buttons.active);
        event = array<Array<U64,4>>(2,10,10,3); ak_control_pointer(&mut s,&mut input,&event);
        event = array<Array<U64,4>>(4,20,30,0); ak_control_pointer(&mut s,&mut input,&event);
        c = ak_control_evaluate(&s,&input,&p);
        if abs(c.dx-1.5) > 0.0001 || abs(c.dy-3.0) > 0.0001 || !ak_input_triggered(c.buttons.active,35) { return 8; }
        p.value[15] = 1; c = ak_control_evaluate(&s,&input,&p);
        if c.dy >= 0.0 { return 9; }
        event = array<Array<U64,4>>(12,0,0,0); ak_input_event(&mut input,&event);
        ak_control_reset(&mut s,&mut input);
        c = ak_control_evaluate(&s,&input,&p);
        if c.buttons.active != 0 || c.dx != 0.0 || c.dy != 0.0 || len(&input.keys) != 0 { return 10; }
        return 0;
    }

    fn play_pad() -> I32 {
        let mut bytes: Buffer<U8> = buffer<U8>(16);
        let masks: Array<U16,14> = array<Array<U16,14>>(4096,8192,16384,32768,256,512,32,16,64,128,4,8,1,2);
        for i in 0..14 {
            write_le<U16>(&mut bytes,4,masks[i]);
            if ak_pad_xinput(1,&bytes).buttons != (U32(1) << cast<U32>(i)) { return 11; }
        }
        write_le<U16>(&mut bytes,4,4096); write_le<U16>(&mut bytes,8,32768); write_le<U16>(&mut bytes,10,32767);
        bytes[6] = 255;
        let mut pad: AkPadSample = ak_pad_xinput(2,&bytes);
        if pad.lx != -1.0 || pad.ly != 1.0 || pad.lt != 1.0 { return 12; }
        let mut s: AkControlState = zero<AkControlState>();
        let mut input: AkInputState = zero<AkInputState>();
        let p: AkPreferences = ak_preferences_default();
        ak_control_pad(&mut s,pad,18,true);
        if s.edges != 0 || s.down != 0 { return 13; }
        pad = AkPadSample(2,0,0.12,0.1,0.0,0.0,0.09,0.0);
        ak_control_pad(&mut s,pad,18,true);
        if ak_control_evaluate(&s,&input,&p).x != 0.0 { return 14; }
        pad.lx = 0.59; pad.ly = 0.0; pad.rt = 0.8; pad.buttons = 1;
        ak_control_pad(&mut s,pad,18,true);
        let mut c: AkControls = ak_control_evaluate(&s,&input,&p);
        if abs(c.x-0.5) > 0.0001 || !ak_input_triggered(c.buttons.pressed,30) || !ak_input_triggered(c.buttons.active,34) { return 15; }
        ak_control_finish(&mut s,&mut input,c.buttons.active);
        pad.rt = 0.51; ak_control_pad(&mut s,pad,18,true);
        c = ak_control_evaluate(&s,&input,&p);
        if c.buttons.pressed != 0 || !ak_input_triggered(c.buttons.active,34) { return 16; }
        pad.lx = 1.0; pad.ly = 1.0; ak_control_pad(&mut s,pad,18,true);
        c = ak_control_evaluate(&s,&input,&p);
        if abs(c.x*c.x+c.z*c.z-1.0) > 0.0001 { return 17; }
        let event: Array<U64,4> = array<Array<U64,4>>(10,100,0,0);
        ak_input_event(&mut input,&event);
        if ak_control_evaluate(&s,&input,&p).x != 1.0 { return 18; }
        ak_control_reset(&mut s,&mut input); ak_control_pad(&mut s,pad,18,false);
        ak_control_pad(&mut s,pad,18,true);
        if ak_control_evaluate(&s,&input,&p).buttons.active != 0 { return 19; }
        ak_control_pad(&mut s,zero<AkPadSample>(),18,true);
        if s.port != 0 || s.down != 0 || s.edges != 0 { return 20; }
        return 0;
    }

    fn play_menu() -> I32 {
        let mut u: AkPlayerUser = zero<AkPlayerUser>(); u.preferences = ak_preferences_default();
        ak_pause_open(&mut u,3);
        ak_pause_key(&mut u,0x1ff0d); ak_pause_key(&mut u,115);
        if u.menu.draft.keys[0] != 115 || u.menu.draft.keys[3] != 119 || u.menu.notice != 10 { return 21; }
        ak_pause_key(&mut u,0x1ff51); ak_pause_key(&mut u,0x1ff0d); ak_pause_pad(&mut u,1);
        if u.menu.draft.keys[2] != 0x40000 || u.menu.capture != 0 { return 22; }
        ak_pause_key(&mut u,0x1ffff);
        if u.menu.draft.keys[2] != 0 { return 23; }
        ak_pause_pad(&mut u,2);
        if u.menu.open || u.preferences.keys[0] != 119 { return 24; }
        ak_pause_open(&mut u,2);
        let l: AkPauseLayout = ak_pause_layout(1280,720);
        let bar: AkRect = ak_pause_bar(ak_pause_options(l.rows));
        let mut event: Array<U64,4> = array<Array<U64,4>>(2,cast<U64>(bar.x+bar.w/2),cast<U64>(bar.y+5),1);
        if !ak_pause_event(&mut u,&event,l) || u.menu.draft.value[7] != 50 || !u.menu.drag { return 25; }
        event[0] = 4; event[1] = 0;
        if !ak_pause_event(&mut u,&event,l) || u.menu.draft.value[7] != 0 { return 26; }
        event[0] = 3; ak_pause_event(&mut u,&event,l);
        if u.menu.drag { return 27; }
        ak_pause_key(&mut u,0x1ff50);
        if u.menu.draft.value[7] != 100 { return 28; }
        ak_pause_pad(&mut u,32); ak_pause_pad(&mut u,4096); ak_pause_fit(&mut u.menu,5);
        if u.menu.tab != 3 || u.menu.row != 21 || u.menu.first != 17 { return 29; }
        u.menu.tab = 5; u.menu.row = 2; u.menu.col = 0; u.menu.slots[2].exists = true;
        ak_pause_key(&mut u,0x1ff0d);
        if u.menu.request != 0 || u.menu.confirm != 3 { return 30; }
        ak_pause_key(&mut u,0x1ff1b);
        if !u.menu.open || u.menu.confirm != 0 { return 31; }
        ak_pause_key(&mut u,0x1ff0d); ak_pause_key(&mut u,0x1ff0d);
        if u.menu.request != 3 { return 32; }
        let mut world: AkWorld = zero<AkWorld>(); let library: AkMeshLibrary = zero<AkMeshLibrary>();
        let mut hud: AkHud = zero<AkHud>();
        let widths: Array<USize,5> = array<Array<USize,5>>(1280,640,420,150,1);
        for i in 0..5 {
            let w: USize = widths[i]; let h: USize = w*9/16+1;
            if !ak_ui_layout(&mut hud,&world,w,h,0,true) { return 33; }
            for j in 0..6 {
                u.menu.tab = j; u.menu.row = 0;
                hud.dirty = true; ak_ui_paint(&mut hud,&world,&library);
                ak_pause_paint(&mut hud,&mut u.menu,w,h);
                if len(&hud.layer.pixels) != w*h || hud.layer.bounds.w != cast<I32>(w) { return 34; }
            }
        }
        let mut p: AkPreferences = ak_preferences_default();
        p.value[2] = 2; p.value[3] = 40; p.value[4] = 0; p.value[5] = 1;
        let post: AkPost = ak_user_post(&p,zero<AkPost>());
        if !post.enabled || post.values[0] != 2.0 || post.values[2] != 0.0 || post.film[6] != 0.5 { return 35; }
        return 0;
    }

    fn play_widgets() -> I32 {
        let mut world: AkWorld = zero<AkWorld>(); let mut h: AkHud = zero<AkHud>();
        let mut host: AkScriptHost = zero<AkScriptHost>(); let mut s: AkControlState = zero<AkControlState>();
        let p: AkPreferences = ak_preferences_default();
        let root: AkEntityId = ak_ecs_create(&mut world,ak_text_copy(utf8_bytes("Canvas")));
        let item: AkEntityId = ak_ecs_create(&mut world,ak_text_copy(utf8_bytes("Toggle")));
        world.entities[0].widget = ak_widget_default(1); world.entities[1].widget = ak_widget_default(5);
        world.entities[1].widget.value = 0.0; world.entities[1].family.parent = root;
        push(&mut world.widgets,root.index); push(&mut world.widgets,item.index);
        if !ak_ui_layout(&mut h,&world,1280,720,0,true) { return 36; }
        s.edges = 8192; s.down = s.edges;
        if !ak_control_widgets(&mut s,&p,&mut h,&mut host,&mut world) || h.focus != 2 || s.down != 0 { return 37; }
        s.edges = 1; s.down = 1;
        if !ak_control_widgets(&mut s,&p,&mut h,&mut host,&mut world) || world.entities[1].widget.value != 1.0 { return 38; }
        if s.edges != 0 || s.down != 0 { return 39; }
        s.edges = 2; s.down = 2;
        if !ak_control_widgets(&mut s,&p,&mut h,&mut host,&mut world) || h.focus != 0 { return 40; }
        return 0;
    }
    fn play_storage(directory: Slice<U8>) -> I32 {
        let mut u: AkPlayerUser = zero<AkPlayerUser>();
        ak_user_init(&mut u,directory,7);
        ak_pause_open(&mut u,3);
        ak_pause_key(&mut u,0x1ff0d); ak_pause_key(&mut u,116);
        ak_pause_key(&mut u,0x1ffc7);
        if u.menu.notice != 1 || u.preferences.keys[0] != 116 { return 41; }
        let profile: Slice<U8> = slice(&u.profile,0,len(&u.profile));
        let mut p: AkPreferences = ak_preferences_default();
        if ak_preferences_load(&mut p,profile) != 0 || p.keys[0] != 116 { return 42; }
        p.value[7] = 0;
        if ak_preferences_save(&p,profile) != 0 || os_file_write_atomic(profile,utf8_bytes("broken")) != 0 { return 43; }
        if ak_preferences_load(&mut p,profile) != 1 || p.value[7] != 100 || p.keys[0] != 116 { return 44; }
        p.value[13] = 105; if ak_preferences_save(&p,profile) == 0 { return 45; }
        let raw: Slice<U8> = utf8_bytes("AKSCENE 6\nname \"Test\"\nentity 1 1 \"Test\" 0 1 -2 0 0 0 1 1 1\n");
        let parsed: AkSceneLoad = ak_scene_parse(raw); if parsed.status != 0 { return 46; }
        let mut scene: AkScene = move parsed.scene;
        let mut game: AkGameState = ak_scripts_start(&mut scene);
        let mut mix: AkMediaState = zero<AkMediaState>();
        let mut source: AkAssetSource = ak_asset_source_open(directory,utf8_bytes(""));
        let mut view: AkSaveView = zero<AkSaveView>();
        let file: Buffer<U8> = ak_user_slot(&u,1); let path: Slice<U8> = slice(&file,0,len(&file));
        game.ticks = 17; game.score = 33; view.time = 0.5;
        if ak_save_write(path,7,&mut scene,&mut game,&mut mix,view) != 0 { return 47; }
        game.ticks = 58; game.score = 12; view.time = 3.0;
        if ak_save_read(path,8,raw,&mut source,&mut scene,&mut game,&mut mix,&mut view) == 0 { return 48; }
        if game.score != 12 || game.ticks != 58 || view.time != 3.0 { return 49; }
        if ak_save_read(path,7,raw,&mut source,&mut scene,&mut game,&mut mix,&mut view) != 0 { return 50; }
        if game.score != 33 || game.ticks != 17 || view.time != 0.5 { return 51; }
        let content: OsRead = os_file_read(path,1048576);
        if content.status != 0 || len(&content.bytes) <= 120 { return 52; }
        let mut damaged: AkArchive = AkArchive(move content.bytes,119,false,false);
        if !ak_archive_end(&mut damaged) || os_file_write_atomic(path,slice(&damaged.bytes,0,damaged.at)) != 0 { return 53; }
        game.score = 888; view.time = 8.0;
        if ak_save_read(path,7,raw,&mut source,&mut scene,&mut game,&mut mix,&mut view) != -85 { return 54; }
        if game.score != 888 || view.time != 8.0 || game.host.stopped || len(&scene.world.order) != 1 { return 55; }
        os_console(utf8_bytes("Rebind, apply, profile backup and transactional restore OK\n"),false);
        return 0;
    }

    trust "ak.virtual_pad";
    extern "C" fn SDL_JoystickAttachVirtual(kind: I32, axes: I32, buttons: I32, hats: I32) -> I32 from "ak.virtual_pad" guarantees(NoUnwind);
    extern "C" fn SDL_JoystickDetachVirtual(index: I32) -> I32 from "ak.virtual_pad" guarantees(NoUnwind);
    extern "C" fn SDL_JoystickOpen(index: I32) -> OpaqueHandle from "ak.virtual_pad" guarantees(NoUnwind);
    extern "C" fn SDL_JoystickSetVirtualAxis(pad: OpaqueHandle, axis: I32, value: I16) -> I32 from "ak.virtual_pad" guarantees(NoUnwind);
    extern "C" fn SDL_JoystickSetVirtualButton(pad: OpaqueHandle, button: I32, value: U8) -> I32 from "ak.virtual_pad" guarantees(NoUnwind);
    extern "C" fn SDL_JoystickClose(pad: OpaqueHandle) -> Unit from "ak.virtual_pad" guarantees(NoUnwind);

    unsafe fn play_virtual() -> I32 {
        let lib: OsLibrary = os_open_system_library(utf8_bytes("libSDL2-2.0.so.0"));
        if !os_library_is_open(&lib) { return 61; }
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("SDL_JoystickAttachVirtual","SDL_JoystickDetachVirtual",
            "SDL_JoystickOpen","SDL_JoystickSetVirtualAxis","SDL_JoystickSetVirtualButton","SDL_JoystickClose");
        let mut api: Array<RawFnPtr,6> = zero<Array<RawFnPtr,6>>();
        for i in 0..6 {
            api[i] = os_library_procedure(&lib,utf8_bytes(names[i]));
            if api[i] == zero<RawFnPtr>() { return 62; }
        }
        let mut device: AkPadDevice = zero<AkPadDevice>();
        if !ak_pad_open(&mut device) { return 63; }
        device.attempted = true;
        let index: I32 = call_trusted(SDL_JoystickAttachVirtual,api[0],1,6,15,0);
        if index < 0 { return 64; }
        let pad: OpaqueHandle = call_trusted(SDL_JoystickOpen,api[2],index);
        if pad == handle(null<U8>()) { return 65; }
        let mut result: I32 = 0;
        if call_trusted(SDL_JoystickSetVirtualAxis,api[3],pad,0,16384) != 0 ||
            call_trusted(SDL_JoystickSetVirtualButton,api[4],pad,0,1) != 0 { result = 66; }
        let a: AkPadSample = ak_pad_poll(&mut device,1,1);
        if a.port != 1 || (a.buttons & 1) == 0 || abs(a.lx-0.5) > 0.0001 { result = 67; }
        if ak_pad_poll(&mut device,2,2).port != 0 { result = 68; }
        if ak_pad_poll(&mut device,0,3).port != 1 { result = 69; }
        call_trusted(SDL_JoystickClose,api[5],pad);
        if call_trusted(SDL_JoystickDetachVirtual,api[1],index) != 0 { return 70; }
        if ak_pad_poll(&mut device,0,4).port != 0 { return 71; }
        let again: I32 = call_trusted(SDL_JoystickAttachVirtual,api[0],1,6,15,0);
        if again < 0 { return 72; }
        if ak_pad_poll(&mut device,0,600000000).port != 1 { result = 73; }
        if call_trusted(SDL_JoystickDetachVirtual,api[1],again) != 0 { return 74; }
        if result == 0 { os_console(utf8_bytes("SDL2 virtual controller, port selection and hotplug OK\n"),false); }
        return result;
    }

    fn main() -> I32 {
        if os_arg_count() == 2 {
            let option: Buffer<U8> = os_arg(0); let path: Buffer<U8> = os_arg(1);
            if ak_text_equal(slice(&option,0,len(&option)),utf8_bytes("--storage")) {
                return play_storage(slice(&path,0,len(&path)));
            }
        }
        if os_arg_count() == 1 {
            let option: Buffer<U8> = os_arg(0);
            if ak_text_equal(slice(&option,0,len(&option)),utf8_bytes("--virtual-pad")) {
                unsafe { return play_virtual(); }
            }
        }
        let input: I32 = play_input(); if input != 0 { return input; }
        let pad: I32 = play_pad(); if pad != 0 { return pad; }
        let widgets: I32 = play_widgets(); if widgets != 0 { return widgets; }
        let menu: I32 = play_menu(); if menu != 0 { return menu; }
        os_console(utf8_bytes("Input, pad mapping, hysteresis, focus, bindings, pause navigation and layout OK\n"),false);
        return 0;
    }
}
