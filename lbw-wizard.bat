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
rem
rem  Nota: CMD no admite rutas de red (\\servidor\recurso, carpetas compartidas
rem  de Parallels/VMware, unidades de red) como carpeta actual. Si este .bat
rem  esta en una de esas, el lanzador trabaja en una copia local y al terminar
rem  devuelve los .rsc generados a la carpeta original.
rem =====================================================================
setlocal EnableExtensions
title LBW Wizard - Windows

set "AQUI=%~dp0"
set "COPIADO="
for %%I in ("%~dp0.") do set "ORIGEN=%%~fI"
set "DEST=%ORIGEN%"

if not exist "%ORIGEN%\lbw-wizard.sh" goto faltascript
if "%AQUI:~0,2%"=="\\" goto esred
goto listo

:esred
set "DEST=%LOCALAPPDATA%\lbw-wizard"
set "COPIADO=1"
echo Este lanzador esta en una carpeta de red:
echo    %ORIGEN%
echo Windows no puede trabajar directamente ahi, asi que uso una copia local:
echo    %DEST%
echo.
if not exist "%DEST%" md "%DEST%" >nul 2>&1
copy /y "%ORIGEN%\lbw-wizard.sh" "%DEST%\lbw-wizard.sh" >nul 2>&1
if errorlevel 1 goto nocopia
goto listo

:nocopia
echo No pude copiar lbw-wizard.sh a %DEST%
echo Copia la carpeta completa a tu disco local (por ejemplo al Escritorio)
echo y vuelve a abrir el .bat desde ahi.
goto fin

:faltascript
echo No encuentro lbw-wizard.sh junto a este archivo.
echo Deja los dos en la misma carpeta y vuelve a abrir este .bat.
goto fin

:listo
pushd "%DEST%" >nul 2>&1
if errorlevel 1 goto nopushd

where wsl.exe >nul 2>&1
if errorlevel 1 goto gitbash
wsl.exe -e bash -c "exit 0" >nul 2>&1
if errorlevel 1 goto sindistro

echo Abriendo LBW Wizard con WSL...
echo.
wsl.exe -e bash ./lbw-wizard.sh %*
goto devolver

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
goto devolver

:gitbash
set "GB="
if exist "%ProgramFiles%\Git\bin\bash.exe" set "GB=%ProgramFiles%\Git\bin\bash.exe"
if not defined GB if exist "%LocalAppData%\Programs\Git\bin\bash.exe" set "GB=%LocalAppData%\Programs\Git\bin\bash.exe"
if not defined GB goto nada
echo Usando Git Bash (experimental). Si falta algun programa, el asistente te lo dira.
echo.
"%GB%" --login -i ./lbw-wizard.sh %*
goto devolver

:nada
echo No encontre WSL con Linux ni Git Bash.
echo.
echo Opcion recomendada: abre PowerShell como administrador y escribe
echo     wsl --install -d Ubuntu
echo Reinicia, abre "Ubuntu" una vez y vuelve a abrir este archivo.
echo (Requiere Windows 10 version 2004 o superior, o Windows 11.)
goto devolver

:nopushd
echo No pude entrar a la carpeta %DEST%
goto fin

:devolver
if not defined COPIADO goto cerrar
echo.
if not exist "%DEST%\lbw-*.rsc" goto sinrsc
echo Copiando los archivos generados a la carpeta original...
copy /y "%DEST%\lbw-*.rsc" "%ORIGEN%\" >nul 2>&1
if errorlevel 1 goto rscaqui
echo Listo: los .rsc estan junto a este lanzador.
goto cerrar

:rscaqui
echo No pude copiarlos de vuelta. Los .rsc quedaron en:
echo    %DEST%
goto cerrar

:sinrsc
echo (No se genero ningun .rsc en esta sesion.)

:cerrar
popd >nul 2>&1

:fin
echo.
pause
endlocal
