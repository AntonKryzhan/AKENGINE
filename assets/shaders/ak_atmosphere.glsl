struct AkAtmosphere {
    vec4 rotation;
    vec3 eye;
    float seconds;
    vec3 sun;
    float day;
    vec3 tint;
    float intensity;
    float haze;
    float clouds;
    float wind;
    float fog;
    float falloff;
    float floorHeight;
    float level;
    float waves;
    float absorption;
    bool water;
};

AkAtmosphere akWeather() {
    uint offset = lightHeader.y-4u+6292u;
    vec4 eye=akRead4(offset+4u), sun=akRead4(offset+8u), color=akRead4(offset+12u);
    vec4 sky=akRead4(offset+16u), sea=akRead4(offset+20u);
    return AkAtmosphere(akRead4(offset),eye.xyz,eye.w,sun.xyz,sun.w,color.rgb,color.w,
        sky.x,sky.y,sky.z,sky.w,sea.x,sea.y,sea.z,sea.w,akFloat(6316u),akWord(6291u)!=0u);
}

vec3 akWorldRay(vec4 rotation,vec3 p) {
    return p+2.0*cross(rotation.xyz,cross(rotation.xyz,p)+rotation.w*p);
}

float akMie(float mu,float g) {
    float d=max(1.0+g*g-2.0*g*mu,0.0001);
    return (1.0-g*g)/(12.5663706*d*sqrt(d));
}

vec3 akSky(AkAtmosphere f,vec3 ray,bool cloudLayer) {
    float mu=clamp(dot(f.sun,ray),-1.0,1.0);
    float h=max(0.0,ray.y);
    float mass=inversesqrt(0.0025+h*h);
    vec3 betaR=vec3(0.058,0.135,0.310);
    float betaM=0.021*f.haze;
    vec3 optical=betaR+betaM;
    vec3 source=betaR*(0.0596831*(1.0+mu*mu))+betaM*akMie(mu,0.79);
    vec3 rgb=f.tint*source*(1.0-exp(-mass*optical))/optical*(25.0*f.day);
    rgb+=f.tint*(smoothstep(0.99992,0.999985,mu)*32.0*f.day);
    rgb+=vec3(0.34,0.55,1.0)*(0.018+smoothstep(0.9997,0.99994,-mu)*1.3*(1.0-f.day));
    if (h>0.001 && cloudLayer) {
        float stars=akHash(ivec2(floor(ray.xz*710.0)),728u);
        rgb+=max(stars-0.9988,0.0)*740.0*(1.0-f.day)*h;
        if (f.clouds>0.0) {
            vec2 uv=ray.xz*2.15/(h+0.04)+f.eye.xz*0.001+vec2(f.seconds*f.wind*0.012,0.0);
            float noise=0.0;
            float weight=1.0;
            for (uint j=0u;j<5u;j++) {
                noise+=weight*akNoise(uv,921u^j);
                weight*=0.5;
                uv*=2.0;
            }
            noise/=1.9375;
            float cover=smoothstep(0.78,1.02,noise+0.68*f.clouds)*smoothstep(0.0,0.14,h);
            rgb=mix(rgb,vec3(0.009,0.014,0.022)+f.tint*((1.9-noise)*f.day),cover);
        }
    }
    return rgb*mix(0.17,1.0,smoothstep(-0.2,0.025,ray.y));
}

float akFogPrimitive(float h,float k) {
    return min(h,0.0)+(1.0-exp(-k*max(h,0.0)))/k;
}

float akOpticalDepth(AkAtmosphere f,vec3 ray,float distance_) {
    float h=f.eye.y-f.floorHeight;
    if (f.falloff<1e-6) return f.fog*distance_;
    if (abs(ray.y)*distance_<0.001) return distance_*f.fog*exp(-f.falloff*max(h,0.0));
    return max(0.0,f.fog*(akFogPrimitive(h+distance_*ray.y,f.falloff)-akFogPrimitive(h,f.falloff))/ray.y);
}

// The volume follows the last cluster plane in GPU-only storage.
// RGB stores accumulated direct scattering, A stores accumulated extinction.
uint akFogStart() {
    uint groups=akWord(6330u);
    return akWord(6329u)+18432u*(groups+(groups+31u)/32u);
}

float akFogRange() { return min(600.0,akFloat(7u)); }

#ifndef AK_FROXEL
vec4 akFogSample(uint base,ivec2 cell) {
    uvec2 at=uvec2(clamp(cell,ivec2(0),ivec2(127,95)));
    uint address=base+2u*(at.x+at.y*128u);
    return vec4(unpackHalf2x16(akWord(address)),unpackHalf2x16(akWord(address+1u)));
}

