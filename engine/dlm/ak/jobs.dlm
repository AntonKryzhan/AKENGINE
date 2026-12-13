module ak.jobs
import ak.afe

native {
    record AkJobStats repr(C) { lanes: USize; ranges: USize; items: USize; waves: USize; changes: USize; }
    record AkJobSlice repr(C) { node: USize; first: USize; count: USize; }
    record AkJobWave repr(C) { first: USize; count: USize; items: USize; }
    record AkJobPlan repr(C) {
        slices: Buffer<AkJobSlice>; waves: Buffer<AkJobWave>; valid: Bool;
    }
    record AkJobFence repr(C) { wave: USize; issued: USize; completed: USize; failed: Bool; }

    fn ak_jobs_configure(workers: &mut AkFrameWorkers, lanes: USize) -> Bool {
        if lanes > 16 { return false; }
        if workers.lanes != lanes || workers.serial != (lanes == 0) {
            workers.pool = buffer<Executor>(0);
            workers.lanes = lanes; workers.serial = lanes == 0;
        }
        return true;
    }

    // Zero selects automatic sizing. CLI values are stored as requested lanes + 1.
    fn ak_jobs_prepare(workers: &mut AkFrameWorkers, option: USize, count: USize) -> Unit {
        if option != 0 { ak_jobs_configure(workers,option-1); }
        if len(&workers.pool) != 0 || workers.serial { return; }
        let mut size: USize = count;
        if option > 1 && size < 128 { size = 128; }
        ak_frame_workers(workers,size,64);
    }

    fn ak_jobs_grain(workers: &AkFrameWorkers, count: USize, minimum: USize) -> USize {
        let mut grain: USize = minimum;
        if grain == 0 { grain = 1; }
        if workers.lanes != 0 && count != 0 {
            let ideal: USize = 1+(count-1)/(workers.lanes*8);
            if grain < ideal { grain = ideal; }
        }
        return grain;
    }

    fn ak_jobs_parallel(workers: &AkFrameWorkers, count: USize, grain: USize) -> Bool {
        return !workers.serial && len(&workers.pool) != 0 && grain != 0 && count > grain;
    }

    fn ak_jobs_record(stats: &mut AkJobStats, workers: &AkFrameWorkers, count: USize, grain: USize) -> Unit {
        if count == 0 || grain == 0 { return; }
        stats.lanes = workers.lanes;
        stats.ranges = stats.ranges+1+(count-1)/grain;
        stats.items = stats.items+count; stats.waves = stats.waves+1;
    }

    // Compile once. A wave is an antichain in the dependency graph. Each
    // kernel reads an immutable snapshot, then the owner commits in slice order.
    fn ak_jobs_compile(graph: &mut AkWorkGraph, grain: USize) -> AkJobPlan {
        let mut plan: AkJobPlan = zero<AkJobPlan>();
        if grain == 0 { return move plan; }
        let mut order: Buffer<USize> = buffer<USize>(0);
        if !ak_work_schedule(graph,&mut order) { return move plan; }
        let mut level: Buffer<USize> = buffer<USize>(len(&order));
        let max: USize = USize(18446744073709551615);
        for i in 0..len(&order) {
            let id: USize = order[i];
            let work: AkWorkUnit = graph.nodes[id];
            if work.count > max-work.first { return zero<AkJobPlan>(); }
            let w: USize = level[id];
            if w == len(&plan.waves) { push(&mut plan.waves,zero<AkJobWave>()); }
            if work.count > max-plan.waves[w].items { return zero<AkJobPlan>(); }
            plan.waves[w].items = plan.waves[w].items+work.count;
            let pieces: USize = 1+saturating_sub(work.count,USize(1))/grain;
            if pieces > 1048576-plan.waves[w].count { return zero<AkJobPlan>(); }
            plan.waves[w].count = plan.waves[w].count+pieces;
            let mut edge: USize = work.head;
            while edge != 0 {
                let item: AkWorkEdge = graph.edges[edge-1];
                if level[item.target] <= w { level[item.target] = w+1; }
                edge = item.next;
            }
        }
        let mut total: USize = 0;
        let mut next: Buffer<USize> = buffer<USize>(len(&plan.waves));
        for w in 0..len(&plan.waves) {
            plan.waves[w].first = total; next[w] = total;
            total = total+plan.waves[w].count;
            if total > 1048576 { return zero<AkJobPlan>(); }
        }
        resize(&mut plan.slices,total);
        for i in 0..len(&order) {
            let id: USize = order[i]; let w: USize = level[id];
            let work: AkWorkUnit = graph.nodes[id];
            let mut at: USize = work.first; let end: USize = work.first+work.count;
            while true {
                let mut n: USize = end-at;
                if n > grain { n = grain; }
                plan.slices[next[w]] = AkJobSlice(id,at,n);
                next[w] = next[w]+1; at = at+n;
                if at == end { break; }
            }
        }
        plan.valid = true;
        return move plan;
    }

    fn ak_jobs_issue(plan: &AkJobPlan, fence: &mut AkJobFence) -> AkJobWave {
        if !plan.valid || fence.failed || fence.wave >= len(&plan.waves) || fence.issued != fence.completed {
            return zero<AkJobWave>();
        }
        let wave: AkJobWave = plan.waves[fence.wave];
        fence.issued = wave.first+wave.count;
        return wave;
    }
    fn ak_jobs_join(fence: &mut AkJobFence, completed: USize, ok: Bool) -> Bool {
        if fence.failed || !ok || completed == 0 || completed > fence.issued-fence.completed {
            fence.failed = true; return false;
        }
        fence.completed = fence.completed+completed;
        if fence.completed == fence.issued { fence.wave = fence.wave+1; }
        return true;
    }
    fn ak_jobs_done(plan: &AkJobPlan, fence: AkJobFence) -> Bool {
        return plan.valid && !fence.failed && fence.wave == len(&plan.waves) && fence.completed == len(&plan.slices);
    }
}
