@echo off
setlocal
pushd "%~dp0" || exit /b 1
if exist "..\..\build\Win64\ak_editor.exe" (
    "..\..\build\Win64\ak_editor.exe" "%CD%\BlackTide.akscene" --assets "%CD%" --edit "viewport.reset"
) else if exist "..\..\ak_editor.exe" (
    "..\..\ak_editor.exe" "%CD%\BlackTide.akscene" --assets "%CD%" --edit "viewport.reset"
) else if exist "..\..\build\cmake\Win64\ak_editor.exe" (
    "..\..\build\cmake\Win64\ak_editor.exe" "%CD%\BlackTide.akscene" --assets "%CD%" --edit "viewport.reset"
) else (
    powershell.exe -NoProfile -STA -Command "Add-Type -AssemblyName System.Windows.Forms; $p=New-Object Windows.Forms.OpenFileDialog; $p.Title='Select AK Engine editor'; $p.Filter='AK Engine editor|ak_editor.exe'; if($p.ShowDialog() -eq 'OK'){ $root=(Get-Location).Path; $scene=Join-Path $root 'BlackTide.akscene'; & $p.FileName $scene --assets $root --edit viewport.reset; exit $LASTEXITCODE }"
)
set "rc=%errorlevel%"
popd
if not "%rc%"=="0" (
    echo Faultline stopped with exit code %rc%.
    pause
)
exit /b %rc%
