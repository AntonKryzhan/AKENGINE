module ak.vk_batch
import ak.vk_batch_shared
import ak.vk_batch_subgroup
import ak.vk_profile

native {
    record AkVisibilitySamples repr(C) {
        emit: Array<U64,20>; frame: Array<U64,20>; count: USize; warm: Bool;
    }
    record AkVisibilityTrial repr(C) {
        sample: Array<AkVisibilitySamples,3>; generation: U64; bucket: USize;
        cursor: USize; marker: USize; winner: U32; done: Bool;
    }
    record AkVkBatch repr(C) {
        plain: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        wave: Resource<AkVkRenderTarget,ak_vk_target_destroy>;
        requested: U32; path: U32; variants: USize; trial: AkVisibilityTrial;
    }

    unsafe fn ak_vk_batch_owner(api: &AkVkApi, device: &AkVkDevice) -> AkVkBatch {
        return AkVkBatch(ak_vk_target_owner(api,device.logical),ak_vk_target_owner(api,device.logical),
            0,0,0,zero<AkVisibilityTrial>());
    }

    unsafe fn ak_vk_batch_prepare(api: &AkVkApi, device: &AkVkDevice, batch: &mut AkVkBatch,
        binding: OpaqueHandle, requested: U32) -> AkVkStatus {
        batch.requested = requested;
        batch.path = requested;
        batch.variants = 0;
        batch.trial = zero<AkVisibilityTrial>();
        if requested < 2 { return ak_vk_ok(); }
        if requested > 4 { return AkVkStatus(-1003,"Invalid visibility policy"); }
        let wave: Bool = device.adapter.wave_size != 0;
        if requested == 3 && !wave { batch.path = 2; }
        if requested == 4 {
            batch.path = 0;
            if device.adapter.timestamp_bits == 0 { return ak_vk_ok(); }
            batch.variants = 2;
        }
        if batch.path == 2 || requested == 4 {
            let plain: AkVkStatus = ak_vk_batch_shared(api,resource_get_mut(&mut batch.plain),binding);
            if plain.result != 0 { return plain; }
        }
        if wave && (requested == 3 || requested == 4) {
            let fast: AkVkStatus = ak_vk_batch_subgroup(api,resource_get_mut(&mut batch.wave),binding);
            if fast.result != 0 { return fast; }
            if requested == 4 { batch.variants = 3; }
        }
        return ak_vk_ok();
    }

    fn ak_visibility_insert(row: &mut Array<U64,20>, index: USize, value: U64) -> Unit {
        let mut i: USize = index;
        while i != 0 && row[i-1] > value {
            row[i] = row[i-1];
            i = i-1;
        }
        row[i] = value;
    }

    // Compare like-sized packets on this frame slot. Drop each path's first
    // dispatch, then alternate paths. No additional queries or host waits.
    fn ak_visibility_choose(t: &mut AkVisibilityTrial, variants: USize, generation: U64, jobs: USize) -> U32 {
        let mut bucket: USize = 1;
        while bucket < jobs && bucket < 4294967296 { bucket = bucket*2; }
        if t.generation != generation || t.bucket != bucket {
            *t = zero<AkVisibilityTrial>();
            t.generation = generation;
            t.bucket = bucket;
        }
        t.marker = 0;
        if t.done { return t.winner; }
        if variants < 2 || t.cursor == 0 { return 0; }
        return U32(t.cursor+1);
    }

    fn ak_visibility_sample(t: &mut AkVisibilityTrial, variants: USize, g: &AkPerfGpu) -> Unit {
        if variants < 2 || variants > 3 || t.done || t.marker == 0 { return; }
        let i: USize = t.marker-1;
        t.marker = 0;
        if g.status != 3 || i >= g.count || g.ns[i] == 0 || g.total == 0 {
            t.done = true;
            return;
        }
        let slot: USize = t.cursor;
        let n: USize = t.sample[slot].count;
        if !t.sample[slot].warm {
            t.sample[slot].warm = true;
        } else {
            ak_visibility_insert(&mut t.sample[slot].emit,n,g.ns[i]);
            ak_visibility_insert(&mut t.sample[slot].frame,n,g.total);
            t.sample[slot].count = n+1;
        }
        t.cursor = (slot+1)%variants;
        if t.cursor != 0 || t.sample[0].count != 20 { return; }
        t.done = true;
        let mut best: U64 = t.sample[0].emit[9];
        for k in 1..variants {
            if t.sample[k].emit[9] < best && t.sample[k].emit[9] < t.sample[0].emit[9]-t.sample[0].emit[9]/20 &&
                t.sample[k].frame[9] <= t.sample[0].frame[9] && t.sample[k].frame[18] <= t.sample[0].frame[18] &&
                t.sample[k].frame[19] <= t.sample[0].frame[19] {
                best = t.sample[k].emit[9];
                t.winner = U32(k+1);
            }
        }
    }
}
