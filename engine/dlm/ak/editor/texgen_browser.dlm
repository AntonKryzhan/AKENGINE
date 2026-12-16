module ak.editor.texgen_browser
import ak.editor.chrome

native {
    record AkTexShelf repr(C) {
        back: AkRect; query: AkRect; clear: AkRect; grid: AkRect; list: AkRect; close: AkRect;
        filters: Array<AkRect,3>; group: AkRect; sort: AkRect; total: AkRect;
        cards: AkRect; track: AkRect; thumb: AkRect; reset: AkRect;
        detail: AkRect; photo: AkRect; star: AkRect; open: AkRect; shapes: Array<AkRect,4>;
        cols: I32; rows: I32; end: I32; first: I32;
    }

    fn ak_tex_shelf(t: &AkTexGen, v: AkRect) -> AkTexShelf {
        let mut p: AkTexShelf = zero<AkTexShelf>();
        let x: I32 = v.x+9; let y: I32 = v.y+8; let right: I32 = v.x+v.w-9;
        let bottom: I32 = v.y+v.h-8;
        p.back = AkRect(x,y,77,28);
        p.query = AkRect(x+170,y,right-x-352,28);
        p.clear = AkRect(p.query.x+p.query.w-26,y,26,28);
        p.grid = AkRect(right-172,y,51,28); p.list = AkRect(right-119,y,49,28);
        p.close = AkRect(right-61,y,61,28);
        p.filters[0] = AkRect(x,y+36,43,26); p.filters[1] = AkRect(x+45,y+36,84,26);
        p.filters[2] = AkRect(x+131,y+36,67,26);
        p.group = AkRect(x+208,y+36,129,26);
        p.sort = AkRect(x+344,y+36,119,26);
        p.total = AkRect(x+464,y+36,right-x-464,26);
        let side: I32 = ak_desk_clamp(v.w/3,218,360);
        p.detail = AkRect(right-side,y+71,side,bottom-y-71);
        p.star = AkRect(right-35,p.detail.y+5,30,30);
        p.open = AkRect(p.detail.x+8,bottom-39,side-16,31);
        let mut size: I32 = ak_desk_clamp(p.detail.h-173,64,side-16);
        let mut top: I32 = p.detail.y+73;
        if p.detail.h < 295 { top = p.detail.y+62; size = p.detail.h-147; }
        p.photo = AkRect(p.detail.x+(side-size)/2,top,size,size);
        let step: I32 = (side-14)/4;
        for i in 0..4 { p.shapes[i] = AkRect(p.detail.x+8+cast<I32>(i)*step,top+size+7,step-2,24); }
        p.cards = AkRect(x,p.detail.y,p.detail.x-x-21,p.detail.h-23);
        p.cols = ak_desk_clamp(p.cards.w/112,1,16);
        p.rows = ak_desk_clamp(p.cards.h/128,1,32);
        if t.browser.list { p.cols = 1; p.rows = ak_desk_clamp(p.cards.h/48,1,64); }
        let n: I32 = cast<I32>(len(&t.matches));
        let lines: I32 = (n+p.cols-1)/p.cols;
        p.end = ak_desk_clamp(lines-p.rows,0,lines);
        p.first = ak_desk_clamp(cast<I32>(t.browser.first)/p.cols,0,p.end);
        p.track = AkRect(p.cards.x+p.cards.w+2,p.cards.y,11,p.cards.h);
        p.thumb = p.track;
        if p.end > 0 {
            p.thumb.h = ak_desk_clamp(p.track.h*p.rows/lines,22,p.track.h-1);
            p.thumb.y = p.track.y+(p.track.h-p.thumb.h)*p.first/p.end;
        }
        p.reset = AkRect(x+(p.cards.w-152)/2,p.cards.y+p.cards.h/2+12,152,28);
        return p;
    }

    // A custom catalog without a matching AKP1 bank fills only visible cells,
    // reusing the graph worker and prioritizing the current selection.
    fn ak_tex_requested(t: &AkTexGen, v: AkRect) -> USize {
        if t.browser.offline || len(&t.browser.tiles) == 0 { return 0; }
        let selected: USize = ak_tex_choice(t);
        if selected == 0 { return 0; }
        if len(&t.browser.tiles[selected-1]) == 0 { return selected; }
        let p: AkTexShelf = ak_tex_shelf(t,v);
        let start: USize = cast<USize>(p.first*p.cols);
        for i in start..start+cast<USize>(p.rows*p.cols) {
            if i >= len(&t.matches) { break; }
            let id: USize = t.matches[i];
            if len(&t.browser.tiles[id]) == 0 { return id+1; }
        }
        return 0;
    }

    fn ak_tex_has_tile(t: &AkTexGen, id: USize) -> Bool {
        return len(&t.browser.bank) >= 24+(id+1)*27648 ||
            (id < len(&t.browser.tiles) && len(&t.browser.tiles[id]) == 9216);
    }

    fn ak_tex_card(p: AkTexShelf, i: I32) -> AkRect {
        let x: I32 = i%p.cols; let y: I32 = i/p.cols;
        let w: I32 = (p.cards.w+5)/p.cols;
        let h: I32 = (p.cards.h+5)/p.rows;
        return AkRect(p.cards.x+x*w,p.cards.y+y*h,w-5,h-5);
    }

    fn ak_tex_category(i: USize) -> Utf8 {
        let names: Array<Utf8,9> = array<Array<Utf8,9>>("All categories","Emissive","Alien","Organic","Metal","Stone","Industrial","Utility","Other");
        return names[i];
    }

    fn ak_tex_category_rect(p: AkTexShelf, i: USize) -> AkRect {
        return AkRect(p.group.x,p.group.y+p.group.h+3+cast<I32>(i)*25,p.group.w,25);
    }

    fn ak_tex_badge(c: &mut AkCanvas, r: AkRect, label: Utf8, on: Bool) -> Unit {
        let mut col: U32 = 0xff303b48;
        if on { col = 0xff216397; }
        ak_chrome_box(c,r,col);
        ak_ink_center(c,r,utf8_bytes(label),13,0xffedf5ff);
    }

    fn ak_tex_star(c: &mut AkCanvas, r: AkRect, active: Bool) -> Unit {
        let mut col: U32 = 0xffacbdcb;
        if active { col = 0xffffc65a; }
        let cx: F32 = cast<F32>(r.x+r.w/2); let cy: F32 = cast<F32>(r.y+r.h/2);
        let mut x: F32 = cx; let mut y: F32 = cy-9.0;
        for j in 1..11 {
            let a: F32 = cast<F32>(j)*0.62831853;
            let mut radius: F32 = 9.0;
            if j%2 != 0 { radius = 4.2; }
            let nx: F32 = cx+sin(a)*radius; let ny: F32 = cy-cos(a)*radius;
            ak_line(&mut c.frame,x,y,nx,ny,col);
            if active { ak_line(&mut c.frame,cx,cy,nx,ny,col); }
            x = nx; y = ny;
        }
    }

    // Orthographic preview. Cards (0) always show a single unmodified tile.
    fn ak_tex_photo(c: &mut AkCanvas, t: &AkTexGen, id: USize, r: AkRect, shape: USize) -> Unit {
        if r.w <= 0 || r.h <= 0 || id >= len(&t.entries) { return; }
        let b: &AkTexBrowser = &t.browser;
        let bank: Bool = len(&b.bank) >= 24+(id+1)*27648;
        if !ak_tex_has_tile(t,id) { return; }
        let clip: AkRect = ak_ui_clip(r,AkRect(0,0,cast<I32>(c.frame.width),cast<I32>(c.frame.height)));
        if clip.w < 1 || clip.h < 1 { return; }
        if bank && (shape == 0 || (shape == 1 && b.zoom == 0 && b.yaw == 0.0 && b.pitch == 0.0)) {
            for j in 0..cast<USize>(clip.h) {
                let row: USize = (cast<USize>(clip.y)+j)*c.frame.width+cast<USize>(clip.x);
                let sy: USize = (cast<USize>(clip.y-r.y)+j)*96/cast<USize>(r.h);
                let line: USize = 24+(id*96+sy)*288;
                for i in 0..cast<USize>(clip.w) {
                    let at: USize = line+((cast<USize>(clip.x-r.x)+i)*96/cast<USize>(r.w))*3;
                    c.frame.pixels[row+i] = U32(0xff000000)|(cast<U32>(b.bank[at])<<16)|
                        (cast<U32>(b.bank[at+1])<<8)|cast<U32>(b.bank[at+2]);
                }
            }
            return;
        }
        let yaw: F32 = b.yaw+0.58; let angle: F32 = 0.34+b.pitch;
        let ct: F32 = cos(yaw); let st: F32 = sin(yaw);
        let ca: F32 = cos(angle); let sa: F32 = sin(angle);
        let mut scale: F32 = 1.0;
        if shape != 0 { scale = 1.0/(1.0+cast<F32>(b.zoom)*0.125); }
        let dx: F32 = 2.0*scale/cast<F32>(r.w);
        let dy: F32 = 2.0*scale/cast<F32>(r.h);
        for j in 0..cast<USize>(clip.h) {
            let y: F32 = scale-(cast<F32>(clip.y-r.y)+cast<F32>(j)+0.5)*dy;
            let row: USize = (cast<USize>(clip.y)+j)*c.frame.width+cast<USize>(clip.x);
            for i in 0..cast<USize>(clip.w) {
                let x: F32 = (cast<F32>(clip.x-r.x)+cast<F32>(i)+0.5)*dx-scale;
                let mut u: F32 = x*0.5+0.5; let mut v: F32 = 0.5-y*0.5; let mut light: F32 = 1.0;
                if shape == 1 { u = u-b.yaw*0.15915494; v = v-b.pitch*0.5; }
                if shape == 2 {
                    let z2: F32 = 0.91-x*x-y*y;
                    if z2 < 0.0 { continue; }
                    let z: F32 = sqrt(z2);
                    let h: F32 = y*ca+z*sa; let d: F32 = z*ca-y*sa;
                    u = (atan2(x,d)-b.yaw)*0.31830989+0.5;
                    v = 0.5-atan2(h,sqrt(x*x+d*d))*0.31830989;
                    light = 0.34+ak_tex_limit(-0.45*x+0.56*y+0.72*z,0.0,1.0)*0.83;
                }
                if shape == 3 {
                    // Inverse-rotate the camera ray, then intersect the three front slabs.
                    let pos: Array<F32,3> = array<Array<F32,3>>(x*ct+y*sa*st,y*ca,x*st-y*sa*ct);
                    let dir: Array<F32,3> = array<Array<F32,3>>(-ca*st,sa,ca*ct);
                    let mut near: F32 = 8.0; let mut far: F32 = -8.0; let mut axis: USize = 0;
                    for k in 0..3 {
                        if dir[k] > -0.00001 && dir[k] < 0.00001 {
                            if pos[k] < -0.59 || pos[k] > 0.59 { far = 9.0; }
                        } else {
                            let mut edge: F32 = 0.59;
                            if dir[k] < 0.0 { edge = -0.59; }
                            let a: F32 = (edge-pos[k])/dir[k]; let z: F32 = (-edge-pos[k])/dir[k];
                            if a < near { near = a; axis = k; }
                            if z > far { far = z; }
                        }
                    }
                    if far > near { continue; }
                    let mut s: F32 = pos[0]+near*dir[0]; let mut h: F32 = pos[1]+near*dir[1];
                    if axis == 0 { s = pos[2]+near*dir[2]; light = 0.66; }
                    if axis == 1 { h = pos[2]+near*dir[2]; light = 1.12; }
                    if axis == 2 { light = 0.9; }
                    u = 0.5+s/1.18; v = 0.5-h/1.18;
                }
                if shape == 4 {
                    if x*x > 0.4356 { continue; }
                    let z: F32 = sqrt(0.4356-x*x);
                    let a: F32 = ak_tex_limit(angle,-0.75,0.75);
                    let h: F32 = (y+z*sin(a))/cos(a);
                    if h > 0.74 || h < -0.74 {
                        if a > -0.00001 && a < 0.00001 { continue; }
                        let mut edge: F32 = 0.74;
                        if a < 0.0 { edge = -0.74; }
                        let d: F32 = (edge*cos(a)-y)/sin(a);
                        if d > z || d < -z { continue; }
                        u = 0.5+(ct*x-st*d)/1.32; v = 0.5+(st*x+ct*d)/1.32; light = 1.10;
                    } else {
                        u = (atan2(x,z)-b.yaw)*0.47746483+0.5; v = 0.5-h/1.48;
                        light = 0.37+ak_tex_limit(z-0.64*x,0.0,1.0);
                    }
                }
                u = ak_tex_limit(u-floor(u),0.0,0.999999);
                v = ak_tex_limit(v-floor(v),0.0,0.999999);
                let mut red: U32 = 0; let mut green: U32 = 0; let mut blue: U32 = 0;
                if bank {
                    let at: USize = 24+((id*96+cast<USize>(floor(v*96.0)))*96+cast<USize>(floor(u*96.0)))*3;
                    red = cast<U32>(b.bank[at]); green = cast<U32>(b.bank[at+1]); blue = cast<U32>(b.bank[at+2]);
                } else {
                    let pixel: U32 = b.tiles[id][(95-cast<USize>(floor(v*96.0)))*96+cast<USize>(floor(u*96.0))];
                    red = pixel&255; green = (pixel>>8)&255; blue = (pixel>>16)&255;
                }
                if shape > 1 {
                    red = cast<U32>(floor(ak_tex_limit(cast<F32>(red)*light+0.5,0.0,255.0)));
                    green = cast<U32>(floor(ak_tex_limit(cast<F32>(green)*light+0.5,0.0,255.0)));
                    blue = cast<U32>(floor(ak_tex_limit(cast<F32>(blue)*light+0.5,0.0,255.0)));
                }
                c.frame.pixels[row+i] = U32(0xff000000)|(red<<16)|(green<<8)|blue;
            }
        }
    }

    fn ak_tex_caption(c: &mut AkCanvas, r: AkRect, name: &Buffer<U8>, size: U32) -> Unit {
        let text: Slice<U8> = slice(name,0,len(name));
        let mut start: USize = 0;
        for row in 0..2 {
            if start >= len(text) { break; }
            let mut end: USize = start; let mut word: USize = start; let mut width: I32 = 0;
            while end < len(text) {
                let cp: Utf8Step = utf8_next(text,end);
                let glyph: USize = ak_ui_glyph(c,cp.codepoint,size);
                width = width+c.glyphs[glyph].glyph.advance64;
                if width > r.w*64 && end > start { break; }
                if text[end] == 32 { word = end; }
                if cp.valid { end = cp.next; } else { end = end+1; }
            }
            if row == 0 && end < len(text) && word > start { end = word; }
            let mut y: I32 = r.y+cast<I32>(row)*r.h/2;
            if row == 0 && end == len(text) { y = y+r.h/4; }
            ak_ink_center(c,AkRect(r.x,y,r.w,r.h/2),slice(name,start,end-start),size,0xffedf5fc);
            start = end;
            if start < len(text) && text[start] == 32 { start = start+1; }
        }
    }

    fn ak_tex_mark_rect(card: AkRect, list: Bool) -> AkRect {
        if list { return AkRect(card.x+card.w-30,card.y+(card.h-26)/2,26,26); }
        return AkRect(card.x+card.w-27,card.y+3,24,24);
    }

    fn ak_tex_draw_card(c: &mut AkCanvas, t: &AkTexGen, r: AkRect, pos: USize) -> Unit {
        let id: USize = t.matches[pos];
        let name: Buffer<U8> = ak_tex_library_name(t,id);
        let mut color: U32 = 0xff25303e;
        if pos == t.browser.focus {
            ak_chrome_box(c,r,0xff65bffc);
            color = 0xff234d70;
        } else if t.browser.hover == id+1 {
            ak_chrome_box(c,r,0xff55728a); color = 0xff334555;
        }
        ak_rect(&mut c.frame,AkRect(r.x+2,r.y+2,r.w-4,r.h-4),color);
        let list: Bool = t.browser.list;
        let mut size: I32 = ak_desk_clamp(r.h-40,32,r.w-10);
        if list { size = r.h-6; }
        let mut photo: AkRect = AkRect(r.x+(r.w-size)/2,r.y+5,size,size);
        if list { photo = AkRect(r.x+4,r.y+3,size,size); }
        ak_rect(&mut c.frame,photo,0xff17212b);
        if ak_tex_has_tile(t,id) {
            ak_tex_photo(c,t,id,photo,0);
        } else {
            let mut number: Buffer<U8> = ak_text_copy(utf8_bytes("#"));
            ak_text_unsigned(&mut number,cast<U64>(id+1));
            ak_ink_center(c,photo,slice(&number,0,len(&number)),12,0xff98b7cf);
        }
        if list {
            let x: I32 = photo.x+size+10;
            ak_ui_text(c,AkRect(x,r.y+3,r.w-size-49,r.h/2),slice(&name,0,len(&name)),14,0xffedf5fc);
            let mut tag: Buffer<U8> = ak_text_copy(utf8_bytes("#"));
            ak_text_unsigned(&mut tag,cast<U64>(id+1)); ak_text_append(&mut tag,utf8_bytes("    "));
            ak_text_append(&mut tag,utf8_bytes(ak_tex_category(t.entries[id].category)));
            ak_ui_text(c,AkRect(x,r.y+r.h/2,r.w-size-49,r.h/2-2),slice(&tag,0,len(&tag)),12,0xffb6cadd);
        } else {
            ak_tex_caption(c,AkRect(r.x+5,r.y+r.h-34,r.w-10,32),&name,12);
        }
        let star: AkRect = ak_tex_mark_rect(r,list);
        if !list { ak_chrome_box(c,star,0xff1a2531); }
        ak_tex_star(c,star,t.browser.stars[id] != 0);
    }

    fn ak_tex_detail(c: &mut AkCanvas, t: &AkTexGen, p: AkTexShelf, id: USize) -> Unit {
        let d: AkRect = p.detail;
        let name: Buffer<U8> = ak_tex_library_name(t,id);
        ak_tex_caption(c,AkRect(d.x+5,d.y+4,d.w-40,36),&name,14);
        ak_tex_star(c,p.star,t.browser.stars[id] != 0);
        let mut tag: Buffer<U8> = ak_text_copy(utf8_bytes("#"));
        ak_text_unsigned(&mut tag,cast<U64>(id+1)); ak_text_append(&mut tag,utf8_bytes("   /   "));
        ak_text_append(&mut tag,utf8_bytes(ak_tex_category(t.entries[id].category)));
        ak_text_append(&mut tag,utf8_bytes("   /   ")); ak_text_unsigned(&mut tag,cast<U64>(t.entries[id].nodes));
        ak_text_append(&mut tag,utf8_bytes(" nodes"));
        ak_ink_center(c,AkRect(d.x+4,d.y+40,d.w-8,20),slice(&tag,0,len(&tag)),12,0xffabc8df);
        ak_rect(&mut c.frame,p.photo,0xff131b25);
        if ak_tex_has_tile(t,id) {
            ak_tex_photo(c,t,id,p.photo,t.browser.shape+1);
        } else {
            let mut label: Utf8 = "Loading preview...";
            if t.browser.offline || t.browser.state == 3 ||
                (id < len(&t.browser.tiles) && len(&t.browser.tiles[id]) == 1) { label = "Retry preview"; }
            ak_ink_center(c,p.photo,utf8_bytes(label),13,0xffc7daee);
        }
        let shapes: Array<Utf8,4> = array<Array<Utf8,4>>("Flat","Ball","Box","Tube");
        for i in 0..4 { ak_tex_badge(c,p.shapes[i],shapes[i],t.browser.shape == i); }
        let hint: I32 = p.shapes[0].y+26;
        if p.open.y-hint >= 18 {
            ak_ink_center(c,AkRect(d.x,hint,d.w,p.open.y-hint),utf8_bytes("Drag  /  Wheel  /  RMB reset"),12,0xffb4c7d6);
        }
        ak_chrome_box(c,p.open,0xff216397);
        ak_ink_center(c,p.open,utf8_bytes("Open graph    Enter"),14,0xfff0f9ff);
    }

    fn ak_tex_browser_draw(c: &mut AkCanvas, t: &mut AkTexGen, v: AkRect) -> Unit {
        let p: AkTexShelf = ak_tex_shelf(&*t,v);
        let b: &AkTexBrowser = &t.browser;
        ak_rect(&mut c.frame,AkRect(v.x,v.y,v.w,72),0xff202936);
        ak_tex_badge(c,p.back,"< Graph",false);
        ak_ink_center(c,AkRect(p.back.x+78,p.back.y,91,28),utf8_bytes("LIBRARY"),15,0xffa9d8fc);
        ak_chrome_box(c,p.query,0xff101923);
        ak_rect(&mut c.frame,AkRect(p.query.x+2,p.query.y+p.query.h-2,p.query.w-4,2),0xff5fb3ed);
        let search: AkRect = AkRect(p.query.x+8,p.query.y,p.query.w-36,26);
        if len(&t.query) == 0 { ak_ui_text(c,search,utf8_bytes("Search materials or #ID"),14,0xff9aafc1); }
        else {
            if b.replace { ak_rect(&mut c.frame,search,0xff32577d); }
            let mut at: USize = len(&t.query); let mut pen: I32 = 0;
            while at > 0 {
                let prev: USize = ak_text_before(&t.query,at);
                let cp: Utf8Step = utf8_next(slice(&t.query,0,len(&t.query)),prev);
                let glyph: USize = ak_ui_glyph(c,cp.codepoint,14);
                pen = pen+c.glyphs[glyph].glyph.advance64;
                if pen > (search.w-3)*64 { break; }
                at = prev;
            }
            let w: I32 = ak_ui_text(c,search,slice(&t.query,at,len(&t.query)-at),14,0xffebf6ff);
            if !b.replace { ak_rect(&mut c.frame,AkRect(search.x+w+1,search.y+6,1,15),0xffd0edff); }
            ak_ink_center(c,p.clear,utf8_bytes("x"),16,0xffd4e4f3);
        }
        ak_tex_badge(c,p.grid,"Grid",!b.list); ak_tex_badge(c,p.list,"List",b.list);
        ak_tex_badge(c,p.close,"Close",false);
        let filters: Array<Utf8,3> = array<Array<Utf8,3>>("All","Favorites","Recent");
        for i in 0..3 { ak_tex_badge(c,p.filters[i],filters[i],b.filter == i); }
        ak_tex_badge(c,p.group,ak_tex_category(b.group),b.group != 0 || b.menu);
        ak_icon_stroke(c,p.group.x+p.group.w-15,p.group.y+11,0,0,4,4,0xffcfe2fa);
        ak_icon_stroke(c,p.group.x+p.group.w-15,p.group.y+11,4,4,8,0,0xffcfe2fa);
        let sorts: Array<Utf8,3> = array<Array<Utf8,3>>("Sort   Default","Sort   A - Z","Sort   Nodes");
        ak_tex_badge(c,p.sort,sorts[b.sort],b.sort != 0);
        let mut count: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut count,cast<U64>(len(&t.matches))); ak_text_append(&mut count,utf8_bytes(" / "));
        ak_text_unsigned(&mut count,cast<U64>(len(&t.entries))); ak_text_append(&mut count,utf8_bytes(" materials"));
        ak_ink_center(c,p.total,slice(&count,0,len(&count)),13,0xffbdcee0);
        ak_chrome_box(c,p.detail,0xff222d3a);
        let choice: USize = ak_tex_choice(&*t);
        if choice == 0 {
            let mut empty: Utf8 = "No matching materials";
            if b.filter == 1 && len(&t.query) == 0 { empty = "No favorites in this category"; }
            if b.filter == 2 && len(&b.recent) == 0 { empty = "No recently opened materials"; }
            if len(&t.entries) == 0 {
                if b.state == 3 { empty = "Catalog unavailable"; ak_tex_badge(c,p.reset,"Retry",true); }
                else { empty = "Loading catalog..."; }
            } else { ak_tex_badge(c,p.reset,"Clear filters",true); }
            ak_ink_center(c,AkRect(p.cards.x,p.reset.y-40,p.cards.w,26),utf8_bytes(empty),15,0xffc5d6e5);
            ak_ink_center(c,p.detail,utf8_bytes("No selection"),14,0xffa6bdce);
        } else {
            for i in 0..cast<USize>(p.cols*p.rows) {
                let at: USize = cast<USize>(p.first*p.cols)+i;
                if at >= len(&t.matches) { break; }
                ak_tex_draw_card(c,&*t,ak_tex_card(p,cast<I32>(i)),at);
            }
            if p.end > 0 {
                ak_chrome_box(c,p.track,0xff1e2b38);
                ak_chrome_box(c,p.thumb,0xff66859e);
            }
            ak_tex_detail(c,&*t,p,choice-1);
        }
        let mut text: Utf8 = "Double-click to open    /    Esc to go back";
        if b.state == 1 { text = "Loading thumbnails..."; }
        if b.error { text = "Could not open this recipe. Graph unchanged."; }
        if b.write_error { text = "Could not save library preferences"; }
        if b.state == 3 { text = "Library unavailable. Click Retry to reload."; }
        ak_ui_text(c,AkRect(p.cards.x,p.cards.y+p.cards.h+1,p.cards.w,22),utf8_bytes(text),12,0xffabc4d8);
        if b.menu {
            let first: AkRect = ak_tex_category_rect(p,0);
            ak_rect(&mut c.frame,AkRect(first.x-3,first.y-3,first.w+6,231),0xff0f1721);
            for j in 0..9 { ak_tex_badge(c,ak_tex_category_rect(p,j),ak_tex_category(j),b.group == j); }
        }
    }

    fn ak_tex_scroll_to(t: &mut AkTexGen, p: AkTexShelf, row: I32) -> Unit {
        t.browser.first = cast<USize>(ak_desk_clamp(row,0,p.end)*p.cols);
        t.browser.clicked = 0; t.browser.hover = 0;
    }

    fn ak_tex_favorite(t: &mut AkTexGen, id: USize) -> Unit {
        if id >= len(&t.browser.stars) { return; }
        t.browser.stars[id] = 1-t.browser.stars[id]; t.browser.save = true;
        t.browser.clicked = 0;
        if t.browser.filter == 1 {
            let at: USize = t.browser.focus; let keep: USize = ak_tex_choice(&*t);
            ak_tex_refilter(t,keep);
            if keep == id+1 && len(&t.matches) != 0 {
                t.browser.focus = at;
                if at >= len(&t.matches) { t.browser.focus = len(&t.matches)-1; }
                t.browser.first = t.browser.focus;
            }
        }
    }

    fn ak_tex_browser_pointer(app: &mut AkEditor, v: AkRect, x: I32, y: I32, type_: U64, button: U64) -> Bool {
        let t: &mut AkTexGen = &mut app.tex;
        if v.w < 630 || v.h < 340 { t.browser.capture = 0; return false; }
        if t.browser.capture == 0 && type_ == 4 {
            let layout: AkTexShelf = ak_tex_shelf(&*t,v);
            let mut hover: USize = 0;
            if !t.browser.menu && ak_rect_hit(layout.cards,x,y) {
                for j in 0..cast<USize>(layout.cols*layout.rows) {
                    let pos: USize = cast<USize>(layout.first*layout.cols)+j;
                    if pos >= len(&t.matches) { break; }
                    if ak_rect_hit(ak_tex_card(layout,cast<I32>(j)),x,y) { hover = t.matches[pos]+1; break; }
                }
            }
            if hover == t.browser.hover { return false; }
            t.browser.hover = hover; return true;
        }
        if t.browser.capture == 0 && type_ != 2 && type_ != 8 { return false; }
        let p: AkTexShelf = ak_tex_shelf(&*t,v);
        let choice: USize = ak_tex_choice(&*t);
        if t.browser.capture != 0 {
            if type_ == 4 || type_ == 3 {
                if t.browser.capture == 1 && p.end > 0 {
                    let span: I32 = p.track.h-p.thumb.h;
                    let delta: I32 = ak_desk_clamp(y-t.browser.y-p.track.y,0,span);
                    ak_tex_scroll_to(t,p,(delta*p.end+span/2)/span);
                } else if t.browser.capture == 2 {
                    t.browser.yaw = t.browser.yaw+cast<F32>(x-t.browser.x)*0.018;
                    t.browser.pitch = ak_tex_limit(t.browser.pitch+cast<F32>(y-t.browser.y)*0.012,-1.52,1.18);
                    t.browser.x = x; t.browser.y = y;
                }
            }
            if type_ == 3 { t.browser.capture = 0; }
            return true;
        }
        if t.browser.menu {
            if type_ == 2 {
                t.browser.menu = false;
                for i in 0..9 {
                    if ak_rect_hit(ak_tex_category_rect(p,i),x,y) {
                        t.browser.group = i; ak_tex_refilter(t,choice); break;
                    }
                }
            }
            return true;
        }
        if type_ == 8 {
            let mut delta: I32 = -1;
            if button == 1 { delta = 1; }
            if choice != 0 && ak_rect_hit(p.photo,x,y) {
                t.browser.zoom = ak_desk_clamp(t.browser.zoom+delta,-4,24);
            } else if x < p.detail.x && y >= p.cards.y {
                if t.browser.list { delta = delta*3; }
                ak_tex_scroll_to(t,p,p.first-delta);
            }
            return true;
        }
        if choice != 0 && ak_rect_hit(p.photo,x,y) {
            if button == 1 && (t.browser.offline || t.browser.state == 3 ||
                (choice <= len(&t.browser.tiles) && len(&t.browser.tiles[choice-1]) == 1)) {
                t.browser.offline = false;
                if t.browser.state == 3 { t.browser.state = 0; }
                if choice <= len(&t.browser.tiles) { resize(&mut t.browser.tiles[choice-1],0); }
                return true;
            }
            if button == 3 { t.browser.yaw = 0.0; t.browser.pitch = 0.0; t.browser.zoom = 0; }
            if button == 1 { t.browser.capture = 2; t.browser.x = x; t.browser.y = y; }
            return true;
        }
        if button != 1 { return true; }
        t.browser.replace = false;
        if ak_rect_hit(p.back,x,y) { ak_tex_library_leave(t); return true; }
        if ak_rect_hit(p.close,x,y) { ak_tex_library_leave(t); t.open = false; return true; }
        if ak_rect_hit(p.clear,x,y) && len(&t.query) != 0 {
            resize(&mut t.query,0); ak_tex_refilter(t,0); return true;
        }
        if ak_rect_hit(p.query,x,y) { t.browser.replace = true; return true; }
        if ak_rect_hit(p.grid,x,y) || ak_rect_hit(p.list,x,y) {
            t.browser.list = ak_rect_hit(p.list,x,y); t.browser.first = t.browser.focus; t.browser.clicked = 0;
            return true;
        }
        for i in 0..3 {
            if ak_rect_hit(p.filters[i],x,y) {
                t.browser.filter = i; ak_tex_refilter(t,choice); return true;
            }
        }
        if ak_rect_hit(p.group,x,y) { t.browser.menu = true; return true; }
        if ak_rect_hit(p.sort,x,y) { t.browser.sort = (t.browser.sort+1)%3; ak_tex_refilter(t,0); return true; }
        if choice == 0 {
            if ak_rect_hit(p.reset,x,y) {
                t.browser.filter = 0; t.browser.group = 0; resize(&mut t.query,0);
                if t.browser.state == 3 { t.browser.state = 0; }
                ak_tex_refilter(t,0);
            }
            return true;
        }
        if ak_rect_hit(p.open,x,y) { ak_tex_library_accept(t); return true; }
        if ak_rect_hit(p.star,x,y) { ak_tex_favorite(t,choice-1); return true; }
        for i in 0..4 {
            if ak_rect_hit(p.shapes[i],x,y) { t.browser.shape = i; return true; }
        }
        if p.end > 0 && ak_rect_hit(p.track,x,y) {
            if ak_rect_hit(p.thumb,x,y) { t.browser.capture = 1; t.browser.y = y-p.thumb.y; }
            else if y < p.thumb.y { ak_tex_scroll_to(t,p,p.first-p.rows); }
            else { ak_tex_scroll_to(t,p,p.first+p.rows); }
            return true;
        }
        for i in 0..cast<USize>(p.cols*p.rows) {
            let at: USize = cast<USize>(p.first*p.cols)+i;
            if at >= len(&t.matches) { break; }
            let card: AkRect = ak_tex_card(p,cast<I32>(i));
            if !ak_rect_hit(card,x,y) { continue; }
            let id: USize = t.matches[at];
            if ak_rect_hit(ak_tex_mark_rect(card,t.browser.list),x,y) { ak_tex_favorite(t,id); return true; }
            let now: U64 = os_monotonic_ns();
            t.browser.focus = at; t.browser.error = false;
            if t.browser.clicked == id+1 && now >= t.browser.time && now-t.browser.time <= 400000000 {
                ak_tex_library_accept(t);
            } else { t.browser.clicked = id+1; t.browser.time = now; }
            return true;
        }
        t.browser.clicked = 0; return true;
    }

    fn ak_tex_browser_key(app: &mut AkEditor, v: AkRect, event: &Array<U64,4>) -> Bool {
        let t: &mut AkTexGen = &mut app.tex;
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) {
            t.browser.capture = 0; t.browser.menu = false; t.browser.clicked = 0; return false;
        }
        if event[0] != 10 && event[0] != 5 { return false; }
        let key: U64 = event[1];
        let ctrl: Bool = (ak_input_modifiers(&app.input)&1) != 0;
        if event[0] == 10 {
            if key >= 0x1ffe1 && key <= 0x1ffee { return false; }
            if key == 0x1ff1b {
                if event[2] != 0 { return true; }
                if t.browser.capture != 0 { t.browser.capture = 0; }
                else if t.browser.menu { t.browser.menu = false; }
                else if len(&t.query) != 0 { resize(&mut t.query,0); t.browser.replace = false; ak_tex_refilter(t,0); }
                else { ak_tex_library_leave(t); }
                return true;
            }
            if t.browser.menu {
                if key == 0x1ff0d { t.browser.menu = false; }
                if key == 0x1ff52 || key == 0x1ff54 {
                    let mut delta: USize = 1;
                    if key == 0x1ff52 { delta = 8; }
                    t.browser.group = (t.browser.group+delta)%9; ak_tex_refilter(t,0);
                }
                return true;
            }
            if key == 0x1ff0d { if event[2] == 0 { ak_tex_library_accept(t); } return true; }
            if ctrl && (key == ak_input_ascii("a") || key == ak_input_ascii("f")) { t.browser.replace = true; return true; }
            if key >= 0x1ff50 && key <= 0x1ff57 {
                let n: I32 = cast<I32>(len(&t.matches));
                if n == 0 || v.w < 630 || v.h < 340 { return true; }
                let p: AkTexShelf = ak_tex_shelf(&*t,v);
                let mut next: I32 = cast<I32>(t.browser.focus);
                if key == 0x1ff50 { next = 0; }
                if key == 0x1ff51 { next = next-1; }
                if key == 0x1ff52 { next = next-p.cols; }
                if key == 0x1ff53 { next = next+1; }
                if key == 0x1ff54 { next = next+p.cols; }
                if key == 0x1ff55 { next = next-p.cols*p.rows; }
                if key == 0x1ff56 { next = next+p.cols*p.rows; }
                if key == 0x1ff57 { next = n-1; }
                next = ak_desk_clamp(next,0,n-1);
                t.browser.focus = cast<USize>(next); t.browser.clicked = 0; t.browser.error = false;
                if next/p.cols < p.first { ak_tex_scroll_to(t,p,next/p.cols); }
                if next/p.cols >= p.first+p.rows { ak_tex_scroll_to(t,p,next/p.cols-p.rows+1); }
                return true;
            }
        }
        // Text input is delivered separately from key-down, including Shift and IME.
        let mut caret: AkCaret = AkCaret(len(&t.query),len(&t.query));
        if t.browser.replace { caret.anchor = 0; }
        let mut actions: AkInputActions = zero<AkInputActions>();
        actions.ctrl = ctrl;
        if ctrl && event[0] == 10 && ak_clip_key(app.native_window,&mut app.text_clip,&mut t.query,&mut caret,key,false) {
            if key == ak_input_ascii("c") { return true; }
        } else if !ak_text_key(&mut t.query,&mut caret,event,actions) { return true; }
        if len(&t.query) > 96 {
            let mut end: USize = 96;
            while end > 0 && (t.query[end]&192) == 128 { end = end-1; }
            resize(&mut t.query,end);
        }
        t.browser.replace = false; ak_tex_refilter(t,0);
        return true;
    }
}
