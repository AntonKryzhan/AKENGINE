module ak.editor.land_size
import ak.editor.land

native {
    // Positions and filter widths in units of 1/newCells of a source cell.
    // Pin endpoints so two tiles sharing an edge use exactly the same samples.
    record AkSizeAxis repr(C) { first: USize; end: USize; center: USize; radius: USize; }

    fn ak_size_axis(i: USize, old: USize, cells: USize) -> AkSizeAxis {
        let c: USize = i*old;
        let mut r: USize = cells;
        if old > cells && i != 0 && i != cells { r = old; }
        let mut first: USize = 0;
        if c >= r { first = (c-r)/cells+1; }
        return AkSizeAxis(first,(c+r-1)/cells+1,c,r);
    }

    fn ak_size_weight(axis: AkSizeAxis, pos: USize) -> USize {
        if pos > axis.center { return axis.radius-(pos-axis.center); }
        return axis.radius-(axis.center-pos);
    }

    // Refinement preserves the original diagonal used by ak_terrain_sample.
    // The endpoint case also covers the positive border of the last cell.
    fn ak_size_triangle(t: &AkTerrain, u: USize, v: USize, den: USize) -> F32 {
        let mut x: USize = u/den;
        let mut z: USize = v/den;
        if x == t.cells { x = x-1; }
        if z == t.cells { z = z-1; }
        let a: USize = u-x*den;
        let b: USize = v-z*den;
        let at: USize = z*(t.cells+1)+x;
        let p: F64 = cast<F64>(t.heights[at]);
        let q: F64 = cast<F64>(t.heights[at+1]);
        let r: F64 = cast<F64>(t.heights[at+t.cells+1]);
        let s: F64 = cast<F64>(t.heights[at+t.cells+2]);
        if a+b <= den {
            return cast<F32>((p*cast<F64>(den-a-b)+q*cast<F64>(a)+r*cast<F64>(b))/cast<F64>(den));
        }
        return cast<F32>((s*cast<F64>(a+b-den)+r*cast<F64>(den-a)+q*cast<F64>(den-b))/cast<F64>(den));
    }

    // A wider tent on reduction suppresses aliasing of narrow ridges and paint.
    // Do not filter atlas pixels, repeats, graph nodes or vegetation asset IDs.
    fn ak_size_grid(src: &AkTerrain, dst: &mut AkTerrain, cells: USize) -> Unit {
        ak_size_resample(src,dst,cells,true);
    }

    fn ak_size_resample(src: &AkTerrain, dst: &mut AkTerrain, cells: USize, keep_height: Bool) -> Unit {
        let n: USize = (cells+1)*(cells+1);
        dst.cells = cells;
        resize(&mut dst.heights,n);
        if len(&src.paint) != 0 { resize(&mut dst.paint,n); }
        let mut masks: Buffer<USize> = buffer<USize>(0);
        for i in 0..len(&src.layers) {
            if len(&src.layers[i].mask) != 0 {
                resize(&mut dst.layers[i].mask,n);
                push(&mut masks,i);
            }
        }
        if !keep_height && len(&src.paint) == 0 && len(&masks) == 0 { return; }
        let mut axes: Buffer<AkSizeAxis> = buffer<AkSizeAxis>(cells+1);
        for i in 0..cells+1 { axes[i] = ak_size_axis(i,src.cells,cells); }
        for z in 0..cells+1 {
            let az: AkSizeAxis = axes[z];
            for x in 0..cells+1 {
                let ax: AkSizeAxis = axes[x];
                let out: USize = z*(cells+1)+x;
                if keep_height && cells > src.cells {
                    dst.heights[out] = ak_size_triangle(src,ax.center,az.center,cells);
                    if len(&src.paint) == 0 && len(&masks) == 0 { continue; }
                }
                let mut h: F64 = 0.0;
                let mut weights: Array<U64,15> = zero<Array<U64,15>>();
                let mut total: U64 = 0;
                for j in az.first..az.end {
                    let wz: USize = ak_size_weight(az,j*cells);
                    for i in ax.first..ax.end {
                        let at: USize = j*(src.cells+1)+i;
                        let w: U64 = cast<U64>(wz*ak_size_weight(ax,i*cells));
                        total = total+w;
                        if keep_height && cells < src.cells { h = h+cast<F64>(w)*cast<F64>(src.heights[at]); }
                        if len(&src.paint) != 0 {
                            let packed: U32 = src.paint[at];
                            for k in 0..3 {
                                weights[k] = weights[k]+w*cast<U64>((packed>>cast<U32>(8*k))&255);
                            }
                        }
                        for k in 0..len(&masks) {
                            weights[k+3] = weights[k+3]+w*cast<U64>(src.layers[masks[k]].mask[at]);
                        }
                    }
                }
                if keep_height && cells < src.cells { dst.heights[out] = cast<F32>(h/cast<F64>(total)); }
                if len(&src.paint) != 0 {
                    // Round the cumulative weights to keep the sum at most 255.
                    let mut packed: U32 = 0;
                    let mut sum: U64 = 0;
                    let mut prior: U32 = 0;
                    for k in 0..3 {
                        sum = sum+weights[k];
                        let value: U32 = cast<U32>((sum+total/2)/total);
                        packed = packed | ((value-prior)<<cast<U32>(8*k));
                        prior = value;
                    }
                    dst.paint[out] = packed;
                }
                for k in 0..len(&masks) {
                    dst.layers[masks[k]].mask[out] = cast<U8>((weights[k+3]+total/2)/total);
                }
            }
        }
    }

    fn ak_size_tile(src: &AkEntity, dst: &mut AkEntity, span: F32, cells: USize, gain: F32, stream: Bool) -> Bool {
        let t: &AkTerrain = &src.terrain;
        let count: USize = (t.cells+1)*(t.cells+1);
        if !ak_terrain_valid(t.cells,t.span) || len(&t.heights) != count || len(&t.layers) > 12 ||
            (len(&t.paint) != 0 && len(&t.paint) != count) { return false; }
        for i in 0..len(&t.layers) {
            let m: USize = len(&t.layers[i].mask);
            if m != 0 && m != count { return false; }
        }
        if cells != t.cells { ak_size_grid(t,&mut dst.terrain,cells); }
        dst.terrain.span = span;
        if gain != 1.0 {
            if stream {
                // Generated pages evaluate the graph again. Use one vertical
                // transform across the connected set so future pages match.
                let mut tx: AkEulerTransform = src.transform.value;
                tx.scale.y = tx.scale.y*gain;
                if !is_finite(tx.scale.y) || !ak_tree_valid_scale(tx.scale) { return false; }
                ak_ecs_set_transform(dst,tx);
            } else {
                for i in 0..len(&dst.terrain.heights) {
                    let h: F32 = dst.terrain.heights[i]*gain;
                    if !is_finite(h) || abs(h) > 32768.0 { return false; }
                    dst.terrain.heights[i] = h;
                }
            }
        }
        ak_land_bounds(dst);
        return true;
    }

    // Keep the footprint and any planted vertical offset in terrain space.
    // Palette prototypes and scene objects with no placement metadata are not strokes.
    fn ak_size_plants(old: &AkWorld, next: &mut AkWorld, touched: &Buffer<Bool>) -> Bool {
        for j in 0..len(&old.order) {
            let idx: USize = cast<USize>(old.order[j])-1;
            let p: &AkEntity = &old.entities[idx];
            if p.family.detail == 0 || p.family.detail == 3 || p.family.parent.index == 0 { continue; }
            let slot: USize = cast<USize>(p.family.parent.index)-1;
            if slot >= len(touched) || !(*touched)[slot] { continue; }
            let src: &AkEntity = &old.entities[slot];
            let tr: AkEulerTransform = src.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(tr.rotation);
            let delta: AkVec3 = ak_world_relative(ak_ecs_position(p),ak_ecs_position(src),1024.0);
            let d: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),delta);
            let u: F32 = d.x/tr.scale.x/src.terrain.span;
            let v: F32 = d.z/tr.scale.z/src.terrain.span;
            if abs(u) > 0.50001 || abs(v) > 0.50001 { continue; }
            let x: F32 = ak_math_clamp(u,-0.5,0.5);
            let z: F32 = ak_math_clamp(v,-0.5,0.5);
            let before: AkTerrainPoint = ak_terrain_sample(&src.terrain,x*src.terrain.span,z*src.terrain.span);
            let span: F32 = next.entities[slot].terrain.span;
            let after: AkTerrainPoint = ak_terrain_sample(&next.entities[slot].terrain,x*span,z*span);
            if !before.hit || !after.hit { return false; }
            let y: F32 = d.y-before.p.y*tr.scale.y+after.p.y*next.entities[slot].transform.value.scale.y;
            let offset: AkVec3 = ak_geo_rotate(q,AkVec3(after.p.x*tr.scale.x,y,after.p.z*tr.scale.z));
            let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(&next.entities[slot]),offset,1024.0);
            if !ak_edit_position_valid(point) { return false; }
            ak_edit_position(&mut next.entities[idx],point);
        }
        return true;
    }

    // Follow the same edge and corner rules as painting. Store integer grid
    // offsets so repositioning long chains never compounds the previous step.
    fn ak_size_world(old: &AkWorld, next: &mut AkWorld, slot: USize, span: F32, cells: USize, gain: F32) -> Bool {
        let root: &AkEntity = &old.entities[slot];
        let tx: AkEulerTransform = root.transform.value;
        if !ak_tree_valid_scale(tx.scale) { return false; }
        let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
        let origin: AkWorldPosition = ak_ecs_position(root);
        let mut tiles: Buffer<USize> = buffer<USize>(0);
        for j in 0..len(&old.order) {
            let idx: USize = cast<USize>(old.order[j])-1;
            if old.entities[idx].terrain.cells != 0 { push(&mut tiles,idx); }
        }
        let mut touched: Buffer<Bool> = buffer<Bool>(len(&old.entities));
        let mut queue: Buffer<USize> = buffer<USize>(0);
        let mut grid: Buffer<AkVec3> = buffer<AkVec3>(0);
        touched[slot] = true;
        push(&mut queue,slot);
        push(&mut grid,zero<AkVec3>());
        let mut stream: Bool = false;
        let mut head: USize = 0;
        while head < len(&queue) {
            let a: &AkEntity = &old.entities[queue[head]];
            if a.terrain.streaming { stream = true; }
            for j in 0..len(&tiles) {
                let idx: USize = tiles[j];
                if touched[idx] { continue; }
                let edge: USize = ak_land_edge(a,&old.entities[idx]);
                if edge == 0 { continue; }
                let mut d: AkVec3 = grid[head];
                if edge == 1 || edge == 5 || edge == 7 { d.x = d.x-1.0; }
                if edge == 2 || edge == 6 || edge == 8 { d.x = d.x+1.0; }
                if edge == 3 || edge == 5 || edge == 6 { d.z = d.z-1.0; }
                if edge == 4 || edge == 7 || edge == 8 { d.z = d.z+1.0; }
                touched[idx] = true;
                push(&mut queue,idx);
                push(&mut grid,d);
            }
            head = head+1;
        }
        if cells > 256 && (stream || len(&queue) > 1) { return false; }
        for j in 0..len(&queue) {
            let idx: USize = queue[j];
            let dst: &mut AkEntity = &mut next.entities[idx];
            if !ak_size_tile(&old.entities[idx],dst,span,cells,gain,stream) { return false; }
            if idx == slot || root.terrain.span == span { continue; }
            let offset: AkVec3 = ak_geo_rotate(q,AkVec3(grid[j].x*span*tx.scale.x,0.0,grid[j].z*span*tx.scale.z));
            let point: AkWorldPosition = ak_world_add_offset(origin,offset,1024.0);
            if !ak_edit_position_valid(point) { return false; }
            ak_edit_position(dst,point);
        }
        return ak_size_plants(old,next,&touched);
    }

    fn ak_land_resize(doc: &mut AkDocument, span: F32, cells: USize, height_scale: F32) -> Bool {
        if !ak_land_selected(&*doc) { return ak_edit_fail(doc,"Select a landscape",utf8_bytes(""),0); }
        if !ak_terrain_valid(cells,span) || !(height_scale >= 0.01 && height_scale <= 100.0) {
            return ak_edit_fail(doc,"Use 1-16384 m, 4-4095 cells and a height factor of 0.01-100",utf8_bytes(""),0);
        }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        if doc.live.scene.world.entities[slot].terrain.span == span &&
            doc.live.scene.world.entities[slot].terrain.cells == cells && height_scale == 1.0 { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_size_world(&doc.live.scene.world,&mut next.scene.world,slot,span,cells,height_scale) {
            if cells > 256 { return ak_edit_fail(doc,"Use one finite terrain for native tiles. Check height range and transform",utf8_bytes(""),0); }
            return ak_edit_fail(doc,"Check terrain transform, masks and height range (+/-32768 m)",utf8_bytes(""),0);
        }
        return ak_edit_apply(doc,move next,true,false);
    }
}
