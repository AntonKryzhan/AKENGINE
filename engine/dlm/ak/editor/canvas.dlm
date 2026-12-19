module ak.editor.canvas
import ak.painter
import ak.ui_paint

native {
    fn ak_paint_open(batch: &mut AkPaintBatch, vp: AkRect, view: &AkFrameBuffer) -> Unit {
        batch.active = true;
        resize(&mut batch.draws,0);
        resize(&mut batch.atlas,0);
        resize(&mut batch.glyphs,2048);
        for i in 0..2048 { batch.glyphs[i] = 0; }
        if view.paint.active {
            let offset: U32 = cast<U32>(vp.x+vp.y*65536);
            let count: USize = len(&view.paint.draws);
            resize(&mut batch.draws,count);
            for i in 0..count {
                batch.draws[i] = view.paint.draws[i];
                if i%4 == 0 { batch.draws[i] = batch.draws[i]+offset; }
            }
            return;
        }
        for j in 0..len(&view.paint.rows) {
            let span: U32 = view.paint.rows[j];
            if span == 0 { continue; }
            let x: USize = cast<USize>(span & 65535);
            let width: USize = cast<USize>(span >> 16)-x;
            ak_paint_image(batch,cast<USize>(vp.x)+x,cast<USize>(vp.y)+j,width,1,&view.pixels,j*view.width+x,view.width);
        }
    }

    // During live splitter resize, materialize the last viewport overlay once.
    // Its local commands are solid rectangles and strokes, with no atlas.
    fn ak_paint_freeze(view: &mut AkFrameBuffer) -> Unit {
        view.paint.active = false;
        let area: AkRect = AkRect(0,0,cast<I32>(view.width),cast<I32>(view.height));
        ak_rect(view,area,0);
        for i in 0..(len(&view.paint.draws)/4) {
            let xy: U32 = view.paint.draws[i*4];
            let wh: U32 = view.paint.draws[i*4+1];
            let color: U32 = view.paint.draws[i*4+2];
            let code: U32 = view.paint.draws[i*4+3];
            let x: U32 = xy & 65535;
            let y: U32 = xy >> 16;
            if code == 0 {
                ak_rect(view,AkRect(cast<I32>(x),cast<I32>(y),cast<I32>(wh & 65535),cast<I32>(wh >> 16)),color);
            } else {
                ak_line(view,cast<F32>(x+(code & 31)),cast<F32>(y+((code >> 5) & 31)),
                    cast<F32>(x+((code >> 10) & 31)),cast<F32>(y+((code >> 15) & 31)),color);
            }
        }
    }

    // Copy coverage once per glyph, even when a font-cache collision replaces
    // the original bitmap before this frame reaches the presentation queue.
    fn ak_paint_text(batch: &mut AkPaintBatch, slot: &AkGlyphSlot, index: USize, clip: AkRect,
        left: I32, top: I32, color: U32) -> Unit {
        let glyph: &FontGlyph = &slot.glyph;
        let x: I32 = ak_ui_max(clip.x,left);
        let y: I32 = ak_ui_max(clip.y,top);
        let w: I32 = ak_ui_min(clip.x+clip.w,left+cast<I32>(glyph.width))-x;
        let h: I32 = ak_ui_min(clip.y+clip.h,top+cast<I32>(glyph.height))-y;
        if w <= 0 || h <= 0 { return; }
        let stamp: U64 = batch.glyphs[index];
        let mut start: U32 = cast<U32>(stamp & U64(4294967295));
        if start == 0 || stamp >> 32 != cast<U64>(slot.key) {
            start = cast<U32>(len(&batch.atlas)*4+1);
            let count: USize = glyph.width*glyph.height;
            let mut i: USize = 0;
            while i+4 <= count {
                let word: U32 = cast<U32>(glyph.coverage[i]) | (cast<U32>(glyph.coverage[i+1]) << 8) |
                    (cast<U32>(glyph.coverage[i+2]) << 16) | (cast<U32>(glyph.coverage[i+3]) << 24);
                push(&mut batch.atlas,word);
                i = i+4;
            }
            if i < count {
                let mut tail: U32 = 0;
                for k in i..count { tail = tail | (cast<U32>(glyph.coverage[k]) << cast<U32>((k-i)*8)); }
                push(&mut batch.atlas,tail);
            }
            batch.glyphs[index] = (cast<U64>(slot.key) << 32) | cast<U64>(start);
        }
        let offset: USize = cast<USize>(y-top)*glyph.width+cast<USize>(x-left);
        let tint: U32 = (color & 0x00ffffff) | (cast<U32>(glyph.width) << 24);
        ak_paint_quad(batch,cast<USize>(x),cast<USize>(y),cast<USize>(w),cast<USize>(h),tint,start+cast<U32>(offset));
    }

    fn ak_ui_text(canvas: &mut AkCanvas, r: AkRect, bytes: Slice<U8>, size: U32, color: U32) -> I32 {
        if r.w <= 0 || r.h <= 0 { return 0; }
        let mut pen: I32 = 0;
        let mut pos: USize = 0;
        let y0: I32 = r.y+(r.h-cast<I32>(size))/2;
        let clip: AkRect = ak_ui_clip(r,AkRect(0,0,cast<I32>(canvas.frame.width),cast<I32>(canvas.frame.height)));
        while pos < len(bytes) && pen/64 < r.w {
            let step: Utf8Step = utf8_next(bytes,pos);
            let mut cp: U32 = step.codepoint;
            if step.valid { pos = step.next; }
            else { pos = pos+1; cp = 65533; }
            let at: USize = ak_ui_glyph(canvas,cp,size);
            let glyph: &FontGlyph = &canvas.glyphs[at].glyph;
            let x0: I32 = r.x+(pen+32)/64+glyph.left;
            if canvas.frame.paint.active && glyph.width <= 255 {
                ak_paint_text(&mut canvas.frame.paint,&canvas.glyphs[at],at,clip,x0,y0+glyph.top,color);
                pen = pen+glyph.advance64;
                continue;
            }
            for row in 0..glyph.height {
                let y: I32 = y0+glyph.top+cast<I32>(row);
                if y < r.y || y >= r.y+r.h || y < 0 || y >= cast<I32>(canvas.frame.height) { continue; }
                for col in 0..glyph.width {
                    let x: I32 = x0+cast<I32>(col);
                    if x < r.x || x >= r.x+r.w || x < 0 || x >= cast<I32>(canvas.frame.width) { continue; }
                    let alpha: U32 = cast<U32>(glyph.coverage[row*glyph.width+col]);
                    if alpha == 0 { continue; }
                    let slot: USize = cast<USize>(y)*canvas.frame.width+cast<USize>(x);
                    let ink: U32 = (color & 0x00ffffff) | (alpha << 24);
                    if canvas.frame.paint.active { ak_pixel(&mut canvas.frame,x,y,ink); }
                    else { canvas.frame.pixels[slot] = ak_ui_over(canvas.frame.pixels[slot],ink); }
                }
            }
            pen = pen+glyph.advance64;
        }
        return (pen+32)/64;
    }

    fn ak_label(canvas: &mut AkCanvas, r: AkRect, value: Utf8, color: U32) -> Unit {
        ak_ui_text(canvas,r,utf8_bytes(value),16,color);
    }

    fn ak_ui_button(canvas: &mut AkCanvas, r: AkRect, label: Utf8, active: Bool, enabled: Bool) -> Unit {
        let mut background: U32 = 0xff343b46;
        let mut color: U32 = 0xffdbe1ec;
        if active { background = 0xff285992; color = 0xffe7f2ff; }
        if !enabled { background = 0xff292e37; color = 0xff828c9d; }
        ak_rect(&mut canvas.frame,r,background);
        ak_ui_text(canvas,AkRect(r.x+6,r.y,r.w-8,r.h),utf8_bytes(label),15,color);
    }
}
