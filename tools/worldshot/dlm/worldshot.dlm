module ak.worldshot
import ak.editor.interaction
import ak.frame_wait

native {
    fn worldshot_ring(a: &mut AkEditor) -> Bool {
        let cam: AkRasterCamera = ak_shot_camera(&a.doc.live.scene.world,800,450,true,a.doc.library.canvas_time);
        ak_ground_tick(&mut a.doc.library,&a.doc.live.scene.world,cam.position,true);
        if !a.doc.library.ground.active || len(&a.doc.library.ground.tiles) != 9 { return false; }
        ak_ground_support(&a.doc.library,&a.doc.live.scene.world,&mut a.doc.live.scene.characters);
        return true;
    }

    fn worldshot_case(town: Bool, scene: Utf8, bmp: Utf8) -> I32 {
        let mut a: AkEditor = zero<AkEditor>();
        a.view = ak_view_default(); a.bindings = ak_input_defaults(); a.scanned = true; a.workers = 4;
        if !ak_edit_new(&mut a.doc,false) || !ak_land_create(&mut a.doc,zero<AkWorldPosition>(),32.0,32,0.0,17) { return 1; }
        ak_land_preset(&a.doc,&mut a.terrain);
        ak_recipe_world(&mut a.terrain,town);
        let mut start: F32 = 0.0;
        if town {
            let c: AkDistrict = ak_district(&a.terrain.nodes,a.terrain.selected,17);
            start = c.dx;
        } else {
            let out: USize = a.terrain.selected;
            if !ak_recipe_species(&mut a.terrain,0) { return 2; }
            let tree: USize = a.terrain.tree_id;
            if !ak_land_link(&mut a.terrain,tree,out,1) { return 3; }
            // Leave an open walking path along the central meridian.
            let pin: USize = ak_recipe_node(&mut a.terrain,93,0,0,0.0,-300.0,0,8);
            let end: USize = ak_recipe_node(&mut a.terrain,93,0,0,0.0,300.0,1,8);
            let line: USize = ak_recipe_node(&mut a.terrain,117,pin,end,4.5,0.75,2,8);
            ak_recipe_node(&mut a.terrain,84,line,0,3.0,0.4,3,8);
        }
        a.terrain.nodes[1].amount = 1.25;
        ak_land_preview(&mut a.terrain);
        if !ak_land_bake(&mut a.doc,&a.terrain,false,false) || !ak_land_player(&mut a.doc,start,0.0) { return 4; }
        if ak_scene_save(&a.doc.live.scene,utf8_bytes(scene)) != 0 { return 5; }
        let loaded: AkSceneLoad = ak_scene_load(utf8_bytes(scene));
        if loaded.status != 0 { return 6; }
        let revision: U64 = a.doc.live.revision;
        if !ak_editor_play_control(&mut a,0) || !ak_desk_action(&mut a,47) || !a.desk.game || !worldshot_ring(&mut a) { return 7; }
        let first: I32 = a.doc.library.ground.z;
        let mut down: Array<U64,4> = array<Array<U64,4>>(10,119,0,0);
        ak_input_event(&mut a.input,&down);
        let mut support: USize = 0;
        for i in 0..960 {
            let wake: U64 = ak_frame_tick_deadline(a.play.previous,a.play.timing,a.play.flow.rate);
            if wake <= a.play.previous { return 8; }
            ak_editor_play_frame(&mut a,wake+cast<U64>((i*2731)%5000000));
            if a.play.invalid || !a.play.active || a.play.paused || !worldshot_ring(&mut a) { return 9; }
            if a.doc.live.scene.characters.stats.grounded > 0 { support = support+1; }
            if i == 32 {
                let mut image: AkFrameBuffer = zero<AkFrameBuffer>();
                if !ak_frame_resize(&mut image,800,450) { return 10; }
                let cam: AkRasterCamera = ak_shot_camera(&a.doc.live.scene.world,800,450,true,a.doc.library.canvas_time);
                let status: AkVkStatus = ak_vk_render_deferred(&mut image,&a.doc.live.scene.world,cam,&a.doc.library,false);
                if status.result != 0 || ak_raster_save(&image,utf8_bytes(bmp)) != 0 { return 11; }
            }
        }
        down[0] = 11; ak_input_event(&mut a.input,&down);
        let delta: I32 = a.doc.library.ground.z-first;
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(scene));
        ak_text_append(&mut line,utf8_bytes("  W: 960 steps, delta tiles Z"));
        ak_scene_emit_signed(&mut line,cast<I64>(delta));
        ak_text_append(&mut line,utf8_bytes("  grounded "));
        ak_text_unsigned(&mut line,cast<U64>(support)); push(&mut line,U8(10));
        os_console(slice(&line,0,len(&line)),false);
        if delta < 1 || support < 700 { return 12; }
        if !ak_editor_play_control(&mut a,2) || a.play.active || a.doc.live.revision != revision { return 13; }
        return 0;
    }

    fn main() -> I32 {
        let t: I32 = worldshot_case(true,"Town.akscene","TownGame.bmp");
        if t != 0 { return t; }
        let f: I32 = worldshot_case(false,"OakTrail.akscene","TrailGame.bmp");
        if f != 0 { return 20+f; }
        os_console(utf8_bytes("Play, follow camera, world streaming, Vulkan, Stop passed\n"),false);
        return 0;
    }
}
