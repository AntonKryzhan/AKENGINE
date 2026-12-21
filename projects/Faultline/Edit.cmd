@echo off
setlocal
pushd "%~dp0" || exit /b 1
if not exist "..\..\ak_editor.exe" (
    echo Place projects\Faultline inside your AKENGINE folder with the GAME6 editor.
    popd
    pause
    exit /b 1
)
"..\..\ak_editor.exe" "%CD%\Villa.akscene" --assets "%CD%" --edit "viewport.reset"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" pause
exit /b %rc%
