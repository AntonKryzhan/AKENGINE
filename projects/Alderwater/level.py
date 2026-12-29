from pathlib import Path
import numpy as np
from scipy.ndimage import map_coordinates
import math,sys,struct,json,os
root=Path(__file__).parent.resolve()
os.chdir(root)
def sm(a,b,x):
 t=np.clip((x-a)/(b-a),0,1)
 return t*t*(3-2*t)
rng=np.random.default_rng(349)
tex=rng.standard_normal((511,511))
def noise(x,z,period,seed=0):
 u,v=np.broadcast_arrays(np.asarray(x)/period+23*seed+92,np.asarray(z)/period-33*seed+42)
 return map_coordinates(tex,[v.reshape(-1),u.reshape(-1)],order=1,mode='grid-wrap').reshape(v.shape)
def ell(x,z):
 return np.sqrt(((x+6+4*np.sin(z*.12))/46)**2+((z-2-2*np.sin(x*.15))/30)**2)+.04*noise(x,z,11,2)+.013*noise(x,z,4,0)
def terrain(x,z):
 d=ell(x,z)
 outer=sm(1.0,2.4,d)
 r=np.hypot(x,z)
 shore=np.maximum(d-1,0)
 h=3.0*np.tanh((d-1)*1.32)+np.minimum(shore,.65)*.4
 h+=outer*(1.9*noise(x,z,43,4)+.94*noise(x,z,23,11)+.54*noise(x,z,12,16))
 h+=.17*noise(x,z,8,7)+.055*noise(x,z,4,9)+.033*noise(x,z,1.8,8)
 h+=10*sm(32,113,z)+5*sm(55,111,z)*np.sin(.041*x+.72)+6*sm(43,150,abs(x))*(1+.45*np.cos(.061*z))
 h+=sm(95,177,r)*(11+7*noise(x,z,42,12)+3*noise(x,z,15,16))
 h+=sm(175,640,r)*(66+25*noise(x,z,169,3)+23*noise(x,z,75,31)+8*noise(x,z,28,6))
 h+=sm(320,800,r)*(62+42*np.cos(np.arctan2(x,z)*4+2.0)+8*noise(x,z,31,9))
 h+=2.29*np.exp(-((z+65)/16)**2-(x/28)**2)
 h+=sm(135,440,r)*(45+29*np.cos(.017*x)+13*noise(x,z,66,8))
 h*=1-.437*sm(130,320,r)
 return np.where(h<0,.71*np.tanh(h/.71),h)
def tint(x,z,h):
 dry=sm(-.76,1.22,.62*noise(x,z,9,2)+.53*noise(x,z,3.8,1)+.26*noise(x,z,1.6,4)+.4*noise(x,z,33,13))
 earth=sm(1.35,-.3,h)
 gravel=.25*sm(-.6,1.5,noise(x,z,15,2))*sm(25,60,h)
 return np.uint32((earth*.4+gravel)*255)+np.uint32(dry*57)*(1<<8)
class Terrain:
 def __init__(self,x,z,span,n):
  self.x=x;self.z=z;self.n=n;self.span=span
  r=np.linspace(-span/2,span/2,n+1)
  self.X,self.Z=np.meshgrid(x+r,z+r)
  self.H=terrain(self.X,self.Z)
  self.P=tint(self.X,self.Z,self.H)
 def sample(self,x,z):
  u=np.clip((np.asarray(x)-self.x)/self.span+.5,0,.999999999)*self.n
  v=np.clip((np.asarray(z)-self.z)/self.span+.5,0,.999999999)*self.n
  i=u.astype(int);j=v.astype(int)
  a=u-i;b=v-j
  p=self.H[j,i]; q=self.H[j,i+1]; r=self.H[j+1,i]; s=self.H[j+1,i+1]
  return np.where(a+b>1,s+(a-1)*(s-r)+(b-1)*(s-q),p+a*(q-p)+b*(r-p))
ground=Terrain(0,0,320,256)
for edge in [ground.H[:,0],ground.H[:,-1],ground.H[0,:],ground.H[-1,:]]:
 edge[:]=np.interp(np.arange(257),np.arange(0,257,2),edge[::2])
def point(x,z):
 return float(ground.sample(x,z)) if abs(x)<=160 and abs(z)<=160 else float(terrain(x,z))
def fmt(v):return ' '.join(f'{q:.5f}'.rstrip('0').rstrip('.') if isinstance(q,(np.floating,float)) else str(q) for q in v)
ents=[]; rec=[]
def entity(name,x,y,z,rx=0,ry=0,rz=0,s=1):
 i=len(ents)+1
 ents.append(f'entity {i} 1 "{name}" '+fmt([x,y,z,rx,ry,rz,*([s]*3 if np.isscalar(s) else s)]))
 return i
