from walker import walker
from pathlib import Path
import subprocess as sp,re,os
def make_scene(name,low=False,slope=False,water=False):
    a,b=walker(0,0,0,pitch=0)
    a += ['entity 3 1 "Grassland" 0 0 0 0 0 0 1 1 1']
    b += ['mesh 3 1 "builtin:plane" "builtin:default"', 'bounds 3 1 -16 -3.2 -16 16 3.2 16', 'terrain 3 1 16 32 59']
    b += [(' '.join(f'{(j-8)*.16 if slope else 0:.3f}' for i in range(17))) for j in range(17)]
    b += ['0','0 0 0 0 0']
    if low:
        a += ['entity 4 1 "Low beam" 0 1.44 2 0 0 0 1 1 1']
        b += ['body 4 1 0 1 1 0 1 0.55 0 0 0 0 0 0 0 0 0',
              'collider 4 1 1 1 1 4294967295 0 0 0 0 0 0 0 1 0.95 0.12 0.6 0.32 0.58 0.02 0 0.7 0.5 0 0 1000 1 0 0']
    Path(name+'.akscene').write_text('\n'.join(['AKSCENE 31','name "Walk"']+a+b)+'\n')
def run(name='flat',ticks=60,held='w',replay=None,extra=()):
    args=[os.environ.get('AK_PLAYER','./walkplayer'),name+'.akscene','--walk','--headless','--stream-stats','--save','after.akscene',*extra]
    if replay:
        Path('walk.akreplay').write_text('AKREPLAY 1\n'+replay+'\n')
        args.extend(['--replay','walk.akreplay'])
    else:
        for i in held: args.extend(['--hold',str(i)])
        args.extend(['--ticks',str(ticks)])
    r=sp.run(args,stdout=sp.PIPE,stderr=sp.STDOUT,text=True,timeout=60)
    if r.returncode: print(args,r.returncode,r.stdout[-500:]);raise SystemExit(1)
    d=dict(re.findall(r'(\w+)=(-?\d+)',r.stdout))
    pos=next(line for line in Path('after.akscene').read_text().splitlines() if '"Walker" ' in line).split()[4:7]
    d={k:int(d[k]) for k in ('dropMm','capsuleMm','eyeYmm','eyeZmm','grounded')}
    d['x'],d['y'],d['z']=map(float,pos)
    print(name,held if not replay else repr(replay),d)
    return d
if __name__=='__main__':
    make_scene('flat')
    make_scene('slope',slope=True)
    make_scene('beam',low=True)
    for h in ('','w','wc',['w',0x1ffe3],['w',0x1ffe1],'w ', 'd', 'a', 's'):
        run(held=h)
    run('slope')
    run('flat',replay="30 look-right\n60 forward")
    run('flat',replay="60 look-up\n60 forward")
    run('beam',ticks=120)
    run('beam',replay="90 forward+crouch\n30 idle")
    run('beam',replay="90 forward+crouch\n120 forward")
    run('flat',ticks=12,held='c',extra=('--save-game','walk.aksave'))
    run('flat',ticks=1,held='',extra=('--load-game','walk.aksave'))
