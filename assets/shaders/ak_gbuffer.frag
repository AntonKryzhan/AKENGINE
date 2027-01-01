#version 450
#ifdef AK_RAY
#extension GL_EXT_ray_query : require
#endif
#extension GL_GOOGLE_include_directive : require
#define AK_DRAW_OWNER
#define AK_SURFACE_TEXTURE
#define AK_PBR_MAPS
#include "ak_surface.glsl"
#define AK_LIGHT_SET 1
#define AK_OPAQUE_GEOMETRY
#include "ak_pbr.glsl"
#include "ak_land.glsl"
#include "ak_shader_graph.glsl"
#include "ak_decal.glsl"
#include "ak_pine.glsl"
layout(location=4) flat in vec2 pineFrame;
layout(location=6) flat in uint plantAtlas;
layout(location=7) in vec3 plantTint;
layout(location=8) in float skyAccess;
layout(location=9) flat in uvec2 plantOptics;

layout(location = 0) in vec3 viewNormal;
layout(location = 1) in vec2 texcoord;
layout(location = 2) in vec3 viewPosition;
layout(location = 3) flat in float motionKey;
layout(location = 0) out vec4 baseMetal;
layout(location = 1) out vec4 normalRoughness;
layout(location = 2) out vec4 emissiveCoverage;
#ifdef AK_OBJECT_ID
layout(location=5) flat in uint objectId;
layout(location=3) out uint visibleId;
#endif

vec2 encodeNormal(vec3 normal) {
    vec3 n = normal / max(dot(abs(normal), vec3(1.0)), 1.0e-8);
    vec2 side = mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    return n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * side;
}

// The global FSR sampler bias is intended for opaque colour detail. A
// cutout needs coverage at the raster footprint, including at lower scales.
float akPlantMipOffset() {
#ifdef AK_VIRTUAL
    return 0.;
#else
    uint film=akWord(6324u);
    if(film==0u) return 0.;
    uint ext=akWord(film+23u);
    return ext==0u ? 0. : akFloat(film+ext+32u);
#endif
}

layout(set=1,binding=11) uniform sampler2D visibilityMap;

// A 2x2 quad is the smallest safe unit of rejection. Preserve helper lanes
// at boundaries so derivatives and filtered texture samples remain intact.
// Pixel ownership only removes work. The original depth test arbitrates
// intersections inside each draw, ties, and any surfaces outside this pass.
bool akOwnedQuad(uint owner) {
    ivec2 corner=(ivec2(gl_FragCoord.xy)&~1)+1;
    vec2 uv=vec2(corner)/vec2(textureSize(visibilityMap,0));
    vec4 keys=textureGather(visibilityMap,uv,0);
    vec4 instances=textureGather(visibilityMap,uv,1);
    for(int i=0;i<4;i++)
        if(keys[i]==float(owner) && instances[i]==motionKey) return true;
    return false;
}

#ifdef AK_LAND_OPAQUE
// All texels in the direct terrain atlas have full coverage. Let depth
// rejection happen before the anisotropic material reads, including Forward+.
layout(early_fragment_tests) in;
#endif