def addground(g,name):
 i=entity(name,g.x,0,g.z)
 d=g.span/2;h=g.H
 rec.extend([f'mesh {i} 1 "builtin:plane" "builtin:default"',f'bounds {i} 1 '+fmt([-d,h.min()-.12,-d,d,h.max()+.12,d]),
 f'surface {i} 1 0.083 0.136 0.038 0.954 0 0 0 0 1',
 f'terrain {i} 1 {g.n} {g.span} 59',
 '\n'.join(fmt(row) for row in h),str(g.P.size),'\n'.join(' '.join(map(str,row)) for row in g.P),'0 0 0 0 0'])
def actor(x,z,rx,ry,fov):
 y=point(x,z)
 print('spawn',x,y,z)
 entity('View',x,y+1.66,z,rx,ry)
 entity('Walker',x,y+.92,z)
 rec.extend([f'camera 1 1 {fov} 0.045 2700 1','physics 0 -9.81 0','body 2 1 1 1 1 0 1 0.55 0 0 0 0 0 0 0 0 0','collider 2 1 3 1 1 4294967295 0 0 0 0 0 0 0 1 0.32 0.90 0.32 0.32 0.58 0.02 0 0.7 0.5 0 0 1000 1 0 0','character 2 1 3 0.02 0.32 0.42 53 2.85 22 7 1 4.3 6 14 0 0 0'])
def tree(name,x,z,scale,ang=0,y=None):
 if y is None:y=point(x,z)
 i=entity(name,x,y-.12,z,0,ang,0,scale)
 rec.extend([f'mesh {i} 1 "asset:{name}.treegen" "builtin:default"',f'bounds {i} 1 -8 -0.5 -8 8 15 8'])
def write(name='Alderwater',hour=15.1,az=-72,fog=.00013,mist=.00062):
 pre=['AKSCENE 36','name "Alderwater | June" ',f'environment 1 {hour} 0 0.52 0.409 0.33 {fog} {mist} 0 0 0.028 2.4',f'geosky 0 50 0 0 2026 6 20 12 0 0 {az}', 'post -0.41 1 0.035 1.1 0.35 1.0 1.0 0.065 0 1.2 0 0 32 0 8 0']
 Path('Scenes/'+name+'.akscene').write_text('\n'.join(pre+ents+rec)+'\n')
def meadow(radius):
 u,v=np.meshgrid(np.arange(-5.,5.01,.5),np.arange(-5.,5.01,.5))
 for xi in range(-19,19):
  for zi in range(-19,19):
   x=8*xi+4;z=8*zi+4
   if math.hypot(x,z+62)>radius: continue
   h=point(x,z)
   if h< -.65 and ell(x,z)<.71:continue
   j=entity('Sward',x,h,z,0,90*int(rng.integers(4)))
   # Include the terrain displacement of the patch corners in editor bounds.
   dy=ground.sample(x+u,z+v)-h
   assert np.max(np.abs(dy))<=7.25
   box=fmt([-5.3,dy.min()-.25,-5.3,5.3,dy.max()+2.1,5.3])
   rec.extend([f'mesh {j} 1 "asset:Meadow.treegen" "builtin:default"',f'bounds {j} 1 {box}'])
