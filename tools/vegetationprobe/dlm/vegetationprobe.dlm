module ak.vegetationprobe
import ak.editor.interaction
import ak.scene
import ak.residency
import ak.vk_deferred
import ak.profile_export
import std.native_os

native {
    fn plant_number(v: USize) -> Unit {
        let mut line: Buffer<U8> = buffer<U8>(0);
        ak_text_unsigned(&mut line,cast<U64>(v)); push(&mut line,U8(32));
        os_console(slice(&line,0,len(&line)),false);
    }

    // A compact base mesh does not imply a compact aggregate index buffer.
    fn plant_index_width(world: &AkWorld, cam: AkRasterCamera) -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let slot: USize = len(&lib.meshes);
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds = ak_geo_empty_aabb();
        ak_mesh_cube(&mut mesh);
        let top: AkMeshVertex = mesh.vertices[2];
        resize(&mut mesh.vertices,65537);
        mesh.vertices[65535] = top; mesh.vertices[65536] = top;
        let mut level: AkMeshLod = zero<AkMeshLod>();
        level.error = 0.1;
        push(&mut level.indices,0); push(&mut level.indices,1); push(&mut level.indices,65535);
        push(&mut mesh.levels,move level);
        push(&mut lib.meshes,move mesh);
        for i in 0..len(&world.entities) { push(&mut lib.bindings,AkMeshBinding(slot,0)); }
        for width in 0..2 {
            lib.generation = cast<U64>(width+1);
            lib.meshes[slot].levels[0].indices[2] = cast<U32>(65535+width);
            let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
            for j in 0..2 {
                let scene: AkVkScene = ak_vk_collect_scene(world,cam,&lib,true,true,&mut cache);
                if scene.status.result != 0 || scene.index_type != cast<U32>(width) { return false; }
                let plan: AkVkUpload = ak_vk_upload_plan(&scene,&lib,true,false);
                if plan.index_type != scene.index_type || (j == 0 && len(&scene.indices) != 39) { return false; }
                cache.ready = scene.keep_meshes;
            }
        }
        return true;
    }

    fn plant_terrain(path: Slice<U8>, capsules: USize) -> I32 {
        let mut app: AkEditor = zero<AkEditor>();
        let at: USize = ak_settings_parent(path);
        app.doc.root = ak_text_copy(slice(&path,0,at));
        let origin: AkWorldPosition = ak_world_make(0.0,0.0,0.0,1024.0);
        if !ak_edit_new(&mut app.doc,false) || !ak_land_create(&mut app.doc,origin,64.0,32,5.0,17) { return 20; }
        if !ak_land_scatter_asset(&mut app.doc,slice(&path,at,len(path)-at)) { return 21; }
        ak_land_preset(&app.doc,&mut app.terrain);
        ak_recipe_world(&mut app.terrain,false);
        let scatter: USize = app.terrain.selected;
        if !ak_land_add_node(&mut app.terrain,77,220,0) || !ak_grove_next(&mut app) { return 22; }
        let source: USize = app.terrain.selected;
        if !ak_land_link(&mut app.terrain,source,scatter,1) { return 23; }
        ak_land_preview(&mut app.terrain);
        if !ak_land_bake(&mut app.doc,&app.terrain,false,false) { return 24; }
        let mut encoded: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&app.doc.live.scene,&mut encoded) != 0 { return 25; }
        let restored: AkSceneLoad = ak_scene_parse(slice(&encoded,0,len(&encoded)));
        if restored.status != 0 { return 26; }
        let mut system: AkCharacterSystem = zero<AkCharacterSystem>();
        resize(&mut system.controllers,1);
        for j in 0..3 {
            let eye: AkWorldPosition = ak_world_add_offset(origin,AkVec3(cast<F32>(j)*192.0,0.0,0.0),1024.0);
            if !ak_ground_tick(&mut app.doc.library,&restored.scene.world,eye,true) { return 27; }
            ak_ground_support(&app.doc.library,&restored.scene.world,&mut system);
            if len(&system.field.branches) != capsules || (capsules > 0 && len(&system.field.plants) == 0) { return 28; }
            if ak_ground_tick(&mut app.doc.library,&restored.scene.world,eye,true) { return 29; }
            os_console(utf8_bytes("Terrain plants / shared capsules: "),false);
            plant_number(len(&system.field.plants)); plant_number(len(&system.field.branches));
            os_console(utf8_bytes("\n"),false);
        }
        if !ak_ground_tick(&mut app.doc.library,&restored.scene.world,origin,true) { return 31; }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,512,288) { return 32; }
        let mut view: AkView = ak_view_default();
        view.distance = 114.0; view.pitch = 22.0; view.aspect = 512.0/288.0;
        if ak_vk_render_deferred(&mut frame,&restored.scene.world,ak_view_camera(view),&app.doc.library,false).result != 0 { return 33; }
        if frame.gpu_stats[0]+frame.gpu_stats[1]+frame.gpu_stats[2] == 0 { return 34; }
        let layout: AkWorkspace = ak_workspace_for(1280,800,app.desk.dock);
        let tab: AkRect = ak_studio_tab(layout);
        if tab.w == 0 || tab.x+tab.w > layout.controls[44].x || tab.x < ak_tex_tab(layout).x+ak_tex_tab(layout).w { return 30; }
        return 0;
    }


    fn plant_area(mesh: &AkMesh, ids: &Buffer<U32>, first: USize, count: USize, bounds: AkAabb) -> F64 {
        let n: USize = len(&mesh.vertices);
        let mut area: F64 = 0.0;
        for j in 0..(count/3) {
            let mut points: Array<AkVec3,3> = zero<Array<AkVec3,3>>();
            for k in 0..3 {
                let id: USize = cast<USize>(ids[first+j*3+k]);
                if id >= n+len(&mesh.canopy.splats) { return -1.0; }
                let mut p: AkVec3 = zero<AkVec3>();
                if id < n { p = mesh.vertices[id].position; }
                else { p = mesh.canopy.splats[id-n].point.position; }
                if !ak_geo_vec_finite(p) || p.x < bounds.minimum.x || p.x > bounds.maximum.x ||
                    p.y < bounds.minimum.y || p.y > bounds.maximum.y || p.z < bounds.minimum.z || p.z > bounds.maximum.z { return -1.0; }
                points[k] = p;
            }
            area = area+cast<F64>(ak_geo_length(ak_geo_cross(ak_geo_subtract(points[1],points[0]),ak_geo_subtract(points[2],points[0]))));
        }
        return area;
    }

    // Every split replaces one complete material range. A voxel pair must
    // preserve total triangle area even when the two cards differ in size.
    fn plant_crown(mesh: &AkMesh, extra: &mut USize, jobs: &mut USize) -> Bool {
        let nodes: &Buffer<AkCrownCluster> = &mesh.canopy.crown;
        let mut used: USize = 0;
        let mut i: USize = 0;
        while i < len(nodes) {
            let n: AkCrownCluster = (*nodes)[i];
            if n.section >= len(&mesh.ranges) || n.level > len(&mesh.levels) { return false; }
            let mut span: AkMeshRange = mesh.ranges[n.section];
            if n.level > 0 { span = mesh.levels[n.level-1].ranges[n.section]; }
            let mut next: USize = span.first;
            let mut count: USize = 0;
            while i < len(nodes) {
                let node: AkCrownCluster = (*nodes)[i];
                if node.section != n.section || node.level != n.level { break; }
                if node.first != next || node.count == 0 || node.count%3 != 0 || node.coarse != used ||
                    node.size >= node.count || node.size%3 != 0 || !ak_geo_valid_aabb(node.bounds) { return false; }
                next = next+node.count;
                used = used+node.size;
                count = count+1;
                if next > span.first+span.count || used > len(&mesh.canopy.reduced) { return false; }
                let mut area: F64 = 0.0;
                if n.level == 0 { area = plant_area(mesh,&mesh.indices,node.first,node.count,node.bounds); }
                else { area = plant_area(mesh,&mesh.levels[n.level-1].indices,node.first,node.count,node.bounds); }
                if area < 0.0 { return false; }
                if node.size != 0 {
                    count = count+1;
                    let reduced: F64 = plant_area(mesh,&mesh.canopy.reduced,node.coarse,node.size,node.bounds);
                    if reduced < 0.0 || !is_finite(node.error) || node.error <= 0.0 { return false; }
                    if n.level != 0 && abs(reduced-area) > area*0.0003+0.000001 { return false; }
                } else if node.error != 0.0 { return false; }
                i = i+1;
            }
            if next != span.first+span.count { return false; }
            *extra = *extra+count-1;
            *jobs = *jobs+count;
        }
        return used == len(&mesh.canopy.reduced);
    }

    fn main() -> I32 {
        if os_arg_count() != 1 { return 1; }
        let path: Buffer<U8> = os_arg(0);
        let file: OsRead = os_file_read(slice(&path,0,len(&path)),268435456);
        if file.status != 0 || len(&file.bytes) < 10 { return 2; }
        let bytes: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
        let mut tree: AkGlModel = ak_treegen_load(bytes);
        if tree.status != 0 { plant_number(tree.offset); return 3; }
        let short: AkGlModel = ak_treegen_load(slice(&bytes,0,len(bytes)-1));
        if short.status == 0 { return 4; }
        let capsules: USize = len(&tree.mesh.canopy.capsules);
        let n: USize = len(&tree.mesh.vertices);
        let lods: USize = len(&tree.mesh.levels)+1;
        if n == 0 || len(&tree.mesh.canopy.tint) != n || len(&tree.mesh.canopy.wind) != n || len(&tree.materials.images) != 3*len(&tree.mesh.ranges) { return 5; }
        os_console(utf8_bytes("vertices triangles levels capsules: "),false);
        plant_number(n); plant_number(len(&tree.mesh.indices)/3); plant_number(lods); plant_number(len(&tree.mesh.canopy.capsules));
        for j in 0..len(&tree.mesh.levels) {
            let level: &AkMeshLod = &tree.mesh.levels[j];
            if len(&level.ranges) != len(&tree.mesh.ranges) { return 6; }
            for i in 0..len(&level.indices) { if cast<USize>(level.indices[i]) >= n { return 7; } }
        }
        let mut extra: USize = 0;
        let mut jobs: USize = 0;
        if !plant_crown(&tree.mesh,&mut extra,&mut jobs) { return 35; }
        os_console(utf8_bytes("crown nodes / extra draws / merged vertices: "),false);
        plant_number(len(&tree.mesh.canopy.crown)); plant_number(extra); plant_number(len(&tree.mesh.canopy.splats));
        let mut lib: AkMeshLibrary = ak_mesh_library();
        lib.generation = 1;
        let slot: USize = len(&lib.meshes);
        let empty: Buffer<USize> = buffer<USize>(0);
        ak_gl_bind(&mut lib,&mut tree.mesh,&mut tree.materials,&empty);
        push(&mut lib.meshes,move tree.mesh);
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let mut cache: AkVkMeshCache = zero<AkVkMeshCache>();
        for i in 0..2 {
            let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
            let mut t: AkEulerTransform = zero<AkEulerTransform>();
            t.position = AkVec3(-3.0,0.0,14.0);
            if i == 1 { t.position = AkVec3(50.0,0.0,300.0); }
            t.scale = AkVec3(1.0,1.0,1.0);
            ak_ecs_set_transform(&mut world.entities[i],t);
            world.entities[i].components = 17;
            push(&mut lib.bindings,AkMeshBinding(slot,0));
        }
        let cam: AkRasterCamera = ak_raster_camera(&world,512,288,true);
        for j in 0..4 {
            if j == 3 { lib.policy.no_clusters = true; extra = 0; jobs = 0; }
            let scene: AkVkScene = ak_vk_collect_scene(&world,cam,&lib,true,true,&mut cache);
            if scene.status.result != 0 || len(&scene.draws) != len(&lib.meshes[slot].ranges) ||
                scene.gpu.emits != len(&scene.draws)*(lods+1)+extra || len(&cache.plants) != 1 ||
                cast<USize>(scene.gpu.words[3109]) != jobs { return 8; }
            if len(&cache.plants[0].blocks) != 93312 { return 9; }
            if j == 1 && len(&scene.vertices) != 0 { return 10; }
            let packed: USize = 2*(n+len(&lib.meshes[slot].canopy.splats));
            if j == 2 && packed >= 8192 && packed <= 8388608 && len(&cache.plants[0].attributes) != packed { return 36; }
            cache.ready = scene.keep_meshes;
        }
        lib.policy.no_clusters = false;
        let blocks: &Buffer<U32> = &cache.plants[0].blocks;
        for face in 0..81 {
            let mut covered: Bool = false;
            for k in 0..144 { if (blocks[8*(face*144+k)] & 65535) != 0 { covered = true; break; } }
            if !covered { return 11; }
        }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,512,288) { return 12; }
        if ak_vk_render_deferred(&mut frame,&world,cam,&lib,false).result != 0 { return 13; }
        os_console(utf8_bytes(" GPU bins: "),false);
        for i in 0..5 { plant_number(cast<USize>(frame.gpu_stats[i])); }
        os_console(utf8_bytes("\n"),false);
        if frame.gpu_stats[0]+frame.gpu_stats[1]+frame.gpu_stats[2] != 2 { return 14; }
        if !plant_index_width(&world,cam) { return 15; }
        return plant_terrain(slice(&path,0,len(&path)),capsules);
    }
}
