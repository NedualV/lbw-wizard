# =====================================================================
#  LbwSsh.ps1 - estado, perfiles, requisitos, SSH y auditoria del router
#  Port de lbw-wizard.sh v3.2. Dot-source desde lbw-wizard.ps1. UTF-8 con BOM.
# =====================================================================

$script:PROBE_POOL_N = 6
$script:PROF_SCALARS = 'MODE NWAN CLASSIFIER ROLE LANMODE LANCREATE LANIFS LANNETS LANPORTS LANGW LANPOOL LINKMODE LINKNET BALIP DOWNGW CLIENTNETS UPIF LINKDHCP DNS DNSREMOTE MSSCLAMP PROTECTWAN HARDEN MGMTNETS PIN DISKLOG NTPSET TZNAME TGENABLE TGCHAT ROLLBACK_MIN'.Split(' ')
$script:PROF_WANS = 'WNAME WIFBASE WTYPE WVLAN WADDR WGW WUSER WSPEED WPIN'.Split(' ')
$script:WAN_ARRAYS = @('WNAME', 'WIF', 'WIFBASE', 'WFINAL', 'WTYPE', 'WADDR', 'WGW', 'WUSER', 'WPASS', 'WVLAN', 'WSPEED', 'WROLE', 'WP1', 'WP2', 'WPIN')
$script:PROBE_POOL = @('9.9.9.9|208.67.222.222', '149.112.112.112|208.67.220.220', '64.6.64.6|4.2.2.2', '64.6.65.6|4.2.2.1', '76.76.2.0|94.140.14.14', '76.76.10.0|94.140.15.15')

# conexion y datos del router
$script:RHOST = ''; $script:RUSER = 'admin'; $script:RPORT = '22'; $script:DETECTED = $false
$script:IDENT = ''; $script:BOARD = ''; $script:ROS_VER = ''; $script:FWCOUNT = 0; $script:ARCH = ''; $script:CPUN = 0
$script:LICLEVEL = ''; $script:IS_CHR = $false; $script:MYIP = ''
$script:IFLIST = @(); $script:IFTYPE = @(); $script:IFRUN = @(); $script:IFADDR = @()
$script:LINKHASADDR = 0; $script:LINKHASDHCP = 0
$script:PROF = @{}; $script:PROF_OK = $false; $script:PROF_SRC = ''; $script:PROF_BAD = 0; $script:PROF_REJECT = $false
$script:SCP_O = @('-O')
$script:ProcDir = ''
$script:NoSsh = $false
$script:SshBatch = $true       # BatchMode=yes (llave). Si falla la autenticacion se pasa a interactivo.
$script:AU = @{ FT = 0; DEFROUTE = 0; MANGLE = 0; TABLES = ''; NAT = 0; HOTSPOT = 0; PPPSRV = 0; QUEUE = 0; ROLLBACK = 0; LBW = 0
                DHCPSRV = 0; FWIN = 0; FWFWD = 0; DHCPDR = 0; DHCPNETS = ' '; LBWSCRIPT = 0; PROFILE = '' }

# ============================ Estado (reset_state) ====================
function New-WanArray { $a = New-Object 'object[]' 7; for ($i = 0; $i -lt 7; $i++) { $a[$i] = '' }; , $a }
function Reset-State {
  $S = @{
    MODE = 'lb'; NWAN = '2'; CLASSIFIER = 'both-addresses'; LANIFS = ''; LANNETS = ''
    DNS = '1.1.1.1,8.8.8.8'; DNSREMOTE = 's'; MSSCLAMP = 's'; PROTECTWAN = 's'
    ROLE = 'router'; DOWNGW = ''; BALIP = ''; CLIENTNETS = ''; LINKMODE = 'auto'; LINKNET = ''; UPIF = 'ether1'; LINKDHCP = 'si'
    TGENABLE = 'n'; TGTOKEN = ''; TGCHAT = ''; ROLLBACK_MIN = '10'; STARTMODE = 'keep'
    LANMODE = 'existing'; LANCREATE = 'n'; LANPORTS = ''; LANGW = ''; LANPOOL = ''
    HARDEN = 's'; MGMTNETS = ''; PIN = 'n'; DISKLOG = 's'; NTPSET = 's'; TZNAME = ''
  }
  foreach ($k in $script:WAN_ARRAYS) { $S[$k] = New-WanArray }
  $script:S = $S
  $script:PREFILL = $false
}

