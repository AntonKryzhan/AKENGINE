module ak.switchbench
import ak.editor.interaction
import std.native_os
native {
    fn main() -> I32 {
        if os_arg_count() != 1 && os_arg_count() != 2 { return 1; }
        let mut doc: AkDocument = zero<AkDocument>();
        let path: Buffer<U8> = os_arg(0);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),67108864);
        if file.status != 0 { return 1; }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&file.bytes,0,len(&file.bytes)),true);
        if loaded.status != 0 { return 2; }
        doc.live.scene = move loaded.scene;
        doc.live.revision = 1; doc.live.assets = 1; doc.next = 1;
        resize(&mut doc.history,64);
        if os_arg_count() == 2 {
            let mode: Buffer<U8> = os_arg(1);
            if !ak_text_equal(slice(&mode,0,len(&mode)),utf8_bytes("--sky")) { return 1; }
            let start: U64 = os_monotonic_ns();
            for i in 0..12 {
                if !ak_weather_edit(&mut doc,0,cast<F32>(i+10)) { return 3; }
            }
            let elapsed: U64 = os_monotonic_ns()-start;
            let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("12 Sky edits (ns): "));
            ak_text_unsigned(&mut line,elapsed);
            ak_text_append(&mut line,utf8_bytes(" total copied entities: "));
            let mut slots: USize = 0;
            for i in 0..12 {
                slots = slots+len(&doc.history[i].scene.world.entities);
                if !ak_edit_history(&mut doc,false) { return 4; }
            }
            if doc.live.revision != 1 { return 5; }
            for i in 0..12 {
                if !ak_edit_history(&mut doc,true) || doc.live.scene.world.weather.hour != cast<F32>(i+10) { return 6; }
            }
            ak_text_unsigned(&mut line,cast<U64>(slots));
            push(&mut line,U8(10));
            os_console(slice(&line,0,len(&line)),false);
            return 0;
        }
        for pass_ in 0..2 {
            let start: U64 = os_monotonic_ns();
            for i in 0..8 {
                let p: AkPost = ak_post_adjust(doc.live.scene.world.post,10,cast<F32>((i+1)%2));
                if pass_ == 0 {
                    let mut next: AkEditState = ak_edit_branch(&doc.live);
                    next.scene.world.post = p;
                    if !ak_edit_apply(&mut doc,move next,false,false) { return 3; }
                } else if !ak_edit_post_commit(&mut doc,p) { return 4; }
            }
            let elapsed: U64 = os_monotonic_ns()-start;
            let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("8 Indirect edits (ns): "));
            ak_text_unsigned(&mut line,elapsed);
            push(&mut line,U8(10));
            os_console(slice(&line,0,len(&line)),false);
            for i in 0..8 { if !ak_edit_history(&mut doc,false) { return 5; } }
            if doc.live.revision != 1 { return 6; }
            resize(&mut doc.history,0); resize(&mut doc.history,64);
            doc.cursor = 0; doc.count = 0; doc.head = 0;
        }
        return 0;
    }
}
