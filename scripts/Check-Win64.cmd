@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "bin=%~dp0"
set "work=%TEMP%\AKENGINE-check-%RANDOM%-%RANDOM%"
mkdir "%work%" || exit /b 1
pushd "%work%" || exit /b 1
echo Logs and output in "%work%"
set "module=%bin%test.akdlm"
echo Checking the Editor and Player with the same test DLL...
"%bin%ak_editor.exe" "%bin%Smoke.akscene" --headless --scripts "%module%" --edit "select Box" --edit "script.add Motor" --edit "script.param 0 6" --edit "script.target 3" --edit "script.channel 4" --edit "script.add Watch" --edit "script.channel 4" --save simulation.akscene > setup.log 2>&1 || goto failed
"%bin%ak_editor.exe" simulation.akscene --headless --scripts "%module%" --edit "simulate 60" --save editor.akscene > editor.log 2>&1 || goto failed
"%bin%ak_player.exe" simulation.akscene --headless --scripts "%module%" --ticks 60 --save player.akscene --stream-stats > player.log 2>&1 || goto failed
fc /b editor.akscene player.akscene > compare.log || goto failed
for %%S in ("components=2" "delivered=33" "traces=120") do (
    findstr /l /c:"%%~S" player.log >nul || goto failed
)
echo Checking project switch while asset verification is running...
"%bin%ak_workspaceprobe.exe" --asset-cards > assets.log 2>&1 || goto failed
if /i "%~1"=="--hardware" (
    "%bin%ak_workspaceprobe.exe" --hardware > device.log 2>&1 || goto failed
    type device.log
    for %%M in (vulkan studio-next-vulkan gizmos-vulkan land-vulkan texgen-vulkan) do (
        mkdir %%M || goto failed
        cd %%M || goto failed
        "%bin%ak_workspaceprobe.exe" --%%M > run.log 2>&1 || goto failed
        cd ..
    )
)
echo PASS - 60 ticks matched, 2 components, 33 deliveries, 120 traces, asset switch complete.
popd
if not defined CI pause
exit /b 0

:failed
echo FAILED - review the logs in "%work%"
popd
if not defined CI pause
exit /b 1
