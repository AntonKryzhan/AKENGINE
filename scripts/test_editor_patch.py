"""Build native probes in a fresh directory and run them on generated assets."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

import asset_codecs
from build_win64 import ROOT, LIBS


def run(cmd, cwd, tag):
    print(tag, flush=True)
    with (cwd / f"{tag}.txt").open("xb") as log:
        proc = subprocess.run(cmd, cwd=cwd, stdout=log, stderr=subprocess.STDOUT, timeout=360)
    if proc.returncode:
        raise SystemExit(f"{tag} failed ({proc.returncode}), see {cwd / (tag+'.txt')}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--output", required=True, type=Path)
    ap.add_argument("--dlm", default="dlm")
    ap.add_argument("--cc", default="gcc")
    ap.add_argument("--lib", required=True, type=Path)
    ap.add_argument("--vulkan", action="store_true", help="Run the extra headless Vulkan checks")
    args = ap.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=False)
    fixtures = out / "assets-test"
    run([sys.executable, ROOT / "tools/importprobe/samples.py", fixtures],out,"samples")
    common = ["-std=gnu11","-O1","-ffp-contract=off","-fno-fast-math","-Wno-discarded-qualifiers"]
    libs = ["-lm","-ldl","-lpthread"]
    if os.name == "nt":
        libs = ["-static","-Wl,--stack,67108864"] + ["-l"+lib for lib in LIBS]
    else:
        import resource
        soft, hard = resource.getrlimit(resource.RLIMIT_STACK)
        if 0 <= soft < 67108864:
            resource.setrlimit(resource.RLIMIT_STACK,(67108864,hard))
    sources = asset_codecs.sources(out)
    objects = []
    for src in [*sources[2:],ROOT/"engine/dlm/native/editor_log.c"]:
        obj = out/(src.stem+".o")
        subprocess.run([args.cc,*common,*sources[:2],"-c",src,"-o",obj],check=True)
        objects.append(obj)
    shutil.copyfile(ROOT/"assets/TexGen.aktlib",out/"TexGen.aktlib")
    probes = ["importprobe","profileprobe","mediaprobe","vfxprobe"]
    if args.vulkan:
        probes.extend(["texgenpreview","texswitch","scenecost"])
    for name in probes:
        binary = out / (name + (".exe" if os.name=="nt" else ""))
        subprocess.run([args.dlm,"build","--c-only","--allow-unsafe","--lib",ROOT/"engine/dlm",
                        "--lib",args.lib.resolve(),"--target","executable",
                        ROOT/f"tools/{name}/dlm/{name}.dlm","-o",out/name],check=True)
        subprocess.run([args.cc,*common,out/(name+".c"),*objects,"-o",binary,*libs],check=True)
        cwd = fixtures
        if name!="importprobe":
            cwd = out/(name+"-test")
            cwd.mkdir()
        cmd=[binary]
        if name=="texgenpreview":
            cmd.extend(["--first",out/"TexGen.aktfirst"])
        run(cmd,cwd,name)
        if name=="scenecost":
            for label, selection in (("Camera",1),("Terrain",3)):
                report=json.loads((cwd/(label+".json")).read_text(encoding="utf-8"))
                rows=report["akProfile"]["samples"]
                if len(rows)!=32 or not report["traceEvents"]:
                    raise ValueError("Missing timeline samples")
                for row in rows:
                    prep=row["scenePreparation"]
                    if prep["play"] or prep["view"]!=1 or prep["selected"]!=selection:
                        raise ValueError("Unexpected scene state")
                    if sum(row["cpu"].values())!=row["cpuNs"] or sum(prep["ns"].values())>row["cpu"]["Scene preparation"]:
                        raise ValueError("Overlapping CPU accounting")
    print("Passed",*probes)


if __name__ == "__main__":
    main()
