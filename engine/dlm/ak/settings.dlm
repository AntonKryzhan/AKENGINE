module ak.settings
import ak.asset_path
import ak.clock

native {
    // Graphics overrides are optional AKSETTINGS 1 fields. The same keys drive the
    // inspector, headless edits and the player. Effects use 0=scene, 1=off, 2=on.
    // FSR also accepts 3..7 for Native AA through Ultra Performance.
    record AkGraphics repr(C) { configured: Bool; values: Array<U32,56>; }
    record AkGraphicsRange repr(C) { low: U32; high: U32; step: U32; }

    fn ak_graphics_defaults() -> AkGraphics {
        return AkGraphics(false,array<Array<U32,56>>(
            0,1,1,48,1,1,1,801,0,0,4096,0,
            1,256,1,1,1,1,32,0,0,1,2,64,
            0,0,0,128,2,24,1,1,
            0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,5,9,0,50,801,0));
    }

    fn ak_graphics_key(i: USize) -> Utf8 {
        let keys: Array<Utf8,56> = array<Array<Utf8,56>>(
            "forwardPlus","clustered","volumetrics","volumeSlices","hiZ","meshlets","multiDraw","lodCentiPx",
            "virtualTextures","vramMB","uploadKB","targetFPS","shadows","shadowPages","pcss","contactShadows",
            "shadowCache","localShadows","localFaces","irradianceProbes","reflectionProbes","probeDenoise","probeSpacing","probeBudget",
            "rtShadows","rtReflections","rtgi","rtDistance","rtgiRays","rtgiHistory","restir","svgf",
            "atmosphere","clouds","fog","water","hdr","bloom","gtao","indirect","voxelGI","ssr","fsr","motionBlur",
            "depthOfField","sharpen","autoExposure","lut","scalePercent","rtSoftShadows","rtPenumbra","shadowPenumbra","textureBC3",
            "terrainDetailM","terrainLodCentiPx","shadowDistanceM");
        return keys[i];
    }

    fn ak_graphics_range(i: USize) -> AkGraphicsRange {
        if i == 3 { return AkGraphicsRange(16,64,4); }
        if i == 7 || i == 54 { return AkGraphicsRange(0,801,25); }
        if i == 53 { return AkGraphicsRange(0,8000000,4); }
        if i == 55 { return AkGraphicsRange(0,32768,16); }
        if i == 42 { return AkGraphicsRange(0,7,1); }
        if i == 8 || (i >= 32 && i < 48) { return AkGraphicsRange(0,2,1); }
        if i == 9 { return AkGraphicsRange(0,8192,64); }
        if i == 10 { return AkGraphicsRange(67,65536,256); }
        if i == 11 { return AkGraphicsRange(0,360,5); }
        if i == 13 { return AkGraphicsRange(64,256,16); }
        if i == 18 { return AkGraphicsRange(6,64,2); }
        if i == 22 || i == 28 { return AkGraphicsRange(1,8,1); }
        if i == 23 { return AkGraphicsRange(1,256,8); }
        if i == 27 { return AkGraphicsRange(1,8192,16); }
        if i == 29 { return AkGraphicsRange(1,64,1); }
        if i == 50 || i == 51 { return AkGraphicsRange(1,48,1); }
        if i == 48 { return AkGraphicsRange(0,100,5); }
        return AkGraphicsRange(0,1,1);
    }

    fn ak_graphics_valid(i: USize, n: U64) -> Bool {
        if i >= 56 { return false; }
        let r: AkGraphicsRange = ak_graphics_range(i);
        if n < cast<U64>(r.low) || n > cast<U64>(r.high) { return false; }
        if i == 22 { return (n & (n-1)) == 0; }
        if i == 11 { return n == 0 || n >= 15; }
        if i == 48 { return n == 0 || n >= 25; }
        if i == 55 { return n == 0 || n >= 16; }
        return true;
    }

    fn ak_graphics_index(key: Slice<U8>) -> USize {
        if ak_text_equal(key,utf8_bytes("taa")) { return 42; }
        for i in 0..56 { if ak_text_equal(key,utf8_bytes(ak_graphics_key(i))) { return i; } }
        return 56;
    }

    fn ak_graphics_same(a: &AkGraphics, b: &AkGraphics) -> Bool {
        if a.configured != b.configured { return false; }
        if a.configured { for i in 0..56 { if a.values[i] != b.values[i] { return false; } } }
        return true;
    }

    record AkProjectSettings repr(C) {
        schema: U32;
        name: Buffer<U8>;
        profile: U32;
        meters: F64;
        seconds: F64;
        kilograms: F64;
        camera_relative: Bool;
        reversed_z: Bool;
        clock: AkClockConfig;
        frames_in_flight: U32;
        streaming_update: U64;
        streaming_resident: U64;
        graphics: AkGraphics;
    }

    record AkSettingsRange repr(C) { at: USize; count: USize; }
    record AkSettingsReport repr(C) { errors: U32; warnings: U32; }
    record AkSettingsLoad repr(C) { value: AkProjectSettings; status: I32; line: USize; report: AkSettingsReport; }

    fn ak_settings_default() -> AkProjectSettings {
        return AkProjectSettings(1,ak_text_copy(utf8_bytes("AK Sandbox")),1,1.0,1.0,1.0,true,true,
            AkClockConfig(1.0/60.0,0.25,8),2,8388608,268435456,ak_graphics_defaults());
    }

    fn ak_settings_validate(settings: &AkProjectSettings) -> AkSettingsReport {
        let mut result: AkSettingsReport = zero<AkSettingsReport>();
        if settings.schema == 0 { result.errors = result.errors | 1; }
        if !is_finite(settings.meters) || settings.meters <= 0.0 { result.errors = result.errors | 2; }
        if !is_finite(settings.seconds) || settings.seconds <= 0.0 { result.errors = result.errors | 4; }
        if !is_finite(settings.kilograms) || settings.kilograms <= 0.0 { result.errors = result.errors | 8; }
        if !settings.camera_relative { result.errors = result.errors | 16; }
        if !is_finite(settings.clock.fixed_delta) || settings.clock.fixed_delta <= 0.0 { result.errors = result.errors | 32; }
        if !is_finite(settings.clock.max_frame_delta) || settings.clock.max_frame_delta <= 0.0 { result.errors = result.errors | 64; }
        if settings.clock.max_steps == 0 { result.errors = result.errors | 128; }
        if settings.graphics.configured {
            for i in 0..56 {
                if !ak_graphics_valid(i,cast<U64>(settings.graphics.values[i])) { result.errors = result.errors | 256; }
            }
        }

        if len(&settings.name) == 0 { result.warnings = result.warnings | 1; }
        if settings.meters != 1.0 { result.warnings = result.warnings | 2; }
        if !settings.reversed_z { result.warnings = result.warnings | 4; }
        if settings.clock.max_frame_delta < settings.clock.fixed_delta { result.warnings = result.warnings | 8; }
        if settings.frames_in_flight < 1 || settings.frames_in_flight > 4 { result.warnings = result.warnings | 16; }
        if settings.streaming_resident < settings.streaming_update { result.warnings = result.warnings | 32; }
        return result;
    }

    fn ak_settings_space(byte: U8) -> Bool { return byte == 32 || (byte >= 9 && byte <= 13); }

    fn ak_settings_trim(text: Slice<U8>, start: USize, end: USize) -> AkSettingsRange {
        let mut a: USize = start;
        let mut b: USize = end;
        while a < b && ak_settings_space(text[a]) { a = a + 1; }
        while a < b && ak_settings_space(text[b - 1]) { b = b - 1; }
        return AkSettingsRange(a,b - a);
    }

    fn ak_settings_folded(value: Slice<U8>, expected: Slice<U8>) -> Bool {
        if len(value) != len(expected) { return false; }
        for i in 0..len(value) {
            if ak_asset_lower(value[i]) != expected[i] { return false; }
        }
        return true;
    }

    fn ak_settings_bool(value: Slice<U8>, fallback: Bool) -> Bool {
        if ak_settings_folded(value,utf8_bytes("true")) || ak_settings_folded(value,utf8_bytes("yes")) ||
            ak_settings_folded(value,utf8_bytes("on")) || ak_text_equal(value,utf8_bytes("1")) { return true; }
        if ak_settings_folded(value,utf8_bytes("false")) || ak_settings_folded(value,utf8_bytes("no")) ||
            ak_settings_folded(value,utf8_bytes("off")) || ak_text_equal(value,utf8_bytes("0")) { return false; }
        return fallback;
    }

    fn ak_settings_real(value: Slice<U8>, fallback: F64) -> F64 {
        if len(value) == 0 || value[0] == 43 { return fallback; }
        let mut start: USize = 0;
        if value[0] == 45 { start = 1; }
        let text: Slice<U8> = slice(&value,start,len(value) - start);
        if ak_settings_folded(text,utf8_bytes("inf")) || ak_settings_folded(text,utf8_bytes("infinity")) ||
            ak_settings_folded(text,utf8_bytes("nan")) { return parse_decimal_f64(value); }
        if len(text) >= 5 && ak_settings_folded(slice(&text,0,4),utf8_bytes("nan(")) && text[len(text) - 1] == 41 {
            let mut valid: Bool = true;
            for i in 4..len(text) - 1 {
                let b: U8 = ak_asset_lower(text[i]);
                if !(b >= 97 && b <= 122) && !(b >= 48 && b <= 57) && b != 95 { valid = false; break; }
            }
            if valid { return parse_decimal_f64(value); }
        }
        let parsed: F64 = parse_decimal_f64(value);
        if !is_finite(parsed) { return fallback; }
        if parsed == 0.0 {
            for i in 0..len(text) {
                let b: U8 = text[i];
                if b == 101 || b == 69 { break; }
                if b >= 49 && b <= 57 { return fallback; }
            }
        }
        return parsed;
    }

    fn ak_settings_unsigned(value: Slice<U8>, limit: U64, fallback: U64) -> U64 {
        let parsed: AkTextNumber = ak_text_number(value,10);
        if !parsed.valid || parsed.value > limit { return fallback; }
        return parsed.value;
    }

    fn ak_settings_profile(value: Slice<U8>) -> U32 {
        if ak_settings_folded(value,utf8_bytes("debug")) { return 0; }
        if ak_settings_folded(value,utf8_bytes("release")) { return 2; }
        if ak_settings_folded(value,utf8_bytes("shipping")) { return 3; }
        return 1;
    }

    fn ak_settings_profile_name(value: U32) -> Utf8 {
        if value == 0 { return "Debug"; }
        if value == 2 { return "Release"; }
        if value == 3 { return "Shipping"; }
        return "Development";
    }

    fn ak_settings_apply(settings: &mut AkProjectSettings, field: USize, value: Slice<U8>) -> Unit {
        if len(value) == 0 { return; }
        let u32_max: U64 = 4294967295;
        let u64_max: U64 = 18446744073709551615;
        if field == 0 { settings.schema = cast<U32>(ak_settings_unsigned(value,u32_max,cast<U64>(settings.schema))); }
        else if field == 1 { settings.name = ak_text_copy(value); }
        else if field == 2 { settings.profile = ak_settings_profile(value); }
        else if field == 3 { settings.meters = ak_settings_real(value,settings.meters); }
        else if field == 4 { settings.seconds = ak_settings_real(value,settings.seconds); }
        else if field == 5 { settings.kilograms = ak_settings_real(value,settings.kilograms); }
        else if field == 6 { settings.camera_relative = ak_settings_bool(value,settings.camera_relative); }
        else if field == 7 { settings.reversed_z = ak_settings_bool(value,settings.reversed_z); }
        else if field == 8 { settings.clock.fixed_delta = ak_settings_real(value,settings.clock.fixed_delta); }
        else if field == 9 { settings.clock.max_frame_delta = ak_settings_real(value,settings.clock.max_frame_delta); }
        else if field == 10 {
            settings.clock.max_steps = cast<U32>(ak_settings_unsigned(value,u32_max,cast<U64>(settings.clock.max_steps)));
        } else if field == 11 {
            settings.frames_in_flight = cast<U32>(ak_settings_unsigned(value,u32_max,cast<U64>(settings.frames_in_flight)));
        } else if field == 12 { settings.streaming_update = ak_settings_unsigned(value,u64_max,settings.streaming_update); }
        else if field == 13 { settings.streaming_resident = ak_settings_unsigned(value,u64_max,settings.streaming_resident); }
    }

    fn ak_settings_parse(text: Slice<U8>) -> AkSettingsLoad {
        let names: Array<Utf8,14> = array<Array<Utf8,14>>("schemaVersion","projectName","buildProfile","metersPerUnit",
            "secondsPerUnit","kilogramsPerUnit","cameraRelativeRendering","reversedZ","fixedDeltaSeconds",
            "maxFrameDeltaSeconds","maxFixedStepsPerFrame","maxFramesInFlight","maxStreamingBytesPerUpdate","maxResidentStreamingBytes");
        let mut values: Array<AkSettingsRange,14> = zero<Array<AkSettingsRange,14>>();
        let mut result: AkSettingsLoad = AkSettingsLoad(ak_settings_default(),0,0,zero<AkSettingsReport>());
        let mut pos: USize = 0;
        let mut header: Bool = false;
        let mut seen: Array<Bool,56> = zero<Array<Bool,56>>();
        while pos < len(text) {
            let from: USize = pos;
            while pos < len(text) && text[pos] != 10 { pos = pos + 1; }
            let line: AkSettingsRange = ak_settings_trim(text,from,pos);
            if pos < len(text) { pos = pos + 1; }
            result.line = result.line + 1;
            if line.count == 0 || text[line.at] == 35 { continue; }
            if !header {
                if !ak_text_equal(slice(&text,line.at,line.count),utf8_bytes("AKSETTINGS 1")) {
                    result.status = -10;
                    return move result;
                }
                header = true;
                continue;
            }

            let end: USize = line.at + line.count;
            let mut eq: USize = line.at;
            while eq < end && text[eq] != 61 { eq = eq + 1; }
            if eq == end { result.status = -11; return move result; }
            let key: AkSettingsRange = ak_settings_trim(text,line.at,eq);
            if key.count >= 9 && ak_text_equal(slice(&text,key.at,9),utf8_bytes("graphics.")) {
                let i: USize = ak_graphics_index(slice(&text,key.at+9,key.count-9));
                if i == 56 { continue; }
                let part: AkSettingsRange = ak_settings_trim(text,eq+1,end);
                let n: AkTextNumber = ak_text_number(slice(&text,part.at,part.count),10);
                if seen[i] || !n.valid || !ak_graphics_valid(i,n.value) { result.status = -13; return move result; }
                result.value.graphics.configured = true;
                result.value.graphics.values[i] = cast<U32>(n.value);
                seen[i] = true;
                continue;
            }
            for field in 0..14 {
                if ak_text_equal(slice(&text,key.at,key.count),utf8_bytes(names[field])) {
                    values[field] = ak_settings_trim(text,eq + 1,end);
                    break;
                }
            }
        }
        if result.value.graphics.values[24] != 0 { result.value.graphics.values[12] = 0; }
        if !header { result.status = -10; return move result; }
        for field in 0..14 {
            let range: AkSettingsRange = values[field];
            ak_settings_apply(&mut result.value,field,slice(&text,range.at,range.count));
        }
        result.line = 0;
        result.report = ak_settings_validate(&result.value);
        if result.report.errors != 0 { result.status = -12; }
        return move result;
    }

    fn ak_settings_load(path: Slice<U8>, optional: Bool) -> AkSettingsLoad {
        let file: OsRead = os_file_read(path,67108864);
        if file.status == 0 { return ak_settings_parse(slice(&file.bytes,0,len(&file.bytes))); }
        let mut status: I32 = file.status;
        if optional && status == 2 { status = 0; }
        return AkSettingsLoad(ak_settings_default(),status,0,zero<AkSettingsReport>());
    }

    fn ak_settings_field(output: &mut Buffer<U8>, name: Slice<U8>, value: Slice<U8>) -> Unit {
        ak_text_append(output,name);
        ak_text_append(output,value);
        push(output,U8(10));
    }

    fn ak_settings_write_real(output: &mut Buffer<U8>, name: Slice<U8>, value: F64) -> Unit {
        ak_text_append(output,name);
        assert(os_append_decimal(output,value));
        push(output,U8(10));
    }

    fn ak_settings_write_uint(output: &mut Buffer<U8>, name: Slice<U8>, value: U64) -> Unit {
        ak_text_append(output,name);
        ak_text_unsigned(output,value);
        push(output,U8(10));
    }

    fn ak_graphics_write(output: &mut Buffer<U8>, g: &AkGraphics) -> Unit {
        if !g.configured { return; }
        for i in 0..56 {
            ak_text_append(output,utf8_bytes("graphics."));
            ak_text_append(output,utf8_bytes(ak_graphics_key(i)));
            ak_settings_write_uint(output,utf8_bytes("="),cast<U64>(g.values[i]));
        }
    }

    fn ak_settings_text(settings: &AkProjectSettings) -> Buffer<U8> {
        let mut output: Buffer<U8> = ak_text_copy(utf8_bytes("AKSETTINGS 1\n"));
        ak_settings_write_uint(&mut output,utf8_bytes("schemaVersion="),cast<U64>(settings.schema));
        ak_settings_field(&mut output,utf8_bytes("projectName="),slice(&settings.name,0,len(&settings.name)));
        ak_settings_field(&mut output,utf8_bytes("buildProfile="),utf8_bytes(ak_settings_profile_name(settings.profile)));
        ak_text_append(&mut output,utf8_bytes("distanceUnit=Meter\nangleUnit=RadianInternalDegreeUI\nmassUnit=Kilogram\ntimeUnit=Second\n"));
        ak_settings_write_real(&mut output,utf8_bytes("metersPerUnit="),settings.meters);
        ak_settings_write_real(&mut output,utf8_bytes("secondsPerUnit="),settings.seconds);
        ak_settings_write_real(&mut output,utf8_bytes("kilogramsPerUnit="),settings.kilograms);
        ak_text_append(&mut output,utf8_bytes("handedness=RightHanded\nupAxis=YUp\nmatrixConvention=ColumnMajor\nclipSpace=VulkanZeroToOne\nfrontFace=CounterClockwise\n"));
        if settings.camera_relative { ak_text_append(&mut output,utf8_bytes("cameraRelativeRendering=true\n")); }
        else { ak_text_append(&mut output,utf8_bytes("cameraRelativeRendering=false\n")); }
        if settings.reversed_z { ak_text_append(&mut output,utf8_bytes("reversedZ=true\n")); }
        else { ak_text_append(&mut output,utf8_bytes("reversedZ=false\n")); }
        ak_settings_write_real(&mut output,utf8_bytes("fixedDeltaSeconds="),settings.clock.fixed_delta);
        ak_settings_write_real(&mut output,utf8_bytes("maxFrameDeltaSeconds="),settings.clock.max_frame_delta);
        ak_settings_write_uint(&mut output,utf8_bytes("maxFixedStepsPerFrame="),cast<U64>(settings.clock.max_steps));
        ak_settings_write_uint(&mut output,utf8_bytes("maxFramesInFlight="),cast<U64>(settings.frames_in_flight));
        ak_settings_write_uint(&mut output,utf8_bytes("maxStreamingBytesPerUpdate="),settings.streaming_update);
        ak_settings_write_uint(&mut output,utf8_bytes("maxResidentStreamingBytes="),settings.streaming_resident);
        ak_graphics_write(&mut output,&settings.graphics);
        return move output;
    }

    fn ak_settings_parent(path: Slice<U8>) -> USize {
        let mut parent: USize = 0;
        for i in 0..len(path) { if os_path_separator(path[i]) { parent = i + 1; } }
        if parent == 0 && len(path) >= 2 && os_path_separator(U8(92)) && path[1] == 58 { return 2; }
        return parent;
    }

    // Loose levels in a distributed game can be absent from its project manifest.
    // Only share the existing game profile for sibling Scenes and Assets folders.
    fn ak_settings_scene_path(scene: Slice<U8>, assets: Slice<U8>) -> Buffer<U8> {
        let folder: Slice<U8> = slice(&scene,0,ak_settings_parent(scene));
        let clean: Buffer<U8> = ak_asset_root(folder);
        let dir: Slice<U8> = slice(&clean,0,len(&clean));
        let at: USize = ak_settings_parent(dir);
        if ak_settings_folded(slice(&dir,at,len(dir)-at),utf8_bytes("scenes")) {
            let root: Slice<U8> = slice(&dir,0,at);
            let normalized: Buffer<U8> = ak_asset_root(assets);
            let base: Slice<U8> = slice(&normalized,0,len(&normalized));
            if ak_settings_parent(base) == at && ak_text_equal(root,slice(&base,0,at)) &&
                ak_settings_folded(slice(&base,at,len(base)-at),utf8_bytes("assets")) {
                let game: Buffer<U8> = ak_asset_join(root,utf8_bytes("project.aksettings"));
                if os_file_size(slice(&game,0,len(&game))).status == 0 { return move game; }
            }
        }
        let mut path: Buffer<U8> = ak_text_copy(folder);
        ak_text_append(&mut path,utf8_bytes("project.aksettings"));
        return move path;
    }

    fn ak_settings_save(settings: &AkProjectSettings, path: Slice<U8>) -> I32 {
        if ak_settings_validate(settings).errors != 0 { return -12; }
        let parent: USize = ak_settings_parent(path);
        if parent != 0 {
            let status: I32 = os_make_directories(slice(&path,0,parent));
            if status != 0 { return status; }
        }
        let bytes: Buffer<U8> = ak_settings_text(settings);
        return os_file_write_atomic(path,slice(&bytes,0,len(&bytes)));
    }
}
