module ak.level_overlay
import ak.flow
import ak.pause

native {
    fn ak_flow_bar(width: USize, height: USize) -> AkRect {
        let w: I32 = ak_ui_max(100,ak_ui_min(692,cast<I32>(width)*4/5));
        let h: I32 = ak_ui_max(16,ak_ui_min(52,cast<I32>(height)/7));
        return AkRect((cast<I32>(width)-w)/2,cast<I32>(height)/2+h,w,h);
    }
    fn ak_flow_count(mode: U32) -> USize {
        if mode == 2 { return 1; }
        if mode == 3 { return 2; }
        return 3;
    }
    fn ak_flow_action(f: &mut AkFlow, index: USize) -> Unit {
        let mut op: U32 = 333;
        if f.mode == 3 && index == 0 { op = 343; }
        if f.mode == 4 || f.mode == 5 {
            if index == 0 {
                op = 334;
                if f.mode == 4 && f.current+1 < len(&f.routes) { op = 335; }
            } else if index == 1 { op = 336; }
            else { op = 340; }
        }
        ak_flow_command(f,op);
    }
    fn ak_flow_keypress(f: &mut AkFlow, key: U32) -> Bool {
        let n: USize = ak_flow_count(f.mode);
        if key == 0x1ff0d || key == 32 || key == 0x40000 {
            let at: USize = f.choice; ak_flow_action(f,at);
        } else if key == 0x1ff1b || key == 0x40001 {
            if f.mode <= 3 { ak_flow_cancel(f); } else { f.choice = n-1; }
        } else if key == 0x1ff51 || key == 0x1ff52 || key == 0x4000a || key == 0x4000c {
            f.choice = (f.choice+n-1)%n;
        } else if key == 0x1ff53 || key == 0x1ff54 || key == 0x4000b || key == 0x4000d {
            f.choice = (f.choice+1)%n;
        } else { return false; }
        return true;
    }
    fn ak_flow_pointer(f: &mut AkFlow, width: USize, height: USize, x: I32, y: I32) -> Bool {
        let bar: AkRect = ak_flow_bar(width,height);
        let n: USize = ak_flow_count(f.mode);
        for i in 0..n {
            if ak_pause_hit(ak_pause_segment(bar,i,cast<I32>(n)),x,y) { ak_flow_action(f,i); return true; }
        }
        return false;
    }
    fn ak_flow_paint(h: &mut AkHud, f: &AkFlow) -> Unit {
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let screen: AkRect = AkRect(0,0,cast<I32>(h.layer.width),cast<I32>(h.layer.height));
        h.layer.bounds = screen; h.layer.serial = wrapping_add(h.layer.serial,U64(1));
        let b: AkRect = ak_flow_bar(h.layer.width,h.layer.height);
        let font: U32 = cast<U32>(ak_ui_max(8,ak_ui_min(19,ak_ui_min(b.h/2,b.w/25))));
        let mut title: Utf8 = "Loading";
        let mut accent: U32 = 0xff69e5c4;
        let mut label: Utf8 = "Cancel";
        let mut other: Utf8 = "Back";
        let mut slot: USize = f.current;
        if f.mode == 2 { slot = f.target; }
        if f.mode == 3 { title = "Level unavailable"; label = "Retry"; accent = 0xffffa281; }
        if f.back == 6 { other = "Quit"; if f.mode == 2 { label = "Quit"; } }
        if f.mode >= 4 {
            title = "Level complete"; label = "Restart"; other = "Start over";
            if f.mode == 5 { title = "Game over"; accent = 0xffffa281; }
            else if f.current+1 < len(&f.routes) { label = "Next level"; }
            else { title = "Game complete"; }
        }
        ak_pause_fill(h,screen,0xff0a131e,0);
        ak_pause_text(h,AkRect(b.x,b.y-b.h*4,b.w,b.h*3/2),font*2,3,accent,utf8_bytes(title));
        let detail: AkRect = AkRect(b.x,b.y-b.h*5/2,b.w,b.h);
        if f.mode == 3 {
            ak_pause_text(h,detail,font,3,0xffffded0,slice(&f.error,0,len(&f.error)));
        } else if slot < len(&f.routes) {
            let name: &Buffer<U8> = &f.routes[slot].name;
            ak_pause_text(h,detail,font,3,0xffeff6ff,slice(name,0,len(name)));
        }
        if f.mode == 2 {
            let mut phase: Utf8 = "Reading scene";
            if f.progress >= 30 { phase = "Building world"; }
            if f.progress >= 50 { phase = "Audio and textures"; }
            if f.progress >= 70 { phase = "Streaming assets"; }
            if f.progress == 100 { phase = "Ready"; }
            let mut pct: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut pct,cast<U64>(f.progress)); push(&mut pct,U8(37));
            let line: AkRect = AkRect(b.x,b.y-b.h*3/2,b.w,b.h*3/4);
            ak_pause_text(h,line,font,3,0xffa4bed4,utf8_bytes(phase));
            ak_pause_text(h,line,font,5,accent,slice(&pct,0,len(&pct)));
            let track: AkRect = AkRect(b.x,b.y-b.h/2,b.w,ak_ui_max(3,b.h/7));
            ak_pause_fill(h,track,0xff273b50,3);
            ak_pause_fill(h,AkRect(track.x,track.y,ak_ui_max(1,b.w*cast<I32>(f.progress)/100),track.h),accent,3);
        }
        let labels: Array<Utf8,3> = array<Array<Utf8,3>>(label,other,"Quit");
        let n: USize = ak_flow_count(f.mode);
        for i in 0..n { ak_pause_button(h,ak_pause_segment(b,i,cast<I32>(n)),font,utf8_bytes(labels[i]),f.choice == i,true); }
    }
}
