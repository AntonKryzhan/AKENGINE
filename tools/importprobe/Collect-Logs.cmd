@echo off
setlocal DisableDelayedExpansion
set "AK_DUMPS=0"
if /i "%~1"=="/dumps" set "AK_DUMPS=1"
echo Collecting up to 20 recent AKEditor logs plus the latest profile and workflow log.
echo Logs can include local paths. Nothing is uploaded.
if "%AK_DUMPS%"=="1" echo Including matching minidumps. These can contain fragments of memory.
powershell.exe -NoLogo -NoProfile -Command "$ErrorActionPreference='Stop'; $t=$env:TEMP; $logs=@(Get-ChildItem -LiteralPath $t -Filter 'AKEditor-*.log' -File | Where-Object { $_.Name -match '^AKEditor-\d+-\d+\.log$' } | Sort-Object LastWriteTime -Descending | Select-Object -First 20); if (!$logs.Count) {throw 'No AKEditor logs found in TEMP'}; $files=@($logs.FullName); if ($env:AK_DUMPS -eq '1') {foreach ($log in $logs) {$d=[IO.Path]::ChangeExtension($log.FullName,'dmp'); if (Test-Path -LiteralPath $d -PathType Leaf) {$files+=$d}}}; $session=Get-ChildItem -LiteralPath $t -Filter 'AKEditorCheck-*' -Directory | Where-Object { !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object {Join-Path $_.FullName 'Session.json'} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf} | ForEach-Object {Get-Item -LiteralPath $_} | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($session) {$files+=$session.FullName}; $test=Get-ChildItem -LiteralPath $t -Filter 'AKEditorWorkflow-*' -Directory | Where-Object { !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object {Join-Path $_.FullName 'Workflow.log'} | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf} | ForEach-Object {Get-Item -LiteralPath $_} | Where-Object { !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if ($test) {$files+=$test.FullName}; $zip=Join-Path $t ('AKEditor-Report-'+[guid]::NewGuid().ToString('N')+'.zip'); Compress-Archive -LiteralPath $files -DestinationPath $zip; Write-Host $zip; Start-Process explorer.exe ('/select,'+[char]34+$zip+[char]34)"
if errorlevel 1 (
    echo Collection failed. Close the editor and try again, or open "%TEMP%" and copy AKEditor-*.log manually.
    pause
    exit /b 1
)
pause
exit /b 0
