module ak.editor.land_rules
import ak.editor.land_biomes
import ak.editor.land_paths

native {
    record AkDistrict repr(C) {
        zone: USize; pivot: USize; net: USize; lots: USize; placement: USize;
        x: F32; z: F32; pitch: F32; width: F32; radius: F32; salt: U32; dx: F32; dz: F32;
    }

    fn ak_land_sealevel(e: &AkEntity, level: F32) -> F32 {
        let p: AkWorldPosition = ak_ecs_position(e);
        let y: F32 = cast<F32>(p.y+cast<F64>(p.cell.y)*1024.0);
        return (level-y)/ak_geo_max_scalar(0.0001,e.transform.value.scale.y);
    }

    fn ak_land_find(nodes: &Buffer<AkLandNode>, start: USize, kind: USize) -> USize {
        let mut id: USize = start;
        for i in 0..len(nodes) {
            if id == 0 || id > len(nodes) { break; }
            if nodes[id-1].kind == kind { return id; }
            id = nodes[id-1].a;
        }
        return 0;
    }

    fn ak_district(nodes: &Buffer<AkLandNode>, id: USize, seed: U32) -> AkDistrict {
        let mut c: AkDistrict = zero<AkDistrict>();
        c.zone = ak_land_find(nodes,id,85); c.pivot = ak_land_find(nodes,id,86);
        c.net = ak_land_find(nodes,id,87); c.lots = ak_land_find(nodes,id,88);
        c.placement = ak_land_find(nodes,id,90);
        c.pitch = 24.0; c.width = 4.0;
        if c.zone != 0 {
            c.radius = nodes[c.zone-1].amount;
            c.salt = seed ^ cast<U32>(nodes[c.zone-1].detail);
        }
        if c.pivot != 0 { c.x = nodes[c.pivot-1].amount; c.z = nodes[c.pivot-1].detail; }
        if c.net != 0 {
            c.pitch = nodes[c.net-1].amount;
            c.width = ak_geo_min_scalar(nodes[c.net-1].detail,0.65*c.pitch);
        }
        c.dx = c.x+(ak_shader_hash(19,53,c.salt)-0.5)*c.pitch;
        c.dz = c.z+(ak_shader_hash(41,79,c.salt)-0.5)*c.pitch;
        return c;
    }

    fn ak_street_distance(c: AkDistrict, x: F32, z: F32) -> F32 {
        let u: F32 = (x-c.dx)/c.pitch;
        let v: F32 = (z-c.dz)/c.pitch;
        return c.pitch*ak_geo_min_scalar(abs(u-floor(u+0.5)),abs(v-floor(v+0.5)))-0.5*c.width;
    }

    fn ak_land_mask_weight(t: &AkTerrain, at: USize, layer: USize) -> F32 {
        let mut rest: F32 = 1.0;
        for i in 0..len(&t.layers) {
            let v: &AkLandLayer = &t.layers[i];
            if v.channel < 4 || at >= len(&v.mask) { continue; }
            let w: F32 = cast<F32>(v.mask[at])/255.0;
            if v.channel == layer { return w; }
            rest = rest-w;
        }
        if layer >= 4 { return 0.0; }
        let mut mask: U32 = 0;
        if at < len(&t.paint) { mask = t.paint[at]; }
        let w: AkVec3 = ak_mesh_land_weights(mask);
        rest = ak_math_saturate(rest);
        if layer == 1 { return rest*w.x; }
        if layer == 2 { return rest*w.y; }
        if layer == 3 { return rest*w.z; }
        return rest*ak_math_saturate(1.0-w.x-w.y-w.z);
    }

    fn ak_land_grid_value(data: &Buffer<F32>, start: USize, side: USize, u: F32, v: F32) -> F32 {
        let x: F32 = ak_math_saturate(u)*cast<F32>(side-1);
        let z: F32 = ak_math_saturate(v)*cast<F32>(side-1);
        let i: USize = cast<USize>(floor(x)); let j: USize = cast<USize>(floor(z));
        let k: USize = start+j*side+i;
        let mut dx: USize = 0; let mut dz: USize = 0;
        if i+1 < side { dx = 1; }
        if j+1 < side { dz = side; }
        let f: F32 = x-floor(x);
        return ak_math_lerp(ak_math_lerp((*data)[k],(*data)[k+dx],f),ak_math_lerp((*data)[k+dz],(*data)[k+dx+dz],f),z-floor(z));
    }

    fn ak_forest_seed(nodes: &Buffer<AkLandNode>, seed: U32) -> U32 {
        for i in 0..len(nodes) {
            if nodes[i].kind == 125 { return seed ^ wrapping_mul(cast<U32>(nodes[i].detail),U32(0x9e3779b9)); }
        }
        return seed;
    }

    fn ak_forest_noise(x: F32, z: F32, salt: U32) -> F32 {
        let q: F32 = ak_shader_noise(x,z,salt);
        let r: F32 = ak_shader_noise(1.6*x-1.2*z,1.2*x+1.6*z,salt ^ U32(0x92ad37));
        return ak_math_saturate(0.5+(q*0.68+r*0.32-0.5)*1.55);
    }

    fn ak_forest_elevation(m: &Buffer<F32>, nodes: &Buffer<AkLandNode>, h: USize, side: USize, j: USize, base: &AkTerrain) -> F32 {
        if h != 0 { return (m[h*side*side+j]-0.5)*nodes[h-1].amount+nodes[h-1].detail; }
        if base.cells+1 == side { return base.heights[j]; }
        return ak_land_grid_value(&base.heights,0,base.cells+1,cast<F32>(j%side)/cast<F32>(side-1),cast<F32>(j/side)/cast<F32>(side-1));
    }

    // World-space fields use the same tile centres and metric units as streaming.
    fn ak_land_world_map(m: &mut Buffer<F32>, nodes: &Buffer<AkLandNode>, id: USize, side: USize,
        domain: AkVec3, base: &AkTerrain, seed: U32) -> Unit {
        let n: AkLandNode = nodes[id-1];
        let k: USize = n.kind; let count: USize = side*side; let out: USize = id*count;
        let a: USize = n.a*count; let b: USize = n.b*count;
        if k >= 132 { return; }
        if ak_world_source(k) || (k >= 99 && k <= 116) || k == 93 || k == 125 || k == 126 {
            for i in 0..count { (*m)[out+i] = 1.0; }
            return;
        }
        if (k >= 74 && k <= 76) || k == 80 || k == 81 || k == 84 || k == 124 || k == 129 || k == 130 || (k == 122 && n.amount == 0.0) {
            for i in 0..count { (*m)[out+i] = (*m)[a+i]; }
            return;
        }
        let span: F32 = ak_geo_max_scalar(base.span,1.0);
        let cells: USize = side-1;
        let step: F32 = span/cast<F32>(cells);
        let height: USize = ak_land_find(nodes,id,12);
        let mut city: AkDistrict = zero<AkDistrict>();
        if k >= 85 && k <= 98 { city = ak_district(nodes,id,seed); }
        let mut paint: USize = 0;
        if k == 73 || k == 122 {
            for j in 0..len(nodes) {
                if (nodes[j].kind == 13 && nodes[j].detail+1.0 == n.amount) || (nodes[j].kind == 83 && nodes[j].amount == n.amount) {
                    paint = j+1;
                }
            }
        }
        let mut salt: U32 = seed;
        if k == 121 || k == 123 || k == 131 { salt = ak_forest_seed(nodes,seed); }
        let lo: F32 = cos(n.amount*0.01745329252); let hi: F32 = cos(n.detail*0.01745329252);
        for i in 0..count {
            let x: USize = i%side; let z: USize = i/side;
            let u: F32 = (domain.x+cast<F32>(x)/cast<F32>(cells)-0.5)*span;
            let v: F32 = (domain.z+cast<F32>(z)/cast<F32>(cells)-0.5)*span;
            let mut w: F32 = (*m)[a+i];
            if k == 131 {
                if n.a == 0 { w = 1.0; }
                if n.amount != 0.0 {
                    let wet: F32 = ak_forest_noise(u/112.0,v/112.0,salt ^ U32(47587));
                    w = w*ak_math_saturate(1.0-abs(n.amount)+n.amount*(wet*2.0-1.0));
                }
                if n.detail > 0.0 {
                    let key: U32 = salt ^ wrapping_mul(cast<U32>(id),U32(0x54f92379));
                    let radius: F32 = ak_geo_max_scalar(0.01,n.detail);
                    let patch: F32 = ak_forest_noise(u/radius,v/radius,key);
                    w = w*ak_math_saturate((patch-0.09)*2.1);
                }
            } else if k == 128 {
                w = w*(*m)[b+i]*nodes[n.a-1].detail;
                if w > 0.0 && n.amount == 5.0 {
                    let h: F32 = ak_forest_elevation(&*m,nodes,height,side,i,base)-domain.y;
                    w = w*ak_math_saturate((1.8-abs(h-0.25))/1.2);
                }
            } else if k == 119 {
                let y: F32 = ak_forest_elevation(&*m,nodes,height,side,i,base)-domain.y;
                w = 0.0;
                if y >= n.amount && y <= n.detail { w = 1.0; }
            } else if k == 120 && w > 0.0 {
                let mut l: USize = i; let mut r: USize = i;
                let mut top: USize = i; let mut bottom: USize = i;
                if x != 0 { l = i-1; } if x < cells { r = i+1; }
                if z != 0 { top = i-side; } if z < cells { bottom = i+side; }
                let dx: F32 = (ak_forest_elevation(&*m,nodes,height,side,r,base)-ak_forest_elevation(&*m,nodes,height,side,l,base))/(step*cast<F32>(r-l));
                let dz: F32 = (ak_forest_elevation(&*m,nodes,height,side,bottom,base)-ak_forest_elevation(&*m,nodes,height,side,top,base))/(step*cast<F32>((bottom-top)/side));
                let normal: F32 = 1.0/sqrt(1.0+dx*dx+dz*dz);
                if normal < hi || normal > lo { w = 0.0; }
            } else if k == 121 && w > 0.0 {
                // Both adjacent habitats read the same continuous climate field.
                let wet: F32 = ak_forest_noise(u/112.0,v/112.0,salt ^ U32(47587));
                if wet < n.amount || wet > n.detail { w = 0.0; }
                if n.b != 0 { w = w*(*m)[b+i]; }
            } else if k == 123 && w > 0.0 {
                let patch: F32 = ak_forest_noise(u/n.amount,v/n.amount,salt ^ U32(7621));
                w = w*ak_math_lerp(1.0,ak_math_saturate(3.0*patch-0.85),n.detail);
                if n.b != 0 { w = w*(1.0-(*m)[b+i]); }
            } else if k == 127 {
                let dx: F32 = u-nodes[n.a-1].amount; let dz: F32 = v-nodes[n.a-1].detail;
                w = ak_math_saturate((n.amount-sqrt(dx*dx+dz*dz))/ak_geo_max_scalar(0.0001,n.detail));
            } else if k == 71 || k == 82 || k == 72 {
                if height == 0 { (*m)[out+i] = 0.0; continue; }
                let h: AkLandNode = nodes[height-1];
                if n.a == height { w = 1.0; }
                if k == 72 {
                    let row: USize = height*count+i;
                    let mut l: USize = row; let mut r: USize = row;
                    let mut top: USize = row; let mut bottom: USize = row;
                    if x != 0 { l = row-1; } if x < cells { r = row+1; }
                    if z != 0 { top = row-side; } if z < cells { bottom = row+side; }
                    let dx: F32 = ((*m)[r]-(*m)[l])*h.amount/(step*cast<F32>(r-l));
                    let dz: F32 = ((*m)[bottom]-(*m)[top])*h.amount/(step*cast<F32>((bottom-top)/side));
                    let normal: F32 = 1.0/sqrt(1.0+dx*dx+dz*dz);
                    if normal < cos(n.detail*0.01745329252) || normal > cos(n.amount*0.01745329252) { w = 0.0; }
                } else {
                    let mut y: F32 = ((*m)[height*count+i]-0.5)*h.amount+h.detail;
                    if k == 71 { y = y-domain.y; }
                    if y < n.amount || y > n.detail { w = 0.0; }
                }
            } else if k == 73 || k == 122 {
                let at: USize = ((z*base.cells+cells/2)/cells)*(base.cells+1)+(x*base.cells+cells/2)/cells;
                let mut value: F32 = ak_land_mask_weight(base,at,cast<USize>(n.amount)-1);
                if paint != 0 { value = (*m)[paint*count+i]; }
                if value < n.detail { w = 0.0; } else { w = w*value; }
            } else if k == 79 { w = (w-n.amount)/(1.0-n.amount); }
            else if k == 83 { w = w*n.detail; }
            else if k == 85 || k == 86 {
                let dx: F32 = u-city.x; let dz: F32 = v-city.z;
                if city.zone != 0 { w = (*m)[nodes[city.zone-1].a*count+i]; }
                w = w*ak_math_saturate((city.radius-sqrt(dx*dx+dz*dz))/ak_geo_max_scalar(0.01,step));
            } else if k == 87 || k == 88 || k == 90 || k == 91 || k == 95 || k == 98 {
                let dist: F32 = ak_street_distance(city,u,v);
                let zone: F32 = (*m)[nodes[city.net-1].a*count+i];
                if k == 88 || k == 90 || k == 98 {
                    let gap: F32 = nodes[city.lots-1].detail;
                    w = zone*ak_math_saturate((dist-gap)/ak_geo_max_scalar(0.1,step));
                    if k == 98 { w = zone*n.detail*ak_math_saturate((dist-gap-n.amount)/step); }
                } else {
                    w = zone*ak_math_saturate(0.5-dist/step);
                    if k == 95 { w = zone*n.detail*ak_math_saturate(0.5+(n.amount-dist)/step); }
                }
            } else if k == 92 { w = w*(1.0-ak_math_saturate(((*m)[b+i]-n.amount)/ak_geo_max_scalar(n.detail,0.00001))); }
            else if k == 94 {
                let dx: F32 = u-nodes[n.a-1].amount; let dz: F32 = v-nodes[n.a-1].detail;
                w = ak_math_saturate((n.amount-sqrt(dx*dx+dz*dz))/ak_geo_max_scalar(n.detail,0.0001));
            } else if k == 117 || k == 118 {
                let p: AkLandNode = nodes[n.a-1];
                let mut dx: F32 = u-p.amount; let mut dz: F32 = v-p.detail;
                let mut radius: F32 = n.detail; let mut edge: F32 = step;
                if k == 117 {
                    let q: AkLandNode = nodes[n.b-1];
                    let lx: F32 = q.amount-p.amount; let lz: F32 = q.detail-p.detail;
                    let t: F32 = ak_math_saturate((dx*lx+dz*lz)/ak_geo_max_scalar(lx*lx+lz*lz,0.000001));
                    dx = dx-t*lx; dz = dz-t*lz; radius = n.amount*0.5; edge = ak_geo_max_scalar(step,n.detail);
                }
                w = ak_math_saturate(0.5+(radius-sqrt(dx*dx+dz*dz))/edge);
            }
            (*m)[out+i] = ak_math_saturate(w);
        }
    }
}
