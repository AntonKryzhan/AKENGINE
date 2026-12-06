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

void main() {
    gl_Position = vec4(position.x * surface.projection.x, -position.y * surface.projection.y,
        position.z * surface.projection.z + surface.projection.w, position.z);
    viewNormal = normal;
    texcoord = uv;
#ifdef AK_FORWARD
    viewPosition = position;
#endif
}
