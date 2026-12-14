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

    fn ak_map_file(path: Slice<U8>, relief: F32, tree: &mut AkMapTree, depth: USize) -> AkMapGraph {
        let mut error: AkMapGraph = zero<AkMapGraph>(); error.failed = true;
        if depth >= 8 || tree.count >= 32 { return move error; }
        let source: OsRead = os_file_read(path,8388608);
        if source.status != 0 || tree.total+len(&source.bytes) > 33554432 { return move error; }
        tree.total = tree.total+len(&source.bytes); tree.count = tree.count+1;
        let mut g: AkMapGraph = ak_map_import(slice(&source.bytes,0,len(&source.bytes)),relief);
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
