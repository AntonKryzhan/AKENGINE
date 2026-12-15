module ak.editor.sky_canvas
import ak.editor.land_canvas

native {
    fn ak_sky_button(vp: AkRect) -> AkRect { return AkRect(vp.x+126,vp.y+7,62,26); }
    fn ak_sky_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+157,vp.y+81+cast<I32>(i)*29,81,25);
    }

    fn ak_post_button(vp: AkRect) -> AkRect { return AkRect(vp.x+193,vp.y+7,85,26); }

    fn ak_post_control_key(page: USize, i: USize) -> USize {
        if page < 1 || page > 11 || i >= 8 { return 0; }
        let order: Array<USize,88> = array<Array<USize,88>>(0,1,2,3,4,5,6,7,8,9,10,12,17,18,19,24,
            25,26,27,28,33,34,35,29,20,30,31,32,21,22,23,36,
            13,11,14,15,38,50,51,43,39,40,41,42,52,44,45,46,47,48,49,53,12,11,13,51,54,55,56,57,58,59,60,61,
            62,14,15,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,2,3,4);
        return order[(page-1)*8+i];
    }

    fn ak_post_control_value(doc: &AkDocument, p: AkPost, k: USize) -> F32 {
        if k >= 62 { return p.optics[k-62]; }
        if k >= 54 { return ak_shot_value(doc,k-54); }
        if k == 16 || k == 37 { return 0.0; }
        if k < 16 { return p.values[k]; }
        if k >= 38 { return p.film[k-38]; }
        return p.akari[k-17];
    }

    fn ak_post_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.sky_page == 0 || app.sky_page > 11 { return; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        ak_rect(&mut canvas.frame,AkRect(x,y,269,312),0xff101b26);
        ak_ui_button(canvas,AkRect(x+6,y+6,53,28),"HDR",p.enabled,true);
        let tabs: Array<Utf8,12> = array<Array<Utf8,12>>("Color","AKARI","Light","World","Lens","Auto","SSR","Shot","Optics","Eye","Halo","< FX");
        let mut first: USize = 0;
        if app.sky_page >= 5 { first = 4; }
        if app.sky_page >= 9 { first = 8; }
        for t in 0..4 {
            ak_ui_button(canvas,AkRect(x+62+cast<I32>(t)*51,y+6,49,28),tabs[first+t],app.sky_page==first+t+1,true);
        }
        if app.sky_page < 5 {
            ak_ui_button(canvas,AkRect(x+6,y+274,74,28),"AKARI",ak_akari_enabled(p),true);
            ak_ui_button(canvas,AkRect(x+84,y+274,83,28),"Lens / FX",false,true);
            ak_ui_button(canvas,AkRect(x+171,y+274,91,28),"Optics  >",false,true);
        } else if app.sky_page == 9 {
            ak_ui_button(canvas,AkRect(x+6,y+274,59,28),"Classic",p.optics[0]==0.0,true);
            ak_ui_button(canvas,AkRect(x+68,y+274,96,28),"Anamorphic",p.optics[0]==1.0,true);
            ak_ui_button(canvas,AkRect(x+167,y+274,96,28),"Helios 40-2",p.optics[0]==2.0,true);
        } else if app.sky_page >= 10 {
            let mut title: Utf8 = "Eye glare preset";
            if app.sky_page == 11 { title = "Film halation preset"; }
            ak_ui_button(canvas,AkRect(x+6,y+274,174,28),title,false,true);
            ak_ui_button(canvas,AkRect(x+184,y+274,78,28),"Off",false,true);
        } else if app.sky_page == 5 {
            ak_ui_button(canvas,AkRect(x+6,y+274,55,28),"< FX",false,true);
            if app.field_ == 230 { ak_ui_field(canvas,AkRect(x+65,y+274,196,28),app); }
            else {
                let loaded: Bool = app.doc.live.scene.world.lut.edge > 0;
                ak_ui_button(canvas,AkRect(x+65,y+274,62,28),"Optics",false,true);
                ak_ui_button(canvas,AkRect(x+131,y+274,56,28),".cube",loaded,true);
                ak_ui_button(canvas,AkRect(x+191,y+274,70,28),"Clear",false,loaded);
            }
        } else {
            ak_ui_button(canvas,AkRect(x+6,y+274,255,28),"<  Color / AKARI",false,true);
        }
        if app.sky_page == 8 && !ak_shot_available(&app.doc) {
            ak_ui_text(canvas,AkRect(x+12,y+52,243,29),utf8_bytes("Select a perspective camera"),15,0xffd0e4f6);
            return;
        }
        let labels: Array<Utf8,88> = array<Array<Utf8,88>>("Exposure EV","Tone curve","Bloom","Threshold","Knee","Saturation",
            "Contrast","Vignette","GTAO","AO radius","Indirect","Trace (m)","Quality","History","Bounces","Debug pass",
            "AO bias","Softness","Near (m)","Wide (m)","Near gain","Wide gain","Directional","Chroma",
            "Voxel GI","Grid","Cell (m)","Shadow","Sky fill","HDR limit","Thickness","Debug EV",
            "TAA history","Reflections","Focus (m)","Aperture","Motion","Blur cap","Sharpen","LUT mix",
            "Auto EV","Min EV","Max EV","Adapt rate","Middle grey","Scale","Min scale","Target ms",
            "Thickness","Rough limit","Quality","Edge fade","Trace (m)","Intensity","TAA history","Sharpen",
            "Enabled","Start (s)","Blend (s)","Target ID","Offset X","Offset Y","Offset Z","Orbit deg/s",
            "Profile","Focus (m)","Aperture","Oval ratio","Barrel (Game)","Swirl","Cat eye","Bokeh rim",
            "Eye glare","Threshold","Range (px)","Eyelashes","Streak","Angle (deg)","Falloff","Dust",
            "Halation","Radius (px)","Threshold","Dispersion","Warmth","Bloom","Bloom cutoff","Bloom knee");
        for i in 0..8 {
            let mut idx: USize = ak_post_control_key(app.sky_page,i);
            if app.sky_page == 9 && i == 2 && p.optics[0] == 2.0 { idx = 63; }
            let r: AkRect = ak_sky_control(vp,i);
            let value: F32 = ak_post_control_value(&app.doc,p,idx);
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
            let mut label: Utf8 = labels[(app.sky_page-1)*8+i];
            if idx == 63 { label = "85 mm   f /"; }
            ak_ui_text(canvas,AkRect(x+10,r.y,112,r.h),utf8_bytes(label),15,0xffd0e4f6);
            ak_ui_button(canvas,AkRect(r.x-30,r.y,26,25),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+85,r.y,28,25),"+",false,true);
            ak_rect(&mut canvas.frame,r,0xff213346);
            if idx == 62 {
                let profiles: Array<Utf8,3> = array<Array<Utf8,3>>("Classic","Anamorphic","Helios 40-2");
                ak_ui_text(canvas,AkRect(r.x+3,r.y,78,25),utf8_bytes(profiles[cast<USize>(value)]),13,0xffa4efda);
            } else if idx == 1 || idx == 17 || idx == 30 || idx == 24 {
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
            if (idx < 62 && app.field_ == 168+idx) || (idx >= 62 && app.field_ == 768+idx) { ak_ui_field(canvas,r,app); }
        }
    }

    fn ak_post_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        if app.sky_page == 0 || app.sky_page > 11 { return false; }
        if !ak_rect_hit(AkRect(vp.x+8,vp.y+39,269,312),x,y) { return false; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        if y < vp.y+77 {
            if x < vp.x+70 {
                let mut value: F32 = 1.0;
                if p.enabled { value = 0.0; }
                ak_post_edit(&mut app.doc,16,value);
            } else if x < vp.x+274 {
                let t: USize = cast<USize>(x-vp.x-70)/51;
                if app.sky_page < 5 { app.sky_page = t+1; }
                else if app.sky_page < 9 { app.sky_page = t+5; }
                else if t == 3 { app.sky_page = 5; }
                else { app.sky_page = t+9; }
            }
            return true;
        }
        if ak_rect_hit(AkRect(vp.x+14,vp.y+313,256,28),x,y) {
            if app.sky_page == 9 {
                let mut preset: F32 = 0.0;
                if x >= vp.x+76 { preset = 1.0; }
                if x >= vp.x+175 { preset = 2.0; }
                ak_post_edit(&mut app.doc,62,preset);
                return true;
            }
            if app.sky_page >= 10 {
                let mut on: F32 = 1.0;
                if x >= vp.x+192 { on = 0.0; }
                ak_post_edit(&mut app.doc,72+app.sky_page,on);
                return true;
            }
            if app.sky_page == 5 && x >= vp.x+73 {
                if x < vp.x+139 { app.sky_page = 9; return true; }
                if x < vp.x+199 {
                    app.field_ = 230; resize(&mut app.text,0); app.caret = AkCaret(0,0);
                } else if app.doc.live.scene.world.lut.edge > 0 { ak_lut_edit(&mut app.doc,utf8_bytes(""),true); }
                return true;
            }
            if app.sky_page >= 5 { app.sky_page = 1; return true; }
            if x >= vp.x+179 { app.sky_page = 9; return true; }
            if x >= vp.x+92 { app.sky_page = 5; return true; }
            let mut enable: F32 = 1.0;
            if ak_akari_enabled(p) { enable = 0.0; }
            ak_post_edit(&mut app.doc,37,enable);
            return true;
        }
        if app.sky_page == 8 && !ak_shot_available(&app.doc) { return true; }
        let step: Array<F32,88> = array<Array<F32,88>>(0.25,1.0,0.05,0.1,0.1,0.1,0.1,0.05,0.1,0.1,0.1,1.0,1.0,0.05,0.1,1.0,
            0.01,0.05,0.05,0.05,0.1,0.1,0.1,0.1,0.1,1.0,0.125,0.1,0.05,0.1,0.02,0.25,
            0.05,0.05,0.5,0.5,0.1,1.0,0.05,0.05,0.1,0.5,0.5,0.25,0.01,0.05,0.05,1.0,0.01,0.05,1.0,0.01,1.0,0.05,0.05,0.05,
            1.0,0.25,0.1,1.0,0.25,0.25,0.25,5.0,
            1.0,0.5,0.1,0.05,0.01,0.05,0.05,0.05,0.05,0.1,4.0,0.05,0.05,5.0,0.02,0.05,0.05,1.0,0.1,0.05,0.05,0.05,0.1,0.1);
        for i in 0..8 {
            let mut idx: USize = ak_post_control_key(app.sky_page,i);
            if app.sky_page == 9 && i == 2 && p.optics[0] == 2.0 { idx = 63; }
            let r: AkRect = ak_sky_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            let mut value: F32 = ak_post_control_value(&app.doc,p,idx);
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(value),true);
                app.field_ = 168+idx;
                if idx >= 62 { app.field_ = 768+idx; }
                app.caret = AkCaret(len(&app.text),0);
            } else if x >= r.x-30 {
                let delta: F32 = step[(app.sky_page-1)*8+i];
                if x < r.x { value = value-delta; } else { value = value+delta; }
                if idx == 57 { value = ak_shot_step(&app.doc,ak_shot_value(&app.doc,3),x >= r.x); }
                else { value = ak_post_bound(&app.doc,idx,value); }
                if value == ak_post_control_value(&app.doc,p,idx) { return true; }
                ak_post_edit(&mut app.doc,idx,value);
            }
        }
        return true;
    }

    fn ak_sea_button(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+14+cast<I32>(i)*87,vp.y+408,83,27);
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
        if vp.h >= 440 {
            let names: Array<Utf8,3> = array<Array<Utf8,3>>("Calm","Swell","Gale");
            for i in 0..3 { ak_ui_button(canvas,ak_sea_button(vp,i),names[i],false,true); }
        }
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
        if app.sky_panel && vp.h >= 440 {
            for i in 0..3 {
                if ak_rect_hit(ak_sea_button(vp,i),x,y) {
                    ak_weather_sea(&mut app.doc,i);
                    return true;
                }
            }
        }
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
                next = ak_weather_bound(i,next);
                if next != v { ak_weather_edit(&mut app.doc,i,next); }
            }
            return true;
        }
        return true;
    }
}
