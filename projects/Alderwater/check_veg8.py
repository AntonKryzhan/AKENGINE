"""Exercise the four lighting overrides and Field walk on a pristine VEG8 install."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import re
import struct
import subprocess
import tempfile

def read_header(path):
    with path.open('rb') as f:
        magic, size = struct.unpack('<4sI', f.read(8))
        assert magic == b'TGE1' and 0 < size <= 16777216, path
        return json.loads(f.read(size))

def check_pack(game):
    for name in ('WaterOak','HillOak','FieldOak'):
        h = read_header(game/'Assets'/(name+'.treegen'))
        data = Path(__file__).resolve().parent/'trees'/'recipes'/(name+'.treegen.json')
        assert h['akProject'] == json.loads(data.read_text(encoding='utf-8-sig')), name
        assert sum(c['part']=='trunk' for c in h['capsules']) == 6
        assert all(any(p['name']=='leaf' for p in level['parts']) for level in h['levels'])
    lines = (game/'Scenes/Field.akscene').read_text(encoding='utf-8-sig').splitlines()
    assert lines[0] == 'AKSCENE 43' and sum(s.startswith('leaflight ') for s in lines)==1
    assert sum('"asset:Meadow.treegen"' in s for s in lines)==1444
    assert sum(s.startswith('collider ') for s in lines)==83
    print('Recipes, tile count, trunk capsules and boundaries OK', flush=True)

def run(game, args):
    proc = subprocess.run(args, cwd=game, capture_output=True, text=True, errors='replace', timeout=300)
    assert proc.returncode == 0, (proc.returncode,proc.stderr[-800:],proc.stdout[-800:])
    return proc.stdout

def check(game, editor, player, temp):
    check_pack(game)
    original = game/'Scenes/Field.akscene'
    digest = hashlib.sha256(original.read_bytes()).digest()
    custom, neutral = temp/'custom.akscene', temp/'neutral.akscene'
    base = [editor,'--headless','--workers','4','--viewport','vulkan','--assets','Assets','--no-vt']
    edited = ['select FieldOak','view.foliage','environment transmission 0.75',
              'environment canopy_ao 0.25','environment bounce 1.5','environment bark_lift 0.5']
    run(game,base+['Scenes/Field.akscene']+[arg for edit in edited for arg in ('--edit',edit)]
        +['--save',custom,'--render',temp/'TreeGen.bmp'])
    assert (temp/'TreeGen.bmp').stat().st_size > 1280*800*3
    text = custom.read_text(encoding='utf-8-sig')
    assert text.startswith('AKSCENE 43') and list(map(float,next(line for line in text.splitlines()
        if line.startswith('leaflight ')).split()[1:])) == [.75,.25,1.5,.5]
    run(game,base+[custom,'--edit','environment treegen reset','--save',neutral])
    text = neutral.read_text(encoding='utf-8-sig')
    assert 'leaflight ' not in text and int(text.splitlines()[0].split()[-1])<43
    print('Editor round trip and reset OK', flush=True)
    def walk(ticks,*keys):
        save = temp/'after.akscene'
        output=run(game,[player,'Scenes/Field.akscene','--assets','Assets','--settings','project.aksettings',
            '--user-dir',temp,'--walk','--renderer','vulkan-deferred','--workers','4','--no-vt','--headless',
            '--stream-stats','--ticks',str(ticks),'--save',save]+[arg for k in keys for arg in ('--hold',k)])
        stats = {k:int(v) for k,v in re.findall(r'(\w+)=(-?\d+)',output)}
        assert stats['grounded'] and stats['loaded']==3 and stats['failed']==stats['blocked']==0, output
        line = next(s for s in save.read_text().splitlines() if '"Walker" ' in s)
        return list(map(float,line.split()[4:7])),stats
    stand, a = walk(60)
    low, b = walk(60,'c')
    assert math.dist(stand,low)<.001 and a['eyeYmm']-b['eyeYmm']==640
    forward, c = walk(160,'w')
    assert forward[2]-stand[2]>6
    assert digest == hashlib.sha256(original.read_bytes()).digest()
    print('Field stand, crouch and walk OK',stand,forward,flush=True)

if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    for key in ('game','editor','player'):
        parser.add_argument(key,type=Path)
    args=parser.parse_args()
    with tempfile.TemporaryDirectory() as temp:
        check(args.game.resolve(),args.editor.resolve(),args.player.resolve(),Path(temp).resolve())
