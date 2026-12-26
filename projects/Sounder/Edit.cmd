@echo off
setlocal
pushd "%~dp0" || exit /b 1
set "editor=..\..\ak_editor.exe"
if not exist "%editor%" set "editor=..\..\build\cmake\Win64\ak_editor.exe"
if not exist "%editor%" set "editor=..\..\build\Win64\ak_editor.exe"
if not exist "%editor%" (
    echo Cannot find ak_editor.exe. Extract the full kit or build the editor.
    goto fail
)
set "module=Build\Scripts\Sounder.akdlm"
if /i "%~1"=="rebuild" goto build
if exist "%module%" goto launch
:build
if not exist "..\..\scripts\build_scripts.py" (
    echo Extract the matching Build\Scripts folder from the Sounder editor kit.
    goto fail
)
if not defined DLM_HOME (
    echo Set DLM_HOME to the DLM checkout before building game scripts.
    goto fail
)
python "..\..\scripts\build_scripts.py" . --lib "%DLM_HOME%\lib" -o "%module%"
if errorlevel 1 goto fail
:launch
"%editor%" --project "." --scripts "%module%"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" pause
exit /b %rc%
:fail
popd
pause
exit /b 1
