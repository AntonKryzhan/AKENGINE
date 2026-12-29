// Device-local, one entry per low resolution receiver. The two guide and history
// banks are swapped only after queue submission. No CPU readback between passes.
struct AkariCell {
    vec4 guide[2];      // oct view normal, positive eye depth, rigid motion key
    vec4 history[2];    // irradiance and contact visibility
    vec4 donor;         // scene radiance before AKARI / material response
    vec4 visibility;    // contact, diffuse, sky, cached visibility
    vec4 first;
    vec4 second;
    vec4 light;
    vec4 filtered;
    vec4 cache;
    uvec4 hits[3];      // 20 bits receiver + 12 bits transfer
};
struct AkariProbe { vec4 surface; vec4 light; vec4 axis; };
bool validCell(ivec3 c) { return all(greaterThanEqual(c,ivec3(0))) && all(lessThan(c,ivec3(24,6,24))); }
int probeIndex(ivec3 c) { return c.x+24*(c.y+6*c.z); }
#ifdef AKARI_COMPUTE
layout(std430,set=0,binding=6) buffer AkariField { AkariProbe atlas[6912]; AkariCell field[]; };
#else
layout(std430,set=0,binding=6) readonly buffer AkariField { AkariProbe atlas[6912]; AkariCell field[]; };
#endif

