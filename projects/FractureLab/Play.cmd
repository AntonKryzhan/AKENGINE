@echo off
setlocal
pushd "%~dp0..\.." || exit /b 1
if not exist "ak_player.exe" (
    echo Extract the GAME6 update into the AKENGINE directory first.
    popd
    pause
    exit /b 1
)
"ak_player.exe" "%~dp0Fracture.akscene"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" pause
exit /b %rc%
