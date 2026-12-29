// Table header: four light-space grid origins and pitches, flags, then
// 3 x 16² + 8² virtual tiles. Zero is empty, UINT_MAX falls back one level.
const vec2 disk[12] = vec2[12](
    vec2(.15,.06),vec2(-.21,.29),vec2(-.04,-.45),vec2(.42,.31),
    vec2(-.58,.04),vec2(.39,-.55),vec2(.05,.71),vec2(-.58,-.52),
    vec2(.86,-.05),vec2(-.71,.56),vec2(.31,-.92),vec2(.56,.81));

float akShadowDepth(ivec2 base, vec2 uv, vec2 slope, vec2 offset, float scale) {
    ivec2 pixel = ivec2(floor(uv+offset));
    float z = texelFetch(shadowAtlas,base+pixel,0).r;
    return z - dot(slope,vec2(pixel)+.5-uv)*scale;
}

float akTileFilter(uint slot, vec2 local, float z, vec2 slope, float pitch, bool soft, int taps, float angle) {
    ivec2 base = ivec2(slot&15u,slot>>4u)*128;
    vec2 uv = local*112.0+8.0;
    float texel = pitch/112.0;
    float scale = texel*akFloat(20u);
    float ref = z-max(.000001,scale*(.22+.24*length(slope)));
    if (soft) {
        float sum = 0.0, count = 0.0;
        float search = clamp(.045/texel,1.5,6.8);
        for (int k=0;k<taps-4;k++) {
            float depth = akShadowDepth(base,uv,slope,disk[k]*search,scale);
            if (depth < ref) { sum += ref-depth; count++; }
        }
        // Blocker distance in metres times the angular radius of the sun.
        float radius = min(6.8,angle*sum/max(scale*count,1.e-10));
        if (radius > 1.1) {
            float lit = 0.0;
            for (int k=0;k<taps;k++)
                lit += step(ref,akShadowDepth(base,uv,slope,disk[k]*radius,scale));
            return lit/float(taps);
        }
    }
    vec2 center = floor(uv)+.5-uv;
    float lit = 0.0;
    for (int j=-1;j<=1;j++) for (int i=-1;i<=1;i++) {
        vec2 delta = vec2(i,j);
        vec2 w = min(vec2(1.0),1.5-abs(center+delta));
        lit += w.x*w.y*step(ref,akShadowDepth(base,uv,slope,delta,scale));
    }
    return lit*.25;
}

#ifdef AK_CONTACT
vec2 akSampleShift();
float akContact(vec3 p, vec3 n, vec3 direction, int steps) {
    vec2 invTan = vec2(.5,-.5)/vec2(akFloat(4u),akFloat(5u));
    vec2 size = vec2(textureSize(depthMap,0));
    float nearZ = akFloat(6u);
    float pixel = 2.0*p.z*akFloat(5u)/size.y;
    if (p.z <= nearZ || pixel >= .08) return 1.0;
    float range = min(.45,max(.1,p.z*.035));
    vec3 origin = p+n*max(.0015,pixel*.85);
    vec2 centerUV = vec2(.5)+akSampleShift();
    vec2 start = p.xy*invTan/p.z+centerUV;
    float bias = max(.001,pixel*.4);
    float thickness = clamp(2.5*pixel+.013,.014,.09);
    float hit = 0.0;
    ivec2 last=ivec2(-1);
    float sceneZ=0.;
    // The last sample has identically zero range weight. Repeated texel
    // hits reuse linear depth, but test the full ray position each time.
    for (int i=1;i<steps;i++) {
        float t = float(i)/float(steps);
        vec3 q = origin+direction*(range*t*(.4+.6*t));
        if (q.z <= nearZ) break;
        vec2 uv = q.xy*invTan/q.z+centerUV;
        vec2 border = min(uv,1.0-uv);
        if (min(border.x,border.y) <= 0.0) break;
        vec2 distancePx = (uv-start)*size;
        if (dot(distancePx,distancePx)<1.5) continue;
        ivec2 tap = ivec2(uv*size);
        float envelope=1.-smoothstep(.55,1.,t);
        if(hit>=envelope) break;
        if(any(notEqual(tap,last))) {
            float den=texelFetch(depthMap,tap,0).r-akFloat(3116u);
            if(abs(den)<1.e-10) continue;
            last=tap;
            sceneZ=akFloat(3117u)/den;
        }
        float dz = q.z-sceneZ;
        if (dz<=bias || dz>=thickness || sceneZ>=akFloat(7u)*.99999) continue;
        // Reject points on the receiver plane even on steep slopes.
        vec2 center = (vec2(tap)+.5)/size;
        vec3 pos = vec3((center-centerUV)/invTan,1.0)*sceneZ;
        float separation = dot(pos-p,n);
        float edge = smoothstep(.0,.035,min(border.x,border.y));
        hit = max(hit,edge*smoothstep(bias,3.0*bias,separation)*
            envelope*(1.0-smoothstep(.55*thickness,thickness,dz)));
    }
    return 1.0-.82*hit*(1.0-smoothstep(.04,.08,pixel));
}
#endif

