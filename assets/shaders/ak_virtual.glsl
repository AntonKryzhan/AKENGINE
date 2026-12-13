// Table offsets are in uints. Physical addresses point to texel (1,1)
// inside 130x130 slots. One repeat gutter also covers clamped footprints.
#ifdef AK_PBR_MAPS
layout(std430,set=0,binding=5) buffer VirtualTable { uint vt[]; };
#else
layout(std430,set=0,binding=5) readonly buffer VirtualTable { uint vt[]; };
#endif

vec4 akVirtualLevel(sampler2D atlas, uint meta, bool bounded, vec2 uv, uint mip) {
    uvec2 base = uvec2(vt[meta],vt[meta+1]);
    uint tail = vt[meta+3];
    for (uint level=mip; level<=max(mip,tail); ++level) {
        uvec2 size = max(base>>level,uvec2(1));
        vec2 p = bounded ? clamp(uv*vec2(size),vec2(0.5),vec2(size)-0.5) : fract(uv)*vec2(size);
        uint address = vt[meta+4+level];
        if (level<tail) {
            uvec2 tile = min(uvec2(p),size-1u)>>7;
            uint page = address+tile.y*((size.x+127u)>>7)+tile.x;
            address = vt[vt[0]+page];
#ifdef AK_PBR_MAPS
            // A rotating 4x4 pattern avoids an atomic on every hit. Missing
            // pages request immediately, including thin alpha-tested geometry.
            uvec2 pixel = uvec2(gl_FragCoord.xy)&3u;
            if (level==mip && (address==0u || (pixel.x+4u*pixel.y)==vt[3]))
                atomicOr(vt[vt[1]+(page>>5)],1u<<(page&31u));
#endif
            if (address==0u) continue;
            p -= vec2(tile<<7);
        }
        vec2 offset = vec2(address&65535u,address>>16);
        return textureLod(atlas,(offset+p)/vec2(textureSize(atlas,0)),0.0);
    }
    return vec4(0.0);
}

vec4 akMapSample(sampler2D tex, vec2 uv, uint channel) {
    uint ref = vt[4u+surface.pages.x*5u+channel];
    uint meta = ref&0x7fffffffu;
    float bias = uintBitsToFloat(vt[2]);
    if (meta==0u) return texture(tex,uv,bias);
    vec2 scale = vec2(vt[meta],vt[meta+1]);
    vec2 dx = dFdx(uv)*scale, dy = dFdy(uv)*scale;
    float lod = clamp(0.5*log2(max(1.e-10,max(dot(dx,dx),dot(dy,dy))))+bias,0.0,float(vt[meta+2]-1u));
    bool bounded = (ref&0x80000000u)!=0u;
    vec4 a = akVirtualLevel(tex,meta,bounded,uv,uint(lod));
    if (fract(lod)<0.0001) return a;
    return mix(a,akVirtualLevel(tex,meta,bounded,uv,uint(lod)+1u),fract(lod));
}
