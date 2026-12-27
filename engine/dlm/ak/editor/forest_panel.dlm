module ak.editor.forest_panel
import ak.editor.land_nodes
import ak.editor.land_stream

native {
    record AkForestControl repr(C) { id: USize; detail: Bool; step: F32; }

    fn ak_forest_box(vp: AkRect, row: USize, col: USize, cols: USize) -> AkRect {
        let w: I32 = 336/cast<I32>(cols);
        return AkRect(vp.x+12+cast<I32>(col)*w,vp.y+76+cast<I32>(row)*28,w-3,25);
    }

    fn ak_forest_step(s: &AkLandStudio, r: AkForestSelection, row: USize, col: USize) -> AkForestControl {
        let b: Bool = col == 1;
        if s.forest.tab == 5 && r.sway[4] != 0 {
            if row == 3 { return AkForestControl(r.sway[0],b,0.05); }
            if row == 4 { if b { return AkForestControl(r.sway[1],true,0.1); } return AkForestControl(r.sway[1],false,5.0); }
            if row == 5 { if b { return AkForestControl(r.sway[2],true,1.0); } return AkForestControl(r.sway[2],false,0.05); }
            if row == 6 { if b { return AkForestControl(r.sway[3],true,0.05); } return AkForestControl(r.sway[3],false,0.5); }
            if row == 7 && !b { return AkForestControl(r.sway[4],true,2.0); }
        }
        if r.output != 0 && s.forest.tab == 0 {
            if row == 3 { return AkForestControl(r.band,b,1.0); }
            if row == 4 { return AkForestControl(r.slope,b,1.0); }
            if row == 5 { return AkForestControl(r.wet,b,0.05); }
            if row == 6 { if !b { return AkForestControl(r.layer,false,1.0); } return AkForestControl(r.layer,true,0.05); }
            if row == 7 && !b { return AkForestControl(r.output,false,10.0); }
        }
        if s.forest.tab == 1 && row == 4 { return AkForestControl(r.mix,b,0.1); }
        if s.forest.tab == 2 && r.output != 0 {
            if row == 3 { if !b { return AkForestControl(r.grid,false,0.25); } return AkForestControl(r.grid,true,1.0); }
            if row == 5 { if !b { return AkForestControl(r.cluster,false,1.0); } return AkForestControl(r.cluster,true,0.05); }
            if row == 7 { return AkForestControl(r.scale,b,0.05); }
        }
        if s.forest.tab == 4 && r.floor_id != 0 {
            if row == 3 && !b { return AkForestControl(r.floor_id,true,50.0); }
            if row == 4 { return AkForestControl(r.sizes,b,0.05); }
            if row == 5 { if b { return AkForestControl(r.light,true,0.1); } return AkForestControl(r.light,false,0.05); }
            if row == 6 { if b { return AkForestControl(r.niche,true,0.5); } return AkForestControl(r.niche,false,0.05); }
        }
        if s.forest.tab == 3 {
            if row == 4 { return AkForestControl(r.pin,b,1.0); }
            if row == 5 { return AkForestControl(r.hole,b,0.5); }
        }
        return zero<AkForestControl>();
    }

    fn ak_forest_value(c: &mut AkCanvas, app: &AkEditor, box_: AkRect, v: AkForestControl) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let n: AkLandNode = s.nodes[v.id-1];
        let mut label: Utf8 = ak_world_first_label(n.kind); let mut value: F32 = n.amount;
        let mut f: USize = 815;
        if v.detail { label = ak_world_second_label(n.kind); value = n.detail; f = 816; }
        if n.kind == 119 { label = "Min m"; if v.detail { label = "Max m"; } }
        if n.kind == 121 { label = "Dry"; if v.detail { label = "Wet"; } }
        if n.kind == 122 { label = "Layer"; if v.detail { label = "Min wt."; } }
        if n.kind == 123 || n.kind == 127 { label = "Radius"; if v.detail { label = "Blend"; } }
        if n.kind == 124 { label = "Per ha"; }
        if n.kind == 125 && !v.detail { label = "Gap m"; }
        if n.kind == 128 { label = "Per ha"; }
        if n.kind == 132 { label = "Reach"; if v.detail { label = "Back s"; } }
        if n.kind == 133 { label = "Yaw"; if v.detail { label = "Wind x"; } }
        if n.kind == 134 { label = "Gust"; if v.detail { label = "Wave m"; } }
        if n.kind == 135 { label = "Cut kJ"; if v.detail { label = "Impact"; } }
        if n.kind == 136 { label = "Range"; }
        if n.kind == 129 { label = "Min"; if v.detail { label = "Max"; } }
        if n.kind == 130 { label = "Shade"; if v.detail { label = "Gap m"; } }
        if n.kind == 131 { label = "Wet"; if v.detail { label = "Patch"; } }
        if n.kind == 75 { label = "Min"; if v.detail { label = "Max"; } }
        let text: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
        ak_ui_text(c,AkRect(box_.x+2,box_.y,49,box_.h),utf8_bytes(label),12,0xffd0dbe8);
        ak_ui_button(c,AkRect(box_.x+50,box_.y,22,25),"-",false,true);
        ak_ui_button(c,AkRect(box_.x+143,box_.y,22,25),"+",false,true);
        let input: AkRect = AkRect(box_.x+73,box_.y,69,25);
        if app.field_ == f && s.selected == v.id { ak_ui_field(c,input,app); }
        else {
            ak_rect(&mut c.frame,input,0xff101720);
            ak_ink_center(c,input,slice(&text,0,len(&text)),13,0xff95e6cc);
        }
    }

    fn ak_forest_caption(c: &mut AkCanvas, vp: AkRect, row: USize, text: Utf8) -> Unit {
        ak_ink_center(c,ak_forest_box(vp,row,0,1),utf8_bytes(text),13,0xff9fb7cd);
    }

    fn ak_forest_count(c: &mut AkCanvas, box_: AkRect, title: Utf8, index: USize, count: USize) -> Unit {
        let mut label: Buffer<U8> = ak_text_copy(utf8_bytes(title));
        ak_text_unsigned(&mut label,cast<U64>(index+1)); ak_text_append(&mut label,utf8_bytes(" / "));
        ak_text_unsigned(&mut label,cast<U64>(count));
        ak_ink_center(c,box_,slice(&label,0,len(&label)),13,0xffc7e4f9);
    }

    fn ak_forest_name(app: &AkEditor, r: AkForestSelection) -> Buffer<U8> {
        let s: &AkLandStudio = &app.terrain;
        if r.mix == 0 || s.nodes[r.mix-1].a == 0 { return ak_text_copy(utf8_bytes("No species linked")); }
        let id: USize = s.nodes[r.mix-1].a;
        let n: AkLandNode = s.nodes[id-1];
        if n.kind == 77 {
            let ref_: AkEntityId = AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail));
            if ref_.index == 0 && ref_.generation != 0 && cast<USize>(ref_.generation) <= len(&s.forest.files) {
                return ak_edit_copy(&s.forest.files[cast<USize>(ref_.generation)-1].path);
            }
            if ak_ecs_row(&app.doc.live.scene.world,ref_) == 0 { return ak_text_copy(utf8_bytes("Missing mesh - relink in Graph")); }
            return ak_edit_copy(&app.doc.live.scene.world.entities[cast<USize>(ref_.index)-1].mesh.mesh);
        }
        if n.kind == 96 && n.amount == 9.0 { return ak_text_copy(utf8_bytes("Native Pine")); }
        let mut text: Buffer<U8> = ak_text_copy(utf8_bytes("Graph  #"));
        ak_text_unsigned(&mut text,cast<U64>(id));
        if n.kind == 109 {
            let k: USize = ak_land_find(&s.nodes,id,99);
            if k != 0 {
                let names: Array<Utf8,6> = array<Array<Utf8,6>>("Oak","Fir","Willow","Birch","Maple","Palm");
                for j in 0..6 {
                    if s.nodes[k-1].amount == cast<F32>(731+j*449) {
                        ak_text_append(&mut text,utf8_bytes("    ")); ak_text_append(&mut text,utf8_bytes(names[j]));
                    }
                }
            }
        }
        return move text;
    }

    fn ak_forest_map(vp: AkRect) -> AkRect {
        if vp.w < 610 { return zero<AkRect>(); }
        return AkRect(vp.x+358,vp.y+72,246,288);
    }

    fn ak_forest_preview(c: &mut AkCanvas, s: &AkLandStudio, r: AkForestSelection, panel: AkRect) -> Unit {
        if panel.w == 0 || r.output == 0 || s.preview.side < 2 { return; }
        ak_rect(&mut c.frame,panel,0xff17212c);
        let x: I32 = panel.x+11; let y: I32 = panel.y+30;
        let ground: Bool = s.forest.tab == 4;
        let mut mask: USize = r.output;
        if ground && r.floor_id != 0 { mask = r.floor_id; }
        let valid: Bool = s.preview.ready[mask];
        for i in 0..56*56 {
            let u: F32 = (cast<F32>(i%56)+0.5)/56.0;
            let v: F32 = (cast<F32>(i/56)+0.5)/56.0;
            let mut value: F32 = 0.0;
            if valid { value = ak_site_weight(&s.preview,mask,u,v); }
            let tint: U32 = U32(0xff101923)+cast<U32>(floor(value*29.0))*U32(0x010302);
            ak_rect(&mut c.frame,AkRect(x+cast<I32>(i%56)*4,y+cast<I32>(i/56)*4,4,4),tint);
        }
        let mut palette: Array<U32,193> = zero<Array<U32,193>>();
        let mut current: USize = s.nodes[r.output-1].b;
        let colors: Array<U32,5> = array<Array<U32,5>>(0xff99dbff,0xffffa577,0xffbf9dfa,0xff98efb3,0xffff9fb7);
        for i in 0..r.entries {
            palette[current] = colors[i%5];
            if current == r.mix { palette[current] = 0xffffe283; }
            current = s.nodes[current-1].b;
        }
        if ground {
            let hues: Array<U32,6> = array<Array<U32,6>>(0xff49daa8,0xffa1c262,0xff58a5ec,0xffc7bac0,0xffcd9949,0xffec916d);
            for j in 0..len(&s.nodes) {
                let n: AkLandNode = s.nodes[j];
                if n.kind == 128 && n.a == r.output { palette[j+1] = hues[cast<USize>(n.amount)-1]; }
            }
        }
        let mut selected: USize = 0; let mut total: USize = 0; let mut group: USize = 0;
        for i in 0..len(&s.points) {
            let p: AkGrovePoint = s.points[i];
            if p.asset == 0 || p.asset > len(&s.nodes) { continue; }
            let k: USize = s.nodes[p.asset-1].kind;
            if ground && k == 126 {
                let a: I32 = x+cast<I32>(floor((p.p.x/s.base.span+0.5)*224.0));
                let b: I32 = y+cast<I32>(floor((p.p.z/s.base.span+0.5)*224.0));
                ak_rect(&mut c.frame,AkRect(a-1,b-1,3,3),0xff08101a);
                continue;
            }
            if (ground && k != 128) || (!ground && k != 126) { continue; }
            let mut color: U32 = palette[p.asset]; total = total+1;
            if color == 0 { color = 0xff687483; } else { group = group+1; }
            let picked: Bool = (ground && p.asset == r.floor_id) || (!ground && p.asset == r.mix);
            if picked { selected = selected+1; }
            if ground && picked { color = 0xffffe283; }
            let a: I32 = x+cast<I32>(floor((p.p.x/s.base.span+0.5)*224.0));
            let b: I32 = y+cast<I32>(floor((p.p.z/s.base.span+0.5)*224.0));
            if ground && !picked { ak_rect(&mut c.frame,AkRect(a,b,2,2),color); }
            else { ak_rect(&mut c.frame,AkRect(a-1,b-1,3,3),color); }
        }
        if r.pin != 0 && s.forest.tab == 3 {
            let pin: AkLandNode = s.nodes[r.pin-1];
            let radius: F32 = s.nodes[r.hole-1].amount;
            for k in 0..160 {
                let a: F32 = cast<F32>(k)*0.039269908;
                let u: F32 = 0.5+(pin.amount+radius*cos(a))/s.base.span;
                let v: F32 = 0.5+(pin.detail+radius*sin(a))/s.base.span;
                if u >= 0.0 && u < 1.0 && v >= 0.0 && v < 1.0 { ak_pixel(&mut c.frame,x+cast<I32>(floor(u*224.0)),y+cast<I32>(floor(v*224.0)),0xffff9062); }
            }
        }
        let mut label: Buffer<U8> = ak_text_copy(utf8_bytes("Biome  "));
        ak_text_unsigned(&mut label,cast<U64>(group)); ak_text_append(&mut label,utf8_bytes("      Tile  "));
        ak_text_unsigned(&mut label,cast<U64>(total));
        ak_ink_center(c,AkRect(panel.x,panel.y,246,29),slice(&label,0,len(&label)),13,0xffb5cce0);
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Selected species  "));
        if ground { line = ak_text_copy(utf8_bytes("Selected cover  ")); }
        ak_text_unsigned(&mut line,cast<U64>(selected));
        if len(&s.points) >= 8192 { line = ak_text_copy(utf8_bytes("Tile capacity reached")); }
        if !valid { line = ak_text_copy(utf8_bytes("Check connections in Graph")); }
        ak_ink_center(c,AkRect(panel.x,y+3+224,246,26),slice(&line,0,len(&line)),13,0xffffe283);
    }


    // After the seven built-ins, reuse a graph source without duplicating its
    // mesh, materials or generator. Its weight and scale still belong to this biome.
    fn ak_forest_sources(s: &AkLandStudio, index: USize) -> USize {
        let mut count: USize = 7;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k != 77 && k != 109 { continue; }
            if index == count { return i+1; }
            count = count+1;
        }
        if index == 0 { return count; }
        return 0;
    }

    fn ak_cover_panel(c: &mut AkCanvas, s: &AkLandStudio, vp: AkRect, r: AkForestSelection) -> Unit {
        let active: Bool = r.floor_id != 0;
        if active {
            ak_ui_button(c,ak_forest_box(vp,2,0,4),"<",false,r.covers > 1);
            ak_ui_button(c,ak_forest_box(vp,2,3,4),">",false,r.covers > 1);
            let mut title: Buffer<U8> = ak_text_copy(utf8_bytes(ak_cover_name(cast<USize>(s.nodes[r.floor_id-1].amount))));
            if r.custom != 0 { ak_text_append(&mut title,utf8_bytes(" *")); }
            ak_text_append(&mut title,utf8_bytes("    "));
            ak_text_unsigned(&mut title,cast<U64>(r.layer_at+1)); ak_text_append(&mut title,utf8_bytes(" / "));
            ak_text_unsigned(&mut title,cast<U64>(r.covers));
            ak_ink_center(c,AkRect(vp.x+95,vp.y+132,165,25),slice(&title,0,len(&title)),13,0xffc7e4f9);
            ak_ui_button(c,ak_forest_box(vp,3,1,2),"Remove layer",false,true);
        } else {
            ak_forest_caption(c,vp,2,"Ground cover for this biome");
            ak_forest_caption(c,vp,3,"Choose a layer or add the automatic mix");
            ak_forest_caption(c,vp,4,"Shade   -1 sun    0 any    +1 under trees");
            ak_forest_caption(c,vp,5,"Wet   -1 dry    0 any    +1 damp");
            ak_forest_caption(c,vp,6,"Gap from trunks and patch size in metres");
        }
        for i in 0..6 {
            ak_ui_button(c,ak_forest_box(vp,7,i,6),ak_cover_name(i+1),false,len(&s.nodes) <= 188);
        }
        ak_ui_button(c,ak_forest_box(vp,8,0,3),"Auto mix",false,len(&s.nodes) <= 188);
        ak_ui_button(c,ak_forest_box(vp,8,1,3),"Reset",false,r.niche != 0);
        let mut mesh: Utf8 = "Project mesh";
        if r.custom != 0 { mesh = "Use native"; }
        ak_ui_button(c,ak_forest_box(vp,8,2,3),mesh,r.custom != 0,r.sizes != 0);
    }

    fn ak_forest_panel(c: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let s: &AkLandStudio = &app.terrain;
        let r: AkForestSelection = ak_forest_selection(s);
        let tab: USize = s.forest.tab;
        ak_rect(&mut c.frame,AkRect(vp.x+8,vp.y+71,341,288),0xff19232f);
        ak_ui_button(c,ak_forest_box(vp,0,0,4),"+ Biome",false,len(&s.nodes) <= 182);
        if r.output != 0 {
            ak_ui_button(c,ak_forest_box(vp,0,2,8),"<",false,r.count > 1);
            ak_forest_count(c,AkRect(vp.x+136,vp.y+76,81,25),"",r.at,r.count);
            ak_ui_button(c,ak_forest_box(vp,0,5,8),">",false,r.count > 1);
            let mut toggle: Utf8 = "Off";
            if s.nodes[r.output-1].detail != 0.0 { toggle = "On"; }
            ak_ui_button(c,ak_forest_box(vp,0,6,8),toggle,s.nodes[r.output-1].detail != 0.0,true);
            ak_ui_button(c,ak_forest_box(vp,0,7,8),"X",false,true);
            let tabs: Array<Utf8,6> = array<Array<Utf8,6>>("Habitat","Trees","Pattern","Gaps","Cover","Motion");
            for i in 0..6 { ak_ui_button(c,ak_forest_box(vp,1,i,6),tabs[i],tab == i,true); }
            if tab == 0 {
                ak_forest_caption(c,vp,2,"Height above water / slope / moisture");
                ak_ui_button(c,ak_forest_box(vp,7,1,2),"Reset habitat",false,r.band != 0);
                ak_forest_caption(c,vp,8,"Layer 0 = all soils     |     Wheel or type a value");
            } else if tab == 1 {
                ak_ui_button(c,ak_forest_box(vp,2,0,4),"<",false,r.entries > 1);
                ak_forest_count(c,AkRect(vp.x+96,vp.y+132,165,25),"Species  ",r.entry,r.entries);
                ak_ui_button(c,ak_forest_box(vp,2,3,4),">",false,r.entries > 1);
                let name: Buffer<U8> = ak_forest_name(app,r);
                ak_ink_center(c,ak_forest_box(vp,3,0,1),slice(&name,0,len(&name)),13,0xffffe283);
                let mut ratio: Buffer<U8> = ak_text_copy(utf8_bytes("Share   "));
                let total: F32 = ak_forest_total(&s.nodes,s.nodes[r.output-1].b);
                if total > 0.0 && r.mix != 0 {
                    ak_text_unsigned(&mut ratio,cast<U64>(floor(s.nodes[r.mix-1].amount*100.0/total+0.5)));
                    ak_text_append(&mut ratio,utf8_bytes("%"));
                } else { ratio = ak_text_copy(utf8_bytes("All weights zero")); }
                ak_ink_center(c,ak_forest_box(vp,5,0,2),slice(&ratio,0,len(&ratio)),13,0xff94d8c0);
                ak_ui_button(c,ak_forest_box(vp,5,1,2),"Remove species",false,r.entries > 1);
                ak_ui_button(c,ak_forest_box(vp,6,0,4),"<",false,true);
                let presets: Array<Utf8,7> = array<Array<Utf8,7>>("+ Oak","+ Fir","+ Willow","+ Birch","+ Maple","+ Palm","+ Pine");
                let choice: USize = s.forest.preset%ak_forest_sources(s,0);
                let centre: AkRect = AkRect(vp.x+96,vp.y+244,165,25);
                if choice < 7 { ak_ui_button(c,centre,presets[choice],false,true); }
                else {
                    let source: USize = ak_forest_sources(s,choice);
                    let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("+ Reuse "));
                    ak_text_append(&mut line,utf8_bytes(ak_world_label(s.nodes[source-1].kind)));
                    ak_text_append(&mut line,utf8_bytes(" #")); ak_text_unsigned(&mut line,cast<U64>(source));
                    ak_rect(&mut c.frame,centre,0xff303c4b);
                    ak_ink_center(c,centre,slice(&line,0,len(&line)),12,0xffd0e6f4);
                }
                ak_ui_button(c,ak_forest_box(vp,6,3,4),">",false,true);
                ak_ui_button(c,ak_forest_box(vp,7,0,2),"+ From Project",false,true);
                ak_ui_button(c,ak_forest_box(vp,7,1,2),"Edit in Graph",false,r.mix != 0);
                ak_forest_caption(c,vp,8,"Drop a .treegen or a static mesh here");
            } else if tab == 2 {
                ak_forest_caption(c,vp,2,"All biomes    /    Minimum spacing and seed");
                ak_forest_caption(c,vp,4,"Patch radius in metres and clustering");
                ak_forest_caption(c,vp,6,"Random scale before species multiplier");
                ak_ui_button(c,ak_forest_box(vp,8,0,2),"New seed",false,r.grid != 0);
                ak_ui_button(c,ak_forest_box(vp,8,1,2),"Reset pattern",false,true);
            } else if tab == 4 { ak_cover_panel(c,s,vp,r); }
            else if tab == 5 {
                if r.sway[4] == 0 {
                    ak_forest_caption(c,vp,3,"Wind, contact and tree damage in Play");
                    ak_ui_button(c,ak_forest_box(vp,4,0,1),"+ Enable on terrain",true,len(&s.nodes) <= 187);
                    ak_forest_caption(c,vp,6,"Works across all biomes on this terrain");
                } else {
                    let active: Bool = s.nodes[r.sway[4]-1].amount != 0.0;
                    let mut status: Utf8 = "Motion off";
                    if active { status = "Motion on"; }
                    ak_ui_button(c,ak_forest_box(vp,2,0,3),status,active,true);
                    ak_ui_button(c,ak_forest_box(vp,2,1,3),"Reset",false,true);
                    ak_ui_button(c,ak_forest_box(vp,2,2,3),"Remove",false,true);
                    ak_ink_center(c,ak_forest_box(vp,7,1,2),utf8_bytes("Wind radius in m"),12,0xff94d8c0);
                    if app.play.active && app.doc.live.scene.world.foliage.active {
                        let f: &AkFoliage = &app.doc.live.scene.world.foliage;
                        let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("Wind "));
                        ak_text_unsigned(&mut info,cast<U64>(f.stats.wind));
                        ak_text_append(&mut info,utf8_bytes("    Awake ")); ak_text_unsigned(&mut info,cast<U64>(f.stats.awake));
                        ak_text_append(&mut info,utf8_bytes("    Logs ")); ak_text_unsigned(&mut info,cast<U64>(len(&f.grid.logs)));
                        ak_ink_center(c,ak_forest_box(vp,8,0,1),slice(&info,0,len(&info)),12,0xff94d8c0);
                    } else { ak_forest_caption(c,vp,8,"Sky wind x gain    |    Cut 0 = unbreakable"); }
                }
            }
            else {
                if r.hole != 0 {
                    ak_ui_button(c,ak_forest_box(vp,2,0,4),"<",false,r.holes > 1);
                    ak_forest_count(c,AkRect(vp.x+96,vp.y+132,165,25),"Clearing  ",s.forest.hole%r.holes,r.holes);
                    ak_ui_button(c,ak_forest_box(vp,2,3,4),">",false,r.holes > 1);
                    ak_forest_caption(c,vp,3,"Terrain coordinates and empty radius in m");
                    ak_ui_button(c,ak_forest_box(vp,6,0,1),"Remove clearing",false,true);
                } else { ak_forest_caption(c,vp,4,"Keep tracks, camps and viewpoints clear"); }
                ak_ui_button(c,ak_forest_box(vp,7,0,2),"Pick in Scene",s.forest.pick,true);
                ak_ui_button(c,ak_forest_box(vp,7,1,2),"+ Centre",false,true);
                ak_forest_caption(c,vp,8,"Click the map to add a clearing for all biomes");
            }
            for row in 3..8 {
                for col in 0..2 {
                    let v: AkForestControl = ak_forest_step(s,r,row,col);
                    if v.id != 0 { ak_forest_value(c,app,ak_forest_box(vp,row,col,2),v); }
                }
            }
            ak_forest_preview(c,s,r,ak_forest_map(vp));
        } else {
            ak_forest_caption(c,vp,2,"Build a forest on the selected terrain");
            ak_ui_button(c,ak_forest_box(vp,4,0,1),"Create first biome",true,len(&s.nodes) <= 182);
            ak_forest_caption(c,vp,5,"Or start with a mixed stand");
            ak_ui_button(c,ak_forest_box(vp,6,0,2),"Pine + Oak",false,len(&s.nodes) <= 160);
            ak_ui_button(c,ak_forest_box(vp,6,1,2),"Pine + Birch",false,len(&s.nodes) <= 160);
            ak_forest_caption(c,vp,7,"Apply writes the graph into the scene");
        }
        ak_ui_button(c,ak_forest_box(vp,9,0,4),"Undo",false,s.cursor > 1);
        ak_ui_button(c,ak_forest_box(vp,9,1,4),"Redo",false,s.cursor < len(&s.history));
        ak_ui_button(c,ak_forest_box(vp,9,2,4),"Revert",false,true);
        ak_ui_button(c,ak_forest_box(vp,9,3,4),"Apply",true,r.output != 0 || r.grid != 0);
    }

    fn ak_forest_change(app: &mut AkEditor, v: AkForestControl, direction: I32) -> Unit {
        if v.id == 0 || v.id > len(&app.terrain.nodes) { return; }
        ak_land_select_node(&mut app.terrain,v.id);
        let mut i: USize = 15; if v.detail { i = 16; }
        if direction == 0 { ak_land_focus(app,i); return; }
        let value: F32 = app.terrain.values[i]+v.step*cast<F32>(direction);
        ak_land_parameter(&mut app.terrain,&mut app.land,i,value);
    }

    fn ak_forest_asset_drop(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if !ak_land_selected(&app.doc) || ak_forest_selection(&app.terrain).output == 0 {
            return ak_edit_fail(&mut app.doc,"Create or select a forest biome first",path,0);
        }
        if ak_mesh_kind(path) == 0 && !ak_asset_has_extension(path,utf8_bytes(".obj")) && !ak_gl_path(path) {
            return ak_edit_fail(&mut app.doc,"Choose a .treegen or static mesh in Project",path,0);
        }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
        let mut store_: AkRenderStore = zero<AkRenderStore>();
        store_.library = ak_mesh_library();
        let mesh: USize = ak_render_mesh_reference(&mut store_,&mut source,path);
        if mesh == 0 || mesh == 8 || mesh == 9 || mesh >= len(&store_.library.meshes) || len(&store_.library.meshes[mesh].rig.weights) != 0 {
            return ak_edit_fail(&mut app.doc,"Forest requires a readable static mesh",path,store_.issue.status);
        }
        if app.terrain.forest.tab == 4 && ak_forest_selection(&app.terrain).sizes == 0 {
            return ak_edit_fail(&mut app.doc,"Select a ground cover layer first",path,0);
        }
        if !ak_forest_file(&mut app.terrain,path) {
            return ak_edit_fail(&mut app.doc,"Forest needs two free graph nodes",path,0);
        }
        if app.terrain.forest.tab == 4 { app.notice = ak_text_copy(utf8_bytes("Cover mesh changed. Apply to update the scene.")); }
        else { app.notice = ak_text_copy(utf8_bytes("Species added to preview. Apply to update the scene.")); }
        return true;
    }

    fn ak_forest_reset(s: &mut AkLandStudio, r: AkForestSelection) -> Unit {
        for row in 3..8 {
            for j in 0..2 {
                let v: AkForestControl = ak_forest_step(&*s,r,row,j);
                if v.id == 0 { continue; }
                let k: USize = s.nodes[v.id-1].kind;
                if v.detail { s.nodes[v.id-1].detail = ak_world_detail_default(k); }
                else { s.nodes[v.id-1].amount = ak_world_amount_default(k); }
            }
        }
        ak_land_select_node(s,r.output); ak_land_preview(s);
    }


    fn ak_forest_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, wheel: I32) -> Bool {
        let map: AkRect = ak_forest_map(vp);
        let r: AkForestSelection = ak_forest_selection(&app.terrain);
        let tab: USize = app.terrain.forest.tab;
        if r.output != 0 && ak_rect_hit(map,x,y) {
            if wheel == 0 && tab == 3 && ak_rect_hit(AkRect(map.x+11,map.y+30,224,224),x,y) {
                let px: F32 = (cast<F32>(x-map.x-11)/224.0-0.5)*app.terrain.base.span;
                let pz: F32 = (cast<F32>(y-map.y-30)/224.0-0.5)*app.terrain.base.span;
                if !ak_forest_clearing(&mut app.terrain,px,pz) { app.notice = ak_text_copy(utf8_bytes("Clearing needs two free nodes")); }
            }
            return true;
        }
        if !ak_rect_hit(AkRect(vp.x+8,vp.y+71,341,288),x,y) { return false; }
        for row in 3..8 {
            for j in 0..2 {
                let box_: AkRect = ak_forest_box(vp,row,j,2);
                if !ak_rect_hit(box_,x,y) { continue; }
                let v: AkForestControl = ak_forest_step(&app.terrain,r,row,j);
                if v.id == 0 { continue; }
                let mut direction: I32 = wheel;
                if wheel == 0 && x >= box_.x+50 && x < box_.x+73 { direction = -1; }
                if wheel == 0 && x >= box_.x+143 { direction = 1; }
                ak_forest_change(app,v,direction);
                return true;
            }
        }
        if wheel != 0 { return true; }
        app.terrain.forest.pick = false;
        let mixed: Bool = r.output == 0 && ak_rect_hit(ak_forest_box(vp,6,0,1),x,y);
        if mixed || ak_rect_hit(ak_forest_box(vp,0,0,4),x,y) || (r.output == 0 && ak_rect_hit(ak_forest_box(vp,4,0,1),x,y)) {
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            let original: Bool = len(&app.doc.live.scene.world.entities[slot].terrain.nodes) == 0;
            if mixed && len(&app.terrain.nodes) > 160 { app.notice = ak_text_copy(utf8_bytes("A mixed stand needs 32 free nodes")); return true; }
            if !ak_forest_add(&mut app.terrain,original) { app.notice = ak_text_copy(utf8_bytes("Biome needs ten free nodes")); }
            else if mixed {
                let mut kind: USize = 0;
                if x >= vp.x+180 { kind = 3; }
                ak_forest_tree(&mut app.terrain,kind);
            }
            return true;
        }
        if ak_rect_hit(ak_forest_box(vp,9,0,4),x,y) || ak_rect_hit(ak_forest_box(vp,9,1,4),x,y) {
            ak_land_history(&mut app.terrain,ak_rect_hit(ak_forest_box(vp,9,1,4),x,y)); return true;
        }
        if ak_rect_hit(ak_forest_box(vp,9,2,4),x,y) {
            app.terrain.owner = zero<AkEntityId>();
            ak_land_preset(&app.doc,&mut app.terrain); return true;
        }
        if ak_rect_hit(ak_forest_box(vp,9,3,4),x,y) {
            if (r.output != 0 || r.grid != 0) && ak_land_bake(&mut app.doc,&app.terrain,false,false) {
                ak_land_preset(&app.doc,&mut app.terrain);
                app.notice = ak_text_copy(utf8_bytes("Forest applied. Save the scene to keep it."));
            }
            return true;
        }
        if r.output == 0 { return true; }
        for i in 0..6 {
            if ak_rect_hit(ak_forest_box(vp,1,i,6),x,y) { app.terrain.forest.tab = i; return true; }
        }
        for j in 0..2 {
            if ak_rect_hit(ak_forest_box(vp,0,2+j*3,8),x,y) {
                app.terrain.forest.biome = (r.at+r.count+2*j-1)%r.count; app.terrain.forest.species = 0; return true;
            }
            if tab == 1 && ak_rect_hit(ak_forest_box(vp,6,j*3,4),x,y) {
                let options: USize = ak_forest_sources(&app.terrain,0);
                app.terrain.forest.preset = (app.terrain.forest.preset+options-1+2*j)%options; return true;
            }
            if tab != 5 && ak_rect_hit(ak_forest_box(vp,2,j*3,4),x,y) {
                if tab == 1 && r.entries > 0 { app.terrain.forest.species = (r.entry+r.entries+2*j-1)%r.entries; }
                if tab == 4 && r.covers > 0 { app.terrain.forest.cover = (r.layer_at+r.covers+2*j-1)%r.covers; }
                if tab == 3 && r.holes > 0 { app.terrain.forest.hole = (app.terrain.forest.hole+r.holes+2*j-1)%r.holes; }
                return true;
            }
        }
        if ak_rect_hit(ak_forest_box(vp,0,6,8),x,y) {
            app.terrain.nodes[r.output-1].detail = 1.0-app.terrain.nodes[r.output-1].detail;
            ak_land_select_node(&mut app.terrain,r.output); ak_land_preview(&mut app.terrain); return true;
        }
        if ak_rect_hit(ak_forest_box(vp,0,7,8),x,y) { ak_forest_remove(&mut app.terrain,0); return true; }
        if tab == 5 {
            let mut op: USize = 3;
            if r.sway[4] == 0 {
                if ak_rect_hit(ak_forest_box(vp,4,0,1),x,y) { op = 1; }
            } else {
                for j in 0..3 { if ak_rect_hit(ak_forest_box(vp,2,j,3),x,y) { op = (j+1)%3; } }
            }
            if op < 3 && !ak_forest_motion_edit(&mut app.terrain,r,op) {
                app.notice = ak_text_copy(utf8_bytes("Motion needs five linked graph nodes"));
            }
            return true;
        }
        if tab == 4 {
            for j in 0..6 {
                if ak_rect_hit(ak_forest_box(vp,7,j,6),x,y) {
                    if !ak_cover_add(&mut app.terrain,j+1) { app.notice = ak_text_copy(utf8_bytes("A layer needs four free nodes")); }
                    return true;
                }
            }
            if ak_rect_hit(ak_forest_box(vp,8,0,3),x,y) {
                if !ak_cover_add(&mut app.terrain,0) { app.notice = ak_text_copy(utf8_bytes("All layers present or graph full")); }
                return true;
            }
            if ak_rect_hit(ak_forest_box(vp,3,1,2),x,y) { ak_forest_remove(&mut app.terrain,3); return true; }
            if r.niche != 0 && ak_rect_hit(ak_forest_box(vp,8,1,3),x,y) {
                let kind: USize = cast<USize>(app.terrain.nodes[r.floor_id-1].amount);
                ak_cover_defaults(&mut app.terrain,r.floor_id,kind);
                ak_land_select_node(&mut app.terrain,r.floor_id); ak_land_preview(&mut app.terrain); return true;
            }
            if r.custom != 0 && ak_rect_hit(ak_forest_box(vp,8,2,3),x,y) {
                ak_cover_detach(&mut app.terrain,r);
                let layer: USize = ak_forest_selection(&app.terrain).floor_id;
                ak_land_select_node(&mut app.terrain,layer);
                ak_land_preview(&mut app.terrain); return true;
            }
        }
        if (tab == 4 && r.sizes != 0 && ak_rect_hit(ak_forest_box(vp,8,2,3),x,y)) ||
            (tab == 1 && ak_rect_hit(ak_forest_box(vp,7,0,2),x,y)) {
            let id: USize = app.browser.selected;
            if id == 0 || (id >= 8 && (id-8 >= len(&app.manifest.records) || app.manifest.records[id-8].risk || app.manifest.records[id-8].duplicate)) {
                app.notice = ak_text_copy(utf8_bytes("Select a .treegen or a static model in Project"));
            } else {
                let path: Buffer<U8> = ak_browser_path(&app.manifest,id-1);
                ak_forest_asset_drop(app,slice(&path,0,len(&path)));
            }
            return true;
        }
        if tab == 0 && ak_rect_hit(ak_forest_box(vp,7,1,2),x,y) { ak_forest_reset(&mut app.terrain,r); }
        if tab == 1 {
            if ak_rect_hit(ak_forest_box(vp,5,1,2),x,y) && r.entries > 1 {
                if !ak_forest_remove(&mut app.terrain,1) { app.notice = ak_text_copy(utf8_bytes("This list is shared. Unlink it in Graph first.")); }
            }
            if ak_rect_hit(AkRect(vp.x+96,vp.y+244,165,25),x,y) {
                let preset: USize = app.terrain.forest.preset%ak_forest_sources(&app.terrain,0);
                if preset >= 7 {
                    let src: USize = ak_forest_sources(&app.terrain,preset);
                    if !ak_forest_add_source(&mut app.terrain,src) { app.notice = ak_text_copy(utf8_bytes("Species needs one free node")); }
                } else if !ak_forest_tree(&mut app.terrain,preset) { app.notice = ak_text_copy(utf8_bytes("Need 22 free nodes for a tree recipe or 2 for Pine")); }
            }
            if ak_rect_hit(ak_forest_box(vp,7,1,2),x,y) && r.mix != 0 {
                let source: USize = app.terrain.nodes[r.mix-1].a;
                app.terrain.page = 4;
                ak_land_select_node(&mut app.terrain,source); ak_land_preview(&mut app.terrain); ak_land_fit(&mut app.terrain,vp);
                if source != 0 && app.terrain.nodes[source-1].kind == 109 { app.terrain.display = 2; }
            }
        }
        if tab == 2 {
            if r.grid != 0 && ak_rect_hit(ak_forest_box(vp,8,0,2),x,y) {
                let n: U32 = cast<U32>(app.terrain.nodes[r.grid-1].detail);
                app.terrain.nodes[r.grid-1].detail = cast<F32>(wrapping_add(wrapping_mul(n,U32(1664525)),U32(1013904223)) & U32(16777215));
                ak_land_select_node(&mut app.terrain,r.grid); ak_land_preview(&mut app.terrain);
            }
            if ak_rect_hit(ak_forest_box(vp,8,1,2),x,y) { ak_forest_reset(&mut app.terrain,r); }
        }
        if tab == 3 {
            if ak_rect_hit(ak_forest_box(vp,6,0,1),x,y) && r.hole != 0 { ak_forest_remove(&mut app.terrain,2); }
            if ak_rect_hit(ak_forest_box(vp,7,0,2),x,y) {
                app.terrain.forest.pick = true;
                app.notice = ak_text_copy(utf8_bytes("Click terrain to add a clearing. Right-click to cancel."));
            }
            if ak_rect_hit(ak_forest_box(vp,7,1,2),x,y) && !ak_forest_clearing(&mut app.terrain,0.0,0.0) {
                app.notice = ak_text_copy(utf8_bytes("Clearing needs two free nodes"));
            }
        }
        return true;
    }
}
