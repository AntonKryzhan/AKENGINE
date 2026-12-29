from pathlib import Path
import numpy as np
from rawpng import save
import json,ctypes as ct
from scipy.ndimage import distance_transform_edt
project=ct.CDLL('./project.so').project
project.argtypes=[ct.c_int]*5+[ct.c_void_p]*5+[ct.c_int]*2+[ct.c_void_p]*2
project.restype=None
m=np.load('../turf/meadow.npz')
x,y,z=m['verts'][:,1,:].T
rng=np.random.default_rng(2160)
meta={}
imgs=[]
patches=[(-.6,.33,39),(.34,-.6,55),(.8,.21,61),(-.38,-.3,70),
         (-.16,.47,342),(.12,-.61,415),(.25,.34,374),(-.21,-.22,458)]
for n,(cx,cz,num) in enumerate(patches):
    extent=(.17,.125) if n<4 else (.535,.24)
    take=np.flatnonzero((abs(x-cx)<extent[0])&(abs(z-cz)<extent[1]))
    take=rng.choice(take,num,replace=False)
    mesh={name:np.ascontiguousarray(m[name][take]) for name in m.files}
    p=mesh['verts']
    p[:,:,0]-=cx
    if n>=4:
        # Preserve the projected blades along a sloped hillside by tapering
        # only the outside of each strip. Individual heights still vary.
        s=p[:,1,0]
        p[:,:,1]*=(1.0-.28*np.maximum(0.,(abs(s)-.33)*5)**2+.069*np.sin(13*s+.83*n))[:,None]
    dx=np.max(np.abs(p[:,:,0]))*2.045;top=p[:,:,1].max()*1.022;base=-.006;dy=top-base
    p[:,:,0]=p[:,:,0]/dx+.5;p[:,:,1]=(top-p[:,:,1])/dy
    idx=mesh['indices']+19*np.arange(num,dtype='uint32')[:,None,None]
    w,h=384,512
    a=np.zeros((h,w,4),np.uint8)
    tex=np.full((1,1,4),255,dtype='uint8')
    project(w,h,4,p.size//3,idx.size//3,*(v.ctypes.data for v in (p,mesh['normal'],mesh['color'],mesh['uv'],idx)),1,1,tex.ctypes.data,a.ctypes.data)
    dist,ix=distance_transform_edt(a[:,:,3]==0,return_indices=True)
    mask=(dist>0)&(dist<=10)
    a[mask,:3]=a[ix[0][mask],ix[1][mask],:3]
    name='Stalk'+str(n)
    meta[name]=dict(width=float(dx),height=float(dy),base=base,top=float(top),coverage=float(a[:,:,3].mean()/255))
    save(name+'.png',a);imgs.append(a)
    print(name,meta[name])
Path('dimensions.json').write_text(json.dumps(meta,indent=2))
from PIL import Image
img=Image.fromarray(np.hstack(imgs))
img.thumbnail((1140,640));bg=Image.new('RGB',img.size,(61,72,37));bg.paste(img,mask=img.split()[3]);bg.save('preview.png')
