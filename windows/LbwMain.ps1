# =====================================================================
#  LbwMain.ps1 - pantallas, validacion, generar/desplegar, perfiles y menu
#  Port de lbw-wizard.sh v3.3. Dot-source desde lbw-wizard.ps1. UTF-8 con BOM.
# =====================================================================

function Show-Router {   # equipo + auditoria + estado de LBW
  $AU = $script:AU
  $nif = 0
  foreach ($x in $script:IFLIST) { if (Test-WanCandidate $x) { $nif++ } }
  if ($script:IS_CHR) { $pl = 'CHR (virtual) ' + [char]0x00B7 + ' licencia ' + $(if ($script:LICLEVEL -ne '') { $script:LICLEVEL } else { '?' }) }
  else { $pl = 'RouterBOARD físico ' + [char]0x00B7 + ' ' + $(if ($script:ARCH -ne '') { $script:ARCH } else { '?' }) + ' ' + [char]0x00B7 + ' ' + $(if ($script:CPUN -ne 0) { $script:CPUN } else { '?' }) + ' núcleo(s)' }
  if (Test-LbwInstalled) { $li = 'instalado' } else { $li = 'no instalado' }
  if ($script:PROF_OK) {
    $sv = '?'; if ($script:PROF.ContainsKey('SAVED') -and $script:PROF['SAVED'] -ne '') { $sv = $script:PROF['SAVED'] }
    $vv = '?'; if ($script:PROF.ContainsKey('VERSION') -and $script:PROF['VERSION'] -ne '') { $vv = $script:PROF['VERSION'] }
    $li += ' ' + [char]0x00B7 + ' configuración guardada del ' + $sv + ' (v' + $vv + ')'
  }
  Show-Box $script:CO 'Router detectado' @(('Modelo:     ' + $script:BOARD), ('Nombre:     ' + $script:IDENT), ('RouterOS:   ' + $script:ROS_VER), ('Plataforma: ' + $pl),
    ('Interfaces: ' + $nif + ' utilizables como WAN'), ('Firewall:   ' + $script:FWCOUNT + ' reglas'), ('LBW:        ' + $li))
  Write-LbwOut ''
  $w = [string][char]0x26A0; $b = [string][char]0x2022
  $alerts = @()
  if ([int]$AU.ROLLBACK -gt 0) { $alerts += ($w + ' Hay una red de seguridad (ROLLBACK-LBW) armada de un intento anterior: te borrará esta configuración si no la desarmas.') }
  if ([int]$AU.LBW -gt 0) { $alerts += ($w + ' Ya hay reglas LBW en el router. Se reemplazan al aplicar.') }
  if ([int]$AU.FT -gt 0) {
    if ($script:IS_CHR) { $alerts += ($b + ' FastTrack activo (' + $AU.FT + ' reglas): se desactiva, es incompatible con el balanceo. En CHR el costo de CPU es bajo.') }
    else { $ar = $script:ARCH; if ($ar -eq '') { $ar = 'ARM/MIPS' }
      $alerts += ($b + ' FastTrack activo (' + $AU.FT + ' reglas): se desactiva, es incompatible con el balanceo. En equipos ' + $ar + " de pocos núcleos baja el máximo de Mbps: revisa la tabla 'Test results' de tu modelo en mikrotik.com.") }
  }
  if ($script:IS_CHR -and $script:LICLEVEL.ToLower() -ceq 'free') { $alerts += ($b + ' CHR con licencia free: cada interfaz queda limitada a 1 Mbps de subida. Sirve para probar el failover y el reparto, NO para medir velocidad (usa la prueba p1 de 60 días).') }
  if ([int]$AU.DHCPDR -gt 0) { $alerts += ($b + ' ' + $AU.DHCPDR + ' DHCP client(s) instalan su propia ruta por defecto. Los que no sean WAN de LBW pasan a distancia 200 (quedan de último recurso); el desinstalador les devuelve su valor.') }
  if ([int]$AU.FWIN -eq 0 -or [int]$AU.FWFWD -eq 0) { $alerts += ($b + ' Firewall incompleto (input: ' + $AU.FWIN + ' reglas, forward: ' + $AU.FWFWD + "). Contesta Sí a 'Bloquear el acceso desde Internet' en Extras: pone las reglas básicas del defconf.") }
  if ([int]$AU.DHCPSRV -eq 0) { $alerts += ($b + ' No hay servidor DHCP activo: en modo todo en uno el asistente te ofrecerá crear la LAN (bridge, IP y DHCP).') }
  if ([int]$AU.DEFROUTE -gt 0) { $alerts += ($b + ' ' + $AU.DEFROUTE + ' ruta(s) por defecto estáticas: se apartan y el desinstalador las devuelve.') }
  if ([int]$AU.MANGLE -gt 0) { $alerts += ($b + ' ' + $AU.MANGLE + ' regla(s) mangle con mark-routing ajenas: pueden pelear con el balanceo. Revísalas a mano.') }
  if ([int]('0' + $AU.TABLES) -gt 0) { $alerts += ($b + ' ' + $AU.TABLES + ' tabla(s) de ruteo ya creadas: si se llaman to_WANx habrá conflicto.') }
  if ([int]$AU.NAT -gt 0) { $alerts += ($b + ' ' + $AU.NAT + ' regla(s) masquerade sin lista de salida: se apartan y se pone una con out-interface-list.') }
  if ([int]$AU.HOTSPOT -gt 0) { $alerts += ($b + ' Hotspot configurado: mete su propio NAT y marcado. No probado con LBW.') }
  if ([int]$AU.PPPSRV -gt 0) { $alerts += ($b + ' Servidor PPPoE activo: revisa que sus clientes no entren al balanceo.') }
  if ([int]$AU.QUEUE -gt 0) { $alerts += ($b + ' ' + $AU.QUEUE + ' cola(s) simples: si están atadas a una interfaz, el renombrado las deja sin efecto.') }
  if ($alerts.Count -gt 0) { Show-Box $script:CW 'Qué encontré en este router' $alerts }
  else { Show-Box $script:CO 'Qué encontré en este router' @('Nada que choque con el balanceo. Router limpio.') }
  Write-LbwOut ''
}

