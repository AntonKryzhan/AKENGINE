#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_LIGHT_SET 0
#include "ak_pbr.glsl"

layout(set = 0, binding = 0) uniform sampler2D baseMetalMap;
layout(set = 0, binding = 1) uniform sampler2D normalMap;
layout(set = 0, binding = 2) uniform sampler2D emissiveMap;
layout(set = 0, binding = 3) uniform sampler2D depthMap;

layout(location = 0) out vec4 radiance;

layout(push_constant) uniform Camera {
    vec4 projection;
    vec4 dimensions;
    vec4 background;
} camera;

vec3 decodeNormal(vec2 oct) {
    vec3 n = vec3(oct, 1.0 - abs(oct.x) - abs(oct.y));
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    n.xy -= max(-n.z, 0.0) * side;
    return normalize(n);
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 emission = texelFetch(emissiveMap, pixel, 0);
    if (emission.a == 0.0) {
        radiance = vec4(camera.background.rgb, 1.0);
        return;
    }
    vec4 albedo = texelFetch(baseMetalMap, pixel, 0);
    vec4 material = texelFetch(normalMap, pixel, 0);
    float depth = texelFetch(depthMap, pixel, 0).r;
    float delta = depth - camera.projection.z;
    float z = abs(delta) > 1.0e-12 ? camera.projection.w / delta : camera.dimensions.z;
    z = clamp(z, camera.dimensions.w, camera.dimensions.z);
    vec2 ndc = gl_FragCoord.xy * camera.dimensions.xy * 2.0 - 1.0;
    vec3 position = vec3(vec2(ndc.x, -ndc.y) * z / camera.projection.xy, z);
    vec3 light = akRadiance(position, decodeNormal(material.xy), albedo.rgb, material.z,
        albedo.a, material.w, emission.rgb);
    radiance = vec4(light, 1.0);
}
