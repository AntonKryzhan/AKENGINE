module ak.treegen
import ak.fbx
import ak.archive
import std.json

native {
    // Derived once per TGE1 resource. Only the raster path sees the extra
    // indices. Collision, the ray BVH and the shadow caster keep source IDs.
    record AkCrownBuild repr(C) {
        nodes: Buffer<AkCrownCluster>; indices: Buffer<U32>; verts: Buffer<AkCrownVertex>;
    }

    fn ak_crown_triangle(out: &mut Buffer<U32>, base: U32, a: U32, b: U32, c: U32) -> Unit {
        push(out,base+a); push(out,base+b); push(out,base+c);
    }

    // Folded leaves have two columns of quads sharing the middle rib.
    // Keep all four outer corners, the atlas rectangle and the tip weights.
    fn ak_crown_folded(mesh: &AkMesh, ids: &Buffer<U32>, node: &mut AkCrownCluster, build: &mut AkCrownBuild) -> Bool {
        let pattern: Array<U32,12> = array<Array<U32,12>>(0,1,4,0,4,3,1,2,5,1,5,4);
        let mut worst: F32 = 0.0;
        for j in 0..(node.count/12) {
            let start: USize = node.first+j*12;
            let base: U32 = ids[start];
            for k in 0..12 { if ids[start+k] != base+pattern[k] { return false; } }
            for edge in 0..2 {
                let left: USize = cast<USize>(base)+edge*3;
                let a: AkMeshVertex = mesh.vertices[left];
                let b: AkMeshVertex = mesh.vertices[left+1];
                let c: AkMeshVertex = mesh.vertices[left+2];
                if abs(a.u+c.u-2.0*b.u) > 0.001 || abs(a.v+c.v-2.0*b.v) > 0.001 { return false; }
                let middle: AkVec3 = ak_geo_scale(ak_geo_add(a.position,c.position),0.5);
                worst = ak_geo_max_scalar(worst,ak_geo_length_squared(ak_geo_subtract(b.position,middle)));
            }
        }
        for j in 0..(node.count/12) {
            let base: U32 = ids[node.first+j*12];
            ak_crown_triangle(&mut build.indices,base,0,2,5);
            ak_crown_triangle(&mut build.indices,base,0,5,3);
        }
        node.error = ak_geo_max_scalar(0.00001,sqrt(worst));
        node.size = node.count/2;
        return true;
    }

    record AkCrownCard repr(C) { base: U32; center: AkVec3; normal: AkVec3; area: F32; }
    fn ak_crown_card(mesh: &AkMesh, base: U32) -> AkCrownCard {
        let i: USize = cast<USize>(base);
        let a: AkVec3 = mesh.vertices[i].position;
        let b: AkVec3 = mesh.vertices[i+1].position;
        let c: AkVec3 = mesh.vertices[i+2].position;
        let d: AkVec3 = mesh.vertices[i+3].position;
        let n: AkVec3 = ak_geo_cross(ak_geo_subtract(b,a),ak_geo_subtract(d,a));
        let m: AkVec3 = ak_geo_cross(ak_geo_subtract(d,a),ak_geo_subtract(c,a));
        let mid: AkVec3 = ak_geo_scale(ak_geo_add(ak_geo_add(a,b),ak_geo_add(c,d)),0.25);
        let normal: AkVec3 = ak_geo_normalize(ak_geo_add(n,m),zero<AkVec3>());
        return AkCrownCard(base,mid,normal,ak_geo_length(n)+ak_geo_length(m));
    }

    fn ak_crown_coord(value: F32) -> USize {
        return cast<USize>(ak_math_clamp(floor(value),0.0,23.0));
    }

    // Pair within a 3-D cell only. Avoid mixing nearly perpendicular cards.
    // The larger card supplies UVs, wind, colour and normals. Its two triangles
    // grow by sqrt(combined area / source area), at most sqrt(2).
    fn ak_crown_merge(mesh: &AkMesh, a: AkCrownCard, b: AkCrownCard, build: &mut AkCrownBuild,
        node: &mut AkCrownCluster) -> U32 {
        let mut source: AkCrownCard = a;
        if b.area > a.area { source = b; }
        let pos: AkVec3 = ak_geo_scale(ak_geo_add(ak_geo_scale(a.center,a.area),ak_geo_scale(b.center,b.area)),1.0/(a.area+b.area));
        let ratio: F32 = sqrt((a.area+b.area)/source.area);
        let index: U32 = cast<U32>(len(&mesh.vertices)+len(&build.verts));
        let mut growth: F32 = 0.0;
        for i in 0..4 {
            let id: USize = cast<USize>(source.base)+i;
            let mut v: AkMeshVertex = mesh.vertices[id];
            let offset: AkVec3 = ak_geo_subtract(v.position,source.center);
            v.position = ak_geo_add(pos,ak_geo_scale(offset,ratio));
            node.bounds = ak_geo_expand(node.bounds,v.position);
            growth = ak_geo_max_scalar(growth,ak_geo_length_squared(offset));
            push(&mut build.verts,AkCrownVertex(v,mesh.canopy.tint[id],mesh.canopy.wind[id]));
        }
        let shift: F32 = ak_geo_length(ak_geo_subtract(a.center,b.center))*source.area/(a.area+b.area);
        node.error = ak_geo_max_scalar(node.error,shift+sqrt(growth)*(ratio-1.0));
        return index;
    }

    fn ak_crown_voxels(mesh: &AkMesh, ids: &Buffer<U32>, node: &mut AkCrownCluster, build: &mut AkCrownBuild) -> Unit {
        let cards: USize = node.count/6;
        let pattern: Array<U32,6> = array<Array<U32,6>>(0,1,3,0,3,2);
        for j in 0..cards {
            let at: USize = node.first+j*6;
            for k in 0..6 { if ids[at+k] != ids[at]+pattern[k] { return; } }
        }
        let low: AkVec3 = mesh.bounds.minimum;
        let size: AkVec3 = ak_geo_size(mesh.bounds);
        let span: F32 = ak_geo_max_scalar(size.y,ak_geo_max_scalar(size.x,size.z));
        if span <= 0.0001 { return; }
        let mut grid: Buffer<U32> = buffer<U32>(13824);
        let mut leaves: Buffer<AkCrownCard> = buffer<AkCrownCard>(cards);
        let mut keep: Buffer<U32> = buffer<U32>(cards);
        let before: USize = len(&build.verts);
        let full: AkAabb = node.bounds;
        for j in 0..cards {
            let a: AkCrownCard = ak_crown_card(mesh,ids[node.first+j*6]);
            leaves[j] = a;
            keep[j] = a.base+1;
            if a.area <= 0.00000001 { continue; }
            let p: AkVec3 = ak_geo_scale(ak_geo_subtract(a.center,low),24.0/span);
            let cell: USize = ak_crown_coord(p.x)+24*ak_crown_coord(p.y)+576*ak_crown_coord(p.z);
            let other: USize = cast<USize>(grid[cell]);
            if other != 0 {
                let b: AkCrownCard = leaves[other-1];
                if abs(ak_geo_dot(a.normal,b.normal)) >= 0.45 && ak_geo_min_scalar(a.area,b.area) >= 0.4*ak_geo_max_scalar(a.area,b.area) {
                    keep[other-1] = ak_crown_merge(mesh,a,b,build,node)+1;
                    keep[j] = 0;
                    grid[cell] = 0;
                    continue;
                }
            }
            grid[cell] = cast<U32>(j+1);
        }
        // A sparse crown gains nothing from another indirect draw.
        if (len(&build.verts)-before)*2 < cards {
            resize(&mut build.verts,before);
            node.bounds = full; node.error = 0.0;
            return;
        }
        for j in 0..cards {
            if keep[j] == 0 { continue; }
            let base: U32 = keep[j]-1;
            ak_crown_triangle(&mut build.indices,base,0,1,3);
            ak_crown_triangle(&mut build.indices,base,0,3,2);
        }
        node.size = len(&build.indices)-node.coarse;
        node.error = ak_geo_max_scalar(0.00001,node.error);
    }

    fn ak_crown_section(mesh: &AkMesh, ids: &Buffer<U32>, part: AkMeshRange, section: USize, level: USize,
        build: &mut AkCrownBuild) -> Unit {
        if part.count < 1152 || len(&build.nodes) >= 256 { return; }
        let kind: U32 = mesh.canopy.tint[cast<USize>(ids[part.first])] >> 30;
        if kind != 1 && kind != 2 { return; }
        let folded: Bool = kind == 1 && level == 0 && part.count%12 == 0;
        let voxels: Bool = kind == 1 && level == len(&mesh.levels) && part.count%6 == 0;
        let mut limit: USize = 24576;
        if level != 0 { limit = 49152; }
        if voxels { limit = 24576; }
        if part.count <= limit && !folded && !voxels { return; }
        if len(&build.nodes)+(part.count+limit-1)/limit > 256 { return; }
        let mut first: USize = part.first;
        let end: USize = first+part.count;
        while first < end {
            let mut count: USize = end-first;
            if count > limit { count = limit; }
            let mut node: AkCrownCluster = AkCrownCluster(section,level,first,count,ak_geo_empty_aabb(),len(&build.indices),0,0.0,0,0,0);
            let mut normal2: F32 = 1.0;
            for j in first..(first+count) {
                let v: AkMeshVertex = mesh.vertices[cast<USize>(ids[j])];
                node.bounds = ak_geo_expand(node.bounds,v.position);
                normal2 = ak_geo_max_scalar(normal2,ak_geo_length_squared(v.normal));
            }
            if len(&build.indices)+count <= 2097152 {
                let mut done: Bool = false;
                if folded && count >= 12 { done = ak_crown_folded(mesh,ids,&mut node,build); }
                if !done && voxels && count >= 1152 && len(&build.verts)+count/3 <= 131072 {
                    ak_crown_voxels(mesh,ids,&mut node,build);
                }
            }
            // Bound both bend and flutter in the same local space as instanceTransform.
            let drift: F32 = mesh.canopy.strength*(0.291*ak_geo_min_scalar(1.0,mesh.canopy.height*0.55)+
                mesh.canopy.flutter*(0.29*sqrt(normal2)+0.11))+0.0001;
            let pad: AkVec3 = AkVec3(drift,drift,drift);
            node.bounds.minimum = ak_geo_subtract(node.bounds.minimum,pad);
            node.bounds.maximum = ak_geo_add(node.bounds.maximum,pad);
            push(&mut build.nodes,node);
            first = first+count;
        }
    }

    // A single species owns the complete hierarchy. Children reference contiguous
    // triangle spans in their parent's original or area-preserving index page.
    // Keep the same LOD error decision for both sets, including mirrored copies.
    fn ak_crown_axis(value: F32, span: F32) -> USize {
        if value < 0.0 {
            if value < -span { return 0; }
            return 1;
        }
        if value < span { return 2; }
        return 3;
    }

    fn ak_crown_parts(count: USize) -> USize {
        if count >= 24576 { return 8; }
        return (count+3071)/3072;
    }

    // Voxelize whole triangle envelopes, never just vertices or card centres.
    // A false positive costs a draw. A missed cell could remove visible leaves.
    fn ak_crown_piece(mesh: &AkMesh, ids: &Buffer<U32>, base: USize, first: USize, count: USize,
        boxes: &mut Buffer<AkAabb>, page: &mut Buffer<U32>, at: USize) -> Unit {
        let mut box: AkAabb = ak_geo_empty_aabb();
        let mut normal2: F32 = 1.0;
        let mut tip: F32 = 0.0;
        let n: USize = len(&mesh.vertices);
        for j in 0..(count/3) {
            let mut tri: AkAabb = ak_geo_empty_aabb();
            for k in 0..3 {
                let id: USize = cast<USize>(ids[base+first+j*3+k]);
                let mut v: AkMeshVertex = zero<AkMeshVertex>();
                let mut wind: U32 = 0;
                if id < n {
                    v = mesh.vertices[id];
                    wind = mesh.canopy.wind[id];
                } else {
                    v = mesh.canopy.splats[id-n].point;
                    wind = mesh.canopy.splats[id-n].wind;
                }
                tri = ak_geo_expand(tri,v.position);
                normal2 = ak_geo_max_scalar(normal2,ak_geo_length_squared(v.normal));
                let weight: F32 = cast<F32>(wind & 255)/255.0;
                let noise: F32 = cast<F32>((wind >> 16) & 255)/255.0;
                let leaf: F32 = cast<F32>(wind >> 24)/255.0;
                tip = ak_geo_max_scalar(tip,weight*weight*leaf*(0.055+0.13*noise));
            }
            (*boxes)[j] = tri;
            box = ak_geo_union(box,tri);
        }
        let center: AkVec3 = ak_geo_center(box);
        let extent: AkVec3 = ak_geo_extents(box);
        let half: AkVec3 = ak_geo_scale(extent,0.5);
        let mut mask: Array<U32,2> = zero<Array<U32,2>>();
        for j in 0..(count/3) {
            let a: AkVec3 = ak_geo_subtract((*boxes)[j].minimum,center);
            let b: AkVec3 = ak_geo_subtract((*boxes)[j].maximum,center);
            let x: USize = ak_crown_axis(a.x,half.x);
            let end: USize = ak_crown_axis(b.x,half.x)+1;
            let row: U32 = ((U32(1) << cast<U32>(end-x))-1) << cast<U32>(x);
            for z in ak_crown_axis(a.z,half.z)..(ak_crown_axis(b.z,half.z)+1) {
                for y in ak_crown_axis(a.y,half.y)..(ak_crown_axis(b.y,half.y)+1) {
                    let shift: U32 = cast<U32>((z%2)*16+y*4);
                    mask[z/2] = mask[z/2] | (row << shift);
                }
            }
            if mask[0] == U32(0xffffffff) && mask[1] == U32(0xffffffff) { break; }
        }
        // instanceTransform bends the horizontal plane and flutters in all
        // axes. The envelope covers every wind phase and local FP rounding.
        let height: F32 = ak_geo_max_scalar(mesh.canopy.height,0.001);
        let f: F32 = ak_math_clamp(box.maximum.y/height,0.0,1.0);
        let bend: F32 = mesh.canopy.strength*ak_geo_min_scalar(1.0,height*0.55)*0.291*f*f;
        let pad: F32 = 0.0001+0.000003*(ak_geo_length(center)+ak_geo_length(extent))+
            mesh.canopy.strength*mesh.canopy.flutter*tip*1.165*(1.34*sqrt(normal2)+0.48);
        (*page)[at] = bits(center.x); (*page)[at+1] = bits(center.y); (*page)[at+2] = bits(center.z);
        (*page)[at+3] = bits(pad+bend);
        (*page)[at+4] = bits(extent.x); (*page)[at+5] = bits(extent.y); (*page)[at+6] = bits(extent.z);
        (*page)[at+7] = bits(pad);
        (*page)[at+8] = mask[0]; (*page)[at+9] = mask[1];
        (*page)[at+10] = cast<U32>(first); (*page)[at+11] = cast<U32>(count);
    }

    fn ak_crown_page(mesh: &AkMesh, ids: &Buffer<U32>, base: USize, count: USize, pieces: USize,
        boxes: &mut Buffer<AkAabb>, page: &mut Buffer<U32>, at: USize) -> Unit {
        let mut first: USize = 0;
        for j in 0..pieces {
            let end: USize = ((j+1)*(count/3)/pieces)*3;
            ak_crown_piece(mesh,ids,base,first,end-first,boxes,page,at+j*12);
            first = end;
        }
    }

    fn ak_crown_assemblies(mesh: &AkMesh) -> Buffer<U32> {
        let nodes: &Buffer<AkCrownCluster> = &mesh.canopy.crown;
        let mut size: USize = 0;
        for i in 0..len(nodes) { size = size+(*nodes)[i].pieces+(*nodes)[i].proxies; }
        let mut page: Buffer<U32> = buffer<U32>(size*12);
        if size == 0 { return move page; }
        // The largest node has 49152 indices in eight children.
        let mut boxes: Buffer<AkAabb> = buffer<AkAabb>(2048);
        for i in 0..len(nodes) {
            let node: AkCrownCluster = (*nodes)[i];
            let at: USize = node.assembly*12;
            if node.level == 0 {
                ak_crown_page(mesh,&mesh.indices,node.first,node.count,node.pieces,&mut boxes,&mut page,at);
            } else {
                ak_crown_page(mesh,&mesh.levels[node.level-1].indices,node.first,node.count,node.pieces,&mut boxes,&mut page,at);
            }
            if node.proxies != 0 {
                ak_crown_page(mesh,&mesh.canopy.reduced,node.coarse,node.size,node.proxies,&mut boxes,&mut page,at+node.pieces*12);
            }
        }
        return move page;
    }

    fn ak_crown_layout(mesh: &mut AkMesh) -> USize {
        let mut b: AkCrownBuild = zero<AkCrownBuild>();
        for s in 0..len(&mesh.ranges) {
            ak_crown_section(&*mesh,&mesh.indices,mesh.ranges[s],s,0,&mut b);
            for j in 0..len(&mesh.levels) {
                let lod: &AkMeshLod = &mesh.levels[j];
                ak_crown_section(&*mesh,&lod.indices,lod.ranges[s],s,j+1,&mut b);
            }
        }
        // Keep the parent bounds conservative without changing the radius
        // used for LOD, physics, ray geometry or shadow selection.
        let mut pad: F32 = 0.21;
        let mut pieces: USize = 0;
        for j in 0..len(&b.nodes) {
            b.nodes[j].assembly = pieces;
            b.nodes[j].pieces = ak_crown_parts(b.nodes[j].count);
            b.nodes[j].proxies = ak_crown_parts(b.nodes[j].size);
            pieces = pieces+b.nodes[j].pieces+b.nodes[j].proxies;
            let a: AkVec3 = ak_geo_subtract(mesh.bounds.minimum,b.nodes[j].bounds.minimum);
            let z: AkVec3 = ak_geo_subtract(b.nodes[j].bounds.maximum,mesh.bounds.maximum);
            pad = ak_geo_max_scalar(pad,ak_geo_max_scalar(a.x,z.x));
            pad = ak_geo_max_scalar(pad,ak_geo_max_scalar(a.y,z.y));
            pad = ak_geo_max_scalar(pad,ak_geo_max_scalar(a.z,z.z));
        }
        mesh.canopy.padding = pad;
        mesh.canopy.crown = move b.nodes;
        mesh.canopy.reduced = move b.indices;
        mesh.canopy.splats = move b.verts;
        return pieces;
    }

    fn ak_crown_build(mesh: &mut AkMesh) -> Unit {
        ak_crown_layout(mesh);
        mesh.canopy.assemblies = ak_crown_assemblies(&*mesh);
    }

    // TGE1 planes are little endian and can start at any byte after the JSON header.
    fn ak_tree_float(data_: Slice<U8>, at: USize) -> F32 { return from_bits<F32>(ak_image_le32(data_,at)); }
    fn ak_tree_vec(data_: Slice<U8>, at: USize) -> AkVec3 {
        // All three vector planes are followed by at least one more word.
        if len(data_)-at >= 16 {
            let bytes: Simd<U8,16> = simd_load(&data_,at);
            let xyz: Simd<F32,4> = simd_bitcast(bytes);
            return AkVec3(simd_extract_lane(xyz,0),simd_extract_lane(xyz,1),simd_extract_lane(xyz,2));
        }
        return AkVec3(ak_tree_float(data_,at),ak_tree_float(data_,at+4),ak_tree_float(data_,at+8));
    }
    fn ak_tree_bound(p: AkVec3) -> Bool {
        return ak_geo_vec_finite(p) && abs(p.x) <= 100000.0 && abs(p.y) <= 100000.0 && abs(p.z) <= 100000.0;
    }
    fn ak_tree_channel(x: F32) -> U32 {
        return bits(F32(8388608.0)+floor(ak_math_clamp(x,0.0,4.0)*255.75+0.5)) & U32(1023);
    }
    fn ak_tree_color(x: F32) -> U32 {
        return bits(F32(8388608.0)+floor(ak_math_clamp(x,0.0,4.0)*63.75+0.5)) & U32(255);
    }
    // In TGE1 a material name identifies the section, independently of leaf colour.
    fn ak_tree_class(name: Slice<U8>) -> U32 {
        if ak_text_equal(name,utf8_bytes("leaf")) || ak_text_equal(name,utf8_bytes("needle")) ||
            ak_text_equal(name,utf8_bytes("leaves")) || ak_text_equal(name,utf8_bytes("grass")) { return U32(0x40000000); }
        if ak_text_equal(name,utf8_bytes("bark")) || ak_text_equal(name,utf8_bytes("wood")) { return U32(0x80000000); }
        return 0;
    }

    fn ak_tree_factor(doc: &JsonDocument, id: USize, fallback: F32, limit: F32) -> F32 {
        let x: F32 = ak_gl_number(doc,id,fallback);
        if !is_finite(x) { return fallback; }
        return ak_math_clamp(x,0.0,limit);
    }

    fn ak_tree_back(doc: &JsonDocument, project: USize) -> U32 {
        let text: Slice<U8> = json_text(doc,ak_gl_get(doc,project,"underside"));
        if len(text) != 7 || text[0] != 35 { return 0; }
        let mix_: F32 = ak_tree_factor(doc,ak_gl_get(doc,project,"undersideMix"),0.0,1.0);
        let mut packed: U32 = ak_texture_byte(mix_) << 24;
        for c in 0..3 {
            let hi: U32 = ak_gl_hex(text[1+c*2]);
            let lo: U32 = ak_gl_hex(text[2+c*2]);
            if hi > 15 || lo > 15 { return 0; }
            packed = packed | ((hi*16+lo) << cast<U32>(8*c));
        }
        return packed;
    }

    fn ak_tree_settings(doc: &JsonDocument, canopy: &mut AkCanopy) -> Bool {
        let w: USize = ak_gl_get(doc,doc.root,"wind");
        canopy.ground_cover = ak_gl_uint(doc,doc.root,"akMeadow",0) == 1;
        let project: USize = ak_gl_get(doc,doc.root,"akProject");
        canopy.transmission = ak_tree_factor(doc,ak_gl_get(doc,project,"transmission"),1.0,2.0);
        canopy.underside = ak_tree_back(doc,project);
        canopy.height = ak_gl_number(doc,ak_gl_get(doc,doc.root,"height"),0.0);
        canopy.strength = ak_gl_number(doc,ak_gl_get(doc,w,"strength"),0.78);
        canopy.direction = ak_gl_number(doc,ak_gl_get(doc,w,"direction"),0.0);
        canopy.speed = ak_gl_number(doc,ak_gl_get(doc,w,"speed"),1.0);
        canopy.flutter = ak_gl_number(doc,ak_gl_get(doc,w,"flutter"),1.0);
        canopy.hz = ak_gl_number(doc,ak_gl_get(doc,w,"flutterHz"),0.0);
        if !ak_tree_bound(AkVec3(canopy.height,canopy.direction,canopy.speed)) || canopy.height <= 0.0 ||
            !ak_tree_bound(AkVec3(canopy.strength,canopy.flutter,canopy.hz)) || canopy.strength < 0.0 ||
            canopy.hz < 0.0 || canopy.speed < 0.0 || canopy.flutter < 0.0 { return false; }
        let rigid: JsonNode = json_node(doc,ak_gl_get(doc,w,"rigid"));
        if rigid.kind == 2 && rigid.offset == 1 { canopy.strength = 0.0; canopy.flutter = 0.0; }
        let caps: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,doc.root,"capsules"));
        if len(&caps) > 8192 { return false; }
        for i in 0..len(&caps) {
            let mut xyz: Array<F32,16> = zero<Array<F32,16>>();
            if !ak_gl_vector(doc,ak_gl_get(doc,caps[i],"start"),3,&mut xyz) { return false; }
            let a: AkVec3 = AkVec3(xyz[0],xyz[1],xyz[2]);
            if !ak_gl_vector(doc,ak_gl_get(doc,caps[i],"end"),3,&mut xyz) { return false; }
            let b: AkVec3 = AkVec3(xyz[0],xyz[1],xyz[2]);
            let r: F32 = ak_gl_number(doc,ak_gl_get(doc,caps[i],"radius"),0.0);
            if !ak_tree_bound(a) || !ak_tree_bound(b) || !is_finite(r) || r <= 0.0 || r > 10000.0 { return false; }
            push(&mut canopy.capsules,AkPlantCapsule(a,b,r,ak_gl_eq(doc,ak_gl_get(doc,caps[i],"part"),"trunk")));
        }
        return true;
    }

    // Only derived planes are persisted. Dimensions, index ranges, material
    // bindings, LOD layout and all mesh validation still come from TGE1.
    fn ak_tree_take(a: &mut AkArchive, dst: &mut Buffer<U32>, first: USize, n: USize) -> Bool {
        if a.at > len(&a.bytes) || n > (len(&a.bytes)-a.at)/4 { return false; }
        resize(dst,first+n);
        for b in 0..(n/16) {
            let bytes: Simd<U8,64> = simd_load(&a.bytes,a.at+b*64);
            let words: Simd<U32,16> = simd_bitcast(bytes);
            simd_store(dst,first+b*16,words);
        }
        for i in (n-n%16)..n { (*dst)[first+i] = read_le<U32>(&a.bytes,a.at+i*4); }
        a.at = a.at+n*4;
        return true;
    }

    fn ak_tree_put(a: &mut AkArchive, src: &Buffer<U32>, first: USize) -> Unit {
        let n: USize = len(src)-first;
        if a.bad || a.at > 16777216 || n > (16777216-a.at)/4 { a.bad = true; return; }
        ak_geometry_put(a,src,first);
    }

    fn ak_geometry_put(a: &mut AkArchive, src: &Buffer<U32>, first: USize) -> Unit {
        let n: USize = len(src)-first;
        if !ak_archive_room(a,n*4) { return; }
        for b in 0..(n/16) {
            let words: Simd<U32,16> = simd_load(src,first+b*16);
            let bytes: Simd<U8,64> = simd_bitcast(words);
            simd_store(&mut a.bytes,a.at+b*64,bytes);
        }
        for i in (n-n%16)..n { write_le<U32>(&mut a.bytes,a.at+i*4,(*src)[first+i]); }
        a.at = a.at+n*4;
    }

    fn ak_tree_mips(a: &mut AkArchive, t: &mut AkTexture, w: USize, h: USize) -> Bool {
        let mut x: USize = w;
        let mut y: USize = h;
        let mut total: USize = 0;
        while true {
            push(&mut t.levels,AkTextureLevel(total,x,y));
            total = total+x*y;
            if x == 1 && y == 1 { break; }
            x = ak_texture_down_size(x);
            y = ak_texture_down_size(y);
        }
        if !ak_tree_take(a,&mut t.pixels,w*h,total-w*h) { return false; }
        t.stamp = ak_texture_stamp(&*t);
        return true;
    }

    fn ak_tree_maps(doc: &JsonDocument, materials: &Buffer<USize>, data_: Slice<U8>, out: &mut AkGlModel, cache: &mut AkArchive) -> Bool {
        let linear: Array<F32,256> = ak_texture_linear();
        for j in 0..len(materials) {
            let id: USize = materials[j];
            let name: Slice<U8> = json_text(doc,ak_gl_get(doc,id,"name"));
            if len(name) == 0 { return false; }
            for k in 0..j {
                if ak_text_equal(name,json_text(doc,ak_gl_get(doc,materials[k],"name"))) { return false; }
            }
            let kind: U32 = ak_tree_class(name);
            let maps: Buffer<USize> = ak_gl_array(doc,ak_gl_get(doc,id,"maps"));
            if len(&maps) != 3 { return false; }
            let base: USize = len(&out.materials.images)+1;
            let mut mat: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            mat.texture.index = base;
            mat.maps.images[0] = base+1; mat.maps.images[1] = base+2;
            mat.surface.roughness = 1.0;
            mat.surface.opacity = ak_gl_number(doc,ak_gl_get(doc,id,"opacity"),1.0);
            if !ak_gl_unit(mat.surface.opacity) { return false; }
            for m in 0..3 {
                let w: USize = ak_gl_uint(doc,maps[m],"width",0);
                let h: USize = ak_gl_uint(doc,maps[m],"height",0);
                if w == 0 || h == 0 || w > 8192 || h > 8192 || w*h > (len(data_)-out.offset)/4 ||
                    w*h > (268435456-out.materials.bytes)/4 { return false; }
                let mut pixels: Buffer<U32> = buffer<U32>(w*h);
                // Keep authored occlusion and roughness on foliage. Load bytes
                // before the bitcast because the JSON prefix is unaligned.
                let mut keep: U32 = 4294967295;
                let mut fill: U32 = 0;
                if m == 1 { fill = U32(0xff000000); }
                if m == 2 {
                    keep = 65535; fill = U32(0xff000000);
                    if kind == 0 { keep = 65280; fill = U32(0xff0000ff); }
                }
                let mask: Simd<U32,16> = simd_splat(keep);
                let flag: Simd<U32,16> = simd_splat(fill);
                let blocks: USize = (w*h)/16;
                for b in 0..blocks {
                    let bytes: Simd<U8,64> = simd_load(&data_,out.offset+b*64);
                    let rgba: Simd<U32,16> = simd_bitcast(bytes);
                    simd_store(&mut pixels,b*16,(rgba & mask) | flag);
                }
                for i in (blocks*16)..(w*h) {
                    pixels[i] = (ak_image_le32(data_,out.offset+i*4) & keep) | fill;
                }
                out.offset = out.offset+w*h*4;
                let mut image: AkTexture = zero<AkTexture>();
                if cache.reading {
                    image.pixels = move pixels;
                    image.raw = m != 0;
                    if !ak_tree_mips(cache,&mut image,w,h) { return false; }
                } else {
                    image = ak_texture_build_semantic(AkImage(w,h,move pixels,true),&linear,m != 0,m == 1);
                    if m == 0 && kind == U32(0x40000000) { ak_texture_leaf_coverage(&mut image); }
                }
                out.materials.bytes = out.materials.bytes+len(&image.pixels)*4+len(&image.levels)*size_of<AkTextureLevel>();
                if out.materials.bytes > 268435456 || len(&image.levels) == 0 { return false; }
                push(&mut out.materials.images,move image);
            }
            push(&mut out.materials.entries,mat);
        }
        return true;
    }

    fn ak_tree_part(doc: &JsonDocument, id: USize, data_: Slice<U8>, out: &mut AkGlModel, level: &mut AkMeshLod, mat: USize) -> Bool {
        let mut kind: U32 = 0;
        if !out.mesh.canopy.ground_cover { kind = ak_tree_class(json_text(doc,ak_gl_get(doc,id,"name"))); }
        let n: USize = ak_gl_uint(doc,id,"n",0);
        let count: USize = ak_gl_uint(doc,id,"i",0);
        let base: USize = len(&out.mesh.vertices);
        let at: USize = out.offset;
        if n == 0 || count == 0 || count%3 != 0 || n > 4194304-base || count > 12582912 ||
            48*n+4*count > len(data_)-at { return false; }
        resize(&mut out.mesh.vertices,base+n);
        resize(&mut out.mesh.canopy.tint,base+n);
        resize(&mut out.mesh.canopy.wind,base+n);
        for i in 0..n {
            let p: AkVec3 = ak_tree_vec(data_,at+i*12);
            let normal: AkVec3 = ak_tree_vec(data_,at+n*12+i*12);
            let color: AkVec3 = ak_tree_vec(data_,at+n*24+i*12);
            let u: F32 = ak_tree_float(data_,at+n*36+i*8);
            let v: F32 = ak_tree_float(data_,at+n*36+i*8+4);
            if !ak_tree_bound(p) || !ak_tree_bound(normal) || !ak_tree_bound(color) || !ak_tree_bound(AkVec3(u,v,0.0)) { return false; }
            out.mesh.vertices[base+i] = AkMeshVertex(p,normal,u,1.0-v);
            // Pack once on import. Unclassified TGE1 and meadow tiles keep the RGB10 format.
            if kind == 0 {
                out.mesh.canopy.tint[base+i] = ak_tree_channel(color.x) | (ak_tree_channel(color.y)<<10) | (ak_tree_channel(color.z)<<20);
            } else {
                out.mesh.canopy.tint[base+i] = kind | U32(0x3f000000) | ak_tree_color(color.x) |
                    (ak_tree_color(color.y)<<8) | (ak_tree_color(color.z)<<16);
            }
            out.mesh.canopy.wind[base+i] = ak_image_le32(data_,at+n*44+i*4);
            out.mesh.bounds = ak_geo_expand(out.mesh.bounds,p);
        }
        let first: USize = len(&level.indices);
        resize(&mut level.indices,first+count);
        let limit: Simd<U32,16> = simd_splat(cast<U32>(n));
        let offset: Simd<U32,16> = simd_splat(cast<U32>(base));
        for b in 0..(count/16) {
            let bytes: Simd<U8,64> = simd_load(&data_,at+n*48+b*64);
            let indices: Simd<U32,16> = simd_bitcast(bytes);
            if mask_any(indices >= limit) { return false; }
            simd_store(&mut level.indices,first+b*16,indices+offset);
        }
        for i in (count-count%16)..count {
            let index: U32 = ak_image_le32(data_,at+n*48+i*4);
            if cast<USize>(index) >= n { return false; }
            level.indices[first+i] = cast<U32>(base)+index;
        }
        level.ranges[mat] = AkMeshRange(first,count,mat);
        out.offset = at+n*48+count*4;
        return true;
    }

    // These tags and quantized root offsets follow meadowTransform. Keep the
    // original ranges intact, including equal-depth order and shared indices.
    fn ak_meadow_kind(wind: U32) -> U32 {
        let tag: U32 = wind >> 24;
        if tag <= 5 { return 3; }
        if tag <= 20 { return 4; }
        if tag >= 222 { return 5; }
        return 6;
    }

    fn ak_meadow_runs(mesh: &AkMesh, indices: &Buffer<U32>, level: USize, out: &mut Buffer<AkMeadowCluster>) -> Bool {
        if len(indices) == 0 || len(indices)%3 != 0 { return false; }
        let mut run: AkMeadowCluster = zero<AkMeadowCluster>();
        for i in 0..(len(indices)/3) {
            let first: USize = i*3;
            let mut kind: U32 = 0;
            let mut roots: AkAabb = ak_geo_empty_aabb();
            let mut reach: F32 = 0.0;
            for j in 0..3 {
                let v: USize = cast<USize>(indices[first+j]);
                let w: U32 = mesh.canopy.wind[v];
                if j == 0 { kind = ak_meadow_kind(w); }
                else if kind != ak_meadow_kind(w) { return false; }
                let x: F32 = (cast<F32>(w & 255)-128.0)*0.007;
                let z: F32 = (cast<F32>((w >> 8) & 255)-128.0)*0.007;
                let p: AkVec3 = mesh.vertices[v].position;
                roots = ak_geo_expand(roots,AkVec3(p.x-x,p.y,p.z-z));
                reach = ak_geo_max_scalar(reach,x*x+z*z);
            }
            let joined: AkAabb = ak_geo_union(run.roots,roots);
            let span: AkVec3 = ak_geo_size(joined);
            // Dense blades come from local Studio tiles. Broad strips and
            // dispersed reeds instead share a single range per material run.
            if run.kind != kind || (kind <= 4 && (span.x > 2.5 || span.z > 2.5 || run.count >= 18432)) {
                if run.count != 0 { push(out,run); }
                if len(out) >= 128 { return false; }
                run = AkMeadowCluster(first,3,level,kind,roots,reach);
            } else {
                run.count = run.count+3;
                run.roots = joined;
                run.reach = ak_geo_max_scalar(run.reach,reach);
            }
        }
        push(out,run);
        return true;
    }

    fn ak_meadow_clusters(mesh: &mut AkMesh) -> Unit {
        if len(&mesh.ranges) != 1 || len(&mesh.indices) < 768 { return; }
        let mut runs: Buffer<AkMeadowCluster> = buffer<AkMeadowCluster>(0);
        if !ak_meadow_runs(&*mesh,&mesh.indices,0,&mut runs) { return; }
        for i in 0..len(&mesh.levels) {
            if !ak_meadow_runs(&*mesh,&mesh.levels[i].indices,i+1,&mut runs) { return; }
        }
        for i in 0..len(&runs) { runs[i].reach = sqrt(runs[i].reach); }
        mesh.canopy.meadow = move runs;
    }

    fn ak_tree_restore(mesh: &mut AkMesh, a: &mut AkArchive) -> Bool {
        let n: USize = len(&mesh.canopy.tint);
        let mut exposed: Buffer<U32> = buffer<U32>(0);
        if !ak_tree_take(a,&mut exposed,0,n) { return false; }
        for i in 0..n {
            let original: U32 = mesh.canopy.tint[i];
            if (original >> 30) == 0 {
                if original != exposed[i] { return false; }
            } else if ((original ^ exposed[i]) & U32(0xc0ffffff)) != 0 { return false; }
        }
        mesh.canopy.tint = move exposed;
        let total: USize = ak_crown_layout(mesh);
        if !ak_tree_take(a,&mut mesh.canopy.assemblies,0,total*12) { return false; }
        // These last two words feed indirect draw ranges. Recheck every
        // piece against its current parent page before publishing the mesh.
        let page: &Buffer<U32> = &mesh.canopy.assemblies;
        let mut at: USize = 0;
        for i in 0..len(&mesh.canopy.crown) {
            let node: AkCrownCluster = mesh.canopy.crown[i];
            for k in 0..2 {
                let mut count: USize = node.count;
                if k == 1 { count = node.size; }
                let pieces: USize = ak_crown_parts(count);
                let mut first: USize = 0;
                for j in 0..pieces {
                    let end: USize = ((j+1)*(count/3)/pieces)*3;
                    if (*page)[at+10] != cast<U32>(first) || (*page)[at+11] != cast<U32>(end-first) { return false; }
                    for c in 0..8 {
                        let v: F32 = from_bits<F32>((*page)[at+c]);
                        if !is_finite(v) || (c >= 3 && v < 0.0) { return false; }
                    }
                    first = end;
                    at = at+12;
                }
            }
        }
        return true;
    }

    fn ak_treegen_load(data_: Slice<U8>) -> AkGlModel {
        let mut empty: AkArchive = zero<AkArchive>();
        return ak_treegen_import(data_,0,&mut empty);
    }

    // Keep one atomic slot per logical asset. The entire TGE1 stream,
    // including recipe and materials, invalidates the versioned payload.
    // The worker only reads files. Publication is owned by the consumer
    // after the resource passes validation and its generation is accepted.
    record AkImportWrite repr(C) { path: Buffer<U8>; bytes: Buffer<U8>; tree: Bool; }
    fn ak_import_commit(pending: &AkImportWrite) -> Unit {
        if len(&pending.bytes) == 0 { return; }
        if pending.tree {
            if os_make_directories(utf8_bytes(".akcache/treegen")) != 0 { return; }
        } else if os_make_directories(utf8_bytes(".akcache/models")) != 0 { return; }
        os_file_write_atomic(slice(&pending.path,0,len(&pending.path)),slice(&pending.bytes,0,len(&pending.bytes)));
    }

    fn ak_treegen_cached(path: Slice<U8>, data_: Slice<U8>) -> AkGlModel {
        let mut pending: AkImportWrite = zero<AkImportWrite>();
        let out: AkGlModel = ak_treegen_stage(path,data_,&mut pending);
        if out.status == 0 { ak_import_commit(&pending); }
        return move out;
    }

    fn ak_treegen_stage(path: Slice<U8>, data_: Slice<U8>, pending: &mut AkImportWrite) -> AkGlModel {
        if len(data_) < 65536 || len(data_) > 268435456 || len(path) == 0 { return ak_treegen_load(data_); }
        let key: U64 = ak_asset_hash(data_,U64(0x5645473300000001));
        let mut name: Buffer<U8> = ak_text_copy(utf8_bytes(".akcache/treegen/"));
        ak_text_unsigned(&mut name,ak_archive_hash(path));
        ak_text_append(&mut name,utf8_bytes(".aktc"));
        let mut saved: OsRead = os_file_read(slice(&name,0,len(&name)),16777216);
        if saved.status == 0 && ak_archive_check(&saved.bytes,"AKTGE001",key) {
            let mut reader: AkArchive = AkArchive(move saved.bytes,32,false,true);
            let hit: AkGlModel = ak_treegen_import(data_,key,&mut reader);
            if hit.status == 0 && reader.at == len(&reader.bytes) { return move hit; }
        }
        let mut cache: AkArchive = ak_archive_new("AKTGE001",key);
        let out: AkGlModel = ak_treegen_import(data_,key,&mut cache);
        if out.status != 0 { return move out; }
        for i in 0..len(&out.materials.images) {
            let image: &AkTexture = &out.materials.images[i];
            ak_tree_put(&mut cache,&image.pixels,image.levels[0].width*image.levels[0].height);
        }
        if !out.mesh.canopy.ground_cover {
            ak_tree_put(&mut cache,&out.mesh.canopy.tint,0);
            ak_tree_put(&mut cache,&out.mesh.canopy.assemblies,0);
        }
        if cache.at > 32 && ak_archive_end(&mut cache) {
            *pending = AkImportWrite(move name,move cache.bytes,true);
        }
        return move out;
    }

    fn ak_treegen_import(data_: Slice<U8>, key: U64, cache: &mut AkArchive) -> AkGlModel {
        let mut out: AkGlModel = zero<AkGlModel>();
        out.status = -48;
        if len(data_) < 10 || len(data_) > 268435456 || ak_image_le32(data_,0) != U32(0x31454754) { return move out; }
        let size: USize = cast<USize>(ak_image_le32(data_,4));
        if size < 2 || size > 16777216 || size > len(data_)-8 { return move out; }
        let doc: JsonDocument = json_parse(slice(&data_,8,size),JsonLimits(size,262144,96));
        if doc.error.code != 0 || json_node(&doc,ak_gl_get(&doc,doc.root,"recipe")).kind != 6 ||
            !ak_tree_settings(&doc,&mut out.mesh.canopy) { out.offset = 8+doc.error.offset; return move out; }
        let materials: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,doc.root,"materials"));
        let levels: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,doc.root,"levels"));
        out.offset = 8+size;
        if len(&materials) == 0 || len(&materials) > 16 || len(&levels) == 0 || len(&levels) > 8 ||
            !ak_tree_maps(&doc,&materials,data_,&mut out,cache) { return move out; }
        out.mesh.bounds = ak_geo_empty_aabb();
        for l in 0..len(&levels) {
            let below: F32 = ak_gl_number(&doc,ak_gl_get(&doc,levels[l],"below"),1.0);
            if !ak_gl_unit(below) || (l > 0 && below > out.mesh.canopy.below[l-1]) { return move out; }
            out.mesh.canopy.below[l] = below;
            let parts: Buffer<USize> = ak_gl_array(&doc,ak_gl_get(&doc,levels[l],"parts"));
            if len(&parts) == 0 || len(&parts) > len(&materials) { return move out; }
            let mut level: AkMeshLod = zero<AkMeshLod>();
            resize(&mut level.ranges,len(&materials));
            let mut next: USize = 0;
            for j in 0..len(&parts) {
                let name: Slice<U8> = json_text(&doc,ak_gl_get(&doc,parts[j],"name"));
                while next < len(&materials) && !ak_text_equal(name,json_text(&doc,ak_gl_get(&doc,materials[next],"name"))) { next = next+1; }
                if next == len(&materials) || !ak_tree_part(&doc,parts[j],data_,&mut out,&mut level,next) { return move out; }
                next = next+1;
            }
            if l == 0 {
                if len(&parts) != len(&materials) { return move out; }
                out.mesh.indices = move level.indices;
                out.mesh.ranges = move level.ranges;
            } else {
                level.error = out.mesh.canopy.height*(1.0-below)*0.01;
                push(&mut out.mesh.levels,move level);
            }
        }
        if out.offset != len(data_) || !ak_mesh_validate(&out.mesh,len(&materials)) { return move out; }
        if out.mesh.canopy.ground_cover {
            // Culling and Morton batches see the unbent mesh. Its roots
            // are displaced vertically by the landscape in the vertex stage.
            let pad: F32 = ak_gl_number(&doc,ak_gl_get(&doc,doc.root,"terrainMargin"),0.0);
            if !is_finite(pad) || pad < 0.0 || pad > 1000.0 { return move out; }
            out.mesh.bounds.minimum.y = out.mesh.bounds.minimum.y-pad;
            out.mesh.bounds.maximum.y = out.mesh.bounds.maximum.y+pad;
            ak_meadow_clusters(&mut out.mesh);
        }
        if !out.mesh.canopy.ground_cover {
            if cache.reading {
                if !ak_tree_restore(&mut out.mesh,cache) { return move out; }
            } else {
                ak_tree_exposure(&mut out.mesh);
                ak_crown_build(&mut out.mesh);
            }
        }
        if key == 0 { out.mesh.canopy.key = ak_asset_hash(data_,U64(0x5645473300000001)) | U64(1); }
        else { out.mesh.canopy.key = key | U64(1); }
        out.status = 0;
        return move out;
    }

    // Exact integers below 32768 occupy the low mantissa at 2^23.
    // Avoid three long-double checked conversions per lookup.
    fn ak_tree_cell(x: F32, y: F32, z: F32) -> USize {
        return cast<USize>(bits(F32(8388608.0)+(x+z*32.0+y*1024.0)) & U32(32767));
    }

    // Only LOD0 contributes area. Coarse cards and branch billboards can
    // receive this field without changing the transmittance when LOD switches.
    fn ak_tree_leaf_area(field_: &mut Buffer<F32>, p: AkVec3, area: F32) -> Unit {
        let idx: USize = ak_tree_cell(floor(p.x+0.5),floor(p.y+0.5),floor(p.z+0.5));
        field_[idx] = field_[idx]+area;
    }

    // Two 32x32 slices per direction. The border admits open sky. Each
    // diagonal crosses sqrt(2) times the optical length of the vertical ray.
    fn ak_tree_sweep(field_: &mut Buffer<F32>) -> Unit {
        let mut rays: Buffer<F32> = buffer<F32>(10240);
        for i in 0..10240 { rays[i] = 1.0; }
        for row in 0..30 {
            let above: USize = (row%2)*5120;
            let below: USize = 5120-above;
            for z in 1..31 {
                for x in 1..31 {
                    let cell: USize = z*32+x;
                    let at: USize = cell+(30-row)*1024;
                    let src: USize = above+cell;
                    let dst: USize = below+cell;
                    let top: F32 = rays[src];
                    let east: F32 = rays[src+1024+1];
                    let west: F32 = rays[src+2048-1];
                    let north: F32 = rays[src+3072+32];
                    let south: F32 = rays[src+4096-32];
                    // Average projected area of cutout leaf surfaces. Sample
                    // the cell midpoint before propagating through its remainder.
                    let tau: F32 = ak_geo_min_scalar(6.0,field_[at]*0.018);
                    let mut v: F32 = 1.0;
                    let mut d: F32 = 1.0;
                    if tau > 0.0 { v = exp(-tau); d = exp(-1.41421356*tau); }
                    field_[at] = top*(0.32*v)+(east+west+north+south)*(0.17*d);
                    rays[dst] = top*v*v;
                    rays[dst+1024] = east*d*d;
                    rays[dst+2048] = west*d*d;
                    rays[dst+3072] = north*d*d;
                    rays[dst+4096] = south*d*d;
                }
            }
        }
    }

    fn ak_tree_sky_sample(field_: &Buffer<F32>, p: AkVec3) -> U8 {
        let x: F32 = floor(p.x);
        let y: F32 = floor(p.y);
        let z: F32 = floor(p.z);
        let a: USize = ak_tree_cell(x,y,z);
        let b: USize = a+1024;
        let u: F32 = p.x-x;
        let v: F32 = p.z-z;
        let low: F32 = ak_math_lerp(ak_math_lerp(field_[a],field_[a+1],u),ak_math_lerp(field_[a+32],field_[a+33],u),v);
        let high: F32 = ak_math_lerp(ak_math_lerp(field_[b],field_[b+1],u),ak_math_lerp(field_[b+32],field_[b+33],u),v);
        let value: F32 = ak_math_saturate(ak_math_lerp(low,high,p.y-y));
        return cast<U8>(bits(F32(8388608.0)+floor(value*255.0+0.5)) & U32(255));
    }

    fn ak_tree_exposure(mesh: &mut AkMesh) -> Unit {
        if mesh.canopy.ground_cover || len(&mesh.vertices) != len(&mesh.canopy.tint) || len(&mesh.indices) < 3 { return; }
        let e: AkVec3 = ak_geo_subtract(mesh.bounds.maximum,mesh.bounds.minimum);
        let span: F32 = ak_geo_max_scalar(e.x,ak_geo_max_scalar(e.y,e.z));
        if !ak_geo_vec_finite(e) || span <= 0.00001 || e.x < 0.0 || e.y < 0.0 || e.z < 0.0 { return; }
        // Mesh bounds include all levels. The 1.5-cell border leaves room
        // for nearest-centre splats, neighbouring rays and trilinear reads.
        let scale: F32 = 28.0/span;
        let origin: AkVec3 = mesh.bounds.minimum;
        let bias: AkVec3 = ak_geo_subtract(AkVec3(15.5,15.5,15.5),ak_geo_scale(e,0.5*scale));
        let mut field_: Buffer<F32> = buffer<F32>(32768);
        let mut found: Bool = false;
        // Import has checked the input positions, indices and section bounds.
        for j in 0..(len(&mesh.indices)/3) {
            let i: USize = cast<USize>(mesh.indices[j*3]);
            if (mesh.canopy.tint[i] & U32(0x40000000)) == 0 { continue; }
            let a: AkVec3 = mesh.vertices[i].position;
            let ab: AkVec3 = ak_geo_subtract(mesh.vertices[cast<USize>(mesh.indices[j*3+1])].position,a);
            let ac: AkVec3 = ak_geo_subtract(mesh.vertices[cast<USize>(mesh.indices[j*3+2])].position,a);
            let area: F32 = ak_geo_length(ak_geo_cross(ab,ac))*(0.5*scale*scale);
            if area <= 0.0 { continue; }
            found = true;
            let p: AkVec3 = ak_geo_add(bias,ak_geo_scale(ak_geo_subtract(a,origin),scale));
            let q: AkVec3 = ak_geo_scale(ak_geo_add(ab,ac),scale/3.0);
            if area < 0.5 { ak_tree_leaf_area(&mut field_,ak_geo_add(p,q),area); }
            else {
                // Large leaf sprays use three interior quadrature samples.
                let s: AkVec3 = ak_geo_add(p,ak_geo_scale(q,0.5));
                ak_tree_leaf_area(&mut field_,s,area/3.0);
                ak_tree_leaf_area(&mut field_,ak_geo_add(s,ak_geo_scale(ab,scale*0.5)),area/3.0);
                ak_tree_leaf_area(&mut field_,ak_geo_add(s,ak_geo_scale(ac,scale*0.5)),area/3.0);
            }
        }
        if !found { return; }
        ak_tree_sweep(&mut field_);
        for i in 0..len(&mesh.vertices) {
            let p: AkVec3 = ak_geo_add(bias,ak_geo_scale(ak_geo_subtract(mesh.vertices[i].position,origin),scale));
            let tint: U32 = mesh.canopy.tint[i];
            if (tint >> 30) != 0 {
                let sky: U32 = cast<U32>(ak_tree_sky_sample(&field_,p)) >> 2;
                mesh.canopy.tint[i] = (tint & U32(0xc0ffffff)) | (sky << 24);
            }
        }
    }
}
