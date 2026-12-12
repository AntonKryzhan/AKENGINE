module ak.vk_transparency
import ak.vk_scene

native {
    record AkVkBlendDraw repr(C) { index: USize; depth: F32; }
    record AkVkDrawOrder repr(C) { opaque: Buffer<USize>; transparent: Buffer<USize>; }

    fn ak_vk_draw_depth(scene: &AkVkScene, draw: AkVkDraw) -> F32 {
        let start: USize = cast<USize>(draw.first);
        let base: USize = cast<USize>(draw.base);
        let mut nearest: F32 = infinity<F32>();
        let mut farthest: F32 = -infinity<F32>();
        for i in start..start+cast<USize>(draw.count) {
            let z: F32 = scene.vertices[base+cast<USize>(scene.indices[i])].p.z;
            if !is_finite(z) { continue; }
            nearest = ak_geo_min_scalar(nearest,z);
            farthest = ak_geo_max_scalar(farthest,z);
        }
        if !is_finite(nearest) { return 0.0; }
        return nearest*0.5+farthest*0.5;
    }

    fn ak_vk_sort_blend(sorted: &mut Buffer<AkVkBlendDraw>) -> Unit {
        let count: USize = len(sorted);
        if count < 2 { return; }
        let mut merge: Buffer<AkVkBlendDraw> = buffer<AkVkBlendDraw>(count);
        let mut width: USize = 1;
        while width < count {
            let mut start: USize = 0;
            while start < count {
                let mut middle: USize = start+width;
                if middle > count { middle = count; }
                let mut end: USize = middle+width;
                if end > count { end = count; }
                let mut left: USize = start;
                let mut right: USize = middle;
                for out in start..end {
                    if right == end || (left < middle && sorted[left].depth >= sorted[right].depth) {
                        merge[out] = sorted[left];
                        left = left+1;
                    } else {
                        merge[out] = sorted[right];
                        right = right+1;
                    }
                }
                start = end;
            }
            for i in 0..count { sorted[i] = merge[i]; }
            width = width*2;
        }
    }

    fn ak_vk_draw_order(scene: &AkVkScene, hybrid: Bool) -> AkVkDrawOrder {
        let mut order: AkVkDrawOrder = zero<AkVkDrawOrder>();
        let mut blend: Buffer<AkVkBlendDraw> = buffer<AkVkBlendDraw>(0);
        for i in 0..len(&scene.draws) {
            let draw: AkVkDraw = scene.draws[i];
            let surface: AkMaterialSurface = draw.material.surface;
            if (!hybrid && !surface.blend) || !ak_material_blends(surface) {
                push(&mut order.opaque,i);
            } else if surface.opacity > 0.0 || surface.halo {
                push(&mut blend,AkVkBlendDraw(i,ak_vk_draw_depth(scene,draw)));
            }
        }
        ak_vk_sort_blend(&mut blend);
        resize(&mut order.transparent,len(&blend));
        for i in 0..len(&blend) { order.transparent[i] = blend[i].index; }
        return move order;
    }
}
