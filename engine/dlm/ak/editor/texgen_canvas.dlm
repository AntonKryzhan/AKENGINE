module ak.editor.texgen_canvas
import ak.editor.chrome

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
        if t.tab != 0 && len(&t.query) != 0 { return len(&t.matches); }
        if t.tab == 1 { return 92; }
        if t.tab == 2 { return len(&t.entries); }
        return len(&t.graph.nodes);
    }

    fn ak_tex_attr_index(j: USize) -> USize {
        if j < 28 { return j; }
        if j < 35 { return j+4; }
        if j < 50 { return j+5; }
        return j+14;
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
        if t.tab == 0 { return false; }
        let count: USize = len(&t.query);
        if key == 0x1ff08 {
            if count > 0 { resize(&mut t.query,count-1); }
        } else if key == 0x1ff1b && count > 0 { resize(&mut t.query,0); }
        else if key >= 32 && key <= 126 {
            if count < 48 { push(&mut t.query,cast<U8>(key)); }
        } else { return false; }
        resize(&mut t.matches,0); t.scroll = 0;
        if len(&t.query) == 0 { return true; }
        let mut size: USize = 92;
        if t.tab == 2 { size = len(&t.entries); }
        let q: Slice<U8> = slice(&t.query,0,len(&t.query));
        for i in 0..size {
            if t.tab == 2 {
                let item: AkTexEntry = t.entries[i];
                if ak_text_contains(slice(&t.catalog,item.start,item.name),q) { push(&mut t.matches,i); }
            } else if ak_text_contains(utf8_bytes(ak_tex_name(i)),q) { push(&mut t.matches,i); }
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
        return AkRect(board.x+10+t.pan_x+x*scale/100,board.y+8+t.pan_y+y*scale/100,134*scale/100,77*scale/100);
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
            ak_rect(&mut c.frame,AkRect(r.x+1,r.y+r.h/3,r.w-2,r.h-r.h/3-1),0xff25303e);
            ak_ink_center(c,AkRect(r.x+3,r.y,r.w-6,r.h/3),utf8_bytes(ak_tex_name(k)),12,0xffebeff6);
            let mut id: Buffer<U8> = ak_text_copy(utf8_bytes("#"));
            ak_text_unsigned(&mut id,cast<U64>(i+1));
            ak_ink_center(c,AkRect(r.x+11,r.y+r.h/3,r.w-22,r.h-r.h/3),slice(&id,0,len(&id)),13,0xffb3c5d8);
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
            if button == 1 { t.zoom = ak_desk_clamp(old+10,-40,70); }
            else { t.zoom = ak_desk_clamp(old-10,-40,70); }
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
            let rel: I32 = ak_desk_clamp(y-r.y-r.h/3,0,r.h-r.h/3-1);
            if x >= r.x+r.w-16 {
                t.port = cast<USize>(rel)*ak_tex_ports(k)/cast<USize>(r.h-r.h/3);
                t.wire = 1+i*8+t.port;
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

    fn ak_tex_paint(c: &mut AkCanvas, t: &AkTexGen, v: AkRect, mesh: Bool) -> Unit {
        let tools: Array<Utf8,10> = array<Array<Utf8,10>>("Open","Save","Bake TGA","Image","+ Graph","Undo","Redo","Tiling","Apply PBR","Close");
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
            let active: Bool = (t.tab == 0 && j == t.selected) || (t.tab == 2 && j+1 == t.index);
            let mut bg: U32 = 0xff29313d;
            if active { bg = 0xff285992; }
            if t.tab == 0 && t.wire != 0 && (t.wire-1)/8 == j { bg = 0xff276355; }
            ak_rect(&mut c.frame,r,bg);
            let mut label: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut label,cast<U64>(j+1)); ak_text_append(&mut label,utf8_bytes("  "));
            if t.tab == 2 {
                let entry: AkTexEntry = t.entries[j];
                ak_text_append(&mut label,slice(&t.catalog,entry.start,entry.name));
            } else {
                let mut k: USize = j;
                if t.tab == 0 { k = t.graph.nodes[j].kind; }
                ak_text_append(&mut label,utf8_bytes(ak_tex_name(k)));
            }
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
            let j: USize = ak_tex_attr_index(t.offset+i);
            if j >= 68+n.count { break; }
            let r: AkRect = AkRect(x+6,y+93+cast<I32>(i)*25,side-12,23);
            let mut key: Buffer<U8> = ak_text_copy(utf8_bytes(ak_tex_attr(j)));
            if j >= 68 { push(&mut key,U8(32)); ak_text_unsigned(&mut key,cast<U64>(j-67)); }
            ak_ui_text(c,AkRect(r.x,r.y,r.w/2,r.h),slice(&key,0,len(&key)),13,0xffc7d5e4);
            let value: Buffer<U8> = ak_property_decimal(cast<F64>(n.p[j]),true);
            let field_: AkRect = AkRect(r.x+r.w/2,r.y,r.w/2,r.h);
            let mut col: U32 = 0xff121923;
            if j+1 == t.drag { col = 0xff305585; }
            ak_rect(&mut c.frame,field_,col);
            ak_ui_text(c,AkRect(field_.x+5,r.y,field_.w-6,r.h),slice(&value,0,len(&value)),13,0xff9adadb);
        }
        ak_ui_button(c,AkRect(x+5,v.y+v.h-31,side/2-7,25),"Up",false,t.offset != 0);
        ak_ui_button(c,AkRect(x+side/2+2,v.y+v.h-31,side/2-7,25),"Down",false,t.offset+fields<54+n.count);
        let cx: I32 = v.x+side+14;
        let w: I32 = v.w-2*side-28;
        ak_ui_button(c,AkRect(cx,y+3,80,26),"Nodes",t.board,true);
        if t.tab != 0 {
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
        else { ak_ink_center(c,preview,utf8_bytes("No preview for this output"),14,0xffdaa56d); }
        let mut resolution: Buffer<U8> = ak_text_copy(utf8_bytes("Bake   "));
        ak_text_unsigned(&mut resolution,cast<U64>(t.size));
        ak_rect(&mut c.frame,AkRect(cx,v.y+v.h-87,w/2-3,26),0xff343b46);
        ak_ink_center(c,AkRect(cx,v.y+v.h-87,w/2-3,26),slice(&resolution,0,len(&resolution)),14,0xffecf1fa);
        ak_ui_button(c,AkRect(cx+w/2,v.y+v.h-87,w/2,26),"Node preview",t.preview_node,true);
        if t.board && t.wire == 0 {
            ak_ink_center(c,AkRect(cx,v.y+v.h-59,w,25),utf8_bytes("Drag to pan   /   Wheel to zoom"),13,0xff81bce6);
            ak_ink_center(c,AkRect(cx,v.y+v.h-35,w,25),utf8_bytes("Output to input   /   RMB unlinks"),13,0xffa4b7ce);
        } else if t.wire == 0 {
            ak_ink_center(c,AkRect(cx,v.y+v.h-59,w,25),utf8_bytes("Click an output dot, then a target node"),13,0xff81bce6);
            ak_ink_center(c,AkRect(cx,v.y+v.h-35,w,25),utf8_bytes("Click input to cycle   /   RMB to unlink"),13,0xffa4b7ce);
        } else {
            ak_ink_center(c,AkRect(cx,v.y+v.h-51,w,25),utf8_bytes("Choose target   /   RMB cancels"),14,0xff77e4b5);
        }
    }

    fn ak_tex_draw(c: &mut AkCanvas, app: &mut AkEditor, v: AkRect) -> Unit {
        ak_rect(&mut c.frame,v,0xff141922);
        if v.w < 630 || v.h < 340 { ak_ink_center(c,v,utf8_bytes("Enlarge the viewport for TEXGEN"),14,0xffb7ccdc); return; }
        if len(&app.tex.graph.nodes) == 0 { ak_tex_begin(&mut app.tex); }
        if !app.tex.board && app.tex.width == 0 && app.tex.drag == 0 {
            if !ak_tex_render(&mut app.tex,256) { app.tex.width = 1; resize(&mut app.tex.image,0); }
        }
        ak_tex_paint(c,&app.tex,v,ak_mat_visible(&*app));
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

    fn ak_tex_drag(t: &mut AkTexGen, x: I32, release: Bool) -> Unit {
        if t.drag == 0 || t.selected >= len(&t.graph.nodes) { return; }
        let j: USize = t.drag-1;
        let dx: F32 = cast<F32>(x-t.origin);
        let mut step: F32 = 0.01;
        if j == 14 || j == 15 || j == 26 { step = 0.1; }
        if j == 18 || j == 35 { step = 1.0; }
        let mut v: F32 = ak_tex_limit(t.value+dx*step,-4096.0,4096.0);
        if j <= 11 || j == 27 { v = ak_tex_limit(v,0.0,1.0); }
        if j == 23 || j == 25 { v = ak_tex_limit(v,0.001,32.0); }
        if j == 26 { v = ak_tex_limit(v,0.0,32.0); }
        if (j >= 32 && j <= 38 && j != 35) || (j >= 44 && j <= 47) || (j >= 52 && j <= 54) || (j >= 64 && j < 68) {
            v = floor(ak_tex_limit(t.value+dx*0.125+0.5,0.0,64.0));
            if j >= 36 && j <= 38 { v = ak_tex_limit(v,0.0,1.0); }
        }
        if dx == 0.0 { v = t.value; }
        let k: USize = t.graph.nodes[t.selected].kind;
        if j == 64 && (k == 78 || k == 79) { v = ak_tex_limit(v,0.0,16.0); }
        if j == 64 && (k == 87 || k == 88) {
            let mut stride: USize = 4;
            if k == 88 { stride = 7; }
            let count: USize = cast<USize>(floor(ak_tex_limit(v,0.0,64.0)))*stride;
            if count > t.graph.nodes[t.selected].count { t.graph.nodes[t.selected].count = count; }
        }
        t.graph.nodes[t.selected].p[j] = v;
        if release {
            t.drag = 0;
            if v != t.value { ak_tex_changed(t); }
        }
    }

    fn ak_tex_pointer(app: &mut AkEditor, v: AkRect, x: I32, y: I32, type_: U64, button: U64) -> Bool {
        if app.tex.grip != 0 {
            return ak_tex_board_pointer(&mut app.tex,v,x,y,type_,button);
        }
        if app.tex.drag != 0 {
            if type_ == 4 || type_ == 3 { ak_tex_drag(&mut app.tex,x,type_ == 3); }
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
                if i < 5 { ok = ak_tex_dialog(&mut app.tex,app.native_window,i); }
                else if i <= 6 { ok = ak_tex_restore(&mut app.tex,i == 6); }
                else if i == 7 { app.tex.tiled = !app.tex.tiled; }
                else if i == 8 {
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
            } else if px < side {
                if py < 95 {
                    t.tab = cast<USize>(ak_desk_clamp((px-3)/(side/3),0,2)); t.scroll = 0; t.wire = 0;
                    resize(&mut t.query,0); resize(&mut t.matches,0);
                    if t.tab == 2 { ok = ak_tex_catalog(t); }
                } else if py >= 98 {
                    let j: USize = cast<USize>((py-98)/26);
                    let mut id: USize = t.scroll+j;
                    if j < rows && id < n {
                        if t.tab != 0 && len(&t.query) != 0 { id = t.matches[id]; }
                        if t.tab == 2 { ok = ak_tex_select(t,id); if ok { t.tab = 0; t.offset = 0; } }
                        else if t.tab == 1 {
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
                } else if py >= 158 {
                    let j: USize = ak_tex_attr_index(t.offset+cast<USize>((py-158)/25));
                    if j < 68+t.graph.nodes[t.selected].count {
                        t.value = t.graph.nodes[t.selected].p[j]; t.drag = j+1; t.origin = x;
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
