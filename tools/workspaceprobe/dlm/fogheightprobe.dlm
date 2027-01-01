module ak.fogheightprobe
import ak.scene
import ak.vk_deferred
import std.native_os

native {
    fn fog_diff(a: U32, b: U32) -> U32 {
        let mut sum: U32 = 0;
        for i in 0..3 {
            let x: U32 = (a>>cast<U32>(8*i))&255;
            let y: U32 = (b>>cast<U32>(8*i))&255;
            if x > y { sum = sum+(x-y); } else { sum = sum+(y-x); }
        }
        return sum;
    }

    fn main() -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        world.post = ak_post_defaults();
        world.post.enabled = false;
        world.weather = ak_weather_default();
        world.weather.clouds = 0.0;
        world.weather.fog = 0.04;
        world.weather.cycle = 0.0;
        let id: AkEntityId = ak_ecs_create(&mut world,buffer<U8>(0));
        if id.index == 0 || len(&lib.meshes) <= 1 { return 1; }
        let mut transform: AkEulerTransform = zero<AkEulerTransform>();
        transform.scale = AkVec3(1.0,1.0,1.0);
        ak_ecs_set_transform(&mut world.entities[0],transform);
        world.entities[0].components = 17;
        world.entities[0].terrain = ak_terrain_generate(32,512.0,0.0,41);
        push(&mut lib.bindings,AkMeshBinding(len(&lib.meshes),len(&lib.materials)));
        push(&mut lib.meshes,ak_mesh_terrain(&world.entities[0].terrain));
        push(&mut lib.materials,ak_mesh_material(AkVec3(0.04,0.04,0.04)));
        let mut camera: AkRasterCamera = AkRasterCamera(ak_world_make(0.0,32.0,0.0,1024.0),
            AkQuat(0.0,0.0,0.0,1.0),1.0,1.0,0.01,600.0,true,false,0);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,128,128) { return 2; }
        // G-buffer and background share the same fog. Toggle the meadow
        // sky by tagging an otherwise unused mesh in the same library.
        for kind in 0..2 {
            lib.meshes[1].canopy.ground_cover = kind == 1;
            let mut sky: Array<U32,4> = zero<Array<U32,4>>();
            let mut land: Array<U32,4> = zero<Array<U32,4>>();
            let bases: Array<F32,4> = array<Array<F32,4>>(-960.0,320.0,-960.0,16.0);
            for i in 0..4 {
                world.weather.floor_ = bases[i];
                world.weather.falloff = 0.25;
                if i == 2 { world.weather.falloff = 0.0; }
                let status: AkVkStatus = ak_vk_render_deferred(&mut frame,&world,camera,&lib,false);
                if status.result != 0 { return 3; }
                sky[i] = frame.pixels[32*128+64];
                land[i] = frame.pixels[96*128+64];
            }
            // All sampled rays lie between -960 m and 320 m. Raising
            // the base to 320 m should match constant-density fog.
            if fog_diff(land[0],land[1]) < 90 || fog_diff(land[1],land[2]) > 9 { return 4; }
            if fog_diff(sky[0],sky[1]) < 20 || fog_diff(sky[1],sky[2]) > 9 { return 5; }
            // From Y=32 to the plain at Y=0 only the bottom portion of
            // the ray lies below Y=16. Verify an intermediate extinction.
            if fog_diff(land[0],land[3]) < 20 || fog_diff(land[1],land[3]) < 10 { return 6; }
        }

        // The selected pixel rises 3.66 mm over 600 m. With this
        // near-zero falloff its visible extinction must stay continuous.
        lib.meshes[1].canopy.ground_cover = false;
        camera.tangent_y = 0.00078;
        camera.tangent_x = 0.00078;
        world.weather.floor_ = 32.0;
        let mut horizon: Array<U32,2> = zero<Array<U32,2>>();
        for i in 0..2 {
            world.weather.falloff = 0.000002*cast<F32>(i);
            let status: AkVkStatus = ak_vk_render_deferred(&mut frame,&world,camera,&lib,false);
            if status.result != 0 { return 7; }
            horizon[i] = frame.pixels[63*128+64];
        }
        if fog_diff(horizon[0],horizon[1]) > 9 { return 8; }
        os_console(utf8_bytes("Vulkan fog base, falloff, meadow sky, crossing and grazing rays passed\n"),false);
        return 0;
    }
}
