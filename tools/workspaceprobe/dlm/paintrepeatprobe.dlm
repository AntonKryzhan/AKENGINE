module ak.paintrepeatprobe
import ak.scene
import ak.residency
import ak.vk_deferred
import ak.profile_export
import std.native_os

native {
    fn stat(out: &mut Buffer<U8>, msg: Utf8, value: USize) -> Unit {
        ak_text_append(out,utf8_bytes(msg)); ak_text_unsigned(out,cast<U64>(value));
    }

    // Four strips on the same terrain, including a sparse channel with its own mask.
    // The right strips use black albedo so only the PBR emission can carry detail.
    fn test_ground(world: &mut AkWorld, lib: &mut AkMeshLibrary, color: Bool, distant: Bool, close_: Bool, cells: USize) -> Unit {
        world.post = ak_post_defaults();
        world.post.enabled = false;
        let id: AkEntityId = ak_ecs_create(world,buffer<U8>(0));
        let mut transform: AkEulerTransform = zero<AkEulerTransform>();
        transform.scale = AkVec3(1.0,1.0,1.0);
        ak_ecs_set_transform(&mut world.entities[0],transform);
        world.entities[0].components = 17;
        let mut t: AkTerrain = ak_terrain_generate(cells,32.0,0.0,41);
        let list: Array<USize,4> = array<Array<USize,4>>(4,24,38,64);
        let channels: Array<USize,4> = array<Array<USize,4>>(0,1,3,11);
        for j in 0..4 {
            let mut l: AkLandLayer = AkLandLayer(channels[j],buffer<U32>(16384),list[j],buffer<U8>(0),buffer<U32>(0));
            // Request a conflicting far start to exercise the transition order.
            if distant { t.distant[channels[j]] = U32(256)+cast<U32>(4+2*j); }
            if close_ { t.close_tiling[channels[j]] = ak_land_close_pack(1+j,100,50); }
            if j == 3 { resize(&mut l.mask,len(&t.heights)); }
            if !color && j >= 2 { resize(&mut l.pbr,49152); }
            for i in 0..16384 {
                let mut value: U32 = 0;
                if i%8 >= 4 { value = 0xffffff; }
                if color || j < 2 { l.pixels[i] = value; }
                else {
                    l.pixels[i] = 0;
                    l.pbr[i] = 0xff8080;
                    l.pbr[16384+i] = 0x00ffff;
                    l.pbr[32768+i] = value;
                }
            }
            push(&mut t.layers,move l);
        }
        for i in 0..len(&t.heights) {
            let band: USize = (i%(cells+1))*4/cells;
            if band > 0 && band < 4 { ak_terrain_paint_sample(&mut t,i,channels[band],1.0,false); }
        }
        let b: AkMeshBinding = AkMeshBinding(len(&lib.meshes),len(&lib.materials));
        push(&mut lib.meshes,ak_mesh_terrain(&t));
        push(&mut lib.materials,ak_mesh_material(AkVec3(1.0,1.0,1.0)));
        push(&mut lib.bindings,b);
        let tex: USize = ak_mesh_land_texture(lib,&t,zero<AkVec3>());
        ak_mesh_land_material(lib,b,tex);
        world.entities[0].terrain = move t;
    }

    fn test_frame(world: &AkWorld, lib: &AkMeshLibrary, frame: &mut AkFrameBuffer, j: USize, close_: Bool) -> I32 {
        let t: &AkTerrain = &world.entities[0].terrain;
        let mut repeats: USize = t.layers[j].repeats;
        let secondary: USize = cast<USize>(t.distant[t.layers[j].channel]&255);
        if close_ { repeats = repeats*(1+j); }
        else if secondary > 0 { repeats = secondary; }
        // One repeat across 256 pixels. Each four-texel stripe covers eight pixels.
        // Crop both margins by 16 pixels to skip the overlap at painted boundaries.
        let x: F64 = cast<F64>(j)*8.0-12.0;
        let camera: AkRasterCamera = AkRasterCamera(ak_world_make(x,16.0/cast<F64>(repeats),0.0,1024.0),
            AkQuat(-0.70710678,0.0,0.0,0.70710678),1.0,1.0,0.01,100.0,true,false,0);
        let result: AkVkStatus = ak_vk_render_deferred(frame,world,camera,lib,false);
        if result.result != 0 { return 10; }
        let mut lo: U32 = 255;
        let mut hi: U32 = 0;
        for i in 16..240 {
            let green: U32 = (frame.pixels[128*256+i] >> 8) & 255;
            if green < lo { lo = green; }
            if green > hi { hi = green; }
        }
        let mut transitions: USize = 0;
        let mut correct: USize = 0;
        let mut old: Bool = false;
        for i in 16..240 {
            let green: U32 = (frame.pixels[128*256+i] >> 8) & 255;
            let v: Bool = green > (lo+hi)/2;
            if i > 16 && old != v { transitions = transitions+1; }
            if v == (i%16 >= 8) { correct = correct+1; }
            old = v;
        }
        let mut out: Buffer<U8> = buffer<U8>(0);
        stat(&mut out,"Tiling ",repeats); stat(&mut out," min ",cast<USize>(lo)); stat(&mut out," max ",cast<USize>(hi));
        stat(&mut out," virtual maps ",cast<USize>(frame.perf.memory.textures.virtual_count));
        stat(&mut out," transitions ",transitions); stat(&mut out," correct/224 ",correct);
        push(&mut out,10);
        os_console(slice(&out,0,len(&out)),false);
        if lib.policy.virtual_mode == 1 && frame.perf.memory.textures.virtual_count == 0 { return 11; }
        if lib.policy.virtual_mode == 2 && frame.perf.memory.textures.virtual_count != 0 { return 12; }
        // Allow a one-pixel shift at each transition from the final response curve.
        if hi < lo+14 || transitions < 27 || transitions > 28 || correct < 196 { return 20+cast<I32>(j); }
        return 0;
    }

    // Keep one repeat of the first scale in view while crossing each band.
    // In a correct blend different endpoint stripes have intermediate brightness.
    fn test_fade(world: &AkWorld, lib: &AkMeshLibrary, frame: &mut AkFrameBuffer, heights: Array<F64,3>, radius: F64) -> I32 {
        let mut levels: Array<U32,768> = zero<Array<U32,768>>();
        for j in 0..3 {
            let tangent: F32 = cast<F32>(radius/heights[j]);
            let camera: AkRasterCamera = AkRasterCamera(ak_world_make(12.0,heights[j],0.0,1024.0),
                AkQuat(-0.70710678,0.0,0.0,0.70710678),tangent,tangent,0.01,256.0,true,false,0);
            let result: AkVkStatus = ak_vk_render_deferred(frame,world,camera,lib,false);
            if result.result != 0 { return 30; }
            for i in 0..256 { levels[j*256+i] = (frame.pixels[128*256+i]>>8)&255; }
        }
        let mut blended: USize = 0;
        let mut correct: USize = 0;
        for i in 16..240 {
            let a: U32 = levels[i]; let m: U32 = levels[256+i]; let b: U32 = levels[512+i];
            if (a > 50) == (i%16 >= 8) { correct = correct+1; }
            if (a+5 < m && m+5 < b) || (b+5 < m && m+5 < a) { blended = blended+1; }
        }
        let mut out: Buffer<U8> = buffer<U8>(0);
        stat(&mut out,"Fade blended pixels ",blended); stat(&mut out," correct/224 ",correct);
        push(&mut out,10); os_console(slice(&out,0,len(&out)),false);
        if correct < 196 || blended < 60 { return 31; }
        return 0;
    }

    fn main() -> I32 {
        let mut world: AkWorld = zero<AkWorld>();
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut color: Bool = false;
        let mut distant: Bool = false;
        let mut close_: Bool = false;
        let mut cells: USize = 64;
        for i in 0..os_arg_count() {
            let arg: Buffer<U8> = os_arg(i);
            let mode: Slice<U8> = slice(&arg,0,len(&arg));
            if ak_text_equal(mode,utf8_bytes("--color")) { color = true; }
            else if ak_text_equal(mode,utf8_bytes("--far")) { distant = true; }
            else if ak_text_equal(mode,utf8_bytes("--near")) { close_ = true; }
            else if ak_text_equal(mode,utf8_bytes("--high")) { cells = 511; }
            else if ak_text_equal(mode,utf8_bytes("--virtual")) { lib.policy.virtual_mode = 1; }
            else if ak_text_equal(mode,utf8_bytes("--direct")) { lib.policy.virtual_mode = 2; }
            else { return 1; }
        }
        test_ground(&mut world,&mut lib,color,distant,close_,cells);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,256,256) { return 2; }
        let mut status: I32 = 0;
        for i in 0..4 {
            let code: I32 = test_frame(&world,&lib,&mut frame,i,close_);
            if code != 0 { status = code; }
        }
        if status == 0 && close_ {
            status = test_fade(&world,&lib,&mut frame,array<Array<F64,3>>(95.0,125.0,150.0),0.0625);
            if status == 0 && distant {
                status = test_fade(&world,&lib,&mut frame,array<Array<F64,3>>(150.0,168.75,190.0),0.25);
            }
        } else if status == 0 && distant {
            status = test_fade(&world,&lib,&mut frame,array<Array<F64,3>>(0.25,1.125,1.5),0.25);
        }
        return status;
    }
}
