module ak.editor.contacts
import ak.editor.pools

native {
    fn ak_contacts_rect(r: AkRect, k: USize) -> AkRect {
        let x: I32 = r.x+12;
        if k < 3 { return AkRect(x+cast<I32>(k)*116,r.y+39,112,27); }
        if k == 3 { return AkRect(x,r.y+73,30,27); }
        if k == 4 { return AkRect(x+314,r.y+73,30,27); }
        if k == 5 { return AkRect(x+35,r.y+73,274,27); }
        if k < 10 { return AkRect(x+cast<I32>(k-6)*87,r.y+107,83,27); }
        if k < 13 { return AkRect(x+cast<I32>(k-10)*116,r.y+149,112,28); }
        if k < 45 {
            return AkRect(x+cast<I32>((k-13)%8)*43,r.y+210+cast<I32>((k-13)/8)*32,40,28);
        }
        return AkRect(x+cast<I32>(k-45)*116,r.y+344,112,27);
    }

    fn ak_contacts_mask(c: AkColliderInfo, channel: USize) -> U32 {
        if channel == 1 { return c.mask; }
        if channel == 2 { return c.events; }
        return c.layer;
    }

    fn ak_contacts_edit(c: &mut AkCanvas, app: &AkEditor, r: AkRect, b: AkBodyInfo) -> Unit {
        let p: &AkPhysicsPanel = &app.play.physics_panel;
        let number: USize = ak_editor_shape_number(app);
        let shape: AkColliderInfo = ak_editor_collider(app,number);
        let x: I32 = r.x+12;
        let types: Array<Utf8,3> = array<Array<Utf8,3>>("Static","Kinematic","Dynamic");
        let flags: Array<Utf8,4> = array<Array<Utf8,4>>("Enabled","Trigger","Query only","CCD");
        let states: Array<Bool,4> = array<Array<Bool,4>>(shape.enabled,shape.trigger,shape.query_only,b.continuous);
        let tabs: Array<Utf8,3> = array<Array<Utf8,3>>("Layer","Collides","Events");
        let hints: Array<Utf8,3> = array<Array<Utf8,3>>("Layers this shape belongs to","Test collisions with these layers","Receive events from these layers");
        let ops: Array<Utf8,3> = array<Array<Utf8,3>>("All","None","Invert");
        let labels: Array<Utf8,32> = array<Array<Utf8,32>>("0","1","2","3","4","5","6","7","8","9","10","11","12","13","14","15",
            "16","17","18","19","20","21","22","23","24","25","26","27","28","29","30","31");
        ak_label(c,AkRect(x,r.y+7,344,25),"RIGID BODY",0xff8edfcf);
        for i in 0..3 { ak_ui_button(c,ak_contacts_rect(r,i),types[i],b.valid && b.kind == cast<U32>(i),!b.driven); }
        if !b.valid {
            ak_label(c,AkRect(x,r.y+84,344,24),"Choose a body type to fit a collider.",0xffc2d5e7);
            ak_label(c,AkRect(x,r.y+127,344,24),"Static    Fixed surfaces and obstacles",0xff95b9d6);
            ak_label(c,AkRect(x,r.y+154,344,24),"Kinematic    Moved by animation or code",0xff95b9d6);
            ak_label(c,AkRect(x,r.y+181,344,24),"Dynamic    Gravity, forces and impulses",0xff95b9d6);
            return;
        }
        ak_ui_button(c,ak_contacts_rect(r,3),"<",false,number != 0);
        ak_ui_button(c,ak_contacts_rect(r,4),">",false,shape.valid && ak_editor_collider(app,number+1).valid);
        if !shape.valid {
            if number == 0 { ak_ui_button(c,ak_contacts_rect(r,5),"Add box collider",false,true); }
            else { ak_ui_button(c,ak_contacts_rect(r,5),"First collider",false,true); }
            return;
        }
        ak_ui_button(c,ak_contacts_rect(r,5),"",false,number == 0 && !b.driven);
        let mut title: Buffer<U8> = ak_text_copy(utf8_bytes("Collider "));
        ak_text_unsigned(&mut title,cast<U64>(number+1));
        ak_text_append(&mut title,utf8_bytes("    /    "));
        ak_text_append(&mut title,utf8_bytes(ak_body_shape(shape.kind)));
        if number == 0 && !b.driven { ak_text_append(&mut title,utf8_bytes("    >")); }
        ak_component_query_text(c,AkRect(x+54,r.y+73,244,27),&title,0xffd9e5f0);
        for i in 0..4 {
            ak_ui_button(c,ak_contacts_rect(r,6+i),flags[i],states[i],(i < 3 && !b.driven) || (i == 3 && b.kind == 2));
        }
        ak_rect(&mut c.frame,AkRect(x,r.y+141,344,1),0xff35495d);
        for i in 0..3 {
            ak_ui_button(c,ak_contacts_rect(r,10+i),tabs[i],p.channel == i,true);
            ak_ui_button(c,ak_contacts_rect(r,45+i),ops[i],false,true);
        }
        ak_label(c,AkRect(x,r.y+179,344,26),hints[p.channel],0xffb1c9df);
        let mask: U32 = ak_contacts_mask(shape,p.channel);
        let mut active: U64 = 0;
        for i in 0..32 {
            let on: Bool = (mask & (U32(1) << cast<U32>(i))) != 0;
            ak_ui_button(c,ak_contacts_rect(r,i+13),labels[i],on,true);
            if on { active = active+1; }
        }
        ak_rect(&mut c.frame,AkRect(x,r.y+379,344,29),0xff1b3042);
        let mut summary: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut summary,active);
        ak_text_append(&mut summary,utf8_bytes(" / 32 selected      Mask  "));
        ak_text_unsigned(&mut summary,cast<U64>(mask));
        ak_component_query_text(c,AkRect(x+10,r.y+379,328,29),&summary,0xff8edfcf);
    }

    fn ak_contacts_apply(app: &mut AkEditor, k: USize, b: AkBodyInfo) -> Unit {
        if k < 3 {
            if !b.driven && ak_body_edit(&mut app.doc,37,utf8_bytes(ak_body_kind(cast<U32>(k)))) {
                ak_editor_shape_select(app,0);
            }
            return;
        }
        if !b.valid { return; }
        let n: USize = ak_editor_shape_number(&*app);
        let shape: AkColliderInfo = ak_editor_collider(&*app,n);
        if k == 3 && n != 0 { ak_editor_shape_select(app,n-1); }
        if k == 4 { ak_editor_shape_select(app,n+1); }
        if k == 5 && !b.driven {
            if !shape.valid && n != 0 { ak_editor_shape_select(app,0); }
            else if !shape.valid { ak_body_edit(&mut app.doc,38,utf8_bytes("box")); }
            else if n == 0 { ak_body_edit(&mut app.doc,38,utf8_bytes(ak_body_shape((shape.kind+1)%5))); }
        }
        if !shape.valid || k < 6 { return; }
        if k < 9 && !b.driven {
            let flag: U32 = (app.doc.live.scene.physics.colliders[shape.index].flags >> cast<U32>(k-6)) & U32(1);
            ak_editor_collision(app,k-3,1-flag);
        }
        if k == 9 && b.kind == 2 {
            if b.continuous { ak_body_edit(&mut app.doc,48,utf8_bytes("0")); }
            else { ak_body_edit(&mut app.doc,48,utf8_bytes("1")); }
        }
        if k >= 10 && k < 13 { app.play.physics_panel.channel = k-10; }
        if k < 13 { return; }
        let channel: USize = app.play.physics_panel.channel;
        let mask: U32 = ak_contacts_mask(shape,channel);
        let mut bits_: U32 = 0;
        if k < 45 { bits_ = mask ^ (U32(1) << cast<U32>(k-13)); }
        if k == 45 { bits_ = 4294967295; }
        if k == 47 { bits_ = ~mask; }
        if bits_ != mask { ak_editor_collision(app,channel,bits_); }
    }

    fn ak_contacts_wire(frame: &mut AkFrameBuffer, app: &AkEditor, camera: AkRasterCamera) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return; }
        let p: &AkPhysicsPanel = &app.play.physics_panel;
        let at: AkVec3 = ak_world_relative(ak_game_position(&app.doc.live.scene,id),camera.position,1024.0);
        let mut view: AkWireView = AkWireView(camera,app.view.ortho,0xff54e2c9);
        let mut mark: AkPhysicsShape = zero<AkPhysicsShape>();
        if p.mode == 4 {
            mark.a = at; mark.radius = p.radius;
            ak_wire_round(frame,view,mark,ak_geo_quat_identity());
        } else {
            let slot: USize = ak_physics_body_slot(&app.doc.live.scene.physics,id);
            if slot < len(&app.doc.live.scene.physics.bodies) && ak_physics_dynamic(app.doc.live.scene.physics.bodies[slot]) {
                let axis: AkVec3 = ak_query_axis(p.axis);
                let tip: AkVec3 = ak_geo_add(at,ak_geo_scale(axis,1.5));
                let back: AkVec3 = ak_geo_add(at,ak_geo_scale(axis,1.26));
                ak_wire_segment(frame,view,at,tip);
                for i in 0..6 {
                    if i/2 == p.axis/2 { continue; }
                    ak_wire_segment(frame,view,tip,ak_geo_add(back,ak_geo_scale(ak_query_axis(i),0.11)));
                }
            }
        }
        if !p.contact.valid || p.owner.index != id.index || p.owner.generation != id.generation { return; }
        view.color = 0xffffbc78;
        mark.a = ak_world_relative(p.point,camera.position,1024.0); mark.radius = 0.075;
        ak_wire_round(frame,view,mark,ak_geo_quat_identity());
        ak_wire_segment(frame,view,mark.a,ak_geo_add(mark.a,ak_geo_scale(p.contact.normal,0.75)));
    }

    fn ak_contacts_code(p: AkPhysicsPanel) -> Buffer<U8> {
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("let body: AkScriptRef = c.entity;\n"));
        if p.mode == 4 {
            ak_text_append(&mut out,utf8_bytes("ak_radial_impulse(c,zero<AkVec3>(),"));
            ak_query_literal(&mut out,p.radius); push(&mut out,U8(44)); ak_query_literal(&mut out,p.amount);
            ak_text_append(&mut out,utf8_bytes(",true,U32(4294967295),body);\n"));
        } else {
            let names: Array<Utf8,4> = array<Array<Utf8,4>>("ak_add_force","ak_accelerate","ak_impulse","ak_velocity_change");
            let v: AkVec3 = ak_geo_scale(ak_query_axis(p.axis),p.amount);
            ak_text_append(&mut out,utf8_bytes(names[p.mode]));
            ak_text_append(&mut out,utf8_bytes("(c,body,AkVec3("));
            ak_query_literal(&mut out,v.x); push(&mut out,U8(44));
            ak_query_literal(&mut out,v.y); push(&mut out,U8(44));
            ak_query_literal(&mut out,v.z); ak_text_append(&mut out,utf8_bytes("));\n"));
        }
        return move out;
    }


    fn ak_contacts_live_rect(r: AkRect, k: USize) -> AkRect {
        let x: I32 = r.x+12;
        if k < 5 { return AkRect(x+cast<I32>(k)*69,r.y+84,66,29); }
        if k < 11 { return AkRect(x+cast<I32>(k-5)*58,r.y+122,54,27); }
        if k < 15 { return AkRect(x+172+cast<I32>((k-11)%2)*141,r.y+157+cast<I32>((k-11)/2)*34,31,28); }
        if k == 15 { return AkRect(x,r.y+230,221,32); }
        return AkRect(x+226,r.y+230,118,32);
    }

    fn ak_contacts_stat(c: &mut AkCanvas, r: AkRect, label: Utf8, amount: F32) -> Unit {
        let digits: Buffer<U8> = ak_property_decimal(cast<F64>(amount),true);
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(label));
        ak_text_append(&mut line,slice(&digits,0,len(&digits)));
        ak_component_query_text(c,r,&line,0xffc6d9eb);
    }

    fn ak_contacts_live(c: &mut AkCanvas, app: &AkEditor, r: AkRect, b: AkBodyInfo) -> Unit {
        let p: &AkPhysicsPanel = &app.play.physics_panel;
        let x: I32 = r.x+12;
        let radial: Bool = p.mode == 4;
        let dynamic: Bool = b.valid && b.kind == 2 && b.enabled && !b.driven;
        let modes: Array<Utf8,5> = array<Array<Utf8,5>>("Force","Accel","Impulse","Delta V","Radial");
        let units: Array<Utf8,5> = array<Array<Utf8,5>>("Force  (N)","Accel.  (m/s2)","Impulse  (N s)","Speed  (m/s)","Impulse  (N s)");
        let axes: Array<Utf8,6> = array<Array<Utf8,6>>("+Z","-Z","+X","-X","+Y","-Y");
        ak_label(c,AkRect(x,r.y+6,180,26),"PHYSICS    /    PLAY",0xff8edfcf);
        if b.valid {
            ak_label(c,AkRect(x+186,r.y+6,96,26),ak_body_kind(b.kind),0xffb1c9df);
            if b.sleeping { ak_label(c,AkRect(x+280,r.y+6,64,26),"asleep",0xffffbc78); }
            ak_contacts_stat(c,AkRect(x,r.y+32,166,25),"Mass kg   ",b.mass);
            ak_contacts_stat(c,AkRect(x+170,r.y+32,174,25),"Speed m/s   ",ak_geo_length(b.velocity));
        } else { ak_label(c,AkRect(x,r.y+32,344,25),"No body. Use Radial to affect neighbours.",0xffb1c9df); }
        ak_label(c,AkRect(x,r.y+58,344,22),"TEST ACTION     /     WORLD AXES",0xff8db3d4);
        for i in 0..5 { ak_ui_button(c,ak_contacts_live_rect(r,i),modes[i],i == p.mode,true); }
        for i in 0..6 { ak_ui_button(c,ak_contacts_live_rect(r,5+i),axes[i],!radial && p.axis == i,!radial); }
        for i in 0..2 {
            if i == 1 && !radial { break; }
            let y: I32 = r.y+157+cast<I32>(i)*34;
            let mut value: F32 = p.amount;
            let mut title: Utf8 = units[p.mode];
            if i != 0 { value = p.radius; title = "Radius  (m)"; }
            ak_label(c,AkRect(x,y,163,28),title,0xffc2d5e7);
            ak_ui_button(c,ak_contacts_live_rect(r,11+i*2),"-",false,value > 0.125);
            ak_ui_button(c,ak_contacts_live_rect(r,12+i*2),"+",false,value < 10000.0);
            ak_contacts_stat(c,AkRect(x+217,y,91,28),"",value);
        }
        ak_ui_button(c,ak_contacts_live_rect(r,16),"Copy DLM",false,true);
        if radial { ak_ui_button(c,ak_contacts_live_rect(r,15),"Push out   /   Linear falloff",false,true); }
        else {
            if dynamic { ak_label(c,AkRect(x,r.y+191,344,28),"Applies once at the next physics step.",0xffb1c9df); }
            else { ak_label(c,AkRect(x,r.y+191,344,28),"Select an enabled dynamic body.",0xffffbc78); }
            ak_ui_button(c,ak_contacts_live_rect(r,15),"Apply once",false,dynamic);
        }
        let same: Bool = app.doc.live.selected.index == p.owner.index && app.doc.live.selected.generation == p.owner.generation;
        if p.tested && same { ak_contacts_stat(c,AkRect(x,r.y+265,344,25),"Last test    /    Bodies affected   ",cast<F32>(p.affected)); }
        ak_rect(&mut c.frame,AkRect(x,r.y+295,344,1),0xff35495d);
        ak_label(c,AkRect(x,r.y+300,171,24),"LAST CONTACT",0xff8edfcf);
        if !same || !p.contact.valid {
            ak_label(c,AkRect(x,r.y+334,344,24),"Waiting for a collision or trigger event.",0xffb1c9df);
            return;
        }
        let e: AkContactInfo = p.contact;
        let codes: Array<Utf8,9> = array<Array<Utf8,9>>("Collision enter","Collision stay","Collision exit","Trigger enter",
            "Trigger stay","Trigger exit","Sleep","Wake","CCD impact");
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(codes[cast<USize>(e.code)]));
        if e.swept && e.code != 8 { ak_text_append(&mut line,utf8_bytes("   CCD")); }
        ak_text_append(&mut line,utf8_bytes("    /    Object #")); ak_text_unsigned(&mut line,cast<U64>(e.peer.index));
        ak_component_query_text(c,AkRect(x,r.y+326,344,26),&line,0xffe4c187);
        ak_contacts_stat(c,AkRect(x+182,r.y+300,162,24),"Tick   ",cast<F32>(p.tick));
        ak_contacts_stat(c,AkRect(x,r.y+353,344,25),"Closing speed  (m/s)     ",e.closing_speed);
        ak_contacts_stat(c,AkRect(x,r.y+379,344,25),"Normal impulse  (N s)     ",e.impulse);
    }

    fn ak_contacts_test(app: &mut AkEditor, k: USize, b: AkBodyInfo) -> Unit {
        if k == 16 {
            app.text_clip = ak_contacts_code(app.play.physics_panel);
            if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                app.doc.error = ak_text_copy(utf8_bytes("Cannot write to system clipboard"));
            } else { app.notice = ak_text_copy(utf8_bytes("Copied DLM action for this object's script")); }
            return;
        }
        let p: &mut AkPhysicsPanel = &mut app.play.physics_panel;
        if k < 5 { p.mode = k; return; }
        if k < 11 { if p.mode != 4 { p.axis = k-5; } return; }
        if k < 15 {
            if k >= 13 && p.mode != 4 { return; }
            let mut value: F32 = p.amount;
            if k >= 13 { value = p.radius; }
            if k%2 == 1 { value = ak_geo_max_scalar(0.125,value*0.5); }
            else { value = ak_geo_min_scalar(10000.0,value*2.0); }
            if k >= 13 { p.radius = value; } else { p.amount = value; }
            return;
        }
        let id: AkEntityId = app.doc.live.selected;
        let mut cmd: AkBodyAction = zero<AkBodyAction>();
        cmd.target = id;
        if p.mode == 4 {
            cmd.mode = 5; cmd.layers = 4294967295; cmd.radius = p.radius; cmd.strength = p.amount;
            cmd.center = ak_game_position(&app.doc.live.scene,id);
        } else {
            if !b.valid || b.kind != 2 || !b.enabled || b.driven { return; }
            cmd.mode = cast<U32>(p.mode); cmd.value = ak_geo_scale(ak_query_axis(p.axis),p.amount);
        }
        if p.owner.index != id.index || p.owner.generation != id.generation { p.contact = zero<AkContactInfo>(); }
        p.tested = true; p.owner = id;
        p.affected = ak_body_perform(&mut app.doc.live.scene.physics,&mut app.play.game.actions,cmd);
    }

    fn ak_contacts_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 {
            ak_label(c,AkRect(r.x+12,r.y+10,344,25),"Select an object in the hierarchy.",0xffb1c9df); return;
        }
        let who: AkScriptRef = ak_script_ref(id);
        let reader: AkScriptWorld = ak_script_world(&app.doc.live.scene,who);
        let b: AkBodyInfo = ak_world_body(&reader,who);
        if app.play.active { ak_contacts_live(c,app,r,b); }
        else { ak_contacts_edit(c,app,r,b); }
    }

    fn ak_contacts_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return; }
        let who: AkScriptRef = ak_script_ref(id);
        let reader: AkScriptWorld = ak_script_world(&app.doc.live.scene,who);
        let b: AkBodyInfo = ak_world_body(&reader,who);
        if app.play.active {
            for i in 0..17 {
                if ak_rect_hit(ak_contacts_live_rect(r,i),x,y) { ak_contacts_test(app,i,b); return; }
            }
        } else {
            for i in 0..48 {
                if ak_rect_hit(ak_contacts_rect(r,i),x,y) { ak_contacts_apply(app,i,b); return; }
            }
        }
    }
}
