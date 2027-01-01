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
        sky.x,sky.y,sky.z,sky.w,sea.x,sea.y,sea.z,sea.w,akFloat(6316u),(akWord(6291u)&1u)!=0u);
}

vec3 akWorldRay(vec4 rotation,vec3 p) {
    return p+2.0*cross(rotation.xyz,cross(rotation.xyz,p)+rotation.w*p);
}

float akMie(float mu,float g) {
    float d=max(1.0+g*g-2.0*g*mu,0.0001);
    return (1.0-g*g)/(12.5663706*d*sqrt(d));
}

uint akFogStart() {
    uint groups=akWord(6330u);
    return akWord(6329u)+18432u*(groups+(groups+31u)/32u);
}

uint akOceanStart() { return akFogStart()+24576u*akWord(6332u); }
uint akCloudStart(AkAtmosphere f) { return akOceanStart()+((f.water && f.waves>0.0) ? 327680u : 0u); }

vec4 akField4(uint at) {
    return vec4(unpackHalf2x16(akWord(at)),unpackHalf2x16(akWord(at+1u)));
}

vec4 akCloudLight(AkAtmosphere f,vec3 ray) {
    vec2 p=clamp(160.0*(1.0+ray.xz/(1.0+ray.y))-.5,vec2(0),vec2(318.999));
    uvec2 cell=uvec2(p);
    uint at=akCloudStart(f)+2u*(cell.x+320u*cell.y);
    vec2 k=fract(p);
    return mix(mix(akField4(at),akField4(at+2u),k.x),
        mix(akField4(at+640u),akField4(at+642u),k.x),k.y);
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
    uint packedMoon=akWord(6333u);
    float lunar=-mu, phase=1.0;
    if (packedMoon!=0u && h>0.0 && f.day<1.0) {
        vec2 a=(vec2((packedMoon&65535u)-1u,packedMoon>>16u)/65534.0-0.5)*vec2(6.283185307,3.141592654);
        vec3 moon=vec3(sin(a.x)*cos(a.y),sin(a.y),cos(a.x)*cos(a.y));
        lunar=dot(ray,moon);
        phase=clamp(0.5-0.5*dot(f.sun,moon),0.0,1.0);
    }
    rgb+=vec3(0.34,0.55,1.0)*(0.018+smoothstep(0.9997,0.99994,lunar)*1.3*(1.0-f.day)*phase);
    if (h>0.001 && cloudLayer) {
        float stars=akHash(ivec2(floor(ray.xz*710.0)),728u);
        rgb+=max(stars-0.9988,0.0)*740.0*(1.0-f.day)*h;
        if (f.clouds>0.0) {
            vec4 field=akCloudLight(f,ray);
            if (field.a>.015 && field.a<.99) {
                vec2 uv=ray.xz*(890.0/max(.05,h))+f.eye.xz-f.seconds*f.wind*vec2(4,1.3);
                float edge=akNoise(uv*.019,99u)+.38*akNoise(uv*.043,17u)-.69;
                field*=1.0+edge*.53*(1.0-field.a)*smoothstep(.06,.3,h);
            }
            rgb=rgb*(1.0-field.a)+field.rgb;
        }
    }
    return rgb*mix(0.17,1.0,smoothstep(-0.2,0.025,ray.y));
}

// Match ak_fog_integral. Subtracting two antiderivatives loses the
// entire column for small falloff or nearly horizontal sight lines.
float akFogMean(float t) {
    if (t<0.04) return 1.0-t*(0.5-t*(0.166666667-t*0.041666667));
    return (1.0-exp(-t))/t;
}

float akOpticalDepth(AkAtmosphere f,vec3 ray,float distance_) {
    float h=f.eye.y-f.floorHeight;
    float k=f.falloff;
    float dy=ray.y*distance_;
    float depth=f.fog*distance_;
    float hi=h+max(dy,0.0);
    if (k==0.0 || hi<=0.0) return depth;
    float lo=h+min(dy,0.0);
    if (lo>=0.0) return depth*exp(-k*lo)*akFogMean(k*abs(dy));
    return depth*((hi*akFogMean(k*hi)-lo)/abs(dy));
}

// The volume follows the last cluster plane in GPU-only storage.
// RGB stores accumulated direct scattering, A stores accumulated extinction.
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

