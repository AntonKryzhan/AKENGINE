module ak.editor.land_forests
import ak.editor.land_recipes

native {
    record AkForestSelection repr(C) {
        grid: USize; count: USize; at: USize; output: USize; mix: USize; entries: USize; entry: USize;
        holes: USize; hole: USize; pin: USize; scale: USize; cluster: USize; layer: USize; wet: USize; slope: USize; band: USize;
    }

    fn ak_forest_selection(s: &AkLandStudio) -> AkForestSelection {
        let mut r: AkForestSelection = zero<AkForestSelection>();
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k == 125 { r.grid = i+1; }
            if k == 124 {
                if r.count == 0 || s.forest.biome == r.count { r.at = r.count; r.output = i+1; }
                r.count = r.count+1;
            }
            if k == 127 {
                if r.holes == 0 || s.forest.hole == r.holes { r.hole = i+1; r.pin = s.nodes[i].a; }
                r.holes = r.holes+1;
            }
        }
        if r.output == 0 { return r; }
        r.scale = s.nodes[r.output-1].a;
        r.cluster = ak_land_find(&s.nodes,r.scale,123);
        r.layer = ak_land_find(&s.nodes,r.scale,122);
        r.wet = ak_land_find(&s.nodes,r.scale,121);
        r.slope = ak_land_find(&s.nodes,r.scale,120);
        r.band = ak_land_find(&s.nodes,r.scale,119);
        let mut current: USize = s.nodes[r.output-1].b;
        for i in 0..len(&s.nodes) {
            if current == 0 || current > len(&s.nodes) || s.nodes[current-1].kind != 126 { break; }
            if i == 0 || i == s.forest.species { r.mix = current; r.entry = i; }
            r.entries = r.entries+1; current = s.nodes[current-1].b;
        }
        return r;
    }

    fn ak_forest_row(s: &AkLandStudio) -> I32 {
        let mut top: I32 = -119;
        for i in 0..len(&s.nodes) { if s.nodes[i].y > top { top = s.nodes[i].y; } }
        if top > 7750 { return -1-cast<I32>(len(&s.nodes)/4); }
        return 1+top/119;
    }

    fn ak_forest_add(s: &mut AkLandStudio, original: Bool) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        if len(&s.nodes)+10 > 192 { return false; }
        // A newly selected, unbaked tile has a sample graph in the editor.
        // Do not commit the sample relief and paint when planting that tile.
        if original && s.cursor == 1 && r.output == 0 && s.preview.height != 0 {
            resize(&mut s.nodes,0);
        }
        let mut h: USize = 0;
        for i in 0..len(&s.nodes) { if s.nodes[i].kind == 12 { h = i+1; } }
        let mut stream: Bool = false;
        for i in 0..len(&s.nodes) { if s.nodes[i].kind == 81 && s.nodes[i].amount > 0.0 { stream = true; } }
        if !stream { h = 0; }
        let y: I32 = ak_forest_row(&*s);
        if r.grid == 0 { ak_recipe_node(s,125,0,0,3.0,131.0,0,y+1); }
        let band: USize = ak_recipe_node(s,119,h,0,0.0,8000.0,0,y);
        let slope: USize = ak_recipe_node(s,120,band,0,0.0,35.0,1,y);
        let wet: USize = ak_recipe_node(s,121,slope,0,0.0,1.0,2,y);
        let layer: USize = ak_recipe_node(s,122,wet,0,0.0,0.2,3,y);
        let patch: USize = ak_recipe_node(s,123,layer,0,25.0,0.6,4,y);
        let scale: USize = ak_recipe_node(s,75,patch,0,0.8,1.25,5,y);
        let tree: USize = ak_recipe_node(s,96,0,0,9.0,1.0,4,y+1);
        let mix: USize = ak_recipe_node(s,126,tree,0,1.0,1.0,5,y+1);
        let output: USize = ak_recipe_node(s,124,scale,mix,220.0,1.0,6,y);
        s.forest.biome = r.count; s.forest.species = 0; s.forest.tab = 0;
        ak_land_select_node(s,output); ak_land_preview(s);
        return true;
    }

    fn ak_forest_add_source(s: &mut AkLandStudio, source: USize) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        if r.output == 0 || len(&s.nodes) >= 192 || source == 0 || source > len(&s.nodes) ||
            !ak_world_port(126,s.nodes[source-1].kind,false) { return false; }
        let first: USize = s.nodes[r.output-1].b;
        let y: I32 = ak_forest_row(&*s);
        let id: USize = ak_recipe_node(s,126,source,first,1.0,1.0,5,y);
        s.nodes[r.output-1].b = id;
        s.forest.species = 0; s.forest.tab = 1;
        ak_land_select_node(s,id); ak_land_preview(s);
        return true;
    }

    fn ak_forest_tree(s: &mut AkLandStudio, kind: USize) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        if r.output == 0 || len(&s.nodes)+2 > 192 { return false; }
        let mut id: USize = 0;
        if kind == 6 {
            let y: I32 = ak_forest_row(&*s);
            id = ak_recipe_node(s,96,0,0,9.0,1.0,4,y);
        } else {
            if len(&s.nodes)+22 > 192 { return false; }
            id = ak_recipe_tree_nodes(s,kind);
        }
        return ak_forest_add_source(s,id);
    }

    fn ak_forest_file(s: &mut AkLandStudio, path: Slice<U8>) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        if r.output == 0 || len(&s.nodes)+2 > 192 || len(path) == 0 { return false; }
        let mut file: USize = 0;
        for i in 0..len(&s.forest.files) {
            if ak_edit_equal(&s.forest.files[i].path,path) { file = i+1; break; }
        }
        if file == 0 {
            push(&mut s.forest.files,AkForestSource(ak_text_copy(path)));
            file = len(&s.forest.files);
        }
        let y: I32 = ak_forest_row(&*s);
        let id: USize = ak_recipe_node(s,77,0,0,0.0,cast<F32>(file),4,y);
        return ak_forest_add_source(s,id);
    }

    fn ak_forest_clearing(s: &mut AkLandStudio, x: F32, z: F32) -> Bool {
        if len(&s.nodes)+2 > 192 || !(abs(x) <= 65536.0 && abs(z) <= 65536.0) { return false; }
        let r: AkForestSelection = ak_forest_selection(&*s);
        let y: I32 = ak_forest_row(&*s);
        let pin: USize = ak_recipe_node(s,93,0,0,x,z,1,y);
        let id: USize = ak_recipe_node(s,127,pin,0,6.0,1.0,2,y);
        s.forest.hole = r.holes; s.forest.pick = false;
        ak_land_select_node(s,id); ak_land_preview(s);
        return true;
    }

    fn ak_forest_users(s: &AkLandStudio, id: USize) -> USize {
        let mut count: USize = 0;
        for i in 0..len(&s.nodes) { if s.nodes[i].a == id || s.nodes[i].b == id { count = count+1; } }
        return count;
    }

    // Remove just the private chain. Preserve resources shared with another output
    // and leave terrain heights, camera paths and artist-authored B masks intact.
    fn ak_forest_remove(s: &mut AkLandStudio, what: USize) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        let mut id: USize = r.output;
        if what == 1 {
            if r.mix == 0 || r.entries < 2 { return false; }
            let mut parent: USize = r.output;
            for i in 0..r.entry {
                parent = s.nodes[parent-1].b;
                if ak_forest_users(&*s,parent) > 1 { return false; }
            }
            id = r.mix; s.nodes[parent-1].b = s.nodes[id-1].b; s.forest.species = 0;
            if ak_forest_users(&*s,id) > 0 { ak_land_preview(s); return true; }
        }
        if what == 2 { id = r.hole; s.forest.hole = 0; }
        if id == 0 { return false; }
        let mut remove: Array<Bool,193> = zero<Array<Bool,193>>();
        remove[id] = true;
        for round in 0..len(&s.nodes) {
            let mut more: Bool = false;
            for i in 0..len(&s.nodes) {
                if !remove[i+1] { continue; }
                let n: AkLandNode = s.nodes[i];
                for port in 0..2 {
                    let mut src: USize = n.a;
                    if port == 1 {
                        if n.kind != 124 && (n.kind != 126 || what == 1) { continue; }
                        src = n.b;
                    }
                    if src == 0 || remove[src] || n.kind == 119 { continue; }
                    let k: USize = s.nodes[src-1].kind;
                    if k < 119 && k != 75 && k != 77 && k != 93 && k != 96 && !(k >= 99 && k <= 116) { continue; }
                    let mut used: Bool = false;
                    for j in 0..len(&s.nodes) {
                        if !remove[j+1] && (s.nodes[j].a == src || s.nodes[j].b == src) { used = true; break; }
                    }
                    if !used { remove[src] = true; more = true; }
                }
            }
            if !more { break; }
        }
        let size: USize = len(&s.nodes);
        for i in 0..size {
            if remove[size-i] { s.selected = size-i; ak_land_remove_node(s); }
        }
        if what == 0 { s.forest.biome = 0; s.forest.species = 0; }
        let now: AkForestSelection = ak_forest_selection(&*s);
        ak_land_select_node(s,now.output); ak_land_preview(s);
        return true;
    }


    // A forest-only edit must not re-bake a sculpted surface, regenerate painted
    // borders or remove any legacy population. Detect changed terrain recipes.
    fn ak_forest_same_land(s: &AkLandStudio, t: &AkTerrain) -> Bool {
        for j in 0..len(&t.nodes) {
            let n: AkLandNode = t.nodes[j];
            if n.kind >= 119 || (n.kind >= 99 && n.kind <= 116) ||
                n.kind == 77 || n.kind == 96 || n.kind == 75 || n.kind == 93 { continue; }
            if j >= len(&s.nodes) { return false; }
            let q: AkLandNode = s.nodes[j];
            if n.kind != q.kind || n.a != q.a || n.b != q.b || n.amount != q.amount || n.detail != q.detail { return false; }
        }
        for j in len(&t.nodes)..len(&s.nodes) {
            let k: USize = s.nodes[j].kind;
            if k < 119 && ak_land_output(k) { return false; }
        }
        return true;
    }

    fn ak_forest_prototype(w: &mut AkWorld, owner: AkEntityId, path: Slice<U8>) -> AkEntityId {
        for j in 0..len(&w.order) {
            let item: &AkEntity = &w.entities[cast<USize>(w.order[j])-1];
            if item.family.detail == 3 && item.family.parent.index == owner.index && ak_edit_equal(&item.mesh.mesh,path) {
                return ak_ecs_id_at(&*w,j);
            }
        }
        let name: Buffer<U8> = ak_edit_unique_name(&*w,utf8_bytes("Forest source"),cast<U64>(len(&w.order)+1));
        let id: AkEntityId = ak_ecs_create(w,move name);
        if id.index == 0 { return id; }
        let pos: AkWorldPosition = ak_ecs_position(&w.entities[cast<USize>(owner.index)-1]);
        let obj: &mut AkEntity = &mut w.entities[cast<USize>(id.index)-1];
        ak_ecs_set_transform(obj,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_edit_position(obj,pos);
        ak_ecs_set_mesh(obj,AkEntityMesh(ak_text_copy(path),ak_text_copy(utf8_bytes("builtin:default"))));
        obj.family.parent = owner; obj.family.detail = 3;
        return id;
    }

    fn ak_forest_referenced(w: &AkWorld, id: AkEntityId) -> Bool {
        for j in 0..len(&w.order) {
            let t: &AkTerrain = &w.entities[cast<USize>(w.order[j])-1].terrain;
            if t.scatter == id.index && t.scatter_generation == id.generation { return true; }
            for i in 0..len(&t.nodes) {
                let n: AkLandNode = t.nodes[i];
                if n.kind == 77 && n.amount == cast<F32>(id.index) && n.detail == cast<F32>(id.generation) { return true; }
            }
        }
        return false;
    }

    // Resolve temporary Project paths only on the candidate document. Undo and
    // cancelled edits never strand an entity at the centre of the forest.
    fn ak_forest_bind(w: &mut AkWorld, owner: AkEntityId, s: &AkLandStudio) -> Bool {
        let slot: USize = cast<USize>(owner.index)-1;
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            if (n.kind == 119 || n.kind == 120 || n.kind == 121) && n.amount > n.detail { return false; }
            if n.kind == 124 {
                if n.a == 0 || n.b == 0 || s.nodes[n.a-1].amount > s.nodes[n.a-1].detail ||
                    ak_land_find(&s.nodes,n.a,119) == 0 { return false; }
            }
            if n.kind != 126 || n.a == 0 || s.nodes[n.a-1].kind != 77 { continue; }
            let source: AkLandNode = s.nodes[n.a-1];
            let mut id: AkEntityId = AkEntityId(cast<U32>(source.amount),cast<U32>(source.detail));
            if id.index == 0 {
                let pending: USize = cast<USize>(source.detail);
                if pending == 0 || pending > len(&s.forest.files) { return false; }
                let path: &Buffer<U8> = &s.forest.files[pending-1].path;
                id = ak_forest_prototype(w,owner,slice(path,0,len(path)));
            } else {
                if ak_ecs_row(&*w,id) == 0 { return false; }
                let obj: &AkEntity = &w.entities[cast<USize>(id.index)-1];
                if (obj.components & U32(17)) != 17 || obj.terrain.cells != 0 { return false; }
                if obj.family.detail == 3 && obj.family.parent.index != owner.index {
                    let path: Buffer<U8> = ak_edit_copy(&obj.mesh.mesh);
                    id = ak_forest_prototype(w,owner,slice(&path,0,len(&path)));
                }
            }
            if id.index == 0 || id.index > 16777215 || id.generation > 16777215 { return false; }
            w.entities[slot].terrain.nodes[n.a-1].amount = cast<F32>(id.index);
            w.entities[slot].terrain.nodes[n.a-1].detail = cast<F32>(id.generation);
        }
        let mut old: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        for i in 0..len(&w.order) {
            let id: AkEntityId = ak_ecs_id_at(&*w,i);
            let f: AkFamily = w.entities[cast<USize>(id.index)-1].family;
            if f.detail == 3 && f.parent.index == owner.index && !ak_forest_referenced(&*w,id) { push(&mut old,id); }
        }
        if len(&old) != 0 { ak_edit_remove_group(w,&old); }
        return true;
    }
}
