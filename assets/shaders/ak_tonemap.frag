#version 450

layout(set = 0, binding = 0) uniform sampler2D hdrMap;
layout(location = 0) out vec4 displayColor;

void main() {
    vec3 hdr = texelFetch(hdrMap, ivec2(gl_FragCoord.xy), 0).rgb;
    float luminance = dot(hdr, vec3(0.2126, 0.7152, 0.0722));
    displayColor = vec4(clamp(hdr / (1.0 + luminance), 0.0, 1.0), 1.0);
}
