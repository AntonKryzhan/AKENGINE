module ak.editor.prefab
import ak.editor.document
import ak.settings

native {
    fn ak_family_find(world: &AkWorld, name: Slice<U8>, by_id: Bool) -> AkEntityId {
        let n: AkTextNumber = ak_text_number(name,10);
        let mut result: AkEntityId = zero<AkEntityId>();
        for i in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,i);
            if by_id {
                if n.valid && cast<U64>(id.index) == n.value { return id; }
            } else if ak_edit_equal(&world.entities[cast<USize>(id.index)-1].name,name) {
                if result.index != 0 { return zero<AkEntityId>(); }
                result = id;
            }
        }
        return result;
    }

    fn ak_family_parent(doc: &mut AkDocument, child: AkEntityId, parent: AkEntityId) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,child) == 0 || child.index == parent.index ||
            (parent.index != 0 && ak_ecs_row(&doc.live.scene.world,parent) == 0) { return false; }
        let slot: USize = cast<USize>(child.index)-1;
        if doc.live.scene.world.entities[slot].family.parent.index == parent.index { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.selected = child;
        next.scene.world.entities[slot].family = zero<AkFamily>();
        next.scene.world.entities[slot].family.parent = parent;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_family_group(world: &AkWorld, root: AkEntityId) -> Buffer<AkEntityId> {
        let mut result: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        if ak_ecs_row(world,root) == 0 { return move result; }
        let depth: U32 = world.entities[cast<USize>(root.index)-1].family.depth;
        for i in 0..len(&world.order) {
            let key: U32 = ak_tree_key(world,i);
            if len(&result) == 0 && key != root.index { continue; }
            let at: USize = cast<USize>(key)-1;
            if key != root.index && world.entities[at].family.depth <= depth { break; }
            push(&mut result,AkEntityId(key,world.slots[at].generation));
        }
        return move result;
    }

    fn ak_family_delete(doc: &mut AkDocument) -> Bool {
        let root: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,root) == 0 { return false; }
        let parent: AkFamily = doc.live.scene.world.entities[cast<USize>(root.index)-1].family;
        if parent.children == 0 { return ak_edit_delete(doc); }
        let group: Buffer<AkEntityId> = ak_family_group(&doc.live.scene.world,root);
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        for i in 0..len(&group) {
            if !ak_ecs_destroy(&mut next.scene.world,group[len(&group)-1-i]) { return false; }
        }
        next.selected = parent.parent;
        if next.selected.index == 0 { next.selected = ak_ecs_id_at(&next.scene.world,0); }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_prefab_physics(dst: &mut AkScene, src: &AkScene, ids: &Buffer<AkEntityId>, secondary: Bool, strict: Bool) -> Bool {
        let mut slots: Buffer<USize> = buffer<USize>(len(&src.physics.bodies));
        for i in 0..len(&slots) {
            let mut body: AkPhysicsBody = src.physics.bodies[i];
            let key: USize = cast<USize>(body.entity.index);
            if key >= len(ids) || (*ids)[key].index == 0 { continue; }
            body.entity = (*ids)[key];
            if !ak_physics_add_body(&mut dst.physics,body) { return false; }
            slots[i] = len(&dst.physics.bodies);
        }
        for i in 0..len(&src.physics.colliders) {
            let mut c: AkPhysicsCollider = src.physics.colliders[i];
            if slots[c.body] == 0 { continue; }
            c.body = slots[c.body]-1;
            if !ak_physics_add_collider(&mut dst.physics,c) { return false; }
        }
        for i in 0..len(&src.physics.constraints) {
            let mut joint: AkPhysicsDistance = src.physics.constraints[i];
            if slots[joint.a] == 0 || slots[joint.b] == 0 {
                if strict && slots[joint.a] != slots[joint.b] { return false; }
                continue;
            }
            joint.a = slots[joint.a]-1; joint.b = slots[joint.b]-1;
            if !ak_physics_add_distance(&mut dst.physics,joint) { return false; }
        }
        for i in 0..len(&src.characters.controllers) {
            let c: AkCharacterController = src.characters.controllers[i];
            if slots[c.body] == 0 { continue; }
            let mut flags: U32 = c.flags;
            if secondary { flags = flags & U32(1); }
            if !ak_character_add(&mut dst.characters,&mut dst.physics,slots[c.body]-1,flags,c.config,c.desired) { return false; }
        }
        return true;
    }

    fn ak_prefab_target(ids: &Buffer<AkEntityId>, old: AkEntityId, keep: Bool) -> AkEntityId {
        let key: USize = cast<USize>(old.index);
        if key < len(ids) && (*ids)[key].index != 0 { return (*ids)[key]; }
        if keep { return old; }
        return zero<AkEntityId>();
    }

    // Allocate all handles before resolving forward references. On revert, retain
    // the root and match descendants under their original parent by name.
    fn ak_prefab_handles(dst: &mut AkWorld, src: &AkWorld, group: &Buffer<AkEntityId>,
                         replace: AkEntityId, ids: &mut Buffer<AkEntityId>) -> Bool {
        let old: Buffer<AkEntityId> = ak_family_group(&*dst,replace);
        let mut used: Buffer<U8> = buffer<U8>(len(&old));
        for i in 0..len(group) {
            let key: USize = cast<USize>((*group)[i].index);
            let e: &AkEntity = &src.entities[key-1];
            let mut id: AkEntityId = zero<AkEntityId>();
            if i == 0 { id = replace; }
            else if len(&old) != 0 {
                let parent: AkEntityId = (*ids)[cast<USize>(e.family.parent.index)];
                for j in 1..len(&old) {
                    if used[j] != 0 { continue; }
                    let at: USize = cast<USize>(old[j].index)-1;
                    if dst.entities[at].family.parent.index == parent.index &&
                        ak_edit_equal(&dst.entities[at].name,slice(&e.name,0,len(&e.name))) {
                        id = old[j]; used[j] = 1; break;
                    }
                }
            }
            if id.index == 0 { id = ak_ecs_create(dst,buffer<U8>(0)); }
            if id.index == 0 { return false; }
            (*ids)[key] = id;
        }
        for i in 1..len(&old) {
            let j: USize = len(&old)-i;
            if used[j] == 0 && !ak_ecs_destroy(dst,old[j]) { return false; }
        }
        return true;
    }

    // Modes: serialize, instantiate, duplicate, revert.
    fn ak_prefab_copy(dst: &mut AkScene, src: &AkScene, root: AkEntityId, mode: U32,
                      replace: AkEntityId, point: AkWorldPosition, path: Slice<U8>) -> AkEntityId {
        let none: AkEntityId = zero<AkEntityId>();
        let group: Buffer<AkEntityId> = ak_family_group(&src.world,root);
        if len(&group) == 0 || ((mode == 1 || mode == 3) && len(&group) != len(&src.world.order)) { return none; }
        let mut ids: Buffer<AkEntityId> = buffer<AkEntityId>(len(&src.world.entities)+1);
        let mut parent: AkEntityId = none;
        let mut keep: AkEulerTransform = zero<AkEulerTransform>();
        let mut name: Buffer<U8> = buffer<U8>(0);
        let mut primary: Bool = false;
        if mode == 3 {
            let old: &AkEntity = &dst.world.entities[cast<USize>(replace.index)-1];
            parent = old.family.parent; keep = old.transform.value; name = ak_edit_copy(&old.name);
            primary = old.camera.primary;
        } else if mode == 1 || mode == 2 {
            let entity: &AkEntity = &src.world.entities[cast<USize>(root.index)-1];
            let mut base: Buffer<U8> = ak_edit_copy(&entity.name);
            if mode == 2 { parent = entity.family.parent; ak_text_append(&mut base,utf8_bytes("_Copy")); }
            name = ak_edit_unique_name(&dst.world,slice(&base,0,len(&base)),0);
        }
        if !ak_prefab_handles(&mut dst.world,&src.world,&group,replace,&mut ids) { return none; }
        let result: AkEntityId = ids[cast<USize>(root.index)];
        for i in 0..len(&group) {
            let key: USize = cast<USize>(group[i].index);
            let mut item: AkEntity = ak_edit_entity_copy(&src.world.entities[key-1]);
            if len(&item.keys) != 0 {
                if dst.world.sequence.duration == 0 { dst.world.sequence = src.world.sequence; }
                for j in 0..len(&item.keys) {
                    if dst.world.sequence.duration < item.keys[j].tick { dst.world.sequence.duration = item.keys[j].tick; }
                }
            }
            let p: AkEntityId = item.family.parent;
            item.family = zero<AkFamily>();
            item.family.detail = src.world.entities[key-1].family.detail;
            if i != 0 { item.family.parent = ids[cast<USize>(p.index)]; }
            if mode != 0 { item.camera.primary = i == 0 && primary; }
            if i == 0 {
                if mode != 0 { item.name = ak_edit_copy(&name); }
                if mode != 2 { item.prefab = ak_text_copy(path); }
            }
            let goal: AkEntityId = ak_prefab_target(&ids,item.goal,mode == 2);
            if item.goal.index != 0 && goal.index == 0 { return none; }
            item.goal = goal;
            let debris: AkEntityId = ak_prefab_target(&ids,item.health.fragments,mode == 2);
            if item.health.fragments.index != 0 && debris.index == 0 { return none; }
            item.health.fragments = debris;
            let shot: AkEntityId = ak_prefab_target(&ids,item.shot.target,mode == 2);
            if item.shot.target.index != 0 && shot.index == 0 { return none; }
            item.shot.target = shot;
            let receiver: AkEntityId = ak_prefab_target(&ids,item.receiver,mode == 2);
            if item.receiver.index != 0 && receiver.index == 0 { return none; }
            item.receiver = receiver;
            for k in 0..len(&item.behaviours) {
                let old: AkEntityId = item.behaviours[k].target;
                let target: AkEntityId = ak_prefab_target(&ids,old,mode == 2);
                if old.index != 0 && target.index == 0 { return none; }
                item.behaviours[k].target = target;
            }
            dst.world.entities[cast<USize>(ids[key].index)-1] = move item;
        }
        if !ak_tree_build(&mut dst.world) || ak_tree_sync(&mut dst.world) < 0 { return none; }
        if mode != 0 {
            let at: USize = cast<USize>(result.index)-1;
            if mode == 3 { ak_ecs_set_transform(&mut dst.world.entities[at],keep); }
            ak_edit_position(&mut dst.world.entities[at],point);
            dst.world.entities[at].family.parent = parent;
            if !ak_tree_build(&mut dst.world) || ak_tree_sync(&mut dst.world) < 0 { return none; }
        }
        if !ak_prefab_physics(dst,src,&ids,mode == 2,mode == 0) { return none; }
        ak_physics_sync_transforms(&mut dst.physics,&dst.world);
        return result;
    }

    fn ak_family_duplicate(doc: &mut AkDocument) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        if doc.live.scene.world.entities[at].family.children == 0 { return ak_edit_duplicate(doc); }
        let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(&doc.live.scene.world.entities[at]),AkVec3(0.5,0.0,0.5),1024.0);
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_edit_physics(&mut next.scene,&doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) { return false; }
        next.selected = ak_prefab_copy(&mut next.scene,&doc.live.scene,id,2,zero<AkEntityId>(),point,utf8_bytes(""));
        if next.selected.index == 0 { return ak_edit_fail(doc,"Cannot duplicate hierarchy",utf8_bytes(""),0); }
        return ak_edit_commit(doc,move next,true);
    }

    fn ak_prefab_save(doc: &mut AkDocument, path: Slice<U8>, apply: Bool) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if !ak_tree_path(path) || ak_ecs_row(&doc.live.scene.world,id) == 0 {
            return ak_edit_fail(doc,"Select an entity and a relative .akprefab path",path,0);
        }
        let file: Buffer<U8> = ak_asset_join(slice(&doc.root,0,len(&doc.root)),path);
        let full: Slice<U8> = slice(&file,0,len(&file));
        let present: OsFileSize = os_file_size(full);
        if !apply && present.status == 0 { return ak_edit_fail(doc,"Prefab already exists",path,0); }
        let mut output: AkScene = AkScene(ak_text_copy(path),zero<AkWorld>(),ak_physics_default(),zero<AkCharacterSystem>());
        let root: AkEntityId = ak_prefab_copy(&mut output,&doc.live.scene,id,0,zero<AkEntityId>(),zero<AkWorldPosition>(),utf8_bytes(""));
        if root.index == 0 { return ak_edit_fail(doc,"Prefab contains an external reference or invalid component",path,0); }
        let folder: USize = ak_settings_parent(full);
        if folder != 0 && os_make_directories(slice(&full,0,folder)) != 0 { return ak_edit_fail(doc,"Cannot create prefab directory",path,0); }
        let status: I32 = ak_scene_save(&output,full);
        if status != 0 { return ak_edit_fail(doc,"Cannot save prefab",path,status); }
        if apply { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[cast<USize>(id.index)-1].prefab = ak_text_copy(path);
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_prefab_spawn(doc: &mut AkDocument, path: Slice<U8>, point: AkWorldPosition, revert: Bool) -> Bool {
        if !ak_tree_path(path) { return ak_edit_fail(doc,"Invalid prefab path",path,0); }
        let file: Buffer<U8> = ak_asset_join(slice(&doc.root,0,len(&doc.root)),path);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),536870912);
        if bytes.status != 0 { return ak_edit_fail(doc,"Cannot read prefab",path,bytes.status); }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes.bytes,0,len(&bytes.bytes)),true);
        let root: AkEntityId = ak_ecs_id_at(&loaded.scene.world,0);
        if loaded.status != 0 || root.index == 0 || loaded.scene.world.entities[cast<USize>(root.index)-1].family.parent.index != 0 {
            return ak_edit_fail(doc,"Invalid prefab",path,loaded.status);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut mode: U32 = 1;
        let mut replace: AkEntityId = zero<AkEntityId>();
        if revert {
            mode = 3; replace = doc.live.selected;
            let group: Buffer<AkEntityId> = ak_family_group(&doc.live.scene.world,replace);
            if len(&group) == 0 { return false; }
            let mut ids: Buffer<AkEntityId> = buffer<AkEntityId>(len(&doc.live.scene.world.entities)+1);
            for row in 0..len(&doc.live.scene.world.order) {
                let id: AkEntityId = ak_ecs_id_at(&doc.live.scene.world,row);
                ids[cast<USize>(id.index)] = id;
            }
            for i in 0..len(&group) { ids[cast<USize>(group[i].index)] = zero<AkEntityId>(); }
            next.scene.physics.config = doc.live.scene.physics.config;
            if !ak_prefab_physics(&mut next.scene,&doc.live.scene,&ids,false,true) {
                return ak_edit_fail(doc,"Cannot replace externally constrained prefab",path,0);
            }
        } else if !ak_edit_physics(&mut next.scene,&doc.live.scene,replace,replace) { return false; }
        next.selected = ak_prefab_copy(&mut next.scene,&loaded.scene,root,mode,replace,point,path);
        if next.selected.index == 0 { return ak_edit_fail(doc,"Prefab must contain one complete hierarchy",path,0); }
        return ak_edit_commit(doc,move next,true);
    }

    fn ak_prefab_action(doc: &mut AkDocument, action: USize) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        let path: Buffer<U8> = ak_edit_copy(&doc.live.scene.world.entities[at].prefab);
        if len(&path) == 0 { return ak_edit_fail(doc,"Select a prefab root",utf8_bytes(""),0); }
        if action == 0 { return ak_prefab_save(doc,slice(&path,0,len(&path)),true); }
        if action == 1 {
            let point: AkWorldPosition = ak_ecs_position(&doc.live.scene.world.entities[at]);
            return ak_prefab_spawn(doc,slice(&path,0,len(&path)),point,true);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        resize(&mut next.scene.world.entities[at].prefab,0);
        return ak_edit_apply(doc,move next,false,false);
    }
}
