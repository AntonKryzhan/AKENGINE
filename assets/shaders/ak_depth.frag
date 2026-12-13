#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 2) in vec3 viewPosition;
layout(location = 3) flat in float motionKey;

void main() {
    if (akSampleDiffuse(texcoord).a < 0.5) discard;
}
