"""Run from the demo folder, using a local build of this player's entry point."""
from pathlib import Path
import math, os, re, sys, subprocess, tempfile, wave
exe=Path(sys.argv[1] if len(sys.argv)>1 else 'Runtime/ak_player.exe').resolve()
root=Path.cwd()
with tempfile.TemporaryDirectory() as work:
 def play(name,held,ticks,output=False):
  out=Path(work)/'after.akscene'
  cmd=[exe,root/'Scenes'/(name+'.akscene'),'--assets',root/'Assets','--settings',root/'project.aksettings','--user-dir',work,'--headless','--walk','--workers','4','--no-vt','--renderer','vulkan-deferred','--ticks',str(ticks),'--stream-stats','--save',out]
  for k in held:cmd.extend(['--hold',str(k)])
  if output:cmd.extend(['--audio-out',Path(work)/'mix.wav'])
  run=subprocess.run(cmd,capture_output=True,text=True,timeout=180)
  assert run.returncode==0,(run.stdout[-600:],run.stderr[-600:])
  stats={k:int(v) for k,v in re.findall(r'(\w+)=(\-?\d+)',run.stdout)}
  assert stats['grounded'] and stats['queryNodes']>0 and stats['failed']==stats['blocked']==stats['rejected']==0,run.stdout[-700:]
  assert stats['voices']==1 and stats['clips']==1 and stats['loaded']==10
  if output:
   with wave.open(str(Path(work)/'mix.wav')) as wav:
    assert wav.getnframes()==ticks*800 and wav.getnchannels()==2 and any(wav.readframes(48000))
  s=out.read_text()
  pos=list(map(float,next(k for k in s.splitlines() if '"Walker" ' in k).split()[4:7]))
  print(name,held, ticks, tuple(round(x,3) for x in pos),'hits',stats['hits'],'eye',stats['eyeYmm'],flush=True)
  return pos,stats
 stand,a=play('Alderwater',[],60,True)
 low,b=play('Alderwater',['c'],60)
 assert a['capsuleMm']==1800 and b['capsuleMm']==1160 and a['eyeYmm']-b['eyeYmm']==640
 assert math.dist(stand,low)<.001
 walk,_=play('Alderwater',['w'],150)
 assert walk[2]-stand[2]>6.2 and walk[1]<stand[1]-.3
 wade,d=play('Alderwater',['w',0x1ffe1],600)
 assert wade[2]>-17 and d['eyeYmm']>0 and wade[1]<.5
 oak,c=play('Oak',['w'],355)
 assert c['hits'] and math.hypot(oak[0]-10.5,oak[2]+32.5)<2.05
 dawn,e=play('Dawn',['w','c'],100)
 assert dawn[0]>21.65 and e['dropMm']==640
 print('Alderwater checks passed.')

