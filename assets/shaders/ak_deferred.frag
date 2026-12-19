#version 450
#ifdef AK_RAY
#extension GL_EXT_ray_query : require
#endif
#extension GL_GOOGLE_include_directive : require
#ifdef AK_RTGI_AKARI
#define AK_AKARI
#define AK_RTGI
#endif
#define AK_LIGHT_SET 0
#define AK_CONTACT
#define AK_RECEIVER_PLANE
vec3 akReceiverPlane;
layout(set = 0, binding = 3) uniform sampler2D depthMap;
#include "ak_pbr.glsl"
#include "ak_noise.glsl"
#include "ak_atmosphere.glsl"
#include "ak_probes.glsl"

layout(set = 0, binding = 0) uniform sampler2D baseMetalMap;
layout(set = 0, binding = 1) uniform sampler2D normalMap;
layout(set = 0, binding = 2) uniform sampler2D emissiveMap;

layout(location = 0) out vec4 radiance;

layout(push_constant) uniform Camera {
    vec4 projection;
    vec4 dimensions;
    vec4 background;
} camera;

#include "ak_akari_view.glsl"
#ifdef AK_RTGI
#include "ak_rtgi.glsl"
#endif
#ifdef AK_AKARI
#include "ak_akari.glsl"
#endif

#ifdef AK_RAY
float akConfidence=0.0;
#endif
vec3 akOpaque(ivec2 pixel,vec3 position) {
    vec4 albedo=texelFetch(baseMetalMap,pixel,0);
    vec4 material=texelFetch(normalMap,pixel,0);
    vec3 glow=texelFetch(emissiveMap,pixel,0).rgb;
    vec3 n=decodeNormal(material.xy);
    vec3 light=akRadiance(position,n,albedo.rgb,material.z,albedo.a,material.w,glow);
    vec4 screenGI=vec4(0);
#ifdef AK_AKARI
    light=akariResolve(pixel,position,n,albedo,material.w,light,screenGI);
    if (option(7)>0.0) return light;
#endif
#ifdef AK_RTGI
    // Cross-fade just the diffuse indirect term. Keep the receiver's
    // contact loss, direct light, emission and specular probe response.
    vec4 gi=giUpsample(pixel,position,n);
    vec3 ambient=akWord(6290u)==0u ? vec3(.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
    vec3 rho=albedo.rgb*(1.0-albedo.a)*(1.0-mix(vec3(.04),albedo.rgb,albedo.a))*material.w;
    light+=gi.a*((gi.rgb-ambient)*rho-screenGI.rgb);
    screenGI.a=mix(screenGI.a,1.0,gi.a);
#endif
#ifdef AK_RAY
    vec3 probeEnvironment;
    light=akProbeLighting(probeEnvironment,light,position,n,albedo.rgb,material.z,albedo.a,material.w,screenGI);
    light=akRayBlend(probeEnvironment,light,position,n,albedo.rgb,material.z,albedo.a,material.w,akConfidence);
    return light;
#else
    return akApplyProbes(light,position,n,albedo.rgb,material.z,albedo.a,material.w,screenGI);
#endif
}

float akReflectScene(AkAtmosphere f,vec3 start,vec3 ray,vec3 wave,out ivec2 coord,out vec3 position) {
    coord=ivec2(0);
    position=vec3(0);
    vec3 reflected=reflect(ray,normalize(vec3(-wave.x,1.0,-wave.z)));
    if (ray.y>=0.0 || reflected.y<=0.01) return 0.0;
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
            coord=q;
            position=hit;
            return trust;
        }
        lo=hi;
        stepSize*=1.24;
    }
    return 0.0;
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 emission = texelFetch(emissiveMap, pixel, 0);
    vec3 direction = akViewDir(gl_FragCoord.xy);
    float z = emission.a == 0.0 ? camera.dimensions.z : akViewZ(pixel);
    // Take derivatives in uniform control flow, before water remaps the hit.
    vec3 geometric=cross(dFdx(direction*z),dFdy(direction*z));
    geometric*=inversesqrt(max(dot(geometric,geometric),1.e-25));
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
    bool debugView = option(7)>1.0;
