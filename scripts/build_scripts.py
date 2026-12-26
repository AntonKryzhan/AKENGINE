"""Build game/*.dlm as a versioned AKENGINE behaviour module."""
import argparse
import ak_sdk
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

MODULES = ak_sdk.MODULES
HOOKS = ("start", "fixed", "after", "event", "reload", "stop")
TOKEN = ak_sdk.TOKEN
FUNCTION = re.compile(r"\bfn\s+([A-Za-z][A-Za-z0-9_]{0,47})_(" + "|".join(HOOKS) + r")\s*\(")


def symbol(name):
    result = 14695981039346656037
    for byte in name.encode("ascii"):
        result = ((result ^ byte) * 1099511628211) & ((1 << 64) - 1)
    return result


def registry(project, allow_empty=False):
    classes = {}
    imports = set()
    locations = {}
    world_hooks = set()
    for path in sorted((project / "game").rglob("*.dlm")):
        text = TOKEN.sub(lambda m: " " + "\n" * m[0].count("\n"), path.read_text(encoding="utf-8-sig"))
        handlers = [m for m in FUNCTION.finditer(text) if re.match(
            r"\s*[A-Za-z_][A-Za-z0-9_]*\s*:\s*&\s*mut\s+AkScriptContext\b", text[m.end():])]
        if not handlers:
            continue
        module = ".".join(path.relative_to(project).with_suffix("").parts)
        if not re.fullmatch(r"game(?:\.[A-Za-z_][A-Za-z_0-9]*)+", module) or not re.search(
                r"\bmodule\s+" + re.escape(module) + r"\b", text):
            raise ValueError(f"{path} must declare module {module}")
        imports.add(module)
        for match in handlers:
            name, hook = match.groups()
            if re.match(r"\s*\w+\s*:\s*&\s*mut\s+AkScriptContext\s*,\s*\w+\s*:\s*&\s*AkScriptWorld\b",
                        text[match.end():]):
                world_hooks.add((name, hook))
            locations[name, hook] = (path.relative_to(project).as_posix(), text.count("\n", 0, match.start()) + 1)
            methods = classes.setdefault(name, set())
            if hook in methods:
                raise ValueError(f"Duplicate handler {name}_{hook}")
            methods.add(hook)
    if not classes and allow_empty:
        return "", []
    if not classes:
        raise ValueError(f"No DLM behaviour hooks under {project / 'game'}")
    if len({symbol(n) for n in classes}) != len(classes) or any(not symbol(n) for n in classes):
        raise ValueError("Component name hash collision")
    lines = ["module ak_script_entry", "import ak.script_api"]
    lines.extend("import " + name for name in sorted(imports))
    lines.extend(["", "native {"])
    if world_hooks:
        lines.extend(["    export unsafe fn ak_script_v2(p: Ptr<AkScriptContext>, size: USize, w: Ptr<AkScriptWorld>,"
                      " world_size: USize, request_size: USize) -> I32 {",
                      "        if world_size != size_of<AkScriptWorld>() || request_size != size_of<AkWorldRequest>() { return -3; }"])
    else:
        lines.append("    export unsafe fn ak_script_v1(p: Ptr<AkScriptContext>, size: USize) -> I32 {")
    lines.extend(["        if size != size_of<AkScriptContext>() { return -3; }",
                  "        let c: &mut AkScriptContext = &mut *p;"])
    for name, methods in sorted(classes.items()):
        mask = sum(1 << (i + 1) for i, method in enumerate(HOOKS) if method in methods)
        lines.append(f"        if c.type_id == U64({symbol(name)}) {{")
        lines.append(f"            if c.phase == 0 {{ c.hooks = U32({mask}); return 1; }}")
        for i, method in enumerate(HOOKS, 1):
            if method in methods:
                args = "c,&*w" if (name, method) in world_hooks else "c"
                lines.append(f"            if c.phase == {i} {{ {name}_{method}({args}); return 1; }}")
        lines.append("            return -4;\n        }")
    lines.extend(["        return -5;", "    }", "",
                  "    export unsafe fn ak_script_debug_v1(id: U64, phase: U32, out: Ptr<AkScriptOrigin>, size: USize) -> I32 {",
                  "        if size != size_of<AkScriptOrigin>() { return 0; }"])
    for (name, hook), (path, line) in sorted(locations.items()):
        lines.append(f"        if id == U64({symbol(name)}) && phase == {HOOKS.index(hook) + 1} {{")
        lines.append(f'            return ak_script_location(&mut *out,utf8_bytes("{path}"),{line});')
        lines.append("        }")
    lines.extend(["        return 0;", "    }", "}", ""])
    return "\n".join(lines), sorted(classes)


