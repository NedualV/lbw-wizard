@echo off
rem =====================================================================
rem  LBW Wizard - lanzador para Windows
rem  Autor:  Nedual Vargas (@NEDUALV)   Repo: https://github.com/NedualV/lbw-wizard
rem  Licencia: GPL-3.0-or-later (ver LICENSE)
rem
rem  El asistente es un script de bash. Este archivo solo lo abre en Windows:
rem    1) con WSL (Ubuntu dentro de Windows). Es la forma recomendada.
rem    2) si no hay WSL, con Git Bash (experimental: puede faltar tput).
rem  No modifica el router ni el sistema: eso lo hace el asistente, con tu OK.
rem =====================================================================
setlocal EnableExtensions
title LBW Wizard - Windows
cd /d "%~dp0"
if not exist "lbw-wizard.sh" (
  echo No encuentro lbw-wizard.sh junto a este archivo.
  echo Deja los dos en la misma carpeta y vuelve a abrir este .bat.
  goto fin
)

where wsl.exe >nul 2>&1
if errorlevel 1 goto gitbash
wsl.exe -e bash -c "exit 0" >nul 2>&1
if errorlevel 1 goto sindistro

echo Abriendo LBW Wizard con WSL...
echo.
wsl.exe --cd "%~dp0." -e bash ./lbw-wizard.sh %*
goto fin

:sindistro
echo WSL esta en este equipo, pero no tiene ninguna distribucion de Linux.
echo Lo recomendado es instalar Ubuntu en WSL (gratis, hace falta reiniciar).
echo.
choice /c SN /m "Instalar Ubuntu en WSL ahora (S) o intentar con Git Bash (N)"
if errorlevel 2 goto gitbash
echo.
wsl.exe --install -d Ubuntu
echo.
echo Cuando termine: reinicia Windows, abre "Ubuntu" una vez para crear tu usuario
echo y vuelve a abrir este archivo.
goto fin

:gitbash
set "GB="
if exist "%ProgramFiles%\Git\bin\bash.exe" set "GB=%ProgramFiles%\Git\bin\bash.exe"
if not defined GB if exist "%LocalAppData%\Programs\Git\bin\bash.exe" set "GB=%LocalAppData%\Programs\Git\bin\bash.exe"
if not defined GB goto nada
echo Usando Git Bash (experimental). Si falta algun programa, el asistente te lo dira.
echo.
"%GB%" --login -i ./lbw-wizard.sh %*
goto fin

:nada
echo No encontre WSL con Linux ni Git Bash.
echo.
echo Opcion recomendada: abre PowerShell como administrador y escribe
echo     wsl --install -d Ubuntu
echo Reinicia, abre "Ubuntu" una vez y vuelve a abrir este archivo.
echo (Requiere Windows 10 version 2004 o superior, o Windows 11.)

:fin
echo.
pause
endlocal
