#version 450

layout(set = 0, binding = 0) uniform sampler2D atlas;
layout(push_constant) uniform OutputFormat { uint unorm; } target;
layout(location = 0) in vec4 modulation;
layout(location = 1) in vec2 atlasPixel;
layout(location = 0) out vec4 color;

void main() {
    ivec2 pixel = clamp(ivec2(floor(atlasPixel)), ivec2(0), textureSize(atlas, 0) - 1);
    if (atlasPixel.x < 0.0) {
        vec2 d = (atlasPixel + vec2(1.5,-0.5)) * 2.0;
        float falloff = max(0.0,1.0-dot(d,d));
        color = modulation * (falloff * falloff);
    } else {
        color = texelFetch(atlas, pixel, 0) * modulation;
    }
    color.a = abs(color.a);
    if (target.unorm != 0 && color.a > 0.0) {
        vec3 rgb = clamp(color.rgb / color.a, 0.0, 1.0);
        vec3 high = 1.055 * pow(rgb, vec3(1.0 / 2.4)) - 0.055;
        color.rgb = mix(high, rgb * 12.92, lessThanEqual(rgb, vec3(0.0031308))) * color.a;
    }
    if (modulation.a < 0.0) color.a = 0.0;
}
