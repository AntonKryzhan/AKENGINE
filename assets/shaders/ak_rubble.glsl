vec4 product(vec4 a,vec4 b) { return vec4(a.w*b.xyz+b.w*a.xyz+cross(a.xyz,b.xyz),a.w*b.w-dot(a.xyz,b.xyz)); }
// A tile contains one 32-bit bitset for each group of 32 primitives.
// Clamp at the outer tiles so debris leaving the grid still collides.
ivec2 rubbleTile(vec2 p) { return clamp(ivec2(floor(p/3.0))+ivec2(16),ivec2(0),ivec2(31)); }
uint rubbleCell(ivec2 t) { return uint(t.y*32+t.x); }

float rubbleBox(vec3 p,vec3 d,vec3 h,out vec3 n) {
    vec3 inv=1.0/mix(vec3(1e-9),d,greaterThan(abs(d),vec3(1e-9)));
    vec3 a=(-h-p)*inv, b=(h-p)*inv;
    vec3 nearT=min(a,b),farT=max(a,b);
    float enter=max(nearT.x,max(nearT.y,nearT.z)), leave=min(farT.x,min(farT.y,farT.z));
    if(leave<max(0.,enter) || enter>1.) return 2.;
    // Inside the radius-expanded hull, only suppress motion into the nearest face.
    vec3 v=enter<0. ? abs(p)-h : nearT;
    vec3 axis=v.x>v.y && v.x>v.z ? vec3(1,0,0) : (v.y>v.z ? vec3(0,1,0) : vec3(0,0,1));
    n=axis*(enter<0. ? sign(p) : -sign(d));
    return dot(d,n)<-1e-9 ? max(enter,0.) : 2.;
}

float rubbleCapsule(vec3 p,vec3 d,float r,float halfY,out vec3 n) {
    // Cylinder and both spherical caps, in the local Y frame.
    float best=2.;
    for(int i=-1;i<=1;++i) {
        vec3 a=p-vec3(0,float(i)*halfY,0), v=d;
        if(i==0) { a.y=0.; v.y=0.; }
        float aa=dot(v,v),b=dot(a,v),c=dot(a,a)-r*r;
        float disc=b*b-aa*c;
        if(disc<0. || b>=0. || aa<1e-15) continue;
        float t=max(0.,(-b-sqrt(disc))/aa);
        if(t>=best || t>1.) continue;
        float y=p.y+t*d.y;
        if((i==0 && abs(y)>halfY) || (i!=0 && float(i)*y<halfY)) continue;
        vec3 normal=a+v*t;
        if(dot(normal,normal)>1e-14) { n=normalize(normal); best=t; }
    }
    return best;
}