function Get-LocalProfName {
  $id = $script:IDENT; if ($id -eq '') { $id = 'manual' }
  $id = [regex]::Replace($id, '[^A-Za-z0-9_-]', '_')
  'lbw-perfil-' + $id + '.conf'
}

# save_profile: escribe el perfil en la carpeta actual (sin contrasenas ni tokens). LF, UTF-8 sin BOM.
function Save-Profile {
  param([string]$name)
  $saved = Get-LbwNowStamp
  $text = Get-LbwProfileText -S $script:S -Ident $script:IDENT -Saved $saved
  Save-LbwRsc -Path $name -Text $text
}

# load_profile: llena $script:PROF y $script:PROF_BAD; $true si es un perfil completo y valido
function Load-Profile {
  param([string]$path)
  $script:PROF = @{}; $script:PROF_BAD = 0
  $bad = 0
  $p = Read-LbwProfile -Path $path -BadCount ([ref]$bad)
  $script:PROF_BAD = $bad
  if ($null -eq $p) { return $false }
  $script:PROF = $p
  $true
}

# apply_profile: estado desde el perfil cargado (reset + valores + derive_wans)
function Apply-Profile {
  Reset-State
  $st = ConvertTo-LbwState -Profile $script:PROF
  $n = [int]$st.NWAN
  foreach ($k in $script:PROF_SCALARS) { if ($script:PROF.ContainsKey($k)) { $script:S[$k] = [string]$script:PROF[$k] } }
  foreach ($k in $script:WAN_ARRAYS) { for ($i = 1; $i -le $n; $i++) { $script:S[$k][$i] = [string]$st[$k][$i] } }
  for ($i = 1; $i -le $n; $i++) { $script:S.WPASS[$i] = '' }
  if (-not $script:DETECTED) { $script:IDENT = ''; if ($script:PROF.ContainsKey('IDENT')) { $script:IDENT = [string]$script:PROF['IDENT'] } }
  $script:PREFILL = $true
}

# Estado -> perfil plano (lo que consume el modulo LbwGen)
function ConvertTo-FlatProfile {
  $S = $script:S
  $p = @{}
  foreach ($k in $script:PROF_SCALARS) { $p[$k] = [string]$S[$k] }
  for ($i = 1; $i -le [int]$S.NWAN; $i++) {
    foreach ($k in $script:PROF_WANS) { $p[$k + '_' + $i] = [string]$S[$k][$i] }
  }
  $p
}
function Get-WanPasswords { $h = @{}; for ($i = 1; $i -le [int]$script:S.NWAN; $i++) { if ([string]$script:S.WPASS[$i] -ne '') { $h[$i] = [string]$script:S.WPASS[$i] } }; $h }

function Get-LbwNowStamp {
  if ($env:LBW_FIXED_DATE) { return $env:LBW_FIXED_DATE }   # gancho de pruebas
  (Get-Date).ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
}
function Get-LbwOutName {
  $d = $env:LBW_FIXED_DATE_NAME
  if ($d) { return 'lbw-' + $d + '.rsc' }
  'lbw-' + (Get-Date).ToString('MMdd-HHmm', [System.Globalization.CultureInfo]::InvariantCulture) + '.rsc'
}

function Test-LbwInstalled { ([int]$script:AU.LBW -gt 0) -or ([int]$script:AU.LBWSCRIPT -gt 0) }