atomic_write = ak_sdk.atomic_write


def build(project, output, compiler, lib, *, windows_cc=None, allow_empty=False, runner=None):
    adapter, classes = registry(project, allow_empty)
    if not classes:
        return
    compiler = ak_sdk.executable(compiler)
    lib = ak_sdk.library(compiler, lib)
    ak_sdk.dependencies([], lib, project, adapter)
    ak_sdk.compare_abi(ak_sdk.abi_digests(), "records")
    suffix = ".dll" if windows_cc or os.name == "nt" else ".so"
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        entry = Path(temp) / "ak_script_entry.dlm"
        entry.write_text(adapter, encoding="utf-8")
        binary = Path(temp) / ("game" + suffix)
        args = [compiler, "build", "--allow-unsafe", "--lib", str(project), "--lib", str(MODULES)]
        if lib:
            args.extend(["--lib", str(lib)])
        commands = [args + ["--target", "sharedlib"] + (["--c-only"] if windows_cc else []) +
                    [str(entry), "-o", str(binary)]]
        if windows_cc:
            cc = [ak_sdk.executable(windows_cc)]
            if Path(windows_cc).stem.lower() == "zig":
                cc.extend(["cc", "-target", "x86_64-windows-gnu"])
            # MinGW hashes the full output path for the default DLL base. Pin only
            # the preferred address, keeping relocations and ASLR enabled.
            flags = [] if Path(windows_cc).stem.lower() == "zig" else [
                "-static", "-s", "-Wl,--no-insert-timestamp,--image-base,0x180000000,--dynamicbase", "-ffp-contract=off", "-fno-fast-math"]
            commands.append(cc + ["-shared", "-O2", *flags, f"{binary.name}.c", "-o", binary.name])
        for command in commands:
            options = {}
            if windows_cc and command is commands[-1]:
                options["cwd"] = binary.parent
                ak_sdk.compare_abi(ak_sdk.layout_digests(Path(f"{binary}.c").read_bytes()), "layouts")
            if runner:
                runner(command, **options)
                continue
            proc = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **options)
            if proc.returncode:
                raise ValueError(proc.stdout.decode("utf-8", "replace").strip())
        data = binary.read_bytes()
        digest = hashlib.sha256(data).hexdigest()[:16]
        image = Path(f"{output}.{digest}{suffix}")
        if not image.exists():
            os.replace(binary, image)
        elif image.read_bytes() != data:
            raise ValueError(f"Conflicting script image {image}")
        atomic_write(output, f"AKDLM 1 {digest}\n".encode("ascii"))
        print(f"{output}  {digest}  {', '.join(classes)}", flush=True)
        return image


def fingerprint(project):
    paths = sorted(set(project.rglob("*.dlm")) | {MODULES / "ak/script_api.dlm", MODULES / "ak/geometry.dlm"})
    return [(p, p.stat().st_mtime_ns, p.stat().st_size) for p in paths if p.is_file()]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path, help="DLM root containing game/")
    parser.add_argument("-o", "--output", required=True, type=Path)
    parser.add_argument("--dlm", default=shutil.which("dlm") or "dlm")
    parser.add_argument("--lib", type=Path, help="DLM standard library")
    parser.add_argument("--windows-cc", help="Compile a Win64 DLL with this MinGW-w64 compiler or Zig")
    parser.add_argument("--watch", action="store_true")
    args = parser.parse_args()
    project, output = args.project.resolve(), args.output.resolve()
    if output.suffix != ".akdlm":
        parser.error("Use an .akdlm output manifest")
    output.parent.mkdir(parents=True, exist_ok=True)
    diagnostics = Path(f"{output}.error")
    previous = None
    while True:
        try:
            current = fingerprint(project)
            if current != previous:
                if args.watch:
                    time.sleep(0.12)
                    if current != fingerprint(project):
                        continue
                previous = current
                build(project, output, args.dlm, args.lib, windows_cc=args.windows_cc)
                diagnostics.unlink(missing_ok=True)
        except (ValueError, OSError) as exc:
            print(exc, file=sys.stderr, flush=True)
            message = str(exc)
            detail = next((line for line in message.splitlines() if "error[" in line), message)
            detail = detail.replace(str(project) + os.sep, "")
            atomic_write(diagnostics, detail.encode("utf-8", "replace")[:32768])
            if not args.watch:
                return 1
        if not args.watch:
            return 0
        time.sleep(0.25)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        pass