function Show-Status {
  Show-Screen0 'Estado de LBW'
  $r = Invoke-Run 'Consultando las líneas…' { Invoke-Rssh '/system script run lbw-status' }
  $out = $r.Out
  if ([string]::IsNullOrEmpty($out)) { Err 'El router no respondió a lbw-status. ¿Está instalado LBW y sigue habiendo conexión?' }
  else {
    $ls = @(); foreach ($l in $out.Split("`n")) { if ($l -ne '') { $ls += $l } }
    Show-Box $script:CA 'Líneas' $ls
  }
  Write-LbwOut ''
  $r = Invoke-Run 'Leyendo los eventos…' { Invoke-Rssh ':foreach i in=[/log find where message~"LBW"] do={ :put ([/log get $i time] . "  " . [/log get $i message]) }' }
  $es = @(); foreach ($l in $r.Out.Split("`n")) { if ($l -ne '') { $es += $l } }
  if ($es.Count -gt 12) { $es = $es[($es.Count - 12)..($es.Count - 1)] }
  if ($es.Count -eq 0) { Show-Box $script:CB 'Últimos eventos LBW' @('Ninguno en el log de memoria (se borra al reiniciar; el historial queda en el archivo lbw-log del router).') }
  else { Show-Box $script:CB 'Últimos eventos LBW' $es }
  Write-LbwOut ''
}

# ===================== Validacion del .rsc (validate_rsc) =====================
function Invoke-ValidateRsc {
  param([string[]]$files)
  $r = Test-LbwRsc -Path $files
  if ($r.ExitCode -eq 0) {
    Ok 'Validación del .rsc: sintaxis y referencias correctas.'
    foreach ($l in $r.Output) { if ($l.Contains(': aviso:')) { Hint $l } }
    return $true
  }
  $errs = @($r.Errors | Select-Object -First 8)
  Show-Box $script:CE 'El .rsc generado no pasó la validación' @(($errs -join "`n"))
  $false
}
function Get-LineCount { param([string]$p) $t = [System.IO.File]::ReadAllText($p); ([regex]::Matches($t, "`n")).Count }

