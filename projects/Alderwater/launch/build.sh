#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
cc="${CC:-x86_64-w64-mingw32ucrt-gcc}"
rc="${WINDRES:-x86_64-w64-mingw32ucrt-windres}"
"$rc" --preprocessor="$cc" --preprocessor-arg=-E --preprocessor-arg=-xc -i Alderwater.rc -O coff -o icon.res
"$cc" -std=c11 -Os -Wall -Wextra -Werror -municode -mwindows -static -s -ffunction-sections -Wl,--gc-sections,--no-insert-timestamp -o Alderwater.exe Alderwater.c icon.res -luser32 -lshell32 -lole32 -luuid
