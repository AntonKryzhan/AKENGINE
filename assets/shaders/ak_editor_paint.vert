#version 450
layout(set=0,binding=2,std430) readonly buffer Canvas { uint words[]; };
layout(push_constant) uniform View {
    ivec4 viewport;
    uvec4 canvas;
    vec4 origin, right, up, front;
    uvec4 outputSize;
} pc;
layout(location=0) flat out uvec4 paint;
layout(location=1) out vec2 local;

void main() {
    uint i = uint(gl_InstanceIndex)*4u;
    paint = uvec4(words[i],words[i+1],words[i+2],words[i+3]);
    uvec2 pos = uvec2(paint.x & 65535u,paint.x >> 16);
    uvec2 size = uvec2(paint.y & 65535u,paint.y >> 16);
    const uvec2 corners[6] = uvec2[](uvec2(0,0),uvec2(1,0),uvec2(0,1),
                                     uvec2(0,1),uvec2(1,0),uvec2(1,1));
    local = vec2(size*corners[gl_VertexIndex]);
    vec2 p = (vec2(pos)+local)/vec2(pc.canvas.xy);
    gl_Position = vec4(2.0*p-1.0,0.0,1.0);
}
