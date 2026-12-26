module ak.editor.chrome
import ak.editor.vfx_canvas

native {
    record AkWorkspace repr(C) {
        width: I32; height: I32;
        palette: AkRect; play: Array<AkRect,4>;
        scene: AkRect; files: AkRect; search: AkRect; list: AkRect; properties: AkRect;
        project: AkRect; tools: AkRect; footer: AkRect;
        viewport: AkRect; status: AkRect; path: AkRect;
        menus: Array<AkRect,6>; controls: Array<AkRect,91>; divide: Array<AkRect,3>;
        shelf: AkRect; folders: AkRect; contents: AkRect; query: AkRect; inspect: AkRect; add: AkRect;
        shelf_tools: Array<AkRect,11>;
    }

    fn ak_desk_clamp(v: I32, a: I32, b: I32) -> I32 {
        if v < a || b < a { return a; }
        if v > b { return b; }
        return v;
    }

    fn ak_workspace_for(width: I32, height: I32, dock: AkDock) -> AkWorkspace {
        let mut r: AkWorkspace = zero<AkWorkspace>();
        r.width = width; r.height = height;
        let widths: Array<I32,6> = array<Array<I32,6>>(40,41,95,54,76,71);
        let mut x: I32 = 44;
        for i in 0..6 { r.menus[i] = AkRect(x,0,widths[i],28); x = x+widths[i]; }
        r.palette = AkRect(width-186,3,177,22);
        if width < 615 { r.palette = zero<AkRect>(); }
        let tools: Array<USize,6> = array<Array<USize,6>>(9,10,42,18,19,20);
        for i in 0..6 {
            x = 8+cast<I32>(i)*31;
            if i >= 2 { x = x+12; }
            r.controls[tools[i]] = AkRect(x,33,30,26);
        }
        if width >= 798 { r.controls[86] = AkRect(216,33,66,26); r.controls[14] = AkRect(285,33,31,26); }
        x = width/2-78;
        if x < 214 { x = 214; }
        for i in 0..4 { r.play[i] = AkRect(x+cast<I32>(i)*39,33,38,26); }
        if width >= 1024 { r.controls[90] = AkRect(width-409,33,94,26); }
        if width >= 788 { r.controls[32] = AkRect(width-311,33,94,26); }
        if width >= 628 { r.controls[41] = AkRect(width-215,33,90,26); }
        if width >= 526 { r.project = AkRect(width-116,33,107,26); }

        let end: I32 = height-24;
        let mut left: I32 = dock.left;
        let mut right: I32 = dock.right;
        let mut bottom: I32 = dock.bottom;
        if left == 0 { left = ak_desk_clamp(width/6+10,190,295); }
        if right == 0 { right = ak_desk_clamp(width/4,278,392); }
        if bottom == 0 { bottom = ak_desk_clamp(height/4-17,140,310); }
        if width < 930 {
            if dock.left == 0 { left = 183; }
            if dock.right == 0 { right = 252; }
        }
        if width < 748 {
            if dock.left == 0 { left = 163; }
            if dock.right == 0 { right = 232; }
        }
        left = ak_desk_clamp(left,163,width/3);
        if left > width-392 { left = width-392; }
        right = ak_desk_clamp(right,232,width-left-240);
        bottom = ak_desk_clamp(bottom,122,height-368);
        if dock.hidden || height < 523 { bottom = 0; }
        if dock.maximized || width < 573 || height < 355 { left = 0; right = 0; bottom = 0; }
        let mut side: I32 = width-right;
        let mut base: I32 = end-bottom;
        if right != 0 {
            r.divide[0] = AkRect(left,64,5,base-64);
            r.divide[1] = AkRect(side-5,64,5,end-64);
            side = side-5;
            r.scene = AkRect(0,64,left-75,29);
            r.files = AkRect(left-75,64,75,29);
            r.search = AkRect(7,99,left-14,24);
            r.tools = AkRect(6,129,left-12,26);
            r.list = AkRect(0,160,left,base-160);
            if r.list.h >= 282 {
                r.list.h = r.list.h-104;
                r.footer = AkRect(6,base-100,left-12,96);
            }
            r.controls[66] = AkRect(side+right-55,65,26,26);
            r.controls[67] = AkRect(side+right-27,65,26,26);
            r.inspect = AkRect(side+13,99,right-16,24);
            r.properties = AkRect(side+12,130,right-14,end-176);
            r.add = AkRect(side+25,end-37,right-40,28);
            left = left+5;
        }
        if bottom > 0 {
            r.shelf = AkRect(0,base,side,bottom);
            r.divide[2] = AkRect(0,base-5,side,5);
            base = base-5; r.divide[0].h = r.divide[0].h-5; r.list.h = r.list.h-5; r.footer.y = r.footer.y-5;
            let y: I32 = r.shelf.y;
            for i in 0..3 { r.controls[54+i] = AkRect(94*cast<I32>(i),y,94,29); }
            r.controls[61] = AkRect(side-31,y+2,27,24);
            if side > 510 { r.query = AkRect(side-ak_desk_clamp(side/3,170,325)-40,y+3,ak_desk_clamp(side/3,170,325),23); }
            let mut rail: I32 = ak_desk_clamp(left-34,140,228);
            if side < 665 { rail = 0; }
            r.folders = AkRect(0,y+31,rail,bottom-32);
            r.contents = AkRect(rail+5,y+61,side-rail-10,bottom-64);
            x = side-6;
            let sizes: Array<I32,11> = array<Array<I32,11>>(28,66,70,30,58,48,30,28,47,85,84);
            for i in 0..11 {
                x = x-sizes[i]-3;
                if x < rail+90 { break; }
                r.shelf_tools[i] = AkRect(x,y+33,sizes[i],23);
            }
        } else { r.controls[61] = AkRect(width-37,end,30,23); }
        r.viewport = AkRect(left,94,side-left,base-94);
        let mut tabs: Array<I32,8> = array<Array<I32,8>>(76,75,52,61,75,64,48,48);
        if side-left < 800 && side-left >= 716 {
            tabs = array<Array<I32,8>>(76,75,38,50,63,44,32,38);
        }
        x = left;
        for i in 0..8 {
            if x+tabs[i] > side-35 { break; }
            r.controls[46+i] = AkRect(x,64,tabs[i],29);
            x = x+tabs[i];
        }
        // Keep the TEXGEN tab and the 2D and maximize controls clear of the dropdown.
        if x+225 <= side {
            let mut w: I32 = ak_desk_clamp(side-x-167,58,85);
            if side-x >= 300 { w = ak_desk_clamp(side-x-242,58,85); }
            r.controls[44] = AkRect(side-84-w,66,w,24);
        }
        r.controls[45] = AkRect(side-30,65,27,26);
        if x+87 < side { r.controls[87] = AkRect(side-79,67,40,22); }
        r.path = AkRect(10,end,width/3-14,24);
        r.status = AkRect(width/3+4,end,width-width/3-42,24);
        return r;
    }

    fn ak_snap_box(r: AkWorkspace) -> AkRect {
        if r.play[0].x < 401 { return zero<AkRect>(); }
        return AkRect(320,33,78,26);
    }

    fn ak_workspace(width: I32, height: I32) -> AkWorkspace {
        return ak_workspace_for(width,height,zero<AkDock>());
    }

    fn ak_ink(c: &mut AkCanvas, r: AkRect, label: Utf8, color: U32) -> Unit {
        ak_ui_text(c,r,utf8_bytes(label),15,color);
    }

    fn ak_ink_center(c: &mut AkCanvas, r: AkRect, text: Slice<U8>, size: U32, color: U32) -> Unit {
        if r.w <= 0 { return; }
        let mut pen: I32 = 0; let mut i: USize = 0;
        while i < len(text) && pen/64 < r.w {
            let cp: Utf8Step = utf8_next(text,i);
            let at: USize = ak_ui_glyph(c,cp.codepoint,size);
            pen = pen+c.glyphs[at].glyph.advance64;
            if cp.valid { i = cp.next; } else { i = i+1; }
        }
        let dx: I32 = ak_desk_clamp((r.w-pen/64)/2,0,r.w);
        ak_ui_text(c,AkRect(r.x+dx,r.y,r.w-dx,r.h),text,size,color);
    }

    fn ak_chrome_box(c: &mut AkCanvas, r: AkRect, color: U32) -> Unit {
        if r.w < 4 || r.h < 4 { return; }
        ak_rect(&mut c.frame,AkRect(r.x+2,r.y,r.w-4,r.h),color);
        ak_rect(&mut c.frame,AkRect(r.x,r.y+2,r.w,r.h-4),color);
        ak_rect(&mut c.frame,AkRect(r.x+1,r.y+1,r.w-2,r.h-2),color);
    }

    // Stroked 16 px symbols share the same origin in the bar, menus and tree.
    fn ak_icon_stroke(c: &mut AkCanvas, x: I32, y: I32, ax: I32, ay: I32, bx: I32, by: I32, color: U32) -> Unit {
        let dx: F32 = cast<F32>(bx-ax); let dy: F32 = cast<F32>(by-ay);
        let scale: F32 = 1.0/ak_geo_max_scalar(1.0,dx*dx+dy*dy);
        let mut ix: I32 = ax; let mut iy: I32 = ay;
        if bx < ix { ix = bx; } if by < iy { iy = by; }
        let w: I32 = ax+bx-2*ix+3;
        let h: I32 = ay+by-2*iy+3;
        if c.frame.paint.active && x+ix >= 1 && y+iy >= 1 && w <= 32 && h <= 32 &&
            x+ix-1+w <= cast<I32>(c.frame.width) && y+iy-1+h <= cast<I32>(c.frame.height) {
            let endpoints: U32 = cast<U32>(ax-ix+1+(ay-iy+1)*32+(bx-ix+1)*1024+(by-iy+1)*32768);
            ak_paint_quad(&mut c.frame.paint,cast<USize>(x+ix-1),cast<USize>(y+iy-1),cast<USize>(w),cast<USize>(h),
                color,U32(0x40000000) | endpoints);
            return;
        }
        for j in 0..cast<USize>(ay+by-2*iy+3) {
            let v: I32 = iy+cast<I32>(j)-1;
            for i in 0..cast<USize>(ax+bx-2*ix+3) {
                let u: I32 = ix+cast<I32>(i)-1;
                let px: F32 = cast<F32>(u-ax); let py: F32 = cast<F32>(v-ay);
                let t: F32 = ak_math_clamp((px*dx+py*dy)*scale,0.0,1.0);
                let a: F32 = px-t*dx; let b: F32 = py-t*dy;
                let coverage: F32 = ak_math_clamp(1.28-sqrt(a*a+b*b),0.0,1.0);
                if coverage <= 0.0 || x+u < 0 || y+v < 0 || cast<USize>(x+u) >= c.frame.width || cast<USize>(y+v) >= c.frame.height { continue; }
                let index: USize = cast<USize>(y+v)*c.frame.width+cast<USize>(x+u);
                let alpha: U32 = cast<U32>(floor(coverage*255.0+0.5));
                if c.frame.paint.active { ak_pixel(&mut c.frame,x+u,y+v,(color & 0x00ffffff) | (alpha << 24)); }
                else { c.frame.pixels[index] = ak_ui_blend(c.frame.pixels[index],color,alpha); }
            }
        }
    }

    fn ak_icon_points(id: U32) -> Utf8 {
        if id == 9 { return "632569 2595C6D9DB"; }
        if id == 10 { return "93D599 D55536292B"; }
        if id == 14 { return "424D 929D 23C3 29C9"; }
        if id == 18 { return "818E 5481B4 5B8EBB 18E8 45184B B5E8BB"; }
        if id == 19 { return "D8C5A3825335282A5D8EBC D3D898"; }
        if id == 20 { return "29898E2E29 5BD3 83D3D8"; }
        if id == 32 { return "81252B8EDBD581 2589D5 898E"; }
        if id == 41 { return "2D292D 6D656D ADA9 DDD3"; }
        if id == 42 { return "6E2A28384A44435458 647288 9493A4A8 B6C5D6DCBE6E"; }
        if id == 45 { return "622226 A2D2D6 2A2D6D DADDAD"; }
        if id == 54 { return "232DDD D5DD 235375D5 27D7"; }
        if id == 55 { return "232DDDD323 465859 8ABA"; }
        if id == 56 { return "255383C5D8CB8E5D2A 212555 8488AB"; }
        if id == 62 { return "232DDD D5DD 235375D5 27D7"; }
        if id == 66 { return "A348AD"; }
        if id == 67 { return "63A86D"; }
        if id == 91 { return "5383A5A88959282653 99DD"; }
        if id == 92 { return "33CC 3CC3"; }
        if id == 93 { return "468AC6"; }
        if id == 94 { return "18E8"; }
        if id == 95 { return "81252B8EDBD581 2588D5 888E"; }
        if id == 96 { return "242B9B9424 96D4DB9996"; }
        if id == 97 { return "5759 575668A6B8AA7B5857 8183 8D8F 1838 C8E8 3344 B4C3 3C4B BBCC"; }
        if id == 98 { return "222DDDD222 858B 58B8"; }
        if id == 99 { return "828E 28E8"; }
        if id == 100 { return "434DC843"; }
        if id == 101 { return "434D B3BD"; }
        if id == 102 { return "333CCCC333"; }
        if id == 103 { return "333DB833 C3CD"; }
        if id == 104 { return "386BB5"; }
        if id == 105 { return "186BA3"; }
        if id == 106 { return "3363663633 9396C6C393 39696C3C39 99C9CC9C99"; }
        if id == 107 { return "35D5 39D9 3DDD"; }
        if id == 108 { return "C5A3835428285C8DAB D2D6A6"; }
        if id == 109 { return "24D4878B6D6724"; }
        if id == 110 { return "8D82 4582B5 2A2DDDDA"; }
        if id == 111 { return "55985B"; }
        if id == 112 { return "323DCDD5A232 A2A5D5"; }
        if id == 113 { return "222DDDD222 2A66BBD8 9495"; }
        if id == 114 { return "81252B8EDBD581 2589D5 898E"; }
        if id == 115 { return "424DACBCDD D5B3 2586A6"; }
        if id == 116 { return "2588D5 888D 4A8DCA"; }
        if id == 118 { return "2333 5363 8393 4555 7585 A5B5 1727 4757 7787 A7B7 D7E7 3949 6979 99A9 C9D9 5B6B 8B9B"; }
        if id == 117 { return "832B8CD583 258888D2"; }
        return "332CCDD333";
    }

    fn ak_symbol(c: &mut AkCanvas, x: I32, y: I32, id: U32, color: U32) -> Unit {
        let path: Slice<U8> = utf8_bytes(ak_icon_points(id));
        let mut i: USize = 0; let mut px: I32 = -1; let mut py: I32 = 0;
        while i+1 < len(path) {
            if path[i] == 32 { i = i+1; px = -1; continue; }
            let mut a: I32 = cast<I32>(path[i])-48; let mut b: I32 = cast<I32>(path[i+1])-48;
            if a > 9 { a = a-7; } if b > 9 { b = b-7; }
            if px >= 0 { ak_icon_stroke(c,x,y,px,py,a,b,color); }
            px = a; py = b; i = i+2;
        }
    }
}
