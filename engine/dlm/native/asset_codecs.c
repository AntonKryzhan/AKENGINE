// Memory-only codec boundary. ufbx and stb_image are used under their public domain alternatives.
#include "ufbx.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#define STBI_ONLY_JPEG
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 16384
#define STB_IMAGE_IMPLEMENTATION
#include "stb_image.h"

typedef struct {
    uint32_t mode, width, height, error;
    const uint8_t *bytes;
    size_t length;
    uint32_t *pixels;
    size_t count;
    void *packet;
} request;

static uint32_t be16(const uint8_t *p) { return p[0]*256u+p[1]; }
static uint32_t be32(const uint8_t *p) { return be16(p)*65536u+be16(p+2); }

// Photoshop v1 merged RGB, 8 bits, exactly RGB or RGBA. Check every PackBits row.
static int psd(request *r)
{
    const uint8_t *b = r->bytes;
    size_t n = r->length;
    if (n < 40 || be16(b+4) != 1 || be16(b+22) != 8 || be16(b+24) != 3) return -1;
    uint32_t ch = be16(b+12), h = be32(b+14), w = be32(b+18);
    if (ch < 3 || ch > 4 || !w || !h || w > 16384 || h > 16384 || w*h > 16777216) return -1;
    size_t p = 26;
    for (int i = 0; i < 3; i++) {
        if (n-p < 4 || be32(b+p) > n-p-4) return -1;
        p += 4 + be32(b+p);
    }
    if (n-p < 2 || be16(b+p) > 1) return -1;
    int rle = be16(b+p);
    p += 2;
    if (n-p < (rle ? 2 : w)*ch*h) return -1;
    if (r->mode == 1) { r->width=w; r->height=h; r->count=w*h; return 0; }
    if (r->count != w*h || !r->pixels) return -1;
    memset(r->pixels, 255, 4*r->count);
    const uint8_t *rows = b+p;
    if (rle) p += 2*ch*h;
    for (uint32_t c=0; c<ch; c++) for (uint32_t y=0; y<h; y++) {
        uint8_t *dst = (uint8_t*)r->pixels + 4*y*w+c;
        size_t len = rle ? be16(rows+2*(c*h+y)) : w;
        if (len > n-p) return -1;
        size_t end=p+len, x=0;
        while (p<end) {
            unsigned code = rle ? b[p++] : 0;
            if (code == 128) continue;
            unsigned size = code<128 ? code+1 : 257-code;
            if (size > w-x || (code<128 ? size : 1) > end-p) return -1;
            for (unsigned i=0;i<size;i++) dst[4*x++] = code<128 ? b[p++] : b[p];
            if (code>128) p++;
        }
        if (x != w) return -1;
    }
    return 0;
}

static int image(request *r)
{
    if (memcmp(r->bytes,"8BPS",4)==0) return psd(r);
    if (be16(r->bytes)!=0xffd8) return -1;
    int w,h,ch;
    if (!stbi_info_from_memory(r->bytes,(int)r->length,&w,&h,&ch) ||
        w<1 || h<1 || w>16384 || h>16384 || w*h>16777216) return -1;
    if (r->mode == 1) { r->width=w; r->height=h; r->count=w*h; return 0; }
    if (r->count != (size_t)w*h || !r->pixels) return -1;
    unsigned char *rgba = stbi_load_from_memory(r->bytes,(int)r->length,&w,&h,&ch,4);
    if (!rgba || w!=(int)r->width || h!=(int)r->height) { stbi_image_free(rgba); return -1; }
    memcpy(r->pixels,rgba,4*r->count);
    stbi_image_free(rgba);
    return 0;
}

// Private word stream, generated here only. No file-supplied lengths reach the DLM reader.
typedef struct { uint32_t *words; size_t n, cap; int failed; } stream;
static void emit(stream *s, uint32_t v)
{
    if (s->failed) return;
    if (s->n == s->cap) {
        if (s->cap >= 67108864) { s->failed=1; return; }
        size_t cap = s->cap ? s->cap*2 : 4096;
        void *mem = realloc(s->words,cap*4);
        if (!mem) { s->failed=1; return; }
        s->words=mem; s->cap=cap;
    }
    s->words[s->n++]=v;
}
static void real(stream *s, double value)
{
    float f = (float)value;
    if (!isfinite(f)) { s->failed=1; return; }
    uint32_t u;
    memcpy(&u,&f,4);
    emit(s,u);
}
static void bytes(stream *s, const void *data, size_t len)
{
    if (len > 67108864) { s->failed=1; return; }
    emit(s,(uint32_t)len);
    for (size_t i=0; i<len && !s->failed; i+=4) {
        uint32_t v=0;
        memcpy(&v,(const char*)data+i,len-i<4 ? len-i : 4);
        emit(s,v);
    }
}
static void transform(stream *s, const ufbx_matrix *m)
{
    ufbx_transform t = ufbx_matrix_to_transform(m);
    for (int i=0;i<3;i++) real(s,t.translation.v[i]);
    for (int i=0;i<4;i++) real(s,t.rotation.v[i]);
    for (int i=0;i<3;i++) real(s,t.scale.v[i]);
}
static int materials(stream *s, const ufbx_scene *scene)
{
    if (scene->materials.count > 4096) return 0;
    emit(s,(uint32_t)scene->materials.count);
    for (size_t i=0; i<scene->materials.count && !s->failed; i++) {
        ufbx_material *m=scene->materials.data[i];
        ufbx_material_map map=m->pbr.base_color;
        if (!map.has_value && !map.texture) map=m->fbx.diffuse_color;
        for (int k=0;k<3;k++) real(s,map.has_value ? map.value_vec3.v[k] : 1.0);
        ufbx_texture *t=map.texture_enabled ? map.texture : NULL;
        if (!t) { bytes(s,NULL,0); bytes(s,NULL,0); continue; }
        ufbx_string file=t->relative_filename.length ? t->relative_filename : t->filename;
        if (file.length>4096 || (!file.length && !t->content.size)) return 0;
        bytes(s,file.data,file.length);
        bytes(s,t->content.data,t->content.size);
    }
    return !s->failed;
}

