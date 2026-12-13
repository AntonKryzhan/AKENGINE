module ak.script_host
import ak.scene
import ak.script_library

native {
    record AkScriptInstance repr(C) {
        id: AkEntityId; slot: USize; type_id: U64; hooks: U32; next: USize;
        state: Array<F64,16>; timers: Array<AkScriptTimer,4>; started: Bool; moved: Bool; last_phase: U32;
    }
    record AkScriptPacket repr(C) { target: AkScriptRef; event: AkMessage; }
    record AkScriptTrace repr(C) { tick: U64; instance: USize; phase: U32; tag: U32; value: F64; }
    record AkScriptHost repr(C) {
        path: Buffer<U8>; images: Buffer<AkScriptModule>; instances: Buffer<AkScriptInstance>;
        first: Array<USize,256>; by_entity: Buffer<USize>;
        pending: Buffer<AkScriptPacket>; delivery: Buffer<AkScriptPacket>;
        revision: U64; rejected: U64; poll_at: U64; reloads: U64; calls: U64; delivered: U64;
        fault: I32; failed: USize; phase: U32; reload_error: I32; diagnostics: Buffer<U8>;
        history: Array<AkScriptTrace,64>; written: U64;
        pause: Bool; break_tick: U64; break_code: U32; break_event: Bool; stopped: Bool;
        held: U64; pressed: U64; slot_request: U32; level_request: AkScriptSignal; rate: F64;
        break_instance: USize; break_phase: U32; hit: USize; hit_phase: U32;
    }

    fn ak_script_ref(id: AkEntityId) -> AkScriptRef { return AkScriptRef(id.index,id.generation); }
    fn ak_script_entity(id: AkScriptRef) -> AkEntityId { return AkEntityId(id.index,id.generation); }

    fn ak_script_collect(h: &mut AkScriptHost, world: &AkWorld) -> Unit {
        let mut last: Array<USize,256> = zero<Array<USize,256>>();
        for row in 0..len(&world.order) {
            let id: AkEntityId = ak_ecs_id_at(world,row);
            let e: &AkEntity = &world.entities[cast<USize>(id.index)-1];
            for j in 0..len(&e.behaviours) {
                let b: AkBehaviour = e.behaviours[j];
                if !b.enabled { continue; }
                let mut item: AkScriptInstance = zero<AkScriptInstance>();
                item.id = id; item.slot = j; item.type_id = b.type_id;
                let channel: USize = cast<USize>(b.channel);
                let number: USize = len(&h.instances)+1;
                if len(&h.by_entity) == 0 { resize(&mut h.by_entity,len(&world.entities)); }
                if h.by_entity[cast<USize>(id.index)-1] == 0 { h.by_entity[cast<USize>(id.index)-1] = number; }
                if last[channel] == 0 { h.first[channel] = number; }
                else { h.instances[last[channel]-1].next = number; }
                last[channel] = number;
                push(&mut h.instances,item);
            }
        }
    }

    fn ak_script_context(scene: &AkScene, item: &AkScriptInstance, tick: U64, elapsed: F64, phase: U32) -> AkScriptContext {
        let mut c: AkScriptContext = zero<AkScriptContext>();
        let e: &AkEntity = &scene.world.entities[cast<USize>(item.id.index)-1];
        let b: AkBehaviour = e.behaviours[item.slot];
        let pos: AkWorldPosition = ak_ecs_position(e);
        c.phase = phase; c.type_id = b.type_id; c.entity = ak_script_ref(item.id);
        c.params = b.params; c.channel = b.channel; c.state = item.state;
        c.tick = tick; c.elapsed = elapsed;
        c.cell_x = pos.cell.x; c.cell_y = pos.cell.y; c.cell_z = pos.cell.z;
        c.position = ak_world_local_float(pos);
        c.rotation = e.transform.value.rotation; c.scale = e.transform.value.scale;
        if ak_ecs_row(&scene.world,b.target) != 0 {
            c.target = ak_script_ref(b.target);
            let other: AkWorldPosition = ak_ecs_position(&scene.world.entities[cast<USize>(b.target.index)-1]);
            c.target_delta = ak_world_relative(other,pos,1024.0);
        }
        let body: USize = ak_physics_body_slot(&scene.physics,item.id);
        if body < len(&scene.physics.bodies) { c.velocity = scene.physics.bodies[body].velocity; }
        return c;
    }

    fn ak_script_present(scene: &AkScene, item: &AkScriptInstance) -> Bool {
        if ak_ecs_row(&scene.world,item.id) == 0 { return false; }
        let e: &AkEntity = &scene.world.entities[cast<USize>(item.id.index)-1];
        return item.slot < len(&e.behaviours) && e.behaviours[item.slot].enabled && e.behaviours[item.slot].type_id == item.type_id;
    }

    fn ak_script_finite(state: Array<F64,16>) -> Bool {
        for j in 0..16 { if !is_finite(state[j]) { return false; } }
        return true;
    }

    fn ak_script_revision(bytes: &Buffer<U8>) -> U64 {
        if len(bytes) != 25 || bytes[24] != 10 || !ak_text_equal(slice(bytes,0,8),utf8_bytes("AKDLM 1 ")) { return 0; }
        let n: AkTextNumber = ak_text_number(slice(bytes,8,16),16);
        if !n.valid { return 0; }
        return n.value;
    }

    // Probe every active class, then migrate a private copy. No world writes or queued
    // callbacks can escape a rejected candidate. Earlier images close only after swap.
    fn ak_script_replace(h: &mut AkScriptHost, scene: &AkScene, tick: U64, elapsed: F64, manifest: &Buffer<U8>) -> I32 {
        let rev: U64 = ak_script_revision(manifest);
        if rev == 0 { return -20; }
        if rev == h.revision { h.rejected = 0; return 0; }
        h.rejected = rev;
        let mut staged: Buffer<AkScriptInstance> = buffer<AkScriptInstance>(len(&h.instances));
        for i in 0..len(&staged) { staged[i] = h.instances[i]; }
        unsafe {
            let lib: OsLibrary = ak_script_load(slice(&h.path,0,len(&h.path)),slice(manifest,8,16));
            if !os_library_is_open(&lib) { return -21; }
            let run: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ak_script_v1"));
            if run == zero<RawFnPtr>() { return -22; }
            for i in 0..len(&staged) {
                let mut query: AkScriptContext = zero<AkScriptContext>();
                query.type_id = staged[i].type_id;
                let code: I32 = ak_script_call(run,&mut query);
                if code != 0 || query.hooks == 0 || (query.hooks & ~U32(126)) != 0 { h.failed = i; return -23; }
                staged[i].hooks = query.hooks;
            }
            if h.revision != 0 {
                for i in 0..len(&staged) {
                    if !staged[i].started || (staged[i].hooks & U32(32)) == 0 || !ak_script_present(scene,&staged[i]) { continue; }
                    let mut c: AkScriptContext = ak_script_context(scene,&staged[i],tick,elapsed,5);
                    let status: I32 = ak_script_call(run,&mut c);
                    if status != 0 || !ak_script_finite(c.state) || c.output.flags != 0 || c.output.count != 0 || c.output.timer_mask != 0 {
                        h.failed = i;
                        if status != 0 { return status; }
                        return -24;
                    }
                    staged[i].state = c.state;
                }
                h.reloads = h.reloads+1;
            }
            let mut next: Buffer<AkScriptModule> = buffer<AkScriptModule>(0);
            let debug: RawFnPtr = os_library_procedure(&lib,utf8_bytes("ak_script_debug_v1"));
            push(&mut next,AkScriptModule(move lib,run,debug,rev));
            h.instances = move staged;
            h.images = move next;
        }
        h.revision = rev; h.rejected = 0;
        return 0;
    }

    fn ak_script_poll(h: &mut AkScriptHost, scene: &AkScene, tick: U64, elapsed: F64, force: Bool) -> I32 {
        if len(&h.instances) == 0 { return 0; }
        if len(&h.path) == 0 { h.reload_error = -25; return -25; }
        let now: U64 = os_monotonic_ns();
        if !force && now < h.poll_at { return h.reload_error; }
        h.poll_at = saturating_add(now,U64(250000000));
        let path: Slice<U8> = slice(&h.path,0,len(&h.path));
        let mut error_path: Buffer<U8> = ak_text_copy(path);
        ak_text_append(&mut error_path,utf8_bytes(".error"));
        let errors: OsRead = os_file_read(slice(&error_path,0,len(&error_path)),32768);
        h.diagnostics = move errors.bytes;
        let file: OsRead = os_file_read(path,64);
        if file.status != 0 { h.reload_error = -26; return -26; }
        let rev: U64 = ak_script_revision(&file.bytes);
        if !force && rev != 0 && rev == h.rejected { return h.reload_error; }
        h.reload_error = ak_script_replace(h,scene,tick,elapsed,&file.bytes);
        return h.reload_error;
    }

    fn ak_script_source(h: &AkScriptHost, i: USize, phase: U32) -> Buffer<U8> {
        let mut text: Buffer<U8> = buffer<U8>(0);
        if i >= len(&h.instances) || len(&h.images) == 0 { return move text; }
        let source: AkScriptOrigin = ak_script_origin(&h.images[0],h.instances[i].type_id,phase);
        if source.length != 0 {
            ak_text_append(&mut text,slice(&source.file,0,source.length));
            push(&mut text,U8(58)); ak_text_unsigned(&mut text,cast<U64>(source.line));
        }
        return move text;
    }

    fn ak_script_reason(code: I32) -> Utf8 {
        if code == -2 { return "DLM callback trapped"; }
        if code == -20 { return "Invalid AKDLM manifest"; }
        if code == -21 { return "Cannot load DLM image"; }
        if code == -22 { return "Missing script entry"; }
        if code == -23 { return "Missing component or ABI mismatch"; }
        if code == -24 { return "Reload must only migrate finite state"; }
        if code == -25 { return "Select a trusted module with --scripts <file.akdlm>"; }
        if code == -26 { return "Cannot read AKDLM manifest"; }
        if code == -27 { return "Invalid component output"; }
        if code == -28 { return "Script event budget exceeded"; }
        if code == -29 { return "Incompatible physics body"; }
        if code == -80 { return "NavMesh exceeds the bake budget. Increase cell size or reduce surface area"; }
        if code == -81 { return "Invalid behavior tree or navigation surface attached to an agent"; }
        if code == -82 { return "An AI agent cannot drive a static body"; }
        if code == -83 { return "AI simulation failed"; }
        return "DLM script failure";
    }
}
