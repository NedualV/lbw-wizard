# =====================================================================
#  LBW Wizard - Asistente Multi-WAN para MikroTik RouterOS v7  (PowerShell 5.1)
#  Balanceo PCC + failover recursivo con doble probe por ISP
#
#  Autor:     Nedual Vargas (@NEDUALV)
#  Copyright (C) 2026 Nedual Vargas
#  Repo:      https://github.com/NedualV/lbw-wizard
#  SPDX-License-Identifier: GPL-3.0-or-later
#
#  Port nativo de lbw-wizard.sh a Windows PowerShell 5.1 (sin WSL, sin instalar nada).
#  Uso:  powershell -ExecutionPolicy Bypass -File lbw-wizard.ps1
#  Escribe los .rsc y el perfil en la carpeta actual. No guarda contrasenas.
# =====================================================================
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $here 'LbwGen.psm1') -Force
. (Join-Path $here 'LbwUi.ps1')
. (Join-Path $here 'LbwCmds.ps1')
. (Join-Path $here 'LbwSsh.ps1')
. (Join-Path $here 'LbwSteps.ps1')
. (Join-Path $here 'LbwMain.ps1')

try {
  Initialize-LbwTerm
  Reset-State
  Show-Banner
  Test-Reqs
  Wait-Enter
  Show-Screen0
  Start-Connect
  Show-MainMenu
} finally {
  try { Remove-LbwTempKey } catch {}
  try { [Console]::CursorVisible = $true } catch {}
}
