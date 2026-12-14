// Eight neighboring azimuths share one table, directly after the instance
// tile headers. Coverage, view rotation and depth parallax also apply to IDs.
#ifdef AK_PINE_VERTEX
vec2 akPineFace(uint at,inout vec3 p) {
    vec4 q=vec4(instanceVector(at),uintBitsToFloat(data[at+3u]));
    vec3 scale=abs(instanceVector(at+8u));
    vec3 eye=rotateInstance(vec4(-q.xyz,q.w),-instanceVector(at+4u))/max(scale,vec3(.00001));
    vec2 dir=eye.xz/max(length(eye.xz),.00001);
    p.xz=p.x*vec2(-dir.y,dir.x);
    float turn=atan(dir.x,-dir.y)*1.273239545;
    return vec2(mod(turn,8.0),clamp((eye.y-2.44)/max(length(eye.xz),.001),-.65,.65));
}
#else
uint akPineRead(uint frame,vec2 uv) {
    uvec2 cell=uvec2(clamp(uv*vec2(24,40),vec2(0),vec2(23,39)));
    uint base=akWord(3u)+akWord(0u)*16u;
    return akWord(base+(frame&7u)*960u+cell.y*24u+cell.x);
}
vec4 akPineTexel(uint frame,vec2 uv,float pitch) {
    uint bits=akPineRead(frame,uv);
    if (bits==0u) return vec4(0);
    float depth=(float(bits>>24)-128.0)/79.0;
    vec2 shifted=uv+vec2(0,pitch*depth/5.44);
    if (shifted.y>0.0 && shifted.y<1.0) {
        uint next=akPineRead(frame,shifted);
        if (next!=0u) bits=next;
    }
    return vec4((vec2(bits&255u,(bits>>8)&255u)-127.0)/127.0,float((bits>>16)&255u)/255.0,1.0);
}
vec3 akPineResolve(vec2 texcoord,vec2 frame) {
    vec2 uv=texcoord-vec2(2,0);
    uint index=uint(frame.x);
    vec4 sample0=akPineTexel(index,uv,frame.y);
    vec4 sample1=akPineTexel(index+1u,uv,frame.y);
    vec4 value=mix(sample0,sample1,smoothstep(.15,.85,fract(frame.x)));
    if (value.w<.5) discard;
    return value.xyz/value.w;
}
#endif
