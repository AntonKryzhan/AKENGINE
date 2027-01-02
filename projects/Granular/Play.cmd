@echo off
setlocal
pushd "%~dp0..\.." || exit /b 1
set "bin=build\Win64"
if not exist "%bin%\ak_player.exe" (
    echo Missing %bin%\ak_player.exe. Extract the complete FX30-FX37 patch.
    popd
    pause
    exit /b 1
)
"%bin%\ak_player.exe" "%~dp0Impact.akscene" --renderer vulkan-deferred --fracture-show
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" (
    echo ak_player exited with code %rc%.
    pause
)
exit /b %rc%
