@echo off
setlocal DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
title ASTER - The Last Light
if not exist User\ mkdir User
if not exist User\ (
    echo Extract the Aster folder to a writable location.
    pause
    popd
    exit /b 1
)
set "AK_PLAYER_DIAGNOSTICS=1"
".\ak_player.exe" --project . --user-dir User --renderer vulkan-hybrid --workers 4 --settings RTX.aksettings --profile User\Aster-RTX.json
set "rc=%errorlevel%"
if not "%rc%"=="0" (
    echo AK Player stopped with exit code %rc%.
    echo Diagnostics: "%CD%\User\AKPlayer-*.log"
    pause
)
popd
exit /b %rc%
