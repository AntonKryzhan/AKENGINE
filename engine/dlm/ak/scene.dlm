module ak.scene
import ak.ecs
import ak.hierarchy
import ak.physics
import ak.character
import ak.world
import ak.text
import std.native_os

native {
    record AkSceneHeader repr(C) { version: U32; next: USize; }
    record AkSceneSpan repr(C) { start: USize; count: USize; decoded: USize; quoted: Bool; }
    record AkSceneCursor repr(C) { next: USize; valid: Bool; }
    record AkSceneInteger repr(C) { magnitude: U64; negative: Bool; valid: Bool; }

    // Kind 0 is end of input. The others are name, entity, worldpos, camera, light, mesh, bounds.
    record AkSceneFields repr(C) {
        kind: U32;
        id: AkEntityId;
        values: Array<F32,9>;
        world: AkWorldPosition;
        light: U32;
        flag: Bool;
    }
    record AkSceneRead repr(C) {
        fields: AkSceneFields;
        first: AkSceneSpan;
        second: AkSceneSpan;
        next: USize;
        valid: Bool;
    }
    record AkScene repr(C) { name: Buffer<U8>; world: AkWorld; physics: AkPhysicsWorld; characters: AkCharacterSystem; }
    record AkSceneLoad repr(C) { scene: AkScene; status: I32; offset: USize; }
    record AkSceneMapSlot repr(C) { key: U64; entity: AkEntityId; }
    record AkSceneMap repr(C) { slots: Buffer<AkSceneMapSlot>; used: USize; }

    fn ak_scene_space(c: U8) -> Bool { return c == 32 || (c >= 9 && c <= 13); }

    fn ak_scene_skip_space(input: Slice<U8>, cursor: &mut AkSceneCursor) -> Unit {
        while cursor.next < len(input) && ak_scene_space(input[cursor.next]) {
            cursor.next = cursor.next + 1;
        }
    }

    fn ak_scene_word(input: Slice<U8>, cursor: &mut AkSceneCursor) -> AkSceneSpan {
        ak_scene_skip_space(input, cursor);
        let start: USize = cursor.next;
        while cursor.next < len(input) && !ak_scene_space(input[cursor.next]) {
            cursor.next = cursor.next + 1;
        }
        let count: USize = cursor.next - start;
        if count == 0 { cursor.valid = false; }
        return AkSceneSpan(start, count, count, false);
    }

    fn ak_scene_text(input: Slice<U8>, cursor: &mut AkSceneCursor, allow_quotes: Bool) -> AkSceneSpan {
        ak_scene_skip_space(input, cursor);
        if !allow_quotes || cursor.next == len(input) || input[cursor.next] != 34 {
            return ak_scene_word(input, cursor);
        }

        let start: USize = cursor.next + 1;
        let mut i: USize = start;
        let mut decoded: USize = 0;
        while i < len(input) {
            let c: U8 = input[i];
            if c == 34 {
                cursor.next = i + 1;
                return AkSceneSpan(start, i - start, decoded, true);
            }
            if c == 92 { i = i + 1; }
            if i == len(input) { break; }
            i = i + 1;
            decoded = decoded + 1;
        }
        cursor.next = len(input);
        cursor.valid = false;
        return zero<AkSceneSpan>();
    }

    fn ak_scene_equals(input: Slice<U8>, span: AkSceneSpan, expected: Slice<U8>) -> Bool {
        if span.count != len(expected) { return false; }
        for i in 0..span.count {
            if input[span.start + i] != expected[i] { return false; }
        }
        return true;
    }

    fn ak_scene_integer(input: Slice<U8>, span: AkSceneSpan) -> AkSceneInteger {
        let end: USize = span.start + span.count;
        let mut i: USize = span.start;
        if i == end { return zero<AkSceneInteger>(); }
        let negative: Bool = input[i] == 45;
        if negative || input[i] == 43 { i = i + 1; }
        if i == end { return zero<AkSceneInteger>(); }
        let mut magnitude: U64 = 0;
        while i < end {
            let c: U8 = input[i];
            if c < 48 || c > 57 { return zero<AkSceneInteger>(); }
            let digit: U64 = cast<U64>(c - 48);
            if magnitude > (U64(18446744073709551615) - digit) / 10 {
                return zero<AkSceneInteger>();
            }
            magnitude = magnitude * 10 + digit;
            i = i + 1;
        }
        return AkSceneInteger(magnitude, negative, true);
    }

    fn ak_scene_u32(input: Slice<U8>, cursor: &mut AkSceneCursor) -> U32 {
        let span: AkSceneSpan = ak_scene_word(input, cursor);
        let integer: AkSceneInteger = ak_scene_integer(input, span);
        if !integer.valid || integer.magnitude > 4294967295 { cursor.valid = false; return 0; }
        let value: U32 = cast<U32>(integer.magnitude);
        if integer.negative { return wrapping_sub(U32(0), value); }
        return value;
    }

    fn ak_region_number(input: Slice<U8>, cursor: &mut AkSceneCursor) -> U32 {
        let v: AkSceneInteger = ak_scene_integer(input,ak_scene_word(input,cursor));
        if !v.valid || v.negative || v.magnitude > 4294967295 { cursor.valid = false; return 0; }
        return cast<U32>(v.magnitude);
    }

    fn ak_scene_i64(input: Slice<U8>, cursor: &mut AkSceneCursor) -> I64 {
        let span: AkSceneSpan = ak_scene_word(input, cursor);
        let integer: AkSceneInteger = ak_scene_integer(input, span);
        if !integer.valid || integer.magnitude > 9223372036854775808 {
            cursor.valid = false;
            return 0;
        }
        if integer.magnitude == 9223372036854775808 {
            if integer.negative { return -9223372036854775807 - 1; }
            cursor.valid = false;
            return 0;
        }
        let value: I64 = cast<I64>(integer.magnitude);
        if integer.negative { return -value; }
        return value;
    }

    fn ak_scene_flag(input: Slice<U8>, cursor: &mut AkSceneCursor) -> Bool {
        let value: I64 = ak_scene_i64(input, cursor);
        if value < -2147483648 || value > 2147483647 { cursor.valid = false; }
        return value != 0;
    }

    fn ak_scene_kind(input: Slice<U8>, command: AkSceneSpan, version: U32) -> U32 {
        if ak_scene_equals(input, command, utf8_bytes("name")) { return 1; }
        if ak_scene_equals(input, command, utf8_bytes("entity")) { return 2; }
        if version >= 4 && ak_scene_equals(input, command, utf8_bytes("worldpos")) { return 3; }
        if version >= 3 && ak_scene_equals(input, command, utf8_bytes("camera")) { return 4; }
        if version >= 3 && ak_scene_equals(input, command, utf8_bytes("light")) { return 5; }
        if version >= 3 && ak_scene_equals(input, command, utf8_bytes("mesh")) { return 6; }
        if version >= 6 && ak_scene_equals(input, command, utf8_bytes("bounds")) { return 7; }
        if version >= 20 && ak_scene_equals(input,command,utf8_bytes("film")) { return 28; }
        if version >= 20 && ak_scene_equals(input,command,utf8_bytes("lut3d")) { return 29; }
        if version >= 26 {
            if ak_scene_equals(input,command,utf8_bytes("vfx")) { return 43; }
            if ak_scene_equals(input,command,utf8_bytes("decal")) { return 44; }
            if ak_scene_equals(input,command,utf8_bytes("trail")) { return 45; }
        }
        if version >= 25 {
            if ak_scene_equals(input,command,utf8_bytes("navigation")) { return 39; }
            if ak_scene_equals(input,command,utf8_bytes("navsource")) { return 40; }
            if ak_scene_equals(input,command,utf8_bytes("agent")) { return 41; }
            if ak_scene_equals(input,command,utf8_bytes("task")) { return 42; }
        }
        if version >= 24 {
            if ak_scene_equals(input,command,utf8_bytes("sound")) { return 35; }
            if ak_scene_equals(input,command,utf8_bytes("bus")) { return 36; }
            if ak_scene_equals(input,command,utf8_bytes("timeline")) { return 37; }
            if ak_scene_equals(input,command,utf8_bytes("key")) { return 38; }
        }
        if version >= 23 && ak_scene_equals(input,command,utf8_bytes("widget")) { return 34; }
        if version >= 35 && ak_scene_equals(input,command,utf8_bytes("rotor")) { return 53; }
        if version >= 35 && ak_scene_equals(input,command,utf8_bytes("fracture")) { return 54; }
        if version >= 43 && ak_scene_equals(input,command,utf8_bytes("leaflight")) { return 63; }
        if version >= 42 && ak_scene_equals(input,command,utf8_bytes("simlod")) { return 62; }
        if version >= 41 && ak_scene_equals(input,command,utf8_bytes("navrouting")) { return 61; }
        if version >= 40 && ak_scene_equals(input,command,utf8_bytes("navtiles")) { return 60; }
        if version >= 39 && ak_scene_equals(input,command,utf8_bytes("region")) { return 59; }
        if version >= 38 && ak_scene_equals(input,command,utf8_bytes("volumetric")) { return 57; }
        if version >= 36 && ak_scene_equals(input,command,utf8_bytes("geosky")) { return 56; }
        if version >= 36 && ak_scene_equals(input,command,utf8_bytes("modules")) { return 55; }
        if version >= 34 && ak_scene_equals(input,command,utf8_bytes("weapon")) { return 51; }
        if version >= 34 && ak_scene_equals(input,command,utf8_bytes("barrier")) { return 52; }
        if version >= 33 && ak_scene_equals(input,command,utf8_bytes("health")) { return 50; }
        if version >= 32 && ak_scene_equals(input,command,utf8_bytes("pool")) { return 49; }
        if version >= 30 && ak_scene_equals(input,command,utf8_bytes("autofocus")) { return 48; }
        if version >= 30 && ak_scene_equals(input,command,utf8_bytes("optics")) { return 47; }
        if version >= 38 && ak_scene_equals(input,command,utf8_bytes("palette")) { return 58; }
        if version >= 29 && ak_scene_equals(input,command,utf8_bytes("plant")) { return 46; }
        if version >= 22 && ak_scene_equals(input,command,utf8_bytes("parent")) { return 32; }
        if version >= 22 && ak_scene_equals(input,command,utf8_bytes("prefab")) { return 33; }
        if version >= 21 && ak_scene_equals(input,command,utf8_bytes("behaviour")) { return 31; }
        if version >= 20 && ak_scene_equals(input,command,utf8_bytes("shot")) { return 30; }
        if version >= 19 && ak_scene_equals(input,command,utf8_bytes("akari")) { return 27; }
        if version >= 18 && ak_scene_equals(input,command,utf8_bytes("post")) { return 26; }
        if version >= 17 && ak_scene_equals(input,command,utf8_bytes("environment")) { return 25; }
        if version >= 16 && ak_scene_equals(input,command,utf8_bytes("terrain")) { return 24; }
        if version >= 15 && ak_scene_equals(input,command,utf8_bytes("shader")) { return 23; }
        if version >= 14 && ak_scene_equals(input,command,utf8_bytes("maps")) { return 22; }
        if version >= 13 && ak_scene_equals(input,command,utf8_bytes("morph")) { return 21; }
        if version >= 12 && ak_scene_equals(input,command,utf8_bytes("animator")) { return 19; }
        if version >= 12 && ak_scene_equals(input,command,utf8_bytes("ik")) { return 20; }
        if version >= 11 && ak_scene_equals(input,command,utf8_bytes("emitter")) { return 17; }
        if version >= 11 && ak_scene_equals(input,command,utf8_bytes("surface")) { return 18; }
        if version >= 10 && ak_scene_equals(input,command,utf8_bytes("anim")) { return 16; }
        if version >= 9 && ak_scene_equals(input,command,utf8_bytes("script")) { return 15; }
        if version >= 8 {
            if ak_scene_equals(input,command,utf8_bytes("sprite")) { return 13; }
            if ak_scene_equals(input,command,utf8_bytes("camera2d")) { return 14; }
        }
        if version >= 7 {
            if ak_scene_equals(input,command,utf8_bytes("physics")) { return 8; }
            if ak_scene_equals(input,command,utf8_bytes("body")) { return 9; }
            if ak_scene_equals(input,command,utf8_bytes("collider")) { return 10; }
            if ak_scene_equals(input,command,utf8_bytes("distance")) { return 11; }
            if ak_scene_equals(input,command,utf8_bytes("character")) { return 12; }
        }
        return 0;
    }

    fn ak_scene_float_count(kind: U32) -> USize {
        if kind == 2 { return 9; }
        if kind == 4 { return 3; }
        if kind == 5 { return 7; }
        if kind == 7 { return 6; }
        return 0;
    }

    fn ak_scene_f32(input: Slice<U8>, cursor: &mut AkSceneCursor) -> F32 {
        let span: AkSceneSpan = ak_scene_word(input, cursor);
        if !cursor.valid { return 0.0; }
        let value: F32 = parse_decimal_f32(slice(&input, span.start, span.count));
        if !is_finite(value) { cursor.valid = false; }
        return value;
    }

    fn ak_scene_f64(input: Slice<U8>, cursor: &mut AkSceneCursor) -> F64 {
        let span: AkSceneSpan = ak_scene_word(input, cursor);
        if !cursor.valid { return 0.0; }
        let value: F64 = parse_decimal_f64(slice(&input, span.start, span.count));
        if !is_finite(value) { cursor.valid = false; }
        return value;
    }

    fn ak_scene_read_header(input: Slice<U8>) -> AkSceneHeader {
        let mut cursor: AkSceneCursor = AkSceneCursor(0, true);
        let magic: AkSceneSpan = ak_scene_word(input, &mut cursor);
        if !ak_scene_equals(input, magic, utf8_bytes("AKSCENE")) { return zero<AkSceneHeader>(); }
        let version: I64 = ak_scene_i64(input, &mut cursor);
        if !cursor.valid || version < 1 || version > 47 { return zero<AkSceneHeader>(); }
        return AkSceneHeader(cast<U32>(version), cursor.next);
    }

    fn ak_scene_read_next(input: Slice<U8>, start: USize, version: U32) -> AkSceneRead {
        return ak_scene_read_record(input,start,version,false);
    }

    fn ak_scene_read_record(input: Slice<U8>, start: USize, version: U32, strict: Bool) -> AkSceneRead {
        let mut result: AkSceneRead = zero<AkSceneRead>();
        let count: USize = len(input);
        if start > count || version < 1 || version > 47 { return result; }
        let mut cursor: AkSceneCursor = AkSceneCursor(start, true);

        ak_scene_skip_space(input, &mut cursor);
        while cursor.next < count {
            let command: AkSceneSpan = ak_scene_word(input, &mut cursor);
            let kind: U32 = ak_scene_kind(input, command, version);
            if kind != 0 {
                result.fields.kind = kind;
                break;
            }
            if strict { return result; }
            while cursor.next < count && input[cursor.next] != 10 { cursor.next = cursor.next + 1; }
            ak_scene_skip_space(input, &mut cursor);
        }

        let kind: U32 = result.fields.kind;
        if kind >= 8 {
            result.next = cursor.next;
            result.valid = cursor.valid;
            return result;
        }
        if kind > 1 {
            result.fields.id.index = ak_scene_u32(input, &mut cursor);
            if version >= 5 { result.fields.id.generation = ak_scene_u32(input, &mut cursor); }
        }
        if kind == 1 || kind == 2 || kind == 6 { result.first = ak_scene_text(input, &mut cursor, version >= 2); }
        if kind == 6 { result.second = ak_scene_text(input, &mut cursor, true); }
        if kind == 3 {
            result.fields.world.cell.x = ak_scene_i64(input, &mut cursor);
            result.fields.world.cell.y = ak_scene_i64(input, &mut cursor);
            result.fields.world.cell.z = ak_scene_i64(input, &mut cursor);
            result.fields.world.x = ak_scene_f64(input, &mut cursor);
            result.fields.world.y = ak_scene_f64(input, &mut cursor);
            result.fields.world.z = ak_scene_f64(input, &mut cursor);
        }
        if kind == 5 {
            let light: AkSceneSpan = ak_scene_word(input, &mut cursor);
            if ak_scene_equals(input, light, utf8_bytes("point")) { result.fields.light = 1; }
            if ak_scene_equals(input, light, utf8_bytes("spot")) { result.fields.light = 2; }
            if strict && result.fields.light == 0 && !ak_scene_equals(input,light,utf8_bytes("directional")) { return result; }
        }
        for i in 0..ak_scene_float_count(kind) { result.fields.values[i] = ak_scene_f32(input, &mut cursor); }
        if kind == 3 || kind == 4 { result.fields.flag = ak_scene_flag(input, &mut cursor); }
        result.next = cursor.next;
        result.valid = cursor.valid;
        return result;
    }

    fn ak_scene_decode_text(input: Slice<U8>, span: AkSceneSpan) -> Buffer<U8> {
        let mut output: Buffer<U8> = buffer<U8>(span.decoded);
        let mut at: USize = span.start;
        for i in 0..span.decoded {
            if span.quoted && input[at] == 92 { at = at + 1; }
            output[i] = input[at];
            at = at + 1;
        }
        return move output;
    }

    fn ak_scene_emit_signed(output: &mut Buffer<U8>, value: I64) -> Unit {
        push(output, U8(32));
        ak_text_signed(output, value);
    }

    fn ak_scene_emit_real(output: &mut Buffer<U8>, value: F64) -> Bool {
        push(output, U8(32));
        return os_append_decimal(output, value);
    }

    fn ak_scene_command(kind: U32) -> Utf8 {
        if kind == 1 { return "name "; }
        if kind == 2 { return "entity "; }
        if kind == 3 { return "worldpos "; }
        if kind == 4 { return "camera "; }
        if kind == 5 { return "light "; }
        if kind == 6 { return "mesh "; }
        if kind == 7 { return "bounds "; }
        return "";
    }

    fn ak_scene_light(light: U32) -> Utf8 {
        if light == 1 { return " point"; }
        if light == 2 { return " spot"; }
        return " directional";
    }

    fn ak_scene_emit_record(output: &mut Buffer<U8>, fields: AkSceneFields, first: Slice<U8>,
        second: Slice<U8>) -> Bool {
        let kind: U32 = fields.kind;
        if kind == 0 || kind > 7 { return false; }
        ak_text_append(output, utf8_bytes(ak_scene_command(kind)));
        if kind > 1 {
            ak_text_unsigned(output, cast<U64>(fields.id.index));
            push(output, U8(32));
            ak_text_unsigned(output, cast<U64>(fields.id.generation));
        }
        if kind == 1 || kind == 2 || kind == 6 {
            if kind != 1 { push(output, U8(32)); }
            ak_text_quoted(output, first);
        }
        if kind == 6 {
            push(output, U8(32));
            ak_text_quoted(output, second);
        }
        if kind == 3 {
            ak_scene_emit_signed(output, fields.world.cell.x);
            ak_scene_emit_signed(output, fields.world.cell.y);
            ak_scene_emit_signed(output, fields.world.cell.z);
            if !ak_scene_emit_real(output, fields.world.x)
                || !ak_scene_emit_real(output, fields.world.y)
                || !ak_scene_emit_real(output, fields.world.z) { return false; }
        }
        if kind == 5 { ak_text_append(output, utf8_bytes(ak_scene_light(fields.light))); }
        for i in 0..ak_scene_float_count(kind) {
            if !ak_scene_emit_real(output, cast<F64>(fields.values[i])) { return false; }
        }
        if kind == 3 || kind == 4 {
            if fields.flag { ak_text_append(output, utf8_bytes(" 1")); }
            else { ak_text_append(output, utf8_bytes(" 0")); }
        }
        push(output, U8(10));
        return true;
    }

    fn ak_scene_slot(slots: &Buffer<AkSceneMapSlot>, key: U64) -> USize {
        let count: USize = len(slots);
        let mut hash: U64 = wrapping_mul(key ^ (key >> 33), U64(18397679294719823053));
        hash = hash ^ (hash >> 29);
        let mut at: USize = cast<USize>(hash) & (count - 1);
        while slots[at].entity.index != 0 && slots[at].key != key { at = (at + 1) & (count - 1); }
        return at;
    }

    fn ak_scene_id_key(id: AkEntityId) -> U64 {
        return (cast<U64>(id.index) << 32) | cast<U64>(id.generation);
    }

    fn ak_scene_map_set(map: &mut AkSceneMap, file_id: AkEntityId, id: AkEntityId) -> Unit {
        let count: USize = len(&map.slots);
        if count == 0 { resize(&mut map.slots, 16); }
        else if map.used >= count / 2 {
            let mut next: Buffer<AkSceneMapSlot> = buffer<AkSceneMapSlot>(count * 2);
            for i in 0..count {
                let slot: AkSceneMapSlot = map.slots[i];
                if slot.entity.index != 0 {
                    let at: USize = ak_scene_slot(&next, slot.key);
                    next[at] = slot;
                }
            }
            map.slots = move next;
        }
        let key: U64 = ak_scene_id_key(file_id);
        let at: USize = ak_scene_slot(&map.slots, key);
        if map.slots[at].entity.index == 0 { map.used = map.used + 1; }
        map.slots[at] = AkSceneMapSlot(key, id);
    }

    fn ak_scene_map_get(map: &AkSceneMap, file_id: AkEntityId) -> AkEntityId {
        if len(&map.slots) == 0 { return zero<AkEntityId>(); }
        return map.slots[ak_scene_slot(&map.slots, ak_scene_id_key(file_id))].entity;
    }

    fn ak_scene_apply(entity: &mut AkEntity, input: Slice<U8>, record_: AkSceneRead) -> Unit {
        let fields: AkSceneFields = record_.fields;
        let v: Array<F32,9> = fields.values;
        if fields.kind == 2 {
            ak_ecs_set_transform(entity, AkEulerTransform(AkVec3(v[0], v[1], v[2]), AkVec3(v[3], v[4], v[5]),
                AkVec3(v[6], v[7], v[8])));
        } else if fields.kind == 3 {
            ak_ecs_set_position(entity, fields.world, fields.flag);
        } else if fields.kind == 4 {
            ak_ecs_set_camera(entity, AkEntityCamera(v[0], v[1], v[2], fields.flag));
        } else if fields.kind == 5 {
            ak_ecs_set_light(entity, AkEntityLight(fields.light, v[0], AkVec3(v[1], v[2], v[3]), v[4], v[5], v[6]));
        } else if fields.kind == 6 {
            let mesh: Buffer<U8> = ak_scene_decode_text(input, record_.first);
            let material: Buffer<U8> = ak_scene_decode_text(input, record_.second);
            ak_ecs_set_mesh(entity, AkEntityMesh(move mesh, move material));
        } else if fields.kind == 7 {
            ak_ecs_set_bounds(entity, AkVec3(v[0], v[1], v[2]), AkVec3(v[3], v[4], v[5]));
        }
    }

    fn ak_scene_read_vec3(input: Slice<U8>, cursor: &mut AkSceneCursor) -> AkVec3 {
        let x: F32 = ak_scene_f32(input,cursor);
        let y: F32 = ak_scene_f32(input,cursor);
        let z: F32 = ak_scene_f32(input,cursor);
        return AkVec3(x,y,z);
    }

    fn ak_scene_read_id(input: Slice<U8>, cursor: &mut AkSceneCursor, map: &AkSceneMap) -> AkEntityId {
        let index: U32 = ak_scene_u32(input,cursor);
        let generation: U32 = ak_scene_u32(input,cursor);
        return ak_scene_map_get(map,AkEntityId(index,generation));
    }

    fn ak_scene_read_character(input: Slice<U8>, cursor: &mut AkSceneCursor, characters: &mut AkCharacterSystem,
        physics: &mut AkPhysicsWorld, body: USize) -> Bool {
        let flags: U32 = ak_scene_u32(input,cursor);
        let mut config: AkCharacterConfig = zero<AkCharacterConfig>();
        config.skin = ak_scene_f32(input,cursor);
        config.step = ak_scene_f32(input,cursor);
        config.snap = ak_scene_f32(input,cursor);
        config.slope_degrees = ak_scene_f32(input,cursor);
        config.speed = ak_scene_f32(input,cursor);
        config.acceleration = ak_scene_f32(input,cursor);
        config.air_acceleration = ak_scene_f32(input,cursor);
        config.gravity_scale = ak_scene_f32(input,cursor);
        config.jump_speed = ak_scene_f32(input,cursor);
        config.iterations = ak_scene_u32(input,cursor);
        config.query_flags = ak_scene_u32(input,cursor);
        let desired: AkVec3 = ak_scene_read_vec3(input,cursor);
        return cursor.valid && ak_character_add(characters,physics,body,flags,config,desired);
    }

    // AKSCENE 45 keeps the small-grid text layout. Larger grids use blocks of
    // 192 samples, packed low bits first into printable bytes 48..111.
    // '=' repeats one sample across a block, ':' carries all samples.
    fn ak_scene_grid_read(input: Slice<U8>, cursor: &mut AkSceneCursor, words: &mut Array<U32,192>,
        remaining: USize, width: USize) -> Bool {
        let mut count: USize = remaining;
        if count > 192 { count = 192; }
        ak_scene_skip_space(input,cursor);
        if !cursor.valid || cursor.next >= len(input) { return false; }
        let mode: U8 = input[cursor.next];
        if mode != 61 && mode != 58 { return false; }
        let mut n: USize = count;
        if mode == 61 { n = 1; }
        let mut at: USize = cursor.next+1;
        let size: USize = (n*width+5)/6;
        if size >= len(input)-at || !ak_scene_space(input[at+size]) { return false; }
        // Whole RGB and height blocks end on a 24-bit boundary. Decode four
        // digits at once, using only 32-bit operations in the inner loop.
        if n == 192 && (width == 24 || width == 32) {
            let mut index: USize = 0;
            let mut carry: U32 = 0;
            for j in 0..size/4 {
                let a: U8 = input[at]; let b: U8 = input[at+1];
                let c: U8 = input[at+2]; let d: U8 = input[at+3];
                if a < 48 || a > 111 || b < 48 || b > 111 || c < 48 || c > 111 || d < 48 || d > 111 { return false; }
                at = at+4;
                let piece: U32 = cast<U32>(a-48) | (cast<U32>(b-48)<<6) | (cast<U32>(c-48)<<12) | (cast<U32>(d-48)<<18);
                if width == 24 { (*words)[index] = piece; }
                else if j%4 == 0 { carry = piece; continue; }
                else if j%4 == 1 { (*words)[index] = carry | ((piece&255)<<24); carry = piece>>8; }
                else if j%4 == 2 { (*words)[index] = carry | ((piece&65535)<<16); carry = piece>>16; }
                else { (*words)[index] = carry | (piece<<8); }
                index = index+1;
            }
            cursor.next = at;
            return index == count;
        }
        let mask: U64 = (U64(1) << cast<U64>(width))-1;
        let mut pending: U64 = 0;
        let mut ready: USize = 0;
        for i in 0..n {
            while ready < width {
                let c: U8 = input[at];
                if c < 48 || c > 111 { return false; }
                pending = pending | (cast<U64>(c-48) << cast<U64>(ready));
                ready = ready+6; at = at+1;
            }
            (*words)[i] = cast<U32>(pending & mask);
            pending = pending >> cast<U64>(width);
            ready = ready-width;
        }
        if pending != 0 { return false; }
        if mode == 61 { for i in 1..count { (*words)[i] = (*words)[0]; } }
        cursor.next = at;
        return true;
    }

    fn ak_scene_grid_write(output: &mut Buffer<U8>, words: &Array<U32,192>, count: USize, width: USize) -> Bool {
        let mut n: USize = 1;
        for i in 1..count {
            if (*words)[i] != (*words)[0] { n = count; break; }
        }
        if len(output)+2+(n*width+5)/6 > 536870912 { return false; }
        push(output,U8(10));
        if n == 1 { push(output,U8(61)); } else { push(output,U8(58)); }
        let mut pending: U64 = 0;
        let mut ready: USize = 0;
        for i in 0..n {
            pending = pending | (cast<U64>((*words)[i]) << cast<U64>(ready));
            ready = ready+width;
            while ready >= 6 {
                push(output,cast<U8>(U64(48)+(pending & 63)));
                pending = pending >> 6;
                ready = ready-6;
            }
        }
        if ready != 0 { push(output,cast<U8>(U64(48)+pending)); }
        return true;
    }

    fn ak_scene_read_canvas(input: Slice<U8>, cursor: &mut AkSceneCursor, world: &mut AkWorld,
        map: &AkSceneMap, kind: U32, version: U32, grid_bytes: &mut USize) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,cursor,map);
        if !cursor.valid || ak_ecs_row(&*world,id) == 0 { return false; }
        let entity: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        if kind == 24 {
            if entity.terrain.cells != 0 || (entity.components & U32(80)) != 16 { return false; }
            let cells: USize = cast<USize>(ak_scene_u32(input,cursor));
            let size: F32 = ak_scene_f32(input,cursor);
            let seed: U32 = ak_scene_u32(input,cursor);
            if !cursor.valid || !ak_terrain_valid(cells,size) || (cells > 256 && version < 45) { return false; }
            let large: Bool = cells > 256;
            let samples: USize = (cells+1)*(cells+1);
            if large {
                if 4*samples > *grid_bytes { return false; }
                *grid_bytes = *grid_bytes-4*samples;
            }
            let mut words: Array<U32,192> = zero<Array<U32,192>>();
            let mut field: Buffer<F32> = buffer<F32>(samples);
            for i in 0..len(&field) {
                let mut v: F32 = 0.0;
                if large {
                    if i%192 == 0 && !ak_scene_grid_read(input,cursor,&mut words,samples-i,32) { return false; }
                    v = from_bits<F32>(words[i%192]);
                } else { v = ak_scene_f32(input,cursor); }
                if !cursor.valid || !is_finite(v) || abs(v) > 32768.0 { return false; }
                field[i] = v;
            }
            let mut paint: Buffer<U32> = buffer<U32>(0);
            let mut nodes: Buffer<AkLandNode> = buffer<AkLandNode>(0);
            let mut layers: Buffer<AkLandLayer> = buffer<AkLandLayer>(0);
            let mut distant: Array<U32,12> = zero<Array<U32,12>>();
            let mut close_tiling: Array<U32,12> = zero<Array<U32,12>>();
            if version >= 27 {
                let count: USize = cast<USize>(ak_scene_u32(input,cursor));
                if !cursor.valid || (count != 0 && count != len(&field)) { return false; }
                if large {
                    if 4*count > *grid_bytes { return false; }
                    *grid_bytes = *grid_bytes-4*count;
                }
                resize(&mut paint,count);
                for i in 0..count {
                    let mut c: U32 = 0;
                    if large {
                        if i%192 == 0 && !ak_scene_grid_read(input,cursor,&mut words,count-i,24) { return false; }
                        c = words[i%192];
                    } else { c = ak_scene_u32(input,cursor); }
                    if !cursor.valid || c > 16777215 || (c & 255)+((c >> 8) & 255)+(c >> 16) > 255 { return false; }
                    paint[i] = c;
                }
                let total: USize = cast<USize>(ak_scene_u32(input,cursor));
                if !cursor.valid || total > 192 || (version < 29 && total > 32) { return false; }
                resize(&mut nodes,total);
                for i in 0..total {
                    let kind_: USize = cast<USize>(ak_scene_u32(input,cursor));
                    let a: USize = cast<USize>(ak_scene_u32(input,cursor));
                    let b: USize = cast<USize>(ak_scene_u32(input,cursor));
                    let amount: F32 = ak_scene_f32(input,cursor);
                    let detail: F32 = ak_scene_f32(input,cursor);
                    let x: I64 = ak_scene_i64(input,cursor);
                    let y: I64 = ak_scene_i64(input,cursor);
                    if !cursor.valid || x < -8192 || x > 8192 || y < -8192 || y > 8192 { return false; }
                    if (version < 28 && kind_ > 14) || (version < 29 && kind_ > 26) { return false; }
                    nodes[i] = AkLandNode(kind_,a,b,amount,detail,cast<I32>(x),cast<I32>(y));
                }
                let mut order: Array<USize,192> = zero<Array<USize,192>>();
                if !ak_land_order(&nodes,&mut order) { return false; }
                let tiles: USize = cast<USize>(ak_scene_u32(input,cursor));
                if !cursor.valid || tiles > 12 || (version < 31 && tiles > 4) { return false; }
                let mut used: Array<Bool,12> = zero<Array<Bool,12>>();
                for i in 0..tiles {
                    let channel: USize = cast<USize>(ak_scene_u32(input,cursor));
                    if !cursor.valid || channel >= 12 || (version < 31 && channel > 3) || used[channel] { return false; }
                    used[channel] = true;
                    let mut pixels: Buffer<U32> = buffer<U32>(16384);
                    for j in 0..16384 {
                        let rgb: U32 = ak_scene_u32(input,cursor);
                        if !cursor.valid || rgb > 16777215 { return false; }
                        pixels[j] = rgb;
                    }
                    let mut tile: AkLandLayer = AkLandLayer(channel,move pixels,4,buffer<U8>(0),buffer<U32>(0));
                    if version >= 31 {
                        tile.repeats = cast<USize>(ak_scene_u32(input,cursor));
                        if version >= 44 {
                            distant[channel] = ak_scene_u32(input,cursor);
                            if !ak_land_distant_valid(distant[channel]) { return false; }
                        }
                        if version >= 46 {
                            close_tiling[channel] = ak_region_number(input,cursor);
                            if !ak_land_close_valid(close_tiling[channel]) { return false; }
                        }
                        let extra: U32 = ak_scene_u32(input,cursor);
                        if !cursor.valid || tile.repeats < 1 || tile.repeats > 64 || extra > 1 { return false; }
                        if channel >= 4 {
                            if large {
                                if samples > *grid_bytes { return false; }
                                *grid_bytes = *grid_bytes-samples;
                            }
                            resize(&mut tile.mask,len(&field));
                            for j in 0..len(&field) {
                                if large {
                                    if j%192 == 0 && !ak_scene_grid_read(input,cursor,&mut words,samples-j,8) { return false; }
                                    tile.mask[j] = cast<U8>(words[j%192]);
                                    continue;
                                }
                                let v: U32 = ak_scene_u32(input,cursor);
                                if !cursor.valid || v > 255 { return false; }
                                tile.mask[j] = cast<U8>(v);
                            }
                        }
                        if extra == 1 {
                            resize(&mut tile.pbr,49152);
                            for j in 0..49152 {
                                let v: U32 = ak_scene_u32(input,cursor);
                                if !cursor.valid || v > 16777215 { return false; }
                                tile.pbr[j] = v;
                            }
                        }
                    }
                    if version >= 47 {
                        let code: U32 = ak_region_number(input,cursor);
                        if !cursor.valid || !ak_land_hd_valid(code,len(&tile.pbr) == 49152) { return false; }
                        if code != 0 {
                            let size_hd: USize = ak_land_hd_count(code,4);
                            if size_hd*4 > *grid_bytes { return false; }
                            *grid_bytes = *grid_bytes-size_hd*4;
                            resize(&mut tile.pixels,16385+size_hd);
                            tile.pixels[16384] = code;
                            for j in 0..size_hd {
                                if j%192 == 0 && !ak_scene_grid_read(input,cursor,&mut words,size_hd-j,24) { return false; }
                                tile.pixels[16385+j] = words[j%192];
                            }
                        }
                    }
                    push(&mut layers,move tile);
                }
            }
            let mut stream: U32 = 0;
            let mut scatter: U32 = 0;
            let mut scatter_generation: U32 = 0;
            if version >= 31 {
                stream = ak_scene_u32(input,cursor); scatter = ak_scene_u32(input,cursor);
                scatter_generation = ak_scene_u32(input,cursor);
                if !cursor.valid || stream > 1 || (large && stream != 0) { return false; }
            }
            entity.terrain = AkTerrain(cells,size,seed,move field,move paint,move nodes,move layers,stream==1,scatter,scatter_generation,buffer<AkPlantSlot>(0),distant,close_tiling);
            if version >= 47 && !ak_land_sheet(&entity.terrain,&entity.terrain).valid { return false; }
            return true;
        }
        if kind == 23 {
            if len(&entity.shader) != 0 || (entity.components & U32(80)) != 16 { return false; }
            let count: USize = cast<USize>(ak_scene_u32(input,cursor));
            if count == 0 || count > 33 { return false; }
            for i in 0..count {
                let op: U32 = ak_scene_u32(input,cursor);
                let x: I64 = ak_scene_i64(input,cursor);
                let y: I64 = ak_scene_i64(input,cursor);
                if x < -8192 || x > 8192 || y < -8192 || y > 8192 { return false; }
                let mut node: AkShaderNode = ak_shader_node(op,cast<I32>(x),cast<I32>(y));
                node.value = ak_scene_read_vec3(input,cursor);
                let mut inputs: USize = ak_shader_inputs(op);
                if version < 17 && op == 0 { inputs = 6; }
                for j in 0..inputs { node.pins[j] = ak_scene_u32(input,cursor); }
                if !cursor.valid { return false; }
                push(&mut entity.shader,node);
            }
            return ak_shader_order(&entity.shader).valid;
        }
        if kind == 22 {
            if !entity.surface.enabled || len(&entity.maps) != 0 { return false; }
            entity.surface.normal_scale = ak_scene_f32(input,cursor);
            entity.surface.occlusion = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_surface_edit_valid(entity.surface) { return false; }
            for i in 0..5 {
                let span: AkSceneSpan = ak_scene_text(input,cursor,true);
                if !cursor.valid { return false; }
                push(&mut entity.maps,AkMapPath(ak_scene_decode_text(input,span)));
            }
            return true;
        }
        if kind == 21 {
            if (entity.components & U32(80)) != 16 { return false; }
            let index: U32 = ak_scene_u32(input,cursor);
            let weight: F32 = ak_scene_f32(input,cursor);
            if !cursor.valid || index >= 65536 || ak_morph_slot(entity.playback.morph,index+1) != 8 { return false; }
            if entity.playback.morph.selected == 0 { entity.playback.morph.selected = index+1; }
            return ak_morph_set(&mut entity.playback.morph,index+1,weight);
        }
        if kind == 19 {
            if entity.playback.motion.driver != 0 || (entity.components & U32(80)) != 16 { return false; }
            let mut m: AkMotion = zero<AkMotion>();
            m.driver = ak_scene_u32(input,cursor);
            m.state = ak_scene_u32(input,cursor);
            for i in 0..5 { m.clips[i] = ak_scene_u32(input,cursor); }
            m.run = ak_scene_f32(input,cursor);
            m.fade = ak_scene_f32(input,cursor);
            m.mix = ak_scene_f32(input,cursor);
            if !cursor.valid || m.driver == 0 || !ak_motion_valid(m) { return false; }
            entity.playback.motion = m;
            return true;
        }
        if kind == 20 {
            if entity.playback.ik.tip != 0 || (entity.components & U32(80)) != 16 { return false; }
            let mut ik: AkLimb = zero<AkLimb>();
            ik.tip = ak_scene_u32(input,cursor);
            ik.target = ak_scene_read_vec3(input,cursor);
            ik.pole = ak_scene_read_vec3(input,cursor);
            ik.weight = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_limb_valid(ik) { return false; }
            entity.playback.ik = ik;
            return true;
        }
        if kind == 18 {
            if entity.surface.enabled || (entity.components & U32(80)) != 16 { return false; }
            let mut s: AkSurfaceEdit = zero<AkSurfaceEdit>();
            s.enabled = true;
            s.normal_scale = 1.0;
            s.occlusion = 1.0;
            s.color = ak_scene_read_vec3(input,cursor);
            s.roughness = ak_scene_f32(input,cursor);
            s.metallic = ak_scene_f32(input,cursor);
            s.emission = ak_scene_read_vec3(input,cursor);
            s.opacity = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_surface_edit_valid(s) { return false; }
            entity.surface = s;
            return true;
        }
        if kind == 17 {
            if entity.emitter.mode != 0 || (entity.components & U32(16)) == 0 { return false; }
            let mut e: AkEmitter = zero<AkEmitter>();
            e.mode = ak_scene_u32(input,cursor);
            e.seed = ak_scene_u32(input,cursor);
            e.rate = ak_scene_f32(input,cursor);
            e.lifetime = ak_scene_f32(input,cursor);
            e.delay = ak_scene_f32(input,cursor);
            e.speed = ak_scene_f32(input,cursor);
            e.spread = ak_scene_f32(input,cursor);
            e.drag = ak_scene_f32(input,cursor);
            e.acceleration = ak_scene_read_vec3(input,cursor);
            e.size = ak_scene_f32(input,cursor);
            e.end_size = ak_scene_f32(input,cursor);
            e.spin = ak_scene_f32(input,cursor);
            e.color = ak_scene_read_vec3(input,cursor);
            e.end_color = ak_scene_read_vec3(input,cursor);
            e.opacity = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_emitter_valid(e) { return false; }
            entity.emitter = e;
            return true;
        }
        if kind == 16 {
            if entity.playback.mode != 0 || (entity.components & U32(16)) == 0 { return false; }
            let mut p: AkPlayback = entity.playback;
            p.clip = ak_scene_u32(input,cursor);
            p.rate = ak_scene_f32(input,cursor);
            p.start = ak_scene_f32(input,cursor);
            p.mode = ak_scene_u32(input,cursor);
            if !cursor.valid || p.mode == 0 || !ak_playback_valid(p) { return false; }
            entity.playback = p;
            return true;
        }
        if kind == 15 {
            if entity.script.kind != 0 { return false; }
            let name: AkSceneSpan = ak_scene_word(input,cursor);
            let mut s: AkScript = zero<AkScript>();
            s.kind = ak_script_kind(slice(&input,name.start,name.count));
            s.axis = ak_scene_read_vec3(input,cursor);
            s.speed = ak_scene_f32(input,cursor);
            s.range = ak_scene_f32(input,cursor);
            s.channel = ak_scene_u32(input,cursor);
            s.value = ak_scene_u32(input,cursor);
            s.progress = ak_scene_f64(input,cursor);
            s.flags = ak_scene_u32(input,cursor);
            if !cursor.valid || !ak_script_valid(s) { return false; }
            entity.script = s;
            return true;
        }
        if kind == 14 {
            let height: F32 = ak_scene_f32(input,cursor);
            return cursor.valid && entity.ortho_height == 0.0 && ak_ecs_set_camera2d(entity,height);
        }
        let layer: I64 = ak_scene_i64(input,cursor);
        if layer < -2147483648 || layer > 2147483647 || (entity.components & U32(64)) != 0 { return false; }
        let mut sprite: AkSprite = zero<AkSprite>();
        sprite.layer = cast<I32>(layer);
        sprite.pivot_x = ak_scene_f32(input,cursor);
        sprite.pivot_y = ak_scene_f32(input,cursor);
        sprite.tint = ak_scene_read_vec3(input,cursor);
        sprite.opacity = ak_scene_f32(input,cursor);
        sprite.columns = ak_scene_u32(input,cursor);
        sprite.rows = ak_scene_u32(input,cursor);
        sprite.first = ak_scene_u32(input,cursor);
        sprite.frames = ak_scene_u32(input,cursor);
        sprite.fps = ak_scene_u32(input,cursor);
        sprite.flags = ak_scene_u32(input,cursor);
        sprite.speed = ak_scene_f32(input,cursor);
        return cursor.valid && ak_ecs_set_sprite(entity,sprite);
    }

    fn ak_scene_read_physics(input: Slice<U8>, cursor: &mut AkSceneCursor, scene: &mut AkScene,
        map: &AkSceneMap, kind: U32) -> Bool {
        let physics: &mut AkPhysicsWorld = &mut scene.physics;
        if kind == 8 {
            physics.config.gravity = ak_scene_read_vec3(input,cursor);
            return cursor.valid;
        }
        let id: AkEntityId = ak_scene_read_id(input,cursor,map);
        if !cursor.valid || id.index == 0 { return false; }
        if kind == 9 {
            let mut body: AkPhysicsBody = zero<AkPhysicsBody>();
            body.entity = id;
            body.rotation = ak_geo_quat_identity();
            body.kind = ak_scene_u32(input,cursor);
            body.flags = ak_scene_u32(input,cursor);
            body.mass = ak_scene_f32(input,cursor);
            body.damping = ak_scene_f32(input,cursor);
            body.gravity_scale = ak_scene_f32(input,cursor);
            body.friction = ak_scene_f32(input,cursor);
            body.restitution = ak_scene_f32(input,cursor);
            body.velocity = ak_scene_read_vec3(input,cursor);
            body.force = ak_scene_read_vec3(input,cursor);
            body.sleeping = ak_scene_flag(input,cursor);
            body.sleep_time = ak_scene_f32(input,cursor);
            return cursor.valid && ak_physics_add_body(physics,body);
        }
        let slot: USize = ak_physics_body_slot(&*physics,id);
        if slot == len(&physics.bodies) { return false; }
        if kind == 10 {
            let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
            c.body = slot;
            c.kind = ak_scene_u32(input,cursor);
            c.flags = ak_scene_u32(input,cursor);
            c.layer = ak_scene_u32(input,cursor);
            c.mask = ak_scene_u32(input,cursor);
            c.event_mask = ak_scene_u32(input,cursor);
            c.center = ak_scene_read_vec3(input,cursor);
            let q: AkVec3 = ak_scene_read_vec3(input,cursor);
            c.rotation = AkQuat(q.x,q.y,q.z,ak_scene_f32(input,cursor));
            c.extent = ak_scene_read_vec3(input,cursor);
            c.radius = ak_scene_f32(input,cursor);
            c.half_height = ak_scene_f32(input,cursor);
            c.contact_offset = ak_scene_f32(input,cursor);
            c.rest_offset = ak_scene_f32(input,cursor);
            c.material.static_friction = ak_scene_f32(input,cursor);
            c.material.friction = ak_scene_f32(input,cursor);
            c.material.restitution = ak_scene_f32(input,cursor);
            c.material.rolling = ak_scene_f32(input,cursor);
            c.material.density = ak_scene_f32(input,cursor);
            c.material.hardness = ak_scene_f32(input,cursor);
            c.material.friction_combine = ak_scene_u32(input,cursor);
            c.material.restitution_combine = ak_scene_u32(input,cursor);
            return cursor.valid && ak_physics_add_collider(physics,c);
        }
        if kind == 12 { return ak_scene_read_character(input,cursor,&mut scene.characters,physics,slot); }
        let second: AkEntityId = ak_scene_read_id(input,cursor,map);
        let mut joint: AkPhysicsDistance = zero<AkPhysicsDistance>();
        joint.a = slot;
        joint.b = ak_physics_body_slot(&*physics,second);
        joint.anchor_a = ak_scene_read_vec3(input,cursor);
        joint.anchor_b = ak_scene_read_vec3(input,cursor);
        joint.rest = ak_scene_f32(input,cursor);
        joint.lower = ak_scene_f32(input,cursor);
        joint.upper = ak_scene_f32(input,cursor);
        joint.stiffness = ak_scene_f32(input,cursor);
        joint.damping = ak_scene_f32(input,cursor);
        return cursor.valid && ak_physics_add_distance(physics,joint);
    }

    fn ak_scene_fx(world: &mut AkWorld, input: Slice<U8>, cursor: &mut AkSceneCursor, map: &AkSceneMap, kind: U32, extended: Bool) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,cursor,map);
        if !cursor.valid || id.index == 0 { return false; }
        let e: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        if kind == 43 {
            if e.vfx.shape != 0 { return false; }
            let mut f: AkVfx = zero<AkVfx>();
            f.shape = ak_scene_u32(input,cursor); f.blend = ak_scene_u32(input,cursor); f.cpu = ak_scene_u32(input,cursor);
            f.extent = ak_scene_read_vec3(input,cursor); f.wind = ak_scene_read_vec3(input,cursor);
            f.noise = ak_scene_f32(input,cursor); f.frequency = ak_scene_f32(input,cursor);
            for i in 0..12 { f.curves[i] = ak_scene_f32(input,cursor); }
            if !cursor.valid || (!extended && f.shape > 5) || !ak_vfx_valid(f) { return false; }
            e.vfx = f;
        } else if kind == 44 {
            if e.decal.kind != 0 { return false; }
            let mut d: AkDecal = zero<AkDecal>();
            d.kind = ak_scene_u32(input,cursor); d.color = ak_scene_read_vec3(input,cursor);
            d.opacity = ak_scene_f32(input,cursor); d.glow = ak_scene_f32(input,cursor);
            d.rough = ak_scene_f32(input,cursor); d.metal = ak_scene_f32(input,cursor);
            d.feather = ak_scene_f32(input,cursor); d.cutoff = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_decal_valid(d) { return false; }
            e.decal = d;
        } else {
            if e.trail.kind != 0 { return false; }
            let mut t: AkTrail = zero<AkTrail>();
            t.kind = ak_scene_u32(input,cursor); t.color = ak_scene_read_vec3(input,cursor); t.end_color = ak_scene_read_vec3(input,cursor);
            t.width = ak_scene_f32(input,cursor); t.end_width = ak_scene_f32(input,cursor); t.life = ak_scene_f32(input,cursor);
            t.spacing = ak_scene_f32(input,cursor); t.teleport = ak_scene_f32(input,cursor); t.opacity = ak_scene_f32(input,cursor);
            if !cursor.valid || !ak_trail_valid(t) { return false; }
            e.trail = t;
        }
        return true;
    }

    fn ak_scene_save_fx(output: &mut Buffer<U8>, e: &AkEntity, id: AkEntityId) -> Bool {
        if !ak_vfx_entity_valid(e) { return false; }
        let f: AkVfx = e.vfx;
        if f.shape != 0 {
            ak_text_append(output,utf8_bytes("vfx")); ak_scene_emit_id(output,id); ak_scene_emit_signed(output,cast<I64>(f.shape));
            ak_scene_emit_signed(output,cast<I64>(f.blend)); ak_scene_emit_signed(output,cast<I64>(f.cpu));
            if !ak_scene_emit_vec3(output,f.extent) || !ak_scene_emit_vec3(output,f.wind) ||
                !ak_scene_emit_real(output,cast<F64>(f.noise)) || !ak_scene_emit_real(output,cast<F64>(f.frequency)) { return false; }
            for i in 0..12 { if !ak_scene_emit_real(output,cast<F64>(f.curves[i])) { return false; } }
            push(output,U8(10));
        }
        let d: AkDecal = e.decal;
        if d.kind != 0 {
            ak_text_append(output,utf8_bytes("decal")); ak_scene_emit_id(output,id); ak_scene_emit_signed(output,cast<I64>(d.kind));
            if !ak_scene_emit_vec3(output,d.color) || !ak_scene_emit_real(output,cast<F64>(d.opacity)) ||
                !ak_scene_emit_real(output,cast<F64>(d.glow)) || !ak_scene_emit_real(output,cast<F64>(d.rough)) ||
                !ak_scene_emit_real(output,cast<F64>(d.metal)) || !ak_scene_emit_real(output,cast<F64>(d.feather)) ||
                !ak_scene_emit_real(output,cast<F64>(d.cutoff)) { return false; }
            push(output,U8(10));
        }
        let t: AkTrail = e.trail;
        if t.kind != 0 {
            ak_text_append(output,utf8_bytes("trail")); ak_scene_emit_id(output,id); ak_scene_emit_signed(output,cast<I64>(t.kind));
            if !ak_scene_emit_vec3(output,t.color) || !ak_scene_emit_vec3(output,t.end_color) ||
                !ak_scene_emit_real(output,cast<F64>(t.width)) || !ak_scene_emit_real(output,cast<F64>(t.end_width)) ||
                !ak_scene_emit_real(output,cast<F64>(t.life)) || !ak_scene_emit_real(output,cast<F64>(t.spacing)) ||
                !ak_scene_emit_real(output,cast<F64>(t.teleport)) || !ak_scene_emit_real(output,cast<F64>(t.opacity)) { return false; }
            push(output,U8(10));
        }
        return true;
    }

    fn ak_scene_ai(world: &mut AkWorld, input: Slice<U8>, cursor: &mut AkSceneCursor, map: &AkSceneMap, kind: U32) -> Bool {
        if kind == 39 {
            if world.navigation.cell != 0.0 { return false; }
            let mut p: AkNavProfile = zero<AkNavProfile>();
            p.cell = ak_scene_f32(input,cursor); p.radius = ak_scene_f32(input,cursor); p.height = ak_scene_f32(input,cursor);
            p.step = ak_scene_f32(input,cursor); p.slope = ak_scene_f32(input,cursor); p.snap = ak_scene_f32(input,cursor);
            world.navigation = p;
            return cursor.valid && ak_nav_valid(p);
        }
        let id: AkEntityId = ak_scene_read_id(input,cursor,map);
        if !cursor.valid || id.index == 0 { return false; }
        let e: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        if kind == 40 {
            if e.surface_nav.kind != 0 { return false; }
            let mut s: AkNavSource = zero<AkNavSource>();
            s.kind = ak_scene_u32(input,cursor); s.width = ak_scene_f32(input,cursor); s.depth = ak_scene_f32(input,cursor);
            s.height = ak_scene_f32(input,cursor); s.cost = ak_scene_f32(input,cursor);
            e.surface_nav = s;
            return cursor.valid && s.kind != 0 && ak_nav_source_valid(s);
        }
        if kind == 41 {
            if e.agent.mode != 0 { return false; }
            let mut a: AkAgent = zero<AkAgent>();
            a.mode = ak_scene_u32(input,cursor); a.channel = ak_scene_u32(input,cursor);
            let index: U32 = ak_scene_u32(input,cursor);
            let generation: U32 = ak_scene_u32(input,cursor);
            if index != 0 || generation != 0 {
                e.goal = ak_scene_map_get(map,AkEntityId(index,generation));
                if e.goal.index == 0 { return false; }
            }
            for i in 0..8 { ak_agent_set(&mut a,i,ak_scene_f32(input,cursor)); }
            e.agent = a;
            return cursor.valid && ak_agent_valid(a);
        }
        if len(&e.tasks) >= 128 { return false; }
        let mut node: AkTask = zero<AkTask>();
        node.kind = ak_scene_u32(input,cursor); node.parent = ak_scene_u32(input,cursor); node.slot = ak_scene_u32(input,cursor);
        node.value = ak_scene_f64(input,cursor);
        node.point.x = ak_scene_f32(input,cursor); node.point.y = ak_scene_f32(input,cursor); node.point.z = ak_scene_f32(input,cursor);
        node.x = ak_scene_f32(input,cursor); node.y = ak_scene_f32(input,cursor);
        if !cursor.valid || !ak_task_valid(node) { return false; }
        push(&mut e.tasks,node);
        return true;
    }

    fn ak_scene_save_ai(output: &mut Buffer<U8>, world: &AkWorld, e: &AkEntity, id: AkEntityId) -> Bool {
        if !ak_ai_valid(world,e) { return false; }
        let s: AkNavSource = e.surface_nav;
        if s.kind != 0 {
            ak_text_append(output,utf8_bytes("navsource")); ak_scene_emit_id(output,id); ak_scene_emit_signed(output,cast<I64>(s.kind));
            if !ak_scene_emit_real(output,cast<F64>(s.width)) || !ak_scene_emit_real(output,cast<F64>(s.depth)) ||
                !ak_scene_emit_real(output,cast<F64>(s.height)) || !ak_scene_emit_real(output,cast<F64>(s.cost)) { return false; }
            push(output,U8(10));
        }
        if e.agent.mode == 0 { return true; }
        ak_text_append(output,utf8_bytes("agent")); ak_scene_emit_id(output,id);
        ak_scene_emit_signed(output,cast<I64>(e.agent.mode)); ak_scene_emit_signed(output,cast<I64>(e.agent.channel));
        ak_scene_emit_id(output,e.goal);
        let values: Array<F32,8> = ak_agent_values(e.agent);
        for i in 0..8 { if !ak_scene_emit_real(output,cast<F64>(values[i])) { return false; } }
        push(output,U8(10));
        for j in 0..len(&e.tasks) {
            let node: AkTask = e.tasks[j];
            ak_text_append(output,utf8_bytes("task")); ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(node.kind)); ak_scene_emit_signed(output,cast<I64>(node.parent));
            ak_scene_emit_signed(output,cast<I64>(node.slot));
            if !ak_scene_emit_real(output,node.value) || !ak_scene_emit_real(output,cast<F64>(node.point.x)) ||
                !ak_scene_emit_real(output,cast<F64>(node.point.y)) || !ak_scene_emit_real(output,cast<F64>(node.point.z)) ||
                !ak_scene_emit_real(output,cast<F64>(node.x)) || !ak_scene_emit_real(output,cast<F64>(node.y)) { return false; }
            push(output,U8(10));
        }
        return true;
    }

    fn ak_scene_media(world: &mut AkWorld, input: Slice<U8>, cursor: &mut AkSceneCursor, map: &AkSceneMap, kind: U32) -> Bool {
        if kind == 37 {
            if world.sequence.duration != 0 { return false; }
            let duration: I64 = ak_scene_i64(input,cursor);
            if duration < 48 || duration > 4147200000 { return false; }
            world.sequence = AkSequence(cast<U64>(duration),ak_scene_u32(input,cursor));
            return cursor.valid && ak_sequence_valid(world.sequence);
        }
        if kind == 36 {
            let at: USize = cast<USize>(ak_scene_u32(input,cursor));
            if at >= 6 || world.buses[at].active { return false; }
            let mut bus: AkBus = zero<AkBus>();
            bus.active = true; bus.flags = ak_scene_u32(input,cursor);
            for j in 0..7 { ak_bus_property(&mut bus,j,ak_scene_f32(input,cursor)); }
            if !cursor.valid || !ak_bus_valid(bus) { return false; }
            world.buses[at] = bus;
            return true;
        }
        let id: AkEntityId = ak_scene_read_id(input,cursor,map);
        if !cursor.valid || id.index == 0 { return false; }
        let e: &mut AkEntity = &mut world.entities[cast<USize>(id.index)-1];
        if kind == 35 {
            if len(&e.clip) != 0 { return false; }
            let mut sound: AkSound = zero<AkSound>();
            sound.bus = ak_scene_u32(input,cursor);
            sound.flags = ak_scene_u32(input,cursor);
            sound.priority = ak_scene_u32(input,cursor);
            for j in 0..11 { ak_sound_property(&mut sound,j,ak_scene_f32(input,cursor)); }
            let span: AkSceneSpan = ak_scene_text(input,cursor,true);
            if !cursor.valid || !span.quoted || span.decoded == 0 || span.decoded > 4096 || !ak_sound_valid(sound) { return false; }
            e.sound = sound; e.clip = ak_scene_decode_text(input,span);
            return true;
        }
        let mut key: AkSequenceKey = zero<AkSequenceKey>();
        key.lane = ak_scene_u32(input,cursor);
        let tick: I64 = ak_scene_i64(input,cursor);
        if tick < 0 || tick > 4147200000 { return false; }
        key.tick = cast<U64>(tick); key.curve = ak_scene_u32(input,cursor);
        key.value = ak_scene_f64(input,cursor);
        if !cursor.valid || len(&e.keys) >= 65536 { return false; }
        push(&mut e.keys,key);
        return true;
    }

    fn ak_scene_parse(input: Slice<U8>) -> AkSceneLoad {
        return ak_scene_parse_mode(input,false);
    }

    fn ak_scene_parse_mode(input: Slice<U8>, strict: Bool) -> AkSceneLoad {
        let header: AkSceneHeader = ak_scene_read_header(input);
        if header.version == 0 { return AkSceneLoad(zero<AkScene>(), -2, 0); }
        let mut scene: AkScene = AkScene(ak_text_copy(utf8_bytes("Untitled")),zero<AkWorld>(),ak_physics_default(),zero<AkCharacterSystem>());
        let mut map: AkSceneMap = zero<AkSceneMap>();
        let mut has_volume: Bool = false;
        let mut has_optics: Bool = false;
        let mut has_focus: Bool = false;
        let mut hdr_enabled: Bool = true;
        let mut has_film: Bool = false;
        let mut has_akari: Bool = false;
        // Limit expanded grids as well as the scene file when reading repeated blocks.
        let mut grid_bytes: USize = 536870912;
        let mut offset: USize = header.next;
        while true {
            let record_: AkSceneRead = ak_scene_read_record(input,offset,header.version,strict);
            if !record_.valid { return AkSceneLoad(zero<AkScene>(), -3, offset); }
            let kind: U32 = record_.fields.kind;
            if kind == 0 {
                if has_optics { scene.world.post.enabled = hdr_enabled; }
                // Mesh references can point forward. Resolve after every file ID is known,
                // including scenes saved with gaps or reused ECS generations.
                if header.version >= 29 {
                    for row in 0..len(&scene.world.order) {
                        let t: &mut AkTerrain = &mut scene.world.entities[cast<USize>(scene.world.order[row])-1].terrain;
                        if t.cells == 0 { continue; }
                        for i in 0..len(&t.palette) {
                            let item: AkPlantSlot = t.palette[i];
                            let resolved: AkEntityId = ak_scene_map_get(&map,AkEntityId(item.index,item.generation));
                            if resolved.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                            t.palette[i] = AkPlantSlot(item.key,resolved.index,resolved.generation);
                        }
                        if t.scatter != 0 {
                            let resolved: AkEntityId = ak_scene_map_get(&map,AkEntityId(t.scatter,t.scatter_generation));
                            t.scatter = resolved.index; t.scatter_generation = resolved.generation;
                        }
                        for j in 0..len(&t.nodes) {
                            let n: &mut AkLandNode = &mut t.nodes[j];
                            if n.kind != 77 || n.amount == 0.0 || n.detail == 0.0 { continue; }
                            let ref_: AkEntityId = ak_scene_map_get(&map,AkEntityId(cast<U32>(n.amount),cast<U32>(n.detail)));
                            n.amount = cast<F32>(ref_.index); n.detail = cast<F32>(ref_.generation);
                        }
                    }
                }
                if header.version >= 22 && (!ak_tree_build(&mut scene.world) || ak_tree_sync(&mut scene.world) < 0) {
                    return AkSceneLoad(zero<AkScene>(),-3,offset);
                }
                if header.version >= 32 && !ak_pool_validate(&scene) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                ak_physics_sync_transforms(&mut scene.physics,&scene.world);
                if header.version >= 35 && !ak_break_validate(&scene) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                return AkSceneLoad(move scene,0,offset);
            }
            if kind >= 8 {
                let mut cursor: AkSceneCursor = AkSceneCursor(record_.next,true);
                if kind == 63 {
                    let mut w: AkWeather = scene.world.weather;
                    if !w.enabled || w.leaf_custom { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    w.leaf_custom = true;
                    for k in 0..4 { w.leaf[k] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || !ak_weather_valid(w) { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    scene.world.weather = w;
                } else if kind == 62 {
                    let mut t: AkSimPolicy = zero<AkSimPolicy>();
                    t.mode = ak_region_number(input,&mut cursor);
                    t.near_ = ak_scene_f32(input,&mut cursor);
                    t.mid = ak_scene_f32(input,&mut cursor);
                    t.far_ = ak_scene_f32(input,&mut cursor);
                    t.margin = ak_scene_f32(input,&mut cursor);
                    t.medium = ak_region_number(input,&mut cursor);
                    t.distant = ak_region_number(input,&mut cursor);
                    t.background = ak_region_number(input,&mut cursor);
                    t.budget = ak_region_number(input,&mut cursor);
                    t.paths = ak_region_number(input,&mut cursor);
                    t.delay = ak_region_number(input,&mut cursor);
                    if !cursor.valid || !ak_sim_policy_valid(t) || scene.world.sim_policy.medium != 0 {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    scene.world.sim_policy = t;
                } else if kind == 61 {
                    let mut r: AkNavRouting = zero<AkNavRouting>();
                    r.mode = ak_region_number(input,&mut cursor);
                    r.group = ak_region_number(input,&mut cursor);
                    if !cursor.valid || !ak_nav_routing_valid(r) || scene.world.routing.group != 0 ||
                        (r.mode == 2 && scene.world.nav_tiles.mode == 2) {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    scene.world.routing = r;
                } else if kind == 60 {
                    let mut cfg: AkNavTiling = zero<AkNavTiling>();
                    cfg.mode = ak_region_number(input,&mut cursor);
                    cfg.side = ak_region_number(input,&mut cursor);
                    cfg.radius = ak_region_number(input,&mut cursor);
                    cfg.capacity = ak_region_number(input,&mut cursor);
                    cfg.builds = ak_region_number(input,&mut cursor);
                    if !cursor.valid || !ak_nav_tiling_valid(cfg) || scene.world.nav_tiles.side != 0 ||
                        (cfg.mode == 2 && scene.world.routing.mode == 2) {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    scene.world.nav_tiles = cfg;
                } else if kind == 59 {
                    let index: U32 = ak_region_number(input,&mut cursor);
                    let generation: U32 = ak_region_number(input,&mut cursor);
                    let owner: AkEntityId = ak_scene_map_get(&map,AkEntityId(index,generation));
                    let mut r: AkRegionSource = zero<AkRegionSource>();
                    r.mode = ak_region_number(input,&mut cursor);
                    r.active = ak_region_number(input,&mut cursor);
                    r.preload = ak_region_number(input,&mut cursor);
                    r.retain = ak_region_number(input,&mut cursor);
                    r.radius = ak_scene_f32(input,&mut cursor);
                    r.margin = ak_scene_f32(input,&mut cursor);
                    r.priority = ak_region_number(input,&mut cursor);
                    if !cursor.valid || owner.index == 0 || !ak_region_valid(r) ||
                        scene.world.entities[cast<USize>(owner.index)-1].region.mode != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    scene.world.entities[cast<USize>(owner.index)-1].region = r;
                } else if kind == 57 {
                    let mut v: AkVolumeLighting = zero<AkVolumeLighting>();
                    let active: U32 = ak_scene_u32(input,&mut cursor);
                    v.enabled = active != 0;
                    for k in 0..14 { v.values[k] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || active > 1 || !scene.world.weather.enabled || has_volume || !ak_volume_valid(v) {
                        return AkSceneLoad(zero<AkScene>(),-14,record_.next);
                    }
                    scene.world.weather.volume = v;
                    has_volume = true;
                } else if kind == 56 {
                    let active: U32 = ak_scene_u32(input,&mut cursor);
                    let mut clock: AkGeoClock = zero<AkGeoClock>();
                    clock.active = active != 0;
                    for k in 0..10 { clock.values[k] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || active > 1 || !scene.world.weather.enabled || scene.world.weather.geo.values[3] != 0.0 ||
                        !ak_geo_clock_valid(clock) { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    scene.world.weather.geo = clock;
                } else if kind == 55 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let mask: U32 = ak_scene_u32(input,&mut cursor);
                    if id.index == 0 || mask == 0 || (mask & ~U32(524284)) != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
                    if e.modules != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    e.modules = mask;
                } else if kind == 54 {
                    if !ak_break_load(&mut scene,input,&mut cursor,&map) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 53 {
                    if !ak_rotor_load(&mut scene,input,&mut cursor,&map) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 52 {
                    if !ak_barrier_load(&mut scene,input,&mut cursor,&map) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 51 {
                    if !ak_weapon_load(&mut scene,input,&mut cursor,&map) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 50 {
                    if !ak_health_load(&mut scene,input,&mut cursor,&map) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 49 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let cap: U32 = ak_scene_u32(input,&mut cursor);
                    let initial: U32 = ak_scene_u32(input,&mut cursor);
                    let life: F32 = ak_scene_f32(input,&mut cursor);
                    let profile: AkPoolProfile = AkPoolProfile(cap,initial,life);
                    if !cursor.valid || id.index == 0 || !ak_pool_profile_valid(profile) ||
                        scene.world.entities[cast<USize>(id.index)-1].life.profile.capacity != 0 {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    scene.world.entities[cast<USize>(id.index)-1].life.profile = profile;
                } else if kind == 48 {
                    let mode: U32 = ak_scene_u32(input,&mut cursor);
                    if !cursor.valid || mode > 1 || has_focus || !scene.world.post.enabled { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    scene.world.post.autofocus = mode == 1;
                    has_focus = true;
                } else if kind == 47 {
                    if has_optics || !scene.world.post.enabled { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let active: U32 = ak_scene_u32(input,&mut cursor);
                    for i in 0..20 { scene.world.post.optics[i] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || active > 1 || !ak_post_valid(scene.world.post) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    hdr_enabled = active == 1;
                    has_optics = true;
                } else if kind == 58 {
                    let owner: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let count: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
                    if !cursor.valid || owner.index == 0 || count == 0 || count > 40 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let t: &mut AkTerrain = &mut scene.world.entities[cast<USize>(owner.index)-1].terrain;
                    if t.cells == 0 || len(&t.palette) != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    for i in 0..count {
                        let key: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
                        let index: U32 = ak_scene_u32(input,&mut cursor);
                        let generation: U32 = ak_scene_u32(input,&mut cursor);
                        if !cursor.valid || key == 0 || key > 40 || index == 0 || generation == 0 || ak_palette_find(&*t,key) != 0 {
                            return AkSceneLoad(zero<AkScene>(),-3,offset);
                        }
                        push(&mut t.palette,AkPlantSlot(key,index,generation));
                    }
                } else if kind == 46 {
                    let child: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let owner: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let kind_: U32 = ak_scene_u32(input,&mut cursor);
                    if !cursor.valid || child.index == 0 || owner.index == 0 || kind_ == 0 || kind_ > 5 || (kind_ > 3 && header.version < 38) ||
                        scene.world.entities[cast<USize>(child.index)-1].family.parent.index != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    scene.world.entities[cast<USize>(child.index)-1].family.parent = owner;
                    scene.world.entities[cast<USize>(child.index)-1].family.detail = kind_;
                } else if kind >= 43 {
                    if !ak_scene_fx(&mut scene.world,input,&mut cursor,&map,kind,header.version >= 28) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind >= 39 {
                    if !ak_scene_ai(&mut scene.world,input,&mut cursor,&map,kind) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind >= 35 && kind <= 38 {
                    if !ak_scene_media(&mut scene.world,input,&mut cursor,&map,kind) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 34 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    let key: U32 = ak_scene_u32(input,&mut cursor);
                    let channel_target: AkEntityId = AkEntityId(key,ak_scene_u32(input,&mut cursor));
                    let mut receiver: AkEntityId = zero<AkEntityId>();
                    if channel_target.index != 0 || channel_target.generation != 0 {
                        receiver = ak_scene_map_get(&map,channel_target);
                        if receiver.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    }
                    let mut u: AkWidget = zero<AkWidget>();
                    u.kind = ak_scene_u32(input,&mut cursor);
                    for i in 0..13 { ak_widget_option(&mut u,i,ak_scene_u32(input,&mut cursor)); }
                    for i in 0..25 { ak_widget_number(&mut u,i,ak_scene_f32(input,&mut cursor)); }
                    let span: AkSceneSpan = ak_scene_text(input,&mut cursor,true);
                    if !cursor.valid || id.index == 0 || !span.quoted || span.decoded > 16384 || !ak_widget_valid(u) {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
                    if e.widget.kind != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    e.widget = u; e.receiver = receiver; e.caption = ak_scene_decode_text(input,span);
                } else if kind == 32 || kind == 33 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    if !cursor.valid || id.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
                    if kind == 32 {
                        let parent: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                        if !cursor.valid || e.family.parent.index != 0 || parent.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                        e.family.parent = parent;
                    } else {
                        let span: AkSceneSpan = ak_scene_text(input,&mut cursor,true);
                        if !cursor.valid || len(&e.prefab) != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                        e.prefab = ak_scene_decode_text(input,span);
                        if header.version >= 37 {
                            let lo: U32 = ak_scene_u32(input,&mut cursor);
                            let hi: U32 = ak_scene_u32(input,&mut cursor);
                            if !cursor.valid { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                            e.prefab_rev = cast<U64>(lo) | (cast<U64>(hi)<<32);
                        }
                        if !ak_tree_path(slice(&e.prefab,0,len(&e.prefab))) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    }
                } else if kind == 31 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    if !cursor.valid || id.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let name: AkSceneSpan = ak_scene_word(input,&mut cursor);
                    let mut b: AkBehaviour = ak_behaviour_new(slice(&input,name.start,name.count));
                    b.enabled = ak_scene_flag(input,&mut cursor);
                    b.channel = ak_scene_u32(input,&mut cursor);
                    let index: U32 = ak_scene_u32(input,&mut cursor);
                    let generation: U32 = ak_scene_u32(input,&mut cursor);
                    if index != 0 || generation != 0 {
                        b.target = ak_scene_map_get(&map,AkEntityId(index,generation));
                        if b.target.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    }
                    for j in 0..8 { b.params[j] = ak_scene_f64(input,&mut cursor); }
                    let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
                    if !cursor.valid || (e.components & U32(1)) == 0 || !ak_behaviour_add(&mut e.behaviours,b) {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                } else if kind == 30 {
                    let id: AkEntityId = ak_scene_read_id(input,&mut cursor,&map);
                    if !cursor.valid || id.index == 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    let e: &mut AkEntity = &mut scene.world.entities[cast<USize>(id.index)-1];
                    let mut shot: AkShot = zero<AkShot>();
                    shot.enabled = true;
                    shot.start = ak_scene_f32(input,&mut cursor);
                    shot.blend = ak_scene_f32(input,&mut cursor);
                    let index: U32 = ak_scene_u32(input,&mut cursor);
                    let generation: U32 = ak_scene_u32(input,&mut cursor);
                    if index != 0 || generation != 0 {
                        shot.target = ak_scene_map_get(&map,AkEntityId(index,generation));
                        if shot.target.index == 0 || shot.target.index == id.index { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    }
                    shot.offset = ak_scene_read_vec3(input,&mut cursor);
                    shot.orbit = ak_scene_f32(input,&mut cursor);
                    if !cursor.valid || e.shot.enabled || (e.components & U32(4)) == 0 || e.ortho_height != 0.0 || !ak_shot_valid(shot) {
                        return AkSceneLoad(zero<AkScene>(),-3,offset);
                    }
                    e.shot = shot;
                } else if kind == 29 {
                    let n: USize = cast<USize>(ak_scene_u32(input,&mut cursor));
                    if !cursor.valid || n < 2 || n > 33 || scene.world.lut.edge != 0 { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    scene.world.lut.edge = n;
                    scene.world.lut.low = ak_scene_read_vec3(input,&mut cursor);
                    scene.world.lut.high = ak_scene_read_vec3(input,&mut cursor);
                    resize(&mut scene.world.lut.colors,n*n*n);
                    for i in 0..n*n*n {
                        scene.world.lut.colors[i] = ak_scene_read_vec3(input,&mut cursor);
                        if !cursor.valid { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    }
                    if !ak_lut_valid(&scene.world.lut) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                } else if kind == 28 {
                    if has_film || !scene.world.post.enabled { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    for i in 0..16 { scene.world.post.film[i] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || !ak_post_valid(scene.world.post) { return AkSceneLoad(zero<AkScene>(),-3,offset); }
                    has_film = true;
                } else if kind == 27 {
                    if has_akari || !scene.world.post.enabled { return AkSceneLoad(zero<AkScene>(),-3,record_.next); }
                    for i in 0..20 { scene.world.post.akari[i] = ak_scene_f32(input,&mut cursor); }
                    if !cursor.valid || !ak_post_valid(scene.world.post) { return AkSceneLoad(zero<AkScene>(),-3,record_.next); }
                    has_akari = true;
                } else if kind == 26 {
                    let mut p: AkPost = ak_post_defaults();
                    for i in 0..16 { p.values[i] = ak_scene_f32(input,&mut cursor); }
                    if scene.world.post.enabled || !cursor.valid || !ak_post_valid(p) { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    scene.world.post = p;
                } else if kind == 25 {
                    if scene.world.weather.enabled { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    let mut w: AkWeather = ak_weather_default();
                    w.water = ak_scene_flag(input,&mut cursor);
                    w.hour = ak_scene_f32(input,&mut cursor);
                    w.cycle = ak_scene_f32(input,&mut cursor);
                    w.haze = ak_scene_f32(input,&mut cursor);
                    w.clouds = ak_scene_f32(input,&mut cursor);
                    w.wind = ak_scene_f32(input,&mut cursor);
                    w.fog = ak_scene_f32(input,&mut cursor);
                    w.falloff = ak_scene_f32(input,&mut cursor);
                    w.floor_ = ak_scene_f32(input,&mut cursor);
                    w.level = ak_scene_f32(input,&mut cursor);
                    w.waves = ak_scene_f32(input,&mut cursor);
                    w.absorption = ak_scene_f32(input,&mut cursor);
                    if !cursor.valid || !ak_weather_valid(w) { return AkSceneLoad(zero<AkScene>(),-14,record_.next); }
                    scene.world.weather = w;
                } else if kind >= 13 {
                    if !ak_scene_read_canvas(input,&mut cursor,&mut scene.world,&map,kind,header.version,&mut grid_bytes) {
                        return AkSceneLoad(zero<AkScene>(),-14,record_.next);
                    }
                } else if !ak_scene_read_physics(input,&mut cursor,&mut scene,&map,kind) {
                    return AkSceneLoad(zero<AkScene>(),-13,record_.next);
                }
                offset = cursor.next;
                continue;
            }
            if kind == 1 {
                scene.name = ak_scene_decode_text(input, record_.first);
            } else {
                let file_id: AkEntityId = record_.fields.id;
                let mut id: AkEntityId = zero<AkEntityId>();
                if kind == 2 {
                    if strict && ak_scene_map_get(&map,file_id).index != 0 { return AkSceneLoad(zero<AkScene>(),-6,offset); }
                    id = ak_ecs_create(&mut scene.world, ak_scene_decode_text(input, record_.first));
                    if id.index == 0 { return AkSceneLoad(zero<AkScene>(), -4, offset); }
                    ak_scene_map_set(&mut map, file_id, id);
                } else {
                    id = ak_scene_map_get(&map, file_id);
                    if strict && id.index == 0 { return AkSceneLoad(zero<AkScene>(),-7,offset); }
                }
                if id.index != 0 {
                    ak_scene_apply(&mut scene.world.entities[cast<USize>(id.index) - 1], input, record_);
                }
            }
            offset = record_.next;
        }
    }

    fn ak_scene_load(path: Slice<U8>) -> AkSceneLoad {
        let file: OsRead = os_file_read(path, 536870912);
        if file.status != 0 { return AkSceneLoad(zero<AkScene>(), file.status, 0); }
        return ak_scene_parse(slice(&file.bytes, 0, len(&file.bytes)));
    }

    fn ak_scene_save_entity(output: &mut Buffer<U8>, id: AkEntityId, entity: &AkEntity) -> Bool {
        let t: AkEulerTransform = entity.transform.value;
        let mut fields: AkSceneFields = zero<AkSceneFields>();
        fields.kind = 2;
        fields.id = id;
        fields.values = array<Array<F32,9>>(t.position.x, t.position.y, t.position.z, t.rotation.x, t.rotation.y,
            t.rotation.z, t.scale.x, t.scale.y, t.scale.z);
        return ak_scene_emit_record(output, fields, slice(&entity.name, 0, len(&entity.name)), utf8_bytes(""));
    }

    fn ak_scene_save_components(output: &mut Buffer<U8>, id: AkEntityId, entity: &AkEntity, version: U32) -> Bool {
        let mut fields: AkSceneFields = zero<AkSceneFields>();
        fields.id = id;
        let empty: Slice<U8> = utf8_bytes("");
        if (entity.components & U32(2)) != 0 {
            fields.kind = 3;
            fields.world = entity.position.value;
            fields.flag = entity.position.authoritative;
            if !ak_scene_emit_record(output, fields, empty, empty) { return false; }
        }
        if (entity.components & U32(4)) != 0 {
            fields.kind = 4;
            fields.values[0] = entity.camera.fov;
            fields.values[1] = entity.camera.near;
            fields.values[2] = entity.camera.far;
            fields.flag = entity.camera.primary;
            if !ak_scene_emit_record(output, fields, empty, empty) { return false; }
        }
        if (entity.components & U32(8)) != 0 {
            fields.kind = 5;
            let l: AkEntityLight = entity.light;
            fields.light = l.kind;
            fields.values = array<Array<F32,9>>(l.intensity, l.color.x, l.color.y, l.color.z, l.range, l.inner, l.outer, 0.0, 0.0);
            if !ak_scene_emit_record(output, fields, empty, empty) { return false; }
        }
        if (entity.components & U32(16)) != 0 {
            fields.kind = 6;
            if !ak_scene_emit_record(output, fields, slice(&entity.mesh.mesh, 0, len(&entity.mesh.mesh)),
                slice(&entity.mesh.material, 0, len(&entity.mesh.material))) { return false; }
        }
        if (entity.components & U32(32)) != 0 {
            fields.kind = 7;
            let b: AkAabb = entity.bounds.local;
            fields.values = array<Array<F32,9>>(b.minimum.x, b.minimum.y, b.minimum.z, b.maximum.x, b.maximum.y,
                b.maximum.z, 0.0, 0.0, 0.0);
            if !ak_scene_emit_record(output, fields, empty, empty) { return false; }
        }
        if entity.terrain.cells != 0 {
            let t: &AkTerrain = &entity.terrain;
            if !ak_terrain_valid(t.cells,t.span) || len(&t.heights) != (t.cells+1)*(t.cells+1) || (entity.components & U32(80)) != 16 { return false; }
            ak_text_append(output,utf8_bytes("terrain"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(t.cells));
            if !ak_scene_emit_real(output,cast<F64>(t.span)) { return false; }
            ak_scene_emit_signed(output,cast<I64>(t.seed));
            let large: Bool = t.cells > 256;
            if large && (version < 45 || t.streaming) { return false; }
            let mut words: Array<U32,192> = zero<Array<U32,192>>();
            for k in 0..len(&t.heights) {
                if large {
                    if !is_finite(t.heights[k]) || abs(t.heights[k]) > 32768.0 { return false; }
                    words[k%192] = bits(t.heights[k]);
                    if (k%192 == 191 || k+1 == len(&t.heights)) && !ak_scene_grid_write(output,&words,k%192+1,32) { return false; }
                    continue;
                }
                if k%(t.cells+1) == 0 { push(output,U8(10)); }
                if !ak_scene_emit_real(output,cast<F64>(t.heights[k])) { return false; }
            }
            if version >= 27 {
                let mut order: Array<USize,192> = zero<Array<USize,192>>();
                if !ak_land_order(&t.nodes,&mut order) || (len(&t.paint) != 0 && len(&t.paint) != len(&t.heights)) { return false; }
                push(output,U8(10));
                ak_scene_emit_signed(output,cast<I64>(len(&t.paint)));
                for k in 0..len(&t.paint) {
                    let c: U32 = t.paint[k];
                    if c > 16777215 || (c & 255)+((c >> 8) & 255)+(c >> 16) > 255 { return false; }
                    if large {
                        words[k%192] = c;
                        if (k%192 == 191 || k+1 == len(&t.paint)) && !ak_scene_grid_write(output,&words,k%192+1,24) { return false; }
                        continue;
                    }
                    if k%(t.cells+1) == 0 { push(output,U8(10)); }
                    ak_scene_emit_signed(output,cast<I64>(c));
                }
                ak_scene_emit_signed(output,cast<I64>(len(&t.nodes)));
                for k in 0..len(&t.nodes) {
                    let n: AkLandNode = t.nodes[k];
                    push(output,U8(10));
                    ak_scene_emit_signed(output,cast<I64>(n.kind));
                    ak_scene_emit_signed(output,cast<I64>(n.a));
                    ak_scene_emit_signed(output,cast<I64>(n.b));
                    if !ak_scene_emit_real(output,cast<F64>(n.amount)) || !ak_scene_emit_real(output,cast<F64>(n.detail)) { return false; }
                    ak_scene_emit_signed(output,cast<I64>(n.x));
                    ak_scene_emit_signed(output,cast<I64>(n.y));
                }
                if len(&t.layers) > 12 { return false; }
                if version >= 47 && !ak_land_sheet(t,t).valid { return false; }
                let mut used: Array<Bool,12> = zero<Array<Bool,12>>();
                ak_scene_emit_signed(output,cast<I64>(len(&t.layers)));
                for i in 0..len(&t.layers) {
                    let layer: &AkLandLayer = &t.layers[i];
                    if layer.channel >= 12 || used[layer.channel] || !ak_land_pixels_valid(layer) { return false; }
                    used[layer.channel] = true;
                    ak_scene_emit_signed(output,cast<I64>(layer.channel));
                    for j in 0..16384 {
                        if j%128 == 0 { push(output,U8(10)); }
                        if layer.pixels[j] > 16777215 { return false; }
                        ak_scene_emit_signed(output,cast<I64>(layer.pixels[j]));
                    }
                    if version >= 31 {
                        if layer.repeats < 1 || layer.repeats > 64 || (len(&layer.pbr) != 0 && len(&layer.pbr) != 49152) { return false; }
                        ak_scene_emit_signed(output,cast<I64>(layer.repeats));
                        if version >= 44 {
                            if !ak_land_distant_valid(t.distant[layer.channel]) { return false; }
                            ak_scene_emit_signed(output,cast<I64>(t.distant[layer.channel]));
                        }
                        if version >= 46 {
                            if !ak_land_close_valid(t.close_tiling[layer.channel]) { return false; }
                            ak_scene_emit_signed(output,cast<I64>(t.close_tiling[layer.channel]));
                        }
                        ak_scene_emit_signed(output,cast<I64>(len(&layer.pbr)/49152));
                        if layer.channel >= 4 {
                            if len(&layer.mask) != len(&t.heights) { return false; }
                            for j in 0..len(&layer.mask) {
                                if large {
                                    words[j%192] = cast<U32>(layer.mask[j]);
                                    if (j%192 == 191 || j+1 == len(&layer.mask)) && !ak_scene_grid_write(output,&words,j%192+1,8) { return false; }
                                    continue;
                                }
                                if j%128 == 0 { push(output,U8(10)); }
                                ak_scene_emit_signed(output,cast<I64>(layer.mask[j]));
                            }
                        }
                        for j in 0..len(&layer.pbr) {
                            if j%128 == 0 { push(output,U8(10)); }
                            ak_scene_emit_signed(output,cast<I64>(layer.pbr[j]));
                        }
                    }
                    if version >= 47 {
                        ak_scene_emit_signed(output,cast<I64>(ak_land_hd_code(layer)));
                        for j in 16385..len(&layer.pixels) {
                            let pos: USize = (j-16385)%192;
                            if layer.pixels[j] > 16777215 { return false; }
                            words[pos] = layer.pixels[j];
                            if (pos == 191 || j+1 == len(&layer.pixels)) && !ak_scene_grid_write(output,&words,pos+1,24) { return false; }
                        }
                    }
                }
            }
            if version >= 31 {
                let mut stream: I64 = 0;
                if t.streaming { stream = 1; }
                ak_scene_emit_signed(output,stream);
                ak_scene_emit_signed(output,cast<I64>(t.scatter));
                ak_scene_emit_signed(output,cast<I64>(t.scatter_generation));
            }
            push(output,U8(10));
            if len(&t.palette) != 0 {
                ak_text_append(output,utf8_bytes("palette"));
                ak_scene_emit_id(output,id);
                ak_scene_emit_signed(output,cast<I64>(len(&t.palette)));
                for i in 0..len(&t.palette) {
                    let item: AkPlantSlot = t.palette[i];
                    ak_scene_emit_signed(output,cast<I64>(item.key));
                    ak_scene_emit_id(output,AkEntityId(item.index,item.generation));
                }
                push(output,U8(10));
            }
        }
        if len(&entity.shader) != 0 {
            if (entity.components & U32(80)) != 16 || !ak_shader_order(&entity.shader).valid { return false; }
            ak_text_append(output,utf8_bytes("shader"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(len(&entity.shader)));
            for i in 0..len(&entity.shader) {
                let node: AkShaderNode = entity.shader[i];
                ak_scene_emit_signed(output,cast<I64>(node.op));
                ak_scene_emit_signed(output,cast<I64>(node.x));
                ak_scene_emit_signed(output,cast<I64>(node.y));
                if !ak_scene_emit_vec3(output,node.value) { return false; }
                let mut inputs: USize = ak_shader_inputs(node.op);
                if version < 17 && node.op == 0 { inputs = 6; }
                for j in 0..inputs { ak_scene_emit_signed(output,cast<I64>(node.pins[j])); }
            }
            push(output,U8(10));
        }
        if entity.surface.enabled {
            let m: AkSurfaceEdit = entity.surface;
            if !ak_surface_edit_valid(m) || (entity.components & U32(80)) != 16 { return false; }
            ak_text_append(output,utf8_bytes("surface"));
            ak_scene_emit_id(output,id);
            if !ak_scene_emit_vec3(output,m.color) || !ak_scene_emit_real(output,cast<F64>(m.roughness)) ||
                !ak_scene_emit_real(output,cast<F64>(m.metallic)) || !ak_scene_emit_vec3(output,m.emission) ||
                !ak_scene_emit_real(output,cast<F64>(m.opacity)) { return false; }
            push(output,U8(10));
            if len(&entity.maps) != 0 || m.normal_scale != 1.0 || m.occlusion != 1.0 {
                if len(&entity.maps) > 5 { return false; }
                ak_text_append(output,utf8_bytes("maps"));
                ak_scene_emit_id(output,id);
                if !ak_scene_emit_real(output,cast<F64>(m.normal_scale)) || !ak_scene_emit_real(output,cast<F64>(m.occlusion)) { return false; }
                for j in 0..5 {
                    push(output,U8(32));
                    if j < len(&entity.maps) {
                        let path: &Buffer<U8> = &entity.maps[j].path;
                        ak_text_quoted(output,slice(path,0,len(path)));
                    } else { ak_text_quoted(output,utf8_bytes("")); }
                }
                push(output,U8(10));
            }
        }
        if entity.emitter.mode != 0 {
            let e: AkEmitter = entity.emitter;
            if !ak_emitter_valid(e) || (entity.components & U32(16)) == 0 { return false; }
            ak_text_append(output,utf8_bytes("emitter"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(e.mode));
            ak_scene_emit_signed(output,cast<I64>(e.seed));
            if !ak_scene_emit_real(output,cast<F64>(e.rate)) || !ak_scene_emit_real(output,cast<F64>(e.lifetime)) ||
                !ak_scene_emit_real(output,cast<F64>(e.delay)) || !ak_scene_emit_real(output,cast<F64>(e.speed)) ||
                !ak_scene_emit_real(output,cast<F64>(e.spread)) || !ak_scene_emit_real(output,cast<F64>(e.drag)) ||
                !ak_scene_emit_vec3(output,e.acceleration) || !ak_scene_emit_real(output,cast<F64>(e.size)) ||
                !ak_scene_emit_real(output,cast<F64>(e.end_size)) || !ak_scene_emit_real(output,cast<F64>(e.spin)) ||
                !ak_scene_emit_vec3(output,e.color) || !ak_scene_emit_vec3(output,e.end_color) ||
                !ak_scene_emit_real(output,cast<F64>(e.opacity)) { return false; }
            push(output,U8(10));
        }
        for i in 0..8 {
            let item: AkMorphSlot = entity.playback.morph.slots[i];
            if item.index == 0 { continue; }
            if item.index > 65536 || (entity.components & U32(80)) != 16 || !is_finite(item.value) { return false; }
            ak_text_append(output,utf8_bytes("morph"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(item.index-1));
            if !ak_scene_emit_real(output,cast<F64>(item.value)) { return false; }
            push(output,U8(10));
        }
        if entity.playback.motion.driver != 0 {
            let m: AkMotion = entity.playback.motion;
            if !ak_motion_valid(m) || (entity.components & U32(80)) != 16 { return false; }
            ak_text_append(output,utf8_bytes("animator"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(m.driver));
            ak_scene_emit_signed(output,cast<I64>(m.state));
            for i in 0..5 { ak_scene_emit_signed(output,cast<I64>(m.clips[i])); }
            if !ak_scene_emit_real(output,cast<F64>(m.run)) || !ak_scene_emit_real(output,cast<F64>(m.fade)) ||
                !ak_scene_emit_real(output,cast<F64>(m.mix)) { return false; }
            push(output,U8(10));
        }
        if entity.playback.ik.tip != 0 {
            let ik: AkLimb = entity.playback.ik;
            if !ak_limb_valid(ik) || (entity.components & U32(80)) != 16 { return false; }
            ak_text_append(output,utf8_bytes("ik"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(ik.tip));
            if !ak_scene_emit_vec3(output,ik.target) || !ak_scene_emit_vec3(output,ik.pole) ||
                !ak_scene_emit_real(output,cast<F64>(ik.weight)) { return false; }
            push(output,U8(10));
        }
        if entity.playback.mode != 0 {
            let p: AkPlayback = entity.playback;
            if !ak_playback_valid(p) || (entity.components & U32(16)) == 0 { return false; }
            ak_text_append(output,utf8_bytes("anim"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(p.clip));
            if !ak_scene_emit_real(output,cast<F64>(p.rate)) || !ak_scene_emit_real(output,cast<F64>(p.start)) { return false; }
            ak_scene_emit_signed(output,cast<I64>(p.mode));
            push(output,U8(10));
        }
        if entity.script.kind != 0 {
            let s: AkScript = entity.script;
            if !ak_script_valid(s) { return false; }
            ak_text_append(output,utf8_bytes("script"));
            ak_scene_emit_id(output,id);
            push(output,U8(32));
            ak_text_append(output,utf8_bytes(ak_script_name(s.kind)));
            if !ak_scene_emit_vec3(output,s.axis) || !ak_scene_emit_real(output,cast<F64>(s.speed)) ||
                !ak_scene_emit_real(output,cast<F64>(s.range)) { return false; }
            ak_scene_emit_signed(output,cast<I64>(s.channel));
            ak_scene_emit_signed(output,cast<I64>(s.value));
            if !ak_scene_emit_real(output,s.progress) { return false; }
            ak_scene_emit_signed(output,cast<I64>(s.flags));
            push(output,U8(10));
        }
        if entity.ortho_height != 0.0 {
            if (entity.components & U32(4)) == 0 { return false; }
            ak_text_append(output,utf8_bytes("camera2d"));
            ak_scene_emit_id(output,id);
            if !ak_scene_emit_real(output,cast<F64>(entity.ortho_height)) { return false; }
            push(output,U8(10));
        }
        if (entity.components & U32(64)) != 0 {
            let sprite: AkSprite = entity.sprite;
            if !ak_sprite_valid(sprite) || (entity.components & U32(16)) == 0 { return false; }
            ak_text_append(output,utf8_bytes("sprite"));
            ak_scene_emit_id(output,id);
            ak_scene_emit_signed(output,cast<I64>(sprite.layer));
            if !ak_scene_emit_real(output,cast<F64>(sprite.pivot_x)) || !ak_scene_emit_real(output,cast<F64>(sprite.pivot_y)) ||
                !ak_scene_emit_vec3(output,sprite.tint) || !ak_scene_emit_real(output,cast<F64>(sprite.opacity)) { return false; }
            ak_scene_emit_signed(output,cast<I64>(sprite.columns));
            ak_scene_emit_signed(output,cast<I64>(sprite.rows));
            ak_scene_emit_signed(output,cast<I64>(sprite.first));
            ak_scene_emit_signed(output,cast<I64>(sprite.frames));
            ak_scene_emit_signed(output,cast<I64>(sprite.fps));
            ak_scene_emit_signed(output,cast<I64>(sprite.flags));
            if !ak_scene_emit_real(output,cast<F64>(sprite.speed)) { return false; }
            push(output,U8(10));
        }
        return true;
    }

    fn ak_scene_emit_id(output: &mut Buffer<U8>, id: AkEntityId) -> Unit {
        ak_scene_emit_signed(output,cast<I64>(id.index));
        ak_scene_emit_signed(output,cast<I64>(id.generation));
    }

    fn ak_scene_emit_vec3(output: &mut Buffer<U8>, v: AkVec3) -> Bool {
        return ak_scene_emit_real(output,cast<F64>(v.x)) && ak_scene_emit_real(output,cast<F64>(v.y)) &&
            ak_scene_emit_real(output,cast<F64>(v.z));
    }

    fn ak_scene_save_body(output: &mut Buffer<U8>, b: AkPhysicsBody) -> Bool {
        ak_text_append(output,utf8_bytes("body"));
        ak_scene_emit_id(output,b.entity);
        ak_scene_emit_signed(output,cast<I64>(b.kind));
        ak_scene_emit_signed(output,cast<I64>(b.flags));
        if !ak_scene_emit_real(output,cast<F64>(b.mass)) || !ak_scene_emit_real(output,cast<F64>(b.damping)) ||
            !ak_scene_emit_real(output,cast<F64>(b.gravity_scale)) || !ak_scene_emit_real(output,cast<F64>(b.friction)) ||
            !ak_scene_emit_real(output,cast<F64>(b.restitution)) || !ak_scene_emit_vec3(output,b.velocity) ||
            !ak_scene_emit_vec3(output,b.force) { return false; }
        if b.sleeping { ak_scene_emit_signed(output,1); }
        else { ak_scene_emit_signed(output,0); }
        if !ak_scene_emit_real(output,cast<F64>(b.sleep_time)) { return false; }
        push(output,U8(10));
        return true;
    }

    fn ak_scene_save_collider(output: &mut Buffer<U8>, entity: AkEntityId, c: AkPhysicsCollider) -> Bool {
        ak_text_append(output,utf8_bytes("collider"));
        ak_scene_emit_id(output,entity);
        ak_scene_emit_signed(output,cast<I64>(c.kind));
        ak_scene_emit_signed(output,cast<I64>(c.flags));
        ak_scene_emit_signed(output,cast<I64>(c.layer));
        ak_scene_emit_signed(output,cast<I64>(c.mask));
        ak_scene_emit_signed(output,cast<I64>(c.event_mask));
        let m: AkPhysicsMaterial = c.material;
        if !ak_scene_emit_vec3(output,c.center) ||
            !ak_scene_emit_vec3(output,AkVec3(c.rotation.x,c.rotation.y,c.rotation.z)) ||
            !ak_scene_emit_real(output,cast<F64>(c.rotation.w)) || !ak_scene_emit_vec3(output,c.extent) ||
            !ak_scene_emit_real(output,cast<F64>(c.radius)) || !ak_scene_emit_real(output,cast<F64>(c.half_height)) ||
            !ak_scene_emit_real(output,cast<F64>(c.contact_offset)) || !ak_scene_emit_real(output,cast<F64>(c.rest_offset)) ||
            !ak_scene_emit_real(output,cast<F64>(m.static_friction)) || !ak_scene_emit_real(output,cast<F64>(m.friction)) ||
            !ak_scene_emit_real(output,cast<F64>(m.restitution)) || !ak_scene_emit_real(output,cast<F64>(m.rolling)) ||
            !ak_scene_emit_real(output,cast<F64>(m.density)) || !ak_scene_emit_real(output,cast<F64>(m.hardness)) { return false; }
        ak_scene_emit_signed(output,cast<I64>(m.friction_combine));
        ak_scene_emit_signed(output,cast<I64>(m.restitution_combine));
        push(output,U8(10));
        if c.barrier.preset != 0 && (c.material.density <= 0.0 || !ak_barrier_save(output,entity,c.barrier)) { return false; }
        if c.fracture.cells != 0 { return c.barrier.preset != 0 && ak_break_save(output,entity,c.fracture); }
        return true;
    }

    fn ak_scene_save_distance(output: &mut Buffer<U8>, a: AkEntityId, b: AkEntityId, c: AkPhysicsDistance) -> Bool {
        ak_text_append(output,utf8_bytes("distance"));
        ak_scene_emit_id(output,a);
        ak_scene_emit_id(output,b);
        if !ak_scene_emit_vec3(output,c.anchor_a) || !ak_scene_emit_vec3(output,c.anchor_b) ||
            !ak_scene_emit_real(output,cast<F64>(c.rest)) || !ak_scene_emit_real(output,cast<F64>(c.lower)) ||
            !ak_scene_emit_real(output,cast<F64>(c.upper)) || !ak_scene_emit_real(output,cast<F64>(c.stiffness)) ||
            !ak_scene_emit_real(output,cast<F64>(c.damping)) { return false; }
        push(output,U8(10));
        return true;
    }

    fn ak_scene_save_character(output: &mut Buffer<U8>, id: AkEntityId, controller: AkCharacterController) -> Bool {
        ak_text_append(output,utf8_bytes("character"));
        ak_scene_emit_id(output,id);
        ak_scene_emit_signed(output,cast<I64>(controller.flags));
        let config: AkCharacterConfig = controller.config;
        if !ak_scene_emit_real(output,cast<F64>(config.skin)) || !ak_scene_emit_real(output,cast<F64>(config.step)) ||
            !ak_scene_emit_real(output,cast<F64>(config.snap)) || !ak_scene_emit_real(output,cast<F64>(config.slope_degrees)) ||
            !ak_scene_emit_real(output,cast<F64>(config.speed)) || !ak_scene_emit_real(output,cast<F64>(config.acceleration)) ||
            !ak_scene_emit_real(output,cast<F64>(config.air_acceleration)) || !ak_scene_emit_real(output,cast<F64>(config.gravity_scale)) ||
            !ak_scene_emit_real(output,cast<F64>(config.jump_speed)) { return false; }
        ak_scene_emit_signed(output,cast<I64>(config.iterations));
        ak_scene_emit_signed(output,cast<I64>(config.query_flags));
        if !ak_scene_emit_vec3(output,controller.desired) { return false; }
        push(output,U8(10));
        return true;
    }

    fn ak_pool_profile_valid(p: AkPoolProfile) -> Bool {
        return p.capacity > 0 && p.capacity <= 1024 && p.initial <= p.capacity &&
            is_finite(p.lifetime) && p.lifetime >= 0.0 && p.lifetime <= 86400.0;
    }

    fn ak_pool_allowed(scene: &AkScene, id: AkEntityId) -> Bool {
        if ak_ecs_row(&scene.world,id) == 0 { return false; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        if (e.region.mode & U32(3)) != 0 { return false; }
        if (e.components & U32(5)) != 1 || e.family.parent.index != 0 || e.family.children != 0 ||
            len(&e.keys) != 0 || len(&e.clip) != 0 || e.script.kind != 0 || e.agent.mode != 0 || e.surface_nav.kind != 0 ||
            e.widget.kind != 0 || e.terrain.cells != 0 || e.trail.kind != 0 || e.decal.kind != 0 ||
            e.life.source.index != 0 || e.sprite.speed > 0.0 { return false; }
        let b: USize = ak_physics_body_slot(&scene.physics,id);
        if b == len(&scene.physics.bodies) { return true; }
        for i in 0..len(&scene.characters.controllers) {
            if scene.characters.controllers[i].body == b { return false; }
        }
        for i in 0..len(&scene.physics.constraints) {
            if scene.physics.constraints[i].a == b || scene.physics.constraints[i].b == b { return false; }
        }
        return true;
    }

    fn ak_health_fragment_pool(scene: &AkScene, id: AkEntityId) -> Bool {
        if ak_ecs_row(&scene.world,id) == 0 { return false; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
        if e.life.profile.capacity == 0 || e.health.pieces != 0 { return false; }
        let i: USize = ak_physics_body_slot(&scene.physics,id);
        if i == len(&scene.physics.bodies) || scene.physics.bodies[i].kind != 2 { return false; }
        if e.life.state == 1 { return (e.life.flags & U32(1)) != 0; }
        return ak_physics_enabled(scene.physics.bodies[i]);
    }

    fn ak_health_allowed(scene: &AkScene, id: AkEntityId, p: AkHealthProfile) -> Bool {
        if !ak_health_valid(p) || (p.response != 0 && !ak_pool_allowed(scene,id)) { return false; }
        if p.pieces == 0 { return true; }
        return p.fragments.index != id.index && ak_health_fragment_pool(scene,p.fragments);
    }

    fn ak_rotor_save(out: &mut Buffer<U8>, id: AkEntityId, p: AkRotor) -> Bool {
        if !ak_rotor_valid(p) { return false; }
        ak_text_append(out,utf8_bytes("rotor")); ak_scene_emit_id(out,id);
        let v: Array<F32,7> = array<Array<F32,7>>(p.length,p.rate,p.lift,p.align,p.specific,p.cooling,p.damping);
        for i in 0..7 { if !ak_scene_emit_real(out,cast<F64>(v[i])) { return false; } }
        push(out,U8(10)); return true;
    }

    fn ak_rotor_load(scene: &mut AkScene, input: Slice<U8>, c: &mut AkSceneCursor, map: &AkSceneMap) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,c,map);
        if id.index == 0 { return false; }
        let p: &mut AkWeaponProfile = &mut scene.world.entities[cast<USize>(id.index)-1].weapon;
        if p.magazine == 0 || p.rotor.length != 0.0 { return false; }
        let mut v: Array<F32,7> = zero<Array<F32,7>>();
        for i in 0..7 { v[i] = ak_scene_f32(input,c); }
        p.rotor = AkRotor(v[0],v[1],v[2],v[3],v[4],v[5],v[6]);
        return c.valid && p.instant == 0 && ak_rotor_valid(p.rotor);
    }

    fn ak_break_supported(s: &AkScene, index: USize) -> Bool {
        if index >= len(&s.physics.colliders) { return false; }
        let c: AkPhysicsCollider = s.physics.colliders[index];
        if c.body >= len(&s.physics.bodies) || (c.flags & U32(2)) != 0 { return false; }
        let b: AkPhysicsBody = s.physics.bodies[c.body];
        if b.kind != 0 || ak_ecs_row(&s.world,b.entity) == 0 || ak_geo_length_squared(c.center) > 0.000001 ||
            abs(c.rotation.w) < 0.99999 { return false; }
        let e: &AkEntity = &s.world.entities[cast<USize>(b.entity.index)-1];
        let k: U32 = ak_mesh_kind(slice(&e.mesh.mesh,0,len(&e.mesh.mesh)));
        if k < 3 || k > 6 || e.life.profile.capacity != 0 || e.life.source.index != 0 { return false; }
        let mut h: AkVec3 = ak_geo_scale(e.transform.value.scale,0.5);
        if k == 6 { h.y = h.y*2.0; }
        if ak_pc_min(h.x,ak_pc_min(h.y,h.z)) < 0.001 || ak_pc_max(h.x,ak_pc_max(h.y,h.z)) > 10000.0 { return false; }
        let mut extent: AkVec3 = c.extent;
        if c.kind == 0 || c.kind == 3 {
            if (c.kind == 0 && k != 4) || (c.kind == 3 && k != 6) { return false; }
            extent = AkVec3(c.radius,c.radius,c.radius);
            if c.kind == 3 { extent.y = extent.y+c.half_height; }
        }
        if c.kind == 2 && abs(b.rotation.w) < 0.99999 { return false; }
        if ak_geo_length_squared(ak_geo_subtract(h,extent)) > 0.000001 { return false; }
        for j in 0..len(&s.physics.colliders) {
            if j != index && s.physics.colliders[j].body == c.body && (s.physics.colliders[j].flags & U32(2)) == 0 { return false; }
        }
        return true;
    }

    fn ak_break_validate(s: &AkScene) -> Bool {
        for i in 0..len(&s.physics.colliders) {
            let c: AkPhysicsCollider = s.physics.colliders[i];
            if c.fracture.cells != 0 && (!ak_break_supported(s,i) || c.barrier.preset == 0 || !ak_break_valid(c.fracture)) { return false; }
        }
        return true;
    }

    fn ak_break_save(out: &mut Buffer<U8>, id: AkEntityId, p: AkBreakProfile) -> Bool {
        if !ak_break_valid(p) { return false; }
        ak_text_append(out,utf8_bytes("fracture")); ak_scene_emit_id(out,id);
        let keys: Array<U32,5> = array<Array<U32,5>>(p.cells,p.style,p.seed,p.budget,p.grain);
        for i in 0..5 { ak_scene_emit_signed(out,cast<I64>(keys[i])); }
        let v: Array<F32,10> = array<Array<F32,10>>(p.radius,p.threshold,p.toughness,p.life,p.stretch,
            p.specific,p.conductivity,p.soften,p.heat,p.latent);
        for i in 0..10 { if !ak_scene_emit_real(out,cast<F64>(v[i])) { return false; } }
        push(out,U8(10)); return true;
    }

    fn ak_break_load(scene: &mut AkScene, input: Slice<U8>, c: &mut AkSceneCursor, map: &AkSceneMap) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,c,map);
        let n: USize = len(&scene.physics.colliders);
        if id.index == 0 || n == 0 { return false; }
        let col: &mut AkPhysicsCollider = &mut scene.physics.colliders[n-1];
        let body: AkEntityId = scene.physics.bodies[col.body].entity;
        if col.barrier.preset == 0 || col.fracture.cells != 0 || body.index != id.index || body.generation != id.generation { return false; }
        let mut p: AkBreakProfile = zero<AkBreakProfile>();
        p.cells = ak_scene_u32(input,c); p.style = ak_scene_u32(input,c); p.seed = ak_scene_u32(input,c);
        p.budget = ak_scene_u32(input,c); p.grain = ak_scene_u32(input,c);
        p.radius = ak_scene_f32(input,c); p.threshold = ak_scene_f32(input,c); p.toughness = ak_scene_f32(input,c);
        p.life = ak_scene_f32(input,c); p.stretch = ak_scene_f32(input,c); p.specific = ak_scene_f32(input,c);
        p.conductivity = ak_scene_f32(input,c); p.soften = ak_scene_f32(input,c); p.heat = ak_scene_f32(input,c);
        p.latent = ak_scene_f32(input,c);
        if !c.valid || !ak_break_valid(p) { return false; }
        col.fracture = p;
        return true;
    }

    fn ak_weapon_load(scene: &mut AkScene, input: Slice<U8>, c: &mut AkSceneCursor, map: &AkSceneMap) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,c,map);
        if id.index == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        if scene.world.entities[at].weapon.magazine != 0 { return false; }
        let mut p: AkWeaponProfile = zero<AkWeaponProfile>();
        p.magazine = ak_scene_u32(input,c); p.reserve = ak_scene_u32(input,c); p.mode = ak_scene_u32(input,c);
        p.burst = ak_scene_u32(input,c); p.pellets = ak_scene_u32(input,c); p.kind = ak_scene_u32(input,c);
        p.layers = ak_scene_u32(input,c); p.passes = ak_scene_u32(input,c); p.bounces = ak_scene_u32(input,c);
        p.instant = ak_scene_u32(input,c); p.input = ak_scene_u32(input,c); p.tracer = ak_scene_f32(input,c);
        p.rpm = ak_scene_f32(input,c); p.reload = ak_scene_f32(input,c); p.speed = ak_scene_f32(input,c);
        p.mass = ak_scene_f32(input,c); p.diameter = ak_scene_f32(input,c); p.drag = ak_scene_f32(input,c);
        p.gravity = ak_scene_f32(input,c); p.range = ak_scene_f32(input,c); p.power = ak_scene_f32(input,c);
        p.spread = ak_scene_f32(input,c); p.recoil = ak_scene_f32(input,c); p.muzzle = ak_scene_f32(input,c);
        p.air = ak_scene_f32(input,c); p.wind = ak_scene_read_vec3(input,c); p.blast = ak_scene_f32(input,c);
        if !c.valid || !ak_weapon_valid(p) { return false; }
        scene.world.entities[at].weapon = p;
        return true;
    }

    fn ak_weapon_save(out: &mut Buffer<U8>, id: AkEntityId, p: AkWeaponProfile) -> Bool {
        if !ak_weapon_valid(p) { return false; }
        ak_text_append(out,utf8_bytes("weapon")); ak_scene_emit_id(out,id);
        let counts: Array<U32,10> = array<Array<U32,10>>(p.magazine,p.reserve,p.mode,p.burst,p.pellets,p.kind,
            p.layers,p.passes,p.bounces,p.instant);
        for i in 0..10 { ak_scene_emit_signed(out,cast<I64>(counts[i])); }
        ak_scene_emit_signed(out,cast<I64>(p.input));
        if !ak_scene_emit_real(out,cast<F64>(p.tracer)) { return false; }
        let v: Array<F32,17> = array<Array<F32,17>>(p.rpm,p.reload,p.speed,p.mass,p.diameter,p.drag,p.gravity,p.range,
            p.power,p.spread,p.recoil,p.muzzle,p.air,p.wind.x,p.wind.y,p.wind.z,p.blast);
        for i in 0..17 { if !ak_scene_emit_real(out,cast<F64>(v[i])) { return false; } }
        push(out,U8(10));
        return true;
    }

    // Immediately follows its collider. This keeps compound shapes independent on copy and remap.
    fn ak_barrier_load(scene: &mut AkScene, input: Slice<U8>, c: &mut AkSceneCursor, map: &AkSceneMap) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,c,map);
        let n: USize = len(&scene.physics.colliders);
        if id.index == 0 || n == 0 { return false; }
        let col: &mut AkPhysicsCollider = &mut scene.physics.colliders[n-1];
        let body: AkEntityId = scene.physics.bodies[col.body].entity;
        if col.barrier.preset != 0 || body.index != id.index || body.generation != id.generation || col.material.density <= 0.0 { return false; }
        let mut b: AkBarrier = zero<AkBarrier>();
        b.preset = ak_scene_u32(input,c); b.sound = ak_scene_f32(input,c); b.strength = ak_scene_f32(input,c);
        b.modulus = ak_scene_f32(input,c); b.loss = ak_scene_f32(input,c); b.deformation = ak_scene_f32(input,c);
        b.dissipation = ak_scene_f32(input,c); b.thickness = ak_scene_f32(input,c);
        if !c.valid || !ak_barrier_valid(b) { return false; }
        col.barrier = b;
        return true;
    }

    fn ak_barrier_save(out: &mut Buffer<U8>, id: AkEntityId, b: AkBarrier) -> Bool {
        if !ak_barrier_valid(b) { return false; }
        ak_text_append(out,utf8_bytes("barrier")); ak_scene_emit_id(out,id);
        ak_scene_emit_signed(out,cast<I64>(b.preset));
        let v: Array<F32,7> = array<Array<F32,7>>(b.sound,b.strength,b.modulus,b.loss,b.deformation,b.dissipation,b.thickness);
        for i in 0..7 { if !ak_scene_emit_real(out,cast<F64>(v[i])) { return false; } }
        push(out,U8(10));
        return true;
    }


    fn ak_health_load(scene: &mut AkScene, input: Slice<U8>, c: &mut AkSceneCursor, map: &AkSceneMap) -> Bool {
        let id: AkEntityId = ak_scene_read_id(input,c,map);
        if id.index == 0 || scene.world.entities[cast<USize>(id.index)-1].health.maximum != 0.0 { return false; }
        let mut p: AkHealthProfile = zero<AkHealthProfile>();
        p.maximum = ak_scene_f32(input,c); p.armor = ak_scene_f32(input,c);
        for i in 0..4 { p.resistance[i] = ak_scene_f32(input,c); }
        p.regeneration = ak_scene_f32(input,c); p.delay = ak_scene_f32(input,c);
        p.threshold = ak_scene_f32(input,c); p.impact = ak_scene_f32(input,c);
        p.response = ak_scene_u32(input,c);
        let index: U32 = ak_scene_u32(input,c);
        let generation: U32 = ak_scene_u32(input,c);
        if index != 0 || generation != 0 {
            p.fragments = ak_scene_map_get(map,AkEntityId(index,generation));
            if p.fragments.index == 0 { return false; }
        }
        p.pieces = ak_scene_u32(input,c); p.speed = ak_scene_f32(input,c);
        if !c.valid || !ak_health_valid(p) { return false; }
        scene.world.entities[cast<USize>(id.index)-1].health = p;
        return true;
    }

    fn ak_health_save(output: &mut Buffer<U8>, id: AkEntityId, p: AkHealthProfile) -> Bool {
        ak_text_append(output,utf8_bytes("health")); ak_scene_emit_id(output,id);
        if !ak_scene_emit_real(output,cast<F64>(p.maximum)) || !ak_scene_emit_real(output,cast<F64>(p.armor)) { return false; }
        for i in 0..4 { if !ak_scene_emit_real(output,cast<F64>(p.resistance[i])) { return false; } }
        if !ak_scene_emit_real(output,cast<F64>(p.regeneration)) || !ak_scene_emit_real(output,cast<F64>(p.delay)) ||
            !ak_scene_emit_real(output,cast<F64>(p.threshold)) || !ak_scene_emit_real(output,cast<F64>(p.impact)) { return false; }
        ak_scene_emit_signed(output,cast<I64>(p.response)); ak_scene_emit_id(output,p.fragments);
        ak_scene_emit_signed(output,cast<I64>(p.pieces));
        if !ak_scene_emit_real(output,cast<F64>(p.speed)) { return false; }
        push(output,U8(10));
        return true;
    }


    fn ak_pool_validate(scene: &AkScene) -> Bool {
        let mut total: U32 = 0;
        for row in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,row);
            let item: &AkEntity = &scene.world.entities[cast<USize>(id.index)-1];
            if item.health.maximum != 0.0 && item.life.source.index == 0 && !ak_health_allowed(scene,id,item.health) { return false; }
            let p: AkPoolProfile = item.life.profile;
            if p.capacity == 0 { continue; }
            if !ak_pool_profile_valid(p) || !ak_pool_allowed(scene,id) { return false; }
            total = total+p.capacity;
            if total > 4096 { return false; }
        }
        return true;
    }

    fn ak_scene_save_physics(output: &mut Buffer<U8>, scene: &AkScene) -> Bool {
        let physics: &AkPhysicsWorld = &scene.physics;
        ak_text_append(output,utf8_bytes("physics"));
        if !ak_scene_emit_vec3(output,physics.config.gravity) { return false; }
        push(output,U8(10));
        for i in 0..len(&physics.bodies) {
            let mut b: AkPhysicsBody = physics.bodies[i];
            if ak_ecs_row(&scene.world,b.entity) == 0 { continue; }
            let life: AkLifetime = scene.world.entities[cast<USize>(b.entity.index)-1].life;
            if life.source.index != 0 { continue; }
            if life.state != 0 { b.flags = life.flags; }
            if !ak_scene_save_body(output,b) { return false; }
        }
        for i in 0..len(&physics.colliders) {
            let c: AkPhysicsCollider = physics.colliders[i];
            let id: AkEntityId = physics.bodies[c.body].entity;
            if ak_ecs_row(&scene.world,id) != 0 && scene.world.entities[cast<USize>(id.index)-1].life.source.index == 0 && !ak_scene_save_collider(output,id,c) { return false; }
        }
        for i in 0..len(&physics.constraints) {
            let c: AkPhysicsDistance = physics.constraints[i];
            let a: AkEntityId = physics.bodies[c.a].entity;
            let b: AkEntityId = physics.bodies[c.b].entity;
            if ak_ecs_row(&scene.world,a) != 0 && ak_ecs_row(&scene.world,b) != 0 &&
                !ak_scene_save_distance(output,a,b,c) { return false; }
        }
        for i in 0..len(&scene.characters.controllers) {
            let controller: AkCharacterController = scene.characters.controllers[i];
            let id: AkEntityId = physics.bodies[controller.body].entity;
            if ak_ecs_row(&scene.world,id) != 0 && !ak_scene_save_character(output,id,controller) { return false; }
        }
        return true;
    }

    fn ak_scene_encode(scene: &AkScene, output: &mut Buffer<U8>) -> I32 {
        let g: AkVec3 = scene.physics.config.gravity;
        let extended: Bool = len(&scene.physics.bodies) != 0 || g.x != 0.0 || g.y != -9.80665 || g.z != 0.0;
        let mut version: U32 = 6;
        if extended { version = 7; }
        for i in 0..len(&scene.world.order) {
            let item: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if version < 8 && ((item.components & U32(64)) != 0 || item.ortho_height != 0.0) { version = 8; }
            if version < 9 && item.script.kind != 0 { version = 9; }
            if version < 10 && item.playback.mode != 0 { version = 10; }
            if version < 11 && (item.emitter.mode != 0 || item.surface.enabled) { version = 11; }
            if version < 12 && (item.playback.motion.driver != 0 || item.playback.ik.tip != 0) { version = 12; }
            if version < 16 && item.terrain.cells != 0 { version = 16; }
            if version < 17 && len(&item.shader) != 0 {
                if version < 15 { version = 15; }
                if item.shader[0].pins[6] != 0 { version = 17; }
                for j in 1..len(&item.shader) { if item.shader[j].op >= 46 { version = 17; break; } }
            }
            if version < 15 && item.surface.enabled && (len(&item.maps) != 0 || item.surface.normal_scale != 1.0 || item.surface.occlusion != 1.0) { version = 14; }
            if version < 13 {
                for j in 0..8 { if item.playback.morph.slots[j].index != 0 { version = 13; break; } }
            }
        }
        if scene.world.weather.enabled { version = 17; }
        if scene.world.post.enabled {
            version = 18;
            if ak_akari_custom(scene.world.post) { version = 19; }
        }
        if scene.world.lut.edge != 0 || (scene.world.post.enabled && ak_film_custom(scene.world.post)) { version = 20; }
        for i in 0..len(&scene.world.order) {
            let item: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if len(&item.clip) != 0 || len(&item.keys) != 0 { version = 24; break; }
            if item.widget.kind != 0 { version = 23; }
            if version < 22 && (item.family.parent.index != 0 || len(&item.prefab) != 0) { version = 22; }
            if len(&item.behaviours) != 0 && version < 21 { version = 21; }
            if item.shot.enabled && version < 20 { version = 20; }
        }
        if scene.world.sequence.duration != 0 { version = 24; }
        for i in 0..6 { if scene.world.buses[i].active { version = 24; } }
        if scene.world.navigation.cell != 0.0 { version = 25; }
        for i in 0..len(&scene.world.order) {
            let e: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if e.vfx.shape != 0 || e.decal.kind != 0 || e.trail.kind != 0 { version = 26; break; }
            if e.surface_nav.kind != 0 || e.agent.mode != 0 || len(&e.tasks) != 0 { version = 25; }
        }
        for i in 0..len(&scene.world.order) {
            let entity: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if entity.vfx.shape == 6 { version = 28; break; }
            let t: &AkTerrain = &entity.terrain;
            if len(&t.paint) != 0 || len(&t.nodes) != 0 || len(&t.layers) != 0 { version = 27; }
            for j in 0..len(&t.nodes) { if t.nodes[j].kind > 14 { version = 28; break; } }
            if version == 28 { break; }
        }
        for i in 0..len(&scene.world.order) {
            let item: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if item.family.detail != 0 || len(&item.terrain.nodes) > 32 { version = 29; break; }
            for j in 0..len(&item.terrain.nodes) { if item.terrain.nodes[j].kind > 26 { version = 29; break; } }
        }
        let optics: Bool = ak_post_valid(scene.world.post) && ak_optics_custom(scene.world.post);
        if optics { version = 30; }
        for i in 0..len(&scene.world.order) {
            let t: &AkTerrain = &scene.world.entities[cast<USize>(scene.world.order[i])-1].terrain;
            if t.streaming || t.scatter != 0 { version = 31; break; }
            for j in 0..len(&t.layers) {
                if t.layers[j].channel >= 4 || t.layers[j].repeats != 4 || len(&t.layers[j].pbr) != 0 { version = 31; break; }
            }
        }
        for i in 0..len(&scene.world.order) {
            let item: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if item.weapon.rotor.length != 0.0 { version = 35; break; }
            if item.weapon.magazine != 0 { version = 34; }
            if item.health.maximum != 0.0 && version < 33 { version = 33; }
            if item.life.profile.capacity != 0 && version < 32 { version = 32; }
        }
        for i in 0..len(&scene.physics.colliders) {
            if scene.physics.colliders[i].fracture.cells != 0 { version = 35; break; }
            if scene.physics.colliders[i].barrier.preset != 0 && version < 34 { version = 34; }
        }
        for i in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,i);
            if scene.world.entities[cast<USize>(id.index)-1].modules != 0 { version = 36; break; }
        }
        if scene.world.weather.enabled && scene.world.weather.geo.values[3] != 0.0 { version = 36; }
        let mut anchors: USize = 0;
        for i in 0..len(&scene.world.order) {
            let item: &AkEntity = &scene.world.entities[cast<USize>(scene.world.order[i])-1];
            if version < 37 && ((item.prefab_rev != 0 && len(&item.prefab) != 0) || (item.modules & ~U32(253788)) != 0) { version = 37; }
            if len(&item.terrain.palette) != 0 {
                if !ak_palette_valid(&scene.world,cast<USize>(scene.world.order[i])-1) { return -5; }
                if version < 38 { version = 38; }
            }
            if item.family.detail >= 4 && version < 38 { version = 38; }
            if item.region.mode != 0 {
                if !ak_region_valid(item.region) || (item.components & U32(1)) == 0 || item.family.detail != 0 { return -5; }
                if item.region.mode < 4 { anchors = anchors+1; if anchors > 32 { return -5; } }
                version = 39;
            }
        }
        if scene.world.weather.enabled && ak_volume_custom(scene.world.weather) && version < 38 { version = 38; }
        let cfg: AkNavTiling = scene.world.nav_tiles;
        if ak_nav_tiling_custom(cfg) {
            if !ak_nav_tiling_valid(cfg) { return -5; }
            version = 40;
        }
        let routing: AkNavRouting = ak_nav_routing(scene.world.routing);
        if ak_nav_routing_custom(routing) {
            if !ak_nav_routing_valid(routing) || (routing.mode == 2 && cfg.mode == 2) { return -5; }
            version = 41;
        }
        let policy: AkSimPolicy = ak_sim_policy(scene.world.sim_policy);
        if ak_sim_policy_custom(policy) {
            if !ak_sim_policy_valid(policy) { return -5; }
            version = 42;
        }
        if scene.world.weather.enabled && ak_leaf_custom(scene.world.weather) { version = 43; }
        for i in 0..len(&scene.world.order) {
            let t: &AkTerrain = &scene.world.entities[cast<USize>(scene.world.order[i])-1].terrain;
            for j in 0..len(&t.layers) {
                let channel: USize = t.layers[j].channel;
                if channel >= 12 { return -5; }
                if t.close_tiling[channel] != 0 { version = 46; break; }
                if t.distant[channel] != 0 { version = 44; }
            }
            if version == 46 { break; }
        }
        let mut grid_bytes: USize = 536870912;
        for i in 0..len(&scene.world.order) {
            let t: &AkTerrain = &scene.world.entities[cast<USize>(scene.world.order[i])-1].terrain;
            for j in 0..len(&t.layers) {
                if len(&t.layers[j].pixels) <= 16384 { continue; }
                let extra: USize = ak_land_hd_count(ak_land_hd_code(&t.layers[j]),4)*4;
                if extra > grid_bytes { return -5; }
                grid_bytes = grid_bytes-extra;
                version = 47;
            }
            if t.cells <= 256 { continue; }
            if version < 45 { version = 45; }
            let mut size: USize = 4*(len(&t.heights)+len(&t.paint));
            for j in 0..len(&t.layers) { size = size+len(&t.layers[j].mask); }
            if size > grid_bytes { return -5; }
            grid_bytes = grid_bytes-size;
        }
        if version >= 32 && !ak_pool_validate(scene) { return -5; }
        if version >= 35 && !ak_break_validate(scene) { return -5; }
        *output = ak_text_copy(utf8_bytes("AKSCENE "));
        ak_text_unsigned(output,cast<U64>(version));
        push(output,U8(10));
        let mut fields: AkSceneFields = zero<AkSceneFields>();
        fields.kind = 1;
        if !ak_scene_emit_record(output, fields, slice(&scene.name, 0, len(&scene.name)), utf8_bytes("")) { return -5; }
        let world: &AkWorld = &scene.world;
        if ak_sim_policy_custom(policy) {
            ak_text_append(output,utf8_bytes("simlod"));
            ak_scene_emit_signed(output,cast<I64>(policy.mode));
            if !ak_scene_emit_real(output,cast<F64>(policy.near_)) || !ak_scene_emit_real(output,cast<F64>(policy.mid)) ||
                !ak_scene_emit_real(output,cast<F64>(policy.far_)) || !ak_scene_emit_real(output,cast<F64>(policy.margin)) { return -5; }
            ak_scene_emit_signed(output,cast<I64>(policy.medium)); ak_scene_emit_signed(output,cast<I64>(policy.distant));
            ak_scene_emit_signed(output,cast<I64>(policy.background)); ak_scene_emit_signed(output,cast<I64>(policy.budget));
            ak_scene_emit_signed(output,cast<I64>(policy.paths)); ak_scene_emit_signed(output,cast<I64>(policy.delay));
            push(output,U8(10));
        }
        if ak_nav_routing_custom(routing) {
            ak_text_append(output,utf8_bytes("navrouting"));
            ak_scene_emit_signed(output,cast<I64>(routing.mode)); ak_scene_emit_signed(output,cast<I64>(routing.group));
            push(output,U8(10));
        }
        if ak_nav_tiling_custom(cfg) {
            ak_text_append(output,utf8_bytes("navtiles"));
            ak_scene_emit_signed(output,cast<I64>(cfg.mode)); ak_scene_emit_signed(output,cast<I64>(cfg.side));
            ak_scene_emit_signed(output,cast<I64>(cfg.radius)); ak_scene_emit_signed(output,cast<I64>(cfg.capacity));
            ak_scene_emit_signed(output,cast<I64>(cfg.builds)); push(output,U8(10));
        }
        if world.navigation.cell != 0.0 {
            let p: AkNavProfile = world.navigation;
            ak_text_append(output,utf8_bytes("navigation"));
            if !ak_nav_valid(p) || !ak_scene_emit_real(output,cast<F64>(p.cell)) || !ak_scene_emit_real(output,cast<F64>(p.radius)) ||
                !ak_scene_emit_real(output,cast<F64>(p.height)) || !ak_scene_emit_real(output,cast<F64>(p.step)) ||
                !ak_scene_emit_real(output,cast<F64>(p.slope)) || !ak_scene_emit_real(output,cast<F64>(p.snap)) { return -5; }
            push(output,U8(10));
        }
        if world.sequence.duration != 0 {
            if !ak_sequence_valid(world.sequence) { return -5; }
            ak_text_append(output,utf8_bytes("timeline"));
            ak_scene_emit_signed(output,cast<I64>(world.sequence.duration));
            ak_scene_emit_signed(output,cast<I64>(world.sequence.flags));
            push(output,U8(10));
        }
        for i in 0..6 {
            let b: AkBus = world.buses[i];
            if !b.active { continue; }
            if !ak_bus_valid(b) { return -5; }
            ak_text_append(output,utf8_bytes("bus"));
            ak_scene_emit_signed(output,cast<I64>(i)); ak_scene_emit_signed(output,cast<I64>(b.flags));
            let values: Array<F32,7> = ak_bus_values(b);
            for j in 0..7 { if !ak_scene_emit_real(output,cast<F64>(values[j])) { return -5; } }
            push(output,U8(10));
        }
        if world.post.enabled || optics {
            if !ak_post_valid(world.post) { return -5; }
            ak_text_append(output,utf8_bytes("post"));
            for i in 0..16 { if !ak_scene_emit_real(output,cast<F64>(world.post.values[i])) { return -5; } }
            push(output,U8(10));
            if optics {
                if world.post.enabled { ak_text_append(output,utf8_bytes("optics 1")); }
                else { ak_text_append(output,utf8_bytes("optics 0")); }
                for i in 0..20 { if !ak_scene_emit_real(output,cast<F64>(world.post.optics[i])) { return -5; } }
                push(output,U8(10));
            }
            if world.post.autofocus { ak_text_append(output,utf8_bytes("autofocus 1\n")); }
            if ak_film_custom(world.post) {
                ak_text_append(output,utf8_bytes("film"));
                for i in 0..16 { if !ak_scene_emit_real(output,cast<F64>(world.post.film[i])) { return -5; } }
                push(output,U8(10));
            }
            if ak_akari_custom(world.post) {
                ak_text_append(output,utf8_bytes("akari"));
                for i in 0..20 { if !ak_scene_emit_real(output,cast<F64>(world.post.akari[i])) { return -5; } }
                push(output,U8(10));
            }
        }
        if world.lut.edge != 0 {
            if !ak_lut_valid(&world.lut) { return -5; }
            ak_text_append(output,utf8_bytes("lut3d"));
            ak_scene_emit_signed(output,cast<I64>(world.lut.edge));
            if !ak_scene_emit_vec3(output,world.lut.low) || !ak_scene_emit_vec3(output,world.lut.high) { return -5; }
            for i in 0..len(&world.lut.colors) {
                if !ak_scene_emit_vec3(output,world.lut.colors[i]) { return -5; }
                if i%16 == 15 { push(output,U8(10)); }
            }
            push(output,U8(10));
        }
        if world.weather.enabled {
            let w: AkWeather = world.weather;
            if !ak_weather_valid(w) { return -5; }
            ak_text_append(output,utf8_bytes("environment"));
            if w.water { ak_scene_emit_signed(output,1); } else { ak_scene_emit_signed(output,0); }
            if !ak_scene_emit_real(output,cast<F64>(w.hour)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.cycle)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.haze)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.clouds)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.wind)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.fog)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.falloff)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.floor_)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.level)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.waves)) { return -5; }
            if !ak_scene_emit_real(output,cast<F64>(w.absorption)) { return -5; }
            if ak_leaf_custom(w) {
                push(output,U8(10)); ak_text_append(output,utf8_bytes("leaflight"));
                for k in 0..4 { if !ak_scene_emit_real(output,cast<F64>(w.leaf[k])) { return -5; } }
            }
            if ak_volume_custom(w) {
                push(output,U8(10)); ak_text_append(output,utf8_bytes("volumetric"));
                if w.volume.enabled { ak_scene_emit_signed(output,1); } else { ak_scene_emit_signed(output,0); }
                for k in 0..14 { if !ak_scene_emit_real(output,cast<F64>(w.volume.values[k])) { return -5; } }
            }
            if w.geo.values[3] != 0.0 {
                push(output,U8(10)); ak_text_append(output,utf8_bytes("geosky"));
                if w.geo.active { ak_scene_emit_signed(output,1); } else { ak_scene_emit_signed(output,0); }
                for k in 0..10 { if !ak_scene_emit_real(output,cast<F64>(w.geo.values[k])) { return -5; } }
            }
            push(output,U8(10));
        }
        let mut count: USize = len(&world.order);
        while count != 0 && world.entities[cast<USize>(world.order[count-1])-1].life.source.index != 0 { count = count-1; }
        for row in 0..count {
            let id: AkEntityId = ak_ecs_id_at(world, row);
            let entity: &AkEntity = &world.entities[cast<USize>(id.index) - 1];
            if (entity.components & U32(1)) != 0 && !ak_scene_save_entity(output, id, entity) { return -5; }
        }
        for row in 0..count {
            let id: AkEntityId = ak_ecs_id_at(world, row);
            let region: AkRegionSource = world.entities[cast<USize>(id.index)-1].region;
            if region.mode != 0 {
                ak_text_append(output,utf8_bytes("region")); ak_scene_emit_id(output,id);
                ak_scene_emit_signed(output,cast<I64>(region.mode));
                ak_scene_emit_signed(output,cast<I64>(region.active));
                ak_scene_emit_signed(output,cast<I64>(region.preload));
                ak_scene_emit_signed(output,cast<I64>(region.retain));
                if !ak_scene_emit_real(output,cast<F64>(region.radius)) || !ak_scene_emit_real(output,cast<F64>(region.margin)) { return -5; }
                ak_scene_emit_signed(output,cast<I64>(region.priority)); push(output,U8(10));
            }
            let modules: U32 = world.entities[cast<USize>(id.index)-1].modules;
            if modules != 0 {
                ak_text_append(output,utf8_bytes("modules")); ak_scene_emit_id(output,id);
                ak_scene_emit_signed(output,cast<I64>(modules)); push(output,U8(10));
            }
            let weapon: AkWeaponProfile = world.entities[cast<USize>(id.index)-1].weapon;
            if weapon.magazine != 0 && !ak_weapon_save(output,id,weapon) { return -5; }
            if weapon.rotor.length != 0.0 && !ak_rotor_save(output,id,weapon.rotor) { return -5; }
            let health: AkHealthProfile = world.entities[cast<USize>(id.index)-1].health;
            if health.maximum != 0.0 && !ak_health_save(output,id,health) { return -5; }
            let pool: AkPoolProfile = world.entities[cast<USize>(id.index)-1].life.profile;
            if pool.capacity != 0 {
                ak_text_append(output,utf8_bytes("pool")); ak_scene_emit_id(output,id);
                ak_scene_emit_signed(output,cast<I64>(pool.capacity)); ak_scene_emit_signed(output,cast<I64>(pool.initial));
                if !ak_scene_emit_real(output,cast<F64>(pool.lifetime)) { return -5; }
                push(output,U8(10));
            }
            if !ak_scene_save_components(output, id, &world.entities[cast<USize>(id.index) - 1],version) { return -5; }
        }
        if version >= 20 {
            for row in 0..count {
                let id: AkEntityId = ak_ecs_id_at(world,row);
                let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
                if e.family.parent.index != 0 {
                    if ak_ecs_row(world,e.family.parent) == 0 || e.family.parent.index == id.index ||
                        e.family.depth != world.entities[cast<USize>(e.family.parent.index)-1].family.depth+1 { return -5; }
                    if e.family.detail == 0 { ak_text_append(output,utf8_bytes("parent")); }
                    else { ak_text_append(output,utf8_bytes("plant")); }
                    ak_scene_emit_id(output,id); ak_scene_emit_id(output,e.family.parent);
                    if e.family.detail != 0 { ak_scene_emit_signed(output,cast<I64>(e.family.detail)); }
                    push(output,U8(10));
                }
                if len(&e.prefab) != 0 {
                    if !ak_tree_path(slice(&e.prefab,0,len(&e.prefab))) { return -5; }
                    ak_text_append(output,utf8_bytes("prefab"));
                    ak_scene_emit_id(output,id); push(output,U8(32)); ak_text_quoted(output,slice(&e.prefab,0,len(&e.prefab)));
                    if version >= 37 {
                        ak_scene_emit_signed(output,cast<I64>(e.prefab_rev & U64(4294967295)));
                        ak_scene_emit_signed(output,cast<I64>(e.prefab_rev >> 32));
                    }
                    push(output,U8(10));
                }
                if e.widget.kind != 0 {
                    if !ak_widget_valid(e.widget) || !ak_widget_utf8(slice(&e.caption,0,len(&e.caption))) ||
                        (e.receiver.index != 0 && ak_ecs_row(world,e.receiver) == 0) { return -5; }
                    ak_text_append(output,utf8_bytes("widget"));
                    ak_scene_emit_id(output,id); ak_scene_emit_id(output,e.receiver);
                    ak_scene_emit_signed(output,cast<I64>(e.widget.kind));
                    let options: Array<U32,13> = ak_widget_options(e.widget);
                    let numbers: Array<F32,25> = ak_widget_numbers(e.widget);
                    for i in 0..len(&options) { ak_scene_emit_signed(output,cast<I64>(options[i])); }
                    for i in 0..len(&numbers) { if !ak_scene_emit_real(output,cast<F64>(numbers[i])) { return -5; } }
                    push(output,U8(32)); ak_text_quoted(output,slice(&e.caption,0,len(&e.caption))); push(output,U8(10));
                }
                if version >= 26 && !ak_scene_save_fx(output,e,id) { return -5; }
                if version >= 25 && !ak_scene_save_ai(output,world,e,id) { return -5; }
                if !ak_media_valid(e,world.sequence) { return -5; }
                if len(&e.clip) != 0 {
                    ak_text_append(output,utf8_bytes("sound")); ak_scene_emit_id(output,id);
                    ak_scene_emit_signed(output,cast<I64>(e.sound.bus));
                    ak_scene_emit_signed(output,cast<I64>(e.sound.flags));
                    ak_scene_emit_signed(output,cast<I64>(e.sound.priority));
                    let values: Array<F32,11> = ak_sound_values(e.sound);
                    for i in 0..11 { if !ak_scene_emit_real(output,cast<F64>(values[i])) { return -5; } }
                    push(output,U8(32)); ak_text_quoted(output,slice(&e.clip,0,len(&e.clip))); push(output,U8(10));
                }
                for i in 0..len(&e.keys) {
                    let k: AkSequenceKey = e.keys[i];
                    ak_text_append(output,utf8_bytes("key")); ak_scene_emit_id(output,id);
                    ak_scene_emit_signed(output,cast<I64>(k.lane)); ak_scene_emit_signed(output,cast<I64>(k.tick));
                    ak_scene_emit_signed(output,cast<I64>(k.curve));
                    if !ak_scene_emit_real(output,k.value) { return -5; }
                    push(output,U8(10));
                }
                if len(&e.behaviours) > 32 { return -5; }
                for j in 0..len(&e.behaviours) {
                    let b: AkBehaviour = e.behaviours[j];
                    if !ak_behaviour_valid(b) || (e.components & U32(1)) == 0 ||
                        ak_behaviour_find(&e.behaviours,b.type_id) != j ||
                        (b.target.index != 0 && ak_ecs_row(world,b.target) == 0) { return -5; }
                    ak_text_append(output,utf8_bytes("behaviour"));
                    ak_scene_emit_id(output,id);
                    push(output,U8(32)); ak_text_append(output,slice(&b.name,0,b.length));
                    if b.enabled { ak_scene_emit_signed(output,1); } else { ak_scene_emit_signed(output,0); }
                    ak_scene_emit_signed(output,cast<I64>(b.channel));
                    ak_scene_emit_id(output,b.target);
                    for k in 0..8 { if !ak_scene_emit_real(output,b.params[k]) { return -5; } }
                    push(output,U8(10));
                }
                let shot: AkShot = e.shot;
                if !shot.enabled { continue; }
                if !ak_shot_valid(shot) || (e.components & U32(4)) == 0 || e.ortho_height != 0.0 ||
                    (shot.target.index != 0 && (ak_ecs_row(world,shot.target) == 0 || shot.target.index == id.index)) { return -5; }
                ak_text_append(output,utf8_bytes("shot"));
                ak_scene_emit_id(output,id);
                if !ak_scene_emit_real(output,cast<F64>(shot.start)) || !ak_scene_emit_real(output,cast<F64>(shot.blend)) { return -5; }
                ak_scene_emit_id(output,shot.target);
                if !ak_scene_emit_vec3(output,shot.offset) || !ak_scene_emit_real(output,cast<F64>(shot.orbit)) { return -5; }
                push(output,U8(10));
            }
        }
        if extended && !ak_scene_save_physics(output,scene) { return -5; }
        if version >= 45 && len(output) > 536870912 { return -5; }
        return 0;
    }

    fn ak_scene_save(scene: &AkScene, path: Slice<U8>) -> I32 {
        let mut output: Buffer<U8> = buffer<U8>(0);
        let status: I32 = ak_scene_encode(scene,&mut output);
        if status != 0 { return status; }
        return os_file_write_atomic(path, slice(&output, 0, len(&output)));
    }
}
