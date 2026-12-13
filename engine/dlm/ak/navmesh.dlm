module ak.navmesh
import ak.scene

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
    record AkNavMesh repr(C) {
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
    fn ak_nav_triangle(m: &mut AkNavMesh, a: AkVec3, b: AkVec3, c: AkVec3, cost: F32, owner: USize) -> Bool {
        let normal: AkVec3 = ak_geo_cross(ak_geo_subtract(b,a),ak_geo_subtract(c,a));
        if !ak_geo_vec_finite(normal) { return false; }
        if abs(normal.y) < 0.0000001 || abs(normal.y) < ak_geo_length(normal)*m.slope_cos { return true; }
        let dx: F32 = -normal.x/normal.y; let dz: F32 = -normal.z/normal.y;
        let size: F32 = m.profile.cell;
        let low: AkVec3 = ak_geo_min(a,ak_geo_min(b,c)); let high: AkVec3 = ak_geo_max(a,ak_geo_max(b,c));
        if !(low.x >= -4000000.0*size && low.z >= -4000000.0*size && high.x <= 4000000.0*size && high.z <= 4000000.0*size) { return false; }
        let x0: I32 = cast<I32>(floor(low.x/size)); let z0: I32 = cast<I32>(floor(low.z/size));
        let w: USize = cast<USize>(floor(high.x/size)-cast<F32>(x0)+1.0);
        let h: USize = cast<USize>(floor(high.z/size)-cast<F32>(z0)+1.0);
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

    fn ak_nav_collect(m: &mut AkNavMesh, scene: &AkScene) -> Bool {
        let world: &AkWorld = &scene.world;
        let mut anchored: Bool = false;
        for row in 0..len(&world.order) {
            let e: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
            if e.surface_nav.kind == 1 || e.surface_nav.kind == 4 || (e.terrain.cells != 0 && e.surface_nav.kind == 0) {
                m.origin = ak_ecs_position(e); anchored = true; break;
            }
        }
        if !anchored {
            for i in 0..len(&scene.physics.bodies) {
                let body: AkPhysicsBody = scene.physics.bodies[i];
                if body.kind == 0 && ak_physics_enabled(body) { m.origin = body.position; break; }
            }
        }
        for row in 0..len(&world.order) {
            let e: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
            let s: AkNavSource = e.surface_nav;
            if s.kind == 5 || (s.kind == 0 && e.terrain.cells == 0) { continue; }
            let pos: AkVec3 = ak_world_relative(ak_ecs_position(e),m.origin,1024.0);
            let t: AkEulerTransform = e.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
            let x: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0)); let y: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
            let z: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
            let ext: AkVec3 = AkVec3(s.width*abs(t.scale.x)*0.5,s.height*abs(t.scale.y)*0.5,s.depth*abs(t.scale.z)*0.5);
            if !ak_geo_vec_finite(pos) || !ak_geo_vec_finite(ext) { return false; }
            if s.kind == 1 {
                if !ak_nav_quad(m,pos,ak_geo_scale(x,ext.x),ak_geo_scale(z,ext.z),s.cost,0) { return false; }
            } else if s.kind == 2 || s.kind == 3 {
                let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
                shape.kind = 1; shape.box_ = AkPhysicsBox(pos,x,y,z,ext);
                let mut cost: F32 = 0.0;
                if s.kind == 3 { cost = s.cost; }
                push(&mut m.volumes,AkNavVolume(shape,cost,0));
            } else {
                let model: AkMat4 = ak_transform_trs(pos,q,t.scale);
                let cost: F32 = ak_pc_max(s.cost,1.0);
                for j in 0..e.terrain.cells {
                    for i in 0..e.terrain.cells {
                        let a: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(&e.terrain,i,j));
                        let b: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(&e.terrain,i+1,j));
                        let c: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(&e.terrain,i,j+1));
                        let d: AkVec3 = ak_geo_transform_point(model,ak_terrain_at(&e.terrain,i+1,j+1));
                        if !ak_nav_triangle(m,a,b,c,cost,0) || !ak_nav_triangle(m,b,d,c,cost,0) { return false; }
                    }
                }
            }
        }
        for i in 0..len(&scene.physics.colliders) {
            let c: AkPhysicsCollider = scene.physics.colliders[i];
            let body: AkPhysicsBody = scene.physics.bodies[c.body];
            if body.kind != 0 || !ak_physics_enabled(body) || (c.flags & 3) != 1 || ak_ecs_row(world,body.entity) == 0 { continue; }
            let e: &AkEntity = &world.entities[cast<USize>(body.entity.index)-1];
            if e.surface_nav.kind != 0 || e.agent.mode != 0 { continue; }
            let shape: AkPhysicsShape = ak_physics_shape(body,c,ak_world_relative(body.position,m.origin,1024.0));
            push(&mut m.volumes,AkNavVolume(shape,0.0,i+1));
            if !ak_pc_round(shape) && !ak_nav_box_top(m,shape.box_,i+1) { return false; }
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
        if low.x > 4000001.0*size || low.z > 4000001.0*size || high.x < -4000001.0*size || high.z < -4000001.0*size { return true; }
        let x0: I32 = cast<I32>(floor(ak_pc_max(low.x/size,-4000001.0)));
        let z0: I32 = cast<I32>(floor(ak_pc_max(low.z/size,-4000001.0)));
        let w: USize = cast<USize>(floor(ak_pc_min(high.x/size,4000001.0))-cast<F32>(x0)+1.0);
        let h: USize = cast<USize>(floor(ak_pc_min(high.z/size,4000001.0))-cast<F32>(z0)+1.0);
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
            for i in 0..len(&m.spans) {
                if m.spans[i].blocked || m.spans[i].poly != 0 { continue; }
                if len(&m.polys) >= 262144 { return false; }
                ak_nav_rect(&mut m,i);
            }
            ak_nav_portals(&mut m);
            ak_nav_regions(&mut m);
        }
        *mesh = move m;
        return true;
    }
}