#else
    bool debugView = false;
#endif
    bool atmosphere = !debugView && akWord(6290u)!=0u;
    bool surface = emission.a!=0.0;
    bool submerged = false;
    vec3 light = debugView ? vec3(0) : camera.background.rgb;
    vec3 point = direction*z;
    vec3 viewDir = normalize(direction);
    float dist = length(point);
    AkAtmosphere f;
    vec3 ray;
    vec4 wave;
    float water = dist;
    vec4 shore = vec4(0);
    ivec2 reflectedPixel = ivec2(0);
    vec3 reflectedPoint = vec3(0);
    if (atmosphere) {
        f=akWeather();
        ray=akWorldRay(f.rotation,viewDir);
        water=akWaterDistance(f,ray,dist);
        submerged=water<dist;
        if (submerged) {
            wave=akWaves(f,f.eye.xz+water*ray.xz,water);
            vec3 normal=normalize(vec3(-wave.x,1.0,-wave.z));
            vec3 start=viewDir*water;
            vec3 bent=refract(ray,ray.y>0.0 ? -normal : normal,ray.y>0.0 ? 1.333 : .75019);
            vec3 through=akWorldRay(vec4(-f.rotation.xyz,f.rotation.w),bent);
            vec3 probe=start+through*min(4.0,dist-water);
            vec2 uv=.5+.5*probe.xy*camera.projection.xy*vec2(1,-1)/max(probe.z,.001);
            if (probe.z>0.0 && all(greaterThan(uv,vec2(0))) && all(lessThan(uv,vec2(1)))) {
                ivec2 q=ivec2(uv*vec2(textureSize(depthMap,0)));
                vec3 receiver=akViewDir(vec2(q)+.5)*akViewZ(q);
                vec3 offset=akWorldRay(f.rotation,receiver-start);
                if (receiver.z>start.z && offset.y*ray.y>0.0 && texelFetch(emissiveMap,q,0).a!=0.0) {
                    pixel=q;
                    point=receiver;
                }
            }
            surface=texelFetch(emissiveMap,pixel,0).a!=0.0;
            light=ray.y>0.0 ? akSky(f,bent,true) : vec3(0);
            shore.a=akReflectScene(f,start,ray,wave.xyz,reflectedPixel,reflectedPoint);
        } else if (!surface) {
            light=akSky(f,ray,true);
            dist=min(dist,600.0);
        }
    }
    // One call site for the BRDF, virtual shadows and GI. Reflections
    // require a second evaluation only when a valid hit was found.
    for (int i=surface ? 0 : 1; i<(shore.a>0.0 ? 2 : 1); ++i) {
        akReceiverPlane=i==0 && !submerged ? geometric : vec3(0);
        vec3 color=akOpaque(i==0 ? pixel : reflectedPixel,i==0 ? point : reflectedPoint);
        if (i==0) light=color;
        else shore.rgb=color;
    }
    if (submerged) {
        vec3 hit=f.eye+water*ray;
        float thickness=surface ? length(point-viewDir*water) : 1000.0;
        if (ray.y>0.0) thickness=0.0;
        else if (surface) light*=akCaustic(f,f.eye+akWorldRay(f.rotation,point));
        light=akWater(f,ray,wave,hit,thickness,light,shore);
        dist=water;
    }
    if (atmosphere) {
        if (f.water && f.eye.y<f.level && (!submerged || ray.y>0.0)) {
            if (surface && !submerged) light*=akCaustic(f,f.eye+ray*dist);
            vec3 trans=exp(-vec3(1.65,.53,.27)*dist*f.absorption);
            light=mix(vec3(.006,.085,.133)*(.045+f.day),light,trans);
        } else light=akVolume(f,viewDir,ray,dist,light);
    }
#ifdef AK_RAY
    radiance=vec4(light,submerged || debugView ? 1.0 : akConfidence);
#else
    radiance=vec4(light,1.0);
#endif
}
