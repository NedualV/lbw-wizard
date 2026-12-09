# =====================================================================
#  LbwUi.ps1 - terminal, controles y validadores del LBW Wizard (PowerShell 5.1)
#  Port de lbw-wizard.sh v3.3 (Nedual Vargas, GPL-3.0-or-later). Se carga con
#  dot-source desde lbw-wizard.ps1. Archivo UTF-8 con BOM (lleva acentos y marcos).
# =====================================================================

$script:VERSION = '3.3'
$script:AUTHOR = 'Nedual Vargas (@NEDUALV)'
$script:REPO_URL = 'https://github.com/NedualV/lbw-wizard'
$script:TOTAL_STEPS = 7
$script:STEP_NAMES = @('', 'Router', 'Modo', 'Proveedores', 'Reparto', 'Red local', 'Extras', 'Resumen')
$script:BACK = $false
$script:PREFILL = $false
$script:T = @{}          # variables temporales de los controles ("T:nombre")

# ============================ Terminal ===============================
function Enable-LbwVt {
  # VT (secuencias ANSI) en consolas Windows 10/11. En conhost antiguo falla -> sin color.
  if ([Environment]::OSVersion.Platform -ne 'Win32NT') { return $true }
  try {
    if (-not ('LbwNative.Con' -as [type])) {
      Add-Type -Namespace LbwNative -Name Con -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int h);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool GetConsoleMode(System.IntPtr h, out uint m);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool SetConsoleMode(System.IntPtr h, uint m);
'@
    }
    $h = [LbwNative.Con]::GetStdHandle(-11)
    $m = 0
    if (-not [LbwNative.Con]::GetConsoleMode($h, [ref]$m)) { return $false }
    if (($m -band 4) -ne 0) { return $true }
    return [LbwNative.Con]::SetConsoleMode($h, ($m -bor 4))
  } catch { return $false }
}


# --- Simbolos seguros: la consola clasica de Windows 10 (conhost) no tiene en su fuente
#     ciertos simbolos y los dibuja como cuadritos. Se traducen a otros que si existen.
#     Windows Terminal (WT_SESSION) y Linux/Mac los muestran bien y no se tocan.
$script:SAFEG = $false
function ConvertTo-LbwSafe {
  param([string]$s)
  $m = @(@(0x25C6,0x2666), @(0x276F,0x25BA), @(0x2714,0x221A), @(0x2716,0x00D7), @(0x26A0,0x21), @(0x2501,0x2550),
         @(0x256D,0x250C), @(0x256E,0x2510), @(0x2570,0x2514), @(0x256F,0x2518), @(0x23F3,0x00BB), @(0x280B,0x00BB),
         @(0x2605,0x2A), @(0x2587,0x2588), @(0x25B6,0x25BA))
  foreach ($p in $m) { $s = $s.Replace([string][char]$p[0], [string][char]$p[1]) }
  $s
}
$script:OUT = New-Object PSObject
$script:OUT | Add-Member -MemberType ScriptMethod -Name Write -Value { param([string]$s) if ($script:SAFEG) { $s = ConvertTo-LbwSafe $s }; [Console]::Out.Write($s) }
$script:ERR = New-Object PSObject
$script:ERR | Add-Member -MemberType ScriptMethod -Name Write -Value { param([string]$s) if ($script:SAFEG) { $s = ConvertTo-LbwSafe $s }; [Console]::Error.Write($s) }

