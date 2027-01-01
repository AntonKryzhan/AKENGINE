struct AkLight {
    vec4 positionRange;
    vec4 directionKind;
    vec4 colorStrength;
    vec4 cones;
};

layout(std430, set = AK_LIGHT_SET, binding = 4)
#ifndef AK_FROXEL
readonly
#endif
buffer SceneLights {
    uvec4 lightHeader;
    uint sceneWords[];
};
layout(set = AK_LIGHT_SET, binding = 5) uniform sampler2D shadowAtlas;

uint akWord(uint p) { return sceneWords[lightHeader.y-4u+p]; }
float akFloat(uint p) { return uintBitsToFloat(akWord(p)); }
vec4 akRead4(uint p) {
    return uintBitsToFloat(uvec4(sceneWords[p],sceneWords[p+1],sceneWords[p+2],sceneWords[p+3]));
}

#include "ak_sun.glsl"
#include "ak_local.glsl"

vec3 akUnit(vec3 value, vec3 fallback) {
    float magnitude = dot(value, value);
    return magnitude > 1.0e-12 && !isinf(magnitude) ? value * inversesqrt(magnitude) : fallback;
}

vec3 akLightBRDF(vec3 n, vec3 v, vec3 l, vec3 base, vec3 f0, float metallic, float alpha2) {
    float nl = max(dot(n, l), 0.0);
    float nv = max(dot(n, v), 1.0e-4);
    if (nl == 0.0) return vec3(0.0);
    vec3 h = akUnit(v + l, n);
    float nh = max(dot(n, h), 0.0);
    float vh = clamp(dot(v, h), 0.0, 1.0);
    const float invPi = 0.3183098861837907;
    float term = nh * nh * (alpha2 - 1.0) + 1.0;
    float d = alpha2 * invPi / max(term * term, 1.0e-12);
    float gV = nl * sqrt(nv * nv * (1.0 - alpha2) + alpha2);
    float gL = nv * sqrt(nl * nl * (1.0 - alpha2) + alpha2);
    vec3 f = f0 + (1.0 - f0) * pow(1.0 - vh, 5.0);
    vec3 diffuse = (1.0 - f) * (1.0 - metallic) * base * invPi;
    vec3 specular = (0.5 * d / max(gV + gL, 1.0e-6)) * f;
    return (diffuse + specular) * nl;
}

#ifdef AK_RAY
#include "ak_ray.glsl"
#endif

#ifdef AK_FOLIAGE
float akLeafTransmission=0.;
#ifdef AK_RAY
float akFilteredSun=1.;
#endif
vec3 akLeafScatter(vec3 n,vec3 v,vec3 l,vec3 albedo,float ao) {
    float back=clamp(-dot(n,l),0.,1.);
    float forward=pow(max(dot(l,-v),0.),5.);
    // The key visibility is applied by the caller for both light paths.
    float wrap=clamp(.23-.24*dot(n,l),0.,.46);
    float lobe=.17*wrap+back*(.18+.14*forward);
    return albedo*vec3(1.03,1.,.78)*(lobe*akLeafTransmission*mix(.46,1.,ao));
}
#endif

vec3 akRadiance(vec3 position, vec3 normal, vec3 albedo, float roughness, float metallic, float ao, vec3 emission) {
    vec3 v = akUnit(-position, vec3(0.0, 0.0, -1.0));
    vec3 n = akUnit(normal, v);
    if (dot(n, v) < 0.0) n = -n;
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    vec3 ambient = akWord(6290u)==0u ? vec3(0.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
    vec3 result = emission + (1.0 - f0) * (1.0 - metallic) * albedo * (ambient * ao);
    float r = clamp(roughness, 0.045, 1.0);
    float alpha = r * r;
    float sun = 1.0;
#ifndef AK_OPAQUE_GEOMETRY
    float shadowWeight=akSunWeight(position);
    if (lightHeader.w!=0u && shadowWeight>0.) {
        uint at = (lightHeader.w-1u)*16u;
        vec3 receiver=n;
#ifdef AK_FOLIAGE
        if(akLeafTransmission>0. && dot(n,akRead4(at+4u).xyz)>0.) receiver=-n;
#endif
#ifdef AK_RAY
#ifdef AK_FOLIAGE
        if (akRayShadows()) {
            sun=akFilteredSun;
#else
        if (akRayShadows()) {
            sun=akSunQuery(position,receiver,-akRead4(at+4u).xyz,0.);
#endif
            // A distant ridge can lie beyond the hardware query length.
            // Min preserves contact shadows without multiplying occlusion.
            if (sun>.001 && akWord(6327u)!=0u)
                sun=min(sun,akSunVisibility(position,receiver,-akRead4(at+4u).xyz));
        } else
#endif
        sun = akSunVisibility(position,receiver,-akRead4(at+4u).xyz);
        if (shadowWeight<1.) sun=mix(1.,sun,shadowWeight);
    }
#endif
#ifdef AK_CONTACT
    // A shadowed sun is evaluated after depth is complete for contact
    // tracing. All other contributions are already in the HDR attachment.
    if (akWord(6336u)!=0u) {
        if (lightHeader.w==0u) return emission;
        AkLight key=akGetLight(lightHeader.w-1u);
        vec3 received=key.colorStrength.rgb*(key.colorStrength.w*sun);
        vec3 direct=akLightBRDF(n,v,-key.directionKind.xyz,albedo,f0,metallic,alpha*alpha);
#ifdef AK_FOLIAGE
        if(akLeafTransmission>0.) direct+=akLeafScatter(n,v,-key.directionKind.xyz,albedo,ao);
#endif
        return clamp(emission+received*direct,0.0,65504.0);
    }
#endif
    AkLightCursor cursor = akLightCursor(position);
    uint i;
    while (akNextLight(cursor,i)) {
#ifdef AK_OPAQUE_GEOMETRY
        if (lightHeader.w==i+1u) continue;
#endif
        AkLight light=akGetLight(i);
        vec3 direction;
        float attenuation=akIncident(light,position,direction);
        if (attenuation<=0.0) continue;
#ifdef AK_FOLIAGE
        if(akLeafTransmission>0. && lightHeader.w==i+1u)
            result+=light.colorStrength.rgb*(light.colorStrength.w*attenuation*sun)*akLeafScatter(n,v,direction,albedo,ao);
#endif
        if (dot(n,direction)<=0.0) continue;
#ifdef AK_RAY
        if (akRayShadows()) {
            if (light.directionKind.w!=0.0 && rt[3]==0u && light.cones.z>0.0 &&
                distance(light.positionRange.xyz,position)<=akRayRange())
                attenuation*=akRayVisibility(position,n,direction,distance(light.positionRange.xyz,position));
        }
        else
#endif
        if (light.cones.z>0.0) attenuation*=akLocalVisibility(light,position,n,direction);
        if (lightHeader.w == i+1u) attenuation *= sun;
        vec3 incoming = light.colorStrength.rgb * (light.colorStrength.w * attenuation);
        result += incoming * akLightBRDF(n, v, direction, albedo, f0, metallic, alpha * alpha);
    }
    return clamp(result, 0.0, 65504.0);
}
