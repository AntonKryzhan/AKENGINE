"""Common DLM dependency and ABI checks for AKENGINE's native build entry points."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MODULES = ROOT / "engine/dlm"
LOCK = Path(__file__).with_name("dlm_sdk.json")
TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', re.S)
DECL = re.compile(r'\b(module|import)\s+([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)\b')
RECORD = re.compile(r'\brecord\s+(Ak\w+)\s+repr\(([^)]*)\)\s*\{([^}]*)\}')
LAYOUT = re.compile(rb'^_Static_assert\((?:sizeof|_Alignof|offsetof)\(dn_r_(Ak\w+)[^\n]*', re.M)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def file_hash(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_hash(root):
    # Git on Windows may materialize CRLF. Preserve every other byte.
    files = sorted((p.relative_to(root).as_posix(), p) for p in root.rglob("*.dlm") if p.is_file())
    return digest(b"".join(name.encode("utf-8") + b"\0" +
                           hashlib.sha256(p.read_bytes().replace(b"\r\n", b"\n")).digest()
                           for name, p in files))


def atomic_write(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        name = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        except BaseException:
            f.close()
            name.unlink(missing_ok=True)
            raise
    try:
        os.replace(name, path)
    finally:
        name.unlink(missing_ok=True)


def save(path, data):
    atomic_write(path, (json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2) + "\n").encode("utf-8"))


def executable(name):
    located = shutil.which(os.fspath(name))
    if not located:
        raise ValueError(f"Missing executable: {name}")
    return Path(located).absolute()


def library(dlm, override):
    if override is not None:
        return Path(override).resolve()
    home = os.getenv("DLM_HOME")
    locations = ([Path(home) / "lib"] if home else []) + [p / "lib" for p in Path(dlm).resolve().parents]
    for path in locations:
        if (path / "std").is_dir():
            return path.resolve()
    raise ValueError("DLM standard library not found. Set DLM_HOME or pass --lib <directory containing std>.")


def git_revision(directory):
    if not shutil.which("git"):
        return None
    def git(*args):
        p = subprocess.run(["git", "-C", directory, *args], stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, encoding="utf-8", errors="replace")
        return p.stdout.strip() if p.returncode == 0 else None
    root = git("rev-parse", "--show-toplevel")
    if root and Path(root).resolve() == Path(directory).resolve():
        return git("rev-parse", "HEAD")
    return None


def source(text):
    return TOKEN.sub(lambda match: " " + "\n" * match[0].count("\n"), text)


def dependencies(entries, lib, project=None, adapter=None):
    """Walk only reachable files. std always belongs to the selected SDK."""
    roots = ([Path(project).resolve()] if project else []) + [MODULES]
    stack = [(Path(p).resolve(), None, None) for p in entries]
    if adapter:
        stack.append((Path("<script adapter>"), None, adapter))
    visited = set()
    resolved = {}
    errors = set()
    if not lib.is_dir():
        errors.add(f"Missing --lib directory: {lib}")
    while stack:
        path, expected, text = stack.pop()
        if path in visited:
            continue
        visited.add(path)
        if text is None:
            try:
                text = path.read_text(encoding="utf-8-sig")
            except (OSError, UnicodeError) as error:
                errors.add(f"{path}: {error}")
                continue
        clean = source(text)
        for decl in DECL.finditer(clean):
            kind, name = decl.groups()
            if kind == "module":
                if expected and expected != name:
                    errors.add(f"{path}: expected module {expected}, found {name}")
                continue
            if name in resolved:
                continue
            relative = Path(*name.split(".")).with_suffix(".dlm")
            search = [lib] if name.startswith("std.") else [*roots, lib]
            found = next((base / relative for base in search if (base / relative).is_file()), None)
            if found:
                resolved[name] = found
                stack.append((found, name, None))
            else:
                number = clean.count("\n", 0, decl.start()) + 1
                errors.add(f"{name} ({relative.as_posix()}) imported by {path}:{number}")
    if errors:
        raise ValueError(f"DLM dependency check failed (lib: {lib}):\n  " + "\n  ".join(sorted(errors)))
    return resolved


def api_records():
    text = source((MODULES / "ak/script_api.dlm").read_text(encoding="utf-8-sig"))
    records = {name: re.sub(r"\s+", "", meta + "{" + body + "}") for name, meta, body in RECORD.findall(text)}
    return {k: v for k, v in records.items() if k in (
        "AkScriptContext", "AkScriptWorld", "AkScriptRef", "AkScriptOrigin", "AkMessage",
        "AkScriptOutput", "AkScriptTimer", "AkScriptSignal", "AkWorldRequest", "AkQueryFilter",
        "AkObjectInfo", "AkBehaviourInfo", "AkQueryHit")}


def abi_digests():
    return {key: digest(value.encode()) for key, value in api_records().items()}


def layout_digests(data):
    records = set(api_records()) | {"AkVec3", "AkQuat"}
    rows = {name: [] for name in records}
    for match in LAYOUT.finditer(data):
        name = match[1].decode()
        if name in rows:
            rows[name].append(match[0].rstrip())
    return {name: digest(b"\n".join(sorted(values))) for name, values in rows.items() if values}


def compare_abi(current, field):
    reference = json.loads(LOCK.read_text(encoding="utf-8"))[field]
    changed = [name for name in sorted(set(reference) | set(current)) if current.get(name) != reference.get(name)]
    if changed:
        raise ValueError(f"Incompatible script ABI ({field}): {', '.join(changed)}. Check the SDK and script_api.dlm.")


def inspect(dlm, lib, entries, project=None, adapter=None, locked=False):
    imports = dependencies(entries, lib, project, adapter)
    spec = json.loads(LOCK.read_text(encoding="utf-8"))
    compare_abi(abi_digests(), "records")
    version = subprocess.check_output([dlm, "--version"], encoding="utf-8", errors="replace", timeout=30).strip()
    info = {"version": version, "executable": str(dlm), "sha256": file_hash(dlm),
            "lib": str(lib), "lib_sha256": tree_hash(lib), "lib_revision": git_revision(lib.parent),
            "modules": sorted(imports), "abi": spec["layouts"], "locked": locked}
    if locked:
        for key in ("version", "lib_sha256"):
            if info[key] != spec[key]:
                raise ValueError(f"SDK {key}: expected {spec[key]}, got {info[key]}")
        if info["lib_revision"] != spec["revision"] or not Path(dlm).resolve().is_relative_to(lib.parent):
            raise ValueError(f"Locked build requires compiler and lib from DLM checkout {spec['revision']}")
    return info, list(imports.values())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--lib", type=Path)
    parser.add_argument("--entry", type=Path, action="append", required=True)
    parser.add_argument("--project", type=Path)
    parser.add_argument("--locked", action="store_true")
    parser.add_argument("--dependencies", type=Path)
    args = parser.parse_args()
    dlm = executable(args.dlm)
    lib = library(dlm, args.lib)
    info, paths = inspect(dlm, lib, args.entry, args.project, locked=args.locked)
    if args.dependencies:
        result = "".join(p.as_posix() + "\n" for p in sorted(set(paths + args.entry)))
        atomic_write(args.dependencies, result.encode("utf-8"))
    print(f"{info['version']} · {len(paths)} imports · lib {info['lib_sha256']}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
