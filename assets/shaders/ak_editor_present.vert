#version 450
layout(push_constant) uniform View {
    ivec4 viewport;
    uvec4 canvas;
    vec4 origin, right, up, front;
    uvec4 outputSize;
} pc;

void main() {
    // The full-window pixel path is used by tools with a software canvas.
    if (pc.outputSize.z == 0u) {
        vec2 p = vec2(gl_VertexIndex == 1,gl_VertexIndex == 2);
        gl_Position = vec4(p*4.0-1.0,0.0,1.0);
        return;
    }
    const uvec2 corners[6] = uvec2[](uvec2(0,0),uvec2(1,0),uvec2(0,1),
                                     uvec2(0,1),uvec2(1,0),uvec2(1,1));
    vec2 p = vec2(pc.viewport.xy)+vec2(pc.viewport.zw)*vec2(corners[gl_VertexIndex]);
    gl_Position = vec4(2.0*p/vec2(pc.canvas.xy)-1.0,0.0,1.0);
}
