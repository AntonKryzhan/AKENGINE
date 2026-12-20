module ak.editor.colliders
import ak.editor.canvas
import ak.editor.commands

native {
    record AkWireView repr(C) { camera: AkRasterCamera; ortho: Bool; color: U32; }

    fn ak_wire_segment(frame: &mut AkFrameBuffer, view: AkWireView, start: AkVec3, end: AkVec3) -> Unit {
        let c: AkRasterCamera = view.camera;
        let mut a: AkVec3 = ak_geo_rotate(c.view,start);
        let mut b: AkVec3 = ak_geo_rotate(c.view,end);
        if !ak_geo_vec_finite(a) || !ak_geo_vec_finite(b) { return; }
        for plane in 0..6 {
            let mut left: AkVec3 = a;
            let mut right: AkVec3 = b;
            if view.ortho && plane >= 2 { left.z = 1.0; right.z = 1.0; }
            let da: F32 = ak_raster_plane(c,left,plane);
            let db: F32 = ak_raster_plane(c,right,plane);
            if da < 0.0 && db < 0.0 { return; }
            if da < 0.0 { a = ak_raster_lerp(a,b,da/(da-db)); }
            else if db < 0.0 { b = ak_raster_lerp(b,a,db/(db-da)); }
        }
        if view.ortho { a.z = 1.0; b.z = 1.0; }
        if a.z <= 0.0 || b.z <= 0.0 { return; }
        let w: F32 = cast<F32>(frame.width)*0.5;
        let h: F32 = cast<F32>(frame.height)*0.5;
        ak_line(frame,w*(1.0+a.x/(a.z*c.tangent_x)),h*(1.0-a.y/(a.z*c.tangent_y)),
            w*(1.0+b.x/(b.z*c.tangent_x)),h*(1.0-b.y/(b.z*c.tangent_y)),view.color);
    }

    fn ak_wire_box(frame: &mut AkFrameBuffer, view: AkWireView, box_: AkPhysicsBox) -> Unit {
        let axes: Array<AkVec3,3> = array<Array<AkVec3,3>>(ak_geo_scale(box_.x,box_.extent.x),
            ak_geo_scale(box_.y,box_.extent.y),ak_geo_scale(box_.z,box_.extent.z));
        let mut corners: Array<AkVec3,8> = zero<Array<AkVec3,8>>();
        for i in 0..8 {
            let mut point: AkVec3 = box_.center;
            for k in 0..3 {
                if (i & (USize(1) << k)) != 0 { point = ak_geo_add(point,axes[k]); }
                else { point = ak_geo_subtract(point,axes[k]); }
            }
            corners[i] = point;
            for k in 0..3 {
                let bit: USize = USize(1) << k;
                if (i & bit) != 0 { ak_wire_segment(frame,view,corners[i-bit],point); }
            }
        }
    }

    fn ak_wire_arc(frame: &mut AkFrameBuffer, view: AkWireView, center: AkVec3, u: AkVec3, v: AkVec3, n: USize) -> Unit {
        let mut prior: AkVec3 = ak_geo_add(center,u);
        for i in 0..n {
            let angle: F32 = cast<F32>(i+1)*0.196349540849362;
            let next: AkVec3 = ak_geo_add(center,ak_geo_add(ak_geo_scale(u,cos(angle)),ak_geo_scale(v,sin(angle))));
            ak_wire_segment(frame,view,prior,next);
            prior = next;
        }
    }

    fn ak_wire_round(frame: &mut AkFrameBuffer, view: AkWireView, shape: AkPhysicsShape, rotation: AkQuat) -> Unit {
        let x: AkVec3 = ak_geo_rotate(rotation,AkVec3(shape.radius,0.0,0.0));
        let y: AkVec3 = ak_geo_rotate(rotation,AkVec3(0.0,shape.radius,0.0));
        let z: AkVec3 = ak_geo_rotate(rotation,AkVec3(0.0,0.0,shape.radius));
        ak_wire_arc(frame,view,shape.a,x,z,32);
        if shape.kind == 0 {
            ak_wire_arc(frame,view,shape.a,x,y,32);
            ak_wire_arc(frame,view,shape.a,z,y,32);
            return;
        }
        ak_wire_arc(frame,view,shape.b,x,z,32);
        for i in 0..2 {
            let mut v: AkVec3 = x;
            if i != 0 { v = z; }
            ak_wire_arc(frame,view,shape.b,v,y,16);
            ak_wire_arc(frame,view,shape.a,v,ak_geo_scale(y,-1.0),16);
            ak_wire_segment(frame,view,ak_geo_add(shape.a,v),ak_geo_add(shape.b,v));
            ak_wire_segment(frame,view,ak_geo_subtract(shape.a,v),ak_geo_subtract(shape.b,v));
        }
    }

    fn ak_wire_colliders(frame: &mut AkFrameBuffer, app: &AkEditor, camera: AkRasterCamera) -> Unit {
        let physics: &AkPhysicsWorld = &app.doc.live.scene.physics;
        let mut view: AkWireView = AkWireView(camera,app.view.ortho,0);
        for i in 0..len(&physics.colliders) {
            let collider: AkPhysicsCollider = physics.colliders[i];
            let mut body: AkPhysicsBody = physics.bodies[collider.body];
            if app.play.active && !ak_life_active(&app.doc.live.scene.world.entities[cast<USize>(body.entity.index)-1]) { continue; }
            if app.drag.changed && body.entity.index == app.drag.id.index {
                let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(body.entity.index)-1];
                body.position = ak_ecs_position(e);
                body.rotation = ak_transform_quat_from_euler(e.transform.value.rotation);
            }
            let offset: AkVec3 = ak_world_relative(body.position,camera.position,1024.0);
            let shape: AkPhysicsShape = ak_physics_shape(body,collider,offset);
            view.color = 0xff59b4ff;
            if body.kind == 2 { view.color = 0xff38dc9f; }
            if (collider.flags & 2) != 0 { view.color = 0xffe6a3ff; }
            if !ak_physics_enabled(body) || (collider.flags & 1) == 0 { view.color = 0xff8e97a5; }
            if app.doc.live.selected.index == body.entity.index { view.color = 0xffffb346; }
            if shape.kind == 0 || shape.kind == 3 {
                ak_wire_round(frame,view,shape,ak_physics_collider_rotation(body,collider));
            } else { ak_wire_box(frame,view,shape.box_); }
        }
        for i in 0..len(&physics.constraints) {
            let link: AkPhysicsDistance = physics.constraints[i];
            let a: AkPhysicsBody = physics.bodies[link.a];
            let b: AkPhysicsBody = physics.bodies[link.b];
            let p: AkVec3 = ak_world_relative(a.position,camera.position,1024.0);
            let q: AkVec3 = ak_world_relative(b.position,camera.position,1024.0);
            view.color = 0xffff7e98;
            ak_wire_segment(frame,view,ak_geo_add(p,ak_geo_rotate(a.rotation,link.anchor_a)),
                ak_geo_add(q,ak_geo_rotate(b.rotation,link.anchor_b)));
        }
        for i in 0..len(&physics.contacts) {
            let hit: AkPhysicsContact = physics.contacts[i];
            if !hit.touching { continue; }
            let point: AkVec3 = ak_world_relative(hit.point,camera.position,1024.0);
            view.color = 0xffff4f55;
            ak_wire_segment(frame,view,point,ak_geo_add(point,ak_geo_scale(hit.manifold.normal,0.3)));
        }
    }
}
