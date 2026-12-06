#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 0) out vec4 baseMetal;
layout(location = 1) out vec4 normalRoughness;
layout(location = 2) out vec4 emissiveCoverage;

vec2 encodeNormal(vec3 normal) {
    vec3 n = normal / max(dot(abs(normal), vec3(1.0)), 1.0e-8);
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    return n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * side;
}

void main() {
    vec4 texel = akSampleDiffuse(texcoord);
    if (texel.a < 0.5) discard;

    baseMetal = vec4(akBaseColor(texel), surface.factors.y);
    normalRoughness = vec4(encodeNormal(viewNormal), surface.factors.x, 1.0);
    emissiveCoverage = vec4(clamp(surface.emission.rgb, 0.0, 65504.0), 1.0);
}
