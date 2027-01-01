// Lighting uses view coordinates. The TLAS uses axes of the current world
// cell. The instance custom index addresses a 16-byte aligned hit record.
layout(set=AK_LIGHT_SET,binding=8) uniform accelerationStructureEXT akScene;
layout(std430,set=AK_LIGHT_SET,binding=9) readonly buffer AkRayData { uint rt[]; };

vec3 akRtVector(uint a) {
    return uintBitsToFloat(uvec3(rt[a],rt[a+1],rt[a+2]));
}
float akRayRange() { return uintBitsToFloat(rt[1]); }
bool akRayShadows() { return (rt[0]&1u)!=0u; }

vec4 akRtPixel(uint start,ivec2 p,ivec2 size,bool edge) {
    p=edge ? clamp(p,ivec2(0),size-1) : (p+size)%size;
    vec4 c=unpackUnorm4x8(rt[start+2u+uint(p.y*size.x+p.x)]);
    c.rgb=mix(c.rgb/12.92,pow((c.rgb+.055)/1.055,vec3(2.4)),greaterThan(c.rgb,vec3(.04045)));
    return vec4(c.rgb*c.a,c.a);
}

vec4 akRtSample(uint start,vec2 uv,bool edge) {
    if (start==0u) return vec4(1);
    ivec2 size=ivec2(rt[start],rt[start+1]);
    vec2 p=(edge ? clamp(uv,vec2(0),vec2(1)) : fract(uv))*vec2(size)-.5;
    ivec2 a=ivec2(floor(p));
    vec2 f=fract(p);
    vec4 c=mix(mix(akRtPixel(start,a,size,edge),akRtPixel(start,a+ivec2(1,0),size,edge),f.x),
               mix(akRtPixel(start,a+ivec2(0,1),size,edge),akRtPixel(start,a+1,size,edge),f.x),f.y);
    return vec4(c.rgb/max(c.a,1.e-6),c.a);
}

uvec3 akRtTriangle(uint m,uint tri) {
    uint a=rt[m+1]+tri*3u;
    return rt[m]+8u*uvec3(rt[a],rt[a+1],rt[a+2]);
}

vec2 akRtUV(uint m,uvec3 v,vec3 b) {
    vec2 t=b.x*uintBitsToFloat(uvec2(rt[v.x+6],rt[v.x+7]))+
      b.y*uintBitsToFloat(uvec2(rt[v.y+6],rt[v.y+7]))+
      b.z*uintBitsToFloat(uvec2(rt[v.z+6],rt[v.z+7]));
    t=t*uintBitsToFloat(uvec2(rt[m+12],rt[m+13]))+uintBitsToFloat(uvec2(rt[m+14],rt[m+15]));
    if (any(isinf(t)) || any(isnan(t))) return vec2(0);
    return vec2(t.x,1.0-t.y);
}

vec3 akBary(vec2 b) { return vec3(1.0-b.x-b.y,b); }

