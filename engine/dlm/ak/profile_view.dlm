module ak.profile_view
import ak.profile_export
import ak.pause

native {
    fn ak_prep_peak(p: &AkProfile) -> USize {
        let mut age: USize = 0;
        let mut peak: U64 = 0;
        for i in 0..len(&p.samples) {
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            if s.serial != p.first_frame && s.kind != 3 && s.cpu[5] >= peak {
                peak = s.cpu[5]; age = len(&p.samples)-1-i;
            }
        }
        return age;
    }

    fn ak_prof_filename(stamp: U64) -> Buffer<U8> {
        let mut name: Buffer<U8> = ak_text_copy(utf8_bytes("AK-Scene-"));
        ak_text_unsigned(&mut name,stamp); ak_text_append(&mut name,utf8_bytes(".json"));
        return move name;
    }

    fn ak_prof_key(p: &mut AkProfile, key: U32, keep: Bool) -> Bool {
        if key == 0x1ffc9 {
            p.visible = !p.visible;
            if p.visible { let budget: U64 = p.budget; ak_prof_open(p,budget); }
            else { p.frozen = false; p.active = keep; }
            p.selected = 0;
        } else if !p.visible { return false; }
        else if key == 0x1ffc0 {
            p.export_id = os_monotonic_ns();
            let name: Buffer<U8> = ak_prof_filename(p.export_id);
            p.export_failed = len(&p.samples) == 0 || !ak_prof_save(&*p,slice(&name,0,len(&name)));
        } else if key == 0x1ffc7 { p.tab = (p.tab+1)%5; }
        else if key == 0x1ffc8 {
            p.frozen = !p.frozen; p.selected = 0;
            if !p.frozen { p.rate = zero<AkPresentRate>(); }
            else if p.tab == 4 { p.selected = ak_prep_peak(&*p); }
        }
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
        ak_prof_graph_sized(h,p,x,w,ink,49);
    }

    fn ak_prof_graph_sized(h: &mut AkHud, p: &AkProfile, x: I32, w: I32, ink: U32, height: I32) -> Unit {
        ak_pause_fill(h,AkRect(x,62,w,height),0xff08101b,3);
        let bottom: I32 = 62+height;
        let pixels: F64 = cast<F64>(height-1);
        let width: USize = cast<USize>(w);
        let count: USize = len(&p.samples);
        let mut columns: USize = count;
        if columns < 24 { columns = 24; }
        let mut scale: U64 = p.budget*2;
        if p.tab == 2 { scale = p.peak.process.peak; if scale < p.peak.vk { scale = p.peak.vk; } }
        if p.tab == 4 {
            for i in 0..count { if p.samples[i].cpu[5] > scale { scale = p.samples[i].cpu[5]; } }
        }
        if scale == 0 { return; }
        for i in 0..count {
            let at: I32 = x+w-cast<I32>((count-i)*width/columns);
            let next: I32 = x+w-cast<I32>((count-i-1)*width/columns);
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            let mut value: U64 = s.work;
            if p.tab == 1 || p.tab == 3 { value = s.device; }
            if p.tab == 2 { value = s.memory.process.rss; }
            if p.tab == 4 { value = s.cpu[5]; }
            let mut color: U32 = ink;
            if p.tab != 2 && value > p.budget { color = 0xffffb957; }
            if p.frozen && i+p.selected+1 == count { ak_pause_fill(h,AkRect(at,62,2,height),0xffeef6ff,0); color = 0xffffffff; }
            if value == 0 || next <= at { continue; }
            if value > scale { value = scale; }
            let bar: I32 = ak_ui_max(1,cast<I32>(floor(cast<F64>(value)*pixels/cast<F64>(scale))));
            ak_pause_fill(h,AkRect(at,bottom-bar,next-at,bar),color,0);
        }
        if p.tab != 2 {
            let y: I32 = bottom-cast<I32>(floor(pixels*cast<F64>(p.budget)/cast<F64>(scale)));
            ak_pause_fill(h,AkRect(x,y,w,1),0xb2ffc771,0);
        }
    }

    fn ak_prof_footer(h: &mut AkHud, p: &AkProfile, x: I32, w: I32) -> Unit {
        let now: U64 = os_monotonic_ns();
        let mut line: Buffer<U8> = buffer<U8>(0);
        let mut color: U32 = 0xffb6cde0;
        if p.export_id != 0 && saturating_sub(now,p.export_id) < 4000000000 {
            if p.export_failed { line = ak_text_copy(utf8_bytes("Trace export failed")); color = 0xffffb957; }
            else { line = ak_prof_filename(p.export_id); color = 0xff67e4c4; }
        } else if p.frozen { line = ak_text_copy(utf8_bytes("Left/Right   F11 Resume   F3 Export")); }
        else if p.tab == 4 { line = ak_text_copy(utf8_bytes("F10 View   F11 Peak   F3 Export")); }
        else if w >= 390 { line = ak_text_copy(utf8_bytes("F10 View    F11 Freeze    F3 Export    F12 Hide")); }
        else { line = ak_text_copy(utf8_bytes("F10 View   F11 Freeze   F3 Export")); }
        ak_pause_text(h,AkRect(x,231,w,21),15,3,color,slice(&line,0,len(&line)));
    }

    fn ak_prof_prep_view(h: &mut AkHud, p: &AkProfile, s: &AkPerfSample, x: I32, w: I32, ink: U32) -> Unit {
        let mut label: Buffer<U8> = buffer<U8>(0);
        ak_prof_label(&mut label,s.cpu[5]);
        ak_text_append(&mut label,utf8_bytes(" ms    AKARI "));
        ak_text_append(&mut label,utf8_bytes(ak_prep_action(s.prep.action)));
        if s.prep.grid != 0 && w >= 380 { ak_prof_value(&mut label,"  ",cast<U64>(s.prep.grid)); }
        if w >= 440 && s.prep.probe_build { ak_text_append(&mut label,utf8_bytes("    DDGI build")); }
        ak_pause_text(h,AkRect(x,37,w,21),16,3,0xffeef6ff,slice(&label,0,len(&label)));
        ak_prof_graph(h,p,x,w,ink);
        let mut first: U64 = 0;
        let mut end: U64 = 0;
        let mut times: Array<U64,16> = s.prep.ns;
        for i in 0..16 {
            let start: U64 = s.prep.starts[i];
            if times[i] == 0 { continue; }
            if first == 0 || start < first { first = start; }
            let last: U64 = saturating_add(start,times[i]);
            if last > end { end = last; }
        }
        // Each row uses the same wall-clock axis. Gaps outside the two
        // preparation intervals remain visible and do not inflate the total.
        let left: I32 = x+147;
        let width: I32 = w-224;
        for row in 0..4 {
            let mut top: USize = 0;
            for i in 1..16 { if times[i] > times[top] { top = i; } }
            if times[top] == 0 || end <= first { break; }
            let y: I32 = 115+cast<I32>(row)*22;
            let scale: F64 = cast<F64>(width)/cast<F64>(end-first);
            let a: I32 = cast<I32>(floor(cast<F64>(s.prep.starts[top]-first)*scale));
            let b: I32 = cast<I32>(floor(cast<F64>(s.prep.starts[top]+times[top]-first)*scale));
            let mut color: U32 = ink;
            if top >= 3 && top <= 5 { color = 0xff83bfff; }
            if top >= 6 && top <= 11 { color = 0xffffbf73; }
            if top >= 14 { color = 0xffdba1ff; }
            ak_pause_text(h,AkRect(x,y,145,21),16,3,0xffeef6ff,utf8_bytes(ak_prep_name(top)));
            ak_pause_fill(h,AkRect(left,y+7,width,8),0xff27364a,2);
            ak_pause_fill(h,AkRect(left+a,y+7,ak_ui_max(1,b-a),8),color,2);
            resize(&mut label,0); ak_prof_label(&mut label,times[top]);
            ak_pause_text(h,AkRect(x+w-76,y,76,21),16,5,color,slice(&label,0,len(&label)));
            times[top] = 0;
        }
        resize(&mut label,0);
        if s.prep.view == 2 { ak_text_append(&mut label,utf8_bytes("Game")); }
        else if s.prep.view == 1 { ak_text_append(&mut label,utf8_bytes("Scene")); }
        if s.prep.play { ak_text_append(&mut label,utf8_bytes("  Play")); }
        if s.prep.view != 0 { ak_prof_value(&mut label,"  ID ",cast<U64>(s.prep.selection)); }
        if s.prep.worker.finish > s.prep.worker.start {
            ak_text_append(&mut label,utf8_bytes("    Worker "));
            ak_prof_label(&mut label,s.prep.worker.finish-s.prep.worker.start);
            ak_text_append(&mut label,utf8_bytes(" ms"));
        } else if s.prep.voxels != 0 { ak_prof_value(&mut label,"    Voxels ",cast<U64>(s.prep.voxels)); }
        ak_prof_row(h,x,206,w,0xffb6cde0,&label);
        ak_prof_footer(h,p,x,w);
    }

    fn ak_prof_paint(h: &mut AkHud, p: &AkProfile) -> Unit {
        if !p.visible || h.layer.width < 324 || h.layer.height < 270 { return; }
        if len(&h.paint) == 0 { push(&mut h.paint,ak_canvas_new()); }
        let width: I32 = cast<I32>(h.layer.width);
        let mut w: I32 = ak_ui_min(410,width-44);
        if p.tab == 4 { w = ak_ui_min(512,width-44); }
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
        let colors: Array<U32,5> = array<Array<U32,5>>(0xff67e4c4,0xff85bcff,0xffcfabff,0xff9de4fc,0xff79ecd2);
        let titles: Array<Utf8,5> = array<Array<Utf8,5>>("CPU","GPU","MEMORY","GPU FX","SCENE PREP");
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
        if p.tab == 4 {
            ak_pause_text(h,AkRect(x,14,w,22),16,3,ink,slice(&line,0,len(&line)));
            ak_prof_prep_view(h,p,&s,x,w,ink);
            return;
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
            ak_text_append(&mut line,utf8_bytes("   F10"));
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
        let sim_lod: Bool = p.tab == 0 && s.memory.lod.mode != 0;
        let agents: Bool = p.tab == 0 && s.memory.ai.agents != 0;
        let spatial: Bool = p.tab == 0 && ak_prof_spatial_active(s.memory.spatial);
        if spatial && sim_lod && agents { ak_prof_graph_sized(h,p,x,w,ink,33); }
        else { ak_prof_graph(h,p,x,w,ink); }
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
            let mut first: I32 = 117; let mut step: I32 = 22; let mut height: I32 = 20;
            if sim_lod || agents || spatial { first = 113; step = 18; height = 18; }
            if (sim_lod && agents) || (spatial && (sim_lod || agents)) { first = 111; step = 15; height = 15; }
            if spatial && sim_lod && agents { first = 95; }
            for j in 0..4 {
                let mut top: USize = 0;
                for i in 1..32 { if times[i] > times[top] { top = i; } }
                if times[top] == 0 || total == 0 { break; }
                let y: I32 = first+cast<I32>(j)*step;
                let bar: I32 = cast<I32>(floor(cast<F64>(w-227)*cast<F64>(times[top])/cast<F64>(total)));
                ak_pause_fill(h,AkRect(x+147,y+height/2-2,w-227,5),0xff26364a,2);
                ak_pause_fill(h,AkRect(x+147,y+height/2-2,ak_ui_max(1,bar),5),ink,2);
                ak_pause_text(h,AkRect(x,y,146,height),14,3,0xffe6edf8,utf8_bytes(ak_prof_name(gpu,top)));
                resize(&mut line,0); ak_prof_label(&mut line,times[top]);
                ak_pause_text(h,AkRect(x+w-78,y,78,height),14,5,ink,slice(&line,0,len(&line)));
                times[top] = 0;
            }
            if spatial {
                let q: AkPerfSpatial = s.memory.spatial;
                resize(&mut line,0);
                ak_prof_value(&mut line,"Query nodes  ",q.nodes);
                if q.checks != 0 {
                    let percent: U64 = cast<U64>(floor(cast<F64>(q.hits)*100.0/cast<F64>(q.checks)));
                    ak_prof_value(&mut line,"   LOS cache  ",percent);
                    push(&mut line,U8(37));
                    if w >= 360 { ak_prof_value(&mut line,"   Rays  ",q.rays); }
                } else {
                    ak_prof_value(&mut line,"   Builds  ",q.builds);
                    if w >= 360 { ak_prof_value(&mut line,"   Refits  ",q.refits); }
                }
                let mut y: I32 = 185;
                if sim_lod || agents { y = 168; }
                if sim_lod && agents { y = 153; }
                ak_prof_row(h,x,y,w,ink,&line);
            }
            if agents {
                let ai: AkPerfAi = s.memory.ai;
                resize(&mut line,0);
                ak_prof_value(&mut line,"AI  ",ai.active); ak_prof_value(&mut line,"/",ai.agents);
                if ai.ranges == 0 { ak_text_append(&mut line,utf8_bytes("   Serial")); }
                else {
                    ak_prof_value(&mut line,"   Lanes  ",ai.lanes);
                    ak_prof_value(&mut line,"   Ranges  ",ai.ranges);
                }
                if w >= 360 { ak_prof_value(&mut line,"   Ordered  ",ai.ordered); }
                let mut y: I32 = 185;
                if sim_lod { y = 168; }
                ak_prof_row(h,x,y,w,ink,&line);
            }
            if sim_lod {
                let lod: AkPerfSimLod = s.memory.lod;
                resize(&mut line,0);
                ak_prof_value(&mut line,"Sim LOD  ",lod.ran); ak_prof_value(&mut line,"/",lod.due);
                ak_prof_value(&mut line,"   Work  ",lod.spent);
                if lod.budget != 0 { ak_prof_value(&mut line,"/",lod.budget); }
                if w >= 360 { ak_prof_value(&mut line,"   Deferred  ",lod.deferred); }
                let mut color: U32 = ink;
                if lod.over != 0 { color = 0xffffb957; }
                ak_prof_row(h,x,185,w,color,&line);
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
        if p.tab == 0 && (s.pacing[0] != 0 || s.pacing[1] != 0 || s.pacing[2] != 0 || s.pacing[4] != 0) {
            resize(&mut line,0);
            ak_text_append(&mut line,utf8_bytes("Fence ")); ak_prof_label(&mut line,s.pacing[0]);
            ak_text_append(&mut line,utf8_bytes("  Cap ")); ak_prof_label(&mut line,s.pacing[1]);
            ak_text_append(&mut line,utf8_bytes("  Events ")); ak_prof_label(&mut line,s.pacing[2]);
            ak_text_append(&mut line,utf8_bytes("  WSI ")); ak_prof_label(&mut line,s.pacing[3]+s.pacing[4]);
        } else if p.tab == 2 && s.memory.textures.virtual_count != 0 {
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
        ak_prof_footer(h,p,x,w);
    }

    fn ak_prof_overlay(h: &mut AkHud, p: &AkProfile, width: USize, height: USize) -> Unit {
        if !p.visible { return; }
        let world: AkWorld = zero<AkWorld>(); let library: AkMeshLibrary = zero<AkMeshLibrary>();
        h.dirty = true;
        if !ak_ui_layout(h,&world,width,height,0,true) { return; }
        ak_ui_paint(h,&world,&library); ak_prof_paint(h,p);
    }
}
