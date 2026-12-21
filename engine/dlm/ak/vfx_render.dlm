module ak.vfx_render
import ak.akari

native {
    record AkProjector repr(C) {
        center: AkVec3; x: AkVec3; y: AkVec3; z: AkVec3; half: F32;
        paint: AkDecal; texture: USize; level: USize;
    }
    record AkDecalSet repr(C) { items: Buffer<AkProjector>; bins: Buffer<U32>; stride: USize; }
    record AkRibbonVertex repr(C) { p: AkVec3; color: AkVec3; side: F32; opacity: F32; }
    record AkRibbon repr(C) { vertices: Buffer<AkRibbonVertex>; }

    fn ak_decal_bounds(x: F32, z: F32, radius: F32, tangent: F32, tiles: F32, ortho: Bool) -> Array<USize,2> {
        let mut a: F32 = x-radius; let mut b: F32 = x+radius;
        if !ortho {
            if z <= radius { return array<Array<USize,2>>(0,cast<USize>(tiles)); }
            if a < 0.0 { a = a/(z-radius); } else { a = a/(z+radius); }
            if b > 0.0 { b = b/(z-radius); } else { b = b/(z+radius); }
        }
        let lo: F32 = floor((1.0+a/tangent)*tiles*0.5);
        let hi: F32 = floor((1.0+b/tangent)*tiles*0.5)+1.0;
        return array<Array<USize,2>>(cast<USize>(ak_math_clamp(lo,0.0,tiles)),cast<USize>(ak_math_clamp(hi,0.0,tiles)));
    }

    // One ordered list per screen tile. CPU entries are camera-relative, Vulkan entries use view space.
    fn ak_decal_batch(world: &AkWorld, lib: &AkMeshLibrary, camera: AkRasterCamera, ortho: Bool, gpu: Bool) -> AkDecalSet {
        let mut batch: AkDecalSet = zero<AkDecalSet>();
        if len(&world.decals) == 0 { return move batch; }
        batch.stride = len(&world.decals)+1;
        resize(&mut batch.bins,144*batch.stride);
        for i in 0..len(&world.decals) {
            let at: USize = world.decals[i];
            let e: &AkEntity = &world.entities[at];
            if e.fx_state.stopped || e.decal.opacity == 0.0 || !ak_ecs_visible(e) { continue; }
            let t: AkEulerTransform = e.transform.value;
            let scale: AkVec3 = t.scale;
            if abs(scale.x) < 0.00001 || abs(scale.y) < 0.00001 || abs(scale.z) < 0.00001 { continue; }
            let mut center: AkVec3 = ak_world_relative(ak_ecs_position(e),camera.position,1024.0);
            let view: AkVec3 = ak_geo_rotate(camera.view,center);
            let radius: F32 = ak_geo_length(scale)*0.5;
            if !ak_geo_vec_finite(view) || !is_finite(radius) || view.z+radius < camera.near || view.z-radius > camera.far { continue; }
            let x: Array<USize,2> = ak_decal_bounds(view.x,view.z,radius,camera.tangent_x,16.0,ortho);
            let y: Array<USize,2> = ak_decal_bounds(-view.y,view.z,radius,camera.tangent_y,9.0,ortho);
            if x[0] == x[1] || y[0] == y[1] { continue; }
            let mut q: AkQuat = ak_transform_quat_from_euler(t.rotation);
            if gpu { q = ak_geo_quat_multiply(camera.view,q); center = view; }
            let mut tex: USize = 0; let mut level: USize = 0;
            if e.decal.kind == 4 {
                if at >= len(&lib.bindings) || lib.bindings[at].mesh == 0 { continue; }
                tex = lib.materials[lib.bindings[at].material].texture.index;
                if tex == 0 || tex >= len(&lib.textures) || len(&lib.textures[tex].levels) == 0 { continue; }
                let levels: &Buffer<AkTextureLevel> = &lib.textures[tex].levels;
                while level+1 < len(levels) && (levels[level].width > 256 || levels[level].height > 256) { level = level+1; }
            }
            let id: U32 = cast<U32>(len(&batch.items));
            let x_axis: AkVec3 = ak_geo_rotate(q,AkVec3(2.0/scale.x,0.0,0.0));
            let z_axis: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,0.0,2.0/scale.z));
            let up: AkVec3 = ak_geo_rotate(q,AkVec3(0.0,scale.y/abs(scale.y),0.0));
            push(&mut batch.items,AkProjector(center,x_axis,up,z_axis,abs(scale.y)*0.5,e.decal,tex,level));
            for row in y[0]..y[1] {
                for col in x[0]..x[1] {
                    let head: USize = (row*16+col)*batch.stride;
                    let count: U32 = batch.bins[head]+1;
                    batch.bins[head] = count; batch.bins[head+cast<USize>(count)] = id;
                }
            }
        }
        return move batch;
    }

    fn ak_tracer_quad(line: AkShotPath, camera: AkRasterCamera, ortho: Bool) -> Array<AkRibbonVertex,4> {
        let a: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(line.a,camera.position,1024.0));
        let b: AkVec3 = ak_geo_rotate(camera.view,ak_world_relative(line.b,camera.position,1024.0));
        let mut eye: AkVec3 = b;
        if ortho { eye = AkVec3(0.0,0.0,1.0); }
        let side: AkVec3 = ak_geo_normalize(ak_geo_cross(ak_geo_subtract(b,a),eye),AkVec3(1.0,0.0,0.0));
        let h: AkVec3 = ak_geo_scale(side,0.5*line.width);
        let t: F32 = ak_math_saturate(line.life/0.06);
        let tail: AkVec3 = AkVec3(1.0,0.28,0.04);
        let mut tip: AkVec3 = AkVec3(4.0,2.0,0.55);
        if line.code == 3 { tip = AkVec3(2.0,3.0,4.0); }
        return array<Array<AkRibbonVertex,4>>(
            AkRibbonVertex(ak_geo_subtract(a,h),tail,-1.0,0.28*t),AkRibbonVertex(ak_geo_add(a,h),tail,1.0,0.28*t),
            AkRibbonVertex(ak_geo_subtract(b,h),tip,-1.0,t),AkRibbonVertex(ak_geo_add(b,h),tip,1.0,t));
    }


    fn ak_trail_view(s: &AkVfxState, at: USize, camera: AkRasterCamera) -> AkVec3 {
        return ak_geo_rotate(camera.view,ak_world_relative(s.points[(s.first+at)%256].position,camera.position,1024.0));
    }
    fn ak_ribbon(strip: &mut AkRibbon, e: &AkEntity, camera: AkRasterCamera, now: F64, ortho: Bool) -> Unit {
        resize(&mut strip.vertices,0);
        let s: &AkVfxState = &e.fx_state; let t: AkTrail = e.trail;
        if s.count < 2 || t.opacity == 0.0 || !ak_ecs_visible(e) { return; }
        let mut side: AkVec3 = zero<AkVec3>();
        let mut p: AkVec3 = ak_trail_view(s,0,camera);
        let mut prev: AkVec3 = p;
        for i in 0..s.count {
            let mut next: AkVec3 = p;
            if i+1 < s.count { next = ak_trail_view(s,i+1,camera); }
            let a: AkVec3 = ak_geo_normalize(ak_geo_subtract(p,prev),zero<AkVec3>());
            let b: AkVec3 = ak_geo_normalize(ak_geo_subtract(next,p),zero<AkVec3>());
            let tangent: AkVec3 = ak_geo_normalize(ak_geo_add(a,b),a);
            let mut eye: AkVec3 = AkVec3(0.0,0.0,1.0);
            if !ortho { eye = ak_geo_normalize(p,eye); }
            let mut dir: AkVec3 = ak_geo_normalize(ak_geo_cross(tangent,eye),side);
            if ak_geo_dot(dir,side) < 0.0 { dir = ak_geo_scale(dir,-1.0); }
            let dt: F64 = now-s.points[(s.first+i)%256].stamp;
            let u: F32 = ak_math_saturate(cast<F32>(dt/cast<F64>(t.life)));
            let width: F32 = t.width+(t.end_width-t.width)*u;
            let rgb: AkVec3 = ak_geo_add(t.color,ak_geo_scale(ak_geo_subtract(t.end_color,t.color),u));
            let alpha: F32 = t.opacity*(1.0-u*u*(3.0-2.0*u));
            let offset: AkVec3 = ak_geo_scale(dir,width*0.5);
            push(&mut strip.vertices,AkRibbonVertex(ak_geo_add(p,offset),rgb,-1.0,alpha));
            push(&mut strip.vertices,AkRibbonVertex(ak_geo_subtract(p,offset),rgb,1.0,alpha));
            prev = p; p = next; side = dir;
        }
    }
}
