"""Remove only the highest imported tree level when cooking the mid-distance oaks."""
import struct,json
from pathlib import Path
src=Path('trees/hero/HillOak.treegen').read_bytes()
magic,size=struct.unpack_from('<4sI',src)
assert magic==b'TGE1'
h=json.loads(src[8:8+size])
end=8+size+sum(m['width']*m['height']*4 for mat in h['materials'] for m in mat['maps'])
def stride(level):
 return sum(p['n']*48+p['i']*4 for p in level['parts'])
assert end+sum(map(stride,h['levels']))==len(src)
drop=stride(h['levels'].pop(0))
for i,t in enumerate((1,.365,.122)):h['levels'][i]['below']=t
meta=json.dumps(h,separators=(',',':'),ensure_ascii=False).encode()
Path('Assets/HillOak.treegen').write_bytes(struct.pack('<4sI',magic,len(meta))+meta+src[8+size:end]+src[end+drop:])

