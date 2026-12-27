module ak.navmesh
import ak.scene
import ak.afe

native {
    // Sparse height spans are retained for grounding. A* operates on merged convex polygons.
    record AkNavSpan repr(C) {
        x: I32; z: I32; y: F32; dx: F32; dz: F32; cost: F32; owner: USize;
        next: USize; adj: Array<USize,4>; poly: USize; border: U32; blocked: Bool;
    }
    record AkNavPoly repr(C) {
        center: AkVec3; half_x: F32; half_z: F32; dx: F32; dz: F32; cost: F32; first: USize; region: USize;
    }
    record AkNavPortal repr(C) { to: USize; next: USize; left: AkVec3; right: AkVec3; }
    record AkNavVolume repr(C) { shape: AkPhysicsShape; cost: F32; owner: USize; }
    record AkNavKey repr(C) { x: I32; z: I32; }
    record AkNavStamp repr(C) { key: AkNavKey; version: U64; }
    record AkNavTileStats repr(C) {
        resident: USize; queued: USize; clipped: USize; seams: USize; dirty: USize;
        built: U64; reused: U64; evicted: U64; invalidated: U64; batches: U64; parallel_: U64;
        waits: U64; repaths: U64; samples: U64; bytes: U64;
    }
    record AkNavTile repr(C) {
        x: I32; z: I32; base: USize; next: USize; version: U64; dirty: Bool; touched: U64;
        heads: Buffer<USize>; spans: Buffer<AkNavSpan>; polys: Buffer<AkNavPoly>; edges: Buffer<AkNavPortal>;
    }
    record AkNavRange repr(C) { start: USize; end: USize; }
    record AkNavClip repr(C) { x0: I32; z0: I32; x1: I32; z1: I32; }
    // A broad-phase entry references either authored geometry, an immutable
    // support patch (1 = central field, 2+ = satellite) or a static collider.
    record AkNavInput repr(C) { cells: AkNavClip; bounds: AkAabb; slot: USize; patch: USize; collider: Bool; }
    record AkNavBucket repr(C) { input: USize; next: USize; }
    record AkNavIndex repr(C) {
        origin: AkWorldPosition; profile: AkNavProfile; valid: Bool;
        sources: Buffer<AkAabb>; inputs: Buffer<AkNavInput>; heads: Buffer<USize>; links: Buffer<AkNavBucket>; large: USize;
    }
    record AkNavMesh repr(C) {
        clip: AkNavClip;
        tiles: Buffer<AkNavTile>; side: I32; tile_heads: Buffer<USize>; tile_stats: AkNavTileStats;
        identity: U64; routing: AkNavRouting; capacity: USize; revision: U64; epoch: U64; horizon: I32; poly_tiles: Buffer<USize>;
        origin: AkWorldPosition; profile: AkNavProfile; heads: Buffer<USize>; spans: Buffer<AkNavSpan>;
        polys: Buffer<AkNavPoly>; edges: Buffer<AkNavPortal>; volumes: Buffer<AkNavVolume>;
        regions: USize; samples: USize; walked: USize; work: USize; slope_cos: F32;
    }

    fn ak_nav_hash(x: I32, z: I32, n: USize) -> USize {
        let a: U64 = cast<U64>(x+16777216);
        let b: U64 = cast<U64>(z+16777216);
        let h: U64 = (a*73856093) ^ (b*19349663);
        return cast<USize>(h ^ (h >> 16)) & (n-1);
    }
    fn ak_nav_head(m: &AkNavMesh, x: I32, z: I32) -> USize {
        if len(&m.heads) == 0 { return 0; }
        return m.heads[ak_nav_hash(x,z,len(&m.heads))];
    }
    fn ak_nav_add(m: &mut AkNavMesh, x: I32, z: I32, y: F32, dx: F32, dz: F32, cost: F32, owner: USize) -> Bool {
        let count: USize = len(&m.spans);
        if count >= 1048576 { return false; }
        if count >= len(&m.heads) {
            let size: USize = count*2+1024;
            let mut buckets: USize = 1024;
            while buckets < size { buckets = buckets*2; }
            m.heads = buffer<USize>(buckets);
            for j in 0..count {
                let key: USize = ak_nav_hash(m.spans[j].x,m.spans[j].z,buckets);
                m.spans[j].next = m.heads[key]; m.heads[key] = j+1;
            }
        }
        let hash: USize = ak_nav_hash(x,z,len(&m.heads));
        let mut old: USize = m.heads[hash];
        let mut layers: USize = 0; let mut ceiling: Bool = false;
        while old != 0 {
            let s: &mut AkNavSpan = &mut m.spans[old-1];
            if s.x == x && s.z == z {
                if abs(s.y-y) < 0.001 {
                    s.cost = ak_pc_max(s.cost,cost);
                    if owner != 0 { s.owner = owner; }
                    return true;
                }
                if abs(s.y-y) < m.profile.height-0.0001 {
                    if s.y < y { s.blocked = true; } else { ceiling = true; }
                }
                layers = layers+1;
                if layers >= 32 { return false; }
            }
            old = s.next;
        }
        let mut span: AkNavSpan = zero<AkNavSpan>();
        span.x = x; span.z = z; span.y = y; span.dx = dx; span.dz = dz; span.cost = cost; span.owner = owner;
        span.blocked = ceiling; span.next = m.heads[hash]; m.heads[hash] = count+1;
        push(&mut m.spans,span);
        return true;
    }

    fn ak_nav_cross(a: AkVec3, b: AkVec3, c: AkVec3) -> F32 {
        return (b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x);
    }
    // Clamp before integer conversion. An enormous ground quad may cross a
    // tile even when none of its vertices lie within the navigation grid.
    fn ak_nav_clip_cells(low: AkVec3, high: AkVec3, size: F32, limit: AkNavClip) -> AkNavClip {
        let a: F32 = ak_pc_max(low.x/size,cast<F32>(limit.x0));
        let b: F32 = ak_pc_max(low.z/size,cast<F32>(limit.z0));
        let c: F32 = ak_pc_min(high.x/size,cast<F32>(limit.x1));
        let d: F32 = ak_pc_min(high.z/size,cast<F32>(limit.z1));
        if floor(a) > c || floor(b) > d { return AkNavClip(0,0,-1,-1); }
        return AkNavClip(cast<I32>(floor(a)),cast<I32>(floor(b)),cast<I32>(floor(c)),cast<I32>(floor(d)));
    }
    fn ak_nav_triangle(m: &mut AkNavMesh, a: AkVec3, b: AkVec3, c: AkVec3, cost: F32, owner: USize) -> Bool {
        let normal: AkVec3 = ak_geo_cross(ak_geo_subtract(b,a),ak_geo_subtract(c,a));
        if !ak_geo_vec_finite(normal) { return false; }
        if abs(normal.y) < 0.0000001 || abs(normal.y) < ak_geo_length(normal)*m.slope_cos { return true; }
        let dx: F32 = -normal.x/normal.y; let dz: F32 = -normal.z/normal.y;
        let size: F32 = m.profile.cell;
        let low: AkVec3 = ak_geo_min(a,ak_geo_min(b,c)); let high: AkVec3 = ak_geo_max(a,ak_geo_max(b,c));
        let mut limit: AkNavClip = m.clip;
        if limit.x0 == limit.x1 {
            if !(low.x >= -4000000.0*size && low.z >= -4000000.0*size && high.x <= 4000000.0*size && high.z <= 4000000.0*size) { return false; }
            limit = AkNavClip(-4000001,-4000001,4000001,4000001);
        }
        let rect: AkNavClip = ak_nav_clip_cells(low,high,size,limit);
        if rect.x1 < rect.x0 { return true; }
        let x0: I32 = rect.x0; let z0: I32 = rect.z0;
        let w: USize = cast<USize>(rect.x1-x0+1); let h: USize = cast<USize>(rect.z1-z0+1);
        m.samples = m.samples+w*h;
        if m.samples > 16777216 { return false; }
        let area: F32 = ak_nav_cross(a,b,c);
        for j in 0..h {
            let z: I32 = z0+cast<I32>(j);
            for i in 0..w {
                let x: I32 = x0+cast<I32>(i);
                let p: AkVec3 = AkVec3((cast<F32>(x)+0.5)*size,0.0,(cast<F32>(z)+0.5)*size);
                if ak_nav_cross(a,b,p)*area < 0.0 || ak_nav_cross(b,c,p)*area < 0.0 || ak_nav_cross(c,a,p)*area < 0.0 { continue; }
                let y: F32 = a.y+dx*(p.x-a.x)+dz*(p.z-a.z);
                if !is_finite(y) || !ak_nav_add(m,x,z,y,dx,dz,cost,owner) { return false; }
            }
        }
        return true;
    }
    fn ak_nav_quad(m: &mut AkNavMesh, center: AkVec3, x: AkVec3, z: AkVec3, cost: F32, owner: USize) -> Bool {
        let a: AkVec3 = ak_geo_subtract(center,x); let b: AkVec3 = ak_geo_add(center,x);
        let start: AkVec3 = ak_geo_subtract(a,z); let end: AkVec3 = ak_geo_add(b,z);
        return ak_nav_triangle(m,start,ak_geo_subtract(b,z),end,cost,owner) &&
            ak_nav_triangle(m,start,end,ak_geo_add(a,z),cost,owner);
    }
    fn ak_nav_box_top(m: &mut AkNavMesh, box_: AkPhysicsBox, owner: USize) -> Bool {
        let mut up: USize = 1;
        for i in 0..3 {
            if abs(ak_pc_axis(box_,i).y) > abs(ak_pc_axis(box_,up).y) { up = i; }
        }
        let x: USize = (up+1)%3; let z: USize = (up+2)%3;
        let normal: AkVec3 = ak_pc_axis(box_,up);
        let mut height: F32 = ak_pc_component(box_.extent,up);
        if normal.y < 0.0 { height = -height; }
        return ak_nav_quad(m,ak_geo_add(box_.center,ak_geo_scale(normal,height)),
            ak_geo_scale(ak_pc_axis(box_,x),ak_pc_component(box_.extent,x)),
            ak_geo_scale(ak_pc_axis(box_,z),ak_pc_component(box_.extent,z)),1.0,owner);
    }

    fn ak_nav_origin(scene: &AkScene) -> AkWorldPosition {
        let world: &AkWorld = &scene.world;
        for row in 0..len(&world.order) {
            let e: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
            if e.surface_nav.kind == 1 || e.surface_nav.kind == 4 || (e.terrain.cells != 0 && e.surface_nav.kind == 0) {
                return ak_ecs_position(e);
            }
        }
        for i in 0..len(&scene.physics.bodies) {
            let body: AkPhysicsBody = scene.physics.bodies[i];
            if body.kind == 0 && ak_physics_enabled(body) { return body.position; }
        }
        return zero<AkWorldPosition>();
    }

    fn ak_nav_static(scene: &AkScene, c: AkPhysicsCollider) -> Bool {
        let body: AkPhysicsBody = scene.physics.bodies[c.body];
        if body.kind != 0 || !ak_physics_enabled(body) || (c.flags & 3) != 1 || ak_ecs_row(&scene.world,body.entity) == 0 { return false; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(body.entity.index)-1];
        return e.surface_nav.kind == 0 && e.agent.mode == 0;
    }

    fn ak_nav_shape(scene: &AkScene, i: USize, origin: AkWorldPosition) -> AkPhysicsShape {
        let c: AkPhysicsCollider = scene.physics.colliders[i];
        let body: AkPhysicsBody = scene.physics.bodies[c.body];
        return ak_physics_shape(body,c,ak_world_relative(body.position,origin,1024.0));
    }

    fn ak_nav_collect_collider(m: &mut AkNavMesh, scene: &AkScene, i: USize) -> Bool {
        let shape: AkPhysicsShape = ak_nav_shape(scene,i,m.origin);
        push(&mut m.volumes,AkNavVolume(shape,0.0,i+1));
        return ak_pc_round(shape) || ak_nav_box_top(m,shape.box_,i+1);
    }

    fn ak_nav_patch_position(e: &AkEntity, origin: AkWorldPosition, x: I32, z: I32) -> AkVec3 {
        let t: AkEulerTransform = e.transform.value;
        let delta: AkVec3 = AkVec3(cast<F32>(x)*e.terrain.span*t.scale.x,0.0,cast<F32>(z)*e.terrain.span*t.scale.z);
        let local: AkVec3 = ak_geo_rotate(ak_transform_quat_from_euler(t.rotation),delta);
        return ak_world_relative(ak_world_add_offset(ak_ecs_position(e),local,1024.0),origin,1024.0);
    }

    // Project the padded tile prism onto each native terrain axis. This
    // handles rotated/negative scales and visits only intersecting quads.
    fn ak_nav_axis_window(axis: AkVec3, scale: F32, middle: AkVec3, half: AkVec3, span: F32, cells: USize) -> AkNavRange {
        if abs(scale) < 0.0000001 { return AkNavRange(0,cells); }
        let delta: F32 = ak_geo_dot(middle,axis)/scale;
        let reach: F32 = (abs(axis.x)*half.x+abs(axis.y)*half.y+abs(axis.z)*half.z)/abs(scale);
        let n: F32 = cast<F32>(cells);
        let a: F32 = ak_math_clamp(floor(((delta-reach)/span+0.5)*n)-1.0,0.0,n);
        let b: F32 = ak_math_clamp(floor(((delta+reach)/span+0.5)*n)+2.0,0.0,n);
        return AkNavRange(cast<USize>(a),cast<USize>(b));
    }

    fn ak_nav_collect_terrain(m: &mut AkNavMesh, land: &AkTerrain, t: AkEulerTransform, pos: AkVec3, cost: F32,
        bounds: AkAabb) -> Bool {
        if land.cells == 0 { return true; }
        // The streamed camera ring can span three native 256-cell patches.
        if land.cells > 768 || len(&land.heights) < (land.cells+1)*(land.cells+1) ||
            !(land.span > 0.0 && is_finite(land.span)) { return false; }
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let model: AkMat4 = ak_transform_trs(pos,q,t.scale);
        let mut x0: USize = 0; let mut x1: USize = land.cells;
        let mut z0: USize = 0; let mut z1: USize = land.cells;
        if m.clip.x1 > m.clip.x0 {
            let size: F32 = m.profile.cell;
            let a: AkVec3 = AkVec3(cast<F32>(m.clip.x0)*size,bounds.minimum.y,cast<F32>(m.clip.z0)*size);
            let b: AkVec3 = AkVec3(cast<F32>(m.clip.x1+1)*size,bounds.maximum.y,cast<F32>(m.clip.z1+1)*size);
            let half: AkVec3 = ak_geo_scale(ak_geo_subtract(b,a),0.5);
            let middle: AkVec3 = ak_geo_add(ak_geo_subtract(a,pos),half);
            let x: AkNavRange = ak_nav_axis_window(ak_geo_rotate(q,AkVec3(1.0,0.0,0.0)),t.scale.x,middle,half,land.span,land.cells);
            let z: AkNavRange = ak_nav_axis_window(ak_geo_rotate(q,AkVec3(0.0,0.0,1.0)),t.scale.z,middle,half,land.span,land.cells);
            x0 = x.start; x1 = x.end; z0 = z.start; z1 = z.end;
        }
        if x1 <= x0 || z1 <= z0 { return true; }
        for j in z0..z1 {
            let mut a: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(land,x0,j));
            let mut c: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(land,x0,j+1));
            for i in x0..x1 {
                let b: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(land,i+1,j));
                let d: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(land,i+1,j+1));
                if !ak_nav_triangle(m,a,b,c,cost,0) || !ak_nav_triangle(m,b,d,c,cost,0) { return false; }
                a = b; c = d;
            }
        }
        return true;
    }

    fn ak_nav_collect_entity(m: &mut AkNavMesh, scene: &AkScene, slot: USize, patch: USize, bounds: AkAabb) -> Bool {
        let e: &AkEntity = &scene.world.entities[slot];
        let s: AkNavSource = e.surface_nav;
        let pos: AkVec3 = ak_world_relative(ak_ecs_position(e),m.origin,1024.0);
        let t: AkEulerTransform = e.transform.value;
        if !ak_geo_vec_finite(pos) { return false; }
        if s.kind == 0 || s.kind == 4 {
            let cost: F32 = ak_pc_max(s.cost,1.0);
            if patch == 0 { return ak_nav_collect_terrain(m,&e.terrain,t,pos,cost,bounds); }
            let f: &AkCharacterField = &scene.characters.field;
            if patch == 1 {
                let p: AkVec3 = ak_nav_patch_position(e,m.origin,f.x,f.z);
                return ak_nav_collect_terrain(m,&f.height,t,p,cost,bounds);
            }
            if patch-2 >= len(&f.patches) { return false; }
            let part: &AkCharacterPatch = &f.patches[patch-2];
            let p: AkVec3 = ak_nav_patch_position(e,m.origin,part.x,part.z);
            return ak_nav_collect_terrain(m,&part.height,t,p,cost,bounds);
        }
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let x: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0)); let y: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let z: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let ext: AkVec3 = AkVec3(s.width*abs(t.scale.x)*0.5,s.height*abs(t.scale.y)*0.5,s.depth*abs(t.scale.z)*0.5);
        if !ak_geo_vec_finite(ext) { return false; }
        if s.kind == 1 { return ak_nav_quad(m,pos,ak_geo_scale(x,ext.x),ak_geo_scale(z,ext.z),s.cost,0); }
        let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
        shape.kind = 1; shape.box_ = AkPhysicsBox(pos,x,y,z,ext);
        let mut cost: F32 = 0.0;
        if s.kind == 3 { cost = s.cost; }
        push(&mut m.volumes,AkNavVolume(shape,cost,0));
        return true;
    }

    fn ak_nav_collect(m: &mut AkNavMesh, scene: &AkScene) -> Bool {
        m.origin = ak_nav_origin(scene);
        for row in 0..len(&scene.world.order) {
            let at: USize = cast<USize>(scene.world.order[row])-1;
            let e: &AkEntity = &scene.world.entities[at];
            if e.surface_nav.kind == 5 || (e.surface_nav.kind == 0 && e.terrain.cells == 0) { continue; }
            if !ak_nav_collect_entity(m,scene,at,0,zero<AkAabb>()) { return false; }
        }
        for i in 0..len(&scene.physics.colliders) {
            if ak_nav_static(scene,scene.physics.colliders[i]) && !ak_nav_collect_collider(m,scene,i) { return false; }
        }
        return true;
    }

    fn ak_nav_land_bounds(e: &AkEntity, land: &AkTerrain, pos: AkVec3, full: Bool) -> AkAabb {
        let t: AkEulerTransform = e.transform.value;
        let model: AkMat4 = ak_transform_trs(pos,ak_transform_quat_from_euler(t.rotation),t.scale);
        let half: F32 = land.span*0.5;
        let mut low: F32 = 0.0; let mut high: F32 = 0.0;
        // Upright terrain has a height-independent footprint and projection.
        // Reading the whole heightmap would defeat tiled updates in this case.
        if full || t.rotation.x != 0.0 || t.rotation.z != 0.0 {
            for i in 0..len(&land.heights) {
                low = ak_pc_min(low,land.heights[i]); high = ak_pc_max(high,land.heights[i]);
            }
        }
        return ak_transform_aabb(model,AkAabb(AkVec3(-half,low,-half),AkVec3(half,high,half)));
    }

    fn ak_nav_patch_bounds(scene: &AkScene, origin: AkWorldPosition, x: I32, z: I32) -> AkAabb {
        let f: &AkCharacterField = &scene.characters.field;
        if ak_ecs_row(&scene.world,f.owner) == 0 { return zero<AkAabb>(); }
        let e: &AkEntity = &scene.world.entities[cast<USize>(f.owner.index)-1];
        let pos: AkVec3 = ak_nav_patch_position(e,origin,x,z);
        let t: AkEulerTransform = e.transform.value;
        if t.rotation.x == 0.0 && t.rotation.z == 0.0 {
            let model: AkMat4 = ak_transform_trs(pos,ak_transform_quat_from_euler(t.rotation),t.scale);
            let half: F32 = e.terrain.span*0.5;
            return ak_transform_aabb(model,AkAabb(AkVec3(-half,0.0,-half),AkVec3(half,0.0,half)));
        }
        for i in 0..len(&f.patches) {
            if f.patches[i].x == x && f.patches[i].z == z {
                return ak_nav_land_bounds(e,&f.patches[i].height,pos,false);
            }
        }
        // A tilted ring may project one tile over another. Conservatively
        // invalidate the full 3x3 footprint when a central cell changes.
        return ak_nav_land_bounds(e,&f.height,ak_nav_patch_position(e,origin,f.x,f.z),false);
    }

    fn ak_nav_input_bounds(e: &AkEntity, origin: AkWorldPosition, full: Bool) -> AkAabb {
        let pos: AkVec3 = ak_world_relative(ak_ecs_position(e),origin,1024.0);
        let s: AkNavSource = e.surface_nav;
        if s.kind == 0 || s.kind == 4 { return ak_nav_land_bounds(e,&e.terrain,pos,full); }
        let t: AkEulerTransform = e.transform.value;
        let mut ext: AkVec3 = AkVec3(s.width*0.5,s.height*0.5,s.depth*0.5);
        if s.kind == 1 { ext.y = 0.0; }
        let model: AkMat4 = ak_transform_trs(pos,ak_transform_quat_from_euler(t.rotation),t.scale);
        return ak_transform_aabb(model,AkAabb(ak_geo_scale(ext,-1.0),ext));
    }

    fn ak_nav_source_bounds(scene: &AkScene, id: AkEntityId, origin: AkWorldPosition) -> AkAabb {
        if ak_ecs_row(&scene.world,id) == 0 { return zero<AkAabb>(); }
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        if e.surface_nav.kind == 5 { return zero<AkAabb>(); }
        let mut bounds: AkAabb = ak_geo_empty_aabb();
        if e.surface_nav.kind != 0 || e.terrain.cells != 0 { bounds = ak_nav_input_bounds(e,origin,true); }
        if e.surface_nav.kind == 0 && e.agent.mode == 0 {
            let bi: USize = ak_physics_body_slot(&scene.physics,id);
            if bi < len(&scene.physics.bodies) && scene.physics.bodies[bi].kind == 0 {
                for i in 0..len(&scene.physics.colliders) {
                    let c: AkPhysicsCollider = scene.physics.colliders[i];
                    if c.body != bi || !ak_nav_static(scene,c) { continue; }
                    bounds = ak_geo_union(bounds,ak_pc_bounds(ak_nav_shape(scene,i,origin)));
                }
            }
        }
        if !ak_geo_valid_aabb(bounds) { return zero<AkAabb>(); }
        return bounds;
    }

    fn ak_nav_index_push(index: &mut AkNavIndex, bounds: AkAabb, slot: USize, patch: USize, collider: Bool) -> Unit {
        if !ak_geo_valid_aabb(bounds) { index.valid = false; return; }
        let limit: AkNavClip = AkNavClip(-4000128,-4000128,4000128,4000128);
        let cells: AkNavClip = ak_nav_clip_cells(bounds.minimum,bounds.maximum,index.profile.cell,limit);
        if cells.x1 < cells.x0 { return; }
        push(&mut index.inputs,AkNavInput(cells,bounds,slot,patch,collider));
    }

    fn ak_nav_bucket_axis(x: I32) -> I32 {
        if x < 0 { return -1-((-1-x)/128); }
        return x/128;
    }

    // Hash 128-cell bins once per source revision. A tile plus both halos
    // touches at most four bins. Large floors are stored exactly once.
    fn ak_nav_index(scene: &AkScene, origin: AkWorldPosition) -> AkNavIndex {
        let mut index: AkNavIndex = zero<AkNavIndex>();
        index.origin = origin; index.profile = ak_nav_profile(scene.world.navigation);
        index.valid = ak_nav_valid(index.profile) && ak_world_is_finite(origin);
        if !index.valid { return move index; }
        resize(&mut index.sources,len(&scene.world.entities));
        let f: &AkCharacterField = &scene.characters.field;
        for row in 0..len(&scene.world.order) {
            let at: USize = cast<USize>(scene.world.order[row])-1;
            let e: &AkEntity = &scene.world.entities[at];
            let kind: U32 = e.surface_nav.kind;
            if kind == 5 || (kind == 0 && e.terrain.cells == 0) { continue; }
            if (kind == 0 || kind == 4) && e.terrain.streaming && f.owner.index == cast<U32>(at+1) &&
                f.owner.generation == scene.world.slots[at].generation && f.height.cells != 0 {
                let p: AkVec3 = ak_nav_patch_position(e,origin,f.x,f.z);
                ak_nav_index_push(&mut index,ak_nav_land_bounds(e,&f.height,p,false),at,1,false);
                for i in 0..len(&f.patches) {
                    let part: &AkCharacterPatch = &f.patches[i];
                    let pos: AkVec3 = ak_nav_patch_position(e,origin,part.x,part.z);
                    ak_nav_index_push(&mut index,ak_nav_land_bounds(e,&part.height,pos,false),at,i+2,false);
                }
            } else {
                let b: AkAabb = ak_nav_input_bounds(e,origin,false);
                index.sources[at] = b;
                ak_nav_index_push(&mut index,b,at,0,false);
            }
        }
        for i in 0..len(&scene.physics.colliders) {
            if !ak_nav_static(scene,scene.physics.colliders[i]) { continue; }
            let b: AkAabb = ak_pc_bounds(ak_nav_shape(scene,i,origin));
            let slot: USize = cast<USize>(scene.physics.bodies[scene.physics.colliders[i].body].entity.index)-1;
            let old: AkAabb = index.sources[slot];
            if old.maximum.x > old.minimum.x || old.maximum.z > old.minimum.z {
                index.sources[slot] = ak_geo_union(old,b);
            } else { index.sources[slot] = b; }
            ak_nav_index_push(&mut index,b,i,0,true);
        }
        let count: USize = len(&index.inputs);
        let mut n: USize = 64;
        while n < count*2 { n = n*2; }
        resize(&mut index.heads,n);
        for j in 0..count {
            let id: USize = count-j;
            let b: AkNavClip = index.inputs[id-1].cells;
            let x0: I32 = ak_nav_bucket_axis(b.x0); let z0: I32 = ak_nav_bucket_axis(b.z0);
            let w: USize = cast<USize>(ak_nav_bucket_axis(b.x1)-x0+1);
            let h: USize = cast<USize>(ak_nav_bucket_axis(b.z1)-z0+1);
            if w*h > 16 {
                let link: AkNavBucket = AkNavBucket(id,index.large);
                push(&mut index.links,link); index.large = len(&index.links);
                continue;
            }
            for k in 0..w*h {
                let x: I32 = x0+cast<I32>(k%w); let z: I32 = z0+cast<I32>(k/w);
                let hash: USize = ak_nav_hash(x,z,n);
                let link: AkNavBucket = AkNavBucket(id,index.heads[hash]);
                push(&mut index.links,link); index.heads[hash] = len(&index.links);
            }
        }
        return move index;
    }

    // Sight tests use one copy per authored blocker, independent of how
    // many resident tiles overlap it. Physics occluders use the physics sweep.
    fn ak_nav_sight_volumes(m: &mut AkNavMesh, scene: &AkScene, index: &AkNavIndex) -> Unit {
        resize(&mut m.volumes,0);
        for i in 0..len(&index.inputs) {
            let item: AkNavInput = index.inputs[i];
            if item.collider || scene.world.entities[item.slot].surface_nav.kind != 2 { continue; }
            ak_nav_collect_entity(m,scene,item.slot,0,item.bounds);
        }
    }

    fn ak_nav_collect_tile(m: &mut AkNavMesh, scene: &AkScene, index: &AkNavIndex) -> Bool {
        let b: AkNavClip = m.clip;
        let x0: I32 = ak_nav_bucket_axis(b.x0); let z0: I32 = ak_nav_bucket_axis(b.z0);
        let w: USize = cast<USize>(ak_nav_bucket_axis(b.x1)-x0+1);
        let h: USize = cast<USize>(ak_nav_bucket_axis(b.z1)-z0+1);
        let mut runs: Array<USize,5> = zero<Array<USize,5>>();
        runs[0] = index.large;
        for i in 0..w*h {
            let hash: USize = ak_nav_hash(x0+cast<I32>(i%w),z0+cast<I32>(i/w),len(&index.heads));
            runs[i+1] = index.heads[hash];
        }
        // A merge retains exact source order, including colliding hash keys
        // and entries shared by several bins. This also fixes ties in layers.
        let mut previous: USize = 0;
        while true {
            let mut next: USize = 0;
            for i in 0..w*h+1 {
                while runs[i] != 0 {
                    let link: AkNavBucket = index.links[runs[i]-1];
                    if link.input > previous {
                        if next == 0 || link.input < next { next = link.input; }
                        break;
                    }
                    runs[i] = link.next;
                }
            }
            if next == 0 { break; }
            previous = next;
            let entry: AkNavInput = index.inputs[next-1];
            let c: AkNavClip = entry.cells;
            if c.x0 > b.x1 || c.z0 > b.z1 || c.x1 < b.x0 || c.z1 < b.z0 { continue; }
            if entry.collider {
                if !ak_nav_collect_collider(m,scene,entry.slot) { return false; }
            } else if !ak_nav_collect_entity(m,scene,entry.slot,entry.patch,entry.bounds) { return false; }
        }
        return true;
    }

    fn ak_nav_center(s: AkNavSpan, size: F32) -> AkVec3 {
        return AkVec3((cast<F32>(s.x)+0.5)*size,s.y,(cast<F32>(s.z)+0.5)*size);
    }
    fn ak_nav_cut(m: &mut AkNavMesh, volume: AkNavVolume) -> Bool {
        let bounds: AkAabb = ak_pc_bounds(volume.shape);
        let p: AkNavProfile = m.profile; let size: F32 = p.cell;
        let low: AkVec3 = bounds.minimum; let high: AkVec3 = bounds.maximum;
        if !ak_geo_vec_finite(low) || !ak_geo_vec_finite(high) { return false; }
        let mut limit: AkNavClip = m.clip;
        if limit.x0 == limit.x1 { limit = AkNavClip(-4000001,-4000001,4000001,4000001); }
        let rect: AkNavClip = ak_nav_clip_cells(low,high,size,limit);
        if rect.x1 < rect.x0 { return true; }
        let x0: I32 = rect.x0; let z0: I32 = rect.z0;
        let w: USize = cast<USize>(rect.x1-x0+1); let h: USize = cast<USize>(rect.z1-z0+1);
        m.work = m.work+w*h;
        if m.work > 33554432 { return false; }
        for j in 0..h {
            for i in 0..w {
                let x: I32 = x0+cast<I32>(i); let z: I32 = z0+cast<I32>(j);
                let mut k: USize = ak_nav_head(&*m,x,z);
                while k != 0 {
                    let s: &mut AkNavSpan = &mut m.spans[k-1];
                    k = s.next;
                    if s.x != x || s.z != z || s.blocked || (volume.owner != 0 && volume.owner == s.owner) { continue; }
                    let mut a: AkVec3 = ak_nav_center(*s,size);
                    if volume.cost > 0.0 {
                        let box_: AkPhysicsBox = volume.shape.box_;
                        let q: AkVec3 = ak_pc_to_local(box_,ak_geo_subtract(a,box_.center));
                        if abs(q.x) <= box_.extent.x && abs(q.y) <= box_.extent.y && abs(q.z) <= box_.extent.z {
                            s.cost = ak_pc_max(s.cost,volume.cost);
                        }
                        continue;
                    }
                    let mut step: F32 = p.step;
                    if volume.owner == 0 { step = 0.0; }
                    if low.y >= a.y+p.height || high.y <= a.y+step+0.0001 { continue; }
                    a.y = a.y+step;
                    let travel: AkVec3 = AkVec3(0.0,p.height-step,0.0);
                    if ak_pc_cast(volume.shape,a,travel,size*0.707107,1.0).hit { s.blocked = true; }
                }
            }
        }
        return true;
    }

    fn ak_nav_neighbor(m: &AkNavMesh, s: AkNavSpan, x: I32, z: I32) -> USize {
        let mut i: USize = ak_nav_head(m,x,z);
        let half: F32 = m.profile.cell*0.5;
        let mut distance: F32 = m.profile.step+0.0001;
        let mut best: USize = 0;
        while i != 0 {
            let b: AkNavSpan = m.spans[i-1];
            if !b.blocked && b.x == x && b.z == z {
                let gap: F32 = abs(s.y-b.y+half*(cast<F32>(x-s.x)*(s.dx+b.dx)+cast<F32>(z-s.z)*(s.dz+b.dz)));
                if gap < distance { distance = gap; best = i; }
            }
            i = b.next;
        }
        return best;
    }
    fn ak_nav_connect(m: &mut AkNavMesh) -> Unit {
        let count: USize = len(&m.spans);
        for i in 0..count {
            let s: AkNavSpan = m.spans[i];
            if s.blocked { continue; }
            m.spans[i].adj[0] = ak_nav_neighbor(&*m,s,s.x+1,s.z);
            m.spans[i].adj[1] = ak_nav_neighbor(&*m,s,s.x,s.z+1);
            m.spans[i].adj[2] = ak_nav_neighbor(&*m,s,s.x-1,s.z);
            m.spans[i].adj[3] = ak_nav_neighbor(&*m,s,s.x,s.z-1);
        }
        for i in 0..count {
            if m.spans[i].blocked { continue; }
            for d in 0..4 {
                let k: USize = m.spans[i].adj[d];
                if k == 0 || m.spans[k-1].adj[(d+2)%4] != i+1 {
                    m.spans[i].adj[d] = 0; m.spans[i].border = 1;
                }
            }
        }
        let rings: U32 = cast<U32>(-floor(-m.profile.radius/m.profile.cell));
        for layer in 1..cast<USize>(rings) {
            for i in 0..count {
                if m.spans[i].blocked || m.spans[i].border != 0 { continue; }
                for d in 0..4 {
                    let k: USize = m.spans[i].adj[d];
                    if k == 0 { continue; }
                    let diagonal: USize = m.spans[k-1].adj[(d+1)%4];
                    if m.spans[k-1].border == cast<U32>(layer) || diagonal == 0 ||
                        m.spans[diagonal-1].border == cast<U32>(layer) {
                        m.spans[i].border = cast<U32>(layer+1); break;
                    }
                }
            }
        }
        for i in 0..count {
            if rings > 0 && m.spans[i].border != 0 { m.spans[i].blocked = true; }
            if !m.spans[i].blocked { m.walked = m.walked+1; }
        }
    }

    fn ak_nav_flat(m: &AkNavMesh, a: AkNavSpan, id: USize) -> Bool {
        if id == 0 { return false; }
        let b: AkNavSpan = m.spans[id-1];
        if b.blocked || b.poly != 0 || a.cost != b.cost || abs(a.dx-b.dx) > 0.0001 || abs(a.dz-b.dz) > 0.0001 { return false; }
        let dy: F32 = m.profile.cell*(cast<F32>(b.x-a.x)*a.dx+cast<F32>(b.z-a.z)*a.dz);
        return abs(a.y+dy-b.y) < 0.001;
    }
    fn ak_nav_rect(m: &mut AkNavMesh, i: USize) -> Unit {
        let s: AkNavSpan = m.spans[i];
        let mut start: USize = i+1;
        while ak_nav_flat(&*m,s,m.spans[start-1].adj[2]) { start = m.spans[start-1].adj[2]; }
        let mut x: USize = start;
        let mut w: USize = 1;
        while ak_nav_flat(&*m,s,m.spans[x-1].adj[0]) { x = m.spans[x-1].adj[0]; w = w+1; }
        let mut h: USize = 1;
        let mut first: USize = start;
        for side in 0..2 {
            let mut d: USize = 1;
            if side == 0 { d = 3; }
            let mut row: USize = start;
            while true {
                let mut a: USize = row;
                let mut b: USize = m.spans[row-1].adj[d];
                let candidate: USize = b;
                let mut good: Bool = true;
                for col in 0..w {
                    if a == 0 || !ak_nav_flat(&*m,s,b) || m.spans[a-1].adj[d] != b { good = false; break; }
                    a = m.spans[a-1].adj[0]; b = m.spans[b-1].adj[0];
                }
                if !good { break; }
                row = candidate; h = h+1;
                if side == 0 { first = row; }
            }
        }
        let origin: AkNavSpan = m.spans[first-1];
        let size: F32 = m.profile.cell;
        let dx: F32 = cast<F32>(w-1)*size*0.5; let dz: F32 = cast<F32>(h-1)*size*0.5;
        let middle: AkVec3 = ak_geo_add(ak_nav_center(origin,size),AkVec3(dx,dx*s.dx+dz*s.dz,dz));
        push(&mut m.polys,AkNavPoly(middle,cast<F32>(w)*size*0.5,cast<F32>(h)*size*0.5,s.dx,s.dz,s.cost,0,0));
        let poly: USize = len(&m.polys);
        for j in 0..h {
            let mut at: USize = first;
            for k in 0..w {
                m.spans[at-1].poly = poly;
                at = m.spans[at-1].adj[0];
            }
            first = m.spans[first-1].adj[1];
        }
    }

    fn ak_nav_pair(m: &AkNavMesh, i: USize, d: USize, from: USize, to: USize) -> Bool {
        if i == 0 || m.spans[i-1].poly != from { return false; }
        let j: USize = m.spans[i-1].adj[d];
        return j != 0 && m.spans[j-1].poly == to;
    }
    fn ak_nav_surface_y(p: AkNavPoly, x: F32, z: F32) -> F32 {
        return p.center.y+(x-p.center.x)*p.dx+(z-p.center.z)*p.dz;
    }
    fn ak_nav_portals(m: &mut AkNavMesh) -> Unit {
        let size: F32 = m.profile.cell;
        for i in 0..len(&m.spans) {
            let s: AkNavSpan = m.spans[i]; let a: USize = s.poly;
            if a == 0 { continue; }
            for side in 0..2 {
                let d: USize = cast<USize>(side);
                let j: USize = s.adj[d];
                if j == 0 { continue; }
                let b: USize = m.spans[j-1].poly;
                if b == 0 || b == a || ak_nav_pair(&*m,s.adj[(d+3)%4],d,a,b) { continue; }
                let mut next: USize = s.adj[d+1];
                let mut width: USize = 1;
                while ak_nav_pair(&*m,next,d,a,b) {
                    width = width+1; next = m.spans[next-1].adj[d+1];
                }
                let p: AkVec3 = ak_nav_center(s,size);
                let mut right: AkVec3 = AkVec3(p.x+size*0.5,0.0,p.z-size*0.5);
                let mut left: AkVec3 = AkVec3(right.x,0.0,right.z+cast<F32>(width)*size);
                if d == 1 { right.z = p.z+size*0.5; left = AkVec3(right.x-cast<F32>(width)*size,0.0,right.z); }
                left.y = ak_nav_surface_y(m.polys[b-1],left.x,left.z);
                right.y = ak_nav_surface_y(m.polys[b-1],right.x,right.z);
                let entry: AkNavPortal = AkNavPortal(b,m.polys[a-1].first,left,right);
                push(&mut m.edges,entry); m.polys[a-1].first = len(&m.edges);
                left.y = ak_nav_surface_y(m.polys[a-1],left.x,left.z);
                right.y = ak_nav_surface_y(m.polys[a-1],right.x,right.z);
                let back: AkNavPortal = AkNavPortal(a,m.polys[b-1].first,right,left);
                push(&mut m.edges,back); m.polys[b-1].first = len(&m.edges);
            }
        }
    }
    fn ak_nav_regions(m: &mut AkNavMesh) -> Unit {
        let mut queue: Buffer<USize> = buffer<USize>(0);
        for i in 0..len(&m.polys) {
            if m.polys[i].region != 0 { continue; }
            m.regions = m.regions+1; m.polys[i].region = m.regions;
            resize(&mut queue,0); push(&mut queue,i);
            let mut head: USize = 0;
            while head < len(&queue) {
                let mut edge: USize = m.polys[queue[head]].first;
                head = head+1;
                while edge != 0 {
                    let p: AkNavPortal = m.edges[edge-1]; edge = p.next;
                    if m.polys[p.to-1].region != 0 { continue; }
                    m.polys[p.to-1].region = m.regions; push(&mut queue,p.to-1);
                }
            }
        }
    }
    // Erode on the complete neighbour halo. Compact the interior only after
    // erosion so seams never become false walls or carry stale span indices.
    fn ak_nav_trim(m: &mut AkNavMesh, x: I32, z: I32, side: I32) -> Unit {
        let n: USize = len(&m.spans);
        let mut count: USize = 0;
        for i in 0..n {
            let s: &mut AkNavSpan = &mut m.spans[i];
            if s.blocked || s.x < x || s.z < z || s.x >= x+side || s.z >= z+side { continue; }
            count = count+1; s.poly = count;
        }
        let mut buckets: USize = 0;
        if count != 0 { buckets = 32; while buckets < count { buckets = buckets*2; } }
        let mut heads: Buffer<USize> = buffer<USize>(buckets);
        let mut spans: Buffer<AkNavSpan> = buffer<AkNavSpan>(count);
        for i in 0..n {
            let mut s: AkNavSpan = m.spans[i];
            if s.poly == 0 { continue; }
            for d in 0..4 {
                let j: USize = s.adj[d];
                if j != 0 { s.adj[d] = m.spans[j-1].poly; }
            }
            let key: USize = ak_nav_hash(s.x,s.z,buckets);
            let id: USize = s.poly;
            s.poly = 0; s.next = heads[key]; heads[key] = id; spans[id-1] = s;
        }
        m.heads = move heads; m.spans = move spans; m.walked = count;
        m.clip = zero<AkNavClip>();
    }

    fn ak_nav_polygonize(m: &mut AkNavMesh) -> Bool {
        for i in 0..len(&m.spans) {
            if m.spans[i].blocked || m.spans[i].poly != 0 { continue; }
            if len(&m.polys) >= 262144 { return false; }
            ak_nav_rect(m,i);
        }
        ak_nav_portals(m);
        ak_nav_regions(m);
        return true;
    }

    fn ak_nav_bake_tile(out: &mut AkNavMesh, scene: &AkScene, index: &AkNavIndex, x: I32, z: I32,
        side: I32) -> Bool guarantees(ThreadSafe) {
        if !index.valid || len(&index.heads) == 0 || (side != 16 && side != 32 && side != 64) { return false; }
        let limit: I32 = 4000000/side;
        if x < -limit || x >= limit || z < -limit || z >= limit { return false; }
        let mut m: AkNavMesh = zero<AkNavMesh>();
        m.origin = index.origin; m.profile = index.profile;
        m.slope_cos = cos(m.profile.slope*0.01745329252);
        let halo: I32 = 1+cast<I32>(-floor(-m.profile.radius/m.profile.cell));
        let a: I32 = x*side; let b: I32 = z*side;
        m.clip = AkNavClip(a-halo,b-halo,a+side-1+halo,b+side-1+halo);
        if !ak_nav_collect_tile(&mut m,scene,index) { return false; }
        if len(&m.spans) != 0 {
            for i in 0..len(&m.volumes) {
                let volume: AkNavVolume = m.volumes[i];
                if !ak_nav_cut(&mut m,volume) { return false; }
            }
            ak_nav_connect(&mut m);
            ak_nav_trim(&mut m,a,b,side);
            if !ak_nav_polygonize(&mut m) { return false; }
        }
        m.clip = zero<AkNavClip>();
        *out = move m;
        return true;
    }
    fn ak_nav_build_tile(out: &mut AkNavMesh, scene: &AkScene, origin: AkWorldPosition, x: I32, z: I32,
        side: I32) -> Bool {
        let index: AkNavIndex = ak_nav_index(scene,origin);
        return ak_nav_bake_tile(out,scene,&index,x,z,side);
    }

    fn ak_nav_bake(mesh: &mut AkNavMesh, scene: &AkScene) -> Bool {
        let mut m: AkNavMesh = zero<AkNavMesh>();
        m.profile = ak_nav_profile(scene.world.navigation);
        if !ak_nav_valid(m.profile) { return false; }
        m.slope_cos = cos(m.profile.slope*0.01745329252);
        if !ak_nav_collect(&mut m,scene) { return false; }
        if len(&m.spans) != 0 {
            for i in 0..len(&m.volumes) {
                let volume: AkNavVolume = m.volumes[i];
                if !ak_nav_cut(&mut m,volume) { return false; }
            }
            ak_nav_connect(&mut m);
            if !ak_nav_polygonize(&mut m) { return false; }
        }
        m.identity = os_monotonic_ns(); m.epoch = wrapping_add(mesh.epoch,U64(1));
        m.routing = ak_nav_routing(scene.world.routing);
        *mesh = move m;
        return true;
    }

    // All keys use the same metre grid as the original mesh. Negative cells
    // must use floor division, including at the -1/0 seam.
    fn ak_tile_div(x: I32, side: I32) -> I32 {
        if x < 0 { return -1-((-1-x)/side); }
        return x/side;
    }
    fn ak_tile_key(m: &AkNavMesh, p: AkVec3) -> AkNavKey {
        let x: F32 = ak_math_clamp(p.x/m.profile.cell,-4000000.0,4000000.0);
        let z: F32 = ak_math_clamp(p.z/m.profile.cell,-4000000.0,4000000.0);
        return AkNavKey(ak_tile_div(cast<I32>(floor(x)),m.side),ak_tile_div(cast<I32>(floor(z)),m.side));
    }
    fn ak_tile_same(a: AkNavKey, b: AkNavKey) -> Bool { return a.x == b.x && a.z == b.z; }
    fn ak_tile_find(m: &AkNavMesh, x: I32, z: I32) -> USize {
        let count: USize = len(&m.tile_heads);
        if count == 0 { return 0; }
        let mut i: USize = m.tile_heads[ak_nav_hash(x,z,count)];
        while i != 0 {
            let t: &AkNavTile = &m.tiles[i-1];
            if t.x == x && t.z == z { return i; }
            i = t.next;
        }
        return 0;
    }
    fn ak_tile_link(m: &mut AkNavMesh, at: USize) -> Unit {
        let hash: USize = ak_nav_hash(m.tiles[at].x,m.tiles[at].z,len(&m.tile_heads));
        m.tiles[at].next = m.tile_heads[hash]; m.tile_heads[hash] = at+1;
    }
    fn ak_tile_unlink(m: &mut AkNavMesh, at: USize) -> Unit {
        let hash: USize = ak_nav_hash(m.tiles[at].x,m.tiles[at].z,len(&m.tile_heads));
        let mut cursor: USize = m.tile_heads[hash];
        if cursor == at+1 { m.tile_heads[hash] = m.tiles[at].next; return; }
        while cursor != 0 {
            let next: USize = m.tiles[cursor-1].next;
            if next == at+1 { m.tiles[cursor-1].next = m.tiles[at].next; return; }
            cursor = next;
        }
    }
    fn ak_tile_head(t: &AkNavTile, x: I32, z: I32) -> USize {
        if len(&t.heads) == 0 || t.dirty { return 0; }
        return t.heads[ak_nav_hash(x,z,len(&t.heads))];
    }
    fn ak_tile_neighbor(t: &AkNavTile, s: AkNavSpan, x: I32, z: I32, profile: AkNavProfile) -> USize {
        let mut i: USize = ak_tile_head(t,x,z);
        let half: F32 = profile.cell*0.5;
        let mut distance: F32 = profile.step+0.0001;
        let mut best: USize = 0;
        while i != 0 {
            let b: AkNavSpan = t.spans[i-1];
            if b.poly != 0 && b.x == x && b.z == z {
                let gap: F32 = abs(s.y-b.y+half*(cast<F32>(x-s.x)*(s.dx+b.dx)+cast<F32>(z-s.z)*(s.dz+b.dz)));
                if gap < distance { distance = gap; best = i; }
            }
            i = b.next;
        }
        return best;
    }

    // Match both directions to disambiguate stacked floors. Coalesce only
    // consecutive cell pairs connecting the same pair of convex polygons.
    record AkNavSeam repr(C) { a: USize; b: USize; first: I32; end_: I32; }
    fn ak_tile_stitch(m: &mut AkNavMesh, first: USize, second: USize, along_z: Bool,
        rows: &mut Buffer<AkNavSeam>) -> Unit {
        let a: &AkNavTile = &m.tiles[first];
        let b: &AkNavTile = &m.tiles[second];
        if a.dirty || b.dirty || len(&a.polys) == 0 || len(&b.polys) == 0 { return; }
        let x0: I32 = a.x*m.side; let z0: I32 = a.z*m.side;
        resize(rows,0);
        let mut previous: Array<USize,32> = zero<Array<USize,32>>();
        let mut count: USize = 0;
        for i in 0..cast<USize>(m.side) {
            let k: I32 = cast<I32>(i);
            let mut x: I32 = x0+m.side-1; let mut z: I32 = z0+k;
            let mut dx: I32 = 1; let mut dz: I32 = 0;
            if !along_z { x = x0+k; z = z0+m.side-1; dx = 0; dz = 1; }
            let mut slot: USize = ak_tile_head(a,x,z);
            let mut current: Array<USize,32> = zero<Array<USize,32>>();
            let mut used: USize = 0;
            while slot != 0 {
                let old: USize = slot;
                let s: AkNavSpan = a.spans[slot-1]; slot = s.next;
                if s.x != x || s.z != z || s.poly == 0 { continue; }
                let j: USize = ak_tile_neighbor(b,s,x+dx,z+dz,m.profile);
                if j == 0 || ak_tile_neighbor(a,b.spans[j-1],x,z,m.profile) != old { continue; }
                let from: USize = a.base+s.poly; let to: USize = b.base+b.spans[j-1].poly;
                let mut match_: USize = 0;
                for u in 0..count {
                    let r: AkNavSeam = (*rows)[previous[u]];
                    if r.a == from && r.b == to { match_ = previous[u]+1; break; }
                }
                if match_ == 0 { push(rows,AkNavSeam(from,to,k,k+1)); match_ = len(rows); }
                else { (*rows)[match_-1].end_ = k+1; }
                current[used] = match_-1; used = used+1;
            }
            previous = current; count = used;
        }
        let size: F32 = m.profile.cell;
        for j in 0..len(rows) {
            let pair: AkNavSeam = (*rows)[j];
            let mut right: AkVec3 = AkVec3(cast<F32>(x0+m.side)*size,0.0,cast<F32>(z0+pair.first)*size);
            let mut left: AkVec3 = AkVec3(right.x,0.0,cast<F32>(z0+pair.end_)*size);
            if !along_z {
                right = AkVec3(cast<F32>(x0+pair.end_)*size,0.0,cast<F32>(z0+m.side)*size);
                left = AkVec3(cast<F32>(x0+pair.first)*size,0.0,right.z);
            }
            left.y = ak_nav_surface_y(m.polys[pair.b-1],left.x,left.z);
            right.y = ak_nav_surface_y(m.polys[pair.b-1],right.x,right.z);
            push(&mut m.edges,AkNavPortal(pair.b,m.polys[pair.a-1].first,left,right));
            m.polys[pair.a-1].first = len(&m.edges);
            left.y = ak_nav_surface_y(m.polys[pair.a-1],left.x,left.z);
            right.y = ak_nav_surface_y(m.polys[pair.a-1],right.x,right.z);
            push(&mut m.edges,AkNavPortal(pair.a,m.polys[pair.b-1].first,right,left));
            m.polys[pair.b-1].first = len(&m.edges);
        }
        m.tile_stats.seams = m.tile_stats.seams+len(rows);
    }

    // Spans remain in their tile. Only compact polygon / portal arrays are
    // published to the original A* and funnel, never a second full height grid.
    fn ak_tile_publish(m: &mut AkNavMesh) -> Unit {
        resize(&mut m.polys,0); resize(&mut m.edges,0); resize(&mut m.poly_tiles,0);
        m.regions = 0; m.walked = 0; m.tile_stats.seams = 0; m.tile_stats.dirty = 0;
        for i in 0..len(&m.tiles) {
            let t: &mut AkNavTile = &mut m.tiles[i];
            t.base = len(&m.polys);
            if t.dirty { m.tile_stats.dirty = m.tile_stats.dirty+1; continue; }
            let edge: USize = len(&m.edges);
            m.walked = m.walked+len(&t.spans);
            for j in 0..len(&t.polys) {
                let mut p: AkNavPoly = t.polys[j]; p.region = 0;
                if p.first != 0 { p.first = p.first+edge; }
                push(&mut m.polys,p); push(&mut m.poly_tiles,i);
            }
            for j in 0..len(&t.edges) {
                let mut e: AkNavPortal = t.edges[j]; e.to = e.to+t.base;
                if e.next != 0 { e.next = e.next+edge; }
                push(&mut m.edges,e);
            }
        }
        let mut rows: Buffer<AkNavSeam> = buffer<AkNavSeam>(0);
        for i in 0..len(&m.tiles) {
            let x: I32 = m.tiles[i].x; let z: I32 = m.tiles[i].z;
            let east: USize = ak_tile_find(&*m,x+1,z);
            let north: USize = ak_tile_find(&*m,x,z+1);
            if east != 0 { ak_tile_stitch(m,i,east-1,true,&mut rows); }
            if north != 0 { ak_tile_stitch(m,i,north-1,false,&mut rows); }
        }
        ak_nav_regions(m);
        m.tile_stats.resident = len(&m.tiles)-m.tile_stats.dirty;
        m.epoch = wrapping_add(m.epoch,U64(1));
    }

    record AkNavWant repr(C) { key: AkNavKey; next: USize; }
    record AkNavDemand repr(C) {
        key: AkNavKey; goal: AkNavKey; rings: I32; path: Bool;
    }
    record AkNavStream repr(C) {
        cfg: AkNavTiling; index: AkNavIndex; serial: U64;
        wants: Buffer<AkNavWant>; buckets: Buffer<USize>; batch: Buffer<AkNavKey>;
        sources: Buffer<AkNavDemand>; count: USize; changed: Bool; overflow: USize;
        field_owner: AkEntityId; surface: U64; generation: U64; sampled: U64;
        patches: Buffer<AkNavKey>; visible: USize; field_x: I32; field_z: I32;
    }

    fn ak_tile_focus(s: &mut AkNavStream, key: AkNavKey, goal: AkNavKey, rings: I32, path: Bool) -> Unit {
        let d: AkNavDemand = AkNavDemand(key,goal,rings,path);
        if s.count == len(&s.sources) { push(&mut s.sources,d); s.changed = true; }
        else {
            let old: AkNavDemand = s.sources[s.count];
            if !ak_tile_same(old.key,key) || !ak_tile_same(old.goal,goal) || old.rings != rings || old.path != path {
                s.sources[s.count] = d; s.changed = true;
            }
        }
        s.count = s.count+1;
    }
    fn ak_tile_anchors(s: &mut AkNavStream, m: &AkNavMesh, scene: &AkScene) -> Unit {
        for i in 0..len(&scene.world.regions) {
            let at: USize = cast<USize>(scene.world.regions[i])-1;
            let e: &AkEntity = &scene.world.entities[at];
            if !ak_life_active(e) || e.region.mode == 0 || e.region.mode > 3 { continue; }
            let mut center: AkWorldPosition = ak_ecs_position(e);
            let id: AkEntityId = AkEntityId(cast<U32>(at+1),scene.world.slots[at].generation);
            let b: USize = ak_physics_body_slot(&scene.physics,id);
            if b < len(&scene.physics.bodies) && scene.physics.bodies[b].kind != 0 &&
                ak_physics_enabled(scene.physics.bodies[b]) { center = scene.physics.bodies[b].position; }
            let p: AkVec3 = ak_world_relative(center,m.origin,1024.0);
            let mut radius: U32 = s.cfg.radius;
            if e.region.mode == 1 && e.region.preload < radius { radius = e.region.preload; }
            if e.region.mode == 2 {
                let coverage: F32 = -floor(-e.region.radius/(cast<F32>(m.side)*m.profile.cell));
                if coverage < cast<F32>(radius) { radius = cast<U32>(coverage); }
            }
            let key: AkNavKey = ak_tile_key(m,p);
            ak_tile_focus(s,key,key,cast<I32>(radius),false);
        }
    }

    fn ak_tile_request(s: &mut AkNavStream, key: AkNavKey) -> Unit {
        let limit: I32 = 4000000/cast<I32>(s.cfg.side);
        if key.x < -limit || key.x >= limit || key.z < -limit || key.z >= limit { s.overflow = s.overflow+1; return; }
        let h: USize = ak_nav_hash(key.x,key.z,len(&s.buckets));
        let mut i: USize = s.buckets[h];
        while i != 0 {
            if ak_tile_same(s.wants[i-1].key,key) { return; }
            i = s.wants[i-1].next;
        }
        if len(&s.wants) == cast<USize>(s.cfg.capacity) { s.overflow = s.overflow+1; return; }
        push(&mut s.wants,AkNavWant(key,s.buckets[h])); s.buckets[h] = len(&s.wants);
    }
    fn ak_tile_distance(a: AkNavKey, b: AkNavKey) -> I32 {
        let mut x: I32 = b.x-a.x; if x < 0 { x = -x; }
        let mut z: I32 = b.z-a.z; if z < 0 { z = -z; }
        if x > z { return x; }
        return z;
    }
    fn ak_tile_line(a: AkNavKey, b: AkNavKey, i: I32, d: I32) -> AkNavKey {
        if i >= d { return b; }
        let u: F64 = cast<F64>(i)/cast<F64>(d);
        return AkNavKey(a.x+cast<I32>(floor(cast<F64>(b.x-a.x)*u+0.5)),
            a.z+cast<I32>(floor(cast<F64>(b.z-a.z)*u+0.5)));
    }
    fn ak_tile_ring(s: &mut AkNavStream, p: AkNavKey, r: I32) -> Unit {
        for j in 0..cast<USize>(r*2) {
            let t: I32 = cast<I32>(j)-r;
            ak_tile_request(s,AkNavKey(p.x+t,p.z-r)); ak_tile_request(s,AkNavKey(p.x-t,p.z+r));
            ak_tile_request(s,AkNavKey(p.x-r,p.z-t)); ak_tile_request(s,AkNavKey(p.x+r,p.z+t));
        }
    }
    // Generate the queue only on a cell transition or a policy/goal change.
    // Centres precede corridors, with equal-distance steps interleaved by source.
    fn ak_tile_plan(s: &mut AkNavStream) -> Unit {
        if len(&s.sources) != s.count { resize(&mut s.sources,s.count); s.changed = true; }
        if !s.changed { return; }
        s.changed = false; s.overflow = 0;
        resize(&mut s.wants,0);
        for i in 0..len(&s.buckets) { s.buckets[i] = 0; }
        let mut longest: I32 = 0;
        for i in 0..s.count {
            let d: AkNavDemand = s.sources[i];
            ak_tile_request(s,d.key);
            if d.path {
                let length: I32 = ak_tile_distance(d.key,d.goal);
                if length > longest { longest = length; }
            }
        }
        if longest > cast<I32>(s.cfg.capacity) { longest = cast<I32>(s.cfg.capacity); }
        for step in 0..cast<USize>(longest) {
            if len(&s.wants) >= cast<USize>(s.cfg.capacity) { s.overflow = s.overflow+1; return; }
            for i in 0..s.count {
                let d: AkNavDemand = s.sources[i];
                if !d.path { continue; }
                let length: I32 = ak_tile_distance(d.key,d.goal);
                if cast<I32>(step) >= length { continue; }
                let p: AkNavKey = ak_tile_line(d.key,d.goal,cast<I32>(step+1),length);
                let last: AkNavKey = ak_tile_line(d.key,d.goal,cast<I32>(step),length);
                ak_tile_request(s,p);
                if last.x != p.x && last.z != p.z {
                    ak_tile_request(s,AkNavKey(last.x,p.z)); ak_tile_request(s,AkNavKey(p.x,last.z));
                }
            }
        }
        for band in 1..cast<USize>(s.cfg.radius)+1 {
            let r: I32 = cast<I32>(band);
            for i in 0..s.count {
                let d: AkNavDemand = s.sources[i];
                if d.rings < r { continue; }
                if len(&s.wants) >= cast<USize>(s.cfg.capacity) { s.overflow = s.overflow+1; return; }
                ak_tile_ring(s,d.key,r);
                if !d.path { continue; }
                let length: I32 = ak_tile_distance(d.key,d.goal);
                for k in 0..cast<USize>(length) {
                    if len(&s.wants) >= cast<USize>(s.cfg.capacity) { s.overflow = s.overflow+1; return; }
                    ak_tile_ring(s,ak_tile_line(d.key,d.goal,cast<I32>(k+1),length),r);
                }
            }
        }
    }

    fn ak_tile_memory(t: &AkNavTile) -> U64 {
        return cast<U64>(len(&t.spans)*size_of<AkNavSpan>()+len(&t.heads)*size_of<USize>()+
            len(&t.polys)*(size_of<AkNavPoly>()*2+size_of<USize>())+len(&t.edges)*size_of<AkNavPortal>()*2);
    }
    fn ak_tile_take(t: &mut AkNavTile) -> AkNavTile { return move *t; }
    fn ak_tile_remove(m: &mut AkNavMesh, at: USize) -> Unit {
        let last: USize = len(&m.tiles)-1;
        ak_tile_unlink(m,at);
        m.tile_stats.bytes = m.tile_stats.bytes-ak_tile_memory(&m.tiles[at]);
        if at != last {
            ak_tile_unlink(m,last);
            let item: AkNavTile = ak_tile_take(&mut m.tiles[last]);
            m.tiles[at] = move item; ak_tile_link(m,at);
        }
        resize(&mut m.tiles,last);
    }
    fn ak_tile_oldest(m: &AkNavMesh, stamp: U64) -> USize {
        let mut best: USize = len(&m.tiles); let mut age: U64 = stamp;
        for i in 0..len(&m.tiles) {
            if m.tiles[i].touched < age { age = m.tiles[i].touched; best = i; }
        }
        return best;
    }
    fn ak_tile_invalidate(m: &mut AkNavMesh, bounds: AkAabb) -> Bool {
        let margin: F32 = m.profile.radius+m.profile.cell*2.0;
        let lo: AkNavKey = ak_tile_key(&*m,ak_geo_subtract(bounds.minimum,AkVec3(margin,0.0,margin)));
        let hi: AkNavKey = ak_tile_key(&*m,ak_geo_add(bounds.maximum,AkVec3(margin,0.0,margin)));
        let mut changed: Bool = false;
        for i in 0..len(&m.tiles) {
            let t: &mut AkNavTile = &mut m.tiles[i];
            if !t.dirty && t.x >= lo.x && t.x <= hi.x && t.z >= lo.z && t.z <= hi.z {
                t.dirty = true; changed = true; m.tile_stats.invalidated = m.tile_stats.invalidated+1;
            }
        }
        return changed;
    }

    record AkNavProduct repr(C) { tile: AkNavTile; samples: USize; ok: Bool; }
    fn ak_tile_job(i: USize, batch: &Buffer<AkNavKey>, scene: &AkScene, index: &AkNavIndex,
        side: I32) -> AkNavProduct guarantees(ThreadSafe) {
        let p: AkNavKey = batch[i];
        let mut data_: AkNavMesh = zero<AkNavMesh>();
        let mut job: AkNavProduct = zero<AkNavProduct>();
        if !ak_nav_bake_tile(&mut data_,scene,index,p.x,p.z,side) { return move job; }
        job.ok = true; job.samples = data_.samples; job.tile.x = p.x; job.tile.z = p.z;
        job.tile.heads = move data_.heads; job.tile.spans = move data_.spans;
        job.tile.polys = move data_.polys; job.tile.edges = move data_.edges;
        return move job;
    }
    fn ak_tile_reindex(s: &mut AkNavStream, m: &mut AkNavMesh, scene: &AkScene) -> Bool {
        s.index = ak_nav_index(scene,m.origin);
        if !s.index.valid { return false; }
        m.revision = wrapping_add(m.revision,U64(1));
        ak_nav_sight_volumes(m,scene,&s.index);
        return true;
    }
    // The controller field is repacked when the 3x3 camera window or remote
    // support patches change. Preserve overlapping cells, including a patch
    // moving from the remote set into the centre ring.
    fn ak_tile_field(s: &mut AkNavStream, m: &mut AkNavMesh, scene: &AkScene) -> Bool {
        let f: &AkCharacterField = &scene.characters.field;
        let same: Bool = f.owner.index == s.field_owner.index && f.owner.generation == s.field_owner.generation &&
            f.surface_epoch == s.surface;
        if same && f.owner.index == 0 { return false; }
        if same && f.generation == s.generation && s.sampled == f.sampled && f.x == s.field_x && f.z == s.field_z &&
            len(&s.patches) == 9+len(&f.patches) && s.visible == f.visible { return false; }
        let mut next: Buffer<AkNavKey> = buffer<AkNavKey>(0);
        if f.owner.index != 0 {
            for j in 0..9 {
                push(&mut next,AkNavKey(f.x+cast<I32>(j%3)-1,f.z+cast<I32>(j/3)-1));
            }
            for j in 0..len(&f.patches) { push(&mut next,AkNavKey(f.patches[j].x,f.patches[j].z)); }
        }
        if !same {
            for j in 0..len(&m.tiles) {
                if !m.tiles[j].dirty { m.tiles[j].dirty = true; m.tile_stats.invalidated = m.tile_stats.invalidated+1; }
            }
        } else {
            for i in 0..len(&next)+len(&s.patches) {
                let mut key: AkNavKey = zero<AkNavKey>(); let mut keep: Bool = false;
                if i < len(&next) {
                    key = next[i];
                    for j in 0..len(&s.patches) { if ak_tile_same(s.patches[j],key) { keep = true; break; } }
                } else {
                    key = s.patches[i-len(&next)];
                    for j in 0..len(&next) { if ak_tile_same(next[j],key) { keep = true; break; } }
                }
                if !keep {
                    let bounds: AkAabb = ak_nav_patch_bounds(scene,m.origin,key.x,key.z);
                    ak_tile_invalidate(m,bounds);
                }
            }
        }
        s.patches = move next; s.field_owner = f.owner; s.surface = f.surface_epoch;
        s.generation = f.generation; s.sampled = f.sampled; s.field_x = f.x; s.field_z = f.z; s.visible = f.visible;
        return true;
    }

    fn ak_nav_leg(m: &AkNavMesh, start: AkVec3, goal: AkVec3) -> AkVec3 {
        if m.side == 0 { return goal; }
        let a: AkNavKey = ak_tile_key(m,start); let b: AkNavKey = ak_tile_key(m,goal);
        let d: I32 = ak_tile_distance(a,b);
        let limit: I32 = m.horizon;
        if d <= limit { return goal; }
        let t: F32 = cast<F32>(limit)/cast<F32>(d);
        return ak_geo_add(start,ak_geo_scale(ak_geo_subtract(goal,start),t));
    }

    fn ak_nav_loaded(m: &AkNavMesh, p: AkVec3) -> Bool {
        let key: AkNavKey = ak_tile_key(m,p);
        let at: USize = ak_tile_find(m,key.x,key.z);
        return at != 0 && !m.tiles[at-1].dirty;
    }

    fn ak_tile_open(s: &mut AkNavStream, m: &mut AkNavMesh, scene: &AkScene) -> Bool {
        let cfg: AkNavTiling = ak_nav_tiling(scene.world.nav_tiles);
        if !ak_nav_tiling_valid(cfg) { return false; }
        *s = zero<AkNavStream>(); *m = zero<AkNavMesh>();
        s.cfg = cfg; s.changed = true;
        // Only a new mesh lifetime changes the cache namespace. Tile publishes
        // advance epoch and preserve local trees for tiles with unchanged versions.
        m.identity = os_monotonic_ns(); m.routing = ak_nav_routing(scene.world.routing);
        m.capacity = cast<USize>(cfg.capacity); m.horizon = cast<I32>(cfg.capacity/5);
        if m.horizon > 48 { m.horizon = 48; }
        m.origin = ak_nav_origin(scene); m.profile = ak_nav_profile(scene.world.navigation);
        m.slope_cos = cos(m.profile.slope*0.01745329252); m.side = cast<I32>(cfg.side);
        let mut n: USize = 32;
        while n < cast<USize>(cfg.capacity)*2 { n = n*2; }
        resize(&mut s.buckets,n); resize(&mut m.tile_heads,n);
        return ak_tile_reindex(s,m,scene);
    }
    fn ak_tile_pump(s: &mut AkNavStream, m: &mut AkNavMesh, scene: &AkScene,
        workers: &AkFrameWorkers, dirty: Bool, drain: Bool) -> Bool {
        let planned: Bool = s.changed || len(&s.sources) != s.count;
        ak_tile_plan(s);
        let total: USize = len(&s.wants);
        let idle: Bool = !planned && !dirty && m.tile_stats.queued == 0 && !drain;
        // A completely pinned cache has no eviction clock. Otherwise a single
        // camera move after a long pause would expire the entire working set.
        if !idle || len(&m.tiles) != total { s.serial = wrapping_add(s.serial,U64(1)); }
        if idle && (len(&m.tiles) == total || s.serial%32 != 0) {
            m.tile_stats.reused = m.tile_stats.reused+cast<U64>(total);
            return true;
        }
        m.tile_stats.clipped = s.overflow;
        let mut publish: Bool = dirty;
        let capacity: USize = cast<USize>(s.cfg.capacity);
        let budget: USize = cast<USize>(s.cfg.builds);
        let mut cursor: USize = 0;
        m.tile_stats.queued = 0;
        resize(&mut s.batch,0);
        for j in 0..total {
            let key: AkNavKey = s.wants[j].key;
            let at: USize = ak_tile_find(&*m,key.x,key.z);
            if at != 0 {
                m.tiles[at-1].touched = s.serial;
                if !m.tiles[at-1].dirty { m.tile_stats.reused = m.tile_stats.reused+1; continue; }
            }
            push(&mut s.batch,key);
        }
        // Keep recently unused tiles warm, discarding dirty unclaimed data
        // immediately. Never discard a tile requested by a different source.
        let mut i: USize = 0;
        while i < len(&m.tiles) {
            if m.tiles[i].touched != s.serial &&
                (m.tiles[i].dirty || wrapping_sub(s.serial,m.tiles[i].touched) >= 120) {
                ak_tile_remove(m,i); m.tile_stats.evicted = m.tile_stats.evicted+1; publish = true;
            } else { i = i+1; }
        }
        let count: USize = len(&s.batch);
        while cursor < count {
            let mut end: USize = cursor+budget;
            if end > count { end = count; }
            let mut products: Buffer<AkNavProduct> = buffer<AkNavProduct>(0);
            if end > cursor+1 && len(&workers.pool) != 0 && !workers.serial {
                products = parallel_map(&workers.pool[0],cursor,end,1,ak_tile_job,&s.batch,scene,&s.index,m.side);
                m.tile_stats.parallel_ = m.tile_stats.parallel_+cast<U64>(end-cursor);
            } else {
                for j in cursor..end {
                    let out: AkNavProduct = ak_tile_job(j,&s.batch,scene,&s.index,m.side);
                    push(&mut products,move out);
                }
            }
            // Commit only complete batches, in request order independent of the worker count.
            for j in 0..len(&products) { if !products[j].ok { return false; } }
            m.tile_stats.batches = m.tile_stats.batches+1;
            for j in 0..len(&products) {
                let key: AkNavKey = s.batch[cursor+j];
                let prior: USize = ak_tile_find(&*m,key.x,key.z);
                if prior != 0 { ak_tile_remove(m,prior-1); }
                let bytes: U64 = ak_tile_memory(&products[j].tile);
                while len(&m.tiles) >= capacity || m.tile_stats.bytes+bytes > 268435456 {
                    let old: USize = ak_tile_oldest(&*m,s.serial);
                    if old == len(&m.tiles) { break; }
                    ak_tile_remove(m,old); m.tile_stats.evicted = m.tile_stats.evicted+1;
                }
                publish = true;
                if len(&m.tiles) >= capacity || m.tile_stats.bytes+bytes > 268435456 {
                    m.tile_stats.clipped = m.tile_stats.clipped+1; continue;
                }
                m.tile_stats.built = m.tile_stats.built+1;
                m.tile_stats.samples = m.tile_stats.samples+cast<U64>(products[j].samples);
                m.tile_stats.bytes = m.tile_stats.bytes+bytes;
                let mut tile: AkNavTile = ak_tile_take(&mut products[j].tile);
                tile.touched = s.serial; tile.version = m.tile_stats.built;
                let slot: USize = len(&m.tiles);
                push(&mut m.tiles,move tile); ak_tile_link(m,slot);
            }
            cursor = end;
            if !drain { break; }
        }
        m.tile_stats.queued = count-cursor;
        if publish { ak_tile_publish(m); }
        return true;
    }

    fn ak_nav_preview_tiles(out: &mut AkNavMesh, scene: &AkScene, focus: AkEntityId, goal: AkEntityId) -> Bool {
        let mut m: AkNavMesh = zero<AkNavMesh>(); let mut s: AkNavStream = zero<AkNavStream>();
        if !ak_tile_open(&mut s,&mut m,scene) { return false; }
        let w: &AkWorld = &scene.world;
        let mut p: AkWorldPosition = m.origin;
        if ak_ecs_row(w,focus) != 0 { p = ak_ecs_position(&w.entities[cast<USize>(focus.index)-1]); }
        else {
            for i in 0..len(&w.order) {
                let e: &AkEntity = &w.entities[cast<USize>(w.order[i])-1];
                if (e.components & U32(5)) == 5 { p = ak_ecs_position(e); break; }
            }
        }
        let a: AkNavKey = ak_tile_key(&m,ak_world_relative(p,m.origin,1024.0));
        let mut b: AkNavKey = a;
        if ak_ecs_row(w,goal) != 0 {
            let target: AkWorldPosition = ak_ecs_position(&w.entities[cast<USize>(goal.index)-1]);
            b = ak_tile_key(&m,ak_world_relative(target,m.origin,1024.0));
        }
        let radius: I32 = cast<I32>(s.cfg.radius);
        ak_tile_focus(&mut s,a,b,radius,!ak_tile_same(a,b));
        ak_tile_anchors(&mut s,&m,scene);
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        if !ak_tile_pump(&mut s,&mut m,scene,&serial,false,true) { return false; }
        *out = move m;
        return true;
    }
}
