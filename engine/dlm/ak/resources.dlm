module ak.resources
import ak.memory
import ak.asset_path

native {
    record AkResourceHandle repr(C) { index: U32; generation: U32; }
    record AkResourceDesc repr(C) { kind: U32; guid: AkAssetGuid; name: Buffer<U8>; size: U64; }
    record AkResourceSlot repr(C) {
        generation: U32; next_free: U32; resident: Bool; pending: Bool; deferred_index: U32;
        desc: AkResourceDesc; allocation: AkAllocation;
        created: U64; requested: U64; release_after: U64;
    }
    record AkResourceStats repr(C) {
        live: U32; resident: U32; pending: U32; free_count: U32;
        created: U64; released: U64; bytes: U64; peak: U64; pending_bytes: U64;
    }
    record AkResourceManager repr(C) {
        memory: AkMemory; slots: Buffer<AkResourceSlot>; deferred: Buffer<AkResourceHandle>;
        free_head: U32; lag: U64; stats: AkResourceStats;
    }

    fn ak_resources_create(lag: U64) -> AkResourceManager {
        let mut manager: AkResourceManager = zero<AkResourceManager>();
        manager.lag = lag;
        return move manager;
    }

    fn ak_resource_resident(manager: &AkResourceManager, id: AkResourceHandle) -> Bool {
        if id.index == 0 || cast<USize>(id.index) > len(&manager.slots) { return false; }
        let entry: &AkResourceSlot = &manager.slots[cast<USize>(id.index)-1];
        return entry.resident && entry.generation == id.generation;
    }

    fn ak_resource_alive(manager: &AkResourceManager, id: AkResourceHandle) -> Bool {
        return ak_resource_resident(manager,id) && !manager.slots[cast<USize>(id.index)-1].pending;
    }

    fn ak_resource_create(manager: &mut AkResourceManager, desc: AkResourceDesc, frame: U64,
        allocate: Bool) -> AkResourceHandle {
        let mut index: U32 = manager.free_head;
        let size: U64 = desc.size;
        if (index == 0 && len(&manager.slots) >= 4294967295) ||
            size > wrapping_sub(U64(0),U64(1))-manager.stats.bytes { return zero<AkResourceHandle>(); }
        let mut allocation: AkAllocation = zero<AkAllocation>();
        if allocate && size != 0 {
            if size > cast<U64>(wrapping_sub(USize(0),USize(1))) { return zero<AkResourceHandle>(); }
            allocation = ak_memory_alloc(&mut manager.memory,cast<USize>(size),64,2);
            if allocation.index == 0 { return zero<AkResourceHandle>(); }
        }
        let mut slot: AkResourceSlot = zero<AkResourceSlot>();
        slot.generation = 1;
        slot.allocation = allocation;
        slot.desc = move desc;
        slot.resident = true;
        slot.created = frame;
        if index == 0 {
            push(&mut manager.slots,move slot);
            index = cast<U32>(len(&manager.slots));
        } else {
            let at: USize = cast<USize>(index)-1;
            manager.free_head = manager.slots[at].next_free;
            manager.stats.free_count = manager.stats.free_count-1;
            slot.generation = manager.slots[at].generation;
            manager.slots[at] = move slot;
        }
        manager.stats.created = saturating_add(manager.stats.created,U64(1));
        manager.stats.live = manager.stats.live+1;
        manager.stats.resident = manager.stats.resident+1;
        manager.stats.bytes = manager.stats.bytes+size;
        if manager.stats.bytes > manager.stats.peak { manager.stats.peak = manager.stats.bytes; }
        return AkResourceHandle(index,manager.slots[cast<USize>(index)-1].generation);
    }

    fn ak_resource_set_size(manager: &mut AkResourceManager, id: AkResourceHandle, size: U64) -> Bool {
        if !ak_resource_alive(&*manager,id) { return false; }
        let slot: &mut AkResourceSlot = &mut manager.slots[cast<USize>(id.index)-1];
        let other: U64 = manager.stats.bytes-slot.desc.size;
        if size > wrapping_sub(U64(0),U64(1))-other { return false; }
        slot.desc.size = size;
        manager.stats.bytes = other+size;
        if manager.stats.bytes > manager.stats.peak { manager.stats.peak = manager.stats.bytes; }
        return true;
    }

    fn ak_resource_commit_decoded(manager: &mut AkResourceManager, id: AkResourceHandle, size: U64) -> Bool {
        if !ak_resource_set_size(manager,id,size) { return false; }
        let slot: &mut AkResourceSlot = &mut manager.slots[cast<USize>(id.index)-1];
        if slot.allocation.index != 0 {
            if !ak_memory_free(&mut manager.memory,slot.allocation) { return false; }
            slot.allocation = zero<AkAllocation>();
        }
        return true;
    }

    fn ak_resource_destroy(manager: &mut AkResourceManager, id: AkResourceHandle, frame: U64) -> Bool {
        if !ak_resource_alive(&*manager,id) { return false; }
        let slot: &mut AkResourceSlot = &mut manager.slots[cast<USize>(id.index)-1];
        slot.pending = true;
        slot.requested = frame;
        slot.release_after = saturating_add(frame,manager.lag);
        manager.stats.live = manager.stats.live-1;
        manager.stats.pending = manager.stats.pending+1;
        manager.stats.pending_bytes = manager.stats.pending_bytes+slot.desc.size;
        push(&mut manager.deferred,id);
        slot.deferred_index = cast<U32>(len(&manager.deferred));
        return true;
    }

    // A pending generation owns exactly one queue entry. Cancel it in O(1)
    // even when the same asset repeatedly crosses a streaming boundary.
    fn ak_resource_unqueue(manager: &mut AkResourceManager, at: USize) -> Unit {
        let position: U32 = manager.slots[at].deferred_index;
        if position == 0 { return; }
        let last: USize = len(&manager.deferred)-1;
        if cast<USize>(position)-1 != last {
            let tail: AkResourceHandle = manager.deferred[last];
            manager.deferred[cast<USize>(position)-1] = tail;
            manager.slots[cast<USize>(tail.index)-1].deferred_index = position;
        }
        resize(&mut manager.deferred,last);
        manager.slots[at].deferred_index = 0;
    }

    fn ak_resource_retain(manager: &mut AkResourceManager, id: AkResourceHandle) -> Bool {
        if !ak_resource_resident(&*manager,id) { return false; }
        let at: USize = cast<USize>(id.index)-1;
        if manager.slots[at].pending {
            ak_resource_unqueue(manager,at);
            let slot: &mut AkResourceSlot = &mut manager.slots[at];
            slot.pending = false;
            slot.requested = 0;
            slot.release_after = 0;
            manager.stats.live = manager.stats.live+1;
            manager.stats.pending = manager.stats.pending-1;
            manager.stats.pending_bytes = manager.stats.pending_bytes-slot.desc.size;
        }
        return true;
    }

    fn ak_resource_release(manager: &mut AkResourceManager, id: AkResourceHandle) -> Bool {
        if !ak_resource_resident(&*manager,id) { return false; }
        let at: USize = cast<USize>(id.index)-1;
        let size: U64 = manager.slots[at].desc.size;
        let allocation: AkAllocation = manager.slots[at].allocation;
        if allocation.index != 0 { ak_memory_free(&mut manager.memory,allocation); }
        if manager.slots[at].pending {
            ak_resource_unqueue(manager,at);
            manager.stats.pending = manager.stats.pending-1;
            manager.stats.pending_bytes = manager.stats.pending_bytes-size;
        } else { manager.stats.live = manager.stats.live-1; }
        manager.stats.resident = manager.stats.resident-1;
        manager.stats.bytes = manager.stats.bytes-size;
        manager.stats.released = saturating_add(manager.stats.released,U64(1));
        manager.slots[at] = zero<AkResourceSlot>();
        let mut generation: U32 = wrapping_add(id.generation,U32(1));
        if generation == 0 { generation = 1; }
        manager.slots[at].generation = generation;
        manager.slots[at].next_free = manager.free_head;
        manager.free_head = id.index;
        manager.stats.free_count = manager.stats.free_count+1;
        return true;
    }

    fn ak_resource_collect(manager: &mut AkResourceManager, frame: U64) -> U32 {
        let mut released: U32 = 0;
        let mut keep: USize = 0;
        for i in 0..len(&manager.deferred) {
            let id: AkResourceHandle = manager.deferred[i];
            if !ak_resource_resident(&*manager,id) { continue; }
            let at: USize = cast<USize>(id.index)-1;
            if !manager.slots[at].pending { continue; }
            if manager.slots[at].release_after <= frame {
                // This pass compacts the queue itself.
                manager.slots[at].deferred_index = 0;
                if ak_resource_release(manager,id) { released = released+1; }
            } else {
                manager.deferred[keep] = id;
                keep = keep+1;
                manager.slots[at].deferred_index = cast<U32>(keep);
            }
        }
        resize(&mut manager.deferred,keep);
        return released;
    }
}
