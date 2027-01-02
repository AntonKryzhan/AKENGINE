module ak.editor.commands
import ak.replay
import ak.editor.vfx
import ak.editor.texgen_tools
import ak.editor.selection
import ak.editor.platform
import ak.script_library
import ak.editor.browser
import ak.editor.workbench
import ak.editor.publish
import ak.editor.scripts
import ak.editor.numbers
import ak.editor.recovery
import ak.input
import ak.profile_view
import ak.vk_deferred
import ak.assets
import ak.editor.text_input
import ak.editor.graphics
import ak.editor.land_stream

native {
    record AkPalette repr(C) { ids: Array<U32,95>; count: USize; selected: USize; }

    record AkNodeMenu repr(C) {
        mode: USize; x: I32; y: I32; source: USize; dest: USize; pin: USize;
        query: Buffer<U8>; results: Buffer<USize>; selected: USize; first: USize;
    }

    record AkArmsPanel repr(C) { open: Bool; page: USize; library: Bool; list: USize; depth: F32; angle: F32; distance: F32; wear: F32; }
    record AkHealthPanel repr(C) {
        open: Bool; kind: U32; amount: F32; radius: F32; radial: Bool;
    }

    record AkPoolPanel repr(C) {
        open: Bool; target: AkEntityId; revision: U64; draft: AkPoolProfile; page: USize;
    }

    record AkQueryPanel repr(C) {
        open: Bool; revision: U64; mode: USize; axis: USize; page: USize;
        range: F32; radius: F32; layers: U32; triggers: Bool; include_self: Bool;
    }

    fn ak_query_defaults() -> AkQueryPanel {
        return AkQueryPanel(true,1,0,0,0,25.0,0.5,U32(0xffffffff),false,false);
    }

    record AkScrollDrag repr(C) { target: USize; top: I32; travel: I32; offset: I32; limit: USize; }
    record AkPrefabStage repr(C) {
        active: Bool; scene: AkDocument; view: AkView; path: Buffer<U8>;
        owner: AkEntityId; folded: Buffer<AkEntityId>; selection: AkSelection; trail: AkSelectionTrail;
    }

    record AkGradePanel repr(C) {
        open: Bool; before: Bool; dirty: Bool; drag: USize; space: USize;
        values: Array<F32,11>; input: Buffer<U32>; result: Buffer<U32>; disk: Buffer<U32>; plots: Buffer<U32>;
        base: AkColorLut; baked: AkColorLut; saved: Array<F32,11>; saved_space: USize; resume: Bool;
        gpu: Bool; hdr: Bool; frame: U64; preview: AkColorLut;
        black: USize; white: USize; samples: USize;
    }

    record AkImportPanel repr(C) { open: Bool; path: Buffer<U8>; settings: AkTextureImport; failed: Bool; }

    record AkEditor repr(C) {
        importer: AkImportPanel;
        studio: RawFnPtr; studio_path: Buffer<U8>; studio_source: U64;
        grade: AkGradePanel;
        stage: AkPrefabStage;
        scroll: AkScrollDrag;
        preview: AkFrameBuffer; preview_id: AkEntityId; preview_asset: U64; preview_revision: U64; preview_time: U64;
        query: AkQueryPanel; pools: AkPoolPanel; health: AkHealthPanel; arms: AkArmsPanel;
        nodes_menu: AkNodeMenu; node_overview: Bool;
        selection: AkSelection; clipboard: AkEditState; text_clip: Buffer<U8>; native_window: USize;
        desk: AkDesk;
        graphics: AkGraphicsPanel;
        perf: AkProfile; meter: AkHud; capture: Bool; workers: USize; gpu: AkGpuPolicy;
        ui: AkUiDesign; media: AkMediaEditor; ai: AkAiEditor; fx: AkFxEditor;
        project: AkProject; project_panel: Bool; project_row: USize;
        browser: AkBrowser; drop: AkDrop; folded: Buffer<AkEntityId>;
        doc: AkDocument; play: AkPlaySession; colliders: Bool; recovery: AkRecovery; view: AkView; drag: AkDrag;
        input: AkInputState; bindings: Buffer<AkInputBinding>;
        field_: USize; text: Buffer<U8>; caret: AkCaret; palette: AkPalette; filter: Buffer<U8>;
        notice: Buffer<U8>; pending: U32; quit: Bool;
        hierarchy: USize; inspector: USize; reveal: Bool;
        files: Bool; scanned: Bool; manifest: AkAssetManifest;
        skeleton: Bool;
        sky_panel: Bool; sky_page: USize; sky_geo: Bool; sky_volume: USize;
        fx_solo: USize; fx_saved: Array<F32,82>;
        tex: AkTexGen; land: AkLandTools;
        terrain: AkLandStudio;
        number: AkNumberDrag;
        graph: AkGraphUI;
        material_panel: Bool; material_map: USize; material_field: USize; material_draft: AkSurfaceEdit;
        flight_step: I32;
    }

    fn ak_command_name(id: U32) -> Utf8 {
        if id >= 42 { return ak_desk_name(id); }
        let names: Array<Utf8,42> = array<Array<Utf8,42>>("editor.close","scene.new_entity","scene.new_mesh",
            "scene.new_camera","scene.new_light","scene.delete_selection","scene.save","scene.load","assets.rescan",
            "edit.undo","edit.redo","edit.duplicate_selection","viewport.focus_selection","viewport.reset",
            "viewport.toggle_grid_snap","selection.previous","selection.next","selection.rename","tools.translate",
            "tools.rotate","tools.scale","tools.space_world","tools.space_local","view.scene_2d","view.scene_3d",
            "view.frame_all","view.axis_top","view.axis_front","view.axis_right",
            "scene.save_as","scene.checkpoint","scene.recover","view.colliders","scene.new_sprite","scene.new_camera2d",
            "scene.export_game","scene.new_2d","scene.new_3d","scene.open","scene.new_particles2d","scene.new_particles3d","view.profiler");
        return names[cast<USize>(id)];
    }

    fn ak_command_enabled(doc: &AkDocument, id: U32) -> Bool {
        if id == 5 || id == 11 || id == 12 || id == 17 {
            return ak_ecs_row(&doc.live.scene.world,doc.live.selected) != 0;
        }
        if id == 9 { return doc.cursor > 0; }
        if id == 10 { return doc.cursor < doc.count; }
        if id == 15 || id == 16 || id == 25 { return len(&doc.live.scene.world.order) != 0; }
        return id <= 41;
    }

    fn ak_module_switch(k: USize) -> Bool {
        return k == 2 || k == 3 || k == 4 || k == 5 || k == 6 || k == 7 || k == 13 || k == 8 || k == 9 || k == 10 || k == 14 || k == 15 || k == 16 || k == 17 || k == 18;
    }
    fn ak_module_panel(k: USize) -> Bool { return k == 10 || (k >= 14 && k <= 17); }
    fn ak_module_header(k: USize) -> Bool { return ak_module_switch(k) || k == 11 || k == 12; }

    fn ak_module_open(app: &mut AkEditor, k: USize) -> Unit {
        app.play.panel = false;
        if k == 10 { ak_editor_physics_panel(app); }
        if k == 14 { ak_editor_health_panel(app); }
        if k == 15 { ak_editor_arms_panel(app,0); }
        if k == 16 { ak_editor_pool_panel(app); }
        if k == 17 { ak_editor_script_panel(app,false); }
    }

    fn ak_module_change(app: &mut AkEditor, k: USize, remove: Bool) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if app.play.active || !ak_module_header(k) || ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        let at: USize = cast<USize>(id.index)-1;
        if k == 18 {
            let mut r: AkRegionSource = app.doc.live.scene.world.entities[at].region;
            if r.mode == 0 { return false; }
            if remove { r = zero<AkRegionSource>(); }
            else { r.mode = r.mode ^ U32(8); }
            return ak_edit_region(&mut app.doc,r);
        }
        if remove {
            if k == 10 { return ak_body_edit(&mut app.doc,37,utf8_bytes("none")); }
            if k == 9 { return ak_edit_property(&mut app.doc,69,utf8_bytes("none")); }
            if k == 14 { return ak_editor_health_write(app,zero<AkHealthProfile>()); }
            if k == 15 { return ak_editor_weapon_write(app,zero<AkWeaponProfile>()); }
            if k == 16 { return ak_editor_pool_set(app,id,zero<AkPoolProfile>()); }
        }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        let bit: U32 = U32(1) << cast<U32>(k);
        if !remove {
            next.scene.world.entities[at].modules = next.scene.world.entities[at].modules ^ bit;
        } else {
            next.scene.world.entities[at].modules = next.scene.world.entities[at].modules & ~bit;
            if k == 2 {
                {
                    let mesh: &AkEntity = &next.scene.world.entities[at];
                    if mesh.terrain.cells != 0 || mesh.surface.enabled || mesh.emitter.mode != 0 || (mesh.components & U32(64)) != 0 {
                        return ak_edit_fail(&mut app.doc,"Remove dependent mesh components first",utf8_bytes(""),0);
                    }
                }
                if !ak_ecs_remove_component(&mut next.scene.world,id,16) { return false; }
                next.scene.world.entities[at].playback = zero<AkPlayback>();
            }
            if k == 3 && !ak_ecs_remove_component(&mut next.scene.world,id,4) { return false; }
            if k == 4 && !ak_ecs_remove_component(&mut next.scene.world,id,8) { return false; }
            if k == 6 {
                next.scene.world.entities[at].surface = zero<AkSurfaceEdit>();
                resize(&mut next.scene.world.entities[at].maps,0); resize(&mut next.scene.world.entities[at].shader,0);
            }
            if k == 8 {
                next.scene.world.entities[at].emitter = zero<AkEmitter>();
                next.scene.world.entities[at].vfx = zero<AkVfx>();
            }
            if k == 5 {
                let item: &mut AkEntity = &mut next.scene.world.entities[at];
                if item.emitter.mode != 0 { return ak_edit_fail(&mut app.doc,"Remove the particle emitter first",utf8_bytes(""),0); }
                item.components = item.components & ~U32(64);
                item.sprite = zero<AkSprite>();
                item.mesh.material = ak_text_copy(utf8_bytes("builtin:default"));
                ak_ecs_set_bounds(item,AkVec3(-0.5,-0.001,-0.5),AkVec3(0.5,0.001,0.5));
            }
            if k == 7 {
                next.scene.world.entities[at].playback = zero<AkPlayback>();
                next.scene.world.entities[at].modules = next.scene.world.entities[at].modules | U32(262144);
            }
            if k == 13 {
                let e: &mut AkEntity = &mut next.scene.world.entities[at];
                if e.family.children != 0 { return ak_edit_fail(&mut app.doc,"Move UI children to a different canvas first",utf8_bytes(""),0); }
                e.widget = zero<AkWidget>(); e.caption = buffer<U8>(0);
                e.family.parent = zero<AkEntityId>();
                next.scene.world.ui_revision = next.scene.world.ui_revision+1;
            }
            if k == 17 { resize(&mut next.scene.world.entities[at].behaviours,0); }
        }
        return ak_edit_apply(&mut app.doc,move next,remove && (k == 2 || k == 5 || k == 6 || k == 8 || k == 13),false);
    }

    fn ak_editor_script_panel(app: &mut AkEditor, query: Bool) -> Unit {
        app.play.panel = !app.play.panel || app.query.open != query || app.pools.open || app.play.physics_panel.open || app.health.open || app.arms.open;
        app.health.open = false; app.arms.open = false;
        app.play.physics_panel.open = false;
        app.pools.open = false;
        if query && app.query.revision == 0 { app.query = ak_query_defaults(); }
        app.query.open = query;
        app.sky_panel = false; app.material_panel = false; app.graph.open = false; app.land.open = false; app.land.brush = 0;
    }

    fn ak_editor_pool_panel(app: &mut AkEditor) -> Unit {
        let open: Bool = !app.play.panel || !app.pools.open;
        ak_editor_script_panel(app,false);
        app.play.panel = open; app.pools.open = open; app.pools.page = 0;
        app.pools.target = zero<AkEntityId>();
    }

    fn ak_editor_physics_panel(app: &mut AkEditor) -> Unit {
        let open: Bool = !app.play.panel || !app.play.physics_panel.open;
        ak_editor_script_panel(app,false);
        app.play.panel = open; app.play.physics_panel.open = open;
        if app.play.physics_panel.radius == 0.0 {
            app.play.physics_panel.mode = 2; app.play.physics_panel.axis = 4;
            app.play.physics_panel.amount = 10.0; app.play.physics_panel.radius = 5.0;
        }
    }

    fn ak_editor_health_panel(app: &mut AkEditor) -> Unit {
        let open: Bool = !app.play.panel || !app.health.open;
        ak_editor_script_panel(app,false);
        app.play.panel = open; app.health.open = open;
        if app.health.amount <= 0.0 { app.health.amount = 25.0; app.health.radius = 5.0; }
    }

    fn ak_editor_health_write(app: &mut AkEditor, p: AkHealthProfile) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        if p.maximum != 0.0 && !ak_health_allowed(&app.doc.live.scene,id,p) {
            return ak_edit_fail(&mut app.doc,"Hide and Destroy need a standalone object. Check the fragment pool.",utf8_bytes(""),0);
        }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        if !ak_edit_physics(&mut next.scene,&app.doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) { return false; }
        next.scene.world.entities[cast<USize>(id.index)-1].health = p;
        return ak_edit_commit(&mut app.doc,move next,false);
    }

    fn ak_editor_health_preset(app: &mut AkEditor, preset: USize) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 ||
            app.doc.live.scene.world.entities[cast<USize>(id.index)-1].health.maximum != 0.0 { return false; }
        let mut p: AkHealthProfile = zero<AkHealthProfile>();
        p.maximum = 100.0; p.delay = 3.0; p.speed = 6.0;
        if preset == 1 { p.armor = 50.0; p.resistance[0] = 25.0; p.resistance[3] = 20.0; }
        if preset == 2 { p.maximum = 25.0; p.response = 2; p.threshold = 10.0; p.impact = 1.0; }
        return ak_editor_health_write(app,p);
    }

    fn ak_health_value(p: AkHealthProfile, i: USize) -> F32 {
        let values: Array<F32,12> = array<Array<F32,12>>(p.maximum,p.armor,p.regeneration,p.delay,
            p.resistance[0],p.resistance[1],p.resistance[2],p.resistance[3],p.threshold,p.impact,cast<F32>(p.pieces),p.speed);
        return values[i];
    }

    fn ak_editor_health_number(app: &mut AkEditor, i: USize, raw: F64) -> Bool {
        if !is_finite(raw) || abs(raw) > 1.0e9 { return false; }
        let v: F32 = cast<F32>(raw);
        if i >= 12 {
            if !app.play.active || v <= 0.0 { return false; }
            if i == 12 { app.health.amount = v; } else { app.health.radius = v; }
            return true;
        }
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 || app.play.active { return false; }
        let mut p: AkHealthProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].health;
        if p.maximum <= 0.0 { return false; }
        if i == 0 { p.maximum = v; }
        if i == 1 { p.armor = v; }
        if i == 2 { p.regeneration = v; }
        if i == 3 { p.delay = v; }
        if i >= 4 && i < 8 { p.resistance[i-4] = v; }
        if i == 8 { p.threshold = v; }
        if i == 9 { p.impact = v; }
        if i == 10 {
            if raw < 1.0 || raw > 64.0 || floor(raw) != raw || p.fragments.index == 0 {
                return ak_edit_fail(&mut app.doc,"Select a fragment pool and enter 1 to 64 pieces",utf8_bytes(""),0);
            }
            p.pieces = cast<U32>(raw);
        }
        if i == 11 { p.speed = v; }
        if !ak_health_valid(p) {
            return ak_edit_fail(&mut app.doc,"Use positive HP, non-negative values and resistance from -100 to 100",utf8_bytes(""),0);
        }
        return ak_editor_health_write(app,p);
    }

    fn ak_editor_health_pool(app: &mut AkEditor, pool: AkEntityId) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        let mut p: AkHealthProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].health;
        if p.maximum == 0.0 { return false; }
        p.fragments = pool;
        if pool.index == 0 { p.pieces = 0; }
        else {
            if !ak_health_fragment_pool(&app.doc.live.scene,pool) || id.index == pool.index { return false; }
            let cap: U32 = app.doc.live.scene.world.entities[cast<USize>(pool.index)-1].life.profile.capacity;
            if p.pieces == 0 { p.pieces = 6; }
            if p.pieces > cap { p.pieces = cap; }
        }
        return ak_editor_health_write(app,p);
    }

    fn ak_editor_health_line(app: &mut AkEditor, key: Slice<U8>, arg: Slice<U8>) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        if ak_text_equal(key,utf8_bytes("add")) {
            if len(arg) == 0 { return ak_editor_health_preset(app,0); }
            if ak_text_equal(arg,utf8_bytes("armored")) { return ak_editor_health_preset(app,1); }
            if ak_text_equal(arg,utf8_bytes("breakable")) { return ak_editor_health_preset(app,2); }
            return false;
        }
        let mut p: AkHealthProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].health;
        if p.maximum == 0.0 { return false; }
        if ak_text_equal(key,utf8_bytes("remove")) && len(arg) == 0 { return ak_editor_health_write(app,zero<AkHealthProfile>()); }
        if ak_text_equal(key,utf8_bytes("pool")) {
            let n: AkTextNumber = ak_text_number(arg,10);
            if !n.valid || n.value > cast<U64>(len(&app.doc.live.scene.world.entities)) { return false; }
            if n.value == 0 { return ak_editor_health_pool(app,zero<AkEntityId>()); }
            let pool: AkEntityId = ak_pool_id(&app.doc.live.scene.world,cast<USize>(n.value)-1);
            return ak_editor_health_pool(app,pool);
        }
        if ak_text_equal(key,utf8_bytes("response")) {
            let modes: Array<Utf8,3> = array<Array<Utf8,3>>("keep","hide","destroy");
            for i in 0..3 {
                if ak_text_equal(arg,utf8_bytes(modes[i])) { p.response = cast<U32>(i); return ak_editor_health_write(app,p); }
            }
            return false;
        }
        let names: Array<Utf8,12> = array<Array<Utf8,12>>("maximum","armor","regen","delay","kinetic","heat","shock","blast",
            "threshold","impact","pieces","speed");
        for i in 0..12 {
            if ak_text_equal(key,utf8_bytes(names[i])) { return ak_editor_health_number(app,i,parse_decimal_f64(arg)); }
        }
        return false;
    }


    fn ak_editor_shape_number(app: &AkEditor) -> USize {
        let p: &AkPhysicsPanel = &app.play.physics_panel;
        if app.doc.live.selected.index != p.selected.index || app.doc.live.selected.generation != p.selected.generation { return 0; }
        return p.shape;
    }

    fn ak_editor_collider(app: &AkEditor, number: USize) -> AkColliderInfo {
        let who: AkScriptRef = ak_script_ref(app.doc.live.selected);
        let reader: AkScriptWorld = ak_script_world(&app.doc.live.scene,who);
        let mut c: AkColliderInfo = zero<AkColliderInfo>();
        for i in 0..number+1 {
            let at: USize = c.next;
            c = ak_world_collider(&reader,who,at);
            if !c.valid { break; }
        }
        return c;
    }

    fn ak_editor_shape_select(app: &mut AkEditor, number: USize) -> Bool {
        if !ak_editor_collider(&*app,number).valid { return false; }
        app.play.physics_panel.selected = app.doc.live.selected;
        app.play.physics_panel.shape = number;
        return true;
    }

    fn ak_editor_collision(app: &mut AkEditor, field_: USize, value: U32) -> Bool {
        if app.play.active || field_ > 5 || (field_ > 2 && value > 1) { return false; }
        let info: AkColliderInfo = ak_editor_collider(&*app,ak_editor_shape_number(&*app));
        if !info.valid { return false; }
        let mut c: AkPhysicsCollider = app.doc.live.scene.physics.colliders[info.index];
        if field_ == 0 { c.layer = value; }
        if field_ == 1 { c.mask = value; }
        if field_ == 2 { c.event_mask = value; }
        if field_ > 2 {
            let bit: U32 = U32(1) << cast<U32>(field_-3);
            c.flags = (c.flags & ~bit) | (bit*value);
            let controller: USize = ak_body_controller(&app.doc.live.scene,c.body);
            if controller < len(&app.doc.live.scene.characters.controllers) &&
                app.doc.live.scene.characters.controllers[controller].collider == info.index && c.flags != 1 {
                return ak_edit_fail(&mut app.doc,"Character controller needs a solid capsule",utf8_bytes(""),0);
            }
        }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        if !ak_edit_physics(&mut next.scene,&app.doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) { return false; }
        if info.index >= len(&next.scene.physics.colliders) || next.scene.physics.colliders[info.index].body != c.body { return false; }
        next.scene.physics.colliders[info.index] = c;
        return ak_edit_commit(&mut app.doc,move next,false);
    }

    fn ak_editor_arms_panel(app: &mut AkEditor, page: USize) -> Unit {
        let open: Bool = !app.play.panel || !app.arms.open || app.arms.page != page;
        ak_editor_script_panel(app,false);
        app.play.panel = open; app.arms.open = open; app.arms.page = page; app.arms.library = false;
        if app.arms.depth <= 0.0 { app.arms.depth = 25.0; }
    }

    fn ak_editor_weapon_write(app: &mut AkEditor, p: AkWeaponProfile) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,id) == 0 || (p.magazine != 0 && !ak_weapon_valid(p)) { return false; }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        next.scene.world.entities[cast<USize>(id.index)-1].weapon = p;
        return ak_edit_apply(&mut app.doc,move next,false,false);
    }

    fn ak_editor_barrier_write(app: &mut AkEditor, at: USize, c: AkPhysicsCollider) -> Bool {
        let m: AkPhysicsMaterial = c.material;
        if c.fracture.cells != 0 && (!ak_break_valid(c.fracture) || !ak_break_supported(&app.doc.live.scene,at)) { return false; }
        if app.play.active || (c.barrier.preset != 0 && (!ak_barrier_valid(c.barrier) || m.density <= 0.0 ||
            m.density > 100000.0 || m.static_friction < m.friction || m.static_friction > 8.0 || m.friction < 0.0 ||
            m.rolling < 0.0 || m.rolling > 8.0 || m.restitution < 0.0 || m.restitution > 1.0)) { return false; }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        if !ak_edit_physics(&mut next.scene,&app.doc.live.scene,zero<AkEntityId>(),zero<AkEntityId>()) ||
            at >= len(&next.scene.physics.colliders) || next.scene.physics.colliders[at].body != c.body { return false; }
        next.scene.physics.colliders[at] = c;
        return ak_edit_commit(&mut app.doc,move next,false);
    }

    fn ak_editor_solid_apply(c: &mut AkPhysicsCollider, preset: U32) -> Unit {
        if preset == 0 { c.barrier = zero<AkBarrier>(); c.fracture = zero<AkBreakProfile>(); }
        else {
            let p: AkSolidProfile = ak_solid_profile(preset);
            if c.fracture.cells != 0 { c.fracture = ak_break_default(preset); }
            c.barrier = AkBarrier(preset,p.sound,p.strength,p.modulus,p.loss,p.deformation,0.1,c.barrier.thickness,0.0);
            c.material.density = p.density; c.material.friction = p.friction;
            c.material.static_friction = p.friction*1.2; c.material.restitution = p.restitution;
            c.material.hardness = ak_pc_min(1000.0,p.strength); c.material.rolling = 0.01;
        }
    }

    fn ak_editor_solid(app: &mut AkEditor, preset: U32) -> Bool {
        let info: AkColliderInfo = ak_editor_collider(&*app,ak_editor_shape_number(&*app));
        if !info.valid || preset > 40 { return false; }
        let mut c: AkPhysicsCollider = app.doc.live.scene.physics.colliders[info.index];
        ak_editor_solid_apply(&mut c,preset);
        return ak_editor_barrier_write(app,info.index,c);
    }

    fn ak_editor_break(app: &mut AkEditor, enabled: Bool, style: U32) -> Bool {
        let info: AkColliderInfo = ak_editor_collider(&*app,ak_editor_shape_number(&*app));
        if !info.valid || style > 9 { return false; }
        let mut c: AkPhysicsCollider = app.doc.live.scene.physics.colliders[info.index];
        if !enabled { c.fracture = zero<AkBreakProfile>(); }
        else {
            if c.barrier.preset == 0 { ak_editor_solid_apply(&mut c,4); }
            if style == 0 || c.fracture.cells == 0 { c.fracture = ak_break_default(c.barrier.preset); }
            if style != 0 { c.fracture.style = style; }
        }
        return ak_editor_barrier_write(app,info.index,c);
    }

    fn ak_arms_value(p: AkWeaponProfile, c: AkPhysicsCollider, i: USize) -> F64 {
        if i == 39 { return cast<F64>(c.fracture.cells); }
        if i == 40 { return cast<F64>(c.fracture.budget); }
        if i == 41 { return cast<F64>(c.fracture.seed); }
        if i == 42 { return cast<F64>(c.fracture.grain); }
        if i == 43 { return cast<F64>(c.fracture.radius); }
        if i == 44 { return cast<F64>(c.fracture.threshold); }
        if i == 45 { return cast<F64>(c.fracture.toughness); }
        if i == 46 { return cast<F64>(c.fracture.stretch); }
        if i == 47 { return cast<F64>(c.fracture.specific); }
        if i == 48 { return cast<F64>(c.fracture.conductivity); }
        if i == 49 { return cast<F64>(c.fracture.soften); }
        if i == 50 { return cast<F64>(c.fracture.heat); }
        if i == 51 { return cast<F64>(c.fracture.latent); }
        if i == 52 { return cast<F64>(c.fracture.life); }
        if i == 53 { return cast<F64>(p.rotor.length*1000.0); }
        if i == 54 { return cast<F64>(p.rotor.rate); }
        if i == 55 { return cast<F64>(p.rotor.lift); }
        if i == 56 { return cast<F64>(p.rotor.align); }
        if i == 57 { return cast<F64>(p.rotor.specific); }
        if i == 58 { return cast<F64>(p.rotor.cooling); }
        if i == 59 { return cast<F64>(p.rotor.damping); }
        if i == 22 { return cast<F64>(p.layers); }
        let b: AkBarrier = c.barrier; let m: AkPhysicsMaterial = c.material;
        let values: Array<F32,36> = array<Array<F32,36>>(cast<F32>(p.magazine),cast<F32>(p.reserve),p.rpm,p.reload,
            cast<F32>(p.burst),cast<F32>(p.pellets),p.power,p.blast,p.recoil,p.muzzle,
            p.speed,p.mass*1000.0,p.diameter*1000.0,p.drag,p.gravity,p.range,p.spread*57.2957795,p.air,
            p.wind.x,p.wind.y,p.wind.z,cast<F32>(p.bounces),0.0,cast<F32>(p.passes),
            b.thickness*1000.0,m.density,b.strength,b.modulus,b.sound,b.deformation*1000.0,b.loss,b.dissipation,
            m.static_friction,m.friction,m.restitution,m.rolling);
        if i == 36 { return cast<F64>(p.tracer*1000.0); }
        return cast<F64>(values[i]);
    }

    fn ak_arms_integer(i: USize) -> Bool {
        return i == 0 || i == 1 || i == 4 || i == 5 || (i >= 21 && i <= 23) || (i >= 39 && i <= 42);
    }

    fn ak_arms_number(app: &mut AkEditor, i: USize, raw: F64) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if !is_finite(raw) { return false; }
        if i == 60 && raw >= 0.0 && raw <= 100000.0 { app.arms.distance = cast<F32>(raw); return true; }
        if i == 61 && raw >= 0.0 && raw <= 100.0 { app.arms.wear = cast<F32>(raw); return true; }
        if i == 37 && raw >= 0.001 && raw <= 1000000.0 { app.arms.depth = cast<F32>(raw); return true; }
        if i == 38 && raw >= 0.0 && raw <= 90.0 { app.arms.angle = cast<F32>(raw); return true; }
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,id) == 0 || abs(raw) > 4294967295.0 || (i >= 37 && i <= 38) || i > 59 { return false; }
        if ak_arms_integer(i) && (raw < 0.0 || floor(raw) != raw) { return false; }
        let v: F32 = cast<F32>(raw);
        if (i >= 24 && i < 36) || (i >= 39 && i <= 52) {
            let info: AkColliderInfo = ak_editor_collider(&*app,ak_editor_shape_number(&*app));
            if !info.valid { return false; }
            let mut c: AkPhysicsCollider = app.doc.live.scene.physics.colliders[info.index];
            if c.barrier.preset == 0 { return false; }
            if i >= 39 && c.fracture.cells == 0 { return false; }
            if i == 39 { c.fracture.cells = cast<U32>(raw); }
            if i == 40 { c.fracture.budget = cast<U32>(raw); }
            if i == 41 { c.fracture.seed = cast<U32>(raw); }
            if i == 42 { c.fracture.grain = cast<U32>(raw); }
            if i == 43 { c.fracture.radius = v; }
            if i == 44 { c.fracture.threshold = v; }
            if i == 45 { c.fracture.toughness = v; }
            if i == 46 { c.fracture.stretch = v; }
            if i == 47 { c.fracture.specific = v; }
            if i == 48 { c.fracture.conductivity = v; }
            if i == 49 { c.fracture.soften = v; }
            if i == 50 { c.fracture.heat = v; }
            if i == 51 { c.fracture.latent = v; }
            if i == 52 { c.fracture.life = v; }
            if i == 24 { c.barrier.thickness = v/1000.0; }
            if i == 25 { c.material.density = v; }
            if i == 26 { c.barrier.strength = v; c.material.hardness = ak_pc_min(1000.0,v); }
            if i == 27 { c.barrier.modulus = v; }
            if i == 28 { c.barrier.sound = v; }
            if i == 29 { c.barrier.deformation = v/1000.0; }
            if i == 30 { c.barrier.loss = v; }
            if i == 31 { c.barrier.dissipation = v; }
            if i == 32 { c.material.static_friction = v; }
            if i == 33 { c.material.friction = v; }
            if i == 34 { c.material.restitution = v; }
            if i == 35 { c.material.rolling = v; }
            return ak_editor_barrier_write(app,info.index,c);
        }
        let mut p: AkWeaponProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].weapon;
        if p.magazine == 0 { return false; }
        if i >= 53 {
            if p.rotor.length == 0.0 || (i == 53 && v <= 0.0) { return false; }
            if i == 53 { p.rotor.length = v/1000.0; }
            if i == 54 { p.rotor.rate = v; }
            if i == 55 { p.rotor.lift = v; }
            if i == 56 { p.rotor.align = v; }
            if i == 57 { p.rotor.specific = v; }
            if i == 58 { p.rotor.cooling = v; }
            if i == 59 { p.rotor.damping = v; }
        }
        if i == 0 { p.magazine = cast<U32>(raw); }
        if i == 1 { p.reserve = cast<U32>(raw); }
        if i == 2 { p.rpm = v; }
        if i == 3 { p.reload = v; }
        if i == 4 { p.burst = cast<U32>(raw); }
        if i == 5 { p.pellets = cast<U32>(raw); }
        if i == 6 { p.power = v; }
        if i == 7 { p.blast = v; }
        if i == 8 { p.recoil = v; }
        if i == 9 { p.muzzle = v; }
        if i == 10 { p.speed = v; }
        if i == 11 { p.mass = v/1000.0; }
        if i == 12 { p.diameter = v/1000.0; }
        if i == 13 { p.drag = v; }
        if i == 14 { p.gravity = v; }
        if i == 15 { p.range = v; }
        if i == 16 { p.spread = v*0.0174532925; }
        if i == 17 { p.air = v; }
        if i == 18 { p.wind.x = v; }
        if i == 19 { p.wind.y = v; }
        if i == 20 { p.wind.z = v; }
        if i == 21 { p.bounces = cast<U32>(raw); }
        if i == 22 { p.layers = cast<U32>(raw); }
        if i == 23 { p.passes = cast<U32>(raw); }
        if i == 36 { p.tracer = v/1000.0; }
        if !ak_weapon_valid(p) { return false; }
        return ak_editor_weapon_write(app,p);
    }

    fn ak_editor_trigger(app: &mut AkEditor, op: U32) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if !app.play.active || app.play.invalid || app.play.flow.mode != 0 ||
            ak_ecs_row(&app.doc.live.scene.world,id) == 0 || !ak_weapon_ready(&app.doc.live.scene.world,cast<USize>(id.index)-1) { return false; }
        let p: AkWeaponProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].weapon;
        let cmd: AkWeaponCommand = AkWeaponCommand(id,op,zero<AkVec3>(),p.magazine);
        if !ak_weapon_queue(&mut app.play.game.arsenal,cmd) { return false; }
        if app.play.paused { return ak_editor_play_step(app); }
        return true;
    }

    fn ak_editor_arms_line(app: &mut AkEditor, key: Slice<U8>, arg: Slice<U8>, surface: Bool) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        let mut p: AkWeaponProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].weapon;
        let extra: Array<Utf8,21> = array<Array<Utf8,21>>("cells","budget","seed","grain","radius","threshold","toughness","stretch","specific","conductivity","soften","heat","latent","life","length_mm","rate_hz","lift","align","specific","cooling","damping");
        for i in 0..21 {
            if (i < 14) == surface && ak_text_equal(key,utf8_bytes(extra[i])) { return ak_arms_number(app,i+39,parse_decimal_f64(arg)); }
        }
        if surface {
            if ak_text_equal(key,utf8_bytes("break")) || ak_text_equal(key,utf8_bytes("style")) {
                let n: AkTextNumber = ak_text_number(arg,10);
                if !n.valid { return false; }
                if ak_text_equal(key,utf8_bytes("break")) { return n.value <= 1 && ak_editor_break(app,n.value != 0,0); }
                return n.value > 0 && n.value <= 9 && ak_editor_break(app,true,cast<U32>(n.value));
            }
            if ak_text_equal(key,utf8_bytes("set")) {
                for i in 0..41 {
                    let label: Slice<U8> = utf8_bytes(ak_solid_name(cast<U32>(i)));
                    if len(label) != len(arg) { continue; }
                    let mut match_: Bool = true;
                    for j in 0..len(label) {
                        if ak_asset_lower(label[j]) != ak_asset_lower(arg[j]) { match_ = false; break; }
                    }
                    if match_ { return ak_editor_solid(app,cast<U32>(i)); }
                }
                let n: AkTextNumber = ak_text_number(arg,10);
                return n.valid && n.value <= 40 && ak_editor_solid(app,cast<U32>(n.value));
            }
        } else {
            if ak_text_equal(key,utf8_bytes("add")) {
                if p.magazine != 0 { return false; }
                if len(arg) == 0 || ak_text_equal(arg,utf8_bytes("auto")) { return ak_editor_weapon_write(app,ak_weapon_default(0)); }
                if ak_text_equal(arg,utf8_bytes("ray")) { return ak_editor_weapon_write(app,ak_weapon_default(1)); }
                if ak_text_equal(arg,utf8_bytes("scatter")) { return ak_editor_weapon_write(app,ak_weapon_default(2)); }
                return false;
            }
            if p.magazine == 0 { return false; }
            if ak_text_equal(key,utf8_bytes("spin")) {
                let n: AkTextNumber = ak_text_number(arg,10);
                if !n.valid || n.value > 1 { return false; }
                p.rotor = zero<AkRotor>();
                if n.value == 1 { p.rotor = ak_rotor_default(); }
                return ak_editor_weapon_write(app,p);
            }
            if ak_text_equal(key,utf8_bytes("remove")) && len(arg) == 0 { return ak_editor_weapon_write(app,zero<AkWeaponProfile>()); }
            let actions: Array<Utf8,5> = array<Array<Utf8,5>>("fire","hold","release","reload_now","supply");
            for i in 0..5 {
                if ak_text_equal(key,utf8_bytes(actions[i])) && len(arg) == 0 { return ak_editor_trigger(app,cast<U32>(i)); }
            }
            let switches: Array<Utf8,4> = array<Array<Utf8,4>>("mode","kind","instant","input");
            for i in 0..4 {
                if !ak_text_equal(key,utf8_bytes(switches[i])) { continue; }
                let n: AkTextNumber = ak_text_number(arg,10);
                if !n.valid || n.value > 4 { return false; }
                if i == 0 { p.mode = cast<U32>(n.value); }
                if i == 1 { p.kind = cast<U32>(n.value); }
                if i == 2 { p.instant = cast<U32>(n.value); if p.instant == 1 { p.rotor = zero<AkRotor>(); } }
                if i == 3 { p.input = cast<U32>(n.value); }
                return ak_editor_weapon_write(app,p);
            }
        }
        let names: Array<Utf8,37> = array<Array<Utf8,37>>("magazine","reserve","rpm","reload","burst","pellets","power","blast",
            "recoil","muzzle","speed","mass_g","diameter_mm","drag","gravity","range","spread","air","wind_x","wind_y","wind_z",
            "bounces","layers","passes","thickness_mm","density","strength","modulus","sound","deform_mm","loss","dissipation",
            "static","friction","bounce","rolling","tracer_mm");
        for i in 0..37 {
            if surface == (i >= 24 && i < 36) && ak_text_equal(key,utf8_bytes(names[i])) {
                return ak_arms_number(app,i,parse_decimal_f64(arg));
            }
        }
        return false;
    }


    fn ak_editor_physics_line(app: &mut AkEditor, key: Slice<U8>, arg: Slice<U8>) -> Bool {
        let n: AkTextNumber = ak_text_number(arg,10);
        if !n.valid || n.value > 4294967295 || app.play.active { return false; }
        if ak_text_equal(key,utf8_bytes("shape")) { return ak_editor_shape_select(app,cast<USize>(n.value)); }
        let fields: Array<Utf8,6> = array<Array<Utf8,6>>("layer","mask","events","enabled","trigger","query_only");
        for i in 0..6 {
            if ak_text_equal(key,utf8_bytes(fields[i])) { return ak_editor_collision(app,i,cast<U32>(n.value)); }
        }
        return false;
    }


    fn ak_editor_pool_target(app: &AkEditor) -> AkEntityId {
        let w: &AkWorld = &app.doc.live.scene.world;
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(w,id) == 0 { return zero<AkEntityId>(); }
        let parent: AkEntityId = w.entities[cast<USize>(id.index)-1].life.source;
        if parent.index != 0 { return parent; }
        return id;
    }

    fn ak_editor_pool_profile(app: &AkEditor, id: AkEntityId) -> AkPoolProfile {
        if ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return zero<AkPoolProfile>(); }
        if !app.play.active && id.index == app.pools.target.index && id.generation == app.pools.target.generation &&
            app.pools.revision == app.doc.live.revision { return app.pools.draft; }
        let p: AkPoolProfile = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].life.profile;
        if p.capacity == 0 && !app.play.active { return AkPoolProfile(16,0,0.0); }
        return p;
    }

    fn ak_editor_pool_set(app: &mut AkEditor, id: AkEntityId, p: AkPoolProfile) -> Bool {
        if app.play.active || ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return false; }
        if p.capacity != 0 && (!ak_pool_profile_valid(p) || !ak_pool_allowed(&app.doc.live.scene,id)) {
            return ak_edit_fail(&mut app.doc,"Select an independent object with a transform",utf8_bytes(""),0);
        }
        let mut next: AkEditState = ak_edit_branch(&app.doc.live);
        next.scene.world.entities[cast<USize>(id.index)-1].life.profile = p;
        if !ak_edit_apply(&mut app.doc,move next,false,false) { return false; }
        app.pools.target = zero<AkEntityId>(); app.pools.page = 0;
        return true;
    }

    fn ak_editor_pool_spawn(app: &mut AkEditor, id: AkEntityId, offset: AkVec3) -> Bool {
        if !app.play.active { return false; }
        let result: AkEntityId = ak_pool_acquire(&mut app.doc.live.scene,&mut app.play.game,id,offset);
        if result.index == 0 { return ak_edit_fail(&mut app.doc,"Pool full or no pool selected",utf8_bytes(""),0); }
        let start: USize = app.doc.live.scene.world.entities[cast<USize>(id.index)-1].life.first;
        app.pools.page = (cast<USize>(result.index)-1-start)/5;
        return true;
    }

    fn ak_editor_pool_control(app: &mut AkEditor, id: AkEntityId, op: U32) -> Bool {
        if !app.play.active { return false; }
        let parent: AkEntityId = ak_editor_pool_target(&*app);
        if !ak_pool_control(&mut app.doc.live.scene,&mut app.play.game,id,op) { return false; }
        if op >= 354 && app.doc.live.selected.index == id.index && parent.index != id.index {
            app.doc.live.selected = parent;
        }
        return true;
    }

    fn ak_editor_pool_line(app: &mut AkEditor, name: Slice<U8>, arg: Slice<U8>) -> Bool {
        let id: AkEntityId = ak_editor_pool_target(&*app);
        let mut c: AkSceneCursor = AkSceneCursor(0,true);
        if ak_text_equal(name,utf8_bytes("set")) {
            let cap: U32 = ak_scene_u32(arg,&mut c);
            let initial: U32 = ak_scene_u32(arg,&mut c);
            let life: F32 = ak_scene_f32(arg,&mut c);
            ak_scene_skip_space(arg,&mut c);
            return c.valid && cap != 0 && c.next == len(arg) && ak_editor_pool_set(app,id,AkPoolProfile(cap,initial,life));
        }
        if ak_text_equal(name,utf8_bytes("spawn")) {
            let mut offset: AkVec3 = zero<AkVec3>();
            if len(arg) != 0 {
                offset.x = ak_scene_f32(arg,&mut c); offset.y = ak_scene_f32(arg,&mut c); offset.z = ak_scene_f32(arg,&mut c);
                ak_scene_skip_space(arg,&mut c);
            }
            return c.valid && c.next == len(arg) && ak_editor_pool_spawn(app,id,offset);
        }
        if len(arg) != 0 { return false; }
        if ak_text_equal(name,utf8_bytes("remove")) { return ak_editor_pool_set(app,id,zero<AkPoolProfile>()); }
        let target: AkEntityId = app.doc.live.selected;
        if ak_text_equal(name,utf8_bytes("resume")) { return ak_editor_pool_control(app,target,352); }
        if ak_text_equal(name,utf8_bytes("pause")) { return ak_editor_pool_control(app,target,353); }
        if ak_text_equal(name,utf8_bytes("destroy")) { return ak_editor_pool_control(app,target,354); }
        if ak_text_equal(name,utf8_bytes("release")) { return ak_editor_pool_control(app,target,355); }
        return false;
    }

    fn ak_editor_reset_message(app: &mut AkEditor) -> Unit {
        app.pending = 0;
        resize(&mut app.doc.error,0);
        resize(&mut app.notice,0);
    }

    fn ak_editor_select(app: &mut AkEditor, id: AkEntityId) -> Unit {
        ak_editor_pick(app,id,0);
    }

    fn ak_editor_pick(app: &mut AkEditor, id: AkEntityId, mods: U32) -> Unit {
        let target: AkEntityId = ak_tree_owner(&app.doc.live.scene.world,id);
        ak_select_many(&mut app.selection,&mut app.doc.live,target,mods);
        app.browser.scene_pick = true;
        ak_trail_push(&mut app.desk.trail,app.doc.live.selected);
        app.play.focus = 0;
        app.inspector = 0;
        app.reveal = true;
        ak_editor_reset_message(app);
    }

    fn ak_cards_reset(app: &mut AkEditor, full: Bool) -> Unit {
        let b: &mut AkBrowser = &mut app.browser;
        b.generation = wrapping_add(b.generation,U64(1));
        b.info = false; b.cursor = 0; b.check = 0;
        if full { b.check = 1; }
        b.reorder = b.sort == 4;
        app.desk.card_request = 0;
        resize(&mut app.desk.thumbs,0);
        if b.selected >= 8 { b.preview = zero<AkFrameBuffer>(); b.status = ak_text_copy(utf8_bytes("Unchecked")); }
        b.cards = buffer<AkCardState>(len(&app.manifest.records));
        resize(&mut b.cards,len(&app.manifest.records));
        for i in 0..len(&b.cards) {
            let file: &AkAsset = &app.manifest.records[i];
            if file.duplicate { b.cards[i].check = 3; }
            else if file.bytes > 67108864 { b.cards[i].check = 4; }
        }
        app.ui.hud.invalid = true;
    }

    fn ak_cards_build(app: &mut AkEditor, path: Slice<U8>) -> Unit {
        app.browser.archive = ak_text_copy(path);
        if app.scanned { ak_cards_reset(app,true); }
    }

    fn ak_editor_scan(app: &mut AkEditor) -> Bool {
        return ak_editor_index(app,true);
    }

    trust "ak.vegetation.v1";
    extern "C" fn ak_tree_studio_v1(parent: USize, op: U32, bytes: Ptr<U8>, length: USize) -> I32 from "ak.vegetation.v1" guarantees(NoUnwind);

    // Resolve exclusively beside the installed editor. Projects supply data only.
    unsafe fn ak_studio_proc() -> OsLibrary {
        let none: OpaqueHandle = handle(null<U8>());
        let image: Buffer<U8> = ak_install_image();
        let parent: USize = ak_settings_parent(slice(&image,0,len(&image)));
        if parent == 0 { return OsLibrary(resource(none)); }
        let mut path: Buffer<U8> = ak_text_copy(slice(&image,0,parent));
        ak_text_append(&mut path,utf8_bytes("Vegetation/TreeStudio.dll"));
        let kernel: OsLibrary = os_open_system_library(utf8_bytes("kernel32.dll"));
        if !os_library_is_open(&kernel) { return OsLibrary(resource(none)); }
        let raw: OpaqueHandle = ak_script_windows(&kernel,&mut path);
        if raw == handle(null<U8>()) { return OsLibrary(resource(none)); }
        return OsLibrary(resource(raw));
    }

    fn ak_treegen_mesh(e: &AkEntity) -> Bool {
        return (e.components & U32(16)) != 0 && ak_asset_has_extension(slice(&e.mesh.mesh,0,len(&e.mesh.mesh)),utf8_bytes(".treegen"));
    }

    // Project and Scene retain independent selections. Use the last explicit pick.
    fn ak_treegen_target(app: &AkEditor) -> Buffer<U8> {
        if !app.browser.scene_pick && app.browser.selected != 0 {
            return ak_browser_path(&app.manifest,app.browser.selected-1);
        }
        let id: AkEntityId = app.doc.live.selected;
        if ak_ecs_row(&app.doc.live.scene.world,id) != 0 {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            if ak_treegen_mesh(e) { return ak_edit_copy(&e.mesh.mesh); }
        }
        return buffer<U8>(0);
    }

    fn ak_treegen_selected(app: &mut AkEditor) -> Unit {
        let selected: Buffer<U8> = ak_treegen_target(&*app);
        ak_treegen_begin(app,slice(&selected,0,len(&selected)));
    }

    // Input is an already validated TGE1 packet. The label is local to the
    // WebView session. Only the editor retains the actual write destination.
    fn ak_treegen_header(input: Slice<U8>, path: Slice<U8>) -> Buffer<U8> {
        let n: USize = cast<USize>(ak_image_le32(input,4));
        let mut header: Buffer<U8> = ak_text_copy(slice(&input,8,n));
        let mut end: USize = n;
        while end > 0 && header[end-1] <= 32 { end = end-1; }
        if end > 1 && header[end-1] == 125 && end+len(path)+20 <= 16777216 {
            resize(&mut header,end-1);
            ak_text_append(&mut header,utf8_bytes(",\"akEditName\":"));
            ak_text_quoted(&mut header,path);
            push(&mut header,U8(125));
        }
        return move header;
    }

    fn ak_treegen_begin(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.play.active || app.studio != zero<RawFnPtr>() { return false; }
        let mut header: Buffer<U8> = buffer<U8>(0);
        let mut selected: Buffer<U8> = ak_text_copy(path);
        let mut source: U64 = 0;
        if len(path) != 0 && ak_asset_has_extension(path,utf8_bytes(".treegen")) {
            if !ak_project_safe(path) { return ak_edit_fail(&mut app.doc,"Use a .treegen path inside Assets",path,0); }
            let key: USize = ak_browser_find(&app.manifest,path);
            if key >= 7 && key-7 < len(&app.manifest.records) && app.manifest.records[key-7].duplicate {
                return ak_edit_fail(&mut app.doc,"Resolve duplicate asset GUID before editing",path,0);
            }
            let file: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),path);
            let pack: OsRead = os_file_read(slice(&file,0,len(&file)),268435456);
            if pack.status != 0 { return ak_edit_fail(&mut app.doc,"Cannot open TreeGen asset",path,pack.status); }
            let input: Slice<U8> = slice(&pack.bytes,0,len(&pack.bytes));
            let model: AkGlModel = ak_treegen_load(input);
            if model.status != 0 { return ak_edit_fail(&mut app.doc,"Invalid TreeGen asset",path,model.status); }
            if model.mesh.canopy.ground_cover { return ak_edit_fail(&mut app.doc,"Open the source plants of this baked meadow",path,0); }
            source = model.mesh.canopy.key;
            header = ak_treegen_header(input,path);
        } else {
            selected = ak_asset_join(slice(&app.browser.folder,0,len(&app.browser.folder)),utf8_bytes("Tree.treegen"));
        }
        unsafe {
            let host: OsLibrary = ak_studio_proc();
            if !os_library_is_open(&host) { return ak_edit_fail(&mut app.doc,"Install Vegetation beside ak_editor.exe",path,0); }
            let proc_: RawFnPtr = os_library_procedure(&host,utf8_bytes("ak_tree_studio_v1"));
            if proc_ == zero<RawFnPtr>() { return ak_edit_fail(&mut app.doc,"Install Vegetation beside ak_editor.exe",path,0); }
            let code: I32 = call_trusted(ak_tree_studio_v1,proc_,app.native_window,0,data(&mut header),len(&header));
            if code != 0 { return ak_edit_fail(&mut app.doc,"Cannot start TreeGen Studio",path,code); }
            app.studio = proc_;
        }
        app.studio_path = move selected;
        app.studio_source = source;
        app.desk.last_click = 0;
        app.drop = zero<AkDrop>();
        app.browser.info = false;
        app.notice = ak_text_copy(utf8_bytes("Opening TreeGen Studio"));
        return true;
    }

    fn ak_studio_save(app: &mut AkEditor, bytes: Slice<U8>) -> Bool {
        let plant: AkGlModel = ak_treegen_load(bytes);
        if plant.status != 0 { return ak_edit_fail(&mut app.doc,"Invalid TreeGen packet",utf8_bytes(""),cast<I32>(plant.offset)); }
        let root: Buffer<U8> = ak_file_full(slice(&app.doc.root,0,len(&app.doc.root)));
        if len(&root) == 0 { return ak_edit_fail(&mut app.doc,"Cannot resolve Assets folder",utf8_bytes(""),0); }
        let initial: Buffer<U8> = ak_asset_join(slice(&root,0,len(&root)),slice(&app.studio_path,0,len(&app.studio_path)));
        let choice: AkFileChoice = ak_file_pick(app.native_window,slice(&initial,0,len(&initial)),true,17);
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"TreeGen save dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        let path: Slice<U8> = slice(&choice.path,0,len(&choice.path));
        if len(path) == 0 { return false; }
        return ak_studio_write(app,bytes,slice(&root,0,len(&root)),path,&plant);
    }

    fn ak_studio_write(app: &mut AkEditor, bytes: Slice<U8>, root: Slice<U8>, path: Slice<U8>, plant: &AkGlModel) -> Bool {
        let at: USize = ak_dialog_relative(root,path);
        let mut name: Buffer<U8> = ak_text_copy(slice(&path,at,len(path)-at));
        for j in 0..len(&name) { if name[j] == 92 { name[j] = 47; } }
        let logical: Slice<U8> = slice(&name,0,len(&name));
        if at == 0 || !ak_project_safe(logical) || !ak_asset_has_extension(logical,utf8_bytes(".treegen")) {
            return ak_edit_fail(&mut app.doc,"Save a .treegen inside Assets",path,0);
        }
        let old: OsRead = os_file_read(path,268435456);
        let updating: Bool = app.studio_source != 0 && ak_asset_same_guid(ak_asset_guid(logical),
            ak_asset_guid(slice(&app.studio_path,0,len(&app.studio_path))));
        if updating && (old.status != 0 || (ak_asset_hash(slice(&old.bytes,0,len(&old.bytes)),U64(0x5645473300000001)) | U64(1)) != app.studio_source) {
            return ak_edit_fail(&mut app.doc,"TreeGen source changed on disk. Save under a new name",logical,0);
        }
        let mut rc: I32 = 0;
        if old.status == 0 { rc = os_file_write_atomic(path,bytes); }
        else { rc = ak_import_create(path,bytes); }
        if rc != 0 { return ak_edit_fail(&mut app.doc,"Cannot save TreeGen asset",path,rc); }
        if !ak_editor_index(app,true) {
            if old.status == 0 {
                let restored: I32 = os_file_write_atomic(path,slice(&old.bytes,0,len(&old.bytes)));
                if restored != 0 { return ak_edit_fail(&mut app.doc,"Cannot restore TreeGen asset",path,restored); }
            }
            return false;
        }
        app.preview_revision = 0;
        if !updating { app.files = true; }
        let mut folder: USize = ak_settings_parent(logical);
        if folder > 0 { folder = folder-1; }
        app.browser.folder = ak_text_copy(slice(&logical,0,folder));
        app.browser.filter = 0;
        resize(&mut app.filter,0);
        ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,ak_browser_find(&app.manifest,logical));
        app.notice = ak_text_copy(utf8_bytes("TreeGen saved   /   "));
        if updating { app.notice = ak_text_copy(utf8_bytes("TreeGen updated   /   ")); }
        ak_text_append(&mut app.notice,logical);
        ak_text_append(&mut app.notice,utf8_bytes("   /   LODs "));
        ak_text_unsigned(&mut app.notice,cast<U64>(len(&plant.mesh.levels)+1));
        ak_text_append(&mut app.notice,utf8_bytes("   /   capsules "));
        ak_text_unsigned(&mut app.notice,cast<U64>(len(&plant.mesh.canopy.capsules)));
        if !updating { ak_text_append(&mut app.notice,utf8_bytes("   /   Drag to Trees, Grass, Forests or Scene")); }
        return true;
    }

    fn ak_studio_poll(app: &mut AkEditor) -> Bool {
        let proc_: RawFnPtr = app.studio;
        if proc_ == zero<RawFnPtr>() { return false; }
        unsafe {
            let size: I32 = call_trusted(ak_tree_studio_v1,proc_,app.native_window,1,null<U8>(),0);
            if size == 0 { return false; }
            if size < 0 {
                app.studio = zero<RawFnPtr>();
                app.studio_source = 0;
                resize(&mut app.studio_path,0);
                if size == -2 { ak_edit_fail(&mut app.doc,"TreeGen unavailable. Check WebView2 Runtime and Vegetation files",utf8_bytes(""),size); }
                if size == -1 { app.notice = ak_text_copy(utf8_bytes("TreeGen closed")); }
                return true;
            }
            let mut packet: Buffer<U8> = buffer<U8>(cast<USize>(size));
            let copied: I32 = call_trusted(ak_tree_studio_v1,proc_,app.native_window,2,data(&mut packet),cast<USize>(size));
            let mut op: U32 = 4;
            if copied == size && ak_studio_save(app,slice(&packet,0,len(&packet))) { op = 3; }
            call_trusted(ak_tree_studio_v1,proc_,app.native_window,op,null<U8>(),0);
            ak_control_reset(&mut app.play.controls,&mut app.input);
        }
        return true;
    }

    fn ak_import_open(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if ak_asset_has_extension(path,utf8_bytes(".treegen")) { return ak_treegen_begin(app,path); }
        if app.play.active || (!ak_browser_texture(path) && !ak_gl_path(path)) { return false; }
        let mut source: AkAssetSource = ak_asset_source_open(slice(&app.doc.root,0,len(&app.doc.root)),utf8_bytes(""));
        app.importer = AkImportPanel(true,ak_text_copy(path),ak_texture_options(&mut source,path),false);
        app.drop = zero<AkDrop>();
        return true;
    }

    fn ak_import_apply(app: &mut AkEditor) -> Bool {
        if !app.importer.open || app.play.active { return false; }
        let file: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),slice(&app.importer.path,0,len(&app.importer.path)));
        let name: Buffer<U8> = ak_texture_meta(slice(&file,0,len(&file)));
        let path: Slice<U8> = slice(&name,0,len(&name));
        let settings: Buffer<U8> = ak_texture_settings(app.importer.settings);
        app.importer.failed = true;
        let old: OsRead = os_file_read(path,8);
        let rc: I32 = os_file_write_atomic(path,slice(&settings,0,len(&settings)));
        if rc != 0 { return ak_edit_fail(&mut app.doc,"Cannot write texture settings",path,rc); }
        if !ak_edit_assets(&app.doc.live.scene.world,&app.doc.root,&mut app.doc.library,&mut app.doc.error) {
            if old.status == 0 { os_file_write_atomic(path,slice(&old.bytes,0,len(&old.bytes))); }
            else {
                let defaults: Buffer<U8> = ak_texture_settings(zero<AkTextureImport>());
                os_file_write_atomic(path,slice(&defaults,0,len(&defaults)));
            }
            return false;
        }
        app.preview_revision = 0;
        ak_cards_reset(app,true);
        app.importer = zero<AkImportPanel>();
        app.notice = ak_text_copy(utf8_bytes("Texture reimported"));
        return true;
    }

    fn ak_editor_index(app: &mut AkEditor, refresh: Bool) -> Bool {
        let mut files: AkAssetManifest = ak_asset_inventory_mode(slice(&app.doc.root,0,len(&app.doc.root)),false,true);
        if files.status != 0 {
            if !refresh {
                ak_desk_note(&mut app.desk,utf8_bytes("Could not index asset folder. Use Rescan to retry."),true);
                return false;
            }
            return ak_edit_fail(&mut app.doc,"Asset scan failed",slice(&files.error,0,len(&files.error)),files.status);
        }
        if refresh && !ak_edit_assets(&app.doc.live.scene.world,&app.doc.root,&mut app.doc.library,&mut app.doc.error) { return false; }
        let mut previous: Buffer<U8> = buffer<U8>(0);
        if app.browser.selected != 0 { previous = ak_browser_path(&app.manifest,app.browser.selected-1); }
        for i in 0..len(&files.records) {
            if files.records[i].kind == 0 { files.records[i].kind = ak_browser_kind(slice(&files.records[i].source,0,len(&files.records[i].source))); }
        }
        app.drop = zero<AkDrop>(); app.browser.selected = 0; app.browser.browse = false;
        app.manifest = move files;
        if !ak_edit_equal(&app.browser.base,slice(&app.doc.root,0,len(&app.doc.root))) {
            if len(&app.browser.base) != 0 {
                resize(&mut app.browser.archive,0); resize(&mut app.browser.folder,0);
                app.browser.filter = 0; resize(&mut previous,0);
            }
            app.browser.base = ak_edit_copy(&app.doc.root);
        }
        ak_cards_reset(app,refresh);
        app.desk.folder_hash = 0;
        app.desk.line = 0; app.desk.folder_line = 0; app.desk.last_click = 0;
        ak_browser_order(&mut app.browser,&app.manifest);
        if len(&previous) != 0 {
            let at: USize = ak_browser_find(&app.manifest,slice(&previous,0,len(&previous)));
            let scene_pick: Bool = app.browser.scene_pick;
            ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,at);
            app.browser.scene_pick = scene_pick;
        }
        app.ui.hud.invalid = true;
        app.scanned = true;
        if !refresh { return true; }
        if !app.stage.active && !ak_link_refresh(&mut app.doc) { return false; }
        app.hierarchy = 0;
        ak_text_unsigned(&mut app.notice,cast<U64>(len(&app.manifest.records)));
        ak_text_append(&mut app.notice,utf8_bytes(" assets scanned"));
        if app.manifest.truncated { ak_text_append(&mut app.notice,utf8_bytes(" (limit reached)")); }
        return true;
    }

    fn ak_editor_import_dialog(app: &mut AkEditor) -> Bool {
        if app.play.active { return false; }
        let choice: AkFileChoice = ak_file_pick(app.native_window,slice(&app.doc.path,0,len(&app.doc.path)),false,5);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"Import dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        if len(&choice.path) == 0 { return true; }
        return ak_editor_browser(app,utf8_bytes("import"),slice(&choice.path,0,len(&choice.path)));
    }

    fn ak_editor_browser(app: &mut AkEditor, key: Slice<U8>, arg: Slice<U8>) -> Bool {
        if app.play.active { return false; }
        if ak_text_equal(key,utf8_bytes("import")) {
            if !ak_browser_import(&mut app.doc,&app.browser,arg) { return false; }
            app.browser.selected = 0;
            app.scanned = false; app.desk.attempted = false;
        }
        if !app.scanned && !ak_editor_index(app,false) { return false; }
        app.files = true; app.browser.browse = false;
        app.hierarchy = 0;
        if ak_text_equal(key,utf8_bytes("show")) || ak_text_equal(key,utf8_bytes("import")) { return true; }
        if ak_text_equal(key,utf8_bytes("search")) { app.filter = ak_text_copy(arg); return true; }
        if ak_text_equal(key,utf8_bytes("folder")) {
            if len(arg) != 0 && !ak_project_safe(arg) { return ak_edit_fail(&mut app.doc,"Use a folder relative to Assets",arg,0); }
            app.browser.folder = ak_text_copy(arg); app.browser.selected = 0;
            return true;
        }
        if ak_text_equal(key,utf8_bytes("type")) {
            for j in 0..14 {
                let name: Utf8 = ak_browser_label(cast<U32>(j));
                if ak_asset_same_guid(ak_asset_guid(utf8_bytes(name)),ak_asset_guid(arg)) {
                    app.browser.kind = cast<U32>(j); return true;
                }
            }
            return false;
        }
        if ak_text_equal(key,utf8_bytes("sort")) {
            for j in 0..5 {
                let name: Utf8 = ak_browser_sort_name(cast<U32>(j));
                if ak_asset_same_guid(ak_asset_guid(utf8_bytes(name)),ak_asset_guid(arg)) {
                    app.browser.sort = cast<U32>(j); ak_browser_order(&mut app.browser,&app.manifest); return true;
                }
            }
            return false;
        }
        if ak_text_equal(key,utf8_bytes("check")) {
            if len(arg) != 0 {
                if !ak_asset_has_extension(arg,utf8_bytes(".akpak")) { return false; }
                app.browser.archive = ak_text_copy(arg);
            }
            ak_cards_reset(app,true); return true;
        }
        if ak_text_equal(key,utf8_bytes("state")) {
            for j in 0..7 {
                if ak_asset_same_guid(ak_asset_guid(utf8_bytes(ak_card_filter_title(cast<U32>(j)))),ak_asset_guid(arg)) {
                    app.browser.filter = cast<U32>(j); app.desk.line = 0; return true;
                }
            }
            return false;
        }
        let index: USize = ak_browser_find(&app.manifest,arg);
        if index >= len(&app.manifest.records)+7 { return ak_edit_fail(&mut app.doc,"Asset not found",arg,0); }
        if ak_text_equal(key,utf8_bytes("info")) {
            if index < 7 || !ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,index) { return false; }
            app.browser.info = true; return true;
        }
        if ak_text_equal(key,utf8_bytes("select")) { return ak_browser_select(&mut app.browser,&app.manifest,&app.doc.root,index); }
        if ak_text_equal(key,utf8_bytes("use")) {
            if index >= 7 && app.manifest.records[index-7].duplicate { return ak_edit_fail(&mut app.doc,"Resolve duplicate asset GUID before use",arg,0); }
            if ak_asset_has_extension(arg,utf8_bytes(".wav")) { return ak_media_attach(&mut app.doc,arg); }
            return ak_browser_use(&mut app.doc,arg,app.view.focus,0);
        }
        return false;
    }

    fn ak_editor_input_title(field_: USize) -> Utf8 {
        let titles: Array<Utf8,12> = array<Array<Utf8,12>>("Open project folder","New 3D project folder","New 3D scene path",
            "New 2D scene path","Register existing scene","Project name","Fixed steps per second","Save prefab in Assets",
            "Import file from disk","Folder in Assets (empty for all)","Debug / Development / Release / Shipping","New 2D project folder");
        return titles[field_-270];
    }

    fn ak_editor_input_action(app: &mut AkEditor, key: USize, value: Slice<U8>) -> Bool {
        if key == 277 {
            if !ak_prefab_save(&mut app.doc,value,false) { return false; }
            app.scanned = false; app.desk.attempted = false;
            app.notice = ak_text_copy(utf8_bytes("Saved prefab   /   ")); ak_text_append(&mut app.notice,value); return true;
        }
        if key == 278 { return ak_editor_browser(app,utf8_bytes("import"),value); }
        if key == 279 { return ak_editor_browser(app,utf8_bytes("folder"),value); }
        if key == 280 { return ak_editor_project_action(app,utf8_bytes("profile"),value); }
        if key == 281 { return ak_editor_load_project(app,value,utf8_bytes(""),2); }
        let names: Array<Utf8,7> = array<Array<Utf8,7>>("open","create","new3d","new2d","add","name","hz");
        return ak_editor_project_action(app,utf8_bytes(names[key-270]),value);
    }

    fn ak_editor_watch(app: &mut AkEditor, interval: U64) -> Unit {
        if !ak_graphics_load(&mut app.graphics,&app.doc) {
            ak_desk_note(&mut app.desk,utf8_bytes("Invalid graphics settings. Using defaults for the affected profile."),true);
        }
        ak_editor_recovery(app,interval);
    }

    fn ak_editor_recovery(app: &mut AkEditor, interval: U64) -> Unit {
        if app.stage.active { return; }
        ak_recovery_open(&mut app.recovery,&app.doc,interval);
        if !app.recovery.valid {
            app.doc.error = ak_text_copy(utf8_bytes("Recovery index is unreadable. Autosave suspended"));
        } else if app.recovery.index.pending != 0 {
            let at: USize = cast<USize>((app.recovery.index.sequence-1)%8);
            app.notice = ak_text_copy(utf8_bytes("Recovery available. Ctrl+R to restore the previous session"));
            if app.recovery.index.slots[at].base != app.doc.source_hash {
                app.notice = ak_text_copy(utf8_bytes("Scene changed on disk. Ctrl+R to inspect the older recovery copy"));
            }
        }
    }

    // Linear Rec.709 to NTSC 1953 (C), ACEScg (D60), Rec.2020 or white-normalized XYZ.
    // Matrices include Bradford chromatic adaptation for the two non-D65 whites.
    fn ak_cc_primary(c: AkVec3, space: USize, back: Bool) -> AkVec3 {
        if space == 2 && !back {
            return AkVec3(ak_geo_dot(c,AkVec3(0.678446299,0.288388083,0.033165618)),
                ak_geo_dot(c,AkVec3(0.016524536,1.051864761,-0.068389296)),
                ak_geo_dot(c,AkVec3(0.017915660,0.050590806,0.931493534)));
        }
        if space == 2 && back {
            return AkVec3(ak_geo_dot(c,AkVec3(1.485961521,-0.403434453,-0.082527068)),
                ak_geo_dot(c,AkVec3(-0.025113592,0.954165574,0.070948018)),
                ak_geo_dot(c,AkVec3(-0.027215932,-0.044062797,1.071278729)));
        }
        if space == 9 && !back {
            return AkVec3(ak_geo_dot(c,AkVec3(0.439701,0.382978,0.177321)),
                ak_geo_dot(c,AkVec3(0.089792,0.813423,0.096785)),
                ak_geo_dot(c,AkVec3(0.017544,0.111544,0.870912)));
        }
        if space == 9 && back {
            return AkVec3(ak_geo_dot(c,AkVec3(2.52169,-1.13413,-0.38756)),
                ak_geo_dot(c,AkVec3(-0.27648,1.37272,-0.09624)),
                ak_geo_dot(c,AkVec3(-0.01538,-0.15298,1.16836)));
        }
        if (space == 5 || space == 8) && !back {
            return AkVec3(ak_geo_dot(c,AkVec3(0.613097402,0.339523146,0.047379451)),
                ak_geo_dot(c,AkVec3(0.070193722,0.916353879,0.013452398)),
                ak_geo_dot(c,AkVec3(0.020615593,0.109569773,0.869814634)));
        }
        if (space == 5 || space == 8) && back {
            return AkVec3(ak_geo_dot(c,AkVec3(1.705050993,-0.621792121,-0.083258872)),
                ak_geo_dot(c,AkVec3(-0.130256418,1.140804737,-0.010548319)),
                ak_geo_dot(c,AkVec3(-0.024003357,-0.128968976,1.152972333)));
        }
        if space == 6 && !back {
            return AkVec3(ak_geo_dot(c,AkVec3(0.627403896,0.329283038,0.043313066)),
                ak_geo_dot(c,AkVec3(0.069097289,0.919540395,0.011362316)),
                ak_geo_dot(c,AkVec3(0.016391439,0.088013308,0.895595253)));
        }
        if space == 6 && back {
            return AkVec3(ak_geo_dot(c,AkVec3(1.660491002,-0.587641139,-0.072849863)),
                ak_geo_dot(c,AkVec3(-0.124550475,1.132899897,-0.008349423)),
                ak_geo_dot(c,AkVec3(-0.018150763,-0.100578898,1.118729661)));
        }
        if space == 7 && !back {
            return AkVec3(ak_geo_dot(c,AkVec3(0.433887346,0.376224009,0.189888645)),
                ak_geo_dot(c,AkVec3(0.212639006,0.715168679,0.072192315)),
                ak_geo_dot(c,AkVec3(0.017750040,0.109447621,0.872802339)));
        }
        if space == 7 && back {
            return AkVec3(ak_geo_dot(c,AkVec3(3.080399091,-1.537383178,-0.543015913)),
                ak_geo_dot(c,AkVec3(-0.921223359,1.875967502,0.045255857)),
                ak_geo_dot(c,AkVec3(0.052873939,-0.203976959,1.151103020)));
        }
        return c;
    }

    fn ak_cc_pow(v: F32, exponent: F32) -> F32 {
        if v <= 0.0 { return 0.0; }
        return exp(log(v)*exponent);
    }

    fn ak_cc_curve(v: F32, space: USize, back: Bool) -> F32 {
        if space == 4 || space == 5 || space == 9 { return v; }
        if space == 8 {
            if back {
                if v <= 0.155251142 { return (v-0.072905534)/10.54023774; }
                return exp((v*17.52-9.72)*0.693147181);
            }
            if v <= 0.0078125 { return 10.54023774*v+0.072905534; }
            return (log(v)*1.442695041+9.72)/17.52;
        }
        if space == 7 {
            if back {
                if v <= 0.206896552 { return (v-0.137931034)*0.12841855; }
                return v*v*v;
            }
            if v <= 0.008856452 { return v*7.787037037+0.137931034; }
            return ak_cc_pow(v,0.333333333);
        }
        let x: F32 = abs(v);
        let mut sign: F32 = 1.0; if v < 0.0 { sign = -1.0; }
        if space == 0 {
            if back {
                if x <= 0.04045 { return v/12.92; }
                return sign*ak_cc_pow((x+0.055)/1.055,2.4);
            }
            if x <= 0.0031308 { return v*12.92; }
            return sign*(1.055*ak_cc_pow(x,0.416666667)-0.055);
        }
        if space == 1 || space == 6 {
            let mut k: F32 = 1.099; let mut t: F32 = 0.018;
            if space == 6 { k = 1.09929683; t = 0.018053969; }
            if back {
                if x < 4.5*t { return v/4.5; }
                return sign*ak_cc_pow((x+k-1.0)/k,2.22222222);
            }
            if x < t { return v*4.5; }
            return sign*(k*ak_cc_pow(x,0.45)+1.0-k);
        }
        if back { return sign*ak_cc_pow(x,2.2); }
        return sign*ak_cc_pow(x,0.45454545);
    }

    fn ak_cc_convert(rgb: AkVec3, space: USize, back: Bool) -> AkVec3 {
        let mut q: AkVec3 = rgb;
        if !back { q = ak_cc_primary(q,space,false); }
        else if space == 7 {
            let l: F32 = (q.x+0.16)/1.16;
            q = AkVec3(l+q.y*0.2,l,l-q.z*0.5);
        }
        q = AkVec3(ak_cc_curve(q.x,space,back),ak_cc_curve(q.y,space,back),ak_cc_curve(q.z,space,back));
        if back { return ak_cc_primary(q,space,true); }
        if space == 7 { return AkVec3(1.16*q.y-0.16,5.0*(q.x-q.y),2.0*(q.y-q.z)); }
        return q;
    }

    fn ak_cc_luma(c: AkVec3, space: USize) -> F32 {
        if space == 7 { return c.x; }
        if space == 6 { return ak_geo_dot(c,AkVec3(0.2627,0.6780,0.0593)); }
        if space == 9 { return ak_geo_dot(c,AkVec3(0.34396645,0.72816610,-0.07213255)); }
        if space == 5 || space == 8 { return ak_geo_dot(c,AkVec3(0.272229,0.674082,0.053689)); }
        if space == 2 { return ak_geo_dot(c,AkVec3(0.299,0.587,0.114)); }
        return ak_geo_dot(c,AkVec3(0.2126,0.7152,0.0722));
    }

    fn ak_cc_wheel(x: F32, y: F32) -> AkVec3 {
        return AkVec3(y,-0.5*y-0.8660254*x,-0.5*y+0.8660254*x);
    }

    fn ak_cc_grade(linear: AkVec3, g: &AkGradePanel) -> AkVec3 {
        let s: USize = g.space;
        let c: AkVec3 = ak_cc_convert(linear,s,false);
        let v: F32 = ak_math_saturate(ak_cc_luma(c,s));
        let low: F32 = ak_math_saturate(1.0-2.0*v);
        let high: F32 = ak_math_saturate(2.0*v-1.0);
        let a: F32 = low*low*(3.0-2.0*low);
        let b: F32 = high*high*(3.0-2.0*high);
        let x: F32 = a*g.values[0]+(1.0-a-b)*g.values[2]+b*g.values[4];
        let y: F32 = a*g.values[1]+(1.0-a-b)*g.values[3]+b*g.values[5];
        let gamma: F32 = 1.0/g.values[7]; let gain: F32 = g.values[8]; let lift: F32 = g.values[9];
        let mut out: AkVec3 = zero<AkVec3>();
        if s == 7 {
            out = AkVec3(ak_cc_pow(v,gamma)*gain+lift,c.y*g.values[6]+0.32*(y+0.65*x),c.z*g.values[6]+0.32*(0.6*y-x));
        } else {
            let n: AkVec3 = AkVec3(v,v,v);
            let tint: AkVec3 = ak_cc_wheel(x,y);
            let m: F32 = ak_cc_luma(tint,s);
            let chroma: AkVec3 = ak_geo_add(ak_geo_scale(ak_geo_subtract(c,n),g.values[6]),ak_geo_scale(ak_geo_subtract(tint,AkVec3(m,m,m)),0.24));
            let q: AkVec3 = ak_geo_add(n,chroma);
            out = AkVec3(ak_cc_pow(q.x,gamma)*gain+lift,ak_cc_pow(q.y,gamma)*gain+lift,ak_cc_pow(q.z,gamma)*gain+lift);
        }
        return ak_geo_min(AkVec3(1.0,1.0,1.0),ak_geo_max(zero<AkVec3>(),ak_cc_convert(out,s,true)));
    }

    fn ak_cc_changed(g: &AkGradePanel) -> Bool {
        for i in 0..6 { if g.values[i] != 0.0 { return true; } }
        return g.values[6] != 1.0 || g.values[7] != 1.0 || g.values[8] != 1.0 || g.values[9] != 0.0;
    }

    fn ak_cc_cube(g: &AkGradePanel, base: &AkColorLut, n: USize) -> AkColorLut {
        let mut lut: AkColorLut = zero<AkColorLut>();
        lut.edge = n; lut.high = AkVec3(1.0,1.0,1.0); resize(&mut lut.colors,n*n*n);
        let step: F32 = 1.0/cast<F32>(n-1);
        for i in 0..n*n*n {
            let c: AkVec3 = AkVec3(cast<F32>(i%n)*step,cast<F32>((i/n)%n)*step,cast<F32>(i/(n*n))*step);
            lut.colors[i] = ak_cc_grade(ak_lut_color(base,c,1.0),g);
        }
        return move lut;
    }

    fn ak_cc_copy(lut: &AkColorLut) -> AkColorLut {
        let mut out: AkColorLut = zero<AkColorLut>();
        out.edge = lut.edge; out.low = lut.low; out.high = lut.high;
        resize(&mut out.colors,len(&lut.colors));
        for i in 0..len(&lut.colors) { out.colors[i] = lut.colors[i]; }
        return move out;
    }

    fn ak_cc_same(a: &AkColorLut, b: &AkColorLut) -> Bool {
        if a.edge < 2 || a.edge != b.edge || len(&a.colors) != len(&b.colors) ||
            !ak_geo_vec_nearly(a.low,b.low,0.0,0.0) || !ak_geo_vec_nearly(a.high,b.high,0.0,0.0) { return false; }
        for i in 0..len(&a.colors) {
            let p: AkVec3 = a.colors[i]; let q: AkVec3 = b.colors[i];
            if p.x != q.x || p.y != q.y || p.z != q.z { return false; }
        }
        return true;
    }

    fn ak_cc_path(path: Slice<U8>) -> Buffer<U8> {
        let mut file: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut file,utf8_bytes(".akgrade"));
        return move file;
    }

    fn ak_cc_store(g: &AkGradePanel, world: &AkWorld, path: Slice<U8>) -> Bool {
        if len(path) == 0 || !ak_cc_same(&g.baked,&world.lut) { return true; }
        let mut data_: Buffer<U8> = ak_text_copy(utf8_bytes("AKGRADE 1"));
        ak_scene_emit_signed(&mut data_,cast<I64>(g.saved_space));
        for i in 0..11 { if !ak_scene_emit_real(&mut data_,cast<F64>(g.saved[i])) { return false; } }
        ak_scene_emit_signed(&mut data_,cast<I64>(g.base.edge));
        if g.base.edge != 0 {
            if !ak_scene_emit_vec3(&mut data_,g.base.low) || !ak_scene_emit_vec3(&mut data_,g.base.high) { return false; }
            for i in 0..len(&g.base.colors) {
                if i%16 == 0 { push(&mut data_,U8(10)); }
                if !ak_scene_emit_vec3(&mut data_,g.base.colors[i]) { return false; }
            }
        }
        push(&mut data_,U8(10));
        let name: Buffer<U8> = ak_cc_path(path);
        return os_file_write_atomic(slice(&name,0,len(&name)),slice(&data_,0,len(&data_))) == 0;
    }

    fn ak_cc_restore(g: &mut AkGradePanel, world: &AkWorld, path: Slice<U8>) -> Bool {
        if len(path) == 0 || world.lut.edge != 33 { return false; }
        let name: Buffer<U8> = ak_cc_path(path);
        let file: OsRead = os_file_read(slice(&name,0,len(&name)),8388608);
        if file.status != 0 { return false; }
        let input: Slice<U8> = slice(&file.bytes,0,len(&file.bytes));
        let mut cur: AkSceneCursor = AkSceneCursor(0,true);
        if !ak_scene_equals(input,ak_scene_word(input,&mut cur),utf8_bytes("AKGRADE")) || ak_scene_u32(input,&mut cur) != 1 { return false; }
        let mut draft: AkGradePanel = zero<AkGradePanel>();
        draft.space = cast<USize>(ak_scene_u32(input,&mut cur));
        if draft.space > 9 { return false; }
        let low: Array<F32,11> = array<Array<F32,11>>(-1.0,-1.0,-1.0,-1.0,-1.0,-1.0,0.0,0.25,0.0,-0.5,0.0);
        let high: Array<F32,11> = array<Array<F32,11>>(1.0,1.0,1.0,1.0,1.0,1.0,2.0,3.0,3.0,0.5,1.0);
        for i in 0..11 {
            let v: F32 = ak_scene_f32(input,&mut cur);
            if !cur.valid || !is_finite(v) || v < low[i] || v > high[i] { return false; }
            draft.values[i] = v;
        }
        let n: USize = cast<USize>(ak_scene_u32(input,&mut cur));
        if !cur.valid || n == 1 || n > 33 { return false; }
        if n > 1 {
            draft.base.edge = n;
            draft.base.low = ak_scene_read_vec3(input,&mut cur); draft.base.high = ak_scene_read_vec3(input,&mut cur);
            for j in 0..n*n*n {
                let v: AkVec3 = ak_scene_read_vec3(input,&mut cur);
                if !cur.valid { return false; }
                push(&mut draft.base.colors,v);
            }
            if !ak_lut_valid(&draft.base) { return false; }
        }
        ak_scene_skip_space(input,&mut cur);
        if !cur.valid || cur.next != len(input) { return false; }
        let baked: AkColorLut = ak_cc_cube(&draft,&draft.base,33);
        if !ak_cc_same(&baked,&world.lut) { return false; }
        g.baked = move baked; g.base = move draft.base;
        g.saved = draft.values; g.saved_space = draft.space;
        return true;
    }

    fn ak_cc_apply(app: &mut AkEditor) -> Bool {
        let changed: Bool = ak_cc_changed(&app.grade);
        let mix: F32 = app.grade.values[10];
        if !changed && !app.grade.resume && (app.doc.live.scene.world.lut.edge < 2 || app.doc.live.scene.world.post.film[5] == mix) {
            app.grade.open = false; return true;
        }
        let mut p: AkPost = app.doc.live.scene.world.post;
        if !ak_post_valid(p) { p = ak_post_defaults(); }
        let mut lut: AkColorLut = zero<AkColorLut>();
        if changed {
            lut = ak_cc_cube(&app.grade,&app.grade.base,33);
            if lut.edge == 0 { return ak_edit_fail(&mut app.doc,"Invalid color correction",utf8_bytes(""),0); }
        } else if app.grade.resume { lut = ak_cc_copy(&app.grade.base); }
        let mut edge: USize = app.doc.live.scene.world.lut.edge;
        if changed || app.grade.resume { edge = lut.edge; }
        p.film[5] = 0.0;
        if edge >= 2 {
            if mix > 0.0 { p.enabled = true; }
            p.film[5] = mix;
        }
        if changed || app.grade.resume {
            if !ak_edit_lut_commit(&mut app.doc,p,move lut) { return false; }
        } else if !ak_edit_post_commit(&mut app.doc,p) { return false; }
        if changed {
            app.grade.saved = app.grade.values; app.grade.saved_space = app.grade.space;
            app.grade.baked = ak_cc_copy(&app.doc.live.scene.world.lut);
        } else { app.grade.baked = zero<AkColorLut>(); }
        app.grade.open = false; app.fx_solo = 0;
        app.notice = ak_text_copy(utf8_bytes("Color grade applied    /    Ctrl+Z to undo"));
        return true;
    }

    fn ak_cc_reset(g: &mut AkGradePanel, mix: F32) -> Unit {
        for i in 0..6 { g.values[i] = 0.0; }
        g.values[6] = 1.0; g.values[7] = 1.0; g.values[8] = 1.0; g.values[9] = 0.0;
        g.values[10] = ak_math_saturate(mix);
        g.dirty = true; g.drag = 0;
    }

    fn ak_cc_capture(app: &mut AkEditor) -> Unit {
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,256,144) { return; }
        let mut camera: AkRasterCamera = ak_view_camera(app.view);
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        pass_.orthographic = app.view.ortho;
        camera.tangent_x = camera.tangent_y*1.7777778;
        if app.desk.game {
            camera = ak_shot_camera(&app.doc.live.scene.world,256,144,true,app.doc.library.canvas_time);
            pass_.orthographic = camera.canvas;
        }
        let post: AkPost = app.doc.live.scene.world.post;
        app.doc.live.scene.world.post.film[5] = 0.0;
        ak_raster_scene_layers(&mut frame,&app.doc.live.scene.world,camera,&app.doc.library,&mut pass_,true);
        app.doc.live.scene.world.post = post;
        app.grade.input = move frame.pixels;
        app.grade.dirty = true;
    }

    fn ak_cc_open(app: &mut AkEditor) -> Unit {
        if app.play.active { ak_edit_fail(&mut app.doc,"Stop Play before editing the color grade",utf8_bytes(""),0); return; }
        let mut mix: F32 = 1.0;
        if app.doc.live.scene.world.lut.edge > 1 { mix = app.doc.live.scene.world.post.film[5]; }
        if app.stage.active { ak_edit_fail(&mut app.doc,"Color correction belongs to the scene",utf8_bytes(""),0); return; }
        ak_cc_reset(&mut app.grade,mix);
        app.grade.resume = ak_cc_same(&app.grade.baked,&app.doc.live.scene.world.lut);
        if !app.grade.resume {
            app.grade.resume = ak_cc_restore(&mut app.grade,&app.doc.live.scene.world,slice(&app.doc.path,0,len(&app.doc.path)));
        }
        if app.grade.resume {
            app.grade.values = app.grade.saved;
            app.grade.values[10] = mix;
            app.grade.space = app.grade.saved_space;
        } else {
            app.grade.baked = zero<AkColorLut>();
            app.grade.base = ak_cc_copy(&app.doc.live.scene.world.lut);
        }
        app.grade.open = true; app.grade.before = false; app.fx_solo = 0;
        app.grade.gpu = false; app.grade.dirty = true; resize(&mut app.grade.input,0);
    }

    fn ak_stage_suspend(app: &mut AkEditor) -> Unit {
        app.stage.view = app.view; app.stage.scene = move app.doc; app.stage.active = true;
        app.stage.selection = move app.selection; app.stage.folded = move app.folded; app.stage.trail = move app.desk.trail;
        app.doc = zero<AkDocument>(); app.folded = buffer<AkEntityId>(0);
        app.selection = zero<AkSelection>(); app.desk.trail = zero<AkSelectionTrail>();
    }

    fn ak_stage_resume(app: &mut AkEditor) -> Unit {
        let aspect: F32 = app.view.aspect;
        app.doc = move app.stage.scene; app.view = app.stage.view; app.view.aspect = aspect;
        app.stage.scene = zero<AkDocument>();
    }

    fn ak_stage_context(app: &mut AkEditor) -> Unit {
        app.selection = zero<AkSelection>(); app.desk.trail = zero<AkSelectionTrail>();
        app.doc.copied_generation = 0; app.preview_id = zero<AkEntityId>();
        app.hierarchy = 0; app.inspector = 0; app.reveal = true; app.files = false;
        app.field_ = 0; app.pending = 0; app.desk.game = false; app.desk.revision = 0;
        app.material_panel = false; app.play.panel = false; app.graph.open = false;
        app.sky_panel = false; app.land.open = false; app.ui.open = false; app.tex.open = false;
        app.media.panel = 0; app.desk.dock.maximized = false;
        resize(&mut app.desk.properties,0); resize(&mut app.filter,0);
        resize(&mut app.folded,0); app.desk.last_click = 0;
    }

    fn ak_stage_whole(world: &AkWorld, id: AkEntityId) -> Bool {
        if ak_ecs_row(world,id) == 0 || world.entities[cast<USize>(id.index)-1].family.parent.index != 0 { return false; }
        let group: Buffer<AkEntityId> = ak_family_group(world,id);
        return len(&group) == len(&world.order);
    }

    fn ak_stage_open(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.stage.active || app.play.active || !ak_tree_path(path) || !ak_editor_commit_text(app) {
            return ak_edit_fail(&mut app.doc,"Finish editing before opening a prefab",path,0);
        }
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_edit_copy(&app.doc.root); doc.path = ak_asset_join(slice(&doc.root,0,len(&doc.root)),path);
        if !ak_edit_reload(&mut doc) { app.doc.error = move doc.error; return false; }
        let id: AkEntityId = ak_ecs_id_at(&doc.live.scene.world,0);
        if !ak_stage_whole(&doc.live.scene.world,id) { return ak_edit_fail(&mut app.doc,"Invalid prefab hierarchy",path,0); }
        app.stage.path = ak_text_copy(path); app.stage.owner = id;
        ak_stage_suspend(app);
        app.doc = move doc; app.doc.live.selected = id;
        ak_stage_context(app); ak_editor_frame_scene(app);
        app.notice = ak_text_copy(utf8_bytes("Prefab mode    /    ")); ak_text_append(&mut app.notice,path);
        return true;
    }

    fn ak_stage_save(app: &mut AkEditor) -> Bool {
        if !app.stage.active || !ak_editor_commit_text(app) { return false; }
        let path: Slice<U8> = slice(&app.stage.path,0,len(&app.stage.path));
        if !ak_stage_whole(&app.doc.live.scene.world,app.stage.owner) {
            return ak_edit_fail(&mut app.doc,"Keep the original root and parent all other objects to it",path,0);
        }
        let file: OsRead = os_file_read(slice(&app.doc.path,0,len(&app.doc.path)),536870912);
        if file.status != 0 || ak_edit_digest(&file.bytes) != app.doc.source_hash {
            return ak_edit_fail(&mut app.doc,"Prefab changed on disk. Save a separate copy",path,file.status);
        }
        let old: AkEntityId = app.doc.live.selected;
        app.doc.live.selected = app.stage.owner;
        let ok: Bool = ak_prefab_save(&mut app.doc,path,true);
        app.doc.live.selected = old;
        if !ok { return false; }
        let saved: OsRead = os_file_read(slice(&app.doc.path,0,len(&app.doc.path)),536870912);
        if saved.status != 0 { return ak_edit_fail(&mut app.doc,"Cannot verify saved prefab",path,saved.status); }
        app.doc.saved = app.doc.live.revision; app.doc.source_hash = ak_edit_digest(&saved.bytes);
        app.scanned = false; app.desk.attempted = false;
        app.notice = ak_text_copy(utf8_bytes("Prefab saved    /    ")); ak_text_append(&mut app.notice,path);
        return true;
    }

    fn ak_stage_exit(app: &mut AkEditor, discard: Bool) -> Bool {
        if !app.stage.active { return false; }
        if !discard && (!ak_editor_commit_text(app) || (ak_edit_dirty(&app.doc) && !ak_stage_save(app))) { return false; }
        if discard && ak_edit_dirty(&app.doc) && app.native_window != 0 {
            let choice: I32 = ak_file_confirm(app.native_window,slice(&app.doc.path,0,len(&app.doc.path)));
            if choice != 7 && (choice != 6 || !ak_stage_save(app)) { return false; }
        }
        ak_stage_resume(app); ak_stage_context(app);
        app.selection = move app.stage.selection; app.folded = move app.stage.folded;
        app.desk.trail = move app.stage.trail;
        app.stage = zero<AkPrefabStage>();
        if !ak_link_refresh(&mut app.doc) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Scene restored    /    Linked instances synchronized"));
        return true;
    }

    fn ak_prefab_unique(app: &AkEditor, base: Slice<U8>) -> Buffer<U8> {
        let mut clean: Buffer<U8> = buffer<U8>(0);
        for i in 0..len(base) {
            let c: U8 = base[i];
            if c < 32 || c == 34 || c == 42 || c == 47 || c == 58 || c == 60 || c == 62 || c == 63 || c == 92 || c == 124 { push(&mut clean,U8(95)); }
            else { push(&mut clean,c); }
        }
        if len(&clean) == 0 || len(&clean) > 168 { clean = ak_text_copy(utf8_bytes("Prefab")); }
        let size: USize = len(&clean);
        for i in 0..10000 {
            resize(&mut clean,size);
            if i != 0 { push(&mut clean,U8(95)); ak_text_unsigned(&mut clean,cast<U64>(i+1)); }
            ak_text_append(&mut clean,utf8_bytes(".akprefab"));
            let rel: Buffer<U8> = ak_asset_join(slice(&app.browser.folder,0,len(&app.browser.folder)),slice(&clean,0,len(&clean)));
            let full: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),slice(&rel,0,len(&rel)));
            if os_file_size(slice(&full,0,len(&full))).status != 0 { return move rel; }
        }
        return buffer<U8>(0);
    }

    fn ak_prefab_drop(app: &mut AkEditor, source: Slice<U8>, dest: Slice<U8>) -> Bool {
        if app.play.active { return false; }
        let copy: Bool = len(source) != 0;
        let replace: Bool = len(dest) != 0;
        let mut path: Buffer<U8> = ak_text_copy(dest);
        let id: AkEntityId = app.doc.live.selected;
        if copy && !ak_tree_path(source) { return false; }
        if !copy && ak_ecs_row(&app.doc.live.scene.world,id) == 0 { return ak_edit_fail(&mut app.doc,"Select a prefab root first",dest,0); }
        if replace {
            if !ak_tree_path(dest) || ak_text_equal(source,dest) { return false; }
            if app.stage.active && ak_edit_equal(&app.stage.path,dest) { return ak_edit_fail(&mut app.doc,"Use Save inside the open prefab",dest,0); }
            if ak_file_question(app.native_window,dest,true) != 6 { return false; }
            ak_control_reset(&mut app.play.controls,&mut app.input);
        } else if copy {
            let at: USize = ak_settings_parent(source);
            path = ak_prefab_unique(&*app,slice(&source,at,len(source)-at-9));
        } else {
            let name: &Buffer<U8> = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1].name;
            path = ak_prefab_unique(&*app,slice(name,0,len(name)));
        }
        let rel: Slice<U8> = slice(&path,0,len(&path));
        if !ak_tree_path(rel) { return ak_edit_fail(&mut app.doc,"Invalid prefab destination",rel,0); }
        if copy {
            let input: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),source);
            let out: Buffer<U8> = ak_asset_join(slice(&app.doc.root,0,len(&app.doc.root)),rel);
            let file: OsRead = os_file_read(slice(&input,0,len(&input)),536870912);
            if file.status != 0 { return ak_edit_fail(&mut app.doc,"Cannot read prefab",source,file.status); }
            let parsed: AkSceneLoad = ak_scene_parse_mode(slice(&file.bytes,0,len(&file.bytes)),true);
            if parsed.status != 0 || !ak_stage_whole(&parsed.scene.world,ak_ecs_id_at(&parsed.scene.world,0)) {
                return ak_edit_fail(&mut app.doc,"Invalid prefab",source,parsed.status);
            }
            let status: I32 = os_file_write_atomic(slice(&out,0,len(&out)),slice(&file.bytes,0,len(&file.bytes)));
            if status != 0 { return ak_edit_fail(&mut app.doc,"Could not copy prefab",rel,status); }
        } else if !ak_prefab_save(&mut app.doc,rel,replace) { return false; }
        if replace && !ak_link_refresh(&mut app.doc) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Saved prefab    /    ")); ak_text_append(&mut app.notice,rel);
        app.scanned = false; app.desk.attempted = false;
        return true;
    }


    fn ak_editor_save(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.stage.active { return ak_stage_save(app); }
        if !app.play.active { return ak_editor_save_source(app,path); }
        ak_edit_exchange(&mut app.doc.live,&mut app.play.original);
        let saved: Bool = ak_editor_save_source(app,path);
        ak_edit_exchange(&mut app.doc.live,&mut app.play.original);
        return saved;
    }

    fn ak_editor_save_source(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        let same: Bool = ak_edit_equal(&app.doc.path,path);
        if !ak_edit_save(&mut app.doc,path) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Scene saved"));
        if !ak_cc_store(&app.grade,&app.doc.live.scene.world,path) {
            app.doc.error = ak_text_copy(utf8_bytes("Scene and LUT saved, could not write editable .akgrade settings"));
        }
        if !same {
            let interval: U64 = app.recovery.interval;
            ak_editor_watch(app,interval);
        } else if !ak_recovery_ack(&mut app.recovery,&app.doc) {
            app.doc.error = ak_text_copy(utf8_bytes("Saved scene, could not update recovery index"));
        }
        return true;
    }

    fn ak_editor_autosave(app: &mut AkEditor, now: U64) -> Bool {
        if app.stage.active || app.play.active || app.recovery.interval == 0 || !app.recovery.valid || now < app.recovery.due ||
            app.drag.button != 0 || app.terrain.drag != 0 || app.field_ != 0 || app.pending != 0 { return false; }
        app.recovery.due = saturating_add(now,app.recovery.interval);
        if !ak_edit_dirty(&app.doc) || app.doc.live.revision == app.recovery.revision { return false; }
        if ak_recovery_write(&mut app.recovery,&mut app.doc) {
            app.notice = ak_text_copy(utf8_bytes("Recovery snapshot saved"));
        }
        return true;
    }

    fn ak_dialog_kind(f: USize) -> USize {
        if f == 26 { return 13; }
        if f == 27 || f == 49 { return 12; }
        if f == 67 { return 8; }
        if (f >= 149 && f <= 153) || f == 640 || f == 300 { return 10; }
        if f == 230 { return 9; }
        if f == 270 { return 14; }
        if f == 271 || f == 281 || f == 279 { return 15; }
        if f >= 272 && f <= 274 { return 16; }
        if f == 277 || f == 2820 { return 7; }
        if f == 278 { return 5; }
        if f == 400 { return 11; }
        return 0;
    }

    fn ak_dialog_relative(root: Slice<U8>, path: Slice<U8>) -> USize {
        let mut n: USize = len(root);
        while n > 0 && os_path_separator(root[n-1]) { n = n-1; }
        if n == 0 || len(path) < n { return 0; }
        for i in 0..n {
            if os_path_separator(root[i]) && os_path_separator(path[i]) { continue; }
            if ak_asset_lower(root[i]) != ak_asset_lower(path[i]) { return 0; }
        }
        if len(path) == n { return n; }
        if !os_path_separator(path[n]) { return 0; }
        return n+1;
    }

    fn ak_editor_dialog(app: &mut AkEditor, f: USize) -> Bool {
        let kind: USize = ak_dialog_kind(f);
        if app.play.active || kind == 0 { return false; }
        let save: Bool = f == 67 || f == 277 || f == 272 || f == 273;
        let mut root: Buffer<U8> = ak_file_full(slice(&app.doc.root,0,len(&app.doc.root)));
        if kind == 16 { root = ak_file_full(slice(&app.project.root,0,len(&app.project.root))); }
        let mut start: Buffer<U8> = ak_text_copy(utf8_bytes("asset"));
        if save || ((kind >= 10 && kind <= 13) && ak_asset_logical_path(slice(&app.text,0,len(&app.text)))) {
            start = ak_edit_copy(&app.text);
        }
        if f == 2820 { start = ak_text_copy(utf8_bytes("Prefabs/object.akprefab")); }
        let initial: Buffer<U8> = ak_asset_join(slice(&root,0,len(&root)),slice(&start,0,len(&start)));
        let mut choice: AkFileChoice = zero<AkFileChoice>();
        if kind == 15 { choice = ak_folder_pick(app.native_window,f != 279); }
        else { choice = ak_file_pick(app.native_window,slice(&initial,0,len(&initial)),save,kind); }
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns(); app.field_ = 0;
        if choice.error != 0 { return ak_edit_fail(&mut app.doc,"File dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        if len(&choice.path) == 0 { return true; }
        let path: Slice<U8> = slice(&choice.path,0,len(&choice.path));
        let asset: Bool = kind >= 10 && kind <= 13;
        if asset || kind == 7 || kind == 16 || f == 279 {
            let at: USize = ak_dialog_relative(slice(&root,0,len(&root)),path);
            if at == 0 {
                if !asset { return ak_edit_fail(&mut app.doc,"Choose a location inside the project",path,0); }
                if !ak_browser_import(&mut app.doc,&app.browser,path) { return false; }
                let name: USize = ak_settings_parent(path);
                app.text = ak_asset_join(slice(&app.browser.folder,0,len(&app.browser.folder)),slice(&path,name,len(path)-name));
                app.scanned = false; app.desk.attempted = false;
            } else { app.text = ak_text_copy(slice(&path,at,len(path)-at)); }
            for i in 0..len(&app.text) { if app.text[i] == 92 { app.text[i] = 47; } }
        } else { app.text = ak_text_copy(path); }
        if f == 2820 {
            let ok: Bool = ak_prefab_spawn(&mut app.doc,slice(&app.text,0,len(&app.text)),app.view.focus,false);
            if ok { app.reveal = true; app.files = false; }
            return ok;
        }
        app.field_ = f;
        let ok: Bool = ak_editor_commit_text(app);
        app.field_ = 0;
        return ok;
    }

    fn ak_inspect_stat(f: USize) -> Bool {
        return (f >= 282 && f <= 293) || (f >= 820 && f <= 826) || (f >= 850 && f <= 873) || f == 886;
    }

    fn ak_stat_label(f: USize) -> Utf8 {
        if f >= 820 && f <= 826 { return ak_property_label(f); }
        if f == 886 { return "Tracer mm"; }
        if f >= 850 {
            let names: Array<Utf8,24> = array<Array<Utf8,24>>("Magazine","Reserve","RPM","Reload s","Burst","Pellets","Power","Blast","Recoil","Muzzle",
                "Speed m/s","Mass g","Bore mm","Drag","Gravity","Range m","Spread deg","Air","Wind X","Wind Y","Wind Z","Bounces","Layers","Passes");
            return names[f-850];
        }
        let hp: Array<Utf8,12> = array<Array<Utf8,12>>("Max HP","Armor","Regen / s","Delay (s)","Kinetic","Heat","Shock","Blast","Min (N s)","HP / N s","Pieces","Speed m/s");
        return hp[f-282];
    }

    fn ak_stat_text(e: &AkEntity, f: USize) -> Buffer<U8> {
        if f >= 820 && f <= 826 { return ak_property_text(e,f,true); }
        if f >= 850 { return ak_property_decimal(ak_arms_value(e.weapon,zero<AkPhysicsCollider>(),f-850),true); }
        return ak_property_decimal(cast<F64>(ak_health_value(e.health,f-282)),true);
    }

    fn ak_editor_begin_text(app: &mut AkEditor, field_: USize) -> Bool {
        if app.play.active && !(field_ >= 2 && field_ <= 10 && ak_editor_live_ready(&*app,app.doc.live.selected)) { return false; }
        if ak_inspect_stat(field_) {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let item: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if field_ >= 820 && field_ <= 826 {
                if field_ == 820 || !ak_property_present(item,field_) { return false; }
                app.text = ak_property_text(item,field_,false);
            } else { app.text = ak_stat_text(item,field_); }
        } else if field_ == 700 { app.text = ak_edit_copy(&app.desk.filter); }
        else if field_ == 701 { app.text = ak_edit_copy(&app.desk.properties); }
        else if field_ >= 600 && field_ <= 662 {
            app.text = ak_fx_field(&app.doc,field_,false);
        } else if (field_ >= 500 && field_ <= 548) || (field_ >= 550 && field_ <= 559) {
            app.text = ak_ai_field(&app.doc,&app.ai,field_,false);
        } else if field_ >= 400 && field_ <= 435 {
            app.text = ak_media_text(&app.doc,&app.media,field_,false);
        } else if field_ >= 300 && field_ <= 345 {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if e.widget.kind == 0 { return false; }
            app.text = ak_widget_edit_text(e,field_,false);
        } else if field_ >= 270 && field_ <= 281 {
            resize(&mut app.text,0);
            if field_ == 270 { app.text = ak_edit_copy(&app.project.root); }
            if field_ == 272 || field_ == 273 || field_ == 274 { app.text = ak_text_copy(utf8_bytes("Scenes/Scene.akscene")); }
            if field_ == 275 { app.text = ak_edit_copy(&app.project.name); }
            if field_ == 276 { app.text = ak_property_decimal(app.project.hz,true); }
            if field_ == 280 { app.text = ak_text_copy(utf8_bytes(ak_settings_profile_name(app.project.profile))); }
            if field_ == 277 {
                if !ak_command_enabled(&app.doc,17) { return false; }
                app.text = ak_text_copy(utf8_bytes("Prefabs/"));
                let at: USize = cast<USize>(app.doc.live.selected.index)-1;
                ak_text_append(&mut app.text,slice(&app.doc.live.scene.world.entities[at].name,0,len(&app.doc.live.scene.world.entities[at].name)));
                ak_text_append(&mut app.text,utf8_bytes(".akprefab"));
            }
            if field_ == 279 { app.text = ak_edit_copy(&app.browser.folder); }
        } else if (field_ >= 37 && field_ <= 48) || (field_ >= 132 && field_ <= 146) {
            if !ak_command_enabled(&app.doc,17) { return false; }
            app.text = ak_body_text(&app.doc,field_,false);
        } else if field_ == 36 { resize(&mut app.text,0); }
        else if field_ == 34 { app.text = ak_edit_copy(&app.filter); }
        else if field_ == 35 || field_ == 68 { app.text = ak_edit_copy(&app.doc.path); }
        else if field_ == 67 { app.text = ak_text_copy(utf8_bytes("game.akpak")); }
        else {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if !ak_property_present(e,field_) { return false; }
            app.text = ak_property_text(e,field_,false);
        }
        app.field_ = field_;
        app.caret = AkCaret(len(&app.text),0);
        ak_editor_reset_message(app);
        let image: Bool = field_ != 300 || (ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 &&
            app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].widget.kind == 9);
        if app.native_window != 0 && image && ak_dialog_kind(field_) != 0 { return ak_editor_dialog(app,field_); }
        return true;
    }

    fn ak_editor_commit_text(app: &mut AkEditor) -> Bool {
        let f: USize = app.field_;
        app.number = zero<AkNumberDrag>();
        if f == 930 {
            let mut step: F64 = 0.0;
            app.field_ = 0;
            if !ak_number_parse(&mut app.text,&mut step) || !(step >= 0.001 && step <= 1024.0) {
                return ak_edit_fail(&mut app.doc,"Snap step must be 0.001 to 1024 metres",utf8_bytes(""),0);
            }
            app.view.grid_step = cast<F32>(step); app.view.snap = true;
            return true;
        }
        if f >= 920 && f < 930 {
            let mut value: F64 = 0.0;
            app.field_ = 0;
            if !ak_number_parse(&mut app.text,&mut value) || abs(value) > 9999.0 { return ak_edit_fail(&mut app.doc,"Invalid location or time",utf8_bytes(""),0); }
            return ak_weather_geo(&mut app.doc,f-920,cast<F32>(value));
        }
        if ak_number_field(f) && !((f == 717 || f == 764) && ak_settings_folded(slice(&app.text,0,len(&app.text)),utf8_bytes("auto"))) {
            let mut raw: F64 = 0.0;
            if !ak_number_parse(&mut app.text,&mut raw) {
                app.field_ = 0;
                return ak_edit_fail(&mut app.doc,"Invalid number. Previous value kept",utf8_bytes(""),0);
            }
            if f >= 821 && f <= 826 {
                app.field_ = 0;
                return !app.play.active && ak_edit_property(&mut app.doc,f,slice(&app.text,0,len(&app.text)));
            }
            if f >= 850 && f <= 911 {
                app.field_ = 0;
                if ak_arms_number(app,f-850,raw) { return true; }
                return ak_edit_fail(&mut app.doc,"Value outside the allowed range. Previous value kept",utf8_bytes(""),0);
            }
            if f >= 282 && f <= 295 {
                app.field_ = 0;
                if ak_editor_health_number(app,f-282,raw) { return true; }
                if len(&app.doc.error) == 0 { return ak_edit_fail(&mut app.doc,"Invalid health value",utf8_bytes(""),0); }
                return false;
            }
            let scale_index: USize = ak_paint_scale_index(f);
            if scale_index < 6 {
                app.field_ = 0;
                if raw < 0.0 || raw > 65535.0 || floor(raw) != raw || cast<F32>(raw) != ak_paint_scale_limit(scale_index,cast<F32>(raw)) {
                    if scale_index >= 3 {
                        return ak_edit_fail(&mut app.doc,"Use whole values for near multiplier (1-64), range (50-300 m) and fade (1-300 m)",utf8_bytes(""),0);
                    }
                    return ak_edit_fail(&mut app.doc,"Use whole repeats (1-64, far 0 = off) or a fade start of 1-65535 metres",utf8_bytes(""),0);
                }
                if app.play.active || !ak_paint_scale(&mut app.doc,app.terrain.layer,scale_index,cast<USize>(raw)) { return false; }
                ak_paint_scale_rebase(&app.doc,&mut app.terrain);
                return true;
            }
            if f >= 788 && f < 796 {
                app.field_ = 0;
                if abs(raw) > 32768.0 || cast<F32>(raw) != ak_land_size_limit(f-788,cast<F32>(raw)) {
                    return ak_edit_fail(&mut app.doc,"Terrain value outside range. Cells and steps must be integers",utf8_bytes(""),0);
                }
                app.terrain.dimensions[f-788] = cast<F32>(raw);
                return true;
            }
            if f >= 796 && f < 800 {
                app.field_ = 0;
                if raw > 32768.0 { raw = 32768.0; }
                if raw < -32768.0 { raw = -32768.0; }
                return ak_paint_parameter(&mut app.terrain,f-796,cast<F32>(raw));
            }
            if f >= 800 && f <= 816 {
                app.field_ = 0;
                if raw > 1.0e30 { raw = 1.0e30; }
                if raw < -1.0e30 { raw = -1.0e30; }
                return ak_land_parameter(&mut app.terrain,&mut app.land,f-800,cast<F32>(raw));
            }
            if !ak_number_wide(f) {
                if raw > 1.0e30 { raw = 1.0e30; }
                if raw < -1.0e30 { raw = -1.0e30; }
                let mut n: F64 = cast<F64>(ak_number_bound(&app.doc,f,cast<F32>(raw)));
                if f == 82 || f == 332 || f == 50 {
                    n = raw;
                    if f == 50 {
                        if n > 2147483647.0 { n = 2147483647.0; }
                        if n < -2147483648.0 { n = -2147483648.0; }
                    } else {
                        if n < 0.0 { n = 0.0; }
                        if n > 4294967295.0 { n = 4294967295.0; }
                    }
                }
                if ak_number_integer(f) {
                    resize(&mut app.text,0);
                    ak_text_signed(&mut app.text,cast<I64>(floor(n+0.5)));
                } else if n != cast<F64>(cast<F32>(raw)) || abs(raw) >= 1.0e30 {
                    app.text = ak_property_decimal(n,false);
                }
            }
        }
        let ok: Bool = ak_editor_commit_value(app);
        if !ok && (ak_number_field(f) || (f >= 231 && f < 264)) {
            app.field_ = 0;
            if len(&app.doc.error) == 0 { app.doc.error = ak_text_copy(utf8_bytes("Value rejected. Previous value kept")); }
        }
        return ok;
    }

    fn ak_editor_live_ready(app: &AkEditor, id: AkEntityId) -> Bool {
        return app.play.active && !app.play.invalid && app.play.flow.activated == 0 && app.play.flow.mode == 0 &&
            ak_ecs_row(&app.play.original.scene.world,id) != 0 && ak_ecs_row(&app.doc.live.scene.world,id) != 0;
    }

    // Only the axes touched by the author cross from simulation to history.
    fn ak_editor_live_commit(app: &mut AkEditor, old: AkDrag, position: AkWorldPosition, pose: AkEulerTransform) -> Bool {
        let slot: USize = cast<USize>(old.id.index)-1;
        let mut next: AkEditState = ak_edit_branch(&app.play.original);
        next.selected = old.id;
        let previous: AkWorldPosition = ak_ecs_position(&app.doc.live.scene.world.entities[slot]);
        {
            let item: &mut AkEntity = &mut next.scene.world.entities[slot];
            if old.view.tool == 18 {
                let mut point: AkWorldPosition = ak_ecs_position(&*item);
                if position.x != previous.x || position.cell.x != previous.cell.x { point.x = position.x; point.cell.x = position.cell.x; }
                if position.y != previous.y || position.cell.y != previous.cell.y { point.y = position.y; point.cell.y = position.cell.y; }
                if position.z != previous.z || position.cell.z != previous.cell.z { point.z = position.z; point.cell.z = position.cell.z; }
                ak_edit_position(item,point);
            } else {
                let mut t: AkEulerTransform = item.transform.value;
                for i in 0..3 {
                    if old.view.tool == 19 && ak_edit_axis(pose.rotation,i) != ak_edit_axis(old.transform.value.rotation,i) {
                        ak_edit_set_axis(&mut t.rotation,i,ak_edit_axis(pose.rotation,i));
                    }
                    if old.view.tool == 20 && ak_edit_axis(pose.scale,i) != ak_edit_axis(old.transform.value.scale,i) {
                        ak_edit_set_axis(&mut t.scale,i,ak_edit_axis(pose.scale,i));
                    }
                }
                ak_ecs_set_transform(item,t);
            }
        }
        ak_edit_exchange(&mut app.doc.live,&mut app.play.original);
        let ok: Bool = ak_edit_apply(&mut app.doc,move next,false,false);
        ak_edit_exchange(&mut app.doc.live,&mut app.play.original);
        if !ok { return false; }
        if old.view.tool == 18 { ak_edit_position(&mut app.doc.live.scene.world.entities[slot],position); }
        else { ak_ecs_set_transform(&mut app.doc.live.scene.world.entities[slot],pose); }
        app.doc.live.revision = app.play.original.revision;
        if ak_tree_sync(&mut app.doc.live.scene.world) < 0 { app.play.paused = true; return false; }
        ak_physics_sync_transforms(&mut app.doc.live.scene.physics,&app.doc.live.scene.world);
        app.notice = ak_text_copy(utf8_bytes("Transform kept after Stop    Ctrl+S to save scene"));
        return true;
    }

    fn ak_editor_finish_drag(app: &mut AkEditor) -> Bool {
        if !app.play.active { return ak_drag_finish(&mut app.doc,&mut app.drag,true); }
        let old: AkDrag = app.drag;
        app.drag = zero<AkDrag>();
        if !old.changed || ak_ecs_row(&app.doc.live.scene.world,old.id) == 0 { return false; }
        let slot: USize = cast<USize>(old.id.index)-1;
        let pose: AkEulerTransform = app.doc.live.scene.world.entities[slot].transform.value;
        let point: AkWorldPosition = ak_ecs_position(&app.doc.live.scene.world.entities[slot]);
        ak_drag_restore(&mut app.doc.live.scene.world.entities[slot],old);
        if !ak_editor_live_ready(&*app,old.id) { return false; }
        return ak_editor_live_commit(app,old,point,pose);
    }

    fn ak_editor_live_field(app: &mut AkEditor) -> Bool {
        let id: AkEntityId = app.doc.live.selected;
        if !ak_editor_live_ready(&*app,id) { return false; }
        let slot: USize = cast<USize>(id.index)-1;
        let mut old: AkDrag = zero<AkDrag>();
        old.id = id;
        old.view.tool = 18+cast<U32>((app.field_-2)/3);
        old.transform = app.doc.live.scene.world.entities[slot].transform;
        let mut item: AkEntity = ak_edit_entity_copy(&app.doc.live.scene.world.entities[slot]);
        let text: Slice<U8> = slice(&app.text,0,len(&app.text));
        let before: Buffer<U8> = ak_property_text(&item,app.field_,false);
        if ak_edit_equal(&before,text) { return true; }
        if !ak_property_write(&mut item,app.field_,text) { return false; }
        return ak_editor_live_commit(app,old,ak_ecs_position(&item),item.transform.value);
    }

    fn ak_editor_commit_value(app: &mut AkEditor) -> Bool {
        if app.field_ == 0 { return true; }
        if app.field_ == 36 { app.field_ = 0; return true; }
        ak_editor_reset_message(app);
        if app.field_ >= 710 && app.field_ < 766 {
            let i: USize = app.field_-710;
            let value: Slice<U8> = slice(&app.text,0,len(&app.text));
            let limit: U64 = cast<U64>(ak_graphics_range(i).high);
            let mut n: U64 = ak_settings_unsigned(value,limit,limit+1);
            if i == 7 || i == 54 {
                n = 65537;
                let px: F64 = ak_settings_real(value,-1.0);
                if ak_settings_folded(value,utf8_bytes("auto")) { n = 801; }
                else if px >= 0.0 && px <= 8.0 { n = cast<U64>(floor(px*100.0+0.5)); }
            }
            if !ak_graphics_assign(&mut app.graphics.draft[app.graphics.scope],i,n) {
                return ak_edit_fail(&mut app.doc,"Value outside the supported range",utf8_bytes(ak_graphics_key(i)),0);
            }
        }
        else if ak_sky_number(app.field_) {
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_weather_edit(&mut app.doc,13+(app.field_-940),number) { return false; }
        }
        else if app.field_ >= 830 && app.field_ < 850 {
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_post_edit(&mut app.doc,app.field_-768,number) { return false; }
        }
        else if app.field_ == 700 { app.desk.filter = move app.text; app.desk.line = 0; }
        else if app.field_ == 701 { app.desk.properties = move app.text; app.inspector = 0; }
        else if app.field_ >= 600 {
            if !ak_fx_set(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) {
                return ak_edit_fail(&mut app.doc,"Invalid effect value",slice(&app.text,0,len(&app.text)),0);
            }
        } else if app.field_ >= 550 && app.field_ <= 559 {
            if app.play.active { return false; }
            let mut p: AkSimPolicy = ak_sim_policy(app.doc.live.scene.world.sim_policy);
            if !ak_ai_sim_value(&mut p,app.field_,slice(&app.text,0,len(&app.text))) {
                return ak_edit_fail(&mut app.doc,"Invalid simulation setting",slice(&app.text,0,len(&app.text)),0);
            }
            if !ak_ai_sim_apply(&mut app.doc,&mut app.ai,p) { return false; }
        } else if app.field_ >= 500 {
            if !ak_ai_set_field(&mut app.doc,&app.ai,app.field_,slice(&app.text,0,len(&app.text))) {
                return ak_edit_fail(&mut app.doc,"Invalid navigation or tree value",slice(&app.text,0,len(&app.text)),0);
            }
        } else if app.field_ >= 400 {
            if !ak_media_set(&mut app.doc,&mut app.media,app.field_,slice(&app.text,0,len(&app.text))) {
                if len(&app.doc.error) == 0 { return ak_edit_fail(&mut app.doc,"Invalid media value",slice(&app.text,0,len(&app.text)),0); }
                return false;
            }
        } else if app.field_ >= 300 {
            if !ak_widget_set(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) { return false; }
        } else if app.field_ >= 270 && app.field_ <= 281 {
            let value: Buffer<U8> = ak_edit_copy(&app.text);
            let field_: USize = app.field_;
            if !ak_editor_input_action(app,field_,slice(&value,0,len(&value))) { return false; }
        } else if app.field_ == 34 {
            app.filter = move app.text;
            app.hierarchy = 0;
        } else if app.field_ == 67 || app.field_ == 68 {
            let path: Buffer<U8> = ak_edit_copy(&app.text);
            let name: Slice<U8> = slice(&path,0,len(&path));
            if app.field_ == 67 {
                if !ak_editor_build_game(app,name) { return false; }
            } else if !ak_editor_switch_scene(app,38,name) { return false; }
        } else if app.field_ == 35 {
            let path: Buffer<U8> = ak_edit_copy(&app.text);
            if !ak_edit_string(slice(&path,0,len(&path))) {
                return ak_edit_fail(&mut app.doc,"Invalid scene path",utf8_bytes(""),0);
            }
            if !ak_editor_save(app,slice(&path,0,len(&path))) { return false; }
        } else if app.field_ >= 266 && app.field_ <= 268 {
            let id: AkEntityId = ak_editor_pool_target(&*app);
            if app.play.active || !ak_pool_allowed(&app.doc.live.scene,id) { return false; }
            let mut p: AkPoolProfile = ak_editor_pool_profile(&*app,id);
            let value: F64 = parse_decimal_f64(slice(&app.text,0,len(&app.text)));
            if !is_finite(value) || value < 0.0 || value > 86400.0 { return false; }
            if app.field_ == 266 {
                if value < 1.0 || value > 1024.0 { return ak_edit_fail(&mut app.doc,"Capacity must be 1 to 1024",utf8_bytes(""),0); }
                p.capacity = cast<U32>(value);
                if p.initial > p.capacity { p.initial = p.capacity; }
            } else if app.field_ == 267 {
                if value > cast<F64>(p.capacity) { return ak_edit_fail(&mut app.doc,"Initial count exceeds capacity",utf8_bytes(""),0); }
                p.initial = cast<U32>(value);
            } else { p.lifetime = cast<F32>(value); }
            app.pools.target = id; app.pools.revision = app.doc.live.revision; app.pools.draft = p;
        } else if app.field_ == 264 || app.field_ == 265 {
            let v: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !is_finite(v) || v < 0.001 || v > 1000000.0 {
                return ak_edit_fail(&mut app.doc,"Enter 0.001 to 1000000 metres",utf8_bytes(""),0);
            }
            if app.field_ == 264 { app.query.range = v; } else { app.query.radius = v; }
            app.query.page = 0;
            app.query.revision = wrapping_add(app.query.revision,U64(1));
        } else if app.field_ >= 231 && app.field_ < 264 {
            if !ak_component_change(&mut app.doc,&mut app.play,app.field_,slice(&app.text,0,len(&app.text))) { return false; }
        } else if app.field_ == 230 {
            if !ak_lut_edit(&mut app.doc,slice(&app.text,0,len(&app.text)),false) { return false; }
        } else if app.field_ >= 168 && app.field_ < 230 {
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_post_edit(&mut app.doc,app.field_-168,number) { return false; }
        } else if app.field_ >= 157 && app.field_ <= 167 {
            let key: USize = app.field_-157;
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !ak_weather_edit(&mut app.doc,key,number) { return false; }
        } else if app.field_ >= 154 && app.field_ <= 156 {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            let id: USize = app.graph.selected;
            if id == 0 || id >= len(&app.doc.live.scene.world.entities[slot].shader) { return false; }
            let mut v: AkVec3 = app.doc.live.scene.world.entities[slot].shader[id].value;
            let number: F32 = parse_decimal_f32(slice(&app.text,0,len(&app.text)));
            if !is_finite(number) { return false; }
            ak_edit_set_axis(&mut v,app.field_-154,number);
            if !ak_graph_change(&mut app.doc,3,id,0,0,v,0,0) { return false; }
        } else if (app.field_ >= 37 && app.field_ <= 48) || (app.field_ >= 132 && app.field_ <= 146) {
            if !ak_body_edit(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) { return false; }
        } else if app.play.active && app.field_ >= 2 && app.field_ <= 10 {
            if !ak_editor_live_field(app) { return false; }
        } else if !ak_edit_property(&mut app.doc,app.field_,slice(&app.text,0,len(&app.text))) {
            if len(&app.doc.error) == 0 { app.doc.error = ak_text_copy(utf8_bytes("Invalid property value")); }
            return false;
        }
        app.field_ = 0;
        return true;
    }

    fn ak_editor_frame_scene(app: &mut AkEditor) -> Unit {
        let camera: AkRasterCamera = ak_raster_camera(&app.doc.live.scene.world,1,1,true);
        app.view.ortho = camera.canvas;
        if camera.canvas {
            app.view.focus = camera.position;
            app.view.distance = camera.tangent_y/0.466307658;
        } else if !ak_view_open_shot(&mut app.view,&app.doc.live.scene.world) {
            // A tiled meadow can span the entire horizon. Open at the
            // authored perspective camera, without changing its transform.
            let mut field: Bool = false;
            for i in 0..len(&app.doc.library.meshes) {
                if app.doc.library.meshes[i].canopy.ground_cover { field = true; break; }
            }
            if field && app.view.aspect > 0.0 {
                let world: &AkWorld = &app.doc.live.scene.world;
                let mut ground: AkEntityId = zero<AkEntityId>();
                let mut primary: Bool = false;
                for row in 0..len(&world.order) {
                    let e: &AkEntity = &world.entities[cast<USize>(world.order[row])-1];
                    if (e.components & 5) == 5 && e.camera.primary { primary = true; }
                    if ground.index == 0 && e.terrain.cells != 0 { ground = ak_ecs_id_at(world,row); }
                }
                if ground.index != 0 { app.doc.live.selected = ground; }
                if primary {
                    let mut shot: AkRasterCamera = camera;
                    shot.tangent_x = shot.tangent_y*app.view.aspect;
                    let aspect: F32 = app.view.aspect;
                    if ak_view_match(&mut app.view,shot,24.0,aspect) { return; }
                }
            }
            ak_view_frame(&mut app.view,&app.doc,false);
        }
    }

    fn ak_editor_build_game(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop or apply Play before export",path,0); }
        if !ak_edit_string(path) || !ak_asset_has_extension(path,utf8_bytes(".akpak")) {
            return ak_edit_fail(&mut app.doc,"Expected an .akpak output path",path,0);
        }
        if !ak_component_export(&mut app.doc,slice(&app.play.scripts,0,len(&app.play.scripts)),path) { return false; }
        ak_cards_build(app,path);
        app.notice = ak_text_copy(utf8_bytes("Game built   /   "));
        ak_text_append(&mut app.notice,path);
        return true;
    }

    fn ak_editor_switch_scene(app: &mut AkEditor, id: U32, path: Slice<U8>) -> Bool {
        if app.stage.active { return ak_edit_fail(&mut app.doc,"Return to Scene from the prefab first",utf8_bytes(""),0); }
        let mut doc: AkDocument = zero<AkDocument>();
        doc.root = ak_edit_copy(&app.doc.root);
        doc.settings = ak_edit_copy(&app.doc.settings);
        if id == 38 {
            if !ak_edit_string(path) { return ak_edit_fail(&mut app.doc,"Invalid scene path",path,0); }
            let mut level: USize = 0;
            let found: AkProject = ak_project_for_scene(path,&mut level);
            if found.valid {
                if !app.project.valid || !ak_edit_equal(&app.project.root,slice(&found.root,0,len(&found.root))) ||
                    app.project.digest != found.digest {
                    if app.play.active { return false; }
                    return ak_editor_enter_project(app,move found,level,path);
                }
                if !ak_project_document(&mut doc,&app.project,level) { app.doc.error = move doc.error; return false; }
                app.project_row = level;
            } else {
                doc.path = ak_text_copy(path);
                if !ak_edit_reload(&mut doc) { app.doc.error = move doc.error; return false; }
            }
        } else {
            doc.path = ak_text_copy(utf8_bytes("Untitled.akscene"));
            if !ak_edit_new(&mut doc,id == 36) { app.doc.error = move doc.error; return false; }
        }
        let interval: U64 = app.recovery.interval;
        let aspect: F32 = app.view.aspect;
        app.doc = move doc; app.terrain = zero<AkLandStudio>(); app.land = zero<AkLandTools>();
        app.ui = zero<AkUiDesign>();
        app.fx = zero<AkFxEditor>(); app.ai = zero<AkAiEditor>(); app.ai.zoom = 1.0; app.ai.choice = 9;
        resize(&mut app.folded,0); app.drop = zero<AkDrop>();
        app.view = ak_view_default();
        app.view.aspect = aspect;
        app.files = false;
        app.hierarchy = 0;
        app.inspector = 0;
        app.reveal = true;
        resize(&mut app.filter,0);
        app.selection = zero<AkSelection>(); app.desk.trail = zero<AkSelectionTrail>(); app.desk.game = false;
        app.desk.revision = 0; resize(&mut app.desk.properties,0);
        if id != 37 { ak_editor_frame_scene(app); }
        ak_editor_watch(app,interval);
        return true;
    }

    fn ak_editor_layout(app: &mut AkEditor, save: Bool) -> Bool {
        let mut options: U16 = cast<U16>(app.desk.gizmo_flags);
        if app.desk.no_gizmos { options = options | U16(2048); }
        if app.colliders { options = options | U16(4096); }
        if !ak_dock_transfer(&mut app.desk.dock,&app.project,&app.doc,save,&mut options) { return false; }
        if !save {
            app.desk.gizmo_flags = cast<U32>(options) & U32(2047);
            app.desk.no_gizmos = (options & U16(2048)) != 0;
            app.colliders = (options & U16(4096)) != 0;
        }
        return true;
    }

    fn ak_editor_load_project(app: &mut AkEditor, path: Slice<U8>, scene: Slice<U8>, create: U32) -> Bool {
        if app.stage.active { return ak_edit_fail(&mut app.doc,"Return to Scene from the prefab first",utf8_bytes(""),0); }
        if app.play.active || (ak_edit_dirty(&app.doc) && (app.doc.next > 1 || app.doc.saved != 0)) {
            return ak_edit_fail(&mut app.doc,"Save your scene before switching projects",path,0);
        }
        if create != 0 && !ak_project_create(path,create == 2) { return ak_edit_fail(&mut app.doc,"Cannot create project without overwriting",path,0); }
        let project: AkProject = ak_project_load(path);
        if !project.valid { return ak_edit_fail(&mut app.doc,"Invalid project manifest or settings",path,0); }
        let mut at: USize = project.start;
        if len(scene) != 0 { at = ak_project_index(&project,scene); }
        return ak_editor_enter_project(app,move project,at,scene);
    }

    fn ak_editor_enter_project(app: &mut AkEditor, project: AkProject, at: USize, scene: Slice<U8>) -> Bool {
        let mut doc: AkDocument = zero<AkDocument>();
        if !ak_project_document(&mut doc,&project,at) {
            if len(&doc.error) != 0 { app.doc.error = move doc.error; return false; }
            return ak_edit_fail(&mut app.doc,"Unknown project scene",scene,0);
        }
        let aspect: F32 = app.view.aspect;
        let interval: U64 = app.recovery.interval;
        let mut scripts: Buffer<U8> = buffer<U8>(0);
        if app.doc.next == 0 || (app.project.valid && ak_edit_equal(&app.project.root,slice(&project.root,0,len(&project.root)))) {
            scripts = ak_edit_copy(&app.play.scripts);
        }
        let bindings: Buffer<AkInputBinding> = ak_input_defaults();
        let mut next: AkEditor = zero<AkEditor>();
        next.native_window = app.native_window;
        next.flight_step = app.flight_step;
        next.workers = app.workers; next.gpu = app.gpu;
        next.perf = move app.perf; app.perf = zero<AkProfile>(); next.capture = app.capture;
        next.project = move project; next.doc = move doc;
        next.play.scripts = move scripts; next.bindings = move bindings;
        next.view = ak_view_default(); next.view.aspect = aspect;
        next.project_row = at;
        ak_editor_frame_scene(&mut next);
        ak_editor_watch(&mut next,interval);
        ak_editor_layout(&mut next,false);
        *app = move next;
        return true;
    }

    fn ak_editor_publish(app: &mut AkEditor, options: &AkPublishOptions, path: Slice<U8>) -> Bool {
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop play before publishing",path,0); }
        return ak_project_publish(&mut app.doc,&app.project,slice(&app.play.scripts,0,len(&app.play.scripts)),options,path,&mut app.notice);
    }

    fn ak_editor_project_action(app: &mut AkEditor, key: Slice<U8>, arg: Slice<U8>) -> Bool {
        if app.play.active { return false; }
        if ak_text_equal(key,utf8_bytes("open")) || ak_text_equal(key,utf8_bytes("create")) {
            let mut create: U32 = 0;
            if ak_text_equal(key,utf8_bytes("create")) { create = 3; }
            return len(arg) != 0 && ak_editor_load_project(app,arg,utf8_bytes(""),create);
        }
        if !app.project.valid { return ak_edit_fail(&mut app.doc,"Open a project first",arg,0); }
        if ak_text_equal(key,utf8_bytes("scene")) {
            if ak_edit_dirty(&app.doc) { return ak_edit_fail(&mut app.doc,"Save changes before switching scenes",arg,0); }
            let at: USize = ak_project_index(&app.project,arg);
            if at >= len(&app.project.levels) { return ak_edit_fail(&mut app.doc,"Unknown project scene",arg,0); }
            let file: Buffer<U8> = ak_project_level(&app.project,at);
            if !ak_editor_switch_scene(app,38,slice(&file,0,len(&file))) { return false; }
            app.project_row = at;
        } else if ak_text_equal(key,utf8_bytes("publish")) || ak_text_equal(key,utf8_bytes("windows")) {
            let mut options: AkPublishOptions = zero<AkPublishOptions>();
            options.windows = os_path_separator(U8(92)) || ak_text_equal(key,utf8_bytes("windows"));
            return ak_editor_publish(app,&options,arg);
        } else if ak_text_equal(key,utf8_bytes("build")) {
            if !ak_project_build(&mut app.doc,&app.project,slice(&app.play.scripts,0,len(&app.play.scripts)),arg) { return false; }
            ak_cards_build(app,arg);
            app.notice = ak_text_copy(utf8_bytes("Project built   /   "));
            if len(arg) == 0 { ak_text_append(&mut app.notice,utf8_bytes("Build/game.akpak")); }
            else { ak_text_append(&mut app.notice,arg); }
        } else if ak_text_equal(key,utf8_bytes("save")) {
            let path: Buffer<U8> = ak_edit_copy(&app.doc.path);
            return len(arg) == 0 && ak_editor_save(app,slice(&path,0,len(&path)));
        } else {
            if !ak_project_change(&mut app.project,&mut app.doc,key,arg) { return false; }
            let at: USize = ak_project_index(&app.project,arg);
            if at < len(&app.project.levels) { app.project_row = at; }
            if app.project_row >= len(&app.project.levels) { app.project_row = app.project.start; }
            app.notice = ak_text_copy(utf8_bytes("Project updated"));
        }
        return true;
    }

    fn ak_editor_execute(app: &mut AkEditor, id: U32, argument: Slice<U8>) -> Bool {
        if !ak_command_enabled(&app.doc,id) { return false; }
        if id == 0 {
            if ak_edit_dirty(&app.doc) && app.doc.live.revision == app.recovery.revision {
                ak_recovery_ack(&mut app.recovery,&app.doc);
            }
            app.quit = true;
            return true;
        }
        if id == 35 {
            if len(argument) == 0 { return ak_editor_begin_text(app,67); }
            return ak_editor_build_game(app,argument);
        }
        if id == 38 && len(argument) == 0 { return ak_editor_begin_text(app,68); }
        if id >= 36 && id <= 38 { return ak_editor_switch_scene(app,id,argument); }
        if id == 39 || id == 40 {
            let mut created: Bool = false;
            if len(argument) == 0 { created = ak_edit_create(&mut app.doc,id-32,app.view.focus,utf8_bytes("builtin:default")); }
            else { created = ak_edit_create(&mut app.doc,id-32,app.view.focus,argument); }
            if created { app.view.ortho = id == 39; }
            return created;
        }
        if id == 33 || id == 34 {
            let mut created: Bool = false;
            if id == 33 && len(argument) == 0 {
                created = ak_edit_create(&mut app.doc,5,app.view.focus,utf8_bytes("builtin:default"));
            } else { created = ak_edit_create(&mut app.doc,id-28,app.view.focus,argument); }
            if created { app.view.ortho = true; }
            return created;
        }
        if id == 32 { app.colliders = !app.colliders; return true; }
        if id == 29 {
            if len(argument) == 0 { return ak_editor_begin_text(app,35); }
            return ak_editor_save(app,argument);
        }
        if id == 30 {
            if !ak_recovery_write(&mut app.recovery,&mut app.doc) { return false; }
            app.notice = ak_text_copy(utf8_bytes("Recovery snapshot saved"));
            return true;
        }
        if id == 31 {
            let mut offset: U32 = 0;
            if len(argument) != 0 {
                let n: AkTextNumber = ak_text_number(argument,10);
                if !n.valid || n.value > 7 { return false; }
                offset = cast<U32>(n.value);
            }
            if !ak_recovery_restore(&mut app.recovery,&mut app.doc,offset) { return false; }
            app.inspector = 0;
            app.reveal = true;
            ak_view_frame(&mut app.view,&app.doc,false);
            app.notice = ak_text_copy(utf8_bytes("Recovered. Ctrl+S to save or Ctrl+Z to return"));
            return true;
        }
        if id <= 4 {
            if id == 2 && len(argument) == 0 { return ak_edit_create(&mut app.doc,id,app.view.focus,utf8_bytes("builtin:cube")); }
            return ak_edit_create(&mut app.doc,id,app.view.focus,argument);
        }
        if id == 5 { return ak_selection_action(&mut app.doc,&mut app.selection,&mut app.clipboard,id); }
        if id == 6 {
            if app.doc.saved == 0 && app.doc.source_hash == 0 { return ak_editor_begin_text(app,35); }
            let path: Buffer<U8> = ak_edit_copy(&app.doc.path);
            return ak_editor_save(app,slice(&path,0,len(&path)));
        }
        if id == 7 {
            if !ak_edit_reload(&mut app.doc) { return false; }
            app.selection = zero<AkSelection>(); app.desk.trail = zero<AkSelectionTrail>();
            app.ai.baked = false; app.ai.link = 0; app.ai.palette = false;
            app.ui.hud.invalid = true;
            ak_editor_frame_scene(app);
            app.notice = ak_text_copy(utf8_bytes("Scene reloaded"));
            let interval: U64 = app.recovery.interval;
            ak_editor_watch(app,interval);
            return true;
        }
        if id == 8 { return ak_editor_scan(app); }
        if id == 9 || id == 10 { return ak_edit_history(&mut app.doc,id == 10); }
        if id == 11 {
            if len(&app.selection.marks) == 0 || app.selection.revision != app.doc.live.revision { return ak_family_duplicate(&mut app.doc); }
            return ak_selection_action(&mut app.doc,&mut app.selection,&mut app.clipboard,id);
        }
        if id == 12 || id == 25 { return ak_view_frame(&mut app.view,&app.doc,id == 12); }
        if id == 13 {
            let aspect: F32 = app.view.aspect;
            app.view = ak_view_default();
            app.view.aspect = aspect;
        } else if id == 14 { app.view.snap = !app.view.snap; }
        else if id == 15 || id == 16 {
            let count: USize = len(&app.doc.live.scene.world.order);
            let row: USize = cast<USize>(ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected));
            let mut next: USize = row%count;
            if id == 15 {
                next = count-1;
                if row > 1 { next = row-2; }
            }
            for j in 0..count {
                let key: U32 = app.doc.live.scene.world.order[next];
                if app.doc.live.scene.world.entities[cast<USize>(key)-1].family.detail == 0 { break; }
                if id == 15 { next = (next+count-1)%count; } else { next = (next+1)%count; }
            }
            let target: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,next);
            ak_editor_select(app,target);
        } else if id == 17 {
            if len(argument) != 0 { return ak_edit_property(&mut app.doc,1,argument); }
            app.inspector = 0;
            return ak_editor_begin_text(app,1);
        } else if id <= 20 { app.view.tool = id; }
        else if id <= 22 { app.view.local = id == 22; }
        else if id <= 24 { app.view.ortho = id == 23; }
        else {
            app.view.ortho = false;
            app.view.pitch = 0.0;
            app.view.yaw = 0.0;
            if id == 26 { app.view.pitch = 90.0; }
            if id == 28 { app.view.yaw = -90.0; }
        }
        return true;
    }

    fn ak_editor_gpu_capture(app: &mut AkEditor, count: USize) -> Bool {
        if count == 0 || count > 240 { return false; }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        if !ak_frame_resize(&mut frame,1280,720) { return false; }
        let camera: AkRasterCamera = ak_shot_camera(&app.doc.live.scene.world,1280,720,app.play.camera.reversed_z,app.doc.library.canvas_time);
        let mut layer: AkHud = zero<AkHud>();
        if len(&app.doc.live.scene.world.widgets) != 0 {
            if !ak_ui_layout(&mut layer,&app.doc.live.scene.world,1280,720,app.doc.live.revision,true) { return false; }
            if app.play.flow.activated == 0 { ak_ui_paint(&mut layer,&app.doc.live.scene.world,&app.doc.library); }
            else { ak_ui_paint(&mut layer,&app.doc.live.scene.world,&app.play.images.library); }
        }
        let budget: U64 = app.perf.budget;
        let frozen: Bool = app.perf.frozen;
        ak_prof_open(&mut app.perf,budget);
        frame.perf.serial = ak_prof_serial(&app.perf);
        ak_jobs_prepare(&mut app.doc.library.workers,app.workers,ak_cut_work(app.play.game.arsenal.cutting,len(&app.doc.live.scene.world.order)));
        let g: AkGraphics = ak_graphics_preview(&app.graphics,app.play.active || app.desk.game);
        app.doc.library.policy = ak_graphics_policy(&g,app.gpu);
        let post: AkPost = app.doc.live.scene.world.post;
        let weather: AkWeather = app.doc.live.scene.world.weather;
        app.doc.live.scene.world.post = ak_graphics_post(&g,post);
        app.doc.live.scene.world.weather = ak_graphics_weather(&g,weather);
        let result: AkVkStatus = ak_vk_render_series(&mut frame,&app.doc.live.scene.world,camera,&app.doc.library,true,&layer.layer,&mut app.perf,count);
        app.doc.live.scene.world.post = post;
        app.doc.live.scene.world.weather = weather;
        app.play.previous = os_monotonic_ns();
        if result.result != 0 {
            app.perf.frozen = frozen;
            return ak_edit_fail(&mut app.doc,"GPU profile",utf8_bytes(result.operation),result.result);
        }
        ak_prof_draw(&mut app.perf,&frame.perf); ak_prof_commit(&mut app.perf,1);
        app.perf.tab = 1; app.perf.visible = true; app.perf.frozen = true; app.perf.selected = 0;
        return true;
    }

    fn ak_editor_perf(app: &mut AkEditor, name: Slice<U8>, arg: Slice<U8>) -> Bool {
        if ak_text_equal(name,utf8_bytes("save")) {
            return len(arg) != 0 && app.perf.total != 0 && ak_prof_save(&app.perf,arg);
        }
        if ak_text_equal(name,utf8_bytes("vulkan")) {
            let count: AkTextNumber = ak_text_number(arg,10);
            return count.valid && count.value <= 240 && ak_editor_gpu_capture(app,cast<USize>(count.value));
        }
        if ak_text_equal(name,utf8_bytes("budget")) {
            let us: AkTextNumber = ak_text_number(arg,10);
            if !us.valid || us.value == 0 || us.value > 1000000 { return false; }
            app.perf.budget = us.value*1000; return true;
        }
        if len(arg) != 0 { return false; }
        if ak_text_equal(name,utf8_bytes("start")) || ak_text_equal(name,utf8_bytes("resume")) {
            let budget: U64 = app.perf.budget; ak_prof_open(&mut app.perf,budget);
            app.perf.selected = 0; app.capture = true;
        } else if ak_text_equal(name,utf8_bytes("freeze")) {
            if !app.perf.active { return false; }
            app.perf.frozen = true; app.perf.selected = 0;
        } else if ak_text_equal(name,utf8_bytes("clear")) {
            let budget: U64 = app.perf.budget; let visible: Bool = app.perf.visible;
            app.perf = zero<AkProfile>(); ak_prof_open(&mut app.perf,budget); app.perf.visible = visible;
        } else if ak_text_equal(name,utf8_bytes("cpu")) || ak_text_equal(name,utf8_bytes("gpu")) || ak_text_equal(name,utf8_bytes("memory")) {
            if !app.perf.visible { ak_prof_key(&mut app.perf,0x1ffc9,app.capture); }
            app.perf.tab = 0;
            if ak_text_equal(name,utf8_bytes("gpu")) { app.perf.tab = 1; }
            if ak_text_equal(name,utf8_bytes("memory")) { app.perf.tab = 2; }
        } else { return false; }
        return true;
    }

    fn ak_desk_enabled(app: &AkEditor, id: U32) -> Bool {
        if id == 41 || id == 45 || id == 80 || id == 81 || id == 61 || (id >= 54 && id <= 56) { return true; }
        if app.play.active {
            if id == 0 || id == 6 || id == 29 || id == 32 || (id >= 42 && id <= 47) || (id >= 49 && id <= 53) ||
                id == 57 || id == 58 || id == 86 || id == 87 { return true; }
            return ((id >= 12 && id <= 16) || (id >= 18 && id <= 28)) && ak_command_enabled(&app.doc,id);
        }
        if id <= 41 { return ak_command_enabled(&app.doc,id) && (id != 31 || app.recovery.index.count != 0); }
        if id == 91 { return len(&app.doc.live.scene.world.order) != 0; }
        if id == 92 || id == 94 { return ak_command_enabled(&app.doc,5); }
        if id == 93 { return len(&app.clipboard.scene.world.order) != 0; }
        if id == 78 { return app.media.panel == 0 && !app.ui.open; }
        if id == 66 || id == 67 { return ak_trail_target(&app.desk.trail,&app.doc.live.scene.world,id == 67) != 32; }
        if id == 64 || id == 65 || (id >= 68 && id <= 76) {
            if !ak_command_enabled(&app.doc,17) { return false; }
            let at: USize = cast<USize>(app.doc.live.selected.index)-1;
            let e: &AkEntity = &app.doc.live.scene.world.entities[at];
            if id == 64 { return true; }
            if id == 65 { return e.family.parent.index != 0; }
            if (e.components & 1) == 0 || e.widget.kind != 0 { return false; }
            if id == 70 { return app.desk.paste; }
            if id == 71 { return (e.components & 4) == 0; }
            if id == 72 { return (e.components & 8) == 0; }
            if id == 73 { return (e.components & 16) == 0; }
            if id == 74 || id == 76 {
                return (id == 74 || (e.components & 64) == 0) &&
                    ak_physics_body_slot(&app.doc.live.scene.physics,app.doc.live.selected) >= len(&app.doc.live.scene.physics.bodies);
            }
            if id == 75 { return e.script.kind == 0; }
        }
        return id < 95;
    }

    fn ak_desk_action(app: &mut AkEditor, id: U32) -> Bool {
        if id >= 91 && id <= 94 {
            if !ak_selection_action(&mut app.doc,&mut app.selection,&mut app.clipboard,id) {
                if len(&app.doc.error) == 0 { app.doc.error = ak_text_copy(utf8_bytes("Could not transfer selection. Check component links and assets.")); }
                return false;
            }
            if id == 92 { app.notice = ak_text_copy(utf8_bytes("Selection copied")); }
            else { app.reveal = true; app.inspector = 0; }
            return true;
        }
        if id == 42 { app.desk.hand = true; app.desk.game = false; }
        else if id == 43 { app.desk.no_grid = !app.desk.no_grid; }
        else if id == 44 { app.desk.no_gizmos = !app.desk.no_gizmos; }
        else if id == 45 { app.desk.dock.maximized = !app.desk.dock.maximized; }
        else if id >= 46 && id <= 53 {
            app.tex.open = false;
            let mut mode: U32 = 0;
            if id >= 49 && app.media.panel != id-48 { mode = id-48; }
            let ui: Bool = id == 48;
            app.project_panel = false; app.desk.menu = 0;
            app.scroll = zero<AkScrollDrag>(); app.drop.active = false; app.drop.kind = 0;
            if !app.play.active && app.media.panel == mode && app.ui.open == ui && app.desk.game == (id == 47) && id <= 48 {
                return true;
            }
            if app.play.active {
                ak_control_reset(&mut app.play.controls,&mut app.input);
                app.ui.hud.capture = 0; app.ui.hud.held = 0;
            }
            ak_editor_media_panel(app,mode);
            app.desk.game = id == 47; app.ui.open = ui;
            if ui {
                app.play.panel = false; app.sky_panel = false; app.material_panel = false;
                app.graph.open = false; app.land.open = false; app.terrain.focused = false;
                app.ui.drag = zero<AkUiDrag>(); app.ui.hud.capture = 0; app.ui.hud.held = 0;
            }
        } else if (id >= 54 && id <= 56) || id == 77 {
            app.desk.dock.maximized = false; app.desk.dock.hidden = false;
            if id == 77 { app.desk.dock.tab = 0; return ak_editor_begin_text(app,700); }
            app.desk.dock.tab = id-54;
        } else if id == 57 || id == 58 || id == 78 || id == 79 {
            app.desk.dock.maximized = false;
            if id == 57 || id == 79 {
                if app.files { resize(&mut app.filter,0); app.hierarchy = 0; }
                app.files = false; app.reveal = true;
                if id == 79 { return ak_editor_begin_text(app,34); }
            } else {
                app.inspector = 0;
                if id == 78 { return ak_editor_begin_text(app,701); }
            }
        } else if id == 59 { app.desk.dock = zero<AkDock>(); }
        else if id == 60 { app.desk.dock = AkDock(192,278,154,0,true,true,false); }
        else if id == 61 { app.desk.dock.hidden = !app.desk.dock.hidden; app.desk.dock.maximized = false; }
        else if id == 62 {
            app.project_panel = true;
            app.project_row = ak_project_current(&app.project,&app.doc);
            if app.project_row >= len(&app.project.levels) { app.project_row = app.project.start; }
        } else if id == 63 { return ak_editor_import_dialog(app); }
        else if id == 64 { return ak_editor_begin_text(app,277); }
        else if id == 65 { let child: AkEntityId = app.doc.live.selected; return ak_family_parent(&mut app.doc,child,zero<AkEntityId>()); }
        else if id == 66 || id == 67 {
            let i: USize = ak_trail_target(&app.desk.trail,&app.doc.live.scene.world,id == 67);
            if i == 32 { return false; }
            app.desk.trail.at = i;
            let selected: AkEntityId = app.desk.trail.items[i];
            ak_editor_select(app,selected);
        } else if id >= 68 && id <= 70 {
            if id == 69 { app.notice = ak_text_copy(utf8_bytes("Transform copied")); }
            return ak_desk_transform(&mut app.doc,&mut app.desk,id);
        } else if id >= 71 && id <= 76 {
            app.inspector = 0; app.desk.groups = 0; resize(&mut app.desk.properties,0);
            return ak_desk_component(&mut app.doc,id);
        } else if id == 80 {
            if app.play.active { return ak_editor_play_control(app,2); }
            return ak_editor_play_control(app,0);
        } else if id == 81 { return ak_editor_play_control(app,1); }
        else if id == 82 || id == 83 {
            if !ak_editor_layout(app,id == 82) {
                return ak_edit_fail(&mut app.doc,"Layout missing, invalid or not writable",utf8_bytes(""),0);
            }
            if id == 82 { app.notice = ak_text_copy(utf8_bytes("Layout saved")); }
            else { app.notice = ak_text_copy(utf8_bytes("Layout restored")); }
        } else if id == 84 || id == 85 {
            resize(&mut app.folded,0);
            if id == 85 {
                let w: &AkWorld = &app.doc.live.scene.world;
                resize(&mut app.folded,len(&w.entities)+1);
                for i in 0..len(&w.order) {
                    let k: USize = cast<USize>(w.order[i]);
                    if w.entities[k-1].family.children != 0 { app.folded[k] = ak_ecs_id_at(w,i); }
                }
                app.hierarchy = 0; app.reveal = false;
            }
        } else if id == 86 { app.view.local = !app.view.local; }
        else if id == 87 { app.desk.game = false; app.view.ortho = !app.view.ortho; }
        else if id == 88 { ak_palette_open(app); }
        else if id == 89 { app.desk.dock.list = !app.desk.dock.list; app.desk.line = 0; }
        else if id == 90 {
            app.project_panel = false;
            ak_graphics_open(&mut app.graphics,app.desk.game);
        }
        else { return false; }
        return true;
    }

    fn ak_editor_pick_file(app: &mut AkEditor, save: Bool, graph: Bool) -> Buffer<U8> {
        let mut path: Buffer<U8> = ak_edit_copy(&app.doc.path);
        if graph {
            let at: USize = ak_settings_parent(slice(&path,0,len(&path)));
            resize(&mut path,at); ak_text_append(&mut path,utf8_bytes("Terrain.akgraph"));
        }
        let choice: AkFileChoice = ak_file_choose(app.native_window,slice(&path,0,len(&path)),save,graph);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.previous = os_monotonic_ns();
        if choice.error != 0 { ak_edit_fail(&mut app.doc,"File dialog failed",utf8_bytes(""),cast<I32>(choice.error)); }
        return move choice.path;
    }

    fn ak_editor_file_save(app: &mut AkEditor, save_as: Bool) -> Bool {
        let mut path: Buffer<U8> = ak_edit_copy(&app.doc.path);
        if save_as || (app.doc.saved == 0 && app.doc.source_hash == 0) { path = ak_editor_pick_file(app,true,false); }
        if len(&path) == 0 { return false; }
        return ak_editor_save(app,slice(&path,0,len(&path)));
    }

    fn ak_editor_confirm(app: &mut AkEditor) -> Bool {
        if !ak_edit_dirty(&app.doc) { return true; }
        let choice: I32 = ak_file_confirm(app.native_window,slice(&app.doc.path,0,len(&app.doc.path)));
        ak_control_reset(&mut app.play.controls,&mut app.input);
        if choice == 6 { return ak_editor_file_save(app,false); }
        return choice == 7;
    }

    fn ak_editor_command(app: &mut AkEditor, id: U32, argument: Slice<U8>, interactive: Bool) -> Bool {
        ak_editor_event("Editor command",cast<I32>(id));
        if app.stage.active {
            if id == 6 { return ak_editor_commit_text(app) && ak_stage_save(app); }
            if id == 0 { return ak_stage_exit(app,false); }
            if id == 7 || (id >= 29 && id <= 31) || id == 62 || (id >= 36 && id <= 38) {
                return ak_edit_fail(&mut app.doc,"Return to Scene first",utf8_bytes(""),0);
            }
        }
        if id >= 95 { return false; }
        if id == 0 && app.graphics.open {
            app.graphics.open = false; app.graphics.draft = app.graphics.stored; app.field_ = 0;
            return false;
        }
        if id >= 42 {
            if app.drag.button != 0 || !ak_editor_commit_text(app) || !ak_desk_enabled(&*app,id) { return false; }
            ak_editor_reset_message(app);
            return ak_desk_action(app,id);
        }
        if id == 41 { return ak_prof_key(&mut app.perf,0x1ffc9,app.capture); }
        if id == 32 && app.play.active { app.colliders = !app.colliders; return true; }
        if app.drag.button != 0 || !ak_editor_commit_text(app) { return false; }
        if app.play.active {
            if !ak_desk_enabled(&*app,id) { return false; }
            if id == 0 && !ak_editor_play_control(app,2) { return false; }
        }
        let confirmed: Bool = app.pending == id+1;
        ak_editor_reset_message(app);
        if interactive && app.native_window != 0 {
            if (id == 6 || id == 29) && len(argument) == 0 { return ak_editor_file_save(app,id == 29); }
            if id == 38 && len(argument) == 0 {
                let path: Buffer<U8> = ak_editor_pick_file(app,false,false);
                if len(&path) == 0 || !ak_editor_confirm(app) { return false; }
                return ak_editor_switch_scene(app,38,slice(&path,0,len(&path)));
            }
            if (id == 0 || id == 7 || (id >= 36 && id <= 38)) && !ak_editor_confirm(app) { return false; }
        } else if interactive && !confirmed && ak_edit_dirty(&app.doc) && (id == 0 || id == 7 || (id >= 36 && id <= 38)) {
            app.pending = id+1;
            if id == 0 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Close again to discard  /  Ctrl+S to save")); }
            if id >= 36 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Repeat to switch scene  /  Ctrl+S to save")); }
            if id == 7 { app.notice = ak_text_copy(utf8_bytes("Unsaved changes. Reload again to discard  /  Esc to cancel")); }
            return false;
        }
        if id >= 18 && id <= 20 { app.desk.hand = false; app.desk.game = false; }
        if id == 12 || id == 13 || (id >= 23 && id <= 28) { app.desk.game = false; }
        if id == 17 { resize(&mut app.desk.properties,0); app.desk.dock.maximized = false; }
        if !ak_editor_execute(app,id,argument) {
            if len(&app.doc.error) != 0 { return false; }
            return ak_edit_fail(&mut app.doc,"Unavailable command",utf8_bytes(ak_command_name(id)),0);
        }
        if id == 39 || id == 40 || id == 33 || id == 34 || (id >= 1 && id <= 5) || id == 7 || (id >= 9 && id <= 11) {
            app.inspector = 0;
            app.reveal = true;
        }
        return true;
    }

    fn ak_editor_simulate(app: &mut AkEditor, ticks: U64) -> Bool {
        if ticks == 0 || !ak_editor_play_start(app) { return false; }
        while app.play.ticks < ticks {
            if !ak_editor_play_step(app) || !app.play.active || app.play.flow.mode != 0 { return false; }
        }
        return ak_play_stop(&mut app.play,&mut app.doc,true);
    }

    fn ak_editor_needs_scripts(world: &AkWorld) -> Bool {
        for i in 0..len(&world.order) {
            let item: &AkEntity = &world.entities[cast<USize>(world.order[i])-1];
            if (item.modules & U32(131072)) == 0 && ak_ecs_has_behaviour(item) { return true; }
        }
        return false;
    }

    fn ak_editor_play_start(app: &mut AkEditor) -> Bool {
        if app.stage.active { return ak_edit_fail(&mut app.doc,"Return to Scene from the prefab first",utf8_bytes(""),0); }
        if app.play.active { return true; }
        app.play.flow = zero<AkFlow>(); app.play.flow.rate = 1.0;
        app.desk.menu = 0; app.project_panel = false;
        app.scroll = zero<AkScrollDrag>(); app.ui.drag = zero<AkUiDrag>();
        let slot: USize = ak_project_current(&app.project,&app.doc);
        if app.project.valid && slot < len(&app.project.levels) {
            if !ak_flow_project(&mut app.play.flow,&app.project,slot,false) { return false; }
        } else if len(&app.doc.path) != 0 {
            if !ak_flow_add(&mut app.play.flow,slice(&app.doc.path,0,len(&app.doc.path)),ak_edit_copy(&app.doc.path)) { return false; }
        }
        if app.native_window != 0 && len(&app.play.scripts) == 0 && ak_editor_needs_scripts(&app.doc.live.scene.world) {
            let mut file: Buffer<U8> = ak_edit_copy(&app.doc.path);
            if ak_asset_has_extension(slice(&file,0,len(&file)),utf8_bytes(".akscene")) {
                let stem: USize = len(&file)-8; resize(&mut file,stem);
                ak_text_append(&mut file,utf8_bytes(".akdlm"));
                let candidate: Slice<U8> = slice(&file,0,len(&file));
                if os_file_size(candidate).status == 0 && ak_file_trust_scripts(app.native_window,candidate) {
                    ak_control_reset(&mut app.play.controls,&mut app.input);
                    app.play.scripts = ak_text_copy(candidate);
                    if ak_play_start(&mut app.play,&mut app.doc) { return true; }
                    app.play.scripts = buffer<U8>(0);
                    return false;
                }
            }
            app.play.panel = false;
            ak_editor_script_panel(app,false);
            return ak_edit_fail(&mut app.doc,"Select a trusted .akdlm under Systems / Module before Play",utf8_bytes(""),-25);
        }
        return ak_play_start(&mut app.play,&mut app.doc);
    }

    fn ak_editor_play_pump(app: &mut AkEditor, wait: Bool) -> Bool {
        let entered: U64 = app.play.flow.activated;
        if !ak_play_load(&mut app.play,&mut app.doc,wait) { return false; }
        if entered != app.play.flow.activated {
            app.ui.hud = zero<AkHud>();
            app.hierarchy = 0; app.inspector = 0;
            ak_control_reset(&mut app.play.controls,&mut app.input);
        }
        if app.play.flow.mode == 6 { return ak_editor_play_control(app,2); }
        if wait && app.play.flow.mode == 3 {
            let path: &Buffer<U8> = &app.play.flow.error;
            return ak_edit_fail(&mut app.doc,"Cannot load level",slice(path,0,len(path)),app.play.flow.status);
        }
        return true;
    }

    // Remote controllers need their height/obstacle patches before the fixed
    // step, even when the editor skips drawing or the viewport is stationary.
    fn ak_editor_play_regions(app: &mut AkEditor) -> Unit {
        if !ak_nav_tiled(&app.doc.live.scene.world) && len(&app.doc.live.scene.world.regions) == 0 { return; }
        let eye: AkRasterCamera = app.play.camera;
        ak_ground_tick(&mut app.doc.library,&app.doc.live.scene.world,eye.position,!eye.canvas);
        ak_forest_sync(&mut app.doc.live.scene.world,&app.doc.library,eye.position);
        ak_ground_support_scene(&app.doc.library,&mut app.doc.live.scene);
    }

    fn ak_editor_play_step(app: &mut AkEditor) -> Bool {
        return ak_editor_play_input(app,zero<AkCharacterInput>());
    }

    fn ak_editor_play_input(app: &mut AkEditor, input: AkCharacterInput) -> Bool {
        ak_jobs_prepare(&mut app.doc.library.workers,app.workers,ak_cut_work(app.play.game.arsenal.cutting,len(&app.doc.live.scene.world.order)));
        ak_editor_play_regions(app);
        if !ak_play_profile(&mut app.play,&mut app.doc,input,&mut app.perf) { return false; }
        let level: U64 = ak_prof_start(&app.perf);
        let ok: Bool = ak_editor_play_pump(app,true);
        ak_prof_end(&mut app.perf,0,level); ak_prof_commit(&mut app.perf,0);
        return ok;
    }

    fn ak_editor_play_feed(app: &mut AkEditor, c: AkControls) -> AkCharacterInput {
        let input: AkCharacterInput = ak_simulation_controls(app.play.camera,c);
        if app.play.camera.canvas {
            ak_simulation_sprite_axes(&mut app.doc.live.scene,&app.play.players,c.x,c.z,app.play.config.fixed_delta);
        }
        app.play.game.host.pressed = c.buttons.pressed; app.play.game.host.held = c.buttons.active;
        return input;
    }

    fn ak_editor_replay(app: &mut AkEditor, path: Slice<U8>) -> Bool {
        let mut replay: AkReplay = zero<AkReplay>();
        if !ak_replay_read(&mut replay,path) { return ak_edit_fail(&mut app.doc,"Invalid AKREPLAY",path,0); }
        if !ak_editor_play_start(app) || app.play.flow.mode != 0 { return false; }
        let mut at: AkReplayCursor = zero<AkReplayCursor>();
        app.play.paused = false;
        for tick in 0..replay.ticks {
            let c: AkControls = ak_replay_controls(&replay,&mut at,tick);
            let input: AkCharacterInput = ak_editor_play_feed(app,c);
            if !ak_editor_play_input(app,input) { app.play.paused = true; return false; }
            if !app.play.active { return false; }
            ak_replay_sample(&mut at,&app.doc.live.scene.world,app.play.flow.current,app.play.flow.mode);
            if app.play.paused || app.play.flow.mode != 0 { break; }
        }
        ak_control_reset(&mut app.play.controls,&mut app.input);
        app.play.paused = true;
        ak_replay_report(&at);
        return true;
    }

    fn ak_editor_play_control(app: &mut AkEditor, button: USize) -> Bool {
        ak_editor_event("Play action 0=start/pause 1=step 2=restore 3=apply",cast<I32>(button));
        ak_editor_event("Play selected",cast<I32>(app.doc.live.selected.index));
        ak_editor_event("Play entity slots",cast<I32>(len(&app.doc.live.scene.world.entities)));
        if app.drag.button != 0 || !ak_editor_commit_text(app) { return false; }
        ak_editor_reset_message(app);
        ak_control_reset(&mut app.play.controls,&mut app.input);
        if button < 2 && !app.play.active {
            if !ak_editor_play_start(app) { ak_editor_event("Play start rejected",-1); return false; }
            app.project_panel = false; app.desk.menu = 0; app.tex.open = false;
            app.ui.open = false; app.media.panel = 0;
            ak_editor_event("Play snapshot ready",cast<I32>(app.play.flow.mode));
            ak_editor_media_panel(app,0);
            if button == 0 { return true; }
        }
        if button == 0 {
            if app.play.invalid { return ak_edit_fail(&mut app.doc,"Stop the failed simulation first",utf8_bytes(""),0); }
            if app.play.flow.mode == 1 { ak_flow_command(&mut app.play.flow,342); }
            app.play.paused = !app.play.paused;
            app.play.previous = os_monotonic_ns();
            return true;
        }
        if button == 1 {
            app.play.paused = true;
            if app.play.flow.mode == 1 { ak_flow_command(&mut app.play.flow,342); }
            return ak_editor_play_step(app);
        }
        if button == 2 || button == 3 {
            if !app.play.active || (button == 3 && app.play.ticks == 0) { return false; }
            ak_input_finish(&mut app.input);
            app.ui.hud = zero<AkHud>();
            let restored: Bool = ak_play_stop(&mut app.play,&mut app.doc,button == 3);
            if restored { ak_editor_event("Play stopped",cast<I32>(button)); }
            else { ak_editor_event("Play stop failed",-1); }
            return restored;
        }
        return false;
    }

    fn ak_editor_play_frame(app: &mut AkEditor, now: U64) -> Bool {
        let mut off: AkVkPhysics = zero<AkVkPhysics>();
        return ak_editor_play_frame_device(app,now,&mut off);
    }

    fn ak_editor_play_frame_device(app: &mut AkEditor, now: U64, physics_: &mut AkVkPhysics) -> Bool {
        if !app.play.active || app.input.unfocused { return false; }
        if app.drag.id.index != 0 || (app.field_ >= 2 && app.field_ <= 10) {
            app.play.previous = now;
            return false;
        }
        let mode: U32 = app.play.flow.mode;
        let progress: U32 = app.play.flow.progress;
        let level: U64 = ak_prof_start(&app.perf);
        if !ak_editor_play_pump(app,false) || !app.play.active { return true; }
        ak_prof_end(&mut app.perf,0,level);
        let changed: Bool = mode != app.play.flow.mode || progress != app.play.flow.progress;
        if app.play.flow.mode >= 2 || (changed && mode >= 2) {
            if app.play.flow.mode >= 2 {
                let pad: AkPadSample = ak_pad_poll(&mut app.play.pad,app.play.preferences.value[17],now);
                ak_control_pad(&mut app.play.controls,pad,app.play.preferences.value[13],true);
                let keys: U32 = app.play.controls.edges;
                app.play.controls.edges = 0;
                if keys != 0 {
                    for i in 0..24 {
                        if (keys & (U32(1) << cast<U32>(i))) != 0 && ak_flow_keypress(&mut app.play.flow,0x40000+cast<U32>(i)) {
                            app.play.previous = now; app.ui.hud.dirty = true; return true;
                        }
                    }
                }
            }
            app.play.previous = now;
            if changed { app.ui.hud.dirty = true; }
            return changed;
        }
        app.play.media.mixer.live = true;
        if app.play.paused { return ak_component_refresh(&mut app.doc,&mut app.play,false); }
        let port: U32 = app.play.preferences.value[17];
        let sample: AkPadSample = ak_pad_poll(&mut app.play.pad,port,now);
        ak_control_pad(&mut app.play.controls,sample,app.play.preferences.value[13],app.desk.game);
        let seconds: F64 = cast<F64>(saturating_sub(now,app.play.previous))/1000000000.0;
        app.play.previous = now;
        app.play.timing = ak_clock_begin(app.play.timing,app.play.config,seconds*app.play.flow.rate);
        let mut redraw: Bool = app.desk.game && ak_control_widgets(&mut app.play.controls,&app.play.preferences,&mut app.ui.hud,
            &mut app.play.game.host,&mut app.doc.live.scene.world);
        while app.play.timing.pending != 0 {
            let mut c: AkControls = zero<AkControls>();
            if app.desk.game { c = ak_control_evaluate(&app.play.controls,&app.input,&app.play.preferences); }
            let input: AkCharacterInput = ak_editor_play_feed(app,c);
            ak_control_finish(&mut app.play.controls,&mut app.input,c.buttons.active);
            ak_jobs_prepare(&mut app.doc.library.workers,app.workers,ak_cut_work(app.play.game.arsenal.cutting,len(&app.doc.live.scene.world.order)));
            ak_editor_play_regions(app);
            if !ak_play_profile_device(&mut app.play,&mut app.doc,input,&mut app.perf,physics_) { return true; }
            if app.play.paused || app.play.flow.mode != 0 {
                app.ui.hud.dirty = true;
                ak_control_reset(&mut app.play.controls,&mut app.input);
                return true;
            }
            app.play.timing = ak_clock_consume(app.play.timing,app.play.config);
            redraw = true;
        }
        return redraw;
    }

    fn ak_editor_media_panel(app: &mut AkEditor, panel: U32) -> Unit {
        app.media.drag = 0; app.inspector = 0; app.ui.open = false;
        app.fx.drag = 0; app.ai.drag = 0; app.ai.link = 0; app.ai.palette = false;
        if panel == 4 && app.ai.choice == 0 { app.ai.choice = 9; }
        if app.ai.zoom == 0.0 { app.ai.zoom = 1.0; }
        app.media.panel = panel; app.media.hud.invalid = true;
        app.fx.last = 0; app.fx.focus = zero<AkEntityId>();
        if panel == 5 && ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 {
            let item: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1];
            if item.emitter.mode != 0 { app.fx.tab = 0; }
            else if item.decal.kind != 0 { app.fx.tab = 1; }
            else if item.trail.kind != 0 { app.fx.tab = 2; }
        }
        if panel == 2 && app.media.lane == 0 { app.media.lane = 5; app.media.curve = 1; }
    }

    fn ak_editor_line(app: &mut AkEditor, line: &Buffer<U8>) -> Bool {
        let input: Slice<U8> = slice(line,0,len(line));
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let command: AkSceneSpan = ak_scene_word(input,&mut cursor);
        ak_scene_skip_space(input,&mut cursor);
        let arg: Slice<U8> = slice(line,cursor.next,len(line)-cursor.next);
        ak_editor_reset_message(app);
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("texgen.")) {
            if app.play.active { return false; }
            return ak_tex_line(&mut app.tex,&mut app.doc,slice(&input,command.start+7,command.count-7),arg);
        }
        if command.count > 9 && ak_text_equal(slice(&input,command.start,9),utf8_bytes("graphics.")) {
            if app.play.active { return false; }
            return ak_graphics_line(&mut app.graphics,&mut app.doc,slice(&input,command.start+9,command.count-9),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("project.settings")) {
            return len(arg) == 0 && ak_editor_command(app,90,arg,false);
        }
        if command.count > 8 && ak_text_equal(slice(&input,command.start,8),utf8_bytes("profile.")) {
            return ak_editor_perf(app,slice(&input,command.start+8,command.count-8),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.profiler")) {
            return len(arg) == 0 && ak_editor_command(app,41,arg,false);
        }
        if ak_scene_equals(input,command,utf8_bytes("play.replay")) { return ak_editor_replay(app,arg); }
        if command.count > 5 && ak_text_equal(slice(&input,command.start,5),utf8_bytes("play.")) {
            if !ak_editor_play_start(app) { return false; }
            let order: Slice<U8> = slice(&input,command.start+5,len(input)-command.start-5);
            if ak_text_equal(order,utf8_bytes("status")) { ak_flow_info(&app.play.flow); return true; }
            if !ak_level_order(&mut app.play.flow,order) { return false; }
            if app.play.flow.mode == 1 { app.play.paused = true; }
            if ak_text_equal(order,utf8_bytes("resume")) { app.play.paused = false; }
            app.ui.hud.dirty = true; app.play.previous = os_monotonic_ns();
            return ak_editor_play_pump(app,true);
        }
        if ak_scene_equals(input,command,utf8_bytes("ui.click")) {
            if !ak_editor_play_start(app) { return false; }
            if !ak_ui_layout(&mut app.ui.hud,&app.doc.live.scene.world,1280,720,app.doc.live.revision,true) { return false; }
            return ak_ui_click(&mut app.ui.hud,&mut app.play.game.host,&mut app.doc.live.scene.world,arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.weapon")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,0); return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.matrix")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,4); app.arms.list = 0; return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.fracture")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,5); return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.spin")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,6); return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.flight")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,1); return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.barrier")) {
            if len(arg) != 0 { return false; }
            ak_editor_arms_panel(app,2); return true;
        }
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("weapon.")) {
            return ak_editor_arms_line(app,slice(&input,command.start+7,command.count-7),arg,false);
        }
        if command.count > 8 && ak_text_equal(slice(&input,command.start,8),utf8_bytes("barrier.")) {
            return ak_editor_arms_line(app,slice(&input,command.start+8,command.count-8),arg,true);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.health")) {
            if len(arg) != 0 { return false; }
            ak_editor_health_panel(app); return true;
        }
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("health.")) {
            return ak_editor_health_line(app,slice(&input,command.start+7,command.count-7),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.physics")) {
            if len(arg) != 0 { return false; }
            ak_editor_physics_panel(app); return true;
        }
        if command.count > 8 && ak_text_equal(slice(&input,command.start,8),utf8_bytes("physics.")) {
            return ak_editor_physics_line(app,slice(&input,command.start+8,command.count-8),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.pools")) {
            if len(arg) != 0 { return false; }
            ak_editor_pool_panel(app); return true;
        }
        if command.count > 5 && ak_text_equal(slice(&input,command.start,5),utf8_bytes("pool.")) {
            return ak_editor_pool_line(app,slice(&input,command.start+5,command.count-5),arg);
        }
        let queries: Bool = ak_scene_equals(input,command,utf8_bytes("view.queries"));
        if queries || ak_scene_equals(input,command,utf8_bytes("view.scripts")) {
            if len(arg) != 0 { return false; }
            ak_editor_script_panel(app,queries);
            return true;
        }
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("script.")) {
            let name: Slice<U8> = slice(&input,command.start+7,command.count-7);
            if ak_text_equal(name,utf8_bytes("run")) {
                let count: AkTextNumber = ak_text_number(arg,10);
                if !count.valid || count.value == 0 || count.value > 10000000 || !ak_editor_play_start(app) { return false; }
                app.play.paused = false;
                for i in 0..cast<USize>(count.value) {
                    if app.play.flow.mode != 0 { break; }
                    if !ak_editor_play_step(app) { return false; }
                    if !app.play.active { return true; }
                    if app.play.paused { break; }
                }
                app.play.paused = true;
                return true;
            }
            let keys: Array<Utf8,4> = array<Array<Utf8,4>>("play","step","stop","apply");
            for i in 0..4 {
                if ak_text_equal(name,utf8_bytes(keys[i])) { return len(arg) == 0 && ak_editor_play_control(app,i); }
            }
            return ak_component_line(&mut app.doc,&mut app.play,name,arg);
        }
        let word: Slice<U8> = slice(&input,command.start,command.count);
        if ak_widget_match(word,"view.nav") || ak_widget_match(word,"view.behavior") || ak_widget_match(word,"view.vfx") {
            let mut panel: U32 = 3;
            if ak_widget_match(word,"view.behavior") { panel = 4; }
            if ak_widget_match(word,"view.vfx") { panel = 5; }
            if app.media.panel == panel { panel = 0; }
            ak_editor_media_panel(app,panel);
            return len(arg) == 0;
        }
        if app.play.active { return ak_edit_fail(&mut app.doc,"Stop or apply Play before editing",arg,0); }
        if ak_widget_match(word,"sim.lod") { return ak_ai_sim_command(&mut app.doc,&mut app.ai,arg); }
        if (len(word) >= 4 && ak_widget_match(slice(&word,0,4),"vfx.")) ||
            (len(word) >= 6 && (ak_widget_match(slice(&word,0,6),"decal.") || ak_widget_match(slice(&word,0,6),"trail."))) {
            return ak_fx_command(&mut app.doc,&mut app.fx,word,arg);
        }
        if (len(word) >= 3 && (ak_widget_match(slice(&word,0,3),"ai.") || ak_widget_match(slice(&word,0,3),"bt."))) ||
            (len(word) >= 4 && ak_widget_match(slice(&word,0,4),"nav.")) {
            return ak_ai_command(&mut app.doc,&mut app.ai,word,arg);
        }
        if ak_widget_match(word,"view.mixer") || ak_widget_match(word,"view.timeline") {
            let mut panel: U32 = 1;
            if ak_widget_match(word,"view.timeline") { panel = 2; }
            if panel == app.media.panel { panel = 0; }
            ak_editor_media_panel(app,panel);
            return len(arg) == 0;
        }
        if (len(word) >= 6 && (ak_widget_match(slice(&word,0,6),"audio.") || ak_widget_match(slice(&word,0,6),"mixer."))) ||
            (len(word) >= 9 && ak_widget_match(slice(&word,0,9),"timeline.")) {
            return ak_media_command(&mut app.doc,&mut app.media,word,arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.ui")) { app.media.panel = 0; app.ui.open = !app.ui.open; return len(arg) == 0; }
        if ak_scene_equals(input,command,utf8_bytes("ui.preview")) {
            let ratio: AkTextNumber = ak_text_number(arg,10);
            if !ratio.valid || ratio.value > 3 { return false; }
            app.ui.preview = cast<USize>(ratio.value); app.media.panel = 0; app.ui.open = true; return true;
        }
        if command.count > 3 && ak_text_equal(slice(&input,command.start,3),utf8_bytes("ui.")) {
            if !ak_widget_command(&mut app.doc,slice(&input,command.start+3,command.count-3),arg) { return false; }
            app.media.panel = 0; app.ui.open = true; app.reveal = true; return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.assets")) { return ak_editor_browser(app,utf8_bytes("show"),arg); }
        if ak_scene_equals(input,command,utf8_bytes("view.hierarchy")) { app.files = false; app.hierarchy = 0; resize(&mut app.filter,0); return true; }
        if command.count > 7 && ak_text_equal(slice(&input,command.start,7),utf8_bytes("assets.")) &&
            !ak_scene_equals(input,command,utf8_bytes("assets.rescan")) {
            return ak_editor_browser(app,slice(&input,command.start+7,command.count-7),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.project")) {
            app.project_panel = !app.project_panel;
            return len(arg) == 0;
        }
        if command.count > 8 && ak_text_equal(slice(&input,command.start,8),utf8_bytes("project.")) {
            return ak_editor_project_action(app,slice(&input,command.start+8,command.count-8),arg);
        }
        if ak_scene_equals(input,command,utf8_bytes("parent")) || ak_scene_equals(input,command,utf8_bytes("parent.id")) {
            let id: AkEntityId = ak_family_find(&app.doc.live.scene.world,arg,command.count == 9);
            if id.index == 0 { return ak_edit_fail(&mut app.doc,"Unknown or ambiguous parent",arg,0); }
            let child: AkEntityId = app.doc.live.selected;
            return ak_family_parent(&mut app.doc,child,id);
        }
        if ak_scene_equals(input,command,utf8_bytes("unparent")) {
            let child: AkEntityId = app.doc.live.selected;
            return len(arg) == 0 && ak_family_parent(&mut app.doc,child,zero<AkEntityId>());
        }
        if ak_scene_equals(input,command,utf8_bytes("prefab.save")) {
            app.scanned = false; app.desk.attempted = false;
            return ak_prefab_save(&mut app.doc,arg,false);
        }
        if ak_scene_equals(input,command,utf8_bytes("prefab.spawn")) {
            return ak_prefab_spawn(&mut app.doc,arg,app.view.focus,false);
        }
        if ak_scene_equals(input,command,utf8_bytes("prefab.apply")) { app.scanned = false; app.desk.attempted = false; return len(arg) == 0 && ak_prefab_action(&mut app.doc,0); }
        if ak_scene_equals(input,command,utf8_bytes("prefab.revert")) { return len(arg) == 0 && ak_prefab_action(&mut app.doc,1); }
        if ak_scene_equals(input,command,utf8_bytes("prefab.unpack")) { return len(arg) == 0 && ak_prefab_action(&mut app.doc,2); }
        if ak_scene_equals(input,command,utf8_bytes("select")) || ak_scene_equals(input,command,utf8_bytes("select.id")) {
            let by_id: Bool = command.count == 9;
            let number: AkTextNumber = ak_text_number(arg,10);
            let mut id: AkEntityId = zero<AkEntityId>();
            for i in 0..len(&app.doc.live.scene.world.order) {
                let item: AkEntityId = ak_ecs_id_at(&app.doc.live.scene.world,i);
                if by_id {
                    if !number.valid || cast<U64>(item.index) != number.value { continue; }
                } else if !ak_edit_equal(&app.doc.live.scene.world.entities[cast<USize>(item.index)-1].name,arg) { continue; }
                if id.index != 0 { return ak_edit_fail(&mut app.doc,"Ambiguous selection",arg,0); }
                id = item;
            }
            if id.index == 0 { return ak_edit_fail(&mut app.doc,"Entity not found",arg,0); }
            ak_editor_select(app,id);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("environment")) { return ak_weather_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("region")) { return !app.play.active && ak_region_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("shot")) { return ak_shot_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("lut.load")) { return ak_lut_edit(&mut app.doc,arg,false); }
        if ak_scene_equals(input,command,utf8_bytes("lut.clear")) { return len(arg) == 0 && ak_lut_edit(&mut app.doc,arg,true); }
        if ak_scene_equals(input,command,utf8_bytes("post")) { return ak_post_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("view.volumetric")) || ak_scene_equals(input,command,utf8_bytes("view.foliage")) {
            let mut section: USize = 1;
            if ak_scene_equals(input,command,utf8_bytes("view.foliage")) { section = 3; }
            app.sky_panel = !app.sky_panel || app.sky_page != 0 || app.sky_volume == 0 || (app.sky_volume == 3) != (section == 3);
            app.sky_page = 0; app.sky_geo = false; app.sky_volume = section; app.play.panel = false;
            app.material_panel = false; app.graph.open = false; app.land.open = false;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.fsr")) ||
            ak_scene_equals(input,command,utf8_bytes("view.lens")) || ak_scene_equals(input,command,utf8_bytes("view.shot")) ||
            ak_scene_equals(input,command,utf8_bytes("view.optics")) || ak_scene_equals(input,command,utf8_bytes("view.flare")) ||
            ak_scene_equals(input,command,utf8_bytes("view.halation")) || ak_scene_equals(input,command,utf8_bytes("view.akari")) || ak_scene_equals(input,command,utf8_bytes("view.post")) ||
            ak_scene_equals(input,command,utf8_bytes("view.sky")) {
            let mut page: USize = 0;
            if ak_scene_equals(input,command,utf8_bytes("view.post")) { page = 1; }
            if ak_scene_equals(input,command,utf8_bytes("view.akari")) { page = 2; }
            if ak_scene_equals(input,command,utf8_bytes("view.lens")) { page = 5; }
            if ak_scene_equals(input,command,utf8_bytes("view.shot")) { page = 8; }
            if ak_scene_equals(input,command,utf8_bytes("view.optics")) { page = 9; }
            if ak_scene_equals(input,command,utf8_bytes("view.flare")) { page = 10; }
            if ak_scene_equals(input,command,utf8_bytes("view.halation")) { page = 11; }
            if ak_scene_equals(input,command,utf8_bytes("view.fsr")) { page = 12; }
            app.sky_panel = !app.sky_panel || app.sky_page != page || (page == 0 && app.sky_volume != 0);
            if page == 0 { app.sky_volume = 0; app.play.panel = false; }
            app.sky_page = page;
            app.material_panel = false; app.graph.open = false; app.land.open = false;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("scene.new_terrain")) {
            let point: AkWorldPosition = app.view.focus;
            return ak_land_line(&mut app.doc,point,arg,true);
        }
        if ak_scene_equals(input,command,utf8_bytes("foliage")) { return ak_land_foliage(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("terrain.graph.stamp")) {
            if !ak_land_selected(&app.doc) { return false; }
            let mut pos: AkSceneCursor = AkSceneCursor(0,true);
            let x: F32 = ak_scene_f32(arg,&mut pos);
            let z: F32 = ak_scene_f32(arg,&mut pos);
            let radius: F32 = ak_scene_f32(arg,&mut pos);
            let strength: F32 = ak_scene_f32(arg,&mut pos);
            ak_scene_skip_space(arg,&mut pos);
            if !pos.valid || pos.next != len(arg) { return false; }
            ak_land_preset(&app.doc,&mut app.terrain);
            return ak_land_commit_stamp(&mut app.doc,&mut app.terrain,x,z,radius,strength);
        }
        if ak_scene_equals(input,command,utf8_bytes("terrain.graph.open")) || ak_scene_equals(input,command,utf8_bytes("terrain.graph.save")) {
            if !ak_land_selected(&app.doc) { return false; }
            ak_land_preset(&app.doc,&mut app.terrain);
            return ak_land_graph_file(&mut app.terrain,arg,ak_scene_equals(input,command,utf8_bytes("terrain.graph.save")));
        }
        if ak_scene_equals(input,command,utf8_bytes("terrain.graph")) {
            if !ak_land_selected(&app.doc) { return false; }
            ak_land_preset(&app.doc,&mut app.terrain);
            let coast: Bool = ak_text_equal(arg,utf8_bytes("coast"));
            if coast || ak_text_equal(arg,utf8_bytes("alpine")) { ak_land_recipe(&mut app.terrain,coast); }
            else if ak_text_equal(arg,utf8_bytes("expand")) { return ak_land_expand(&mut app.doc,&app.terrain); }
            else if ak_text_equal(arg,utf8_bytes("valley")) { ak_land_valley(&mut app.terrain); }
            else if ak_text_equal(arg,utf8_bytes("populate")) { return ak_land_bake(&mut app.doc,&app.terrain,true,false); }
            else if !ak_text_equal(arg,utf8_bytes("apply")) && !ak_text_equal(arg,utf8_bytes("grid")) { return false; }
            return ak_land_bake(&mut app.doc,&app.terrain,false,ak_text_equal(arg,utf8_bytes("grid")));
        }
        if ak_scene_equals(input,command,utf8_bytes("terrain")) {
            let point: AkWorldPosition = app.view.focus;
            return ak_land_line(&mut app.doc,point,arg,false);
        }
        if ak_scene_equals(input,command,utf8_bytes("view.land")) {
            app.sky_panel = false; app.graph.open = false; app.material_panel = false;
            app.land = AkLandTools(!app.land.open,0,3.0,0.7);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("graph")) { return ak_graph_line(&mut app.doc,arg); }
        if ak_scene_equals(input,command,utf8_bytes("view.graph")) {
            app.graph.open = !app.graph.open;
            app.sky_panel = false; app.land.open = false; app.material_panel = false;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.material")) {
            app.graph.open = false;
            if !ak_command_enabled(&app.doc,17) || app.play.active { return false; }
            let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
            if ak_edit_mesh(&app.doc,slot) == 0 || (app.doc.live.scene.world.entities[slot].components & U32(80)) != 16 { return false; }
            app.sky_panel = false; app.land.open = false;
            app.material_panel = !app.material_panel;
            app.material_map = 0;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("preview")) {
            let time: F32 = parse_decimal_f32(arg);
            if !is_finite(time) || time < 0.0 || time > 100000000.0 || app.play.active { return false; }
            app.doc.library.canvas_time = cast<F64>(time);
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("view.skeleton")) {
            if len(arg) != 0 { return false; }
            app.skeleton = !app.skeleton;
            return true;
        }
        if ak_scene_equals(input,command,utf8_bytes("simulate")) {
            let count: AkTextNumber = ak_text_number(arg,10);
            if !count.valid { return false; }
            return ak_editor_simulate(app,count.value);
        }
        if ak_scene_equals(input,command,utf8_bytes("set")) {
            let field_: AkSceneSpan = ak_scene_word(input,&mut cursor);
            ak_scene_skip_space(input,&mut cursor);
            for f in 820..827 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_property_key(f))) {
                    return !app.play.active && ak_edit_property(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            for f in 132..147 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_body_key(f))) {
                    return ak_body_edit(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            for f in 37..49 {
                if ak_scene_equals(input,field_,utf8_bytes(ak_body_key(f))) {
                    return ak_body_edit(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            for f in 1..154 {
                if f >= 132 && f <= 146 { continue; }
                if (f >= 34 && f <= 48) || f == 67 || f == 68 { continue; }
                if ak_scene_equals(input,field_,utf8_bytes(ak_property_key(f))) {
                    return ak_edit_property(&mut app.doc,f,slice(line,cursor.next,len(line)-cursor.next));
                }
            }
            return false;
        }
        for i in 0..95 {
            let id: U32 = cast<U32>(i);
            if !ak_scene_equals(input,command,utf8_bytes(ak_command_name(id))) { continue; }
            if (id == 17 || id == 29 || id == 35 || id == 38) && len(arg) == 0 { return false; }
            if id != 17 && id != 2 && id != 33 && id != 35 && id != 38 && id != 39 && id != 40 && id != 31 && id != 29 && len(arg) != 0 { return false; }
            return ak_editor_command(app,id,arg,false);
        }
        return false;
    }

    fn ak_palette_title(id: U32) -> Utf8 {
        if id >= 42 { return ak_desk_title(id); }
        let titles: Array<Utf8,42> = array<Array<Utf8,42>>("Close editor","Null Object","New mesh","New camera",
            "New light","Delete selection","Save scene","Reload scene","Rescan assets","Undo","Redo","Duplicate",
            "Focus selection","Reset view","Toggle snap","Previous entity","Next entity","Rename selection","Move",
            "Rotate","Scale","World space","Local space","2D view","3D view","Frame all","View top","View front",
            "View right","Save as","Create snapshot","Recover scene","Show colliders","New sprite","New 2D camera",
            "Build game package","New 2D scene","New 3D scene","Open scene","New 2D particles","New 3D particles","Performance profiler");
        return titles[cast<USize>(id)];
    }

    fn ak_palette_shortcut(id: U32) -> Utf8 {
        if id >= 42 { return ak_desk_key(id); }
        if id == 18 { return "W"; }
        if id == 19 { return "E"; }
        if id == 20 { return "R"; }
        if id == 38 { return "Ctrl+O"; }
        if id == 37 { return "Ctrl+N"; }
        let keys: Array<Utf8,42> = array<Array<Utf8,42>>("Ctrl+Q","N","","","","Del","Ctrl+S","Ctrl+L","Shift+R",
            "Ctrl+Z","Ctrl+Y","Ctrl+D","F","Home","G","Up","Down","F2","","","","","","","","","","","",
            "Ctrl+Shift+S","Ctrl+Shift+R","Ctrl+R","F4","","","","","","","","","F12");
        return keys[cast<USize>(id)];
    }

    fn ak_palette_score(value: Slice<U8>, query: Slice<U8>) -> USize {
        let mut i: USize = 0;
        let mut score: USize = 1;
        let mut run: USize = 0;
        for j in 0..len(query) {
            let letter: U8 = ak_asset_lower(query[j]);
            if letter == 32 { run = 0; continue; }
            while i < len(value) && ak_asset_lower(value[i]) != letter { i = i+1; run = 0; }
            if i == len(value) { return 0; }
            if i == 0 { score = score+20; }
            else if value[i-1] == 32 || value[i-1] == 46 || value[i-1] == 95 { score = score+12; }
            run = run+1;
            score = score+run*4;
            i = i+1;
        }
        if i == len(value) { score = score+4; }
        return score;
    }

    fn ak_palette_search(app: &mut AkEditor) -> Unit {
        let mut palette: AkPalette = zero<AkPalette>();
        let mut scores: Array<USize,95> = zero<Array<USize,95>>();
        let query: Slice<U8> = slice(&app.text,0,len(&app.text));
        for i in 0..95 {
            let id: U32 = cast<U32>((i+1)%95);
            if id == 88 || !ak_desk_enabled(&*app,id) { continue; }
            let mut score: USize = ak_palette_score(utf8_bytes(ak_palette_title(id)),query);
            let by_name: USize = ak_palette_score(utf8_bytes(ak_command_name(id)),query);
            if by_name > score { score = by_name; }
            if score == 0 { continue; }
            let mut at: USize = palette.count;
            while at > 0 && scores[at-1] < score {
                palette.ids[at] = palette.ids[at-1];
                scores[at] = scores[at-1];
                at = at-1;
            }
            scores[at] = score;
            palette.ids[at] = id;
            palette.count = palette.count+1;
        }
        app.palette = palette;
    }

    fn ak_palette_open(app: &mut AkEditor) -> Unit {
        if ak_editor_begin_text(app,36) { ak_palette_search(app); }
    }

    fn ak_palette_execute(app: &mut AkEditor, index: USize) -> Unit {
        if index >= app.palette.count { return; }
        let id: U32 = app.palette.ids[index];
        app.field_ = 0;
        ak_editor_command(app,id,utf8_bytes(""),true);
    }

    fn ak_palette_step(palette: &mut AkPalette, down: Bool) -> Unit {
        if palette.count == 0 { return; }
        if down { palette.selected = (palette.selected+1)%palette.count; }
        else if palette.selected == 0 { palette.selected = palette.count-1; }
        else { palette.selected = palette.selected-1; }
    }

    fn ak_editor_cancel_drag(app: &mut AkEditor) -> Unit {
        app.scroll = zero<AkScrollDrag>();
        if app.number.field_ != 0 { app.number = zero<AkNumberDrag>(); app.field_ = 0; }
        ak_land_abort(&mut app.terrain);
        app.fx.drag = 0; app.ai.drag = 0; app.ai.link = 0; app.ai.palette = false;
        if app.media.drag == 3 { app.media.tick = app.media.held.tick; app.media.hud.invalid = true; }
        app.media.drag = 0;
        app.drop = zero<AkDrop>();
        if app.ui.drag.id.index != 0 { app.ui.drag = zero<AkUiDrag>(); app.ui.hud.invalid = true; }
        if app.drag.button == 0 { return; }
        if app.drag.axis < 5 || app.drag.axis == 10 || app.drag.axis == 11 { app.view = app.drag.view; }
        ak_drag_finish(&mut app.doc,&mut app.drag,false);
    }

    fn ak_desk_shortcut(key: U64, ctrl: Bool, shift: Bool, alt: Bool) -> U32 {
        if alt {
            if key == 0x1ff51 { return 66; }
            if key == 0x1ff53 { return 67; }
            return 95;
        }
        if ctrl {
            if key == ak_input_ascii(",") { return 90; }
            if key == ak_input_ascii("n") { if shift { return 1; } return 37; }
            if !shift && key == ak_input_ascii("a") { return 91; }
            if !shift && key == ak_input_ascii("c") { return 92; }
            if !shift && key == ak_input_ascii("v") { return 93; }
            if !shift && key == ak_input_ascii("x") { return 94; }
            if key == ak_input_ascii("1") { return 46; }
            if key == ak_input_ascii("2") { return 47; }
            if key == ak_input_ascii("3") { return 58; }
            if key == ak_input_ascii("4") { return 57; }
            if key == ak_input_ascii("9") { return 54; }
            if key == ak_input_ascii("p") { return 80; }
            if key == ak_input_ascii("o") { return 38; }
            if key == ak_input_ascii("q") { return 0; }
            if key == ak_input_ascii("`") { return 61; }
            if shift && key == ak_input_ascii("f") { return 77; }
            if shift && key == ak_input_ascii("c") { return 55; }
            if shift && key == ak_input_ascii("z") { return 10; }
            return 95;
        }
        if shift && key == ak_input_ascii(" ") { return 45; }
        if key == ak_input_ascii("q") { return 42; }
        if key == ak_input_ascii("w") { return 18; }
        if key == ak_input_ascii("e") { return 19; }
        if key == ak_input_ascii("r") {
            if shift { return 8; }
            return 20;
        }
        if key == ak_input_ascii("x") { return 86; }
        return 95;
    }

    fn ak_editor_graphics_save(app: &mut AkEditor) -> Bool {
        if !ak_editor_commit_text(app) { return false; }
        ak_editor_reset_message(app);
        if !ak_graphics_save(&mut app.graphics,&mut app.doc) { return false; }
        app.notice = ak_text_copy(utf8_bytes("Editor graphics saved locally"));
        if app.graphics.scope == 1 { app.notice = ak_text_copy(utf8_bytes("Game graphics saved for Play and export")); }
        return true;
    }

    fn ak_editor_key(app: &mut AkEditor, event: &Array<U64,4>) -> Bool {
        if app.browser.info {
            if event[0] == 10 && event[1] == 0x1ff1b { app.browser.info = false; }
            return true;
        }
        if app.importer.open {
            if event[0] == 10 && event[1] == 0x1ff1b { app.importer.open = false; }
            if event[0] == 10 && event[1] == 0x1ff0d { ak_import_apply(app); }
            return true;
        }
        if app.grade.open {
            if event[0] == 13 || (event[0] == 12 && event[1] == 0) { app.grade.drag = 0; }
            if event[0] == 10 && event[1] == 0x1ff1b { app.grade.open = false; }
            if event[0] == 10 && event[1] == 0x1ff0d { ak_cc_apply(app); }
            return true;
        }
        if app.land.open && (app.land.brush == 9 || app.land.brush == 10) && app.field_ == 0 && event[0] == 10 && event[1] == 0x1ff1b {
            app.land.brush = 0; return true;
        }
        if app.terrain.drag != 0 && (event[0] == 10 || event[0] == 12 || event[0] == 13) {
            if event[0] != 10 || event[1] == 0x1ff1b { ak_editor_cancel_drag(app); }
            if event[0] == 10 { return true; }
        }
        if app.terrain.wire != 0 && event[0] == 10 && event[1] == 0x1ff1b { app.terrain.wire = 0; return true; }
        if app.number.field_ != 0 && (event[0] == 13 || (event[0] == 12 && event[1] == 0) ||
            (event[0] == 10 && event[1] == 0x1ff1b)) { ak_editor_cancel_drag(app); return true; }
        if app.graphics.open && (app.field_ == 0 || (event[0] == 10 && event[1] == ak_input_ascii("s") && (ak_input_modifiers(&app.input) & 1) != 0)) {
            ak_input_event(&mut app.input,event);
            let ctrl: Bool = (ak_input_modifiers(&app.input) & 1) != 0;
            ak_input_finish(&mut app.input);
            if event[0] != 10 || app.input.unfocused { return false; }
            if event[1] == 0x1ff1b {
                app.graphics.open = false; app.graphics.draft = app.graphics.stored;
                ak_editor_reset_message(app);
            } else if ctrl && event[1] == ak_input_ascii("s") { ak_editor_graphics_save(app); }
            else if event[1] == 0x1ff09 {
                app.graphics.scope = 1-app.graphics.scope; app.graphics.hot = 0;
                ak_editor_reset_message(app);
            } else if event[1] == 0x1ff52 || event[1] == 0x1ff54 {
                let mut step: USize = 1;
                if event[1] == 0x1ff52 { step = 7; }
                app.graphics.tab = (app.graphics.tab+step)%8; app.graphics.first = 0; app.graphics.hot = 0;
            }
            return true;
        }
        if event[0] == 10 && event[2] == 0 && app.field_ == 0 && !app.input.unfocused {
            if app.perf.visible && event[1] == 0x1ffc6 {
                ak_editor_gpu_capture(app,4); return true;
            }
            if ak_prof_key(&mut app.perf,cast<U32>(event[1]),app.capture) { return true; }
        }
        if event[0] == 10 && event[1] == 0x1ff1b && (app.ai.palette || app.ai.link != 0) {
            ak_editor_cancel_drag(app); return true;
        }
        if (app.media.drag != 0 || app.ai.drag != 0 || app.fx.drag != 0) && (event[0] == 10 || event[0] == 12 || event[0] == 13) {
            if event[0] != 10 || event[1] == 0x1ff1b { ak_editor_cancel_drag(app); }
            if event[0] == 10 { return true; }
        }
        if app.play.active && app.play.flow.mode >= 2 && event[0] == 10 && event[2] == 0 &&
            ak_flow_keypress(&mut app.play.flow,cast<U32>(event[1])) {
            app.ui.hud.dirty = true; app.play.previous = os_monotonic_ns(); return true;
        }
        if app.play.active && app.desk.game && app.field_ == 0 && (ak_input_modifiers(&app.input) & 1) == 0 && app.play.flow.mode == 0 && app.media.panel == 0 && len(&app.doc.live.scene.world.widgets) != 0 {
            let used: Bool = ak_ui_key(&mut app.ui.hud,&mut app.play.game.host,&mut app.doc.live.scene.world,event,ak_input_modifiers(&app.input));
            if used && event[0] != 11 { return true; }
        }
        if app.ui.drag.id.index != 0 && (event[0] == 10 || event[0] == 12 || event[0] == 13) {
            if event[0] != 10 || event[1] == 0x1ff1b { ak_editor_cancel_drag(app); }
            if event[0] == 10 { return true; }
        }
        ak_input_event(&mut app.input,event);
        if event[0] == 12 {
            app.play.previous = os_monotonic_ns();
            app.play.controls = zero<AkControlState>();
        }
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) { app.drop = zero<AkDrop>(); }
        if app.files && app.browser.browse && app.field_ == 0 && event[0] == 10 && event[1] == 0x1ff1b {
            app.browser.browse = false; app.hierarchy = 0;
            ak_input_finish(&mut app.input); return true;
        }
        if app.project_panel && app.field_ == 0 && event[0] == 10 && event[1] == 0x1ffc2 && event[2] == 0 { app.project_panel = false; }
        if app.drop.kind != 0 || (app.project_panel && app.field_ == 0) {
            if event[0] == 10 && event[1] == 0x1ff1b { app.drop = zero<AkDrop>(); app.project_panel = false; }
            ak_input_finish(&mut app.input); return true;
        }
        if event[0] == 10 && event[2] == 0 && event[1] == 0x1ffc1 && app.field_ == 0 {
            app.colliders = !app.colliders;
            ak_input_finish(&mut app.input);
            return true;
        }
        if event[0] == 10 && event[2] == 0 && event[1] >= 0x1ffc2 && event[1] <= 0x1ffc5 && app.field_ == 0 {
            ak_editor_play_control(app,cast<USize>(event[1]-0x1ffc2));
            ak_input_finish(&mut app.input);
            return true;
        }
        if app.play.active && app.field_ == 0 && event[0] == 10 && event[2] == 0 &&
            event[1] == ak_input_ascii("p") && (ak_input_modifiers(&app.input) & 1) != 0 {
            ak_editor_play_control(app,2); return true;
        }
        if app.play.active && app.field_ == 0 {
            if event[0] == 13 || (event[0] == 12 && event[1] == 0) { ak_editor_cancel_drag(app); return true; }
            if event[0] == 10 && event[1] == 0x1ff1b && event[2] == 0 {
                if app.drag.button != 0 { ak_editor_cancel_drag(app); return true; }
                ak_editor_cancel_drag(app);
                ak_editor_play_control(app,2);
                return true;
            }
            if app.desk.game && (ak_input_modifiers(&app.input) & 1) == 0 {
                if app.play.paused { ak_input_finish(&mut app.input); }
                return false;
            }
        }
        let mut context: U32 = 1;
        if app.field_ != 0 { context = 2; }
        let actions: AkInputActions = ak_input_evaluate(&app.input,&app.bindings,context);
        ak_input_finish(&mut app.input);
        if event[0] == 13 || (event[0] == 12 && event[1] == 0) {
            ak_editor_cancel_drag(app);
            ak_editor_reset_message(app);
            return true;
        }
        if app.input.unfocused { return false; }
        if ak_input_triggered(actions.pressed,0) {
            if app.drag.button != 0 { ak_editor_cancel_drag(app); }
            else if app.field_ != 0 || app.pending != 0 {
                app.field_ = 0;
                ak_editor_reset_message(app);
            } else if app.media.panel == 0 && !app.ui.open && !app.desk.game &&
                (app.play.panel || app.sky_panel || app.material_panel || app.land.open || app.graph.open) {
                app.play.panel = false; app.sky_panel = false; app.material_panel = false; app.land.open = false;
                app.land.brush = 0; app.graph.open = false;
            } else if app.desk.dock.maximized { app.desk.dock.maximized = false; }
            else if app.desk.game { app.desk.game = false; }
            else if app.media.panel != 0 || app.ui.open { ak_editor_media_panel(app,0); }
            else { ak_editor_reset_message(app); }
            return true;
        }
        if app.drag.button != 0 { return false; }
        if app.field_ != 0 {
            if actions.ctrl && event[0] == 10 && event[2] == 0 && event[1] == ak_input_ascii("s") && app.field_ != 36 {
                let mut save: U32 = 6;
                if actions.shift { save = 29; }
                ak_editor_command(app,save,utf8_bytes(""),true);
                return true;
            }
            if app.field_ == 36 && event[0] == 10 && (event[1] == 0x1ff52 || event[1] == 0x1ff54) {
                ak_palette_step(&mut app.palette,event[1] == 0x1ff54);
                return true;
            }
            if app.field_ == 300 && actions.shift && event[0] == 10 && event[1] == 0x1ff0d &&
                ak_ecs_row(&app.doc.live.scene.world,app.doc.live.selected) != 0 &&
                app.doc.live.scene.world.entities[cast<USize>(app.doc.live.selected.index)-1].widget.kind != 9 {
                ak_text_splice(&mut app.text,&mut app.caret,10);
                return true;
            }
            if ak_input_triggered(actions.pressed,1) {
                let at: USize = app.palette.selected;
                if app.field_ == 36 { ak_palette_execute(app,at); }
                else { ak_editor_commit_text(app); }
                return true;
            }
            let clip: Bool = actions.ctrl && event[0] == 10 && event[2] == 0 &&
                ak_clip_key(app.native_window,&mut app.text_clip,&mut app.text,&mut app.caret,event[1],app.field_ == 300);
            if !clip && !ak_text_key(&mut app.text,&mut app.caret,event,actions) { return false; }
            if app.field_ == 36 { ak_palette_search(app); }
            if app.field_ == 34 { app.hierarchy = 0; }
            if app.field_ == 700 { app.desk.line = 0; }
            if app.field_ == 701 { app.inspector = 0; }
            resize(&mut app.doc.error,0);
            return true;
        }
        if event[0] != 10 { return false; }
        let alt: Bool = ak_input_key(&app.input,0x1ffe9).down || ak_input_key(&app.input,0x1ffea).down;
        if !app.play.active && app.land.open && !app.desk.game && app.media.panel == 0 && event[2] == 0 && !alt &&
            ak_land_graph_key(&mut app.terrain,event[1],actions.ctrl,actions.shift) { return true; }
        let shortcut: U32 = ak_desk_shortcut(event[1],actions.ctrl,actions.shift,alt);
        if shortcut < 95 {
            if event[2] == 0 { ak_editor_command(app,shortcut,utf8_bytes(""),true); }
            return true;
        }
        if actions.ctrl && event[1] == ak_input_ascii("k") && event[2] == 0 { ak_palette_open(app); return true; }
        if actions.ctrl && event[1] == ak_input_ascii("f") { return ak_editor_begin_text(app,34); }
        if actions.ctrl && event[2] == 0 {
            if event[1] == ak_input_ascii("r") {
                if actions.shift { ak_editor_command(app,30,utf8_bytes(""),true); }
                else { ak_editor_command(app,31,utf8_bytes(""),true); }
                return true;
            }
            if actions.shift && event[1] == ak_input_ascii("s") { return ak_editor_command(app,29,utf8_bytes(""),true); }
        }
        for i in 3..17 {
            let action: U32 = cast<U32>(i);
            if !ak_input_triggered(actions.pressed,action) { continue; }
            let mut id: U32 = action+1;
            if action == 3 { id = 1; }
            ak_editor_command(app,id,utf8_bytes(""),true);
            return true;
        }
        return false;
    }
}
