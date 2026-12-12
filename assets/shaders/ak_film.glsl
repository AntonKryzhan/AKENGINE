layout(std430,set=1,binding=4) readonly buffer FilmData { uint data[]; };
uint filmWord(uint i) { return data[data[1]+data[data[1]+6324u]+i]; }
float setting(uint i) { return uintBitsToFloat(filmWord(i)); }
vec4 filmVec(uint i) { return vec4(setting(i),setting(i+1u),setting(i+2u),setting(i+3u)); }

vec3 filmGrade(vec3 c) {
    uint n=filmWord(18u);
    float strength=setting(5u);
    if(n<2u || strength<=0.0) return c;
    vec3 lo=filmVec(20u).xyz, hi=filmVec(24u).xyz;
    vec3 p=clamp((c-lo)/(hi-lo),0.0,1.0)*float(n-1u);
    uvec3 base=uvec3(p);
    vec3 sum=vec3(0);
    uint table=28u+8u*filmWord(19u);
    for(uint i=0u;i<8u;++i) {
        uvec3 q=base+uvec3(i&1u,(i>>1u)&1u,i>>2u);
        if(any(greaterThanEqual(q,uvec3(n)))) continue;
        vec3 w=1.0-abs(p-vec3(q));
        sum+=filmVec(table+4u*(q.x+n*(q.y+n*q.z))).rgb*(w.x*w.y*w.z);
    }
    return clamp(mix(c,sum,strength),0.0,1.0);
}
