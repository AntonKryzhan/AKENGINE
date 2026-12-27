module ak.editor.ai
import ak.editor.media
import ak.agents

native {
    record AkAiEditor repr(C) {
        mesh: AkNavMesh; search: AkSearch; route: AkRoute; route_agent: AkEntityId; revision: U64; baked: Bool;
        focus: AkEntityId; preview_goal: AkEntityId; preview_hit: AkNavHit; agents: Buffer<AkEntityId>; failed: Bool; hide_grid: Bool; local_view: Bool; hide_routing: Bool;
        selected: USize; choice: U32; palette: Bool; drag: U32; start_x: I32; start_y: I32; x: I32; y: I32;
        pan_x: F32; pan_y: F32; zoom: F32; primary: AkEntityId; drag_revision: U64; link: USize; simulation: Bool;
    }

    fn ak_ai_label(f: USize) -> Utf8 {
        let nav: Array<Utf8,11> = array<Array<Utf8,11>>("Cell","Radius","Height","Step","Slope","Snap","Source","Width","Depth","Volume","Cost");
        let agent: Array<Utf8,11> = array<Array<Utf8,11>>("Enabled","Target","Channel","Speed","Accel","Stop","Range","FOV","Turn","Repath","Offset");
        let node: Array<Utf8,9> = array<Array<Utf8,9>>("Type","Parent","Slot","Value","X","Y","Z","Graph X","Graph Y");
        if f == 511 { return "Tile rings"; }
        if f == 512 { return "Tile cap"; }
        if f == 513 { return "Bake / tick"; }
        if f == 514 { return "Flow group"; }
        if f >= 550 && f <= 559 {
            let sim: Array<Utf8,10> = array<Array<Utf8,10>>("Near (m)","Mid (m)","Far (m)","Margin (m)","Mid ticks",
                "Far ticks","BG ticks","Work / tick","Paths / tick","Max delay");
            return sim[f-550];
        }
        if f < 520 { return nav[f-500]; }
        if f < 540 { return agent[f-520]; }
        return node[f-540];
    }
    fn ak_ai_kind(name: Slice<U8>) -> U32 {
        for i in 1..24 { if ak_widget_match(name,ak_task_name(cast<U32>(i))) { return cast<U32>(i); } }
        return 0;
    }
    fn ak_ai_number(n: USize) -> Buffer<U8> {
        let mut s: Buffer<U8> = buffer<U8>(0); ak_text_unsigned(&mut s,cast<U64>(n)); return move s;
    }
    fn ak_ai_selected(doc: &AkDocument, view: &AkAiEditor) -> USize {
        let id: AkEntityId = doc.live.selected;
        if ak_ecs_row(&doc.live.scene.world,id) == 0 { return 0; }
        let count: USize = len(&doc.live.scene.world.entities[cast<USize>(id.index)-1].tasks);
        if count == 0 { return 0; }
        if view.primary.index != id.index || view.primary.generation != id.generation || view.selected == 0 || view.selected > count { return 1; }
        return view.selected;
    }
    fn ak_ai_field(doc: &AkDocument, view: &AkAiEditor, f: USize, compact: Bool) -> Buffer<U8> {
        let world: &AkWorld = &doc.live.scene.world;
        if f <= 505 {
            let p: AkNavProfile = ak_nav_profile(world.navigation);
            let v: Array<F32,6> = array<Array<F32,6>>(p.cell,p.radius,p.height,p.step,p.slope,p.snap);
            return ak_property_decimal(cast<F64>(v[f-500]),compact);
        }
        if f >= 511 && f <= 513 {
            let t: AkNavTiling = ak_nav_tiling(world.nav_tiles);
            if f == 511 { return ak_ai_number(cast<USize>(t.radius)); }
            if f == 512 { return ak_ai_number(cast<USize>(t.capacity)); }
            return ak_ai_number(cast<USize>(t.builds));
        }
        if f == 514 {
            let routing: AkNavRouting = ak_nav_routing(world.routing);
            return ak_ai_number(cast<USize>(routing.group));
        }
        if f >= 550 && f <= 559 {
            let p: AkSimPolicy = ak_sim_policy(world.sim_policy);
            if f < 554 {
                let distances: Array<F32,4> = array<Array<F32,4>>(p.near_,p.mid,p.far_,p.margin);
                return ak_property_decimal(cast<F64>(distances[f-550]),compact);
            }
            let counts: Array<U32,6> = array<Array<U32,6>>(p.medium,p.distant,p.background,p.budget,p.paths,p.delay);
            return ak_ai_number(cast<USize>(counts[f-554]));
        }
        if ak_ecs_row(world,doc.live.selected) == 0 { return buffer<U8>(0); }
        let e: &AkEntity = &world.entities[cast<USize>(doc.live.selected.index)-1];
        if f == 506 { return ak_text_copy(utf8_bytes(ak_nav_name(e.surface_nav.kind))); }
        if f <= 510 {
            let s: AkNavSource = e.surface_nav;
            let fields: Array<F32,4> = array<Array<F32,4>>(s.width,s.depth,s.height,s.cost);
            return ak_property_decimal(cast<F64>(fields[f-507]),compact);
        }
        if f == 520 { return ak_media_flag_text(e.agent.mode,0); }
        if f == 521 {
            if compact && ak_ecs_row(world,e.goal) != 0 { return ak_edit_copy(&world.entities[cast<USize>(e.goal.index)-1].name); }
            return ak_ai_number(cast<USize>(e.goal.index));
        }
        if f == 522 { return ak_ai_number(cast<USize>(e.agent.channel)); }
        if f <= 530 {
            let values: Array<F32,8> = ak_agent_values(e.agent);
            return ak_property_decimal(cast<F64>(values[f-523]),compact);
        }
        let selected: USize = ak_ai_selected(doc,view);
        if selected == 0 { return buffer<U8>(0); }
        let t: AkTask = e.tasks[selected-1];
        if f == 540 { return ak_text_copy(utf8_bytes(ak_task_name(t.kind))); }
        if f == 541 { return ak_ai_number(cast<USize>(t.parent)); }
        if f == 542 { return ak_ai_number(cast<USize>(t.slot)); }
        if f == 543 { return ak_property_decimal(t.value,compact); }
        let coords: Array<F32,5> = array<Array<F32,5>>(t.point.x,t.point.y,t.point.z,t.x,t.y);
        return ak_property_decimal(cast<F64>(coords[f-544]),compact);
    }

    fn ak_ai_node_value(t: &mut AkTask, f: USize, value: Slice<U8>) -> Bool {
        if f == 540 {
            let kind: U32 = ak_ai_kind(value);
            if kind == 0 { return false; }
            if kind != t.kind {
                let mut next: AkTask = ak_task_default(kind,t.parent);
                next.x = t.x; next.y = t.y; *t = next;
            }
        } else if f <= 542 {
            let key: AkTextNumber = ak_text_number(value,10);
            if !key.valid || key.value > 128 { return false; }
            if f == 541 { t.parent = cast<U32>(key.value); } else { t.slot = cast<U32>(key.value); }
        } else {
            let n: F64 = parse_decimal_f64(value);
            if !is_finite(n) || abs(n) > 1.0e12 { return false; }
            if f == 543 { t.value = n; }
            if f == 544 { t.point.x = cast<F32>(n); }
            if f == 545 { t.point.y = cast<F32>(n); }
            if f == 546 { t.point.z = cast<F32>(n); }
            if f == 547 { t.x = cast<F32>(n); }
            if f == 548 { t.y = cast<F32>(n); }
        }
        return ak_task_valid(*t);
    }
    fn ak_ai_sim_apply(doc: &mut AkDocument, view: &mut AkAiEditor, p: AkSimPolicy) -> Bool {
        if !ak_sim_policy_valid(p) {
            return ak_edit_fail(doc,"Check ascending LOD distances, margin, tick intervals and budgets",utf8_bytes(""),0);
        }
        let old: AkSimPolicy = ak_sim_policy(doc.live.scene.world.sim_policy);
        if p.mode == old.mode && p.near_ == old.near_ && p.mid == old.mid && p.far_ == old.far_ && p.margin == old.margin &&
            p.medium == old.medium && p.distant == old.distant && p.background == old.background &&
            p.budget == old.budget && p.paths == old.paths && p.delay == old.delay { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if ak_sim_policy_custom(p) { next.scene.world.sim_policy = p; }
        else { next.scene.world.sim_policy = zero<AkSimPolicy>(); }
        // A scheduler edit does not alter navigation inputs. Retain the current
        // bake and selected corridor, but never refresh a stale preview.
        let current: Bool = view.revision == doc.live.revision;
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        if current { view.revision = doc.live.revision; }
        return true;
    }

    fn ak_ai_sim_value(p: &mut AkSimPolicy, f: USize, value: Slice<U8>) -> Bool {
        if f < 554 {
            let n: F32 = parse_decimal_f32(value);
            if !is_finite(n) { return false; }
            if f == 550 { p.near_ = n; }
            if f == 551 { p.mid = n; }
            if f == 552 { p.far_ = n; }
            if f == 553 { p.margin = n; }
        } else {
            let count: AkTextNumber = ak_text_number(value,10);
            if !count.valid || count.value > 1048576 { return false; }
            let n: U32 = cast<U32>(count.value);
            if f == 554 { p.medium = n; }
            if f == 555 { p.distant = n; }
            if f == 556 { p.background = n; }
            if f == 557 { p.budget = n; }
            if f == 558 { p.paths = n; }
            if f == 559 { p.delay = n; }
        }
        return true;
    }

    fn ak_ai_sim_command(doc: &mut AkDocument, view: &mut AkAiEditor, arg: Slice<U8>) -> Bool {
        let mut p: AkSimPolicy = ak_sim_policy(doc.live.scene.world.sim_policy);
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let word: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let mode: Slice<U8> = slice(&arg,word.start,word.count);
        if ak_widget_match(mode,"off") { p.mode = 0; }
        else if ak_widget_match(mode,"ai") { p.mode = 1; }
        else if ak_widget_match(mode,"all") { p.mode = 2; }
        else { return ak_edit_fail(doc,"Use sim.lod off, ai or all",arg,0); }
        ak_scene_skip_space(arg,&mut cursor);
        if cursor.next != len(arg) {
            for f in 550..560 {
                let field_: AkSceneSpan = ak_scene_word(arg,&mut cursor);
                if !cursor.valid || !ak_ai_sim_value(&mut p,f,slice(&arg,field_.start,field_.count)) {
                    return ak_edit_fail(doc,"Expected near mid far margin midTicks farTicks bgTicks work paths delay",arg,0);
                }
            }
            ak_scene_skip_space(arg,&mut cursor);
            if cursor.next != len(arg) { return ak_edit_fail(doc,"Unexpected simulation setting",arg,0); }
        }
        return ak_ai_sim_apply(doc,view,p);
    }

    fn ak_ai_routing_apply(doc: &mut AkDocument, t: AkNavRouting) -> Bool {
        if !ak_nav_routing_valid(t) { return ak_edit_fail(doc,"Choose a Flow group size from 2 to 256",utf8_bytes(""),0); }
        if t.mode == 2 && doc.live.scene.world.nav_tiles.mode == 2 {
            return ak_edit_fail(doc,"HPA* requires Auto tiles or Streaming",utf8_bytes(""),0);
        }
        let old: AkNavRouting = ak_nav_routing(doc.live.scene.world.routing);
        if t.mode == old.mode && t.group == old.group { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if ak_nav_routing_custom(t) { next.scene.world.routing = t; }
        else { next.scene.world.routing = zero<AkNavRouting>(); }
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_ai_routing_command(doc: &mut AkDocument, arg: Slice<U8>) -> Bool {
        let mut t: AkNavRouting = ak_nav_routing(doc.live.scene.world.routing);
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let word: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let mode: Slice<U8> = slice(&arg,word.start,word.count);
        if ak_widget_match(mode,"auto") { t.mode = 0; }
        else if ak_widget_match(mode,"astar") { t.mode = 1; }
        else if ak_widget_match(mode,"hpa") { t.mode = 2; }
        else if ak_widget_match(mode,"flow") { t.mode = 3; }
        else { return ak_edit_fail(doc,"Use nav.routing auto, astar, hpa or flow",arg,0); }
        ak_scene_skip_space(arg,&mut cursor);
        if cursor.next != len(arg) {
            let field_: AkSceneSpan = ak_scene_word(arg,&mut cursor);
            let count: AkTextNumber = ak_text_number(slice(&arg,field_.start,field_.count),10);
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next != len(arg) || !count.valid || count.value < 2 || count.value > 256 {
                return ak_edit_fail(doc,"Expected one Flow group size from 2 to 256",arg,0);
            }
            t.group = cast<U32>(count.value);
        }
        return ak_ai_routing_apply(doc,t);
    }

    fn ak_ai_tile_apply(doc: &mut AkDocument, t: AkNavTiling) -> Bool {
        if t.mode == 2 && doc.live.scene.world.routing.mode == 2 {
            return ak_edit_fail(doc,"Switch from HPA* to Auto, A* or Flow before choosing Single",utf8_bytes(""),0);
        }
        if !ak_nav_tiling_valid(t) {
            return ak_edit_fail(doc,"Choose 16/32/64 cells, 0-8 rings, 9-256 tiles and 1-16 builds within capacity",utf8_bytes(""),0);
        }
        let old: AkNavTiling = ak_nav_tiling(doc.live.scene.world.nav_tiles);
        if t.mode == old.mode && t.side == old.side && t.radius == old.radius &&
            t.capacity == old.capacity && t.builds == old.builds { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if ak_nav_tiling_custom(t) { next.scene.world.nav_tiles = t; }
        else { next.scene.world.nav_tiles = zero<AkNavTiling>(); }
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_ai_tile_command(doc: &mut AkDocument, arg: Slice<U8>) -> Bool {
        let mut t: AkNavTiling = ak_nav_tiling(doc.live.scene.world.nav_tiles);
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let word: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let mode: Slice<U8> = slice(&arg,word.start,word.count);
        if ak_widget_match(mode,"auto") { t.mode = 0; }
        else if ak_widget_match(mode,"on") { t.mode = 1; }
        else if ak_widget_match(mode,"off") { t.mode = 2; }
        else { return ak_edit_fail(doc,"Use nav.tiles auto, on or off",arg,0); }
        ak_scene_skip_space(arg,&mut cursor);
        if cursor.next != len(arg) {
            let mut values: Array<U32,4> = zero<Array<U32,4>>();
            for i in 0..4 {
                let field_: AkSceneSpan = ak_scene_word(arg,&mut cursor);
                let n: AkTextNumber = ak_text_number(slice(&arg,field_.start,field_.count),10);
                if !n.valid || n.value > 256 { return ak_edit_fail(doc,"Expected cells, rings, capacity and builds per tick",arg,0); }
                values[i] = cast<U32>(n.value);
            }
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next != len(arg) { return ak_edit_fail(doc,"Invalid tile settings",arg,0); }
            t.side = values[0]; t.radius = values[1]; t.capacity = values[2]; t.builds = values[3];
        }
        return ak_ai_tile_apply(doc,t);
    }

    fn ak_ai_set_field(doc: &mut AkDocument, view: &AkAiEditor, f: USize, value: Slice<U8>) -> Bool {
        if f >= 511 && f <= 513 {
            let count: AkTextNumber = ak_text_number(value,10);
            if !count.valid || count.value > 256 { return false; }
            let mut t: AkNavTiling = ak_nav_tiling(doc.live.scene.world.nav_tiles);
            if f == 511 { t.radius = cast<U32>(count.value); }
            if f == 512 { t.capacity = cast<U32>(count.value); }
            if f == 513 { t.builds = cast<U32>(count.value); }
            return ak_ai_tile_apply(doc,t);
        }
        if f == 514 {
            let count: AkTextNumber = ak_text_number(value,10);
            if !count.valid || count.value < 2 || count.value > 256 { return false; }
            let mut routing: AkNavRouting = ak_nav_routing(doc.live.scene.world.routing);
            routing.group = cast<U32>(count.value);
            return ak_ai_routing_apply(doc,routing);
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut n: F32 = 0.0;
        if (f < 520 && f != 506) || (f >= 523 && f <= 530) {
            n = parse_decimal_f32(value); if !is_finite(n) { return false; }
        }
        if f <= 505 {
            let mut p: AkNavProfile = ak_nav_profile(next.scene.world.navigation);
            if f == 500 { p.cell = n; }
            if f == 501 { p.radius = n; }
            if f == 502 { p.height = n; }
            if f == 503 { p.step = n; }
            if f == 504 { p.slope = n; }
            if f == 505 { p.snap = n; }
            if !ak_nav_valid(p) { return false; }
            next.scene.world.navigation = p;
        } else {
            if ak_ecs_row(&next.scene.world,next.selected) == 0 { return false; }
            let at: USize = cast<USize>(next.selected.index)-1;
            if f <= 510 {
                let mut s: AkNavSource = next.scene.world.entities[at].surface_nav;
                if f == 506 {
                    let mut kind: U32 = 6;
                    for i in 0..6 { if ak_widget_match(value,ak_nav_name(cast<U32>(i))) { kind = cast<U32>(i); } }
                    if kind > 5 { return false; }
                    if s.kind == 0 { s = AkNavSource(kind,4.0,4.0,2.0,1.0); }
                    s.kind = kind;
                    if kind == 0 { s = zero<AkNavSource>(); }
                }
                if f == 507 { s.width = n; }
                if f == 508 { s.depth = n; }
                if f == 509 { s.height = n; }
                if f == 510 { s.cost = n; }
                if !ak_nav_source_valid(s) { return false; }
                next.scene.world.entities[at].surface_nav = s;
            } else if f >= 540 {
                let id: USize = ak_ai_selected(&*doc,view);
                if id == 0 || !ak_ai_node_value(&mut next.scene.world.entities[at].tasks[id-1],f,value) { return false; }
            } else {
                let mut a: AkAgent = next.scene.world.entities[at].agent;
                if a.mode == 0 { return false; }
                if f == 520 {
                    let flags: U32 = ak_media_flags(a.mode & 1,0,value);
                    if flags > 1 { return false; }
                    a.mode = U32(2)-flags;
                } else if f == 521 {
                    let mut target: AkEntityId = zero<AkEntityId>();
                    if !ak_widget_match(value,"none") && !ak_widget_match(value,"0") {
                        target = ak_family_find(&next.scene.world,value,ak_text_number(value,10).valid);
                        if target.index == 0 { return false; }
                    }
                    next.scene.world.entities[at].goal = target;
                } else if f == 522 {
                    let c: AkTextNumber = ak_text_number(value,10);
                    if !c.valid || c.value > 255 { return false; }
                    a.channel = cast<U32>(c.value);
                } else { ak_agent_set(&mut a,f-523,n); }
                if !ak_agent_valid(a) { return false; }
                next.scene.world.entities[at].agent = a;
            }
        }
        return ak_edit_apply(doc,move next,false,false);
    }

    fn ak_ai_layout_nodes(nodes: &mut Buffer<AkTask>) -> Unit {
        let count: USize = len(&*nodes);
        if !ak_tasks_valid(&*nodes) { return; }
        let mut heights: Array<USize,128> = zero<Array<USize,128>>();
        let mut rows: Array<USize,128> = zero<Array<USize,128>>();
        let mut order: Array<USize,128> = zero<Array<USize,128>>();
        let mut used: USize = 1;
        for i in 0..count {
            let at: USize = order[i];
            for j in 1..count {
                if cast<USize>(nodes[j].parent) == at+1 { order[used] = j; used = used+1; }
            }
        }
        for i in 0..count {
            let at: USize = order[count-1-i];
            if heights[at] == 0 { heights[at] = 1; }
            if at != 0 {
                let p: USize = cast<USize>(nodes[at].parent)-1;
                heights[p] = heights[p]+heights[at];
            }
        }
        (*nodes)[0].x = 24.0;
        for i in 0..count {
            let at: USize = order[i];
            (*nodes)[at].y = 24.0+cast<F32>(rows[at])*86.0+cast<F32>(heights[at]-1)*43.0;
            let mut first: USize = rows[at];
            for j in 1..count {
                if cast<USize>(nodes[j].parent) != at+1 { continue; }
                (*nodes)[j].x = nodes[at].x+187.0; rows[j] = first; first = first+heights[j];
            }
        }
    }

    fn ak_ai_prune(nodes: &mut Buffer<AkTask>, key: USize) -> Unit {
        let n: USize = len(&*nodes);
        let mut ids: Array<U32,128> = zero<Array<U32,128>>();
        let mut count: USize = 0;
        for i in 0..n {
            let mut p: USize = i+1;
            while p != 0 && p != key { p = cast<USize>(nodes[p-1].parent); }
            if p == 0 { count = count+1; ids[i] = cast<U32>(count); }
        }
        for i in 0..n {
            if ids[i] == 0 { continue; }
            let mut t: AkTask = nodes[i];
            if t.parent != 0 { t.parent = ids[cast<USize>(t.parent)-1]; }
            (*nodes)[cast<USize>(ids[i])-1] = t;
        }
        resize(nodes,count);
    }
    fn ak_ai_swap(nodes: &mut Buffer<AkTask>, key: USize, down: Bool) -> USize {
        let i: USize = key-1;
        let mut j: USize = i;
        while true {
            if down { if j+1 == len(&*nodes) { return 0; } j = j+1; }
            else { if j == 0 { return 0; } j = j-1; }
            if nodes[j].parent == nodes[i].parent { break; }
        }
        let temp: AkTask = nodes[i]; (*nodes)[i] = nodes[j]; (*nodes)[j] = temp;
        for k in 0..len(&*nodes) {
            let p: USize = cast<USize>(nodes[k].parent);
            if p == key { (*nodes)[k].parent = cast<U32>(j+1); }
            if p == j+1 { (*nodes)[k].parent = cast<U32>(key); }
        }
        return j+1;
    }

    // Operations: append, remove subtree, replace, layout, earlier, later.
    fn ak_ai_tree_edit(doc: &mut AkDocument, view: &mut AkAiEditor, op: U32, key: USize, node: AkTask) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let slot: USize = cast<USize>(next.selected.index)-1;
        let count: USize = len(&next.scene.world.entities[slot].tasks);
        if count == 0 || (op != 1 && (key == 0 || key > count)) { return false; }
        let mut selected: USize = key;
        {
            let nodes: &mut Buffer<AkTask> = &mut next.scene.world.entities[slot].tasks;
            if op == 1 {
                if count >= 128 || node.parent == 0 || cast<USize>(node.parent) > count { return false; }
                push(nodes,node); selected = count+1;
            } else if op == 2 {
                if key == 1 { return false; }
                ak_ai_prune(nodes,key); selected = 1;
            } else if op == 3 { (*nodes)[key-1] = node; }
            else if op == 5 || op == 6 {
                selected = ak_ai_swap(nodes,key,op == 6);
                if selected == 0 { return false; }
            }
            if !ak_tasks_valid(&*nodes) { return ak_edit_fail(doc,"Invalid node, cycle or parent capacity",utf8_bytes(""),0); }
            if op != 3 { ak_ai_layout_nodes(nodes); }
        }
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        view.selected = selected; view.primary = doc.live.selected;
        return true;
    }

    fn ak_ai_attach(doc: &mut AkDocument, view: &mut AkAiEditor, target: Slice<U8>, remove: Bool) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let slot: USize = cast<USize>(next.selected.index)-1;
        let mut goal: AkEntityId = zero<AkEntityId>();
        if len(target) != 0 {
            goal = ak_family_find(&next.scene.world,target,ak_text_number(target,10).valid);
            if goal.index == 0 { return false; }
        }
        if remove {
            if next.scene.world.entities[slot].agent.mode == 0 { return false; }
            next.scene.world.entities[slot].agent = zero<AkAgent>();
            resize(&mut next.scene.world.entities[slot].tasks,0);
        } else {
            let body: USize = ak_physics_body_slot(&doc.live.scene.physics,next.selected);
            if body < len(&doc.live.scene.physics.bodies) && doc.live.scene.physics.bodies[body].kind == 0 { return false; }
            if next.scene.world.entities[slot].agent.mode != 0 { return false; }
            next.scene.world.entities[slot].agent = ak_agent_default();
            push(&mut next.scene.world.entities[slot].tasks,ak_task_default(1,0));
            if goal.index != 0 { push(&mut next.scene.world.entities[slot].tasks,ak_task_default(9,1)); }
            ak_ai_layout_nodes(&mut next.scene.world.entities[slot].tasks);
        }
        next.scene.world.entities[slot].goal = goal;
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        view.selected = 1; view.primary = doc.live.selected; view.choice = 9;
        return true;
    }

    fn ak_ai_preview_build(doc: &mut AkDocument, view: &mut AkAiEditor, force: Bool, goal: AkEntityId) -> Bool {
        let tiled: Bool = ak_nav_tiled(&doc.live.scene.world);
        let focus: AkEntityId = doc.live.selected;
        // A path request can extend the preview. Keep its corridor on redraw,
        // but never reuse it after a change of focus or entity generation.
        if !force && view.revision == doc.live.revision &&
            (!tiled || (view.focus.index == focus.index && view.focus.generation == focus.generation &&
            (goal.index == 0 || (view.preview_goal.index == goal.index && view.preview_goal.generation == goal.generation)))) {
            if view.baked || view.failed { return view.baked; }
        }
        let scan: Bool = !view.baked || view.revision != doc.live.revision;
        view.baked = false; view.failed = false; view.route = zero<AkRoute>(); view.search = zero<AkSearch>();
        view.revision = doc.live.revision; view.focus = focus; view.preview_goal = goal;
        let mut ok: Bool = false;
        if tiled { ok = ak_nav_preview_tiles(&mut view.mesh,&doc.live.scene,focus,goal); }
        else { ok = ak_nav_bake(&mut view.mesh,&doc.live.scene); }
        if !ok {
            view.failed = true;
            view.mesh = zero<AkNavMesh>();
            return ak_edit_fail(doc,ak_script_reason(-80),utf8_bytes(""),-80);
        }
        // Preview redraws only need the agents. Play has its own live list.
        if scan {
            resize(&mut view.agents,0);
            let world: &AkWorld = &doc.live.scene.world;
            for row in 0..len(&world.order) {
                let id: AkEntityId = ak_ecs_id_at(world,row);
                if world.entities[cast<USize>(id.index)-1].agent.mode != 0 { push(&mut view.agents,id); }
            }
        }
        view.baked = true;
        return true;
    }
    fn ak_ai_preview(doc: &mut AkDocument, view: &mut AkAiEditor, force: Bool) -> Bool {
        return ak_ai_preview_build(doc,view,force,zero<AkEntityId>());
    }
    fn ak_ai_preview_path(doc: &mut AkDocument, view: &mut AkAiEditor, name: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut goal: AkEntityId = doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].goal;
        if len(name) != 0 { goal = ak_family_find(&doc.live.scene.world,name,ak_text_number(name,10).valid); }
        if ak_ecs_row(&doc.live.scene.world,goal) == 0 { return ak_edit_fail(doc,"Choose a target",name,0); }
        if !ak_ai_preview_build(doc,view,false,goal) { return false; }
        view.route_agent = doc.live.selected; view.preview_goal = goal;
        let a: AkVec3 = ak_ai_foot(&doc.live.scene,&view.mesh,doc.live.selected);
        let b: AkVec3 = ak_ai_foot(&doc.live.scene,&view.mesh,goal);
        if !ak_nav_preview_path(&mut view.mesh,&mut view.search,&doc.live.scene,a,b,&mut view.route) {
            if view.mesh.side != 0 && view.mesh.tile_stats.clipped != 0 {
                return ak_edit_fail(doc,"No path in the resident tiles. Increase Tile cap or tile size",name,cast<I32>(view.route.status));
            }
            return ak_edit_fail(doc,"No traversable path",name,cast<I32>(view.route.status));
        }
        if view.route.method == 3 { view.preview_hit = ak_nav_project(&view.mesh,b,view.mesh.profile.snap); }
        return true;
    }

    fn ak_ai_source(doc: &mut AkDocument, kind: U32, arg: Slice<U8>) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut s: AkNavSource = AkNavSource(kind,2.0,2.0,2.0,1.0);
        if kind == 1 { s.width = 20.0; s.depth = 20.0; }
        if kind == 3 { s.cost = 4.0; }
        if kind == 0 { s = zero<AkNavSource>(); }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        if len(arg) != 0 {
            if kind == 0 || kind == 5 { return false; }
            if kind <= 3 {
                s.width = ak_scene_f32(arg,&mut cursor); s.depth = ak_scene_f32(arg,&mut cursor);
                if kind != 1 { s.height = ak_scene_f32(arg,&mut cursor); }
            }
            ak_scene_skip_space(arg,&mut cursor);
            if kind == 3 || kind == 4 || (kind == 1 && cursor.next != len(arg)) { s.cost = ak_scene_f32(arg,&mut cursor); }
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next != len(arg) { return false; }
        }
        if !ak_nav_source_valid(s) { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[cast<USize>(next.selected.index)-1].surface_nav = s;
        return ak_edit_apply(doc,move next,false,false);
    }
    fn ak_ai_command(doc: &mut AkDocument, view: &mut AkAiEditor, cmd: Slice<U8>, arg: Slice<U8>) -> Bool {
        if ak_widget_match(cmd,"nav.routing") { return ak_ai_routing_command(doc,arg); }
        if ak_widget_match(cmd,"nav.tiles") { return ak_ai_tile_command(doc,arg); }
        if ak_widget_match(cmd,"nav.bake") { return len(arg) == 0 && ak_ai_preview(doc,view,true); }
        if ak_widget_match(cmd,"nav.path") { return ak_ai_preview_path(doc,view,arg); }
        if ak_widget_match(cmd,"ai.add") { return ak_ai_attach(doc,view,arg,false); }
        if ak_widget_match(cmd,"ai.remove") { return len(arg) == 0 && ak_ai_attach(doc,view,arg,true); }
        if ak_widget_match(cmd,"ai.target") { return ak_ai_set_field(doc,&*view,521,arg); }
        if ak_widget_match(cmd,"bt.root") {
            if ak_ai_selected(&*doc,&*view) == 0 { return false; }
            view.selected = 1; view.primary = doc.live.selected;
            return ak_ai_set_field(doc,&*view,540,arg);
        }
        if ak_widget_match(cmd,"bt.layout") { return len(arg) == 0 && ak_ai_tree_edit(doc,view,4,1,zero<AkTask>()); }
        if ak_widget_match(cmd,"nav.remove") { return ak_ai_source(doc,0,arg); }
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        if ak_widget_match(cmd,"nav.profile") {
            let mut p: AkNavProfile = zero<AkNavProfile>();
            p.cell = ak_scene_f32(arg,&mut cursor); p.radius = ak_scene_f32(arg,&mut cursor); p.height = ak_scene_f32(arg,&mut cursor);
            p.step = ak_scene_f32(arg,&mut cursor); p.slope = ak_scene_f32(arg,&mut cursor); p.snap = ak_scene_f32(arg,&mut cursor);
            ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next != len(arg) || !ak_nav_valid(p) { return false; }
            let mut next: AkEditState = ak_edit_branch(&doc.live); next.scene.world.navigation = p;
            return ak_edit_apply(doc,move next,false,false);
        }
        if len(cmd) >= 4 && ak_widget_match(slice(&cmd,0,4),"nav.") {
            for i in 0..6 {
                if ak_widget_match(slice(&cmd,4,len(cmd)-4),ak_nav_name(cast<U32>(i))) { return ak_ai_source(doc,cast<U32>(i),arg); }
            }
            return false;
        }
        if ak_widget_match(cmd,"ai.set") {
            let word: AkSceneSpan = ak_scene_word(arg,&mut cursor); ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next == len(arg) { return false; }
            for i in 520..531 {
                if ak_widget_match(slice(&arg,word.start,word.count),ak_ai_label(i)) {
                    return ak_ai_set_field(doc,&*view,i,slice(&arg,cursor.next,len(arg)-cursor.next));
                }
            }
            return false;
        }
        if ak_ai_selected(&*doc,&*view) == 0 { return false; }
        let at: USize = cast<USize>(doc.live.selected.index)-1;
        let key: USize = cast<USize>(ak_scene_u32(arg,&mut cursor));
        if !cursor.valid || key == 0 || key > len(&doc.live.scene.world.entities[at].tasks) { return false; }
        let mut t: AkTask = doc.live.scene.world.entities[at].tasks[key-1];
        let mut op: U32 = 3;
        if ak_widget_match(cmd,"bt.add") {
            let name: AkSceneSpan = ak_scene_word(arg,&mut cursor);
            let kind: U32 = ak_ai_kind(slice(&arg,name.start,name.count));
            if !cursor.valid || kind == 0 { return false; }
            t = ak_task_default(kind,cast<U32>(key)); op = 1;
            ak_scene_skip_space(arg,&mut cursor);
            if cursor.next != len(arg) {
                if kind == 10 {
                    t.point.x = ak_scene_f32(arg,&mut cursor); t.point.y = ak_scene_f32(arg,&mut cursor);
                    t.point.z = ak_scene_f32(arg,&mut cursor);
                } else {
                    if kind >= 16 && kind <= 18 { t.slot = ak_scene_u32(arg,&mut cursor); }
                    t.value = ak_scene_f64(arg,&mut cursor);
                }
            }
        } else if ak_widget_match(cmd,"bt.set") {
            let field_: AkSceneSpan = ak_scene_word(arg,&mut cursor); ak_scene_skip_space(arg,&mut cursor);
            if !cursor.valid || cursor.next == len(arg) { return false; }
            for i in 540..547 {
                if ak_widget_match(slice(&arg,field_.start,field_.count),ak_ai_label(i)) {
                    if !ak_ai_node_value(&mut t,i,slice(&arg,cursor.next,len(arg)-cursor.next)) { return false; }
                    return ak_ai_tree_edit(doc,view,3,key,t);
                }
            }
            return false;
        } else if ak_widget_match(cmd,"bt.move") { t.x = ak_scene_f32(arg,&mut cursor); t.y = ak_scene_f32(arg,&mut cursor); }
        else if ak_widget_match(cmd,"bt.parent") { t.parent = ak_scene_u32(arg,&mut cursor); }
        else if ak_widget_match(cmd,"bt.remove") { op = 2; }
        else if ak_widget_match(cmd,"bt.up") { op = 5; }
        else if ak_widget_match(cmd,"bt.down") { op = 6; }
        else if ak_widget_match(cmd,"bt.select") { op = 0; }
        else { return false; }
        ak_scene_skip_space(arg,&mut cursor);
        if !cursor.valid || cursor.next != len(arg) { return false; }
        if op == 0 { view.selected = key; view.primary = doc.live.selected; return true; }
        return ak_ai_tree_edit(doc,view,op,key,t);
    }
}