// Swept sphere vs. oriented fragments or character capsules. Positions are
// relative to the pool anchor, independent of the current view and origin.
// The receiver is invocation-private. Only detached members have a nonzero id.
uint receiver=0u;
uint reactionBase(uint head) { return data[1]+data[head+7u]-4096u; }
void returnImpulse(uint head,vec3 contact,vec3 size,vec3 before,vec3 after,uint pattern) {
    if(receiver==0u) return;
    uint member=data[receiver+7u]>>8;
    if(member==0u || member>512u) return;
    uint style=pattern&127u;
    float density=(style==2u || style==7u)?610.:((style==3u || style==8u)?4650.:2180.);
    float mass=4.3*density*size.x*size.y*size.z;
    vec3 j=mass*(before-after);
    if(dot(j,j)<.000001) return;
    vec3 moment=cross(contact-read4(receiver).xyz,j);
    uint at=reactionBase(head)+8u*(member-1u);
    for(uint i=0u;i<3u;i++) {
        atomicAdd(data[at+i],uint(int(round(clamp(j[i],-12000.,12000.)*256.))));
        atomicAdd(data[at+4u+i],uint(int(round(clamp(moment[i],-12000.,12000.)*256.))));
    }
}
float rubbleSweep(uint head,vec3 p,vec3 d,float r,uint skip,out vec3 normal,out vec3 surfaceV) {
    uint root=data[1], width=data[head+2], boxes=root+data[head+5], grid=root+data[head+6];
    float best=2.;
    normal=vec3(0); surfaceV=vec3(0); receiver=0u;
    ivec2 lo=rubbleTile(min(p.xz,p.xz+d.xz)-r),hi=rubbleTile(max(p.xz,p.xz+d.xz)+r);
    for(int z=lo.y;z<=hi.y;z++) for(int x=lo.x;x<=hi.x;x++) {
        uint cell=grid+rubbleCell(ivec2(x,z))*width;
        for(uint j=0u;j<width;++j) {
            uint candidates=data[cell+j];
            while(candidates!=0u) {
                uint k=boxes+16u*(32u*j+uint(findLSB(candidates)));
                candidates&=candidates-1u;
                if(data[k+3]==skip) continue;
                vec4 q=read4(k+8u),inv=vec4(-q.xyz,q.w);
                vec3 halfSize=read4(k+4u).xyz, center=read4(k).xyz;
                vec3 local=rotateQ(inv,p-center), delta=rotateQ(inv,d), n;
                uint kind=data[k+7u]&255u;
                float t;
                if(kind==0u || kind==3u) t=rubbleCapsule(local,delta,halfSize.x+r,halfSize.y,n);
                else t=rubbleBox(local,delta,halfSize+r,n);
                if(t<best) {
                    best=t; receiver=k;
                    normal=rotateQ(q,n);
                    surfaceV=read4(k+12u).xyz;
                }
            }
        }
    }
    return best;
}

// A sleeping solid keeps exactly the same render record, in world coordinates.
// Append once, then recycle the oldest slot only when memory is full.
const uint archiveSize=16384u;
uint sleeps(uint head) { return data[1]+data[head+14u]; }
uint sleepSlot(uint head,uint id) { return sleeps(head)+4u+20u*id; }
uint rubbleGroup(uint head,uint source) {
    if(source>=data[head+23u]) return 0u;
    return data[data[1]+data[head+15u]+source];
}
float supportRadius(vec3 size) { return clamp(.78*min(size.x,min(size.y,size.z)),.001,.37); }
void rubbleSleep(uint head,vec3 p,vec4 q,vec3 size,vec3 tint,uint source,uint pattern,vec3 velocity,bool moving) {
    uint slot=atomicAdd(data[sleeps(head)],1u)&(archiveSize-1u);
    uint a=sleepSlot(head,slot);
    store3(a,p); data[a+3u]=moving ? 2u : 1u;
    store4(a+4u,q);
    store3(a+8u,size); data[a+11u]=pattern;
    store3(a+12u,tint); data[a+15u]=source;
    store3(a+16u,velocity); data[a+19u]=data[head+3u];
}