const float PI=3.14159265359;
const vec3 Y=vec3(0.2126,0.7152,0.0722);
uint meta(uint i) { return akWord(akWord(6323u)+i); }
float param(uint i) { return uintBitsToFloat(meta(i)); }
float option(uint i) { return param(8u+i); }
vec4 row(uint i) { return akRead4(lightHeader.y-4u+akWord(6323u)+i); }
ivec2 grid() { return ivec2(meta(0),meta(1)); }
int bank() { return int(meta(2)&1u); }
int indexOf(ivec2 q) { return q.y*grid().x+q.x; }
ivec2 cellOf(int i) { return ivec2(i%grid().x,i/grid().x); }
bool inside(ivec2 q,ivec2 s) { return all(greaterThanEqual(q,ivec2(0))) && all(lessThan(q,s)); }
float peak(vec3 v) { return max(max(v.x,v.y),v.z); }
vec3 turn(vec4 q,vec3 v) { return v+2.0*cross(q.xyz,cross(q.xyz,v)+q.w*v); }
vec4 inverseQ(vec4 q) { return vec4(-q.xyz,q.w); }
vec3 toWorld(vec3 v) { return turn(row(28),v); }
vec3 toView(vec3 v) { return turn(inverseQ(row(28)),v); }
vec2 uvOf(ivec2 p) { return (vec2(p)+0.5)*camera.dimensions.xy; }
ivec2 anchor(ivec2 q) {
    return min(ivec2((vec2(q)+0.5)/vec2(grid())*vec2(textureSize(depthMap,0))),textureSize(depthMap,0)-1);
}
vec3 positionAt(ivec2 p,float z) { return akViewDir(vec2(p)+0.5)*z; }
vec2 project(vec3 p) { return vec2(0.5)+vec2(0.5,-0.5)*p.xy*camera.projection.xy/p.z; }
vec2 encode(vec3 n) {
    n/=max(dot(abs(n),vec3(1)),1e-8);
    return n.z>=0.0?n.xy:(1.0-abs(n.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(n.xy,vec2(0)));
}
float normal12(float d) { float s=clamp(d,0.0,1.0); s*=s; s*=s; return s*s*s; }
float planeWeight(vec3 p,vec3 n,vec4 guide,ivec2 q,float stride) {
    if(guide.z<=0.0) return 0.0;
    float cosine=dot(n,decodeNormal(guide.xy));
    if(cosine<0.6) return 0.0;
    vec3 dp=positionAt(anchor(q),guide.z)-p;
    float sigma=max(0.005,p.z*max(0.004,0.6*stride/(float(grid().y)*camera.projection.y)));
    float distance=abs(dot(dp,n))/sigma;
    return distance<5.0?exp(-distance)*normal12(cosine):0.0;
}

// Leaf orientation changes more rapidly than diffuse irradiance. Use a
// finite depth slab only inside the same family of cutouts. A coplanar
// background or a distant trunk is not another sample of the crown.
bool akThin(float k) { return k<=-2.0 && k> -8.0; }
bool akSamePlant(float a,float b) {
    return a==b || (a<=-4.0 && a> -8.0 && b<=-4.0 && b> -8.0);
}
float akPlantWeight(vec3 p,vec3 n,float kind,vec4 g) {
    if(g.z<=0. || !akSamePlant(kind,g.w)) return 0.;
    float footprint=p.z/(float(grid().y)*camera.projection.y);
    float range=kind==-3. ? clamp(.055+1.9*footprint,.07,.52) : clamp(.09+2.4*footprint,.12,.92);
    float support=1.-smoothstep(.18,1.,abs(g.z-p.z)/range);
    float cosine=abs(dot(n,decodeNormal(g.xy)));
    return support*mix(.22,1.,cosine*cosine);
}

vec3 akariAmbient() {
    return akWord(6290u)==0u?vec3(0.16):vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
}

#ifndef AKARI_COMPUTE
vec3 akariResolve(ivec2 pixel,vec3 p,vec3 n,vec4 base,float materialAO,float kind,vec3 source,out vec4 screenGI) {
    screenGI=vec4(0);
    int mode=int(option(7));
    if(mode==1) return source;
    if(dot(n,p)>0.0) n=-n;
    bool plant=akThin(kind);
    vec3 worldN=toWorld(n);
    vec3 rho=base.rgb*(1.0-base.a);
    if(mode==13) return worldN*0.5+0.5;
    if(mode==14) return rho;
    vec2 cell=uvOf(pixel)*vec2(grid())-0.5;
    vec2 f=fract(cell);
    vec4 total=vec4(0),vis=vec4(0),cached=vec4(0);
    vec3 debugLight=vec3(0);
    float sum=0.0,coverage=0.0;
    int side=bank();
    for(int k=0;k<4;k++) {
        ivec2 o=ivec2(k&1,k>>1);
        ivec2 q=ivec2(floor(cell))+o;
        if(!inside(q,grid())) continue;
        int j=indexOf(q);
        vec2 weights=mix(1.0-f,f,vec2(o));
        vec4 guide=field[j].guide[side];
        float support=plant ? akPlantWeight(p,n,kind,guide) : planeWeight(p,n,guide,q,1.0);
        float w=weights.x*weights.y*support;
        if(w<=1e-6) continue;
        total+=w*field[j].history[side];
        vis+=w*field[j].visibility;
        cached+=w*field[j].cache;
        coverage+=w*field[j].first.a;
        if(mode==5) debugLight+=w*field[j].first.rgb;
        if(mode==6) debugLight+=w*field[j].second.rgb;
        if(mode==7) debugLight+=w*max(vec3(0),field[j].light.rgb-field[j].first.rgb-option(2)*field[j].second.rgb);
        if(mode==16) debugLight+=w*field[j].donor.rgb;
        sum+=w;
    }
    if(sum<=1e-5) {
        if(mode==0) return source;
        if(mode==4) return vec3(clamp(.5+.5*worldN.y,0.,1.));
        return vec3(float(mode==2 || mode==3));
    }
    total/=sum; vis/=sum; cached/=sum; coverage/=sum;
    float edge=plant ? smoothstep(.006,.32,sum) : smoothstep(.001,.1,sum);
    float contact=mix(1.0,clamp(total.a,0.0,1.0),edge);
    float occlusion=1.0-contact;
    vec3 ambient=akariAmbient()*materialAO*rho*(1.0-mix(vec3(0.04),base.rgb,base.a));
    vec3 multi=1.0-occlusion*(1.0-0.83*min(rho,vec3(0.9))*contact);
    vec3 loss=ambient*(1.0-multi);
    float aperture=clamp(vis.z,0.0,1.0);
    float gate=mix(0.32,1.0,contact)*mix(0.38,1.0,clamp(vis.y,0.0,1.0));
    vec3 fallback=cached.rgb*(1.0-coverage);
    vec3 incoming=max(vec3(0),total.rgb+fallback);
    vec3 sky=akariAmbient()*option(4)*aperture*max(0.0,1.0-dot(source,Y))*vis.w;
    incoming+=sky*(1.0-0.57*clamp(dot(incoming,Y),0.0,1.0));
    if(plant) {
        // Local irradiance is measured before haze. Bound sky and bright
        // donors by ambient energy, retaining hue even on pale seed heads.
        float distant=kind==-3. ? smoothstep(18.,106.,p.z) : 0.;
        float limit=max(.12,dot(akariAmbient(),Y))*mix(3.8,1.65,distant);
        incoming/=1.+dot(Y,incoming)/limit;
    }
    vec3 indirect=incoming*(param(6)*gate*edge)*rho*materialAO;
    indirect/=1.0+dot(indirect,Y)/option(5);
    // Keep the screen solution where its donor coverage is reliable.
    // The probe resolve replaces the rest, including the cached sky term.
    screenGI=vec4(indirect,clamp(coverage*edge*param(6),0.0,1.0));
    if(mode==2) return vec3(contact);
    if(mode==3) return vec3(vis.y);
    if(mode==4) return vec3(aperture);
    if(mode==8) debugLight=fallback*sum;
    if(mode==9) debugLight=sky*sum;
    if(mode==10) debugLight=indirect*sum;
    if(mode==15) return vec3(coverage);
    if(mode>0) return clamp(debugLight*(exp2(option(19))/sum),0.0,65504.0);
    return clamp(source-loss+indirect,0.0,65504.0);
}
#endif
