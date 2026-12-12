module ak.canvas
import ak.ecs
import ak.mesh

native {
    record AkSpriteQuad repr(C) {
        id: U32; row: USize; layer: I32; texture: USize;
        x: F32; y: F32; ux: F32; uy: F32; vx: F32; vy: F32;
        u0: USize; v0: USize; width: USize; height: USize;
        tint: AkVec3; opacity: F32;
    }

    fn ak_canvas_frame(sprite: AkSprite, seconds: F64) -> U32 {
        if sprite.frames <= 1 || sprite.fps == 0 || seconds <= 0.0 { return sprite.first; }
        let elapsed: F64 = floor(seconds*cast<F64>(sprite.fps)+0.0000001);
        if !is_finite(elapsed) || elapsed >= 18446744073709551616.0 { return sprite.first; }
        let index: U64 = cast<U64>(elapsed);
        if (sprite.flags & U32(1)) == 0 && index >= cast<U64>(sprite.frames) {
            return sprite.first+sprite.frames-1;
        }
        return sprite.first+cast<U32>(index%cast<U64>(sprite.frames));
    }

    fn ak_canvas_after(a: AkSpriteQuad, b: AkSpriteQuad) -> Bool {
        return a.layer > b.layer || (a.layer == b.layer && a.row > b.row);
    }

    fn ak_canvas_sift(items: &mut Buffer<AkSpriteQuad>, start: USize, end: USize) -> Unit {
        let mut i: USize = start;
        let item: AkSpriteQuad = items[i];
        while i < end/2 {
            let mut j: USize = i*2+1;
            if j+1 < end && ak_canvas_after(items[j+1],items[j]) { j = j+1; }
            if !ak_canvas_after(items[j],item) { break; }
            items[i] = items[j];
            i = j;
        }
        items[i] = item;
    }

    fn ak_canvas_sort(items: &mut Buffer<AkSpriteQuad>) -> Unit {
        let mut count: USize = len(items);
        let mut i: USize = count/2;
        while i > 0 { i = i-1; ak_canvas_sift(items,i,count); }
        while count > 1 {
            count = count-1;
            let top: AkSpriteQuad = items[0];
            items[0] = items[count];
            items[count] = top;
            ak_canvas_sift(items,0,count);
        }
    }

    fn ak_canvas_quads(world: &AkWorld, library: &AkMeshLibrary, eye: AkWorldPosition,
        half_x: F32, half_y: F32) -> Buffer<AkSpriteQuad> {
        let mut items: Buffer<AkSpriteQuad> = buffer<AkSpriteQuad>(0);
        if len(&library.sprite_slots) == 0 { return move items; }
        let mut count: USize = len(&world.order);
        if library.selection.enabled { count = len(&library.selection.meshes); }
        let mut sorted: Bool = true;
        for row in 0..count {
            let mut id: U32 = 0;
            if library.selection.enabled { id = library.selection.meshes[row]; }
            else { id = world.order[row]; }
            let slot: USize = cast<USize>(id)-1;
            let entity: &AkEntity = &world.entities[slot];
            if !ak_script_visible(entity.script) || (entity.components & U32(81)) != U32(81) || slot >= len(&library.bindings) { continue; }
            let sprite: AkSprite = entity.sprite;
            let binding: AkMeshBinding = library.bindings[slot];
            if sprite.opacity <= 0.0 || binding.material == 0 || !ak_sprite_valid(sprite) { continue; }
            let transform: AkEulerTransform = entity.transform.value;
            let position: AkVec3 = ak_world_relative(ak_ecs_position(entity),eye,1024.0);
            let angle: F32 = transform.rotation.y*0.0174532925199433;
            let c: F32 = cos(angle);
            let s: F32 = sin(angle);
            let mut item: AkSpriteQuad = zero<AkSpriteQuad>();
            item.id = id;
            item.row = row;
            item.layer = sprite.layer;
            item.tint = sprite.tint;
            item.opacity = sprite.opacity;
            item.ux = transform.scale.x*c;
            item.uy = -transform.scale.x*s;
            item.vx = -transform.scale.z*s;
            item.vy = -transform.scale.z*c;
            item.x = position.x-item.ux*sprite.pivot_x-item.vx*sprite.pivot_y;
            item.y = position.z-item.uy*sprite.pivot_x-item.vy*sprite.pivot_y;
            let det: F32 = item.ux*item.vy-item.uy*item.vx;
            if !is_finite(item.x) || !is_finite(item.y) || !is_finite(det) || abs(det) < 0.000000000001 { continue; }
            let cx: F32 = item.x+(item.ux+item.vx)*0.5;
            let cy: F32 = item.y+(item.uy+item.vy)*0.5;
            if abs(cx) > half_x+(abs(item.ux)+abs(item.vx))*0.5 ||
                abs(cy) > half_y+(abs(item.uy)+abs(item.vy))*0.5 { continue; }
            if (sprite.flags & U32(2)) != 0 {
                item.x = item.x+item.ux; item.y = item.y+item.uy;
                item.ux = -item.ux; item.uy = -item.uy;
            }
            if (sprite.flags & U32(4)) != 0 {
                item.x = item.x+item.vx; item.y = item.y+item.vy;
                item.vx = -item.vx; item.vy = -item.vy;
            }
            item.texture = library.materials[binding.material].texture.index;
            item.width = 1;
            item.height = 1;
            if item.texture != 0 {
                let level: AkTextureLevel = library.textures[item.texture].levels[0];
                let frame: U32 = ak_canvas_frame(sprite,library.canvas_time);
                let col: USize = cast<USize>(frame%sprite.columns);
                let line: USize = cast<USize>(frame/sprite.columns);
                item.u0 = level.width*col/cast<USize>(sprite.columns);
                item.v0 = level.height*line/cast<USize>(sprite.rows);
                item.width = level.width*(col+1)/cast<USize>(sprite.columns)-item.u0;
                item.height = level.height*(line+1)/cast<USize>(sprite.rows)-item.v0;
                if item.width == 0 || item.height == 0 { continue; }
            }
            if len(&items) != 0 && items[len(&items)-1].layer > item.layer { sorted = false; }
            push(&mut items,item);
        }
        if !sorted { ak_canvas_sort(&mut items); }
        return move items;
    }

    fn ak_canvas_blend(dst: U32, texel: U32, item: AkSpriteQuad, linear: &Array<F32,256>) -> U32 {
        let alpha: F32 = cast<F32>(texel >> 24)*item.opacity/255.0;
        if alpha >= 1.0 && item.tint.x == 1.0 && item.tint.y == 1.0 && item.tint.z == 1.0 {
            return U32(0xff000000) | ((texel & 255) << 16) | (texel & U32(0xff00)) | ((texel >> 16) & 255);
        }
        let inv: F32 = 1.0-alpha;
        let r: F32 = linear[cast<USize>(texel & 255)]*item.tint.x*alpha+linear[cast<USize>((dst >> 16) & 255)]*inv;
        let g: F32 = linear[cast<USize>((texel >> 8) & 255)]*item.tint.y*alpha+linear[cast<USize>((dst >> 8) & 255)]*inv;
        let b: F32 = linear[cast<USize>((texel >> 16) & 255)]*item.tint.z*alpha+linear[cast<USize>(dst & 255)]*inv;
        return U32(0xff000000) | (ak_texture_srgb(r) << 16) | (ak_texture_srgb(g) << 8) | ak_texture_srgb(b);
    }

    fn ak_canvas_raster(pixels: &mut Buffer<U32>, ids: &mut Buffer<U32>, picking: Bool, width: USize, height: USize,
        half_x: F32, half_y: F32, item: AkSpriteQuad, library: &AkMeshLibrary) -> Unit {
        let fw: F32 = cast<F32>(width);
        let fh: F32 = cast<F32>(height);
        let sx: F32 = fw/(2.0*half_x);
        let sy: F32 = fh/(2.0*half_y);
        let cx: F32 = item.x+(item.ux+item.vx)*0.5;
        let cy: F32 = item.y+(item.uy+item.vy)*0.5;
        let hx: F32 = (abs(item.ux)+abs(item.vx))*0.5;
        let hy: F32 = (abs(item.uy)+abs(item.vy))*0.5;
        if !is_finite(cx+hx) || !is_finite(cx-hx) || !is_finite(cy+hy) || !is_finite(cy-hy) { return; }
        let x0: USize = cast<USize>(floor(ak_math_clamp((half_x+cx-hx)*sx,0.0,fw)));
        let x1: USize = cast<USize>(ceil(ak_math_clamp((half_x+cx+hx)*sx,0.0,fw)));
        let y0: USize = cast<USize>(floor(ak_math_clamp((half_y-cy-hy)*sy,0.0,fh)));
        let y1: USize = cast<USize>(ceil(ak_math_clamp((half_y-cy+hy)*sy,0.0,fh)));
        let inv: F32 = 1.0/(item.ux*item.vy-item.uy*item.vx);
        let texture: &AkTexture = &library.textures[item.texture];
        for y in y0..y1 {
            let dy: F32 = half_y-(cast<F32>(y)+0.5)/sy-item.y;
            for x in x0..x1 {
                let dx: F32 = (cast<F32>(x)+0.5)/sx-half_x-item.x;
                let u: F32 = (dx*item.vy-dy*item.vx)*inv;
                let v: F32 = (dy*item.ux-dx*item.uy)*inv;
                if !(u >= 0.0 && v >= 0.0 && u < 1.0 && v < 1.0) { continue; }
                let mut color: U32 = 0xffffffff;
                if item.texture != 0 {
                    let px: USize = cast<USize>(floor(u*cast<F32>(item.width)));
                    let py: USize = cast<USize>(floor(v*cast<F32>(item.height)));
                    if px >= item.width || py >= item.height { continue; }
                    color = texture.pixels[(py+item.v0)*texture.levels[0].width+px+item.u0];
                    if (color >> 24) == 0 { continue; }
                }
                let at: USize = y*width+x;
                pixels[at] = ak_canvas_blend(pixels[at],color,item,&library.linear);
                if picking { ids[at] = item.id; }
            }
        }
    }
}
