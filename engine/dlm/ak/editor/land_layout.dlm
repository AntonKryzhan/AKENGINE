module ak.editor.land_layout
import ak.editor.land_rules

native {
    record AkLandMaps repr(C) { side: USize; data: Buffer<F32>; ready: Array<Bool,193>; height: USize; }

    fn ak_site_weight(m: &AkLandMaps, id: USize, u: F32, v: F32) -> F32 {
        return ak_land_grid_value(&m.data,id*m.side*m.side,m.side,u,v);
    }

    // A set is a weighted linked list. The last input can also be a single resource.
    fn ak_site_asset(nodes: &Buffer<AkLandNode>, first: USize, x: I32, z: I32, salt: U32, pt: &mut AkGrovePoint) -> Bool {
        let mut id: USize = first;
        for i in 0..len(nodes) {
            if id == 0 || id > len(nodes) { return false; }
            let node: AkLandNode = nodes[id-1];
            if node.kind == 78 || node.kind == 89 {
                let mut at: USize = id; let mut total: F32 = 0.0;
                let mut chosen: USize = id;
                for j in 0..len(nodes) {
                    if at == 0 { break; }
                    let item: AkLandNode = nodes[at-1];
                    let set: Bool = item.kind == 78 || item.kind == 89;
                    let mut w: F32 = 1.0;
                    if set { w = item.amount; }
                    total = total+w;
                    if j == 0 || ak_shader_hash(x,z,salt ^ cast<U32>(at)) * total < w { chosen = at; }
                    if !set { break; }
                    at = item.b;
                }
                let picked: AkLandNode = nodes[chosen-1];
                id = chosen;
                if picked.kind == 78 || picked.kind == 89 {
                    id = picked.a;
                    if picked.kind == 89 { pt.scale.y = pt.scale.y*picked.detail; }
                    else { pt.scale = ak_geo_scale(pt.scale,picked.detail); }
                }
            } else if node.kind == 97 {
                pt.scale.x = pt.scale.x*node.amount; pt.scale.z = pt.scale.z*node.detail;
                id = node.a;
            } else {
                if node.kind == 96 { pt.scale = ak_geo_scale(pt.scale,node.detail); }
                pt.asset = id;
                return node.kind == 77 || node.kind == 96 || node.kind == 109;
            }
        }
        return false;
    }

    fn ak_site_clear(nodes: &Buffer<AkLandNode>, m: &AkLandMaps, u: F32, v: F32, city: USize) -> Bool {
        for i in 0..len(nodes) {
            let k: USize = nodes[i].kind;
            if !m.ready[i+1] { continue; }
            if k == 118 && ak_site_weight(m,i+1,u,v) > 0.01 { return false; }
            if k == 84 && ak_site_weight(m,i+1,u,v) > 0.04 { return false; }
            if k == 91 && (city == 0 || i+1 < city) {
                let net: USize = ak_land_find(nodes,i+1,87);
                if net != 0 && ak_site_weight(m,nodes[net-1].a,u,v) > 0.01 { return false; }
            }
        }
        return true;
    }

    fn ak_city_sites(out: &mut Buffer<AkGrovePoint>, nodes: &Buffer<AkLandNode>, m: &AkLandMaps,
        id: USize, domain: AkVec3, span: F32, seed: U32) -> Unit {
        let c: AkDistrict = ak_district(nodes,id,seed);
        if c.net == 0 || c.lots == 0 || c.placement == 0 { return; }
        let place: AkLandNode = nodes[c.placement-1];
        let lots: AkLandNode = nodes[c.lots-1];
        let n: USize = cast<USize>(lots.amount);
        let step: F32 = (c.pitch-c.width-2.0*lots.detail)/lots.amount;
        if step < 0.25 || span/c.pitch > 256.0 { return; }
        let x0: F32 = (domain.x-0.5)*span;
        let z0: F32 = (domain.z-0.5)*span;
        let origin_x: I32 = cast<I32>(floor((x0-c.dx)/c.pitch));
        let origin_z: I32 = cast<I32>(floor((z0-c.dz)/c.pitch));
        let side: USize = cast<USize>(floor(span/c.pitch))+2;
        for i in 0..side*side {
            let x: I32 = origin_x+cast<I32>(i%side);
            let z: I32 = origin_z+cast<I32>(i/side);
            for j in 0..n*n {
                if len(out) >= 8192 { return; }
                let col: USize = j%n; let row: USize = j/n;
                if col != 0 && col+1 < n && row != 0 && row+1 < n { continue; }
                let offset: F32 = c.width*0.5+lots.detail+step*0.5;
                let px: F32 = c.dx+cast<F32>(x)*c.pitch+offset+step*cast<F32>(col)-x0;
                let pz: F32 = c.dz+cast<F32>(z)*c.pitch+offset+step*cast<F32>(row)-z0;
                if px < 0.0 || pz < 0.0 || px >= span || pz >= span { continue; }
                let u: F32 = px/span; let v: F32 = pz/span;
                let salt: U32 = c.salt ^ wrapping_mul(cast<U32>(j+1),U32(0x85ebca6b));
                let w: F32 = ak_site_weight(m,nodes[c.net-1].a,u,v);
                if ak_shader_hash(x,z,salt) >= place.amount*w || !ak_site_clear(nodes,m,u,v,id) { continue; }
                let mut angle: F32 = 0.0;
                if row == 0 { angle = 180.0; }
                else if row+1 != n { angle = 90.0; if col == 0 { angle = -90.0; } }
                let mut pt: AkGrovePoint = AkGrovePoint(AkVec3(px-span*0.5,0.0,pz-span*0.5),0,angle+place.detail,AkVec3(1.0,1.0,1.0),step);
                if ak_site_asset(nodes,place.b,x,z,salt ^ U32(921),&mut pt) { push(out,pt); }
            }
        }
    }

    // Half-open world cells own one jittered centre. The inset on each side is half the requested gap.
    fn ak_site_extended(nodes: &Buffer<AkLandNode>, id: USize) -> Bool {
        let k: USize = nodes[id-1].kind;
        if k == 79 || k == 80 { return true; }
        if k != 14 && k != 53 && k != 54 { return false; }
        let mut at: USize = nodes[id-1].a;
        for i in 0..len(nodes) {
            if at == 0 { break; }
            if nodes[at-1].kind >= 71 { return true; }
            at = nodes[at-1].a;
        }
        return false;
    }

    // A site compares itself to the same eight neighbours even on an unloaded tile.
    // The pitch is at least the exclusion radius, so no other cell can overlap.
    fn ak_forest_wins(x: I32, z: I32, u: F32, v: F32, radius: F32, seed: U32) -> Bool {
        let rank: F32 = ak_shader_hash(x,z,seed ^ U32(719));
        for j in 0..9 {
            if j == 4 { continue; }
            let a: I32 = cast<I32>(j%3)-1; let b: I32 = cast<I32>(j/3)-1;
            let other: F32 = ak_shader_hash(x+a,z+b,seed ^ U32(719));
            if other > rank || (other == rank && j > 4) { continue; }
            let dx: F32 = cast<F32>(a)+ak_shader_hash(x+a,z+b,seed)-u;
            let dz: F32 = cast<F32>(b)+ak_shader_hash(x+a,z+b,seed ^ U32(17471))-v;
            if dx*dx+dz*dz < radius*radius { return false; }
        }
        return true;
    }

    fn ak_forest_capacity(r: F32) -> F32 {
        // Survival fraction of the jittered lattice at r/pitch in 0.1 steps.
        // Calibrated on 1024² samples. This compensates density below saturation.
        let p: Array<F32,11> = array<Array<F32,11>>(1.0,0.9987,0.9898,0.9662,0.9229,0.8566,0.7684,0.6635,0.5527,0.4480,0.3585);
        let x: F32 = ak_math_saturate(r)*10.0;
        if x >= 10.0 { return p[10]; }
        let i: USize = cast<USize>(floor(x));
        return ak_math_lerp(p[i],p[i+1],x-floor(x));
    }

    fn ak_forest_mix(nodes: &Buffer<AkLandNode>, first: USize, draw: F32) -> USize {
        let mut at: USize = first; let mut value: F32 = draw; let mut last: USize = 0;
        for i in 0..len(nodes) {
            if at == 0 || nodes[at-1].kind != 126 { break; }
            let item: AkLandNode = nodes[at-1];
            if item.amount > 0.0 && item.a != 0 {
                last = at;
                if value < item.amount { return at; }
                value = value-item.amount;
            }
            at = item.b;
        }
        return last;
    }

    fn ak_forest_total(nodes: &Buffer<AkLandNode>, first: USize) -> F32 {
        let mut at: USize = first; let mut total: F32 = 0.0;
        for i in 0..len(nodes) {
            if at == 0 || nodes[at-1].kind != 126 { break; }
            if nodes[at-1].a != 0 { total = total+nodes[at-1].amount; }
            at = nodes[at-1].b;
        }
        return total;
    }

    fn ak_forest_layout(out: &mut Buffer<AkGrovePoint>, nodes: &Buffer<AkLandNode>, m: &AkLandMaps,
        domain: AkVec3, span: F32, seed: U32) -> Unit {
        let mut gap: F32 = 3.0; let mut count: USize = 0; let mut holes: USize = 0;
        let mut ids: Array<USize,192> = zero<Array<USize,192>>();
        let mut clear: Array<USize,192> = zero<Array<USize,192>>();
        let mut sums: Array<F32,192> = zero<Array<F32,192>>();
        for i in 0..len(nodes) {
            let node: AkLandNode = nodes[i];
            if !m.ready[i+1] { continue; }
            if node.kind == 125 { gap = node.amount; }
            if node.kind == 127 { clear[holes] = i; holes = holes+1; }
            if node.kind != 124 || node.amount <= 0.0 || node.detail == 0.0 { continue; }
            let total: F32 = ak_forest_total(nodes,node.b);
            if total <= 0.0 { continue; }
            sums[count] = total; ids[count] = i; count = count+1;
        }
        if count == 0 { return; }
        let salt: U32 = ak_forest_seed(nodes,seed);
        let side: USize = cast<USize>(ak_math_clamp(floor(span/gap),1.0,90.0));
        let pitch: F32 = span/cast<F32>(side);
        let mut radius: F32 = gap/pitch;
        let tx: I32 = cast<I32>(floor(ak_math_clamp(domain.x,-8000010.0,8000010.0)+0.5));
        let tz: I32 = cast<I32>(floor(ak_math_clamp(domain.z,-8000010.0,8000010.0)+0.5));
        let mut area: F32 = pitch*pitch/10000.0;
        if gap > span {
            // A gap larger than a tile uses a sparse lattice of non-touching tiles.
            let stride: I32 = 1+cast<I32>(-floor(-gap/span));
            if tx%stride != 0 || tz%stride != 0 { return; }
            radius = 0.0; area = area*cast<F32>(stride*stride);
        }
        let probability: F32 = area/ak_forest_capacity(radius);
        let mut prefix: Array<F32,192> = zero<Array<F32,192>>();
        for j in 0..side*side {
            if len(out) >= 8192 { break; }
            let local: USize = (j*(side+1))%(side*side);
            let x: I32 = tx*cast<I32>(side)+cast<I32>(local%side);
            let z: I32 = tz*cast<I32>(side)+cast<I32>(local/side);
            let dx: F32 = ak_shader_hash(x,z,salt);
            let dz: F32 = ak_shader_hash(x,z,salt ^ U32(17471));
            let u: F32 = (cast<F32>(local%side)+dx)/cast<F32>(side);
            let v: F32 = (cast<F32>(local/side)+dz)/cast<F32>(side);
            if u >= 1.0 || v >= 1.0 { continue; }
            let mut total: F32 = 0.0;
            for k in 0..count {
                let w: F32 = ak_site_weight(m,ids[k]+1,u,v);
                total = total+nodes[ids[k]].amount*w;
                prefix[k] = total;
            }
            let p: F32 = ak_shader_hash(x,z,salt ^ U32(4081));
            if p >= total*probability || !ak_forest_wins(x,z,dx,dz,radius,salt) { continue; }
            let px: F32 = (u-0.5)*span; let pz: F32 = (v-0.5)*span;
            let mut keep: F32 = 1.0;
            for h in 0..holes {
                let hole: AkLandNode = nodes[clear[h]];
                let pin: AkLandNode = nodes[hole.a-1];
                let a: F32 = px+(domain.x*span-pin.amount); let b: F32 = pz+(domain.z*span-pin.detail);
                let d: F32 = sqrt(a*a+b*b);
                keep = ak_geo_min_scalar(keep,ak_math_saturate((d-hole.amount)/ak_geo_max_scalar(0.0001,hole.detail)));
            }
            if p >= ak_math_saturate(total*probability)*keep || !ak_site_clear(nodes,m,u,v,0) { continue; }
            let pick: F32 = total*ak_shader_hash(x,z,salt ^ U32(52721));
            let mut k: USize = 0;
            while k+1 < count && pick >= prefix[k] { k = k+1; }
            let n: AkLandNode = nodes[ids[k]];
            let choice: USize = ak_forest_mix(nodes,n.b,sums[k]*ak_shader_hash(x,z,salt ^ U32(34591)));
            if choice == 0 { continue; }
            let scale: AkLandNode = nodes[n.a-1];
            let mut size: F32 = nodes[choice-1].detail*ak_math_lerp(scale.amount,scale.detail,ak_shader_hash(x,z,salt ^ U32(373)));
            let asset: AkLandNode = nodes[nodes[choice-1].a-1];
            if asset.kind == 96 { size = size*asset.detail; }
            let angle: F32 = 360.0*ak_shader_hash(x,z,salt ^ U32(8471));
            push(out,AkGrovePoint(AkVec3(px,0.0,pz),choice,angle,AkVec3(size,size,size),0.0));
        }
    }


    fn ak_world_layout(out: &mut Buffer<AkGrovePoint>, nodes: &Buffer<AkLandNode>, m: &AkLandMaps,
        domain: AkVec3, span: F32, seed: U32) -> Unit {
        resize(out,0);
        if span < 1.0 || m.side < 2 { return; }
        for i in 0..len(nodes) {
            let n: AkLandNode = nodes[i];
            if n.kind != 118 || !m.ready[i+1] { continue; }
            let pin: AkLandNode = nodes[n.a-1];
            let x: F32 = pin.amount-domain.x*span; let z: F32 = pin.detail-domain.z*span;
            if x < -span*0.5 || z < -span*0.5 || x >= span*0.5 || z >= span*0.5 { continue; }
            let mut pt: AkGrovePoint = AkGrovePoint(AkVec3(x,0.0,z),0,n.amount,AkVec3(1.0,1.0,1.0),2.0*n.detail);
            if ak_site_asset(nodes,n.b,cast<I32>(i),17,seed,&mut pt) { push(out,pt); }
        }
        for i in 0..len(nodes) {
            if nodes[i].kind == 91 && m.ready[i+1] { ak_city_sites(out,nodes,m,i+1,domain,span,seed); }
        }
        for i in 0..len(nodes) {
            let node: AkLandNode = nodes[i];
            if !m.ready[i+1] || node.detail < 1.0 || !ak_site_extended(nodes,i+1) { continue; }
            let space: USize = ak_land_find(nodes,node.a,74);
            let scale: USize = ak_land_find(nodes,node.a,75);
            let yaw: USize = ak_land_find(nodes,node.a,76);
            let mut gap: F32 = 0.0; let mut salt: U32 = seed ^ wrapping_mul(cast<U32>(i+1),U32(0x9e3779b9));
            if space != 0 { gap = nodes[space-1].amount; salt = seed ^ cast<U32>(nodes[space-1].detail); }
            let cols: F32 = -floor(-sqrt(node.detail));
            let step: F32 = ak_geo_max_scalar(span/cols,gap);
            let x0: F32 = (domain.x-0.5)*span; let z0: F32 = (domain.z-0.5)*span;
            let cx: I32 = cast<I32>(floor(x0/step)); let cz: I32 = cast<I32>(floor(z0/step));
            let side: USize = cast<USize>(floor(span/step))+2;
            let density: F32 = ak_math_saturate(node.detail*step*step/(span*span));
            let start: USize = len(out);
            for j in 0..side*side {
                if len(out) >= 8192 || len(out)-start >= cast<USize>(node.detail) { break; }
                let x: I32 = cx+cast<I32>(j%side); let z: I32 = cz+cast<I32>(j/side);
                let px: F32 = cast<F32>(x)*step+gap*0.5+(step-gap)*ak_shader_hash(x,z,salt)-x0;
                let pz: F32 = cast<F32>(z)*step+gap*0.5+(step-gap)*ak_shader_hash(x,z,salt ^ U32(17471))-z0;
                if px < 0.0 || pz < 0.0 || px >= span || pz >= span { continue; }
                let u: F32 = px/span; let v: F32 = pz/span;
                if ak_shader_hash(x,z,salt ^ U32(4081)) >= ak_site_weight(m,i+1,u,v)*density || !ak_site_clear(nodes,m,u,v,0) { continue; }
                let r: F32 = ak_shader_hash(x,z,salt ^ U32(373));
                let q: F32 = ak_shader_hash(x,z,salt ^ U32(8471));
                let mut size: F32 = 0.75+r*0.5; let mut angle: F32 = q*360.0;
                if scale != 0 { size = ak_math_lerp(nodes[scale-1].amount,nodes[scale-1].detail,r); }
                if yaw != 0 { angle = ak_math_lerp(nodes[yaw-1].amount,nodes[yaw-1].detail,q); }
                let mut pt: AkGrovePoint = AkGrovePoint(AkVec3(px-span*0.5,0.0,pz-span*0.5),0,angle,AkVec3(size,size,size),0.0);
                if node.kind == 54 { pt.asset = 205; }
                else if node.kind == 14 || node.kind == 53 { pt.asset = 201; }
                else if node.kind == 80 { pt.asset = 200+cast<USize>(node.amount); }
                else if !ak_site_asset(nodes,node.b,x,z,salt ^ U32(34591),&mut pt) { continue; }
                push(out,pt);
            }
        }
        ak_forest_layout(out,nodes,m,domain,span,seed);
    }
}
