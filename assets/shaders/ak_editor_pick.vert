#version 450
#extension GL_GOOGLE_include_directive : require
// Same instance addresses, poses, morphs and foliage deformation as the G-buffer.
#define AK_VIRTUAL
#include "ak_surface.glsl"
#include "ak_instance.glsl"
#define AK_PINE_VERTEX
#include "ak_pine.glsl"
layout(location=4) flat out vec2 pineFrame;
layout(location=0) in vec3 position;
layout(location=2) in vec2 uv;
layout(location=3) in vec3 normal;
layout(location=0) out vec2 texcoord;
layout(location=1) flat out uint entity;

void main() {
    vec3 p = position;
    vec3 n = normal;
    uint list = floatBitsToUint(surface.baseColor.w);
    entity = surface.pages.y;
    pineFrame=vec2(-1,0);
    if (list != 0u && surface.factors.w < 2.0) {
        uint at = data[1] + data[data[1]+list+gl_InstanceIndex];
        if (surface.emission.w==2.0 && uv.x>1.5) pineFrame=akPineFace(at,p,n);
        instanceTransform(at,p,n);
        uint key = data[at+11] >> 8;
        entity = key > 1u ? key-1u : 0u;
    }
    texcoord = uv;
    gl_Position = vec4(p.x*surface.projection.x,-p.y*surface.projection.y,
                       p.z*surface.projection.z+surface.projection.w,p.z);
}
