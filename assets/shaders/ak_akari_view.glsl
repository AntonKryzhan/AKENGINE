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

vec3 akViewDir(vec2 pixel) {
    vec2 ndc=pixel*camera.dimensions.xy*2.0-1.0;
    return vec3(vec2(ndc.x,-ndc.y)/camera.projection.xy,1.0);
}
