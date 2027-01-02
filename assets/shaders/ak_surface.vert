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

// Stable in the material frame, including when the shard spins. Adjacent
// triangles share the same displacement along every fracture edge.
float rubbleNoise(vec3 v) {
    vec3 q=fract(v*.1031);
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}

void rubbleSurface(uint at,inout vec3 p,inout vec3 n) {
    uint code=data[at+7u], style=code&127u;
    vec3 size=instanceVector(at+8u);
    vec3 seed=vec3((uvec3(code)>>uvec3(8,16,24))&255u)*.00392157;
    bool wood=style==2u || style==7u;
    bool glass=style==4u || style==9u;
    float noise=rubbleNoise(seed*13.7+p*5.1)-.5;
    float taper=1.+p.y*(seed.x-.5)*(wood?.65:.31);
    vec2 shear=(seed.yz-.5)*(wood?.18:.49);
    p.xz=p.xz*taper+p.y*shear;
    n.y-=dot(n.xz,shear);
    p*=1.+noise*(glass?.19:.38);
    if(wood) {
        p.xz*=.72;
        p.y+=.32*noise;
        if(size.x>max(size.y,size.z)) { p=vec3(p.y,-p.x,p.z); n=vec3(n.y,-n.x,n.z); }
        else if(size.z>size.y) { p=vec3(p.x,-p.z,p.y); n=vec3(n.x,-n.z,n.y); }
    } else if(glass) {
        // A broken pane has a sharp tip and a thin cut edge.
        p.x*=.53-.27*p.z;
        p.z*=.73;
        p.y*=.36;
        if(size.x<min(size.y,size.z)) { p=vec3(p.y,-p.x,p.z); n=vec3(n.y,-n.x,n.z); }
        else if(size.z<size.y) { p=vec3(p.x,-p.z,p.y); n=vec3(n.x,-n.z,n.y); }
    }
    vec3 q=p*size;
    vec3 face=abs(n)/max(size,vec3(.0001));
    vec2 plane=face.y>max(face.x,face.z) ? q.xz : (face.x>face.z ? q.zy : q.xy);
    texcoord=seed.xy+plane*(wood?.92:1.43);
    plantTint=instanceVector(at+12u);
    float grain=rubbleNoise(seed*23.+floor(p*12.));
    plantTint*=mix(.76,1.16,grain);
    if(glass) {
        vec3 eye=normalize(-instanceVector(at+4u)+vec3(0,0,.0001));
        vec3 normalV=rotateInstance(jointColumn(at),normalize(n/max(size,vec3(.0001))));
        float rim=1.-abs(dot(normalV,eye));
        float sky=smoothstep(-.45,.32,reflect(-eye,normalV).y);
        vec3 reflection=mix(vec3(.082,.138,.162),vec3(.54,.73,.82),sky);
        plantTint=reflection*(.72+.32*grain)+vec3(.76,.93,1.)*rim*rim*rim;
    }
}
#else
layout(std430,set=1,binding=4) readonly buffer ParticleTable { uint data[]; };
vec3 particleVector(uint at) { return uintBitsToFloat(uvec3(data[at],data[at+1],data[at+2])); }
#endif

void main() {
    vec3 p = position;
    vec3 n = normal;
#ifndef AK_FORWARD
    texcoord = uv;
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
        if(data[at+11u]==0xfffffffeu) rubbleSurface(at,p,n);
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
        if (data[data[1]+list+6u]==7u) {
            uint kind=data[at+11u];
            texcoord.x+=2.0*float(kind);
            if (kind==4u) d*=vec2(1.85,.16);
            if (kind==5u) d*=vec2(2.2,.43);
        }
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
    viewPosition = p;
}
