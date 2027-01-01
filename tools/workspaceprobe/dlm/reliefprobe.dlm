module ak.reliefprobe
import ak.scene
import ak.residency
import ak.vk_deferred
import std.native_os

native {
    // Isolate terrain from all other geometry and compare the CPU selection
    // with the triangle counter written by the Vulkan visibility pass.
    fn relief_frame(world: &AkWorld, lib: &mut AkMeshLibrary, frame: &mut AkFrameBuffer,
        altitude: F64, distance: F32, tolerance: F32, gpu: Bool) -> USize {
        let camera: AkRasterCamera = AkRasterCamera(ak_world_make(0.0,altitude,0.0,1024.0),
            AkQuat(-0.70710678,0.0,0.0,0.70710678),1.0,1.0,0.01,2000.0,true,false,0);
        lib.policy.terrain_range = distance; lib.policy.terrain_error_px = tolerance;
        let mesh: &AkMesh = &lib.meshes[lib.bindings[0].mesh];
        let mut obj: AkRasterObject = zero<AkRasterObject>();
        obj.translation.y = -cast<F32>(altitude);
        obj.rotation = ak_geo_quat_identity(); obj.scale = AkVec3(1.0,1.0,1.0);
        let part: AkMeshSubset = ak_raster_terrain_subset(mesh,obj,ak_raster_frustum(camera),
            ak_geo_mat_from_quat(camera.view),camera,false,frame.height,lib.policy);
        let mut count: USize = len(&mesh.indices)/3;
        if part.filtered { count = len(&part.data_.indices)/3; }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("CPU triangles "));
        ak_text_unsigned(&mut line,cast<U64>(count));
        if gpu {
            let result: AkVkStatus = ak_vk_render_deferred(frame,world,camera,&*lib,false);
            if result.result != 0 { os_console(utf8_bytes(result.operation),true); return 0; }
            ak_text_append(&mut line,utf8_bytes(", Vulkan "));
            ak_text_unsigned(&mut line,cast<U64>(frame.terrain_stats[7]));
            if count != cast<USize>(frame.terrain_stats[7]) { count = 0; }
        }
        push(&mut line,10);
        os_console(slice(&line,0,len(&line)),false);
        return count;
    }

    // Adding triangles must improve the fit between authored samples.
    fn relief_wave(x: F32, z: F32) -> F32 {
        return 0.6*sin(x*0.4)*cos(z*0.3);
    }

    fn relief_accuracy(tile: &AkTerrain, mesh: &AkMesh) -> Bool {
        let mut before: F64 = 0.0; let mut after: F64 = 0.0;
        let scale: F32 = cast<F32>(tile.cells)/tile.span;
        let n: USize = len(&mesh.relief.vertices);
        if n == 0 { return false; }
        for i in 0..n {
            let p: AkVec3 = mesh.relief.vertices[i].position;
            let y: F32 = relief_wave((p.x+tile.span*0.5)*scale,(p.z+tile.span*0.5)*scale);
            let t: AkTerrainPoint = ak_terrain_sample(tile,p.x,p.z);
            if !t.hit { return false; }
            before = before+cast<F64>(abs(y-t.p.y));
            after = after+cast<F64>(abs(y-p.y));
        }
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes("Mean sample error in micrometres, base "));
        ak_text_unsigned(&mut line,cast<U64>(floor(before*1000000.0/cast<F64>(n)+0.5)));
        ak_text_append(&mut line,utf8_bytes(", detail "));
        ak_text_unsigned(&mut line,cast<U64>(floor(after*1000000.0/cast<F64>(n)+0.5)));
        push(&mut line,10);
        os_console(slice(&line,0,len(&line)),false);
        return after < before;
    }

    fn relief_case(curved: Bool, gpu: Bool, cells: USize) -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,256,256) { return 1; }
        world.post = ak_post_defaults(); world.post.enabled = false;
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        let mut transform: AkEulerTransform = zero<AkEulerTransform>();
        transform.scale = AkVec3(1.0,1.0,1.0);
        ak_ecs_set_transform(&mut world.entities[0],transform);
        world.entities[0].components = 17;
        let mut tile: AkTerrain = ak_terrain_generate(cells,32.0,0.0,41);
        if curved {
            for j in 0..len(&tile.heights) {
                tile.heights[j] = relief_wave(cast<F32>(j%(cells+1)),cast<F32>(j/(cells+1)));
            }
        }
        let binding: AkMeshBinding = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
        push(&mut lib.meshes,ak_mesh_terrain(&tile));
        push(&mut lib.materials,ak_mesh_material(AkVec3(0.5,0.6,0.7)));
        push(&mut lib.bindings,binding);
        if curved && !relief_accuracy(&tile,&lib.meshes[binding.mesh]) { return 7; }
        world.entities[0].terrain = move tile;
        lib.policy.no_hiz = cells == 64; lib.policy.no_shadows = true;
        lib.policy.lod_override = true; lib.policy.terrain_override = true;
        lib.policy.error_px = 8.0;
        let base: USize = relief_frame(&world,&mut lib,&mut frame,20.0,0.0,0.0,gpu);
        let fine: USize = relief_frame(&world,&mut lib,&mut frame,20.0,32.0,0.0,gpu);
        let mixed: USize = relief_frame(&world,&mut lib,&mut frame,20.0,24.0,0.0,gpu);
        if base != cells*cells*2 || mixed == 0 || fine == 0 { return 2; }
        if curved && !(fine > mixed && mixed > base) { return 3; }
        if !curved && !(fine < mixed && mixed < base) { return 4; }
        lib.policy.error_px = 0.0;
        let far: USize = relief_frame(&world,&mut lib,&mut frame,400.0,32.0,1.5,gpu);
        if far == 0 || far >= base { return 5; }
        if relief_frame(&world,&mut lib,&mut frame,400.0,32.0,-1.0,gpu) != base { return 6; }
        return 0;
    }

    fn main() -> I32 {
        let mut gpu: Bool = false;
        let mut cells: USize = 64;
        for i in 0..os_arg_count() {
            let arg: Buffer<U8> = os_arg(i);
            let mode: Slice<U8> = slice(&arg,0,len(&arg));
            if ak_text_equal(mode,utf8_bytes("--vulkan")) { gpu = true; }
            else if ak_text_equal(mode,utf8_bytes("--large")) { cells = 256; }
            else { return 30; }
        }
        // Crossing zero must not reverse a visible ridge. Ordinary two-sided
        // meshes must still face the camera on their back side.
        let v: AkVec3 = AkVec3(0.0,0.0,-1.0);
        let n: AkVec3 = ak_geo_normalize(AkVec3(0.0,1.0,0.01),v);
        let crest: AkVec3 = ak_raster_facing(n,v,true);
        if crest.y < 0.99 || ak_geo_dot(crest,v) <= 0.0 || ak_raster_facing(n,v,false).y >= 0.0 { return 31; }
        let a: I32 = relief_case(false,gpu,cells);
        if a != 0 { return a; }
        let b: I32 = relief_case(true,gpu,cells);
        if b != 0 { return b+10; }
        os_console(utf8_bytes("Terrain distance, mixed blocks, planar merging, far error and Auto passed\n"),false);
        return 0;
    }
}
