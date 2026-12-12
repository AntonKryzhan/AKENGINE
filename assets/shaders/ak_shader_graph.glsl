#include "ak_noise.glsl"

vec3 akGraphTexture(uint op, vec2 coord) {
    vec2 uv = akSurfaceUV(coord);
    if (op == 6u) {
        vec4 c = textureLod(diffuseMap,uv,0.0);
        return c.rgb/max(c.a,1e-6);
    }
    if (op == 7u) return textureLod(normalMap,uv,0.0).rgb;
    if (op == 8u) return textureLod(metalRoughMap,uv,0.0).rgb;
    if (op == 9u) return textureLod(occlusionMap,uv,0.0).rgb;
    return textureLod(emissionMap,uv,0.0).rgb;
}

void akGraph(vec2 uv, vec3 p, vec3 normal, inout AkSurfaceSample s, inout vec3 base, inout float opacity) {
    if (surface.emission.w == 2.0 && uv.y < 0.0) base=vec3(0.19,0.085,0.039);
    else if (surface.emission.w == 1.0 || surface.emission.w == 2.0) base*=0.46+0.54*uv.y;
    uint program = floatBitsToUint(surface.maps.w);
    if (program == 0u) return;
    uint start = akWord(6288u)+program-1u;
    float time = akFloat(6289u);
    vec4 inv=akRead4(lightHeader.y-4u+6292u);
    vec3 worldN=s.n+2.0*cross(inv.xyz,cross(inv.xyz,s.n)+inv.w*s.n);
    vec3 worldP=p+2.0*cross(inv.xyz,cross(inv.xyz,p)+inv.w*p)+vec3(akFloat(6320u),akFloat(6321u),akFloat(6322u));
    vec3 r[33];
    r[0] = vec3(0);
    uint length_ = min(32u,akWord(start));
    for (uint j=0u;j<length_;j++) {
        uint at = start+8u+j*8u;
        uint op = akWord(at);
        uvec3 src = uvec3(akWord(at+2u),akWord(at+3u),akWord(at+4u));
        vec3 value = vec3(akFloat(at+5u),akFloat(at+6u),akFloat(at+7u));
        vec3 a = src.x==0u ? value : r[src.x];
        vec3 b = src.y==0u ? value : r[src.y];
        vec3 c = src.z==0u ? value : r[src.z];
        if (src.x==0u && ((op>=6u && op<=10u) || op==32u || op==33u || op==35u || op==36u || op==43u)) a=vec3(uv,0);
        vec3 v = value;
        switch(op) {
        case 2u: v=vec3(uv,0); break;
        case 3u: v=vec3(time); break;
        case 4u: v=s.n; break;
        case 5u: v=vec3(1.0-clamp(abs(dot(s.n,normalize(-p))),0.0,1.0)); break;
        case 6u: case 7u: case 8u: case 9u: case 10u: v=akGraphTexture(op,a.xy); break;
        case 11u: v=a+b; break;
        case 12u: v=a-b; break;
        case 13u: v=a*b; break;
        case 14u: v=mix(vec3(0),a/b,greaterThanEqual(abs(b),vec3(1e-6))); break;
        case 15u: v=exp(clamp(log(max(abs(a),vec3(1e-6)))*b,-40.0,11.0)); break;
        case 16u: v=min(a,b); break;
        case 17u: v=max(a,b); break;
        case 18u: v=mix(a,b,c); break;
        case 19u: {
            vec3 t=mix(clamp((c-a)/(b-a),0.0,1.0),step(a,c),lessThan(abs(b-a),vec3(1e-6)));
            v=t*t*(3.0-2.0*t);
            break;
        }
        case 20u: v=sin(a); break;
        case 21u: v=cos(a); break;
        case 22u: v=fract(a); break;
        case 23u: v=clamp(a,0.0,1.0); break;
        case 24u: v=1.0-a; break;
        case 25u: v=abs(a); break;
        case 26u: v=a.xxx; break;
        case 27u: v=a.yyy; break;
        case 28u: v=a.zzz; break;
        case 29u: v=vec3(dot(a,b)); break;
        case 30u: v=dot(a,a)>1e-12 ? normalize(a):vec3(0); break;
        case 31u: v=vec3(a.x,b.x,c.x); break;
        case 32u: v=vec3(akNoise(a.xy,0u)); break;
        case 33u: v=vec3(2.0*fract(0.5*(floor(a.x)+floor(a.y)))); break;
        case 34u: v=vec3(length(a)); break;
        case 35u: v=a+value*time; break;
        case 36u: v=a*value; break;
        case 37u: v=base; break;
        case 38u: v=s.emission; break;
        case 39u: v=vec3(s.roughness); break;
        case 40u: v=vec3(s.metallic); break;
        case 41u: v=value.xxx; break;
        case 42u: v=floor(a); break;
        case 43u: {
            float sum=0.0;
            float k=1.0;
            for (uint i=0u;i<5u;i++) { sum+=k*akNoise(a.xy,i); a.xy*=2.0; k*=0.5; }
            v=vec3(sum/1.9375);
            break;
        }
        case 44u: v=step(a,b); break;
        case 45u: v=vec3(distance(a,b)); break;
        case 46u: v=worldN; break;
        case 47u: v=vec3(1.0-clamp(abs(worldN.y),0.0,1.0)); break;
        case 48u: v=worldP; break;
        case 49u: v=akUnit(-p,vec3(0,0,-1)); break;
        }
        r[akWord(at+1u)] = clamp(v,-65504.0,65504.0);
    }
    if (akWord(start+7u)!=0u) {
        vec3 n=akUnit(normal,vec3(0,0,-1));
        vec3 local=r[akWord(start+7u)]*2.0-1.0;
        local.xy*=surface.maps.x;
        vec2 st=akSurfaceUV(uv);
        vec2 du=dFdx(st), dv=dFdy(st);
        float det=du.x*dv.y-du.y*dv.x;
        vec3 t=(dFdx(p)*dv.y-dFdy(p)*du.y)*sign(det);
        vec3 b=(dFdy(p)*du.x-dFdx(p)*dv.x)*sign(det);
        t-=n*dot(t,n);
        if (dot(t,t)>1e-24 && dot(local,local)>1e-12 && abs(det)>1e-18) {
            t=normalize(t);
            vec3 bitangent=cross(n,t);
            if (dot(b,bitangent)<0.0) bitangent=-bitangent;
            s.n=normalize(mat3(t,bitangent,n)*local);
        } else s.n=n;
    }
    if (akWord(start+1u)!=0u) base=clamp(r[akWord(start+1u)],0.0,1.0);
    if (akWord(start+2u)!=0u) s.roughness=clamp(r[akWord(start+2u)].x,0.0,1.0);
    if (akWord(start+3u)!=0u) s.metallic=clamp(r[akWord(start+3u)].x,0.0,1.0);
    if (akWord(start+4u)!=0u) s.emission=max(r[akWord(start+4u)],vec3(0));
    if (akWord(start+5u)!=0u) s.ao=clamp(r[akWord(start+5u)].x,0.0,1.0);
    if (akWord(start+6u)!=0u) opacity=clamp(r[akWord(start+6u)].x,0.0,1.0);
}
