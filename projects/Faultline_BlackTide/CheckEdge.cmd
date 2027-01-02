@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "out=%TEMP%\BlackTide_FX37_%RANDOM%_%RANDOM%"
mkdir "%out%" || (popd & exit /b 1)
set "rc=0"
if /i "%~1"=="--snapshot" goto snapshot
echo Vulkan edge test - 4 buildings, then house / away / house.
echo Let the window stay in focus. The run ends after 1720 simulation ticks.
echo Live log in "%out%\edge-live.txt"
"Faultline.exe" --edge-live >"%out%\edge-live.txt" 2>&1
set "rc=%errorlevel%"
type "%out%\edge-live.txt"
if not "%rc%"=="0" goto done
findstr /c:" ticks=1720 " "%out%\edge-live.txt" >nul || set "rc=41"
findstr /c:"View=away" "%out%\edge-live.txt" >nul || set "rc=42"
findstr /c:" SIM_Hz=" "%out%\edge-live.txt" >nul || set "rc=43"
goto done
:snapshot
echo Rendering the edge view and measuring scene collection...
"Faultline.exe" 10 640 "%out%\edge.bmp" >"%out%\edge.txt" 2>&1
set "rc=%errorlevel%"
type "%out%\edge.txt"
if not "%rc%"=="0" goto done
if not exist "%out%\edge.bmp" set "rc=44"
findstr /r /c:"edge ticks=640 away=0 .*cutInstances=[1-9]" "%out%\edge.txt" >nul || set "rc=45"
findstr /c:"edge ticks=640 away=1 " "%out%\edge.txt" >nul || set "rc=46"
findstr /r /c:"house=1 .*loose=[1-9]" "%out%\edge.txt" >nul || set "rc=47"
:done
popd
echo Output in "%out%"
echo Test exit code %rc%
if /i not "%~1"=="--no-pause" if /i not "%~2"=="--no-pause" pause
exit /b %rc%
