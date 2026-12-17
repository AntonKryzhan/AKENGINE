module ak.painter
import std.native_font
import ak.raster
import std.native_binary

native {
    record AkGlyphSlot repr(C) { key: U32; glyph: FontGlyph; }
    record AkCanvas repr(C) {
        frame: AkFrameBuffer;
        face: FontFace;
        glyphs: Buffer<AkGlyphSlot>;
    }
    record AkRect repr(C) { x: I32; y: I32; w: I32; h: I32; }

    fn ak_ui_font() -> FontFace {
        let names: Array<Utf8,5> = array<Array<Utf8,5>>("C:/Windows/Fonts/segoeui.ttf","C:/Windows/Fonts/arial.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf","/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
            "/usr/share/fonts/TTF/DejaVuSans.ttf");
        for i in 0..len(&names) {
            let file: OsRead = os_file_read(utf8_bytes(names[i]),33554432);
            if file.status != 0 { continue; }
            let face: FontFace = font_face(slice(&file.bytes,0,len(&file.bytes)));
            if font_loaded(&face) { return move face; }
        }
        return font_face(utf8_bytes(""));
    }

    fn ak_canvas_new() -> AkCanvas {
        return AkCanvas(zero<AkFrameBuffer>(),ak_ui_font(),buffer<AkGlyphSlot>(2048));
    }

    fn ak_rect_hit(r: AkRect, x: I32, y: I32) -> Bool {
        return x >= r.x && y >= r.y && x < r.x+r.w && y < r.y+r.h;
    }

    // One instance per clipped rectangle. Source zero is flat color, the high
    // bits select a bitmap or a procedural stroke. Glyph masks use byte offsets.
    fn ak_paint_quad(batch: &mut AkPaintBatch, x: USize, y: USize, w: USize, h: USize, tint: U32, source: U32) -> Unit {
        push(&mut batch.draws,cast<U32>(x+y*65536));
        push(&mut batch.draws,cast<U32>(w+h*65536));
        push(&mut batch.draws,tint);
        push(&mut batch.draws,source);
    }

    fn ak_paint_mark(batch: &mut AkPaintBatch, y: USize, left: USize, right: USize) -> Unit {
        let span: U32 = batch.rows[y];
        let mut a: U32 = cast<U32>(left);
        let mut b: U32 = cast<U32>(right);
        if span != 0 && (span & 65535) < a { a = span & 65535; }
        if (span >> 16) > b { b = span >> 16; }
        batch.rows[y] = a | (b << 16);
    }

    fn ak_paint_image(batch: &mut AkPaintBatch, x: USize, y: USize, w: USize, h: USize,
        pixels: &Buffer<U32>, start: USize, stride: USize) -> Unit {
        let at: USize = len(&batch.atlas);
        ak_paint_quad(batch,x,y,w,h,0,U32(0x80000000) | cast<U32>(at));
        resize(&mut batch.atlas,at+w*h);
        for j in 0..h {
            let from_: USize = start+j*stride;
            let to: USize = at+j*w;
            for k in 0..(w/16) {
                let v: Simd<U32,16> = simd_load(pixels,from_+k*16);
                simd_store(&mut batch.atlas,to+k*16,v);
            }
            for i in (w/16*16)..w { batch.atlas[to+i] = (*pixels)[from_+i]; }
        }
    }

    fn ak_pixel(frame: &mut AkFrameBuffer, x: I32, y: I32, color: U32) -> Unit {
        if x < 0 || y < 0 || cast<USize>(x) >= frame.width || cast<USize>(y) >= frame.height { return; }
        if frame.paint.active {
            ak_paint_quad(&mut frame.paint,cast<USize>(x),cast<USize>(y),1,1,color,0);
            return;
        }
        if len(&frame.paint.rows) != 0 { ak_paint_mark(&mut frame.paint,cast<USize>(y),cast<USize>(x),cast<USize>(x)+1); }
        frame.pixels[cast<USize>(y)*frame.width+cast<USize>(x)] = color;
    }

    fn ak_rect(frame: &mut AkFrameBuffer, r: AkRect, color: U32) -> Unit {
        let mut x0: I32 = r.x;
        let mut y0: I32 = r.y;
        let mut x1: I32 = r.x+r.w;
        let mut y1: I32 = r.y+r.h;
        if x0 < 0 { x0 = 0; }
        if y0 < 0 { y0 = 0; }
        if x1 > cast<I32>(frame.width) { x1 = cast<I32>(frame.width); }
        if y1 > cast<I32>(frame.height) { y1 = cast<I32>(frame.height); }
        if x1 <= x0 || y1 <= y0 { return; }
        if frame.paint.active {
            ak_paint_quad(&mut frame.paint,cast<USize>(x0),cast<USize>(y0),cast<USize>(x1-x0),cast<USize>(y1-y0),color,0);
            return;
        }
        for y in cast<USize>(y0)..cast<USize>(y1) {
            if len(&frame.paint.rows) != 0 { ak_paint_mark(&mut frame.paint,y,cast<USize>(x0),cast<USize>(x1)); }
            let at: USize = y*frame.width;
            for x in cast<USize>(x0)..cast<USize>(x1) { frame.pixels[at+x] = color; }
        }
    }

    // The editor paint shader packs two endpoints into four five-bit fields.
    fn ak_paint_clip(p: F32, d: F32, edge: F32, lo: &mut F32, hi: &mut F32) -> Bool {
        if d == 0.0 { return p >= 0.0 && p <= edge; }
        let a: F32 = -p/d;
        let b: F32 = (edge-p)/d;
        *lo = ak_geo_max_scalar(*lo,ak_geo_min_scalar(a,b));
        *hi = ak_geo_min_scalar(*hi,ak_geo_max_scalar(a,b));
        return *hi >= *lo;
    }

    fn ak_paint_stroke(frame: &mut AkFrameBuffer, x: F32, y: F32, dx: F32, dy: F32, length: F32, color: U32) -> Unit {
        let w: F32 = cast<F32>(frame.width)-1.0;
        let h: F32 = cast<F32>(frame.height)-1.0;
        let mut lo: F32 = 0.0;
        let mut hi: F32 = 1.0;
        if !ak_paint_clip(x,dx,w,&mut lo,&mut hi) || !ak_paint_clip(y,dy,h,&mut lo,&mut hi) { return; }
        let parts: USize = cast<USize>(floor((hi-lo)*length/28.0))+1;
        let mut ax: USize = 0;
        let mut ay: USize = 0;
        for i in 0..(parts+1) {
            let t: F32 = lo+(hi-lo)*cast<F32>(i)/cast<F32>(parts);
            let bx: USize = cast<USize>(floor(ak_geo_max_scalar(0.0,ak_geo_min_scalar(w,x+dx*t))+0.5));
            let by: USize = cast<USize>(floor(ak_geo_max_scalar(0.0,ak_geo_min_scalar(h,y+dy*t))+0.5));
            if i != 0 {
                let mut left: USize = ax;
                let mut right: USize = bx;
                let mut top: USize = ay;
                let mut bottom: USize = by;
                if bx < ax { left = bx; right = ax; }
                if by < ay { top = by; bottom = ay; }
                if left != 0 { left = left-1; }
                if top != 0 { top = top-1; }
                if right+1 < frame.width { right = right+1; }
                if bottom+1 < frame.height { bottom = bottom+1; }
                let code: U32 = U32(0x40000000) | cast<U32>((ax-left)+32*(ay-top)+1024*(bx-left)+32768*(by-top));
                ak_paint_quad(&mut frame.paint,left,top,right-left+1,bottom-top+1,color,code);
            }
            ax = bx;
            ay = by;
        }
    }

    fn ak_line(frame: &mut AkFrameBuffer, x: F32, y: F32, a: F32, b: F32, color: U32) -> Unit {
        let length: F32 = ceil(ak_geo_max_scalar(abs(a-x),abs(b-y)));
        if !is_finite(length) || length > 65536.0 { return; }
        if frame.paint.active && (color >> 24) == 255 {
            ak_paint_stroke(frame,x,y,a-x,b-y,length,color);
            return;
        }
        for i in 0..cast<USize>(length)+1 {
            let t: F32 = cast<F32>(i)/ak_geo_max_scalar(length,1.0);
            ak_pixel(frame,cast<I32>(floor(x+(a-x)*t+0.5)),cast<I32>(floor(y+(b-y)*t+0.5)),color);
        }
    }

    fn ak_ui_blend(dst: U32, src: U32, alpha: U32) -> U32 {
        let inverse: U32 = 255-alpha;
        let rb: U32 = ((dst & 0x00ff00ff)*inverse+(src & 0x00ff00ff)*alpha+0x00800080);
        let g: U32 = (dst & 0x0000ff00)*inverse+(src & 0x0000ff00)*alpha+0x00008000;
        return U32(0xff000000) | (((rb+((rb >> 8) & 0x00ff00ff)) >> 8) & 0x00ff00ff) |
            (((g+((g >> 8) & 0x0000ff00)) >> 8) & 0x0000ff00);
    }

    fn ak_ui_glyph(canvas: &mut AkCanvas, cp: U32, size: U32) -> USize {
        let key: U32 = cp | (size << 21);
        let index: USize = cast<USize>(wrapping_mul(key,U32(2654435761)) >> 21);
        if canvas.glyphs[index].key != key {
            canvas.glyphs[index] = AkGlyphSlot(key,font_glyph(&canvas.face,cp,size));
        }
        return index;
    }
}
