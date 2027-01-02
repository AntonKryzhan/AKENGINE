@echo off
setlocal
pushd "%~dp0..\.." || exit /b 1
set "bin=build\Win64"
set "out=%TEMP%\AK_FX37_%RANDOM%_%RANDOM%"
mkdir "%out%" || exit /b 1
"%bin%\ak_grainprobe.exe" >"%out%\checks.txt" 2>&1
set "rc=%errorlevel%"
type "%out%\checks.txt"
if not "%rc%"=="0" goto done
"%bin%\ak_player.exe" "%~dp0Impact.akscene" --headless --fracture-show --ticks 320 --renderer vulkan-deferred --stream-stats --profile "%out%\profile.json" --profile-frames 4 --render "%out%\frame.bmp" >"%out%\player.txt" 2>&1
set "rc=%errorlevel%"
type "%out%\player.txt"
if not "%rc%"=="0" goto done
if not exist "%out%\frame.bmp" set "rc=31"
if not exist "%out%\profile.json" set "rc=32"
findstr /r /c:"fxGPU=[1-9]" "%out%\player.txt" >nul || set "rc=33"
findstr /r /c:"AK physics Vulkan ticks=320 traces=[1-9].* hits=[1-9].* cuts=[1-9].* surfaces=[1-9]" "%out%\player.txt" >nul || set "rc=34"
:done
popd
echo Output in "%out%"
echo Test exit code %rc%
if /i not "%~1"=="--no-pause" pause
exit /b %rc%
