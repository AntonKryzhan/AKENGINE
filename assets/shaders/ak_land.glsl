// Same layout as ak_land_detail_atlas. This image is a direct UNORM binding
// even with virtual textures enabled. One texel of wrap on every side of each
// independent mip keeps hardware bilinear filtering inside the source layer.
vec3 akLandLinear(vec3 x) {
    return mix(pow((x+.055)/1.055,vec3(2.4)),x/12.92,lessThanEqual(x,vec3(.04045)));
}

// Compute the two mip rectangles once for every map, not at each tap.
vec3 akLandLevel(vec2 origin, int width, int level) {
    int side = width >> level;
    if (level>0) origin += vec2(width+2,width-2*side+2*(level-1));
    return vec3(origin+1.,float(side));
}

vec3 akLandPlane(vec2 base, vec2 major, float minor, vec2 invSize,
                 vec2 origin, int side, bool color, bool hd) {
    float size = float(side);
    float width = max(1.,size*minor);
    float lod = min(float(findMSB(side)),log2(width));
    int level = int(lod);
    float blend = fract(lod);
    // A narrow plateau on either side of an integer LOD keeps mip changes
    // continuous while avoiding a second lookup for negligible contributions.
    if (hd) {
        blend = clamp((blend-.06)/.88,0.,1.);
        if (blend>=1.) { level++; blend=0.; }
    }
    vec3 a = akLandLevel(origin,side,level);
    vec3 b = blend>0. ? akLandLevel(origin,side,level+1) : a;
    int count = int(clamp(ceil(size*length(major)/width-.01),1.,hd ? 2. : 4.));
    vec2 stepUV = major/float(count);
    vec3 sum = vec3(0);
    for (int i=0;i<count;i++) {
        vec2 uv = fract(base+(float(i)+.5-.5*float(count))*stepUV);
        vec3 x = textureLod(occlusionMap,(a.xy+a.z*uv)*invSize,0.).rgb;
        if (color) x = akLandLinear(x);
        if (blend>0.) {
            vec3 y = textureLod(occlusionMap,(b.xy+b.z*uv)*invSize,0.).rgb;
            x = mix(x,color ? akLandLinear(y) : y,blend);
        }
        sum += x;
    }
    return sum/float(count);
}

vec3 akLandNormal(vec3 n, vec3 dpdx, vec3 dpdy, vec2 du, vec2 dv, vec3 local) {
    float det = du.x*dv.y-du.y*dv.x;
    vec3 t = (dpdx*dv.y-dpdy*du.y)*sign(det);
    t -= n*dot(t,n);
    if (abs(det)<1e-18 || dot(t,t)<1e-24 || dot(local,local)<1e-12) return n;
    t = normalize(t);
    vec3 b = cross(n,t);
    if (dot(b,(dpdy*du.x-dpdx*dv.x)*sign(det))<0.) b = -b;
    return normalize(mat3(t,b,n)*local);
}

uint akLandMeta(int i) {
    uvec4 b = uvec4(texelFetch(occlusionMap,ivec2(i,0),0)*255.+.5);
    return b.x|(b.y<<8)|(b.z<<16)|(b.w<<24);
}

#ifdef AK_LAND_OPAQUE
// No dynamically indexed private arrays. Keep the atlas rectangles in
// registers across both distance bands, even when plane dimensions differ.
vec3 akLandRect(int plane, bool variableSize, int columns, int grid, uint flags) {
    if (!variableSize) return vec3(196*(plane%columns),1+grid+141*(plane/columns),128);
    uint address=akLandMeta(40+plane*2);
    return vec3(address&65535u,address>>16,flags&65535u);
}

vec3 akLandRead(vec2 base, vec2 major, float minor, vec2 invSize, vec3 rect, bool color, bool hd) {
    return akLandPlane(base,major,minor,invSize,rect.xy,int(rect.z),color,hd);
}
#endif

