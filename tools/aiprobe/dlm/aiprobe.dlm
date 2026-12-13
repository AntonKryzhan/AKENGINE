module ak.aiprobe
import ak.editor.studio

native {
    fn ai_line(app: &mut AkEditor, text: Utf8) -> Bool {
        let line: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        return ak_editor_line(app,&line);
    }
    fn ai_plane(scene: &mut AkScene, source: AkNavSource, point: AkVec3, angle: F32) -> Unit {
        let id: AkEntityId = ak_ecs_create(&mut scene.world,buffer<U8>(0));
        let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
        ak_ecs_set_transform(e,AkEulerTransform(point,AkVec3(angle,0.0,0.0),AkVec3(1.0,1.0,1.0)));
        e.surface_nav = source;
    }
    fn probe_nav() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut m: AkNavMesh = zero<AkNavMesh>();
        let mut q: AkSearch = zero<AkSearch>(); let mut path: AkRoute = zero<AkRoute>();
        let a: AkVec3 = AkVec3(-8.0,0.0,0.0); let b: AkVec3 = AkVec3(8.0,0.0,0.0);
        let floor_: AkNavSource = AkNavSource(1,20.0,12.0,1.0,1.0);
        if !ak_nav_bake(&mut m,&scene) || ak_nav_path(&m,&mut q,a,b,&mut path) || path.status != 2 { return 1; }
        ai_plane(&mut scene,floor_,zero<AkVec3>(),0.0);
        if !ak_nav_bake(&mut m,&scene) || len(&m.polys) != 1 || !ak_nav_path(&m,&mut q,a,b,&mut path) ||
            len(&path.points) != 2 || abs(path.length-16.0) > 0.0001 { return 2; }
        if ak_nav_path(&m,&mut q,b,AkVec3(15.0,0.0,0.0),&mut path) || path.status != 3 || len(&path.points) != 0 { return 3; }
        ai_plane(&mut scene,AkNavSource(2,2.0,6.0,3.0,1.0),zero<AkVec3>(),0.0);
        if !ak_nav_bake(&mut m,&scene) || m.regions != 1 || len(&m.polys) >= m.walked ||
            !ak_nav_path(&m,&mut q,a,b,&mut path) || len(&path.points) != 4 || path.length < 17.0 || abs(path.points[1].z) < 3.3 { return 4; }
        let length: F32 = path.length;
        if !ak_nav_path(&m,&mut q,b,a,&mut path) || abs(path.length-length) > 0.001 || path.expanded > len(&m.polys) { return 5; }
        scene.world.entities[1].surface_nav.depth = 14.0;
        if !ak_nav_bake(&mut m,&scene) || m.regions != 2 || ak_nav_path(&m,&mut q,a,b,&mut path) || path.status != 4 || path.expanded != 0 { return 6; }
        scene.world.entities[1].surface_nav = AkNavSource(3,5.0,5.0,2.0,60.0);
        if !ak_nav_bake(&mut m,&scene) || !ak_nav_path(&m,&mut q,a,b,&mut path) || len(&path.points) <= 2 { return 7; }
        scene.world.entities[1].surface_nav = AkNavSource(2,2.0,10.5,2.0,1.0);
        if !ak_nav_bake(&mut m,&scene) || m.regions != 2 { return 8; }
        scene.world.navigation = AkNavProfile(0.25,0.0,1.8,0.35,45.0,1.5);
        if !ak_nav_bake(&mut m,&scene) || m.regions != 1 { return 9; }
        let count: USize = m.walked;
        scene.world.entities[0].surface_nav.width = 65536.0;
        scene.world.entities[0].surface_nav.depth = 65536.0;
        if ak_nav_bake(&mut m,&scene) || count != m.walked || !ak_nav_path(&m,&mut q,a,b,&mut path) { return 10; }
        scene = zero<AkScene>();
        ai_plane(&mut scene,floor_,zero<AkVec3>(),0.0);
        ai_plane(&mut scene,floor_,AkVec3(0.0,4.0,0.0),0.0);
        if !ak_nav_bake(&mut m,&scene) || m.regions != 2 || ak_nav_path(&m,&mut q,a,AkVec3(8.0,4.0,0.0),&mut path) || path.status != 4 { return 11; }
        ak_edit_position(&mut scene.world.entities[1],ak_world_make(0.0,1.4,0.0,1024.0));
        if !ak_nav_bake(&mut m,&scene) || m.regions != 1 || ak_nav_project(&m,a,0.1).poly != 0 { return 12; }
        scene = zero<AkScene>();
        ai_plane(&mut scene,floor_,zero<AkVec3>(),55.0);
        if !ak_nav_bake(&mut m,&scene) || m.walked != 0 { return 13; }
        scene.world.navigation = AkNavProfile(0.25,0.2,1.8,0.35,60.0,1.5);
        if !ak_nav_bake(&mut m,&scene) || m.walked == 0 || !ak_nav_path(&m,&mut q,a,b,&mut path) { return 14; }
        scene = zero<AkScene>();
        ai_plane(&mut scene,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        scene.world.entities[0].terrain = ak_terrain_generate(16,24.0,0.25,17);
        if !ak_nav_bake(&mut m,&scene) || len(&m.polys) < 2 || !ak_nav_path(&m,&mut q,a,b,&mut path) { return 15; }
        for i in 0..96 {
            let at: AkVec3 = AkVec3(12.1,0.0,cast<F32>(i)*0.25-12.0);
            let projected: AkNavHit = ak_nav_project(&m,at,0.75);
            let mut reference: AkNavHit = zero<AkNavHit>();
            for j in 0..len(&m.polys) { ak_nav_nearest(&mut reference,m.polys[j],j+1,at,0.75); }
            if (projected.poly == 0) != (i == 0) || projected.poly != reference.poly ||
                abs(projected.distance-sqrt(reference.distance)) > 0.0001 { return 16; }
        }
        scene = zero<AkScene>();
        ai_plane(&mut scene,floor_,zero<AkVec3>(),0.0);
        ai_plane(&mut scene,floor_,AkVec3(20.0,0.3,0.0),0.0);
        if !ak_nav_bake(&mut m,&scene) || !ak_nav_path(&m,&mut q,b,AkVec3(12.0,0.3,0.0),&mut path) { return 17; }
        ak_edit_position(&mut scene.world.entities[1],ak_world_make(20.0,0.4,0.0,1024.0));
        if !ak_nav_bake(&mut m,&scene) || ak_nav_path(&m,&mut q,b,AkVec3(12.0,0.4,0.0),&mut path) { return 18; }
        return 0;
    }

    fn ai_click(app: &mut AkEditor, vp: AkRect, i: USize) -> Unit {
        let r: AkRect = ak_ai_tool(vp,i); ak_ai_press(app,vp,r.x+2,r.y+2);
    }
    fn probe_graph(app: &mut AkEditor) -> I32 {
        if !ak_edit_new(&mut app.doc,false) || !ai_line(app,"view.behavior") { return 20; }
        let vp: AkRect = AkRect(12,13,920,650); let r: AkRect = ak_ai_zone(vp);
        ai_click(app,vp,0); ai_click(app,vp,2);
        if !app.ai.palette { return 21; }
        let choice: AkRect = ak_ai_palette_item(r,1);
        ak_ai_press(app,vp,choice.x+3,choice.y+3); ai_click(app,vp,4);
        if app.ai.palette || app.ai.selected != 2 || app.doc.live.scene.world.entities[0].tasks[1].kind != 2 { return 22; }
        if !ai_line(app,"bt.add 1 Wait 0.25") { return 23; }
        let a: AkRect = ak_ai_node_rect(&app.ai,r,app.doc.live.scene.world.entities[0].tasks[1],2);
        let b: AkRect = ak_ai_node_rect(&app.ai,r,app.doc.live.scene.world.entities[0].tasks[2],3);
        ak_ai_press(app,vp,a.x+a.w-4,a.y+24);
        if app.ai.link != 2 { return 24; }
        ak_ai_press(app,vp,b.x+4,b.y+12);
        if app.ai.link != 0 || app.doc.live.scene.world.entities[0].tasks[2].parent != 2 { return 25; }
        let old: F32 = app.doc.live.scene.world.entities[0].tasks[2].x;
        ak_ai_press(app,vp,b.x+5,b.y+12); ak_ai_drag(app,b.x+45,b.y+36,false);
        if app.ai.drag != 1 || app.doc.live.scene.world.entities[0].tasks[2].x != old { return 26; }
        ak_ai_drag(app,b.x+45,b.y+36,true);
        if app.doc.live.scene.world.entities[0].tasks[2].x != old+40.0 ||
            !ak_edit_history(&mut app.doc,false) || app.doc.live.scene.world.entities[0].tasks[2].x != old ||
            !ak_edit_history(&mut app.doc,true) || app.doc.live.scene.world.entities[0].tasks[2].x != old+40.0 { return 27; }
        if !ak_editor_begin_text(app,543) { return 28; }
        app.text = ak_text_copy(utf8_bytes("0.75"));
        if !ak_editor_commit_text(app) || app.doc.live.scene.world.entities[0].tasks[2].value != 0.75 { return 29; }
        if !ai_line(app,"bt.add 2 Sequence") { return 30; }
        let revision: U64 = app.doc.live.revision;
        if ai_line(app,"bt.parent 2 4") || ai_line(app,"bt.add 3 Success") || ai_line(app,"bt.remove 1") || app.doc.live.revision != revision { return 31; }
        if !ai_line(app,"bt.up 4") || app.doc.live.scene.world.entities[0].tasks[2].kind != 1 ||
            !ai_line(app,"bt.down 3") || !ai_line(app,"bt.remove 2") || len(&app.doc.live.scene.world.entities[0].tasks) != 1 { return 32; }
        ak_ai_zoom(&mut app.ai,r,r.x+20,r.y+50,true);
        if app.ai.zoom <= 1.0 || app.ai.pan_x >= 0.0 { return 33; }
        if !ai_line(app,"ai.remove") || !ai_line(app,"view.nav") { return 34; }
        ai_click(app,vp,0); ai_click(app,vp,6);
        if !app.ai.baked || len(&app.ai.mesh.polys) != 1 { return 35; }
        return 0;
    }
    fn probe_reactive() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,24.0,12.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,AkNavSource(2,2.0,5.0,4.0,1.0),AkVec3(0.0,0.0,8.0),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-8.0,0.0,0.0),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(8.0,0.0,0.0),0.0);
        let wall: AkEntityId = ak_ecs_id_at(&scene.world,1);
        let goal: AkEntityId = ak_ecs_id_at(&scene.world,3);
        {
            let e: &mut AkEntity = &mut scene.world.entities[2];
            e.agent = ak_agent_default(); e.agent.fov = 360.0; e.goal = goal;
            push(&mut e.tasks,ak_task_default(4,0));
            push(&mut e.tasks,ak_task_default(3,1));
            push(&mut e.tasks,ak_task_default(13,2));
            push(&mut e.tasks,ak_task_default(9,2));
            push(&mut e.tasks,ak_task_default(8,1));
        }
        let mut game: AkGameState = zero<AkGameState>();
        if ak_ai_open(&mut game.ai,&scene) != 0 { return 40; }
        let dt: F64 = 1.0/60.0;
        if !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.minds[0].active != 4 || game.ai.search.queries != 1 { return 41; }
        game.elapsed = 0.2;
        if !ak_game_set_position(&mut scene,wall,ak_world_make(0.0,0.0,0.0,1024.0),false) ||
            !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.builds != 2 || game.ai.minds[0].active != 5 ||
            game.ai.minds[0].moving != 0 || game.ai.minds[0].states[3].status != 0 { return 42; }
        game.elapsed = 0.4;
        if !ak_game_set_position(&mut scene,wall,ak_world_make(0.0,0.0,8.0,1024.0),false) ||
            !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.builds != 3 || game.ai.minds[0].active != 4 ||
            game.ai.search.queries != 2 { return 43; }
        if !ak_game_set_position(&mut scene,goal,ak_world_make(6.0,0.0,1.0,1024.0),false) { return 44; }
        for i in 0..18 {
            game.elapsed = game.elapsed+dt;
            if !ak_ai_frame(&mut scene,&mut game,dt) { return 45; }
        }
        if game.ai.builds != 3 || game.ai.search.queries != 3 || game.ai.minds[0].destination.z != 1.0 { return 46; }
        return 0;
    }

    fn probe_passing() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,20.0,12.0,1.0,1.0),zero<AkVec3>(),0.0);
        for i in 0..2 {
            let sign: F32 = 1.0-2.0*cast<F32>(i);
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-4.0*sign,0.0,0.0),0.0);
            let e: &mut AkEntity = &mut scene.world.entities[i+1];
            e.agent = ak_agent_default();
            let mut t: AkTask = ak_task_default(10,0);
            t.point.x = sign*8.0;
            push(&mut e.tasks,t);
        }
        let mut game: AkGameState = zero<AkGameState>();
        if ak_ai_open(&mut game.ai,&scene) != 0 { return 50; }
        for tick in 0..180 {
            game.elapsed = cast<F64>(tick)/60.0;
            if !ak_ai_frame(&mut scene,&mut game,1.0/60.0) { return 51; }
            let delta: AkVec3 = ak_geo_subtract(game.ai.minds[0].position,game.ai.minds[1].position);
            if ak_geo_length(delta) < 2.0*game.ai.mesh.profile.radius { return 52; }
        }
        if game.ai.minds[0].position.x < 3.8 || game.ai.minds[1].position.x > -3.8 ||
            game.ai.search.queries != 2 || game.ai.builds != 1 { return 53; }
        return 0;
    }
    fn main() -> I32 {
        let n: I32 = probe_nav();
        if n != 0 { return n; }
        let mut app: AkEditor = zero<AkEditor>();
        let g: I32 = probe_graph(&mut app);
        if g != 0 { return g; }
        let a: I32 = probe_reactive();
        if a != 0 { return a; }
        let crowd: I32 = probe_passing();
        if crowd != 0 { return crowd; }
        os_console(utf8_bytes("NavMesh layers, slope, clearance, A*, terrain, costs, graph gestures and undo passed\n"),false);
        return 0;
    }
}
