@echo off
setlocal
chcp 65001 >nul
cd /d "%~dp0"
set "demo=local\demo-%RANDOM%-%RANDOM%.db"
call :run --db "%demo%" init || goto fail
call :run --db "%demo%" stock || goto fail
call :run --db "%demo%" plan 1 --date 2026-11-27 || goto fail
call :run --db "%demo%" --engine java ship 1 --date 2026-11-27 || goto fail
call :run --db "%demo%" stock || goto fail
pause
exit /b 0
:fail
echo Demo failed.
pause
exit /b 1
:run
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0run.ps1" %*
exit /b %errorlevel%
