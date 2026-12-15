"""Pack TEXGEN Unity recipe assets for AK Engine, or convert a single recipe."""
import argparse
import json
from pathlib import Path
import re
import struct
import zlib

FONT = {
    ' ': [0, 0, 0, 0, 0, 0, 0],
    '?': [14, 17, 16, 12, 4, 0, 4],
    '0': [14, 17, 25, 21, 19, 17, 14],
    '1': [4, 6, 4, 4, 4, 4, 14],
    '2': [14, 17, 16, 8, 4, 2, 31],
    '3': [15, 16, 16, 14, 16, 16, 15],
    '4': [8, 12, 10, 9, 31, 8, 8],
    '5': [31, 1, 1, 15, 16, 16, 15],
    '6': [14, 1, 1, 15, 17, 17, 14],
    '7': [31, 16, 8, 4, 2, 2, 2],
    '8': [14, 17, 17, 14, 17, 17, 14],
    '9': [14, 17, 17, 30, 16, 16, 14],
    'A': [14, 17, 17, 31, 17, 17, 17],
    'B': [15, 17, 17, 15, 17, 17, 15],
    'C': [30, 1, 1, 1, 1, 1, 30],
    'D': [15, 17, 17, 17, 17, 17, 15],
    'E': [31, 1, 1, 15, 1, 1, 31],
    'F': [31, 1, 1, 15, 1, 1, 1],
    'G': [30, 1, 1, 29, 17, 17, 30],
    'H': [17, 17, 17, 31, 17, 17, 17],
    'I': [14, 4, 4, 4, 4, 4, 14],
    'J': [28, 8, 8, 8, 9, 9, 6],
    'K': [17, 9, 5, 3, 5, 9, 17],
    'L': [1, 1, 1, 1, 1, 1, 31],
    'M': [17, 27, 21, 21, 17, 17, 17],
    'N': [17, 19, 21, 25, 17, 17, 17],
    'O': [14, 17, 17, 17, 17, 17, 14],
    'P': [15, 17, 17, 15, 1, 1, 1],
    'Q': [14, 17, 17, 17, 21, 9, 22],
    'R': [15, 17, 17, 15, 5, 9, 17],
    'S': [30, 1, 1, 14, 16, 16, 15],
    'T': [31, 4, 4, 4, 4, 4, 4],
    'U': [17, 17, 17, 17, 17, 17, 14],
    'V': [17, 17, 17, 17, 17, 10, 4],
    'W': [17, 17, 17, 21, 21, 21, 10],
    'X': [17, 17, 10, 4, 10, 17, 17],
    'Y': [17, 17, 10, 4, 4, 4, 4],
    'Z': [31, 16, 8, 4, 2, 1, 31],
    'Б': [31, 1, 1, 15, 17, 17, 15],
    'Г': [31, 1, 1, 1, 1, 1, 1],
    'Д': [12, 10, 10, 10, 10, 31, 17],
    'Ё': [10, 0, 31, 1, 15, 1, 31],
    'Ж': [21, 21, 14, 4, 14, 21, 21],
    'З': [15, 16, 16, 14, 16, 16, 15],
    'И': [17, 25, 21, 19, 17, 17, 17],
    'Й': [10, 4, 17, 25, 21, 19, 17],
    'Л': [28, 18, 18, 18, 18, 18, 17],
    'П': [31, 17, 17, 17, 17, 17, 17],
    'Ф': [4, 14, 21, 21, 14, 4, 4],
    'Ц': [17, 17, 17, 17, 17, 31, 16],
    'Ч': [17, 17, 17, 30, 16, 16, 16],
    'Ш': [21, 21, 21, 21, 21, 21, 31],
    'Щ': [21, 21, 21, 21, 21, 31, 16],
    'Ъ': [3, 2, 2, 14, 18, 18, 14],
    'Ы': [17, 17, 17, 23, 25, 25, 23],
    'Ь': [1, 1, 1, 15, 17, 17, 15],
    'Э': [15, 16, 16, 30, 16, 16, 15],
    'Ю': [13, 19, 19, 23, 19, 19, 13],
    'Я': [30, 17, 17, 30, 20, 18, 17],
}