# profile_missing: puertos del perfil que no existen en el router conectado
function Get-ProfileMissing {
  if (-not $script:DETECTED) { return '' }
  $out = @()
  $n = [int]$script:PROF['NWAN']
  for ($i = 1; $i -le $n; $i++) {
    $b = [string]$script:PROF["WIFBASE_$i"]
    if ((Get-IfIdx $b) -lt 0 -and (Get-IfIdx ($b + '_ISP' + $i)) -lt 0) { $out += $b }
  }
  $lc = 'n'; if ($script:PROF.ContainsKey('LANCREATE')) { $lc = [string]$script:PROF['LANCREATE'] }
  if ($lc -cne 's') {
    $li = ''; if ($script:PROF.ContainsKey('LANIFS')) { $li = [string]$script:PROF['LANIFS'] }
    foreach ($x in (Split-List $li)) { if ($x -ne '' -and (Get-IfIdx $x) -lt 0) { $out += $x } }
  }
  ($out -join ' ')
}

# ============================ Requisitos ==============================
function Get-LbwExe {
  param([string]$name)
  $c = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { return $c.Source }
  $null
}
function Test-WinPlatform { [Environment]::OSVersion.Platform -eq 'Win32NT' }

function Invoke-Proc {   # ejecuta un programa SIN shell; devuelve @{ Out; Err; Rc }
  param([string]$exe, [string[]]$arglist, [bool]$inheritTty = $false)
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $exe
  $psi.Arguments = (($arglist | ForEach-Object { Join-LbwArg $_ }) -join ' ')
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = (-not $inheritTty)
  # Modo contrasena (inheritTty) en una consola real: ssh debe HEREDAR la consola y el teclado para poder
  # pedir la clave. Con CreateNoWindow=true Windows le crea una consola nueva e INVISIBLE y se queda colgado.
  $heredar = ($inheritTty -and $script:TTY)
  $psi.RedirectStandardInput = (-not $heredar)   # sin heredar: equivale a ssh -n (no se come las respuestas del asistente)
  $psi.CreateNoWindow = (-not $heredar)
  $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
  if (-not $inheritTty) { $psi.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false) }
  $psi.WorkingDirectory = (Get-Location).ProviderPath
  if ($script:ProcDir) { $psi.WorkingDirectory = $script:ProcDir }
  $p = New-Object System.Diagnostics.Process
  $p.StartInfo = $psi
  try { [void]$p.Start() } catch { return @{ Out = ''; Err = $_.Exception.Message; Rc = 127 } }
  if (-not $heredar) { try { $p.StandardInput.Close() } catch {} }
  $errTask = $null
  if (-not $inheritTty) { $errTask = $p.StandardError.ReadToEndAsync() }
  $out = $p.StandardOutput.ReadToEnd()
  $p.WaitForExit()
  $err = ''
  if ($errTask) { $err = $errTask.Result }
  $rc = $p.ExitCode
  $p.Dispose()
  @{ Out = $out; Err = $err; Rc = $rc }
}
function Join-LbwArg {   # comillas de linea de comandos (reglas de CommandLineToArgvW)
  param([string]$a)
  if ($a -ne '' -and $a -notmatch '[\s"]') { return $a }
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('"')
  $bs = 0
  foreach ($ch in $a.ToCharArray()) {
    if ($ch -eq '\') { $bs++; continue }
    if ($ch -eq '"') { [void]$sb.Append([char]92, $bs * 2 + 1); [void]$sb.Append('"'); $bs = 0; continue }
    if ($bs -gt 0) { [void]$sb.Append([char]92, $bs); $bs = 0 }
    [void]$sb.Append($ch)
  }
  if ($bs -gt 0) { [void]$sb.Append([char]92, $bs * 2) }
  [void]$sb.Append('"')
  $sb.ToString()
}

function Test-ScpProbe {   # scp -O solo existe desde OpenSSH 9: si no lo entiende, se quita
  $script:SCP_O = @('-O')
  $scp = Get-LbwExe 'scp'
  if (-not $scp) { return }
  $r = Invoke-Proc $scp @('-O')
  $o = $r.Out + $r.Err
  if ($o -match 'illegal option|unknown option|invalid option') { $script:SCP_O = @() }
}

function Show-OpenSshHelp {
  $lines = @(
    'En Windows 10/11 el cliente OpenSSH ya viene incluido; solo hay que activarlo:',
    '  Configuración > Aplicaciones > Características opcionales > Agregar una característica > "Cliente OpenSSH".',
    'O, desde un PowerShell como administrador:',
    '  Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0',
    'Después cierra y abre esta ventana. Para comprobarlo: ssh -V'
  )
  Show-Box $script:CW 'Cómo activar OpenSSH en Windows' $lines
}

function Test-Reqs {
  while ($true) {
    $miss = @()
    foreach ($c in 'ssh', 'scp') { if (-not (Get-LbwExe $c)) { $miss += $c } }
    Test-ScpProbe
    if ($miss.Count -eq 0) {
      $v = $PSVersionTable.PSVersion.ToString()
      $sx = ''; if ($script:SCP_O.Count -eq 0) { $sx = ' (sin -O)' }
      Ok ('Requisitos OK: PowerShell ' + $v + ', ssh, scp' + $sx + '.')
      return
    }
    $lines = @()
    foreach ($c in $miss) {
      $d = 'conectarse al router'; if ($c -eq 'scp') { $d = 'subir y bajar archivos del router' }
      $lines += ([string][char]0x2716 + ' ' + (Pad $c 9) + ' necesario    ' + [char]0x00B7 + ' ' + $d)
    }
    Show-Box $script:CE 'Faltan programas en esta PC' $lines
    if (Test-WinPlatform) { Show-OpenSshHelp }
    else { Hint ('Instala el cliente OpenSSH de tu sistema (paquete openssh-client / openssh-clients) y vuelve a correr el asistente.') }
    if (-not $script:TTY) {
      Err 'Sin terminal interactiva no puedo esperar. Activa OpenSSH como se explica arriba y vuelve a correr el asistente.'
      Exit-Lbw 1
    }
    $opts = @('retry|Ya lo activé: volver a comprobar|', 'skip|Seguir sin SSH (solo modo manual)|Puedes preparar el .rsc y subirlo tú por Winbox.', 'quit|Salir|')
    [void](Ask-Menu 'T:choice' '¿Qué hacemos?' 1 $opts)
    switch ($script:T.choice) {
      'skip' { $script:NoSsh = $true; return }
      'quit' { Exit-Lbw 0 }
    }
  }
}

# ============================ SSH ====================================
function Get-SshBaseArgs {
  param([string]$portFlag)
  $kh = '/dev/null'; if (Test-WinPlatform) { $kh = 'NUL' }
  $a = @('-o', 'StrictHostKeyChecking=no', '-o', ('UserKnownHostsFile=' + $kh), '-o', 'ConnectTimeout=8', '-o', 'LogLevel=ERROR')
  if ($script:SshBatch) { $a += @('-o', 'BatchMode=yes') }
  if ($env:LBW_SSH_IDENTITY) { $a += @('-i', $env:LBW_SSH_IDENTITY) }
  $a + @($portFlag, $script:RPORT)
}
# rssh: devuelve @{ Out; Err; Rc }  (Out sin \r)
function Invoke-Rssh {
  param([string]$cmd)
  $ssh = Get-LbwExe 'ssh'
  if (-not $ssh) { return @{ Out = ''; Err = 'ssh no encontrado'; Rc = 127 } }
  $args1 = (Get-SshBaseArgs '-p') + @(($script:RUSER + '@' + $script:RHOST), $cmd)
  $r = Invoke-Proc $ssh $args1 (-not $script:SshBatch)
  $r.Out = $r.Out.Replace("`r", '')
  $r
}
function Get-RemoteArg { param([string]$f) ($script:RUSER + '@' + $script:RHOST + ':' + $f) }
function Invoke-Scp {
  param([string[]]$tail)
  $scp = Get-LbwExe 'scp'
  if (-not $scp) { return @{ Out = ''; Err = 'scp no encontrado'; Rc = 127 } }
  $a = (Get-SshBaseArgs '-P') + $script:SCP_O + $tail
  Invoke-Proc $scp $a (-not $script:SshBatch)
}
# rscp: sube archivos (nombres relativos a la carpeta actual) a la raiz del router
function Send-Rscp { param([string[]]$files) $r = Invoke-Scp ($files + @(Get-RemoteArg '/')); $r.Rc -eq 0 }
# rget: baja archivos del router a esta carpeta
function Get-Rget { param([string[]]$files) foreach ($f in $files) { $r = Invoke-Scp @((Get-RemoteArg $f), '.'); if ($r.Rc -ne 0) { return $false } }; $true }
function Get-RgetTo { param([string]$remote, [string]$dest) $r = Invoke-Scp @((Get-RemoteArg $remote), $dest); $r.Rc -eq 0 }

# ============================ Router ==================================
function Update-Router {   # detect_router
  $r = Invoke-Rssh $script:CMD_DETECT
  $raw = $r.Out
  if ([string]::IsNullOrEmpty($raw)) { return $false }
  $script:IFLIST = @(); $script:IFTYPE = @(); $script:IFRUN = @(); $script:IFADDR = @()
  foreach ($l in $raw.Split("`n")) {
    $f = $l.Split([char[]]'|', 5)
    $f1 = $f[0]; $f2 = ''; $f3 = ''; $f4 = ''; $f5 = ''
    if ($f.Count -gt 1) { $f2 = $f[1] }; if ($f.Count -gt 2) { $f3 = $f[2] }; if ($f.Count -gt 3) { $f4 = $f[3] }; if ($f.Count -gt 4) { $f5 = $f[4] }
    switch -CaseSensitive ($f1) {
      'BOARD' { $script:BOARD = $f2 }
      'IDENT' { $script:IDENT = $f2 }
      'VER' { $script:ROS_VER = $f2 }
      'FW' { $script:FWCOUNT = $f2 }
      'ARCH' { $script:ARCH = $f2 }
      'CPUN' { $script:CPUN = $f2 }
      'LIC' { $script:LICLEVEL = $f2 }
      'ME' { $script:MYIP = $f2 }
      'IF' { $script:IFLIST += $f2; $script:IFTYPE += $f3; $script:IFRUN += $f4; $script:IFADDR += $f5 }
    }
  }
  if ($script:BOARD -eq '') { return $false }
  # CHR = RouterOS virtual (Proxmox, VMware, nube). No trae config de fabrica.
  $script:IS_CHR = ($script:BOARD -like 'CHR*') -or ($script:BOARD -like '*CHR*')
  $true
}
function Get-IfIdx { param([string]$n) for ($i = 0; $i -lt $script:IFLIST.Count; $i++) { if ($script:IFLIST[$i] -ceq $n) { return $i } }; -1 }
function Get-MgmtIf {
  for ($i = 0; $i -lt $script:IFLIST.Count; $i++) { if (($script:IFADDR[$i] -split '/')[0] -ceq $script:RHOST) { return $script:IFLIST[$i] } }
  ''
}
function Get-IfDesc {
  param([string]$n)
  $i = Get-IfIdx $n; if ($i -lt 0) { return '' }
  $d = $script:IFTYPE[$i]
  if ($script:IFRUN[$i] -ceq 'true') { $d += ' ' + [char]0x00B7 + ' con enlace' } else { $d += ' ' + [char]0x00B7 + ' sin enlace' }
  if ($script:IFADDR[$i] -ne '') { $d += ' ' + [char]0x00B7 + ' ' + $script:IFADDR[$i] }
  $d
}
function Test-WanCandidate {
  param([string]$n)
  $i = Get-IfIdx $n; if ($i -lt 0) { return $false }
  @('ether', 'lte', 'wlan', 'vlan', 'pppoe-out') -ccontains $script:IFTYPE[$i]
}
function Test-ProbeLink {   # mira si el puerto del enlace ya tiene IP y servidor DHCP
  param([string]$ifn)
  $cmd = ':put ("A|" . [:len [/ip address find where interface="' + $ifn + '"]]); :put ("D|" . [:len [/ip dhcp-server find where interface="' + $ifn + '"]])'
  $r = Invoke-Rssh $cmd
  if ([string]::IsNullOrEmpty($r.Out)) { return $false }
  foreach ($l in $r.Out.Split("`n")) {
    if ($l.StartsWith('A|')) { $script:LINKHASADDR = $l.Split('|')[1] }
    if ($l.StartsWith('D|')) { $script:LINKHASDHCP = $l.Split('|')[1] }
  }
  $true
}

function Update-Audit {   # audit_router
  $r = Invoke-Rssh $script:CMD_AUDIT
  $raw = $r.Out
  if ([string]::IsNullOrEmpty($raw)) { return $false }
  $AU = $script:AU
  $AU.DHCPNETS = ' '; $AU.LBWSCRIPT = 0; $AU.PROFILE = ''
  foreach ($l in $raw.Split("`n")) {
    $p = $l.Split('|', 2); $a = $p[0]; $b = ''
    if ($p.Count -gt 1) { $b = $p[1] }
    $nb = $b; if ($nb -eq '') { $nb = '0' }
    switch -CaseSensitive ($a) {
      'DN' { $AU.DHCPNETS += $b + ' ' }
      'LS' { $AU.LBWSCRIPT = $nb }
      'PN' { $AU.PROFILE = $b }
      'FT' { $AU.FT = $nb }
      'DR' { $AU.DEFROUTE = $nb }
      'MR' { $AU.MANGLE = $nb }
      'TB' { $AU.TABLES = $nb }
      'NT' { $AU.NAT = $nb }
      'HS' { $AU.HOTSPOT = $nb }
      'PS' { $AU.PPPSRV = $nb }
      'QS' { $AU.QUEUE = $nb }
      'RB' { $AU.ROLLBACK = $nb }
      'LB' { $AU.LBW = $nb }
      'DS' { $AU.DHCPSRV = $nb }
      'FI' { $AU.FWIN = $nb }
      'FF' { $AU.FWFWD = $nb }
      'DD' { $AU.DHCPDR = $nb }
    }
  }
  $true
}

function Get-UsedNets {   # redes de todas las IP del router + redes de DHCP ya definidas
  $out = ' '
  foreach ($a in $script:IFADDR) { if ($a -ne '') { $out += (Get-CidrNet $a) + ' ' } }
  $out + $script:AU.DHCPNETS.TrimStart(' ')
}
function Get-FreeLinkNet {   # primera /30 que no choque con nada del router
  $u = Get-UsedNets
  foreach ($c in '10.255.255.0/30', '10.255.254.0/30', '172.31.255.252/30', '192.168.255.252/30') {
    if (-not $u.Contains(' ' + $c + ' ')) { return $c }
  }
  '10.255.253.0/30'
}

function Get-FetchProfile {   # perfil del router (o, si no hay, el de esta carpeta para ese router)
  $script:PROF_OK = $false; $script:PROF_SRC = ''; $script:PROF_REJECT = $false
  if ($script:DETECTED -and $script:AU.PROFILE -ne '') {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('lbw-perfil-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [void](New-Item -ItemType Directory -Force -Path $tmp)
    $dest = Join-Path $tmp 'lbw-perfil.conf'
    $got = $false
    $pushed = Get-Location
    try { Set-Location -LiteralPath $tmp; $got = Get-RgetTo $script:AU.PROFILE 'lbw-perfil.conf' } finally { Set-Location -LiteralPath $pushed.ProviderPath }
    if ($got -and (Load-Profile $dest)) { $script:PROF_OK = $true; $script:PROF_SRC = 'el router' } else { $script:PROF_REJECT = $true }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
  $ln = Get-LocalProfName
  if ((-not $script:PROF_OK) -and $script:DETECTED -and (Test-Path -LiteralPath $ln -PathType Leaf) -and (Load-Profile $ln)) {
    $script:PROF_OK = $true; $script:PROF_SRC = 'esta carpeta (' + $ln + ')'
  }
}


# ===================== Llave SSH temporal (menos contrasenas) =====================
# OpenSSH de Windows no reutiliza la conexion, asi que con contrasena la pide en cada llamada.
# Con tu permiso, el asistente crea una llave EFIMERA, la instala en tu usuario del router y la
# BORRA al salir (del router y de este equipo). Nunca guarda la contrasena.
$script:TMPKEY = ''; $script:TMPKEYID = ''
function Install-LbwTempKey {
  $kg = Get-LbwExe 'ssh-keygen'
  if (-not $kg) { return $false }
  $id = 'lbw-temp-' + (Get-Date -Format 'MMddHHmmss')
  $dir = [System.IO.Path]::GetTempPath()
  $key = Join-Path $dir $id
  $old = $script:ProcDir; $script:ProcDir = $dir
  try {
    $r = Invoke-Proc $kg @('-q', '-t', 'ed25519', '-N', '', '-C', $id, '-f', $id) $false
    if ($r.Rc -ne 0 -or -not (Test-Path -LiteralPath ($key + '.pub'))) { return $false }
    $script:TMPKEYID = $id; $script:TMPKEY = $key      # desde aqui, Remove-LbwTempKey limpia aunque algo falle
    $r = Invoke-Scp @(($id + '.pub'), (Get-RemoteArg '/'))      # pide la contrasena
    if ($r.Rc -ne 0) { Remove-LbwTempKey; return $false }
    $r = Invoke-Rssh ('/user ssh-keys import public-key-file=' + $id + '.pub user=' + $script:RUSER)   # pide la contrasena
    if ($r.Rc -ne 0) { Remove-LbwTempKey; return $false }
  } finally { $script:ProcDir = $old }
  $env:LBW_SSH_IDENTITY = $key
  $script:SshBatch = $true
  $v = Invoke-Rssh ':put ok'
  if ($v.Rc -ne 0 -or $v.Out.Trim() -ne 'ok') {
    $script:SshBatch = $false; $env:LBW_SSH_IDENTITY = ''
    Remove-LbwTempKey -ViaPassword; return $false
  }
  $true
}
function Remove-LbwTempKey {
  param([switch]$ViaPassword)
  if ($script:TMPKEYID -eq '') { return }
  $id = $script:TMPKEYID
  try {
    # El comentario de la llave se llama "info" en RouterOS 7.22 y puede llamarse distinto en otras versiones:
    # se prueba cada nombre por separado para que un error en uno no impida el otro.
    $cmd = ':do { /user ssh-keys remove [find where info="' + $id + '"] } on-error={}; ' +
           ':do { /user ssh-keys remove [find where key-owner="' + $id + '"] } on-error={}; ' +
           ':do { /file remove [find where name="' + $id + '.pub"] } on-error={}'
    [void](Invoke-Rssh $cmd)
  } catch {}
  foreach ($f in @($script:TMPKEY, ($script:TMPKEY + '.pub'))) { try { if ($f -and (Test-Path -LiteralPath $f)) { Remove-Item -LiteralPath $f -Force } } catch {} }
  $env:LBW_SSH_IDENTITY = ''
  $script:TMPKEY = ''; $script:TMPKEYID = ''
}

function Exit-Lbw { param([int]$c) try { Remove-LbwTempKey } catch {}; exit $c }
