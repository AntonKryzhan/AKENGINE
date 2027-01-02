@echo off
setlocal
pushd "%~dp0" || exit /b 1
title FAULTLINE / BLACK TIDE
if not exist "BlackTide.akscene" goto missing
if not exist "Art\Viper.obj" goto missing
if not exist "Unit\Rifle.obj" goto missing
if not exist "Coast\Compass.glb" goto missing
if not exist "Faultline.exe" goto missing
echo Loading Black Tide...    WASD - move    F - hold to use    Esc - controls
"Faultline.exe" --continue
goto finish
:missing
echo Extract the complete project including Unit, Art and Coast.
popd
pause
exit /b 1
:finish
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" (
    echo Faultline stopped with exit code %rc%.
    pause
)
exit /b %rc%
