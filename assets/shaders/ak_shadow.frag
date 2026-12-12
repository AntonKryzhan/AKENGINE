#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"

layout(location = 0) in vec2 texcoord;
layout(location = 1) in float clipX;

void main() {
    float alpha = akSampleDiffuse(texcoord).a;
    if (abs(clipX) > 1.0 || alpha < 0.5) discard;
}
