@echo off
setlocal
pushd "%~dp0..\.." || exit /b 1
if not exist "ak_editor.exe" (
    echo Extract the GAME6 update into the AKENGINE directory first.
    popd
    pause
    exit /b 1
)
"ak_editor.exe" "%~dp0Fracture.akscene" --edit "viewport.reset" --edit "select Steel" --edit "view.fracture"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" pause
exit /b %rc%