function Invoke-Uninstall {   # do_uninstall
  Show-Screen0 'Desinstalar LBW'
  Show-Box $script:CW 'Esto quita LBW del router' @(
    'Borra sus rutas, reglas, tablas, scripts y la configuración guardada en el router.',
    'Devuelve lo que LBW apartó: rutas, NAT, FastTrack, servicios, nombres de interfaz y puertos de bridge.',
    'Antes guarda un backup en el router: pre-lbw-remove.backup y pre-lbw-remove.rsc.',
    'Usa un desinstalador recién generado por esta versión, no el que haya en el router.',
    'Si LBW creó la LAN (bridge-lan) y entras por ella, perderás la conexión; el desinstalador termina igual.',
    ('La copia de la configuración en esta carpeta (' + (Get-LocalProfName) + ') se conserva.'))
  Write-LbwOut ''
  if (-not (Ask-Confirm 'T:c' '¿Desinstalar ahora?' 'n')) { return }
  if ($script:T['c'] -cne 's') { return }
  Save-LbwRsc -Path 'lbw-remove.rsc' -Text (New-LbwRemoveRsc)
  if (-not (Invoke-ValidateRsc @('lbw-remove.rsc'))) { Err 'No subo un desinstalador que no pasa la validación.'; return }
  $r = Invoke-Run 'Guardando backup del router…' { Invoke-Rssh '/system backup save name="pre-lbw-remove"; /export file="pre-lbw-remove"' }
  if ($r.Rc -eq 0) { Ok 'Backup pre-lbw-remove guardado en el router.' }
  if (-not (Invoke-Run 'Subiendo el desinstalador…' { Send-Rscp @('lbw-remove.rsc') })) { Err 'No pude subir lbw-remove.rsc. Súbelo por Winbox → Files y ejecuta: /import file-name=lbw-remove.rsc'; return }
  # En segundo plano en el router: si la sesion SSH se corta a mitad, igual termina
  [void](Invoke-Run 'Desinstalando…' { Invoke-Rssh ':execute script="/import file-name=lbw-remove.rsc verbose=yes" file=lbw-remove-log' })
  Wait-Countdown 12 'Esperando a que termine…'
  if ((Invoke-Run 'Comprobando…' { Update-Router }) -and (Invoke-Run 'Comprobando…' { Update-Audit })) {
    if (Test-LbwInstalled) { Warn 'Quedan restos de LBW. Mira qué falló en el router con:  /log print where message~"LBW-remove|no pude restaurar"' }
    else { Ok 'LBW desinstalado. El router quedó como estaba antes de instalarlo.'; $script:PROF_OK = $false }
  } else {
    Warn 'No pude volver a conectarme. Si entrabas por la LAN que creó LBW, conéctate por otro puerto y revisa con Winbox.'
    $script:DETECTED = $false
  }
}

function Wait-Countdown {
  param([int]$secs, [string]$msg)
  if ($env:LBW_NO_WAIT) { return }
  if ($script:TTY) {
    for ($s = $secs; $s -ge 1; $s--) {
      $script:OUT.Write("`r" + $script:M + $script:CA + [char]0x23F3 + $script:N + ' ' + $msg + ' ' + $script:BOLD + ([string]$s).PadLeft(2) + 's' + $script:N)
      Start-Sleep -Seconds 1
    }
    $script:OUT.Write("`r" + $script:ESC + '[2K')
  } else { Start-Sleep -Seconds $secs }
}

