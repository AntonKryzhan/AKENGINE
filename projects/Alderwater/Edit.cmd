@echo off
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "scene=Alderwater"
set "mode=auto"
set "workers=4"
if /i "%~1"=="Dawn" set "scene=Dawn"
if /i "%~1"=="Oak" set "scene=Oak"
if /i "%~2"=="cpu" (
    set "mode=cpu"
    set "workers=0"
)
if not exist "Runtime\ak_editor.exe" goto missing
if not exist "project.akproject" goto missing
if not exist "project.aksettings" goto missing
if not exist "Scenes\%scene%.akscene" goto missing
if not exist "Assets\." goto missing
echo Opening %scene% in AK Editor. Loading the meadow may take a moment.
"Runtime\ak_editor.exe" --project "%CD%" "Scenes/%scene%.akscene" --viewport %mode% --workers %workers% --no-vt
set "rc=%errorlevel%"
if "%rc%"=="0" goto done
echo Editor exited with code %rc%.
if /i "%mode%"=="auto" echo Try Edit-CPU.cmd %scene% for software preview.
echo See "%TEMP%\AKEditor-*.log" for startup diagnostics.
pause
goto done
:missing
echo Incomplete project. Merge the Alderwater folder with the installed game.
echo Expected project.akproject, Scenes, Assets and Runtime next to Edit.cmd.
set "rc=2"
pause
:done
popd
exit /b %rc%