// The BLAS stores one conservative box per plant. Intersections below are
// evaluated in plant space, keeping the ray parameter in world metres.
vec3 akForestRotate(vec4 q,vec3 p) {
    return p+2.0*cross(q.xyz,cross(q.xyz,p)+q.w*p);
}
// Transform only at the query boundary. The rotation preserves t, so
// hit positions, shading, ray bias and GI history remain in view space.
vec4 akRtAxes() {
    return vec4(akFloat(6292u),akFloat(6293u),akFloat(6294u),akFloat(6295u));
}
vec3 akRtDirection(vec3 d) {
    return akForestRotate(akRtAxes(),d);
}
vec3 akRtOrigin(vec3 p) {
    return akRtDirection(p)+vec3(akFloat(3118u),akFloat(3119u),akFloat(3120u));
}
vec3 akRtToView(vec3 n) {
    vec4 q=akRtAxes();
    return akForestRotate(vec4(-q.xyz,q.w),n);
}
void akForestLobe(vec3 o,vec3 d,vec3 center,vec3 radius,float nearT,inout float best,inout vec3 normal) {
    vec3 p=(o-center)/radius,v=d/radius;
    float a=dot(v,v),b=dot(p,v),c=dot(p,p)-1.;
    float h=b*b-a*c;
    if(h<0. || a<1e-18) return;
    float r=sqrt(h);
    float t=(-b-r)/a;
    if(t<nearT) t=(-b+r)/a;
    if(t>=nearT && t<best) { best=t; normal=(p+v*t)/radius; }
}
float akForestHit(uint m,uint id,vec3 origin,vec3 direction,float nearT,float farT,out vec3 normal) {
    uint at=rt[m+1u]+12u*id;
    vec3 scale=akRtVector(at+4u);
    vec4 q=vec4(akRtVector(at+8u),uintBitsToFloat(rt[at+11u]));
    vec4 inv=vec4(-q.xyz,q.w);
    vec3 o=akForestRotate(inv,origin-akRtVector(at))/scale;
    vec3 d=akForestRotate(inv,direction)/scale;
    float best=farT;
    vec3 n=vec3(0,1,0);
    float wind=sin(akFloat(6289u)*1.7+scale.y*3.7);
    if(rt[m+18u]==2u) {
        akForestLobe(o,d,vec3(0,2.08,0),vec3(.126,2.3,.126),nearT,best,n);
        for(int i=1;i<=7;++i) {
            float f=float(i)*.125;
            float h=1.56-.62*f;
            float r=(1.22*(1.-f)+.16)*.76;
            vec3 c=vec3(wind*.09*f,.32+4.05*f+.38*h,0);
            akForestLobe(o,d,c,vec3(r,.53*h,r),nearT,best,n);
        }
    } else {
        for(int i=0;i<7;++i) {
            float a=2.399963*float(i);
            vec2 xz=vec2(cos(a),sin(a))*(.15+.045*float(i));
            float h=.25+.09*cos(a);
            akForestLobe(o,d,vec3(xz.x+wind*.07,h,xz.y),vec3(.026,h,.035),nearT,best,n);
        }
    }
    normal=normalize(akForestRotate(q,n/scale));
    return best;
}

// A multi-material TreeGen BLAS shares vertices and indices. The optional
// primitive table selects the exact same material for alpha tests and shading.
// Geometry 1 follows a prefix in the same index buffer. The primitive
// number returned by ray query starts at zero in each geometry.
uint akRtPrimitive(uint m,uint geometry,uint tri) {
    if (geometry!=0u) tri+=rt[m+17u]>>4u;
    return tri;
}

uint akRtMaterial(uint m,uint tri) {
    uint table=rt[m+19u];
    if (table==0u) return m;
    return rt[table+tri];
}

// Shadow and candidate tests need coverage only. Bilinear alpha has the
// same UV convention as the colour path, without sRGB decoding four texels.
bool akRtCovered(uint m,uint tri,vec2 xy) {
    uint start=rt[m+2];
    if (start==0u) return true;
    // Per-image classification, or 16 two-bit microtriangles per primitive.
    // Only uniform footprints can bypass the exact bilinear test below.
    uint map=rt[m+16]>>1u;
    if (map==1u) return true;
    if (map==2u) return false;
    if (map>=4u && all(greaterThanEqual(xy,vec2(0))) && xy.x+xy.y<=1.) {
        vec2 grid=xy*4.;
        uvec2 cell=uvec2(grid);
        if (cell.x+cell.y<4u) {
            vec2 f=fract(grid);
            uint bit=cell.y*(8u-cell.y)+2u*cell.x+uint(f.x+f.y>1. && cell.x+cell.y<3u);
            uint state=(rt[map+tri]>>(2u*bit))&3u;
            if (state==1u) return true;
            if (state==2u) return false;
        }
    }
    vec2 uv=akRtUV(m,akRtTriangle(m,tri),akBary(xy));
    bool edge=(rt[m+16]&1u)!=0u;
    ivec2 size=ivec2(rt[start],rt[start+1]);
    vec2 p=(edge ? clamp(uv,vec2(0),vec2(1)) : fract(uv))*vec2(size)-.5;
    ivec2 a=ivec2(floor(p)),b=a+1;
    if (edge) {
        a=max(a,ivec2(0)); b=min(b,size-1);
    } else {
        a+=max(-sign(a),ivec2(0))*size;
        b-=max(sign(b-size+1),ivec2(0))*size;
    }
    uvec2 row=uvec2(start+2u)+uvec2(a.y,b.y)*uint(size.x);
    vec4 alpha=vec4(uvec4(rt[row.x+uint(a.x)],rt[row.x+uint(b.x)],
                          rt[row.y+uint(a.x)],rt[row.y+uint(b.x)])>>24u);
    vec2 f=fract(p);
    return mix(mix(alpha.x,alpha.y,f.x),mix(alpha.z,alpha.w,f.x),f.y)>=127.5;
}

