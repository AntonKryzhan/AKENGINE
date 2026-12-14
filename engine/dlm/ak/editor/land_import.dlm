module ak.editor.land_import
import ak.editor.graph

native {
    // Read only the flat record table emitted by GraphSerializer200Beta.
    // Unity object references, scripts, YAML tags and paths are never followed.
    record AkMapValue repr(C) { target: USize; number: F32; }
    record AkMapRecord repr(C) { kind: AkSceneSpan; fields: Buffer<AkSceneSpan>; values: Buffer<AkMapValue>; }
    record AkMapData repr(C) { items: Buffer<AkMapRecord>; incoming: Buffer<USize>; }
    record AkMapGraph repr(C) { nodes: Buffer<AkLandNode>; links: Buffer<USize>; skipped: USize; failed: Bool; }

    fn ak_map_parse(input: Slice<U8>, db: &mut AkMapData) -> Bool {
        let mut i: USize = 0;
        let mut state: USize = 0;
        let mut tag: U32 = 0;
        let mut started: Bool = false;
        while i < len(input) {
            let begin: USize = i;
            while i < len(input) && input[i] != 10 { i = i+1; }
            let end: USize = i;
            if i < len(input) { i = i+1; }
            let mut cursor: AkSceneCursor = AkSceneCursor(begin,true);
            while cursor.next < end && ak_scene_space(input[cursor.next]) { cursor.next = cursor.next+1; }
            if cursor.next == end { continue; }
            let first: AkSceneSpan = ak_scene_word(input,&mut cursor);
            if ak_scene_equals(input,first,utf8_bytes("serializedData:")) { started = true; continue; }
            if !started { continue; }
            let count: USize = len(&db.items);
            if ak_scene_equals(input,first,utf8_bytes("-")) {
                let key: AkSceneSpan = ak_scene_word(input,&mut cursor);
                if cursor.next > end || !cursor.valid { return false; }
                if ak_scene_equals(input,key,utf8_bytes("refId:")) {
                    let id: U32 = ak_scene_u32(input,&mut cursor);
                    if !cursor.valid || cursor.next > end || cast<USize>(id) != count || count >= 8192 { return false; }
                    push(&mut db.items,zero<AkMapRecord>()); state = 0;
                } else if count > 0 && state == 1 {
                    if len(&db.items[count-1].fields) >= 512 { return false; }
                    push(&mut db.items[count-1].fields,key);
                } else if count > 0 && state == 2 && ak_scene_equals(input,key,utf8_bytes("t:")) {
                    tag = ak_scene_u32(input,&mut cursor);
                    if !cursor.valid || cursor.next > end { return false; }
                    state = 3;
                }
                continue;
            }
            if count == 0 { continue; }
            if ak_scene_equals(input,first,utf8_bytes("type:")) {
                let name: AkSceneSpan = ak_scene_word(input,&mut cursor);
                if !cursor.valid || cursor.next > end { return false; }
                let mut start: USize = name.start;
                let mut at: USize = start;
                while at < name.start+name.count && input[at] != 44 {
                    if input[at] == 46 { start = at+1; }
                    at = at+1;
                }
                db.items[count-1].kind = AkSceneSpan(start,at-start,at-start,false);
            } else if ak_scene_equals(input,first,utf8_bytes("fields:")) { state = 1; }
            else if ak_scene_equals(input,first,utf8_bytes("values:")) { state = 2; }
            else if ak_scene_equals(input,first,utf8_bytes("special:")) { state = 0; }
            else if state == 3 && ak_scene_equals(input,first,utf8_bytes("v:")) {
                let word: AkSceneSpan = ak_scene_word(input,&mut cursor);
                let n: AkSceneInteger = ak_scene_integer(input,word);
                if !n.valid || cursor.next > end || len(&db.items[count-1].values) >= 65536 { return false; }
                let mut v: AkMapValue = zero<AkMapValue>();
                if tag == 255 {
                    if !n.negative && n.magnitude != 4294967295 { v.target = cast<USize>(n.magnitude); }
                } else if tag == 2 {
                    if n.magnitude > 4294967295 { return false; }
                    let mut raw: U32 = cast<U32>(n.magnitude);
                    if n.negative { raw = wrapping_sub(U32(0),raw); }
                    v.number = from_bits<F32>(raw);
                    if !is_finite(v.number) { return false; }
                } else if tag == 1 || tag == 3 || tag == 4 {
                    v.number = cast<F32>(n.magnitude);
                    if n.negative { v.number = -v.number; }
                }
                push(&mut db.items[count-1].values,v);
                state = 2;
            }
        }
        let count: USize = len(&db.items);
        if count < 4 || !ak_scene_equals(input,db.items[0].kind,utf8_bytes("GraphSerializer200Beta+SerializedDataProt")) { return false; }
        for j in 0..count {
            let rec: &AkMapRecord = &db.items[j];
            if len(&rec.fields) > len(&rec.values) { return false; }
            for k in 0..len(&rec.values) { if rec.values[k].target >= count { return false; } }
        }
        let a: USize = ak_map_get(input,&*db,0,"linkInlets").target;
        let b: USize = ak_map_get(input,&*db,0,"linkOutlets").target;
        if a == 0 || b == 0 || len(&db.items[a].values) != len(&db.items[b].values) { return false; }
        resize(&mut db.incoming,count);
        for j in 0..len(&db.items[a].values) {
            let key: USize = db.items[a].values[j].target;
            if key == 0 || db.incoming[key] != 0 { return false; }
            db.incoming[key] = db.items[b].values[j].target;
        }
        return true;
    }

    fn ak_map_get(input: Slice<U8>, db: &AkMapData, id: USize, key: Utf8) -> AkMapValue {
        let rec: &AkMapRecord = &db.items[id];
        for i in 0..len(&rec.fields) {
            if ak_scene_equals(input,rec.fields[i],utf8_bytes(key)) { return rec.values[i]; }
        }
        return zero<AkMapValue>();
    }

    fn ak_map_input(input: Slice<U8>, db: &AkMapData, id: USize, key: Utf8) -> USize {
        let source: USize = db.incoming[ak_map_get(input,db,id,key).target];
        if source == 0 { return 0; }
        return 96+source;
    }

    fn ak_map_add(g: &mut AkMapGraph, k: USize, a: USize, b: USize, p: F32, q: F32, x: I32, y: I32) -> USize {
        if len(&g.nodes) >= 96 || !is_finite(p) || !is_finite(q) { g.failed = true; return 0; }
        let mut u: F32 = ak_math_clamp(p,ak_land_node_limit(k,false,false),ak_land_node_limit(k,false,true));
        let mut v: F32 = ak_math_clamp(q,ak_land_node_limit(k,true,false),ak_land_node_limit(k,true,true));
        if ak_land_integer(k,false) { u = floor(u+0.5); }
        if ak_land_integer(k,true) { v = floor(v+0.5); }
        push(&mut g.nodes,AkLandNode(k,a,b,u,v,x,y));
        return len(&g.nodes);
    }

    fn ak_map_blend(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, id: USize, x: I32, y: I32, textures: Bool) -> USize {
        let at: USize = ak_map_get(input,db,id,"layers").target;
        if at == 0 || len(&db.items[at].values) > 96 { g.failed = true; return 0; }
        let mut current: USize = 0;
        for i in 0..len(&db.items[at].values) {
            let layer: USize = db.items[at].values[i].target;
            if layer == 0 { continue; }
            let row: I32 = y+cast<I32>(i)*108;
            if textures {
                let mut mask: USize = 0;
                if db.incoming[layer] != 0 { mask = 96+db.incoming[layer]; }
                else if i == 0 { mask = ak_map_add(g,27,0,0,1.0,0.0,x-136,row); }
                if mask == 0 { continue; }
                g.links[layer] = mask;
                if i < 4 { ak_map_add(g,13,mask,0,1.0,cast<F32>(i),x,row); }
                else { g.skipped = g.skipped+1; }
            } else {
                let src: USize = ak_map_input(input,db,layer,"inlet");
                if src == 0 { continue; }
                let alg: USize = ak_map_get(input,db,layer,"algorithm").target;
                let op: F32 = ak_map_get(input,db,alg,"value__").number;
                let opacity: F32 = ak_map_get(input,db,layer,"opacity").number;
                if current == 0 { current = ak_map_add(g,8,src,0,opacity,(opacity-1.0)*0.5,x,row); continue; }
                let mut k: USize = 3;
                if op == 1.0 { k = 31; } else if op == 2.0 { k = 24; } else if op == 3.0 { k = 4; }
                else if op == 5.0 { k = 33; } else if op == 6.0 { k = 23; } else if op == 7.0 { k = 22; }
                else if op >= 8.0 { k = 32; } else if op != 0.0 { g.failed = true; return 0; }
                current = ak_map_add(g,k,current,src,opacity,0.0,x,row);
            }
        }
        return current;
    }

    fn ak_map_ref(g: &AkMapGraph, key: USize) -> USize {
        let mut at: USize = key;
        for step in 0..97 {
            if at <= 96 { return at; }
            if at-96 >= len(&g.links) { return 0; }
            at = g.links[at-96];
        }
        return 0;
    }

    fn ak_map_curve(input: Slice<U8>, db: &AkMapData, id: USize) -> F32 {
        let c: USize = ak_map_get(input,db,id,"curve").target;
        let mut points: USize = ak_map_get(input,db,c,"points").target;
        let unity: Bool = ak_scene_equals(input,db.items[c].kind,utf8_bytes("AnimationCurve"));
        if unity && len(&db.items[c].values) > 0 { points = db.items[c].values[0].target; }
        let mut a: F32 = 0.0; let mut b: F32 = 0.0;
        if points == 0 || len(&db.items[points].values) > 1024 { return 1.0; }
        for j in 0..len(&db.items[points].values) {
            let item: USize = db.items[points].values[j].target;
            let pos: USize = ak_map_get(input,db,item,"pos").target;
            let mut x: F32 = ak_map_get(input,db,pos,"x").number;
            let mut y: F32 = ak_map_get(input,db,pos,"y").number;
            if unity {
                x = ak_map_get(input,db,item,"m_Time").number;
                y = ak_map_get(input,db,item,"m_Value").number;
            }
            if x <= 0.001 || x >= 0.999 || y <= 0.001 || y >= 0.999 { continue; }
            a = a+log(x)*log(y); b = b+log(x)*log(x);
        }
        if b <= 0.00001 { return 1.0; }
        return a/b;
    }

    fn ak_map_node(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, id: USize, relief: F32) -> USize {
        let title: AkSceneSpan = db.items[id].kind;
        let gui: USize = ak_map_get(input,db,id,"guiPosition").target;
        let x: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"x").number,-6000.0,6000.0)));
        let y: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"y").number,-6000.0,6000.0)));
        let mut a: USize = 0;
        if db.incoming[id] != 0 { a = 96+db.incoming[id]; }
        if a == 0 { a = ak_map_input(input,db,id,"srcIn"); }
        if a == 0 { a = ak_map_input(input,db,id,"input"); }
        if ak_map_get(input,db,id,"enabled").number == 0.0 {
            if a != 0 { return a; }
            return ak_map_add(g,27,0,0,0.0,0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Noise200")) {
            let size: F32 = ak_geo_max_scalar(1.0,ak_map_get(input,db,id,"size").number);
            let detail: F32 = ak_map_get(input,db,id,"detail").number;
            let gain: F32 = ak_map_get(input,db,id,"intensity").number;
            let n: USize = ak_map_add(g,1,0,0,1000.0/size,2.0+6.0*detail,x,y);
            if gain != 1.0 { return ak_map_add(g,8,n,0,gain,(gain-1.0)*0.5,x,y+108); }
            return n;
        }
        if ak_scene_equals(input,title,utf8_bytes("SimpleForm200")) {
            let scale: F32 = ak_map_get(input,db,id,"scale").number;
            return ak_map_add(g,16,0,0,scale*0.52,0.92,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Voronoi200")) {
            let size: F32 = ak_geo_max_scalar(1.0,ak_map_get(input,db,id,"cellSize").number);
            return ak_map_add(g,15,0,0,1000.0/size,1.0-ak_map_get(input,db,id,"uniformity").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Constant200")) {
            return ak_map_add(g,27,0,0,ak_map_get(input,db,id,"value").number,0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Blend200")) { return ak_map_blend(input,db,g,id,x,y,false); }
        if ak_scene_equals(input,title,utf8_bytes("TexturesOutput200")) { return ak_map_blend(input,db,g,id,x,y,true); }
        if ak_scene_equals(input,title,utf8_bytes("HeightOutput200")) { return ak_map_add(g,12,a,0,relief,0.0,x,y); }
        if ak_scene_equals(input,title,utf8_bytes("GrassOutput200")) {
            let density: F32 = ak_map_get(input,db,id,"density").number;
            return ak_map_add(g,53,a,0,0.02,density*256.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("TreesOutput")) { return ak_map_add(g,54,a,0,0.04,96.0,x,y); }
        if ak_scene_equals(input,title,utf8_bytes("MatrixPortalEnter")) || ak_scene_equals(input,title,utf8_bytes("ObjectsPortalEnter")) { return a; }
        if ak_scene_equals(input,title,utf8_bytes("MatrixPortalExit")) || ak_scene_equals(input,title,utf8_bytes("ObjectsPortalExit")) {
            return ak_map_input(input,db,id,"enter");
        }
        if ak_scene_equals(input,title,utf8_bytes("Erosion200")) {
            return ak_map_add(g,36,a,0,ak_map_get(input,db,id,"iterations").number,ak_map_get(input,db,id,"erosionAmount").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Slope200")) {
            let lo: F32 = ak_map_get(input,db,id,"from").number;
            return ak_map_add(g,9,a,0,lo/120.0,ak_geo_max_scalar(0.01,ak_map_get(input,db,id,"range").number/90.0),x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Cavity200")) {
            let mode: USize = ak_map_get(input,db,id,"type").target;
            let mut k: USize = 18;
            if ak_map_get(input,db,mode,"value__").number == 0.0 { k = 19; }
            return ak_map_add(g,k,a,0,ak_map_get(input,db,id,"intensity").number*3.0,0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Curve200")) || ak_scene_equals(input,title,utf8_bytes("UnityCurve200")) {
            return ak_map_add(g,10,a,0,ak_map_curve(input,db,id),0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Contrast200")) {
            return ak_map_add(g,8,a,0,ak_map_get(input,db,id,"contrast").number,ak_map_get(input,db,id,"brightness").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Levels200")) {
            let low: F32 = ak_map_get(input,db,id,"inMin").number;
            let high: F32 = ak_map_get(input,db,id,"inMax").number;
            let gain: F32 = 1.0/ak_geo_max_scalar(0.0001,high-low);
            let n: USize = ak_map_add(g,8,a,0,gain,(0.5-low)*gain-0.5,x,y);
            let gamma: F32 = ak_map_get(input,db,id,"gamma").number;
            if gamma == 1.0 { return n; }
            return ak_map_add(g,10,n,0,1.0/ak_geo_max_scalar(gamma,0.01),0.0,x,y+108);
        }
        if ak_scene_equals(input,title,utf8_bytes("Terrace200")) {
            return ak_map_add(g,5,a,0,ak_map_get(input,db,id,"num").number,1.0-ak_map_get(input,db,id,"steepness").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Selector200")) {
            let lo: USize = ak_map_get(input,db,id,"from").target;
            let hi: USize = ak_map_get(input,db,id,"to").target;
            let v: F32 = ak_map_get(input,db,lo,"x").number;
            let w: F32 = ak_map_get(input,db,hi,"y").number;
            let mut scale: F32 = 1.0;
            if w > 1.0 { scale = 0.001; }
            return ak_map_add(g,17,a,0,v*scale,w*scale,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Beach210")) || ak_scene_equals(input,title,utf8_bytes("Ledge210")) {
            let level: F32 = ak_map_get(input,db,id,"level").number*0.001;
            if ak_scene_equals(input,title,utf8_bytes("Ledge210")) { return ak_map_add(g,35,a,0,level,ak_map_get(input,db,id,"height").number*0.001,x,y); }
            let width: F32 = ak_map_get(input,db,id,"size").number*0.001;
            let sand: USize = ak_map_get(input,db,id,"sandMaskOut").target;
            if sand != 0 {
                let edge: USize = ak_map_add(g,25,a,0,level,width,x,y+108);
                g.links[sand] = edge;
            }
            return ak_map_add(g,34,a,0,level,width,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Mask200")) {
            let mut left: USize = ak_map_input(input,db,id,"aIn");
            let mut right: USize = ak_map_input(input,db,id,"bIn");
            let weight: USize = ak_map_input(input,db,id,"maskIn");
            if left == 0 && right == 0 {
                if weight == 0 { return a; }
                return ak_map_add(g,4,a,weight,1.0,0.0,x,y);
            }
            if weight == 0 { return left; }
            if ak_map_get(input,db,id,"invert").number > 0.0 { let temp: USize = left; left = right; right = temp; }
            if left == 0 { return ak_map_add(g,4,right,weight,1.0,0.0,x,y); }
            let inverse: USize = ak_map_add(g,20,weight,0,1.0,0.0,x,y+108);
            let first: USize = ak_map_add(g,4,left,inverse,1.0,0.0,x+136,y+108);
            if right == 0 { return first; }
            let second: USize = ak_map_add(g,4,right,weight,1.0,0.0,x+136,y);
            return ak_map_add(g,31,first,second,1.0,0.0,x+272,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Scatter200")) || ak_scene_equals(input,title,utf8_bytes("Random200")) {
            let density: F32 = ak_geo_max_scalar(1.0,ak_map_get(input,db,id,"density").number);
            let samples: USize = ak_map_add(g,44,0,0,sqrt(density),1.0-ak_map_get(input,db,id,"uniformity").number,x,y);
            if a != 0 { return ak_map_add(g,4,samples,a,1.0,0.0,x,y+108); }
            return samples;
        }
        if ak_scene_equals(input,title,utf8_bytes("Spread200")) {
            let distance: USize = ak_map_get(input,db,id,"distance").target;
            return ak_map_add(g,48,a,0,ak_geo_max_scalar(1.0,ak_map_get(input,db,distance,"y").number*0.1),0.65,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Forest200")) {
            let source: USize = ak_map_input(input,db,id,"seedlingsIn");
            return ak_map_add(g,42,source,0,ak_map_get(input,db,id,"years").number,ak_map_get(input,db,id,"fecundity").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Combine200")) {
            let list: USize = ak_map_get(input,db,id,"inlets").target;
            let mut total: USize = 0;
            if list == 0 || len(&db.items[list].values) > 64 { g.failed = true; return 0; }
            for j in 0..len(&db.items[list].values) {
                let src: USize = db.incoming[db.items[list].values[j].target];
                if src == 0 { continue; }
                if total == 0 { total = 96+src; }
                else { total = ak_map_add(g,22,total,96+src,1.0,0.0,x,y+108*cast<I32>(j-1)); }
            }
            return total;
        }
        if ak_scene_equals(input,title,utf8_bytes("BiomesSet200")) {
            let layers: USize = ak_map_get(input,db,id,"layers").target;
            if layers == 0 || len(&db.items[layers].values) > 48 { g.failed = true; return 0; }
            let mut masks: USize = 0;
            for j in 0..len(&db.items[layers].values) {
                let key: USize = db.items[layers].values[j].target;
                let weight: USize = db.incoming[key];
                if weight == 0 { continue; }
                let opacity: F32 = ak_map_get(input,db,key,"<Opacity>k__BackingField").number;
                masks = ak_map_add(g,8,96+weight,0,opacity,(opacity-1.0)*0.5,x,y+cast<I32>(j)*108);
                g.links[key] = masks;
            }
            g.skipped = g.skipped+len(&db.items[layers].values);
            return masks;
        }
        if ak_scene_equals(input,title,utf8_bytes("Flatten200")) {
            let positions: USize = ak_map_input(input,db,id,"positionsIn");
            let heights: USize = ak_map_input(input,db,id,"heightsIn");
            let radius: F32 = ak_map_get(input,db,id,"radius").number;
            let hardness: F32 = ak_map_get(input,db,id,"hardness").number;
            let mask: USize = ak_map_add(g,48,positions,0,0.064*radius,1.0-hardness,x,y+108);
            return ak_map_add(g,46,heights,mask,0.5,1.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Pathfinding200")) {
            let height: USize = ak_map_input(input,db,id,"heightIn");
            return ak_map_add(g,47,height,0,0.35,0.65,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Stroke200")) {
            return ak_map_add(g,48,a,0,ak_map_get(input,db,id,"width").number,1.0-ak_map_get(input,db,id,"hardness").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Stamp200")) {
            let height: USize = ak_map_input(input,db,id,"heightIn");
            let line: USize = ak_map_input(input,db,id,"splineIn");
            return ak_map_add(g,49,height,line,ak_map_get(input,db,id,"flatRange").number,0.0,x,y);
        }
        g.skipped = g.skipped+1;
        return a;
    }

    fn ak_map_import(input: Slice<U8>, relief: F32) -> AkMapGraph {
        let mut db: AkMapData = zero<AkMapData>();
        let mut g: AkMapGraph = zero<AkMapGraph>();
        if !ak_map_parse(input,&mut db) { g.failed = true; return move g; }
        resize(&mut g.links,len(&db.items));
        let list: USize = ak_map_get(input,&db,0,"generators").target;
        if list == 0 || len(&db.items[list].values) > 192 { g.failed = true; return move g; }
        for i in 0..len(&db.items[list].values) {
            let id: USize = db.items[list].values[i].target;
            if id == 0 || g.failed { g.failed = true; return move g; }
            let key: USize = ak_map_node(input,&db,&mut g,id,relief);
            g.links[id] = key;
        }
        let mut order: Array<USize,96> = zero<Array<USize,96>>();
        for i in 0..len(&g.nodes) {
            let a: USize = ak_map_ref(&g,g.nodes[i].a);
            let b: USize = ak_map_ref(&g,g.nodes[i].b);
            g.nodes[i].a = a; g.nodes[i].b = b;
        }
        if !ak_land_order(&g.nodes,&mut order) { g.failed = true; return move g; }
        // Keep disconnected branches editable. Never bake an invalid height
        // or a dangling vegetation output when a Unity-only input is missing.
        let mut ready: Array<Bool,97> = zero<Array<Bool,97>>();
        for i in 0..len(&g.nodes) {
            let slot: USize = order[i];
            let n: AkLandNode = g.nodes[slot];
            let ports: USize = ak_land_ports(n.kind);
            ready[slot+1] = (ports == 0 || ready[n.a]) && (ports < 2 || ready[n.b]);
            if n.kind == 12 && !ready[slot+1] { g.failed = true; return move g; }
        }
        let count: USize = len(&g.nodes);
        for i in 0..count {
            let j: USize = count-1-i;
            if ready[j+1] || !ak_land_output(g.nodes[j].kind) { continue; }
            let end: USize = len(&g.nodes)-1;
            for at in j..end { g.nodes[at] = g.nodes[at+1]; }
            resize(&mut g.nodes,end);
            for k in 0..end {
                if g.nodes[k].a > j+1 { g.nodes[k].a = g.nodes[k].a-1; }
                if g.nodes[k].b > j+1 { g.nodes[k].b = g.nodes[k].b-1; }
            }
            g.skipped = g.skipped+1;
        }
        if len(&g.nodes) == 0 { g.failed = true; }
        return move g;
    }
}
