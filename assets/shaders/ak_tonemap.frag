#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_post.glsl"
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

void main() {
    vec2 uv=gl_FragCoord.xy*post.size.xy;
    vec3 hdr=texelFetch(hdrMap,ivec2(gl_FragCoord.xy),0).rgb;
    if(post.film.z>0.0) {
        vec3 glow=0.4*tent(glow0,uv)+0.3*tent(glow1,uv)+0.2*tent(glow2,uv)+0.1*tent(glow3,uv);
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
#ifdef AK_SWAPCHAIN_UNORM
    vec3 low=12.92*color;
    vec3 high=1.055*pow(color,vec3(1.0/2.4))-0.055;
    color=mix(high,low,lessThanEqual(color,vec3(0.0031308)));
#endif
    displayColor=vec4(color,1.0);
}
