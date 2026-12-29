module ak.editor.document
import ak.scene
import ak.project
import ak.asset_render
import std.native_binary
import ak.asset_path

native {
    record AkEditState repr(C) {
        scene: AkScene;
        selected: AkEntityId;
        revision: U64;
        assets: U64;
    }
    record AkPackedLevel repr(C) { path: Buffer<U8>; bytes: Buffer<U8>; }
    record AkShotDelta repr(C) { camera: AkEntityId; value: AkShot; }
    record AkDocument repr(C) {
        copied_generation: U64; copied_slots: Buffer<USize>;
        resident_generation: U64; resident_start: U64; resident_end: U64;
        settings: Buffer<U8>; levels: Buffer<AkPackedLevel>;
        live: AkEditState;
        history: Buffer<AkEditState>;
        // 0 = whole scene, 1 = post, 2 = weather, 3 = post with LUT, 4 = camera shot.
        post_slots: Buffer<U8>; shot_slots: Buffer<AkShotDelta>;
        head: USize;
        cursor: USize;
        count: USize;
        next: U64;
        saved: U64;
        source_hash: U64;
        path: Buffer<U8>;
        root: Buffer<U8>;
        library: AkMeshLibrary;
        error: Buffer<U8>;
    }

    fn ak_edit_settings(doc: &AkDocument) -> Buffer<U8> {
        if len(&doc.settings) != 0 { return ak_edit_copy(&doc.settings); }
        let path: Slice<U8> = slice(&doc.path,0,len(&doc.path));
        let mut settings: Buffer<U8> = ak_text_copy(slice(&path,0,ak_settings_parent(path)));
        ak_text_append(&mut settings,utf8_bytes("project.aksettings"));
        return move settings;
    }

    fn ak_edit_copy(bytes: &Buffer<U8>) -> Buffer<U8> {
        return ak_text_copy(slice(bytes,0,len(bytes)));
    }

    fn ak_edit_equal(bytes: &Buffer<U8>, text: Slice<U8>) -> Bool {
        return ak_text_equal(slice(bytes,0,len(bytes)),text);
    }

    fn ak_edit_string(value: Slice<U8>) -> Bool {
        if len(value) == 0 { return false; }
        let mut offset: USize = 0;
        let mut content: Bool = false;
        while offset < len(value) {
            let item: Utf8Step = utf8_next(value,offset);
            if !item.valid || item.codepoint < 32 || item.codepoint == 127 { return false; }
            if item.codepoint != 32 { content = true; }
            offset = item.next;
        }
        return content;
    }

    fn ak_edit_fail(doc: &mut AkDocument, action: Utf8, name: Slice<U8>, code: I32) -> Bool {
        doc.error = ak_text_copy(utf8_bytes(action));
        if len(name) != 0 {
            push(&mut doc.error,U8(32));
            ak_text_append(&mut doc.error,name);
        }
        if code != 0 {
            ak_text_append(&mut doc.error,utf8_bytes(" ("));
            ak_text_signed(&mut doc.error,cast<I64>(code));
            push(&mut doc.error,U8(41));
        }
        return false;
    }

    fn ak_edit_entity_copy(e: &AkEntity) -> AkEntity {
        return ak_ecs_copy_entity(e);
    }

    record AkBodyChange repr(C) {
        enabled: Bool; remove: Bool; body: AkPhysicsBody; replace_shape: Bool;
        drop_shape: Bool; collider: AkPhysicsCollider;
        control: Bool; controller: AkCharacterController;
    }

    fn ak_edit_physics(dst: &mut AkScene, src: &AkScene, duplicate: AkEntityId, copy: AkEntityId) -> Bool {
        return ak_edit_rebuild_physics(dst,src,duplicate,copy,zero<AkBodyChange>());
    }

    // Rebuild dense physics indices after a deletion, including both ends of each constraint.
    fn ak_edit_rebuild_physics(dst: &mut AkScene, src: &AkScene, duplicate: AkEntityId, copy: AkEntityId,
        change: AkBodyChange) -> Bool {
        let physics: &AkPhysicsWorld = &src.physics;
        dst.physics.config = physics.config;
        let count: USize = len(&physics.bodies);
        let mut map_: Buffer<USize> = buffer<USize>(count);
        let copied: USize = ak_physics_body_slot(physics,duplicate);
        let edited: USize = ak_physics_body_slot(physics,change.body.entity);
        for i in 0..count {
            let mut body: AkPhysicsBody = physics.bodies[i];
            if change.enabled && i == edited {
                if change.remove { continue; }
                body = change.body;
            }
            if ak_ecs_row(&dst.world,body.entity) == 0 { continue; }
            if !ak_physics_add_body(&mut dst.physics,body) { return false; }
            map_[i] = len(&dst.physics.bodies);
        }
        if change.enabled && edited == count && !change.remove {
            if !ak_physics_add_body(&mut dst.physics,change.body) { return false; }
        }
        let extra: USize = len(&dst.physics.bodies);
        if copied < count {
            let mut body: AkPhysicsBody = physics.bodies[copied];
            body.entity = copy;
            if !ak_physics_add_body(&mut dst.physics,body) { return false; }
        }
        let mut replaced: Bool = false;
        for i in 0..len(&physics.colliders) {
            let mut collider: AkPhysicsCollider = physics.colliders[i];
            let body: USize = collider.body;
            if map_[body] == 0 { continue; }
            if change.enabled && change.replace_shape && body == edited && !replaced {
                replaced = true;
                if change.drop_shape { continue; }
                collider = change.collider;
            }
            collider.cut = 0;
            collider.body = map_[body]-1;
            if !ak_physics_add_collider(&mut dst.physics,collider) { return false; }
            if body == copied {
                collider.body = extra;
                if !ak_physics_add_collider(&mut dst.physics,collider) { return false; }
            }
        }
        if change.enabled && change.replace_shape && !change.drop_shape && !replaced && !change.remove {
            let mut collider: AkPhysicsCollider = change.collider;
            collider.body = ak_physics_body_slot(&dst.physics,change.body.entity);
            if !ak_physics_add_collider(&mut dst.physics,collider) { return false; }
        }
        for i in 0..len(&physics.constraints) {
            let mut joint: AkPhysicsDistance = physics.constraints[i];
            if map_[joint.a] == 0 || map_[joint.b] == 0 { continue; }
            joint.a = map_[joint.a]-1;
            joint.b = map_[joint.b]-1;
            if !ak_physics_add_distance(&mut dst.physics,joint) { return false; }
        }
        for i in 0..len(&src.characters.controllers) {
            let c: AkCharacterController = src.characters.controllers[i];
            if map_[c.body] == 0 || (change.control && c.body == edited) { continue; }
            if !ak_character_add(&mut dst.characters,&mut dst.physics,map_[c.body]-1,c.flags,c.config,c.desired) { return false; }
            if c.body == copied && !ak_character_add(&mut dst.characters,&mut dst.physics,extra,c.flags & U32(1),c.config,c.desired) {
                return false;
            }
        }
        if change.control && change.controller.flags != 0 {
            let at: USize = ak_physics_body_slot(&dst.physics,change.body.entity);
            let c: AkCharacterController = change.controller;
            if !ak_character_add(&mut dst.characters,&mut dst.physics,at,c.flags,c.config,c.desired) { return false; }
        }
        ak_physics_sync_transforms(&mut dst.physics,&dst.world);
        return true;
    }

    fn ak_edit_branch(current: &AkEditState) -> AkEditState {
        let mut next: AkEditState = zero<AkEditState>();
        next.selected = current.selected;
        next.assets = current.assets;
        next.scene.name = ak_edit_copy(&current.scene.name);
        let world: &AkWorld = &current.scene.world;
        {
            let dst: &mut AkWorld = &mut next.scene.world;
            dst.free_head = world.free_head;
            dst.navigation = world.navigation; dst.nav_tiles = world.nav_tiles; dst.routing = world.routing; dst.sim_policy = world.sim_policy;
            for i in 0..len(&world.nav_agents) { push(&mut dst.nav_agents,world.nav_agents[i]); }
            for i in 0..len(&world.regions) { push(&mut dst.regions,world.regions[i]); }
            for i in 0..len(&world.decals) { push(&mut dst.decals,world.decals[i]); }
            for i in 0..len(&world.trails) { push(&mut dst.trails,world.trails[i]); }
            dst.sequence = world.sequence; dst.buses = world.buses;
            dst.ui_revision = world.ui_revision;
            resize(&mut dst.widgets,len(&world.widgets));
            for i in 0..len(&world.widgets) { dst.widgets[i] = world.widgets[i]; }
            dst.weather = world.weather;
            dst.post = world.post;
            dst.lut.edge = world.lut.edge; dst.lut.low = world.lut.low; dst.lut.high = world.lut.high;
            resize(&mut dst.lut.colors,len(&world.lut.colors));
            for i in 0..len(&world.lut.colors) { dst.lut.colors[i] = world.lut.colors[i]; }
            resize(&mut dst.slots,len(&world.slots));
            resize(&mut dst.order,len(&world.order));
            resize(&mut dst.tree,len(&world.tree));
            for i in 0..len(&world.tree) { dst.tree[i] = world.tree[i]; }
            resize(&mut dst.entities,len(&world.entities));
            for i in 0..len(&world.slots) { dst.slots[i] = world.slots[i]; }
            for i in 0..len(&world.order) {
                let index: U32 = world.order[i];
                dst.order[i] = index;
                let at: USize = cast<USize>(index)-1;
                dst.entities[at] = ak_edit_entity_copy(&world.entities[at]);
            }
        }
        return move next;
    }

    fn ak_edit_assets(world: &AkWorld, root: &Buffer<U8>, library: &mut AkMeshLibrary, error: &mut Buffer<U8>) -> Bool {
        let mut source: AkAssetSource = ak_asset_source_open(slice(root,0,len(root)),utf8_bytes(""));
        let loaded: AkRenderStore = ak_render_load(world,&mut source);
        if loaded.issue.status != 0 {
            let code: I32 = loaded.issue.status;
            let mut reason: Utf8 = "Cannot load asset ";
            if code == 2 || code == 3 { reason = "Missing dependency in Assets. Reimport with its siblings "; }
            if code == -14 { reason = "Invalid or external asset path "; }
            if code == -15 { reason = "Invalid OBJ geometry "; }
            if code == -16 { reason = "Invalid MTL syntax "; }
            if code == -17 { reason = "No matching newmtl for usemtl "; }
            if code == -19 { reason = "Cannot decode image or validate mesh "; }
            if code == -20 { reason = "Unsupported texture. Export to PNG "; }
            if code == -45 { reason = "Unsupported or malformed FBX "; }
            if code == -46 { reason = "Check FBX base color textures "; }
            if code == -48 { reason = "Invalid TreeGen TGE1 model "; }
            if code == -49 { reason = "Plants require a static mesh without skin weights "; }
            if code == -47 { reason = "Invalid FBX geometry "; }
            *error = ak_text_copy(utf8_bytes(reason));
            ak_text_append(error,slice(&loaded.issue.path,0,len(&loaded.issue.path)));
            ak_text_append(error,utf8_bytes(" ("));
            ak_text_signed(error,cast<I64>(loaded.issue.status));
            push(error,U8(41));
            return false;
        }
        *library = move loaded.library;
        return true;
    }

    fn ak_edit_exchange(a: &mut AkEditState, b: &mut AkEditState) -> Unit {
        let old: AkEditState = AkEditState(move a.scene,a.selected,a.revision,a.assets);
        a.scene = move b.scene;
        a.selected = b.selected;
        a.revision = b.revision;
        a.assets = b.assets;
        b.scene = move old.scene;
        b.selected = old.selected;
        b.revision = old.revision;
        b.assets = old.assets;
    }

    fn ak_edit_dirty(doc: &AkDocument) -> Bool { return doc.live.revision != doc.saved; }

    fn ak_edit_history(doc: &mut AkDocument, redo: Bool) -> Bool {
        if doc.cursor > doc.count || doc.count > len(&doc.history) { return false; }
        let mut index: USize = doc.cursor;
        if redo {
            if index >= doc.count { return false; }
        } else {
            if index == 0 { return false; }
            index = index-1;
        }
        let slot: USize = (doc.head+index)%len(&doc.history);
        // Reciprocal deltas share the hierarchy. Swap only the fields owned
        // by the edit, since selection can change between undo and redo.
        if slot < len(&doc.post_slots) && doc.post_slots[slot] != 0 {
            let delta: &mut AkEditState = &mut doc.history[slot];
            let revision: U64 = doc.live.revision;
            let selected: AkEntityId = doc.live.selected;
            let kind: U8 = doc.post_slots[slot];
            if kind == 1 || kind == 3 {
                let p: AkPost = doc.live.scene.world.post;
                doc.live.scene.world.post = delta.scene.world.post;
                delta.scene.world.post = p;
                if kind == 3 {
                    let lut: AkColorLut = move doc.live.scene.world.lut;
                    doc.live.scene.world.lut = move delta.scene.world.lut;
                    delta.scene.world.lut = move lut;
                }
            } else if kind == 2 {
                let w: AkWeather = doc.live.scene.world.weather;
                doc.live.scene.world.weather = delta.scene.world.weather;
                delta.scene.world.weather = w;
            } else if kind == 4 && slot < len(&doc.shot_slots) {
                let id: AkEntityId = doc.shot_slots[slot].camera;
                if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
                let at: USize = cast<USize>(id.index)-1;
                let shot: AkShot = doc.live.scene.world.entities[at].shot;
                doc.live.scene.world.entities[at].shot = doc.shot_slots[slot].value;
                doc.shot_slots[slot].value = shot;
            } else { return false; }
            doc.live.selected = delta.selected;
            doc.live.revision = delta.revision;
            delta.selected = selected;
            delta.revision = revision;
            doc.cursor = index;
            if redo { doc.cursor = index+1; }
            return true;
        }
        // Paste only appends bindings. The same resident table covers the entire undo interval.
        let prior: U64 = doc.history[slot].assets;
        let reuse: Bool = doc.resident_generation != 0 && doc.library.generation == doc.resident_generation &&
            doc.live.assets >= doc.resident_start && doc.live.assets <= doc.resident_end &&
            prior >= doc.resident_start && prior <= doc.resident_end;
        if !reuse && doc.live.assets != prior &&
            !ak_edit_assets(&doc.history[slot].scene.world,&doc.root,&mut doc.library,&mut doc.error) { return false; }
        ak_edit_exchange(&mut doc.live,&mut doc.history[slot]);
        doc.cursor = index;
        if redo { doc.cursor = index+1; }
        return true;
    }

    fn ak_edit_commit(doc: &mut AkDocument, candidate: AkEditState, rebind: Bool) -> Bool {
        if len(&doc.history) == 0 { return ak_edit_fail(doc,"No active scene history",utf8_bytes(""),0); }
        let mut next: AkEditState = move candidate;
        for i in 0..len(&next.scene.world.entities) {
            let item: &mut AkEntity = &mut next.scene.world.entities[i];
            if item.modules == 0 { continue; }
            if (item.components & U32(64)) == 0 { item.modules = item.modules & ~U32(32); }
            if (item.components & U32(16)) == 0 { item.modules = item.modules & ~U32(262272); }
            if item.widget.kind == 0 { item.modules = item.modules & ~U32(8192); }
            if item.life.profile.capacity == 0 { item.modules = item.modules & ~U32(65536); }
            if item.health.maximum == 0.0 { item.modules = item.modules & ~U32(16384); }
            if item.weapon.magazine == 0 { item.modules = item.modules & ~U32(32768); }
            if item.script.kind == 0 { item.modules = item.modules & ~U32(512); }
            if item.emitter.mode == 0 { item.modules = item.modules & ~U32(256); }
            if !item.surface.enabled { item.modules = item.modules & ~U32(64); }
            if len(&item.behaviours) == 0 { item.modules = item.modules & ~U32(131072); }
            if (item.modules & U32(1024)) != 0 {
                let key: USize = i+1;
                if key >= len(&next.scene.physics.entity_to_body) || next.scene.physics.entity_to_body[key] == 0 { item.modules = item.modules & ~U32(1024); }
            }
        }
        if !ak_break_validate(&next.scene) { return ak_edit_fail(doc,"Disable Break before changing the static primitive or its fitted collider",utf8_bytes(""),0); }
        if !ak_pool_validate(&next.scene) { return ak_edit_fail(doc,"Check pool limit, health response and fragment pool links",utf8_bytes(""),0); }
        if rebind && !ak_edit_assets(&next.scene.world,&doc.root,&mut doc.library,&mut doc.error) { return false; }
        doc.next = doc.next + 1;
        next.revision = doc.next;
        if rebind { next.assets = doc.next; }
        let slot: USize = ak_edit_reserve_history(doc,0);
        doc.history[slot] = move doc.live;
        doc.live = move next;
        return true;
    }

    fn ak_edit_reserve_history(doc: &mut AkDocument, kind: U8) -> USize {
        let capacity: USize = len(&doc.history);
        if len(&doc.post_slots) != capacity { resize(&mut doc.post_slots,capacity); }
        for i in doc.cursor..doc.count { doc.history[(doc.head+i)%capacity] = zero<AkEditState>(); }
        if doc.cursor == capacity {
            doc.head = (doc.head+1)%capacity;
            doc.cursor = doc.cursor-1;
        }
        let slot: USize = (doc.head+doc.cursor)%capacity;
        doc.post_slots[slot] = kind;
        doc.cursor = doc.cursor+1;
        doc.count = doc.cursor;
        return slot;
    }

    fn ak_edit_delta(doc: &mut AkDocument, kind: U8) -> USize {
        let slot: USize = ak_edit_reserve_history(doc,kind);
        let mut delta: AkEditState = zero<AkEditState>();
        delta.selected = doc.live.selected;
        delta.revision = doc.live.revision;
        delta.assets = doc.live.assets;
        doc.history[slot] = move delta;
        doc.next = doc.next+1;
        doc.live.revision = doc.next;
        return slot;
    }

    fn ak_edit_post_commit(doc: &mut AkDocument, p: AkPost) -> Bool {
        if !ak_post_valid(p) || len(&doc.history) == 0 {
            return ak_edit_fail(doc,"Invalid post-processing value",utf8_bytes(""),0);
        }
        let slot: USize = ak_edit_delta(doc,1);
        doc.history[slot].scene.world.post = doc.live.scene.world.post;
        doc.live.scene.world.post = p;
        return true;
    }

    fn ak_edit_weather_commit(doc: &mut AkDocument, w: AkWeather) -> Bool {
        if !ak_weather_valid(w) || len(&doc.history) == 0 {
            return ak_edit_fail(doc,"Environment value out of range",utf8_bytes(""),0);
        }
        let slot: USize = ak_edit_delta(doc,2);
        doc.history[slot].scene.world.weather = doc.live.scene.world.weather;
        doc.live.scene.world.weather = w;
        return true;
    }

    fn ak_edit_lut_commit(doc: &mut AkDocument, p: AkPost, lut: AkColorLut) -> Bool {
        if !ak_post_valid(p) || len(&doc.history) == 0 || (lut.edge != 0 && !ak_lut_valid(&lut)) ||
            (lut.edge == 0 && len(&lut.colors) != 0) {
            return ak_edit_fail(doc,"Invalid color correction",utf8_bytes(""),0);
        }
        let slot: USize = ak_edit_delta(doc,3);
        doc.history[slot].scene.world.post = doc.live.scene.world.post;
        doc.history[slot].scene.world.lut = move doc.live.scene.world.lut;
        doc.live.scene.world.post = p;
        doc.live.scene.world.lut = move lut;
        return true;
    }

    fn ak_edit_shot_commit(doc: &mut AkDocument, value: AkShot) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if len(&doc.history) == 0 || !ak_shot_valid(value) || ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        if len(&doc.shot_slots) != len(&doc.history) { resize(&mut doc.shot_slots,len(&doc.history)); }
        let slot: USize = ak_edit_delta(doc,4);
        doc.shot_slots[slot] = AkShotDelta(id,doc.live.scene.world.entities[at].shot);
        doc.live.scene.world.entities[at].shot = value;
        return true;
    }

    fn ak_edit_apply(doc: &mut AkDocument, candidate: AkEditState, rebind: Bool, duplicate: Bool) -> Bool {
        let mut next: AkEditState = move candidate;
        let mut source: AkEntityId = zero<AkEntityId>();
        if duplicate { source = doc.live.selected; }
        if !ak_tree_build(&mut next.scene.world) || ak_tree_sync(&mut next.scene.world) < 0 {
            return ak_edit_fail(doc,"Invalid hierarchy or singular parent transform",utf8_bytes(""),0);
        }
        if !ak_edit_physics(&mut next.scene,&doc.live.scene,source,next.selected) {
            return ak_edit_fail(doc,"Invalid physics component",utf8_bytes(""),0);
        }
        return ak_edit_commit(doc,move next,rebind);
    }

    fn ak_edit_digest(bytes: &Buffer<U8>) -> U64 {
        return ak_asset_hash(slice(bytes,0,len(bytes)),U64(14695981039346656037));
    }

    fn ak_edit_new(doc: &mut AkDocument, canvas: Bool) -> Bool {
        let mut scene: AkScene = AkScene(ak_text_copy(utf8_bytes("Untitled")),zero<AkWorld>(),ak_physics_default(),zero<AkCharacterSystem>());
        let id: AkEntityId = ak_ecs_create(&mut scene.world,buffer<U8>(0));
        if id.index == 0 { return false; }
        let mut camera: AkEntity = zero<AkEntity>();
        ak_ecs_set_transform(&mut camera,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_ecs_set_camera(&mut camera,AkEntityCamera(60.0,0.05,1000.0,true));
        ak_ecs_set_bounds(&mut camera,AkVec3(-0.25,-0.18,-0.35),AkVec3(0.25,0.18,0.35));
        if canvas {
            if !ak_ecs_set_camera2d(&mut camera,10.0) { return false; }
            scene.physics.config.gravity = zero<AkVec3>();
        } else {
            ak_edit_position(&mut camera,ak_world_make(0.0,0.0,-6.0,1024.0));
            let sun: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("DirectionalLight")));
            if sun.index == 0 { return false; }
            let light: &mut AkEntity = &mut scene.world.entities[cast<USize>(sun.index)-1];
            ak_ecs_set_transform(light,AkEulerTransform(AkVec3(2.0,4.0,-2.0),AkVec3(40.0,30.0,0.0),AkVec3(1.0,1.0,1.0)));
            ak_ecs_set_light(light,AkEntityLight(0,2.5,AkVec3(1.0,0.96,0.86),10.0,20.0,35.0));
        }
        camera.name = ak_text_copy(utf8_bytes("Camera"));
        scene.world.entities[cast<USize>(id.index)-1] = move camera;
        if !ak_edit_assets(&scene.world,&doc.root,&mut doc.library,&mut doc.error) { return false; }
        doc.live = AkEditState(move scene,id,1,1);
        doc.next = 1;
        resize(&mut doc.history,64);
        return true;
    }

    fn ak_edit_legacy_plant(p: &AkEntity) -> Bool {
        if p.family.parent.index != 0 || p.family.children != 0 || (p.components & U32(51)) != p.components ||
            !p.surface.enabled || p.surface.roughness != 0.84 || len(&p.behaviours) != 0 || len(&p.prefab) != 0 ||
            p.script.kind != 0 || len(&p.keys) != 0 || len(&p.maps) != 0 || len(&p.shader) != 0 ||
            !ak_edit_equal(&p.mesh.material,utf8_bytes("builtin:default")) { return false; }
        let mut i: USize = 0;
        if ak_edit_equal(&p.mesh.mesh,utf8_bytes("builtin:grass")) && len(&p.name) >= 9 &&
            ak_text_equal(slice(&p.name,0,6),utf8_bytes("Grass_")) { i = 6; }
        if ak_edit_equal(&p.mesh.mesh,utf8_bytes("builtin:pine")) && len(&p.name) >= 8 &&
            ak_text_equal(slice(&p.name,0,5),utf8_bytes("Pine_")) { i = 5; }
        if i == 0 { return false; }
        for j in 0..2 {
            let at: USize = i;
            while i < len(&p.name) && p.name[i] >= 48 && p.name[i] <= 57 { i = i+1; }
            if i == at { return false; }
            if j == 0 {
                if i == len(&p.name) || p.name[i] != 95 { return false; }
                i = i+1;
            }
        }
        return i == len(&p.name);
    }

    // Older scatter tools produced unparented meshes. Only adopt an unambiguous surface hit.
    fn ak_edit_adopt_plants(scene: &mut AkScene) -> Bool {
        let w: &mut AkWorld = &mut scene.world;
        let mut tiles: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        for i in 0..len(&w.order) {
            let id: AkEntityId = ak_ecs_id_at(&*w,i);
            if w.entities[cast<USize>(id.index)-1].terrain.cells != 0 { push(&mut tiles,id); }
        }
        if len(&tiles) == 0 { return true; }
        let mut changed: Bool = false;
        for i in 0..len(&w.order) {
            let slot: USize = cast<USize>(w.order[i])-1;
            if !ak_edit_legacy_plant(&w.entities[slot]) ||
                ak_physics_body_slot(&scene.physics,ak_ecs_id_at(&*w,i)) < len(&scene.physics.bodies) { continue; }
            let point: AkWorldPosition = ak_ecs_position(&w.entities[slot]);
            let mut owner: AkEntityId = zero<AkEntityId>();
            for j in 0..len(&tiles) {
                let ground: &AkEntity = &w.entities[cast<USize>(tiles[j].index)-1];
                let t: AkEulerTransform = ground.transform.value;
                if !ak_tree_valid_scale(t.scale) || ground.family.depth >= 256 { continue; }
                let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
                let local: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),ak_world_relative(point,ak_ecs_position(ground),1024.0));
                let hit: AkTerrainPoint = ak_terrain_sample(&ground.terrain,local.x/t.scale.x,local.z/t.scale.z);
                if !hit.hit || abs(local.y-hit.p.y*t.scale.y) > 0.002 { continue; }
                if owner.index != 0 { owner = zero<AkEntityId>(); break; }
                owner = tiles[j];
            }
            if owner.index == 0 { continue; }
            w.entities[slot].family.parent = owner;
            w.entities[slot].family.detail = 1;
            changed = true;
        }
        return !changed || (ak_tree_build(w) && ak_tree_sync(w) >= 0);
    }

    fn ak_document_read(doc: &mut AkDocument) -> Bool {
        let file: OsRead = os_file_read(slice(&doc.path,0,len(&doc.path)),536870912);
        if file.status != 0 { return ak_edit_fail(doc,"Scene read failed",utf8_bytes(""),file.status); }
        let mut parsed: AkSceneLoad = ak_scene_parse_mode(slice(&file.bytes,0,len(&file.bytes)),true);
        if parsed.status != 0 {
            let mut location: Buffer<U8> = buffer<U8>(0);
            ak_text_unsigned(&mut location,cast<U64>(parsed.offset));
            return ak_edit_fail(doc,"Invalid scene at byte",slice(&location,0,len(&location)),parsed.status);
        }
        let header: AkSceneHeader = ak_scene_read_header(slice(&file.bytes,0,len(&file.bytes)));
        if header.version < 29 && !ak_edit_adopt_plants(&mut parsed.scene) { return ak_edit_fail(doc,"Cannot bind terrain plants",utf8_bytes(""),0); }
        let selected: AkEntityId = ak_tree_owner(&parsed.scene.world,ak_ecs_id_at(&parsed.scene.world,0));
        let next: AkEditState = AkEditState(move parsed.scene,selected,0,0);
        if doc.next == 0 {
            if !ak_edit_assets(&next.scene.world,&doc.root,&mut doc.library,&mut doc.error) { return false; }
            doc.live = move next;
            doc.next = 1;
            doc.live.revision = 1;
            doc.live.assets = 1;
            resize(&mut doc.history,64);
        } else if !ak_edit_commit(doc,move next,true) { return false; }
        doc.saved = doc.live.revision;
        doc.source_hash = ak_edit_digest(&file.bytes);
        return true;
    }

    fn ak_edit_save(doc: &mut AkDocument, path: Slice<U8>) -> Bool {
        let mut output: Buffer<U8> = buffer<U8>(0);
        let mut status: I32 = ak_scene_encode(&doc.live.scene,&mut output);
        if status == 0 { status = os_file_write_atomic(path,slice(&output,0,len(&output))); }
        if status != 0 { return ak_edit_fail(doc,"Scene save failed",path,status); }
        doc.source_hash = ak_edit_digest(&output);
        doc.path = ak_text_copy(path);
        doc.saved = doc.live.revision;
        return true;
    }

    fn ak_edit_position(entity: &mut AkEntity, position: AkWorldPosition) -> Unit {
        let mut t: AkEulerTransform = entity.transform.value;
        t.position = ak_world_relative(position,zero<AkWorldPosition>(),1024.0);
        ak_ecs_set_transform(entity,t);
        ak_ecs_set_position(entity,position,true);
    }

    fn ak_edit_entity_name(kind: U32) -> Utf8 {
        if kind == 2 { return "Mesh"; }
        if kind == 3 { return "Camera"; }
        if kind == 4 { return "Light"; }
        if kind == 5 { return "Sprite"; }
        if kind == 6 { return "Camera2D"; }
        if kind == 7 { return "Particles2D"; }
        if kind == 8 { return "Particles3D"; }
        return "Entity";
    }

    fn ak_edit_unique_name(world: &AkWorld, base: Slice<U8>, suffix: U64) -> Buffer<U8> {
        let mut name: Buffer<U8> = ak_text_copy(base);
        let mut number: U64 = suffix;
        while true {
            resize(&mut name,len(base));
            if number != 0 {
                push(&mut name,U8(95));
                ak_text_unsigned(&mut name,number);
            }
            let mut used: Bool = false;
            for row in 0..len(&world.order) {
                let slot: USize = cast<USize>(world.order[row])-1;
                if ak_edit_equal(&world.entities[slot].name,slice(&name,0,len(&name))) { used = true; break; }
            }
            if !used { break; }
            number = number+1;
        }
        return move name;
    }

    fn ak_edit_create(doc: &mut AkDocument, kind: U32, point: AkWorldPosition, reference: Slice<U8>) -> Bool {
        if kind == 0 || kind > 8 || !ak_world_is_finite(point) { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes(ak_edit_entity_name(kind)),doc.next+1);
        let id: AkEntityId = ak_ecs_create(&mut next.scene.world,move name);
        if id.index == 0 { return false; }
        let slot: USize = cast<USize>(id.index)-1;
        ak_ecs_set_transform(&mut next.scene.world.entities[slot],AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_edit_position(&mut next.scene.world.entities[slot],point);
        let mut extents: AkVec3 = AkVec3(0.2,0.2,0.2);
        if kind == 2 {
            let mesh: AkEntityMesh = AkEntityMesh(ak_text_copy(reference),ak_text_copy(utf8_bytes("builtin:default")));
            ak_ecs_set_mesh(&mut next.scene.world.entities[slot],move mesh);
        } else if kind == 7 || kind == 8 {
            let mesh: AkEntityMesh = AkEntityMesh(ak_text_copy(utf8_bytes("builtin:plane")),ak_text_copy(reference));
            ak_ecs_set_mesh(&mut next.scene.world.entities[slot],move mesh);
            if kind == 7 && !ak_ecs_set_sprite(&mut next.scene.world.entities[slot],ak_sprite_default()) { return false; }
            let mut emitter: AkEmitter = ak_emitter_default();
            emitter.seed = id.index;
            next.scene.world.entities[slot].emitter = emitter;
        } else if kind == 5 {
            let mesh: AkEntityMesh = AkEntityMesh(ak_text_copy(utf8_bytes("builtin:plane")),ak_text_copy(reference));
            ak_ecs_set_mesh(&mut next.scene.world.entities[slot],move mesh);
            if !ak_ecs_set_sprite(&mut next.scene.world.entities[slot],ak_sprite_default()) { return false; }
        } else if kind == 3 || kind == 6 {
            let mut primary: Bool = true;
            for i in 0..len(&next.scene.world.order) {
                let at: USize = cast<USize>(next.scene.world.order[i])-1;
                if (next.scene.world.entities[at].components & 4) != 0 {
                    if kind == 6 { next.scene.world.entities[at].camera.primary = false; }
                    else { primary = false; break; }
                }
            }
            ak_ecs_set_camera(&mut next.scene.world.entities[slot],AkEntityCamera(60.0,0.05,1000.0,primary));
            if kind == 6 && !ak_ecs_set_camera2d(&mut next.scene.world.entities[slot],10.0) { return false; }
            extents = AkVec3(0.25,0.18,0.35);
        } else if kind == 4 {
            ak_ecs_set_light(&mut next.scene.world.entities[slot],AkEntityLight(0,2.5,AkVec3(1.0,0.96,0.86),10.0,20.0,35.0));
            extents = AkVec3(0.35,0.35,0.35);
        }
        if kind != 2 && kind != 5 && kind < 7 { ak_ecs_set_bounds(&mut next.scene.world.entities[slot],ak_geo_scale(extents,-1.0),extents); }
        next.selected = id;
        return ak_edit_apply(doc,move next,kind == 2 || kind == 5 || kind >= 7,false);
    }

    // Retire handles and compact survivors once. ak_edit_apply rebuilds the tree, VFX, widget and body indices.
    fn ak_edit_remove_group(w: &mut AkWorld, group: &Buffer<AkEntityId>) -> Unit {
        let mut removed: Buffer<U8> = buffer<U8>(len(&w.entities)+1);
        for i in 0..len(group) {
            let id: AkEntityId = (*group)[len(group)-1-i];
            let slot: USize = cast<USize>(id.index)-1;
            removed[slot+1] = 1;
            w.entities[slot] = zero<AkEntity>();
            if id.generation == 4294967295 { w.slots[slot] = zero<AkEntitySlot>(); }
            else {
                w.slots[slot] = AkEntitySlot(id.generation+1,0,w.free_head);
                w.free_head = id.index;
            }
        }
        let mut kept: USize = 0;
        for i in 0..len(&w.order) {
            let key: U32 = w.order[i];
            let slot: USize = cast<USize>(key)-1;
            if removed[slot+1] != 0 { continue; }
            w.order[kept] = key;
            kept = kept+1;
            w.slots[slot].row = cast<U32>(kept);
            let e: &mut AkEntity = &mut w.entities[slot];
            if e.health.fragments.index != 0 && cast<USize>(e.health.fragments.index) < len(&removed) &&
                removed[cast<USize>(e.health.fragments.index)] != 0 {
                e.health.fragments = zero<AkEntityId>(); e.health.pieces = 0;
            }
            if e.goal.index != 0 && cast<USize>(e.goal.index) < len(&removed) && removed[cast<USize>(e.goal.index)] != 0 { e.goal = zero<AkEntityId>(); }
            if e.receiver.index != 0 && cast<USize>(e.receiver.index) < len(&removed) && removed[cast<USize>(e.receiver.index)] != 0 { e.receiver = zero<AkEntityId>(); }
            if e.shot.target.index != 0 && cast<USize>(e.shot.target.index) < len(&removed) && removed[cast<USize>(e.shot.target.index)] != 0 { e.shot.target = zero<AkEntityId>(); }
            for j in 0..len(&e.behaviours) {
                let k: USize = cast<USize>(e.behaviours[j].target.index);
                if k < len(&removed) && removed[k] != 0 { e.behaviours[j].target = zero<AkEntityId>(); }
            }
        }
        resize(&mut w.order,kept);
        w.ui_revision = wrapping_add(w.ui_revision,U64(1));
    }

    fn ak_edit_delete(doc: &mut AkDocument) -> Bool {
        let id: AkEntityId = doc.live.selected;
        let row: U32 = ak_ecs_row(&doc.live.scene.world,id);
        if row == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_ecs_destroy(&mut next.scene.world,id) { return false; }
        let mut at: USize = cast<USize>(row)-1;
        if at != 0 && at == len(&next.scene.world.order) { at = at-1; }
        next.selected = ak_tree_owner(&next.scene.world,ak_ecs_id_at(&next.scene.world,at));
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_edit_duplicate(doc: &mut AkDocument) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut item: AkEntity = ak_edit_entity_copy(&doc.live.scene.world.entities[cast<USize>(id.index)-1]);
        ak_text_append(&mut item.name,utf8_bytes("_Copy"));
        let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,slice(&item.name,0,len(&item.name)),0);
        item.name = move name;
        let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(&item),AkVec3(0.5,0.0,0.5),1024.0);
        if !ak_world_is_finite(point) || point.x >= 512.0 || point.z >= 512.0 { return false; }
        ak_edit_position(&mut item,point);
        item.camera.primary = false;
        item.shot = zero<AkShot>();
        let copy: AkEntityId = ak_ecs_create(&mut next.scene.world,buffer<U8>(0));
        if copy.index == 0 { return false; }
        if item.receiver.index == id.index { item.receiver = copy; }
        for i in 0..len(&item.behaviours) {
            if item.behaviours[i].target.index == id.index { item.behaviours[i].target = copy; }
        }
        next.scene.world.entities[cast<USize>(copy.index)-1] = move item;
        next.selected = copy;
        return ak_edit_apply(doc,move next,true,true);
    }
}