// Immutable broad phase shared across impact islands. The per-step reaction
// is kept separate so no invocation samples a neighbour being integrated.
uint sphereGrid(uint h) { return data[1]+data[h+6u]+1024u*data[h+2u]; }
uint sphereBucket(ivec3 cell) {
    uvec3 v=uvec3(cell)*uvec3(73856093u,19349663u,83492791u);
    return (v.x^v.y^v.z)&8191u;
}
uint sphereAt(uint head,uint id) { return sphereGrid(head)+8192u+12u*id; }
float massProxy(vec3 h) { return max(1e-10,h.x*h.y*h.z); }
void binSolid(uint head,uint id,vec3 p,vec3 size,vec3 v) {
    uint at=sphereAt(head,id);
    float r=clamp(min(length(size)*.46,1.65*supportRadius(size)),.002,.24);
    store4(at,vec4(p,r));
    store4(at+4u,vec4(v,massProxy(size)));
    uint bin=sphereGrid(head)+sphereBucket(ivec3(floor(p*2.)));
    data[at+8u]=atomicExchange(data[bin],id+1u);
}
vec3 reaction(uint head,uint id) {
    uint k=sphereAt(head,id)+9u;
    return vec3(ivec3(data[k],data[k+1u],data[k+2u]))*(1./65536.);
}
// Sweep over the final substep. Transfer the equal and opposite change of
// momentum to the other body once. A cap bounds the cost of dense avalanches.
bool solidContacts(uint head,uint self,vec3 p,float radius,float mass,inout vec3 velocity,inout vec3 travel) {
    float r=min(radius,.24);
    vec3 lo=min(p,p+travel)-r-.24,hi=max(p,p+travel)+r+.24;
    ivec3 a=ivec3(floor(lo*2.)), b=min(a+ivec3(4),ivec3(floor(hi*2.)));
    vec3 correction=vec3(0), impulse=vec3(0);
    uint grid=sphereGrid(head), count=0u, budget=96u;
    for(int z=a.z;z<=b.z;z++) for(int y=a.y;y<=b.y;y++) for(int x=a.x;x<=b.x;x++) {
        ivec3 cell=ivec3(x,y,z);
        uint slot=data[grid+sphereBucket(cell)];
        while(slot!=0u && budget>0u) {
            --budget;
            uint id=slot-1u;
            uint k=grid+8192u+12u*id;
            slot=data[k+8u];
            if(id==self) continue;
            vec4 q=read4(k);
            if(any(notEqual(ivec3(floor(q.xyz*2.)),cell))) continue;
            vec4 body=read4(k+4u);
            vec3 d=p-q.xyz, rel=velocity-body.xyz;
            float reach=r+q.w;
            float t=clamp(-dot(d,rel)/max(dot(rel,rel),1e-8),0.,dt);
            vec3 nearest=d+t*rel;
            float gap=dot(nearest,nearest);
            if(gap>=reach*reach || dot(d,d)<1e-12) continue;
            vec3 n=normalize(d);
            float closing=max(0.,-dot(rel,n));
            float penetration=max(0.,reach-length(d));
            if(closing==0. && penetration<.0001) continue;
            float ratio=body.w/(mass+body.w);
            vec3 tangent=rel+n*closing;
            vec3 dv=ratio*(1.18*closing*n-tangent*min(.45,.42*closing/max(.01,length(tangent))));
            impulse+=dv;
            correction+=ratio*n*min(.055,.48*penetration);
            if(self==0xffffffffu || id>=data[head]) {
                ivec3 kick=ivec3(round(clamp(-dv*(mass/body.w),vec3(-12),vec3(12))*65536.));
                for(uint i=0u;i<3u;i++) atomicAdd(data[k+9u+i],uint(kick[i]));
            }
            ++count;
        }
    }
    if(count==0u) return false;
    float scale=1./float(count);
    velocity+=impulse*scale;
    travel=velocity*dt+correction*scale;
    return true;
}

void rubbleDraw(uint head,uint id,uint group,uint style,vec3 p,vec4 rotation,vec3 size,vec3 tint,bool archived) {
    uint root=data[1];
    vec4 view=read4(head+24u), clip=read4(head+28u);
    vec3 center=rotateQ(view,p-read4(head+20u).xyz);
    float extent=length(size);
    if(center.z+extent<=clip.z || center.z-extent>clip.w ||
        any(greaterThan(abs(center.xy),max(0.,center.z)*clip.xy+extent*2.)) || extent<center.z*.00022) return;
    uint command=root+data[head+10u]+group*16u+(archived?8u:0u);
    uint slot=atomicAdd(data[command+1u],1u);
    if(slot==0u) data[command+6u]=1u;
    uint at=root+data[head+12u]+16u*id;
    uint list=data[command+5u];
    data[root+list+slot]=at-root;
    store4(at,product(view,rotation)); store3(at+4u,center); data[at+7u]=style;
    store3(at+8u,size);
    if(group!=0u) tint=mix(vec3(.74),tint,.39);
    data[at+11u]=0xfffffffeu; store3(at+12u,tint); data[at+15u]=0u;
}
