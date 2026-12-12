#version 450
#extension GL_GOOGLE_include_directive : require
#include "ak_post.glsl"
layout(set=0,binding=0) uniform sampler2D sourceMap;
layout(location=0) out vec4 glow;

vec3 tap(vec2 p) {
    vec3 c=textureLod(sourceMap,p,0.0).rgb;
    if(post.size.z==0.0) {
        float peak=max(c.x,max(c.y,c.z));
        float k=max(1e-5,post.film.w*post.grade.x);
        float delta=peak-post.film.w;
        float knee=clamp(delta+k,0.0,2.0*k);
        c*=max(delta,knee*knee/(4.0*k))/max(peak,1e-5);
    }
    return c;
}
void main() {
    vec2 p=gl_FragCoord.xy*post.size.xy;
    vec2 t=1.0/vec2(textureSize(sourceMap,0));
    vec3 c=tap(p)*4.0;
    c+=2.0*(tap(p+t*vec2(1,0))+tap(p-t*vec2(1,0))+tap(p+t*vec2(0,1))+tap(p-t*vec2(0,1)));
    c+=tap(p+t)+tap(p-t)+tap(p+t*vec2(-1,1))+tap(p+t*vec2(1,-1));
    glow=vec4(c*(1.0/16.0),1.0);
}
