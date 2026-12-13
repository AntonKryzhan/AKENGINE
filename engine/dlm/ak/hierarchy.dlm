module ak.hierarchy
import ak.ecs
import ak.asset_path

native {
    fn ak_tree_euler(q: AkQuat) -> AkVec3 {
        let m: AkMat4 = ak_geo_mat_from_quat(q);
        let horizontal: F32 = sqrt(m.values[0]*m.values[0]+m.values[1]*m.values[1]);
        let yaw: F32 = atan2(-m.values[2],horizontal);
        let mut pitch: F32 = atan2(m.values[6],m.values[10]);
        let mut roll: F32 = atan2(m.values[1],m.values[0]);
        if horizontal < 0.000001 {
            pitch = atan2(-m.values[9],m.values[5]);
            roll = 0.0;
        }
        return ak_geo_scale(AkVec3(pitch,yaw,roll),57.29577951308232);
    }

    fn ak_tree_path(path: Slice<U8>) -> Bool {
        if len(path) < 10 || len(path) > 1024 || !ak_asset_logical_path(path) { return false; }
        for i in 0..len(path) { if path[i] < 32 || path[i] == 92 || path[i] == 58 { return false; } }
        return ak_text_equal(slice(&path,len(path)-9,9),utf8_bytes(".akprefab"));
    }

    fn ak_tree_valid_scale(v: AkVec3) -> Bool {
        return ak_geo_vec_finite(v) && abs(v.x) > 0.0000001 && abs(v.y) > 0.0000001 && abs(v.z) > 0.0000001;
    }

    fn ak_tree_product(a: AkVec3, b: AkVec3) -> AkVec3 { return AkVec3(a.x*b.x,a.y*b.y,a.z*b.z); }
    fn ak_tree_ratio(a: AkVec3, b: AkVec3) -> AkVec3 { return AkVec3(a.x/b.x,a.y/b.y,a.z/b.z); }
    fn ak_tree_key(world: &AkWorld, row: USize) -> U32 {
        if len(&world.tree) == len(&world.order) { return world.tree[row]; }
        return world.order[row];
    }

    fn ak_ai_valid(world: &AkWorld, e: &AkEntity) -> Bool {
        if !ak_nav_source_valid(e.surface_nav) || (e.surface_nav.kind == 4 && e.terrain.cells == 0) { return false; }
        if e.agent.mode == 0 { return len(&e.tasks) == 0 && e.goal.index == 0; }
        return (e.surface_nav.kind == 0 || e.surface_nav.kind == 5) && (e.components & 1) != 0 && ak_agent_valid(e.agent) && ak_tasks_valid(&e.tasks) &&
            (e.goal.index == 0 || ak_ecs_row(world,e.goal) != 0);
    }

    fn ak_media_valid(e: &AkEntity, t: AkSequence) -> Bool {
        let audio: Bool = len(&e.clip) != 0;
        if audio && (!ak_sound_valid(e.sound) || len(&e.clip) > 4096 ||
            !ak_asset_logical_path(slice(&e.clip,0,len(&e.clip)))) { return false; }
        for i in 0..len(&e.clip) {
            if e.clip[i] < 32 || e.clip[i] == 58 || e.clip[i] == 92 { return false; }
        }
        if len(&e.keys) > 65536 { return false; }
        for i in 0..len(&e.keys) {
            let k: AkSequenceKey = e.keys[i];
            if !ak_key_valid(k,t,e.widget,audio) { return false; }
            if i != 0 {
                let prior: AkSequenceKey = e.keys[i-1];
                if prior.lane > k.lane || (prior.lane == k.lane && prior.tick >= k.tick) { return false; }
            }
        }
        return true;
    }

    fn ak_widget_index(world: &mut AkWorld) -> Bool {
        resize(&mut world.widgets,0);
        resize(&mut world.decals,0); resize(&mut world.trails,0);
        for i in 0..len(&world.order) {
            let key: U32 = ak_tree_key(&*world,i);
            let e: &AkEntity = &world.entities[cast<USize>(key)-1];
            if !ak_vfx_entity_valid(e) { return false; }
            if e.decal.kind != 0 {
                if len(&world.decals) >= 128 { return false; }
                push(&mut world.decals,cast<USize>(key)-1);
            }
            if e.trail.kind != 0 {
                if len(&world.trails) >= 1024 { return false; }
                push(&mut world.trails,cast<USize>(key)-1);
            }
            if !ak_ai_valid(&*world,e) || !ak_media_valid(e,world.sequence) { return false; }
            if e.widget.kind == 0 { continue; }
            if !ak_widget_valid(e.widget) || !ak_widget_utf8(slice(&e.caption,0,len(&e.caption))) ||
                (e.receiver.index != 0 && ak_ecs_row(&*world,e.receiver) == 0) || (e.components & U32(1)) == 0 { return false; }
            if e.widget.kind == 9 && len(&e.caption) != 0 && !ak_asset_logical_path(slice(&e.caption,0,len(&e.caption))) { return false; }
            if e.family.parent.index != 0 && e.widget.kind == 1 &&
                world.entities[cast<USize>(e.family.parent.index)-1].widget.kind != 0 { return false; }
            push(&mut world.widgets,key);
        }
        world.ui_revision = wrapping_add(world.ui_revision,U64(1));
        return true;
    }

    // Preserve ECS order for simulation. A separate preorder keeps siblings stable.
    fn ak_tree_build(world: &mut AkWorld) -> Bool {
        let n: USize = len(&world.order);
        resize(&mut world.tree,0);
        let mut linked: Bool = false;
        for i in 0..n {
            let at: USize = cast<USize>(world.order[i])-1;
            world.entities[at].family.depth = 0;
            world.entities[at].family.children = 0;
            if world.entities[at].family.parent.index != 0 { linked = true; }
        }
        if !linked { return ak_widget_index(world); }
        let mut first: Buffer<U32> = buffer<U32>(len(&world.entities)+1);
        let mut next: Buffer<U32> = buffer<U32>(len(&world.entities)+1);
        for i in 0..n {
            let child: U32 = world.order[n-i-1];
            let j: USize = cast<USize>(child)-1;
            let p: AkEntityId = world.entities[j].family.parent;
            if p.index != 0 {
                if p.index == child || ak_ecs_row(&*world,p) == 0 { return false; }
                let k: USize = cast<USize>(p.index)-1;
                if (world.entities[j].components & world.entities[k].components & U32(1)) == 0 ||
                    !ak_tree_valid_scale(world.entities[k].transform.value.scale) { return false; }
                world.entities[k].family.children = world.entities[k].family.children+1;
            }
            next[cast<USize>(child)] = first[cast<USize>(p.index)];
            first[cast<USize>(p.index)] = child;
        }
        let mut node: U32 = first[0];
        while node != 0 {
            let at: USize = cast<USize>(node);
            let parent: U32 = world.entities[at-1].family.parent.index;
            if parent != 0 {
                let depth: U32 = world.entities[cast<USize>(parent)-1].family.depth+1;
                if depth > 256 { return false; }
                world.entities[at-1].family.depth = depth;
            }
            push(&mut world.tree,node);
            if first[at] != 0 { node = first[at]; continue; }
            while node != 0 && next[cast<USize>(node)] == 0 {
                node = world.entities[cast<USize>(node)-1].family.parent.index;
            }
            node = next[cast<USize>(node)];
        }
        return len(&world.tree) == n && ak_widget_index(world);
    }

    fn ak_tree_bind(child: &mut AkEntity, base: AkWorldPosition, t: AkEulerTransform, revision: U64) -> Bool {
        if !ak_tree_valid_scale(t.scale) { return false; }
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let delta: AkVec3 = ak_world_relative(ak_ecs_position(&*child),base,1024.0);
        child.family.local = ak_tree_ratio(ak_geo_rotate(inv,delta),t.scale);
        child.family.rotation = ak_geo_quat_normalize(ak_geo_quat_multiply(inv,ak_transform_quat_from_euler(child.transform.value.rotation)));
        child.family.scale = ak_tree_ratio(child.transform.value.scale,t.scale);
        child.family.inherited = revision; child.family.own = child.transform.revision;
        child.family.bound = true;
        return ak_geo_vec_finite(child.family.local) && ak_geo_vec_finite(child.family.scale);
    }

    fn ak_tree_place(child: &mut AkEntity, base: AkWorldPosition, t: AkEulerTransform, revision: U64) -> Bool {
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let delta: AkVec3 = ak_geo_rotate(q,ak_tree_product(child.family.local,t.scale));
        let p: AkWorldPosition = ak_world_add_offset(base,delta,1024.0);
        let mut value: AkEulerTransform = child.transform.value;
        value.position = ak_world_relative(p,zero<AkWorldPosition>(),1024.0);
        value.rotation = ak_tree_euler(ak_geo_quat_normalize(ak_geo_quat_multiply(q,child.family.rotation)));
        value.scale = ak_tree_product(t.scale,child.family.scale);
        if !ak_world_is_finite(p) || !ak_transform_euler_finite(value) || !ak_tree_valid_scale(t.scale) { return false; }
        ak_ecs_set_transform(child,value);
        ak_ecs_set_position(child,p,true);
        child.family.own = child.transform.revision;
        child.family.inherited = revision;
        child.family.moved = true;
        return true;
    }

    // Explicit child edits and physics writes are world-space. Rebase once, then
    // evaluate descendants from cached local TRS only when their parent changes.
    fn ak_tree_sync(world: &mut AkWorld) -> I32 {
        let mut changed: I32 = 0;
        for i in 0..len(&world.tree) {
            let slot: USize = cast<USize>(world.tree[i])-1;
            let family: AkFamily = world.entities[slot].family;
            if family.parent.index == 0 { continue; }
            let at: USize = cast<USize>(family.parent.index)-1;
            let revision: U64 = world.entities[at].transform.revision;
            let bind: Bool = !family.bound || family.own != world.entities[slot].transform.revision;
            if !bind && family.inherited == revision { continue; }
            let base: AkWorldPosition = ak_ecs_position(&world.entities[at]);
            let pose: AkEulerTransform = world.entities[at].transform.value;
            if bind {
                if !ak_tree_bind(&mut world.entities[slot],base,pose,revision) { return -1; }
            } else {
                if !ak_tree_place(&mut world.entities[slot],base,pose,revision) { return -1; }
                changed = 1;
            }
        }
        return changed;
    }
}
