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
#define AK_FOLIAGE
#define AK_RECEIVER_PLANE
#define AK_REFLECTION_SCREEN
vec3 akReceiverPlane;
layout(set = 0, binding = 0) uniform sampler2D baseMetalMap;
layout(set = 0, binding = 1) uniform sampler2D normalMap;
layout(set = 0, binding = 2) uniform sampler2D emissiveMap;
layout(set = 0, binding = 3) uniform sampler2D depthMap;
#include "ak_pbr.glsl"
#include "ak_noise.glsl"
#include "ak_atmosphere.glsl"
#include "ak_cumulus.glsl"
#include "ak_probes.glsl"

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

// Re-intersect a rigid front-facing plane to estimate a useful tMax.
// The screen never replaces a scene hit. The TLAS still decides visibility,
// alpha coverage and the complete material, including offscreen blockers.
float akRigidLimit(vec3 origin,vec3 d,ivec2 q,float lo,float hi,float facing) {
    float key=texelFetch(emissiveMap,q,0).a;
    if (key<1.) return 0.;
    vec3 n=decodeNormal(texelFetch(normalMap,q,0).xy);
    float cosine=-dot(d,n);
    if (cosine<facing) return 0.;
    vec3 anchor=akViewDir(vec2(q)+.5)*akViewZ(q);
    if (dot(anchor,n)>=-.1*anchor.z) return 0.;
    float t=dot(origin-anchor,n)/cosine;
    if (!(t>lo && t<hi)) return 0.;
    vec3 hit=origin+t*d;
    if (hit.z<=camera.dimensions.w || hit.z>=camera.dimensions.z) return 0.;
    vec2 uv=akSampleShift()+.5+vec2(.5,-.5)*hit.xy*camera.projection.xy/hit.z;
    if (any(lessThan(min(uv,1.-uv),vec2(.025)))) return 0.;
    ivec2 tap=ivec2(uv*vec2(textureSize(depthMap,0)));
    float pad=max(.02,.002*t);
    if (texelFetch(emissiveMap,tap,0).a!=key || abs(akViewZ(tap)-hit.z)>pad) return 0.;
    return t+pad;
}

float akGlossyLimit(vec3 p,vec3 n,vec3 d,float rough,float metal) {
    // Restrict the prepass to smooth forward rays with enough potential
    // distance savings. Film handles residual SSR for rougher materials.
    uint settings=akWord(6291u);
    if ((settings&8190u)==0u || rough>.15 || d.z<=.05 || akRayRange()<4.) return 0.;
    uint film=akWord(6324u);
    if (film==0u || rough>=akFloat(film+10u)) return 0.;
    float reach=min(.60*akRayRange(),float((settings>>13u)&32767u)/32.);
    float bias=akRayBias(p);
    vec3 origin=p+2.*bias*n;
    float start=max(.08,p.z*.006);
    if (reach<=start) return 0.;
    int steps=4+int((settings>>28u)&3u);
    ivec2 extent=textureSize(depthMap,0);
    float lo=bias;
    for (int i=1;i<=steps;i++) {
        float f=float(i)/float(steps);
        float hi=mix(start,reach,f*f*f);
        vec3 v=origin+hi*d;
        if (v.z<=camera.dimensions.w || v.z>=camera.dimensions.z) break;
        vec2 uv=akSampleShift()+.5+vec2(.5,-.5)*v.xy*camera.projection.xy/v.z;
        if (any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1)))) break;
        ivec2 tap=ivec2(uv*vec2(extent));
        if (v.z>=akViewZ(tap)) {
            if (all(equal(tap,ivec2(gl_FragCoord.xy)))) break;
            return akRigidLimit(origin,d,tap,lo,hi,mix(.22,.42,metal));
        }
        lo=hi;
    }
    return 0.;
}

// Bilateral filter on visibility only. Reject discontinuous receiver planes,
// motion keys and normals. Both taps must be inside a soft penumbra.
float akSunTap(vec4 dp,vec4 dn,vec3 n,float pixel,float visibility,float delta) {
    float other=visibility+delta;
    if (other<=0. || other>=1. || dp.w!=0.) return 0.;
    float w=1.-smoothstep(.08,.33,abs(delta));
    w*=1.-smoothstep(.04,.23,length(dn.xyz));
    w*=1.-smoothstep(.08,.42,abs(dot(n,dp.xyz))/pixel);
    return .38*w*(1.-smoothstep(1.5,3.5,length(dp.xyz)/pixel));
}

