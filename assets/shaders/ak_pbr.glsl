struct AkLight {
    vec4 positionRange;
    vec4 directionKind;
    vec4 colorStrength;
    vec4 cones;
};

layout(std430, set = AK_LIGHT_SET, binding = 4) readonly buffer SceneLights {
    uvec4 lightHeader;
    uint sceneWords[];
};
layout(set = AK_LIGHT_SET, binding = 5) uniform sampler2D shadowAtlas;

uint akWord(uint p) { return sceneWords[lightHeader.y-4u+p]; }
float akFloat(uint p) { return uintBitsToFloat(akWord(p)); }
vec4 akRead4(uint p) {
    return uintBitsToFloat(uvec4(sceneWords[p],sceneWords[p+1],sceneWords[p+2],sceneWords[p+3]));
}

float akPCF(vec3 loc, vec2 slope, uint level) {
    int resolution = textureSize(shadowAtlas,0).y;
    float extent = akFloat(21u+level);
    float texel = 2.0*extent/float(resolution);
    vec2 center = (loc.xy/extent*0.5+0.5)*float(resolution);
    ivec2 pixel = ivec2(floor(center));
    float lit = 0.0;
    float unit = texel*akFloat(20u);
    float bias = max(0.000002,unit*(0.14+0.11*length(slope)));
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            ivec2 q = pixel+ivec2(i,j);
            vec2 delta = vec2(q)+0.5-center;
            vec2 weight = min(vec2(1.0),1.5-abs(delta));
            q = clamp(q,ivec2(0),ivec2(resolution-1));
            q.x += int(level)*resolution;
            float depth = texelFetch(shadowAtlas,q,0).r;
            float reference = loc.z+dot(slope,delta)*unit-bias;
            lit += weight.x*weight.y*step(reference,depth);
        }
    }
    return lit*0.25;
}

float akSunVisibility(vec3 position, vec3 n, vec3 direction) {
    float cosine = dot(n,direction);
    if (cosine <= 0.0) return 0.0;
    uint p = lightHeader.y-4u+8u;
    vec4 x = akRead4(p);
    vec4 y = akRead4(p+4u);
    vec4 z = akRead4(p+8u);
    vec4 point = vec4(position,1.0);
    vec3 loc = vec3(dot(x,point),dot(y,point),dot(z,point));
    float dist = max(abs(loc.x),abs(loc.y));
    float outer = akFloat(22u);
    if (dist >= outer || loc.z <= 0.0 || loc.z >= 1.0) return 1.0;
    vec2 slope = vec2(dot(n,x.xyz),dot(n,y.xyz))/max(cosine,0.12);
    float blend = smoothstep(0.8,0.98,dist/akFloat(21u));
    if (blend == 0.0) return akPCF(loc,slope,0u);
    float farLight = akPCF(loc,slope,1u);
    if (blend < 1.0) return mix(akPCF(loc,slope,0u),farLight,blend);
    return mix(farLight,1.0,smoothstep(0.91,0.995,dist/outer));
}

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

vec3 akRadiance(vec3 position, vec3 normal, vec3 albedo, float roughness, float metallic, float ao, vec3 emission) {
    vec3 v = akUnit(-position, vec3(0.0, 0.0, -1.0));
    vec3 n = akUnit(normal, v);
    if (dot(n, v) < 0.0) n = -n;
    vec3 f0 = mix(vec3(0.04), albedo, metallic);
    vec3 ambient = akWord(6290u)==0u ? vec3(0.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
    vec3 result = emission + (1.0 - f0) * (1.0 - metallic) * albedo * (ambient * ao);
    float r = clamp(roughness, 0.045, 1.0);
    float alpha = r * r;
    vec2 tangent = vec2(akFloat(4u),akFloat(5u));
    vec2 ndc = position.xy/(tangent*max(position.z,1e-8));
    uvec2 tile = uvec2(clamp((ndc+1.0)*vec2(32,24),vec2(0),vec2(63,47)));
    uint tileIndex = tile.y*64u+tile.x;
    uint base = 0u;
    uint pending = 0u;
    while (base < lightHeader.x || pending != 0u) {
        if (pending == 0u) {
            if (base < 1024u) {
                uint start = base == 0u ? 32u : akWord(23u)+(base/32u-1u)*3072u;
                pending = akWord(start+tileIndex);
            } else {
                pending = 0xffffffffu;
            }
            base += 32u;
            if (pending == 0u) continue;
        }
        uint i = base-32u+uint(findLSB(pending));
        pending &= pending-1u;
        if (i >= lightHeader.x) break;
        uint at = i*16u;
        AkLight light = AkLight(akRead4(at),akRead4(at+4u),akRead4(at+8u),akRead4(at+12u));
        vec3 direction = -light.directionKind.xyz;
        float attenuation = 1.0;
        if (light.directionKind.w != 0.0) {
            vec3 delta = light.positionRange.xyz - position;
            float distance2 = dot(delta, delta);
            float range = light.positionRange.w;
            if (distance2 <= 1.0e-10 || distance2 >= range * range) continue;
            float distance = sqrt(distance2);
            direction = delta / distance;
            float fade = 1.0 - distance / range;
            attenuation = fade * fade / (1.0 + distance2);
            if (light.directionKind.w == 2.0) {
                float angle = dot(light.directionKind.xyz, -direction);
                if (angle <= light.cones.y) continue;
                if (light.cones.x > light.cones.y) {
                    attenuation *= smoothstep(light.cones.y, light.cones.x, angle);
                }
            }
        }
        if (lightHeader.w == i+1u) attenuation *= akSunVisibility(position,n,direction);
        vec3 incoming = light.colorStrength.rgb * (light.colorStrength.w * attenuation);
        result += incoming * akLightBRDF(n, v, direction, albedo, f0, metallic, alpha * alpha);
    }
    return clamp(result, 0.0, 65504.0);
}
