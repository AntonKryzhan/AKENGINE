module ak.scene
import ak.ecs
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
    record AkScene repr(C) { name: Buffer<U8>; world: AkWorld; }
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
        if !cursor.valid || version < 1 || version > 6 { return zero<AkSceneHeader>(); }
        return AkSceneHeader(cast<U32>(version), cursor.next);
    }

    fn ak_scene_read_next(input: Slice<U8>, start: USize, version: U32) -> AkSceneRead {
        let mut result: AkSceneRead = zero<AkSceneRead>();
        let count: USize = len(input);
        if start > count || version < 1 || version > 6 { return result; }
        let mut cursor: AkSceneCursor = AkSceneCursor(start, true);

        ak_scene_skip_space(input, &mut cursor);
        while cursor.next < count {
            let command: AkSceneSpan = ak_scene_word(input, &mut cursor);
            let kind: U32 = ak_scene_kind(input, command, version);
            if kind != 0 {
                result.fields.kind = kind;
                break;
            }
            while cursor.next < count && input[cursor.next] != 10 { cursor.next = cursor.next + 1; }
            ak_scene_skip_space(input, &mut cursor);
        }

        let kind: U32 = result.fields.kind;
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

    fn ak_scene_parse(input: Slice<U8>) -> AkSceneLoad {
        let header: AkSceneHeader = ak_scene_read_header(input);
        if header.version == 0 { return AkSceneLoad(zero<AkScene>(), -2, 0); }
        let mut scene: AkScene = AkScene(ak_text_copy(utf8_bytes("Untitled")), zero<AkWorld>());
        let mut map: AkSceneMap = zero<AkSceneMap>();
        let mut offset: USize = header.next;
        while true {
            let record_: AkSceneRead = ak_scene_read_next(input, offset, header.version);
            if !record_.valid { return AkSceneLoad(zero<AkScene>(), -3, offset); }
            let kind: U32 = record_.fields.kind;
            if kind == 0 { return AkSceneLoad(move scene, 0, offset); }
            if kind == 1 {
                scene.name = ak_scene_decode_text(input, record_.first);
            } else {
                let file_id: AkEntityId = record_.fields.id;
                let mut id: AkEntityId = zero<AkEntityId>();
                if kind == 2 {
                    id = ak_ecs_create(&mut scene.world, ak_scene_decode_text(input, record_.first));
                    if id.index == 0 { return AkSceneLoad(zero<AkScene>(), -4, offset); }
                    ak_scene_map_set(&mut map, file_id, id);
                } else {
                    id = ak_scene_map_get(&map, file_id);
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

    fn ak_scene_save_components(output: &mut Buffer<U8>, id: AkEntityId, entity: &AkEntity) -> Bool {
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
        return true;
    }

    fn ak_scene_save(scene: &AkScene, path: Slice<U8>) -> I32 {
        let mut output: Buffer<U8> = ak_text_copy(utf8_bytes("AKSCENE 6\n"));
        let mut fields: AkSceneFields = zero<AkSceneFields>();
        fields.kind = 1;
        if !ak_scene_emit_record(&mut output, fields, slice(&scene.name, 0, len(&scene.name)), utf8_bytes("")) { return -5; }
        let world: &AkWorld = &scene.world;
        let count: USize = len(&world.order);
        for row in 0..count {
            let id: AkEntityId = ak_ecs_id_at(world, row);
            let entity: &AkEntity = &world.entities[cast<USize>(id.index) - 1];
            if (entity.components & U32(1)) != 0 && !ak_scene_save_entity(&mut output, id, entity) { return -5; }
        }
        for row in 0..count {
            let id: AkEntityId = ak_ecs_id_at(world, row);
            if !ak_scene_save_components(&mut output, id, &world.entities[cast<USize>(id.index) - 1]) { return -5; }
        }
        return os_file_write_atomic(path, slice(&output, 0, len(&output)));
    }
}
