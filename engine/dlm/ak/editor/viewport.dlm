module ak.editor.viewport
import ak.editor.canvas
import ak.editor.commands
import ak.editor.colliders

native {
    record AkViewport repr(C) { frame: AkFrameBuffer; pass_: AkRasterPass; }

    fn ak_grid_edge(value: F32, spacing: F32) -> F32 {
        return abs(value-floor(value/spacing+0.5)*spacing);
    }

    fn ak_view_grid(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, view: AkView, camera: AkRasterCamera) -> Unit {
        let q: AkQuat = ak_view_rotation(view);
        let right: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0));
        let up: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let front: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let width: F32 = cast<F32>(frame.width);
        let height: F32 = cast<F32>(frame.height);
        let mut spacing: F32 = 0.015625;
        let units: F32 = ak_view_units(view,height);
        while spacing < 24.0*units { spacing = spacing*2.0; }
        let mut origin: AkVec3 = ak_world_relative(camera.position,view.focus,1024.0);
        origin.x = origin.x+cast<F32>(view.focus.x);
        origin.z = origin.z+cast<F32>(view.focus.z);
        let major_color: U32 = 0xff38495a;
        for row in 0..frame.height {
            let fy: F32 = (1.0-(cast<F32>(row)+0.5)*2.0/height)*camera.tangent_y;
            let mut center: AkVec3 = ak_geo_add(origin,ak_geo_scale(up,fy));
            let mut step: F32 = units;
            let mut vertical: F32 = step;
            if !view.ortho {
                let ray: AkVec3 = ak_geo_add(front,ak_geo_scale(up,fy));
                if abs(ray.y) < 0.00001 || abs(origin.y) < 0.00001 { continue; }
                let depth: F32 = -origin.y/ray.y;
                if depth < camera.near || depth > camera.far || depth > 7.0*view.distance { continue; }
                center = ak_geo_add(origin,ak_geo_scale(ray,depth));
                step = depth*2.0*camera.tangent_y/height;
                vertical = ak_geo_min_scalar(step/abs(ray.y),spacing*0.2);
            }
            let opacity: F32 = ak_math_saturate((spacing*0.18-vertical)/(spacing*0.14));
            if opacity == 0.0 { continue; }
            let dx: F32 = right.x*step;
            let dz: F32 = right.z*step;
            let wx: F32 = 0.55*(abs(dx)+abs(right.z)*vertical);
            let wz: F32 = 0.55*(abs(dz)+abs(right.x)*vertical);
            let base: USize = row*frame.width;
            for col in 0..frame.width {
                if pass_.ids[base+col] != 0 { continue; }
                let t: F32 = cast<F32>(col)+0.5-width*0.5;
                let x: F32 = center.x+t*dx;
                let z: F32 = center.z+t*dz;
                let major: F32 = spacing*4.0;
                let mut color: U32 = 0xff30445a;
                let dist_x: F32 = ak_grid_edge(x,spacing);
                let dist_z: F32 = ak_grid_edge(z,spacing);
                if dist_x > wx*2.0 && dist_z > wz*2.0 { continue; }
                if abs(x) <= wx*2.0 { color = 0xff386fa9; }
                else if abs(z) <= wz*2.0 { color = 0xff995363; }
                else if ak_grid_edge(x,major) <= wx*2.0 || ak_grid_edge(z,major) <= wz*2.0 { color = major_color; }
                let intensity: F32 = ak_math_saturate(1.0-0.5*ak_geo_min_scalar(dist_x/wx,dist_z/wz));
                let alpha: U32 = cast<U32>(floor(opacity*intensity*255.0+0.5));
                frame.pixels[base+col] = ak_ui_blend(frame.pixels[base+col],color,alpha);
            }
        }
    }

    fn ak_view_outline(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, id: U32) -> Unit {
        if id == 0 { return; }
        let w: USize = frame.width;
        for y in 0..frame.height {
            for x in 0..w {
                let i: USize = y*w+x;
                if pass_.ids[i] != id { continue; }
                if x == 0 || y == 0 || x+1 == w || y+1 == frame.height ||
                    pass_.ids[i-1] != id || pass_.ids[i+1] != id || pass_.ids[i-w] != id || pass_.ids[i+w] != id {
                    frame.pixels[i] = 0xff66f6d2;
                }
            }
        }
    }

    fn ak_view_marker(target: &mut AkViewport, entity: &AkEntity, id: U32, p: AkViewPoint, selected: Bool) -> Unit {
        let x: I32 = cast<I32>(floor(p.x+0.5));
        let y: I32 = cast<I32>(floor(p.y+0.5));
        if selected { ak_rect(&mut target.frame,AkRect(x-11,y-11,23,23),0xff66f6d2); }
        ak_rect(&mut target.frame,AkRect(x-10,y-10,21,21),0xff101924);
        for i in 0..21 {
            let py: I32 = y-10+cast<I32>(i);
            if py < 0 || py >= cast<I32>(target.frame.height) { continue; }
            let base: USize = cast<USize>(py)*target.frame.width;
            for j in 0..21 {
                let px: I32 = x-10+cast<I32>(j);
                if px >= 0 && px < cast<I32>(target.frame.width) { target.pass_.ids[base+cast<USize>(px)] = id; }
            }
        }
        if (entity.components & 4) != 0 {
            ak_rect(&mut target.frame,AkRect(x-7,y-4,9,9),0xff8ac8ff);
            for j in 0..5 {
                let h: I32 = cast<I32>(j);
                ak_rect(&mut target.frame,AkRect(x+3+h,y-h,1,1+2*h),0xff8ac8ff);
            }
            if entity.camera.primary { ak_rect(&mut target.frame,AkRect(x-7,y+7,15,2),0xff66f6d2); }
        } else if (entity.components & 8) != 0 {
            for j in 0..8 {
                let angle: F32 = cast<F32>(j)*0.7853981634;
                let u: F32 = cos(angle);
                let v: F32 = sin(angle);
                ak_line(&mut target.frame,p.x+u*5.0,p.y+v*5.0,p.x+u*8.0,p.y+v*8.0,0xffffc958);
            }
            ak_rect(&mut target.frame,AkRect(x-2,y-2,5,5),0xffffd477);
        } else {
            ak_line(&mut target.frame,p.x-6.0,p.y,p.x+6.0,p.y,0xffc7d7e8);
            ak_line(&mut target.frame,p.x,p.y-6.0,p.x,p.y+6.0,0xffc7d7e8);
        }
    }

    fn ak_view_axes(frame: &mut AkFrameBuffer, view: AkView, e: &AkEntity, point: AkViewPoint, drag: AkDrag) -> Unit {
        let colors: Array<U32,3> = array<Array<U32,3>>(0xffff706a,0xff87e888,0xff68aeff);
        for axis in 0..3 {
            let h: AkHandle = ak_view_handle(view,e,axis,point,cast<F32>(frame.height));
            if h.units == 0.0 { continue; }
            let mut color: U32 = colors[axis];
            if drag.button == 1 && drag.axis == axis { color = 0xffffe578; }
            let x: F32 = point.x+68.0*h.x;
            let y: F32 = point.y+68.0*h.y;
            ak_line(frame,point.x,point.y,x,y,color);
            ak_line(frame,point.x+h.y,point.y-h.x,x+h.y,y-h.x,color);
            if view.tool == 20 { ak_rect(frame,AkRect(cast<I32>(floor(x+0.5))-4,cast<I32>(floor(y+0.5))-4,9,9),color); }
            else if view.tool == 19 {
                for j in 0..24 {
                    let a: F32 = cast<F32>(j)*0.261799388;
                    let b: F32 = a+0.261799388;
                    ak_line(frame,x+cos(a)*6.0,y+sin(a)*6.0,x+cos(b)*6.0,y+sin(b)*6.0,color);
                }
            } else {
                for j in 0..10 {
                    let t: F32 = cast<F32>(j);
                    let u: F32 = x-h.x*t;
                    let v: F32 = y-h.y*t;
                    ak_line(frame,u-h.y*t*0.45,v+h.x*t*0.45,u+h.y*t*0.45,v-h.x*t*0.45,color);
                }
            }
        }
        ak_rect(frame,AkRect(cast<I32>(floor(point.x+0.5))-2,cast<I32>(floor(point.y+0.5))-2,5,5),0xfff8fbff);
    }

    fn ak_view_skeleton(frame: &mut AkFrameBuffer, doc: &AkDocument, camera: AkRasterCamera, ortho: Bool) -> Unit {
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mesh: USize = ak_edit_mesh(doc,slot);
        if mesh == 0 { return; }
        let entity: &AkEntity = &doc.live.scene.world.entities[slot];
        let rig: &AkRig = &doc.library.meshes[mesh].rig;
        if entity.emitter.mode != 0 || len(&rig.bones) == 0 { return; }
        let nodes: Buffer<AkMat4> = ak_pose_nodes(rig,entity.playback,doc.library.canvas_time);
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(len(&nodes));
        let mut parent: Buffer<USize> = buffer<USize>(len(&nodes));
        let mut joint: Buffer<U8> = buffer<U8>(len(&nodes));
        for i in 0..len(&rig.bones) { joint[rig.bones[i].node] = 1; }
        let mut transform: AkEulerTransform = entity.transform.value;
        transform.position = ak_world_relative(ak_ecs_position(entity),camera.position,1024.0);
        let root: AkMat4 = ak_transform_from_euler(transform);
        let wire: AkWireView = AkWireView(camera,ortho,0xff51f7ca);
        for i in 0..len(&rig.order) {
            let at: USize = rig.order[i];
            let next: USize = rig.nodes[at].parent;
            if next != 0 { parent[at] = parent[next-1]; }
            if joint[at] == 0 { continue; }
            let m: AkMat4 = nodes[at];
            let local: AkVec3 = AkVec3(m.values[12],m.values[13],m.values[14]);
            points[at] = ak_geo_transform_point(root,local);
            if parent[at] != 0 { ak_wire_segment(frame,wire,points[parent[at]-1],points[at]); }
            parent[at] = at+1;
        }
        let w: F32 = cast<F32>(frame.width)*0.5;
        let h: F32 = cast<F32>(frame.height)*0.5;
        for i in 0..len(&nodes) {
            if joint[i] == 0 { continue; }
            let p: AkVec3 = ak_geo_rotate(camera.view,points[i]);
            if !ak_geo_vec_finite(p) || p.z < camera.near || p.z > camera.far { continue; }
            let mut z: F32 = p.z;
            if ortho { z = 1.0; }
            let x: F32 = w*(1.0+p.x/(z*camera.tangent_x));
            let y: F32 = h*(1.0-p.y/(z*camera.tangent_y));
            if !(x >= 0.0 && y >= 0.0 && x < 2.0*w && y < 2.0*h) { continue; }
            let ix: I32 = cast<I32>(floor(x+0.5));
            let iy: I32 = cast<I32>(floor(y+0.5));
            ak_rect(frame,AkRect(ix-3,iy-3,7,7),0xff133044);
            ak_rect(frame,AkRect(ix-2,iy-2,5,5),0xfff9d580);
        }
    }

    fn ak_view_projector(frame: &mut AkFrameBuffer, camera: AkRasterCamera, ortho: Bool, e: &AkEntity) -> Unit {
        let c: AkVec3 = ak_world_relative(ak_ecs_position(e),camera.position,1024.0);
        let q: AkQuat = ak_transform_quat_from_euler(e.transform.value.rotation);
        let x: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0));
        let y: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let z: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let half: AkVec3 = ak_geo_scale(e.transform.value.scale,0.5);
        let mut wire: AkWireView = AkWireView(camera,ortho,0xff42aebc);
        ak_wire_box(frame,wire,AkPhysicsBox(c,x,y,z,half));
        wire.color = 0xfffcbe64;
        ak_wire_segment(frame,wire,ak_geo_add(c,ak_geo_scale(y,half.y)),ak_geo_subtract(c,ak_geo_scale(y,half.y)));
        if e.decal.kind == 2 || e.decal.kind == 3 {
            ak_wire_arc(frame,wire,c,ak_geo_scale(x,half.x),ak_geo_scale(z,half.z),32);
            if e.decal.kind == 3 { ak_wire_arc(frame,wire,c,ak_geo_scale(x,half.x*0.6),ak_geo_scale(z,half.z*0.6),32); }
        }
    }

    fn ak_view_render(target: &mut AkViewport, app: &AkEditor, width: USize, height: USize) -> Bool {
        if !ak_frame_resize(&mut target.frame,width,height) { return false; }
        let world: &AkWorld = &app.doc.live.scene.world;
        if (app.play.active && !app.colliders) || (!app.play.active && app.desk.game && app.media.panel == 0) {
            let game: AkRasterCamera = ak_shot_camera(world,width,height,!app.play.active || app.play.camera.reversed_z,app.doc.library.canvas_time);
            target.pass_.orthographic = game.canvas;
            target.pass_.picking = true;
            ak_raster_scene_pass(&mut target.frame,world,game,&app.doc.library,&mut target.pass_);
            return true;
        }
        let camera: AkRasterCamera = ak_view_camera(app.view);
        target.pass_.orthographic = app.view.ortho;
        target.pass_.picking = true;
        ak_raster_scene_pass(&mut target.frame,world,camera,&app.doc.library,&mut target.pass_);
        if app.media.panel == 5 && app.fx.tab == 0 { return true; }
        if !app.desk.no_grid { ak_view_grid(&mut target.frame,&target.pass_,app.view,camera); }
        let selected: U32 = app.doc.live.selected.index;
        ak_view_outline(&mut target.frame,&target.pass_,selected);
        if app.desk.no_gizmos { return true; }
        if app.colliders { ak_wire_colliders(&mut target.frame,app,camera); }
        for row in 0..len(&world.order) {
            let index: U32 = world.order[row];
            let e: &AkEntity = &world.entities[cast<USize>(index)-1];
            if e.widget.kind != 0 || (e.components & 16) != 0 { continue; }
            let p: AkViewPoint = ak_view_project(camera,app.view.ortho,cast<F32>(width),cast<F32>(height),ak_ecs_position(e));
            if p.visible { ak_view_marker(target,e,index,p,selected == index); }
        }
        if !app.play.active && ak_ecs_row(world,app.doc.live.selected) != 0 && world.entities[cast<USize>(selected)-1].widget.kind == 0 {
            if app.skeleton { ak_view_skeleton(&mut target.frame,&app.doc,camera,app.view.ortho); }
            let e: &AkEntity = &world.entities[cast<USize>(selected)-1];
            let p: AkViewPoint = ak_view_project(camera,app.view.ortho,cast<F32>(width),cast<F32>(height),ak_ecs_position(e));
            if app.media.panel == 5 && app.fx.tab == 1 && e.decal.kind != 0 {
                ak_view_projector(&mut target.frame,camera,app.view.ortho,e);
            } else if p.visible { ak_view_axes(&mut target.frame,app.view,e,p,app.drag); }
        }
        return true;
    }

    fn ak_view_press(app: &mut AkEditor, target: &AkViewport, x: I32, y: I32, button: U32) -> Unit {
        if button == 0 || button > 3 || x < 0 || y < 0 ||
            cast<USize>(x) >= target.frame.width || cast<USize>(y) >= target.frame.height { return; }
        ak_editor_reset_message(app);
        let width: I32 = cast<I32>(target.frame.width);
        if button == 1 && width >= 310 && y >= cast<I32>(target.frame.height)-40 {
            let info: AkPreview = ak_view_preview(&app.doc);
            if info.skeleton || info.span > 0.0 {
                if x < 66 {
                    if info.skeleton { app.skeleton = !app.skeleton; }
                    else { app.doc.library.canvas_time = 0.0; }
                } else if x < 134 && info.clips > 1 {
                    let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                    let old: USize = cast<USize>(app.doc.live.scene.world.entities[slot].playback.clip)%info.clips;
                    let mut clip: USize = (old+1)%info.clips;
                    if x < 100 { clip = (old+info.clips-1)%info.clips; }
                    let mut name: Buffer<U8> = buffer<U8>(0);
                    ak_text_unsigned(&mut name,cast<U64>(clip));
                    if ak_edit_property(&mut app.doc,78,slice(&name,0,len(&name))) { app.doc.library.canvas_time = 0.0; }
                } else if x >= 134 && x <= width-96 && info.span > 0.0 {
                    app.drag = ak_drag_begin(app.view,button,cast<F32>(app.doc.library.canvas_time),0.0);
                    app.drag.axis = 4;
                    app.drag.handle_.units = cast<F32>(width);
                    ak_view_seek(&mut app.doc,cast<F32>(x),cast<F32>(width));
                } else { app.doc.library.canvas_time = 0.0; }
                return;
            }
        }
        app.drag = ak_drag_begin(app.view,button,cast<F32>(x),cast<F32>(y));
        if button == 1 && (ak_input_key(&app.input,0x1ffe9).down || ak_input_key(&app.input,0x1ffea).down) {
            app.drag.axis = 11; return;
        }
        if button == 1 && app.desk.hand { app.drag.axis = 10; return; }
        if button != 1 || (!app.desk.no_gizmos && ak_drag_handle(&mut app.drag,&app.doc,cast<F32>(target.frame.width),cast<F32>(target.frame.height))) { return; }
        app.drag = zero<AkDrag>();
        let index: U32 = target.pass_.ids[cast<USize>(y)*target.frame.width+cast<USize>(x)];
        let mut id: AkEntityId = zero<AkEntityId>();
        if index != 0 && cast<USize>(index) <= len(&app.doc.live.scene.world.slots) {
            id = AkEntityId(index,app.doc.live.scene.world.slots[cast<USize>(index)-1].generation);
        }
        ak_editor_select(app,id);
        if app.view.ortho && app.view.tool == 18 && ak_ecs_row(&app.doc.live.scene.world,id) != 0 {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            if (e.components & U32(64)) != 0 {
                app.drag = ak_drag_begin(app.view,button,cast<F32>(x),cast<F32>(y));
                app.drag.axis = 3;
                app.drag.id = id;
                app.drag.transform = e.transform;
                app.drag.position = e.position;
                app.drag.bounds = e.bounds;
                app.drag.components = e.components;
                app.drag.origin = ak_ecs_position(e);
            }
        }
    }
}
