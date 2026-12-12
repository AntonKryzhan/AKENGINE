#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_LIGHT_SET 0
#include "ak_pbr.glsl"
#include "ak_noise.glsl"
#include "ak_atmosphere.glsl"

layout(set = 0, binding = 0) uniform sampler2D baseMetalMap;
layout(set = 0, binding = 1) uniform sampler2D normalMap;
layout(set = 0, binding = 2) uniform sampler2D emissiveMap;
layout(set = 0, binding = 3) uniform sampler2D depthMap;

layout(location = 0) out vec4 radiance;

layout(push_constant) uniform Camera {
    vec4 projection;
    vec4 dimensions;
    vec4 background;
} camera;

#include "ak_akari_view.glsl"
#ifdef AK_AKARI
#include "ak_akari.glsl"
#endif

vec3 akOpaque(ivec2 pixel,vec3 position) {
    vec4 albedo=texelFetch(baseMetalMap,pixel,0);
    vec4 material=texelFetch(normalMap,pixel,0);
    vec3 glow=texelFetch(emissiveMap,pixel,0).rgb;
    vec3 n=decodeNormal(material.xy);
    vec3 light=akRadiance(position,n,albedo.rgb,material.z,albedo.a,material.w,glow);
#ifdef AK_AKARI
    light=akariResolve(pixel,position,n,albedo,material.w,light);
#endif
    return light;
}

vec4 akReflectScene(AkAtmosphere f,vec3 start,vec3 ray,vec3 wave) {
    vec3 reflected=reflect(ray,normalize(vec3(-wave.x,1.0,-wave.z)));
    if (ray.y>=0.0 || reflected.y<=0.01) return vec4(0.0);
    vec3 dir=akWorldRay(vec4(-f.rotation.xyz,f.rotation.w),reflected);
    ivec2 extent=textureSize(depthMap,0);
    float stepSize=max(0.08,start.z*0.004);
    float lo=0.0;
    for (int i=0;i<24;i++) {
        float hi=lo+stepSize;
        vec3 samplePoint=start+dir*hi;
        if (samplePoint.z<=camera.dimensions.w || samplePoint.z>=camera.dimensions.z) break;
        vec2 uv=0.5+vec2(0.5,-0.5)*samplePoint.xy*camera.projection.xy/samplePoint.z;
        if (any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1)))) break;
        ivec2 q=ivec2(uv*vec2(extent));
        float delta=samplePoint.z-akViewZ(q);
        if (delta>=0.0) {
            if (delta>stepSize+0.12) break;
            for (int j=0;j<4;j++) {
                float mid=0.5*(lo+hi);
                vec3 p=start+dir*mid;
                vec2 mapped=0.5+vec2(0.5,-0.5)*p.xy*camera.projection.xy/p.z;
                ivec2 tap=clamp(ivec2(mapped*vec2(extent)),ivec2(0),extent-1);
                if (p.z>=akViewZ(tap)) { hi=mid; q=tap; }
                else lo=mid;
            }
            vec3 hit=akViewDir(vec2(q)+0.5)*akViewZ(q);
            float error=start.z+dir.z*hi-hit.z;
            if (error>0.14+hi*0.025 || texelFetch(emissiveMap,q,0).a==0.0) break;
            float altitude=akWorldRay(f.rotation,hit).y+f.eye.y-f.level;
            vec2 edge=min(uv,1.0-uv);
            float trust=smoothstep(0.0,0.07,min(edge.x,edge.y))*smoothstep(0.0,0.3,altitude);
            trust*=smoothstep(0.01,0.11,reflected.y)*exp(-hi*(0.012+f.fog));
            return vec4(akOpaque(q,hit),trust);
        }
        lo=hi;
        stepSize*=1.24;
    }
    return vec4(0.0);
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 emission = texelFetch(emissiveMap, pixel, 0);
    vec3 direction = akViewDir(gl_FragCoord.xy);
    float z = emission.a == 0.0 ? camera.dimensions.z : akViewZ(pixel);
#ifdef AK_AKARI
    int mode=int(option(7));
    if (mode==11 || mode==12 || mode==17) {
        ivec2 coord=ivec2(uvOf(pixel)*vec2(64,54));
        AkariProbe probe=atlas[bank()*3456+coord.x+64*coord.y];
        vec3 color=probe.light.rgb*exp2(option(19));
        if (mode==12) color=vec3(probe.axis.z);
        radiance=vec4(color*(mode==17?probe.axis.w:probe.light.w),1.0);
        return;
    }
    if (option(7)>1.0) {
        radiance=vec4(emission.a==0.0?vec3(0):akOpaque(pixel,direction*z),1.0);
        return;
    }
#endif
    if (akWord(6290u)==0u) {
        radiance=vec4(emission.a==0.0 ? camera.background.rgb : akOpaque(pixel,direction*z),1.0);
        return;
    }
    AkAtmosphere f=akWeather();
    vec3 viewDir=normalize(direction);
    vec3 ray=akWorldRay(f.rotation,viewDir);
    float dist=length(direction)*z;
    float water=akWaterDistance(f,ray,dist);
    vec3 light;
    if (water<dist) {
        vec3 wave=akWaves(f,f.eye.xz+water*ray.xz);
        vec2 shift=wave.xz*min(1.0,(dist-water)*0.45)*16.0;
        ivec2 q=clamp(ivec2(gl_FragCoord.xy+shift),ivec2(0),textureSize(depthMap,0)-1);
        vec3 point=akViewDir(vec2(q)+0.5)*akViewZ(q);
        if (length(point)<water) { q=pixel; point=direction*z; }
        vec3 bottom=vec3(0.0);
        if (texelFetch(emissiveMap,q,0).a!=0.0) bottom=akOpaque(q,point);
        vec4 shore=akReflectScene(f,viewDir*water,ray,wave);
        light=akWater(f,ray,wave,dist-water,bottom,shore);
        dist=water;
    } else if (emission.a==0.0) {
        light=akSky(f,ray,true);
        dist=min(dist,600.0);
    } else { light=akOpaque(pixel,direction*z); }
    radiance=vec4(akVolume(f,viewDir,ray,dist,light),1.0);
}
