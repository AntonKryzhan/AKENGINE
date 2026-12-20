module ak.vk_transparency
import ak.vk_scene

native {
    record AkVkBlendDraw repr(C) { index: USize; depth: F32; }
    record AkVkDrawOrder repr(C) { opaque: Buffer<USize>; transparent: Buffer<USize>; }

    fn ak_vk_draw_depth(scene: &AkVkScene, draw: AkVkDraw) -> F32 {
        // GPU emitters share a resident quad. Their current view-space z is in the job's position row.
        if scene.keep_meshes && draw.material.surface.particle && draw.gpu.visible != 0 {
            return from_bits<F32>(scene.gpu.words[draw.gpu.visible+38]);
        }
        let start: USize = cast<USize>(draw.first);
        let base: USize = cast<USize>(draw.base);
        let ribbon: Bool = ak_vk_streamed_ribbon(scene,draw);
        let mut nearest: F32 = infinity<F32>();
        let mut farthest: F32 = -infinity<F32>();
        for i in start..start+cast<USize>(draw.count) {
            let mut z: F32 = 0.0;
            if ribbon { z = scene.ribbon_vertices[base+cast<USize>(scene.ribbon_indices[i])].p.z; }
            else { z = scene.vertices[base+cast<USize>(scene.indices[i])].p.z; }
            if !is_finite(z) { continue; }
            nearest = ak_geo_min_scalar(nearest,z);
            farthest = ak_geo_max_scalar(farthest,z);
        }
        if !is_finite(nearest) { return 0.0; }
        return nearest*0.5+farthest*0.5;
    }

    fn ak_vk_sort_blend_pass(items: &Buffer<AkVkBlendDraw>, scratch: &mut Buffer<AkVkBlendDraw>, width: USize) -> Unit {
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
                if right == end || (left < mid && items[left].depth >= items[right].depth) {
                    scratch[i] = items[left]; left = left+1;
                } else { scratch[i] = items[right]; right = right+1; }
            }
            first = end;
        }
    }

    fn ak_vk_sort_blend(items: &mut Buffer<AkVkBlendDraw>) -> Unit {
        let n: USize = len(&*items);
        let mut at: USize = 1;
        while at < n && items[at-1].depth >= items[at].depth { at = at+1; }
        if at >= n { return; }
        let mut scratch: Buffer<AkVkBlendDraw> = buffer<AkVkBlendDraw>(n);
        let mut width: USize = 1;
        let mut flip: Bool = false;
        while width < n {
            if flip { ak_vk_sort_blend_pass(&scratch,items,width); }
            else { ak_vk_sort_blend_pass(&*items,&mut scratch,width); }
            flip = !flip; width = width*2;
        }
        if flip { *items = move scratch; }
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
