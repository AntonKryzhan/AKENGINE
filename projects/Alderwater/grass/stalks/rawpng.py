import zlib,struct
from pathlib import Path
import numpy as np
def save(path,rgba):
 h,w,c=rgba.shape
 assert c==4 and rgba.dtype==np.uint8
 def chunk(t,x):
    return struct.pack('>I',len(x))+t+x+struct.pack('>I',zlib.crc32(t+x))
 data=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>2I5B',w,h,8,6,0,0,0))
 raw=np.zeros((h,4*w+1),np.uint8);raw[:,1:]=rgba.reshape(h,4*w)
 Path(path).write_bytes(data+chunk(b'IDAT',zlib.compress(raw.tobytes()))+chunk(b'IEND',b''))
