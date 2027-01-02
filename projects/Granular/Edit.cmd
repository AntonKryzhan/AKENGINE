@echo off
setlocal
pushd "%~dp0..\.." || exit /b 1
set "bin=build\Win64"
if not exist "%bin%\ak_editor.exe" (
    echo Missing %bin%\ak_editor.exe. Extract the complete FX30-FX37 patch.
    popd
    pause
    exit /b 1
)
"%bin%\ak_editor.exe" "%~dp0Impact.akscene" --viewport vulkan --edit "viewport.reset" --edit "select Steel" --edit "view.fracture"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" (
    echo ak_editor exited with code %rc%.
    pause
)
exit /b %rc%
