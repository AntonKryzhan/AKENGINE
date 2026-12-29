"""Cook a tile from native TreeGen geometry, flower coverage and true plant dimensions."""
import json,struct,hashlib
import numpy as np
from pathlib import Path
from PIL import Image
rng=np.random.default_rng(692351)
root=Path(__file__).parent.resolve()
cards=root/'grass/cards'
sizes=json.loads((cards/'dimensions.json').read_text())
stalks=root/'grass/stalks'
sizes.update(json.loads((stalks/'dimensions.json').read_text()))
kinds=['Stalk0','Stalk1','Stalk2','Stalk3','Timothy','Hay','Hairgrass','Rye','Straw','Meadow','Reed','Fescue','Daisy','Poppy','Daisy_133','Poppy_67','Stalk4','Stalk5','Stalk6','Stalk7']
width=432
atlas=np.zeros((5*width,4*width,4),'uint8')
for i,name in enumerate(kinds):
 pic=Image.open((stalks if name.startswith('Stalk') else cards)/(name+'.png')).convert('RGBA').resize((width-6,width-6),Image.Resampling.LANCZOS)
 x=width*(i%4);y=width*(i//4)
 atlas[y+3:y+width-3,x+3:x+width-3]=np.asarray(pic)
nmap=np.array([[[128,128,255,255]]],np.uint8)
rough=np.array([[[255,237,0,255]]],np.uint8)
def interp(k):return np.array([sizes[name][k] for name in kinds])
def flowers():
 x=rng.uniform(-4,4,(1980,2))
 ids=rng.choice([0,1,2,3,4,5,6,7,8,9,11],len(x),p=[.23,.23,.22,.21,.019,.005,.012,.018,.006,.029,.021])
 # Irregular clumps of oxeye daisies and field poppies.
 centers=rng.uniform(-3.85,3.85,(11,2))
 for j,pt in enumerate(centers):
  num=rng.integers(2,7)
  ids=np.r_[ids,rng.choice([12,14] if j%4 else [13,15],num)]
  x=np.vstack([x,pt+rng.normal(0,.27,(num,2))])
 x=np.vstack([x,rng.uniform(-4,4,(158,2))])
 ids=np.r_[ids,np.full(158,10)]
 return x,ids
offsets,plants=flowers()
count=len(plants)
seed=rng.random(count)
az=rng.uniform(-1.35,1.35,count)
def field(lod):
 reed=plants==10
 flower=plants>=12
 # Nested samples preserve roots across levels. At long distances the
 # individual clusters become full Studio strips instead of empty cards.
 keep=seed<np.where(reed,[1,1,.84,.60,.48,.24][lod],
                    np.where(flower,[1,1,.86,.52,.24,.045][lod],[1,1,.70,.294,.149,.073][lod]))
 kind=plants[keep].copy()
 strip=(kind<4)&(seed[keep]<[0.,0.,.096,.19,.149,.073][lod])
 kind[strip]+=16
 pos=offsets[keep]
 t=az[keep]
 r=reed[keep]
 f=flower[keep]
 size=(.82+.41*np.mod(17*seed[keep],1))*np.where(f,.82,np.where(r,.55,.955))
 scale=np.where(strip,[0.,0.,.71,.94,1.07,1.26][lod],
                np.where(kind<4,[.89,.96,1.07,1.17,1.32,1.45][lod],[.31,.33,.38,.46,.55,.66][lod]))
 w=np.minimum(1.72,interp('width')[kind]*size*np.where(f,.94,np.where(r,.48+.05*lod,scale)))
 h=interp('height')[kind]*size*np.where(strip,.90,1.)
 side=np.array([-1,1,-1,1],np.float32)[None,:]
 v=np.array([0,0,1,1],np.float32)[None,:]
 # Quantized base offset stored per vertex, so the four corners share one height lookup.
 dx=np.rint(.5*w[:,None]*side*np.cos(t[:,None])/.007)
 dz=np.rint(.5*w[:,None]*side*np.sin(t[:,None])/.007)
 p=np.stack([pos[:,0,None]+dx*.007,h[:,None]*v,pos[:,1,None]+dz*.007],axis=2)
 n=np.zeros_like(p);n[:,:,1]=1.
 uv=np.stack([(kind[:,None]%4+.5+side*.494)*.25,(kind[:,None]//4+.994-v*.988)*.20],axis=2)
 tint=np.ones_like(p)*np.where(f,1.2,np.where(r,1.08,1.07))[:,None,None]
 wind=np.stack([dx+128,dz+128,v*255+dx*0,np.where(f,175,np.where(r,255,90))[:,None]+dx*0],axis=2)
 idx=(4*np.arange(len(kind))[:,None]+np.array([[0,2,1,1,2,3]])).reshape(-1,3)
 return [a.reshape(-1,a.shape[-1]) for a in [p,n,tint,uv,wind,idx]]
def blades(lod):
 src=np.load('grass/turf/meadow.npz')
 random=np.random.default_rng(689451)
 all_=[]
 sel=[0,2,9,11,18]
 for i in range(16):
  rows=random.choice(len(src['verts']),2250,replace=False)
  if lod==1: rows=rows[:300]
  v=src['verts'][rows][:,sel].copy()
  center=src['verts'][rows][:,1]
  n=src['normal'][rows][:,sel].copy()
  c=src['color'][rows][:,sel].copy()
  dx=np.rint((v[:,:,0]-center[:,0,None])/.007)
  dz=np.rint((v[:,:,2]-center[:,2,None])/.007)
  h=np.clip(v[:,:,1]/np.maximum(.05,v[:,4:5,1]),0,1)
  wind=np.stack([dx+128,dz+128,h*255,dx*0],axis=2)
  wind[:300,:,3]=12
  v[:,:,0]+=-3+(i%4)*2;v[:,:,2]+=-3+(i//4)*2
  v[:,:,1]*=1.22
  # Use original Studio shape with a wider projected base for subpixel coverage.
  for a,b in [(0,1),(2,3)]:
   shift=(v[:,a]-v[:,b])*.15
   v[:,a]+=shift;v[:,b]-=shift
  idx=np.arange(len(v))[:,None]*len(sel)+np.array([[0,2,1,1,2,3,2,4,3]])
  all_.append([a.reshape(-1,a.shape[-1]) for a in [v,n,c,np.full((*v.shape[:2],2),.12),np.clip(wind,0,255)]]+[idx.reshape(-1,3)])
 return join(all_)
def join(parts):
 base=0;inds=[]
 for a in parts:
  inds.append(a[-1]+base);base+=len(a[0])
 return [np.concatenate(c) for c in zip(*[a[:-1] for a in parts])]+[np.concatenate(inds)]
out={'recipe':{'source':'TreeGen Studio','bladeTile':json.loads(Path('grass/turf/meadow.json').read_text()),'cards':kinds,'width':8},
 'akMeadow':1,'terrainMargin':7.25,'height':1.68,'wind':{'strength':.55,'speed':1.},'capsules':[],'materials':[{'name':'sward','maps':[{'width':x.shape[1],'height':x.shape[0]} for x in (atlas,nmap,rough)]}],'levels':[]}
payload=[v.tobytes() for v in (atlas,nmap,rough)]
for k,below in enumerate([1.,.165,.083,.045,.024,.012]):
 arrays=field(k)
 if k<2:arrays=join([arrays,blades(k)])
 out['levels'].append({'below':below,'parts':[{'name':'sward','n':len(arrays[0]),'i':arrays[5].size}]})
 for v,dtype in zip(arrays,['<f4']*4+['u1','<u4']):
  payload.append(np.ascontiguousarray(v,dtype=dtype).tobytes())
print(out['levels'])
header=json.dumps(out,separators=(',',':')).encode()
Path('Assets/Meadow.treegen').write_bytes(b'TGE1'+struct.pack('<I',len(header))+header+b''.join(payload))
