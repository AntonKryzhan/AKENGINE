@echo off
setlocal DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "editor=.\ak_editor.exe"
if exist "..\ak_editor.exe" set "editor=..\ak_editor.exe"
if not "%~1"=="" set "editor=%~f1"
if not exist "%editor%" (
    echo Drag ak_editor.exe onto Editor.cmd or put Aster in the AKENGINE folder.
    pause
    popd
    exit /b 1
)
"%editor%" --project . Aster.akscene --viewport auto --workers 4 --lod-error-px 2
set "rc=%errorlevel%"
if not "%rc%"=="0" pause
popd
exit /b %rc%
