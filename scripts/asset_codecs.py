"""Pinned, statically linked readers. Set AK_CODEC_DIR for an offline build."""
from hashlib import sha256
import os
import time
from pathlib import Path
from threading import Lock
from urllib.error import HTTPError, URLError
from urllib.request import urlopen

_UFBX = "https://raw.githubusercontent.com/ufbx/ufbx/v0.17.1/"
_STB = "https://raw.githubusercontent.com/nothings/stb/f0569113c93ad095470c54bf34a17b36646bbbb5/"
_FILES = {
    "ufbx.c": (_UFBX, "a6663d3be07e68b6b4b4fbca692e21a7449097f60b83fdc2b634f00b16d50315"),
    "ufbx.h": (_UFBX, "d2e3a7038f81fe8742705bff96e9c072222bd14bef85a97fa778fa858835d07e"),
    "stb_image.h": (_STB, "594c2fe35d49488b4382dbfaec8f98366defca819d916ac95becf3e75f4200b3"),
}
_guard = Lock()


def pinned_hashes():
    return {name: value[1] for name, value in _FILES.items()}


def download(url):
    for attempt in range(4):
        try:
            with urlopen(url, timeout=60) as src:
                return src.read(4 * 1024 * 1024)
        except (URLError, TimeoutError, ConnectionError) as error:
            if attempt == 3 or (isinstance(error, HTTPError) and
                                error.code not in (408, 429, 500, 502, 503, 504)):
                raise
            time.sleep(2 ** attempt)


def sources(folder):
    with _guard:
        offline = os.getenv("AK_CODEC_DIR")
        dest = Path(offline) if offline else Path(folder) / "codec-src"
        if not offline:
            dest.mkdir(parents=True, exist_ok=True)
        for name, (url, digest) in _FILES.items():
            path = dest / name
            if offline or path.exists():
                data = path.read_bytes()
            else:
                data = download(url + name)
            if sha256(data).hexdigest() != digest:
                raise ValueError(f"Unexpected asset codec source: {path}")
            if not path.exists():
                with path.open("xb") as sink:
                    sink.write(data)
        return ["-I", dest, Path(__file__).resolve().parents[1] / "engine/dlm/native/asset_codecs.c", dest / "ufbx.c"]
