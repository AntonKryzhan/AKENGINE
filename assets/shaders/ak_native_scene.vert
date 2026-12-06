#version 450

layout(location = 0) in vec3 position;
layout(location = 1) in vec3 light;
layout(location = 2) in vec2 uv;

layout(location = 0) out vec3 vertexLight;
layout(location = 1) out vec2 vertexUV;

layout(push_constant) uniform Draw {
    vec4 projection;
    vec4 tint;
    vec4 texTransform;
} draw;

void main() {
    gl_Position = vec4(position.x * draw.projection.x, -position.y * draw.projection.y,
        position.z * draw.projection.z + draw.projection.w, position.z);
    vertexLight = light;
    vertexUV = uv;
}
