module ak.editbench
import ak.editor.interaction

native {
    fn bench_time(label: Utf8, start: U64) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(label));
        ak_text_unsigned(&mut line,(os_monotonic_ns()-start)/1000);
        ak_text_append(&mut line,utf8_bytes(" us\n"));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn bench_slots() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,32.0,32,12.0,17) { return 20; }
        let tile: USize = cast<USize>(app.doc.live.selected.index)-1;
        let h: F32 = app.doc.live.scene.world.entities[tile].terrain.heights[123];
        let gen: U64 = app.doc.library.generation;
        if !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 21; }
        let cube: AkEntityId = app.doc.live.selected;
        let at: USize = cast<USize>(cube.index)-1;
        if !ak_selection_action(&mut app.doc,&mut app.selection,&mut app.clipboard,94) ||
            !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:sphere")) ||
            app.doc.live.selected.index != cube.index || app.doc.library.bindings[at].mesh != 4 { return 22; }
        if !ak_selection_action(&mut app.doc,&mut app.selection,&mut app.clipboard,93) ||
            app.doc.library.bindings[cast<USize>(app.doc.live.selected.index)-1].mesh != 3 { return 23; }
        for i in 0..3 { if !ak_edit_history(&mut app.doc,false) { return 24; } }
        if ak_ecs_row(&app.doc.live.scene.world,cube) == 0 || app.doc.library.bindings[at].mesh != 3 { return 25; }
        for i in 0..3 { if !ak_edit_history(&mut app.doc,true) { return 26; } }
        if app.doc.library.bindings[at].mesh != 4 || app.doc.library.generation != gen { return 27; }
        if !ak_edit_history(&mut app.doc,false) || !ak_edit_history(&mut app.doc,false) ||
            !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cylinder")) ||
            ak_edit_history(&mut app.doc,true) || app.doc.library.bindings[at].mesh != 5 { return 28; }
        if ak_edit_create(&mut app.doc,2,origin,utf8_bytes("asset:missing-bench-asset.obj")) ||
            app.doc.live.scene.world.entities[tile].terrain.heights[123] != h { return 29; }
        if !ak_edit_delete(&mut app.doc) ||
            !ak_edit_assets(&app.doc.live.scene.world,&app.doc.root,&mut app.doc.library,&mut app.doc.error) ||
            !ak_edit_history(&mut app.doc,false) || app.doc.library.bindings[at].mesh != 5 { return 30; }
        for i in 0..36 {
            if !ak_edit_delete(&mut app.doc) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 31; }
        }
        for i in 0..64 {
            if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[tile].terrain.heights[123] != h { return 32; }
        }
        for i in 0..64 {
            if !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[tile].terrain.heights[123] != h { return 33; }
        }
        if app.doc.library.bindings[at].mesh != 3 { return 34; }
        // Play trims bindings to the authored size. Redo must restore the tail.
        if !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:sphere")) { return 35; }
        let added: AkEntityId = app.doc.live.selected;
        if !ak_edit_history(&mut app.doc,false) || !ak_play_start(&mut app.play,&mut app.doc) ||
            !ak_play_stop(&mut app.play,&mut app.doc,false) || !ak_edit_history(&mut app.doc,true) ||
            ak_ecs_row(&app.doc.live.scene.world,added) == 0 || cast<USize>(added.index) > len(&app.doc.library.bindings) ||
            app.doc.library.bindings[cast<USize>(added.index)-1].mesh != 4 { return 36; }
        os_console(utf8_bytes("Cut, slot reuse, paste, rollback, history wrap and Play/Stop redo passed\n"),false);
        return 0;
    }

    fn bench_frames() -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        app.view = ak_view_default(); app.view.aspect = 384.0/216.0;
        app.desk.no_gizmos = true; app.desk.no_grid = true;
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,zero<AkWorldPosition>(),32.0,32,0.0,17) { return 40; }
        let mut target: AkViewport = zero<AkViewport>();
        target.mode = 2;
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.values[0] = 8.0; app.terrain.values[1] = 1.0;
        app.terrain.values[5] = 64.0; app.terrain.values[6] = 90.0;
        push(&mut app.terrain.stamps,AkVec3(0.0,8.0,0.0));
        let mut base: Buffer<U32> = buffer<U32>(0);
        for i in 0..5 {
            if i == 1 && !ak_land_vegetation(&mut app.doc,&app.terrain) { return 41; }
            if i == 2 {
                app.terrain.erase = true;
                if !ak_land_vegetation(&mut app.doc,&app.terrain) { return 42; }
            }
            if i >= 3 && !ak_edit_history(&mut app.doc,i == 4) { return 43; }
            if !ak_view_render(&mut target,&app,384,216) || !target.active { return 44; }
            let mut changes: USize = 0;
            for k in 0..len(&target.frame.pixels) {
                if i == 0 { push(&mut base,target.frame.pixels[k]); }
                else if target.frame.pixels[k] != base[k] { changes = changes+1; }
            }
            if (i == 1 || i == 3) && changes == 0 { return 45; }
            if (i == 2 || i == 4) && changes != 0 { return 46; }
        }
        os_console(utf8_bytes("Vulkan paint, erase, undo and redo frames passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        if os_arg_count() != 0 { return bench_frames(); }
        let mut app: AkEditor = zero<AkEditor>();
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if os_file_size(utf8_bytes("Scenes/Island.akscene")).status == 0 {
            app.doc.path = ak_text_copy(utf8_bytes("Scenes/Island.akscene"));
            app.doc.root = ak_text_copy(utf8_bytes("Assets"));
            if !ak_document_read(&mut app.doc) {
                os_console(slice(&app.doc.error,0,len(&app.doc.error)),true);
                return 9;
            }
            for i in 0..len(&app.doc.live.scene.world.order) {
                let id: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,i);
                let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
                if e.terrain.cells > 0 && !e.terrain.streaming && e.family.grass == 0 { app.doc.live.selected = id; break; }
            }
            if !ak_land_selected(&app.doc) { return 10; }
            os_console(utf8_bytes("Island.akscene loaded\n"),false);
        } else if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,512.0,128,1.0,17) { return 1; }
        let terrain: AkEntityId = app.doc.live.selected;
        let generation: U64 = app.doc.library.generation;
        let at: USize = cast<USize>(terrain.index)-1;
        ak_land_preset(&app.doc,&mut app.terrain);
        app.terrain.values[0] = 24.0; app.terrain.values[1] = 1.0;
        app.terrain.values[5] = 256.0; app.terrain.values[6] = 90.0;
        app.terrain.trees = false;
        push(&mut app.terrain.stamps,AkVec3(0.0,24.0,0.0));
        let mut t: U64 = os_monotonic_ns();
        if !ak_land_vegetation(&mut app.doc,&app.terrain) { return 2; }
        bench_time("Paint ",t);
        let heights: USize = len(&app.doc.live.scene.world.entities[at].terrain.heights);
        if heights == 0 || len(&app.doc.history[(app.doc.head+app.doc.cursor-1)%64].scene.world.entities[at].terrain.heights) != 0 { return 11; }
        let first: U32 = app.doc.live.scene.world.entities[at].family.grass;
        let mut total: Buffer<U8> = ak_text_copy(utf8_bytes("Grass count "));
        ak_text_unsigned(&mut total,cast<U64>(first));
        push(&mut total,U8(10)); os_console(slice(&total,0,len(&total)),false);
        t = os_monotonic_ns();
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || app.doc.live.scene.world.entities[at].family.grass <= first { return 3; }
        bench_time("Repeat ",t);
        for i in 0..len(&app.doc.live.scene.world.order) {
            let k: USize = cast<USize>(app.doc.live.scene.world.order[i])-1;
            let e: &AkEntity = &app.doc.live.scene.world.entities[k];
            if e.family.detail != 1 || e.family.parent.index != terrain.index { continue; }
            let b: AkMeshBinding = app.doc.library.bindings[k];
            if b.mesh != 8 || b.material == 0 || app.doc.library.materials[b.material].diffuse.x != e.surface.color.x { return 12; }
        }
        t = os_monotonic_ns();
        if !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 4; }
        bench_time("Add cube ",t);
        let cube: AkEntityId = app.doc.live.selected;
        t = os_monotonic_ns();
        if !ak_family_delete(&mut app.doc) || ak_ecs_row(&app.doc.live.scene.world,cube) != 0 { return 5; }
        bench_time("Delete cube ",t);
        t = os_monotonic_ns();
        if !ak_edit_history(&mut app.doc,false) || ak_ecs_row(&app.doc.live.scene.world,cube) == 0 ||
            !ak_edit_history(&mut app.doc,true) || ak_ecs_row(&app.doc.live.scene.world,cube) != 0 { return 6; }
        bench_time("Undo + redo ",t);
        app.doc.live.selected = terrain;
        app.terrain.erase = true;
        t = os_monotonic_ns();
        if !ak_land_vegetation(&mut app.doc,&app.terrain) || app.doc.live.scene.world.entities[at].family.grass != 0 { return 7; }
        bench_time("Erase ",t);
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[at].family.grass <= first ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[at].family.grass != 0 { return 8; }
        if app.doc.library.generation != generation || len(&app.doc.live.scene.world.entities[at].terrain.heights) != heights ||
            ak_land_vegetation(&mut app.doc,&app.terrain) { return 13; }
        return bench_slots();
    }
}
