module ak.editor.pools
import ak.editor.queries

native {
    fn ak_pool_rect(r: AkRect, k: USize) -> AkRect {
        if k == 0 { return AkRect(r.x+12,r.y+10,30,27); }
        if k == 1 { return AkRect(r.x+326,r.y+10,30,27); }
        if k < 5 { return AkRect(r.x+12+cast<I32>(k-2)*116,r.y+86,112,29); }
        if k < 11 { return AkRect(r.x+198+cast<I32>((k-5)%2)*128,r.y+136+cast<I32>((k-5)/2)*44,30,30); }
        if k == 11 { return AkRect(r.x+12,r.y+368,222,34); }
        if k == 12 { return AkRect(r.x+240,r.y+368,116,34); }
        if k == 13 { return AkRect(r.x+12,r.y+118,344,32); }
        if k == 14 { return AkRect(r.x+12,r.y+366,46,30); }
        if k == 15 { return AkRect(r.x+310,r.y+366,46,30); }
        let y: I32 = r.y+161+cast<I32>((k-16)/3)*39;
        if (k-16)%3 == 0 { return AkRect(r.x+12,y,162,31); }
        return AkRect(r.x+178+cast<I32>((k-16)%3-1)*91,y,87,31);
    }

    fn ak_pool_field(r: AkRect, i: USize) -> AkRect {
        return AkRect(r.x+231,r.y+136+cast<I32>(i)*44,92,30);
    }

    fn ak_pool_preset(k: USize) -> AkPoolProfile {
        if k == 2 { return AkPoolProfile(8,0,0.0); }
        if k == 3 { return AkPoolProfile(32,0,2.0); }
        return AkPoolProfile(128,0,5.0);
    }

    fn ak_pool_next(app: &AkEditor, id: AkEntityId, backwards: Bool) -> AkEntityId {
        let w: &AkWorld = &app.doc.live.scene.world;
        let n: USize = len(&w.order);
        let row: USize = cast<USize>(ak_ecs_row(w,id));
        for i in 0..n {
            let mut at: USize = (row+i)%n;
            if backwards { at = (row+2*n-2-i)%n; }
            let next: AkEntityId = ak_ecs_id_at(w,at);
            if next.index != id.index && w.entities[cast<USize>(next.index)-1].life.profile.capacity != 0 { return next; }
        }
        return zero<AkEntityId>();
    }

    fn ak_pool_config_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect, id: AkEntityId, saved: AkPoolProfile) -> Unit {
        let p: AkPoolProfile = ak_editor_pool_profile(app,id);
        let x: I32 = r.x+12;
        let ready: Bool = ak_pool_allowed(&app.doc.live.scene,id);
        let names: Array<Utf8,3> = array<Array<Utf8,3>>("8   Manual","32   /   2 s","128   /   5 s");
        let fields: Array<Utf8,3> = array<Array<Utf8,3>>("Capacity","Active at start","Lifetime (seconds)");
        ak_label(c,AkRect(x,r.y+50,344,26),"Quick setup",0xff8eb2cf);
        for i in 0..3 {
            let preset: AkPoolProfile = ak_pool_preset(i+2);
            ak_ui_button(c,ak_pool_rect(r,i+2),names[i],p.capacity == preset.capacity && p.lifetime == preset.lifetime && p.initial == 0,ready);
            let y: I32 = r.y+136+cast<I32>(i)*44;
            ak_label(c,AkRect(x,y,180,30),fields[i],0xffc2d5e7);
            ak_ui_button(c,ak_pool_rect(r,5+i*2),"-",false,ready);
            ak_ui_button(c,ak_pool_rect(r,6+i*2),"+",false,ready);
            let mut b: Buffer<U8> = buffer<U8>(0);
            if i == 0 { ak_text_unsigned(&mut b,cast<U64>(p.capacity)); }
            if i == 1 { ak_text_unsigned(&mut b,cast<U64>(p.initial)); }
            if i == 2 {
                if p.lifetime == 0.0 { ak_text_append(&mut b,utf8_bytes("Manual")); }
                else { os_append_decimal(&mut b,cast<F64>(p.lifetime)); }
            }
            ak_rect(&mut c.frame,ak_pool_field(r,i),0xff1c3043);
            ak_component_query_text(c,AkRect(r.x+242,y,80,30),&b,0xff8aead6);
        }
        ak_rect(&mut c.frame,AkRect(x,r.y+270,344,1),0xff35495d);
        if ready {
            ak_label(c,AkRect(x,r.y+280,344,24),"Play hides the template and reserves slots.",0xffb1c9df);
            ak_label(c,AkRect(x,r.y+305,344,24),"Lifetime 0 keeps each object until release.",0xffb1c9df);
            if saved.capacity == 0 { ak_label(c,AkRect(x,r.y+330,344,24),"Create to enable this pool.",0xff84dac7); }
            else { ak_label(c,AkRect(x,r.y+330,344,24),"Select Play to inspect live instances.",0xff84dac7); }
        } else {
            ak_label(c,AkRect(x,r.y+280,344,24),"Select a standalone mesh, light or effect.",0xffffbc78);
            ak_label(c,AkRect(x,r.y+305,344,24),"Linked objects, agents, cameras and",0xffb1c9df);
            ak_label(c,AkRect(x,r.y+330,344,24),"controllers cannot be pooled.",0xffb1c9df);
        }
        if saved.capacity == 0 { ak_ui_button(c,ak_pool_rect(r,11),"Create pool",true,ready); }
        else { ak_ui_button(c,ak_pool_rect(r,11),"Apply settings",true,ready); }
        ak_ui_button(c,ak_pool_rect(r,12),"Remove pool",false,saved.capacity != 0);
    }

    fn ak_pool_page(p: AkPoolProfile, page: USize) -> USize {
        if page*5 >= cast<USize>(p.capacity) { return 0; }
        return page;
    }

    fn ak_pool_live_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect, pool: AkLifetime) -> Unit {
        let w: &AkWorld = &app.doc.live.scene.world;
        let n: USize = cast<USize>(pool.profile.capacity);
        let x: I32 = r.x+12;
        if n == 0 {
            ak_label(c,AkRect(x,r.y+51,344,28),"No pool on this object",0xff9eb3cc);
            ak_label(c,AkRect(x,r.y+90,344,28),"Use the arrows to browse existing pools.",0xffb1c9df);
            ak_label(c,AkRect(x,r.y+122,344,28),"Stop Play to create or edit a pool.",0xffb1c9df);
            let id: AkEntityId = app.doc.live.selected;
            if ak_pool_allowed(&app.doc.live.scene,id) && pool.state != 5 {
                if pool.state == 4 { ak_ui_button(c,ak_pool_rect(r,11),"Activate",true,true); }
                else { ak_ui_button(c,ak_pool_rect(r,11),"Deactivate",false,true); }
                ak_ui_button(c,ak_pool_rect(r,12),"Destroy",false,true);
            }
            return;
        }
        let mut live: USize = 0; let mut paused: USize = 0; let mut free: USize = 0;
        for i in pool.first..pool.first+n {
            let state: U32 = w.entities[i].life.state;
            if state == 3 { live = live+1; }
            if state == 4 { paused = paused+1; }
            if state == 2 { free = free+1; }
        }
        let mut b: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut b,cast<U64>(live)); ak_text_append(&mut b,utf8_bytes(" active      "));
        ak_text_unsigned(&mut b,cast<U64>(paused)); ak_text_append(&mut b,utf8_bytes(" paused      "));
        ak_text_unsigned(&mut b,cast<U64>(free)); ak_text_append(&mut b,utf8_bytes(" free"));
        ak_component_query_text(c,AkRect(x,r.y+51,344,26),&b,0xffc7e1f3);
        let width: I32 = cast<I32>(344*live/n);
        ak_rect(&mut c.frame,AkRect(x,r.y+86,344,8),0xff2c4256);
        if live != 0 { ak_rect(&mut c.frame,AkRect(x,r.y+86,width,8),0xff56d7b5); }
        if paused != 0 { ak_rect(&mut c.frame,AkRect(x+width,r.y+86,cast<I32>(344*(live+paused)/n)-width,8),0xffffb865); }
        if free == 0 { ak_ui_button(c,ak_pool_rect(r,13),"Pool full",false,false); }
        else { ak_ui_button(c,ak_pool_rect(r,13),"+  Spawn at template",true,true); }
        let page: USize = ak_pool_page(pool.profile,app.pools.page);
        for i in 0..5 {
            let slot: USize = page*5+i;
            if slot >= n { break; }
            let at: USize = pool.first+slot;
            let l: AkLifetime = w.entities[at].life;
            let box: AkRect = ak_pool_rect(r,16+i*3);
            let mut text: Buffer<U8> = buffer<U8>(0);
            ak_text_append(&mut text,utf8_bytes("#")); ak_text_unsigned(&mut text,cast<U64>(slot+1));
            let active: Bool = l.state == 3 || l.state == 4;
            let mut tint: U32 = 0xff7e98b1;
            if !active { ak_text_append(&mut text,utf8_bytes("    Free")); }
            else {
                tint = 0xff8aead6;
                if l.state == 4 { tint = 0xffffbc78; }
                if l.remaining == 0.0 { ak_text_append(&mut text,utf8_bytes("    Manual")); }
                else {
                    ak_text_append(&mut text,utf8_bytes("    "));
                    let tenth: U64 = cast<U64>(ceil(l.remaining*10.0));
                    ak_text_unsigned(&mut text,tenth/10);
                    if tenth%10 != 0 { push(&mut text,U8(46)); ak_text_unsigned(&mut text,tenth%10); }
                    ak_text_append(&mut text,utf8_bytes(" s"));
                }
                if l.state == 3 { ak_ui_button(c,ak_pool_rect(r,17+i*3),"Pause",false,true); }
                else { ak_ui_button(c,ak_pool_rect(r,17+i*3),"Resume",true,true); }
                ak_ui_button(c,ak_pool_rect(r,18+i*3),"Release",false,true);
            }
            ak_rect(&mut c.frame,box,0xff1c3043);
            ak_component_query_text(c,AkRect(box.x+8,box.y,box.w-12,box.h),&text,tint);
        }
        ak_ui_button(c,ak_pool_rect(r,14),"<",false,page != 0);
        ak_ui_button(c,ak_pool_rect(r,15),">",false,(page+1)*5 < n);
        resize(&mut b,0);
        ak_text_append(&mut b,utf8_bytes("Page   ")); ak_text_unsigned(&mut b,cast<U64>(page+1));
        ak_text_append(&mut b,utf8_bytes("   /   ")); ak_text_unsigned(&mut b,cast<U64>((n+4)/5));
        ak_component_query_text(c,AkRect(x+108,r.y+366,190,30),&b,0xffa9c3dc);
    }

    fn ak_pool_draw(c: &mut AkCanvas, app: &AkEditor, r: AkRect) -> Unit {
        let id: AkEntityId = ak_editor_pool_target(app);
        let other: Bool = ak_pool_next(app,id,false).index != 0;
        ak_ui_button(c,ak_pool_rect(r,0),"<",false,other);
        ak_ui_button(c,ak_pool_rect(r,1),">",false,other);
        if id.index == 0 {
            ak_label(c,AkRect(r.x+53,r.y+10,260,27),"Pick an object in Hierarchy",0xff9ed7ff);
            ak_label(c,AkRect(r.x+12,r.y+68,344,26),"Use the arrows to browse existing pools.",0xffb1c9df);
            return;
        }
        let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
        let mut title: Buffer<U8> = ak_text_copy(utf8_bytes("Pool   /   "));
        ak_text_append(&mut title,slice(&e.name,0,len(&e.name)));
        ak_component_query_text(c,AkRect(r.x+54,r.y+10,264,27),&title,0xff97dbff);
        if app.play.active { ak_pool_live_draw(c,app,r,e.life); }
        else { ak_pool_config_draw(c,app,r,id,e.life.profile); }
    }

    fn ak_pool_click(app: &mut AkEditor, r: AkRect, x: I32, y: I32) -> Unit {
        let id: AkEntityId = ak_editor_pool_target(&*app);
        if !app.play.active && ak_pool_allowed(&app.doc.live.scene,id) {
            for i in 0..3 {
                if !ak_rect_hit(ak_pool_field(r,i),x,y) { continue; }
                let p: AkPoolProfile = ak_editor_pool_profile(&*app,id);
                let mut v: F64 = cast<F64>(p.lifetime);
                if i == 0 { v = cast<F64>(p.capacity); }
                if i == 1 { v = cast<F64>(p.initial); }
                app.text = ak_property_decimal(v,true); app.caret = AkCaret(len(&app.text),0); app.field_ = i+266;
                return;
            }
        }
        let mut k: USize = 31;
        for i in 0..31 {
            if app.play.active && i >= 2 && i < 11 { continue; }
            if app.play.active && id.index != 0 && (i == 11 || i == 12) &&
                app.doc.live.scene.world.entities[cast<USize>(id.index)-1].life.profile.capacity != 0 { continue; }
            if !app.play.active && i > 12 { break; }
            if ak_rect_hit(ak_pool_rect(r,i),x,y) { k = i; break; }
        }
        if k < 2 {
            let next: AkEntityId = ak_pool_next(&*app,id,k == 0);
            if next.index != 0 { ak_editor_select(app,next); app.pools.page = 0; app.pools.target = zero<AkEntityId>(); }
            return;
        }
        if id.index == 0 || k == 31 { return; }
        let l: AkLifetime = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].life;
        if app.play.active {
            if l.profile.capacity == 0 {
                if k == 12 { ak_editor_pool_control(app,id,354); }
                if k == 11 && l.state == 4 { ak_editor_pool_control(app,id,352); }
                if k == 11 && l.state == 0 { ak_editor_pool_control(app,id,353); }
                return;
            }
            let page: USize = ak_pool_page(l.profile,app.pools.page);
            if k == 13 { ak_editor_pool_spawn(app,id,zero<AkVec3>()); }
            if k == 15 && (page+1)*5 < cast<USize>(l.profile.capacity) { app.pools.page = page+1; }
            if k == 14 && page != 0 { app.pools.page = page-1; }
            if k < 16 { return; }
            let slot: USize = page*5+(k-16)/3;
            if slot >= cast<USize>(l.profile.capacity) { return; }
            let at: USize = l.first+slot;
            let item: AkEntityId = ak_pool_id(&app.doc.live.scene.world,at);
            let state: U32 = app.doc.live.scene.world.entities[at].life.state;
            if state != 3 && state != 4 { return; }
            if (k-16)%3 == 0 { ak_editor_select(app,item); }
            if (k-16)%3 == 1 && state == 4 { ak_editor_pool_control(app,item,352); }
            if (k-16)%3 == 1 && state == 3 { ak_editor_pool_control(app,item,353); }
            if (k-16)%3 == 2 { ak_editor_pool_control(app,item,355); }
            return;
        }
        if !ak_pool_allowed(&app.doc.live.scene,id) { return; }
        let mut p: AkPoolProfile = ak_editor_pool_profile(&*app,id);
        if k == 11 { ak_editor_pool_set(app,id,p); return; }
        if k == 12 {
            if l.profile.capacity != 0 { ak_editor_pool_set(app,id,zero<AkPoolProfile>()); }
            return;
        }
        if k < 5 { p = ak_pool_preset(k); }
        if k == 5 && p.capacity > 1 { p.capacity = p.capacity-1; }
        if k == 6 && p.capacity < 1024 { p.capacity = p.capacity+1; }
        if k == 7 && p.initial > 0 { p.initial = p.initial-1; }
        if k == 8 && p.initial < p.capacity { p.initial = p.initial+1; }
        if k == 9 { p.lifetime = p.lifetime-0.5; }
        if k == 10 { p.lifetime = p.lifetime+0.5; }
        if p.initial > p.capacity { p.initial = p.capacity; }
        if p.lifetime < 0.0 { p.lifetime = 0.0; }
        if p.lifetime > 86400.0 { p.lifetime = 86400.0; }
        app.pools.target = id; app.pools.draft = p; app.pools.revision = app.doc.live.revision;
    }
}
