from readtg import *
from rawpng import save
import ctypes as ct
from scipy.ndimage import distance_transform_edt
project=ct.CDLL('./project.so').project
project.argtypes=[ct.c_int]*5+[ct.c_void_p]*5+[ct.c_int]*2+[ct.c_void_p]*2
project.restype=None
all_={}
for angle in (0,67,133):
 for f in sorted(Path('plants').glob('*.treegen')):
    h,m,l=parse(f)
    mesh=l[0]['leaf'];tex=m['leaf'][0]
    ax,ay=np.deg2rad([6 if f.stem in ('Daisy','Poppy') else 2,angle]);c,s=np.cos(ay),np.sin(ay)
    M=np.array([[c,0,s],[0,1,0],[-s,0,c]],np.float32)
    c,s=np.cos(ax),np.sin(ax)
    M=np.array([[1,0,0],[0,c,-s],[0,s,c]],np.float32)@M
    p=np.ascontiguousarray(mesh['p']@M.T);n=np.ascontiguousarray(mesh['n']@M.T)
    dx=np.max(np.abs(p[:,0]))*2.045;top=p[:,1].max()*1.022;base=min(-.006,p[:,1].min()*1.03);dy=top-base
    p[:,0]=p[:,0]/dx+.5;p[:,1]=(top-p[:,1])/dy
    pix=512
    a=np.zeros((pix,pix,4),np.uint8)
    project(pix,pix,4,len(p),len(mesh['i']),*(x.ctypes.data for x in (p,n,mesh['c'],mesh['uv'],mesh['i'])),tex.shape[1],tex.shape[0],tex.ctypes.data,a.ctypes.data)
    dist,ix=distance_transform_edt(a[:,:,3]==0,return_indices=True)
    mask=(dist>0)&(dist<=10)
    a[mask,:3]=a[ix[0][mask],ix[1][mask],:3]
    name=f.stem+('' if not angle else '_'+str(angle))
    all_[name]={'width':float(dx),'height':float(dy),'base':float(base),'top':float(top),'coverage':float(np.mean(a[:,:,3])/255)}
    save('cards/'+name+'.png',a)
    print(name,round(dx,2),round(dy,2),round(all_[name]['coverage'],4),flush=True)
 Path('cards/dimensions.json').write_text(json.dumps(all_,indent=2))
