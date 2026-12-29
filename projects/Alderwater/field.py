"""Build a separate, editable open meadow without rewriting the lake scenes."""
from pathlib import Path
import numpy as np
import level as L
from barriers import apply_barriers

def generate():
    L.ents.clear()
    L.rec.clear()
    L.rng = np.random.default_rng(1408)
    g = L.ground
    x,z = g.X,g.Z
    g.H = (4.0 + .32*np.sin(x*.035+z*.07) + .18*np.cos(x*.13)*np.sin(z*.08)
           + .12*L.noise(x,z,17,3) + .036*L.noise(x,z,4,1)
           + 1.43*L.sm(27,106,np.hypot(x,z))*(.6+np.sin(.029*x-.018*z)))
    g.H += (.59*np.exp(-((x-9)/11)**2-((z-12)/7)**2) - .42*np.exp(-((x-7)/9)**2-((z+4)/6)**2))
    g.P = L.tint(x,z,g.H) + np.uint32(121<<8)
    L.actor(0,-23.45,-6.78,0,35)
    L.addground(g,'Grassland')
    L.tree('FieldOak',0,0,.896,258)
    for x,z,s,ry in [(-65,106,.88,35),(-29,112,.64,265),(-33,108,.81,129),
                      (-31,102,.72,187),(90,118,.79,276),(40,107,.83,149),
                      (56,102,1,304),(61,91,.56,242),(72,108,.82,71),
                      (-99,-30,.89,130),(66,-77,.94,31),(-55,-101,.97,159)]:
        L.tree('HillOak',x,z,s,ry)
    L.meadow(330)
    for i,entity in enumerate(L.ents):
        if '"Sward"' in entity:
            L.ents[i] = entity.rsplit(' ',3)[0]+' 1 0.75 1'
    a = L.entity('Wind and songbirds',0,4,-15)
    L.rec.append(f'sound {a} 1 4 3 98 0.63 1 0 0 1 100 1 0 0 0 16000 "Willows.wav"')
    print('trunks and colliders',apply_barriers(L.ents,L.rec))
    header = ['AKSCENE 43','name "Alderwater | Solitary oak"',
              'environment 0 15.25 0 2.22 0.085 0.33 0.0014 0.0032 0 0 0.028 2.4',
              'leaflight 1.19 0.89 1.12 0.32','geosky 0 50 0 0 2026 6 20 12 0 0 -43',
              'post -0.28 1 0.035 1.1 0.35 1.0 1.0 0.065 0 1.2 0 0 32 0.61 8 0']
    Path('Scenes').mkdir(exist_ok=True)
    Path('Scenes/Field.akscene').write_bytes(('\n'.join(header+L.ents+L.rec)+'\n').encode('utf-8'))

if __name__ == '__main__':
    generate()
