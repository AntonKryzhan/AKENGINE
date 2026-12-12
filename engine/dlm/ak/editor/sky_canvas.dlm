module ak.editor.sky_canvas
import ak.editor.land_canvas

native {
    fn ak_sky_button(vp: AkRect) -> AkRect { return AkRect(vp.x+126,vp.y+7,62,26); }
    fn ak_sky_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+157,vp.y+81+cast<I32>(i)*29,81,25);
    }

    fn ak_post_button(vp: AkRect) -> AkRect { return AkRect(vp.x+193,vp.y+7,85,26); }

    fn ak_post_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        ak_rect(&mut canvas.frame,AkRect(x,y,269,304),0xff101b26);
        ak_ui_button(canvas,AkRect(x+6,y+6,91,28),"HDR",p.enabled,true);
        ak_ui_button(canvas,AkRect(x+101,y+6,74,28),"Color",app.sky_page==1,true);
        let labels: Array<Utf8,16> = array<Array<Utf8,16>>("Exposure EV","Tone curve","Bloom","Threshold","Knee","Saturation",
            "Contrast","Vignette","SSAO","AO radius","Indirect","SSR","Trace range","TAA weight","Focus (m)","Blur (px)");
        for i in 0..8 {
            let idx: USize = (app.sky_page-1)*8+i;
            let r: AkRect = ak_sky_control(vp,i);
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(p.values[idx]),true);
            ak_ui_text(canvas,AkRect(x+10,r.y,106,r.h),utf8_bytes(labels[idx]),15,0xffd0e4f6);
            ak_ui_button(canvas,AkRect(r.x-30,r.y,26,25),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+85,r.y,28,25),"+",false,true);
            ak_rect(&mut canvas.frame,r,0xff213346);
            if idx == 1 {
                let names: Array<Utf8,3> = array<Array<Utf8,3>>("Reinhard","ACES fit","Exp");
                ak_ui_text(canvas,AkRect(r.x+5,r.y,75,25),utf8_bytes(names[cast<USize>(p.values[1])]),14,0xffa4efda);
            } else { ak_ui_text(canvas,AkRect(r.x+6,r.y,73,25),slice(&text,0,len(&text)),15,0xffa4efda); }
        }
        if app.field_ >= 168 && app.field_ < 184 { ak_ui_field(canvas,ak_sky_control(vp,(app.field_-168)%8),app); }
    }

    fn ak_post_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        if !ak_rect_hit(AkRect(vp.x+8,vp.y+39,269,304),x,y) { return false; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        if y < vp.y+77 {
            if x < vp.x+106 {
                let mut value: F32 = 1.0;
                if p.enabled { value = 0.0; }
                ak_post_edit(&mut app.doc,16,value);
            } else { app.sky_page = 1; }
            return true;
        }
        let step: Array<F32,16> = array<Array<F32,16>>(0.25,1.0,0.05,0.1,0.1,0.1,0.1,0.05,0.1,0.1,0.1,0.1,4.0,0.05,0.5,1.0);
        for i in 0..8 {
            let idx: USize = (app.sky_page-1)*8+i;
            let r: AkRect = ak_sky_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(p.values[idx]),true);
                app.field_ = 168+idx;
                app.caret = AkCaret(len(&app.text),0);
            } else if x >= r.x-30 {
                let mut value: F32 = p.values[idx]+step[idx];
                if x < r.x { value = p.values[idx]-step[idx]; }
                ak_post_edit(&mut app.doc,idx,ak_math_clamp(value,ak_post_limit(idx,false),ak_post_limit(idx,true)));
            }
        }
        return true;
    }

    fn ak_sky_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.play.active || vp.w < 395 || vp.h < 418 { return; }
        ak_ui_button(canvas,ak_sky_button(vp),"Sky",app.sky_panel && app.sky_page == 0,true);
        ak_ui_button(canvas,ak_post_button(vp),"Post FX",app.sky_panel && app.sky_page != 0,true);
        if !app.sky_panel { return; }
        if app.sky_page != 0 { ak_post_panel(canvas,app,vp); return; }
        let mut w: AkWeather = app.doc.live.scene.world.weather;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); w.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        ak_rect(&mut canvas.frame,AkRect(x,y,269,368),0xff101b26);
        ak_ui_button(canvas,AkRect(x+6,y+6,135,28),"Atmosphere",w.enabled,true);
        ak_ui_button(canvas,AkRect(x+147,y+6,116,28),"Water",w.enabled && w.water,true);
        let labels: Array<Utf8,11> = array<Array<Utf8,11>>("Hour","Day (s)","Haze","Clouds","Wind","Fog density",
            "Falloff","Fog base","Sea level","Waves","Absorption");
        for i in 0..11 {
            let r: AkRect = ak_sky_control(vp,i);
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(ak_weather_value(w,i)),true);
            ak_ui_text(canvas,AkRect(x+10,r.y,106,r.h),utf8_bytes(labels[i]),15,0xffd0e4f6);
            ak_ui_button(canvas,AkRect(r.x-30,r.y,26,25),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+85,r.y,28,25),"+",false,true);
            ak_rect(&mut canvas.frame,r,0xff213346);
            ak_ui_text(canvas,AkRect(r.x+6,r.y,73,25),slice(&text,0,len(&text)),15,0xffa4efda);
        }
    }

    fn ak_sky_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        if app.play.active || vp.w < 395 || vp.h < 418 || button != 1 { return false; }
        if ak_rect_hit(ak_sky_button(vp),x,y) || ak_rect_hit(ak_post_button(vp),x,y) {
            let mut page: USize = 0;
            if ak_rect_hit(ak_post_button(vp),x,y) { page = 1; }
            app.sky_panel = !app.sky_panel || (app.sky_page == 0) != (page == 0);
            app.sky_page = page;
            app.land.open = false;
            app.material_panel = false;
            app.graph.open = false;
            return true;
        }
        if app.sky_panel && app.sky_page != 0 { return ak_post_click(app,vp,x,y); }
        if !app.sky_panel || !ak_rect_hit(AkRect(vp.x+8,vp.y+39,269,368),x,y) { return false; }
        let mut w: AkWeather = app.doc.live.scene.world.weather;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); w.enabled = false; }
        if y < vp.y+77 {
            let mut toggle: F32 = 1.0;
            if x < vp.x+151 {
                if w.enabled { toggle = 0.0; }
                ak_weather_edit(&mut app.doc,11,toggle);
            } else {
                if w.water && w.enabled { toggle = 0.0; }
                ak_weather_edit(&mut app.doc,12,toggle);
            }
            return true;
        }
        let increments: Array<F32,11> = array<Array<F32,11>>(0.5,60.0,0.2,0.05,0.5,0.002,0.025,0.5,0.25,0.025,0.05);
        for i in 0..11 {
            let r: AkRect = ak_sky_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            let v: F32 = ak_weather_value(w,i);
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(v),true);
                app.field_ = 157+i;
                app.caret = AkCaret(len(&app.text),0);
            } else if x >= r.x-30 {
                let mut next: F32 = v+increments[i];
                if x < r.x { next = v-increments[i]; }
                if i == 0 { next = next-floor(next/24.0)*24.0; }
                if i == 3 { next = ak_math_saturate(next); }
                if i != 4 && i != 7 && i != 8 { next = ak_geo_max_scalar(0.0,next); }
                if i == 10 { next = ak_geo_max_scalar(0.001,next); }
                ak_weather_edit(&mut app.doc,i,next);
            }
            return true;
        }
        return true;
    }
}
