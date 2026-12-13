#version 450
layout(push_constant) uniform Layer { uvec4 rect; uvec4 sizes; } ui;
const vec2 corner[6] = vec2[6](vec2(0,0),vec2(1,0),vec2(0,1),vec2(0,1),vec2(1,0),vec2(1,1));
void main() {
    vec2 p = vec2(ui.rect.xy) + corner[gl_VertexIndex] * vec2(ui.rect.zw);
    gl_Position = vec4(2.0 * p / vec2(ui.sizes.xy) - 1.0, 0.0, 1.0);
}
