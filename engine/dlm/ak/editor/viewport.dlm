module ak.editor.viewport
import ak.editor.asset_jobs
import ak.editor.texgen_preview
import ak.editor.texgen_library
import ak.editor.canvas
import ak.editor.commands
import ak.editor.colliders
import ak.editor.contacts

native {
    record AkViewStamp repr(C) {
        solo: USize; query: U64;
        valid: Bool; mode: U32; revision: U64; generation: U64; time: F64;
        view: AkView; selected: AkEntityId; colliders: Bool; skeleton: Bool; grid: Bool; gizmos: Bool; flags: U32; game: Bool;
    }
    record AkViewHit repr(C) { x: I32; y: I32; id: U32; }
    record AkViewport repr(C) {
        region: AkRect; markers: Buffer<AkViewHit>; hit: AkViewHit;
        graphics: AkGraphics; policy: AkGpuPolicy;
        frame: AkFrameBuffer; pass_: AkRasterPass;
        mode: U32; gpu: AkViewGpu; active: Bool; renders: U64; stamp: AkViewStamp;
        preview: AkFrameBuffer; reduced: AkRasterPass; scaled: Bool; reported: U32; fallback: Buffer<U8>;
        detail_at: U64; resize_at: U64; detail: Bool; passes: U32;
        lighting: Buffer<Resource<AkBootThread,ak_boot_drop>>; volume: AkVolumeQueue;
        tex_jobs: Buffer<Resource<AkBootThread,ak_boot_drop>>;
        tex_assets: Buffer<Resource<AkBootThread,ak_boot_drop>>;
        background: Bool; first_submit: Bool; startup: Buffer<Resource<AkBootThread,ak_boot_drop>>;
        boot_preview: AkViewStamp;
    }

    fn ak_view_light_ready(target: &mut AkViewport) -> Bool {
        if len(&target.lighting) == 0 { return false; }
        unsafe {
            let thread: &mut AkBootThread = resource_get_mut(&mut target.lighting[0]);
            if !ak_boot_poll(thread) { return false; }
            let work: AkBootWork = ak_boot_result(thread);
            let data_: AkVolumeInput = move work.lighting[0];
            target.volume.timing = work.timing;
            push(&mut target.volume.ready,move data_.g);
        }
        resize(&mut target.lighting,0);
        target.volume.pending = false;
        target.stamp.valid = false;
        return true;
    }

    fn ak_view_starting(target: &AkViewport) -> Bool {
        return target.first_submit || len(&target.startup) != 0;
    }

    fn ak_view_fallback(target: &AkViewport) -> Bool {
        return (target.mode == 1 || target.mode == 2) && target.gpu.disabled && !target.active &&
            !target.pass_.orthographic && !ak_view_starting(target);
    }

    fn ak_view_log_failure(prefix: Utf8, status: AkVkStatus) -> Unit {
        let mut line: Buffer<U8> = ak_text_copy(utf8_bytes(prefix));
        ak_text_append(&mut line,utf8_bytes(status.operation));
        ak_text_append(&mut line,utf8_bytes(" ("));
        ak_text_signed(&mut line,cast<I64>(status.result));
        ak_text_append(&mut line,utf8_bytes(")\n"));
        os_console(slice(&line,0,len(&line)),true);
    }

    fn ak_view_graphics(target: &mut AkViewport, g: AkGraphics, policy: AkGpuPolicy) -> Unit {
        if target.first_submit { return; }
        let last: AkGpuPolicy = target.policy;
        target.policy = policy;
        if ak_graphics_same(&target.graphics,&g) { return; }
        target.stamp.valid = false;
        target.detail_at = 0;
        target.frame.akari.history.frame = 0;
        target.frame.film.clock.history.frame = 0;
        target.preview.akari.history.frame = 0;
        target.preview.film.clock.history.frame = 0;
        // Only allocation or pipeline layout changes require a new frame.
        // Light lists, probe budgets and draw flags are packed per draw.
        let rebuild: Bool = last.virtual_mode != policy.virtual_mode || last.bc3 != policy.bc3 || last.texture_mb != policy.texture_mb ||
            last.upload_kb != policy.upload_kb || last.shadow_pages != policy.shadow_pages || last.no_shadows != policy.no_shadows ||
            (last.rays == 0) != (policy.rays == 0) || (last.rays & 4) != (policy.rays & 4) ||
            (last.rays & 1) != (policy.rays & 1) || (last.forward_plus != policy.forward_plus && (policy.rays & 1) != 0);
        target.graphics = g;
        let mut reopen: Bool = target.gpu.disabled && rebuild;
        if len(&target.gpu.live) != 0 {
            unsafe {
                let session: &mut AkViewSession = resource_get_mut(&mut target.gpu.live[0]);
                let host: &AkVkWindow = resource_get(&session.host[0]);
                let device: &AkVkDevice = resource_get(&host.device);
                target.gpu.rt_enabled = device.rt.enabled && policy.rays != 0;
                if policy.rays != 0 && device.rt.requested != policy.rays &&
                    (!device.rt.enabled || ((policy.rays & 4) != 0 && !target.gpu.gi_supported)) { reopen = true; }
                else if rebuild {
                    ak_screen_detach(&session.screens,session.device,session.idle);
                    session.frames = buffer<Resource<AkVkDeferredFrame,ak_vk_deferred_finish>>(0);
                }
                else if len(&session.frames) != 0 {
                    let state: &mut AkVkDeferredFrame = resource_get_mut(&mut session.frames[0]);
                    state.akari.history.frame = 0;
                    state.post.clock.history.frame = 0;
                    state.indirect.clock.age = 0;
                    if last.target_ns != policy.target_ns {
                        state.quality = zero<AkVkQuality>();
                        state.quality.target = policy.target_ns;
                    }
                    if last.probes != policy.probes || last.probe_spacing != policy.probe_spacing ||
                        last.raw_probes != policy.raw_probes { state.probes.cache = zero<AkProbeCache>(); }
                }
            }
        }
        if reopen {
            let builds: U64 = target.gpu.builds;
            let native_: Array<USize,5> = target.gpu.native_;
            target.gpu = zero<AkViewGpu>(); target.gpu.builds = builds; target.gpu.native_ = native_; target.reported = 0;
            resize(&mut target.fallback,0);
        }
    }

    fn ak_view_navigating(app: &AkEditor) -> Bool {
        return app.drag.id.index == 0 && (app.drag.button == 2 || app.drag.button == 3 ||
            (app.drag.button == 1 && (app.drag.axis == 10 || app.drag.axis == 11)));
    }

    fn ak_view_stamp(app: &AkEditor, mode: U32) -> AkViewStamp {
        // Orbit and pan are fully described by the view. A transform or property
        // drag can mutate the scene before its revision changes on release.
        let eligible: Bool = mode != 0 && !app.play.active && app.media.panel == 0 && (app.drag.button == 0 || ak_view_navigating(app));
        let mut solo: USize = 0;
        if app.sky_panel && app.sky_page != 0 { solo = app.fx_solo+256; }
        let mut query: U64 = 0;
        if app.play.panel && app.query.open { query = app.query.revision; }
        if app.grade.open { solo = solo+1024; }
        return AkViewStamp(solo,query,eligible,mode,app.doc.live.revision,app.doc.library.generation,app.doc.library.canvas_time,
            app.view,app.doc.live.selected,app.colliders,app.skeleton,!app.desk.no_grid,!app.desk.no_gizmos,app.desk.gizmo_flags,app.desk.game);
    }

    fn ak_view_same(a: AkViewStamp, b: AkViewStamp) -> Bool {
        if !a.valid || !b.valid || a.solo != b.solo || a.query != b.query || a.mode != b.mode || a.revision != b.revision || a.generation != b.generation ||
            a.time != b.time || a.selected.index != b.selected.index || a.selected.generation != b.selected.generation ||
            a.colliders != b.colliders || a.skeleton != b.skeleton || a.grid != b.grid || a.gizmos != b.gizmos || a.flags != b.flags || a.game != b.game { return false; }
        let p: AkView = a.view;
        let q: AkView = b.view;
        if ak_view_matched(p) != ak_view_matched(q) { return false; }
        return p.yaw == q.yaw && p.pitch == q.pitch && p.distance == q.distance && p.aspect == q.aspect &&
            p.ortho == q.ortho && p.local == q.local && p.snap == q.snap && p.tool == q.tool &&
            ak_world_cells_equal(p.focus.cell,q.focus.cell) && p.focus.x == q.focus.x && p.focus.y == q.focus.y && p.focus.z == q.focus.z;
    }

    fn ak_view_mix(a: U32, b: U32, t: U32) -> U32 {
        let inv: U32 = 256-t;
        let rb: U32 = ((a & 0x00ff00ff)*inv+(b & 0x00ff00ff)*t+0x00800080) >> 8;
        let g: U32 = ((a & 0x0000ff00)*inv+(b & 0x0000ff00)*t+0x00008000) >> 8;
        return U32(0xff000000) | (rb & 0x00ff00ff) | (g & 0x0000ff00);
    }

    // Center-aligned color reconstruction. Never interpolate entity indices.
    fn ak_view_expand(dst: &mut AkFrameBuffer, ids: &mut Buffer<U32>, src: &AkFrameBuffer, reduced: &AkRasterPass) -> Unit {
        let w: USize = dst.width;
        let h: USize = dst.height;
        let sw: USize = src.width;
        let sh: USize = src.height;
        resize(ids,w*h);
        for y in 0..h {
            let v: USize = (2*y+1)*128*sh/h;
            let py: USize = saturating_sub(v,USize(128));
            let fy: U32 = cast<U32>(py%256);
            let top: USize = (py/256)*sw;
            let mut bottom: USize = top+sw;
            if bottom >= sw*sh { bottom = top; }
            for x in 0..w {
                let u: USize = (2*x+1)*128*sw/w;
                let px: USize = saturating_sub(u,USize(128));
                let fx: U32 = cast<U32>(px%256);
                let a: USize = px/256;
                let mut b: USize = a+1;
                if b >= sw { b = a; }
                let near_: U32 = ak_view_mix(src.pixels[top+a],src.pixels[top+b],fx);
                let far_: U32 = ak_view_mix(src.pixels[bottom+a],src.pixels[bottom+b],fx);
                dst.pixels[y*w+x] = ak_view_mix(near_,far_,fy);
                (*ids)[y*w+x] = reduced.ids[(v/256)*sw+u/256];
            }
        }
    }

    fn ak_view_cpu(target: &mut AkViewport, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> Bool {
        let w: USize = target.frame.width;
        let h: USize = target.frame.height;
        target.frame.paint.active = false;
        resize(&mut target.frame.paint.rows,0);
        let mut budget: USize = w*h;
        let mut preview: Bool = ak_view_starting(&*target);
        // Keep the shared TreeGen LOD after GPU failure. Full CPU shading
        // otherwise submits every plant at LOD0 on each Game tick.
        if target.background && ak_view_fallback(&*target) {
            for k in 0..len(&library.meshes) {
                if library.meshes[k].canopy.key != 0 && len(&library.meshes[k].levels) != 0 { preview = true; break; }
            }
        }
        if preview {
            if budget > 131072 { budget = 131072; }
        } else if (target.mode == 1 || target.background) && !camera.canvas {
            let sky: Bool = world.weather.enabled && !target.pass_.orthographic;
            if sky || world.post.enabled {
                budget = 65536;
                if world.post.enabled || (sky && world.weather.water) { budget = 32768; }
                if world.post.enabled && sky { budget = 20480; }
            } else {
                for i in 0..len(&world.order) {
                    if world.entities[cast<USize>(world.order[i])-1].terrain.cells != 0 { budget = 262144; break; }
                }
            }
        }
        if !preview && target.detail { budget = budget*4; }
        if budget >= w*h {
            ak_raster_scene_layers(&mut target.frame,world,camera,library,&mut target.pass_,!preview);
            return true;
        }
        let factor: F32 = sqrt(cast<F32>(budget)/cast<F32>(w*h));
        let sw: USize = cast<USize>(floor(ak_geo_max_scalar(1.0,cast<F32>(w)*factor)));
        let sh: USize = cast<USize>(floor(ak_geo_max_scalar(1.0,cast<F32>(h)*factor)));
        // The first GPU submission clears the output and its IDs, but the
        // reduced CPU image is still intact, without the grid or gizmos.
        if !preview || !target.boot_preview.valid || target.preview.width != sw || target.preview.height != sh ||
            len(&target.reduced.ids) != sw*sh || len(&target.preview.pixels) != sw*sh {
            if !ak_frame_resize(&mut target.preview,sw,sh) { return false; }
            target.reduced.orthographic = target.pass_.orthographic;
            target.reduced.picking = true;
            target.preview.perf = target.frame.perf;
            ak_raster_scene_layers(&mut target.preview,world,camera,library,&mut target.reduced,!preview);
            target.frame.perf = target.preview.perf;
        }
        ak_view_expand(&mut target.frame,&mut target.pass_.ids,&target.preview,&target.reduced);
        target.scaled = true;
        if !preview && !target.detail && len(&library.workers.pool) != 0 && library.workers.lanes > 1 {
            target.detail_at = saturating_add(os_monotonic_ns(),U64(220000000));
        }
        return true;
    }

    fn ak_view_boot_poll(target: &mut AkViewport) -> Bool {
        if len(&target.startup) == 0 { return false; }
        unsafe {
            if !ak_boot_poll(resource_get_mut(&mut target.startup[0])) { return false; }
        }
        target.boot_preview = target.stamp;
        target.stamp.valid = false;
        return true;
    }

    unsafe fn ak_view_boot(target: &mut AkViewport, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> AkVkStatus {
        let size: VkExtent2D = VkExtent2D(cast<U32>(target.frame.width),cast<U32>(target.frame.height));
        if len(&target.startup) != 0 {
            if resource_get(&target.startup[0]).token != 0 { return AkVkStatus(1,"Vulkan starting"); }
            let work: AkBootWork = ak_boot_result(resource_get_mut(&mut target.startup[0]));
            resize(&mut target.startup,0);
            let result: AkVkStatus = ak_boot_adopt(&mut target.gpu,move work,size,camera.reversed_z,world.post,library,&target.graphics);
            if result.result != 4 { return result; }
        }
        let status: AkVkStatus = ak_boot_start(&mut target.startup,target.gpu.native_,size,camera.reversed_z,target.mode == 2,
            world,library,target.graphics);
        if status.result != 0 { return status; }
        return AkVkStatus(1,"Vulkan starting");
    }

    fn ak_view_scene(target: &mut AkViewport, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary, pick: Bool) -> Bool {
        target.active = false;
        target.scaled = false;
        target.gpu.refine = false;
        target.pass_.picking = true;
        if target.first_submit { return ak_view_cpu(target,world,camera,library); }
        if !target.pass_.orthographic && (target.mode == 1 || target.mode == 2) && !target.gpu.disabled {
            unsafe {
                let mut result: AkVkStatus = ak_vk_ok();
                let starting: Bool = target.background && target.gpu.native_[0] != 0 && len(&target.gpu.live) == 0;
                if starting {
                    result = ak_view_boot(target,world,camera,library);
                    if result.result == 1 { return ak_view_cpu(target,world,camera,library); }
                }
                if result.result == 0 {
                    result = ak_view_gpu_render(&mut target.gpu,&mut target.frame,&mut target.pass_.ids,
                        world,camera,library,pick,target.mode == 2,&mut target.volume);
                    if len(&target.volume.request) != 0 {
                        if result.result == 0 {
                            ak_volume_launch(&mut target.volume,&mut target.lighting);
                            if target.volume.disabled { target.gpu.refine = true; }
                        } else {
                            resize(&mut target.volume.request,0);
                            target.volume.pending = false;
                        }
                    }
                }
                // Drivers can defer shader compilation until first use. Keep the
                // CPU canvas and its picking buffer live until the fence signals.
                if result.result == 0 && starting {
                    target.first_submit = true;
                    target.gpu.refine = false;
                    return ak_view_cpu(target,world,camera,library);
                }
                if result.result == 0 { target.active = true; return true; }
                target.gpu.failure = result;
                target.gpu.live = buffer<Resource<AkViewSession,ak_view_finish>>(0);
                target.gpu.disabled = true;
                ak_view_log_failure("Vulkan viewport unavailable: ",result);
                if target.mode == 2 { return false; }
            }
        }
        return ak_view_cpu(target,world,camera,library);
    }

    fn ak_grid_edge(value: F32, spacing: F32) -> F32 {
        return abs(value-floor(value/spacing+0.5)*spacing);
    }

    record AkGridRow repr(C) { x: F32; z: F32; dx: F32; dz: F32; wx: F32; wz: F32; opacity: F32; }

    fn ak_view_border(ids: &Buffer<U32>, i: USize, w: USize, x: USize, id: U32) -> Bool guarantees(ThreadSafe) {
        return x == 0 || x+1 == w || i < w || i+w >= len(ids) ||
            (*ids)[i-1] != id || (*ids)[i+1] != id || (*ids)[i-w] != id || (*ids)[i+w] != id;
    }

    fn ak_grid_pixel(i: USize, rows: &Buffer<AkGridRow>, colors: &Buffer<U32>, ids: &Buffer<U32>, w: USize,
        spacing: F32, selected: U32) -> U32 guarantees(ThreadSafe) {
        let pixel: U32 = colors[i];
        let id: U32 = ids[i];
        if id != 0 {
            if id == selected && ak_view_border(ids,i,w,i%w,id) { return 0xff66f6d2; }
            return pixel;
        }
        let row: AkGridRow = rows[i/w];
        if row.opacity == 0.0 { return pixel; }
        let t: F32 = cast<F32>(i%w)+0.5-cast<F32>(w)*0.5;
        let x: F32 = row.x+t*row.dx;
        let z: F32 = row.z+t*row.dz;
        let major: F32 = spacing*4.0;
        let mut color: U32 = 0xff30445a;
        let dist_x: F32 = ak_grid_edge(x,spacing);
        let dist_z: F32 = ak_grid_edge(z,spacing);
        if dist_x > row.wx*2.0 && dist_z > row.wz*2.0 { return pixel; }
        if abs(x) <= row.wx*2.0 { color = 0xff386fa9; }
        else if abs(z) <= row.wz*2.0 { color = 0xff995363; }
        else if ak_grid_edge(x,major) <= row.wx*2.0 || ak_grid_edge(z,major) <= row.wz*2.0 { color = 0xff38495a; }
        let intensity: F32 = ak_math_saturate(1.0-0.5*ak_geo_min_scalar(dist_x/row.wx,dist_z/row.wz));
        let alpha: U32 = cast<U32>(floor(row.opacity*intensity*255.0+0.5));
        return ak_ui_blend(pixel,color,alpha);
    }

    fn ak_view_grid(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, view: AkView, camera: AkRasterCamera) -> Unit {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_view_grid_jobs(frame,pass_,view,camera,&serial);
    }

    fn ak_view_grid_jobs(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, view: AkView, camera: AkRasterCamera, workers: &AkFrameWorkers) -> Unit {
        ak_view_grid_selection(frame,pass_,view,camera,workers,0);
    }

    fn ak_view_grid_selection(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, view: AkView, camera: AkRasterCamera,
        workers: &AkFrameWorkers, selected: U32) -> Unit {
        let q: AkQuat = ak_view_rotation(view);
        let right: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0));
        let up: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let front: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let height: F32 = cast<F32>(frame.height);
        let mut spacing: F32 = 0.015625;
        let units: F32 = ak_view_units(view,height);
        while spacing < 24.0*units { spacing = spacing*2.0; }
        let mut origin: AkVec3 = ak_world_relative(camera.position,view.focus,1024.0);
        origin.x = origin.x+cast<F32>(view.focus.x);
        origin.z = origin.z+cast<F32>(view.focus.z);
        let mut rows: Buffer<AkGridRow> = buffer<AkGridRow>(frame.height);
        resize(&mut rows,frame.height);
        for row in 0..frame.height {
            let fy: F32 = (1.0-(cast<F32>(row)+0.5)*2.0/height)*camera.tangent_y;
            let mut center: AkVec3 = ak_geo_add(origin,ak_geo_scale(up,fy));
            let mut step: F32 = units;
            let mut vertical: F32 = step;
            if !view.ortho {
                let ray: AkVec3 = ak_geo_add(front,ak_geo_scale(up,fy));
                if abs(ray.y) < 0.00001 || abs(origin.y) < 0.00001 { continue; }
                let depth: F32 = -origin.y/ray.y;
                if depth < camera.near || depth > camera.far || depth > 7.0*view.distance { continue; }
                center = ak_geo_add(origin,ak_geo_scale(ray,depth));
                step = depth*2.0*camera.tangent_y/height;
                vertical = ak_geo_min_scalar(step/abs(ray.y),spacing*0.2);
            }
            let opacity: F32 = ak_math_saturate((spacing*0.18-vertical)/(spacing*0.14));
            if opacity == 0.0 { continue; }
            let dx: F32 = right.x*step;
            let dz: F32 = right.z*step;
            let wx: F32 = 0.55*(abs(dx)+abs(right.z)*vertical);
            let wz: F32 = 0.55*(abs(dz)+abs(right.x)*vertical);
            rows[row] = AkGridRow(center.x,center.z,dx,dz,wx,wz,opacity);
        }
        let count: USize = len(&frame.pixels);
        if count >= 131072 && len(&workers.pool) != 0 {
            let grain: USize = ak_jobs_grain(workers,count,1024);
            let result: Buffer<U32> = parallel_map(&workers.pool[0],0,count,grain,ak_grid_pixel,
                &rows,&frame.pixels,&pass_.ids,frame.width,spacing,selected);
            frame.pixels = move result;
        } else {
            for i in 0..count {
                let pixel: U32 = ak_grid_pixel(i,&rows,&frame.pixels,&pass_.ids,frame.width,spacing,selected);
                frame.pixels[i] = pixel;
            }
        }
    }

    fn ak_view_outline(frame: &mut AkFrameBuffer, pass_: &AkRasterPass, id: U32) -> Unit {
        if id == 0 { return; }
        let w: USize = frame.width;
        for y in 0..frame.height {
            for x in 0..w {
                let i: USize = y*w+x;
                if pass_.ids[i] != id { continue; }
                if ak_view_border(&pass_.ids,i,w,x,id) {
                    frame.pixels[i] = 0xff66f6d2;
                }
            }
        }
    }

    fn ak_view_direct(target: &AkViewport) -> Bool {
        return target.active && target.gpu.native_[0] != 0;
    }

    // Marker hits are independent of the scene ID image. Both rendering paths
    // use paint order so overlapping icons select the same object.
    fn ak_marker_index(target: &AkViewport, x: I32, y: I32) -> U32 {
        for j in 0..len(&target.markers) {
            let b: AkViewHit = target.markers[len(&target.markers)-1-j];
            if x >= b.x-10 && x <= b.x+10 && y >= b.y-10 && y <= b.y+10 { return b.id; }
        }
        return 0;
    }

    fn ak_view_index(target: &AkViewport, x: I32, y: I32) -> U32 {
        if x < 0 || y < 0 || cast<USize>(x) >= target.frame.width || cast<USize>(y) >= target.frame.height { return 0; }
        let marker: U32 = ak_marker_index(target,x,y);
        if marker != 0 { return marker; }
        if ak_view_direct(target) {
            if target.hit.x == x && target.hit.y == y { return target.hit.id; }
            return 0;
        }
        let i: USize = cast<USize>(y)*target.frame.width+cast<USize>(x);
        if i >= len(&target.pass_.ids) { return 0; }
        return target.pass_.ids[i];
    }

    fn ak_marker_kind(d: &AkDesk, e: &AkEntity) -> U32 {
        if e.widget.kind != 0 || !ak_life_known(e) { return 8; }
        // A renderer or sprite can back an emitter. Never substitute a mesh
        // icon when the user explicitly hides the particle layer.
        if e.emitter.mode != 0 && ak_gizmo_visible(d,0) { return 0; }
        if (e.components & 4) != 0 && ak_gizmo_visible(d,1) { return 1; }
        if (e.components & 8) != 0 && ak_gizmo_visible(d,2) { return 2; }
        if len(&e.clip) != 0 && ak_gizmo_visible(d,3) { return 3; }
        if e.decal.kind != 0 && ak_gizmo_visible(d,4) { return 4; }
        if e.emitter.mode != 0 || e.decal.kind != 0 || len(&e.clip) != 0 || (e.components & 12) != 0 { return 8; }
        let mut kind: U32 = 5;
        if (e.components & 64) != 0 { kind = 7; }
        else if (e.components & 16) != 0 { kind = 6; }
        if ak_gizmo_visible(d,kind) { return kind; }
        return 8;
    }

    fn ak_view_marker(target: &mut AkViewport, entity: &AkEntity, id: U32, p: AkViewPoint, selected: Bool, kind: U32) -> Unit {
        let x: I32 = cast<I32>(floor(p.x+0.5));
        let y: I32 = cast<I32>(floor(p.y+0.5));
        if selected { ak_rect(&mut target.frame,AkRect(x-11,y-11,23,23),0xff66f6d2); }
        ak_rect(&mut target.frame,AkRect(x-10,y-10,21,21),0xff101924);
        push(&mut target.markers,AkViewHit(x,y,id));
        if kind == 0 {
            let color: U32 = 0xffffa954;
            ak_rect(&mut target.frame,AkRect(x-3,y+4,7,3),color);
            ak_line(&mut target.frame,p.x-2.0,p.y+2.0,p.x-5.0,p.y-2.0,color);
            ak_line(&mut target.frame,p.x+2.0,p.y+2.0,p.x+5.0,p.y-2.0,color);
            ak_rect(&mut target.frame,AkRect(x-7,y-6,3,3),0xffffd681);
            ak_rect(&mut target.frame,AkRect(x-1,y-8,3,3),0xffffedac);
            ak_rect(&mut target.frame,AkRect(x-1,y-3,3,4),color);
            ak_rect(&mut target.frame,AkRect(x+5,y-5,3,3),0xffffd681);
        } else if kind == 1 {
            ak_rect(&mut target.frame,AkRect(x-7,y-4,9,9),0xff8ac8ff);
            for j in 0..5 {
                let h: I32 = cast<I32>(j);
                ak_rect(&mut target.frame,AkRect(x+3+h,y-h,1,1+2*h),0xff8ac8ff);
            }
            if entity.camera.primary { ak_rect(&mut target.frame,AkRect(x-7,y+7,15,2),0xff66f6d2); }
        } else if kind == 2 {
            for j in 0..8 {
                let angle: F32 = cast<F32>(j)*0.7853981634;
                let u: F32 = cos(angle);
                let v: F32 = sin(angle);
                ak_line(&mut target.frame,p.x+u*5.0,p.y+v*5.0,p.x+u*8.0,p.y+v*8.0,0xffffc958);
            }
            ak_rect(&mut target.frame,AkRect(x-2,y-2,5,5),0xffffd477);
        } else if kind == 3 {
            ak_rect(&mut target.frame,AkRect(x-7,y-2,4,5),0xff91e4bf);
            for j in 0..5 {
                let h: I32 = cast<I32>(j);
                ak_rect(&mut target.frame,AkRect(x-4+h,y-2-h,1,5+2*h),0xff91e4bf);
                ak_rect(&mut target.frame,AkRect(x+6-h/3,y-h,2,1),0xff91e4bf);
                ak_rect(&mut target.frame,AkRect(x+6-h/3,y+h,2,1),0xff91e4bf);
            }
        } else if kind == 4 || kind == 6 || kind == 7 {
            let mut color: U32 = 0xff70d7cf;
            if kind == 4 { color = 0xffc7a6ff; }
            if kind == 7 { color = 0xffffa1bf; }
            ak_rect(&mut target.frame,AkRect(x-6,y-6,13,13),color);
            ak_rect(&mut target.frame,AkRect(x-4,y-4,9,9),0xff101924);
            if kind == 7 {
                ak_line(&mut target.frame,p.x-4.0,p.y+3.0,p.x+1.0,p.y-2.0,color);
                ak_line(&mut target.frame,p.x+1.0,p.y-2.0,p.x+4.0,p.y+1.0,color);
            } else if kind == 4 {
                ak_line(&mut target.frame,p.x-3.0,p.y+3.0,p.x+3.0,p.y-3.0,color);
            } else { ak_rect(&mut target.frame,AkRect(x-1,y-1,3,3),color); }
        } else {
            ak_line(&mut target.frame,p.x-6.0,p.y,p.x+6.0,p.y,0xffc7d7e8);
            ak_line(&mut target.frame,p.x,p.y-6.0,p.x,p.y+6.0,0xffc7d7e8);
        }
    }

    fn ak_view_axes(frame: &mut AkFrameBuffer, view: AkView, e: &AkEntity, point: AkViewPoint, drag: AkDrag) -> Unit {
        let colors: Array<U32,3> = array<Array<U32,3>>(0xffff706a,0xff87e888,0xff68aeff);
        if view.tool == 18 {
            for i in 0..3 {
                let a: AkHandle = ak_view_handle(view,e,(i+1)%3,point,cast<F32>(frame.height));
                let b: AkHandle = ak_view_handle(view,e,(i+2)%3,point,cast<F32>(frame.height));
                if ak_plane_coords(a,b,0.0,0.0).z == 0.0 { continue; }
                let mut color: U32 = colors[i];
                if drag.button == 1 && drag.plane == i+1 { color = 0xffffe578; }
                for j in 0..19 {
                    let k: F32 = cast<F32>(j)+14.0;
                    let x: F32 = point.x+a.x*k; let y: F32 = point.y+a.y*k;
                    let mut paint: U32 = color;
                    if j != 0 && j != 18 { paint = U32(0xff000000) | ((color & U32(0x00fefefe)) >> 1); }
                    ak_line(frame,x+14.0*b.x,y+14.0*b.y,x+32.0*b.x,y+32.0*b.y,paint);
                }
                for j in 0..2 {
                    let k: F32 = 14.0+18.0*cast<F32>(j);
                    let x: F32 = point.x+b.x*k; let y: F32 = point.y+b.y*k;
                    ak_line(frame,x+14.0*a.x,y+14.0*a.y,x+32.0*a.x,y+32.0*a.y,color);
                }
            }
        }
        for axis in 0..3 {
            let h: AkHandle = ak_view_handle(view,e,axis,point,cast<F32>(frame.height));
            if h.units == 0.0 { continue; }
            let mut color: U32 = colors[axis];
            if drag.button == 1 && drag.axis == axis { color = 0xffffe578; }
            if view.tool == 19 {
                let b: AkVec3 = ak_ring_basis(view,h);
                let mut a: AkVec3 = ak_ring_point(b,0);
                for i in 1..65 {
                    let p: AkVec3 = ak_ring_point(b,i);
                    ak_line(frame,point.x+a.x,point.y+a.y,point.x+p.x,point.y+p.y,color);
                    ak_line(frame,point.x+a.x+1.0,point.y+a.y,point.x+p.x+1.0,point.y+p.y,color);
                    a = p;
                }
                continue;
            }
            let x: F32 = point.x+68.0*h.x;
            let y: F32 = point.y+68.0*h.y;
            ak_line(frame,point.x,point.y,x,y,color);
            ak_line(frame,point.x+h.y,point.y-h.x,x+h.y,y-h.x,color);
            if view.tool == 20 { ak_rect(frame,AkRect(cast<I32>(floor(x+0.5))-4,cast<I32>(floor(y+0.5))-4,9,9),color); }
            else {
                for j in 0..10 {
                    let t: F32 = cast<F32>(j);
                    let u: F32 = x-h.x*t;
                    let v: F32 = y-h.y*t;
                    ak_line(frame,u-h.y*t*0.45,v+h.x*t*0.45,u+h.y*t*0.45,v-h.x*t*0.45,color);
                }
            }
        }
        if view.tool == 20 {
            let mut tint: U32 = 0xffe6ebf0;
            if drag.button == 1 && drag.axis == 3 { tint = 0xffffe578; }
            ak_rect(frame,AkRect(cast<I32>(floor(point.x+0.5))-7,cast<I32>(floor(point.y+0.5))-7,15,15),tint);
        }
        ak_rect(frame,AkRect(cast<I32>(floor(point.x+0.5))-2,cast<I32>(floor(point.y+0.5))-2,5,5),0xfff8fbff);
    }

    fn ak_view_skeleton(frame: &mut AkFrameBuffer, doc: &AkDocument, camera: AkRasterCamera, ortho: Bool) -> Unit {
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        let mesh: USize = ak_edit_mesh(doc,slot);
        if mesh == 0 { return; }
        let entity: &AkEntity = &doc.live.scene.world.entities[slot];
        let rig: &AkRig = &doc.library.meshes[mesh].rig;
        if entity.emitter.mode != 0 || len(&rig.bones) == 0 { return; }
        let nodes: Buffer<AkMat4> = ak_pose_nodes(rig,entity.playback,doc.library.canvas_time);
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(len(&nodes));
        let mut parent: Buffer<USize> = buffer<USize>(len(&nodes));
        let mut joint: Buffer<U8> = buffer<U8>(len(&nodes));
        for i in 0..len(&rig.bones) { joint[rig.bones[i].node] = 1; }
        let mut transform: AkEulerTransform = entity.transform.value;
        transform.position = ak_world_relative(ak_ecs_position(entity),camera.position,1024.0);
        let root: AkMat4 = ak_transform_from_euler(transform);
        let wire: AkWireView = AkWireView(camera,ortho,0xff51f7ca);
        for i in 0..len(&rig.order) {
            let at: USize = rig.order[i];
            let next: USize = rig.nodes[at].parent;
            if next != 0 { parent[at] = parent[next-1]; }
            if joint[at] == 0 { continue; }
            let m: AkMat4 = nodes[at];
            let local: AkVec3 = AkVec3(m.values[12],m.values[13],m.values[14]);
            points[at] = ak_geo_transform_point(root,local);
            if parent[at] != 0 { ak_wire_segment(frame,wire,points[parent[at]-1],points[at]); }
            parent[at] = at+1;
        }
        let w: F32 = cast<F32>(frame.width)*0.5;
        let h: F32 = cast<F32>(frame.height)*0.5;
        for i in 0..len(&nodes) {
            if joint[i] == 0 { continue; }
            let p: AkVec3 = ak_geo_rotate(camera.view,points[i]);
            if !ak_geo_vec_finite(p) || p.z < camera.near || p.z > camera.far { continue; }
            let mut z: F32 = p.z;
            if ortho { z = 1.0; }
            let x: F32 = w*(1.0+p.x/(z*camera.tangent_x));
            let y: F32 = h*(1.0-p.y/(z*camera.tangent_y));
            if !(x >= 0.0 && y >= 0.0 && x < 2.0*w && y < 2.0*h) { continue; }
            let ix: I32 = cast<I32>(floor(x+0.5));
            let iy: I32 = cast<I32>(floor(y+0.5));
            ak_rect(frame,AkRect(ix-3,iy-3,7,7),0xff133044);
            ak_rect(frame,AkRect(ix-2,iy-2,5,5),0xfff9d580);
        }
    }

    fn ak_view_projector(frame: &mut AkFrameBuffer, camera: AkRasterCamera, ortho: Bool, e: &AkEntity) -> Unit {
        let c: AkVec3 = ak_world_relative(ak_ecs_position(e),camera.position,1024.0);
        let q: AkQuat = ak_transform_quat_from_euler(e.transform.value.rotation);
        let x: AkVec3 = ak_geo_rotate(q,AkVec3(1.0,0.0,0.0));
        let y: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,1.0,0.0));
        let z: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,1.0));
        let half: AkVec3 = ak_geo_scale(e.transform.value.scale,0.5);
        let mut wire: AkWireView = AkWireView(camera,ortho,0xff42aebc);
        ak_wire_box(frame,wire,AkPhysicsBox(c,x,y,z,half));
        wire.color = 0xfffcbe64;
        ak_wire_segment(frame,wire,ak_geo_add(c,ak_geo_scale(y,half.y)),ak_geo_subtract(c,ak_geo_scale(y,half.y)));
        if e.decal.kind == 2 || e.decal.kind == 3 {
            ak_wire_arc(frame,wire,c,ak_geo_scale(x,half.x),ak_geo_scale(z,half.z),32);
            if e.decal.kind == 3 { ak_wire_arc(frame,wire,c,ak_geo_scale(x,half.x*0.6),ak_geo_scale(z,half.z*0.6),32); }
        }
    }

    // Draw the authored spawn volume and initial velocity envelope, even
    // before a delayed burst starts. No particle simulation or scene edits.
    fn ak_view_emission(frame: &mut AkFrameBuffer, camera: AkRasterCamera, ortho: Bool, e: &AkEntity) -> Unit {
        let c: AkVec3 = ak_world_relative(ak_ecs_position(e),camera.position,1024.0);
        let flat: Bool = (e.components & U32(64)) != 0;
        let t: AkEulerTransform = e.transform.value;
        let mut q: AkQuat = ak_transform_quat_from_euler(t.rotation);
        if flat { q = ak_geo_axis_angle(AkVec3(0.0,1.0,0.0),t.rotation.y*0.01745329252); }
        let x: AkVec3 = ak_geo_rotate(q,AkVec3(t.scale.x,0.0,0.0));
        let mut y: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,t.scale.y,0.0));
        let mut z: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,t.scale.z));
        if flat { y = z; z = zero<AkVec3>(); }
        let mut wire: AkWireView = AkWireView(camera,ortho,0xff75e4eb);
        let size: AkVec3 = e.vfx.extent;
        if e.vfx.shape == 2 {
            ak_wire_box(frame,wire,AkPhysicsBox(c,x,y,z,size));
        } else if e.vfx.shape >= 3 {
            let a: AkVec3 = ak_geo_scale(x,size.x);
            let b: AkVec3 = ak_geo_scale(y,size.y);
            let d: AkVec3 = ak_geo_scale(z,size.z);
            if flat || e.vfx.shape == 3 { ak_wire_arc(frame,wire,c,a,b,32); }
            if !flat {
                ak_wire_arc(frame,wire,c,a,d,32);
                if e.vfx.shape == 3 { ak_wire_arc(frame,wire,c,b,d,32); }
            }
        }
        if e.emitter.speed <= 0.0 { return; }
        let reach: F32 = ak_math_clamp(e.emitter.speed*ak_geo_min_scalar(e.emitter.lifetime,0.35),0.25,3.0);
        let angle: F32 = e.emitter.spread*0.01745329252;
        wire.color = 0xffffce72;
        let tip: AkVec3 = ak_geo_add(c,ak_geo_scale(y,reach));
        ak_wire_segment(frame,wire,c,tip);
        if angle <= 0.0001 { return; }
        wire.color = 0xfff89b47;
        let center: AkVec3 = ak_geo_add(c,ak_geo_scale(y,reach*cos(angle)));
        let radius: F32 = reach*sin(angle);
        if !flat && radius > 0.0001 {
            ak_wire_arc(frame,wire,center,ak_geo_scale(x,radius),ak_geo_scale(z,radius),32);
        }
        let mut planes: USize = 2;
        if flat { planes = 1; }
        for j in 0..planes {
            let mut side: AkVec3 = x;
            if j != 0 { side = z; }
            let mut prior: AkVec3 = c;
            for k in 0..17 {
                let arc: F32 = (cast<F32>(k)*0.125-1.0)*angle;
                let next: AkVec3 = ak_geo_add(c,ak_geo_add(ak_geo_scale(y,reach*cos(arc)),ak_geo_scale(side,reach*sin(arc))));
                ak_wire_segment(frame,wire,prior,next);
                prior = next;
            }
            ak_wire_segment(frame,wire,prior,c);
        }
    }


    fn ak_view_render(target: &mut AkViewport, app: &AkEditor, width: USize, height: USize) -> Bool {
        return ak_view_layers(target,app,width,height,false);
    }

    fn ak_view_layers(target: &mut AkViewport, app: &AkEditor, width: USize, height: USize, batch: Bool) -> Bool {
        ak_view_light_ready(target);
        let stamp: AkViewStamp = ak_view_stamp(app,target.mode);
        let same: Bool = width == target.frame.width && height == target.frame.height && ak_view_same(stamp,target.stamp) &&
            (!ak_view_direct(&*target) || target.frame.paint.active == batch);
        let settle: Bool = same && target.detail_at != 0 && os_monotonic_ns() >= target.detail_at;
        if same && !target.gpu.refine && !settle { return true; }
        if !same { target.passes = 0; }
        else { target.passes = target.passes+1; }
        target.detail = settle;
        target.detail_at = 0;
        target.stamp.valid = false;
        if !ak_frame_resize(&mut target.frame,width,height) { return false; }
        target.frame.paint.active = batch;
        resize(&mut target.frame.paint.draws,0);
        let world: &AkWorld = &app.doc.live.scene.world;
        target.renders = target.renders+1;
        let game: Bool = app.desk.game && app.media.panel == 0;
        let mut camera: AkRasterCamera = ak_view_camera(app.view);
        target.pass_.orthographic = app.view.ortho;
        if game {
            camera = ak_shot_camera(world,width,height,!app.play.active || app.play.camera.reversed_z,app.doc.library.canvas_time);
            target.pass_.orthographic = camera.canvas;
        }
        resize(&mut target.markers,0);
        target.hit = zero<AkViewHit>();
        target.boot_preview.valid = target.scaled && len(&target.startup) != 0 && ak_view_same(stamp,target.boot_preview);
        let rendered: Bool = ak_view_scene(target,world,camera,&app.doc.library,!game);
        target.boot_preview.valid = false;
        if !rendered { return false; }
        target.stamp = stamp;
        if !stamp.valid { target.detail_at = 0; }
        if target.passes >= 4 { target.gpu.refine = false; }
        // Camera motion can leave valid but poorly converged FSR history.
        // Bound idle redraws by the view stamp, even after a long session.
        else if stamp.valid && target.active && ak_view_fsr_settle(&target.gpu) { target.gpu.refine = true; }
        if game || (app.sky_panel && app.sky_page != 0) { return true; }
        if app.media.panel == 5 && app.fx.tab == 0 { return true; }
        let selected: U32 = app.doc.live.selected.index;
        if !ak_view_direct(&*target) {
            if app.desk.no_grid { ak_view_outline(&mut target.frame,&target.pass_,selected); }
            else { ak_view_grid_selection(&mut target.frame,&target.pass_,app.view,camera,&app.doc.library.workers,selected); }
        }
        if app.desk.no_gizmos { return true; }
        if app.play.panel && app.query.open { ak_query_wire(&mut target.frame,app,camera); }
        if app.play.panel && app.arms.open && app.arms.page != 2 && !app.play.active && ak_ecs_row(world,app.doc.live.selected) != 0 {
            let e: &AkEntity = &world.entities[cast<USize>(selected)-1];
            if e.weapon.magazine != 0 {
                let axis: AkVec3 = ak_weapon_direction(e,zero<AkVec3>());
                let point: AkVec3 = ak_world_relative(ak_ecs_position(e),camera.position,1024.0);
                let muzzle: AkVec3 = ak_geo_add(point,ak_geo_scale(axis,e.weapon.muzzle));
                let end: AkVec3 = ak_geo_add(muzzle,ak_geo_scale(axis,ak_pc_min(e.weapon.range,50.0)));
                ak_wire_segment(&mut target.frame,AkWireView(camera,app.view.ortho,0xffefa942),muzzle,end);
            }
        }
        if app.play.active && app.play.panel && app.health.open && app.health.radial &&
            ak_ecs_row(world,app.doc.live.selected) != 0 && world.entities[cast<USize>(selected)-1].health.maximum > 0.0 {
            let mut sphere: AkPhysicsShape = zero<AkPhysicsShape>();
            sphere.a = ak_world_relative(ak_game_position(&app.doc.live.scene,app.doc.live.selected),camera.position,1024.0);
            sphere.radius = app.health.radius;
            ak_wire_round(&mut target.frame,AkWireView(camera,app.view.ortho,0xffedb770),sphere,ak_geo_quat_identity());
        }
        if app.play.active && app.play.panel && app.play.physics_panel.open { ak_contacts_wire(&mut target.frame,app,camera); }
        if app.colliders { ak_wire_colliders(&mut target.frame,app,camera); }
        let valid: Bool = ak_ecs_row(world,app.doc.live.selected) != 0;
        if valid && ak_gizmo_visible(&app.desk,0) && ak_gizmo_visible(&app.desk,10) {
            let e: &AkEntity = &world.entities[cast<USize>(selected)-1];
            if e.emitter.mode != 0 { ak_view_emission(&mut target.frame,camera,app.view.ortho,e); }
        }
        // Optional geometry centers go behind functional icons, including coincident emitters.
        for layer in 0..2 {
            if layer == 0 && !ak_gizmo_visible(&app.desk,6) && !ak_gizmo_visible(&app.desk,7) { continue; }
            for row in 0..len(&world.order) {
                let index: U32 = world.order[row];
                let e: &AkEntity = &world.entities[cast<USize>(index)-1];
                let kind: U32 = ak_marker_kind(&app.desk,e);
                if kind == 8 || ((kind >= 6) != (layer == 0)) { continue; }
                let p: AkViewPoint = ak_view_project(camera,app.view.ortho,cast<F32>(width),cast<F32>(height),ak_ecs_position(e));
                if p.visible { ak_view_marker(target,e,index,p,selected == index,kind); }
            }
        }
        if valid && world.entities[cast<USize>(selected)-1].widget.kind == 0 {
            if app.skeleton { ak_view_skeleton(&mut target.frame,&app.doc,camera,app.view.ortho); }
            let e: &AkEntity = &world.entities[cast<USize>(selected)-1];
            let p: AkViewPoint = ak_view_project(camera,app.view.ortho,cast<F32>(width),cast<F32>(height),ak_ecs_position(e));
            if app.media.panel == 5 && app.fx.tab == 1 && e.decal.kind != 0 && ak_gizmo_visible(&app.desk,4) {
                ak_view_projector(&mut target.frame,camera,app.view.ortho,e);
            } else if p.visible && ak_gizmo_visible(&app.desk,8) { ak_view_axes(&mut target.frame,app.view,e,p,app.drag); }
        }
        return true;
    }

    fn ak_view_press(app: &mut AkEditor, target: &AkViewport, x: I32, y: I32, button: U32) -> Unit {
        if button == 0 || button > 3 || x < 0 || y < 0 ||
            cast<USize>(x) >= target.frame.width || cast<USize>(y) >= target.frame.height { return; }
        ak_editor_reset_message(app);
        let width: I32 = cast<I32>(target.frame.width);
        if !app.play.active && button == 1 && width >= 310 && y >= cast<I32>(target.frame.height)-40 {
            let info: AkPreview = ak_view_preview(&app.doc);
            if info.skeleton || info.span > 0.0 {
                if x < 66 {
                    if info.skeleton { app.skeleton = !app.skeleton; }
                    else { app.doc.library.canvas_time = 0.0; }
                } else if x < 134 && info.clips > 1 {
                    let slot: USize = cast<USize>(app.doc.live.selected.index)-1;
                    let old: USize = cast<USize>(app.doc.live.scene.world.entities[slot].playback.clip)%info.clips;
                    let mut clip: USize = (old+1)%info.clips;
                    if x < 100 { clip = (old+info.clips-1)%info.clips; }
                    let mut name: Buffer<U8> = buffer<U8>(0);
                    ak_text_unsigned(&mut name,cast<U64>(clip));
                    if ak_edit_property(&mut app.doc,78,slice(&name,0,len(&name))) { app.doc.library.canvas_time = 0.0; }
                } else if x >= 134 && x <= width-96 && info.span > 0.0 {
                    app.drag = ak_drag_begin(app.view,button,cast<F32>(app.doc.library.canvas_time),0.0);
                    app.drag.axis = 4;
                    app.drag.handle_.units = cast<F32>(width);
                    ak_view_seek(&mut app.doc,cast<F32>(x),cast<F32>(width));
                } else { app.doc.library.canvas_time = 0.0; }
                return;
            }
        }
        app.drag = ak_drag_begin(app.view,button,cast<F32>(x),cast<F32>(y));
        if button == 1 && (ak_input_key(&app.input,0x1ffe9).down || ak_input_key(&app.input,0x1ffea).down) {
            app.drag.axis = 11; return;
        }
        if button == 1 && app.desk.hand { app.drag.axis = 10; return; }
        if button != 1 || ((!app.play.active || ak_editor_live_ready(&*app,app.doc.live.selected)) && ak_gizmo_visible(&app.desk,8) && ak_drag_handle(&mut app.drag,&app.doc,cast<F32>(target.frame.width),cast<F32>(target.frame.height))) { return; }
        app.drag = zero<AkDrag>();
        let index: U32 = ak_view_index(target,x,y);
        let mut id: AkEntityId = zero<AkEntityId>();
        if index != 0 && cast<USize>(index) <= len(&app.doc.live.scene.world.slots) {
            id = AkEntityId(index,app.doc.live.scene.world.slots[cast<USize>(index)-1].generation);
        }
        let mods: U32 = ak_input_modifiers(&app.input);
        id = ak_tree_owner(&app.doc.live.scene.world,id);
        ak_editor_pick(app,id,mods);
        if mods != 0 { return; }
        if app.view.ortho && app.view.tool == 18 && ak_ecs_row(&app.doc.live.scene.world,id) != 0 {
            let e: &AkEntity = &app.doc.live.scene.world.entities[cast<USize>(id.index)-1];
            if (e.components & U32(64)) != 0 {
                app.drag = ak_drag_begin(app.view,button,cast<F32>(x),cast<F32>(y));
                app.drag.axis = 3;
                app.drag.id = id;
                app.drag.transform = e.transform;
                app.drag.position = e.position;
                app.drag.bounds = e.bounds;
                app.drag.components = e.components;
                app.drag.origin = ak_ecs_position(e);
            }
        }
    }
}