// Periodic two-band height, slope X/Z and spectral curvature.
vec4 akBand(uint band,vec2 world) {
    vec2 uv=world*(band==0u ? 2.0 : 16.0);
    uvec2 p=uvec2(ivec2(floor(uv)))&127u;
    uvec2 q=(p+1u)&127u;
    vec2 k=fract(uv);
    uint base=akOceanStart()+band*32768u;
    uint a=base+p.y*256u, b=base+q.y*256u;
    return mix(mix(akField4(a+p.x*2u),akField4(a+q.x*2u),k.x),
               mix(akField4(b+p.x*2u),akField4(b+q.x*2u),k.x),k.y);
}

vec4 akWaves(AkAtmosphere f,vec2 p,float distance_) {
    if (f.waves<=0.0) return vec4(0);
    float lod=1.0-smoothstep(52.0,215.0,distance_);
    if (lod<=0.0) return vec4(0);
    vec4 wave=akBand(0u,p)*(f.waves*lod);
    float fine=1.0-smoothstep(8.0,45.0,distance_);
    if (fine>0.0) wave+=akBand(1u,p)*(fine*min(f.waves,.24)*.56);
    return wave;
}

float akWaterDistance(AkAtmosphere f,vec3 ray,float limit) {
    if (!f.water || abs(ray.y)<1e-5) return limit;
    float plane=f.level-f.eye.y;
    float planeT=plane/ray.y;
    float span=3.0*f.waves/abs(ray.y);
    if (planeT+span<=0.0 || planeT-span>=limit) return limit;
    if (f.waves==0.0 || planeT-span>=215.0) return min(planeT,limit);
    // Maintain a bracket when a grazing wave makes the Newton step singular.
    float lo=max(.0001,planeT-span), hi=planeT+span;
    float side=sign(ray.y);
    if (abs(plane)<3.0*f.waves) {
        float surface=plane+akWaves(f,f.eye.xz,0.0).y;
        if (surface*side<=0.0) return limit;
    }
    float t=clamp(planeT,lo,hi);
    for (int i=0;i<5;i++) {
        vec3 wave=akWaves(f,f.eye.xz+t*ray.xz,t).xyz;
        float delta=ray.y*t-plane-wave.y;
        if (abs(delta)<.0008) break;
        if (delta*side<0.0) lo=t;
        else hi=t;
        float slope=ray.y-dot(ray.xz,wave.xz);
        float next=t-delta/(side*max(side*slope,.001));
        t=next>lo && next<hi ? next : (lo+hi)*.5;
    }
    return t>0.0 && t<limit ? t : limit;
}

vec2 akSunSlope(vec3 sun,vec2 slope) {
    vec3 beam=refract(-sun,normalize(vec3(-slope.x,1.0,-slope.y)),.75019);
    return beam.xz/max(-beam.y,.12);
}

// The 4 x 256^2 irradiance planes reuse the Fourier scratch after both axes.
uint akLensStart() { return akOceanStart()+65536u; }
uint akLensTexel(ivec2 p) { return uint(p.x&255)+uint(p.y&255)*256u; }

#ifndef AK_FROXEL
float akLens(uint at,vec2 coord) {
    ivec2 i=ivec2(floor(coord));
    vec2 k=fract(coord);
    uvec4 q=uvec4(akWord(at+akLensTexel(i)),akWord(at+akLensTexel(i+ivec2(1,0))),
                  akWord(at+akLensTexel(i+ivec2(0,1))),akWord(at+akLensTexel(i+1)));
    vec2 v=mix(vec2(q.xz),vec2(q.yw),k.x);
    return mix(v.x,v.y,k.y)*(1.0/4096.0);
}

vec3 akCaustic(AkAtmosphere f,vec3 bottom) {
    float depth=f.level-bottom.y;
    if (f.waves<=0.0 || depth<=0.0 || depth>=10.0 || f.sun.y<=0.0) return vec3(1);
    float range=length(bottom-f.eye);
    if (range>52.0) return vec3(1);
    vec2 origin=bottom.xz-akSunSlope(f.sun,vec2(0))*depth;
    vec3 swell=akBand(0u,origin).xyz*min(.42,f.waves);
    depth=max(.0,depth+swell.y);
    // Evaluate the tilted long wave separately to avoid repeating it every 8 m.
    vec2 p=(bottom.xz-akSunSlope(f.sun,swell.xz)*depth)*32.0-.5;
    float plane=clamp(log2(max(.625,depth)*1.6),0.0,3.0);
    uint index=min(2u,uint(plane));
    uint at=akLensStart()+65536u*index;
    float w=plane-float(index);
    float center=mix(akLens(at,p),akLens(at+65536u,p),w);
    vec3 focus=vec3(center);
    // Dispersion is sub-texel near shore. Fade it before the pixel footprint grows.
    if (range<19.0 && center>1.05) {
        vec2 shift=clamp(f.sun.xz*(.19*depth),vec2(-.52),vec2(.52));
        vec3 split=vec3(mix(akLens(at,p-shift),akLens(at+65536u,p-shift),w),center,
                        mix(akLens(at,p+shift),akLens(at+65536u,p+shift),w));
        focus=mix(focus,split,smoothstep(1.05,2.,center)*(1.-smoothstep(10.,19.,range)));
    }
    float strength=smoothstep(.018,.47,depth)*smoothstep(.0,.32,f.sun.y)*
        (1.-smoothstep(4.,10.,depth))*(1.-smoothstep(13.,52.,range))*
        exp(-depth*(.047+.20*f.absorption))*clamp(f.intensity*.55,0.,1.);
    return 1.0+(clamp(focus,vec3(.21),vec3(7.5))-1.)*(strength*.91);
}
#endif

