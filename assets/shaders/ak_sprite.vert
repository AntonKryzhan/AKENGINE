#version 450

layout(location = 0) in vec3 positionOpacity;
layout(location = 1) in vec3 tint;
layout(location = 2) in vec2 pixel;
layout(location = 0) out vec4 modulation;
layout(location = 1) out vec2 atlasPixel;

void main() {
    gl_Position = vec4(positionOpacity.xy, 0.0, 1.0);
    modulation = vec4(tint * abs(positionOpacity.z), positionOpacity.z);
    atlasPixel = pixel;
}
