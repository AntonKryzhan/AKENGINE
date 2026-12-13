vec4 akDecalPixel(uint at) {
    vec4 t=unpackUnorm4x8(akWord(at));
    t.rgb=mix(pow((t.rgb+0.055)/1.055,vec3(2.4)),t.rgb/12.92,lessThanEqual(t.rgb,vec3(0.04045)))*t.a;
    return t;
}
vec4 akDecalSample(uint at, uvec2 size, vec2 uv) {
    vec2 p=clamp(uv*vec2(size)-0.5,vec2(0),vec2(size-1u));
    uvec2 a=uvec2(p), b=min(a+1u,size-1u);
    vec2 f=fract(p);
    uint row=at+a.y*size.x, next=at+b.y*size.x;
    return mix(mix(akDecalPixel(row+a.x),akDecalPixel(row+b.x),f.x),
               mix(akDecalPixel(next+a.x),akDecalPixel(next+b.x),f.x),f.y);
}
void akDecals(vec3 position,inout AkSurfaceSample s,inout vec3 base) {
    uint table=akWord(6325u);
    if (table==0u) return;
    vec2 ndc=position.xy*vec2(surface.projection.x,-surface.projection.y)/position.z;
    uvec2 tile=uvec2(clamp((ndc+1.0)*vec2(8,4.5),vec2(0),vec2(15,8)));
    uint head=table+2u+(tile.y*16u+tile.x)*akWord(table);
    uint count=akWord(head), items=akWord(table+1u);
    for (uint i=0u;i<count;i++) {
        uint p=items+28u*akWord(head+1u+i);
        uint at=lightHeader.y-4u+p;
        vec4 center=akRead4(at), y=akRead4(at+8u);
        vec3 delta=position-center.xyz;
        if (abs(dot(delta,y.xyz))>center.w || dot(s.n,y.xyz)<y.w) continue;
        vec4 x=akRead4(at+4u), z=akRead4(at+12u);
        vec2 uv=vec2(dot(delta,x.xyz),dot(delta,z.xyz));
        float r=x.w==2.0 || x.w==3.0 ? length(uv) : max(abs(uv.x),abs(uv.y));
        if (x.w==3.0) r=abs(r-0.8)*5.0;
        if (r>=1.0) continue;
        vec4 tint=akRead4(at+16u), params=akRead4(at+20u);
        float a=tint.a*smoothstep(0.0,max(0.00001,z.w),1.0-r);
        uint image=akWord(p+23u);
        if (image!=0u) {
            vec4 t=akDecalSample(image,uvec2(akWord(p+24u),akWord(p+25u)),uv*vec2(0.5,-0.5)+0.5);
            if (t.a<0.00001) continue;
            tint.rgb*=t.rgb/t.a;
            a*=t.a;
        }
        base=mix(base,tint.rgb,a);
        s.emission=mix(s.emission,tint.rgb*params.x,a);
        s.roughness=mix(s.roughness,params.y,a);
        s.metallic=mix(s.metallic,params.z,a);
    }
}
