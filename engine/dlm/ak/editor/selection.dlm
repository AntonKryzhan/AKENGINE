module ak.editor.selection
import ak.editor.prefab

native {
    record AkSelection repr(C) {
        marks: Buffer<U32>; revision: U64; anchor: AkEntityId;
    }

    fn ak_selected(s: &AkSelection, live: &AkEditState, key: U32) -> Bool {
        if key == 0 { return false; }
        if live.selected.index == key { return true; }
        let at: USize = cast<USize>(key);
        return live.revision == s.revision && at < len(&s.marks) && s.marks[at] != 0 &&
            at <= len(&live.scene.world.slots) && live.scene.world.slots[at-1].generation == s.marks[at];
    }

    fn ak_select_many(s: &mut AkSelection, live: &mut AkEditState, target: AkEntityId, mods: U32) -> Unit {
        let w: &AkWorld = &live.scene.world;
        if mods == 0 || target.index == 0 || live.revision != s.revision || len(&s.marks) != len(&w.entities)+1 {
            *s = zero<AkSelection>();
            s.anchor = live.selected;
            s.revision = live.revision;
            if mods == 0 || target.index == 0 {
                s.anchor = target;
                live.selected = target;
                return;
            }
            resize(&mut s.marks,len(&w.entities)+1);
            if ak_ecs_row(w,live.selected) != 0 { s.marks[cast<USize>(live.selected.index)] = live.selected.generation; }
        }
        let key: USize = cast<USize>(target.index);
        if (mods & 2) != 0 && ak_ecs_row(w,s.anchor) != 0 {
            let mut inside: Bool = false;
            for i in 0..len(&w.order) {
                let k: U32 = ak_tree_key(w,i);
                let at: USize = cast<USize>(k);
                let edge: Bool = k == target.index || k == s.anchor.index;
                if (inside || edge) && w.entities[at-1].family.detail == 0 { s.marks[at] = w.slots[at-1].generation; }
                else if (mods & 1) == 0 { s.marks[at] = 0; }
                if edge && target.index != s.anchor.index { inside = !inside; }
            }
        } else {
            s.anchor = target;
            if s.marks[key] != 0 && (mods & 1) != 0 {
                s.marks[key] = 0;
                if live.selected.index == target.index {
                    live.selected = zero<AkEntityId>();
                    for i in 0..len(&w.order) {
                        let j: USize = cast<USize>(w.order[i]);
                        if s.marks[j] != 0 { live.selected = ak_ecs_id_at(w,i); break; }
                    }
                }
                return;
            }
            s.marks[key] = target.generation;
        }
        live.selected = target;
    }

    fn ak_select_all(s: &mut AkSelection, live: &mut AkEditState) -> Bool {
        let w: &AkWorld = &live.scene.world;
        *s = zero<AkSelection>();
        s.revision = live.revision;
        resize(&mut s.marks,len(&w.entities)+1);
        for i in 0..len(&w.order) {
            let key: USize = cast<USize>(w.order[i]);
            if w.entities[key-1].family.detail != 0 { continue; }
            s.marks[key] = w.slots[key-1].generation;
            if live.selected.index == 0 { live.selected = ak_ecs_id_at(w,i); }
        }
        s.anchor = live.selected;
        return live.selected.index != 0;
    }

    // One tree walk covers overlapping roots and descendants exactly once.
    fn ak_selection_group(s: &AkSelection, live: &AkEditState) -> Buffer<AkEntityId> {
        let w: &AkWorld = &live.scene.world;
        let mut group: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        let mut depth: U32 = 4294967295;
        for i in 0..len(&w.order) {
            let key: U32 = ak_tree_key(w,i);
            let at: USize = cast<USize>(key)-1;
            let d: U32 = w.entities[at].family.depth;
            if d <= depth {
                if !ak_selected(s,live,key) { depth = 4294967295; continue; }
                depth = d;
            }
            push(&mut group,AkEntityId(key,w.slots[at].generation));
        }
        return move group;
    }

    fn ak_selection_delete(doc: &mut AkDocument, group: &Buffer<AkEntityId>) -> Bool {
        if len(group) == 0 { return false; }
        if len(group) == 1 { return ak_family_delete(doc); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.selected = next.scene.world.entities[cast<USize>((*group)[0].index)-1].family.parent;
        ak_edit_remove_group(&mut next.scene.world,group);
        if next.selected.index == 0 { next.selected = ak_tree_owner(&next.scene.world,ak_ecs_id_at(&next.scene.world,0)); }
        return ak_edit_apply(doc,move next,true,false);
    }

    // Clipboard contains only the copied forest and its physics, never borrowed handles.
    fn ak_selection_clone(dst: &mut AkEditState, src: &AkEditState, group: &Buffer<AkEntityId>,
                          s: &mut AkSelection, mode: U32) -> Bool {
        if len(group) == 0 { return false; }
        let w: &AkWorld = &src.scene.world;
        let mut ids: Buffer<AkEntityId> = buffer<AkEntityId>(len(&w.entities)+1);
        let mut primary: Bool = false;
        if mode == 1 {
            for j in 0..len(&dst.scene.world.order) {
                let current: &AkEntity = &dst.scene.world.entities[cast<USize>(dst.scene.world.order[j])-1];
                if (current.components & U32(4)) != 0 && current.camera.primary { primary = true; break; }
            }
        }
        if !ak_prefab_handles(&mut dst.scene.world,w,group,zero<AkEntityId>(),&mut ids) { return false; }
        let mut marked: AkSelection = zero<AkSelection>();
        resize(&mut marked.marks,len(&dst.scene.world.entities)+1);
        for i in 0..len(group) {
            let key: USize = cast<USize>((*group)[i].index);
            let mut e: AkEntity = ak_edit_entity_copy(&w.entities[key-1]);
            let p: AkEntityId = e.family.parent;
            let parent: AkEntityId = ak_prefab_target(&ids,p,false);
            e.family = zero<AkFamily>();
            e.family.detail = w.entities[key-1].family.detail;
            e.family.parent = parent;
            ak_prefab_land(&mut e.terrain,&ids,w,mode == 2);
            e.goal = ak_prefab_target(&ids,e.goal,mode == 2);
            e.health.fragments = ak_prefab_target(&ids,e.health.fragments,mode == 2);
            if e.health.fragments.index == 0 { e.health.pieces = 0; }
            e.receiver = ak_prefab_target(&ids,e.receiver,mode == 2);
            e.shot.target = ak_prefab_target(&ids,e.shot.target,mode == 2);
            for j in 0..len(&e.behaviours) {
                e.behaviours[j].target = ak_prefab_target(&ids,e.behaviours[j].target,mode == 2);
            }
            if len(&e.keys) != 0 {
                if dst.scene.world.sequence.duration == 0 { dst.scene.world.sequence = w.sequence; }
                for j in 0..len(&e.keys) {
                    if dst.scene.world.sequence.duration < e.keys[j].tick { dst.scene.world.sequence.duration = e.keys[j].tick; }
                }
            }
            if mode != 0 {
                if e.camera.primary {
                    e.camera.primary = mode == 1 && !primary;
                    if (e.components & U32(4)) != 0 { primary = true; }
                }
                if parent.index == 0 {
                    let mut base: Buffer<U8> = ak_edit_copy(&e.name);
                    if mode == 2 { e.family.parent = p; ak_text_append(&mut base,utf8_bytes("_Copy")); }
                    e.name = ak_edit_unique_name(&dst.scene.world,slice(&base,0,len(&base)),0);
                }
                if mode == 2 {
                    let pos: AkWorldPosition = ak_ecs_position(&e);
                    ak_edit_position(&mut e,ak_world_add_offset(pos,AkVec3(0.5,0.0,0.5),1024.0));
                }
            }
            let id: AkEntityId = ids[key];
            if parent.index == 0 {
                marked.marks[cast<USize>(id.index)] = id.generation;
                if i == 0 || key == cast<USize>(src.selected.index) { dst.selected = id; }
            }
            dst.scene.world.entities[cast<USize>(id.index)-1] = move e;
        }
        if !ak_tree_build(&mut dst.scene.world) || ak_tree_sync(&mut dst.scene.world) < 0 ||
            !ak_prefab_physics(&mut dst.scene,&src.scene,&ids,mode != 0,false) { return false; }
        ak_physics_sync_transforms(&mut dst.scene.physics,&dst.scene.world);
        marked.anchor = dst.selected;
        *s = move marked;
        return true;
    }

    // Bind only the new entity slots when the source library is still resident.
    // Shared terrain is detached on its first edit. Streaming terrain owns its tile state.
    fn ak_clone_resident(doc: &AkDocument, next: &AkEditState, group: &Buffer<AkEntityId>, paste: Bool) -> Bool {
        let lib: &AkMeshLibrary = &doc.library;
        let w: &AkWorld = &next.scene.world;
        if lib.generation == 0 || len(&w.order) != len(&doc.live.scene.world.order)+len(group) { return false; }
        if paste && (doc.copied_generation != lib.generation || len(&doc.copied_slots) != len(group)) { return false; }
        for i in 0..len(group) {
            let mut slot: USize = cast<USize>((*group)[i].index)-1;
            if paste { slot = doc.copied_slots[i]; }
            if slot >= len(&lib.bindings) || slot >= len(&doc.live.scene.world.entities) { return false; }
            let at: USize = cast<USize>(w.order[len(&doc.live.scene.world.order)+i])-1;
            let e: &AkEntity = &w.entities[at];
            if e.terrain.streaming || ak_forest_present(&e.terrain) || e.terrain.scatter != 0 || (e.widget.kind == 9 && slot >= len(&lib.ui_images)) || e.life.source.index != 0 { return false; }
            if (e.components & U32(17)) == 17 && lib.bindings[slot].mesh == 0 { return false; }
            if at < len(&doc.live.scene.world.slots) && ak_ecs_row(&doc.live.scene.world,AkEntityId(cast<U32>(at+1),doc.live.scene.world.slots[at].generation)) != 0 { return false; }
        }
        return true;
    }

    fn ak_clone_publish(doc: &mut AkDocument, group: &Buffer<AkEntityId>, paste: Bool) -> Unit {
        let w: &AkWorld = &doc.live.scene.world;
        resize(&mut doc.library.bindings,len(&w.entities));
        resize(&mut doc.library.rotations,len(&w.entities));
        if len(&doc.library.ui_images) != 0 { resize(&mut doc.library.ui_images,len(&w.entities)); }
        for i in 0..len(group) {
            let mut slot: USize = cast<USize>((*group)[i].index)-1;
            if paste { slot = doc.copied_slots[i]; }
            let at: USize = cast<USize>(w.order[len(&w.order)-len(group)+i])-1;
            let binding: AkMeshBinding = doc.library.bindings[slot];
            doc.library.bindings[at] = binding;
            if at < len(&doc.library.ui_images) && slot < len(&doc.library.ui_images) {
                doc.library.ui_images[at] = doc.library.ui_images[slot];
            }
            ak_render_rotation(&mut doc.library,at,w.entities[at].transform.value.rotation);
        }
        if doc.resident_generation != doc.library.generation || doc.live.assets < doc.resident_start || doc.live.assets > doc.resident_end {
            doc.resident_generation = doc.library.generation;
            doc.resident_start = doc.live.assets;
        }
        doc.resident_end = doc.next;
        doc.live.assets = doc.next;
    }

    fn ak_selection_action(doc: &mut AkDocument, s: &mut AkSelection, clip: &mut AkEditState, id: U32) -> Bool {
        if id == 91 { return ak_select_all(s,&mut doc.live); }
        let mut group: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        if id == 93 {
            for i in 0..len(&clip.scene.world.order) { push(&mut group,ak_ecs_id_at(&clip.scene.world,i)); }
        } else { group = ak_selection_group(&*s,&doc.live); }
        if len(&group) == 0 { return false; }
        let mut marked: AkSelection = zero<AkSelection>();
        if id == 92 || id == 94 {
            let mut copy: AkEditState = zero<AkEditState>();
            copy.scene.physics = ak_physics_default();
            if !ak_selection_clone(&mut copy,&doc.live,&group,&mut marked,0) { return false; }
            *clip = move copy;
            doc.copied_generation = doc.library.generation;
            resize(&mut doc.copied_slots,len(&group));
            for i in 0..len(&group) { doc.copied_slots[i] = cast<USize>(group[i].index)-1; }
            if id == 92 { return true; }
        }
        if id == 94 || id == 5 {
            if !ak_selection_delete(doc,&group) { return false; }
            *s = zero<AkSelection>();
            return true;
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_edit_physics(&mut next.scene,&doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) { return false; }
        if id == 93 {
            if !ak_selection_clone(&mut next,&*clip,&group,&mut marked,1) { return false; }
        } else if !ak_selection_clone(&mut next,&doc.live,&group,&mut marked,2) { return false; }
        let resident: Bool = ak_clone_resident(&*doc,&next,&group,id == 93);
        if !ak_edit_commit(doc,move next,!resident) { return false; }
        if resident { ak_clone_publish(doc,&group,id == 93); }
        marked.revision = doc.live.revision;
        *s = move marked;
        return true;
    }
}