function Invoke-CheckLocalRsc {
  Show-Screen0 'Validar un .rsc'
  $files = @(Get-ChildItem -LiteralPath (Get-Location).ProviderPath -Filter '*.rsc' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 15)
  if ($files.Count -eq 0) { Warn ('No hay archivos .rsc en esta carpeta (' + (Get-Location).ProviderPath + ').'); return }
  $opts = @()
  foreach ($f in $files) { $opts += ($f.Name + '|' + $f.Name + '|' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm') + ' ' + [char]0x00B7 + ' ' + (Get-LineCount $f.FullName) + ' líneas') }
  if (-not (Ask-Menu 'T:pick' '¿Cuál valido?' 1 $opts)) { return }
  [void](Invoke-ValidateRsc @($script:T['pick']))
}

# ===================== Generar, validar y aplicar =====================
function Invoke-Generate {   # do_generate
  $S = $script:S; $nw = [int]$S.NWAN
  $outname = Get-LbwOutName
  $prof = ConvertTo-FlatProfile
  Save-LbwRsc -Path $outname -Text (New-LbwRsc -Profile $prof -TgToken ([string]$S.TGTOKEN) -WanPasswords (Get-WanPasswords) -OutName $outname -Version $script:VERSION -Stamp (Get-LbwNowStamp))
  Save-LbwRsc -Path 'lbw-remove.rsc' -Text (New-LbwRemoveRsc -Version $script:VERSION)
  $bal = ($S.ROLE -ceq 'balancer')
  if ($bal) {
    Save-LbwRsc -Path 'lbw-router2.rsc' -Text (New-LbwRouter2Rsc -Profile $prof -Version $script:VERSION)
    Save-LbwRsc -Path 'lbw-router2-remove.rsc' -Text (New-LbwRouter2RemoveRsc -Version $script:VERSION)
  }
  Write-LbwOut ''
  Ok ('Generado ' + $script:BOLD + $outname + $script:N + ' (' + (Get-LineCount $outname) + ' líneas) y ' + $script:BOLD + 'lbw-remove.rsc' + $script:N)
  if ($bal) { Ok ('Generado también ' + $script:BOLD + 'lbw-router2.rsc' + $script:N + ' y ' + $script:BOLD + 'lbw-router2-remove.rsc' + $script:N + ' para el router de abajo') }
  $vf = @($outname, 'lbw-remove.rsc'); if ($bal) { $vf += @('lbw-router2.rsc', 'lbw-router2-remove.rsc') }
  if (-not (Invoke-ValidateRsc $vf)) {
    Err ('No subo nada al router con esto así. Repórtalo en ' + $script:REPO_URL + '/issues con el .rsc adjunto.')
    Exit-Lbw 1
  }
  $profLocal = Get-LocalProfName
  Save-Profile $profLocal
  Ok ('Configuración guardada en ' + $script:BOLD + $profLocal + $script:N + ' (sin contraseñas ni tokens)')
  $proftmp = Join-Path ([System.IO.Path]::GetTempPath()) ('lbw-perfil-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  [void](New-Item -ItemType Directory -Force -Path $proftmp)
  Copy-Item -LiteralPath $profLocal -Destination (Join-Path $proftmp 'lbw-perfil.conf')
  Copy-Item -LiteralPath $outname -Destination (Join-Path $proftmp $outname)
  Copy-Item -LiteralPath 'lbw-remove.rsc' -Destination (Join-Path $proftmp 'lbw-remove.rsc')

  # ========================= Despliegue ================================
  if (-not $script:DETECTED) {
    if (-not $script:NoSsh) {
      if (-not (Ask-Confirm 'T:r' '¿Quieres enviarlo al router ahora por SSH?' 'n')) { }
      if ($script:T['r'] -ceq 's') {
        $script:T['x'] = ''
        [void](Ask-Input 'T:RHOST' 'IP del router' '192.168.88.1' 'Test-IsIp'); $script:RHOST = $script:T['RHOST']
        [void](Ask-Input 'T:RUSER' 'Usuario' 'admin' 'Test-IsAny'); $script:RUSER = $script:T['RUSER']
        [void](Ask-Input 'T:RPORT' 'Puerto SSH' '22' 'Test-IsPort'); $script:RPORT = $script:T['RPORT']
        Hint 'ssh usará tu llave; si el router pide contraseña, la pedirá en la consola en cada conexión.'
        $script:DETECTED = $true
      }
    }
  }
  if ($script:DETECTED) {
    Write-LbwOut ''
    $rm = $S.ROLLBACK_MIN
    Show-Box $script:CW 'Antes de aplicar, lee esto' @('La red de seguridad arma un scheduler en el router llamado lbw-rollback.',
      ('Si no confirmas en ' + $rm + ' minutos EN ESTA MISMA TERMINAL, el router deshace todo solo.'),
      'Si cierras el asistente o se cae el SSH, desármala tú desde Winbox → New Terminal con:',
      '   /system scheduler remove [find where comment="ROLLBACK-LBW"]')
    Write-LbwOut ''
    [void](Ask-Menu 'T:DEPLOY' '¿Cómo lo aplicamos?' 1 @(
      ('safe|Subir y aplicar con red de seguridad  ★ recomendado|Si pierdes acceso, el router se revierte solo a los ' + $rm + ' minutos'),
      'upload|Solo subir los archivos|Luego lo importas tú desde Winbox → Terminal. No se arma ninguna red de seguridad.',
      'none|No subir nada|Ya tienes los archivos en esta carpeta'))
    $deploy = $script:T['DEPLOY']
    if ($deploy -cne 'none') {
      $r = Invoke-Run 'Guardando backup del router…' { Invoke-Rssh '/system backup save name="pre-lbw"; /export file="pre-lbw"' }
      if ($r.Rc -eq 0) { Ok 'Backup pre-lbw.backup y pre-lbw.rsc guardados en el router.' }
      $script:ProcDir = $proftmp
      $up = Invoke-Run 'Subiendo archivos al router…' { Send-Rscp @($outname, 'lbw-remove.rsc', 'lbw-perfil.conf') }
      $script:ProcDir = ''
      if (-not $up) { Err 'No pude subir los archivos. Arrástralos en Winbox → Files.'; $deploy = 'none' }
      else { Ok 'Archivos subidos al router.' }
    }
    if ($deploy -ceq 'safe') {
      $rb = '/system scheduler remove [find where comment="ROLLBACK-LBW"]; /system scheduler add name=lbw-rollback interval=' + $rm + 'm comment="ROLLBACK-LBW" on-event="/system scheduler remove [find where comment=\"ROLLBACK-LBW\"]; :log error \"LBW: sin confirmacion, aplicando rollback\"; /import file-name=lbw-remove.rsc"'
      $rr = Invoke-Run 'Activando la red de seguridad…' { Invoke-Rssh $rb }
      if ($rr.Rc -eq 0) {
        Ok ('Red de seguridad activa: revierte en ' + $rm + ' min si no confirmas.')
        [void](Invoke-Run 'Aplicando configuración (tarda ~20 s)…' { Invoke-Rssh (':execute script="/import file-name=' + $outname + ' verbose=yes" file=lbw-import') })
        Wait-Countdown 25 'Esperando a que el router se estabilice…'
        $stq = ':foreach w in={'
        for ($i = 1; $i -le $nw; $i++) { $stq += '"WAN' + $i + '";' }
        $stq = $stq.TrimEnd(';') + '} do={ :put ("ST|" . $w . "|" . [:len [/ip route find where comment~("LBW:" . $w . ":(OWN|MAIN)") && active]]) }; :put ("SUM|" . [:len [/ip route find where comment~"^LBW"]] . "|" . [:len [/ip firewall mangle find where comment~"^LBW"]] . "|" . [:len [/ip firewall nat find where comment~"^LBW"]] . "|" . [:len [/routing table find where comment~"^LBW"]])'
        $sr = Invoke-Run 'Consultando estado…' { Invoke-Rssh $stq }
        $st = $sr.Out
        if ([string]::IsNullOrEmpty($st)) {
          Show-Box $script:CE 'Perdí la conexión con el router' @(('Si tampoco tienes acceso tú, espera ' + $rm + ' minutos: el router aplicará lbw-remove.rsc solo.'),
            'Si sí tienes acceso y todo funciona, desarma la red de seguridad con:', '   /system scheduler remove [find where comment="ROLLBACK-LBW"]')
          Remove-Item -LiteralPath $proftmp -Recurse -Force -ErrorAction SilentlyContinue
          Exit-Lbw 1
        }
        $nrt = '0'; $nmg = '0'; $nnt = '0'; $ntb = '0'
        foreach ($l in $st.Split("`n")) { if ($l.StartsWith('SUM|')) { $f = $l.Split('|'); if ($f.Count -ge 5) { $nrt = $f[1]; $nmg = $f[2]; $nnt = $f[3]; $ntb = $f[4] } } }
        if ($nmg -eq '') { $nmg = '0' }; if ($nnt -eq '') { $nnt = '0' }
        if ([int]$nmg -eq 0 -or [int]$nnt -eq 0) {
          Show-Box $script:CE 'La configuración quedó incompleta' @(('El router solo tiene: rutas=' + $nrt + ', mangle=' + $nmg + ', NAT=' + $nnt + ', tablas=' + $ntb + '.'),
            'El import se detuvo antes de terminar. Mira qué falló con:', '   /log print where message~"LBW fallo"', 'Lo más sano es revertir y volver a intentarlo:', '   /import file-name=lbw-remove.rsc')
          Write-LbwOut ''
          [void](Ask-Menu 'T:bad' '¿Qué hacemos?' 1 @('revert|Revertir ahora|Deja el router como estaba antes', 'keep|Dejarlo así y revisar yo|Desarma la red de seguridad y te quedas con lo que haya'))
          if ($script:T['bad'] -ceq 'revert') {
            [void](Invoke-Run 'Revirtiendo…' { Invoke-Rssh '/system scheduler remove [find where comment="ROLLBACK-LBW"]; /import file-name=lbw-remove.rsc' })
            Err 'Revertido. Revisa el log del router y vuelve a correr el asistente.'
            Remove-Item -LiteralPath $proftmp -Recurse -Force -ErrorAction SilentlyContinue
            Exit-Lbw 1
          }
          [void](Invoke-Run 'Desarmando la red de seguridad…' { Invoke-Rssh '/system scheduler remove [find where comment="ROLLBACK-LBW"]' })
          Remove-Item -LiteralPath $proftmp -Recurse -Force -ErrorAction SilentlyContinue
          Exit-Lbw 1
        }
        $lines = @()
        for ($i = 1; $i -le $nw; $i++) {
          $cnt = '0'
          foreach ($l in $st.Split("`n")) { if ($l.StartsWith('ST|WAN' + $i + '|')) { $cnt = $l.Split('|')[2] } }
          if ($cnt -eq '') { $cnt = '0' }
          if ([int]$cnt -gt 0) { $lines += ('EN LINEA  ' + (Pad ([string]$S.WNAME[$i]) 14) + ' ' + $S.WFINAL[$i]) }
          else { $lines += ('SIN RED   ' + (Pad ([string]$S.WNAME[$i]) 14) + ' ' + $S.WFINAL[$i] + ' ' + [char]0x00B7 + ' revisa cable, credenciales o lease') }
        }
        Show-Box $script:CA 'Estado de tus proveedores' $lines
        Write-LbwOut ''
        Warn ('Tienes ' + $rm + ' minutos para responder. Prueba navegar desde un equipo de la LAN.')
        [void](Ask-Menu 'T:OKC' '¿Todo funciona?' 1 @('keep|Sí, mantener la configuración|Desarma la red de seguridad', 'revert|No, revertir ahora|Aplica lbw-remove.rsc de inmediato'))
        if ($script:T['OKC'] -ceq 'keep') {
          $kr = Invoke-Run 'Confirmando…' { Invoke-Rssh '/system scheduler remove [find where comment="ROLLBACK-LBW"]' }
          if ($kr.Rc -eq 0) { Ok '¡Listo! Configuración confirmada y red de seguridad desarmada.' }
        } else {
          $kr = Invoke-Run 'Revirtiendo…' { Invoke-Rssh '/system scheduler remove [find where comment="ROLLBACK-LBW"]; /import file-name=lbw-remove.rsc' }
          if ($kr.Rc -eq 0) { Ok 'Revertido.' }
        }
      } else { Err 'No pude activar la red de seguridad; no apliqué nada. Impórtalo a mano.' }
    } elseif ($deploy -ceq 'upload') {
      Info 'Archivos en el router. Impórtalos tú con Safe Mode (Ctrl+X):'
      Say ('   ' + $script:CA + '/import file-name=' + $outname + ' verbose=yes' + $script:N)
    }
  }

  Write-LbwOut ''
  Show-Box $script:CB 'Comandos útiles' @('Aplicar a mano (Winbox → New Terminal, con Safe Mode: Ctrl+X):', ('   /import file-name=' + $outname + ' verbose=yes'),
    'Desarmar la red de seguridad:', '   /system scheduler remove [find where comment="ROLLBACK-LBW"]',
    'Ver rutas:    /ip route print where comment~"LBW"', 'Ver eventos:  /log print where message~"LBW"',
    'Ver reparto:  /ip firewall mangle print stats where comment~"PCC"', 'Estado:       /system script run lbw-status',
    ('Fijar algo:   /ip firewall address-list add list=LBW-fijar-WAN1 address=' + [char]0x2026),
    ('Simular caída de ' + $S.WNAME[1] + ':'), '   /ip route disable [find where comment="LBW:WAN1:PROBE"]', 'Desinstalar:  /import file-name=lbw-remove.rsc')
  if ($S.ROLE -ceq 'balancer') {
    Write-LbwOut ''
    Show-Box $script:CW 'Falta el router de abajo' @('Sube lbw-router2.rsc a ESE router y aplícalo:', '   /import file-name=lbw-router2.rsc verbose=yes',
      'Para revertirlo: /import file-name=lbw-router2-remove.rsc verbose=yes',
      ('Le pone la ruta por defecto hacia ' + $S.BALIP + ', le quita el NAT y el FastTrack.'),
      'Sus colas simples siguen igual: clasifican por IP de cliente.',
      'Si usas queue tree con packet-marks en prerouting, revisa que tus reglas',
      'de marcado queden ANTES de las de LBW (las de mark-routing van con passthrough=no).')
  }
  Remove-Item -LiteralPath $proftmp -Recurse -Force -ErrorAction SilentlyContinue
  Wait-Enter
}

# ===================== Perfil, asistente y menu =====================
function Test-RosVersion {   # check_ros_version: $true seguir
  $major = $script:ROS_VER.Split('.')[0]
  if ($major -cmatch '^[0-9]+$' -and [int]$major -lt 7) {
    Show-Box $script:CE 'RouterOS no compatible' @(('Este router tiene RouterOS ' + $script:ROS_VER + '.'), 'LBW Wizard necesita RouterOS v7 (System → Packages → Check for updates).')
    Exit-Lbw 1
  } elseif (-not ($major -cmatch '^[0-9]+$')) {
    $shown = $script:ROS_VER; if ($shown -eq '') { $shown = 'nada' }
    Warn ('No pude leer la versión de RouterOS (respondió: ''' + $shown + ''').')
    if (-not (Ask-Confirm 'T:vok' '¿Sigo de todos modos? (hace falta RouterOS v7)' 's')) { return $false }
    if ($script:T['vok'] -cne 's') { Exit-Lbw 1 }
  }
  $true
}

function Start-Connect {   # connect_start
  while ($true) {
    if (Ask-Menu 'T:START' '¿Cómo quieres empezar?' 1 @(
      'ssh|Conectarme al router  ★ recomendado|Lee el equipo, las interfaces y lo que puede chocar, y busca una configuración guardada. No cambia nada.',
      'manual|Modo manual, sin conexión|Escribes tú los nombres de interfaz; útil para preparar un .rsc por adelantado')) { break }
  }
  if ($script:T['START'] -ceq 'manual' -or $script:NoSsh) { $script:DETECTED = $false; $script:PROF_OK = $false; return }
  $rc = Invoke-ConnectLoop
  if ($rc -eq 10 -or $rc -eq 1) { $script:DETECTED = $false; $script:PROF_OK = $false; return }
  $script:DETECTED = $true
  if (-not (Test-RosVersion)) { $script:DETECTED = $false; return }
  [void](Invoke-Run 'Revisando qué puede chocar con el balanceo…' { Update-Audit })
  [void](Invoke-Run 'Buscando una configuración guardada…' { Get-FetchProfile })
}

function Invoke-ProfileOffer {   # profile_offer: $true seguir, $false volver al menu
  $script:WIZ_START = 1
  $P = $script:PROF
  if ((-not $script:PROF_OK) -and (-not $script:DETECTED)) {
    $files = @(Get-ChildItem -LiteralPath (Get-Location).ProviderPath -Filter 'lbw-perfil-*.conf' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 10)
    if ($files.Count -gt 0) {
      Show-Screen0 'Configuraciones guardadas en esta carpeta'
      $opts = @(); foreach ($f in $files) { $opts += ($f.Name + '|' + $f.Name + '|' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) }
      $opts += '__none|Empezar de cero|'
      if (-not (Ask-Menu 'T:pick' '¿Partimos de alguna?' 1 $opts)) { return $false }
      $pick = $script:T['pick']
      if ($pick -cne '__none') {
        if (Load-Profile $pick) { $script:PROF_OK = $true; $script:PROF_SRC = 'esta carpeta (' + $pick + ')' }
        else { Warn ($pick + ' no es un perfil válido; empiezo de cero.') }
      }
    }
  }
  if (-not $script:PROF_OK) { if (-not $script:PREFILL) { Reset-State }; return $true }
  $P = $script:PROF
  Show-Screen0 'Configuración guardada'
  $n = [int]$P['NWAN']
  $wl = ''
  for ($i = 1; $i -le $n; $i++) { if ($wl -ne '') { $wl += ', ' }; $wl += $P["WNAME_$i"] + ' (' + $P["WIFBASE_$i"] + ', ' + $P["WTYPE_$i"] + ')' }
  $sv = '?'; if ($P.ContainsKey('SAVED') -and $P['SAVED'] -ne '') { $sv = $P['SAVED'] }
  $vv = '?'; if ($P.ContainsKey('VERSION') -and $P['VERSION'] -ne '') { $vv = $P['VERSION'] }
  if ($P['MODE'] -ceq 'lb') { $mt = 'balanceo + respaldo' } else { $mt = 'solo respaldo' }
  $role = 'router'; if ($P.ContainsKey('ROLE') -and $P['ROLE'] -ne '') { $role = $P['ROLE'] }
  if ($role -ceq 'router') { $rt = 'balanceador y router de la LAN' } else { $rt = 'solo balanceador, delante de otro router' }
  Show-Box $script:CA ('Encontré una configuración guardada en ' + $script:PROF_SRC) @(('Guardada: ' + $sv + ' con LBW v' + $vv), ('Modo:     ' + $mt + ' ' + [char]0x00B7 + ' ' + $n + ' líneas'),
    ('Líneas:   ' + $wl), ('Papel:    ' + $rt), 'No guarda contraseñas PPPoE ni el token de Telegram.')
  if ($script:PROF_BAD -gt 0) { Warn ('Ignoré ' + $script:PROF_BAD + ' línea(s) del perfil que no eran válidas.') }
  $miss = Get-ProfileMissing
  if ($miss -ne '') { Warn ('En este router no existen: ' + $miss + '. Te los pregunto en el asistente.') }
  Write-LbwOut ''
  $opts = @('use|Usar esta configuración  ★ recomendado|Precarga todas tus respuestas: solo das Enter en lo que no cambia.')
  if ($miss -eq '') { $opts += 'reapply|Reaplicarla tal cual|Va directo al resumen para revisarla y aplicarla. Desde ahí puedes volver atrás.' }
  $opts += 'fresh|Empezar de cero|Ignora la configuración guardada (no la borra).'
  if (-not (Ask-Menu 'T:c' '¿Cómo seguimos?' 1 $opts)) { return $false }
  switch -CaseSensitive ($script:T['c']) {
    'use' { Apply-Profile }
    'reapply' {
      Apply-Profile
      $S = $script:S
      for ($i = 1; $i -le [int]$S.NWAN; $i++) {
        if ($S.WTYPE[$i] -cne 'pppoe') { continue }
        if (-not (Ask-Secret ('S:WPASS:' + $i) ('Contraseña PPPoE de ' + $S.WNAME[$i] + ' (vacía = conservar la que ya tiene el router)'))) { return $false }
      }
      if ($S.TGENABLE -ceq 's') {
        if (-not (Ask-Input 'S:TGTOKEN' 'Token del bot de Telegram (no se guarda)' '' 'Test-IsAny' 'No puede ir vacío.' 'Lo obtienes de @BotFather')) { return $false }
      }
      $script:WIZ_START = 7
    }
    'fresh' { Reset-State }
  }
  $true
}

function Invoke-Wizard {   # run_wizard
  if (-not (Invoke-ProfileOffer)) { return }
  $step = $script:WIZ_START
  while ($step -le 7) {
    switch ($step) {
      1 { $rc = Step-Router } 2 { $rc = Step-Mode } 3 { $rc = Step-Wans } 4 { $rc = Step-Split }
      5 { $rc = Step-Lan } 6 { $rc = Step-Extras } 7 { $rc = Step-Summary }
    }
    if ($rc -eq 10) {
      if ($step -eq 1) { return }   # Esc en el paso 1: vuelve al menu
      $step--; continue
    }
    if ($rc -ne 0) { exit $rc }
    $step++
  }
  Invoke-Generate
  if ($script:DETECTED) {
    if (-not (Invoke-Run 'Releyendo el router…' { Update-Router })) { $script:DETECTED = $false }
    if ($script:DETECTED) { [void](Invoke-Run 'Releyendo el router…' { Update-Audit }) }
  }
  $ln = Get-LocalProfName
  if (Test-Path -LiteralPath $ln -PathType Leaf) { if (Load-Profile $ln) { $script:PROF_OK = $true; $script:PROF_SRC = 'esta carpeta (' + $ln + ')' } }
}

function Show-MainMenu {
  while ($true) {
    Show-Screen0
    $AU = $script:AU
    if ($script:DETECTED) {
      if (Test-LbwInstalled) { $li = $script:CO + 'instalado' + $script:N } else { $li = $script:CD + 'no instalado' + $script:N }
      Say ($script:CO + [char]0x25CF + $script:N + ' ' + $script:BOLD + $script:IDENT + $script:N + ' ' + $script:CD + [char]0x00B7 + ' ' + $script:BOARD + ' ' + [char]0x00B7 + ' RouterOS ' + $script:ROS_VER + ' ' + [char]0x00B7 + ' ' + $script:RUSER + '@' + $script:RHOST + $script:N)
      $ex = ''
      if ($script:PROF_OK) { $sv = '?'; if ($script:PROF.ContainsKey('SAVED') -and $script:PROF['SAVED'] -ne '') { $sv = $script:PROF['SAVED'] }; $ex = ' ' + $script:CD + [char]0x00B7 + ' configuración guardada del ' + $sv + $script:N }
      Say ('  LBW: ' + $li + $ex)
      if ([int]$AU.ROLLBACK -gt 0) { Warn 'Hay una red de seguridad (ROLLBACK-LBW) armada en el router.' }
      if ($script:PROF_REJECT) { Warn ('La configuración guardada en el router (' + $AU.PROFILE + ') está incompleta o alterada: la ignoro.') }
    } else { Say ($script:CD + [char]0x25CB + ' Sin conexión: modo manual' + $script:N) }
    Write-LbwOut ''
    $opts = @()
    if (Test-LbwInstalled) { $opts += 'cfg|Reconfigurar balanceo y failover|LBW ya está instalado: lo que configures ahora lo reemplaza.' }
    else { $opts += 'cfg|Configurar balanceo y failover|El asistente paso a paso: genera la configuración, la valida y la aplica con red de seguridad.' }
    if ($script:DETECTED) {
      $opts += 'audit|Revisar el router|Solo diagnóstico: el equipo, qué choca con el balanceo y si LBW está instalado. No cambia nada.'
      if (Test-LbwInstalled) { $opts += 'status|Ver el estado de LBW|Cada línea: si está en línea, su gateway y sus conexiones, más los últimos eventos.' }
      if (Test-LbwInstalled) { $opts += 'remove|Desinstalar LBW|Con backup previo; devuelve el router a como estaba.' }
    }
    $opts += 'check|Validar un .rsc de esta carpeta|Revisa la sintaxis y las referencias sin conectarse a nada.'
    if ($script:DETECTED) { $opts += 'reread|Volver a leer el router|Por si cambiaste algo en Winbox mientras tanto.' }
    else { $opts += 'connect|Conectarme a un router|Detecta el equipo y busca una configuración guardada.' }
    $opts += 'quit|Salir|'
    if (-not (Ask-Menu 'T:op' '¿Qué quieres hacer?' 1 $opts)) { continue }
    switch -CaseSensitive ($script:T['op']) {
      'cfg' { Invoke-Wizard }
      'audit' { Show-Screen0 'Revisión del router'; [void](Invoke-Run 'Revisando…' { Update-Audit }); Show-Router; Wait-Enter }
      'status' { Show-Status; Wait-Enter }
      'remove' { Invoke-Uninstall; Wait-Enter }
      'check' { Invoke-CheckLocalRsc; Wait-Enter }
      'reread' {
        if (Invoke-Run 'Releyendo el router…' { Update-Router }) { [void](Invoke-Run 'Revisando…' { Update-Audit }); [void](Invoke-Run 'Buscando una configuración guardada…' { Get-FetchProfile }) }
        else { Err 'No pude volver a conectarme.'; $script:DETECTED = $false; Wait-Enter }
      }
      'connect' { Show-Screen0 'Conectarse a un router'; Start-Connect }
      'quit' { Write-LbwOut ''; Write-LbwOut ($script:M + $script:CD + 'LBW Wizard v' + $script:VERSION + ' ' + [char]0x00B7 + ' ' + $script:AUTHOR + ' ' + [char]0x00B7 + ' ' + $script:REPO_URL + $script:N); Write-LbwOut ''; Exit-Lbw 0 }
    }
  }
}
