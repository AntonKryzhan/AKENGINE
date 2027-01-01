module ak.mesh
import ak.geometry
import ak.text
import ak.texture
import ak.afe
import ak.animation
import ak.effects
import ak.terrain

native {
    record AkMeshVertex repr(C) { position: AkVec3; normal: AkVec3; u: F32; v: F32; }
    record AkMeshRange repr(C) { first: USize; count: USize; material: USize; }
    record AkMaterialSurface repr(C) { roughness: F32; metallic: F32; emission: AkVec3; opacity: F32; halo: Bool; blend: Bool; particle: Bool; }
    record AkPbrMaps repr(C) {
        images: Array<USize,4>; clamp_mask: U32; normal_scale: F32; occlusion: F32;
    }
    record AkMeshMaterial repr(C) { diffuse: AkVec3; texture: AkTextureMap; surface: AkMaterialSurface; maps: AkPbrMaps; shader: U32; effect: U32; land_detail: USize; terrain: Bool; }
    record AkMeshBinding repr(C) { mesh: USize; material: USize; }
    record AkMeshRotation repr(C) { valid: Bool; angles: AkVec3; q: AkQuat; }

    fn ak_mesh_rotation_matches(entry: AkMeshRotation, v: AkVec3) -> Bool {
        return entry.valid && bits(entry.angles.x) == bits(v.x) && bits(entry.angles.y) == bits(v.y) && bits(entry.angles.z) == bits(v.z);
    }
    record AkMeshlet repr(C) { first: USize; count: USize; vertices: USize; section: USize; bounds: AkAabb; }
    record AkMeshLod repr(C) {
        indices: Buffer<U32>; ranges: Buffer<AkMeshRange>; error: F32;
    }
    record AkMeadowCluster repr(C) {
        first: USize; count: USize; level: USize; kind: U32; roots: AkAabb; reach: F32;
    }
    record AkCrownVertex repr(C) { point: AkMeshVertex; tint: U32; wind: U32; }
    record AkCrownCluster repr(C) {
        section: USize; level: USize; first: USize; count: USize; bounds: AkAabb;
        coarse: USize; size: USize; error: F32; assembly: USize; pieces: USize; proxies: USize;
    }
    record AkCanopy repr(C) {
        crown: Buffer<AkCrownCluster>; assemblies: Buffer<U32>; reduced: Buffer<U32>; splats: Buffer<AkCrownVertex>;
        key: U64; ground_cover: Bool; height: F32; strength: F32; direction: F32; speed: F32; flutter: F32; hz: F32;
        transmission: F32; underside: U32;
        below: Array<F32,8>; tint: Buffer<U32>; wind: Buffer<U32>; capsules: Buffer<AkPlantCapsule>;
        meadow: Buffer<AkMeadowCluster>; padding: F32;
    }
    record AkRelief repr(C) { vertices: Buffer<AkMeshVertex>; indices: Buffer<U32>; }
    record AkTerrainBlock repr(C) { bounds: AkAabb; first: USize; count: USize; fine: USize; detail: USize; stamp: U64; }
    record AkTerrainPatch repr(C) {
        bounds: AkAabb; x: USize; z: USize; width: USize; height: USize;
        begin_block: USize; end_block: USize;
        first: Array<USize,6>; count: Array<USize,6>; errors: Array<F32,6>;
    }
    record AkTileMetric repr(C) { low: F32; high: F32; error: F32; }
    record AkTileView repr(C) { x: F32; y: F32; z: F32; vertical: F32; near_: F32; tolerance: F32; density: F32; stride: F32; close_: F32; mapping: USize; }
    record AkTileSnapshot repr(C) { heights: Buffer<F32>; nodes: Buffer<AkTileMetric>; }
    record AkTileResult repr(C) {
        source: AkTileSnapshot; cut: Buffer<U32>; view: AkTileView; changed: Bool;
        vertices: Buffer<AkMeshVertex>; indices: Buffer<U32>; bounds: AkAabb;
        patches: Buffer<AkTerrainPatch>; blocks: Buffer<AkTerrainBlock>;
    }
    record AkTileFlight repr(C) { input: Receiver<AkTileResult>; task: Task<Bool>; }
    record AkTileLane repr(C) { serial: U64; flight: Buffer<AkTileFlight>; }
    record AkTileCache repr(C) {
        nodes: Buffer<AkTileMetric>; cut: Buffer<U32>; view: AkTileView;
        source: AkTileSnapshot; pending: U64;
    }
    record AkMesh repr(C) {
        tiles: AkTileCache;
        patches: Buffer<AkTerrainPatch>; blocks: Buffer<AkTerrainBlock>; relief: AkRelief;
        canopy: AkCanopy;
        vertices: Buffer<AkMeshVertex>; indices: Buffer<U32>; bounds: AkAabb;
        ranges: Buffer<AkMeshRange>; meshlets: Buffer<AkMeshlet>; levels: Buffer<AkMeshLod>; rig: AkRig;
    }
    record AkMeshSelection repr(C) { enabled: Bool; meshes: Buffer<U32>; lights: Buffer<U32>; }
    record AkGpuPolicy repr(C) {
        visibility: U32;
        rays: U32; ray_range: USize;
        gi_rays: U32; gi_history: U32; no_restir: Bool; no_svgf: Bool;
        probes: U32; probe_spacing: USize; probe_budget: USize; raw_probes: Bool;
        forward_plus: Bool; local_faces: USize; no_local: Bool; no_grid: Bool; no_volume: Bool; volume_override: Bool; volume_slices: USize;
        shadow_pages: USize; no_shadows: Bool; no_pcss: Bool; no_contact: Bool; no_shadow_cache: Bool;
        rt_soft: Bool; rt_penumbra: U32; penumbra: U32;
        virtual_mode: U32; bc3: Bool; texture_mb: USize; upload_kb: USize; target_ns: U64;
        no_hiz: Bool; no_clusters: Bool; single_draw: Bool; lod_override: Bool; error_px: F32;
        terrain_override: Bool; terrain_range: F32; terrain_error_px: F32; shadow_range: F32;
    }
    record AkGroundItem repr(C) { binding: AkMeshBinding; position: AkWorldPosition; rotation: AkVec3; scale: AkVec3; }
    record AkGrovePoint repr(C) {
        p: AkVec3; asset: USize; angle: F32; scale: AkVec3; lot: F32;
    }
    record AkCoverSite repr(C) { point: AkGrovePoint; roll: F32; }
    record AkGroundSeed repr(C) { cover: Buffer<AkCoverSite>; main_count: USize; x: I32; z: I32; valid: Bool; data: AkTerrain; plants: Buffer<AkVec3>; points: Buffer<AkGrovePoint>; }
    record AkGroundStem repr(C) {
        item: USize; family: USize; x: U32; z: U32; source: U32; trunk: USize; radius: F32;
    }
    record AkGroundCenter repr(C) { x: I32; z: I32; radius: U32; }
    record AkGroundSlot repr(C) { binding: AkMeshBinding; texture: USize; }
    record AkGroundTile repr(C) {
        patch: AkTerrain;
        rotations: Buffer<AkQuat>;
        motion: AkForestDynamics; responsive: Buffer<AkGroundStem>;
        cover_begin: USize; cover_end: USize;
        static_owner: USize; local_assets: Buffer<AkMeshBinding>; local_stems: Buffer<AkVec3>;
        x: I32; z: I32; valid: Bool; texture: USize; shape: AkGroundItem; objects: Buffer<AkGroundItem>; trunks: Buffer<AkTrunkObstacle>;
    }
    record AkGroundPiece repr(C) {
        x: I32; z: I32; data: AkTerrain; mesh: AkMesh; maps: AkGroundImages; points: Buffer<AkGrovePoint>;
    }
    record AkGroundFlight repr(C) {
        samples: Receiver<AkGroundSeed>; pieces: Receiver<AkGroundPiece>; task: Task<Bool>;
    }
    record AkGroundWindow repr(C) {
        flight: Buffer<AkGroundFlight>; ready: Buffer<AkGroundSeed>; cursor: USize;
        sampled: U64; parallel_: U64; prepared: U64; reused: U64; rebuilt: U64;
        strip: Buffer<AkGroundPiece>; ahead: Bool; x: I32; z: I32; tint: AkVec3;
        baked: U64; adopted: U64;
    }
    fn ak_ground_rotations(tile: &mut AkGroundTile) -> Unit {
        resize(&mut tile.rotations,len(&tile.objects));
        for i in 0..len(&tile.objects) { tile.rotations[i] = ak_transform_quat_from_euler(tile.objects[i].rotation); }
    }

    record AkGroundField repr(C) {
        window: AkGroundWindow;
        centers: Buffer<AkGroundCenter>; spare: Buffer<AkGroundSlot>;
        extra: USize; clipped: USize; remote_built: U64; remote_reused: U64; surface_epoch: U64;
        interactive: Bool; stump: AkMeshBinding;
        ring: I32; cover_assets: Array<AkMeshBinding,6>;
        streamed: Bool;
        checked: Bool; active: Bool; owner: USize; generation: U64; x: I32; z: I32; foliage: USize;
        origin: AkWorldPosition; rotation: AkVec3; scale: AkVec3; level: F32;
        assets: Array<AkMeshBinding,193>; stems: Array<AkVec3,193>; grass: USize; blades: Array<USize,4>; explicit: Bool;
        seeds: Buffer<AkGroundSeed>; tiles: Buffer<AkGroundTile>;
    }
    // Identifiers use terrain-local samples, not draw indices or recycled ring slots.
    record AkStemKey repr(C) {
        owner: U32; generation: U32; seed: U32; x: I32; z: I32; u: U32; v: U32; source: U32;
    }
    record AkStemScar repr(C) {
        key: AkStemKey; link: USize; bound: USize; damage: F32; direction: AkVec3; length: F32;
        angle: F32; speed: F32; stop: F32; settled: Bool;
    }
    record AkStemSpring repr(C) {
        tilt: AkVec3; velocity: AkVec3; contact: AkVec3; active: Bool;
    }
    record AkLivingStem repr(C) {
        rest: AkGroundItem; pose: AkGroundItem; base: AkQuat; axis: AkVec3;
        tile: USize; tag: AkGroundStem; height: F32; width: F32; compliance: F32;
        wind: AkVec3; scar: USize; spring: AkStemSpring; next: USize; woody: USize;
        first: USize; count: USize; phase: F32; wave: F32;
    }
    record AkStemTile repr(C) {
        surface: AkTerrain; shape: AkGroundItem; rotation: AkQuat;
        config: AkForestDynamics; key: AkStemKey; slots: Buffer<USize>; obstacles: Buffer<Bool>;
        stumps: Buffer<AkGroundItem>; wave: F32;
    }
    record AkGustCell repr(C) {
        x: I32; z: I32; next: USize; first: USize; woody: USize; windy: Bool;
    }
    record AkStemGrid repr(C) {
        anchor: AkWorldPosition; slots: Buffer<USize>; cells: Buffer<AkGustCell>;
        tiles: Buffer<AkStemTile>; plants: Buffer<AkLivingStem>; segments: Buffer<AkPlantCapsule>;
        awake: Buffer<USize>; logs: Buffer<USize>; cuts: Buffer<USize>; reach: F32; radius: F32; crowns: F32; timber: F32;
    }
    record AkForestStats repr(C) {
        builds: U64; tests: U64; touches: U64; breaks: U64; shots: U64; blasts: U64; overflow: U64;
        awake: USize; wind: USize; cells: USize;
    }
    record AkStemTrace repr(C) { body: USize; index: U32; generation: U32; p: AkWorldPosition; valid: Bool; }
    record AkFoliage repr(C) {
        active: Bool; generation: U64; owner: USize; x: I32; z: I32; eye: AkWorldPosition;
        seconds: F64; next_wind: F64; grid: AkStemGrid; stats: AkForestStats;
        scars: Buffer<AkStemScar>; slots: Buffer<USize>; falling: Buffer<USize>;
        traces: Buffer<AkStemTrace>; stump: AkMeshBinding;
    }
    record AkStemScan repr(C) {
        x: I32; z: I32; lo: I32; hi: I32; end_: I32; slot: USize; linear: Bool; wood: Bool; first: USize;
    }

    record AkLandDetailSlot repr(C) { image: USize; active: Bool; }
    record AkMeshLibrary repr(C) {
        ground: AkGroundField;
        soil_maps: Buffer<USize>; soil_details: Buffer<AkLandDetailSlot>;
        policy: AkGpuPolicy; generation: U64; geometry_epoch: U64; terrain_epoch: U64;
        ui_images: Buffer<USize>;
        meshes: Buffer<AkMesh>; materials: Buffer<AkMeshMaterial>; bindings: Buffer<AkMeshBinding>;
        textures: Buffer<AkTexture>; linear: Array<F32,256>; selection: AkMeshSelection;
        workers: AkFrameWorkers; terrain_jobs: Buffer<AkTileLane>; terrain_waiting: Bool;
        sprite_slots: Buffer<USize>; animated: Bool; canvas_time: F64; particles: Bool;
        overrides: Buffer<AkMeshBinding>;
        programs: Buffer<U32>; pine_enabled: Bool; pine_default: USize;
        rotations: Buffer<AkMeshRotation>;
    }

    fn ak_mesh_deform(mesh: &AkMesh, pose: &AkPose) -> AkMesh {
        let mut result: AkMesh = zero<AkMesh>();
        result.bounds = pose.bounds;
        resize(&mut result.vertices,len(&mesh.vertices));
        for i in 0..len(&mesh.vertices) {
            let mut v: AkMeshVertex = mesh.vertices[i];
            if i < len(&mesh.rig.morph.vertices) {
                let part: AkMorphVertex = mesh.rig.morph.vertices[i];
                for j in part.start..part.start+part.count {
                    let delta: AkMorphDelta = mesh.rig.morph.deltas[j];
                    let w: F32 = pose.weights[cast<USize>(delta.index)];
                    v.position = ak_geo_add(v.position,ak_geo_scale(delta.position,w));
                    v.normal = ak_geo_add(v.normal,ak_geo_scale(delta.normal,w));
                }
            }
            let matrix: AkMat4 = ak_skin_matrix(pose,&mesh.rig,i);
            result.vertices[i] = AkMeshVertex(ak_geo_transform_point(matrix,v.position),ak_skin_normal(matrix,v.normal),v.u,v.v);
        }
        resize(&mut result.indices,len(&mesh.indices));
        for i in 0..len(&mesh.indices) { result.indices[i] = mesh.indices[i]; }
        resize(&mut result.ranges,len(&mesh.ranges));
        for i in 0..len(&mesh.ranges) { result.ranges[i] = mesh.ranges[i]; }
        return move result;
    }

    fn ak_mesh_kind(name: Slice<U8>) -> U32 {
        if ak_text_equal(name, utf8_bytes("builtin:triangle")) { return 1; }
        if ak_text_equal(name, utf8_bytes("builtin:plane")) { return 2; }
        if ak_text_equal(name, utf8_bytes("builtin:cube")) { return 3; }
        if ak_text_equal(name, utf8_bytes("builtin:sphere")) { return 4; }
        if ak_text_equal(name, utf8_bytes("builtin:cylinder")) { return 5; }
        if ak_text_equal(name, utf8_bytes("builtin:capsule")) { return 6; }
        if ak_text_equal(name, utf8_bytes("builtin:grid")) { return 7; }
        if ak_text_equal(name, utf8_bytes("builtin:grass")) { return 8; }
        if ak_text_equal(name, utf8_bytes("builtin:pine")) { return 9; }
        return 0;
    }

    fn ak_mesh_vertex(mesh: &mut AkMesh, p: AkVec3, n: AkVec3, u: F32, v: F32) -> Unit {
        mesh.bounds = ak_geo_expand(mesh.bounds, p);
        push(&mut mesh.vertices, AkMeshVertex(p, n, u, v));
    }

    fn ak_mesh_land_weights(mask: U32) -> AkVec3 {
        return AkVec3(cast<F32>(mask & 255)/255.0,cast<F32>((mask >> 8) & 255)/255.0,cast<F32>((mask >> 16) & 255)/255.0);
    }

    fn ak_land_has_pbr(t: &AkTerrain) -> Bool {
        for i in 0..len(&t.layers) { if len(&t.layers[i].pbr) != 0 { return true; } }
        return false;
    }

    fn ak_soil_weight(l: &AkLandLayer, cells: USize, x: USize, z: USize) -> F32 {
        let stride: USize = cells+1;
        if len(&l.mask) != stride*stride { return 0.0; }
        let a: USize = x*cells; let b: USize = z*cells;
        let dx: F32 = cast<F32>(a%512)/512.0; let dz: F32 = cast<F32>(b%512)/512.0;
        let k: USize = a/512+b/512*stride;
        let mut h: USize = 1; let mut v: USize = stride;
        if x == 512 { h = 0; }
        if z == 512 { v = 0; }
        let top: F32 = cast<F32>(l.mask[k])*(1.0-dx)+cast<F32>(l.mask[k+h])*dx;
        let bottom: F32 = cast<F32>(l.mask[k+v])*(1.0-dx)+cast<F32>(l.mask[k+h+v])*dx;
        return (top*(1.0-dz)+bottom*dz)/255.0;
    }

    fn ak_soil_pack(v: AkVec3, raw: Bool) -> U32 {
        if raw { return ak_texture_byte(v.x) | (ak_texture_byte(v.y)<<8) | (ak_texture_byte(v.z)<<16); }
        return ak_texture_srgb(v.x) | (ak_texture_srgb(v.y)<<8) | (ak_texture_srgb(v.z)<<16);
    }

    fn ak_mesh_land_texture(lib: &mut AkMeshLibrary, t: &AkTerrain, base: AkVec3) -> USize {
        return ak_mesh_land_bake(lib,t,base,0);
    }

    fn ak_mesh_land_bake(lib: &mut AkMeshLibrary, t: &AkTerrain, base: AkVec3, reuse: USize) -> USize {
        let maps: AkGroundImages = ak_mesh_land_images(t,base,&lib.linear);
        return ak_mesh_land_publish(lib,move maps,reuse);
    }

    record AkGroundImages repr(C) { tex: AkTexture; n: AkTexture; mr: AkTexture; em: AkTexture; pbr: Bool; detail: AkTexture; }

    fn ak_mesh_land_images(t: &AkTerrain, base: AkVec3, linear: &Array<F32,256>) -> AkGroundImages {
        return ak_mesh_land_channels(t,t,base,linear);
    }

    // Per-tile GPU data. Keep masks on the authored grid. Each material plane
    // has its own periodic mip chain; no mip ever crosses into another layer.
    // The matching sampler lives in assets/shaders/ak_land.glsl.
    fn ak_land_detail_plane(dst: &mut Buffer<U32>, pitch: USize, start: USize,
        src: &Buffer<U32>, first: USize, side: USize, linear: &Array<F32,256>, raw: Bool, normal: Bool) -> Unit {
        // Every plane is opaque, square and power-of-two. Keep the exact
        // import filter, but write mips in place without a second chain.
        let alpha: Simd<U32,16> = simd_splat(U32(0xff000000));
        for y in 0..side {
            let row: USize = start+(y+1)*pitch+1;
            for b in 0..side/16 {
                let rgba: Simd<U32,16> = simd_load(src,first+y*side+b*16);
                simd_store(dst,row+b*16,rgba | alpha);
            }
        }
        let mut codes: Array<F32,256> = zero<Array<F32,256>>();
        if raw {
            for i in 0..256 { codes[i] = cast<F32>(i)/255.0; }
        }
        let mut origin: USize = start;
        let mut n: USize = side;
        while true {
            // Wrap just the border, including the corners of the 1x1 mip.
            for y in 0..n {
                let row: USize = origin+(y+1)*pitch;
                (*dst)[row] = (*dst)[row+n];
                (*dst)[row+n+1] = (*dst)[row+1];
            }
            for x in 0..n+2 {
                (*dst)[origin+x] = (*dst)[origin+n*pitch+x];
                (*dst)[origin+(n+1)*pitch+x] = (*dst)[origin+pitch+x];
            }
            if n == 1 { break; }
            let prev: USize = origin+pitch+1;
            if n == side { origin = start+side+2; }
            else { origin = origin+(n+2)*pitch; }
            n = n/2;
            for y in 0..n {
                let row: USize = prev+y*2*pitch;
                let out_: USize = origin+(y+1)*pitch+1;
                for x in 0..n {
                    let i: USize = row+2*x;
                    let a: U32 = (*dst)[i]; let b: U32 = (*dst)[i+1];
                    let c: U32 = (*dst)[i+pitch]; let d: U32 = (*dst)[i+pitch+1];
                    let mut texel: U32 = 0;
                    if raw { texel = ak_texture_box(a,b,c,d,&codes,true); }
                    else { texel = ak_texture_box(a,b,c,d,linear,false); }
                    if normal {
                        let v: AkVec3 = ak_texture_raw_pixel(texel).color;
                        let unit: AkVec3 = ak_geo_normalize(ak_geo_subtract(ak_geo_scale(v,2.0),AkVec3(1.0,1.0,1.0)),AkVec3(0.0,0.0,1.0));
                        texel = ak_image_rgba(ak_texture_byte(0.5+0.5*unit.x),
                            ak_texture_byte(0.5+0.5*unit.y),ak_texture_byte(0.5+0.5*unit.z),255);
                    }
                    (*dst)[out_+x] = texel;
                }
            }
        }
    }

    fn ak_land_detail_source(t: &AkTerrain, source: &AkTerrain, slot: USize) -> USize {
        let channel: USize = t.layers[slot].channel;
        if slot < len(&source.layers) && source.layers[slot].channel == channel { return slot; }
        for i in 0..len(&source.layers) { if source.layers[i].channel == channel { return i; } }
        return len(&source.layers);
    }

    // Alpha contains far repeats and the near flag. The first row has room
    // for both tables even in the smallest single-plane atlas (196 texels).
    fn ak_land_detail_scales(dst: &mut Buffer<U32>, channel: USize, distant: U32, close_: U32) -> Unit {
        let layer: U32 = (*dst)[1+channel]&0xffffff;
        (*dst)[1+channel] = layer;
        (*dst)[14+channel] = 0;
        (*dst)[26+channel] = 0;
        if (distant&255) != 0 && ak_land_distant_valid(distant) {
            (*dst)[1+channel] = layer | ((distant&255)<<24);
            (*dst)[14+channel] = distant>>8;
        }
        if (close_&255) > 1 && ak_land_close_valid(close_) {
            (*dst)[1+channel] = (*dst)[1+channel] | U32(0x80000000);
            (*dst)[26+channel] = close_;
        }
    }

    fn ak_land_detail_atlas(t: &AkTerrain, source: &AkTerrain, base: AkVec3, linear: &Array<F32,256>) -> AkTexture {
        let mut atlas: AkTexture = zero<AkTexture>();
        if len(&t.layers) == 0 || len(&t.layers) > 12 || t.cells == 0 || t.cells > 4095 { return move atlas; }
        let grid: USize = t.cells+1;
        let mut planes: USize = 0;
        let mut groups: USize = 1;
        let mut used: U32 = 0;
        for i in 0..len(&t.layers) {
            let channel: USize = t.layers[i].channel;
            if channel >= 12 || (used & (U32(1)<<cast<U32>(channel))) != 0 { return move atlas; }
            used = used | (U32(1)<<cast<U32>(channel));
            if channel/4 >= groups { groups = channel/4+1; }
            let k: USize = ak_land_detail_source(t,source,i);
            if k < len(&source.layers) {
                if !ak_land_pixels_valid(&source.layers[k]) { return move atlas; }
                if len(&source.layers[k].pbr) == 49152 { planes = planes+3; }
            } else {
                if !ak_land_pixels_valid(&t.layers[i]) { return move atlas; }
                if len(&t.layers[i].pbr) == 49152 { planes = planes+3; }
            }
            planes = planes+1;
        }
        let mut columns: USize = planes;
        if columns > 4 { columns = 4; }
        let mut pitch: USize = columns*196;
        if pitch < groups*grid { pitch = groups*grid; }
        let mut height: USize = 1+grid+141*((planes+columns-1)/columns);
        let plan: AkLandSheet = ak_land_sheet(t,source);
        if !plan.valid { return move atlas; }
        if plan.hd { pitch = plan.pitch; height = plan.height; }
        // Direct UNORM only. The alpha bytes of both mask banks are weights.
        atlas.raw = true; atlas.options.codec = 1; atlas.options.single = true;
        push(&mut atlas.levels,AkTextureLevel(0,pitch,height));
        resize(&mut atlas.pixels,pitch*height);
        let size: U32 = cast<U32>(t.cells-1);
        atlas.pixels[0] = (size&255) | (cast<U32>(groups)<<8) | (cast<U32>(columns)<<16) | ((size>>8)<<24);
        atlas.pixels[13] = ak_soil_pack(base,false);
        if plan.hd { atlas.pixels[38] = bits(t.span); }
        if len(&t.paint) == grid*grid {
            let rgb: Simd<U32,16> = simd_splat(U32(0xffffff));
            for y in 0..grid {
                let row: USize = (y+1)*pitch;
                for b in 0..grid/16 {
                    let mask: Simd<U32,16> = simd_load(&t.paint,y*grid+b*16);
                    simd_store(&mut atlas.pixels,row+b*16,mask & rgb);
                }
                for x in (grid/16*16)..grid { atlas.pixels[row+x] = t.paint[y*grid+x]&U32(0xffffff); }
            }
        }
        let mut plane: USize = 0;
        for i in 0..len(&t.layers) {
            let layer: &AkLandLayer = &t.layers[i];
            let channel: USize = layer.channel;
            if channel >= 4 && len(&layer.mask) == grid*grid {
                let shift: U32 = cast<U32>((channel%4)*8);
                for j in 0..len(&layer.mask) {
                    let at: USize = pitch+(j/grid)*pitch+(channel/4)*grid+j%grid;
                    atlas.pixels[at] = atlas.pixels[at] | (cast<U32>(layer.mask[j])<<shift);
                }
            }
            let k: USize = ak_land_detail_source(t,source,i);
            let mut distant: U32 = t.distant[channel];
            let mut close_: U32 = t.close_tiling[channel];
            if k < len(&source.layers) {
                distant = source.distant[channel];
                close_ = source.close_tiling[channel];
                plane = ak_land_detail_layer(&mut atlas.pixels,&plan,pitch,grid,columns,plane,&source.layers[k],linear);
            } else {
                plane = ak_land_detail_layer(&mut atlas.pixels,&plan,pitch,grid,columns,plane,layer,linear);
            }
            ak_land_detail_scales(&mut atlas.pixels,channel,distant,close_);
        }
        // Share the stamp across swapchain slots. In-place mask and tiling
        // edits invalidate it together with the pixels in editor/document.
        atlas.stamp = ak_texture_stamp(&atlas);
        return move atlas;
    }

    fn ak_land_detail_layer(dst: &mut Buffer<U32>, plan: &AkLandSheet, pitch: USize, grid: USize, columns: USize,
        plane: USize, l: &AkLandLayer, linear: &Array<F32,256>) -> USize {
        let mut count: USize = 1;
        if len(&l.pbr) == 49152 { count = 4; }
        (*dst)[1+l.channel] = cast<U32>(l.repeats) | (cast<U32>(plane)<<8) | (cast<U32>(count)<<16);
        for i in 0..count {
            let mut origin: USize = (1+grid+(plane+i)/columns*141)*pitch+((plane+i)%columns)*196;
            let side: USize = plan.side[l.channel*4+i];
            if plan.hd {
                origin = plan.origin[l.channel*4+i];
                let at: USize = 40+2*(plane+i);
                (*dst)[at] = cast<U32>((origin/pitch)*65536+origin%pitch);
                (*dst)[at+1] = cast<U32>(side);
                if i == 0 && ak_land_hd_code(l) != 0 { (*dst)[at+1] = (*dst)[at+1] | 65536; }
            }
            // A PBR layer often has no emission map. Its RGB payload is all
            // zero, so the zero-initialized atlas and its mip levels already match.
            if i == 3 && plan.hd && ak_land_hd_code(l) != 0 {
                let mut empty: Bool = true;
                if side == 128 {
                    for j in 32768..49152 {
                        if (l.pbr[j]&0xffffff) != 0 { empty = false; break; }
                    }
                } else {
                    let src: USize = 16385+ak_land_hd_count(ak_land_hd_code(l),3);
                    for j in 0..side*side {
                        if (l.pixels[src+j]&0xffffff) != 0 { empty = false; break; }
                    }
                }
                if empty {
                    (*dst)[41+2*plane] = (*dst)[41+2*plane] | 131072;
                    continue;
                }
            }
            if side > 128 {
                let first: USize = 16385+ak_land_hd_count(ak_land_hd_code(l),i);
                ak_land_detail_plane(dst,pitch,origin,&l.pixels,first,side,linear,i == 1 || i == 2,i == 1);
            } else if i == 0 { ak_land_detail_plane(dst,pitch,origin,&l.pixels,0,128,linear,false,false); }
            else { ak_land_detail_plane(dst,pitch,origin,&l.pbr,(i-1)*16384,128,linear,i != 3,i == 1); }
        }
        return plane+count;
    }

    record AkGroundPixel repr(C) { color: U32; normal: U32; packed: U32; glow: U32; }
    fn ak_mesh_land_pixel(l: &AkLandLayer, x: USize, z: USize) -> AkGroundPixel {
        let at: USize = ((z*l.repeats/4)%128)*128+(x*l.repeats/4)%128;
        let tex: U32 = l.pixels[at] | U32(0xff000000);
        if len(&l.pbr) != 49152 { return AkGroundPixel(tex,0,0,0); }
        return AkGroundPixel(tex,l.pbr[at] | U32(0xff000000),l.pbr[at+16384] | U32(0xff000000),l.pbr[at+32768] | U32(0xff000000));
    }

    // The initial bake and incremental brush updates must sample identical
    // coverage, including secondary mask banks and partial PBR coverage.
    fn ak_land_composite(t: &AkTerrain, source: &AkTerrain, base: AkVec3, linear: &Array<F32,256>,
        side: USize, i: USize, pbr: Bool) -> AkGroundPixel {
        let grid: USize = t.cells+1;
        let mut out_: AkGroundPixel = zero<AkGroundPixel>();
        let x: USize = i%side;
        let z: USize = i/side;
        let mut w: AkVec3 = zero<AkVec3>();
        if len(&t.paint) != 0 {
            if side == grid { w = ak_mesh_land_weights(t.paint[i]); }
            else {
                let u: F32 = cast<F32>(x*t.cells)/512.0; let v: F32 = cast<F32>(z*t.cells)/512.0;
                let a: USize = cast<USize>(ak_geo_min_scalar(floor(u),cast<F32>(t.cells-1)));
                let b: USize = cast<USize>(ak_geo_min_scalar(floor(v),cast<F32>(t.cells-1)));
                let k: USize = a+b*grid;
                let dx: F32 = u-cast<F32>(a); let dz: F32 = v-cast<F32>(b);
                let top: AkVec3 = ak_geo_add(ak_geo_scale(ak_mesh_land_weights(t.paint[k]),1.0-dx),ak_geo_scale(ak_mesh_land_weights(t.paint[k+1]),dx));
                let bottom: AkVec3 = ak_geo_add(ak_geo_scale(ak_mesh_land_weights(t.paint[k+grid]),1.0-dx),ak_geo_scale(ak_mesh_land_weights(t.paint[k+grid+1]),dx));
                w = ak_geo_add(ak_geo_scale(top,1.0-dz),ak_geo_scale(bottom,dz));
            }
        }
        let grain: F32 = ak_shader_hash(cast<I32>(x%(side-1)),cast<I32>(z%(side-1)),t.seed)-0.5;
        let mut colors: Array<AkVec3,4> = array<Array<AkVec3,4>>(base,
            ak_geo_scale(AkVec3(0.31,0.294,0.275),1.0+grain*0.42),
            ak_geo_scale(AkVec3(0.69,0.48,0.26),1.0+grain*0.16),
            ak_geo_scale(AkVec3(0.82,0.89,0.96),1.0+grain*0.06));
        let mut weights: Array<F32,4> = array<Array<F32,4>>(ak_math_saturate(1.0-w.x-w.y-w.z),w.x,w.y,w.z);
        let mut remain: F32 = 1.0;
        let mut c: AkVec3 = zero<AkVec3>();
        let mut norm: AkVec3 = zero<AkVec3>(); let mut orm: AkVec3 = zero<AkVec3>(); let mut emit: AkVec3 = zero<AkVec3>();
        let mut filled: F32 = 0.0;
        for j in 0..len(&t.layers) {
            let l: &AkLandLayer = &t.layers[j];
            if l.channel >= 4 { remain = remain-ak_soil_weight(l,t.cells,x,z); }
        }
        remain = ak_math_saturate(remain);
        for j in 0..len(&t.layers) {
            let l: &AkLandLayer = &t.layers[j];
            let mut mix_: F32 = 0.0;
            if l.channel < 4 { mix_ = remain*weights[l.channel]; weights[l.channel] = 0.0; }
            else { mix_ = ak_soil_weight(l,t.cells,x,z); }
            if mix_ <= 0.0 { continue; }
            let mut sample: AkGroundPixel = zero<AkGroundPixel>();
            if j < len(&source.layers) { sample = ak_mesh_land_pixel(&source.layers[j],x,z); }
            else { sample = ak_mesh_land_pixel(l,x,z); }
            c = ak_geo_add(c,ak_geo_scale(ak_texture_unpack(sample.color,linear).color,mix_));
            if sample.normal == 0 { continue; }
            filled = filled+mix_;
            norm = ak_geo_add(norm,ak_geo_scale(ak_texture_raw_pixel(sample.normal).color,mix_));
            orm = ak_geo_add(orm,ak_geo_scale(ak_texture_raw_pixel(sample.packed).color,mix_));
            emit = ak_geo_add(emit,ak_geo_scale(ak_texture_unpack(sample.glow,linear).color,mix_));
        }
        for j in 0..4 { c = ak_geo_add(c,ak_geo_scale(colors[j],weights[j]*remain)); }
        if pbr {
            norm = ak_geo_add(norm,ak_geo_scale(AkVec3(0.5,0.5,1.0),1.0-filled));
            orm = ak_geo_add(orm,ak_geo_scale(AkVec3(1.0,0.84,0.0),1.0-filled));
            out_.normal = U32(0xff000000) | ak_soil_pack(norm,true);
            out_.packed = U32(0xff000000) | ak_soil_pack(orm,true);
            out_.glow = U32(0xff000000) | ak_soil_pack(emit,false);
        }
        out_.color = U32(0xff000000) | ak_texture_srgb(c.x) | (ak_texture_srgb(c.y) << 8) | (ak_texture_srgb(c.z) << 16);
        return out_;
    }

    // Streamed tiles own the stitched masks. All tiles in a strip read the
    // same authored colour/PBR planes. The graph can append mask layers.
    fn ak_mesh_land_channels(t: &AkTerrain, source: &AkTerrain, base: AkVec3, linear: &Array<F32,256>) -> AkGroundImages {
        if t.cells == 0 || (len(&t.paint) == 0 && len(&t.layers) == 0) { return zero<AkGroundImages>(); }
        let grid: USize = t.cells+1;
        if len(&t.paint) != 0 && len(&t.paint) != grid*grid { return zero<AkGroundImages>(); }
        let mut side: USize = grid;
        if len(&t.layers) != 0 { side = 513; }
        let pbr: Bool = ak_land_has_pbr(source) || ak_land_has_pbr(t);
        let mut normals: Buffer<U32> = buffer<U32>(0);
        let mut packed: Buffer<U32> = buffer<U32>(0);
        let mut glow: Buffer<U32> = buffer<U32>(0);
        if pbr {
            resize(&mut normals,side*side); resize(&mut packed,side*side); resize(&mut glow,side*side);
        }
        let mut pixels: Buffer<U32> = buffer<U32>(side*side);
        for i in 0..len(&pixels) {
            let sample: AkGroundPixel = ak_land_composite(t,source,base,linear,side,i,pbr);
            pixels[i] = sample.color;
            if pbr {
                normals[i] = sample.normal;
                packed[i] = sample.packed;
                glow[i] = sample.glow;
            }
        }
        let detail: AkTexture = ak_land_detail_atlas(t,source,base,linear);
        let tex: AkTexture = ak_texture_build(AkImage(side,side,move pixels,true),linear);
        if pbr {
            let n: AkTexture = ak_texture_build_mode(AkImage(side,side,move normals,true),linear,true);
            let mr: AkTexture = ak_texture_build_mode(AkImage(side,side,move packed,true),linear,true);
            let em: AkTexture = ak_texture_build(AkImage(side,side,move glow,true),linear);
            return AkGroundImages(move tex,move n,move mr,move em,true,move detail);
        }
        let mut maps: AkGroundImages = zero<AkGroundImages>();
        maps.tex = move tex; maps.detail = move detail;
        return move maps;
    }

    fn ak_mesh_land_publish(lib: &mut AkMeshLibrary, maps: AkGroundImages, reuse: USize) -> USize {
        if len(&maps.tex.levels) == 0 { return 0; }
        let mut index: USize = reuse;
        if index == 0 {
            index = len(&lib.textures); push(&mut lib.textures,move maps.tex);
        } else { lib.textures[index] = move maps.tex; }
        if maps.pbr {
            if reuse == 0 {
                push(&mut lib.textures,move maps.n); push(&mut lib.textures,move maps.mr); push(&mut lib.textures,move maps.em);
                push(&mut lib.soil_maps,index);
            } else {
                lib.textures[index+1] = move maps.n; lib.textures[index+2] = move maps.mr; lib.textures[index+3] = move maps.em;
            }
        }
        if len(&maps.detail.levels) != 0 {
            if len(&lib.soil_details) <= index { resize(&mut lib.soil_details,index+1); }
            let slot: USize = lib.soil_details[index].image;
            if slot == 0 {
                lib.soil_details[index].image = len(&lib.textures);
                push(&mut lib.textures,move maps.detail);
            } else { lib.textures[slot] = move maps.detail; }
            lib.soil_details[index].active = true;
        } else if index < len(&lib.soil_details) { lib.soil_details[index].active = false; }
        return index;
    }

    // A Base Color map with no texel reaching the cutout threshold would
    // discard the entire ground. Keep intentional holes and sprite alpha intact.
    fn ak_mesh_land_opaque(lib: &mut AkMeshLibrary, slot: USize) -> Unit {
        if slot >= len(&lib.bindings) { return; }
        let binding: AkMeshBinding = lib.bindings[slot];
        if binding.mesh == 0 || binding.material >= len(&lib.materials) { return; }
        let mut mat: AkMeshMaterial = lib.materials[binding.material];
        let image: USize = mat.texture.index;
        if image == 0 || image >= len(&lib.textures) || len(&lib.textures[image].levels) == 0 || mat.surface.blend { return; }
        let top: AkTextureLevel = lib.textures[image].levels[0];
        let n: USize = top.width*top.height;
        if n == 0 || n > len(&lib.textures[image].pixels) { return; }
        for i in 0..n { if (lib.textures[image].pixels[i]>>24) >= 128 { return; } }
        let mut pixels: Buffer<U32> = buffer<U32>(n);
        for i in 0..n { pixels[i] = lib.textures[image].pixels[i] | U32(0xff000000); }
        let texture: AkTexture = ak_texture_build(AkImage(top.width,top.height,move pixels,true),&lib.linear);
        mat.texture.index = len(&lib.textures);
        push(&mut lib.textures,move texture);
        lib.bindings[slot].material = len(&lib.materials);
        push(&mut lib.materials,mat);
    }

    fn ak_mesh_land_material(lib: &mut AkMeshLibrary, binding: AkMeshBinding, texture: USize) -> Unit {
        if texture == 0 || binding.material == 0 { return; }
        let mut detail: USize = 0;
        if texture < len(&lib.soil_details) && lib.soil_details[texture].active { detail = lib.soil_details[texture].image; }
        let m: &mut AkMeshMaterial = &mut lib.materials[binding.material];
        m.land_detail = detail;
        m.diffuse = AkVec3(1.0,1.0,1.0);
        m.texture = AkTextureMap(texture,1.0,1.0,0.0,0.0,true);
        for j in 0..len(&lib.soil_maps) {
            if lib.soil_maps[j] != texture { continue; }
            m.maps.images = array<Array<USize,4>>(texture+1,texture+2,texture+2,texture+3);
            m.maps.clamp_mask = 15; m.maps.normal_scale = 1.0; m.maps.occlusion = 1.0;
            m.surface.roughness = 1.0; m.surface.metallic = 1.0;
            m.surface.emission = AkVec3(1.0,1.0,1.0);
        }
    }

    fn ak_terrain_vertex(t: &AkTerrain, x: USize, z: USize) -> AkMeshVertex {
        let p: AkVec3 = ak_terrain_at(t,x,z);
        let mut l: USize = x;
        let mut r: USize = x;
        let mut a: USize = z;
        let mut b: USize = z;
        if x > 0 { l = x-1; }
        if x < t.cells { r = x+1; }
        if z > 0 { a = z-1; }
        if z < t.cells { b = z+1; }
        let dx: AkVec3 = ak_geo_subtract(ak_terrain_at(t,r,z),ak_terrain_at(t,l,z));
        let dz: AkVec3 = ak_geo_subtract(ak_terrain_at(t,x,b),ak_terrain_at(t,x,a));
        let n: AkVec3 = ak_geo_normalize(ak_geo_cross(dz,dx),AkVec3(0.0,1.0,0.0));
        return ak_terrain_point_vertex(t,x,z,p,n,ak_tile_mapping(t));
    }

    fn ak_tile_mapping(t: &AkTerrain) -> USize {
        if len(&t.layers) != 0 { return 2; }
        if len(&t.paint) != 0 { return 1; }
        return 0;
    }

    fn ak_terrain_point_vertex(t: &AkTerrain, x: USize, z: USize, p: AkVec3, n: AkVec3, mapping: USize) -> AkMeshVertex {
        let side: USize = t.cells+1;
        let mut u: F32 = cast<F32>(x)/cast<F32>(t.cells);
        let mut v: F32 = cast<F32>(z)/cast<F32>(t.cells);
        if mapping == 2 { u = (u*512.0+0.5)/513.0; v = (v*512.0+0.5)/513.0; }
        else if mapping == 1 { u = (cast<F32>(x)+0.5)/cast<F32>(side); v = (cast<F32>(z)+0.5)/cast<F32>(side); }
        return AkMeshVertex(p,n,u,1.0-v);
    }

    // Authoring uses a single (cells+1)^2 field. A draw tile covers at most
    // 256x256 cells, an independently culled shadow block covers 32x32.
    // Cache the upper three levels. Finer nodes use the local height samples.
    fn ak_tile_end(x: USize, width: USize, n: USize) -> USize {
        if x+width < n { return x+width; }
        return n;
    }

    fn ak_tile_measure(nodes: &mut Buffer<AkTileMetric>, t: &AkTerrain, x: USize, z: USize,
        width: USize, key: USize) -> AkTileMetric {
        let r: USize = ak_tile_end(x,width,t.cells);
        let b: USize = ak_tile_end(z,width,t.cells);
        let side: USize = t.cells+1;
        let mut metric: AkTileMetric = AkTileMetric(32768.0,-32768.0,0.0);
        if width == 8 {
            for j in z..b+1 {
                let row: USize = j*side;
                for i in x..r+1 {
                    let h: F32 = t.heights[row+i];
                    if h < metric.low { metric.low = h; }
                    if h > metric.high { metric.high = h; }
                }
            }
        } else {
            let half: USize = width/2;
            for k in 0..4 {
                let u: USize = x+(k%2)*half;
                let v: USize = z+(k/2)*half;
                if u >= r || v >= b { continue; }
                let part: AkTileMetric = ak_tile_measure(nodes,t,u,v,half,key*4+1+k);
                metric.low = ak_geo_min_scalar(metric.low,part.low);
                metric.high = ak_geo_max_scalar(metric.high,part.high);
            }
        }
        if metric.low != metric.high { metric.error = ak_mesh_grid_error(&t.heights,z*side+x,side,r-x,b-z,false); }
        (*nodes)[key] = metric;
        return metric;
    }

    // Choose the finest persistent spacing from the measured relief of 8x8
    // pages. Never break ties by traversal order or by the position of the eye.
    // The three budgets allow at most 3, 12 and 48 extra leaves per page.
    record AkTileDetail repr(C) { four: F32; two: F32; one: F32; }

    fn ak_tile_threshold(bands: &Array<USize,16>, budget: USize) -> F32 {
        let mut count: USize = 0;
        let mut threshold: F32 = 8192.0;
        for j in 0..16 {
            count = count+(*bands)[15-j];
            if count > budget {
                if j == 0 { return 3.402823e38; }
                return threshold;
            }
            threshold = threshold*0.5;
        }
        return threshold;
    }

    // Keep a travel margin between the target radius and the first
    // topology change. Do not use the much larger distant LOD stride here.
    fn ak_tile_hop(view: AkTileView) -> F32 {
        if view.close_ <= 0.0 { return view.stride; }
        return ak_math_clamp(view.close_*0.12,1.0,6.0);
    }

    fn ak_tile_cut(leaves: &mut Buffer<U32>, t: &AkTerrain, nodes: &Buffer<AkTileMetric>, view: AkTileView, detail: AkTileDetail,
        x: USize, z: USize, width: USize, key: USize, parent: AkTileMetric) -> Unit {
        let r: USize = ak_tile_end(x,width,t.cells);
        let b: USize = ak_tile_end(z,width,t.cells);
        let side: USize = t.cells+1;
        let mut split: Bool = false;
        let guard: F32 = 1.733*ak_tile_hop(view);
        let outer: F32 = ak_geo_min_scalar(100.0,view.close_*1.5)+guard;
        if width > 1 {
            let mut metric: AkTileMetric = parent;
            if width >= 8 { metric = nodes[key]; }
            let dx: F32 = ak_math_clamp(view.x,cast<F32>(x),cast<F32>(r))-view.x;
            let dz: F32 = ak_math_clamp(view.z,cast<F32>(z),cast<F32>(b))-view.z;
            let dy: F32 = (ak_math_clamp(view.y,metric.low,metric.high)-view.y)*view.vertical;
            // The conservative distance covers camera travel until the next cut.
            // Keep the original projected-error path for close-up detail.
            let distance: F32 = sqrt(dx*dx+dz*dz+dy*dy);
            let dist: F32 = ak_geo_max_scalar(0.0,distance-1.733*view.stride);
            let mut weight: F32 = 0.0;
            if view.near_ > 0.0 { weight = ak_math_clamp(2.0-dist/view.near_,0.0,1.0); }
            let mut limit: F32 = dist*view.tolerance*(0.94-0.20*weight);
            let mut refine: Bool = dist+view.stride*1.1 < cast<F32>(width)*view.density*(1.0+weight*0.1);
            // Inside Terrain detail, preserve a camera-independent relief floor
            // even when the projected size test would discard a whole ridge.
            // Carry the page error through its children, testing their own
            // residuals only when the page qualifies for that spacing.
            if weight > 0.0 && metric.high > metric.low {
                let page: F32 = metric.error*view.vertical;
                if width > 8 || (width == 8 && page > detail.four) ||
                    (width == 4 && page > detail.two) || (width == 2 && page > detail.one) {
                    let excess: F32 = ak_geo_max_scalar(0.0,dist-view.near_);
                    let relief: F32 = (0.09375+cast<F32>(width)*0.01171875+0.025*excess)/weight;
                    if refine { limit = ak_geo_min_scalar(limit,relief); }
                    else { limit = relief; refine = true; }
                }
            }
            if view.close_ > 0.0 && distance <= outer {
                limit = 0.0;
                refine = true;
            }
            if refine && metric.high > metric.low {
                let mut error: F32 = metric.error;
                if width < 8 { error = ak_mesh_grid_error(&t.heights,z*side+x,side,r-x,b-z,false); }
                split = error*view.vertical > limit;
            }
            // A clipped single-cell strip has no interior fan pivot.
            if (r-x == 1 && b-z > 1) || (b-z == 1 && r-x > 1) { split = true; }
            if split {
                let half: USize = width/2;
                for k in 0..4 {
                    let u: USize = x+(k%2)*half;
                    let v: USize = z+(k/2)*half;
                    if u < r && v < b { ak_tile_cut(leaves,t,nodes,view,detail,u,v,half,key*4+1+k,metric); }
                }
                return;
            }
        }
        // Two otherwise unused leaf codes denote a unit cell with halves
        // or quarters. The cut itself includes all topology decisions.
        let mut code: USize = width;
        if view.close_ > 0.0 && r-x == 1 && b-z == 1 {
            let dx: F32 = ak_geo_max_scalar(0.0,abs(view.x-cast<F32>(x)-0.5)-0.5);
            let dz: F32 = ak_geo_max_scalar(0.0,abs(view.z-cast<F32>(z)-0.5)-0.5);
            if dx*dx+dz*dz <= outer*outer {
                let a: USize = z*side+x; let c: USize = a+side;
                let lo: F32 = ak_geo_min_scalar(ak_geo_min_scalar(t.heights[a],t.heights[a+1]),ak_geo_min_scalar(t.heights[c],t.heights[c+1]));
                let hi: F32 = ak_geo_max_scalar(ak_geo_max_scalar(t.heights[a],t.heights[a+1]),ak_geo_max_scalar(t.heights[c],t.heights[c+1]));
                let dy: F32 = (ak_math_clamp(view.y,lo,hi)-view.y)*view.vertical;
                let d2: F32 = dx*dx+dz*dz+dy*dy;
                let inner: F32 = ak_geo_min_scalar(52.0,view.close_)+guard;
                if hi > lo && d2 <= outer*outer {
                    code = 9;
                    if d2 <= inner*inner { code = 17; }
                }
            }
        }
        push(leaves,cast<U32>((z*side+x)*64+code));
    }

    // Direct access to one anchor per 8x8 page. Only allocate a fine page
    // when the adaptive cut actually reaches an intermediate sample.
    record AkCornerPage repr(C) { anchor: U32; offset: U32; }
    record AkTileIndex repr(C) { pages: Buffer<AkCornerPage>; fine: Buffer<U32>; used: USize; pitch: USize; }

    fn ak_tile_id(ids: &AkTileIndex, x: USize, z: USize) -> U32 {
        let page: AkCornerPage = ids.pages[(z/8)*ids.pitch+x/8];
        let k: USize = (z%8)*8+x%8;
        if k == 0 { return page.anchor; }
        if page.offset == 0 { return 0; }
        return ids.fine[cast<USize>(page.offset)+k-2];
    }

    // A symmetric derivative includes diagonal samples. Blend only the
    // gradient, never move surveyed heights or the cell used for grounding.
    fn ak_tile_vertex(t: &AkTerrain, x: USize, z: USize, mapping: USize) -> AkMeshVertex {
        if x == 0 || z == 0 || x == t.cells || z == t.cells {
            let v: AkMeshVertex = ak_terrain_vertex(t,x,z);
            return ak_terrain_point_vertex(t,x,z,v.position,v.normal,mapping);
        }
        let side: USize = t.cells+1;
        let k: USize = z*side+x;
        let nw: F32 = t.heights[k-side-1]; let ne: F32 = t.heights[k-side+1];
        let sw: F32 = t.heights[k+side-1]; let se: F32 = t.heights[k+side+1];
        let dx: F32 = (t.heights[k-1]-t.heights[k+1])*4.0+(nw-ne)+(sw-se);
        let dz: F32 = (t.heights[k-side]-t.heights[k+side])*4.0+(nw-sw)+(ne-se);
        let n: AkVec3 = ak_geo_normalize(AkVec3(dx,12.0*(t.span/cast<F32>(t.cells)),dz),AkVec3(0.0,1.0,0.0));
        return ak_terrain_point_vertex(t,x,z,ak_terrain_at(t,x,z),n,mapping);
    }

    fn ak_tile_corner(m: &mut AkMesh, ids: &mut AkTileIndex, t: &AkTerrain, x: USize, z: USize) -> Unit {
        let p: USize = (z/8)*ids.pitch+x/8;
        let k: USize = (z%8)*8+x%8;
        let next: U32 = cast<U32>(len(&m.vertices)+1);
        if k == 0 {
            if ids.pages[p].anchor != 0 { return; }
            ids.pages[p].anchor = next;
        } else {
            let mut offset: USize = cast<USize>(ids.pages[p].offset);
            if offset == 0 {
                offset = ids.used+1;
                ids.pages[p].offset = cast<U32>(offset);
                ids.used = ids.used+63;
                if ids.used > len(&ids.fine) {
                    let n: USize = ids.used+len(&ids.fine)/2+65535;
                    resize(&mut ids.fine,n);
                }
            }
            if ids.fine[offset+k-2] != 0 { return; }
            ids.fine[offset+k-2] = next;
        }
        let mapping: USize = m.tiles.view.mapping;
        push(&mut m.vertices,ak_tile_vertex(t,x,z,mapping));
    }

    // A small quarter-cell lattice shared across draw tiles. Each side
    // uses the coarser of its two neighbours, including the regular cut.
    record AkTileSubgrid repr(C) {
        x: USize; z: USize; pitch: USize; level: Buffer<U32>; points: Buffer<U32>;
    }

    // Cubic Hermite departure from a straight edge. Limit each edge
    // independently so a flat terrace cannot be pulled past its endpoints.
    fn ak_tile_curve(a: F32, b: F32, sa: F32, sb: F32, u: F32) -> F32 {
        let d: F32 = b-a;
        let bend: F32 = u*(1.0-u)*((sa-d)*(1.0-u)+(d-sb)*u);
        let lo: F32 = -u*d; let hi: F32 = (1.0-u)*d;
        return ak_math_clamp(bend,ak_geo_min_scalar(lo,hi),ak_geo_max_scalar(lo,hi));
    }

    fn ak_tile_subdivide(m: &mut AkMesh, ids: &AkTileIndex, grid: &mut AkTileSubgrid,
        t: &AkTerrain, x: USize, z: USize) -> Unit {
        let k: USize = (z-grid.z+1)*grid.pitch+(x-grid.x+1);
        let quarters: Bool = grid.level[k] == 17;
        let sides: Array<U32,4> = array<Array<U32,4>>(grid.level[k-1],grid.level[k+grid.pitch],grid.level[k+1],grid.level[k-grid.pitch]);
        let mut id: Array<U32,25> = zero<Array<U32,25>>();
        id[0] = ak_tile_id(ids,x,z)-1; id[4] = ak_tile_id(ids,x+1,z)-1;
        id[20] = ak_tile_id(ids,x,z+1)-1; id[24] = ak_tile_id(ids,x+1,z+1)-1;
        let a: AkMeshVertex = m.vertices[cast<USize>(id[0])]; let b: AkMeshVertex = m.vertices[cast<USize>(id[4])];
        let c: AkMeshVertex = m.vertices[cast<USize>(id[20])]; let d: AkMeshVertex = m.vertices[cast<USize>(id[24])];
        let ha: F32 = a.position.y; let hb: F32 = b.position.y; let hc: F32 = c.position.y; let hd: F32 = d.position.y;
        let lo: F32 = ak_geo_min_scalar(ak_geo_min_scalar(ha,hb),ak_geo_min_scalar(hc,hd));
        let hi: F32 = ak_geo_max_scalar(ak_geo_max_scalar(ha,hb),ak_geo_max_scalar(hc,hd));
        let cell: F32 = t.span/cast<F32>(t.cells);
        let limit: F32 = ak_geo_min_scalar(0.08,cell*0.12);
        let na: AkVec3 = ak_geo_scale(a.normal,-cell/ak_geo_max_scalar(a.normal.y,0.00001));
        let nb: AkVec3 = ak_geo_scale(b.normal,-cell/ak_geo_max_scalar(b.normal.y,0.00001));
        let nc: AkVec3 = ak_geo_scale(c.normal,-cell/ak_geo_max_scalar(c.normal.y,0.00001));
        let nd: AkVec3 = ak_geo_scale(d.normal,-cell/ak_geo_max_scalar(d.normal.y,0.00001));
        for j in 0..5 {
            for i in 0..5 {
                if i%4 == 0 && j%4 == 0 { continue; }
                let odd: Bool = i%2 != 0 || j%2 != 0;
                if odd && !quarters { continue; }
                // No middle spoke on a side next to an unsplit cell.
                if (i == 1 && j == 2 && sides[0] == 0) || (j == 3 && i == 2 && sides[1] == 0) ||
                    (i == 3 && j == 2 && sides[2] == 0) || (j == 1 && i == 2 && sides[3] == 0) { continue; }
                let mut need: U32 = 9;
                if odd { need = 17; }
                if (i == 0 && sides[0] < need) || (j == 4 && sides[1] < need) ||
                    (i == 4 && sides[2] < need) || (j == 0 && sides[3] < need) { continue; }
                let p: USize = ((z-grid.z)*4+j)*grid.pitch*4+(x-grid.x)*4+i;
                let slot: USize = j*5+i;
                if grid.points[p] != 0 { id[slot] = grid.points[p]-1; continue; }
                let u: F32 = cast<F32>(i)*0.25; let v: F32 = cast<F32>(j)*0.25;
                let top: F32 = (1.0-u)*ha+u*hb+ak_tile_curve(ha,hb,na.x,nb.x,u);
                let bottom: F32 = (1.0-u)*hc+u*hd+ak_tile_curve(hc,hd,nc.x,nd.x,u);
                let h: F32 = (1.0-v)*top+v*bottom+(1.0-u)*ak_tile_curve(ha,hc,na.z,nc.z,v)+u*ak_tile_curve(hb,hd,nb.z,nd.z,v);
                let mut base: F32 = ha+u*(hb-ha)+v*(hc-ha);
                if i+j > 4 { base = hd+(u-1.0)*(hd-hc)+(v-1.0)*(hd-hb); }
                let y: F32 = ak_math_clamp(ak_math_clamp(h,base-limit,base+limit),lo,hi);
                let pos: AkVec3 = AkVec3((1.0-u)*a.position.x+u*b.position.x,y,(1.0-v)*a.position.z+v*c.position.z);
                let n0: AkVec3 = ak_geo_add(ak_geo_scale(a.normal,1.0-u),ak_geo_scale(b.normal,u));
                let n1: AkVec3 = ak_geo_add(ak_geo_scale(c.normal,1.0-u),ak_geo_scale(d.normal,u));
                let n: AkVec3 = ak_geo_normalize(ak_geo_add(ak_geo_scale(n0,1.0-v),ak_geo_scale(n1,v)),AkVec3(0.0,1.0,0.0));
                id[slot] = cast<U32>(len(&m.vertices));
                grid.points[p] = id[slot]+1;
                push(&mut m.vertices,AkMeshVertex(pos,n,(1.0-u)*a.u+u*b.u,(1.0-v)*a.v+v*c.v));
            }
        }
        // Bisect each spoke of the centre fan at 4x. A shared edge only
        // receives its extra point when both cells request that level.
        let corners: Array<USize,5> = array<Array<USize,5>>(0,20,24,4,0);
        for j in 0..4 {
            let start: USize = corners[j]; let end: USize = corners[j+1];
            let mut count: USize = 1;
            if sides[j] != 0 { count = 2; }
            for i in 0..count {
                let l: USize = ((count-i)*start+i*end)/count;
                let r: USize = ((count-i-1)*start+(i+1)*end)/count;
                if !quarters { ak_mesh_triangle(m,id[12],id[l],id[r]); continue; }
                let left: U32 = id[(12+l)/2]; let right: U32 = id[(12+r)/2];
                ak_mesh_triangle(m,id[12],left,right);
                if sides[j] == 17 {
                    let mid: U32 = id[(l+r)/2];
                    ak_mesh_triangle(m,left,id[l],mid);
                    ak_mesh_triangle(m,left,mid,right);
                    ak_mesh_triangle(m,right,mid,id[r]);
                } else {
                    ak_mesh_triangle(m,left,id[l],right);
                    ak_mesh_triangle(m,right,id[l],id[r]);
                }
            }
        }
    }

    // Register all corners before triangulation so that the two sides of
    // each seam share exactly the same indices, even across tile boundaries.
    fn ak_tile_faces(m: &mut AkMesh, ids: &AkTileIndex, t: &AkTerrain, code: U32) -> Unit {
        let side: USize = t.cells+1;
        let a: USize = cast<USize>(code)/64;
        let width: USize = cast<USize>(code)%64;
        let x: USize = a%side; let z: USize = a/side;
        let r: USize = ak_tile_end(x,width,t.cells);
        let b: USize = ak_tile_end(z,width,t.cells);
        let w: USize = r-x; let h: USize = b-z;
        let nw: U32 = ak_tile_id(ids,x,z)-1;
        let sw: U32 = ak_tile_id(ids,x,b)-1;
        let ne: U32 = ak_tile_id(ids,r,z)-1;
        let se: U32 = ak_tile_id(ids,r,b)-1;
        let mut seam: Bool = false;
        // A dyadic neighbour must introduce the midpoint before any finer
        // edge samples. Partial outer cells have no such alignment guarantee.
        if width > 1 && w == width && h == width {
            let cx: USize = x+w/2; let cz: USize = z+h/2;
            seam = ak_tile_id(ids,x,cz) != 0 || ak_tile_id(ids,r,cz) != 0 ||
                ak_tile_id(ids,cx,z) != 0 || ak_tile_id(ids,cx,b) != 0;
        } else if width > 1 {
            for j in z+1..b { if ak_tile_id(ids,x,j) != 0 || ak_tile_id(ids,r,j) != 0 { seam = true; break; } }
            for i in x+1..r { if ak_tile_id(ids,i,z) != 0 || ak_tile_id(ids,i,b) != 0 { seam = true; break; } }
        }
        if !seam {
            ak_mesh_triangle(m,nw,sw,ne);
            ak_mesh_triangle(m,ne,sw,se);
            return;
        }
        let pivot: U32 = cast<U32>(len(&m.vertices));
        let mapping: USize = m.tiles.view.mapping;
        push(&mut m.vertices,ak_tile_vertex(t,x+w/2,z+(h+1)/2,mapping));
        let mut last: U32 = nw;
        for k in 0..4 {
            let mut count: USize = h;
            if k%2 == 1 { count = w; }
            for i in 1..count+1 {
                let mut id: U32 = 0;
                if k == 0 { id = ak_tile_id(ids,x,z+i); }
                if k == 1 { id = ak_tile_id(ids,x+i,b); }
                if k == 2 { id = ak_tile_id(ids,r,b-i); }
                if k == 3 { id = ak_tile_id(ids,r-i,z); }
                if id == 0 { continue; }
                ak_mesh_triangle(m,pivot,last,id-1);
                last = id-1;
            }
        }
    }

    fn ak_tile_view(t: &AkTerrain, eye: AkVec3, scale: AkVec3, policy: AkGpuPolicy) -> AkTileView {
        let step: F32 = t.span/cast<F32>(t.cells);
        let pitch: F32 = step*ak_geo_min_scalar(abs(scale.x),abs(scale.z));
        if !(pitch > 0.0) || !ak_geo_vec_finite(eye) { return zero<AkTileView>(); }
        let mut radius: F32 = 50.0; let mut error: F32 = 1.5;
        if policy.lod_override { error = policy.error_px; }
        if policy.terrain_override {
            radius = policy.terrain_range;
            if policy.terrain_error_px >= 0.0 { error = policy.terrain_error_px; }
        }
        return AkTileView((eye.x+t.span*0.5)/step,eye.y,(eye.z+t.span*0.5)/step,
            abs(scale.y)/pitch,radius/pitch,error/1080.0,ak_math_clamp(88.0/(1.0+error*0.45),44.0,84.0),
            ak_math_clamp(radius/(pitch*12.0),16.0,48.0),ak_geo_min_scalar(radius,50.0)/pitch,ak_tile_mapping(t));
    }

    fn ak_tile_matches(old: AkTileView, view: AkTileView) -> Bool {
        let delta: F32 = ak_geo_max_scalar(abs(view.x-old.x),abs(view.z-old.z));
        let hop: F32 = ak_tile_hop(view);
        return delta < hop && abs(view.y-old.y)*view.vertical < hop && view.close_ == old.close_ &&
            view.vertical == old.vertical && view.near_ == old.near_ && view.tolerance == old.tolerance &&
            view.mapping == old.mapping;
    }

    // If every page is in range and projected error can no longer add
    // detail, a pan or orbit cannot change any split. Bound the screen test
    // for the sparsest map (density x3.72, tolerance x0.72) and every page.
    fn ak_tile_stable(view: AkTileView, cells: F32, box_: AkAabb) -> Bool {
        if view.near_ < cells*0.5 { return false; }
        let x: F32 = abs(view.x-cells*0.5);
        let z: F32 = abs(view.z-cells*0.5);
        let y: F32 = ak_geo_max_scalar(abs(view.y-box_.minimum.y),abs(view.y-box_.maximum.y))*view.vertical;
        let fx: F32 = x+cells*0.5; let fz: F32 = z+cells*0.5;
        if fx*fx+fz*fz+y*y > view.near_*view.near_ { return false; }
        let dx: F32 = ak_geo_max_scalar(0.0,x-cells*0.5);
        let dz: F32 = ak_geo_max_scalar(0.0,z-cells*0.5);
        let dy: F32 = (ak_math_clamp(view.y,box_.minimum.y,box_.maximum.y)-view.y)*view.vertical;
        let dist: F32 = sqrt(dx*dx+dz*dz+dy*dy)-1.733*view.stride;
        // At widths 16 and 32 the relief limit is below half a cell.
        // At smaller widths the page budget can reject a fine split.
        if dist*view.tolerance*0.72*0.74 >= 0.5 { return dist >= 8.0*view.density*4.1; }
        return dist >= 32.0*view.density*4.1;
    }

    // Preserve the old travel stride above or outside the map. Neither
    // cut can contain any subcells if both eyes clear this padded box.
    fn ak_tile_outside(view: AkTileView, cells: F32, box_: AkAabb) -> Bool {
        let pad: F32 = ak_geo_min_scalar(100.0,view.close_*1.5)+1.733*ak_tile_hop(view);
        return view.x < -pad || view.z < -pad || view.x > cells+pad || view.z > cells+pad ||
            abs(view.y-ak_math_clamp(view.y,box_.minimum.y,box_.maximum.y))*view.vertical > pad;
    }

    fn ak_tile_reuse(m: &mut AkMesh, t: &AkTerrain, view: AkTileView) -> Bool {
        let old: AkTileView = m.tiles.view;
        if ak_tile_matches(old,view) { return true; }
        if old.close_ != view.close_ || old.near_ != view.near_ || old.vertical != view.vertical || old.tolerance != view.tolerance ||
            old.mapping != view.mapping { return false; }
        let cells: F32 = cast<F32>(t.cells);
        if abs(view.x-old.x) < view.stride && abs(view.z-old.z) < view.stride &&
            abs(view.y-old.y)*view.vertical < view.stride && ak_tile_outside(old,cells,m.bounds) &&
            ak_tile_outside(view,cells,m.bounds) { return true; }
        if !ak_tile_stable(old,cells,m.bounds) || !ak_tile_stable(view,cells,m.bounds) { return false; }
        m.tiles.view = view;
        return true;
    }

    fn ak_tile_mesh(m: &mut AkMesh, t: &AkTerrain, eye: AkVec3, scale: AkVec3, policy: AkGpuPolicy) -> Bool {
        let view: AkTileView = ak_tile_view(t,eye,scale,policy);
        if view.stride == 0.0 || (len(&m.tiles.nodes) != 0 && ak_tile_reuse(m,t,view)) { return false; }
        m.tiles.pending = 0;
        if view.mapping != m.tiles.view.mapping { resize(&mut m.tiles.cut,0); }
        return ak_tile_build(m,t,view);
    }

    // The renderer and authoring tools only see complete cuts. A worker owns
    // immutable samples and a separate tree, returned through a one-slot mailbox.
    fn ak_tile_worker(src: AkTileSnapshot, prior: Buffer<U32>, cells: USize, span: F32,
        view: AkTileView, out_: Sender<AkTileResult>) -> Bool guarantees(ThreadSafe) {
        let mut input: AkTileSnapshot = move src;
        let mut t: AkTerrain = zero<AkTerrain>();
        t.cells = cells; t.span = span; t.heights = move input.heights;
        let mut m: AkMesh = zero<AkMesh>();
        m.tiles.nodes = move input.nodes; m.tiles.cut = move prior;
        let mut result: AkTileResult = zero<AkTileResult>();
        result.changed = ak_tile_build(&mut m,&t,view);
        result.view = view; result.cut = move m.tiles.cut;
        result.source.heights = move t.heights; result.source.nodes = move m.tiles.nodes;
        result.vertices = move m.vertices; result.indices = move m.indices;
        result.patches = move m.patches; result.blocks = move m.blocks; result.bounds = m.bounds;
        return send(&out_,move result);
    }

    fn ak_tile_stream(m: &mut AkMesh, t: &AkTerrain, eye: AkVec3, scale: AkVec3,
        policy: AkGpuPolicy, workers: &AkFrameWorkers, lane: &mut AkTileLane) -> Bool {
        if len(&lane.flight) != 0 && m.tiles.pending != lane.serial { lane.flight = buffer<AkTileFlight>(0); }
        if t.cells < 1024 || workers.serial || len(&workers.pool) == 0 {
            lane.flight = buffer<AkTileFlight>(0);
            m.tiles.pending = 0;
            return ak_tile_mesh(m,t,eye,scale,policy);
        }
        let view: AkTileView = ak_tile_view(t,eye,scale,policy);
        if view.stride == 0.0 { return false; }
        let mut changed: Bool = false;
        if len(&lane.flight) != 0 {
            let status: U32 = task_status(&lane.flight[0].task);
            let mut product: AkTileResult = zero<AkTileResult>();
            if !try_receive(&lane.flight[0].input,&mut product) {
                if status < 2 { return false; }
                lane.flight = buffer<AkTileFlight>(0);
                return ak_tile_mesh(m,t,eye,scale,policy);
            }
            lane.flight = buffer<AkTileFlight>(0);
            m.tiles.pending = 0;
            m.tiles.source = move product.source;
            // Ignore a stale cut after a teleport or a quality/profile change.
            // Small movements can use the new cut while its successor runs.
            let mut travel: F32 = 6.0*ak_tile_hop(view);
            if ak_tile_outside(product.view,cast<F32>(t.cells),m.bounds) && ak_tile_outside(view,cast<F32>(t.cells),m.bounds) {
                travel = 6.0*view.stride;
            }
            if product.view.mapping == view.mapping && product.view.near_ == view.near_ && product.view.close_ == view.close_ &&
                product.view.vertical == view.vertical && product.view.tolerance == view.tolerance &&
                ((abs(product.view.x-view.x) < travel && abs(product.view.z-view.z) < travel &&
                abs(product.view.y-view.y)*view.vertical < travel) ||
                (ak_tile_stable(product.view,cast<F32>(t.cells),m.bounds) && ak_tile_stable(view,cast<F32>(t.cells),m.bounds))) {
                m.tiles.view = product.view;
                m.tiles.cut = move product.cut;
                if product.changed {
                    m.vertices = move product.vertices; m.indices = move product.indices;
                    m.patches = move product.patches; m.blocks = move product.blocks;
                    m.bounds = product.bounds; changed = true;
                }
            }
        }
        if ak_tile_reuse(m,t,view) { return changed; }
        let mut src: AkTileSnapshot = move m.tiles.source;
        m.tiles.source = zero<AkTileSnapshot>();
        if len(&src.heights) != len(&t.heights) {
            let n: USize = len(&t.heights);
            resize(&mut src.heights,n);
            for k in 0..n/16 {
                let row: Simd<F32,16> = simd_load(&t.heights,k*16);
                simd_store(&mut src.heights,k*16,row);
            }
            for k in (n/16*16)..n { src.heights[k] = t.heights[k]; }
            resize(&mut src.nodes,len(&m.tiles.nodes));
            for k in 0..len(&src.nodes) { src.nodes[k] = m.tiles.nodes[k]; }
        }
        let output: Sender<AkTileResult> = channel<AkTileResult>(1);
        let input: Receiver<AkTileResult> = channel_receiver(&output);
        if view.mapping != m.tiles.view.mapping { resize(&mut m.tiles.cut,0); }
        let prior: Buffer<U32> = move m.tiles.cut;
        m.tiles.cut = buffer<U32>(0);
        let task: Task<Bool> = spawn(&workers.pool[0],ak_tile_worker,move src,move prior,t.cells,t.span,view,move output);
        lane.serial = wrapping_add(lane.serial,U64(1));
        if lane.serial == 0 { lane.serial = 1; }
        m.tiles.pending = lane.serial;
        push(&mut lane.flight,AkTileFlight(move input,move task));
        return changed;
    }

    // Update the shared sample rows on both sides of a block boundary. Keep
    // the current camera cut as the starting view after sculpt and undo.
    fn ak_tile_revise(m: &mut AkMesh, t: &AkTerrain, x: USize, z: USize, w: USize, h: USize) -> Unit {
        // Discard any pending result before heights change, including undo/redo.
        m.tiles.pending = 0;
        let cached: Bool = len(&m.tiles.source.heights) == len(&t.heights) && len(&m.tiles.source.nodes) == len(&m.tiles.nodes);
        if cached {
            for j in z..z+h {
                let row: USize = j*(t.cells+1);
                for i in x..x+w { m.tiles.source.heights[row+i] = t.heights[row+i]; }
            }
        }
        let roots: USize = (t.cells+31)/32;
        let bias: USize = (roots*roots+2)/3;
        let mut left: USize = 0; let mut top: USize = 0;
        if x > 0 { left = (x-1)/32; }
        if z > 0 { top = (z-1)/32; }
        for j in top..(z+h+31)/32 {
            for i in left..(x+w+31)/32 {
                if i >= roots || j >= roots { continue; }
                let key: USize = bias+j*roots+i;
                ak_tile_measure(&mut m.tiles.nodes,t,i*32,j*32,32,key);
                if cached {
                    m.tiles.source.nodes[key] = m.tiles.nodes[key];
                    for k in key*4+1..key*4+5 { m.tiles.source.nodes[k] = m.tiles.nodes[k]; }
                    for k in key*16+5..key*16+21 { m.tiles.source.nodes[k] = m.tiles.nodes[k]; }
                }
            }
        }
        let view: AkTileView = m.tiles.view;
        resize(&mut m.tiles.cut,0);
        ak_tile_build(m,t,view);
    }

    fn ak_tile_build(m: &mut AkMesh, t: &AkTerrain, view: AkTileView) -> Bool {
        let side: USize = t.cells+1;
        m.tiles.view = view;
        let across: USize = (t.cells+255)/256;
        let roots: USize = (t.cells+31)/32;
        let fresh: Bool = len(&m.tiles.nodes) == 0;
        // Breadth-first indices: root k has children 4k+1..4k+4. One
        // contiguous forest with all root IDs starting at a non-zero offset.
        let bias: USize = (roots*roots+2)/3;
        if fresh { resize(&mut m.tiles.nodes,(bias+roots*roots)*16+5); }
        // Count fine-scale variation, not total height. This gives sparse
        // ridges more of the triangle budget without multiplying the cost
        // of a uniformly rough height map. Include clipped boundary roots.
        let mut rough: USize = 0;
        let mut bands: Array<USize,16> = zero<Array<USize,16>>();
        for z in 0..roots {
            for x in 0..roots {
                let key: USize = bias+z*roots+x;
                if fresh { ak_tile_measure(&mut m.tiles.nodes,t,x*32,z*32,32,key); }
                let mut varied: Bool = false;
                for k in 0..16 {
                    let error: F32 = m.tiles.nodes[key*16+5+k].error*view.vertical;
                    if error > 0.3 { varied = true; }
                    if view.near_ > 0.0 && error > 0.125 {
                        let mut band: USize = 0;
                        let mut upper: F32 = 0.25;
                        while error > upper && band < 15 { band = band+1; upper = upper*2.0; }
                        bands[band] = bands[band]+1;
                    }
                }
                if varied { rough = rough+1; }
            }
        }
        let detail: AkTileDetail = AkTileDetail(ak_tile_threshold(&bands,49152),
            ak_tile_threshold(&bands,8192),ak_tile_threshold(&bands,1536));
        let sparse: F32 = 1.0-ak_math_clamp(cast<F32>(rough)*2.0/cast<F32>(roots*roots),0.0,1.0);
        let mut adjusted: AkTileView = view;
        adjusted.density = view.density*(1.0+2.72*sparse);
        adjusted.tolerance = view.tolerance*(1.0-0.28*sparse);
        let mut leaves: Buffer<U32> = buffer<U32>(0);
        let mut ends: Buffer<USize> = buffer<USize>(0);
        let mut blocks: Buffer<AkTerrainBlock> = buffer<AkTerrainBlock>(0);
        let mut patches: Buffer<AkTerrainPatch> = buffer<AkTerrainPatch>(0);
        for j in 0..across {
            for i in 0..across {
                let mut patch: AkTerrainPatch = zero<AkTerrainPatch>();
                patch.x = i*256; patch.z = j*256;
                patch.width = ak_tile_end(patch.x,256,t.cells)-patch.x;
                patch.height = ak_tile_end(patch.z,256,t.cells)-patch.z;
                patch.bounds = ak_geo_empty_aabb();
                patch.begin_block = len(&blocks);
                for v in 0..(patch.height+31)/32 {
                    for u in 0..(patch.width+31)/32 {
                        let x: USize = patch.x+u*32;
                        let z: USize = patch.z+v*32;
                        let key: USize = bias+(z/32)*roots+x/32;
                        let metric: AkTileMetric = m.tiles.nodes[key];
                        ak_tile_cut(&mut leaves,t,&m.tiles.nodes,adjusted,detail,x,z,32,key,metric);
                        push(&mut ends,len(&leaves));
                        let mut box_: AkAabb = AkAabb(ak_terrain_at(t,x,z),
                            ak_terrain_at(t,ak_tile_end(x,32,t.cells),ak_tile_end(z,32,t.cells)));
                        box_.minimum.y = metric.low; box_.maximum.y = metric.high;
                        patch.bounds = ak_geo_union(patch.bounds,box_);
                        push(&mut blocks,AkTerrainBlock(box_,0,0,0,0,0));
                    }
                }
                patch.end_block = len(&blocks);
                push(&mut patches,patch);
            }
        }
        if len(&leaves) == len(&m.tiles.cut) {
            let mut same: Bool = true;
            for k in 0..len(&leaves) { if leaves[k] != m.tiles.cut[k] { same = false; break; } }
            if same { return false; }
        }
        resize(&mut m.vertices,0); resize(&mut m.indices,0);
        let mut ids: AkTileIndex = zero<AkTileIndex>();
        ids.pitch = (side+7)/8;
        resize(&mut ids.pages,ids.pitch*ids.pitch);
        let mut local: AkTileSubgrid = zero<AkTileSubgrid>();
        local.x = side; local.z = side;
        let mut right: USize = 0; let mut bottom: USize = 0;
        for k in 0..len(&leaves) {
            let a: USize = cast<USize>(leaves[k])/64;
            let mut width: USize = cast<USize>(leaves[k])%64;
            let x: USize = a%side; let z: USize = a/side;
            if width == 9 || width == 17 {
                width = 1;
                if x < local.x { local.x = x; }
                if z < local.z { local.z = z; }
                if x+1 > right { right = x+1; }
                if z+1 > bottom { bottom = z+1; }
            }
            let r: USize = ak_tile_end(x,width,t.cells);
            let b: USize = ak_tile_end(z,width,t.cells);
            ak_tile_corner(m,&mut ids,t,x,z);
            ak_tile_corner(m,&mut ids,t,r,z);
            ak_tile_corner(m,&mut ids,t,x,b);
            ak_tile_corner(m,&mut ids,t,r,b);
        }
        if right != 0 {
            // One empty border cell makes all neighbour reads valid.
            local.pitch = right-local.x+2;
            let n: USize = local.pitch*(bottom-local.z+2);
            resize(&mut local.level,n);
            resize(&mut local.points,n*16);
            for k in 0..len(&leaves) {
                let a: USize = cast<USize>(leaves[k])/64;
                let code: USize = cast<USize>(leaves[k])%64;
                if code == 9 || code == 17 {
                    local.level[(a/side-local.z+1)*local.pitch+(a%side-local.x+1)] = cast<U32>(code);
                }
            }
        }
        let mut start: USize = 0;
        m.bounds = ak_geo_empty_aabb();
        for i in 0..len(&patches) {
            let p: &mut AkTerrainPatch = &mut patches[i];
            p.first[0] = len(&m.indices);
            m.bounds = ak_geo_union(m.bounds,p.bounds);
            for j in p.begin_block..p.end_block {
                blocks[j].first = len(&m.indices);
                for k in start..ends[j] {
                    let code: USize = cast<USize>(leaves[k])%64;
                    if code == 9 || code == 17 {
                        let a: USize = cast<USize>(leaves[k])/64;
                        ak_tile_subdivide(m,&ids,&mut local,t,a%side,a/side);
                    } else { ak_tile_faces(m,&ids,t,leaves[k]); }
                }
                blocks[j].count = len(&m.indices)-blocks[j].first;
                // Hash the emitted triangles on the tessellation worker, once per
                // changed cut. Stitches count, renumbered vertices and offsets do not.
                let mut stamp: U64 = cast<U64>(j+1);
                for at in blocks[j].first..len(&m.indices) {
                    let v: AkVec3 = m.vertices[cast<USize>(m.indices[at])].position;
                    let xy: U64 = (cast<U64>(bits(v.x)) << 32) | cast<U64>(bits(v.y));
                    stamp = wrapping_mul(stamp ^ xy,U64(0x9e3779b185ebca87));
                    stamp = wrapping_mul(stamp ^ cast<U64>(bits(v.z)),U64(1099511628211));
                }
                if stamp == 0 { stamp = 1; }
                blocks[j].stamp = stamp;
                start = ends[j];
            }
            p.count[0] = len(&m.indices)-p.first[0];
        }
        m.tiles.cut = move leaves;
        m.patches = move patches; m.blocks = move blocks;
        return true;
    }

    fn ak_mesh_terrain(t: &AkTerrain) -> AkMesh {
        let mut m: AkMesh = zero<AkMesh>();
        m.bounds = ak_geo_empty_aabb();
        if !ak_terrain_valid(t.cells,t.span) { return move m; }
        let side: USize = t.cells+1;
        if len(&t.heights) != side*side { return move m; }
        if t.cells > 256 {
            ak_tile_mesh(&mut m,t,zero<AkVec3>(),AkVec3(1.0,1.0,1.0),zero<AkGpuPolicy>());
            return move m;
        }
        resize(&mut m.vertices,side*side);
        resize(&mut m.indices,t.cells*t.cells*6);
        for z in 0..side {
            for x in 0..side {
                m.vertices[z*side+x] = ak_terrain_vertex(t,x,z);
            }
        }
        // Keep vertex IDs in sample order. Index ranges are contiguous by patch,
        // then by 8x8 shadow block. Balance odd grids to avoid thin final strips.
        let across: USize = (t.cells+63)/64;
        let mut at: USize = 0;
        for z in 0..across {
            for x in 0..across {
                let patch: AkTerrainPatch = ak_mesh_grid_base(&mut m,t,x*t.cells/across,z*t.cells/across,
                    (x+1)*t.cells/across,(z+1)*t.cells/across,at);
                at = at+patch.count[0];
                m.bounds = ak_geo_union(m.bounds,patch.bounds);
                push(&mut m.patches,patch);
            }
        }
        let mut stride: USize = 2;
        while stride <= 32 && stride <= t.cells/across {
            ak_mesh_grid_lod(&mut m,t,stride);
            stride = stride*2;
        }
        return move m;
    }

    // The authoring grid stays intact for picking, physics, foliage, and the
    // shadow hierarchy. Each 8x8 block has a second, camera-selectable index
    // range. Its border contains exactly the source edges, even on odd grids.
    fn ak_relief_face(r: &mut AkRelief, a: USize, b: USize, c: USize) -> Unit {
        push(&mut r.indices,cast<U32>(a)); push(&mut r.indices,cast<U32>(b)); push(&mut r.indices,cast<U32>(c));
    }

    fn ak_relief_midpoint(r: &mut AkRelief, base: USize, a: AkMeshVertex, b: AkMeshVertex, y: F32) -> USize {
        let p: AkVec3 = AkVec3((a.position.x+b.position.x)*0.5,y,(a.position.z+b.position.z)*0.5);
        let n: AkVec3 = ak_geo_normalize(ak_geo_add(a.normal,b.normal),AkVec3(0.0,1.0,0.0));
        let id: USize = base+len(&r.vertices);
        push(&mut r.vertices,AkMeshVertex(p,n,(a.u+b.u)*0.5,(a.v+b.v)*0.5));
        return id;
    }

    // Cardinal cubic at t=1/2, limited to the edge and to the collision
    // envelope. No overshoot on ridges or hollows, no sampling across a row.
    fn ak_relief_bend(h: &Buffer<F32>, a: USize, step_: USize, limit: F32) -> F32 {
        let range: F32 = ak_geo_min_scalar(limit,abs(h[a+step_]-h[a])*0.5);
        let d: F32 = ((h[a]-h[a-step_])+(h[a+step_]-h[a+step_*2]))*0.0625;
        return ak_geo_min_scalar(range,ak_geo_max_scalar(-range,d));
    }

    fn ak_relief_merge(r: &mut AkRelief, marks: &mut Array<U32,64>, origin: USize, side: USize,
        width: USize, height: USize) -> Unit {
        // Coalesce coplanar runs in X then Z. Only boundary samples and one
        // existing interior anchor survive. Preserve every neighbouring edge.
        for z in 0..height {
            for x in 0..width {
                let k: USize = z*8+x;
                if (*marks)[k] != 1 { continue; }
                let mut w: USize = 1;
                while x+w < width && (*marks)[k+w] == 1 { w = w+1; }
                if w < 2 { continue; }
                let mut h: USize = 1;
                while z+h < height {
                    let mut j: USize = 0;
                    while j < w && (*marks)[k+h*8+j] == 1 { j = j+1; }
                    if j != w { break; }
                    h = h+1;
                }
                if h < 2 || w*h <= w+h { continue; }
                for v in 0..h { for u in 0..w { (*marks)[k+v*8+u] = 2; } }
                let a: USize = origin+z*side+x; let b: USize = a+h*side;
                let mid: USize = a+(h/2)*side+w/2;
                for j in 0..w {
                    ak_relief_face(r,mid,a+j+1,a+j);
                    ak_relief_face(r,mid,b+j,b+j+1);
                }
                for j in 0..h {
                    let p: USize = a+j*side;
                    ak_relief_face(r,mid,p,p+side);
                    ak_relief_face(r,mid,p+w+side,p+w);
                }
            }
        }
    }

    fn ak_relief_block(r: &mut AkRelief, vertices: &Buffer<AkMeshVertex>, t: &AkTerrain,
        x0: USize, z0: USize, w: USize, h: USize) -> Unit {
        let side: USize = t.cells+1;
        let origin: USize = z0*side+x0;
        let cell: F32 = t.span/cast<F32>(t.cells);
        let eps: F32 = ak_geo_min_scalar(0.00001,cell*0.00001);
        let limit: F32 = ak_geo_min_scalar(0.08,cell*0.12);
        let mut marks: Array<U32,64> = zero<Array<U32,64>>();
        let mut planar: USize = 0;
        // Matching tangents at all corners excludes folds between planar
        // cells. Do not merge across a slope or a sharp change in shading.
        for z in 0..h {
            for x in 0..w {
                let a: USize = origin+z*side+x;
                let b: USize = a+side;
                let dx: F32 = t.heights[a+1]-t.heights[a];
                let dz: F32 = t.heights[b]-t.heights[a];
                if abs(t.heights[b+1]-t.heights[b]-dx) > eps { continue; }
                let mut flat: Bool = true;
                for j in 0..4 {
                    let n: AkVec3 = vertices[a+(j/2)*side+j%2].normal;
                    if abs(n.x*cell+n.y*dx) > eps || abs(n.z*cell+n.y*dz) > eps { flat = false; break; }
                }
                if flat { marks[z*8+x] = 1; planar = planar+1; }
            }
        }
        if planar >= 6 { ak_relief_merge(r,&mut marks,origin,side,w,h); }
        let base: USize = len(vertices);
        let mut south: Array<USize,8> = zero<Array<USize,8>>();
        for z in 0..h {
            let mut east: USize = 0;
            for x in 0..w {
                let k: USize = z*8+x;
                if marks[k] == 2 { continue; }
                let a: USize = origin+z*side+x;
                let b: USize = a+side; let c: USize = a+1; let d: USize = b+1;
                if marks[k] != 0 {
                    ak_relief_face(r,a,b,c); ak_relief_face(r,c,b,d); continue;
                }
                let mut left: F32 = 0.0; let mut right: F32 = 0.0;
                let mut top: F32 = 0.0; let mut bottom: F32 = 0.0;
                if z0+z > 0 && z0+z+1 < t.cells {
                    left = ak_relief_bend(&t.heights,a,side,limit);
                    right = ak_relief_bend(&t.heights,c,side,limit);
                }
                if x0+x > 0 && x0+x+1 < t.cells {
                    top = ak_relief_bend(&t.heights,a,1,limit);
                    bottom = ak_relief_bend(&t.heights,b,1,limit);
                }
                let diagonal: F32 = (t.heights[b]+t.heights[c])*0.5;
                let center: F32 = (t.heights[a]+t.heights[d])*0.25+diagonal*0.5+(top+bottom+left+right)*0.5;
                let lo: F32 = ak_geo_min_scalar(ak_geo_min_scalar(t.heights[a],t.heights[d]),ak_geo_min_scalar(t.heights[b],t.heights[c]));
                let hi: F32 = ak_geo_max_scalar(ak_geo_max_scalar(t.heights[a],t.heights[d]),ak_geo_max_scalar(t.heights[b],t.heights[c]));
                let y: F32 = ak_geo_max_scalar(ak_geo_max_scalar(lo,diagonal-limit),ak_geo_min_scalar(ak_geo_min_scalar(hi,diagonal+limit),center));
                let mid: USize = ak_relief_midpoint(r,base,vertices[b],vertices[c],y);
                if x > 0 && marks[k-1] == 0 {
                    ak_relief_face(r,mid,a,east); ak_relief_face(r,mid,east,b);
                } else { ak_relief_face(r,mid,a,b); }
                if z > 0 && marks[k-8] == 0 {
                    ak_relief_face(r,mid,c,south[x]); ak_relief_face(r,mid,south[x],a);
                } else { ak_relief_face(r,mid,c,a); }
                if x+1 < w && marks[k+1] == 0 {
                    east = ak_relief_midpoint(r,base,vertices[c],vertices[d],(t.heights[c]+t.heights[d])*0.5+right);
                    ak_relief_face(r,mid,d,east); ak_relief_face(r,mid,east,c);
                } else { ak_relief_face(r,mid,d,c); }
                if z+1 < h && marks[k+8] == 0 {
                    south[x] = ak_relief_midpoint(r,base,vertices[b],vertices[d],(t.heights[b]+t.heights[d])*0.5+bottom);
                    ak_relief_face(r,mid,b,south[x]); ak_relief_face(r,mid,south[x],d);
                } else { ak_relief_face(r,mid,b,d); }
            }
        }
    }

    fn ak_mesh_grid_base(m: &mut AkMesh, t: &AkTerrain, x0: USize, z0: USize, x1: USize, z1: USize,
        first: USize) -> AkTerrainPatch {
        let mut patch: AkTerrainPatch = zero<AkTerrainPatch>();
        patch.x = x0; patch.z = z0; patch.width = x1-x0; patch.height = z1-z0;
        patch.bounds = ak_geo_empty_aabb();
        patch.first[0] = first;
        patch.begin_block = len(&m.blocks);
        let side: USize = t.cells+1;
        let mut at: USize = first;
        for j in 0..(patch.height+7)/8 {
            let top: USize = z0+j*8;
            let mut bottom: USize = top+8;
            if bottom > z1 { bottom = z1; }
            for i in 0..(patch.width+7)/8 {
                let left: USize = x0+i*8;
                let mut right: USize = left+8;
                if right > x1 { right = x1; }
                let start: USize = at;
                let mut box_: AkAabb = AkAabb(m.vertices[top*side+left].position,m.vertices[bottom*side+right].position);
                for z in top..bottom+1 {
                    let row: USize = z*side;
                    for x in left..right+1 {
                        let h: F32 = t.heights[row+x];
                        if h < box_.minimum.y { box_.minimum.y = h; }
                        if h > box_.maximum.y { box_.maximum.y = h; }
                    }
                    if z == bottom { break; }
                    for x in left..right {
                        let a: U32 = cast<U32>(row+x);
                        let b: U32 = a+cast<U32>(side);
                        m.indices[at] = a; m.indices[at+1] = b; m.indices[at+2] = a+1;
                        m.indices[at+3] = a+1; m.indices[at+4] = b; m.indices[at+5] = b+1;
                        at = at+6;
                    }
                }
                let fine: USize = len(&m.relief.indices);
                ak_relief_block(&mut m.relief,&m.vertices,t,left,top,right-left,bottom-top);
                push(&mut m.blocks,AkTerrainBlock(box_,start,at-start,fine,len(&m.relief.indices)-fine,0));
                patch.bounds = ak_geo_union(patch.bounds,box_);
            }
        }
        patch.end_block = len(&m.blocks);
        patch.count[0] = at-first;
        return patch;
    }

    fn ak_mesh_reduced_face(lod: &mut AkMeshLod, a: USize, b: USize, c: USize) -> Unit {
        push(&mut lod.indices,cast<U32>(a));
        push(&mut lod.indices,cast<U32>(b));
        push(&mut lod.indices,cast<U32>(c));
    }

    fn ak_mesh_grid_face(dst: &mut Buffer<U32>, at: &mut USize, a: USize, b: USize, c: USize) -> Unit {
        dst[*at] = cast<U32>(a); dst[*at+1] = cast<U32>(b); dst[*at+2] = cast<U32>(c);
        *at = *at+3;
    }

    fn ak_mesh_grid_error(heights: &Buffer<F32>, a: USize, side: USize, w: USize, h: USize, edge: Bool) -> F32 {
        let b: USize = a+h*side;
        let c: USize = a+w;
        let d: USize = b+w;
        let mut error: F32 = 0.0;
        if w == 2 && h == 2 {
            // Only the four side midpoints and the original diagonal midpoint
            // can differ. This is the most common reduction in a terrain.
            error = abs(heights[a+1]-(heights[a]+heights[c])*0.5);
            error = ak_geo_max_scalar(error,abs(heights[b+1]-(heights[b]+heights[d])*0.5));
            error = ak_geo_max_scalar(error,abs(heights[a+side]-(heights[a]+heights[b])*0.5));
            error = ak_geo_max_scalar(error,abs(heights[c+side]-(heights[c]+heights[d])*0.5));
            error = ak_geo_max_scalar(error,abs(heights[a+side+1]-(heights[b]+heights[c])*0.5));
            if edge { error = error*2.0; }
            return error;
        }
        let inv_x: F32 = 1.0/cast<F32>(w);
        let inv_z: F32 = 1.0/cast<F32>(h);
        let dx: F32 = heights[c]-heights[a];
        let dz: F32 = heights[b]-heights[a];
        let fold: F32 = heights[d]-heights[b]-dx;
        for z in 0..h+1 {
            let v: F32 = cast<F32>(z)*inv_z;
            let base: F32 = heights[a]+v*dz;
            let row: USize = a+z*side;
            for x in 0..w+1 {
                let u: F32 = cast<F32>(x)*inv_x;
                let mut y: F32 = base+u*dx;
                if u+v > 1.0 { y = y+(u+v-1.0)*fold; }
                let residual: F32 = abs(heights[row+x]-y);
                if residual > error { error = residual; }
            }
        }
        // A fan reuses source heights at its anchors, each within the sampled
        // residual. If the centre is off the diagonal, bound the crossed fold.
        if edge {
            let offset: F32 = abs(cast<F32>(w/2)*inv_x+cast<F32>((h+1)/2)*inv_z-1.0);
            error = error*2.0+abs(fold)*offset;
        }
        // On a rectangle, the coarse diagonal can cut a fine triangle. The
        // linear interpolation error of max(0,u+v-1) is at most its argument
        // range / 4. Square blocks share the diagonal and need no extra bound.
        if w != h { error = error+abs(fold)*0.25*ak_geo_max_scalar(inv_x,inv_z); }
        return error;
    }

    fn ak_mesh_grid_lod(mesh: &mut AkMesh, t: &AkTerrain, stride: USize) -> Unit {
        let side: USize = t.cells+1;
        let level: USize = len(&mesh.levels)+1;
        let mut lod: AkMeshLod = zero<AkMeshLod>();
        let mut total: USize = 0;
        for k in 0..len(&mesh.patches) {
            let p: &mut AkTerrainPatch = &mut mesh.patches[k];
            let nx: USize = p.width/stride;
            let nz: USize = p.height/stride;
            // Each perimeter cell adds one fan centre. Euler gives exactly
            // 2*interior + perimeter - 2 faces, including single-cell strips.
            let mut interior: USize = (nx-1)*(nz-1)+nx*nz;
            if nx > 2 && nz > 2 { interior = interior-(nx-2)*(nz-2); }
            p.first[level] = total;
            p.count[level] = (interior+p.width+p.height-1)*6;
            total = total+p.count[level];
        }
        resize(&mut lod.indices,total);
        let mut at: USize = 0;
        for k in 0..len(&mesh.patches) {
            let p: &mut AkTerrainPatch = &mut mesh.patches[k];
            let nx: USize = p.width/stride;
            let nz: USize = p.height/stride;
            let mut error: F32 = ak_geo_max_scalar(0.00001,p.errors[level-1]);
            for j in 0..nz {
                let z: USize = j*p.height/nz;
                let h: USize = (j+1)*p.height/nz-z;
                for i in 0..nx {
                    let x: USize = i*p.width/nx;
                    let w: USize = (i+1)*p.width/nx-x;
                    let a: USize = (p.z+z)*side+p.x+x;
                    let b: USize = a+h*side;
                    let c: USize = a+w;
                    let d: USize = b+w;
                    let edge: Bool = i == 0 || j == 0 || i+1 == nx || j+1 == nz;
                    if !edge {
                        ak_mesh_grid_face(&mut lod.indices,&mut at,a,b,c);
                        ak_mesh_grid_face(&mut lod.indices,&mut at,c,b,d);
                    } else {
                        // Retain every perimeter segment. Adjacent patches may
                        // choose any level independently, even on odd grids.
                        let mid: USize = a+((h+1)/2)*side+w/2;
                        if i == 0 {
                            for n in 0..h { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,a+n*side,a+(n+1)*side); }
                        } else { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,a,b); }
                        if i+1 == nx {
                            for n in 0..h { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,c+(n+1)*side,c+n*side); }
                        } else { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,d,c); }
                        if j == 0 {
                            for n in 0..w { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,a+n+1,a+n); }
                        } else { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,c,a); }
                        if j+1 == nz {
                            for n in 0..w { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,b+n,b+n+1); }
                        } else { ak_mesh_grid_face(&mut lod.indices,&mut at,mid,b,d); }
                    }
                    error = ak_geo_max_scalar(error,ak_mesh_grid_error(&t.heights,a,side,w,h,edge));
                }
            }
            p.errors[level] = error;
            lod.error = ak_geo_max_scalar(lod.error,error);
        }
        push(&mut lod.ranges,AkMeshRange(0,len(&lod.indices),0));
        push(&mut mesh.levels,move lod);
    }

    fn ak_mesh_triangle(mesh: &mut AkMesh, a: U32, b: U32, c: U32) -> Unit {
        push(&mut mesh.indices, a);
        push(&mut mesh.indices, b);
        push(&mut mesh.indices, c);
    }

    fn ak_mesh_quad(mesh: &mut AkMesh, a: AkVec3, b: AkVec3, c: AkVec3, d: AkVec3, normal: AkVec3) -> Unit {
        let base: U32 = cast<U32>(len(&mesh.vertices));
        ak_mesh_vertex(mesh, a, normal, 0.0, 0.0);
        ak_mesh_vertex(mesh, b, normal, 1.0, 0.0);
        ak_mesh_vertex(mesh, c, normal, 1.0, 1.0);
        ak_mesh_vertex(mesh, d, normal, 0.0, 1.0);
        ak_mesh_triangle(mesh, base, base + 1, base + 2);
        ak_mesh_triangle(mesh, base, base + 2, base + 3);
    }

    fn ak_mesh_cube(mesh: &mut AkMesh) -> Unit {
        ak_mesh_quad(mesh, AkVec3(-0.5,-0.5,0.5), AkVec3(0.5,-0.5,0.5), AkVec3(0.5,0.5,0.5), AkVec3(-0.5,0.5,0.5), AkVec3(0.0,0.0,1.0));
        ak_mesh_quad(mesh, AkVec3(0.5,-0.5,-0.5), AkVec3(-0.5,-0.5,-0.5), AkVec3(-0.5,0.5,-0.5), AkVec3(0.5,0.5,-0.5), AkVec3(0.0,0.0,-1.0));
        ak_mesh_quad(mesh, AkVec3(-0.5,0.5,0.5), AkVec3(0.5,0.5,0.5), AkVec3(0.5,0.5,-0.5), AkVec3(-0.5,0.5,-0.5), AkVec3(0.0,1.0,0.0));
        ak_mesh_quad(mesh, AkVec3(-0.5,-0.5,-0.5), AkVec3(0.5,-0.5,-0.5), AkVec3(0.5,-0.5,0.5), AkVec3(-0.5,-0.5,0.5), AkVec3(0.0,-1.0,0.0));
        ak_mesh_quad(mesh, AkVec3(0.5,-0.5,0.5), AkVec3(0.5,-0.5,-0.5), AkVec3(0.5,0.5,-0.5), AkVec3(0.5,0.5,0.5), AkVec3(1.0,0.0,0.0));
        ak_mesh_quad(mesh, AkVec3(-0.5,-0.5,-0.5), AkVec3(-0.5,-0.5,0.5), AkVec3(-0.5,0.5,0.5), AkVec3(-0.5,0.5,-0.5), AkVec3(-1.0,0.0,0.0));
    }

    fn ak_mesh_lathe_indices(mesh: &mut AkMesh, rows: U32, segments: U32) -> Unit {
        let stride: U32 = segments + 1;
        for row in 0..cast<USize>(rows - 1) {
            for i in 0..cast<USize>(segments) {
                let a: U32 = cast<U32>(row) * stride + cast<U32>(i);
                let b: U32 = a + 1;
                let c: U32 = a + stride;
                ak_mesh_triangle(mesh, a, c, b);
                ak_mesh_triangle(mesh, b, c, c + 1);
            }
        }
    }

    fn ak_mesh_lathe_ring(mesh: &mut AkMesh, radius: F32, y: F32, radial: F32, vertical: F32,
        v: F32, segments: U32) -> Unit {
        for i in 0..cast<USize>(segments + 1) {
            let u: F32 = cast<F32>(i) / cast<F32>(segments);
            let angle: F32 = u * 6.283185307179586;
            let x: F32 = cos(angle);
            let z: F32 = sin(angle);
            ak_mesh_vertex(mesh, AkVec3(x * radius, y, z * radius), AkVec3(x * radial, vertical, z * radial), u, v);
        }
    }

    fn ak_mesh_sphere(mesh: &mut AkMesh, radius: F32, half_height: F32, segments: U32, rings: U32) -> Unit {
        let half: U32 = rings / 2;
        let mut extra: U32 = 0;
        if half_height > 0.0 { extra = 1; }
        let rows: U32 = rings + 1 + extra;
        for row in 0..cast<USize>(rows) {
            let mut r: U32 = cast<U32>(row);
            let mut offset: F32 = half_height;
            if r > half { r = r - extra; offset = -half_height; }
            let angle: F32 = cast<F32>(r) * 3.141592653589793 / cast<F32>(rings);
            let mut c: F32 = cos(angle);
            let mut s: F32 = sin(angle);
            if r == 0 { s = 0.0; c = 1.0; }
            if r == rings { s = 0.0; c = -1.0; }
            if r == half { s = 1.0; c = 0.0; }
            ak_mesh_lathe_ring(mesh, radius * s, radius * c + offset, s, c,
                cast<F32>(row) / cast<F32>(rows - 1), segments);
        }
        ak_mesh_lathe_indices(mesh, rows, segments);
    }

    fn ak_mesh_cylinder(mesh: &mut AkMesh, segments: U32) -> Unit {
        ak_mesh_lathe_ring(mesh, 0.5, 0.5, 1.0, 0.0, 0.0, segments);
        ak_mesh_lathe_ring(mesh, 0.5, -0.5, 1.0, 0.0, 1.0, segments);
        ak_mesh_lathe_indices(mesh, 2, segments);
        for cap in 0..2 {
            let mut y: F32 = 0.5;
            let mut normal: F32 = 1.0;
            if cap != 0 { y = -0.5; normal = -1.0; }
            let center: U32 = cast<U32>(len(&mesh.vertices));
            ak_mesh_vertex(mesh, AkVec3(0.0, y, 0.0), AkVec3(0.0, normal, 0.0), 0.5, 0.5);
            ak_mesh_lathe_ring(mesh, 0.5, y, 0.0, normal, 0.5, segments);
            for i in 0..cast<USize>(segments) {
                let a: U32 = center + 1 + cast<U32>(i);
                if cap == 0 { ak_mesh_triangle(mesh, center, a + 1, a); }
                else { ak_mesh_triangle(mesh, center, a, a + 1); }
            }
        }
    }

    fn ak_mesh_grass(mesh: &mut AkMesh) -> Unit {
        ak_mesh_meadow(mesh,11,0.26,0.19,0.036,7);
    }

    fn ak_mesh_meadow(mesh: &mut AkMesh, blades: USize, spread: F32, bend: F32, width_: F32, seed: U32) -> Unit {
        for j in 0..blades {
            let angle: F32 = cast<F32>(j)*2.39996323;
            let r: F32 = spread*sqrt(cast<F32>(j)/cast<F32>(blades));
            let dir: AkVec3 = AkVec3(cos(angle),0.0,sin(angle));
            let right: AkVec3 = AkVec3(dir.z,0.0,-dir.x);
            let height: F32 = 0.38+ak_shader_hash(cast<I32>(j),1,seed)*0.46;
            let base: U32 = cast<U32>(len(&mesh.vertices));
            for i in 0..4 {
                let t: F32 = cast<F32>(i)/3.0;
                let center: AkVec3 = ak_geo_add(ak_geo_scale(dir,r+bend*t*t),AkVec3(0.0,t*height-0.045,0.0));
                let width: AkVec3 = ak_geo_scale(right,width_*(1.0-t*t));
                let n: AkVec3 = ak_geo_normalize(AkVec3(-dir.x,0.28+t,-dir.z),AkVec3(0.0,1.0,0.0));
                ak_mesh_vertex(mesh,ak_geo_subtract(center,width),n,0.0,t);
                if i < 3 { ak_mesh_vertex(mesh,ak_geo_add(center,width),n,1.0,t); }
                if i > 0 {
                    let k: U32 = base+cast<U32>((i-1)*2);
                    ak_mesh_triangle(mesh,k,k+2,k+1);
                    if i < 3 { ak_mesh_triangle(mesh,k+1,k+2,k+3); }
                }
            }
        }
        mesh.bounds = ak_geo_expand(mesh.bounds,AkVec3(-0.74,0.0,-0.65));
        mesh.bounds = ak_geo_expand(mesh.bounds,AkVec3(0.74,0.0,0.65));
    }

    fn ak_mesh_pine(mesh: &mut AkMesh) -> Unit {
        for layer in 0..8 {
            let t: F32 = cast<F32>(layer)/8.0;
            let mut radius: F32 = 1.22*(1.0-t)+0.16;
            let mut y: F32 = 0.32+t*4.05;
            let mut height: F32 = 1.56-0.62*t;
            if layer == 0 { radius = 0.14; y = -0.22; height = 4.65; }
            let start: U32 = cast<U32>(len(&mesh.vertices));
            for ring in 0..3 {
                let f: F32 = cast<F32>(ring)*0.5;
                for j in 0..15 {
                    let angle: F32 = cast<F32>(j)*0.4487989505+t*5.0;
                    let dir: AkVec3 = AkVec3(cos(angle),0.0,sin(angle));
                    let random: F32 = ak_shader_hash(cast<I32>(j%14),cast<I32>(layer),36);
                    let mut r: F32 = radius*(1.0-f*0.986)*(0.78+0.32*random);
                    let mut up: F32 = radius/height;
                    let mut v: F32 = f;
                    let mut level: F32 = y+height*f+random*0.24*(1.0-f);
                    if layer == 0 { r = radius*(1.0-f*0.66); level = y+height*f; v = -1.0; }
                    let n: AkVec3 = ak_geo_normalize(AkVec3(dir.x,up,dir.z),dir);
                    ak_mesh_vertex(mesh,AkVec3(dir.x*r,level,dir.z*r),n,cast<F32>(j)/14.0,v);
                    if ring != 0 && j != 0 {
                        let k: U32 = start+cast<U32>((ring-1)*15+j-1);
                        ak_mesh_triangle(mesh,k,k+15,k+1);
                        ak_mesh_triangle(mesh,k+1,k+15,k+16);
                    }
                }
            }
        }
        // Whorls of tapering boughs break up the silhouette. The coarser
        // geometry keeps the closed crown underneath, including its wind UVs.
        for i in 0..63 {
            let layer: F32 = cast<F32>(i/9+1)/8.0;
            let turn: F32 = cast<F32>(i)*2.39996323;
            let length_: F32 = (1.22*(1.0-layer)+0.16)*(0.94+0.29*ak_shader_hash(cast<I32>(i),3,17));
            let y: F32 = 0.32+layer*4.05+0.18*ak_shader_hash(cast<I32>(i),2,8);
            let dir: AkVec3 = AkVec3(cos(turn),0.0,sin(turn));
            let side: AkVec3 = AkVec3(-dir.z,0.0,dir.x);
            let n: AkVec3 = ak_geo_normalize(AkVec3(dir.x,0.85,dir.z),dir);
            let base: U32 = cast<U32>(len(&mesh.vertices));
            let trunk: AkVec3 = AkVec3(0.0,y,0.0);
            let ridge: AkVec3 = ak_geo_add(ak_geo_add(trunk,ak_geo_scale(dir,length_*0.67)),AkVec3(0.0,0.28,0.0));
            let edge: AkVec3 = ak_geo_add(trunk,ak_geo_scale(dir,length_*0.74));
            let width: AkVec3 = ak_geo_scale(side,length_*0.3);
            ak_mesh_vertex(mesh,ak_geo_add(trunk,AkVec3(0.0,0.81,0.0)),n,0.5,0.75);
            ak_mesh_vertex(mesh,ak_geo_subtract(edge,width),ak_geo_normalize(ak_geo_subtract(n,side),n),0.0,0.16);
            ak_mesh_vertex(mesh,ridge,n,0.5,0.57);
            ak_mesh_vertex(mesh,ak_geo_add(edge,width),ak_geo_normalize(ak_geo_add(n,side),n),1.0,0.21);
            ak_mesh_vertex(mesh,ak_geo_add(trunk,ak_geo_scale(dir,length_)),n,0.5,0.38);
            ak_mesh_triangle(mesh,base,base+2,base+1);
            ak_mesh_triangle(mesh,base,base+3,base+2);
            ak_mesh_triangle(mesh,base+1,base+2,base+4);
            ak_mesh_triangle(mesh,base+2,base+3,base+4);
        }
        mesh.bounds = ak_geo_expand(mesh.bounds,AkVec3(-1.6,0.0,-1.6));
        mesh.bounds = ak_geo_expand(mesh.bounds,AkVec3(1.6,0.0,1.6));
        // Keep the trunk and crown wind weights. Both proxies reuse the full mesh's vertex stream.
        for level in 0..2 {
            let mut lod: AkMeshLod = zero<AkMeshLod>();
            let mut sides: USize = 7;
            lod.error = 0.22;
            if level == 1 { sides = 4; lod.error = 0.59; }
            for layer in 0..8 {
                if level == 1 && layer > 0 && layer%2 == 0 { continue; }
                let start: USize = layer*45;
                for j in 0..sides {
                    let a: USize = start+j*14/sides;
                    let b: USize = start+(j+1)*14/sides;
                    ak_mesh_reduced_face(&mut lod,a,a+30,b);
                    ak_mesh_reduced_face(&mut lod,b,a+30,b+30);
                }
            }
            push(&mut lod.ranges,AkMeshRange(0,len(&lod.indices),0));
            push(&mut mesh.levels,move lod);
        }
    }

    // Full octahedron, including the poles. The four corners share the lower pole.
    fn ak_pine_view(view: USize) -> AkVec3 {
        let x: F32 = cast<F32>(view%9)*0.25-1.0;
        let z: F32 = cast<F32>(view/9)*0.25-1.0;
        let mut p: AkVec3 = AkVec3(x,1.0-abs(x)-abs(z),z);
        if p.y < 0.0 {
            p.x = 1.0-abs(z); p.z = 1.0-abs(x);
            if x < 0.0 { p.x = -p.x; }
            if z < 0.0 { p.z = -p.z; }
        }
        return ak_geo_normalize(p,AkVec3(0.0,1.0,0.0));
    }

    fn ak_pine_atlas(mesh: &AkMesh) -> Buffer<U32> {
        let mut pixels: Buffer<U32> = buffer<U32>(186624);
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(len(&mesh.vertices));
        for view in 0..81 {
            let toward: AkVec3 = ak_pine_view(view);
            let right: AkVec3 = ak_geo_normalize(AkVec3(-toward.z,0.0,toward.x),AkVec3(1.0,0.0,0.0));
            let up: AkVec3 = ak_geo_cross(right,toward);
            for j in 0..len(&mesh.vertices) {
                let v: AkVec3 = ak_geo_subtract(mesh.vertices[j].position,AkVec3(0.0,2.44,0.0));
                points[j] = AkVec3(24.0+ak_geo_dot(v,right)*8.33333333,24.0+ak_geo_dot(v,up)*8.33333333,ak_geo_dot(v,toward));
            }
            for i in 0..len(&mesh.indices)/3 {
                let ia: USize = cast<USize>(mesh.indices[3*i]);
                let ib: USize = cast<USize>(mesh.indices[3*i+1]);
                let ic: USize = cast<USize>(mesh.indices[3*i+2]);
                let a: AkVec3 = points[ia]; let b: AkVec3 = points[ib]; let c: AkVec3 = points[ic];
                let u: AkVec3 = ak_geo_subtract(b,a); let v: AkVec3 = ak_geo_subtract(c,a);
                let det: F32 = u.x*v.y-u.y*v.x;
                if abs(det) < 0.00001 { continue; }
                let x0: USize = cast<USize>(ak_math_clamp(floor(ak_geo_min_scalar(a.x,ak_geo_min_scalar(b.x,c.x))),0.0,48.0));
                let x1: USize = cast<USize>(ak_math_clamp(ceil(ak_geo_max_scalar(a.x,ak_geo_max_scalar(b.x,c.x))),0.0,48.0));
                let y0: USize = cast<USize>(ak_math_clamp(floor(ak_geo_min_scalar(a.y,ak_geo_min_scalar(b.y,c.y))),0.0,48.0));
                let y1: USize = cast<USize>(ak_math_clamp(ceil(ak_geo_max_scalar(a.y,ak_geo_max_scalar(b.y,c.y))),0.0,48.0));
                let va: AkMeshVertex = mesh.vertices[ia];
                let vb: AkMeshVertex = mesh.vertices[ib];
                let vc: AkMeshVertex = mesh.vertices[ic];
                for y in y0..y1 {
                    for x in x0..x1 {
                        let dx: F32 = cast<F32>(x)+0.5-a.x; let dy: F32 = cast<F32>(y)+0.5-a.y;
                        let j: F32 = (dx*v.y-dy*v.x)/det; let k: F32 = (u.x*dy-u.y*dx)/det;
                        let h: F32 = 1.0-j-k;
                        if h < -0.00001 || j < -0.00001 || k < -0.00001 { continue; }
                        let depth: U32 = cast<U32>(floor(ak_math_clamp(128.5+44.0*(a.z+u.z*j+v.z*k),1.0,255.0)));
                        let at: USize = view*2304+y*48+x;
                        if depth <= (pixels[at] >> 24) { continue; }
                        let n: AkVec3 = ak_geo_normalize(ak_geo_add(ak_geo_scale(va.normal,h),
                            ak_geo_add(ak_geo_scale(vb.normal,j),ak_geo_scale(vc.normal,k))),toward);
                        let nx: U32 = cast<U32>(floor(ak_math_clamp(127.5+127.0*ak_geo_dot(n,right),0.0,254.0)));
                        let ny: U32 = cast<U32>(floor(ak_math_clamp(127.5+127.0*ak_geo_dot(n,up),0.0,254.0)));
                        let tint: U32 = cast<U32>(floor(ak_math_clamp(1.0+254.0*(va.v*h+vb.v*j+vc.v*k),0.0,255.0)));
                        pixels[at] = nx | (ny << 8) | (tint << 16) | (depth << 24);
                    }
                }
            }
        }
        return move pixels;
    }

    fn ak_plant_wind(v: AkMeshVertex, mode: U32, size: F32, seconds: F64) -> AkMeshVertex {
        if mode != 1 && mode != 2 { return v; }
        let time: F32 = cast<F32>(seconds-floor(seconds/65536.0)*65536.0);
        let mut height: F32 = 0.85;
        if mode == 2 { height = 5.0; }
        let f: F32 = ak_math_saturate(v.position.y/height);
        let t: F32 = time*1.72+size*10.0+f*0.75;
        let dx: F32 = (sin(t)+0.42*sin(t*2.35))*0.13;
        let dz: F32 = cos(t*0.83)*0.071;
        let mut out: AkMeshVertex = v;
        out.position.x = v.position.x+dx*f*f;
        out.position.z = v.position.z+dz*f*f;
        let slope: F32 = 2.0*f*(v.normal.x*dx+v.normal.z*dz)/height;
        out.normal = ak_geo_normalize(AkVec3(v.normal.x,v.normal.y-slope,v.normal.z),v.normal);
        return out;
    }

    fn ak_mesh_build(kind: U32) -> AkMesh {
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds = ak_geo_empty_aabb();
        if kind == 1 {
            let normal: AkVec3 = AkVec3(0.0,0.0,1.0);
            ak_mesh_vertex(&mut mesh, AkVec3(-0.5,-0.35,0.0), normal, 0.0,0.0);
            ak_mesh_vertex(&mut mesh, AkVec3(0.5,-0.35,0.0), normal, 1.0,0.0);
            ak_mesh_vertex(&mut mesh, AkVec3(0.0,0.55,0.0), normal, 0.5,1.0);
            ak_mesh_triangle(&mut mesh, 0,1,2);
        } else if kind == 2 || kind == 7 {
            ak_mesh_quad(&mut mesh, AkVec3(-0.5,0.0,0.5), AkVec3(0.5,0.0,0.5), AkVec3(0.5,0.0,-0.5),
                AkVec3(-0.5,0.0,-0.5), AkVec3(0.0,1.0,0.0));
        } else if kind == 3 { ak_mesh_cube(&mut mesh); }
        else if kind == 4 { ak_mesh_sphere(&mut mesh, 0.5, 0.0, 24, 16); }
        else if kind == 5 { ak_mesh_cylinder(&mut mesh, 24); }
        else if kind == 6 { ak_mesh_sphere(&mut mesh, 0.5, 0.5, 24, 16); }
        else if kind == 8 { ak_mesh_grass(&mut mesh); }
        else if kind == 9 { ak_mesh_pine(&mut mesh); }
        return move mesh;
    }

    fn ak_mesh_detail(kind: U32, level: USize) -> AkMesh {
        let mut mesh: AkMesh = zero<AkMesh>();
        mesh.bounds = ak_geo_empty_aabb();
        let mut segments: U32 = 12;
        let mut rings: U32 = 8;
        if level == 2 { segments = 8; rings = 6; }
        if kind == 4 { ak_mesh_sphere(&mut mesh,0.5,0.0,segments,rings); }
        if kind == 5 { ak_mesh_cylinder(&mut mesh,segments); }
        if kind == 6 { ak_mesh_sphere(&mut mesh,0.5,0.5,segments,rings); }
        return move mesh;
    }

    fn ak_material_blends(s: AkMaterialSurface) -> Bool { return s.opacity < 1.0 || s.blend; }

    fn ak_mesh_material(diffuse: AkVec3) -> AkMeshMaterial {
        return AkMeshMaterial(diffuse,ak_texture_map(),AkMaterialSurface(0.6,0.0,zero<AkVec3>(),1.0,false,false,false),
            AkPbrMaps(zero<Array<USize,4>>(),0,1.0,1.0),0,0,0,false);
    }

    fn ak_material_image(m: AkMeshMaterial, slot: USize) -> USize {
        if slot == 0 { return m.texture.index; }
        return m.maps.images[slot-1];
    }

    fn ak_material_clamp(m: AkMeshMaterial, slot: USize) -> Bool {
        if slot == 0 { return m.texture.clamp_; }
        return (m.maps.clamp_mask & (U32(1) << cast<U32>(slot-1))) != 0;
    }

    fn ak_mesh_shader(library: &mut AkMeshLibrary, binding: AkMeshBinding, nodes: &Buffer<AkShaderNode>) -> AkMeshBinding {
        if len(nodes) == 0 { return binding; }
        let order: AkShaderOrder = ak_shader_order(nodes);
        if !order.valid || order.count == 0 { return binding; }
        let offset: USize = len(&library.programs);
        resize(&mut library.programs,offset+8+order.count*8);
        library.programs[offset] = cast<U32>(order.count);
        for i in 0..7 { library.programs[offset+1+i] = nodes[0].pins[i]; }
        for i in 0..order.count {
            let at: USize = offset+8+i*8;
            let node: AkShaderNode = nodes[cast<USize>(order.schedule[i])];
            library.programs[at] = node.op;
            library.programs[at+1] = order.schedule[i];
            for j in 0..3 { library.programs[at+2+j] = node.pins[j]; }
            library.programs[at+5] = bits(node.value.x);
            library.programs[at+6] = bits(node.value.y);
            library.programs[at+7] = bits(node.value.z);
            if node.op == 3 || node.op == 35 { library.animated = true; }
        }
        let mut source: USize = binding.material;
        if source == 0 && len(&library.meshes[binding.mesh].ranges) != 0 { source = library.meshes[binding.mesh].ranges[0].material; }
        let mut m: AkMeshMaterial = library.materials[source];
        m.shader = cast<U32>(offset+1);
        if nodes[0].pins[5] != 0 { m.surface.blend = true; }
        let slot: USize = len(&library.materials);
        push(&mut library.materials,m);
        return AkMeshBinding(binding.mesh,slot);
    }

    fn ak_mesh_bind_effects(library: &mut AkMeshLibrary, mesh: USize, material: USize,
        edit: AkSurfaceEdit, emitter: AkEmitter, images: Array<USize,5>) -> AkMeshBinding {
        if emitter.mode != 0 { library.animated = true; library.particles = true; }
        let mut mode: U32 = 0;
        if mesh == 8 || mesh == 9 { mode = cast<U32>(mesh-7); library.animated = true; }
        if mesh == 9 { library.pine_enabled = true; }
        if !edit.enabled && mode == 0 { return AkMeshBinding(mesh,material); }
        let standard: Bool = mesh == 9 && !edit.enabled && material == 0 &&
            (images[0] | images[1] | images[2] | images[3] | images[4]) == 0;
        if standard && library.pine_default != 0 { return AkMeshBinding(mesh,library.pine_default); }
        let mut source: USize = material;
        if source == 0 && len(&library.meshes[mesh].ranges) != 0 { source = library.meshes[mesh].ranges[0].material; }
        if len(&library.overrides) == 0 { resize(&mut library.overrides,512); }
        let mut m: AkMeshMaterial = library.materials[source];
        m.effect = mode;
        if images[0] != 0 { m.texture.index = images[0]; }
        for j in 0..4 {
            if images[j+1] != 0 { m.maps.images[j] = images[j+1]; }
        }
        let hash: U32 = mode ^ wrapping_mul(cast<U32>(source),U32(0x9e3779b9)) ^ bits(edit.color.x) ^
            (bits(edit.color.y) >> 3) ^ (bits(edit.color.z) >> 6) ^ bits(edit.roughness) ^ (bits(edit.metallic) >> 9) ^
            bits(edit.emission.x) ^ bits(edit.emission.y) ^ bits(edit.emission.z) ^ bits(edit.opacity) ^
            bits(edit.normal_scale) ^ bits(edit.occlusion) ^ cast<U32>(images[0] ^ images[1] ^ images[2] ^ images[3] ^ images[4]);
        let slot: USize = cast<USize>(wrapping_mul(hash,U32(0x85ebca6b)) >> 23);
        let hit: AkMeshBinding = library.overrides[slot];
        if hit.material != 0 && hit.mesh == source {
            let item: AkMeshMaterial = library.materials[hit.material];
            let s: AkMaterialSurface = item.surface;
            let mut same: Bool = item.effect == mode && item.maps.normal_scale == edit.normal_scale && item.maps.occlusion == edit.occlusion;
            for j in 0..5 { if ak_material_image(m,j) != ak_material_image(item,j) { same = false; } }
            if same && item.diffuse.x == edit.color.x && item.diffuse.y == edit.color.y && item.diffuse.z == edit.color.z &&
                s.roughness == edit.roughness && s.metallic == edit.metallic && s.opacity == edit.opacity &&
                s.emission.x == edit.emission.x && s.emission.y == edit.emission.y && s.emission.z == edit.emission.z {
                return AkMeshBinding(mesh,hit.material);
            }
        }
        if !edit.enabled {
            let fallback: USize = len(&library.materials);
            push(&mut library.materials,m);
            if standard { library.pine_default = fallback; }
            return AkMeshBinding(mesh,fallback);
        }
        m.maps.normal_scale = edit.normal_scale;
        m.maps.occlusion = edit.occlusion;
        m.diffuse = edit.color;
        m.surface.roughness = edit.roughness;
        m.surface.metallic = edit.metallic;
        m.surface.emission = edit.emission;
        m.surface.opacity = edit.opacity;
        m.surface.blend = edit.opacity < 1.0;
        let index: USize = len(&library.materials);
        push(&mut library.materials,m);
        library.overrides[slot] = AkMeshBinding(source,index);
        return AkMeshBinding(mesh,index);
    }

    fn ak_mesh_sprite(library: &mut AkMeshLibrary, texture: USize, animated: Bool) -> USize {
        if animated { library.animated = true; }
        if len(&library.sprite_slots) <= texture { resize(&mut library.sprite_slots,texture+1); }
        if library.sprite_slots[texture] == 0 {
            let mut item: AkMeshMaterial = ak_mesh_material(AkVec3(1.0,1.0,1.0));
            item.texture.index = texture;
            item.texture.clamp_ = true;
            library.sprite_slots[texture] = len(&library.materials);
            push(&mut library.materials,item);
        }
        return library.sprite_slots[texture];
    }

    fn ak_mesh_workers(library: &mut AkMeshLibrary, count: USize, grain: USize) -> Unit {
        let mut size: USize = count;
        if !library.workers.serial && size < 128 && len(&library.workers.pool) == 0 {
            for i in 0..len(&library.bindings) {
                let mesh: USize = library.bindings[i].mesh;
                if mesh < len(&library.meshes) && len(&library.meshes[mesh].vertices) >= 2048 { size = 128; break; }
            }
        }
        ak_frame_workers(&mut library.workers,size,grain);
    }

    fn ak_mesh_library() -> AkMeshLibrary {
        let mut library: AkMeshLibrary = zero<AkMeshLibrary>();
        library.linear = ak_texture_linear();
        push(&mut library.textures,zero<AkTexture>());
        push(&mut library.materials,ak_mesh_material(AkVec3(0.72,0.78,0.88)));
        for i in 0..10 { push(&mut library.meshes, ak_mesh_build(cast<U32>(i))); }
        return move library;
    }
}
