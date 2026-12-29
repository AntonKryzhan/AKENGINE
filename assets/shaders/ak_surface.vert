#version 450
#extension GL_GOOGLE_include_directive : require

layout(location = 0) in vec3 position;
layout(location = 2) in vec2 uv;
layout(location = 3) in vec3 normal;

layout(location = 0) out vec3 viewNormal;
layout(location = 1) out vec2 texcoord;

layout(location = 2) out vec3 viewPosition;

#ifdef AK_OBJECT_ID
#define AK_VIRTUAL
layout(location=5) flat out uint objectId;
#endif
#include "ak_surface.glsl"
#ifndef AK_FORWARD
#include "ak_instance.glsl"
#include "ak_meadow.glsl"
#define AK_PINE_VERTEX
#include "ak_pine.glsl"
layout(location=4) flat out vec2 pineFrame;
layout(location=6) flat out uint plantAtlas;
layout(location=7) out vec3 plantTint;
layout(location=8) out float skyAccess;
layout(location=9) flat out uvec2 plantOptics;
layout(location = 3) flat out float motionKey;
#else
layout(std430,set=1,binding=4) readonly buffer ParticleTable { uint data[]; };
vec3 particleVector(uint at) { return uintBitsToFloat(uvec3(data[at],data[at+1],data[at+2])); }
#endif

void main() {
    vec3 p = position;
    vec3 n = normal;
#ifndef AK_FORWARD
    uint list = floatBitsToUint(surface.baseColor.w);
#ifdef AK_OBJECT_ID
    objectId=surface.pages.y;
#endif
    motionKey=-1.0; skyAccess=1.; plantOptics=uvec2(0u);
    pineFrame=vec2(-1,0); plantAtlas=0u; plantTint=vec3(1);
    if (list != 0) {
        uint at=data[1]+data[data[1]+list+gl_InstanceIndex];
        uint descriptor=data[at+15u];
        bool grass=false;
        if((descriptor&0x80000000u)!=0u) {
            uint tree=descriptor&0x7fffffffu;
            uint row=data[1]+tree;
            uint vertex=uint(gl_VertexIndex)-data[row+1u];
            if(vertex>=data[row+2u]) {
                plantAtlas=data[row];
                pineFrame=akPineFace(at,p,n,tree);
            } else {
                uint tint=data[row+24u+2u*vertex];
                plantTint=vec3((uvec3(tint)>>uvec3(0,10,20))&1023u)/255.75;
                grass=data[row+13u]!=0u;
                if(grass) meadowTransform(at,row,vertex,p,n,plantTint,pineFrame);
                else if((tint>>30u)!=0u) {
                    // Strip section class and exposure from the packed tint.
                    plantTint=unpackUnorm4x8(tint).rgb*4.;
                    skyAccess=float((tint>>24u)&63u)/63.;
                    plantOptics=uvec2(data[row+14u],data[row+15u]);
                    pineFrame.x=(tint>>30u)==1u ? -2. : -1.5;
                }
            }
        } else if (surface.emission.w==2.0 && uv.x>1.5) pineFrame=akPineFace(at,p,n,0u);
        if(!grass) instanceTransform(at,p,n);
        uint key=data[at+11]>>8;
#ifdef AK_OBJECT_ID
        objectId=key>1u ? key-1u : 0u;
#endif
        // Exact integers in the existing FP16 coverage lane. Deforming surfaces
        // reject history when no rigid transform can describe their motion.
        if (key>0u && key<=2048u && data[at+15]==0u && surface.emission.w==0.0) motionKey=float(key);
    }
#else
    texcoord = uv;
    uint list=floatBitsToUint(surface.baseColor.w);
    if (surface.factors.w>=2.0 && list!=0u) {
        uint base=uint(data.length())-12u*(data[data[1]+6326u]-data[data[1]+list]);
        uint at=base+12u*data[base+12u*gl_InstanceIndex+10u];
        vec2 cs=uintBitsToFloat(uvec2(data[at+8u],data[at+9u]));
        vec2 d=(uv*vec2(2.0,-2.0)+vec2(-1,1))*uintBitsToFloat(data[at+3u]);
        bool flame=data[data[1]+list+6u]==6u && surface.factors.w<3.0;
        if (flame) d.x*=.68;
        p=particleVector(at);
        p.xy+=mat2(cs,vec2(-cs.y,cs.x))*d;
        n=particleVector(at+4u);
        if (flame) texcoord.x=2.5+.68*(uv.x-.5);
        texcoord.y+=2.0*floor(255.0*uintBitsToFloat(data[at+7u])+0.5);
    }
#endif
    gl_Position = vec4(p.x * surface.projection.x, -p.y * surface.projection.y,
        p.z * surface.projection.z + surface.projection.w, p.z);
    uint head=data[1];
    if(head+6324u<uint(data.length())) {
        uint film=data[head+6324u];
        if(film!=0u && head+film+23u<uint(data.length())) {
            uint opt=data[head+film+23u];
            uint j=head+film+opt+28u;
            if(opt!=0u && j+1u<uint(data.length()))
                gl_Position.xy+=2.0*p.z*uintBitsToFloat(uvec2(data[j],data[j+1u]));
        }
    }
    viewNormal = n;
#ifndef AK_FORWARD
    texcoord = uv;
#endif
    viewPosition = p;
}
