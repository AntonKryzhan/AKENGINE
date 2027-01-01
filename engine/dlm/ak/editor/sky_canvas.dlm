module ak.editor.sky_canvas
import ak.editor.land_canvas

native {
    fn ak_cc_pack(c: AkVec3) -> U32 {
        return U32(0xff000000) | (ak_texture_byte(c.x)<<16) |
            (ak_texture_byte(c.y)<<8) | ak_texture_byte(c.z);
    }

    fn ak_cc_dial(g: &mut AkGradePanel) -> Unit {
        if len(&g.disk) != 0 { return; }
        resize(&mut g.disk,128*128);
        for i in 0..128*128 {
            let x: F32 = (cast<F32>(i%128)-63.5)/62.0;
            let y: F32 = (63.5-cast<F32>(i/128))/62.0;
            let d: F32 = sqrt(x*x+y*y);
            let mut ink: U32 = 0xff161f2c;
            if d <= 1.0 {
                let v: AkVec3 = ak_cc_wheel(x,y);
                let peak: F32 = ak_geo_max_scalar(v.x,ak_geo_max_scalar(v.y,v.z));
                let base: F32 = 0.94-peak*0.52;
                let rgb: AkVec3 = ak_geo_add(AkVec3(base,base,base),ak_geo_scale(v,0.52));
                ink = ak_cc_pack(rgb);
                if abs(x) < 0.01 || abs(y) < 0.01 || abs(d-0.5) < 0.008 { ink = ak_cc_pack(ak_geo_scale(rgb,0.76)); }
            }
            g.disk[i] = ink;
        }
    }

    fn ak_cc_bin(v: F32, last: F32) -> USize {
        return cast<USize>(floor(ak_math_saturate(v)*last+0.5));
    }

    fn ak_cc_vector(c: AkVec3, v: F32) -> USize {
        return ak_cc_bin(0.5+0.36*(c.z-v),179.0)+180*ak_cc_bin(0.5-0.62*(c.x-v),123.0);
    }

    fn ak_cc_scopes(g: &mut AkGradePanel, base: &AkColorLut, strength: F32) -> Unit {
        ak_cc_dial(g);
        let linear: Array<F32,256> = ak_texture_linear();
        let tile: USize = 180*124;
        let mut bins: Buffer<U32> = buffer<U32>(0);
        resize(&mut bins,4*tile);
        resize(&mut g.plots,4*tile); resize(&mut g.result,256*144);
        g.black = 0; g.white = 0; g.samples = 0;
        let mut top: U32 = 1;
        if len(&g.input) < 256*144 { return; }
        for i in 0..256*144 {
            let src: AkVec3 = ak_raster_decode_pixel(g.input[i],&linear);
            let q: AkVec3 = ak_lut_color(base,src,strength);
            let px: U32 = U32(0xff000000) | (ak_texture_srgb(q.x)<<16) | (ak_texture_srgb(q.y)<<8) | ak_texture_srgb(q.z);
            g.result[i] = px;
            let c: AkVec3 = ak_geo_scale(AkVec3(cast<F32>((px>>16)&255),cast<F32>((px>>8)&255),cast<F32>(px&255)),0.00392156863);
            let v: F32 = ak_cc_luma(c,1);
            let x: USize = i%256;
            let h: USize = ak_cc_bin(v,179.0);
            bins[h] = bins[h]+1;
            if bins[h] > top { top = bins[h]; }
            let w: USize = tile+(x*180)/256+ak_cc_bin(1.0-v,123.0)*180;
            bins[w] = bins[w]+1;
            let a: USize = tile*2+ak_cc_vector(c,v);
            bins[a] = bins[a]+1;
            let p: USize = tile*3+(x*60)/256;
            let r: USize = p+180*ak_cc_bin(1.0-c.x,123.0);
            let b: USize = p+120+180*ak_cc_bin(1.0-c.z,123.0);
            let green: USize = p+60+180*ak_cc_bin(1.0-c.y,123.0);
            bins[r] = bins[r]+1; bins[b] = bins[b]+1; bins[green] = bins[green]+1;
            if v < 0.004 { g.black = g.black+1; }
            if v > 0.996 { g.white = g.white+1; }
            g.samples = g.samples+1;
        }
        ak_cc_plot(g,move bins,top);
    }

    fn ak_cc_plot(g: &mut AkGradePanel, bins: Buffer<U32>, top: U32) -> Unit {
        let tile: USize = 180*124;
        resize(&mut g.plots,4*tile);
        let peak: F32 = log(1.0+cast<F32>(top));
        for x in 0..180 {
            let level: F32 = log(1.0+cast<F32>(bins[x]))/peak;
            let bar: USize = ak_cc_bin(level,123.0);
            for y in 0..124 {
                let j: USize = y*180+x;
                let mut grid: U32 = 0xff080e16;
                if y%31 == 0 || y == 123 || x%45 == 0 { grid = 0xff213342; }
                g.plots[j] = grid;
                if bins[x] != 0 && 123-y <= bar { g.plots[j] = 0xffb3cde0; }
                let u: F32 = cast<F32>(x)-89.5; let v: F32 = cast<F32>(y)-61.5;
                let d: F32 = sqrt(u*u+v*v);
                for k in 1..4 {
                    let pos: USize = tile*k+j;
                    let count: U32 = bins[pos];
                    let mut ink: U32 = grid;
                    let mut tint: AkVec3 = AkVec3(0.84,0.95,1.0);
                    if k == 2 {
                        ink = 0xff080e16;
                        if abs(d-56.0)<0.6 || abs(d-28.0)<0.55 || abs(u)<0.6 || abs(v)<0.6 { ink = 0xff3d5059; }
                        tint = AkVec3(0.45,1.0,0.84);
                    }
                    if k == 3 {
                        if x < 60 { tint = AkVec3(1.0,0.31,0.31); }
                        else if x < 120 { tint = AkVec3(0.19,1.0,0.51); }
                        else { tint = AkVec3(0.24,0.6,1.0); }
                    }
                    if count != 0 { ink = ak_cc_pack(ak_geo_scale(tint,ak_math_saturate(0.21+0.24*log(1.0+cast<F32>(count))))); }
                    g.plots[pos] = ink;
                }
            }
        }
        for i in 1..7 {
            let c: AkVec3 = AkVec3(cast<F32>(i%2),cast<F32>((i/2)%2),cast<F32>(i/4));
            let center: USize = tile*2+ak_cc_vector(ak_geo_scale(c,0.75),ak_cc_luma(c,1)*0.75);
            for j in 0..5 {
                g.plots[center-362+j] = ak_cc_pack(c); g.plots[center+358+j] = ak_cc_pack(c);
                g.plots[center-362+j*180] = ak_cc_pack(c); g.plots[center-358+j*180] = ak_cc_pack(c);
            }
        }
    }

    fn ak_cc_update(g: &mut AkGradePanel, world: &AkWorld) -> Unit {
        if !g.dirty { return; }
        g.dirty = false;
        if g.before { ak_cc_scopes(g,&world.lut,world.post.film[5]); }
        else if ak_cc_changed(g) {
            let preview: AkColorLut = ak_cc_cube(g,&g.base,17);
            let weight: F32 = g.values[10];
            ak_cc_scopes(g,&preview,weight);
        } else {
            let weight: F32 = g.values[10];
            if g.resume {
                let lut: AkColorLut = ak_cc_copy(&g.base);
                ak_cc_scopes(g,&lut,weight);
            } else { ak_cc_scopes(g,&world.lut,weight); }
        }
    }

    fn ak_cc_box(layout: AkWorkspace) -> AkRect {
        return AkRect((layout.width-768)/2,(layout.height-504)/2,768,504);
    }

    fn ak_cc_control(r: AkRect, i: USize) -> AkRect {
        if i < 3 { return AkRect(r.x+26+cast<I32>(i)*160,r.y+112,128,128); }
        if i < 8 { return AkRect(r.x+12+cast<I32>((i-3)%3)*251,r.y+260+cast<I32>((i-3)/3)*30,240,26); }
        if i < 16 { return AkRect(r.x+12+cast<I32>(i-8)*94,r.y+49,87,27); }
        return AkRect(r.x+340+cast<I32>(i-16)*84,r.y+9,80,27);
    }

    fn ak_cc_range(i: USize) -> AkVec3 {
        if i == 3 { return AkVec3(0.0,2.0,1.0); }
        if i == 4 { return AkVec3(0.25,3.0,1.0); }
        if i == 5 { return AkVec3(0.0,3.0,1.0); }
        if i == 6 { return AkVec3(-0.5,0.5,0.0); }
        return AkVec3(0.0,1.0,1.0);
    }

    fn ak_cc_mouse(app: &mut AkEditor, layout: AkWorkspace, x: I32, y: I32, kind: U64, button: U64) -> Bool {
        let r: AkRect = ak_cc_box(layout);
        if kind == 2 && ak_rect_hit(AkRect(r.x+518,r.y+290,230,26),x,y) {
            app.grade.hdr = !app.grade.hdr; app.grade.dirty = true; return true;
        }
        if kind == 2 || kind == 8 {
            for i in 0..21 {
                let p: AkRect = ak_cc_control(r,i);
                if !ak_rect_hit(p,x,y) { continue; }
                if i < 8 {
                    if kind == 8 && i >= 3 {
                        let range: AkVec3 = ak_cc_range(i);
                        let mut step: F32 = (range.y-range.x)*0.01;
                        if button != 1 { step = -step; }
                        app.grade.values[i+3] = ak_math_clamp(app.grade.values[i+3]+step,range.x,range.y);
                    } else if kind == 2 && button == 1 { app.grade.drag = i+1; }
                    else if kind == 2 {
                        if i < 3 { app.grade.values[i*2] = 0.0; app.grade.values[i*2+1] = 0.0; }
                        else { app.grade.values[i+3] = ak_cc_range(i).z; }
                    }
                    app.grade.before = false; app.grade.dirty = true;
                } else if kind == 2 && button == 1 {
                    if i < 16 {
                        if i == 13 && app.grade.space == 5 { app.grade.space = 8; }
                        else if i == 13 && app.grade.space == 8 { app.grade.space = 9; }
                        else { app.grade.space = i-8; }
                        app.grade.before = false; app.grade.dirty = true;
                    }
                    else if i == 16 { app.grade.before = !app.grade.before; app.grade.dirty = true; }
                    else if i == 17 { app.grade.dirty = true; resize(&mut app.grade.input,0); }
                    else if i == 18 { ak_cc_reset(&mut app.grade,1.0); app.grade.before = false; }
                    else if i == 19 { app.grade.open = false; }
                    else { ak_cc_apply(app); }
                }
                break;
            }
        }
        if app.grade.drag != 0 && (kind == 2 || kind == 4 || kind == 3) {
            let i: USize = app.grade.drag-1;
            let p: AkRect = ak_cc_control(r,i);
            if i < 3 {
                let a: F32 = cast<F32>(x-p.x-64)/62.0; let b: F32 = cast<F32>(p.y+64-y)/62.0;
                let d: F32 = ak_geo_max_scalar(1.0,sqrt(a*a+b*b));
                app.grade.values[2*i] = a/d; app.grade.values[2*i+1] = b/d;
            } else {
                let range: AkVec3 = ak_cc_range(i);
                let t: F32 = ak_math_saturate(cast<F32>(x-p.x-72)/110.0);
                app.grade.values[i+3] = ak_math_lerp(range.x,range.y,t);
            }
            app.grade.dirty = true;
        }
        if kind == 3 { app.grade.drag = 0; }
        return true;
    }

    fn ak_sky_button(vp: AkRect) -> AkRect { return AkRect(vp.x+126,vp.y+7,62,26); }
    fn ak_sky_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+157,vp.y+81+cast<I32>(i)*29,81,25);
    }

    fn ak_post_button(vp: AkRect) -> AkRect { return AkRect(vp.x+193,vp.y+7,85,26); }

    fn ak_post_control_key(page: USize, i: USize) -> USize {
        if page == 12 && i == 6 { return 51; }
        if page < 1 || page > 11 || i >= 8 { return 0; }
        let order: Array<USize,88> = array<Array<USize,88>>(0,1,2,3,4,5,6,7,8,9,10,12,17,18,19,24,
            25,26,27,28,33,34,35,29,20,30,31,32,21,22,23,36,
            13,11,14,15,38,50,51,43,39,40,41,42,52,44,45,46,47,48,49,53,12,11,13,51,54,55,56,57,58,59,60,61,
            62,14,15,64,65,66,67,68,69,70,71,72,73,74,75,76,77,78,79,80,81,2,3,4);
        return order[(page-1)*8+i];
    }

    fn ak_post_control_value(doc: &AkDocument, p: AkPost, k: USize) -> F32 {
        if k == 15 && p.autofocus && p.values[15] == 0.0 { return 4.0; }
        if k >= 62 { return p.optics[k-62]; }
        if k >= 54 { return ak_shot_value(doc,k-54); }
        if k == 16 || k == 37 { return 0.0; }
        if k < 16 { return p.values[k]; }
        if k >= 38 { return p.film[k-38]; }
        return p.akari[k-17];
    }

    fn ak_fx_key(i: USize) -> USize {
        let keys: Array<USize,18> = array<Array<USize,18>>(2,7,8,10,20,11,13,15,38,39,43,51,65,69,73,77,46,54);
        return keys[i];
    }

    fn ak_fx_seed(i: USize) -> F32 {
        let v: Array<F32,18> = array<Array<F32,18>>(0.12,0.12,1.0,1.0,1.0,0.65,0.9,4.0,0.5,1.0,1.0,0.2,0.12,0.55,0.32,0.65,16.67,1.0);
        return v[i];
    }

    fn ak_fx_reset(app: &mut AkEditor, page: USize) -> Bool {
        let d: AkPost = ak_post_defaults();
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = d; }
        if page == 8 {
            if !ak_shot_available(&app.doc) { return false; }
            app.fx_solo = 0;
            return ak_edit_shot_commit(&mut app.doc,zero<AkShot>());
        } else if page == 12 {
            p.values[13] = d.values[13]; p.film[13] = d.film[13];
            app.fx_saved[13] = 0.0; app.fx_saved[51] = 0.0;
        } else if page == 0 {
            p.enabled = d.enabled; p.values[0] = d.values[0]; p.values[1] = d.values[1];
        } else {
            for i in 0..8 {
                let k: USize = ak_post_control_key(page,i);
                // Common shortcuts in SSR, Lens and Halo do not own these settings.
                if (page == 7 && i >= 4) || (page == 11 && i >= 5) || (page == 5 && k == 11) { continue; }
                if k < 16 { p.values[k] = d.values[k]; }
                else if k < 37 { p.akari[k-17] = d.akari[k-17]; }
                else if k < 54 { p.film[k-38] = d.film[k-38]; }
                else if k >= 62 { p.optics[k-62] = d.optics[k-62]; }
                app.fx_saved[k] = 0.0;
            }
            if page == 5 || page == 9 { p.autofocus = false; }
            if page == 9 { p.optics[1] = d.optics[1]; }
            if page == 7 { p.values[11] = d.values[11]; p.values[12] = d.values[12]; }
        }
        app.fx_solo = 0;
        return ak_edit_post_commit(&mut app.doc,p);
    }

    fn ak_fx_isolate(p: AkPost, key: USize) -> AkPost {
        let mut t: AkPost = p;
        if key == 0 || !t.enabled { return t; }
        t.akari[7] = 0.0;
        for i in 0..17 {
            let k: USize = ak_fx_key(i);
            if k == key || (key == 20 && k == 10) || (key == 13 && k == 51) { continue; }
            t = ak_post_adjust(t,k,0.0);
        }
        if key == 2 || key == 69 || key == 73 || key == 77 || key == 11 || key == 15 { t.inspect = cast<U32>(key); }
        return t;
    }

    fn ak_fx_cell(v: AkRect, i: USize) -> AkRect {
        return AkRect(v.x+283+cast<I32>(i/9)*166,v.y+79+cast<I32>(i%9)*29,160,26);
    }

    fn ak_fx_page(i: USize) -> USize {
        let pages: Array<USize,18> = array<Array<USize,18>>(1,1,2,2,4,7,12,5,5,6,5,5,9,10,10,11,6,8);
        return pages[i];
    }

    fn ak_fx_slider(k: USize) -> Bool {
        return (k >= 8 && k <= 12) || k == 51 || (k >= 18 && k <= 23) || (k >= 25 && k <= 36 && k != 30) ||
            k == 47 || k == 48 || k == 53;
    }

    fn ak_fx_track(vp: AkRect, row: USize) -> AkRect {
        return AkRect(vp.x+18,ak_sky_control(vp,row).y+17,102,8);
    }

    fn ak_fx_drag_value(doc: &AkDocument, k: USize, u: F32) -> F32 {
        let lo: F32 = ak_post_bound(doc,k,-1000.0);
        let hi: F32 = ak_post_bound(doc,k,1000.0);
        let mut t: F32 = ak_math_saturate(u);
        if k == 9 || k == 12 || k == 27 || k == 28 { t = t*t; }
        return ak_post_bound(doc,k,floor((lo+(hi-lo)*t)*1000.0+0.5)*0.001);
    }

    fn ak_fx_track_update(app: &mut AkEditor, x: I32) -> Unit {
        let u: F32 = cast<F32>(x-app.number.x)/cast<F32>(app.number.track);
        let n: F32 = ak_fx_drag_value(&app.doc,app.number.field_-168,u);
        app.text = ak_property_decimal(cast<F64>(n),true);
        app.caret = AkCaret(len(&app.text),0);
    }

    fn ak_fx_switches(c: &mut AkCanvas, app: &AkEditor, vp: AkRect, p: AkPost) -> Unit {
        let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
        let actual: AkPost = ak_graphics_post(&g,p);
        let names: Array<Utf8,18> = array<Array<Utf8,18>>("Bloom","Vignette","GTAO","Indirect","Voxel GI","SSR","AMD FSR","DOF","Motion",
            "Auto EV","Color LUT","Sharpen","Barrel","Eye glare","Streak","Halation","Adaptive","Shot");
        ak_rect(&mut c.frame,AkRect(vp.x+277,vp.y+39,338,312),0xff101b26);
        ak_ui_button(c,AkRect(vp.x+283,vp.y+45,102,28),"Reset tab",false,true);
        ak_ui_button(c,AkRect(vp.x+388,vp.y+45,103,28),"Reset HDR",false,true);
        ak_ui_button(c,AkRect(vp.x+494,vp.y+45,115,28),"Full result",app.fx_solo==0,true);
        for i in 0..18 {
            let r: AkRect = ak_fx_cell(vp,i);
            let k: USize = ak_fx_key(i);
            let saved: Bool = ak_post_control_value(&app.doc,p,k)>0.0;
            let mut on: Bool = actual.enabled && ak_post_control_value(&app.doc,actual,k)>0.0;
            if k == 54 { on = saved; }
            if k == 13 { on = ak_fsr_mode(actual) != 0; }
            if k == 46 && ak_fsr_mode(actual) != 0 { on = false; }
            if k == 20 && actual.values[10] == 0.0 { on = false; }
            if k == 43 && app.doc.live.scene.world.lut.edge < 2 { on = false; }
            if k == 65 && !app.desk.game { on = false; }
            let mut title: Utf8 = "Off";
            if on { title = "On"; }
            if saved && !on { title = "Held"; }
            if !saved && on { title = "Force"; }
            if k == 43 { title = "Edit"; }
            ak_ui_button(c,AkRect(r.x,r.y,73,26),names[i],app.sky_page == ak_fx_page(i),true);
            ak_ui_button(c,AkRect(r.x+75,r.y,46,26),title,on,true);
            if i < 17 {
                let mut view: Utf8 = "Solo";
                if k == 11 || k == 15 || k == 69 || k == 73 || k == 77 || k == 2 { view = "Buf"; }
                ak_ui_button(c,AkRect(r.x+123,r.y,37,26),view,app.fx_solo==k,on);
            }
        }
    }

    fn ak_fx_switch_click(app: &mut AkEditor, p: AkPost, vp: AkRect, x: I32, y: I32) -> Bool {
        if y < vp.y+77 {
            if x < vp.x+388 { let page: USize = app.sky_page; ak_fx_reset(app,page); }
            else if x < vp.x+494 { ak_fx_reset(app,0); }
            else { app.fx_solo = 0; }
            return true;
        }
        for i in 0..18 {
            let r: AkRect = ak_fx_cell(vp,i);
            if !ak_rect_hit(r,x,y) { continue; }
            let k: USize = ak_fx_key(i);
            let value: F32 = ak_post_control_value(&app.doc,p,k);
            if x < r.x+75 {
                app.field_ = 0;
                app.sky_page = ak_fx_page(i);
                return true;
            }
            if x >= r.x+123 && i < 17 {
                if app.fx_solo == k { app.fx_solo = 0; }
                else if value > 0.0 && p.enabled { app.fx_solo = k; }
                return true;
            }
            if k == 46 {
                let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
                if ak_fsr_mode(ak_graphics_post(&g,p)) != 0 { app.sky_page = 12; return true; }
            }
            if k == 54 && !ak_shot_available(&app.doc) { ak_edit_fail(&mut app.doc,"Select a perspective camera",utf8_bytes(""),0); return true; }
            if k == 43 { ak_cc_open(app); return true; }
            app.fx_solo = 0;
            let mut n: F32 = app.fx_saved[k];
            if n <= 0.0 { n = ak_fx_seed(i); }
            if value > 0.0 && (p.enabled || k == 54) { app.fx_saved[k] = value; n = 0.0; }
            else if value > 0.0 { n = value; }
            if k == 20 && n > 0.0 && p.values[10] <= 0.0 {
                ak_edit_post_commit(&mut app.doc,ak_post_adjust(ak_post_adjust(p,10,1.0),20,n));
            } else { ak_post_edit(&mut app.doc,k,n); }
            return true;
        }
        return true;
    }

    fn ak_fsr_row(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+14,ak_sky_control(vp,i).y,256,25);
    }

    fn ak_fsr_panel(canvas: &mut AkCanvas, vp: AkRect, p: AkPost, actual: AkPost, runtime: USize) -> Unit {
        let x: I32 = vp.x+14;
        let y: I32 = vp.y+45;
        ak_ui_button(canvas,AkRect(x+56,y,115,28),"AMD FSR",true,true);
        ak_ui_button(canvas,AkRect(x+174,y,82,28),"< Lens",false,true);
        let scale: Array<Utf8,6> = array<Array<Utf8,6>>("","100%","66.7%","58.8%","50%","33.3%");
        let selected: USize = ak_fsr_selection(p.values[13]);
        for i in 0..6 {
            let r: AkRect = ak_fsr_row(vp,i);
            let mut name: Utf8 = ak_fsr_name(i);
            if i == 5 { name = "Ultra Performance"; }
            ak_ui_button(canvas,AkRect(r.x,r.y,176,r.h),name,i == selected,true);
            ak_ink_center(canvas,AkRect(r.x+180,r.y,76,r.h),utf8_bytes(scale[i]),14,0xffa4efda);
        }
        let info: AkRect = ak_fsr_row(vp,7);
        let mut hint: Utf8 = "Vulkan   /   fixed render scale";
        if selected != ak_fsr_mode(actual) { hint = "Check HDR, Debug pass or Graphics"; }
        if p.film[13] != actual.film[13] { hint = "Graphics overrides sharpening"; }
        let mut ink: U32 = 0xffb3c2d5;
        if selected != 0 && selected == ak_fsr_mode(actual) {
            if runtime == 1 { hint = "CPU preview  /  FSR inactive"; ink = 0xffffc476; }
            if runtime == 2 { hint = "FSR unavailable  /  native output"; ink = 0xffffc476; }
            if runtime == 3 && p.film[13] == actual.film[13] { hint = "AMD FSR 3.1   /   Vulkan active"; ink = 0xff78e3be; }
        }
        ak_ink_center(canvas,info,utf8_bytes(hint),13,ink);
        ak_ui_button(canvas,AkRect(x,vp.y+313,256,28),"<  Color / AKARI",false,true);
    }

    fn ak_post_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, focus: F32) -> Unit {
        ak_post_panel_runtime(canvas,app,vp,focus,0);
    }

    fn ak_post_panel_runtime(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, focus: F32, runtime: USize) -> Unit {
        if app.sky_page == 0 || app.sky_page > 12 { return; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        ak_rect(&mut canvas.frame,AkRect(x,y,269,312),0xff101b26);
        ak_fx_switches(canvas,app,vp,p);
        ak_ui_button(canvas,AkRect(x+6,y+6,53,28),"HDR",p.enabled,true);
        let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
        let actual: AkPost = ak_graphics_post(&g,p);
        let tabs: Array<Utf8,12> = array<Array<Utf8,12>>("Color","AKARI","Light","World","Lens","Auto","SSR","Shot","Optics","Eye","Halo","< FX");
        let mut first: USize = 0;
        if app.sky_page >= 5 { first = 4; }
        if app.sky_page >= 9 { first = 8; }
        for t in 0..4 {
            if app.sky_page == 12 { break; }
            ak_ui_button(canvas,AkRect(x+62+cast<I32>(t)*51,y+6,49,28),tabs[first+t],app.sky_page==first+t+1,true);
        }
        if app.sky_page == 12 { ak_fsr_panel(canvas,vp,p,actual,runtime); }
        else if app.sky_page < 5 {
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
            "AMD FSR","Reflections","Focus (m)","Aperture","Motion","Blur cap","Sharpen","LUT mix",
            "Auto EV","Min EV","Max EV","Adapt rate","Middle grey","Scale","Min scale","Target ms",
            "Thickness","Rough limit","Quality","Edge fade","Trace (m)","Intensity","AMD FSR","Sharpen",
            "Enabled","Start (s)","Blend (s)","Target ID","Offset X","Offset Y","Offset Z","Orbit deg/s",
            "Profile","Focus (m)","Aperture","Oval ratio","Barrel (Game)","Swirl","Cat eye","Bokeh rim",
            "Eye glare","Threshold","Range (px)","Eyelashes","Streak","Angle (deg)","Falloff","Dust",
            "Halation","Radius (px)","Threshold","Dispersion","Warmth","Bloom","Bloom cutoff","Bloom knee");
        for i in 0..8 {
            if app.sky_page == 12 && i != 6 { continue; }
            let mut idx: USize = ak_post_control_key(app.sky_page,i);
            if app.sky_page == 9 && i == 2 && p.optics[0] == 2.0 { idx = 63; }
            let r: AkRect = ak_sky_control(vp,i);
            let value: F32 = ak_post_control_value(&app.doc,p,idx);
            let text: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
            let mut label: Utf8 = "Sharpness";
            if app.sky_page != 12 { label = labels[(app.sky_page-1)*8+i]; }
            if idx == 51 && ak_fsr_mode(actual) != 0 { label = "RCAS sharpness"; }
            if idx >= 44 && idx <= 46 && ak_fsr_mode(actual) != 0 {
                ak_ui_text(canvas,AkRect(x+10,r.y,110,r.h),utf8_bytes(label),14,0xffb3c2d5);
                ak_ink_center(canvas,AkRect(r.x-30,r.y,143,r.h),utf8_bytes("Set by AMD FSR"),13,0xffa4efda);
                continue;
            }
            if idx == 63 { label = "85 mm   f /"; }
            if idx == 14 {
                let mut title: Utf8 = "AF Off   Focus";
                if p.autofocus { title = "AF On   Focus"; }
                ak_ui_button(canvas,AkRect(x+6,r.y,111,r.h),title,p.autofocus,true);
            } else if ak_fx_slider(idx) {
                let track: AkRect = ak_fx_track(vp,i);
                let lo: F32 = ak_post_bound(&app.doc,idx,-1000.0);
                let hi: F32 = ak_post_bound(&app.doc,idx,1000.0);
                let mut n: F32 = value;
                if app.number.moved && app.field_ == 168+idx {
                    n = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
                }
                let mut t: F32 = ak_math_saturate((n-lo)/(hi-lo));
                if idx == 9 || idx == 12 || idx == 27 || idx == 28 { t = sqrt(t); }
                let fill: I32 = cast<I32>(floor(t*cast<F32>(track.w-1)+0.5));
                ak_ui_text(canvas,AkRect(track.x,r.y,108,16),utf8_bytes(label),13,0xffd0e4f6);
                ak_rect(&mut canvas.frame,AkRect(track.x,track.y+2,track.w,4),0xff344759);
                ak_rect(&mut canvas.frame,AkRect(track.x,track.y+2,fill,4),0xff3992c6);
                ak_rect(&mut canvas.frame,AkRect(track.x+fill-2,track.y,5,8),0xffa4efda);
            } else { ak_ui_text(canvas,AkRect(x+10,r.y,112,r.h),utf8_bytes(label),15,0xffd0e4f6); }
            if p.autofocus && (idx == 14 || idx == 15 || idx == 63) {
                if ak_film_focus_valid(focus) && ak_film_active(p) {
                    let mut reading: F32 = focus;
                    let mut unit: Utf8 = "Auto  m";
                    if idx != 14 {
                        let effective: AkPost = ak_film_af(p,focus,0.0,0.0);
                        reading = effective.optics[1]; unit = "Auto  f/";
                    }
                    let shown: Buffer<U8> = ak_property_decimal(floor(cast<F64>(reading)*100.0+0.5)*0.01,true);
                    ak_ui_text(canvas,AkRect(r.x-26,r.y,64,25),utf8_bytes(unit),14,0xffa4efda);
                    ak_ui_text(canvas,AkRect(r.x+40,r.y,72,25),slice(&shown,0,len(&shown)),14,0xffa4efda);
                } else {
                    let mut mode: Utf8 = "Auto   Focus (m)";
                    if idx != 14 { mode = "Auto   f/2 - f/32"; }
                    ak_ui_text(canvas,AkRect(r.x-26,r.y,138,25),utf8_bytes(mode),14,0xffa4efda);
                }
                continue;
            }
            ak_ui_button(canvas,AkRect(r.x-30,r.y,26,25),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+85,r.y,28,25),"+",false,true);
            ak_rect(&mut canvas.frame,r,0xff213346);
            if idx == 13 {
                ak_ink_center(canvas,r,utf8_bytes(ak_fsr_name(ak_fsr_selection(value))),12,0xffa4efda);
            } else if idx == 62 {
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
        if app.sky_page == 0 || app.sky_page > 12 { return false; }
        if !ak_rect_hit(AkRect(vp.x+8,vp.y+39,607,312),x,y) { return false; }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); p.enabled = false; }
        if x >= vp.x+277 { return ak_fx_switch_click(app,p,vp,x,y); }
        if y < vp.y+77 {
            if x < vp.x+70 {
                let mut value: F32 = 1.0;
                if p.enabled { value = 0.0; }
                ak_post_edit(&mut app.doc,16,value);
            } else if app.sky_page == 12 {
                if x >= vp.x+188 && x < vp.x+270 { app.sky_page = 5; }
            } else if x < vp.x+274 {
                let t: USize = cast<USize>(x-vp.x-70)/51;
                if app.sky_page < 5 { app.sky_page = t+1; }
                else if app.sky_page < 9 { app.sky_page = t+5; }
                else if t == 3 { app.sky_page = 5; }
                else { app.sky_page = t+9; }
            }
            return true;
        }
        if app.sky_page == 12 {
            for i in 0..6 {
                if !ak_rect_hit(ak_fsr_row(vp,i),x,y) { continue; }
                app.field_ = 0; app.fx_solo = 0;
                if i != ak_fsr_selection(p.values[13]) || (i != 0 && !p.enabled) {
                    if i == 0 { app.fx_saved[13] = p.values[13]; }
                    ak_post_edit(&mut app.doc,13,ak_fsr_value(i));
                }
                return true;
            }
        }
        if ak_rect_hit(AkRect(vp.x+14,vp.y+313,256,28),x,y) {
            if app.sky_page == 12 { app.sky_page = 1; return true; }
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
                    if app.native_window != 0 { ak_editor_dialog(app,230); return true; }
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
            if app.sky_page == 12 && i != 6 { continue; }
            let mut idx: USize = ak_post_control_key(app.sky_page,i);
            if app.sky_page == 9 && i == 2 && p.optics[0] == 2.0 { idx = 63; }
            let r: AkRect = ak_sky_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            if idx >= 44 && idx <= 46 {
                let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
                if ak_fsr_mode(ak_graphics_post(&g,p)) != 0 { return true; }
            }
            if idx == 13 {
                if x < r.x-30 || ak_rect_hit(r,x,y) { app.sky_page = 12; return true; }
                let mut delta: USize = 1;
                if x < r.x { delta = 5; }
                let next: USize = (ak_fsr_selection(p.values[13])+delta)%6;
                app.fx_solo = 0;
                ak_post_edit(&mut app.doc,13,ak_fsr_value(next));
                return true;
            }
            if idx == 14 && x >= vp.x+14 && x < vp.x+125 {
                app.field_ = 0;
                let mut on: F32 = 1.0;
                if p.autofocus { on = 0.0; }
                ak_post_edit(&mut app.doc,84,on);
                return true;
            }
            if p.autofocus && (idx == 14 || idx == 15 || idx == 63) { return true; }
            let mut value: F32 = ak_post_control_value(&app.doc,p,idx);
            let track: AkRect = ak_fx_track(vp,i);
            if ak_fx_slider(idx) && ak_rect_hit(track,x,y) {
                app.field_ = 168+idx;
                app.number = AkNumberDrag(app.field_,track.x,cast<F64>(value),true,track.w-1);
                ak_fx_track_update(app,x);
                return true;
            }
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(value),true);
                app.field_ = 168+idx;
                if idx >= 62 { app.field_ = 768+idx; }
                app.caret = AkCaret(len(&app.text),0);
            } else if x >= r.x-30 {
                let mut delta: F32 = 0.05;
                if app.sky_page != 12 { delta = step[(app.sky_page-1)*8+i]; }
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

    fn ak_sky_panel_hit(app: &AkEditor, vp: AkRect, x: I32, y: I32) -> Bool {
        let mut width: I32 = 269;
        if app.sky_volume != 0 || y < vp.y+77 { width = 368; }
        return ak_rect_hit(AkRect(vp.x+8,vp.y+39,width,368),x,y);
    }

    fn ak_volume_action(vp: AkRect, k: USize) -> AkRect {
        let left: Array<I32,5> = array<Array<I32,5>>(6,54,132,215,305);
        let width: Array<I32,5> = array<Array<I32,5>>(44,74,79,86,57);
        return AkRect(vp.x+8+left[k],vp.y+80,width[k],27);
    }

    fn ak_volume_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+215,vp.y+114+cast<I32>(i)*29,119,25);
    }

    fn ak_volume_field(page: USize, i: USize) -> USize {
        // Reuse Sky's four weather fields, including their inspector bounds.
        if page == 1 { return 940+i; }
        let fields: Array<USize,9> = array<Array<USize,9>>(162,163,164,949,950,951,160,952,953);
        return fields[i];
    }

    fn ak_volume_key(field_: USize) -> USize {
        if field_ >= 940 { return 13+(field_-940); }
        return field_-157;
    }

    fn ak_volume_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, w: AkWeather) -> Unit {
        let mut power: Utf8 = "Off";
        if w.volume.enabled && w.enabled { power = "On"; }
        let names: Array<Utf8,5> = array<Array<Utf8,5>>(power,"Lighting","Medium","God Rays","Reset");
        for k in 0..5 {
            let mut active: Bool = app.sky_volume == k;
            if k == 0 { active = w.enabled && w.volume.enabled; }
            ak_ui_button(canvas,ak_volume_action(vp,k),names[k],active,k != 4 || ak_volume_custom(w));
        }
        let labels: Array<Utf8,18> = array<Array<Utf8,18>>("Scattering","Sun intensity","Local intensity","Sun anisotropy","Local anisotropy",
            "Shadow strength","Tint Red","Tint Green","Tint Blue","Fog density","Height falloff","Fog base (m)","Start (m)","End (m)",
            "Edge fade (m)","Cloud cover","Cloud shadow","Depth slices");
        for i in 0..9 {
            let f: USize = ak_volume_field(app.sky_volume,i);
            let r: AkRect = ak_volume_control(vp,i);
            let value: F32 = ak_weather_value(w,ak_volume_key(f));
            ak_ui_text(canvas,AkRect(vp.x+18,r.y,155,r.h),utf8_bytes(labels[(app.sky_volume-1)*9+i]),15,0xffd0e4f6);
            ak_ui_button(canvas,AkRect(r.x-34,r.y,30,r.h),"-",false,true);
            ak_ui_button(canvas,AkRect(r.x+123,r.y,32,r.h),"+",false,true);
            if app.field_ == f { ak_ui_field(canvas,r,app); }
            else {
                let mut text: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
                if f == 953 && value == 0.0 { text = ak_text_copy(utf8_bytes("Auto")); }
                ak_rect(&mut canvas.frame,r,0xff213346);
                ak_ui_text(canvas,AkRect(r.x+6,r.y,108,r.h),slice(&text,0,len(&text)),15,0xffa4efda);
            }
        }
        let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
        let mut medium: AkWeather = w;
        if app.sky_volume == 2 && app.number.moved && app.field_ == app.number.field_ &&
            app.field_ >= 162 && app.field_ <= 164 {
            let key: USize = app.field_-157;
            let value: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            medium = ak_weather_adjust(w,key,ak_weather_bound(key,value));
        }
        let actual: AkWeather = ak_graphics_weather(&g,medium);
        let mut status: Utf8 = "God Rays  /  Shadows and local lights in Vulkan";
        let mut ink: U32 = 0xff9edcca;
        if app.sky_volume == 2 {
            // Extinction still works with god rays off. Show the world-space
            // density profile so a layer far below a mountain is easy to spot.
            if g.configured && (g.values[32] == 1 || g.values[34] == 1) {
                status = "Graphics / Environment disables height fog"; ink = 0xffffc875;
            } else if !actual.enabled || actual.fog == 0.0 {
                status = "Enable Air and raise Fog density"; ink = 0xffffc875;
            } else if actual.falloff == 0.0 {
                status = "Uniform fog. Raise falloff to use Fog base"; ink = 0xffffc875;
            } else {
                let half: F64 = cast<F64>(actual.floor_)+0.69314718056/cast<F64>(actual.falloff);
                let height: Buffer<U8> = ak_property_decimal(floor(half*100.0+0.5)*0.01,true);
                let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("50% fog density at world Y = "));
                ak_text_append(&mut line,slice(&height,0,len(&height)));
                ak_text_append(&mut line,utf8_bytes(" m"));
                ak_ui_text(canvas,AkRect(vp.x+18,vp.y+376,348,24),slice(&line,0,len(&line)),14,ink);
                return;
            }
        } else if g.configured && (g.values[2] == 0 || g.values[32] == 1 || g.values[34] == 1) {
            status = "Graphics overrides Sky, Fog or Volumetrics"; ink = 0xffffc875;
        } else if !actual.enabled || !w.volume.enabled {
            status = "God Rays off   /   Toggle to enable"; ink = 0xffffc875;
        } else if actual.fog == 0.0 {
            status = "Increase fog density in Medium to see rays"; ink = 0xffffc875;
        } else if w.volume.values[0] == 0.0 {
            status = "Increase scattering in Lighting to see rays"; ink = 0xffffc875;
        }
        ak_ui_text(canvas,AkRect(vp.x+18,vp.y+376,348,24),utf8_bytes(status),14,ink);
    }

    fn ak_volume_click(app: &mut AkEditor, vp: AkRect, w: AkWeather, x: I32, y: I32) -> Unit {
        for k in 0..5 {
            if !ak_rect_hit(ak_volume_action(vp,k),x,y) { continue; }
            if k == 0 {
                let mut enabled: F32 = 1.0;
                if w.enabled && w.volume.enabled { enabled = 0.0; }
                ak_weather_edit(&mut app.doc,27,enabled);
            } else if k < 3 { app.sky_volume = k; }
            else { ak_weather_rays(&mut app.doc,k == 4); }
            return;
        }
        for i in 0..9 {
            let r: AkRect = ak_volume_control(vp,i);
            if y < r.y || y >= r.y+r.h { continue; }
            let f: USize = ak_volume_field(app.sky_volume,i);
            let key: USize = ak_volume_key(f);
            let v: F32 = ak_weather_value(w,key);
            if ak_rect_hit(r,x,y) {
                app.text = ak_property_decimal(cast<F64>(v),true);
                app.field_ = f;
                app.caret = AkCaret(len(&app.text),0);
            } else if ak_rect_hit(AkRect(r.x-34,r.y,30,r.h),x,y) || ak_rect_hit(AkRect(r.x+123,r.y,32,r.h),x,y) {
                let mut delta: F32 = cast<F32>(ak_number_step(f)*10.0);
                if f == 953 { delta = 4.0; }
                if x < r.x { delta = -delta; }
                let mut n: F32 = v+delta;
                if f == 953 {
                    if v == 0.0 && delta > 0.0 { n = 16.0; }
                    if v == 16.0 && delta < 0.0 { n = 0.0; }
                }
                n = ak_number_bound(&app.doc,f,n);
                if n != v { ak_weather_edit(&mut app.doc,key,n); }
            }
            return;
        }
    }

    fn ak_leaf_control(vp: AkRect, i: USize) -> AkRect {
        return AkRect(vp.x+22,vp.y+145+cast<I32>(i)*56,244,24);
    }

    fn ak_leaf_track(app: &mut AkEditor, x: I32) -> Unit {
        let gain: F32 = ak_math_clamp(2.0*cast<F32>(x-app.number.x)/cast<F32>(app.number.track),0.0,2.0);
        app.text = ak_property_decimal(cast<F64>(floor(gain*100.0+0.5)/100.0),true);
        app.caret = AkCaret(len(&app.text),0);
    }

    fn ak_leaf_panel(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, w: AkWeather) -> Unit {
        ak_ui_text(canvas,AkRect(vp.x+20,vp.y+84,264,26),utf8_bytes("TreeGen   /   Foliage lighting"),16,0xffa4efda);
        ak_ui_button(canvas,ak_volume_action(vp,4),"Reset",false,ak_leaf_custom(w));
        let labels: Array<Utf8,4> = array<Array<Utf8,4>>("Transmission","Canopy AO","Bounce","Bark lift");
        for i in 0..4 {
            let r: AkRect = ak_leaf_control(vp,i);
            let box: AkRect = AkRect(r.x+r.w+14,r.y,79,r.h);
            let mut v: F32 = ak_leaf_light(w,i);
            if app.field_ == 955+i && app.number.moved {
                v = ak_math_clamp(parse_decimal_f32(slice(&app.text,0,len(&app.text))),0.0,2.0);
            }
            let fill: I32 = cast<I32>(floor(v*0.5*cast<F32>(r.w-1)+0.5));
            ak_ui_text(canvas,AkRect(r.x,r.y-24,r.w,22),utf8_bytes(labels[i]),15,0xffd0e4f6);
            ak_rect(&mut canvas.frame,AkRect(r.x,r.y+10,r.w,4),0xff334659);
            if fill > 0 { ak_rect(&mut canvas.frame,AkRect(r.x,r.y+10,fill,4),0xff50b3a0); }
            ak_rect(&mut canvas.frame,AkRect(r.x+r.w/2,r.y+6,1,12),0xff8096aa);
            ak_rect(&mut canvas.frame,AkRect(r.x+fill-3,r.y+4,7,16),0xffa4efda);
            if app.field_ == 955+i { ak_ui_field(canvas,box,app); }
            else {
                let text: Buffer<U8> = ak_property_decimal(cast<F64>(v),true);
                ak_rect(&mut canvas.frame,box,0xff213346);
                ak_ui_text(canvas,AkRect(box.x+6,box.y,box.w-10,box.h),slice(&text,0,len(&text)),15,0xffa4efda);
            }
        }
        ak_ui_text(canvas,AkRect(vp.x+20,vp.y+355,345,22),utf8_bytes("All TreeGen materials in this scene"),14,0xffd0e4f6);
        ak_ui_text(canvas,AkRect(vp.x+20,vp.y+377,345,22),utf8_bytes("Vulkan    /    0 to 2    /    1 = asset value"),14,0xff9edcca);
    }

    fn ak_leaf_click(app: &mut AkEditor, vp: AkRect, w: AkWeather, x: I32, y: I32) -> Unit {
        if ak_rect_hit(ak_volume_action(vp,4),x,y) { ak_weather_leaf_reset(&mut app.doc); return; }
        for i in 0..4 {
            let r: AkRect = ak_leaf_control(vp,i);
            let v: F64 = cast<F64>(ak_leaf_light(w,i));
            if ak_rect_hit(r,x,y) {
                app.field_ = 955+i;
                app.number = AkNumberDrag(app.field_,r.x,v,true,r.w-1);
                ak_leaf_track(app,x);
                return;
            }
            if ak_rect_hit(AkRect(r.x+r.w+14,r.y,79,r.h),x,y) {
                app.field_ = 955+i;
                app.text = ak_property_decimal(v,true);
                app.caret = AkCaret(len(&app.text),0);
                return;
            }
        }
    }

    fn ak_sky_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, focus: F32) -> Unit {
        ak_sky_draw_runtime(canvas,app,vp,focus,0);
    }

    fn ak_sky_draw_runtime(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect, focus: F32, runtime: USize) -> Unit {
        if app.play.active || vp.w < 395 || vp.h < 418 { return; }
        ak_ui_button(canvas,ak_sky_button(vp),"Sky",app.sky_panel && app.sky_page == 0,true);
        ak_ui_button(canvas,ak_post_button(vp),"Post FX",app.sky_panel && app.sky_page != 0,true);
        if !app.play.panel && vp.w >= 630 { ak_ui_button(canvas,AkRect(vp.x+348,vp.y+7,74,26),"Grade",app.grade.open,true); }
        if !app.sky_panel { return; }
        if app.sky_page != 0 { ak_post_panel_runtime(canvas,app,vp,focus,runtime); return; }
        let mut w: AkWeather = app.doc.live.scene.world.weather;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); w.enabled = false; }
        let x: I32 = vp.x+8;
        let y: I32 = vp.y+39;
        let mut width: I32 = 269;
        if app.sky_volume != 0 { width = 368; }
        ak_rect(&mut canvas.frame,AkRect(x,y,368,38),0xff101b26);
        ak_rect(&mut canvas.frame,AkRect(x,y+38,width,330),0xff101b26);
        ak_ui_button(canvas,AkRect(x+6,y+6,42,28),"Air",w.enabled,true);
        ak_ui_button(canvas,AkRect(x+52,y+6,56,28),"Water",w.enabled && w.water,true);
        ak_ui_button(canvas,AkRect(x+112,y+6,86,28),"Geo / time",app.sky_geo,true);
        ak_ui_button(canvas,AkRect(x+202,y+6,91,28),"Volumetric",app.sky_volume == 1 || app.sky_volume == 2,true);
        ak_ui_button(canvas,AkRect(x+297,y+6,65,28),"TreeGen",app.sky_volume == 3,true);
        if app.sky_volume == 3 { ak_leaf_panel(canvas,app,vp,w); return; }
        if app.sky_volume != 0 { ak_volume_panel(canvas,app,vp,w); return; }
        if app.sky_geo {
            let c: AkGeoClock = ak_weather_clock(w);
            let labels: Array<Utf8,10> = array<Array<Utf8,10>>("Latitude","Longitude E","UTC offset (min)","Year","Month","Day","Hour","Minute","Second","North (deg)");
            for i in 0..10 {
                let r: AkRect = AkRect(x+132,y+42+cast<I32>(i)*29,131,25);
                ak_ui_text(canvas,AkRect(x+10,r.y,119,r.h),utf8_bytes(labels[i]),14,0xffd0e4f6);
                if app.field_ == 920+i { ak_ui_field(canvas,r,app); }
                else {
                    let text: Buffer<U8> = ak_property_decimal(cast<F64>(c.values[i]),false);
                    ak_rect(&mut canvas.frame,r,0xff213346);
                    ak_ui_text(canvas,AkRect(r.x+6,r.y,121,25),slice(&text,0,len(&text)),15,0xffa4efda);
                }
            }
            let mut label: Utf8 = "Manual  /  Enable geographic sky";
            if c.active { label = "Geographic sky ON  /  Manual"; }
            ak_ui_button(canvas,AkRect(x+6,y+332,257,28),label,c.active,true);
            return;
        }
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
        if !app.play.panel && vp.w >= 630 && ak_rect_hit(AkRect(vp.x+348,vp.y+7,74,26),x,y) {
            ak_cc_open(app); return true;
        }
        if ak_rect_hit(ak_sky_button(vp),x,y) || ak_rect_hit(ak_post_button(vp),x,y) {
            let mut page: USize = 0;
            if ak_rect_hit(ak_post_button(vp),x,y) { page = 1; }
            app.sky_panel = !app.sky_panel || (app.sky_page == 0) != (page == 0);
            app.sky_page = page;
            app.play.panel = false;
            app.fx_solo = 0;
            app.land.open = false;
            app.material_panel = false;
            app.graph.open = false;
            return true;
        }
        if app.sky_panel && app.sky_page != 0 { return ak_post_click(app,vp,x,y); }
        if app.sky_panel && !app.sky_geo && app.sky_volume == 0 && vp.h >= 440 {
            for i in 0..3 {
                if ak_rect_hit(ak_sea_button(vp,i),x,y) {
                    ak_weather_sea(&mut app.doc,i);
                    return true;
                }
            }
        }
        if !app.sky_panel || !ak_sky_panel_hit(&*app,vp,x,y) { return false; }
        let mut w: AkWeather = app.doc.live.scene.world.weather;
        if !w.enabled && !ak_weather_valid(w) { w = ak_weather_default(); w.enabled = false; }
        if y < vp.y+77 {
            let mut toggle: F32 = 1.0;
            if ak_rect_hit(AkRect(vp.x+305,vp.y+45,65,28),x,y) {
                app.sky_geo = false;
                if app.sky_volume == 3 { app.sky_volume = 0; } else { app.sky_volume = 3; }
            } else if ak_rect_hit(AkRect(vp.x+210,vp.y+45,91,28),x,y) {
                app.sky_geo = false;
                if app.sky_volume == 0 || app.sky_volume == 3 { app.sky_volume = 1; } else { app.sky_volume = 0; }
            } else if ak_rect_hit(AkRect(vp.x+120,vp.y+45,86,28),x,y) {
                app.sky_volume = 0; app.sky_geo = !app.sky_geo;
            } else if ak_rect_hit(AkRect(vp.x+14,vp.y+45,42,28),x,y) {
                if w.enabled { toggle = 0.0; }
                ak_weather_edit(&mut app.doc,11,toggle);
            } else if ak_rect_hit(AkRect(vp.x+60,vp.y+45,56,28),x,y) {
                if w.water && w.enabled { toggle = 0.0; }
                ak_weather_edit(&mut app.doc,12,toggle);
            }
            return true;
        }
        if app.sky_volume == 3 { ak_leaf_click(app,vp,w,x,y); return true; }
        if app.sky_volume != 0 { ak_volume_click(app,vp,w,x,y); return true; }
        if app.sky_geo {
            if y >= vp.y+371 && y < vp.y+399 { ak_weather_geo(&mut app.doc,10,0.0); }
            else if x >= vp.x+140 && y >= vp.y+81 && y < vp.y+371 {
                let k: USize = cast<USize>((y-vp.y-81)/29);
                let c: AkGeoClock = ak_weather_clock(w);
                app.text = ak_property_decimal(cast<F64>(c.values[k]),false);
                app.field_ = 920+k; app.caret = AkCaret(len(&app.text),0);
            }
            return true;
        }
        let increments: Array<F32,11> = array<Array<F32,11>>(0.5,60.0,0.2,0.05,0.5,0.002,0.001,0.5,0.25,0.025,0.05);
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
