module ak.editor.texgen_canvas
import ak.editor.chrome
import ak.editor.texgen_browser

native {
    fn ak_tex_name(kind: USize) -> Utf8 {
        let names: Array<Utf8,92> = array<Array<Utf8,92>>(
            "Constant","Gradient","Noise","Cell","Bricks","GlowRect","Blur",
            "NormalFromHeight","Merge","ColorAdjust","Distort","TextureInput","Scalar","Vector2",
            "UVCoordinates","Transform2D","TileAndOffset","Shape","Grid","Stripes","Hexagons",
            "PerlinNoise","RidgedNoise","VoronoiAdvanced","Math","Clamp","RemapRange","Levels",
            "Threshold","Smoothstep","GradientMap","EdgeDetect","HeightBlend","HeightToAO","HeightToCurvature",
            "NormalBlend","MraPack","OneMinus","Grayscale","Posterize","HsvAdjust","ChannelSelect",
            "ChannelCombine","GaussianBlur","DirectionalBlur","Sharpen","DilateErode","Bevel","NormalIntensity",
            "NormalRotate","ChannelSplit","PbrOutput","Subgraph","SciFiPanel","Rivets","Vent",
            "Scratches","Cracks","Leaks","CircuitTraces","EmissiveStrips","AlienGrowth","RandomScatter",
            "PolarCoordinates","MirrorKaleidoscope","Twirl","DirectionalWarp","HighPass","RadialBlur","DistanceTransform",
            "SlopeBlur","ColorBlend","ColorToMask","Curve","GraphInput","GraphOutput","AdvancedTileSampler",
            "RegionAttributes","PaletteRamp16","HistogramRemap","CurlNoise","StochasticTiling","MaterialLayer","NormalVarianceToRoughness",
            "MipContext","GaborNoise","WeatheringFromHeight","SplinePath","GlyphSdf","Erosion","PaintPeel",
            "Crackle");
        return names[kind];
    }

    fn ak_tex_attr(j: USize) -> Utf8 {
        let names: Array<Utf8,68> = array<Array<Utf8,68>>(
            "A red","A green","A blue","A alpha","B red","B green","B blue","B alpha",
            "C red","C green","C blue","C alpha","Offset X","Offset Y","Scale X","Scale Y",
            "Size X","Size Y","Angle","Intensity","Contrast","Brightness","Saturation","Gamma",
            "Threshold","Smoothness","Radius","Blend","","","","","Blend mode","Wrap","Octaves","Seed offset",
            "Invert","Absolute","2nd distance","","Value A","Value B","Value C","Value D","Math","Shape",
            "Voronoi","Normal blend","Vector X","Vector Y","Vector Z","Vector W","Channel","Morphology",
            "Edge","","","","","","","","","","Items","Positions","Bins","Flags");
        if j >= 68 { return "Data"; }
        return names[j];
    }

    fn ak_tex_tab(layout: AkWorkspace) -> AkRect {
        let b: AkRect = layout.controls[53];
        if b.w > 0 && b.x+b.w+163 <= layout.viewport.x+layout.viewport.w { return AkRect(b.x+b.w+2,65,78,27); }
        if b.w > 0 && b.x+b.w+144 <= layout.viewport.x+layout.viewport.w { return AkRect(b.x+b.w+2,65,60,27); }
        return zero<AkRect>();
    }

    fn ak_studio_tab(layout: AkWorkspace) -> AkRect {
        let t: AkRect = ak_tex_tab(layout);
        let mut end: I32 = layout.viewport.x+layout.viewport.w-84;
        if layout.controls[44].w > 0 { end = layout.controls[44].x; }
        if t.w > 0 && t.x+t.w+78 <= end { return AkRect(t.x+t.w+2,t.y,76,t.h); }
        return zero<AkRect>();
    }

    fn ak_tex_row(v: AkRect, i: USize, n: USize, y: I32) -> AkRect {
        let w: I32 = (v.w-12)/cast<I32>(n);
        return AkRect(v.x+6+cast<I32>(i)*w,v.y+y,w-2,25);
    }

    fn ak_tex_link_name(t: &AkTexGen, pin: USize) -> Utf8 {
        let kind: USize = t.graph.nodes[t.selected].kind;
        let inputs: Array<Utf8,13> = array<Array<Utf8,13>>("Mask","Base color","Base height","Base normal",
            "Base rough","Base metal","Base AO","Top color","Top height","Top normal","Top rough","Top metal","Top AO");
        let pbr: Array<Utf8,8> = array<Array<Utf8,8>>("Albedo","Height","Normal","Roughness","Metallic","Emission","Mask","AO");
        if kind == 82 { return inputs[pin]; }
        if kind == 51 { return pbr[pin]; }
        if pin == 0 { return "Input A"; }
        if pin == 1 { return "Input B"; }
        return "Mask";
    }

    fn ak_tex_side(v: AkRect) -> I32 { return ak_desk_clamp(v.w/4,170,230); }

    fn ak_tex_count(t: &AkTexGen) -> USize {
        if t.tab == 2 || (t.tab != 0 && len(&t.query) != 0) { return len(&t.matches); }
        if t.tab == 1 { return 92; }
        return len(&t.graph.nodes);
    }

    fn ak_tex_attr_index(j: USize) -> USize {
        if j < 28 { return j; }
        if j < 35 { return j+4; }
        if j < 50 { return j+5; }
        return j+14;
    }

    // Put the controls used most often by this operation first, retaining every field.
    fn ak_tex_field_index(k: USize, row: USize) -> USize {
        if row >= 54 { return ak_tex_attr_index(row); }
        let mut first: Array<USize,6> = array<Array<USize,6>>(0,1,2,3,4,5);
        if k == 2 || k == 3 || (k >= 17 && k <= 23) || (k >= 53 && k <= 62) || k == 80 || k == 85 || k == 91 {
            first = array<Array<USize,6>>(14,15,34,35,19,24);
        } else if k == 6 || k == 7 || k == 31 || k == 33 || k == 34 || (k >= 43 && k <= 49) || (k >= 67 && k <= 70) || k == 89 {
            first = array<Array<USize,6>>(26,19,18,27,33,25);
        } else if k == 9 || k == 27 || k == 40 {
            first = array<Array<USize,6>>(20,21,22,23,19,27);
        } else if k == 8 || k == 32 || k == 71 || k == 82 {
            first = array<Array<USize,6>>(27,32,24,25,19,20);
        } else if k == 11 || k == 15 || k == 16 || (k >= 63 && k <= 66) {
            first = array<Array<USize,6>>(12,13,14,15,18,33);
        } else if k == 28 || k == 29 || k == 72 {
            first = array<Array<USize,6>>(24,25,36,19,20,27);
        } else if k == 24 || k == 25 || k == 26 {
            first = array<Array<USize,6>>(44,40,41,42,43,27);
        } else { return ak_tex_attr_index(row); }
        if row < 6 { return first[row]; }
        let mut pos: USize = 6;
        for i in 0..54 {
            let j: USize = ak_tex_attr_index(i);
            let mut used: Bool = false;
            for k_ in 0..6 { if first[k_] == j { used = true; break; } }
            if used { continue; }
            if pos == row { return j; }
            pos = pos+1;
        }
        return ak_tex_attr_index(row);
    }

    fn ak_tex_preview(c: &mut AkCanvas, t: &AkTexGen, r: AkRect) -> Unit {
        let s: USize = cast<USize>(r.w);
        if t.width == 0 || len(&t.image) != t.width*t.width { return; }
        let mut scale: USize = t.width;
        if t.tiled { scale = scale*2; }
        let pitch: USize = c.frame.width;
        for y in 0..s {
            let at: USize = (y+cast<USize>(r.y))*pitch+cast<USize>(r.x);
            let line: USize = (t.width-1-(y*scale/s)%t.width)*t.width;
            for x in 0..s {
                let p: U32 = t.image[line+(x*scale/s)%t.width];
                c.frame.pixels[at+x] = U32(0xff000000)|((p&255)<<16)|(p&0xff00)|((p>>16)&255);
            }
        }
    }

    fn ak_tex_search(t: &mut AkTexGen, key: U64) -> Bool {
        if t.tab != 1 { return false; }
        let count: USize = len(&t.query);
        if key == 0x1ff08 {
            if count > 0 { resize(&mut t.query,count-1); }
        } else if key == 0x1ff1b && count > 0 { resize(&mut t.query,0); }
        else if key >= 32 && key <= 126 {
            if count < 48 { push(&mut t.query,cast<U8>(key)); }
        } else { return false; }
        resize(&mut t.matches,0); t.scroll = 0;
        if len(&t.query) == 0 { return true; }
        let size: USize = 92;
        let q: Slice<U8> = slice(&t.query,0,len(&t.query));
        for i in 0..size {
            if ak_text_contains(utf8_bytes(ak_tex_name(i)),q) { push(&mut t.matches,i); }
        }
        return true;
    }

    fn ak_tex_board(v: AkRect) -> AkRect {
        let side: I32 = ak_tex_side(v);
        return AkRect(v.x+side+6,v.y+99,v.w-2*side-12,v.h-195);
    }

    fn ak_tex_tile(t: &AkTexGen, board: AkRect, i: USize) -> AkRect {
        let n: &AkTexNode = &t.graph.nodes[i];
        let mut x: I32 = cast<I32>(i%4)*170;
        let mut y: I32 = cast<I32>(i/4)*112;
        if n.p[31] > 0.0 { x = cast<I32>(floor(n.p[29])); y = cast<I32>(floor(n.p[30])); }
        let scale: I32 = 100+t.zoom;
        return AkRect(board.x+10+t.pan_x+x*scale/100,board.y+8+t.pan_y+y*scale/100,ak_desk_clamp(134*scale/100,2,228),ak_desk_clamp(77*scale/100,2,131));
    }

    fn ak_tex_socket(r: AkRect, index: USize, count: USize) -> I32 {
        return r.y+r.h/3+(2*cast<I32>(index)+1)*(r.h-r.h/3)/(2*cast<I32>(count));
    }

    fn ak_tex_draw_graph(c: &mut AkCanvas, t: &AkTexGen, v: AkRect) -> Unit {
        let b: AkRect = ak_tex_board(v);
        let x1: I32 = b.x+b.w; let y1: I32 = b.y+b.h;
        ak_rect(&mut c.frame,b,0xff121821);
        for i in 0..cast<USize>(b.w/24) {
            ak_rect(&mut c.frame,AkRect(b.x+(t.pan_x%24+24)%24+cast<I32>(i)*24,b.y,1,b.h),0xff1d2531);
        }
        for j in 0..cast<USize>(b.h/24) {
            ak_rect(&mut c.frame,AkRect(b.x,b.y+(t.pan_y%24+24)%24+24*cast<I32>(j),b.w,1),0xff1d2531);
        }
        for i in 0..len(&t.graph.nodes) {
            let r: AkRect = ak_tex_tile(t,b,i);
            let n: &AkTexNode = &t.graph.nodes[i];
            let pins: USize = ak_tex_pins(n.kind);
            for j in 0..pins {
                let link: USize = n.pins[j];
                if link == 0 { continue; }
                let id: USize = (link-1)/8;
                let src: AkRect = ak_tex_tile(t,b,id);
                let sy: I32 = ak_tex_socket(src,(link-1)%8,ak_tex_ports(t.graph.nodes[id].kind));
                let ty: I32 = ak_tex_socket(r,j,pins);
                if (src.x+src.w < b.x && r.x < b.x) || (src.x+src.w >= x1 && r.x >= x1) ||
                    (sy < b.y && ty < b.y) || (sy >= y1 && ty >= y1) { continue; }
                let mut color: U32 = 0xff547885;
                if t.selected == i || t.selected == id { color = 0xff71dfce; }
                ak_graph_link(&mut c.frame,ak_desk_clamp(src.x+src.w,b.x,x1-1),ak_desk_clamp(sy,b.y,y1-2),
                    ak_desk_clamp(r.x,b.x,x1-1),ak_desk_clamp(ty,b.y,y1-2),color);
            }
        }
        for i in 0..len(&t.graph.nodes) {
            let r: AkRect = ak_tex_tile(t,b,i);
            if r.x < b.x || r.y < b.y || r.x+r.w > x1 || r.y+r.h > y1 { continue; }
            let k: USize = t.graph.nodes[i].kind;
            let pins: USize = ak_tex_pins(k); let ports: USize = ak_tex_ports(k);
            let mut color: U32 = 0xff384759;
            if t.selected == i { color = 0xff326eac; }
            ak_rect(&mut c.frame,r,color);
            if r.h < 38 {
                if r.w > 40 { ak_ink_center(c,r,utf8_bytes(ak_tex_name(k)),11,0xffdbecff); }
                continue;
            }
            ak_rect(&mut c.frame,AkRect(r.x+1,r.y+r.h/3,r.w-2,r.h-r.h/3-1),0xff25303e);
            ak_ink_center(c,AkRect(r.x+3,r.y,r.w-6,r.h/3),utf8_bytes(ak_tex_name(k)),12,0xffebeff6);
            let mut id: Buffer<U8> = ak_text_copy(utf8_bytes("#"));
            ak_text_unsigned(&mut id,cast<U64>(i+1));
            if k == 11 {
                let key: USize = t.graph.nodes[i].source;
                if key != 0 && key <= len(&t.images) {
                    ak_text_append(&mut id,utf8_bytes("  "));
                    ak_text_unsigned(&mut id,cast<U64>(t.images[key-1].width)); push(&mut id,U8(120));
                    ak_text_unsigned(&mut id,cast<U64>(t.images[key-1].height));
                } else { ak_text_append(&mut id,utf8_bytes("  + Image")); }
            }
            let top: I32 = r.y+r.h/3;
            let size: I32 = r.h-r.h/3-6;
            if t.thumb_channel != 0 && len(&t.thumbs) >= (i+1)*2304 {
                for py in 0..cast<USize>(size) {
                    for px in 0..cast<USize>(size) {
                        let at: USize = i*2304+(47-py*48/cast<USize>(size))*48+px*48/cast<USize>(size);
                        let rgb: U32 = t.thumbs[at];
                        ak_pixel(&mut c.frame,r.x+12+cast<I32>(px),top+3+cast<I32>(py),U32(0xff000000)|((rgb&255)<<16)|(rgb&65280)|((rgb>>16)&255));
                    }
                }
                ak_ink_center(c,AkRect(r.x+14+size,top,r.w-25-size,r.h-r.h/3),slice(&id,0,len(&id)),11,0xffb3c5d8);
            } else { ak_ink_center(c,AkRect(r.x+11,top,r.w-22,r.h-r.h/3),slice(&id,0,len(&id)),13,0xffb3c5d8); }
            for j in 0..pins {
                let mut ink: U32 = 0xff8193a6;
                if t.graph.nodes[i].pins[j] != 0 { ink = 0xff71dfce; }
                ak_rect(&mut c.frame,AkRect(r.x+1,ak_tex_socket(r,j,pins)-2,7,5),ink);
            }
            for j in 0..ports {
                let mut ink: U32 = 0xff71dfce;
                if t.wire == 1+i*8+j || t.graph.outputs[t.channel] == 1+i*8+j { ink = 0xffffc071; }
                ak_rect(&mut c.frame,AkRect(r.x+r.w-8,ak_tex_socket(r,j,ports)-2,7,5),ink);
            }
        }
    }

    fn ak_tex_board_pointer(t: &mut AkTexGen, v: AkRect, x: I32, y: I32, type_: U64, button: U64) -> Bool {
        let board: AkRect = ak_tex_board(v);
        if t.grip != 0 {
            let dx: I32 = ak_desk_clamp(x,0,65535)-t.mouse_x;
            let dy: I32 = ak_desk_clamp(y,0,65535)-t.mouse_y;
            if t.grip == 300 {
                t.old_x = x; t.old_y = y;
                if type_ == 3 { t.grip = 0; }
                return true;
            }
            if t.grip == 1 {
                t.pan_x = ak_desk_clamp(t.old_x+dx,-32768,32768);
                t.pan_y = ak_desk_clamp(t.old_y+dy,-32768,32768);
            } else if t.grip-2 < len(&t.graph.nodes) && (dx != 0 || dy != 0 || type_ == 3) {
                t.graph.nodes[t.grip-2].p[29] = cast<F32>(ak_desk_clamp((t.old_x+dx)*100/(100+t.zoom),-16000,16000));
                t.graph.nodes[t.grip-2].p[30] = cast<F32>(ak_desk_clamp((t.old_y+dy)*100/(100+t.zoom),-16000,16000));
                t.graph.nodes[t.grip-2].p[31] = 1.0;
                if type_ == 3 && (dx != 0 || dy != 0) { ak_tex_changed(t); }
            }
            if type_ == 3 { t.grip = 0; }
            return true;
        }
        if type_ == 8 {
            let old: I32 = t.zoom;
            if button == 1 { t.zoom = ak_desk_clamp(old+10,-99,70); }
            else { t.zoom = ak_desk_clamp(old-10,-99,70); }
            t.pan_x = ak_desk_clamp(t.pan_x+(x-board.x-10-t.pan_x)*(old-t.zoom)/(100+old),-32768,32768);
            t.pan_y = ak_desk_clamp(t.pan_y+(y-board.y-8-t.pan_y)*(old-t.zoom)/(100+old),-32768,32768);
            return true;
        }
        if type_ != 2 { return true; }
        t.mouse_x = x; t.mouse_y = y;
        for at in 0..len(&t.graph.nodes) {
            let i: USize = len(&t.graph.nodes)-1-at;
            let r: AkRect = ak_tex_tile(&*t,board,i);
            if r.x < board.x || r.y < board.y || r.x+r.w > board.x+board.w || r.y+r.h > board.y+board.h ||
                !ak_rect_hit(r,x,y) { continue; }
            let k: USize = t.graph.nodes[i].kind;
            let link: USize = t.wire; t.wire = 0;
            ak_tex_pick(t,i);
            t.scroll = i-i%7;
            if r.h < 38 {
                t.zoom = 0;
                let origin: AkRect = ak_tex_tile(&*t,board,i);
                t.pan_x = t.pan_x+board.x+board.w/2-67-origin.x;
                t.pan_y = t.pan_y+board.y+board.h/2-38-origin.y;
                return true;
            }
            let rel: I32 = ak_desk_clamp(y-r.y-r.h/3,0,r.h-r.h/3-1);
            if x >= r.x+r.w-16 {
                t.port = cast<USize>(rel)*ak_tex_ports(k)/cast<USize>(r.h-r.h/3);
                t.wire = 1+i*8+t.port;
                if button == 1 { t.grip = 300; t.old_x = x; t.old_y = y; }
                if t.preview_node { t.width = 0; }
            } else if x < r.x+16 || link != 0 {
                t.pin = cast<USize>(rel)*ak_tex_pins(k)/cast<USize>(r.h-r.h/3);
                if button == 3 { return ak_tex_connect(t,0); }
                if link != 0 { return ak_tex_connect(t,link); }
            } else if button == 1 {
                t.grip = i+2; t.old_x = r.x-board.x-10-t.pan_x; t.old_y = r.y-board.y-8-t.pan_y;
            }
            return true;
        }
        t.wire = 0; t.grip = 1; t.old_x = t.pan_x; t.old_y = t.pan_y;
        return true;
    }

    fn ak_tex_paint(c: &mut AkCanvas, t: &AkTexGen, v: AkRect, mesh: Bool, layer: USize) -> Unit {
        let tools: Array<Utf8,10> = array<Array<Utf8,10>>("Open","Save","Bake TGA","Image","+ Graph","Undo","Redo","Tiling",ak_paint_tex_label(layer),"Close");
        for i in 0..10 {
            ak_ui_button(c,ak_tex_row(v,i,10,5),tools[i],(i == 7 && t.tiled) || i == 8,
                (i != 8 || mesh) && (i != 5 || t.cursor > 1) && (i != 6 || t.cursor < len(&t.history)));
        }
        let names: Array<Utf8,9> = array<Array<Utf8,9>>("Albedo","Height","Normal","Roughness","Metallic","Emission","Mask","MRA","AO");
        for i in 0..9 {
            ak_ui_button(c,ak_tex_row(v,i,9,34),names[i],!t.preview_node && i == t.channel,
                t.graph.outputs[i] != 0 || i == 7 || (i == 2 && t.graph.outputs[1] != 0));
        }
        let side: I32 = ak_tex_side(v);
        let x: I32 = v.x+v.w-side;
        let y: I32 = v.y+65;
        let tabs: Array<Utf8,3> = array<Array<Utf8,3>>("Graph","+ Add","Library");
        ak_rect(&mut c.frame,AkRect(v.x,y,side,v.h-65),0xff202630);
        ak_rect(&mut c.frame,AkRect(x,y,side,v.h-65),0xff202630);
        for i in 0..3 {
            ak_ui_button(c,AkRect(v.x+3+cast<I32>(i)*(side/3),y+3,side/3-4,25),tabs[i],t.tab == i,true);
        }
        let count: USize = ak_tex_count(t);
        let rows: USize = cast<USize>((v.h-135)/26);
        for i in 0..rows {
            let mut j: USize = t.scroll+i;
            if j >= count { break; }
            if t.tab != 0 && len(&t.query) > 0 { j = t.matches[j]; }
            let r: AkRect = AkRect(v.x+5,y+33+cast<I32>(i)*26,side-10,24);
            let active: Bool = t.tab == 0 && j == t.selected;
            let mut bg: U32 = 0xff29313d;
            if active { bg = 0xff285992; }
            if t.tab == 0 && t.wire != 0 && (t.wire-1)/8 == j { bg = 0xff276355; }
            ak_rect(&mut c.frame,r,bg);
            let mut label: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut label,cast<U64>(j+1)); ak_text_append(&mut label,utf8_bytes("  "));
            let mut k: USize = j;
            if t.tab == 0 { k = t.graph.nodes[j].kind; }
            ak_text_append(&mut label,utf8_bytes(ak_tex_name(k)));
            ak_ui_text(c,AkRect(r.x+5,r.y,r.w-24,r.h),slice(&label,0,len(&label)),13,0xffe6edf6);
            if t.tab == 0 {
                let mut color: U32 = 0xff72cebf;
                if t.graph.outputs[t.channel] == 1+j*8+t.port { color = 0xffffc071; }
                ak_rect(&mut c.frame,AkRect(r.x+r.w-14,r.y+8,8,8),color);
            }
        }
        ak_ui_button(c,AkRect(v.x+5,v.y+v.h-31,side/2-7,25),"Previous",false,t.scroll != 0);
        ak_ui_button(c,AkRect(v.x+side/2+2,v.y+v.h-31,side/2-7,25),"Next",false,t.scroll+rows<count);
        let n: &AkTexNode = &t.graph.nodes[t.selected];
        let mut title: Buffer<U8> = ak_text_copy(utf8_bytes(ak_tex_name(n.kind)));
        ak_text_append(&mut title,utf8_bytes("  #")); ak_text_unsigned(&mut title,cast<U64>(t.selected+1));
        ak_ui_text(c,AkRect(x+8,y+3,side-15,25),slice(&title,0,len(&title)),14,0xff92d8ff);
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(ak_tex_link_name(t,t.pin)));
        ak_text_append(&mut line,utf8_bytes("   <   "));
        let link: USize = n.pins[t.pin];
        if link == 0 { ak_text_append(&mut line,utf8_bytes("None")); }
        else { ak_text_unsigned(&mut line,cast<U64>((link-1)/8+1)); }
        ak_rect(&mut c.frame,AkRect(x+4,y+32,side-8,25),0xff344254);
        ak_ui_text(c,AkRect(x+9,y+32,side-16,25),slice(&line,0,len(&line)),14,0xffeaf3ff);
        if link > 0 && t.tab == 0 && (link-1)/8 >= t.scroll && (link-1)/8 < t.scroll+rows {
            let ay: I32 = y+45+26*cast<I32>((link-1)/8-t.scroll);
            ak_graph_link(&mut c.frame,v.x+side-15,ay,v.x+side+10,ay,0xff70decc);
        }
        let mut port: Buffer<U8> = ak_text_copy(utf8_bytes("Output "));
        ak_text_unsigned(&mut port,cast<U64>(t.port+1));
        ak_rect(&mut c.frame,AkRect(x+4,y+61,side/2-5,25),0xff344254);
        ak_ui_text(c,AkRect(x+9,y+61,side/2-9,25),slice(&port,0,len(&port)),13,0xffe7f2ff);
        ak_ui_button(c,AkRect(x+side/2+2,y+61,side/2-6,25),"Assign",true,true);
        let fields: USize = cast<USize>((v.h-195)/25);
        for i in 0..fields {
            let j: USize = ak_tex_field_index(n.kind,t.offset+i);
            if j >= 68+n.count { break; }
            let r: AkRect = AkRect(x+6,y+93+cast<I32>(i)*25,side-12,23);
            let mut key: Buffer<U8> = ak_text_copy(utf8_bytes(ak_tex_attr(j)));
            if j >= 68 { push(&mut key,U8(32)); ak_text_unsigned(&mut key,cast<U64>(j-67)); }
            ak_ui_text(c,AkRect(r.x,r.y,r.w/2,r.h),slice(&key,0,len(&key)),13,0xffc7d5e4);
            let value: Buffer<U8> = ak_property_decimal(cast<F64>(n.p[j]),true);
            let field_: AkRect = AkRect(r.x+r.w/2,r.y,r.w/2,r.h);
            let mut col: U32 = 0xff121923;
            if j+1 == t.drag { col = 0xff305585; }
            if t.editing == j+1 {
                col = 0xff254979;
                if t.invalid { col = 0xff8a3439; }
                ak_rect(&mut c.frame,field_,col);
                let mut input_text: Buffer<U8> = ak_text_copy(slice(&t.typed,0,len(&t.typed)));
                if !t.replace { push(&mut input_text,U8(124)); }
                ak_ui_text(c,AkRect(field_.x+5,r.y,field_.w-6,r.h),slice(&input_text,0,len(&input_text)),13,0xffeffaff);
                continue;
            }
            ak_rect(&mut c.frame,field_,col);
            ak_ui_text(c,AkRect(field_.x+5,r.y,field_.w-6,r.h),slice(&value,0,len(&value)),13,0xff9adadb);
        }
        ak_ui_button(c,AkRect(x+5,v.y+v.h-31,side/2-7,25),"Up",false,t.offset != 0);
        ak_ui_button(c,AkRect(x+side/2+2,v.y+v.h-31,side/2-7,25),"Down",false,t.offset+fields<54+n.count);
        let cx: I32 = v.x+side+14;
        let w: I32 = v.w-2*side-28;
        ak_ui_button(c,AkRect(cx,y+3,80,26),"Nodes",t.board,true);
        if t.board && w >= 278 {
            ak_ui_button(c,AkRect(cx+83,y+3,68,26),"+ Node",false,len(&t.graph.nodes)<256);
            ak_ui_button(c,AkRect(cx+154,y+3,44,26),"Fit",false,true);
            ak_ui_button(c,AkRect(cx+201,y+3,w-201,26),"Arrange",false,true);
        } else if t.tab != 0 {
            let mut query: Buffer<U8> = ak_text_copy(utf8_bytes("Type to filter"));
            if len(&t.query) > 0 { query = ak_text_copy(slice(&t.query,0,len(&t.query))); }
            ak_ink_center(c,AkRect(cx+83,y+3,w-83,28),slice(&query,0,len(&query)),13,0xff85c4ff);
        } else if t.index != 0 && t.index <= len(&t.entries) {
            let e: AkTexEntry = t.entries[t.index-1];
            ak_ink_center(c,AkRect(cx+83,y+3,w-83,28),slice(&t.catalog,e.start,e.name),15,0xffeff6ff);
        } else { ak_ink_center(c,AkRect(cx+83,y+3,w-83,28),utf8_bytes("TEXGEN   /   Custom recipe"),14,0xffeff6ff); }
        let size: I32 = ak_desk_clamp(w,1,v.h-203);
        let preview: AkRect = AkRect(cx+(w-size)/2,y+39+(v.h-203-size)/2,size,size);
        if t.board { ak_tex_draw_graph(c,t,v); }
        else if t.width > 1 { ak_tex_preview(c,t,preview); }
        else if t.width == 0 && t.index != 0 && !t.preview_node && t.channel == 0 && len(&t.browser.bank) != 0 {
            ak_tex_photo(c,t,t.index-1,preview,0);
            ak_rect(&mut c.frame,AkRect(preview.x,preview.y+preview.h-23,preview.w,23),0xff243347);
            ak_ink_center(c,AkRect(preview.x,preview.y+preview.h-23,preview.w,23),utf8_bytes("Rendering full preview..."),13,0xffa4d5ff);
        } else if t.width == 0 && t.drag == 0 {
            ak_ink_center(c,preview,utf8_bytes("Preparing preview..."),14,0xff81bce6);
        } else if t.width == 1 && (t.preview_node || t.graph.outputs[t.channel] != 0 || t.channel == 7 ||
            (t.channel == 2 && t.graph.outputs[1] != 0)) {
            ak_ink_center(c,preview,utf8_bytes("Preview failed. Reopen to retry."),14,0xffdaa56d);
        } else { ak_ink_center(c,preview,utf8_bytes("No preview for this output"),14,0xffdaa56d); }
        let mut resolution: Buffer<U8> = ak_text_copy(utf8_bytes("Bake   "));
        ak_text_unsigned(&mut resolution,cast<U64>(t.size));
        ak_rect(&mut c.frame,AkRect(cx,v.y+v.h-87,w/2-3,26),0xff343b46);
        ak_ink_center(c,AkRect(cx,v.y+v.h-87,w/2-3,26),slice(&resolution,0,len(&resolution)),14,0xffecf1fa);
        ak_ui_button(c,AkRect(cx+w/2,v.y+v.h-87,w/2,26),"Node preview",t.preview_node,true);
        if t.editing != 0 || t.drag != 0 {
            let mut hint: Utf8 = "Enter   Apply     Esc   Cancel";
            if t.editing == 0 { hint = "Shift   Fine     Esc   Cancel"; }
            else if t.invalid { hint = "Invalid number or outside range"; }
            ak_ink_center(c,AkRect(cx,v.y+v.h-59,w,25),utf8_bytes(hint),13,0xfffbc47a);
            ak_ink_center(c,AkRect(cx,v.y+v.h-35,w,25),utf8_bytes("Click to type    /    RMB resets"),13,0xffa4b7ce);
        } else if t.board && t.wire == 0 {
            let mut hint: Utf8 = "RMB   Add or insert on wire";
            if t.zoom >= -50 && t.grip == 0 {
                if t.thumb_channel == 0 { hint = "Preparing node previews..."; }
                else if len(&t.thumbs) == 0 { hint = "Previews failed. Reopen to retry."; }
            }
            ak_ink_center(c,AkRect(cx,v.y+v.h-59,w,25),utf8_bytes(hint),13,0xff81bce6);
            ak_ink_center(c,AkRect(cx,v.y+v.h-35,w,25),utf8_bytes("Home  Fit    F  Focus    M  Map    Ctrl+L  Arrange"),13,0xffa4b7ce);
        } else if t.wire == 0 {
            ak_ink_center(c,AkRect(cx,v.y+v.h-59,w,25),utf8_bytes("Click an output dot, then a target node"),13,0xff81bce6);
            ak_ink_center(c,AkRect(cx,v.y+v.h-35,w,25),utf8_bytes("Click input to cycle   /   RMB to unlink"),13,0xffa4b7ce);
        } else {
            ak_ink_center(c,AkRect(cx,v.y+v.h-51,w,25),utf8_bytes("Drop on input or empty space"),14,0xff77e4b5);
        }
    }

    fn ak_tex_draw(c: &mut AkCanvas, app: &mut AkEditor, v: AkRect, target: &mut AkViewport) -> Unit {
        ak_rect(&mut c.frame,v,0xff141922);
        if v.w < 630 || v.h < 340 { ak_ink_center(c,v,utf8_bytes("Enlarge the viewport for TEXGEN"),14,0xffb7ccdc); return; }
        if len(&app.tex.graph.nodes) == 0 { ak_tex_begin(&mut app.tex); }
        if app.tex.tab == 2 {
            if len(&app.tex.browser.path) == 0 {
                let mut path: Buffer<U8> = ak_desk_layout_path(&app.project,&app.doc);
                ak_text_append(&mut path,utf8_bytes(".texgen"));
                app.tex.browser.path = move path;
            }
            if app.tex.browser.state == 0 { ak_tex_bank_start(&mut target.tex_assets,&mut app.tex); }
            if len(&target.tex_jobs) == 0 {
                app.tex.browser.request = ak_tex_requested(&app.tex,v);
                if ak_tex_preview_needed(&mut app.tex) { ak_tex_schedule(&mut target.tex_jobs,&mut app.tex); }
            }
            let layer: USize = ak_paint_tex_target(&*app);
            let can_apply: Bool = layer != 0 || ak_mat_visible(&*app);
            ak_tex_browser_draw(c,&mut app.tex,v,can_apply,layer);
            return;
        }
        if ak_tex_preview_needed(&mut app.tex) {
            if target.background { ak_tex_schedule(&mut target.tex_jobs,&mut app.tex); }
            else { ak_tex_preview_build(&mut app.tex); }
        }
        let layer: USize = ak_paint_tex_target(&*app);
        ak_tex_paint(c,&app.tex,v,layer != 0 || ak_mat_visible(&*app),layer);
    }

    fn ak_tex_page(index: USize, step: USize, n: USize, up: Bool) -> USize {
        if up { if index < step { return 0; } return index-step; }
        if index+step >= n { return index; }
        return index+step;
    }

    fn ak_tex_pick(t: &mut AkTexGen, id: USize) -> Bool {
        if id >= len(&t.graph.nodes) { return false; }
        if t.selected != id { t.selected = id; t.port = 0; t.offset = 0; }
        if t.pin >= ak_tex_pins(t.graph.nodes[id].kind) { t.pin = 0; }
        if t.wire != 0 { let link: USize = t.wire; return ak_tex_connect(t,link); }
        if t.preview_node { t.width = 0; }
        return true;
    }

    fn ak_tex_discrete(j: USize) -> Bool {
        return (j >= 32 && j <= 38 && j != 35) || (j >= 44 && j <= 47) || (j >= 52 && j <= 54) || (j >= 64 && j < 68);
    }

    fn ak_tex_limit_field(k: USize, j: USize, value: F32) -> F32 {
        if j <= 11 || j == 27 { return ak_tex_limit(value,0.0,1.0); }
        if j == 23 || j == 25 { return ak_tex_limit(value,0.001,32.0); }
        if j == 26 { return ak_tex_limit(value,0.0,32.0); }
        if ak_tex_discrete(j) {
            let mut hi: F32 = 64.0;
            if j >= 36 && j <= 38 { hi = 1.0; }
            if j == 64 && (k == 78 || k == 79) { hi = 16.0; }
            return floor(ak_tex_limit(value+0.5,0.0,hi));
        }
        if j >= 68 { return ak_tex_limit(value,-65536.0,65536.0); }
        return ak_tex_limit(value,-16777216.0,16777216.0);
    }

    fn ak_tex_write_value(t: &mut AkTexGen, j: USize, v: F32) -> Unit {
        let n: &mut AkTexNode = &mut t.graph.nodes[t.selected];
        n.p[j] = v;
        if j == 64 && (n.kind == 87 || n.kind == 88) {
            let mut stride: USize = 4;
            if n.kind == 88 { stride = 7; }
            let count: USize = cast<USize>(floor(ak_tex_limit(v,0.0,64.0)))*stride;
            if count > n.count { n.count = count; }
        }
    }

    fn ak_tex_cancel_value(t: &mut AkTexGen) -> Unit {
        if t.drag != 0 && t.selected < len(&t.graph.nodes) {
            t.graph.nodes[t.selected].p[t.drag-1] = t.value;
            t.graph.nodes[t.selected].count = t.before_count;
        }
        t.drag = 0; t.editing = 0; t.invalid = false;
    }

    fn ak_tex_accept_value(t: &mut AkTexGen) -> Bool {
        if t.editing == 0 || t.selected >= len(&t.graph.nodes) { return false; }
        if t.replace { t.editing = 0; return true; }
        let j: USize = t.editing-1;
        let mut number: F64 = 0.0;
        t.invalid = true;
        if !ak_number_parse(&mut t.typed,&mut number) || abs(number) > 16777216.0 { return false; }
        let v: F32 = cast<F32>(number);
        if ak_tex_limit_field(t.graph.nodes[t.selected].kind,j,v) != v { return false; }
        t.invalid = false; t.editing = 0;
        if t.graph.nodes[t.selected].p[j] != v { ak_tex_write_value(t,j,v); ak_tex_changed(t); }
        return true;
    }

    fn ak_tex_number_key(t: &mut AkTexGen, event: &Array<U64,4>) -> Bool {
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) { ak_tex_cancel_value(t); return false; }
        if event[0] != 10 || (t.drag == 0 && t.editing == 0) { return false; }
        let key: U64 = event[1];
        if key == 0x1ff1b { ak_tex_cancel_value(t); return true; }
        if t.drag != 0 { return true; }
        if key == 0x1ff0d { ak_tex_accept_value(t); return true; }
        let erase: Bool = key == 0x1ff08 || key == 0x1ffff;
        if !erase && !((key >= 48 && key <= 57) || key == 43 || key == 44 || key == 45 || key == 46 || key == 101) { return true; }
        if t.replace { resize(&mut t.typed,0); t.replace = false; }
        t.invalid = false;
        let count: USize = len(&t.typed);
        if erase { if count > 0 { resize(&mut t.typed,count-1); } }
        else if count < 24 { push(&mut t.typed,cast<U8>(key)); }
        return true;
    }

    fn ak_tex_drag(t: &mut AkTexGen, x: I32, release: Bool, fine: Bool) -> Unit {
        if t.drag == 0 || t.selected >= len(&t.graph.nodes) { return; }
        let j: USize = t.drag-1;
        let dx: F32 = cast<F32>(x-t.origin);
        let mut step: F32 = 0.01;
        if j == 14 || j == 15 || j == 26 { step = 0.1; }
        if j == 18 || j == 35 { step = 1.0; }
        if ak_tex_discrete(j) { step = 0.125; }
        if fine { step = step*0.1; }
        let mut v: F32 = ak_tex_limit_field(t.graph.nodes[t.selected].kind,j,t.value+dx*step);
        if dx == 0.0 { v = t.value; }
        t.graph.nodes[t.selected].count = t.before_count;
        ak_tex_write_value(t,j,v);
        if release {
            t.drag = 0;
            if v != t.value { ak_tex_changed(t); }
            else if dx == 0.0 {
                t.editing = j+1; t.invalid = false; t.replace = true;
                t.typed = ak_property_decimal(cast<F64>(v),true);
            }
        }
    }

    fn ak_tex_pointer(app: &mut AkEditor, v: AkRect, x: I32, y: I32, type_: U64, button: U64) -> Bool {
        if app.tex.tab == 2 { return ak_tex_browser_pointer(app,v,x,y,type_,button); }
        if app.tex.grip != 0 {
            return ak_tex_board_pointer(&mut app.tex,v,x,y,type_,button);
        }
        if app.tex.drag != 0 {
            if type_ == 4 || type_ == 3 { ak_tex_drag(&mut app.tex,x,type_ == 3,(ak_input_modifiers(&app.input)&2)!=0); }
            return true;
        }
        if v.w < 630 || v.h < 340 || (type_ != 2 && type_ != 8) { return false; }
        let side: I32 = ak_tex_side(v);
        let px: I32 = x-v.x; let py: I32 = y-v.y;
        let right: Bool = px >= v.w-side;
        let rows: USize = cast<USize>((v.h-135)/26);
        let fields: USize = cast<USize>((v.h-195)/25);
        let mut ok: Bool = true;
        if type_ == 2 && px >= side+14 && px < side+94 && py >= 68 && py < 94 {
            app.tex.board = !app.tex.board; app.tex.wire = 0;
        } else if app.tex.board && ak_rect_hit(ak_tex_board(v),x,y) {
            ok = ak_tex_board_pointer(&mut app.tex,v,x,y,type_,button);
        } else if type_ == 2 && py < 64 {
            for i in 0..10 {
                if !ak_rect_hit(ak_tex_row(v,i,10,5),x,y) { continue; }
                if i < 5 {
                    if i == 3 && app.tex.selected < len(&app.tex.graph.nodes) && app.tex.graph.nodes[app.tex.selected].kind != 11 {
                        let mut inputs: USize = 0;
                        for j in 0..len(&app.tex.graph.nodes) { if app.tex.graph.nodes[j].kind == 11 { inputs = inputs+1; } }
                        if inputs > 1 { app.notice = ak_text_copy(utf8_bytes("Select a TextureInput before replacing its image")); return true; }
                    }
                    ok = ak_tex_dialog(&mut app.tex,app.native_window,i);
                    if ok && i == 1 && !app.tex.dirty { app.scanned = false; app.desk.attempted = false; }
                }
                else if i <= 6 { ok = ak_tex_restore(&mut app.tex,i == 6); }
                else if i == 7 { app.tex.tiled = !app.tex.tiled; }
                else if i == 8 {
                    if ak_paint_tex_target(&*app) != 0 {
                        ak_editor_reset_message(app);
                        if ak_paint_tex_apply(app,0) { app.tex.open = false; }
                        return true;
                    }
                    ok = ak_mat_visible(&*app) && ak_tex_apply(&mut app.tex,&mut app.doc);
                    if ok {
                        app.scanned = false; app.tex.open = false;
                        app.notice = ak_text_copy(utf8_bytes("TEXGEN maps applied. Save the scene to keep the material."));
                    }
                } else { app.tex.open = false; }
            }
            for i in 0..9 {
                if ak_rect_hit(ak_tex_row(v,i,9,34),x,y) {
                    app.tex.channel = i; app.tex.preview_node = false; app.tex.width = 0;
                }
            }
        } else {
            let t: &mut AkTexGen = &mut app.tex;
            if t.selected >= len(&t.graph.nodes) { return false; }
            let n: USize = ak_tex_count(&*t);
            let k: USize = t.graph.nodes[t.selected].kind;
            if type_ == 8 || (py >= v.h-31 && (px < side || right)) {
                let mut up: Bool = button == 1;
                let mut step: USize = 3;
                if type_ == 2 { up = px < side/2 || (right && px < v.w-side/2); }
                if right {
                    if type_ == 2 { step = fields; }
                    t.offset = ak_tex_page(t.offset,step,54+t.graph.nodes[t.selected].count,up);
                } else {
                    if type_ == 2 { step = rows; }
                    t.scroll = ak_tex_page(t.scroll,step,n,up);
                }
            } else if button != 1 {
                if t.wire != 0 { t.wire = 0; }
                else if right && py >= 97 && py < 122 { ok = ak_tex_connect(t,0); }
                else if right && button == 3 && py >= 158 && py < 158+cast<I32>(fields)*25 {
                    let j: USize = ak_tex_field_index(k,t.offset+cast<USize>((py-158)/25));
                    if j < 68+t.graph.nodes[t.selected].count {
                        let defaults: AkTexNode = ak_tex_node(k);
                        if defaults.p[j] != t.graph.nodes[t.selected].p[j] { ak_tex_write_value(t,j,defaults.p[j]); ak_tex_changed(t); }
                    }
                }
            } else if px < side {
                if py < 95 {
                    let tab: USize = cast<USize>(ak_desk_clamp((px-3)/(side/3),0,2));
                    if tab == 2 { ak_tex_library_open(t); return true; }
                    t.tab = tab; t.scroll = 0; t.wire = 0;
                    resize(&mut t.query,0); resize(&mut t.matches,0);
                } else if py >= 98 {
                    let j: USize = cast<USize>((py-98)/26);
                    let mut id: USize = t.scroll+j;
                    if j < rows && id < n {
                        if t.tab != 0 && len(&t.query) != 0 { id = t.matches[id]; }
                        if t.tab == 1 {
                            let mut node: AkTexNode = ak_tex_node(id);
                            node.pins[0] = t.selected*8+1+t.port;
                            ok = ak_tex_add(t,node); t.tab = 0;
                        } else if px >= side-25 {
                            t.wire = 0; ok = ak_tex_pick(t,id);
                            if ok { t.wire = id*8+1+t.port; }
                        } else {
                            ok = ak_tex_pick(t,id);
                            if t.board && ok {
                                let b: AkRect = ak_tex_board(v);
                                let r: AkRect = ak_tex_tile(&*t,b,id);
                                t.pan_x = ak_desk_clamp(t.pan_x+b.x+(b.w-r.w)/2-r.x,-32768,32768);
                                t.pan_y = ak_desk_clamp(t.pan_y+b.y+(b.h-r.h)/2-r.y,-32768,32768);
                            }
                        }
                    }
                }
            } else if right {
                if py >= 97 && py < 122 { t.pin = (t.pin+1)%ak_tex_pins(k); }
                else if py >= 126 && py < 151 {
                    if px < v.w-side/2 { t.port = (t.port+1)%ak_tex_ports(k); t.width = 0; }
                    else { ak_tex_assign(t); }
                } else if py >= 158 && py < 158+cast<I32>(fields)*25 {
                    let j: USize = ak_tex_field_index(k,t.offset+cast<USize>((py-158)/25));
                    if j < 68+t.graph.nodes[t.selected].count {
                        t.value = t.graph.nodes[t.selected].p[j]; t.drag = j+1; t.origin = x; t.before_count = t.graph.nodes[t.selected].count;
                    }
                }
            } else if py >= v.h-87 && py < v.h-61 {
                if px < v.w/2 { t.size = t.size*2; if t.size > 2048 { t.size = 128; } }
                else { t.preview_node = !t.preview_node; t.width = 0; t.board = false; }
            }
        }
        if !ok { app.doc.error = ak_text_copy(utf8_bytes("TEXGEN command failed. Check output, graph links and asset path.")); }
        return true;
    }
}
