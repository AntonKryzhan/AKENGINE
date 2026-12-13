module ak.ui_layout
import ak.painter
import ak.typing
import ak.hierarchy

native {
    record AkUiBox repr(C) {
        rect: AkRect; clip: AkRect; content: AkRect; scale: F32; opacity: F32;
        shown: Bool; enabled: Bool; parent: USize;
        count: USize; next: USize; fixed: F32; weights: F32; cursor: F32;
    }
    record AkUiLayer repr(C) {
        pixels: Buffer<U32>; width: USize; height: USize; stride: USize; bounds: AkRect; serial: U64;
    }
    record AkHud repr(C) {
        boxes: Buffer<AkUiBox>; layer: AkUiLayer; paint: Buffer<AkCanvas>;
        count: USize; revision: U64; document: U64; invalid: Bool; dirty: Bool; playing: Bool;
        hover: USize; capture: USize; focus: USize; held: U64; caret: AkCaret;
        events: U64; last_code: U32; dropped: U64;
    }

    fn ak_ui_min(a: I32, b: I32) -> I32 { if a < b { return a; } return b; }
    fn ak_ui_max(a: I32, b: I32) -> I32 { if a > b { return a; } return b; }
    fn ak_ui_round(x: F32) -> I32 {
        return cast<I32>(floor(ak_geo_max_scalar(-10000000.0,ak_geo_min_scalar(10000000.0,x))+0.5));
    }
    fn ak_ui_clip(a: AkRect, b: AkRect) -> AkRect {
        let x: I32 = ak_ui_max(a.x,b.x); let y: I32 = ak_ui_max(a.y,b.y);
        return AkRect(x,y,ak_ui_max(0,ak_ui_min(a.x+a.w,b.x+b.w)-x),ak_ui_max(0,ak_ui_min(a.y+a.h,b.y+b.h)-y));
    }
    fn ak_ui_inset(r: AkRect, pad: I32) -> AkRect {
        return AkRect(r.x+pad,r.y+pad,ak_ui_max(0,r.w-2*pad),ak_ui_max(0,r.h-2*pad));
    }
    fn ak_ui_limit(v: F32, low: F32, high: F32) -> F32 {
        if high > 0.0 && v > high { return high; }
        return ak_geo_max_scalar(low,v);
    }

    fn ak_ui_scale(u: AkWidget, r: AkRect) -> F32 {
        let sx: F32 = cast<F32>(r.w)/u.w;
        let sy: F32 = cast<F32>(r.h)/u.h;
        if u.fit == 1 { return 1.0; }
        if u.fit == 2 { return sx; }
        if u.fit == 3 { return sy; }
        if u.fit == 4 { return ak_geo_max_scalar(sx,sy); }
        return ak_geo_min_scalar(sx,sy);
    }

    fn ak_ui_anchor(u: AkWidget, r: AkRect, scale: F32) -> AkRect {
        let width: F32 = cast<F32>(r.w); let height: F32 = cast<F32>(r.h);
        let dx: F32 = (u.right-u.left)*width; let dy: F32 = (u.bottom-u.top)*height;
        let w: F32 = ak_ui_limit(dx+u.w*scale,u.min_w*scale,u.max_w*scale);
        let h: F32 = ak_ui_limit(dy+u.h*scale,u.min_h*scale,u.max_h*scale);
        let x: F32 = cast<F32>(r.x)+u.left*width+u.x*scale+(dx-w)*u.pivot_x;
        let y: F32 = cast<F32>(r.y)+u.top*height+u.y*scale+(dy-h)*u.pivot_y;
        return AkRect(ak_ui_round(x),ak_ui_round(y),ak_ui_max(0,ak_ui_round(x+w)-ak_ui_round(x)),
            ak_ui_max(0,ak_ui_round(y+h)-ak_ui_round(y)));
    }

    fn ak_ui_flow(box_: &mut AkUiBox, parent: AkWidget, u: AkWidget) -> AkRect {
        let r: AkRect = box_.content;
        let s: F32 = box_.scale;
        let gap: F32 = parent.gap*s;
        let i: USize = box_.next;
        box_.next = i+1;
        if parent.flow == 3 {
            let columns: USize = cast<USize>(parent.columns);
            let rows: USize = (box_.count+columns-1)/columns;
            let col: F32 = cast<F32>(i%columns); let row: F32 = cast<F32>(i/columns);
            let dx: F32 = (cast<F32>(r.w)+gap)/cast<F32>(columns);
            let dy: F32 = (cast<F32>(r.h)+gap)/cast<F32>(rows);
            let x: I32 = ak_ui_round(col*dx); let y: I32 = ak_ui_round(row*dy);
            return AkRect(r.x+x,r.y+y,ak_ui_max(0,ak_ui_round((col+1.0)*dx-gap)-x),ak_ui_max(0,ak_ui_round((row+1.0)*dy-gap)-y));
        }
        let horizontal: Bool = parent.flow == 1;
        let mut available: F32 = cast<F32>(r.h);
        let mut extent: F32 = ak_ui_limit(u.h,u.min_h,u.max_h)*s;
        if horizontal { available = cast<F32>(r.w); extent = ak_ui_limit(u.w,u.min_w,u.max_w)*s; }
        if u.weight > 0.0 {
            let space: F32 = ak_geo_max_scalar(0.0,available-s*box_.fixed-gap*cast<F32>(box_.count-1));
            let extra: F32 = space*u.weight/box_.weights;
            extent = ak_ui_limit(u.min_h*s+extra,u.min_h*s,u.max_h*s);
            if horizontal { extent = ak_ui_limit(u.min_w*s+extra,u.min_w*s,u.max_w*s); }
        }
        let begin: I32 = ak_ui_round(box_.cursor);
        let end: I32 = ak_ui_round(box_.cursor+extent);
        box_.cursor = box_.cursor+extent+gap;
        if horizontal { return AkRect(r.x+begin,r.y,end-begin,r.h); }
        return AkRect(r.x,r.y+begin,r.w,end-begin);
    }

    fn ak_ui_live(hud: &AkHud, key: USize) -> Bool {
        return key != 0 && key < len(&hud.boxes) && hud.boxes[key].shown && hud.boxes[key].enabled;
    }

    fn ak_ui_layout(hud: &mut AkHud, world: &AkWorld, width: USize, height: USize, document: U64, play: Bool) -> Bool {
        if width == 0 || height == 0 || width > 32768 || height > 32768 || width*height > 33554432 { return false; }
        if !hud.invalid && hud.revision == world.ui_revision && hud.document == document && hud.playing == play &&
            hud.layer.width == width && hud.layer.height == height && len(&hud.boxes) == len(&world.entities)+1 { return true; }
        if hud.document != document || hud.playing != play {
            hud.focus = 0; hud.hover = 0; hud.capture = 0; hud.held = 0; hud.caret = zero<AkCaret>();
        }
        let rebuild: Bool = hud.count != len(&world.widgets) || hud.document != document || len(&hud.boxes) != len(&world.entities)+1;
        hud.count = len(&world.widgets);
        hud.invalid = false; hud.dirty = true; hud.playing = play; hud.document = document;
        hud.revision = world.ui_revision; hud.layer.width = width; hud.layer.height = height;
        if rebuild { resize(&mut hud.boxes,0); }
        resize(&mut hud.boxes,len(&world.entities)+1);
        let screen: AkRect = AkRect(0,0,cast<I32>(width),cast<I32>(height));
        {
            let root: &mut AkUiBox = &mut hud.boxes[0];
            *root = zero<AkUiBox>(); root.rect = screen; root.clip = screen; root.content = screen;
            root.scale = 1.0; root.opacity = 1.0; root.shown = true; root.enabled = true;
        }
        // First pass measures fixed and flexible children in unscaled canvas units.
        for i in 0..len(&world.widgets) {
            let key: USize = cast<USize>(world.widgets[i]);
            let e: &AkEntity = &world.entities[key-1];
            let u: AkWidget = e.widget;
            hud.boxes[key] = zero<AkUiBox>();
            let parent: USize = cast<USize>(e.family.parent.index);
            if parent == 0 || world.entities[parent-1].widget.kind == 0 { continue; }
            hud.boxes[key].parent = parent;
            if (u.flags & 1) == 0 { continue; }
            let p: &mut AkUiBox = &mut hud.boxes[parent];
            p.count = p.count+1; p.weights = p.weights+u.weight;
            let horizontal: Bool = world.entities[parent-1].widget.flow == 1;
            if horizontal {
                if u.weight > 0.0 { p.fixed = p.fixed+u.min_w; }
                else { p.fixed = p.fixed+ak_ui_limit(u.w,u.min_w,u.max_w); }
            } else {
                if u.weight > 0.0 { p.fixed = p.fixed+u.min_h; }
                else { p.fixed = p.fixed+ak_ui_limit(u.h,u.min_h,u.max_h); }
            }
        }
        for i in 0..len(&world.widgets) {
            let key: USize = cast<USize>(world.widgets[i]);
            let u: AkWidget = world.entities[key-1].widget;
            let parent: USize = hud.boxes[key].parent;
            let p: AkUiBox = hud.boxes[parent];
            if !p.shown || (u.flags & 1) == 0 { continue; }
            let mut factor: F32 = p.scale;
            let mut r: AkRect = zero<AkRect>();
            let mut clip: AkRect = p.clip;
            let mut owner: AkWidget = zero<AkWidget>();
            if parent != 0 {
                owner = world.entities[parent-1].widget;
                if (owner.flags & 4) != 0 { clip = ak_ui_clip(clip,p.rect); }
            }
            if u.kind == 1 { r = screen; factor = ak_ui_scale(u,screen); }
            else if owner.flow == 0 { r = ak_ui_anchor(u,p.content,factor); }
            else { r = ak_ui_flow(&mut hud.boxes[parent],owner,u); }
            let box_: &mut AkUiBox = &mut hud.boxes[key];
            box_.scale = factor; box_.rect = r; box_.clip = clip;
            box_.content = ak_ui_inset(r,ak_ui_round(u.padding*factor));
            box_.enabled = p.enabled && (u.flags & 2) != 0;
            box_.opacity = p.opacity*u.opacity;
            if p.enabled && !box_.enabled { box_.opacity = box_.opacity*0.46; }
            box_.shown = r.w > 0 && r.h > 0 && clip.w > 0 && clip.h > 0 && box_.opacity > 0.0;
        }
        if !ak_ui_live(&*hud,hud.focus) { hud.focus = 0; hud.held = 0; }
        else {
            let bytes: &Buffer<U8> = &world.entities[hud.focus-1].caption;
            if hud.caret.at > len(bytes) || hud.caret.anchor > len(bytes) ||
                (hud.caret.at < len(bytes) && (bytes[hud.caret.at] & 192) == 128) ||
                (hud.caret.anchor < len(bytes) && (bytes[hud.caret.anchor] & 192) == 128) {
                hud.caret = AkCaret(len(bytes),len(bytes));
            }
        }
        if !ak_ui_live(&*hud,hud.capture) { hud.capture = 0; }
        if !ak_ui_live(&*hud,hud.hover) { hud.hover = 0; }
        return true;
    }

    fn ak_ui_pick(hud: &AkHud, world: &AkWorld, x: I32, y: I32, design: Bool) -> USize {
        for i in 0..len(&world.widgets) {
            let key: USize = cast<USize>(world.widgets[len(&world.widgets)-1-i]);
            let u: AkWidget = world.entities[key-1].widget;
            let box_: AkUiBox = hud.boxes[key];
            if !box_.shown || !ak_rect_hit(box_.clip,x,y) || !ak_rect_hit(box_.rect,x,y) { continue; }
            if design || (box_.enabled && ak_widget_interactive(u.kind)) { return key; }
            if (u.flags & 16) != 0 || ak_widget_interactive(u.kind) { return key; }
        }
        return 0;
    }
}
