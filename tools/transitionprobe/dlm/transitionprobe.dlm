module ak.transitionprobe
import ak.editor.interaction
import ak.frame_wait
native {
    fn pump(windows: &Buffer<Window>) -> Bool {
        if len(&*windows) == 0 { return true; }
        for i in 0..32 {
            let event: Array<U64,4> = window_poll(&(*windows)[0],0);
            if event[0] == 1 { return false; }
            if event[0] == 0 { break; }
        }
        return true;
    }

    fn setup(target: &mut AkViewport, windows: &Buffer<Window>, vk: Bool) -> Unit {
        target.mode = 3;
        if !vk { return; }
        target.mode = 2;
        if len(&*windows) != 0 {
            unsafe { ak_view_attach(target,window_surface(&(*windows)[0])); }
        } else { ak_view_attach(target,array<Array<USize,5>>(3,0,0,1400,800)); }
    }

    fn probe_retire(target: &mut AkViewport, app: &mut AkEditor, windows: &Buffer<Window>) -> Bool {
        let start: U64 = os_monotonic_ns();
        let mut timeout: U64 = 10000000000;
        if target.gpu.presents == 0 { timeout = 120000000000; }
        while os_monotonic_ns()-start < timeout {
            if !pump(windows) { return false; }
            let status: AkVkStatus = ak_view_ready(target,&mut app.perf);
            if status.result == 0 { return true; }
            if status.result != 1 && status.result != 2 { ak_view_failed(target,status); return false; }
            if !ak_screen_wait(&target.gpu) { return false; }
        }
        return false;
    }

    fn frame(a: &mut AkEditor, v: &mut AkViewport, c: &mut AkCanvas, r: AkWorkspace, windows: &Buffer<Window>) -> Bool {
        if !pump(windows) { return false; }
        if !ak_studio_draw(c,v,a,r) { return false; }
        if v.mode == 3 { return true; }
        let code: I32 = ak_view_present(v,a,&c.frame).result;
        return (code == 0 || code == 1000001003) && probe_retire(v,a,windows);
    }

    fn run(which: USize, vk: Bool, windows: &Buffer<Window>) -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        a.doc.root = ak_text_copy(utf8_bytes("incoming"));
        a.doc.path = ak_text_copy(utf8_bytes("Test.akscene"));
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true; a.workers = 4;
        if !ak_edit_new(&mut a.doc,which == 2) { return 1; }
        if which == 1 {
            if !ak_browser_use(&mut a.doc,utf8_bytes("skin.fbx"),zero<AkWorldPosition>(),0) ||
                !ak_edit_property(&mut a.doc,77,utf8_bytes("loop")) { return 2; }
        }
        if which == 2 {
            if !ak_browser_use(&mut a.doc,utf8_bytes("check.png"),zero<AkWorldPosition>(),0) { return 3; }
            a.media.lane = 5; a.media.curve = 1;
            ak_track_press(&mut a,3);
            if !ak_media_key(&mut a.doc,&mut a.media,AkSequenceKey(5,48000,1,0.0),false) { return 4; }
        }
        let original: U64 = a.doc.live.revision;
        let r: AkWorkspace = ak_workspace(1400,800);
        let mut c: AkCanvas = ak_canvas_new();
        let mut v: AkViewport = zero<AkViewport>();
        setup(&mut v,windows,vk);
        if !ak_frame_resize(&mut c.frame,1400,800) { return 5; }
        ak_prof_open(&mut a.perf,0);
        ak_editor_event("Probe case",cast<I32>(which));
        if !frame(&mut a,&mut v,&mut c,r,windows) { return 6; }
        for cycle in 0..2 {
            ak_editor_event("Before play",cast<I32>(cycle));
            if !ak_editor_play_control(&mut a,0) || !a.play.active { return 7; }
            ak_editor_event("Before play frame",0);
            let next: U64 = a.play.previous+20000000; ak_editor_play_frame(&mut a,next);
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 8; }
            for tick in 0..32 {
                if a.play.ticks >= 30 { break; }
                let due: U64 = ak_frame_tick_deadline(a.play.previous,a.play.timing,a.play.flow.rate);
                if due <= a.play.previous { return 9; }
                ak_editor_play_frame(&mut a,due);
                if !a.play.active || a.play.invalid { return 9; }
            }
            if a.play.ticks != 30 { return 9; }
            if which == 2 && abs(a.doc.live.scene.world.entities[cast<USize>(a.doc.live.selected.index)-1].sprite.opacity-0.5)>0.03 { return 10; }
            if which == 1 {
                let mesh: USize = ak_edit_mesh(&a.doc,cast<USize>(a.doc.live.selected.index)-1);
                if mesh == 0 { return 11; }
                let p: AkPose = ak_pose_sample(&a.doc.library.meshes[mesh].rig,a.doc.live.scene.world.entities[cast<USize>(a.doc.live.selected.index)-1].playback,a.doc.library.canvas_time);
                let sk: AkMesh = ak_mesh_deform(&a.doc.library.meshes[mesh],&p);
                if abs(sk.vertices[0].position.x-1.0)>0.06 { return 12; }
            }
            ak_editor_event("Before stop",cast<I32>(a.play.ticks));
            if !ak_editor_play_control(&mut a,2) || a.play.active || a.doc.live.revision != original { return 13; }
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 14; }
        }
        if which != 0 { return 0; }
        v.background = true;
        for i in 0..4 {
            if !ak_tex_begin(&mut a.tex) { return 15; }
            ak_tex_library_open(&mut a.tex);
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 16; }
            let shelf: AkTexShelf = ak_tex_shelf(&a.tex,r.viewport);
            let mut choice: USize = i+1;
            if i == 1 { choice = 5; }
            let card: AkRect = ak_tex_card(shelf,cast<I32>(choice));
            ak_tex_browser_pointer(&mut a,r.viewport,card.x+8,card.y+8,2,1);
            if a.tex.tab != 2 || a.tex.browser.focus != cast<USize>(shelf.first*shelf.cols)+choice { return 17; }
            if i == 0 {
                ak_tex_library_leave(&mut a.tex); a.tex.open = false;
                if !frame(&mut a,&mut v,&mut c,r,windows) { return 18; }
                continue;
            }
            let t0: U64 = os_monotonic_ns();
            while a.tex.browser.state == 1 {
                ak_tex_bank_poll(&mut v.tex_assets,&mut a.tex);
                if !pump(windows) || os_monotonic_ns()-t0 > 90000000000 { return 19; }
            }
            if a.tex.browser.state != 2 || !ak_tex_has_tile(&a.tex,ak_tex_choice(&a.tex)-1) { return 20; }
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 21; }
            while len(&v.tex_jobs)!=0 {
                ak_tex_poll(&mut v.tex_jobs,&mut a.tex);
                if !pump(windows) || os_monotonic_ns()-t0 > 90000000000 { return 22; }
            }
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 23; }
            if vk && len(&a.tex.browser.material.albedo.levels)==0 { return 24; }
            if i == 1 {
                if len(&a.tex.entries) != 530 || ak_tex_choice(&a.tex) != 6 { return 26; }
                let entry: AkTexEntry = a.tex.entries[5];
                if !ak_text_equal(slice(&a.tex.catalog,entry.start,entry.name),utf8_bytes("Sooted_Factory_Brick")) { return 27; }
                for j in 0..530 { if !ak_tex_has_tile(&a.tex,j) { return 28; } }
                let open_: AkRect = ak_tex_shelf(&a.tex,r.viewport).open;
                if !ak_tex_browser_pointer(&mut a,r.viewport,open_.x+4,open_.y+4,2,1) ||
                    !a.tex.board || a.tex.tab != 0 || a.tex.index != 6 || len(&a.tex.graph.nodes) != 23 { return 29; }
                if !frame(&mut a,&mut v,&mut c,r,windows) { return 30; }
                while len(&v.tex_jobs)!=0 {
                    ak_tex_poll(&mut v.tex_jobs,&mut a.tex);
                    if !pump(windows) || os_monotonic_ns()-t0 > 180000000000 { return 31; }
                }
                if vk && len(&a.tex.thumbs) != 23*48*48 { return 32; }
                // Present completed thumbnails before switching back to the shelf.
                for j in 0..3 {
                    if !frame(&mut a,&mut v,&mut c,r,windows) || !a.tex.board { return 38; }
                }
                if !frame(&mut a,&mut v,&mut c,r,windows) { return 33; }
                let plan: AkTexPlan = ak_tex_plan(&a.tex.graph,0,0);
                let mut packet: Buffer<U32> = ak_tex_packet(&a.tex,&plan,256);
                let mut copy: AkTexGen = zero<AkTexGen>();
                if !ak_tex_packet_read(&mut copy,&packet) || copy.board || len(&copy.graph.nodes)!=23 { return 34; }
                if vk && (!ak_tex_render(&mut copy,256) || len(&copy.image)!=65536) { return 35; }
                if vk {
                    for j in 0..65536 { if copy.image[j] != a.tex.browser.material.albedo.pixels[j] { return 36; } }
                }
                packet[0] = 257;
                let mut bad: AkTexGen = zero<AkTexGen>();
                if ak_tex_packet_read(&mut bad,&packet) { return 37; }
                if vk { os_console(utf8_bytes("Library 530/530, Sooted Factory Brick, Open graph 23 nodes, 23 thumbnails and albedo pixels passed\n"),false); }
                else { os_console(utf8_bytes("CPU check: 530 cached tiles and 23 graph nodes. GPU previews not tested.\n"),false); }
            } else { ak_tex_library_leave(&mut a.tex); }
            a.tex.open = false;
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 25; }
        }
        return 0;
    }
    fn walk(vk: Bool, windows: &Buffer<Window>) -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        a.doc.root = ak_text_copy(utf8_bytes("incoming"));
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true; a.workers = 4;
        if !ak_edit_new(&mut a.doc,false) || !ak_land_create(&mut a.doc,zero<AkWorldPosition>(),16.0,32,0.0,17) { return 40; }
        let root: USize = cast<USize>(a.doc.live.selected.index)-1;
        let r: AkWorkspace = ak_workspace(1400,800);
        let vp: AkRect = r.viewport;
        a.land.open = true;
        ak_land_preset(&a.doc,&mut a.terrain);
        a.terrain.page = 1;
        let cell: AkRect = ak_paint_header(vp,2);
        let old: U64 = a.doc.live.revision;
        for i in 1..5 {
            if !ak_paint_press(&mut a,vp,cell.x+9,cell.y+9) || a.doc.live.revision != old || a.terrain.layer != i ||
                a.terrain.paint_tab != 1 || (a.terrain.paint_pending&(USize(1)<<i)) == 0 ||
                len(&a.doc.live.scene.world.entities[root].terrain.layers) != 0 { return 41; }
        }
        let inspector: AkRect = ak_paint_box(ak_paint_panel(&a.terrain,vp),6,1,3);
        if !ak_paint_press(&mut a,vp,inspector.x+4,inspector.y+4) || a.doc.live.revision == old ||
            (a.terrain.paint_pending&16) != 0 || len(&a.doc.live.scene.world.entities[root].terrain.layers) != 1 { return 42; }
        {
            let layer: &AkLandLayer = &a.doc.live.scene.world.entities[root].terrain.layers[0];
            if layer.channel != 4 || layer.repeats != 4 || len(&layer.pixels) != 16384 || len(&layer.pbr) != 49152 { return 42; }
        }
        let material_revision: U64 = a.doc.live.revision;
        let plus: AkRect = ak_paint_box(ak_paint_panel(&a.terrain,vp),5,2,3);
        if !ak_paint_press(&mut a,vp,plus.x+4,plus.y+4) || a.doc.live.revision == material_revision ||
            a.doc.live.scene.world.entities[root].terrain.layers[0].repeats != 5 { return 42; }
        if !ak_edit_history(&mut a.doc,false) || a.doc.live.revision != material_revision ||
            len(&a.doc.live.scene.world.entities[root].terrain.layers) != 1 ||
            a.doc.live.scene.world.entities[root].terrain.layers[0].repeats != 4 ||
            !ak_edit_history(&mut a.doc,false) || a.doc.live.revision != old ||
            len(&a.doc.live.scene.world.entities[root].terrain.layers) != 0 { return 43; }
        if !ak_land_scatter_asset(&mut a.doc,utf8_bytes("house.obj")) { return 44; }
        let house: U32 = a.doc.live.scene.world.entities[root].terrain.scatter;
        if house == 0 || !ak_edit_history(&mut a.doc,false) || a.doc.live.scene.world.entities[root].terrain.scatter != 0 ||
            !ak_edit_history(&mut a.doc,true) || a.doc.live.scene.world.entities[root].terrain.scatter != house { return 45; }
        if !ak_land_player(&mut a.doc,0.0,0.0) { return 46; }
        ak_land_preset(&a.doc,&mut a.terrain); a.terrain.page = 3;
        a.terrain.values[13] = 0.125;
        ak_land_default_graph(&mut a.terrain); ak_land_preview(&mut a.terrain);
        if !ak_land_click(&mut a,vp,vp.x+270,vp.y+82,1) || !a.doc.live.scene.world.entities[root].terrain.streaming { return 47; }
        a.land.open = false;
        let original: U64 = a.doc.live.revision;
        let mut c: AkCanvas = ak_canvas_new();
        let mut v: AkViewport = zero<AkViewport>();
        setup(&mut v,windows,vk);
        if !ak_frame_resize(&mut c.frame,1400,800) { return 48; }
        ak_prof_open(&mut a.perf,0);
        if !ak_editor_play_control(&mut a,0) || !ak_desk_action(&mut a,47) || !a.desk.game ||
            !frame(&mut a,&mut v,&mut c,r,windows) || !a.doc.library.ground.active { return 49; }
        let start: I32 = a.doc.library.ground.z;
        let mut last: I32 = start;
        let mut crossed: USize = 0;
        let mut support: USize = 0;
        let mut down: Array<U64,4> = array<Array<U64,4>>(10,119,0,0);
        ak_input_event(&mut a.input,&down);
        for i in 0..720 {
            let wake: U64 = ak_frame_tick_deadline(a.play.previous,a.play.timing,a.play.flow.rate);
            if wake <= a.play.previous { return 50; }
            ak_editor_play_frame(&mut a,wake+cast<U64>((i*2731)%5000000));
            if a.play.invalid || !a.play.active || a.play.paused { return 51; }
            if a.doc.live.scene.characters.stats.grounded != 0 { support = support+1; }
            if i%30 != 29 { continue; }
            if !frame(&mut a,&mut v,&mut c,r,windows) { return 52; }
            if !a.doc.library.ground.active || len(&a.doc.library.ground.tiles)!=9 { return 53; }
            let z: I32 = a.doc.library.ground.z;
            if z != last {
                crossed = crossed+1; last = z;
                ak_editor_event("FollowCamera crossed to tile Z",z);
            }
            for j in 0..9 {
                if len(&a.doc.library.ground.tiles[j].objects)==0 { return 54; }
            }
        }
        down[0] = 11; ak_input_event(&mut a.input,&down);
        ak_editor_event("Game ticks",cast<I32>(a.play.ticks));
        ak_editor_event("Grounded frames",cast<I32>(support));
        if crossed < 2 || support < 650 || a.play.ticks < 720 { return 55; }
        if !ak_editor_play_control(&mut a,2) || a.play.active || a.doc.live.revision != original { return 56; }
        os_console(utf8_bytes("Layer 5, scale, scatter OBJ, undo/redo, Infinite Game W + FollowCamera, Stop passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        if ak_tex_preview_host() { return ak_tex_preview_slave(); }
        let vk: Bool = os_arg_count()>0;
        let mut windows: Buffer<Window> = buffer<Window>(0);
        if vk && os_path_separator(U8(92)) {
            let win: Window = window_open("AK Editor | Play, TEXGEN and Infinite Game",1400,800);
            push(&mut windows,move win);
        }
        for i in 0..3 {
            let result: I32 = run((i+1)%3,vk,&windows);
            if result != 0 { return result; }
        }
        let walked: I32 = walk(vk,&windows);
        if walked != 0 { return walked; }
        os_console(utf8_bytes("Play/frame/stop x2 in 3 scenes, clip and opacity, Library x4 passed\n"),false);
        return 0;
    }
}
