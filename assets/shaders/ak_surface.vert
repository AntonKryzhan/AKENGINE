#version 450
#extension GL_GOOGLE_include_directive : require

layout(location = 0) in vec3 position;
layout(location = 2) in vec2 uv;
layout(location = 3) in vec3 normal;

layout(location = 0) out vec3 viewNormal;
layout(location = 1) out vec2 texcoord;

#ifdef AK_FORWARD
layout(location = 2) out vec3 viewPosition;
#endif

#include "ak_surface.glsl"
#ifndef AK_FORWARD
#include "ak_instance.glsl"
#endif

void main() {
    vec3 p = position;
    vec3 n = normal;
#ifndef AK_FORWARD
    uint list = floatBitsToUint(surface.baseColor.w);
    if (list != 0) instanceTransform(data[1]+data[data[1]+list+gl_InstanceIndex],p,n);
#endif
    gl_Position = vec4(p.x * surface.projection.x, -p.y * surface.projection.y,
        p.z * surface.projection.z + surface.projection.w, p.z);
    viewNormal = n;
    texcoord = uv;
#ifdef AK_FORWARD
    viewPosition = position;
#endif
}
