module ak.landsizeprobe
import ak.editor.land_size
import ak.editor.text_input
import std.native_os

native {
    fn size_extremes() -> Bool {
        let mut src: AkEntity = zero<AkEntity>();
        src.terrain = ak_terrain_generate(256,16384.0,0.0,17);
        resize(&mut src.terrain.paint,66049);
        for i in 0..66049 {
            src.terrain.heights[i] = cast<F32>(i%257)-128.0;
            src.terrain.paint[i] = 0x000055aa;
        }
        src.terrain.heights[0] = -2000.0;
        let mut dst: AkEntity = zero<AkEntity>();
        dst.terrain = ak_terrain_copy(&src.terrain);
        if !ak_size_tile(&src,&mut dst,1.0,4,2.0,false) || len(&dst.terrain.heights) != 25 ||
            dst.terrain.heights[0] != -4000.0 || dst.terrain.heights[24] != 256.0 { return false; }
        for i in 1..25 {
            if dst.terrain.heights[i] != cast<F32>(i%5)*128.0-256.0 || dst.terrain.paint[i] != 0x000055aa { return false; }
        }
        src.terrain.streaming = true;
        src.transform.value.scale = AkVec3(1.0,2.0,1.0);
        dst.terrain = ak_terrain_copy(&src.terrain);
        return ak_size_tile(&src,&mut dst,4.0,17,3.0,true) && dst.transform.value.scale.y == 6.0 &&
            dst.terrain.heights[0] == -2000.0 && dst.terrain.streaming;
    }

    fn size_check_pair(a: &AkEntity, b: &AkEntity, n: USize) -> Bool {
        if ak_land_edge(a,b) != 2 || a.terrain.cells != n || a.terrain.span != 64.0 ||
            len(&a.terrain.layers) != 12 || len(&a.terrain.nodes) != 1 ||
            a.terrain.layers[11].repeats != 12 || a.terrain.layers[11].pixels[16383] != 1200 ||
            abs(a.bounds.local.maximum.x-32.0) > 0.001 { return false; }
        for j in 0..n+1 {
            let k: USize = j*(n+1);
            if a.terrain.heights[k+n] != b.terrain.heights[k] || a.terrain.paint[k+n] != b.terrain.paint[k] ||
                a.terrain.layers[11].mask[k+n] != b.terrain.layers[11].mask[k] { return false; }
        }
        for j in 0..len(&a.terrain.paint) {
            let p: U32 = a.terrain.paint[j];
            if (p&255)+((p>>8)&255)+((p>>16)&255) != 255 { return false; }
        }
        return true;
    }

    fn size_tiles() -> Bool {
        let mut doc: AkDocument = zero<AkDocument>();
        if !ak_edit_new(&mut doc,false) || !ak_land_create(&mut doc,ak_world_make(0.0,0.0,0.0,1024.0),512.0,8,0.0,41) ||
            !ak_land_resize(&mut doc,512.0,512,1.0) { return false; }
        let id: AkEntityId = doc.live.selected;
        let slot: USize = cast<USize>(id.index)-1;
        let mut s: AkLandStudio = zero<AkLandStudio>();
        s.owner = id; s.revision = doc.live.revision; s.changed = true;
        s.stroke = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        if !ak_terrain_brush(&mut s.stroke,1,0.0,0.0,6.0,11.0) || !ak_land_finish_stroke(&mut doc,&s) { return false; }
        let at: USize = 256*513+256;
        let i: USize = (doc.head+doc.cursor-1)%len(&doc.history);
        let mesh: USize = doc.library.bindings[slot].mesh;
        let peak: F32 = s.stroke.heights[at];
        if peak <= 0.0 || doc.post_slots[i] != 6 || len(&doc.asset_slots[i].sculpt.data) > 169 ||
            len(&doc.library.meshes[mesh].patches) != 4 || doc.library.meshes[mesh].bounds.maximum.y < peak { return false; }
        for row in 0..3 {
            for col in 0..3 {
                let k: USize = at+row*513+col-514;
                if doc.live.scene.world.entities[slot].terrain.heights[k] <= 0.0 { return false; }
            }
        }
        return ak_edit_history(&mut doc,false) && doc.live.scene.world.entities[slot].terrain.heights[at] == 0.0 &&
            ak_edit_history(&mut doc,true) && doc.live.scene.world.entities[slot].terrain.heights[at] == peak;
    }

    fn size_pixels(a: &AkTexture, b: &AkTexture) -> Bool {
        if len(&a.pixels) != len(&b.pixels) || len(&a.levels) != len(&b.levels) { return false; }
        for i in 0..len(&a.pixels) { if a.pixels[i] != b.pixels[i] { return false; } }
        return true;
    }

    // Compare incremental PBR updates to a fresh bake across four tiles or a clipped outer edge.
    fn size_paint(n: USize) -> Bool {
        let mut lib: AkMeshLibrary = ak_mesh_library();
        let mut e: AkEntity = zero<AkEntity>();
        e.terrain.cells = n;
        e.terrain.span = cast<F32>(n);
        resize(&mut e.terrain.heights,(n+1)*(n+1));
        let slots: Array<USize,4> = array<Array<USize,4>>(0,2,5,11);
        for j in 0..4 {
            let mut part: AkLandLayer = AkLandLayer(slots[j],buffer<U32>(16384),j+10,buffer<U8>(0),buffer<U32>(49152));
            if j >= 2 { resize(&mut part.mask,len(&e.terrain.heights)); }
            for k in 0..16384 {
                part.pixels[k] = cast<U32>((j+1)*100+k);
                part.pbr[k] = U32(0xff8080)+cast<U32>(j*32);
                part.pbr[k+16384] = U32(0x40ff)+cast<U32>(j*8192);
                part.pbr[k+32768] = cast<U32>(j*50);
            }
            push(&mut e.terrain.layers,move part);
        }
        let image: USize = ak_mesh_land_texture(&mut lib,&e.terrain,e.surface.color);
        if image == 0 || image >= len(&lib.soil_details) { return false; }
        let detail: USize = lib.soil_details[image].image;
        let before: AkTerrain = ak_land_weights(&e.terrain);
        let x: F32 = 256.0-0.5*e.terrain.span;
        if !ak_terrain_stamp(&mut e.terrain,4,x,x,9.0,1.0,0.35,1.0,2,false) ||
            !ak_terrain_stamp(&mut e.terrain,4,x+2.0,x,6.0,1.0,0.5,0.6,5,false) ||
            !ak_terrain_stamp(&mut e.terrain,4,x,x+2.0,7.0,1.0,0.5,0.4,11,false) ||
            !ak_edit_paint_patch(&mut lib,&e,&before,image,detail,true) { return false; }
        let reference: AkGroundImages = ak_mesh_land_images(&e.terrain,e.surface.color,&lib.linear);
        return size_pixels(&lib.textures[image],&reference.tex) && size_pixels(&lib.textures[image+1],&reference.n) &&
            size_pixels(&lib.textures[image+2],&reference.mr) && size_pixels(&lib.textures[image+3],&reference.em) &&
            size_pixels(&lib.textures[detail],&reference.detail);
    }

    fn main() -> I32 {
        if os_arg_count() != 0 {
            let arg: Buffer<U8> = os_arg(0);
            if os_arg_count() != 1 || !ak_text_equal(slice(&arg,0,len(&arg)),utf8_bytes("--paint")) { return 14; }
            if !size_paint(257) { return 15; }
            if !size_paint(4095) { return 16; }
            os_console(utf8_bytes("Tiled paint patches match a full bake including PBR, mips and high masks\n"),false);
            return 0;
        }
        if !size_tiles() { return 13; }
        if !size_extremes() { return 1; }
        let mut doc: AkDocument = zero<AkDocument>();
        let base: AkWorldPosition = ak_world_make(2045.0,5.0,-9800.0,1024.0);
        if !ak_edit_new(&mut doc,false) || !ak_land_create(&mut doc,base,32.0,8,0.0,41) { return 2; }
        let root: AkEntityId = doc.live.selected;
        let a: USize = cast<USize>(root.index)-1;
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        {
            let e: &mut AkEntity = &mut next.scene.world.entities[a];
            let mut tx: AkEulerTransform = e.transform.value;
            tx.scale = AkVec3(2.0,1.25,0.75);
            tx.rotation = AkVec3(0.0,33.0,0.0);
            ak_ecs_set_transform(e,tx);
            let t: &mut AkTerrain = &mut e.terrain;
            resize(&mut t.paint,81);
            push(&mut t.nodes,AkLandNode(1,0,0,3.8,6.0,12,16));
            for j in 0..81 {
                t.heights[j] = cast<F32>(j%9)*0.25-1.0;
                t.paint[j] = 0x00ff0000;
                if j%2 == 0 { t.paint[j] = 0x000055aa; }
            }
            t.heights[10] = 6.0;
            for ch in 0..12 {
                let mut part: AkLandLayer = AkLandLayer(ch,buffer<U32>(16384),ch+1,buffer<U8>(0),buffer<U32>(0));
                for j in 0..16384 { part.pixels[j] = cast<U32>(ch+1)*100; }
                if ch >= 4 {
                    resize(&mut part.mask,81);
                    for j in 0..81 { part.mask[j] = cast<U8>(ch+j); }
                }
                push(&mut t.layers,move part);
            }
        }
        if !ak_edit_apply(&mut doc,move next,true,false) || !ak_land_neighbor(&mut doc,2) { return 3; }
        let b: USize = cast<USize>(doc.live.selected.index)-1;
        if !ak_land_scatter(&mut doc,AkPlantBand(true,4,123,90.0,-20.0,20.0,1.0,1.0)) { return 4; }
        let plant: USize = b+1;
        let prior: AkWorldPosition = ak_ecs_position(&doc.live.scene.world.entities[plant]);
        doc.live.selected = root;
        let revision: U64 = doc.live.revision;
        if ak_land_resize(&mut doc,0.0,8,1.0) || ak_land_resize(&mut doc,64.0,4096,1.0) ||
            ak_land_resize(&mut doc,64.0,8,0.0) || !ak_land_resize(&mut doc,32.0,8,1.0) || doc.live.revision != revision { return 5; }
        if !ak_land_resize(&mut doc,64.0,16,2.0) { return 6; }
        {
            let w: &AkWorld = &doc.live.scene.world;
            if !size_check_pair(&w.entities[a],&w.entities[b],16) || w.entities[a].terrain.heights[36] != 12.0 ||
                w.entities[a].terrain.heights[18] != -1.75 || w.entities[a].terrain.layers[11].mask[36] != 21 { return 7; }
            let original: AkVec3 = ak_world_relative(prior,base,1024.0);
            let current: AkVec3 = ak_world_relative(ak_ecs_position(&w.entities[plant]),base,1024.0);
            if abs(current.x-original.x*2.0) > 0.001 || abs(current.y-original.y*2.0) > 0.001 ||
                abs(current.z-original.z*2.0) > 0.001 || w.entities[plant].transform.value.scale.y != 1.0 { return 8; }
        }
        if !ak_edit_history(&mut doc,false) || doc.live.revision != revision ||
            doc.live.scene.world.entities[a].terrain.cells != 8 || doc.live.scene.world.entities[b].terrain.span != 32.0 ||
            !ak_edit_history(&mut doc,true) || !size_check_pair(&doc.live.scene.world.entities[a],&doc.live.scene.world.entities[b],16) { return 9; }
        if !ak_land_resize(&mut doc,64.0,7,1.0) ||
            !size_check_pair(&doc.live.scene.world.entities[a],&doc.live.scene.world.entities[b],7) { return 10; }
        let mut bytes: Buffer<U8> = buffer<U8>(0);
        if ak_scene_encode(&doc.live.scene,&mut bytes) != 0 { return 11; }
        let load: AkSceneLoad = ak_scene_parse_mode(slice(&bytes,0,len(&bytes)),true);
        if load.status != 0 || !size_check_pair(&load.scene.world.entities[a],&load.scene.world.entities[b],7) { return 12; }
        os_console(utf8_bytes("Terrain resizing, edge filters, 12 paint layers, transforms, vegetation, history and save/reload passed\n"),false);
        return 0;
    }
}
