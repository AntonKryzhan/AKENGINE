module ak.ui_paint
import ak.ui_layout

native {
    record AkUiLine repr(C) { start: USize; end: USize; width: I32; }
    fn ak_ui_tint(color: U32, opacity: F32) -> U32 {
        return (color & 0x00ffffff) | (cast<U32>(floor(cast<F32>(color >> 24)*opacity+0.5)) << 24);
    }

    // Straight alpha is shared by the software compositor and the final Vulkan pass.
    fn ak_ui_over(dst: U32, src: U32) -> U32 {
        let a: U32 = src >> 24;
        if a == 0 { return dst; }
        if a == 255 || dst >> 24 == 0 { return src; }
        if dst >> 24 == 255 { return ak_ui_blend(dst,src,a); }
        let b: U32 = ((dst >> 24)*(255-a)+127)/255;
        let sum: U32 = a+b;
        let r: U32 = (((src >> 16) & 255)*a+((dst >> 16) & 255)*b+sum/2)/sum;
        let g: U32 = (((src >> 8) & 255)*a+((dst >> 8) & 255)*b+sum/2)/sum;
        let blue: U32 = ((src & 255)*a+(dst & 255)*b+sum/2)/sum;
        return (sum << 24) | (r << 16) | (g << 8) | blue;
    }

    fn ak_ui_corner(radius: I32, edge: I32) -> I32 {
        if edge >= radius || radius == 0 { return 0; }
        let r: F32 = cast<F32>(radius);
        let d: F32 = r-cast<F32>(edge)-0.5;
        return ak_ui_round(r-sqrt(ak_geo_max_scalar(0.0,r*r-d*d)));
    }

    fn ak_ui_fill(layer: &mut AkUiLayer, rect: AkRect, clip: AkRect, radius: I32, border: I32, color: U32, edge: U32) -> Unit {
        if (color >> 24) == 0 && (border == 0 || (edge >> 24) == 0) { return; }
        let r: AkRect = ak_ui_clip(clip,rect);
        if r.w == 0 || r.h == 0 { return; }
        let round: I32 = ak_ui_min(radius,ak_ui_min(rect.w,rect.h)/2);
        for j in 0..cast<USize>(r.h) {
            let y: I32 = r.y+cast<I32>(j);
            let d: I32 = ak_ui_min(y-rect.y,rect.y+rect.h-1-y);
            let cut: I32 = ak_ui_corner(round,d);
            let x0: I32 = ak_ui_max(r.x,rect.x+cut);
            let x1: I32 = ak_ui_min(r.x+r.w,rect.x+rect.w-cut);
            if x1 <= x0 { continue; }
            let mut inside: I32 = cut;
            if border > 0 {
                inside = rect.w;
                if d >= border { inside = border+ak_ui_corner(ak_ui_max(0,round-border),d-border); }
            }
            let base: USize = cast<USize>(y)*layer.width;
            for x in cast<USize>(x0)..cast<USize>(x1) {
                let mut src: U32 = color;
                if cast<I32>(x) < rect.x+inside || cast<I32>(x) >= rect.x+rect.w-inside { src = edge; }
                layer.pixels[base+x] = ak_ui_over(layer.pixels[base+x],src);
            }
        }
    }

    fn ak_ui_lines(paint: &mut AkCanvas, text: Slice<U8>, size: U32, limit: I32, wrap: Bool) -> Buffer<AkUiLine> {
        let mut lines: Buffer<AkUiLine> = buffer<AkUiLine>(0);
        let mut pos: USize = 0;
        while pos < len(text) {
            let start: USize = pos;
            let mut stop: USize = pos;
            let mut space: USize = pos;
            let mut before: I32 = 0;
            let mut pen: I32 = 0;
            while pos < len(text) {
                let unit: Utf8Step = utf8_next(text,pos);
                if unit.codepoint == 10 { pos = unit.next; break; }
                let index: USize = ak_ui_glyph(paint,unit.codepoint,size);
                let advance: I32 = paint.glyphs[index].glyph.advance64;
                if unit.codepoint == 32 { space = pos; before = pen; }
                if wrap && pos > start && (pen+advance+32)/64 > limit {
                    if space > start { stop = space; pos = space+1; pen = before; }
                    break;
                }
                pen = pen+advance; pos = unit.next; stop = pos;
            }
            push(&mut lines,AkUiLine(start,stop,(pen+32)/64));
        }
        if len(text) == 0 || text[len(text)-1] == 10 { push(&mut lines,AkUiLine(len(text),len(text),0)); }
        return move lines;
    }

    fn ak_ui_origin(paint: &mut AkCanvas, r: AkRect, line: AkUiLine, u: AkWidget, size: U32,
                    text: Slice<U8>, editing: Bool, caret: AkCaret) -> I32 {
        if line.width <= r.w { return r.x+(r.w-line.width)*cast<I32>(u.align%3)/2; }
        if !editing { return r.x; }
        let mut pixels: I32 = 0;
        let mut b: USize = line.start;
        while b < line.end && b < caret.at {
            let step: Utf8Step = utf8_next(text,b);
            let glyph: USize = ak_ui_glyph(paint,step.codepoint,size);
            pixels = pixels+paint.glyphs[glyph].glyph.advance64; b = step.next;
        }
        return r.x-ak_ui_max(0,(pixels+32)/64+2-r.w);
    }

    fn ak_ui_hit_text(paint: &mut AkCanvas, b: AkUiBox, e: &AkEntity, x: I32, y: I32, caret: AkCaret) -> USize {
        let r: AkRect = b.content;
        let u: AkWidget = e.widget;
        let size: U32 = cast<U32>(ak_ui_max(1,ak_ui_min(256,ak_ui_round(u.size*b.scale))));
        let text: Slice<U8> = slice(&e.caption,0,len(&e.caption));
        let lines: Buffer<AkUiLine> = ak_ui_lines(paint,text,size,r.w,false);
        let pitch: I32 = cast<I32>(size)+(cast<I32>(size)+3)/4;
        let block: I32 = (cast<I32>(len(&lines))-1)*pitch+cast<I32>(size);
        let y0: I32 = r.y+ak_ui_max(0,r.h-block)*cast<I32>(u.align/3)/2;
        let row: I32 = ak_ui_max(0,ak_ui_min(cast<I32>(len(&lines))-1,(y-y0)/pitch));
        let line: AkUiLine = lines[cast<USize>(row)];
        let origin: I32 = ak_ui_origin(paint,r,line,u,size,text,true,caret);
        let mut pos: USize = line.start;
        let mut pen: I32 = 0;
        while pos < line.end {
            let step: Utf8Step = utf8_next(text,pos);
            let glyph: USize = ak_ui_glyph(paint,step.codepoint,size);
            let dx: I32 = paint.glyphs[glyph].glyph.advance64;
            if x < origin+(pen+dx/2+32)/64 { break; }
            pen = pen+dx; pos = step.next;
        }
        return pos;
    }

    fn ak_ui_string(paint: &mut AkCanvas, layer: &mut AkUiLayer, r: AkRect, clip: AkRect,
                     u: AkWidget, size: U32, color: U32, text: Slice<U8>, editing: Bool, caret: AkCaret) -> Unit {
        let area: AkRect = ak_ui_clip(r,clip);
        if area.w == 0 || area.h == 0 || (len(text) == 0 && !editing) { return; }
        let lines: Buffer<AkUiLine> = ak_ui_lines(paint,text,size,r.w,(u.flags & 8) != 0 && u.kind != 8);
        let pitch: I32 = cast<I32>(size)+(cast<I32>(size)+3)/4;
        let block: I32 = (cast<I32>(len(&lines))-1)*pitch+cast<I32>(size);
        let mut y0: I32 = r.y+(r.h-block)*cast<I32>(u.align/3)/2;
        if block > r.h { y0 = r.y; }
        for i in 0..len(&lines) {
            let line: AkUiLine = lines[i];
            let y: I32 = y0+cast<I32>(i)*pitch;
            if y+pitch < area.y || y >= area.y+area.h { continue; }
            let origin: I32 = ak_ui_origin(paint,r,line,u,size,text,editing,caret);
            let mut pos: USize = line.start;
            let mut pen: I32 = 0;
            while pos <= line.end {
                let x: I32 = origin+(pen+32)/64;
                if editing && caret.at == pos {
                    ak_ui_fill(layer,AkRect(ak_ui_min(x,r.x+r.w-2),y,2,cast<I32>(size)),area,0,0,color,0);
                }
                if pos == line.end || x >= area.x+area.w { break; }
                let unit: Utf8Step = utf8_next(text,pos);
                let id: USize = ak_ui_glyph(paint,unit.codepoint,size);
                let g: &FontGlyph = &paint.glyphs[id].glyph;
                if editing && ((pos >= caret.at && pos < caret.anchor) || (pos >= caret.anchor && pos < caret.at)) {
                    ak_ui_fill(layer,AkRect(x,y,(g.advance64+32)/64,cast<I32>(size)),area,0,0,0x775da6e8,0);
                }
                for j in 0..g.height {
                    let py: I32 = y+g.top+cast<I32>(j);
                    if py < area.y || py >= area.y+area.h { continue; }
                    for k in 0..g.width {
                        let px: I32 = x+g.left+cast<I32>(k);
                        if px < area.x || px >= area.x+area.w { continue; }
                        let a: U32 = (cast<U32>(g.coverage[j*g.width+k])*(color >> 24)+127)/255;
                        let at: USize = cast<USize>(py)*layer.width+cast<USize>(px);
                        if a != 0 { layer.pixels[at] = ak_ui_over(layer.pixels[at],(color & 0x00ffffff) | (a << 24)); }
                    }
                }
                pos = unit.next; pen = pen+g.advance64;
            }
        }
    }

    fn ak_ui_image(layer: &mut AkUiLayer, box_: AkUiBox, image: &AkTexture, fit: U32) -> Unit {
        if len(&image.levels) == 0 { return; }
        let mut r: AkRect = box_.content;
        if r.w <= 0 || r.h <= 0 { return; }
        let level: AkTextureLevel = image.levels[0];
        let sx: F32 = cast<F32>(r.w)/cast<F32>(level.width);
        let sy: F32 = cast<F32>(r.h)/cast<F32>(level.height);
        if fit != 1 {
            let mut s: F32 = ak_geo_min_scalar(sx,sy);
            if fit == 2 { s = sx; }
            if fit == 3 { s = sy; }
            if fit == 4 { s = ak_geo_max_scalar(sx,sy); }
            let w: I32 = ak_ui_round(cast<F32>(level.width)*s);
            let h: I32 = ak_ui_round(cast<F32>(level.height)*s);
            r = AkRect(r.x+(r.w-w)/2,r.y+(r.h-h)/2,w,h);
        }
        let clipped: AkRect = ak_ui_clip(ak_ui_clip(box_.clip,box_.content),r);
        if clipped.w == 0 || clipped.h == 0 { return; }
        for j in 0..cast<USize>(clipped.h) {
            let y: USize = cast<USize>(clipped.y)+j;
            let v: USize = (cast<USize>(clipped.y-r.y)+j)*level.height/cast<USize>(r.h);
            for k in 0..cast<USize>(clipped.w) {
                let u: USize = (cast<USize>(clipped.x-r.x)+k)*level.width/cast<USize>(r.w);
                let c: U32 = image.pixels[level.offset+v*level.width+u];
                let rgba: U32 = (c & 0xff00ff00) | ((c & 255) << 16) | ((c >> 16) & 255);
                let at: USize = y*layer.width+cast<USize>(clipped.x)+k;
                layer.pixels[at] = ak_ui_over(layer.pixels[at],ak_ui_tint(rgba,box_.opacity));
            }
        }
    }

    fn ak_ui_draw_widget(hud: &mut AkHud, key: USize, e: &AkEntity, library: &AkMeshLibrary) -> Unit {
        let b: AkUiBox = hud.boxes[key];
        if !b.shown { return; }
        let u: AkWidget = e.widget;
        let r: AkRect = b.rect;
        let clip: AkRect = ak_ui_clip(r,b.clip);
        if clip.w == 0 || clip.h == 0 { return; }
        if u.kind == 1 && u.background >> 24 == 0 && u.border == 0.0 && len(&e.caption) == 0 { return; }
        let old: AkRect = hud.layer.bounds;
        if old.w == 0 { hud.layer.bounds = clip; }
        else {
            let x: I32 = ak_ui_min(old.x,clip.x); let y: I32 = ak_ui_min(old.y,clip.y);
            hud.layer.bounds = AkRect(x,y,ak_ui_max(old.x+old.w,clip.x+clip.w)-x,ak_ui_max(old.y+old.h,clip.y+clip.h)-y);
        }
        let radius: I32 = ak_ui_round(u.radius*b.scale);
        let mut stroke: I32 = ak_ui_round(u.border*b.scale);
        let mut edge: U32 = u.stroke;
        let mut bg: U32 = u.background;
        if b.enabled && ak_widget_interactive(u.kind) {
            if hud.hover == key { bg = u.hover; }
            if hud.capture == key || (hud.held != 0 && hud.focus == key) { bg = u.pressed; }
            if hud.focus == key { edge = u.accent; stroke = ak_ui_max(stroke,2); }
        }
        ak_ui_fill(&mut hud.layer,r,clip,radius,stroke,ak_ui_tint(bg,b.opacity),ak_ui_tint(edge,b.opacity));
        let mut label: AkRect = b.content;
        let ink: U32 = ak_ui_tint(u.foreground,b.opacity);
        let accent: U32 = ak_ui_tint(u.accent,b.opacity);
        let fraction: F32 = (u.value-u.low)/(u.high-u.low);
        if u.kind == 9 {
            if key <= len(&library.ui_images) {
                let index: USize = library.ui_images[key-1];
                if index != 0 && index < len(&library.textures) { ak_ui_image(&mut hud.layer,b,&library.textures[index],u.fit); }
            }
            return;
        }
        if u.kind == 5 {
            let d: I32 = ak_ui_min(label.h,ak_ui_min(label.w,ak_ui_max(6,ak_ui_round(u.size*b.scale))));
            let mark: AkRect = AkRect(label.x,label.y+(label.h-d)/2,d,d);
            ak_ui_fill(&mut hud.layer,mark,clip,d/5,2,0,accent);
            if fraction >= 0.5 { ak_ui_fill(&mut hud.layer,ak_ui_inset(mark,ak_ui_max(1,d/5)),clip,d/8,0,accent,0); }
            label.x = label.x+d+8; label.w = label.w-d-8;
        }
        if u.kind == 6 || u.kind == 7 {
            let bar: AkRect = ak_ui_inset(r,stroke);
            let mut thumb: I32 = 0;
            if u.kind == 6 { thumb = ak_ui_min(bar.h,bar.w); }
            let x: I32 = ak_ui_round(fraction*cast<F32>(bar.w-thumb));
            ak_ui_fill(&mut hud.layer,AkRect(bar.x,bar.y,x+thumb/2,bar.h),clip,radius,0,accent,0);
            if thumb > 0 { ak_ui_fill(&mut hud.layer,AkRect(bar.x+x,bar.y,thumb,bar.h),clip,thumb/2,0,ink,0); }
        }
        if len(&e.caption) == 0 && u.kind != 8 { return; }
        if len(&hud.paint) == 0 { push(&mut hud.paint,ak_canvas_new()); }
        let size: U32 = cast<U32>(ak_ui_max(1,ak_ui_min(256,ak_ui_round(u.size*b.scale))));
        let caret: AkCaret = hud.caret;
        let editing: Bool = u.kind == 8 && hud.focus == key;
        ak_ui_string(&mut hud.paint[0],&mut hud.layer,label,clip,u,size,ink,slice(&e.caption,0,len(&e.caption)),editing,caret);
    }

    fn ak_ui_paint(hud: &mut AkHud, world: &AkWorld, library: &AkMeshLibrary) -> Unit {
        if !hud.dirty { return; }
        let total: USize = hud.layer.width*hud.layer.height;
        let old: AkRect = hud.layer.bounds;
        if len(&hud.layer.pixels) != total || hud.layer.stride != hud.layer.width {
            resize(&mut hud.layer.pixels,total);
            for i in 0..total { hud.layer.pixels[i] = 0; }
            hud.layer.stride = hud.layer.width;
        } else {
            for j in 0..cast<USize>(old.h) {
                let base: USize = (cast<USize>(old.y)+j)*hud.layer.width+cast<USize>(old.x);
                for i in 0..cast<USize>(old.w) { hud.layer.pixels[base+i] = 0; }
            }
        }
        hud.layer.bounds = zero<AkRect>();
        for i in 0..len(&world.widgets) {
            let key: USize = cast<USize>(world.widgets[i]);
            ak_ui_draw_widget(hud,key,&world.entities[key-1],library);
        }
        hud.layer.serial = wrapping_add(hud.layer.serial,U64(1)); hud.dirty = false;
    }

    fn ak_ui_compose(frame: &mut AkFrameBuffer, layer: &AkUiLayer, x: I32, y: I32) -> Unit {
        let b: AkRect = layer.bounds;
        if b.w <= 0 || b.h <= 0 || x < 0 || y < 0 || cast<USize>(x)+layer.width > frame.width ||
            cast<USize>(y)+layer.height > frame.height { return; }
        if frame.paint.active {
            ak_paint_image(&mut frame.paint,cast<USize>(x+b.x),cast<USize>(y+b.y),cast<USize>(b.w),cast<USize>(b.h),
                &layer.pixels,cast<USize>(b.y)*layer.width+cast<USize>(b.x),layer.width);
            return;
        }
        for j in cast<USize>(b.y)..cast<USize>(b.y+b.h) {
            let start: USize = (cast<USize>(y)+j)*frame.width+cast<USize>(x);
            for i in cast<USize>(b.x)..cast<USize>(b.x+b.w) {
                let src: U32 = layer.pixels[j*layer.width+i];
                if src >> 24 == 0 { continue; }
                frame.pixels[start+i] = ak_ui_over(frame.pixels[start+i],src);
            }
        }
    }
}
