module ak.editor.land_biomes
import ak.editor.land_import

native {
    record AkMapFile repr(C) { name: Buffer<U8>; id: AkAssetGuid; active: Bool; }
    record AkMapTree repr(C) { files: Buffer<AkMapFile>; total: USize; count: USize; scanned: Bool; }

    // Only pair regular sibling files seen in the directory. A GUID cannot supply a path.
    fn ak_map_index(tree: &mut AkMapTree, path: Slice<U8>) -> Bool {
        let mut folder: Buffer<U8> = ak_text_copy(slice(&path,0,ak_settings_parent(path)));
        if len(&folder) == 0 { push(&mut folder,U8(46)); }
        let root: Slice<U8> = slice(&folder,0,len(&folder));
        let mut dir: OsDirectory = os_open_directory(root);
        if dir.status != 0 { return false; }
        let mut meta: Buffer<AkMapFile> = buffer<AkMapFile>(0);
        let mut part: Buffer<U8> = buffer<U8>(4096);
        for i in 0..8192 {
            let item: OsDirectoryEntry = os_directory_next(&mut dir,&mut part);
            if item.status != 0 { return false; }
            if item.kind == 0 { break; }
            if i == 8191 { return false; }
            if item.kind != 1 { continue; }
            let name: Slice<U8> = slice(&part,0,item.count);
            if ak_asset_has_extension(name,utf8_bytes(".asset")) {
                if len(&tree.files) == 1024 { return false; }
                let mut file: AkMapFile = zero<AkMapFile>();
                file.name = ak_asset_join(root,name);
                push(&mut tree.files,move file);
            } else if ak_asset_has_extension(name,utf8_bytes(".asset.meta")) {
                if len(&meta) == 1024 { return false; }
                let mut file: AkMapFile = zero<AkMapFile>();
                file.name = ak_asset_join(root,name);
                push(&mut meta,move file);
            }
        }
        for j in 0..len(&meta) {
            let name: Slice<U8> = slice(&meta[j].name,0,len(&meta[j].name));
            for i in 0..len(&tree.files) {
                if !ak_text_equal(slice(&tree.files[i].name,0,len(&tree.files[i].name)),slice(&name,0,len(name)-5)) { continue; }
                let data: OsRead = os_file_read(name,16384);
                if data.status == 0 { tree.files[i].id = ak_map_guid(slice(&data.bytes,0,len(&data.bytes))); }
                break;
            }
        }
        tree.scanned = true;
        return true;
    }

    fn ak_map_merge(g: &mut AkMapGraph, child: &AkMapGraph, weight: USize, layer: USize) -> USize {
        let base: USize = len(&g.nodes);
        if base+len(&child.nodes) > 192 { g.failed = true; return 0; }
        let mut left: I32 = 8192; let mut top: I32 = 8192;
        for i in 0..len(&child.nodes) {
            if child.nodes[i].x < left { left = child.nodes[i].x; }
            if child.nodes[i].y < top { top = child.nodes[i].y; }
        }
        let mut height: USize = 0;
        for i in 0..len(&child.nodes) {
            let mut n: AkLandNode = child.nodes[i];
            n.x = n.x-left-6500+cast<I32>(layer%4)*3400;
            n.y = n.y-top+1400+cast<I32>(layer/4)*2050;
            if n.x > 7800 { n.x = 7800; }
            if n.y > 8000 { n.y = 8000; }
            if n.a != 0 { n.a = base+n.a; }
            if n.b != 0 { n.b = base+n.b; }
            if n.kind == 12 {
                n.kind = 4; n.b = weight; n.amount = 1.0; n.detail = 0.0;
                height = base+i+1;
            }
            push(&mut g.nodes,n);
        }
        for i in base..base+len(&child.nodes) {
            let n: AkLandNode = g.nodes[i];
            if !ak_land_output(n.kind) { continue; }
            let mask: USize = ak_map_add(g,4,n.a,weight,1.0,0.0,n.x,n.y);
            g.nodes[i].a = mask;
            g.nodes[i].x = n.x+136;
        }
        g.skipped = g.skipped+child.skipped;
        return height;
    }

    fn ak_map_label(bytes: Slice<U8>, db: &AkMapData, id: USize) -> Buffer<U8> {
        let title: AkSceneSpan = db.items[id].kind;
        if ak_scene_equals(bytes,title,utf8_bytes("BrushReadHeight206")) || ak_scene_equals(bytes,title,utf8_bytes("BrushWriteHeight206")) {
            return ak_text_copy(utf8_bytes("Height"));
        }
        if ak_scene_equals(bytes,title,utf8_bytes("BrushReadTextureSet")) || ak_scene_equals(bytes,title,utf8_bytes("BrushWriteTextureSet")) {
            return ak_text_copy(utf8_bytes("Maps Set"));
        }
        let name: USize = ak_map_get(bytes,db,id,"name").target;
        let span: AkSceneSpan = db.items[name].label;
        return ak_text_copy(slice(&bytes,span.start,span.count));
    }

    fn ak_map_bind_ports(input: Slice<U8>, db: &AkMapData, call: USize, child: Slice<U8>, sub: &AkMapData, graph: &mut AkMapGraph) -> Bool {
        let list: USize = ak_map_get(child,sub,0,"generators").target;
        let mut matched: Buffer<Bool> = buffer<Bool>(len(&sub.items));
        for direction in 1..3 {
            let mut ports: USize = ak_map_get(input,db,call,"inlets").target;
            if direction == 2 { ports = ak_map_get(input,db,call,"outlets").target; }
            if ports == 0 { continue; }
            if len(&db.items[ports].values) > 192 { return false; }
            for j in 0..len(&db.items[ports].values) {
                let key: USize = db.items[ports].values[j].target;
                if key == 0 || ak_map_get(input,db,key,"gen").target != call { return false; }
                let text_: Buffer<U8> = ak_map_label(input,db,key);
                let name: Slice<U8> = slice(&text_,0,len(&text_));
                if len(name) == 0 || len(name) > 1024 { return false; }
                let mut target: USize = 0;
                for k in 0..len(&sub.items[list].values) {
                    let at: USize = sub.items[list].values[k].target;
                    if ak_map_portal(child,sub.items[at].kind) != direction { continue; }
                    let label: Buffer<U8> = ak_map_label(child,sub,at);
                    if !ak_text_equal(name,slice(&label,0,len(&label))) { continue; }
                    if target != 0 || matched[at] { return false; }
                    target = at;
                }
                if target == 0 { return false; }
                matched[target] = true;
                for lane in 0..3 {
                    if direction == 1 {
                        graph.links[sub.base+target+lane*len(&sub.items)] = ak_map_lane(db,db.incoming[key],lane);
                    } else {
                        let source: USize = ak_map_lane(sub,sub.incoming[target],lane);
                        graph.links[db.base+key+lane*len(&db.items)] = source;
                        if j == 0 { graph.links[db.base+call+lane*len(&db.items)] = source; }
                    }
                }
            }
        }
        return true;
    }

    fn ak_map_calls(input: Slice<U8>, db: &AkMapData, g: &mut AkMapGraph, path: Slice<U8>, relief: F32, tree: &mut AkMapTree, depth: USize) -> Bool {
        let list: USize = ak_map_get(input,db,0,"generators").target;
        for i in 0..len(&db.items[list].values) {
            let id: USize = db.items[list].values[i].target;
            if !ak_scene_equals(input,db.items[id].kind,utf8_bytes("Function210")) { continue; }
            if ak_map_get(input,db,id,"enabled").number == 0.0 {
                let a: USize = ak_map_get(input,db,id,"inlets").target;
                let b: USize = ak_map_get(input,db,id,"outlets").target;
                if a == 0 || b == 0 || len(&db.items[b].values) > 192 { return false; }
                for j in 0..len(&db.items[b].values) {
                    if j >= len(&db.items[a].values) { break; }
                    let src: USize = db.items[a].values[j].target;
                    let dst: USize = db.items[b].values[j].target;
                    if src == 0 || dst == 0 { return false; }
                    for lane in 0..3 { g.links[db.base+dst+lane*len(&db.items)] = ak_map_lane(db,db.incoming[src],lane); }
                }
                continue;
            }
            if depth >= 7 || tree.count >= 32 || (!tree.scanned && !ak_map_index(tree,path)) { return false; }
            let params: USize = ak_map_get(input,db,id,"ovd").target;
            if params != 0 && ak_map_get(input,db,params,"serializedDict").target != 0 { g.skipped = g.skipped+1; }
            let ref_: USize = ak_map_get(input,db,id,"subGraph").target;
            let guid: AkAssetGuid = db.items[ref_].guid;
            if guid.low == 0 && guid.high == 0 { return false; }
            let mut at: USize = len(&tree.files);
            for j in 0..len(&tree.files) {
                if !ak_asset_same_guid(tree.files[j].id,guid) { continue; }
                if tree.files[j].active || at < len(&tree.files) { return false; }
                at = j;
            }
            if at == len(&tree.files) { return false; }
            let file: OsRead = os_file_read(slice(&tree.files[at].name,0,len(&tree.files[at].name)),8388608);
            if file.status != 0 || tree.total+len(&file.bytes) > 33554432 { return false; }
            tree.total = tree.total+len(&file.bytes); tree.count = tree.count+1;
            let child: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
            let mut sub: AkMapData = zero<AkMapData>();
            let first: USize = len(&g.nodes);
            if !ak_map_append(child,&mut sub,g,relief,true) || !ak_map_bind_ports(input,db,id,child,&sub,g) { return false; }
            let band: I32 = cast<I32>(tree.count-2);
            let mut left: I32 = 8192; let mut top: I32 = 8192;
            for k in first..len(&g.nodes) {
                if g.nodes[k].x < left { left = g.nodes[k].x; }
                if g.nodes[k].y < top { top = g.nodes[k].y; }
            }
            for k in first..len(&g.nodes) {
                g.nodes[k].x = cast<I32>(ak_math_clamp(cast<F32>(g.nodes[k].x-left-7400+(band%5)*3050),-8192.0,8192.0));
                g.nodes[k].y = cast<I32>(ak_math_clamp(cast<F32>(g.nodes[k].y-top-7400+(band/5)*2360),-8192.0,8192.0));
            }
            tree.files[at].active = true;
            let valid: Bool = ak_map_calls(child,&sub,g,path,relief,tree,depth+1);
            tree.files[at].active = false;
            if !valid { return false; }
        }
        return true;
    }

    fn ak_map_file(path: Slice<U8>, relief: F32, tree: &mut AkMapTree, depth: USize) -> AkMapGraph {
        let mut error: AkMapGraph = zero<AkMapGraph>(); error.failed = true;
        if depth >= 8 || tree.count >= 32 { return move error; }
        let source: OsRead = os_file_read(path,8388608);
        if source.status != 0 || tree.total+len(&source.bytes) > 33554432 { return move error; }
        tree.total = tree.total+len(&source.bytes); tree.count = tree.count+1;
        let input: Slice<U8> = slice(&source.bytes,0,len(&source.bytes));
        let mut db: AkMapData = zero<AkMapData>();
        let mut staging: AkMapGraph = zero<AkMapGraph>();
        if !ak_map_append(input,&mut db,&mut staging,relief,false) || !ak_map_calls(input,&db,&mut staging,path,relief,tree,depth) { return move error; }
        let mut g: AkMapGraph = ak_map_finish(&mut staging);
        if g.failed || len(&g.branches) == 0 { return move g; }
        if !tree.scanned && !ak_map_index(tree,path) { return move error; }
        let mut height: USize = 0;
        for j in 0..len(&g.branches) {
            let branch: AkMapBranch = g.branches[len(&g.branches)-1-j];
            let mut found: USize = len(&tree.files);
            if branch.guid.low != 0 || branch.guid.high != 0 {
                for i in 0..len(&tree.files) {
                    if !ak_asset_same_guid(tree.files[i].id,branch.guid) { continue; }
                    if found < len(&tree.files) || tree.files[i].active { return move error; }
                    found = i;
                }
            }
            if found == len(&tree.files) || branch.weight == 0 { g.skipped = g.skipped+1; continue; }
            tree.files[found].active = true;
            let name: Buffer<U8> = ak_text_copy(slice(&tree.files[found].name,0,len(&tree.files[found].name)));
            let child: AkMapGraph = ak_map_file(slice(&name,0,len(&name)),relief,tree,depth+1);
            tree.files[found].active = false;
            if child.failed { return move error; }
            let term: USize = ak_map_merge(&mut g,&child,branch.weight,j);
            if g.failed { return move error; }
            if term == 0 { continue; }
            if height == 0 { height = term; }
            else { height = ak_map_add(&mut g,31,height,term,1.0,0.0,7000,cast<I32>(j)*136); }
        }
        if height != 0 { ak_map_add(&mut g,12,height,0,relief,0.0,7160,0); }
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if !ak_land_order(&g.nodes,&mut order) { g.failed = true; }
        return move g;
    }
}
