#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_surface.glsl"
#include "ak_instance.glsl"

layout(location = 0) in vec3 position;
layout(location = 3) in vec3 normal;
layout(location = 2) in vec2 uv;
layout(location = 0) out vec2 texcoord;

float shadowAxis(uint p, vec3 point) {
    return dot(instanceVector(p),point)+uintBitsToFloat(data[p+3]);
}

void main() {
    uint header = data[1];
    uint list = header + floatBitsToUint(surface.baseColor.w);
    uint at = header + data[list+gl_InstanceIndex];
    vec3 p = position;
    vec3 n = normal;
    instanceTransform(at,p,n);
    if (surface.projection.w>0.0) {
        uint face=header+data[header+6337]+(uint(surface.projection.w)-1u)*16u;
        p-=instanceVector(face+12u);
        vec2 xy=vec2(dot(instanceVector(face),p),dot(instanceVector(face+4u),p));
        float w=dot(instanceVector(face+8u),p);
        gl_Position=vec4(xy*uintBitsToFloat(data[face+3u]),
            w*uintBitsToFloat(data[face+11u])+uintBitsToFloat(data[face+7u]),w);
    } else {
        vec2 xy = vec2(shadowAxis(header+8,p),shadowAxis(header+12,p));
        xy = (xy-surface.projection.xy)*surface.projection.z;
        gl_Position = vec4(xy,shadowAxis(header+16,p),1.0);
    }
    texcoord = uv;
}
