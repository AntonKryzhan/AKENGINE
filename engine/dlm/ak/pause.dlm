module ak.pause
import ak.savegame
import ak.ui_events

native {
    record AkPause repr(C) {
        open: Bool; tab: USize; row: USize; col: USize; first: USize; capture: USize;
        confirm: U32; request: U32; drag: Bool; notice: U32; port: U32;
        draft: AkPreferences; slots: Array<AkSaveInfo,7>;
    }
    record AkPlayerUser repr(C) {
        profile: Buffer<U8>; folder: Buffer<U8>; scene_path: Buffer<U8>; key: U64;
        preferences: AkPreferences; menu: AkPause; view: AkSaveView;
        toast: U32; until: U64;
    }
    record AkPauseLayout repr(C) {
        box_: AkRect; tabs: AkRect; rows: AkRect; footer: AkRect; line: I32; font: U32; count: USize;
    }

    fn ak_user_level(u: &mut AkPlayerUser, key: U64) -> Unit {
        u.key = key; u.view = zero<AkSaveView>(); u.menu = zero<AkPause>(); u.toast = 0;
        let path: Slice<U8> = slice(&u.profile,0,len(&u.profile));
        let directory: Slice<U8> = slice(&path,0,ak_settings_parent(path));
        let mut folder: Buffer<U8> = ak_text_copy(utf8_bytes("Saves/"));
        ak_text_unsigned(&mut folder,key);
        u.folder = ak_asset_join(directory,slice(&folder,0,len(&folder)));
    }
    fn ak_user_init(u: &mut AkPlayerUser, directory: Slice<U8>, key: U64) -> I32 {
        u.profile = ak_asset_join(directory,utf8_bytes("player.akuser"));
        ak_user_level(u,key);
        u.preferences = ak_preferences_default();
        return ak_preferences_load(&mut u.preferences,slice(&u.profile,0,len(&u.profile)));
    }
    fn ak_user_slot(u: &AkPlayerUser, index: USize) -> Buffer<U8> {
        let names: Array<Utf8,7> = array<Array<Utf8,7>>("auto.aksave","slot1.aksave","slot2.aksave",
            "slot3.aksave","slot4.aksave","slot5.aksave","quick.aksave");
        return ak_asset_join(slice(&u.folder,0,len(&u.folder)),utf8_bytes(names[index]));
    }
    fn ak_user_post(p: &AkPreferences, scene: AkPost) -> AkPost {
        let mut post: AkPost = scene;
        if p.value[2] == 1 { post.enabled = false; }
        if p.value[2] == 2 && !post.enabled { post = ak_post_defaults(); }
        if !post.enabled { return post; }
        if p.value[3] != 20 { post.values[0] = ak_math_clamp(post.values[0]+(cast<F32>(p.value[3])-20.0)*0.1,-12.0,12.0); }
        if p.value[4] != 100 { post.values[2] = ak_math_clamp(post.values[2]*cast<F32>(p.value[4])*0.01,0.0,4.0); }
        if p.value[5] != 0 {
            let scales: Array<F32,5> = array<Array<F32,5>>(0.0,0.5,0.67,0.8,1.0);
            post.film[6] = scales[cast<USize>(p.value[5])];
            post.film[7] = ak_geo_min_scalar(post.film[7],post.film[6]);
        }
        return post;
    }
    fn ak_user_width(p: &AkPreferences) -> USize {
        let widths: Array<USize,5> = array<Array<USize,5>>(1280,960,1600,1920,2560);
        return widths[cast<USize>(p.value[0])];
    }
    fn ak_user_interval(p: &AkPreferences) -> U64 {
        let hz: Array<U64,6> = array<Array<U64,6>>(0,30,60,90,120,144);
        let limit: U64 = hz[cast<USize>(p.value[6])];
        if limit == 0 { return 0; }
        return 1000000000/limit;
    }

    fn ak_pause_name(tab: USize) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Main","Video","Audio","Controls","Gamepad","Saves");
        return names[tab];
    }
    fn ak_pause_rows(tab: USize) -> USize {
        let counts: Array<USize,6> = array<Array<USize,6>>(8,7,6,22,5,7);
        return counts[tab];
    }
    fn ak_pause_field(tab: USize, row: USize) -> USize {
        if tab == 1 { return row; }
        if tab == 2 { return row+7; }
        if tab == 4 { return row+13; }
        return 18;
    }
    fn ak_pause_label(tab: USize, row: USize) -> Utf8 {
        if tab == 0 {
            let main: Array<Utf8,8> = array<Array<Utf8,8>>("Resume game","Save and load","Quick save","Quick load","Save at checkpoints","Quit game","Restart level","Startup level");
            return main[row];
        }
        if tab == 1 {
            let video: Array<Utf8,7> = array<Array<Utf8,7>>("Window size *","Renderer *","Post-processing","Exposure","Bloom","Render scale","Frame limit");
            return video[row];
        }
        if tab == 2 { return ak_bus_name(row); }
        if tab == 3 { return ak_control_name(row); }
        if tab == 4 {
            let pad: Array<Utf8,5> = array<Array<Utf8,5>>("Stick dead zone","Stick sensitivity","Invert look Y","Mouse sensitivity","Controller port");
            return pad[row];
        }
        let slots: Array<Utf8,7> = array<Array<Utf8,7>>("Checkpoint","Slot 1","Slot 2","Slot 3","Slot 4","Slot 5","Quick");
        return slots[row];
    }
    fn ak_pause_value(field_: USize, value: U32) -> Buffer<U8> {
        let i: USize = cast<USize>(value);
        if field_ == 0 {
            let v: Array<Utf8,5> = array<Array<Utf8,5>>("1280 x 720","960 x 540","1600 x 900","1920 x 1080","2560 x 1440");
            return ak_text_copy(utf8_bytes(v[i]));
        }
        if field_ == 1 {
            let v: Array<Utf8,4> = array<Array<Utf8,4>>("Default","Software","Vulkan deferred","Vulkan hybrid");
            return ak_text_copy(utf8_bytes(v[i]));
        }
        if field_ == 2 {
            let v: Array<Utf8,3> = array<Array<Utf8,3>>("Scene","Off","On");
            return ak_text_copy(utf8_bytes(v[i]));
        }
        if field_ == 5 {
            let v: Array<Utf8,5> = array<Array<Utf8,5>>("Scene","50%","67%","80%","100%");
            return ak_text_copy(utf8_bytes(v[i]));
        }
        if field_ == 6 {
            let v: Array<Utf8,6> = array<Array<Utf8,6>>("Uncapped","30 FPS","60 FPS","90 FPS","120 FPS","144 FPS");
            return ak_text_copy(utf8_bytes(v[i]));
        }
        if field_ == 15 || field_ == 18 {
            if i == 0 { return ak_text_copy(utf8_bytes("Off")); }
            return ak_text_copy(utf8_bytes("On"));
        }
        if field_ == 17 && i == 0 { return ak_text_copy(utf8_bytes("Automatic")); }
        let mut out: Buffer<U8> = buffer<U8>(0);
        if field_ == 3 {
            let mut tenths: U32 = 0;
            if value < 20 { push(&mut out,U8(45)); tenths = 20-value; }
            else { if value > 20 { push(&mut out,U8(43)); } tenths = value-20; }
            ak_text_unsigned(&mut out,cast<U64>(tenths/10)); push(&mut out,U8(46));
            ak_text_unsigned(&mut out,cast<U64>(tenths%10)); ak_text_append(&mut out,utf8_bytes(" EV"));
        } else {
            if field_ == 17 { ak_text_append(&mut out,utf8_bytes("Port ")); }
            ak_text_unsigned(&mut out,cast<U64>(value)); if field_ != 17 { push(&mut out,U8(37)); }
        }
        return move out;
    }
    fn ak_pause_layout(width: USize, height: USize) -> AkPauseLayout {
        let sw: I32 = cast<I32>(width); let sh: I32 = cast<I32>(height);
        let w: I32 = ak_ui_max(120,ak_ui_min(840,sw-32)); let h: I32 = ak_ui_max(172,ak_ui_min(600,sh-32));
        let x: I32 = (sw-w)/2; let y: I32 = (sh-h)/2;
        let edge: I32 = ak_ui_min(26,w/23);
        let head: I32 = ak_ui_min(70,h/8); let nav: I32 = ak_ui_min(41,h/10);
        let foot: I32 = ak_ui_min(98,h/5);
        let rows: AkRect = AkRect(x+edge,y+head+nav+12,w-edge*2,h-head-nav-foot-12);
        let line: I32 = ak_ui_max(22,ak_ui_min(46,rows.h/7));
        let count: USize = cast<USize>(ak_ui_max(1,rows.h/line));
        let font: U32 = cast<U32>(ak_ui_max(9,ak_ui_min(17,ak_ui_min(w/37,line/2))));
        return AkPauseLayout(AkRect(x,y,w,h),AkRect(rows.x,y+head,rows.w,nav),rows,
            AkRect(rows.x,y+h-foot/2-12,rows.w,foot/2),line,font,count);
    }
    fn ak_pause_fit(m: &mut AkPause, visible: USize) -> Unit {
        let rows: USize = ak_pause_rows(m.tab);
        if m.row < m.first { m.first = m.row; }
        if m.row >= m.first+visible { m.first = m.row+1-visible; }
        if rows <= visible { m.first = 0; }
        else if m.first > rows-visible { m.first = rows-visible; }
    }
    fn ak_pause_scan(u: &mut AkPlayerUser) -> Unit {
        for i in 0..7 {
            let path: Buffer<U8> = ak_user_slot(&*u,i);
            u.menu.slots[i] = ak_save_info(slice(&path,0,len(&path)),u.key);
        }
    }
    fn ak_pause_tab(u: &mut AkPlayerUser, tab: USize) -> Unit {
        u.menu.tab = tab; u.menu.row = 0; u.menu.first = 0; u.menu.col = 0;
        u.menu.notice = 0; u.menu.confirm = 0; u.menu.capture = 0; u.menu.drag = false;
        if tab == 5 { u.menu.col = 1; ak_pause_scan(u); }
    }
    fn ak_pause_open(u: &mut AkPlayerUser, tab: USize) -> Unit {
        u.menu.open = true; u.menu.request = 0; u.menu.draft = u.preferences; u.toast = 0;
        ak_pause_tab(u,tab);
    }
    fn ak_pause_apply(u: &mut AkPlayerUser) -> Unit {
        if ak_preferences_save(&u.menu.draft,slice(&u.profile,0,len(&u.profile))) != 0 { u.menu.notice = 2; return; }
        u.menu.notice = 1;
        if u.menu.draft.value[0] != u.preferences.value[0] || u.menu.draft.value[1] != u.preferences.value[1] { u.menu.notice = 3; }
        u.preferences = u.menu.draft;
    }
    fn ak_pause_defaults(m: &mut AkPause) -> Unit {
        let p: AkPreferences = ak_preferences_default();
        if m.tab == 3 { m.draft.keys = p.keys; }
        else if m.tab != 5 {
            for i in 0..ak_pause_rows(m.tab) {
                let k: USize = ak_pause_field(m.tab,i); m.draft.value[k] = p.value[k];
            }
        }
        m.notice = 4;
    }
    fn ak_pause_confirm(m: &mut AkPause, op: U32) -> Unit {
        if m.confirm == op { m.request = op; m.confirm = 0; return; }
        m.confirm = op; m.notice = 5;
    }
    fn ak_pause_activate(u: &mut AkPlayerUser, dir: I32) -> Unit {
        let tab: USize = u.menu.tab; let row: USize = u.menu.row;
        u.menu.notice = 0;
        if tab == 0 && row != 4 {
            if dir != 0 { return; }
            if row == 0 { u.menu.open = false; }
            if row == 1 { ak_pause_tab(u,5); }
            if row == 2 { u.menu.request = 7; }
            if row == 3 { u.menu.request = 14; }
            if row >= 5 { ak_pause_confirm(&mut u.menu,10+cast<U32>(row)); }
            return;
        }
        let m: &mut AkPause = &mut u.menu;
        if tab == 3 || tab == 5 {
            if dir != 0 {
                let mut count: USize = 3; if tab == 5 { count = 2; }
                if dir < 0 { m.col = (m.col+count-1)%count; } else { m.col = (m.col+1)%count; }
                if tab == 5 && row == 0 { m.col = 1; }
                m.confirm = 0; return;
            }
            if tab == 3 { m.capture = row*3+m.col+1; return; }
            let slot: U32 = cast<U32>(row);
            if m.col == 0 && row != 0 {
                if m.slots[row].exists { ak_pause_confirm(m,slot+1); } else { m.request = slot+1; }
            } else if m.slots[row].valid { ak_pause_confirm(m,slot+8); }
            else { m.notice = 7; }
            return;
        }
        let field_: USize = ak_pause_field(tab,row);
        let limit: U32 = ak_control_limit(field_);
        let v: U32 = m.draft.value[field_];
        let mut step: U32 = 1; if limit >= 100 { step = 5; }
        if limit < 10 {
            if dir < 0 { m.draft.value[field_] = (v+limit)%(limit+1); }
            else { m.draft.value[field_] = (v+1)%(limit+1); }
        } else if dir < 0 { m.draft.value[field_] = saturating_sub(v,step); }
        else if v+step <= limit { m.draft.value[field_] = v+step; }
        else { m.draft.value[field_] = limit; }
    }
    fn ak_pause_bind(m: &mut AkPause, code: U32) -> Unit {
        let slot: USize = m.capture-1;
        if code == 0x1ff1b || code == 0x40007 { m.capture = 0; m.notice = 0; return; }
        if !ak_control_valid(slot,code) { m.notice = 8; return; }
        m.notice = 9;
        for i in 0..66 {
            if code != 0 && i != slot && m.draft.keys[i] == code { m.notice = 10; break; }
        }
        if ak_control_bind(&mut m.draft,slot,code) { m.capture = 0; }
    }
    fn ak_pause_key(u: &mut AkPlayerUser, key: U32) -> Unit {
        if u.menu.capture != 0 { ak_pause_bind(&mut u.menu,key); return; }
        if key == 0x1ff1b || key == 0x40001 || key == 0x40007 {
            if u.menu.confirm != 0 { u.menu.confirm = 0; u.menu.notice = 0; return; }
            u.menu.open = false; return;
        }
        if key == 0x1ff09 || key == 0x1ff56 || key == 0x40005 || key == 0x1ff55 || key == 0x40004 {
            let mut delta: USize = 1; if key == 0x1ff55 || key == 0x40004 { delta = 5; }
            let tab: USize = (u.menu.tab+delta)%6; ak_pause_tab(u,tab); return;
        }
        if key == 0x1ff0d || key == 32 || key == 0x40000 { ak_pause_activate(u,0); return; }
        u.menu.confirm = 0; u.menu.notice = 0; u.menu.drag = false;
        if key == 0x1ffc7 || key == 0x40003 { ak_pause_apply(u); return; }
        if key == 0x1ff50 || key == 0x40006 { ak_pause_defaults(&mut u.menu); return; }
        if u.menu.tab == 3 && (key == 0x1ffff || key == 0x1ff08 || key == 0x40002) {
            u.menu.capture = u.menu.row*3+u.menu.col+1; ak_pause_bind(&mut u.menu,0); return;
        }
        if key == 0x1ff51 || key == 0x4000a || key == 0x40010 { ak_pause_activate(u,-1); return; }
        if key == 0x1ff53 || key == 0x4000b || key == 0x40011 { ak_pause_activate(u,1); return; }
        let n: USize = ak_pause_rows(u.menu.tab);
        if key == 0x1ff52 || key == 0x4000c || key == 0x40012 { u.menu.row = (u.menu.row+n-1)%n; }
        if key == 0x1ff54 || key == 0x4000d || key == 0x40013 { u.menu.row = (u.menu.row+1)%n; }
        if u.menu.tab == 5 && u.menu.row == 0 { u.menu.col = 1; }
    }
    fn ak_pause_pad(u: &mut AkPlayerUser, edges: U32) -> Unit {
        for i in 0..24 {
            if (edges & (U32(1) << cast<U32>(i))) != 0 { ak_pause_key(u,0x40000+cast<U32>(i)); return; }
        }
    }

    fn ak_pause_hit(r: AkRect, x: I32, y: I32) -> Bool { return x >= r.x && x < r.x+r.w && y >= r.y && y < r.y+r.h; }
    fn ak_pause_segment(r: AkRect, i: USize, n: I32) -> AkRect {
        let start: I32 = cast<I32>(i)*r.w/n;
        return AkRect(r.x+start,r.y,(cast<I32>(i)+1)*r.w/n-start,r.h);
    }
    fn ak_pause_options(r: AkRect) -> AkRect {
        let left: I32 = r.w*38/100;
        return AkRect(r.x+left,r.y,r.w-left-8,r.h);
    }
    fn ak_pause_bar(r: AkRect) -> AkRect {
        return AkRect(r.x+r.w/9,r.y,r.w*53/100,r.h);
    }
    fn ak_pause_drag(m: &mut AkPause, r: AkRect, x: I32) -> Unit {
        let k: USize = ak_pause_field(m.tab,m.row);
        let limit: I32 = cast<I32>(ak_control_limit(k));
        if r.w <= 0 || limit < 10 { return; }
        let dx: I32 = ak_ui_min(r.w,ak_ui_max(0,x-r.x));
        m.draft.value[k] = cast<U32>((dx*limit+r.w/2)/r.w); m.drag = true;
    }
    fn ak_pause_event(u: &mut AkPlayerUser, e: &Array<U64,4>, layout: AkPauseLayout) -> Bool {
        let code: U32 = ak_control_code(e);
        if e[0] == 3 || e[0] == 12 || e[0] == 13 || e[0] == 6 { u.menu.drag = false; return false; }
        if u.menu.capture != 0 {
            if code == 0 { return false; }
            if code == 0x30001 && e[1] < 2147483647 && e[2] < 2147483647 &&
                ak_pause_hit(ak_pause_segment(layout.footer,0,3),cast<I32>(e[1]),cast<I32>(e[2])) {
                u.menu.capture = 0; u.menu.notice = 0; return true;
            }
            ak_pause_bind(&mut u.menu,code); return true;
        }
        if e[0] == 10 {
            if code != 0 { ak_pause_key(u,code); return true; }
            if e[1] >= 0x1ff51 && e[1] <= 0x1ff54 { ak_pause_key(u,cast<U32>(e[1])); return true; }
            return false;
        }
        if e[0] == 8 {
            if e[3] == 1 { ak_pause_key(u,0x1ff52); } else { ak_pause_key(u,0x1ff54); }
            return true;
        }
        if e[1] >= 2147483647 || e[2] >= 2147483647 { return false; }
        let x: I32 = cast<I32>(e[1]); let y: I32 = cast<I32>(e[2]);
        let options: AkRect = ak_pause_options(layout.rows);
        let bar: AkRect = ak_pause_bar(options);
        if e[0] == 4 && u.menu.drag { ak_pause_drag(&mut u.menu,bar,x); return true; }
        if e[0] != 2 || e[3] != 1 { return false; }
        for i in 0..6 {
            if ak_pause_hit(ak_pause_segment(layout.tabs,i,6),x,y) { ak_pause_tab(u,i); return true; }
        }
        for i in 0..3 {
            if ak_pause_hit(ak_pause_segment(layout.footer,i,3),x,y) {
                if i == 0 { ak_pause_key(u,0x1ff1b); }
                if i == 1 {
                    if u.menu.tab == 5 { ak_pause_tab(u,5); } else { ak_pause_key(u,0x1ff50); }
                }
                if i == 2 { ak_pause_key(u,0x1ffc7); }
                return true;
            }
        }
        if !ak_pause_hit(layout.rows,x,y) { return false; }
        let index: USize = cast<USize>((y-layout.rows.y)/layout.line);
        let row: USize = index+u.menu.first;
        let tab: USize = u.menu.tab;
        if index >= layout.count || row >= ak_pause_rows(tab) { return false; }
        if row != u.menu.row { u.menu.confirm = 0; }
        u.menu.row = row; u.menu.notice = 0;
        if tab == 0 && row != 4 { ak_pause_activate(u,0); return true; }
        if !ak_pause_hit(options,x,y) { return true; }
        if tab == 3 || tab == 5 {
            let col: USize = cast<USize>((x-options.x)*3/options.w);
            if tab == 5 && (col == 0 || (col == 1 && row == 0)) { return true; }
            u.menu.col = col; if tab == 5 { u.menu.col = col-1; }
            ak_pause_activate(u,0);
        } else if ak_control_limit(ak_pause_field(tab,row)) >= 10 && ak_pause_hit(bar,x,y) {
            ak_pause_drag(&mut u.menu,bar,x);
        } else if x < options.x+options.w/2 { ak_pause_activate(u,-1); }
        else { ak_pause_activate(u,1); }
        return true;
    }
    fn ak_pause_text(h: &mut AkHud, rect: AkRect, size: U32, align: U32, color: U32, text: Slice<U8>) -> Unit {
        let mut u: AkWidget = zero<AkWidget>(); u.align = align;
        let screen: AkRect = AkRect(0,0,cast<I32>(h.layer.width),cast<I32>(h.layer.height));
        ak_ui_string(&mut h.paint[0],&mut h.layer,rect,screen,u,size,color,text,false,zero<AkCaret>());
    }
    fn ak_pause_fill(h: &mut AkHud, rect: AkRect, color: U32, radius: I32) -> Unit {
        let screen: AkRect = AkRect(0,0,cast<I32>(h.layer.width),cast<I32>(h.layer.height));
        ak_ui_fill(&mut h.layer,rect,screen,radius,0,color,0);
    }
    fn ak_pause_button(h: &mut AkHud, r: AkRect, size: U32, label: Slice<U8>, selected: Bool, enabled: Bool) -> Unit {
        let rect: AkRect = ak_ui_inset(r,3);
        let mut bg: U32 = 0xff253244; let mut fg: U32 = 0xffd0dbe7;
        if selected { bg = 0xff69e5c4; fg = 0xff0a2326; }
        if !enabled { bg = 0xff192332; fg = 0xff748398; }
        ak_pause_fill(h,rect,bg,6);
        ak_pause_text(h,rect,size,4,fg,label);
    }
    fn ak_pause_hint(m: &AkPause, narrow: Bool) -> Utf8 {
        if m.capture != 0 {
            if m.capture%3 == 0 { return "Press a pad button or move a stick    /    Start cancels"; }
            return "Press a key, mouse button or wheel    /    Esc cancels";
        }
        if m.confirm == 16 || m.confirm == 17 { return "Confirm level change    /    Unsaved progress will be lost"; }
        if m.confirm == 15 { return "Confirm quit    /    Unsaved progress will be lost"; }
        if m.confirm > 7 { return "Confirm load    /    Current progress will be replaced"; }
        if m.confirm != 0 { return "Confirm overwrite    /    A backup will be kept"; }
        if m.notice != 0 {
            let messages: Array<Utf8,15> = array<Array<Utf8,15>>("","Settings saved","Cannot write the player profile",
                "Settings saved    /    Restart to change renderer or window size","Defaults restored    /    Apply to save",
                "Confirm","Game saved","No valid save in this slot","Wrong input device","Binding updated",
                "Bindings swapped","Save failed","Load failed    /    Current game kept","Recovered from backup","Game loaded");
            return messages[cast<USize>(m.notice)];
        }
        if narrow { return "Tab   /   Arrows   /   Enter   /   Esc"; }
        if m.tab == 1 { return "*  Applies on next launch     /     Drag sliders or use left and right"; }
        if m.tab == 3 { return "Primary    /    Alternate    /    Gamepad        Enter to bind    ·    Del or X to clear"; }
        if m.tab == 4 { return "LS to move    /    RS or right mouse drag to look    /    Start to pause"; }
        if m.tab == 5 { return "Left or right to choose    /    Enter or A to confirm    /    Esc or B to cancel"; }
        return "Tab or LB / RB to switch    ·    Arrows to adjust    ·    Enter or A to select";
    }
    fn ak_pause_summary(info: AkSaveInfo) -> Buffer<U8> {
        if !info.valid {
            if info.exists { return ak_text_copy(utf8_bytes("Damaged")); }
            return ak_text_copy(utf8_bytes("Empty"));
        }
        let mut s: Buffer<U8> = buffer<U8>(0);
        let seconds: U64 = cast<U64>(floor(info.seconds));
        ak_text_unsigned(&mut s,seconds/60); push(&mut s,U8(58));
        if seconds%60 < 10 { push(&mut s,U8(48)); }
        ak_text_unsigned(&mut s,seconds%60);
        if info.backup { ak_text_append(&mut s,utf8_bytes("  Backup")); }
        else { ak_text_append(&mut s,utf8_bytes("  /  ")); ak_text_unsigned(&mut s,info.score); }
        return move s;
    }
    fn ak_pause_row(h: &mut AkHud, m: &AkPause, r: AkRect, row: USize, font: U32) -> Unit {
        let active: Bool = row == m.row;
        let mut fg: U32 = 0xffd4dee8; let mut bg: U32 = 0xff172232;
        if active { fg = 0xff78f2d2; bg = 0xff233a43; }
        let tab: USize = m.tab;
        ak_pause_fill(h,AkRect(r.x,r.y+1,r.w-6,r.h-2),bg,6);
        if active { ak_pause_fill(h,AkRect(r.x,r.y+6,3,r.h-12),fg,1); }
        let options: AkRect = ak_pause_options(r);
        let label: AkRect = AkRect(r.x+12,r.y,options.x-r.x-13,r.h);
        ak_pause_text(h,label,font,3,fg,utf8_bytes(ak_pause_label(tab,row)));
        if tab == 0 && row != 4 {
            let mut action: Utf8 = ">";
            if row == 2 { action = "Save"; }
            if row == 3 { action = "Load"; }
            if row == 5 && m.confirm == 15 { action = "Confirm quit"; }
            if row >= 6 && m.confirm == 10+cast<U32>(row) { action = "Confirm change"; }
            ak_pause_text(h,AkRect(options.x,r.y,options.w-16,r.h),font,5,fg,utf8_bytes(action));
        } else if tab == 3 {
            for i in 0..3 {
                let slot: USize = row*3+i; let rect: AkRect = ak_pause_segment(options,i,3);
                let mut key: Buffer<U8> = ak_control_key_name(m.draft.keys[slot]);
                if m.capture == slot+1 { key = ak_text_copy(utf8_bytes("...")); }
                ak_pause_button(h,rect,font-1,slice(&key,0,len(&key)),active && m.col == i,true);
            }
        } else if tab == 5 {
            let slot: AkSaveInfo = m.slots[row]; let info: Buffer<U8> = ak_pause_summary(slot);
            ak_pause_text(h,ak_pause_segment(options,0,3),font-1,4,fg,slice(&info,0,len(&info)));
            let mut save: Utf8 = "Save"; let mut load_: Utf8 = "Load";
            if active && m.confirm != 0 {
                if m.confirm > 7 { load_ = "Confirm"; } else { save = "Confirm"; }
            }
            ak_pause_button(h,ak_pause_segment(options,1,3),font-1,utf8_bytes(save),active && m.col == 0,row != 0);
            ak_pause_button(h,ak_pause_segment(options,2,3),font-1,utf8_bytes(load_),active && m.col == 1,slot.valid);
        } else {
            let k: USize = ak_pause_field(tab,row); let v: U32 = m.draft.value[k];
            let text: Buffer<U8> = ak_pause_value(k,v); let limit: U32 = ak_control_limit(k);
            ak_pause_text(h,ak_pause_segment(options,0,10),font+2,4,fg,utf8_bytes("<"));
            ak_pause_text(h,ak_pause_segment(options,9,10),font+2,4,fg,utf8_bytes(">"));
            let mut value: AkRect = options;
            if limit >= 10 {
                let bar: AkRect = ak_pause_bar(options);
                let amount: I32 = bar.w*cast<I32>(v)/cast<I32>(limit);
                let center: I32 = r.y+r.h/2;
                ak_pause_fill(h,AkRect(bar.x,center-3,bar.w,6),0xff3c5064,3);
                if amount > 0 { ak_pause_fill(h,AkRect(bar.x,center-3,amount,6),0xff50cdb1,3); }
                ak_pause_fill(h,AkRect(bar.x+amount-5,center-7,10,14),0xffd7fff6,5);
                value = AkRect(bar.x+bar.w+4,r.y,options.w*9/10-(bar.x+bar.w-options.x)-4,r.h);
            }
            ak_pause_text(h,value,font-1,4,fg,slice(&text,0,len(&text)));
        }
    }
    fn ak_pause_paint(h: &mut AkHud, m: &mut AkPause, width: USize, height: USize) -> Unit {
        let l: AkPauseLayout = ak_pause_layout(width,height);
        ak_pause_fit(m,l.count);
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let screen: AkRect = AkRect(0,0,cast<I32>(width),cast<I32>(height));
        h.layer.bounds = screen; h.layer.serial = wrapping_add(h.layer.serial,U64(1));
        ak_pause_fill(h,screen,0x99050912,0);
        let b: AkRect = l.box_;
        ak_ui_fill(&mut h.layer,b,screen,15,1,0xff101a28,0xff3b5064);
        let top: AkRect = AkRect(l.tabs.x+4,b.y,l.tabs.w-8,l.tabs.y-b.y);
        ak_pause_fill(h,AkRect(top.x,top.y+top.h/3,5,top.h/3),0xff69e5c4,2);
        ak_pause_text(h,AkRect(top.x+15,b.y,top.w/2,top.h),l.font+6,3,0xfff0f6ff,utf8_bytes("PAUSED"));
        let mut state: Buffer<U8> = ak_text_copy(utf8_bytes("Keyboard + mouse"));
        if m.port != 0 {
            state = ak_text_copy(utf8_bytes("Gamepad  ")); ak_text_unsigned(&mut state,cast<U64>(m.port));
            ak_text_append(&mut state,utf8_bytes("    /    Connected"));
        }
        ak_pause_text(h,AkRect(top.x+top.w/2,b.y,top.w/2,top.h),l.font-2,5,0xff9cb0c4,slice(&state,0,len(&state)));
        for i in 0..6 { ak_pause_button(h,ak_pause_segment(l.tabs,i,6),l.font-1,utf8_bytes(ak_pause_name(i)),i == m.tab,true); }
        let n: USize = ak_pause_rows(m.tab);
        for i in 0..l.count {
            if m.first+i >= n { break; }
            let r: AkRect = AkRect(l.rows.x,l.rows.y+cast<I32>(i)*l.line,l.rows.w,l.line);
            ak_pause_row(h,&*m,r,m.first+i,l.font);
        }
        if n > l.count {
            let track: I32 = cast<I32>(l.count)*l.line;
            let y: I32 = l.rows.y+track*cast<I32>(m.first)/cast<I32>(n);
            ak_pause_fill(h,AkRect(l.rows.x+l.rows.w-3,y,3,track*cast<I32>(l.count)/cast<I32>(n)),0xff82ddcf,1);
        }
        let mut tint: U32 = 0xff9db2c9;
        if m.notice != 0 || m.capture != 0 { tint = 0xff7be5ca; }
        if m.confirm != 0 || m.notice == 2 || m.notice == 7 || m.notice == 11 || m.notice == 12 { tint = 0xffffb076; }
        let hint: AkRect = AkRect(l.rows.x,l.rows.y+l.rows.h,l.rows.w,l.footer.y-l.rows.y-l.rows.h);
        ak_pause_text(h,hint,l.font-2,4,tint,utf8_bytes(ak_pause_hint(&*m,b.w < 560)));
        let mut back: Utf8 = "Esc / B    Resume"; let mut defaults: Utf8 = "Home    Reset tab"; let mut apply: Utf8 = "F10 / Y    Apply";
        if b.w < 560 { back = "Resume"; defaults = "Reset"; apply = "Apply"; }
        if m.tab == 5 { defaults = "Refresh"; }
        if m.confirm != 0 || m.capture != 0 { back = "Cancel"; }
        ak_pause_button(h,ak_pause_segment(l.footer,0,3),l.font-1,utf8_bytes(back),false,true);
        ak_pause_button(h,ak_pause_segment(l.footer,1,3),l.font-1,utf8_bytes(defaults),false,true);
        ak_pause_button(h,ak_pause_segment(l.footer,2,3),l.font-1,utf8_bytes(apply),true,true);
    }
    fn ak_user_paint(h: &mut AkHud, u: &mut AkPlayerUser, w: USize, height: USize) -> Unit {
        if u.menu.open { ak_pause_paint(h,&mut u.menu,w,height); return; }
        if u.toast == 0 { return; }
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let width: I32 = cast<I32>(w); let size: I32 = ak_ui_min(420,width);
        h.layer.bounds = AkRect(0,0,width,cast<I32>(height)); h.layer.serial = wrapping_add(h.layer.serial,U64(1));
        let r: AkRect = AkRect((width-size)/2,14,size,42);
        ak_pause_fill(h,r,0xf4142232,8);
        let mut msg: AkPause = zero<AkPause>(); msg.notice = u.toast;
        ak_pause_text(h,r,16,4,0xffe6f4ff,utf8_bytes(ak_pause_hint(&msg,false)));
    }
}
