module ak.editor.arms
import ak.editor.health

native {
    fn ak_arms_field(r: AkRect, i: USize) -> AkRect {
        if i == 60 || i == 61 { return AkRect(r.x+108+cast<I32>(i-60)*175,r.y+96,73,27); }
        if i >= 39 {
            let mut n: USize = i-39;
            if i >= 53 { n = i-53; }
            return AkRect(r.x+108+cast<I32>(n%2)*175,r.y+107+cast<I32>(n/2)*34,73,27);
        }
        if i >= 37 { return AkRect(r.x+108+cast<I32>(i-37)*175,r.y+66,73,27); }
        let x: I32 = r.x+108+cast<I32>(i%2)*175;
        if i < 10 { return AkRect(x,r.y+87+cast<I32>(i/2)*32,73,27); }
        if i < 24 { return AkRect(x,r.y+75+cast<I32>((i-10)/2)*34,73,27); }
        if i == 36 { return AkRect(x,r.y+313,73,27); }
        return AkRect(x,r.y+112+cast<I32>((i-24)/2)*33,73,27);
    }

    fn ak_arms_rect(r: AkRect, i: USize) -> AkRect {
        let x: I32 = r.x+12;
        if i < 4 { return AkRect(x+cast<I32>(i)*58,r.y+9,55,28); }
        if i == 34 { return AkRect(x+232,r.y+9,54,28); }
        if i == 35 { return AkRect(x+289,r.y+9,55,28); }
        if i == 36 { return AkRect(x,r.y+46,168,29); }
        if i == 37 { return AkRect(x+175,r.y+46,79,29); }
        if i == 38 { return AkRect(x+260,r.y+46,84,29); }
        if i < 7 { return AkRect(x+cast<I32>(i-4)*116,r.y+48,112,29); }
        if i < 11 { return AkRect(x+cast<I32>((i-7)%2)*175,r.y+258+cast<I32>((i-7)/2)*36,169,30); }
        if i == 11 { return AkRect(x,r.y+46,32,28); }
        if i == 12 { return AkRect(x+312,r.y+46,32,28); }
        if i == 13 { return AkRect(x,r.y+78,344,28); }
        if i == 14 { return AkRect(x+233,r.y+371,111,30); }
        if i < 18 { return AkRect(x,r.y+96+cast<I32>(i-15)*89,344,33); }
        if i < 26 { return AkRect(x,r.y+81+cast<I32>(i-18)*36,344,32); }
        if i == 26 { return AkRect(x,r.y+374,81,30); }
        if i == 27 { return AkRect(x+263,r.y+374,81,30); }
        if i < 31 { return AkRect(x+cast<I32>(i-28)*116,r.y+124,112,31); }
        if i < 33 { return AkRect(x+cast<I32>(i-31)*175,r.y+161,169,30); }
        return AkRect(x,r.y+371,344,30);
    }

    fn ak_arms_fields(c: &mut AkCanvas, r: AkRect, p: AkWeaponProfile, shape: AkPhysicsCollider, page: USize, live: Bool) -> Unit {
        let names: Array<Utf8,37> = array<Array<Utf8,37>>("Magazine","Reserve","RPM","Reload (s)","Burst size","Pellets",
            "HP / pellet","Blast (m)","Recoil","Muzzle (m)","Speed m/s","Mass (g)","Width mm","Drag Cd","Gravity x","Range (m)",
            "Cone (deg)","Air kg/m3","Wind X","Wind Y","Wind Z","Bounces","Layer mask","Pierces","Depth mm","kg / m3",
            "Yield MPa","Elastic GPa","Sound m/s","Deform mm","Loss","Dissipation","Static grip","Friction","Restitution","Rolling","Trace mm");
        for i in 0..37 {
            if (i < 10 && page != 0) || (((i >= 10 && i < 24) || i == 36) && page != 1) ||
                (i >= 24 && i < 36 && page != 2) { continue; }
            let box_: AkRect = ak_arms_field(r,i);
            let digits: Buffer<U8> = ak_property_decimal(ak_arms_value(p,shape,i),true);
            let mut color: U32 = 0xff20384a;
            if live { color = 0xff202b37; }
            ak_label(c,AkRect(box_.x-96,box_.y,94,27),names[i],0xffc5d6e5);
            ak_rect(&mut c.frame,box_,color);
            if i == 22 && p.layers == 4294967295 {
                ak_label(c,AkRect(box_.x+6,box_.y,64,27),"All",0xff8aead6);
            } else { ak_component_query_text(c,AkRect(box_.x+5,box_.y,68,27),&digits,0xff8aead6); }
        }
    }

    fn ak_arms_compare(p: AkWeaponProfile, preset: U32, depth: F32, angle: F32) -> AkImpactResult {
        return ak_arms_material_test(p,preset,depth,angle,0.0);
    }

    fn ak_arms_material_test(p: AkWeaponProfile, preset: U32, depth: F32, angle: F32, wear: F32) -> AkImpactResult {
        let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
        c.barrier.thickness = depth/1000.0;
        ak_editor_solid_apply(&mut c,preset);
        c.barrier.wear = ak_math_saturate(wear*0.01);
        let mut f: AkFlight = zero<AkFlight>();
        f.velocity = AkVec3(0.0,0.0,p.speed);
        let mut hit: AkFlightHit = zero<AkFlightHit>();
        let rad: F32 = angle*0.0174532925;
        hit.normal = AkVec3(sin(rad),0.0,-cos(rad));
        return ak_flight_response(c,p,&f,hit);
    }

    fn ak_arms_matrix(c: &mut AkCanvas, app: &AkEditor, r: AkRect, weapon: AkWeaponProfile) -> Unit {
        let x: I32 = r.x+12;
        let mut p: AkWeaponProfile = weapon;
        let mut title: Utf8 = "Selected weapon";
        if p.magazine == 0 { p = ak_weapon_default(0); title = "Default automatic"; }
        let sample: AkFlight = ak_flight_sample(p,app.arms.distance,app.doc.live.scene.physics.config.gravity);
        p.speed = ak_geo_length(sample.velocity);
        ak_label(c,AkRect(x,r.y+41,169,23),title,0xff8aead6);
        if p.speed > 0.0 { ak_contacts_stat(c,AkRect(x+175,r.y+41,169,23),"m/s   ",p.speed); }
        else { ak_label(c,AkRect(x+175,r.y+41,169,23),"Out of range",0xffffb77e); }
        let depth: F32 = app.arms.depth;
        let angle: F32 = app.arms.angle;
        for i in 0..4 {
            let mut field: USize = 37+i;
            if i >= 2 { field = 58+i; }
            let box_: AkRect = ak_arms_field(r,field);
            let mut value: F32 = depth;
            let mut name: Utf8 = "Depth mm";
            if i == 1 { name = "Angle (deg)"; value = angle; }
            if i == 2 { name = "Range m"; value = app.arms.distance; }
            if i == 3 { name = "Wear %"; value = app.arms.wear; }
            ak_label(c,AkRect(box_.x-96,box_.y,94,27),name,0xffc5d6e5);
            ak_rect(&mut c.frame,box_,0xff20384a);
            let digits: Buffer<U8> = ak_property_decimal(cast<F64>(value),true);
            ak_component_query_text(c,AkRect(box_.x+6,box_.y,66,27),&digits,0xff8aead6);
        }
        if p.speed <= 0.0 {
            ak_contacts_stat(c,AkRect(x,r.y+152,344,27),"Weapon range (m)    ",p.range);
            ak_label(c,AkRect(x,r.y+180,344,27),"Reduce range to compare materials.",0xffc5d6e5);
            ak_arms_pager(c,r,app.arms.list);
            return;
        }
        ak_label(c,AkRect(x,r.y+124,144,22),"MATERIAL",0xff8eb2cf);
        ak_label(c,AkRect(x+155,r.y+124,95,22),"RESULT",0xff8eb2cf);
        ak_label(c,AkRect(x+257,r.y+124,87,22),"ENERGY %",0xff8eb2cf);
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("","Stop","Pierce","Bounce");
        let colors: Array<U32,4> = array<Array<U32,4>>(0,0xffffb77e,0xff8aead6,0xff8bc1ff);
        for i in 0..8 {
            let id: U32 = cast<U32>(app.arms.list*8+i+1);
            let y: I32 = r.y+146+cast<I32>(i)*25;
            let res: AkImpactResult = ak_arms_material_test(p,id,depth,angle,app.arms.wear);
            let k: USize = cast<USize>(res.code);
            let ratio: F32 = ak_math_saturate(res.retained/(0.5*p.mass*p.speed*p.speed));
            if i%2 == 0 { ak_rect(&mut c.frame,AkRect(x,y,344,24),0xff192938); }
            ak_label(c,AkRect(x+3,y,148,24),ak_solid_name(id),0xffcaddeb);
            ak_label(c,AkRect(x+155,y,98,24),names[k],colors[k]);
            ak_rect(&mut c.frame,AkRect(x+258,y+9,41,6),0xff364a5b);
            if ratio > 0.0 { ak_rect(&mut c.frame,AkRect(x+258,y+9,cast<I32>(floor(ratio*41.0+0.5)),6),colors[k]); }
            let mut num: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut num,cast<U64>(floor(ratio*100.0+0.5))); push(&mut num,U8(37));
            ak_component_query_text(c,AkRect(x+305,y,39,24),&num,colors[k]);
        }
        ak_label(c,AkRect(x,r.y+345,344,25),"0 deg is head-on. Energy left after impact.",0xffa4bfd7);
        ak_arms_pager(c,r,app.arms.list);
    }

    fn ak_arms_pager(c: &mut AkCanvas, r: AkRect, page: USize) -> Unit {
        ak_ui_button(c,ak_arms_rect(r,26),"Prev",false,true);
        ak_ui_button(c,ak_arms_rect(r,27),"Next",false,true);
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Page    "));
        ak_text_unsigned(&mut line,cast<U64>(page+1)); ak_text_append(&mut line,utf8_bytes("    /    5"));
        ak_component_query_text(c,AkRect(r.x+140,r.y+374,135,30),&line,0xffc5d6e5);
    }

    fn ak_arms_page_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        for i in 0..2 {
            if ak_rect_hit(ak_arms_rect(r,i+26),x,y) { app.arms.list = (app.arms.list+4+i*2)%5; }
        }
    }


    fn ak_arms_material(c: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let x: I32 = r.x+12;
        let number: USize = ak_editor_shape_number(app);
        let info: AkColliderInfo = ak_editor_collider(app,number);
        if !info.valid {
            ak_label(c,AkRect(x,r.y+54,344,27),"This object has no physics collider.",0xffeab98b);
            ak_label(c,AkRect(x,r.y+87,344,27),"Add a body in Physics to assign a material.",0xffbdccde); return;
        }
        let shape: AkPhysicsCollider = app.doc.live.scene.physics.colliders[info.index];
        let b: AkBarrier = shape.barrier;
        if app.arms.library && !app.play.active {
            ak_ui_button(c,AkRect(x,r.y+46,344,28),"Choose a material    /    Cancel",false,true);
            for i in 0..8 {
                let id: U32 = cast<U32>(app.arms.list*8+i+1);
                let box_: AkRect = ak_arms_rect(r,i+18);
                ak_ui_button(c,box_,ak_solid_name(id),b.preset == id,true);
                ak_contacts_stat(c,AkRect(box_.x+238,box_.y,105,32),"MPa  ",ak_solid_profile(id).strength);
            }
            ak_arms_pager(c,r,app.arms.list); return;
        }
        ak_ui_button(c,ak_arms_rect(r,11),"<",false,number > 0);
        ak_ui_button(c,ak_arms_rect(r,12),">",false,ak_editor_collider(app,number+1).valid);
        ak_contacts_stat(c,AkRect(x+101,r.y+46,190,28),"COLLIDER    ",cast<F32>(number+1));
        ak_ui_button(c,ak_arms_rect(r,13),ak_solid_name(b.preset),b.preset > 0,!app.play.active);
        if b.preset == 0 {
            ak_label(c,AkRect(x,r.y+120,344,26),"Shots stop on this collider.",0xffeab98b);
            ak_label(c,AkRect(x,r.y+153,344,26),"Choose a profile above for penetration.",0xffaac4da);
            ak_label(c,AkRect(x,r.y+186,344,26),"A profile also sets density and friction.",0xffaac4da); return;
        }
        ak_arms_fields(c,r,zero<AkWeaponProfile>(),shape,2,app.play.active);
        ak_label(c,AkRect(x,r.y+316,344,26),"Depth 0 uses the collider's actual shape.",0xffa4bfd7);
        if app.play.active { ak_label(c,AkRect(x,r.y+341,344,26),"Stop Play before editing this material.",0xffa4bfd7); }
        else { ak_label(c,AkRect(x,r.y+341,344,26),"Click the material name to replace its values.",0xffa4bfd7); }
        ak_contacts_stat(c,AkRect(x,r.y+371,220,30),"Wear (%)     ",b.wear*100.0);
        ak_ui_button(c,ak_arms_rect(r,14),"Solid stop",false,!app.play.active);
    }

    fn ak_arms_test(c: &mut AkCanvas, app: &AkEditor, r: AkRect, p: AkWeaponProfile, at: USize) -> Unit {
        let x: I32 = r.x+12;
        ak_ui_button(c,ak_arms_rect(r,33),"Copy DLM fire command",false,true);
        if !app.play.active || !ak_weapon_ready(&app.doc.live.scene.world,at) {
            ak_label(c,AkRect(x,r.y+58,344,26),"Start Play and select a live weapon.",0xffc5d6e5);
            ak_label(c,AkRect(x,r.y+96,344,26),"Fire follows the object's local +Z axis.",0xffa4bfd7);
            ak_label(c,AkRect(x,r.y+134,344,26),"Pause to test one physics step at a time.",0xffa4bfd7); return;
        }
        let m: AkMagazine = app.doc.live.scene.world.magazines[at];
        ak_health_bar(c,AkRect(x,r.y+44,344,32),"Magazine    ",cast<F32>(m.rounds),cast<F32>(p.magazine),0xff53d3b8);
        ak_contacts_stat(c,AkRect(x+186,r.y+44,158,21),"Reserve   ",cast<F32>(m.spare));
        ak_contacts_stat(c,AkRect(x,r.y+84,170,27),"Reload (s)   ",cast<F32>(m.loading));
        ak_contacts_stat(c,AkRect(x+175,r.y+84,169,27),"Cooldown   ",cast<F32>(m.timer));
        let ready: Bool = !app.play.invalid && app.play.flow.mode == 0;
        ak_ui_button(c,ak_arms_rect(r,28),"Fire",true,ready && m.loading <= 0.0 && m.timer <= 0.0);
        ak_ui_button(c,ak_arms_rect(r,29),"Hold",m.held,ready && !m.held && p.input == 0);
        ak_ui_button(c,ak_arms_rect(r,30),"Release",false,ready && m.held && p.input == 0);
        ak_ui_button(c,ak_arms_rect(r,31),"Reload",false,ready && m.rounds < p.magazine && m.spare > 0 && m.loading <= 0.0);
        ak_ui_button(c,ak_arms_rect(r,32),"+ 1 magazine",false,ready && m.spare < 10000000);
        ak_rect(&mut c.frame,AkRect(x,r.y+207,344,1),0xff36495d);
        let result: Array<Utf8,4> = array<Array<Utf8,4>>("No hit yet","Stopped","Penetrated","Ricochet");
        ak_label(c,AkRect(x,r.y+217,134,27),result[cast<USize>(m.last)],0xff8aead6);
        if m.last > 0 { ak_label(c,AkRect(x+135,r.y+217,209,27),ak_solid_name(m.material),0xffffbf7a); }
        ak_contacts_stat(c,AkRect(x,r.y+249,170,27),"Spent (J)   ",m.spent);
        ak_contacts_stat(c,AkRect(x+175,r.y+249,169,27),"Left (J)   ",m.remaining);
        ak_contacts_stat(c,AkRect(x,r.y+279,170,27),"Path (mm)   ",m.path*1000.0);
        ak_contacts_stat(c,AkRect(x+175,r.y+279,169,27),"Range (m)   ",m.distance);
        ak_contacts_stat(c,AkRect(x,r.y+318,170,27),"Shots   ",cast<F32>(m.shots));
        ak_contacts_stat(c,AkRect(x+175,r.y+318,169,27),"Scene hits   ",cast<F32>(app.play.game.arsenal.hits));
    }

    fn ak_arms_response(c: &mut AkCanvas, app: &AkEditor, r: AkRect, p: AkWeaponProfile, spin: Bool) -> Unit {
        let x: I32 = r.x+12;
        let live: Bool = app.play.active;
        let mut shape: AkPhysicsCollider = zero<AkPhysicsCollider>();
        let mut first: USize = 39;
        let mut end: USize = 53;
        if !spin {
            let info: AkColliderInfo = ak_editor_collider(app,ak_editor_shape_number(app));
            if !info.valid || !ak_break_supported(&app.doc.live.scene,info.index) {
                ak_label(c,AkRect(x,r.y+55,344,28),"Select a static primitive.",0xffffbc78);
                ak_label(c,AkRect(x,r.y+90,344,26),"Cube, sphere, cylinder or capsule",0xffc5d6e5);
                ak_label(c,AkRect(x,r.y+118,344,26),"Use one centered collider fitted to the mesh.",0xffc5d6e5);
                ak_label(c,AkRect(x,r.y+146,344,26),"Triggers and pooled objects are excluded.",0xffc5d6e5);
                return;
            }
            shape = app.doc.live.scene.physics.colliders[info.index];
            if shape.fracture.cells == 0 {
                ak_ui_button(c,ak_arms_rect(r,36),"Enable fracture",true,!live);
                if shape.barrier.preset == 0 { ak_label(c,AkRect(x,r.y+92,344,25),"Default material    /    Concrete",0xffa4bfd7); }
                else { ak_label(c,AkRect(x,r.y+92,344,25),ak_solid_name(shape.barrier.preset),0xff8aead6); }
                ak_label(c,AkRect(x,r.y+122,344,25),"Change the profile on the Solid tab.",0xffa4bfd7);
                return;
            }
            ak_ui_button(c,ak_arms_rect(r,36),ak_break_name(shape.fracture.style),true,!live);
            ak_ui_button(c,ak_arms_rect(r,37),"Reset",false,!live);
            ak_ui_button(c,ak_arms_rect(r,38),"Disable",false,!live);
            ak_label(c,AkRect(x,r.y+79,177,24),ak_solid_name(shape.barrier.preset),0xff8aead6);
            if !live { ak_label(c,AkRect(x+175,r.y+79,169,24),"0 X     1 Y     2 Z",0xffa4bfd7); }
            if live {
                let mut percent: F32 = 100.0;
                if shape.cut > 0 && shape.cut <= len(&app.doc.live.scene.physics.cuts) {
                    let v: &AkCutVolume = &app.doc.live.scene.physics.cuts[shape.cut-1];
                    if v.initial != 0 { percent = 100.0*cast<F32>(v.remaining)/cast<F32>(v.initial); }
                }
                ak_contacts_stat(c,AkRect(x+175,r.y+79,169,24),"Solid %   ",percent);
                let stats: AkCutStats = app.play.game.arsenal.fracture;
                ak_contacts_stat(c,AkRect(x,r.y+347,169,25),"World hits   ",cast<F32>(stats.hits));
                ak_contacts_stat(c,AkRect(x+175,r.y+347,169,25),"Peak K   ",stats.peak);
                ak_contacts_stat(c,AkRect(x,r.y+376,169,25),"Active   ",cast<F32>(stats.physical));
                ak_contacts_stat(c,AkRect(x+175,r.y+376,169,25),"Sleeping   ",cast<F32>(stats.sleeping));
            } else {
                ak_label(c,AkRect(x,r.y+346,344,26),"Click the type to change the fracture pattern.",0xffa4bfd7);
                ak_label(c,AkRect(x,r.y+375,344,26),"Bodies 0 keeps only visual chips.",0xff8aead6);
            }
        } else {
            if p.magazine == 0 || p.instant != 0 {
                ak_label(c,AkRect(x,r.y+55,344,26),"Select a projectile weapon for spin and heat.",0xffffbc78); return;
            }
            if p.rotor.length == 0.0 {
                ak_ui_button(c,ak_arms_rect(r,36),"Enable rotor",true,!live);
                ak_label(c,AkRect(x,r.y+93,344,26),"Spin, precession, Magnus lift and heat transfer",0xffa4bfd7); return;
            }
            first = 53; end = 60;
            ak_ui_button(c,ak_arms_rect(r,36),"Spin and heat",true,false);
            ak_ui_button(c,ak_arms_rect(r,37),"Reset",false,!live);
            ak_ui_button(c,ak_arms_rect(r,38),"Disable",false,!live);
            ak_label(c,AkRect(x,r.y+79,344,24),"RIGID BODY    /    Axial spin and transverse inertia",0xff8aead6);
            ak_label(c,AkRect(x,r.y+252,344,25),"Use negative Hz to reverse the spin direction.",0xffa4bfd7);
            ak_label(c,AkRect(x,r.y+281,344,25),"Cp sets heat capacity at 298 K.",0xffa4bfd7);
            ak_label(c,AkRect(x,r.y+310,344,25),"h controls cooling to ambient air.",0xffa4bfd7);
            if live {
                ak_contacts_stat(c,AkRect(x,r.y+350,169,28),"Last Hz   ",app.play.game.arsenal.fracture.rotation);
                ak_contacts_stat(c,AkRect(x+175,r.y+350,169,28),"Last K   ",app.play.game.arsenal.fracture.temperature);
            }
        }
        let names: Array<Utf8,21> = array<Array<Utf8,21>>("Cells 8-32","Bodies / hit","Pattern","Axis 0-2","Radius m","Start J","G kJ/m2","Stretch","Cp J/kg.K","k W/m.K","Soften K","Heat share","Latent J/kg","Life s","Length mm","Spin Hz","Magnus","Align","Cp J/kg.K","h W/m2.K","Damp / s");
        for i in first..end {
            let box_: AkRect = ak_arms_field(r,i);
            let digits: Buffer<U8> = ak_property_decimal(ak_arms_value(p,shape,i),true);
            ak_label(c,AkRect(box_.x-96,box_.y,94,27),names[i-39],0xffc5d6e5);
            let mut tint: U32 = 0xff20384a;
            if live { tint = 0xff202b37; }
            ak_rect(&mut c.frame,box_,tint);
            ak_component_query_text(c,AkRect(box_.x+5,box_.y,68,27),&digits,0xff8aead6);
        }
    }

    fn ak_arms_response_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32, weapon: AkWeaponProfile, spin: Bool) -> Unit {
        if app.play.active { return; }
        let mut shape: AkPhysicsCollider = zero<AkPhysicsCollider>();
        let mut p: AkWeaponProfile = weapon;
        let mut first: USize = 39;
        let mut end: USize = 53;
        let cycle: Bool = ak_rect_hit(ak_arms_rect(r,36),x,y);
        let reset: Bool = ak_rect_hit(ak_arms_rect(r,37),x,y);
        let off: Bool = ak_rect_hit(ak_arms_rect(r,38),x,y);
        if !spin {
            let info: AkColliderInfo = ak_editor_collider(&*app,ak_editor_shape_number(&*app));
            if !info.valid || !ak_break_supported(&app.doc.live.scene,info.index) { return; }
            shape = app.doc.live.scene.physics.colliders[info.index];
            if shape.fracture.cells == 0 {
                if cycle { ak_editor_break(app,true,0); }
                return;
            }
            if cycle { ak_editor_break(app,true,shape.fracture.style%9+1); return; }
            if off || reset { ak_editor_break(app,reset,0); return; }
        } else {
            if p.magazine == 0 || p.instant != 0 { return; }
            first = 53; end = 60;
            if p.rotor.length == 0.0 {
                if cycle { p.rotor = ak_rotor_default(); ak_editor_weapon_write(app,p); }
                return;
            }
            if off || reset {
                p.rotor = zero<AkRotor>();
                if reset { p.rotor = ak_rotor_default(); }
                ak_editor_weapon_write(app,p); return;
            }
        }
        for i in first..end {
            if ak_rect_hit(ak_arms_field(r,i),x,y) {
                app.text = ak_property_decimal(ak_arms_value(p,shape,i),true);
                app.caret = AkCaret(len(&app.text),0); app.field_ = 850+i; return;
            }
        }
    }

    fn ak_arms_page(app: &AkEditor) -> USize {
        if app.play.active && app.arms.page < 2 { return 3; }
        return app.arms.page;
    }

    fn ak_arms_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let x: I32 = r.x+12;
        let page: USize = ak_arms_page(app);
        ak_ui_button(c,ak_arms_rect(r,34),"Matrix",page == 4,true);
        ak_ui_button(c,ak_arms_rect(r,35),"Break",page == 5,true);
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Arms","Flight","Solid","Test");
        for i in 0..4 { ak_ui_button(c,ak_arms_rect(r,i),names[i],page == i || (i == 1 && page == 6),i > 0 || !app.play.active); }
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 {
            ak_label(c,AkRect(x,r.y+53,344,26),"Select an object in the hierarchy.",0xffaac4da); return;
        }
        if page == 2 { ak_arms_material(c,app,r); return; }
        let at: USize = cast<USize>(id.index)-1;
        let p: AkWeaponProfile = app.doc.live.scene.world.entities[at].weapon;
        if page == 5 || page == 6 { ak_arms_response(c,app,r,p,page == 6); return; }
        if page == 4 { ak_arms_matrix(c,app,r,p); return; }
        if p.magazine == 0 {
            if app.play.active { ak_label(c,AkRect(x,r.y+53,344,26),"Stop Play to add a weapon.",0xffaac4da); return; }
            let styles: Array<Utf8,3> = array<Array<Utf8,3>>("Add automatic weapon","Add hitscan weapon","Add scatter weapon");
            let hints: Array<Utf8,3> = array<Array<Utf8,3>>("30 rounds    /    Hold to fire projectiles","12 rounds    /    Instant single shot","6 rounds    /    8 projectiles per shot");
            ak_label(c,AkRect(x,r.y+50,344,27),"Choose a starting point for this object.",0xffbdd1e5);
            for i in 0..3 {
                let box_: AkRect = ak_arms_rect(r,15+i);
                ak_ui_button(c,box_,styles[i],i == 0,true);
                ak_label(c,AkRect(x,box_.y+34,344,29),hints[i],0xff9ebbd4);
            }
            ak_label(c,AkRect(x,r.y+372,344,26),"Use Solid on the objects you shoot at.",0xff8aead6); return;
        }
        if page == 3 { ak_arms_test(c,app,r,p,at); return; }
        ak_arms_fields(c,r,p,zero<AkPhysicsCollider>(),page,false);
        if page == 1 {
            if p.instant != 0 { ak_label(c,AkRect(x,r.y+42,344,27),"HITSCAN    /    Wind, gravity and drag ignored",0xffffbc78); }
            else { ak_label(c,AkRect(x,r.y+42,344,27),"PROJECTILE    /    Wind in m/s",0xff8aead6); }
            ak_contacts_stat(c,AkRect(x+175,r.y+313,169,27),"J / pellet   ",0.5*p.mass*p.speed*p.speed);
            ak_label(c,AkRect(x,r.y+351,344,26),"Trace width 0 turns off the tracer.",0xffa4bfd7);
            ak_ui_button(c,ak_arms_rect(r,33),"Spin and heat    /    Rotor settings",p.rotor.length != 0.0,p.instant == 0); return;
        }
        let modes: Array<Utf8,3> = array<Array<Utf8,3>>("Semi","Auto","Burst");
        for i in 0..3 { ak_ui_button(c,ak_arms_rect(r,4+i),modes[i],p.mode == cast<U32>(i),true); }
        let inputs: Array<Utf8,3> = array<Array<Utf8,3>>("Input   /   Script","Input   /   Primary","Input   /   Secondary");
        let types: Array<Utf8,5> = array<Array<Utf8,5>>("Hit   /   Kinetic","Hit   /   Heat","Hit   /   Shock","Hit   /   Blast","Hit   /   Direct");
        let paths: Array<Utf8,2> = array<Array<Utf8,2>>("Projectile","Hitscan");
        ak_ui_button(c,ak_arms_rect(r,7),inputs[cast<USize>(p.input)],p.input != 0,true);
        ak_ui_button(c,ak_arms_rect(r,8),types[cast<USize>(p.kind)],false,true);
        ak_ui_button(c,ak_arms_rect(r,9),paths[cast<USize>(p.instant)],true,true);
        ak_ui_button(c,ak_arms_rect(r,10),"Remove weapon",false,true);
        ak_label(c,AkRect(x,r.y+338,344,26),"Aim along local +Z. Blast 0 disables splash.",0xffa4bfd7);
        if p.input == 0 { ak_label(c,AkRect(x,r.y+372,344,26),"Use Test in Play or trigger from DLM.",0xff8aead6); }
        else { ak_label(c,AkRect(x,r.y+372,344,26),"Reload with Action 1. Click Input to cycle.",0xff8aead6); }
    }

    fn ak_arms_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        if ak_rect_hit(ak_arms_rect(r,35),x,y) {
            app.arms.page = 5; app.arms.library = false; return;
        }
        if ak_rect_hit(ak_arms_rect(r,34),x,y) {
            app.arms.page = 4; app.arms.list = 0; app.arms.library = false; return;
        }
        for i in 0..4 {
            if ak_rect_hit(ak_arms_rect(r,i),x,y) {
                if i == 1 && app.play.active { app.arms.page = 6; return; }
                if i > 1 || !app.play.active { app.arms.page = i; app.arms.library = false; }
                return;
            }
        }
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return; }
        let at: USize = cast<USize>(id.index)-1;
        let mut p: AkWeaponProfile = app.doc.live.scene.world.entities[at].weapon;
        let mut shape: AkPhysicsCollider = zero<AkPhysicsCollider>();
        let page: USize = ak_arms_page(&*app);
        if page == 5 || page == 6 { ak_arms_response_click(app,r,x,y,p,page == 6); return; }
        if page == 1 && p.magazine != 0 && p.instant == 0 && ak_rect_hit(ak_arms_rect(r,33),x,y) { app.arms.page = 6; return; }
        if page == 4 {
            for j in 0..4 {
                let mut i: USize = 37+j;
                if j >= 2 { i = 58+j; }
                if ak_rect_hit(ak_arms_field(r,i),x,y) {
                    let mut value: F32 = app.arms.depth;
                    if i == 38 { value = app.arms.angle; }
                    if i == 60 { value = app.arms.distance; }
                    if i == 61 { value = app.arms.wear; }
                    app.text = ak_property_decimal(cast<F64>(value),true);
                    app.caret = AkCaret(len(&app.text),0); app.field_ = 850+i; return;
                }
            }
            ak_arms_page_click(app,r,x,y); return;
        }
        if page == 2 {
            let number: USize = ak_editor_shape_number(&*app);
            let info: AkColliderInfo = ak_editor_collider(&*app,number);
            if !info.valid { return; }
            if app.arms.library && !app.play.active {
                if ak_rect_hit(AkRect(r.x+12,r.y+46,344,28),x,y) { app.arms.library = false; return; }
                for i in 0..8 {
                    if ak_rect_hit(ak_arms_rect(r,i+18),x,y) {
                        let preset: U32 = cast<U32>(app.arms.list*8+i+1);
                        if ak_editor_solid(app,preset) { app.arms.library = false; }
                        return;
                    }
                }
                ak_arms_page_click(app,r,x,y);
                return;
            }
            if ak_rect_hit(ak_arms_rect(r,11),x,y) && number > 0 { ak_editor_shape_select(app,number-1); return; }
            if ak_rect_hit(ak_arms_rect(r,12),x,y) { ak_editor_shape_select(app,number+1); return; }
            if app.play.active { return; }
            shape = app.doc.live.scene.physics.colliders[info.index];
            if ak_rect_hit(ak_arms_rect(r,13),x,y) {
                app.arms.library = true; app.arms.list = 0;
                if shape.barrier.preset != 0 { app.arms.list = cast<USize>(shape.barrier.preset-1)/8; }
                return;
            }
            if shape.barrier.preset == 0 { return; }
            if ak_rect_hit(ak_arms_rect(r,14),x,y) { ak_editor_solid(app,0); return; }
        } else if p.magazine == 0 {
            if app.play.active { return; }
            for i in 0..3 {
                if ak_rect_hit(ak_arms_rect(r,15+i),x,y) {
                    if ak_editor_weapon_write(app,ak_weapon_default(cast<U32>(i))) { app.arms.page = 0; }
                    return;
                }
            }
            return;
        } else if page == 3 {
            if ak_rect_hit(ak_arms_rect(r,33),x,y) {
                app.text_clip = ak_text_copy(utf8_bytes("let gun: AkScriptRef = c.entity;\nak_fire(c,gun,zero<AkVec3>());\n"));
                if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                    app.doc.error = ak_text_copy(utf8_bytes("Cannot write to system clipboard"));
                } else { app.notice = ak_text_copy(utf8_bytes("Copied fire command for this object's script")); }
                return;
            }
            if !app.play.active || !ak_weapon_ready(&app.doc.live.scene.world,at) { return; }
            let m: AkMagazine = app.doc.live.scene.world.magazines[at];
            for i in 0..5 {
                if !ak_rect_hit(ak_arms_rect(r,i+28),x,y) { continue; }
                if (i == 0 && (m.loading > 0.0 || m.timer > 0.0)) || (i == 1 && (p.input != 0 || m.held)) ||
                    (i == 2 && (p.input != 0 || !m.held)) || (i == 3 && (m.rounds == p.magazine || m.spare == 0 || m.loading > 0.0)) ||
                    (i == 4 && m.spare >= 10000000) { return; }
                if !ak_editor_trigger(app,cast<U32>(i)) { app.notice = ak_text_copy(utf8_bytes("Weapon unavailable during this step")); }
                return;
            }
            return;
        } else if page == 0 {
            for i in 4..11 {
                if !ak_rect_hit(ak_arms_rect(r,i),x,y) { continue; }
                if i < 7 { p.mode = cast<U32>(i-4); }
                if i == 7 { p.input = (p.input+1)%3; }
                if i == 8 { p.kind = (p.kind+1)%5; }
                if i == 9 { p.instant = 1-p.instant; if p.instant == 1 { p.rotor = zero<AkRotor>(); } }
                if i == 10 { p = zero<AkWeaponProfile>(); }
                ak_editor_weapon_write(app,p); return;
            }
        }
        for i in 0..37 {
            if (i < 10 && page != 0) || (((i >= 10 && i < 24) || i == 36) && page != 1) ||
                (i >= 24 && i < 36 && page != 2) { continue; }
            if ak_rect_hit(ak_arms_field(r,i),x,y) {
                app.text = ak_property_decimal(ak_arms_value(p,shape,i),true);
                app.caret = AkCaret(len(&app.text),0); app.field_ = 850+i; return;
            }
        }
    }
}
