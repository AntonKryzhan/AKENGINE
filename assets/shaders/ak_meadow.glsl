// Tangent-space patches built from Studio grass tiles and flower projections.
// Height is fetched from the same triangle as ak_terrain_sample in simulation.
float meadowFloor(uint b, vec2 xz) {
    uint count=data[b];
    vec2 grid=clamp((xz-instanceVector(b+2u).xz)*uintBitsToFloat(data[b+1u]),vec2(0),vec2(float(count)-.0001));
    uvec2 cell=uvec2(grid);
    vec2 k=fract(grid);
    uint at=b+5u+cell.x+cell.y*(count+1u);
    vec2 a=uintBitsToFloat(uvec2(data[at],data[at+1u]));
    vec2 c=uintBitsToFloat(uvec2(data[at+count+1u],data[at+count+2u]));
    return uintBitsToFloat(data[b+3u])+(k.x+k.y<=1. ? a.x+dot(k,vec2(a.y,c.x)-a.xx) : c.y+dot(k-1.,vec2(c.x,a.y)-c.yy));
}

// The second painted layer (Sand) dries grass on coarse soil. Sample
// at the shared root so bent tips and the two edges of a card agree.
float meadowSand(uint b,vec2 xz) {
    uint count=data[b],stride=count+1u;
    vec2 uv=clamp((xz-instanceVector(b+2u).xz)*uintBitsToFloat(data[b+1u]),vec2(0),vec2(float(count)-.0001));
    uvec2 cell=uvec2(uv);
    uint i=b+5u+stride*stride+cell.x+stride*cell.y;
    vec4 w=vec4((uvec4(data[i],data[i+1],data[i+stride],data[i+stride+1])>>8u)&255u)/255.;
    vec2 k=fract(uv);
    return smoothstep(.235,.86,mix(mix(w.x,w.y,k.x),mix(w.z,w.w,k.x),k.y));
}

void meadowTransform(uint at,uint row,uint vertex,inout vec3 p,inout vec3 n,inout vec3 tint,out vec2 kind) {
    uint h=data[1];
    vec4 toWorld=jointColumn(h+6292u),toView=toWorld*vec4(-1,-1,-1,1);
    vec3 eye=instanceVector(h+6296u);
    float t=uintBitsToFloat(data[h+6299u]);
    vec4 rot=jointColumn(at);
    vec4 attr=unpackUnorm4x8(data[row+25u+vertex*2u]);
    bool blade=attr.w<.08;
    bool flower=attr.w>.58 && attr.w<.87;
    bool reed=attr.w>.87;
    vec2 offset=(attr.xy*255.-128.)*.007;
    vec3 root=rotateInstance(toWorld,instanceVector(at+4u)+rotateInstance(rot,vec3(p.x-offset.x,0,p.z-offset.y)))+eye;
    root.y=meadowFloor(h+data[row+13u],root.xz);
    vec2 delta=root.xz-eye.xz;
    float dist=length(delta);
    float mask=sin(root.x*.91+sin(root.z*.53)*1.4)+sin(root.z*1.12-root.x*.34)+.48*sin(dot(root.xz,vec2(2.94,1.04)));
    float drift=.5+.5*sin(root.x*.22+root.z*.26+sin(root.x*.9)+mask*.48);
    float size=clamp(.92+.115*mask+.20*drift,.57,1.24);
    float distant=smoothstep(38.,125.,dist);
    float patchScale=.5+.5*sin(root.x*.145+root.z*.065+.7*sin(root.z*.23));
    size*=mix(1.,.85+.205*patchScale,distant);
    float sand=meadowSand(h+data[row+13u],root.xz);
    float bank=reed ? smoothstep(-.4,.08,root.y)*(1.-smoothstep(.17,.8,root.y)) : smoothstep(.08,.72,root.y);
    size*=bank;
    if(reed) size*=smoothstep(-.21,.38,mask+.69*sin(dot(root.xz,vec2(.73,.41))))*(1.-smoothstep(139.,192.,dist));
    if(flower) size*=(1.-smoothstep(.18,.75,sand))*smoothstep(-.32,.42,mask+.62*sin(root.z*2.7+root.x*.31));
    if(blade) {
        // LODs 0 and 1 share a deterministic, sparse subset of the same blades.
        size*=attr.w>.02 ? 1.-smoothstep(17.+3.*drift,29.75,dist) :
                           1.-smoothstep(7.5+1.6*drift,12.5,dist);
    } else if(!reed) {
        size*=1.-smoothstep(173.+drift*13.,225.,dist);
    }
    kind=vec2(blade ? -4. : -3.,flower ? 1. : float(reed)*.25);
    if(size<.018) {
        p=rotateInstance(toView,root-eye-vec3(0,.5,0));
        n=vec3(0.,1.,0.);
        return;
    }
    float height=p.y*size*abs(instanceVector(at+8u).y);
    float bend=attr.z*attr.z;
    vec2 lateral=rotateInstance(toWorld,rotateInstance(rot,vec3(offset.x,0,offset.y))).xz;
    if(!blade) {
        vec2 face=vec2(delta.y,-delta.x)/max(.001,dist);
        vec2 side=face*length(offset)*sign(offset.x);
        // Fold a camera-facing tuft continuously through edge-on views.
        // sign() alone jumps by twice the authored horizontal contribution.
        float alignment=dot(lateral,side)/max(1.e-7,dot(offset,offset));
        float facing=clamp(alignment*4.,-1.,1.);
        lateral=mix(lateral*facing,side,.74)*clamp(size+.25,0.,1.15);
        // Wide swards must touch the slope at both ends. Keep each pair
        // of top and bottom vertices on the same bent axis.
        if(!flower && !reed && dot(offset,offset)>.082) {
            root.y=meadowFloor(h+data[row+13u],root.xz+lateral);
        }
    }
    float gust=sin(dot(root.xz,vec2(1.13,.53))-t*1.85+1.40*drift)+.43*sin(root.z*.69+t*2.65);
    vec2 sway=vec2(.029+.041*gust,.012*sin(t*2.14+mask))*(reed ? 1.9:1.)*size*bend;
    vec3 pos=root+vec3(lateral.x+sway.x,height-.021,lateral.y+sway.y);
    
    p=rotateInstance(toView,pos-eye);
    vec3 up=normalize(vec3(.13*sin(3.*root.x+mask),1.,.16*cos(root.y+2.*root.z)));
    n=rotateInstance(toView,up);
    float dry=clamp(.32+.26*sin(.27*root.x+root.z*.2+mask*.53)+.15*mask+.20*patchScale,0.,1.);
    vec3 color=mix(vec3(.74,.985,.6),vec3(1.365,1.12,.89),dry);
    color=mix(color,vec3(1.95,1.105,.72)*(.90+.23*dry),sand);
    float gradient=mix(mix(.51,1.10,sqrt(attr.z)),mix(.87,1.,attr.z),smoothstep(16.,79.,dist));
    tint*=mix(color,vec3(1.),float(flower))*(.94+.12*drift)*gradient;

}