float akSunVisibility(vec3 position, vec3 n, vec3 direction) {
    float cosine = dot(n,direction);
    if (cosine <= 0.0) return 0.0;
    uint table = akWord(6327u);
    if (table==0u) return 1.0;
    uint flags = akWord(table+16u);
    uint p = lightHeader.y-4u;
    vec4 x = akRead4(p+8u), y = akRead4(p+12u);
    vec3 loc = vec3(dot(x.xyz,position),dot(y.xyz,position),dot(akRead4(p+16u),vec4(position,1.0)));
    float curvature=0.0;
#ifdef AK_RECEIVER_PLANE
    // Fit the shadow filter to the triangle. Only trust derivatives near
    // the shading normal and cover the mismatch at shared edges.
    float alignment=dot(akReceiverPlane,n);
    vec3 plane=akReceiverPlane*sign(alignment);
    if (abs(alignment)>.8 && dot(plane,direction)>.04) {
        curvature=min(1.25,2.4*length(n-plane)/max(cosine,.25));
        n=plane;
        cosine=dot(n,direction);
    }
#endif
    vec2 slope = vec2(dot(n,x.xyz),dot(n,y.xyz))/max(cosine,.14);
    float lit = 0.0, weight = 1.0;
    if (loc.z>0.0 && loc.z<1.0) {
        for (uint level=0u;level<akWord(table+17u);level++) {
            vec4 grid = akRead4(p+table+level*4u);
            vec2 tile = (loc.xy-grid.xy)*grid.w;
            uint side = level==3u ? 8u : 16u;
            vec2 edges = min(tile,vec2(side)-tile);
            float edge = min(edges.x,edges.y);
            if (edge<=0.0) continue;
            uint at = table+20u+level*256u+uint(tile.y)*side+uint(tile.x);
            uint address = akWord(at);
            if (address==0xffffffffu) continue;
            float visibility = 1.0;
            if (address!=0u) {
#ifdef AK_FROXEL
                uint slot=address-1u;
                ivec2 pixel=ivec2(slot&15u,slot>>4u)*128+ivec2(fract(tile)*112.0+8.0);
                visibility=step(loc.z-.001*akFloat(20u),texelFetch(shadowAtlas,pixel,0).r);
#else
                float receiver=loc.z-curvature*(grid.z/112.0)*akFloat(20u);
                visibility = akTileFilter(address-1u,fract(tile),receiver,slope,grid.z,(flags&1u)!=0u,int(akWord(table+18u)),
                    (flags>>8u)==0u ? .009 : .001*float(flags>>8u));
#endif
            }
            float blend = smoothstep(.08,1.15,edge);
            lit += weight*blend*visibility;
            weight *= 1.0-blend;
            if (weight<.0001) break;
        }
    }
    lit += weight;
#ifdef AK_CONTACT
    if ((flags&2u)!=0u && lit>.01) lit = min(lit,akContact(position,n,direction,int(akWord(table+19u))));
#endif
    return lit;
}
