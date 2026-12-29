#version 450
#extension GL_GOOGLE_include_directive : require
// Same instance addresses, poses, morphs and foliage deformation as the G-buffer.
#define AK_VIRTUAL
#include "ak_surface.glsl"
#include "ak_instance.glsl"
#include "ak_meadow.glsl"
#define AK_PINE_VERTEX
#include "ak_pine.glsl"
layout(location=4) flat out vec2 pineFrame;
layout(location=6) flat out uint plantAtlas;
layout(location=7) out vec3 plantTint;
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
    pineFrame=vec2(-1,0); plantAtlas=0u; plantTint=vec3(1);
    if (list != 0u && surface.factors.w < 2.0) {
        uint at = data[1] + data[data[1]+list+gl_InstanceIndex];
        bool grass=false;
        uint descriptor=data[at+15u];
        if((descriptor&0x80000000u)!=0u) {
            uint tree=descriptor&0x7fffffffu;
            uint row=data[1]+tree;
            uint vertex=uint(gl_VertexIndex)-data[row+1u];
            if(vertex>=data[row+2u]) {
                plantAtlas=data[row];
                pineFrame=akPineFace(at,p,n,tree);
            } else {
                grass=data[row+13u]!=0u;
                uint tint=data[row+24u+2u*vertex];
                plantTint=vec3((uvec3(tint)>>uvec3(0,10,20))&1023u)/255.75;
                if(grass) meadowTransform(at,row,vertex,p,n,plantTint,pineFrame);
            }
        } else if (surface.emission.w==2.0 && uv.x>1.5) pineFrame=akPineFace(at,p,n,0u);
        if(!grass) instanceTransform(at,p,n);
        uint key = data[at+11] >> 8;
        entity = key > 1u ? key-1u : 0u;
    }
    texcoord = uv;
    gl_Position = vec4(p.x*surface.projection.x,-p.y*surface.projection.y,
                       p.z*surface.projection.z+surface.projection.w,p.z);
}
