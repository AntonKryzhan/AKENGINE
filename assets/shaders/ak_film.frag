#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_post.glsl"
#include "ak_film.glsl"
layout(set=0,binding=0) uniform sampler2D sourceMap;
layout(set=0,binding=1) uniform sampler2D historyMap;
layout(set=0,binding=2) uniform sampler2D meterMap;
layout(set=1,binding=0) uniform sampler2D baseMap;
layout(set=1,binding=1) uniform sampler2D normalMap;
layout(set=1,binding=2) uniform sampler2D emissiveMap;
layout(set=1,binding=3) uniform sampler2D depthMap;
layout(location=0) out vec4 result;

ivec2 bounded(ivec2 p) { return clamp(p,ivec2(0),textureSize(sourceMap,0)-1); }
vec3 source(ivec2 p) { return texelFetch(sourceMap,bounded(p),0).rgb; }
float depth(ivec2 p) {
    if(texelFetch(emissiveMap,p,0).a==0.0) return 0.0;
    float d=texelFetch(depthMap,p,0).r-post.projection.z;
    return abs(d)<1e-12 ? post.size.w : clamp(post.projection.w/d,post.offset.x,post.size.w);
}
vec3 unpackN(vec2 oct) {
    vec3 n=vec3(oct,1.0-abs(oct.x)-abs(oct.y));
    n.xy-=max(-n.z,0.0)*mix(vec2(-1),vec2(1),greaterThanEqual(n.xy,vec2(0)));
    return normalize(n);
}
vec3 eyeAt(vec2 uv,float z) { return vec3((uv*2.0-1.0)*vec2(1,-1)/post.projection.xy,1.0)*z; }
vec2 project(vec3 p) { return p.xy*post.projection.xy*vec2(0.5,-0.5)/p.z+0.5; }
bool outside(vec2 uv) { return any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1))); }
vec3 reprojection(ivec2 p,float z) {
    if(z<=0.0 || filmWord(16u)==0u) return vec3(0);
    float key=texelFetch(emissiveMap,p,0).a;
    if(key<2.0 || uint(key-2.0)>=filmWord(19u)) return vec3(0);
    uint at=28u+8u*uint(key-2.0);
    vec4 delta=filmVec(at+4u);
    if(delta.w==0.0) return vec3(0);
    vec4 q=filmVec(at);
    vec3 cur=eyeAt(gl_FragCoord.xy*post.size.xy,z);
    vec3 old=cur+2.0*cross(q.xyz,cross(q.xyz,cur)+q.w*cur)+delta.xyz;
    if(old.z<=post.offset.x) return vec3(0);
    vec2 uv=project(old);
    if(outside(uv)) return vec3(0);
    return vec3(uv/post.size.xy-0.5,old.z);
}
#ifdef AK_SSR
#define AK_LIGHT_SET 1
uint akWord(uint i) { return data[data[1]+i]; }
float akFloat(uint i) { return uintBitsToFloat(akWord(i)); }
vec4 akRead4(uint i) { return uintBitsToFloat(uvec4(data[i+4],data[i+5],data[i+6],data[i+7])); }
#define lightHeader uvec4(data[0],data[1],data[2],data[3])
vec3 akUnit(vec3 v,vec3 fallback) { return dot(v,v)>1.e-12 ? normalize(v) : fallback; }
#include "ak_noise.glsl"
#include "ak_atmosphere.glsl"
#include "ak_probes.glsl"
void main() {
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    vec3 base=source(pixel);
    result=vec4(base,1.0);
#ifdef AK_RAY_COMPOSITE
    // Opaque confidence is in HDR alpha. Premultiplied transparent layers
    // consume their share of the remaining screen-space contribution.
    float available=post.offset.y>0.0 ? 1.0-clamp(texelFetch(sourceMap,pixel,0).a,0.0,1.0) : 1.0;
    if (available==0.0) return;
#endif
    vec3 surface=texelFetch(normalMap,pixel,0).xyz;
    float z=depth(pixel);
    if(z<=0.0 || surface.z>=setting(10u)) return;
    vec3 normal=unpackN(surface.xy);
    vec3 point=eyeAt(gl_FragCoord.xy*post.size.xy,z);
    vec3 eye=normalize(point);
    float nv=clamp(-dot(eye,normal),0.0,1.0);
    if(nv<=0.0) return;
    vec3 dir=reflect(eye,normal);
    float start=max(0.005,z*2.0*post.size.y/post.projection.y);
    vec3 origin=point+normal*0.5*start;
    float reach=post.lens.x;
    if(dir.z<-0.00001) reach=min(reach,(post.offset.x-origin.z)/dir.z);
    if(reach<=start) return;
    int steps=16+8*int(setting(11u));
    float low=start;
    bool front=true;
    for(int k=1;k<=steps;++k) {
        float a=float(k)/float(steps);
        float dist=mix(start,reach,a*a);
        vec3 pt=origin+dir*dist;
        vec2 uv=project(pt);
        if(outside(uv)) break;
        ivec2 hit=bounded(ivec2(uv/post.size.xy));
        float d=depth(hit);
        if(d<=0.0 || pt.z<d) { front=true; low=dist; continue; }
        if(!front) { low=dist; continue; }
        front=false;
        float high=dist;
        for(int j=0;j<5;++j) {
            float t=(low+high)*0.5;
            vec3 q=origin+dir*t;
            ivec2 tap=bounded(ivec2(project(q)/post.size.xy));
            float test=depth(tap);
            if(test<=0.0 || q.z<test) low=t;
            else { high=t; hit=tap; }
        }
        low=dist;
        float gap=origin.z+dir.z*high-depth(hit);
        float facing=-dot(dir,unpackN(texelFetch(normalMap,hit,0).xy));
        if(gap>setting(9u) || all(equal(hit,pixel)) || facing<0.02 || high<start*1.25) continue;
        float edge=0.5-max(abs(uv.x-0.5),abs(uv.y-0.5));
        float gloss=1.0-surface.z/setting(10u);
        float weight=post.indirect.w*gloss*gloss*smoothstep(0.0,setting(15u),edge)*
            smoothstep(0.02,0.25,facing)*(1.0-high/reach)*(1.0-smoothstep(0.5,1.0,gap/setting(9u)));
#ifdef AK_RAY_COMPOSITE
        weight*=available;
#endif
        vec4 mat=texelFetch(baseMap,pixel,0);
        vec3 f0=mix(vec3(0.04),mat.rgb,mat.a);
        vec3 spec=mix(f0,vec3(1),pow(1.0-nv,5.0));
        // Trade the probe specular term for a trusted screen hit.
        if ((akWord(6338u)&2u)!=0u && weight>0.0) {
            float ao=texelFetch(normalMap,pixel,0).w;
            vec3 env=akApplyProbes(vec3(0),point,normal,mat.rgb,surface.z,mat.a,ao,vec4(0,0,0,1));
            if (akWord(6290u)!=0u) {
                AkAtmosphere f=akWeather();
                env*=exp(-akOpticalDepth(f,akWorldRay(f.rotation,eye),length(point)));
            }
            base=max(vec3(0),base-env*min(1.0,weight));
        }
        result=vec4(min(base+weight*spec*source(hit),vec3(65504)),1.0);
        return;
    }
}
#endif

