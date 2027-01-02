@echo off
setlocal EnableExtensions DisableDelayedExpansion
pushd "%~dp0" || exit /b 1
set "pkg=AKENGINE_FX30-FX37_Win64.zip"
set "url=https://raw.githubusercontent.com/AntonKryzhan/AKENGINE/main/downloads/FX37"
set "expected=06caed6e0810667dfb47d55690957a8186202b64b39305d1117907304167b3c4"
set "tempname=%pkg%.%RANDOM%-%RANDOM%.partial"
if exist "%tempname%" goto failed
if exist "%pkg%" (
    set "candidate=%pkg%"
    goto verify
)
for %%i in (001 002 003 004 005 006) do (
    if not exist "%pkg%.%%i" (
        echo Downloading part %%i of 006...
        curl.exe -fL --retry 3 -o "%tempname%" "%url%/%pkg%.%%i" || goto failed
        ren "%tempname%" "%pkg%.%%i" || goto failed
    )
)
copy /b "%pkg%.001"+"%pkg%.002"+"%pkg%.003"+"%pkg%.004"+"%pkg%.005"+"%pkg%.006" "%tempname%" >nul || goto failed
set "candidate=%tempname%"
:verify
echo Checking SHA-256...
powershell.exe -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; if ((Get-FileHash -Algorithm SHA256 -LiteralPath $env:candidate).Hash -ne $env:expected) { exit 1 }" || goto failed
if "%candidate%"=="%tempname%" ren "%tempname%" "%pkg%" || goto failed
echo Verified "%CD%\%pkg%"
echo Extract this ZIP into the AKENGINE root. No files were installed.
popd
if /i not "%~1"=="--no-pause" pause
exit /b 0
:failed
echo Could not assemble or verify the ZIP. Check available space, the connection and the SHA-256 list.
echo Existing files were kept. Move any damaged parts aside before retrying.
popd
if /i not "%~1"=="--no-pause" pause
exit /b 1
