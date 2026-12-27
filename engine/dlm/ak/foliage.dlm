module ak.foliage
import ak.physics
import ak.hierarchy

native {
    fn ak_stem_key(tile: &AkStemTile, tag: AkGroundStem) -> AkStemKey {
        let mut k: AkStemKey = tile.key;
        k.u = tag.x; k.v = tag.z; k.source = tag.source;
        return k;
    }

    fn ak_stem_same(a: AkStemKey, b: AkStemKey) -> Bool {
        return a.owner == b.owner && a.generation == b.generation && a.seed == b.seed && a.x == b.x && a.z == b.z &&
            a.u == b.u && a.v == b.v && a.source == b.source;
    }

    fn ak_stem_hash(k: AkStemKey, size: USize) -> USize {
        let h: U32 = wrapping_mul(k.owner,U32(0x9e3779b9)) ^ wrapping_mul(k.u,U32(0x85ebca6b)) ^
            wrapping_mul(k.v,U32(0xc2b2ae35)) ^ wrapping_mul(cast<U32>(cast<I64>(k.x)+2147483648),U32(1103515245)) ^
            wrapping_mul(cast<U32>(cast<I64>(k.z)+2147483648),U32(0x27d4eb2d)) ^ k.seed;
        return cast<USize>(h ^ (h >> 16))%size;
    }

    fn ak_stem_find(f: &AkFoliage, key: AkStemKey) -> USize {
        if len(&f.slots) == 0 { return 0; }
        let mut i: USize = f.slots[ak_stem_hash(key,len(&f.slots))];
        while i != 0 {
            if ak_stem_same(f.scars[i-1].key,key) { return i; }
            i = f.scars[i-1].link;
        }
        return 0;
    }

    fn ak_stem_insert(f: &mut AkFoliage, record_: AkStemScar) -> USize {
        let n: USize = len(&f.scars);
        if n >= 65536 { f.stats.overflow = wrapping_add(f.stats.overflow,U64(1)); return 0; }
        if n >= len(&f.slots) {
            resize(&mut f.slots,n*2+128);
            for i in 0..len(&f.slots) { f.slots[i] = 0; }
            for i in 0..n {
                let col: USize = ak_stem_hash(f.scars[i].key,len(&f.slots));
                f.scars[i].link = f.slots[col]; f.slots[col] = i+1;
            }
        }
        let at: USize = ak_stem_hash(record_.key,len(&f.slots));
        let mut entry: AkStemScar = record_; entry.link = f.slots[at];
        push(&mut f.scars,entry); f.slots[at] = n+1;
        return n+1;
    }

    // Eight-metre cells, separate wood lists for shots and capsule sweeps.
    fn ak_stem_cell(v: F32) -> I32 { return cast<I32>(floor(ak_math_clamp(v*0.125,-100000000.0,100000000.0))); }
    fn ak_stem_bucket(x: I32, z: I32, size: USize) -> USize {
        let h: U32 = wrapping_mul(cast<U32>(cast<I64>(x)+2147483648),U32(73856093)) ^ wrapping_mul(cast<U32>(cast<I64>(z)+2147483648),U32(19349663));
        return cast<USize>(h)%size;
    }

    fn ak_stem_link(g: &mut AkStemGrid, id: USize) -> Unit {
        let p: AkVec3 = ak_world_relative(g.plants[id].rest.position,g.anchor,1024.0);
        let x: I32 = ak_stem_cell(p.x); let z: I32 = ak_stem_cell(p.z);
        let at: USize = ak_stem_bucket(x,z,len(&g.slots));
        let mut link: USize = g.slots[at];
        while link != 0 && (g.cells[link-1].x != x || g.cells[link-1].z != z) { link = g.cells[link-1].next; }
        if link == 0 {
            push(&mut g.cells,AkGustCell(x,z,g.slots[at],0,0,false));
            link = len(&g.cells); g.slots[at] = link;
        }
        g.plants[id].next = g.cells[link-1].first; g.cells[link-1].first = id+1;
        if g.plants[id].tag.family == 7 {
            g.plants[id].woody = g.cells[link-1].woody; g.cells[link-1].woody = id+1;
        }
    }

    fn ak_stem_scan(g: &AkStemGrid, start: AkWorldPosition, delta: AkVec3, pad: F32, wood: Bool) -> AkStemScan {
        let p: AkVec3 = ak_world_relative(start,g.anchor,1024.0);
        let mut q: AkStemScan = zero<AkStemScan>();
        q.lo = ak_stem_cell(p.x+ak_pc_min(0.0,delta.x)-pad);
        q.hi = ak_stem_cell(p.x+ak_pc_max(0.0,delta.x)+pad);
        q.x = q.lo; q.z = ak_stem_cell(p.z+ak_pc_min(0.0,delta.z)-pad);
        q.end_ = ak_stem_cell(p.z+ak_pc_max(0.0,delta.z)+pad);
        q.wood = wood;
        q.linear = cast<USize>(q.hi-q.lo+1)*cast<USize>(q.end_-q.z+1) > len(&g.cells)*2;
        return q;
    }

    fn ak_stem_next(g: &AkStemGrid, q: &mut AkStemScan) -> USize {
        while q.first == 0 {
            let mut cell: USize = 0;
            if q.linear {
                if q.slot >= len(&g.cells) { return 0; }
                q.slot = q.slot+1;
                let c: AkGustCell = g.cells[q.slot-1];
                if c.x < q.lo || c.x > q.hi || c.z < q.z || c.z > q.end_ { continue; }
                cell = q.slot;
            } else {
                if q.z > q.end_ || len(&g.slots) == 0 { return 0; }
                cell = g.slots[ak_stem_bucket(q.x,q.z,len(&g.slots))];
                while cell != 0 && (g.cells[cell-1].x != q.x || g.cells[cell-1].z != q.z) { cell = g.cells[cell-1].next; }
                q.x = q.x+1;
                if q.x > q.hi { q.x = q.lo; q.z = q.z+1; }
                if cell == 0 { continue; }
            }
            q.first = g.cells[cell-1].first;
            if q.wood { q.first = g.cells[cell-1].woody; }
        }
        let id: USize = q.first;
        q.first = g.plants[id-1].next;
        if q.wood { q.first = g.plants[id-1].woody; }
        return id;
    }

    fn ak_stem_item(f: &AkFoliage, row: USize, index: USize, tile: &AkGroundTile) -> AkGroundItem {
        if f.active && row < len(&f.grid.tiles) {
            let t: &AkStemTile = &f.grid.tiles[row];
            if index >= len(&tile.objects) { return t.stumps[index-len(&tile.objects)]; }
            if index < len(&t.slots) && t.slots[index] != 0 { return f.grid.plants[t.slots[index]-1].pose; }
        }
        return tile.objects[index];
    }

    fn ak_stem_extras(f: &AkFoliage, row: USize) -> USize {
        if f.active && row < len(&f.grid.tiles) { return len(&f.grid.tiles[row].stumps); }
        return 0;
    }

    fn ak_stem_unit(v: AkVec3, fallback: AkVec3) -> AkVec3 {
        return ak_geo_normalize(AkVec3(v.x,0.0,v.z),fallback);
    }

    fn ak_stem_limit(v: AkVec3, limit: F32) -> AkVec3 {
        let d: F32 = ak_geo_length_squared(v);
        if d > limit*limit { return ak_geo_scale(v,limit/sqrt(d)); }
        return v;
    }

    fn ak_stump_height(s: &AkLivingStem) -> F32 {
        return ak_pc_min(s.height*0.16,ak_math_clamp(s.width*1.65,0.14,0.69));
    }

    fn ak_stem_broken(f: &AkFoliage, id: USize) -> Bool {
        let scar: USize = f.grid.plants[id].scar;
        return scar != 0 && f.scars[scar-1].damage >= 1.0;
    }

    fn ak_stem_log(f: &mut AkFoliage, id: USize) -> Unit {
        let s: &AkLivingStem = &f.grid.plants[id];
        let h: F32 = ak_stump_height(s); let d: F32 = s.width*2.1;
        let pos: AkWorldPosition = ak_world_add_offset(s.rest.position,AkVec3(0.0,h*0.5,0.0),1024.0);
        let stub: AkGroundItem = AkGroundItem(f.stump,pos,AkVec3(0.0,s.rest.rotation.y,0.0),AkVec3(d,h,d));
        let row: USize = s.tile;
        push(&mut f.grid.tiles[row].stumps,stub);
        f.grid.crowns = ak_pc_max(f.grid.crowns,s.height);
        f.scars[s.scar-1].bound = id+1;
        push(&mut f.grid.logs,id);
    }

    fn ak_stem_fall_pose(s: &mut AkLivingStem, scar: AkStemScar) -> Unit {
        let dir: AkVec3 = scar.direction;
        let q: AkQuat = ak_geo_axis_angle(AkVec3(dir.z,0.0,-dir.x),scar.angle);
        let h: F32 = ak_stump_height(&*s);
        s.pose = s.rest;
        s.pose.position = ak_world_add_offset(s.rest.position,AkVec3(0.0,h,0.0),1024.0);
        s.pose.scale.y = s.rest.scale.y*(1.0-h/s.height);
        s.pose.rotation = ak_tree_euler(ak_geo_quat_multiply(q,s.base));
        s.axis = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
    }

    // Sample the rendered, stitched terrain on both sides of tile boundaries.
    fn ak_stem_landing(grid: &AkStemGrid, id: USize, dir: AkVec3) -> F32 {
        let p: &AkLivingStem = &grid.plants[id];
        let h: F32 = ak_stump_height(p);
        let mut angle: F32 = 2.45;
        let mut seen: Bool = false;
        for i in 1..13 {
            let d: F32 = cast<F32>(i)*(p.height-h)/12.0;
            let sample: AkWorldPosition = ak_world_add_offset(p.rest.position,ak_geo_scale(dir,d),1024.0);
            for j in 0..len(&grid.tiles) {
                let t: &AkStemTile = &grid.tiles[(p.tile+j)%len(&grid.tiles)];
                if t.surface.cells == 0 || t.key.owner != grid.tiles[p.tile].key.owner { continue; }
                let q: AkQuat = t.rotation;
                let local: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),ak_world_relative(sample,t.shape.position,1024.0));
                let hit: AkTerrainPoint = ak_terrain_sample(&t.surface,local.x/t.shape.scale.x,local.z/t.shape.scale.z);
                if !hit.hit { continue; }
                let y: F32 = ak_world_relative(t.shape.position,p.rest.position,1024.0).y+
                    ak_geo_rotate(q,AkVec3(local.x,hit.p.y*t.shape.scale.y,local.z)).y;
                angle = ak_pc_min(angle,atan2(d,y+p.width*(1.0-0.42*cast<F32>(i)/12.0)-h));
                seen = true;
                break;
            }
        }
        if !seen { return 1.57079633; }
        return ak_math_clamp(angle,0.25,2.45);
    }

    fn ak_stem_bind(f: &mut AkFoliage, world_slots: &Buffer<AkEntitySlot>, entities: &Buffer<AkEntity>,
        lib: &AkMeshLibrary, eye: AkWorldPosition) -> Unit {
        let field: &AkGroundField = &lib.ground;
        f.eye = eye;
        if !field.active || !field.interactive {
            if f.active { f.active = false; f.grid = zero<AkStemGrid>(); resize(&mut f.traces,0); }
            return;
        }
        if f.active && f.generation == field.generation && f.owner == field.owner && f.x == field.x && f.z == field.z { return; }
        f.active = true; f.generation = field.generation; f.owner = field.owner;
        f.x = field.x; f.z = field.z; f.stump = field.stump; f.next_wind = 0.0;
        f.stats.builds = wrapping_add(f.stats.builds,U64(1));
        for i in 0..len(&f.falling) { f.scars[f.falling[i]].bound = 0; }
        let mut g: AkStemGrid = zero<AkStemGrid>();
        g.anchor = eye;
        let mut size: USize = 0;
        for row in 0..len(&field.tiles) { size = size+len(&field.tiles[row].responsive); }
        resize(&mut g.slots,128+size/3);
        resize(&mut g.tiles,len(&field.tiles));
        let mut offsets: Buffer<USize> = buffer<USize>(len(&lib.meshes));
        let mut widths: Buffer<F32> = buffer<F32>(len(&lib.meshes));
        let mut limits: Buffer<F32> = buffer<F32>(len(&lib.meshes));
        for row in 0..len(&field.tiles) {
            let t: &AkGroundTile = &field.tiles[row];
            if !t.motion.enabled { continue; }
            let mut slot: USize = t.static_owner;
            if slot == 0 { slot = field.owner; }
            let terrain: &AkTerrain = &entities[slot-1].terrain;
            let key: AkStemKey = AkStemKey(cast<U32>(slot),world_slots[slot-1].generation,terrain.seed,t.x,t.z,0,0,0);
            let reuse: Bool = row < len(&f.grid.tiles) && ak_stem_same(key,f.grid.tiles[row].key);
            g.tiles[row].config = t.motion; g.tiles[row].key = key;
            g.tiles[row].shape = t.shape; g.tiles[row].rotation = ak_transform_quat_from_euler(t.shape.rotation);
            let n: USize = (terrain.cells+1)*(terrain.cells+1);
            if t.shape.binding.mesh < len(&lib.meshes) && len(&lib.meshes[t.shape.binding.mesh].vertices) >= n {
                g.tiles[row].surface.cells = terrain.cells; g.tiles[row].surface.span = terrain.span;
                resize(&mut g.tiles[row].surface.heights,n);
                for i in 0..n { g.tiles[row].surface.heights[i] = lib.meshes[t.shape.binding.mesh].vertices[i].position.y; }
            }
            resize(&mut g.tiles[row].slots,len(&t.objects));
            resize(&mut g.tiles[row].obstacles,len(&t.trunks));
            g.reach = ak_pc_max(g.reach,t.motion.reach);
            for i in 0..len(&t.responsive) {
                let tag: AkGroundStem = t.responsive[i];
                let item: AkGroundItem = t.objects[tag.item];
                let mesh: USize = item.binding.mesh;
                let m: &AkMesh = &lib.meshes[mesh];
                let mut s: AkLivingStem = zero<AkLivingStem>();
                s.tile = row; s.tag = tag; s.rest = item; s.pose = item;
                if tag.item < len(&t.rotations) { s.base = t.rotations[tag.item]; }
                else { s.base = ak_transform_quat_from_euler(item.rotation); }
                s.axis = ak_geo_rotate(s.base,AkVec3(0.0,1.0,0.0));
                s.height = ak_math_clamp(abs(item.scale.y)*(m.bounds.maximum.y-m.bounds.minimum.y),0.05,512.0);
                let radius: F32 = ak_pc_max(abs(item.scale.x),abs(item.scale.z));
                s.width = ak_math_clamp(radius*(m.bounds.maximum.x-m.bounds.minimum.x)*0.28,0.045,1.1);
                s.phase = cast<F32>((tag.x ^ tag.z)%4096)*0.0015339808;
                let dx: F64 = cast<F64>(item.position.cell.x)*1024.0+item.position.x;
                let dz: F64 = cast<F64>(item.position.cell.z)*1024.0+item.position.z;
                let phase: F64 = (dx*cast<F64>(t.motion.axis.x)+dz*cast<F64>(t.motion.axis.z))/cast<F64>(t.motion.wavelength);
                s.wave = cast<F32>((phase-floor(phase))*6.283185307179586);
                s.compliance = 1.0;
                if tag.family == 1 { s.compliance = 0.78; }
                if tag.family == 3 { s.compliance = 0.43; }
                if tag.family == 5 { s.compliance = 0.84; }
                if tag.family == 7 {
                    if tag.trunk != 0 { g.tiles[row].obstacles[tag.trunk-1] = true; }
                    if offsets[mesh] == 0 {
                        offsets[mesh] = len(&g.segments)+1;
                        for k in 0..len(&m.canopy.capsules) {
                            let b: AkPlantCapsule = m.canopy.capsules[k];
                            if b.trunk { widths[mesh] = ak_pc_max(widths[mesh],b.radius); }
                            let a: F32 = sqrt(b.a.x*b.a.x+b.a.z*b.a.z);
                            let c: F32 = sqrt(b.b.x*b.b.x+b.b.z*b.b.z);
                            limits[mesh] = ak_pc_max(limits[mesh],ak_pc_max(a,c)+b.radius);
                            push(&mut g.segments,b);
                        }
                    }
                    s.first = offsets[mesh]-1; s.count = len(&m.canopy.capsules);
                    s.width = ak_pc_max(tag.radius,widths[mesh]*radius);
                    if s.width <= 0.001 { s.width = ak_math_clamp(s.height*0.021,0.035,2.0); }
                    s.width = ak_math_clamp(s.width,0.025,ak_pc_max(0.025,s.height*0.35));
                    s.compliance = ak_math_clamp(0.004*s.height/s.width,0.03,0.19);
                    g.crowns = ak_pc_max(g.crowns,limits[mesh]*radius+s.height*0.13);
                    g.timber = ak_pc_max(g.timber,s.width);
                    s.scar = ak_stem_find(&*f,ak_stem_key(&g.tiles[row],tag));
                }
                g.radius = ak_pc_max(g.radius,s.width);
                if reuse && tag.item < len(&f.grid.tiles[row].slots) {
                    let old: USize = f.grid.tiles[row].slots[tag.item];
                    if old != 0 {
                        let prev: &AkLivingStem = &f.grid.plants[old-1];
                        if prev.tag.x == tag.x && prev.tag.z == tag.z && prev.tag.source == tag.source {
                            s.spring = prev.spring;
                            if s.spring.active { push(&mut g.awake,len(&g.plants)); }
                        }
                    }
                }
                g.tiles[row].slots[tag.item] = len(&g.plants)+1;
                push(&mut g.plants,s);
                let at: USize = len(&g.plants)-1; ak_stem_link(&mut g,at);
            }
        }
        f.grid = move g;
        f.stats.cells = len(&f.grid.cells);
        if len(&f.scars) != 0 {
            for i in 0..len(&f.grid.plants) {
                if ak_stem_broken(&*f,i) {
                    ak_stem_log(f,i);
                    let at: USize = f.grid.plants[i].scar-1;
                    ak_stem_fall_pose(&mut f.grid.plants[i],f.scars[at]);
                }
            }
        }
    }

    fn ak_forest_pending(world: &AkWorld) -> Bool {
        for i in 0..len(&world.entities) {
            if world.slots[i].row == 0 || len(&world.entities[i].terrain.nodes) == 0 { continue; }
            if ak_forest_dynamics(&world.entities[i].terrain.nodes).enabled { return true; }
        }
        return false;
    }

    fn ak_forest_sync(world: &mut AkWorld, lib: &AkMeshLibrary, eye: AkWorldPosition) -> Unit {
        ak_stem_bind(&mut world.foliage,&world.slots,&world.entities,lib,eye);
    }

    fn ak_stem_pose(s: &mut AkLivingStem) -> Unit {
        let v: AkVec3 = ak_geo_add(s.wind,s.spring.tilt);
        let a2: F32 = ak_geo_length_squared(v);
        s.pose = s.rest;
        if a2 <= 0.00000001 { return; }
        let length: F32 = sqrt(a2);
        let mut angle: F32 = ak_pc_min(1.43,length);
        if s.tag.family == 7 { angle = ak_pc_min(0.115,length); }
        let h: F32 = sin(angle*0.5)/length;
        let tilt: AkQuat = AkQuat(v.z*h,0.0,-v.x*h,cos(angle*0.5));
        s.pose.rotation = ak_tree_euler(ak_geo_quat_multiply(tilt,s.base));
    }

    fn ak_stem_wake(g: &mut AkStemGrid, id: USize, contact: AkVec3, kick: AkVec3) -> Unit {
        let s: &mut AkStemSpring = &mut g.plants[id].spring;
        if !s.active { s.active = true; push(&mut g.awake,id); }
        if ak_geo_length_squared(contact) > ak_geo_length_squared(s.contact) { s.contact = contact; }
        s.velocity = ak_stem_limit(ak_geo_add(s.velocity,kick),38.0);
    }

    // Closed-form damped spring. Each contact supplies a target for this tick only.
    fn ak_stem_springs(f: &mut AkFoliage, dt: F32) -> Unit {
        let mut count: USize = 0;
        for i in 0..len(&f.grid.awake) {
            let id: USize = f.grid.awake[i];
            if ak_stem_broken(&*f,id) { continue; }
            let s: &mut AkLivingStem = &mut f.grid.plants[id];
            let mut k: AkStemSpring = s.spring;
            let mut omega: F32 = 6.0/f.grid.tiles[s.tile].config.recovery;
            if ak_geo_length_squared(k.contact) > 0.0 { omega = ak_pc_max(omega,36.0); }
            let x: AkVec3 = ak_geo_subtract(k.tilt,k.contact);
            let d: AkVec3 = ak_geo_add(k.velocity,ak_geo_scale(x,omega));
            let decay: F32 = exp(-omega*dt);
            k.tilt = ak_geo_add(k.contact,ak_geo_scale(ak_geo_add(x,ak_geo_scale(d,dt)),decay));
            k.velocity = ak_geo_scale(ak_geo_subtract(k.velocity,ak_geo_scale(d,omega*dt)),decay);
            k.contact = zero<AkVec3>();
            if ak_geo_length_squared(k.tilt) < 0.000001 && ak_geo_length_squared(k.velocity) < 0.00001 {
                k = zero<AkStemSpring>();
            } else { f.grid.awake[count] = id; count = count+1; }
            s.spring = k;
            ak_stem_pose(s);
        }
        resize(&mut f.grid.awake,count); f.stats.awake = count;
    }

    // Travelling gusts add a root rotation to the native per-vertex leaf motion.
    // Cull whole cells outside the work radius and restore each exiting cell once.
    fn ak_stem_wind(f: &mut AkFoliage, speed: F32) -> Unit {
        if f.seconds < f.next_wind { return; }
        f.next_wind = f.seconds+0.031;
        f.stats.wind = 0;
        let eye: AkVec3 = ak_world_relative(f.eye,f.grid.anchor,1024.0);
        let mut far: F32 = 0.0;
        let jitter: F64 = f.seconds*0.41;
        let offset: F32 = cast<F32>((jitter-floor(jitter))*6.283185307179586);
        for j in 0..len(&f.grid.tiles) {
            let r: AkForestDynamics = f.grid.tiles[j].config;
            if !r.enabled { continue; }
            far = ak_pc_max(far,r.range);
            let wave: F64 = f.seconds*cast<F64>(speed)/cast<F64>(r.wavelength);
            f.grid.tiles[j].wave = cast<F32>((wave-floor(wave))*6.283185307179586);
        }
        for i in 0..len(&f.grid.cells) {
            let cell: AkGustCell = f.grid.cells[i];
            let x: F32 = cast<F32>(cell.x)*8.0+4.0-eye.x;
            let z: F32 = cast<F32>(cell.z)*8.0+4.0-eye.z;
            let near: Bool = speed != 0.0 && x*x+z*z <= (far+6.0)*(far+6.0);
            if !near && !cell.windy { continue; }
            f.grid.cells[i].windy = near;
            let mut link: USize = cell.first;
            while link != 0 {
                let j: USize = link-1; link = f.grid.plants[j].next;
                if ak_stem_broken(&*f,j) { continue; }
                let s: &mut AkLivingStem = &mut f.grid.plants[j];
                let r: AkForestDynamics = f.grid.tiles[s.tile].config;
                let rel: AkVec3 = ak_world_relative(s.rest.position,f.eye,1024.0);
                let fade: F32 = ak_math_saturate(3.0-3.0*ak_geo_length_squared(rel)/(r.range*r.range));
                if !near || fade <= 0.0 || r.wind == 0.0 {
                    if ak_geo_length_squared(s.wind) > 0.0 { s.wind = zero<AkVec3>(); ak_stem_pose(s); }
                    continue;
                }
                let phase: F32 = s.wave-f.grid.tiles[s.tile].wave;
                let ripple: F32 = sin(phase*3.0+s.phase+offset);
                let gust: F32 = ak_pc_max(0.05,1.0+r.gust*(0.62*sin(phase)+0.23*ripple));
                let gain: F32 = ak_math_clamp(speed*r.wind*0.043*gust,-0.73,0.73)*fade*s.compliance;
                let cross: F32 = 0.19*cos(phase*2.0)+0.09*ripple;
                s.wind = AkVec3((r.axis.x-cross*r.axis.z)*gain,0.0,(r.axis.z+cross*r.axis.x)*gain);
                if !s.spring.active { ak_stem_pose(s); }
                f.stats.wind = f.stats.wind+1;
            }
        }
    }

    // Damage is sparse and persistent. A broken stem pivots about the cut, then
    // sleeps against the sampled ground plane. Unloaded stems keep integrating.
    fn ak_stem_damage(f: &mut AkFoliage, id: USize, energy: F32, direction: AkVec3) -> Bool {
        if energy <= 0.0 || !is_finite(energy) || ak_stem_broken(&*f,id) { return false; }
        let tile: USize = f.grid.plants[id].tile;
        let cfg: AkForestDynamics = f.grid.tiles[tile].config;
        if cfg.fracture <= 0.0 { return false; }
        let tag: AkGroundStem = f.grid.plants[id].tag;
        if tag.family != 7 { return false; }
        let width: F32 = f.grid.plants[id].width;
        let height: F32 = f.grid.plants[id].height;
        let area: F32 = ak_math_clamp(width/0.14,0.28,16.0);
        let toughness: F32 = cfg.fracture*area*area;
        let mut index: USize = f.grid.plants[id].scar;
        if index == 0 {
            let mut entry: AkStemScar = zero<AkStemScar>();
            entry.key = ak_stem_key(&f.grid.tiles[tile],tag);
            index = ak_stem_insert(f,entry);
            if index == 0 { return false; }
            f.grid.plants[id].scar = index;
        }
        let dir: AkVec3 = ak_stem_unit(direction,cfg.axis);
        let ratio: F32 = energy/toughness;
        let damage: F32 = ak_math_saturate(f.scars[index-1].damage+ratio);
        f.scars[index-1].damage = damage;
        if damage < 1.0 {
            ak_stem_wake(&mut f.grid,id,zero<AkVec3>(),ak_geo_scale(dir,ak_pc_min(1.5,ratio*4.0)));
            return false;
        }
        let angle: F32 = ak_stem_landing(&f.grid,id,dir);
        let length: F32 = ak_pc_max(0.05,height-ak_stump_height(&f.grid.plants[id]));
        let mass: F32 = ak_pc_max(0.5,0.55*3.14159265*width*width*length*ak_solid_profile(2).density);
        f.scars[index-1].direction = dir; f.scars[index-1].length = length;
        f.scars[index-1].stop = angle; f.scars[index-1].angle = 0.035;
        f.scars[index-1].speed = ak_math_clamp(sqrt(0.6*energy/(mass*length*length)),0.29,3.8);
        push(&mut f.falling,index-1);
        ak_stem_log(f,id);
        if len(&f.grid.cuts) < 256 { push(&mut f.grid.cuts,id); }
        ak_stem_fall_pose(&mut f.grid.plants[id],f.scars[index-1]);
        f.stats.breaks = wrapping_add(f.stats.breaks,U64(1));
        return true;
    }

    fn ak_stem_falls(f: &mut AkFoliage, gravity: F32, dt: F32) -> Unit {
        if len(&f.falling) == 0 { return; }
        let steps: USize = cast<USize>(ak_math_clamp(ceil(dt*120.0),1.0,64.0));
        let h: F32 = ak_pc_min(0.5,dt)/cast<F32>(steps);
        let mut count: USize = 0;
        for j in 0..len(&f.falling) {
            let slot: USize = f.falling[j];
            let s: &mut AkStemScar = &mut f.scars[slot];
            for i in 0..steps {
                s.speed = (s.speed+h*1.5*gravity*sin(s.angle)/s.length)/(1.0+h*0.19);
                s.angle = s.angle+h*s.speed;
                if s.angle >= s.stop {
                    s.angle = s.stop;
                    if s.speed < 0.68 { s.speed = 0.0; s.settled = true; break; }
                    s.speed = -ak_pc_min(0.63,s.speed*0.115);
                }
            }
            if s.bound != 0 { ak_stem_fall_pose(&mut f.grid.plants[s.bound-1],*s); }
            if !s.settled { f.falling[count] = slot; count = count+1; }
        }
        resize(&mut f.falling,count);
    }


    fn ak_stem_capsule(a: AkVec3, b: AkVec3, width: F32) -> AkPhysicsShape {
        return AkPhysicsShape(3,zero<AkPhysicsBox>(),a,b,width);
    }

    fn ak_timber_shape(s: &AkLivingStem, origin: AkWorldPosition, broken: Bool, branch: USize) -> AkPhysicsShape {
        let start: AkVec3 = ak_world_relative(s.rest.position,origin,1024.0);
        let mut h: F32 = s.height;
        let mut root: AkVec3 = start;
        if broken {
            let stub: F32 = ak_stump_height(s);
            if branch == 1 { return ak_stem_capsule(start,ak_geo_add(start,AkVec3(0.0,stub,0.0)),s.width); }
            h = h-stub; root.y = root.y+stub;
        }
        let a: AkVec3 = ak_geo_add(root,ak_geo_scale(s.axis,ak_pc_min(s.width,0.25*h)));
        let b: AkVec3 = ak_geo_add(root,ak_geo_scale(s.axis,h*0.94));
        return ak_stem_capsule(a,b,s.width);
    }

    fn ak_stem_branch(g: &AkStemGrid, id: USize, origin: AkWorldPosition, k: USize) -> AkPhysicsShape {
        let s: &AkLivingStem = &g.plants[id];
        let cap: AkPlantCapsule = g.segments[s.first+k];
        let d: AkVec3 = ak_world_relative(s.rest.position,origin,1024.0);
        let sc: AkVec3 = s.rest.scale;
        let a: AkVec3 = ak_geo_rotate(s.base,AkVec3(sc.x*cap.a.x,sc.y*cap.a.y,sc.z*cap.a.z));
        let b: AkVec3 = ak_geo_rotate(s.base,AkVec3(sc.x*cap.b.x,sc.y*cap.b.y,sc.z*cap.b.z));
        return ak_stem_capsule(ak_geo_add(d,a),ak_geo_add(d,b),cap.radius*ak_pc_max(abs(sc.x),ak_pc_max(abs(sc.y),abs(sc.z))));
    }

    fn ak_stem_character(f: &AkFoliage, center: AkVec3, half: F32, radius: F32,
        pos: &mut AkWorldPosition, velocity: &mut AkVec3) -> Unit {
        let origin: AkWorldPosition = *pos;
        let axis: AkVec3 = AkVec3(0.0,half,0.0);
        let mut p: AkVec3 = center;
        let mut q: AkStemScan = ak_stem_scan(&f.grid,origin,zero<AkVec3>(),radius+ak_geo_length(center)+f.grid.crowns+f.grid.timber,true);
        while true {
            let link: USize = ak_stem_next(&f.grid,&mut q);
            if link == 0 { break; }
            let id: USize = link-1;
            let s: &AkLivingStem = &f.grid.plants[id];
            let broken: Bool = ak_stem_broken(f,id);
            let d: AkVec3 = ak_geo_subtract(p,ak_world_relative(s.rest.position,origin,1024.0));
            let reach: F32 = s.height+half+radius+s.width;
            if ak_geo_length_squared(d) > reach*reach { continue; }
            let mut count: USize = s.count;
            if count == 0 { count = 1; }
            if broken { count = 2; }
            for k in 0..count {
                let mut shape: AkPhysicsShape = zero<AkPhysicsShape>();
                if s.count == 0 || broken { shape = ak_timber_shape(s,origin,broken,k); }
                else { shape = ak_stem_branch(&f.grid,id,origin,k); }
                let near: AkPhysicsClosest = ak_pc_segment_pair(shape.a,shape.b,ak_geo_subtract(p,axis),ak_geo_add(p,axis));
                let dir: AkVec3 = ak_geo_subtract(near.b,near.a);
                let depth: F32 = radius+shape.radius-ak_geo_length(dir);
                if depth <= 0.0 { continue; }
                let normal: AkVec3 = ak_geo_normalize(dir,ak_stem_unit(d,AkVec3(1.0,0.0,0.0)));
                p = ak_geo_add(p,ak_geo_scale(normal,depth));
                let speed: F32 = ak_geo_dot(normal,*velocity);
                if speed < 0.0 { *velocity = ak_geo_subtract(*velocity,ak_geo_scale(normal,speed)); }
            }
        }
        *pos = ak_world_add_offset(origin,ak_geo_subtract(p,center),1024.0);
    }

    // Only colliders that can move are sampled. A swept capsule against the actual
    // oriented vehicle hull catches thin plants between two simulation ticks.
    fn ak_stem_contacts(f: &mut AkFoliage, w: &mut AkPhysicsWorld, dt: F32) -> Unit {
        resize(&mut f.traces,len(&w.colliders));
        for i in 0..len(&w.colliders) {
            let c: AkPhysicsCollider = w.colliders[i];
            let b: AkPhysicsBody = w.bodies[c.body];
            let prev: AkStemTrace = f.traces[i];
            if b.kind == 0 || !ak_physics_enabled(b) || (c.flags & U32(7)) != U32(1) {
                f.traces[i].valid = false; continue;
            }
            let mut start: AkWorldPosition = b.position;
            if prev.valid && prev.body == c.body && prev.index == b.entity.index && prev.generation == b.entity.generation {
                start = prev.p;
            } else if !b.sleeping { start = ak_world_add_offset(b.position,ak_geo_scale(b.velocity,-dt),1024.0); }
            let mut travel: AkVec3 = ak_world_relative(b.position,start,1024.0);
            let mut speed: F32 = ak_geo_length(travel);
            if speed > 96.0 { start = b.position; travel = zero<AkVec3>(); speed = 0.0; }
            let shape: AkPhysicsShape = ak_physics_shape(b,c,zero<AkVec3>());
            let mut radius: F32 = ak_geo_length(c.extent);
            if ak_pc_round(shape) { radius = c.radius+c.half_height; }
            radius = radius+ak_geo_length(c.center);
            let mut q: AkStemScan = ak_stem_scan(&f.grid,start,travel,radius+f.grid.reach+f.grid.radius,false);
            let mut stop: F32 = 1.0;
            let mut normal: AkVec3 = zero<AkVec3>();
            let mut depth: F32 = 0.0;
            while true {
                let link: USize = ak_stem_next(&f.grid,&mut q);
                if link == 0 { break; }
                let id: USize = link-1;
                let wood: Bool = f.grid.plants[id].tag.family == 7;
                if wood && (b.driven || b.sleeping || ak_stem_broken(&*f,id)) { continue; }
                let cfg: AkForestDynamics = f.grid.tiles[f.grid.plants[id].tile].config;
                let root: AkVec3 = ak_world_relative(f.grid.plants[id].rest.position,start,1024.0);
                let closest: AkVec3 = ak_pc_segment_point(root,zero<AkVec3>(),travel);
                let gap: AkVec3 = ak_geo_subtract(root,closest);
                let pad: F32 = radius+f.grid.plants[id].width+cfg.reach;
                if gap.y > pad || gap.y < -f.grid.plants[id].height-pad || gap.x*gap.x+gap.z*gap.z > pad*pad { continue; }
                f.stats.tests = wrapping_add(f.stats.tests,U64(1));
                let mut stalk: AkPhysicsShape = ak_stem_capsule(root,ak_geo_add(root,AkVec3(0.0,f.grid.plants[id].height,0.0)),f.grid.plants[id].width+cfg.reach);
                if wood { stalk = ak_timber_shape(&f.grid.plants[id],start,false,0); }
                let hit: AkPhysicsCapsuleHit = ak_pc_cast_capsule(stalk,shape,ak_geo_scale(travel,-1.0),stop);
                if !hit.hit { continue; }
                let dir: AkVec3 = ak_stem_unit(travel,ak_stem_unit(gap,cfg.axis));
                f.stats.touches = wrapping_add(f.stats.touches,U64(1));
                if !wood {
                    let away: AkVec3 = ak_stem_unit(gap,dir);
                    let strength: F32 = ak_math_saturate(1.0-sqrt(gap.x*gap.x+gap.z*gap.z)/ak_pc_max(0.01,pad));
                    let rate: F32 = ak_math_saturate(speed/ak_pc_max(0.001,dt*4.0));
                    let bend: AkVec3 = ak_stem_unit(ak_geo_add(away,ak_geo_scale(dir,rate*1.25)),dir);
                    let target: F32 = ak_pc_min(1.44,(0.28+strength*1.3+rate*0.32)*f.grid.plants[id].compliance);
                    ak_stem_wake(&mut f.grid,id,ak_geo_scale(bend,target),ak_geo_scale(bend,rate*target*2.7));
                } else {
                    let v: F32 = ak_pc_max(0.0,ak_geo_dot(b.velocity,hit.normal));
                    let energy: F32 = 0.5*b.mass*v*v*cfg.coupling;
                    if ak_stem_damage(f,id,energy,dir) {
                        if b.kind == 2 { w.bodies[c.body].velocity = ak_geo_scale(w.bodies[c.body].velocity,sqrt(1.0-cfg.coupling)); }
                    } else if b.kind == 2 && hit.time <= stop {
                        stop = hit.time; normal = hit.normal; depth = ak_pc_max(0.0,-hit.separation);
                    }
                }
            }
            if b.kind == 2 && !b.sleeping {
                // Small clearings use the compact list. Switch to local timber
                // bins once the number of felled trees is no longer small.
                let many: Bool = len(&f.grid.logs) > 24;
                let mut logs: AkStemScan = zero<AkStemScan>();
                if many { logs = ak_stem_scan(&f.grid,start,travel,radius+f.grid.crowns+f.grid.timber,true); }
                let mut k: USize = 0;
                while k < len(&f.grid.logs) {
                    let mut at: USize = 0;
                    if many {
                        let found: USize = ak_stem_next(&f.grid,&mut logs);
                        if found == 0 { break; }
                        at = found-1;
                        if !ak_stem_broken(&*f,at) { continue; }
                    } else { at = f.grid.logs[k]; }
                    k = k+1;
                    let stem: &AkLivingStem = &f.grid.plants[at];
                    let d: F32 = radius+stem.height+speed+stem.width;
                    if ak_geo_length_squared(ak_world_relative(stem.rest.position,start,1024.0)) > d*d { continue; }
                    for j in 0..2 {
                        if j == 0 && f.scars[stem.scar-1].angle < 0.18 { continue; }
                        let trunk: AkPhysicsShape = ak_timber_shape(stem,start,true,j);
                        let hit: AkPhysicsCapsuleHit = ak_pc_cast_capsule(trunk,shape,ak_geo_scale(travel,-1.0),stop);
                        if hit.hit && hit.time <= stop {
                            stop = hit.time; normal = hit.normal; depth = ak_pc_max(0.0,-hit.separation);
                        }
                    }
                }
                if ak_geo_length_squared(normal) > 0.0 {
                    let v: F32 = ak_pc_max(0.0,ak_geo_dot(w.bodies[c.body].velocity,normal));
                    w.bodies[c.body].velocity = ak_geo_subtract(w.bodies[c.body].velocity,ak_geo_scale(normal,v*(1.0+b.restitution)));
                    let push_: AkVec3 = ak_geo_scale(normal,ak_pc_min(depth+0.001,0.34));
                    w.bodies[c.body].position = ak_world_add_offset(start,ak_geo_subtract(ak_geo_scale(travel,stop),push_),1024.0);
                }
            }
            f.traces[i] = AkStemTrace(c.body,b.entity.index,b.entity.generation,w.bodies[c.body].position,true);
        }
    }

    fn ak_forest_tick(world: &mut AkWorld, w: &mut AkPhysicsWorld, seconds: F64) -> Unit {
        if !world.foliage.active { return; }
        let dt: F32 = cast<F32>(seconds);
        world.foliage.seconds = world.foliage.seconds+seconds;
        ak_stem_contacts(&mut world.foliage,w,dt);
        ak_stem_falls(&mut world.foliage,ak_math_clamp(-w.config.gravity.y,0.0,1000.0),dt);
        ak_stem_springs(&mut world.foliage,dt);
        // New scenes have no Sky component. Use its standard breeze until
        // an authored weather system takes over, including explicit calm.
        let mut wind: F32 = world.weather.wind;
        if !world.weather.enabled { wind = ak_weather_default().wind; }
        ak_stem_wind(&mut world.foliage,wind);
    }

}
