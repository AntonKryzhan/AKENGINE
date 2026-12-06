#version 450

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 0) out vec4 baseMetal;
layout(location = 1) out vec4 normalRoughness;
layout(location = 2) out vec4 emissiveCoverage;

layout(set = 0, binding = 0) uniform sampler2D diffuseMap;

layout(push_constant) uniform Surface {
    vec4 projection;
    vec4 baseColor;
    vec4 uvTransform;
    vec4 factors;
    vec4 emission;
} surface;

vec2 encodeNormal(vec3 normal) {
    vec3 n = normal / max(dot(abs(normal), vec3(1.0)), 1.0e-8);
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    return n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * side;
}

void main() {
    vec2 uv = texcoord * surface.uvTransform.xy + surface.uvTransform.zw;
    uv.y = 1.0 - uv.y;
    if (any(isinf(uv)) || any(isnan(uv))) uv = vec2(0.0);
    vec4 texel = texture(diffuseMap, uv);
    if (texel.a < 0.5) discard;

    vec3 base = clamp(surface.baseColor.rgb, 0.0, 1.0) * clamp(texel.rgb / texel.a, 0.0, 1.0);
    baseMetal = vec4(base, surface.factors.y);
    normalRoughness = vec4(encodeNormal(viewNormal), surface.factors.x, 1.0);
    emissiveCoverage = vec4(clamp(surface.emission.rgb, 0.0, 65504.0), 1.0);
}
