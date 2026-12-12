module ak.memory

native {
    record AkMemoryStats repr(C) {
        current: U64; peak: U64; allocated: U64; freed: U64;
        active: U64; allocations: U64; releases: U64; failures: U64;
    }
    record AkAllocation repr(C) { index: USize; sequence: U64; }
    record AkMemoryBlock repr(C) {
        bytes: Buffer<U8>; offset: USize; size: USize; alignment: USize;
        tag: USize; sequence: U64; next_free: USize;
    }
    record AkMemory repr(C) {
        blocks: Buffer<AkMemoryBlock>; free_head: USize; sequence: U64;
        limit: U64; stats: AkMemoryStats; tags: Array<AkMemoryStats,7>;
    }
    record AkArena repr(C) {
        bytes: Buffer<U8>; used: USize; peak: USize;
        allocations: U64; resets: U64; failures: U64;
    }
    record AkArenaRange repr(C) { offset: USize; size: USize; }

    fn ak_memory_alignment(requested: USize) -> USize {
        let mut value: USize = size_of<USize>();
        while value < requested {
            let doubled: USize = wrapping_add(value,value);
            if doubled == 0 { return 0; }
            value = doubled;
        }
        return value;
    }

    fn ak_memory_padding(bytes: &mut Buffer<U8>, offset: USize, alignment: USize) -> USize {
        unsafe {
            let base: USize = address(data(bytes));
            return wrapping_sub(USize(0),wrapping_add(base,offset)) & (alignment - 1);
        }
    }

    fn ak_memory_record(stats: &mut AkMemoryStats, size: U64) -> Unit {
        stats.current = stats.current + size;
        if stats.current > stats.peak { stats.peak = stats.current; }
        stats.allocated = saturating_add(stats.allocated,size);
        stats.active = stats.active + 1;
        stats.allocations = saturating_add(stats.allocations,U64(1));
    }

    fn ak_memory_release(stats: &mut AkMemoryStats, size: U64) -> Unit {
        stats.current = stats.current - size;
        stats.freed = saturating_add(stats.freed,size);
        stats.active = stats.active - 1;
        stats.releases = saturating_add(stats.releases,U64(1));
    }

    fn ak_memory_alloc(pool: &mut AkMemory, size: USize, requested: USize, tag: USize) -> AkAllocation {
        let alignment: USize = ak_memory_alignment(requested);
        let mut category: USize = tag;
        if category >= 7 { category = 0; }
        let count: U64 = cast<U64>(size);
        let maximum: USize = wrapping_sub(USize(0),USize(1)) >> 1;
        if size == 0 || alignment == 0 || size > maximum || alignment-1 > maximum-size ||
            (pool.limit != 0 && count > saturating_sub(pool.limit,pool.stats.current)) {
            pool.stats.failures = saturating_add(pool.stats.failures,U64(1));
            pool.tags[category].failures = saturating_add(pool.tags[category].failures,U64(1));
            return zero<AkAllocation>();
        }
        let mut bytes: Buffer<U8> = buffer<U8>(size + (alignment - 1));
        let offset: USize = ak_memory_padding(&mut bytes,0,alignment);
        pool.sequence = wrapping_add(pool.sequence,U64(1));
        if pool.sequence == 0 { pool.sequence = 1; }
        let allocation: AkMemoryBlock = AkMemoryBlock(move bytes,offset,size,alignment,category,pool.sequence,0);
        let mut index: USize = pool.free_head;
        if index == 0 {
            push(&mut pool.blocks,move allocation);
            index = len(&pool.blocks);
        } else {
            pool.free_head = pool.blocks[index-1].next_free;
            pool.blocks[index-1] = move allocation;
        }
        ak_memory_record(&mut pool.stats,count);
        ak_memory_record(&mut pool.tags[category],count);
        return AkAllocation(index,pool.sequence);
    }

    fn ak_memory_owns(pool: &AkMemory, handle_: AkAllocation) -> Bool {
        return handle_.index != 0 && handle_.sequence != 0 && handle_.index <= len(&pool.blocks) &&
            pool.blocks[handle_.index-1].sequence == handle_.sequence;
    }

    fn ak_memory_free(pool: &mut AkMemory, handle_: AkAllocation) -> Bool {
        if !ak_memory_owns(&*pool,handle_) {
            if handle_.index != 0 { pool.stats.failures = saturating_add(pool.stats.failures,U64(1)); }
            return false;
        }
        let i: USize = handle_.index-1;
        let size: U64 = cast<U64>(pool.blocks[i].size);
        let tag: USize = pool.blocks[i].tag;
        pool.blocks[i] = zero<AkMemoryBlock>();
        pool.blocks[i].next_free = pool.free_head;
        pool.free_head = handle_.index;
        ak_memory_release(&mut pool.stats,size);
        ak_memory_release(&mut pool.tags[tag],size);
        return true;
    }

    fn ak_memory_active(pool: &AkMemory, since: U64) -> Buffer<AkAllocation> {
        let mut live: Buffer<AkAllocation> = buffer<AkAllocation>(0);
        for i in 0..len(&pool.blocks) {
            let seq: U64 = pool.blocks[i].sequence;
            if seq > since { push(&mut live,AkAllocation(i+1,seq)); }
        }
        return move live;
    }

    fn ak_arena_create(capacity_: USize) -> AkArena {
        return AkArena(buffer<U8>(capacity_),0,0,0,0,0);
    }

    fn ak_arena_alloc(arena: &mut AkArena, size: USize, requested: USize) -> AkArenaRange {
        let alignment: USize = ak_memory_alignment(requested);
        let remaining: USize = len(&arena.bytes)-arena.used;
        if size != 0 && size <= remaining && alignment != 0 {
            let padding: USize = ak_memory_padding(&mut arena.bytes,arena.used,alignment);
            if padding <= remaining-size {
                let offset: USize = arena.used+padding;
                arena.used = offset+size;
                if arena.used > arena.peak { arena.peak = arena.used; }
                arena.allocations = saturating_add(arena.allocations,U64(1));
                return AkArenaRange(offset,size);
            }
        }
        arena.failures = saturating_add(arena.failures,U64(1));
        return zero<AkArenaRange>();
    }

    fn ak_arena_rewind(arena: &mut AkArena, marker: USize) -> Bool {
        if marker > arena.used { return false; }
        arena.used = marker;
        return true;
    }

    fn ak_arena_reset(arena: &mut AkArena) -> Unit {
        arena.used = 0;
        arena.resets = saturating_add(arena.resets,U64(1));
    }
}
