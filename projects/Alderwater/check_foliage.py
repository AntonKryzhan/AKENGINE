"""Validate the cooked Alderwater detail patch from the game/project folder."""
from collections import Counter
import json, struct
from pathlib import Path
import numpy as np

def check_tge(path):
    with path.open('rb') as f:
        magic,size=struct.unpack('<4sI',f.read(8))
        assert magic==b'TGE1' and 0<size<path.stat().st_size-8,path
        h=json.loads(f.read(size))
        for mat in h['materials']:
            for image in mat['maps']:
                assert image['width']>0 and image['height']>0
                f.seek(image['width']*image['height']*4,1)
        tris=[]
        below=2
        for lod,level in enumerate(h['levels']):
            assert 0<level['below']<below,(path,lod)
            below=level['below']
            for part in level['parts']:
                n,i=part['n'],part['i']
                assert n>=3 and i>=3 and i%3==0
                vertex=np.fromfile(f,dtype='<f4',count=n*11)
                assert len(vertex)==n*11 and np.isfinite(vertex).all(),(path,lod)
                packed=np.fromfile(f,dtype='u1',count=n*4).reshape(n,4)
                indices=np.fromfile(f,dtype='<u4',count=i)
                assert len(indices)==i and indices.max()<n,(path,lod)
                if h.get('akMeadow'):
                    assert part['name']=='sward'
                    # Every level must include regular grass, not only shoreline reeds.
                    assert np.count_nonzero((packed[:,3]>=21)&(packed[:,3]<148))>=300
                    assert np.count_nonzero(packed[:,3]==12)==(4800*5 if lod<2 else 0)
                    uv=vertex[9*n:].reshape(n,2)
                    assert uv.min()>=0 and uv.max()<=1
                    if lod>=3:
                        assert (uv[:,1]>.80).sum()>=300
            tris.append(sum(part['i']//3 for part in level['parts']))
        assert f.tell()==path.stat().st_size and all(a>b for a,b in zip(tris,tris[1:])),path
    print(path.name,tris)
    return h

names='WaterOak HillOak Birch BurOak Beech Maple Oak Hazel Blackthorn Meadow'.split()
headers={name:check_tge(Path('Assets',name+'.treegen')) for name in names}
assert len(headers['Meadow']['levels'])==6
for name in names[:7]:
    h=headers[name]
    assert len(h['capsules'])==6
    recipe=Path('trees/recipes',name+'.treegen.json')
    if recipe.exists():
        assert json.loads(recipe.read_text(encoding='utf-8-sig'))==h['akProject'],name
    leaf=next(p for p in h['levels'][-1]['parts'] if p['name']=='leaf')
    assert leaf['i']//3>=1992,name
for name in ('Alderwater','Oak','Dawn'):
    lines=Path('Scenes',name+'.akscene').read_text(encoding='utf-8-sig').splitlines()
    assert lines[0]=='AKSCENE 36'
    heights=[int(l.split()[3]) for l in lines if l.startswith('terrain ')]
    assert heights==[256]+[128]*8
    count=Counter(l.split(' ',1)[0] for l in lines)
    assert count['entity']==2099 and count['collider']==2945 and count['body']==495
    tiles={l.split()[1] for l in lines if l.startswith('entity ') and '"Sward"' in l}
    meshes={l.split()[1] for l in lines if l.startswith('mesh ') and '"asset:Meadow.treegen"' in l}
    assert tiles==meshes and len(tiles)==1410
    print(name,'ground patches',len(tiles),'colliders',count['collider'])
