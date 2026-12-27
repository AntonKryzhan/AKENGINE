module ak.editor.land_stream
import ak.editor.land
import ak.editor.cover_mesh

native {
    // The sample with positive tile coordinates owns a shared edge and its corner.
    // The extra row and column are cached even when the owner is outside the view.
    fn ak_ground_seed(dst: &mut AkGroundSeed, s: &AkLandStudio, t: &AkTerrain, x: I32, z: I32, layers: Bool) -> Bool {
        if dst.valid && dst.x == x && dst.z == z { return true; }
        let domain: AkVec3 = AkVec3(cast<F32>(x),s.domain.y,cast<F32>(z));
        let field: AkLandMaps = ak_land_sample_graph(&s.nodes,t.cells,t.seed,domain,t);
        if field.height == 0 { return false; }
        // Retain grid samples only. Texture payloads belong to the authored tile.
        dst.data.cells = t.cells; dst.data.span = t.span;
        resize(&mut dst.data.heights,len(&t.heights)); resize(&mut dst.data.paint,len(&t.paint));
        for i in 0..len(&t.heights) { dst.data.heights[i] = t.heights[i]; }
        for i in 0..len(&t.paint) { dst.data.paint[i] = t.paint[i]; }
        resize(&mut dst.data.layers,len(&t.layers));
        for i in 0..len(&t.layers) {
            dst.data.layers[i].channel = t.layers[i].channel;
            resize(&mut dst.data.layers[i].mask,len(&t.layers[i].mask));
            for j in 0..len(&t.layers[i].mask) { dst.data.layers[i].mask[j] = t.layers[i].mask[j]; }
        }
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
        let shape: AkGroundItem = lib.ground.tiles[row].shape;
        resize(&mut lib.ground.tiles[row].trunks,0);
        let motion: AkForestDynamics = ak_forest_dynamics(&t.nodes);
        lib.ground.tiles[row].motion = motion;
        resize(&mut lib.ground.tiles[row].responsive,0);
        if motion.enabled && !lib.ground.interactive {
            lib.ground.interactive = true;
            let mut stump: AkMeshMaterial = ak_mesh_material(AkVec3(0.31,0.158,0.057));
            stump.surface.roughness = 0.89;
            lib.ground.stump = AkMeshBinding(5,len(&lib.materials));
            push(&mut lib.materials,stump);
        }
        for i in 0..len(&lib.ground.seeds[seed].points) {
            let pt: AkGrovePoint = lib.ground.seeds[seed].points[i];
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
                push(&mut lib.ground.tiles[row].trunks,AkTrunkObstacle(pos,trunk.x*abs(size.x),trunk.y*abs(size.y)));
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
                    if trunk.x > 0.0 { obstacle = len(&lib.ground.tiles[row].trunks); }
                    let n: USize = len(&lib.ground.tiles[row].objects);
                    push(&mut lib.ground.tiles[row].responsive,AkGroundStem(n,type_,bits(pt.p.x),bits(pt.p.z),
                        cast<U32>(pt.asset),obstacle,trunk.x*abs(size.x)));
                }
            }
            push(&mut lib.ground.tiles[row].objects,AkGroundItem(b,pos,rot,size));
        }
    }

    fn ak_ground_cover(f: &mut AkGroundField, seed: USize, t: &AkTerrain) -> Unit {
        if len(&f.seeds[seed].cover) == 0 { return; }
        let x: I32 = f.seeds[seed].x; let z: I32 = f.seeds[seed].z;
        let mut grid: AkCoverGrid = ak_cover_grid(t.span);
        for i in 0..9 {
            let dx: I32 = cast<I32>(i%3)-1; let dz: I32 = cast<I32>(i/3)-1;
            let at: USize = ak_ground_index(x+dx,z+dz,f.ring);
            ak_cover_index(&mut grid,&t.nodes,&f.seeds[at].points,cast<F32>(dx)*t.span,cast<F32>(dz)*t.span);
        }
        let src: &mut AkGroundSeed = &mut f.seeds[seed];
        resize(&mut src.points,src.main_count);
        ak_cover_place(&mut src.points,&src.cover,&t.nodes,&grid);
    }

    fn ak_ground_objects(lib: &mut AkMeshLibrary, world: &AkWorld, row: USize, seed: USize, t: &AkTerrain) -> Unit {
        let shape: AkGroundItem = lib.ground.tiles[row].shape;
        let x: I32 = lib.ground.tiles[row].x; let z: I32 = lib.ground.tiles[row].z;
        resize(&mut lib.ground.tiles[row].objects,0);
        ak_ground_cover(&mut lib.ground,seed,t);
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

    fn ak_ground_height(f: &AkGroundField, x: I32, z: I32, i: I32, j: I32, n: I32) -> F32 {
        let mut a: I32 = x; let mut b: I32 = z;
        let mut u: I32 = i; let mut v: I32 = j;
        if u < 0 { if a > f.x-1 { a = a-1; u = u+n; } else { u = 0; } }
        if v < 0 { if b > f.z-1 { b = b-1; v = v+n; } else { v = 0; } }
        if u >= n { a = a+1; u = u-n; }
        if v >= n { b = b+1; v = v-n; }
        return f.seeds[ak_ground_index(a,b,f.ring)].data.heights[cast<USize>(u+v*(n+1))];
    }

    fn ak_ground_normals(lib: &mut AkMeshLibrary, n: I32, span: F32) -> Unit {
        for j in 0..9 {
            let item: &AkGroundTile = &lib.ground.tiles[j];
            let x: I32 = item.x; let z: I32 = item.z; let mesh: USize = item.shape.binding.mesh;
            for k in 0..cast<USize>(n)*4 {
                let side: I32 = cast<I32>(k)/n; let at: I32 = cast<I32>(k)%n;
                let mut u: I32 = at; let mut v: I32 = 0;
                if side == 1 { u = n; v = at; }
                if side == 2 { u = n-at; v = n; }
                if side == 3 { u = 0; v = n-at; }
                let dx: F32 = ak_ground_height(&lib.ground,x,z,u-1,v,n)-ak_ground_height(&lib.ground,x,z,u+1,v,n);
                let dz: F32 = ak_ground_height(&lib.ground,x,z,u,v-1,n)-ak_ground_height(&lib.ground,x,z,u,v+1,n);
                let normal: AkVec3 = ak_geo_normalize(AkVec3(dx,2.0*span/cast<F32>(n),dz),AkVec3(0.0,1.0,0.0));
                lib.meshes[mesh].vertices[cast<USize>(u+v*(n+1))].normal = normal;
            }
        }
    }

    // Match the exact stitched triangles the player sees. Refresh once per
    // changed ring, outside the fixed-step loop. No collider per grass instance.
    fn ak_ground_support(lib: &AkMeshLibrary, world: &AkWorld, system: &mut AkCharacterSystem) -> Unit {
        let f: &AkGroundField = &lib.ground;
        if !f.active || f.owner == 0 || f.owner > len(&world.entities) || len(&system.controllers) == 0 {
            if system.field.owner.index != 0 { system.field = zero<AkCharacterField>(); }
            return;
        }
        let id: AkEntityId = AkEntityId(cast<U32>(f.owner),world.slots[f.owner-1].generation);
        let dst: &mut AkCharacterField = &mut system.field;
        if dst.owner.index == id.index && dst.owner.generation == id.generation &&
            dst.generation == f.generation && dst.x == f.x && dst.z == f.z { return; }
        dst.owner = zero<AkEntityId>();
        let t: &AkTerrain = &world.entities[f.owner-1].terrain;
        let n: USize = t.cells;
        if n == 0 || (f.streamed && len(&f.tiles) < 9) { return; }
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
            for j in 0..len(&tile.trunks) {
                if live && j < len(&world.foliage.grid.tiles[i].obstacles) && world.foliage.grid.tiles[i].obstacles[j] { continue; }
                push(&mut dst.trunks,tile.trunks[j]);
            }
            if !tile.valid || tile.shape.binding.mesh >= len(&lib.meshes) { return; }
            if tile.static_owner == 0 && (tile.x < f.x-1 || tile.x > f.x+1 || tile.z < f.z-1 || tile.z > f.z+1) { return; }
            // Share the local-space capsules once per species across the active ring.
            for j in 0..len(&tile.objects) {
                if live && j < len(&world.foliage.grid.tiles[i].slots) && world.foliage.grid.tiles[i].slots[j] != 0 { continue; }
                let item: AkGroundItem = tile.objects[j];
                let idx: USize = item.binding.mesh;
                if idx >= len(&lib.meshes) { continue; }
                let caps: &Buffer<AkPlantCapsule> = &lib.meshes[idx].canopy.capsules;
                if len(caps) == 0 { continue; }
                if offsets[idx] == 0 {
                    offsets[idx] = len(&dst.branches)+1;
                    for k in 0..len(caps) {
                        let c: AkPlantCapsule = caps[k];
                        extents[idx] = ak_geo_max_scalar(extents[idx],ak_geo_max_scalar(ak_geo_length(c.a),ak_geo_length(c.b))+c.radius);
                        push(&mut dst.branches,c);
                    }
                }
                let s: AkVec3 = item.scale;
                let extent: F32 = extents[idx]*ak_geo_max_scalar(abs(s.x),ak_geo_max_scalar(abs(s.y),abs(s.z)));
                push(&mut dst.plants,AkPlantObstacle(item.position,s,ak_transform_quat_from_euler(item.rotation),extent,offsets[idx]-1,len(caps)));
            }
            if tile.static_owner != 0 { continue; }
            let src: &AkMesh = &lib.meshes[tile.shape.binding.mesh];
            if len(&src.vertices) < (n+1)*(n+1) { return; }
            let base: USize = n*(cast<USize>(tile.x-f.x+1)+row*cast<USize>(tile.z-f.z+1));
            for z in 0..n+1 {
                for x in 0..n+1 { dst.height.heights[base+z*row+x] = src.vertices[z*(n+1)+x].position.y; }
            }
        }
        dst.x = f.x; dst.z = f.z; dst.generation = f.generation; dst.owner = id;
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
            let field: AkLandMaps = ak_land_sample_graph(&t.nodes,t.cells,t.seed,domain,t);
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
            row = row+1;
        }
        resize(&mut lib.ground.tiles,row);
        resize(&mut lib.ground.seeds,scratch);
        lib.ground.assets = assets;
        lib.ground.stems = stems;
    }

    fn ak_ground_tick(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition, enabled: Bool) -> Bool {
        return ak_ground_update(lib,world,eye,enabled,eye,false);
    }

    fn ak_ground_update(lib: &mut AkMeshLibrary, world: &AkWorld, eye: AkWorldPosition, enabled: Bool,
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
                let e: &AkEntity = &world.entities[item.static_owner-1];
                if ak_geo_length_squared(ak_world_relative(ak_ecs_position(e),item.shape.position,1024.0)) != 0.0 ||
                    ak_geo_length_squared(ak_geo_subtract(e.transform.value.rotation,item.shape.rotation)) != 0.0 ||
                    ak_geo_length_squared(ak_geo_subtract(e.transform.value.scale,item.shape.scale)) != 0.0 { placed = false; break; }
            }
        }
        if placed && lib.ground.x == cx && lib.ground.z == cz {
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
            let mut first: USize = 0;
            if t.streaming { first = 9; }
            if len(&lib.ground.tiles) > first {
                ak_ground_woods(lib,world);
            }
        }
        if !t.streaming {
            lib.ground.origin = origin; lib.ground.rotation = tx.rotation; lib.ground.scale = tx.scale; lib.ground.level = level;
            lib.ground.active = true; lib.ground.owner = owner;
            lib.generation = wrapping_add(lib.generation,U64(1));
            lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
            lib.ground.generation = lib.generation;
            return true;
        }
        let mut s: AkLandStudio = zero<AkLandStudio>();
        ak_land_init(&mut s);
        s.values[14] = cast<F32>(t.seed);
        s.domain.y = level;
        let mut layers: Bool = false;
        for i in 0..len(&t.nodes) {
            if t.nodes[i].kind == 13 { layers = true; }
            push(&mut s.nodes,t.nodes[i]);
        }
        let ring: I32 = lib.ground.ring;
        let width: USize = cast<USize>(ring);
        for i in 0..width*width {
            let x: I32 = cx+cast<I32>(i%width)+3-ring; let z: I32 = cz+cast<I32>(i/width)+3-ring;
            let j: USize = ak_ground_index(x,z,ring);
            if lib.ground.level != level { lib.ground.seeds[j].valid = false; }
            if !ak_ground_seed(&mut lib.ground.seeds[j],&s,t,x,z,layers) { return running; }
        }
        for i in 0..9 {
            let x: I32 = cx+cast<I32>(i%3)-1; let z: I32 = cz+cast<I32>(i/3)-1;
            let j: USize = ak_ground_index(x,z,3);
            if placed && lib.ground.tiles[j].valid && lib.ground.tiles[j].x == x && lib.ground.tiles[j].z == z { continue; }
            let at: USize = ak_ground_index(x,z,ring);
            let mut tile: AkTerrain = ak_terrain_copy(t);
            {
                let data_: &AkTerrain = &lib.ground.seeds[at].data;
                for h in 0..len(&data_.heights) { tile.heights[h] = data_.heights[h]; }
                resize(&mut tile.paint,len(&data_.paint));
                for h in 0..len(&data_.paint) { tile.paint[h] = data_.paint[h]; }
                for h in 0..len(&data_.layers) {
                    if h >= len(&tile.layers) { push(&mut tile.layers,ak_land_layer_copy(&data_.layers[h])); continue; }
                    for m in 0..len(&data_.layers[h].mask) { tile.layers[h].mask[m] = data_.layers[h].mask[m]; }
                }
            }
            ak_land_stitch_channels(&mut tile,&lib.ground.seeds[ak_ground_index(x+1,z,ring)].data,1,true);
            ak_land_stitch_channels(&mut tile,&lib.ground.seeds[ak_ground_index(x,z+1,ring)].data,3,true);
            ak_land_stitch_channels(&mut tile,&lib.ground.seeds[ak_ground_index(x+1,z+1,ring)].data,5,true);
            let mesh: AkMesh = ak_mesh_terrain(&tile);
            let mut b: AkMeshBinding = lib.ground.tiles[j].shape.binding;
            if !lib.ground.tiles[j].valid {
                b = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
                push(&mut lib.meshes,move mesh);
                let base: AkMeshMaterial = lib.materials[lib.bindings[owner-1].material];
                push(&mut lib.materials,base);
            } else { lib.meshes[b.mesh] = move mesh; }
            let old: USize = lib.ground.tiles[j].texture;
            let id: USize = ak_mesh_land_bake(lib,&tile,entity.surface.color,old);
            ak_mesh_land_material(lib,b,id);
            let p: AkVec3 = AkVec3(cast<F32>(x)*t.span*tx.scale.x,0.0,cast<F32>(z)*t.span*tx.scale.z);
            let pos: AkWorldPosition = ak_world_add_offset(origin,ak_geo_rotate(q,p),1024.0);
            lib.ground.tiles[j].texture = id; lib.ground.tiles[j].valid = true;
            lib.ground.tiles[j].x = x; lib.ground.tiles[j].z = z;
            lib.ground.tiles[j].shape = AkGroundItem(b,pos,tx.rotation,tx.scale);
            ak_ground_objects(lib,world,j,at,&tile);
            // Keep the stitched positive edges for editor rays and placement. The
            // neighbouring tiles only read the unmodified negative edges.
            lib.ground.seeds[at].data.heights = move tile.heights;
        }
        lib.ground.origin = origin; lib.ground.rotation = tx.rotation; lib.ground.scale = tx.scale; lib.ground.level = level;
        lib.ground.x = cx; lib.ground.z = cz; lib.ground.active = true; lib.ground.owner = owner;
        ak_ground_normals(lib,cast<I32>(t.cells),t.span);
        lib.generation = wrapping_add(lib.generation,U64(1));
        lib.geometry_epoch = wrapping_add(lib.geometry_epoch,U64(1));
        lib.ground.generation = lib.generation;
        return true;
    }
}
