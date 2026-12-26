#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"
layout(std430,set=1,binding=4) readonly buffer PickData { uint data[]; };
uint akWord(uint i) { return data[data[1]+i]; }
#include "ak_pine.glsl"
layout(location=4) flat in vec2 pineFrame;
layout(location=6) flat in uint plantAtlas;
layout(location=7) in vec3 plantTint;
layout(location=0) in vec2 texcoord;
layout(location=1) flat in uint entity;
layout(location=0) out uint objectId;

void main() {
    if (entity == 0u) discard;
    vec3 rgb;
    if (pineFrame.x>=0.0) akPineResolve(texcoord,pineFrame,plantAtlas,rgb);
    if (plantAtlas!=0u) { objectId=entity; return; }
    float alpha = akSampleDiffuse(texcoord).a;
    if (surface.factors.z < 1.0 ? alpha*surface.factors.z <= 0.001 : alpha < 0.5) discard;
    objectId = entity;
}
