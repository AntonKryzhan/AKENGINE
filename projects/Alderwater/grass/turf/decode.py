"""Convert the grass blade mesh of the bundled TreeGen Meadow tile to per-blade arrays."""
import json,struct
from pathlib import Path
import numpy as np
p=Path(__file__).with_name('meadow.glb')
with p.open('rb') as f:
    magic,version,n,jbytes,jmagic=struct.unpack('<4s4I',f.read(20))
    assert magic==b'glTF' and version==2
    g=json.loads(f.read(jbytes))
    bsize,tag=struct.unpack('<I4s',f.read(8))
    assert tag==b'BIN\0'
    buf=f.read(bsize)
def decode(i):
    a=g['accessors'][i];v=g['bufferViews'][a['bufferView']]
    shape=(a['count'],dict(SCALAR=1,VEC2=2,VEC3=3)[a['type']])
    dtype={5126:'<f4',5125:'<u4'}[a['componentType']]
    return np.frombuffer(buf,dtype=dtype, count=np.prod(shape),offset=v['byteOffset']+a.get('byteOffset',0)).reshape(shape)
mesh=next(m['mesh'] for m in g['nodes'] if m['name']=='Grass')
prim=g['meshes'][mesh]['primitives'][0]; attrs=prim['attributes']
idx=decode(prim['indices']).reshape(-1,22,3)
count=len(idx)
local=idx-np.arange(count,dtype='uint32')[:,None,None]*19
assert np.max(local)<19 and np.all(local==local[0])
d={key:decode(attrs[a]).reshape(count,19,-1) for key,a in [('verts','POSITION'),('color','COLOR_0'),('normal','NORMAL'),('uv','TEXCOORD_0')]}
d['indices']=local
np.savez(p.with_suffix('.npz'),**d)
print({k:v.shape for k,v in d.items()})
print(local[0]);print(d['verts'][0])
