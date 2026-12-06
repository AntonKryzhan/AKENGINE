module ak.obj
import ak.mesh
import ak.import_text

native {
    record AkObjName repr(C) { text: Buffer<U8>; }
    record AkObjModel repr(C) { mesh: AkMesh; libraries: Buffer<AkObjName>; names: Buffer<AkObjName>; offset: USize; valid: Bool; }
    record AkObjCorner repr(C) { position: U32; uv: U32; normal: U32; }
    record AkObjUv repr(C) { u: F32; v: F32; }
    record AkObjVector repr(C) { x: F64; y: F64; z: F64; }
    record AkObjPoint repr(C) { x: F64; y: F64; }
    record AkObjMapSlot repr(C) { a: U64; b: U64; value: USize; }
    record AkObjMap repr(C) { slots: Buffer<AkObjMapSlot>; used: USize; }
    record AkObjParser repr(C) {
        positions: Buffer<AkVec3>; uv: Buffer<AkObjUv>; normals: Buffer<AkVec3>;
        sums: Buffer<AkObjVector>; vertex_normals: Buffer<USize>;
        normal_keys: AkObjMap; vertex_keys: AkObjMap;
        corners: Buffer<AkObjCorner>; projected: Buffer<AkObjPoint>; ring: Buffer<USize>; vertices: Buffer<U32>;
        smoothing: U32; face: U64; material: USize;
    }

    fn ak_obj_map_slot(slots: &Buffer<AkObjMapSlot>, a: U64, b: U64) -> USize {
        let mask: USize = len(slots) - 1;
        let key: U64 = a ^ wrapping_mul(b,U64(11400714819323198485));
        let hash: U64 = wrapping_mul(key ^ (key >> 31),U64(18397679294719823053));
        let mut i: USize = cast<USize>(hash ^ (hash >> 27)) & mask;
        while slots[i].value != 0 && (slots[i].a != a || slots[i].b != b) { i = (i + 1) & mask; }
        return i;
    }

    fn ak_obj_map_prepare(map_: &mut AkObjMap) -> Unit {
        let count: USize = len(&map_.slots);
        if count == 0 { resize(&mut map_.slots,32); }
        else if map_.used >= count/2 {
            let mut next: Buffer<AkObjMapSlot> = buffer<AkObjMapSlot>(count*2);
            for i in 0..count {
                let item: AkObjMapSlot = map_.slots[i];
                if item.value != 0 {
                    let at: USize = ak_obj_map_slot(&next,item.a,item.b);
                    next[at] = item;
                }
            }
            map_.slots = move next;
        }
    }

    fn ak_obj_normalize(value: AkObjVector) -> AkVec3 {
        let length: F64 = sqrt(value.x*value.x + value.y*value.y + value.z*value.z);
        if length == 0.0 || !is_finite(length) { return zero<AkVec3>(); }
        return AkVec3(cast<F32>(value.x/length),cast<F32>(value.y/length),cast<F32>(value.z/length));
    }

    fn ak_obj_relative(a: AkVec3, b: AkVec3) -> AkObjVector {
        return AkObjVector(cast<F64>(a.x)-cast<F64>(b.x),cast<F64>(a.y)-cast<F64>(b.y),cast<F64>(a.z)-cast<F64>(b.z));
    }

    fn ak_obj_normal_index(parser: &mut AkObjParser, position: U32, weight: AkObjVector) -> USize {
        let key: U64 = cast<U64>(position);
        let mut group: U64 = cast<U64>(parser.smoothing);
        if group == 0 { group = U64(9223372036854775808) | parser.face; }
        ak_obj_map_prepare(&mut parser.normal_keys);
        let at: USize = ak_obj_map_slot(&parser.normal_keys.slots,key,group);
        let mut index: USize = parser.normal_keys.slots[at].value;
        if index == 0 {
            push(&mut parser.sums,weight);
            index = len(&parser.sums);
            parser.normal_keys.slots[at] = AkObjMapSlot(key,group,index);
            parser.normal_keys.used = parser.normal_keys.used + 1;
        } else {
            let old: AkObjVector = parser.sums[index - 1];
            parser.sums[index - 1] = AkObjVector(old.x+weight.x,old.y+weight.y,old.z+weight.z);
        }
        return index;
    }

    fn ak_obj_vertex(parser: &mut AkObjParser, mesh: &mut AkMesh, corner: AkObjCorner, weight: AkObjVector) -> U32 {
        let key: U64 = (cast<U64>(corner.position) << 32) | cast<U64>(corner.uv);
        let mut normal: U64 = cast<U64>(corner.normal);
        let mut generated: USize = 0;
        if normal == 0 {
            generated = ak_obj_normal_index(parser,corner.position,weight);
            normal = U64(9223372036854775808) | cast<U64>(generated);
        }
        ak_obj_map_prepare(&mut parser.vertex_keys);
        let slot: USize = ak_obj_map_slot(&parser.vertex_keys.slots,key,normal);
        let existing: USize = parser.vertex_keys.slots[slot].value;
        if existing != 0 { return cast<U32>(existing - 1); }
        let index: USize = len(&mesh.vertices);
        let mut n: AkVec3 = ak_obj_normalize(weight);
        let mut uv: AkObjUv = zero<AkObjUv>();
        if corner.normal != 0 { n = parser.normals[cast<USize>(corner.normal) - 1]; }
        if corner.uv != 0 { uv = parser.uv[cast<USize>(corner.uv) - 1]; }
        ak_mesh_vertex(mesh,parser.positions[cast<USize>(corner.position) - 1],n,uv.u,uv.v);
        push(&mut parser.vertex_normals,generated);
        parser.vertex_keys.slots[slot] = AkObjMapSlot(key,normal,index + 1);
        parser.vertex_keys.used = parser.vertex_keys.used + 1;
        return cast<U32>(index);
    }

    fn ak_obj_index(text: Slice<U8>, count: USize) -> U32 {
        if len(text) == 0 { return 0; }
        let reverse: Bool = text[0] == 45;
        let mut begin: USize = 0;
        if reverse || text[0] == 43 { begin = 1; }
        let parsed: AkTextNumber = ak_text_number(slice(&text,begin,len(text) - begin),10);
        if !parsed.valid || parsed.value == 0 || parsed.value > cast<U64>(count) { return 0; }
        if reverse { return cast<U32>(cast<U64>(count) - parsed.value + 1); }
        return cast<U32>(parsed.value);
    }

    fn ak_obj_corner(parser: &AkObjParser, text: Slice<U8>) -> AkObjCorner {
        let mut first: USize = 0;
        while first < len(text) && text[first] != 47 { first = first + 1; }
        let position: U32 = ak_obj_index(slice(&text,0,first),len(&parser.positions));
        if position == 0 { return zero<AkObjCorner>(); }
        if first == len(text) { return AkObjCorner(position,0,0); }
        let mut second: USize = first + 1;
        while second < len(text) && text[second] != 47 { second = second + 1; }
        let mut uv: U32 = 0;
        if second > first + 1 {
            uv = ak_obj_index(slice(&text,first + 1,second - first - 1),len(&parser.uv));
            if uv == 0 { return zero<AkObjCorner>(); }
        }
        if second == len(text) {
            if uv == 0 { return zero<AkObjCorner>(); }
            return AkObjCorner(position,uv,0);
        }
        let normal: U32 = ak_obj_index(slice(&text,second + 1,len(text) - second - 1),len(&parser.normals));
        if normal == 0 { return zero<AkObjCorner>(); }
        return AkObjCorner(position,uv,normal);
    }

    fn ak_obj_area(a: AkObjPoint, b: AkObjPoint, c: AkObjPoint) -> F64 {
        return (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x);
    }

    fn ak_obj_inside(a: AkObjPoint, b: AkObjPoint, c: AkObjPoint, p: AkObjPoint, sign_: F64) -> Bool {
        return ak_obj_area(a,b,p)*sign_ >= 0.0 && ak_obj_area(b,c,p)*sign_ >= 0.0 && ak_obj_area(c,a,p)*sign_ >= 0.0;
    }

    fn ak_obj_ear(parser: &AkObjParser, index: USize, sign_: F64) -> Bool {
        let count: USize = len(&parser.ring);
        let head: USize = (index + count - 1)%count;
        let tail: USize = (index + 1)%count;
        let a: AkObjPoint = parser.projected[parser.ring[head]];
        let b: AkObjPoint = parser.projected[parser.ring[index]];
        let c: AkObjPoint = parser.projected[parser.ring[tail]];
        if ak_obj_area(a,b,c)*sign_ <= 0.0 { return false; }
        for i in 0..count {
            if i != head && i != index && i != tail && ak_obj_inside(a,b,c,parser.projected[parser.ring[i]],sign_) { return false; }
        }
        return true;
    }

    fn ak_obj_triangulate(parser: &mut AkObjParser, mesh: &mut AkMesh, sign_: F64) -> Bool {
        let count: USize = len(&parser.corners);
        let mut convex: Bool = true;
        for i in 0..count {
            if ak_obj_area(parser.projected[i],parser.projected[(i+1)%count],parser.projected[(i+2)%count])*sign_ <= 0.0 {
                convex = false;
                break;
            }
        }
        if convex {
            for i in 1..count - 1 { ak_mesh_triangle(mesh,parser.vertices[0],parser.vertices[i],parser.vertices[i+1]); }
            return true;
        }
        // Ear clipping retains the winding of the source polygon.
        resize(&mut parser.ring,count);
        for i in 0..count { parser.ring[i] = i; }
        while len(&parser.ring) > 3 {
            let size: USize = len(&parser.ring);
            let mut at: USize = 0;
            while at < size && !ak_obj_ear(&*parser,at,sign_) { at = at + 1; }
            if at == size { return false; }
            ak_mesh_triangle(mesh,parser.vertices[parser.ring[(at+size-1)%size]],parser.vertices[parser.ring[at]],
                parser.vertices[parser.ring[(at+1)%size]]);
            for i in at..size - 1 { parser.ring[i] = parser.ring[i+1]; }
            resize(&mut parser.ring,size-1);
        }
        if ak_obj_area(parser.projected[parser.ring[0]],parser.projected[parser.ring[1]],
            parser.projected[parser.ring[2]])*sign_ <= 0.0 { return false; }
        ak_mesh_triangle(mesh,parser.vertices[parser.ring[0]],parser.vertices[parser.ring[1]],parser.vertices[parser.ring[2]]);
        return true;
    }

    fn ak_obj_polygon(parser: &mut AkObjParser, mesh: &mut AkMesh) -> Bool {
        let count: USize = len(&parser.corners);
        if count < 3 || count > 8192 { return false; }
        let origin: AkVec3 = parser.positions[cast<USize>(parser.corners[0].position) - 1];
        let mut area: AkObjVector = zero<AkObjVector>();
        let mut a: AkObjVector = ak_obj_relative(parser.positions[cast<USize>(parser.corners[1].position) - 1],origin);
        for i in 2..count {
            let b: AkObjVector = ak_obj_relative(parser.positions[cast<USize>(parser.corners[i].position) - 1],origin);
            area.x = area.x + a.y*b.z - a.z*b.y;
            area.y = area.y + a.z*b.x - a.x*b.z;
            area.z = area.z + a.x*b.y - a.y*b.x;
            a = b;
        }
        if area.x == 0.0 && area.y == 0.0 && area.z == 0.0 { return false; }
        let mut axis: USize = 2;
        let mut winding: F64 = area.z;
        if abs(area.x) >= abs(area.y) && abs(area.x) >= abs(area.z) { axis = 0; winding = area.x; }
        else if abs(area.y) >= abs(area.z) { axis = 1; winding = area.y; }
        let mut sign_: F64 = 1.0;
        if winding < 0.0 { sign_ = -1.0; }
        resize(&mut parser.projected,count);
        resize(&mut parser.vertices,count);
        parser.face = parser.face + 1;
        for i in 0..count {
            let c: AkObjCorner = parser.corners[i];
            let p: AkObjVector = ak_obj_relative(parser.positions[cast<USize>(c.position) - 1],origin);
            let mut projected: AkObjPoint = AkObjPoint(p.x,p.y);
            if axis == 0 { projected = AkObjPoint(p.y,p.z); }
            else if axis == 1 { projected = AkObjPoint(p.z,p.x); }
            parser.projected[i] = projected;
            let index: U32 = ak_obj_vertex(parser,mesh,c,area);
            parser.vertices[i] = index;
        }
        let first: USize = len(&mesh.indices);
        if !ak_obj_triangulate(parser,mesh,sign_) { return false; }
        let added: USize = len(&mesh.indices) - first;
        let range_count: USize = len(&mesh.ranges);
        if range_count != 0 && mesh.ranges[range_count - 1].material == parser.material {
            mesh.ranges[range_count - 1].count = mesh.ranges[range_count - 1].count + added;
        } else { push(&mut mesh.ranges,AkMeshRange(first,added,parser.material)); }
        return true;
    }

    fn ak_obj_name(names: &mut Buffer<AkObjName>, text: Slice<U8>) -> USize {
        for i in 0..len(names) {
            if ak_text_equal(slice(&names[i].text,0,len(&names[i].text)),text) { return i + 1; }
        }
        push(names,AkObjName(ak_text_copy(text)));
        return len(names);
    }

    fn ak_obj_libraries(model: &mut AkObjModel, text: Slice<U8>, cursor: &mut AkImportCursor) -> Bool {
        let mut start: USize = cursor.at;
        while start < len(text) && ak_import_space(text[start]) { start = start + 1; }
        if start == len(text) { return false; }
        let mut left: USize = start;
        let mut quote: Bool = false;
        for i in start..len(text) + 1 {
            if i < len(text) && text[i] == 34 { quote = !quote; }
            if i != len(text) && (quote || !ak_import_space(text[i])) { continue; }
            let mut end: USize = i;
            let mut at: USize = left;
            if end > at + 1 && text[at] == 34 && text[end-1] == 34 { at = at + 1; end = end - 1; }
            let is_mtl: Bool = end >= at + 4 && text[end-4] == 46 &&
                (text[end-3] == 109 || text[end-3] == 77) && (text[end-2] == 116 || text[end-2] == 84) &&
                (text[end-1] == 108 || text[end-1] == 76);
            if !is_mtl && i != len(text) { continue; }
            if end > at { ak_obj_name(&mut model.libraries,slice(&text,at,end-at)); }
            left = i + 1;
            while left < len(text) && ak_import_space(text[left]) { left = left + 1; }
        }
        return !quote && len(&model.libraries) != 0;
    }

    fn ak_obj_parse_line(parser: &mut AkObjParser, model: &mut AkObjModel, line: Slice<U8>) -> Bool {
        let mut cursor: AkImportCursor = AkImportCursor(0,true);
        let word: AkImportSpan = ak_import_word(line,&mut cursor);
        let kind: Slice<U8> = slice(&line,word.at,word.count);
        if ak_text_equal(kind,utf8_bytes("v")) || ak_text_equal(kind,utf8_bytes("vn")) {
            let xt: AkImportSpan = ak_import_word(line,&mut cursor);
            let x: F64 = ak_import_real(line,xt,&mut cursor);
            let yt: AkImportSpan = ak_import_word(line,&mut cursor);
            let y: F64 = ak_import_real(line,yt,&mut cursor);
            let zt: AkImportSpan = ak_import_word(line,&mut cursor);
            let z: F64 = ak_import_real(line,zt,&mut cursor);
            if !cursor.valid { return false; }
            if ak_text_equal(kind,utf8_bytes("vn")) {
                let n: AkVec3 = ak_obj_normalize(AkObjVector(x,y,z));
                if ak_geo_length_squared(n) == 0.0 { return false; }
                push(&mut parser.normals,n);
            } else {
                let mut w: F64 = 1.0;
                let wt: AkImportSpan = ak_import_word(line,&mut cursor);
                if wt.count != 0 {
                    let second: AkImportSpan = ak_import_word(line,&mut cursor);
                    if second.count == 0 { w = ak_import_real(line,wt,&mut cursor); }
                }
                if !cursor.valid || w == 0.0 { return false; }
                let maximum: F64 = cast<F64>(from_bits<F32>(U32(2139095039)));
                let p: AkObjVector = AkObjVector(x/w,y/w,z/w);
                if abs(p.x) > maximum || abs(p.y) > maximum || abs(p.z) > maximum { return false; }
                push(&mut parser.positions,AkVec3(cast<F32>(p.x),cast<F32>(p.y),cast<F32>(p.z)));
            }
        } else if ak_text_equal(kind,utf8_bytes("vt")) {
            let u: F32 = ak_import_float(line,&mut cursor);
            let second: AkImportSpan = ak_import_word(line,&mut cursor);
            let mut v: F32 = 0.0;
            if second.count != 0 { cursor.at = second.at; v = ak_import_float(line,&mut cursor); }
            if !cursor.valid { return false; }
            push(&mut parser.uv,AkObjUv(u,v));
        } else if ak_text_equal(kind,utf8_bytes("f")) {
            resize(&mut parser.corners,0);
            while true {
                let item: AkImportSpan = ak_import_word(line,&mut cursor);
                if item.count == 0 { break; }
                let c: AkObjCorner = ak_obj_corner(&*parser,slice(&line,item.at,item.count));
                if c.position == 0 || len(&parser.corners) == 8192 { return false; }
                push(&mut parser.corners,c);
            }
            return ak_obj_polygon(parser,&mut model.mesh);
        } else if ak_text_equal(kind,utf8_bytes("s")) {
            let item: AkImportSpan = ak_import_word(line,&mut cursor);
            let value: Slice<U8> = slice(&line,item.at,item.count);
            if ak_text_equal(value,utf8_bytes("off")) { parser.smoothing = 0; }
            else if ak_text_equal(value,utf8_bytes("on")) { parser.smoothing = 1; }
            else {
                let group: AkTextNumber = ak_text_number(value,10);
                if !group.valid || group.value > U64(4294967295) { return false; }
                parser.smoothing = cast<U32>(group.value);
            }
        } else if ak_text_equal(kind,utf8_bytes("usemtl")) {
            let name: AkImportSpan = ak_import_rest(line,&mut cursor);
            if name.count == 0 { return false; }
            if ak_text_equal(slice(&line,name.at,name.count),utf8_bytes("off")) { parser.material = 0; }
            else { parser.material = ak_obj_name(&mut model.names,slice(&line,name.at,name.count)); }
        } else if ak_text_equal(kind,utf8_bytes("mtllib")) {
            return ak_obj_libraries(model,line,&mut cursor);
        }
        return true;
    }

    fn ak_obj_parse(input: Slice<U8>) -> AkObjModel {
        let mut parser: AkObjParser = zero<AkObjParser>();
        let mut model: AkObjModel = zero<AkObjModel>();
        model.mesh.bounds = ak_geo_empty_aabb();
        let mut line: Buffer<U8> = buffer<U8>(0);
        let mut at: USize = 0;
        while at < len(input) {
            model.offset = at;
            at = ak_import_line(input,&mut line,at);
            if !ak_obj_parse_line(&mut parser,&mut model,slice(&line,0,len(&line))) { return move model; }
        }
        for i in 0..len(&parser.vertex_normals) {
            let index: USize = parser.vertex_normals[i];
            if index != 0 {
                let normal: AkVec3 = ak_obj_normalize(parser.sums[index - 1]);
                if ak_geo_length_squared(normal) != 0.0 { model.mesh.vertices[i].normal = normal; }
            }
        }
        model.valid = len(&model.mesh.indices) != 0 && ak_geo_valid_aabb(model.mesh.bounds);
        return move model;
    }
}
