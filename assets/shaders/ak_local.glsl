// Cluster masks are laid out by plane, so neighbouring fragments read
// neighbouring words. The tail beyond the grid budget stays exact.
struct AkLightCursor {
    uint cell;
    uint groups;
    uint row;
    uint blocks;
    uint pending;
    uint first;
    uint tail;
};

AkLightCursor akLightCursor(vec3 p) {
    uint groups=akWord(6330u);
    uint cell=0u;
    if (groups!=0u) {
        float nearZ=akFloat(6u);
        vec2 ndc=p.xy/(vec2(akFloat(4u),akFloat(5u))*max(p.z,1.e-8));
        uvec2 tile=uvec2(clamp((ndc+1.0)*vec2(16,12),vec2(0),vec2(31,23)));
        float scale=24.0/max(log2(akFloat(7u)/nearZ),.00001);
        uint sliceZ=uint(clamp(log2(max(p.z,nearZ)/nearZ)*scale,0.0,23.0));
        cell=akWord(6329u)+sliceZ*768u+tile.y*32u+tile.x;
    }
    return AkLightCursor(cell,groups,0u,0u,0u,0u,groups*32u);
}

bool akNextLight(inout AkLightCursor cur,out uint index) {
    uint rows=(cur.groups+31u)/32u;
    while (cur.pending==0u) {
        if (cur.blocks==0u) {
            if (cur.row>=rows) {
                index=cur.tail++;
                return index<lightHeader.x;
            }
            cur.blocks=akWord(cur.cell+18432u*cur.row++);
            if (cur.blocks==0u) continue;
        }
        uint group=(cur.row-1u)*32u+uint(findLSB(cur.blocks));
        cur.blocks&=cur.blocks-1u;
        cur.first=group*32u;
        cur.pending=akWord(cur.cell+18432u*(rows+group));
    }
    index=cur.first+uint(findLSB(cur.pending));
    cur.pending&=cur.pending-1u;
    return index<lightHeader.x;
}

AkLight akGetLight(uint i) {
    uint at=i*16u;
    return AkLight(akRead4(at),akRead4(at+4u),akRead4(at+8u),akRead4(at+12u));
}

float akIncident(AkLight light,vec3 p,out vec3 direction) {
    direction=-light.directionKind.xyz;
    if (light.directionKind.w==0.0) return 1.0;
    vec3 delta=light.positionRange.xyz-p;
    float d2=dot(delta,delta), r=light.positionRange.w;
    if (d2<=1.e-10 || d2>=r*r) return 0.0;
    float dist=sqrt(d2);
    direction=delta/dist;
    float fade=1.0-dist/r;
    float attenuation=fade*fade/(1.0+d2);
    if (light.directionKind.w==2.0) {
        float c=dot(light.directionKind.xyz,-direction);
        if (c<=light.cones.y) return 0.0;
        if (light.cones.x>light.cones.y)
            attenuation*=smoothstep(light.cones.y,light.cones.x,c);
    }
    return attenuation;
}

float akLocalVisibility(AkLight light,vec3 p,vec3 n,vec3 direction) {
    uint slot=uint(light.cones.z)-1u;
    uint at=lightHeader.y-4u+akWord(6328u)+slot*16u;
    vec3 v=p-light.positionRange.xyz;
    if (light.cones.w>1.0) {
        // The first face stores +X as its normal and +Y/+Z as its tangents.
        vec3 axis=vec3(dot(akRead4(at+8u).xyz,v),dot(akRead4(at).xyz,v),dot(akRead4(at+4u).xyz,v));
        vec3 m=abs(axis);
        uint face=m.x>=m.y && m.x>=m.z ? 0u : (m.y>=m.z ? 1u : 2u);
        if (axis[face]<0.0) face+=3u;
        at+=face*16u;
        slot+=face;
    }
    vec4 x=akRead4(at), y=akRead4(at+4u), z=akRead4(at+8u);
    float w=dot(z.xyz,v);
    if (w<=0.0) return 1.0;
    vec2 uv=128.0+128.0*x.w*vec2(dot(x.xyz,v),dot(y.xyz,v))/w;
    if (any(lessThan(uv,vec2(2.0))) || any(greaterThan(uv,vec2(254.0)))) return 1.0;
    ivec2 base=ivec2(int(slot&7u)*256,int(akWord(6331u))+int(slot>>3u)*256);
    float ref=z.w+y.w/w;
    if (ref<=0.0 || ref>=1.0) return 1.0;
#ifdef AK_FROXEL
    return step(ref-1.e-6,texelFetch(shadowAtlas,base+ivec2(uv),0).r);
#else
    // Derivative of projected depth on the receiver plane in texel units.
    float unit=-y.w/(128.0*x.w*w);
    float cosTheta=max(.12,dot(n,direction));
    vec2 slope=unit*vec2(dot(n,x.xyz),dot(n,y.xyz))*dot(z.xyz,-direction)/cosTheta;
    float bias=max(1.5e-7,unit*.24+.18*length(slope));
    vec2 center=floor(uv)+.5-uv;
    float sum=0.0;
    for (int j=-1;j<=1;j++) for (int i=-1;i<=1;i++) {
        vec2 delta=center+vec2(i,j);
        vec2 weight=min(vec2(1.0),1.5-abs(delta));
        float depth=texelFetch(shadowAtlas,base+ivec2(uv)+ivec2(i,j),0).r;
        sum+=weight.x*weight.y*step(ref+dot(delta,slope)-bias,depth);
    }
    return .25*sum;
#endif
}
