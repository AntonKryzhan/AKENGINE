module ak.worldprobe
import ak.editor.interaction

native {
    fn report(text: Utf8, value: U64) -> Unit {
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes(text));
        ak_text_unsigned(&mut out,value); push(&mut out,U8(10));
        os_console(slice(&out,0,len(&out)),false);
    }

    record AkProbeGridEdge repr(C) { a: USize; b: USize; paired: Bool; }

    fn check_patch(patch: &AkTerrainPatch, side: USize, indices: &Buffer<U32>, level: USize) -> Bool {
        let start: USize = patch.first[level];
        let count: USize = patch.count[level];
        if count == 0 || count%3 != 0 || start+count > len(indices) { return false; }
        let mut edges: Buffer<AkProbeGridEdge> = buffer<AkProbeGridEdge>(count+1);
        let mut perimeter: USize = 0;
        let mut pending: USize = 0;
        let mut area: I32 = 0;
        for i in 0..count/3 {
            let at: USize = start+3*i;
            for k in 0..3 {
                let a: USize = cast<USize>(indices[at+k]);
                let b: USize = cast<USize>(indices[at+(k+1)%3]);
                let ax: USize = a%side; let az: USize = a/side;
                let bx: USize = b%side; let bz: USize = b/side;
                if ax < patch.x || az < patch.z || ax > patch.x+patch.width || az > patch.z+patch.height { return false; }
                if k == 0 {
                    let c: USize = cast<USize>(indices[at+2]);
                    let dx: I32 = cast<I32>(bx)-cast<I32>(ax);
                    let dz: I32 = cast<I32>(bz)-cast<I32>(az);
                    let twice: I32 = dz*(cast<I32>(c%side)-cast<I32>(ax))-dx*(cast<I32>(c/side)-cast<I32>(az));
                    if twice <= 0 { return false; }
                    area = area+twice;
                }
                // Unit perimeter edges across all levels make any mixed pair
                // compatible. Every interior edge must occur in both directions.
                if ax == bx && (ax == patch.x || ax == patch.x+patch.width) {
                    if az+1 != bz && bz+1 != az { return false; }
                    perimeter = perimeter+1;
                } else if az == bz && (az == patch.z || az == patch.z+patch.height) {
                    if ax+1 != bx && bx+1 != ax { return false; }
                    perimeter = perimeter+1;
                } else {
                    let mut key: USize = a*65537+b;
                    if b < a { key = b*65537+a; }
                    let mut pos: USize = key%len(&edges);
                    while edges[pos].a != edges[pos].b && !(edges[pos].a == b && edges[pos].b == a) &&
                        !(edges[pos].a == a && edges[pos].b == b) { pos = (pos+1)%len(&edges); }
                    if edges[pos].a == edges[pos].b {
                        edges[pos] = AkProbeGridEdge(a,b,false); pending = pending+1;
                    } else {
                        if edges[pos].paired || edges[pos].a != b { return false; }
                        edges[pos].paired = true; pending = pending-1;
                    }
                }
            }
        }
        return pending == 0 && perimeter == 2*(patch.width+patch.height) && area == cast<I32>(2*patch.width*patch.height);
    }

    fn check_grid(cells: USize) -> Bool {
        let mut t: AkTerrain = ak_terrain_generate(cells,4096.0,0.0,17);
        let side: USize = cells+1;
        if cells >= 32 { t.heights[15*side+13] = 87.0; }
        let m: AkMesh = ak_mesh_terrain(&t);
        let across: USize = (cells+63)/64;
        if len(&m.patches) != across*across || len(&m.vertices) != side*side || len(&m.indices) != cells*cells*6 { return false; }
        if cells >= 32 && (len(&m.levels) != 5 || m.patches[0].errors[1] < 87.0) { return false; }
        let mut block: USize = 0;
        let mut cursor: Array<USize,6> = zero<Array<USize,6>>();
        for k in 0..len(&m.patches) {
            let p: &AkTerrainPatch = &m.patches[k];
            if p.begin_block != block || p.first[0] != cursor[0] || p.count[0] != 6*p.width*p.height { return false; }
            if k != 0 && p.errors[1] > 0.0001 { return false; }
            if !check_patch(p,side,&m.indices,0) { return false; }
            for j in p.begin_block..p.end_block {
                let b: AkTerrainBlock = m.blocks[j];
                if b.first != cursor[0] || b.count == 0 || b.count > 384 || b.count%6 != 0 { return false; }
                for n in b.first..b.first+b.count {
                    let v: AkVec3 = m.vertices[cast<USize>(m.indices[n])].position;
                    if !ak_geo_contains(b.bounds,v) || !ak_geo_contains(p.bounds,v) { return false; }
                }
                cursor[0] = cursor[0]+b.count;
            }
            block = p.end_block;
            for n in 0..len(&m.levels) {
                let l: USize = n+1;
                if p.first[l] != cursor[l] || p.count[l] >= p.count[n] ||
                    p.errors[l] < p.errors[n] || p.errors[l] > m.levels[n].error { return false; }
                if !check_patch(p,side,&m.levels[n].indices,l) { return false; }
                cursor[l] = cursor[l]+p.count[l];
            }
        }
        for i in 0..len(&m.levels) {
            if cursor[i+1] != len(&m.levels[i].indices) { return false; }
        }
        return cursor[0] == len(&m.indices) && block == len(&m.blocks);
    }

    fn check_terrain_lods() -> Bool {
        let sizes: Array<USize,9> = array<Array<USize,9>>(4,7,17,32,64,65,127,129,256);
        for i in 0..len(&sizes) {
            if !check_grid(sizes[i]) { report("Terrain failure at grid size ",cast<U64>(sizes[i])); return false; }
        }
        os_console(utf8_bytes("Terrain levels 0-5, mixed seams, topology, block coverage and local errors passed\n"),false);
        return true;
    }

    fn check_tree(m: &AkMesh, budget: USize) -> Bool {
        if len(&m.indices) < 3 || len(&m.indices) > budget*3 || !ak_geo_valid_aabb(m.bounds) || len(&m.levels) != 2 { return false; }
        for i in 0..len(&m.vertices) {
            let v: AkMeshVertex = m.vertices[i];
            if !ak_geo_vec_finite(v.position) || !ak_geo_vec_finite(v.normal) || v.u < 0.0 || v.u > 1.0 || v.v < 0.0 || v.v > 1.0 { return false; }
        }
        for j in 0..len(&m.indices) { if cast<USize>(m.indices[j]) >= len(&m.vertices) { return false; } }
        for i in 0..2 {
            if len(&m.levels[i].indices) == 0 || len(&m.levels[i].indices) >= len(&m.indices) { return false; }
            for j in 0..len(&m.levels[i].indices) {
                if cast<USize>(m.levels[i].indices[j]) >= len(&m.vertices) { return false; }
            }
        }
        return true;
    }

    fn check_rules() -> I32 {
        let mut s: AkLandStudio = zero<AkLandStudio>(); ak_land_init(&mut s);
        s.base.cells = 32; s.base.span = 64.0;
        resize(&mut s.base.heights,1089); resize(&mut s.base.paint,1089);
        let height: USize = ak_recipe_node(&mut s,69,0,0,128.0,0.0,0,0);
        let h: USize = ak_recipe_node(&mut s,12,height,0,128.0,0.0,1,0);
        let water: USize = ak_recipe_node(&mut s,71,h,0,-5.0,5.0,2,0);
        let slope: USize = ak_recipe_node(&mut s,72,water,0,0.0,16.0,3,0);
        let gate: USize = ak_recipe_node(&mut s,73,slope,0,1.0,0.5,4,0);
        let space: USize = ak_recipe_node(&mut s,74,gate,0,3.5,711.0,4,1);
        let size: USize = ak_recipe_node(&mut s,75,space,0,0.8,1.3,5,1);
        let yaw: USize = ak_recipe_node(&mut s,76,size,0,12.0,50.0,6,1);
        let asset: USize = ak_recipe_node(&mut s,96,0,0,3.0,1.0,5,0);
        let scatter: USize = ak_recipe_node(&mut s,79,yaw,asset,0.1,144.0,7,0);
        let read: USize = ak_recipe_node(&mut s,70,0,0,1.0,0.0,0,1);
        for i in 0..12 {
            if i > 3 { ak_soil_ensure(&mut s.base,i); }
            for j in 0..1089 {
                if i <= 3 { s.base.paint[j] = ak_terrain_tint(0,i,1.0); }
                else { s.base.layers[i-4].mask[j] = 255; }
            }
            s.nodes[gate-1].amount = cast<F32>(i+1); s.nodes[read-1].detail = cast<F32>(i);
            let m: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,s.domain,&s.base);
            if !m.ready[scatter] || m.data[gate*1089+544] < 0.99 || m.data[read*1089+544] < 0.99 { return 40; }
            if i > 3 { for j in 0..1089 { s.base.layers[i-4].mask[j] = 0; } }
        }
        let blank: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,s.domain,&s.base);
        if blank.data[gate*1089+544] > 0.0 { return 41; }
        for j in 0..1089 {
            s.base.layers[7].mask[j] = 255;
            s.base.heights[j] = cast<F32>(j%33)-16.0;
        }
        let steep: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,s.domain,&s.base);
        if steep.data[water*1089+544] != 1.0 || steep.data[slope*1089+544] > 0.0 || steep.data[water*1089+528] != 0.0 { return 42; }
        for j in 0..1089 { s.base.heights[j] = 0.0; }
        let drowned: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,AkVec3(0.0,12.0,0.0),&s.base);
        if drowned.data[water*1089+544] != 0.0 { return 43; }
        let mut all: Buffer<AkVec3> = buffer<AkVec3>(0);
        for tile in 0..3 {
            let d: AkVec3 = AkVec3(cast<F32>(tile)-1.0,0.0,0.0);
            let m: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,d,&s.base);
            ak_world_layout(&mut s.points,&s.nodes,&m,d,64.0,17);
            if len(&s.points) < 120 { return 44; }
            for i in 0..len(&s.points) {
                let p: AkGrovePoint = s.points[i];
                if p.angle < 12.0 || p.angle > 50.0 || p.scale.x < 0.8 || p.scale.x > 1.3 { return 45; }
                let pos: AkVec3 = AkVec3(d.x*64.0+p.p.x,0.0,p.p.z);
                for j in 0..len(&all) { if ak_geo_length(ak_geo_subtract(pos,all[j])) < 3.4999 { return 46; } }
                push(&mut all,pos);
            }
        }
        report("Sites across three tiles with 3.5 m gap ",cast<U64>(len(&all)));
        let a: USize = ak_recipe_node(&mut s,93,0,0,-24.0,0.0,0,2);
        let b: USize = ak_recipe_node(&mut s,93,0,0,76.0,0.0,1,2);
        let line: USize = ak_recipe_node(&mut s,117,a,b,5.0,0.8,2,2);
        let road: USize = ak_recipe_node(&mut s,84,line,0,2.0,0.5,3,2);
        let route: USize = ak_recipe_node(&mut s,47,height,0,0.5,0.5,0,3);
        let path: USize = ak_recipe_node(&mut s,60,route,height,6.0,0.55,1,3);
        let pin: USize = ak_recipe_node(&mut s,93,0,0,32.0,11.0,3,3);
        let house: USize = ak_recipe_node(&mut s,118,pin,asset,40.0,3.0,4,3);
        let left: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,s.domain,&s.base);
        let right: AkLandMaps = ak_land_sample_graph(&s.nodes,32,17,AkVec3(1.0,0.0,0.0),&s.base);
        if !left.ready[house] || !left.ready[path] || left.data[road*1089+544] <= 0.99 { return 47; }
        let mut sum: F32 = 0.0;
        for j in 0..1089 { sum = sum+left.data[path*1089+j]; }
        if sum < 16.0 { return 48; }
        for j in 0..33 { if left.data[road*1089+j*33+32] != right.data[road*1089+j*33] { return 49; } }
        ak_world_layout(&mut s.points,&s.nodes,&left,s.domain,64.0,17);
        for i in 0..len(&s.points) { if s.points[i].lot != 0.0 { return 50; } }
        ak_world_layout(&mut s.points,&s.nodes,&right,AkVec3(1.0,0.0,0.0),64.0,17);
        if len(&s.points) == 0 || s.points[0].lot != 6.0 || s.points[0].p.x != -32.0 { return 51; }
        for i in 1..len(&s.points) { if s.points[i].lot > 0.0 { return 52; } }
        ak_recipe_node(&mut s,53,space,0,0.0,26.0,5,3);
        ak_recipe_node(&mut s,54,space,0,0.0,26.0,6,3);
        ak_recipe_node(&mut s,14,space,0,0.0,26.0,7,3);
        ak_land_preview(&mut s);
        let mut counts: Array<USize,2> = zero<Array<USize,2>>();
        for i in 0..len(&s.points) {
            if s.points[i].asset == 201 { counts[0] = counts[0]+1; }
            if s.points[i].asset == 205 { counts[1] = counts[1]+1; }
        }
        if counts[1] == 0 || counts[0] != counts[1]*2 { return 53; }
        if ak_land_link(&mut s,scatter,gate,0) || ak_land_link(&mut s,asset,gate,0) { return 54; }
        os_console(utf8_bytes("Paint 1-12, elevation, water, slope, Route, Pathfind, road seam, manual pin, legacy scatter, grass, trees passed\n"),false);
        return 0;
    }

    fn save_ui(app: &AkEditor, name: Utf8) -> Bool {
        let mut canvas: AkCanvas = ak_canvas_new();
        if !ak_frame_resize(&mut canvas.frame,1536,900) { return false; }
        ak_land_nodes_draw(&mut canvas,app,AkRect(0,0,1536,900));
        return ak_raster_save(&canvas.frame,utf8_bytes(name)) == 0;
    }

    fn area_object(w: &mut AkWorld, cell: I64, kind: U32, mesh: Utf8) -> AkEntityId {
        let id: AkEntityId = ak_ecs_create(w,buffer<U8>(0));
        let e: &mut AkEntity = &mut w.entities[cast<USize>(id.index)-1];
        ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
        ak_ecs_set_position(e,AkWorldPosition(AkWorldCell(cell,0,0),0.0,0.0,0.0),true);
        if kind != 0 { e.region = AkRegionSource(kind,0,0,1,80.0,8.0,64); }
        if len(utf8_bytes(mesh)) != 0 {
            ak_ecs_set_mesh(e,AkEntityMesh(ak_text_copy(utf8_bytes(mesh)),ak_text_copy(utf8_bytes("builtin:default"))));
        }
        return id;
    }

    fn check_area_stream() -> I32 {
        let mut w: AkWorld = zero<AkWorld>();
        let a: AkEntityId = area_object(&mut w,-20,1,"");
        let b: AkEntityId = area_object(&mut w,20,3,"");
        w.entities[1].region.priority = 128;
        area_object(&mut w,40,2,"");
        area_object(&mut w,0,0,"builtin:cube");
        area_object(&mut w,-20,0,"builtin:pine");
        area_object(&mut w,20,0,"builtin:cube");
        area_object(&mut w,40,0,"asset:missing-never-request.obj");
        if !ak_tree_build(&mut w) || len(&w.regions) != 3 || w.regions[0] != b.index { return 70; }
        let eye: AkWorldPosition = zero<AkWorldPosition>();
        let settings: AkProjectSettings = ak_settings_default();
        let source: AkAssetSource = ak_asset_source_open(utf8_bytes(""),utf8_bytes(""));
        let mut s: AkResidency = ak_residency_create(&w,&settings);
        s.grid.config.activate_limit = 2; s.grid.config.evict_limit = 1;
        ak_residency_update(&mut s,&source,&w,eye,true);
        if !s.grid.stats.limited || s.grid.stats.activated != 2 || s.grid.stats.origins != 2 ||
            s.library.bindings[3].mesh == 0 || s.library.bindings[5].mesh == 0 || s.library.bindings[4].mesh != 0 { return 71; }
        ak_residency_drain(&mut s,&source,&w,eye);
        if s.issue.status != 0 || s.grid.stats.active != 3 || len(&s.bound) != 3 ||
            s.library.bindings[4].mesh == 0 || s.library.bindings[6].mesh != 0 || s.stream.stats.failed != 0 { return 72; }
        if ak_residency_update(&mut s,&source,&w,eye,true) { return 73; }
        w.entities[1].position.value.cell.x = -20;
        ak_residency_drain(&mut s,&source,&w,eye);
        if s.grid.stats.active != 2 || s.grid.stats.shared != 1 || s.library.bindings[5].mesh != 0 { return 74; }
        w.entities[0].position.value.cell.x = -19;
        ak_residency_drain(&mut s,&source,&w,eye);
        if s.grid.stats.shared != 0 || s.library.bindings[4].mesh == 0 || s.grid.stats.active != 2 { return 75; }
        if !ak_ecs_destroy(&mut w,b) { return 76; }
        let next: AkEntityId = area_object(&mut w,40,0,"");
        if next.index != b.index || next.generation == b.generation { return 77; }
        ak_residency_drain(&mut s,&source,&w,eye);
        if s.grid.stats.origins != 1 || s.grid.stats.retained != 1 || s.grid.stats.active != 1 { return 78; }
        if !ak_ecs_destroy(&mut w,a) { return 79; }
        ak_residency_drain(&mut s,&source,&w,eye);
        if s.grid.stats.origins != 0 || len(&s.grid.live) != 1 || s.issue.status != 0 { return 80; }
        return 0;
    }

    fn check_area_budget() -> I32 {
        let mut w: AkWorld = zero<AkWorld>();
        for i in 0..8 {
            area_object(&mut w,cast<I64>(i)*27-100,1,"");
            w.entities[i].region = AkRegionSource(1,10,12,13,50.0,0.0,cast<U32>(i));
        }
        for i in 0..240 { area_object(&mut w,cast<I64>(i)-120,0,"builtin:cube"); }
        if !ak_tree_build(&mut w) { return 81; }
        let mut grid: AkWorldPartition = ak_partition_create(AkPartitionConfig(1024.0,1,2,3,7,9));
        ak_partition_sync(&mut grid,&w);
        let mut eye: AkWorldPosition = zero<AkWorldPosition>();
        eye.cell.x = 1000;
        for pass in 0..3 {
            ak_partition_sources(&mut grid,&w);
            let mut steps: U64 = 0;
            while ak_partition_update(&mut grid,eye,steps) {
                steps = steps+1;
                if steps > 40 || grid.stats.activated > 7 || grid.stats.evicted > 9 { return 82; }
                for j in 0..len(&grid.live) {
                    let k: USize = grid.live[j];
                    if j > 0 && ak_partition_before(&grid.cells[k],&grid.cells[grid.live[j-1]]) { return 83; }
                    grid.cells[k].ready = true;
                }
            }
            ak_partition_summary(&mut grid);
            if pass == 1 {
                if len(&grid.live) != 0 { return 84; }
            } else if len(&grid.live) != 200 || grid.stats.active != 168 || grid.stats.resident != 32 ||
                grid.stats.shared != 0 || grid.stats.queued != 0 { return 85; }
            for i in 0..8 {
                if pass == 0 { w.entities[i].position.value.cell.x = 2000; }
                else { w.entities[i].position.value.cell.x = cast<I64>(i)*27-100; }
            }
        }
        return 0;
    }

    fn check_area_records() -> Bool {
        let mut file: Buffer<U8> = ak_text_copy(utf8_bytes("AKSCENE 39\nentity 57 4 \"Source\" 0 0 0 0 0 0 1 1 1\n"));
        let start: USize = len(&file);
        let valid: Slice<U8> = utf8_bytes("region 57 4 3 0 2 4 20 1 255\n");
        ak_text_append(&mut file,valid);
        let good: AkSceneLoad = ak_scene_parse(slice(&file,0,len(&file)));
        if good.status != 0 || len(&good.scene.world.regions) != 1 || good.scene.world.regions[0] != 1 { return false; }
        ak_text_append(&mut file,valid);
        let duplicate: AkSceneLoad = ak_scene_parse(slice(&file,0,len(&file)));
        if duplicate.status == 0 { return false; }
        let bad: Array<Utf8,6> = array<Array<Utf8,6>>("region 57 3 3 0 2 4 20 1 255","region 57 4 5 0 2 4 20 1 255",
            "region 57 4 3 -1 2 4 20 1 255","region 57 4 3 3 2 4 20 1 255","region 57 4 3 0 2 4 20 1 256","region 57 4 3 0 2 4 20 1");
        for i in 0..6 {
            resize(&mut file,start);
            ak_text_append(&mut file,utf8_bytes(bad[i]));
            let invalid: AkSceneLoad = ak_scene_parse(slice(&file,0,len(&file)));
            if invalid.status == 0 { return false; }
        }
        return true;
    }

    fn check_area_play() -> I32 {
        let mut doc: AkDocument = zero<AkDocument>();
        let pos: AkWorldPosition = ak_world_make(20480.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut doc,false) || !ak_edit_create(&mut doc,2,pos,utf8_bytes("builtin:cube")) { return 86; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        doc.live.scene.world.entities[slot].region = ak_region_default(3);
        if !ak_tree_build(&mut doc.live.scene.world) { return 87; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&doc.live.scene,&mut encoded) != 0 { return 88; }
        let load_: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        if load_.status != 0 || len(&load_.scene.world.regions) != 1 { return 89; }
        let mut play: AkPlaySession = zero<AkPlaySession>();
        if !ak_play_start(&mut play,&mut doc) || len(&play.original_assets) != 1 ||
            play.resident.grid.stats.origins != 1 || doc.library.bindings[slot].mesh == 0 ||
            !ak_play_advance(&mut play,&mut doc,zero<AkCharacterInput>()) || !ak_play_stop(&mut play,&mut doc,false) { return 90; }
        let mut restored: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&doc.live.scene,&mut restored) != 0 ||
            !ak_text_equal(slice(&encoded,0,len(&encoded)),slice(&restored,0,len(&restored))) ||
            len(&play.original_assets) != 0 || doc.library.bindings[slot].mesh == 0 { return 91; }
        return 0;
    }

    fn main() -> I32 {
        let stream: I32 = check_area_stream();
        if stream != 0 { return stream; }
        let budget: I32 = check_area_budget();
        if budget != 0 { return budget; }
        if !check_area_records() { return 92; }
        let play_area: I32 = check_area_play();
        if play_area != 0 { return play_area; }
        if !check_terrain_lods() { return 66; }
        let result: I32 = check_rules();
        if result != 0 { return result; }
        let mut app: AkEditor = zero<AkEditor>();
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_edit_create(&mut app.doc,2,origin,utf8_bytes("builtin:cube")) { return 1; }
        if !ak_land_create(&mut app.doc,origin,64.0,32,5.0,17) { return 2; }
        let root: USize = cast<USize>(app.doc.live.selected.index)-1;
        ak_land_preset(&app.doc,&mut app.terrain);
        if !ak_land_add_node(&mut app.terrain,77,220,0) || !ak_grove_next(&mut app) { return 60; }
        let ref_: USize = app.terrain.selected;
        if app.terrain.nodes[ref_-1].amount < 1.0 || app.terrain.nodes[ref_-1].detail < 1.0 { return 61; }
        let mut bindings: AkMeshLibrary = ak_mesh_library();
        resize(&mut bindings.bindings,len(&app.doc.library.bindings));
        for j in 0..len(&bindings.bindings) { bindings.bindings[j] = app.doc.library.bindings[j]; }
        let mut check: AkTerrain = zero<AkTerrain>();
        push(&mut check.nodes,app.terrain.nodes[ref_-1]);
        ak_ground_assets(&mut bindings,&app.doc.live.scene.world,&check);
        if bindings.ground.assets[1].mesh != 3 { return 62; }
        check.nodes[0].detail = check.nodes[0].detail+1.0;
        bindings.ground = zero<AkGroundField>();
        ak_ground_assets(&mut bindings,&app.doc.live.scene.world,&check);
        if bindings.ground.assets[1].mesh != 0 { return 63; }
        os_console(utf8_bytes("Static Mesh ref, stale generation rejection passed\n"),false);
        let vp: AkRect = AkRect(0,0,1536,900);
        app.terrain.page = 4; app.land.open = true;
        let town: AkRect = ak_grove_tab(vp,5);
        if !ak_land_click(&mut app,vp,town.x+3,town.y+3,1) || app.terrain.category != 6 { return 55; }
        if !save_ui(&app,"Town.bmp") { return 56; }
        let city: USize = app.terrain.selected;
        if app.terrain.preview.height != 2 || !app.terrain.preview.ready[city] { return 3; }
        report("City preview sites ",cast<U64>(len(&app.terrain.points)));
        let mut buildings: USize = 0;
        let dist: AkDistrict = ak_district(&app.terrain.nodes,city,17);
        for i in 0..len(&app.terrain.points) {
            let p: AkGrovePoint = app.terrain.points[i];
            if p.lot == 0.0 { continue; }
            buildings = buildings+1;
            if ak_street_distance(dist,p.p.x,p.p.z) < p.lot*0.49 { return 4; }
            for j in 0..i {
                let q: AkGrovePoint = app.terrain.points[j];
                if q.lot > 0.0 && ak_geo_length(ak_geo_subtract(q.p,p.p)) < p.lot*0.99 { return 5; }
            }
        }
        if buildings < 1 { return 6; }
        report("Buildings ",cast<U64>(buildings));
        if !ak_land_graph_file(&mut app.terrain,utf8_bytes("Town.akgraph"),true) { return 7; }
        let mut receiver: AkLandStudio = zero<AkLandStudio>(); ak_land_init(&mut receiver);
        if !ak_land_graph_file(&mut receiver,utf8_bytes("Town.akgraph"),false) || len(&receiver.nodes) != len(&app.terrain.nodes) { return 57; }
        if !ak_land_bake(&mut app.doc,&app.terrain,false,false) { return 8; }
        if !ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,origin,true) { return 9; }
        report("City objects ",cast<U64>(len(&app.doc.library.ground.tiles[0].objects)));
        if !app.doc.library.ground.active || len(&app.doc.library.ground.tiles[0].objects) == 0 { return 10; }
        ak_land_rebase(&app.doc,&mut app.terrain);
        ak_recipe_world(&mut app.terrain,false);
        if !ak_land_graph_file(&mut app.terrain,utf8_bytes("Forest.akgraph"),true) { return 11; }
        let scatter: USize = app.terrain.selected;
        for i in 0..6 {
            if !ak_recipe_species(&mut app.terrain,i) { return 12; }
            if !check_tree(&app.terrain.tree,6400) || len(&app.terrain.image) != 50176 { return 13; }
            report("Species triangles ",cast<U64>(len(&app.terrain.tree.indices)/3));
            if i == 0 && !ak_species_file(&mut app.terrain,utf8_bytes("Oak.akgraph"),true) { return 14; }
            if !ak_land_history(&mut app.terrain,false) || app.terrain.tree_id != 0 { return 15; }
        }
        if !ak_land_history(&mut app.terrain,true) || !ak_land_history(&mut app.terrain,false) { return 16; }
        if !ak_species_file(&mut app.terrain,utf8_bytes("Oak.akgraph"),false) { return 17; }
        let tree: USize = app.terrain.tree_id;
        let menu: AkRect = ak_grove_tab(vp,3);
        ak_land_nodes_press(&mut app,vp,menu.x+1,menu.y+1,1);
        if app.terrain.category != 8 { return 58; }
        ak_land_fit(&mut app.terrain,vp);
        let r: AkRect = ak_grove_window(ak_land_board(vp));
        ak_land_nodes_press(&mut app,vp,r.x+10,r.y+20,1);
        ak_land_nodes_motion(&mut app,vp,r.x+58,r.y+20,true);
        if app.terrain.yaw == 0.0 || !save_ui(&app,"Oak.bmp") { return 59; }
        if tree == 0 || !ak_land_link(&mut app.terrain,tree,scatter,1) { return 18; }
        let mut recipe: AkSpecies = ak_grove_species(&app.terrain.nodes,tree);
        recipe.bark = 12; recipe.leaf = 12;
        let mut layers: AkTerrain = zero<AkTerrain>();
        ak_soil_ensure(&mut layers,11);
        layers.layers[0].pixels[0] = 0x00663f02;
        resize(&mut layers.layers[0].pbr,49152);
        layers.layers[0].pbr[0] = 0xfffcea87;
        let atlas: Buffer<U32> = ak_grove_atlas(&recipe,&layers,0);
        let normals: Buffer<U32> = ak_grove_atlas(&recipe,&layers,1);
        if atlas[0] != 0xff663f02 || atlas[128] != atlas[0] || normals[0] != 0xfffcea87 { return 64; }
        recipe.budget = 128; recipe.depth = 8;
        for j in 2..8 { recipe.levels[j] = recipe.levels[1]; }
        let tiny: AkMesh = ak_grove_build(&recipe);
        if len(&tiny.indices) == 0 || len(&tiny.indices) > 384 { return 65; }
        os_console(utf8_bytes("Paint 12 bark/leaf colour and normal, 128-triangle cap passed\n"),false);
        ak_land_preview(&mut app.terrain);
        if !ak_land_graph_file(&mut app.terrain,utf8_bytes("OakForest.akgraph"),true) { return 19; }
        if !ak_land_bake(&mut app.doc,&app.terrain,false,false) { return 20; }
        if ak_scene_save(&app.doc.live.scene,utf8_bytes("Grove.akscene")) != 0 { return 21; }
        let scene: AkSceneLoad = ak_scene_load(utf8_bytes("Grove.akscene"));
        if scene.status != 0 || !scene.scene.world.entities[root].terrain.streaming || len(&scene.scene.world.entities[root].terrain.nodes) != tree { return 22; }
        let start: U64 = os_monotonic_ns();
        if !ak_ground_tick(&mut app.doc.library,&scene.scene.world,origin,true) { return 23; }
        report("First ring us ",(os_monotonic_ns()-start)/1000);
        let b: AkMeshBinding = app.doc.library.ground.assets[tree];
        let meshcount: USize = len(&app.doc.library.meshes); let texcount: USize = len(&app.doc.library.textures);
        if b.mesh < 10 || !check_tree(&app.doc.library.meshes[b.mesh],6400) || app.doc.library.materials[b.material].effect != 2 { return 24; }
        let total: USize = len(&app.doc.library.ground.tiles[0].trunks);
        report("Tree colliders ",cast<U64>(total));
        if total == 0 { return 25; }
        let pos: AkWorldPosition = app.doc.library.ground.tiles[0].trunks[0].pos;
        let travel: U64 = os_monotonic_ns();
        let path: Array<I32,8> = array<Array<I32,8>>(1,2,3,-3,-17,-1,1,0);
        for i in 0..8 {
            let eye: AkWorldPosition = ak_world_make(cast<F64>(path[i])*64.0,3.0,cast<F64>(path[i])*64.0,1024.0);
            if !ak_ground_tick(&mut app.doc.library,&scene.scene.world,eye,true) { return 26; }
            if len(&app.doc.library.meshes) != meshcount || len(&app.doc.library.textures) != texcount { return 27; }
        }
        report("Eight crossings including teleports us ",(os_monotonic_ns()-travel)/1000);
        if total != len(&app.doc.library.ground.tiles[0].trunks) || ak_geo_length(ak_world_relative(pos,app.doc.library.ground.tiles[0].trunks[0].pos,1024.0)) != 0.0 { return 28; }
        let cached: U64 = os_monotonic_ns();
        for j in 0..1000 { if ak_ground_tick(&mut app.doc.library,&scene.scene.world,origin,true) { return 29; } }
        report("1000 cached ticks us ",(os_monotonic_ns()-cached)/1000);
        if os_arg_count() > 0 {
            let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
            if !ak_frame_resize(&mut frame,400,240) { return 30; }
            let mut view: AkView = ak_view_default();
            view.distance = 18.0; view.pitch = 27.0; view.aspect = 400.0/240.0;
            let status: AkVkStatus = ak_vk_render_deferred(&mut frame,&scene.scene.world,ak_view_camera(view),&app.doc.library,false);
            if status.result != 0 { os_console(utf8_bytes(status.operation),true); return 31; }
            if ak_raster_save(&frame,utf8_bytes("Forest.bmp")) != 0 { return 32; }
            os_console(utf8_bytes("Vulkan deferred frame passed\n"),false);
        }
        os_console(utf8_bytes("World graph passed\n"),false);
        return 0;
    }
}
