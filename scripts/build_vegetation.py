"""Stage the optional offline TreeGen Studio beside ak_editor.exe."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = "https://github.com/SamG-Coder/ProcThreeTree/releases/download/v2.28.0/"
WEBVIEW = "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.2903.40/microsoft.web.webview2.1.0.2903.40.nupkg"
PINS = {
    "TreeGen.zip": (UPSTREAM + "TreeGen.zip", "f73a1e1268fb8f637c76e7d4038c30bcd81fb2ddd26c3a5fb695e62de949f2a6"),
    "webview.zip": (WEBVIEW, "ef128016dd1e51c59178c827ed5b8aa3322c57afa8675d930f8109505542ad74"),
    "TreeGen-Oak.zip": (UPSTREAM + "TreeGen-Oak.zip", "9158fb237b97e3047985b7c49b038e6cd19f0af9fd27a6650fb12fb3a5caf8dd"),
}

def package(cache, name, offline):
    url, digest = PINS[name]
    path = cache / name
    if not path.exists() and not offline:
        cache.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(url, timeout=120) as response:
            data = response.read()
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(f"Unexpected download for {name}")
        path.write_bytes(data)
    if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Invalid digest for {name}")
    return zipfile.ZipFile(path)

def html(source):
    def replace(token, new):
        nonlocal source
        if source.count(token) != 1:
            raise ValueError(f"Unexpected TreeGen version at {token}")
        source = source.replace(token, new)
    # Keep the original portable recipe (including edits and authored LOD settings)
    # in the self-contained TGE1 header. Existing TGE1 readers ignore this member.
    token = 'return XX(`TGE1`,{recipe:'
    replace(token, 'return XX(`TGE1`,{akProject:R$(),recipe:')
    start = source.index("function Zpt(e){let t=location.pathname;")
    end = source.index("function Qpt(", start)
    # Use the same model generator and project loader as File > Open. No HTTP poller.
    source = source[:start] + """function Zpt(e){
        window.akPack=()=>e(false);
        window.akRestore=async h=>{
            await xQ();
            if(!h.recipe || h.akMeadow || !Array.isArray(h.levels) || !h.levels.length)
                throw Error("Expected a single TreeGen model");
            const caps=h.capsules||[];
            const lod={profile:h.profile??"full",count:h.levels.length,system:"none",
                thresholds:h.levels.slice(1).map(l=>Math.round(l.below*1e6)/1e4),
                collision:caps.some(c=>c.part!=="trunk")?"branches":caps.length?"trunk":"none"};
            const project=DR(h.akProject??{...h.recipe,kind:"treegen-plant",version:1,lod});
            if(project.kind!=="treegen-plant") throw Error("Expected a TreeGen plant");
            // Studio handles generator errors by reverting VZ to the last built plant.
            // Never enable export if that plant is the startup preset.
            const opening=z$(project), requested=VZ, generation=yQ;
            await opening;
            if(generation!==yQ || requested!==VZ || !RZ ||
                RZ.recipe.species!==project.species || RZ.recipe.seed!==project.seed)
                throw Error("Model build failed or was superseded");
            eQ.length=tQ.length=0;
            d$();
            const {strength=.78,direction=0,speed=1,flutter=1,flutterHz=0}=h.wind||{};
            const wind={strength,direction,speed,flutter,flutterHz};
            if(v0(VZ)) Object.assign(LZ,wind);
            else await window.treeGenStudio.call("treegen_wind",{enabled:strength>0,...wind});
        };
    }""" + source[end:]
    replace('<meta charset="utf-8" />', """<meta charset="utf-8" />
    <meta http-equiv="Content-Security-Policy" content="default-src 'self' data: blob:; script-src 'self' 'unsafe-inline' 'unsafe-eval' blob: data:; style-src 'self' 'unsafe-inline' blob: data:; connect-src data: blob:; object-src 'none'; frame-src 'none'; base-uri 'none'; form-action 'none'">""")
    bridge = (ROOT / "assets/tree_studio.js").read_text(encoding="utf-8")
    index = source.rindex("</body>")
    return source[:index] + "<script>\n" + bridge + "\n</script>\n" + source[index:]

def stage(args):
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        dest = root / "Vegetation"
        dest.mkdir()
        (dest / "tree-prompt").mkdir()
        with package(args.cache, "TreeGen.zip", args.offline) as archive:
            for name in ("LICENSE", "Field-references.md", "tree-prompt/LICENSE-2.0.txt", "tree-prompt/NOTICE.md"):
                (dest / name).write_bytes(archive.read(name))
            page = html(archive.read("TreeGen.html").decode("utf-8"))
            (dest / "TreeGen.html").write_bytes(page.encode("utf-8"))
        with package(args.cache, "webview.zip", args.offline) as archive:
            for name in ("LICENSE.txt", "NOTICE.txt"):
                (dest / ("WebView2-" + name)).write_bytes(archive.read(name))
            (dest / "WebView2Loader.dll").write_bytes(archive.read("runtimes/win-x64/native/WebView2Loader.dll"))
            header = archive.read("build/native/include/WebView2.h")
            (root / "WebView2.h").write_bytes(header.replace(b'"EventToken.h"', b'<eventtoken.h>').replace(b"EXTERN_C __declspec(selectany) const IID", b"__declspec(selectany) const IID"))
        if args.samples:
            with package(args.cache, "TreeGen-Oak.zip", args.offline) as archive:
                for name in ("Oak.treegen", "OakNanite.treegen", "LICENSE", "README.md"):
                    archive.extract(name, dest / "Samples")
        shutil.copyfile(ROOT / "engine/dlm/native/tree_studio.c", root / "tree_studio.c")
        subprocess.run([args.cc, "-std=gnu11", "-O2", "-shared", "-static", "-s", "-Wl,--no-insert-timestamp",
                        "-isystem", ".", "tree_studio.c", "-o", "Vegetation/TreeStudio.dll", "-lshlwapi",
                        "-lole32", "-lcrypt32", "-luuid", "-lgdi32", "-lshell32", "-luser32"], cwd=root, check=True)
        shutil.copytree(dest, args.output / "Vegetation", dirs_exist_ok=True)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cc", default="gcc" if os.name == "nt" else "x86_64-w64-mingw32ucrt-gcc")
    parser.add_argument("--cache", type=Path, default=ROOT / ".akcache/vegetation")
    parser.add_argument("--output", type=Path, default=ROOT / "build/Win64")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--samples", action="store_true")
    stage(parser.parse_args())
