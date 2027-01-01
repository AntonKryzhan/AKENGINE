module ak.ownershipprobe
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

    fn gpu_visibility(reversed: Bool) -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        world.post = ak_post_defaults();
        lib.policy.no_hiz = true;
        let mut pixels: Buffer<U32> = buffer<U32>(1);
        pixels[0] = U32(0xffffffff);
        let white: AkTexture = ak_texture_build_mode(AkImage(1,1,move pixels,true),&lib.linear,true);
        push(&mut lib.textures,move white);
        let mut cutout: Buffer<U32> = buffer<U32>(64);
        for i in 0..64 {
            if (i%8+i/8)%2 == 0 { cutout[i] = U32(0xffffffff); }
        }
        let alpha: AkTexture = ak_texture_build(AkImage(8,8,move cutout,true),&lib.linear);
        push(&mut lib.textures,move alpha);
        push(&mut lib.materials,ak_mesh_material(AkVec3(0.85,0.16,0.05)));
        push(&mut lib.materials,ak_mesh_material(AkVec3(0.14,0.21,0.77)));
        lib.materials[1].texture = AkTextureMap(2,1.0,1.0,0.0,0.0,true);
        gpu_add(&mut world,&mut lib,3,AkVec3(0.0,0.0,8.0),AkVec3(8.0,6.0,0.3));
        gpu_add(&mut world,&mut lib,3,AkVec3(0.2,0.0,5.0),AkVec3(4.0,3.0,0.3));
        gpu_add(&mut world,&mut lib,3,AkVec3(-1.1,0.2,4.0),AkVec3(2.0,2.0,0.3));
        lib.bindings[0].material = 2;
        lib.bindings[1].material = 1;
        lib.bindings[2].material = 1;
        let mut camera: AkRasterCamera = ak_raster_camera(&world,321,197,reversed);
        camera.position = ak_world_make(0.0,0.0,0.0,1024.0);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        let mut reference: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,321,197) || !ak_frame_resize(&mut reference,321,197) { return 2; }
        if ak_vk_render_deferred(&mut reference,&world,camera,&lib,false).result != 0 { return 3; }
        // White metal/rough and AO maps are identities, but permit the
        // ownership pass. Compare all pixels including partial edge quads.
        for j in 1..3 {
            lib.materials[j].maps.images[1] = 1;
            lib.materials[j].maps.images[2] = 1;
        }
        let scene: AkVkScene = ak_vk_scene(&world,camera,&lib,true);
        let order: AkVkDrawOrder = ak_vk_draw_order(&scene,false);
        let owners: Buffer<USize> = ak_vk_ownership_list(&scene,&order);
        if len(&owners) < 2 { return 4; }
        if ak_vk_render_deferred(&mut frame,&world,camera,&lib,false).result != 0 { return 5; }
        let mut different: USize = 0;
        for i in 0..len(&frame.pixels) {
            if frame.pixels[i] != reference.pixels[i] { return 6; }
            if frame.pixels[i] != frame.pixels[0] { different = different+1; }
        }
        if different < 500 { return 7; }
        return 0;
    }

    fn land_coverage() -> Bool {
        let mut draw: AkVkDraw = zero<AkVkDraw>();
        draw.material = ak_mesh_material(AkVec3(1.0,1.0,1.0));
        draw.material.texture.index = 1;
        draw.material.maps.images = array<Array<USize,4>>(2,3,3,4);
        draw.material.land_detail = 5;
        if ak_vk_opaque_land(draw) { return false; }
        draw.material.terrain = true;
        if !ak_vk_opaque_land(draw) { return false; }
        let mut scene: AkVkScene = zero<AkVkScene>();
        let mut order: AkVkDrawOrder = zero<AkVkDrawOrder>();
        for i in 0..2 { push(&mut scene.draws,draw); push(&mut order.opaque,i); }
        let generic: Buffer<USize> = ak_vk_ownership_list(&scene,&order);
        let direct: Buffer<USize> = ak_vk_ownership_select(&scene,&order,true);
        if len(&generic) != 2 || len(&direct) != 0 { return false; }
        draw.material.shader = 1;
        if ak_vk_opaque_land(draw) { return false; }
        draw.material.shader = 0; draw.material.effect = 1;
        if ak_vk_opaque_land(draw) { return false; }
        draw.material.effect = 0; draw.material.surface.blend = true;
        if ak_vk_opaque_land(draw) { return false; }
        draw.material.surface.blend = false; draw.material.maps.images[2] = 0;
        return !ak_vk_opaque_land(draw);
    }

    fn main() -> I32 {
        if !land_coverage() { return 20; }
        let first: I32 = gpu_visibility(false);
        if first != 0 { return first; }
        let second: I32 = gpu_visibility(true);
        if second != 0 { return second+10; }
        os_console(utf8_bytes("Ownership resolve, cutouts, both depth directions and odd-size quads pixel-identical\n"),false);
        return 0;
    }
}
