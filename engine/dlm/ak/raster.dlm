module ak.raster
import ak.ecs
import ak.foliage
import ak.profile
import ak.film
import ak.vfx_render
import ak.canvas
import ak.mesh
import ak.mesh_opt
import ak.visibility
import std.native_os

native {
    // Empty on software and capture surfaces. Viewport rows store touched intervals.
    record AkPaintBatch repr(C) {
        active: Bool; draws: Buffer<U32>; atlas: Buffer<U32>; glyphs: Buffer<U64>; rows: Buffer<U32>;
    }
    record AkFrameBuffer repr(C) { paint: AkPaintBatch; perf: AkPerfDraw; pixels: Buffer<U32>; depth: Buffer<F32>; width: USize; height: USize; gpu_stats: Array<U32,16>; terrain_stats: Array<U32,8>; light_stats: Array<U32,2>; fx_jobs: USize; fx_particles: USize; hdr: Buffer<AkVec3>; akari: AkAkariScreen; film: AkFilmScreen; lighting_workers: AkFrameWorkers; }
    record AkRasterPass repr(C) { orthographic: Bool; picking: Bool; entity: U32; ids: Buffer<U32>; deforming: Bool; forward: Bool; has_blend: Bool; decals: AkDecalSet; }
    record AkRasterLight repr(C) { data_: AkEntityLight; position: AkVec3; forward: AkVec3; ambient: AkVec3; origin: AkWorldPosition; moving: Bool; solar: Bool; }
    record AkRasterVertex repr(C) { p: AkVec3; light: AkVec3; u: F64; v: F64; }
    record AkRasterPolygon repr(C) { points: Array<AkRasterVertex,12>; count: USize; }
    record AkRasterScreenVertex repr(C) { x: F32; y: F32; reciprocal: F32; light: AkVec3; u: F64; v: F64; }
    record AkRasterGradient repr(C) { qx: F64; qy: F64; ux: F64; uy: F64; vx: F64; vy: F64; }
    record AkRasterObject repr(C) { translation: AkVec3; rotation: AkQuat; scale: AkVec3; color: AkVec3; }
    record AkRasterInstance repr(C) { binding: AkMeshBinding; object: AkRasterObject; visible: Bool; }

    fn ak_frame_resize(frame: &mut AkFrameBuffer, width: USize, height: USize) -> Bool {
        if width == 0 || height == 0 || width > 16384 || height > 16384 { return false; }
        if frame.width != width || frame.height != height {
            frame.paint.active = false;
            resize(&mut frame.paint.rows,0);
        }
        let count: USize = width * height;
        resize(&mut frame.pixels, count);
        resize(&mut frame.depth, count);
        frame.width = width;
        frame.height = height;
        return true;
    }

    fn ak_frame_clear(frame: &mut AkFrameBuffer, reversed_z: Bool) -> Unit {
        let mut depth: F32 = 2.0;
        if reversed_z { depth = -1.0; }
        let colors: Simd<U32,16> = simd_splat(U32(4279639072));
        let depths: Simd<F32,16> = simd_splat(depth);
        let blocks: USize = len(&frame.pixels)/16;
        for i in 0..blocks {
            simd_store(&mut frame.pixels,i*16,colors);
            simd_store(&mut frame.depth,i*16,depths);
        }
        for i in (blocks*16)..len(&frame.pixels) {
            frame.pixels[i] = U32(4279639072);
            frame.depth[i] = depth;
        }
    }

    fn ak_raster_camera(world: &AkWorld, width: USize, height: USize, reversed_z: Bool) -> AkRasterCamera {
        let mut position: AkWorldPosition = ak_world_make(0.0, 1.5, -5.0, 1024.0);
        let mut rotation: AkQuat = AkQuat(0.0,0.0,0.0,1.0);
        let mut source: AkEntityCamera = AkEntityCamera(60.0,0.05,1000.0,false);
        let mut ortho: F32 = 0.0;
        let mut found: Bool = false;
        for row in 0..len(&world.order) {
            let entity: &AkEntity = &world.entities[cast<USize>(world.order[row]) - 1];
            if (entity.components & U32(5)) == U32(5) && (!found || entity.camera.primary) {
                position = ak_ecs_position(entity);
                rotation = ak_transform_quat_from_euler(entity.transform.value.rotation);
                source = entity.camera;
                ortho = entity.ortho_height;
                found = true;
                if source.primary { break; }
            }
        }
        if ortho > 0.0 {
            return AkRasterCamera(position,AkQuat(-0.70710678,0.0,0.0,0.70710678),
                ortho*0.5*cast<F32>(width)/cast<F32>(height),ortho*0.5,0.01,1000.0,reversed_z,true,U32(0));
        }
        let radians: F32 = ak_math_clamp(source.fov, 1.0, 179.0) * 0.008726646259971648;
        let tangent: F32 = sin(radians) / cos(radians);
        let near: F32 = ak_math_clamp(source.near, 0.0001, 1000000.0);
        let mut far: F32 = source.far;
        if far <= near { far = near + 1000.0; }
        return AkRasterCamera(position, AkQuat(-rotation.x,-rotation.y,-rotation.z,rotation.w),
            tangent * cast<F32>(width) / cast<F32>(height), tangent, near, far, reversed_z,false,U32(0));
    }

    fn ak_camera_rig(world: &AkWorld, index: U32, aspect: F32, reversed: Bool, time: F32) -> AkRasterCamera {
        let entity: &AkEntity = &world.entities[cast<USize>(index)-1];
        let s: AkShot = entity.shot;
        let mut eye: AkWorldPosition = ak_ecs_position(entity);
        let mut q: AkQuat = ak_transform_quat_from_euler(entity.transform.value.rotation);
        if ak_ecs_row(world,s.target) != 0 {
            let target: AkWorldPosition = ak_ecs_position(&world.entities[cast<USize>(s.target.index)-1]);
            if ak_geo_length_squared(s.offset) > 0.000001 {
                let yaw: F32 = (time-s.start)*s.orbit*0.01745329252;
                eye = ak_world_add_offset(target,ak_geo_rotate(ak_geo_axis_angle(AkVec3(0.0,1.0,0.0),yaw),s.offset),1024.0);
            }
            let d: AkVec3 = ak_world_relative(target,eye,1024.0);
            if ak_geo_length_squared(d) > 0.000001 {
                let pitch: F32 = -atan2(d.y,sqrt(d.x*d.x+d.z*d.z));
                q = ak_transform_quat_from_euler(ak_geo_scale(AkVec3(pitch,atan2(d.x,d.z),0.0),57.295779513));
            }
        }
        let a: F32 = ak_math_clamp(entity.camera.fov,1.0,179.0)*0.00872664626;
        let t: F32 = sin(a)/cos(a);
        let near: F32 = ak_math_clamp(entity.camera.near,0.0001,1000000.0);
        let far: F32 = ak_geo_max_scalar(near+0.001,entity.camera.far);
        return AkRasterCamera(eye,ak_akari_inverse(q),t*aspect,t,near,far,reversed,false,index);
    }

    fn ak_shot_camera(world: &AkWorld, width: USize, height: USize, reversed: Bool, seconds: F64) -> AkRasterCamera {
        let time: F32 = cast<F32>(seconds);
        let mut current: U32 = 0;
        let mut previous: U32 = 0;
        let mut latest: F32 = -1.0;
        let mut before: F32 = -1.0;
        for i in 0..len(&world.order) {
            let id: U32 = world.order[i];
            let e: &AkEntity = &world.entities[cast<USize>(id)-1];
            if !e.shot.enabled || e.shot.start > time || (e.components & U32(5)) != U32(5) || e.ortho_height != 0.0 { continue; }
            if e.shot.start >= latest {
                previous = current; before = latest; latest = e.shot.start; current = id;
            } else if e.shot.start >= before { previous = id; before = e.shot.start; }
        }
        if current == 0 { return ak_raster_camera(world,width,height,reversed); }
        let aspect: F32 = cast<F32>(width)/cast<F32>(height);
        let mut camera: AkRasterCamera = ak_camera_rig(world,current,aspect,reversed,time);
        let duration: F32 = world.entities[cast<USize>(current)-1].shot.blend;
        if duration <= 0.0 || time-latest >= duration { return camera; }
        let mut start: AkRasterCamera = ak_raster_camera(world,width,height,reversed);
        if previous != 0 { start = ak_camera_rig(world,previous,aspect,reversed,time); }
        if start.canvas { return camera; }
        let t: F32 = ak_sky_fade(0.0,duration,time-latest);
        let d: AkVec3 = ak_world_relative(camera.position,start.position,1024.0);
        camera.position = ak_world_add_offset(start.position,ak_geo_scale(d,t),1024.0);
        camera.view = ak_anim_slerp(start.view,camera.view,t);
        camera.tangent_y = ak_math_lerp(start.tangent_y,camera.tangent_y,t);
        camera.tangent_x = camera.tangent_y*aspect;
        camera.near = ak_math_lerp(start.near,camera.near,t);
        camera.far = ak_math_lerp(start.far,camera.far,t);
        return camera;
    }

    fn ak_raster_lights(world: &AkWorld, origin: AkWorldPosition) -> Buffer<AkRasterLight> {
        return ak_raster_light_list(world,origin,&world.order);
    }

    fn ak_raster_selected_lights(world: &AkWorld, origin: AkWorldPosition, selection: &AkMeshSelection) -> Buffer<AkRasterLight> {
        if selection.enabled { return ak_raster_light_list(world,origin,&selection.lights); }
        return ak_raster_lights(world,origin);
    }

    fn ak_raster_instance_count(world: &AkWorld, selection: &AkMeshSelection) -> USize {
        if selection.enabled { return len(&selection.meshes); }
        return len(&world.order);
    }

    fn ak_raster_instance_id(world: &AkWorld, selection: &AkMeshSelection, row: USize) -> U32 {
        if selection.enabled { return selection.meshes[row]; }
        return world.order[row];
    }

    fn ak_raster_light_list(world: &AkWorld, origin: AkWorldPosition, order: &Buffer<U32>) -> Buffer<AkRasterLight> {
        let mut lights: Buffer<AkRasterLight> = zero<Buffer<AkRasterLight>>();
        for row in 0..len(order) {
            let entity: &AkEntity = &world.entities[cast<USize>(order[row]) - 1];
            if ak_ecs_visible(entity) && (entity.components & U32(9)) == U32(9) && entity.light.intensity > 0.0 {
                let source: AkWorldPosition = ak_ecs_position(entity);
                let p: AkVec3 = ak_world_relative(source, origin, 1024.0);
                let q: AkQuat = ak_transform_quat_from_euler(entity.transform.value.rotation);
                let forward: AkVec3 = ak_geo_rotate(q, AkVec3(0.0,0.0,1.0));
                if entity.light.kind == 0 || ak_geo_vec_finite(p) { push(&mut lights, AkRasterLight(entity.light, p, forward,AkVec3(0.16,0.16,0.16),source,ak_ecs_driven(entity),false)); }
            }
        }
        return move lights;
    }

    fn ak_raster_ambient(lights: &Buffer<AkRasterLight>) -> AkVec3 {
        if len(lights) > 0 { return lights[0].ambient; }
        return AkVec3(0.16,0.16,0.16);
    }

    fn ak_raster_illumination(lights: &Buffer<AkRasterLight>, p: AkVec3, n: AkVec3) -> AkVec3 {
        let mut result: AkVec3 = ak_raster_ambient(lights);
        for i in 0..len(lights) {
            let light: AkRasterLight = lights[i];
            let mut to_light: AkVec3 = ak_geo_scale(light.forward, -1.0);
            let mut attenuation: F32 = 1.0;
            if light.data_.kind != 0 {
                let delta: AkVec3 = ak_geo_subtract(light.position, p);
                let distance: F32 = ak_geo_length(delta);
                if distance <= 0.00001 || distance >= light.data_.range { continue; }
                to_light = ak_geo_scale(delta, 1.0 / distance);
                let fade: F32 = 1.0 - distance / light.data_.range;
                attenuation = fade * fade / (1.0 + distance * distance);
                if light.data_.kind == 2 {
                    let angle: F32 = ak_geo_dot(light.forward, ak_geo_scale(to_light,-1.0));
                    let outer: F32 = cos(ak_math_clamp(light.data_.outer, 0.0, 179.0) * 0.0174532925199433);
                    let inner: F32 = cos(ak_math_clamp(light.data_.inner, 0.0, light.data_.outer) * 0.0174532925199433);
                    if angle <= outer { continue; }
                    if inner > outer { attenuation = attenuation * ak_math_saturate((angle - outer) / (inner - outer)); }
                }
            }
            let diffuse: F32 = ak_math_clamp(ak_geo_dot(n, to_light),0.0,1.0) * attenuation;
            if diffuse > 0.0 {
                let strength: F32 = ak_math_clamp(light.data_.intensity,0.0,1000000.0) * diffuse;
                result = ak_geo_add(result, ak_geo_scale(light.data_.color, strength));
            }
        }
        return result;
    }

    fn ak_raster_product(a: AkVec3, b: AkVec3) -> AkVec3 { return AkVec3(a.x*b.x,a.y*b.y,a.z*b.z); }

    fn ak_raster_position(vertex: AkMeshVertex, object: AkRasterObject) -> AkVec3 {
        return ak_geo_add(ak_geo_rotate(object.rotation, ak_raster_product(vertex.position, object.scale)), object.translation);
    }

    fn ak_raster_normal(vertex: AkMeshVertex, object: AkRasterObject) -> AkVec3 {
        let normal: AkVec3 = AkVec3(ak_math_safe_divide(vertex.normal.x, object.scale.x, 0.0, 0.000001),
            ak_math_safe_divide(vertex.normal.y, object.scale.y, 0.0, 0.000001),
            ak_math_safe_divide(vertex.normal.z, object.scale.z, 0.0, 0.000001));
        return ak_geo_normalize(ak_geo_rotate(object.rotation, normal), AkVec3(0.0,1.0,0.0));
    }

    fn ak_raster_vertex(vertex: AkMeshVertex, object: AkRasterObject, camera: AkRasterCamera,
        lights: &Buffer<AkRasterLight>) -> AkRasterVertex {
        let p: AkVec3 = ak_raster_position(vertex,object);
        let n: AkVec3 = ak_raster_normal(vertex,object);
        return AkRasterVertex(ak_geo_rotate(camera.view,p),ak_raster_product(object.color,ak_raster_illumination(lights,p,n)),
            cast<F64>(vertex.u),cast<F64>(vertex.v));
    }

    fn ak_raster_plane(camera: AkRasterCamera, point: AkVec3, plane: USize) -> F32 {
        if plane == 0 { return point.z - camera.near; }
        if plane == 1 { return camera.far - point.z; }
        if plane == 2 { return point.z * camera.tangent_x + point.x; }
        if plane == 3 { return point.z * camera.tangent_x - point.x; }
        if plane == 4 { return point.z * camera.tangent_y + point.y; }
        return point.z * camera.tangent_y - point.y;
    }

    fn ak_raster_frustum(camera: AkRasterCamera) -> AkFrustum {
        return AkFrustum(array<Array<AkPlane,6>>(
            ak_geo_make_plane(AkVec3(0.0,0.0,1.0),-camera.near),
            ak_geo_make_plane(AkVec3(0.0,0.0,-1.0),camera.far),
            ak_geo_make_plane(AkVec3(1.0,0.0,camera.tangent_x),0.0),
            ak_geo_make_plane(AkVec3(-1.0,0.0,camera.tangent_x),0.0),
            ak_geo_make_plane(AkVec3(0.0,1.0,camera.tangent_y),0.0),
            ak_geo_make_plane(AkVec3(0.0,-1.0,camera.tangent_y),0.0)));
    }

    fn ak_raster_lerp(a: AkVec3, b: AkVec3, t: F32) -> AkVec3 {
        return ak_geo_add(a, ak_geo_scale(ak_geo_subtract(b,a),t));
    }

    fn ak_raster_clip(poly: &AkRasterPolygon, camera: AkRasterCamera, plane: USize) -> AkRasterPolygon {
        return ak_raster_clip_pass(poly,camera,plane,false);
    }

    fn ak_raster_clip_pass(poly: &AkRasterPolygon, camera: AkRasterCamera, plane: USize, orthographic: Bool) -> AkRasterPolygon {
        let mut result: AkRasterPolygon = zero<AkRasterPolygon>();
        if poly.count == 0 { return result; }
        let mut previous: AkRasterVertex = poly.points[poly.count - 1];
        let mut prior: AkVec3 = previous.p;
        if orthographic && plane >= 2 { prior.z = 1.0; }
        let mut distance: F32 = ak_raster_plane(camera,prior,plane);
        for i in 0..poly.count {
            let point: AkRasterVertex = poly.points[i];
            let mut test: AkVec3 = point.p;
            if orthographic && plane >= 2 { test.z = 1.0; }
            let next: F32 = ak_raster_plane(camera,test,plane);
            if (distance < 0.0) != (next < 0.0) {
                let t: F32 = distance / (distance - next);
                let uv: F64 = cast<F64>(t);
                result.points[result.count] = AkRasterVertex(ak_raster_lerp(previous.p,point.p,t),
                    ak_raster_lerp(previous.light,point.light,t),previous.u+(point.u-previous.u)*uv,
                    previous.v+(point.v-previous.v)*uv);
                result.count = result.count + 1;
            }
            if next >= 0.0 {
                result.points[result.count] = point;
                result.count = result.count + 1;
            }
            previous = point;
            distance = next;
        }
        return result;
    }

    fn ak_raster_project(vertex: AkRasterVertex, camera: AkRasterCamera, width: F32, height: F32) -> AkRasterScreenVertex {
        let reciprocal: F32 = 1.0 / vertex.p.z;
        let x: F32 = (vertex.p.x * reciprocal / camera.tangent_x + 1.0) * width * 0.5;
        let y: F32 = (1.0 - vertex.p.y * reciprocal / camera.tangent_y) * height * 0.5;
        let q: F64 = cast<F64>(reciprocal);
        return AkRasterScreenVertex(x,y,reciprocal,ak_geo_scale(vertex.light,reciprocal),vertex.u*q,vertex.v*q);
    }

    fn ak_raster_edge(a: AkRasterScreenVertex, b: AkRasterScreenVertex, x: F32, y: F32) -> F32 {
        return (b.x-a.x)*(y-a.y) - (b.y-a.y)*(x-a.x);
    }

    fn ak_raster_min(a: F32, b: F32, c: F32) -> F32 {
        return ak_geo_min_scalar(ak_geo_min_scalar(a,b),c);
    }

    fn ak_raster_max(a: F32, b: F32, c: F32) -> F32 {
        return ak_geo_max_scalar(ak_geo_max_scalar(a,b),c);
    }

    fn ak_raster_gradient(a: AkRasterScreenVertex, b: AkRasterScreenVertex, c: AkRasterScreenVertex,
        inverse: F64) -> AkRasterGradient {
        let ax: F64 = cast<F64>(b.y-c.y)*inverse;
        let ay: F64 = cast<F64>(c.x-b.x)*inverse;
        let bx: F64 = cast<F64>(c.y-a.y)*inverse;
        let by: F64 = cast<F64>(a.x-c.x)*inverse;
        let cx: F64 = cast<F64>(a.y-b.y)*inverse;
        let cy: F64 = cast<F64>(b.x-a.x)*inverse;
        let qa: F64 = cast<F64>(a.reciprocal);
        let qb: F64 = cast<F64>(b.reciprocal);
        let qc: F64 = cast<F64>(c.reciprocal);
        return AkRasterGradient(qa*ax+qb*bx+qc*cx,qa*ay+qb*by+qc*cy,
            a.u*ax+b.u*bx+c.u*cx,a.u*ay+b.u*by+c.u*cy,
            a.v*ax+b.v*bx+c.v*cx,a.v*ay+b.v*by+c.v*cy);
    }

    fn ak_raster_footprint(gradient: AkRasterGradient, u: F64, v: F64, scale_u: F64, scale_v: F64) -> F64 {
        let ux: F64 = (gradient.ux-u*gradient.qx)*scale_u;
        let uy: F64 = (gradient.uy-u*gradient.qy)*scale_u;
        let vx: F64 = (gradient.vx-v*gradient.qx)*scale_v;
        let vy: F64 = (gradient.vy-v*gradient.qy)*scale_v;
        let x: F64 = ux*ux+vx*vx;
        let y: F64 = uy*uy+vy*vy;
        if x > y { return x; }
        return y;
    }

    record AkRasterBasis repr(C) { tangent: AkVec3; bitangent: AkVec3; inverse: AkQuat; enabled: Bool; eye: AkVec3; }

    fn ak_raster_basis(a: AkRasterVertex, b: AkRasterVertex, c: AkRasterVertex, view: AkQuat, m: AkMeshMaterial) -> AkRasterBasis {
        let q: AkQuat = AkQuat(-view.x,-view.y,-view.z,view.w);
        let mut basis: AkRasterBasis = AkRasterBasis(zero<AkVec3>(),zero<AkVec3>(),q,true,zero<AkVec3>());
        if m.maps.images[0] == 0 && m.shader == 0 { return basis; }
        let du: F32 = cast<F32>(b.u-a.u)*m.texture.scale_u;
        let dv: F32 = cast<F32>(a.v-b.v)*m.texture.scale_v;
        let eu: F32 = cast<F32>(c.u-a.u)*m.texture.scale_u;
        let ev: F32 = cast<F32>(a.v-c.v)*m.texture.scale_v;
        let det: F32 = du*ev-eu*dv;
        if !is_finite(det) || abs(det) < 0.000000000001 { return basis; }
        let db: AkVec3 = ak_geo_rotate(q,ak_geo_subtract(b.p,a.p));
        let dc: AkVec3 = ak_geo_rotate(q,ak_geo_subtract(c.p,a.p));
        basis.tangent = ak_geo_scale(ak_geo_subtract(ak_geo_scale(db,ev),ak_geo_scale(dc,dv)),1.0/det);
        basis.bitangent = ak_geo_scale(ak_geo_subtract(ak_geo_scale(dc,du),ak_geo_scale(db,eu)),1.0/det);
        return basis;
    }

    fn ak_raster_map(lib: &AkMeshLibrary, m: AkMeshMaterial, slot: USize, gradient: AkRasterGradient,
        u: F64, v: F64, inv_q: F64) -> AkVec3 {
        let index: USize = m.maps.images[slot];
        if index == 0 { return AkVec3(1.0,1.0,1.0); }
        let texture: &AkTexture = &lib.textures[index];
        let mut map: AkTextureMap = m.texture;
        map.clamp_ = ak_material_clamp(m,slot+1);
        let su: F64 = cast<F64>(texture.levels[0].width)*cast<F64>(map.scale_u)*inv_q;
        let sv: F64 = cast<F64>(texture.levels[0].height)*cast<F64>(map.scale_v)*inv_q;
        let footprint: F64 = ak_raster_footprint(gradient,u,v,su,sv);
        let texel: AkTextureSample = ak_texture_sample(texture,map,u,v,footprint,&lib.linear);
        if texel.alpha == 1.0 { return texel.color; }
        return ak_geo_divide(texel.color,texel.alpha);
    }

    fn ak_raster_brdf(n: AkVec3, v: AkVec3, l: AkVec3, base: AkVec3, f0: AkVec3, metal: F32, alpha2: F32) -> AkVec3 {
        let nl: F32 = ak_math_saturate(ak_geo_dot(n,l));
        if nl == 0.0 { return zero<AkVec3>(); }
        let nv: F32 = ak_geo_max_scalar(ak_geo_dot(n,v),0.0001);
        let h: AkVec3 = ak_geo_normalize(ak_geo_add(v,l),n);
        let nh: F32 = ak_math_saturate(ak_geo_dot(n,h));
        let edge: F32 = 1.0-ak_math_saturate(ak_geo_dot(v,h));
        let inv_pi: F32 = 0.3183098861837907;
        let term: F32 = nh*nh*(alpha2-1.0)+1.0;
        let d: F32 = alpha2*inv_pi/ak_geo_max_scalar(term*term,0.000000000001);
        let gv: F32 = nl*sqrt(nv*nv*(1.0-alpha2)+alpha2);
        let gl: F32 = nv*sqrt(nl*nl*(1.0-alpha2)+alpha2);
        let white: AkVec3 = AkVec3(1.0,1.0,1.0);
        let f: AkVec3 = ak_raster_lerp(f0,white,edge*edge*edge*edge*edge);
        let diffuse: AkVec3 = ak_geo_scale(ak_raster_product(ak_geo_subtract(white,f),base),(1.0-metal)*inv_pi);
        let specular: AkVec3 = ak_geo_scale(f,0.5*d/ak_geo_max_scalar(gv+gl,0.000001));
        return ak_geo_scale(ak_geo_add(diffuse,specular),nl);
    }

    fn ak_raster_tone(rgb: AkVec3) -> AkVec3 {
        return ak_geo_scale(rgb,1.0/(1.0+ak_geo_dot(rgb,AkVec3(0.2126,0.7152,0.0722))));
    }

    record AkSurfaceSample repr(C) { base: AkVec3; emission: AkVec3; rough: F32; metal: F32; ao: F32; opacity: F32; tangent: AkVec3; }

    fn ak_shader_eval(lib: &AkMeshLibrary, m: AkMeshMaterial, coords: AkVec3, n: AkVec3, view: AkVec3,
        world_n: AkVec3, world_p: AkVec3, sample: AkSurfaceSample) -> AkSurfaceSample {
        if m.shader == 0 { return sample; }
        let offset: USize = cast<USize>(m.shader)-1;
        let code: &Buffer<U32> = &lib.programs;
        let mut regs: Array<AkVec3,33> = zero<Array<AkVec3,33>>();
        let time: F32 = cast<F32>(lib.canvas_time-floor(lib.canvas_time/65536.0)*65536.0);
        for i in 0..cast<USize>(code[offset]) {
            let at: USize = offset+8+i*8;
            let op: U32 = code[at];
            let value: AkVec3 = AkVec3(from_bits<F32>(code[at+5]),from_bits<F32>(code[at+6]),from_bits<F32>(code[at+7]));
            let mut a: AkVec3 = regs[cast<USize>(code[at+2])];
            if code[at+2] == 0 {
                a = value;
                if (op >= 6 && op <= 10) || op == 32 || op == 33 || op == 35 || op == 36 || op == 43 { a = coords; }
            }
            let mut b: AkVec3 = regs[cast<USize>(code[at+3])];
            let mut c: AkVec3 = regs[cast<USize>(code[at+4])];
            if code[at+3] == 0 { b = value; }
            if code[at+4] == 0 { c = value; }
            let mut v: AkVec3 = value;
            if op == 2 { v = coords; }
            else if op == 3 { v = ak_shader_splat(time); }
            else if op == 4 { v = n; }
            else if op == 5 { v = ak_shader_splat(1.0-ak_math_saturate(abs(ak_geo_dot(n,view)))); }
            else if op >= 6 && op <= 10 {
                let j: USize = cast<USize>(op-6);
                let idx: USize = ak_material_image(m,j);
                v = ak_shader_splat(1.0);
                if idx != 0 {
                    let mut map: AkTextureMap = m.texture;
                    map.clamp_ = ak_material_clamp(m,j);
                    let t: AkTextureSample = ak_texture_sample(&lib.textures[idx],map,cast<F64>(a.x),cast<F64>(a.y),1.0,&lib.linear);
                    v = ak_geo_divide(t.color,t.alpha);
                }
            } else if op == 26 { v = ak_shader_splat(a.x); }
            else if op == 27 { v = ak_shader_splat(a.y); }
            else if op == 28 { v = ak_shader_splat(a.z); }
            else if op == 29 { v = ak_shader_splat(ak_geo_dot(a,b)); }
            else if op == 30 { v = ak_geo_normalize(a,zero<AkVec3>()); }
            else if op == 31 { v = AkVec3(a.x,b.x,c.x); }
            else if op == 32 { v = ak_shader_splat(ak_shader_noise(a.x,a.y,0)); }
            else if op == 33 {
                let q: F32 = (floor(a.x)+floor(a.y))*0.5;
                v = ak_shader_splat((q-floor(q))*2.0);
            } else if op == 34 { v = ak_shader_splat(ak_geo_length(a)); }
            else if op == 35 { v = ak_geo_add(a,ak_geo_scale(value,time)); }
            else if op == 36 { v = ak_raster_product(a,value); }
            else if op == 37 { v = sample.base; }
            else if op == 38 { v = sample.emission; }
            else if op == 39 { v = ak_shader_splat(sample.rough); }
            else if op == 40 { v = ak_shader_splat(sample.metal); }
            else if op == 41 { v = ak_shader_splat(value.x); }
            else if op == 43 { v = ak_shader_splat(ak_shader_fbm(a.x,a.y,0,5)); }
            else if op == 45 { v = ak_shader_splat(ak_geo_length(ak_geo_subtract(a,b))); }
            else if op == 46 { v = world_n; }
            else if op == 47 { v = ak_shader_splat(1.0-ak_math_saturate(abs(world_n.y))); }
            else if op == 48 { v = world_p; }
            else if op == 49 { v = view; }
            else if op != 1 {
                v = AkVec3(ak_shader_scalar(op,a.x,b.x,c.x),ak_shader_scalar(op,a.y,b.y,c.y),ak_shader_scalar(op,a.z,b.z,c.z));
            }
            regs[cast<USize>(code[at+1])] = ak_geo_max(ak_shader_splat(-65504.0),ak_geo_min(v,ak_shader_splat(65504.0)));
        }
        let mut s: AkSurfaceSample = sample;
        if code[offset+1] != 0 { s.base = ak_geo_max(zero<AkVec3>(),ak_geo_min(regs[cast<USize>(code[offset+1])],ak_shader_splat(1.0))); }
        if code[offset+2] != 0 { s.rough = ak_math_saturate(regs[cast<USize>(code[offset+2])].x); }
        if code[offset+3] != 0 { s.metal = ak_math_saturate(regs[cast<USize>(code[offset+3])].x); }
        if code[offset+4] != 0 { s.emission = ak_geo_max(zero<AkVec3>(),regs[cast<USize>(code[offset+4])]); }
        if code[offset+5] != 0 { s.ao = ak_math_saturate(regs[cast<USize>(code[offset+5])].x); }
        if code[offset+6] != 0 { s.opacity = ak_math_saturate(regs[cast<USize>(code[offset+6])].x); }
        if code[offset+7] != 0 {
            s.tangent = ak_geo_subtract(ak_geo_scale(regs[cast<USize>(code[offset+7])],2.0),ak_shader_splat(1.0));
            s.tangent.x = s.tangent.x*m.maps.normal_scale;
            s.tangent.y = s.tangent.y*m.maps.normal_scale;
        }
        return s;
    }

    fn ak_shader_normal(n: AkVec3, tangent: AkVec3, bitangent: AkVec3, local: AkVec3) -> AkVec3 {
        let tx: AkVec3 = ak_geo_subtract(tangent,ak_geo_scale(n,ak_geo_dot(n,tangent)));
        if ak_geo_length_squared(tx) < 0.000000000001 { return n; }
        let t: AkVec3 = ak_geo_normalize(tx,zero<AkVec3>());
        let mut b: AkVec3 = ak_geo_cross(n,t);
        if ak_geo_dot(b,bitangent) < 0.0 { b = ak_geo_scale(b,-1.0); }
        let xy: AkVec3 = ak_geo_add(ak_geo_scale(t,local.x),ak_geo_scale(b,local.y));
        return ak_geo_normalize(ak_geo_add(xy,ak_geo_scale(n,local.z)),n);
    }

    fn ak_raster_paint(batch: &AkDecalSet, tile: USize, p: AkVec3, n: AkVec3, lib: &AkMeshLibrary, sample: &mut AkSurfaceSample) -> Unit {
        let start: USize = tile*batch.stride;
        for i in 0..cast<USize>(batch.bins[start]) {
            let item: AkProjector = batch.items[cast<USize>(batch.bins[start+1+i])];
            let d: AkDecal = item.paint;
            let delta: AkVec3 = ak_geo_subtract(p,item.center);
            if abs(ak_geo_dot(delta,item.y)) > item.half || ak_geo_dot(n,item.y) < d.cutoff { continue; }
            let x: F32 = ak_geo_dot(delta,item.x); let z: F32 = ak_geo_dot(delta,item.z);
            let mut radius: F32 = ak_geo_max_scalar(abs(x),abs(z));
            if d.kind == 2 || d.kind == 3 { radius = sqrt(x*x+z*z); }
            if d.kind == 3 { radius = abs(radius-0.8)*5.0; }
            if radius >= 1.0 { continue; }
            let weight: F32 = ak_math_saturate((1.0-radius)/ak_geo_max_scalar(0.00001,d.feather));
            let mut amount: F32 = d.opacity*weight*weight*(3.0-2.0*weight);
            let mut tint: AkVec3 = d.color;
            if item.texture != 0 {
                let t: AkTextureSample = ak_texture_bilinear(&lib.textures[item.texture],item.level,
                    cast<F64>(x*0.5+0.5),cast<F64>(F32(0.5)-z*0.5),true,&lib.linear);
                if t.alpha < 0.00001 { continue; }
                amount = amount*t.alpha; tint = ak_raster_product(tint,ak_geo_scale(t.color,1.0/t.alpha));
            }
            sample.base = ak_raster_lerp(sample.base,tint,amount);
            sample.emission = ak_raster_lerp(sample.emission,ak_geo_scale(tint,d.glow),amount);
            sample.rough = sample.rough+(d.rough-sample.rough)*amount;
            sample.metal = sample.metal+(d.metal-sample.metal)*amount;
        }
    }

    fn ak_raster_pbr(lights: &Buffer<AkRasterLight>, p: AkVec3, normal: AkVec3, base: AkVec3,
        m: AkMeshMaterial, basis: AkRasterBasis, lib: &AkMeshLibrary, gradient: AkRasterGradient,
        u: F64, v: F64, inv_q: F64, ortho: Bool, alpha: &mut F32) -> AkVec3 {
        let mut guide: AkAkariPixel = zero<AkAkariPixel>();
        let empty: AkDecalSet = zero<AkDecalSet>();
        return ak_raster_pbr_sample(lights,p,normal,base,m,basis,lib,gradient,u,v,inv_q,ortho,alpha,&mut guide,&empty,0);
    }

    // Match the G-buffer horizon correction after normal mapping. Ordinary
    // two-sided meshes still flip their normals for back-side lighting.
    fn ak_raster_facing(n: AkVec3, view: AkVec3, terrain: Bool) -> AkVec3 {
        let nv: F32 = ak_geo_dot(n,view);
        if terrain {
            if nv < 0.04 { return ak_geo_normalize(ak_geo_add(n,ak_geo_scale(view,0.04-nv)),view); }
        } else if nv < 0.0 { return ak_geo_scale(n,-1.0); }
        return n;
    }

    fn ak_raster_pbr_sample(lights: &Buffer<AkRasterLight>, p: AkVec3, normal: AkVec3, base: AkVec3,
        m: AkMeshMaterial, basis: AkRasterBasis, lib: &AkMeshLibrary, gradient: AkRasterGradient,
        u: F64, v: F64, inv_q: F64, ortho: Bool, alpha: &mut F32, guide: &mut AkAkariPixel, decals: &AkDecalSet, tile: USize) -> AkVec3 {
        let mut view: AkVec3 = ak_geo_rotate(basis.inverse,AkVec3(0.0,0.0,-1.0));
        if !ortho { view = ak_geo_normalize(ak_geo_scale(p,-1.0),view); }
        let mut n: AkVec3 = ak_geo_normalize(normal,view);
        if m.maps.images[0] != 0 {
            let tx: AkVec3 = ak_geo_subtract(basis.tangent,ak_geo_scale(n,ak_geo_dot(n,basis.tangent)));
            if ak_geo_length_squared(tx) > 0.000000000001 {
                let t: AkVec3 = ak_geo_normalize(tx,zero<AkVec3>());
                let mut b: AkVec3 = ak_geo_cross(n,t);
                if ak_geo_dot(b,basis.bitangent) < 0.0 { b = ak_geo_scale(b,-1.0); }
                let sample: AkVec3 = ak_raster_map(lib,m,0,gradient,u,v,inv_q);
                let xy: AkVec3 = ak_geo_add(ak_geo_scale(t,sample.x*2.0-1.0),ak_geo_scale(b,sample.y*2.0-1.0));
                n = ak_geo_normalize(ak_geo_add(ak_geo_scale(xy,m.maps.normal_scale),ak_geo_scale(n,sample.z*2.0-1.0)),n);
            }
        }
        n = ak_raster_facing(n,view,m.terrain);
        let rm: AkVec3 = ak_raster_map(lib,m,1,gradient,u,v,inv_q);
        let ao: F32 = 1.0-m.maps.occlusion*(1.0-ak_raster_map(lib,m,2,gradient,u,v,inv_q).x);
        let emission: AkVec3 = ak_raster_product(m.surface.emission,ak_raster_map(lib,m,3,gradient,u,v,inv_q));
        let mut tint: AkVec3 = base;
        if m.effect == 2 && v < 0.0 { tint = AkVec3(0.19,0.085,0.039); }
        else if m.effect == 1 || m.effect == 2 { tint = ak_geo_scale(tint,0.46+0.54*cast<F32>(v)); }
        let mut s: AkSurfaceSample = ak_shader_eval(lib,m,AkVec3(cast<F32>(u),cast<F32>(v),0.0),ak_geo_rotate(AkQuat(-basis.inverse.x,
            -basis.inverse.y,-basis.inverse.z,basis.inverse.w),n),ak_geo_rotate(AkQuat(-basis.inverse.x,-basis.inverse.y,
            -basis.inverse.z,basis.inverse.w),view),n,ak_geo_add(basis.eye,p),
            AkSurfaceSample(tint,emission,m.surface.roughness*rm.y,m.surface.metallic*rm.z,ao,*alpha,zero<AkVec3>()));
        if ak_geo_length_squared(s.tangent) > 0.000000000001 {
            n = ak_shader_normal(ak_geo_normalize(normal,view),basis.tangent,basis.bitangent,s.tangent);
            n = ak_raster_facing(n,view,m.terrain);
        }
        if len(&decals.items) != 0 && !ak_material_blends(m.surface) { ak_raster_paint(decals,tile,p,n,lib,&mut s); }
        *alpha = s.opacity;
        let rough: F32 = ak_math_clamp(s.rough,0.045,1.0);
        let metal: F32 = ak_math_saturate(s.metal);
        let alpha2: F32 = rough*rough*rough*rough;
        let f0: AkVec3 = ak_raster_lerp(AkVec3(0.04,0.04,0.04),s.base,metal);
        let indirect: AkVec3 = ak_raster_product(ak_geo_subtract(AkVec3(1.0,1.0,1.0),f0),s.base);
        let mut rgb: AkVec3 = ak_geo_add(s.emission,ak_geo_scale(ak_raster_product(indirect,ak_raster_ambient(lights)),s.ao*(1.0-metal)));
        guide.normal = ak_geo_rotate(ak_akari_inverse(basis.inverse),n);
        guide.rho = ak_geo_scale(s.base,1.0-metal); guide.f0 = f0; guide.rough = rough;
        guide.ambient = ak_geo_subtract(rgb,s.emission);
        for i in 0..len(lights) {
            let light: AkRasterLight = lights[i];
            let mut l: AkVec3 = ak_geo_scale(light.forward,-1.0);
            let mut attenuation: F32 = 1.0;
            if light.data_.kind != 0 {
                let delta: AkVec3 = ak_geo_subtract(light.position,p);
                let distance: F32 = ak_geo_length(delta);
                if distance <= 0.00001 || distance >= light.data_.range { continue; }
                l = ak_geo_scale(delta,1.0/distance);
                let fade: F32 = 1.0-distance/light.data_.range;
                attenuation = fade*fade/(1.0+distance*distance);
                if light.data_.kind == 2 {
                    let angle: F32 = -ak_geo_dot(light.forward,l);
                    let outer: F32 = cos(ak_math_clamp(light.data_.outer,0.0,179.0)*0.0174532925199433);
                    let inner: F32 = cos(ak_math_clamp(light.data_.inner,0.0,light.data_.outer)*0.0174532925199433);
                    if angle <= outer { continue; }
                    if inner > outer {
                        let t: F32 = ak_math_saturate((angle-outer)/(inner-outer));
                        attenuation = attenuation*t*t*(3.0-2.0*t);
                    }
                }
            }
            let brdf: AkVec3 = ak_raster_brdf(n,view,l,s.base,f0,metal,alpha2);
            let strength: F32 = ak_math_clamp(light.data_.intensity,0.0,1000000.0)*attenuation;
            rgb = ak_geo_add(rgb,ak_geo_scale(ak_raster_product(brdf,light.data_.color),strength));
        }
        return rgb;
    }

    fn ak_raster_fill(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterScreenVertex,
        b: AkRasterScreenVertex, c: AkRasterScreenVertex, surface: AkMeshMaterial, library: &AkMeshLibrary) -> Unit {
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_fill_pass(frame,camera,a,b,c,surface,library,&mut pass_,zero<AkVec3>());
    }

    fn ak_raster_fill_pass(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterScreenVertex,
        b: AkRasterScreenVertex, c: AkRasterScreenVertex, surface: AkMeshMaterial, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass, z: AkVec3) -> Unit {
        let lights: Buffer<AkRasterLight> = buffer<AkRasterLight>(0);
        ak_raster_fill_lit(frame,camera,a,b,c,surface,library,pass_,z,&lights,zero<AkRasterBasis>());
    }

    fn ak_raster_fill_lit(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterScreenVertex,
        b: AkRasterScreenVertex, c: AkRasterScreenVertex, surface: AkMeshMaterial, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass, z: AkVec3, lights: &Buffer<AkRasterLight>, basis: AkRasterBasis) -> Unit {
        let area: F32 = ak_raster_edge(a,b,c.x,c.y);
        if abs(area) <= 0.000001 || !is_finite(area) { return; }
        let fw: F32 = cast<F32>(frame.width);
        let fh: F32 = cast<F32>(frame.height);
        let x0: USize = cast<USize>(ak_math_clamp(floor(ak_raster_min(a.x,b.x,c.x)),0.0,fw));
        let y0: USize = cast<USize>(ak_math_clamp(floor(ak_raster_min(a.y,b.y,c.y)),0.0,fh));
        let x1: USize = cast<USize>(ak_math_clamp(ceil(ak_raster_max(a.x,b.x,c.x)),0.0,fw));
        let y1: USize = cast<USize>(ak_math_clamp(ceil(ak_raster_max(a.y,b.y,c.y)),0.0,fh));
        let inverse: F32 = 1.0 / area;
        let far_ratio: F32 = camera.near / camera.far;
        let textured: Bool = surface.texture.index != 0;
        let texture: &AkTexture = &library.textures[surface.texture.index];
        let mut gradient: AkRasterGradient = zero<AkRasterGradient>();
        let mut texels_u: F64 = 0.0;
        let mut texels_v: F64 = 0.0;
        if textured || basis.enabled { gradient = ak_raster_gradient(a,b,c,cast<F64>(inverse)); }
        if textured {
            texels_u = cast<F64>(texture.levels[0].width)*cast<F64>(surface.texture.scale_u);
            texels_v = cast<F64>(texture.levels[0].height)*cast<F64>(surface.texture.scale_v);
        }
        for y in y0..y1 {
            let py: F32 = cast<F32>(y) + 0.5;
            for x in x0..x1 {
                let px: F32 = cast<F32>(x) + 0.5;
                let wa: F32 = ak_raster_edge(b,c,px,py) * inverse;
                let wb: F32 = ak_raster_edge(c,a,px,py) * inverse;
                let wc: F32 = ak_raster_edge(a,b,px,py) * inverse;
                if wa < 0.0 || wb < 0.0 || wc < 0.0 { continue; }
                let reciprocal: F32 = wa*a.reciprocal + wb*b.reciprocal + wc*c.reciprocal;
                if reciprocal <= 0.0 { continue; }
                let index: USize = y * frame.width + x;
                let mut depth: F32 = 0.0;
                if pass_.orthographic {
                    depth = ak_math_saturate((wa*z.x+wb*z.y+wc*z.z-camera.near)/(camera.far-camera.near));
                    if camera.reversed_z { depth = 1.0-depth; }
                    if (camera.reversed_z && depth <= frame.depth[index]) || (!camera.reversed_z && depth >= frame.depth[index]) {
                        continue;
                    }
                } else if camera.reversed_z {
                    depth = ak_math_saturate((camera.near*reciprocal-far_ratio) / (1.0-far_ratio));
                    if depth <= frame.depth[index] { continue; }
                } else {
                    depth = ak_math_saturate((1.0-camera.near*reciprocal) / (1.0-far_ratio));
                    if depth >= frame.depth[index] { continue; }
                }
                let lit: AkVec3 = ak_geo_scale(ak_geo_add(ak_geo_add(ak_geo_scale(a.light,wa),ak_geo_scale(b.light,wb)),
                    ak_geo_scale(c.light,wc)),1.0/reciprocal);
                let mut rgb: AkVec3 = surface.diffuse;
                if !basis.enabled { rgb = ak_raster_product(lit,rgb); }
                let mut alpha: F32 = surface.surface.opacity;
                let inv_q: F64 = 1.0/cast<F64>(reciprocal);
                let u: F64 = (cast<F64>(wa)*a.u+cast<F64>(wb)*b.u+cast<F64>(wc)*c.u)*inv_q;
                let v: F64 = (cast<F64>(wa)*a.v+cast<F64>(wb)*b.v+cast<F64>(wc)*c.v)*inv_q;
                if textured {
                    let footprint: F64 = ak_raster_footprint(gradient,u,v,texels_u*inv_q,texels_v*inv_q);
                    let texel: AkTextureSample = ak_texture_sample(texture,surface.texture,u,v,footprint,&library.linear);
                    if ak_material_blends(surface.surface) { alpha = alpha*texel.alpha; }
                    else if texel.alpha < 0.5 { continue; }
                    if texel.alpha <= 0.0 { continue; }
                    rgb = ak_raster_product(rgb,ak_geo_scale(texel.color,1.0/texel.alpha));
                }
                if alpha <= 0.0 && surface.shader == 0 { continue; }
                let mut guide: AkAkariPixel = zero<AkAkariPixel>();
                let mut tile: USize = 0;
                if len(&pass_.decals.items) != 0 { tile = (y*9/frame.height)*16+x*16/frame.width; }
                if basis.enabled {
                    let mut view_point: AkVec3 = AkVec3((px*2.0/fw-1.0)*camera.tangent_x,(1.0-py*2.0/fh)*camera.tangent_y,1.0);
                    if pass_.orthographic { view_point.z = wa*z.x+wb*z.y+wc*z.z; }
                    else { view_point = ak_geo_scale(view_point,1.0/reciprocal); }
                    rgb = ak_raster_pbr_sample(lights,ak_geo_rotate(basis.inverse,view_point),lit,rgb,surface,basis,library,
                        gradient,u,v,inv_q,pass_.orthographic,&mut alpha,&mut guide,&pass_.decals,tile);
                    if alpha <= 0.0 { continue; }
                } else if surface.surface.particle {
                    let edge: F32 = cast<F32>(u);
                    alpha = ak_math_saturate(cast<F32>(v)*(1.0-edge*edge));
                    if alpha <= 0.0001 { continue; }
                } else if len(&pass_.decals.items) != 0 && !ak_material_blends(surface.surface) {
                    let mut point: AkVec3 = AkVec3((px*2.0/fw-1.0)*camera.tangent_x,(1.0-py*2.0/fh)*camera.tangent_y,1.0);
                    if pass_.orthographic { point.z = wa*z.x+wb*z.y+wc*z.z; }
                    else { point = ak_geo_scale(point,1.0/reciprocal); }
                    let mut sample: AkSurfaceSample = AkSurfaceSample(rgb,surface.surface.emission,0.6,0.0,1.0,alpha,zero<AkVec3>());
                    ak_raster_paint(&pass_.decals,tile,ak_geo_rotate(basis.inverse,point),ak_geo_rotate(basis.inverse,basis.tangent),library,&mut sample);
                    rgb = ak_geo_add(sample.base,sample.emission);
                } else { rgb = ak_geo_add(rgb,surface.surface.emission); }
                if len(&frame.akari.pixels) != 0 {
                    let transparent: Bool = alpha < 1.0 || ak_material_blends(surface.surface);
                    if transparent && !pass_.forward { pass_.has_blend = true; continue; }
                    if !transparent && pass_.forward { continue; }
                    if !transparent {
                        if !basis.enabled {
                            guide.normal = basis.tangent; guide.rough = 0.6; guide.f0 = ak_akari_grey(0.04);
                            guide.rho = AkVec3(0.72,0.78,0.88);
                            guide.ambient = ak_raster_product(ak_raster_ambient(lights),guide.rho);
                        }
                        if !pass_.deforming && surface.effect == 0 { guide.key = pass_.entity; }
                        guide.z = 1.0/reciprocal;
                        frame.akari.pixels[index] = guide;
                    }
                }
                if surface.surface.particle {
                    ak_raster_fx_pixel(frame,index,rgb,alpha,surface.effect == 2,&library.linear);
                    if pass_.picking && alpha >= 0.05 { pass_.ids[index] = pass_.entity; }
                    continue;
                }
                if len(&frame.hdr) != 0 {
                    frame.hdr[index] = ak_raster_lerp(frame.hdr[index],rgb,alpha);
                }
                if basis.enabled { rgb = ak_raster_tone(rgb); }
                if pass_.picking { pass_.ids[index] = pass_.entity; }
                if alpha < 1.0 {
                    frame.pixels[index] = ak_raster_mix(frame.pixels[index],rgb,alpha,&library.linear);
                    continue;
                }
                frame.depth[index] = depth;
                frame.pixels[index] = U32(4278190080) | (ak_texture_srgb(rgb.x) << 16)
                    | (ak_texture_srgb(rgb.y) << 8) | ak_texture_srgb(rgb.z);
            }
        }
    }

    fn ak_raster_triangle(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterVertex, b: AkRasterVertex,
        c: AkRasterVertex, surface: AkMeshMaterial, library: &AkMeshLibrary) -> Unit {
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_triangle_pass(frame,camera,a,b,c,surface,library,&mut pass_);
    }

    fn ak_raster_triangle_pass(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterVertex, b: AkRasterVertex,
        c: AkRasterVertex, surface: AkMeshMaterial, library: &AkMeshLibrary, pass_: &mut AkRasterPass) -> Unit {
        let lights: Buffer<AkRasterLight> = buffer<AkRasterLight>(0);
        ak_raster_triangle_lit(frame,camera,a,b,c,surface,library,pass_,&lights,false);
    }

    fn ak_raster_triangle_lit(frame: &mut AkFrameBuffer, camera: AkRasterCamera, a: AkRasterVertex, b: AkRasterVertex,
        c: AkRasterVertex, surface: AkMeshMaterial, library: &AkMeshLibrary, pass_: &mut AkRasterPass,
        lights: &Buffer<AkRasterLight>, pbr: Bool) -> Unit {
        if !ak_geo_vec_finite(a.p) || !ak_geo_vec_finite(b.p) || !ak_geo_vec_finite(c.p) { return; }
        let mut poly: AkRasterPolygon = zero<AkRasterPolygon>();
        poly.count = 3;
        poly.points[0] = a;
        poly.points[1] = b;
        poly.points[2] = c;
        for i in 0..6 {
            poly = ak_raster_clip_pass(&poly,camera,i,pass_.orthographic);
            if poly.count < 3 { return; }
        }
        let width: F32 = cast<F32>(frame.width);
        let height: F32 = cast<F32>(frame.height);
        let mut depths: Array<F32,12> = zero<Array<F32,12>>();
        if pass_.orthographic {
            for i in 0..poly.count {
                depths[i] = poly.points[i].p.z;
                poly.points[i].p.z = 1.0;
            }
        }
        let mut basis: AkRasterBasis = zero<AkRasterBasis>();
        if pbr {
            basis = ak_raster_basis(a,b,c,camera.view,surface);
            if surface.shader != 0 { basis.eye = ak_world_relative(camera.position,zero<AkWorldPosition>(),1024.0); }
        } else if len(&frame.akari.pixels) != 0 || len(&pass_.decals.items) != 0 {
            basis.inverse = AkQuat(-camera.view.x,-camera.view.y,-camera.view.z,camera.view.w);
            let face: AkVec3 = ak_geo_cross(ak_geo_subtract(b.p,a.p),ak_geo_subtract(c.p,a.p));
            basis.tangent = ak_geo_normalize(face,AkVec3(0.0,0.0,-1.0));
            if ak_geo_dot(basis.tangent,a.p) > 0.0 { basis.tangent = ak_geo_scale(basis.tangent,-1.0); }
        }
        let first: AkRasterScreenVertex = ak_raster_project(poly.points[0],camera,width,height);
        for i in 1..poly.count-1 {
            ak_raster_fill_lit(frame,camera,first,ak_raster_project(poly.points[i],camera,width,height),
                ak_raster_project(poly.points[i+1],camera,width,height),surface,library,pass_,AkVec3(depths[0],depths[i],depths[i+1]),lights,basis);
        }
    }

    fn ak_raster_mesh(frame: &mut AkFrameBuffer, camera: AkRasterCamera, mesh: &AkMesh,
        object: AkRasterObject, library: &AkMeshLibrary, material: USize,
        lights: &Buffer<AkRasterLight>, vertices: &mut Buffer<AkRasterVertex>) -> Unit {
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_mesh_pass(frame,camera,mesh,object,library,material,lights,vertices,&mut pass_);
    }

    fn ak_raster_vertex_job(i: USize, vertices: &Buffer<AkMeshVertex>, effect: U32, object: AkRasterObject,
        camera: AkRasterCamera, time: F64, pbr: Bool, lights: &Buffer<AkRasterLight>) -> AkRasterVertex guarantees(ThreadSafe) {
        let v: AkMeshVertex = ak_plant_wind(vertices[i],effect,object.scale.y,time);
        if pbr {
            return AkRasterVertex(ak_geo_rotate(camera.view,ak_raster_position(v,object)),
                ak_raster_normal(v,object),cast<F64>(v.u),cast<F64>(v.v));
        }
        return ak_raster_vertex(v,object,camera,lights);
    }

    fn ak_raster_mesh_pass(frame: &mut AkFrameBuffer, camera: AkRasterCamera, mesh: &AkMesh,
        object: AkRasterObject, library: &AkMeshLibrary, material: USize,
        lights: &Buffer<AkRasterLight>, vertices: &mut Buffer<AkRasterVertex>, pass_: &mut AkRasterPass) -> Unit {
        ak_raster_mesh_surface(frame,camera,mesh,object,library,material,lights,vertices,pass_,len(&mesh.patches) != 0);
    }

    // A compacted terrain subset no longer carries the source patch table.
    fn ak_raster_mesh_surface(frame: &mut AkFrameBuffer, camera: AkRasterCamera, mesh: &AkMesh,
        object: AkRasterObject, library: &AkMeshLibrary, material: USize,
        lights: &Buffer<AkRasterLight>, vertices: &mut Buffer<AkRasterVertex>, pass_: &mut AkRasterPass, terrain: Bool) -> Unit {
        let count: USize = len(&mesh.vertices);
        let use_ranges: Bool = material == 0 && len(&mesh.ranges) != 0;
        let pbr: Bool = use_ranges || material != 0;
        let effect: U32 = library.materials[material].effect;
        let grain: USize = ak_jobs_grain(&library.workers,count,256);
        if count >= 2048 && ak_jobs_parallel(&library.workers,count,grain) {
            *vertices = parallel_map(&library.workers.pool[0],0,count,grain,ak_raster_vertex_job,
                &mesh.vertices,effect,object,camera,library.canvas_time,pbr,lights);
            ak_jobs_record(&mut frame.perf.memory.jobs,&library.workers,count,grain);
        } else {
            resize(vertices,count);
            for i in 0..count {
                vertices[i] = ak_raster_vertex_job(i,&mesh.vertices,effect,object,camera,library.canvas_time,pbr,lights);
            }
        }
        let mut range: USize = 0;
        for tri in 0..len(&mesh.indices)/3 {
            let at: USize = tri * 3;
            let a: USize = cast<USize>(mesh.indices[at]);
            let b: USize = cast<USize>(mesh.indices[at+1]);
            let c: USize = cast<USize>(mesh.indices[at+2]);
            let mut surface: AkMeshMaterial = library.materials[material];
            if terrain { surface.terrain = true; }
            if !pbr { surface.diffuse = AkVec3(1.0,1.0,1.0); }
            if use_ranges {
                if range + 1 < len(&mesh.ranges) && at >= mesh.ranges[range + 1].first { range = range + 1; }
                surface = library.materials[mesh.ranges[range].material];
            }
            if len(&frame.akari.pixels) != 0 {
                if !pass_.forward && ak_material_blends(surface.surface) { pass_.has_blend = true; continue; }
                if pass_.forward && !ak_material_blends(surface.surface) && surface.shader == 0 { continue; }
            }
            ak_raster_triangle_lit(frame,camera,vertices[a],vertices[b],vertices[c],surface,library,pass_,lights,pbr);
        }
    }

    fn ak_raster_instance(entity: &AkEntity, slot: USize, camera: AkRasterCamera, library: &AkMeshLibrary,
        frustum: AkFrustum, view: AkMat4) -> AkRasterInstance {
        return ak_raster_instance_data(entity,slot,camera,&library.meshes,&library.bindings,frustum,view);
    }

    fn ak_raster_instance_data(entity: &AkEntity, slot: USize, camera: AkRasterCamera, meshes: &Buffer<AkMesh>,
        bindings: &Buffer<AkMeshBinding>, frustum: AkFrustum, view: AkMat4) -> AkRasterInstance {
        if entity.decal.kind == 4 || entity.emitter.mode != 0 || !ak_ecs_visible(entity) || (entity.components & U32(81)) != U32(17) { return zero<AkRasterInstance>(); }
        let mut binding: AkMeshBinding = zero<AkMeshBinding>();
        if slot < len(bindings) { binding = bindings[slot]; }
        else { binding.mesh = cast<USize>(ak_mesh_kind(slice(&entity.mesh.mesh,0,len(&entity.mesh.mesh)))); }
        if binding.mesh == 0 { return zero<AkRasterInstance>(); }
        let mesh: &AkMesh = &meshes[binding.mesh];
        let t: AkEulerTransform = entity.transform.value;
        let position: AkVec3 = ak_world_relative(ak_ecs_position(entity),camera.position,1024.0);
        if !ak_geo_vec_finite(position) { return zero<AkRasterInstance>(); }
        let rotation: AkQuat = ak_transform_quat_from_euler(t.rotation);
        let mut bounds: AkAabb = mesh.bounds;
        if (entity.components & U32(32)) != 0 { bounds = ak_geo_union(bounds,entity.bounds.local); }
        let model_view: AkMat4 = ak_geo_mat_multiply(view,ak_transform_trs(position,rotation,t.scale));
        if len(&mesh.rig.weights) == 0 && ak_vis_classify(frustum,ak_transform_aabb(model_view,bounds)) == 0 { return zero<AkRasterInstance>(); }
        return AkRasterInstance(binding,AkRasterObject(position,rotation,t.scale,AkVec3(0.72,0.78,0.88)),true);
    }

    fn ak_raster_ground(item: AkGroundItem, camera: AkRasterCamera, library: &AkMeshLibrary,
        frustum: AkFrustum, view: AkMat4) -> AkRasterInstance {
        let position: AkVec3 = ak_world_relative(item.position,camera.position,1024.0);
        let rotation: AkQuat = ak_transform_quat_from_euler(item.rotation);
        let m: AkMat4 = ak_geo_mat_multiply(view,ak_transform_trs(position,rotation,item.scale));
        let bounds: AkAabb = library.meshes[item.binding.mesh].bounds;
        if ak_vis_classify(frustum,ak_transform_aabb(m,bounds)) == 0 { return zero<AkRasterInstance>(); }
        return AkRasterInstance(item.binding,AkRasterObject(position,rotation,item.scale,AkVec3(0.72,0.78,0.88)),true);
    }

    fn ak_raster_job(row: USize, world: &AkWorld, order: &Buffer<U32>, meshes: &Buffer<AkMesh>,
        bindings: &Buffer<AkMeshBinding>, camera: AkRasterCamera, frustum: AkFrustum, view: AkMat4) -> AkRasterInstance guarantees(ThreadSafe) {
        let slot: USize = cast<USize>(order[row])-1;
        return ak_raster_instance_data(&world.entities[slot],slot,camera,meshes,bindings,frustum,view);
    }

    fn ak_raster_batch(world: &AkWorld, library: &AkMeshLibrary, camera: AkRasterCamera,
        frustum: AkFrustum, view: AkMat4) -> Buffer<AkRasterInstance> {
        let count: USize = ak_raster_instance_count(world,&library.selection);
        if count < 128 || len(&library.workers.pool) == 0 { return zero<Buffer<AkRasterInstance>>(); }
        if library.selection.enabled {
            return parallel_map(&library.workers.pool[0],0,count,library.workers.grain,ak_raster_job,
                world,&library.selection.meshes,&library.meshes,&library.bindings,camera,frustum,view);
        }
        return parallel_map(&library.workers.pool[0],0,count,library.workers.grain,ak_raster_job,
            world,&world.order,&library.meshes,&library.bindings,camera,frustum,view);
    }

    fn ak_raster_pose(mesh: &AkMesh, object: AkRasterObject, frustum: AkFrustum, view: AkMat4,
        playback: AkPlayback, seconds: F64) -> AkMeshSubset {
        if len(&mesh.rig.weights) == 0 { return ak_raster_subset(mesh,object,frustum,view); }
        let pose: AkPose = ak_pose_sample(&mesh.rig,playback,seconds);
        let model: AkMat4 = ak_transform_trs(object.translation,object.rotation,object.scale);
        let box_: AkAabb = ak_transform_aabb(ak_geo_mat_multiply(view,model),pose.bounds);
        if !ak_geo_valid_aabb(box_) || ak_vis_classify(frustum,box_) == 0 { return AkMeshSubset(true,zero<AkMesh>()); }
        return AkMeshSubset(true,ak_mesh_deform(mesh,&pose));
    }

    // Heightfield simplification only displaces vertices along local Y.
    // Bound perspective error over the entire patch, including off-axis views.
    fn ak_raster_terrain_lod(patch: &AkTerrainPatch, bounds: AkAabb, scale: AkVec3, camera: AkRasterCamera,
        ortho: Bool, height: USize, error_px: F32) -> USize {
        if !(error_px > 0.0) || height == 0 || !(camera.tangent_y > 0.0) { return 0; }
        let mut pixels: F32 = cast<F32>(height)*0.5/camera.tangent_y*ak_geo_max_scalar(abs(scale.y),0.000001);
        if !ortho {
            let z: F32 = ak_geo_max_scalar(camera.near,bounds.minimum.z);
            if !(z > 0.0) { return 0; }
            let c: AkVec3 = ak_geo_center(bounds);
            let e: AkVec3 = ak_geo_extents(bounds);
            let slope: F32 = (sqrt(c.x*c.x+c.y*c.y)+sqrt(e.x*e.x+e.y*e.y))/z;
            pixels = pixels*sqrt(1.0+slope*slope)/z;
        }
        for j in 0..5 {
            let level: USize = 5-j;
            if patch.count[level] != 0 && patch.errors[level]*pixels <= error_px { return level; }
        }
        return 0;
    }

    // Work in the unrotated, scaled axes of the tile. Rotating the view in
    // place must not change the refinement radius or include distant hills.
    fn ak_relief_eye(position: AkVec3, rotation: AkQuat) -> AkVec3 {
        let inv: AkQuat = AkQuat(-rotation.x,-rotation.y,-rotation.z,rotation.w);
        return ak_geo_rotate(inv,ak_geo_scale(position,-1.0));
    }

    fn ak_relief_distance(policy: AkGpuPolicy) -> F32 {
        if policy.terrain_override { return policy.terrain_range; }
        return 50.0;
    }

    fn ak_relief_near(box_: AkAabb, eye: AkVec3, scale: AkVec3, radius: F32) -> Bool {
        if !(radius > 0.0) { return false; }
        let d: AkVec3 = ak_geo_subtract(ak_raster_product(ak_geo_center(box_),scale),eye);
        let e: AkVec3 = ak_raster_product(ak_geo_extents(box_),scale);
        let x: F32 = ak_geo_max_scalar(0.0,abs(d.x)-abs(e.x));
        let y: F32 = ak_geo_max_scalar(0.0,abs(d.y)-abs(e.y));
        let z: F32 = ak_geo_max_scalar(0.0,abs(d.z)-abs(e.z));
        return x*x+y*y+z*z <= radius*radius;
    }

    // One scratch set per pass. The epoch leaves the lookup table intact
    // between tiles and adjacent patches share transformed edge vertices.
    record AkRasterTerrainSpan repr(C) { level: USize; first: USize; count: USize; }
    record AkRasterTerrain repr(C) { epoch: U64; lookup: Buffer<U64>; spans: Buffer<AkRasterTerrainSpan>; }

    fn ak_raster_terrain_span(work: &mut AkRasterTerrain, level: USize, first: USize, count: USize) -> Unit {
        let n: USize = len(&work.spans);
        if n != 0 && work.spans[n-1].level == level && work.spans[n-1].first+work.spans[n-1].count == first {
            work.spans[n-1].count = work.spans[n-1].count+count;
        } else { push(&mut work.spans,AkRasterTerrainSpan(level,first,count)); }
    }

    fn ak_raster_terrain_indices(work: &mut AkRasterTerrain, dst: &mut AkMesh, mesh: &AkMesh,
        source: &Buffer<U32>, first: USize, count: USize, offset: USize) -> Unit {
        for i in 0..count {
            let src: USize = cast<USize>(source[first+i]);
            let mut mapped: U64 = work.lookup[src];
            if mapped < work.epoch {
                mapped = work.epoch | cast<U64>(len(&dst.vertices));
                work.lookup[src] = mapped;
                if src < len(&mesh.vertices) { push(&mut dst.vertices,mesh.vertices[src]); }
                else { push(&mut dst.vertices,mesh.relief.vertices[src-len(&mesh.vertices)]); }
            }
            dst.indices[offset+i] = cast<U32>(mapped & U64(0xffffffff));
        }
    }

    fn ak_raster_terrain_select(work: &mut AkRasterTerrain, dst: &mut AkMesh, mesh: &AkMesh,
        object: AkRasterObject, frustum: AkFrustum, view: AkMat4, camera: AkRasterCamera,
        ortho: Bool, height: USize, policy: AkGpuPolicy) -> Bool {
        let n: USize = len(&mesh.patches);
        if n == 0 || len(&mesh.ranges) > 1 { return false; }
        let model: AkMat4 = ak_transform_trs(object.translation,object.rotation,object.scale);
        let model_view: AkMat4 = ak_geo_mat_multiply(view,model);
        let mut tolerance: F32 = 1.5;
        if policy.lod_override { tolerance = policy.error_px; }
        if policy.terrain_override && policy.terrain_error_px >= 0.0 { tolerance = policy.terrain_error_px; }
        let eye: AkVec3 = ak_relief_eye(object.translation,object.rotation);
        let radius: F32 = ak_relief_distance(policy);
        let mut refined: Bool = false;
        resize(&mut work.spans,0);
        let mut total: USize = 0;
        let mut bounds: AkAabb = ak_geo_empty_aabb();
        for i in 0..n {
            let patch: &AkTerrainPatch = &mesh.patches[i];
            let box_: AkAabb = ak_transform_aabb(model_view,patch.bounds);
            let visibility: U32 = ak_vis_classify(frustum,box_);
            if visibility == 0 { continue; }
            let level: USize = ak_raster_terrain_lod(patch,box_,object.scale,camera,ortho,height,tolerance);
            let close: Bool = ak_relief_near(patch.bounds,eye,object.scale,radius);
            if (close || (level == 0 && visibility == 1)) && patch.begin_block < patch.end_block {
                // A close camera can see just a few cells of a full-resolution patch.
                for j in patch.begin_block..patch.end_block {
                    let block: AkTerrainBlock = mesh.blocks[j];
                    if ak_vis_classify(frustum,ak_transform_aabb(model_view,block.bounds)) == 0 { continue; }
                    if close && block.detail != 0 && ak_relief_near(block.bounds,eye,object.scale,radius) {
                        ak_raster_terrain_span(work,6,block.fine,block.detail);
                        total = total+block.detail;
                        refined = true;
                    } else {
                        ak_raster_terrain_span(work,0,block.first,block.count);
                        total = total+block.count;
                    }
                    bounds = ak_geo_union(bounds,block.bounds);
                }
            } else {
                ak_raster_terrain_span(work,level,patch.first[level],patch.count[level]);
                total = total+patch.count[level];
                bounds = ak_geo_union(bounds,patch.bounds);
            }
        }
        if !refined && total == len(&mesh.indices) { return false; }
        resize(&mut dst.vertices,0);
        resize(&mut dst.indices,total);
        resize(&mut dst.ranges,0);
        dst.bounds = bounds;
        if total == 0 { return true; }
        if len(&mesh.ranges) == 1 { push(&mut dst.ranges,AkMeshRange(0,total,mesh.ranges[0].material)); }
        let mut cap: USize = len(&mesh.vertices);
        if refined { cap = cap+len(&mesh.relief.vertices); }
        if len(&work.lookup) < cap { resize(&mut work.lookup,cap); }
        work.epoch = work.epoch+U64(4294967296);
        let mut offset: USize = 0;
        for i in 0..len(&work.spans) {
            let level: USize = work.spans[i].level;
            let first: USize = work.spans[i].first;
            let count: USize = work.spans[i].count;
            if level == 0 { ak_raster_terrain_indices(work,dst,mesh,&mesh.indices,first,count,offset); }
            else if level == 6 { ak_raster_terrain_indices(work,dst,mesh,&mesh.relief.indices,first,count,offset); }
            else { ak_raster_terrain_indices(work,dst,mesh,&mesh.levels[level-1].indices,first,count,offset); }
            offset = offset+count;
        }
        return true;
    }

    fn ak_raster_terrain_subset(mesh: &AkMesh, object: AkRasterObject, frustum: AkFrustum, view: AkMat4,
        camera: AkRasterCamera, ortho: Bool, height: USize, policy: AkGpuPolicy) -> AkMeshSubset {
        let mut work: AkRasterTerrain = zero<AkRasterTerrain>();
        let mut dst: AkMesh = zero<AkMesh>();
        let filtered: Bool = ak_raster_terrain_select(&mut work,&mut dst,mesh,object,frustum,view,camera,ortho,height,policy);
        return AkMeshSubset(filtered,move dst);
    }

    fn ak_raster_subset(mesh: &AkMesh, object: AkRasterObject, frustum: AkFrustum, view: AkMat4) -> AkMeshSubset {
        if len(&mesh.meshlets) <= 1 { return zero<AkMeshSubset>(); }
        let model: AkMat4 = ak_transform_trs(object.translation,object.rotation,object.scale);
        return ak_mesh_visible(mesh,frustum,ak_geo_mat_multiply(view,model));
    }

    fn ak_raster_scene(frame: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary) -> Unit {
        let mut pass_: AkRasterPass = zero<AkRasterPass>();
        ak_raster_scene_pass(frame,world,camera,library,&mut pass_);
    }

    record AkBillboard repr(C) {
        id: U32; material: USize; center: AkVec3; half: F32; angle: F32; color: AkVec3; alpha: F32; additive: Bool; flame: Bool;
    }

    fn ak_billboard_sort_pass(items: &Buffer<AkBillboard>, scratch: &mut Buffer<AkBillboard>, width: USize) -> Unit {
        let n: USize = len(items);
        let mut first: USize = 0;
        while first < n {
            let mut mid: USize = first+width;
            if mid > n { mid = n; }
            let mut end: USize = mid+width;
            if end > n { end = n; }
            let mut left: USize = first;
            let mut right: USize = mid;
            for i in first..end {
                if right == end || (left < mid && items[left].center.z >= items[right].center.z) {
                    scratch[i] = items[left]; left = left+1;
                } else { scratch[i] = items[right]; right = right+1; }
            }
            first = end;
        }
    }

    fn ak_billboard_sort(items: &mut Buffer<AkBillboard>) -> Unit {
        let n: USize = len(&*items);
        let mut at: USize = 1;
        while at < n && items[at-1].center.z >= items[at].center.z { at = at+1; }
        if at >= n { return; }
        let mut scratch: Buffer<AkBillboard> = buffer<AkBillboard>(n);
        let mut width: USize = 1;
        let mut flip: Bool = false;
        while width < n {
            if flip { ak_billboard_sort_pass(&scratch,items,width); }
            else { ak_billboard_sort_pass(&*items,&mut scratch,width); }
            flip = !flip; width = width*2;
        }
        if flip { *items = move scratch; }
    }

    fn ak_billboards(world: &AkWorld, library: &AkMeshLibrary, camera: AkRasterCamera, ortho: Bool) -> Buffer<AkBillboard> {
        return ak_billboard_batch(world,library,camera,ortho,false);
    }

    fn ak_billboard_batch(world: &AkWorld, library: &AkMeshLibrary, camera: AkRasterCamera, ortho: Bool, gpu: Bool) -> Buffer<AkBillboard> {
        let mut items: Buffer<AkBillboard> = buffer<AkBillboard>(0);
        let count: USize = ak_raster_instance_count(world,&library.selection);
        for row in 0..count {
            let id: U32 = ak_raster_instance_id(world,&library.selection,row);
            let slot: USize = cast<USize>(id)-1;
            let entity: &AkEntity = &world.entities[slot];
            if gpu && (entity.vfx.shape != 0 || entity.vfx.blend == 1) && entity.vfx.cpu == 0 { continue; }
            if entity.emitter.mode == 0 || (entity.components & U32(81)) != 17 || !ak_ecs_visible(entity) ||
                slot >= len(&library.bindings) || library.bindings[slot].mesh == 0 { continue; }
            let t: AkEulerTransform = entity.transform.value;
            let position: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(ak_ecs_position(entity),camera.position,1024.0));
            let rotation: AkQuat = ak_geo_quat_multiply(camera.view,ak_transform_quat_from_euler(t.rotation));
            let scale: F32 = ak_geo_max_scalar(abs(t.scale.x),ak_geo_max_scalar(abs(t.scale.y),abs(t.scale.z)));
            let span: AkParticleSpan = ak_vfx_span(entity,library.canvas_time);
            let material: USize = library.bindings[slot].material;
            let surface: AkMeshMaterial = library.materials[material];
            for i in 0..span.count {
                if len(&items) >= 65536 { break; }
                let p: AkParticle = ak_vfx_sample(entity.emitter,entity.vfx,span,i,false);
                let half: F32 = p.size*scale*0.5;
                let center: AkVec3 = ak_geo_add(position,ak_geo_rotate(rotation,ak_raster_product(p.offset,t.scale)));
                if !ak_geo_vec_finite(center) || !is_finite(half) || half <= 0.000001 ||
                    center.z < camera.near || center.z > camera.far { continue; }
                let mut z: F32 = center.z;
                if ortho { z = 1.0; }
                if abs(center.x) > camera.tangent_x*z+half*1.415 || abs(center.y) > camera.tangent_y*z+half*1.415 { continue; }
                let mut color: AkVec3 = p.color;
                let mut alpha: F32 = p.alpha;
                if material != 0 {
                    color = ak_geo_add(ak_raster_product(color,surface.diffuse),surface.surface.emission);
                    alpha = alpha*surface.surface.opacity;
                }
                if alpha >= 0.00196 { push(&mut items,AkBillboard(id,material,center,half,p.angle,color,alpha,entity.vfx.blend != 0,entity.vfx.shape == 6 && surface.texture.index == 0)); }
            }
            if len(&items) >= 65536 { break; }
        }
        ak_billboard_sort(&mut items);
        return move items;
    }

    fn ak_raster_mix(dst: U32, color: AkVec3, alpha: F32, linear: &Array<F32,256>) -> U32 {
        let a: F32 = 1.0-alpha;
        let r: F32 = linear[cast<USize>((dst >> 16) & 255)]*a+color.x*alpha;
        let g: F32 = linear[cast<USize>((dst >> 8) & 255)]*a+color.y*alpha;
        let b: F32 = linear[cast<USize>(dst & 255)]*a+color.z*alpha;
        return U32(0xff000000) | (ak_texture_srgb(r) << 16) | (ak_texture_srgb(g) << 8) | ak_texture_srgb(b);
    }

    fn ak_raster_fx_pixel(frame: &mut AkFrameBuffer, at: USize, rgb: AkVec3, alpha: F32, additive: Bool, linear: &Array<F32,256>) -> Unit {
        if additive {
            let glow: AkVec3 = ak_geo_scale(rgb,alpha);
            let result: AkVec3 = ak_geo_add(ak_raster_decode_pixel(frame.pixels[at],linear),glow);
            frame.pixels[at] = ak_raster_mix(0,result,1.0,linear);
            if len(&frame.hdr) != 0 { frame.hdr[at] = ak_geo_add(frame.hdr[at],glow); }
        } else {
            frame.pixels[at] = ak_raster_mix(frame.pixels[at],rgb,alpha,linear);
            if len(&frame.hdr) != 0 { frame.hdr[at] = ak_raster_lerp(frame.hdr[at],rgb,alpha); }
        }
    }

    fn ak_raster_ribbons(frame: &mut AkFrameBuffer, world: &AkWorld, library: &AkMeshLibrary, camera: AkRasterCamera, pass_: &mut AkRasterPass) -> Unit {
        let mut strip: AkRibbon = zero<AkRibbon>();
        let mut material: AkMeshMaterial = library.materials[0];
        material.diffuse = AkVec3(1.0,1.0,1.0); material.surface.particle = true; material.surface.blend = true;
        material.surface.opacity = 1.0; material.texture = ak_texture_map();
        pass_.forward = true;
        for j in 0..len(&world.tracers) {
            let quad: Array<AkRibbonVertex,4> = ak_tracer_quad(world.tracers[j],camera,pass_.orthographic);
            material.effect = 1;
            pass_.entity = 0;
            let mut a: AkRasterVertex = zero<AkRasterVertex>(); let mut b: AkRasterVertex = zero<AkRasterVertex>();
            for i in 0..4 {
                let v: AkRibbonVertex = quad[i];
                let c: AkRasterVertex = AkRasterVertex(v.p,v.color,cast<F64>(v.side),cast<F64>(v.opacity));
                if i >= 2 { ak_raster_triangle_pass(frame,camera,a,b,c,material,library,pass_); }
                a = b; b = c;
            }
        }
        for row in 0..len(&world.trails) {
            let at: USize = world.trails[row]; let e: &AkEntity = &world.entities[at];
            ak_ribbon(&mut strip,e,camera,library.canvas_time,pass_.orthographic);
            pass_.entity = cast<U32>(at+1);
            material.effect = e.trail.kind;
            let mut a: AkRasterVertex = zero<AkRasterVertex>(); let mut b: AkRasterVertex = zero<AkRasterVertex>();
            for i in 0..len(&strip.vertices) {
                let v: AkRibbonVertex = strip.vertices[i];
                let c: AkRasterVertex = AkRasterVertex(v.p,v.color,cast<F64>(v.side),cast<F64>(v.opacity));
                if i >= 2 { ak_raster_triangle_pass(frame,camera,a,b,c,material,library,pass_); }
                a = b; b = c;
            }
        }
        pass_.forward = false;
    }

    fn ak_raster_billboard(frame: &mut AkFrameBuffer, b: AkBillboard, library: &AkMeshLibrary, camera: AkRasterCamera,
        pass_: &mut AkRasterPass) -> Unit {
        let fw: F32 = cast<F32>(frame.width);
        let fh: F32 = cast<F32>(frame.height);
        let map: AkTextureMap = library.materials[b.material].texture;
        let mut z: F32 = b.center.z;
        let mut depth: F32 = (1.0-camera.near/z)/(1.0-camera.near/camera.far);
        if pass_.orthographic { depth = (z-camera.near)/(camera.far-camera.near); z = 1.0; }
        if camera.reversed_z { depth = 1.0-depth; }
        let sx: F32 = fw*0.5/(camera.tangent_x*z);
        let sy: F32 = fh*0.5/(camera.tangent_y*z);
        let cx: F32 = fw*0.5+b.center.x*sx;
        let cy: F32 = fh*0.5-b.center.y*sy;
        let rx: F32 = sx*b.half;
        let ry: F32 = sy*b.half;
        if !is_finite(cx+rx) || !is_finite(cy+ry) || rx < 0.001 || ry < 0.001 { return; }
        let c: F32 = cos(b.angle);
        let s: F32 = sin(b.angle);
        let radius: F32 = abs(c)+abs(s);
        let x0: USize = cast<USize>(floor(ak_math_clamp(cx-rx*radius,0.0,fw)));
        let x1: USize = cast<USize>(ceil(ak_math_clamp(cx+rx*radius,0.0,fw)));
        let y0: USize = cast<USize>(floor(ak_math_clamp(cy-ry*radius,0.0,fh)));
        let y1: USize = cast<USize>(ceil(ak_math_clamp(cy+ry*radius,0.0,fh)));
        for y in y0..y1 {
            let dy: F32 = (cast<F32>(y)+0.5-cy)/ry;
            for x in x0..x1 {
                let at: USize = y*frame.width+x;
                if (camera.reversed_z && depth <= frame.depth[at]) || (!camera.reversed_z && depth >= frame.depth[at]) { continue; }
                let dx: F32 = (cast<F32>(x)+0.5-cx)/rx;
                let mut alpha: F32 = b.alpha;
                let mut color: AkVec3 = b.color;
                if map.index == 0 {
                    let mut falloff: F32 = 1.0-dx*dx-dy*dy;
                    if b.flame {
                        let h: F32 = dy*c+dx*s;
                        let w: F32 = (dx*c-dy*s+h*(1.0-h*h)*(0.46-abs(h)*0.82))*(1.85-0.65*h);
                        falloff = 1.0-h*h-w*w;
                    }
                    if falloff <= 0.0 { continue; }
                    alpha = alpha*falloff*falloff;
                } else {
                    let u: F32 = (dx*c-dy*s+1.0)*0.5;
                    let v: F32 = (dy*c+dx*s+1.0)*0.5;
                    if u < 0.0 || v < 0.0 || u >= 1.0 || v >= 1.0 { continue; }
                    let texel: AkTextureSample = ak_texture_sample(&library.textures[map.index],map,cast<F64>(u),cast<F64>(v),1.0,&library.linear);
                    if texel.alpha <= 0.0 { continue; }
                    color = ak_raster_product(color,ak_geo_scale(texel.color,1.0/texel.alpha));
                    alpha = alpha*texel.alpha;
                }
                ak_raster_fx_pixel(frame,at,color,alpha,b.additive,&library.linear);
                if pass_.picking && alpha >= 0.05 { pass_.ids[at] = b.id; }
            }
        }
    }

    fn ak_raster_sun(world: &AkWorld, origin: AkWorldPosition, library: &AkMeshLibrary) -> Buffer<AkRasterLight> {
        let mut lights: Buffer<AkRasterLight> = ak_raster_selected_lights(world,origin,&library.selection);
        if !world.weather.enabled { return move lights; }
        let sky: AkSkyFrame = ak_sky_frame(world.weather,origin,library.canvas_time);
        let ambient: AkVec3 = ak_sky_ambient(sky);
        if len(&lights) > 0 { lights[0].ambient = ambient; }
        let mut sun: AkRasterLight = AkRasterLight(AkEntityLight(0,sky.strength,sky.tint,1.0,0.0,0.0),
            zero<AkVec3>(),ak_geo_scale(sky.sun,-1.0),ambient,origin,false,true);
        if sky.sun.y < -0.045 {
            sun.data_.intensity = 0.21*ak_sky_fade(0.045,0.35,sky.moon.y)*sky.phase;
            sun.data_.color = AkVec3(0.47,0.68,1.0);
            sun.forward = ak_geo_scale(sky.moon,-1.0);
        }
        for i in 0..len(&lights) {
            if lights[i].data_.kind == 0 { lights[i] = sun; return move lights; }
        }
        push(&mut lights,sun);
        return move lights;
    }

    fn ak_akari_stamp(world: &AkWorld, library: &AkMeshLibrary, lighting: &mut U64, motion: &mut U64, light_motion: &mut U64) -> U64 {
        let mut stamp: U64 = cast<U64>(len(&library.materials))+cast<U64>(len(&library.meshes))*65537;
        stamp = wrapping_mul(stamp ^ library.generation,U64(1099511628211));
        stamp = wrapping_mul(stamp ^ library.geometry_epoch,U64(1099511628211));
        if library.selection.enabled {
            stamp = wrapping_mul(stamp ^ U64(1),U64(1099511628211));
            for i in 0..len(&library.selection.lights) {
                stamp = wrapping_mul(stamp ^ cast<U64>(library.selection.lights[i]),U64(1099511628211));
            }
            stamp = wrapping_mul(stamp ^ cast<U64>(len(&library.selection.lights)),U64(1099511628211));
            for i in 0..len(&library.selection.meshes) {
                stamp = wrapping_mul(stamp ^ cast<U64>(library.selection.meshes[i]),U64(1099511628211));
            }
        }
        for i in 0..len(&world.order) {
            let id: USize = cast<USize>(world.order[i])-1;
            let entity: &AkEntity = &world.entities[id];
            if (entity.components & U32(24)) == 0 { continue; }
            let t: AkEulerTransform = entity.transform.value;
            let mut item: U64 = cast<U64>(world.order[i]);
            item = wrapping_mul(item ^ cast<U64>(entity.components),U64(1099511628211));
            if entity.decal.kind == 4 || entity.emitter.mode != 0 || !ak_ecs_visible(entity) { item = item ^ U64(1); }
            if id < len(&library.bindings) {
                let b: AkMeshBinding = library.bindings[id];
                item = item ^ cast<U64>(b.material) ^ (cast<U64>(b.mesh) << 32);
            }
            if (entity.components & U32(8)) != 0 {
                let fields: Array<F32,7> = array<Array<F32,7>>(entity.light.range,entity.light.inner,entity.light.outer,
                    entity.light.intensity,entity.light.color.x,entity.light.color.y,entity.light.color.z);
                *lighting = wrapping_mul(*lighting ^ item ^ cast<U64>(entity.light.kind),U64(1099511628211));
                for j in 0..7 { *lighting = wrapping_mul(*lighting ^ cast<U64>(bits(fields[j])),U64(1099511628211)); }
            }
            if (entity.components & U32(16)) != 0 {
                stamp = wrapping_mul(stamp ^ item,U64(1099511628211));
                stamp = wrapping_mul(stamp ^ cast<U64>(entity.playback.clip),U64(1099511628211));
                stamp = wrapping_mul(stamp ^ cast<U64>(bits(entity.playback.rate)),U64(1099511628211));
                stamp = wrapping_mul(stamp ^ cast<U64>(bits(entity.playback.start)),U64(1099511628211));
            }
            let pos: AkWorldPosition = ak_ecs_position(entity);
            let low: I64 = -9223372036854775807 - 1;
            item = wrapping_mul(item ^ ak_world_cell_span(low,pos.cell.x),U64(1099511628211));
            item = wrapping_mul(item ^ ak_world_cell_span(low,pos.cell.y),U64(1099511628211));
            item = wrapping_mul(item ^ ak_world_cell_span(low,pos.cell.z),U64(1099511628211));
            let data_: Array<F32,9> = array<Array<F32,9>>(cast<F32>(pos.x),cast<F32>(pos.y),cast<F32>(pos.z),
                t.rotation.x,t.rotation.y,t.rotation.z,t.scale.x,t.scale.y,t.scale.z);
            for j in 0..9 { item = wrapping_mul(item ^ cast<U64>(bits(data_[j])),U64(1099511628211)); }
            if (entity.components & U32(16)) != 0 {
                if ak_ecs_driven(entity) { *motion = wrapping_mul(*motion ^ item,U64(1099511628211)); }
                else { stamp = wrapping_mul(stamp ^ item,U64(1099511628211)); }
            }
            if (entity.components & U32(8)) != 0 {
                if ak_ecs_driven(entity) { *light_motion = wrapping_mul(*light_motion ^ item,U64(1099511628211)); }
                else { *lighting = wrapping_mul(*lighting ^ item,U64(1099511628211)); }
            }
        }
        return ak_voxel_materials(library,stamp);
    }

    // Transport settings never change the occupied surfaces.
    fn ak_volume_transport(world: &AkWorld) -> U64 {
        let mut stamp: U64 = 1;
        stamp = wrapping_mul(stamp ^ cast<U64>(bits(world.post.akari[0])),U64(1099511628211));
        stamp = wrapping_mul(stamp ^ cast<U64>(bits(world.post.akari[2])),U64(1099511628211));
        return stamp ^ cast<U64>(bits(world.post.values[12]));
    }

    // The editor stages one rigid volume at a time. The task owns every mesh,
    // material, texel and light it reads. It has no reference to the document.
    record AkVolumeInput repr(C) {
        g: AkAkariVolume; box_: AkFrustum; items: Buffer<AkVoxelItem>; post: AkPost;
        meshes: Buffer<AkMesh>; materials: Buffer<AkMeshMaterial>; textures: Buffer<AkTexture>;
        linear: Array<F32,256>; lights: Buffer<AkRasterLight>; lanes: USize;
    }
    record AkVolumeQueue repr(C) {
        pending: Bool; obsolete: Bool; disabled: Bool;
        request: Buffer<AkVolumeInput>; ready: Buffer<AkAkariVolume>; timing: AkPrepWorker;
    }

    fn ak_volume_build(data_: &mut AkVolumeInput, timing: &mut AkPrepWorker) -> Unit {
        timing.start = os_monotonic_ns();
        let mut lib: AkMeshLibrary = zero<AkMeshLibrary>();
        lib.meshes = move data_.meshes; lib.materials = move data_.materials; lib.textures = move data_.textures;
        lib.linear = data_.linear; lib.canvas_time = data_.g.seconds;
        lib.workers.lanes = data_.lanes;
        ak_frame_workers(&mut lib.workers,128,64);
        let g: &mut AkAkariVolume = &mut data_.g;
        g.index = buffer<U32>(g.size*g.size*g.size);
        ak_voxel_fill(g,&data_.items,&lib,data_.box_);
        timing.geometry = os_monotonic_ns();
        let cell: F32 = g.cell;
        let span: F32 = cast<F32>(g.size)*cell;
        ak_akari_direct(g,&data_.lights,cell,span);
        timing.direct = os_monotonic_ns();
        g.link_limit = data_.post.values[12];
        ak_akari_link_jobs(g,data_.post,&lib.workers);
        timing.links = os_monotonic_ns();
        let net: AkAkariNet = ak_akari_world_net();
        ak_akari_bounces(g,data_.post,&net,&lib.workers,false);
        timing.finish = os_monotonic_ns();
    }

    // TGE1 stores each authored level in a separate contiguous vertex span.
    // Use its actual triangles, UVs and material ranges, never the billboard.
    fn ak_voxel_plant(mesh: &AkMesh) -> Bool {
        return mesh.canopy.key != 0 && len(&mesh.rig.weights) == 0 && len(&mesh.levels) != 0 &&
            len(&mesh.levels[len(&mesh.levels)-1].indices) != 0;
    }

    fn ak_voxel_span(lod: &AkMeshLod, count: USize) -> AkVoxelRange {
        let mut first: USize = count;
        let mut end: USize = 0;
        for i in 0..len(&lod.indices) {
            let vertex: USize = cast<USize>(lod.indices[i]);
            if vertex < first { first = vertex; }
            if vertex >= end { end = vertex+1; }
        }
        return AkVoxelRange(first,end);
    }

    fn ak_voxel_compact(dst: &mut AkMesh, mesh: &AkMesh, span: AkVoxelRange) -> Unit {
        let lod: &AkMeshLod = &mesh.levels[len(&mesh.levels)-1];
        dst.bounds = mesh.bounds;
        resize(&mut dst.vertices,span.end-span.first);
        for k in span.first..span.end { dst.vertices[k-span.first] = mesh.vertices[k]; }
        resize(&mut dst.indices,len(&lod.indices));
        for k in 0..len(&lod.indices) { dst.indices[k] = lod.indices[k]-cast<U32>(span.first); }
        for k in 0..len(&lod.ranges) {
            if lod.ranges[k].count != 0 { push(&mut dst.ranges,lod.ranges[k]); }
        }
    }

    fn ak_volume_copy(input: &mut AkVolumeInput, lib: &AkMeshLibrary) -> Bool {
        // Limit duplicate asset storage. Large or skinned sets use the synchronous path.
        let mut cost: USize = len(&lib.materials)*size_of<AkMeshMaterial>()+len(&lib.meshes)*size_of<AkMesh>()+
            len(&lib.textures)*size_of<AkTexture>()+len(&input.items)*size_of<AkVoxelItem>();
        let limit: USize = 33554432;
        if cost > limit { return false; }
        let mut used: Buffer<U8> = buffer<U8>(len(&lib.meshes));
        let mut mats: Buffer<U8> = buffer<U8>(len(&lib.materials));
        for i in 0..len(&input.items) {
            let binding: AkMeshBinding = input.items[i].instance.binding;
            let m: &AkMesh = &lib.meshes[binding.mesh];
            if len(&m.rig.weights) != 0 { return false; }
            if binding.material != 0 || len(&m.ranges) == 0 { mats[binding.material] = 1; }
            else if used[binding.mesh] != 2 {
                for k in 0..len(&m.ranges) { mats[m.ranges[k].material] = 1; }
                used[binding.mesh] = 2;
            }
            if used[binding.mesh] == 0 { used[binding.mesh] = 1; }
        }
        let mut images: Buffer<U8> = buffer<U8>(len(&lib.textures));
        for i in 0..len(&mats) {
            if mats[i] == 0 { continue; }
            let id: USize = lib.materials[i].texture.index;
            if id != 0 { images[id] = 1; }
        }
        let mut spans: Buffer<AkVoxelRange> = buffer<AkVoxelRange>(len(&used));
        for i in 0..len(&used) {
            if used[i] == 0 { continue; }
            let m: &AkMesh = &lib.meshes[i];
            if ak_voxel_plant(m) {
                let lod: &AkMeshLod = &m.levels[len(&m.levels)-1];
                let span: AkVoxelRange = ak_voxel_span(lod,len(&m.vertices));
                spans[i] = span;
                cost = cost+(span.end-span.first)*size_of<AkMeshVertex>()+len(&lod.indices)*4+
                    len(&lod.ranges)*size_of<AkMeshRange>();
                if cost > limit { return false; }
                continue;
            }
            cost = cost+len(&m.vertices)*size_of<AkMeshVertex>()+len(&m.indices)*4+
                len(&m.meshlets)*size_of<AkMeshlet>()+len(&m.ranges)*size_of<AkMeshRange>();
            if cost > limit { return false; }
        }
        for i in 0..len(&images) {
            if images[i] == 0 { continue; }
            // The software voxelizer always samples footprint 1, i.e. level 0.
            if len(&lib.textures[i].levels) == 0 { return false; }
            let top: AkTextureLevel = lib.textures[i].levels[0];
            cost = cost+top.width*top.height*4+size_of<AkTextureLevel>();
            if cost > limit { return false; }
        }
        input.linear = lib.linear;
        resize(&mut input.materials,len(&mats));
        for i in 0..len(&mats) { if mats[i] != 0 { input.materials[i] = lib.materials[i]; } }
        resize(&mut input.meshes,len(&used));
        for i in 0..len(&used) {
            if used[i] == 0 { continue; }
            let m: &AkMesh = &lib.meshes[i];
            let dst: &mut AkMesh = &mut input.meshes[i];
            if spans[i].end != 0 { ak_voxel_compact(dst,m,spans[i]); continue; }
            dst.bounds = m.bounds;
            resize(&mut dst.vertices,len(&m.vertices));
            for k in 0..len(&m.vertices) { dst.vertices[k] = m.vertices[k]; }
            resize(&mut dst.indices,len(&m.indices));
            for k in 0..len(&m.indices) { dst.indices[k] = m.indices[k]; }
            resize(&mut dst.ranges,len(&m.ranges));
            for k in 0..len(&m.ranges) { dst.ranges[k] = m.ranges[k]; }
            resize(&mut dst.meshlets,len(&m.meshlets));
            for k in 0..len(&m.meshlets) { dst.meshlets[k] = m.meshlets[k]; }
        }
        resize(&mut input.textures,len(&images));
        for i in 0..len(&images) {
            if images[i] == 0 { continue; }
            let t: &AkTexture = &lib.textures[i];
            let dst: &mut AkTexture = &mut input.textures[i];
            dst.raw = t.raw; dst.options = t.options;
            let top: AkTextureLevel = t.levels[0];
            push(&mut dst.levels,AkTextureLevel(0,top.width,top.height));
            resize(&mut dst.pixels,top.width*top.height);
            for k in 0..len(&dst.pixels) { dst.pixels[k] = t.pixels[top.offset+k]; }
        }
        return true;
    }

    fn ak_akari_volume_update(g: &mut AkAkariVolume, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary) -> Unit {
        let mut q: AkVolumeQueue = zero<AkVolumeQueue>();
        let mut prep: AkPerfPrep = zero<AkPerfPrep>();
        ak_volume_update(g,world,camera,lib,&mut q,false,&mut prep,0);
    }

    fn ak_volume_update(g: &mut AkAkariVolume, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary,
        q: &mut AkVolumeQueue, smooth: Bool, prep: &mut AkPerfPrep, begin: U64) -> U64 {
        return ak_volume_prepare(g,world,camera,lib,q,smooth,false,prep,begin);
    }

    // Move the snapped grid towards the view so a larger part of the
    // allocated resolution is useful. A 28% margin remains behind the eye.
    fn ak_volume_look(camera: AkRasterCamera, span: F32) -> AkVec3 {
        return ak_geo_rotate(ak_akari_inverse(camera.view),AkVec3(0.0,0.0,span*0.22));
    }

    fn ak_volume_drift(g: &AkAkariVolume, camera: AkRasterCamera, span: F32) -> F32 {
        let delta: AkVec3 = ak_world_relative(camera.position,g.anchor,1024.0);
        return ak_geo_length_squared(ak_geo_add(delta,ak_geo_subtract(ak_volume_look(camera,span),g.look)));
    }

    fn ak_volume_prepare(g: &mut AkAkariVolume, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary,
        q: &mut AkVolumeQueue, smooth: Bool, background: Bool, prep: &mut AkPerfPrep, begin: U64) -> U64 {
        let post: AkPost = world.post;
        if !ak_akari_enabled(post) || post.akari[3] <= 0.0 || (post.values[10] == 0.0 && post.akari[7] == 0.0) {
            if g.size != 0 { *g = zero<AkAkariVolume>(); }
            q.obsolete = true;
            resize(&mut q.ready,0);
            return ak_prep_end(prep,6,begin);
        }
        let size: USize = 64+32*cast<USize>(post.akari[13]);
        let cell: F32 = post.akari[14];
        let span: F32 = cast<F32>(size)*cell;
        let distance: F32 = ak_volume_drift(&*g,camera,span);
        let transport: U64 = ak_volume_transport(world);
        let mut lighting: U64 = 1;
        let mut motion: U64 = 1;
        let mut light_motion: U64 = 1;
        let stamp: U64 = ak_akari_stamp(world,lib,&mut lighting,&mut motion,&mut light_motion);
        let compatible: Bool = g.size == size && g.cell == cell && g.stamp == stamp;
        let same: Bool = compatible && distance < span*span*0.015625;
        let w: AkWeather = world.weather;
        let mut sky: U64 = 0;
        if w.enabled {
            sky = 1;
            let fields: Array<F32,4> = array<Array<F32,4>>(w.hour,w.cycle,w.clouds,w.haze);
            for i in 0..4 { sky = wrapping_mul(sky ^ cast<U64>(bits(fields[i])),U64(1099511628211)); }
        }
        // The indirect field is a time sample. Never advance the pose clock
        // merely because lighting changed. Paused edits remain immediate.
        let age: F64 = lib.canvas_time-g.pose_time;
        let paused: Bool = lib.canvas_time <= g.seen;
        g.seen = lib.canvas_time;
        let pose: Bool = (motion != g.motion || (g.animated && age != 0.0)) && (paused || age >= 0.1);
        let relight: Bool = light_motion != g.light_motion && (paused || lib.canvas_time-g.seconds >= 0.1);
        let fresh: Bool = !relight && transport == g.transport && g.sky_key == sky && g.lighting == lighting && lib.canvas_time >= g.seconds &&
            (!w.enabled || w.cycle <= 0.0 || lib.canvas_time-g.seconds < 0.75);
        // Only camera motion may reuse the previous field. On a cut, edit or
        // loss of coverage, refresh immediately and discard the outdated task.
        let movable: Bool = smooth && !q.disabled && compatible && fresh && !g.animated && !pose && !lib.workers.serial;
        // A cold interactive viewport has no old field to expose. It can
        // render the regular screen solution until the owned snapshot arrives.
        let cold: Bool = background && g.size == 0 && !q.disabled && !lib.workers.serial;
        let mut can_scroll: Bool = cold || (movable && distance < span*span*0.0625);
        if !cold && (!movable || same) { q.obsolete = true; }
        if len(&q.ready) != 0 {
            let done: Buffer<AkAkariVolume> = move q.ready;
            q.ready = buffer<AkAkariVolume>(0);
            let next: AkAkariVolume = move done[0];
            prep.worker = q.timing;
            let remaining: F32 = ak_volume_drift(&next,camera,span);
            if !q.obsolete && next.transport == transport && next.stamp == stamp && next.lighting == lighting && next.motion == motion && next.light_motion == light_motion && next.sky_key == sky && next.size == size && next.cell == cell &&
                lib.canvas_time >= next.seconds && (!w.enabled || w.cycle <= 0.0 || lib.canvas_time-next.seconds < 0.75) &&
                (cold || remaining < distance) && remaining < span*span*0.0625 {
                *g = move next;
                g.seen = lib.canvas_time;
                if remaining < span*span*0.015625 {
                    prep.action = 7;
                    return ak_prep_end(prep,6,begin);
                }
                // Motion overtook the worker. Queue the latest eye even if input has stopped.
                can_scroll = true;
            }
        }
        if same && fresh && !pose { prep.action = 1; return ak_prep_end(prep,6,begin); }
        let mut mark: U64 = ak_prep_end(prep,6,begin);
        if can_scroll {
            if q.pending { prep.action = 6; return mark; }
            let mut input: AkVolumeInput = zero<AkVolumeInput>();
            input.box_ = ak_akari_grid(&mut input.g,camera,size,cell,span);
            input.g.light_motion = light_motion; input.g.seen = lib.canvas_time; input.g.transport = transport;
            input.g.lighting = lighting; input.g.motion = motion; input.g.pose_time = lib.canvas_time;
            input.g.stamp = stamp; input.g.sky_key = sky; input.g.seconds = lib.canvas_time;
            input.items = ak_voxel_items(world,camera,lib,input.box_);
            if ak_volume_copy(&mut input,lib) {
                input.lights = ak_raster_sun(world,camera.position,lib);
                input.post = post; input.lanes = lib.workers.lanes;
                if input.lanes > 4 { input.lanes = 4; }
                q.obsolete = false; q.pending = true;
                push(&mut q.request,move input);
                prep.action = 5;
                return ak_prep_end(prep,7,mark);
            }
        }
        q.obsolete = true;
        prep.action = 4;
        if !same || pose {
            g.pose_time = lib.canvas_time; g.motion = motion;
            prep.action = 2;
            if compatible && !same { prep.action = 3; }
            ak_akari_geometry(g,world,camera,lib,size,cell,span);
            mark = ak_prep_end(prep,7,mark);
        }
        if g.link_limit != post.values[12] { g.links = buffer<U32>(0); g.link_limit = post.values[12]; }
        g.transport = transport;
        g.stamp = stamp; g.sky_key = sky; g.seconds = lib.canvas_time; g.lighting = lighting; g.light_motion = light_motion;
        let lights: Buffer<AkRasterLight> = ak_raster_sun(world,g.anchor,lib);
        ak_akari_direct(g,&lights,cell,span);
        mark = ak_prep_end(prep,8,mark);
        let net: AkAkariNet = ak_akari_world_net();
        let reuse: Bool = len(&g.links) == len(&g.voxels)*(8+cast<USize>(post.akari[0])*6);
        if !reuse {
            ak_akari_link_jobs(g,post,&lib.workers);
            mark = ak_prep_end(prep,9,mark);
        }
        ak_akari_bounces(g,post,&net,&lib.workers,reuse);
        return ak_prep_end(prep,10,mark);
    }

    record AkVoxelItem repr(C) { slot: USize; instance: AkRasterInstance; playback: AkPlayback; }
    record AkVoxelGrid repr(C) { size: USize; cell: F32; start: AkVec3; box_: AkFrustum; seconds: F64; }
    record AkVoxelRange repr(C) { first: USize; end: USize; }

    // DDGI and AKARI both use axis-aligned world volumes. Keep the exact
    // visibility and source order for the hash and the ensuing voxel pass.
    fn ak_voxel_items(world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary, box_: AkFrustum) -> Buffer<AkVoxelItem> {
        let view: AkMat4 = ak_geo_mat_from_quat(ak_geo_quat_identity());
        let batch: Buffer<AkRasterInstance> = ak_raster_batch(world,lib,camera,box_,view);
        let mut items: Buffer<AkVoxelItem> = buffer<AkVoxelItem>(0);
        for row in 0..ak_raster_instance_count(world,&lib.selection) {
            let slot: USize = cast<USize>(ak_raster_instance_id(world,&lib.selection,row))-1;
            if lib.ground.active && lib.ground.streamed && slot+1 == lib.ground.owner { continue; }
            let mut item: AkRasterInstance = zero<AkRasterInstance>();
            if len(&batch) != 0 { item = batch[row]; }
            else { item = ak_raster_instance(&world.entities[slot],slot,camera,lib,box_,view); }
            // The sward mesh lives on y=0 until the vertex stage. Its actual
            // support is already present as terrain. Never build a phantom
            // occluder across the entire meadow, including below the lake.
            if item.visible && !lib.meshes[item.binding.mesh].canopy.ground_cover {
                push(&mut items,AkVoxelItem(slot,item,world.entities[slot].playback));
            }
        }
        if lib.ground.active {
            for i in 0..len(&lib.ground.tiles) {
                if lib.ground.tiles[i].static_owner != 0 { continue; }
                let item: AkRasterInstance = ak_raster_ground(lib.ground.tiles[i].shape,camera,lib,box_,view);
                if item.visible { push(&mut items,AkVoxelItem(lib.ground.owner-1,item,zero<AkPlayback>())); }
            }
        }
        return move items;
    }

    fn ak_voxel_range(g: &mut AkAkariVolume, span: AkVoxelRange, grid: AkVoxelGrid, items: &Buffer<AkVoxelItem>,
        meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>, textures: &Buffer<AkTexture>, linear: &Array<F32,256>) -> Unit {
        let view: AkMat4 = ak_geo_mat_from_quat(ak_geo_quat_identity());
        let mut points: Buffer<AkVec3> = buffer<AkVec3>(0);
        let mut reduced: Buffer<AkMesh> = buffer<AkMesh>(0);
        for row in span.first..span.end {
            let item: AkRasterInstance = items[row].instance;
            let mesh: &AkMesh = &meshes[item.binding.mesh];
            let m: AkMat4 = ak_transform_trs(item.object.translation,item.object.rotation,item.object.scale);
            if ak_voxel_plant(mesh) {
                if len(&reduced) == 0 { resize(&mut reduced,len(meshes)); }
                let id: USize = item.binding.mesh;
                if len(&reduced[id].indices) == 0 {
                    let level: AkVoxelRange = ak_voxel_span(&mesh.levels[len(&mesh.levels)-1],len(&mesh.vertices));
                    ak_voxel_compact(&mut reduced[id],mesh,level);
                }
                ak_akari_voxel_batch(g,&reduced[id],m,item.binding.material,materials,textures,linear,&mut points);
                continue;
            }
            let pose: AkMeshSubset = ak_raster_pose(mesh,item.object,grid.box_,view,items[row].playback,grid.seconds);
            if pose.filtered { ak_akari_voxel_batch(g,&pose.data_,m,item.binding.material,materials,textures,linear,&mut points); }
            else { ak_akari_voxel_batch(g,mesh,m,item.binding.material,materials,textures,linear,&mut points); }
        }
    }

    fn ak_voxel_job(i: USize, ranges: &Buffer<AkVoxelRange>, grid: AkVoxelGrid, items: &Buffer<AkVoxelItem>,
        meshes: &Buffer<AkMesh>, materials: &Buffer<AkMeshMaterial>, textures: &Buffer<AkTexture>,
        linear: &Array<F32,256>) -> Buffer<AkAkariVoxel> guarantees(ThreadSafe) {
        let mut g: AkAkariVolume = zero<AkAkariVolume>();
        g.size = grid.size; g.start = grid.start; g.cell = grid.cell;
        g.index = buffer<U32>(grid.size*grid.size*grid.size);
        ak_voxel_range(&mut g,ranges[i],grid,items,meshes,materials,textures,linear);
        return move g.voxels;
    }

    fn ak_voxel_fill(g: &mut AkAkariVolume, items: &Buffer<AkVoxelItem>, lib: &AkMeshLibrary, box_: AkFrustum) -> Unit {
        let grid: AkVoxelGrid = AkVoxelGrid(g.size,g.cell,g.start,box_,lib.canvas_time);
        let mut indices: USize = 0;
        for row in 0..len(items) {
            let mesh: &AkMesh = &lib.meshes[items[row].instance.binding.mesh];
            if len(&mesh.rig.weights) != 0 { g.animated = true; }
            indices = saturating_add(indices,len(&mesh.indices));
        }
        // Limit scratch to four workers and avoid a second grid on sparse scenes.
        let mut lanes: USize = lib.workers.lanes;
        if lanes > 4 { lanes = 4; }
        if lanes < 2 || len(&lib.workers.pool) == 0 || len(items) < 32 || indices < 12288 || g.size > 128 {
            ak_voxel_range(g,AkVoxelRange(0,len(items)),grid,items,&lib.meshes,&lib.materials,&lib.textures,&lib.linear);
            return;
        }
        let mut ranges: Buffer<AkVoxelRange> = buffer<AkVoxelRange>(0);
        let mut first: USize = 0;
        let mut cost: USize = 0;
        for row in 0..len(items) {
            cost = saturating_add(cost,len(&lib.meshes[items[row].instance.binding.mesh].indices));
            if (lanes > 1 && cost >= indices/lanes) || row+1 == len(items) {
                push(&mut ranges,AkVoxelRange(first,row+1));
                first = row+1;
                indices = indices-cost; cost = 0;
                if lanes > 1 { lanes = lanes-1; }
            }
        }
        let parts: Buffer<Buffer<AkAkariVoxel>> = parallel_map(&lib.workers.pool[0],0,len(&ranges),1,ak_voxel_job,
            &ranges,grid,items,&lib.meshes,&lib.materials,&lib.textures,&lib.linear);
        // Merge in source order. Equal distance keeps the earlier surface,
        // including the original cell index used by the GPU and ray links.
        for i in 0..len(&parts) {
            for j in 0..len(&parts[i]) {
                let v: AkAkariVoxel = parts[i][j];
                let id: USize = ak_akari_index(v.point,g.size);
                let old: USize = cast<USize>(g.index[id]);
                if old == 0 {
                    push(&mut g.voxels,v);
                    g.index[id] = cast<U32>(len(&g.voxels));
                } else if v.error < g.voxels[old-1].error { g.voxels[old-1] = v; }
            }
        }
    }

    fn ak_voxel_materials(library: &AkMeshLibrary, seed: U64) -> U64 {
        let mut stamp: U64 = seed;
        for i in 0..len(&library.materials) {
            let m: AkMeshMaterial = library.materials[i];
            let data_: Array<F32,12> = array<Array<F32,12>>(m.diffuse.x,m.diffuse.y,m.diffuse.z,m.surface.emission.x,m.surface.emission.y,
                m.surface.emission.z,m.surface.opacity,m.surface.metallic,m.texture.scale_u,m.texture.scale_v,m.texture.offset_u,m.texture.offset_v);
            for j in 0..12 { stamp = wrapping_mul(stamp ^ cast<U64>(bits(data_[j])),U64(1099511628211)); }
            stamp = wrapping_mul(stamp ^ cast<U64>(m.texture.index),U64(1099511628211));
            if m.texture.clamp_ { stamp = stamp ^ U64(1); }
            if ak_material_blends(m.surface) || m.surface.particle { stamp = stamp ^ U64(2); }
        }
        return stamp;
    }

    fn ak_voxel_key(key: U64, row: AkVoxelItem, mesh: &AkMesh) -> U64 {
        let item: AkRasterInstance = row.instance;
        let t: AkRasterObject = item.object;
        let data_: Array<F32,10> = array<Array<F32,10>>(t.translation.x,t.translation.y,t.translation.z,
            t.rotation.x,t.rotation.y,t.rotation.z,t.rotation.w,t.scale.x,t.scale.y,t.scale.z);
        let mut stamp: U64 = wrapping_mul(key ^ cast<U64>(row.slot),U64(1099511628211));
        stamp = wrapping_mul(stamp ^ cast<U64>(item.binding.mesh),U64(1099511628211));
        stamp = wrapping_mul(stamp ^ cast<U64>(item.binding.material),U64(1099511628211));
        stamp = wrapping_mul(stamp ^ cast<U64>(len(&mesh.vertices)),U64(1099511628211));
        stamp = wrapping_mul(stamp ^ cast<U64>(len(&mesh.indices)),U64(1099511628211));
        for j in 0..10 { stamp = wrapping_mul(stamp ^ cast<U64>(bits(data_[j])),U64(1099511628211)); }
        return stamp;
    }

    fn ak_voxel_take(block: &mut AkVoxelBlock) -> AkVoxelBlock { return move *block; }
    fn ak_voxel_parts(data_: &mut Buffer<AkAkariVoxel>) -> Buffer<AkAkariVoxel> { return move *data_; }
    fn ak_voxel_damage(bounds: AkAabb, block: &AkVoxelBlock) -> AkAabb {
        let mut result: AkAabb = bounds;
        for i in 0..len(&block.surfaces) { result = ak_geo_expand(result,block.surfaces[i].point); }
        return result;
    }

    fn ak_voxel_pop(data_: &mut AkVoxelCache) -> AkVoxelCache { return move *data_; }

    // Keep contiguous runs so ties are resolved exactly as in the serial voxelizer.
    // A moving rigid object invalidates its run. Skinned poses are always evaluated.
    fn ak_voxel_incremental(g: &mut AkAkariVolume, items: &Buffer<AkVoxelItem>, lib: &AkMeshLibrary,
        box_: AkFrustum, world: &AkWorld) -> Unit {
        if len(items) < 8 || g.size > 128 {
            g.geometry = zero<AkVoxelCache>();
            ak_voxel_fill(g,items,lib,box_);
            return;
        }
        let grid: AkVoxelGrid = AkVoxelGrid(g.size,g.cell,g.start,box_,lib.canvas_time);
        let seed: U64 = ak_voxel_materials(lib,wrapping_mul(lib.generation,U64(1099511628211)) ^ lib.geometry_epoch);
        let mut old: Buffer<AkVoxelBlock> = move g.geometry.blocks;
        g.geometry.blocks = buffer<AkVoxelBlock>(0);
        g.geometry = zero<AkVoxelCache>();
        let mut ranges: Buffer<AkVoxelRange> = buffer<AkVoxelRange>(0);
        let mut dest: Buffer<USize> = buffer<USize>(0);
        let mut damage: AkAabb = ak_geo_empty_aabb();
        let mut row: USize = 0;
        while row < len(items) {
            let first: USize = row;
            let mut key: U64 = seed;
            let mut skin: Bool = false;
            while row < len(items) && row-first < 128 {
                let mesh: &AkMesh = &lib.meshes[items[row].instance.binding.mesh];
                let animated: Bool = len(&mesh.rig.weights) != 0;
                let dynamic: Bool = animated || ak_ecs_driven(&world.entities[items[row].slot]);
                if dynamic && first != row { break; }
                key = ak_voxel_key(key,items[row],mesh);
                skin = animated;
                if skin { g.animated = true; }
                row = row+1;
                if dynamic { break; }
            }
            let slot: USize = len(&g.geometry.blocks);
            if !skin && slot < len(&old) && old[slot].key == key && old[slot].first == items[first].slot {
                push(&mut g.geometry.blocks,ak_voxel_take(&mut old[slot]));
                g.geometry.hits = g.geometry.hits+1;
            } else {
                if g.size == 80 && slot < len(&old) { damage = ak_voxel_damage(damage,&old[slot]); }
                push(&mut g.geometry.blocks,AkVoxelBlock(items[first].slot,key,buffer<AkAkariVoxel>(0)));
                push(&mut ranges,AkVoxelRange(first,row));
                push(&mut dest,slot);
            }
        }
        g.geometry.misses = len(&ranges);
        let mut at: USize = 0;
        while at < len(&ranges) {
            let mut end: USize = at+4;
            if end > len(&ranges) { end = len(&ranges); }
            if end-at > 1 && len(&lib.workers.pool) != 0 && lib.workers.lanes > 1 {
                let mut parts: Buffer<Buffer<AkAkariVoxel>> = parallel_map(&lib.workers.pool[0],at,end,1,ak_voxel_job,
                    &ranges,grid,items,&lib.meshes,&lib.materials,&lib.textures,&lib.linear);
                for k in at..end { g.geometry.blocks[dest[k]].surfaces = ak_voxel_parts(&mut parts[k-at]); }
            } else {
                for k in at..end {
                    g.geometry.blocks[dest[k]].surfaces = ak_voxel_job(k,&ranges,grid,items,&lib.meshes,&lib.materials,&lib.textures,&lib.linear);
                }
            }
            at = end;
        }
        if g.size == 80 {
            for i in 0..len(&dest) { damage = ak_voxel_damage(damage,&g.geometry.blocks[dest[i]]); }
            if len(&g.geometry.blocks) < len(&old) {
                for i in len(&g.geometry.blocks)..len(&old) { damage = ak_voxel_damage(damage,&old[i]); }
            }
            g.geometry.dirty = damage;
        }
        let mut retained: USize = 0;
        for k in 0..len(&g.geometry.blocks) {
            let block: &AkVoxelBlock = &g.geometry.blocks[k];
            retained = retained+len(&block.surfaces);
            for j in 0..len(&block.surfaces) {
                let v: AkAkariVoxel = block.surfaces[j];
                let id: USize = ak_akari_index(v.point,g.size);
                let prev: USize = cast<USize>(g.index[id]);
                if prev == 0 {
                    push(&mut g.voxels,v);
                    g.index[id] = cast<U32>(len(&g.voxels));
                } else if v.error < g.voxels[prev-1].error { g.voxels[prev-1] = v; }
            }
        }
        if retained > 524288 { g.geometry = zero<AkVoxelCache>(); }
    }

    fn ak_akari_geometry(g: &mut AkAkariVolume, world: &AkWorld, camera: AkRasterCamera, lib: &AkMeshLibrary,
        size: USize, cell: F32, span: F32) -> Unit {
        let mut view: AkRasterCamera = camera;
        let same: Bool = g.size == size && g.cell == cell && ak_volume_drift(&*g,camera,span) < span*span*0.015625;
        let previous_start: AkVec3 = g.start;
        let previous_look: AkVec3 = g.look;
        if same { view.position = g.anchor; }
        else { g.geometry = zero<AkVoxelCache>(); }
        let previous: Buffer<AkAkariVoxel> = move g.voxels;
        let links: Buffer<U32> = move g.links;
        g.links = buffer<U32>(0);
        g.voxels = buffer<AkAkariVoxel>(0);
        let mut frustum: AkFrustum = ak_akari_grid(g,view,size,cell,span);
        if same {
            g.start = previous_start; g.look = previous_look;
            frustum = ak_vis_orthographic(g.start,ak_geo_add(g.start,ak_akari_grey(span)));
        }
        g.index = buffer<U32>(size*size*size);
        let items: Buffer<AkVoxelItem> = ak_voxel_items(world,view,lib,frustum);
        ak_voxel_incremental(g,&items,lib,frustum,world);
        let limit: F32 = world.post.values[12];
        let mut keep: Bool = same && g.link_limit == limit && len(&previous) == len(&g.voxels) &&
            len(&links) == len(&g.voxels)*(8+cast<USize>(world.post.akari[0])*6);
        g.link_limit = limit;
        if keep {
            for i in 0..len(&g.voxels) {
                let a: AkAkariVoxel = previous[i];
                let b: AkAkariVoxel = g.voxels[i];
                if a.point.x != b.point.x || a.point.y != b.point.y || a.point.z != b.point.z ||
                    a.normal.x != b.normal.x || a.normal.y != b.normal.y || a.normal.z != b.normal.z { keep = false; break; }
            }
        }
        if keep {
            g.links = move links;
            for i in 0..len(&g.voxels) {
                g.voxels[i].directions = previous[i].directions;
                g.voxels[i].sky = previous[i].sky;
                g.voxels[i].visibility = previous[i].visibility;
            }
        }
    }

    fn ak_akari_grid(g: &mut AkAkariVolume, camera: AkRasterCamera, size: USize, cell: F32, span: F32) -> AkFrustum {
        g.links = buffer<U32>(0);
        g.animated = false;
        g.anchor = camera.position;
        g.size = size; g.cell = cell;
        let eye: AkVec3 = ak_world_local_float(camera.position);
        g.look = ak_volume_look(camera,span);
        let aim: AkVec3 = ak_geo_add(eye,g.look);
        g.start = ak_geo_subtract(ak_geo_scale(AkVec3(floor(aim.x/cell),floor(aim.y/cell),floor(aim.z/cell)),cell),
            ak_geo_add(eye,ak_akari_grey(span*0.5)));
        return ak_vis_orthographic(g.start,ak_geo_add(g.start,ak_akari_grey(span)));
    }

    fn ak_akari_relight(g: &mut AkAkariVolume, world: &AkWorld, lib: &AkMeshLibrary, post: AkPost, cell: F32, span: F32) -> Unit {
        let lights: Buffer<AkRasterLight> = ak_raster_sun(world,g.anchor,lib);
        ak_akari_direct(g,&lights,cell,span);
        let net: AkAkariNet = ak_akari_world_net();
        ak_akari_solve_jobs(g,post,&net,&lib.workers);
    }

    fn ak_akari_direct(g: &mut AkAkariVolume, lights: &Buffer<AkRasterLight>, cell: F32, span: F32) -> Unit {
        let ambient: AkVec3 = ak_raster_ambient(lights);
        for i in 0..len(&g.voxels) {
            let v: AkAkariVoxel = g.voxels[i];
            let origin: AkVec3 = ak_geo_add(v.point,ak_geo_scale(v.normal,0.08));
            let point: AkVec3 = ak_geo_add(g.start,ak_geo_scale(v.point,cell));
            let mut light: AkVec3 = ak_geo_scale(ambient,0.5+0.5*v.normal.y);
            for j in 0..len(lights) {
                let src: AkRasterLight = lights[j];
                let mut dir: AkVec3 = ak_geo_scale(src.forward,-1.0);
                let mut reach: F32 = span*2.0;
                let mut power: F32 = src.data_.intensity;
                if src.data_.kind != 0 {
                    let d: AkVec3 = ak_geo_subtract(src.position,point);
                    reach = ak_geo_length(d);
                    if reach < 0.0001 || reach >= src.data_.range { continue; }
                    dir = ak_geo_scale(d,1.0/reach);
                    let fade: F32 = 1.0-reach/src.data_.range;
                    power = power*fade*fade/(1.0+reach*reach);
                    if src.data_.kind == 2 {
                        let edge: F32 = cos(src.data_.outer*0.017453293);
                        let inner: F32 = cos(src.data_.inner*0.017453293);
                        power = power*ak_sky_fade(edge,ak_geo_max_scalar(edge+0.0001,inner),-ak_geo_dot(src.forward,dir));
                    }
                }
                let nl: F32 = ak_geo_dot(v.normal,dir);
                if nl <= 0.0 || power <= 0.0 || ak_akari_dda(g,origin,dir,reach/cell,i+1) != 0 { continue; }
                light = ak_geo_add(light,ak_geo_scale(src.data_.color,power*nl*0.318309886));
            }
            g.voxels[i].direct = ak_geo_min(ak_akari_grey(65504.0),ak_geo_add(v.emission,ak_akari_rgb(v.rho,light)));
        }
    }

    fn ak_raster_decode_pixel(p: U32, linear: &Array<F32,256>) -> AkVec3 {
        return AkVec3(linear[cast<USize>((p >> 16) & 255)],linear[cast<USize>((p >> 8) & 255)],linear[cast<USize>(p & 255)]);
    }

    record AkSkyView repr(C) {
        width: USize; height: USize; aspect_x: F32; aspect_y: F32; inv: AkQuat; ratio: F32;
    }
    record AkSkyPixel repr(C) { color: U32; depth: F32; light: AkVec3; }

    fn ak_sky_pixel(i: USize, view: AkSkyView, camera: AkRasterCamera, sky: AkSkyFrame, linear: &Array<F32,256>,
        pixels: &Buffer<U32>, depths: &Buffer<F32>, hdr: &Buffer<AkVec3>) -> AkSkyPixel guarantees(ThreadSafe) {
        let x: USize = i%view.width;
        let y: USize = i/view.width;
        let ratio: F32 = view.ratio;
        let vy: F32 = camera.tangent_y-(cast<F32>(y)+0.5)*view.aspect_y;
        let mut result: AkSkyPixel = AkSkyPixel(pixels[i],depths[i],zero<AkVec3>());
        if len(hdr) != 0 { result.light = hdr[i]; }
        let vx: F32 = (cast<F32>(x)+0.5)*view.aspect_x-camera.tangent_x;
        let d: AkVec3 = ak_geo_rotate(view.inv,AkVec3(vx,vy,1.0));
        let size: F32 = sqrt(1.0+vx*vx+vy*vy);
        let ray: AkVec3 = ak_geo_scale(d,1.0/size);
        let raw: F32 = depths[i];
        let visible: Bool = raw >= 0.0 && raw <= 1.0;
        let mut dist: F32 = camera.far*size;
        if visible {
            let mut z: F32 = raw;
            if !camera.reversed_z { z = 1.0-raw; }
            dist = camera.near*size/(z*(1.0-ratio)+ratio);
        }
        let water: F32 = ak_water_distance(sky,ray,dist);
        let mut rgb: AkVec3 = zero<AkVec3>();
        if water < dist {
            let wave: AkVec3 = ak_water_wave(sky,ak_geo_add(sky.eye,ak_geo_scale(ray,water)));
            let offset: F32 = ak_geo_min_scalar(1.0,(dist-water)*0.45)*16.0;
            let a: USize = cast<USize>(floor(ak_math_clamp(cast<F32>(x)+0.5+wave.x*offset,0.0,cast<F32>(view.width-1))));
            let b: USize = cast<USize>(floor(ak_math_clamp(cast<F32>(y)+0.5+wave.z*offset,0.0,cast<F32>(view.height-1))));
            let j: USize = b*view.width+a;
            let mut source: USize = j;
            if depths[j] >= 0.0 && depths[j] <= 1.0 {
                let mut tap: F32 = depths[j];
                if !camera.reversed_z { tap = 1.0-tap; }
                if camera.near*size/(tap*(1.0-ratio)+ratio) < water { source = i; }
            }
            let mut bottom: AkVec3 = zero<AkVec3>();
            if depths[source] >= 0.0 && depths[source] <= 1.0 {
                bottom = ak_raster_decode_pixel(pixels[source],linear);
                let luma: F32 = ak_geo_dot(bottom,AkVec3(0.2126,0.7152,0.0722));
                bottom = ak_geo_scale(bottom,1.0/ak_geo_max_scalar(1.0-luma,0.04));
                if len(hdr) != 0 { bottom = hdr[source]; }
                bottom = ak_geo_scale(bottom,ak_water_focus(sky,ak_geo_add(sky.eye,ak_geo_scale(ray,dist))));
            }
            rgb = ak_water_color(sky,ray,wave,dist-water,bottom);
            let mut depth: F32 = (camera.near*size/water-ratio)/(1.0-ratio);
            if !camera.reversed_z { depth = 1.0-depth; }
            result.depth = ak_math_saturate(depth);
            dist = water;
        } else if !visible {
            if pixels[i] != 4279639072 { return result; }
            rgb = ak_sky_color(sky,ray,true);
            dist = ak_geo_min_scalar(dist,600.0);
        } else {
            rgb = ak_raster_decode_pixel(pixels[i],linear);
            let luma: F32 = ak_geo_dot(rgb,AkVec3(0.2126,0.7152,0.0722));
            rgb = ak_geo_scale(rgb,1.0/ak_geo_max_scalar(1.0-luma,0.04));
            if len(hdr) != 0 { rgb = hdr[i]; }
        }
        rgb = ak_sky_fog(sky,ray,dist,rgb);
        result.light = rgb;
        rgb = ak_raster_tone(rgb);
        result.color = U32(0xff000000) | (ak_texture_srgb(rgb.x)<<16) | (ak_texture_srgb(rgb.y)<<8) | ak_texture_srgb(rgb.z);
        return result;
    }

    fn ak_raster_atmosphere(frame: &mut AkFrameBuffer, camera: AkRasterCamera, sky: AkSkyFrame,
        linear: &Array<F32,256>) -> Unit {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_raster_atmosphere_jobs(frame,camera,sky,linear,&serial);
    }

    fn ak_raster_atmosphere_jobs(frame: &mut AkFrameBuffer, camera: AkRasterCamera, sky: AkSkyFrame,
        linear: &Array<F32,256>, workers: &AkFrameWorkers) -> Unit {
        let q: AkQuat = camera.view;
        let view: AkSkyView = AkSkyView(frame.width,frame.height,2.0*camera.tangent_x/cast<F32>(frame.width),
            2.0*camera.tangent_y/cast<F32>(frame.height),AkQuat(-q.x,-q.y,-q.z,q.w),camera.near/camera.far);
        let count: USize = len(&frame.pixels);
        // Keep refraction taps on the original color and depth until the entire pass has finished.
        let mut out: Buffer<AkSkyPixel> = buffer<AkSkyPixel>(0);
        if count >= 8192 && len(&workers.pool) != 0 {
            let grain: USize = ak_jobs_grain(workers,count,128);
            out = parallel_map(&workers.pool[0],0,count,grain,ak_sky_pixel,view,camera,sky,linear,&frame.pixels,&frame.depth,&frame.hdr);
            ak_jobs_record(&mut frame.perf.memory.jobs,workers,count,grain);
        } else if sky.settings.water {
            resize(&mut out,count);
            for i in 0..count { out[i] = ak_sky_pixel(i,view,camera,sky,linear,&frame.pixels,&frame.depth,&frame.hdr); }
        }
        for i in 0..count {
            let mut value: AkSkyPixel = zero<AkSkyPixel>();
            if len(&out) != 0 { value = out[i]; }
            else { value = ak_sky_pixel(i,view,camera,sky,linear,&frame.pixels,&frame.depth,&frame.hdr); }
            frame.depth[i] = value.depth;
            frame.pixels[i] = value.color;
            if len(&frame.hdr) != 0 { frame.hdr[i] = value.light; }
        }
    }

    fn ak_grade_pixel(at: USize, width: USize, height: USize, post: AkPost, gain: F32, hdr: &Buffer<AkVec3>,
        glow: &Buffer<AkGlowLevel>, lut: &AkColorLut) -> U32 guarantees(ThreadSafe) {
        let weights: Array<F32,4> = array<Array<F32,4>>(0.4,0.3,0.2,0.1);
        let x: USize = at%width;
        let y: USize = at/width;
        let v: F32 = (cast<F32>(y)+0.5)/cast<F32>(height);
        let u: F32 = (cast<F32>(x)+0.5)/cast<F32>(width);
        let mut color: AkVec3 = ak_film_sharp(hdr,width,height,at,post.film[13]);
        for j in 0..len(glow) {
            color = ak_geo_add(color,ak_geo_scale(ak_glow_sample(&glow[j],u,v),post.values[2]*weights[j]));
        }
        let radius: F32 = 2.0*((u-0.5)*(u-0.5)+(v-0.5)*(v-0.5));
        let rgb: AkVec3 = ak_lut_color(lut,ak_post_grade(color,post,gain*(1.0-post.values[7]*radius*radius)),post.film[5]);
        return U32(0xff000000) | (ak_texture_srgb(rgb.x)<<16) | (ak_texture_srgb(rgb.y)<<8) | ak_texture_srgb(rgb.z);
    }

    fn ak_raster_grade(frame: &mut AkFrameBuffer, post: AkPost, lut: &AkColorLut) -> Unit {
        let serial: AkFrameWorkers = zero<AkFrameWorkers>();
        ak_raster_grade_jobs(frame,post,lut,&serial);
    }

    fn ak_raster_grade_jobs(frame: &mut AkFrameBuffer, post: AkPost, lut: &AkColorLut, workers: &AkFrameWorkers) -> Unit {
        let mut glow: Buffer<AkGlowLevel> = buffer<AkGlowLevel>(0);
        if post.values[2] > 0.0 {
            push(&mut glow,ak_glow_down(&frame.hdr,frame.width,frame.height,post,true));
            for i in 0..3 {
                let layer: AkGlowLevel = ak_glow_down(&glow[i].pixels,glow[i].width,glow[i].height,post,false);
                push(&mut glow,move layer);
            }
        }
        let gain: F32 = ak_post_gain(post);
        let count: USize = len(&frame.pixels);
        if count >= 8192 && len(&workers.pool) != 0 {
            let grain: USize = ak_jobs_grain(workers,count,128);
            frame.pixels = parallel_map(&workers.pool[0],0,count,grain,ak_grade_pixel,frame.width,frame.height,
                post,gain,&frame.hdr,&glow,lut);
            ak_jobs_record(&mut frame.perf.memory.jobs,workers,count,grain);
        } else {
            for i in 0..count { frame.pixels[i] = ak_grade_pixel(i,frame.width,frame.height,post,gain,&frame.hdr,&glow,lut); }
        }
    }

    fn ak_raster_restore(frame: &mut AkFrameBuffer, pass_: &mut AkRasterPass, width: USize, height: USize) -> Unit {
        let w: USize = frame.width;
        let h: USize = frame.height;
        let mut colors: Buffer<AkVec3> = buffer<AkVec3>(width*height);
        let mut z: Buffer<F32> = buffer<F32>(width*height);
        let mut ids: Buffer<U32> = buffer<U32>(0);
        resize(&mut colors,width*height);
        resize(&mut z,width*height);
        if pass_.picking { resize(&mut ids,width*height); }
        for y in 0..height {
            let v: F32 = (cast<F32>(y)+0.5)*cast<F32>(h)/cast<F32>(height);
            let b: I32 = cast<I32>(floor(v-0.5));
            let fy: F32 = v-0.5-floor(v-0.5);
            for x in 0..width {
                let i: USize = x+y*width;
                let u: F32 = (cast<F32>(x)+0.5)*cast<F32>(w)/cast<F32>(width);
                let a: I32 = cast<I32>(floor(u-0.5));
                let fx: F32 = u-0.5-floor(u-0.5);
                let j: USize = cast<USize>(floor(u))+cast<USize>(floor(v))*w;
                z[i] = frame.depth[j];
                if pass_.picking { ids[i] = pass_.ids[j]; }
                let row0: AkVec3 = ak_akari_mix(ak_glow_fetch(&frame.hdr,w,h,a,b),ak_glow_fetch(&frame.hdr,w,h,a+1,b),fx);
                let row1: AkVec3 = ak_akari_mix(ak_glow_fetch(&frame.hdr,w,h,a,b+1),ak_glow_fetch(&frame.hdr,w,h,a+1,b+1),fx);
                colors[i] = ak_akari_mix(row0,row1,fy);
            }
        }
        frame.width = width; frame.height = height;
        resize(&mut frame.pixels,width*height);
        frame.hdr = move colors; frame.depth = move z;
        if pass_.picking { pass_.ids = move ids; }
    }

    fn ak_raster_scene_pass(frame: &mut AkFrameBuffer, world: &AkWorld, source:  AkRasterCamera, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass) -> Unit {
        ak_raster_scene_layers(frame,world,source,library,pass_,true);
    }

    // The editor can draw geometry and picking while the GPU prepares the full frame.
    fn ak_raster_scene_layers(frame: &mut AkFrameBuffer, world: &AkWorld, source: AkRasterCamera, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass, effects: Bool) -> Unit {
        let mut stamp: U64 = ak_prof_clock(frame.perf.serial);
        let width: USize = frame.width;
        let height: USize = frame.height;
        let film: Bool = effects && !source.canvas && !pass_.orthographic && ak_film_active(world.post);
        let mut camera: AkRasterCamera = source;
        let mut start: U64 = 0;
        if film {
            if world.post.film[8] > 0.0 { start = os_monotonic_ns(); }
            let scale: F32 = ak_film_scale(&mut frame.film.budget,world.post);
            if scale < 1.0 { ak_frame_resize(frame,ak_film_size(width,scale),ak_film_size(height,scale)); }
            camera = ak_film_begin(&mut frame.film.clock,world,source,frame.width,frame.height,library.canvas_time);
        } else if frame.film.clock.history.frame != 0 { frame.film = zero<AkFilmScreen>(); }
        ak_frame_clear(frame,camera.reversed_z);
        if effects && world.post.enabled && !camera.canvas {
            resize(&mut frame.hdr,len(&frame.pixels));
            let bg: AkVec3 = AkVec3(library.linear[22],library.linear[28],library.linear[32]);
            for i in 0..len(&frame.hdr) { frame.hdr[i] = bg; }
        } else { resize(&mut frame.hdr,0); }
        if pass_.picking {
            resize(&mut pass_.ids,len(&frame.pixels));
            for i in 0..len(&pass_.ids) { pass_.ids[i] = 0; }
        }
        let indirect: Bool = effects && !camera.canvas && !pass_.orthographic && ak_akari_enabled(world.post);
        let debug: Bool = indirect && world.post.akari[7] > 1.0;
        if !indirect { frame.akari.history.frame = 0; }
        if indirect || film {
            resize(&mut frame.akari.pixels,len(&frame.pixels));
            for i in 0..len(&frame.pixels) { frame.akari.pixels[i].z = 0.0; }
        } else if len(&frame.akari.pixels) != 0 {
            frame.akari = zero<AkAkariScreen>();
            frame.lighting_workers = zero<AkFrameWorkers>();
        }
        if !camera.canvas {
            pass_.decals = ak_decal_batch(world,library,camera,pass_.orthographic,false);
            pass_.forward = false; pass_.has_blend = false;
            ak_raster_geometry_mode(frame,world,camera,library,pass_,!effects);
            if indirect {
                stamp = ak_prof_draw_end(&mut frame.perf,10,stamp);
                ak_akari_volume_update(&mut frame.akari.volume,world,camera,library);
                let mut ambient: AkVec3 = ak_akari_grey(0.16);
                if world.weather.enabled { ambient = ak_sky_ambient(ak_sky_frame(world.weather,camera.position,library.canvas_time)); }
                if !library.workers.serial && len(&library.workers.pool) == 0 && len(&frame.hdr) >= 65536 {
                    ak_frame_workers(&mut frame.lighting_workers,len(&frame.hdr),256);
                    ak_akari_render(&mut frame.akari,&mut frame.hdr,world,camera,frame.width,frame.height,ambient,&frame.lighting_workers);
                } else {
                    ak_akari_render(&mut frame.akari,&mut frame.hdr,world,camera,frame.width,frame.height,ambient,&library.workers);
                }
                stamp = ak_prof_draw_end(&mut frame.perf,13,stamp);
            }
            if effects && world.weather.enabled && !pass_.orthographic && !debug {
                ak_raster_atmosphere_jobs(frame,camera,ak_sky_frame(world.weather,camera.position,library.canvas_time),&library.linear,&library.workers);
            }
            if (indirect || film) && pass_.has_blend && !debug {
                pass_.forward = true;
                ak_raster_geometry(frame,world,camera,library,pass_);
                pass_.forward = false;
            }
            if (len(&world.trails) != 0 || len(&world.tracers) != 0) && !debug { ak_raster_ribbons(frame,world,library,camera,pass_); }
            if library.particles && !debug {
                let items: Buffer<AkBillboard> = ak_billboards(world,library,camera,pass_.orthographic);
                for i in 0..len(&items) { ak_raster_billboard(frame,items[i],library,camera,pass_); }
            }
        }
        if len(&frame.hdr) != 0 {
            stamp = ak_prof_draw_end(&mut frame.perf,10,stamp);
            let mut grade: AkPost = world.post;
            if film {
                if !library.workers.serial && len(&library.workers.pool) == 0 && len(&frame.hdr) >= 65536 {
                    ak_frame_workers(&mut frame.lighting_workers,len(&frame.hdr),256);
                    ak_film_render(&mut frame.film,&mut frame.hdr,&frame.akari.pixels,&frame.lighting_workers);
                } else { ak_film_render(&mut frame.film,&mut frame.hdr,&frame.akari.pixels,&library.workers); }
                if frame.width != width || frame.height != height { ak_raster_restore(frame,pass_,width,height); }
            } else { grade.film[5] = 0.0; grade.film[13] = 0.0; }
            if debug { grade.values[2] = 0.0; }
            ak_raster_grade_jobs(frame,grade,&world.lut,&library.workers);
            stamp = ak_prof_draw_end(&mut frame.perf,14,stamp);
            if start != 0 { ak_film_cost(&mut frame.film.budget,os_monotonic_ns()-start); }
        }
        if (camera.canvas || pass_.orthographic) && len(&library.sprite_slots) != 0 {
            let items: Buffer<AkSpriteQuad> = ak_canvas_quads(world,library,camera.position,camera.tangent_x,camera.tangent_y);
            for i in 0..len(&items) {
                ak_canvas_raster(&mut frame.pixels,&mut pass_.ids,pass_.picking,frame.width,frame.height,
                    camera.tangent_x,camera.tangent_y,items[i],library);
            }
        }
        ak_prof_draw_end(&mut frame.perf,10,stamp);
    }

    fn ak_cut_visible(w: &AkWorld, slot: USize) -> USize {
        if slot >= len(&w.cut_map) { return 0; }
        let handle: USize = w.cut_map[slot];
        if handle != 0 && len(&w.broken[handle-1].parts) == 0 { return 0; }
        return handle;
    }

    fn ak_chip_triangle(m: &mut AkMesh, a: AkVec3, b: AkVec3, c: AkVec3) -> Unit {
        let n: AkVec3 = ak_geo_normalize(ak_geo_cross(ak_geo_subtract(b,a),ak_geo_subtract(c,a)),AkVec3(0.0,1.0,0.0));
        let i: U32 = cast<U32>(len(&m.vertices));
        ak_mesh_vertex(m,a,n,0.0,0.0); ak_mesh_vertex(m,b,n,1.0,0.0); ak_mesh_vertex(m,c,n,0.5,1.0);
        ak_mesh_triangle(m,i,i+1,i+2);
    }

    record AkChipDraw repr(C) { mesh: AkMesh; instance: AkRasterInstance; }

    // One draw per visible fracture family. Minor or distant shards use a camera-facing diamond.
    fn ak_chip_draws(w: &AkWorld, camera: AkRasterCamera) -> Buffer<AkChipDraw> {
        let mut out: Buffer<AkChipDraw> = buffer<AkChipDraw>(0);
        if len(&w.pieces) == 0 { return move out; }
        resize(&mut out,10);
        let eye: AkQuat = AkQuat(-camera.view.x,-camera.view.y,-camera.view.z,camera.view.w);
        for i in 0..len(&w.pieces) {
            let p: AkPiece = w.pieces[i];
            let center: AkVec3 = ak_world_relative(p.origin,camera.position,1024.0);
            let v: AkVec3 = ak_geo_rotate(camera.view,center);
            let extent: F32 = ak_geo_length(p.half);
            if v.z+extent <= camera.near || v.z-extent > camera.far || abs(v.x) > v.z*camera.tangent_x+extent ||
                abs(v.y) > v.z*camera.tangent_y+extent || extent < v.z*0.00022 { continue; }
            let d: &mut AkChipDraw = &mut out[cast<USize>(p.style)];
            if !d.instance.visible {
                d.instance = AkRasterInstance(AkMeshBinding(0,0),AkRasterObject(zero<AkVec3>(),ak_geo_quat_identity(),AkVec3(1.0,1.0,1.0),p.color),true);
            }
            let h: AkVec3 = ak_geo_scale(p.half,ak_math_saturate((p.life-p.age)*6.0));
            let m: &mut AkMesh = &mut d.mesh;
            if p.flags == 0 || extent < v.z*0.006 {
                let angle: F32 = p.age*p.spin.z;
                let x: F32 = ak_pc_max(h.x,h.z*0.52);
                let y: F32 = ak_pc_max(h.y,h.z*0.72);
                let dx: AkVec3 = ak_geo_rotate(eye,AkVec3(x*cos(angle),x*sin(angle),0.0));
                let dy: AkVec3 = ak_geo_rotate(eye,AkVec3(-y*sin(angle),y*cos(angle),0.0));
                let left: AkVec3 = ak_geo_subtract(center,dx);
                let right: AkVec3 = ak_geo_add(center,dx);
                ak_chip_triangle(m,left,ak_geo_add(center,dy),right);
                ak_chip_triangle(m,right,ak_geo_subtract(center,dy),left);
            } else {
                let corners: Array<USize,24> = array<Array<USize,24>>(0,4,6,2,1,3,7,5,0,1,5,4,2,6,7,3,0,2,3,1,4,5,7,6);
                let mut points: Array<AkVec3,8> = zero<Array<AkVec3,8>>();
                let fade: F32 = ak_math_saturate((p.life-p.age)*6.0);
                for j in 0..8 {
                    points[j] = ak_geo_add(center,ak_geo_rotate(p.rotation,ak_geo_scale(p.tips[j],fade)));
                }
                for j in 0..6 {
                    let base: USize = 4*j;
                    let a: AkVec3 = points[corners[base]];
                    let b: AkVec3 = points[corners[base+2]];
                    ak_chip_triangle(m,a,points[corners[base+1]],b);
                    ak_chip_triangle(m,a,b,points[corners[base+3]]);
                }
            }
        }
        return move out;
    }


    // Compact the referenced TGE1 level once per species per software pass.
    // The folded leaf and bark sections have distinct material bindings.
    fn ak_raster_plant_lod(work: &mut AkRasterTerrain, dst: &mut AkMesh, src: &AkMesh) -> Unit {
        let lod: &AkMeshLod = &src.levels[len(&src.levels)-1];
        if len(&work.lookup) < len(&src.vertices) { resize(&mut work.lookup,len(&src.vertices)); }
        work.epoch = work.epoch+U64(4294967296);
        resize(&mut dst.vertices,0);
        resize(&mut dst.indices,len(&lod.indices));
        resize(&mut dst.ranges,0);
        for i in 0..len(&lod.ranges) {
            if lod.ranges[i].count != 0 { push(&mut dst.ranges,lod.ranges[i]); }
        }
        dst.bounds = src.bounds;
        ak_raster_terrain_indices(work,dst,src,&lod.indices,0,len(&lod.indices),0);
    }

    // CPU preview has no vertex shader. Place the individual corners on the
    // same heightfield as the GPU, without writing back into the asset.
    fn ak_raster_meadow_tile(dst: &mut AkMesh, tile: &AkEntity, floor_: &AkEntity) -> Unit {
        let t: AkEulerTransform = tile.transform.value;
        if abs(t.scale.y) < 0.00001 { return; }
        let relative: AkVec3 = ak_world_relative(ak_ecs_position(tile),ak_ecs_position(floor_),1024.0);
        let spin: AkQuat = ak_transform_quat_from_euler(t.rotation);
        for i in 0..len(&dst.vertices) {
            let p: AkVec3 = dst.vertices[i].position;
            let xz: AkVec3 = ak_geo_add(relative,ak_geo_rotate(spin,AkVec3(p.x*t.scale.x,0.0,p.z*t.scale.z)));
            let sample_: AkTerrainPoint = ak_terrain_sample(&floor_.terrain,xz.x,xz.z);
            if sample_.hit {
                dst.vertices[i].position.y = p.y+(sample_.p.y-relative.y-0.021)/t.scale.y;
            }
        }
    }

    fn ak_raster_geometry(frame: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass) -> Unit {
        ak_raster_geometry_mode(frame,world,camera,library,pass_,false);
    }

    fn ak_raster_geometry_mode(frame: &mut AkFrameBuffer, world: &AkWorld, camera: AkRasterCamera, library: &AkMeshLibrary,
        pass_: &mut AkRasterPass, preview: Bool) -> Unit {
        let lights: Buffer<AkRasterLight> = ak_raster_sun(world,camera.position,library);
        let mut vertices: Buffer<AkRasterVertex> = zero<Buffer<AkRasterVertex>>();
        let mut terrain: AkRasterTerrain = zero<AkRasterTerrain>();
        let mut compact: AkMesh = zero<AkMesh>();
        let mut plants: Buffer<AkMesh> = buffer<AkMesh>(0);
        let mut owner: USize = len(&world.entities);
        // During Vulkan warmup and camera thumbnails use the shared TreeGen
        // LOD even if the scene has no meadow tile. Only meadow roots need
        // per-instance heightfield projection.
        for k in 0..len(&library.meshes) {
            if preview && len(&plants) == 0 && library.meshes[k].canopy.key != 0 && len(&library.meshes[k].levels) != 0 {
                resize(&mut plants,len(&library.meshes));
            }
            if library.meshes[k].canopy.ground_cover {
                resize(&mut plants,len(&library.meshes));
                for i in 0..len(&world.entities) {
                    let grid: &AkTerrain = &world.entities[i].terrain;
                    if grid.cells != 0 && ak_terrain_valid(grid.cells,grid.span) &&
                        len(&grid.heights) == (grid.cells+1)*(grid.cells+1) { owner = i; break; }
                }
                break;
            }
        }
        let mut frustum: AkFrustum = ak_raster_frustum(camera);
        if pass_.orthographic {
            frustum = ak_vis_orthographic(AkVec3(-camera.tangent_x,-camera.tangent_y,camera.near),
                AkVec3(camera.tangent_x,camera.tangent_y,camera.far));
        }
        let view: AkMat4 = ak_geo_mat_from_quat(camera.view);
        let count: USize = ak_raster_instance_count(world,&library.selection);
        let batch: Buffer<AkRasterInstance> = ak_raster_batch(world,library,camera,frustum,view);
        ak_jobs_record(&mut frame.perf.memory.jobs,&library.workers,len(&batch),library.workers.grain);
        for row in 0..count {
            let id: U32 = ak_raster_instance_id(world,&library.selection,row);
            let slot: USize = cast<USize>(id)-1;
            if library.ground.active && library.ground.streamed && slot+1 == library.ground.owner { continue; }
            let mut instance: AkRasterInstance = zero<AkRasterInstance>();
            if row < len(&batch) { instance = batch[row]; }
            else { instance = ak_raster_instance(&world.entities[slot],slot,camera,library,frustum,view); }
            if !instance.visible { continue; }
            pass_.entity = id;
            let cut: USize = ak_cut_visible(world,slot);
            if cut != 0 {
                pass_.deforming = false;
                ak_raster_mesh_pass(frame,camera,&world.broken[cut-1].mesh,instance.object,library,instance.binding.material,&lights,&mut vertices,pass_);
                continue;
            }
            let mesh: &AkMesh = &library.meshes[instance.binding.mesh];
            pass_.deforming = len(&mesh.rig.weights) != 0;
            if len(&mesh.patches) != 0 && ak_raster_terrain_select(&mut terrain,&mut compact,mesh,instance.object,
                frustum,view,camera,pass_.orthographic,frame.height,library.policy) {
                if len(&compact.indices) != 0 {
                    ak_raster_mesh_surface(frame,camera,&compact,instance.object,library,instance.binding.material,&lights,&mut vertices,pass_,true);
                }
                continue;
            }
            if len(&plants) != 0 && mesh.canopy.key != 0 && len(&mesh.levels) != 0 && !pass_.deforming {
                let eye: F32 = ak_geo_length(instance.object.translation);
                let scale: F32 = ak_geo_max_scalar(abs(instance.object.scale.x),
                    ak_geo_max_scalar(abs(instance.object.scale.y),abs(instance.object.scale.z)));
                let mut depth: F32 = 1.0;
                if !pass_.orthographic { depth = ak_geo_max_scalar(camera.near,eye); }
                let pixels: F32 = mesh.canopy.height*scale*cast<F32>(frame.height)/(2.0*camera.tangent_y*depth);
                if pixels < 0.75 { continue; }
                if preview && !mesh.canopy.ground_cover && pixels >= cast<F32>(frame.height)*mesh.canopy.below[1] {
                    ak_raster_mesh_pass(frame,camera,mesh,instance.object,library,instance.binding.material,&lights,&mut vertices,pass_);
                    continue;
                }
                let item: &mut AkMesh = &mut plants[instance.binding.mesh];
                if mesh.canopy.ground_cover {
                    if owner == len(&world.entities) || (!pass_.orthographic && eye > 52.0) { continue; }
                    ak_raster_plant_lod(&mut terrain,item,mesh);
                    ak_raster_meadow_tile(item,&world.entities[slot],&world.entities[owner]);
                } else if len(&item.indices) == 0 { ak_raster_plant_lod(&mut terrain,item,mesh); }
                ak_raster_mesh_pass(frame,camera,&*item,instance.object,library,instance.binding.material,&lights,&mut vertices,pass_);
                continue;
            }
            let subset: AkMeshSubset = ak_raster_pose(mesh,instance.object,frustum,view,world.entities[slot].playback,library.canvas_time);
            if subset.filtered {
                if len(&subset.data_.indices) != 0 {
                    ak_raster_mesh_pass(frame,camera,&subset.data_,instance.object,library,
                        instance.binding.material,&lights,&mut vertices,pass_);
                }
            } else {
                ak_raster_mesh_pass(frame,camera,mesh,instance.object,library,instance.binding.material,&lights,&mut vertices,pass_);
            }
        }
        if len(&world.pieces) != 0 {
            let pieces: Buffer<AkChipDraw> = ak_chip_draws(world,camera);
            pass_.entity = 0; pass_.deforming = false;
            for i in 0..len(&pieces) {
                if pieces[i].instance.visible { ak_raster_mesh_pass(frame,camera,&pieces[i].mesh,pieces[i].instance.object,library,0,&lights,&mut vertices,pass_); }
            }
        }
        if !library.ground.active { return; }
        // Orthographic, startup and software views use the same bindings and
        // owner ID as the deferred pass, including the scatter meshes.
        pass_.entity = cast<U32>(library.ground.owner); pass_.deforming = false;
        for i in 0..len(&library.ground.tiles) {
            let tile: &AkGroundTile = &library.ground.tiles[i];
            pass_.entity = cast<U32>(library.ground.owner);
            if tile.static_owner != 0 { pass_.entity = cast<U32>(tile.static_owner); }
            for j in 0..len(&tile.objects)+1+ak_stem_extras(&world.foliage,i) {
                if j == 0 && tile.static_owner != 0 { continue; }
                let mut item: AkGroundItem = tile.shape;
                if j != 0 { item = ak_stem_item(&world.foliage,i,j-1,tile); }
                let instance: AkRasterInstance = ak_raster_ground(item,camera,library,frustum,view);
                if !instance.visible { continue; }
                let mesh: &AkMesh = &library.meshes[item.binding.mesh];
                if j == 0 && ak_raster_terrain_select(&mut terrain,&mut compact,mesh,instance.object,
                    frustum,view,camera,pass_.orthographic,frame.height,library.policy) {
                    if len(&compact.indices) != 0 {
                        ak_raster_mesh_surface(frame,camera,&compact,instance.object,library,item.binding.material,&lights,&mut vertices,pass_,true);
                    }
                } else {
                    ak_raster_mesh_pass(frame,camera,mesh,instance.object,library,item.binding.material,&lights,&mut vertices,pass_);
                }
            }
        }
    }

    fn ak_raster_save(frame: &AkFrameBuffer, path: Slice<U8>) -> I32 {
        let count: USize = len(&frame.pixels);
        let size: USize = 54 + count * 4;
        let mut bytes: Buffer<U8> = buffer<U8>(size);
        write_le<U16>(&mut bytes,0,U16(19778));
        write_le<U32>(&mut bytes,2,cast<U32>(size));
        write_le<U32>(&mut bytes,10,U32(54));
        write_le<U32>(&mut bytes,14,U32(40));
        write_le<I32>(&mut bytes,18,cast<I32>(frame.width));
        write_le<I32>(&mut bytes,22,-cast<I32>(frame.height));
        write_le<U16>(&mut bytes,26,U16(1));
        write_le<U16>(&mut bytes,28,U16(32));
        write_le<U32>(&mut bytes,34,cast<U32>(count*4));
        for i in 0..count { write_le<U32>(&mut bytes,54+i*4,frame.pixels[i]); }
        return os_file_write_atomic(path,slice(&bytes,0,size));
    }
}
