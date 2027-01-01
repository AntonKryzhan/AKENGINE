module ak.paintrefreshprobe
import ak.editor.land
import ak.editor.text_input

native {
    fn probe_add(doc: &mut AkDocument, ch: USize, rgb: U32, pbr: Bool) -> Bool {
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mut t: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        let mut l: AkLandLayer = AkLandLayer(ch,buffer<U32>(16384),4,buffer<U8>(0),buffer<U32>(0));
        if pbr { resize(&mut l.pbr,49152); }
        if ch >= 4 { resize(&mut l.mask,len(&t.heights)); }
        for i in 0..16384 {
            l.pixels[i] = rgb;
            if pbr {
                l.pbr[i] = 0xff8080; l.pbr[16384+i] = 0x4020ff;
                l.pbr[32768+i] = rgb;
            }
        }
        let at: USize = ak_layer_slot(&t,ch);
        if at < len(&t.layers) { t.layers[at] = move l; }
        else { push(&mut t.layers,move l); }
        return ak_land_publish_paint(doc,move t);
    }

    fn probe_stroke(doc: &mut AkDocument, ch: USize, i: USize) -> Bool {
        let mut s: AkLandStudio = zero<AkLandStudio>();
        s.page = 1; s.owner = doc.live.selected; s.revision = doc.live.revision;
        s.stroke = ak_terrain_copy(&doc.live.scene.world.entities[cast<USize>(s.owner.index)-1].terrain);
        s.changed = ak_terrain_paint_sample(&mut s.stroke,i,ch,1.0,false);
        return ak_land_finish_stroke(doc,&s);
    }

    fn probe_pixel(doc: &AkDocument, slot: USize, n: USize) -> U32 {
        let m: USize = doc.library.bindings[slot].material;
        let index: USize = doc.library.materials[m].texture.index;
        if index == 0 { return 0; }
        if n != 0 && doc.library.materials[m].maps.images[3] != index+3 { return 0; }
        return doc.library.textures[index+n].pixels[256*513+256]&0xffffff;
    }

    fn probe_detail(doc: &AkDocument, slot: USize, channel: USize, value: U32) -> Bool {
        let mat: AkMeshMaterial = doc.library.materials[doc.library.bindings[slot].material];
        if mat.land_detail == 0 || mat.land_detail >= len(&doc.library.textures) { return false; }
        let atlas: &AkTexture = &doc.library.textures[mat.land_detail];
        if !atlas.raw || !atlas.options.single || len(&atlas.levels) != 1 { return false; }
        let pitch: USize = atlas.levels[0].width;
        let grid: USize = cast<USize>(atlas.pixels[0]&255)+2;
        let cols: USize = cast<USize>((atlas.pixels[0]>>16)&255);
        let meta: U32 = atlas.pixels[channel+1];
        if grid != 33 || cols == 0 || (meta&255) != 4 { return false; }
        let plane: USize = cast<USize>((meta>>8)&255);
        let at: USize = (1+grid+(plane/cols)*141)*pitch+(plane%cols)*196;
        if (atlas.pixels[at]&0xffffff) != value || (atlas.pixels[at+pitch+1]&0xffffff) != value ||
            (atlas.pixels[at+139*pitch+131]&0xffffff) != value { return false; }
        let sample: U32 = atlas.pixels[17*pitch+16+grid*(channel/4)];
        if channel == 0 { return sample == 0; }
        if channel == 1 { return (sample&255) == 255; }
        return channel == 11 && (sample>>24) == 255;
    }

    fn probe_test(doc: &mut AkDocument) -> I32 {
        if !ak_edit_new(doc,false) || !ak_land_create(doc,zero<AkWorldPosition>(),32.0,32,0.0,17) { return 1; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let owner: AkEntityId = doc.live.selected;
        let initial: USize = len(&doc.library.textures);
        let mut malformed: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[slot].terrain);
        push(&mut malformed.layers,AkLandLayer(1,buffer<U32>(100),1,buffer<U8>(0),buffer<U32>(0)));
        if ak_land_publish_paint(doc,move malformed) || len(&doc.library.textures) != initial { return 20; }
        let first: U64 = doc.live.revision;
        if !probe_add(doc,0,0xff,false) || probe_pixel(&*doc,slot,0) != 0xff { return 2; }
        if !probe_add(doc,1,0xff00,true) || probe_pixel(&*doc,slot,0) != 0xff { return 3; }
        if !probe_add(doc,11,0xff0000,true) || probe_pixel(&*doc,slot,0) != 0xff { return 4; }
        if len(&doc.library.textures) != initial+7 { return 5; }
        if !probe_stroke(doc,1,544) || probe_pixel(&*doc,slot,0) != 0xff00 || probe_pixel(&*doc,slot,3) != 0xff00 { return 6; }
        if !probe_stroke(doc,11,544) || probe_pixel(&*doc,slot,0) != 0xff0000 || probe_pixel(&*doc,slot,3) != 0xff0000 { return 7; }
        if !probe_detail(&*doc,slot,11,0xff0000) { return 21; }
        let last: U64 = doc.live.revision;
        let step: USize = (doc.head+doc.cursor-1)%len(&doc.history);
        if len(&doc.history[step].scene.world.order) != 0 || len(&doc.asset_slots[step].paint) != 1 ||
            len(&doc.asset_slots[step].paint[0].tile.layers[2].pbr) != 0 || len(&doc.asset_slots[step].paint[0].tile.heights) != 0 { return 8; }
        for round in 0..2 {
            if !ak_edit_history(doc,false) || probe_pixel(&*doc,slot,0) != 0xff00 || probe_pixel(&*doc,slot,3) != 0xff00 { return 9; }
            if !probe_detail(&*doc,slot,1,0xff00) { return 22; }
            if !ak_edit_history(doc,false) || probe_pixel(&*doc,slot,0) != 0xff || len(&doc.live.scene.world.entities[slot].terrain.paint) != 0 { return 10; }
            if !probe_detail(&*doc,slot,0,0xff) { return 23; }
            if !ak_edit_history(doc,false) || !ak_edit_history(doc,false) || !ak_edit_history(doc,false) || probe_pixel(&*doc,slot,0) != 0 ||
                doc.live.revision != first || len(&doc.live.scene.world.entities[slot].terrain.layers) != 0 { return 11; }
            for i in 0..5 { if !ak_edit_history(doc,true) { return 12; } }
            if probe_pixel(&*doc,slot,0) != 0xff0000 || probe_pixel(&*doc,slot,3) != 0xff0000 ||
                !probe_detail(&*doc,slot,11,0xff0000) || doc.live.revision != last || len(&doc.library.textures) != initial+7 { return 13; }
        }
        os_console(utf8_bytes("Plain -> albedo -> PBR -> strokes -> 2x full undo/redo: pixel and cache checks passed\n"),false);
        if !ak_land_neighbor(doc,2) { return 14; }
        let other: USize = cast<USize>(doc.live.selected.index)-1;
        if !probe_stroke(doc,1,33) || doc.live.scene.world.entities[slot].terrain.paint[65] != 255 { return 15; }
        if !ak_edit_history(doc,false) || doc.live.scene.world.entities[slot].terrain.paint[65] != 0 ||
            !ak_edit_history(doc,true) || doc.live.scene.world.entities[slot].terrain.paint[65] != 255 { return 16; }
        let mut different: AkTerrain = ak_terrain_copy(&doc.live.scene.world.entities[other].terrain);
        different.layers[0].pixels[0] = 123;
        different.heights[33] = 99.0;
        different.paint[33] = 0;
        ak_land_stitch(&mut different,&doc.live.scene.world.entities[slot].terrain,2);
        if different.heights[33] != doc.live.scene.world.entities[slot].terrain.heights[65] || different.paint[33] != 0 { return 21; }
        if !probe_add(doc,1,0xffff,true) || !probe_stroke(doc,11,33) ||
            doc.live.scene.world.entities[slot].terrain.layers[2].mask[65] != 0 ||
            doc.live.scene.world.entities[other].terrain.layers[2].mask[33] != 255 { return 17; }
        doc.live.selected = owner;
        if !ak_edit_history(doc,false) || doc.live.selected.index != cast<U32>(other+1) ||
            doc.live.scene.world.entities[other].terrain.layers[2].mask[33] != 0 { return 18; }
        if !probe_stroke(doc,11,34) || ak_edit_history(doc,true) { return 19; }
        os_console(utf8_bytes("Boundary, matching and mismatching palettes, changed selection and branch after Undo passed\n"),false);
        return 0;
    }

    fn main() -> I32 {
        let mut doc: AkDocument = zero<AkDocument>();
        return probe_test(&mut doc);
    }
}
