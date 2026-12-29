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
    record AkMeshMaterial repr(C) { diffuse: AkVec3; texture: AkTextureMap; surface: AkMaterialSurface; maps: AkPbrMaps; shader: U32; effect: U32; }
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
        coarse: USize; size: USize; error: F32;
    }
    record AkCanopy repr(C) {
        crown: Buffer<AkCrownCluster>; reduced: Buffer<U32>; splats: Buffer<AkCrownVertex>;
        key: U64; ground_cover: Bool; height: F32; strength: F32; direction: F32; speed: F32; flutter: F32; hz: F32;
        transmission: F32; underside: U32;
        below: Array<F32,8>; tint: Buffer<U32>; wind: Buffer<U32>; capsules: Buffer<AkPlantCapsule>;
        meadow: Buffer<AkMeadowCluster>; padding: F32;
    }
    record AkTerrainBlock repr(C) { bounds: AkAabb; first: USize; count: USize; }
    record AkTerrainPatch repr(C) {
        bounds: AkAabb; x: USize; z: USize; width: USize; height: USize;
        begin_block: USize; end_block: USize;
        first: Array<USize,6>; count: Array<USize,6>; errors: Array<F32,6>;
    }
    record AkMesh repr(C) {
        patches: Buffer<AkTerrainPatch>; blocks: Buffer<AkTerrainBlock>;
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

    record AkMeshLibrary repr(C) {
        ground: AkGroundField;
        soil_maps: Buffer<USize>;
        policy: AkGpuPolicy; generation: U64; geometry_epoch: U64;
        ui_images: Buffer<USize>;
        meshes: Buffer<AkMesh>; materials: Buffer<AkMeshMaterial>; bindings: Buffer<AkMeshBinding>;
        textures: Buffer<AkTexture>; linear: Array<F32,256>; selection: AkMeshSelection;
        workers: AkFrameWorkers;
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

    record AkGroundImages repr(C) { tex: AkTexture; n: AkTexture; mr: AkTexture; em: AkTexture; pbr: Bool; }

    fn ak_mesh_land_images(t: &AkTerrain, base: AkVec3, linear: &Array<F32,256>) -> AkGroundImages {
        return ak_mesh_land_channels(t,t,base,linear);
    }

    record AkGroundPixel repr(C) { color: U32; normal: U32; packed: U32; glow: U32; }
    fn ak_mesh_land_pixel(l: &AkLandLayer, x: USize, z: USize) -> AkGroundPixel {
        let at: USize = ((z*l.repeats/4)%128)*128+(x*l.repeats/4)%128;
        let tex: U32 = l.pixels[at] | U32(0xff000000);
        if len(&l.pbr) != 49152 { return AkGroundPixel(tex,0,0,0); }
        return AkGroundPixel(tex,l.pbr[at] | U32(0xff000000),l.pbr[at+16384] | U32(0xff000000),l.pbr[at+32768] | U32(0xff000000));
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
                normals[i] = U32(0xff000000) | ak_soil_pack(norm,true);
                packed[i] = U32(0xff000000) | ak_soil_pack(orm,true);
                glow[i] = U32(0xff000000) | ak_soil_pack(emit,false);
            }
            pixels[i] = U32(0xff000000) | ak_texture_srgb(c.x) | (ak_texture_srgb(c.y) << 8) | (ak_texture_srgb(c.z) << 16);
        }
        let tex: AkTexture = ak_texture_build(AkImage(side,side,move pixels,true),linear);
        if pbr {
            let n: AkTexture = ak_texture_build_mode(AkImage(side,side,move normals,true),linear,true);
            let mr: AkTexture = ak_texture_build_mode(AkImage(side,side,move packed,true),linear,true);
            let em: AkTexture = ak_texture_build(AkImage(side,side,move glow,true),linear);
            return AkGroundImages(move tex,move n,move mr,move em,true);
        }
        let mut maps: AkGroundImages = zero<AkGroundImages>();
        maps.tex = move tex;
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
        let m: &mut AkMeshMaterial = &mut lib.materials[binding.material];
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

    fn ak_mesh_terrain(t: &AkTerrain) -> AkMesh {
        let mut m: AkMesh = zero<AkMesh>();
        m.bounds = ak_geo_empty_aabb();
        if !ak_terrain_valid(t.cells,t.span) { return move m; }
        let side: USize = t.cells+1;
        if len(&t.heights) != side*side { return move m; }
        resize(&mut m.vertices,side*side);
        resize(&mut m.indices,t.cells*t.cells*6);
        for z in 0..side {
            for x in 0..side {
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
                let mut u: F32 = cast<F32>(x)/cast<F32>(t.cells);
                let mut v: F32 = cast<F32>(z)/cast<F32>(t.cells);
                if len(&t.layers) != 0 { u = (u*512.0+0.5)/513.0; v = (v*512.0+0.5)/513.0; }
                else if len(&t.paint) != 0 { u = (cast<F32>(x)+0.5)/cast<F32>(side); v = (cast<F32>(z)+0.5)/cast<F32>(side); }
                m.vertices[z*side+x] = AkMeshVertex(p,n,u,1.0-v);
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
                push(&mut m.blocks,AkTerrainBlock(box_,start,at-start));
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
                error = ak_geo_max_scalar(error,abs(heights[row+x]-y));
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
            AkPbrMaps(zero<Array<USize,4>>(),0,1.0,1.0),0,0);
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
