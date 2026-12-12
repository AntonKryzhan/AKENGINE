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
        return ak_edit_apply(doc,move next,true,false);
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
