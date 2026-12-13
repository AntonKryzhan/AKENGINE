module ak.widget
import ak.text
import std.native_binary

native {
    // Anchor endpoints are fractions of the parent. Offsets and padding are canvas units.
    record AkWidget repr(C) {
        kind: U32; flow: U32; columns: U32; fit: U32; align: U32; flags: U32; code: U32; channel: U32;
        background: U32; foreground: U32; accent: U32; hover: U32; pressed: U32; stroke: U32;
        x: F32; y: F32; w: F32; h: F32; left: F32; top: F32; right: F32; bottom: F32;
        pivot_x: F32; pivot_y: F32; min_w: F32; min_h: F32; max_w: F32; max_h: F32;
        weight: F32; padding: F32; gap: F32; size: F32; radius: F32; border: F32; opacity: F32;
        value: F32; low: F32; high: F32; step: F32;
    }

    fn ak_widget_name(kind: U32) -> Utf8 {
        let names: Array<Utf8,10> = array<Array<Utf8,10>>("None","Canvas","Panel","Text","Button","Toggle","Slider","Progress","Input","Image");
        return names[cast<USize>(kind)];
    }

    fn ak_widget_interactive(kind: U32) -> Bool { return (kind >= 4 && kind <= 6) || kind == 8; }

    fn ak_widget_default(kind: U32) -> AkWidget {
        let mut u: AkWidget = zero<AkWidget>();
        u.kind = kind; u.columns = 2; u.align = 4;
        u.left = 0.5; u.top = 0.5; u.right = 0.5; u.bottom = 0.5;
        u.pivot_x = 0.5; u.pivot_y = 0.5;
        u.w = 220.0; u.h = 52.0; u.size = 21.0; u.padding = 8.0; u.gap = 10.0;
        u.radius = 8.0; u.opacity = 1.0; u.high = 1.0;
        // visible, enabled, clip descendants, wrap, block pointer, extended events
        u.flags = 3; u.background = 0xff24354b; u.foreground = 0xfff1f6fc; u.stroke = 0xff58708b;
        u.accent = 0xff5fe2bc; u.hover = 0xff355372; u.pressed = 0xff172c42;
        if kind == 1 {
            u.w = 1280.0; u.h = 720.0; u.padding = 0.0; u.background = 0; u.radius = 0.0; u.flags = 7;
        } else if kind == 2 {
            u.w = 420.0; u.h = 310.0; u.padding = 18.0; u.background = 0xf21a2537; u.flags = 7; u.radius = 14.0;
        } else if kind == 3 {
            u.w = 320.0; u.h = 62.0; u.size = 26.0; u.background = 0; u.padding = 0.0; u.flags = 11;
        } else if kind == 4 {
            u.background = 0xff137966; u.hover = 0xff209882; u.pressed = 0xff095749;
        } else if kind == 5 || kind == 8 {
            u.align = 3; u.border = 1.0;
        } else if kind == 6 || kind == 7 {
            u.h = 26.0; u.value = 0.5; u.padding = 0.0; u.radius = 13.0;
        } else if kind == 9 { u.w = 128.0; u.h = 128.0; u.background = 0; u.padding = 0.0; u.radius = 0.0; }
        return u;
    }

    fn ak_widget_utf8(text: Slice<U8>) -> Bool {
        if len(text) > 16384 { return false; }
        let mut i: USize = 0;
        while i < len(text) {
            let code: Utf8Step = utf8_next(text,i);
            if !code.valid || (code.codepoint < 32 && code.codepoint != 10 && code.codepoint != 9) { return false; }
            i = code.next;
        }
        return true;
    }

    fn ak_widget_numbers(u: AkWidget) -> Array<F32,25> {
        return array<Array<F32,25>>(
            u.x,u.y,u.w,u.h,u.left,u.top,u.right,
            u.bottom,u.pivot_x,u.pivot_y,u.min_w,u.min_h,u.max_w,u.max_h,
            u.weight,u.padding,u.gap,u.size,u.radius,u.border,u.opacity,
            u.value,u.low,u.high,u.step);
    }

    fn ak_widget_number(u: &mut AkWidget, index: USize, value: F32) -> Unit {
        if index == 0 { u.x = value; return; }
        if index == 1 { u.y = value; return; }
        if index == 2 { u.w = value; return; }
        if index == 3 { u.h = value; return; }
        if index == 4 { u.left = value; return; }
        if index == 5 { u.top = value; return; }
        if index == 6 { u.right = value; return; }
        if index == 7 { u.bottom = value; return; }
        if index == 8 { u.pivot_x = value; return; }
        if index == 9 { u.pivot_y = value; return; }
        if index == 10 { u.min_w = value; return; }
        if index == 11 { u.min_h = value; return; }
        if index == 12 { u.max_w = value; return; }
        if index == 13 { u.max_h = value; return; }
        if index == 14 { u.weight = value; return; }
        if index == 15 { u.padding = value; return; }
        if index == 16 { u.gap = value; return; }
        if index == 17 { u.size = value; return; }
        if index == 18 { u.radius = value; return; }
        if index == 19 { u.border = value; return; }
        if index == 20 { u.opacity = value; return; }
        if index == 21 { u.value = value; return; }
        if index == 22 { u.low = value; return; }
        if index == 23 { u.high = value; return; }
        if index == 24 { u.step = value; return; }
    }

    fn ak_widget_options(u: AkWidget) -> Array<U32,13> {
        return array<Array<U32,13>>(
            u.flow,u.columns,u.fit,u.align,u.flags,u.code,u.channel,
            u.background,u.foreground,u.accent,u.hover,u.pressed,u.stroke);
    }

    fn ak_widget_option(u: &mut AkWidget, index: USize, value: U32) -> Unit {
        if index == 0 { u.flow = value; return; }
        if index == 1 { u.columns = value; return; }
        if index == 2 { u.fit = value; return; }
        if index == 3 { u.align = value; return; }
        if index == 4 { u.flags = value; return; }
        if index == 5 { u.code = value; return; }
        if index == 6 { u.channel = value; return; }
        if index == 7 { u.background = value; return; }
        if index == 8 { u.foreground = value; return; }
        if index == 9 { u.accent = value; return; }
        if index == 10 { u.hover = value; return; }
        if index == 11 { u.pressed = value; return; }
        if index == 12 { u.stroke = value; return; }
    }

    fn ak_widget_valid(u: AkWidget) -> Bool {
        if u.kind == 0 || u.kind > 9 || u.flow > 3 || u.columns == 0 || u.columns > 256 || u.fit > 4 ||
            u.align > 8 || u.flags > 63 || u.channel > 255 { return false; }
        let fields: Array<F32,25> = ak_widget_numbers(u);
        for i in 0..len(&fields) {
            if !is_finite(fields[i]) || abs(fields[i]) > 1000000.0 { return false; }
            if i >= 4 && i <= 9 && (fields[i] < 0.0 || fields[i] > 1.0) { return false; }
            if i >= 10 && i <= 20 && fields[i] < 0.0 { return false; }
        }
        if u.kind == 1 && (u.w < 1.0 || u.h < 1.0 || u.w > 65536.0 || u.h > 65536.0) { return false; }
        return u.left <= u.right && u.top <= u.bottom && (u.max_w == 0.0 || u.max_w >= u.min_w) &&
            (u.max_h == 0.0 || u.max_h >= u.min_h) && u.size >= 1.0 && u.size <= 512.0 && u.opacity <= 1.0 &&
            u.low < u.high && u.value >= u.low && u.value <= u.high && u.step >= 0.0;
    }
}