typedef struct { uint32_t node; int rigid; } joint;
static const ufbx_matrix *world(const ufbx_scene *scene, joint j)
{
    ufbx_node *node=scene->nodes.data[j.node];
    return j.rigid ? &node->geometry_to_world : &node->node_to_world;
}
static int part(stream *s, ufbx_node *node, uint32_t base)
{
    ufbx_mesh *m=node->mesh;
    ufbx_skin_deformer *skin=m->skin_deformers.count ? m->skin_deformers.data[0] : NULL;
    if (m->skin_deformers.count>1 || (skin && skin->skinning_method>UFBX_SKINNING_METHOD_RIGID) ||
        !m->vertex_position.exists || !m->vertex_normal.exists ||
        m->num_indices>4194304 || m->num_triangles>4194304 || m->max_face_triangles>65536) return 0;
    emit(s,(uint32_t)m->num_indices);
    for (size_t k=0;k<m->num_indices && !s->failed;k++) {
        ufbx_vec3 p=ufbx_get_vertex_vec3(&m->vertex_position,k), n=ufbx_get_vertex_vec3(&m->vertex_normal,k);
        ufbx_vec2 uv={0};
        if (m->vertex_uv.exists) uv=ufbx_get_vertex_vec2(&m->vertex_uv,k);
        for (int j=0;j<3;j++) real(s,p.v[j]);
        for (int j=0;j<3;j++) real(s,n.v[j]);
        real(s,uv.x); real(s,uv.y);
        uint32_t v=m->vertex_indices.data[k];
        ufbx_skin_vertex sv={0};
        if (skin && v<skin->vertices.count) sv=skin->vertices.data[v];
        unsigned count=sv.num_weights>8 ? 8 : sv.num_weights;
        double total=0;
        for (unsigned j=0;j<count;j++) total+=skin->weights.data[sv.weight_begin+j].weight;
        if (!(total>0)) { emit(s,1); emit(s,base); real(s,1); continue; }
        emit(s,count);
        for (unsigned j=0;j<count;j++) {
            ufbx_skin_weight w=skin->weights.data[sv.weight_begin+j];
            if (w.cluster_index>=skin->clusters.count || w.weight<0) return 0;
            emit(s,base+1+w.cluster_index); real(s,w.weight/total);
        }
    }
    if (s->failed) return 0;
    uint32_t *idx=malloc((m->max_face_triangles*3+1)*sizeof(uint32_t));
    if (!idx) return 0;
    size_t at=s->n;
    emit(s,0);
    for (size_t i=0;i<m->faces.count && !s->failed;i++) {
        ufbx_face face=m->faces.data[i];
        if (face.num_indices<3) continue;
        uint32_t slot=m->face_material.count ? m->face_material.data[i] : 0;
        ufbx_material *mat=slot<node->materials.count ? node->materials.data[slot] : NULL;
        uint32_t count=ufbx_triangulate_face(idx,3*m->max_face_triangles,m,face);
        for (uint32_t k=0;k<count;k++) {
            emit(s,mat ? 1+mat->typed_id : 0);
            for (int j=0;j<3;j++) emit(s,idx[3*k+j]);
        }
    }
    free(idx);
    if (s->failed) return 0;
    s->words[at]=(uint32_t)((s->n-at-1)/4);
    return 1;
}

