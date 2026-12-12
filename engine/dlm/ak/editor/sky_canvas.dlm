module ak.editor.sky_canvas
import ak.editor.land_canvas

native {
    fn ak_sky_button(vp: AkRect) -> AkRect { return AkRect(vp.x+126,vp.y+7,62,26); }
    fn ak_sky_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+157,vp.y+81+cast<I32>(i)*29,81,25);
    }

    fn ak_post_button(vp: AkRect) -> AkRect { return AkRect(vp.x+193,vp.y+7,85,26); }

    fn ak_post_control_key(page: USize, i: USize) -> USize {
        let order: Array<USize,32> = array<Array<USize,32>>(0,1,2,3,4,5,6,7,8,9,10,12,17,18,19,24,
            25,26,27,28,33,34,35,29,20,30,31,32,21,22,23,36);
        return order[(page-1)*8+i];
    }

    fn ak_post_control_value(p: AkPost, k: USize) -> F32 {
        if k < 16 { return p.values[k]; }
        return p.akari[k-17];
    }

    fn ak_post_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        ak_rect(&mut canvas.frame,AkRect(x,y,269,312),0xff101b26);
        ak_ui_button(canvas,AkRect(x+6,y+6,53,28),"HDR",p.enabled,true);
        let tabs: Array<Utf8,4> = array<Array<Utf8,4>>("Color","AKARI","Light","World");
        for t in 0..4 {
            ak_ui_button(canvas,AkRect(x+62+cast<I32>(t)*51,y+6,49,28),tabs[t],app.sky_page==t+1,true);
        }
        if app.sky_page != 1 {
            ak_ui_button(canvas,AkRect(x+6,y+274,255,28),"AKARI   On / Off",ak_akari_enabled(p),true);
        }
        let labels: Array<Utf8,32> = array<Array<Utf8,32>>("Exposure EV","Tone curve","Bloom","Threshold","Knee","Saturation",
            "Contrast","Vignette","GTAO","AO radius","Indirect","Trace (m)","Quality","History","Bounces","Debug pass",
            "AO bias","Softness","Near (m)","Wide (m)","Near gain","Wide gain","Directional","Chroma",
            "Voxel GI","Grid","Cell (m)","Shadow","Sky fill","HDR limit","Thickness","Debug EV");
        for i in 0..8 {
            let idx: USize = ak_post_control_key(app.sky_page,i);
            let r: AkRect = ak_sky_control(vp,i);
            let value: F32 = ak_post_control_value(p,idx);
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
            ak_ui_text(canvas,AkRect(x+10,r.y,106,r.h),utf8_bytes(labels[(app.sky_page-1)*8+i]),15,0xffd0e4f6);
            ak_ui_button(canvas,AkRect(r.x-30,r.y,26,25),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+85,r.y,28,25),"+",false,true);
            ak_rect(&mut canvas.frame,r,0xff213346);
            if idx == 1 || idx == 17 || idx == 30 || idx == 24 {
                let names: Array<Utf8,28> = array<Array<Utf8,28>>("Reinhard","ACES fit","Exp","Low","Medium","High","Production",
                    "64","96","128","Final","Source","AO","Ambient","Sky mask","First","Second","Higher","Cache","Sky",
                    "Combined","Atlas","Visibility","Normals","Diffuse","Coverage","Donor","Captured");
                let mut n: USize = cast<USize>(value);
                if idx == 17 { n = n+3; }
                if idx == 30 { n = n+7; }
                if idx == 24 { n = n+10; }
                ak_ui_text(canvas,AkRect(r.x+4,r.y,76,25),utf8_bytes(names[n]),14,0xffa4efda);
            }
            else { ak_ui_text(canvas,AkRect(r.x+4,r.y,76,25),slice(&text,0,len(&text)),14,0xffa4efda); }
            if app.field_ == 168+idx { ak_ui_field(canvas,r,app); }
        }
    }

    fn ak_post_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        if !ak_rect_hit(AkRect(vp.x+8,vp.y+39,269,312),x,y) { return false; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        if y < vp.y+77 {
            if x < vp.x+70 {
                let mut value: F32 = 1.0;
                if p.enabled { value = 0.0; }
                ak_post_edit(&mut app.doc,16,value);
            } else if x < vp.x+274 { app.sky_page = 1+cast<USize>(x-vp.x-70)/51; }
            return true;
        }
        if app.sky_page != 1 && ak_rect_hit(AkRect(vp.x+14,vp.y+313,255,28),x,y) {
            let mut enable: F32 = 1.0;
            if ak_akari_enabled(p) { enable = 0.0; }
            ak_post_edit(&mut app.doc,37,enable);
            return true;
        }
        let step: Array<F32,32> = array<Array<F32,32>>(0.25,1.0,0.05,0.1,0.1,0.1,0.1,0.05,0.1,0.1,0.1,1.0,1.0,0.05,0.1,1.0,
            0.01,0.05,0.05,0.05,0.1,0.1,0.1,0.1,0.1,1.0,0.125,0.1,0.05,0.1,0.02,0.25);
        for i in 0..8 {
            let idx: USize = ak_post_control_key(app.sky_page,i);
            let r: AkRect = ak_sky_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            let mut value: F32 = ak_post_control_value(p,idx);
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(value),true);
                app.field_ = 168+idx;
                app.caret = AkCaret(len(&app.text),0);
            } else if x >= r.x-30 {
                let delta: F32 = step[(app.sky_page-1)*8+i];
                if x < r.x { value = value-delta; } else { value = value+delta; }
                if idx < 16 { value = ak_math_clamp(value,ak_post_limit(idx,false),ak_post_limit(idx,true)); }
                else { value = ak_math_clamp(value,ak_akari_limit(idx-17,false),ak_akari_limit(idx-17,true)); }
                ak_post_edit(&mut app.doc,idx,value);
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
