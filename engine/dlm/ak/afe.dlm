module ak.afe

native {
    record AkWorkUnit repr(C) {
        first: USize; count: USize; criticality: U32; deadline: U64;
        cost: U64; path: U64; incoming: USize; head: USize;
    }
    record AkWorkEdge repr(C) { target: USize; next: USize; }
    record AkWorkGraph repr(C) { nodes: Buffer<AkWorkUnit>; edges: Buffer<AkWorkEdge>; }
    record AkFrameCosts repr(C) {
        samples: Array<U64,120>; total: U64; mean: U64; maximum: U64; misses: U64;
        budget: U64; load: U32; over: U32; under: U32;
    }
    record AkWorkBudget repr(C) { background: U32; bytes: U64; grain: USize; }
    record AkFrameWorkers repr(C) { pool: Buffer<Executor>; grain: USize; lanes: USize; serial: Bool; }

    fn ak_work_add(graph: &mut AkWorkGraph, first: USize, count: USize, priority: U32, deadline: U64, cost: U64) -> USize {
        let id: USize = len(&graph.nodes);
        push(&mut graph.nodes,AkWorkUnit(first,count,priority,deadline,cost,cost,0,0));
        return id;
    }

    fn ak_work_after(graph: &mut AkWorkGraph, producer: USize, consumer: USize) -> Bool {
        if producer == consumer || producer >= len(&graph.nodes) || consumer >= len(&graph.nodes) { return false; }
        let head: USize = graph.nodes[producer].head;
        let mut edge: USize = head;
        while edge != 0 {
            if graph.edges[edge-1].target == consumer { return true; }
            edge = graph.edges[edge-1].next;
        }
        push(&mut graph.edges,AkWorkEdge(consumer,head));
        graph.nodes[producer].head = len(&graph.edges);
        graph.nodes[consumer].incoming = graph.nodes[consumer].incoming+1;
        return true;
    }

    fn ak_work_precedes(graph: &AkWorkGraph, first: USize, second: USize) -> Bool {
        let a: AkWorkUnit = graph.nodes[first];
        let b: AkWorkUnit = graph.nodes[second];
        if a.criticality != b.criticality { return a.criticality > b.criticality; }
        if a.deadline != b.deadline { return a.deadline < b.deadline; }
        if a.path != b.path { return a.path > b.path; }
        return first < second;
    }

    fn ak_work_push(graph: &AkWorkGraph, ready: &mut Buffer<USize>, id: USize) -> Unit {
        let mut i: USize = len(ready);
        push(ready,id);
        while i != 0 {
            let parent: USize = (i-1)/2;
            if !ak_work_precedes(graph,id,ready[parent]) { break; }
            ready[i] = ready[parent];
            i = parent;
        }
        ready[i] = id;
    }

    fn ak_work_pop(graph: &AkWorkGraph, ready: &mut Buffer<USize>) -> USize {
        let id: USize = ready[0];
        let count: USize = len(ready)-1;
        let last: USize = ready[count];
        resize(ready,count);
        if count == 0 { return id; }
        let mut i: USize = 0;
        while i < count/2 {
            let mut child: USize = i*2+1;
            if child+1 < count && ak_work_precedes(graph,ready[child+1],ready[child]) { child = child+1; }
            if !ak_work_precedes(graph,ready[child],last) { break; }
            ready[i] = ready[child];
            i = child;
        }
        ready[i] = last;
        return id;
    }

    fn ak_work_schedule(graph: &mut AkWorkGraph, order: &mut Buffer<USize>) -> Bool {
        let count: USize = len(&graph.nodes);
        let mut degrees: Buffer<USize> = buffer<USize>(count);
        resize(order,0);
        for i in 0..count {
            degrees[i] = graph.nodes[i].incoming;
            if degrees[i] == 0 { push(order,i); }
        }
        let mut cursor: USize = 0;
        while cursor < len(order) {
            let mut edge: USize = graph.nodes[order[cursor]].head;
            while edge != 0 {
                let item: AkWorkEdge = graph.edges[edge-1];
                degrees[item.target] = degrees[item.target]-1;
                if degrees[item.target] == 0 { push(order,item.target); }
                edge = item.next;
            }
            cursor = cursor+1;
        }
        if cursor != count { resize(order,0); return false; }
        let mut ready: Buffer<USize> = buffer<USize>(0);
        while cursor != 0 {
            cursor = cursor-1;
            let at: USize = order[cursor];
            let mut node: AkWorkUnit = graph.nodes[at];
            degrees[at] = node.incoming;
            let mut edge: USize = node.head;
            while edge != 0 {
                let item: AkWorkEdge = graph.edges[edge-1];
                let child: AkWorkUnit = graph.nodes[item.target];
                if child.criticality > node.criticality { node.criticality = child.criticality; }
                if child.deadline < node.deadline { node.deadline = child.deadline; }
                let path: U64 = saturating_add(node.cost,child.path);
                if path > node.path { node.path = path; }
                edge = item.next;
            }
            graph.nodes[at] = node;
            if node.incoming == 0 { ak_work_push(&*graph,&mut ready,at); }
        }
        for i in 0..count {
            let at: USize = ak_work_pop(&*graph,&mut ready);
            order[i] = at;
            let mut edge: USize = graph.nodes[at].head;
            while edge != 0 {
                let item: AkWorkEdge = graph.edges[edge-1];
                degrees[item.target] = degrees[item.target]-1;
                if degrees[item.target] == 0 { ak_work_push(&*graph,&mut ready,item.target); }
                edge = item.next;
            }
        }
        return true;
    }

    fn ak_frame_sample(costs: &mut AkFrameCosts, elapsed: U64) -> Unit {
        if costs.budget == 0 { costs.budget = 16666667; }
        costs.samples[cast<USize>(costs.total%120)] = elapsed;
        if costs.total == 0 { costs.mean = elapsed; }
        else { costs.mean = costs.mean-costs.mean/8+elapsed/8; }
        costs.total = saturating_add(costs.total,U64(1));
        if elapsed > costs.maximum { costs.maximum = elapsed; }
        if elapsed > costs.budget { costs.misses = saturating_add(costs.misses,U64(1)); }
        if costs.mean > costs.budget {
            costs.over = costs.over+1;
            costs.under = 0;
            if costs.over >= 3 {
                costs.over = 0;
                if costs.load < 2 { costs.load = costs.load+1; }
            }
        } else if costs.mean < costs.budget-costs.budget/4 {
            costs.under = costs.under+1;
            costs.over = 0;
            if costs.under >= 12 {
                costs.under = 0;
                if costs.load > 0 { costs.load = costs.load-1; }
            }
        } else { costs.under = 0; costs.over = 0; }
    }

    fn ak_frame_percentile(costs: &AkFrameCosts, percent: USize) -> U64 {
        if costs.total == 0 || percent == 0 || percent > 100 { return 0; }
        let mut count: USize = 120;
        if costs.total < 120 { count = cast<USize>(costs.total); }
        let mut values: Array<U64,120> = costs.samples;
        for i in 1..count {
            let value: U64 = values[i];
            let mut pos: USize = i;
            while pos != 0 && values[pos-1] > value {
                values[pos] = values[pos-1];
                pos = pos-1;
            }
            values[pos] = value;
        }
        return values[(count*percent+99)/100-1];
    }

    fn ak_frame_admit(costs: &AkFrameCosts, jobs: U32, bytes: U64, instances: USize) -> AkWorkBudget {
        let mut background: U32 = jobs;
        let mut limit: U64 = bytes;
        if costs.load == 1 { background = jobs/2; limit = bytes/2; }
        else if costs.load == 2 { background = 1; limit = bytes/8; }
        if background == 0 && jobs != 0 { background = 1; }
        if limit == 0 && bytes != 0 { limit = 1; }
        let mut grain: USize = instances/16;
        if grain < 32 { grain = 32; }
        if grain > 512 { grain = 512; }
        return AkWorkBudget(background,limit,grain);
    }

    fn ak_frame_workers(workers: &mut AkFrameWorkers, instances: USize, grain: USize) -> Unit {
        workers.grain = grain;
        if workers.grain == 0 { workers.grain = 1; }
        if workers.serial || instances < 128 || len(&workers.pool) != 0 { return; }
        if workers.lanes == 0 { workers.lanes = 4; }
        push(&mut workers.pool,executor(workers.lanes,64));
    }
}
