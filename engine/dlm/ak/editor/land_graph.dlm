module ak.editor.land_graph
import ak.editor.land_preview
import ak.editor.land_cover

native {
    record AkLandTools repr(C) { open: Bool; brush: U32; radius: F32; strength: F32; }
    record AkLandNeighbor repr(C) { slot: USize; offset: AkVec3; stroke: AkTerrain; }
    record AkLandSnapshot repr(C) { nodes: Buffer<AkLandNode>; selected: USize; seed: F32; }
    record AkForestSource repr(C) { path: Buffer<U8>; }
    record AkCoverPreview repr(C) {
        nodes: Buffer<AkLandNode>; domain: AkVec3; cells: USize; span: F32; seed: U32; grid: AkCoverGrid;
    }
    record AkForestPanel repr(C) {
        crowns: AkCoverPreview;
        tab: USize; biome: USize; species: USize; cover: USize; hole: USize; preset: USize; pick: Bool;
        library: Bool; library_page: USize;
        files: Buffer<AkForestSource>;
    }
    record AkPaintRule repr(C) { enabled: Bool; low: F32; high: F32; minimum: F32; maximum: F32; }
    record AkLandStudio repr(C) {
        paint_rules: Array<AkPaintRule,12>; paint_used: USize;
        forest: AkForestPanel;
        tree_slot: USize; grass_slot: USize; palette_fold: Bool;
        points: Buffer<AkGrovePoint>; tree: AkMesh; atlas: Buffer<U32>; image: Buffer<U32>; yaw: F32; display: USize; tree_id: USize;
        omitted: USize; history: Buffer<AkLandSnapshot>; cursor: USize; focused: Bool; copied: AkLandNode; category: USize;
        dimensions: Array<F32,8>; height_auto: Bool; height_fit: Bool; elevation_min: F32; elevation_max: F32;
        gully_size: F32; gully_start: F32;
        initialized: Bool; page: USize; values: Array<F32,17>; layer: USize; square: Bool; trees: Bool;
        paint_filter: Bool; paint_low: F32; paint_high: F32; paint_min: F32; paint_max: F32;
        paint_start: USize; paint_tab: USize; paint_map: USize; paint_pending: USize; paint_confirm: USize;
        nodes: Buffer<AkLandNode>; selected: USize; wire: USize; preview: AkLandMaps;
        owner: AkEntityId; revision: U64; pan_x: I32; pan_y: I32; zoom: F32;
        drag: USize; button: U32; x: I32; y: I32; old_x: I32; old_y: I32;
        hover: AkTerrainPoint; last: AkTerrainPoint; stroke: AkTerrain; changed: Bool; erase: Bool;
        stamps: Buffer<AkVec3>; gap: F32;
        base: AkTerrain; domain: AkVec3; adjacent: Buffer<AkLandNeighbor>; exchange_seed: F32; exchange: Buffer<AkLandNode>;
        stamp_first: U64; stamp_last: U64;
    }

    fn ak_paint_default() -> AkPaintRule { return AkPaintRule(false,-32768.0,32768.0,0.0,90.0); }

    fn ak_paint_rule(s: &mut AkLandStudio, rule: AkPaintRule) -> Unit {
        s.paint_filter = rule.enabled; s.paint_low = rule.low; s.paint_high = rule.high;
        s.paint_min = rule.minimum; s.paint_max = rule.maximum;
    }

    fn ak_paint_select(s: &mut AkLandStudio, channel: USize) -> Unit {
        if channel >= 12 { return; }
        if s.layer < 12 {
            s.paint_rules[s.layer] = AkPaintRule(s.paint_filter,s.paint_low,s.paint_high,s.paint_min,s.paint_max);
        }
        s.layer = channel; s.paint_confirm = 0; s.paint_map = 0;
        let rule: AkPaintRule = s.paint_rules[channel];
        ak_paint_rule(s,rule);
    }

    fn ak_paint_begin(s: &mut AkLandStudio) -> Unit {
        s.paint_pending = 0; s.paint_start = 0; s.paint_tab = 0; s.paint_map = 0; s.paint_confirm = 0;
        s.layer = 0; s.paint_used = 0;
        for i in 0..12 { s.paint_rules[i] = ak_paint_default(); }
        ak_paint_rule(s,ak_paint_default());
    }

    fn ak_paint_limit(s: &AkLandStudio, i: USize, n: F32) -> F32 {
        if i == 0 { return ak_math_clamp(n,-32768.0,s.paint_high); }
        if i == 1 { return ak_math_clamp(n,s.paint_low,32768.0); }
        if i == 2 { return ak_math_clamp(n,0.0,s.paint_max); }
        return ak_math_clamp(n,s.paint_min,90.0);
    }

    fn ak_paint_parameter(s: &mut AkLandStudio, i: USize, n: F32) -> Bool {
        if !is_finite(n) || i >= 4 { return false; }
        let v: F32 = ak_paint_limit(&*s,i,n);
        if i == 0 { s.paint_low = v; }
        if i == 1 { s.paint_high = v; }
        if i == 2 { s.paint_min = v; }
        if i == 3 { s.paint_max = v; }
        s.paint_filter = true; s.paint_confirm = 0;
        return true;
    }

    fn ak_land_size_limit(i: USize, n: F32) -> F32 {
        let low: Array<F32,8> = array<Array<F32,8>>(1.0,4.0,0.01,-32768.0,-32768.0,1.0,0.05,15.0);
        let high: Array<F32,8> = array<Array<F32,8>>(16384.0,4095.0,100.0,32768.0,32768.0,64.0,128.0,85.0);
        if i >= 8 || !is_finite(n) { return 0.0; }
        let v: F32 = ak_math_clamp(n,low[i],high[i]);
        if i == 1 || i == 5 { return floor(v+0.5); }
        return v;
    }

    fn ak_land_init(s: &mut AkLandStudio) -> Unit {
        if s.initialized { return; }
        s.initialized = true;
        s.dimensions = array<Array<F32,8>>(64.0,64.0,1.0,0.0,128.0,16.0,1.5,50.0);
        s.height_auto = true; s.gully_size = 1.0;
        s.values = array<Array<F32,17>>(3.0,0.7,0.35,0.24,0.0,120.0,38.0,-32768.0,32768.0,0.65,1.35,64.0,64.0,10.0,17.0,0.0,0.0);
        ak_paint_begin(s); s.zoom = 1.0;
    }

    fn ak_land_abort(s: &mut AkLandStudio) -> Unit {
        if s.drag == 2 && s.selected != 0 && s.selected <= len(&s.nodes) {
            s.nodes[s.selected-1].x = s.old_x; s.nodes[s.selected-1].y = s.old_y;
        }
        if s.drag == 3 { s.pan_x = s.old_x; s.pan_y = s.old_y; }
        if s.drag == 6 { s.gully_size = s.gully_start; s.button = 0; }
        s.stroke = zero<AkTerrain>(); s.drag = 0; s.wire = 0; s.changed = false;
        for i in 0..len(&s.adjacent) { s.adjacent[i].stroke = zero<AkTerrain>(); }
        resize(&mut s.stamps,0); s.hover = zero<AkTerrainPoint>(); s.last = zero<AkTerrainPoint>();
    }

    fn ak_land_limit(s: &AkLandStudio, i: USize, n: F32) -> F32 {
        if i >= 17 || !is_finite(n) { return 0.0; }
        if i >= 15 {
            if s.selected == 0 || s.selected > len(&s.nodes) { return 0.0; }
            let k: USize = s.nodes[s.selected-1].kind;
            let v: F32 = ak_math_clamp(n,ak_land_node_limit(k,i == 16,false),ak_land_node_limit(k,i == 16,true));
            if ak_land_integer(k,i == 16) { return floor(v+0.5); }
            return v;
        }
        let low: Array<F32,15> = array<Array<F32,15>>(0.05,0.001,0.0,0.05,-32768.0,1.0,0.0,-32768.0,-32768.0,0.01,0.01,1.0,4.0,0.0,0.0);
        let high: Array<F32,15> = array<Array<F32,15>>(8192.0,100.0,1.0,2.0,32768.0,4096.0,90.0,32768.0,32768.0,100.0,100.0,16384.0,256.0,8192.0,16777215.0);
        let v: F32 = ak_math_clamp(n,low[i],high[i]);
        if i == 5 || i == 12 || i == 14 { return floor(v+0.5); }
        if i == 7 || i == 9 { return ak_geo_min_scalar(v,s.values[i+1]); }
        if i == 8 || i == 10 { return ak_geo_max_scalar(v,s.values[i-1]); }
        return v;
    }

    fn ak_land_select_node(s: &mut AkLandStudio, id: USize) -> Unit {
        if id == 0 || id > len(&s.nodes) { s.selected = 0; return; }
        s.selected = id;
        s.values[15] = s.nodes[id-1].amount;
        s.values[16] = s.nodes[id-1].detail;
    }

    fn ak_land_default_graph(s: &mut AkLandStudio) -> Unit {
        resize(&mut s.nodes,0);
        push(&mut s.nodes,AkLandNode(1,0,0,3.8,6.0,12,16));
        push(&mut s.nodes,AkLandNode(2,0,0,5.0,4.0,12,141));
        push(&mut s.nodes,AkLandNode(3,1,2,0.32,0.0,158,43));
        push(&mut s.nodes,AkLandNode(6,3,0,5.0,0.035,304,43));
        push(&mut s.nodes,AkLandNode(12,4,0,s.values[13],0.0,450,16));
        push(&mut s.nodes,AkLandNode(9,4,0,0.19,0.4,450,141));
        push(&mut s.nodes,AkLandNode(13,6,0,0.92,1.0,596,141));
        s.wire = 0; s.pan_x = 0; s.pan_y = 0; s.zoom = 1.0;
        ak_land_select_node(s,5);
    }

    // Keep an independent graph copy when changing tiles or trying a recipe.
    fn ak_land_copy_graph(s: &mut AkLandStudio) -> Unit {
        s.exchange_seed = s.values[14];
        resize(&mut s.exchange,len(&s.nodes));
        for i in 0..len(&s.nodes) { s.exchange[i] = s.nodes[i]; }
    }

    fn ak_land_swap_graph(s: &mut AkLandStudio) -> Bool {
        if len(&s.exchange) == 0 { return false; }
        let mut saved: Buffer<AkLandNode> = buffer<AkLandNode>(len(&s.exchange));
        for i in 0..len(&s.exchange) { saved[i] = s.exchange[i]; }
        let seed: F32 = s.exchange_seed;
        ak_land_copy_graph(s);
        s.values[14] = seed; s.nodes = move saved;
        s.wire = 0;
        ak_land_select_node(s,1);
        ak_land_preview(s);
        let output: USize = s.preview.height;
        if output > 0 { ak_land_select_node(s,output); }
        return true;
    }

    fn ak_land_valley(s: &mut AkLandStudio) -> Unit {
        ak_land_copy_graph(s);
        resize(&mut s.nodes,0);
        push(&mut s.nodes,AkLandNode(1,0,0,2.4,5.0,0,0));
        push(&mut s.nodes,AkLandNode(2,0,0,4.0,4.0,0,112));
        push(&mut s.nodes,AkLandNode(3,1,2,0.37,0.05,135,0));
        push(&mut s.nodes,AkLandNode(36,3,0,18.0,0.7,270,0));
        push(&mut s.nodes,AkLandNode(47,4,0,0.34,0.62,405,112));
        push(&mut s.nodes,AkLandNode(49,4,5,4.0,0.145,540,0));
        push(&mut s.nodes,AkLandNode(12,6,0,16.0,0.0,675,0));
        push(&mut s.nodes,AkLandNode(48,5,0,4.0,0.85,540,112));
        push(&mut s.nodes,AkLandNode(13,8,0,1.0,2.0,675,112));
        push(&mut s.nodes,AkLandNode(9,6,0,0.18,0.38,540,224));
        push(&mut s.nodes,AkLandNode(13,10,0,1.0,1.0,675,224));
        push(&mut s.nodes,AkLandNode(17,6,0,0.49,0.82,270,336));
        push(&mut s.nodes,AkLandNode(24,12,10,1.0,0.0,405,336));
        push(&mut s.nodes,AkLandNode(43,13,5,4.0,0.3,540,336));
        push(&mut s.nodes,AkLandNode(53,14,0,0.19,400.0,675,336));
        push(&mut s.nodes,AkLandNode(42,14,0,8.0,0.56,675,448));
        push(&mut s.nodes,AkLandNode(54,16,0,0.3,80.0,810,448));
        s.wire = 0;
        ak_land_select_node(s,7);
        ak_land_preview(s);
    }

    // Expand a copied biome into editable branches. Remap links without changing
    // existing node numbers (the noise seed depends on their position).
    fn ak_land_biome(s: &mut AkLandStudio) -> Bool {
        let mask: USize = s.selected;
        let size: USize = len(&s.nodes);
        let other: USize = len(&s.exchange);
        if other == 0 || size+other+3 > 192 || mask == 0 || mask > size || !s.preview.ready[mask] ||
            !ak_land_compatible(4,s.nodes[mask-1].kind) || s.preview.height == 0 { return false; }
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if !ak_land_order(&s.exchange,&mut order) { return false; }
        let mut base: I32 = -8192;
        let mut left: I32 = 8192;
        let mut top: I32 = 8192;
        let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(size+other);
        for i in 0..size {
            nodes[i] = s.nodes[i];
            if nodes[i].y > base { base = nodes[i].y; }
        }
        for i in 0..other {
            if s.exchange[i].x < left { left = s.exchange[i].x; }
            if s.exchange[i].y < top { top = s.exchange[i].y; }
        }
        let mut donor: USize = 0;
        for i in 0..other {
            let mut n: AkLandNode = s.exchange[i];
            n.x = n.x-left; n.y = n.y-top+base+144;
            if n.a != 0 { n.a = n.a+size; }
            if n.b != 0 { n.b = n.b+size; }
            if n.kind == 12 {
                if n.a == 0 { return false; }
                donor = size+i+1;
                n.kind = 4; n.b = mask; n.amount = 1.0; n.detail = 0.0;
            }
            nodes[size+i] = n;
        }
        if donor == 0 { return false; }
        let inverse: USize = size+other+1;
        push(&mut nodes,AkLandNode(20,mask,0,1.0,0.0,s.nodes[mask-1].x+135,base+16));
        for i in 0..size+other {
            let n: AkLandNode = nodes[i];
            if !ak_land_output(n.kind) || n.a == 0 { continue; }
            let mut weight: USize = inverse;
            if i >= size { weight = mask; }
            push(&mut nodes,AkLandNode(4,n.a,weight,1.0,0.0,n.x,n.y));
            if n.kind == 12 {
                let multiplied: USize = len(&nodes);
                push(&mut nodes,AkLandNode(31,multiplied,donor,1.0,0.0,n.x+135,n.y));
                nodes[i].x = nodes[i].x+135;
            }
            let link: USize = len(&nodes);
            nodes[i].a = link; nodes[i].x = nodes[i].x+135;
        }
        if !ak_land_order(&nodes,&mut order) { return false; }
        let height: USize = s.preview.height;
        s.nodes = move nodes; s.wire = 0;
        ak_land_select_node(s,height); ak_land_preview(s);
        return true;
    }

    fn ak_land_recipe(s: &mut AkLandStudio, coast: Bool) -> Unit {
        ak_land_copy_graph(s);
        resize(&mut s.nodes,0);
        push(&mut s.nodes,AkLandNode(1,0,0,3.8,6.0,0,0));
        push(&mut s.nodes,AkLandNode(2,0,0,6.0,5.0,0,112));
        push(&mut s.nodes,AkLandNode(3,1,2,0.36,0.07,135,0));
        if coast {
            push(&mut s.nodes,AkLandNode(16,0,0,0.69,0.74,135,112));
            push(&mut s.nodes,AkLandNode(4,3,4,0.85,0.05,270,0));
        } else {
            push(&mut s.nodes,AkLandNode(15,0,0,4.0,0.95,135,112));
            push(&mut s.nodes,AkLandNode(24,3,4,0.36,0.09,270,0));
        }
        push(&mut s.nodes,AkLandNode(6,5,0,5.0,0.024,405,0));
        let mut relief: F32 = 23.0;
        if coast { relief = 12.0; }
        push(&mut s.nodes,AkLandNode(12,6,0,relief,0.0,540,0));
        push(&mut s.nodes,AkLandNode(9,6,0,0.24,0.36,405,112));
        push(&mut s.nodes,AkLandNode(13,8,0,0.92,1.0,540,112));
        if coast {
            push(&mut s.nodes,AkLandNode(17,6,0,0.22,0.54,405,224));
            push(&mut s.nodes,AkLandNode(13,10,0,1.0,2.0,540,224));
        } else {
            push(&mut s.nodes,AkLandNode(17,6,0,0.68,1.0,405,224));
            push(&mut s.nodes,AkLandNode(13,10,0,0.95,3.0,540,224));
        }
        push(&mut s.nodes,AkLandNode(17,6,0,0.55,0.77,405,336));
        push(&mut s.nodes,AkLandNode(24,12,8,1.0,0.0,540,336));
        push(&mut s.nodes,AkLandNode(14,13,0,0.18,160.0,675,336));
        s.wire = 0;
        ak_land_select_node(s,7);
        ak_land_preview(s);
    }

    fn ak_land_link(s: &mut AkLandStudio, source: USize, dest: USize, port: USize) -> Bool {
        if dest == 0 || dest > len(&s.nodes) || source > len(&s.nodes) || port >= ak_land_ports(s.nodes[dest-1].kind) { return false; }
        let old: AkLandNode = s.nodes[dest-1];
        if port == 0 { s.nodes[dest-1].a = source; } else { s.nodes[dest-1].b = source; }
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if !ak_land_order(&s.nodes,&mut order) { s.nodes[dest-1] = old; return false; }
        return true;
    }

    fn ak_land_add_node(s: &mut AkLandStudio, kind: USize, x: I32, y: I32) -> Bool {
        if kind == 0 || kind > 136 || len(&s.nodes) >= 192 { return false; }
        let defaults: Array<F32,71> = array<Array<F32,71>>(0.0,4.0,5.0,0.5,1.0,8.0,6.0,2.0,1.0,0.22,1.6,0.08,14.0,1.0,0.55,
            8.0,0.62,0.28,8.0,8.0,1.0,1.5,1.0,1.0,0.5,0.46,0.5,
            0.5,0.0,45.0,0.0,0.6,0.8,1.0,0.48,0.52,12.0,12.0,22.0,3.0,3.0,0.6,6.0,4.0,12.0,0.02,0.5,0.45,5.0,3.0,0.15,0.7,3.0,0.25,0.45,
            0.5,3.0,12.0,0.8,2.0,4.0,2.0,3.0,0.15,0.05,1.0,1.0,0.5,60.0,10.0,1.0);
        let details: Array<F32,71> = array<Array<F32,71>>(0.0,5.0,4.0,0.0,0.0,0.15,0.035,0.75,0.0,0.35,0.0,0.6,0.0,1.0,120.0,
            0.8,0.52,0.72,0.01,0.01,0.0,0.0,0.0,0.0,0.0,0.08,0.16,
            0.0,0.0,1.0,1.0,0.0,0.0,0.0,0.12,0.12,0.65,0.65,0.45,1.0,1.0,0.5,0.6,0.3,0.8,0.1,1.0,0.55,0.8,0.035,0.2,0.7,0.6,320.0,64.0,
            0.5,0.01,0.01,1.2,1.5,0.55,0.45,0.5,0.3,0.0,0.0,1.0,0.7,0.8,0.0,1.0);
        let mut input: USize = 0;
        if ak_land_ports(kind) > 0 && s.selected != 0 && s.selected <= len(&s.nodes) && ak_world_port(kind,s.nodes[s.selected-1].kind,false) { input = s.selected; }
        if kind == 12 || kind == 81 || kind == 125 {
            for i in 0..len(&s.nodes) { if s.nodes[i].kind == kind { ak_land_select_node(s,i+1); return false; } }
        }
        if kind >= 71 {
            let mut detail_: F32 = ak_world_detail_default(kind);
            if kind == 81 { detail_ = s.values[14]; if input == 0 { input = s.preview.height; } }
            if kind == 71 && input == 0 { input = s.preview.height; }
            push(&mut s.nodes,AkLandNode(kind,input,0,ak_world_amount_default(kind),detail_,x,y));
        } else { push(&mut s.nodes,AkLandNode(kind,input,0,defaults[kind],details[kind],x,y)); }
        let id: USize = len(&s.nodes);
        ak_land_select_node(s,id); s.wire = 0;
        return true;
    }

    fn ak_land_remove_node(s: &mut AkLandStudio) -> Unit {
        let id: USize = s.selected;
        if id == 0 || id > len(&s.nodes) { return; }
        for i in id..len(&s.nodes) { s.nodes[i-1] = s.nodes[i]; }
        let count: USize = len(&s.nodes)-1; resize(&mut s.nodes,count);
        for i in 0..len(&s.nodes) {
            let n: &mut AkLandNode = &mut s.nodes[i];
            if n.a == id { n.a = 0; } else if n.a > id { n.a = n.a-1; }
            if n.b == id { n.b = 0; } else if n.b > id { n.b = n.b-1; }
        }
        s.selected = 0; s.wire = 0;
    }

    fn ak_land_filter(data: &mut Buffer<F32>, off: USize, side: USize, node: AkLandNode, tmp: &mut Buffer<F32>) -> Unit {
        let count: USize = side*side;
        let mut adjacent: Array<USize,4> = zero<Array<USize,4>>();
        for pass_ in 0..cast<USize>(node.amount) {
            for i in 0..count { tmp[i] = data[off+i]; }
            for i in 0..count {
                let v: F32 = data[off+i];
                adjacent[0] = i; adjacent[1] = i; adjacent[2] = i; adjacent[3] = i;
                if i%side != 0 { adjacent[0] = i-1; }
                if i%side+1 < side { adjacent[1] = i+1; }
                if i >= side { adjacent[2] = i-side; }
                if i+side < count { adjacent[3] = i+side; }
                for j in 0..4 {
                    let k: USize = adjacent[j];
                    let delta: F32 = v-data[off+k];
                    if node.kind == 7 { tmp[i] = tmp[i]-0.25*node.detail*delta; }
                    else if delta > node.detail {
                        let transfer: F32 = (delta-node.detail)*0.125;
                        tmp[i] = tmp[i]-transfer;
                        tmp[k] = tmp[k]+transfer;
                    }
                }
            }
            for i in 0..count { data[off+i] = ak_math_saturate(tmp[i]); }
        }
    }

    fn ak_land_ramp(x: F32) -> F32 {
        let q: F32 = ak_math_saturate(x);
        return q*q*(3.0-2.0*q);
    }

    // World-space Voronoi edge distance. The two nearest seeds are shared
    // by adjacent tiles, including at negative integer coordinates.
    fn ak_land_cells(u: F32, v: F32, seed: U32, jitter: F32) -> F32 {
        let col: I32 = cast<I32>(floor(u));
        let row: I32 = cast<I32>(floor(v));
        let mut near_: F32 = 100.0;
        let mut next: F32 = 100.0;
        for i in 0..9 {
            let x: I32 = col+cast<I32>(i%3)-1;
            let z: I32 = row+cast<I32>(i/3)-1;
            let dx: F32 = cast<F32>(x)+0.5+jitter*(ak_shader_hash(x,z,seed)-0.5)-u;
            let dz: F32 = cast<F32>(z)+0.5+jitter*(ak_shader_hash(x,z,seed ^ U32(6031))-0.5)-v;
            let d: F32 = dx*dx+dz*dz;
            if d < near_ { next = near_; near_ = d; }
            else if d < next { next = d; }
        }
        return 1.0-ak_land_ramp((sqrt(next)-sqrt(near_))*2.7);
    }

    // D8 drainage and conservative water/sediment transfer. Each pass reads the old
    // surface, then commits the fluxes, so traversal order cannot steer the channels.
    fn ak_land_water(m: &mut Buffer<F32>, off: USize, side: USize, n: AkLandNode) -> Unit {
        let count: USize = side*side;
        let mut water: Buffer<F32> = buffer<F32>(count);
        let mut sediment: Buffer<F32> = buffer<F32>(count);
        let mut flow: Buffer<F32> = buffer<F32>(count);
        let mut carried: Buffer<F32> = buffer<F32>(count);
        let mut change: Buffer<F32> = buffer<F32>(count);
        let mut sum: Buffer<F32> = buffer<F32>(count);
        let steps: USize = cast<USize>(n.amount);
        for pass_ in 0..steps {
            for i in 0..count {
                water[i] = water[i]+0.003*(0.1+n.detail);
                flow[i] = 0.0; carried[i] = 0.0; change[i] = 0.0;
            }
            for i in 0..count {
                let x: USize = i%side;
                let z: USize = i/side;
                let h: F32 = m[off+i]+water[i];
                let mut dest: USize = i;
                let mut drop: F32 = 0.0;
                for k in 0..9 {
                    let u: USize = x+k%3;
                    let v: USize = z+k/3;
                    if u == 0 || u > side || v == 0 || v > side || k == 4 { continue; }
                    let j: USize = (v-1)*side+(u-1);
                    let mut slope: F32 = h-m[off+j]-water[j];
                    if k%2 == 0 { slope = slope*0.7071068; }
                    if slope > drop { drop = slope; dest = j; }
                }
                let flux: F32 = ak_geo_min_scalar(water[i]*0.85,drop*0.5);
                let capacity: F32 = ak_geo_min_scalar(0.012,flux*drop*14.0);
                let mut delta: F32 = (sediment[i]-capacity)*0.45;
                delta = ak_math_clamp(delta,-ak_geo_min_scalar(m[off+i],drop*0.2),1.0-m[off+i]);
                change[i] = delta;
                let particles: F32 = sediment[i]-delta;
                let moved: F32 = particles*flux/water[i];
                flow[dest] = flow[dest]+flux;
                flow[i] = flow[i]+water[i]-flux;
                carried[dest] = carried[dest]+moved;
                carried[i] = carried[i]+particles-moved;
                if n.kind == 38 { sum[i] = sum[i]+flux; }
                else if n.kind == 37 { sum[i] = sum[i]+ak_geo_max_scalar(0.0,delta); }
            }
            for i in 0..count {
                water[i] = flow[i]*0.78;
                sediment[i] = ak_geo_max_scalar(0.0,carried[i]);
                m[off+i] = ak_math_saturate(m[off+i]+change[i]);
            }
        }
        for i in 0..count {
            if n.kind == 36 { m[off+i] = ak_math_saturate(m[off+i]+sediment[i]); }
            if n.kind == 37 { m[off+i] = ak_math_saturate((sum[i]+sediment[i])*80.0); }
            if n.kind == 38 { m[off+i] = ak_math_saturate(sum[i]*(20.0+120.0*n.detail)/n.amount); }
        }
    }

    fn ak_land_grow(m: &mut Buffer<F32>, off: USize, a: USize, side: USize, n: AkLandNode,
                    scratch: &mut Buffer<F32>, seed: U32) -> Unit {
        let count: USize = side*side;
        if n.kind == 42 {
            for i in 0..count {
                let r: F32 = ak_shader_hash(cast<I32>(i%side),cast<I32>(i/side),seed);
                m[off+i] = 0.0;
                if r < 0.055*m[a+i] { m[off+i] = 1.0; }
            }
        }
        for step in 0..cast<USize>(n.amount) {
            for i in 0..count {
                let mut v: F32 = m[off+i];
                for j in 0..9 {
                    let x: USize = i%side+j%3;
                    let z: USize = i/side+j/3;
                    if x == 0 || x > side || z == 0 || z > side { continue; }
                    let val: F32 = m[off+(z-1)*side+(x-1)];
                    if n.kind == 40 { v = ak_geo_min_scalar(v,val); }
                    else { v = ak_geo_max_scalar(v,val); }
                }
                if n.kind == 42 {
                    let chance: F32 = v*n.detail*m[a+i];
                    let r: F32 = ak_shader_hash(cast<I32>(i%side),cast<I32>(i/side),seed ^ cast<U32>(1+step*79));
                    v = m[off+i];
                    if r < chance { v = ak_geo_max_scalar(v,m[a+i]); }
                }
                scratch[i] = v;
            }
            for i in 0..count { m[off+i] = scratch[i]; }
        }
        if n.kind != 42 {
            for i in 0..count { m[off+i] = ak_math_lerp(m[a+i],m[off+i],n.detail); }
        }
    }

    // Least-cost traversal across the tile. The end constraints remain exact even at opposite corners.
    fn ak_land_route(m: &mut Buffer<F32>, off: USize, a: USize, side: USize, n: AkLandNode) -> Unit {
        let edge: USize = side-1;
        let src: USize = cast<USize>(floor(n.amount*cast<F32>(edge)+0.5));
        let end: USize = cast<USize>(floor(n.detail*cast<F32>(edge)+0.5));
        let mut cost: Buffer<F32> = buffer<F32>(side*side);
        let mut previous: Buffer<USize> = buffer<USize>(side*side);
        for z in 0..side { cost[z*side] = 1.0e20; }
        cost[src*side] = 0.0;
        for x in 1..side {
            for z in 0..side {
                let i: USize = z*side+x;
                cost[i] = 1.0e20;
                for dz in 0..3 {
                    if z+dz == 0 || z+dz > side { continue; }
                    let j: USize = (z+dz-1)*side+x-1;
                    let d: F32 = abs(m[a+i]-m[a+j]);
                    let mut price: F32 = cost[j]+1.0+120.0*d+500.0*d*d;
                    if dz != 1 { price = price+0.4142; }
                    if price < cost[i] { cost[i] = price; previous[i] = j; }
                }
            }
        }
        let mut point: USize = end*side+edge;
        for i in 0..side*side { m[off+i] = 0.0; }
        for x in 0..side { m[off+point] = 1.0; point = previous[point]; }
    }

    fn ak_land_catmull(a: F32, b: F32, c: F32, d: F32, t: F32) -> F32 {
        return ak_math_saturate(b+0.5*t*((c-a)+t*((2.0*a-5.0*b+4.0*c-d)+t*(3.0*(b-c)+d-a))));
    }

    fn ak_land_spline(m: &mut Buffer<F32>, off: USize, side: USize, nodes: &Buffer<AkLandNode>, id: USize) -> Unit {
        let mut points: Buffer<AkLandNode> = buffer<AkLandNode>(0);
        let mut j: USize = id;
        while j > 0 && len(&points) < len(nodes) {
            let item: AkLandNode = nodes[j-1];
            push(&mut points,item); j = item.a;
        }
        let edge: F32 = cast<F32>(side-1);
        let steps: USize = side*3;
        for k in 0..len(&points) {
            let b: AkLandNode = points[k];
            let mut a: AkLandNode = b; let mut c: AkLandNode = b;
            if k > 0 { a = points[k-1]; }
            if k+1 < len(&points) { c = points[k+1]; } else { a = b; }
            let mut d: AkLandNode = c;
            if k+2 < len(&points) { d = points[k+2]; }
            for i in 0..steps+1 {
                let t: F32 = cast<F32>(i)/cast<F32>(steps);
                let x: USize = cast<USize>(floor(ak_land_catmull(a.amount,b.amount,c.amount,d.amount,t)*edge+0.5));
                let z: USize = cast<USize>(floor(ak_land_catmull(a.detail,b.detail,c.detail,d.detail,t)*edge+0.5));
                m[off+z*side+x] = 1.0;
                if k+1 == len(&points) { break; }
            }
        }
    }

    // Two chamfer scans keep the nearest centreline sample as well as its distance.
    fn ak_land_distance(m: &mut Buffer<F32>, off: USize, a: USize, b: USize, side: USize, n: AkLandNode,
                        distance: &mut Buffer<F32>) -> Unit {
        let count: USize = side*side;
        let mut nearest: Buffer<USize> = buffer<USize>(count);
        let mut source: USize = a;
        let mut threshold: F32 = 0.5;
        if n.kind == 43 || n.kind == 49 { source = b; }
        if n.kind == 43 { threshold = n.detail; }
        for i in 0..count {
            distance[i] = 100000.0;
            if m[source+i] >= threshold { distance[i] = 0.0; }
            nearest[i] = i;
        }
        for k in 0..2 {
            for at in 0..count {
                let mut i: USize = at;
                if k == 1 { i = count-1-at; }
                if distance[i] == 0.0 { continue; }
                for j in 0..4 {
                    let mut dir: USize = j;
                    if k == 1 { dir = 8-j; }
                    let x: USize = i%side+dir%3;
                    let z: USize = i/side+dir/3;
                    if x == 0 || x > side || z == 0 || z > side { continue; }
                    let from_: USize = (z-1)*side+(x-1);
                    let mut d: F32 = distance[from_]+1.0;
                    if dir%2 == 0 { d = distance[from_]+1.414214; }
                    if d < distance[i] { nearest[i] = nearest[from_]; distance[i] = d; }
                }
            }
        }
        for i in 0..count {
            let d: F32 = distance[i]/n.amount;
            if n.kind == 43 { m[off+i] = m[a+i]*ak_land_ramp(d); }
            else if n.kind == 49 {
                let target: F32 = m[a+nearest[i]]-n.detail;
                m[off+i] = ak_math_saturate(ak_math_lerp(m[a+i],target,ak_land_ramp((1.0-d)*1.5)));
            } else { m[off+i] = ak_land_ramp((1.0-d)/n.detail); }
        }
    }

    fn ak_land_extended(m: &mut Buffer<F32>, off: USize, side: USize, nodes: &Buffer<AkLandNode>, id: USize,
                        domain: AkVec3, salt: U32, tmp: &mut Buffer<F32>) -> Unit {
        let n: AkLandNode = nodes[id-1];
        let k: USize = n.kind;
        let count: USize = side*side;
        let a: USize = n.a*count; let b: USize = n.b*count;
        if k == 55 {
            let edge: F32 = cast<F32>(side-1);
            let u: F32 = n.amount-domain.x; let v: F32 = n.detail-domain.z;
            if u >= 0.0 && u <= 1.0 && v >= 0.0 && v <= 1.0 {
                m[off+ak_path_cell(AkVec3(u*edge,0.0,v*edge),side)] = 1.0;
            }
            return;
        }
        if k == 56 || k == 57 || k == 59 { ak_path_objects(m,off,side,n,tmp); return; }
        if k >= 60 && k <= 62 { ak_path_network(m,off,side,n); return; }
        if k == 63 {
            let radius: F32 = ak_geo_max_scalar(1.0,n.amount*cast<F32>(side-1));
            ak_land_distance(m,off,a,0,side,AkLandNode(48,0,0,radius,ak_geo_max_scalar(0.001,1.0-n.detail),0,0),tmp);
            return;
        }
        if k == 68 {
            let dim: USize = cast<USize>(ceil(sqrt(n.amount)));
            let scale: F32 = cast<F32>(side-1)/cast<F32>(dim);
            let tile: U32 = salt ^ cast<U32>(floor(ak_shader_hash(cast<I32>(floor(domain.x)),cast<I32>(floor(domain.z)),salt)*16777215.0));
            for j in 0..cast<USize>(n.amount) {
                let x: I32 = cast<I32>(j%dim); let z: I32 = cast<I32>(j/dim);
                let px: F32 = (cast<F32>(x)+0.5+(ak_shader_hash(x,z,tile)-0.5)*n.detail)*scale;
                let pz: F32 = (cast<F32>(z)+0.5+(ak_shader_hash(z,x,tile ^ U32(989))-0.5)*n.detail)*scale;
                m[off+ak_path_cell(AkVec3(px,0.0,pz),side)] = 1.0;
            }
            return;
        }
        if k == 47 { ak_land_route(m,off,a,side,n); return; }
        if k == 50 || k == 51 { ak_land_spline(m,off,side,nodes,id); return; }
        if k == 43 || k == 48 || k == 49 || k == 52 { ak_land_distance(m,off,a,b,side,n,tmp); return; }
        let mut lo: F32 = 1.0; let mut hi: F32 = 0.0;
        if k == 30 {
            for i in 0..count { lo = ak_geo_min_scalar(lo,m[a+i]); hi = ak_geo_max_scalar(hi,m[a+i]); }
        }
        let scale: F32 = cast<F32>(side-1);
        let dx: F32 = cos(n.amount*0.01745329252);
        let dz: F32 = sin(n.amount*0.01745329252);
        for i in 0..count {
            let x: USize = i%side; let z: USize = i/side;
            let u: F32 = cast<F32>(x)/scale; let v: F32 = cast<F32>(z)/scale;
            let h: F32 = m[a+i]; let g: F32 = m[b+i];
            let mut value: F32 = h;
            if k == 27 { value = n.amount+n.detail*(ak_shader_noise((u+domain.x)*scale,(v+domain.z)*scale,salt)-0.5); }
            if k == 28 { value = 0.5+n.detail+(u+domain.x-0.5)*dx+(v+domain.z-0.5)*dz; }
            if k == 29 {
                let mut sx: F32 = 0.0; let mut sz: F32 = 0.0;
                if x > 0 { sx = m[a+i-1]-h; } if x+1 < side { sx = sx+h-m[a+i+1]; }
                if z > 0 { sz = m[a+i-side]-h; } if z+1 < side { sz = sz+h-m[a+i+side]; }
                value = (sx*dx+sz*dz)*n.detail*scale*0.5;
            }
            if k == 30 { value = ak_math_lerp(n.amount,n.detail,(h-lo)/ak_geo_max_scalar(hi-lo,0.000001)); }
            if k == 31 { value = h+g*n.amount+n.detail; }
            if k == 32 {
                let mut mixed: F32 = 2.0*h*g;
                if h > 0.5 { mixed = 1.0-2.0*(1.0-h)*(1.0-g); }
                value = ak_math_lerp(h,mixed,n.amount)+n.detail;
            }
            if k == 33 { value = abs(h-g)*n.amount+n.detail; }
            if k == 34 { value = ak_math_lerp(n.amount,h,ak_land_ramp(abs(h-n.amount)/n.detail)); }
            if k == 35 { value = h+n.detail*ak_land_ramp(0.5+(h-n.amount)/0.025); }
            if k == 41 {
                let t: F32 = (h-n.amount)*3.2; let rain: F32 = (g-n.detail)*3.2;
                value = exp(-t*t-rain*rain);
            }
            if k == 44 {
                let px: F32 = (u+domain.x)*n.amount; let pz: F32 = (v+domain.z)*n.amount;
                let gx: I32 = cast<I32>(floor(px)); let gz: I32 = cast<I32>(floor(pz));
                let mut d: F32 = 1.0;
                for q in 0..9 {
                    let ix: I32 = gx+cast<I32>(q%3)-1; let iz: I32 = gz+cast<I32>(q/3)-1;
                    let rx: F32 = cast<F32>(ix)+0.5+n.detail*(ak_shader_hash(ix,iz,salt)-0.5)-px;
                    let rz: F32 = cast<F32>(iz)+0.5+n.detail*(ak_shader_hash(iz,ix,salt ^ U32(129))-0.5)-pz;
                    d = ak_geo_min_scalar(d,rx*rx+rz*rz);
                }
                value = ak_land_ramp(1.0-sqrt(d)*2.8);
            }
            if k == 45 {
                let margin: F32 = ak_geo_min_scalar(ak_geo_min_scalar(u,1.0-u),ak_geo_min_scalar(v,1.0-v));
                value = h*ak_land_ramp((margin-n.amount)/n.detail);
            }
            if k == 46 { value = ak_math_lerp(h,n.amount,g*n.detail); }
            if k == 58 { value = h*ak_math_lerp(n.amount,n.detail,ak_shader_hash(cast<I32>(x),cast<I32>(z),salt)); }
            if k == 64 {
                let px: F32 = u-n.amount; let pz: F32 = v-n.detail;
                value = 0.0;
                if px >= 0.0 && pz >= 0.0 && px <= 1.0 && pz <= 1.0 {
                    value = m[a+ak_path_cell(AkVec3(px*scale,0.0,pz*scale),side)];
                }
            }
            if k == 65 { value = ak_math_lerp(h,h/ak_geo_max_scalar(0.00001,g),n.amount)+n.detail; }
            if k == 66 { value = h*n.amount/ak_geo_max_scalar(0.00001,h*n.amount+g*n.detail); }
            if k == 67 {
                let prev: AkLandNode = nodes[n.b-1];
                value = n.detail;
                if prev.kind == 67 && prev.a == n.a {
                    let t: F32 = ak_math_saturate((h-prev.amount)/ak_geo_max_scalar(0.000001,n.amount-prev.amount));
                    value = ak_math_lerp(g,n.detail,t);
                }
            }
            if k == 53 || k == 54 { value = (h-n.amount)/ak_geo_max_scalar(0.001,1.0-n.amount); }
            m[off+i] = ak_math_saturate(value);
        }
        if k >= 36 && k <= 38 { ak_land_water(m,off,side,n); }
        if k == 39 || k == 40 || k == 42 { ak_land_grow(m,off,a,side,n,tmp,salt); }
    }

    fn ak_land_evaluate(nodes: &Buffer<AkLandNode>, cells: USize, seed: U32, domain: AkVec3) -> AkLandMaps {
        let empty: AkTerrain = zero<AkTerrain>();
        return ak_land_sample_graph(nodes,cells,seed,domain,&empty);
    }

    fn ak_land_base_value(t: &AkTerrain, n: AkLandNode, at: USize) -> F32 {
        if n.kind == 69 { return ak_math_saturate(0.5+(t.heights[at]-n.detail)/n.amount); }
        return n.amount*ak_land_mask_weight(t,at,cast<USize>(n.detail));
    }

    fn ak_land_sample_graph(nodes: &Buffer<AkLandNode>, cells: USize, seed: U32, domain: AkVec3, base: &AkTerrain) -> AkLandMaps {
        return ak_land_sample_stamp(nodes,cells,seed,domain,base,zero<AkVec3>(),0.0,false);
    }

    fn ak_land_spot(nodes: &Buffer<AkLandNode>, n: AkLandNode) -> Bool {
        return n.kind == 63 && n.a > 0 && n.a <= len(nodes) && nodes[n.a-1].kind == 55;
    }

    fn ak_land_stamp_distance(dx: F32, dz: F32, square: Bool) -> F32 {
        if square { return ak_geo_max_scalar(abs(dx),abs(dz)); }
        return sqrt(dx*dx+dz*dz);
    }

    fn ak_land_falloff(distance: F32, hardness: F32) -> F32 {
        if distance >= 1.0 { return 0.0; }
        return ak_land_ramp((1.0-distance)/ak_geo_max_scalar(0.00001,1.0-hardness));
    }

    fn ak_land_sample_stamp(nodes: &Buffer<AkLandNode>, cells: USize, seed: U32, domain: AkVec3, base: &AkTerrain,
        stamp: AkVec3, hardness: F32, square: Bool) -> AkLandMaps {
        let mut result: AkLandMaps = zero<AkLandMaps>();
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if cells < 4 || cells > 256 || !ak_land_order(nodes,&mut order) { return move result; }
        let side: USize = cells+1;
        let count: USize = side*side;
        result.side = side;
        resize(&mut result.data,(len(nodes)+1)*count);
        let mut tmp: Buffer<F32> = buffer<F32>(count);
        for index in 0..len(nodes) {
            let id: USize = order[index]+1;
            let n: AkLandNode = nodes[id-1];
            let k: USize = n.kind;
            if (ak_land_ports(k) > 0 && !result.ready[n.a] && !(k == 131 && n.a == 0) && !(k == 119 && n.a == 0 && base.cells > 0 && len(&base.heights) == (base.cells+1)*(base.cells+1))) || (ak_land_ports(k) > 1 && !result.ready[n.b] &&
                !((k == 78 || k == 89 || k == 121 || k == 123 || k == 126 || k == 129) && n.b == 0)) { continue; }
            if k >= 71 {
                ak_land_world_map(&mut result.data,nodes,id,side,domain,base,seed);
                result.ready[id] = true; continue;
            }
            let off: USize = id*count;
            let a: USize = n.a*count;
            let b: USize = n.b*count;
            let salt: U32 = seed ^ wrapping_mul(cast<U32>(id),U32(0x9e3779b9));
            if stamp.y > 0.0 && ak_land_spot(nodes,n) {
                for i in 0..count {
                    let dx: F32 = cast<F32>(i%side)-stamp.x;
                    let dz: F32 = cast<F32>(i/side)-stamp.z;
                    result.data[off+i] = ak_land_falloff(ak_land_stamp_distance(dx,dz,square)/stamp.y,hardness);
                }
                result.ready[id] = true; continue;
            }
            if k == 69 || k == 70 {
                if !ak_terrain_valid(base.cells,base.span) || len(&base.heights) != (base.cells+1)*(base.cells+1) { continue; }
                let stride: USize = base.cells+1;
                for i in 0..count {
                    let x: USize = (i%side)*base.cells; let z: USize = (i/side)*base.cells;
                    let j: USize = (z/cells)*stride+x/cells;
                    let mut right: USize = 1; let mut down: USize = stride;
                    if x%cells == 0 { right = 0; } if z%cells == 0 { down = 0; }
                    let u: F32 = cast<F32>(x%cells)/cast<F32>(cells);
                    let v: F32 = cast<F32>(z%cells)/cast<F32>(cells);
                    let top: F32 = ak_math_lerp(ak_land_base_value(base,n,j),ak_land_base_value(base,n,j+right),u);
                    let low: F32 = ak_math_lerp(ak_land_base_value(base,n,j+down),ak_land_base_value(base,n,j+right+down),u);
                    result.data[off+i] = ak_math_lerp(top,low,v);
                }
                result.ready[id] = true; continue;
            }
            if k >= 27 {
                ak_land_extended(&mut result.data,off,side,nodes,id,domain,salt,&mut tmp);
                result.ready[id] = true;
                continue;
            }
            for i in 0..count {
                let x: USize = i%side;
                let z: USize = i/side;
                let h: F32 = result.data[a+i];
                let g: F32 = result.data[b+i];
                let mut v: F32 = h;
                if k <= 2 {
                    let u: F32 = (domain.x+cast<F32>(x)/cast<F32>(cells))*n.amount;
                    let v_: F32 = (domain.z+cast<F32>(z)/cast<F32>(cells))*n.amount;
                    v = ak_shader_fbm(u,v_,salt,cast<USize>(n.detail));
                    if k == 2 { v = 1.0-abs(2.0*v-1.0); v = v*v; }
                } else if k == 3 { v = h+(g-h)*n.amount+n.detail; }
                else if k == 4 { v = h*(1.0-n.amount+n.amount*g)+n.detail; }
                else if k == 5 {
                    let pos: F32 = h*n.amount;
                    let fraction: F32 = pos-floor(pos);
                    let blend: F32 = ak_math_saturate((fraction-0.5)/ak_geo_max_scalar(0.0001,n.detail)+0.5);
                    v = (floor(pos)+blend*blend*(3.0-2.0*blend))/n.amount;
                } else if k == 8 { v = (h-0.5)*n.amount+0.5+n.detail; }
                else if k == 9 {
                    let mut l: USize = i; let mut r: USize = i; let mut u: USize = i; let mut d: USize = i;
                    if x > 0 { l = i-1; } if x < cells { r = i+1; }
                    if z > 0 { u = i-side; } if z < cells { d = i+side; }
                    let dx: F32 = result.data[a+r]-result.data[a+l];
                    let dz: F32 = result.data[a+d]-result.data[a+u];
                    let slope: F32 = sqrt(dx*dx+dz*dz)*cast<F32>(cells)*0.125;
                    v = (slope-n.amount)/ak_geo_max_scalar(0.001,n.detail);
                } else if k == 10 { v = exp(log(ak_geo_max_scalar(0.000001,h))*n.amount)+n.detail; }
                else if k == 11 {
                    let dx: F32 = (g-0.5)*cast<F32>(cells)*n.amount;
                    let dz: F32 = (result.data[b+x*side+z]-0.5)*cast<F32>(cells)*n.detail;
                    let px: USize = cast<USize>(ak_math_clamp(floor(cast<F32>(x)+dx+0.5),0.0,cast<F32>(cells)));
                    let pz: USize = cast<USize>(ak_math_clamp(floor(cast<F32>(z)+dz+0.5),0.0,cast<F32>(cells)));
                    v = result.data[a+pz*side+px];
                } else if k == 13 { v = h*n.amount; }
                else if k == 14 { v = (h-n.amount)/ak_geo_max_scalar(0.001,1.0-n.amount); }
                else if k == 15 || k == 16 {
                    let u: F32 = domain.x+cast<F32>(x)/cast<F32>(cells);
                    let w: F32 = domain.z+cast<F32>(z)/cast<F32>(cells);
                    if k == 15 { v = ak_land_cells(u*n.amount,w*n.amount,salt,n.detail); }
                    else {
                        let r: F32 = sqrt((u-0.5)*(u-0.5)+(w-0.5)*(w-0.5));
                        v = ak_land_ramp((1.0-r/n.amount)/ak_geo_max_scalar(0.001,n.detail));
                    }
                } else if k == 17 {
                    let lo: F32 = ak_geo_min_scalar(n.amount,n.detail);
                    let hi: F32 = ak_geo_max_scalar(n.amount,n.detail);
                    let width: F32 = ak_geo_max_scalar(0.001,ak_geo_min_scalar(0.05,(hi-lo)*0.25));
                    v = ak_land_ramp((h-lo)/width)*ak_land_ramp((hi-h)/width);
                } else if k == 18 || k == 19 {
                    let mut delta: F32 = 0.0;
                    if x > 0 { delta = delta+result.data[a+i-1]-h; }
                    if x < cells { delta = delta+result.data[a+i+1]-h; }
                    if z > 0 { delta = delta+result.data[a+i-side]-h; }
                    if z < cells { delta = delta+result.data[a+i+side]-h; }
                    if k == 19 { delta = -delta; }
                    v = (0.25*delta-n.detail)*n.amount;
                } else if k == 20 { v = h+n.amount*(1.0-2.0*h)+n.detail; }
                else if k == 21 {
                    let a_: F32 = exp(n.amount*log(ak_geo_max_scalar(0.000001,h)));
                    let b_: F32 = exp(n.amount*log(ak_geo_max_scalar(0.000001,1.0-h)));
                    v = a_/(a_+b_)+n.detail;
                } else if k == 22 { v = h+n.amount*ak_geo_max_scalar(0.0,g-h)+n.detail; }
                else if k == 23 { v = h+n.amount*ak_geo_min_scalar(0.0,g-h)+n.detail; }
                else if k == 24 { v = h-g*n.amount+n.detail; }
                else if k == 25 { v = 1.0-ak_land_ramp(abs(h-n.amount)/ak_geo_max_scalar(n.detail,0.001)); }
                else if k == 26 { v = h*ak_land_ramp(0.5+(g-n.amount)/ak_geo_max_scalar(n.detail,0.001)); }
                result.data[off+i] = ak_math_saturate(v);
            }
            if k == 6 || k == 7 { ak_land_filter(&mut result.data,off,side,n,&mut tmp); }
            if k == 12 { result.height = id; }
            result.ready[id] = true;
        }
        return move result;
    }

    fn ak_land_snapshot(s: &AkLandStudio) -> AkLandSnapshot {
        let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(len(&s.nodes));
        for i in 0..len(&nodes) { nodes[i] = s.nodes[i]; }
        return AkLandSnapshot(move nodes,s.selected,s.values[14]);
    }

    fn ak_land_take_snapshot(item: &mut AkLandSnapshot) -> AkLandSnapshot { return move *item; }

    fn ak_land_checkpoint(s: &mut AkLandStudio) -> Unit {
        if s.cursor != 0 {
            let item: &AkLandSnapshot = &s.history[s.cursor-1];
            let mut same: Bool = item.seed == s.values[14] && len(&item.nodes) == len(&s.nodes);
            if same {
                for i in 0..len(&s.nodes) {
                    let a: AkLandNode = item.nodes[i]; let b: AkLandNode = s.nodes[i];
                    if a.kind != b.kind || a.a != b.a || a.b != b.b || a.x != b.x || a.y != b.y ||
                        a.amount != b.amount || a.detail != b.detail { same = false; break; }
                }
            }
            if same { return; }
        }
        resize(&mut s.history,s.cursor);
        if s.cursor == 64 {
            for i in 1..64 { let item_: AkLandSnapshot = ak_land_take_snapshot(&mut s.history[i]); s.history[i-1] = move item_; }
            resize(&mut s.history,63);
        }
        let copy_: AkLandSnapshot = ak_land_snapshot(&*s);
        push(&mut s.history,move copy_); s.cursor = len(&s.history);
    }

    fn ak_land_history(s: &mut AkLandStudio, redo: Bool) -> Bool {
        if redo {
            if s.cursor >= len(&s.history) { return false; }
            s.cursor = s.cursor+1;
        } else {
            if s.cursor <= 1 { return false; }
            s.cursor = s.cursor-1;
        }
        let item: &AkLandSnapshot = &s.history[s.cursor-1];
        let selected: USize = item.selected;
        s.wire = 0;
        s.values[14] = item.seed;
        resize(&mut s.nodes,len(&item.nodes));
        for i in 0..len(&s.nodes) { s.nodes[i] = item.nodes[i]; }
        ak_land_select_node(s,selected);
        ak_land_preview(s);
        return true;
    }

    fn ak_land_graph_key(s: &mut AkLandStudio, key: U64, ctrl: Bool, shift: Bool) -> Bool {
        if s.page == 5 && s.drag == 0 && ctrl && (key == ak_input_ascii("z") || key == ak_input_ascii("y")) {
            return ak_land_history(s,shift || key == ak_input_ascii("y"));
        }
        if !s.focused || s.page != 4 || s.drag != 0 { return false; }
        if ctrl && (key == ak_input_ascii("z") || key == ak_input_ascii("y")) {
            ak_land_history(s,shift || key == ak_input_ascii("y")); return true;
        }
        if !ctrl && key == 0x1ffff {
            ak_land_remove_node(s); ak_land_preview(s); return true;
        }
        if !ctrl { return false; }
        let copy: Bool = key == ak_input_ascii("c") || key == ak_input_ascii("x") || key == ak_input_ascii("d");
        if copy && !shift {
            if s.selected == 0 || s.selected > len(&s.nodes) { return true; }
            s.copied = s.nodes[s.selected-1];
            if key == ak_input_ascii("x") { ak_land_remove_node(s); ak_land_preview(s); }
            if key != ak_input_ascii("d") { return true; }
        } else if key != ak_input_ascii("v") { return false; }
        if s.copied.kind == 0 || len(&s.nodes) >= 192 { return true; }
        let mut n: AkLandNode = s.copied;
        if key != ak_input_ascii("d") { n.a = 0; n.b = 0; }
        if n.x < 8162 { n.x = n.x+30; }
        if n.y < 8150 { n.y = n.y+42; }
        push(&mut s.nodes,n);
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if !ak_land_order(&s.nodes,&mut order) {
            let old: USize = len(&s.nodes)-1;
            resize(&mut s.nodes,old);
            return true;
        }
        let index: USize = len(&s.nodes);
        s.copied = n;
        ak_land_select_node(s,index); ak_land_preview(s);
        return true;
    }

    fn ak_land_encode(s: &AkLandStudio) -> Buffer<U8> {
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if len(&s.nodes) == 0 || !ak_land_order(&s.nodes,&mut order) ||
            !(s.values[14] >= 0.0 && s.values[14] <= 16777215.0) { return buffer<U8>(0); }
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("AKGRAPH 1"));
        ak_scene_emit_signed(&mut out,cast<I64>(floor(s.values[14])));
        ak_scene_emit_signed(&mut out,cast<I64>(len(&s.nodes)));
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            if n.kind == 77 && n.amount == 0.0 && n.detail != 0.0 { return buffer<U8>(0); }
            push(&mut out,U8(10));
            ak_scene_emit_signed(&mut out,cast<I64>(n.kind));
            ak_scene_emit_signed(&mut out,cast<I64>(n.a)); ak_scene_emit_signed(&mut out,cast<I64>(n.b));
            if !ak_scene_emit_real(&mut out,cast<F64>(n.amount)) || !ak_scene_emit_real(&mut out,cast<F64>(n.detail)) { return buffer<U8>(0); }
            ak_scene_emit_signed(&mut out,cast<I64>(n.x)); ak_scene_emit_signed(&mut out,cast<I64>(n.y));
        }
        push(&mut out,U8(10));
        return move out;
    }

    fn ak_land_decode(s: &mut AkLandStudio, input: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let magic: AkSceneSpan = ak_scene_word(input,&mut cursor);
        if !ak_scene_equals(input,magic,utf8_bytes("AKGRAPH")) || ak_scene_u32(input,&mut cursor) != 1 { return false; }
        let seed: U32 = ak_scene_u32(input,&mut cursor);
        let size: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
        if !cursor.valid || seed > 16777215 || size == 0 || size > 192 { return false; }
        let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(size);
        for i in 0..size {
            let kind: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
            let a: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
            let b: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
            let amount: F32 = ak_scene_f32(input,&mut cursor);
            let detail: F32 = ak_scene_f32(input,&mut cursor);
            let x: I64 = ak_scene_i64(input,&mut cursor);
            let y: I64 = ak_scene_i64(input,&mut cursor);
            if !cursor.valid || x < -8192 || x > 8192 || y < -8192 || y > 8192 { return false; }
            nodes[i] = AkLandNode(kind,a,b,amount,detail,cast<I32>(x),cast<I32>(y));
        }
        ak_scene_skip_space(input,&mut cursor);
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if cursor.next != len(input) || !ak_land_order(&nodes,&mut order) { return false; }
        ak_land_copy_graph(s);
        s.nodes = move nodes; s.values[14] = cast<F32>(seed); s.wire = 0;
        ak_land_select_node(s,1); ak_land_preview(s);
        let id: USize = s.preview.height;
        if id != 0 { ak_land_select_node(s,id); }
        return true;
    }

    fn ak_land_graph_file(s: &mut AkLandStudio, path: Slice<U8>, save: Bool) -> Bool {
        if !save && ak_asset_has_extension(path,utf8_bytes(".asset")) {
            let mut height: F32 = s.values[13];
            if height == 0.0 { height = 16.0; }
            let mut tree: AkMapTree = zero<AkMapTree>();
            let mut g: AkMapGraph = ak_map_file(path,height,&mut tree,0);
            if g.failed { return false; }
            let test: AkLandMaps = ak_land_sample_graph(&g.nodes,31,cast<U32>(s.values[14]),s.domain,&s.base);
            let mut selection: USize = test.height;
            for i in 0..len(&g.nodes) {
                if ak_land_output(g.nodes[i].kind) && !test.ready[i+1] { return false; }
                if test.height == 0 && test.ready[i+1] { selection = i+1; }
            }
            if selection == 0 { return false; }
            ak_land_copy_graph(s);
            s.nodes = move g.nodes; s.wire = 0; s.omitted = g.skipped;
            ak_land_select_node(s,selection); s.preview = move test; ak_land_checkpoint(s);
            return true;
        }
        if !ak_asset_has_extension(path,utf8_bytes(".akgraph")) { return false; }
        if save {
            let bytes: Buffer<U8> = ak_land_encode(&*s);
            return len(&bytes) != 0 && os_file_write_atomic(path,slice(&bytes,0,len(&bytes))) == 0;
        }
        let file: OsRead = os_file_read(path,1048576);
        return file.status == 0 && ak_land_decode(s,slice(&file.bytes,0,len(&file.bytes)));
    }

    fn ak_land_tree_view(s: &mut AkLandStudio) -> Unit {
        let mut chosen: USize = 0;
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind != 109 || !s.preview.ready[i+1] { continue; }
            if chosen == 0 || s.tree_id == i+1 { chosen = i+1; }
            let mut at: USize = i+1;
            while at != 0 && at != s.selected { at = s.nodes[at-1].a; }
            if at != 0 { chosen = i+1; break; }
        }
        s.tree_id = chosen;
        if chosen == 0 { resize(&mut s.image,0); s.tree = zero<AkMesh>(); return; }
        let g: AkSpecies = ak_grove_species(&s.nodes,chosen);
        s.tree = ak_grove_build(&g); s.atlas = ak_grove_atlas(&g,&s.base,0);
        ak_grove_view(&mut s.image,&s.tree,&s.atlas,s.yaw);
    }

    // A cover edit cannot feed back into the forest graph. Keep the nine-tile
    // crown grid while editing the understorey, including numeric drags.
    fn ak_cover_cached(c: &AkCoverPreview, nodes: &Buffer<AkLandNode>, domain: AkVec3, cells: USize, span: F32, seed: U32) -> Bool {
        if c.cells != cells || c.span != span || c.seed != seed || c.domain.x != domain.x || c.domain.y != domain.y ||
            c.domain.z != domain.z || len(&c.nodes) != len(nodes) { return false; }
        for i in 0..len(nodes) {
            let a: AkLandNode = c.nodes[i]; let b: AkLandNode = nodes[i];
            if a.kind >= 128 && b.kind >= 128 { continue; }
            if a.kind != b.kind || a.a != b.a || a.b != b.b || a.amount != b.amount || a.detail != b.detail { return false; }
        }
        return true;
    }

    fn ak_cover_preview(s: &mut AkLandStudio, domain: AkVec3, seed: U32) -> Unit {
        let span: F32 = s.base.span;
        if span < 1.0 { return; }
        let mut streamed: Bool = false;
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind == 81 && s.nodes[i].amount > 0.0 && s.preview.ready[i+1] { streamed = true; }
        }
        if !streamed {
            resize(&mut s.points,0);
            ak_forest_layout(&mut s.points,&s.nodes,&s.preview,domain,span,seed);
            ak_cover_static(&mut s.points,&s.nodes,&s.preview,domain,span,seed);
            return;
        }
        ak_world_layout(&mut s.points,&s.nodes,&s.preview,domain,span,seed);
        let mut sites: Buffer<AkCoverSite> = buffer<AkCoverSite>(0);
        ak_cover_candidates(&mut sites,&s.nodes,&s.preview,domain,span,seed);
        if len(&sites) == 0 { return; }
        let cells: USize = s.preview.side-1;
        if !ak_cover_cached(&s.forest.crowns,&s.nodes,domain,cells,span,seed) {
            let mut grid: AkCoverGrid = ak_cover_grid(span);
            let mut trees: Buffer<AkGrovePoint> = buffer<AkGrovePoint>(0);
            ak_cover_index(&mut grid,&s.nodes,&s.points,0.0,0.0);
            for i in 0..9 {
                if i == 4 { continue; }
                let x: F32 = cast<F32>(i%3)-1.0; let z: F32 = cast<F32>(i/3)-1.0;
                let d: AkVec3 = ak_geo_add(domain,AkVec3(x,0.0,z));
                let m: AkLandMaps = ak_land_sample_graph(&s.nodes,cells,seed,d,&s.base);
                ak_world_layout(&mut trees,&s.nodes,&m,d,span,seed);
                ak_cover_index(&mut grid,&s.nodes,&trees,x*span,z*span);
            }
            s.forest.crowns.grid = move grid;
            s.forest.crowns.domain = domain; s.forest.crowns.cells = cells; s.forest.crowns.span = span; s.forest.crowns.seed = seed;
            resize(&mut s.forest.crowns.nodes,len(&s.nodes));
            for i in 0..len(&s.nodes) { s.forest.crowns.nodes[i] = s.nodes[i]; }
        }
        ak_cover_place(&mut s.points,&sites,&s.nodes,&s.forest.crowns.grid);
    }

    fn ak_land_preview(s: &mut AkLandStudio) -> Unit {
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind == 81 && s.nodes[i].a != 0 { s.values[14] = s.nodes[i].detail; }
        }
        ak_land_checkpoint(s);
        let mut cells: USize = 31;
        if s.page == 5 && s.base.cells != 0 { cells = s.base.cells; if cells > 256 { cells = 256; } }
        let seed: U32 = cast<U32>(s.values[14]);
        let cover: Bool = s.page == 5 && ak_cover_active(&s.nodes);
        let mut domain: AkVec3 = s.domain;
        // The runtime centres each owned forest on its own transform. The
        // neighbouring terrain offset is only for the landscape height bake.
        if cover && s.owner.index != 0 { domain.x = 0.0; domain.z = 0.0; }
        s.preview = ak_land_sample_graph(&s.nodes,cells,seed,domain,&s.base);
        if cover && s.preview.side != 0 { ak_cover_preview(s,domain,seed); }
        else { ak_world_layout(&mut s.points,&s.nodes,&s.preview,domain,s.base.span,seed); }
        if s.page != 5 { ak_land_tree_view(s); }
    }

    fn ak_land_parameter(s: &mut AkLandStudio, tools: &mut AkLandTools, i: USize, n: F32) -> Bool {
        if i >= 17 || !is_finite(n) { return false; }
        let value: F32 = ak_land_limit(&*s,i,n);
        if i >= 15 {
            if s.selected == 0 || s.selected > len(&s.nodes) { return false; }
            if i == 15 { s.nodes[s.selected-1].amount = value; }
            else { s.nodes[s.selected-1].detail = value; }
        }
        s.values[i] = value;
        if i == 0 { tools.radius = value; }
        if i == 1 { tools.strength = value; }
        if i == 14 {
            for j in 0..len(&s.nodes) { if s.nodes[j].kind == 81 { s.nodes[j].detail = value; } }
        }
        if i == 16 && s.selected != 0 && s.nodes[s.selected-1].kind == 81 { s.values[14] = value; }
        if i >= 14 { ak_land_preview(s); }
        return true;
    }
}
