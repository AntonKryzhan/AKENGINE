module ak.editor.land_cover
import ak.editor.land_tree

native {
    record AkCoverCrown repr(C) { x: F32; z: F32; radius: F32; next: USize; }
    record AkCoverGrid repr(C) {
        half: F32; factor: F32; side: I32; heads: Buffer<USize>; trees: Buffer<AkCoverCrown>;
    }

    fn ak_cover_active(nodes: &Buffer<AkLandNode>) -> Bool {
        for i in 0..len(nodes) {
            let n: AkLandNode = nodes[i];
            if n.kind == 128 && n.detail > 0.0 && n.a != 0 && n.a <= len(nodes) && nodes[n.a-1].detail != 0.0 { return true; }
        }
        return false;
    }

    // One stratified competition grid, independent of the tree seed sequence.
    // Cache the chosen candidate until the crowns of all adjoining tiles are known.
    fn ak_cover_candidates(dst: &mut Buffer<AkCoverSite>, nodes: &Buffer<AkLandNode>, m: &AkLandMaps,
        domain: AkVec3, span: F32, seed: U32) -> Unit {
        resize(dst,0);
        if m.side < 2 || span < 1.0 { return; }
        let mut ids: Array<USize,192> = zero<Array<USize,192>>();
        let mut holes: Array<USize,192> = zero<Array<USize,192>>();
        let mut prefix: Array<F32,192> = zero<Array<F32,192>>();
        let mut count: USize = 0; let mut cuts: USize = 0;
        let mut density: F32 = 0.0;
        for i in 0..len(nodes) {
            let n: AkLandNode = nodes[i];
            if !m.ready[i+1] { continue; }
            if n.kind == 127 { holes[cuts] = i; cuts = cuts+1; }
            if n.kind != 128 || n.detail == 0.0 || nodes[n.a-1].detail == 0.0 { continue; }
            ids[count] = i; count = count+1; density = density+n.detail;
        }
        if count == 0 { return; }
        let side: USize = cast<USize>(ak_math_clamp(-floor(-span*sqrt(density)*0.012),1.0,90.0));
        let tx: I32 = cast<I32>(floor(ak_math_clamp(domain.x,-8000010.0,8000010.0)+0.5))*cast<I32>(side);
        let tz: I32 = cast<I32>(floor(ak_math_clamp(domain.z,-8000010.0,8000010.0)+0.5))*cast<I32>(side);
        let salt: U32 = ak_forest_seed(nodes,seed) ^ U32(0x24a4e219);
        let pitch: F32 = span/cast<F32>(side);
        let area: F32 = pitch*pitch*0.0001;
        for j in 0..side*side {
            let slot: USize = (j*(side+1))%(side*side);
            let x: I32 = tx+cast<I32>(slot%side); let z: I32 = tz+cast<I32>(slot/side);
            let u: F32 = (cast<F32>(slot%side)+0.1+0.8*ak_shader_hash(x,z,salt))/cast<F32>(side);
            let v: F32 = (cast<F32>(slot/side)+0.1+0.8*ak_shader_hash(x,z,salt ^ U32(18371)))/cast<F32>(side);
            let mut total: F32 = 0.0;
            for k in 0..count {
                total = total+nodes[ids[k]].detail*ak_site_weight(m,ids[k]+1,u,v);
                prefix[k] = total;
            }
            let roll: F32 = ak_shader_hash(x,z,salt ^ U32(3989));
            if roll >= total*area { continue; }
            let px: F32 = (u-0.5)*span; let pz: F32 = (v-0.5)*span;
            let mut keep: F32 = 1.0;
            for h in 0..cuts {
                let hole: AkLandNode = nodes[holes[h]]; let pin: AkLandNode = nodes[hole.a-1];
                let dx: F32 = px+(domain.x*span-pin.amount); let dz: F32 = pz+(domain.z*span-pin.detail);
                let d: F32 = sqrt(dx*dx+dz*dz)-hole.amount;
                keep = ak_geo_min_scalar(keep,ak_math_saturate(d/ak_geo_max_scalar(0.0001,hole.detail)));
            }
            if roll >= ak_math_saturate(total*area)*keep || !ak_site_clear(nodes,m,u,v,0) { continue; }
            let pick: F32 = total*ak_shader_hash(x,z,salt ^ U32(32907));
            let mut k: USize = 0;
            while k+1 < count && pick >= prefix[k] { k = k+1; }
            let id: USize = ids[k]+1;
            let shape: AkLandNode = nodes[nodes[id-1].b-1];
            let f: F32 = ak_math_lerp(shape.amount,shape.detail,ak_shader_hash(x,z,salt ^ U32(523)));
            let yaw: F32 = ak_shader_hash(x,z,salt ^ U32(571))*360.0;
            let point: AkGrovePoint = AkGrovePoint(AkVec3(px,0.0,pz),id,yaw,AkVec3(f,f,f),0.0);
            push(dst,AkCoverSite(point,ak_shader_hash(x,z,salt ^ U32(7147))));
        }
    }

    // Six metres is the longest root exclusion or crown reach. Use one extra
    // bin around each side so every query touches at most nine linked lists.
    fn ak_cover_grid(span: F32) -> AkCoverGrid {
        let mut grid: AkCoverGrid = zero<AkCoverGrid>();
        let bins: I32 = cast<I32>(ak_math_clamp(floor(span/6.0),1.0,96.0));
        grid.factor = cast<F32>(bins)/span; grid.half = span*0.5; grid.side = bins+2;
        resize(&mut grid.heads,cast<USize>(grid.side*grid.side));
        return move grid;
    }

    fn ak_cover_bin(g: &AkCoverGrid, v: F32) -> I32 {
        return 1+cast<I32>(floor((v+g.half)*g.factor));
    }

    fn ak_cover_index(g: &mut AkCoverGrid, nodes: &Buffer<AkLandNode>, points: &Buffer<AkGrovePoint>, dx: F32, dz: F32) -> Unit {
        for i in 0..len(points) {
            let p: AkGrovePoint = points[i];
            if p.asset == 0 || p.asset > len(nodes) || nodes[p.asset-1].kind != 126 { continue; }
            let x: F32 = p.p.x+dx; let z: F32 = p.p.z+dz;
            if abs(x) > g.half+6.0 || abs(z) > g.half+6.0 { continue; }
            let a: I32 = ak_cover_bin(&*g,x); let b: I32 = ak_cover_bin(&*g,z);
            if a < 0 || b < 0 || a >= g.side || b >= g.side { continue; }
            let at: USize = cast<USize>(a+b*g.side);
            let mut radius: F32 = 3.2;
            let tree: USize = nodes[p.asset-1].a;
            if tree != 0 && nodes[tree-1].kind == 96 { radius = 2.4; }
            let reach: F32 = ak_math_clamp(radius*p.scale.x,0.2,ak_geo_min_scalar(6.0,g.half*2.0));
            push(&mut g.trees,AkCoverCrown(x,z,reach,g.heads[at]));
            g.heads[at] = len(&g.trees);
        }
    }

    fn ak_cover_light(g: &AkCoverGrid, x: F32, z: F32, rule: AkLandNode) -> F32 {
        let a: I32 = ak_cover_bin(g,x); let b: I32 = ak_cover_bin(g,z);
        let mut sun: F32 = 1.0;
        let gap: F32 = ak_geo_min_scalar(g.half*2.0,rule.detail);
        for j in 0..9 {
            let col: I32 = a+cast<I32>(j%3)-1; let row: I32 = b+cast<I32>(j/3)-1;
            if col < 0 || row < 0 || col >= g.side || row >= g.side { continue; }
            let mut link: USize = g.heads[cast<USize>(col+row*g.side)];
            while link != 0 {
                let c: AkCoverCrown = g.trees[link-1];
                let d: F32 = (x-c.x)*(x-c.x)+(z-c.z)*(z-c.z);
                if d < gap*gap { return 0.0; }
                if d < c.radius*c.radius { let t: F32 = d/(c.radius*c.radius); sun = sun*t*t*(3.0-2.0*t); }
                link = c.next;
            }
        }
        if rule.amount >= 0.0 { return 1.0-sun*rule.amount; }
        return 1.0+(1.0-sun)*rule.amount;
    }

    fn ak_cover_place(out: &mut Buffer<AkGrovePoint>, candidates: &Buffer<AkCoverSite>, nodes: &Buffer<AkLandNode>, g: &AkCoverGrid) -> Unit {
        for i in 0..len(candidates) {
            if len(out) >= 8192 { break; }
            let item: AkCoverSite = candidates[i];
            let p: AkGrovePoint = item.point;
            let shape: AkLandNode = nodes[nodes[p.asset-1].b-1];
            let rule: AkLandNode = nodes[shape.a-1];
            if item.roll < ak_cover_light(g,p.p.x,p.p.z,rule) { push(out,p); }
        }
    }

    fn ak_cover_static(out: &mut Buffer<AkGrovePoint>, nodes: &Buffer<AkLandNode>, field: &AkLandMaps,
        domain: AkVec3, span: F32, seed: U32) -> Unit {
        if !ak_cover_active(nodes) { return; }
        let mut sites: Buffer<AkCoverSite> = buffer<AkCoverSite>(0);
        ak_cover_candidates(&mut sites,nodes,field,domain,span,seed);
        if len(&sites) == 0 { return; }
        let mut grid: AkCoverGrid = ak_cover_grid(span);
        ak_cover_index(&mut grid,nodes,&*out,0.0,0.0);
        ak_cover_place(out,&sites,nodes,&grid);
    }
}
