"""Generate small original files in a new directory. Requires Pillow for JPEG/PNG."""
from pathlib import Path
import json
from struct import pack
import sys
from PIL import Image

root = Path(sys.argv[1])
root.mkdir()
src = root / "incoming"
(src / "mats").mkdir(parents=True)
(src / "images").mkdir()
(root / "project").mkdir()
(root / "project" / "collision.jpg").write_bytes(b"preserve")
pic = Image.new("RGB", (4, 2), (210, 30, 50))
pic.save(src / "images/brick red.jpg", quality=97)
pic.save(src / "collision.jpg")
pic.save(src / "scan.jpeg", progressive=True)
pic.save(src / "check.png")
pic.convert("L").save(src / "grey.jpg")
(src / "broken.jpg").write_bytes(b"\xff\xd8bad")
header = b"8BPS" + pack(">H6xHIIHHIII", 1, 3, 2, 4, 8, 3, 0, 0, 0)
(src / "rgb.psd").write_bytes(header + b"\0\0" + b"".join(bytes([c])*8 for c in (210,30,50)))
rle = header + b"\0\1" + b"\0\2"*6 + b"".join(bytes([253,c])*2 for c in (210,30,50))
(src / "rle.psd").write_bytes(rle)
(src / "bad.psd").write_bytes(rle[:-1])
mesh = """v 0 0 0
v 1 0 0
v 0 1 0
vt 0 0
vt 1 0
vt 0 1
usemtl brick
f 1/1 2/2 3/3
"""
(src / "house.obj").write_text('mtllib "mats/house red.mtl"\n'+mesh, encoding="utf-8")
(src / "mats/house red.mtl").write_text('newmtl brick\nKd 1 1 1\nmap_Kd -s 1 1 1 "../images/brick red.jpg"\n', encoding="utf-8")
(src / "missing.obj").write_text("mtllib missing.mtl\n"+mesh)
(src / "missing-map.mtl").write_text("newmtl brick\nmap_Kd absent.jpg\n")
(src / "escape.obj").write_text("mtllib ../outside.mtl\n"+mesh)
(src / "foreign.obj").write_text('mtllib "Z:\\old machine\\foreign.mtl"\n'+mesh)
(src / "foreign.mtl").write_text("newmtl brick\nmap_Kd Z:\\foo\\scan.jpeg\n")
(src / "bad.fbx").write_bytes(b"not a scene")
(src / "mesh.bin").write_bytes(pack("<9f", 0,0,0, 1,0,0, 0,1,0))
(src / "mesh.gltf").write_text(json.dumps({
    "asset":{"version":"2.0"}, "buffers":[{"uri":"mesh.bin","byteLength":36}],
    "bufferViews":[{"buffer":0,"byteLength":36}],
    "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3","min":[0,0,0],"max":[1,1,0]}],
    "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}],
    "nodes":[{"mesh":0}],"scenes":[{"nodes":[0]}],"scene":0}))
fbx = """; FBX 7.4.0 project file
FBXHeaderExtension:  {
    FBXHeaderVersion: 1003
    FBXVersion: 7400
}
GlobalSettings:  {
    Version: 1000
    Properties70:  {
        P: "UpAxis","int","Integer","",1
        P: "UpAxisSign","int","Integer","",1
        P: "FrontAxis","int","Integer","",2
        P: "FrontAxisSign","int","Integer","",1
        P: "CoordAxis","int","Integer","",0
        P: "CoordAxisSign","int","Integer","",1
        P: "UnitScaleFactor","double","Number","",100
    }
}
Objects:  {
    Geometry: 100,"Geometry::Triangle","Mesh" {
        Vertices: *9 { a: 0,0,0,1,0,0,0,1,0 }
        PolygonVertexIndex: *3 { a: 0,1,-3 }
    }
    Model: 101,"Model::Triangle","Mesh" {
        Version: 232
        Properties70:  {
            P: "Lcl Translation","Lcl Translation","","A",0,0,0
        }
    }
    AnimationStack: 200,"AnimStack::Move","" {
        Properties70:  {
            P: "LocalStart","KTime","Time","",0
            P: "LocalStop","KTime","Time","",46186158000
        }
    }
    AnimationLayer: 201,"AnimLayer::Base","" { }
    AnimationCurveNode: 202,"AnimCurveNode::T","" {
        Properties70:  {
            P: "d|X","Number","","A",0
            P: "d|Y","Number","","A",0
            P: "d|Z","Number","","A",0
        }
    }
    AnimationCurve: 203,"AnimCurve::X","" {
        Default: 0
        KeyVer: 4008
        KeyTime: *2 { a: 0,46186158000 }
        KeyValueFloat: *2 { a: 0,2 }
        KeyAttrFlags: *1 { a: 4 }
        KeyAttrDataFloat: *4 { a: 0,0,0,0 }
        KeyAttrRefCount: *1 { a: 2 }
    }
}
Connections:  {
    C: "OO",100,101
    C: "OO",101,0
    C: "OO",201,200
    C: "OO",202,201
    C: "OP",202,101,"Lcl Translation"
    C: "OP",203,202,"d|X"
}
"""
(src / "move.fbx").write_text(fbx)
skin = """
    Model: 102,"Model::Joint","LimbNode" {
        Version: 232
        Properties70: {
            P: "Lcl Translation","Lcl Translation","","A",0,0,0
        }
    }
    Deformer: 300,"Deformer::Mesh","Skin" { Version: 101 }
    Deformer: 301,"SubDeformer::Joint","Cluster" {
        Indexes: *3 { a: 0,1,2 }
        Weights: *3 { a: 1,1,1 }
        Transform: *16 { a: 1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1 }
        TransformLink: *16 { a: 1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1 }
    }
"""
(src / "skin.fbx").write_text(fbx.replace("    AnimationStack:",skin+"    AnimationStack:").replace(
    '202,101,','202,102,').replace('    C: "OO",101,0','''    C: "OO",101,0
    C: "OO",102,0
    C: "OO",300,100
    C: "OO",301,300
    C: "OO",102,301'''))

# A second encoding, built directly from the binary node layout (FBX 7.4).
import zlib


def prop(v):
    if isinstance(v, str):
        data = v.encode()
        return b"S" + pack("<I",len(data)) + data
    if isinstance(v, int):
        return b"L"+pack("<q",v)
    kind, values = v
    buf = zlib.compress(pack("<"+kind*len(values),*values))
    return kind.encode()+pack("<III",len(values),1,len(buf))+buf


def node(offset, key, args, children=()):
    data = b"".join(prop(v) for v in args)
    body = bytearray(key.encode()+data)
    for child in children:
        body += node(offset+13+len(body), *child)
    if children:
        body += bytes(13)
    return pack("<IIIB",offset+13+len(body),len(args),len(data),len(key)) + body


binary = bytearray(b"Kaydara FBX Binary  \x00\x1a\x00"+pack("<I",7400))
binary += node(len(binary),"Objects",[],[
    ("Geometry",[1,"Triangle\x00\x01Geometry","Mesh"],[
        ("Vertices",[("d",[0,0,0,100,0,0,0,100,0])]),
        ("PolygonVertexIndex",[("i",[0,1,-3])])]),
    ("Model",[2,"Triangle\x00\x01Model","Mesh"])])
binary += node(len(binary),"Connections",[],[("C",["OO",1,2]),("C",["OO",2,0])])
(src / "binary.fbx").write_bytes(binary+bytes(13))