vec4 akLandSurface(vec3 pos, vec3 normal, vec2 texcoord, bool pbr, out AkSurfaceSample s) {
    // Undo the half-texel centers of the 513-sample compatibility bake.
    vec2 uv = (akSurfaceUV(texcoord)*513.-.5)/512.;
    vec2 du = dFdx(uv), dv = dFdy(uv);
    vec3 dpdx = dFdx(pos), dpdy = dFdy(pos);
    vec3 n = dot(normal,normal)>1e-14 ? normalize(normal) : vec3(0,0,-1);
    if (!pbr) s = akReadSurface(pos,normal,texcoord);
    else s = AkSurfaceSample(n,vec3(0),.84,0.,1.);

    vec2 invSize = 1./vec2(textureSize(occlusionMap,0));
    ivec4 header = ivec4(texelFetch(occlusionMap,ivec2(0),0)*255.+.5);
    int grid = header.x+256*header.w+2;
    int columns = max(1,header.z);
    vec2 at = vec2(.5,1.5)+clamp(uv,0.,1.)*float(grid-1);
    vec3 low = textureLod(occlusionMap,at*invSize,0.).rgb;
    vec4 mid = vec4(0), high = vec4(0);
    if (header.y>=2) mid = textureLod(occlusionMap,(at+vec2(grid,0))*invSize,0.);
    if (header.y>=3) high = textureLod(occlusionMap,(at+vec2(2*grid,0))*invSize,0.);
    vec4 first = vec4(max(0.,1.-dot(low,vec3(1))),low)*max(0.,1.-dot(mid+high,vec4(1)));

    // Measure the footprint before wrapping, otherwise a repeat boundary
    // would look like a full-texture derivative. Use up to four major-axis taps.
    vec2 major = dot(du,du)>dot(dv,dv) ? du : dv;
    float lenMajor = max(length(major),1.e-10);
    float lenMinor = max(abs(du.x*dv.y-du.y*dv.x)/lenMajor,.25*lenMajor);
    float distanceM = length(pos);
    vec3 rgb = vec3(0), packed = vec3(0), tangent = vec3(0);
    float filled = 0.;
    bool variableSize = uintBitsToFloat(akLandMeta(38))>0.;
    int channels = min(header.y*4,12);
    for (int k=0;k<channels;k++) {
        float w = (k<4 ? first : (k<8 ? mid : high))[k&3];
        if (w<=0.) continue;
        ivec4 layer = ivec4(texelFetch(occlusionMap,ivec2(1+k,0),0)*255.+.5);
        if (layer.x==0) {
            // Unassigned channels in legacy painted scenes.
            vec3 fallback = akLandLinear(texelFetch(occlusionMap,ivec2(13,0),0).rgb);
            if (k==1) fallback = vec3(.31,.294,.275);
            if (k==2) fallback = vec3(.69,.48,.26);
            if (k==3) fallback = vec3(.82,.89,.96);
            rgb += w*fallback;
            continue;
        }
        // Anchor all scales to the original UV. The two fades cannot overlap,
        // so only a transition needs a second footprint, never a third one.
        int primary = layer.x, secondary = layer.w&127;
        float fade = 0.;
        float nearEnd = 0.;
        if ((layer.w&128)!=0) {
            ivec4 bytes = ivec4(texelFetch(occlusionMap,ivec2(26+k,0),0)*255.+.5);
            float start = float(bytes.y+256*(bytes.z&15));
            nearEnd = start+float((bytes.z>>4)+16*bytes.w);
            if (distanceM<nearEnd) {
                primary = layer.x*bytes.x;
                secondary = layer.x;
                fade = smoothstep(start,nearEnd,distanceM);
            }
        }
        if (secondary!=0 && secondary!=layer.x) {
            vec2 bytes = floor(texelFetch(occlusionMap,ivec2(14+k,0),0).rg*255.+.5);
            float start = max(max(1.,nearEnd),dot(bytes,vec2(1,256)));
            fade = smoothstep(start,1.25*start,distanceM);
        }
        bool shaded = pbr && layer.z==4;
        uint flags = variableSize ? akLandMeta(41+2*layer.y) : 0u;
        bool hd = (flags&65536u)!=0u;
        if (shaded) filled += w;
#ifdef AK_LAND_OPAQUE
        vec3 albedo=akLandRect(layer.y,variableSize,columns,grid,flags);
        vec3 detail=vec3(0), orm=vec3(0), glow=vec3(0);
        bool emissive=shaded && (flags&131072u)==0u;
        if (shaded) {
            detail=akLandRect(layer.y+1,variableSize,columns,grid,variableSize ? akLandMeta(43+2*layer.y) : 0u);
            orm=akLandRect(layer.y+2,variableSize,columns,grid,variableSize ? akLandMeta(45+2*layer.y) : 0u);
            if (emissive) glow=akLandRect(layer.y+3,variableSize,columns,grid,variableSize ? akLandMeta(47+2*layer.y) : 0u);
        }
#else
        vec2 origins[4];
        int sides[4];
        int maps = shaded ? ((flags&131072u)!=0u ? 3 : 4) : 1;
        for (int j=0;j<maps;j++) {
            int plane = layer.y+j;
            if (variableSize) {
                uint address = akLandMeta(40+plane*2);
                origins[j] = vec2(address&65535u,address>>16);
                sides[j] = int((j==0 ? flags : akLandMeta(41+plane*2))&65535u);
            } else {
                origins[j] = vec2(196*(plane%columns),1+grid+141*(plane/columns));
                sides[j] = 128;
            }
        }
#endif
        float minor = hd ? max(lenMinor,.5*lenMajor) : lenMinor;
        for (int band=fade>=1. ? 1 : 0;band<=(fade>0. ? 1 : 0);band++) {
            float scale = float(band==0 ? primary : secondary);
            float weight = w*(band==0 ? 1.-fade : fade);
#ifdef AK_LAND_OPAQUE
            vec2 coord=uv*scale, axis=major*scale;
            float width=minor*scale;
            rgb+=weight*akLandRead(coord,axis,width,invSize,albedo,true,hd);
            if (shaded) {
                tangent+=weight*(2.*akLandRead(coord,axis,width,invSize,detail,false,hd)-1.);
                packed+=weight*akLandRead(coord,axis,width,invSize,orm,false,hd);
                if (emissive) s.emission+=weight*akLandRead(coord,axis,width,invSize,glow,true,hd);
            }
#else
            for (int j=0;j<maps;j++) {
                vec3 value = akLandPlane(uv*scale,major*scale,minor*scale,invSize,
                                         origins[j],sides[j],j==0 || j==3,hd);
                if (j==0) rgb += weight*value;
                if (j==1) tangent += weight*(2.*value-1.);
                if (j==2) packed += weight*value;
                if (j==3) s.emission += weight*value;
            }
#endif
        }
    }
    if (pbr) {
        tangent.z += 1.-filled;
        packed += (1.-filled)*vec3(1.,.84,0.);
        s.n = akLandNormal(n,dpdx,dpdy,du,dv,tangent);
        s.ao = packed.x;
        s.roughness = packed.y;
        s.metallic = packed.z;
    }
    return vec4(rgb,1.);
}
