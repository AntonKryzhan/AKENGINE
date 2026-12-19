@echo off
setlocal DisableDelayedExpansion
set "BIN=%~dp0"
if not exist "%BIN%ak_worldprobe.exe" exit /b 2
if not defined TEMP exit /b 2
set "RUN=%TEMP%\AKWorld-%RANDOM%-%RANDOM%"
mkdir "%RUN%" || exit /b 3
pushd "%RUN%" || exit /b 3
set "MODE="
if /i "%~1"=="/vulkan" set "MODE=render"
"%BIN%ak_worldprobe.exe" %MODE% > World.log 2>&1
set "CODE=%ERRORLEVEL%"
type World.log
echo Exit code %CODE%
echo Files in "%RUN%"
popd
if /i not "%~2"=="/batch" pause
exit /b %CODE%
