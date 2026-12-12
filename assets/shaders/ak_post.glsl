layout(push_constant) uniform Post {
    vec4 film;        // exposure multiplier, curve, bloom, threshold
    vec4 grade;       // knee, saturation, contrast, vignette
    vec4 indirect;    // AO, radius, GI, SSR
    vec4 lens;        // trace range, temporal weight, focus distance, aperture
    vec4 projection;
    vec4 size;        // destination texel size, level, far
    vec4 rotation;
    vec4 offset;
} post;

const vec3 luminanceWeights = vec3(0.2126,0.7152,0.0722);
