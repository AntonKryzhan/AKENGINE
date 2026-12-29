vec3 decodeNormal(vec2 oct) {
    vec3 n = vec3(oct, 1.0 - abs(oct.x) - abs(oct.y));
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    n.xy -= max(-n.z, 0.0) * side;
    return normalize(n);
}

float akViewZ(ivec2 pixel) {
    float delta=texelFetch(depthMap,pixel,0).r-camera.projection.z;
    float z=abs(delta)>1e-12 ? camera.projection.w/delta : camera.dimensions.z;
    return clamp(z,camera.dimensions.w,camera.dimensions.z);
}

vec2 akViewShift(uint frameOffset) {
#if defined(AK_GI_TEMPORAL) || defined(AK_GI_FILTER)
    return vec2(0);
#else
    uint film=akWord(6324u);
    if(film==0u) return vec2(0);
    uint offset=akWord(film+23u);
    if(offset==0u) return vec2(0);
    return vec2(akFloat(film+offset+28u+frameOffset),akFloat(film+offset+29u+frameOffset));
#endif
}

vec2 akSampleShift() { return akViewShift(0u); }

vec3 akViewDir(vec2 pixel) {
    vec2 ndc=(pixel*camera.dimensions.xy-akSampleShift())*2.0-1.0;
    return vec3(vec2(ndc.x,-ndc.y)/camera.projection.xy,1.0);
}