def forest(small):
 tree("WaterOak",10.5,-32.5,.87,164)
 for x,z,s,name in [(-27,46,.82,'Beech'),(-35,60,1,'Birch'),(-11,67,.94,'Oak'),(9,53,.81,'BurOak'),(21,67,1.,'Beech'),(51,63,1.12,'Birch'),(-46,49,1.07,'Oak'),(-35,64,.91,'Beech'),(-19,78,1.34,'Maple'),(-5,50,.81,'Hazel'),(1,52,.67,'Blackthorn'),(27,45,.75,'Hazel'),(-36,37,.58,'Blackthorn'),(57,10,.89,'BurOak'),(49,-29,1.19,'Oak'),(-48,-24,1.2,'Oak'),(-27,-58,.9,'Maple'),(-29,-64,.9,'BurOak')]:
  if not small or name in ('Oak','Hazel','Beech'):tree('HillOak' if name in ('Beech','Oak','BurOak','Maple') and not small else name,x,z,s,int(x*15)%360)
 for i in range(70 if small else 340):
  x=rng.uniform(-160,160)
  z=rng.uniform(87,153)
  if small and (x>90 or x< -90):continue
  if z<106+12*np.sin(x*.081) and rng.random()<.78:continue
  name=rng.choice(['Beech','Oak'] if small else ['Beech','Oak','Oak','Birch','BurOak','Maple'])
  tree(name,x,z,rng.uniform(.60,1.08),rng.uniform(0,360))
 if small:return
 for x,z,s,a in [(-55,70,1.08,162),(-39,78,.97,102),(-17,93,.86,75),(-4,84,1.03,201),(24,87,.9,121),(40,77,1.07,93),(49,72,.80,81),(63,54,1.17,351),(-64,-56,1.07,40),(47,-62,1.17,183),(74,-77,.91,65),(-20,-105,.94,129)]:
  tree('HillOak',x,z,s,a)
 for j in range(23):
  tx,tz=rng.uniform(-112,112),rng.uniform(41,81)
  if ell(tx,tz)>1.21:
   tree(rng.choice(['Hazel','Blackthorn']),tx,tz,rng.uniform(.64,1.43),rng.uniform(-180,180))
 for j in range(38):
  theta=rng.uniform(0,6.283)
  x=math.cos(theta)*rng.uniform(85,150);z=math.sin(theta)*rng.uniform(96,146)
  if z>80:continue
  for i in range(int(rng.integers(3,14))):
   tx,tz=rng.normal(x,9),rng.normal(z,9)
   if abs(tx)>154 or abs(tz)>154 or abs(tx)<32 and -91<tz<0:continue
   if -106<tz< -53 and 5<tx<81:continue
   tree(rng.choice(['Oak','Birch','Hazel','Beech','Maple','BurOak','Blackthorn']),tx,tz,rng.uniform(.63,1.4),rng.uniform(0,360))
def skirts():
 # Distant stands follow the exact triangulation of the surrounding terrain tiles.
 for cx,cz,count,spread in [(96,-73,6,9),(119,-72,9,11),(95,-38,5,8),(127,-31,10,12),(90,-106,6,8),(125,-95,7,9)]:
  for _ in range(count):
   x,z=rng.normal(cx,spread),rng.normal(cz,spread*.63)
   if x<81 or x>149:continue
   tree(rng.choice(['Beech','Oak','Maple','Birch','BurOak']),x,z,rng.uniform(.44,1.06),rng.uniform(0,360))
def skyline():
 for gx,gz in [(0,1),(1,1),(-1,1),(1,0)]:
  tile=Terrain(gx*320,gz*320,320,128)
  for angle in (np.arange(-.65,.67,.012) if gz else np.arange(.70,1.92,.025)):
   # Pick the visible ridge in each direction without planting a continuous straight line.
   d=np.arange(172,452,6)
   u=d*np.sin(angle);v=d*np.cos(angle)-62
   m=(abs(u-tile.x)<152)&(abs(v-tile.z)<152)
   if not m.any():continue
   if noise(float(angle)*91,0.,5,7)<-.12 or rng.random()>.79:continue
   k=np.argmax(np.where(m,tile.sample(u,v)/d,-10))
   x=u[k]+rng.uniform(-4,4);z=v[k]+rng.uniform(-4,4)
   species=rng.choice(['Oak','Birch','Beech','Maple'])
   scale=rng.uniform(.45,.90)
   tree(species,x,z,(scale*1.08,scale*.93,scale),rng.uniform(0,360),float(tile.sample(x,z))-1.06)
def world(small):
 addground(ground,'Grassland')
 for i in [-1,0,1]:
  for j in [-1,0,1]:
   if i or j:
    g=Terrain(i*320,j*320,320,128)
    if i==0:g.H[0 if j>0 else -1,:]=ground.H[-1 if j>0 else 0,::2]
    if j==0:g.H[:,0 if i>0 else -1]=ground.H[::2,-1 if i>0 else 0]
    addground(g,'Hills')
 forest(small)
 meadow(92 if small else 330)
def move(x,z,pitch,yaw,fov):
 y=point(x,z)
 ents[0]='entity 1 1 "View" '+fmt([x,y+1.66,z,pitch,yaw,0,1,1,1])
 ents[1]='entity 2 1 "Walker" '+fmt([x,y+.92,z,0,0,0,1,1,1])
 rec[0]=f'camera 1 1 {fov} 0.045 2700 1'
if __name__=='__main__':
 actor(0,-62,1.76,0,40)
 world('small' in sys.argv)
 skirts()
 ambient=entity("Wind and songbirds",0,3,-32)
 rec.append(f'sound {ambient} 1 4 3 98 0.63 1 0 0 1 100 1 0 0 0 16000 "Willows.wav"')
 from barriers import apply_barriers
 print('trunks and colliders',apply_barriers(ents,rec))
 skyline()
 write()
 move(20,-86,-2.25,69,43)
 write('Dawn',7.04,-37,.00088,.0029)
 move(-1.6,-44,-8,44,43)
 write('Oak',14.3,-60,.00022,.0012)
 print(len(ents),'entities')

