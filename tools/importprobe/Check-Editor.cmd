@echo off
setlocal DisableDelayedExpansion
set "BIN=%~dp0"
if not exist "%BIN%ak_editor.exe" exit /b 2
if not defined TEMP exit /b 2
set "RUN=%TEMP%\AKEditorCheck-%RANDOM%-%RANDOM%"
mkdir "%RUN%" || exit /b 3
pushd "%RUN%" || exit /b 3
echo Session folder "%RUN%"
mkdir Assets || goto failed
if /i "%~1"=="/test" goto test
"%BIN%ak_editor.exe" --new-3d --assets Assets --profiler --profile Session.json
if errorlevel 1 goto failed
echo Output "%RUN%"
popd
pause
exit /b 0

:test
"%BIN%ak_editor.exe" --new-3d --assets Assets --headless --viewport cpu --profile Imports.json ^
 --edit "assets.import %BIN%samples\house.obj" --edit "assets.use house.obj" ^
 --edit "assets.import %BIN%samples\foreign.obj" --edit "assets.use foreign.obj" ^
 --edit "assets.import %BIN%samples\binary.fbx" --edit "assets.use binary.fbx" ^
 --edit "assets.import %BIN%samples\move.fbx" --edit "assets.use move.fbx" --edit "set anim.mode loop" ^
 --edit "assets.import %BIN%samples\skin.fbx" --edit "assets.use skin.fbx" --edit "set anim.mode loop" ^
 --edit "assets.import %BIN%samples\mesh.gltf" --edit "assets.use mesh.gltf" ^
 --edit "assets.import %BIN%samples\scan.jpeg" --edit "assets.use scan.jpeg" ^
 --edit "assets.import %BIN%samples\rle.psd" --edit "assets.use rle.psd" ^
 --edit "assets.import %BIN%samples\check.png" --edit "assets.use check.png" ^
 --save Sample.akscene --render Imports.bmp
if errorlevel 1 goto failed
if not exist "Assets\images\brick red.jpg" goto failed
if not exist "Imports.json" goto failed
if not exist "Imports.bmp" goto failed
"%BIN%ak_editor.exe" --new-3d --assets Assets --headless --viewport cpu --edit texgen.begin --render Texgen.bmp
if errorlevel 1 goto failed
if not exist "Texgen.bmp" goto failed
"%BIN%ak_player.exe" Sample.akscene --assets Assets --headless --ticks 30 --renderer software --render Player.bmp
if errorlevel 1 goto failed
if not exist "Player.bmp" goto failed
echo Passed imports, editor render, TEXGEN and player reload
popd
exit /b 0

:failed
echo Check failed. Output "%RUN%"
popd
if /i not "%~1"=="/test" pause
exit /b 1
