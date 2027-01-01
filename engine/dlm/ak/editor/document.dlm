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
    record AkEditBinding repr(C) { slot: USize; mesh: AkMeshBinding; image: USize; }
    record AkPaintTile repr(C) { owner: AkEntityId; tile: AkTerrain; masks: Bool; tiling: Bool; }
    record AkPaintCache repr(C) { materials: Array<USize,3>; }
    record AkSculptDelta repr(C) {
        owner: AkEntityId; cells: USize; x: USize; z: USize; width: USize; height: USize; data: Buffer<F32>;
    }
    record AkAssetDelta repr(C) { sculpt: AkSculptDelta; ground: Bool; slots: Buffer<AkEditBinding>; paint: Buffer<AkPaintTile>; }
    record AkDocument repr(C) {
        copied_generation: U64; copied_slots: Buffer<AkEditBinding>;
        asset_slots: Buffer<AkAssetDelta>;
        paint_generation: U64; paint_cache: Buffer<AkPaintCache>;
        resident_generation: U64; resident_start: U64; resident_end: U64;
        settings: Buffer<U8>; levels: Buffer<AkPackedLevel>;
        live: AkEditState;
        history: Buffer<AkEditState>;
        // 0 = whole scene, 1 = post, 2 = weather, 3 = post with LUT, 4 = camera shot, 5 = terrain texture layers, 6 = height rectangle.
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
        return ak_settings_scene_path(slice(&doc.path,0,len(&doc.path)),slice(&doc.root,0,len(&doc.root)));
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
        return ak_edit_fork(current,false);
    }

    // Structural edits only read terrain through the live scene. Keep the
    // headers for hierarchy validation and transfer ownership after validation.
    fn ak_edit_fork(current: &AkEditState, ground: Bool) -> AkEditState {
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
                let e: &AkEntity = &world.entities[at];
                if ground && e.terrain.cells != 0 {
                    let mut t: AkTerrain = zero<AkTerrain>();
                    t.cells = e.terrain.cells; t.span = e.terrain.span; t.seed = e.terrain.seed;
                    t.streaming = e.terrain.streaming; t.scatter = e.terrain.scatter;
                    t.scatter_generation = e.terrain.scatter_generation; t.palette = ak_palette_copy(&e.terrain);
                    dst.entities[at] = ak_ecs_copy_fields(e,move t);
                } else { dst.entities[at] = ak_edit_entity_copy(e); }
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

    fn ak_edit_swap_tile(a: &mut AkEntity, b: &mut AkEntity) -> Unit {
        let t: AkTerrain = move a.terrain;
        a.terrain = move b.terrain;
        b.terrain = move t;
    }

    // Only a tile present on both sides participates. Deleted tiles stay
    // complete in their own history entry. This exchange is its own rollback.
    fn ak_edit_swap_ground(a: &mut AkWorld, b: &mut AkWorld) -> Unit {
        for i in 0..len(&a.order) {
            let k: USize = cast<USize>(a.order[i])-1;
            if a.entities[k].terrain.cells == 0 || k >= len(&b.entities) ||
                b.entities[k].terrain.cells == 0 || a.slots[k].generation != b.slots[k].generation { continue; }
            ak_edit_swap_tile(&mut a.entities[k],&mut b.entities[k]);
        }
    }

    fn ak_edit_binding(lib: &AkMeshLibrary, at: USize) -> AkEditBinding {
        let mut b: AkEditBinding = zero<AkEditBinding>();
        b.slot = at;
        if at < len(&lib.bindings) { b.mesh = lib.bindings[at]; }
        if at < len(&lib.ui_images) { b.image = lib.ui_images[at]; }
        return b;
    }

    fn ak_edit_set_binding(lib: &mut AkMeshLibrary, at: USize, b: AkEditBinding) -> Unit {
        lib.bindings[at] = b.mesh;
        if at < len(&lib.ui_images) { lib.ui_images[at] = b.image; }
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
            let kind: U8 = doc.post_slots[slot];
            if kind == 6 {
                if slot >= len(&doc.asset_slots) { return false; }
                let mut edit: AkSculptDelta = ak_edit_take_sculpt(&mut doc.asset_slots[slot].sculpt);
                let ok: Bool = ak_edit_sculpt_exchange(doc,&mut edit);
                doc.asset_slots[slot].sculpt = move edit;
                if !ok { return false; }
            }
            if kind == 5 {
                if slot >= len(&doc.asset_slots) { return false; }
                let mut edits: Buffer<AkPaintTile> = ak_edit_take_paint(&mut doc.asset_slots[slot].paint);
                let ok: Bool = ak_edit_paint_exchange(doc,&mut edits);
                doc.asset_slots[slot].paint = move edits;
                if !ok { return false; }
            }
            let delta: &mut AkEditState = &mut doc.history[slot];
            let revision: U64 = doc.live.revision;
            let selected: AkEntityId = doc.live.selected;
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
            } else if kind == 5 || kind == 6 {
                let assets: U64 = doc.live.assets;
                doc.live.assets = delta.assets;
                delta.assets = assets;
            } else { return false; }
            doc.live.selected = delta.selected;
            doc.live.revision = delta.revision;
            delta.selected = selected;
            delta.revision = revision;
            doc.cursor = index;
            if redo { doc.cursor = index+1; }
            return true;
        }
        // Recycled ECS slots may have carried a different mesh before a stroke.
        let ground: Bool = slot < len(&doc.asset_slots) && doc.asset_slots[slot].ground;
        let prior: U64 = doc.history[slot].assets;
        // Play can trim the tail after undo. Never reuse a table missing redo slots.
        let reuse: Bool = doc.resident_generation != 0 && doc.library.generation == doc.resident_generation &&
            len(&doc.history[slot].scene.world.entities) <= len(&doc.library.bindings) &&
            doc.live.assets >= doc.resident_start && doc.live.assets <= doc.resident_end &&
            prior >= doc.resident_start && prior <= doc.resident_end;
        if ground { ak_edit_swap_ground(&mut doc.live.scene.world,&mut doc.history[slot].scene.world); }
        if !reuse && doc.live.assets != prior &&
            !ak_edit_assets(&doc.history[slot].scene.world,&doc.root,&mut doc.library,&mut doc.error) {
            if ground { ak_edit_swap_ground(&mut doc.live.scene.world,&mut doc.history[slot].scene.world); }
            return false;
        }
        if reuse && slot < len(&doc.asset_slots) {
            for i in 0..len(&doc.asset_slots[slot].slots) {
                let b: AkEditBinding = doc.asset_slots[slot].slots[i];
                doc.asset_slots[slot].slots[i] = ak_edit_binding(&doc.library,b.slot);
                ak_edit_set_binding(&mut doc.library,b.slot,b);
            }
        }
        ak_edit_exchange(&mut doc.live,&mut doc.history[slot]);
        doc.cursor = index;
        if redo { doc.cursor = index+1; }
        return true;
    }

    fn ak_edit_commit(doc: &mut AkDocument, candidate: AkEditState, rebind: Bool) -> Bool {
        return ak_edit_publish(doc,move candidate,rebind,false);
    }

    fn ak_edit_publish(doc: &mut AkDocument, candidate: AkEditState, rebind: Bool, ground: Bool) -> Bool {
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
        if ground { ak_edit_swap_ground(&mut doc.live.scene.world,&mut next.scene.world); }
        if rebind && !ak_edit_assets(&next.scene.world,&doc.root,&mut doc.library,&mut doc.error) {
            if ground { ak_edit_swap_ground(&mut doc.live.scene.world,&mut next.scene.world); }
            return false;
        }
        doc.next = doc.next + 1;
        next.revision = doc.next;
        if rebind { next.assets = doc.next; }
        let slot: USize = ak_edit_reserve_history(doc,0);
        doc.asset_slots[slot].ground = ground;
        doc.history[slot] = move doc.live;
        doc.live = move next;
        ak_edit_grid_budget(doc);
        return true;
    }

    fn ak_edit_grid_bytes(t: &AkTerrain) -> USize {
        if t.cells <= 256 { return 0; }
        let mut bytes: USize = 4*(len(&t.heights)+len(&t.paint));
        for i in 0..len(&t.layers) { bytes = bytes+len(&t.layers[i].mask); }
        return bytes;
    }

    // The normal history count is excessive for full 4K material maps.
    // Retain a contiguous undo chain and always keep the latest transaction.
    fn ak_edit_grid_budget(doc: &mut AkDocument) -> Unit {
        let capacity: USize = len(&doc.history);
        if doc.cursor < 2 { return; }
        let mut bytes: USize = 0;
        for i in 0..doc.cursor {
            let slot: USize = (doc.head+doc.cursor-1-i)%capacity;
            {
                let delta: &AkAssetDelta = &doc.asset_slots[slot];
                bytes = bytes+4*len(&delta.sculpt.data);
                for j in 0..len(&delta.paint) { bytes = bytes+ak_edit_grid_bytes(&delta.paint[j].tile); }
                let w: &AkWorld = &doc.history[slot].scene.world;
                for j in 0..len(&w.order) { bytes = bytes+ak_edit_grid_bytes(&w.entities[cast<USize>(w.order[j])-1].terrain); }
            }
            if i == 0 && bytes == 0 { return; }
            if i != 0 && bytes > 805306368 {
                while doc.cursor > i {
                    doc.history[doc.head] = zero<AkEditState>();
                    doc.asset_slots[doc.head] = zero<AkAssetDelta>();
                    doc.head = (doc.head+1)%capacity;
                    doc.cursor = doc.cursor-1;
                }
                doc.count = doc.cursor;
                return;
            }
        }
    }

    fn ak_edit_reserve_history(doc: &mut AkDocument, kind: U8) -> USize {
        let capacity: USize = len(&doc.history);
        if len(&doc.post_slots) != capacity { resize(&mut doc.post_slots,capacity); }
        if len(&doc.asset_slots) != capacity { resize(&mut doc.asset_slots,capacity); }
        for i in doc.cursor..doc.count {
            doc.history[(doc.head+i)%capacity] = zero<AkEditState>();
            doc.asset_slots[(doc.head+i)%capacity] = zero<AkAssetDelta>();
        }
        if doc.cursor == capacity {
            doc.head = (doc.head+1)%capacity;
            doc.cursor = doc.cursor-1;
        }
        let slot: USize = (doc.head+doc.cursor)%capacity;
        doc.asset_slots[slot] = zero<AkAssetDelta>();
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

    fn ak_edit_take_sculpt(edit: &mut AkSculptDelta) -> AkSculptDelta { return move *edit; }

    fn ak_edit_sculpt_exchange(doc: &mut AkDocument, edit: &mut AkSculptDelta) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,edit.owner) == 0 { return false; }
        let slot: USize = cast<USize>(edit.owner.index)-1;
        if slot >= len(&doc.library.bindings) || edit.cells <= 256 { return false; }
        let index: USize = doc.library.bindings[slot].mesh;
        let side: USize = edit.cells+1;
        if index == 0 || index >= len(&doc.library.meshes) || len(&doc.library.meshes[index].tiles.nodes) == 0 ||
            edit.x+edit.width > side || edit.z+edit.height > side || len(&edit.data) != edit.width*edit.height { return false; }
        let e: &mut AkEntity = &mut doc.live.scene.world.entities[slot];
        if e.terrain.cells != edit.cells || len(&e.terrain.heights) != side*side { return false; }
        for j in 0..edit.height {
            let row: USize = (edit.z+j)*side+edit.x;
            for i in 0..edit.width {
                let k: USize = j*edit.width+i;
                let old: F32 = e.terrain.heights[row+i];
                e.terrain.heights[row+i] = edit.data[k];
                edit.data[k] = old;
            }
        }
        ak_tile_revise(&mut doc.library.meshes[index],&e.terrain,edit.x,edit.z,edit.width,edit.height);
        let bounds: AkAabb = doc.library.meshes[index].bounds;
        let half: F32 = e.terrain.span*0.5;
        ak_ecs_set_bounds(e,AkVec3(-half,bounds.minimum.y-0.01,-half),AkVec3(half,bounds.maximum.y+0.01,half));
        doc.library.generation = wrapping_add(doc.library.generation,U64(1));
        doc.library.geometry_epoch = wrapping_add(doc.library.geometry_epoch,U64(1));
        return true;
    }

    // Large maps may have hundreds of MiB of weights. Store only the modified
    // heights and leave the imported maps, material atlas and asset IDs resident.
    fn ak_edit_sculpt(doc: &mut AkDocument, id: AkEntityId, tile: &AkTerrain) -> Bool {
        if len(&doc.history) == 0 || ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let slot: USize = cast<USize>(id.index)-1;
        let side: USize = tile.cells+1;
        let mut edit: AkSculptDelta = zero<AkSculptDelta>();
        edit.owner = id; edit.cells = tile.cells; edit.x = side; edit.z = side;
        let mut right: USize = 0; let mut bottom: USize = 0;
        {
            let t: &AkTerrain = &doc.live.scene.world.entities[slot].terrain;
            if tile.cells != t.cells || len(&tile.heights) != side*side || len(&t.heights) != side*side { return false; }
            for j in 0..side {
                let row: USize = j*side;
                // Most 4K strokes affect only a small part of each scanline.
                // Compare full vectors, then locate exact changed samples in mixed blocks.
                for block in 0..((side+15)/16) {
                    let left: USize = block*16;
                    let mut end: USize = left+16;
                    if end <= side {
                        let a: Simd<F32,16> = simd_load(&tile.heights,row+left);
                        let b: Simd<F32,16> = simd_load(&t.heights,row+left);
                        if !mask_any(a != b) { continue; }
                    } else { end = side; }
                    for i in left..end {
                        if tile.heights[row+i] == t.heights[row+i] { continue; }
                        if i < edit.x { edit.x = i; }
                        if j < edit.z { edit.z = j; }
                        if i >= right { right = i+1; }
                        bottom = j+1;
                    }
                }
            }
        }
        if right == 0 { return true; }
        edit.width = right-edit.x; edit.height = bottom-edit.z;
        resize(&mut edit.data,edit.width*edit.height);
        for j in 0..edit.height {
            let row: USize = (edit.z+j)*side+edit.x;
            for i in 0..edit.width { edit.data[j*edit.width+i] = tile.heights[row+i]; }
        }
        if !ak_edit_sculpt_exchange(doc,&mut edit) { return false; }
        let at: USize = ak_edit_delta(doc,6);
        doc.asset_slots[at].sculpt = move edit;
        ak_edit_grid_budget(doc);
        doc.live.assets = doc.live.revision;
        return true;
    }

    fn ak_edit_take_paint(items: &mut Buffer<AkPaintTile>) -> Buffer<AkPaintTile> { return move *items; }

    fn ak_edit_paint_commit(doc: &mut AkDocument, changes: Buffer<AkPaintTile>) -> Bool {
        let mut edits: Buffer<AkPaintTile> = move changes;
        if len(&doc.history) == 0 || !ak_edit_paint_exchange(doc,&mut edits) { return false; }
        let slot: USize = ak_edit_delta(doc,5);
        doc.asset_slots[slot].paint = move edits;
        ak_edit_grid_budget(doc);
        doc.live.assets = doc.live.revision;
        return true;
    }

    fn ak_edit_mask_swap(a: &mut AkLandLayer, b: &mut AkLandLayer) -> Unit {
        let mask: Buffer<U8> = move a.mask;
        a.mask = move b.mask; b.mask = move mask;
    }

    // A brush delta owns weights only. Material edits exchange the palette as well.
    fn ak_edit_paint_swap(t: &mut AkTerrain, edit: &mut AkPaintTile) -> Unit {
        if !edit.masks {
            let distant: Array<U32,12> = t.distant;
            t.distant = edit.tile.distant; edit.tile.distant = distant;
            let close_: Array<U32,12> = t.close_tiling;
            t.close_tiling = edit.tile.close_tiling; edit.tile.close_tiling = close_;
        }
        if edit.tiling {
            for i in 0..len(&t.layers) {
                let count: USize = t.layers[i].repeats;
                t.layers[i].repeats = edit.tile.layers[i].repeats;
                edit.tile.layers[i].repeats = count;
            }
            return;
        }
        let paint: Buffer<U32> = move t.paint;
        t.paint = move edit.tile.paint; edit.tile.paint = move paint;
        if edit.masks {
            for j in 0..len(&t.layers) { ak_edit_mask_swap(&mut t.layers[j],&mut edit.tile.layers[j]); }
        } else {
            let layers: Buffer<AkLandLayer> = move t.layers;
            t.layers = move edit.tile.layers; edit.tile.layers = move layers;
        }
    }

    fn ak_edit_paint_mode(t: &AkTerrain) -> USize {
        if len(&t.layers) == 0 && len(&t.paint) == 0 { return 0; }
        if ak_land_has_pbr(t) { return 2; }
        return 1;
    }

    fn ak_edit_paint_exchange(doc: &mut AkDocument, edits: &mut Buffer<AkPaintTile>) -> Bool {
        if len(edits) == 0 { return false; }
        let mut modes: Buffer<USize> = buffer<USize>(len(edits));
        for i in 0..len(edits) {
            let e: &AkPaintTile = &edits[i];
            if ak_ecs_row(&doc.live.scene.world,e.owner) == 0 { return false; }
            let t: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(e.owner.index)-1].terrain;
            if t.cells == 0 || t.cells != e.tile.cells || t.span != e.tile.span { return false; }
            if e.masks || e.tiling {
                if len(&t.layers) != len(&e.tile.layers) { return false; }
                for k in 0..len(&t.layers) { if t.layers[k].channel != e.tile.layers[k].channel { return false; } }
            }
            modes[i] = ak_edit_paint_mode(t);
        }
        for i in 0..len(edits) {
            let at: USize = cast<USize>(edits[i].owner.index)-1;
            ak_edit_paint_swap(&mut doc.live.scene.world.entities[at].terrain,&mut edits[i]);
        }
        if ak_edit_paint_update(doc,&*edits,&modes) { return true; }
        if ak_edit_assets(&doc.live.scene.world,&doc.root,&mut doc.library,&mut doc.error) { return true; }
        for i in 0..len(edits) {
            let at: USize = cast<USize>(edits[i].owner.index)-1;
            ak_edit_paint_swap(&mut doc.live.scene.world.entities[at].terrain,&mut edits[i]);
        }
        return false;
    }

    fn ak_edit_take_ground(maps: &mut AkGroundImages) -> AkGroundImages { return move *maps; }

    // Half-open rectangles keep the last sample at the outer border addressable.
    record AkPaintArea repr(C) { x0: USize; z0: USize; x1: USize; z1: USize; }

    fn ak_edit_paint_include(a: &mut AkPaintArea, i: USize, side: USize) -> Unit {
        let x: USize = i%side; let z: USize = i/side;
        if x < a.x0 { a.x0 = x; } if z < a.z0 { a.z0 = z; }
        if x >= a.x1 { a.x1 = x+1; } if z >= a.z1 { a.z1 = z+1; }
    }

    fn ak_edit_paint_mips(tex: &mut AkTexture, area: AkPaintArea, linear: &Array<F32,256>) -> Unit {
        let mut a: AkPaintArea = area;
        for j in 1..len(&tex.levels) {
            let s: AkTextureLevel = tex.levels[j-1];
            let d: AkTextureLevel = tex.levels[j];
            a = AkPaintArea(a.x0*d.width/s.width,a.z0*d.height/s.height,
                (a.x1*d.width+s.width-1)/s.width,(a.z1*d.height+s.height-1)/s.height);
            for z in a.z0..a.z1 {
                for x in a.x0..a.x1 {
                    let rgba: U32 = ak_texture_mip_pixel(&tex.pixels,s,d,x,z,linear,tex.raw);
                    tex.pixels[d.offset+z*d.width+x] = rgba;
                }
            }
        }
        tex.stamp = zero<AkTexStamp>();
    }

    // Reuse a resident palette only for weight changes. Compare with the
    // exchanged masks so that undo and redo cover exactly the same texels.
    fn ak_edit_paint_patch(lib: &mut AkMeshLibrary, e: &AkEntity, old: &AkTerrain, image: USize,
        detail: USize, pbr: Bool) -> Bool {
        let t: &AkTerrain = &e.terrain;
        let side: USize = t.cells+1;
        let samples: USize = side*side;
        if len(&t.layers) == 0 || detail == 0 || detail >= len(&lib.textures) ||
            len(&lib.textures[detail].levels) != 1 || (len(&t.paint) != 0 && len(&t.paint) != samples) ||
            (len(&old.paint) != 0 && len(&old.paint) != samples) { return false; }
        let pitch: USize = lib.textures[detail].levels[0].width;
        if pitch < side || len(&lib.textures[detail].pixels) < pitch*(side+1) { return false; }
        let mut count: USize = 1; if pbr { count = 4; }
        for j in 0..count {
            let tex: &AkTexture = &lib.textures[image+j];
            if len(&tex.levels) == 0 || tex.levels[0].width != 513 || tex.levels[0].height != 513 ||
                tex.levels[0].offset != 0 || len(&tex.pixels) < 513*513 { return false; }
        }
        let mut a: AkPaintArea = AkPaintArea(side,side,0,0);
        if len(&t.paint) != 0 && len(&old.paint) != 0 {
            for i in 0..samples { if t.paint[i] != old.paint[i] { ak_edit_paint_include(&mut a,i,side); } }
        } else if len(&t.paint) != 0 {
            for i in 0..samples { if t.paint[i] != 0 { ak_edit_paint_include(&mut a,i,side); } }
        } else if len(&old.paint) != 0 {
            for i in 0..samples { if old.paint[i] != 0 { ak_edit_paint_include(&mut a,i,side); } }
        }
        for k in 0..len(&t.layers) {
            let l: &AkLandLayer = &t.layers[k];
            if l.channel < 4 { continue; }
            let prev: &AkLandLayer = &old.layers[k];
            if len(&l.mask) != samples || len(&prev.mask) != samples || (l.channel/4+1)*side > pitch { return false; }
            for i in 0..samples { if l.mask[i] != prev.mask[i] { ak_edit_paint_include(&mut a,i,side); } }
        }
        if a.x1 == 0 { return true; }
        if (a.x1-a.x0)*(a.z1-a.z0) > samples/2 { return false; }
        {
            let atlas: &mut AkTexture = &mut lib.textures[detail];
            for z in a.z0..a.z1 {
                let row: USize = (z+1)*pitch;
                for x in a.x0..a.x1 {
                    let i: USize = z*side+x;
                    let mut w: U32 = 0;
                    if len(&t.paint) != 0 { w = t.paint[i]&0xffffff; }
                    atlas.pixels[row+x] = w;
                    for k in 0..len(&t.layers) {
                        let channel: USize = t.layers[k].channel;
                        if channel < 4 { continue; }
                        let at: USize = row+x+(channel/4)*side;
                        let shift: U32 = cast<U32>((channel%4)*8);
                        let mask: U32 = U32(0xffffffff) ^ (U32(255)<<shift);
                        atlas.pixels[at] = (atlas.pixels[at]&mask) | (cast<U32>(t.layers[k].mask[i])<<shift);
                    }
                }
            }
            atlas.stamp = zero<AkTexStamp>();
        }
        // The CPU and compatibility paths use a 513 x 513 bilinear bake.
        // Include both neighbours of every edited sample, also on odd grids.
        let mut x: USize = 0; let mut z: USize = 0;
        if a.x0 > 0 { x = (a.x0-1)*512/t.cells; }
        if a.z0 > 0 { z = (a.z0-1)*512/t.cells; }
        let mut right: USize = a.x1*512/t.cells+1;
        let mut bottom: USize = a.z1*512/t.cells+1;
        if right > 513 { right = 513; } if bottom > 513 { bottom = 513; }
        for v in z..bottom {
            for u in x..right {
                let i: USize = v*513+u;
                let sample: AkGroundPixel = ak_land_composite(t,t,e.surface.color,&lib.linear,513,i,pbr);
                lib.textures[image].pixels[i] = sample.color;
                if pbr {
                    lib.textures[image+1].pixels[i] = sample.normal;
                    lib.textures[image+2].pixels[i] = sample.packed;
                    lib.textures[image+3].pixels[i] = sample.glow;
                }
            }
        }
        for j in 0..count {
            ak_edit_paint_mips(&mut lib.textures[image+j],AkPaintArea(x,z,right,bottom),&lib.linear);
        }
        return true;
    }

    // One resident binding per layout (plain, albedo, PBR). Do not append texture
    // chains on every undo or re-read unrelated assets while painting a tile.
    fn ak_edit_paint_update(doc: &mut AkDocument, edits: &Buffer<AkPaintTile>, modes: &Buffer<USize>) -> Bool {
        if doc.paint_generation != doc.library.generation { doc.paint_cache = buffer<AkPaintCache>(0); }
        if len(&doc.paint_cache) < len(&doc.library.meshes) { resize(&mut doc.paint_cache,len(&doc.library.meshes)); }
        let mut staged: Buffer<AkGroundImages> = buffer<AkGroundImages>(len(edits));
        let mut headers: Buffer<USize> = buffer<USize>(len(edits));
        let mut patched: Bool = false;
        for i in 0..len(edits) {
            let at: USize = cast<USize>(edits[i].owner.index)-1;
            let e: &AkEntity = &doc.live.scene.world.entities[at];
            if at >= len(&doc.library.bindings) || e.terrain.streaming || ak_forest_present(&e.terrain) || !e.surface.enabled { return false; }
            let b: AkMeshBinding = doc.library.bindings[at];
            if b.mesh < 10 || b.mesh >= len(&doc.library.meshes) || b.material == 0 || b.material >= len(&doc.library.materials) { return false; }
            for j in 0..len(&doc.library.bindings) {
                if j != at && doc.library.bindings[j].mesh == b.mesh { return false; }
            }
            let old: USize = modes[i];
            let mode: USize = ak_edit_paint_mode(&e.terrain);
            if mode != old && (len(&e.maps) != 0 || len(&e.shader) != 0 || (e.components & U32(64)) != 0 ||
                (len(&e.mesh.material) != 0 && !ak_text_equal(slice(&e.mesh.material,0,len(&e.mesh.material)),utf8_bytes("builtin:default")))) { return false; }
            if doc.paint_cache[b.mesh].materials[old] != b.material {
                doc.paint_cache[b.mesh] = zero<AkPaintCache>();
                doc.paint_cache[b.mesh].materials[old] = b.material;
            }
            let mat: USize = doc.paint_cache[b.mesh].materials[mode];
            if mat >= len(&doc.library.materials) { return false; }
            if mode == 0 { continue; }
            if mat != 0 {
                let image: USize = doc.library.materials[mat].texture.index;
                if image == 0 || image >= len(&doc.library.textures) { return false; }
                let mut pbr: Bool = false;
                for j in 0..len(&doc.library.soil_maps) { if doc.library.soil_maps[j] == image { pbr = true; break; } }
                if pbr != (mode == 2) || (pbr && image+3 >= len(&doc.library.textures)) { return false; }
                if len(edits) == 1 && edits[i].masks && e.terrain.cells > 256 && mode == old && mat == b.material {
                    let detail: USize = doc.library.materials[mat].land_detail;
                    patched = ak_edit_paint_patch(&mut doc.library,e,&edits[i].tile,image,detail,pbr);
                    if patched { continue; }
                }
                // Distance-dependent scales only affect the atlas header. The
                // compatibility bake and high-resolution masks are unchanged.
                if edits[i].tiling {
                    let detail: USize = doc.library.materials[mat].land_detail;
                    let mut same: Bool = detail > 0 && detail < len(&doc.library.textures) && len(&doc.library.textures[detail].pixels) >= 38;
                    for j in 0..len(&e.terrain.layers) {
                        if e.terrain.layers[j].repeats != edits[i].tile.layers[j].repeats { same = false; break; }
                    }
                    if same { headers[i] = detail; continue; }
                }
            }
            staged[i] = ak_mesh_land_images(&e.terrain,e.surface.color,&doc.library.linear);
            if len(&staged[i].tex.levels) == 0 { return false; }
        }
        // All images are valid before the first resident resource is changed.
        for i in 0..len(edits) {
            let at: USize = cast<USize>(edits[i].owner.index)-1;
            let e: &AkEntity = &doc.live.scene.world.entities[at];
            if patched { continue; }
            if headers[i] != 0 {
                let atlas: &mut AkTexture = &mut doc.library.textures[headers[i]];
                for j in 0..len(&e.terrain.layers) {
                    let channel: USize = e.terrain.layers[j].channel;
                    ak_land_detail_scales(&mut atlas.pixels,channel,e.terrain.distant[channel],e.terrain.close_tiling[channel]);
                }
                atlas.stamp = zero<AkTexStamp>();
                continue;
            }
            let mesh: USize = doc.library.bindings[at].mesh;
            let mode: USize = ak_edit_paint_mode(&e.terrain);
            let mat: USize = doc.paint_cache[mesh].materials[mode];
            let mut images: Array<USize,5> = zero<Array<USize,5>>();
            if mode != 0 {
                let mut reuse: USize = 0;
                if mat != 0 { reuse = doc.library.materials[mat].texture.index; }
                images[0] = ak_mesh_land_publish(&mut doc.library,ak_edit_take_ground(&mut staged[i]),reuse);
            }
            if mat == 0 {
                let b: AkMeshBinding = ak_mesh_bind_effects(&mut doc.library,mesh,0,e.surface,e.emitter,images);
                ak_mesh_land_material(&mut doc.library,b,images[0]);
                doc.library.bindings[at] = b;
                doc.paint_cache[mesh].materials[mode] = b.material;
            } else {
                doc.library.bindings[at].material = mat;
                let b: AkMeshBinding = doc.library.bindings[at];
                ak_mesh_land_material(&mut doc.library,b,images[0]);
            }
            if (modes[i] == 0) != (mode == 0) || (len(&edits[i].tile.layers) == 0) != (len(&e.terrain.layers) == 0) {
                doc.library.meshes[mesh] = ak_mesh_terrain(&e.terrain);
            }
        }
        // A paint-only change on a finite tile leaves unrelated streamed rings intact.
        let previous: U64 = doc.library.generation;
        doc.library.generation = os_monotonic_ns();
        if doc.library.ground.generation == previous { doc.library.ground.generation = doc.library.generation; }
        doc.paint_generation = doc.library.generation;
        return true;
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
        return ak_edit_apply_mode(doc,move candidate,rebind,duplicate,false);
    }

    fn ak_edit_apply_mode(doc: &mut AkDocument, candidate: AkEditState, rebind: Bool, duplicate: Bool, ground: Bool) -> Bool {
        let mut next: AkEditState = move candidate;
        let mut source: AkEntityId = zero<AkEntityId>();
        if duplicate { source = doc.live.selected; }
        if !ak_tree_build(&mut next.scene.world) || ak_tree_sync(&mut next.scene.world) < 0 {
            return ak_edit_fail(doc,"Invalid hierarchy or singular parent transform",utf8_bytes(""),0);
        }
        if !ak_edit_physics(&mut next.scene,&doc.live.scene,source,next.selected) {
            return ak_edit_fail(doc,"Invalid physics component",utf8_bytes(""),0);
        }
        return ak_edit_publish(doc,move next,rebind,ground);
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

    fn ak_edit_extend_bindings(doc: &mut AkDocument, first: USize) -> Unit {
        let w: &AkWorld = &doc.live.scene.world;
        let step: USize = (doc.head+doc.cursor-1)%len(&doc.history);
        // Only save slots that already existed. Appended slots are invisible
        // to earlier worlds and remain available for redo.
        for i in first..len(&w.order) {
            let at: USize = cast<USize>(w.order[i])-1;
            if at < len(&doc.library.bindings) {
                push(&mut doc.asset_slots[step].slots,ak_edit_binding(&doc.library,at));
            }
        }
        resize(&mut doc.library.bindings,len(&w.entities));
        resize(&mut doc.library.rotations,len(&w.entities));
        if len(&doc.library.ui_images) != 0 { resize(&mut doc.library.ui_images,len(&w.entities)); }
        if doc.resident_generation != doc.library.generation || doc.live.assets < doc.resident_start || doc.live.assets > doc.resident_end {
            doc.resident_generation = doc.library.generation;
            doc.resident_start = doc.live.assets;
        }
        doc.resident_end = doc.next;
        doc.live.assets = doc.next;
    }

    fn ak_edit_loaded_mesh(doc: &AkDocument, ref_: Slice<U8>) -> USize {
        let builtin: U32 = ak_mesh_kind(ref_);
        if builtin != 0 { return cast<USize>(builtin); }
        let w: &AkWorld = &doc.live.scene.world;
        for i in 0..len(&w.order) {
            let at: USize = cast<USize>(w.order[i])-1;
            if at < len(&doc.library.bindings) && w.entities[at].terrain.cells == 0 &&
                ak_edit_equal(&w.entities[at].mesh.mesh,ref_) { return doc.library.bindings[at].mesh; }
        }
        return 0;
    }

    // New primitives, repeated asset drops and standard vegetation can use
    // the existing mesh table. New files and custom materials use the loader.
    fn ak_edit_apply_added(doc: &mut AkDocument, candidate: AkEditState) -> Bool {
        let first: USize = len(&doc.live.scene.world.order);
        let mut reuse: Bool = doc.library.generation != 0 && first < len(&candidate.scene.world.order);
        let mut mesh: USize = 0;
        if reuse {
            let w: &AkWorld = &candidate.scene.world;
            let src: &Buffer<U8> = &w.entities[cast<USize>(w.order[first])-1].mesh.mesh;
            let ref_: Slice<U8> = slice(src,0,len(src));
            mesh = ak_edit_loaded_mesh(&*doc,ref_);
            reuse = mesh != 0 && mesh < len(&doc.library.meshes);
            for i in first..len(&w.order) {
                let e: &AkEntity = &w.entities[cast<USize>(w.order[i])-1];
                if (e.components & U32(81)) != 17 || e.terrain.cells != 0 || len(&e.maps) != 0 || len(&e.shader) != 0 ||
                    !ak_edit_equal(&e.mesh.mesh,ref_) || !ak_edit_equal(&e.mesh.material,utf8_bytes("builtin:default")) ||
                    (e.family.detail >= 3 && reuse && len(&doc.library.meshes[mesh].rig.weights) != 0) { reuse = false; break; }
            }
        }
        if !ak_edit_apply_mode(doc,move candidate,!reuse,false,true) { return false; }
        if !reuse { return true; }
        ak_edit_extend_bindings(doc,first);
        for i in first..len(&doc.live.scene.world.order) {
            let at: USize = cast<USize>(doc.live.scene.world.order[i])-1;
            let e: &AkEntity = &doc.live.scene.world.entities[at];
            let b: AkMeshBinding = ak_mesh_bind_effects(&mut doc.library,mesh,0,e.surface,e.emitter,zero<Array<USize,5>>());
            ak_edit_set_binding(&mut doc.library,at,AkEditBinding(at,b,0));
            ak_render_rotation(&mut doc.library,at,e.transform.value.rotation);
        }
        ak_mesh_workers(&mut doc.library,len(&doc.live.scene.world.order),64);
        return true;
    }

    // Live ECS order selects drawables. Keep the indices of retired meshes
    // for undo, except when removal changes the generated terrain/forest cache.
    fn ak_edit_apply_removed(doc: &mut AkDocument, candidate: AkEditState) -> Bool {
        let mut reload: Bool = doc.library.generation == 0;
        {
            let a: &AkWorld = &doc.live.scene.world;
            let b: &AkWorld = &candidate.scene.world;
            for i in 0..len(&a.order) {
                let at: USize = cast<USize>(a.order[i])-1;
                let e: &AkEntity = &a.entities[at];
                if b.slots[at].row == 0 && (e.terrain.streaming || ak_forest_present(&e.terrain) || e.family.detail == 3) { reload = true; break; }
                if e.terrain.cells == 0 { continue; }
                let t: &AkTerrain = &e.terrain;
                if t.scatter != 0 {
                    let id: AkEntityId = AkEntityId(t.scatter,t.scatter_generation);
                    if ak_ecs_row(a,id) != 0 && ak_ecs_row(b,id) == 0 { reload = true; break; }
                }
                for j in 0..len(&t.nodes) {
                    let n: AkLandNode = t.nodes[j];
                    if n.kind != 77 || n.amount < 1.0 || n.detail < 1.0 { continue; }
                    let id: AkEntityId = AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail));
                    if ak_ecs_row(a,id) != 0 && ak_ecs_row(b,id) == 0 { reload = true; break; }
                }
                if reload { break; }
            }
        }
        if !ak_edit_apply_mode(doc,move candidate,reload,false,true) { return false; }
        if reload { return true; }
        // Advance the asset revision even on deletion. A later full reload
        // cannot reconstruct a deleted mesh until undo crosses this step.
        let end: USize = len(&doc.live.scene.world.order);
        ak_edit_extend_bindings(doc,end);
        let step: USize = (doc.head+doc.cursor-1)%len(&doc.history);
        let old: &AkWorld = &doc.history[step].scene.world;
        for i in 0..len(&old.order) {
            let at: USize = cast<USize>(old.order[i])-1;
            if doc.live.scene.world.slots[at].row != 0 { continue; }
            let b: AkEditBinding = ak_edit_binding(&doc.library,at);
            if b.mesh.mesh == 0 && b.image == 0 { continue; }
            push(&mut doc.asset_slots[step].slots,b);
            ak_edit_set_binding(&mut doc.library,at,zero<AkEditBinding>());
        }
        return true;
    }

    fn ak_edit_create(doc: &mut AkDocument, kind: U32, point: AkWorldPosition, reference: Slice<U8>) -> Bool {
        if kind == 0 || kind > 8 || !ak_world_is_finite(point) { return false; }
        let mut next: AkEditState = ak_edit_fork(&doc.live,true);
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
        if kind == 2 { return ak_edit_apply_added(doc,move next); }
        return ak_edit_apply_mode(doc,move next,kind == 5 || kind >= 7,false,true);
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
        let mut next: AkEditState = ak_edit_fork(&doc.live,true);
        if !ak_ecs_destroy(&mut next.scene.world,id) { return false; }
        let mut at: USize = cast<USize>(row)-1;
        if at != 0 && at == len(&next.scene.world.order) { at = at-1; }
        next.selected = ak_tree_owner(&next.scene.world,ak_ecs_id_at(&next.scene.world,at));
        return ak_edit_apply_removed(doc,move next);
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
