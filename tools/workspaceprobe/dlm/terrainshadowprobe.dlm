module ak.terrainshadowprobe
import ak.scene
import ak.residency
import ak.vk_deferred
import std.native_os

native {
    // Flatten the camera commands and shadow blocks independently against the
    // actual BLAS input. Triangle counts alone cannot detect a shifted mask.
    fn terrain_indices(scene: &AkVkScene, ray: &AkRayPacket, offset: USize, first: U32, count: U32) -> Bool {
        let shape: AkRayShape = ray.shapes[0];
        let start: USize = cast<USize>(first); let n: USize = cast<USize>(count);
        if n == 0 || start+n > len(&scene.indices) || offset+n > 3*shape.primitives { return false; }
        for i in 0..n {
            let id: U32 = scene.indices[start+i];
            if cast<USize>(id) >= shape.vertices || id != ray.words[shape.index+offset+i] { return false; }
        }
        return true;
    }

    fn terrain_ranges(scene: &AkVkScene, ray: &AkRayPacket, mesh: &AkMesh) -> Bool {
        let shape: AkRayShape = ray.shapes[0];
        if shape.vertices != len(&mesh.vertices)+len(&mesh.relief.vertices) || shape.capacity < shape.primitives ||
            shape.index+3*shape.primitives > len(&ray.words) || len(&scene.draws) != 1 { return false; }
        let call_: AkGpuCall = scene.draws[0].gpu;
        if call_.commands == 0 || call_.commands > 64 || call_.command < call_.commands*37 { return false; }
        let mut seen: USize = 0;
        for i in 0..call_.commands {
            let at: USize = call_.command-(call_.commands-i)*37;
            let flags: U32 = scene.gpu.words[at+11];
            let level: USize = cast<USize>((flags >> 1)&7);
            if (flags&1) == 0 || level != scene.ray_objects.terrain[0].level { return false; }
            let pos: USize = at+19+level*3;
            let count: U32 = scene.gpu.words[pos+1];
            if !terrain_indices(scene,ray,seen,scene.gpu.words[pos],count) { return false; }
            seen = seen+cast<USize>(count);
        }
        if seen != shape.primitives*3 { return false; }
        let entry: AkTerrainShadow = scene.sun.terrain[0];
        let slot: USize = scene.sun.casters[0].first;
        let range: AkGpuRange = ak_shadow_lod(&scene.sun,entry.draw,slot,1000.0);
        if range.first != entry.draw.first || range.count != entry.draw.count { return false; }
        if entry.begin == entry.end {
            return scene.ray_objects.terrain[0].detail == 0 && cast<USize>(range.count) == seen &&
                terrain_indices(scene,ray,0,range.first,range.count);
        }
        if scene.ray_objects.terrain[0].level != 0 || entry.end-entry.begin != len(&mesh.blocks) { return false; }
        let mut used: USize = 0;
        for j in entry.begin..entry.end {
            let b: AkTerrainShadowBlock = scene.sun.blocks[j];
            if !terrain_indices(scene,ray,used,b.first,b.count) { return false; }
            used = used+cast<USize>(b.count);
        }
        return seen == used;
    }

    fn terrain_hot(old: AkRayShape, ray: &AkRayPacket, batch: &AkGpuCollector, lib: &AkMeshLibrary, changed: Bool) -> Bool {
        let mut delta: AkRayPacket = zero<AkRayPacket>();
        push(&mut delta.shapes,old);
        let mut copies: Buffer<VkBufferCopy> = buffer<VkBufferCopy>(0);
        if !ak_ray_terrain_update(&mut delta,&mut copies,&ray.sections,batch,lib) { return false; }
        let fresh: AkRayShape = ray.shapes[0];
        if delta.shapes[0].primitives != fresh.primitives || delta.shapes[0].topology != fresh.topology ||
            delta.shapes[0].revision != fresh.revision || old.index != fresh.index { return false; }
        if !changed { return len(&copies) == 0 && len(&delta.words) == 0; }
        if len(&copies) != 1 || copies[0].dstOffset != cast<U64>(fresh.index)*4 ||
            copies[0].size != cast<U64>(fresh.primitives)*12 || len(&delta.words) != fresh.primitives*3 { return false; }
        for i in 0..len(&delta.words) { if delta.words[i] != ray.words[fresh.index+i] { return false; } }
        return true;
    }

    fn terrain_view(frame: USize, reversed: Bool, lib: &mut AkMeshLibrary) -> AkRasterCamera {
        let mut x: F64 = -4.0; let mut y: F64 = 26.0;
        if frame >= 2 { x = 4.0; }
        if frame == 4 { y = 110.0; }
        let mut cam: AkRasterCamera = AkRasterCamera(ak_world_make(x,y,0.0,1024.0),
            AkQuat(-0.70710678,0.0,0.0,0.70710678),2.5,2.5,0.01,2000.0,reversed,false,0);
        if frame == 3 { cam.view = ak_geo_quat_multiply(AkQuat(0.0,0.0,0.38268343,0.92387953),cam.view); }
        lib.policy.terrain_range = 32.0; lib.policy.terrain_error_px = 7.5;
        if frame == 0 { lib.policy.terrain_range = 0.0; lib.policy.terrain_error_px = 0.0; }

        return cam;
    }

    // Revisit every selection on the same frame slot. Only a changed mask
    // or LOD should upload indices, and returning to the first view must
    // reproduce its image after a full near/far round trip.
    unsafe fn terrain_capture(world: &AkWorld, lib: &mut AkMeshLibrary, reversed: Bool) -> I32 {
        let loader: AkVkLoader = ak_vk_loader();
        if loader.status.result != 0 { return 83; }
        let api: &AkVkApi = &loader.api;
        let mut output: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut output,353,217) { return 84; }
        let size: VkExtent2D = VkExtent2D(353,217);
        let mut device_owner: Resource<AkVkDevice,ak_vk_device_destroy> = ak_vk_device_owner(api);
        let device: &mut AkVkDevice = resource_get_mut(&mut device_owner);
        ak_ray_request(&mut device.rt,&loader.library,lib.policy.rays);
        if ak_vk_device_open(api,device,size,1,1048576).result != 0 || !device.rt.enabled { return 85; }
        let mut deferred: Resource<AkVkDeferredFrame,ak_vk_deferred_finish> = ak_vk_deferred_owner(api,device,size,reversed,0);
        let state: &mut AkVkDeferredFrame = resource_get_mut(&mut deferred);
        state.post.settings = world.post;
        if ak_vk_deferred_setup(api,device,state,lib).result != 0 { return 86; }
        let mut last: U64 = 0;
        let mut initial: U64 = 0;
        for f in 0..12 {
            let mut frame: USize = f/2;
            if frame == 5 { frame = 0; }
            let cam: AkRasterCamera = terrain_view(frame,reversed,lib);
            state.mesh_cache.height = 217;
            let scene: AkVkScene = ak_vk_collect_scene(world,cam,lib,true,true,&mut state.mesh_cache);
            if scene.status.result != 0 { return 87; }
            let plan: AkVkUpload = ak_vk_upload_plan(&scene,lib,true,!state.resident);
            let order: AkVkDrawOrder = ak_vk_draw_order(&scene,true);
            if ak_vk_deferred_capture(api,device,state,&mut output,&scene,&order,&plan,cam,lib).result != 0 { return 88; }
            let r: AkPerfRays = state.sun.stats.lighting.rays;
            let mut hash: U64 = 1;
            for i in 0..len(&output.pixels) { hash = ak_sun_mix(hash,cast<U64>(output.pixels[i])); }
            if r.mode != 1 || r.bytes == 0 || r.blas != 1 { return 89; }
            if f == 0 { initial = hash; }
            if f%2 == 1 || frame == 3 {
                if r.builds+r.refits != 0 || r.upload != 0 || r.tlas != 0 { return 90; }
                if f%2 == 1 && last != hash { return 91; }
            } else {
                if r.builds != 1 || r.tlas == 0 { return 92; }
                if f > 0 && r.upload != cast<U64>(r.triangles)*12 { return 93; }
            }
            if f == 11 && hash != initial { return 94; }
            last = hash;
        }
        return 0;
    }

    fn terrain_page_keys() -> Bool {
        let mut scene: AkVkScene = zero<AkVkScene>();
        let mut patch: AkTerrainShadow = zero<AkTerrainShadow>();
        patch.end = 2; patch.draw.count = 12;
        push(&mut scene.sun.terrain,patch);
        push(&mut scene.sun.blocks,AkTerrainShadowBlock(0,6,1.5,1.5,0.3,0.3,91));
        push(&mut scene.sun.blocks,AkTerrainShadowBlock(6,6,14.5,14.5,0.3,0.3,98));
        let mut caster: AkSunCaster = zero<AkSunCaster>();
        caster.first = 2147483648; caster.count = 1; caster.stamp = 17;
        caster.x = 8.0; caster.y = 8.0; caster.rx = 8.0; caster.ry = 8.0;
        push(&mut scene.sun.casters,caster);
        let mut cache: AkSunCache = zero<AkSunCache>();
        let vt: AkVkTiles = zero<AkVkTiles>();
        for i in 0..4 { cache.grid[i] = ak_shadow_grid(&scene.sun,i); }
        cache.grid[0] = AkSunGrid(0.0,0.0,1.0,16);
        let mut previous: U64 = 0; let mut far_key: U64 = 0;
        for pass_ in 0..3 {
            // First change topology with equal triangle counts. Then grow
            // the first block and shift the second block's index offset.
            if pass_ == 1 { scene.sun.blocks[0].stamp = 92; }
            if pass_ == 2 {
                scene.sun.blocks[0].stamp = 93; scene.sun.blocks[0].count = 9;
                scene.sun.blocks[1].first = 9; scene.sun.terrain[0].draw.count = 15;
            }
            resize(&mut cache.tiles,832);
            for i in 0..832 { cache.tiles[i] = zero<AkSunTile>(); }
            ak_shadow_bins(&mut cache,&scene,&vt);
            if cache.tiles[17].objects != 1 || cache.tiles[238].objects != 1 { return false; }
            if pass_ != 0 && (cache.tiles[17].key == previous || cache.tiles[238].key != far_key) { return false; }
            previous = cache.tiles[17].key; far_key = cache.tiles[238].key;
        }
        return true;
    }

    fn main() -> I32 {
        if !terrain_page_keys() { return 71; }
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let unit: AkVec3 = AkVec3(1.0,1.0,1.0);
        let ground: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        ak_ecs_set_transform(&mut world.entities[0],AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),unit));
        world.entities[0].components = 17;
        let mut tile: AkTerrain = ak_terrain_generate(64,64.0,0.0,41);
        // A symmetric ridge gives equal totals but different block IDs at +/-4 m.
        for i in 0..len(&tile.heights) { tile.heights[i] = 1.2*sin(cast<F32>(i/65)*0.37); }
        let id: USize = len(&lib.meshes);
        push(&mut lib.bindings,AkMeshBinding(id,len(&lib.materials)));
        push(&mut lib.meshes,ak_mesh_terrain(&tile));
        push(&mut lib.materials,ak_mesh_material(AkVec3(0.5,0.6,0.7)));
        world.entities[0].terrain = move tile;
        let sun: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        ak_ecs_set_transform(&mut world.entities[1],AkEulerTransform(zero<AkVec3>(),AkVec3(70.0,36.0,0.0),unit));
        ak_ecs_set_light(&mut world.entities[1],AkEntityLight(0,5.0,unit,10.0,20.0,35.0));
        lib.policy.rays = 1; lib.policy.terrain_override = true;
        let mut previous: AkRayShape = zero<AkRayShape>();
        let mut layout: U64 = 0; let mut placement: U64 = 0; let mut stamp: U64 = 0;
        for frame in 0..5 {
            let cam: AkRasterCamera = terrain_view(frame,true,&mut lib);
            let mut cache: AkVkMeshCache = zero<AkVkMeshCache>(); cache.height = 1080;
            let scene: AkVkScene = ak_vk_collect_scene(&world,cam,&lib,true,false,&mut cache);
            let batch: &AkGpuCollector = &scene.ray_objects;
            if scene.status.result != 0 || len(&batch.terrain) != 1 || len(&scene.sun.casters) != 1 ||
                len(&scene.sun.terrain) != 1 { return 10+cast<I32>(frame); }
            let choice: AkTerrainChoice = batch.terrain[0];
            let mesh: &AkMesh = &lib.meshes[id];
            let mut mask: U64 = 0;
            for j in 0..len(&mesh.blocks) {
                let b: AkTerrainBlock = mesh.blocks[j];
                let eye: AkVec3 = AkVec3(cast<F32>(cam.position.x),cast<F32>(cam.position.y),0.0);
                if b.detail != 0 && ak_relief_near(b.bounds,eye,unit,lib.policy.terrain_range) {
                    mask = mask | (U64(1) << cast<U64>(j));
                }
            }
            if choice.detail != mask || (choice.level != 0) != (frame == 4) ||
                (frame >= 1 && frame <= 3 && (mask == 0 || mask == U64(0xffffffffffffffff))) { return 20+cast<I32>(frame); }
            let mut here: U64 = 1;
            let key: U64 = ak_ray_keys(batch,&lib,&mut here);
            let next: U64 = scene.sun.casters[0].stamp;
            if frame != 0 && (key != layout || here != placement || (stamp == next) != (frame == 3)) { return 30+cast<I32>(frame); }
            let mut ray: AkRayPacket = zero<AkRayPacket>();
            if ak_ray_pack(&mut ray,batch,&lib,134217728,true).result != 0 || len(&ray.shapes) != 1 ||
                len(&ray.sections) != 1 || !terrain_ranges(&scene,&ray,mesh) { return 40+cast<I32>(frame); }
            if frame == 2 && previous.primitives != ray.shapes[0].primitives { return 52; }
            if frame != 0 && !terrain_hot(previous,&ray,batch,&lib,frame != 3) { return 60+cast<I32>(frame); }
            previous = ray.shapes[0]; layout = key; placement = here; stamp = next;
        }
        os_console(utf8_bytes("Terrain camera, shadow blocks, cache and cold/hot ray indices agree\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--rt")) { return 2; }
            unsafe {
                let reversed: I32 = terrain_capture(&world,&mut lib,true);
                if reversed != 0 { return reversed; }
                let forward: I32 = terrain_capture(&world,&mut lib,false);
                if forward != 0 { return forward; }
            }
            os_console(utf8_bytes("Terrain RT sparse updates and cached frames passed both depth conventions\n"),false);
        }
        return 0;
    }
}
