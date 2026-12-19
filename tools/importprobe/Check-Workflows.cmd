@echo off
setlocal DisableDelayedExpansion
set "BIN=%~dp0"
if not defined TEMP exit /b 2
if not exist "%BIN%ak_workflows.exe" exit /b 2
set "RUN=%TEMP%\AKEditorWorkflow-%RANDOM%-%RANDOM%"
mkdir "%RUN%" || exit /b 3
pushd "%RUN%" || exit /b 3
echo Test session "%RUN%"
mkdir incoming || goto failed
mkdir incoming\images || goto failed
mkdir incoming\mats || goto failed
copy /y "%BIN%samples\skin.fbx" incoming\ >nul || goto failed
copy /y "%BIN%samples\house.obj" incoming\ >nul || goto failed
copy /y "%BIN%samples\check.png" incoming\ >nul || goto failed
copy /y "%BIN%samples\mats\house red.mtl" incoming\mats\ >nul || goto failed
copy /y "%BIN%samples\images\brick red.jpg" incoming\images\ >nul || goto failed
set "MODE=--vulkan"
if /i "%~1"=="/cpu" set "MODE="
if not defined MODE echo CPU check only. A Vulkan preview can be unavailable.
echo Running Play, Timeline, TEXGEN and Infinite Game. Please wait...
"%BIN%ak_workflows.exe" %MODE% > Workflow.log 2>&1
set "RESULT=%ERRORLEVEL%"
echo Exit code %RESULT%>> Workflow.log
type Workflow.log
if not "%RESULT%"=="0" goto failed
echo Checks passed. Results in "%RUN%"
popd
if /i not "%~2"=="/batch" pause
exit /b 0

:failed
echo Check failed. Keep "%RUN%" and run Collect-Logs.cmd
popd
if /i not "%~2"=="/batch" pause
exit /b 1
