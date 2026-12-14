module ak.editor.land_graph
import ak.editor.graph

native {
    record AkLandTools repr(C) { open: Bool; brush: U32; radius: F32; strength: F32; }
    record AkLandMaps repr(C) { side: USize; data: Buffer<F32>; ready: Array<Bool,33>; height: USize; }
    record AkLandNeighbor repr(C) { slot: USize; offset: AkVec3; stroke: AkTerrain; }
    record AkLandStudio repr(C) {
        initialized: Bool; page: USize; values: Array<F32,17>; layer: USize; square: Bool; trees: Bool;
        nodes: Buffer<AkLandNode>; selected: USize; wire: USize; preview: AkLandMaps;
        owner: AkEntityId; revision: U64; pan_x: I32; pan_y: I32; zoom: F32;
        drag: USize; button: U32; x: I32; y: I32; old_x: I32; old_y: I32;
        hover: AkTerrainPoint; last: AkTerrainPoint; stroke: AkTerrain; changed: Bool; erase: Bool;
        stamps: Buffer<AkVec3>; gap: F32;
        domain: AkVec3; adjacent: Buffer<AkLandNeighbor>; biomes: Bool; exchange: Buffer<AkLandNode>;
    }

    fn ak_land_init(s: &mut AkLandStudio) -> Unit {
        if s.initialized { return; }
        s.initialized = true;
        s.values = array<Array<F32,17>>(3.0,0.7,0.35,0.24,0.0,120.0,38.0,-32768.0,32768.0,0.65,1.35,64.0,64.0,10.0,17.0,0.0,0.0);
        s.layer = 1; s.zoom = 1.0;
    }

    fn ak_land_abort(s: &mut AkLandStudio) -> Unit {
        if s.drag == 2 && s.selected != 0 && s.selected <= len(&s.nodes) {
            s.nodes[s.selected-1].x = s.old_x; s.nodes[s.selected-1].y = s.old_y;
        }
        if s.drag == 3 { s.pan_x = s.old_x; s.pan_y = s.old_y; }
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
            if (i == 15 && k >= 5 && k <= 7) || (i == 16 && (k < 3 || k == 13 || k == 14)) { return floor(v+0.5); }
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
        resize(&mut s.exchange,len(&s.nodes));
        for i in 0..len(&s.nodes) { s.exchange[i] = s.nodes[i]; }
    }

    fn ak_land_swap_graph(s: &mut AkLandStudio) -> Bool {
        if len(&s.exchange) == 0 { return false; }
        let mut saved: Buffer<AkLandNode> = buffer<AkLandNode>(len(&s.exchange));
        for i in 0..len(&s.exchange) { saved[i] = s.exchange[i]; }
        ak_land_copy_graph(s);
        s.nodes = move saved;
        s.wire = 0;
        ak_land_select_node(s,1);
        ak_land_preview(s);
        let output: USize = s.preview.height;
        if output > 0 { ak_land_select_node(s,output); }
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
        let mut order: Array<USize,32> = zero<Array<USize,32>>();
        if !ak_land_order(&s.nodes,&mut order) { s.nodes[dest-1] = old; return false; }
        return true;
    }

    fn ak_land_add_node(s: &mut AkLandStudio, kind: USize, x: I32, y: I32) -> Bool {
        if kind == 0 || kind > 26 || len(&s.nodes) >= 32 { return false; }
        let defaults: Array<F32,27> = array<Array<F32,27>>(0.0,4.0,5.0,0.5,1.0,8.0,6.0,2.0,1.0,0.22,1.6,0.08,14.0,1.0,0.55,
            8.0,0.62,0.28,8.0,8.0,1.0,1.5,1.0,1.0,0.5,0.46,0.5);
        let details: Array<F32,27> = array<Array<F32,27>>(0.0,5.0,4.0,0.0,0.0,0.15,0.035,0.75,0.0,0.35,0.0,0.6,0.0,1.0,120.0,
            0.8,0.52,0.72,0.01,0.01,0.0,0.0,0.0,0.0,0.0,0.08,0.16);
        let mut input: USize = 0;
        if ak_land_ports(kind) > 0 && s.selected != 0 && s.selected <= len(&s.nodes) && !ak_land_output(s.nodes[s.selected-1].kind) { input = s.selected; }
        if kind == 12 || kind == 14 {
            for i in 0..len(&s.nodes) { if s.nodes[i].kind == kind { ak_land_select_node(s,i+1); return false; } }
        }
        push(&mut s.nodes,AkLandNode(kind,input,0,defaults[kind],details[kind],x,y));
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

    fn ak_land_evaluate(nodes: &Buffer<AkLandNode>, cells: USize, seed: U32, domain: AkVec3) -> AkLandMaps {
        let mut result: AkLandMaps = zero<AkLandMaps>();
        let mut order: Array<USize,32> = zero<Array<USize,32>>();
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
            if (ak_land_ports(k) > 0 && !result.ready[n.a]) || (ak_land_ports(k) > 1 && !result.ready[n.b]) { continue; }
            let off: USize = id*count;
            let a: USize = n.a*count;
            let b: USize = n.b*count;
            let salt: U32 = seed ^ wrapping_mul(cast<U32>(id),U32(0x9e3779b9));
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

    fn ak_land_preview(s: &mut AkLandStudio) -> Unit {
        s.preview = ak_land_evaluate(&s.nodes,31,cast<U32>(s.values[14]),s.domain);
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
        if i >= 14 { ak_land_preview(s); }
        return true;
    }
}