static int model(stream *s, const ufbx_scene *scene)
{
    if (!materials(s,scene) || scene->nodes.count>65536 || scene->anim_stacks.count>128) return 0;
    joint joints[4096];
    uint32_t count=0, parts=0;
    size_t at=s->n;
    emit(s,0);
    for (size_t i=0;i<scene->nodes.count;i++) {
        ufbx_node *node=scene->nodes.data[i];
        ufbx_mesh *mesh=node->mesh;
        if (!mesh || !mesh->num_triangles) continue;
        parts++;
        ufbx_skin_deformer *skin=mesh->skin_deformers.count ? mesh->skin_deformers.data[0] : NULL;
        size_t n=skin ? skin->clusters.count : 0;
        if (n>=4096-count) return 0;
        for (size_t j=0;j<=n;j++) {
            ufbx_skin_cluster *c=j ? skin->clusters.data[j-1] : NULL;
            if (c && !c->bone_node) return 0;
            joint bone={c ? c->bone_node->typed_id : node->typed_id, !c};
            joints[count++]=bone;
            transform(s,world(scene,bone));
            const ufbx_matrix *inv=c ? &c->geometry_to_bone : &ufbx_identity_matrix;
            for (int k=0;k<12;k++) real(s,inv->v[k]);
        }
    }
    if (!count || s->failed) return 0;
    s->words[at]=count;
    emit(s,parts);
    uint32_t base=0;
    for (size_t i=0;i<scene->nodes.count;i++) {
        ufbx_node *node=scene->nodes.data[i];
        ufbx_mesh *mesh=node->mesh;
        if (!mesh || !mesh->num_triangles) continue;
        if (!part(s,node,base)) return 0;
        base+=1+(mesh->skin_deformers.count ? (uint32_t)mesh->skin_deformers.data[0]->clusters.count : 0);
    }
    at=s->n;
    emit(s,0);
    if (s->failed) return 0;
    // Sample evaluated world transforms, including pivots, parent rotation and constraints.
    size_t poses=0;
    for (size_t i=0;i<scene->anim_stacks.count;i++) {
        ufbx_anim_stack *a=scene->anim_stacks.data[i];
        double duration=a->time_end-a->time_begin;
        if (duration<=0) continue;
        if (!isfinite(duration) || duration>600 || a->name.length>4096) return 0;
        uint32_t steps=(uint32_t)ceil(duration*30.0);
        poses+=(steps+1)*scene->nodes.count;
        if (poses>8000000 || !steps) return 0;
        s->words[at]++;
        bytes(s,a->name.data,a->name.length);
        real(s,duration); emit(s,steps);
        ufbx_evaluate_opts opts={0};
        opts.temp_allocator.memory_limit=opts.result_allocator.memory_limit=268435456;
        for (uint32_t frame=0;frame<=steps;frame++) {
            ufbx_scene *pose=ufbx_evaluate_scene(scene,a->anim,a->time_begin+duration*frame/steps,&opts,NULL);
            if (!pose) return 0;
            for (size_t j=0;j<count;j++) transform(s,world(pose,joints[j]));
            ufbx_free_scene(pose);
            if (s->failed) return 0;
        }
    }
    return 1;
}

int32_t ak_codecs_v1(request *r, size_t size)
{
    if (!r || size!=sizeof(*r) || !r->bytes || r->length<4 || r->length>268435456) return -1;
    if (r->mode==1 || r->mode==2) return image(r);
    if (r->mode==4) {
        if (!r->packet || !r->pixels) { free(r->packet); return -1; }
        memcpy(r->pixels,r->packet,r->count*4);
        free(r->packet); r->packet=NULL;
        return 0;
    }
    if (r->mode!=3) return -1;
    ufbx_load_opts opt={0};
    opt.file_format=UFBX_FILE_FORMAT_FBX;
    opt.load_external_files=false;
    opt.generate_missing_normals=true;
    opt.target_axes=ufbx_axes_right_handed_y_up;
    opt.target_unit_meters=1;
    opt.node_depth_limit=256;
    opt.temp_allocator.memory_limit=opt.result_allocator.memory_limit=268435456;
    opt.geometry_transform_handling=UFBX_GEOMETRY_TRANSFORM_HANDLING_HELPER_NODES;
    ufbx_error error;
    ufbx_scene *scene=ufbx_load_memory(r->bytes,r->length,&opt,&error);
    if (!scene) { r->error=(uint32_t)error.type; return -1; }
    stream s={0};
    int ok=model(&s,scene);
    ufbx_free_scene(scene);
    if (!ok || s.failed) { free(s.words); r->error=100; return -1; }
    r->packet=s.words; r->count=s.n;
    return 0;
}

// Fail atomically on a destination collision, including a concurrent import.
#include <stdio.h>
#include <errno.h>
#ifdef _WIN32
#include <windows.h>
#endif
int32_t ak_create_asset_v1(const uint8_t *path, size_t n, const uint8_t *data, size_t size)
{
    if (!path || !n || n>32767 || memchr(path,0,n)) return EINVAL;
#ifdef _WIN32
    wchar_t file[32768];
    int len=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,(const char*)path,(int)n,file,32767);
    if (!len) return EINVAL;
    file[len]=0;
    FILE *f=_wfopen(file,L"wbx");
#else
    char file[32768];
    memcpy(file,path,n); file[n]=0;
    FILE *f=fopen(file,"wbx");
#endif
    if (!f) return errno ? errno : EIO;
    int ok=!size || fwrite(data,1,size,f)==size;
    if (fclose(f)!=0) ok=0;
    if (!ok) {
#ifdef _WIN32
        _wremove(file);
#else
        remove(file);
#endif
        return EIO;
    }
    return 0;
}
