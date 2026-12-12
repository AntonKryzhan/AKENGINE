#version 450
#extension GL_GOOGLE_include_directive : require

layout(location = 0) in vec3 position;
layout(location = 2) in vec2 uv;
layout(location = 3) in vec3 normal;

layout(location = 0) out vec3 viewNormal;
layout(location = 1) out vec2 texcoord;

layout(location = 2) out vec3 viewPosition;

#include "ak_surface.glsl"
#ifndef AK_FORWARD
#include "ak_instance.glsl"
layout(location = 3) flat out float motionKey;
#endif

void main() {
    vec3 p = position;
    vec3 n = normal;
#ifndef AK_FORWARD
    uint list = floatBitsToUint(surface.baseColor.w);
    motionKey=-1.0;
    if (list != 0) {
        uint at=data[1]+data[data[1]+list+gl_InstanceIndex];
        instanceTransform(at,p,n);
        uint key=data[at+11]>>8;
        // Exact integers in the existing FP16 coverage lane. Deforming surfaces
        // reject history when no rigid transform can describe their motion.
        if (key>0u && key<=2048u && data[at+15]==0u && surface.emission.w==0.0) motionKey=float(key);
    }
#endif
    gl_Position = vec4(p.x * surface.projection.x, -p.y * surface.projection.y,
        p.z * surface.projection.z + surface.projection.w, p.z);
    viewNormal = n;
    texcoord = uv;
    viewPosition = p;
}
