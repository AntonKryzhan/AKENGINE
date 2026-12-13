#version 450
layout(push_constant) uniform Layer { uvec4 rect; uvec4 sizes; } ui;
layout(std430,set=0,binding=0) readonly buffer Surface { uint pixels[]; };
layout(location=0) out vec4 result;
void main() {
    uvec2 p = uvec2(gl_FragCoord.xy * vec2(ui.sizes.xy) / vec2(ui.sizes.zw & uvec2(0x7fffffffu))) - ui.rect.xy;
    if (any(greaterThanEqual(p,ui.rect.zw))) discard;
    vec4 c = unpackUnorm4x8(pixels[p.y * ui.rect.z + p.x]).bgra;
    if (c.a == 0.0) discard;
    if ((ui.sizes.w & 0x80000000u) != 0u)
        c.rgb = mix(pow((c.rgb + 0.055) / 1.055,vec3(2.4)),c.rgb / 12.92,lessThanEqual(c.rgb,vec3(0.04045)));
    result = vec4(c.rgb * c.a, c.a);
}