void main() {
#ifdef AK_LAND_OPAQUE
    AkSurfaceSample s;
    vec4 texel=akLandSurface(viewPosition,viewNormal,texcoord,true,s);
    vec3 base=akBaseColor(texel)*plantTint;
#else
    if(surface.pages.w!=0u && !akOwnedQuad(surface.pages.w)) discard;
    bool meadow=pineFrame.x< -2.5;
    bool blade=pineFrame.x< -3.5;
    vec4 texel;
    if(meadow) {
        float distanceXZ=length(viewPosition);
        float farField=smoothstep(21.,94.,distanceXZ);
        if(blade) texel=vec4(1);
        else {
            vec2 uv=akSurfaceUV(texcoord);
#ifdef AK_VIRTUAL
            texel=akSampleDiffuse(texcoord);
#else
            texel=texture(diffuseMap,uv,akPlantMipOffset()+mix(.04,.23,farField));
#endif
            // Atlas coverage is unscaled for meadow mips. Track the transition
            // from a resolved edge to the mean blade area without stochastic
            // alpha tests, which turn slight view changes into on/off flashes.
            float cutoff=mix(.47,.315,smoothstep(8.,39.,distanceXZ))-.038*farField;
            if(texel.a<cutoff) discard;
        }
        vec3 col=akBaseColor(texel)*plantTint;
        if(pineFrame.y<.5) {
            float hay=smoothstep(.62,1.25,col.r/max(.004,col.g));
            float v=dot(col,vec3(.28,.61,.11));
            vec3 tint=mix(vec3(.56,.94,.33),vec3(1.13,.936,.49),hay);
            float body=blade ? .68 : 1.02;
            float rough=clamp(v*body,0.,.59);
            col=tint*(.022+rough*.77);
            // At distance, skylight and the soil colour show through
            // subpixel grass. Match the ground response between clumps.
            vec3 bed=mix(vec3(.104,.159,.055),vec3(.211,.196,.081),hay);
            float partial=blade ? 0. : 1.-smoothstep(.32,.80,texel.a);
            float area=1.-(1.-farField*.70)*(1.-partial*.45);
            col=mix(col,bed,area);
            if(pineFrame.y>.1) col*=vec3(.74,.81,.64);
        }
        baseMetal=vec4(col,0.);
        vec3 up=normalize(viewNormal);
        normalRoughness=vec4(encodeNormal(up),.91,1.);
        vec3 fill=vec3(0);
        if(akWord(6336u)!=0u) {
            // Forward+ defers only the key light. Preserve the ambient and
            // local terms on shadowed tufts, matching the deferred normal.
            vec3 v=normalize(-viewPosition);
            up=normalize(up+v*max(0.,.105-dot(up,v)));
            fill=akRadiance(viewPosition,up,col,.91,0.,1.,vec3(0));
        }
        emissiveCoverage=vec4(fill,-3.);
#ifdef AK_OBJECT_ID
        visibleId=objectId;
#endif
        return;
    }
    AkSurfaceSample s;
    if ((uint(surface.maps.z)&16u)!=0u) {
        texel = akLandSurface(viewPosition,viewNormal,texcoord,(uint(surface.maps.z)&32u)!=0u,s);
    } else {
#ifdef AK_VIRTUAL
        texel=akSampleDiffuse(texcoord);
#else
        float leafBias=pineFrame.x==-2. ? akPlantMipOffset() : 0.;
        texel=texture(diffuseMap,akSurfaceUV(texcoord),leafBias);
#endif
        // All alpha-tested mesh passes use the same coverage-preserving mips.
        // Compute normal variation before killing helper lanes on a cutout.
        s = akReadSurface(viewPosition,viewNormal,texcoord);
    }
    if (pineFrame.x==-2.) {
        vec3 dx=dFdx(s.n),dy=dFdy(s.n);
        float variance=min(.16,.10*(dot(dx,dx)+dot(dy,dy)));
        float r2=s.roughness*s.roughness;
        s.roughness=sqrt(sqrt(min(1.,r2*r2+variance)));
    }
    if (plantAtlas==0u && texel.a<.5) discard;

    vec3 base = akBaseColor(texel)*plantTint;
    float alpha = texel.a;
    if (pineFrame.x>=0.0) {
        vec3 rgb;
        vec3 sample_=akPineResolve(texcoord,pineFrame,plantAtlas,rgb);
        vec3 up=normalize(viewNormal);
        vec3 right=normalize(cross(-viewPosition,up));
        vec3 front=cross(up,right);
        s.n=normalize(right*sample_.x+up*sample_.y+front*sqrt(max(.001,1.0-dot(sample_.xy,sample_.xy))));
        if(plantAtlas!=0u) { base=rgb; s.roughness=.83; s.metallic=0.; }
        else base=sample_.z<.002 ? vec3(.19,.085,.039) : base*(.46+.54*sample_.z);
    } else akGraph(texcoord,viewPosition,viewNormal,s,base,alpha);
#endif
    akDecals(viewPosition,s,base);
    // A visible slope can have a smoothed or mapped normal behind the
    // horizon. Keep its tangent component and leave a small positive N.V
    // through octahedral quantization so two-sided lighting never flips it.
    if ((uint(surface.maps.z)&64u)!=0u) {
        vec3 v=akUnit(-viewPosition,vec3(0,0,-1));
        float nv=dot(s.n,v);
        if (nv<.04) s.n=normalize(s.n+v*(.04-nv));
    }
    float tag=motionKey;
#ifndef AK_LAND_OPAQUE
    if(pineFrame.x==-2. || pineFrame.x==-1.5) {
        bool leaf=pineFrame.x==-2.;
        vec4 optics=unpackUnorm4x8(plantOptics.x)*vec4(4.,2.,2.,2.);
        float sky=clamp(skyAccess,0.,1.);
        float cavity=1.;
        if((uint(surface.maps.z)&2u)!=0u)
            cavity=akMapSample(metalRoughMap,akSurfaceUV(texcoord),2u).r;
        float access=max(.21,1.-optics.y*(1.-sky)*.53);
        s.ao*=access*mix(.52,1.,cavity);
        vec3 ambient=akWord(6290u)==0u ? vec3(.16) : vec3(akFloat(6317u),akFloat(6318u),akFloat(6319u));
        if(leaf) {
            vec4 underside=unpackUnorm4x8(plantOptics.y);
            if(dot(viewNormal,viewPosition)>0.) {
                // TreeGen authors the back as a tint, not an emissive colour.
                base*=mix(vec3(1.),pow(underside.rgb,vec3(2.2))*1.47,underside.a);
                s.roughness=mix(s.roughness,.82,.35);
            }
            // A thin blade has stronger transmission than its raised ribs.
            // No assumption about the hue of an autumn leaf or a needle.
            float thin=clamp(.32+.73*cavity-.30*s.roughness,.2,1.);
            tag=-4.-min(3.9,optics.x*thin);
            base*=mix(.90,1.06,sky);
            s.emission+=optics.z*ambient*base*vec3(.90,1.02,.78)*(.38+.46*sky);
        } else {
            vec3 restored=akBaseColor(texel)*sqrt(max(plantTint,vec3(0)));
            base=mix(base,restored,min(1.,optics.w*.82));
            s.emission+=optics.w*optics.z*ambient*base*vec3(1.32,1.09,.82)*(.85-.38*sky);
            tag=-8.;
        }
    } else if(plantAtlas!=0u) {
        tag=-2.;
    } else
#endif
    if(akWord(6290u)==2u && abs(s.roughness-.954)<.001) {
        vec3 q=vec3(akFloat(6292u),akFloat(6293u),akFloat(6294u));
        vec3 w=viewPosition+2.*cross(q,cross(q,viewPosition)+akFloat(6295u)*viewPosition);
        w+=vec3(akFloat(6296u),akFloat(6297u),akFloat(6298u));
        float a=akNoise(w.xz*.19,912u);
        float b=akNoise(w.xz*vec2(.78,1.9)+a,291u);
        float c=akNoise(w.xz*vec2(4.,1.7),19u);
        float d=akNoise(w.xz*vec2(5.,13.),809u);
        float e=akNoise(w.xz*24.,811u);
        vec2 footprint=fwidth(w.xz);
        float broad=max(footprint.x,footprint.y);
        float fine=1.-smoothstep(.018,.075,broad);
        float stems=1.-smoothstep(.45,1.4,max(footprint.x*5.,footprint.y*13.));
        float mottling=(a-.5)*.31+(b-.5)*.41+(c-.5)*.41+(d-.5)*.48*stems+(e-.5)*.42*fine;
        float hay=smoothstep(.66,1.21,a*.53+b*.41+c*.18+mix(.5,d,stems)*.19);
        vec3 alp=mix(vec3(.099,.153,.045),vec3(.207,.19,.063),smoothstep(.067,.27,base.r));
        base=mix(alp,vec3(.29,.256,.112),hay*.73)*(1.+mottling);
        base*=mix(.52,1.05,smoothstep(.02,3.8,w.y));
        base=mix(vec3(.068,.065,.028)*(1.+mottling),base,smoothstep(.01,.46,w.y));
        s.roughness=.97;
    }
#ifdef AK_OBJECT_ID
    // Share the exact coverage, displacement, LOD and alpha tests with color.
    visibleId=objectId;
#endif
    baseMetal = vec4(base, s.metallic);
    normalRoughness = vec4(encodeNormal(s.n), s.roughness, s.ao);
    // Keep material outputs for Film, reflections and AKARI. In Forward+
    // the HDR attachment carries the lit surface and the same motion key.
    vec3 rgb=clamp(s.emission,0.0,65504.0);
    if (akWord(6336u)!=0u)
        rgb=akRadiance(viewPosition,s.n,base,s.roughness,s.metallic,s.ao,rgb);
    // Carry the terrain bit in the sign of nonnegative HDR red. Offset by
    // one normal FP16 minimum so black survives zero/subnormal flushing.
    // Both lighting consumers use texelFetch. Leave the motion key intact.
    if ((uint(surface.maps.z)&64u)!=0u) rgb.r=-(rgb.r+1./16384.);
    emissiveCoverage = vec4(rgb,tag);
}
