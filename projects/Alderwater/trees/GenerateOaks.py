"""Regrow the three full oak exports using the local TreeGen Studio page.

python GenerateOaks.py path/to/Vegetation/TreeGen.html --output Regenerated
Output HillOak.treegen contains all four levels before the grove.py bake.
"""
import argparse
import hashlib
import json
from pathlib import Path
import struct
from playwright.sync_api import sync_playwright

EDIT = """seed height radius branches forks start spread lift density leafSize leaf tips
resolution barkResolution curveRes ringRes leafFold leafTwist leafCurl branchCards variation
transmission irregularity lean bend droop twist flare surfaceRoots trunkNoise grooveDepth
lichen scars tipRadius bark leafWidth leafSpacing leafCup leafLobes grooveScale""".split()


def call(page, action, args):
    return page.evaluate("([action,args]) => window.treeGenStudio.call('treegen_'+action,args)",
                         [action,args])


def export(page, source, path):
    project=json.loads(source.read_text(encoding="utf-8-sig"))
    matches=call(page,"search",dict(search=project["species"],limit=10))["assets"]
    asset=next(a for a in matches if a["name"]==project["species"])
    call(page,"select",dict(id=asset["id"],seed=project["seed"]))
    call(page,"edit",{k:project[k] for k in EDIT})
    call(page,"lod",{k:project["lod"][k] for k in ("profile","count","details","collision")})
    with page.expect_download(timeout=150000) as download:
        page.evaluate("""async () => {
            const bytes=await window.akPack();
            const a=document.createElement('a');
            a.href=URL.createObjectURL(new Blob([bytes]));
            a.download='oak.treegen';
            a.click();
            setTimeout(() => URL.revokeObjectURL(a.href),10000);
        }""")
    raw=Path(download.value.path()).read_bytes()
    magic,n=struct.unpack_from("<4sI",raw)
    if magic!=b"TGE1" or n>=len(raw)-8:
        raise ValueError("Expected a native TreeGen export")
    h=json.loads(raw[8:8+n])
    if h["akProject"]!=project or len(h["levels"])!=project["lod"]["count"]:
        raise ValueError("Studio changed the selected project or its level count")
    maps=sum(m["width"]*m["height"]*4 for item in h["materials"] for m in item["maps"])
    meshes=sum(p["n"]*48+p["i"]*4 for level in h["levels"] for p in level["parts"])
    if len(raw)!=8+n+maps+meshes:
        raise ValueError("Inconsistent TreeGen payload size")
    with path.open("xb") as target:
        target.write(raw)
    print(path.name,hashlib.sha256(raw).hexdigest(),flush=True)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("studio",type=Path)
    parser.add_argument("--recipes",type=Path,default=Path(__file__).resolve().parent/"recipes")
    parser.add_argument("--output",type=Path,default=Path("Regenerated"))
    parser.add_argument("--chromium",type=Path)
    args=parser.parse_args()
    args.output.mkdir(parents=True,exist_ok=True)
    options=dict(headless=True,args=["--disable-dev-shm-usage","--enable-unsafe-swiftshader",
                                   "--use-angle=swiftshader","--ignore-gpu-blocklist"])
    if args.chromium:
        options["executable_path"]=str(args.chromium.resolve(strict=True))
    studio=args.studio.resolve(strict=True).as_uri()
    with sync_playwright() as pw:
        browser=pw.chromium.launch(**options)
        try:
            page=browser.new_page(viewport={"width":530,"height":328})
            page.goto(studio,timeout=90000)
            page.wait_for_function("window.treeGenStudio && typeof window.akPack==='function'",timeout=90000)
            for name in ("WaterOak","HillOak"):
                export(page,args.recipes/(name+".treegen.json"),args.output/(name+".treegen"))
            field=args.recipes/"FieldOak.treegen.json"
            if field.is_file():
                # Keep the Studio LOD sampler independent of the preceding grove export.
                page.close()
                page=browser.new_page(viewport={"width":530,"height":328})
                page.goto(studio,timeout=90000)
                page.wait_for_function("window.treeGenStudio && typeof window.akPack==='function'",timeout=90000)
                export(page,field,args.output/"FieldOak.treegen")
        finally:
            browser.close()


if __name__=="__main__":
    main()
