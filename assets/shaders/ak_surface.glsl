layout(push_constant) uniform Surface {
    vec4 projection;
    vec4 baseColor;
    vec4 uvTransform;
    vec4 factors;
    vec4 emission;
    vec4 maps;
#if defined(AK_VIRTUAL) || defined(AK_DRAW_OWNER)
    uvec4 pages;
#endif
} surface;

#ifdef AK_SURFACE_TEXTURE
layout(set = 0, binding = 0) uniform sampler2D diffuseMap;

vec2 akSurfaceUV(vec2 texcoord) {
    vec2 uv = texcoord * surface.uvTransform.xy + surface.uvTransform.zw;
    uv.y = 1.0 - uv.y;
    if (any(isinf(uv)) || any(isnan(uv))) uv = vec2(0.0);
    return uv;
}

#ifdef AK_VIRTUAL
#include "ak_virtual.glsl"
#else
#define akMapSample(tex,coord,channel) texture(tex,coord)
#endif

vec4 akSampleDiffuse(vec2 texcoord) {
    return akMapSample(diffuseMap, akSurfaceUV(texcoord), 0u);
}

vec3 akBaseColor(vec4 texel) {
    return clamp(surface.baseColor.rgb, 0.0, 1.0) * clamp(texel.rgb / max(texel.a, 1e-6), 0.0, 1.0);
}

#ifdef AK_PBR_MAPS
layout(set = 0, binding = 1) uniform sampler2D normalMap;
layout(set = 0, binding = 2) uniform sampler2D metalRoughMap;
layout(set = 0, binding = 3) uniform sampler2D occlusionMap;
layout(set = 0, binding = 4) uniform sampler2D emissionMap;

struct AkSurfaceSample {
    vec3 n;
    vec3 emission;
    float roughness;
    float metallic;
    float ao;
};

AkSurfaceSample akReadSurface(vec3 p, vec3 normal, vec2 texcoord) {
    vec2 uv = akSurfaceUV(texcoord);
    uint flags = uint(surface.maps.z);
    vec3 n = dot(normal, normal) > 1e-14 ? normalize(normal) : vec3(0,0,-1);
    AkSurfaceSample s = AkSurfaceSample(n, surface.emission.rgb, surface.factors.x, surface.factors.y, 1.0);
    if ((flags & 1u) != 0u) {
        vec3 dx = dFdx(p), dy = dFdy(p);
        vec2 du = dFdx(uv), dv = dFdy(uv);
        float det = du.x * dv.y - du.y * dv.x;
        vec3 t = (dx * dv.y - dy * du.y) * sign(det);
        vec3 b = (dy * du.x - dx * dv.x) * sign(det);
        t -= n * dot(t, n);
        vec3 local = akMapSample(normalMap, uv, 1u).rgb * 2.0 - 1.0;
        // BC5 stores only tangent X and Y. The absent blue channel samples as zero.
        if (local.z <= -0.99999) local.z = sqrt(max(0.0, 1.0 - dot(local.xy, local.xy)));
        local.xy *= surface.maps.x;
        if (dot(t,t) > 1e-24 && dot(local,local) > 1e-12 && abs(det) > 1e-18) {
            t = normalize(t);
            vec3 bitangent = cross(n,t);
            if (dot(b,bitangent) < 0.0) bitangent = -bitangent;
            s.n = normalize(mat3(t, bitangent, n) * local);
        }
    }
    if ((flags & 2u) != 0u) {
        vec2 rm = akMapSample(metalRoughMap, uv, 2u).gb;
        s.roughness *= rm.x;
        s.metallic *= rm.y;
    }
    if ((flags & 4u) != 0u) s.ao = mix(1.0, akMapSample(occlusionMap, uv, 3u).r, surface.maps.y);
    if ((flags & 8u) != 0u) s.emission *= akMapSample(emissionMap, uv, 4u).rgb;
    return s;
}
#endif
#endif
