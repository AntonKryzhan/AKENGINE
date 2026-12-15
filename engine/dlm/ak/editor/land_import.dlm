module ak.editor.land_import
import ak.editor.graph

native {
    // Read only the flat record table emitted by GraphSerializer200Beta.
    // Only local graph GUIDs are resolved. No scripts, YAML tags or path fields are executed.
    record AkMapValue repr(C) { target: USize; number: F32; }
    record AkMapRecord repr(C) { guid: AkAssetGuid; label: AkSceneSpan; set_: Bool; kind: AkSceneSpan; fields: Buffer<AkSceneSpan>; values: Buffer<AkMapValue>; }
    record AkMapData repr(C) { base: USize; items: Buffer<AkMapRecord>; incoming: Buffer<USize>; missing: Bool; }
    record AkMapBranch repr(C) { guid: AkAssetGuid; weight: USize; }
    record AkMapGraph repr(C) { layers: Array<AkAssetGuid,3>; branches: Buffer<AkMapBranch>; nodes: Buffer<AkLandNode>; links: Buffer<USize>; skipped: USize; failed: Bool; }

    fn ak_map_guid(input: Slice<U8>) -> AkAssetGuid {
        if len(input) < 38 { return zero<AkAssetGuid>(); }
        for i in 0..len(input)-37 {
            if input[i] != 103 || !ak_text_equal(slice(&input,i,6),utf8_bytes("guid: ")) { continue; }
            let hex: Slice<U8> = slice(&input,i+6,32);
            for j in 0..32 {
                let b: U8 = ak_asset_lower(hex[j]);
                if !(b >= 48 && b <= 57) && !(b >= 97 && b <= 102) { return zero<AkAssetGuid>(); }
            }
            return ak_asset_guid(hex);
        }
        return zero<AkAssetGuid>();
    }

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
            if ak_scene_equals(input,first,utf8_bytes("uniObj:")) {
                db.items[count-1].guid = ak_map_guid(slice(&input,begin,end-begin));
            }
            let alternate: Bool = ak_scene_equals(input,first,utf8_bytes("altType:")) && db.items[count-1].kind.count == 0;
            if alternate || ak_scene_equals(input,first,utf8_bytes("type:")) {
                while cursor.next < end && ak_scene_space(input[cursor.next]) { cursor.next = cursor.next+1; }
                if cursor.next == end { continue; }
                let name: AkSceneSpan = ak_scene_word(input,&mut cursor);
                if !cursor.valid || cursor.next > end { return false; }
                if alternate {
                    if !ak_scene_equals(input,name,utf8_bytes("MapMagic.Nodes.Placeholders+InletOutletPlaceholder,")) { return false; }
                    db.missing = true;
                }
                db.items[count-1].set_ = ak_text_contains(slice(&input,name.start,name.count),utf8_bytes("MatrixSetsGenerators."));
                let mut start: USize = name.start;
                let mut at: USize = start;
                while at < name.start+name.count && input[at] != 44 {
                    if input[at] == 46 { start = at+1; }
                    at = at+1;
                }
                db.items[count-1].kind = AkSceneSpan(start,at-start,at-start,false);
            } else if ak_scene_equals(input,first,utf8_bytes("fields:")) { state = 1; }
            else if ak_scene_equals(input,first,utf8_bytes("values:")) { state = 2; }
            else if ak_scene_equals(input,first,utf8_bytes("special:")) {
                state = 0;
                let mut left: USize = cursor.next; let mut right: USize = end;
                while left < right && ak_scene_space(input[left]) { left = left+1; }
                while right > left && ak_scene_space(input[right-1]) { right = right-1; }
                if right >= left+2 && (input[left] == 34 || input[left] == 39) && input[left] == input[right-1] {
                    left = left+1; right = right-1;
                }
                db.items[count-1].label = AkSceneSpan(left,right-left,right-left,false);
            }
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
            if rec.kind.count == 0 || len(&rec.fields) > len(&rec.values) { return false; }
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
        return 192+source;
    }

    fn ak_map_add(g: &mut AkMapGraph, k: USize, a: USize, b: USize, p: F32, q: F32, x: I32, y: I32) -> USize {
        if len(&g.nodes) >= 192 || !is_finite(p) || !is_finite(q) { g.failed = true; return 0; }
        let mut u: F32 = ak_math_clamp(p,ak_land_node_limit(k,false,false),ak_land_node_limit(k,false,true));
        let mut v: F32 = ak_math_clamp(q,ak_land_node_limit(k,true,false),ak_land_node_limit(k,true,true));
        if ak_land_integer(k,false) { u = floor(u+0.5); }
        if ak_land_integer(k,true) { v = floor(v+0.5); }
        push(&mut g.nodes,AkLandNode(k,a,b,u,v,x,y));
        return len(&g.nodes);
    }

    fn ak_map_blend(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, id: USize, x: I32, y: I32, textures: Bool) -> USize {
        let at: USize = ak_map_get(input,db,id,"layers").target;
        if at == 0 || len(&db.items[at].values) > 192 { g.failed = true; return 0; }
        let mut current: USize = 0;
        for i in 0..len(&db.items[at].values) {
            let layer: USize = db.items[at].values[i].target;
            if layer == 0 { continue; }
            let row: I32 = y+cast<I32>(i)*108;
            if textures {
                let mut mask: USize = 0;
                if db.incoming[layer] != 0 { mask = 192+db.incoming[layer]; }
                else if i == 0 { mask = ak_map_add(g,27,0,0,1.0,0.0,x-136,row); }
                if mask == 0 { continue; }
                g.links[db.base+layer] = mask;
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
                else if op == 4.0 { k = 65; } else if op == 5.0 { k = 33; } else if op == 6.0 { k = 23; } else if op == 7.0 { k = 22; }
                else if op >= 8.0 { k = 32; } else if op != 0.0 { g.failed = true; return 0; }
                current = ak_map_add(g,k,current,src,opacity,0.0,x,row);
            }
        }
        return current;
    }

    fn ak_map_ref(g: &AkMapGraph, key: USize) -> USize {
        let mut at: USize = key;
        for step in 0..193 {
            if at <= 192 { return at; }
            if at-192 >= len(&g.links) { return 0; }
            at = g.links[at-192];
        }
        return 0;
    }

    fn ak_map_curve(input: Slice<U8>, db: &AkMapData, id: USize, g: &mut AkMapGraph, src: USize, px: I32, py: I32) -> USize {
        let c: USize = ak_map_get(input,db,id,"curve").target;
        let mut points: USize = ak_map_get(input,db,c,"points").target;
        let unity: Bool = ak_scene_equals(input,db.items[c].kind,utf8_bytes("AnimationCurve"));
        if unity && len(&db.items[c].values) > 0 { points = db.items[c].values[0].target; }
        let mut key: USize = src;
        if points == 0 || len(&db.items[points].values) > 192 { g.failed = true; return 0; }
        for j in 0..len(&db.items[points].values) {
            let item: USize = db.items[points].values[j].target;
            let pos: USize = ak_map_get(input,db,item,"pos").target;
            let mut x: F32 = ak_map_get(input,db,pos,"x").number;
            let mut y: F32 = ak_map_get(input,db,pos,"y").number;
            if unity {
                x = ak_map_get(input,db,item,"m_Time").number;
                y = ak_map_get(input,db,item,"m_Value").number;
            }
            key = ak_map_add(g,67,src,key,x,y,px,py+108*cast<I32>(j));
        }
        return key;
    }

    fn ak_map_gain(g: &mut AkMapGraph, a: USize, gain: F32, x: I32, y: I32) -> USize {
        if gain == 1.0 { return a; }
        return ak_map_add(g,8,a,0,gain,(gain-1.0)*0.5,x,y);
    }

    fn ak_map_node(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, id: USize, relief: F32) -> USize {
        let title: AkSceneSpan = db.items[id].kind;
        let gui: USize = ak_map_get(input,db,id,"guiPosition").target;
        let x: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"x").number,-6000.0,6000.0)));
        let y: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"y").number,-6000.0,6000.0)));
        let mut a: USize = 0;
        if db.incoming[id] != 0 { a = 192+db.incoming[id]; }
        if a == 0 { a = ak_map_input(input,db,id,"srcIn"); }
        if a == 0 { a = ak_map_input(input,db,id,"input"); }
        if a == 0 { a = ak_map_input(input,db,id,"splineIn"); }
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
        if ak_scene_equals(input,title,utf8_bytes("BrushReadHeight206")) { return ak_map_add(g,69,0,0,relief,0.0,x,y); }
        if ak_scene_equals(input,title,utf8_bytes("BrushWriteHeight206")) {
            if db.missing && a == 0 { g.skipped = g.skipped+1; return 0; }
            return ak_map_add(g,12,a,0,relief,0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Placeholders+InletOutletPlaceholder")) { g.skipped = g.skipped+1; return 0; }
        if ak_scene_equals(input,title,utf8_bytes("Constant200")) {
            for j in 0..len(&db.items[id].fields) {
                if ak_scene_equals(input,db.items[id].fields[j],utf8_bytes("level")) {
                    return ak_map_add(g,27,0,0,db.items[id].values[j].number,0.0,x,y);
                }
            }
            return ak_map_add(g,27,0,0,ak_map_get(input,db,id,"value").number,0.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Blend200")) { return ak_map_blend(input,db,g,id,x,y,false); }
        if ak_scene_equals(input,title,utf8_bytes("TexturesOutput200")) { return ak_map_blend(input,db,g,id,x,y,true); }
        if ak_scene_equals(input,title,utf8_bytes("HeightOutput200")) { return ak_map_add(g,12,a,0,relief,0.0,x,y); }
        if ak_scene_equals(input,title,utf8_bytes("ObjectsOutput")) {
            // The native scatter output uses the terrain's own prototype, never an arbitrary Unity prefab.
            if a == 0 { return 0; }
            g.skipped = g.skipped+1;
            return ak_map_add(g,14,a,0,0.01,96.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("GrassOutput200")) {
            let density: F32 = ak_map_get(input,db,id,"density").number;
            return ak_map_add(g,53,a,0,0.02,density*256.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("TreesOutput")) { return ak_map_add(g,54,a,0,0.04,96.0,x,y); }
        if ak_scene_equals(input,title,utf8_bytes("MatrixPortalEnter")) || ak_scene_equals(input,title,utf8_bytes("ObjectsPortalEnter")) { return a; }
        if ak_scene_equals(input,title,utf8_bytes("MatrixPortalExit")) || ak_scene_equals(input,title,utf8_bytes("ObjectsPortalExit")) {
            let enter: USize = ak_map_get(input,db,id,"enter").target;
            if enter != 0 { return 192+db.base+enter; }
            return 0;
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
            return ak_map_curve(input,db,id,g,a,x,y);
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
                g.links[db.base+sand] = edge;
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
        if ak_scene_equals(input,title,utf8_bytes("Blur200")) {
            return ak_map_add(g,7,a,0,ak_map_get(input,db,id,"blur").number,1.0,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Direction210")) {
            return ak_map_add(g,29,a,0,ak_map_get(input,db,id,"horAngle").number,ak_map_get(input,db,id,"intensity").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Spot210")) {
            let pt: USize = ak_map_get(input,db,id,"position").target;
            let center: USize = ak_map_add(g,55,0,0,ak_map_get(input,db,pt,"x").number*0.001,ak_map_get(input,db,pt,"z").number*0.001,x-136,y);
            let spot: USize = ak_map_add(g,63,center,0,ak_map_get(input,db,id,"radius").number*0.001,ak_map_get(input,db,id,"hardness").number,x,y);
            return ak_map_gain(g,spot,ak_map_get(input,db,id,"intensity").number,x+136,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Sediment210")) {
            let orig: USize = ak_map_input(input,db,id,"origIn");
            let eroded: USize = ak_map_input(input,db,id,"erodedIn");
            let cliff: USize = ak_map_get(input,db,id,"cliffOut").target;
            let sand: USize = ak_map_get(input,db,id,"sedimentOut").target;
            if cliff != 0 {
                let delta: USize = ak_map_add(g,24,orig,eroded,1.0,0.0,x,y);
                g.links[db.base+cliff] = ak_map_gain(g,delta,ak_map_get(input,db,id,"cliffIntensity").number,x+136,y);
            }
            if sand != 0 {
                let delta: USize = ak_map_add(g,24,eroded,orig,1.0,0.0,x,y+108);
                g.links[db.base+sand] = ak_map_gain(g,delta,ak_map_get(input,db,id,"sedimentIntensity").number,x+136,y+108);
            }
            return eroded;
        }
        if ak_scene_equals(input,title,utf8_bytes("Positions200")) || ak_scene_equals(input,title,utf8_bytes("Manual210")) {
            let points: USize = ak_map_get(input,db,id,"positions").target;
            if points == 0 || len(&db.items[points].values) > 96 { g.failed = true; return 0; }
            let mut last: USize = 0;
            for j in 0..len(&db.items[points].values) {
                let pt: USize = db.items[points].values[j].target;
                let row: I32 = y+108*cast<I32>(j);
                let point: USize = ak_map_add(g,55,0,0,ak_map_get(input,db,pt,"x").number*0.001,ak_map_get(input,db,pt,"z").number*0.001,x,row);
                if last == 0 { last = point; } else { last = ak_map_add(g,22,last,point,1.0,0.0,x+136,row); }
            }
            return last;
        }
        if ak_scene_equals(input,title,utf8_bytes("Adjust200")) {
            let range: USize = ak_map_get(input,db,id,"scale").target;
            let low: F32 = ak_map_get(input,db,range,"x").number;
            let mut high: F32 = ak_map_get(input,db,range,"y").number;
            if ak_map_get(input,db,id,"useRandom").number == 0.0 { high = low; }
            let result: USize = ak_map_add(g,58,a,0,low,high,x,y);
            let weight: USize = ak_map_input(input,db,id,"intensityIn");
            if weight != 0 { return ak_map_add(g,4,result,weight,1.0,0.0,x+136,y); }
            return result;
        }
        if ak_scene_equals(input,title,utf8_bytes("Rarefy200")) || ak_scene_equals(input,title,utf8_bytes("Avoid200")) {
            let layers: USize = ak_map_get(input,db,id,"layers").target;
            let mut last: USize = a;
            if ak_map_get(input,db,id,"self").number > 0.0 {
                last = ak_map_add(g,56,a,0,ak_map_get(input,db,id,"distance").number*0.256,0.001,x,y);
            }
            if layers != 0 {
                if len(&db.items[layers].values) > 64 { g.failed = true; return 0; }
                for j in 0..len(&db.items[layers].values) {
                    let layer: USize = db.items[layers].values[j].target;
                    let other: USize = ak_map_input(input,db,layer,"inlet");
                    if other != 0 { last = ak_map_add(g,43,last,other,ak_map_get(input,db,layer,"distance").number*0.256,0.01,x,y+cast<I32>(j+1)*108); }
                }
            }
            return last;
        }
        if ak_scene_equals(input,title,utf8_bytes("Move210")) {
            let pt: USize = ak_map_get(input,db,id,"direction").target;
            return ak_map_add(g,64,a,0,ak_map_get(input,db,pt,"x").number*0.001,ak_map_get(input,db,pt,"z").number*0.001,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("SafeBorders218")) {
            let w: F32 = ak_map_get(input,db,id,"edgeDist").number*0.001;
            return ak_map_add(g,45,a,0,w,0.001,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("SlideGenerator200")) {
            let ground: USize = ak_map_input(input,db,id,"stratumIn");
            let steps: F32 = ak_map_get(input,db,id,"iterations").number*ak_map_get(input,db,id,"moveFactor").number;
            return ak_map_add(g,57,a,ground,steps,ak_map_get(input,db,id,"stopSlope").number*0.0001,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Floor200")) {
            // Positions remain in XZ. The final plant pass samples the stitched height field.
            return a;
        }
        if ak_scene_equals(input,title,utf8_bytes("Interlink200")) {
            return ak_map_add(g,59,a,0,ak_map_get(input,db,id,"maxLinks").number,1.5,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Relax200")) {
            return ak_map_add(g,61,a,0,ak_map_get(input,db,id,"iterations").number,ak_map_get(input,db,id,"blur").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Optimize200")) {
            return ak_map_add(g,62,a,0,ak_map_get(input,db,id,"split").number,ak_map_get(input,db,id,"deviation").number*0.1,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Scatter200")) || ak_scene_equals(input,title,utf8_bytes("Random200")) ||
            ak_scene_equals(input,title,utf8_bytes("Random207")) {
            let density: F32 = ak_geo_max_scalar(1.0,ak_map_get(input,db,id,"density").number);
            let samples: USize = ak_map_add(g,68,0,0,density,1.0-ak_map_get(input,db,id,"uniformity").number,x,y);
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
        if ak_scene_equals(input,title,utf8_bytes("Combine200")) || ak_scene_equals(input,title,utf8_bytes("Combine210")) || ak_scene_equals(input,title,utf8_bytes("Combine217")) {
            let list: USize = ak_map_get(input,db,id,"inlets").target;
            let mut total: USize = 0;
            if list == 0 || len(&db.items[list].values) > 64 { g.failed = true; return 0; }
            for j in 0..len(&db.items[list].values) {
                let src: USize = db.incoming[db.items[list].values[j].target];
                if src == 0 { continue; }
                if total == 0 { total = 192+src; }
                else { total = ak_map_add(g,22,total,192+src,1.0,0.0,x,y+108*cast<I32>(j-1)); }
            }
            return total;
        }
        if ak_scene_equals(input,title,utf8_bytes("BiomesSet200")) {
            let layers: USize = ak_map_get(input,db,id,"layers").target;
            if layers == 0 || len(&db.items[layers].values) > 48 { g.failed = true; return 0; }
            let mut masks: USize = 0;
            let mut remain: USize = 0;
            let count: USize = len(&db.items[layers].values);
            let start: USize = len(&g.branches);
            for j in 0..count {
                let key: USize = db.items[layers].values[count-1-j].target;
                let weight: USize = db.incoming[key];
                let row: I32 = y+cast<I32>(count-1-j)*136;
                if weight == 0 && j+1 != count { continue; }
                let opacity: F32 = ak_map_get(input,db,key,"<Opacity>k__BackingField").number;
                let mut raw: USize = 0;
                if weight == 0 { raw = ak_map_add(g,27,0,0,1.0,0.0,x,row); }
                else { raw = ak_map_gain(g,192+weight,opacity,x,row); }
                masks = raw;
                if remain != 0 { masks = ak_map_add(g,4,raw,remain,1.0,0.0,x+136,row); }
                g.links[db.base+key] = masks;
                let child: USize = ak_map_get(input,db,key,"graph").target;
                if child > 0 { push(&mut g.branches,AkMapBranch(db.items[child].guid,masks)); }
                if j+1 != count {
                    let inv: USize = ak_map_add(g,20,raw,0,1.0,0.0,x+272,row);
                    if remain == 0 { remain = inv; }
                    else { remain = ak_map_add(g,4,remain,inv,1.0,0.0,x+408,row); }
                }
            }
            if len(&g.branches) == start { g.skipped = g.skipped+1; }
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
            let links: USize = ak_map_input(input,db,id,"draftIn");
            if links == 0 { return ak_map_add(g,47,height,0,0.35,0.65,x,y); }
            return ak_map_add(g,60,links,height,ak_map_get(input,db,id,"elevationFactor").number,ak_map_get(input,db,id,"straightenFactor").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Stroke200")) {
            let radius: F32 = ak_map_get(input,db,id,"radius").number;
            let width: F32 = ak_geo_max_scalar(radius,ak_map_get(input,db,id,"width").number);
            return ak_map_add(g,63,a,0,width*0.001,ak_map_get(input,db,id,"hardness").number,x,y);
        }
        if ak_scene_equals(input,title,utf8_bytes("Stamp200")) {
            let height: USize = ak_map_input(input,db,id,"heightIn");
            let line: USize = ak_map_input(input,db,id,"splineIn");
            return ak_map_add(g,49,height,line,ak_map_get(input,db,id,"flatRange").number,0.0,x,y);
        }
        g.skipped = g.skipped+1;
        return a;
    }

    // One link table per call site. Three extra material channels are addressed by lane.
    fn ak_map_lane(db: &AkMapData, src: USize, lane: USize) -> USize {
        if src == 0 { return 0; }
        return 192+src+lane*len(&db.items);
    }

    fn ak_map_set(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, id: USize) -> Bool {
        let title: AkSceneSpan = db.items[id].kind;
        let read: Bool = ak_scene_equals(input,title,utf8_bytes("BrushReadTextureSet"));
        let write: Bool = ak_scene_equals(input,title,utf8_bytes("BrushWriteTextureSet"));
        let add: Bool = db.items[id].set_ && ak_scene_equals(input,title,utf8_bytes("Add210"));
        let mask: Bool = db.items[id].set_ && ak_scene_equals(input,title,utf8_bytes("Mask200"));
        if !read && !write && !add && !mask { return false; }
        let gui: USize = ak_map_get(input,db,id,"guiPosition").target;
        let x: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"x").number,-6000.0,6000.0)));
        let y: I32 = cast<I32>(floor(ak_math_clamp(ak_map_get(input,db,gui,"y").number,-6000.0,6000.0)));
        let enabled: Bool = ak_map_get(input,db,id,"enabled").number != 0.0;
        let mut channel: USize = 3;
        let mut weight: USize = 0;
        let mut inverse: USize = 0;
        let mut mode: F32 = 0.0;
        if add && enabled {
            let resource_: USize = ak_map_get(input,db,id,"terrainLayer").target;
            let guid: AkAssetGuid = db.items[resource_].guid;
            if guid.low != 0 || guid.high != 0 {
                for j in 0..3 {
                    if ak_asset_same_guid(g.layers[j],guid) || (g.layers[j].low == 0 && g.layers[j].high == 0) {
                        channel = j; g.layers[j] = guid; break;
                    }
                }
            }
            weight = ak_map_input(input,db,id,"addIn");
            if channel == 3 || weight == 0 { g.skipped = g.skipped+1; weight = 0; }
            else {
                let algorithm: USize = ak_map_get(input,db,id,"mode").target;
                mode = ak_map_get(input,db,algorithm,"value__").number;
                weight = ak_map_gain(g,weight,ak_map_get(input,db,id,"opacity").number,x-272,y);
                if mode == 2.0 { inverse = ak_map_add(g,20,weight,0,1.0,0.0,x-136,y); }
            }
        }
        if mask && enabled {
            weight = ak_map_input(input,db,id,"maskIn");
            if weight != 0 { inverse = ak_map_add(g,20,weight,0,1.0,0.0,x-136,y); }
        }
        for j in 0..3 {
            let row: I32 = y+cast<I32>(j)*136;
            let mut a: USize = ak_map_lane(db,db.incoming[id],j);
            if read { a = ak_map_add(g,70,0,0,1.0,cast<F32>(j+1),x,row); }
            if write && enabled && a != 0 { a = ak_map_add(g,13,a,0,1.0,cast<F32>(j+1),x,row); }
            if add && weight != 0 {
                if inverse != 0 && a != 0 { a = ak_map_add(g,4,a,inverse,1.0,0.0,x,row); }
                if j == channel {
                    if mode == 0.0 || a == 0 { a = weight; }
                    else { a = ak_map_add(g,31,a,weight,1.0,0.0,x+136,row); }
                }
            }
            if mask {
                a = ak_map_lane(db,db.incoming[ak_map_get(input,db,id,"aIn").target],j);
                let mut b: USize = ak_map_lane(db,db.incoming[ak_map_get(input,db,id,"bIn").target],j);
                if ak_map_get(input,db,id,"invert").number > 0.0 { let temp: USize = a; a = b; b = temp; }
                if weight != 0 {
                    if a != 0 { a = ak_map_add(g,4,a,inverse,1.0,0.0,x,row); }
                    if b != 0 {
                        b = ak_map_add(g,4,b,weight,1.0,0.0,x+136,row);
                        if a == 0 { a = b; } else { a = ak_map_add(g,31,a,b,1.0,0.0,x+272,row); }
                    }
                }
            }
            g.links[db.base+id+j*len(&db.items)] = a;
        }
        return true;
    }

    fn ak_map_portal(input: Slice<U8>, title: AkSceneSpan) -> USize {
        if ak_scene_equals(input,title,utf8_bytes("MatrixFnEnter")) || ak_scene_equals(input,title,utf8_bytes("ObjectsFnEnter")) ||
            ak_scene_equals(input,title,utf8_bytes("SplineFunctionInput")) || ak_scene_equals(input,title,utf8_bytes("BrushReadHeight206")) ||
            ak_scene_equals(input,title,utf8_bytes("BrushReadTextureSet")) { return 1; }
        if ak_scene_equals(input,title,utf8_bytes("MatrixFnExit")) || ak_scene_equals(input,title,utf8_bytes("ObjectsFnExit")) ||
            ak_scene_equals(input,title,utf8_bytes("SplineFunctionOutput")) || ak_scene_equals(input,title,utf8_bytes("BrushWriteHeight206")) ||
            ak_scene_equals(input,title,utf8_bytes("BrushWriteTextureSet")) { return 2; }
        return 0;
    }

    fn ak_map_append(input: Slice<U8>, db: &mut AkMapData, g: &mut AkMapGraph, relief: F32, nested: Bool) -> Bool {
        if !ak_map_parse(input,db) { return false; }
        db.base = len(&g.links);
        resize(&mut g.links,db.base+3*len(&db.items));
        for i in 0..len(&db.incoming) { if db.incoming[i] != 0 { db.incoming[i] = db.incoming[i]+db.base; } }
        let list: USize = ak_map_get(input,&*db,0,"generators").target;
        if list == 0 || len(&db.items[list].values) > 192 { return false; }
        for i in 0..len(&db.items[list].values) {
            let id: USize = db.items[list].values[i].target;
            if id == 0 || g.failed { return false; }
            let title: AkSceneSpan = db.items[id].kind;
            if ak_scene_equals(input,title,utf8_bytes("Function210")) || (nested && ak_map_portal(input,title) != 0) { continue; }
            if ak_map_set(input,&*db,g,id) { continue; }
            let key: USize = ak_map_node(input,&*db,g,id,relief);
            g.links[db.base+id] = key;
        }
        return !g.failed;
    }

    fn ak_map_import(input: Slice<U8>, relief: F32) -> AkMapGraph {
        let mut db: AkMapData = zero<AkMapData>();
        let mut g: AkMapGraph = zero<AkMapGraph>();
        if !ak_map_append(input,&mut db,&mut g,relief,false) { g.failed = true; return move g; }
        let list: USize = ak_map_get(input,&db,0,"generators").target;
        for i in 0..len(&db.items[list].values) {
            let id: USize = db.items[list].values[i].target;
            if ak_scene_equals(input,db.items[id].kind,utf8_bytes("Function210")) { g.failed = true; return move g; }
        }
        return ak_map_finish(&mut g);
    }

    fn ak_map_finish(graph: &mut AkMapGraph) -> AkMapGraph {
        let mut g: AkMapGraph = move *graph;
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        for i in 0..len(&g.nodes) {
            let a: USize = ak_map_ref(&g,g.nodes[i].a);
            let b: USize = ak_map_ref(&g,g.nodes[i].b);
            g.nodes[i].a = a; g.nodes[i].b = b;
        }
        for i in 0..len(&g.branches) {
            let w: USize = ak_map_ref(&g,g.branches[i].weight);
            g.branches[i].weight = w;
        }
        if !ak_land_order(&g.nodes,&mut order) { g.failed = true; return move g; }
        // Keep disconnected branches editable. Never bake an invalid height
        // or a dangling vegetation output when a Unity-only input is missing.
        let mut ready: Array<Bool,193> = zero<Array<Bool,193>>();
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
            for k in 0..len(&g.branches) {
                if g.branches[k].weight > j+1 { g.branches[k].weight = g.branches[k].weight-1; }
            }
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
