module ak.lenscheck
import ak.editor.interaction
native {
    fn main() -> I32 {
        let mut doc: AkDocument = zero<AkDocument>();
        let origin: AkWorldPosition = zero<AkWorldPosition>();
        if !ak_edit_new(&mut doc,false) || !ak_land_create(&mut doc,origin,16.0,32,0.0,17) ||
            !ak_land_scatter(&mut doc,AkPlantBand(false,950,8,8.0,-1.0,1.0,0.6,1.3)) ||
            !ak_land_scatter(&mut doc,AkPlantBand(true,9,13,8.0,-1.0,1.0,0.7,1.3)) { return 1; }
        let mut view: AkView = ak_view_default();
        view.aspect = 1.666667; view.yaw = 0.0; view.pitch = 3.0; view.distance = 6.0;
        view.focus = ak_world_make(0.0,0.5,0.0,1024.0);
        let camera: AkRasterCamera = ak_view_camera(view);
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,400,240) { return 2; }
        doc.live.scene.world.weather = ak_weather_default();
        doc.live.scene.world.weather.water = true;
        let names: Array<Utf8,34> = array<Array<Utf8,34>>("off.ppm","dof.ppm","halo.ppm","ssr-thin.ppm","ssr-thick.ppm",
            "coverage.ppm","halation.ppm","ssr-hits.ppm","bloom.ppm","ddgi.ppm","reflections.ppm","both.ppm",
            "vignette.ppm","ao.ppm","indirect.ppm","voxel.ppm","taa.ppm","motion.ppm","exposure.ppm","lut.ppm",
            "sharpen.ppm","barrel.ppm","eye.ppm","streak.ppm","bloom-final.ppm","color.ppm","tone.ppm",
            "bloom-default.ppm","raster.ppm","pcss.ppm","rt-hard.ppm","rt-5.ppm","rt-24.ppm","rt-48.ppm");
        for n in 0..34 {
            doc.library.policy.probes = 0;
            if n >= 9 && n < 12 { doc.library.policy.probes = cast<U32>(n-8); }
            let mut p: AkPost = ak_post_defaults();
            p.values[2] = 0.0;
            if n == 1 || n == 5 { p.values[14] = 6.0; p.values[15] = 5.0; }
            if n == 2 || n == 6 { p.optics[15] = 1.0; p.optics[17] = 0.2; }
            if n == 3 || n == 4 || n == 7 {
                p.values[11] = 1.0; p.film[10] = 1.0; p.film[9] = 0.001;
                if n != 3 { p.film[9] = 1.2; }
            }
            if n == 8 { p.values[2] = 0.9; p.values[3] = 0.2; }
            if n == 5 { p.inspect = 15; }
            if n == 6 { p.inspect = 77; }
            if n == 7 { p.inspect = 11; }
            if n == 8 { p.inspect = 2; }
            if n == 12 { p.values[7] = 0.8; }
            if n == 13 { p.values[8] = 1.0; }
            if n == 14 || n == 15 { p.values[10] = 1.0; }
            if n == 15 { p.akari[3] = 1.0; }
            if n == 16 { p.values[13] = 0.9; }
            if n == 17 { p.film[0] = 0.7; }
            if n == 18 { p.film[1] = 1.0; }
            if n == 19 {
                doc.live.scene.world.lut.edge = 2; doc.live.scene.world.lut.high = AkVec3(1.0,1.0,1.0);
                for i in 0..8 { push(&mut doc.live.scene.world.lut.colors,AkVec3(cast<F32>(i/4),cast<F32>((i/2)%2),cast<F32>(i%2))); }
                p.film[5] = 1.0;
            }
            if n == 20 { p.film[13] = 0.75; }
            if n == 21 { p.optics[3] = 0.25; }
            if n == 22 { p.optics[7] = 1.0; p.optics[8] = 0.3; }
            if n == 23 { p.optics[11] = 1.0; p.optics[8] = 0.3; }
            if n == 24 { p.values[2] = 0.9; p.values[3] = 0.2; }
            if n == 25 { p.values[5] = 0.1; }
            if n == 26 { p.values[0] = 1.0; }
            if n == 27 { p.values[2] = 0.54; }
            if n >= 28 {
                doc.library.policy.forward_plus = true;
                doc.library.policy.no_pcss = n != 29;
                doc.library.policy.penumbra = 24;
                if n >= 30 {
                    doc.library.policy.rays = 1;
                    doc.library.policy.rt_soft = n != 30;
                    doc.library.policy.rt_penumbra = 5;
                    if n == 32 { doc.library.policy.rt_penumbra = 24; }
                    if n == 33 { doc.library.policy.rt_penumbra = 48; }
                }
            }
            if !ak_post_valid(p) { return 3; }
            doc.live.scene.world.post = p;
            let status: AkVkStatus = ak_vk_render_deferred(&mut frame,&doc.live.scene.world,camera,&doc.library,false);
            if status.result != 0 { os_console(utf8_bytes(status.operation),true); return 4; }
            let mut raw: Buffer<U8> = ak_text_copy(utf8_bytes("P6\n400 240\n255\n"));
            for i in 0..96000 {
                let rgb: U32 = frame.pixels[i];
                push(&mut raw,cast<U8>((rgb>>16)&255));
                push(&mut raw,cast<U8>((rgb>>8)&255));
                push(&mut raw,cast<U8>(rgb&255));
            }
            if os_file_write_atomic(utf8_bytes(names[n]),slice(&raw,0,len(&raw))) != 0 { return 5; }
            os_console(utf8_bytes(names[n]),false);
            if n >= 30 {
                let info: AkPerfRays = frame.perf.memory.shadows.lighting.rays;
                ak_editor_event("Ray mode",cast<I32>(info.mode));
                ak_editor_event("Instances",cast<I32>(info.instances));
                if (info.mode & 1) == 0 || info.instances == 0 {
                    os_console(utf8_bytes("RT unavailable, skipping ray comparisons"),true);
                    return 6;
                }
            }
        }
        return 0;
    }
}
