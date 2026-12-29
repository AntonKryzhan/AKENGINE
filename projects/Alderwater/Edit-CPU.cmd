@echo off
setlocal DisableDelayedExpansion
set "scene=Alderwater"
if /i "%~1"=="Dawn" set "scene=Dawn"
if /i "%~1"=="Oak" set "scene=Oak"
"%~dp0Edit.cmd" %scene% cpu
