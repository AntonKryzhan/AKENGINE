@echo off
call "%~dp0Run-S10.cmd" --smoke-only
exit /b %errorlevel%
