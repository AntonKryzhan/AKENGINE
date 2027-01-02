"""Build only the standalone Faultline game using the engine's Win64 pipeline."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

PROJECT = Path(__file__).resolve().parents[1]
ROOT = Path(os.environ.get("AK_ROOT", PROJECT.parents[1])).resolve()
sys.path.insert(0, str(ROOT / "scripts"))
import build_win64


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--lib", type=Path, required=True, help="DLM SDK lib directory")
    parser.add_argument("--dlm", default="dlm")
    parser.add_argument("--cc", default="gcc")
    parser.add_argument("--objdump")
    parser.add_argument("--output", type=Path, default=PROJECT)
    args = parser.parse_args()
    if not args.objdump:
        args.objdump = subprocess.check_output([args.cc, "-print-prog-name=objdump"], text=True).strip()
    args.output.mkdir(exist_ok=True, parents=True)
    build_win64.PROGRAMS["Faultline"] = str(PROJECT / "src/Faultline.dlm")
    with tempfile.TemporaryDirectory(dir=args.output) as temp:
        args.codecs = build_win64.stage_native_sources(Path(temp))
        build_win64.build(args, Path(temp), "Faultline")
        os.replace(Path(temp) / "Faultline.exe", args.output / "Faultline.exe")


if __name__ == "__main__":
    main()
