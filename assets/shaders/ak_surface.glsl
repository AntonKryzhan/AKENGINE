layout(push_constant) uniform Surface {
    vec4 projection;
    vec4 baseColor;
    vec4 uvTransform;
    vec4 factors;
    vec4 emission;
} surface;

#ifdef AK_SURFACE_TEXTURE
layout(set = 0, binding = 0) uniform sampler2D diffuseMap;

vec4 akSampleDiffuse(vec2 texcoord) {
    vec2 uv = texcoord * surface.uvTransform.xy + surface.uvTransform.zw;
    uv.y = 1.0 - uv.y;
    if (any(isinf(uv)) || any(isnan(uv))) uv = vec2(0.0);
    return texture(diffuseMap, uv);
}

vec3 akBaseColor(vec4 texel) {
    return clamp(surface.baseColor.rgb, 0.0, 1.0) * clamp(texel.rgb / texel.a, 0.0, 1.0);
}
#endif