vec3 akWater(AkAtmosphere f,vec3 ray,vec4 wave,vec3 p,float thickness,vec3 bottom,vec4 shore) {
    float footprint=smoothstep(.71,.985,1.0-abs(ray.y));
    wave.xz*=1.0-.54*footprint;
    vec3 n=normalize(vec3(-wave.x,1.0,-wave.z));
    if (ray.y>0.0) n=-n;
    float angle=clamp(-dot(ray,n),0.0,1.0);
    vec3 bounce=reflect(ray,n);
    vec3 sky=akSky(f,bounce,true);
    sky=mix(sky,vec3(.46,.61,.8)*(.045+f.day),.35*footprint);
    bool lake=akWord(6290u)==2u;
    float ripples=akNoise(p.xz*vec2(1.6,8.3)+vec2(.22,-.54)*f.seconds,972u);
    float ripple2=akNoise(p.xz*vec2(.72,3.8)+vec2(-.49,.18)*f.seconds,74u);
    float breaking=clamp(.19+wave.z*1.6+wave.x*.72+.62*(ripples-.5)+.39*(ripple2-.5),0.,1.);
    vec3 reflected=mix(vec3(.038,.054,.023),vec3(.21,.24,.14),breaking);
    reflected=mix(reflected,sky,smoothstep(.052,.37,bounce.y)*.82);
    reflected=mix(reflected,shore.rgb,shore.a*.86);
    if(!lake) reflected=mix(sky,shore.rgb,shore.a);
    float fresnel=.0204+.9796*pow(1.0-angle,5.0);
    if (ray.y>0.0 && angle<.661) fresnel=1.0;
    vec3 trans=exp(-vec3(1.65,.53,.27)*thickness*f.absorption);
    float scatter=pow(max(0.0,dot(ray,f.sun)),4.0)*max(0.0,wave.y);
    vec3 deep=mix(vec3(.009,.027,.016),vec3(.047,.075,.037),clamp(.19+scatter*4.0,0.0,1.0));
    if(!lake) deep=mix(vec3(.006,.085,.133),vec3(.023,.32,.31),clamp(.19+scatter*4.0,0.,1.));
    vec3 refraction=mix(deep*(.045+f.day),bottom,trans);
    vec3 halfway=akUnit(f.sun-ray,n);
    float nh=max(dot(n,halfway),0.0);
    float rough=mix(.002,.026,clamp(f.waves*1.3,0.0,1.0));
    float lobe=1.0+nh*nh*(rough-1.0);
    float spec=rough/(3.141593*lobe*lobe);
    float occ=f.clouds>0.0 && f.sun.y>0.0 ? 1.0-akCloudLight(f,f.sun).a : 1.0;
    vec3 glint=f.tint*(f.intensity*occ*spec*fresnel*max(0.0,dot(n,f.sun))*.23);
    float edge=1.0-smoothstep(.012,.14+min(f.waves,.45),thickness*max(.35,angle));
    float crest=smoothstep(.23,.71,wave.w)*smoothstep(-.04,.05,wave.y);
    float foam=(lake ? .08 : 1.)*max(edge,crest);
    if (foam>0.0) {
        vec2 drift=p.xz-f.seconds*f.wind*vec2(.12,.04);
        float bubbles=.62*akNoise(drift*3.1,332u)+.38*akNoise(drift*12.7,105u);
        foam*=smoothstep(.30,.73,bubbles+.22*foam);
    }
    return mix(mix(refraction,reflected,fresnel)*(lake ? .79+.33*ripples : 1.)+glint,vec3(.78,.89,.92)*(.035+f.day),foam);
}
