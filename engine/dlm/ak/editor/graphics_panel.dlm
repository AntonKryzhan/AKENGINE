module ak.editor.graphics_panel
import ak.editor.shell

native {
    record AkGraphicsLayout repr(C) {
        box_: AkRect; rows: AkRect; nav: I32; step: I32;
        first: USize; count: USize; visible: USize;
    }

    fn ak_gfx_title(tab: USize) -> Utf8 {
        let names: Array<Utf8,8> = array<Array<Utf8,8>>("Graphics","Quality","Shadows","GI Probes",
            "Ray Tracing","Environment","Post FX","Scene tools");
        return names[tab];
    }

    fn ak_gfx_label(i: USize) -> Utf8 {
        let names: Array<Utf8,56> = array<Array<Utf8,56>>(
            "Forward+","Clustered lights","Volumetric light","Volume slices","Hi-Z occlusion","Meshlets","Multi-draw indirect",
            "LOD error (px)","Virtual textures","Texture cache (MiB)","Upload (KiB/frame)","Adaptive target (FPS)",
            "Raster shadows","Virtual shadow pages","Soft shadows (PCSS)","Contact shadows","Shadow cache","Local light shadows","Local shadow faces",
            "Irradiance (DDGI)","Reflection probes","Probe denoising","Spacing (m)","Updates per frame",
            "RT shadows","RT reflections","Global illumination (RTGI)","Ray distance (m)","Rays per cell","History (frames)","ReSTIR GI","SVGF denoising",
            "Atmosphere","Clouds","Height fog","Water","HDR / post-processing","Bloom","AKARI ambient occlusion","AKARI indirect light",
            "Voxel GI","Screen reflections","AMD FSR","Motion blur","Depth of field","Sharpen","Auto exposure","Color LUT","Render scale (%)",
            "RT soft shadows","RT penumbra (mrad)","Penumbra (mrad)","BC3 color textures","Terrain detail (m)","Terrain LOD (px)","Shadow distance (m)");
        return names[i];
    }

    fn ak_gfx_scene_title(i: USize) -> Utf8 {
        let names: Array<Utf8,10> = array<Array<Utf8,10>>("Atmosphere, time, fog and water","Exposure, tone mapping and bloom",
            "AKARI, GTAO and bounce quality","Indirect light and falloff","Voxel GI and sky lighting",
            "AMD FSR, focus, motion blur and LUT","Auto exposure and resolution","Screen-space reflections",
            "Camera shots and transitions","Particles, trails and decals");
        return names[i];
    }

    fn ak_gfx_order(tab: USize, row: USize) -> USize {
        let start: Array<USize,8> = array<Array<USize,8>>(0,7,12,19,24,32,36,64);
        if tab == 1 {
            let order: Array<USize,10> = array<Array<USize,10>>(63,11,48,7,53,54,8,9,10,52);
            return order[row];
        }
        if tab == 2 {
            let order: Array<USize,9> = array<Array<USize,9>>(12,55,14,51,13,15,16,17,18);
            return order[row];
        }
        if tab == 4 {
            let order: Array<USize,10> = array<Array<USize,10>>(24,49,50,25,26,27,28,29,30,31);
            return order[row];
        }
        return start[tab]+row;
    }

    fn ak_gfx_layout(r: AkWorkspace, panel: &AkGraphicsPanel) -> AkGraphicsLayout {
        let w: I32 = ak_desk_clamp(r.width-16,300,604);
        let h: I32 = ak_desk_clamp(r.height-16,288,584);
        let top: I32 = ak_desk_clamp(67,8,r.height-h-8);
        let b: AkRect = AkRect(r.width-w-8,top,w,h);
        let counts: Array<USize,8> = array<Array<USize,8>>(7,10,9,5,10,4,12,10);
        let n: USize = counts[panel.tab];
        let nav: I32 = ak_desk_clamp((h-153)/8,16,36);
        let step: I32 = ak_desk_clamp((h-186)/cast<I32>(n),27,38);
        let rows: AkRect = AkRect(b.x+148,b.y+112,w-160,h-186);
        let capacity: USize = cast<USize>(rows.h/step);
        let mut visible: USize = capacity;
        if visible > n { visible = n; }
        let mut first: USize = panel.first;
        if first > n-visible { first = n-visible; }
        return AkGraphicsLayout(b,rows,nav,step,first,n,visible);
    }

    fn ak_gfx_button(l: AkGraphicsLayout, i: USize) -> AkRect {
        let b: AkRect = l.box_;
        let x: I32 = b.x+b.w;
        if i < 2 { return AkRect(x-220+cast<I32>(i)*85,b.y+7,83,27); }
        if i == 2 { return AkRect(x-37,b.y+7,28,27); }
        if i < 8 {
            let width: I32 = (b.w-36)/5;
            return AkRect(b.x+10+cast<I32>(i-3)*(width+4),b.y+b.h-37,width,28);
        }
        if i < 10 { return AkRect(x-70+cast<I32>(i-8)*30,b.y+81,27,24); }
        return AkRect(b.x+7,b.y+79+cast<I32>(i-10)*l.nav,126,l.nav-1);
    }

    fn ak_gfx_row(l: AkGraphicsLayout, row: USize) -> AkRect {
        let mut width: I32 = l.rows.w;
        if l.count > l.visible { width = width-16; }
        return AkRect(l.rows.x,l.rows.y+cast<I32>(row)*l.step,width,l.step);
    }

    fn ak_gfx_value(row: AkRect, i: USize, segment: USize) -> AkRect {
        let x: I32 = row.x+row.w-4;
        let y: I32 = row.y+(row.h-24)/2;
        if i == 63 {
            let w: I32 = (row.w-16)/4;
            return AkRect(row.x+4+cast<I32>(segment)*(w+3),y,w,24);
        }
        if i >= 64 { return row; }
        let high: U32 = ak_graphics_range(i).high;
        if high == 1 { return AkRect(x-66,y,66,24); }
        let w: I32 = ak_desk_clamp(row.w/2,126,168);
        if high == 2 {
            let size: I32 = w/3;
            return AkRect(x-w+cast<I32>(segment)*size,y,size-1,24);
        }
        if segment == 0 { return AkRect(x-w,y,25,24); }
        if segment == 2 { return AkRect(x-25,y,25,24); }
        return AkRect(x-w+27,y,w-54,24);
    }

    fn ak_gfx_number(i: USize, n: U32) -> Buffer<U8> {
        if (i == 7 || i == 54) && n != 801 { return ak_property_decimal(cast<F64>(n)/100.0,true); }
        let mut text: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut text,cast<U64>(n));
        return move text;
    }

    fn ak_gfx_preset_name(index: USize) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Low","Medium","High","Ultra","Default","Custom");
        return names[index];
    }

    fn ak_gfx_preset_index(g: &AkGraphics) -> USize {
        if !g.configured { return 4; }
        for i in 0..4 {
            let preset: AkGraphics = ak_graphics_preset(i);
            if ak_graphics_same(g,&preset) { return i; }
        }
        return 5;
    }

    fn ak_gfx_control(c: &mut AkCanvas, r: AkRect, app: &AkEditor, i: USize, hot: Bool) -> Unit {
        let panel: &AkGraphicsPanel = &app.graphics;
        let g: &AkGraphics = &panel.draft[panel.scope];
        if hot { ak_chrome_box(c,r,0xff303b49); }
        if i == 63 {
            let index: USize = ak_gfx_preset_index(g);
            for j in 0..4 { ak_desk_toggle(c,ak_gfx_value(r,i,j),ak_gfx_preset_name(j),0,false,j == index,true); }
            return;
        }
        if i >= 64 {
            ak_ink(c,AkRect(r.x+7,r.y,r.w-34,r.h),ak_gfx_scene_title(i-64),0xffcfdeed);
            ak_ink(c,AkRect(r.x+r.w-17,r.y,16,r.h),">",0xff8fc6ff);
            return;
        }
        let v: U32 = g.values[i];
        let first: AkRect = ak_gfx_value(r,i,0);
        let high: U32 = ak_graphics_range(i).high;
        let saved: &AkGraphics = &panel.stored[panel.scope];
        if v != saved.values[i] { ak_rect(&mut c.frame,AkRect(r.x,r.y+6,2,r.h-12),0xff63b0ff); }
        ak_ui_text(c,AkRect(r.x+7,r.y,first.x-r.x-10,r.h),utf8_bytes(ak_gfx_label(i)),14,0xffdde3ee);
        if i == 48 && ak_fsr_mode(ak_graphics_post(g,app.doc.live.scene.world.post)) != 0 {
            ak_ink_center(c,AkRect(first.x,first.y,r.x+r.w-4-first.x,24),utf8_bytes("Set by AMD FSR"),13,0xffa4efda);
            return;
        }
        if high == 1 {
            let mut bg: U32 = 0xff404957; let mut thumb: I32 = first.x+4;
            let mut label: Utf8 = "Off"; let mut tx: I32 = first.x+22;
            if v != 0 { bg = 0xff2569ad; thumb = first.x+46; tx = first.x+2; label = "On"; }
            ak_chrome_box(c,first,bg);
            ak_chrome_box(c,AkRect(thumb,first.y+4,16,16),0xffe6edf7);
            ak_ink_center(c,AkRect(tx,first.y,42,24),utf8_bytes(label),13,0xffe5efff);
        } else if high == 2 {
            let mut names: Array<Utf8,3> = array<Array<Utf8,3>>("Scene","Off","On");
            if i == 8 { names = array<Array<Utf8,3>>("Auto","On","Off"); }
            for j in 0..3 {
                let b: AkRect = ak_gfx_value(r,i,j);
                let mut fill: U32 = 0xff1a1e26; let mut ink: U32 = 0xffb3becf;
                if cast<U32>(j) == v { fill = 0xff2b5b94; ink = 0xffeff6ff; }
                ak_chrome_box(c,b,fill); ak_ink_center(c,b,utf8_bytes(names[j]),13,ink);
            }
        } else {
            ak_desk_toggle(c,first,"-",0,false,false,true);
            ak_desk_toggle(c,ak_gfx_value(r,i,2),"+",0,false,false,true);
            let field_: AkRect = ak_gfx_value(r,i,1);
            if app.field_ == 710+i { ak_ui_field(c,field_,app); }
            else {
                let mut title: Buffer<U8> = ak_gfx_number(i,v);
                if ((i == 9 || i == 55) && v == 0) || ((i == 7 || i == 54) && v == 801) { title = ak_text_copy(utf8_bytes("Auto")); }
                if (i == 11 || i == 53) && v == 0 { title = ak_text_copy(utf8_bytes("Off")); }
                if i == 48 && v == 0 { title = ak_text_copy(utf8_bytes("Scene")); }
                if i == 42 {
                    let mut name: Utf8 = "Scene";
                    if v == 1 { name = "Off"; }
                    if v == 2 { name = "On"; }
                    if v >= 3 { name = ak_fsr_name(cast<USize>(v-2)); }
                    title = ak_text_copy(utf8_bytes(name));
                }
                ak_chrome_box(c,field_,0xff161b22);
                ak_ink_center(c,field_,slice(&title,0,len(&title)),14,0xffd5eaff);
            }
        }
    }

    fn ak_gfx_hardware(c: &mut AkCanvas, b: AkRect, target: &AkViewport, policy: AkGpuPolicy) -> Unit {
        let gpu: &AkViewGpu = &target.gpu;
        let y: I32 = b.y+40;
        ak_rect(&mut c.frame,AkRect(b.x,y,b.w,32),0xff161a21);
        let mut info: Buffer<U8> = buffer<U8>(0);
        for i in 0..256 { if gpu.adapter[i] == 0 { break; } push(&mut info,gpu.adapter[i]); }
        if len(&info) == 0 { info = ak_text_copy(utf8_bytes("CPU viewport")); }
        ak_ui_text(c,AkRect(b.x+13,y,b.w-300,32),slice(&info,0,len(&info)),14,0xffced7e5);
        if gpu.heap != 0 {
            let mut heap: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut heap,gpu.heap/1048576);
            ak_text_append(&mut heap,utf8_bytes(" MiB local"));
            ak_ui_text(c,AkRect(b.x+b.w-278,y,127,32),slice(&heap,0,len(&heap)),13,0xffacbacb);
        }
        let mut rt: Utf8 = "RT unavailable"; let mut ink: U32 = 0xffffc476;
        if !target.active { rt = "CPU view"; }
        else if gpu.software { rt = "Software Vulkan"; }
        else if gpu.rt_enabled { rt = "RT active"; ink = 0xff78e3be; }
        else if policy.rays != 0 { rt = "RT fallback"; }
        else if gpu.gi_supported { rt = "RT + RTGI ready"; ink = 0xff78e3be; }
        else if gpu.rt_supported { rt = "RT only"; ink = 0xff9bc5ff; }
        ak_rect(&mut c.frame,AkRect(b.x+b.w-149,y+13,6,6),ink);
        ak_ui_text(c,AkRect(b.x+b.w-136,y,132,32),utf8_bytes(rt),14,ink);
    }

    fn ak_gfx_hint(app: &AkEditor, target: &AkViewport) -> Utf8 {
        let p: &AkGraphicsPanel = &app.graphics;
        if app.field_ >= 710 && app.field_ < 766 {
            let k: USize = app.field_-710;
            if k == 7 { return "Enter 0 to 8 px, or Auto for adaptive LOD."; }
            if k == 53 { return "Detail radius in metres up to 8000000 (8000 km). Enter 0 to disable."; }
            if k == 54 { return "0 to 8 px. Zero keeps full resolution. Auto uses the global LOD error."; }
            if k == 55 { return "Sun shadows from 16 to 32768 metres. Enter 0 for Auto."; }
            if k == 11 { return "Enter 15 to 360 FPS, or 0 to disable adaptive quality."; }
            if k == 48 { return "Enter 25 to 100 percent, or 0 to use the scene scale."; }
            if k == 22 { return "Probe spacing in metres. Use 1, 2, 4 or 8."; }
            if k == 9 { return "Texture budget in MiB. Zero selects the device default."; }
            return "Enter confirms the value. Esc cancels the edit.";
        }
        if p.tab == 4 {
            if !target.active { return "RT needs a Vulkan 3D view. You can still configure the game."; }
            if !target.gpu.gi_supported { return "Full RTGI unavailable on this adapter. Raster lighting is available."; }
            if app.doc.library.policy.rays != 0 && !target.gpu.rt_enabled { return "Ray queries unavailable. Preview uses raster lighting."; }
            return "RTGI uses ReSTIR and SVGF by default. History 1 disables reuse.";
        }
        if p.tab == 7 { return "Open a scene tool to edit authored values. Save the scene to keep them."; }
        if p.tab == 6 {
            if !target.active { return "AMD FSR needs a Vulkan 3D view. You can still configure the game."; }
            return "FSR On uses the scene mode or Native AA. A named mode overrides it.";
        }
        if p.tab == 5 { return "Scene uses authored values. Atmosphere Off also hides water."; }
        if p.tab == 1 { return "Presets replace this profile. Use Revert to undo before saving."; }
        if p.scope == 1 { return "Game preview, Play and exported games. Save before building."; }
        return "Local editor preview only. Tab switches profile. Esc discards drafts.";
    }

    fn ak_gfx_draw(c: &mut AkCanvas, r: AkWorkspace, app: &AkEditor, target: &AkViewport) -> Unit {
        let panel: &AkGraphicsPanel = &app.graphics;
        let l: AkGraphicsLayout = ak_gfx_layout(r,panel);
        let b: AkRect = l.box_;
        let dirty: Bool = ak_graphics_dirty(panel,panel.scope);
        ak_chrome_box(c,AkRect(b.x-4,b.y-3,b.w+8,b.h+7),0xff101318);
        ak_rect(&mut c.frame,b,0xff262b34);
        ak_rect(&mut c.frame,AkRect(b.x,b.y,b.w,40),0xff323944);
        ak_rect(&mut c.frame,AkRect(b.x,b.y,b.w,2),0xff5299ef);
        ak_ui_text(c,AkRect(b.x+14,b.y+1,b.w-242,39),utf8_bytes("Project Settings"),18,0xfff0f4fc);
        for i in 0..2 {
            let mut title: Utf8 = "Editor";
            if i == 1 { title = "Game"; }
            if ak_graphics_dirty(panel,i) { title = "Editor *"; if i == 1 { title = "Game *"; } }
            ak_desk_toggle(c,ak_gfx_button(l,i),title,0,panel.hot == i+1,panel.scope == i,true);
        }
        ak_desk_toggle(c,ak_gfx_button(l,2),"x",0,panel.hot == 3,false,true);
        ak_gfx_hardware(c,b,target,app.doc.library.policy);
        ak_rect(&mut c.frame,AkRect(b.x,b.y+72,140,b.h-143),0xff1e232b);
        for i in 0..8 {
            let t: AkRect = ak_gfx_button(l,10+i);
            let mut ink: U32 = 0xffc1cbd9;
            if panel.hot == 11+i { ak_chrome_box(c,t,0xff303948); }
            if panel.tab == i {
                ak_chrome_box(c,t,0xff25486d); ink = 0xffe6f4ff;
                ak_rect(&mut c.frame,AkRect(t.x,t.y,3,t.h),0xff64b1ff);
            }
            ak_ui_text(c,AkRect(t.x+10,t.y,t.w-12,t.h),utf8_bytes(ak_gfx_title(i)),14,ink);
        }
        if b.h > 476 {
            let index: USize = ak_gfx_preset_index(&panel.draft[panel.scope]);
            ak_ui_text(c,AkRect(b.x+17,b.y+b.h-139,119,21),utf8_bytes("QUALITY"),12,0xff91a3bc);
            ak_ink(c,AkRect(b.x+17,b.y+b.h-118,119,26),ak_gfx_preset_name(index),0xffadd3ff);
        }
        ak_ink(c,AkRect(l.rows.x+7,b.y+75,l.rows.w-142,34),ak_gfx_title(panel.tab),0xffb5d8ff);
        if l.count > l.visible {
            let mut range_: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut range_,cast<U64>(l.first+1)); push(&mut range_,U8(45));
            ak_text_unsigned(&mut range_,cast<U64>(l.first+l.visible)); push(&mut range_,U8(47));
            ak_text_unsigned(&mut range_,cast<U64>(l.count));
            ak_ui_text(c,AkRect(b.x+b.w-142,b.y+78,70,30),slice(&range_,0,len(&range_)),13,0xffafbfce);
            ak_desk_toggle(c,ak_gfx_button(l,8),"<",0,panel.hot == 9,false,l.first > 0);
            ak_desk_toggle(c,ak_gfx_button(l,9),">",0,panel.hot == 10,false,l.first+l.visible < l.count);
        }
        for j in 0..l.visible {
            let row: AkRect = ak_gfx_row(l,j);
            ak_rect(&mut c.frame,AkRect(row.x,row.y,row.w,1),0xff343b46);
            ak_gfx_control(c,row,app,ak_gfx_order(panel.tab,l.first+j),panel.hot == 101+j);
        }
        ak_scroll_draw(&mut c.frame,l.rows,l.first,l.count,l.visible);
        let hint: AkRect = AkRect(b.x+12,b.y+b.h-71,b.w-24,28);
        ak_rect(&mut c.frame,AkRect(b.x,hint.y,b.w,28),0xff191f27);
        if len(&app.doc.error) != 0 { ak_ui_text(c,hint,slice(&app.doc.error,0,len(&app.doc.error)),13,0xffffb392); }
        else if len(&app.notice) != 0 { ak_ui_text(c,hint,slice(&app.notice,0,len(&app.notice)),13,0xff87dfc6); }
        else { ak_ui_text(c,hint,utf8_bytes(ak_gfx_hint(app,target)),13,0xffb3c2d5); }
        let mut copy: Utf8 = "From Game";
        if panel.scope == 1 { copy = "From Editor"; }
        let labels: Array<Utf8,5> = array<Array<Utf8,5>>("Reload","Default",copy,"Revert","Save");
        for i in 0..5 {
            let mut enabled: Bool = true;
            if i == 0 { enabled = !ak_graphics_dirty(panel,0) && !ak_graphics_dirty(panel,1); }
            if i >= 3 { enabled = dirty || app.field_ != 0; }
            ak_desk_toggle(c,ak_gfx_button(l,3+i),labels[i],0,panel.hot == 4+i,i == 4 && enabled,enabled);
        }
    }

    fn ak_gfx_hit(l: AkGraphicsLayout, x: I32, y: I32) -> USize {
        for i in 0..18 {
            if (i == 8 || i == 9) && l.count <= l.visible { continue; }
            if ak_rect_hit(ak_gfx_button(l,i),x,y) { return 1+i; }
        }
        for i in 0..l.visible { if ak_rect_hit(ak_gfx_row(l,i),x,y) { return 101+i; } }
        return 0;
    }

    fn ak_gfx_scroll(panel: &mut AkGraphicsPanel, l: AkGraphicsLayout, up: Bool, n: USize) -> Unit {
        panel.first = saturating_sub(l.first,n);
        if !up {
            panel.first = l.first+n;
            if panel.first+l.visible > l.count { panel.first = l.count-l.visible; }
        }
        panel.hot = 0;
    }

    fn ak_gfx_scene(app: &mut AkEditor, r: AkWorkspace, i: USize) -> Unit {
        if ak_graphics_dirty(&app.graphics,0) || ak_graphics_dirty(&app.graphics,1) {
            app.doc.error = ak_text_copy(utf8_bytes("Save or revert both profiles before opening scene tools."));
            return;
        }
        app.graphics.open = false;
        if i == 9 { if app.media.panel != 5 { ak_desk_action(app,53); } return; }
        app.sky_panel = false;
        if i == 0 { ak_scene_tool(app,r,182); }
        else { ak_scene_tool(app,r,183); }
        if app.sky_panel { app.sky_page = i; }
    }

    fn ak_gfx_pointer(app: &mut AkEditor, r: AkWorkspace, x: I32, y: I32, kind: U64, button: U64) -> Bool {
        let l: AkGraphicsLayout = ak_gfx_layout(r,&app.graphics);
        if kind == 2 && button == 1 && l.count > l.visible && ak_rect_hit(l.rows,x,y) && x >= l.rows.x+l.rows.w-14 {
            let thumb: AkRect = ak_scroll_thumb(l.rows,l.first,l.count,l.visible);
            if thumb.h > 0 {
                let mut offset: I32 = y-thumb.y;
                if offset < 0 || offset >= thumb.h { offset = thumb.h/2; }
                app.scroll = AkScrollDrag(7,l.rows.y,l.rows.h-thumb.h,offset,l.count-l.visible);
                ak_scroll_move(app,y);
            }
            return true;
        }
        let hit: USize = ak_gfx_hit(l,x,y);
        if kind == 4 {
            if hit == app.graphics.hot { return false; }
            app.graphics.hot = hit; return true;
        }
        if kind == 8 {
            if app.field_ == 0 { ak_gfx_scroll(&mut app.graphics,l,button == 1,2); }
            return true;
        }
        if kind != 2 || button != 1 || hit == 0 { return false; }
        let scope: USize = app.graphics.scope;
        if hit == 7 {
            app.graphics.draft[scope] = app.graphics.stored[scope]; app.field_ = 0;
            ak_editor_reset_message(app); return true;
        }
        if hit == 3 {
            if app.field_ != 0 || ak_graphics_dirty(&app.graphics,0) || ak_graphics_dirty(&app.graphics,1) {
                app.doc.error = ak_text_copy(utf8_bytes("Save or revert changes first. Esc discards unsaved previews."));
            } else { app.graphics.open = false; ak_editor_reset_message(app); }
            return true;
        }
        if hit == 8 { ak_editor_graphics_save(app); return true; }
        if !ak_editor_commit_text(app) { return true; }
        ak_editor_reset_message(app);
        if hit == 1 || hit == 2 { app.graphics.scope = hit-1; }
        else if hit == 4 {
            if ak_graphics_dirty(&app.graphics,0) || ak_graphics_dirty(&app.graphics,1) { return true; }
            let tab: USize = app.graphics.tab;
            if !ak_graphics_load(&mut app.graphics,&app.doc) { app.doc.error = ak_text_copy(utf8_bytes("Invalid graphics profile on disk")); }
            app.graphics.open = true; app.graphics.scope = scope; app.graphics.tab = tab;
        } else if hit == 5 { app.graphics.draft[scope] = ak_graphics_defaults(); }
        else if hit == 6 { app.graphics.draft[scope] = app.graphics.draft[1-scope]; }
        else if hit == 9 || hit == 10 { ak_gfx_scroll(&mut app.graphics,l,hit == 9,l.visible); }
        else if hit >= 11 && hit <= 18 { app.graphics.tab = hit-11; app.graphics.first = 0; }
        else if hit >= 101 {
            let row: AkRect = ak_gfx_row(l,hit-101);
            let i: USize = ak_gfx_order(app.graphics.tab,l.first+(hit-101));
            if i >= 64 && i < 74 { ak_gfx_scene(app,r,i-64); return true; }
            if i == 63 {
                for j in 0..4 {
                    if ak_rect_hit(ak_gfx_value(row,i,j),x,y) { app.graphics.draft[scope] = ak_graphics_preset(j); }
                }
                return true;
            }
            if i == 48 && ak_fsr_mode(ak_graphics_post(&app.graphics.draft[scope],app.doc.live.scene.world.post)) != 0 { return true; }
            let high: U32 = ak_graphics_range(i).high;
            if high == 1 { ak_graphics_change(&mut app.graphics.draft[scope],i,true); return true; }
            for j in 0..3 {
                if !ak_rect_hit(ak_gfx_value(row,i,j),x,y) { continue; }
                if i == 42 {
                    let mut delta: U32 = 1;
                    if j == 0 { delta = 7; }
                    let next: U32 = (app.graphics.draft[scope].values[i]+delta)%8;
                    ak_graphics_assign(&mut app.graphics.draft[scope],i,cast<U64>(next));
                }
                else if high == 2 { ak_graphics_assign(&mut app.graphics.draft[scope],i,cast<U64>(j)); }
                else if j != 1 { ak_graphics_change(&mut app.graphics.draft[scope],i,j == 2); }
                else {
                    let v: U32 = app.graphics.draft[scope].values[i];
                    app.text = ak_gfx_number(i,v);
                    if (i == 7 || i == 54) && v == 801 { app.text = ak_text_copy(utf8_bytes("Auto")); }
                    app.field_ = 710+i; app.caret = AkCaret(len(&app.text),0);
                }
            }
        }
        return true;
    }
}
