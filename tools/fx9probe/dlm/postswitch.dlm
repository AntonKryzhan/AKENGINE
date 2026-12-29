module ak.postswitch
import ak.editor.interaction

native {
    fn fx_history() -> I32 {
        let mut doc: AkDocument = zero<AkDocument>();
        if !ak_edit_new(&mut doc,false) { return 1; }
        doc.live.scene.world.post = ak_post_defaults();
        doc.saved = doc.live.revision;
        let camera: AkEntityId = doc.live.selected;
        if !ak_post_edit(&mut doc,10,1.0) || !ak_edit_dirty(&doc) ||
            len(&doc.history[0].scene.world.entities) != 0 || doc.cursor != 1 { return 2; }
        if !ak_edit_create(&mut doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) ||
            !ak_post_edit(&mut doc,11,0.5) || doc.cursor != 3 { return 3; }
        let cube: AkEntityId = doc.live.selected;
        if !ak_edit_history(&mut doc,false) || doc.live.scene.world.post.values[11] != 0.0 ||
            doc.live.scene.world.post.values[10] != 1.0 || len(&doc.live.scene.world.order) != 3 { return 4; }
        if !ak_edit_history(&mut doc,false) || len(&doc.live.scene.world.order) != 2 ||
            !ak_edit_history(&mut doc,false) || doc.live.selected.index != camera.index ||
            ak_edit_dirty(&doc) || doc.live.scene.world.post.values[10] != 0.0 { return 5; }
        for i in 0..3 { if !ak_edit_history(&mut doc,true) { return 6; } }
        if len(&doc.live.scene.world.order) != 3 || doc.live.selected.index != cube.index ||
            doc.live.scene.world.post.values[11] != 0.5 || !ak_edit_history(&mut doc,false) { return 7; }
        let begin: U64 = os_monotonic_ns();
        for i in 0..96 {
            if !ak_post_edit(&mut doc,10,cast<F32>(i)*0.01) || ak_edit_history(&mut doc,true) { return 8; }
        }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("96 post edits (ns): "));
        ak_text_unsigned(&mut line,os_monotonic_ns()-begin);
        push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
        for i in 0..64 { if !ak_edit_history(&mut doc,false) { return 9; } }
        if ak_edit_history(&mut doc,false) || doc.live.scene.world.post.values[10] != 0.31 ||
            len(&doc.live.scene.world.order) != 3 { return 10; }
        for i in 0..64 { if !ak_edit_history(&mut doc,true) { return 11; } }
        if ak_post_edit(&mut doc,10,-1.0) || doc.cursor != 64 || doc.live.scene.world.post.values[10] != 0.95 { return 12; }
        return 0;
    }

    fn fx_gpu() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.view.aspect = 2.0;
        app.desk.no_gizmos = true;
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,zero<AkWorldPosition>(),utf8_bytes("builtin:cube")) { return 21; }
        ak_editor_frame_scene(&mut app);
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        let mut sets: OpaqueHandle = ak_vk_null();
        let mut count: USize = 0;
        for i in 0..12 {
            let mut p: AkPost = ak_post_defaults();
            if i%6 == 1 || i%6 == 4 { p.values[13] = 0.8; }
            if i%6 == 2 || i%6 == 4 { p.values[11] = 0.65; }
            if i%6 == 3 || i%6 == 4 { p.values[8] = 1.0; p.values[10] = 1.0; }
            if i%6 == 4 { p.values[15] = 1.0; p.film[1] = 1.0; p.optics[7] = 0.1; }
            if i%6 == 5 { p.enabled = false; }
            if !ak_edit_post_commit(&mut app.doc,p) || !ak_view_render(&mut target,&app,256,128) || !target.active { return 22; }
            unsafe {
                let session: &AkViewSession = resource_get(&target.gpu.live[0]);
                let frame: &AkVkDeferredFrame = resource_get(&session.frames[0]);
                let pool: OpaqueHandle = resource_get(&frame.commands).descriptors;
                let wanted: Array<USize,6> = array<Array<USize,6>>(4,6,5,4,18,0);
                if frame.post.count != wanted[i%6] { return 23; }
                if i == 4 { sets = pool; count = len(&frame.post.passes); }
                if i > 4 && (sets != pool || count != len(&frame.post.passes)) { return 24; }
                if i%6 == 4 {
                    let order: Array<USize,18> = array<Array<USize,18>>(4,5,5,6,6,8,9,15,10,11,7,12,13,14,0,1,2,3);
                    for j in 0..18 { if frame.post.passes[frame.post.order[j]].kind != order[j] { return 25; } }
                }
            }
        }
        if target.gpu.builds > 2 { return 26; }
        os_console(utf8_bytes("12 Vulkan switches, 18 layers and stable descriptor pool passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        let status: I32 = fx_history();
        if status != 0 || os_arg_count() == 0 { return status; }
        return fx_gpu();
    }
}
