layout(std430, set = 1, binding = 4) readonly buffer InstanceTable { uint data[]; };

vec3 instanceVector(uint p) {
    return uintBitsToFloat(uvec3(data[p],data[p+1],data[p+2]));
}

vec3 rotateInstance(vec4 q, vec3 v) {
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

void instanceTransform(uint at, inout vec3 p, inout vec3 n) {
    vec4 q = vec4(instanceVector(at),uintBitsToFloat(data[at+3]));
    vec3 scale = instanceVector(at+8);
    p = rotateInstance(q,p*scale)+instanceVector(at+4);
    vec3 inverseScale = vec3(0.0);
    for (int i = 0; i < 3; ++i) if (abs(scale[i]) > 1e-6) inverseScale[i] = 1.0/scale[i];
    n = rotateInstance(q,n*inverseScale);
    float d = dot(n,n);
    n = d > 1e-12 ? n*inversesqrt(d) : vec3(0,1,0);
}
