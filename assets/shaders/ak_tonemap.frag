#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_post.glsl"
#ifdef AK_FILM
#include "ak_film.glsl"
#endif
layout(set=0,binding=0) uniform sampler2D hdrMap;
layout(set=0,binding=1) uniform sampler2D glow0;
layout(set=0,binding=2) uniform sampler2D glow1;
layout(set=0,binding=3) uniform sampler2D glow2;
layout(set=0,binding=4) uniform sampler2D glow3;
layout(location=0) out vec4 displayColor;

vec3 tent(sampler2D sourceMap,vec2 uv) {
    vec2 t=0.75/vec2(textureSize(sourceMap,0));
    return (textureLod(sourceMap,uv-t,0.0).rgb+textureLod(sourceMap,uv+t,0.0).rgb+
        textureLod(sourceMap,uv+vec2(-t.x,t.y),0.0).rgb+textureLod(sourceMap,uv+vec2(t.x,-t.y),0.0).rgb)*0.25;
}

#ifdef AK_FILM
layout(set=1,binding=2) uniform sampler2D coverageMap;
bool plant(float key) { return key<=-2. && key> -8.; }
bool vegetationArea(vec2 uv) {
    ivec2 size=textureSize(coverageMap,0);
    ivec2 p=min(ivec2(uv*vec2(size)),size-1);
    float k=texelFetch(coverageMap,p,0).a;
    if(plant(k)) return true;
    // Include pinholes in the silhouette. A single adjacent leaf must
    // never smear unrelated background pixels or a hard object outline.
    if(k!=0. && k!=-8.) return false;
    vec4 keys=textureGather(coverageMap,uv,3);
    return dot(step(vec4(-7.999),keys)*step(keys,vec4(-2.)),vec4(1.))>=2.;
}

// Opposite samples must agree on the sign of a spike. An ordinary
// silhouette or gradient keeps its contrast. Compress the HDR range
// for this estimate so a sun pixel cannot create a halo in the canopy.
vec3 limitPlantPeak(vec3 c,vec3 a,vec3 b,vec3 d,vec3 e,out float amount) {
    const vec3 y=vec3(.2126,.7152,.0722);
    float v=dot(c,y);
    vec4 h=vec4(dot(a,y),dot(b,y),dot(d,y),dot(e,y));
    vec4 contrast=(h-v)/(h+v+.055);
    vec2 pair=contrast.xz*contrast.yw;
    vec2 w=smoothstep(vec2(.012),vec2(.17),pair);
    amount=max(w.x,w.y);
    vec4 u=vec4(w.x,w.x,w.y,w.y)/(.28+h);
    vec3 average=(a*u.x+b*u.y+d*u.z+e*u.w)/max(.0001,dot(u,vec4(1)));
    float across=min(w.x,w.y);
    float gain=post.rotation.x*(.34*amount+.27*across);
    return c+gain*clamp(average-c,-.78*c,vec3(.15+.92*v));
}
#endif

void main() {
    vec2 uv=gl_FragCoord.xy*post.size.xy;
#ifdef AK_FILM
    vec3 hdr=textureLod(hdrMap,uv,0.0).rgb;
    bool cutout=post.rotation.x>0. && vegetationArea(uv);
    if(setting(13u)>0.0 || cutout) {
        vec2 stepUV=1.0/vec2(textureSize(hdrMap,0));
        vec3 a=textureLod(hdrMap,uv+vec2(stepUV.x,0),0.0).rgb;
        vec3 b=textureLod(hdrMap,uv-vec2(stepUV.x,0),0.0).rgb;
        vec3 d=textureLod(hdrMap,uv+vec2(0,stepUV.y),0.0).rgb;
        vec3 e=textureLod(hdrMap,uv-vec2(0,stepUV.y),0.0).rgb;
        float peak=0.;
        if(cutout) hdr=limitPlantPeak(hdr,a,b,d,e,peak);
        vec3 avg=(a+b+d+e)*.25;
        vec3 bound=0.25*hdr+0.005;
        hdr=max(vec3(0),hdr+clamp(hdr-avg,-bound,bound)*setting(13u)*(1.-peak));
    }
#else
    vec3 hdr=texelFetch(hdrMap,ivec2(gl_FragCoord.xy),0).rgb;
#endif
    if(post.film.z>0.0) {
        vec3 glow=0.4*tent(glow0,uv)+0.3*tent(glow1,uv)+0.2*tent(glow2,uv)+0.1*tent(glow3,uv);
        if(post.offset.w>0.0) hdr=vec3(0);
        hdr+=post.film.z*glow;
    }
    float radius=2.0*dot(uv-0.5,uv-0.5);
    hdr=max(vec3(0),hdr*(post.film.x*(1.0-post.grade.w*radius*radius)));
    vec3 color;
    if(post.film.y==1.0) color=hdr*(2.51*hdr+0.03)/(hdr*(2.43*hdr+0.59)+0.14);
    else if(post.film.y==2.0) color=1.0-exp(-hdr);
    else color=hdr/(1.0+dot(hdr,luminanceWeights));
    color=clamp(color,0.0,1.0);
    color=mix(vec3(dot(color,luminanceWeights)),color,post.grade.y);
    color=clamp((color-0.18)*post.grade.z+0.18,0.0,1.0);
#ifdef AK_FILM
    color=filmGrade(color);
#endif
#ifdef AK_SWAPCHAIN_UNORM
    vec3 low=12.92*color;
    vec3 high=1.055*pow(color,vec3(1.0/2.4))-0.055;
    color=mix(high,low,lessThanEqual(color,vec3(0.0031308)));
#endif
    displayColor=vec4(color,1.0);
}
