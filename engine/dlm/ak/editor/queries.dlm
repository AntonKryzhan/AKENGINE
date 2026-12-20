module ak.editor.queries
import ak.editor.colliders

native {
    record AkQueryPreview repr(C) {
        valid: Bool; origin: AkWorldPosition; travel: AkVec3; result: AkQueryHit; count: USize; page: USize;
    }

    fn ak_query_axis(axis: USize) -> AkVec3 {
        let axes: Array<AkVec3,6> = array<Array<AkVec3,6>>(AkVec3(0.0,0.0,1.0),AkVec3(0.0,0.0,-1.0),
            AkVec3(1.0,0.0,0.0),AkVec3(-1.0,0.0,0.0),AkVec3(0.0,1.0,0.0),AkVec3(0.0,-1.0,0.0));
        return axes[axis];
    }

    fn ak_query_preview(app: &AkEditor) -> AkQueryPreview {
        let mut out: AkQueryPreview = zero<AkQueryPreview>();
        let scene: &AkScene = &app.doc.live.scene;
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&scene.world,id) == 0 { return out; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        out.valid = true; out.origin = ak_ecs_position(e);
        let p: AkQueryPanel = app.query;
        let world: AkScriptWorld = ak_script_world(scene,ak_script_ref(id));
        let mut filter: AkQueryFilter = AkQueryFilter(p.layers,p.triggers,world.owner);
        if p.include_self { filter.exclude = zero<AkScriptRef>(); }
        let origin: AkVec3 = zero<AkVec3>();
        if p.mode == 2 {
            let mut cursor: USize = 0;
            while cursor < len(&scene.physics.colliders) {
                let h: AkQueryHit = ak_overlap_sphere(&world,origin,p.radius,filter,cursor);
                if !h.hit || h.next <= cursor { break; }
                if out.count == 0 || out.count == p.page { out.page = out.count; out.result = h; }
                out.count = out.count+1;
                cursor = h.next;
            }
        } else {
            let rot: AkQuat = ak_transform_quat_from_euler(e.transform.value.rotation);
            out.travel = ak_geo_scale(ak_geo_rotate(rot,ak_query_axis(p.axis)),p.range);
            if p.mode == 0 { out.result = ak_raycast(&world,origin,out.travel,filter); }
            else { out.result = ak_sphere_cast(&world,origin,out.travel,p.radius,filter); }
            if out.result.hit { out.count = 1; }
        }
        return out;
    }

    fn ak_query_wire(frame: &mut AkFrameBuffer, app: &AkEditor, camera: AkRasterCamera) -> Unit {
        let view: AkQueryPreview = ak_query_preview(app);
        if !view.valid { return; }
        let a: AkVec3 = ak_world_relative(view.origin,camera.position,1024.0);
        let end: AkVec3 = ak_geo_add(a,view.travel);
        let mut b: AkVec3 = end;
        let mut wire: AkWireView = AkWireView(camera,app.view.ortho,0xffefb24b);
        let h: AkQueryHit = view.result;
        if h.hit {
            if app.query.mode != 2 {
                b = ak_geo_add(a,ak_geo_scale(view.travel,h.distance/app.query.range));
                wire.color = 0xff75889b;
                ak_wire_segment(frame,wire,b,end);
            }
            let point: AkVec3 = ak_geo_add(a,h.point);
            wire.color = 0xffff7575;
            ak_wire_segment(frame,wire,point,ak_geo_add(point,ak_geo_scale(h.normal,0.75)));
            wire.color = 0xff60edd0;
            ak_wire_segment(frame,wire,b,point);
            let mut dot: AkPhysicsShape = zero<AkPhysicsShape>();
            dot.radius = 0.075; dot.a = point;
            ak_wire_round(frame,wire,dot,ak_geo_quat_identity());
        }
        if app.query.mode != 2 { ak_wire_segment(frame,wire,a,b); }
        if app.query.mode != 0 {
            let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
            shape.a = a; shape.radius = app.query.radius;
            ak_wire_round(frame,wire,shape,ak_geo_quat_identity());
            if app.query.mode == 1 {
                shape.a = b;
                ak_wire_round(frame,wire,shape,ak_geo_quat_identity());
                let rot: AkQuat = ak_transform_quat_from_euler(app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].transform.value.rotation);
                for i in 0..6 {
                    if i/2 == app.query.axis/2 { continue; }
                    let side: AkVec3 = ak_geo_scale(ak_geo_rotate(rot,ak_query_axis(i)),shape.radius);
                    ak_wire_segment(frame,wire,ak_geo_add(a,side),ak_geo_add(b,side));
                }
            }
        }
    }

    fn ak_query_rect(r: AkRect, k: USize) -> AkRect {
        let x: I32 = r.x+10;
        let i: I32 = cast<I32>(k);
        if k < 3 { return AkRect(x+117*i,r.y+42,113,27); }
        if k < 9 { return AkRect(x+80+(i-3)*45,r.y+75,42,25); }
        if k == 9 { return AkRect(x+288,r.y+8,60,26); }
        if k < 12 { return AkRect(x+79+(i-10)*177,r.y+106,92,26); }
        if k < 14 { return AkRect(x+(i-12)*176,r.y+139,172,26); }
        if k < 16 { return AkRect(x+204+(i-14)*74,r.y+172,70,24); }
        if k < 48 { return AkRect(x+22*((i-16)%16),r.y+202+25*((i-16)/16),20,23); }
        if k < 50 { return AkRect(x+286+(i-48)*32,r.y+260,30,26); }
        if k == 50 { return AkRect(x,r.y+379,91,28); }
        if k == 51 { return AkRect(x+95,r.y+379,136,28); }
        return AkRect(x+235,r.y+379,113,28);
    }

    fn ak_query_number(out: &mut Buffer<U8>, value: F32) -> Unit {
        let label: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
        ak_text_append(out,slice(&label,0,len(&label)));
    }

    fn ak_query_vector(out: &mut Buffer<U8>, value: AkVec3) -> Unit {
        ak_query_number(out,value.x); ak_text_append(out,utf8_bytes("   "));
        ak_query_number(out,value.y); ak_text_append(out,utf8_bytes("   "));
        ak_query_number(out,value.z);
    }

    fn ak_query_draw(canvas: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let p: AkQueryPanel = app.query;
        let view: AkQueryPreview = ak_query_preview(app);
        let h: AkQueryHit = view.result;
        let x: I32 = r.x+10;
        let mut line: Buffer<U8> = buffer<U8>(0);
        if view.valid {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if !app.play.active && len(&e.behaviours) != 0 {
                let b: AkBehaviour = e.behaviours[ak_component_slot(&app.doc,&app.play)];
                ak_text_append(&mut line,slice(&b.name,0,b.length)); ak_text_append(&mut line,utf8_bytes("  /  "));
            } else { ak_text_append(&mut line,utf8_bytes("From   ")); }
            ak_text_append(&mut line,slice(&e.name,0,len(&e.name)));
        } else { ak_text_append(&mut line,utf8_bytes("Pick an object in Hierarchy")); }
        ak_component_query_text(canvas,AkRect(x,r.y+8,282,26),&line,0xff88d8ff);
        ak_ui_button(canvas,ak_query_rect(r,9),"Reset",false,true);
        let modes: Array<Utf8,3> = array<Array<Utf8,3>>("Raycast","Sphere cast","Overlap");
        let axes: Array<Utf8,6> = array<Array<Utf8,6>>("+Z","-Z","+X","-X","+Y","-Y");
        for i in 0..3 { ak_ui_button(canvas,ak_query_rect(r,i),modes[i],p.mode == i,true); }
        ak_label(canvas,AkRect(x,r.y+75,80,25),"Local axis",0xffb5cbe0);
        for i in 0..6 { ak_ui_button(canvas,ak_query_rect(r,i+3),axes[i],p.axis == i,p.mode != 2); }
        ak_label(canvas,AkRect(x,r.y+106,78,26),"Range m",0xffb5cbe0);
        ak_label(canvas,AkRect(x+177,r.y+106,78,26),"Radius m",0xffb5cbe0);
        for i in 10..12 {
            let box: AkRect = ak_query_rect(r,i);
            let enabled: Bool = (i == 10 && p.mode != 2) || (i == 11 && p.mode != 0);
            ak_rect(&mut canvas.frame,box,0xff203448);
            resize(&mut line,0);
            if !enabled { push(&mut line,45); }
            else if i == 10 { ak_query_number(&mut line,p.range); }
            else { ak_query_number(&mut line,p.radius); }
            ak_component_query_text(canvas,AkRect(box.x+6,box.y,box.w-9,box.h),&line,0xffb3f5e4);
        }
        ak_ui_button(canvas,ak_query_rect(r,12),"Exclude self",!p.include_self,true);
        ak_ui_button(canvas,ak_query_rect(r,13),"Include triggers",p.triggers,true);
        ak_label(canvas,AkRect(x,r.y+172,200,24),"Collision layers",0xffb5cbe0);
        ak_ui_button(canvas,ak_query_rect(r,14),"All",p.layers == 0xffffffff,true);
        ak_ui_button(canvas,ak_query_rect(r,15),"None",p.layers == 0,true);
        for i in 0..32 {
            let box: AkRect = ak_query_rect(r,i+16);
            let mut color: U32 = 0xff303c49;
            if (p.layers & (U32(1) << cast<U32>(i))) != 0 { color = 0xff286997; }
            ak_rect(&mut canvas.frame,box,color);
            resize(&mut line,0); ak_text_unsigned(&mut line,cast<U64>(i));
            let mut dx: I32 = 2;
            if i < 10 { dx = 6; }
            ak_ui_text(canvas,AkRect(box.x+dx,box.y,box.w-dx,box.h),slice(&line,0,len(&line)),13,0xffecf4ff);
        }
        ak_rect(&mut canvas.frame,AkRect(x,r.y+254,348,1),0xff33485e);
        if h.hit {
            let target: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(h.entity.index)-1];
            resize(&mut line,0);
            if p.mode == 2 {
                ak_text_unsigned(&mut line,cast<U64>(view.page+1)); push(&mut line,U8(47));
                ak_text_unsigned(&mut line,cast<U64>(view.count));
            } else {
                ak_query_number(&mut line,h.distance); ak_text_append(&mut line,utf8_bytes(" m"));
            }
            ak_text_append(&mut line,utf8_bytes("   ")); ak_text_append(&mut line,slice(&target.name,0,len(&target.name)));
            ak_component_query_text(canvas,AkRect(x,r.y+260,283,26),&line,0xff60edd0);
            ak_ui_button(canvas,ak_query_rect(r,48),"<",false,view.count > 1);
            ak_ui_button(canvas,ak_query_rect(r,49),">",false,view.count > 1);
            resize(&mut line,0); push(&mut line,U8(35)); ak_text_unsigned(&mut line,cast<U64>(h.entity.index));
            if h.trigger { ak_text_append(&mut line,utf8_bytes("   Trigger")); }
            else { ak_text_append(&mut line,utf8_bytes("   Solid")); }
            ak_text_append(&mut line,utf8_bytes("   Layers "));
            let mut first: Bool = true;
            for bit in 0..32 {
                if (h.layer & (U32(1) << cast<U32>(bit))) != 0 {
                    if !first { push(&mut line,U8(44)); }
                    ak_text_unsigned(&mut line,cast<U64>(bit)); first = false;
                }
            }
            ak_component_query_text(canvas,AkRect(x,r.y+288,348,26),&line,0xffb5cbe0);
            resize(&mut line,0); ak_text_append(&mut line,utf8_bytes("Offset    ")); ak_query_vector(&mut line,h.point);
            ak_component_query_text(canvas,AkRect(x,r.y+316,348,25),&line,0xffd1ddea);
            resize(&mut line,0); ak_text_append(&mut line,utf8_bytes("Normal  ")); ak_query_vector(&mut line,h.normal);
            ak_component_query_text(canvas,AkRect(x,r.y+342,348,25),&line,0xffd1ddea);
        } else {
            let mut hint: Utf8 = "No hit. Check direction and collider layers.";
            if !view.valid { hint = "Select a source object to preview."; }
            else if p.layers == 0 { hint = "All collision layers are off."; }
            else if len(&app.doc.live.scene.physics.colliders) == 0 { hint = "Add a physics body with a collider."; }
            ak_ui_text(canvas,AkRect(x,r.y+267,348,25),utf8_bytes(hint),15,0xffefb24b);
            ak_ui_text(canvas,AkRect(x,r.y+306,348,25),utf8_bytes("Scene view shows the test volume."),15,0xffb5cbe0);
            ak_ui_text(canvas,AkRect(x,r.y+334,348,25),utf8_bytes("Type or drag a distance to change it."),15,0xffb5cbe0);
        }
        ak_ui_button(canvas,ak_query_rect(r,50),"Select",false,h.hit && !app.play.active);
        ak_ui_button(canvas,ak_query_rect(r,51),"Bind target",false,h.hit && !app.play.active && ak_component_count(&app.doc) != 0);
        ak_ui_button(canvas,ak_query_rect(r,52),"Copy DLM",false,true);
    }

    fn ak_component_query_text(canvas: &mut AkCanvas, r: AkRect, text: &Buffer<U8>, color: U32) -> Unit {
        ak_ui_text(canvas,r,slice(text,0,len(text)),15,color);
    }

    fn ak_query_literal(out: &mut Buffer<U8>, value: F32) -> Unit {
        let start: USize = len(&*out);
        os_append_decimal(out,cast<F64>(value));
        for i in start..len(&*out) {
            if (*out)[i] == 46 || (*out)[i] == 69 || (*out)[i] == 101 { return; }
        }
        ak_text_append(out,utf8_bytes(".0"));
    }

    fn ak_query_code(p: AkQueryPanel) -> Buffer<U8> {
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("// Hook argument: world: &AkScriptWorld\nlet filter: AkQueryFilter = AkQueryFilter(U32("));
        ak_text_unsigned(&mut out,cast<U64>(p.layers));
        if p.triggers { ak_text_append(&mut out,utf8_bytes("),true,")); }
        else { ak_text_append(&mut out,utf8_bytes("),false,")); }
        if p.include_self { ak_text_append(&mut out,utf8_bytes("zero<AkScriptRef>());\n")); }
        else { ak_text_append(&mut out,utf8_bytes("world.owner);\n")); }
        if p.mode == 2 {
            ak_text_append(&mut out,utf8_bytes("let mut cursor: USize = 0;\nwhile true {\n    let hit: AkQueryHit = ak_overlap_sphere(world,zero<AkVec3>(),"));
            ak_query_literal(&mut out,p.radius);
            ak_text_append(&mut out,utf8_bytes(",filter,cursor);\n    if !hit.hit { break; }\n    cursor = hit.next;\n}\n"));
        } else {
            let axis: AkVec3 = ak_query_axis(p.axis);
            ak_text_append(&mut out,utf8_bytes("let source: AkObjectInfo = ak_world_get(world,world.owner);\nlet travel: AkVec3 = ak_geo_scale(ak_geo_rotate(source.orientation,AkVec3("));
            ak_query_literal(&mut out,axis.x); push(&mut out,U8(44));
            ak_query_literal(&mut out,axis.y); push(&mut out,U8(44));
            ak_query_literal(&mut out,axis.z); ak_text_append(&mut out,utf8_bytes(")),"));
            ak_query_literal(&mut out,p.range); ak_text_append(&mut out,utf8_bytes(");\nlet hit: AkQueryHit = "));
            if p.mode == 0 { ak_text_append(&mut out,utf8_bytes("ak_raycast(world,zero<AkVec3>(),travel,")); }
            else {
                ak_text_append(&mut out,utf8_bytes("ak_sphere_cast(world,zero<AkVec3>(),travel,"));
                ak_query_literal(&mut out,p.radius); push(&mut out,U8(44));
            }
            ak_text_append(&mut out,utf8_bytes("filter);\n"));
        }
        return move out;
    }

    fn ak_query_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        let mut p: AkQueryPanel = app.query;
        for k in 0..53 {
            if !ak_rect_hit(ak_query_rect(r,k),x,y) { continue; }
            if k < 3 { p.mode = k; }
            else if k < 9 {
                if p.mode == 2 { return; }
                p.axis = k-3;
            } else if k == 9 { p = ak_query_defaults(); }
            else if k < 12 {
                if (k == 10 && p.mode == 2) || (k == 11 && p.mode == 0) { return; }
                let mut value: F32 = p.range;
                if k == 11 { value = p.radius; }
                app.text = ak_property_decimal(cast<F64>(value),true);
                app.caret = AkCaret(len(&app.text),0); app.field_ = k+254;
                return;
            } else if k == 12 { p.include_self = !p.include_self; }
            else if k == 13 { p.triggers = !p.triggers; }
            else if k == 14 { p.layers = U32(0xffffffff); }
            else if k == 15 { p.layers = 0; }
            else if k < 48 { p.layers = p.layers ^ (U32(1) << cast<U32>(k-16)); }
            else if k == 52 {
                app.text_clip = ak_query_code(p);
                if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                    app.doc.error = ak_text_copy(utf8_bytes("Cannot write to system clipboard"));
                } else { app.notice = ak_text_copy(utf8_bytes("Copied DLM query for a hook with world: &AkScriptWorld")); }
                return;
            } else {
                let view: AkQueryPreview = ak_query_preview(&*app);
                if !view.result.hit { return; }
                if k == 48 { p.page = (view.page+view.count-1)%view.count; }
                if k == 49 { p.page = (view.page+1)%view.count; }
                if k >= 50 && app.play.active { return; }
                if k == 50 { ak_editor_select(app,ak_script_entity(view.result.entity)); }
                if k == 51 {
                    if ak_component_count(&app.doc) == 0 { return; }
                    let mut id: Buffer<U8> = buffer<U8>(0);
                    ak_text_unsigned(&mut id,cast<U64>(view.result.entity.index));
                    if ak_component_change(&mut app.doc,&mut app.play,233,slice(&id,0,len(&id))) {
                        app.query.open = false;
                        app.notice = ak_text_copy(utf8_bytes("Script target assigned"));
                    }
                    return;
                }
            }
            if k != 48 && k != 49 { p.page = 0; }
            p.revision = wrapping_add(app.query.revision,U64(1));
            app.query = p;
            return;
        }
    }
}
