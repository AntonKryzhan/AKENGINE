#version 450
#extension GL_GOOGLE_include_directive : require
#define AK_DRAW_OWNER
#define AK_SURFACE_TEXTURE
#include "ak_surface.glsl"

// The light target is idle before shading. It doubles as an exact, transient
// visibility buffer. Coverage must match the rigid G-buffer path including
// UV transforms, mip bias, streamed pages, jitter and both depth directions.
layout(location=1) in vec2 texcoord;
layout(location=3) flat in float motionKey;
layout(location=0) out vec4 visible;

void main() {
#ifdef AK_VIRTUAL
    vec4 texel=akSampleDiffuse(texcoord);
#else
    vec4 texel=texture(diffuseMap,akSurfaceUV(texcoord),0.);
#endif
    if(texel.a<.5) discard;
    visible=vec4(float(surface.pages.w),motionKey,0.,0.);
}
