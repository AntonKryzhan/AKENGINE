// std430. Two 64-byte reservoirs and five vec4s per receiver.
// The spatial gather never writes the temporal candidates that its neighbours read.
struct GiPath {
    vec3 p; uint n;
    vec4 hit;                 // point or sky direction, reservoir normalisation
    vec3 radiance; uint normal;
    uvec4 meta;               // receiver id, proposal count, hit kind, reprojection + 1
};
struct GiCell {
    GiPath current;
    GiPath previous;
    vec4 history;
    vec4 moments;
    vec4 ping;
    vec4 pong;
    vec4 nextMoments;
};
layout(std430,set=0,binding=10)
#ifndef AK_GI_COMPUTE
readonly
#endif
buffer GiStorage { uvec4 giHeader; GiCell giData[]; };

// Keep rigid IDs intact. A leaf's low bits carry thickness, not identity.
// Distinguish canopy, bark, meadow and impostors without another attachment.
uint giKey(float key) {
    return floatBitsToUint(key<=-4. && key> -8. ? -4. : key);
}
bool giPlant(uint key) { return (key & 0x80000000u)!=0u; }
bool giCompatible(uint a,uint b) { return !giPlant(a|b) || a==b; }

vec3 giNormal(uint packedNormal) { return decodeNormal(unpackSnorm2x16(packedNormal)); }
float giLuma(vec3 x) { return dot(x,vec3(.2126,.7152,.0722)); }
bool giInside(ivec2 p,ivec2 extent) {
    return all(greaterThanEqual(p,ivec2(0))) && all(lessThan(p,extent));
}
int giIndex(ivec2 p,ivec2 extent) { return p.y*extent.x+p.x; }
float giSurfaceWeight(vec3 p,vec3 n,vec3 q,vec3 m,float footprint) {
    float cosine=dot(n,m);
    if (cosine<.72) return 0.0;
    vec3 delta=q-p;
    float dz=max(abs(dot(n,delta)),abs(dot(m,delta)));
    float tolerance=max(.001,footprint*.6);
    return pow(max(cosine,0.0),24.0)*exp2(-2.0*dz/tolerance);
}

#ifndef AK_GI_COMPUTE
vec4 giUpsample(ivec2 pixel,vec3 p,vec3 n,float kind) {
    uint key=giKey(kind);
    ivec2 extent=ivec2(giHeader.xy);
    vec2 g=(vec2(pixel)+.5)*camera.dimensions.xy*vec2(extent)-.5;
    vec2 f=fract(g);
    if (dot(n,p)>0.0) n=-n;
    float width=2.0*p.z/(camera.projection.y*float(extent.y));
    vec4 sum=vec4(0);
    for (int i=0;i<4;i++) {
        ivec2 o=ivec2(i&1,i>>1);
        ivec2 q=ivec2(floor(g))+o;
        if (!giInside(q,extent)) continue;
        int j=giIndex(q,extent);
        vec3 a=giData[j].current.p;
        if (a.z<=0.0 || !giCompatible(key,giData[j].current.meta.x)) continue;
        vec2 delta=mix(1.0-f,f,vec2(o));
        float w=delta.x*delta.y*giSurfaceWeight(p,n,a,giNormal(giData[j].current.n),width);
        sum+=w*vec4(giData[j].ping.rgb,1.0);
    }
    // Partial replacement on changing cutouts. Preserve the fine baked
    // sky/cavity term when only a fraction of the footprint matches.
    float confidence=smoothstep(.015,.42,sum.w);
    if (giPlant(key)) confidence*=kind==-3. ? .64 : .72;
    return vec4(sum.rgb/max(sum.w,1.e-6),confidence);
}
#endif
