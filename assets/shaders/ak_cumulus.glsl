// Cumulus layer in kilometres. The cloud and its light samples share the same world coordinates.
vec4 meadowLattice(uvec4 h) {
    h ^= h >> 16u;
    h *= 0x7feb352du;
    h ^= h >> 15u;
    return vec4(h * 0x846ca68bu) * (1.0 / 4294967296.0);
}
float meadowNoise(vec3 p) {
    vec3 cell=floor(p);
    vec3 f=p-cell;
    f=f*f*(3.0-2.0*f);
    const uvec3 k=uvec3(0x9e3779b9u,0xa511e9b3u,0x6a09e667u);
    uvec3 off=uvec3(ivec3(cell))*k;
    uvec4 h=off.x+off.y+off.z+uvec4(0u,k.x,k.y,k.x+k.y);
    vec4 n=mix(meadowLattice(h),meadowLattice(h+k.z),f.z);
    vec2 t=mix(n.xz,n.yw,f.x);
    return mix(t.x,t.y,f.y);
}
float meadowBody(vec3 p, float cover) {
    float h=p.y;
    float profile=max(-h*1.65,(h-0.35)*0.23);
    return meadowNoise(p*vec3(.73,.51,.73))*.72+cover-profile;
}
float meadowDetail(vec3 p,float body) {
    float d=body+.34*meadowNoise(p*1.76+vec3(51,26,13))-.17;
    if(d<-.206) return d;
    d+=.18*meadowNoise(p.zxy*3.97)-.09;
    d+=.106*meadowNoise(p.yzx*9.01)-.053;
    d+=.062*meadowNoise(p*21.2)-.031;
    d+=.032*meadowNoise(p*49.7)-.016;
    return d;
}
vec3 meadowSky(AkAtmosphere f,vec3 ray) {
    float h=max(0.0,ray.y);
    vec3 sun=normalize(f.sun);
    vec3 separation=ray-sun;
    float angle=.5*dot(separation,separation);
    float haze=exp2(-7.2*h);
    vec3 air=mix(vec3(.096,.26,.54),vec3(.68,.81,.94),haze);
    air+=vec3(.15,.16,.17)*exp2(-2.2*h);
    float aureole=.046/(.056+angle)+.0015/(.0019+angle);
    float disc=1.0-smoothstep(.000006,.000016,angle);
    vec3 color=air+f.tint*(aureole+25.0*disc);
    float clouds=clamp(f.clouds,0.0,1.0);
    if(clouds>.001 && h>.03) {
        float cover=(clouds-.45)*.55-.525;
        vec3 eye=f.eye*.001;
        eye.xz+=vec2(5.0,0.0)-f.seconds*f.wind*vec2(.004,.0013);
        eye.y-=1.48;
        float start=max(0.0,(-.25-eye.y)/h);
        float finish=min(32.0,(2.27-eye.y)/h);
        vec3 sunDir=sun*vec3(.70,.80,.70);
        float trans=1.0;
        vec3 light=vec3(0);
        float t=exp2(ceil(log2(max(.01,start))*20.0)*.05);
        for(int i=0;i<34;i++) {
            if(t>finish || trans<.015) break;
            float stepSize=t*.035265;
            vec3 p=eye+ray*t;
            p*=vec3(.70,.80,.70);
            float body=meadowBody(p,cover);
            if(body<-.375) { t+=stepSize;continue; }
            float d=meadowDetail(p,body);
            if(d>-.015) {
                float density=smoothstep(-.015,.145,d);
                float alpha=1.0-exp2(-stepSize*11.0*density);
                vec3 q=p+sunDir*.18;
                float above=meadowBody(q,cover)+.34*meadowNoise(q*1.76+vec3(51,26,13))-.17+.18*meadowNoise(q.zxy*3.97)-.09;
                float shadow=max(0.0,above)*13.0+max(0.0,meadowBody(p+sunDir*.57,cover))*8.0;
                float scatter=exp2(-shadow)*clamp(.57+(d-above)*3.2,.18,1.1);
                vec3 ambient=mix(vec3(.135,.175,.273),vec3(.46,.538,.663),smoothstep(-.16,.98,p.y));
                vec3 sunlit=ambient+vec3(2.47,2.19,1.93)*scatter*(1.0+min(2.0,aureole));
                float dist=exp2(-.016*t);
                light+=trans*alpha*mix(vec3(.74,.82,.94),sunlit,dist);
                trans*=1.0-alpha;
            }
            t+=stepSize;
        }
        color=mix(color,light+color*trans,smoothstep(.03,.094,h)*smoothstep(0.0,.14,clouds));
    }
    // A lower overcast horizon when aerosol optical depth is high.
    float veil=smoothstep(.75,2.3,f.haze);
    vec3 overcast=mix(vec3(.225,.197,.196),vec3(.225,.365,.545),smoothstep(-.015,.31,h));
    color=mix(color,overcast,veil*(.85+.12*haze)*(1.-disc));
    return mix(vec3(.003,.005,.014),color,f.day)*smoothstep(-.16,.008,ray.y);
}
