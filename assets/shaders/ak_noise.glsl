float akHash(ivec2 p, uint seed) {
    uvec2 v = uvec2(p) ^ uvec2(0x80000000u);
    uint h = v.x*0x9e3779b9u ^ v.y*0x85ebca6bu ^ seed;
    h = (h ^ (h>>16))*0x7feb352du;
    h = (h ^ (h>>15))*0x846ca68bu;
    return float((h ^ (h>>16))>>8)/16777216.0;
}

float akNoise(vec2 p, uint seed) {
    ivec2 cell = ivec2(floor(p));
    vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
    return mix(mix(akHash(cell,seed),akHash(cell+ivec2(1,0),seed),f.x),
        mix(akHash(cell+ivec2(0,1),seed),akHash(cell+ivec2(1),seed),f.x),f.y);
}
