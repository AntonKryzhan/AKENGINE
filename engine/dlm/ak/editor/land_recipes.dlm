module ak.editor.land_recipes
import ak.editor.land_graph

native {
    fn ak_recipe_node(s: &mut AkLandStudio, k: USize, a: USize, b: USize, amount: F32, detail: F32, x: I32, y: I32) -> USize {
        push(&mut s.nodes,AkLandNode(k,a,b,amount,detail,x*154,y*119));
        return len(&s.nodes);
    }

    fn ak_recipe_tree_nodes(s: &mut AkLandStudio, species: USize) -> USize {
        if species >= 6 || len(&s.nodes)+21 > 192 { return 0; }
        let mut top: I32 = -119;
        for j in 0..len(&s.nodes) { if s.nodes[j].y > top { top = s.nodes[j].y; } }
        if top > 7500 { top = -119; }
        let kinds: Array<USize,21> = array<Array<USize,21>>(99,100,101,102,111,103,113,114,104,102,103,113,115,105,106,107,108,110,112,116,109);
        let heights: Array<F32,6> = array<Array<F32,6>>(5.0,8.0,4.8,6.0,3.2,7.0);
        let angles: Array<F32,6> = array<Array<F32,6>>(58.0,83.0,71.0,37.0,68.0,91.0);
        let tones: Array<F32,6> = array<Array<F32,6>>(0.54,0.35,0.37,0.98,0.49,0.7);
        let colors: Array<F32,6> = array<Array<F32,6>>(0.32,0.08,0.57,0.48,0.96,0.27);
        let mut last: USize = 0;
        for j in 0..21 {
            let k: USize = kinds[j];
            let mut a: F32 = ak_world_amount_default(k); let mut b: F32 = ak_world_detail_default(k);
            if k == 99 { a = cast<F32>(731+species*449); }
            if k == 100 { a = heights[species]; if species == 3 { b = 0.11; } }
            if k == 101 { b = 0.055; if species == 1 { b = 0.015; } }
            if j == 3 { a = 12.0; b = 0.45; if species == 1 { a = 26.0; b = 0.21; } }
            if j == 4 { a = 0.31; if species == 1 { a = 0.09; } if species == 5 { a = 0.89; } }
            if j == 5 { a = angles[species]; b = 12.0; }
            if j == 8 { b = 0.21; if species == 1 { b = 0.94; } if species == 5 { b = -0.2; } }
            if j == 9 { a = 5.0; b = 0.42; if species == 2 { b = 0.88; } }
            if j == 10 && species == 2 { a = 105.0; b = 17.0; }
            if k == 115 && (species == 2 || species == 5) { b = 0.89; }
            if k == 105 {
                a = 8.0;
                if species == 1 { b = 2.0; a = 11.0; }
                if species == 2 || species == 3 { b = 3.0; }
                if species == 5 { b = 4.0; }
            }
            if k == 106 {
                a = 0.58; b = 0.34;
                if species == 1 { a = 0.64; b = 0.39; }
                if species == 2 { a = 0.45; b = 0.135; }
                if species == 5 { a = 0.91; b = 0.28; }
            }
            if k == 107 { b = tones[species]; }
            if k == 108 { b = colors[species]; }
            if k == 109 { a = 6400.0; }
            let mut col: I32 = cast<I32>(j%7);
            if j/7 == 1 { col = 6-col; }
            last = ak_recipe_node(s,k,last,0,a,b,col,1+top/119+cast<I32>(j/7));
        }
        return last;
    }

    fn ak_recipe_species(s: &mut AkLandStudio, species: USize) -> Bool {
        let last: USize = ak_recipe_tree_nodes(s,species);
        if last == 0 { return false; }
        ak_land_select_node(s,last); s.display = 2; s.wire = 0;
        ak_land_preview(s);
        return s.tree_id == last;
    }

    fn ak_recipe_world(s: &mut AkLandStudio, town: Bool) -> Unit {
        ak_land_copy_graph(s); resize(&mut s.nodes,0); s.wire = 0;
        let noise: USize = ak_recipe_node(s,1,0,0,2.0,4.0,0,0);
        let level: F32 = ak_math_clamp(s.domain.y+2.4,-8192.0,8192.0);
        let h: USize = ak_recipe_node(s,12,noise,0,5.0,level,1,0);
        let seed: F32 = s.values[14]; ak_recipe_node(s,81,h,0,1.0,seed,1,1);
        let land: USize = ak_recipe_node(s,71,h,0,0.05,500.0,2,0);
        let slope: USize = ak_recipe_node(s,72,land,0,0.0,43.0,3,0);
        let gate: USize = ak_recipe_node(s,73,slope,0,1.0,0.13,4,0);
        let gap: USize = ak_recipe_node(s,74,gate,0,2.6,251.0,4,1);
        let size: USize = ak_recipe_node(s,75,gap,0,0.71,1.24,5,1);
        let yaw: USize = ak_recipe_node(s,76,size,0,-180.0,180.0,6,1);
        ak_recipe_node(s,80,gate,0,1.0,320.0,5,0);
        let mix: USize = ak_recipe_node(s,74,gate,0,0.32,8181.0,6,0);
        ak_recipe_node(s,80,mix,0,2.0,160.0,7,0);
        let fir: USize = ak_recipe_node(s,96,0,0,9.0,0.9,3,2);
        let set: USize = ak_recipe_node(s,78,fir,0,1.0,0.95,4,2);
        let rock: USize = ak_recipe_node(s,96,0,0,4.0,0.7,4,3);
        let pair: USize = ak_recipe_node(s,78,rock,set,0.32,1.1,5,2);
        let scatter: USize = ak_recipe_node(s,79,yaw,pair,0.02,34.0,7,2);
        let mut selection: USize = scatter;
        if town {
            let zone: USize = ak_recipe_node(s,85,slope,0,49.0,27.0,0,3);
            let pivot: USize = ak_recipe_node(s,86,zone,0,0.0,0.0,1,3);
            let net: USize = ak_recipe_node(s,87,pivot,0,20.0,3.7,2,3);
            let lots: USize = ak_recipe_node(s,88,net,0,2.0,0.65,3,3);
            let block: USize = ak_recipe_node(s,96,0,0,3.0,1.0,0,4);
            let area: USize = ak_recipe_node(s,97,block,0,4.2,4.9,1,4);
            let small: USize = ak_recipe_node(s,89,area,0,1.0,3.4,2,4);
            let tall: USize = ak_recipe_node(s,89,area,small,0.65,6.7,3,4);
            let place: USize = ak_recipe_node(s,90,lots,tall,0.88,0.0,4,4);
            selection = ak_recipe_node(s,91,place,0,0.98,2.0,5,4);
            ak_recipe_node(s,95,net,0,0.2,1.0,2,5);
            ak_recipe_node(s,98,lots,0,0.1,1.0,4,5);
        }
        s.display = 1; ak_land_select_node(s,selection); ak_land_preview(s);
    }

    // Save only the upstream species. Import remaps IDs and preserves the current landscape.
    fn ak_species_file(s: &mut AkLandStudio, path: Slice<U8>, save: Bool) -> Bool {
        let mut tmp: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut tmp);
        if save {
            if s.tree_id == 0 || s.tree_id > len(&s.nodes) || !s.preview.ready[s.tree_id] { return false; }
            let mut chain: Buffer<AkLandNode> = buffer<AkLandNode>(0);
            let mut at: USize = s.tree_id;
            while at != 0 && len(&chain) < 192 { push(&mut chain,s.nodes[at-1]); at = s.nodes[at-1].a; }
            for i in 0..len(&chain) {
                let mut node: AkLandNode = chain[len(&chain)-1-i]; node.a = i;
                push(&mut tmp.nodes,node);
            }
            return ak_land_graph_file(&mut tmp,path,true);
        }
        if !ak_asset_has_extension(path,utf8_bytes(".akgraph")) || !ak_land_graph_file(&mut tmp,path,false) { return false; }
        let first: USize = len(&s.nodes); let n: USize = len(&tmp.nodes);
        if n < 2 || first+n > 192 || tmp.nodes[n-1].kind != 109 || !tmp.preview.ready[n] { return false; }
        let mut top: I32 = -119;
        for i in 0..first { if s.nodes[i].y > top { top = s.nodes[i].y; } }
        for i in 0..n { if tmp.nodes[i].kind < 99 || tmp.nodes[i].a != i { return false; } }
        for i in 0..n {
            let mut node: AkLandNode = tmp.nodes[i];
            if i > 0 { node.a = first+i; }
            node.y = cast<I32>(ak_math_clamp(cast<F32>(node.y-tmp.nodes[0].y+top+119),-8192.0,8192.0));
            push(&mut s.nodes,node);
        }
        s.wire = 0; s.display = 2; ak_land_select_node(s,first+n); ak_land_preview(s);
        return true;
    }
}
