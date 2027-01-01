module ak.editor.view
import ak.editor.properties
import ak.raster

native {
    record AkViewMatch repr(C) {
        camera: AkRasterCamera; pivot: AkWorldPosition; yaw: F32; pitch: F32; distance: F32; aspect: F32;
    }
    record AkView repr(C) {
        focus: AkWorldPosition; yaw: F32; pitch: F32; distance: F32; aspect: F32;
        ortho: Bool; local: Bool; snap: Bool; grid_step: F32; tool: U32; match_: AkViewMatch;
    }
    record AkViewPoint repr(C) { x: F32; y: F32; depth: F32; visible: Bool; }
    record AkHandle repr(C) { x: F32; y: F32; direction: AkVec3; units: F32; }
    record AkDrag repr(C) {
        button: U32; axis: USize; x: F32; y: F32;
        handle_: AkHandle; second: AkHandle; plane: USize; view: AkView; id: AkEntityId;
        transform: AkEntityTransform; position: AkEntityPosition; bounds: AkEntityBounds; components: U32;
        origin: AkWorldPosition; changed: Bool;
    }

    fn ak_view_default() -> AkView {
        return AkView(zero<AkWorldPosition>(),-24.0,24.0,12.0,1.5,false,false,false,0.5,18,zero<AkViewMatch>());
    }

    // Preserve the exact shot (including roll and projection) at the matched
    // pose. A dolly keeps that lens. Orbit and pan resume the editor controls.
    fn ak_view_matched(view: AkView) -> Bool {
        let m: AkViewMatch = view.match_;
        return !view.ortho && m.camera.tangent_y > 0.0 && view.yaw == m.yaw && view.pitch == m.pitch &&
            view.distance == m.distance && ak_world_cells_equal(view.focus.cell,m.pivot.cell) &&
            view.focus.x == m.pivot.x && view.focus.y == m.pivot.y && view.focus.z == m.pivot.z;
    }

    fn ak_view_match(view: &mut AkView, camera: AkRasterCamera, distance: F32, aspect: F32) -> Bool {
        if camera.canvas || !(camera.tangent_y > 0.0) { return false; }
        let dir: AkVec3 = ak_geo_rotate(ak_akari_inverse(camera.view),AkVec3(0.0,0.0,1.0));
        let pivot: AkWorldPosition = ak_world_add_offset(camera.position,ak_geo_scale(dir,distance),1024.0);
        if !ak_edit_position_valid(pivot) { return false; }
        view.ortho = false; view.focus = pivot; view.distance = distance; view.aspect = aspect;
        view.yaw = atan2(dir.x,dir.z)*57.295779513;
        view.pitch = -atan2(dir.y,sqrt(dir.x*dir.x+dir.z*dir.z))*57.295779513;
        view.match_ = AkViewMatch(camera,pivot,view.yaw,view.pitch,distance,aspect);
        return true;
    }

    fn ak_view_rotation(view: AkView) -> AkQuat {
        if view.ortho { return ak_geo_axis_angle(AkVec3(1.0,0.0,0.0),1.57079632679); }
        if ak_view_matched(view) { return ak_akari_inverse(view.match_.camera.view); }
        let yaw: AkQuat = ak_geo_axis_angle(AkVec3(0.0,1.0,0.0),view.yaw*0.0174532925199433);
        let pitch: AkQuat = ak_geo_axis_angle(AkVec3(1.0,0.0,0.0),view.pitch*0.0174532925199433);
        return ak_geo_quat_normalize(ak_geo_quat_multiply(yaw,pitch));
    }

    fn ak_view_camera(view: AkView) -> AkRasterCamera {
        if ak_view_matched(view) {
            let mut cam: AkRasterCamera = view.match_.camera;
            // Recomputing the horizontal tangent can change raster coverage by
            // one float rounding step. Keep the shot intact until the view resizes.
            if view.aspect != view.match_.aspect { cam.tangent_x = cam.tangent_y*view.aspect; }
            return cam;
        }
        let q: AkQuat = ak_view_rotation(view);
        let mut distance: F32 = view.distance;
        let mut half: F32 = 0.466307658;
        if view.ortho {
            half = half*distance;
            distance = ak_geo_max_scalar(distance,1024.0);
        }
        let eye: AkWorldPosition = ak_world_add_offset(view.focus,ak_geo_rotate(q,AkVec3(0.0,0.0,-distance)),1024.0);
        return AkRasterCamera(eye,AkQuat(-q.x,-q.y,-q.z,q.w),half*view.aspect,half,
            ak_geo_max_scalar(0.001,distance*0.0001),ak_geo_max_scalar(10000.0,distance*4.0),true,false,U32(0));
    }

    fn ak_view_bounds(doc: &AkDocument, slot: USize) -> AkAabb {
        let e: &AkEntity = &doc.live.scene.world.entities[slot];
        let mut bounds: AkAabb = ak_geo_empty_aabb();
        if (e.components & 32) != 0 { bounds = e.bounds.local; }
        if e.decal.kind != 0 { bounds = ak_geo_union(bounds,ak_geo_make_aabb_extents(zero<AkVec3>(),AkVec3(0.5,0.5,0.5))); }
        if (e.components & 16) != 0 && slot < len(&doc.library.bindings) {
            let mesh: USize = doc.library.bindings[slot].mesh;
            if mesh != 0 {
                let model: &AkMesh = &doc.library.meshes[mesh];
                if e.emitter.mode != 0 {
                    let flat: Bool = (e.components & U32(64)) != 0;
                    let span: AkParticleSpan = ak_vfx_span(e,doc.library.canvas_time);
                    bounds = ak_geo_expand(bounds,zero<AkVec3>());
                    for i in 0..span.count {
                        let p: AkParticle = ak_vfx_sample(e.emitter,e.vfx,span,i,flat);
                        let mut center: AkVec3 = p.offset;
                        if flat { center = AkVec3(p.offset.x,0.0,p.offset.y); }
                        let r: F32 = p.size*0.707107;
                        bounds = ak_geo_union(bounds,ak_geo_make_aabb_extents(center,AkVec3(r,r,r)));
                    }
                } else if len(&model.rig.weights) != 0 {
                    let pose: AkPose = ak_pose_sample(&model.rig,e.playback,doc.library.canvas_time);
                    bounds = ak_geo_union(bounds,pose.bounds);
                } else { bounds = ak_geo_union(bounds,model.bounds); }
            }
        }
        if !ak_geo_valid_aabb(bounds) { return ak_geo_make_aabb_extents(zero<AkVec3>(),AkVec3(0.2,0.2,0.2)); }
        return bounds;
    }

    record AkPreview repr(C) { span: F32; skeleton: Bool; clips: USize; }
    fn ak_view_preview(doc: &AkDocument) -> AkPreview {
        let mut info: AkPreview = zero<AkPreview>();
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return info; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let e: &AkEntity = &doc.live.scene.world.entities[slot];
        if e.emitter.mode != 0 {
            info.span = e.emitter.lifetime+ak_geo_max_scalar(0.0,e.emitter.delay);
            if e.emitter.mode == 1 { info.span = info.span+e.emitter.lifetime; }
        } else if (e.components & U32(64)) != 0 {
            if e.sprite.frames > 1 && e.sprite.fps != 0 { info.span = cast<F32>(e.sprite.frames)/cast<F32>(e.sprite.fps); }
        } else {
            let index: USize = ak_edit_mesh(doc,slot);
            if index == 0 { return info; }
            let rig: &AkRig = &doc.library.meshes[index].rig;
            info.skeleton = len(&rig.bones) != 0;
            info.clips = len(&rig.clips);
            let clip: USize = cast<USize>(e.playback.clip);
            if clip < info.clips {
                let duration: F32 = rig.clips[clip].duration;
                info.span = duration;
                if e.playback.mode != 0 {
                    let speed: F32 = abs(e.playback.rate);
                    if e.playback.mode == 3 { info.span = duration*2.0; }
                    if e.playback.mode == 2 { info.span = duration+abs(e.playback.start); }
                    if speed > 0.0 { info.span = ak_geo_min_scalar(100000000.0,info.span/speed); }
                }
            }
        }
        return info;
    }

    fn ak_view_seek(doc: &mut AkDocument, x: F32, width: F32) -> Unit {
        let info: AkPreview = ak_view_preview(&*doc);
        if info.span <= 0.0 || width < 310.0 { return; }
        let u: F32 = ak_math_saturate((x-144.0)/(width-250.0));
        doc.library.canvas_time = cast<F64>(u)*cast<F64>(info.span);
    }

    // Start a free orbit at the first shot's subject. Distant scenery and
    // the water plane should not shrink the set to a dot in the viewport.
    fn ak_view_open_shot(view: &mut AkView, world: &AkWorld) -> Bool {
        let shot: AkRasterCamera = ak_shot_camera(world,1,1,true,0.0);
        if shot.canvas || shot.cut == 0 { return false; }
        let target: AkEntityId = world.entities[cast<USize>(shot.cut)-1].shot.target;
        if ak_ecs_row(world,target) == 0 { return false; }
        let focus: AkWorldPosition = ak_ecs_position(&world.entities[cast<USize>(target.index)-1]);
        let dir: AkVec3 = ak_world_relative(focus,shot.position,1024.0);
        let span: F32 = ak_geo_length(dir);
        if !ak_edit_position_valid(focus) || !is_finite(span) || span < 0.01 || span > 50000000.0 { return false; }
        view.focus = focus;
        view.distance = ak_geo_max_scalar(0.1,span*ak_math_clamp(shot.tangent_y/0.466307658,0.5,2.0));
        view.yaw = atan2(dir.x,dir.z)*57.295779513;
        view.pitch = ak_math_clamp(-atan2(dir.y,sqrt(dir.x*dir.x+dir.z*dir.z))*57.295779513,-89.9,89.9);
        return true;
    }

    fn ak_view_frame(view: &mut AkView, doc: &AkDocument, selected: Bool) -> Bool {
        let world: &AkWorld = &doc.live.scene.world;
        if len(&world.order) == 0 { return false; }
        let mut first: USize = 0;
        let mut end: USize = len(&world.order);
        if selected {
            let row: U32 = ak_ecs_row(world,doc.live.selected);
            if row == 0 { return false; }
            first = cast<USize>(row)-1;
            if len(&world.tree) != 0 {
                first = 0;
                while first < len(&world.tree) && world.tree[first] != doc.live.selected.index { first = first+1; }
                if first >= len(&world.tree) { return false; }
            }
            end = first+1;
            let depth: U32 = world.entities[cast<USize>(doc.live.selected.index)-1].family.depth;
            while end < len(&world.tree) && world.entities[cast<USize>(world.tree[end])-1].family.depth > depth { end = end+1; }
        }
        while first < end && world.entities[cast<USize>(ak_tree_key(world,first))-1].widget.kind != 0 { first = first+1; }
        if first == end { return false; }
        let origin: AkWorldPosition = ak_ecs_position(&world.entities[cast<USize>(ak_tree_key(world,first))-1]);
        let mut bounds: AkAabb = ak_geo_empty_aabb();
        for row in first..end {
            let slot: USize = cast<USize>(ak_tree_key(world,row))-1;
            let entity: &AkEntity = &world.entities[slot];
            if entity.widget.kind != 0 { continue; }
            let mut t: AkEulerTransform = entity.transform.value;
            t.position = ak_world_relative(ak_ecs_position(entity),origin,1024.0);
            let box_: AkAabb = ak_transform_aabb(ak_transform_from_euler(t),ak_view_bounds(doc,slot));
            if ak_geo_valid_aabb(box_) { bounds = ak_geo_union(bounds,box_); }
        }
        if !ak_geo_valid_aabb(bounds) { return false; }
        let point: AkWorldPosition = ak_world_add_offset(origin,ak_geo_center(bounds),1024.0);
        let radius: F32 = ak_geo_length(ak_geo_extents(bounds));
        let half: F32 = 0.466307658 * ak_geo_min_scalar(view.aspect,1.0);
        let distance: F32 = radius*1.12*sqrt(1.0+half*half)/half;
        if !ak_edit_position_valid(point) || !is_finite(distance) || distance > 100000000.0 { return false; }
        view.focus = point;
        view.distance = ak_geo_max_scalar(1.5,distance);
        return true;
    }

    fn ak_view_project(camera: AkRasterCamera, ortho: Bool, width: F32, height: F32, point: AkWorldPosition) -> AkViewPoint {
        let p: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(point,camera.position,1024.0));
        if !ak_geo_vec_finite(p) || p.z < camera.near || p.z > camera.far { return zero<AkViewPoint>(); }
        let mut z: F32 = p.z;
        if ortho { z = 1.0; }
        let x: F32 = (1.0+p.x/(camera.tangent_x*z))*width*0.5;
        let y: F32 = (1.0-p.y/(camera.tangent_y*z))*height*0.5;
        return AkViewPoint(x,y,p.z,x >= 0.0 && x < width && y >= 0.0 && y < height);
    }

    fn ak_view_units(view: AkView, height: F32) -> F32 {
        if ak_view_matched(view) { return 2.0*view.match_.camera.tangent_y*view.distance/height; }
        return 0.932615316*view.distance/height;
    }

    fn ak_view_pan(view: &mut AkView, dx: F32, dy: F32, height: F32) -> Unit {
        let units: F32 = ak_view_units(*view,height);
        let offset: AkVec3 = ak_geo_rotate(ak_view_rotation(*view),AkVec3(-dx*units,dy*units,0.0));
        let point: AkWorldPosition = ak_world_add_offset(view.focus,offset,1024.0);
        if ak_edit_position_valid(point) { view.focus = point; }
    }

    // Three wheel steps per doubling. The integer setting makes reversing
    // a scroll return to exactly the same rate, even after long sessions.
    fn ak_view_flight_speed(distance: F32, step: I32, fast: Bool) -> F32 {
        let mut speed: F32 = ak_math_clamp(distance*0.5,0.25,60.0);
        if step != 0 { speed = speed*exp(cast<F32>(step)*0.23104906019); }
        if fast { speed = speed*4.0; }
        return speed;
    }

    // Translate the orbit pivot and eye together. W/S follow the lens in
    // perspective, while Q/E always move along the world's vertical axis.
    fn ak_view_fly(view: &mut AkView, right: F32, forward: F32, up: F32, seconds: F32, fast: Bool, step: I32) -> Bool {
        if !(seconds > 0.0 && view.distance > 0.0) || !is_finite(view.distance) { return false; }
        if right == 0.0 && forward == 0.0 && (view.ortho || up == 0.0) { return false; }
        let rotation: AkQuat = ak_view_rotation(*view);
        let mut direction: AkVec3 = zero<AkVec3>();
        let mut speed: F32 = 0.0;
        if view.ortho {
            direction = ak_geo_rotate(rotation,AkVec3(right,forward,0.0));
            speed = view.distance*0.5;
            if fast { speed = speed*4.0; }
        } else {
            direction = ak_geo_rotate(rotation,AkVec3(right,0.0,forward));
            direction.y = direction.y+up;
            speed = ak_view_flight_speed(view.distance,step,fast);
        }
        // Cap diagonals without amplifying near-cancellation at steep pitch.
        let length: F32 = ak_geo_length(direction);
        if length < 0.000001 { return false; }
        let offset: AkVec3 = ak_geo_scale(direction,speed*seconds/ak_geo_max_scalar(1.0,length));
        if !ak_geo_vec_finite(offset) { return false; }
        let point: AkWorldPosition = ak_world_add_offset(view.focus,offset,1024.0);
        if !ak_edit_position_valid(point) { return false; }
        if ak_view_matched(*view) {
            let eye: AkWorldPosition = ak_world_add_offset(view.match_.camera.position,offset,1024.0);
            if !ak_edit_position_valid(eye) { return false; }
            view.match_.camera.position = eye;
            view.match_.pivot = point;
        }
        view.focus = point;
        return true;
    }

    fn ak_view_travel(view: &mut AkView, right: F32, forward: F32, seconds: F32, fast: Bool) -> Bool {
        return ak_view_fly(view,right,forward,0.0,seconds,fast,0);
    }

    // A dolly step has a minimum travel in metres. When the orbit pivot gets
    // close, carry it forward with the eye instead of stopping at the pivot.
    fn ak_view_scroll(view: &mut AkView, x: F32, y: F32, height: F32, closer: Bool, mods: U32) -> Unit {
        if !(height > 0.0 && view.distance > 0.0) || !is_finite(height) || !is_finite(view.distance) ||
            !is_finite(x) || !is_finite(y) { return; }
        let mut ratio: F32 = 1.2;
        let mut minimum: F32 = 0.25;
        if (mods & 1) != 0 { ratio = 1.02; minimum = 0.025; }
        else if (mods & 2) != 0 { ratio = 1.8; minimum = 1.0; }
        let old: F32 = view.distance;
        let mut distance: F32 = old*ratio;
        if closer { distance = old/ratio; }
        let mut travel: F32 = old-distance;
        if view.ortho {
            distance = ak_math_clamp(distance,0.01,100000000.0);
            travel = old-distance;
        } else {
            if abs(travel) < minimum {
                travel = -minimum;
                if closer { travel = minimum; }
            }
            distance = ak_math_clamp(old-travel,ak_geo_min_scalar(old,0.75),100000000.0);
            if !closer { travel = old-distance; }
        }
        if travel == 0.0 { return; }
        let rotation: AkQuat = ak_view_rotation(*view);
        let mut delta: F32 = travel*(0.932615316/height);
        if ak_view_matched(*view) {
            let mut camera: AkRasterCamera = ak_view_camera(*view);
            delta = travel*(2.0*camera.tangent_y/height);
            let dir: AkVec3 = ak_geo_rotate(rotation,AkVec3(x*delta,-y*delta,travel));
            if !ak_geo_vec_finite(dir) { return; }
            camera.position = ak_world_add_offset(camera.position,dir,1024.0);
            let aspect: F32 = view.aspect;
            if ak_edit_position_valid(camera.position) { ak_view_match(view,camera,distance,aspect); }
            return;
        }
        let carry: F32 = travel-(old-distance);
        let offset: AkVec3 = ak_geo_rotate(rotation,AkVec3(x*delta,-y*delta,carry));
        if !ak_geo_vec_finite(offset) { return; }
        let point: AkWorldPosition = ak_world_add_offset(view.focus,offset,1024.0);
        if ak_edit_position_valid(point) { view.focus = point; view.distance = distance; }
    }

    fn ak_view_zoom(view: &mut AkView, x: F32, y: F32, height: F32, closer: Bool) -> Unit {
        ak_view_scroll(view,x,y,height,closer,0);
    }

    fn ak_view_handle(view: AkView, entity: &AkEntity, axis: USize, point: AkViewPoint, height: F32) -> AkHandle {
        if view.ortho && (entity.components & U32(64)) != 0 && view.tool == 19 {
            if axis != 1 { return zero<AkHandle>(); }
            return AkHandle(0.70710678,-0.70710678,AkVec3(0.0,1.0,0.0),ak_view_units(view,height));
        }
        let mut direction: AkVec3 = zero<AkVec3>();
        ak_edit_set_axis(&mut direction,axis,1.0);
        if view.local || view.tool == 20 {
            direction = ak_geo_rotate(ak_transform_quat_from_euler(entity.transform.value.rotation),direction);
        }
        let camera: AkRasterCamera = ak_view_camera(view);
        let v: AkVec3 = ak_geo_rotate(camera.view,direction);
        let mut dx: F32 = v.x;
        let mut dy: F32 = -v.y;
        let mut units: F32 = ak_view_units(view,height);
        if !view.ortho {
            dx = dx-(2.0*point.x/(height*view.aspect)-1.0)*camera.tangent_x*v.z;
            dy = dy+(1.0-2.0*point.y/height)*camera.tangent_y*v.z;
            units = 2.0*point.depth*camera.tangent_y/height;
        }
        let length: F32 = sqrt(dx*dx+dy*dy);
        if length < 0.08 {
            if view.tool == 19 { return AkHandle(-0.70710678,0.70710678,direction,units); }
            return zero<AkHandle>();
        }
        return AkHandle(dx/length,dy/length,direction,units/length);
    }

    fn ak_view_euler(q: AkQuat) -> AkVec3 { return ak_tree_euler(q); }

    fn ak_drag_begin(view: AkView, button: U32, x: F32, y: F32) -> AkDrag {
        let mut drag: AkDrag = zero<AkDrag>();
        drag.button = button;
        drag.view = view;
        drag.x = x;
        drag.y = y;
        return drag;
    }

    // The projected circle has a major axis perpendicular to the screen normal.
    // Keep an edge-on ring pickable and use exactly the same ellipse for input and paint.
    fn ak_ring_basis(view: AkView, h: AkHandle) -> AkVec3 {
        let n: AkVec3 = ak_geo_rotate(ak_view_camera(view).view,h.direction);
        let l: F32 = sqrt(n.x*n.x+n.y*n.y);
        let mut depth: F32 = -n.z;
        if depth >= 0.0 && depth < 0.12 { depth = 0.12; }
        if depth < 0.0 && depth > -0.12 { depth = -0.12; }
        if view.ortho && h.direction.y == 1.0 { return AkVec3(1.0,0.0,-1.0); }
        if l < 0.0001 { return AkVec3(1.0,0.0,depth); }
        return AkVec3(n.y/l,n.x/l,depth);
    }

    fn ak_ring_point(b: AkVec3, i: USize) -> AkVec3 {
        let a: F32 = cast<F32>(i)*0.0981747704;
        let x: F32 = 64.0*cos(a);
        let y: F32 = 64.0*sin(a)*b.z;
        return AkVec3(x*b.x-y*b.y,x*b.y+y*b.x,0.0);
    }

    fn ak_ring_angle(b: AkVec3, x: F32, y: F32) -> F32 {
        return atan2((y*b.x-x*b.y)/b.z,x*b.x+y*b.y)*57.295779513;
    }

    fn ak_ring_hit(b: AkVec3, x: F32, y: F32) -> F32 {
        let mut a: AkVec3 = ak_ring_point(b,0);
        let mut d: F32 = 100.0;
        for i in 1..65 {
            let p: AkVec3 = ak_ring_point(b,i);
            let u: F32 = p.x-a.x;
            let v: F32 = p.y-a.y;
            let along: F32 = ak_math_clamp(((x-a.x)*u+(y-a.y)*v)/(u*u+v*v),0.0,1.0);
            let dx: F32 = x-a.x-along*u;
            let dy: F32 = y-a.y-along*v;
            if dx*dx+dy*dy < d { d = dx*dx+dy*dy; }
            a = p;
        }
        return sqrt(d);
    }

    fn ak_grid_step(v: AkView) -> F32 {
        if v.grid_step >= 0.001 && v.grid_step <= 1024.0 { return v.grid_step; }
        return 0.5;
    }

    fn ak_grid_delta(v: AkView, n: F32) -> F32 {
        if !v.snap { return n; }
        let step: F32 = ak_grid_step(v);
        return floor(n/step+0.5)*step;
    }

    // The projected basis is shared by the plane patch, its hit test and the drag.
    fn ak_plane_coords(a: AkHandle, b: AkHandle, x: F32, y: F32) -> AkVec3 {
        let det: F32 = a.x*b.y-b.x*a.y;
        if abs(det) < 0.24 || a.units <= 0.0 || b.units <= 0.0 { return zero<AkVec3>(); }
        return AkVec3((x*b.y-y*b.x)/det,(y*a.x-x*a.y)/det,det);
    }

    fn ak_drag_handle(drag: &mut AkDrag, doc: &AkDocument, width: F32, height: F32) -> Bool {
        let selected: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,selected) == 0 { return false; }
        let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(selected.index)-1];
        let point: AkWorldPosition = ak_ecs_position(e);
        let p: AkViewPoint = ak_view_project(ak_view_camera(drag.view),drag.view.ortho,width,height,point);
        if !p.visible { return false; }
        let dx: F32 = drag.x-p.x;
        let dy: F32 = drag.y-p.y;
        let mut best: F32 = 9.0;
        for axis in 0..3 {
            let h: AkHandle = ak_view_handle(drag.view,e,axis,p,height);
            if h.units == 0.0 { continue; }
            if drag.view.tool == 19 {
                let b: AkVec3 = ak_ring_basis(drag.view,h);
                let gap: F32 = ak_ring_hit(b,dx,dy);
                if gap < best {
                    drag.axis = axis; drag.id = selected; best = gap;
                    drag.handle_ = AkHandle(dx,dy,h.direction,ak_ring_angle(b,dx,dy));
                }
                continue;
            }
            let along: F32 = dx*h.x+dy*h.y;
            let distance: F32 = abs(dx*h.y-dy*h.x);
            if along < 10.0 || along > 76.0 || distance >= best { continue; }
            drag.axis = axis;
            drag.handle_ = h;
            drag.id = selected;
            best = distance;
        }
        if drag.view.tool == 18 {
            for i in 0..3 {
                let a: AkHandle = ak_view_handle(drag.view,e,(i+1)%3,p,height);
                let b: AkHandle = ak_view_handle(drag.view,e,(i+2)%3,p,height);
                let uv: AkVec3 = ak_plane_coords(a,b,dx,dy);
                if uv.x >= 14.0 && uv.x <= 32.0 && uv.y >= 14.0 && uv.y <= 32.0 {
                    drag.id = selected; drag.axis = 3; drag.plane = i+1; drag.handle_ = a; drag.second = b;
                    break;
                }
            }
        }
        if drag.view.tool == 20 && abs(dx) <= 8.0 && abs(dy) <= 8.0 {
            drag.id = selected; drag.axis = 3;
            drag.handle_ = AkHandle(0.70710678,-0.70710678,zero<AkVec3>(),1.0);
        }
        if drag.id.index == 0 { return false; }
        drag.transform = e.transform;
        drag.position = e.position;
        drag.bounds = e.bounds;
        drag.components = e.components;
        drag.origin = point;
        return true;
    }

    fn ak_drag_restore(entity: &mut AkEntity, drag: AkDrag) -> Unit {
        entity.transform = drag.transform;
        entity.position = drag.position;
        entity.bounds = drag.bounds;
        entity.components = drag.components;
    }

    fn ak_drag_move(drag: &mut AkDrag, view: &mut AkView, doc: &mut AkDocument, x: F32, y: F32, height: F32) -> Unit {
        if drag.axis == 4 { ak_view_seek(doc,x,drag.handle_.units); return; }
        let dx: F32 = x-drag.x;
        let dy: F32 = y-drag.y;
        if drag.axis == 10 || drag.button == 2 || ((drag.button == 3 || drag.axis == 11) && drag.view.ortho) {
            *view = drag.view;
            ak_view_pan(view,dx,dy,height);
            return;
        }
        if drag.button == 3 || drag.axis == 11 {
            view.yaw = ak_math_wrap_angle(drag.view.yaw-dx*0.3);
            view.pitch = ak_math_clamp(drag.view.pitch+dy*0.3,-89.9,89.9);
            return;
        }
        if drag.button != 1 || ak_ecs_row(&doc.live.scene.world,drag.id) == 0 { return; }
        let entity: &mut AkEntity = &mut doc.live.scene.world.entities[cast<USize>(drag.id.index)-1];
        ak_drag_restore(entity,*drag);
        drag.changed = false;
        let h: AkHandle = drag.handle_;
        let pixels: F32 = dx*h.x+dy*h.y;
        let mut t: AkEulerTransform = drag.transform.value;
        if view.tool == 18 && drag.plane != 0 {
            let b: AkHandle = drag.second;
            let uv: AkVec3 = ak_plane_coords(h,b,dx,dy);
            let a_step: F32 = ak_grid_delta(drag.view,uv.x*h.units);
            let b_step: F32 = ak_grid_delta(drag.view,uv.y*b.units);
            if a_step == 0.0 && b_step == 0.0 { return; }
            let d: AkVec3 = ak_geo_add(ak_geo_scale(h.direction,a_step),ak_geo_scale(b.direction,b_step));
            let point: AkWorldPosition = ak_world_add_offset(drag.origin,d,1024.0);
            if !ak_edit_position_valid(point) { return; }
            ak_edit_position(entity,point);
        } else if view.tool == 18 && drag.axis == 3 {
            let units: F32 = ak_view_units(drag.view,height);
            let mut move_x: F32 = dx*units;
            let mut move_z: F32 = -dy*units;
            if view.snap {
                move_x = ak_grid_delta(drag.view,move_x);
                move_z = ak_grid_delta(drag.view,move_z);
            }
            if move_x == 0.0 && move_z == 0.0 { return; }
            let point: AkWorldPosition = ak_world_add_offset(drag.origin,AkVec3(move_x,0.0,move_z),1024.0);
            if !ak_edit_position_valid(point) { return; }
            ak_edit_position(entity,point);
        } else if view.tool == 18 {
            let mut step: F32 = pixels*h.units;
            if view.snap { step = ak_grid_delta(drag.view,step); }
            if abs(step) < 0.000001 { return; }
            let point: AkWorldPosition = ak_world_add_offset(drag.origin,ak_geo_scale(h.direction,step),1024.0);
            if !ak_edit_position_valid(point) { return; }
            ak_edit_position(entity,point);
        } else if view.tool == 19 {
            if abs(h.x+dx)+abs(h.y+dy) < 1.0 { return; }
            let mut angle: F32 = ak_ring_angle(ak_ring_basis(drag.view,h),h.x+dx,h.y+dy)-h.units;
            if view.snap { angle = floor(angle/15.0+0.5)*15.0; }
            angle = ak_math_wrap_angle(angle);
            if angle == 0.0 { return; }
            if view.ortho && (entity.components & U32(64)) != 0 {
                t.rotation.y = ak_math_wrap_angle(t.rotation.y+angle);
            } else {
                let delta: AkQuat = ak_geo_axis_angle(h.direction,angle*0.0174532925199433);
                t.rotation = ak_view_euler(ak_geo_quat_multiply(delta,ak_transform_quat_from_euler(t.rotation)));
            }
            ak_ecs_set_transform(entity,t);
        } else if drag.axis == 3 {
            let mut factor: F32 = ak_math_clamp(1.0+pixels/90.0,0.001,10000.0);
            if view.snap { factor = floor(factor*10.0+0.5)*0.1; }
            if factor <= 0.0 || factor == 1.0 { return; }
            t.scale = ak_geo_scale(t.scale,factor);
            for axis in 0..3 {
                let size: F32 = abs(ak_edit_axis(t.scale,axis));
                if size < 0.0001 || size > 1000000.0 { return; }
            }
            ak_ecs_set_transform(entity,t);
        } else {
            let before: F32 = ak_edit_axis(t.scale,drag.axis);
            let mut value: F32 = before*(1.0+pixels/90.0);
            if view.snap { value = floor(value*10.0+0.5)*0.1; }
            if pixels == 0.0 || value == before || abs(value) < 0.0001 || abs(value) > 1000000.0 { return; }
            ak_edit_set_axis(&mut t.scale,drag.axis,value);
            ak_ecs_set_transform(entity,t);
        }
        drag.changed = true;
    }

    fn ak_drag_finish(doc: &mut AkDocument, drag: &mut AkDrag, commit: Bool) -> Bool {
        let old: AkDrag = *drag;
        *drag = zero<AkDrag>();
        if old.axis == 4 {
            if !commit { doc.library.canvas_time = cast<F64>(old.x); }
            return true;
        }
        if !old.changed || ak_ecs_row(&doc.live.scene.world,old.id) == 0 { return false; }
        let slot: USize = cast<USize>(old.id.index)-1;
        let t: AkEntityTransform = doc.live.scene.world.entities[slot].transform;
        let position: AkWorldPosition = ak_ecs_position(&doc.live.scene.world.entities[slot]);
        ak_drag_restore(&mut doc.live.scene.world.entities[slot],old);
        if !commit { return false; }
        let mut next: AkEditState = ak_edit_fork(&doc.live,true);
        if old.view.tool == 18 { ak_edit_position(&mut next.scene.world.entities[slot],position); }
        else { ak_ecs_set_transform(&mut next.scene.world.entities[slot],t.value); }
        return ak_edit_apply_mode(doc,move next,false,false,true);
    }
}