PORTS = {
    50: 'R G B A Luma', 76: 'Mask Color Height Random ID Position Slope',
    77: 'ID Random Position Bounds Gradient', 80: 'Vector Magnitude',
    84: 'Mip Footprint FrequencyLimit DetailFade', 86: 'ConvexWear CavityDirt Chips Dust LeakSeeds',
    82: 'None Out Height Normal Roughness Metallic AO', 87: 'Mask Distance Tangent'
}
CHANNELS = 'albedo height normal roughness metallic emission mask packedMra ambientOcclusion'.split()
LAYER = ['Mask'] + [p+c for p in ('Base','Top') for c in ('Albedo','Height','Normal','Roughness','Metallic','AO')]

def fields(s):
    return dict(re.findall(r'^  (?:  |- )([A-Za-z0-9_]+): *(.*)$', s, re.M))

def vector(value):
    return [float(v) for v in re.findall(r'\w: *([-0-9.eE+]+)',value)]

def rows(s, name):
    lines = re.search(r'^    '+name+r': *\n((?:    - .*\n)+)',s+'\n',re.M)
    return [l[6:] for l in lines[1].splitlines()] if lines else []

def values(s, f, font):
    def nums(keys):
        return [float(f.get(k,0) or 0) for k in keys.split()]
    def vec(keys):
        return [n for k in keys.split() for n in vector(f[k])]
    p = vec('colorA colorB colorC offset scale size')+nums('angle intensity contrast brightness saturation gamma '
        'threshold smoothness radius blend')+[0]*4+nums('blendMode wrapMode octaves seedOffset invert useAbsoluteNoise '
        'useSecondCellDistance')+[0]+nums('valueA valueB valueC valueD mathOperation shapeType voronoiMode normalBlendMode')+\
        vec('vectorValue')+nums('channel morphologyMode edgeDetectMode')+[0]*9
    assert len(p)==64, len(p)
    kind=int(f['type'])
    counts=[0]*4
    extra=[]
    if kind in (78,79):
        colors=[vector(v) for v in rows(s,'paletteColors')][:16]
        pos=list(map(float,rows(s,'palettePositions')))[:16]
        hist=list(map(float,rows(s,'histogramBins')))[:16]
        counts=[len(colors),len(pos),len(hist),0]
        for j in range(16):
            extra+=colors[j] if j<len(colors) else [0]*4
        for j in range(16):
            extra+=[pos[j] if j<len(pos) else j/max(1,len(colors)-1),hist[j] if j<len(hist) else 0,0,0]
    elif kind==87:
        pts=[vector(v) for v in rows(s,'splinePoints')][:64]
        counts=[len(pts),int(f.get('closedPath',0)),0,0]
        for v in pts:
            extra+=v[:2]+[0,0]
    elif kind==88:
        text=f.get('textValue','')
        if text.startswith('"') and text.endswith('"'):
            text=json.loads(text)
        elif text.startswith("'") and text.endswith("'"):
            text=text[1:-1].replace("''","'")
        text=(text or ' ').upper()[:64].translate(str.maketrans('АВЕКМНОРСТУХ','ABEKMHOPCTYX'))
        counts=[len(text),7,0,0]
        for c in text:
            extra+=font.get(c,font['?'])
    return p+counts, extra

def line(data):
    return ' '.join(format(v,'.9g') for v in data)


class Assets:
    def __init__(self, root):
        self.root = root.resolve()
        self.index = None

    def lookup(self, spec, extensions):
        match = re.search(r'guid: *([a-fA-F0-9]{32})\b',spec)
        if not match:
            raise ValueError(f'Invalid asset reference {spec}')
        if self.index is None:
            self.index = {}
            for meta in self.root.rglob('*.meta'):
                path = meta.with_suffix('')
                if not path.is_file() or not path.resolve().is_relative_to(self.root):
                    continue
                if not meta.is_file() or not meta.resolve().is_relative_to(self.root):
                    continue
                with meta.open('rb') as f:
                    key = re.search(rb'^guid: *([A-Fa-f0-9]{32})\b',f.read(1024),re.M)
                if key:
                    guid = key[1].decode().lower()
                    if guid in self.index:
                        raise ValueError(f'Duplicate GUID {guid} in {meta}')
                    self.index[guid] = path.resolve()
        path = self.index.get(match[1].lower())
        if not path or path.suffix.lower() not in extensions:
            raise ValueError(f'Missing or unsupported asset {spec} under {self.root}')
        return path


