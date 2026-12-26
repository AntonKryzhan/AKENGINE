module game.logic
import ak.script_api

native {
    fn Drifter_fixed(c: &mut AkScriptContext) -> Unit {
        let phase: F64 = c.elapsed*1.7+c.params[0];
        let offset: F64 = sin(phase)*0.39;
        let motion: AkVec3 = AkVec3(0.0,0.0,cast<F32>(offset-c.state[0]));
        ak_move(c,motion);
        c.state[0] = offset;
    }

    fn sounder_near(item: AkObjectInfo, radius: F32) -> Bool {
        let p: AkVec3 = item.position;
        return item.valid && p.x*p.x+p.z*p.z <= radius*radius;
    }

    fn sounder_steer(c: &mut AkScriptContext) -> Unit {
        let mut x: F32 = 0.0; let mut z: F32 = 0.0;
        if ak_action_held(&*c,17) { z = z+1.0; }
        if ak_action_held(&*c,18) { z = z-1.0; }
        if ak_action_held(&*c,19) { x = x-1.0; }
        if ak_action_held(&*c,20) { x = x+1.0; }
        let mut step: F32 = 3.75*c.dt;
        if x != 0.0 && z != 0.0 { step = step*0.70710678; }
        let mut px: F32 = c.position.x+x*step; let mut pz: F32 = c.position.z+z*step;
        if px < -7.65 { px = -7.65; }
        if px > 7.65 { px = 7.65; }
        if pz < -3.2 { pz = -3.2; }
        if pz > 3.2 { pz = 3.2; }
        let motion: AkVec3 = AkVec3(px-c.position.x,0.0,pz-c.position.z);
        ak_move(c,motion);
        let spin: AkVec3 = AkVec3(0.0,(-z*16.0-c.rotation.y)*0.16,0.0);
        ak_rotate(c,spin);
    }

    fn sounder_alert(c: &mut AkScriptContext, world: &AkScriptWorld) -> Bool {
        if c.state[2] > 0.0 { c.state[2] = c.state[2]-cast<F64>(c.dt); return false; }
        let mut cursor: USize = 0;
        while true {
            let mine: AkObjectInfo = ak_world_find(world,utf8_bytes("Drifter"),cursor);
            if !mine.valid { break; }
            cursor = mine.next;
            if !sounder_near(mine,0.82) { continue; }
            c.state[1] = c.state[1]+1.0; c.state[2] = 1.4;
            let impact: AkObjectInfo = ak_world_find(world,utf8_bytes("Impact"),0);
            ak_audio_once(c,impact.entity);
            let hull: AkObjectInfo = ak_world_find(world,utf8_bytes("Hull"),0);
            if c.state[1] >= 3.0 { ak_ui_set_text(c,hull.entity,utf8_bytes("HULL   /   0")); ak_finish_game(c,false); return true; }
            if c.state[1] == 1.0 { ak_ui_set_text(c,hull.entity,utf8_bytes("HULL   /   2")); }
            else { ak_ui_set_text(c,hull.entity,utf8_bytes("HULL   /   1")); }
            let motion: AkVec3 = AkVec3(cast<F32>(c.state[3])-c.position.x,0.0,cast<F32>(c.state[4])-c.position.z);
            ak_move(c,motion);
            return true;
        }
        return false;
    }

    fn sounder_message(c: &mut AkScriptContext, world: &AkScriptWorld, index: USize) -> Unit {
        if c.state[6] == cast<F64>(index+1) { return; }
        let label: AkObjectInfo = ak_world_find(world,utf8_bytes("Course"),0);
        let text: Array<Utf8,8> = array<Array<Utf8,8>>("0 / 3    FIND RELAY 01","1 / 3    FIND RELAY 02",
            "2 / 3    FIND RELAY 03","3 / 3    GO TO LOCK","F    LINK RELAY","F    ENTER LOCK",
            "IMPACT   /   2 LIVES LEFT","IMPACT   /   LAST LIFE");
        ak_ui_set_text(c,label.entity,utf8_bytes(text[index]));
        c.state[6] = cast<F64>(index+1);
    }

    // Persistent state holds the linked relays, hull damage, grace period, last safe
    // position, initialization flag and HUD message. Scene references are resolved per tick.
    fn Pilot_fixed(c: &mut AkScriptContext, world: &AkScriptWorld) -> Unit {
        if c.state[5] == 0.0 {
            c.state[3] = cast<F64>(c.position.x); c.state[4] = cast<F64>(c.position.z);
            c.state[5] = 1.0;
            if c.params[0] > 0.0 { ak_save_slot(c,0); }
        }
        if sounder_alert(c,world) { return; }
        let stage: USize = cast<USize>(c.state[0]);
        let names: Array<Utf8,4> = array<Array<Utf8,4>>("Relay 01","Relay 02","Relay 03","Lock");
        let target: AkObjectInfo = ak_world_find(world,utf8_bytes(names[stage]),0);
        if !target.valid { ak_fail(c,401); return; }
        let near: Bool = sounder_near(target,0.9);
        let link: Bool = ak_action_pressed(&*c,31) || ak_action_pressed(&*c,30);
        if near && link {
            if stage == 3 {
                if c.params[0] > 0.0 { ak_finish_game(c,true); }
                else { ak_load_level(c,utf8_bytes("Scenes/Furnace.akscene")); }
                return;
            }
            c.state[0] = c.state[0]+1.0;
            c.state[3] = cast<F64>(c.position.x); c.state[4] = cast<F64>(c.position.z);
            ak_set_active(c,target.entity,false);
            if stage == 2 {
                let seal: AkObjectInfo = ak_world_find(world,utf8_bytes("Seal"),0);
                ak_audio_once(c,seal.entity);
            } else {
                let self_id: AkScriptRef = c.entity;
                ak_audio_once(c,self_id);
            }
            sounder_message(c,world,stage+1);
            ak_save_slot(c,0);
            return;
        }
        if c.state[2] > 0.0 {
            let alert: USize = 5+cast<USize>(c.state[1]);
            sounder_message(c,world,alert);
        }
        else if near && stage == 3 { sounder_message(c,world,5); }
        else if near { sounder_message(c,world,4); }
        else { sounder_message(c,world,stage); }
        sounder_steer(c);
    }
}
