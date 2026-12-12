module ak.editor.land
import ak.editor.graph

native {
    record AkLandTools repr(C) { open: Bool; brush: U32; radius: F32; strength: F32; }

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
                if (plant.components & U32(80)) != 16 { continue; }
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
        return ak_edit_apply(doc,move next,true,false);
    }

    record AkPlantBand repr(C) { trees: Bool; count: USize; seed: U32; slope: F32; low: F32; high: F32; small: F32; large: F32; }

    fn ak_land_scatter(doc: &mut AkDocument, config: AkPlantBand) -> Bool {
        if !ak_land_selected(&*doc) || config.count == 0 || config.count > 4096 ||
            !(config.slope >= 0.0 && config.slope <= 90.0) || !(config.low <= config.high) ||
            !(config.small >= 0.01 && config.large >= config.small && config.large <= 100.0) { return false; }
        let terrain: USize = cast<USize>(doc.live.selected.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        let mut placed: USize = 0;
        {
            let e: &AkEntity = &doc.live.scene.world.entities[terrain];
            let t: &AkTerrain = &e.terrain;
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
                    let x: F32 = (cast<F32>(col)+ak_shader_hash(col,row,salt))*step-t.span*0.5;
                    let z: F32 = (cast<F32>(row)+ak_shader_hash(row,col,salt ^ U32(71)))*step-t.span*0.5;
                    let hit: AkTerrainPoint = ak_terrain_sample(t,x,z);
                    if !hit.hit || hit.p.y < config.low || hit.p.y > config.high { continue; }
                    let normal: AkVec3 = ak_geo_normalize(ak_geo_rotate(q,AkVec3(ak_math_safe_divide(hit.n.x,tx.scale.x,0.0,0.00001),
                        ak_math_safe_divide(hit.n.y,tx.scale.y,0.0,0.00001),ak_math_safe_divide(hit.n.z,tx.scale.z,0.0,0.00001))),zero<AkVec3>());
                    if normal.y < limit { continue; }
                    let p: AkVec3 = ak_geo_rotate(q,AkVec3(x*tx.scale.x,hit.p.y*tx.scale.y,z*tx.scale.z));
                    let mut clear: Bool = true;
                    for k in 0..len(&selected) {
                        let dx: F32 = p.x-selected[k].x;
                        let dz: F32 = p.z-selected[k].z;
                        if dx*dx+dz*dz < separation*separation { clear = false; break; }
                    }
                    if !clear { continue; }
                    push(&mut selected,p);
                    let mut label: Buffer<U8> = ak_text_copy(utf8_bytes(name));
                    push(&mut label,U8(95));
                    ak_text_unsigned(&mut label,doc.next+1);
                    push(&mut label,U8(95));
                    ak_text_unsigned(&mut label,cast<U64>(placed+1));
                    let id: AkEntityId = ak_ecs_create(&mut next.scene.world,move label);
                    if id.index == 0 { return false; }
                    let plant: &mut AkEntity = &mut next.scene.world.entities[cast<USize>(id.index)-1];
                    let size: F32 = config.small+ak_shader_hash(col,row,salt ^ U32(781))*(config.large-config.small);
                    let angle: F32 = ak_shader_hash(row,col,salt ^ U32(841))*360.0;
                    let tone: F32 = 0.65+floor(ak_shader_hash(col,row,salt ^ U32(32))*4.0)*0.16;
                    let mut color: AkVec3 = AkVec3(0.23,0.47,0.058);
                    if config.trees { color = AkVec3(0.048,0.224,0.085); }
                    ak_land_mesh(plant,ak_world_add_offset(origin,p,1024.0),mesh,AkVec3(size,size,size),ak_geo_scale(color,tone));
                    let mut pose: AkEulerTransform = plant.transform.value;
                    pose.rotation.y = angle;
                    ak_ecs_set_transform(plant,pose);
                    placed = placed+1;
                }
            }
        }
        if placed == 0 { return ak_edit_fail(doc,"No suitable terrain in elevation and slope range",utf8_bytes(""),0); }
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
