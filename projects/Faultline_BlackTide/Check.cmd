@echo off
setlocal
pushd "%~dp0" || exit /b 1
echo Checking weapons, buildings and movement...
"Faultline.exe" --test > BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Checking incoming fire...
"Faultline.exe" --hold >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Checking the full route, checkpoints and backup recovery...
"Faultline.exe" --playthrough >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Checking Vulkan hits, heat, holes, detached walls and slab impacts...
"Faultline.exe" --gpu-test >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Checking the route with Vulkan physics and checkpoint recovery...
echo [GPU route and recovery] >> BlackTide-test.log
"Faultline.exe" --gpu-playthrough >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Checking CPU and Vulkan simulation, 480 ticks per run, rendering excluded...
echo [CPU reference, 480 ticks, CPU debris] >> BlackTide-test.log
"Faultline.exe" --cpu-sim >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo [Vulkan physics, 480 ticks, rendering excluded] >> BlackTide-test.log
"Faultline.exe" --gpu-sim >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Rendering three Vulkan frames with debris and fine particles...
"Faultline.exe" 2 76 "%TEMP%\BlackTide-impact.bmp" >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Frame saved to "%TEMP%\BlackTide-impact.bmp"
echo Rendering the damaged harbour...
"Faultline.exe" 9 124 "%TEMP%\BlackTide-harbour.bmp" >> BlackTide-test.log 2>&1
if errorlevel 1 goto failed
echo Frame saved to "%TEMP%\BlackTide-harbour.bmp"
findstr /B /L /C:"[" /C:"steps_us=" /C:"Vulkan sweeps=" /C:"Vulkan resident bodies=" /C:"Vulkan surfaces=" /C:"simulation_us=" BlackTide-test.log
echo PASS. Review BlackTide-test.log
pause
popd
exit /b 0
:failed
type BlackTide-test.log
popd
pause
exit /b 1
