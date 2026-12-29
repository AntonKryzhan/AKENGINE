// One workgroup owns a complete job. LOD words and bit planes live at the
// original scene offsets. No new bindings, CPU counts or cross-group atomics.
#include "dlm_compact.glsl"

bool dlmSelected(uint i, uint choices, uint lod, bool planes) {
    if (planes) return (word(choices+(i>>5u)) & (1u<<(i&31u)))!=0u;
    return dlmPredicate(i,word(choices+i),lod,~lod)!=0u;
}

void emitDraw(uint lane, uint group, vec2 tangent) {
    uint job=word(3114)+group*20u;
    uint lod=word(job+9u);
    if (lod==0xffffffffu) { emitTerrain(lane,job,tangent); return; }
    uint n=word(job+1u);
    if (n==0u || n>2048u) {
        if (lane==0u) command(job,0u,0u);
        return;
    }
    uint objects=word(job), choices=word(job+2u), list=data[1]+word(job+4u);
    bool cluster=word(job+10u)!=0u, planes=word(job+11u)!=0u;
    if (n==1u) {
        if (lane!=0u) return;
        bool selected=dlmSelected(0u,choices,lod,planes);
        bool keep=selected && (!cluster || visibleCluster(objects,job,tangent));
        if (keep) data[list]=objects;
        command(job,uint(keep),uint(cluster && selected));
        return;
    }

    // Reindex by actual subgroup coordinates. Physical lane order need not
    // coincide with gl_LocalInvocationIndex. Each bit still means source ID.
    uint pos=dlmLane();
    uint blocks=(n+31u)/32u;
    uint bits=0u;
    if (planes && !cluster) {
        if (pos<blocks) bits=word(choices+pos);
    } else {
        if (pos==0u) tested=0u;
        uint checks=0u;
#ifdef AK_DLM_SUBGROUP
        if (gl_NumSubgroups*gl_SubgroupSize==64u && gl_SubgroupSize>=32u) {
            barrier();
            for (uint first=0u;first<n;first+=64u) {
                uint i=first+pos;
                bool keep=i<n && dlmSelected(i,choices,lod,planes);
                if (cluster && keep) {
                    ++checks;
                    keep=visibleCluster(dlmProject(i,objects,16u),job,tangent);
                }
                uvec4 votes=subgroupBallot(keep);
                if (gl_SubgroupInvocationID==0u) {
                    masks[i>>5u]=votes.x;
                    if (gl_SubgroupSize==64u) masks[(i>>5u)+1u]=votes.y;
                }
            }
            checks=subgroupAdd(checks);
            if (gl_SubgroupInvocationID!=0u) checks=0u;
        } else
#endif
        {
            masks[pos]=0u;
            barrier();
            for (uint i=pos;i<n;i+=64u) {
                if (!dlmSelected(i,choices,lod,planes)) continue;
                if (cluster) {
                    ++checks;
                    if (!visibleCluster(dlmProject(i,objects,16u),job,tangent)) continue;
                }
                atomicOr(masks[i>>5u],1u<<(i&31u));
            }
        }
        if (checks!=0u) atomicAdd(tested,checks);
        barrier();
        if (pos<blocks) bits=masks[pos];
    }
    if (pos+1u==blocks && (n&31u)!=0u) bits&=(1u<<(n&31u))-1u;
    uint count=bitCount(bits);
    uint end=count;
    if (blocks>1u) end=dlmScan(pos,count,blocks);
    if (pos+1u==blocks) command(job,end,cluster ? tested : 0u);
    if (pos>=blocks) return;
    uint dest=list+end-count;
    while (bits!=0u) {
        uint i=pos*32u+uint(findLSB(bits));
        data[dest++]=dlmProject(i,objects,16u);
        bits&=bits-1u;
    }
}
