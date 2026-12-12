module ak.editor.canvas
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

    fn ak_pixel(frame: &mut AkFrameBuffer, x: I32, y: I32, color: U32) -> Unit {
        if x < 0 || y < 0 || cast<USize>(x) >= frame.width || cast<USize>(y) >= frame.height { return; }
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
        for y in cast<USize>(y0)..cast<USize>(y1) {
            let at: USize = y*frame.width;
            for x in cast<USize>(x0)..cast<USize>(x1) { frame.pixels[at+x] = color; }
        }
    }

    fn ak_line(frame: &mut AkFrameBuffer, x: F32, y: F32, a: F32, b: F32, color: U32) -> Unit {
        let length: F32 = ceil(ak_geo_max_scalar(abs(a-x),abs(b-y)));
        if !is_finite(length) || length > 65536.0 { return; }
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
                    canvas.frame.pixels[slot] = ak_ui_blend(canvas.frame.pixels[slot],color,alpha);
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
        let mut background: U32 = 0xff293443;
        let mut color: U32 = 0xffdce6f1;
        if active { background = 0xff126658; color = 0xffc7fff2; }
        if !enabled { background = 0xff202935; color = 0xff768494; }
        ak_rect(&mut canvas.frame,r,background);
        ak_label(canvas,AkRect(r.x+9,r.y,r.w-12,r.h),label,color);
    }
}
