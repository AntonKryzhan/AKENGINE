@echo off
setlocal
chcp 65001 >nul
pushd "%~dp0" || exit /b 1
if not exist "tools\s10probe\run_s10.py" cd /d "..\.."
if not exist "tools\s10probe\run_s10.py" (
    echo Extract the full S10 package before running the tests.
    goto failed
)
if exist "python\python.exe" (
    "python\python.exe" -X utf8 -B "tools\s10probe\run_s10.py" %*
) else (
    where python.exe >nul 2>nul
    if errorlevel 1 (
        echo Missing bundled Python. Extract the full S10 package.
        goto failed
    )
    python.exe -X utf8 -B "tools\s10probe\run_s10.py" %*
)
if errorlevel 1 goto failed
popd
pause
exit /b 0
:failed
popd
pause
exit /b 1