vec4 akFogPlane(uint layer,vec2 coord) {
    if (layer==0u) return vec4(0);
    uint base=akFogStart()+(layer-1u)*24576u;
    ivec2 at=ivec2(floor(coord));
    vec2 k=fract(coord);
    return mix(mix(akFogSample(base,at),akFogSample(base,at+ivec2(1,0)),k.x),
               mix(akFogSample(base,at+ivec2(0,1)),akFogSample(base,at+ivec2(1)),k.x),k.y);
}

vec3 akVolume(AkAtmosphere f,vec3 viewDir,vec3 ray,float distance_,vec3 rgb) {
    if (f.fog<=0.0) return rgb;
    float trans=exp(-akOpticalDepth(f,ray,distance_));
    float scatter=1.0-trans;
    float mu=clamp(dot(f.sun,ray),-1.0,1.0);
    vec3 ambient=vec3(0.46,0.63,0.86)*(0.027+0.83*f.day);
    vec3 sky=f.tint*(akMie(mu,0.63)*f.intensity*0.62);
    vec3 direct=sky*scatter;
    uint layers=akWord(6332u);
    if (layers>0u && scatter>0.0) {
        float limit=akFogRange();
        float z=clamp(viewDir.z*distance_,0.0,limit);
        float at=log2(1.0+z*2.0)/log2(1.0+limit*2.0)*float(layers);
        uint layer=min(uint(at),layers-1u);
        vec2 uv=viewDir.xy/(viewDir.z*vec2(akFloat(4u),akFloat(5u)));
        vec2 cell=(uv+1.0)*vec2(64,48)-.5;
        vec4 field=mix(akFogPlane(layer,cell),akFogPlane(layer+1u,cell),clamp(at-float(layer),0.0,1.0));
        float covered=1.0-exp(-akOpticalDepth(f,ray,z/viewDir.z));
        // Correct for interpolation across the exponential height gradient.
        direct=field.rgb*clamp(covered/max(field.a,.00001),0.0,2.0)+sky*max(0.0,scatter-covered);
    }
    return rgb*trans+ambient*scatter+direct;
}
#endif

vec3 akWaves(AkAtmosphere f,vec2 p) {
    float time=f.seconds*(0.6+0.24*f.wind);
    vec3 phi=vec3(1.13,0.72,3.61)*p.x+vec3(0.45,-1.96,2.52)*p.y-vec3(1.87,2.31,3.52)*time;
    vec3 slope=cos(phi);
    return f.waves*vec3(dot(slope,vec3(1.13,0.3456,0.6859)),dot(sin(phi),vec3(1.0,0.48,0.19)),
        dot(slope,vec3(0.45,-0.9408,0.4788)));
}

float akWaterDistance(AkAtmosphere f,vec3 ray,float limit) {
    if (!f.water || abs(ray.y)<1e-4) return limit;
    float plane=f.level-f.eye.y;
    float t=plane/ray.y;
    if (t<=0.0 || t>limit+2.0*f.waves/abs(ray.y)) return limit;
    float b=1.7*f.waves/abs(ray.y);
    for (int i=0;i<4;i++) {
        vec3 wave=akWaves(f,f.eye.xz+t*ray.xz);
        float slope=ray.y-dot(ray.xz,wave.xz);
        if (abs(slope)<1e-4) break;
        t=clamp(t-(ray.y*t-plane-wave.y)/slope,plane/ray.y-b,plane/ray.y+b);
    }
    return t>0.0 && t<limit ? t : limit;
}

vec3 akWater(AkAtmosphere f,vec3 ray,vec3 wave,float thickness,vec3 bottom,vec4 shore) {
    vec3 n=normalize(vec3(-wave.x,1.0,-wave.z));
    if (ray.y>0.0) n=-n;
    float angle=clamp(-dot(ray,n),0.0,1.0);
    vec3 reflected=mix(akSky(f,reflect(ray,n),false),shore.rgb,shore.a);
    float fresnel=0.0204+0.9796*pow(1.0-angle,5.0);
    vec3 trans=exp(-vec3(1.6,0.52,0.30)*thickness*f.absorption);
    vec3 refraction=mix(vec3(0.012,0.145,0.185)*(0.06+f.day),bottom,trans);
    float foam=1.0-smoothstep(0.0,0.11+abs(wave.y),thickness);
    return mix(refraction,reflected,fresnel)+foam*(0.045+0.65*f.day);
}
