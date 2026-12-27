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

    fn ak_sprite_opacity_track(e: &AkEntity) -> Bool {
        return e.widget.kind == 0 && (e.components & U32(64)) != 0;
    }

    fn ak_entity_key_valid(e: &AkEntity, k: AkSequenceKey, t: AkSequence) -> Bool {
        if k.lane == 5 && ak_sprite_opacity_track(e) {
            return is_finite(k.value) && k.value >= 0.0 && k.value <= 1.0 && k.curve <= 5 && t.duration != 0 && k.tick <= t.duration;
        }
        return ak_key_valid(k,t,e.widget,len(&e.clip) != 0);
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
            if !ak_entity_key_valid(e,k,t) { return false; }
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
    // Keep DFS order for the editor. Simulation has a separate, stable order by depth.
    fn ak_tree_compile(world: &mut AkWorld) -> Bool {
        if len(&world.tree) < 256 { return true; }
        let mut counts: Array<USize,257> = zero<Array<USize,257>>();
        let mut offsets: Array<USize,257> = zero<Array<USize,257>>();
        for i in 0..len(&world.tree) {
            let at: USize = cast<USize>(world.tree[i])-1;
            let d: USize = cast<USize>(world.entities[at].family.depth);
            counts[d] = counts[d]+1;
        }
        let mut graph: AkWorkGraph = zero<AkWorkGraph>();
        let mut total: USize = 0;
        for d in 1..257 {
            if counts[d] == 0 { break; }
            offsets[d] = total;
            let node: USize = ak_work_add(&mut graph,total,counts[d],2,0,cast<U64>(counts[d]));
            if node != 0 && !ak_work_after(&mut graph,node-1,node) { return false; }
            total = total+counts[d];
        }
        if total < 256 { return true; }
        resize(&mut world.hierarchy.ids,total);
        for i in 0..len(&world.tree) {
            let id: U32 = world.tree[i];
            let slot: USize = cast<USize>(id)-1;
            let d: USize = cast<USize>(world.entities[slot].family.depth);
            if d == 0 { continue; }
            world.hierarchy.ids[offsets[d]] = AkEntityId(id,world.slots[slot].generation);
            offsets[d] = offsets[d]+1;
        }
        world.hierarchy.plan = ak_jobs_compile(&mut graph,64);
        return world.hierarchy.plan.valid;
    }

    fn ak_tree_children(f: AkFamily) -> U32 {
        return f.children-f.grass-f.trees;
    }

    fn ak_tree_owner(world: &AkWorld, id: AkEntityId) -> AkEntityId {
        if ak_ecs_row(world,id) == 0 { return zero<AkEntityId>(); }
        let family: AkFamily = world.entities[cast<USize>(id.index)-1].family;
        if family.detail != 0 { return family.parent; }
        return id;
    }

    fn ak_plant_asset(e: &AkEntity) -> Bool {
        let n: USize = len(&e.mesh.mesh);
        return (e.components & U32(17)) == 17 && e.terrain.cells == 0 && n > 6 &&
            ak_text_equal(slice(&e.mesh.mesh,0,6),utf8_bytes("asset:")) && ak_asset_logical_path(slice(&e.mesh.mesh,6,n-6));
    }

    fn ak_palette_valid(w: &AkWorld, at: USize) -> Bool {
        let t: &AkTerrain = &w.entities[at].terrain;
        if t.cells == 0 || len(&t.palette) > 40 { return false; }
        for i in 0..len(&t.palette) {
            let item: AkPlantSlot = t.palette[i];
            if item.key == 0 || item.key > 40 || ak_ecs_row(w,AkEntityId(item.index,item.generation)) == 0 { return false; }
            let e: &AkEntity = &w.entities[cast<USize>(item.index)-1];
            if e.family.detail != 3 || e.family.parent.index != cast<U32>(at+1) ||
                e.family.parent.generation != w.slots[at].generation || !ak_plant_asset(e) { return false; }
            for j in 0..i {
                let other: AkPlantSlot = t.palette[j];
                if other.key == item.key || (other.index == item.index && (item.key <= 20) == (other.key <= 20)) { return false; }
            }
        }
        return true;
    }

    fn ak_tree_build(world: &mut AkWorld) -> Bool {
        world.hierarchy = zero<AkTreeJobs>();
        let n: USize = len(&world.order);
        resize(&mut world.tree,0);
        resize(&mut world.regions,0); resize(&mut world.nav_agents,0);
        let mut linked: Bool = false;
        for i in 0..n {
            let at: USize = cast<USize>(world.order[i])-1;
            if len(&world.entities[at].terrain.palette) != 0 && !ak_palette_valid(&*world,at) { return false; }
            if world.entities[at].agent.mode != 0 { push(&mut world.nav_agents,world.order[i]); }
            let region: AkRegionSource = world.entities[at].region;
            if region.mode != 0 {
                if !ak_region_valid(region) || (world.entities[at].components & U32(1)) == 0 || world.entities[at].family.detail != 0 { return false; }
                if region.mode < 4 {
                    let mut pos: USize = len(&world.regions);
                    if pos >= 32 { return false; }
                    push(&mut world.regions,world.order[i]);
                    while pos != 0 && world.entities[cast<USize>(world.regions[pos-1])-1].region.priority < region.priority {
                        world.regions[pos] = world.regions[pos-1];
                        pos = pos-1;
                    }
                    world.regions[pos] = world.order[i];
                }
            }
            world.entities[at].family.depth = 0;
            world.entities[at].family.children = 0;
            world.entities[at].family.grass = 0;
            world.entities[at].family.trees = 0;
            if world.entities[at].family.detail != 0 && world.entities[at].family.parent.index == 0 { return false; }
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
                if world.entities[k].family.detail != 0 { return false; }
                if world.entities[j].family.detail != 0 {
                    if world.entities[k].terrain.cells == 0 || world.entities[j].family.detail > 5 { return false; }
                    let ref_: Slice<U8> = slice(&world.entities[j].mesh.mesh,0,len(&world.entities[j].mesh.mesh));
                    if world.entities[j].family.detail == 3 {
                        // An owned prototype provides the mesh and materials, never a second visible tree.
                        if (world.entities[j].components & U32(17)) != 17 || world.entities[j].terrain.cells != 0 || len(ref_) == 0 { return false; }
                    } else if world.entities[j].family.detail >= 4 {
                        if !ak_plant_asset(&world.entities[j]) { return false; }
                        if world.entities[j].family.detail == 5 { world.entities[k].family.trees = world.entities[k].family.trees+1; }
                        else { world.entities[k].family.grass = world.entities[k].family.grass+1; }
                    } else if ak_text_equal(ref_,utf8_bytes("builtin:grass")) { world.entities[k].family.grass = world.entities[k].family.grass+1; }
                    else if ak_text_equal(ref_,utf8_bytes("builtin:pine")) { world.entities[k].family.trees = world.entities[k].family.trees+1; }
                    else { return false; }
                }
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
        return len(&world.tree) == n && ak_widget_index(world) && ak_tree_compile(world);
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

    record AkTreeDelta repr(C) { action: I32; position: AkWorldPosition; value: AkEulerTransform; }

    fn ak_tree_delta(family: AkFamily, base: AkWorldPosition, t: AkEulerTransform) -> AkTreeDelta {
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let delta: AkVec3 = ak_geo_rotate(q,ak_tree_product(family.local,t.scale));
        let p: AkWorldPosition = ak_world_add_offset(base,delta,1024.0);
        let mut value: AkEulerTransform = zero<AkEulerTransform>();
        value.position = ak_world_relative(p,zero<AkWorldPosition>(),1024.0);
        value.rotation = ak_tree_euler(ak_geo_quat_normalize(ak_geo_quat_multiply(q,family.rotation)));
        value.scale = ak_tree_product(t.scale,family.scale);
        if !ak_world_is_finite(p) || !ak_transform_euler_finite(value) || !ak_tree_valid_scale(t.scale) {
            return AkTreeDelta(-1,p,value);
        }
        return AkTreeDelta(1,p,value);
    }

    fn ak_tree_apply(child: &mut AkEntity, change: AkTreeDelta, revision: U64) -> Unit {
        ak_ecs_set_transform(child,change.value);
        ak_ecs_set_position(child,change.position,true);
        child.family.own = child.transform.revision;
        child.family.inherited = revision;
        child.family.moved = true;
    }

    fn ak_tree_place(child: &mut AkEntity, base: AkWorldPosition, t: AkEulerTransform, revision: U64) -> Bool {
        let change: AkTreeDelta = ak_tree_delta(child.family,base,t);
        if change.action < 0 { return false; }
        ak_tree_apply(child,change,revision);
        return true;
    }

    fn ak_tree_job(row: USize, world: &AkWorld) -> AkTreeDelta guarantees(ThreadSafe) {
        let id: AkEntityId = world.hierarchy.ids[row];
        let mut result: AkTreeDelta = zero<AkTreeDelta>();
        result.action = -1;
        if ak_ecs_row(world,id) == 0 { return result; }
        let child: &AkEntity = &world.entities[cast<USize>(id.index)-1];
        let f: AkFamily = child.family;
        if ak_ecs_row(world,f.parent) == 0 { return result; }
        let parent: &AkEntity = &world.entities[cast<USize>(f.parent.index)-1];
        if parent.family.depth+1 != f.depth { return result; }
        if !f.bound || f.own != child.transform.revision { result.action = 2; return result; }
        if f.inherited == parent.transform.revision { result.action = 0; return result; }
        return ak_tree_delta(f,ak_ecs_position(parent),parent.transform.value);
    }

    fn ak_tree_jobs(world: &mut AkWorld, workers: &AkFrameWorkers, stats: &mut AkJobStats) -> I32 {
        if !world.hierarchy.plan.valid || !ak_jobs_parallel(workers,len(&world.hierarchy.ids),64) { return ak_tree_sync(world); }
        let mut fence: AkJobFence = zero<AkJobFence>();
        let mut changed: I32 = 0;
        while !ak_jobs_done(&world.hierarchy.plan,fence) {
            let wave: AkJobWave = ak_jobs_issue(&world.hierarchy.plan,&mut fence);
            if wave.count == 0 { return -1; }
            let first: USize = world.hierarchy.plan.slices[wave.first].first;
            let end: USize = first+wave.items;
            let mut dirty: Bool = false;
            for i in first..end {
                let id: AkEntityId = world.hierarchy.ids[i];
                if ak_ecs_row(&*world,id) == 0 { return -1; }
                let child: &AkEntity = &world.entities[cast<USize>(id.index)-1];
                let parent: AkEntityId = child.family.parent;
                if ak_ecs_row(&*world,parent) == 0 { return -1; }
                let base: &AkEntity = &world.entities[cast<USize>(parent.index)-1];
                if base.family.depth+1 != child.family.depth { return -1; }
                if !child.family.bound || child.family.own != child.transform.revision ||
                    child.family.inherited != base.transform.revision { dirty = true; break; }
            }
            if !dirty {
                if !ak_jobs_join(&mut fence,wave.count,true) { return -1; }
                continue;
            }
            let mut work: Buffer<AkTreeDelta> = buffer<AkTreeDelta>(0);
            if wave.items >= 256 {
                let grain: USize = ak_jobs_grain(workers,wave.items,64);
                work = parallel_map(&workers.pool[0],first,end,grain,ak_tree_job,&*world);
                ak_jobs_record(stats,workers,wave.items,grain);
                for i in 0..len(&work) { if work[i].action < 0 { return -1; } }
            }
            for i in first..end {
                let mut item: AkTreeDelta = zero<AkTreeDelta>();
                if len(&work) != 0 { item = work[i-first]; }
                else { item = ak_tree_job(i,&*world); }
                if item.action < 0 { return -1; }
                if item.action == 0 { continue; }
                let slot: USize = cast<USize>(world.hierarchy.ids[i].index)-1;
                let at: USize = cast<USize>(world.entities[slot].family.parent.index)-1;
                let revision: U64 = world.entities[at].transform.revision;
                if item.action == 2 {
                    let base: AkWorldPosition = ak_ecs_position(&world.entities[at]);
                    let pose: AkEulerTransform = world.entities[at].transform.value;
                    if !ak_tree_bind(&mut world.entities[slot],base,pose,revision) { return -1; }
                } else {
                    ak_tree_apply(&mut world.entities[slot],item,revision);
                    stats.changes = stats.changes+1; changed = 1;
                }
            }
            if !ak_jobs_join(&mut fence,wave.count,true) { return -1; }
        }
        return changed;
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
