#version 450

layout(set = 0, binding = 0) uniform sampler2D hdrMap;
layout(location = 0) out vec4 displayColor;

void main() {
    vec3 hdr = texelFetch(hdrMap, ivec2(gl_FragCoord.xy), 0).rgb;
    float luminance = dot(hdr, vec3(0.2126, 0.7152, 0.0722));
    vec3 color = clamp(hdr / (1.0 + luminance), 0.0, 1.0);
#ifdef AK_SWAPCHAIN_UNORM
    vec3 low = 12.92 * color;
    vec3 high = 1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055;
    color = mix(high, low, lessThanEqual(color, vec3(0.0031308)));
#endif
    displayColor = vec4(color, 1.0);
}
