module ak.vk_graph
import ak.vk_device

native {
    record AkVkAccess repr(C) { stages: U32; mask: U32; layout: U32; writes: Bool; preserve: Bool; }
    record AkVkGraphResource repr(C) {
        handle_: OpaqueHandle; image: Bool; subresources: VkImageSubresourceRange; initial: AkVkAccess;
    }
    record AkVkUse repr(C) { resource_: USize; access: AkVkAccess; }
    record AkVkPass repr(C) { first: USize; count: USize; }
    record AkVkGraph repr(C) {
        resources: Buffer<AkVkGraphResource>; passes: Buffer<AkVkPass>; uses: Buffer<AkVkUse>;
    }
    record AkVkGraphStep repr(C) {
        pass_: USize; before: U32; after: U32;
        buffer_first: USize; buffer_count: USize; image_first: USize; image_count: USize;
    }
    record AkVkGraphPlan repr(C) {
        steps: Buffer<AkVkGraphStep>; buffers: Buffer<VkBufferMemoryBarrier>; images: Buffer<VkImageMemoryBarrier>; status: AkVkStatus;
    }
    record AkVkGraphEdge repr(C) { pass_: USize; next: USize; }

    fn ak_vk_graph_buffer(graph: &mut AkVkGraph, handle_: OpaqueHandle, initial: AkVkAccess) -> USize {
        let index: USize = len(&graph.resources);
        push(&mut graph.resources,AkVkGraphResource(handle_,false,zero<VkImageSubresourceRange>(),initial));
        return index;
    }

    fn ak_vk_graph_image_import(graph: &mut AkVkGraph, handle_: OpaqueHandle, aspect: U32, levels: U32, initial: AkVkAccess) -> USize {
        let index: USize = len(&graph.resources);
        push(&mut graph.resources,AkVkGraphResource(handle_,true,VkImageSubresourceRange(aspect,0,levels,0,1),initial));
        return index;
    }

    fn ak_vk_graph_image(graph: &mut AkVkGraph, handle_: OpaqueHandle, aspect: U32, levels: U32) -> USize {
        return ak_vk_graph_image_import(graph,handle_,aspect,levels,zero<AkVkAccess>());
    }

    fn ak_vk_graph_pass(graph: &mut AkVkGraph) -> USize {
        let index: USize = len(&graph.passes);
        push(&mut graph.passes,AkVkPass(len(&graph.uses),0));
        return index;
    }

    fn ak_vk_graph_use(graph: &mut AkVkGraph, resource_: USize, access: AkVkAccess) -> Unit {
        let pass_: USize = len(&graph.passes)-1;
        push(&mut graph.uses,AkVkUse(resource_,access));
        graph.passes[pass_].count = graph.passes[pass_].count+1;
    }

    fn ak_vk_graph_access_valid(resource_: AkVkGraphResource, access: AkVkAccess) -> Bool {
        if access.stages == 0 || (!access.writes && !access.preserve) { return false; }
        if access.mask == 0 {
            return resource_.image && access.layout == U32(1000001002) && access.preserve && !access.writes;
        }
        if access.writes != ((access.mask & U32(0x15540)) != 0) { return false; }
        if resource_.image { return access.layout != 0; }
        return access.layout == 0;
    }

    fn ak_vk_graph_order(graph: &AkVkGraph, order: &mut Buffer<USize>) -> AkVkStatus {
        let count: USize = len(&graph.passes);
        let mut last: Buffer<USize> = buffer<USize>(len(&graph.resources));
        let mut heads: Buffer<USize> = buffer<USize>(count);
        let mut incoming: Buffer<USize> = buffer<USize>(count);
        let mut initialized: Buffer<Bool> = buffer<Bool>(len(&graph.resources));
        let mut edges: Buffer<AkVkGraphEdge> = buffer<AkVkGraphEdge>(0);
        for id in 0..len(&graph.resources) {
            let resource_: AkVkGraphResource = graph.resources[id];
            if resource_.handle_ == ak_vk_null() || (resource_.image &&
                (resource_.subresources.levelCount == 0 || resource_.subresources.aspectMask == 0)) {
                return AkVkStatus(-1005,"RenderGraph resource binding");
            }
            if resource_.initial.stages != 0 {
                if !ak_vk_graph_access_valid(resource_,resource_.initial) { return AkVkStatus(-1005,"RenderGraph initial state"); }
                initialized[id] = true;
            } else if resource_.initial.mask != 0 || resource_.initial.layout != 0 ||
                resource_.initial.writes || resource_.initial.preserve {
                return AkVkStatus(-1005,"RenderGraph undefined initial state");
            }
        }
        for i in 0..count {
            let pass_: AkVkPass = graph.passes[i];
            if pass_.first > len(&graph.uses) || pass_.count > len(&graph.uses)-pass_.first {
                return AkVkStatus(-1005,"RenderGraph pass range");
            }
            for j in pass_.first..pass_.first+pass_.count {
                let use_: AkVkUse = graph.uses[j];
                let id: USize = use_.resource_;
                if id >= len(&graph.resources) || !ak_vk_graph_access_valid(graph.resources[id],use_.access) {
                    return AkVkStatus(-1005,"RenderGraph resource access");
                }
                if use_.access.preserve && !initialized[id] { return AkVkStatus(-1005,"RenderGraph read before write"); }
                let previous: USize = last[id];
                if previous == i+1 { return AkVkStatus(-1005,"RenderGraph duplicate pass resource"); }
                if previous != 0 {
                    let source: USize = previous-1;
                    push(&mut edges,AkVkGraphEdge(i,heads[source]));
                    heads[source] = len(&edges);
                    incoming[i] = incoming[i]+1;
                }
                if use_.access.writes { initialized[id] = true; }
                last[id] = i+1;
            }
        }
        for i in 0..count { if incoming[i] == 0 { push(order,i); } }
        let mut at: USize = 0;
        while at < len(order) {
            let pass_: USize = order[at];
            let mut edge: USize = heads[pass_];
            while edge != 0 {
                let item: AkVkGraphEdge = edges[edge-1];
                incoming[item.pass_] = incoming[item.pass_]-1;
                if incoming[item.pass_] == 0 { push(order,item.pass_); }
                edge = item.next;
            }
            at = at+1;
        }
        if len(order) != count { return AkVkStatus(-1005,"RenderGraph dependency order"); }
        return ak_vk_ok();
    }

    fn ak_vk_graph_read_scope(graph: &AkVkGraph, order: &Buffer<USize>) -> Buffer<AkVkAccess> {
        let mut scopes: Buffer<AkVkAccess> = buffer<AkVkAccess>(len(&graph.uses));
        let mut following: Buffer<AkVkAccess> = buffer<AkVkAccess>(len(&graph.resources));
        for n in 0..len(order) {
            let pass_: AkVkPass = graph.passes[order[len(order)-1-n]];
            for i in pass_.first..pass_.first+pass_.count {
                let use_: AkVkUse = graph.uses[i];
                let mut next: AkVkAccess = use_.access;
                let later: AkVkAccess = following[use_.resource_];
                if !next.writes && !later.writes && next.layout == later.layout {
                    next.stages = next.stages | later.stages;
                    next.mask = next.mask | later.mask;
                }
                following[use_.resource_] = next;
                scopes[i] = next;
            }
        }
        return move scopes;
    }

    fn ak_vk_graph_barrier(plan: &mut AkVkGraphPlan, step: &mut AkVkGraphStep, resource_: AkVkGraphResource,
        previous: AkVkAccess, future: AkVkAccess) -> Unit {
        let mut source: U32 = previous.stages;
        if source == 0 { source = 1; }
        step.before = step.before | source;
        step.after = step.after | future.stages;

        let ignored: U32 = 4294967295;
        if resource_.image {
            let barrier: VkImageMemoryBarrier = VkImageMemoryBarrier(45,null<U8>(),previous.mask,future.mask,
                previous.layout,future.layout,ignored,ignored,resource_.handle_,resource_.subresources);
            push(&mut plan.images,barrier);
            step.image_count = step.image_count+1;
        } else {
            let barrier: VkBufferMemoryBarrier = VkBufferMemoryBarrier(44,null<U8>(),previous.mask,future.mask,
                ignored,ignored,resource_.handle_,0,U64(18446744073709551615));
            push(&mut plan.buffers,barrier);
            step.buffer_count = step.buffer_count+1;
        }
    }

    fn ak_vk_graph_compile(graph: &AkVkGraph) -> AkVkGraphPlan {
        let mut plan: AkVkGraphPlan = zero<AkVkGraphPlan>();
        let mut order: Buffer<USize> = buffer<USize>(0);
        plan.status = ak_vk_graph_order(graph,&mut order);
        if plan.status.result != 0 { return move plan; }
        let scopes: Buffer<AkVkAccess> = ak_vk_graph_read_scope(graph,&order);
        let mut state: Buffer<AkVkAccess> = buffer<AkVkAccess>(len(&graph.resources));
        for i in 0..len(&graph.resources) { state[i] = graph.resources[i].initial; }
        for j in 0..len(&order) {
            let index: USize = order[j];
            let pass_: AkVkPass = graph.passes[index];
            let mut step: AkVkGraphStep = AkVkGraphStep(index,0,0,len(&plan.buffers),0,len(&plan.images),0);
            for k in pass_.first..pass_.first+pass_.count {
                let id: USize = graph.uses[k].resource_;
                let current: AkVkAccess = scopes[k];
                let previous: AkVkAccess = state[id];
                let mut merged: AkVkAccess = current;
                if previous.layout != current.layout || (previous.stages != 0 && (previous.writes || current.writes)) {
                    ak_vk_graph_barrier(&mut plan,&mut step,graph.resources[id],previous,current);
                } else if !current.writes {
                    merged.stages = current.stages | previous.stages;
                    merged.mask = current.mask | previous.mask;
                }
                state[id] = merged;
            }
            push(&mut plan.steps,step);
        }
        return move plan;
    }

    unsafe fn ak_vk_graph_transition(api: &AkVkApi, command: OpaqueHandle, plan: &AkVkGraphPlan, step: AkVkGraphStep) -> Unit {
        if step.buffer_count == 0 && step.image_count == 0 { return; }
        let buffers: Slice<VkBufferMemoryBarrier> = slice(&plan.buffers,step.buffer_first,step.buffer_count);
        let images: Slice<VkImageMemoryBarrier> = slice(&plan.images,step.image_first,step.image_count);
        call_trusted(vkCmdPipelineBarrier,api.cmdPipelineBarrier,command,step.before,step.after,0,0,null<U8>(),
            cast<U32>(step.buffer_count),data(buffers),cast<U32>(step.image_count),data(images));
    }
}
