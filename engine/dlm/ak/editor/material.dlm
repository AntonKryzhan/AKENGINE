module ak.editor.material
import ak.editor.viewport

native {
    fn ak_mat_visible(app: &AkEditor) -> Bool {
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) == 0 { return false; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        return (app.doc.live.scene.world.entities[slot].components & U32(80)) == 16 && ak_edit_mesh(&app.doc,slot) != 0;
    }

    fn ak_mat_layout(vp: AkRect) -> AkRect {
        if vp.w < 322 || vp.h < 468 { return zero<AkRect>(); }
        let mut h: I32 = vp.h-96;
        if h > 510 { h = 510; }
        return AkRect(vp.x+vp.w-306,vp.y+42,298,h);
    }

    fn ak_mat_toggle(panel: AkRect) -> AkRect { return AkRect(panel.x+196,panel.y-35,102,29); }

    fn ak_mat_channel(i: USize) -> USize {
        let fields: Array<USize,11> = array<Array<USize,11>>(103,104,105,106,107,147,148,108,109,110,111);
        return fields[i];
    }

    fn ak_mat_limit(field_: USize) -> F32 {
        if field_ == 147 { return 3.0; }
        if field_ >= 108 && field_ <= 110 { return 8.0; }
        return 1.0;
    }

    fn ak_mat_value(m: AkSurfaceEdit, field_: USize) -> F32 {
        if field_ <= 105 { return ak_edit_axis(m.color,field_-103); }
        if field_ == 106 { return m.roughness; }
        if field_ == 107 { return m.metallic; }
        if field_ <= 110 { return ak_edit_axis(m.emission,field_-108); }
        if field_ == 111 { return m.opacity; }
        if field_ == 147 { return m.normal_scale; }
        return m.occlusion;
    }

    fn ak_mat_spacing(panel: AkRect) -> I32 { return (panel.h-192)/11; }

    fn ak_mat_slider(panel: AkRect, i: USize) -> AkRect {
        let pitch: I32 = ak_mat_spacing(panel);
        return AkRect(panel.x+113,panel.y+188+cast<I32>(i)*pitch,118,pitch);
    }

    fn ak_mat_drag(app: &mut AkEditor, vp: AkRect, x: I32, release: Bool) -> Unit {
        let panel: AkRect = ak_mat_layout(vp);
        let id: AkEntityId = app.drag.id;
        if panel.w == 0 || id.index != app.doc.live.selected.index || id.generation != app.doc.live.selected.generation ||
            !ak_mat_visible(&*app) { app.drag = zero<AkDrag>(); return; }
        let bar: AkRect = ak_mat_slider(panel,0);
        let field_: USize = app.material_field;
        let v: F32 = ak_math_saturate(cast<F32>(x-bar.x)/cast<F32>(bar.w))*ak_mat_limit(field_);
        let mut edit: AkSurfaceEdit = app.material_draft;
        if field_ <= 105 { ak_edit_set_axis(&mut edit.color,field_-103,v); }
        else if field_ == 106 { edit.roughness = v; }
        else if field_ == 107 { edit.metallic = v; }
        else if field_ <= 110 { ak_edit_set_axis(&mut edit.emission,field_-108,v); }
        else if field_ == 111 { edit.opacity = v; }
        else if field_ == 147 { edit.normal_scale = v; }
        else { edit.occlusion = v; }
        app.material_draft = edit;
        if !release { return; }
        app.drag = zero<AkDrag>();
        let slot: USize = cast<USize>(id.index)-1;
        if !ak_surface_edit_valid(edit) || ak_mat_value(ak_edit_surface_base(&app.doc.library,slot),field_) == v { return; }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        next.scene.world.entities[slot].surface = edit;
        ak_edit_apply(&mut app.doc,move next,true,false);
    }

    fn ak_mat_tile(panel: AkRect, i: USize) -> AkRect {
        return AkRect(panel.x+10+cast<I32>(i)*56,panel.y+98,54,55);
    }

    fn ak_mat_input(panel: AkRect) -> AkRect { return AkRect(panel.x+10,panel.y+155,243,28); }

    fn ak_mat_press(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        let panel: AkRect = ak_mat_layout(vp);
        if panel.w == 0 || !ak_mat_visible(&*app) { return false; }
        if ak_rect_hit(ak_mat_toggle(panel),x,y) {
            if button == 1 { app.material_panel = !app.material_panel; app.material_map = 0; app.graph.open = false; app.sky_panel = false; app.land.open = false; }
            return true;
        }
        if !app.material_panel || !ak_rect_hit(panel,x,y) { return false; }
        if button != 1 { return true; }
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_editor_reset_message(app);
        if ak_rect_hit(AkRect(panel.x+107,panel.y+60,178,28),x,y) {
            if app.doc.live.scene.world.entities[slot].surface.enabled { ak_edit_property(&mut app.doc,102,utf8_bytes("asset")); }
            else { ak_edit_property(&mut app.doc,102,utf8_bytes("custom")); }
            return true;
        }
        for i in 0..5 {
            if ak_rect_hit(ak_mat_tile(panel,i),x,y) {
                app.material_map = i;
                app.files = true;
                app.hierarchy = 0;
                resize(&mut app.filter,0);
                if !app.scanned { ak_editor_scan(app); }
                return true;
            }
        }
        let map_field: USize = 149+app.material_map;
        if ak_rect_hit(ak_mat_input(panel),x,y) { ak_editor_begin_text(app,map_field); return true; }
        if ak_rect_hit(AkRect(panel.x+258,panel.y+155,30,28),x,y) {
            ak_edit_property(&mut app.doc,map_field,utf8_bytes("-"));
            return true;
        }
        for i in 0..11 {
            let bar: AkRect = ak_mat_slider(panel,i);
            if ak_rect_hit(AkRect(bar.x-4,bar.y,bar.w+8,bar.h),x,y) {
                app.drag = zero<AkDrag>();
                app.drag.button = 1;
                app.drag.axis = 5;
                app.drag.id = app.doc.live.selected;
                app.material_field = ak_mat_channel(i);
                app.material_draft = ak_edit_surface_base(&app.doc.library,slot);
                ak_mat_drag(app,vp,x,false);
                return true;
            }
        }
        return true;
    }

    fn ak_mat_texel(lib: &AkMeshLibrary, material: AkMeshMaterial, slot: USize, u: F32, v: F32, size: F32) -> AkTextureSample {
        let index: USize = ak_material_image(material,slot);
        if index == 0 || index >= len(&lib.textures) { return AkTextureSample(AkVec3(1.0,1.0,1.0),1.0); }
        let tex: &AkTexture = &lib.textures[index];
        let ratio: F64 = cast<F64>(tex.levels[0].width)/cast<F64>(size);
        let mut map: AkTextureMap = material.texture;
        map.clamp_ = ak_material_clamp(material,slot);
        return ak_texture_sample(tex,map,cast<F64>(u),cast<F64>(v),ratio*ratio,&lib.linear);
    }

    fn ak_mat_shade(base: AkVec3, normal: AkVec3, emission: AkVec3, rough: F32, metal: F32, ao: F32) -> AkVec3 {
        let v: AkVec3 = AkVec3(0.0,0.0,1.0);
        let key: AkVec3 = ak_geo_normalize(AkVec3(-0.54,0.65,0.58),v);
        let fill: AkVec3 = ak_geo_normalize(AkVec3(0.76,0.25,-0.4),v);
        let f0: AkVec3 = ak_raster_lerp(AkVec3(0.04,0.04,0.04),base,metal);
        let r: F32 = ak_math_clamp(rough,0.045,1.0);
        let alpha2: F32 = r*r*r*r;
        let direct: AkVec3 = ak_geo_scale(ak_raster_brdf(normal,v,key,base,f0,metal,alpha2),5.0);
        let edge: AkVec3 = ak_geo_scale(ak_raster_brdf(normal,v,fill,base,f0,metal,alpha2),2.2);
        let ambient: AkVec3 = ak_geo_scale(base,(0.25+0.12*normal.y)*ao);
        return ak_raster_tone(ak_geo_add(ak_geo_add(direct,edge),ak_geo_add(ambient,emission)));
    }

    fn ak_mat_sphere(frame: &mut AkFrameBuffer, panel: AkRect, lib: &AkMeshLibrary, mat: AkMeshMaterial, m: AkSurfaceEdit) -> Unit {
        let left: USize = cast<USize>(panel.x+12);
        let top: USize = cast<USize>(panel.y+7);
        for y in 0..84 {
            for x in 0..84 {
                let px: F32 = (cast<F32>(x)-41.5)/41.0;
                let py: F32 = (41.5-cast<F32>(y))/41.0;
                let z2: F32 = 1.0-px*px-py*py;
                if z2 <= 0.0 { continue; }
                let mut n: AkVec3 = AkVec3(px,py,sqrt(z2));
                let geometric: AkVec3 = n;
                let u: F32 = 0.5+px*0.5;
                let v: F32 = 0.5+py*0.5;
                let tex: AkTextureSample = ak_mat_texel(lib,mat,0,u,v,82.0);
                if tex.alpha <= 0.00001 { continue; }
                let base: AkVec3 = ak_raster_product(m.color,ak_geo_scale(tex.color,1.0/tex.alpha));
                if mat.maps.images[0] != 0 {
                    let rgb: AkVec3 = ak_mat_texel(lib,mat,1,u,v,82.0).color;
                    let t: AkVec3 = ak_geo_normalize(AkVec3(n.z,0.0,-n.x),AkVec3(1.0,0.0,0.0));
                    let b: AkVec3 = ak_geo_cross(t,n);
                    let slope: AkVec3 = ak_geo_add(ak_geo_scale(t,rgb.x*2.0-1.0),ak_geo_scale(b,rgb.y*2.0-1.0));
                    n = ak_geo_normalize(ak_geo_add(ak_geo_scale(slope,m.normal_scale),ak_geo_scale(n,rgb.z*2.0-1.0)),n);
                }
                let rm: AkVec3 = ak_mat_texel(lib,mat,2,u,v,82.0).color;
                let occ: AkVec3 = ak_mat_texel(lib,mat,3,u,v,82.0).color;
                let glow: AkVec3 = ak_raster_product(m.emission,ak_mat_texel(lib,mat,4,u,v,82.0).color);
                let s: AkSurfaceSample = ak_shader_eval(lib,mat,AkVec3(u,v,0.0),n,AkVec3(0.0,0.0,1.0),n,geometric,
                    AkSurfaceSample(base,glow,rm.y*m.roughness,rm.z*m.metallic,1.0-m.occlusion*(1.0-occ.x),tex.alpha*m.opacity,zero<AkVec3>()));
                if ak_geo_length_squared(s.tangent) > 0.000000000001 {
                    let t: AkVec3 = AkVec3(geometric.z,0.0,-geometric.x);
                    n = ak_shader_normal(geometric,t,ak_geo_cross(t,geometric),s.tangent);
                }
                let color: AkVec3 = ak_mat_shade(s.base,n,s.emission,s.rough,s.metal,s.ao);
                let at: USize = (y+top)*frame.width+left+x;
                let mut bg: U32 = 0xff24313f;
                if (x/7+y/7)%2 == 0 { bg = 0xff384655; }
                frame.pixels[at] = ak_raster_mix(bg,color,s.opacity*ak_math_saturate(z2*26.0),&lib.linear);
            }
        }
    }

    fn ak_editor_bitmap(frame: &mut AkFrameBuffer, x: I32, y: I32, w: USize, h: USize, pixels: &Buffer<U32>, start: USize) -> Unit {
        if x < 0 || y < 0 || cast<USize>(x)+w > frame.width || cast<USize>(y)+h > frame.height || start+w*h > len(pixels) { return; }
        if frame.paint.active { ak_paint_image(&mut frame.paint,cast<USize>(x),cast<USize>(y),w,h,pixels,start,w); }
        else {
            for j in 0..h {
                let base: USize = (cast<USize>(y)+j)*frame.width+cast<USize>(x);
                for i in 0..w { frame.pixels[base+i] = (*pixels)[start+j*w+i]; }
            }
        }
    }

    fn ak_material_thumbnail(c: &mut AkCanvas, x: I32, y: I32, size: USize, lib: &AkMeshLibrary, mat: AkMeshMaterial, slot: USize) -> Bool {
        let id: USize = ak_material_image(mat,slot);
        if id == 0 || id >= len(&lib.textures) || len(&lib.textures[id].levels) == 0 { return false; }
        let mut pixels: Buffer<U32> = buffer<U32>(size*size);
        let side: F32 = cast<F32>(size);
        for j in 0..size {
            for i in 0..size {
                let tex: AkTextureSample = ak_mat_texel(lib,mat,slot,(cast<F32>(i)+0.5)/side,1.0-(cast<F32>(j)+0.5)/side,side);
                let mut bg: U32 = 0xff29323f;
                if (i/5+j/5)%2 == 0 { bg = 0xff55606d; }
                let mut rgb: AkVec3 = zero<AkVec3>();
                if tex.alpha > 0.00001 { rgb = ak_geo_divide(tex.color,tex.alpha); }
                pixels[j*size+i] = ak_raster_mix(bg,rgb,tex.alpha,&lib.linear);
            }
        }
        ak_editor_bitmap(&mut c.frame,x,y,size,size,&pixels,0);
        return true;
    }

    fn ak_mat_tiles(canvas: &mut AkCanvas, panel: AkRect, lib: &AkMeshLibrary, mat: AkMeshMaterial, current: USize) -> Unit {
        let names: Array<Utf8,5> = array<Array<Utf8,5>>("Base","Nrm","M/R","AO","Emit");
        for i in 0..5 {
            let r: AkRect = ak_mat_tile(panel,i);
            let mut bg: U32 = 0xff253446;
            if i == current { bg = 0xff116b5e; }
            ak_rect(&mut canvas.frame,r,bg);
            if !ak_material_thumbnail(canvas,r.x+12,r.y+3,30,lib,mat,i) { ak_label(canvas,AkRect(r.x+20,r.y+4,30,26),"+",0xff9adacd); }
            ak_ui_text(canvas,AkRect(r.x+11,r.y+33,42,21),utf8_bytes(names[i]),14,0xffd5eeee);
        }
    }

    fn ak_mat_panel(canvas: &mut AkCanvas, app: &AkEditor, panel: AkRect) -> Unit {
        let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
        let lib: &AkMeshLibrary = &app.doc.library;
        let material: AkMeshMaterial = ak_edit_material(lib,slot);
        let e: &AkEntity = &app.doc.live.scene.world.entities[slot];
        let mut m: AkSurfaceEdit = ak_edit_surface_base(lib,slot);
        if app.drag.axis == 5 { m = app.material_draft; }
        ak_rect(&mut canvas.frame,AkRect(panel.x-2,panel.y-2,panel.w+4,panel.h+4),0xff34495d);
        ak_rect(&mut canvas.frame,panel,0xff101b26);
        ak_mat_sphere(&mut canvas.frame,panel,lib,material,m);
        ak_label(canvas,AkRect(panel.x+107,panel.y+6,180,25),"PBR MATERIAL",0xff98e8d6);
        let swatch: U32 = ak_raster_mix(0,m.color,1.0,&lib.linear);
        let glow: U32 = ak_raster_mix(0,ak_raster_tone(m.emission),1.0,&lib.linear);
        ak_rect(&mut canvas.frame,AkRect(panel.x+107,panel.y+35,87,18),swatch);
        ak_rect(&mut canvas.frame,AkRect(panel.x+198,panel.y+35,87,18),glow);
        let reset: AkRect = AkRect(panel.x+107,panel.y+60,178,28);
        if e.surface.enabled { ak_ui_button(canvas,reset,"Restore asset",false,true); }
        else { ak_ui_button(canvas,reset,"Edit instance",true,true); }
        ak_mat_tiles(canvas,panel,lib,material,app.material_map);
        let input: AkRect = ak_mat_input(panel);
        if app.field_ != 149+app.material_map {
            ak_rect(&mut canvas.frame,input,0xff1d2b3b);
            let label: AkRect = AkRect(input.x+6,input.y,input.w-12,input.h);
            if app.material_map < len(&e.maps) && len(&e.maps[app.material_map].path) != 0 {
                let path: &Buffer<U8> = &e.maps[app.material_map].path;
                ak_ui_text(canvas,label,slice(path,0,len(path)),15,0xffc7e9f8);
            } else if ak_material_image(material,app.material_map) != 0 { ak_label(canvas,label,"From asset",0xff91baca); }
            else { ak_label(canvas,label,"Pick texture or enter path",0xff91baca); }
        }
        ak_ui_button(canvas,AkRect(panel.x+258,panel.y+155,30,28),"X",false,true);
        let rgb: Array<U32,3> = array<Array<U32,3>>(0xfffa806f,0xff76dca1,0xff6faaff);
        for i in 0..11 {
            let field_: USize = ak_mat_channel(i);
            let bar: AkRect = ak_mat_slider(panel,i);
            let value: F32 = ak_mat_value(m,field_);
            let width: I32 = cast<I32>(floor(ak_math_saturate(value/ak_mat_limit(field_))*cast<F32>(bar.w)+0.5));
            let mut color: U32 = 0xff60d6c1;
            if field_ <= 105 { color = rgb[field_-103]; }
            if field_ >= 108 && field_ <= 110 { color = rgb[field_-108]; }
            ak_ui_text(canvas,AkRect(panel.x+12,bar.y,99,bar.h),utf8_bytes(ak_property_label(field_)),15,0xffcbdbe8);
            let middle: I32 = bar.y+bar.h/2;
            ak_rect(&mut canvas.frame,AkRect(bar.x,middle-2,bar.w,4),0xff30445a);
            ak_rect(&mut canvas.frame,AkRect(bar.x,middle-2,width,4),color);
            ak_rect(&mut canvas.frame,AkRect(bar.x+width-2,middle-6,5,12),color);
            let text: Buffer<U8> = ak_property_decimal(floor(cast<F64>(value)*100.0+0.5)/100.0,true);
            ak_ui_text(canvas,AkRect(bar.x+bar.w+11,bar.y,51,bar.h),slice(&text,0,len(&text)),15,0xffe6f4ff);
        }
    }
}