#ifdef AK_TAA
vec3 ycg(vec3 c) { return vec3((c.r+2.0*c.g+c.b)*0.25,(c.r-c.b)*0.5,(2.0*c.g-c.r-c.b)*0.25); }
void main() {
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    vec3 now=source(pixel);
    vec3 left=source(pixel+ivec2(-1,0)),right=source(pixel+ivec2(1,0));
    vec3 up=source(pixel+ivec2(0,-1)),down=source(pixel+ivec2(0,1));
    vec3 center=ycg(now),l=ycg(left),r=ycg(right),u=ycg(up),d=ycg(down);
    vec3 lo=min(center,min(min(l,r),min(u,d)));
    vec3 hi=max(center,max(max(l,r),max(u,d)));
    float span=hi.x-lo.x;
    if(span>max(0.01,0.07*hi.x)) {
        // Match ak_film_taa even when history is unavailable.
        float dx=(l.x+r.x)*0.5-center.x,dy=(u.x+d.x)*0.5-center.x;
        float axis=clamp(0.5+(abs(dy)-abs(dx))/span,0.0,1.0);
        vec3 edge=mix(up+down,left+right,axis)*0.5;
        float blend=0.5*clamp(abs(dx+dy)/span-0.5,0.0,1.0);
        now=mix(now,edge,blend*(1.0+center.x)/(1.0+max(center.x,ycg(edge).x)));
    }
    float z=depth(pixel);
    result=vec4(now,min(z,65504.0));
    vec3 prior=reprojection(pixel,z);
    if(prior.z<=0.0 || prior.z>=65504.0) return;
    float speed=length(prior.xy-vec2(pixel));
    vec3 rgb=vec3(0);
    float weight=0.0;
    if(speed<0.001) {
        // A stationary reprojection can land either side of an integer texel.
        // Do not feed RGBA16F rounding error back into an unchanged pixel.
        vec4 prev=texelFetch(historyMap,pixel,0);
        if(prev.a<=0.0 || abs(prior.z-prev.a)>0.01+0.015*prior.z) return;
        vec3 tolerance=max(abs(now)*(1.0/1024.0),vec3(1.0/16777216.0));
        if(all(lessThanEqual(abs(prev.rgb-now),tolerance))) return;
        rgb=prev.rgb;
        weight=1.0;
    } else for(int i=0;i<4;++i) {
        vec2 tap=floor(prior.xy)+vec2(i&1,i>>1);
        vec4 old=texelFetch(historyMap,bounded(ivec2(tap)),0);
        if(old.a<=0.0 || abs(prior.z-old.a)>0.01+0.015*prior.z) continue;
        vec2 w=1.0-abs(tap-prior.xy);
        rgb+=old.rgb*w.x*w.y;
        weight+=w.x*w.y;
    }
    if(weight<0.1) return;
    for(int y=-1;y<=1;y+=2) for(int x=-1;x<=1;x+=2) {
        vec3 c=ycg(source(pixel+ivec2(x,y)));
        lo=min(lo,c); hi=max(hi,c);
    }
    vec3 c=clamp(ycg(rgb/weight),lo,hi);
    vec3 old=vec3(c.x+c.y-c.z,c.x+c.z,c.x-c.y-c.z);
    float delta=abs(c.x-ycg(now).x)/(0.1+hi.x);
    result.rgb=clamp(mix(now,old,post.lens.y*weight/(1.0+0.03*speed+2.0*delta)),0.0,65504.0);
}
#endif

