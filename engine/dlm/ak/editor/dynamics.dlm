module ak.editor.dynamics
import ak.editor.view
import ak.simulation
import ak.vk_physics
import ak.profile_export
import ak.timeline
import ak.settings
import ak.level_runtime
import ak.level_overlay

native {
    record AkPhysicsPanel repr(C) {
        open: Bool; selected: AkEntityId; shape: USize; channel: USize;
        mode: USize; axis: USize; amount: F32; radius: F32; tested: Bool; affected: USize;
        owner: AkEntityId; tick: U64; contact: AkContactInfo; point: AkWorldPosition;
    }

    fn ak_physics_monitor(p: &mut AkPhysicsPanel, scene: &AkScene, id: AkEntityId, tick: U64) -> Unit {
        if p.owner.index != id.index || p.owner.generation != id.generation {
            p.contact = zero<AkContactInfo>(); p.owner = id; p.tested = false;
        }
        if id.index == 0 || len(&scene.physics.events) == 0 { return; }
        let who: AkScriptRef = ak_script_ref(id);
        let reader: AkScriptWorld = ak_script_world(scene,who);
        let mut cursor: USize = 0;
        while cursor < len(&scene.physics.events) {
            let hit: AkContactInfo = ak_world_contact(&reader,who,cursor);
            if !hit.valid { break; }
            cursor = hit.next;
            // Keep the peak readable during resting contacts. New entries and exits take priority.
            let stay: Bool = hit.code == 1 || hit.code == 4;
            if stay && p.contact.valid && p.contact.impulse > hit.impulse && tick-p.tick < 45 { continue; }
            if p.tick == tick && p.contact.valid && p.contact.impulse > hit.impulse { continue; }
            p.contact = hit; p.tick = tick; p.point = scene.physics.events[hit.next-1].point;
        }
    }


    record AkPlaySession repr(C) {
        flow: AkFlow; stage: AkLevelStage; resident: AkResidency; images: AkRenderStore;
        original_assets: Buffer<AkMeshLibrary>; settings: AkProjectSettings; entered: U64;
        preferences: AkPreferences; controls: AkControlState; pad: AkPadDevice;
        physics_panel: AkPhysicsPanel;
        scripts: Buffer<U8>; panel: Bool; focus: USize; inspect: USize;
        break_tick: U64; break_code: U32; break_event: Bool; invalid: Bool;
        original: AkEditState; active: Bool; paused: Bool; ticks: U64;
        config: AkClockConfig; timing: AkFrameTiming; previous: U64;
        players: Buffer<AkEntityId>; camera: AkRasterCamera; game: AkGameState; media: AkMediaState;
    }

    fn ak_body_controller(scene: &AkScene, body: USize) -> USize {
        for i in 0..len(&scene.characters.controllers) {
            if scene.characters.controllers[i].body == body { return i; }
        }
        return len(&scene.characters.controllers);
    }

    fn ak_body_label(field_: USize) -> Utf8 {
        if field_ >= 132 {
            let names: Array<Utf8,15> = array<Array<Utf8,15>>("Character","Speed","Jump m/s","Ground acc","Air acc",
                "Gravity","Step","Snap","Slope deg","Move X","Move Y","Move Z","Radius","Half shaft","Skin");
            return names[field_-132];
        }
        let labels: Array<Utf8,12> = array<Array<Utf8,12>>("Body","Collider","Mass","Damping","Gravity",
            "Friction","Bounce","Velocity X","Velocity Y","Velocity Z","Sleep","CCD");
        return labels[field_-37];
    }

    fn ak_body_key(field_: USize) -> Utf8 {
        if field_ >= 132 {
            let names: Array<Utf8,15> = array<Array<Utf8,15>>("character","char.speed","char.jump","char.accel","char.air",
                "char.gravity","char.step","char.snap","char.slope","char.x","char.y","char.z","char.radius","char.half","char.skin");
            return names[field_-132];
        }
        let keys: Array<Utf8,12> = array<Array<Utf8,12>>("body.type","body.shape","body.mass","body.damping",
            "body.gravity","body.friction","body.restitution","velocity.x","velocity.y","velocity.z","body.sleep","body.ccd");
        return keys[field_-37];
    }

    fn ak_body_kind(kind: U32) -> Utf8 {
        if kind == 0 { return "static"; }
        if kind == 1 { return "kinematic"; }
        return "dynamic";
    }

    fn ak_body_shape(kind: U32) -> Utf8 {
        let shapes: Array<Utf8,5> = array<Array<Utf8,5>>("sphere","box","aabb","capsule","bounds");
        return shapes[cast<USize>(kind)];
    }

    fn ak_body_collider(physics: &AkPhysicsWorld, body: USize) -> USize {
        for i in 0..len(&physics.colliders) {
            if physics.colliders[i].body == body { return i; }
        }
        return len(&physics.colliders);
    }

    fn ak_body_text(doc: &AkDocument, field_: USize, compact: Bool) -> Buffer<U8> {
        let world: &AkPhysicsWorld = &doc.live.scene.physics;
        let slot: USize = ak_physics_body_slot(world,doc.live.selected);
        if slot == len(&world.bodies) { return ak_text_copy(utf8_bytes("none")); }
        let body: AkPhysicsBody = world.bodies[slot];
        if field_ >= 132 {
            let at: USize = ak_body_controller(&doc.live.scene,slot);
            if at == len(&doc.live.scene.characters.controllers) { return ak_text_copy(utf8_bytes("none")); }
            let c: AkCharacterController = doc.live.scene.characters.controllers[at];
            if field_ == 132 {
                if c.flags == 3 { return ak_text_copy(utf8_bytes("player")); }
                if c.flags == 1 { return ak_text_copy(utf8_bytes("npc")); }
                return ak_text_copy(utf8_bytes("disabled"));
            }
            let cfg: AkCharacterConfig = c.config;
            let hull: AkPhysicsCollider = world.colliders[c.collider];
            let props: Array<F32,14> = array<Array<F32,14>>(cfg.speed,cfg.jump_speed,cfg.acceleration,cfg.air_acceleration,
                cfg.gravity_scale,cfg.step,cfg.snap,cfg.slope_degrees,c.desired.x,c.desired.y,c.desired.z,hull.radius,hull.half_height,cfg.skin);
            return ak_property_decimal(cast<F64>(props[field_-133]),compact);
        }
        if field_ == 37 { return ak_text_copy(utf8_bytes(ak_body_kind(body.kind))); }
        if field_ == 38 {
            let at: USize = ak_body_collider(world,slot);
            if at == len(&world.colliders) { return ak_text_copy(utf8_bytes("none")); }
            return ak_text_copy(utf8_bytes(ak_body_shape(world.colliders[at].kind)));
        }
        if field_ == 47 || field_ == 48 {
            let mut bit: U32 = 2;
            if field_ == 48 { bit = 4; }
            if (body.flags & bit) != 0 { return ak_text_copy(utf8_bytes("1")); }
            return ak_text_copy(utf8_bytes("0"));
        }
        let values: Array<F32,8> = array<Array<F32,8>>(body.mass,body.damping,body.gravity_scale,
            body.friction,body.restitution,body.velocity.x,body.velocity.y,body.velocity.z);
        return ak_property_decimal(cast<F64>(values[field_-39]),compact);
    }

    fn ak_body_fit(doc: &AkDocument, shape: U32, previous: AkPhysicsCollider) -> AkPhysicsCollider {
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let bounds: AkAabb = ak_view_bounds(doc,slot);
        let scale: AkVec3 = doc.live.scene.world.entities[slot].transform.value.scale;
        let scaled: AkVec3 = ak_raster_product(ak_geo_extents(bounds),scale);
        let mut c: AkPhysicsCollider = previous;
        c.kind = shape;
        c.center = ak_raster_product(ak_geo_center(bounds),scale);
        c.rotation = ak_geo_quat_identity();
        c.extent = AkVec3(ak_geo_max_scalar(abs(scaled.x),0.001),ak_geo_max_scalar(abs(scaled.y),0.001),
            ak_geo_max_scalar(abs(scaled.z),0.001));
        c.radius = ak_geo_max_scalar(c.extent.x,c.extent.z);
        c.half_height = 0.0;
        if shape == 0 { c.radius = ak_geo_max_scalar(c.radius,c.extent.y); }
        if shape == 3 { c.half_height = ak_geo_max_scalar(0.0,c.extent.y-c.radius); }
        return c;
    }

    fn ak_body_change(doc: &AkDocument, field_: USize, text: Slice<U8>, change: &mut AkBodyChange) -> Bool {
        let physics: &AkPhysicsWorld = &doc.live.scene.physics;
        let slot: USize = ak_physics_body_slot(physics,doc.live.selected);
        let existing: Bool = slot < len(&physics.bodies);
        if !existing && field_ != 37 && field_ != 132 { return false; }
        let mut body: AkPhysicsBody = zero<AkPhysicsBody>();
        let mut c: AkPhysicsCollider = zero<AkPhysicsCollider>();
        let shape: USize = ak_body_collider(physics,slot);
        if existing { body = physics.bodies[slot]; }
        else {
            body.entity = doc.live.selected;
            body.rotation = ak_geo_quat_identity();
            body.flags = 3;
            body.mass = 1.0;
            body.damping = 0.05;
            body.gravity_scale = 1.0;
            body.friction = 0.5;
        }
        if shape < len(&physics.colliders) { c = physics.colliders[shape]; }
        else {
            c.flags = 1;
            c.layer = 1;
            c.mask = 4294967295;
            c.event_mask = 4294967295;
            c.contact_offset = 0.01;
            c.material = AkPhysicsMaterial(0.6,body.friction,body.restitution,0.0,1000.0,1.0,0,0);
        }
        if field_ >= 132 {
            let at: USize = ak_body_controller(&doc.live.scene,slot);
            let mut item: AkCharacterController = zero<AkCharacterController>();
            let present: Bool = at < len(&doc.live.scene.characters.controllers);
            if present { item = doc.live.scene.characters.controllers[at]; }
            else if field_ != 132 { return false; }
            change.control = true;
            if field_ == 132 {
                if ak_text_equal(text,utf8_bytes("none")) {
                    if !present { return false; }
                    item.flags = 0;
                    body.velocity = zero<AkVec3>();
                } else {
                    if ak_text_equal(text,utf8_bytes("player")) { item.flags = 3; }
                    else if ak_text_equal(text,utf8_bytes("npc")) { item.flags = 1; }
                    else { return false; }
                    if !present {
                        body.kind = 1;
                        body.force = zero<AkVec3>();
                        body.velocity = zero<AkVec3>();
                        if shape == len(&physics.colliders) || c.kind != 3 {
                            c = ak_body_fit(doc,3,c);
                            c.radius = ak_pc_max(0.125,c.radius);
                            change.replace_shape = true;
                        }
                        let height: F32 = c.radius+c.half_height;
                        item.config = AkCharacterConfig(ak_pc_min(0.02,c.radius*0.15),ak_pc_min(0.35,height*0.45),
                            ak_pc_min(0.20,height*0.35),48.0,5.0,30.0,9.0,1.0,5.2,6,14);
                    }
                }
            } else {
                let v: F32 = parse_decimal_f32(text);
                if !is_finite(v) { return false; }
                if field_ == 133 { item.config.speed = v; }
                else if field_ == 134 { item.config.jump_speed = v; }
                else if field_ == 135 { item.config.acceleration = v; }
                else if field_ == 136 { item.config.air_acceleration = v; }
                else if field_ == 137 { item.config.gravity_scale = v; }
                else if field_ == 138 { item.config.step = v; }
                else if field_ == 139 { item.config.snap = v; }
                else if field_ == 140 { item.config.slope_degrees = v; }
                else if field_ <= 143 { ak_edit_set_axis(&mut item.desired,field_-141,v); }
                else if field_ == 146 { item.config.skin = v; }
                else {
                    if shape != item.collider { return false; }
                    if field_ == 144 { c.radius = v; }
                    else { c.half_height = v; }
                    change.replace_shape = true;
                }
            }
            change.controller = item;
        } else if field_ == 37 {
            if ak_text_equal(text,utf8_bytes("none")) { change.remove = true; }
            else {
                let mut kind: U32 = 0;
                while kind < 3 && !ak_text_equal(text,utf8_bytes(ak_body_kind(kind))) { kind = kind+1; }
                if kind == 3 { return false; }
                body.kind = kind;
                if kind == 2 && body.mass <= 0.0 { body.mass = 1.0; }
                if kind == 0 { body.velocity = zero<AkVec3>(); body.force = zero<AkVec3>(); }
                if !existing {
                    let e: &AkEntity = &doc.live.scene.world.entities[cast<USize>(body.entity.index)-1];
                    let mesh: U32 = ak_mesh_kind(slice(&e.mesh.mesh,0,len(&e.mesh.mesh)));
                    let mut fit: U32 = 1;
                    if mesh == 4 { fit = 0; }
                    if mesh == 6 { fit = 3; }
                    change.replace_shape = true;
                    c = ak_body_fit(doc,fit,c);
                }
            }
        } else if field_ == 38 {
            change.replace_shape = true;
            if ak_text_equal(text,utf8_bytes("none")) { change.drop_shape = true; }
            else {
                let mut kind: U32 = 0;
                while kind < 5 && !ak_text_equal(text,utf8_bytes(ak_body_shape(kind))) { kind = kind+1; }
                if kind == 5 { return false; }
                c = ak_body_fit(doc,kind,c);
            }
        } else if field_ == 47 || field_ == 48 {
            let mut bit: U32 = 2;
            if field_ == 48 { bit = 4; }
            if ak_text_equal(text,utf8_bytes("1")) { body.flags = body.flags | bit; }
            else if ak_text_equal(text,utf8_bytes("0")) { body.flags = body.flags & ~bit; }
            else { return false; }
        } else {
            let value: F32 = parse_decimal_f32(text);
            if !is_finite(value) { return false; }
            if field_ == 39 { body.mass = value; }
            else if field_ == 40 { body.damping = value; }
            else if field_ == 41 { body.gravity_scale = value; }
            else if field_ == 42 {
                body.friction = value;
                c.material.friction = value;
                c.material.static_friction = ak_geo_max_scalar(c.material.static_friction,value);
                change.replace_shape = shape < len(&physics.colliders);
            } else if field_ == 43 {
                body.restitution = value;
                c.material.restitution = value;
                change.replace_shape = shape < len(&physics.colliders);
            } else if field_ >= 44 && field_ <= 46 {
                ak_edit_set_axis(&mut body.velocity,field_-44,value);
                if !is_finite(ak_geo_length_squared(body.velocity)) { return false; }
            } else { return false; }
        }
        body.sleep_time = 0.0;
        body.sleeping = false;
        change.enabled = true;
        change.body = body;
        change.collider = c;
        return true;
    }

    fn ak_body_edit(doc: &mut AkDocument, field_: USize, text: Slice<U8>) -> Bool {
        if field_ < 37 || (field_ > 48 && field_ < 132) || field_ > 146 || ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let mut change: AkBodyChange = zero<AkBodyChange>();
        if !ak_body_change(&*doc,field_,text,&mut change) {
            return ak_edit_fail(doc,"Invalid value for",utf8_bytes(ak_body_key(field_)),0);
        }
        let before: Buffer<U8> = ak_body_text(&*doc,field_,false);
        if field_ != 38 && ak_edit_equal(&before,text) { return true; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        if !ak_edit_rebuild_physics(&mut next.scene,&doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>(),change) {
            return ak_edit_fail(doc,"Incompatible body, collider or controller",utf8_bytes(ak_body_key(field_)),0);
        }
        return ak_edit_commit(doc,move next,false);
    }

    fn ak_play_start(session: &mut AkPlaySession, doc: &mut AkDocument) -> Bool {
        if session.active { return true; }
        let settings: Buffer<U8> = ak_edit_settings(&*doc);
        let loaded: AkSettingsLoad = ak_settings_load(slice(&settings,0,len(&settings)),true);
        if loaded.status != 0 { return ak_edit_fail(doc,"Invalid project settings",utf8_bytes(""),loaded.status); }
        let mut copy: AkEditState = ak_edit_branch(&doc.live);
        if !ak_tree_compile(&mut copy.scene.world) { return ak_edit_fail(doc,"Invalid hierarchy",utf8_bytes(""),0); }
        if !ak_edit_physics(&mut copy.scene,&doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) { return false; }
        ak_modules_start(&mut copy.scene);
        copy.revision = doc.live.revision;
        ak_edit_exchange(&mut doc.live,&mut copy);
        session.original = move copy;
        session.settings = move loaded.value;
        session.entered = 0;
        session.active = true;
        session.paused = false;
        session.ticks = 0;
        session.physics_panel.owner = zero<AkEntityId>(); session.physics_panel.tested = false;
        session.physics_panel.contact = zero<AkContactInfo>();
        session.camera = ak_shot_camera(&doc.live.scene.world,1,1,session.settings.reversed_z,0.0);
        session.players = ak_simulation_players(&doc.live.scene.world);
        let authored: USize = len(&doc.live.scene.world.entities);
        session.game = ak_scripts_start(&mut doc.live.scene);
        let count: USize = len(&doc.live.scene.world.entities);
        if count > authored {
            resize(&mut doc.library.bindings,count); resize(&mut doc.library.rotations,count);
            for at in authored..count {
                let base: USize = cast<USize>(doc.live.scene.world.entities[at].life.source.index)-1;
                doc.library.bindings[at] = doc.library.bindings[base];
                doc.library.rotations[at] = doc.library.rotations[base];
            }
        }
        session.invalid = false;
        session.inspect = 0;
        if !ak_scripts_open(&mut session.game,&doc.live.scene,slice(&session.scripts,0,len(&session.scripts))) {
            let code: I32 = session.game.host.fault;
            ak_play_stop(session,doc,false);
            session.panel = true;
            return ak_edit_fail(doc,ak_script_reason(code),utf8_bytes(""),code);
        }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
        if !ak_media_open(&mut session.media,&mut doc.live.scene.world,&mut session.game.host,&mut source) {
            let code: I32 = session.media.mixer.bank.status;
            let file: Buffer<U8> = ak_edit_copy(&session.media.mixer.bank.error);
            ak_play_stop(session,doc,false);
            return ak_edit_fail(doc,"Cannot start scene audio or Timeline",slice(&file,0,len(&file)),code);
        }
        let directory: Buffer<U8> = ak_preferences_directory(slice(&settings,0,len(&settings)));
        let profile: Buffer<U8> = ak_asset_join(slice(&directory,0,len(&directory)),utf8_bytes("player.akuser"));
        session.preferences = ak_preferences_default();
        ak_preferences_load(&mut session.preferences,slice(&profile,0,len(&profile)));
        ak_preferences_mixer(&session.preferences,&mut session.media.mixer);
        session.controls = zero<AkControlState>();
        session.game.host.break_tick = session.break_tick;
        session.game.host.break_event = session.break_event;
        session.game.host.break_code = session.break_code;
        for i in 0..len(&session.game.host.instances) {
            let item: AkScriptInstance = session.game.host.instances[i];
            if item.id.index == doc.live.selected.index && item.slot == session.focus { session.inspect = i; }
        }
        // Enter the same residency path as Player only for authored stream sources.
        // Keep the edit-time bindings intact for Stop, Apply and failed loads.
        for i in 0..len(&doc.live.scene.world.regions) {
            let at: USize = cast<USize>(doc.live.scene.world.regions[i])-1;
            if (doc.live.scene.world.entities[at].region.mode & U32(1)) == 0 { continue; }
            session.resident = ak_residency_create(&doc.live.scene.world,&session.settings);
            ak_residency_drain(&mut session.resident,&source,&doc.live.scene.world,session.camera.position);
            if session.resident.issue.status != 0 {
                let code: I32 = session.resident.issue.status;
                let file: Buffer<U8> = ak_edit_copy(&session.resident.issue.path);
                ak_play_stop(session,doc,false);
                return ak_edit_fail(doc,"Cannot stream initial region",slice(&file,0,len(&file)),code);
            }
            push(&mut session.original_assets,move doc.library);
            doc.library = move session.resident.library;
            session.resident.library = zero<AkMeshLibrary>();
            break;
        }
        doc.library.canvas_time = 0.0;
        session.config = ak_clock_config(session.settings.clock);
        session.timing = ak_clock_reset(session.config);
        session.previous = os_monotonic_ns();
        return true;
    }

    // Apply Play copies motion and script edits. Rehydrate only fields hidden
    // by module switches, keyed by generation so a reused slot stays untouched.
    fn ak_play_restore_modules(scene: &mut AkScene, original: &AkScene) -> Unit {
        for row in 0..len(&scene.world.order) {
            let id: AkEntityId = ak_ecs_id_at(&scene.world,row);
            let at: USize = cast<USize>(id.index)-1;
            let mask: U32 = scene.world.entities[at].modules;
            if mask == 0 || ak_ecs_row(&original.world,id) == 0 { continue; }
            let source: &AkEntity = &original.world.entities[at];
            let e: &mut AkEntity = &mut scene.world.entities[at];
            if (mask & U32(4)) != 0 { e.components = e.components | (source.components & U32(80)); }
            if (mask & U32(8)) != 0 { e.components = e.components | (source.components & U32(4)); }
            if (mask & U32(16)) != 0 { e.components = e.components | (source.components & U32(8)); }
            if (mask & U32(64)) != 0 { e.surface.enabled = source.surface.enabled; }
            if (mask & U32(256)) != 0 { e.emitter.mode = source.emitter.mode; }
            if (mask & U32(512)) != 0 { e.script = source.script; }
            if (mask & U32(1024)) != 0 {
                let b: USize = ak_physics_body_slot(&scene.physics,id);
                let old: USize = ak_physics_body_slot(&original.physics,id);
                if b < len(&scene.physics.bodies) && old < len(&original.physics.bodies) {
                    scene.physics.bodies[b].flags = (scene.physics.bodies[b].flags & ~U32(1)) | (original.physics.bodies[old].flags & U32(1));
                }
            }
            if (mask & U32(16384)) != 0 { e.health = source.health; }
            if (mask & U32(32768)) != 0 { e.weapon = source.weapon; }
            if (mask & U32(131072)) != 0 && len(&e.behaviours) == len(&source.behaviours) {
                for j in 0..len(&e.behaviours) { e.behaviours[j].enabled = source.behaviours[j].enabled; }
            }
        }
    }

    fn ak_play_stop(session: &mut AkPlaySession, doc: &mut AkDocument, apply: Bool) -> Bool {
        if !session.active { return false; }
        if apply && session.flow.activated != 0 { return ak_edit_fail(doc,"Cannot apply a different level to the source scene",utf8_bytes(""),0); }
        ak_flow_cancel(&mut session.flow);
        session.stage = zero<AkLevelStage>();
        session.resident = zero<AkResidency>();
        session.images = zero<AkRenderStore>();
        if len(&session.original_assets) != 0 {
            doc.library = move session.original_assets[0];
            session.original_assets[0] = zero<AkMeshLibrary>();
            session.original_assets = buffer<AkMeshLibrary>(0);
        }
        let before: I32 = session.game.host.fault;
        let valid: Bool = ak_scripts_close(&mut session.game,&mut doc.live.scene) && !session.invalid;
        doc.live.scene.world.foliage = zero<AkFoliage>();
        doc.live.scene.world.schedule = zero<AkSimSchedule>();
        if doc.live.scene.world.simulation.stats.sources != 0 {
            doc.live.scene.world.simulation = zero<AkSimRegions>();
            ak_sim_bind_bodies(&mut doc.live.scene);
        }
        ak_pool_strip(&mut doc.live.scene);
        let n: USize = len(&session.original.scene.world.entities);
        if len(&doc.library.bindings) > n { resize(&mut doc.library.bindings,n); }
        if len(&doc.library.rotations) > n { resize(&mut doc.library.rotations,n); }
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { doc.live.selected = session.original.selected; }
        let mut result: AkEditState = move session.original;
        ak_edit_exchange(&mut doc.live,&mut result);
        session.media = zero<AkMediaState>();
        session.active = false;
        session.flow = zero<AkFlow>();
        doc.library.canvas_time = 0.0;
        session.paused = false;
        if before == 0 && session.game.host.fault != 0 {
            return ak_edit_fail(doc,ak_script_reason(session.game.host.fault),utf8_bytes(""),session.game.host.fault);
        }
        if apply && !valid { return ak_edit_fail(doc,"Discarded invalid simulation",utf8_bytes(""),session.game.host.fault); }
        if apply && session.ticks != 0 {
            ak_play_restore_modules(&mut result.scene,&doc.live.scene);
            for i in 0..len(&result.scene.world.order) {
                let at: USize = cast<USize>(result.scene.world.order[i])-1;
                result.scene.world.entities[at].fx_state = zero<AkVfxState>();
            }
            return ak_edit_commit(doc,move result,false);
        }
        return true;
    }

    fn ak_play_load(session: &mut AkPlaySession, doc: &mut AkDocument, wait: Bool) -> Bool {
        if session.flow.phase != 0 || len(&session.flow.flight) != 0 || session.stage.serial != session.flow.serial {
            let mut source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
            ak_level_pump(&mut session.flow,&mut session.stage,&mut source,&session.settings,
                slice(&session.scripts,0,len(&session.scripts)),false,true,wait);
            if session.flow.mode == 2 && session.flow.phase == 5 {
                if !ak_level_exchange(&mut session.flow,&mut session.stage,&mut doc.live.scene,&mut session.game,
                    &mut session.media,&mut session.resident,&mut session.images,&session.preferences) {
                    session.invalid = true; session.paused = true;
                    return ak_edit_fail(doc,"Level switch failed",utf8_bytes(""),session.game.host.fault);
                }
                if len(&session.original_assets) == 0 { push(&mut session.original_assets,move doc.library); }
                doc.library = move session.resident.library;
                session.resident.library = zero<AkMeshLibrary>();
                doc.live.selected = zero<AkEntityId>();
                doc.live.revision = wrapping_add(doc.live.revision,U64(1));
                session.players = ak_simulation_players(&doc.live.scene.world);
                session.camera = ak_shot_camera(&doc.live.scene.world,1,1,session.settings.reversed_z,0.0);
                session.timing = ak_clock_reset(session.config);
                session.previous = os_monotonic_ns(); session.entered = session.ticks;
                session.physics_panel.contact = zero<AkContactInfo>(); session.physics_panel.tested = false;
                session.inspect = 0; session.focus = 0;
                session.game.host.break_tick = session.break_tick;
                session.game.host.break_event = session.break_event;
                session.game.host.break_code = session.break_code;
            }
        }
        return ak_flow_notify(&mut session.flow,&mut session.game.host);
    }

    fn ak_play_stream(session: &mut AkPlaySession, doc: &mut AkDocument) -> Bool {
        if len(&session.original_assets) == 0 { return true; }
        let source: AkAssetSource = ak_asset_source_open(slice(&doc.root,0,len(&doc.root)),utf8_bytes(""));
        session.resident.library = move doc.library;
        if session.game.changed || len(&doc.live.scene.physics.bodies) != 0 {
            ak_player_track_game(&mut session.resident,&doc.live.scene,&session.game);
            ak_player_stream_bodies(&mut session.resident,&doc.live.scene);
        }
        ak_residency_update(&mut session.resident,&source,&doc.live.scene.world,session.camera.position,false);
        doc.library = move session.resident.library;
        session.resident.library = zero<AkMeshLibrary>();
        let issue: &AkRenderIssue = &session.resident.issue;
        if issue.status != 0 {
            session.invalid = true; session.paused = true;
            return ak_edit_fail(doc,"Cannot stream level",slice(&issue.path,0,len(&issue.path)),issue.status);
        }
        return true;
    }

    fn ak_play_advance(session: &mut AkPlaySession, doc: &mut AkDocument, command: AkCharacterInput) -> Bool {
        let mut off: AkProfile = zero<AkProfile>();
        return ak_play_profile(session,doc,command,&mut off);
    }

    fn ak_play_profile(session: &mut AkPlaySession, doc: &mut AkDocument, command: AkCharacterInput, p: &mut AkProfile) -> Bool {
        let mut off: AkVkPhysics = zero<AkVkPhysics>();
        return ak_play_profile_device(session,doc,command,p,&mut off);
    }

    fn ak_play_profile_device(session: &mut AkPlaySession, doc: &mut AkDocument, command: AkCharacterInput,
        p: &mut AkProfile, physics_: &mut AkVkPhysics) -> Bool {
        if !session.active || session.invalid || session.flow.mode != 0 { return false; }
        let simulation: U64 = ak_prof_start(&*p);
        if doc.library.ground.active && doc.library.ground.interactive && !doc.live.scene.world.foliage.active {
            let view: AkRasterCamera = ak_raster_camera(&doc.live.scene.world,1,1,session.camera.reversed_z);
            ak_forest_sync(&mut doc.live.scene.world,&doc.library,view.position);
        }
        if !ak_vk_simulation_jobs(physics_,&mut doc.live.scene,&mut session.game,command,session.config.fixed_delta,&doc.library.workers) {
            session.invalid = true; session.paused = true;
            if session.game.host.fault != 0 {
                session.panel = true; session.inspect = session.game.host.failed;
                return ak_edit_fail(doc,ak_script_reason(session.game.host.fault),utf8_bytes(""),session.game.host.fault);
            }
            return ak_edit_fail(doc,"Simulation paused. Invalid game or physics step",utf8_bytes(""),0);
        }
        if !ak_game_active(&session.game) {
            ak_physics_write_jobs(&doc.live.scene.physics,&mut doc.live.scene.world,&doc.library.workers,&mut session.game.jobs);
        }
        ak_prof_ecs(p,session.game.jobs);
        session.ticks = session.ticks+1;
        if session.panel && session.physics_panel.open {
            ak_physics_monitor(&mut session.physics_panel,&doc.live.scene,doc.live.selected,session.ticks);
        }
        let selected: USize = cast<USize>(doc.live.selected.index);
        if selected != 0 && selected <= len(&doc.live.scene.world.entities) {
            let l: AkLifetime = doc.live.scene.world.entities[selected-1].life;
            if l.state == 5 || (l.source.index != 0 && ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0) {
                doc.live.selected = l.source;
            }
        }
        if session.game.host.pause {
            session.paused = true; session.panel = true;
            if session.game.host.hit != 0 { session.inspect = session.game.host.hit-1; }
            session.timing = ak_clock_reset(session.config);
        }
        doc.library.canvas_time = cast<F64>(session.ticks-session.entered)*session.config.fixed_delta;
        session.camera = ak_shot_camera(&doc.live.scene.world,1,1,session.camera.reversed_z,doc.library.canvas_time);
        ak_prof_end(p,2,simulation);
        let audio: U64 = ak_prof_start(&*p);
        if !ak_media_advance(&mut session.media,&mut doc.live.scene.world,&mut session.game.host,session.camera,session.config.fixed_delta) {
            session.invalid = true; session.paused = true;
            return ak_edit_fail(doc,"Timeline event queue overflow",utf8_bytes(""),-28);
        }
        ak_prof_end(p,3,audio);
        session.flow.ticks = session.ticks;
        ak_flow_script(&mut session.flow,&mut session.game.host);
        if session.flow.mode == 1 { session.paused = true; }
        let stream: U64 = ak_prof_start(&*p);
        let ok: Bool = ak_play_stream(session,doc);
        ak_prof_end(p,1,stream);
        if len(&session.original_assets) != 0 { ak_prof_stream(p,&session.resident); }
        ak_prof_regions(p,&doc.live.scene.world);
        ak_prof_ai(p,&session.game.ai);
        ak_prof_spatial(p,&doc.live.scene.physics,&session.game.ai);
        return ok;
    }
}
