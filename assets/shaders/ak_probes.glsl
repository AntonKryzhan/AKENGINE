// The same world-space capture supplies diffuse irradiance and glossy radiance.
// The mean and variance store first-hit distances in units of one probe interval.
struct AkProbe {
    vec4 offset;
    uvec4 diffuse[64];
    uvec2 sharp[256];
};

layout(std430,set=AK_LIGHT_SET,binding=7)
#ifndef AK_PROBE_COMPUTE
readonly
#endif
buffer AkProbeStorage {
    AkProbe probes[256];
#ifdef AK_PROBE_COMPUTE
    vec4 relocated[256];
    uvec2 captured[65536];
    uint occupied[512000];
    uvec4 surfels[];
#endif
};

const ivec3 probeExtent=ivec3(8,4,8);
const vec3 probeHalf=vec3(3.5,1.5,3.5);

uint akProbeIndex(ivec3 coord) {
    uint scroll=akWord(6343u);
    uvec3 p=(uvec3(coord)+uvec3(scroll,scroll>>3u,scroll>>5u))&uvec3(7,3,7);
    return p.x+8u*p.y+32u*p.z;
}

vec2 akOctUV(vec3 d) {
    d/=max(dot(abs(d),vec3(1)),1.e-8);
    if (d.z<0.0) d.xy=(1.0-abs(d.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(d.xy,vec2(0)));
    return .5+.5*d.xy;
}

vec3 akOctDirection(vec2 p) {
    vec3 n=vec3(p,1.0-dot(abs(p),vec2(1)));
    n.xy-=max(-n.z,0.0)*mix(vec2(-1),vec2(1),greaterThanEqual(n.xy,vec2(0)));
    return normalize(n);
}

// Fold taps across octahedral seams, including a diagonal at the south pole.
int akOctTap(ivec2 p,int side) {
    if (p.x<0 || p.x>=side) { p.x=p.x<0 ? -1-p.x : 2*side-1-p.x; p.y=side-1-p.y; }
    if (p.y<0 || p.y>=side) { p.y=p.y<0 ? -1-p.y : 2*side-1-p.y; p.x=side-1-p.x; }
    return p.x+side*p.y;
}

vec4 akUnpackProbe(uvec2 pair) {
    return vec4(unpackHalf2x16(pair.x),unpackHalf2x16(pair.y));
}

float akProbeWeight(float distance_,vec2 moments) {
    float gap=max(0.0,distance_-moments.x-.025);
    float v=max(.0004,moments.y);
    float w=v/(v+gap*gap);
    return w*w*w;
}

#ifndef AK_PROBE_COMPUTE
vec4 akProbeTap(uint index,ivec2 p,int band) {
    if (band==2) return akUnpackProbe(probes[index].sharp[akOctTap(p,16)]);
    uvec4 v=probes[index].diffuse[akOctTap(p,8)];
    if (band==0) return akUnpackProbe(v.xy);
    if (band==1) return akUnpackProbe(v.zw);
    return vec4(unpackHalf2x16(v.y).y,unpackHalf2x16(v.w).y,0,0);
}

vec4 akProbeLookup(uint index,vec3 d,int band) {
    vec2 uv=akOctUV(d)*(band==2 ? 16.0 : 8.0)-.5;
    ivec2 p=ivec2(floor(uv));
    vec2 k=fract(uv);
    return mix(mix(akProbeTap(index,p,band),akProbeTap(index,p+ivec2(1,0),band),k.x),
               mix(akProbeTap(index,p+ivec2(0,1),band),akProbeTap(index,p+ivec2(1),band),k.x),k.y);
}

// Direction-only taps are shared by all eight cells. Only the parallax
// correction and the visibility lookup need per-cell octahedral addresses.
struct AkFootprint { ivec4 taps; vec2 k; };
AkFootprint akFootprint(vec2 oct,int side) {
    vec2 uv=oct*float(side)-.5;
    ivec2 p=ivec2(floor(uv));
    return AkFootprint(ivec4(akOctTap(p,side),akOctTap(p+ivec2(1,0),side),
                             akOctTap(p+ivec2(0,1),side),akOctTap(p+1,side)),fract(uv));
}

vec4 akFiltered(uint id,AkFootprint f,bool sharp) {
    vec4 taps[4];
    for (int j=0;j<4;j++) {
        if (sharp) taps[j]=akUnpackProbe(probes[id].sharp[f.taps[j]]);
        else taps[j]=akUnpackProbe(probes[id].diffuse[f.taps[j]].xy);
    }
    return mix(mix(taps[0],taps[1],f.k.x),mix(taps[2],taps[3],f.k.x),f.k.y);
}

vec3 akProbeReflection(uint id,vec3 delta,vec3 ray,float roughness,AkFootprint narrow,AkFootprint wide) {
    if (roughness>=1.0) return akFiltered(id,wide,false).rgb;
    vec4 sharp=akFiltered(id,narrow,true);
    vec3 corrected=ray;
    if (sharp.a<12.0) {
        float b=dot(delta,ray);
        float t=sqrt(max(0.0,b*b+sharp.a*sharp.a-dot(delta,delta)))-b;
        vec3 hit=akUnit(delta+ray*max(.05,t),ray);
        corrected=mix(hit,ray,smoothstep(8.0,12.0,sharp.a));
        if (roughness<.53) sharp=akProbeLookup(id,corrected,2);
    }
    if (roughness<=.04) return sharp.rgb;
    vec3 broad=akProbeLookup(id,corrected,1).rgb;
    vec3 result=mix(sharp.rgb,broad,smoothstep(.04,.53,roughness));
    if (roughness<=.45) return result;
    return mix(result,akFiltered(id,wide,false).rgb,smoothstep(.45,1.0,roughness));
}

vec3 akProbeLighting(out vec3 environment,vec3 color,vec3 position,vec3 normal,vec3 base,float roughness,float metal,float ao,vec4 screenGI) {
    uint flags=akWord(6338u);
    environment=vec3(0);
    bool doDiffuse=(flags&1u)!=0u && screenGI.a<1.0;
    bool doSpecular=(flags&2u)!=0u && ao>0.0;
    if (!doDiffuse && !doSpecular) return color;
    vec4 rot=vec4(akFloat(6292u),akFloat(6293u),akFloat(6294u),akFloat(6295u));
    vec3 center=vec3(akFloat(6340u),akFloat(6341u),akFloat(6342u));
    vec3 p=(akWorldRay(rot,position)-center)/akFloat(6339u);
    vec3 edge=probeHalf+.5-abs(p);
    float fade=smoothstep(0.0,.95,min(min(edge.x,edge.y),edge.z));
    if (fade==0.0) return color;
    vec3 v=akWorldRay(rot,akUnit(-position,vec3(0,0,-1)));
    vec3 n=akUnit(akWorldRay(rot,normal),v);
    if (dot(n,v)<0.0) n=-n;
    vec3 ray=reflect(-v,n);
    AkFootprint hemi,narrow,wide;
    if (doDiffuse) hemi=akFootprint(akOctUV(n),8);
    if (doSpecular) {
        vec2 oct=akOctUV(ray);
        narrow=akFootprint(oct,16);
        wide=akFootprint(oct,8);
    }
    vec3 bias=p+.075*n+.025*v;
    vec3 coord=clamp(bias+probeHalf,vec3(0),vec3(probeExtent-1));
    ivec3 low=min(ivec3(coord),probeExtent-2);
    vec3 f=coord-vec3(low);
    vec3 irradiance=vec3(0),specular=vec3(0);
    float total=0.0;
    for (int k=0;k<8;k++) {
        ivec3 corner=ivec3(k,k>>1,k>>2)&1;
        ivec3 q=low+corner;
        uint id=akProbeIndex(q);
        vec4 offset=probes[id].offset;
        if (offset.w==0.0) continue;
        vec3 origin=vec3(q)-probeHalf+offset.xyz;
        vec3 delta=bias-origin;
        float dist=max(.0001,length(delta));
        vec3 d=delta/dist;
        vec3 trilinear=mix(1.0-f,f,vec3(corner));
        float w=trilinear.x*trilinear.y*trilinear.z;
        float facing=max(.03,.5-.5*dot(n,d));
        w*=facing*facing*offset.w;
        if (w<1.e-6) continue;
        w*=akProbeWeight(dist,akProbeLookup(id,d,3).xy);
        if (w<1.e-6) continue;
        if (doDiffuse) irradiance+=w*akFiltered(id,hemi,false).rgb;
        if (doSpecular) specular+=w*akProbeReflection(id,p-origin,ray,roughness,narrow,wide);
        total+=w;
    }
    if (total<1.e-5) return color;
    fade*=smoothstep(.0001,.075,total);
    vec3 f0=mix(vec3(.04),base,metal);
    if ((flags&1u)!=0u && screenGI.a<1.0) {
        vec3 ambient=akWord(6290u)==0u ? vec3(.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
        vec3 rho=ao*(1.0-f0)*(1.0-metal)*base;
        vec3 estimate=(irradiance/total-ambient)*rho;
        color+=fade*(1.0-screenGI.a)*(estimate-screenGI.rgb);
    }
    if ((flags&2u)!=0u) {
        float grazing=pow(1.0-clamp(dot(n,v),0.0,1.0),5.0);
        vec3 fresnel=mix(f0,max(f0,vec3(1.0-roughness)),grazing);
        environment=specular*(fade*ao/total)*fresnel*(1.0-.45*roughness);
        color+=environment;
    }
    return clamp(color,0.0,65504.0);
}

vec3 akApplyProbes(vec3 color,vec3 position,vec3 normal,vec3 base,float roughness,float metal,float ao,vec4 screenGI) {
    vec3 env;
    return akProbeLighting(env,color,position,normal,base,roughness,metal,ao,screenGI);
}
#endif

#if defined(AK_RAY) && !defined(AK_OPAQUE_GEOMETRY)
// Replace the environment contribution only where the triangle trace is
// reliable. Keep diffuse DDGI intact and preserve probe misses.
vec3 akRayBlend(vec3 env,vec3 color,vec3 p,vec3 n,vec3 base,float rough,float metal,float ao,out float confidence) {
    vec4 hit=akRaySpecular(p,n,base,rough,metal,ao);
    confidence=hit.a;
    if (hit.a==0.0) return color;
    return clamp(color+hit.a*(hit.rgb-env),0.0,65504.0);
}
#endif
