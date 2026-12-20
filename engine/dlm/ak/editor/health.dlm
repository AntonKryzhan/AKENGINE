module ak.editor.health
import ak.editor.contacts

native {
    fn ak_health_field(r: AkRect, i: USize) -> AkRect {
        let x: I32 = r.x+108+cast<I32>(i%2)*175;
        if i < 4 { return AkRect(x,r.y+42+cast<I32>(i/2)*31,73,27); }
        if i < 8 { return AkRect(x,r.y+133+cast<I32>((i-4)/2)*31,73,27); }
        if i < 10 { return AkRect(x,r.y+221,73,27); }
        if i < 12 { return AkRect(x,r.y+378,73,27); }
        return AkRect(x,r.y+164,73,27);
    }

    fn ak_health_rect(r: AkRect, k: USize) -> AkRect {
        let x: I32 = r.x+12;
        if k < 3 { return AkRect(x,r.y+63+cast<I32>(k)*83,344,32); }
        if k == 3 { return AkRect(x+261,r.y+7,83,25); }
        if k < 7 { return AkRect(x+cast<I32>(k-4)*116,r.y+279,112,27); }
        if k == 7 { return AkRect(x,r.y+342,31,28); }
        if k == 8 { return AkRect(x+313,r.y+342,31,28); }
        if k < 14 { return AkRect(x+69*cast<I32>(k-9),r.y+127,66,28); }
        if k < 18 { return AkRect(x+87*cast<I32>(k-14),r.y+238,83,31); }
        if k == 18 { return AkRect(x,r.y+200,169,28); }
        return AkRect(x+175,r.y+200,169,28);
    }

    fn ak_health_readout(c: &mut AkCanvas, r: AkRect, i: USize, v: F32, enabled: Bool) -> Unit {
        let names: Array<Utf8,14> = array<Array<Utf8,14>>("Max HP","Armor","Regen / s","Delay (s)","Kinetic","Heat","Shock","Blast",
            "Min (N s)","HP / N s","Pieces","Speed m/s","Amount","Radius (m)");
        let box: AkRect = ak_health_field(r,i);
        ak_label(c,AkRect(box.x-96,box.y,93,box.h),names[i],0xffc5d6e5);
        if !enabled {
            ak_rect(&mut c.frame,box,0xff1b2530);
            ak_label(c,AkRect(box.x+9,box.y,55,box.h),"-",0xff7e95ab);
            return;
        }
        let digits: Buffer<U8> = ak_property_decimal(cast<F64>(v),true);
        ak_rect(&mut c.frame,box,0xff20384a);
        let mut color: U32 = 0xff8aead6;
        if v < 0.0 { color = 0xffffb970; }
        ak_component_query_text(c,AkRect(box.x+7,box.y,box.w-8,box.h),&digits,color);
    }

    fn ak_health_config(c: &mut AkCanvas, app: &AkEditor, r: AkRect, p: AkHealthProfile) -> Unit {
        let x: I32 = r.x+12;
        let standalone: Bool = ak_pool_allowed(&app.doc.live.scene,app.doc.live.selected);
        ak_label(c,AkRect(x,r.y+7,258,26),"HEALTH    /    DEFENSE",0xff8edfcf);
        if p.maximum == 0.0 {
            let names: Array<Utf8,3> = array<Array<Utf8,3>>("Add health","Add health and armor","Add breakable object");
            let hints: Array<Utf8,3> = array<Array<Utf8,3>>("100 HP    /    Keep at zero","100 HP + 50 armor    /    Kinetic and blast","25 HP    /    Impact damage and destruction");
            ak_label(c,AkRect(x,r.y+34,344,24),"Choose a starting point for this object.",0xffb2c9df);
            for i in 0..3 {
                let box: AkRect = ak_health_rect(r,i);
                ak_ui_button(c,box,names[i],i == 0,i != 2 || standalone);
                ak_label(c,AkRect(x,box.y+35,344,24),hints[i],0xff98b5ce);
            }
            if !standalone { ak_label(c,AkRect(x,r.y+310,344,26),"Linked objects support Keep at zero.",0xffffbc78); }
            return;
        }
        ak_ui_button(c,ak_health_rect(r,3),"Remove",false,true);
        for i in 0..12 { ak_health_readout(c,r,i,ak_health_value(p,i),i < 10 || p.pieces > 0); }
        ak_label(c,AkRect(x,r.y+104,344,26),"RESISTANCE   %      /      -100 to 100",0xff8eb2cf);
        ak_label(c,AkRect(x,r.y+193,344,25),"IMPACT     /     0 HP per N s disables",0xff8eb2cf);
        ak_label(c,AkRect(x,r.y+250,344,26),"AT ZERO HP",0xff8eb2cf);
        let response: Array<Utf8,3> = array<Array<Utf8,3>>("Keep","Hide","Destroy");
        for i in 0..3 { ak_ui_button(c,ak_health_rect(r,i+4),response[i],p.response == cast<U32>(i),i == 0 || standalone); }
        ak_label(c,AkRect(x,r.y+312,344,27),"FRAGMENTS     /     Dynamic pool",0xff8eb2cf);
        ak_ui_button(c,ak_health_rect(r,7),"<",false,true);
        ak_ui_button(c,ak_health_rect(r,8),">",false,true);
        ak_rect(&mut c.frame,AkRect(x+35,r.y+342,274,28),0xff1b3042);
        if p.fragments.index == 0 { ak_label(c,AkRect(x+45,r.y+342,253,28),"None",0xffa0b3c6); }
        else {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(p.fragments.index)-1];
            ak_component_query_text(c,AkRect(x+45,r.y+342,252,28),&e.name,0xff8aead6);
        }
    }

    fn ak_health_bar(c: &mut AkCanvas, box: AkRect, title: Utf8, value: F32, capacity: F32, color: U32) -> Unit {
        let mut text: Buffer<U8> = ak_text_copy(utf8_bytes(title));
        ak_query_number(&mut text,value); ak_text_append(&mut text,utf8_bytes("  /  "));
        ak_query_number(&mut text,capacity);
        ak_component_query_text(c,AkRect(box.x,box.y,box.w,21),&text,0xffcfe2ed);
        ak_rect(&mut c.frame,AkRect(box.x,box.y+23,box.w,7),0xff263b4f);
        if capacity > 0.0 && value > 0.0 {
            ak_rect(&mut c.frame,AkRect(box.x,box.y+23,cast<I32>(floor(cast<F32>(box.w)*ak_math_saturate(value/capacity)+0.5)),7),color);
        }
    }

    fn ak_health_live(c: &mut AkCanvas, app: &AkEditor, r: AkRect, p: AkHealthProfile, v: AkVitalState) -> Unit {
        let x: I32 = r.x+12;
        let panel: AkHealthPanel = app.health;
        let types: Array<Utf8,5> = array<Array<Utf8,5>>("Kinetic","Heat","Shock","Blast","Direct");
        let dead: Bool = v.health == 0.0;
        ak_label(c,AkRect(x,r.y+5,220,25),"HEALTH    /    PLAY",0xff8edfcf);
        if dead { ak_label(c,AkRect(x+225,r.y+5,119,25),"DEFEATED",0xffffac6c); }
        ak_health_bar(c,AkRect(x,r.y+32,344,32),"Health    ",v.health,p.maximum,0xff53d3b8);
        ak_health_bar(c,AkRect(x,r.y+68,344,32),"Armor     ",v.armor,p.armor,0xff6eafff);
        ak_label(c,AkRect(x,r.y+101,344,24),"TEST DAMAGE",0xff8eb2cf);
        for i in 0..5 { ak_ui_button(c,ak_health_rect(r,9+i),types[i],panel.kind == cast<U32>(i),true); }
        ak_health_readout(c,r,12,panel.amount,true);
        ak_health_readout(c,r,13,panel.radius,panel.radial);
        if panel.radial { ak_ui_button(c,ak_health_rect(r,18),"Radial   /   Linear",true,true); }
        else { ak_ui_button(c,ak_health_rect(r,18),"Single target",false,true); }
        ak_ui_button(c,ak_health_rect(r,19),"Copy DLM",false,true);
        ak_ui_button(c,ak_health_rect(r,14),"Damage",true,!dead);
        ak_ui_button(c,ak_health_rect(r,15),"Heal",false,!dead && v.health < p.maximum);
        ak_ui_button(c,ak_health_rect(r,16),"Repair",false,!dead && v.armor < p.armor);
        ak_ui_button(c,ak_health_rect(r,17),"Revive",false,dead);
        ak_rect(&mut c.frame,AkRect(x,r.y+281,344,1),0xff36495d);
        if v.hit == 0 {
            ak_label(c,AkRect(x,r.y+296,344,26),"Waiting for a hit.",0xff9eb9d1);
            ak_label(c,AkRect(x,r.y+325,344,25),"A test advances one step while paused.",0xffaac4da);
        } else {
            let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("LAST HIT    /    "));
            ak_text_append(&mut line,utf8_bytes(types[cast<USize>(v.kind)]));
            ak_text_append(&mut line,utf8_bytes("    /    Tick ")); ak_text_unsigned(&mut line,v.hit);
            ak_component_query_text(c,AkRect(x,r.y+288,344,25),&line,0xffe8bd7b);
            ak_contacts_stat(c,AkRect(x,r.y+316,166,24),"HP lost    ",v.lost);
            ak_contacts_stat(c,AkRect(x+175,r.y+316,169,24),"Armor lost    ",v.absorbed);
            ak_contacts_stat(c,AkRect(x,r.y+343,166,24),"Resisted    ",v.resisted);
            ak_contacts_stat(c,AkRect(x+175,r.y+343,169,24),"Source #",cast<F32>(v.source.index));
        }
        let mut info: Buffer<U8> = ak_text_copy(utf8_bytes("Fragments    "));
        ak_text_unsigned(&mut info,app.play.game.damage.fragments);
        ak_text_append(&mut info,utf8_bytes("      Pool misses    ")); ak_text_unsigned(&mut info,app.play.game.damage.missed);
        ak_component_query_text(c,AkRect(x,r.y+377,344,28),&info,0xff8edfcf);
    }

    fn ak_health_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        let w: &AkWorld = &app.doc.live.scene.world;
        if ak_ecs_row(w,id) == 0 {
            ak_label(c,AkRect(r.x+12,r.y+11,344,26),"Select an object in the hierarchy.",0xffaac4da); return;
        }
        let at: USize = cast<USize>(id.index)-1;
        let p: AkHealthProfile = w.entities[at].health;
        if !app.play.active { ak_health_config(c,app,r,p); return; }
        if p.maximum == 0.0 || at >= len(&w.vitals) {
            ak_label(c,AkRect(r.x+12,r.y+11,344,26),"Stop Play to add health to this object.",0xffaac4da); return;
        }
        if !ak_life_known(&w.entities[at]) || w.entities[at].life.state == 1 {
            ak_label(c,AkRect(r.x+12,r.y+11,344,26),"Select a live instance in Pools.",0xffaac4da); return;
        }
        ak_health_live(c,app,r,p,w.vitals[at]);
    }

    fn ak_health_choose_pool(app: &mut AkEditor, current: AkEntityId, previous: Bool) -> Unit {
        let w: &AkWorld = &app.doc.live.scene.world;
        let n: USize = len(&w.order)+1;
        let row: USize = cast<USize>(ak_ecs_row(w,current));
        for i in 1..n {
            let mut next: USize = (row+i)%n;
            if previous { next = (row+n-i)%n; }
            if next == 0 { ak_editor_health_pool(app,zero<AkEntityId>()); return; }
            let id: AkEntityId = ak_ecs_id_at(w,next-1);
            if id.index != app.doc.live.selected.index && ak_health_fragment_pool(&app.doc.live.scene,id) {
                ak_editor_health_pool(app,id); return;
            }
        }
        app.notice = ak_text_copy(utf8_bytes("Create a Dynamic body and add it to Pools first"));
    }

    fn ak_health_code(p: AkHealthPanel) -> Buffer<U8> {
        let mut out: Buffer<U8> = buffer<U8>(0);
        if p.radial {
            ak_text_append(&mut out,utf8_bytes("ak_radial_damage(c,zero<AkVec3>(),"));
            ak_query_literal(&mut out,p.radius); push(&mut out,U8(44));
        } else {
            ak_text_append(&mut out,utf8_bytes("let victim: AkScriptRef = c.entity;\nak_damage(c,victim,"));
        }
        ak_query_literal(&mut out,p.amount); push(&mut out,U8(44));
        ak_text_unsigned(&mut out,cast<U64>(p.kind));
        if p.radial { ak_text_append(&mut out,utf8_bytes(",U32(4294967295),true,true")); }
        ak_text_append(&mut out,utf8_bytes(");\n"));
        return move out;
    }

    fn ak_health_test(app: &mut AkEditor, k: USize, p: AkHealthProfile, v: AkVitalState) -> Unit {
        if k < 14 { app.health.kind = cast<U32>(k-9); return; }
        if k == 18 { app.health.radial = !app.health.radial; return; }
        if k == 19 {
            app.text_clip = ak_health_code(app.health);
            if app.native_window != 0 && !ak_clip_system(app.native_window,&mut app.text_clip,false) {
                app.doc.error = ak_text_copy(utf8_bytes("Cannot write to system clipboard"));
            } else { app.notice = ak_text_copy(utf8_bytes("Copied damage call for this object's script")); }
            return;
        }
        if app.play.invalid || app.play.flow.mode != 0 || (v.health == 0.0) != (k == 17) ||
            (k == 15 && v.health >= p.maximum) || (k == 16 && v.armor >= p.armor) { return; }
        let id: AkEntityId = app.doc.live.selected;
        let mut cmd: AkDamageCommand = ak_damage_direct(id,id,app.health.kind,app.health.amount);
        if k != 14 { cmd.kind = cast<U32>(k-10); }
        else if app.health.radial {
            cmd.center = ak_game_position(&app.doc.live.scene,id); cmd.target = zero<AkEntityId>();
            cmd.radius = app.health.radius; cmd.layers = 4294967295; cmd.linear = true; cmd.include_self = true;
        }
        if !ak_damage_queue(&mut app.play.game.damage,cmd) {
            app.doc.error = ak_text_copy(utf8_bytes("Cannot queue test damage")); return;
        }
        if app.play.paused { ak_editor_play_step(app); }
    }

    fn ak_health_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return; }
        let at: USize = cast<USize>(id.index)-1;
        let mut p: AkHealthProfile = app.doc.live.scene.world.entities[at].health;
        if p.maximum == 0.0 {
            if !app.play.active {
                for i in 0..3 {
                    if ak_rect_hit(ak_health_rect(r,i),x,y) && (i < 2 || ak_pool_allowed(&app.doc.live.scene,id)) {
                        ak_editor_health_preset(app,i); return;
                    }
                }
            }
            return;
        }
        let mut first: USize = 0;
        let mut end: USize = 12;
        if app.play.active {
            if at >= len(&app.doc.live.scene.world.vitals) || !ak_life_known(&app.doc.live.scene.world.entities[at]) ||
                app.doc.live.scene.world.entities[at].life.state == 1 { return; }
            first = 12; end = 13;
            if app.health.radial { end = 14; }
        } else if p.pieces == 0 { end = 10; }
        for i in first..end {
            if !ak_rect_hit(ak_health_field(r,i),x,y) { continue; }
            let mut v: F32 = app.health.amount;
            if i < 12 { v = ak_health_value(p,i); }
            if i == 13 { v = app.health.radius; }
            app.text = ak_property_decimal(cast<F64>(v),true);
            app.caret = AkCaret(len(&app.text),0); app.field_ = i+282; return;
        }
        if app.play.active {
            let live: AkVitalState = app.doc.live.scene.world.vitals[at];
            for k in 9..20 {
                if ak_rect_hit(ak_health_rect(r,k),x,y) { ak_health_test(app,k,p,live); return; }
            }
            return;
        }
        for k in 3..9 {
            if !ak_rect_hit(ak_health_rect(r,k),x,y) { continue; }
            if k == 3 { ak_editor_health_write(app,zero<AkHealthProfile>()); }
            else if k < 7 {
                if k == 4 || ak_pool_allowed(&app.doc.live.scene,id) {
                    p.response = cast<U32>(k-4); ak_editor_health_write(app,p);
                }
            } else { ak_health_choose_pool(app,p.fragments,k == 7); }
            return;
        }
    }
}