bool akCandidate(uint m,uint tri,vec2 xy) {
    return akRtCovered(akRtMaterial(m,tri),tri,xy);
}

float akRtLeaf(uint m) {
    uint code=rt[m+18u];
    return (code & 0x80000000u)!=0u ? uintBitsToFloat(code & 0x7fffffffu) : 0.;
}

float akRayBias(vec3 p) {
    return max(.00035,1.2e-6*max(abs(p.x),max(abs(p.y),abs(p.z))));
}

#ifdef AK_FOLIAGE
// A triangle can retire the entire disk only if every direction reaches
// its front or back face strictly inside all three edges and the t range.
// For an edge a,b the signed half-space is dot(cross(a,b),sun). Moving
// the origin by pad changes the cross product by at most pad*|b-a|.
bool akInsideSunEdge(vec3 a,vec3 b,vec3 sun,float slope,float pad) {
    vec3 edge=cross(a,b);
    return dot(edge,sun)>slope*length(edge)+pad*(1.+slope)*length(b-a);
}

bool akSunUmbra(vec3 a,vec3 b,vec3 c,vec3 sun,float slope,float pad,float bias,float reach) {
    vec3 plane=cross(b-a,c-a);
    float h=dot(a,plane);
    sun*=sign(h);
    float scale=length(plane);
    return abs(h)>(bias+pad)*scale &&
           (abs(h)+pad*scale)*(1.+slope)<reach*(dot(plane,sun)-slope*scale) &&
           akInsideSunEdge(a,b,sun,slope,pad) &&
           akInsideSunEdge(b,c,sun,slope,pad) &&
           akInsideSunEdge(c,a,sun,slope,pad);
}
#endif

float akShadowRay(vec3 p,vec3 n,vec3 d,float distanceToLight,vec3 centre,float cone,out bool umbra) {
    umbra=false;
#if !defined(AK_GI_TRACE) && !defined(AK_GI_RESAMPLE)
    if (gl_HelperInvocation) return 1.;
#endif
    float cosine=dot(n,d);
    if (cosine<=0.0) return 0.0;
    float bias=akRayBias(p);
    float reach=min(distanceToLight,akRayRange())-2.0*bias;
    if (reach<=bias) return 1.0;
    float visibility=1.;
    rayQueryEXT q;
    rayQueryInitializeEXT(q,akScene,gl_RayFlagsTerminateOnFirstHitEXT,0xff,
        akRtOrigin(p+n*bias*(2.0-cosine)),bias,akRtDirection(d),reach);
    while (rayQueryProceedEXT(q)) {
        uint m=4u*rayQueryGetIntersectionInstanceCustomIndexEXT(q,false);
        if (rayQueryGetIntersectionTypeEXT(q,false)==gl_RayQueryCandidateIntersectionAABBEXT) {
            vec3 ignored;
            float endT=reach;
            if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT)
                endT=min(endT,rayQueryGetIntersectionTEXT(q,true));
            float hit=akForestHit(m,rayQueryGetIntersectionPrimitiveIndexEXT(q,false),
                rayQueryGetIntersectionObjectRayOriginEXT(q,false),rayQueryGetIntersectionObjectRayDirectionEXT(q,false),
                bias,endT,ignored);
            if (hit<endT) rayQueryGenerateIntersectionEXT(q,hit);
            continue;
        }
        uint tri=akRtPrimitive(m,rayQueryGetIntersectionGeometryIndexEXT(q,false),
                               rayQueryGetIntersectionPrimitiveIndexEXT(q,false));
        m=akRtMaterial(m,tri);
        if (!akRtCovered(m,tri,rayQueryGetIntersectionBarycentricsEXT(q,false))) continue;
#ifndef AK_GI_RESAMPLE
        // Multiplication is independent of candidate order. A trunk behind
        // a thin leaf must still block the light. ReSTIR reconnections use
        // binary geometric visibility, not this direct-light attenuation.
        float transmission=min(.31,.18*akRtLeaf(m));
        visibility*=transmission;
        if (visibility>.035) continue;
#endif
        rayQueryConfirmIntersectionEXT(q);
    }
    uint hitType=rayQueryGetIntersectionTypeEXT(q,true);
