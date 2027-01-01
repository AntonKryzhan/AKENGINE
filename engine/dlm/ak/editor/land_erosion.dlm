module ak.editor.land_erosion
import ak.editor.land_graph
import ak.ecs

native {
    // One simulation per stroke. Each shared edge sample is a single control
    // volume, even where four terrain tiles meet. The ghost ring has no flux.
    record AkErosionCell repr(C) {
        height: F32; loose: F32; water: F32; mask: F32;
        deposit: F32; removed: F32; room: F32;
        initial: F32; conductance: F32; flow: U8; donors: U8; present: Bool;
    }
    record AkErosionGrid repr(C) {
        left: USize; top: USize; right: USize; bottom: USize; stride: USize; jump: USize;
        field: Buffer<AkErosionCell>; order: Buffer<U32>;
    }

    fn ak_erode_bound(x: F32, cells: USize) -> USize {
        return cast<USize>(ak_math_clamp(floor(x),0.0,cast<F32>(3*cells)));
    }

    fn ak_erode_footprint(s: &AkLandStudio, g: &mut AkErosionGrid, basin: Bool) -> Bool {
        let n: USize = s.stroke.cells;
        let scale: F32 = cast<F32>(n)/s.stroke.span;
        let mid: F32 = 1.5*cast<F32>(n);
        let mut radius: F32 = 32768.0;
        g.left = n*3; g.top = n*3;
        for i in 0..len(&s.stamps) {
            let p: AkVec3 = s.stamps[i];
            if !(p.y > 0.0 && p.y <= 32768.0 && abs(p.x) <= s.stroke.span && abs(p.z) <= s.stroke.span) { return false; }
            let a: USize = ak_erode_bound(mid+(p.x-p.y)*scale,n);
            let b: USize = ak_erode_bound(mid+(p.z-p.y)*scale,n);
            let c: USize = ak_erode_bound(mid+(p.x+p.y)*scale,n);
            let d: USize = ak_erode_bound(mid+(p.z+p.y)*scale,n);
            radius = ak_geo_min_scalar(radius,p.y);
            if a < g.left { g.left = a; }
            if b < g.top { g.top = b; }
            if c > g.right { g.right = c; }
            if d > g.bottom { g.bottom = d; }
        }
        // Large, tiled heightfields arrive in one continuous coordinate
        // system. Never allocate a speculative 3 x 3 neighbourhood for them.
        if len(&s.adjacent) == 0 {
            if g.left < n { g.left = n; }
            if g.top < n { g.top = n; }
            if g.right > n*2 { g.right = n*2; }
            if g.bottom > n*2 { g.bottom = n*2; }
            if g.left > g.right || g.top > g.bottom { return false; }
        }
        // Very large storms solve on a wider catchment lattice. Only
        // displacement is prolonged, never the underlying relief. Narrow
        // strokes keep their native sampling even on a 4096 x 4096 map.
        g.jump = 1;
        let area: USize = (g.right-g.left+1)*(g.bottom-g.top+1);
        while len(&s.adjacent) == 0 && area > 1048576*g.jump*g.jump && radius*scale >= 24.0*cast<F32>(g.jump) {
            g.jump = g.jump*2;
        }
        if basin {
            // Large catchments need a second scale: the trunk streams drain
            // long slopes, then finer tributaries follow the new gradients.
            // Keep narrow brushes and small catchments at native resolution.
            if area < 262144 { return false; }
            let fine: USize = g.jump;
            while area > 65536*g.jump*g.jump && radius*scale >= 32.0*cast<F32>(g.jump) { g.jump = g.jump*2; }
            if g.jump == fine { return false; }
        }
        g.stride = (g.right-g.left)/g.jump+3;
        resize(&mut g.field,g.stride*((g.bottom-g.top)/g.jump+3));
        let blend: F32 = 1.0/ak_geo_max_scalar(0.00001,1.0-s.values[2]*s.values[2]);
        // Overlap controls the wetted area, not the number of time steps.
        for i in 0..len(&s.stamps) {
            let p: AkVec3 = s.stamps[i];
            let a: USize = ak_erode_bound(mid+(p.x-p.y)*scale,n);
            let b: USize = ak_erode_bound(mid+(p.z-p.y)*scale,n);
            let c: USize = ak_erode_bound(mid+(p.x+p.y)*scale,n);
            let d: USize = ak_erode_bound(mid+(p.z+p.y)*scale,n);
            let mut reach: F32 = p.y*scale;
            // Inset by one interpolation footprint so that no contribution
            // can reach outside the original brush, even at a diagonal.
            if g.jump > 1 { reach = reach-1.415*cast<F32>(g.jump); }
            if a > g.right || b > g.bottom || c < g.left || d < g.top { continue; }
            let mut lo: USize = a; let mut hi: USize = c;
            if lo < g.left { lo = g.left; }
            if hi > g.right { hi = g.right; }
            for z in b..d+1 {
                if z < g.top || z > g.bottom || (z-g.top)%g.jump != 0 { continue; }
                let dz: F32 = (cast<F32>(z)-mid-p.z*scale)/reach;
                let row: USize = ((z-g.top)/g.jump+1)*g.stride;
                for col in (lo-g.left)/g.jump..(hi-g.left)/g.jump+1 {
                    let x: USize = g.left+col*g.jump;
                    let k: USize = row+col+1;
                    if g.field[k].mask == 1.0 { continue; }
                    let dx: F32 = (cast<F32>(x)-mid-p.x*scale)/reach;
                    let mut dist: F32 = dx*dx+dz*dz;
                    if s.square { dist = ak_geo_max_scalar(dx*dx,dz*dz); }
                    let w: F32 = ak_math_saturate((1.0-dist)*blend);
                    if w*w > g.field[k].mask { g.field[k].mask = w*w; }
                }
            }
        }
        return true;
    }

    // Two smooth fracture fields, rotated independently so their seams
    // cannot lock the channels to rows of cells.
    fn ak_erode_rock(x: USize, z: USize, band: USize) -> F32 {
        // Integer rotations keep the lattice coordinates exact. The bias
        // is a whole number of periods covering the 3 x 3 tile domain.
        let mut scale: USize = 5*band;
        let mut a: USize = 4*x+3*z+2048*scale;
        let mut b: USize = 4*z+2048*scale-3*x;
        if band == 4 {
            scale = 13*band;
            a = 12*x+2048*scale-5*z; b = 12*z+5*x+2048*scale;
        }
        let u: I32 = cast<I32>(a/scale)-2048; let v: I32 = cast<I32>(b/scale)-2048;
        let sx: F32 = cast<F32>(a%scale)/cast<F32>(scale);
        let sz: F32 = cast<F32>(b%scale)/cast<F32>(scale);
        let rx: F32 = sx*sx*(3.0-2.0*sx); let rz: F32 = sz*sz*(3.0-2.0*sz);
        let seed: U32 = cast<U32>(band);
        let top: F32 = ak_math_lerp(ak_shader_hash(u,v,seed),ak_shader_hash(u+1,v,seed),rx);
        let bottom: F32 = ak_math_lerp(ak_shader_hash(u,v+1,seed),ak_shader_hash(u+1,v+1,seed),rx);
        return ak_math_lerp(top,bottom,rz);
    }

    // Input samples are read once before the first step. On return only
    // modified neighbours need a copy for the editor's stroke transaction.
    fn ak_erode_read(g: &mut AkErosionGrid, t: &AkTerrain, x: USize, z: USize) -> Bool {
        if x > g.right || z > g.bottom || x+t.cells < g.left || z+t.cells < g.top { return true; }
        for j in 0..t.cells+1 {
            if z+j < g.top || z+j > g.bottom || (z+j-g.top)%g.jump != 0 { continue; }
            let row: USize = ((z+j-g.top)/g.jump+1)*g.stride;
            for col in 0..g.stride-2 {
                let gx: USize = g.left+col*g.jump;
                if gx < x || gx > x+t.cells { continue; }
                let i: USize = gx-x;
                let k: USize = row+col+1;
                if g.field[k].mask == 0.0 || g.field[k].present { continue; }
                let h: F32 = t.heights[j*(t.cells+1)+i];
                if !(abs(h) <= 32768.0) { return false; }
                g.field[k].initial = h; g.field[k].height = h; g.field[k].present = true;
                // A fixed local permeability field breaks ties on featureless
                // slopes. Only routing changes, no displacement is added.
                let u: USize = col; let v: USize = (z+j-g.top)/g.jump;
                let r: F32 = 0.70*ak_erode_rock(u,v,11)+0.30*ak_erode_rock(u,v,4);
                g.field[k].conductance = r;
            }
        }
        return true;
    }

    fn ak_erode_write(g: &AkErosionGrid, t: &mut AkTerrain, src: &AkTerrain, x: USize, z: USize, n: USize) -> Bool {
        if x > g.right || z > g.bottom || x+n < g.left || z+n < g.top { return false; }
        let mut changed: Bool = false;
        if g.jump > 1 {
            // Add the bilinear storm delta to each original height. Clamping
            // at the map limit also covers incomplete final rows/columns.
            let scale: F32 = 1.0/cast<F32>(g.jump);
            let last: USize = (g.bottom-g.top)/g.jump;
            for j in 0..g.bottom-g.top+1 {
                let row: USize = (j/g.jump+1)*g.stride;
                let mut lower: USize = row+g.stride;
                if j/g.jump == last { lower = row; }
                let v: F32 = cast<F32>(j%g.jump)*scale;
                let start: USize = (g.top+j-z)*(n+1)+g.left-x;
                for i in 0..g.right-g.left+1 {
                    let u: F32 = cast<F32>(i%g.jump)*scale;
                    let col: USize = i/g.jump+1;
                    let mut right: USize = col+1;
                    if right == g.stride-1 { right = col; }
                    let a: F32 = ak_math_lerp(g.field[row+col].height-g.field[row+col].initial,
                        g.field[row+right].height-g.field[row+right].initial,u);
                    let b: F32 = ak_math_lerp(g.field[lower+col].height-g.field[lower+col].initial,
                        g.field[lower+right].height-g.field[lower+right].initial,u);
                    let old: F32 = t.heights[start+i];
                    let h: F32 = ak_math_clamp(old+ak_math_lerp(a,b,v),-32768.0,32768.0);
                    if h != old { t.heights[start+i] = h; changed = true; }
                }
            }
            return changed;
        }
        let mut first: USize = 0; let mut end: USize = n+1;
        if x < g.left { first = g.left-x; }
        if x+n > g.right { end = g.right-x+1; }
        for j in 0..n+1 {
            if z+j < g.top || z+j > g.bottom { continue; }
            let row: USize = (z+j-g.top+1)*g.stride;
            for i in first..end {
                let k: USize = row+(x+i-g.left+1);
                if !g.field[k].present { continue; }
                let at: USize = j*(n+1)+i;
                let h: F32 = g.field[k].height;
                if t.cells == 0 {
                    if h == src.heights[at] { continue; }
                    *t = ak_terrain_copy(src);
                }
                if h == t.heights[at] { continue; }
                t.heights[at] = h;
                changed = true;
            }
        }
        return changed;
    }

    fn ak_erode_bed(a: AkErosionCell, strata: F32) -> F32 {
        let bed: F32 = (a.height-a.loose)/strata+1.8*a.conductance;
        let seam: F32 = ak_math_saturate((abs(bed-floor(bed)-0.5)-0.08)*5.0);
        return 0.4+0.6*seam*seam*(3.0-2.0*seam);
    }

    fn ak_erode_step(g: &mut AkErosionGrid, step: F32, strength: F32, strata: F32, repose: F32, dry: Bool, rainfall: F32) -> Bool {
        let stride: USize = g.stride;
        let offsets: Array<USize,9> = array<Array<USize,9>>(0,2,stride*2,stride*2+2,1,stride,stride+2,stride*2+1,stride+1);
        let mut moved: Bool = false;
        // A strictly descending receiver graph has no cycles. Store direction
        // and indegree in bytes. The ninth direction is a closed depression.
        for i in 0..len(&g.field) {
            if !g.field[i].present { continue; }
            let base: USize = i-stride-1;
            let a: AkErosionCell = g.field[i];
            let mut direction: USize = 8;
            let mut best: F32 = 0.0;
            for k in 0..8 {
                let target: USize = base+offsets[k];
                if !g.field[target].present { continue; }
                let drop: F32 = a.height-g.field[target].height;
                if drop <= 0.0 { continue; }
                let mut gradient: F32 = drop;
                if k < 4 { gradient = gradient*0.70710678; }
                if !dry {
                    let permeability: F32 = g.field[target].conductance;
                    gradient = gradient*(0.003+permeability*permeability*permeability*permeability);
                }
                if gradient > best { direction = k; best = gradient; }
            }
            g.field[i].flow = cast<U8>(direction);
            g.field[i].water = a.mask*rainfall;
            if direction == 8 { continue; }
            let next: USize = base+offsets[direction];
            let fall: F32 = a.height-g.field[next].height;
            let w: F32 = ak_geo_min_scalar(a.mask,g.field[next].mask);
            if dry {
                // Dry rockfall mobilises only material above the angle of
                // repose. Limit simultaneous deposits from eight neighbours.
                let slump: F32 = 0.095*ak_geo_max_scalar(0.0,best-repose*step);
                let capacity: F32 = ak_geo_min_scalar(0.115*fall,slump*strength*w);
                if capacity <= 0.0 { continue; }
                let loose: F32 = ak_geo_min_scalar(a.loose,capacity);
                let load: F32 = loose+(capacity-loose)*ak_erode_bed(a,strata);
                g.field[i].removed = load;
                g.field[next].deposit = g.field[next].deposit+load;
            } else {
                g.field[next].donors = g.field[next].donors+U8(1);
                g.field[next].room = ak_geo_max_scalar(g.field[next].room,0.35*fall*w);
            }
            moved = true;
        }
        if !moved { return false; }
        if !dry {
            // Drain the complete watershed in topological order, with
            // infiltration on each edge. The flow duration no longer limits
            // runoff to travelling just one cell per iteration.
            let mut count: USize = 0;
            for i in 0..len(&g.field) {
                if g.field[i].present && g.field[i].donors == U8(0) {
                    g.order[count] = cast<U32>(i); count = count+1;
                }
            }
            let mut head: USize = 0;
            while head < count {
                let i: USize = cast<USize>(g.order[head]); head = head+1;
                let a: AkErosionCell = g.field[i];
                if a.flow == U8(8) { continue; }
                let next: USize = i-stride-1+offsets[cast<USize>(a.flow)];
                g.field[next].water = g.field[next].water+0.996*a.water;
                g.field[next].donors = g.field[next].donors-U8(1);
                if g.field[next].donors == U8(0) {
                    g.order[count] = cast<U32>(next); count = count+1;
                }
            }
            // Implicit stream power, solved from outlet to source. A channel
            // lowering its bed exposes upstream headcuts. Incision increases
            // with drainage area, hillsides retain their interfluves.
            for j in 0..count {
                let i: USize = cast<USize>(g.order[count-1-j]);
                let a: AkErosionCell = g.field[i];
                if a.flow == U8(8) { continue; }
                let next: USize = i-stride-1+offsets[cast<USize>(a.flow)];
                let b: AkErosionCell = g.field[next];
                let w: F32 = ak_geo_min_scalar(a.mask,b.mask);
                let mut length: F32 = 1.0;
                if a.flow < U8(4) { length = 1.41421356; }
                let fall: F32 = a.height-b.height+b.removed;
                let power: F32 = sqrt(a.water)*ak_math_saturate((a.water-6.0)/58.0);
                let rate: F32 = (0.0007+0.035*power)*strength*w/length;
                let cut: F32 = fall*rate/(1.0+rate);
                let bank: F32 = ak_geo_max_scalar(0.0,fall-length*repose*step);
                let retreat: F32 = ak_math_saturate((b.water-14.0)/55.0)*0.10*strength*w;
                let capacity: F32 = ak_geo_max_scalar(cut,bank*retreat/(1.0+retreat));
                let loose: F32 = ak_geo_min_scalar(a.loose,capacity);
                g.field[i].removed = loose+(capacity-loose)*ak_erode_bed(a,strata);
            }
            // Advect suspended material through the network. Sediment is
            // dropped gradually as the stream slows or leaves the brush.
            for j in 0..count {
                let i: USize = cast<USize>(g.order[j]);
                let a: AkErosionCell = g.field[i];
                if a.flow == U8(8) { continue; }
                let next: USize = i-stride-1+offsets[cast<USize>(a.flow)];
                let b: AkErosionCell = g.field[next];
                let speed: F32 = ak_math_saturate((a.height-b.height)/(step*0.2));
                let carry: F32 = (0.42+0.57*speed)*ak_math_saturate(4.0*b.mask);
                let load: F32 = a.removed+carry*a.deposit;
                g.field[i].removed = load;
                g.field[next].deposit = b.deposit+load;
            }
            // A closed outlet can only accept a fraction of a large flood.
            // Propagate its storage limit uphill instead of piling every
            // tributary into a spike. Both sides of each flux use one factor.
            for j in 0..count {
                let i: USize = cast<USize>(g.order[count-1-j]);
                let a: AkErosionCell = g.field[i];
                let next: USize = i-stride-1+offsets[cast<USize>(a.flow)];
                let sent: F32 = a.removed*g.field[next].room;
                let received: F32 = ak_geo_min_scalar(a.deposit,sent+a.room);
                g.field[i].removed = sent; g.field[i].deposit = received;
                if a.deposit > 0.0 { g.field[i].room = received/a.deposit; }
            }
        }
        for i in 0..len(&g.field) {
            let a: &mut AkErosionCell = &mut g.field[i];
            if !a.present { continue; }
            let delta: F32 = a.deposit-a.removed;
            a.height = ak_math_clamp(a.height+delta,-32768.0,32768.0);
            a.loose = ak_geo_max_scalar(0.0,a.loose+delta);
            a.room = 0.0; a.deposit = 0.0; a.removed = 0.0;
        }
        return true;
    }

    // Finite-width banks. Spread only the storm's differential
    // displacement, never the original heights. Each face exchanges a
    // single downhill flux, bounded by the remaining height difference.
    fn ak_erode_banks(g: &mut AkErosionGrid, step: F32, width_scale: F32) -> Unit {
        let width: F32 = ak_geo_min_scalar(0.18,0.36/step)*width_scale;
        for i in 0..len(&g.field) {
            let a: AkErosionCell = g.field[i];
            if !a.present { continue; }
            let da: F32 = a.height-a.initial;
            let mut exchange: F32 = a.room;
            for k in 0..2 {
                let mut j: USize = i+1;
                if k == 1 { j = i+g.stride; }
                let b: AkErosionCell = g.field[j];
                if !b.present { continue; }
                let mut diff: F32 = (b.height-b.initial)-da;
                let relief: F32 = b.height-a.height;
                if diff*relief <= 0.0 { continue; }
                if abs(diff) > abs(relief) { diff = relief; }
                let mut w: F32 = a.mask;
                if b.mask < w { w = b.mask; }
                let mut flux: F32 = diff*width;
                if w < 0.2 { flux = flux*(5.0*w); }
                exchange = exchange+flux;
                g.field[j].room = b.room-flux;
            }
            g.field[i].room = exchange;
        }
        for i in 0..len(&g.field) {
            let a: &mut AkErosionCell = &mut g.field[i];
            if a.room == 0.0 { continue; }
            a.height = a.height+a.room;
            a.room = 0.0;
        }
    }

    // A second drainage network solves the large channels before the
    // tributaries. Restrict and prolong with the same quadratic B-spline.
    // Each coarse node represents exactly pitch^2 samples, so a sediment
    // transfer has the same volume at both ends, including across tiles.
    fn ak_erode_trunks(g: &mut AkErosionGrid, pitch: USize, spacing: F32, storm: F32,
        strata: F32, repose: F32, passes: USize) -> Bool {
        if pitch < 2 || pitch > 16 { return false; }
        let cols: USize = (g.stride-1)/pitch;
        let rows: USize = (len(&g.field)/g.stride-1)/pitch;
        if cols < 6 || rows < 6 { return false; }
        let h: F32 = cast<F32>(pitch);
        let mut trunk: AkErosionGrid = zero<AkErosionGrid>();
        trunk.stride = cols;
        resize(&mut trunk.field,cols*rows);
        resize(&mut trunk.order,cols*rows);
        let mut kernel: Array<F32,48> = zero<Array<F32,48>>();
        for k in 1..3*pitch {
            let x: F32 = abs(cast<F32>(k)/h-1.5);
            if x <= 0.5 { kernel[k] = 0.75-x*x; }
            else { kernel[k] = 0.5*(1.5-x)*(1.5-x); }
        }
        for j in 1..rows-1 {
            for i in 1..cols-1 {
                let first: USize = ((j-1)*g.stride+i-1)*pitch;
                let mut sum: F64 = 0.0;
                let mut wet: F32 = 0.0;
                let mut full: Bool = true;
                for z in 1..3*pitch {
                    let row: USize = first+z*g.stride;
                    for x in 1..3*pitch {
                        let a: &AkErosionCell = &g.field[row+x];
                        if !a.present { full = false; break; }
                        let w: F32 = kernel[x]*kernel[z];
                        sum = sum+cast<F64>(w)*cast<F64>(a.height);
                        wet = wet+w*a.mask;
                    }
                    if !full { break; }
                }
                // Partial stencils must not carry material out of the brush.
                if !full { continue; }
                let a: &mut AkErosionCell = &mut trunk.field[j*cols+i];
                a.present = true; a.mask = wet/(h*h);
                a.height = cast<F32>(sum)/(h*h); a.initial = a.height;
                a.conductance = 0.70*ak_erode_rock(i,j,11)+0.30*ak_erode_rock(i,j,4);
            }
        }
        // Each receiver spans h elementary flow paths. Runoff from the
        // catchment widens and deepens the trunk more than its tributaries.
        let mut moved: Bool = false;
        for i in 0..passes {
            if !ak_erode_step(&mut trunk,spacing*h,storm,strata,repose,false,h) { break; }
            moved = true;
        }
        if !moved { return false; }
        for j in 1..rows-1 {
            for i in 1..cols-1 {
                let a: AkErosionCell = trunk.field[j*cols+i];
                let delta: F32 = a.height-a.initial;
                if delta == 0.0 { continue; }
                let first: USize = ((j-1)*g.stride+i-1)*pitch;
                for z in 1..3*pitch {
                    let row: USize = first+z*g.stride;
                    let change: F32 = kernel[z]*delta;
                    for x in 1..3*pitch {
                        g.field[row+x].room = g.field[row+x].room+change*kernel[x];
                    }
                }
            }
        }
        for i in 0..len(&g.field) {
            let a: &mut AkErosionCell = &mut g.field[i];
            if a.room == 0.0 { continue; }
            a.height = ak_math_clamp(a.height+a.room,-32768.0,32768.0);
            a.room = 0.0;
        }
        return true;
    }

    fn ak_land_erode(s: &mut AkLandStudio, world: &AkWorld, steps: USize, strata: F32, talus: F32) -> Bool {
        return ak_land_erode_scaled(s,world,steps,strata,talus,1.0);
    }

    fn ak_land_erode_scaled(s: &mut AkLandStudio, world: &AkWorld, steps: USize, strata: F32, talus: F32,
        scale: F32) -> Bool {
        if !(scale >= 0.25 && scale <= 16.0) { return false; }
        let n: USize = s.stroke.cells;
        let span: F32 = s.stroke.span;
        if !ak_terrain_valid(n,span) || (n > 256 && len(&s.adjacent) != 0) || len(&s.stroke.heights) != (n+1)*(n+1) ||
            steps == 0 || steps > 64 || !(strata >= 0.05 && strata <= 128.0 && talus >= 15.0 && talus <= 85.0) ||
            !(s.values[1] > 0.0 && s.values[1] <= 100.0 && s.values[2] >= 0.0 && s.values[2] <= 1.0) ||
            len(&s.stamps) == 0 || len(&s.stamps) > 4096 || len(&s.adjacent) > 8 { return false; }
        let mut remaining: USize = steps;
        if !s.erase && n >= 511 && steps >= 8 && len(&s.adjacent) == 0 {
            let coarse: USize = (steps*3)/4;
            if ak_erode_solve(s,world,coarse,strata,talus,true,scale) { remaining = steps-coarse; }
        }
        return ak_erode_solve(s,world,remaining,strata,talus,false,scale) || remaining != steps;
    }

    fn ak_erode_solve(s: &mut AkLandStudio, world: &AkWorld, steps: USize, strata: F32, talus: F32, basin: Bool, scale: F32) -> Bool {
        let n: USize = s.stroke.cells;
        let span: F32 = s.stroke.span;
        let mut g: AkErosionGrid = zero<AkErosionGrid>();
        if !ak_erode_footprint(&*s,&mut g,basin) || !ak_erode_read(&mut g,&s.stroke,n,n) { return false; }
        let mut xs: Array<USize,8> = zero<Array<USize,8>>();
        let mut zs: Array<USize,8> = zero<Array<USize,8>>();
        for i in 0..len(&s.adjacent) {
            let part: &AkLandNeighbor = &s.adjacent[i];
            if part.slot >= len(&world.entities) || part.stroke.cells != 0 { return false; }
            let t: &AkTerrain = &world.entities[part.slot].terrain;
            if t.cells != n || t.span != span || len(&t.heights) != (n+1)*(n+1) ||
                !(abs(part.offset.x) <= span && abs(part.offset.z) <= span) { return false; }
            xs[i] = cast<USize>(floor(part.offset.x/span+1.5))*n;
            zs[i] = cast<USize>(floor(part.offset.z/span+1.5))*n;
            if !ak_erode_read(&mut g,t,xs[i],zs[i]) { return false; }
        }
        if !s.erase { resize(&mut g.order,len(&g.field)); }
        let angle: F32 = talus*0.01745329252;
        let repose: F32 = sin(angle)/cos(angle);
        let strength: F32 = 2.0*s.values[1]/(1.0+s.values[1]);
        let mut moved: Bool = false;
        // A complete catchment drains on every sweep. Integrate longer
        // storms in fewer implicit steps on very large footprints.
        let mut passes: USize = (steps+3)/4;
        if s.erase { passes = steps; }
        let limit: USize = 1+1572864/len(&g.field);
        if passes > limit { passes = limit; }
        let dt: F32 = cast<F32>(steps)/cast<F32>(passes);
        let spacing: F32 = span*cast<F32>(g.jump)/cast<F32>(n);
        let mut storm: F32 = strength*dt;
        let mut narrow: F32 = 1.0;
        if !s.erase && scale > 1.0 {
            // Resolve broad valleys first, then smaller networks on their
            // flanks. Fade each octave in and out continuously. Keep the
            // original lattice for the smallest feeders at every scale.
            let mut pitch: USize = 16;
            while pitch >= 2 {
                let mut q: F32 = scale/cast<F32>(pitch);
                // If the requested watershed does not fit the stroke, use
                // the widest network that fits rather than losing its cut.
                if !moved && q > 1.0 { q = 1.0; }
                if q > 0.5 && q < 4.0 {
                    let mut weight: F32 = 2.0*q-1.0;
                    if q > 1.0 { weight = 1.0-0.68*(q-1.0); }
                    if q > 2.0 { weight = 0.16*(4.0-q); }
                    if ak_erode_trunks(&mut g,pitch,spacing,storm*weight,strata,repose,passes) {
                        moved = true;
                    }
                }
                pitch = pitch/2;
            }
            if moved { storm = storm*(0.40+0.60*ak_geo_max_scalar(0.0,2.0-scale)); }
        } else if !s.erase && scale < 1.0 {
            // Smaller contributing areas can initiate a rill, but each
            // channel carries less sediment and its banks spread less.
            narrow = scale; storm = storm*scale;
        }
        for i in 0..passes {
            if !ak_erode_step(&mut g,spacing,storm,strata,repose,s.erase,1.0/narrow) { break; }
            moved = true;
        }
        if !moved { return false; }
        if !s.erase {
            ak_erode_banks(&mut g,spacing,narrow);
            if spacing < 2.0 { ak_erode_banks(&mut g,spacing,narrow); }
        }
        let mut changed: Bool = ak_erode_write(&g,&mut s.stroke,&s.base,n,n,n);
        for i in 0..len(&s.adjacent) {
            let part: &mut AkLandNeighbor = &mut s.adjacent[i];
            if ak_erode_write(&g,&mut part.stroke,&world.entities[part.slot].terrain,xs[i],zs[i],n) { changed = true; }
        }
        return changed;
    }
}
