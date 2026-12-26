// Unit directions are encoded on an octahedron with Y as the polar axis.
vec2 akOctFold(vec2 p) {
    return (1.0-abs(p.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(p,vec2(0)));
}
vec3 akOctDirection(vec2 frame) {
    vec2 xz=frame*.25-1.0;
    float y=1.0-abs(xz.x)-abs(xz.y);
    if (y<0.0) xz=akOctFold(xz);
    return normalize(vec3(xz.x,y,xz.y));
}
mat3 akOctBasis(vec3 dir) {
    vec3 r=dot(dir.xz,dir.xz)<1e-8 ? vec3(1,0,0) : normalize(vec3(-dir.z,0,dir.x));
    return mat3(r,cross(r,dir),dir);
}
#ifdef AK_PINE_VERTEX
vec2 akPineFace(uint at,inout vec3 p,inout vec3 n,uint tree) {
    vec4 q=vec4(instanceVector(at),uintBitsToFloat(data[at+3u]));
    vec3 scale=abs(instanceVector(at+8u));
    vec3 center=tree==0u ? vec3(0,2.44,0) : instanceVector(data[1]+tree+4u);
    vec3 dir=normalize(rotateInstance(vec4(-q.xyz,q.w),-instanceVector(at+4u))/max(scale,vec3(.00001))-center);
    mat3 basis=akOctBasis(dir);
    p=center+basis*vec3(p.x,tree==0u ? p.y-center.y : p.y,0);
    n=basis[1];
    vec2 o=dir.xz/dot(abs(dir),vec3(1));
    return clamp((dir.y<0.0 ? akOctFold(o) : o)*4.0+4.0,vec2(0),vec2(8));
}
#else
// BC3 carries tint and coverage/depth. BC5 stores tangent-space normal XY.
float akBC4(uint at,uint i) {
    uint lo=akWord(at),hi=akWord(at+1u);
    uint bit=i*3u;
    uint k=bit<16u ? ((lo>>16u)|(hi<<16u))>>bit : hi>>(bit-16u);
    k&=7u;
    float a=float(lo&255u),b=float((lo>>8u)&255u);
    if(k==0u) return a;
    if(k==1u) return b;
    if(a<=b && k>5u) return k==6u ? 0.0 : 255.0;
    return mix(a,b,float(k-1u)/(a>b ? 7.0 : 5.0));
}
vec3 ak565(uint c) {
    return vec3((uvec3(c)>>uvec3(11,5,0))&uvec3(31,63,31))/vec3(31,63,31);
}
vec4 akPineRead(uint frame,vec2 uv,uint atlas,out vec3 rgb) {
    rgb=vec3(0);
    if (any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1)))) return vec4(0);
    uvec2 cell=uvec2(uv*48.0);
    uint base=akWord(3u)+akWord(0u)*16u;
    uint words=akWord(base);
    base++;
    if(atlas!=0u) { base=atlas; words=93312u; }
    if(words==93312u) {
        uint at=base+(frame*144u+cell.y/4u*12u+cell.x/4u)*8u;
        uint i=(cell.y%4u)*4u+cell.x%4u;
        float depth=akBC4(at,i);
        if(depth==0.) return vec4(0);
        uint c=akWord(at+2u),k=(akWord(at+3u)>>(2u*i))&3u;
        if(atlas!=0u) {
            vec3 a=ak565(c),b=ak565(c>>16u);
            rgb=k==0u ? a : (k==1u ? b : mix(a,b,float(k-1u)/3.));
            rgb=mix(rgb/12.92,pow((rgb+.055)/1.055,vec3(2.4)),greaterThan(rgb,vec3(.04045)));
        }
        vec2 t=vec2((c>>5u)&63u,(c>>21u)&63u)/63.;
        float tint=k==0u ? t.x : (k==1u ? t.y : mix(t.x,t.y,float(k-1u)/3.));
        return vec4((vec2(akBC4(at+4u,i),akBC4(at+6u,i))-127.)/127.,tint,depth);
    }
    uint bits=akWord(base+frame*2304u+cell.y*48u+cell.x);
    if (bits==0u) return vec4(0);
    return vec4((vec2(bits&255u,(bits>>8)&255u)-127.0)/127.0,float((bits>>16)&255u)/255.0,float(bits>>24));
}
vec4 akPineTexel(vec2 tile,vec3 origin,mat3 eye,uint atlas,out vec3 rgb) {
    mat3 basis=akOctBasis(akOctDirection(tile));
    vec3 p=transpose(basis)*origin;
    vec3 ray=transpose(basis)*eye[2];
    uint index=uint(tile.y)*9u+uint(tile.x);
    vec2 uv=p.xy/5.76+.5;
    vec4 v=akPineRead(index,uv,atlas,rgb);
    if (v.w==0.0) return vec4(0);
    float travel=((v.w-128.0)/44.0-p.z)/max(ray.z,.05);
    vec3 corrected;
    vec4 second=akPineRead(index,uv+travel*ray.xy/5.76,atlas,corrected);
    if (second.w!=0.0) { v=second; rgb=corrected; }
    vec3 n=transpose(eye)*basis*vec3(v.xy,sqrt(max(.001,1.0-dot(v.xy,v.xy))));
    return vec4(n.xy,v.z,1);
}
vec3 akPineResolve(vec2 texcoord,vec2 frame,uint atlas,out vec3 rgb) {
    mat3 eye=akOctBasis(akOctDirection(frame));
    vec3 p=eye*vec3((texcoord-vec2(2.5,.5))*5.76,0);
    vec2 f=min(floor(frame),vec2(7));
    vec2 t=frame-f;
    vec2 step_=t.x>=t.y ? vec2(1,0) : vec2(0,1);
    vec3 w=vec3(1.0-max(t.x,t.y),abs(t.x-t.y),min(t.x,t.y));
    vec3 a,b,c;
    vec4 v=akPineTexel(f,p,eye,atlas,a)*w.x+akPineTexel(f+step_,p,eye,atlas,b)*w.y+akPineTexel(f+1.0,p,eye,atlas,c)*w.z;
    rgb=(a*w.x+b*w.y+c*w.z)/max(.001,v.w);
    if (v.w<.47) discard;
    return v.xyz/v.w;
}
#endif
