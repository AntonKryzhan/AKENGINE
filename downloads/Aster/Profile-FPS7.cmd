@echo off
setlocal DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
title ASTER - The Last Light - FPS7
if not exist User\ mkdir User
if not exist User\ (
    echo Extract the Aster folder to a writable location.
    pause
    popd
    exit /b 1
)
".\ak_player.exe" --project . --user-dir User --renderer vulkan-hybrid --workers 4 --lod-error-px 2 --profiler --profile User\Aster-FPS7.json
set "rc=%errorlevel%"
if not "%rc%"=="0" (
    echo AK Player stopped with exit code %rc%.
    pause
)
popd
exit /b %rc%
