#version 450

layout(location = 0) in vec3 vertexLight;
layout(location = 1) in vec2 vertexUV;
layout(location = 0) out vec4 fragmentColor;

layout(set = 0, binding = 0) uniform sampler2D diffuseMap;
layout(push_constant) uniform Draw {
    vec4 projection;
    vec4 tint;
    vec4 texTransform;
} draw;

void main() {
    vec2 uv = vertexUV * draw.texTransform.xy + draw.texTransform.zw;
    uv.y = 1.0 - uv.y;
    if (any(isinf(uv)) || any(isnan(uv))) {
        uv = vec2(0.0);
    }
    vec4 texel = texture(diffuseMap, uv);
    if (texel.a < 0.5) {
        discard;
    }
    fragmentColor = vec4(vertexLight * draw.tint.rgb * (texel.rgb / texel.a), 1.0);
}
