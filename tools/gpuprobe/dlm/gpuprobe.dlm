module ak.gpuprobe
import ak.scene
import ak.vk_deferred
import std.native_os

native {
    fn gpu_add(world: &mut AkWorld, lib: &mut AkMeshLibrary, mesh: USize, p: AkVec3, scale: AkVec3) -> Unit {
        let id: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        let index: USize = len(&world.entities)-1;
        let mut t: AkEulerTransform = zero<AkEulerTransform>();
        t.position = p; t.scale = scale;
        ak_ecs_set_transform(&mut world.entities[index],t);
        world.entities[index].components = 17;
        push(&mut lib.bindings,AkMeshBinding(mesh,0));
    }

    fn gpu_ranges() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        let camera: AkRasterCamera = ak_raster_camera(&world,1280,720,true);
        let empty: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if empty.status.result != 0 || empty.gpu.emits != 0 || len(&empty.draws) != 0 { return false; }
        for i in 0..8193 {
            gpu_add(&mut world,&mut lib,3,AkVec3(cast<F32>(i%64)-32.0,0.0,40.0),AkVec3(0.5,0.5,0.5));
        }
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let packet: &AkGpuPacket = &scene.gpu;
        if scene.status.result != 0 || packet.groups != 129 || packet.emits != 5 ||
            len(&scene.draws) != 5 || packet.words[3110] != 8193 || len(&packet.seeds) != 0 { return false; }
        let table: USize = cast<USize>(packet.words[3114]);
        let mut total: USize = 0;
        let mut tile: USize = 0;
        for i in 0..5 {
            let draw: AkGpuCall = scene.draws[i].gpu;
            let at: USize = table+i*20;
            let n: USize = cast<USize>(draw.casters);
            if n == 0 || n > 2048 || draw.commands != 1 || draw.visible != draw.command+5 ||
                draw.visible+n > table || packet.words[at] != cast<U32>(draw.source) || packet.words[at+1] != draw.casters ||
                packet.words[at+3] != cast<U32>(draw.command) || packet.words[at+4] != cast<U32>(draw.visible) ||
                packet.words[at+7] != 36 || packet.words[at+9] != 0 { return false; }
            for j in 0..(n+63)/64 {
                let meta: USize = 6352+tile*16;
                if packet.words[meta] != cast<U32>(draw.source+j*1024) ||
                    packet.words[meta+3] != packet.words[at+2]+cast<U32>(j*64) { return false; }
                total = total+cast<USize>(packet.words[meta+1]);
                tile = tile+1;
            }
        }
        return total == 8193 && tile == packet.groups;
    }

    fn gpu_clusters() -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut world: AkWorld = zero<AkWorld>();
        world.post = ak_post_defaults();
        ak_mesh_partition(&mut lib.meshes[4]);
        for i in 0..3 {
            gpu_add(&mut world,&mut lib,4,AkVec3(0.0,1.5,cast<F32>(i)*25.0),AkVec3(1.0,1.0,1.0));
        }
        let camera: AkRasterCamera = ak_raster_camera(&world,321,197,false);
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let count: USize = len(&lib.meshes[4].meshlets);
        if scene.status.result != 0 || count < 2 || scene.gpu.emits != count+2 ||
            scene.gpu.words[3109] != cast<U32>(count) || len(&scene.draws) != 1 { return false; }
        let table: USize = cast<USize>(scene.gpu.words[3114]);
        let mut first: U32 = 0;
        for i in 0..count {
            let at: USize = table+i*20;
            if scene.gpu.words[at+6] != first || scene.gpu.words[at+9] != 0 || scene.gpu.words[at+10] != 1 ||
                scene.gpu.words[at+5] != cast<U32>(i*3) || scene.gpu.words[at+7] > 288 { return false; }
            first = first+scene.gpu.words[at+7];
        }
        let range: AkGpuRange = AkGpuRange(0,first,0);
        if cast<USize>(first) != len(&lib.meshes[4].indices) ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,3,3*count-1) != 0 ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,3,3*count) != count ||
            ak_gpu_cluster_count(&lib.meshes[4],range,0,0,count,0,0) != 0 { return false; }
        lib.meshes[4].meshlets[1].first = 0;
        let fallback: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        if fallback.status.result != 0 || fallback.gpu.emits != 3 || fallback.gpu.words[3109] != 0 { return false; }
        ak_mesh_partition(&mut lib.meshes[4]);
        lib.policy.no_clusters = true; lib.policy.single_draw = true; lib.policy.lod_override = true;
        let base: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        return base.status.result == 0 && base.gpu.emits == 3 && base.gpu.single_draw && base.gpu.words[3113] == 0;
    }

    fn gpu_depth(reversed: Bool) -> Bool {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        world.post = ak_post_defaults();
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,5.0),AkVec3(5.0,3.0,0.2));
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,10.0),AkVec3(0.5,0.5,0.5));
        gpu_add(&mut world,&mut lib,3,AkVec3(5.0,0.0,10.0),AkVec3(1.0,1.0,1.0));
        let mut camera: AkRasterCamera = ak_raster_camera(&world,321,197,reversed);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut reference: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,321,197) || !ak_frame_resize(&mut reference,321,197) { return false; }
        for step in 0..2 {
            if step == 1 {
                let mut t: AkEulerTransform = world.entities[0].transform.value;
                t.position.x = 50.0; ak_ecs_set_transform(&mut world.entities[0],t);
            }
            lib.policy.no_hiz = false;
            if ak_vk_render_deferred(&mut frame,&world,camera,&lib,false).result != 0 ||
                frame.gpu_stats[0] != 2 || frame.gpu_stats[4] != cast<U32>(1-step) ||
                frame.gpu_stats[3] != cast<U32>(step) { return false; }
            lib.policy.no_hiz = true;
            if ak_vk_render_deferred(&mut reference,&world,camera,&lib,false).result != 0 ||
                reference.gpu_stats[4] != 0 || reference.gpu_stats[0] != cast<U32>(3-step) { return false; }
            for i in 0..len(&frame.pixels) { if frame.pixels[i] != reference.pixels[i] { return false; } }
        }
        return true;
    }

    fn main() -> I32 {
        if !gpu_ranges() { return 3; }
        if !gpu_clusters() { return 4; }
        os_console(utf8_bytes("8193 instances, 129 tiles, 5 indirect ranges, meshlet bounds and fallback OK\n"),false);
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--vulkan")) { return 2; }
            if !gpu_depth(false) { return 5; }
            if !gpu_depth(true) { return 6; }
            os_console(utf8_bytes("Odd-size Hi-Z, near-edge coverage, disocclusion and both depth directions OK\n"),false);
        }
        return 0;
    }
}
