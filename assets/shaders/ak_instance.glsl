#ifdef AK_RT_SKIN
layout(std430, set = 0, binding = 4) readonly buffer InstanceTable { uint data[]; };
#else
layout(std430, set = 1, binding = 4) readonly buffer InstanceTable { uint data[]; };
#endif

vec3 instanceVector(uint p) {
    return uintBitsToFloat(uvec3(data[p],data[p+1],data[p+2]));
}

vec3 rotateInstance(vec4 q, vec3 v) {
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

vec4 jointColumn(uint p) {
    return uintBitsToFloat(uvec4(data[p],data[p+1],data[p+2],data[p+3]));
}

#ifndef AK_MEADOW_MESH
#ifdef AK_RT_SKIN
void skinVertex(uint descriptor, uint vertex, inout vec3 p, inout vec3 n) {
    uint row = data[1] + descriptor;
#else
void skinVertex(uint descriptor, inout vec3 p, inout vec3 n) {
    uint row = data[1] + descriptor;
    uint vertex = uint(gl_VertexIndex) - data[row+1];
#endif
    uint morph = data[row+4];
    if (morph != 0u) {
        uint at = data[1] + morph + vertex*2u;
        uint delta = data[1] + data[at];
        uint end = delta + 7u * data[at+1];
        uint controls = row + 5u + data[row+2]*16u;
        for (; delta < end; delta += 7u) {
            float weight = uintBitsToFloat(data[controls + data[delta]]);
            p += weight * instanceVector(delta+1u);
            n += weight * instanceVector(delta+4u);
        }
    }
    uint sets = data[row+3];
    uint first = data[1] + data[row] + vertex * (sets * 8u);
    mat4 m = mat4(0.0);
    for (uint i = 0u; i < sets * 4u; ++i) {
        uint weights = first + (i / 4u) * 8u;
        uint k = i & 3u;
        float w = uintBitsToFloat(data[weights+4u+k]);
        uint joint = data[weights+k];
        if (w <= 0.0 || joint >= data[row+2]) continue;
        uint a = row + 5u + joint * 16u;
        m += w * mat4(jointColumn(a),jointColumn(a+4u),jointColumn(a+8u),jointColumn(a+12u));
    }
    p = (m * vec4(p,1.0)).xyz;
    vec3 a = m[0].xyz, b = m[1].xyz, c = m[2].xyz;
    vec3 cofactor = cross(b,c);
    n = mat3(cofactor,cross(c,a),cross(a,b)) * n;
    if (dot(cofactor,a) < 0.0) n = -n;
    if (dot(n,n) < 1e-12) n = vec3(0,1,0);
}

#ifndef AK_RT_SKIN
void instanceTransform(uint at, inout vec3 p, inout vec3 n) {
    uint descriptor = data[at+15];
    bool tree=(descriptor&0x80000000u)!=0u;
    if (!tree && descriptor != 0u) skinVertex(descriptor,p,n);
    vec4 q = vec4(instanceVector(at),uintBitsToFloat(data[at+3]));
    vec3 scale = instanceVector(at+8);
    if (tree) {
        uint row=data[1]+(descriptor&0x7fffffffu);
        uint id=uint(gl_VertexIndex)-data[row+1u];
        float height=max(.001,uintBitsToFloat(data[row+3u]));
        vec3 wind=instanceVector(row+7u);
        float t=uintBitsToFloat(data[data[1]+6289u])*wind.z;
        float phase=scale.y*10.+float((data[at+11u]>>8u)%197u)*.67;
        vec2 dir=vec2(cos(radians(wind.y)),sin(radians(wind.y)));
        float gust=sin(t*1.72+phase)+.42*sin(t*3.35+phase*.6);
        float f=clamp(p.y/height,0.,1.);
        vec2 bend=dir*wind.x*min(1.,height*.55)*(.084+.112*gust+.047*sin(t*2.45+p.y+phase));
        if (id<data[row+2u]) {
            vec4 leaf=unpackUnorm4x8(data[row+25u+id*2u]);
            float hz=uintBitsToFloat(data[row+11u]);
            float rate=hz>0. ? hz*6.283185 : 8.+leaf.z*7.;
            float a=6.283185*leaf.y+phase;
            float wave=sin(rate*t+a)+.34*sin(rate*1.71*t+2.71*a);
            float tip=leaf.x*leaf.x*leaf.w*wind.x*uintBitsToFloat(data[row+10u])*(.055+.13*leaf.z);
            p+=tip*(.78+.27*gust)*(n*wave+vec3(dir.x,.35,dir.y)*.48*cos(rate*t+a));
            n.y-=2.*f*dot(bend,n.xz)/height;
        }
        p.xz+=bend*f*f;
    } else if (surface.emission.w == 1.0 || surface.emission.w == 2.0) {
        float height = surface.emission.w == 1.0 ? 0.85 : 5.0;
        float f = clamp(p.y/height,0.0,1.0);
        float t = uintBitsToFloat(data[data[1]+6289u])*1.72+scale.y*10.0+f*0.75;
        vec2 bend = vec2((sin(t)+0.42*sin(t*2.35))*0.13,cos(t*0.83)*0.071);
        p.xz += bend*f*f;
        n.y -= 2.0*f*dot(bend,n.xz)/height;
    }
    p = rotateInstance(q,p*scale)+instanceVector(at+4);
    vec3 inverseScale = vec3(0.0);
    for (int i = 0; i < 3; ++i) if (abs(scale[i]) > 1e-6) inverseScale[i] = 1.0/scale[i];
    n = rotateInstance(q,n*inverseScale);
    float d = dot(n,n);
    n = d > 1e-12 ? n*inversesqrt(d) : vec3(0,1,0);
}
#endif
#endif
