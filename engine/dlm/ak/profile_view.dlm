module ak.profile_view
import ak.profile_export
import ak.pause

native {
    fn ak_prof_key(p: &mut AkProfile, key: U32, keep: Bool) -> Bool {
        if key == 0x1ffc9 {
            p.visible = !p.visible;
            if p.visible { let budget: U64 = p.budget; ak_prof_open(p,budget); }
            else { p.frozen = false; p.active = keep; }
            p.selected = 0;
        } else if !p.visible { return false; }
        else if key == 0x1ffc7 { p.tab = (p.tab+1)%4; }
        else if key == 0x1ffc8 { p.frozen = !p.frozen; p.selected = 0; if !p.frozen { p.rate = zero<AkPresentRate>(); } }
        else if p.frozen && key == 0x1ff51 { if p.selected+1 < len(&p.samples) { p.selected = p.selected+1; } }
        else if p.frozen && key == 0x1ff53 { if p.selected != 0 { p.selected = p.selected-1; } }
        else { return false; }
        return true;
    }

    fn ak_prof_row(h: &mut AkHud, x: I32, y: I32, w: I32, ink: U32, line: &Buffer<U8>) -> Unit {
        ak_pause_text(h,AkRect(x,y,w,20),14,3,ink,slice(line,0,len(line)));
    }

    fn ak_prof_mb(line: &mut Buffer<U8>, label: Utf8, value: U64) -> Unit {
        ak_prof_value(line,label,value/1048576);
        push(line,U8(46)); push(line,48+cast<U8>((value%1048576)*10/1048576));
    }

    fn ak_prof_graph(h: &mut AkHud, p: &AkProfile, x: I32, w: I32, ink: U32) -> Unit {
        ak_pause_fill(h,AkRect(x,62,w,49),0xff08101b,3);
        let width: USize = cast<USize>(w);
        let count: USize = len(&p.samples);
        let mut columns: USize = count;
        if columns < 24 { columns = 24; }
        let mut scale: U64 = p.budget*2;
        if p.tab == 2 { scale = p.peak.process.peak; if scale < p.peak.vk { scale = p.peak.vk; } }
        if scale == 0 { return; }
        for i in 0..count {
            let at: I32 = x+w-cast<I32>((count-i)*width/columns);
            let next: I32 = x+w-cast<I32>((count-i-1)*width/columns);
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            let mut value: U64 = s.work;
            if p.tab == 1 || p.tab == 3 { value = s.device; }
            if p.tab == 2 { value = s.memory.process.rss; }
            let mut color: U32 = ink;
            if p.tab != 2 && value > p.budget { color = 0xffffb957; }
            if p.frozen && i+p.selected+1 == count { ak_pause_fill(h,AkRect(at,62,2,49),0xffeef6ff,0); color = 0xffffffff; }
            if value == 0 || next <= at { continue; }
            if value > scale { value = scale; }
            let bar: I32 = ak_ui_max(1,cast<I32>(floor(cast<F64>(value)*48.0/cast<F64>(scale))));
            ak_pause_fill(h,AkRect(at,111-bar,next-at,bar),color,0);
        }
        if p.tab != 2 { ak_pause_fill(h,AkRect(x,87,w,1),0xb2ffc771,0); }
    }

    fn ak_prof_paint(h: &mut AkHud, p: &AkProfile) -> Unit {
        if !p.visible || h.layer.width < 324 || h.layer.height < 270 { return; }
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let width: I32 = cast<I32>(h.layer.width);
        let w: I32 = ak_ui_min(410,width-44);
        let x: I32 = width-w-22;
        let panel: AkRect = AkRect(x-12,9,w+24,251);
        let old: AkRect = h.layer.bounds;
        h.layer.bounds = panel;
        if old.w > 0 {
            let left: I32 = ak_ui_min(old.x,panel.x); let top: I32 = ak_ui_min(old.y,panel.y);
            h.layer.bounds = AkRect(left,top,ak_ui_max(old.x+old.w,panel.x+panel.w)-left,ak_ui_max(old.y+old.h,panel.y+panel.h)-top);
        }
        h.layer.serial = wrapping_add(h.layer.serial,U64(1));
        ak_pause_fill(h,panel,0xf6101b2b,9);
        let colors: Array<U32,4> = array<Array<U32,4>>(0xff67e4c4,0xff85bcff,0xffcfabff,0xff9de4fc);
        let titles: Array<Utf8,4> = array<Array<Utf8,4>>("CPU","GPU","MEMORY","GPU FX");
        let ink: U32 = colors[p.tab];
        let mut s: AkPerfSample = zero<AkPerfSample>();
        if p.selected < len(&p.samples) { s = p.samples[ak_prof_at(p,len(&p.samples)-1-p.selected)]; }
        // Query results trail submission. In live mode show the newest retired frame.
        if !p.frozen && (p.tab == 1 || p.tab == 3) && s.status == 2 {
            for i in 1..len(&p.samples) {
                let j: USize = ak_prof_at(p,len(&p.samples)-1-i);
                if p.samples[j].status == 3 { s = p.samples[j]; break; }
            }
        }
        let mut stats: AkPerfSummary = ak_prof_window(p,p.frames > 1);
        if stats.count == 0 { stats = ak_prof_summary(p); }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(titles[p.tab]));
        if w < 360 {
            if p.frozen { ak_text_append(&mut line,utf8_bytes("  HOLD")); }
        } else if p.frozen { ak_prof_value(&mut line,"    HOLD   #",s.serial); }
        else { ak_prof_value(&mut line,"    LIVE   #",s.serial); }
        let mut fps: U64 = p.rate.fps10;
        if p.frozen { fps = s.fps10; }
        if fps == 0 { ak_text_append(&mut line,utf8_bytes("    FPS --")); }
        else {
            ak_prof_value(&mut line,"    FPS ",fps/10);
            push(&mut line,U8(46)); push(&mut line,48+cast<U8>(fps%10));
        }
        ak_prof_row(h,x,15,w,ink,&line);
        let mut status: Buffer<U8> = buffer<U8>(0);
        if stats.bound != 0 && w >= 360 { ak_text_append(&mut status,utf8_bytes("Limit   ")); }
        ak_text_append(&mut status,utf8_bytes(ak_prof_reason(stats.bound)));
        ak_pause_text(h,AkRect(x,15,w,20),14,5,0xffebf1fa,slice(&status,0,len(&status)));
        resize(&mut line,0);
        let gpu: Bool = p.tab == 1 || p.tab == 3;
        if p.tab == 3 && s.status == 3 {
            let mut row: USize = 0;
            let ids: Array<USize,20> = array<Array<USize,20>>(5,30,31,16,17,18,19,26,29,7,27,28,8,20,21,22,23,24,25,9);
            for i in 0..len(&ids) {
                let id: USize = ids[i];
                if s.gpu[id] == 0 { continue; }
                let col: I32 = x+cast<I32>(row/10)*(w/2);
                let y: I32 = 36+cast<I32>(row%10)*19;
                ak_pause_text(h,AkRect(col,y,w/2-51,19),13,3,0xffe6edf8,utf8_bytes(ak_prof_name(true,id)));
                resize(&mut line,0); ak_prof_label(&mut line,s.gpu[id]);
                ak_pause_text(h,AkRect(col+w/2-54,y,48,19),13,5,ink,slice(&line,0,len(&line)));
                row = row+1;
            }
            resize(&mut line,0);
            ak_text_append(&mut line,utf8_bytes("GPU ms"));
            let rt: AkPerfRays = s.memory.shadows.lighting.rays;
            if rt.gi.bytes != 0 {
                ak_prof_value(&mut line,"   History ",cast<U64>(rt.gi.history));
                ak_prof_value(&mut line,"   SVGF ",cast<U64>(rt.gi.passes));
            }
            ak_prof_value(&mut line,"   Indirect ",cast<U64>(s.memory.visibility.indirect));
            ak_prof_value(&mut line,"   Calls ",cast<U64>(s.memory.visibility.calls));
            ak_text_append(&mut line,utf8_bytes("   F10 View"));
            ak_prof_row(h,x,231,w,ink,&line);
            return;
        }
        let mut total: U64 = s.work; let mut median: U64 = stats.p50; let mut pct: U64 = stats.p95;
        let mut times: Array<U64,32> = zero<Array<U64,32>>();
        if !gpu { for i in 0..16 { times[i] = s.cpu[i]; } }
        if gpu { times = s.gpu; total = s.device; median = stats.gpu50; pct = stats.gpu95; }
        if p.tab == 2 {
            ak_prof_mb(&mut line,"RSS  ",s.memory.process.rss); ak_prof_mb(&mut line,"    Peak  ",p.peak.process.peak);
            ak_text_append(&mut line,utf8_bytes("  MiB"));
        } else if gpu && s.status != 3 {
            ak_text_append(&mut line,utf8_bytes("GPU timestamps    ")); ak_text_append(&mut line,utf8_bytes(ak_prof_state(s.status)));
        } else {
            ak_prof_label(&mut line,total); ak_text_append(&mut line,utf8_bytes(" ms    P50  ")); ak_prof_label(&mut line,median);
            ak_text_append(&mut line,utf8_bytes("    P95  ")); ak_prof_label(&mut line,pct);
            let mut gap: U64 = p.rate.interval;
            let mut tail: U64 = p.rate.p95;
            if p.frozen { gap = s.present_ns; tail = s.present95; }
            if gap != 0 && w >= 360 {
                ak_text_append(&mut line,utf8_bytes("    Present ")); ak_prof_label(&mut line,gap);
                if tail != 0 && w >= 400 {
                    ak_text_append(&mut line,utf8_bytes("  P95 ")); ak_prof_label(&mut line,tail);
                }
            }
        }
        ak_prof_row(h,x,37,w,0xffedf3fe,&line);
        ak_prof_graph(h,p,x,w,ink);
        if p.tab == 2 {
            let m: AkPerfMemory = s.memory;
            resize(&mut line,0); ak_prof_mb(&mut line,"Vulkan  ",m.vk); ak_prof_mb(&mut line,"    Local  ",m.local);
            ak_prof_mb(&mut line,"    Host  ",m.host); ak_prof_row(h,x,117,w,ink,&line);
            resize(&mut line,0); ak_prof_mb(&mut line,"Resident  ",m.resident); ak_prof_mb(&mut line,"  /  ",m.limit);
            ak_prof_mb(&mut line,"    Staging  ",m.staging); ak_prof_row(h,x,139,w,0xffd0dbe7,&line);
            resize(&mut line,0); ak_prof_value(&mut line,"Live  ",m.active); ak_prof_value(&mut line,"    Pending  ",m.pending);
            ak_prof_value(&mut line,"    Failures  ",m.failures); ak_prof_row(h,x,161,w,0xffd0dbe7,&line);
            resize(&mut line,0); ak_prof_mb(&mut line,"RSS growth  +",stats.growth); ak_prof_mb(&mut line,"    Arena peak  ",p.peak.arena);
            let mut warning: U32 = 0xffd0dbe7;
            if m.textures.virtual_count != 0 {
                resize(&mut line,0);
                ak_prof_mb(&mut line,"Textures  ",m.textures.bytes);
                ak_prof_mb(&mut line," / ",m.textures.limit);
                ak_prof_value(&mut line,"   Pages  ",cast<U64>(m.textures.resident));
                ak_prof_value(&mut line," / ",cast<U64>(m.textures.capacity));
            }
            if stats.pressure || m.failures != 0 || m.textures.pressure { warning = 0xffffb957; }
            ak_prof_row(h,x,183,w,warning,&line);
        } else {
            for j in 0..4 {
                let mut top: USize = 0;
                for i in 1..32 { if times[i] > times[top] { top = i; } }
                if times[top] == 0 || total == 0 { break; }
                let y: I32 = 117+cast<I32>(j)*22;
                let bar: I32 = cast<I32>(floor(cast<F64>(w-227)*cast<F64>(times[top])/cast<F64>(total)));
                ak_pause_fill(h,AkRect(x+147,y+8,w-227,5),0xff26364a,2);
                ak_pause_fill(h,AkRect(x+147,y+8,ak_ui_max(1,bar),5),ink,2);
                ak_pause_text(h,AkRect(x,y,146,20),14,3,0xffe6edf8,utf8_bytes(ak_prof_name(gpu,top)));
                resize(&mut line,0); ak_prof_label(&mut line,times[top]);
                ak_pause_text(h,AkRect(x+w-78,y,78,20),14,5,ink,slice(&line,0,len(&line)));
                times[top] = 0;
            }
        }
        resize(&mut line,0);
        if p.frames > 1 { ak_text_append(&mut line,utf8_bytes("Warm   ")); }
        ak_text_append(&mut line,utf8_bytes("Budget  ")); ak_prof_label(&mut line,p.budget);
        ak_prof_value(&mut line," ms    Over  ",p.slow);
        let ranges: USize = s.memory.jobs.ranges+s.memory.ecs.ranges;
        if p.tab == 1 && s.status == 3 && s.memory.shadows.lighting.rays.requested == 0 {
            ak_text_append(&mut line,utf8_bytes("    RT off"));
        }
        if p.tab == 2 && s.memory.textures.virtual_count != 0 {
            ak_prof_value(&mut line,"    Miss  ",cast<U64>(s.memory.textures.missed));
            ak_prof_value(&mut line,"    Q  ",cast<U64>(s.memory.textures.quality));
        } else if p.tab == 1 && s.memory.shadows.lighting.rays.requested != 0 {
            let rt: AkPerfRays = s.memory.shadows.lighting.rays;
            resize(&mut line,0);
            ak_text_append(&mut line,utf8_bytes("RT"));
            if rt.mode == 0 { ak_text_append(&mut line,utf8_bytes(" off")); }
            if (rt.mode & 1) != 0 { ak_text_append(&mut line,utf8_bytes(" Shadows")); }
            if (rt.mode & 2) != 0 { ak_text_append(&mut line,utf8_bytes(" Refl")); }
            if (rt.mode & 4) != 0 { ak_text_append(&mut line,utf8_bytes(" GI")); }
            ak_prof_value(&mut line,"   BLAS ",cast<U64>(rt.blas));
            ak_prof_value(&mut line,"   Inst ",cast<U64>(rt.instances));
            if rt.gi.bytes != 0 { ak_prof_value(&mut line,"   spp ",cast<U64>(rt.gi.samples)); }
        } else if p.tab == 1 && s.memory.shadows.lighting.probes.count != 0 {
            let gi: AkPerfProbes = s.memory.shadows.lighting.probes;
            ak_prof_value(&mut line,"    Probes  ",cast<U64>(gi.updates));
            ak_prof_value(&mut line," / ",cast<U64>(gi.count));
            ak_prof_value(&mut line,"    Rays  ",cast<U64>(gi.updates)*256);
        } else if p.tab == 1 && s.memory.shadows.lighting.visible != 0 {
            let lamps: AkPerfLighting = s.memory.shadows.lighting;
            ak_prof_value(&mut line,"    Lights  ",cast<U64>(lamps.visible));
            ak_prof_value(&mut line,"    Face hits  ",cast<U64>(lamps.reused));
            ak_prof_value(&mut line," / ",cast<U64>(lamps.faces));
        } else if p.tab == 1 && s.memory.shadows.selected != 0 {
            ak_prof_value(&mut line,"    Shadow hits  ",cast<U64>(s.memory.shadows.hits));
            ak_prof_value(&mut line," / ",cast<U64>(s.memory.shadows.selected));
        } else if p.tab == 1 && s.memory.visibility.indirect != 0 {
            ak_prof_value(&mut line,"    Draws  ",cast<U64>(s.memory.visibility.indirect));
            ak_prof_value(&mut line," / ",cast<U64>(s.memory.visibility.calls));
        } else if ranges == 0 { ak_prof_value(&mut line,"    Batches  ",s.memory.batches); }
        else {
            ak_prof_value(&mut line,"    Jobs  ",cast<U64>(ranges));
            let mut lanes: USize = s.memory.jobs.lanes;
            if lanes < s.memory.ecs.lanes { lanes = s.memory.ecs.lanes; }
            ak_prof_value(&mut line," / ",cast<U64>(lanes));
        }
        ak_prof_row(h,x,207,w,0xffb4c3d6,&line);
        if p.frozen { ak_pause_text(h,AkRect(x,231,w,20),13,3,ink,utf8_bytes("Left / Right    Inspect     F11    Resume")); }
        else { ak_pause_text(h,AkRect(x,231,w,20),13,3,0xff93adc6,utf8_bytes("F10    View      F11    Freeze      F12    Hide")); }
    }

    fn ak_prof_overlay(h: &mut AkHud, p: &AkProfile, width: USize, height: USize) -> Unit {
        if !p.visible { return; }
        let world: AkWorld = zero<AkWorld>(); let library: AkMeshLibrary = zero<AkMeshLibrary>();
        h.dirty = true;
        if !ak_ui_layout(h,&world,width,height,0,true) { return; }
        ak_ui_paint(h,&world,&library); ak_prof_paint(h,p);
    }
}
