@echo off
setlocal EnableExtensions
title Cradle of Nightmare - Smooth Patch Setup
cd /d "%~dp0"
set "PWSH="
if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PWSH for /f "delims=" %%I in ('where pwsh.exe 2^>nul') do if not defined PWSH set "PWSH=%%I"
if defined PWSH goto run
echo.
echo PowerShell 7 is required to apply the patch.
echo Setup can install it using Windows Package Manager.
choice /c YN /n /m "Install PowerShell 7 now? [Y/N] "
if errorlevel 2 goto manual
where winget.exe >nul 2>&1
if errorlevel 1 goto manual
winget install --id Microsoft.PowerShell --exact --source winget
if errorlevel 1 goto manual
if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if not defined PWSH goto manual
:run
"%PWSH%" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Install.ps1" -Interactive
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" echo Setup did not complete. Read the message above; original Steam game is unchanged.
pause
exit /b %RESULT%
:manual
echo.
echo Install PowerShell 7 from https://github.com/PowerShell/PowerShell/releases
echo Then double-click Install.cmd again.
pause
exit /b 1
