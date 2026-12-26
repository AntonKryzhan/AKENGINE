module ak.forestprobe
import ak.editor.interaction
import ak.residency
import ak.vk_deferred
import std.native_os

native {
    fn forest_number(text: Utf8, v: USize) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        ak_text_unsigned(&mut line,cast<U64>(v)); push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
    }

    fn forest_spacing() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s); s.page = 5;
        s.base = ak_terrain_generate(32,64.0,0.0,17);
        if !ak_forest_add(&mut s,false) || !ak_forest_add(&mut s,false) { return 1; }
        let r: AkForestSelection = ak_forest_selection(&s);
        s.nodes[r.output-1].amount = 480.0; s.nodes[r.cluster-1].detail = 0.0;
        if !ak_forest_clearing(&mut s,-32.0,3.0) { return 2; }
        let mut all: Buffer<AkVec3> = buffer<AkVec3>(0);
        for i in 0..9 {
            s.domain.x = cast<F32>(i%3)-1.0; s.domain.z = cast<F32>(i/3)-1.0;
            ak_land_preview(&mut s);
            for j in 0..len(&s.points) {
                let p: AkVec3 = ak_geo_add(s.points[j].p,ak_geo_scale(s.domain,64.0));
                if (p.x+32.0)*(p.x+32.0)+(p.z-3.0)*(p.z-3.0) < 36.0 { return 3; }
                for k in 0..len(&all) { if ak_geo_length_squared(ak_geo_subtract(p,all[k])) < 8.999 { return 4; } }
                push(&mut all,p);
            }
        }
        forest_number("Nine mixed tiles, accepted sites ",len(&all));
        if len(&all) < 1000 { return 5; }
        if !ak_forest_remove(&mut s,2) || !ak_forest_remove(&mut s,0) { return 6; }
        let one: AkForestSelection = ak_forest_selection(&s);
        if one.count != 1 || one.holes != 0 || !ak_land_history(&mut s,false) || !ak_land_history(&mut s,true) { return 7; }
        s.nodes[one.layer-1].amount = 2.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 8; }
        s.nodes[one.layer-1].amount = 0.0; s.nodes[one.band-1].amount = 1.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 9; }
        s.nodes[one.band-1].amount = 0.0; s.nodes[one.slope-1].amount = 2.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 10; }
        s.nodes[one.slope-1].amount = 0.0; s.nodes[one.output-1].detail = 0.0; ak_land_preview(&mut s);
        if len(&s.points) != 0 { return 11; }
        s.nodes[one.output-1].detail = 1.0; ak_land_preview(&mut s);
        if len(&s.points) == 0 { return 12; }
        let graph: Buffer<U8> = ak_land_encode(&s);
        let mut other: AkLandStudio = zero<AkLandStudio>();
        if !ak_land_decode(&mut other,slice(&graph,0,len(&graph))) { return 13; }
        let duplicate: AkLandNode = s.nodes[one.grid-1];
        push(&mut s.nodes,duplicate);
        let invalid: Buffer<U8> = ak_land_encode(&s);
        if len(&invalid) != 0 { return 14; }
        return 0;
    }

    fn forest_world(path: Slice<U8>, infinite: Bool) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 21; }
        let unused: AkEntityId = app.doc.live.selected;
        if !ak_land_create(&mut app.doc,origin,64.0,32,0.0,17) { return 22; }
        let root: AkEntityId = app.doc.live.selected;
        app.doc.live.selected = unused;
        if !ak_edit_delete(&mut app.doc) { return 23; }
        app.doc.live.selected = root;
        app.terrain.page = 5;
        ak_land_preset(&app.doc,&mut app.terrain);
        if infinite {
            resize(&mut app.terrain.nodes,0);
            ak_recipe_node(&mut app.terrain,1,0,0,2.0,4.0,0,0);
            ak_recipe_node(&mut app.terrain,12,1,0,2.0,3.0,1,0);
            ak_recipe_node(&mut app.terrain,81,2,0,1.0,17.0,2,0);
        }
        if !ak_forest_add(&mut app.terrain,!infinite) || !ak_forest_file(&mut app.terrain,slice(&path,at,len(path)-at)) { return 24; }
        let r: AkForestSelection = ak_forest_selection(&app.terrain);
        app.terrain.nodes[r.cluster-1].detail = 0.0;
        app.terrain.nodes[r.band-1].amount = -100.0;
        ak_land_preview(&mut app.terrain);
        let amount: USize = len(&app.terrain.points);
        if amount < 10 || !ak_land_bake(&mut app.doc,&app.terrain,false,false) { return 25; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 { return 26; }
        let restored: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        if restored.status != 0 { return 27; }
        let w: &AkWorld = &restored.scene.world;
        let mut asset: USize = 0;
        for i in 0..len(&w.entities) {
            let t: &AkTerrain = &w.entities[i].terrain;
            if t.cells == 0 { continue; }
            if !infinite { for j in 0..len(&t.heights) { if t.heights[j] != 0.0 { return 28; } } }
            for j in 0..len(&t.nodes) {
                let n: AkLandNode = t.nodes[j];
                if n.kind != 77 { continue; }
                let id: AkEntityId = AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail));
                if ak_ecs_row(w,id) == 0 || ak_ecs_visible(&w.entities[cast<USize>(id.index)-1]) { return 29; }
                asset = cast<USize>(id.index);
            }
        }
        if asset == 0 { return 30; }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
        let settings: AkProjectSettings = ak_settings_default();
        let mut state: AkResidency = ak_residency_create(w,&settings);
        let mut system: AkCharacterSystem = zero<AkCharacterSystem>();
        resize(&mut system.controllers,1);
        let mut prev: Buffer<AkVec3> = buffer<AkVec3>(0);
        for j in 0..3 {
            if !infinite && j != 0 { break; }
            let mut eye: AkWorldPosition = origin;
            if j == 1 { eye = ak_world_make(-4096.0,0.0,5120.0,1024.0); }
            ak_residency_drain(&mut state,&mut source,w,eye);
            if state.issue.status != 0 || state.waiting { return 31; }
            if !ak_ground_tick(&mut state.library,w,eye,true) || ak_ground_tick(&mut state.library,w,eye,true) { return 32; }
            let b: AkMeshBinding = state.library.bindings[asset-1];
            if b.mesh == 0 || state.library.meshes[b.mesh].canopy.key == 0 { return 33; }
            ak_ground_support(&state.library,w,&mut system);
            if len(&system.field.plants) == 0 || len(&system.field.trunks) == 0 { return 34; }
            forest_number("TreeGen instances ",len(&system.field.plants));
            forest_number("Pine instances ",len(&system.field.trunks));
            if !infinite && len(&system.field.plants)+len(&system.field.trunks) != amount { return 35; }
            if j == 2 && len(&prev) != len(&system.field.plants) { return 36; }
            for k in 0..len(&system.field.plants) {
                let p: AkVec3 = ak_world_relative(system.field.plants[k].pos,origin,1024.0);
                if j == 0 { push(&mut prev,p); }
                if j == 2 && ak_geo_length_squared(ak_geo_subtract(p,prev[k])) != 0.0 { return 37; }
            }
        }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,512,288) { return 38; }
        let mut view: AkView = ak_view_default();
        view.distance = 100.0; view.pitch = 22.0; view.aspect = 512.0/288.0;
        if ak_vk_render_deferred(&mut frame,w,ak_view_camera(view),&state.library,false).result != 0 ||
            frame.gpu_stats[0]+frame.gpu_stats[1]+frame.gpu_stats[2] == 0 { return 39; }
        return 0;
    }

    fn forest_click(app: &mut AkEditor, vp: AkRect, r: AkRect) -> Bool {
        return ak_land_click(app,vp,r.x+r.w/2,r.y+r.h/2,1);
    }

    fn forest_editor(path: Slice<U8>) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,32,1.0,17) { return 40; }
        let vp: AkRect = AkRect(0,0,720,400);
        if !forest_click(&mut app,vp,ak_land_button(vp,0)) || !forest_click(&mut app,vp,ak_land_tab(vp,5)) ||
            app.terrain.page != 5 || !forest_click(&mut app,vp,ak_forest_box(vp,4,0,1)) { return 41; }
        let a: AkForestSelection = ak_forest_selection(&app.terrain);
        if a.entries != 1 || a.count != 1 || !ak_forest_press(&mut app,vp,33,164,-1) ||
            app.terrain.nodes[a.band-1].amount != -1.0 { return 42; }
        if !forest_click(&mut app,vp,ak_forest_box(vp,1,1,4)) || !ak_land_click(&mut app,vp,166,251,1) { return 43; }
        let b: AkForestSelection = ak_forest_selection(&app.terrain);
        if b.entries != 2 || !ak_forest_asset_drop(&mut app,slice(&path,at,len(path)-at)) { return 44; }
        let d: AkForestSelection = ak_forest_selection(&app.terrain);
        if d.entries != 3 || !forest_click(&mut app,vp,ak_forest_box(vp,1,3,4)) || !ak_land_click(&mut app,vp,481,214,1) { return 45; }
        let hole: AkForestSelection = ak_forest_selection(&app.terrain);
        if hole.holes != 1 || app.terrain.nodes[hole.pin-1].amount != 0.0 { return 46; }
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,720,400) { return 47; }
        for i in 0..4 {
            if !forest_click(&mut app,vp,ak_forest_box(vp,1,i,4)) { return 48; }
            ak_land_draw(&mut canvas,&app,vp);
            if os_arg_count() == 2 {
                let files: Array<Utf8,4> = array<Array<Utf8,4>>("habitat.bmp","species.bmp","pattern.bmp","clearings.bmp");
                if ak_raster_save(&canvas.frame,utf8_bytes(files[i])) != 0 { return 49; }
            }
        }
        let count: USize = len(&app.doc.live.scene.world.order);
        if !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) || len(&app.doc.live.scene.world.order) != count+1 { return 50; }
        if !ak_edit_history(&mut app.doc,false) || len(&app.doc.live.scene.world.order) != count ||
            !ak_edit_history(&mut app.doc,true) || len(&app.doc.live.scene.world.order) != count+1 { return 51; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            len(&app.doc.library.ground.tiles) != 1 || len(&app.doc.library.ground.tiles[0].objects) == 0 { return 52; }
        let owner: AkEntityId = app.doc.live.selected;
        let before: USize = len(&app.doc.library.meshes);
        let materials: USize = len(&app.doc.library.materials);
        let textures: USize = len(&app.doc.library.textures);
        for i in 0..5 {
            app.doc.live.scene.world.weather.level = cast<F32>(i+1)*0.1;
            if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
                len(&app.doc.library.meshes) != before || len(&app.doc.library.materials) != materials ||
                len(&app.doc.library.textures) != textures { return 54; }
        }
        if !ak_family_duplicate(&mut app.doc) { return 55; }
        let copy: AkEntityId = app.doc.live.selected;
        if copy.index == owner.index { return 56; }
        let mut found: Bool = false;
        {
            let t: &AkTerrain = &app.doc.live.scene.world.entities[cast<USize>(copy.index)-1].terrain;
            for i in 0..len(&t.nodes) {
                let node: AkLandNode = t.nodes[i];
                if node.kind != 77 { continue; }
                let id: AkEntityId = AkEntityId(cast<U32>(node.amount),cast<U32>(node.detail));
                if ak_ecs_row(&app.doc.live.scene.world,id) == 0 ||
                    app.doc.live.scene.world.entities[cast<USize>(id.index)-1].family.parent.index != copy.index { return 57; }
                found = true;
            }
        }
        if !found || !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) ||
            len(&app.doc.library.ground.tiles) != 2 || len(&app.doc.library.ground.tiles[1].objects) == 0 { return 58; }
        if !ak_edit_history(&mut app.doc,false) || app.doc.live.selected.index != owner.index { return 59; }
        if !forest_click(&mut app,vp,ak_forest_box(vp,0,7,8)) || !forest_click(&mut app,vp,ak_forest_box(vp,9,3,4)) ||
            len(&app.doc.live.scene.world.order) != count { return 53; }
        return 0;
    }


    fn main() -> I32 {
        let result: I32 = forest_spacing();
        if result != 0 { return result; }
        if os_arg_count() < 1 || os_arg_count() > 2 { return 20; }
        if os_arg_count() == 2 {
            let flag: Buffer<U8> = os_arg(1);
            if !ak_edit_equal(&flag,utf8_bytes("--capture")) { return 20; }
        }
        let path: Buffer<U8> = os_arg(0);
        let ui: I32 = forest_editor(slice(&path,0,len(&path)));
        if ui != 0 { return ui; }
        let check: I32 = forest_world(slice(&path,0,len(&path)),false);
        if check != 0 { return check; }
        return forest_world(slice(&path,0,len(&path)),true);
    }
}
