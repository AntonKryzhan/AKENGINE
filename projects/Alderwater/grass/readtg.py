from pathlib import Path
import numpy as np
import struct,json
def parse(src):
 data=Path(src).read_bytes()
 cursor=8+struct.unpack_from('<I',data,4)[0]
 h=json.loads(data[8:cursor])
 def take(n,fmt,k):
    nonlocal cursor
    a=np.frombuffer(data,dtype=fmt,offset=cursor,count=n*k).reshape(n,k)
    cursor+=a.nbytes
    return a.copy()
 mats={mat['name']:[take(m['width']*m['height'],np.uint8,4).reshape(m['height'],m['width'],4) for m in mat['maps']] for mat in h['materials']}
 lods=[]
 for level in h['levels']:
    meshes={}
    for part in level['parts']:
        n=part['n']
        meshes[part['name']]={name:take(n,np.float32,w) for name,w in [('p',3),('n',3),('c',3),('uv',2)]}
        meshes[part['name']].update(w=take(n,np.uint8,4),i=take(part['i']//3,np.uint32,3))
    lods.append(meshes)
 assert cursor==len(data)
 return h,mats,lods
if __name__=='__main__':
 for path in sorted(Path('plants').glob('*.treegen')):
    h,m,l=parse(path);a=l[0]['leaf'];b=l[1]['leaf'];t=m['leaf'][0]
    print(path.stem, [round(v,3) for v in np.ptp(a['p'],axis=0).tolist()], 'texture',t.min((0,1)),t.max((0,1)), 'uv', a['uv'].min(0),a['uv'].max(0), 'c', a['c'].mean(0))
    if path.stem=='Fescue':
       print('lvl0',a['uv'][:12]);print('lvl1',b['p'][:4],b['uv'][:4],b['c'][:4])
