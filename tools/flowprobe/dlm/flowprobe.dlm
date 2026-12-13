module ak.flowprobe
import ak.level_overlay

native {
    fn flowprobe_controls(f: &mut AkFlow) -> I32 {
        if ak_level_order(f,utf8_bytes("load ../escaping.akscene")) || ak_level_order(f,utf8_bytes("load ")) { return 1; }
        ak_flow_command(f,337);
        if f.mode != 1 { return 2; }
        ak_flow_command(f,342);
        if f.mode != 0 { return 3; }
        ak_flow_command(f,338);
        if f.mode != 4 || !ak_flow_keypress(f,0x4000b) || f.choice != 1 { return 4; }
        if !ak_flow_keypress(f,0x1ff51) || f.choice != 0 || !ak_flow_keypress(f,0x1ff0d) || f.target != 1 || f.mode != 2 { return 5; }
        let b: AkRect = ak_flow_bar(640,360);
        if ak_flow_pointer(f,640,360,0,0) || !ak_flow_pointer(f,640,360,b.x+5,b.y+5) || f.mode != 4 { return 6; }
        ak_flow_command(f,339);
        if f.mode != 5 || !ak_flow_keypress(f,0x40000) || f.target != 0 || f.mode != 2 { return 7; }
        if !ak_flow_keypress(f,0x1ff1b) || f.mode != 5 { return 8; }
        let mut user: AkPlayerUser = zero<AkPlayerUser>();
        user.menu.row = 6;
        ak_pause_activate(&mut user,0);
        if user.menu.confirm != 16 || user.menu.request != 0 { return 9; }
        ak_pause_activate(&mut user,0);
        if user.menu.request != 16 { return 10; }
        return 0;
    }

    fn main() -> I32 {
        if os_arg_count() != 1 { return 11; }
        let mut f: AkFlow = zero<AkFlow>();
        let src: AkAssetSource = zero<AkAssetSource>();
        if !ak_flow_add(&mut f,utf8_bytes("Scenes/First.akscene"),os_arg(0)) ||
            !ak_flow_add(&mut f,utf8_bytes("Scenes/Second.akscene"),os_arg(0)) ||
            ak_flow_add(&mut f,utf8_bytes("scenes/FIRST.akscene"),os_arg(0)) { return 12; }
        let control: I32 = flowprobe_controls(&mut f);
        if control != 0 { return control; }
        f.mode = 0;
        let mut host: AkScriptHost = zero<AkScriptHost>();
        let mut ctx: AkScriptContext = zero<AkScriptContext>();
        ctx.entity = AkScriptRef(8,3);
        ak_preload_level(&mut ctx,utf8_bytes("scenes/SECOND.akscene"));
        host.level_request = ctx.output.signals[0]; host.rate = 0.25;
        if !ak_flow_script(&mut f,&mut host) || f.mode != 0 || f.phase != 1 || f.target != 1 || f.rate != 0.25 { return 13; }
        ak_flow_poll(&mut f,&src,false,false);
        if len(&f.flight) != 1 || f.phase != 2 || f.started != 1 { return 14; }
        let gen: U64 = f.serial;
        ak_flow_command(&mut f,333);
        if f.serial == gen || f.phase != 0 || !ak_flow_notify(&mut f,&mut host) { return 15; }
        if len(&host.pending) != 1 || host.pending[0].event.code != 3 || host.pending[0].target.index != 8 { return 16; }
        // Replace a running task before draining its result. Only the new serial may surface.
        ak_flow_request(&mut f,0,true,ctx.entity);
        let end: U64 = os_monotonic_ns()+10000000000;
        while f.phase == 1 || f.phase == 2 {
            ak_flow_poll(&mut f,&src,false,false);
            if os_monotonic_ns() > end { return 17; }
        }
        if f.phase != 3 || f.data_.serial != f.serial || f.bytes == 0 || f.started != 2 || f.current != 0 { return 18; }
        ak_flow_ready(&mut f);
        if !ak_flow_notify(&mut f,&mut host) || len(&host.pending) != 2 || host.pending[1].event.kind != 7 ||
            host.pending[1].event.code != 1 || f.progress != 100 || f.mode != 0 { return 19; }
        ak_flow_command(&mut f,332);
        if f.mode != 2 || f.phase != 5 || f.started != 2 { return 20; }
        ak_flow_enter(&mut f);
        if f.phase != 0 || f.activated != 1 || f.rate != 1.0 { return 21; }
        ak_flow_request(&mut f,1,false,ctx.entity);
        ak_flow_poll(&mut f,&src,false,false);
        ak_flow_request(&mut f,0,false,ctx.entity);
        ak_flow_poll(&mut f,&src,false,true);
        if f.phase != 3 || f.target != 0 || f.data_.serial != f.serial || len(&f.flight) != 0 || f.started != 4 { return 22; }
        ak_flow_cancel(&mut f);
        ak_flow_command(&mut f,340);
        ak_flow_command(&mut f,334);
        if f.mode != 6 || f.phase != 0 { return 23; }
        os_console(utf8_bytes("Flow probe passed (worker replacement, ownership, events, menu, state transitions)\n"),false);
        return 0;
    }
}
