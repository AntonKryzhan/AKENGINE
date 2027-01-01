module ak.editor.land_stream
import ak.editor.land
import ak.editor.cover_mesh

native {
    fn ak_ground_maps(dst: &mut AkTerrain, t: &AkTerrain) -> Unit {
        dst.cells = t.cells; dst.span = t.span;
        resize(&mut dst.heights,len(&t.heights)); resize(&mut dst.paint,len(&t.paint));
        for i in 0..len(&t.heights) { dst.heights[i] = t.heights[i]; }
        for i in 0..len(&t.paint) { dst.paint[i] = t.paint[i]; }
        resize(&mut dst.layers,len(&t.layers));
        for i in 0..len(&t.layers) {
            dst.layers[i].channel = t.layers[i].channel;
            resize(&mut dst.layers[i].mask,len(&t.layers[i].mask));
            for j in 0..len(&t.layers[i].mask) { dst.layers[i].mask[j] = t.layers[i].mask[j]; }
        }
    }

    // The sample with positive tile coordinates owns a shared edge and its corner.
    // The extra row and column are cached even when the owner is outside the view.
    fn ak_ground_seed(dst: &mut AkGroundSeed, s: &AkLandStudio, t: &AkTerrain, x: I32, z: I32, layers: Bool) -> Bool {
        if dst.valid && dst.x == x && dst.z == z { return true; }
        let domain: AkVec3 = AkVec3(cast<F32>(x),s.domain.y,cast<F32>(z));
        let field: AkLandMaps = ak_land_sample_graph(&s.nodes,t.cells,t.seed,domain,t);
        if field.height == 0 { return false; }
        // Retain grid samples only. Texture payloads belong to the authored tile.
        ak_ground_maps(&mut dst.data,t);
        ak_land_apply_output(&mut dst.data,s,&field,layers,true);
        dst.x = x; dst.z = z; dst.valid = true;
        ak_world_layout(&mut dst.points,&s.nodes,&field,domain,t.span,t.seed);
        dst.main_count = len(&dst.points);
        ak_cover_candidates(&mut dst.cover,&s.nodes,&field,domain,t.span,t.seed);
        resize(&mut dst.plants,0);
        for i in 0..len(&s.nodes) {
            let node: AkLandNode = s.nodes[i];
            if ak_site_extended(&s.nodes,i+1) { continue; }
            if (node.kind != 14 && node.kind != 53 && node.kind != 54) || !field.ready[i+1] { continue; }
            let seed: U32 = t.seed ^ wrapping_mul(cast<U32>(i+1),U32(0x9e3779b9));
            let count: USize = cast<USize>(ak_math_clamp(node.detail,0.0,4096.0));
            for j in 0..count {
                if len(&dst.plants) >= 4096 { break; }
                let salt: U32 = seed ^ wrapping_mul(cast<U32>(j+1),U32(0x85ebca6b));
                let u: F32 = ak_shader_hash(x,z,salt); let v: F32 = ak_shader_hash(z,x,salt ^ U32(71));
                let px: USize = cast<USize>(floor(u*cast<F32>(t.cells)+0.5));
                let pz: USize = cast<USize>(floor(v*cast<F32>(t.cells)+0.5));
                if ak_shader_hash(x,z,salt ^ U32(4081)) >= field.data[(i+1)*field.side*field.side+pz*field.side+px] { continue; }
                let mut pine: F32 = 0.0;
                if node.kind == 54 { pine = 1.0; }
                push(&mut dst.plants,AkVec3(t.span*(u-0.5),pine,t.span*(v-0.5)));
            }
        }
        return true;
    }

    fn ak_ground_take(value: &mut AkGroundSeed) -> AkGroundSeed { return move *value; }

    record AkGroundRequest repr(C) { x: I32; z: I32; index: USize; }
    fn ak_ground_sample(i: USize, pending: &Buffer<AkGroundRequest>, s: &AkLandStudio, t: &AkTerrain, layers: Bool) -> AkGroundSeed guarantees(ThreadSafe) {
        let mut sample: AkGroundSeed = zero<AkGroundSeed>();
        ak_ground_seed(&mut sample,s,t,pending[i].x,pending[i].z,layers);
        return move sample;
    }

    fn ak_ground_studio(s: &mut AkLandStudio, t: &AkTerrain, level: F32) -> Bool {
        ak_land_init(s);
        s.values[14] = cast<F32>(t.seed);
        s.domain.y = level;
        let mut layers: Bool = false;
        for i in 0..len(&t.nodes) {
            if t.nodes[i].kind == 13 { layers = true; }
            push(&mut s.nodes,t.nodes[i]);
        }
        return layers;
    }

    record AkGroundStrip repr(C) {
        ring: I32; tint: AkVec3; rows: Buffer<AkGroundRequest>; grids: Buffer<AkGroundSeed>;
    }

    // Only copy the channels that enter stitching. Extra layers generated
    // by the graph own their planes, unlike masks for authored materials.
    fn ak_ground_channels(dst: &mut AkTerrain, src: &AkTerrain, authored: USize) -> Unit {
        ak_ground_maps(dst,src);
        for i in authored..len(&src.layers) { dst.layers[i] = ak_land_layer_copy(&src.layers[i]); }
    }

    // One task owns the strip. Deliver samples first so a crossing during
    // baking can still use them without waiting for any pending mesh or mip.
    fn ak_ground_worker(t: AkTerrain, level: F32, requests: Buffer<AkGroundRequest>, strip: AkGroundStrip,
        output: Sender<AkGroundSeed>, pieces: Sender<AkGroundPiece>) -> Bool guarantees(ThreadSafe) {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        let layers: Bool = ak_ground_studio(&mut s,&t,level);
        let mut work: AkGroundStrip = move strip;
        for i in 0..len(&requests) {
            let item: AkGroundSeed = ak_ground_sample(i,&requests,&s,&t,layers);
            if !item.valid { return false; }
            let at: USize = requests[i].index;
            if work.grids[at].valid { ak_ground_channels(&mut work.grids[at].data,&item.data,len(&t.layers)); }
            if !send(&output,move item) { return false; }
        }
        let linear: Array<F32,256> = ak_texture_linear();
        for i in 0..len(&work.rows) {
            let r: AkGroundRequest = work.rows[i];
            let piece: AkGroundPiece = ak_ground_build(r.x,r.z,&work.grids,work.ring,&t,work.tint,&linear);
            if !send(&pieces,move piece) { return false; }
        }
        return true;
    }

    fn ak_ground_match(seed: &AkGroundSeed, x: I32, z: I32) -> Bool {
        return seed.valid && seed.x == x && seed.z == z;
    }

    fn ak_ground_ready(w: &AkGroundWindow, x: I32, z: I32) -> USize {
        for i in 0..len(&w.ready) { if ak_ground_match(&w.ready[i],x,z) { return i+1; } }
        return 0;
    }

    fn ak_ground_poll(w: &mut AkGroundWindow, width: USize) -> Unit {
        if len(&w.flight) == 0 { return; }
        let status: U32 = task_status(&w.flight[0].task);
        if len(&w.ready) == 0 { resize(&mut w.ready,2*width); }
        for k in 0..2*width {
            let mut item: AkGroundSeed = zero<AkGroundSeed>();
            if !try_receive(&w.flight[0].samples,&mut item) { break; }
            let at: USize = w.cursor;
            w.ready[at] = move item;
            w.cursor = (at+1)%len(&w.ready);
            w.prepared = saturating_add(w.prepared,U64(1));
        }
        for k in 0..5 {
            let mut piece: AkGroundPiece = zero<AkGroundPiece>();
            if !try_receive(&w.flight[0].pieces,&mut piece) { break; }
            w.baked = saturating_add(w.baked,U64(1));
            if w.ahead { push(&mut w.strip,move piece); }
        }
        if status >= 2 { w.flight = buffer<AkGroundFlight>(0); }
    }

    fn ak_ground_step(d: F32) -> I32 {
        if d > 0.21 { return 1; }
        if d < -0.21 { return -1; }
        return 0;
    }

    // A diagonal adds at most 2*width-1 samples and five visible tiles.
    // The queues hold that entire strip, including when a scene is paused.
    fn ak_ground_ahead(f: &mut AkGroundField, workers: &AkFrameWorkers, t: &AkTerrain, dx: I32, dz: I32,
        tint: AkVec3) -> Unit {
        if (dx == 0 && dz == 0) || len(&f.window.flight) != 0 || len(&workers.pool) == 0 || workers.serial { return; }
        let cx: I32 = f.x+dx; let cz: I32 = f.z+dz;
        if f.window.ahead && f.window.x == cx && f.window.z == cz { return; }
        let width: USize = cast<USize>(f.ring);
        let mut strip: AkGroundStrip = zero<AkGroundStrip>();
        strip.ring = f.ring; strip.tint = tint;
        resize(&mut strip.grids,width*width);
        // A visible tile reads only itself, the two positive neighbours and
        // their common corner. Never copy the forest, full halo or live handles.
        for i in 0..9 {
            let x: I32 = cx+cast<I32>(i%3)-1; let z: I32 = cz+cast<I32>(i/3)-1;
            if x >= f.x-1 && x <= f.x+1 && z >= f.z-1 && z <= f.z+1 { continue; }
            push(&mut strip.rows,AkGroundRequest(x,z,0));
            for j in 0..4 {
                strip.grids[ak_ground_index(x+cast<I32>(j%2),z+cast<I32>(j/2),f.ring)].valid = true;
            }
        }
        let mut rows: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        for i in 0..width*width {
            let x: I32 = cx+cast<I32>(i%width)+3-f.ring;
            let z: I32 = cz+cast<I32>(i/width)+3-f.ring;
            let at: USize = ak_ground_index(x,z,f.ring);
            if ak_ground_match(&f.seeds[at],x,z) {
                if strip.grids[at].valid { ak_ground_channels(&mut strip.grids[at].data,&f.seeds[at].data,len(&t.layers)); }
                continue;
            }
            let ready: USize = ak_ground_ready(&f.window,x,z);
            if ready != 0 {
                if strip.grids[at].valid { ak_ground_channels(&mut strip.grids[at].data,&f.window.ready[ready-1].data,len(&t.layers)); }
                continue;
            }
            push(&mut rows,AkGroundRequest(x,z,at));
        }
        resize(&mut f.window.strip,0);
        f.window.ahead = true; f.window.x = cx; f.window.z = cz; f.window.tint = tint;
        let base: AkTerrain = ak_terrain_copy(t);
        let output: Sender<AkGroundSeed> = channel<AkGroundSeed>(2*width-1);
        let input: Receiver<AkGroundSeed> = channel_receiver(&output);
        let pieces: Sender<AkGroundPiece> = channel<AkGroundPiece>(len(&strip.rows));
        let built: Receiver<AkGroundPiece> = channel_receiver(&pieces);
        let task: Task<Bool> = spawn(&workers.pool[0],ak_ground_worker,move base,f.level,move rows,move strip,move output,move pieces);
        push(&mut f.window.flight,AkGroundFlight(move input,move built,move task));
    }

    fn ak_ground_point(shape: AkGroundItem, p: AkVec3) -> AkWorldPosition {
        let scaled: AkVec3 = AkVec3(p.x*shape.scale.x,p.y*shape.scale.y,p.z*shape.scale.z);
        return ak_world_add_offset(shape.position,ak_geo_rotate(ak_transform_quat_from_euler(shape.rotation),scaled),1024.0);
    }

    fn ak_ground_assets(lib: &mut AkMeshLibrary, world: &AkWorld, t: &AkTerrain) -> Unit {
        lib.ground.assets = zero<Array<AkMeshBinding,193>>();
        lib.ground.stems = zero<Array<AkVec3,193>>();
        lib.ground.explicit = false;
        lib.ground.grass = len(&lib.materials);
        for j in 0..4 { lib.ground.blades[j] = 8; }
        for i in 0..len(&t.nodes) {
            if t.nodes[i].kind != 80 { continue; }
            let k: USize = cast<USize>(t.nodes[i].amount)-1;
            if k == 0 || lib.ground.blades[k] != 8 { continue; }
            let mut tuft: AkMesh = zero<AkMesh>(); tuft.bounds = ak_geo_empty_aabb();
            if k == 1 { ak_mesh_meadow(&mut tuft,15,0.24,0.31,0.055,117); }
            if k == 2 { ak_mesh_meadow(&mut tuft,8,0.19,0.06,0.026,7); }
            if k == 3 { ak_mesh_meadow(&mut tuft,6,0.31,0.22,0.082,431); }
            lib.ground.blades[k] = len(&lib.meshes); push(&mut lib.meshes,move tuft);
        }
        for j in 0..4 {
            let mut m: AkMeshMaterial = ak_mesh_material(AkVec3(0.19,0.43,0.05));
            if j == 1 { m.diffuse = AkVec3(0.41,0.52,0.16); }
            if j == 2 { m.diffuse = AkVec3(0.085,0.32,0.12); }
            if j == 3 { m.diffuse = AkVec3(0.61,0.39,0.13); }
            m.effect = 1; push(&mut lib.materials,m);
        }
        for i in 0..len(&t.nodes) {
            let n: AkLandNode = t.nodes[i]; let k: USize = n.kind;
            if k == 79 || k == 91 || k == 118 || k == 124 { lib.ground.explicit = true; }
            if k == 128 && n.b != 0 && n.detail > 0.0 && t.nodes[n.b-1].b == 0 {
                let b: AkMeshBinding = ak_cover_install(lib,cast<USize>(n.amount));
                lib.ground.assets[i+1] = b;
            }
            if k == 96 {
                let mesh: USize = cast<USize>(n.amount);
                let mut mat: USize = 0;
                if mesh == 9 && ak_forest_present(t) {
                    lib.pine_enabled = true; lib.animated = true;
                    lib.ground.stems[i+1] = AkVec3(0.13,ak_geo_max_scalar(0.1,lib.meshes[9].bounds.maximum.y),0.0);
                }
                if mesh >= 8 { mat = lib.ground.foliage+mesh-8; }
                lib.ground.assets[i+1] = AkMeshBinding(mesh,mat);
            }
            if k == 77 && n.amount > 0.0 && n.detail > 0.0 {
                let slot: USize = cast<USize>(n.amount)-1;
                if slot >= len(&lib.bindings) || slot >= len(&world.entities) || world.slots[slot].row == 0 ||
                    world.slots[slot].generation != cast<U32>(n.detail) || world.entities[slot].terrain.cells != 0 { continue; }
                let b: AkMeshBinding = lib.bindings[slot];
                if b.mesh > 0 && b.mesh < len(&lib.meshes) && len(&lib.meshes[b.mesh].rig.weights) == 0 { lib.ground.assets[i+1] = b; }
            }
            if k == 109 {
                let g: AkSpecies = ak_grove_species(&t.nodes,i+1);
                let binding: AkMeshBinding = ak_grove_install(lib,t,&g);
                lib.ground.assets[i+1] = binding;
                lib.ground.stems[i+1] = AkVec3(g.radius*g.collision,g.height,0.0);
            }
        }
    }

    fn ak_ground_sites(lib: &mut AkMeshLibrary, world: &AkWorld, row: USize, seed: USize, t: &AkTerrain) -> Unit {
        resize(&mut lib.ground.tiles[row].trunks,0);
        let motion: AkForestDynamics = ak_forest_dynamics(&t.nodes);
        lib.ground.tiles[row].motion = motion;
        resize(&mut lib.ground.tiles[row].responsive,0);
        // Both samplers append ground cover after the canopy. Keep its range
        // per tile: the same TreeGen mesh may also be used as a solid tree.
        if motion.enabled && !lib.ground.interactive {
            lib.ground.interactive = true;
            let mut stump: AkMeshMaterial = ak_mesh_material(AkVec3(0.31,0.158,0.057));
            stump.surface.roughness = 0.89;
            lib.ground.stump = AkMeshBinding(5,len(&lib.materials));
            push(&mut lib.materials,stump);
        }
        let mut tile: AkGroundTile = ak_ground_tile_take(&mut lib.ground.tiles[row]);
        ak_ground_site_items(&*lib,world,&mut tile,&lib.ground.seeds[seed].points,t,false);
        lib.ground.tiles[row] = move tile;
    }

    fn ak_ground_tile_take(tile: &mut AkGroundTile) -> AkGroundTile { return move *tile; }

    fn ak_ground_site_items(lib: &AkMeshLibrary, world: &AkWorld, tile: &mut AkGroundTile,
        points: &Buffer<AkGrovePoint>, t: &AkTerrain, physics_only: Bool) -> Unit {
        let shape: AkGroundItem = tile.shape;
        let motion: AkForestDynamics = tile.motion;
        let mut cover: USize = 0;
        for i in 0..len(points) {
            let pt: AkGrovePoint = (*points)[i];
            let mut size: AkVec3 = pt.scale;
            let mut b: AkMeshBinding = zero<AkMeshBinding>();
            let mut trunk: AkVec3 = zero<AkVec3>();
            let mut rot: AkVec3 = AkVec3(0.0,pt.angle+shape.rotation.y,0.0);
            let mut family: USize = 0;
            if pt.asset == 205 { b = AkMeshBinding(9,lib.ground.foliage+1); }
            else if pt.asset >= 201 {
                b = AkMeshBinding(lib.ground.blades[pt.asset-201],lib.ground.grass+pt.asset-201);
                if pt.asset == 202 { size.y = size.y*0.58; }
                if pt.asset == 203 { size.y = size.y*1.72; size.x = size.x*0.62; }
                if pt.asset == 204 { size.y = size.y*1.25; size.z = size.z*1.48; }
            } else if pt.asset != 0 && pt.asset <= len(&t.nodes) {
                let mut asset: USize = pt.asset;
                if t.nodes[asset-1].kind == 128 {
                    if cover == 0 { cover = len(&tile.objects)+1; }
                    let layer: AkLandNode = t.nodes[asset-1];
                    let custom: USize = t.nodes[layer.b-1].b;
                    if custom != 0 { asset = custom; }
                    else { family = cast<USize>(layer.amount); }
                } else if t.nodes[asset-1].kind == 126 { asset = t.nodes[asset-1].a; }
                if asset == 0 || asset > len(&t.nodes) { continue; }
                b = lib.ground.assets[asset]; trunk = lib.ground.stems[asset];
                let n: AkLandNode = t.nodes[asset-1];
                if n.kind == 77 && b.mesh > 0 && world.entities[cast<USize>(n.amount)-1].family.detail != 3 {
                    let tx: AkEulerTransform = world.entities[cast<USize>(n.amount)-1].transform.value;
                    size = AkVec3(size.x*tx.scale.x,size.y*tx.scale.y,size.z*tx.scale.z);
                    rot = ak_geo_add(rot,tx.rotation);
                }
            }
            if b.mesh == 0 || b.mesh >= len(&lib.meshes) { continue; }
            // Simulation-only tiles need trunks, heavy stones and the TreeGen
            // capsule bind pose. Skip grass transforms and transient draw data.
            let capsule: Bool = physics_only && cover == 0 && len(&lib.meshes[b.mesh].canopy.capsules) != 0;
            if physics_only && !capsule && trunk.x <= 0.0 && family != 4 { continue; }
            let bounds: AkAabb = lib.meshes[b.mesh].bounds;
            if !ak_geo_valid_aabb(bounds) { continue; }
            let hit: AkTerrainPoint = ak_terrain_sample(t,pt.p.x,pt.p.z);
            if !hit.hit { continue; }
            size = AkVec3(size.x*shape.scale.x,size.y*shape.scale.y,size.z*shape.scale.z);
            if pt.lot > 0.0 {
                let q: AkQuat = ak_transform_quat_from_euler(rot);
                let mut radius: F32 = 0.001;
                for j in 0..8 {
                    let mut corner: AkVec3 = bounds.minimum;
                    if j%2 != 0 { corner.x = bounds.maximum.x; }
                    if (j/2)%2 != 0 { corner.y = bounds.maximum.y; }
                    if j/4 != 0 { corner.z = bounds.maximum.z; }
                    let d: AkVec3 = ak_geo_rotate(q,AkVec3(corner.x*size.x,corner.y*size.y,corner.z*size.z));
                    radius = ak_geo_max_scalar(radius,sqrt(d.x*d.x+d.z*d.z));
                }
                let allowed: F32 = pt.lot*0.49*ak_geo_min_scalar(abs(shape.scale.x),abs(shape.scale.z));
                if radius > allowed { size = ak_geo_scale(size,allowed/radius); }
            }
            let mut pos: AkWorldPosition = ak_ground_point(shape,hit.p);
            if family != 0 {
                // Terrain normals transform by the inverse transpose. Leave tall plants
                // mostly upright while grass and stones follow the local surface.
                let mut follow: F32 = 0.32;
                if family == 2 || family == 4 { follow = 1.0; }
                let up: AkVec3 = AkVec3(0.0,1.0,0.0);
                let normal: AkVec3 = ak_geo_normalize(AkVec3(hit.n.x*shape.scale.y/shape.scale.x,hit.n.y,hit.n.z*shape.scale.y/shape.scale.z),up);
                let axis: AkVec3 = ak_geo_normalize(ak_geo_add(ak_geo_scale(normal,follow),ak_geo_scale(up,1.0-follow)),up);
                let tilt: AkQuat = ak_geo_quat_normalize(AkQuat(axis.z,0.0,-axis.x,1.0+axis.y));
                let yaw: AkQuat = ak_geo_axis_angle(up,pt.angle*0.01745329252);
                rot = ak_tree_euler(ak_geo_quat_multiply(ak_transform_quat_from_euler(shape.rotation),ak_geo_quat_multiply(tilt,yaw)));
                if family == 4 {
                    size.z = size.z*(0.94+0.18*sin(pt.angle*0.071));
                    size.y = size.y*(0.95+0.23*cos(pt.angle*0.042));
                    if abs(size.x) >= 1.35 { trunk = AkVec3(0.43,0.39,0.0); }
                }
            } else if trunk.y == 0.0 && lib.meshes[b.mesh].canopy.key == 0 {
                pos = ak_world_add_offset(pos,AkVec3(0.0,-ak_geo_min_scalar(bounds.minimum.y*size.y,bounds.maximum.y*size.y),0.0),1024.0);
            }
            if trunk.x > 0.0 {
                push(&mut tile.trunks,AkTrunkObstacle(pos,trunk.x*abs(size.x),trunk.y*abs(size.y)));
            }
            if motion.enabled {
                let mut type_: USize = 0;
                if pt.asset == 205 { type_ = 7; }
                else if pt.asset >= 201 { type_ = 2; }
                else if pt.asset != 0 && pt.asset <= len(&t.nodes) {
                    let node: AkLandNode = t.nodes[pt.asset-1];
                    if node.kind == 126 || node.kind == 109 { type_ = 7; }
                    if node.kind == 128 { type_ = cast<USize>(node.amount); }
                    if node.kind == 96 && b.mesh == 9 { type_ = 7; }
                }
                if type_ != 0 && type_ != 4 {
                    let mut obstacle: USize = 0;
                    if trunk.x > 0.0 { obstacle = len(&tile.trunks); }
                    let n: USize = len(&tile.objects);
                    push(&mut tile.responsive,AkGroundStem(n,type_,bits(pt.p.x),bits(pt.p.z),
                        cast<U32>(pt.asset),obstacle,trunk.x*abs(size.x)));
                }
            }
            if !physics_only || capsule { push(&mut tile.objects,AkGroundItem(b,pos,rot,size)); }
        }
        tile.cover_end = len(&tile.objects); tile.cover_begin = tile.cover_end;
        if cover != 0 { tile.cover_begin = cover-1; }
    }

    fn ak_ground_cover_points(seeds: &Buffer<AkGroundSeed>, ring: I32, seed: USize, t: &AkTerrain) -> Buffer<AkGrovePoint> {
        if len(&(*seeds)[seed].cover) == 0 { return buffer<AkGrovePoint>(0); }
        let x: I32 = (*seeds)[seed].x; let z: I32 = (*seeds)[seed].z;
        let mut grid: AkCoverGrid = ak_cover_grid(t.span);
        for i in 0..9 {
            let dx: I32 = cast<I32>(i%3)-1; let dz: I32 = cast<I32>(i/3)-1;
            let at: USize = ak_ground_index(x+dx,z+dz,ring);
            ak_cover_index(&mut grid,&t.nodes,&(*seeds)[at].points,cast<F32>(dx)*t.span,cast<F32>(dz)*t.span);
        }
        let src: &AkGroundSeed = &(*seeds)[seed];
        let mut points: Buffer<AkGrovePoint> = buffer<AkGrovePoint>(src.main_count);
        for i in 0..src.main_count { points[i] = src.points[i]; }
        ak_cover_place(&mut points,&src.cover,&t.nodes,&grid);
        return move points;
    }

    fn ak_ground_objects(lib: &mut AkMeshLibrary, world: &AkWorld, row: USize, seed: USize, t: &AkTerrain) -> Unit {
        let shape: AkGroundItem = lib.ground.tiles[row].shape;
        let x: I32 = lib.ground.tiles[row].x; let z: I32 = lib.ground.tiles[row].z;
        resize(&mut lib.ground.tiles[row].objects,0);
        ak_ground_sites(lib,world,row,seed,t);
        if !lib.ground.explicit && t.scatter != 0 && cast<USize>(t.scatter) <= len(&lib.bindings) && cast<USize>(t.scatter) <= len(&world.entities) {
            let slot: USize = cast<USize>(t.scatter)-1;
            let b: AkMeshBinding = lib.bindings[slot];
            if world.slots[slot].row != 0 && world.slots[slot].generation == t.scatter_generation && world.entities[slot].terrain.cells == 0 && b.mesh > 0 && b.mesh < len(&lib.meshes) &&
                len(&lib.meshes[b.mesh].rig.weights) == 0 && ak_geo_valid_aabb(lib.meshes[b.mesh].bounds) {
                let u: F32 = (ak_shader_hash(x,z,t.seed)-0.5)*t.span*0.8;
                let v: F32 = (ak_shader_hash(z,x,t.seed ^ U32(831))-0.5)*t.span*0.8;
                let hit: AkTerrainPoint = ak_terrain_sample(t,u,v);
                let tx: AkEulerTransform = world.entities[slot].transform.value;
                let mut pos: AkWorldPosition = ak_ground_point(shape,hit.p);
                pos = ak_world_add_offset(pos,AkVec3(0.0,-lib.meshes[b.mesh].bounds.minimum.y*tx.scale.y,0.0),1024.0);
                if hit.hit { push(&mut lib.ground.tiles[row].objects,AkGroundItem(b,pos,tx.rotation,tx.scale)); }
            }
        }
        if len(&lib.meshes) <= 9 { return; }
        for i in 0..len(&lib.ground.seeds[seed].plants) {
            let pt: AkVec3 = lib.ground.seeds[seed].plants[i];
            let hit: AkTerrainPoint = ak_terrain_sample(t,pt.x,pt.z);
            if !hit.hit { continue; }
            let k: USize = cast<USize>(pt.y);
            let angle: F32 = ak_shader_hash(x,z,t.seed ^ cast<U32>(i))*360.0;
            let size: F32 = 0.75+ak_shader_hash(z,x,t.seed ^ cast<U32>(i+32))*0.5;
            let b: AkMeshBinding = AkMeshBinding(8+k,lib.ground.foliage+k);
            push(&mut lib.ground.tiles[row].objects,AkGroundItem(b,ak_ground_point(shape,hit.p),AkVec3(0.0,angle,0.0),AkVec3(size,size,size)));
        }
    }

    fn ak_ground_height(seeds: &Buffer<AkGroundSeed>, ring: I32, left: I32, top: I32, x: I32, z: I32, i: I32, j: I32, n: I32) -> F32 {
        let mut a: I32 = x; let mut b: I32 = z;
        let mut u: I32 = i; let mut v: I32 = j;
        if u < 0 { if a > left { a = a-1; u = u+n; } else { u = 0; } }
        if v < 0 { if b > top { b = b-1; v = v+n; } else { v = 0; } }
        if u >= n { a = a+1; u = u-n; }
        if v >= n { b = b+1; v = v-n; }
        return seeds[ak_ground_index(a,b,ring)].data.heights[cast<USize>(u+v*(n+1))];
    }

    fn ak_ground_edges(mesh: &mut AkMesh, seeds: &Buffer<AkGroundSeed>, ring: I32, min_x: I32, min_z: I32,
        x: I32, z: I32, n: I32, span: F32, all_: Bool, left: Bool, top: Bool) -> Unit {
        for k in 0..cast<USize>(n)*4 {
            if !all_ && !(top && k <= cast<USize>(n)) && !(left && (k == 0 || k >= cast<USize>(n)*3)) { continue; }
            let side: I32 = cast<I32>(k)/n; let at: I32 = cast<I32>(k)%n;
            let mut u: I32 = at; let mut v: I32 = 0;
            if side == 1 { u = n; v = at; }
            if side == 2 { u = n-at; v = n; }
            if side == 3 { u = 0; v = n-at; }
            let dx: F32 = ak_ground_height(seeds,ring,min_x,min_z,x,z,u-1,v,n)-ak_ground_height(seeds,ring,min_x,min_z,x,z,u+1,v,n);
            let dz: F32 = ak_ground_height(seeds,ring,min_x,min_z,x,z,u,v-1,n)-ak_ground_height(seeds,ring,min_x,min_z,x,z,u,v+1,n);
            let normal: AkVec3 = ak_geo_normalize(AkVec3(dx,2.0*span/cast<F32>(n),dz),AkVec3(0.0,1.0,0.0));
            mesh.vertices[cast<USize>(u+v*(n+1))].normal = normal;
        }
    }

    fn ak_ground_normals(lib: &mut AkMeshLibrary, n: I32, span: F32, incoming: Array<Bool,9>, old_x: I32, old_z: I32) -> Unit {
        for j in 0..9 {
            let item: &AkGroundTile = &lib.ground.tiles[j];
            let x: I32 = item.x; let z: I32 = item.z; let mesh: USize = item.shape.binding.mesh;
            // Only the two negative borders use clamped neighbours. A retained
            // tile needs corrections where that clamp was added or removed.
            let left: Bool = (x == old_x-1) != (x == lib.ground.x-1);
            let top: Bool = (z == old_z-1) != (z == lib.ground.z-1);
            if !incoming[j] && !left && !top { continue; }
            ak_ground_edges(&mut lib.meshes[mesh],&lib.ground.seeds,lib.ground.ring,lib.ground.x-1,lib.ground.z-1,
                x,z,n,span,incoming[j],left,top);
        }
    }

    fn ak_ground_obstacles(lib: &AkMeshLibrary, world: &AkWorld, dst: &mut AkCharacterField,
        tile: &AkGroundTile, i: USize, live: Bool, offsets: &mut Buffer<USize>, extents: &mut Buffer<F32>) -> Unit {
        for j in 0..len(&tile.trunks) {
            if live && j < len(&world.foliage.grid.tiles[i].obstacles) && world.foliage.grid.tiles[i].obstacles[j] { continue; }
            push(&mut dst.trunks,tile.trunks[j]);
        }
        // Share the local-space capsules once per species across the active ring.
        let skip: USize = tile.cover_end-tile.cover_begin;
        for index in 0..len(&tile.objects)-skip {
            let mut j: USize = index;
            if j >= tile.cover_begin { j = j+skip; }
            if live && j < len(&world.foliage.grid.tiles[i].slots) && world.foliage.grid.tiles[i].slots[j] != 0 { continue; }
            let item: AkGroundItem = tile.objects[j];
            let idx: USize = item.binding.mesh;
            if idx >= len(&lib.meshes) { continue; }
            let caps: &Buffer<AkPlantCapsule> = &lib.meshes[idx].canopy.capsules;
            if len(caps) == 0 { continue; }
            if (*offsets)[idx] == 0 {
                (*offsets)[idx] = len(&dst.branches)+1;
                for k in 0..len(caps) {
                    let c: AkPlantCapsule = caps[k];
                    (*extents)[idx] = ak_geo_max_scalar((*extents)[idx],ak_geo_max_scalar(ak_geo_length(c.a),ak_geo_length(c.b))+c.radius);
                    push(&mut dst.branches,c);
                }
            }
            let s: AkVec3 = item.scale;
            let extent: F32 = (*extents)[idx]*ak_geo_max_scalar(abs(s.x),ak_geo_max_scalar(abs(s.y),abs(s.z)));
            push(&mut dst.plants,AkPlantObstacle(item.position,s,ak_transform_quat_from_euler(item.rotation),extent,(*offsets)[idx]-1,len(caps)));
        }
    }

    // Match the exact stitched triangles the player sees. Refresh once per
    // changed ring, outside the fixed-step loop. No collider per grass instance.
    fn ak_ground_support(lib: &AkMeshLibrary, world: &AkWorld, system: &mut AkCharacterSystem) -> Unit {
        let f: &AkGroundField = &lib.ground;
        let nav: Bool = f.streamed && ak_nav_tiled(world) && len(&world.nav_agents) != 0;
        if !f.active || f.owner == 0 || f.owner > len(&world.entities) || (!nav && len(&system.controllers) == 0) {
            if system.field.owner.index != 0 { system.field = zero<AkCharacterField>(); }
            return;
        }
        let id: AkEntityId = AkEntityId(cast<U32>(f.owner),world.slots[f.owner-1].generation);
        let dst: &mut AkCharacterField = &mut system.field;
        if dst.owner.index == id.index && dst.owner.generation == id.generation &&
            dst.generation == f.generation && dst.x == f.x && dst.z == f.z { return; }
        // Preserve remote physics patches across camera and streaming-only
        // changes. An edited graph, transform or water level changes the epoch.
        let mut saved: Buffer<AkCharacterPatch> = buffer<AkCharacterPatch>(0);
        if dst.owner.index == id.index && dst.owner.generation == id.generation && dst.surface_epoch == f.surface_epoch {
            for i in dst.visible..len(&dst.patches) {
                let item: AkCharacterPatch = ak_ground_patch_take(&mut dst.patches[i]);
                push(&mut saved,move item);
            }
        }
        dst.surface_epoch = f.surface_epoch;
        dst.owner = zero<AkEntityId>();
        let t: &AkTerrain = &world.entities[f.owner-1].terrain;
        let n: USize = t.cells;
        if n == 0 || (f.streamed && len(&f.tiles) < 9) { return; }
        resize(&mut dst.patches,0); dst.overflow = 0; dst.visible = 0;
        resize(&mut dst.trunks,0);
        resize(&mut dst.plants,0);
        resize(&mut dst.branches,0);
        let mut offsets: Buffer<USize> = buffer<USize>(len(&lib.meshes));
        let mut extents: Buffer<F32> = buffer<F32>(len(&lib.meshes));
        let row: USize = 3*n+1;
        if f.streamed {
            dst.height.cells = n*3; dst.height.span = t.span*3.0;
            resize(&mut dst.height.heights,row*row);
        } else { dst.height = zero<AkTerrain>(); }
        for i in 0..len(&f.tiles) {
            let tile: &AkGroundTile = &f.tiles[i];
            let live: Bool = world.foliage.active && i < len(&world.foliage.grid.tiles);
            if !tile.valid || tile.shape.binding.mesh >= len(&lib.meshes) { return; }
            ak_ground_obstacles(lib,world,dst,tile,i,live,&mut offsets,&mut extents);
            if tile.static_owner != 0 { continue; }
            if i >= 9 {
                let mut patch: AkCharacterPatch = zero<AkCharacterPatch>();
                patch.x = tile.x; patch.z = tile.z;
                ak_ground_maps(&mut patch.height,&tile.patch);
                push(&mut dst.patches,move patch);
                continue;
            }
            if tile.x < f.x-1 || tile.x > f.x+1 || tile.z < f.z-1 || tile.z > f.z+1 { return; }
            let src: &AkMesh = &lib.meshes[tile.shape.binding.mesh];
            if len(&src.vertices) < (n+1)*(n+1) { return; }
            let base: USize = n*(cast<USize>(tile.x-f.x+1)+row*cast<USize>(tile.z-f.z+1));
            for z in 0..n+1 {
                for x in 0..n+1 { dst.height.heights[base+z*row+x] = src.vertices[z*(n+1)+x].position.y; }
            }
        }
        dst.visible = len(&dst.patches);
        dst.base_trees = len(&dst.trunks); dst.base_plants = len(&dst.plants); dst.base_branches = len(&dst.branches);
        for i in 0..len(&saved) {
            let item: AkCharacterPatch = ak_ground_patch_take(&mut saved[i]);
            if ak_ground_visible(f,&*dst,item.x,item.z) { continue; }
            ak_ground_obstacles(lib,world,dst,&item.obstacles,0,false,&mut offsets,&mut extents);
            push(&mut dst.patches,move item);
        }
        dst.x = f.x; dst.z = f.z; dst.generation = f.generation; dst.owner = id;
    }

    fn ak_ground_patch_take(patch: &mut AkCharacterPatch) -> AkCharacterPatch { return move *patch; }

    // Support runs before region classification. Read each live centre once
    // so a teleport can wake a dormant agent on the very next fixed tick.
    record AkGroundWake repr(C) { fields: Array<AkSimCircle,32>; count: USize; unchanged: Bool; }

    fn ak_ground_wake(world: &AkWorld, physics: &AkPhysicsWorld) -> AkGroundWake {
        let mut wake: AkGroundWake = zero<AkGroundWake>();
        wake.unchanged = true;
        for i in 0..len(&world.regions) {
            let at: USize = cast<USize>(world.regions[i])-1;
            let e: &AkEntity = &world.entities[at];
            if (e.region.mode & U32(10)) != 2 || !ak_life_active(e) { continue; }
            let id: AkEntityId = AkEntityId(world.regions[i],world.slots[at].generation);
            let mut center: AkWorldPosition = ak_ecs_position(e);
            let slot: USize = ak_physics_body_slot(physics,id);
            if slot < len(&physics.bodies) && physics.bodies[slot].kind != 0 && ak_physics_enabled(physics.bodies[slot]) {
                center = physics.bodies[slot].position;
            }
            let r: F64 = cast<F64>(e.region.radius);
            let outer: F64 = r+cast<F64>(e.region.margin);
            let mut c: AkSimCircle = AkSimCircle(id,center,r*r,outer*outer,0);
            for j in 0..len(&world.simulation.circles) {
                let previous: AkSimCircle = world.simulation.circles[j];
                if previous.id.index != id.index || previous.id.generation != id.generation { continue; }
                c.previous = U32(1) << cast<U32>(j);
                if previous.inner != c.inner || previous.outer != c.outer || !ak_sim_same_xz(previous.center,center) { wake.unchanged = false; }
                break;
            }
            if c.previous == 0 { wake.unchanged = false; }
            wake.fields[wake.count] = c; wake.count = wake.count+1;
            if wake.count == 32 { break; }
        }
        if wake.count != len(&world.simulation.circles) { wake.unchanged = false; }
        return wake;
    }

    fn ak_ground_near(wake: &AkGroundWake, pos: AkWorldPosition, mask: U32, controller: Bool) -> Bool {
        if wake.count == 0 { return true; }
        for i in 0..wake.count {
            let c: AkSimCircle = wake.fields[i];
            let dx: F64 = ak_world_cell_difference(pos.cell.x,c.center.cell.x)*1024.0+(pos.x-c.center.x);
            let dz: F64 = ak_world_cell_difference(pos.cell.z,c.center.cell.z)*1024.0+(pos.z-c.center.z);
            let mut limit: F64 = c.inner;
            if controller || (mask & c.previous) != 0 { limit = c.outer; }
            if dx*dx+dz*dz <= limit { return true; }
        }
        return false;
    }

    fn ak_ground_agent(world: &AkWorld, id: AkEntityId, pos: AkWorldPosition, wake: &AkGroundWake) -> Bool {
        if wake.count == 0 { return true; }
        let at: USize = cast<USize>(id.index)-1;
        let e: &AkEntity = &world.entities[at];
        if ((e.region.mode & U32(6)) != 0 && (e.region.mode & U32(8)) == 0) ||
            (e.components & U32(4)) != 0 || e.widget.kind != 0 || e.script.kind == 3 { return true; }
        let sim: &AkSimRegions = &world.simulation;
        let mut mask: U32 = 0;
        if at < len(&sim.slots) && sim.slots[at] != 0 {
            let m: AkSimMember = sim.members[sim.slots[at]-1];
            if m.id.generation == id.generation && m.stamp == sim.stamp && !m.pinned {
                mask = m.mask;
                if wake.unchanged && m.cached && ak_sim_same_xz(m.position,pos) { return mask != 0; }
            }
        }
        return ak_ground_near(wake,pos,mask,false);
    }

    fn ak_ground_visible(f: &AkGroundField, dst: &AkCharacterField, x: I32, z: I32) -> Bool {
        if ak_ground_inside(f,x,z) { return true; }
        for i in 0..dst.visible { if dst.patches[i].x == x && dst.patches[i].z == z { return true; } }
        return false;
    }

    fn ak_ground_want(f: &AkGroundField, dst: &AkCharacterField, cells: &Array<AkGroundCenter,64>,
        count: USize, x: I32, z: I32) -> Bool {
        if ak_ground_visible(f,dst,x,z) { return false; }
        for i in 0..count { if cells[i].x == x && cells[i].z == z { return false; } }
        return true;
    }

    fn ak_ground_remote_support(lib: &AkMeshLibrary, world: &AkWorld, physics: &AkPhysicsWorld, system: &mut AkCharacterSystem) -> Unit {
        let f: &AkGroundField = &lib.ground;
        let t: &AkTerrain = &world.entities[f.owner-1].terrain;
        let dst: &mut AkCharacterField = &mut system.field;
        let limit: USize = ak_ground_limit(t.cells,false);
        let mut cells: Array<AkGroundCenter,64> = zero<Array<AkGroundCenter,64>>();
        let mut count: USize = 0;
        dst.overflow = 0;
        // Controller feet, agent feet and only then edge anticipation.
        // Tiled agents need the same heightfield even without a physics body.
        let mut agents: USize = 0;
        if ak_nav_tiled(world) { agents = len(&world.nav_agents); }
        if len(&world.regions) != 0 || agents != 0 {
            let wake: AkGroundWake = ak_ground_wake(world,physics);
            let controllers: USize = len(&system.controllers);
            // Keep a separate bounded list so every actor is tested once,
            // even if the primary slots are eventually filled by other feet.
            let mut ahead: Array<AkGroundCenter,64> = zero<Array<AkGroundCenter,64>>();
            let mut ahead_count: USize = 0;
            for i in 0..controllers+agents {
                let mut pos: AkWorldPosition = zero<AkWorldPosition>();
                if i < controllers {
                    let c: AkCharacterController = system.controllers[i];
                    if (c.flags & U32(1)) == 0 || c.body >= len(&physics.bodies) { continue; }
                    let body: AkPhysicsBody = physics.bodies[c.body];
                    if !ak_physics_enabled(body) || (body.dormant && !ak_ground_near(&wake,body.position,0,true)) { continue; }
                    pos = body.position;
                } else {
                    let key: U32 = world.nav_agents[i-controllers];
                    let at: USize = cast<USize>(key)-1;
                    let e: &AkEntity = &world.entities[at];
                    if e.agent.mode == 0 || !ak_life_active(e) { continue; }
                    let id: AkEntityId = AkEntityId(key,world.slots[at].generation);
                    pos = ak_ecs_position(e);
                    let slot: USize = ak_physics_body_slot(physics,id);
                    if slot < len(&physics.bodies) && ak_physics_enabled(physics.bodies[slot]) {
                        if physics.bodies[slot].driven { continue; }
                        pos = physics.bodies[slot].position;
                    }
                    if !ak_ground_agent(world,id,pos,&wake) { continue; }
                }
                let d: AkVec3 = ak_ground_local(f,t.span,pos);
                let x: I32 = cast<I32>(floor(d.x+0.5)); let z: I32 = cast<I32>(floor(d.z+0.5));
                if ak_ground_want(f,&*dst,&cells,count,x,z) {
                    if count < limit { cells[count] = AkGroundCenter(x,z,0); count = count+1; }
                    else { dst.overflow = dst.overflow+1; }
                }
                let dx: I32 = ak_ground_step(d.x-cast<F32>(x)); let dz: I32 = ak_ground_step(d.z-cast<F32>(z));
                if dx == 0 && dz == 0 { continue; }
                for j in 1..4 {
                    if (j%2 == 1 && dx == 0) || (j/2 == 1 && dz == 0) { continue; }
                    let a: I32 = x+cast<I32>(j%2)*dx; let b: I32 = z+cast<I32>(j/2)*dz;
                    if !ak_ground_want(f,&*dst,&ahead,ahead_count,a,b) { continue; }
                    if ahead_count >= limit { dst.overflow = dst.overflow+1; continue; }
                    ahead[ahead_count] = AkGroundCenter(a,b,0); ahead_count = ahead_count+1;
                }
            }
            for i in 0..ahead_count {
                if !ak_ground_want(f,&*dst,&cells,count,ahead[i].x,ahead[i].z) { continue; }
                if count >= limit { dst.overflow = dst.overflow+1; continue; }
                cells[count] = ahead[i]; count = count+1;
            }
        }
        let mut same: Bool = dst.visible+count == len(&dst.patches);
        if same {
            for i in 0..count {
                let p: &AkCharacterPatch = &dst.patches[dst.visible+i];
                if p.x != cells[i].x || p.z != cells[i].z { same = false; break; }
            }
        }
        if same { return; }
        let mut pending: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        let mut cache: Buffer<AkCharacterPatch> = buffer<AkCharacterPatch>(count);
        let mut previous: Array<USize,64> = zero<Array<USize,64>>();
        for i in 0..count {
            let x: I32 = cells[i].x; let z: I32 = cells[i].z;
            for k in dst.visible..len(&dst.patches) {
                if dst.patches[k].x == x && dst.patches[k].z == z { previous[i] = k+1; break; }
            }
            if previous[i] == 0 { push(&mut pending,AkGroundRequest(x,z,i)); }
        }
        if len(&pending) != 0 {
            let mut s: AkLandStudio = zero<AkLandStudio>();
            let layers: Bool = ak_ground_studio(&mut s,t,f.level);
            let mut ring: Buffer<AkGroundSeed> = buffer<AkGroundSeed>(9);
            let mut begin: USize = 0;
            while begin < len(&pending) {
                let mut end: USize = begin+4;
                if end > len(&pending) { end = len(&pending); }
                let mut grids: Buffer<AkGroundSeed> = buffer<AkGroundSeed>(0);
                let mut links: Buffer<AkGroundLinks> = buffer<AkGroundLinks>(0);
                if !ak_ground_collect(lib,&s,t,layers,&pending,begin,end,f.ring == 5,&mut grids,&mut links) {
                    dst.overflow = dst.overflow+len(&pending); return;
                }
                for k in begin..end {
                    let r: AkGroundRequest = pending[k];
                    ak_ground_link(&mut grids,&mut ring,links[k-begin],true);
                    let at: USize = ak_ground_index(r.x,r.z,3);
                    let tile: AkTerrain = ak_ground_patch(r.x,r.z,&ring,3,t);
                    let patch: &mut AkCharacterPatch = &mut cache[r.index];
                    patch.x = r.x; patch.z = r.z;
                    let pos: AkWorldPosition = ak_ground_remote_position(f,t.span,r.x,r.z);
                    patch.obstacles.shape = AkGroundItem(zero<AkMeshBinding>(),pos,f.rotation,f.scale);
                    if len(&ring[at].cover) == 0 {
                        ak_ground_site_items(lib,world,&mut patch.obstacles,&ring[at].points,&tile,true);
                    } else {
                        let points: Buffer<AkGrovePoint> = ak_ground_cover_points(&ring,3,at,&tile);
                        ak_ground_site_items(lib,world,&mut patch.obstacles,&points,&tile,true);
                    }
                    patch.height.cells = t.cells; patch.height.span = t.span; patch.height.heights = move tile.heights;
                    ak_ground_link(&mut grids,&mut ring,links[k-begin],false);
                }
                begin = end;
            }
        }
        dst.sampled = saturating_add(dst.sampled,cast<U64>(len(&pending)));
        for i in 0..count {
            if previous[i] != 0 { cache[i] = ak_ground_patch_take(&mut dst.patches[previous[i]-1]); }
        }
        resize(&mut dst.patches,dst.visible);
        resize(&mut dst.trunks,dst.base_trees); resize(&mut dst.plants,dst.base_plants); resize(&mut dst.branches,dst.base_branches);
        let mut offsets: Buffer<USize> = buffer<USize>(len(&lib.meshes));
        let mut extents: Buffer<F32> = buffer<F32>(len(&lib.meshes));
        for i in 0..count {
            ak_ground_obstacles(lib,world,dst,&cache[i].obstacles,0,false,&mut offsets,&mut extents);
            let patch: AkCharacterPatch = ak_ground_patch_take(&mut cache[i]);
            push(&mut dst.patches,move patch);
        }
    }

    fn ak_ground_support_scene(lib: &AkMeshLibrary, scene: &mut AkScene) -> Unit {
        ak_ground_support(lib,&scene.world,&mut scene.characters);
        if !lib.ground.streamed || scene.characters.field.owner.index == 0 { return; }
        if len(&scene.world.regions) == 0 && !(ak_nav_tiled(&scene.world) && len(&scene.world.nav_agents) != 0) &&
            len(&scene.characters.field.patches) == scene.characters.field.visible { return; }
        ak_ground_remote_support(lib,&scene.world,&scene.physics,&mut scene.characters);
    }

    // Finite maps keep their original geometry, edit precision, paint and pick IDs.
    // Append only the trees, using one temporary site buffer for all resident tiles.
    fn ak_ground_woods(lib: &mut AkMeshLibrary, world: &AkWorld) -> Unit {
        let scratch: USize = len(&lib.ground.seeds);
        let assets: Array<AkMeshBinding,193> = lib.ground.assets;
        let stems: Array<AkVec3,193> = lib.ground.stems;
        let mut row: USize = 0;
        if lib.ground.streamed { row = 9; }
        for i in 0..len(&world.entities) {
            if world.slots[i].row == 0 || i >= len(&lib.bindings) || lib.bindings[i].mesh == 0 { continue; }
            let e: &AkEntity = &world.entities[i];
            let t: &AkTerrain = &e.terrain;
            if t.cells == 0 || t.streaming || !ak_forest_present(t) { continue; }
            let tx: AkEulerTransform = e.transform.value;
            let domain: AkVec3 = AkVec3(0.0,ak_land_sealevel(e,world.weather.level),0.0);
            // Forest density is a placement mask. Root elevation still uses
            // the native grid in ak_ground_sites, even for a 4096 px source.
            let mut cells: USize = t.cells;
            if cells > 256 { cells = 256; }
            let field: AkLandMaps = ak_land_sample_graph(&t.nodes,cells,t.seed,domain,t);
            if field.side == 0 { continue; }
            if len(&lib.ground.seeds) == scratch { resize(&mut lib.ground.seeds,scratch+1); }
            resize(&mut lib.ground.seeds[scratch].points,0);
            ak_forest_layout(&mut lib.ground.seeds[scratch].points,&t.nodes,&field,domain,t.span,t.seed);
            ak_cover_static(&mut lib.ground.seeds[scratch].points,&t.nodes,&field,domain,t.span,t.seed);
            if row == len(&lib.ground.tiles) { resize(&mut lib.ground.tiles,row+1); }
            if lib.ground.tiles[row].static_owner != i+1 {
                ak_ground_assets(lib,world,t);
                resize(&mut lib.ground.tiles[row].local_assets,len(&t.nodes));
                resize(&mut lib.ground.tiles[row].local_stems,len(&t.nodes));
                for j in 0..len(&t.nodes) {
                    lib.ground.tiles[row].local_assets[j] = lib.ground.assets[j+1];
                    lib.ground.tiles[row].local_stems[j] = lib.ground.stems[j+1];
                }
            } else {
                // Placement changed. Keep procedural meshes and their baked atlases.
                for j in 0..len(&lib.ground.tiles[row].local_assets) {
                    lib.ground.assets[j+1] = lib.ground.tiles[row].local_assets[j];
                    lib.ground.stems[j+1] = lib.ground.tiles[row].local_stems[j];
                }
            }
            lib.ground.tiles[row].static_owner = i+1;
            lib.ground.tiles[row].valid = true;
            lib.ground.tiles[row].shape = AkGroundItem(lib.bindings[i],ak_ecs_position(e),tx.rotation,tx.scale);
            resize(&mut lib.ground.tiles[row].objects,0);
            ak_ground_sites(lib,world,row,scratch,t);
            ak_ground_rotations(&mut lib.ground.tiles[row]);
            row = row+1;
        }
        resize(&mut lib.ground.tiles,row);
        resize(&mut lib.ground.seeds,scratch);
        lib.ground.assets = assets;
        lib.ground.stems = stems;
    }

    fn ak_ground_patch(x: I32, z: I32, seeds: &Buffer<AkGroundSeed>, ring: I32, t: &AkTerrain) -> AkTerrain {
        let at: USize = ak_ground_index(x,z,ring);
        let mut tile: AkTerrain = zero<AkTerrain>();
        ak_ground_channels(&mut tile,&(*seeds)[at].data,len(&t.layers));
        tile.seed = t.seed; tile.scatter = t.scatter; tile.scatter_generation = t.scatter_generation;
        for i in 0..len(&t.nodes) { push(&mut tile.nodes,t.nodes[i]); }
        ak_land_stitch_channels(&mut tile,&(*seeds)[ak_ground_index(x+1,z,ring)].data,1,true);
        ak_land_stitch_channels(&mut tile,&(*seeds)[ak_ground_index(x,z+1,ring)].data,3,true);
        ak_land_stitch_channels(&mut tile,&(*seeds)[ak_ground_index(x+1,z+1,ring)].data,5,true);
        return move tile;
    }

    fn ak_ground_build(x: I32, z: I32, seeds: &Buffer<AkGroundSeed>, ring: I32, t: &AkTerrain,
        tint: AkVec3, linear: &Array<F32,256>) -> AkGroundPiece {
        let mut tile: AkTerrain = ak_ground_patch(x,z,seeds,ring,t);
        let mesh: AkMesh = ak_mesh_terrain(&tile);
        let maps: AkGroundImages = ak_mesh_land_channels(&tile,t,tint,linear);
        // Only the stitched surface and node metadata enter placement.
        tile.layers = buffer<AkLandLayer>(0); tile.paint = buffer<U32>(0);
        return AkGroundPiece(x,z,move tile,move mesh,move maps,buffer<AkGrovePoint>(0));
    }

    fn ak_ground_piece(i: USize, rows: &Buffer<AkGroundRequest>, seeds: &Buffer<AkGroundSeed>, ring: I32,
        t: &AkTerrain, tint: AkVec3, linear: &Array<F32,256>) -> AkGroundPiece guarantees(ThreadSafe) {
        let x: I32 = rows[i].x; let z: I32 = rows[i].z;
        let mut piece: AkGroundPiece = ak_ground_build(x,z,seeds,ring,t,tint,linear);
        piece.points = ak_ground_cover_points(seeds,ring,ak_ground_index(x,z,ring),&piece.data);
        return move piece;
    }

    fn ak_ground_piece_take(piece: &mut AkGroundPiece) -> AkGroundPiece { return move *piece; }

    // Compact sparse regions into short batches. Adjacent requests share sample
    // jobs but never borrow the camera ring or its in-flight prediction.
    record AkGroundLinks repr(C) { slots: Array<USize,9>; }

    fn ak_ground_find(rows: &Buffer<AkGroundRequest>, x: I32, z: I32) -> USize {
        for i in 0..len(rows) { if rows[i].x == x && rows[i].z == z { return i+1; } }
        return 0;
    }

    fn ak_ground_collect(lib: &AkMeshLibrary, s: &AkLandStudio, t: &AkTerrain, layers: Bool,
        rows: &Buffer<AkGroundRequest>, begin: USize, end: USize, full: Bool,
        grids: &mut Buffer<AkGroundSeed>, links: &mut Buffer<AkGroundLinks>) -> Bool {
        let mut pending: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        resize(links,end-begin);
        for k in begin..end {
            for j in 0..9 {
                let dx: I32 = cast<I32>(j%3)-1; let dz: I32 = cast<I32>(j/3)-1;
                if !full && (dx < 0 || dz < 0) { continue; }
                let x: I32 = rows[k].x+dx; let z: I32 = rows[k].z+dz;
                let mut slot: USize = ak_ground_find(&pending,x,z);
                if slot == 0 { push(&mut pending,AkGroundRequest(x,z,0)); slot = len(&pending); }
                (*links)[k-begin].slots[ak_ground_index(x,z,3)] = slot;
            }
        }
        let count: USize = len(&pending);
        let lanes: USize = 134217728/((len(&t.nodes)+3)*(t.cells+1)*(t.cells+1)*4);
        if count > 1 && lanes > 1 && len(&lib.workers.pool) != 0 && !lib.workers.serial {
            let grain: USize = (count+lanes-1)/lanes;
            *grids = parallel_map(&lib.workers.pool[0],0,count,grain,ak_ground_sample,&pending,s,t,layers);
        } else {
            for k in 0..count {
                let sample: AkGroundSeed = ak_ground_sample(k,&pending,s,t,layers);
                push(grids,move sample);
            }
        }
        for k in 0..count { if !grids[k].valid { return false; } }
        return true;
    }

    fn ak_ground_link(grids: &mut Buffer<AkGroundSeed>, ring: &mut Buffer<AkGroundSeed>, links: AkGroundLinks, take: Bool) -> Unit {
        for j in 0..9 {
            let slot: USize = links.slots[j];
            if slot == 0 { continue; }
            if take { (*ring)[j] = ak_ground_take(&mut (*grids)[slot-1]); }
            else { (*grids)[slot-1] = ak_ground_take(&mut (*ring)[j]); }
        }
    }

    fn ak_ground_local(f: &AkGroundField, span: F32, position: AkWorldPosition) -> AkVec3 {
        let q: AkQuat = ak_transform_quat_from_euler(f.rotation);
        let d: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),ak_world_relative(position,f.origin,1024.0));
        return AkVec3(ak_math_clamp(d.x/(span*f.scale.x),-8000000.0,8000000.0),0.0,
            ak_math_clamp(d.z/(span*f.scale.z),-8000000.0,8000000.0));
    }

    fn ak_ground_remote_position(f: &AkGroundField, span: F32, x: I32, z: I32) -> AkWorldPosition {
        let p: AkVec3 = AkVec3(cast<F32>(x)*span*f.scale.x,0.0,cast<F32>(z)*span*f.scale.z);
        return ak_world_add_offset(f.origin,ak_geo_rotate(ak_transform_quat_from_euler(f.rotation),p),1024.0);
    }

    fn ak_ground_inside(f: &AkGroundField, x: I32, z: I32) -> Bool {
        return x >= f.x-1 && x <= f.x+1 && z >= f.z-1 && z <= f.z+1;
    }

    fn ak_ground_limit(n: USize, render: Bool) -> USize {
        let samples: USize = (n+1)*(n+1);
        let mut limit: USize = 134217728/(1048576+samples*8);
        if render { limit = 201326592/(1048576+samples*200); }
        if limit < 1 { return 1; }
        if limit > 64 { return 64; }
        return limit;
    }

    fn ak_ground_publish(lib: &mut AkMeshLibrary, world: &AkWorld, piece: AkGroundPiece,
        j: USize, at: USize, remote: Bool) -> Unit {
        let x: I32 = piece.x; let z: I32 = piece.z;
        let tile: AkTerrain = move piece.data;
        let mesh: AkMesh = move piece.mesh;
        let mut b: AkMeshBinding = lib.ground.tiles[j].shape.binding;
        if !lib.ground.tiles[j].valid {
            b = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
            push(&mut lib.meshes,move mesh);
            let base: AkMeshMaterial = lib.materials[lib.bindings[lib.ground.owner-1].material];
            push(&mut lib.materials,base);
        } else { lib.meshes[b.mesh] = move mesh; }
        let old: USize = lib.ground.tiles[j].texture;
        let id: USize = ak_mesh_land_publish(lib,move piece.maps,old);
        ak_mesh_land_material(lib,b,id);
        let pos: AkWorldPosition = ak_ground_remote_position(&lib.ground,tile.span,x,z);
        lib.ground.tiles[j].texture = id; lib.ground.tiles[j].valid = true;
        lib.ground.tiles[j].x = x; lib.ground.tiles[j].z = z;
        lib.ground.tiles[j].shape = AkGroundItem(b,pos,lib.ground.rotation,lib.ground.scale);
        if len(&lib.ground.seeds[at].cover) != 0 { lib.ground.seeds[at].points = move piece.points; }
        ak_ground_objects(lib,world,j,at,&tile);
        ak_ground_rotations(&mut lib.ground.tiles[j]);
        // A shared positive edge is owned by the neighbour's negative edge.
        if remote {
            lib.ground.tiles[j].patch.cells = tile.cells; lib.ground.tiles[j].patch.span = tile.span;
            lib.ground.tiles[j].patch.heights = move tile.heights;
        } else { lib.ground.seeds[at].data.heights = move tile.heights; }
    }

    fn ak_ground_trim(f: &mut AkGroundField) -> Unit {
        let start: USize = len(&f.tiles)-f.extra;
        for i in start..len(&f.tiles) {
            if !f.tiles[i].valid { continue; }
            let slot: AkGroundSlot = AkGroundSlot(f.tiles[i].shape.binding,f.tiles[i].texture);
            push(&mut f.spare,slot);
        }
        resize(&mut f.tiles,start); f.extra = 0; f.clipped = 0;
        resize(&mut f.centers,0);
    }

    // Negative camera borders normally clamp their derivatives. When a remote
    // tile abuts the window it owns the full derivative across the shared edge.
    fn ak_ground_join(lib: &mut AkMeshLibrary, n: USize, span: F32) -> Unit {
        let mut dirty: Array<Bool,9> = zero<Array<Bool,9>>();
        for j in 0..9 {
            dirty[j] = lib.ground.tiles[j].x == lib.ground.x-1 || lib.ground.tiles[j].z == lib.ground.z-1;
        }
        let cx: I32 = lib.ground.x; let cz: I32 = lib.ground.z;
        ak_ground_normals(lib,cast<I32>(n),span,dirty,cx,cz);
        let start: USize = len(&lib.ground.tiles)-lib.ground.extra;
        for i in start..len(&lib.ground.tiles) {
            let item: &AkGroundTile = &lib.ground.tiles[i];
            let src: USize = item.shape.binding.mesh;
            for j in 0..9 {
                if !dirty[j] { continue; }
                let dx: I32 = lib.ground.tiles[j].x-item.x; let dz: I32 = lib.ground.tiles[j].z-item.z;
                if dx < -1 || dx > 1 || dz < -1 || dz > 1 || (dx == 0 && dz == 0) { continue; }
                let dst: USize = lib.ground.tiles[j].shape.binding.mesh;
                let mut count: USize = n+1;
                if dx != 0 && dz != 0 { count = 1; }
                for k in 0..count {
                    let mut a: USize = k; let mut b: USize = k; let mut u: USize = k; let mut v: USize = k;
                    if dx == 1 { a = n; u = 0; } else if dx == -1 { a = 0; u = n; }
                    if dz == 1 { b = n; v = 0; } else if dz == -1 { b = 0; v = n; }
                    let normal: AkVec3 = lib.meshes[src].vertices[a+b*(n+1)].normal;
                    lib.meshes[dst].vertices[u+v*(n+1)].normal = normal;
                }
            }
        }
    }

    fn ak_ground_extend(lib: &mut AkMeshLibrary, world: &AkWorld, t: &AkTerrain, tint: AkVec3,
        pending: &Buffer<AkGroundRequest>) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        let layers: Bool = ak_ground_studio(&mut s,t,lib.ground.level);
        let mut ring: Buffer<AkGroundSeed> = buffer<AkGroundSeed>(9);
        let scratch: USize = len(&lib.ground.seeds);
        // Nine disjoint halos are 81 grids. Bound their resident channels as
        // well as the per-worker scratch, especially on 256-cell terrains.
        let mut batch: USize = 67108864/(9*(t.cells+1)*(t.cells+1)*(8+4*len(&t.layers)));
        if batch < 1 { batch = 1; }
        if batch > 9 { batch = 9; }
        let mut begin: USize = 0;
        while begin < len(pending) {
            let mut end: USize = begin+batch;
            if end > len(pending) { end = len(pending); }
            let mut grids: Buffer<AkGroundSeed> = buffer<AkGroundSeed>(0);
            let mut links: Buffer<AkGroundLinks> = buffer<AkGroundLinks>(0);
            if !ak_ground_collect(&*lib,&s,t,layers,pending,begin,end,true,&mut grids,&mut links) { return false; }
            resize(&mut lib.ground.seeds,scratch+1);
            for k in begin..end {
                let r: AkGroundRequest = pending[k];
                ak_ground_link(&mut grids,&mut ring,links[k-begin],true);
                let mut piece: AkGroundPiece = ak_ground_piece(k,pending,&ring,3,t,tint,&lib.linear);
                ak_ground_edges(&mut piece.mesh,&ring,3,r.x-1,r.z-1,r.x,r.z,cast<I32>(t.cells),t.span,true,false,false);
                let at: USize = ak_ground_index(r.x,r.z,3);
                lib.ground.seeds[scratch] = ak_ground_take(&mut ring[at]);
                let count: USize = len(&lib.ground.spare);
                if count != 0 {
                    let slot: AkGroundSlot = lib.ground.spare[count-1];
                    resize(&mut lib.ground.spare,count-1);
                    lib.ground.tiles[r.index].shape.binding = slot.binding;
                    lib.ground.tiles[r.index].texture = slot.texture;
                    lib.ground.tiles[r.index].valid = true;
                }
                ak_ground_publish(lib,world,move piece,r.index,scratch,true);
                ring[at] = ak_ground_take(&mut lib.ground.seeds[scratch]);
                ak_ground_link(&mut grids,&mut ring,links[k-begin],false);
                lib.ground.remote_built = saturating_add(lib.ground.remote_built,U64(1));
            }
            resize(&mut lib.ground.seeds,scratch);
            begin = end;
        }
        return true;
    }

    fn ak_ground_areas(lib: &mut AkMeshLibrary, world: &AkWorld, primary: Bool) -> Bool {
        let e: &AkEntity = &world.entities[lib.ground.owner-1];
        let t: &AkTerrain = &e.terrain;
        let mut count: USize = 0;
        let mut radius: USize = 0;
        let mut changed: Bool = primary;
        for i in 0..len(&world.regions) {
            let src: &AkEntity = &world.entities[cast<USize>(world.regions[i])-1];
            if (src.region.mode & U32(9)) != 1 || !ak_life_active(src) { continue; }
            let d: AkVec3 = ak_ground_local(&lib.ground,t.span,ak_ecs_position(src));
            let x: I32 = cast<I32>(floor(d.x+0.5)); let z: I32 = cast<I32>(floor(d.z+0.5));
            let r: U32 = src.region.active;
            if cast<USize>(r) > radius { radius = cast<USize>(r); }
            let center: AkGroundCenter = AkGroundCenter(x,z,r);
            if count == len(&lib.ground.centers) { push(&mut lib.ground.centers,center); changed = true; }
            else {
                let old: AkGroundCenter = lib.ground.centers[count];
                if old.x != x || old.z != z || old.radius != r { lib.ground.centers[count] = center; changed = true; }
            }
            count = count+1;
        }
        if count != len(&lib.ground.centers) { resize(&mut lib.ground.centers,count); changed = true; }
        if !changed || (count == 0 && lib.ground.extra == 0) { return false; }

        // Fill one shell per source in stable priority order. A large outer
        // radius never displaces a higher priority centre or the primary 3x3.
        let limit: USize = ak_ground_limit(t.cells,true);
        let mut rows: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        lib.ground.clipped = 0;
        for level in 0..radius+1 {
            let side: USize = 2*level+1;
            for j in 0..count {
                let c: AkGroundCenter = lib.ground.centers[j];
                if cast<USize>(c.radius) < level { continue; }
                for k in 0..side*side {
                    if k/side != 0 && k/side != side-1 && k%side != 0 && k%side != side-1 { continue; }
                    let x: I32 = c.x+cast<I32>(k%side)-cast<I32>(level);
                    let z: I32 = c.z+cast<I32>(k/side)-cast<I32>(level);
                    if ak_ground_inside(&lib.ground,x,z) || ak_ground_find(&rows,x,z) != 0 { continue; }
                    if len(&rows) == limit { lib.ground.clipped = lib.ground.clipped+1; continue; }
                    push(&mut rows,AkGroundRequest(x,z,0));
                }
            }
        }
        let total: USize = len(&rows);
        let start: USize = len(&lib.ground.tiles)-lib.ground.extra;
        let mut same: Bool = total == lib.ground.extra;
        for i in 0..total {
            for j in start..len(&lib.ground.tiles) {
                if rows[i].x == lib.ground.tiles[j].x && rows[i].z == lib.ground.tiles[j].z { rows[i].index = j+1; break; }
            }
            if rows[i].index == 0 { same = false; }
        }
        if same {
            if primary && total != 0 { ak_ground_join(lib,t.cells,t.span); }
            return false;
        }
        let mut cache: Buffer<AkGroundTile> = buffer<AkGroundTile>(total);
        let mut incoming: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        for i in 0..total {
            let old: USize = rows[i].index;
            if old != 0 {
                cache[i] = ak_ground_tile_take(&mut lib.ground.tiles[old-1]);
                lib.ground.tiles[old-1].valid = false;
                lib.ground.remote_reused = saturating_add(lib.ground.remote_reused,U64(1));
            } else { push(&mut incoming,AkGroundRequest(rows[i].x,rows[i].z,start+i)); }
        }
        for j in start..len(&lib.ground.tiles) {
            if !lib.ground.tiles[j].valid { continue; }
            let slot: AkGroundSlot = AkGroundSlot(lib.ground.tiles[j].shape.binding,lib.ground.tiles[j].texture);
            push(&mut lib.ground.spare,slot);
        }
        resize(&mut lib.ground.tiles,start+total);
        for i in 0..total { lib.ground.tiles[start+i] = ak_ground_tile_take(&mut cache[i]); }
        lib.ground.extra = total;
        if len(&incoming) != 0 && !ak_ground_extend(lib,world,t,e.surface.color,&incoming) { ak_ground_trim(&mut lib.ground); }
        ak_ground_join(lib,t.cells,t.span);
        if !primary {
            lib.generation = wrapping_add(lib.generation,U64(1));
            lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
            lib.ground.generation = lib.generation;
        }
        return true;
    }

    // A static viewport still needs one frame to consume the finished cut.
    // Polling never blocks, takes ownership or starts a second worker.
    fn ak_ground_tiles_ready(lib: &AkMeshLibrary) -> Bool {
        if !lib.terrain_waiting { return false; }
        for i in 0..len(&lib.terrain_jobs) {
            let lane: &AkTileLane = &lib.terrain_jobs[i];
            if len(&lane.flight) != 0 && i < len(&lib.meshes) && lib.meshes[i].tiles.pending == lane.serial &&
                task_status(&lane.flight[0].task) >= 2 { return true; }
        }
        return false;
    }

    fn ak_ground_retessellate(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition) -> Bool {
        let mut changed: Bool = false;
        let policy: AkGpuPolicy = lib.policy;
        let size: USize = len(&lib.meshes);
        if len(&lib.terrain_jobs) > size { resize(&mut lib.terrain_jobs,size); }
        for i in 0..size {
            if len(&lib.meshes[i].tiles.nodes) == 0 {
                if i < len(&lib.terrain_jobs) && len(&lib.terrain_jobs[i].flight) != 0 {
                    lib.terrain_jobs[i].flight = buffer<AkTileFlight>(0);
                }
                continue;
            }
            if i >= len(&lib.terrain_jobs) { resize(&mut lib.terrain_jobs,size); }
            for slot in 0..len(&lib.bindings) {
                if lib.bindings[slot].mesh != i || slot >= len(&world.entities) || world.slots[slot].row == 0 { continue; }
                let e: &AkEntity = &world.entities[slot];
                if e.terrain.cells <= 256 { continue; }
                let tx: AkEulerTransform = e.transform.value;
                if abs(tx.scale.x) < 0.00001 || abs(tx.scale.y) < 0.00001 || abs(tx.scale.z) < 0.00001 { continue; }
                let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
                let d: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),ak_world_relative(eye,ak_ecs_position(e),1024.0));
                let local: AkVec3 = AkVec3(d.x/tx.scale.x,d.y/tx.scale.y,d.z/tx.scale.z);
                if e.terrain.cells >= 1024 && len(&lib.workers.pool) == 0 && !lib.workers.serial {
                    ak_frame_workers(&mut lib.workers,128,64);
                }
                if ak_tile_stream(&mut lib.meshes[i],&e.terrain,local,tx.scale,policy,&lib.workers,&mut lib.terrain_jobs[i]) { changed = true; }
                if len(&lib.terrain_jobs[i].flight) != 0 { lib.terrain_waiting = true; }
                break;
            }
        }
        if changed {
            // RT, shadows and probes still see the revised geometry. Material and
            // texture generation is unchanged by camera-dependent tessellation.
            lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
            lib.terrain_epoch = wrapping_add(lib.terrain_epoch,U64(1));
        }
        return changed;
    }

    fn ak_ground_update(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition, enabled: Bool,
        pivot: AkWorldPosition, orbit: Bool) -> Bool {
        lib.terrain_waiting = false;
        let retiled: Bool = enabled && ak_ground_retessellate(lib,world,eye);
        let changed: Bool = ak_ground_primary(lib,world,eye,enabled,pivot,orbit) || retiled;
        if !lib.ground.active || !lib.ground.streamed || (len(&world.regions) == 0 && len(&lib.ground.centers) == 0) { return changed; }
        return ak_ground_areas(lib,world,changed) || changed;
    }

    fn ak_ground_tick(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition, enabled: Bool) -> Bool {
        return ak_ground_update(lib,world,eye,enabled,eye,false);
    }

    fn ak_ground_primary(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition, enabled: Bool,
        pivot: AkWorldPosition, orbit: Bool) -> Bool {
        let running: Bool = lib.ground.active;
        if !enabled { lib.ground.active = false; return running; }
        let mut owner: USize = lib.ground.owner;
        if lib.ground.checked && owner == 0 && lib.ground.generation == lib.generation { return false; }
        if owner == 0 || lib.ground.generation != lib.generation {
            owner = 0;
            for i in 0..len(&world.entities) {
                if world.slots[i].row == 0 || i >= len(&lib.bindings) { continue; }
                if world.entities[i].terrain.streaming { owner = i+1; break; }
                if owner == 0 && lib.bindings[i].mesh != 0 && ak_forest_present(&world.entities[i].terrain) { owner = i+1; }
            }
        }
        if owner == 0 {
            lib.ground.checked = true; lib.ground.owner = 0; lib.ground.generation = lib.generation;
        }
        if owner == 0 || owner > len(&world.entities) || owner > len(&lib.bindings) { lib.ground.active = false; return running; }
        let entity: &AkEntity = &world.entities[owner-1];
        let t: &AkTerrain = &entity.terrain;
        let tx: AkEulerTransform = entity.transform.value;
        if t.cells == 0 || len(&t.nodes) == 0 || abs(tx.scale.x) < 0.00001 || abs(tx.scale.z) < 0.00001 {
            lib.ground.active = false; return running;
        }
        let origin: AkWorldPosition = ak_ecs_position(entity);
        let delta: AkVec3 = ak_world_relative(eye,origin,1024.0);
        let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
        let inverse: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let mut d: AkVec3 = ak_geo_rotate(inverse,delta);
        // A framed terrain can put the orbit eye several tiles behind its subject.
        if orbit {
            let p: AkVec3 = ak_geo_rotate(inverse,ak_world_relative(pivot,origin,1024.0));
            if abs(d.x-p.x) > t.span*abs(tx.scale.x) || abs(d.z-p.z) > t.span*abs(tx.scale.z) { d = p; }
        }
        let mut cx: I32 = cast<I32>(floor(ak_math_clamp(d.x/(t.span*tx.scale.x),-8000000.0,8000000.0)+0.5));
        let mut cz: I32 = cast<I32>(floor(ak_math_clamp(d.z/(t.span*tx.scale.z),-8000000.0,8000000.0)+0.5));
        if !t.streaming { cx = 0; cz = 0; }
        let level: F32 = ak_land_sealevel(entity,world.weather.level);
        let reuse: Bool = lib.ground.owner == owner && lib.ground.generation == lib.generation;
        let mut placed: Bool = reuse && lib.ground.level == level &&
            ak_geo_length_squared(ak_world_relative(lib.ground.origin,origin,1024.0)) == 0.0 &&
            ak_geo_length_squared(ak_geo_subtract(lib.ground.rotation,tx.rotation)) == 0.0 &&
            ak_geo_length_squared(ak_geo_subtract(lib.ground.scale,tx.scale)) == 0.0;
        if placed {
            let mut first: USize = 0;
            if t.streaming { first = 9; }
            for j in first..len(&lib.ground.tiles) {
                let item: &AkGroundTile = &lib.ground.tiles[j];
                if item.static_owner == 0 { continue; }
                let e: &AkEntity = &world.entities[item.static_owner-1];
                if ak_geo_length_squared(ak_world_relative(ak_ecs_position(e),item.shape.position,1024.0)) != 0.0 ||
                    ak_geo_length_squared(ak_geo_subtract(e.transform.value.rotation,item.shape.rotation)) != 0.0 ||
                    ak_geo_length_squared(ak_geo_subtract(e.transform.value.scale,item.shape.scale)) != 0.0 { placed = false; break; }
            }
        }
        if placed && t.streaming { ak_ground_poll(&mut lib.ground.window,cast<USize>(lib.ground.ring)); }
        if placed && lib.ground.x == cx && lib.ground.z == cz {
            if t.streaming {
                let dx: I32 = ak_ground_step(d.x/(t.span*tx.scale.x)-cast<F32>(cx));
                let dz: I32 = ak_ground_step(d.z/(t.span*tx.scale.z)-cast<F32>(cz));
                ak_ground_ahead(&mut lib.ground,&lib.workers,t,dx,dz,entity.surface.color);
            }
            lib.ground.active = true; return !running;
        }
        lib.ground.active = false;
        if !reuse {
            lib.ground = zero<AkGroundField>();
            lib.ground.streamed = t.streaming;
            if t.streaming {
                // A 5x5 sample ring gives every visible tile a full crown halo.
                // Keep the 4x4 height-only ring for all older graphs.
                lib.ground.ring = 4;
                if ak_cover_active(&t.nodes) { lib.ground.ring = 5; }
                resize(&mut lib.ground.tiles,9);
                resize(&mut lib.ground.seeds,cast<USize>(lib.ground.ring*lib.ground.ring));
            }
            lib.ground.foliage = len(&lib.materials);
            for k in 0..2 {
                let mut m: AkMeshMaterial = lib.materials[0];
                m.effect = cast<U32>(k+1); m.diffuse = AkVec3(0.23,0.47,0.058);
                if k == 1 { m.diffuse = AkVec3(0.048,0.224,0.085); }
                push(&mut lib.materials,m);
            }
            ak_ground_woods(lib,world);
            if t.streaming { ak_ground_assets(lib,world,t); }
        } else if !placed {
            ak_ground_trim(&mut lib.ground);
            let mut first: USize = 0;
            if t.streaming { first = 9; }
            if len(&lib.ground.tiles) > first {
                ak_ground_woods(lib,world);
            }
        }
        if !t.streaming {
            let mut sites: USize = 0;
            for k in 0..len(&lib.ground.tiles) { sites = sites+len(&lib.ground.tiles[k].objects); }
            ak_frame_workers(&mut lib.workers,sites,64);
            lib.ground.origin = origin; lib.ground.rotation = tx.rotation; lib.ground.scale = tx.scale; lib.ground.level = level;
            lib.ground.active = true; lib.ground.owner = owner;
            lib.generation = wrapping_add(lib.generation,U64(1));
            lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
            lib.ground.generation = lib.generation;
            return true;
        }
        let mut s: AkLandStudio = zero<AkLandStudio>();
        let layers: Bool = ak_ground_studio(&mut s,t,level);
        if !placed {
            lib.ground.window = zero<AkGroundWindow>();
            lib.ground.surface_epoch = wrapping_add(lib.generation,U64(1));
        }
        let ring: I32 = lib.ground.ring;
        let width: USize = cast<USize>(ring);
        ak_frame_workers(&mut lib.workers,128,64);
        let mut pending: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        for i in 0..width*width {
            let x: I32 = cx+cast<I32>(i%width)+3-ring; let z: I32 = cz+cast<I32>(i/width)+3-ring;
            let j: USize = ak_ground_index(x,z,ring);
            if lib.ground.level != level { lib.ground.seeds[j].valid = false; }
            if ak_ground_match(&lib.ground.seeds[j],x,z) { continue; }
            let ready: USize = ak_ground_ready(&lib.ground.window,x,z);
            if ready != 0 {
                lib.ground.seeds[j] = ak_ground_take(&mut lib.ground.window.ready[ready-1]);
                lib.ground.window.reused = saturating_add(lib.ground.window.reused,U64(1));
                continue;
            }
            push(&mut pending,AkGroundRequest(x,z,j));
        }
        let count: USize = len(&pending);
        // Cap simultaneous graph scratch at ~128 MiB even on 16-lane hosts.
        // Publish samples in ring order before evaluating any cross-tile edges.
        let bytes: USize = (len(&t.nodes)+3)*(t.cells+1)*(t.cells+1)*4;
        let lanes: USize = 134217728/bytes;
        lib.ground.window.sampled = saturating_add(lib.ground.window.sampled,cast<U64>(count));
        if count > 1 && lanes > 1 && len(&lib.workers.pool) != 0 && !lib.workers.serial {
            lib.ground.window.parallel_ = saturating_add(lib.ground.window.parallel_,cast<U64>(count));
            let grain: USize = (count+lanes-1)/lanes;
            let mut seeds: Buffer<AkGroundSeed> = parallel_map(&lib.workers.pool[0],0,count,grain,ak_ground_sample,&pending,&s,t,layers);
            for k in 0..count {
                if !seeds[k].valid { return running; }
                lib.ground.seeds[pending[k].index] = ak_ground_take(&mut seeds[k]);
            }
        } else {
            for k in 0..count {
                let r: AkGroundRequest = pending[k];
                if !ak_ground_seed(&mut lib.ground.seeds[r.index],&s,t,r.x,r.z,layers) { return running; }
            }
        }
        lib.ground.origin = origin; lib.ground.rotation = tx.rotation; lib.ground.scale = tx.scale; lib.ground.owner = owner;
        let mut incoming: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
        let mut dirty: Array<Bool,9> = zero<Array<Bool,9>>();
        let hot: Bool = lib.ground.window.ahead && lib.ground.window.x == cx && lib.ground.window.z == cz &&
            ak_geo_length_squared(ak_geo_subtract(lib.ground.window.tint,entity.surface.color)) == 0.0;
        for i in 0..9 {
            let x: I32 = cx+cast<I32>(i%3)-1; let z: I32 = cz+cast<I32>(i/3)-1;
            let j: USize = ak_ground_index(x,z,3);
            if placed && lib.ground.tiles[j].valid && lib.ground.tiles[j].x == x && lib.ground.tiles[j].z == z { continue; }
            push(&mut incoming,AkGroundRequest(x,z,j));
            dirty[j] = true;
        }
        // Discard any late output from this prediction after the window moves.
        // Compact only misses into jobs, then publish the original order so
        // assigned handles and vegetation stay identical to the serial path.
        lib.ground.window.ahead = false;
        if !hot { resize(&mut lib.ground.window.strip,0); }
        let mut begin: USize = 0;
        while begin < len(&incoming) {
            let mut end: USize = begin+3;
            if end > len(&incoming) { end = len(&incoming); }
            let mut ready: Array<USize,3> = zero<Array<USize,3>>();
            let mut missing: Buffer<AkGroundRequest> = buffer<AkGroundRequest>(0);
            for k in begin..end {
                for j in 0..len(&lib.ground.window.strip) {
                    let item: &AkGroundPiece = &lib.ground.window.strip[j];
                    if item.x == incoming[k].x && item.z == incoming[k].z && len(&item.data.heights) != 0 {
                        ready[k-begin] = j+1; break;
                    }
                }
                if ready[k-begin] == 0 { push(&mut missing,incoming[k]); }
            }
            let mut pieces: Buffer<AkGroundPiece> = buffer<AkGroundPiece>(0);
            if len(&missing) > 1 && len(&lib.workers.pool) != 0 && !lib.workers.serial {
                pieces = parallel_map(&lib.workers.pool[0],0,len(&missing),1,ak_ground_piece,&missing,&lib.ground.seeds,ring,t,entity.surface.color,&lib.linear);
            } else {
                for k in 0..len(&missing) {
                    let piece: AkGroundPiece = ak_ground_piece(k,&missing,&lib.ground.seeds,ring,t,entity.surface.color,&lib.linear);
                    push(&mut pieces,move piece);
                }
            }
            let mut cursor: USize = 0;
            for k in begin..end {
                let x: I32 = incoming[k].x; let z: I32 = incoming[k].z;
                let j: USize = incoming[k].index;
                let at: USize = ak_ground_index(x,z,ring);
                let mut piece: AkGroundPiece = zero<AkGroundPiece>();
                if ready[k-begin] != 0 {
                    piece = ak_ground_piece_take(&mut lib.ground.window.strip[ready[k-begin]-1]);
                    piece.points = ak_ground_cover_points(&lib.ground.seeds,ring,at,&piece.data);
                    lib.ground.window.adopted = saturating_add(lib.ground.window.adopted,U64(1));
                } else {
                    piece = ak_ground_piece_take(&mut pieces[cursor]);
                    cursor = cursor+1;
                }
                ak_ground_publish(lib,world,move piece,j,at,false);
                lib.ground.window.rebuilt = saturating_add(lib.ground.window.rebuilt,U64(1));
            }
            begin = end;
        }
        lib.ground.level = level;
        resize(&mut lib.ground.window.strip,0);
        let old_x: I32 = lib.ground.x; let old_z: I32 = lib.ground.z;
        lib.ground.x = cx; lib.ground.z = cz; lib.ground.active = true;
        ak_ground_normals(lib,cast<I32>(t.cells),t.span,dirty,old_x,old_z);
        lib.generation = wrapping_add(lib.generation,U64(1));
        lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
        lib.ground.generation = lib.generation;
        return true;
    }
}