#ifdef AK_FOLIAGE
    if (cone>0. && hitType==gl_RayQueryCommittedIntersectionTriangleEXT) {
        uint m=4u*rayQueryGetIntersectionInstanceCustomIndexEXT(q,true);
        uint tri=akRtPrimitive(m,rayQueryGetIntersectionGeometryIndexEXT(q,true),
                               rayQueryGetIntersectionPrimitiveIndexEXT(q,true));
        m=akRtMaterial(m,tri);
        // Only fully opaque materials certify a whole primitive. Cutouts,
        // translucent leaves and procedural hits retain every disk sample.
        if ((rt[m+2u]==0u || (rt[m+16u]>>1u)==1u) && akRtLeaf(m)==0.) {
            uvec3 abc=akRtTriangle(m,tri);
            mat4x3 model=rayQueryGetIntersectionObjectToWorldEXT(q,true);
            vec3 a=model*vec4(akRtVector(abc.x),1.);
            vec3 b=model*vec4(akRtVector(abc.y),1.);
            vec3 c=model*vec4(akRtVector(abc.z),1.);
            vec3 origin=akRtOrigin(p+n*(1.5*bias));
            vec3 sun=akRtDirection(centre);
            // The cosine term moves each ray origin by <= half a bias.
            // Reserve an additional margin for cell and instance transforms.
            float pad=.51*bias+4.e-6*(1.+length(p)+length(origin)+length(model[3])+
                                    max(length(a),max(length(b),length(c))));
            if (abs(dot(sun,sun)-1.)<.0001)
                umbra=akSunUmbra(a-origin,b-origin,c-origin,sun,cone*1.001+.00002,pad,bias,reach);
        }
    }
#endif
    return hitType==gl_RayQueryCommittedIntersectionNoneEXT ? visibility : 0.0;
}

float akRayVisibility(vec3 p,vec3 n,vec3 d,float distanceToLight) {
    bool ignored;
    return akShadowRay(p,n,d,distanceToLight,vec3(0),0.,ignored);
}

#ifndef AK_OPAQUE_GEOMETRY
// Secondary hits can be outside every screen cluster. Evaluate their
// local illumination at the actual surface and keep the key sun shadowed.
// Angular disk sampling gives a widening penumbra with receiver distance.
// Fixed world-space basis avoids a rotating sample pattern when orbiting.
float akSunQuery(vec3 p,vec3 n,vec3 light,float kind) {
#ifdef AK_FOLIAGE
    // Offset only the tagged cutouts. The animated leaves in the raster
    // pass move slightly around the static ray geometry.
    bool leaf=kind<=-4. && kind> -8.;
    if (leaf) p+=light*.012;
#endif
    uint mrad=rt[0]>>8u;
    if (mrad==0u) return akRayVisibility(p,n,light,akRayRange());
    if (dot(n,light)<=0.0) return 0.0;
    vec4 rotation=akRtAxes();
    vec3 up=vec3(0,1,0);
    up+=2.0*cross(-rotation.xyz,cross(-rotation.xyz,up)+rotation.w*up);
    if (abs(dot(light,up))>.99) {
        up=vec3(1,0,0);
        up+=2.0*cross(-rotation.xyz,cross(-rotation.xyz,up)+rotation.w*up);
    }
    vec3 u=normalize(cross(up,light)),v=cross(light,u);
    vec2 dir=vec2(1,0);
    float vis=0.0;
    // Keep full angular coverage when the automatic frame budget is exceeded.
    int samples=lightHeader.z>=4u ? 4 : (lightHeader.z>=2u ? 8 : 12);
#ifdef AK_FOLIAGE
    if (kind<=-2. && kind> -8.) {
        // Project the penumbra of an occluder 2 m from this receiver.
        // Keep the disk radius at long range, reduce only the sample count.
        float radius=.001*float(mrad)*float(textureSize(depthMap,0).y)/max(.001,p.z*akFloat(5u));
        int budget=(radius<.28 ? 2 : (radius<.9 ? 4 : 8));
        samples=min(samples,budget);
    }
#endif
    for (int i=0;i<samples;i++) {
        float r=.001*float(mrad)*sqrt((float(i)+.5)/float(samples));
        bool umbra;
        vis+=akShadowRay(p,n,normalize(light+r*(dir.x*u+dir.y*v)),akRayRange(),
                         light,i==0 ? .001*float(mrad) : 0.,umbra);
        if (umbra) return 0.;
        dir=mat2(-.7373689,.6754903,-.6754903,-.7373689)*dir;
    }
    return vis/float(samples);
}

