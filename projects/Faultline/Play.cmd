@echo off
setlocal
pushd "%~dp0" || exit /b 1
if not exist "Faultline.exe" (
    echo Extract AKENGINE_Faultline_Win64.zip first.
    popd
    pause
    exit /b 1
)
"Faultline.exe"
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" (
    echo Faultline stopped with exit code %rc%.
    pause
)
exit /b %rc%
