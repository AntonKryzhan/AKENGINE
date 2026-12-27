module ak.editor.land_forests
import ak.editor.land_recipes

native {
    record AkForestSelection repr(C) {
        sway: Array<USize,5>;
        grid: USize; count: USize; at: USize; output: USize; mix: USize; entries: USize; entry: USize;
        covers: USize; floor_id: USize; layer_at: USize; sizes: USize; light: USize; niche: USize; custom: USize;
        holes: USize; hole: USize; pin: USize; scale: USize; cluster: USize; layer: USize; wet: USize; slope: USize; band: USize;
    }

    fn ak_forest_selection(s: &AkLandStudio) -> AkForestSelection {
        let mut r: AkForestSelection = zero<AkForestSelection>();
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k == 125 { r.grid = i+1; }
            if k == 136 {
                let mut id: USize = i+1;
                for j in 0..5 {
                    if id == 0 || id > len(&s.nodes) || s.nodes[id-1].kind != 136-j { break; }
                    r.sway[4-j] = id; id = s.nodes[id-1].a;
                }
            }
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
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind != 128 || s.nodes[i].a != r.output { continue; }
            if r.covers == 0 || s.forest.cover == r.covers {
                r.floor_id = i+1; r.layer_at = r.covers;
                r.sizes = s.nodes[i].b;
            }
            r.covers = r.covers+1;
        }
        if r.sizes != 0 {
            r.custom = s.nodes[r.sizes-1].b;
            r.light = s.nodes[r.sizes-1].a;
            if r.light != 0 { r.niche = s.nodes[r.light-1].a; }
        }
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
        if !ak_forest_insert(s,original) { return false; }
        ak_land_preview(s);
        return true;
    }

    fn ak_forest_insert(s: &mut AkLandStudio, original: Bool) -> Bool {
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
        ak_land_select_node(s,output);
        return true;
    }

    fn ak_forest_motion_edit(s: &mut AkLandStudio, r: AkForestSelection, op: USize) -> Bool {
        let mut id: USize = r.sway[4];
        if op == 0 {
            if id == 0 { return false; }
            let mut remove: Array<Bool,193> = zero<Array<Bool,193>>();
            for j in 0..5 {
                let k: USize = r.sway[4-j];
                if k == 0 || (j != 0 && ak_forest_users(&*s,k) > 1) { break; }
                remove[k] = true;
            }
            let n: USize = len(&s.nodes);
            for j in 0..n { if remove[n-j] { s.selected = n-j; ak_land_remove_node(s); } }
            id = ak_forest_selection(&*s).output;
        } else if id == 0 {
            if len(&s.nodes)+5 > 192 { return false; }
            let y: I32 = ak_forest_row(&*s);
            for k in 132..137 { id = ak_recipe_node(s,k,id,0,ak_world_amount_default(k),ak_world_detail_default(k),cast<I32>(k-132),y); }
        } else if op == 1 { s.nodes[id-1].amount = 1.0-s.nodes[id-1].amount; }
        else {
            for j in 0..5 {
                let k: USize = r.sway[j];
                if k == 0 { return false; }
                s.nodes[k-1].amount = ak_world_amount_default(j+132); s.nodes[k-1].detail = ak_world_detail_default(j+132);
            }
        }
        ak_land_select_node(s,id); ak_land_preview(s);
        return true;
    }

    fn ak_cover_name(family: USize) -> Utf8 {
        let names: Array<Utf8,6> = array<Array<Utf8,6>>("Fern","Grass","Shrub","Rock","Reed","Bloom");
        if family < 1 || family > 6 { return ""; }
        return names[family-1];
    }

    fn ak_cover_defaults(s: &mut AkLandStudio, layer: USize, family: USize) -> Unit {
        let sizes: USize = s.nodes[layer-1].b;
        let light: USize = s.nodes[sizes-1].a; let niche: USize = s.nodes[light-1].a;
        let density: Array<F32,6> = array<Array<F32,6>>(950.0,2650.0,340.0,185.0,1250.0,680.0);
        let shade: Array<F32,6> = array<Array<F32,6>>(0.9,-0.72,0.18,0.0,-0.42,-0.87);
        let gap: Array<F32,6> = array<Array<F32,6>>(0.28,0.26,0.88,0.83,0.32,0.32);
        let wet: Array<F32,6> = array<Array<F32,6>>(0.45,0.0,0.15,-0.36,0.52,0.08);
        let patch: Array<F32,6> = array<Array<F32,6>>(4.0,6.0,9.0,12.0,3.0,5.0);
        let lo: Array<F32,6> = array<Array<F32,6>>(0.66,0.54,0.63,0.23,0.62,0.7);
        let hi: Array<F32,6> = array<Array<F32,6>>(1.35,1.18,1.54,1.85,1.45,1.26);
        let i: USize = family-1;
        s.nodes[layer-1].amount = cast<F32>(family); s.nodes[layer-1].detail = density[i];
        s.nodes[sizes-1].amount = lo[i]; s.nodes[sizes-1].detail = hi[i];
        s.nodes[light-1].amount = shade[i]; s.nodes[light-1].detail = gap[i];
        s.nodes[niche-1].amount = wet[i]; s.nodes[niche-1].detail = patch[i];
    }

    // Family zero adds the missing habitat rules as one undoable edit.
    fn ak_cover_add(s: &mut AkLandStudio, family: USize) -> Bool {
        if !ak_cover_insert(s,family) { return false; }
        ak_land_preview(s);
        return true;
    }

    fn ak_cover_insert(s: &mut AkLandStudio, family: USize) -> Bool {
        let r: AkForestSelection = ak_forest_selection(&*s);
        if r.output == 0 || family > 6 { return false; }
        let mut present: Array<Bool,7> = zero<Array<Bool,7>>();
        let mut missing: USize = 6;
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            if n.kind != 128 || n.a != r.output { continue; }
            let k: USize = cast<USize>(n.amount);
            if !present[k] { present[k] = true; missing = missing-1; }
        }
        if family != 0 { missing = 1; }
        if missing == 0 || len(&s.nodes)+missing*4 > 192 { return false; }
        let mut selected: USize = 0;
        for k in 1..7 {
            if (family == 0 && present[k]) || (family != 0 && k != family) { continue; }
            let y: I32 = ak_forest_row(&*s);
            let niche: USize = ak_recipe_node(s,131,0,0,0.0,0.0,4,y);
            let light: USize = ak_recipe_node(s,130,niche,0,0.0,0.0,5,y);
            let sizes: USize = ak_recipe_node(s,129,light,0,1.0,1.0,6,y);
            let id: USize = ak_recipe_node(s,128,r.output,sizes,cast<F32>(k),0.0,7,y);
            ak_cover_defaults(s,id,k);
            if selected == 0 { selected = id; }
        }
        s.forest.cover = r.covers; s.forest.tab = 4;
        ak_land_select_node(s,selected);
        return true;
    }

    fn ak_cover_detach(s: &mut AkLandStudio, r: AkForestSelection) -> Bool {
        if r.sizes == 0 || r.custom == 0 { return false; }
        let sizes: USize = ak_forest_private(s,r.floor_id,r.sizes,false,false);
        if sizes == 0 { return false; }
        s.nodes[sizes-1].b = 0;
        if ak_forest_users(&*s,r.custom) == 0 {
            s.selected = r.custom;
            ak_land_remove_node(s);
        }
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

    // Copy only the shared suffix leading to the selected species or cover
    // scale. Check the full budget before changing any connection.
    fn ak_forest_private(s: &mut AkLandStudio, owner: USize, target: USize, attach: Bool, shared: Bool) -> USize {
        if owner == 0 || target == 0 { return 0; }
        let mut parent: USize = owner;
        let mut copies: USize = 0;
        let mut id: USize = s.nodes[parent-1].b;
        for i in 0..len(&s.nodes) {
            if id == 0 || id > len(&s.nodes) { return 0; }
            if copies != 0 || ak_forest_users(&*s,id) > 1 { copies = copies+1; }
            else { parent = id; }
            if id == target { break; }
            id = s.nodes[id-1].b;
        }
        let mut reserve: USize = 0;
        if attach && (copies != 0 || shared) { reserve = 1; }
        if id != target || len(&s.nodes)+copies+reserve > 192 { return 0; }
        for i in 0..copies {
            let old: AkLandNode = s.nodes[s.nodes[parent-1].b-1];
            let y: I32 = ak_forest_row(&*s);
            let fresh: USize = ak_recipe_node(s,old.kind,old.a,old.b,old.amount,old.detail,5,y);
            s.nodes[parent-1].b = fresh; parent = fresh;
        }
        return parent;
    }

    fn ak_forest_file(s: &mut AkLandStudio, path: Slice<U8>) -> Bool {
        let cover: Bool = s.forest.tab == 4;
        return ak_forest_link(s,path,cover,cover,false);
    }

    // One edit, even for an empty biome. Keep paths in graph history until
    // Apply so undo and palette changes cannot invalidate pending sources.
    fn ak_forest_link(s: &mut AkLandStudio, path: Slice<U8>, cover: Bool, replace: Bool, original: Bool) -> Bool {
        if len(path) == 0 { return false; }
        let mut r: AkForestSelection = ak_forest_selection(&*s);
        let first: Bool = r.output == 0;
        if first {
            if replace || (cover && len(&s.nodes)+15 > 192) || !ak_forest_insert(s,original) { return false; }
            r = ak_forest_selection(&*s);
            // The graph requires a species socket. A grass-only action should
            // not place the default pine alongside the requested ground cover.
            if cover { s.nodes[r.mix-1].amount = 0.0; }
        }
        if cover && !replace {
            if len(&s.nodes)+5 > 192 || !ak_cover_insert(s,2) { return false; }
            r = ak_forest_selection(&*s);
        }
        let adding: Bool = !cover && !first && !replace;
        let mut previous: USize = 0;
        let mut parent: USize = 0;
        if adding {
            if len(&s.nodes)+2 > 192 { return false; }
        } else {
            let mut owner: USize = r.output;
            let mut target: USize = r.mix;
            if cover { owner = r.floor_id; target = r.sizes; }
            if target == 0 { return false; }
            previous = s.nodes[target-1].a;
            if cover { previous = r.custom; }
            let shared: Bool = previous == 0 || ak_forest_users(&*s,previous) > 1;
            parent = ak_forest_private(s,owner,target,true,shared);
            if parent == 0 { return false; }
            if shared || parent != target { previous = 0; }
        }
        let mut file: USize = 0;
        for i in 0..len(&s.forest.files) {
            if ak_edit_equal(&s.forest.files[i].path,path) { file = i+1; break; }
        }
        if file == 0 {
            push(&mut s.forest.files,AkForestSource(ak_text_copy(path)));
            file = len(&s.forest.files);
        }
        if previous != 0 {
            let old: AkLandNode = s.nodes[previous-1];
            s.nodes[previous-1] = AkLandNode(77,0,0,0.0,cast<F32>(file),old.x,old.y);
            if old.kind == 109 && old.a != 0 && ak_forest_users(&*s,old.a) == 0 { ak_forest_prune(s,old.a,1); }
        } else {
            let y: I32 = ak_forest_row(&*s);
            let id: USize = ak_recipe_node(s,77,0,0,0.0,cast<F32>(file),4,y);
            if adding { return ak_forest_add_source(s,id); }
            if cover { s.nodes[parent-1].b = id; }
            else { s.nodes[parent-1].a = id; }
        }
        let current: AkForestSelection = ak_forest_selection(&*s);
        if cover { s.forest.tab = 4; ak_land_select_node(s,current.custom); }
        else { s.forest.tab = 1; ak_land_select_node(s,current.mix); }
        ak_land_preview(s);
        return true;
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
        if what == 3 { id = r.floor_id; s.forest.cover = 0; }
        if what == 2 { id = r.hole; s.forest.hole = 0; }
        if id == 0 { return false; }
        ak_forest_prune(s,id,what);
        if what == 0 { s.forest.biome = 0; s.forest.species = 0; }
        let now: AkForestSelection = ak_forest_selection(&*s);
        ak_land_select_node(s,now.output); ak_land_preview(s);
        return true;
    }

    fn ak_forest_prune(s: &mut AkLandStudio, id: USize, what: USize) -> Unit {
        let mut remove: Array<Bool,193> = zero<Array<Bool,193>>();
        remove[id] = true;
        if what == 0 {
            for j in 0..len(&s.nodes) {
                if s.nodes[j].kind == 128 && s.nodes[j].a == id { remove[j+1] = true; }
            }
        }
        for round in 0..len(&s.nodes) {
            let mut more: Bool = false;
            for i in 0..len(&s.nodes) {
                if !remove[i+1] { continue; }
                let n: AkLandNode = s.nodes[i];
                for port in 0..2 {
                    let mut src: USize = n.a;
                    if port == 1 {
                        if n.kind != 124 && n.kind != 128 && n.kind != 129 && (n.kind != 126 || what == 1) { continue; }
                        src = n.b;
                    }
                    if src == 0 || remove[src] || n.kind == 119 || n.kind == 131 || (n.kind == 128 && port == 0) { continue; }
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
    }

    // A forest-only edit must not re-bake a sculpted surface, regenerate painted
    // borders or remove any legacy population. Detect changed terrain recipes.
    // Number only the non-forest outputs and their transitive inputs. Removing
    // a private recipe can shift every later node without changing a height,
    // layer or scatter connection. Include sources shared with those outputs.
    fn ak_forest_land_index(nodes: &Buffer<AkLandNode>) -> Array<USize,193> {
        let mut order: Array<USize,193> = zero<Array<USize,193>>();
        for i in 0..len(nodes) {
            let k: USize = nodes[i].kind;
            if k < 119 && ak_land_output(k) { order[i+1] = 1; }
        }
        for pass_ in 0..len(nodes) {
            let mut more: Bool = false;
            for j in 0..len(nodes) {
                let id: USize = len(nodes)-j;
                if order[id] != 1 { continue; }
                order[id] = 2;
                let n: AkLandNode = nodes[id-1];
                if n.a != 0 && order[n.a] == 0 { order[n.a] = 1; more = true; }
                if n.b != 0 && order[n.b] == 0 { order[n.b] = 1; more = true; }
            }
            if !more { break; }
        }
        let mut count: USize = 0;
        for i in 0..len(nodes) {
            if order[i+1] != 0 { count = count+1; order[i+1] = count; }
        }
        return order;
    }

    fn ak_forest_same_land(s: &AkLandStudio, t: &AkTerrain) -> Bool {
        let old: Array<USize,193> = ak_forest_land_index(&t.nodes);
        let fresh: Array<USize,193> = ak_forest_land_index(&s.nodes);
        let mut i: USize = 0;
        for j in 0..len(&t.nodes) {
            if old[j+1] == 0 { continue; }
            while i < len(&s.nodes) && fresh[i+1] == 0 { i = i+1; }
            if i == len(&s.nodes) { return false; }
            let n: AkLandNode = t.nodes[j]; let q: AkLandNode = s.nodes[i];
            if n.kind != q.kind || old[n.a] != fresh[q.a] || old[n.b] != fresh[q.b] ||
                n.amount != q.amount || n.detail != q.detail { return false; }
            i = i+1;
        }
        for j in i..len(&s.nodes) { if fresh[j+1] != 0 { return false; } }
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
            if ak_palette_references(t,id.index,id.generation) { return true; }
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
            let mut ref_: USize = n.a;
            if n.kind >= 133 && n.kind <= 136 && n.a == 0 { return false; }
            if n.kind == 129 {
                if n.a == 0 || n.amount > n.detail { return false; }
                ref_ = n.b;
            } else if n.kind != 126 { continue; }
            if ref_ == 0 || s.nodes[ref_-1].kind != 77 { continue; }
            let source: AkLandNode = s.nodes[ref_-1];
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
            w.entities[slot].terrain.nodes[ref_-1].amount = cast<F32>(id.index);
            w.entities[slot].terrain.nodes[ref_-1].detail = cast<F32>(id.generation);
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
