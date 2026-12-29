from tester import make_scene,run
make_scene('flat')
make_scene('slope',slope=True)
make_scene('beam',low=True)
idle=run(held='')
assert idle['grounded'] and idle['dropMm']==0 and idle['capsuleMm']==1800 and idle['eyeYmm']==1660
walk=run()
low=run(held='wc')
assert low['grounded'] and low['dropMm']==640 and low['capsuleMm']==1160 and low['eyeYmm']==1020
assert low==run(held=['w',0x1ffe3])==run(held=['w',0x1ffe4])
run_=run(held=['w',0x1ffe1])
assert run_==run(held=['w',0x1ffe2]) and 1.2<low['z']<walk['z']<run_['z']<5
assert run(held='a')['x']<-2.6 and run(held='d')['x']>2.6 and run(held='s')['z']<-2.6
assert run('slope')['eyeYmm']>1800
turn=run(replay='30 look-right\n60 forward')
assert turn['x']>2.6 and abs(turn['z'])<.001
assert run(replay='60 look-up\n60 forward')['z']>2.6
assert run(replay='60 look-down\n60 forward')['z']>2.6
jump=run(replay='10 idle\n10 jump')
assert not jump['grounded'] and jump['y']>1.3
assert run('beam',ticks=120)['z']<1.1
under=run('beam',replay='90 forward+crouch\n30 idle')
assert under['dropMm']>=519 and under['capsuleMm']<=1281 and 1.9<under['z']<2.1
passed=run('beam',replay='90 forward+crouch\n120 forward')
assert passed['dropMm']==0 and passed['z']>6
run(held='c',ticks=12,extra=('--save-game','walk.aksave'))
assert run(held='',ticks=1,extra=('--load-game','walk.aksave'))['dropMm'] in [586,587]
print('Walk regression checks passed')
