module ak.editor.land
import ak.editor.land_forests
import ak.editor.selection

native {
    fn ak_land_selected(doc: &AkDocument) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        return doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].terrain.cells != 0;
    }

    fn ak_land_palette_slot(s: &AkLandStudio) -> USize {
        if s.trees { return s.tree_slot; }
        return s.grass_slot;
    }

    fn ak_land_palette_id(doc: &AkDocument, trees: Bool, index: USize) -> AkEntityId {
        let key: USize = ak_palette_key(trees,index);
        if key == 0 || !ak_land_selected(doc) { return zero<AkEntityId>(); }
        let world: &AkWorld = &doc.live.scene.world;
        let t: &AkTerrain = &world.entities[cast<USize>(doc.live.selected.index)-1].terrain;
        let at: USize = ak_palette_find(t,key);
        if at == 0 { return zero<AkEntityId>(); }
        let item: AkPlantSlot = t.palette[at-1];
        let id: AkEntityId = AkEntityId(item.index,item.generation);
        if ak_ecs_row(world,id) == 0 { return zero<AkEntityId>(); }
        return id;
    }

    fn ak_land_palette_free(doc: &AkDocument, trees: Bool) -> USize {
        if !ak_land_selected(doc) { return 0; }
        let t: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1].terrain;
        for i in 1..21 { if ak_palette_find(t,ak_palette_key(trees,i)) == 0 { return i; } }
        return 0;
    }

    fn ak_land_palette_set(doc: &mut AkDocument, trees: Bool, index: USize, path: Slice<U8>) -> Bool {
        if !ak_land_selected(&*doc) { return ak_edit_fail(doc,"Select a landscape",path,0); }
        let mut pos: USize = index;
        if pos == 0 && len(path) != 0 { pos = ak_land_palette_free(&*doc,trees); }
        let key: USize = ak_palette_key(trees,pos);
        if key == 0 { return ak_edit_fail(doc,"Choose a slot from 1 to 20 or replace an existing asset",path,0); }
        let owner: AkEntityId = doc.live.selected;
        let slot: USize = cast<USize>(owner.index)-1;
        let old: AkEntityId = ak_land_palette_id(&*doc,trees,pos);
        if len(path) == 0 && old.index == 0 { return false; }
        let mut ref_: Buffer<U8> = ak_text_copy(utf8_bytes("asset:"));
        if len(path) != 0 {
            let logical: Buffer<U8> = ak_asset_reference(utf8_bytes(""),path);
            let name: Slice<U8> = slice(&logical,0,len(&logical));
            if len(name) == 0 || !ak_project_safe(name) || (!ak_asset_has_extension(name,utf8_bytes(".obj")) && !ak_gl_path(name)) {
                return ak_edit_fail(doc,"Choose a TreeGen or static mesh in Project",path,0);
            }
            ak_text_append(&mut ref_,name);
            for j in 1..21 {
                let other: AkEntityId = ak_land_palette_id(&*doc,trees,j);
                if other.index != 0 && ak_edit_equal(&doc.live.scene.world.entities[cast<USize>(other.index)-1].mesh.mesh,slice(&ref_,0,len(&ref_))) {
                    if j == pos { return true; }
                    return ak_edit_fail(doc,"Already present in this palette",path,0);
                }
            }
        }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut id: AkEntityId = zero<AkEntityId>();
        if len(path) != 0 {
            id = ak_forest_prototype(&mut next.scene.world,owner,slice(&ref_,0,len(&ref_)));
            if id.index == 0 { return false; }
        }
        {
            let t: &mut AkTerrain = &mut next.scene.world.entities[slot].terrain;
            let at: USize = ak_palette_find(&*t,key);
            let item: AkPlantSlot = AkPlantSlot(key,id.index,id.generation);
            if at == 0 { push(&mut t.palette,item); }
            else if id.index != 0 { t.palette[at-1] = item; }
            else {
                let n: USize = len(&t.palette);
                for i in at..n { t.palette[i-1] = t.palette[i]; }
                resize(&mut t.palette,n-1);
            }
        }
        if old.index != 0 && !ak_forest_referenced(&next.scene.world,old) {
            if !ak_ecs_destroy(&mut next.scene.world,old) { return false; }
        }
        return ak_edit_apply(doc,move next,true,false);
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

    fn ak_land_normal(e: &AkEntity, normal: AkVec3) -> AkVec3 {
        let tr: AkEulerTransform = e.transform.value;
        if tr.scale.x <= 0.0 || tr.scale.y <= 0.0 || tr.scale.z <= 0.0 { return zero<AkVec3>(); }
        let local: AkVec3 = AkVec3(normal.x/tr.scale.x,normal.y/tr.scale.y,normal.z/tr.scale.z);
        return ak_geo_normalize(ak_geo_rotate(ak_transform_quat_from_euler(tr.rotation),local),zero<AkVec3>());
    }

    fn ak_ground_index(x: I32, z: I32, side: I32) -> USize {
        return cast<USize>(((x%side)+side)%side+((z%side)+side)%side*side);
    }

    fn ak_land_streamed(doc: &AkDocument) -> Bool {
        return doc.library.ground.active && doc.library.ground.streamed && doc.library.ground.owner == cast<USize>(doc.live.selected.index);
    }

    // All coordinates are in the owner's local space. Use the same stitched
    // cells for picking, the terrain cursor and the player's starting height.
    fn ak_land_surface(doc: &AkDocument, t: &AkTerrain, x: F32, z: F32) -> AkTerrainPoint {
        if !ak_land_streamed(doc) { return ak_terrain_sample(t,x,z); }
        let f: &AkGroundField = &doc.library.ground;
        for i in 0..len(&f.tiles) {
            let tile: &AkGroundTile = &f.tiles[i];
            if tile.static_owner != 0 { continue; }
            let u: F32 = x-cast<F32>(tile.x)*t.span;
            let v: F32 = z-cast<F32>(tile.z)*t.span;
            if abs(u) > t.span*0.5 || abs(v) > t.span*0.5 { continue; }
            let mut hit: AkTerrainPoint = zero<AkTerrainPoint>();
            if i >= 9 { hit = ak_terrain_sample(&tile.patch,u,v); }
            else { hit = ak_terrain_sample(&f.seeds[ak_ground_index(tile.x,tile.z,f.ring)].data,u,v); }
            hit.p.x = x; hit.p.z = z;
            return hit;
        }
        return zero<AkTerrainPoint>();
    }

    fn ak_land_player(doc: &mut AkDocument, x: F32, z: F32) -> Bool {
        if !ak_land_selected(&*doc) { return false; }
        let mut point: AkWorldPosition = zero<AkWorldPosition>();
        let mut normal: AkVec3 = zero<AkVec3>();
        {
            let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(doc.live.selected.index)-1];
            let hit: AkTerrainPoint = ak_land_surface(&*doc,&e.terrain,x,z);
            if !hit.hit { return ak_edit_fail(doc,"Choose a point on the selected tile",utf8_bytes(""),0); }
            let tr: AkEulerTransform = e.transform.value;
            let delta: AkVec3 = ak_geo_rotate(ak_transform_quat_from_euler(tr.rotation),ak_raster_product(hit.p,tr.scale));
            normal = ak_land_normal(e,hit.n);
            point = ak_world_add_offset(ak_ecs_position(e),delta,1024.0);
        }
        let body: USize = ak_character_controlled(&doc.live.scene.characters,&doc.live.scene.physics);
        let create: Bool = body == len(&doc.live.scene.physics.bodies);
        let mut slope: F32 = 48.0; let mut radius: F32 = 0.45; let mut half: F32 = 0.45;
        let mut skin: F32 = 0.02; let mut offset: AkVec3 = zero<AkVec3>();
        if !create {
            let index: USize = ak_body_controller(&doc.live.scene,body);
            let player: AkCharacterController = doc.live.scene.characters.controllers[index];
            let collider: AkPhysicsCollider = doc.live.scene.physics.colliders[player.collider];
            offset = ak_geo_rotate(doc.live.scene.physics.bodies[body].rotation,collider.center);
            slope = player.config.slope_degrees; radius = collider.radius; half = collider.half_height; skin = player.config.skin;
        }
        if normal.y < cos(slope*0.01745329252) { return ak_edit_fail(doc,"Slope too steep for player",utf8_bytes(""),0); }
        let rise: F32 = half+(radius+skin)/normal.y+0.002;
        point = ak_world_add_offset(point,ak_geo_subtract(AkVec3(0.0,rise,0.0),offset),1024.0);
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !create {
            let actor: AkEntityId = doc.live.scene.physics.bodies[body].entity;
            ak_edit_position(&mut next.scene.world.entities[cast<USize>(actor.index)-1],point);
            return ak_edit_apply(doc,move next,false,false);
        }
        let name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("Player"),doc.next+1);
        let actor: AkEntityId = ak_ecs_create(&mut next.scene.world,move name);
        if actor.index == 0 { return false; }
        {
            let e: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(actor.index)-1];
            ak_land_mesh(e,point,"builtin:capsule",AkVec3(0.9,0.9,0.9),AkVec3(0.12,0.55,0.82));
            ak_ecs_set_bounds(e,AkVec3(-0.5,-1.0,-0.5),AkVec3(0.5,1.0,0.5));
        }
        let camera_name: Buffer<U8> = ak_edit_unique_name(&next.scene.world,utf8_bytes("FollowCamera"),doc.next+1);
        let eye: AkEntityId = ak_ecs_create(&mut next.scene.world,move camera_name);
        if eye.index == 0 { return false; }
        for i in 0..len(&next.scene.world.order) {
            let k: USize = cast<USize>(next.scene.world.order[i])-1;
            if (next.scene.world.entities[k].components & 4) != 0 { next.scene.world.entities[k].camera.primary = false; }
        }
        {
            let camera: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(eye.index)-1];
            ak_ecs_set_transform(camera,AkEulerTransform(zero<AkVec3>(),AkVec3(19.0,0.0,0.0),AkVec3(1.0,1.0,1.0)));
            ak_edit_position(camera,ak_world_add_offset(point,AkVec3(0.0,2.1,-5.5),1024.0));
            ak_ecs_set_camera(camera,AkEntityCamera(60.0,0.05,1000.0,true));
            ak_ecs_set_bounds(camera,AkVec3(-0.25,-0.18,-0.35),AkVec3(0.25,0.18,0.35));
            camera.family.parent = actor;
        }
        if !ak_tree_build(&mut next.scene.world) || ak_tree_sync(&mut next.scene.world) < 0 { return false; }
        let mut setup: AkDocument = zero<AkDocument>();
        setup.live = move next; setup.live.selected = actor;
        let mut change: AkBodyChange = zero<AkBodyChange>();
        if !ak_body_change(&setup,132,utf8_bytes("player"),&mut change) { return false; }
        if !ak_edit_rebuild_physics(&mut setup.live.scene,&doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>(),change) {
            return ak_edit_fail(doc,"Could not create player controller",utf8_bytes(""),0);
        }
        setup.live.selected = doc.live.selected;
        return ak_edit_commit(doc,move setup.live,true);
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
                if plant.family.detail == 0 || plant.family.detail == 3 || plant.family.parent.index != cast<U32>(slot+1) || (plant.components & U32(80)) != 16 { continue; }
                let mesh: U32 = ak_mesh_kind(slice(&plant.mesh.mesh,0,len(&plant.mesh.mesh)));
                if plant.family.detail < 4 && mesh != 8 && mesh != 9 { continue; }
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

    // A stroke adds only transforms with the source's unmodified material.
    // Reuse the resident binding and the same undo window as copy/paste.
    fn ak_land_paint_commit(doc: &mut AkDocument, candidate: AkEditState, trees: Bool, index: USize) -> Bool {
        let source: AkEntityId = ak_land_palette_id(&*doc,trees,index);
        let count: USize = len(&candidate.scene.world.order)-len(&doc.live.scene.world.order);
        if source.index != 0 && count != 0 {
            let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(source.index)-1];
            if !e.surface.enabled && len(&e.maps) == 0 && len(&e.shader) == 0 &&
                ak_edit_equal(&e.mesh.material,utf8_bytes("builtin:default")) {
                let mut group: Buffer<AkEntityId> = buffer<AkEntityId>(count);
                for i in 0..count { group[i] = source; }
                if ak_clone_resident(&*doc,&candidate,&group,false) {
                    if !ak_edit_apply(doc,move candidate,false,false) { return false; }
                    ak_clone_publish(doc,&group,false);
                    return true;
                }
            }
        }
        return ak_edit_apply(doc,move candidate,true,false);
    }

    fn ak_land_scatter(doc: &mut AkDocument, config: AkPlantBand) -> Bool {
        return ak_land_scatter_slot(doc,config,0);
    }

    fn ak_land_palette_scatter(doc: &mut AkDocument, s: &AkLandStudio) -> Bool {
        return ak_land_scatter_slot(doc,ak_land_band(s,cast<USize>(s.values[5])),ak_land_palette_slot(s));
    }

    fn ak_land_scatter_slot(doc: &mut AkDocument, config: AkPlantBand, slot_index: USize) -> Bool {
        if !ak_land_selected(&*doc) || config.count == 0 || config.count > 4096 ||
            !(config.slope >= 0.0 && config.slope <= 90.0) || !(config.low <= config.high) ||
            !(config.small >= 0.01 && config.large >= config.small && config.large <= 100.0) { return false; }
        let terrain: USize = cast<USize>(doc.live.selected.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let maps: AkLandMaps = zero<AkLandMaps>();
        let stamps: Buffer<AkVec3> = buffer<AkVec3>(0);
        let e: &AkEntity = &doc.live.scene.world.entities[terrain];
        let placed: USize = ak_land_distribute_slot(&mut next.scene.world,e,&e.terrain,doc.live.selected,doc.next+1,config,&maps,0,&stamps,slot_index);
        if placed == 0 { return ak_edit_fail(doc,"No suitable terrain in elevation and slope range",utf8_bytes(""),0); }
        return ak_land_paint_commit(doc,move next,config.trees,slot_index);
    }

    fn ak_land_distribute(world: &mut AkWorld, e: &AkEntity, t: &AkTerrain, owner: AkEntityId, serial: U64, config: AkPlantBand,
        maps: &AkLandMaps, mask: USize, stamps: &Buffer<AkVec3>) -> USize {
        return ak_land_distribute_slot(world,e,t,owner,serial,config,maps,mask,stamps,0);
    }

    fn ak_land_distribute_slot(world: &mut AkWorld, e: &AkEntity, t: &AkTerrain, owner: AkEntityId, serial: U64, config: AkPlantBand,
        maps: &AkLandMaps, mask: USize, stamps: &Buffer<AkVec3>, slot_index: USize) -> USize {
        // Resolve once, before creation can relocate the ECS storage.
        let mut source: Buffer<U8> = buffer<U8>(0);
        if slot_index != 0 {
            let at: USize = ak_palette_find(t,ak_palette_key(config.trees,slot_index));
            if at == 0 { return 0; }
            let item: AkPlantSlot = t.palette[at-1];
            if ak_ecs_row(&*world,AkEntityId(item.index,item.generation)) == 0 { return 0; }
            source = ak_edit_copy(&world.entities[cast<USize>(item.index)-1].mesh.mesh);
        }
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
            if config.trees { name = "Pine"; mesh = "builtin:pine"; if slot_index != 0 { name = "Tree"; } }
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
                    if slot_index != 0 {
                        ak_ecs_set_transform(plant,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(size,size,size)));
                        ak_edit_position(plant,ak_world_add_offset(origin,p,1024.0));
                        ak_ecs_set_mesh(plant,AkEntityMesh(ak_edit_copy(&source),ak_text_copy(utf8_bytes("builtin:default"))));
                    } else {
                        let tone: F32 = 0.65+floor(ak_shader_hash(col,row,salt ^ U32(32))*4.0)*0.16;
                        let mut color: AkVec3 = AkVec3(0.23,0.47,0.058);
                        if config.trees { color = AkVec3(0.048,0.224,0.085); }
                        ak_land_mesh(plant,ak_world_add_offset(origin,p,1024.0),mesh,AkVec3(size,size,size),ak_geo_scale(color,tone));
                    }
                    let mut pose: AkEulerTransform = plant.transform.value;
                    pose.rotation.y = angle;
                    ak_ecs_set_transform(plant,pose);
                    plant.family.parent = owner;
                    plant.family.detail = 1;
                    if mask != 0 { plant.family.detail = 2; }
                    if slot_index != 0 {
                        plant.family.detail = 4;
                        if config.trees { plant.family.detail = 5; }
                    }
                    placed = placed+1;
                }
            }
        }
        return placed;
    }

    fn ak_land_read_base(s: &mut AkLandStudio, t: &AkTerrain) -> Unit {
        s.forest.crowns.cells = 0;
        s.base.cells = t.cells; s.base.span = t.span;
        resize(&mut s.base.layers,0);
        for i in 0..len(&t.layers) { push(&mut s.base.layers,ak_land_layer_copy(&t.layers[i])); }
        resize(&mut s.base.heights,len(&t.heights)); resize(&mut s.base.paint,len(&t.paint));
        for j in 0..len(&t.heights) { s.base.heights[j] = t.heights[j]; }
        for j in 0..len(&t.paint) { s.base.paint[j] = t.paint[j]; }
    }

    fn ak_land_rebase(doc: &AkDocument, s: &mut AkLandStudio) -> Unit {
        if !ak_land_selected(doc) || doc.live.selected.index != s.owner.index || doc.live.selected.generation != s.owner.generation { return; }
        s.revision = doc.live.revision;
        let slot: USize = cast<USize>(s.owner.index)-1;
        ak_land_read_base(s,&doc.live.scene.world.entities[slot].terrain);
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind == 69 || s.nodes[i].kind == 70 || s.nodes[i].kind == 73 || s.nodes[i].kind == 124 { ak_land_preview(s); break; }
        }
    }

    fn ak_land_preset(doc: &AkDocument, s: &mut AkLandStudio) -> Unit {
        ak_land_init(s);
        if !ak_land_selected(doc) { return; }
        let id: AkEntityId = doc.live.selected;
        if s.owner.index == id.index && s.owner.generation == id.generation && s.revision == doc.live.revision { return; }
        if s.owner.index == id.index && s.owner.generation == id.generation && s.stamp_last != 0 &&
            doc.live.revision >= s.stamp_first && doc.live.revision <= s.stamp_last {
            ak_land_rebase(doc,s); return;
        }
        s.stamp_first = 0; s.stamp_last = 0;
        s.forest.pick = false; s.forest.library = false;
        if s.owner.index != id.index || s.owner.generation != id.generation {
            s.tree_slot = 0; s.grass_slot = 0;
        }
        if ak_land_palette_id(doc,true,s.tree_slot).index == 0 { s.tree_slot = 0; }
        if ak_land_palette_id(doc,false,s.grass_slot).index == 0 { s.grass_slot = 0; }
        resize(&mut s.forest.files,0);
        let t: &AkTerrain = &doc.live.scene.world.entities[cast<USize>(id.index)-1].terrain;
        s.owner = id; s.revision = doc.live.revision;
        ak_land_read_base(s,t);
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
        s.domain.y = ak_land_sealevel(e,doc.live.scene.world.weather.level);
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
        ak_land_stitch_channels(t,src,edge,true);
    }

    fn ak_land_stitch_channels(t: &mut AkTerrain, src: &AkTerrain, edge: USize, height: Bool) -> Unit {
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
            if height { t.heights[b] = src.heights[a]; }
            if len(&t.paint) != 0 {
                t.paint[b] = 0;
                if len(&src.paint) != 0 { t.paint[b] = src.paint[a]; }
            }
            for j in 0..len(&t.layers) {
                if len(&t.layers[j].mask) != side*side { continue; }
                for k in 0..len(&src.layers) {
                    if src.layers[k].channel == t.layers[j].channel && len(&src.layers[k].mask) == side*side {
                        t.layers[j].mask[b] = src.layers[k].mask[a]; break;
                    }
                }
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
        let touched: Buffer<Bool> = ak_land_seams(&*doc,&mut next,changed,true);
        return ak_land_refresh(doc,move next,&touched);
    }

    fn ak_land_seams(doc: &AkDocument, next: &mut AkEditState, changed: &Buffer<USize>, height: Bool) -> Buffer<Bool> {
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
                ak_land_stitch_channels(&mut next.scene.world.entities[j].terrain,&tile,edge,height);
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
            if a.layers[i].repeats != b.layers[i].repeats || len(&a.layers[i].mask) != len(&b.layers[i].mask) ||
                len(&a.layers[i].pbr) != len(&b.layers[i].pbr) { return true; }
            for j in 0..len(&a.layers[i].mask) { if a.layers[i].mask[j] != b.layers[i].mask[j] { return true; } }
            for j in 0..len(&a.layers[i].pbr) { if a.layers[i].pbr[j] != b.layers[i].pbr[j] { return true; } }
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
            if !full {
                let shared: USize = doc.library.bindings[slot].mesh;
                for k in 0..len(&doc.library.bindings) {
                    if k != slot && doc.library.bindings[k].mesh == shared { full = true; break; }
                }
            }
            if a.streaming || b.streaming || ak_forest_present(a) || ak_forest_present(b) || a.scatter != b.scatter || a.scatter_generation != b.scatter_generation { full = true; }
            if ak_land_has_pbr(a) || ak_land_has_pbr(b) { full = true; }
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
            t.layers[index] = AkLandLayer(layer,move tile,4,buffer<U8>(0),buffer<U32>(0));
        }
        return ak_land_publish(doc,move t);
    }

    fn ak_land_reset_layer(doc: &mut AkDocument, layer: USize) -> Bool {
        if !ak_land_selected(&*doc) || layer >= 12 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut tile: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let mut layers: Buffer<AkLandLayer> = buffer<AkLandLayer>(0);
        for i in 0..len(&tile.layers) {
            if tile.layers[i].channel == layer { continue; }
            push(&mut layers,ak_land_layer_copy(&tile.layers[i]));
        }
        if len(&layers) == len(&tile.layers) { return false; }
        tile.layers = move layers;
        return ak_land_publish(doc,move tile);
    }

    fn ak_land_clone_palette(w: &mut AkWorld, owner: AkEntityId) -> Bool {
        let slot: USize = cast<USize>(owner.index)-1;
        let n: USize = len(&w.entities[slot].terrain.palette);
        for i in 0..n {
            let item: AkPlantSlot = w.entities[slot].terrain.palette[i];
            if ak_ecs_row(&*w,AkEntityId(item.index,item.generation)) == 0 { return false; }
            let path: Buffer<U8> = ak_edit_copy(&w.entities[cast<USize>(item.index)-1].mesh.mesh);
            let id: AkEntityId = ak_forest_prototype(w,owner,slice(&path,0,len(&path)));
            if id.index == 0 { return false; }
            w.entities[slot].terrain.palette[i] = AkPlantSlot(item.key,id.index,id.generation);
        }
        return true;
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
        if !ak_land_clone_palette(&mut next.scene.world,id) { return false; }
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
            let field: AkLandMaps = ak_land_sample_graph(&s.nodes,src.terrain.cells,cast<U32>(s.values[14]),domain,&src.terrain);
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
            if !ak_land_clone_palette(&mut next.scene.world,owner) { return false; }
        }
        return ak_edit_apply(doc,move next,true,false);
    }

    fn ak_land_bake(doc: &mut AkDocument, s: &AkLandStudio, populate: Bool, grid: Bool) -> Bool {
        if !ak_land_selected(&*doc) || s.revision != doc.live.revision || s.owner.index != doc.live.selected.index ||
            s.owner.generation != doc.live.selected.generation { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let seed: U32 = cast<U32>(s.values[14]);
        let cells: USize = doc.live.scene.world.entities[slot].terrain.cells;
        let field: AkLandMaps = ak_land_sample_graph(&s.nodes,cells,seed,s.domain,&doc.live.scene.world.entities[slot].terrain);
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
        let mut woods: Bool = false;
        for i in 0..len(&s.nodes) { if s.nodes[i].kind == 124 || s.nodes[i].kind == 125 { woods = true; } }
        if !populate && !woods && field.height == 0 && !layers { return ak_edit_fail(doc,"Connect Height or Layer before Apply",utf8_bytes(""),0); }
        if populate && !scatter && !vegetation { return ak_edit_fail(doc,"Connect Grass, Trees or Scatter",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut changed: Buffer<USize> = buffer<USize>(1);
        changed[0] = slot;
        let mut outputs: Buffer<AkLandMaps> = buffer<AkLandMaps>(0);
        if !populate && !grid && woods && s.page == 5 && ak_forest_same_land(s,&doc.live.scene.world.entities[slot].terrain) {
            resize(&mut next.scene.world.entities[slot].terrain.nodes,len(&s.nodes));
            for j in 0..len(&s.nodes) { next.scene.world.entities[slot].terrain.nodes[j] = s.nodes[j]; }
            if !ak_forest_bind(&mut next.scene.world,doc.live.selected,s) {
                return ak_edit_fail(doc,"Check forest ranges, connections and mesh references",utf8_bytes(""),0);
            }
            return ak_edit_apply(doc,move next,true,false);
        }
        if !populate {
            ak_land_apply_maps(&mut next.scene.world.entities[slot].terrain,s,&field,layers);
            if woods && !ak_forest_bind(&mut next.scene.world,doc.live.selected,s) {
                return ak_edit_fail(doc,"Check forest ranges, connections and mesh references",utf8_bytes(""),0);
            }
        }
        if !populate && next.scene.world.entities[slot].terrain.streaming { vegetation = false; }
        if vegetation || populate { push(&mut outputs,ak_land_masks(s,&field)); }
        if grid {
            let span: F32 = doc.live.scene.world.entities[slot].terrain.span;
            for i in 0..len(&s.adjacent) {
                let part: &AkLandNeighbor = &s.adjacent[i];
                if part.slot >= len(&doc.live.scene.world.entities) ||
                    ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[part.slot]) == 0 { return false; }
                let domain: AkVec3 = ak_geo_add(s.domain,ak_geo_scale(part.offset,1.0/span));
                let maps: AkLandMaps = ak_land_sample_graph(&s.nodes,cells,seed,domain,&doc.live.scene.world.entities[part.slot].terrain);
                for j in 0..len(&s.nodes) {
                    if ak_land_output(s.nodes[j].kind) && !maps.ready[j+1] { return false; }
                }
                if !populate {
                    ak_land_apply_maps(&mut next.scene.world.entities[part.slot].terrain,s,&maps,layers);
                    if woods {
                        let owner: AkEntityId = AkEntityId(cast<U32>(part.slot+1),next.scene.world.slots[part.slot].generation);
                        if !ak_forest_bind(&mut next.scene.world,owner,s) { return false; }
                    }
                }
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
        if vegetation || populate || (!scatter && field.height != 0) {
            for i in 0..len(&doc.live.scene.world.order) {
                let id: AkEntityId = ak_ecs_id_at(&doc.live.scene.world,i);
                let f: AkFamily = doc.live.scene.world.entities[cast<USize>(id.index)-1].family;
                if f.detail == 2 && replace[cast<USize>(f.parent.index)] { push(&mut old,id); }
            }
        }
        if !populate {
            let touched: Buffer<Bool> = ak_land_seams(&*doc,&mut next,&changed,field.height != 0);
            if len(&outputs) == 0 && len(&old) == 0 { return ak_land_refresh(doc,move next,&touched); }
            if field.height != 0 {
                for j in 0..len(&touched) { if touched[j] { ak_land_refit(&*doc,&mut next,j); } }
            }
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

    fn ak_land_height_input(s: &AkLandStudio, output: USize) -> USize {
        let height: AkLandNode = s.nodes[output-1];
        let mut order: Array<USize,192> = zero<Array<USize,192>>();
        if !ak_land_order(&s.nodes,&mut order) { return 0; }
        let mut used: Array<Bool,193> = zero<Array<Bool,193>>();
        used[output] = true;
        for i in 0..len(&s.nodes) {
            let j: USize = order[len(&s.nodes)-1-i];
            if !used[j+1] { continue; }
            let n: AkLandNode = s.nodes[j];
            if n.kind == 69 && n.amount == height.amount && n.detail == height.detail { return j+1; }
            used[n.a] = true; used[n.b] = true;
        }
        return 0;
    }

    fn ak_layer_slot(t: &AkTerrain, channel: USize) -> USize {
        for i in 0..len(&t.layers) { if t.layers[i].channel == channel { return i; } }
        return len(&t.layers);
    }

    fn ak_soil_ensure(t: &mut AkTerrain, layer: USize) -> Unit {
        if layer < 4 || layer >= 12 || ak_layer_slot(&*t,layer) != len(&t.layers) { return; }
        let mut tile: AkLandLayer = AkLandLayer(layer,buffer<U32>(16384),4,buffer<U8>(len(&t.heights)),buffer<U32>(0));
        for i in 0..16384 { tile.pixels[i] = 0x809080; }
        push(&mut t.layers,move tile);
    }

    fn ak_land_apply_maps(t: &mut AkTerrain, s: &AkLandStudio, field: &AkLandMaps, layers: Bool) -> Unit {
        ak_land_apply_output(t,s,field,layers,false);
    }

    fn ak_land_apply_output(t: &mut AkTerrain, s: &AkLandStudio, field: &AkLandMaps, layers: Bool, streamed: Bool) -> Unit {
        ak_land_base_maps(t,s,field,layers);
        for j in 0..len(&s.nodes) {
            if s.nodes[j].kind == 81 && field.ready[j+1] { t.streaming = s.nodes[j].amount > 0.0; t.seed = cast<U32>(s.nodes[j].detail); }
        }
        // A road is a world-space overlay. Never repeat the centre tile's painted streets on other chunks.
        if t.streaming && !streamed { return; }
        let side: USize = field.side; let count: USize = side*side;
        for i in 0..len(&s.nodes) {
            let node: AkLandNode = s.nodes[i]; let k: USize = node.kind;
            if !field.ready[i+1] { continue; }
            if k != 83 && k != 84 && k != 91 { continue; }
            let mut layer: USize = 0;
            let mut zone: USize = 0;
            let mut old: Buffer<F32> = buffer<F32>(0);
            if k == 91 {
                layer = cast<USize>(node.detail)-1;
                let road: USize = ak_land_find(&s.nodes,node.a,87);
                if road == 0 || field.height == 0 { continue; }
                zone = s.nodes[road-1].a;
            } else { layer = cast<USize>(node.amount)-1; }
            if k == 84 {
                resize(&mut old,count);
                for j in 0..count { old[j] = t.heights[j]; }
            }
            ak_soil_ensure(t,layer);
            let slot: USize = ak_layer_slot(&*t,layer);
            resize(&mut t.paint,count);
            for j in 0..count {
                let w: F32 = field.data[(i+1)*count+j];
                if k == 91 {
                    let ground: F32 = ak_geo_max_scalar(s.domain.y+0.6,s.nodes[field.height-1].detail);
                    t.heights[j] = ak_math_lerp(t.heights[j],ground,field.data[zone*count+j]*node.amount);
                }
                if w <= 0.0 && k != 83 { continue; }
                if k == 84 && j >= side && j+side < count && j%side != 0 && j%side+1 < side {
                    let level: F32 = 0.25*(old[j-1]+old[j+1]+old[j-side]+old[j+side]);
                    t.heights[j] = ak_math_lerp(old[j],level,w*node.detail);
                }
                if layer < 4 { t.paint[j] = ak_terrain_tint(t.paint[j],layer,w); }
                for l in 0..len(&t.layers) {
                    if t.layers[l].channel < 4 || j >= len(&t.layers[l].mask) { continue; }
                    let mut value: F32 = (1.0-w)*cast<F32>(t.layers[l].mask[j]);
                    if l == slot { value = 255.0*w; }
                    t.layers[l].mask[j] = cast<U8>(floor(value+0.5));
                }
            }
        }
    }

    fn ak_land_base_maps(t: &mut AkTerrain, s: &AkLandStudio, field: &AkLandMaps, layers: Bool) -> Unit {
        let count: USize = field.side*field.side;
        t.seed = cast<U32>(s.values[14]);
        if field.height != 0 {
            let height: AkLandNode = s.nodes[field.height-1];
            let read_height: USize = ak_land_height_input(s,field.height);
            for i in 0..count {
                let value: F32 = field.data[field.height*count+i];
                // Preserve the original precision and out-of-range elevations where a brush is transparent.
                if read_height != 0 && abs(value-field.data[read_height*count+i]) <= 0.0000001 { continue; }
                t.heights[i] = (value-0.5)*height.amount+height.detail;
            }
        }
        resize(&mut t.nodes,len(&s.nodes));
        let mut read: Bool = false;
        let mut outputs: Array<USize,4> = zero<Array<USize,4>>();
        let mut unique: Bool = true;
        for i in 0..len(&s.nodes) {
            t.nodes[i] = s.nodes[i];
            if s.nodes[i].kind == 70 { read = true; }
            if s.nodes[i].kind == 13 {
                let channel: USize = cast<USize>(s.nodes[i].detail);
                if outputs[channel] != 0 { unique = false; }
                outputs[channel] = (i+1)*count;
            }
        }
        if !layers { return; }
        resize(&mut t.paint,0); resize(&mut t.paint,count);
        // Matrix sets already contain weights. Applying tint a second time fades untouched layers.
        if read && unique && outputs[0] == 0 && outputs[1] > 0 && outputs[2] > 0 && outputs[3] > 0 {
            for j in 0..count {
                let a: F32 = field.data[outputs[1]+j];
                let b: F32 = field.data[outputs[2]+j];
                let c: F32 = field.data[outputs[3]+j];
                let mul: F32 = 255.0/ak_geo_max_scalar(1.0,a+b+c);
                let r: U32 = cast<U32>(floor(mul*a+0.5));
                let rg: U32 = cast<U32>(floor(mul*(a+b)+0.5));
                let rgb: U32 = cast<U32>(floor(mul*(a+b+c)+0.5));
                t.paint[j] = r | ((rg-r)<<8) | ((rgb-rg)<<16);
            }
            return;
        }
        for i in 0..len(&s.nodes) {
            if s.nodes[i].kind != 13 { continue; }
            for j in 0..count {
                t.paint[j] = ak_terrain_tint(t.paint[j],cast<USize>(s.nodes[i].detail),field.data[(i+1)*count+j]);
            }
        }
    }

    fn ak_land_mix_paint(a: U32, b: U32, weight: F32) -> U32 {
        let mut packed: U32 = 0;
        let mut sum: U32 = 0;
        let mut blended: F32 = 0.0;
        for i in 0..3 {
            let shift: U32 = cast<U32>(i*8);
            blended = blended+ak_math_lerp(cast<F32>((a>>shift)&255),cast<F32>((b>>shift)&255),weight);
            let total: U32 = cast<U32>(floor(blended+0.5));
            packed = packed | ((total-sum)<<shift); sum = total;
        }
        return packed;
    }

    fn ak_land_commit_stamp(doc: &mut AkDocument, s: &mut AkLandStudio, x: F32, z: F32, radius: F32, strength: F32) -> Bool {
        let before: U64 = doc.live.revision;
        if !ak_land_stamp_graph(doc,&*s,x,z,radius,strength) { return false; }
        if s.stamp_last == 0 || before < s.stamp_first || before > s.stamp_last { s.stamp_first = before; }
        s.stamp_last = doc.live.revision;
        ak_land_rebase(&*doc,s);
        return true;
    }

    // Sample all affected tiles against the same pre-click scene, then commit a single undo entry.
    fn ak_land_stamp_graph(doc: &mut AkDocument, s: &AkLandStudio, x: F32, z: F32, radius: F32, strength: F32) -> Bool {
        if !ak_land_selected(&*doc) || s.revision != doc.live.revision || s.owner.index != doc.live.selected.index ||
            s.owner.generation != doc.live.selected.generation || !is_finite(x) || !is_finite(z) ||
            !(radius > 0.0 && radius <= 8192.0) || !(strength > 0.0 && strength <= 1.0) { return false; }
        let slot: USize = cast<USize>(s.owner.index)-1;
        let span: F32 = doc.live.scene.world.entities[slot].terrain.span;
        let mut height: Bool = false; let mut layers: Bool = false;
        let mut spot: Bool = false; let mut inside: Bool = false;
        for i in 0..len(&s.nodes) {
            let n: AkLandNode = s.nodes[i];
            if n.kind == 12 { height = true; }
            if n.kind == 13 { layers = true; }
            if ak_land_spot(&s.nodes,n) { spot = true; }
        }
        if !height && !layers { return ak_edit_fail(doc,"Connect Height or Layer to stamp a graph",utf8_bytes(""),0); }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut changed: Buffer<USize> = buffer<USize>(0);
        for k in 0..len(&s.adjacent)+1 {
            let mut j: USize = slot;
            let mut offset: AkVec3 = zero<AkVec3>();
            if k > 0 {
                j = s.adjacent[k-1].slot; offset = s.adjacent[k-1].offset;
                if j >= len(&doc.live.scene.world.entities) ||
                    ak_land_edge(&doc.live.scene.world.entities[slot],&doc.live.scene.world.entities[j]) == 0 { return false; }
            }
            let u: F32 = x-offset.x; let v: F32 = z-offset.z;
            if abs(u) <= span*0.5 && abs(v) <= span*0.5 { inside = true; }
            if abs(u) >= span*0.5+radius || abs(v) >= span*0.5+radius { continue; }
            let src: &AkTerrain = &doc.live.scene.world.entities[j].terrain;
            let scale: F32 = cast<F32>(src.cells)/span;
            let stamp: AkVec3 = AkVec3((u+span*0.5)*scale,radius*scale,(v+span*0.5)*scale);
            let domain: AkVec3 = ak_geo_add(s.domain,ak_geo_scale(offset,1.0/span));
            let field: AkLandMaps = ak_land_sample_stamp(&s.nodes,src.cells,cast<U32>(s.values[14]),domain,src,stamp,s.values[2],s.square);
            for i in 0..len(&s.nodes) {
                if (s.nodes[i].kind == 12 || s.nodes[i].kind == 13) && !field.ready[i+1] {
                    return ak_edit_fail(doc,"Connect Height and Layer outputs before stamping",utf8_bytes(""),0);
                }
            }
            let mut result: AkTerrain = zero<AkTerrain>();
            resize(&mut result.heights,len(&src.heights));
            if height { for i in 0..len(&src.heights) { result.heights[i] = src.heights[i]; } }
            ak_land_apply_maps(&mut result,s,&field,layers);
            let dst: &mut AkTerrain = &mut next.scene.world.entities[j].terrain;
            let mut dirty: Bool = false;
            for i in 0..len(&src.heights) {
                let dx: F32 = cast<F32>(i%field.side)-stamp.x;
                let dz: F32 = cast<F32>(i/field.side)-stamp.z;
                let distance: F32 = ak_land_stamp_distance(dx,dz,s.square)/stamp.y;
                if distance >= 1.0 { continue; }
                let mut weight: F32 = strength;
                if !spot { weight = weight*ak_land_falloff(distance,s.values[2]); }
                if height {
                    let value: F32 = ak_math_lerp(src.heights[i],result.heights[i],weight);
                    if abs(value-src.heights[i]) > 0.000001 { dst.heights[i] = value; dirty = true; }
                }
                if layers {
                    let mut old: U32 = 0;
                    if len(&src.paint) != 0 { old = src.paint[i]; }
                    let value: U32 = ak_land_mix_paint(old,result.paint[i],weight);
                    if value != old {
                        if len(&dst.paint) == 0 { resize(&mut dst.paint,len(&src.heights)); }
                        dst.paint[i] = value; dirty = true;
                    }
                }
            }
            if dirty { push(&mut changed,j); }
        }
        if !inside { return ak_edit_fail(doc,"Click the selected tile or a neighbor",utf8_bytes(""),0); }
        if len(&changed) == 0 { return ak_edit_fail(doc,"No change here. Check the mask or increase radius",utf8_bytes(""),0); }
        let touched: Buffer<Bool> = ak_land_seams(&*doc,&mut next,&changed,height);
        return ak_land_refresh(doc,move next,&touched);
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
            if ak_land_distribute_slot(&mut next.scene.world,e,&e.terrain,doc.live.selected,doc.next+1,band,&maps,0,&s.stamps,ak_land_palette_slot(s)) == 0 { return false; }
        } else {
            let tx: AkEulerTransform = e.transform.value;
            let q: AkQuat = ak_transform_quat_from_euler(tx.rotation);
            let inv: AkQuat = AkQuat(-q.x,-q.y,-q.z,q.w);
            let choice: AkEntityId = ak_land_palette_id(&*doc,s.trees,ak_land_palette_slot(s));
            if ak_land_palette_slot(s) != 0 && choice.index == 0 { return false; }
            let mut removed: USize = 0;
            let count: USize = len(&doc.live.scene.world.order);
            for row in 0..count {
                let id: U32 = doc.live.scene.world.order[count-1-row];
                let index: USize = cast<USize>(id)-1;
                let p: &AkEntity = &doc.live.scene.world.entities[index];
                if choice.index != 0 {
                    if p.family.detail < 4 || s.trees != (p.family.detail == 5) ||
                        !ak_edit_equal(&doc.live.scene.world.entities[cast<USize>(choice.index)-1].mesh.mesh,slice(&p.mesh.mesh,0,len(&p.mesh.mesh))) { continue; }
                } else {
                    let kind: U32 = ak_mesh_kind(slice(&p.mesh.mesh,0,len(&p.mesh.mesh)));
                    if (kind != 8 && kind != 9) || s.trees != (kind == 9) { continue; }
                }
                if p.family.children != 0 ||
                    len(&p.behaviours) != 0 || len(&p.prefab) != 0 || p.family.detail == 0 || p.family.detail == 3 || p.family.parent.index != doc.live.selected.index { continue; }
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
        if !s.erase { return ak_land_paint_commit(doc,move next,s.trees,ak_land_palette_slot(s)); }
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
        if ak_scene_equals(input,cmd,utf8_bytes("player")) {
            ak_scene_skip_space(input,&mut cursor);
            return cursor.valid && cursor.next == len(input) && ak_land_player(doc,x,z);
        }
        let radius: F32 = ak_scene_f32(input,&mut cursor);
        let amount: F32 = ak_scene_f32(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        return cursor.valid && cursor.next == len(input) && kind != 0 && ak_land_sculpt(doc,kind,x,z,radius,amount);
    }
}
