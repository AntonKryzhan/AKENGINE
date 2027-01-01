module ak.largeioprobe
import ak.scene
import ak.asset_package

native {
    fn largeio_roundtrip(cells: USize, version: U32) -> Bool {
        let mut scene: AkScene = AkScene(ak_text_copy(utf8_bytes("Ridge")),zero<AkWorld>(),ak_physics_default(),zero<AkCharacterSystem>());
        let id: AkEntityId = ak_ecs_create(&mut scene.world,ak_text_copy(utf8_bytes("Ground")));
        if id.index != 1 { return false; }
        let samples: USize = (cells+1)*(cells+1);
        {
            let e: &mut AkEntity = &mut scene.world.entities[0];
            ak_ecs_set_transform(e,AkEulerTransform(zero<AkVec3>(),zero<AkVec3>(),AkVec3(1.0,1.0,1.0)));
            ak_ecs_set_mesh(e,AkEntityMesh(ak_text_copy(utf8_bytes("builtin:plane")),ak_text_copy(utf8_bytes("builtin:default"))));
            let t: &mut AkTerrain = &mut e.terrain;
            t.cells = cells; t.span = 4096.0; t.seed = 55;
            resize(&mut t.heights,samples);
            resize(&mut t.paint,samples);
            for i in 192..samples {
                t.heights[i] = cast<F32>(i%65536)-32768.0;
                t.paint[i] = cast<U32>(i%256) | (cast<U32>(255-i%256) << 16);
            }
            if cells > 256 {
                t.heights[192] = from_bits<F32>(U32(0x80000000));
                t.heights[samples-1] = from_bits<F32>(U32(0x3ecdfa93));
            }
            for ch in 0..12 {
                let mut tile: AkLandLayer = AkLandLayer(ch,buffer<U32>(16384),ch+1,buffer<U8>(0),buffer<U32>(0));
                if ch >= 4 {
                    resize(&mut tile.mask,samples);
                    for i in 192..samples { tile.mask[i] = cast<U8>((ch+i)%256); }
                }
                push(&mut t.layers,move tile);
            }
            if version >= 44 && cells > 16 { t.distant[2] = 256*240+16; t.distant[11] = 256*240+16; }
            if version >= 46 {
                t.close_tiling[3] = ak_land_close_pack(2,50,1);
                t.close_tiling[11] = ak_land_close_pack(64,300,300);
                if t.close_tiling[3] == 0 || t.close_tiling[11] == 0 { return false; }
            }
        }
        let mut data_: Buffer<U8> = buffer<U8>(0);
        let begin: U64 = os_monotonic_ns();
        if ak_scene_encode(&scene,&mut data_) != 0 { return false; }
        let encoded: U64 = os_monotonic_ns();
        if ak_scene_read_header(slice(&data_,0,len(&data_))).version != version { return false; }
        if cells == 4095 && (len(&data_) <= 268435456 || len(&data_) > 536870912) { return false; }
        if version == 46 && cells == 16 {
            // The last channel uses the maximum multiplier. A one-unit
            // increase must be rejected on both sides of the scene format.
            let value: U32 = scene.world.entities[0].terrain.close_tiling[11];
            let mut marker: Buffer<U8> = buffer<U8>(0);
            ak_scene_emit_signed(&mut marker,cast<I64>(value));
            let mut found: Bool = false;
            for i in 0..len(&data_)-len(&marker) {
                if !ak_text_equal(slice(&data_,i,len(&marker)),slice(&marker,0,len(&marker))) { continue; }
                let last: USize = i+len(&marker)-1;
                data_[last] = data_[last]+1;
                let bad: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
                if bad.status == 0 { return false; }
                data_[last] = data_[last]-1;
                found = true;
                break;
            }
            if !found { return false; }
            let mut invalid: Buffer<U8> = buffer<U8>(0);
            scene.world.entities[0].terrain.close_tiling[11] = value+1;
            if ak_scene_encode(&scene,&mut invalid) == 0 { return false; }
            scene.world.entities[0].terrain.close_tiling[11] = value;
        }
        if cells == 257 {
            let truncated: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)/2),true);
            if truncated.status == 0 { return false; }
            data_[9] = 52;
            let legacy: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
            if legacy.status == 0 { return false; }
            data_[9] = 53;
            let mut checked: Bool = false;
            for i in 0..len(&data_)-2 {
                if data_[i] == 10 && data_[i+1] == 61 {
                    data_[i+2] = 112;
                    let bad: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
                    if bad.status == 0 { return false; }
                    data_[i+2] = 48; checked = true;
                    break;
                }
            }
            let end: USize = len(&data_);
            if !checked || !ak_text_equal(slice(&data_,end-7,7),utf8_bytes(" 0 0 0\n")) { return false; }
            data_[end-6] = 49;
            let infinite: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,end),true);
            if infinite.status == 0 { return false; }
            data_[end-6] = 48;
            scene.world.entities[0].terrain.streaming = true;
            let mut invalid: Buffer<U8> = buffer<U8>(0);
            if ak_scene_encode(&scene,&mut invalid) == 0 { return false; }
            scene.world.entities[0].terrain.streaming = false;
        }
        let loaded: AkSceneLoad = ak_scene_parse_mode(slice(&data_,0,len(&data_)),true);
        if loaded.status != 0 || len(&loaded.scene.world.order) != 1 { return false; }
        if cells == 4095 {
            let elapsed: U64 = os_monotonic_ns()-encoded;
            let mut report: Buffer<U8> = ak_text_copy(utf8_bytes("AKSCENE 45 bytes="));
            ak_text_unsigned(&mut report,cast<U64>(len(&data_)));
            ak_text_append(&mut report,utf8_bytes(" encode_ms="));
            ak_text_unsigned(&mut report,(encoded-begin)/1000000);
            ak_text_append(&mut report,utf8_bytes(" parse_ms="));
            ak_text_unsigned(&mut report,elapsed/1000000);
            push(&mut report,U8(10));
            os_console(slice(&report,0,len(&report)),false);
        }
        let a: &AkTerrain = &scene.world.entities[0].terrain;
        let b: &AkTerrain = &loaded.scene.world.entities[0].terrain;
        if b.cells != cells || len(&b.heights) != samples || len(&b.paint) != samples ||
            len(&b.layers) != 12 { return false; }
        for ch in 0..12 {
            if b.distant[ch] != a.distant[ch] || b.close_tiling[ch] != a.close_tiling[ch] { return false; }
        }
        for i in 0..samples {
            if bits(a.heights[i]) != bits(b.heights[i]) || a.paint[i] != b.paint[i] { return false; }
        }
        for ch in 4..12 {
            if len(&b.layers[ch].mask) != samples { return false; }
            for i in 0..samples { if a.layers[ch].mask[i] != b.layers[ch].mask[i] { return false; } }
        }
        return true;
    }

    fn main() -> I32 {
        let mut manifest: AkAssetManifest = zero<AkAssetManifest>();
        let mut scene: AkAsset = zero<AkAsset>();
        scene.bytes = 375809638; scene.kind = 1;
        let mut image: AkAsset = zero<AkAsset>();
        image.bytes = 375809638; image.kind = 3;
        push(&mut manifest.records,move scene); push(&mut manifest.guid_order,0);
        push(&mut manifest.records,move image); push(&mut manifest.guid_order,1);
        let plan: AkPackagePlan = ak_package_plan(&manifest);
        if len(&plan.records) != 1 || plan.records[0] != 0 || plan.too_large != 1 { return 1; }
        if !largeio_roundtrip(256,31) { return 2; }
        if !largeio_roundtrip(256,44) { return 3; }
        if !largeio_roundtrip(257,45) { return 4; }
        if !largeio_roundtrip(4095,45) { return 5; }
        if !largeio_roundtrip(16,46) || !largeio_roundtrip(258,46) { return 6; }
        os_console(utf8_bytes("4096x4096 elevations, packed paint, eight masks, near and distant tiling, legacy scenes and AKPAK limits passed\n"),false);
        return 0;
    }
}
