#version 450
#ifdef AK_RAY
#extension GL_EXT_ray_query : require
#endif
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#define AK_PBR_MAPS
#include "ak_surface.glsl"
#define AK_LIGHT_SET 1
#define AK_OPAQUE_GEOMETRY
#include "ak_pbr.glsl"
#include "ak_shader_graph.glsl"
#include "ak_decal.glsl"
#include "ak_pine.glsl"
layout(location=4) flat in vec2 pineFrame;
layout(location=6) flat in uint plantAtlas;
layout(location=7) in vec3 plantTint;

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 2) in vec3 viewPosition;
layout(location = 3) flat in float motionKey;
layout(location = 0) out vec4 baseMetal;
layout(location = 1) out vec4 normalRoughness;
layout(location = 2) out vec4 emissiveCoverage;
#ifdef AK_OBJECT_ID
layout(location=5) flat in uint objectId;
layout(location=3) out uint visibleId;
#endif

vec2 encodeNormal(vec3 normal) {
    vec3 n = normal / max(dot(abs(normal), vec3(1.0)), 1.0e-8);
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    return n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * side;
}

void main() {
    vec4 texel = akSampleDiffuse(texcoord);
    AkSurfaceSample s = akReadSurface(viewPosition, viewNormal, texcoord);
    if (plantAtlas==0u && texel.a < 0.5) discard;

    vec3 base = akBaseColor(texel)*plantTint;
    float alpha = texel.a;
    if (pineFrame.x>=0.0) {
        vec3 rgb;
        vec3 sample_=akPineResolve(texcoord,pineFrame,plantAtlas,rgb);
        vec3 up=normalize(viewNormal);
        vec3 right=normalize(cross(-viewPosition,up));
        vec3 front=cross(up,right);
        s.n=normalize(right*sample_.x+up*sample_.y+front*sqrt(max(.001,1.0-dot(sample_.xy,sample_.xy))));
        if(plantAtlas!=0u) { base=rgb; s.roughness=.83; s.metallic=0.; }
        else base=sample_.z<.002 ? vec3(.19,.085,.039) : base*(.46+.54*sample_.z);
    } else akGraph(texcoord,viewPosition,viewNormal,s,base,alpha);
    akDecals(viewPosition,s,base);
#ifdef AK_OBJECT_ID
    // Share the exact coverage, displacement, LOD and alpha tests with color.
    visibleId=objectId;
#endif
    baseMetal = vec4(base, s.metallic);
    normalRoughness = vec4(encodeNormal(s.n), s.roughness, s.ao);
    // Keep material outputs for Film, reflections and AKARI. In Forward+
    // the HDR attachment carries the lit surface and the same motion key.
    vec3 rgb=clamp(s.emission,0.0,65504.0);
    if (akWord(6336u)!=0u)
        rgb=akRadiance(viewPosition,s.n,base,s.roughness,s.metallic,s.ao,rgb);
    emissiveCoverage = vec4(rgb,motionKey);
}
