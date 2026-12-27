module ak.editor.prefab
import ak.editor.document
import ak.settings
import ak.editor.properties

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

    fn ak_prefab_land(t: &mut AkTerrain, ids: &Buffer<AkEntityId>, src: &AkWorld, keep: Bool) -> Unit {
        if t.cells == 0 { return; }
        for i in 0..len(&t.palette) {
            let old: AkEntityId = AkEntityId(t.palette[i].index,t.palette[i].generation);
            let mapped: AkEntityId = ak_prefab_target(ids,old,keep);
            t.palette[i].index = mapped.index; t.palette[i].generation = mapped.generation;
        }
        if t.scatter != 0 {
            let old: AkEntityId = AkEntityId(t.scatter,t.scatter_generation);
            let mut mapped: AkEntityId = zero<AkEntityId>();
            if ak_ecs_row(src,old) != 0 { mapped = ak_prefab_target(ids,old,keep); }
            t.scatter = mapped.index; t.scatter_generation = mapped.generation;
        }
        for j in 0..len(&t.nodes) {
            let n: &mut AkLandNode = &mut t.nodes[j];
            if n.kind != 77 || n.amount == 0.0 { continue; }
            let old: AkEntityId = AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail));
            let mut mapped: AkEntityId = zero<AkEntityId>();
            if ak_ecs_row(src,old) != 0 { mapped = ak_prefab_target(ids,old,keep); }
            n.amount = cast<F32>(mapped.index); n.detail = cast<F32>(mapped.generation);
        }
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
                if mode != 2 { item.prefab = ak_text_copy(path); item.prefab_rev = 0; }
            }
            ak_prefab_land(&mut item.terrain,&ids,&src.world,mode == 2);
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

    // Immutable content snapshots let an instance distinguish inherited values from its own edits.
    fn ak_link_file(root: &Buffer<U8>, stamp: U64) -> Buffer<U8> {
        let mut path: Buffer<U8> = ak_text_copy(utf8_bytes(".akrefs/"));
        ak_text_unsigned(&mut path,stamp);
        ak_text_append(&mut path,utf8_bytes(".akbase"));
        return ak_asset_join(slice(root,0,len(root)),slice(&path,0,len(&path)));
    }

    fn ak_link_cache(root: &Buffer<U8>, scene: &AkScene) -> U64 {
        let mut data_: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(scene,&mut data_) != 0 { return 0; }
        let stamp: U64 = ak_edit_digest(&data_);
        let path: Buffer<U8> = ak_link_file(root,stamp);
        let full: Slice<U8> = slice(&path,0,len(&path));
        if os_file_size(full).status == 0 { return stamp; }
        if os_make_directories(slice(&path,0,ak_settings_parent(full))) != 0 ||
            os_file_write_atomic(full,slice(&data_,0,len(&data_))) != 0 { return 0; }
        return stamp;
    }

    // Merge canonical scene records. The key is the record type, local handle and
    // occurrence. Quoted UTF-8 fields, including escaped quotes, stay indivisible.
    record AkLinkRow repr(C) { start: USize; count: USize; key: U64; used: Bool; }
    fn ak_link_token(s: Slice<U8>, pos: &mut USize) -> AkSceneSpan {
        while *pos < len(s) && s[*pos] <= 32 { *pos = *pos+1; }
        let at: USize = *pos;
        if at < len(s) && s[at] == 34 {
            *pos = *pos+1;
            while *pos < len(s) {
                let b: U8 = s[*pos]; *pos = *pos+1;
                if b == 34 { break; }
                if b == 92 && *pos < len(s) { *pos = *pos+1; }
            }
        } else { while *pos < len(s) && s[*pos] > 32 { *pos = *pos+1; } }
        return AkSceneSpan(at,*pos-at,0,false);
    }

    fn ak_link_rows(s: &Buffer<U8>) -> Buffer<AkLinkRow> {
        let mut rows: Buffer<AkLinkRow> = buffer<AkLinkRow>(0);
        let mut i: USize = 0;
        while i < len(s) {
            let at: USize = i;
            while i < len(s) && (*s)[i] != 10 { i = i+1; }
            let row: Slice<U8> = slice(s,at,i-at);
            let mut k: USize = 0;
            let nameSpan: AkSceneSpan = ak_link_token(row,&mut k); let name: Slice<U8> = slice(&row,nameSpan.start,nameSpan.count);
            if len(name) != 0 && !ak_text_equal(name,utf8_bytes("name")) && !ak_text_equal(name,utf8_bytes("AKSCENE")) {
                ak_link_token(row,&mut k); ak_link_token(row,&mut k);
                push(&mut rows,AkLinkRow(at,i-at,ak_asset_hash(slice(s,at,k),14695981039346656037),false));
            }
            i = i+1;
        }
        return move rows;
    }

    fn ak_link_find(rows: &mut Buffer<AkLinkRow>, key: U64, near_: USize) -> AkLinkRow {
        if near_ < len(rows) && (*rows)[near_].key == key && !(*rows)[near_].used {
            (*rows)[near_].used = true; return (*rows)[near_];
        }
        for i in 0..len(rows) {
            if !(*rows)[i].used && (*rows)[i].key == key { (*rows)[i].used = true; return (*rows)[i]; }
        }
        return zero<AkLinkRow>();
    }

    fn ak_link_merge(base: &Buffer<U8>, local: &Buffer<U8>, fresh: &Buffer<U8>) -> AkSceneLoad {
        let mut old: Buffer<AkLinkRow> = ak_link_rows(base);
        let mut now: Buffer<AkLinkRow> = ak_link_rows(local);
        let src: Buffer<AkLinkRow> = ak_link_rows(fresh);
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("AKSCENE 39\nname \"Linked\"\n"));
        for i in 0..len(&src) {
            let a: AkLinkRow = ak_link_find(&mut old,src[i].key,i);
            let b: AkLinkRow = ak_link_find(&mut now,src[i].key,i);
            if a.count != 0 && b.count == 0 { continue; }
            let v: Slice<U8> = slice(fresh,src[i].start,src[i].count);
            let u: Slice<U8> = slice(base,a.start,a.count);
            let w: Slice<U8> = slice(local,b.start,b.count);
            if b.count == 0 || ak_text_equal(u,w) { ak_text_append(&mut out,v); }
            else if a.count == 0 || ak_text_equal(u,v) { ak_text_append(&mut out,w); }
            else {
                let mut x: USize = 0; let mut y: USize = 0; let mut z: USize = 0;
                while z < len(v) {
                    let sourceSpan: AkSceneSpan = ak_link_token(v,&mut z); let source: Slice<U8> = slice(&v,sourceSpan.start,sourceSpan.count);
                    let beforeSpan: AkSceneSpan = ak_link_token(u,&mut x); let before: Slice<U8> = slice(&u,beforeSpan.start,beforeSpan.count);
                    let valueSpan: AkSceneSpan = ak_link_token(w,&mut y); let value: Slice<U8> = slice(&w,valueSpan.start,valueSpan.count);
                    if len(value) == 0 || len(before) == 0 { return AkSceneLoad(zero<AkScene>(),-1,0); }
                    if ak_text_equal(before,value) { ak_text_append(&mut out,source); }
                    else { ak_text_append(&mut out,value); }
                    if z < len(v) { push(&mut out,U8(32)); }
                }
                if x < len(u) || y < len(w) { return AkSceneLoad(zero<AkScene>(),-1,0); }
            }
            push(&mut out,U8(10));
        }
        for i in 0..len(&now) {
            let b: AkLinkRow = now[i];
            if b.used { continue; }
            let a: AkLinkRow = ak_link_find(&mut old,b.key,i);
            if a.count != 0 {
                if !ak_text_equal(slice(base,a.start,a.count),slice(local,b.start,b.count)) { return AkSceneLoad(zero<AkScene>(),-1,0); }
                continue;
            }
            ak_text_append(&mut out,slice(local,b.start,b.count)); push(&mut out,U8(10));
        }
        return ak_scene_parse_mode(slice(&out,0,len(&out)),true);
    }

    fn ak_link_flat(src: &AkScene, id: AkEntityId, output: &mut Buffer<U8>) -> Bool {
        let mut scene: AkScene = AkScene(ak_text_copy(utf8_bytes("Linked")),zero<AkWorld>(),ak_physics_default(),zero<AkCharacterSystem>());
        let key: AkEntityId = ak_prefab_copy(&mut scene,src,id,0,zero<AkEntityId>(),zero<AkWorldPosition>(),utf8_bytes(""));
        if key.index == 0 { return false; }
        let at: USize = cast<USize>(key.index)-1;
        scene.world.entities[at].name = ak_text_copy(utf8_bytes("Root"));
        ak_ecs_set_transform(&mut scene.world.entities[at],AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_edit_position(&mut scene.world.entities[at],zero<AkWorldPosition>());
        if ak_tree_sync(&mut scene.world) < 0 { return false; }
        ak_physics_sync_transforms(&mut scene.physics,&scene.world);
        return ak_scene_encode(&scene,output) == 0;
    }

    fn ak_link_take(scene: &mut AkScene) -> AkScene { return move *scene; }

    fn ak_link_update(scene: &mut AkScene, id: AkEntityId, path: Slice<U8>, root: &Buffer<U8>, source: &AkScene, stamp: U64) -> Bool {
        let at: USize = cast<USize>(id.index)-1;
        let old: U64 = scene.world.entities[at].prefab_rev;
        if old == stamp { return true; }
        if old == 0 { scene.world.entities[at].prefab_rev = stamp; return true; }
        let file: Buffer<U8> = ak_link_file(root,old);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),536870912);
        if bytes.status != 0 || ak_edit_digest(&bytes.bytes) != old { return false; }
        let original: AkSceneLoad = ak_scene_parse_mode(slice(&bytes.bytes,0,len(&bytes.bytes)),true);
        if original.status != 0 { return false; }
        let mut base: Buffer<U8> = buffer<U8>(0);
        let mut local: Buffer<U8> = buffer<U8>(0);
        let mut fresh: Buffer<U8> = buffer<U8>(0);
        if !ak_link_flat(&original.scene,ak_ecs_id_at(&original.scene.world,0),&mut base) ||
            !ak_link_flat(&*scene,id,&mut local) || !ak_link_flat(source,ak_ecs_id_at(&source.world,0),&mut fresh) { return false; }
        let merged: AkSceneLoad = ak_link_merge(&base,&local,&fresh);
        if merged.status != 0 { return false; }
        let mut work: AkDocument = zero<AkDocument>();
        work.live.scene = ak_link_take(scene);
        work.live.selected = id;
        let point: AkWorldPosition = ak_ecs_position(&work.live.scene.world.entities[at]);
        let ok: Bool = ak_link_place(&mut work,&merged.scene,ak_ecs_id_at(&merged.scene.world,0),path,point,true,stamp,true);
        *scene = move work.live.scene;
        return ok;
    }

    fn ak_link_expand(scene: &mut AkScene, root: &Buffer<U8>, chain: &mut Buffer<U64>, depth: USize) -> Bool {
        if depth > 24 { return false; }
        let mut ids: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        for i in 0..len(&scene.world.order) {
            let key: U32 = ak_tree_key(&scene.world,i);
            if len(&scene.world.entities[cast<USize>(key)-1].prefab) != 0 {
                push(&mut ids,AkEntityId(key,scene.world.slots[cast<USize>(key)-1].generation));
            }
        }
        let mut done: Buffer<U64> = buffer<U64>(0);
        for i in 0..len(&ids) {
            let id: AkEntityId = ids[i];
            if ak_ecs_row(&scene.world,id) == 0 { continue; }
            let name: Buffer<U8> = ak_edit_copy(&scene.world.entities[cast<USize>(id.index)-1].prefab);
            let path: Slice<U8> = slice(&name,0,len(&name));
            if len(path) == 0 { continue; }
            let code: U64 = ak_edit_digest(&name);
            for j in 0..len(chain) { if (*chain)[j] == code { return false; } }
            let mut seen: Bool = false;
            for j in 0..len(&done) { if done[j] == code { seen = true; break; } }
            if seen { continue; }
            push(&mut done,code);
            let file: Buffer<U8> = ak_asset_join(slice(root,0,len(root)),path);
            let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),536870912);
            if bytes.status != 0 { return false; }
            let mut asset: AkSceneLoad = ak_scene_parse_mode(slice(&bytes.bytes,0,len(&bytes.bytes)),true);
            if asset.status != 0 || len(&asset.scene.world.order) == 0 { return false; }
            push(chain,code);
            if !ak_link_expand(&mut asset.scene,root,chain,depth+1) { return false; }
            resize(chain,len(chain)-1);
            let stamp: U64 = ak_link_cache(root,&asset.scene);
            if stamp == 0 { return false; }
            for j in i..len(&ids) {
                let which: AkEntityId = ids[j];
                if ak_ecs_row(&scene.world,which) == 0 { continue; }
                if ak_edit_equal(&scene.world.entities[cast<USize>(which.index)-1].prefab,path) &&
                    !ak_link_update(scene,which,path,root,&asset.scene,stamp) { return false; }
            }
        }
        return true;
    }

    fn ak_link_revert_field(doc: &mut AkDocument, field_: USize) -> Bool {
        let selected: AkEntityId = doc.live.selected;
        let mut id: AkEntityId = selected;
        let mut stamp: U64 = 0;
        for depth in 0..len(&doc.live.scene.world.order) {
            if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
            let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(id.index)-1];
            stamp = e.prefab_rev;
            if stamp != 0 { break; }
            id = e.family.parent;
        }
        if stamp == 0 { return false; }
        let file: Buffer<U8> = ak_link_file(&doc.root,stamp);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),536870912);
        if bytes.status != 0 || ak_edit_digest(&bytes.bytes) != stamp { return false; }
        let base: AkSceneLoad = ak_scene_parse_mode(slice(&bytes.bytes,0,len(&bytes.bytes)),true);
        if base.status != 0 { return false; }
        let ids: Buffer<AkEntityId> = ak_family_group(&doc.live.scene.world,id);
        let source: Buffer<AkEntityId> = ak_family_group(&base.scene.world,ak_ecs_id_at(&base.scene.world,0));
        for i in 0..len(&ids) {
            if ids[i].index != selected.index || i >= len(&source) { continue; }
            let e: &AkEntity = &base.scene.world.entities[cast<USize>(source[i].index)-1];
            if !ak_property_present(e,field_) { return false; }
            let text: Buffer<U8> = ak_property_text(e,field_,false);
            return ak_edit_property(doc,field_,slice(&text,0,len(&text)));
        }
        return false;
    }

    fn ak_link_refresh(doc: &mut AkDocument) -> Bool {
        let mut linked: Bool = false;
        for i in 0..len(&doc.live.scene.world.order) {
            if len(&doc.live.scene.world.entities[cast<USize>(doc.live.scene.world.order[i])-1].prefab) != 0 { linked = true; break; }
        }
        if !linked { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let none: AkEntityId = zero<AkEntityId>();
        if !ak_edit_physics(&mut next.scene,&doc.live.scene,none,none) { return false; }
        let mut chain: Buffer<U64> = buffer<U64>(0);
        if !ak_link_expand(&mut next.scene,&doc.root,&mut chain,0) {
            return ak_edit_fail(doc,"Prefab dependency missing, cyclic or conflicting. Original instances retained",utf8_bytes(""),0);
        }
        let mut before: Buffer<U8> = buffer<U8>(0);
        let mut after: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&doc.live.scene,&mut before) != 0 || ak_scene_encode(&next.scene,&mut after) != 0 { return false; }
        if ak_edit_equal(&before,slice(&after,0,len(&after))) { return true; }
        if ak_ecs_row(&next.scene.world,next.selected) == 0 { next.selected = ak_ecs_id_at(&next.scene.world,0); }
        return ak_edit_commit(doc,move next,true);
    }

    fn ak_edit_reload(doc: &mut AkDocument) -> Bool {
        if !ak_document_read(doc) { return false; }
        ak_link_refresh(doc);
        return true;
    }

    fn ak_prefab_save(doc: &mut AkDocument, path: Slice<U8>, apply: Bool) -> Bool {
        return ak_prefab_publish(doc,path,apply,false);
    }

    fn ak_prefab_publish(doc: &mut AkDocument, path: Slice<U8>, apply: Bool, variant: Bool) -> Bool {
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
        let owner: &AkEntity = &doc.live.scene.world.entities[cast<USize>(id.index)-1];
        if len(&owner.prefab) != 0 && !ak_edit_equal(&owner.prefab,path) && (apply || variant) {
            output.world.entities[cast<USize>(root.index)-1].prefab = ak_edit_copy(&owner.prefab);
            output.world.entities[cast<USize>(root.index)-1].prefab_rev = owner.prefab_rev;
        } else if apply && present.status == 0 && ak_edit_equal(&owner.prefab,path) {
            let previous: OsRead = os_file_read(full,536870912);
            if previous.status != 0 { return false; }
            let base: AkSceneLoad = ak_scene_parse_mode(slice(&previous.bytes,0,len(&previous.bytes)),true);
            if base.status != 0 || len(&base.scene.world.order) == 0 { return false; }
            let old: &AkEntity = &base.scene.world.entities[cast<USize>(base.scene.world.order[0])-1];
            if len(&old.prefab) != 0 {
                output.world.entities[cast<USize>(root.index)-1].prefab = ak_edit_copy(&old.prefab);
                output.world.entities[cast<USize>(root.index)-1].prefab_rev = old.prefab_rev;
            }
        }
        let mut chain: Buffer<U64> = buffer<U64>(0);
        push(&mut chain,ak_asset_hash(path,14695981039346656037));
        if !ak_link_expand(&mut output,&doc.root,&mut chain,0) {
            return ak_edit_fail(doc,"Cycle or conflicting prefab dependency",path,0);
        }
        let status: I32 = ak_scene_save(&output,full);
        if status != 0 { return ak_edit_fail(doc,"Cannot save prefab",path,status); }
        if apply { return true; }
        let stamp: U64 = ak_link_cache(&doc.root,&output);
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[cast<USize>(id.index)-1].prefab = ak_text_copy(path);
        next.scene.world.entities[cast<USize>(id.index)-1].prefab_rev = stamp;
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_prefab_spawn(doc: &mut AkDocument, path: Slice<U8>, point: AkWorldPosition, revert: Bool) -> Bool {
        if !ak_tree_path(path) { return ak_edit_fail(doc,"Invalid prefab path",path,0); }
        let file: Buffer<U8> = ak_asset_join(slice(&doc.root,0,len(&doc.root)),path);
        let bytes: OsRead = os_file_read(slice(&file,0,len(&file)),536870912);
        if bytes.status != 0 { return ak_edit_fail(doc,"Cannot read prefab",path,bytes.status); }
        let mut loaded: AkSceneLoad = ak_scene_parse_mode(slice(&bytes.bytes,0,len(&bytes.bytes)),true);
        let root: AkEntityId = ak_ecs_id_at(&loaded.scene.world,0);
        if loaded.status != 0 || root.index == 0 || loaded.scene.world.entities[cast<USize>(root.index)-1].family.parent.index != 0 {
            return ak_edit_fail(doc,"Invalid prefab",path,loaded.status);
        }
        let mut source: AkScene = move loaded.scene;
        let mut chain: Buffer<U64> = buffer<U64>(0);
        if !ak_link_expand(&mut source,&doc.root,&mut chain,0) { return ak_edit_fail(doc,"Cannot resolve prefab links",path,0); }
        let stamp: U64 = ak_link_cache(&doc.root,&source);
        return ak_link_place(doc,&source,root,path,point,revert,stamp,false);
    }

    fn ak_link_place(doc: &mut AkDocument, source: &AkScene, root: AkEntityId, path: Slice<U8>, point: AkWorldPosition,
                     revert: Bool, stamp: U64, batch: Bool) -> Bool {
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
        next.selected = ak_prefab_copy(&mut next.scene,source,root,mode,replace,point,path);
        if next.selected.index == 0 { return ak_edit_fail(doc,"Prefab must contain one complete hierarchy",path,0); }
        next.scene.world.entities[cast<USize>(next.selected.index)-1].prefab_rev = stamp;
        if !batch { return ak_edit_commit(doc,move next,true); }
        doc.live = move next;
        return true;
    }

    fn ak_prefab_action(doc: &mut AkDocument, action: USize) -> Bool {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        let path: Buffer<U8> = ak_edit_copy(&doc.live.scene.world.entities[at].prefab);
        if len(&path) == 0 { return ak_edit_fail(doc,"Select a prefab root",utf8_bytes(""),0); }
        if action == 0 { return ak_prefab_save(doc,slice(&path,0,len(&path)),true) && ak_link_refresh(doc); }
        if action == 1 {
            let point: AkWorldPosition = ak_ecs_position(&doc.live.scene.world.entities[at]);
            return ak_prefab_spawn(doc,slice(&path,0,len(&path)),point,true);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        resize(&mut next.scene.world.entities[at].prefab,0);
        next.scene.world.entities[at].prefab_rev = 0;
        return ak_edit_apply(doc,move next,false,false);
    }
}
