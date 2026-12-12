#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_surface.glsl"
#include "ak_instance.glsl"

layout(location = 0) in vec3 position;
layout(location = 2) in vec2 uv;
layout(location = 0) out vec2 texcoord;
layout(location = 1) out float clipX;

float shadowAxis(uint p, vec3 point) {
    return dot(instanceVector(p),point)+uintBitsToFloat(data[p+3]);
}

void main() {
    uint header = data[1];
    uint level = uint(gl_InstanceIndex) & 1u;
    uint at = header + floatBitsToUint(surface.baseColor.w) + uint(gl_InstanceIndex/2)*16u;
    vec3 p = position;
    vec3 n = vec3(0,1,0);
    instanceTransform(at,p,n);
    float extent = uintBitsToFloat(data[header+21+level]);
    vec2 xy = vec2(shadowAxis(header+8,p),shadowAxis(header+12,p))/extent;
    clipX = xy.x;
    xy.x = 0.5*xy.x + (level == 0u ? -0.5 : 0.5);
    gl_Position = vec4(xy,shadowAxis(header+16,p),1.0);
    texcoord = uv;
}
