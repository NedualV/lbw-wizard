@echo off
rem =====================================================================
rem  LBW Wizard - lanzador para Windows (PowerShell nativo, sin WSL)
rem  Autor:  Nedual Vargas (@NEDUALV)   Repo: https://github.com/NedualV/lbw-wizard
rem  Licencia: GPL-3.0-or-later (ver LICENSE)
rem
rem  Abre el asistente con el Windows PowerShell que ya trae Windows 10/11.
rem  No necesita WSL, Git Bash, Python ni permisos de administrador.
rem  Solo requiere el Cliente OpenSSH (ssh.exe y scp.exe), que viene activo
rem  en Windows 10/11 recientes; el asistente te explica como activarlo.
rem  No modifica el router ni el sistema: eso lo hace el asistente, con tu OK.
rem
rem  Carpeta de red (\\servidor\recurso, Parallels, VMware, NAS): CMD no la
rem  admite como carpeta actual. En ese caso se trabaja en una copia local
rem  (%LOCALAPPDATA%\lbw-wizard) y al terminar se devuelven los .rsc y el perfil.
rem =====================================================================
setlocal EnableExtensions
title LBW Wizard - Windows

set "AQUI=%~dp0"
for %%I in ("%~dp0.") do set "ORIGEN=%%~fI"
set "PS1=%ORIGEN%\windows\lbw-wizard.ps1"
set "TRABAJO=%ORIGEN%"
set "COPIADO="

if not exist "%PS1%" goto faltan
where powershell.exe >nul 2>nul
if errorlevel 1 goto sinps
if "%AQUI:~0,2%"=="\\" goto esred
goto listo

:esred
set "TRABAJO=%LOCALAPPDATA%\lbw-wizard"
set "COPIADO=1"
echo Este lanzador esta en una carpeta de red:
echo    %ORIGEN%
echo Windows no puede trabajar directamente ahi, asi que uso una copia local:
echo    %TRABAJO%
echo Al terminar, los .rsc y el perfil se devuelven a la carpeta original.
echo.
if not exist "%TRABAJO%\windows" mkdir "%TRABAJO%\windows" >nul 2>nul
copy /y "%ORIGEN%\windows\*.ps1" "%TRABAJO%\windows\" >nul
copy /y "%ORIGEN%\windows\*.psm1" "%TRABAJO%\windows\" >nul
if errorlevel 1 goto errcopia
set "PS1=%TRABAJO%\windows\lbw-wizard.ps1"

:listo
rem Un ZIP bajado de Internet marca los archivos como "de otra red": se
rem desbloquean para que PowerShell no pregunte nada. Solo toca esta carpeta.
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath (Split-Path -Parent '%PS1%') | Unblock-File -ErrorAction SilentlyContinue" >nul 2>nul

pushd "%TRABAJO%" >nul 2>nul
if errorlevel 1 goto errcarpeta

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "RC=%ERRORLEVEL%"

if not defined COPIADO goto sincopia
echo.
echo Devolviendo los archivos generados a la carpeta original:
echo    %ORIGEN%
copy /y "%TRABAJO%\*.rsc" "%ORIGEN%\" >nul 2>nul
copy /y "%TRABAJO%\lbw-perfil-*.conf" "%ORIGEN%\" >nul 2>nul
:sincopia
popd >nul 2>nul

if "%RC%"=="0" goto fin
echo.
echo El asistente termino con codigo %RC%. Si ves un error arriba, copialo
echo y abre un issue en https://github.com/NedualV/lbw-wizard/issues
:fin
echo.
pause
endlocal & exit /b %RC%

:faltan
echo No encuentro la carpeta "windows" junto a este archivo:
echo    %ORIGEN%\windows\lbw-wizard.ps1
echo Descomprime el ZIP completo y abre lbw-wizard.bat desde la carpeta
echo descomprimida, sin sacarlo de ahi.
echo.
pause
exit /b 1

:sinps
echo No encuentro powershell.exe. Este lanzador necesita Windows 10 u 11.
echo.
pause
exit /b 1

:errcopia
echo No pude copiar los archivos a %TRABAJO%.
echo Copia la carpeta del repo a un disco local (por ejemplo C:\) y vuelve a abrirlo.
echo.
pause
exit /b 1

:errcarpeta
echo No pude entrar a la carpeta de trabajo:
echo    %TRABAJO%
echo.
pause
exit /b 1
