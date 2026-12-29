@echo off
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "mode=auto"
set "workers=4"
if /i "%~1"=="cpu" (
    set "mode=cpu"
    set "workers=0"
)
if not exist "Runtime\ak_editor.exe" goto missing
if not exist "Scenes\Field.akscene" goto missing
if not exist "Assets\Meadow.treegen" goto missing
if not exist "Assets\FieldOak.treegen" goto missing
if not exist "Assets\HillOak.treegen" goto missing
"Runtime\ak_editor.exe" "Scenes/Field.akscene" --assets Assets --workers %workers% --viewport %mode% --no-vt
set "rc=%errorlevel%"
if "%rc%"=="0" goto done
echo Editor exited with code %rc%.
if /i "%mode%"=="auto" echo Try Edit-Field.cmd cpu for a software preview.
echo See "%TEMP%\AKEditor-*.log" for startup diagnostics.
pause
goto done
:missing
echo Incomplete game. Merge the Alderwater folder with the installed Detail demo and Editor.
set "rc=2"
pause
:done
popd
exit /b %rc%
