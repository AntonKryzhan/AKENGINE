#version 450
layout(set=0,binding=2,std430) readonly buffer Canvas { uint pixels[]; };
layout(push_constant) uniform View {
    ivec4 viewport;
    uvec4 canvas;
    vec4 origin, right, up, front;
    uvec4 outputSize;
} pc;
layout(location=0) flat in uvec4 paint;
layout(location=1) in vec2 local;
layout(location=0) out vec4 result;

vec3 linearRGB(vec3 c) {
    return mix(pow((c+0.055)/1.055,vec3(2.4)),c/12.92,lessThanEqual(c,vec3(0.04045)));
}

void main() {
    uvec2 size = uvec2(paint.y & 65535u,paint.y >> 16);
    uvec2 d = min(uvec2(max(local,vec2(0.0))),size-1u);
    uint atlas = pc.outputSize.z;
    vec4 c = unpackUnorm4x8(paint.z).bgra;
    if ((paint.w & 0x80000000u) != 0u) {
        uint at = atlas+(paint.w & 0x7fffffffu)+d.y*size.x+d.x;
        c = unpackUnorm4x8(pixels[at]).bgra;
    } else if ((paint.w & 0x40000000u) != 0u) {
        vec4 segment = vec4((uvec4(paint.w) >> uvec4(0,5,10,15)) & 31u);
        vec2 p = vec2(d)-segment.xy;
        vec2 v = segment.zw-segment.xy;
        float t = clamp(dot(p,v)/max(dot(v,v),1.0),0.0,1.0);
        c.a = clamp(1.28-length(p-t*v),0.0,1.0);
    } else if (paint.w != 0u) {
        uint at = (paint.w-1u)+d.y*(paint.z >> 24)+d.x;
        c.a = float((pixels[atlas+at/4u] >> (8u*(at%4u))) & 255u)/255.0;
    }
    if (pc.canvas.w!=0u) c.rgb = linearRGB(c.rgb);
    result = vec4(c.rgb*c.a,c.a);
}