// Only the hit record and UVs affect this part of secondary shading.
// Separate it from all position-, normal-, and view-dependent terms.
#ifdef AK_GI_TRACE
struct AkRayMaterial {
    vec3 base; float metal;
    vec3 f0; float a;
    vec3 light;
};
AkRayMaterial akRayEvaluate(uint m,vec2 uv) {
#else
vec3 akRayShade(vec3 p,vec3 n,vec3 view,uint m,vec2 uv) {
#endif
    vec3 base=akRtVector(m+4u)*akRtSample(rt[m+2],uv,(rt[m+16]&1u)!=0u).rgb;
    float metal=uintBitsToFloat(rt[m+7]);
    float rough=clamp(uintBitsToFloat(rt[m+11]),.045,1.0);
    vec3 f0=mix(vec3(.04),base,metal);
    vec3 ambient=akWord(6290u)==0u ? vec3(.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
    vec3 c=akRtVector(m+8u)*akRtSample(rt[m+3],uv,(rt[m+17]&8u)!=0u).rgb;
    c+=ambient*(1.0-f0)*(1.0-metal)*base;
    float a=rough*rough;
#ifdef AK_GI_TRACE
    return AkRayMaterial(base,metal,f0,a,c);
}

vec3 akRayIlluminate(vec3 p,vec3 n,vec3 view,AkRayMaterial material) {
    vec3 base=material.base,f0=material.f0,c=material.light;
    float metal=material.metal,a=material.a;
#endif
    bool visible=p.z>=akFloat(6u) && p.z<akFloat(7u) &&
        all(lessThan(abs(p.xy),p.z*vec2(akFloat(4u),akFloat(5u))));
    AkLightCursor cur=akLightCursor(p);
    if (!visible) { cur.groups=0u; cur.tail=0u; }
    uint i;
    while (akNextLight(cur,i)) {
        AkLight lamp=akGetLight(i);
        vec3 l;
        float falloff=akIncident(lamp,p,l);
        if (falloff<=0.0 || dot(n,l)<=0.0) continue;
        #ifdef AK_GI_TRACE
        if (rt[2]==0u && (i+1u==lightHeader.w || (lamp.directionKind.w!=0.0 && rt[3]==0u))) {
#else
        if (akRayShadows() && (i+1u==lightHeader.w || (lamp.cones.z>0.0 && rt[3]==0u))) {
#endif
            float reach=lamp.directionKind.w==0.0 ? akRayRange() : length(lamp.positionRange.xyz-p);
            falloff*=akRayVisibility(p,n,l,reach);
        }
        c+=lamp.colorStrength.rgb*(falloff*lamp.colorStrength.w)*akLightBRDF(n,view,l,base,f0,metal,a*a);
    }
    return clamp(c,0.0,65504.0);
}

#if !defined(AK_GI_TRACE) && !defined(AK_GI_RESAMPLE)
bool akRayReflections() { return (rt[0]&2u)!=0u; }

// Both mesh receivers and the analytic ocean trace in camera-relative
// coordinates. Return incident radiance and distance, without Fresnel.
vec4 akTraceReflection(vec3 p,vec3 n,vec3 d,float limit) {
    float bias=akRayBias(p);
    float range=akRayRange();
    if (!(range>bias)) return vec4(0);
    vec3 origin=p+n*(bias*2.0);
    rayQueryEXT q;
    vec3 worldOrigin=akRtOrigin(origin),worldDirection=akRtDirection(d);
    // The screen supplies only a tentative upper bound. A nearer hidden
    // occluder always wins. A hole, culled LOD or failed alpha test can
    // invalidate the bound, so retry once at the original full range.
    float reach=limit>bias && limit<range ? limit : range;
    for (int attempt=0;attempt<2;attempt++) {
        rayQueryInitializeEXT(q,akScene,gl_RayFlagsNoneEXT,0xff,worldOrigin,bias,worldDirection,reach);
        while (rayQueryProceedEXT(q)) {
            uint m=4u*rayQueryGetIntersectionInstanceCustomIndexEXT(q,false);
            if (rayQueryGetIntersectionTypeEXT(q,false)==gl_RayQueryCandidateIntersectionAABBEXT) {
                vec3 ignored;
                float endT=reach;
                if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT)
                    endT=min(endT,rayQueryGetIntersectionTEXT(q,true));
                float hit=akForestHit(m,rayQueryGetIntersectionPrimitiveIndexEXT(q,false),
                    rayQueryGetIntersectionObjectRayOriginEXT(q,false),rayQueryGetIntersectionObjectRayDirectionEXT(q,false),
                    bias,endT,ignored);
                if (hit<endT) rayQueryGenerateIntersectionEXT(q,hit);
                continue;
            }
            uint tri=akRtPrimitive(m,rayQueryGetIntersectionGeometryIndexEXT(q,false),
                                   rayQueryGetIntersectionPrimitiveIndexEXT(q,false));
            if (akCandidate(m,tri,
                               rayQueryGetIntersectionBarycentricsEXT(q,false))) rayQueryConfirmIntersectionEXT(q);
        }
        if (rayQueryGetIntersectionTypeEXT(q,true)!=gl_RayQueryCommittedIntersectionNoneEXT) break;
        if (reach>=range) return vec4(0);
        reach=range;
    }
    float t=rayQueryGetIntersectionTEXT(q,true);
    uint m=4u*rayQueryGetIntersectionInstanceCustomIndexEXT(q,true);
    vec3 local;
    vec2 hitUV=vec2(0);
    uint primitive=rayQueryGetIntersectionPrimitiveIndexEXT(q,true);
    if(rayQueryGetIntersectionTypeEXT(q,true)==gl_RayQueryCommittedIntersectionGeneratedEXT) {
        akForestHit(m,primitive,rayQueryGetIntersectionObjectRayOriginEXT(q,true),
            rayQueryGetIntersectionObjectRayDirectionEXT(q,true),bias,akRayRange(),local);
    } else {
        primitive=akRtPrimitive(m,rayQueryGetIntersectionGeometryIndexEXT(q,true),primitive);
        m=akRtMaterial(m,primitive);
        uvec3 tri=akRtTriangle(m,primitive);
        vec3 b=akBary(rayQueryGetIntersectionBarycentricsEXT(q,true));
        local=b.x*akRtVector(tri.x+3u)+b.y*akRtVector(tri.y+3u)+b.z*akRtVector(tri.z+3u);
        hitUV=akRtUV(m,tri,b);
    }
    vec3 hitN=akUnit(akRtToView(local*mat3(rayQueryGetIntersectionWorldToObjectEXT(q,true))),-d);
    if (dot(hitN,d)>0.0) hitN=-hitN;
    return vec4(akRayShade(origin+t*d,hitN,-d,m,hitUV),t);
}

float akReflectionWeight(float t) {
    return 1.0-smoothstep(.87,1.0,t/akRayRange());
}

#ifdef AK_REFLECTION_SCREEN
float akGlossyLimit(vec3 p,vec3 n,vec3 d,float rough,float metal);
#endif

vec4 akRaySpecular(vec3 p,vec3 normal,vec3 base,float rough,float metal,float ao) {
    // Helper lanes supply derivatives at primitive edges. Their colour is
    // discarded, and they must not walk the reflection acceleration structure.
    if (gl_HelperInvocation || !akRayReflections() || rough>=.68 || ao<=0.0) return vec4(0);
    vec3 view=akUnit(-p,vec3(0,0,-1));
    vec3 n=akUnit(normal,view);
    if (dot(n,view)<0.0) n=-n;
    vec3 d=reflect(-view,n);
    float limit=0.;
#ifdef AK_REFLECTION_SCREEN
    limit=akGlossyLimit(p,n,d,rough,metal);
#endif
    vec4 hit=akTraceReflection(p,n,d,limit);
    if (hit.a<=0.) return vec4(0);
    vec3 f0=mix(vec3(.04),base,metal);
    vec3 f=mix(f0,max(f0,vec3(1.0-rough)),pow(1.0-clamp(dot(n,view),0.0,1.0),5.0));
    float weight=(1.0-smoothstep(.15,.68,rough))*akReflectionWeight(hit.a);
    return vec4(hit.rgb*f*ao*(1.0-.45*rough),weight);
}
#endif
#endif