function Initialize-LbwTerm {
  try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
  try { [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
  $script:SAFEG = $false
  if ($env:LBW_SAFE -eq '1') { $script:SAFEG = $true }
  elseif ($env:LBW_UNICODE -ne '1' -and $env:OS -eq 'Windows_NT' -and -not $env:WT_SESSION) { $script:SAFEG = $true }
  $script:TTY = (-not [Console]::IsInputRedirected) -and (-not [Console]::IsOutputRedirected)
  $outtty = -not [Console]::IsOutputRedirected
  $useColor = $outtty -and (-not $env:NO_COLOR)
  if ($useColor) { $useColor = Enable-LbwVt }
  $script:COLOR = $useColor
  $script:ESC = [string][char]27
  if ($useColor) {
    $script:N = $script:ESC + '[0m'; $script:BOLD = $script:ESC + '[1m'
  } else { $script:N = ''; $script:BOLD = '' }
  $script:CA = Get-LbwColor 45; $script:CO = Get-LbwColor 42; $script:CW = Get-LbwColor 214
  $script:CE = Get-LbwColor 203; $script:CD = Get-LbwColor 245; $script:CT = Get-LbwColor 255; $script:CB = Get-LbwColor 39
  $script:PAL = @(45, 171, 214, 42, 203, 111)
  Set-LbwLayout
}
function Get-LbwColor { param([int]$n) if ($script:COLOR) { $script:ESC + '[38;5;' + $n + 'm' } else { '' } }

function Set-LbwLayout {
  $cols = 0
  if ($env:LBW_COLS -and $env:LBW_COLS -match '^[0-9]+$') { $cols = [int]$env:LBW_COLS }
  else {
    try { if (-not [Console]::IsOutputRedirected) { $cols = [Console]::WindowWidth } } catch { $cols = 0 }
    if ($cols -le 0) { $cols = 80 }
  }
  if ($cols -lt 44) { $cols = 44 }
  $w = $cols - 4; if ($w -gt 120) { $w = 120 }; if ($w -lt 40) { $w = 40 }
  $mg = [int][math]::Floor(($cols - $w) / 2); if ($mg -lt 1) { $mg = 1 }
  $script:COLS = $cols; $script:WIDTH = $w; $script:MARGIN = $mg
  $script:M = ' ' * $mg
  $script:INNER = $w - 4
}

function Split-List {   # IFS=',' read -ra
  param([string]$s)
  if ([string]::IsNullOrEmpty($s)) { return }
  $a = $s.Split(',')
  $n = $a.Count
  if ($a[$n - 1] -ceq '') { $n-- }
  for ($j = 0; $j -lt $n; $j++) { $a[$j] }
}
function Write-LbwOut { param([string]$s) $script:OUT.Write($s + "`n") }   # siempre LF, como echo
function Strip-LbwAnsi { param([string]$s) [regex]::Replace($s, '\x1b\[[0-9;?]*[A-Za-z]', '') }
function Get-LbwVlen { param([string]$s) (Strip-LbwAnsi $s).Length }
function Rep { param([string]$c, [int]$n) if ($n -le 0) { return '' }; $c * $n }
function Pad { param([string]$s, [int]$w) $l = Get-LbwVlen $s; if ($w -gt $l) { $s + (' ' * ($w - $l)) } else { $s } }

# Corta por palabras (nunca a mitad de palabra). Devuelve un arreglo de lineas.
function Wrap {
  param([string]$text, [int]$w, [string]$ind = '')
  if ($w -lt 16) { $w = 16 }
  $out = New-Object System.Collections.ArrayList
  $line = ''
  foreach ($word in ($text -split '\s+')) {
    if ($word -eq '') { continue }
    if ($line -eq '') { $line = $word }
    elseif (($line.Length + 1 + $word.Length) -le $w) { $line += ' ' + $word }
    else { [void]$out.Add($line); $line = $ind + $word }
  }
  if ($line -ne '') { [void]$out.Add($line) }
  , $out.ToArray()
}

function Ctr { param([string]$s) $l = Get-LbwVlen $s; $lp = [int][math]::Floor(($script:WIDTH - $l) / 2); if ($lp -lt 0) { $lp = 0 }; Write-LbwOut ($script:M + (' ' * $lp) + $s) }
function Rule { param([string]$col) if ($col -eq '') { $col = $script:CD }; Write-LbwOut ($script:M + $col + (Rep ([string][char]0x2500) $script:WIDTH) + $script:N) }
function Say  { param([string]$s) Write-LbwOut ($script:M + $s) }
# Mensajes con simbolo: si caben en la pantalla salen igual; si son mas largos se parten por palabras (igual que _msg en bash).
function Write-LbwMsg {
  param([string]$col, [string]$sym, [string]$s)
  if ($s.Length -le ($script:WIDTH - 2)) { Write-LbwOut ($script:M + $col + $sym + $script:N + ' ' + $s); return }
  $first = $true
  foreach ($l in (Wrap $s ($script:WIDTH - 2) '  ')) {
    if ($first) { Write-LbwOut ($script:M + $col + $sym + $script:N + ' ' + $l); $first = $false } else { Write-LbwOut ($script:M + $l) }
  }
}
function Info { param([string]$s) Write-LbwMsg $script:CB 'i' $s }
function Ok   { param([string]$s) Write-LbwMsg $script:CO ([string][char]0x2714) $s }
function Warn { param([string]$s) Write-LbwMsg $script:CW ([string][char]0x26A0) $s }
function Err  { param([string]$s) Write-LbwMsg $script:CE ([string][char]0x2716) $s }
function Hint {
  param([string]$s)
  foreach ($l in (Wrap $s ($script:WIDTH - 2) '  ')) { Write-LbwOut ($script:M + $script:CD + $l + $script:N) }
}

function Show-Box {   # color "titulo" lineas...
  param([string]$col, [string]$title, [string[]]$lines)
  $h = [string][char]0x2500; $v = [string][char]0x2502
  $tl = Get-LbwVlen $title
  Write-LbwOut ($script:M + $col + [char]0x256D + $h + ' ' + $script:BOLD + $title + $script:N + $col + ' ' + (Rep $h ($script:WIDTH - 5 - $tl)) + [char]0x256E + $script:N)
  foreach ($l in $lines) {
    $vl = Get-LbwVlen $l
    if ($vl -gt $script:INNER -and -not $l.Contains([string][char]27)) {
      foreach ($sub in (Wrap $l $script:INNER '  ')) {
        Write-LbwOut ($script:M + $col + $v + $script:N + ' ' + (Pad $sub $script:INNER) + ' ' + $col + $v + $script:N)
      }
    } else {
      Write-LbwOut ($script:M + $col + $v + $script:N + ' ' + (Pad $l $script:INNER) + ' ' + $col + $v + $script:N)
    }
  }
  Write-LbwOut ($script:M + $col + [char]0x2570 + (Rep $h ($script:WIDTH - 2)) + [char]0x256F + $script:N)
}

function Clear-LbwScreen {
  if ($script:TTY) {
    if ($script:COLOR) { $script:OUT.Write($script:ESC + '[2J' + $script:ESC + '[H') }
    else { try { [Console]::Clear() } catch {} }
  }
}

function Show-Banner {
  Clear-LbwScreen
  Write-LbwOut ''
  $g = @(51, 45, 39, 33, 69, 105)
  if ($script:WIDTH -ge 76) {
    $art = @(
      '██╗     ██████╗ ██╗    ██╗    ██╗    ██╗██╗███████╗ █████╗ ██████╗ ██████╗',
      '██║     ██╔══██╗██║    ██║    ██║    ██║██║╚══███╔╝██╔══██╗██╔══██╗██╔══██╗',
      '██║     ██████╔╝██║ █╗ ██║    ██║ █╗ ██║██║  ███╔╝ ███████║██████╔╝██║  ██║',
      '██║     ██╔══██╗██║███╗██║    ██║███╗██║██║ ███╔╝  ██╔══██║██╔══██╗██║  ██║',
      '███████╗██████╔╝╚███╔███╔╝    ╚███╔███╔╝██║███████╗██║  ██║██║  ██║██████╔╝',
      '╚══════╝╚═════╝  ╚══╝╚══╝      ╚══╝╚══╝ ╚═╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝╚═════╝'
    )
  } else {
    $art = @(
      '██╗     ██████╗ ██╗    ██╗',
      '██║     ██╔══██╗██║    ██║',
      '██║     ██████╔╝██║ █╗ ██║',
      '██║     ██╔══██╗██║███╗██║',
      '███████╗██████╔╝╚███╔███╔╝',
      '╚══════╝╚═════╝  ╚══╝╚══╝'
    )
  }
  $i = 0
  foreach ($l in $art) { Ctr ((Get-LbwColor $g[$i]) + $l + $script:N); $i++ }
  Write-LbwOut ''
  Ctr ($script:BOLD + $script:CT + 'Multi-WAN para MikroTik RouterOS v7' + $script:N + '  ' + $script:CD + [char]0x00B7 + '  v' + $script:VERSION + $script:N)
  Ctr ($script:CD + [char]0x00A9 + ' 2026 ' + $script:AUTHOR + ' ' + [char]0x00B7 + ' GPL-3.0' + $script:N)
  Ctr ($script:CD + $script:REPO_URL + $script:N)
  Write-LbwOut ''
  Rule $script:CA
  Write-LbwOut ''
}

function Show-Screen {   # n
  param([int]$n)
  $seg = [int][math]::Floor(($script:WIDTH - $script:TOTAL_STEPS + 1) / $script:TOTAL_STEPS)
  if ($seg -lt 3) { $seg = 3 }
  Clear-LbwScreen
  Write-LbwOut ''
  Ctr ($script:CA + $script:BOLD + 'LBW Wizard' + $script:N + ' ' + $script:CD + [char]0x2014 + ' Multi-WAN MikroTik RouterOS v7' + $script:N)
  Write-LbwOut ''
  $bar = ''
  for ($i = 1; $i -le $script:TOTAL_STEPS; $i++) {
    if ($i -lt $n) { $bar += $script:CO + (Rep ([string][char]0x2501) $seg) + $script:N }
    elseif ($i -eq $n) { $bar += $script:CA + (Rep ([string][char]0x2501) $seg) + $script:N }
    else { $bar += $script:CD + (Rep ([string][char]0x2500) $seg) + $script:N }
    if ($i -lt $script:TOTAL_STEPS) { $bar += ' ' }
  }
  Write-LbwOut ($script:M + $bar)
  Ctr ($script:CD + 'PASO ' + $n + ' de ' + $script:TOTAL_STEPS + $script:N + ' ' + [char]0x00B7 + ' ' + $script:BOLD + $script:CT + $script:STEP_NAMES[$n] + $script:N)
  Write-LbwOut ''
}

function Show-Screen0 {   # pantalla sin barra de pasos: "titulo"
  param([string]$title = '')
  Clear-LbwScreen
  Write-LbwOut ''
  Ctr ($script:CA + $script:BOLD + 'LBW Wizard' + $script:N + ' ' + $script:CD + [char]0x2014 + ' Multi-WAN MikroTik RouterOS v7 ' + [char]0x00B7 + ' v' + $script:VERSION + $script:N)
  Write-LbwOut ''
  if ($title -ne '') { Ctr ($script:BOLD + $script:CT + $title + $script:N); Write-LbwOut '' }
}

function Wait-Enter {
  if ($script:TTY) {
    $t = 'Presiona Enter para continuar' + [char]0x2026
    $lp = $script:MARGIN + [int][math]::Floor(($script:WIDTH - $t.Length) / 2); if ($lp -lt 0) { $lp = 0 }
    $script:OUT.Write((' ' * $lp) + $script:CD + $t + $script:N)
    while ($true) { $k = [Console]::ReadKey($true); if ($k.Key -eq 'Enter') { break } }
    $script:OUT.Write("`n")
  }
}

# ============================ Variables de los controles ==============
# Un "var" es 'S:CLAVE' (estado del asistente), 'S:CLAVE:i' (elemento i de un arreglo) o 'T:nombre' (temporal).
function Get-V {
  param([string]$spec)
  $p = $spec.Split(':')
  if ($p[0] -ceq 'S') { $st = $script:S } else { $st = $script:T }
  if ($p.Count -gt 2) { return [string]$st[$p[1]][[int]$p[2]] }
  if ($st.ContainsKey($p[1])) { return [string]$st[$p[1]] }
  ''
}
function Set-V {
  param([string]$spec, [string]$val)
  $p = $spec.Split(':')
  if ($p[0] -ceq 'S') { $st = $script:S } else { $st = $script:T }
  if ($p.Count -gt 2) { $st[$p[1]][[int]$p[2]] = $val } else { $st[$p[1]] = $val }
}

# ============================ Controles ==============================
# Todos devuelven $true normal y $false si el usuario pidio volver atras
# (Esc o flecha izquierda en terminal; "<" sin terminal). Dejan $script:BACK = $true.

function Get-LbwMenuLines {
  param($D)
  $lines = 2
  for ($i = 0; $i -lt $D.Count; $i++) {
    $lines++
    if ($D[$i] -ne '') { $lines += (Wrap $D[$i] ($script:WIDTH - 8) '  ').Count + 1 }
  }
  $lines
}
function Clear-LbwRows {   # sube $count lineas y borra hasta el final (ANSI relativo; sin VT, API de cursor)
  param([int]$count)
  if ($script:COLOR) { $script:OUT.Write($script:ESC + '[' + $count + 'A' + $script:ESC + '[J'); return }
  $top = [Console]::CursorTop - $count; if ($top -lt 0) { $top = 0 }
  $w = [Console]::BufferWidth - 1
  for ($r = 0; $r -lt $count; $r++) { [Console]::SetCursorPosition(0, $top + $r); $script:OUT.Write(' ' * $w) }
  [Console]::SetCursorPosition(0, $top)
}

function Ask-Menu {   # var "titulo" default(1-based) items("valor|etiqueta|descripcion"...)
  param([string]$var, [string]$title, [int]$def, [string[]]$items)
  $script:BACK = $false
  $V = @(); $L = @(); $D = @()
  foreach ($o in $items) {
    $p = $o.Split('|')
    $V += $p[0]; $L += $p[1]
    if ($p.Count -gt 2) { $D += ($p[2..($p.Count - 1)] -join '|') } else { $D += '' }   # read -r a b d: d lleva el resto
  }
  $n = $V.Count
  $cur = $def - 1
  if ($script:PREFILL) {
    $pv = Get-V $var
    for ($i = 0; $i -lt $n; $i++) { if ($pv -ne '' -and $V[$i] -ceq $pv) { $cur = $i; $def = $i + 1; break } }
  }
  if (-not $script:TTY) {
    Write-LbwOut ($script:M + $script:BOLD + $title + $script:N)
    for ($i = 0; $i -lt $n; $i++) { Write-LbwOut ($script:M + '  ' + ($i + 1) + ') ' + $L[$i]) }
    $r = [Console]::In.ReadLine()
    if ($null -eq $r) { Err ('Se acabaron las respuestas antes de terminar: ' + $title); Exit-Lbw 1 }
    if ($r -ceq '<') { $script:BACK = $true; return $false }
    if ($r -ceq '') { $r = [string]$def }
    $ri = 0
    if (-not (($r -cmatch '^[0-9]+$') -and ([int]::TryParse($r, [ref]$ri)) -and $ri -ge 1 -and $ri -le $n)) { $ri = $def }
    Set-V $var $V[$ri - 1]
    return $true
  }
  [Console]::CursorVisible = $false
  try {
    $lines = Get-LbwMenuLines $D
    while ($true) {
      Write-LbwOut ($script:M + $script:CA + [char]0x25C6 + $script:N + ' ' + $script:BOLD + $title + $script:N)
      Write-LbwOut ($script:M + $script:CD + [char]0x2191 + [char]0x2193 + ' moverte ' + [char]0x00B7 + ' Enter elegir' + $script:N)
      for ($i = 0; $i -lt $n; $i++) {
        # Jerarquia visual: marcador de radio, opcion en negrita y blanco (la elegida en cian con barra de fondo),
        # descripcion hundida y en gris tenue, y una linea en blanco entre opciones.
        if ($i -eq $cur) {
          $bg = $script:ESC + '[48;5;236m'; if (-not $script:COLOR) { $bg = '' }
          $cd = (Get-LbwColor 250)
          Write-LbwOut ($script:M + $bg + $script:CA + $script:BOLD + ' ' + [char]0x25CF + ' ' + $L[$i] + (' ' * 2) + $script:N)
        } else {
          $cd = (Get-LbwColor 243)
          Write-LbwOut ($script:M + ' ' + $script:CD + [char]0x25CB + $script:N + ' ' + $script:BOLD + $script:CT + $L[$i] + $script:N)
        }
        if ($D[$i] -ne '') {
          foreach ($sub in (Wrap $D[$i] ($script:WIDTH - 8) '  ')) { Write-LbwOut ($script:M + '     ' + $cd + $sub + $script:N) }
          Write-LbwOut ''
        }
      }
      $k = [Console]::ReadKey($true)
      $goback = $false; $pick = $false
      switch ($k.Key) {
        'UpArrow' { $cur = ($cur - 1 + $n) % $n }
        'DownArrow' { $cur = ($cur + 1) % $n }
        'LeftArrow' { $goback = $true }
        'Escape' { $goback = $true }
        'Enter' { $pick = $true }
        default {
          $ch = [string]$k.KeyChar
          if ($ch -ceq 'k' -or $ch -ceq 'K' -or $ch -ceq 'w') { $cur = ($cur - 1 + $n) % $n }
          elseif ($ch -ceq 'j' -or $ch -ceq 'J' -or $ch -ceq 's') { $cur = ($cur + 1) % $n }
        }
      }
      Clear-LbwRows $lines
      if ($goback) { $script:BACK = $true; return $false }
      if ($pick) { break }
    }
  } finally { [Console]::CursorVisible = $true }
  Write-LbwOut ($script:M + $script:CO + [char]0x2714 + $script:N + ' ' + $script:CD + $title + $script:N + ' ' + [char]0x203A + ' ' + $script:BOLD + $L[$cur] + $script:N)
  Set-V $var $V[$cur]
  return $true
}

# validadores (devuelven $true/$false)
function Test-IsIp { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}$' }
function Test-IsCidr { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' }
function Test-IsPort { param([string]$v) ($v -cmatch '^[0-9]+$') -and ($v.Length -le 9) -and ([int]$v -ge 1) -and ([int]$v -le 65535) }
function Test-IsNum { param([string]$v) ($v -cmatch '^[0-9]+$') -and ($v.Length -le 15) -and ([long]$v -gt 0) }
function Test-IsVlan { param([string]$v) ($v -cmatch '^[0-9]+$') -and ($v.Length -le 9) -and ([int]$v -ge 1) -and ([int]$v -le 4094) }
function Test-IsAny { param([string]$v) $v -ne '' }
function Test-IsOpt { param([string]$v) $true }
function Test-IsRange { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}-([0-9]{1,3}\.){3}[0-9]{1,3}$' }
function Test-IsName { param([string]$v) ($v -ne '') -and -not ($v -cmatch '[\]\["\\$`;{}]') }   # BADCH del bash

function Ask-Input {   # var "pregunta" default validador "error" ["pista"]
  param([string]$var, [string]$q, [string]$def, [string]$val = 'Test-IsAny', [string]$emsg = 'Valor no válido.', [string]$tip = '')
  $script:BACK = $false
  if ($tip -ne '') { Hint $tip }
  while ($true) {
    if ($script:TTY) {
      $defs = ''; if ($def -ne '') { $defs = ' [' + $def + ']' }
      $script:OUT.Write($script:M + $script:CA + [char]0x25C6 + $script:N + ' ' + $script:BOLD + $q + $script:N + $script:CD + $defs + $script:N + ' ' + [char]0x203A + ' ')
      $r = [Console]::In.ReadLine()
      if ($null -eq $r) { $r = '' }
      if ($r -ceq '<') { Remove-LbwLastLine; $script:BACK = $true; return $false }
    } else {
      $r = [Console]::In.ReadLine()
      if ($null -eq $r) {
        $r = $def
        if (-not (& $val $r)) { Err ('Falta la respuesta para: ' + $q); Exit-Lbw 1 }
      }
      if ($r -ceq '<') { $script:BACK = $true; return $false }
    }
    if ($r -ceq '') { $r = $def }
    if (& $val $r) {
      if ($script:TTY) { Remove-LbwLastLine; Write-LbwOut ($script:M + $script:CO + [char]0x2714 + $script:N + ' ' + $script:CD + $q + $script:N + ' ' + [char]0x203A + ' ' + $script:BOLD + $r + $script:N) }
      Set-V $var $r
      return $true
    }
    Err $emsg
  }
}
function Remove-LbwLastLine {
  if ($script:COLOR) { $script:OUT.Write($script:ESC + '[1A' + $script:ESC + '[2K'); return }
  try {
    $t = [Console]::CursorTop - 1; if ($t -lt 0) { $t = 0 }
    [Console]::SetCursorPosition(0, $t)
    $script:OUT.Write(' ' * ([Console]::BufferWidth - 1))
    [Console]::SetCursorPosition(0, $t)
  } catch {}
}
function Read-LbwSecretKeys {   # lee sin eco (consola)
  $sb = New-Object System.Text.StringBuilder
  while ($true) {
    $k = [Console]::ReadKey($true)
    if ($k.Key -eq 'Enter') { break }
    if ($k.Key -eq 'Backspace') { if ($sb.Length -gt 0) { [void]$sb.Remove($sb.Length - 1, 1) } }
    elseif ($k.KeyChar -ne [char]0) { [void]$sb.Append($k.KeyChar) }
  }
  $sb.ToString()
}
function Ask-Secret {   # var "pregunta"   (NUNCA se escribe a disco)
  param([string]$var, [string]$q)
  $script:BACK = $false
  if ($script:TTY) {
    $script:OUT.Write($script:M + $script:CA + [char]0x25C6 + $script:N + ' ' + $script:BOLD + $q + $script:N + ' ' + [char]0x203A + ' ')
    $r = Read-LbwSecretKeys
    $script:OUT.Write("`n")
    if ($r -ceq '<') { Remove-LbwLastLine; Remove-LbwLastLine; $script:BACK = $true; return $false }
    Remove-LbwLastLine; Remove-LbwLastLine
    $shown = '(vacía)'; if ($r -ne '') { $shown = ([string][char]0x2022) * 8 }
    Write-LbwOut ($script:M + $script:CO + [char]0x2714 + $script:N + ' ' + $script:CD + $q + $script:N + ' ' + [char]0x203A + ' ' + $script:BOLD + $shown + $script:N)
  } else {
    $r = [Console]::In.ReadLine(); if ($null -eq $r) { $r = '' }
    if ($r -ceq '<') { $script:BACK = $true; return $false }
  }
  Set-V $var $r
  return $true
}

function Ask-Confirm {   # var "pregunta" default(s/n)
  param([string]$var, [string]$q, [string]$def)
  if ($def -ceq 's') { Ask-Menu $var $q 1 @('s|Sí|', 'n|No|') } else { Ask-Menu $var $q 2 @('s|Sí|', 'n|No|') }
}

# run: mensaje + scriptblock; devuelve lo que devuelva el bloque. Sin terminal no muestra nada.
function Invoke-Run {
  param([string]$msg, [scriptblock]$blk)
  if (-not $script:TTY) { return (& $blk) }
  $script:ERR.Write("`r" + $script:M + $script:CA + [char]0x280B + $script:N + ' ' + $msg)
  $r = & $blk
  $script:ERR.Write("`r" + $script:ESC + '[2K')
  $r
}

# ============================ Redes (IPv4) ===========================
function ConvertTo-LbwInt { param([string]$ip) $p = $ip.Split('.'); [long]([long]$p[0] * 16777216 + [long]$p[1] * 65536 + [long]$p[2] * 256 + [long]$p[3]) }
function ConvertTo-LbwIp { param([long]$n) "$(($n -shr 24) -band 255).$(($n -shr 16) -band 255).$(($n -shr 8) -band 255).$($n -band 255)" }
function Get-LbwMaskInt { param([int]$len) if ($len -eq 0) { [long]0 } else { ([long]4294967295 -shl (32 - $len)) -band [long]4294967295 } }
function Get-CidrNet {   # 192.168.88.1/24 -> 192.168.88.0/24
  param([string]$c)
  $ip = $c; $len = '32'
  $p = $c.IndexOf('/')
  if ($p -ge 0) { $ip = $c.Substring(0, $p); $len = $c.Substring($p + 1) }
  $m = Get-LbwMaskInt ([int]$len)
  (ConvertTo-LbwIp ((ConvertTo-LbwInt $ip) -band $m)) + '/' + $len
}
function Test-IpInNets {   # ip "10.0.0.0/8,192.168.88.0/24"
  param([string]$ip, [string]$nets)
  $i = ConvertTo-LbwInt $ip
  foreach ($n in (Split-List $nets)) {
    if (-not $n.Contains('/')) { $n = $n + '/32' }
    $len = [int]$n.Substring($n.LastIndexOf('/') + 1)
    $m = Get-LbwMaskInt $len
    $base = ConvertTo-LbwInt ($n.Substring(0, $n.IndexOf('/')))
    if (($i -band $m) -eq ($base -band $m)) { return $true }
  }
  $false
}
function Get-HostN { param([string]$net, [int]$n) ConvertTo-LbwIp ((ConvertTo-LbwInt ($net.Split('/')[0])) + $n) }
function Get-CidrPool {   # rango DHCP por defecto
  param([string]$c)
  $ip = $c.Split('/')[0]; $len = [int]$c.Substring($c.LastIndexOf('/') + 1)
  $n = ConvertTo-LbwInt ((Get-CidrNet $c).Split('/')[0])
  $size = [long]1 -shl (32 - $len)
  $b = $n + $size - 1; $gw = ConvertTo-LbwInt $ip
  if ($size -gt 32) { $first = $n + 10 } else { $first = $n + 2 }
  $last = $b - 1
  if ($gw -ge $first -and $gw -le $last) { if (($gw - $first) -gt ($last - $gw)) { $last = $gw - 1 } else { $first = $gw + 1 } }
  (ConvertTo-LbwIp $first) + '-' + (ConvertTo-LbwIp $last)
}

# Zona horaria de esta PC (formato IANA) para proponerla al router
$script:WinTz = @{
  'Eastern Standard Time' = 'America/New_York'; 'Central Standard Time' = 'America/Chicago'; 'Mountain Standard Time' = 'America/Denver'
  'Pacific Standard Time' = 'America/Los_Angeles'; 'Atlantic Standard Time' = 'America/Halifax'; 'Alaskan Standard Time' = 'America/Anchorage'
  'Hawaiian Standard Time' = 'Pacific/Honolulu'; 'US Mountain Standard Time' = 'America/Phoenix'; 'Central America Standard Time' = 'America/Guatemala'
  'Central Standard Time (Mexico)' = 'America/Mexico_City'; 'Mexico Standard Time' = 'America/Mexico_City'; 'SA Pacific Standard Time' = 'America/Bogota'
  'SA Eastern Standard Time' = 'America/Cayenne'; 'E. South America Standard Time' = 'America/Sao_Paulo'; 'Argentina Standard Time' = 'America/Argentina/Buenos_Aires'
  'Pacific SA Standard Time' = 'America/Santiago'; 'Venezuela Standard Time' = 'America/Caracas'; 'Cuba Standard Time' = 'America/Havana'
  'Haiti Standard Time' = 'America/Port-au-Prince'; 'Paraguay Standard Time' = 'America/Asuncion'; 'Montevideo Standard Time' = 'America/Montevideo'
  'GMT Standard Time' = 'Europe/London'; 'Greenwich Standard Time' = 'Atlantic/Reykjavik'; 'W. Europe Standard Time' = 'Europe/Berlin'
  'Romance Standard Time' = 'Europe/Paris'; 'Central Europe Standard Time' = 'Europe/Budapest'; 'Central European Standard Time' = 'Europe/Warsaw'
  'E. Europe Standard Time' = 'Europe/Chisinau'; 'GTB Standard Time' = 'Europe/Bucharest'; 'FLE Standard Time' = 'Europe/Kiev'; 'Russian Standard Time' = 'Europe/Moscow'
  'Turkey Standard Time' = 'Europe/Istanbul'; 'Israel Standard Time' = 'Asia/Jerusalem'; 'Arab Standard Time' = 'Asia/Riyadh'; 'Arabian Standard Time' = 'Asia/Dubai'
  'India Standard Time' = 'Asia/Kolkata'; 'China Standard Time' = 'Asia/Shanghai'; 'Tokyo Standard Time' = 'Asia/Tokyo'; 'Korea Standard Time' = 'Asia/Seoul'
  'Singapore Standard Time' = 'Asia/Singapore'; 'SE Asia Standard Time' = 'Asia/Bangkok'; 'AUS Eastern Standard Time' = 'Australia/Sydney'
  'New Zealand Standard Time' = 'Pacific/Auckland'; 'South Africa Standard Time' = 'Africa/Johannesburg'; 'Egypt Standard Time' = 'Africa/Cairo'
  'W. Central Africa Standard Time' = 'Africa/Lagos'; 'E. Africa Standard Time' = 'Africa/Nairobi'; 'UTC' = 'UTC'
}
function Get-LocalTz {
  $z = ''
  try {
    if ($env:LBW_TZ) { return $env:LBW_TZ }
    $id = [System.TimeZoneInfo]::Local.Id
    if ([Environment]::OSVersion.Platform -eq 'Win32NT') {
      if ($id -ceq 'SA Western Standard Time') {
        # ambigua: depende del pais (Santo Domingo, Puerto Rico, La Paz...)
        $reg = ''; try { $reg = [System.Globalization.RegionInfo]::CurrentRegion.TwoLetterISORegionName } catch {}
        $map = @{ 'DO' = 'America/Santo_Domingo'; 'PR' = 'America/Puerto_Rico'; 'BO' = 'America/La_Paz'; 'VE' = 'America/Caracas'; 'TT' = 'America/Port_of_Spain'; 'GY' = 'America/Guyana' }
        if ($map.ContainsKey($reg)) { $z = $map[$reg] } else { $z = 'America/Santo_Domingo' }
      } elseif ($script:WinTz.ContainsKey($id)) { $z = $script:WinTz[$id] }
    } else { $z = $id }
  } catch {}
  if ($z -eq '') { $z = 'America/Santo_Domingo' }
  $z
}
