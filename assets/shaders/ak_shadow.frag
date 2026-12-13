#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"

layout(location = 0) in vec2 texcoord;

void main() {
    float alpha = akSampleDiffuse(texcoord).a;
    if (alpha < 0.5) discard;
}
