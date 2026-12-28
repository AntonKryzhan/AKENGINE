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
    fn probe_sim_regions() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        scene.physics = ak_physics_default();
        ai_plane(&mut scene,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(100.0,0.0,0.0),0.0);
        for i in 0..3 { ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(12.0,0.0,0.0),0.0); }
        for i in 0..2 {
            scene.world.entities[i].region = AkRegionSource(2,1,2,4,10.0,5.0,100);
        }
        let source: AkEntityId = ak_ecs_id_at(&scene.world,1);
        let actor: AkEntityId = ak_ecs_id_at(&scene.world,2);
        let exempt: AkEntityId = ak_ecs_id_at(&scene.world,3);
        scene.world.entities[3].region = ak_region_default(4);
        scene.world.entities[4].region = ak_region_default(1);
        scene.world.entities[4].components = scene.world.entities[4].components | U32(4);
        for i in 2..4 {
            scene.world.entities[i].script.kind = 1; scene.world.entities[i].script.speed = 4.0;
            scene.world.entities[i].script.range = 1.0;
        }
        let mut body: AkPhysicsBody = zero<AkPhysicsBody>();
        body.entity = actor; body.kind = 2; body.flags = 1; body.mass = 1.0;
        body.position = ak_ecs_position(&scene.world.entities[2]); body.velocity.y = 1.0;
        if !ak_physics_add_body(&mut scene.physics,body) || !ak_tree_build(&mut scene.world) { return 60; }
        let mut game: AkGameState = ak_scripts_start(&mut scene);
        let input: AkCharacterInput = zero<AkCharacterInput>();
        if !ak_simulation_frame(&mut scene,&mut game,input,0.25) || !scene.physics.bodies[0].dormant ||
            !ak_region_awake(&scene.world,exempt) || scene.world.simulation.stats.dormant != 1 ||
            scene.world.simulation.stats.active != 1 || scene.world.simulation.stats.tests != 2 ||
            scene.world.entities[3].transform.value.rotation.y != 1.0 || scene.world.entities[2].transform.value.rotation.y != 0.0 { return 61; }
        if !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.world.simulation.stats.tests != 0 ||
            scene.physics.bodies[0].position.y != 0.0 || scene.physics.bodies[0].velocity.y != 1.0 { return 62; }
        // Wake at the inner boundary of the second source, then retain it on
        // the outer boundary even after swapping source priority.
        if !ak_game_set_position(&mut scene,source,ak_world_make(22.0,300.0,0.0,1024.0),false) ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.world.simulation.stats.woken != 1 ||
            scene.physics.bodies[0].position.y != 0.25 || scene.world.entities[2].transform.value.rotation.y != 1.0 { return 63; }
        scene.world.entities[1].region.priority = 200;
        if !ak_tree_build(&mut scene.world) || !ak_game_set_position(&mut scene,source,ak_world_make(27.0,0.0,0.0,1024.0),false) ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.physics.bodies[0].position.y != 0.5 { return 64; }
        let mut a: AkArchive = ak_archive_new("AKSAVE01",0);
        let mut media: AkMediaState = zero<AkMediaState>();
        let mut view: AkSaveView = zero<AkSaveView>();
        if !ak_sync_progress(&mut a,&mut scene,&mut game,&mut media,&mut view) { return 65; }
        let end: USize = a.at;
        resize(&mut a.bytes,end);
        scene.world.simulation = zero<AkSimRegions>();
        a.reading = true; a.at = 32;
        if !ak_sync_progress(&mut a,&mut scene,&mut game,&mut media,&mut view) || a.at != end ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.physics.bodies[0].position.y != 0.75 { return 66; }
        // Source A never acquired this actor: B exiting cannot transfer a latch.
        if !ak_game_set_position(&mut scene,source,ak_world_make(28.0,0.0,0.0,1024.0),false) ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.world.simulation.stats.suspended != 1 ||
            ak_region_awake(&scene.world,actor) || scene.physics.bodies[0].position.y != 0.75 { return 67; }
        scene.world.entities[0].region.mode = 10; scene.world.entities[1].region.mode = 10;
        if !ak_tree_build(&mut scene.world) || !ak_simulation_frame(&mut scene,&mut game,input,0.25) ||
            scene.world.simulation.stats.sources != 0 || !ak_region_awake(&scene.world,actor) ||
            scene.physics.bodies[0].position.y != 1.0 { return 68; }
        let mut legacy: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_regions(&mut legacy,&mut scene) || legacy.at != 32 { return 69; }
        return 0;
    }

    fn probe_sim_ai() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,20.0,12.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-4.0,0.0,0.0),0.0);
        scene.world.entities[0].region = AkRegionSource(2,1,2,4,2.0,1.0,1);
        scene.world.entities[1].agent = ak_agent_default();
        let mut task: AkTask = ak_task_default(10,0);
        task.point.x = 8.0;
        push(&mut scene.world.entities[1].tasks,task);
        let mut game: AkGameState = zero<AkGameState>();
        if !ak_tree_build(&mut scene.world) || ak_ai_open(&mut game.ai,&scene) != 0 { return 70; }
        let input: AkCharacterInput = zero<AkCharacterInput>();
        for i in 0..8 {
            if !ak_simulation_frame(&mut scene,&mut game,input,1.0/60.0) { return 71; }
        }
        if game.ai.search.queries != 0 || game.ai.minds[0].visits != 0 || game.ai.minds[0].time != 0.0 { return 72; }
        scene.world.entities[0].region.radius = 5.0;
        if !ak_simulation_frame(&mut scene,&mut game,input,1.0/60.0) || game.ai.search.queries != 1 ||
            scene.world.simulation.stats.woken != 1 || game.ai.minds[0].time > 0.017 { return 73; }
        return 0;
    }

    fn probe_sim_physics() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        scene.physics = ak_physics_default();
        ai_plane(&mut scene,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        scene.world.entities[0].region = AkRegionSource(2,1,2,4,10.0,1.0,100);
        let source: AkEntityId = ak_ecs_id_at(&scene.world,0);
        let input: AkCharacterInput = zero<AkCharacterInput>();
        for i in 0..5 {
            let mut x: F32 = 0.0;
            if i >= 2 { x = 20.0+cast<F32>(i); }
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(x,0.0,0.0),0.0);
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = ak_ecs_id_at(&scene.world,i+1); b.flags = 1; b.mass = 1.0;
            b.position = ak_ecs_position(&scene.world.entities[i+1]);
            if i == 0 { b.kind = 2; }
            if i >= 2 { b.kind = 1; }
            if !ak_physics_add_body(&mut scene.physics,b) { return 74; }
            if i == 4 { continue; }
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.body = i; c.flags = 1; c.radius = 0.25; c.mask = 1; c.layer = 1; c.event_mask = 1;
            if i == 0 { c.flags = 3; }
            if i >= 2 { c.kind = 3; c.half_height = 0.5; c.mask = 0; }
            if !ak_physics_add_collider(&mut scene.physics,c) { return 75; }
            if i >= 2 {
                let mut flags: U32 = 1;
                if i == 3 { flags = 3; }
                let cfg: AkCharacterConfig = AkCharacterConfig(0.01,0.0,0.0,45.0,2.0,4.0,4.0,0.0,0.0,2,0);
                if !ak_character_add(&mut scene.characters,&mut scene.physics,i,flags,cfg,AkVec3(1.0,0.0,0.0)) { return 76; }
            }
        }
        scene.world.entities[1].region = ak_region_default(1);
        scene.world.entities[5].components = scene.world.entities[5].components | U32(64);
        scene.world.entities[5].sprite.speed = 2.0;
        if !ak_tree_build(&mut scene.world) { return 77; }
        let players: Buffer<AkEntityId> = ak_simulation_players(&scene.world);
        ak_simulation_sprite_axes(&mut scene,&players,1.0,0.0,0.25);
        if !ak_simulation_tick(&mut scene,input,0.25) || !scene.physics.bodies[2].dormant ||
            scene.physics.bodies[2].position.x != 22.0 || scene.physics.bodies[3].position.x != 23.25 ||
            scene.physics.bodies[4].position.x != 24.5 || len(&scene.physics.events) != 1 || scene.physics.events[0].kind != 3 { return 78; }
        if !ak_game_set_position(&mut scene,source,ak_world_make(22.0,0.0,0.0,1024.0),false) ||
            !ak_simulation_tick(&mut scene,input,0.25) || !scene.physics.bodies[0].dormant ||
            scene.physics.bodies[1].dormant || scene.physics.bodies[2].position.x != 22.25 ||
            len(&scene.physics.events) != 0 || len(&scene.physics.cache) != 1 { return 79; }
        if !ak_game_set_position(&mut scene,source,zero<AkWorldPosition>(),false) ||
            !ak_simulation_tick(&mut scene,input,0.25) || len(&scene.physics.events) != 1 ||
            scene.physics.events[0].kind != 4 || scene.physics.events[0].age != 2 { return 80; }
        return 0;
    }

    fn probe_sim_pool() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(12.0,0.0,0.0),0.0);
        scene.world.entities[0].region = AkRegionSource(2,1,2,4,10.0,5.0,100);
        scene.world.entities[1].life.profile = AkPoolProfile(1,1,2.0);
        scene.world.entities[1].health.maximum = 100.0;
        scene.world.entities[1].health.regeneration = 4.0;
        scene.world.entities[1].weapon = ak_weapon_default(0);
        let source: AkEntityId = ak_ecs_id_at(&scene.world,0);
        let prototype: AkEntityId = ak_ecs_id_at(&scene.world,1);
        if !ak_tree_build(&mut scene.world) { return 81; }
        let mut game: AkGameState = ak_scripts_start(&mut scene);
        if game.host.fault != 0 || len(&scene.world.order) != 3 { return 82; }
        let actor: AkEntityId = ak_ecs_id_at(&scene.world,2);
        scene.world.vitals[2].health = 50.0; scene.world.magazines[2].timer = 1.0;
        let input: AkCharacterInput = zero<AkCharacterInput>();
        if !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.world.simulation.stats.dormant != 1 ||
            scene.world.entities[2].life.remaining != 2.0 || scene.world.vitals[2].health != 50.0 ||
            scene.world.magazines[2].timer != 1.0 { return 83; }
        if !ak_game_set_position(&mut scene,source,ak_world_make(12.0,0.0,0.0,1024.0),false) ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || scene.world.simulation.stats.woken != 1 ||
            scene.world.entities[2].life.remaining != 1.75 || scene.world.vitals[2].health != 51.0 ||
            scene.world.magazines[2].timer != 0.75 { return 84; }
        if !ak_pool_control(&mut scene,&mut game,actor,355) { return 85; }
        let replacement: AkEntityId = ak_pool_acquire(&mut scene,&mut game,prototype,zero<AkVec3>());
        if replacement.index != actor.index || replacement.generation == actor.generation ||
            !ak_game_set_position(&mut scene,source,zero<AkWorldPosition>(),false) ||
            !ak_simulation_frame(&mut scene,&mut game,input,0.25) || ak_region_awake(&scene.world,replacement) ||
            !ak_region_awake(&scene.world,actor) || scene.world.entities[2].life.remaining != 2.0 { return 86; }
        return 0;
    }

    fn probe_sim_scale() -> I32 {
        // At this distance adjacent cell coordinates can no longer be
        // distinguished by converting absolute positions to F64.
        let mut scene: AkScene = zero<AkScene>();
        let mut game: AkGameState = zero<AkGameState>();
        for i in 0..4128 {
            let id: AkEntityId = ak_ecs_create(&mut scene.world,buffer<U8>(0));
            let e: &mut AkEntity = &mut scene.world.entities[i];
            ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
            let mut x: I64 = 31;
            let mut z: F64 = 0.0;
            if i < 32 {
                x = cast<I64>(i);
                e.region = AkRegionSource(2,1,2,4,1.0,1.0,1);
            } else {
                z = cast<F64>((i-32)%8)*0.5;
                push(&mut game.nodes,AkGameNode(id,zero<AkWorldPosition>()));
            }
            ak_ecs_set_position(e,AkWorldPosition(AkWorldCell(9007199254740992+x,0,0),0.0,0.0,z),true);
        }
        if !ak_tree_build(&mut scene.world) { return 87; }
        ak_simulation_regions(&mut scene,&game);
        let first: AkSimRegionStats = scene.world.simulation.stats;
        if first.sources != 32 || first.tests != 131072 || first.active != 1536 || first.dormant != 2560 ||
            scene.world.simulation.members[0].mask != U32(2147483648) { return 88; }
        ak_simulation_regions(&mut scene,&game);
        if scene.world.simulation.stats.tests != 0 { return 89; }
        scene.world.entities[31].position.value.z = 1.0;
        ak_simulation_regions(&mut scene,&game);
        if scene.world.simulation.stats.tests != 4096 || scene.world.simulation.stats.woken != 1024 ||
            scene.world.simulation.stats.active != 2560 { return 90; }
        let mut a: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_regions(&mut a,&mut scene) { return 91; }
        let end: USize = a.at;
        resize(&mut a.bytes,end);
        scene.world.simulation = zero<AkSimRegions>(); a.reading = true; a.at = 32;
        if !ak_sync_regions(&mut a,&mut scene) || a.at != end || scene.world.simulation.stats.active != 2560 { return 92; }
        a.at = 32; resize(&mut a.bytes,end-1);
        if ak_sync_regions(&mut a,&mut scene) { return 93; }
        a.at = 32; a.bad = false; write_le<U32>(&mut a.bytes,36,33);
        if ak_sync_regions(&mut a,&mut scene) { return 94; }
        os_console(utf8_bytes("4096 actors, 32 sources, 64-bit cells, sparse re-evaluation, bit 31 and corrupt RGN1 passed\n"),false);
        return 0;
    }

    fn probe_tile_worker(i: USize, scene: &AkScene, index: &AkNavIndex) -> AkNavMesh guarantees(ThreadSafe) {
        let mut m: AkNavMesh = zero<AkNavMesh>();
        if !ak_nav_bake_tile(&mut m,scene,index,cast<I32>(i%8)-4,cast<I32>(i/8)-4,16) { m.samples = 99999999; }
        return move m;
    }
    // Every walked span must match the monolithic bake, even at a seam.
    fn probe_tile_reference(scene: &AkScene) -> I32 {
        let mut base: AkNavMesh = zero<AkNavMesh>();
        if !ak_nav_bake(&mut base,scene) { return 100; }
        let index: AkNavIndex = ak_nav_index(scene,base.origin);
        let jobs: Executor = executor(4,64);
        let tiles: Buffer<AkNavMesh> = parallel_map(&jobs,0,64,1,probe_tile_worker,scene,&index);
        let mut count: USize = 0;
        for i in 0..64 {
            let m: &AkNavMesh = &tiles[i];
            if m.samples == 99999999 { return 101; }
            if len(&m.spans) != m.walked { return 102; }
            count = count+m.walked;
            for k in 0..m.walked {
                let s: AkNavSpan = m.spans[k];
                if s.poly == 0 || s.poly > len(&m.polys) || s.blocked { return 103; }
                let x: I32 = (cast<I32>(i%8)-4)*16;
                let z: I32 = (cast<I32>(i/8)-4)*16;
                if s.x < x || s.z < z || s.x >= x+16 || s.z >= z+16 { return 104; }
                let mut next: USize = ak_nav_head(&base,s.x,s.z);
                let mut ok: Bool = false;
                while next != 0 {
                    let old: AkNavSpan = base.spans[next-1];
                    if s.x == old.x && s.z == old.z && old.poly != 0 && s.y == old.y && s.cost == old.cost && s.owner == old.owner { ok = true; break; }
                    next = old.next;
                }
                if !ok { return 105; }
                for d in 0..4 {
                    if s.adj[d] != 0 && (s.adj[d] > m.walked || m.spans[s.adj[d]-1].adj[(d+2)%4] != k+1) { return 106; }
                }
            }
        }
        if count != base.walked { return 107; }
        return 0;
    }
    fn probe_tile_geometry() -> I32 {
        let mut s: AkScene = zero<AkScene>();
        let surface: AkNavSource = AkNavSource(1,28.0,28.0,1.0,1.0);
        ai_plane(&mut s,surface,AkVec3(200.0,3.0,111.0),0.0);
        ai_plane(&mut s,AkNavSource(2,1.1,14.4,10.0,1.0),AkVec3(200.0,3.0,111.0),0.0);
        ai_plane(&mut s,AkNavSource(3,4.0,9.0,3.5,50.0),AkVec3(196.5,3.0,111.0),0.0);
        ai_plane(&mut s,surface,AkVec3(200.0,7.0,111.0),0.0);
        s.world.entities[1].transform.value.rotation.y = 25.0;
        s.world.entities[2].transform.value.rotation.y = 11.0;
        let view: AkNavIndex = ak_nav_index(&s,ak_nav_origin(&s));
        let mut occlusion: AkNavMesh = zero<AkNavMesh>();
        occlusion.origin = view.origin;
        ak_nav_sight_volumes(&mut occlusion,&s,&view);
        if len(&occlusion.volumes) != 1 || occlusion.volumes[0].cost != 0.0 ||
            view.sources[0].minimum.x != -14.0 || view.sources[0].maximum.z != 14.0 { return 108; }
        for i in 0..2 {
            let rc: I32 = probe_tile_reference(&s);
            if rc != 0 { return rc; }
            s.world.navigation = AkNavProfile(0.25,4.0,1.8,0.35,45.0,1.5);
        }
        s = zero<AkScene>();
        ai_plane(&mut s,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        s.world.entities[0].terrain = ak_terrain_generate(64,22.0,0.25,17);
        for i in 0..3 {
            let rc: I32 = probe_tile_reference(&s);
            if rc != 0 { return rc+10; }
            s.world.entities[0].transform.value.rotation = AkVec3(8.0,23.0,4.0);
            s.world.entities[0].transform.value.scale = AkVec3(-1.0,1.2,0.6);
            if i == 1 { s.world.entities[0].transform.value.scale.x = 1.0; }
        }
        s = zero<AkScene>();
        ai_plane(&mut s,AkNavSource(1,65536.0,65536.0,1.0,1.0),zero<AkVec3>(),0.0);
        let mut m: AkNavMesh = zero<AkNavMesh>();
        if ak_nav_bake(&mut m,&s) { return 120; }
        if !ak_nav_build_tile(&mut m,&s,zero<AkWorldPosition>(),-3,1,32) || m.walked != 1024 || len(&m.polys) != 1 { return 121; }
        if ak_nav_build_tile(&mut m,&s,zero<AkWorldPosition>(),2147483647,0,32) || m.walked != 1024 { return 122; }
        s = zero<AkScene>();
        ai_plane(&mut s,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        let mut land: AkTerrain = ak_terrain_generate(16,16.0,0.0,1);
        land.streaming = true; s.world.entities[0].terrain = move land;
        s.characters.field.owner = ak_ecs_id_at(&s.world,0);
        s.characters.field.height = ak_terrain_generate(48,48.0,0.0,1);
        let mut patch: AkCharacterPatch = zero<AkCharacterPatch>();
        patch.x = 5; patch.height = ak_terrain_generate(16,16.0,0.0,1);
        push(&mut s.characters.field.patches,move patch);
        if !ak_nav_build_tile(&mut m,&s,zero<AkWorldPosition>(),20,0,16) || m.walked != 256 { return 123; }
        if !ak_nav_build_tile(&mut m,&s,zero<AkWorldPosition>(),10,0,16) || m.walked != 0 { return 124; }
        if !ak_nav_build_tile(&mut m,&s,zero<AkWorldPosition>(),4,0,16) || m.walked != 256 { return 125; }
        s = zero<AkScene>();
        ai_plane(&mut s,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        let mut body: AkPhysicsBody = zero<AkPhysicsBody>();
        body.entity = ak_ecs_id_at(&s.world,0); body.flags = 1;
        body.position = AkWorldPosition(AkWorldCell(8400000000,0,-8400000000),0.125,1.25,-0.5);
        if !ak_physics_add_body(&mut s.physics,body) { return 126; }
        let mut box_: AkPhysicsCollider = zero<AkPhysicsCollider>();
        box_.flags = 1; box_.kind = 1; box_.extent = AkVec3(10.0,0.5,10.0);
        if !ak_physics_add_collider(&mut s.physics,box_) { return 127; }
        box_.extent = AkVec3(3.0,1.0,2.0); box_.center = AkVec3(8.0,1.0,0.0);
        if !ak_physics_add_collider(&mut s.physics,box_) { return 128; }
        let idx: AkNavIndex = ak_nav_index(&s,ak_nav_origin(&s));
        let b: AkAabb = ak_nav_source_bounds(&s,body.entity,body.position);
        if idx.sources[0].minimum.x != -10.0 || idx.sources[0].maximum.x != 11.0 ||
            b.minimum.x != -10.0 || b.maximum.x != 11.0 { return 129; }
        if probe_tile_reference(&s) != 0 { return 130; }
        os_console(utf8_bytes("Parallel NavMesh tiles, halo erosion, volume costs, stacked floors and terrain patches passed\n"),false);
        return 0;
    }

    fn probe_tile_stream() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,2000.0,1000.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,AkNavSource(3,2.0,1.5,2.0,80.0),AkVec3(0.0,0.0,1.0),0.0);
        scene.world.nav_tiles = AkNavTiling(1,16,1,25,4);
        let mut s: AkNavStream = zero<AkNavStream>();
        let mut m: AkNavMesh = zero<AkNavMesh>();
        let mut workers: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_jobs_prepare(&mut workers,5,512);
        if !ak_tile_open(&mut s,&mut m,&scene) || len(&m.tiles) != 0 { return 131; }
        let a: AkVec3 = AkVec3(-5.0,0.0,1.0); let b: AkVec3 = AkVec3(5.0,0.0,1.0);
        let start: AkNavKey = ak_tile_key(&m,a); let goal: AkNavKey = ak_tile_key(&m,b);
        if start.x != -2 || goal.x != 1 || ak_tile_div(-16,16) != -1 || ak_tile_div(-17,16) != -2 { return 132; }
        ak_tile_focus(&mut s,start,goal,1,true);
        ak_tile_focus(&mut s,start,goal,1,true);
        if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,false) || m.tile_stats.built != 4 ||
            m.tile_stats.queued != 14 || m.tile_stats.parallel_ != 4 { return 133; }
        if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,true) || m.tile_stats.resident != 18 ||
            m.tile_stats.seams == 0 || m.tile_stats.bytes == 0 || m.tile_stats.queued != 0 { return 134; }
        let mut q: AkSearch = zero<AkSearch>(); let mut path: AkRoute = zero<AkRoute>();
        if !ak_nav_path(&m,&mut q,a,b,&mut path) || len(&path.tiles) < 4 ||
            path.length <= 10.0 || path.length > 14.0 || !ak_route_valid(&m,&path) { return 135; }
        let epoch: U64 = m.epoch;
        for i in 0..150 { if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,false) { return 136; } }
        if m.epoch != epoch || m.tile_stats.built != 18 || m.tile_stats.reused < 2700 { return 137; }
        let mut other: AkNavMesh = zero<AkNavMesh>();
        let mut stream: AkNavStream = zero<AkNavStream>();
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        if !ak_tile_open(&mut stream,&mut other,&scene) { return 138; }
        ak_tile_focus(&mut stream,start,goal,1,true);
        if !ak_tile_pump(&mut stream,&mut other,&scene,&serial,false,true) ||
            len(&other.polys) != len(&m.polys) || len(&other.edges) != len(&m.edges) ||
            other.tile_stats.samples != m.tile_stats.samples || other.tile_stats.parallel_ != 0 { return 139; }
        let mut second: AkRoute = zero<AkRoute>();
        if !ak_nav_path(&other,&mut q,a,b,&mut second) || second.length != path.length ||
            len(&path.points) != len(&second.points) || second.cost != path.cost { return 140; }
        for j in 0..len(&path.points) {
            if ak_geo_length_squared(ak_geo_subtract(path.points[j],second.points[j])) != 0.0 { return 141; }
        }
        let far: AkNavKey = AkNavKey(100,50);
        s.count = 0; ak_tile_focus(&mut s,far,far,1,false);
        if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,true) || m.tile_stats.evicted != 2 ||
            len(&m.tiles) != 25 || ak_route_valid(&m,&path) { return 142; }
        for i in 0..160 { if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,false) { return 143; } }
        if m.tile_stats.resident != 9 || m.tile_stats.evicted != 18 || ak_nav_loaded(&m,a) { return 144; }
        s.count = 0; ak_tile_focus(&mut s,far,start,1,true);
        if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,true) || len(&m.tiles) != 25 ||
            m.tile_stats.clipped == 0 || !ak_nav_loaded(&m,AkVec3(401.0,0.0,201.0)) { return 145; }
        return 0;
    }

    fn probe_tile_actors() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,120.0,60.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,AkNavSource(2,1.0,1.0,2.0,1.0),AkVec3(2.0,0.0,6.0),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-6.0,0.0,2.0),0.0);
        let wall: AkEntityId = ak_ecs_id_at(&scene.world,1);
        scene.world.entities[2].agent = ak_agent_default();
        let mut task: AkTask = ak_task_default(10,0); task.point.x = 12.0;
        push(&mut scene.world.entities[2].tasks,task);
        scene.world.nav_tiles = AkNavTiling(1,16,1,32,1);
        let mut game: AkGameState = zero<AkGameState>();
        if !ak_tree_build(&mut scene.world) || ak_ai_open(&mut game.ai,&scene) != 0 || game.ai.mesh.side != 16 { return 146; }
        let dt: F64 = 1.0/60.0;
        for i in 0..28 {
            let before: U64 = game.ai.mesh.tile_stats.built;
            if !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.mesh.tile_stats.built > before+1 ||
                game.ai.minds[0].status != 1 { return 147; }
        }
        if game.ai.mesh.tile_stats.waits == 0 || game.ai.search.failed != 0 ||
            game.ai.search.queries != 1 || game.ai.mesh.tile_stats.queued != 0 { return 148; }
        if !ak_game_set_position(&mut scene,wall,ak_world_make(2.1,0.0,6.0,1024.0),false) ||
            !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.mesh.tile_stats.invalidated != 1 ||
            game.ai.mesh.tile_stats.repaths != 0 || game.ai.search.queries != 1 { return 149; }
        if !ak_game_set_position(&mut scene,wall,ak_world_make(2.0,0.0,2.0,1024.0),false) ||
            !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.mesh.tile_stats.invalidated != 3 ||
            game.ai.mesh.tile_stats.repaths != 1 || game.ai.search.queries != 2 { return 150; }
        let mut archive: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_ai(&mut archive,&mut game.ai,&scene.world) { return 151; }
        let end: USize = archive.at; archive.at = 32; archive.reading = true;
        game.ai = zero<AkAiWorld>();
        if ak_ai_open(&mut game.ai,&scene) != 0 || !ak_sync_ai(&mut archive,&mut game.ai,&scene.world) ||
            archive.at != end || game.ai.minds[0].moving == 0 || game.ai.minds[0].route.status != 0 { return 152; }
        for i in 0..360 {
            if !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.minds[0].status == 3 { return 153; }
        }
        if game.ai.minds[0].status != 2 || game.ai.minds[0].position.x < 5.8 { return 154; }
        scene.world.nav_tiles = AkNavTiling(1,16,1,9,1);
        scene.world.entities[2].tasks[0].point.x = 33.0;
        game.ai = zero<AkAiWorld>();
        if ak_ai_open(&mut game.ai,&scene) != 0 { return 155; }
        for i in 0..850 {
            if !ak_ai_frame(&mut scene,&mut game,dt) || game.ai.minds[0].status == 3 ||
                len(&game.ai.mesh.tiles) > 9 { return 156; }
        }
        if game.ai.minds[0].status != 2 || game.ai.mesh.tile_stats.evicted == 0 ||
            game.ai.minds[0].position.x < 38.5 || game.ai.search.queries < 6 { return 157; }
        return 0;
    }

    fn probe_hpa_pair(m: &AkNavMesh, q: &mut AkSearch, from_: AkVec3, to: AkVec3) -> I32 {
        let start: AkNavHit = ak_nav_project(m,from_,0.25);
        let goal: AkNavHit = ak_nav_project(m,to,0.25);
        if start.poly == 0 || goal.poly == 0 || start.poly == goal.poly { return 160; }
        let mut flat: AkRoute = zero<AkRoute>(); let mut path: AkRoute = zero<AkRoute>();
        if ak_nav_search(m,q,start,goal,&mut flat) != 1 { return 161; }
        if ak_hpa_search(m,q,start,goal,&mut path) != 1 || len(&path.points) < 2 { return 162; }
        if abs(path.cost-flat.cost) > 0.001 || path.expanded > len(&m.polys) { return 163; }
        let mut poly: USize = start.poly;
        let mut cost: F32 = 0.0;
        let n: USize = len(&q.corridor);
        for i in 0..n {
            let via: USize = q.corridor[n-1-i];
            let mut k: USize = m.polys[poly-1].first;
            while k != 0 && k != via { k = m.edges[k-1].next; }
            if k == 0 { return 164; }
            cost = cost+ak_nav_edge_cost(m,poly-1,via); poly = m.edges[via-1].to;
        }
        if poly != goal.poly || abs(cost-path.cost) > 0.001 { return 165; }
        return 0;
    }
    fn probe_hpa4() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let surface: AkNavSource = AkNavSource(1,32.0,28.0,1.0,1.0);
        ai_plane(&mut scene,surface,zero<AkVec3>(),0.0);
        ai_plane(&mut scene,surface,AkVec3(0.0,4.0,0.0),0.0);
        ai_plane(&mut scene,AkNavSource(2,0.75,5.0,2.0,1.0),AkVec3(2.0,0.0,2.0),0.0);
        for i in 0..6 {
            let x: F32 = -10.0+cast<F32>(i)*4.0;
            ai_plane(&mut scene,AkNavSource(3,1.0,1.0,2.0,80.0),AkVec3(x,0.0,-2.0),0.0);
        }
        scene.world.nav_tiles = AkNavTiling(1,16,3,64,8);
        let workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let mut s: AkNavStream = zero<AkNavStream>(); let mut m: AkNavMesh = zero<AkNavMesh>();
        let mut q: AkSearch = zero<AkSearch>();
        if !ak_tile_open(&mut s,&mut m,&scene) { return 166; }
        ak_tile_focus(&mut s,AkNavKey(0,0),AkNavKey(0,0),3,false);
        if !ak_tile_pump(&mut s,&mut m,&scene,&workers,false,true) { return 167; }
        let a: AkVec3 = AkVec3(-10.8,0.0,-2.0); let b: AkVec3 = AkVec3(11.25,0.0,-2.0);
        let run: I32 = probe_hpa_pair(&m,&mut q,a,b);
        if run != 0 { return run; }
        let trees: U64 = q.hpa.builds;
        if trees == 0 || q.hpa.refined == 0 || q.hpa.searches != 1 || q.hpa.expanded == 0 { return 168; }
        if probe_hpa_pair(&m,&mut q,a,b) != 0 || q.hpa.builds != trees || q.hpa.hits == 0 { return 169; }
        let inside: I32 = probe_hpa_pair(&m,&mut q,AkVec3(0.7,0.0,2.0),AkVec3(3.3,0.0,2.0));
        if inside != 0 { return 170; }
        let mut external: Bool = false;
        for i in 0..len(&q.corridor) {
            let slot: USize = m.poly_tiles[m.edges[q.corridor[i]-1].to-1];
            if m.tiles[slot].x != 0 || m.tiles[slot].z != 0 { external = true; }
        }
        if !external { return 171; }
        for i in 0..12 {
            let z: F32 = -10.0+cast<F32>(i)*1.75;
            if probe_hpa_pair(&m,&mut q,AkVec3(-9.0,0.0,z),AkVec3(9.0,0.0,-z)) != 0 { return 172; }
            if probe_hpa_pair(&m,&mut q,AkVec3(9.0,4.0,z),AkVec3(-9.0,4.0,-z)) != 0 { return 173; }
        }
        let old: AkAabb = s.index.sources[2];
        if !ak_tile_invalidate(&mut m,old) { return 174; }
        scene.world.entities[2].surface_nav.kind = 5;
        let hits: U64 = q.hpa.hits;
        if !ak_tile_reindex(&mut s,&mut m,&scene) || !ak_tile_pump(&mut s,&mut m,&scene,&workers,true,true) { return 175; }
        if probe_hpa_pair(&m,&mut q,a,b) != 0 || q.hpa.hits <= hits || q.hpa.publications != 2 { return 176; }
        if probe_hpa_pair(&m,&mut q,AkVec3(-10.0,0.0,2.0),AkVec3(10.0,0.0,2.0)) != 0 { return 177; }
        let start: AkNavHit = ak_nav_project(&m,a,0.5);
        let goal: AkNavHit = ak_nav_project(&m,AkVec3(6.0,4.0,2.0),0.5);
        let mut fail: AkRoute = zero<AkRoute>();
        if ak_hpa_search(&m,&mut q,start,goal,&mut fail) != 4 { return 178; }
        os_console(utf8_bytes("HPA* weighted portals, intra-tile detour, stacked regions, hierarchy reuse and rebake passed\n"),false);
        return 0;
    }

    fn probe_flow4() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,44.0,28.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,AkNavSource(3,3.0,6.0,1.5,120.0),AkVec3(0.0,0.0,1.0),0.0);
        ai_plane(&mut scene,AkNavSource(2,1.0,3.0,2.0,1.0),AkVec3(5.5,0.0,1.0),0.0);
        ai_plane(&mut scene,AkNavSource(1,44.0,28.0,1.0,1.0),AkVec3(0.0,4.0,0.0),0.0);
        scene.world.nav_tiles = AkNavTiling(1,16,3,64,4);
        let mut m: AkNavMesh = zero<AkNavMesh>();
        let mut q: AkSearch = zero<AkSearch>(); let mut path: AkRoute = zero<AkRoute>();
        if !ak_nav_preview_tiles(&mut m,&scene,zero<AkEntityId>(),zero<AkEntityId>()) || m.regions != 2 { return 180; }
        let start: AkNavHit = ak_nav_ground(&m,AkVec3(-10.0,0.0,1.0));
        let goal: AkNavHit = ak_nav_ground(&m,AkVec3(10.0,0.0,1.0));
        let upper: AkNavHit = ak_nav_ground(&m,AkVec3(-10.0,4.0,1.0));
        if start.poly == 0 || goal.poly == 0 || upper.poly == 0 || start.poly == upper.poly { return 181; }
        if ak_flow_search(&m,&mut q,start,goal,&mut path) != 1 || q.flow.builds != 1 ||
            q.flow.expanded == 0 || q.flow.expanded >= cast<U64>(len(&m.polys)) ||
            path.length <= 20.0 || path.length >= 30.0 || len(&q.corridor) < 5 { return 182; }
        for i in 0..len(&q.corridor) {
            if m.polys[m.edges[q.corridor[i]-1].to-1].cost != 1.0 { return 183; }
        }
        let mut other: AkRoute = zero<AkRoute>(); let mut reference: AkSearch = zero<AkSearch>();
        if ak_nav_search(&m,&mut reference,start,goal,&mut other) != 1 || abs(path.cost-other.cost) > 0.001 { return 184; }
        if ak_flow_search(&m,&mut q,upper,goal,&mut other) != 4 ||
            ak_geo_length_squared(ak_flow_vector(&m,&q.flow,upper.poly,upper.point,goal)) != 0.0 { return 185; }
        let count: U64 = q.flow.expanded;
        for i in 0..128 {
            let at: AkVec3 = AkVec3(-10.0+cast<F32>(i%8)*0.25,0.0,-7.0+cast<F32>(i/8));
            let hit: AkNavHit = ak_nav_ground(&m,at);
            let mut dest: AkNavHit = goal; dest.point.x = dest.point.x+cast<F32>(i)*0.005;
            let mut route: AkRoute = zero<AkRoute>();
            if ak_flow_search(&m,&mut q,hit,dest,&mut route) != 1 || route.expanded != 0 ||
                len(&route.points) < 2 || !ak_nav_equal(route.points[len(&route.points)-1],dest.point) { return 186; }
            let v: AkVec3 = ak_flow_vector(&m,&q.flow,hit.poly,at,dest);
            let p: AkNavPortal = m.edges[q.corridor[len(&q.corridor)-1]-1];
            let end: AkVec3 = ak_geo_add(at,v);
            if abs(ak_geo_length(v)-1.0) > 0.0001 || v.y != 0.0 ||
                ak_nav_cross(at,p.left,end) > 0.0001 || ak_nav_cross(at,p.right,end) < -0.0001 { return 187; }
        }
        if q.flow.builds != 1 || q.flow.hits != 128 || q.flow.uses != 129 || q.flow.expanded != count { return 188; }
        let mut goals: Buffer<AkNavHit> = buffer<AkNavHit>(0);
        for i in 0..len(&m.polys) {
            if i+1 == goal.poly { continue; }
            push(&mut goals,AkNavHit(i+1,m.polys[i].center,0.0));
            if len(&goals) == 16 { break; }
        }
        if len(&goals) != 16 { return 189; }
        for i in 0..15 { if !ak_flow_field_prepare(&m,&mut q.flow,goals[i]) { return 190; } }
        if !ak_flow_field_prepare(&m,&mut q.flow,goal) || !ak_flow_field_prepare(&m,&mut q.flow,goals[15]) ||
            q.flow.evicted != 1 || q.flow.bytes == 0 || q.flow.bytes > 67108864 || len(&q.flow.fields) != 16 ||
            ak_flow_lookup(&m,&q.flow,goals[0].poly) != 0 || ak_flow_lookup(&m,&q.flow,goal.poly) == 0 { return 191; }
        m.epoch = wrapping_add(m.epoch,U64(1));
        if ak_geo_length_squared(ak_flow_vector(&m,&q.flow,start.poly,start.point,goal)) != 0.0 ||
            !ak_flow_field_prepare(&m,&mut q.flow,goal) || q.flow.builds != 18 { return 192; }
        m.identity = wrapping_add(m.identity,U64(1));
        if ak_flow_lookup(&m,&q.flow,goal.poly) != 0 || !ak_flow_field_prepare(&m,&mut q.flow,goal) ||
            q.flow.builds != 19 || ak_flow_field_prepare(&m,&mut q.flow,zero<AkNavHit>()) { return 193; }

        // Directed costs differ on steps. Validate the direction of reverse relaxation.
        let mut steps: AkNavMesh = zero<AkNavMesh>();
        let a: AkVec3 = AkVec3(-1.0,0.0,0.0); let b: AkVec3 = AkVec3(1.0,0.3,0.0);
        push(&mut steps.polys,AkNavPoly(a,1.0,2.0,0.0,0.0,10.0,1,1));
        push(&mut steps.polys,AkNavPoly(b,1.0,1.0,0.0,0.0,1.0,2,1));
        push(&mut steps.edges,AkNavPortal(2,0,AkVec3(0.0,0.3,1.0),AkVec3(0.0,0.3,-1.0)));
        push(&mut steps.edges,AkNavPortal(1,0,AkVec3(0.0,0.0,-1.0),AkVec3(0.0,0.0,1.0)));
        let mut slope: AkRoute = zero<AkRoute>();
        if ak_flow_search(&steps,&mut q,AkNavHit(1,a,0.0),AkNavHit(2,b,0.0),&mut slope) != 1 ||
            abs(slope.cost-ak_nav_edge_cost(&steps,0,1)) > 0.0001 ||
            abs(slope.cost-ak_nav_edge_cost(&steps,1,2)) < 0.1 { return 194; }
        let tangent: AkVec3 = ak_flow_vector(&steps,&q.flow,1,AkVec3(0.0,0.0,1.5),AkNavHit(2,b,0.0));
        if tangent.x != 0.0 || tangent.z > -0.999 { return 195; }
        os_console(utf8_bytes("Flow fields, 128 shared agents, weighted slopes, levels, portals, LRU and stale graph rejection passed\n"),false);
        return 0;
    }

    fn probe_route_runtime4() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,AkNavSource(1,60.0,60.0,1.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,AkNavSource(2,2.0,28.0,3.0,1.0),zero<AkVec3>(),0.0);
        ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(8.0,0.0,0.0),0.0);
        let target: AkEntityId = ak_ecs_id_at(&scene.world,2);
        let wall: AkEntityId = ak_ecs_id_at(&scene.world,1);
        for i in 0..8 {
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-8.0,0.0,cast<F32>(i)*0.125),0.0);
            let e: &mut AkEntity = &mut scene.world.entities[i+3];
            e.agent = ak_agent_default(); e.goal = target;
            push(&mut e.tasks,ak_task_default(9,0));
        }
        scene.world.nav_tiles = AkNavTiling(1,16,1,96,4);
        scene.world.navigation = AkNavProfile(0.25,0.0,1.8,0.35,45.0,1.5);
        let mut game: AkGameState = zero<AkGameState>();
        let dt: F64 = 1.0/60.0;
        if !ak_tree_build(&mut scene.world) || ak_ai_open(&mut game.ai,&scene) != 0 { return 200; }
        for tick in 0..830 {
            if !ak_ai_frame(&mut scene,&mut game,dt) { return 201; }
            if game.ai.minds[0].status == 3 || len(&game.ai.mesh.tiles) > 96 { return 202; }
        }
        if game.ai.search.bridges == 0 || game.ai.search.samples < 1000 || game.ai.search.flow.hits < 7 ||
            game.ai.search.flow.uses < 8 || game.ai.search.hpa.searches != 0 || game.ai.search.failed != 0 { return 203; }
        for i in 0..8 {
            if game.ai.minds[i].status != 2 || game.ai.minds[i].position.x < 7.8 { return 204; }
            let id: AkEntityId = game.ai.minds[i].id;
            if !ak_game_set_position(&mut scene,id,ak_world_make(-8.0,0.0,0.0,1024.0),true) { return 211; }
        }
        // Keep only three agents active. The closed wall splits the entire
        // surface. A source change must bypass the negative retry timer.
        scene.world.entities[1].surface_nav.depth = 70.0;
        scene.world.entities[0].surface_nav.depth = 12.0;
        for i in 3..8 { scene.world.entities[i+3].agent.mode = 2; }
        game.ai = zero<AkAiWorld>();
        if ak_ai_open(&mut game.ai,&scene) != 0 { return 205; }
        for tick in 0..90 { if !ak_ai_frame(&mut scene,&mut game,dt) { return 206; } }
        if game.ai.minds[0].status != 3 || game.ai.search.failed != 3 || game.ai.search.flow.uses != 0 { return 207; }
        if !ak_game_set_position(&mut scene,wall,ak_world_make(0.0,0.0,50.0,1024.0),false) { return 208; }
        for tick in 0..16 { if !ak_ai_frame(&mut scene,&mut game,dt) { return 209; } }
        if game.ai.minds[0].route.method != 2 || game.ai.search.hpa.searches < 3 ||
            game.ai.minds[0].position.x <= -8.0 || game.ai.search.flow.uses != 0 { return 210; }
        os_console(utf8_bytes("Adaptive routing, shared flow steering, cold detours and door wakeup passed\n"),false);
        return 0;
    }

    fn probe_bad_schedule(a: &mut AkArchive, scene: &mut AkScene, start: USize, at: USize, value: U32) -> Bool {
        let saved: U32 = read_le<U32>(&a.bytes,start+at);
        write_le<U32>(&mut a.bytes,start+at,value);
        a.at = start; a.bad = false;
        let rejected: Bool = !ak_sync_schedule(a,scene);
        write_le<U32>(&mut a.bytes,start+at,saved);
        a.bad = false;
        return rejected;
    }

    fn probe_sim_save() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut game: AkGameState = zero<AkGameState>();
        let mut media: AkMediaState = zero<AkMediaState>();
        let mut view: AkSaveView = zero<AkSaveView>();
        ai_plane(&mut scene,AkNavSource(1,20.0,12.0,1.0,1.0),zero<AkVec3>(),0.0);
        for i in 1..4 {
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(-4.0,0.0,cast<F32>(i)),0.0);
            scene.world.entities[i].agent = ak_agent_default();
            let mut task: AkTask = ak_task_default(10,0);
            task.point.x = 8.0;
            push(&mut scene.world.entities[i].tasks,task);
        }
        scene.world.nav_tiles = AkNavTiling(1,16,1,32,1);
        if !ak_tree_build(&mut scene.world) || ak_ai_open(&mut game.ai,&scene) != 0 { return 222; }
        let mut old: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_progress(&mut old,&mut scene,&mut game,&mut media,&mut view) || !ak_archive_end(&mut old) { return 223; }
        let start: USize = old.at;
        scene.world.sim_policy = ak_sim_policy(zero<AkSimPolicy>());
        scene.world.sim_policy.mode = 1;
        let mut first: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_schedule(&mut first,&mut scene) || first.at != 88 || !ak_archive_end(&mut first) { return 224; }
        first.at = 32; first.reading = true;
        if !ak_sync_schedule(&mut first,&mut scene) || scene.world.schedule.tick != 0 { return 225; }

        // Sparse lookup order differs from insertion order. Drop the recycled generation.
        let mut q: AkSimSchedule = zero<AkSimSchedule>();
        q.tick = 20; q.executed = 9; q.postponed = 8; q.overruns = 7; q.searches = 6; q.stalls = 5;
        resize(&mut q.slots,4);
        for i in 1..4 {
            let mut m: AkSimSlot = zero<AkSimSlot>();
            m.id = ak_ecs_id_at(&scene.world,4-i); m.flags = 1; m.stamp = q.tick; m.next = 21; m.cached = true;
            if i == 1 { m.pinned = true; }
            if i == 2 { m.id.generation = m.id.generation+1; }
            if i == 3 { m.next = 17; m.tier = 3; m.pending = 0.125; m.path_since = 16; }
            q.slots[4-i] = i;
            push(&mut q.members,m);
        }
        scene.world.schedule = move q;
        game.ai.minds[0].route.status = 7; game.ai.minds[2].route.status = 1;
        let mut a: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_progress(&mut a,&mut scene,&mut game,&mut media,&mut view) ||
            a.at != start+144 || !ak_archive_end(&mut a) || !ak_archive_check(&a.bytes,"AKSAVE01",0) { return 226; }
        scene.world.schedule = zero<AkSimSchedule>();
        a.at = 32; a.reading = true;
        if !ak_sync_progress(&mut a,&mut scene,&mut game,&mut media,&mut view) || a.at != len(&a.bytes) ||
            game.ai.minds[0].route.status != 7 || game.ai.minds[2].route.status != 0 { return 227; }
        {
            let r: &AkSimSchedule = &scene.world.schedule;
            if r.tick != 20 || r.executed != 9 || r.postponed != 8 || r.overruns != 7 || r.searches != 6 || r.stalls != 5 ||
                len(&r.members) != 2 || len(&r.slots) != 4 || r.slots[1] != 1 || r.slots[2] != 0 || r.slots[3] != 2 ||
                r.members[0].stamp != 20 || r.members[0].tier != 3 || r.members[0].flags != 1 || r.members[0].cached ||
                r.members[0].next != 17 || r.members[0].pending != 0.125 || r.members[0].path_since != 16 ||
                r.members[0].pinned || !r.members[1].pinned { return 228; }
        }

        // SLD1 starts with tag, six counters and count. Each slot is 44 little-endian bytes.
        if !probe_bad_schedule(&mut a,&mut scene,start,0,0) || !probe_bad_schedule(&mut a,&mut scene,start,52,4294967295) ||
            !probe_bad_schedule(&mut a,&mut scene,start,56,1) || !probe_bad_schedule(&mut a,&mut scene,start,60,2) ||
            !probe_bad_schedule(&mut a,&mut scene,start,100,2) { return 229; }
        if !probe_bad_schedule(&mut a,&mut scene,start,64,4) || !probe_bad_schedule(&mut a,&mut scene,start,68,1) ||
            !probe_bad_schedule(&mut a,&mut scene,start,68,2) ||
            !probe_bad_schedule(&mut a,&mut scene,start,72,0) || !probe_bad_schedule(&mut a,&mut scene,start,72,2) { return 230; }
        if !probe_bad_schedule(&mut a,&mut scene,start,76,0) || !probe_bad_schedule(&mut a,&mut scene,start,76,3621) ||
            !probe_bad_schedule(&mut a,&mut scene,start,88,0x7ff80000) || !probe_bad_schedule(&mut a,&mut scene,start,92,21) { return 231; }
        for i in 1..144 {
            resize(&mut a.bytes,start+144-i);
            a.at = start; a.bad = false;
            if ak_sync_schedule(&mut a,&mut scene) || scene.world.schedule.tick != 20 { return 232; }
        }
        // RGN1 may precede SLD1. An old save has neither and discards any live scheduler state.
        scene.world.entities[0].region = AkRegionSource(2,1,2,4,10.0,5.0,100);
        if !ak_tree_build(&mut scene.world) { return 233; }
        ak_simulation_regions(&mut scene,&game);
        let mut both: AkArchive = ak_archive_new("AKSAVE01",0);
        if !ak_sync_progress(&mut both,&mut scene,&mut game,&mut media,&mut view) || !ak_archive_end(&mut both) { return 234; }
        both.at = 32; both.reading = true;
        if !ak_sync_progress(&mut both,&mut scene,&mut game,&mut media,&mut view) || both.at != len(&both.bytes) ||
            scene.world.simulation.stats.sources != 1 || scene.world.schedule.tick != 20 { return 235; }
        old.at = 32; old.reading = true;
        if !ak_sync_progress(&mut old,&mut scene,&mut game,&mut media,&mut view) || old.at != start ||
            scene.world.simulation.stats.sources != 0 || scene.world.schedule.tick != 0 ||
            len(&scene.world.schedule.members) != 0 { return 236; }
        return 0;
    }

    fn probe_sim_lod() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut game: AkGameState = zero<AkGameState>();
        let dt: F64 = 0.125;
        let cell: I64 = 9007199254740992;
        scene.world.sim_policy = AkSimPolicy(2,10.0,20.0,50.0,2.0,2,4,8,64,1,3);
        for i in 0..7 {
            let id: AkEntityId = ak_ecs_create(&mut scene.world,buffer<U8>(0));
            let e: &mut AkEntity = &mut scene.world.entities[i];
            ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
            let mut x: I64 = cell+1;
            let mut z: F64 = 0.0;
            if i < 2 {
                x = cell+cast<I64>(i);
                e.region = AkRegionSource(2,1,2,4,100.0,2.0,cast<U32>(i*64));
            } else {
                z = 10.0*cast<F64>(i-1);
                if i == 5 { z = 60.0; }
                if i == 6 { z = 500.0; e.region = AkRegionSource(4,1,2,4,2.0,1.0,0); }
                let mut m: AkMind = zero<AkMind>();
                m.id = id; m.enabled = true;
                push(&mut game.ai.minds,move m);
                let mut instance: AkScriptInstance = zero<AkScriptInstance>();
                instance.id = id;
                push(&mut game.host.instances,instance);
            }
            ak_ecs_set_position(e,AkWorldPosition(AkWorldCell(x,0,0),0.0,0.0,z),true);
        }
        let actor: AkEntityId = game.ai.minds[0].id;
        let far_: AkEntityId = game.ai.minds[3].id;
        if !ak_tree_build(&mut scene.world) { return 237; }
        for tick in 0..9 {
            ak_simulation_regions(&mut scene,&game);
            if !ak_sim_schedule(&mut scene,&game,dt) { return 238; }
            let stats: AkSimStats = scene.world.schedule.stats;
            if stats.near_ != 2 || stats.medium != 1 || stats.distant != 1 || stats.background != 1 || stats.pinned != 1 ||
                stats.spent != stats.ran*3 || stats.deferred != 0 || stats.ran != stats.due { return 239; }
            if tick == 0 && (stats.tests != 8 || stats.ran != 5) { return 240; }
            if tick != 0 && stats.tests != 0 { return 241; }
            let step: F32 = ak_sim_script_dt(&scene.world,far_,0.125);
            if (tick == 8 && (step != 1.0 || stats.ran != 5)) || (tick > 0 && tick < 8 && step != 0.0) { return 242; }
        }
        if scene.world.schedule.executed != 28 || ak_sim_slot(&scene.world,AkEntityId(actor.index,actor.generation+1)) != 0 { return 243; }
        scene.world.entities[2].position.value.z = 12.0;
        if !ak_sim_schedule(&mut scene,&game,dt) || scene.world.schedule.stats.near_ != 2 ||
            scene.world.schedule.stats.tests != 2 { return 244; }
        scene.world.entities[2].position.value.z = 12.125;
        if !ak_sim_schedule(&mut scene,&game,dt) || scene.world.schedule.stats.medium != 2 { return 245; }
        scene.world.entities[5].position.value.z = 9.0;
        if !ak_sim_schedule(&mut scene,&game,dt) || ak_sim_script_dt(&scene.world,far_,0.125) != 0.375 { return 246; }
        scene.world.entities[5].position.value.z = 104.0;
        ak_simulation_regions(&mut scene,&game);
        if !ak_sim_schedule(&mut scene,&game,dt) || ak_sim_slot(&scene.world,far_) != 0 { return 247; }
        scene.world.entities[5].position.value.z = 60.0;
        ak_simulation_regions(&mut scene,&game);
        if !ak_sim_schedule(&mut scene,&game,dt) || ak_sim_script_dt(&scene.world,far_,0.125) != 0.125 { return 248; }
        scene.world.sim_policy.mode = 0;
        if !ak_sim_schedule(&mut scene,&game,dt) || scene.world.schedule.tick != 0 || len(&scene.world.schedule.members) != 0 { return 249; }
        return 0;
    }

    fn probe_sim_debt() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut game: AkGameState = zero<AkGameState>();
        scene.world.sim_policy = AkSimPolicy(1,1.0,2.0,4.0,0.0,1,1,1,32,1,4);
        for i in 0..257 {
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(100.0,0.0,cast<F32>(i)),0.0);
            let mut m: AkMind = zero<AkMind>();
            m.id = ak_ecs_id_at(&scene.world,i); m.enabled = true;
            push(&mut game.ai.minds,move m);
        }
        let mut ran: Array<USize,257> = zero<Array<USize,257>>();
        for i in 0..20 {
            if !ak_sim_schedule(&mut scene,&game,0.125) { return 250; }
            let t: AkSimStats = scene.world.schedule.stats;
            if t.due != 257 || t.ran < 32 || t.oldest > 4 || (i == 0 && t.ran != 32) ||
                t.over != t.forced || (i == 4 && t.forced != 97) { return 251; }
            for j in 0..257 {
                if scene.world.schedule.members[j].ran { ran[j] = ran[j]+1; }
            }
        }
        for i in 0..257 { if ran[i] < 4 { return 252; } }
        if scene.world.schedule.executed+scene.world.schedule.postponed != 5140 || scene.world.schedule.overruns == 0 { return 253; }
        return 0;
    }

    // The first actor turns a long box across the second actor's sweep.
    // The last actor is a driven character and must receive the desired speed.
    fn probe_batch_bodies(lanes: USize) -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut ai: AkAiWorld = zero<AkAiWorld>();
        let mut workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let mut jobs: AkJobStats = zero<AkJobStats>();
        ak_jobs_prepare(&mut workers,lanes+1,96);
        scene.physics = ak_physics_default();
        ai_plane(&mut scene,AkNavSource(1,44.0,35.0,1.0,1.0),zero<AkVec3>(),0.0);
        for i in 0..96 {
            let mut p: AkVec3 = AkVec3(-12.0+cast<F32>(i%12)*0.07,0.0,5.0+cast<F32>(i/12)*0.23);
            if i == 0 { p = zero<AkVec3>(); }
            if i == 1 { p = AkVec3(-1.9,0.0,0.0); }
            if i == 95 { p = AkVec3(10.0,0.0,0.0); }
            ai_plane(&mut scene,zero<AkNavSource>(),p,0.0);
            scene.world.entities[i+1].agent = ak_agent_default();
            push(&mut scene.world.entities[i+1].tasks,ak_task_default(21,0));
            if i != 0 && i != 95 { continue; }
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = ak_ecs_id_at(&scene.world,i+1); b.kind = 2; b.flags = 1; b.mass = 1.0;
            b.position = ak_ecs_position(&scene.world.entities[i+1]);
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.kind = 1; c.flags = 1; c.extent = AkVec3(0.1,1.2,2.0); c.mask = 1; c.layer = 1;
            if i == 95 { b.kind = 1; c.body = 1; c.kind = 3; c.radius = 0.25; c.half_height = 0.5; }
            if !ak_physics_add_body(&mut scene.physics,b) || !ak_physics_add_collider(&mut scene.physics,c) { return 262; }
        }
        if !ak_character_add(&mut scene.characters,&mut scene.physics,1,1,
            AkCharacterConfig(0.01,0.0,0.0,45.0,2.0,4.0,4.0,0.0,0.0,2,0),zero<AkVec3>()) ||
            ak_ai_open(&mut ai,&scene) != 0 { return 263; }
        ak_ai_index(&mut ai,&scene);
        for i in 0..96 {
            ai.minds[i].direction = AkVec3(1.0,0.0,0.0); ai.minds[i].stride = 2.0;
            ai.minds[i].facing = AkVec3(1.0,0.0,0.0);
        }
        if !ak_ai_motion_jobs(&mut scene,&mut ai,&workers,&mut jobs,0.25,false,false,96) ||
            ai.minds[1].velocity.x > 0.0 || ai.minds[95].velocity.x <= 0.0 ||
            scene.characters.controllers[0].desired.x != ai.minds[95].velocity.x ||
            (lanes != 0 && ai.batch.stats.motion != 96) || (lanes == 0 && jobs.waves != 0) { return 264; }
        return 0;
    }

    fn probe_ai_tuning() -> I32 {
        let mut t: AkAiTuning = zero<AkAiTuning>();
        for i in 0..13 {
            let pool: Bool = ak_ai_dispatch(&mut t,4,256);
            let mut elapsed: U64 = 128000;
            if pool { elapsed = 256000; }
            if i == 3 || i == 10 { elapsed = 9000000; }
            ak_ai_timing(&mut t,pool,256,elapsed);
        }
        if t.serial[2] != 500 || t.pool[2] != 1000 { return 265; }
        for i in 0..240 {
            if ak_ai_dispatch(&mut t,4,300) { return 266; }
            ak_ai_timing(&mut t,false,300,0);
        }
        if t.phase != 3 { return 267; }
        for i in 0..10 {
            let pool: Bool = ak_ai_dispatch(&mut t,4,300);
            let mut elapsed: U64 = 300000;
            if pool { elapsed = 60000; }
            ak_ai_timing(&mut t,pool,300,elapsed);
        }
        if !ak_ai_dispatch(&mut t,4,300) || t.phase != 13 { return 268; }
        if !ak_ai_dispatch(&mut t,4,600) || t.phase != 0 { return 269; }
        ak_ai_timing(&mut t,true,600,0);
        if !ak_ai_dispatch(&mut t,2,600) || t.phase != 0 { return 270; }
        return 0;
    }

    fn probe_ai_batch() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        let mut game: AkGameState = zero<AkGameState>();
        let mut workers: AkFrameWorkers = zero<AkFrameWorkers>();
        let n: USize = 1103;
        let dt: F64 = 0.125;
        ak_jobs_prepare(&mut workers,5,n);
        ai_plane(&mut scene,AkNavSource(1,20.0,12.0,1.0,1.0),zero<AkVec3>(),0.0);
        let target: AkEntityId = ak_ecs_id_at(&scene.world,0);
        for i in 0..n {
            ai_plane(&mut scene,zero<AkNavSource>(),AkVec3(1.0,0.0,0.0),0.0);
            let e: &mut AkEntity = &mut scene.world.entities[i+1];
            e.agent = ak_agent_default(); e.goal = target; e.agent.channel = cast<U32>(i%256);
            push(&mut e.tasks,ak_task_default(1,0));
            let mut add: AkTask = ak_task_default(17,1);
            add.value = cast<F64>(i+1);
            push(&mut e.tasks,add);
            let mut signal: AkTask = ak_task_default(19,1);
            signal.value = 11.0;
            push(&mut e.tasks,signal);
            // Home suspends at the navigation service and completes immediately.
            // Neither the Add nor the first Emit may be replayed on resume.
            if i%2 == 0 { push(&mut e.tasks,ak_task_default(11,1)); }
            push(&mut e.tasks,add);
            signal.value = 12.0;
            push(&mut e.tasks,signal);
        }
        if !ak_tree_build(&mut scene.world) || ak_ai_open(&mut game.ai,&scene) != 0 { return 254; }
        resize(&mut game.host.instances,1);
        for tick in 0..3 {
            resize(&mut game.host.pending,0);
            if !ak_ai_frame_jobs(&mut scene,&mut game,dt,&workers) { return 255; }
            let stats: AkAiBatchStats = game.ai.batch.stats;
            if stats.jobs.waves != 2 || stats.jobs.ranges <= 2 || stats.jobs.lanes != 4 ||
                stats.decisions != n || stats.messages != 2*n || len(&game.host.pending) != 2*n { return 257; }
            for i in 0..n {
                let m: &AkMind = &game.ai.minds[i];
                let end: F64 = cast<F64>((tick+1)*2*(i+1));
                if m.board[0] != end || m.time != dt*cast<F64>(tick+1) || m.status != 2 ||
                    m.emitted != cast<U64>(2*(tick+1)) || m.serial != cast<U64>(tick+1) { return 258; }
                let a: AkMessage = game.host.pending[2*i].event;
                let b: AkMessage = game.host.pending[2*i+1].event;
                if a.code != 11 || b.code != 12 || a.value != end-cast<F64>(i+1) || b.value != end ||
                    a.source.index != m.id.index || b.source.index != m.id.index || a.channel != m.agent.channel ||
                    b.peer.index != target.index || a.peer.generation != target.generation { return 259; }
            }
        }
        if game.ai.batch.waves != 6 || game.ai.batch.evaluated != cast<U64>(n*3) { return 260; }
        // Exceed the shared mailbox partway through the second agent. Commit only
        // the successful prefix, including the first signal of that agent.
        ak_jobs_prepare(&mut workers,3,n);
        resize(&mut game.host.pending,4093);
        if ak_ai_frame_jobs(&mut scene,&mut game,dt,&workers) || game.host.fault != -83 ||
            game.ai.batch.stats.jobs.lanes != 2 || game.ai.batch.stats.decisions != 1 ||
            len(&game.host.pending) != 4096 || game.host.pending[4095].event.value != 14.0 ||
            game.ai.minds[0].emitted != 8 || game.ai.minds[1].emitted != 7 || game.ai.minds[2].serial != 3 { return 261; }
        os_console(utf8_bytes("Parallel BT pages, ordered script delivery, navigation resume and bounded queue passed\n"),false);
        return 0;
    }

    fn probe_query_world(origin: AkWorldPosition) -> AkPhysicsWorld {
        let mut w: AkPhysicsWorld = ak_physics_default();
        for i in 0..101 {
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            b.entity = AkEntityId(cast<U32>(i+1),7); b.flags = 1; b.mass = 1.0;
            c.body = i; c.flags = 1; c.layer = 1; c.mask = 0xffffffff;
            c.kind = 1; c.extent = AkVec3(0.5,1.2,0.6); c.radius = 0.3; c.half_height = 0.4;
            // Identical boxes at indices one and two enforce collider-order ties.
            let mut offset: AkVec3 = AkVec3(2.0,0.0,0.0);
            if i == 0 { offset.x = -4.0; b.kind = 2; c.kind = 3; }
            if i > 2 {
                let angle: F32 = cast<F32>(i*29);
                offset = AkVec3(cast<F32>(i%19)-9.0,cast<F32>(i%5)*0.5,3.0+cast<F32>(i/19));
                if i > 95 { offset.z = -8192.0*cast<F32>(i-95); }
                b.kind = cast<U32>(i%3); b.dormant = i%13 == 0;
                b.rotation = ak_transform_quat_from_euler(AkVec3(angle,angle*0.4,0.0));
                c.kind = cast<U32>(i%4); c.layer = U32(1) << cast<U32>(i%32);
                c.center = AkVec3(0.2,0.0,-0.1);
                c.rotation = ak_transform_quat_from_euler(AkVec3(0.0,0.0,angle));
                if i%7 == 0 { c.flags = 3; }
                if i%11 == 0 { c.flags = 5; }
                if i%17 == 0 { c.layer = 0; }
                if i%23 == 0 { c.flags = 0; }
                if i%29 == 0 { b.flags = 0; }
            }
            b.position = ak_world_add_offset(origin,offset,1024.0);
            if !ak_physics_add_body(&mut w,b) || !ak_physics_add_collider(&mut w,c) { return zero<AkPhysicsWorld>(); }
        }
        // A non-adjacent second shape on the CCD body reaches the boxes first.
        let mut extra: AkPhysicsCollider = w.colliders[0];
        extra.kind = 0; extra.center.x = 0.625;
        if !ak_physics_add_collider(&mut w,extra) { return zero<AkPhysicsWorld>(); }
        return move w;
    }

    fn probe_query_same(a: AkPhysicsHit, b: AkPhysicsHit) -> Bool {
        return a.hit == b.hit && a.time == b.time && a.collider == b.collider &&
            a.entity.index == b.entity.index && a.entity.generation == b.entity.generation &&
            a.normal.x == b.normal.x && a.normal.y == b.normal.y && a.normal.z == b.normal.z &&
            ak_world_cells_equal(a.point.cell,b.point.cell) && a.point.x == b.point.x &&
            a.point.y == b.point.y && a.point.z == b.point.z;
    }

    fn probe_query_compare(w: &mut AkPhysicsWorld, ref_: &mut AkPhysicsWorld, origin: AkWorldPosition) -> I32 {
        let none: AkVec3 = zero<AkVec3>();
        let axis: AkVec3 = AkVec3(1.0,0.0,0.0);
        let ray: AkVec3 = AkVec3(12.0,0.0,0.0);
        let a: AkPhysicsHit = ak_physics_raycast(&*w,origin,axis,12.0,14);
        let b: AkPhysicsHit = ak_physics_raycast(&*ref_,origin,axis,12.0,14);
        if !probe_query_same(a,b) { return 271; }
        let mut cursor: USize = 0;
        let mut overlaps: USize = 0;
        while cursor <= len(&w.colliders) {
            let left: AkPhysicsHit = ak_physics_query(&*w,origin,none,18.0,15,w.bodies[0].entity,0xffffffff,false,true,cursor);
            let right: AkPhysicsHit = ak_physics_query(&*ref_,origin,none,18.0,15,ref_.bodies[0].entity,0xffffffff,false,true,cursor);
            if !probe_query_same(left,right) { return 272; }
            if !left.hit { break; }
            if left.collider < cursor { return 273; }
            cursor = left.collider+1; overlaps = overlaps+1;
        }
        if overlaps <= 64 { return 274; }
        for i in 0..128 {
            let mut point: AkWorldPosition = ak_world_add_offset(origin,AkVec3(-11.0,cast<F32>(i%6)*0.4,
                cast<F32>(i%25)*0.4-0.5),1024.0);
            if i >= 123 { point = w.bodies[i-27].position; }
            let delta: AkVec3 = AkVec3(23.0,0.2,-0.3);
            let flags: U32 = cast<U32>(i%16);
            let radius: F32 = cast<F32>(i%4)*0.18;
            let mask: U32 = U32(0x80000001) | (U32(1) << cast<U32>(i%32));
            let skip: AkEntityId = AkEntityId(2,cast<U32>(7+i%2));
            let indexed: AkPhysicsHit = ak_physics_query(&*w,point,delta,radius,flags,skip,mask,i%3 == 0,false,i%5);
            let linear: AkPhysicsHit = ak_physics_query(&*ref_,point,delta,radius,flags,skip,mask,i%3 == 0,false,i%5);
            if !probe_query_same(indexed,linear) { return 275; }
        }
        for i in 0..3 {
            let mut travel: AkVec3 = ray;
            let mut point: AkWorldPosition = w.bodies[0].position;
            if i == 1 { point = w.bodies[2].position; travel = none; }
            if i == 2 { point = ak_world_add_offset(origin,AkVec3(-8.0,0.0,5.0),1024.0); }
            let src: AkPhysicsCollider = w.colliders[0];
            let x: AkPhysicsCapsuleSweep = ak_physics_sweep_except(&*w,src,point,travel,15,none,0.0,i);
            let y: AkPhysicsCapsuleSweep = ak_physics_sweep_except(&*ref_,src,point,travel,15,none,0.0,i);
            if !probe_query_same(x.value,y.value) || x.separation != y.separation || (i == 0 && !x.value.hit) { return 276; }
        }
        let mut first: USize = 0; let mut second: USize = 0;
        let source: AkPhysicsBody = w.bodies[0];
        let x: AkPhysicsHit = ak_physics_ccd_shape(w,0,source,ray,&mut first);
        let y: AkPhysicsHit = ak_physics_ccd_shape(ref_,0,source,ray,&mut second);
        if !x.hit || !probe_query_same(x,y) || first != 101 || first != second || w.stats.sweeps != ref_.stats.sweeps { return 277; }
        return 0;
    }

    fn probe_query_index() -> I32 {
        // Cross a cell boundary beyond the range of exactly representable double cell IDs.
        let origin: AkWorldPosition = AkWorldPosition(AkWorldCell(-9007199254740995,0,8400000000),511.75,0.0,-511.75);
        let mut w: AkPhysicsWorld = probe_query_world(origin);
        let mut ref_: AkPhysicsWorld = probe_query_world(origin);
        if len(&w.colliders) != 102 || len(&ref_.colliders) != 102 { return 278; }
        ak_query_begin(&mut w);
        if !w.query.active || w.query.tree.builds == 0 || ref_.query.active { return 279; }
        let builds: U64 = w.query.tree.builds; let refits: U64 = w.query.tree.refits;
        let dir: AkVec3 = AkVec3(1.0,0.0,0.0);
        let hit: AkPhysicsHit = ak_physics_raycast(&w,origin,dir,12.0,14);
        if !hit.hit || hit.collider != 1 || hit.time != 0.125 { return 280; }
        let before: I32 = probe_query_compare(&mut w,&mut ref_,origin);
        if before != 0 { return before; }
        w.bodies[1].position = w.bodies[100].position;
        ref_.bodies[1] = w.bodies[1];
        ak_query_body(&mut w,1);
        if ak_physics_raycast(&w,origin,dir,12.0,14).collider != 2 { return 281; }
        w.bodies[0].position = ak_world_add_offset(origin,AkVec3(-6.0,0.0,0.0),1024.0);
        ref_.bodies[0] = w.bodies[0];
        ak_query_body(&mut w,0);
        let moved: I32 = probe_query_compare(&mut w,&mut ref_,origin);
        if moved != 0 { return moved; }
        if w.query.tree.builds != builds || w.query.tree.refits <= refits { return 282; }
        ak_query_end(&mut w);
        if w.query.active { return 283; }
        // Out-of-scope direct writes must remain visible both before and after re-entry.
        w.bodies[1].position = w.bodies[2].position;
        ref_.bodies[1] = w.bodies[1];
        if !probe_query_same(hit,ak_physics_raycast(&w,origin,dir,12.0,14)) { return 284; }
        ak_query_begin(&mut w);
        let after: I32 = probe_query_compare(&mut w,&mut ref_,origin);
        ak_query_end(&mut w);
        if after != 0 { return after; }
        os_console(utf8_bytes("Indexed ray, sphere, overlap cursors, capsule, CCD and sparse refit parity passed\n"),false);
        return 0;
    }

    fn probe_sight_cache() -> I32 {
        let mut scene: AkScene = zero<AkScene>();
        ai_plane(&mut scene,zero<AkNavSource>(),zero<AkVec3>(),0.0);
        let mut mesh: AkNavMesh = zero<AkNavMesh>();
        mesh.profile.height = 2.0;
        let mut m: AkMind = zero<AkMind>();
        m.id = AkEntityId(1,1); m.target = AkEntityId(2,1); m.agent = ak_agent_default();
        let goal: AkVec3 = AkVec3(0.0,0.0,12.0);
        let mut map: AkSightMap = zero<AkSightMap>();
        let mut probe: AkSightProbe = zero<AkSightProbe>();
        for i in 0..32 {
            let mut b: AkPhysicsBody = zero<AkPhysicsBody>();
            b.entity = AkEntityId(cast<U32>(i+3),1); b.flags = 1; b.mass = 1.0;
            b.position = ak_world_add_offset(mesh.origin,AkVec3(5.0+cast<F32>(i),1.5,6.0),1024.0);
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.kind = 1; c.body = i; c.flags = 1; c.extent = AkVec3(0.5,0.5,0.5);
            if !ak_physics_add_body(&mut scene.physics,b) || !ak_physics_add_collider(&mut scene.physics,c) { return 285; }
            let shape: AkPhysicsShape = ak_physics_shape(b,c,AkVec3(40.0+cast<F32>(i),1.5,6.0));
            push(&mut mesh.volumes,AkNavVolume(shape,0.0,0));
        }
        ak_query_begin(&mut scene.physics);
        ak_sight_prepare(&mut map,&mesh);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.rays != 1 ||
            probe.stats.candidates != 0 || probe.stats.volumes != 0 { return 286; }
        scene.physics.bodies[1].position.z = 3.0;
        ak_query_body(&mut scene.physics,1);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.hits != 1 { return 287; }
        // The previous winner leaving the ray is as significant as a new arrival.
        scene.physics.bodies[0].position.x = 0.0;
        ak_query_body(&mut scene.physics,0);
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.memo.winner != 1 { return 288; }
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.hits != 2 { return 289; }
        scene.physics.bodies[0].position.x = 8.0;
        ak_query_body(&mut scene.physics,0);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.rays != 3 { return 290; }
        scene.physics.bodies[0].position.x = 0.0; scene.physics.colliders[0].flags = 3;
        ak_query_body(&mut scene.physics,0);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.hits != 3 { return 291; }
        scene.physics.colliders[0].flags = 5;
        ak_query_body(&mut scene.physics,0);
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.rays != 4 { return 292; }
        m.target = scene.physics.bodies[0].entity;
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) { return 293; }
        m.target.generation = 2;
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.rays != 6 { return 294; }
        if ak_ai_visibility(&scene,&mesh,&m,goal,5.0,&map,&mut probe) { return 295; }
        scene.world.entities[0].transform.value.rotation.y = 180.0;
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) { return 296; }
        scene.world.entities[0].transform.value.rotation.y = 0.0;
        mesh.volumes[0].shape.box_.center.x = 0.0;
        ak_sight_prepare(&mut map,&mesh);
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || !probe.memo.wall || probe.stats.rays != 6 { return 297; }
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.hits != 4 { return 298; }
        mesh.volumes[0].cost = 2.0;
        ak_sight_prepare(&mut map,&mesh);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) || probe.stats.rays != 7 { return 299; }
        // A hole moves without changing either the number of fragments or their volume.
        m.target = AkEntityId(2,1);
        let mut cut: AkCutVolume = zero<AkCutVolume>();
        cut.initial = 4; cut.remaining = 1;
        push(&mut cut.blocks,AkCutBlock(zero<AkVec3>(),AkVec3(0.1,0.1,0.1)));
        push(&mut scene.physics.cuts,move cut);
        scene.physics.colliders[0].cut = 1;
        ak_query_body(&mut scene.physics,0);
        if ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) { return 300; }
        ak_query_end(&mut scene.physics);
        scene.physics.cuts[0].blocks[0].center.x = 0.35;
        ak_query_begin(&mut scene.physics);
        if !ak_ai_visibility(&scene,&mesh,&m,goal,20.0,&map,&mut probe) { return 301; }
        ak_query_end(&mut scene.physics);
        return 0;
    }

    fn main() -> I32 {
        let sight: I32 = probe_sight_cache();
        if sight != 0 { return sight; }
        let queries: I32 = probe_query_index();
        if queries != 0 { return queries; }
        let tuning: I32 = probe_ai_tuning();
        if tuning != 0 { return tuning; }
        let bodies: I32 = probe_batch_bodies(0);
        if bodies != 0 { return bodies; }
        let parallel_bodies: I32 = probe_batch_bodies(4);
        if parallel_bodies != 0 { return parallel_bodies; }
        let parallel: I32 = probe_ai_batch();
        if parallel != 0 { return parallel; }
        let schedule: I32 = probe_sim_lod();
        if schedule != 0 { return schedule; }
        let debt: I32 = probe_sim_debt();
        if debt != 0 { return debt; }
        let saved: I32 = probe_sim_save();
        if saved != 0 { return saved; }
        os_console(utf8_bytes("Simulation LOD, active time, tier hysteresis, deadlines and SLD1 passed\n"),false);
        let runtime4: I32 = probe_route_runtime4();
        if runtime4 != 0 { return runtime4; }
        let hpa: I32 = probe_hpa4();
        if hpa != 0 { return hpa; }
        let flow_: I32 = probe_flow4();
        if flow_ != 0 { return flow_; }
        let stream: I32 = probe_tile_stream();
        if stream != 0 { return stream; }
        let actors: I32 = probe_tile_actors();
        if actors != 0 { return actors; }
        os_console(utf8_bytes("Tiled navigation, seam costs, streaming pressure, route versions and save restore passed\n"),false);
        let geometry: I32 = probe_tile_geometry();
        if geometry != 0 { return geometry; }
        let n: I32 = probe_nav();
        if n != 0 { return n; }
        let mut app: AkEditor = zero<AkEditor>();
        let g: I32 = probe_graph(&mut app);
        if g != 0 { return g; }
        let a: I32 = probe_reactive();
        if a != 0 { return a; }
        let crowd: I32 = probe_passing();
        if crowd != 0 { return crowd; }
        let regions: I32 = probe_sim_regions();
        if regions != 0 { return regions; }
        let agents: I32 = probe_sim_ai();
        if agents != 0 { return agents; }
        let physics: I32 = probe_sim_physics();
        if physics != 0 { return physics; }
        let pool: I32 = probe_sim_pool();
        if pool != 0 { return pool; }
        let scale: I32 = probe_sim_scale();
        if scale != 0 { return scale; }
        os_console(utf8_bytes("Simulation regions, AI, physics, independent hysteresis and AKSAVE01 passed\n"),false);
        os_console(utf8_bytes("NavMesh layers, slope, clearance, A*, terrain, costs, graph gestures and undo passed\n"),false);
        return 0;
    }
}
