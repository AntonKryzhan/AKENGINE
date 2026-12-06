#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_LIGHT_SET 1
#define AK_SURFACE_TEXTURE
#include "ak_pbr.glsl"
#include "ak_surface.glsl"

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 2) in vec3 viewPosition;
layout(location = 0) out vec4 hdr;

void main() {
    vec4 texel = akSampleDiffuse(texcoord);
    float dissolve = surface.factors.z;
    if (surface.factors.w != 0.0) {
        vec3 direction = akUnit(-viewPosition, vec3(0.0, 0.0, -1.0));
        vec3 normal = akUnit(viewNormal, direction);
        float facing = clamp(abs(dot(normal, direction)), 0.0, 1.0);
        dissolve = 1.0 - (1.0 - dissolve) * facing;
    }
    float alpha = texel.a * dissolve;
    if (alpha <= 0.0) discard;
    vec3 radiance = akRadiance(viewPosition, viewNormal, akBaseColor(texel), surface.factors.x, surface.factors.y,
        1.0, surface.emission.rgb);
    hdr = vec4(radiance * alpha, alpha);
}
