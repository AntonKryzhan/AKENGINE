#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>
#include <array>
using std::max; using std::min;
struct P {float x,y,z;};
struct V {float x,y,z;};
struct UV {float u,v;};
struct RGB {float r,g,b;};
extern "C" void project(int w,int h,int ss,int n,int tris,const P *p,const P *normals,const RGB *colors,const UV *uv,const uint32_t *indices,int tw,int th,const uint8_t *tex,uint8_t *out) {
    int W=w*ss,H=h*ss;
    std::vector<V> vertices(n);
    std::vector<float> z(W*H,-1e9f);
    std::vector<RGB> target(W*H);
    float lut[256];
    for(int q=0;q<256;q++){float s=q/255.f;lut[q]=s<=.04045f?s/12.92f:std::pow((s+.055f)/1.055f,2.4f);}
    for(int i=0;i<n;i++)vertices[i]={p[i].x*W,p[i].y*H,p[i].z};
    for(int i=0;i<tris;i++){
        auto a=indices[3*i],b=indices[3*i+1],c=indices[3*i+2];
        V A=vertices[a],B=vertices[b],C=vertices[c];
        float bx=B.x-A.x,by=B.y-A.y,cx=C.x-A.x,cy=C.y-A.y;
        float area=bx*cy-cx*by;
        if(std::abs(area)<1e-10)continue;
        float ia=1/area;
        int x0=max(0,(int)std::floor(min({A.x,B.x,C.x}))),x1=min(W-1,(int)std::floor(max({A.x,B.x,C.x})));
        int y0=max(0,(int)std::floor(min({A.y,B.y,C.y}))),y1=min(H-1,(int)std::floor(max({A.y,B.y,C.y})));
        float nx=normals[a].x,ny=normals[a].y,nz=normals[a].z;
        float tone=.73f+.29f*std::abs(-.47f*nx+.79f*ny+.38f*nz);
        for(int y=y0;y<=y1;y++)for(int x=x0;x<=x1;x++){
            float dx=x+.5f-A.x,dy=y+.5f-A.y;
            float u=(dx*cy-dy*cx)*ia;
            float v=(dy*bx-dx*by)*ia;
            float q=1-u-v;
            if(u<0||v<0||q<0)continue;
            int pixel=y*W+x;
            float depth=q*A.z+u*B.z+v*C.z;
            if(depth<=z[pixel])continue;
            float sx=tw*(q*uv[a].u+u*uv[b].u+v*uv[c].u);
            float sy=th*(q*uv[a].v+u*uv[b].v+v*uv[c].v);
            int k=4*(max(0,min((int)sx,tw-1))+tw*max(0,min((int)sy,th-1)));
            if(tex[k+3]<100)continue;
            float t=1-(y+.5f)/H;
            float light=tone*(.42f+.66f*min(1.f,t*1.35f));
            z[pixel]=depth;
            RGB& color=target[pixel];
            color.r=light*lut[tex[k]]*(q*colors[a].r+u*colors[b].r+v*colors[c].r);
            color.g=light*lut[tex[k+1]]*(q*colors[a].g+u*colors[b].g+v*colors[c].g);
            color.b=light*lut[tex[k+2]]*(q*colors[a].b+u*colors[b].b+v*colors[c].b);
        }
    }
    auto srgb=[](float v)->uint8_t {v=max(0.f,min(v,1.f));return (uint8_t)std::round(255*(v<.0031308f?v*12.92f:1.055f*std::pow(v,1/2.4f)-.055f));};
    for(int y=0;y<h;y++)for(int x=0;x<w;x++){
        RGB acc={};
        int cnt=0;
        for(int j=0;j<ss;j++)for(int i=0;i<ss;i++){
            int t=(y*ss+j)*W+x*ss+i;
            if(z[t]==-1e9f)continue;
            RGB s=target[t];acc.r+=s.r;acc.g+=s.g;acc.b+=s.b;cnt++;
        }
        int k=(y*w+x)*4;
        if(cnt>0){
            out[k]=srgb(acc.r/cnt);
            out[k+1]=srgb(acc.g/cnt);
            out[k+2]=srgb(acc.b/cnt);
            out[k+3]=uint8_t(std::round(255.f*cnt/(ss*ss)));
        }
    }
}
