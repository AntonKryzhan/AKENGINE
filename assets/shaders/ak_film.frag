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
#ifdef AK_FSR
layout(location=0) out vec2 velocity;
layout(location=1) out float deviceDepth;
layout(location=2) out float reactive;
#else
layout(location=0) out vec4 result;
#endif

ivec2 bounded(ivec2 p) { return clamp(p,ivec2(0),textureSize(sourceMap,0)-1); }
vec3 source(ivec2 p) { return texelFetch(sourceMap,bounded(p),0).rgb; }
ivec2 gbufferCoord(ivec2 p) {
    ivec2 dst=textureSize(depthMap,0);
    return clamp(ivec2((vec2(p)+.5)*vec2(dst)/vec2(textureSize(sourceMap,0))),ivec2(0),dst-1);
}
vec2 sampleShift() {
    uint off=filmWord(23u)+28u;
    return vec2(setting(off),setting(off+1u));
}
float depth(ivec2 p) {
    p=gbufferCoord(p);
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
    float key=texelFetch(emissiveMap,gbufferCoord(p),0).a;
    uint at;
    if(key<=-2.0) at=filmWord(23u)+20u;
    else
    {
        if(key<2.0 || uint(key-2.0)>=filmWord(19u)) return vec3(0);
        at=28u+8u*uint(key-2.0);
    }
    vec4 delta=filmVec(at+4u);
    if(delta.w==0.0) return vec3(0);
    vec4 q=filmVec(at);
#ifdef AK_LENS
    vec3 cur=eyeAt((vec2(p)+0.5)*post.size.xy,z);
#else
    vec3 cur=eyeAt(gl_FragCoord.xy*post.size.xy,z);
#endif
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
    vec4 hdr=texelFetch(sourceMap,pixel,0);
    vec3 base=hdr.rgb;
    bool inspect=filmWord(27u)==11u;
    if(hdr.a>=2.) {
        // The G-buffer here describes the lake bed. Show the actual
        // water hit confidence in red, water coverage in blue.
        result=vec4(inspect ? vec3(hdr.a-2.,0.,.22) : base,hdr.a);
        return;
    }
    result=vec4(inspect ? vec3(0) : base,1.0);
#ifdef AK_RAY_COMPOSITE
    // Opaque confidence is in HDR alpha. Premultiplied transparent layers
    // consume their share of the remaining screen-space contribution.
    float available=post.offset.y>0.0 ? 1.0-clamp(hdr.a,0.0,1.0) : 1.0;
    if (available==0.0) return;
#endif
    vec3 surface=texelFetch(normalMap,pixel,0).xyz;
    float z=depth(pixel);
    if(z<=0.0 || surface.z>=setting(10u)) return;
    vec3 normal=unpackN(surface.xy);
    vec3 point=eyeAt(gl_FragCoord.xy*post.size.xy-sampleShift(),z);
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
        vec2 uv=project(pt)+sampleShift();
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
            ivec2 tap=bounded(ivec2((project(q)+sampleShift())/post.size.xy));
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
        if (inspect) {
            // Red = accepted hit strength, green = thickness budget consumed.
            result=vec4(weight,clamp(gap/max(setting(9u),1.e-5),0.0,1.0),gloss*.25,1);
            return;
        }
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

#ifdef AK_FSR
// Device depth, previous minus current in render pixels, and a separate
// material mask. No projection jitter is included in the motion vectors.
void main() {
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    deviceDepth=texelFetch(depthMap,pixel,0).r;
    float key=texelFetch(emissiveMap,pixel,0).a;
    vec4 color=texelFetch(sourceMap,pixel,0);
    bool water=color.a>=2.;
    bool sky=key==0. && !water;
    bool foliage=key<=-2. && key> -8.;
    float y=dot(max(vec3(0),color.rgb),vec3(.2126,.7152,.0722));
    float contrast=clamp(fwidth(y)/(y+.12),0.,1.);
    // High contrast alone is not a disocclusion. Retain history for
    // rigid cutouts, while allowing wind and water to change colour.
    reactive=foliage ? mix(key==-3. ? .10 : .06,.21,contrast) : 0.;
    vec2 uv=gl_FragCoord.xy*post.size.xy-sampleShift();
    float z=sky ? 1. : depth(pixel);
    if(water) {
        reactive=.72;
        // Motion follows the stable water plane rather than the lake bed
        // or sky. Wave displacement is covered by the reactive mask.
        uint h=data[1];
        vec4 world=uintBitsToFloat(uvec4(data[h+6292u],data[h+6293u],data[h+6294u],data[h+6295u]));
        vec3 dir=eyeAt(uv,1.);
        float dy=(dir+2.*cross(world.xyz,cross(world.xyz,dir)+world.w*dir)).y;
        float plane=uintBitsToFloat(data[h+6314u])-uintBitsToFloat(data[h+6297u]);
        float planeZ=abs(dy)>.00001 ? plane/dy : -1.;
        if(planeZ>post.offset.x) {
            z=min(planeZ,z>0. ? z : post.size.w);
            deviceDepth=clamp(post.projection.z+post.projection.w/z,0.,1.);
        } else z=max(z,post.offset.x);
    }
    velocity=vec2(0);
    if(filmWord(16u)==0u) return;
    uint at=filmWord(23u)+20u;
    if(!water && key>=2. && key-2.<float(filmWord(19u))) {
        uint object=28u+8u*uint(key-2.);
        if(setting(object+7u)>0.) at=object;
        else reactive=max(reactive,.85);
    }
    vec4 q=filmVec(at);
    vec3 delta=sky ? vec3(0) : filmVec(at+4u).xyz;
    vec3 cur=eyeAt(uv,z);
    vec3 old=cur+2.*cross(q.xyz,cross(q.xyz,cur)+q.w*cur)+delta;
    if(old.z<=.0001 || any(isnan(old)) || any(isinf(old))) {
        reactive=1.;
        return;
    }
    vec2 prior=project(old);
    if(outside(prior)) reactive=1.;
    velocity=clamp((prior-uv)/post.size.xy,-1./post.size.xy,1./post.size.xy);
}
#endif

#ifdef AK_METER
// One fragment for the entire frame. Keep the metering history in the
// existing RGBA16F ping-pong target (EV, focus in m, f-number, CoC gain).
float focusTarget() {
    float distances[25];
    int weights[25];
    int n=0,total=0;
    for(int i=0;i<25;i++) {
        ivec2 q=ivec2(i%5,i/5)-2;
        vec2 uv=.5+vec2(q)*vec2(.16,.14);
        float z=depth(ivec2(uv*vec2(textureSize(sourceMap,0))));
        if(!(z>post.offset.x && z<post.size.w)) continue;
        int w=i==12 ? 4 : (all(lessThanEqual(abs(q),ivec2(1))) ? 2 : 1);
        int j=n;
        while(j>0) {
            if(distances[j-1]<=z) break;
            distances[j]=distances[j-1]; weights[j]=weights[j-1]; --j;
        }
        distances[j]=z; weights[j]=w; total+=w; ++n;
    }
    if(n<3) return clamp(post.size.w,.35,40.);
    int count=0;
    float center=distances[0];
    for(int i=0;i<n;i++) {
        count+=weights[i];
        if(count*100>=total*35) { center=distances[i]; break; }
    }
    float power=0.,mass=0.;
    for(int i=0;i<n;i++) {
        if(abs(distances[i]-center)>.22*center) continue;
        power+=float(weights[i])/distances[i]; mass+=float(weights[i]);
    }
    return clamp(mass/power,.35,65504.);
}

float meterEV() {
    if(setting(1u)<=0.) return 0.;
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
    return clamp(ev,setting(2u),setting(3u));
}
void main() {
    result=vec4(meterEV(),0,0,1);
    if(post.offset.z<.5) return;
    float focus=focusTarget();
    if(post.offset.z>1.5) {
        float old=texelFetch(historyMap,ivec2(0),0).g;
        if(old>=.35 && old<=65504.) {
            if(abs(old-focus)<.02*old) focus=old;
            else focus=1./mix(1./old,1./focus,1.-exp(-9.*setting(17u)));
        }
    }
    float stop=2.+30.*clamp((14./focus-1.)/13.,0.,1.)+2.*smoothstep(14.,40.,focus);
    float gain=85.*85.*float(textureSize(sourceMap,0).x)/(72.*stop*max(1.,1000.*focus-85.));
    result.gba=vec3(focus,stop,gain);
}
#endif

#if defined(AK_SEED) || defined(AK_BOKEH) || defined(AK_LENS) || defined(AK_SHINE) || defined(AK_GLARE)
float opt(uint i) { return setting(filmWord(23u)+i); }
const mat2 golden=mat2(-0.737368879,0.675490294,-0.675490294,-0.737368879);
#endif

#if defined(AK_SEED) || defined(AK_LENS)
float coc(float z) {
    if(post.offset.z>.5) {
        vec4 lens=texelFetch(meterMap,ivec2(0),0);
        return clamp(lens.a*(1.-lens.g/(z>0.?z:post.size.w)),-setting(12u),setting(12u));
    }
    float a=post.lens.w;
    if(opt(0u)==2.0) a*=0.25*85.0*85.0*float(textureSize(sourceMap,0).x)/(72.0*opt(1u)*max(1.0,1000.0*post.lens.z-85.0));
    return clamp(a*(1.0-post.lens.z/(z>0.0?z:post.size.w)),-setting(12u),setting(12u));
}
#endif

#ifdef AK_SEED
// Split before filtering. The near layer carries coverage even in a mixed 2x2 quad.
void main() {
    ivec2 base=ivec2(gl_FragCoord.xy)*2;
    vec3 sum=vec3(0);
    float coverage=0.0,front=0.0,back=0.0,farWeight=0.0;
    vec3 distant=vec3(0);
    bool first=post.size.z==8.0;
    for(int i=0;i<4;i++) {
        ivec2 p=bounded(base+ivec2(i&1,i>>1));
        float r=coc(depth(p));
        float a=smoothstep(0.25,1.5,-r);
        vec3 rgb=source(p);
        sum+=rgb*(first?a:1.0-a);
        if(!first) {
            float w=smoothstep(0.25,1.5,r);
            distant+=w*rgb;
            farWeight+=w;
        }
        coverage+=a;
        front=min(front,r);
        back=max(back,r);
    }
    if(!first && front>=-0.25 && farWeight>0.0) sum=distant*(4.0/farWeight);
    result=vec4(sum*0.25,first?coverage*0.25:(front< -0.25?front:back));
}
#endif

#ifdef AK_SUPPORT
// Conservative CoC reduction. A one-pixel highlight must reach even pixels whose own depth is sky.
void main() {
    ivec2 base=ivec2(gl_FragCoord.xy)*8, extent=textureSize(sourceMap,0);
    float radius=0.0;
    for(int y=0;y<8 && base.y+y<extent.y;y++)
        for(int x=0;x<8 && base.x+x<extent.x;x++)
            radius=max(radius,-texelFetch(sourceMap,base+ivec2(x,y),0).a);
    result=vec4(radius,0,0,1);
}
#endif

#ifdef AK_BOKEH
float support(ivec2 p,float reach,float stretch) {
    float limit=setting(12u);
    if(reach>=limit) return reach;
    float span=limit*stretch*0.5+3.0;
    ivec2 lo=max(ivec2(0),ivec2(floor((vec2(p)-span)/8.0)));
    ivec2 hi=min(textureSize(sourceMap,0)-1,ivec2((vec2(p)+span)/8.0));
    for(int y=lo.y;y<=hi.y;y++) for(int x=lo.x;x<=hi.x;x++) {
        float r=texelFetch(sourceMap,ivec2(x,y),0).r;
        if(r<=reach) continue;
        vec2 delta=max(abs(vec2(p-8*ivec2(x,y))-3.5)-3.5,vec2(0));
        float outside=length(delta)-0.5*r*stretch;
        reach=max(reach,r*(1.0-smoothstep(1.0,3.0,outside)));
    }
    return reach;
}
void main() {
    ivec2 p=ivec2(gl_FragCoord.xy), hi=textureSize(meterMap,0)-1;
    vec2 uv=gl_FragCoord.xy*post.size.xy;
    bool first=post.size.z==10.0;
    float center=texelFetch(meterMap,p,0).a;
    float reach=abs(center);
    if(first) {
        reach=support(p,max(-center,0.0),sqrt(opt(2u))*(1.0+0.45*opt(4u)));
        if(reach<=0.25) { result=vec4(0); return; }
    } else if(reach<=0.25) {
        result=vec4(0);
        return;
    }
    if(!first && center<0.0) reach*=1.24;
    vec2 axis=(uv-0.5)/post.size.xy;
    float edge=clamp(4.0*dot(axis,axis)/dot(vec2(hi+1),vec2(hi+1)),0.0,1.0);
    axis=length(axis)>0.001?normalize(axis):vec2(1,0);
    vec2 tangent=vec2(-axis.y,axis.x);
    float swirl=opt(4u)*edge,cat=opt(5u)*edge,sq=sqrt(opt(2u)),rim=opt(6u);
    int count=16+8*int(setting(11u));
    vec4 sum=vec4(0);
    float weight=0.0;
    // Interleave four fixed pupil rotations. The resolve integrates them with no frame jitter.
    vec2 dir=(p.x&1)==0?vec2(1,0):vec2(0,1);
    if((p.y&1)!=0) dir=-dir;
    for(int i=0;i<count;i++) {
        float t=(float(i)+0.5)/float(count);
        vec2 d=dir*sqrt(t);
        dir=golden*dir;
        float u=dot(d,axis),v=dot(d,tangent);
        d=axis*u*(1.0-0.65*swirl-0.28*cat)+tangent*v*(1.0+0.45*swirl);
        vec2 q=uv+d*vec2(1.0/sq,sq)*reach*post.size.xy*0.5;
        float w=(1.0+3.0*rim*t*t*t)*(1.0-smoothstep(0.86,1.15,t+cat*abs(u)*0.7)*cat);
        if(first) {
            // Apply identical weights to radiance and opacity, including at the far side of the silhouette.
            sum+=textureLod(historyMap,q,0.0)*w;
        } else {
            vec4 a,b;
            if(center>0.25) {
                // Reject focused blockers before interpolation. Bilinear color alone would already contain them.
                ivec2 at=clamp(ivec2(q*vec2(hi+1)),ivec2(0),hi);
                a=texelFetch(historyMap,at,0);
                b=texelFetch(meterMap,at,0);
                if(b.a>=0.0) w*=smoothstep(0.25,1.5,b.a);
            } else {
                a=textureLod(historyMap,q,0.0);
                b=textureLod(meterMap,q,0.0);
            }
            sum+=vec4(b.rgb,1.0-a.a)*w;
        }
        weight+=w;
    }
    result=sum/max(weight,0.00001);
}
#endif

#ifdef AK_LENS
layout(set=0,binding=3) uniform sampler2D nearMap;
layout(set=0,binding=4) uniform sampler2D farMap;
vec4 tent(sampler2D image,vec2 uv) {
    vec2 d=0.5/vec2(textureSize(image,0));
    return 0.25*(textureLod(image,uv+d,0.0)+textureLod(image,uv-d,0.0)+
                 textureLod(image,uv+vec2(d.x,-d.y),0.0)+textureLod(image,uv+vec2(-d.x,d.y),0.0));
}
vec3 resolveLens(vec2 xy,float z) {
    vec3 rgb=textureLod(sourceMap,xy*post.size.xy,0.0).rgb;
    if(post.lens.w<=0.0 && post.offset.z<.5) return rgb;
    vec2 uv=xy*0.5/vec2(textureSize(nearMap,0));
    vec4 front=tent(nearMap,uv);
    float radius=coc(z);
    float defocus=smoothstep(0.25,1.5,abs(radius));
    if(filmWord(27u)==15u) return vec3(front.a,0.0,max(radius,0.0)/max(1.0,setting(12u)));
    // A mixed half-res quad straddles the silhouette. Reconstruct the same
    // uncovered plate on both sides instead of switching at full-res depth.
    float edge=smoothstep(.001,.09,front.a)*(1.0-smoothstep(.92,1.0,front.a));
    // Attenuate only the far blur at focus. Multiplying the composite
    // weight here would punch sharp one-pixel holes in foreground coverage.
    if(radius>=0.0) defocus*=smoothstep(.25,.9,radius);
    float replace=max(defocus,edge);
    if(replace>0.0) {
        vec4 back=tent(farMap,uv);
        if(radius<-.25 && back.a<.04 && front.a<.995) {
            vec2 stepUV=vec2(max(1.0,-radius*.35))/vec2(textureSize(farMap,0));
            vec4 ring=textureLod(farMap,uv+vec2(stepUV.x,0),0.0)+textureLod(farMap,uv-vec2(stepUV.x,0),0.0)
                     +textureLod(farMap,uv+vec2(0,stepUV.y),0.0)+textureLod(farMap,uv-vec2(0,stepUV.y),0.0);
            back+=ring*(.25*(1.0-smoothstep(.0,.04,back.a)));
        }
        vec3 fill=front.a>.0001 ? front.rgb/front.a : rgb;
        float valid=smoothstep(0.0,.035,back.a);
        vec3 plate=mix(radius<-.25 ? fill : rgb,back.rgb/max(back.a,.0001),valid);
        rgb=mix(rgb,plate,replace);
    }
    return front.rgb+rgb*(1.0-clamp(front.a,0.0,1.0));
}
void main() {
    vec2 xy=gl_FragCoord.xy;
    float barrel=opt(3u);
    if(barrel>0.0) {
        vec2 size=vec2(textureSize(sourceMap,0));
        vec2 d=xy-0.5*size;
        xy=0.5*size+d*((1.0+barrel*4.0*dot(d,d)/dot(size,size))/(1.0+barrel));
    }
    ivec2 pixel=bounded(ivec2(xy));
    float z=depth(pixel);
    vec3 rgb=resolveLens(xy,z);
    if(setting(0u)>0.0) {
        vec3 old=reprojection(pixel,z);
        vec2 delta=old.xy-vec2(pixel);
        float speed=length(delta);
        if(old.z>0.0 && speed>1.0) {
            vec2 velocity=delta*min(setting(0u),setting(12u)/speed)*smoothstep(1.0,2.0,speed);
            int count=4+2*int(setting(11u));
            float weight=1.0;
            for(int j=0;j<count;++j) {
                vec2 q=xy+velocity*((float(j)+0.5)/float(count)-0.5);
                ivec2 at=bounded(ivec2(q));
                float d=depth(at);
                if(d>0.0 && d<0.98*z-0.01) continue;
                rgb+=resolveLens(q,d);
                weight+=1.0;
            }
            rgb/=weight;
        }
    }
    float gain=1.0;
    if(setting(1u)>0.0) gain=exp2(texelFetch(meterMap,ivec2(0),0).r*setting(1u));
    result=vec4(clamp(rgb*gain,0.0,65504.0),1.0);
}
#endif

#ifdef AK_SHINE
float bright(float l,float threshold) {
    float knee=0.25*threshold+0.001;
    float x=clamp(l-threshold+knee,0.0,2.0*knee);
    return max(l-threshold,x*x/(4.0*knee))/max(l,0.00001);
}
void main() {
    ivec2 base=ivec2(gl_FragCoord.xy)*4;
    vec4 sum=vec4(0);
    for(int y=0;y<4;y++) for(int x=0;x<4;x++) {
        vec3 c=source(base+ivec2(x,y));
        float l=dot(c,luminanceWeights);
        sum+=vec4(c*bright(l*post.film.x,opt(8u)),l*bright(l*post.film.x,opt(17u)));
    }
    result=sum/16.0;
}
#endif

#ifdef AK_GLARE
float dust(vec2 uv) {
    vec2 p=uv*vec2(textureSize(sourceMap,0))/5.0;
    vec2 cell=floor(p);
    vec3 n=fract(vec3(cell.xyx)*vec3(0.1031,0.1030,0.0973));
    n+=dot(n,n.yzx+33.33);
    vec3 hash=fract((n.xxy+n.yzz)*n.zyx);
    vec2 d=fract(p)-(0.25+0.5*hash.xy);
    return 1.0+opt(14u)*hash.z*max(0.0,1.0-dot(d,d)*25.0);
}
void main() {
    vec2 uv=gl_FragCoord.xy*post.size.xy;
    vec2 px=post.size.xy*0.25;
    vec3 sum=vec3(0.0);
    if(opt(7u)>0.0) {
        float fan=(uv.x-0.5)*0.4;
        float phase=(uv.x+(uv.y-0.5)*fan)*float(textureSize(sourceMap,0).x);
        float mask=0.5+0.3*sin(phase*1.74+1.6*sin(phase*0.21))+0.2*sin(phase*2.83);
        vec2 axis=vec2(-fan,1.0)*px*opt(9u);
        vec3 glare=vec3(0);
        float total=0.0;
        for(int i=-12;i<=12;i++) {
            float t=float(i)/12.0,w=exp(-3.5*t*t);
            glare+=textureLod(sourceMap,uv+axis*t,0.0).rgb*w;
            total+=w;
        }
        glare/=total;
        sum+=mix(glare,vec3(dot(glare,luminanceWeights)),0.24)*opt(7u)*mix(1.0,0.16+1.68*mask,opt(10u));
    }
    if(opt(11u)>0.0) {
        float theta=radians(opt(12u));
        vec2 stepUV=vec2(cos(theta),sin(theta))*px*(opt(9u)/12.0);
        vec3 streak=vec3(0);
        float total=0.0,w=1.0;
        for(int i=1;i<=16;i++) {
            vec2 d=stepUV*float(i);
            streak+=(textureLod(sourceMap,uv+d,0.0).rgb+textureLod(sourceMap,uv-d,0.0).rgb)*w;
            total+=2.0*w;
            w*=opt(13u);
        }
        sum+=streak*(opt(11u)/total);
    }
    if(opt(14u)>0.0) sum*=dust(uv);
    if(opt(15u)>0.0) {
        // Channel-dependent diffusion. Remove the local source, retaining only spill into darker areas.
        float center=textureLod(sourceMap,uv,0.0).a;
        vec3 width=mix(vec3(1),vec3(1.45,0.76,0.46),opt(18u));
        vec3 halo=vec3(0),total=vec3(0);
        vec2 dir=vec2(1,0);
        for(int i=0;i<24;i++) {
            float t=(float(i)+0.5)/24.0;
            vec3 w=exp(vec3(-3.5*t)/(width*width));
            halo+=w*textureLod(sourceMap,uv+dir*(sqrt(t)*opt(16u))*px,0.0).a;
            total+=w;
            dir=golden*dir;
        }
        vec3 tint=mix(vec3(1),vec3(1.0,0.23,0.06),opt(19u));
        sum+=max(halo/total-center,vec3(0))*tint*opt(15u);
    }
    result=vec4(min(sum,vec3(65504)),1);
}
#endif

#ifdef AK_COMPOSE
void main() {
    vec2 uv=gl_FragCoord.xy*0.25/vec2(textureSize(historyMap,0));
    vec3 glow=textureLod(historyMap,uv,0.0).rgb;
    bool inspect=filmWord(27u)==77u || filmWord(27u)==69u || filmWord(27u)==73u;
    vec3 base=inspect ? vec3(0) : source(ivec2(gl_FragCoord.xy));
    result=vec4(min(base+glow,vec3(65504)),1.0);
}
#endif
