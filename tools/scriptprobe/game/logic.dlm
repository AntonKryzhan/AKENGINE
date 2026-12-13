module game.logic
import ak.script_api

native {
    fn Motor_start(c: &mut AkScriptContext) -> Unit {
        c.state[0] = 10.0;
        ak_timer(c,0,2,2,33,5.0);
    }

    fn Motor_fixed(c: &mut AkScriptContext) -> Unit {
        c.state[0] = c.state[0]+1.0;
        let speed: F32 = cast<F32>(c.params[0])*c.dt;
        ak_move(c,AkVec3(speed,0.0,0.0));
        let sample: F64 = c.state[0]; ak_trace(c,1,sample);
        if c.tick == 0 {
            let channel: U32 = c.channel;
            ak_broadcast(c,channel,22,3.0);
        }
        if c.params[7] == 1.0 { ak_fail(c,73); }
        if c.params[7] == 2.0 { ak_scale(c,zero<AkVec3>()); }
        if c.params[7] == 3.0 { let bad: F64 = c.state[cast<USize>(c.tick+16)]; ak_trace(c,9,bad); }
        if c.pressed == 8 && c.held == 24 { c.state[6] = c.state[6]+1.0; }
    }

    fn Motor_reload(c: &mut AkScriptContext) -> Unit { c.state[1] = c.state[1]+1.0; }

    fn Motor_event(c: &mut AkScriptContext) -> Unit {
        if c.event.kind == 2 && c.event.code == 33 { c.state[2] = c.state[2]+c.event.value; }
        if c.event.kind == 1 && c.event.code == 23 { c.state[3] = c.state[3]+c.event.value; }
    }

    fn Motor_stop(c: &mut AkScriptContext) -> Unit { c.state[5] = c.state[5]+1.0; }

    fn Watch_event(c: &mut AkScriptContext) -> Unit {
        if c.event.kind == 1 && c.event.code == 22 {
            c.state[0] = c.state[0]+c.event.value;
            ak_move(c,AkVec3(0.0,1.0,0.0));
            let peer: AkScriptRef = c.event.source;
            if peer.index != 0 { ak_send(c,peer,0,23,7.0); }
        }
        if c.event.kind == 4 && c.event.code == 0 && c.event.peer.index != 0 {
            ak_move(c,AkVec3(0.0,0.0,2.0));
        }
    }

    fn Hud_event(c: &mut AkScriptContext) -> Unit {
        if c.event.kind == 9 {
            let agent: AkScriptRef = c.event.source;
            let banner: AkScriptRef = c.target;
            if c.event.code == 91 && c.event.value == 0.0 {
                ak_ai_set(c,agent,3,7.0);
                ak_ai_target(c,agent,banner);
            } else if c.event.code == 91 && c.event.value == 7.0 && c.event.peer.index == banner.index {
                ak_ui_set_text(c,banner,utf8_bytes("AI ready"));
                ak_ai_enable(c,agent,false);
            }
            return;
        }
        if c.event.kind == 8 && c.event.code == 81 {
            let sound: AkScriptRef = c.event.source;
            let text: AkScriptRef = c.target;
            ak_ui_set_text(c,text,utf8_bytes("Cue"));
            ak_audio_gain(c,sound,0.5);
            ak_audio_play(c,sound);
            ak_mixer_gain(c,2,0.5);
            return;
        }
        if c.event.kind != 5 || c.event.code != 47 { return; }
        let label: AkScriptRef = c.target;
        let button: AkScriptRef = c.event.source;
        ak_ui_set_text(c,label,utf8_bytes("Игра запущена"));
        ak_ui_set_enabled(c,button,false);
        ak_ui_set_value(c,button,0.75);
        ak_trace(c,47,1.0);
    }

    fn Watch_after(c: &mut AkScriptContext) -> Unit {
        let sample: F64 = c.state[0]; ak_trace(c,2,sample);
    }
}
