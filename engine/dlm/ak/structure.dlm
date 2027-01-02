module ak.structure
import ak.fracture

native {
    // Parents precede dependants. Zero in the support list denotes an empty socket.
    // Compression is expressed as equivalent mass, gravity cancels in the utilisation ratio.
    record AkStructureNode repr(C) {
        supports: Array<USize,4>; required: USize; collider: USize;
        mass: F32; reserve: F32; center: AkVec3; half: AkVec3; orientation: AkQuat;
        active: Bool; cells: USize; fraction: F32; neck: F32; foot: F32;
        load: F32; first: AkVec3; nominal: F32; rest_arm: F32;
        risk: F32; fatigue: F32; axis: AkVec3;
    }
    record AkStructure repr(C) {
        nodes: Buffer<AkStructureNode>; dirty: Bool; revision: U32;
    }

    fn ak_structure_add(graph: &mut AkStructure, w: &AkPhysicsWorld, id: USize, col: USize,
        links: Array<USize,4>, minimum: USize, grade: F32) -> Bool {
        if id == 0 || id >= len(&graph.nodes) || col >= len(&w.colliders) { return false; }
        let c: AkPhysicsCollider = w.colliders[col];
        if c.body >= len(&w.bodies) { return false; }
        let b: AkPhysicsBody = w.bodies[c.body];
        let mut n: AkStructureNode = zero<AkStructureNode>();
        let mut count: USize = 0;
        for k in 0..4 {
            if links[k] == 0 { continue; }
            if links[k] >= id || !graph.nodes[links[k]].active { return false; }
            for j in 0..k { if links[j] == links[k] { return false; } }
            count = count+1;
        }
        if minimum > count { return false; }
        n.mass = ak_pc_max(b.mass,0.01); n.center = ak_world_relative(b.position,zero<AkWorldPosition>(),1024.0);
        n.half = c.extent; n.orientation = b.rotation; n.supports = links; n.required = minimum;
        n.collider = col; n.active = true; n.fraction = 1.0; n.neck = 1.0; n.foot = 1.0;
        n.reserve = 1.35+0.82*ak_math_clamp(grade,0.0,1.5);
        graph.nodes[id] = n; graph.dirty = true;
        return true;
    }

    // Cut volumes already contain only the largest connected island. A severed
    // upper stump has no foundation, a lower stump can stand but loses its sockets.
    fn ak_structure_section(n: &mut AkStructureNode, v: &AkCutVolume) -> Unit {
        n.cells = v.remaining;
        n.fraction = cast<F32>(v.remaining)/ak_pc_max(1.0,cast<F32>(v.initial));
        n.neck = 1.0; n.foot = 1.0;
        if v.remaining == 0 { n.neck = 0.0; n.foot = 0.0; return; }
        if v.kind != 3 { n.neck = n.fraction; return; }
        let area: F32 = cast<F32>(v.nx*v.nz);
        for y in 0..v.ny {
            let mut count: USize = 0;
            for x in 0..v.nx { count = count+ak_cut_popcount(v.bits_[y*v.nx+x]); }
            let ratio: F32 = cast<F32>(count)/area;
            if y == 0 && n.required == 0 { n.foot = ratio; }
            if count != 0 { n.neck = ak_pc_min(n.neck,ratio); }
        }
        if n.half.y < ak_pc_max(n.half.x,n.half.z)*0.24 { n.neck = n.fraction; }
    }

    fn ak_structure_socket(n: &AkStructureNode, other: AkVec3, w: &AkPhysicsWorld) -> F32 {
        if n.fraction >= 1.0 { return 1.0; }
        let cut: USize = w.colliders[n.collider].cut;
        if cut == 0 { return 1.0; }
        let v: &AkCutVolume = &w.cuts[cut-1];
        let p: AkVec3 = ak_cut_inverse(n.orientation,ak_geo_subtract(other,n.center));
        let x: USize = ak_cut_index(p.x,n.half.x,v.step.x,v.nx);
        let y: USize = ak_cut_index(p.y,n.half.y,v.step.y,v.ny);
        let z: USize = ak_cut_index(p.z,n.half.z,v.step.z,v.nz);
        let mut area: F32 = 0.0; let mut intact: F32 = 0.0;
        for j in saturating_sub(y,USize(1))..y+2 {
            if j >= v.ny { continue; }
            for i in saturating_sub(x,USize(1))..x+2 {
                if i >= v.nx { continue; }
                for k in saturating_sub(z,USize(1))..z+2 {
                    if k >= v.nz { continue; }
                    area = area+1.0;
                    if (v.bits_[i+v.nx*j] & ak_cut_bit(k)) != 0 { intact = intact+1.0; }
                }
            }
        }
        return intact/ak_pc_max(area,1.0);
    }

    fn ak_structure_check(graph: &mut AkStructure, w: &AkPhysicsWorld, id: USize, attached: Bool) -> Unit {
        let n: &mut AkStructureNode = &mut graph.nodes[id];
        if !n.active { return; }
        if !attached { n.active = false; graph.dirty = true; return; }
        let cut: USize = w.colliders[n.collider].cut;
        if cut != 0 && cut <= len(&w.cuts) {
            let v: &AkCutVolume = &w.cuts[cut-1];
            if v.remaining != v.initial && (v.remaining != n.cells || (v.remaining == 0 && n.fraction > 0.0)) {
                ak_structure_section(n,v); graph.dirty = true;
            }
        }
    }

    // Distribute reactions from the roof down. The resultant of each child acts
    // at its joint instead of at the centre of the supporting slab.
    fn ak_structure_solve(graph: &mut AkStructure, w: &AkPhysicsWorld, calibrate: Bool) -> Unit {
        if !graph.dirty { return; }
        graph.dirty = false; graph.revision = wrapping_add(graph.revision,U32(1));
        for i in 1..len(&graph.nodes) {
            let n: &mut AkStructureNode = &mut graph.nodes[i];
            if !n.active { continue; }
            n.load = n.mass*n.fraction; n.first = zero<AkVec3>();
        }
        let mut i: USize = len(&graph.nodes);
        while i > 1 {
            i = i-1;
            let mut n: AkStructureNode = graph.nodes[i];
            if !n.active { continue; }
            let mut share: Array<F32,4> = zero<Array<F32,4>>();
            let mut pressure: F32 = 0.0; let mut bearing: F32 = 0.0;
            let mut pivot: AkVec3 = zero<AkVec3>();
            let mut live: USize = 0;
            let center: AkVec3 = ak_geo_add(n.center,ak_geo_scale(n.first,1.0/ak_pc_max(0.01,n.load)));
            let span: F32 = ak_pc_max(0.25,sqrt(n.half.x*n.half.x+n.half.z*n.half.z));
            for k in 0..4 {
                let parent: USize = n.supports[k];
                if parent == 0 { continue; }
                let p: AkStructureNode = graph.nodes[parent];
                if !p.active || p.foot == 0.0 { continue; }
                let contact: F32 = ak_pc_min(ak_structure_socket(&n,p.center,w),ak_structure_socket(&p,n.center,w));
                let section: F32 = ak_pc_min(contact,p.neck);
                if section <= 0.02 { continue; }
                let arm: AkVec3 = ak_geo_subtract(p.center,center);
                share[k] = section/(0.32+sqrt(arm.x*arm.x+arm.z*arm.z)/span);
                pressure = pressure+share[k]; bearing = bearing+section; live = live+1;
                pivot = ak_geo_add(pivot,ak_geo_scale(arm,share[k]));
            }
            if pressure > 0.0 { pivot = ak_geo_scale(pivot,1.0/pressure); }
            pivot.y = 0.0;
            let arm: F32 = ak_geo_length(pivot)/span;
            if calibrate { n.nominal = n.load; n.rest_arm = arm; }
            let bend: F32 = ak_pc_max(0.0,arm-n.rest_arm);
            let section: F32 = ak_pc_min(n.foot,n.neck);
            n.risk = n.load*(1.0+0.72*bend)/ak_pc_max(0.001,n.nominal*n.reserve*section);
            if n.required > 0 {
                let joint: F32 = (cast<F32>(n.required)-0.26)*(1.0+0.24*ak_pc_max(0.0,bend-0.12))/ak_pc_max(bearing,0.01);
                n.risk = ak_pc_max(n.risk,joint);
                if live == 0 || (live == 1 && n.required >= 2) { n.risk = 8.0; }
            }
            if n.foot == 0.0 || n.fraction < 0.055 { n.risk = 8.0; }
            n.axis = ak_geo_normalize(AkVec3(-pivot.z,0.0,pivot.x),AkVec3(0.71,0.0,0.704));
            graph.nodes[i] = n;
            for k in 0..4 {
                if share[k] <= 0.0 { continue; }
                let p: &mut AkStructureNode = &mut graph.nodes[n.supports[k]];
                let force: F32 = n.load*share[k]/pressure;
                let offset: AkVec3 = AkVec3(ak_math_clamp(center.x-p.center.x,-p.half.x,p.half.x),0.0,
                    ak_math_clamp(center.z-p.center.z,-p.half.z,p.half.z));
                p.first = ak_geo_add(p.first,ak_geo_scale(offset,force)); p.load = p.load+force;
            }
        }
    }

    fn ak_structure_yield(n: &mut AkStructureNode, dt: F32) -> Bool {
        if !n.active || dt <= 0.0 { return false; }
        if n.risk <= 1.0 { n.fatigue = ak_pc_max(0.0,n.fatigue-dt*0.62); return false; }
        n.fatigue = n.fatigue+dt*ak_pc_min(18.0,1.35+6.0*(n.risk-1.0));
        return n.fatigue >= 1.0;
    }
}
