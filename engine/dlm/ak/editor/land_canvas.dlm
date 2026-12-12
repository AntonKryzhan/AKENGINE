module ak.editor.land_canvas
import ak.editor.shader_canvas

native {
    fn ak_land_button(vp: AkRect, i: USize) -> AkRect { return AkRect(vp.x+8,vp.y+7+cast<I32>(i)*29,113,26); }

    fn ak_land_draw(canvas: &mut AkCanvas, app: &AkEditor, vp: AkRect) -> Unit {
        if app.play.active || vp.w < 360 || vp.h < 365 { return; }
        ak_ui_button(canvas,ak_land_button(vp,0),"Landscape",app.land.open,true);
        if !app.land.open { return; }
        ak_ui_button(canvas,ak_land_button(vp,1),"+ Terrain",false,true);
        if !ak_land_selected(&app.doc) { return; }
        ak_ui_button(canvas,ak_land_button(vp,8),"+ Grass",false,true);
        ak_ui_button(canvas,ak_land_button(vp,9),"+ Pines",false,true);
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Raise","Lower","Flatten","Smooth");
        for i in 0..4 {
            ak_ui_button(canvas,ak_land_button(vp,2+i),names[i],app.land.brush == cast<U32>(1+i),true);
        }
        for i in 0..2 {
            let rect: AkRect = ak_land_button(vp,i+6);
            let mut value: F32 = app.land.radius;
            let mut text: Buffer<U8> = ak_text_copy(utf8_bytes("R "));
            if i == 1 { value = app.land.strength; text = ak_text_copy(utf8_bytes("S ")); }
            let amount: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
            ak_text_append(&mut text,slice(&amount,0,len(&amount)));
            ak_rect(&mut canvas.frame,rect,0xff152333);
            ak_ui_button(canvas,AkRect(rect.x,rect.y,25,26),"-",false,true);
            ak_ui_text(canvas,AkRect(rect.x+28,rect.y,58,26),slice(&text,0,len(&text)),13,0xffb7e7e2);
            ak_ui_button(canvas,AkRect(rect.x+86,rect.y,27,26),"+",false,true);
        }
    }

    fn ak_land_click(app: &mut AkEditor, vp: AkRect, x: I32, y: I32, button: U32) -> Bool {
        if app.play.active || vp.w < 360 || vp.h < 365 || button != 1 { return false; }
        if ak_rect_hit(ak_land_button(vp,0),x,y) {
            app.sky_panel = false;
            app.land = AkLandTools(!app.land.open,0,3.0,0.7);
            app.graph.open = false;
            app.material_panel = false;
            return true;
        }
        if !app.land.open { return false; }
        if ak_rect_hit(ak_land_button(vp,1),x,y) {
            let focus: AkWorldPosition = app.view.focus;
            if ak_land_create(&mut app.doc,focus,64.0,64,10.0,17) {
                app.view.ortho = false; app.reveal = true; app.files = false;
                ak_view_frame(&mut app.view,&app.doc,true);
            }
            return true;
        }
        if !ak_land_selected(&app.doc) { return false; }
        for i in 0..4 {
            if ak_rect_hit(ak_land_button(vp,i+2),x,y) {
                let mode: U32 = cast<U32>(i+1);
                if mode == app.land.brush { app.land.brush = 0; } else { app.land.brush = mode; }
                return true;
            }
        }
        let seed: U32 = cast<U32>(app.doc.next%4294967295);
        if ak_rect_hit(ak_land_button(vp,8),x,y) {
            ak_land_scatter(&mut app.doc,AkPlantBand(false,480,seed,38.0,-32768.0,32768.0,0.6,1.3));
            return true;
        }
        if ak_rect_hit(ak_land_button(vp,9),x,y) {
            ak_land_scatter(&mut app.doc,AkPlantBand(true,80,seed,32.0,-32768.0,32768.0,0.65,1.35));
            return true;
        }
        let mut k: F32 = 1.25;
        if x < vp.x+65 { k = 0.8; }
        if ak_rect_hit(ak_land_button(vp,6),x,y) { app.land.radius = ak_math_clamp(app.land.radius*k,0.05,1024.0); return true; }
        if ak_rect_hit(ak_land_button(vp,7),x,y) { app.land.strength = ak_math_clamp(app.land.strength*k,0.01,100.0); return true; }
        if app.land.brush == 0 { return false; }
        let camera: AkRasterCamera = ak_view_camera(app.view);
        let rotation: AkQuat = ak_view_rotation(app.view);
        let u: F32 = (cast<F32>(x-vp.x)*2.0/cast<F32>(vp.w)-1.0)*camera.tangent_x;
        let v: F32 = (1.0-cast<F32>(y-vp.y)*2.0/cast<F32>(vp.h))*camera.tangent_y;
        let mut d: AkVec3 = ak_geo_rotate(rotation,AkVec3(u,v,1.0));
        let mut eye: AkWorldPosition = camera.position;
        if app.view.ortho {
            d = ak_geo_rotate(rotation,AkVec3(0.0,0.0,1.0));
            eye = ak_world_add_offset(eye,ak_geo_rotate(rotation,AkVec3(u,v,0.0)),1024.0);
        }
        let mut hit: AkTerrainPoint = zero<AkTerrainPoint>();
        {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            let t: AkEulerTransform = e.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
            let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
            let origin: AkVec3 = ak_geo_rotate(inv,ak_world_relative(eye,ak_ecs_position(e),1024.0));
            if abs(t.scale.x*t.scale.y*t.scale.z) < 0.000001 { return true; }
            let scale: AkVec3 = AkVec3(1.0/t.scale.x,1.0/t.scale.y,1.0/t.scale.z);
            hit = ak_terrain_pick(&e.terrain,ak_raster_product(origin,scale),ak_raster_product(ak_geo_rotate(inv,d),scale));
        }
        if hit.hit {
            let r: F32 = app.land.radius;
            let mut strength: F32 = app.land.strength;
            let mut kind: U32 = 1;
            if app.land.brush == 2 { strength = -strength; }
            if app.land.brush == 3 { kind = 2; strength = hit.p.y; }
            if app.land.brush == 4 { kind = 3; }
            ak_land_sculpt(&mut app.doc,kind,hit.p.x,hit.p.z,r,strength);
        }
        return true;
    }
}
