#version 450
layout(set=0,binding=0) uniform sampler2D scene;
layout(set=0,binding=1) uniform usampler2D objects;
layout(set=0,binding=2,std430) readonly buffer Canvas { uint pixels[]; };
layout(push_constant) uniform View {
    ivec4 viewport;
    uvec4 canvas; // width, height, selection, sRGB attachment
    vec4 origin; // w = grid spacing, zero hides grid
    vec4 right;  // w = tangent of vertical half field of view
    vec4 up;     // w = near
    vec4 front;  // w = grid far
    uvec4 outputSize;
} pc;
layout(location=0) out vec4 result;

vec3 linearRGB(vec3 c) {
    return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThanEqual(c,vec3(0.04045)));
}
vec3 srgb(vec3 c) {
    return mix(1.055*pow(c,vec3(1.0/2.4))-0.055,c*12.92,lessThanEqual(c,vec3(0.0031308)));
}
uint objectAt(ivec2 p) {
    ivec2 size = textureSize(objects,0);
    return texelFetch(objects,((2*p+1)*size)/(2*pc.viewport.zw),0).r;
}
float border(ivec2 p,uint id) {
    if (p.x==0 || p.y==0 || p.x+1==pc.viewport.z || p.y+1==pc.viewport.w) return 1.0;
    float e=float(objectAt(p+ivec2(1,0))==id), w=float(objectAt(p-ivec2(1,0))==id);
    float s=float(objectAt(p+ivec2(0,1))==id), n=float(objectAt(p-ivec2(0,1))==id);
    if (e+w+s+n==4.0) return 0.0;
    // The ID overlay bypasses FSR. Reject isolated dots and tiny holes,
    // keeping a one-pixel contour on coherent edges and narrow strokes.
    float ne=float(objectAt(p+ivec2(1,-1))==id), nw=float(objectAt(p+ivec2(-1,-1))==id);
    float se=float(objectAt(p+ivec2(1,1))==id), sw=float(objectAt(p+ivec2(-1,1))==id);
    vec2 gradient=2.0*vec2(e-w,s-n)+vec2(ne+se-nw-sw,sw+se-nw-ne);
    float stroke=(e+w+n+s+ne+nw+se+sw==2.0) ? max(max(e*w,n*s),max(ne*sw,nw*se)) : 0.0;
    return max(0.65*stroke,smoothstep(2.5,4.0,length(gradient)));
}
vec2 edge(vec2 p,float stepSize) {
    return abs(p-floor(p/stepSize+0.5)*stepSize);
}
vec3 grid(ivec2 p,vec3 base) {
    float h = float(pc.viewport.w), spacing = pc.origin.w;
    float fy = (1.0-(float(p.y)+0.5)*2.0/h)*pc.right.w;
    vec3 ray = pc.front.xyz+pc.up.xyz*fy;
    if (abs(ray.y)<1e-5 || abs(pc.origin.y)<1e-5) return base;
    float depth = -pc.origin.y/ray.y;
    if (depth<pc.up.w || depth>pc.front.w) return base;
    float dx = depth*2.0*pc.right.w/h;
    float dy = min(dx/abs(ray.y),spacing*0.2);
    float fade = clamp((spacing*0.18-dy)/(spacing*0.14),0.0,1.0);
    if (fade==0.0) return base;
    vec2 pos = pc.origin.xz+ray.xz*depth+pc.right.xz*dx*(float(p.x)+0.5-float(pc.viewport.z)*0.5);
    vec2 width = 0.55*(abs(pc.right.xz)*dx+abs(pc.right.zx)*dy);
    vec2 d = edge(pos,spacing)/width;
    float alpha = fade*clamp(1.0-0.5*min(d.x,d.y),0.0,1.0);
    vec3 ink = vec3(48,68,90);
    if (abs(pos.x)<=width.x*2.0) ink=vec3(56,111,169);
    else if (abs(pos.y)<=width.y*2.0) ink=vec3(153,83,99);
    else if (any(lessThanEqual(edge(pos,4.0*spacing),width*2.0))) ink=vec3(56,73,90);
    return mix(base,ink/255.0,alpha);
}
void main() {
    ivec2 pixel = min(ivec2(pc.canvas.xy)-1,ivec2(gl_FragCoord.xy*vec2(pc.canvas.xy)/vec2(pc.outputSize.xy)));
    vec4 ui = vec4(0.0);
    if (pc.outputSize.z==0u) ui = unpackUnorm4x8(pixels[pixel.y*pc.canvas.x+pixel.x]).bgra;
    ivec2 p = pixel-pc.viewport.xy;
    vec3 rgb = ui.rgb;
    if (ui.a<1.0 && all(greaterThanEqual(p,ivec2(0))) && all(lessThan(p,pc.viewport.zw))) {
        ivec2 src = ((2*p+1)*textureSize(scene,0))/(2*pc.viewport.zw);
        vec3 base = texelFetch(scene,src,0).rgb;
        if (pc.canvas.w!=0u && ui.a==0.0 && pc.canvas.z==0u && pc.origin.w==0.0) {
            result=vec4(base,1.0);
            return;
        }
        base = srgb(base);
        if (pc.canvas.z!=0u || pc.origin.w!=0.0) {
            uint id = objectAt(p);
            if (id==0u && pc.origin.w>0.0) base=grid(p,base);
            else if (id!=0u && id==pc.canvas.z) base=mix(base,vec3(102,246,210)/255.0,border(p,id));
        }
        rgb = mix(base,ui.rgb,ui.a);
    }
    result=vec4(pc.canvas.w!=0u ? linearRGB(rgb) : rgb,1.0);
}
