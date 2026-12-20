module ak.level_runtime
import ak.flow
import ak.pause
import ak.residency

native {
    record AkLevelStage repr(C) {
        serial: U64; game: AkGameState; media: AkMediaState; state: AkResidency; position: AkWorldPosition;
    }

    fn ak_level_stream(f: &mut AkFlow, stage: &mut AkLevelStage, source: &AkAssetSource, wait: Bool) -> Unit {
        while f.phase == 4 {
            ak_residency_update(&mut stage.state,source,&f.data_.scene.world,stage.position,wait);
            if stage.state.issue.status != 0 {
                let issue: &AkRenderIssue = &stage.state.issue;
                ak_flow_fail(f,issue.status,issue.offset,ak_text_copy(slice(&issue.path,0,len(&issue.path))));
                return;
            }
            if !stage.state.waiting && !stage.state.grid.stats.limited && !stage.state.refresh && stage.state.stream.stats.in_flight == 0 {
                ak_flow_ready(f); return;
            }
            let done: U64 = stage.state.stream.stats.loaded;
            let count: U64 = cast<U64>(len(&stage.state.stream.jobs));
            if count > 0 && done <= count {
                let progress: U32 = 80+cast<U32>(done*18/count);
                if progress > f.progress { f.progress = progress; }
            }
            if !wait { return; }
        }
    }

    fn ak_level_pump(f: &mut AkFlow, stage: &mut AkLevelStage, source: &mut AkAssetSource, settings: &AkProjectSettings,
        scripts: Slice<U8>, shipped: Bool, strict: Bool, wait: Bool) -> Unit {
        if stage.serial != f.serial { *stage = zero<AkLevelStage>(); stage.serial = f.serial; }
        ak_flow_poll(f,&*source,strict,wait);
        if f.phase == 3 {
            if !ak_flow_prepare(f,source,scripts,&mut stage.game,&mut stage.media) { return; }
            if shipped { stage.game.host.poll_at = U64(18446744073709551615); }
            stage.state = ak_residency_create(&f.data_.scene.world,settings);
            let camera: AkRasterCamera = ak_shot_camera(&f.data_.scene.world,1,1,settings.reversed_z,0.0);
            stage.position = camera.position;
            f.progress = 80; f.phase = 4;
        }
        if f.phase == 4 { ak_level_stream(f,stage,&*source,wait); }
    }

    // Only the simulation thread can enter a prepared level, between fixed steps.
    fn ak_level_exchange(f: &mut AkFlow, stage: &mut AkLevelStage, scene: &mut AkScene, game: &mut AkGameState,
        media: &mut AkMediaState, state: &mut AkResidency, images: &mut AkRenderStore, preferences: &AkPreferences) -> Bool {
        if f.phase != 5 || f.mode != 2 || stage.serial != f.serial { return false; }
        if !ak_scripts_close(game,scene) { return false; }
        stage.media.mixer.live = media.mixer.live;
        stage.media.mixer.record_ = media.mixer.record_;
        if media.mixer.record_ { stage.media.fraction = media.fraction; }
        ak_preferences_mixer(preferences,&mut stage.media.mixer);
        *game = move stage.game;
        *media = move stage.media;
        *state = move stage.state;
        stage.game = zero<AkGameState>(); stage.media = zero<AkMediaState>(); stage.state = zero<AkResidency>();
        *scene = move f.data_.scene;
        *images = zero<AkRenderStore>();
        images.library.textures = move f.data_.textures;
        images.library.ui_images = move f.data_.images;
        f.data_.scene = zero<AkScene>(); f.data_.textures = buffer<AkTexture>(0); f.data_.images = buffer<USize>(0);
        ak_flow_enter(f);
        return true;
    }

    fn ak_level_commit(f: &mut AkFlow, stage: &mut AkLevelStage, scene: &mut AkScene, game: &mut AkGameState,
        media: &mut AkMediaState, state: &mut AkResidency, images: &mut AkRenderStore, user: &mut AkPlayerUser, dt: F64) -> Bool {
        let key: U64 = f.data_.hash ^ bits(dt);
        if !ak_level_exchange(f,stage,scene,game,media,state,images,&user.preferences) { return false; }
        ak_user_level(user,key);
        user.scene_path = ak_flow_path(&*f,f.current);
        return true;
    }

    fn ak_player_track_game(state: &mut AkResidency, scene: &AkScene, game: &AkGameState) -> Unit {
        for i in 0..len(&game.pools.changed) { ak_partition_track(&mut state.grid,&scene.world,game.pools.changed[i]); }
        for j in 0..len(&scene.world.tree) {
            let key: U32 = scene.world.tree[j];
            if scene.world.entities[cast<USize>(key)-1].family.moved {
                ak_partition_track(&mut state.grid,&scene.world,AkEntityId(key,scene.world.slots[cast<USize>(key)-1].generation));
            }
        }
        for i in 0..len(&game.host.instances) {
            if game.host.instances[i].moved { ak_partition_track(&mut state.grid,&scene.world,game.host.instances[i].id); }
        }
        for i in 0..len(&game.ai.minds) {
            if game.ai.minds[i].moved { ak_partition_track(&mut state.grid,&scene.world,game.ai.minds[i].id); }
        }
        for i in 0..len(&game.nodes) {
            let node: AkGameNode = game.nodes[i];
            if ak_ecs_row(&scene.world,node.id) == 0 { continue; }
            let pos: AkWorldPosition = ak_game_position(scene,node.id);
            if !ak_world_cells_equal(pos.cell,node.previous.cell) || pos.x != node.previous.x ||
                pos.y != node.previous.y || pos.z != node.previous.z {
                ak_partition_track(&mut state.grid,&scene.world,node.id);
            }
        }
        for i in 0..len(&game.channels) {
            let c: AkGameChannel = game.channels[i];
            if c.respawned { ak_partition_track(&mut state.grid,&scene.world,c.actor); }
        }
    }

    fn ak_player_stream_bodies(state: &mut AkResidency, scene: &AkScene) -> Unit {
        for i in 0..len(&scene.physics.bodies) {
            let body: AkPhysicsBody = scene.physics.bodies[i];
            if body.kind != 0 && ak_physics_enabled(body) {
                ak_partition_track(&mut state.grid,&scene.world,body.entity);
            }
        }
    }
}
