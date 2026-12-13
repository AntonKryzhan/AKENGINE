module ak.editor.canvas
import ak.painter
import ak.ui_paint

native {
    fn ak_ui_text(canvas: &mut AkCanvas, r: AkRect, bytes: Slice<U8>, size: U32, color: U32) -> I32 {
        if r.w <= 0 || r.h <= 0 { return 0; }
        let mut pen: I32 = 0;
        let mut pos: USize = 0;
        let y0: I32 = r.y+(r.h-cast<I32>(size))/2;
        while pos < len(bytes) && pen/64 < r.w {
            let step: Utf8Step = utf8_next(bytes,pos);
            let mut cp: U32 = step.codepoint;
            if step.valid { pos = step.next; }
            else { pos = pos+1; cp = 65533; }
            let at: USize = ak_ui_glyph(canvas,cp,size);
            let glyph: &FontGlyph = &canvas.glyphs[at].glyph;
            let x0: I32 = r.x+(pen+32)/64+glyph.left;
            for row in 0..glyph.height {
                let y: I32 = y0+glyph.top+cast<I32>(row);
                if y < r.y || y >= r.y+r.h || y < 0 || y >= cast<I32>(canvas.frame.height) { continue; }
                for col in 0..glyph.width {
                    let x: I32 = x0+cast<I32>(col);
                    if x < r.x || x >= r.x+r.w || x < 0 || x >= cast<I32>(canvas.frame.width) { continue; }
                    let alpha: U32 = cast<U32>(glyph.coverage[row*glyph.width+col]);
                    if alpha == 0 { continue; }
                    let slot: USize = cast<USize>(y)*canvas.frame.width+cast<USize>(x);
                    canvas.frame.pixels[slot] = ak_ui_over(canvas.frame.pixels[slot],(color & 0x00ffffff) | (alpha << 24));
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
