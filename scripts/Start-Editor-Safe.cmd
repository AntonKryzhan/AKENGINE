@echo off
setlocal
pushd "%~dp0" || exit /b 1
if not exist ".\ak_editor.exe" if exist "..\ak_editor.exe" cd ..
if not exist ".\ak_editor.exe" (
    echo Put Start-Editor-Safe.cmd beside ak_editor.exe.
    popd
    pause
    exit /b 1
)
echo AK Engine safe start - empty scene, CPU viewport, no parallel frame jobs
".\ak_editor.exe" --new-3d --viewport cpu --workers 0
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" pause
exit /b %rc%
