module ak.vk_graphics
import ak.settings
import ak.mesh
import ak.atmosphere
import ak.post

native {
    // Project defaults are merged after argument parsing. Explicit switches from
    // the command line stay local to the process and never enter the saved profile.
    fn ak_graphics_policy(g: &AkGraphics, cli: AkGpuPolicy) -> AkGpuPolicy {
        let mut p: AkGpuPolicy = cli;
        if !g.configured { return p; }
        let v: Array<U32,56> = g.values;
        p.bc3 = v[52] != 0;
        p.forward_plus = cli.forward_plus || v[0] != 0;
        p.no_grid = cli.no_grid || v[1] == 0;
        p.no_volume = cli.no_volume || v[2] == 0;
        if p.volume_slices == 0 { p.volume_slices = cast<USize>(v[3]); }
        p.no_hiz = cli.no_hiz || v[4] == 0;
        p.no_clusters = cli.no_clusters || v[5] == 0;
        p.single_draw = cli.single_draw || v[6] == 0;
        if !p.lod_override && v[7] <= 800 { p.lod_override = true; p.error_px = cast<F32>(v[7])*0.01; }
        if !p.terrain_override {
            p.terrain_override = true;
            p.terrain_range = cast<F32>(v[53]);
            p.terrain_error_px = -1.0;
            if v[54] <= 800 { p.terrain_error_px = cast<F32>(v[54])*0.01; }
        }
        if p.virtual_mode == 0 { p.virtual_mode = v[8]; }
        if p.texture_mb == 0 { p.texture_mb = cast<USize>(v[9]); }
        if p.upload_kb == 0 { p.upload_kb = cast<USize>(v[10]); }
        if p.target_ns == 0 && v[11] != 0 { p.target_ns = U64(1000000000)/cast<U64>(v[11]); }
        p.no_shadows = cli.no_shadows || (v[12] == 0 && v[24] == 0 && (cli.rays & 1) == 0);
        p.rt_soft = v[49] != 0; p.rt_penumbra = v[50]; p.penumbra = v[51];
        if p.shadow_range == 0.0 { p.shadow_range = cast<F32>(v[55]); }
        if p.shadow_pages == 0 { p.shadow_pages = cast<USize>(v[13]); }
        p.no_pcss = cli.no_pcss || v[14] == 0;
        p.no_contact = cli.no_contact || v[15] == 0;
        p.no_shadow_cache = cli.no_shadow_cache || v[16] == 0;
        p.no_local = cli.no_local || v[17] == 0;
        if p.local_faces == 0 { p.local_faces = cast<USize>(v[18]); }
        p.probes = cli.probes | v[19] | (v[20] << 1);
        p.raw_probes = cli.raw_probes || v[21] == 0;
        if p.probe_spacing == 0 { p.probe_spacing = cast<USize>(v[22]); }
        if p.probe_budget == 0 { p.probe_budget = cast<USize>(v[23]); }
        p.rays = cli.rays | v[24] | (v[25] << 1) | (v[26] << 2);
        if p.no_shadows { p.rays = p.rays & 6; }
        if p.ray_range == 0 { p.ray_range = cast<USize>(v[27]); }
        if p.gi_rays == 0 { p.gi_rays = v[28]; }
        if p.gi_history == 0 { p.gi_history = v[29]; }
        p.no_restir = cli.no_restir || v[30] == 0;
        p.no_svgf = cli.no_svgf || v[31] == 0;
        return p;
    }

    fn ak_graphics_effect(mode: U32, value: F32, fallback: F32) -> F32 {
        if mode == 1 { return 0.0; }
        if mode == 2 && value <= 0.0 { return fallback; }
        return value;
    }

    fn ak_graphics_weather(g: &AkGraphics, source: AkWeather) -> AkWeather {
        if !g.configured { return source; }
        let mut w: AkWeather = source;
        let v: Array<U32,56> = g.values;
        if v[32] == 1 { w.enabled = false; return w; }
        if v[32] == 2 || v[33] == 2 || v[34] == 2 || v[35] == 2 {
            if !ak_weather_valid(w) { w = ak_weather_default(); }
            w.enabled = true;
        }
        w.clouds = ak_graphics_effect(v[33],w.clouds,0.42);
        w.fog = ak_graphics_effect(v[34],w.fog,0.007);
        if v[35] != 0 { w.water = v[35] == 2; }
        return w;
    }

    fn ak_graphics_post(g: &AkGraphics, source: AkPost) -> AkPost {
        if !g.configured { return source; }
        let mut p: AkPost = source;
        let v: Array<U32,56> = g.values;
        if v[36] == 1 { p.enabled = false; return p; }
        let mut enable: Bool = v[48] != 0 || v[42] >= 3;
        for i in 36..48 { if v[i] == 2 { enable = true; } }
        if enable {
            if !ak_post_valid(p) { p = ak_post_defaults(); }
            p.enabled = true;
        }
        if !p.enabled { return p; }
        p.values[2] = ak_graphics_effect(v[37],p.values[2],0.12);
        p.values[8] = ak_graphics_effect(v[38],p.values[8],1.0);
        p.values[10] = ak_graphics_effect(v[39],p.values[10],1.0);
        p.akari[3] = ak_graphics_effect(v[40],p.akari[3],1.0);
        if v[40] == 2 && v[39] != 1 && p.values[10] == 0.0 { p.values[10] = 1.0; }
        if v[38] == 1 && v[39] == 1 { p.akari[7] = 0.0; }
        p.values[11] = ak_graphics_effect(v[41],p.values[11],0.65);
        if v[42] >= 3 { p.values[13] = ak_fsr_value(cast<USize>(v[42]-2)); }
        else { p.values[13] = ak_graphics_effect(v[42],p.values[13],ak_fsr_value(1)); }
        p.film[0] = ak_graphics_effect(v[43],p.film[0],0.5);
        if v[44] == 1 { p.autofocus = false; }
        p.values[15] = ak_graphics_effect(v[44],p.values[15],2.8);
        p.film[13] = ak_graphics_effect(v[45],p.film[13],0.2);
        p.film[1] = ak_graphics_effect(v[46],p.film[1],1.0);
        p.film[5] = ak_graphics_effect(v[47],p.film[5],1.0);
        if v[48] != 0 && ak_fsr_mode(p) == 0 {
            p.film[6] = cast<F32>(v[48])/100.0;
            if p.film[7] > p.film[6] { p.film[7] = p.film[6]; }
        }
        return p;
    }
}
