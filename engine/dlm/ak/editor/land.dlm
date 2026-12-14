module ak.editor.land
import ak.editor.land_graph

native {
    fn ak_land_selected(doc: &AkDocument) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        return doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].terrain.cells != 0;
    }

    fn ak_land_mesh(e: &mut AkEntity, point: AkWorldPosition, mesh: Utf8, scale: AkVec3, color: AkVec3) -> Unit {
        ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),scale));
        ak_edit_position(e,point);
        ak_ecs_set_mesh(e,AkEntityMesh(ak_text_copy(utf8_bytes(mesh)),ak_text_copy(utf8_bytes("builtin:default"))));
        e.surface = AkSurfaceEdit(true,color,0.84,0.0,zero<AkVec3>(),1.0,1.0,1.0);
    }

    fn ak_land_bounds(e: &mut AkEntity) -> Unit {
        let half: F32 = e.terrain.span*0.5;
        let mut low: F32 = 32768.0;
        let mut high: F32 = -32768.0;
        for i in 0..len(&e.terrain.heights) {
            low = ak_geo_min_scalar(low,e.terrain.heights[i]);
            high = ak_geo_max_scalar(high,e.terrain.heights[i]);
        }
        ak_ecs_set_bounds(e,AkVec3(-half,low-0.01,-half),AkVec3(half,high+0.01,half));
    }

    fn ak_land_create(doc: &mut AkDocument, point: AkWorldPosition, span: F32, cells: USize, gain: F32, seed: U32) -> Bool {
        let t: AkTerrain = ak_terrain_generate(cells,span,gain,seed);
        if t.cells == 0 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Terrain"),doc.next+1);
        let id: AkEntityId = ak_ecs_create(&mut next.scene.world,move name);
        if id.index == 0 { return false; }
        {
            let e: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(id.index)-1];
            ak_land_mesh(e,point,"builtin:plane",AkVec3(1.0,1.0,1.0),AkVec3(0.23,0.37,0.13));
            e.terrain = move t;
            ak_land_bounds(e);
        }
        next.selected = id;
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_sculpt(doc: &mut AkDocument, kind: U32, x: F32, z: F32, radius: F32, amount: F32) -> Bool {
        if !ak_land_selected(&*doc) { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_terrain_brush(&mut next.scene.world.entities[slot].terrain,kind,x,z,radius,amount) { return false; }
        ak_land_refit(&*doc,&mut next,slot);
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_refit(doc: &AkDocument, next: &mut AkEditState, slot: USize) -> Unit {
        ak_land_bounds(&mut next.scene.world.entities[slot]);
        let old: &AkWorld = &doc.live.scene.world;
        let ground: &AkEntity = &old.entities[slot];
        let tx: AkEulerTransform = ground.transform.value;
        let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
        let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
        let origin: AkWorldPosition = ak_ecs_position(ground);
        if abs(tx.scale.x) > 0.00001 && abs(tx.scale.y) > 0.00001 && abs(tx.scale.z) > 0.00001 {
            for j in 0..len(&old.order) {
                let idx: USize = cast<USize>(old.order[j])-1;
                let plant: &AkEntity = &old.entities[idx];
                if plant.family.detail == 0 || plant.family.parent.index != cast<U32>(slot+1) || (plant.components & U32(80)) != 16 { continue; }
                let mesh: U32 = ak_mesh_kind(slice(&plant.mesh.mesh,0,len(&plant.mesh.mesh)));
                if mesh != 8 && mesh != 9 { continue; }
                let pos: AkWorldPosition = ak_ecs_position(plant);
                let local: AkVec3 = ak_geo_rotate(inv,ak_world_relative(pos,origin,1024.0));
                let px: F32 = local.x/tx.scale.x;
                let pz: F32 = local.z/tx.scale.z;
                let before: AkTerrainPoint = ak_terrain_sample(&ground.terrain,px,pz);
                if !before.hit || abs(local.y-before.p.y*tx.scale.y) > 0.002 { continue; }
                let after: AkTerrainPoint = ak_terrain_sample(&next.scene.world.entities[slot].terrain,px,pz);
                if !after.hit || before.p.y == after.p.y { continue; }
                let delta: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,(after.p.y-before.p.y)*tx.scale.y,0.0));
                ak_edit_position(&mut next.scene.world.entities[idx],ak_world_add_offset(pos,delta,1024.0));
            }
        }

    }

    record AkPlantBand repr(C) { trees: Bool; count: USize; seed: U32; slope: F32; low: F32; high: F32; small: F32; large: F32; }

    fn ak_land_scatter(doc: &mut AkDocument, config: AkPlantBand) -> Bool {
        if !ak_land_selected(&*doc) || config.count == 0 || config.count > 4096 ||
            !(config.slope >= 0.0 && config.slope <= 90.0) || !(config.low <= config.high) ||
            !(config.small >= 0.01 && config.large >= config.small && config.large <= 100.0) { return false; }
        let terrain: USize = cast<USize>(doc.live.selected.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let maps: AkLandMaps = zero<AkLandMaps>();
        let stamps: Buffer<AkVec3> = buffer<AkVec3>(0);
        let e: &AkEntity = &doc.live.scene.world.entities[terrain];
        let placed: USize = ak_land_distribute(&mut next.scene.world,e,&e.terrain,doc.live.selected,doc.next+1,config,&maps,0,&stamps);
        if placed == 0 { return ak_edit_fail(doc,"No suitable terrain in elevation and slope range",utf8_bytes(""),0); }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_distribute(world: &mut AkWorld, e: &AkEntity, t: &AkTerrain, owner: AkEntityId, serial: U64, config: AkPlantBand,
        maps: &AkLandMaps, mask: USize, stamps: &Buffer<AkVec3>) -> USize {
        if config.count == 0 || config.count > 4096 { return 0; }
        let mut placed: USize = 0;
        {
            let tx: AkEulerTransform = e.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
            let origin: AkWorldPosition = ak_ecs_position(e);
            let limit: F32 = cos(config.slope*0.01745329252);
            let seed: U32 = config.seed;
            let dim: USize = cast<USize>(ceil(sqrt(cast<F32>(config.count)*1.8)));
            let step: F32 = t.span/cast<F32>(dim);
            let mut separation: F32 = 0.46*config.small;
            if config.trees { separation = 1.65*config.small; }
            let mut selected: Buffer<AkVec3> = buffer<AkVec3>(0);
            let mut first: Buffer<USize> = buffer<USize>(dim*dim);
            let mut links: Buffer<USize> = buffer<USize>(0);
            let width: F32 = ak_geo_max_scalar(separation,step);
            let mut name: Utf8 = "Grass";
            let mut mesh: Utf8 = "builtin:grass";
            if config.trees { name = "Pine"; mesh = "builtin:pine"; }
            for pass_ in 0..3 {
                for j in 0..dim*dim {
                    if placed >= config.count { break; }
                    let cell: USize = (j*(dim*2+1)+cast<USize>(seed))%(dim*dim);
                    let col: I32 = cast<I32>(cell%dim);
                    let row: I32 = cast<I32>(cell/dim);
                    let salt: U32 = seed ^ cast<U32>(pass_*271);
                    let mut x: F32 = (cast<F32>(col)+ak_shader_hash(col,row,salt))*step-t.span*0.5;
                    let mut z: F32 = (cast<F32>(row)+ak_shader_hash(row,col,salt ^ U32(71)))*step-t.span*0.5;
                    if len(stamps) > 0 {
                        let stamp: AkVec3 = stamps[(j+pass_)%len(stamps)];
                        let phi: F32 = ak_shader_hash(col,row,salt ^ U32(237))*6.28318530718;
                        let radius: F32 = stamp.y*sqrt(ak_shader_hash(row,col,salt ^ U32(33)));
                        x = stamp.x+cos(phi)*radius; z = stamp.z+sin(phi)*radius;
                    }
                    if mask != 0 {
                        if mask > 192 || !maps.ready[mask] || maps.side != t.cells+1 { return 0; }
                        let px: USize = cast<USize>(floor(ak_math_saturate(x/t.span+0.5)*cast<F32>(t.cells)+0.5));
                        let pz: USize = cast<USize>(floor(ak_math_saturate(z/t.span+0.5)*cast<F32>(t.cells)+0.5));
                        let w: F32 = maps.data[mask*maps.side*maps.side+pz*maps.side+px];
                        if ak_shader_hash(col,row,salt ^ U32(4081)) >= w { continue; }
                    }
                    let hit: AkTerrainPoint = ak_terrain_sample(t,x,z);
                    if !hit.hit || hit.p.y < config.low || hit.p.y > config.high { continue; }
                    let normal: AkVec3 = ak_geo_normalize(ak_geo_rotate(q,AkVec3(ak_math_safe_divide(hit.n.x,tx.scale.x,0.0,0.00001),
                        ak_math_safe_divide(hit.n.y,tx.scale.y,0.0,0.00001),ak_math_safe_divide(hit.n.z,tx.scale.z,0.0,0.00001))),zero<AkVec3>());
                    if normal.y < limit { continue; }
                    let p: AkVec3 = ak_geo_rotate(q,AkVec3(x*tx.scale.x,hit.p.y*tx.scale.y,z*tx.scale.z));
                    let mut clear: Bool = true;
                    let bx: USize = cast<USize>(ak_math_clamp(floor(p.x/width+cast<F32>(dim)*0.5),0.0,cast<F32>(dim-1)));
                    let bz: USize = cast<USize>(ak_math_clamp(floor(p.z/width+cast<F32>(dim)*0.5),0.0,cast<F32>(dim-1)));
                    for bin in 0..9 {
                        let ix: USize = bx+bin%3; let iz: USize = bz+bin/3;
                        if ix == 0 || ix > dim || iz == 0 || iz > dim { continue; }
                        let mut k: USize = first[(iz-1)*dim+(ix-1)];
                        while k > 0 {
                            let dx: F32 = p.x-selected[k-1].x;
                            let dz: F32 = p.z-selected[k-1].z;
                            if dx*dx+dz*dz < separation*separation { clear = false; break; }
                            k = links[k-1];
                        }
                        if !clear { break; }
                    }
                    if !clear { continue; }
                    push(&mut links,first[bz*dim+bx]);
                    push(&mut selected,p);
                    first[bz*dim+bx] = len(&selected);
                    let mut label: Buffer<U8> = ak_text_copy(utf8_bytes(name));
                    push(&mut label,U8(95));
                    ak_text_unsigned(&mut label,serial);
                    push(&mut label,U8(95));
                    ak_text_unsigned(&mut label,cast<U64>(placed+1));
                    let id: AkEntityId = ak_ecs_create(world,move label);
                    if id.index == 0 { return 0; }
                    let plant: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
                    let size: F32 = config.small+ak_shader_hash(col,row,salt ^ U32(781))*(config.large-config.small);
                    let angle: F32 = ak_shader_hash(row,col,salt ^ U32(841))*360.0;
                    let tone: F32 = 0.65+floor(ak_shader_hash(col,row,salt ^ U32(32))*4.0)*0.16;
                    let mut color: AkVec3 = AkVec3(0.23,0.47,0.058);
                    if config.trees { color = AkVec3(0.048,0.224,0.085); }
                    ak_land_mesh(plant,ak_world_add_offset(origin,p,1024.0),mesh,AkVec3(size,size,size),ak_geo_scale(color,tone));
                    let mut pose: AkEulerTransform = plant.transform.value;
                    pose.rotation.y = angle;
                    ak_ecs_set_transform(plant,pose);
                    plant.family.parent = owner;
                    plant.family.detail = 1;
                    if mask != 0 { plant.family.detail = 2; }
                    placed = placed+1;
                }
            }
        }
        return placed;
    }

    fn ak_land_preset(doc: &AkDocument, s: &mut AkLandStudio) -> Unit {
        ak_land_init(s);
        if !ak_land_selected(doc) { return; }
        let id: AkEntityId = doc.live.selected;
        if s.owner.index == id.index && s.owner.generation == id.generation && s.revision == doc.live.revision { return; }
        let t: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(id.index)-1].terrain;
        s.owner = id; s.revision = doc.live.revision;
        resize(&mut s.history,0); s.cursor = 0; s.focused = false;
        let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(id.index)-1];
        resize(&mut s.adjacent,0);
        s.domain = zero<AkVec3>();
        let mut anchored: Bool = false;
        let mut used: Array<Bool,9> = zero<Array<Bool,9>>();
        for row in 0..len(&doc.live.scene.world.order) {
            let j: USize = cast<USize>(doc.live.scene.world.order[row])-1;
            if j+1 == cast<USize>(id.index) { anchored = true; continue; }
            let other: &AkEntity = &doc.live.scene.world.entities[j];
            if other.terrain.cells == 0 { continue; }
            let d: AkVec3 = ak_land_offset(e,other);
            if d.y != 0.0 { continue; }
            if !anchored {
                let gx: F32 = floor(d.x/t.span+0.5); let gz: F32 = floor(d.z/t.span+0.5);
                if abs(gx) <= 4096.0 && abs(gz) <= 4096.0 && abs(d.x-gx*t.span) < 0.001 && abs(d.z-gz*t.span) < 0.001 {
                    s.domain = AkVec3(-gx,0.0,-gz); anchored = true;
                }
            }
            let seam: USize = ak_land_edge(e,other);
            if seam == 0 || used[seam] { continue; }
            used[seam] = true;
            let offset: AkVec3 = AkVec3(floor(d.x/t.span+0.5)*t.span,0.0,floor(d.z/t.span+0.5)*t.span);
            push(&mut s.adjacent,AkLandNeighbor(j,offset,zero<AkTerrain>()));
        }
        s.values[11] = t.span; s.values[12] = cast<F32>(t.cells); s.values[14] = cast<F32>(t.seed%16777216);
        s.wire = 0; s.pan_x = 0; s.pan_y = 0; s.zoom = 1.0; s.hover = zero<AkTerrainPoint>();
        if len(&t.nodes) == 0 { ak_land_default_graph(s); }
        else {
            resize(&mut s.nodes,len(&t.nodes));
            let mut selected: USize = 1;
            for i in 0..len(&t.nodes) {
                s.nodes[i] = t.nodes[i];
                if t.nodes[i].kind == 12 { selected = i+1; }
            }
            ak_land_select_node(s,selected);
        }
        ak_land_preview(s);
    }

    fn ak_land_band(s: &AkLandStudio, count: USize) -> AkPlantBand {
        return AkPlantBand(s.trees,count,cast<U32>(s.values[14]),s.values[6],s.values[7],s.values[8],s.values[9],s.values[10]);
    }

    fn ak_land_offset(a: &AkEntity, b: &AkEntity) -> AkVec3 {
        let t: AkEulerTransform = a.transform.value;
        let u: AkEulerTransform = b.transform.value;
        if a.terrain.cells == 0 || a.terrain.cells != b.terrain.cells || a.terrain.span != b.terrain.span ||
            abs(t.scale.x) < 0.00001 || abs(t.scale.z) < 0.00001 ||
            t.scale.x != u.scale.x || t.scale.y != u.scale.y || t.scale.z != u.scale.z ||
            t.rotation.x != u.rotation.x || t.rotation.y != u.rotation.y || t.rotation.z != u.rotation.z { return AkVec3(0.0,1.0,0.0); }
        let q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let d: AkVec3 = ak_geo_rotate(AkQuat(-q.x,-q.y,-q.z,q.w),ak_world_relative(ak_ecs_position(b),ak_ecs_position(a),1024.0));
        if abs(d.y) > 0.001 { return AkVec3(0.0,1.0,0.0); }
        return AkVec3(d.x/t.scale.x,0.0,d.z/t.scale.z);
    }

    fn ak_land_edge(a: &AkEntity, b: &AkEntity) -> USize {
        let d: AkVec3 = ak_land_offset(a,b);
        if d.y != 0.0 { return 0; }
        let dx: F32 = d.x;
        let dz: F32 = d.z;
        if abs(dz) < 0.001 && abs(abs(dx)-a.terrain.span) < 0.001 { if dx < 0.0 { return 1; } return 2; }
        if abs(dx) < 0.001 && abs(abs(dz)-a.terrain.span) < 0.001 { if dz < 0.0 { return 3; } return 4; }
        if abs(abs(dx)-a.terrain.span) < 0.001 && abs(abs(dz)-a.terrain.span) < 0.001 {
            if dz < 0.0 { if dx < 0.0 { return 5; } return 6; }
            if dx < 0.0 { return 7; } return 8;
        }
        return 0;
    }

    fn ak_land_stitch(t: &mut AkTerrain, src: &AkTerrain, edge: USize) -> Unit {
        let n: USize = src.cells;
        let side: USize = n+1;
        if len(&t.paint) == 0 && len(&src.paint) != 0 { resize(&mut t.paint,side*side); }
        for i in 0..side {
            let mut a: USize = i*side; let mut b: USize = i*side+n;
            if edge == 2 { a = i*side+n; b = i*side; }
            if edge == 3 { a = i; b = i+n*side; }
            if edge == 4 { a = i+n*side; b = i; }
            if edge >= 5 {
                a = 0;
                if edge == 6 || edge == 8 { a = n; }
                if edge >= 7 { a = a+n*side; }
                b = side*side-1-a;
            }
            t.heights[b] = src.heights[a];
            if len(&t.paint) != 0 {
                t.paint[b] = 0;
                if len(&src.paint) != 0 { t.paint[b] = src.paint[a]; }
            }
            if edge >= 5 { break; }
        }
    }

    fn ak_land_publish(doc: &mut AkDocument, tile: AkTerrain) -> Bool {
        if !ak_land_selected(&*doc) || tile.cells == 0 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        if tile.cells != doc.live.scene.world.entities[slot].terrain.cells || tile.span != doc.live.scene.world.entities[slot].terrain.span { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        next.scene.world.entities[slot].terrain = move tile;
        let mut changed: Buffer<USize> = buffer<USize>(1);
        changed[0] = slot;
        return ak_land_submit(doc,move next,&changed);
    }

    fn ak_land_finish_stroke(doc: &mut AkDocument, s: &AkLandStudio) -> Bool {
        if !ak_land_selected(&*doc) || s.revision != doc.live.revision || s.owner.index != doc.live.selected.index ||
            s.owner.generation != doc.live.selected.generation || !s.changed || s.stroke.cells == 0 { return false; }
        let slot: USize = cast<USize>(s.owner.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut changed: Buffer<USize> = buffer<USize>(1);
        changed[0] = slot;
        next.scene.world.entities[slot].terrain = ak_terrain_copy(&s.stroke);
        for i in 0..len(&s.adjacent) {
            let part: &AkLandNeighbor = &s.adjacent[i];
            if part.stroke.cells == 0 { continue; }
            if part.slot >= len(&doc.live.scene.world.entities) ||
                ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[part.slot]) == 0 { return false; }
            next.scene.world.entities[part.slot].terrain = ak_terrain_copy(&part.stroke);
            push(&mut changed,part.slot);
        }
        return ak_land_submit(doc,move next,&changed);
    }

    fn ak_land_submit(doc: &mut AkDocument, branch: AkEditState, changed: &Buffer<USize>) -> Bool {
        if len(changed) == 0 { return false; }
        let mut next: AkEditState = move branch;
        let touched: Buffer<Bool> = ak_land_seams(&*doc,&mut next,changed);
        return ak_land_refresh(doc,move next,&touched);
    }

    fn ak_land_seams(doc: &AkDocument, next: &mut AkEditState, changed: &Buffer<USize>) -> Buffer<Bool> {
        let mut touched: Buffer<Bool> = buffer<Bool>(len(&doc.live.scene.world.entities));
        // Make shared samples identical, including the diagonally opposite tile at a four-way corner.
        for k in 0..len(changed) {
            let slot: USize = changed[k];
            touched[slot] = true;
            let tile: AkTerrain = ak_terrain_copy(&next.scene.world.entities[slot].terrain);
            for i in 0..len(&doc.live.scene.world.order) {
                let j: USize = cast<USize>(doc.live.scene.world.order[i])-1;
                if j == slot || doc.live.scene.world.entities[j].terrain.cells == 0 { continue; }
                let edge: USize = ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[j]);
                if edge == 0 { continue; }
                ak_land_stitch(&mut next.scene.world.entities[j].terrain,&tile,edge);
                touched[j] = true;
            }
        }
        return move touched;
    }

    fn ak_land_texture_changed(a: &AkTerrain, b: &AkTerrain) -> Bool {
        if a.seed != b.seed || len(&a.paint) != len(&b.paint) || len(&a.layers) != len(&b.layers) { return true; }
        for i in 0..len(&a.paint) { if a.paint[i] != b.paint[i] { return true; } }
        for i in 0..len(&a.layers) {
            if a.layers[i].channel != b.layers[i].channel || len(&a.layers[i].pixels) != len(&b.layers[i].pixels) { return true; }
            for j in 0..len(&a.layers[i].pixels) { if a.layers[i].pixels[j] != b.layers[i].pixels[j] { return true; } }
        }
        return false;
    }

    fn ak_land_take_mesh(mesh: &mut AkMesh) -> AkMesh { return move *mesh; }

    // Keep asset indices stable. Stage geometry and mip chains before committing the undo entry.
    fn ak_land_refresh(doc: &mut AkDocument, branch: AkEditState, touched: &Buffer<Bool>) -> Bool {
        let mut next: AkEditState = move branch;
        let mut full: Bool = false;
        let mut geometry: Buffer<USize> = buffer<USize>(0);
        let mut paint: Buffer<USize> = buffer<USize>(0);
        for slot in 0..len(touched) {
            if !touched[slot] { continue; }
            let a: &AkTerrain = &doc.live.scene.world.entities[slot].terrain;
            let b: &AkTerrain = &next.scene.world.entities[slot].terrain;
            if len(&a.heights) != len(&b.heights) { return false; }
            let mut rebuild: Bool = (len(&a.layers) == 0) != (len(&b.layers) == 0);
            for i in 0..len(&a.heights) { if a.heights[i] != b.heights[i] { rebuild = true; break; } }
            let old: Bool = len(&a.layers) != 0 || len(&a.paint) != 0;
            let current: Bool = len(&b.layers) != 0 || len(&b.paint) != 0;
            if old != current || slot >= len(&doc.library.bindings) { full = true; }
            if current && ak_land_texture_changed(a,b) { push(&mut paint,slot); }
            if rebuild { push(&mut geometry,slot); }
        }
        for i in 0..len(&geometry) { ak_land_refit(&*doc,&mut next,geometry[i]); }
        if full || len(&doc.library.materials) == 0 { return ak_edit_apply(doc,move next,true,false); }
        if len(&geometry) == 0 && len(&paint) == 0 { return ak_edit_apply(doc,move next,false,false); }
        let mut updates: AkMeshLibrary = zero<AkMeshLibrary>();
        updates.linear = doc.library.linear;
        push(&mut updates.meshes,zero<AkMesh>());
        push(&mut updates.textures,zero<AkTexture>());
        push(&mut updates.materials,doc.library.materials[0]);
        for i in 0..len(&geometry) {
            let slot: USize = geometry[i];
            let link: AkMeshBinding = doc.library.bindings[slot];
            if link.mesh < 10 || link.mesh >= len(&doc.library.meshes) || link.material >= len(&doc.library.materials) {
                return ak_edit_apply(doc,move next,true,false);
            }
            push(&mut updates.meshes,ak_mesh_terrain(&next.scene.world.entities[slot].terrain));
            push(&mut updates.materials,doc.library.materials[link.material]);
            push(&mut updates.bindings,AkMeshBinding(i+1,i+1));
        }
        if !ak_mesh_prepare(&mut updates) { return ak_edit_fail(doc,"Invalid terrain geometry",utf8_bytes(""),0); }
        for i in 0..len(&geometry) { ak_mesh_lods(&mut updates.meshes[i+1]); }
        let mut destinations: Buffer<USize> = buffer<USize>(len(&paint));
        for i in 0..len(&paint) {
            let slot: USize = paint[i];
            let m: USize = doc.library.bindings[slot].material;
            if m == 0 || m >= len(&doc.library.materials) { return ak_edit_apply(doc,move next,true,false); }
            let image: USize = doc.library.materials[m].texture.index;
            if image == 0 || image >= len(&doc.library.textures) { return ak_edit_apply(doc,move next,true,false); }
            let e: &AkEntity = &next.scene.world.entities[slot];
            if ak_mesh_land_texture(&mut updates,&e.terrain,e.surface.color) != i+1 { return false; }
            destinations[i] = image;
        }
        if !ak_edit_apply(doc,move next,false,false) { return false; }
        for i in 0..len(&geometry) {
            let mesh: USize = doc.library.bindings[geometry[i]].mesh;
            doc.library.meshes[mesh] = ak_land_take_mesh(&mut updates.meshes[i+1]);
        }
        for i in 0..len(&paint) { doc.library.textures[destinations[i]] = ak_gl_pop(&mut updates.textures[i+1]); }
        doc.live.assets = doc.live.revision;
        doc.library.generation = os_monotonic_ns();
        return true;
    }

    fn ak_land_image(doc: &mut AkDocument, image: &AkImage, layer: USize, gain: F32) -> Bool {
        if !ak_land_selected(&*doc) || !image.valid || image.width == 0 || image.height == 0 ||
            len(&image.pixels) != image.width*image.height || layer > 4 || !(gain >= 0.0 && gain <= 8192.0) { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let mut side: USize = 128;
        if layer == 4 { side = t.cells+1; }
        let mut tile: Buffer<U32> = buffer<U32>(side*side);
        for z in 0..side {
            for x in 0..side {
                let i: USize = (2*x+1)*image.width/(2*side);
                let j: USize = (2*z+1)*image.height/(2*side);
                let rgb: U32 = image.pixels[j*image.width+i] & 16777215;
                if layer == 4 {
                    let gray: F32 = cast<F32>((rgb & 255)*54+((rgb >> 8) & 255)*183+(rgb >> 16)*19)/65280.0;
                    t.heights[z*side+x] = gray*gain;
                } else { tile[z*side+x] = rgb; }
            }
        }
        if layer < 4 {
            let mut index: USize = len(&t.layers);
            for i in 0..len(&t.layers) { if t.layers[i].channel == layer { index = i; } }
            if index == len(&t.layers) { push(&mut t.layers,zero<AkLandLayer>()); }
            t.layers[index] = AkLandLayer(layer,move tile);
        }
        return ak_land_publish(doc,move t);
    }

    fn ak_land_reset_layer(doc: &mut AkDocument, layer: USize) -> Bool {
        if !ak_land_selected(&*doc) || layer >= 4 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut tile: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let mut layers: Buffer<AkLandLayer> = buffer<AkLandLayer>(0);
        for i in 0..len(&tile.layers) {
            if tile.layers[i].channel == layer { continue; }
            let mut pixels: Buffer<U32> = buffer<U32>(16384);
            for j in 0..16384 { pixels[j] = tile.layers[i].pixels[j]; }
            push(&mut layers,AkLandLayer(tile.layers[i].channel,move pixels));
        }
        if len(&layers) == len(&tile.layers) { return false; }
        tile.layers = move layers;
        return ak_land_publish(doc,move tile);
    }

    fn ak_land_neighbor(doc: &mut AkDocument, edge: USize) -> Bool {
        if !ak_land_selected(&*doc) || edge < 1 || edge > 4 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        for i in 0..len(&doc.live.scene.world.order) {
            let j: USize = cast<USize>(doc.live.scene.world.order[i])-1;
            if ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[j]) == edge {
                doc.live.selected = AkEntityId(cast<U32>(j+1),doc.live.scene.world.slots[j].generation);
                return true;
            }
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Terrain"),doc.next+1);
        let id: AkEntityId = ak_ecs_create(&mut next.scene.world,move name);
        if id.index == 0 { return false; }
        {
            let src: &AkEntity = &doc.live.scene.world.entities[slot];
            let t: AkEulerTransform = src.transform.value;
            let n: USize = src.terrain.cells;
            let span: F32 = src.terrain.span;
            let mut delta: AkVec3 = AkVec3(-span*t.scale.x,0.0,0.0);
            if edge == 2 { delta.x = -delta.x; }
            if edge >= 3 { delta = AkVec3(0.0,0.0,-span*t.scale.z); if edge == 4 { delta.z = -delta.z; } }
            let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(src),ak_geo_rotate(ak_transform_quat_from_euler(t.rotation),delta),1024.0);
            let e: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(id.index)-1];
            ak_land_mesh(e,point,"builtin:plane",t.scale,src.surface.color);
            let mut transform: AkEulerTransform = e.transform.value;
            transform.rotation = t.rotation; ak_ecs_set_transform(e,transform);
            e.surface = src.surface;
            e.terrain = ak_terrain_copy(&src.terrain);
            for j in 0..n+1 {
                for i in 0..n+1 {
                    let mut k: USize = (n-j)*(n+1)+i;
                    if edge < 3 { k = j*(n+1)+n-i; }
                    e.terrain.heights[j*(n+1)+i] = src.terrain.heights[k];
                    if len(&src.terrain.paint) != 0 { e.terrain.paint[j*(n+1)+i] = src.terrain.paint[k]; }
                }
            }
            for j in 0..len(&doc.live.scene.world.order) {
                let other: &AkEntity = &doc.live.scene.world.entities[cast<USize>(doc.live.scene.world.order[j])-1];
                let seam: USize = ak_land_edge(other,&*e);
                if seam != 0 { ak_land_stitch(&mut e.terrain,&other.terrain,seam); }
            }
            ak_land_bounds(e);
        }
        next.selected = id;
        return ak_edit_apply(doc,move next,true,false);
    }

    // Retain only output masks across the seam pass, even on a 192-node graph.
    fn ak_land_masks(s: &AkLandStudio, field: &AkLandMaps) -> AkLandMaps {
        let mut masks: AkLandMaps = zero<AkLandMaps>();
        masks.side = field.side;
        let count: USize = field.side*field.side;
        let mut n: USize = 0;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k != 14 && k != 53 && k != 54 { continue; }
            n = n+1;
        }
        resize(&mut masks.data,(n+1)*count);
        let mut id: USize = 0;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k != 14 && k != 53 && k != 54 { continue; }
            id = id+1; masks.ready[id] = field.ready[i+1];
            for j in 0..count { masks.data[id*count+j] = field.data[(i+1)*count+j]; }
        }
        return move masks;
    }

    fn ak_land_emit(world: &mut AkWorld, s: &AkLandStudio, e: &AkEntity, t: &AkTerrain, owner: AkEntityId,
                    domain: AkVec3, masks: &AkLandMaps, serial: U64) -> USize {
        let stamps: Buffer<AkVec3> = buffer<AkVec3>(0);
        let mut total: USize = 0;
        let mut id: USize = 0;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if k != 14 && k != 53 && k != 54 { continue; }
            id = id+1;
            let mut band: AkPlantBand = ak_land_band(s,cast<USize>(s.nodes[i].detail));
            if k != 14 { band.trees = k == 54; }
            if k != 14 || domain.x != 0.0 || domain.z != 0.0 {
                let v: U32 = band.seed ^ wrapping_mul(cast<U32>(i+1),U32(0x9e3779b9));
                band.seed = cast<U32>(ak_shader_hash(cast<I32>(floor(domain.x+0.5)),cast<I32>(floor(domain.z+0.5)),v)*16777216.0);
            }
            total = total+ak_land_distribute(world,e,t,owner,serial,band,masks,id,&stamps);
        }
        return total;
    }

    // Fill only empty neighbors. Existing tiles, hand-painted terrain and
    // vegetation are read-only sources for the new boundary samples.
    fn ak_land_expand(doc: &mut AkDocument, s: &AkLandStudio) -> Bool {
        if !ak_land_selected(&*doc) || s.revision != doc.live.revision || s.owner.index != doc.live.selected.index ||
            s.owner.generation != doc.live.selected.generation || s.preview.height == 0 { return false; }
        let mut occupied: Array<Bool,9> = zero<Array<Bool,9>>();
        occupied[4] = true;
        let slot: USize = cast<USize>(s.owner.index)-1;
        let src: &AkEntity = &doc.live.scene.world.entities[slot];
        let span: F32 = src.terrain.span;
        let t: AkEulerTransform = src.transform.value;
        if abs(t.scale.x) < 0.00001 || abs(t.scale.z) < 0.00001 { return false; }
        for i in 0..len(&s.adjacent) {
            let d: AkVec3 = s.adjacent[i].offset;
            let x: USize = cast<USize>(floor(d.x/span+1.5));
            let z: USize = cast<USize>(floor(d.z/span+1.5));
            if x > 2 || z > 2 { return false; }
            occupied[z*3+x] = true;
        }
        let mut budget: USize = 0;
        let mut plants: Bool = false;
        let mut layers: Bool = false;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if !ak_land_output(k) { continue; }
            if !s.preview.ready[i+1] { return ak_edit_fail(doc,"Connect all outputs before expanding",utf8_bytes(""),0); }
            if k == 13 { layers = true; }
            if k == 53 || k == 54 { plants = true; }
            if k == 14 || k == 53 || k == 54 { budget = budget+cast<USize>(s.nodes[i].detail); }
        }
        if len(&s.adjacent) == 8 { return ak_edit_fail(doc,"All eight surrounding tiles exist",utf8_bytes(""),0); }
        if plants && budget*(8-len(&s.adjacent)) > 32768 { return ak_edit_fail(doc,"Reduce vegetation before expanding",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        for i in 0..9 {
            if occupied[i] { continue; }
            let x: F32 = cast<F32>(i%3)-1.0; let z: F32 = cast<F32>(i/3)-1.0;
            let domain: AkVec3 = AkVec3(s.domain.x+x,0.0,s.domain.z+z);
            let field: AkLandMaps = ak_land_evaluate(&s.nodes,src.terrain.cells,cast<U32>(s.values[14]),domain);
            if field.height == 0 { return false; }
            let delta: AkVec3 = AkVec3(span*t.scale.x*x,0.0,span*t.scale.z*z);
            let point: AkWorldPosition = ak_world_add_offset(ak_ecs_position(src),ak_geo_rotate(ak_transform_quat_from_euler(t.rotation),delta),1024.0);
            let mut tile: AkEntity = zero<AkEntity>();
            ak_land_mesh(&mut tile,point,"builtin:plane",t.scale,src.surface.color);
            let mut transform: AkEulerTransform = tile.transform.value;
            transform.rotation = t.rotation; ak_ecs_set_transform(&mut tile,transform);
            tile.surface = src.surface;
            tile.terrain = ak_terrain_copy(&src.terrain);
            ak_land_apply_maps(&mut tile.terrain,s,&field,layers);
            for j in 0..len(&next.scene.world.order) {
                let other: &AkEntity = &next.scene.world.entities[cast<USize>(next.scene.world.order[j])-1];
                if other.terrain.cells == 0 { continue; }
                let edge: USize = ak_land_edge(other,&tile);
                if edge != 0 { ak_land_stitch(&mut tile.terrain,&other.terrain,edge); }
            }
            ak_land_bounds(&mut tile);
            let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Terrain"),doc.next+1);
            let owner: AkEntityId = ak_ecs_create(&mut next.scene.world,move name);
            if owner.index == 0 { return false; }
            let at: USize = cast<USize>(owner.index)-1;
            tile.name = ak_edit_copy(&next.scene.world.entities[at].name);
            if plants {
                let masks: AkLandMaps = ak_land_masks(s,&field);
                ak_land_emit(&mut next.scene.world,s,&tile,&tile.terrain,owner,domain,&masks,doc.next+1);
            }
            next.scene.world.entities[at] = move tile;
        }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_bake(doc: &mut AkDocument, s: &AkLandStudio, populate: Bool, grid: Bool) -> Bool {
        if !ak_land_selected(&*doc) || s.revision != doc.live.revision || s.owner.index != doc.live.selected.index ||
            s.owner.generation != doc.live.selected.generation { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let seed: U32 = cast<U32>(s.values[14]);
        let cells: USize = doc.live.scene.world.entities[slot].terrain.cells;
        let field: AkLandMaps = ak_land_evaluate(&s.nodes,cells,seed,s.domain);
        if field.height == 0 && !populate { return ak_edit_fail(doc,"Connect a complete chain to Height",utf8_bytes(""),0); }
        let mut scatter: Bool = false;
        let mut vegetation: Bool = false;
        let mut layers: Bool = false;
        let mut budget: USize = 0;
        for i in 0..len(&s.nodes) {
            let k: USize = s.nodes[i].kind;
            if ak_land_output(k) && !field.ready[i+1] { return ak_edit_fail(doc,"Connect or remove the unused output",utf8_bytes(""),0); }
            if k == 13 { layers = true; }
            if k == 14 { scatter = true; }
            if k == 53 || k == 54 { vegetation = true; }
            if k == 14 || k == 53 || k == 54 { budget = budget+cast<USize>(s.nodes[i].detail); }
        }
        if populate && !scatter && !vegetation { return ak_edit_fail(doc,"Connect Grass, Trees or Scatter",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut changed: Buffer<USize> = buffer<USize>(1);
        changed[0] = slot;
        let mut outputs: Buffer<AkLandMaps> = buffer<AkLandMaps>(0);
        if !populate { ak_land_apply_maps(&mut next.scene.world.entities[slot].terrain,s,&field,layers); }
        if vegetation || populate { push(&mut outputs,ak_land_masks(s,&field)); }
        if grid {
            let span: F32 = doc.live.scene.world.entities[slot].terrain.span;
            for i in 0..len(&s.adjacent) {
                let part: &AkLandNeighbor = &s.adjacent[i];
                if part.slot >= len(&doc.live.scene.world.entities) ||
                    ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[part.slot]) == 0 { return false; }
                let domain: AkVec3 = ak_geo_add(s.domain,ak_geo_scale(part.offset,1.0/span));
                let maps: AkLandMaps = ak_land_evaluate(&s.nodes,cells,seed,domain);
                if maps.height == 0 { return false; }
                if !populate { ak_land_apply_maps(&mut next.scene.world.entities[part.slot].terrain,s,&maps,layers); }
                if vegetation || populate { push(&mut outputs,ak_land_masks(s,&maps)); }
                push(&mut changed,part.slot);
            }
        }
        if len(&outputs) != 0 && budget*len(&changed) > 32768 {
            return ak_edit_fail(doc,"Reduce total vegetation count below 32769 per bake",utf8_bytes(""),0);
        }
        let mut replace: Buffer<Bool> = buffer<Bool>(len(&doc.live.scene.world.entities)+1);
        for i in 0..len(&changed) { replace[changed[i]+1] = true; }
        let mut old: Buffer<AkEntityId> = buffer<AkEntityId>(0);
        if vegetation || populate || !scatter {
            for i in 0..len(&doc.live.scene.world.order) {
                let id: AkEntityId = ak_ecs_id_at(&doc.live.scene.world,i);
                let f: AkFamily = doc.live.scene.world.entities[cast<USize>(id.index)-1].family;
                if f.detail == 2 && replace[cast<USize>(f.parent.index)] { push(&mut old,id); }
            }
        }
        if len(&outputs) == 0 && len(&old) == 0 { return ak_land_submit(doc,move next,&changed); }
        if !populate {
            let touched: Buffer<Bool> = ak_land_seams(&*doc,&mut next,&changed);
            for j in 0..len(&touched) { if touched[j] { ak_land_refit(&*doc,&mut next,j); } }
        }
        if len(&old) != 0 { ak_edit_remove_group(&mut next.scene.world,&old); }
        let mut total: USize = 0;
        for j in 0..len(&outputs) {
            let index: USize = changed[j];
            let owner: AkEntityId = AkEntityId(cast<U32>(index+1),doc.live.scene.world.slots[index].generation);
            let e: &AkEntity = &doc.live.scene.world.entities[index];
            let t: AkTerrain = ak_terrain_copy(&next.scene.world.entities[index].terrain);
            let mut domain: AkVec3 = s.domain;
            if j != 0 { domain = ak_geo_add(domain,ak_geo_scale(s.adjacent[j-1].offset,1.0/t.span)); }
            total = total+ak_land_emit(&mut next.scene.world,s,e,&t,owner,domain,&outputs[j],doc.next+1);
        }
        if populate && total == 0 && len(&old) == 0 { return ak_edit_fail(doc,"No suitable points in vegetation masks",utf8_bytes(""),0); }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_apply_maps(t: &mut AkTerrain, s: &AkLandStudio, field: &AkLandMaps, layers: Bool) -> Unit {
        let count: USize = field.side*field.side;
        t.seed = cast<U32>(s.values[14]);
        let height: AkLandNode = s.nodes[field.height-1];
        for i in 0..count {
            t.heights[i] = (field.data[field.height*count+i]-0.5)*height.amount+height.detail;
        }
        resize(&mut t.nodes,len(&s.nodes));
        if layers { resize(&mut t.paint,0); resize(&mut t.paint,count); }
        for i in 0..len(&s.nodes) {
            t.nodes[i] = s.nodes[i];
            if s.nodes[i].kind != 13 { continue; }
            for j in 0..count {
                t.paint[j] = ak_terrain_tint(t.paint[j],cast<USize>(s.nodes[i].detail),field.data[(i+1)*count+j]);
            }
        }
    }

    fn ak_land_vegetation(doc: &mut AkDocument, s: &AkLandStudio) -> Bool {
        if !ak_land_selected(&*doc) || len(&s.stamps) == 0 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let e: &AkEntity = &doc.live.scene.world.entities[slot];
        if !s.erase {
            let maps: AkLandMaps = zero<AkLandMaps>();
            let mut count: USize = cast<USize>(s.values[5]);
            let density: F32 = ak_math_saturate(s.values[1])*s.values[0]*s.values[0]*cast<F32>(len(&s.stamps));
            let mut limit: USize = cast<USize>(ceil(density));
            if s.trees { limit = cast<USize>(ceil(density*0.12)); }
            if count > limit { count = limit; }
            let mut band: AkPlantBand = ak_land_band(s,count);
            band.seed = band.seed ^ cast<U32>(doc.next%4294967295);
            if ak_land_distribute(&mut next.scene.world,e,&e.terrain,doc.live.selected,doc.next+1,band,&maps,0,&s.stamps) == 0 { return false; }
        } else {
            let tx: AkEulerTransform = e.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
            let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
            let mut removed: USize = 0;
            let count: USize = len(&doc.live.scene.world.order);
            for row in 0..count {
                let id: U32 = doc.live.scene.world.order[count-1-row];
                let index: USize = cast<USize>(id)-1;
                let p: &AkEntity = &doc.live.scene.world.entities[index];
                let kind: U32 = ak_mesh_kind(slice(&p.mesh.mesh,0,len(&p.mesh.mesh)));
                if (kind != 8 && kind != 9) || s.trees != (kind == 9) || p.family.children != 0 ||
                    len(&p.behaviours) != 0 || len(&p.prefab) != 0 || p.family.detail == 0 || p.family.parent.index != doc.live.selected.index { continue; }
                if (p.components & U32(51)) != p.components || p.script.kind != 0 || len(&p.keys) != 0 ||
                    len(&p.maps) != 0 || len(&p.shader) != 0 { continue; }
                let local: AkVec3 = ak_geo_rotate(inv,ak_world_relative(ak_ecs_position(p),ak_ecs_position(e),1024.0));
                let hit: AkTerrainPoint = ak_terrain_sample(&e.terrain,local.x/tx.scale.x,local.z/tx.scale.z);
                if !hit.hit || abs(local.y-hit.p.y*tx.scale.y) > 0.002 { continue; }
                for i in 0..len(&s.stamps) {
                    let d: AkVec3 = ak_geo_subtract(hit.p,s.stamps[i]);
                    if d.x*d.x+d.z*d.z > s.stamps[i].y*s.stamps[i].y { continue; }
                    let key: AkEntityId = AkEntityId(id,doc.live.scene.world.slots[index].generation);
                    if !ak_ecs_destroy(&mut next.scene.world,key) { return false; }
                    removed = removed+1; break;
                }
            }
            if removed == 0 { return false; }
        }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_foliage(doc: &mut AkDocument, arg: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let mode: AkSceneSpan = ak_scene_word(arg,&mut cursor);
        let trees: Bool = ak_scene_equals(arg,mode,utf8_bytes("pine"));
        if !trees && !ak_scene_equals(arg,mode,utf8_bytes("grass")) { return false; }
        let mut b: AkPlantBand = zero<AkPlantBand>();
        b.trees = trees;
        b.count = cast<USize>(ak_scene_u32(arg,&mut cursor));
        b.seed = ak_scene_u32(arg,&mut cursor);
        b.slope = ak_scene_f32(arg,&mut cursor);
        b.low = ak_scene_f32(arg,&mut cursor);
        b.high = ak_scene_f32(arg,&mut cursor);
        b.small = ak_scene_f32(arg,&mut cursor);
        b.large = ak_scene_f32(arg,&mut cursor);
        ak_scene_skip_space(arg,&mut cursor);
        return cursor.valid && cursor.next == len(arg) && ak_land_scatter(doc,b);
    }

    fn ak_land_line(doc: &mut AkDocument, focus: AkWorldPosition, input: Slice<U8>, create: Bool) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        if create {
            if len(input) == 0 { return ak_land_create(doc,focus,64.0,64,10.0,17); }
            let span: F32 = ak_scene_f32(input,&mut cursor);
            let cells: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
            let gain: F32 = ak_scene_f32(input,&mut cursor);
            let seed: U32 = ak_scene_u32(input,&mut cursor);
            ak_scene_skip_space(input,&mut cursor);
            return cursor.valid && cursor.next == len(input) && ak_land_create(doc,focus,span,cells,gain,seed);
        }
        let cmd: AkSceneSpan = ak_scene_word(input,&mut cursor);
        let mut kind: U32 = 0;
        if ak_scene_equals(input,cmd,utf8_bytes("raise")) { kind = 1; }
        if ak_scene_equals(input,cmd,utf8_bytes("flatten")) { kind = 2; }
        if ak_scene_equals(input,cmd,utf8_bytes("smooth")) { kind = 3; }
        let x: F32 = ak_scene_f32(input,&mut cursor);
        let z: F32 = ak_scene_f32(input,&mut cursor);
        let radius: F32 = ak_scene_f32(input,&mut cursor);
        let amount: F32 = ak_scene_f32(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        return cursor.valid && cursor.next == len(input) && kind != 0 && ak_land_sculpt(doc,kind,x,z,radius,amount);
    }
}