def interface_color(node, override):
    kind=int(node.get('interfacePortType',3))
    color=vector(override['colorValue'] if override else node['colorA'])
    v=vector(override['vectorValue'] if override else node['vectorValue'])
    if kind in (1,4,5):
        return [v[0] or (0 if override else float(node['intensity']))]*3+[1]
    if kind==2: return v[:2]+[0,1]
    if kind==6 and not any(color): return [.5,.5,1,1]
    return color


def convert(path, font, assets=None, *, library=False):
    # Reserve node IDs before resolving cross-graph links, including forward references.
    nodes=[]
    sources=[]
    bound={}
    routes={}
    assets=assets or Assets(path.parent)

    def visit(file, stack, bindings, overrides, shift):
        if file in stack or len(stack)>=16:
            raise ValueError(f'Cyclic or too deeply nested subgraph {file}')
        s=file.read_text(encoding='utf-8-sig')
        h=dict(re.findall(r'^  (\w+): *(.*)$',s,re.M))
        body=s.split('  nodes:\n',1)[1]
        chunks=re.split(r'^  - guid: ',body.split('  connections:',1)[0],flags=re.M)[1:]
        items=[fields('  - guid: '+chunk) for chunk in chunks]
        lookup={n['guid']:i for i,n in enumerate(items)}
        base=len(nodes)
        if not items or base+len(items)>256 or len(lookup)!=len(items):
            raise ValueError(f'Invalid, duplicated or excessive TEXGEN nodes in {file}')
        nodes.extend([None]*len(items))

        def ref(i,port='Out'):
            if i<0: return None
            if i>=len(items): raise ValueError(f'Bad index {i} in {file}')
            return base+i,port.strip("\"'") or 'Out'

        links=[{} for n in items]
        for src,port,dst,pin in re.findall(r'  - sourceNodeGuid: (\w+)\n    sourcePort: *([^\n]*)\n    targetNodeGuid: (\w+)\n    targetPort: *([^\n]*)',s):
            links[lookup[dst]][pin.strip("\"'")]=ref(lookup[src],port)
        outputs=[ref(int(h.get(k+'Node',-1))) for k in CHANNELS]
        for chan,src,port in re.findall(r'  - output: (\d+)\n    sourceNodeGuid: (\w+)\n    sourcePort: *([^\n]*)',s):
            outputs[int(chan)]=ref(lookup[src],port)
        interfaces={}
        for i,(node,chunk) in enumerate(zip(items,chunks)):
            k=int(node['type'])
            if not 0<=k<=91: raise ValueError(f'Unknown node {k} in {file}')
            if k==82: pins=[links[i].get(t) for t in LAYER]
            elif k==51: pins=[links[i].get(t) for t in 'Albedo Height Normal Roughness Metallic Emission Mask AO'.split()]
            else: pins=[links[i].get(t,ref(int(node.get(name,-1)),node.get(name+'SourcePort','Out')))
                       for t,name in zip(('A','B','Mask'),('inputA','inputB','maskInput'))]
            attrs,extra=values(chunk,node,font)
            attrs[35]+=shift
            if k==11 and 'guid:' in node.get('textureInput',''):
                image=assets.lookup(node['textureInput'],{'.png','.jpg','.jpeg','.bmp','.tga','.tif','.tiff','.webp'})
                if library: raise ValueError('Embedded images require a standalone .aktex')
                if image not in sources: sources.append(image)
                bound[base+i]=sources.index(image)+1
            elif k==52 and 'guid:' in node.get('subgraphRecipe',''):
                child=assets.lookup(node['subgraphRecipe'],{'.asset'})
                args={}
                for guid,color,v in re.findall(r'^    - portGuid: (\w+)\n      colorValue: (.+)\n      vectorValue: (.+)\n      hasValue: 1',chunk,re.M):
                    args[guid]=dict(colorValue=color,vectorValue=v)
                _,channels,ports=visit(child,stack+(file,),links[i],args,attrs[35])
                for name,r in ports.items():
                    routes[base+i,'SubOut:'+name]=r
                pins[0]=channels[int(node.get('subgraphOutput',0))] or next(iter(ports.values()),None)
                if not pins[0]: raise ValueError(f'Missing subgraph output in {child}')
            elif k in (74,75):
                guid=node.get('interfacePortGuid','')
                if k==74:
                    pins[0]=bindings.get('SubIn:'+guid,pins[0])
                else:
                    pins[0]=links[i].get('In',pins[0])
                    if guid in interfaces: raise ValueError(f'Duplicate interface {guid} in {file}')
                    interfaces[guid]=ref(i)
                if not pins[0]:
                    attrs[:4]=interface_color(node,overrides.get(guid) if k==74 else None)
            nodes[base+i]=(k,pins,attrs,extra)
        return h,outputs,interfaces

    h,outputs,_=visit(path.resolve(),(),{},{},0)

    def link(r):
        if r is None: return 0
        i,port=routes.get(r,r)
        kind=nodes[i][0]
        ports=PORTS.get(kind,'Out').split()
        if kind==82 and port in ('Color','Albedo'): port='Out'
        if port=='Out' and kind!=82: port=ports[0]
        if port not in ports: raise ValueError((path,kind,port))
        return 1+8*i+ports.index(port)

    seed=int(h['seed'])
    if not -(2**31)<=seed<2**31: raise ValueError(f'Invalid seed {seed} in {path}')
    tint=vector(h['defaultEmissionTint'])[:3] if outputs[5] and 'defaultEmissionTint' in h else [1,1,1]
    if len(tint)!=3 or not all(0<=c<=65536 for c in tint): raise ValueError(f'Invalid emission tint in {path}')
    multi=tint!=[1,1,1] or len(sources)>1 or (bool(sources) and len(bound)!=sum(k==11 for k,*_ in nodes))
    lines=[('AKTEX 2 ' if multi else 'AKTEX 1 ')+str(seed)+' '+line([len(nodes)]+list(map(link,outputs))+
        [float(h.get(k,0)) for k in ('defaultMetallic','defaultRoughness','defaultAo')])]
    if multi: lines[0]+=' 0 '+line(tint)
    parents=[]
    for i,(k,inputs,attrs,extra) in enumerate(nodes):
        pins=list(map(link,inputs))
        parents.append({(r-1)//8 for r in pins if r})
        lines.append(line([k,len(pins)]+pins+([bound.get(i,0)] if multi else [])+attrs+[len(extra)]+extra))
    done=set()
    while len(done)<len(nodes):
        ready={i for i,p in enumerate(parents) if p<=done}-done
        if not ready: raise ValueError(f'Cyclic TEXGEN connection in {path}')
        done.update(ready)
    data=('\n'.join(lines)+'\n').encode()
    total=0
    for source in sources:
        from PIL import Image
        with Image.open(source) as image:
            w,h=image.size
            total+=w*h
            if max(w,h)>16384 or total>16777216: raise ValueError(f'Oversized texture {source}')
            data+=image.convert('RGBA').tobytes()+struct.pack('<II4s',w,h,b'AKTI')
    if multi and sources: data+=struct.pack('<I4s',len(sources),b'AKTM')
    return data


if __name__=='__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('source',type=Path,help='TEXGEN folder or a single recipe .asset')
    ap.add_argument('output',type=Path)
    ap.add_argument('--assets',type=Path,help='Unity Assets folder for GUID references. Image input requires Pillow.')
    ap.add_argument('--texgen',type=Path,help='TEXGEN folder when the recipe is outside it')
    args=ap.parse_args()
    base=args.texgen or next((p for p in (args.source,*args.source.parents) if (p/'Runtime/TexGenGpuIntermediateGraphTileGenerator.cs').exists()),None)
    if base is None: base=args.source.parent if args.source.is_file() else args.source
    assets=Assets(args.assets or base)
    font=FONT
    glyphs=base/'Runtime/TexGenGpuIntermediateGraphTileGenerator.cs'
    if glyphs.is_file():
        source=glyphs.read_text(encoding='utf-8-sig')
        font={**FONT,**{ch:[int(x[::-1],2) for x in re.findall(r'"([01]+)"',v)]
                      for ch,v in re.findall(r"AddGlyph\(glyphs, '(.)', (.*)\);",source)}}
    if args.source.is_file():
        args.output.write_bytes(convert(args.source,font,assets))
    else:
        entries=[]
        for path in sorted((args.source/'Recipes').rglob('*.asset')):
            name=re.sub(r'^TEXGEN_Generic_\d+_|^TEXGEN_|^PREY_', '', path.stem)
            data=convert(path,font,assets,library=True)
            entries.append(name.encode()+b'\n'+data)
        if not entries: ap.error('The TEXGEN Recipes folder contains no recipe assets')
        blob=b''.join(entries)
        args.output.write_bytes(b'AKTL'+struct.pack('<I',len(blob))+zlib.compress(blob,9))
        print(len(entries),'recipes',len(blob),'bytes')
