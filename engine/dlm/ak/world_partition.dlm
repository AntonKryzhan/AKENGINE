module ak.world_partition
import ak.ecs

native {
    record AkPartitionConfig repr(C) {
        size: F64; active: U32; preload: U32; unload: U32; activate_limit: U32; evict_limit: U32;
    }
    record AkPartitionId repr(C) { x: I64; z: I64; lod: U32; }
    record AkPartitionMember repr(C) { cell: USize; row: USize; }
    record AkStreamOrigin repr(C) {
        center: AkPartitionId; active: U32; preload: U32; retain: U32; rank: U32;
    }
    record AkPartitionCell repr(C) {
        id: AkPartitionId; next: USize; members: Buffer<AkEntityId>;
        listed: Bool; active: Bool; ready: Bool; evicting: Bool;
        priority: U32; distance: U64; radius: U64; touched: U64;
        rank: U32; claims: U32; held: Bool;
    }
    record AkPartitionStats repr(C) {
        populated: USize; active: USize; resident: USize; queued: USize; evicting: USize;
        activated: U32; evicted: U32; limited: Bool;
        shared: USize; retained: USize; origins: USize;
    }
    record AkWorldPartition repr(C) {
        config: AkPartitionConfig; center: AkPartitionId;
        origins: Buffer<AkStreamOrigin>; scratch: Buffer<USize>;
        cells: Buffer<AkPartitionCell>; buckets: Buffer<USize>; members: Buffer<AkPartitionMember>;
        live: Buffer<USize>; free_head: USize; dirty: Bool; stats: AkPartitionStats;
    }

    fn ak_partition_default() -> AkPartitionConfig { return AkPartitionConfig(1024.0,1,2,4,8,8); }

    fn ak_partition_create(config: AkPartitionConfig) -> AkWorldPartition {
        let mut grid: AkWorldPartition = zero<AkWorldPartition>();
        grid.config = config;
        if !ak_world_valid_size(config.size) { grid.config.size = 1024.0; }
        if config.preload < config.active { grid.config.preload = config.active; }
        if config.unload < grid.config.preload { grid.config.unload = grid.config.preload; }
        if config.activate_limit == 0 { grid.config.activate_limit = 1; }
        if config.evict_limit == 0 { grid.config.evict_limit = 1; }
        grid.dirty = true;
        return move grid;
    }

    fn ak_partition_id(position: AkWorldPosition, size: F64) -> AkPartitionId {
        let p: AkWorldPosition = ak_world_normalize(position,size);
        return AkPartitionId(p.cell.x,p.cell.z,0);
    }

    fn ak_partition_same(a: AkPartitionId, b: AkPartitionId) -> Bool {
        return a.x == b.x && a.z == b.z && a.lod == b.lod;
    }

    fn ak_partition_span(a: I64, b: I64) -> U64 {
        if a < b { return ak_world_cell_span(a,b); }
        return ak_world_cell_span(b,a);
    }

    fn ak_partition_key(value: I64) -> U64 {
        if value < 0 { return cast<U64>(-(value+I64(1)))*U64(2)+1; }
        return cast<U64>(value)*U64(2);
    }

    fn ak_partition_bucket(id: AkPartitionId, count: USize) -> USize {
        let x: U64 = wrapping_mul(ak_partition_key(id.x),U64(0x9e3779b97f4a7c15));
        let z: U64 = wrapping_mul(ak_partition_key(id.z),U64(0xbf58476d1ce4e5b9));
        let key: U64 = x ^ z ^ cast<U64>(id.lod);
        return cast<USize>((key ^ (key >> 32)) & cast<U64>(count-1));
    }

    fn ak_partition_find(grid: &AkWorldPartition, id: AkPartitionId) -> USize {
        if len(&grid.buckets) == 0 { return 0; }
        let mut cursor: USize = grid.buckets[ak_partition_bucket(id,len(&grid.buckets))];
        while cursor != 0 {
            if ak_partition_same(grid.cells[cursor-1].id,id) { return cursor; }
            cursor = grid.cells[cursor-1].next;
        }
        return 0;
    }

    fn ak_partition_ensure(grid: &mut AkWorldPartition, id: AkPartitionId) -> USize {
        let found: USize = ak_partition_find(&*grid,id);
        if found != 0 { return found; }
        if grid.stats.populated >= len(&grid.buckets) {
            let mut size: USize = len(&grid.buckets)*2;
            if size < 16 { size = 16; }
            grid.buckets = buffer<USize>(size);
            for i in 0..len(&grid.cells) {
                if len(&grid.cells[i].members) == 0 { continue; }
                let bucket: USize = ak_partition_bucket(grid.cells[i].id,size);
                grid.cells[i].next = grid.buckets[bucket];
                grid.buckets[bucket] = i+1;
            }
        }
        let mut index: USize = grid.free_head;
        if index != 0 { grid.free_head = grid.cells[index-1].next; }
        else {
            push(&mut grid.cells,zero<AkPartitionCell>());
            index = len(&grid.cells);
        }
        let bucket: USize = ak_partition_bucket(id,len(&grid.buckets));
        grid.cells[index-1].id = id;
        grid.cells[index-1].next = grid.buckets[bucket];
        grid.buckets[bucket] = index;
        grid.stats.populated = grid.stats.populated+1;
        return index;
    }

    fn ak_partition_detach(grid: &mut AkWorldPartition, slot: USize) -> Unit {
        let link: AkPartitionMember = grid.members[slot];
        if link.cell == 0 { return; }
        grid.dirty = true;
        grid.members[slot] = zero<AkPartitionMember>();
        let at: USize = link.cell-1;
        let last: USize = len(&grid.cells[at].members)-1;
        if last != link.row {
            let next: AkEntityId = grid.cells[at].members[last];
            grid.cells[at].members[link.row] = next;
            grid.members[cast<USize>(next.index)-1].row = link.row;
        }
        resize(&mut grid.cells[at].members,last);
        if last != 0 { return; }
        let bucket: USize = ak_partition_bucket(grid.cells[at].id,len(&grid.buckets));
        let mut cursor: USize = grid.buckets[bucket];
        if cursor == link.cell { grid.buckets[bucket] = grid.cells[at].next; }
        else {
            while grid.cells[cursor-1].next != link.cell { cursor = grid.cells[cursor-1].next; }
            grid.cells[cursor-1].next = grid.cells[at].next;
        }
        if grid.cells[at].listed {
            let end: USize = len(&grid.live)-1;
            for i in 0..len(&grid.live) {
                if grid.live[i] == at {
                    grid.live[i] = grid.live[end];
                    break;
                }
            }
            resize(&mut grid.live,end);
        }
        grid.cells[at] = zero<AkPartitionCell>();
        grid.cells[at].next = grid.free_head;
        grid.free_head = link.cell;
        grid.stats.populated = grid.stats.populated-1;
    }

    fn ak_partition_track(grid: &mut AkWorldPartition, world: &AkWorld, id: AkEntityId) -> Unit {
        if ak_ecs_row(world,id) == 0 { return; }
        let slot: USize = cast<USize>(id.index)-1;
        if slot >= len(&grid.members) { resize(&mut grid.members,slot+1); }
        let entity: &AkEntity = &world.entities[slot];
        if (entity.components & U32(17)) != U32(17) {
            ak_partition_detach(grid,slot);
            return;
        }
        let center: AkPartitionId = ak_partition_id(ak_ecs_position(entity),grid.config.size);
        let link: AkPartitionMember = grid.members[slot];
        if link.cell != 0 && ak_partition_same(grid.cells[link.cell-1].id,center) &&
            grid.cells[link.cell-1].members[link.row].generation == id.generation { return; }
        ak_partition_detach(grid,slot);
        let index: USize = ak_partition_ensure(grid,center);
        grid.members[slot] = AkPartitionMember(index,len(&grid.cells[index-1].members));
        push(&mut grid.cells[index-1].members,id);
        grid.dirty = true;
    }

    fn ak_partition_sync(grid: &mut AkWorldPartition, world: &AkWorld) -> Unit {
        let count: USize = len(&grid.members);
        for slot in 0..count {
            if grid.members[slot].cell != 0 && (slot >= len(&world.slots) || world.slots[slot].row == 0) {
                ak_partition_detach(grid,slot);
            }
        }
        if len(&world.entities) != count { resize(&mut grid.members,len(&world.entities)); }
        for row in 0..len(&world.order) { ak_partition_track(grid,world,ak_ecs_id_at(world,row)); }
        grid.dirty = true;
    }

    fn ak_partition_include(grid: &mut AkWorldPartition, at: USize) -> Unit {
        if !grid.cells[at].listed {
            grid.cells[at].listed = true;
            push(&mut grid.live,at);
        }
    }

    // Only the compact source list is polled on stationary frames. A source
    // crossing a cell or changing its policy invalidates the combined window.
    fn ak_partition_sources(grid: &mut AkWorldPartition, world: &AkWorld) -> Unit {
        let mut count: USize = 0;
        for i in 0..len(&world.regions) {
            let e: &AkEntity = &world.entities[cast<USize>(world.regions[i])-1];
            let r: AkRegionSource = e.region;
            if (r.mode & U32(9)) != 1 || !ak_life_active(e) { continue; }
            let center: AkPartitionId = ak_partition_id(ak_ecs_position(e),grid.config.size);
            let origin: AkStreamOrigin = AkStreamOrigin(center,r.active,r.preload,r.retain,r.priority);
            if count == len(&grid.origins) {
                push(&mut grid.origins,origin);
                grid.dirty = true;
            } else {
                let old: AkStreamOrigin = grid.origins[count];
                if !ak_partition_same(center,old.center) || old.active != r.active || old.preload != r.preload ||
                    old.retain != r.retain || old.rank != r.priority {
                    grid.origins[count] = origin;
                    grid.dirty = true;
                }
            }
            count = count+1;
        }
        if count != len(&grid.origins) { resize(&mut grid.origins,count); grid.dirty = true; }
        grid.stats.origins = count;
    }

    fn ak_partition_nearby(grid: &mut AkWorldPartition) -> Unit {
        let center: AkPartitionId = grid.center;
        let radius: I64 = cast<I64>(grid.config.preload);
        ak_partition_collect(grid,center,radius);
    }

    fn ak_partition_collect(grid: &mut AkWorldPartition, center: AkPartitionId, radius: I64) -> Unit {
        let width: U64 = cast<U64>(radius)*2+1;
        if saturating_mul(width,width) > cast<U64>(len(&grid.cells)) {
            let count: USize = len(&grid.cells);
            for i in 0..count {
                let id: AkPartitionId = grid.cells[i].id;
                if len(&grid.cells[i].members) != 0 && id.lod == center.lod &&
                    ak_partition_span(id.x,center.x) <= cast<U64>(radius) &&
                    ak_partition_span(id.z,center.z) <= cast<U64>(radius) { ak_partition_include(grid,i); }
            }
            return;
        }
        let mut dz: I64 = -radius;
        while dz <= radius {
            let z: I64 = saturating_add(center.z,dz);
            let mut dx: I64 = -radius;
            while dx <= radius {
                let x: I64 = saturating_add(center.x,dx);
                let found: USize = ak_partition_find(&*grid,AkPartitionId(x,z,center.lod));
                if found != 0 { ak_partition_include(grid,found-1); }
                dx = dx+1;
            }
            dz = dz+1;
        }
    }

    fn ak_partition_before(a: &AkPartitionCell, b: &AkPartitionCell) -> Bool {
        if a.held != b.held { return a.held; }
        if a.priority != b.priority { return a.priority > b.priority; }
        if a.rank != b.rank { return a.rank > b.rank; }
        if a.priority == 0 && a.radius != b.radius { return a.radius < b.radius; }
        if a.distance != b.distance { return a.distance < b.distance; }
        if a.id.z != b.id.z { return a.id.z < b.id.z; }
        return a.id.x < b.id.x;
    }

    // Keep insertion sort for a small camera window. Merge only indices,
    // with retained scratch storage, when many distant windows are active.
    fn ak_partition_sort(grid: &mut AkWorldPartition) -> Unit {
        let count: USize = len(&grid.live);
        if count < 2 { return; }
        if count <= 48 {
            for i in 1..count {
                let at: USize = grid.live[i];
                let mut pos: USize = i;
                while pos != 0 && ak_partition_before(&grid.cells[at],&grid.cells[grid.live[pos-1]]) {
                    grid.live[pos] = grid.live[pos-1]; pos = pos-1;
                }
                grid.live[pos] = at;
            }
            return;
        }
        if len(&grid.scratch) < count { resize(&mut grid.scratch,count); }
        let mut width: USize = 1;
        while width < count {
            let mut start: USize = 0;
            while start+width < count {
                let mid: USize = start+width;
                let mut end: USize = mid+width;
                if end > count { end = count; }
                if ak_partition_before(&grid.cells[grid.live[mid]],&grid.cells[grid.live[mid-1]]) {
                    let mut a: USize = start; let mut b: USize = mid;
                    for k in start..end {
                        if b == end || (a != mid && ak_partition_before(&grid.cells[grid.live[a]],&grid.cells[grid.live[b]])) {
                            grid.scratch[k] = grid.live[a]; a = a+1;
                        } else { grid.scratch[k] = grid.live[b]; b = b+1; }
                    }
                    for k in start..end { grid.live[k] = grid.scratch[k]; }
                }
                start = end;
            }
            width = width*2;
        }
    }

    // Highest demand wins across overlapping windows. Retention is a union,
    // independent of priority, so a departing source cannot evict a neighbour.
    fn ak_partition_claim(cell: &mut AkPartitionCell, origin: AkStreamOrigin, first: Bool) -> Unit {
        let dx: U64 = ak_partition_span(cell.id.x,origin.center.x);
        let dz: U64 = ak_partition_span(cell.id.z,origin.center.z);
        let mut radius: U64 = dx;
        if dz > radius { radius = dz; }
        let distance: U64 = saturating_add(dx,dz);
        if first {
            cell.radius = radius; cell.distance = distance;
            cell.priority = 0; cell.rank = 0; cell.claims = 0; cell.held = false;
        } else if radius < cell.radius || (radius == cell.radius && cell.priority == 0 && distance < cell.distance) {
            cell.radius = radius;
            if cell.priority == 0 { cell.distance = distance; }
        }
        if radius > cast<U64>(origin.retain) { return; }
        cell.held = true;
        if radius > cast<U64>(origin.preload) { return; }
        cell.claims = cell.claims+1;
        let mut level: U32 = 1;
        if radius == 0 { level = 3; }
        else if radius <= cast<U64>(origin.active) { level = 2; }
        if level > cell.priority || (level == cell.priority && (origin.rank > cell.rank ||
            (origin.rank == cell.rank && distance < cell.distance))) {
            cell.priority = level; cell.rank = origin.rank; cell.distance = distance;
        }
    }

    fn ak_partition_summary(grid: &mut AkWorldPartition) -> Unit {
        grid.stats.active = 0;
        grid.stats.resident = 0;
        grid.stats.queued = 0;
        grid.stats.evicting = 0;
        grid.stats.shared = 0; grid.stats.retained = 0;
        for i in 0..len(&grid.live) {
            let cell: &AkPartitionCell = &grid.cells[grid.live[i]];
            if cell.claims > 1 { grid.stats.shared = grid.stats.shared+1; }
            if cell.held && cell.claims == 0 { grid.stats.retained = grid.stats.retained+1; }
            if cell.evicting { grid.stats.evicting = grid.stats.evicting+1; }
            else if !cell.ready || (!cell.active && cell.priority >= 2) {
                grid.stats.queued = grid.stats.queued+1;
            } else if cell.active { grid.stats.active = grid.stats.active+1; }
            else { grid.stats.resident = grid.stats.resident+1; }
        }
    }

    fn ak_partition_update(grid: &mut AkWorldPartition, camera: AkWorldPosition, frame: U64) -> Bool {
        let center: AkPartitionId = ak_partition_id(camera,grid.config.size);
        grid.stats.activated = 0;
        grid.stats.evicted = 0;
        if !grid.dirty && !grid.stats.limited && ak_partition_same(center,grid.center) { return false; }
        grid.dirty = false;
        grid.stats.limited = false;
        grid.center = center;
        let primary: AkStreamOrigin = AkStreamOrigin(center,grid.config.active,grid.config.preload,grid.config.unload,256);
        ak_partition_nearby(grid);
        let origins: USize = len(&grid.origins);
        for i in 0..origins {
            let origin: AkStreamOrigin = grid.origins[i];
            ak_partition_collect(grid,origin.center,cast<I64>(origin.preload));
        }
        for i in 0..len(&grid.live) {
            let at: USize = grid.live[i];
            ak_partition_claim(&mut grid.cells[at],primary,true);
            for j in 0..origins { ak_partition_claim(&mut grid.cells[at],grid.origins[j],false); }
            if grid.cells[at].priority != 0 { grid.cells[at].touched = frame; }
        }
        ak_partition_sort(grid);
        let mut keep: USize = len(&grid.live);
        while keep != 0 && !grid.cells[grid.live[keep-1]].held &&
            grid.stats.evicted < grid.config.evict_limit {
            keep = keep-1;
            let at: USize = grid.live[keep];
            grid.cells[at].listed = false;
            grid.cells[at].active = false;
            grid.cells[at].ready = false;
            grid.cells[at].evicting = false;
            grid.stats.evicted = grid.stats.evicted+1;
        }
        resize(&mut grid.live,keep);
        for i in 0..keep {
            let at: USize = grid.live[i];
            grid.cells[at].evicting = !grid.cells[at].held;
            if grid.cells[at].evicting { grid.stats.limited = true; }
            if grid.cells[at].priority < 2 { grid.cells[at].active = false; }
            else if !grid.cells[at].active {
                if grid.stats.activated < grid.config.activate_limit {
                    grid.cells[at].active = true;
                    grid.stats.activated = grid.stats.activated+1;
                } else { grid.stats.limited = true; }
            }
        }
        ak_partition_summary(grid);
        return true;
    }
}