float akSunResolve(vec3 p,vec3 n,float kind,float visibility,bool valid) {
    // Fine differences pair each fragment with one horizontal and one
    // vertical neighbour. Keep helpers and uncovered lanes in the quad but
    // mark their signals invalid, along with water and vegetation.
    float raw=valid && kind>=-1. && !gl_HelperInvocation ? visibility : -1.;
    vec4 signal=vec4(n,raw),receiver=vec4(p,kind);
    vec4 nx=dFdxFine(signal),ny=dFdyFine(signal);
    vec4 px=dFdxFine(receiver),py=dFdyFine(receiver);
    vec2 parity=vec2(ivec2(gl_FragCoord.xy)&1);
    vec2 side=(1.-2.*parity)*vec2(dFdxFine(parity.x),dFdyFine(parity.y));
    if (raw<=0. || raw>=1.) return visibility;
    vec2 diff=side*vec2(nx.w,ny.w);
    float pixel=max(1.e-6,2.*p.z*camera.dimensions.y/camera.projection.y);
    vec2 w=vec2(akSunTap(px,nx,n,pixel,raw,diff.x),akSunTap(py,ny,n,pixel,raw,diff.y));
    return raw+dot(w,diff)/(1.+w.x+w.y);
}
#endif

vec3 akOpaque(ivec2 pixel,vec3 position,bool reflectMesh,bool shade,bool primary) {
    vec4 material=vec4(0),emissive=vec4(0);
    vec3 n=vec3(0);
    if (shade) {
        material=texelFetch(normalMap,pixel,0);
        emissive=texelFetch(emissiveMap,pixel,0);
        n=decodeNormal(material.xy);
    }
    float kind=emissive.w;
    if(kind == -3.) {
        // A tuft has an upward irradiance lobe on both sides. Stop the
        // two-sided surface BRDF from flipping that lobe on uphill views.
        vec3 v=normalize(-position);
        n=normalize(n+v*max(0.,.105-dot(n,v)));
        akReceiverPlane=n;
    }
    akLeafTransmission=(kind<=-4. && kind> -8.) ? -kind-4. : 0.;
    akTerrainShadow(akTerrainReceiver(emissive),position,n);
#ifdef AK_RAY
    if (lightHeader.w!=0u && akRayShadows()) {
        float sun=1.;
        if (shade && akSunWeight(position)>0.) {
            vec3 l=-akRead4((lightHeader.w-1u)*16u+4u).xyz;
            vec3 v=akUnit(-position,vec3(0,0,-1));
            vec3 receiver=akUnit(n,v);
            if (dot(receiver,v)<0.) receiver=-receiver;
            if (akLeafTransmission>0. && dot(receiver,l)<0.) receiver=-receiver;
            sun=akSunQuery(position+akTerrainOffset,receiver,l,kind);
        }
        if (primary && (rt[0]>>8u)!=0u)
            sun=akSunResolve(position,n,kind,sun,shade && reflectMesh);
        akFilteredSun=sun;
    }
#endif
    if (!shade) return vec3(0);
    vec4 albedo=texelFetch(baseMetalMap,pixel,0);
    vec3 light=akRadiance(position,n,albedo.rgb,material.z,albedo.a,material.w,emissive.rgb);
    if(akWord(6290u)==2u) {
        AkAtmosphere env=akWeather();
        vec3 ws=akWorldRay(env.rotation,position)+env.eye;
        vec3 wn=akWorldRay(env.rotation,n);
        float cover=akNoise(ws.xz*.018+vec2(.007*env.seconds,2.1),82u);
        float cloud=mix(.71,1.08,smoothstep(.12,.67,cover));
        if(kind == -3.) {
            float forward=pow(max(0.,dot(normalize(position),akWorldRay(vec4(-env.rotation.xyz,env.rotation.w),env.sun))),5.);
            float farGrass=smoothstep(24.,103.,length(position));
            light=(light*mix(.95,.755,farGrass)+albedo.rgb*vec3(.112,.119,.09))*(1.+forward*.52);
        }
        // Height fog is composited once after lighting. A second distance
        // veil here used to obscure distant terrain even with fog off.
        light*=cloud;
        float grazing=1.-smoothstep(.13,.41,env.sun.y);
        if(grazing>0. && env.fog>0.) {
            vec3 dir=akWorldRay(env.rotation,normalize(position));
            float forward=max(0.,dot(dir,env.sun));
            float depth=akOpticalDepth(env,dir,length(position));
            float scatter=(.016+.125*pow(forward,6.)+.26*pow(forward,40.))*(1.-exp(-depth));
            light+=grazing*vec3(1.37,.91,.49)*scatter;
        }
    }
    vec4 screenGI=vec4(0);
#ifdef AK_AKARI
    if(akWord(6323u)!=0u) {
        light=akariResolve(pixel,position,n,albedo,material.w,kind,light,screenGI);
        if (option(7)>0.0) return light;
    }
#endif
#ifdef AK_RTGI
    // Cross-fade just the diffuse indirect term. Keep the receiver's
    // contact loss, direct light, emission and specular probe response.
    vec4 gi=giUpsample(pixel,position,n,kind);
    vec3 ambient=akWord(6290u)==0u ? vec3(.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
    vec3 rho=albedo.rgb*(1.0-albedo.a)*(1.0-mix(vec3(.04),albedo.rgb,albedo.a))*material.w;
    light+=gi.a*((gi.rgb-ambient)*rho-screenGI.rgb);
    screenGI.a=mix(screenGI.a,1.0,gi.a);
#endif
#ifdef AK_RAY
    vec3 probeEnvironment;
    light=akProbeLighting(probeEnvironment,light,position,n,albedo.rgb,material.z,albedo.a,material.w,screenGI);
    // A water pixel spends its reflection ray on the interface, not the
    // submerged bed or the screen-space fallback receiver.
    if (reflectMesh) light=akRayBlend(probeEnvironment,light,position,n,albedo.rgb,material.z,albedo.a,material.w,akConfidence);
    return light;
#else
    return akApplyProbes(light,position,n,albedo.rgb,material.z,albedo.a,material.w,screenGI);
#endif
}

float akReflectScene(AkAtmosphere f,vec3 start,vec3 dir,float elevation,out ivec2 coord,out vec3 position) {
    coord=ivec2(0);
    position=vec3(0);
    uint settings=akWord(6291u);
    float strength=float((settings>>1u)&4095u)/4095.;
    if(strength<=0.) return 0.;
    float reach=float((settings>>13u)&32767u)/32.;
    int steps=16+int((settings>>28u)&3u)*6;
    ivec2 extent=textureSize(depthMap,0);
    float stepSize=max(0.08,start.z*0.004);
    float lo=0.0;
    // Geometric march fitted to the selected trace distance and quality.
    float growth=pow(max(1.,reach/stepSize),1./float(steps));
    for (int i=0;i<steps && lo<reach;i++) {
        float hi=min(reach,lo+stepSize);
        vec3 samplePoint=start+dir*hi;
        if (samplePoint.z<=camera.dimensions.w || samplePoint.z>=camera.dimensions.z) break;
        vec2 uv=akSampleShift()+0.5+vec2(0.5,-0.5)*samplePoint.xy*camera.projection.xy/samplePoint.z;
        if (any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1)))) break;
        ivec2 q=ivec2(uv*vec2(extent));
        float delta=samplePoint.z-akViewZ(q);
        if (delta>=0.0) {
            if (delta>stepSize+0.12) break;
            for (int j=0;j<4;j++) {
                float mid=0.5*(lo+hi);
                vec3 p=start+dir*mid;
                vec2 mapped=akSampleShift()+0.5+vec2(0.5,-0.5)*p.xy*camera.projection.xy/p.z;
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
            trust*=smoothstep(0.0,0.025,elevation)*exp(-hi*(0.0015+f.fog));
            coord=q;
            position=hit;
            return strength*trust*(1.-smoothstep(.80,1.,hi/reach));
        }
        lo=hi;
        stepSize*=growth;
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
    int mode=akWord(6323u)==0u ? 0 : int(option(7));
    if (mode==11 || mode==12 || mode==17) {
        ivec2 coord=ivec2(uvOf(pixel)*vec2(64,54));
        AkariProbe probe=atlas[bank()*3456+coord.x+64*coord.y];
        vec3 color=probe.light.rgb*exp2(option(19));
        if (mode==12) color=vec3(probe.axis.z);
        radiance=vec4(color*(mode==17?probe.axis.w:probe.light.w),1.0);
        return;
    }
    bool debugView = mode>1;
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
#ifdef AK_RAY
    vec4 rayShore = vec4(0);
#endif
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
            vec2 uv=akSampleShift()+.5+.5*probe.xy*camera.projection.xy*vec2(1,-1)/max(probe.z,.001);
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
            // Match the grazing-wave footprint used by akWater. The TLAS
            // contains scene geometry, but the water plane itself is analytic.
            float footprint=smoothstep(.71,.985,1.-abs(ray.y));
            vec2 slope=wave.xz*(1.-.54*footprint);
            vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
            if (ray.y>0.) n=-n;
            vec3 bounce=reflect(ray,n);
            vec4 inverseRotation=vec4(-f.rotation.xyz,f.rotation.w);
            vec3 dir=akWorldRay(inverseRotation,bounce);
            bool traceScreen=(akWord(6291u)&8190u)!=0u && ray.y<0. &&
                bounce.y>(akWord(6290u)==2u ? .002 : .01);
#ifdef AK_RAY
            if (!gl_HelperInvocation && akRayReflections() && dot(n,ray)<0. && ray.y*bounce.y<0.) {
                vec3 viewNormal=akWorldRay(inverseRotation,n);
                float limit=0.;
                if (traceScreen && bounce.y>=.012 && dir.z>.05 && akRayRange()>=4.) {
                    // Reuse the existing water march. On rejection or a TLAS
                    // miss the original SSR fallback is already available.
                    shore.a=akReflectScene(f,start,dir,bounce.y,reflectedPixel,reflectedPoint);
                    traceScreen=false;
                    if (shore.a>0.) {
                        float bias=akRayBias(start);
                        float reach=min(.60*akRayRange(),float((akWord(6291u)>>13u)&32767u)/32.);
                        limit=akRigidLimit(start+2.*bias*viewNormal,dir,reflectedPixel,bias,reach,.28);
                    }
                }
                vec4 hit=akTraceReflection(start,viewNormal,dir,limit);
                if (hit.a>0.) {
                    rayShore.rgb=hit.rgb;
                    rayShore.a=akReflectionWeight(hit.a)*smoothstep(0.,.012,abs(bounce.y));
                    if (ray.y>0.) rayShore.rgb*=exp(-vec3(1.65,.53,.27)*hit.a*f.absorption);
                    else if (f.fog>0.) {
                        // The camera froxels are not valid on the reflected segment.
                        // Integrate height fog from the water rather than the eye.
                        AkAtmosphere segment=f;
                        segment.eye.y=f.eye.y+water*ray.y;
                        float tr=exp(-akOpticalDepth(segment,bounce,hit.a));
                        vec3 ambient=vec3(.46,.63,.86)*(.027+.83*f.day);
                        vec3 sun=f.tint*(akMie(clamp(dot(f.sun,bounce),-1.,1.),.63)*f.intensity*.62);
                        rayShore.rgb=mix(ambient+sun,rayShore.rgb,tr);
                    }
                    if (rayShore.a>=1.) {
                        traceScreen=false;
                        shore.a=0.;
                    }
                }
            }
#endif
            if (traceScreen)
                shore.a=akReflectScene(f,start,dir,bounce.y,reflectedPixel,reflectedPoint);
        } else if (!surface) {
            light=akWord(6290u)==2u ? meadowSky(f,ray) : akSky(f,ray,true);
            dist=min(dist,600.0);
        }
    }
    // One call site for the BRDF, virtual shadows and GI. Reflections
    // require a second evaluation only when a valid hit was found.
    // Enter the first iteration uniformly for the visibility derivatives.
    for (int i=0; i<(shore.a>0.0 ? 2 : 1); ++i) {
        bool shade=i!=0 || surface;
#ifndef AK_RAY
        if (!shade) continue;
#endif
        akReceiverPlane=i==0 && !submerged ? geometric : vec3(0);
        vec3 color=akOpaque(i==0 ? pixel : reflectedPixel,i==0 ? point : reflectedPoint,!submerged,shade,i==0);
        if (!shade) continue;
        if (i==0) light=color;
        else shore.rgb=color;
    }
    if (submerged) {
        vec3 hit=f.eye+water*ray;
        float thickness=surface ? length(point-viewDir*water) : 1000.0;
        if (ray.y>0.0) thickness=0.0;
        else if (surface) light*=akCaustic(f,f.eye+akWorldRay(f.rotation,point));
#ifdef AK_RAY
        // SSR can fill only the untraced fraction. The remaining weight is
        // the sky fallback, with a single interface Fresnel applied in akWater.
        if (rayShore.a>0.) {
            float remaining=shore.a*(1.-rayShore.a);
            shore.a=rayShore.a+remaining;
            shore.rgb=(rayShore.rgb*rayShore.a+shore.rgb*remaining)/shore.a;
        }
#endif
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
    // Reserve alpha above one for resolved water. The SSR pass consumes
    // confidence once. FSR also uses this tag for the reactive mask.
    if(submerged && ((akWord(6291u)&8190u)!=0u || akWord(6324u)!=0u)) {
        radiance=vec4(light,2.+shore.a);
        return;
    }
#ifdef AK_RAY
    radiance=vec4(light,submerged || debugView ? 1.0 : akConfidence);
#else
    radiance=vec4(light,1.0);
#endif
}
