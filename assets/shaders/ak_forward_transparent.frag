#version 450
#ifdef AK_RAY
#extension GL_EXT_ray_query : require
#endif
#extension GL_GOOGLE_include_directive : require
#define AK_LIGHT_SET 1
#define AK_SURFACE_TEXTURE
#define AK_PBR_MAPS
#include "ak_pbr.glsl"
#include "ak_surface.glsl"
#include "ak_shader_graph.glsl"
#include "ak_atmosphere.glsl"
#include "ak_probes.glsl"

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 2) in vec3 viewPosition;
layout(location = 0) out vec4 hdr;

void main() {
    if (surface.factors.w >= 4.0) {
        float a=texcoord.y*max(0.0,1.0-texcoord.x*texcoord.x);
        hdr=vec4(viewNormal*a,surface.emission.w==3.0 ? 0.0 : a);
        return;
    }
    if (surface.factors.w >= 2.0) {
        float packedAlpha = floor(texcoord.y * 0.5);
        vec2 uv = vec2(texcoord.x,texcoord.y - 2.0 * packedAlpha);
        if (uv.x>3.5 && surface.factors.w<3.0) {
            float kind=floor(uv.x*.5);
            vec2 d=vec2(uv.x-2.0*kind,uv.y)*2.0-1.0;
            float a=packedAlpha/255.0;
            vec3 rgb=viewNormal;
            if (kind==3.0) {
                float r=dot(d,d);
                float cloud=sin(d.x*8.0+sin(d.y*9.0))*sin(d.y*6.0+d.x);
                a*=pow(max(0.0,1.0-r),2.0)*(.83+.17*cloud);
            } else if (kind==4.0) {
                a*=max(0.0,1.0-dot(d,d));
            } else {
                float edge=max(max(abs(d.x+.14*d.y),abs(d.y-.11*d.x)),abs(d.x*.61+d.y*.82)+.12);
                a*=1.0-smoothstep(.78,.96,edge);
                rgb*=.65+.35*step(-.12,d.x-.6*d.y)+.21*step(.42,-d.y);
            }
            hdr=vec4(rgb*a,a);
            return;
        }
        bool flame=uv.x>1.5;
        if (flame) uv.x-=2.0;
        float opacity = packedAlpha / 255.0;
        vec4 sampleColor = vec4(1.0);
        if (surface.factors.w >= 3.0) {
            sampleColor = akSampleDiffuse(uv);
        } else {
            vec2 d = uv * 2.0 - 1.0;
            if (flame) {
                float h=d.y;
                float bend=h*(1.0-h*h)*(.46-abs(h)*.82);
                d.x=(d.x+bend)*(1.85-.65*h);
            }
            float falloff = max(0.0,1.0 - dot(d,d));
            opacity *= falloff * falloff;
        }
        hdr = vec4(viewNormal * sampleColor.rgb,sampleColor.a) * opacity;
        if (surface.emission.w==1.0) hdr.a=0.0;
        return;
    }
    vec4 texel = akSampleDiffuse(texcoord);
    AkSurfaceSample s = akReadSurface(viewPosition, viewNormal, texcoord);
    float dissolve = surface.factors.z;
    if (surface.factors.w != 0.0) {
        vec3 direction = akUnit(-viewPosition, vec3(0.0, 0.0, -1.0));
        vec3 normal = akUnit(s.n, direction);
        float facing = clamp(abs(dot(normal, direction)), 0.0, 1.0);
        dissolve = 1.0 - (1.0 - dissolve) * facing;
    }
    float alpha = texel.a * dissolve;
    vec3 base = akBaseColor(texel);
    akGraph(texcoord,viewPosition,viewNormal,s,base,alpha);
    if (alpha <= 0.0) discard;
    vec3 radiance = akRadiance(viewPosition, s.n, base, s.roughness, s.metallic, s.ao, s.emission);
    vec3 probeEnvironment;
    radiance=akProbeLighting(probeEnvironment,radiance,viewPosition,s.n,base,s.roughness,s.metallic,s.ao,vec4(0));
#ifdef AK_RAY
    float confidence;
    radiance=akRayBlend(probeEnvironment,radiance,viewPosition,s.n,base,s.roughness,s.metallic,s.ao,confidence);
#endif
    if (akWord(6290u)!=0u) {
        AkAtmosphere f=akWeather();
        vec3 dir=normalize(viewPosition);
        vec3 ray=akWorldRay(f.rotation,dir);
        float dist=length(viewPosition);
        float water=akWaterDistance(f,ray,dist);
        if (water<dist) alpha*=exp(-(dist-water)*f.absorption);
        radiance=akVolume(f,dir,ray,dist,radiance);
    }
    hdr = vec4(radiance * alpha, alpha);
}