#ifdef AK_METER
void main() {
    float sum=0.0,total=0.0;
    for(int i=0;i<192;++i) {
        vec2 uv=(vec2(i%16,i/16)+0.5)/vec2(16,12);
        float w=1.0-1.6*dot(uv-0.5,uv-0.5);
        vec3 c=source(ivec2(uv*vec2(textureSize(sourceMap,0))));
        sum+=w*log2(clamp(dot(c,luminanceWeights),0.0001,4096.0));
        total+=w;
    }
    float ev=clamp(log2(setting(14u))-sum/total,setting(2u),setting(3u));
    if(filmWord(16u)!=0u) {
        float old=texelFetch(historyMap,ivec2(0),0).r;
        ev=mix(old,ev,1.0-exp(-setting(4u)*setting(17u)));
    }
    result=vec4(clamp(ev,setting(2u),setting(3u)),0,0,1);
}
#endif

#ifdef AK_LENS
void main() {
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    float z=depth(pixel);
    float radius=clamp(post.lens.w*(1.0-post.lens.z/(z>0.0?z:post.size.w)),-setting(12u),setting(12u));
    vec2 velocity=vec2(0);
    if(setting(0u)>0.0) {
        vec3 old=reprojection(pixel,z);
        vec2 delta=old.xy-vec2(pixel);
        float speed=length(delta);
        if(old.z>0.0 && speed>1.0) velocity=delta*min(setting(0u),setting(12u)/speed)*smoothstep(1.0,2.0,speed);
    }
    float gain=1.0;
    if(setting(1u)>0.0) gain=exp2(texelFetch(meterMap,ivec2(0),0).r*setting(1u));
    vec3 rgb=source(pixel);
    float weight=1.0;
    if(abs(radius)+abs(velocity.x)+abs(velocity.y)>0.5) {
        int count=6+6*int(setting(11u));
        for(int j=0;j<count;++j) {
            float t=(float(j)+0.5)/float(count);
            float a=2.39996323*float(j), r=abs(radius)*sqrt(t);
            ivec2 p=bounded(ivec2(gl_FragCoord.xy+r*vec2(cos(a),sin(a))+velocity*(t-0.5)));
            float d=depth(p), k=1.0;
            if(z<=0.0 && d>0.0) continue;
            if(z>0.0 && (d<=0.0 || abs(z-d)>0.02*z+0.01)) {
                if(radius>=0.0 && d>0.0 && d<z) continue;
                k=clamp(abs(radius)-r,0.0,1.0)*clamp(abs(radius)*0.5,0.0,1.0);
            }
            rgb+=source(p)*k;
            weight+=k;
        }
    }
    result=vec4(clamp(rgb*(gain/weight),0.0,65504.0),1.0);
}
#endif
