# =====================================================================
#  LbwSteps.ps1 - pasos 1-7 del asistente (port de lbw-wizard.sh v3.2)
#  Cada paso devuelve 0 = seguir, 10 = volver al paso anterior.
#  Dot-source desde lbw-wizard.ps1. UTF-8 con BOM.
# =====================================================================

function Show-Bars {   # draw_bars
  $S = $script:S; $n = [int]$S.NWAN
  $cw = Get-LbwWeights $S
  $tot = [long]$cw.Total
  $barw = $script:WIDTH - 28; if ($barw -lt 10) { $barw = 10 }
  Say ($script:BOLD + 'Así se repartirán las conexiones nuevas' + $script:N)
  Write-LbwOut ''
  for ($i = 1; $i -le $n; $i++) {
    $w = [long]$cw.Weight[$i]
    $pct = [long][math]::Floor($w * 100 / $tot)
    $full = [long][math]::Floor($w * $barw / $tot)
    Write-LbwOut ($script:M + (Get-LbwColor $script:PAL[($i - 1) % 6]) + (Pad ([string]$S.WNAME[$i]) 10) + ' ' + (Rep ([string][char]0x2588) $full) + $script:CD +
      (Rep ([string][char]0x2591) ($barw - $full)) + $script:N + ' ' + ([string]$pct).PadLeft(3) + '%  ' + $S.WSPEED[$i] + ' Mbps' + $script:N)
  }
  Write-LbwOut ''
  Hint 'Se reparten CONEXIONES, no megas. Una sola descarga usa una sola línea; la suma se nota con varios equipos o descargas en paralelo.'
}

function Show-Topology {   # draw_topology
  $S = $script:S; $n = [int]$S.NWAN
  Say ($script:CD + 'Internet' + $script:N)
  for ($i = 1; $i -le $n; $i++) {
    $fin = [string]$S.WFINAL[$i]; if ($fin -eq '') { $fin = [string]$S.WIF[$i] }
    $line = $script:M + '   ' + $script:CD + [char]0x2502 + $script:N + '  ' + (Get-LbwColor $script:PAL[($i - 1) % 6]) + [char]0x2587 + $script:N + ' ' + (Pad ([string]$S.WNAME[$i]) 12) + ' ' + $script:CD + (Pad $fin 18)
    if ($S.MODE -ceq 'lb') { $line += [string]$S.WSPEED[$i] + ' Mbps' }
    elseif ($S.WROLE[$i] -ceq 'main') { $line += 'principal' } else { $line += 'respaldo' }
    Write-LbwOut ($line + $script:N)
  }
  Say ($script:CD + '   ' + [char]0x25BC + $script:N)
  $bd = $script:BOARD; if ($bd -eq '') { $bd = 'RouterOS v7' }
  Say ($script:BOLD + '   MikroTik' + $script:N + ' ' + $script:CD + $bd + $script:N)
  $ln = $S.LANNETS; if ($ln -eq '') { $ln = 'por definir' }
  Say ($script:CD + '   ' + [char]0x25BC + '  LAN: ' + $ln + $script:N)
}

# ---------------------------------------------------------------------
function Invoke-ConnectLoop {   # reintenta la conexion SSH hasta lograrla o rendirse. 0 ok, 1 manual, 10 atras
  while ($true) {
    $c = $script:Conn
    $script:T['RHOST'] = $script:RHOST; $script:T['RUSER'] = $script:RUSER; $script:T['RPORT'] = $script:RPORT
    $d = $script:RHOST; if ($d -eq '') { $d = '192.168.88.1' }
    if (-not (Ask-Input 'T:RHOST' 'IP del router' $d 'Test-IsIp' 'Escribe una IP válida.' 'Usa la IP de la LAN, no la de un ISP')) { return 10 }
    $script:RHOST = $script:T['RHOST']
    $d = $script:RUSER; if ($d -eq '') { $d = 'admin' }
    if (-not (Ask-Input 'T:RUSER' 'Usuario' $d 'Test-IsAny')) { return 10 }
    $script:RUSER = $script:T['RUSER']
    $d = $script:RPORT; if ($d -eq '') { $d = '22' }
    if (-not (Ask-Input 'T:RPORT' 'Puerto SSH' $d 'Test-IsPort' 'Puerto entre 1 y 65535.' 'Si cambiaste el puerto en IP → Services, ponlo aquí')) { return 10 }
    $script:RPORT = $script:T['RPORT']
    # Sin sshpass: se prueba primero con llave (BatchMode); si no, ssh.exe pide la contrasena en la consola.
    Hint 'Autenticación: primero pruebo con tu llave SSH (sin preguntar nada). Si el router usa contraseña, ssh te la pedirá en la consola cada vez que se conecte (unas 6 veces). La contraseña no se guarda en ningún lado.'
    $script:SshBatch = $true
    $okc = Invoke-Run 'Leyendo la configuración del router…' { Update-Router }
    if ((-not $okc) -and $script:TTY) {
      Info 'Sin llave válida: pruebo con contraseña interactiva (ssh la pedirá ahora: al escribirla no se ve nada, escríbela completa y pulsa Enter).'
      $script:SshBatch = $false
      $okc = Update-Router
      if (-not $okc) { $script:SshBatch = $true }
    }
    if ($okc -and (-not $script:SshBatch) -and $script:TTY) {
      Warn 'Conectado con contraseña. Para no escribirla en cada consulta puedo usar una llave temporal.'
      if (Ask-Menu 'T:tk' '¿Instalo una llave SSH temporal solo para esta sesión?' 1 @('si|Sí, llave temporal|Agrega una llave a tu usuario del router y la borra sola al salir del asistente. Escribes la contraseña 2 veces más y listo.', 'no|No, pedir la contraseña cada vez|No cambia nada en el router. Te la pedirá unas 6 veces o más.')) {
        if ($script:T['tk'] -ceq 'si') {
          if (Install-LbwTempKey) { Ok 'Llave temporal instalada: ya no se pide la contraseña. Se borra del router y de este equipo al salir.' }
          else { Warn 'No pude instalar la llave temporal; sigo con contraseña.'; $script:SshBatch = $false }
        }
      }
    }
    if ($okc) { return 0 }
    Err ('No pude conectarme a ' + $script:RUSER + '@' + $script:RHOST + ':' + $script:RPORT + '.')
    Hint 'Causas típicas: SSH apagado o en otro puerto (IP → Services), usuario o contraseña incorrectos, o el router no responde en esa IP.'
    if (-not (Ask-Menu 'T:r' '¿Qué hacemos?' 1 @('retry|Intentar de nuevo|Se conservan los datos que ya escribiste', 'manual|Seguir en modo manual|Sin conexión: escribes tú los nombres'))) { return 10 }
    if ($script:T['r'] -ceq 'manual') { return 1 }
  }
}

function Invoke-Reset {   # do_reset: 0 hecho, 1 cancelado, 10 atras
  param([string]$kind)
  if ($kind -ceq 'bare') { $l4 = 'Quedará SIN IP y SIN DHCP: solo lo recuperas por cable con MAC-Winbox.' }
  else { $l4 = 'Volverá con la configuración de fábrica en 192.168.88.1, usuario admin y la contraseña de la etiqueta (vacía en equipos antiguos).' }
  Show-Box $script:CW 'Esto va a resetear el router' @(
    'Se borra TODA la configuración: IPs, firewall, DHCP, usuarios y archivos.',
    'El router se reinicia y pierdes la conexión actual.', $l4, 'Tu PC tendrá que renovar la IP para volver a entrar.')
  if (-not (Ask-Confirm 'T:c' '¿Seguro que quieres resetear?' 'n')) { return 10 }
  if ($script:T['c'] -cne 's') { return 1 }
  [void](Invoke-Run 'Guardando copia de seguridad…' { Invoke-Rssh '/system backup save name="pre-lbw"; /export file="pre-lbw"' })
  Start-Sleep -Seconds 2
  if (Invoke-Run 'Descargando la copia a esta carpeta…' { Get-Rget @('pre-lbw.backup', 'pre-lbw.rsc') }) {
    Ok 'Copia guardada aquí: pre-lbw.backup y pre-lbw.rsc'
  } else {
    Warn 'No pude descargar la copia. Se queda en el router, pero el reset la borra.'
    if (-not (Ask-Confirm 'T:c' '¿Sigo de todos modos?' 'n')) { return 10 }
    if ($script:T['c'] -cne 's') { return 1 }
  }
  Info 'Reseteando…'
  if ($kind -ceq 'bare') { [void](Invoke-Rssh '/system reset-configuration no-defaults=yes skip-backup=yes') }
  else { [void](Invoke-Rssh '/system reset-configuration skip-backup=yes') }
  Write-LbwOut ''
  if ($kind -ceq 'bare') { $b3 = 'Sin configuración no hay DHCP ni IP: entra por MAC-Winbox, ponle una IP y vuelve aquí.' }
  else { $b3 = 'Cuando vuelva: 192.168.88.1, usuario admin, contraseña de la etiqueta (o vacía en equipos antiguos).' }
  Show-Box $script:CA 'El router se está reiniciando' @('Renueva la IP en tu PC (desconecta y conecta el cable, o pide IP otra vez).', $b3,
    'Si al entrar te obliga a cambiar la contraseña, hazlo una vez por Winbox y vuelve aquí.')
  Write-LbwOut ''
  if ($kind -ceq 'bare') { $script:RHOST = ''; $script:RUSER = 'admin'; $script:RPORT = '22' }
  else {
    $script:RHOST = '192.168.88.1'; $script:RUSER = 'admin'; $script:RPORT = '22'
    Info 'Esperando a que el router vuelva (hasta 2 minutos)…'
    for ($s2 = 1; $s2 -le 60; $s2++) {
      Start-Sleep -Seconds 2
      if (Invoke-Run ('Probando ' + $script:RUSER + '@' + $script:RHOST + '…') { Update-Router }) { Ok ('Router de vuelta en ' + $script:RHOST + '.'); return 0 }
    }
    Warn ('No respondió en ' + $script:RHOST + '. Dime cómo llegar a él.')
  }
  return (Invoke-ConnectLoop)
}

function Step-Router {
  Show-Screen 1
  if (-not $script:DETECTED) {
    Show-Box $script:CA 'Modo manual, sin conexión' @('Escribes tú los nombres de las interfaces.', 'Al final puedes enviar el .rsc al router por SSH o subirlo tú por Winbox.')
    Write-LbwOut ''; Wait-Enter; return 0
  }
  Show-Router
  if ($script:IS_CHR) {
    if (-not (Ask-Menu 'S:STARTMODE' '¿Cómo quieres partir?' 1 @(
      'keep|Trabajar sobre la configuración actual  ★ recomendado|Aparta solo lo que choca y lo marca como PRE-LBW para que el desinstalador lo devuelva.',
      'bare|Reset total sin configuración (avanzado)|El CHR queda sin IP: solo lo recuperas por la consola de la VM (Proxmox, VMware…).'))) { return 10 }
  } else {
    if (-not (Ask-Menu 'S:STARTMODE' '¿Cómo quieres partir?' 1 @(
      'keep|Trabajar sobre la configuración actual  ★ recomendado|Aparta solo lo que choca y lo marca como PRE-LBW para que el desinstalador lo devuelva. No pierdes port forwards, VPN ni DHCP estáticos.',
      'reset|Resetear a configuración de fábrica primero|Router nuevo o de caja. Se hace AHORA, antes de seguir, para que el asistente vea los nombres reales de después.',
      'bare|Reset total sin configuración (avanzado)|El router queda sin IP y sin DHCP: solo recuperable por cable con MAC-Winbox.'))) { return 10 }
  }
  if ($script:S.STARTMODE -cne 'keep') {
    $rc = Invoke-Reset $script:S.STARTMODE
    if ($rc -eq 10) { return 10 }
    if ($rc -eq 1) { $script:S.STARTMODE = 'keep' }
    else {
      if (Invoke-Run 'Comprobando que quedó limpio…' { Update-Audit }) {
        $AU = $script:AU
        $resto = [int]$AU.LBW + [int]$AU.ROLLBACK + [int]$AU.MANGLE + [int]('0' + $AU.TABLES)
        if ($resto -eq 0) {
          Show-Box $script:CO 'Router de fábrica, sin residuos' @('Sin reglas LBW, sin tablas de ruteo propias, sin mangle ajeno y sin rollback pendiente.',
            ('Firewall de fábrica: ' + $script:FWCOUNT + ' reglas (se conservan; LBW suma las suyas sin duplicar el orden).'),
            ('FastTrack activo: ' + $AU.FT + ' regla(s), se desactiva al aplicar.'))
        } else {
          Show-Box $script:CW 'Quedó algo del estado anterior' @(('LBW: ' + $AU.LBW + ' reglas ' + [char]0x00B7 + ' tablas: ' + $AU.TABLES + ' ' + [char]0x00B7 + ' mangle ajeno: ' + $AU.MANGLE + ' ' + [char]0x00B7 + ' rollback: ' + $AU.ROLLBACK),
            'El asistente lo reemplaza al aplicar, pero si prefieres partir de cero, resetea otra vez.')
        }
        Write-LbwOut ''
      }
      $script:S.STARTMODE = 'keep'
    }
  }
  Wait-Enter
  return 0
}

function Step-Mode {
  Show-Screen 2
  if (-not (Ask-Menu 'S:MODE' '¿Qué quieres lograr?' 1 @(
    'lb|Sumar velocidad + respaldo automático|Balanceo: usa todas las líneas a la vez y, si una cae, las demás la cubren',
    'fo|Solo respaldo automático|Failover: usa una línea principal; las otras entran solo si la principal cae'))) { return 10 }
  return 0
}

function Step-Wans {
  Show-Screen 3
  if (-not (Ask-Menu 'S:NWAN' '¿Cuántos proveedores de Internet vas a conectar?' 1 @('2|2 proveedores|Lo más común: dos ISP, o un ISP + LTE', '3|3 proveedores|', '4|4 proveedores|', '5|5 proveedores|', '6|6 proveedores|'))) { return 10 }
  $S = $script:S
  $nw = [int]$S.NWAN
  $i = 1
  while ($i -le $nw) {
    $usedIfs = ' '
    for ($j = 1; $j -lt $i; $j++) { $usedIfs += $S.WIFBASE[$j] + ' ' }
    Show-Screen 3
    Say ($script:CA + $script:BOLD + 'Proveedor ' + $i + ' de ' + $nw + $script:N + '   ' + $script:CD + '(Esc o ← para volver)' + $script:N); Write-LbwOut ''
    $d = [string]$S.WNAME[$i]; if ($d -eq '') { $d = 'ISP' + $i }
    if (-not (Ask-Input ('S:WNAME:' + $i) 'Nombre de esta línea (como la llamas tú)' $d 'Test-IsName' 'Escribe un nombre sin comillas, $, ; ni corchetes.' 'Ej.: Claro, Altice, Starlink, LTE')) {
      if ($i -eq 1) { return 10 }; $i--; continue
    }
    if ($script:DETECTED) {
      $opts = @()
      foreach ($x in $script:IFLIST) {
        if (-not (Test-WanCandidate $x)) { continue }
        $xb = [regex]::Replace($x, '_ISP[0-9]$', '')
        if ($usedIfs.Contains(' ' + $xb + ' ')) { continue }
        $opts += ($x + '|' + $x + '|' + (Get-IfDesc $x))
      }
      $opts += '__other|Escribir otra interfaz|Por ejemplo una interfaz que aún no existe'
      $pick = ''
      foreach ($x in $script:IFLIST) { if ($S.WIFBASE[$i] -ne '' -and ([regex]::Replace($x, '_ISP[0-9]$', '') -ceq $S.WIFBASE[$i])) { $pick = $x } }
      $script:T['pick'] = $pick
      if (-not (Ask-Menu 'T:pick' ('¿En qué puerto está conectado ' + $S.WNAME[$i] + '?') 1 $opts)) { if ($i -eq 1) { return 10 }; $i--; continue }
      if ($script:T['pick'] -ceq '__other') {
        if (-not (Ask-Input ('S:WIFBASE:' + $i) 'Nombre de la interfaz' ('ether' + $i) 'Test-IsAny')) { $i--; continue }
      } else { $S.WIFBASE[$i] = $script:T['pick'] }
    } else {
      $d = [string]$S.WIFBASE[$i]; if ($d -eq '') { $d = 'ether' + $i }
      if (-not (Ask-Input ('S:WIFBASE:' + $i) ('¿En qué puerto está conectado ' + $S.WNAME[$i] + '?') $d 'Test-IsAny' 'Escribe el nombre.' 'Tal como aparece en Winbox: ether1, sfp1, lte1…')) { if ($i -eq 1) { return 10 }; $i--; continue }
    }
    # si la interfaz ya trae el sufijo de una instalacion anterior, no lo duplicamos
    $S.WIFBASE[$i] = [regex]::Replace([string]$S.WIFBASE[$i], '_ISP[0-9]$', '')
    $base = [string]$S.WIFBASE[$i]

    $script:T['t'] = [string]$S.WTYPE[$i]
    if (-not (Ask-Menu 'T:t' '¿Cómo recibe la IP esta línea?' 1 @(
      'dhcp|Automática (DHCP)|Lo normal con un módem o router del ISP',
      'pppoe|PPPoE con usuario y contraseña|Fibra o DSL conectada directo al MikroTik',
      'static|IP fija|El ISP te dio IP, máscara y gateway',
      'ptp|Interfaz que ya trae su salida (LTE, túnel, otro router)|El gateway es la propia interfaz'))) { $i--; if ($i -lt 1) { return 10 }; continue }
    $S.WTYPE[$i] = $script:T['t']

    $vl = 0; if ([string]$S.WVLAN[$i] -cmatch '^[0-9]+$') { $vl = [int]$S.WVLAN[$i] }
    if ($vl -gt 0) { $script:T['v'] = 'si' } else { $script:T['v'] = 'no' }
    if (-not (Ask-Menu 'T:v' '¿El ISP te entrega el servicio en una VLAN?' 2 @('si|Sí|Hay que crear una interfaz VLAN sobre el puerto', 'no|No|Lo más común'))) { continue }
    if ($script:T['v'] -ceq 'si') {
      $d = [string]$S.WVLAN[$i]; if ($d -eq '') { $d = '100' }
      if (-not (Ask-Input ('S:WVLAN:' + $i) 'ID de VLAN' $d 'Test-IsVlan' 'Entre 1 y 4094.')) { continue }
    } else { $S.WVLAN[$i] = '0' }

    $skip = $false
    if ($S.WTYPE[$i] -ceq 'static') {
      if (-not (Ask-Input ('S:WADDR:' + $i) 'IP y máscara que te dio el ISP' ([string]$S.WADDR[$i]) 'Test-IsCidr' 'Formato: 192.168.1.2/24')) { continue }
      if (-not (Ask-Input ('S:WGW:' + $i) 'Gateway del ISP' ([string]$S.WGW[$i]) 'Test-IsIp' 'Escribe una IP válida.')) { continue }
    } elseif ($S.WTYPE[$i] -ceq 'pppoe') {
      if (-not (Ask-Input ('S:WUSER:' + $i) 'Usuario PPPoE' ([string]$S.WUSER[$i]) 'Test-IsName' 'Sin comillas, $, ; ni corchetes.')) { continue }
      if ($script:PREFILL) { if (-not (Ask-Secret ('S:WPASS:' + $i) 'Contraseña PPPoE (vacía = conservar la que ya tiene el router)')) { continue } }
      else { if (-not (Ask-Secret ('S:WPASS:' + $i) 'Contraseña PPPoE')) { continue } }
    }

    if ($S.MODE -ceq 'lb') {
      $d = [string]$S.WSPEED[$i]; if ($d -eq '') { $d = '100' }
      if (-not (Ask-Input ('S:WSPEED:' + $i) ('¿De cuántos megas es el contrato de ' + $S.WNAME[$i] + '? (Mbps)') $d 'Test-IsNum' 'Escribe un número mayor que 0.' 'Solo la bajada. Sirve para repartir las conexiones en proporción.')) { continue }
      $S.WROLE[$i] = 'main'
    } else {
      $S.WSPEED[$i] = '100'
      if ($i -eq 1) { $S.WROLE[$i] = 'main'; Say ('  ' + $script:CD + 'Esta será la línea principal.' + $script:N) }
      else { $S.WROLE[$i] = 'backup'; Say ('  ' + $script:CD + 'Esta entra como respaldo #' + ($i - 1) + '.' + $script:N) }
    }
    $pp = $script:PROBE_POOL[$i - 1].Split('|')
    $S.WP1[$i] = $pp[0]; $S.WP2[$i] = $pp[1]
    $vl = 0; if ([string]$S.WVLAN[$i] -cmatch '^[0-9]+$') { $vl = [int]$S.WVLAN[$i] }
    if ($S.WTYPE[$i] -ceq 'pppoe') { $S.WFINAL[$i] = 'pppoe_ISP' + $i }
    elseif ($vl -gt 0) { $S.WFINAL[$i] = 'vlan' + $S.WVLAN[$i] + '_ISP' + $i }
    else { $S.WFINAL[$i] = $base + '_ISP' + $i }
    $S.WIF[$i] = $base
    Write-LbwOut ''
    Ok ($S.WNAME[$i] + ' › ' + $base + ' → ' + $script:BOLD + $S.WFINAL[$i] + $script:N + '  (probes: ' + $pp[0] + ' y ' + $pp[1] + ')')
    if ($script:TTY) { Start-Sleep -Milliseconds 400 }
    $i++
  }
  return 0
}

function Step-Split {
  Show-Screen 4
  $S = $script:S
  if ($S.MODE -ceq 'lb') {
    Show-Bars; Write-LbwOut ''
    $cw = Get-LbwWeights $S
    if ($cw.Total -gt 2) {
      Warn ('El reparto queda en ' + $cw.Total + ' partes. Con más de 2, las videollamadas y los juegos (WebRTC) pueden perder paquetes de subida, porque una misma app sale por dos IP públicas distintas.')
      if (-not (Ask-Menu 'T:RATIO' '¿Cómo reparto entonces?' 2 @(
        'exact|Exacto, según la velocidad contratada|Aprovecha mejor la línea más rápida, pero puede afectar Zoom, Teams, Discord y juegos',
        'even|Partes iguales para todas  ★ recomendado|Más estable para tiempo real. Igual sumas velocidad con varias descargas a la vez.'))) { return 10 }
      if ($script:T['RATIO'] -ceq 'even') {
        for ($i = 1; $i -le [int]$S.NWAN; $i++) { $S.WSPEED[$i] = '100' }
        Write-LbwOut ''; Show-Bars; Write-LbwOut ''
      }
    }
    if (-not (Ask-Menu 'S:CLASSIFIER' '¿Qué tan fino repartir?' 2 @(
      'src-address|Por equipo|Cada PC o celular usa siempre la misma línea. Máxima compatibilidad con bancos, videollamadas y juegos.',
      'both-addresses|Por equipo y sitio web  ★ recomendado|Cada sitio ve siempre tu misma IP, pero sitios distintos usan líneas distintas. Buen equilibrio.',
      'both-addresses-and-ports|Por conexión|Máximo reparto, pero bancos y juegos pueden cerrarte la sesión al cambiar de IP.'))) { return 10 }
  } else {
    Say ('En modo solo respaldo no hay reparto: ' + $script:BOLD + $S.WNAME[1] + $script:N + ' lleva todo el tráfico.')
    Say 'Las demás líneas entran por orden si la principal cae.'
    $S.CLASSIFIER = 'both-addresses'
    Write-LbwOut ''; Wait-Enter
  }
  return 0
}

function Step-Lan {
  Show-Screen 5
  $S = $script:S
  $lopts = @()
  if (-not (Ask-Menu 'S:ROLE' '¿Qué papel hace este MikroTik?' 1 @(
    'router|Balanceador y router de la LAN  (todo en uno)|Él hace NAT, firewall y DNS, y los equipos de la LAN cuelgan de él. Lo normal en oficina o casa.',
    'balancer|Solo balanceador, delante de otro router|Este reparte las líneas; el de abajo lleva las colas, el PPPoE y los clientes. Pensado para WISP.'))) { return 10 }
  $nw = [int]$S.NWAN
  $usedIfs = ' '
  if ($script:DETECTED) {
    for ($j = 1; $j -le $nw; $j++) { $usedIfs += $S.WIFBASE[$j] + ' ' + $S.WFINAL[$j] + ' ' }
    foreach ($x in $script:IFLIST) {
      if ($usedIfs.Contains(' ' + $x + ' ')) { continue }
      $k = Get-IfIdx $x
      if ($script:IFTYPE[$k] -ceq 'bridge' -or $script:IFADDR[$k] -ne '') { $lopts += ($x + '|' + $x + '|' + (Get-IfDesc $x)) }
    }
    $lopts += '__other|Escribir el nombre a mano|'
  }
  if ($S.ROLE -ceq 'balancer') {
    Show-Box $script:CA 'Cómo queda el montaje' @(
      ('   Internet ' + [char]0x2500 + ' (las líneas) ' + [char]0x2500 + [char]0x25B6 + ' ESTE MikroTik ' + [char]0x2500 + [char]0x25B6 + ' router de abajo ' + [char]0x2500 + [char]0x25B6 + ' clientes'),
      '', 'Este equipo: reparte las líneas y hace el único NAT del camino.',
      'El de abajo: colas simples, PPPoE y clientes. Tiene que ir en RUTEO PURO.', '',
      'Al final te genero un segundo archivo con lo que hay que aplicarle a ese router.')
    Write-LbwOut ''
    if ($script:DETECTED) {
      $script:T['lpick'] = [string]$S.LANIFS
      if (-not (Ask-Menu 'T:lpick' '¿Por qué puerto se conecta el router de abajo?' 1 $lopts)) { return 10 }
      if ($script:T['lpick'] -ceq '__other') {
        $d = [string]$S.LANIFS; if ($d -eq '') { $d = 'ether5' }
        if (-not (Ask-Input 'S:LANIFS' 'Interfaz del enlace hacia el router de abajo' $d 'Test-IsAny')) { return 10 }
      } else { $S.LANIFS = $script:T['lpick'] }
      $k = Get-IfIdx $S.LANIFS
      $defnet = ''; if ($k -ge 0) { $defnet = [string]$script:IFADDR[$k] } elseif ($script:IFADDR.Count -gt 0) { $defnet = [string]$script:IFADDR[$script:IFADDR.Count - 1] }
    } else {
      $d = [string]$S.LANIFS; if ($d -eq '') { $d = 'ether5' }
      if (-not (Ask-Input 'S:LANIFS' 'Interfaz del enlace hacia el router de abajo' $d 'Test-IsAny')) { return 10 }
      $defnet = ''
    }
    # IP del enlace: la que ya tenga el puerto o, si no tiene, una /30 libre
    if ($defnet -ne '') {
      $S.BALIP = $defnet.Split('/')[0]
      $S.LINKNET = Get-CidrNet $defnet
      $bi = ConvertTo-LbwInt $S.BALIP
      $bb = (ConvertTo-LbwInt ($S.LINKNET.Split('/')[0])) + ([long]1 -shl (32 - [int]$S.LINKNET.Substring($S.LINKNET.LastIndexOf('/') + 1))) - 1
      if (($bi + 1) -lt $bb) { $S.DOWNGW = ConvertTo-LbwIp ($bi + 1) } else { $S.DOWNGW = ConvertTo-LbwIp ($bi - 1) }
    } else {
      $S.LINKNET = Get-FreeLinkNet; $S.BALIP = Get-HostN $S.LINKNET 1; $S.DOWNGW = Get-HostN $S.LINKNET 2
    }
    if (-not (Ask-Menu 'S:LINKMODE' '¿Cómo configuro el enlace con ese router?' 1 @(
      'auto|Automático  ★ recomendado|Yo pongo las IP del enlace, el DHCP que le da la IP al router de abajo, la ruta de vuelta hacia los clientes y su archivo listo para importar. No tienes que escribir nada más.',
      'manual|Lo configuro yo|Si ya tienes IP fijas y quieres enrutar solo tus subredes exactas'))) { return 10 }
    $lmask = $S.LINKNET.Substring($S.LINKNET.LastIndexOf('/') + 1)
    if ($S.LINKMODE -ceq 'auto') {
      $S.CLIENTNETS = '10.0.0.0/8,172.16.0.0/12,192.168.0.0/16'
      $S.LANNETS = $S.CLIENTNETS
      $script:LINKHASADDR = 0; $script:LINKHASDHCP = 0
      if ($script:DETECTED) { $lifn = [string]$S.LANIFS; [void](Invoke-Run 'Mirando cómo está ese puerto…' { Test-ProbeLink $lifn }) }
      if ([int]('0' + $script:LINKHASDHCP) -gt 0) {
        $S.LINKDHCP = 'no'
        Hint ('Ese puerto ya tiene un servidor DHCP propio, así que no le monto otro: al router de abajo le pongo la IP fija ' + $S.DOWNGW + ' en su archivo.')
      } else { $S.LINKDHCP = 'si' }
      if ([int]('0' + $script:LINKHASADDR) -gt 0) { $a1 = '  (la que ya tenía)' } else { $a1 = '  (red libre en este router)' }
      if ($S.LINKDHCP -ceq 'si') { $a2 = 'se la doy por DHCP' } else { $a2 = 'IP fija en su archivo' }
      Show-Box $script:CO 'El enlace queda así (no hay que tocar nada)' @(
        ('Puerto:            ' + $S.LANIFS), ('Este MikroTik:     ' + $S.BALIP + '/' + $lmask + $a1),
        ('Router de abajo:   ' + $S.DOWNGW + '  (' + $a2 + ')'),
        'Vuelta a clientes: todo lo privado (10.x, 172.16-31.x, 192.168.x) va hacia abajo', '',
        'Si tus clientes usan IP públicas, elige «Lo configuro yo» y dime las subredes.')
      $d = [string]$S.UPIF; if ($d -eq '') { $d = 'ether1' }
      if (-not (Ask-Input 'S:UPIF' '¿Por qué puerto conecta el router de abajo hacia aquí?' $d 'Test-IsAny' 'Escribe el nombre.' 'Es el puerto DEL OTRO router. Si no estás seguro deja ether1 y lo cambias en el archivo.')) { return 10 }
    } else {
      $script:T['bcidr'] = $S.BALIP + '/' + $lmask
      while ($true) {
        if (-not (Ask-Input 'T:bcidr' 'IP de ESTE MikroTik en ese enlace (con máscara)' $script:T['bcidr'] 'Test-IsCidr' 'Formato: 10.255.255.1/30' 'Es la que el router de abajo usará como gateway')) { return 10 }
        if ($defnet -eq '' -and (Get-UsedNets).Contains(' ' + (Get-CidrNet $script:T['bcidr']) + ' ')) {
          Err ('La red ' + (Get-CidrNet $script:T['bcidr']) + ' ya está en uso en este router. Elige otra.'); continue
        }
        break
      }
      $S.BALIP = $script:T['bcidr'].Split('/')[0]; $S.LINKNET = Get-CidrNet $script:T['bcidr']
      if ((-not ($S.DOWNGW -ne '' -and (Test-IpInNets $S.DOWNGW $S.LINKNET))) -or $S.DOWNGW -ceq $S.BALIP) { $S.DOWNGW = ConvertTo-LbwIp ((ConvertTo-LbwInt $S.BALIP) + 1) }
      if (-not (Ask-Input 'S:DOWNGW' 'IP del router de abajo en ese enlace' ([string]$S.DOWNGW) 'Test-IsIp' 'Escribe una IP válida.' 'Por ahí entran las subredes de clientes')) { return 10 }
      $d = [string]$S.CLIENTNETS; if ($d -eq '') { $d = '10.50.0.0/22' }
      if (-not (Ask-Input 'S:CLIENTNETS' 'Subredes de clientes que hay detrás (separadas por coma)' $d 'Test-IsAny' 'Formato: 10.50.0.0/22' 'Incluye los pools de PPPoE si los usas')) { return 10 }
      $S.LANNETS = $S.LINKNET + ',' + $S.CLIENTNETS
      $d = [string]$S.UPIF; if ($d -eq '') { $d = 'ether1' }
      if (-not (Ask-Input 'S:UPIF' '¿Por qué puerto conecta el router de abajo hacia aquí?' $d 'Test-IsAny')) { return 10 }
    }
    $S.DNSREMOTE = 'keep'
    Warn 'El router de abajo NO debe hacer NAT: si enmascara, el balanceo por equipo deja de funcionar. Su archivo ya se lo quita.'
  } else {
    # --- Modo todo en uno: la LAN la arma LBW o se usa una que ya existe ---
    $nexist = 0
    if ($script:DETECTED) { $nexist = $lopts.Count - 1 }
    if ($script:DETECTED -and ($nexist -eq 0 -or [int]$script:AU.DHCPSRV -eq 0)) { $defm = 1 }
    elseif ($script:DETECTED) { $defm = 2 } else { $defm = 2 }
    if (-not (Ask-Menu 'S:LANMODE' '¿Cómo queda la red local (LAN)?' $defm @(
      'create|Crear la LAN: bridge, IP y servidor DHCP|Para CHR, routers sin configuración o si quieres una LAN nueva. Todo lo creado lleva la marca LBW:lan y el desinstalador lo quita.',
      'existing|Usar una LAN que ya existe|Router de fábrica (bridge 192.168.88.1 con su DHCP) o una LAN que ya armaste tú.'))) { return 10 }
    if ($S.LANMODE -ceq 'create') {
      $S.LANCREATE = 's'
      $mg = Get-MgmtIf
      $free = ''
      if ($script:DETECTED) {
        foreach ($x in $script:IFLIST) {
          $k = Get-IfIdx $x
          if ($script:IFTYPE[$k] -cne 'ether') { continue }
          $xb = [regex]::Replace($x, '_ISP[0-9]$', '')
          if ($usedIfs.Contains(' ' + $x + ' ') -or $usedIfs.Contains(' ' + $xb + ' ')) { continue }
          if ($script:IFADDR[$k] -ne '' -or $x -ceq $mg) { continue }
          if ($free -ne '') { $free += ',' }; $free += $x
        }
      }
      if ($free -eq '') { $free = 'ether3' }
      while ($true) {
        $d = [string]$S.LANPORTS; if ($d -eq '') { $d = $free }
        if (-not (Ask-Input 'S:LANPORTS' 'Puertos que forman la LAN (separados por coma)' $d 'Test-IsAny' 'Escribe al menos un puerto.' 'Se meten en un bridge nuevo llamado bridge-lan. Si alguno estaba en otro bridge, se mueve y el desinstalador lo devuelve.')) { return 10 }
        $S.LANPORTS = ([string]$S.LANPORTS).Replace(' ', '')
        if ($mg -ne '' -and (',' + $S.LANPORTS + ',').Contains(',' + $mg + ',')) {
          Show-Box $script:CE ('Ojo: por ' + $mg + ' entras tú ahora mismo') @(('Ese puerto tiene la IP ' + $script:RHOST + '. Al meterlo en bridge-lan esa IP deja de funcionar'),
            'y perderás esta conexión a mitad del import (la red de seguridad revertirá todo).', 'Lo normal es dejar fuera el puerto de gestión.')
          if (-not (Ask-Confirm 'T:gok' '¿Lo meto de todos modos?' 'n')) { return 10 }
          if ($script:T['gok'] -cne 's') { $S.LANPORTS = $free; continue }
        }
        break
      }
      $defgw = '192.168.88.1/24'; $usedn = ' '
      foreach ($a in $script:IFADDR) { if ($a -ne '') { $usedn += (Get-CidrNet $a) + ' ' } }
      foreach ($cand in '192.168.88.1/24', '192.168.50.1/24', '10.10.10.1/24', '172.20.0.1/24') {
        if (-not $usedn.Contains(' ' + (Get-CidrNet $cand) + ' ')) { $defgw = $cand; break }
      }
      while ($true) {
        $d = [string]$S.LANGW; if ($d -eq '') { $d = $defgw }
        if (-not (Ask-Input 'S:LANGW' 'IP del router en la LAN (con máscara)' $d 'Test-IsCidr' 'Formato: 192.168.88.1/24' 'Será el gateway y el DNS de los equipos de la LAN')) { return 10 }
        if ($usedn.Contains(' ' + (Get-CidrNet $S.LANGW) + ' ')) { Err ('La red ' + (Get-CidrNet $S.LANGW) + ' ya está en uso en otra interfaz del router. Elige otra.'); continue }
        $ml = [int]$S.LANGW.Substring($S.LANGW.LastIndexOf('/') + 1)
        if ($ml -lt 16 -or $ml -gt 29) { Err 'Usa una máscara entre /16 y /29.'; continue }
        break
      }
      $S.LANNETS = Get-CidrNet $S.LANGW
      $d = [string]$S.LANPOOL; if ($d -eq '') { $d = Get-CidrPool $S.LANGW }
      if (-not (Ask-Input 'S:LANPOOL' 'Rango que reparte el DHCP' $d 'Test-IsRange' 'Formato: 192.168.88.10-192.168.88.254')) { return 10 }
      $S.LANIFS = 'bridge-lan'
    } else {
      $S.LANCREATE = 'n'
      if ($script:DETECTED) {
        $script:T['lpick'] = [string]$S.LANIFS
        if (-not (Ask-Menu 'T:lpick' '¿Cuál es tu red local (LAN)?' 1 $lopts)) { return 10 }
        if ($script:T['lpick'] -ceq '__other') {
          $d = [string]$S.LANIFS; if ($d -eq '') { $d = 'bridge' }
          if (-not (Ask-Input 'S:LANIFS' 'Interfaz o interfaces de la LAN (separadas por coma)' $d 'Test-IsAny')) { return 10 }
        } else { $S.LANIFS = $script:T['lpick'] }
        $k = Get-IfIdx $S.LANIFS
        $defnet = ''
        if ($k -ge 0) { $defnet = [string]$script:IFADDR[$k] } elseif ($script:IFADDR.Count -gt 0) { $defnet = [string]$script:IFADDR[$script:IFADDR.Count - 1] }
        if ($defnet -eq '') { $defnet = '192.168.88.1/24' }
        $defnet = Get-CidrNet $defnet
      } else {
        $d = [string]$S.LANIFS; if ($d -eq '') { $d = 'bridge' }
        if (-not (Ask-Input 'S:LANIFS' 'Interfaz o interfaces de la LAN (separadas por coma)' $d 'Test-IsAny')) { return 10 }
        $defnet = '192.168.88.0/24'
      }
      $d = [string]$S.LANNETS; if ($d -eq '') { $d = $defnet }
      if (-not (Ask-Input 'S:LANNETS' 'Subred o subredes de la LAN (separadas por coma)' $d 'Test-IsAny' 'Formato: 192.168.88.0/24' 'Si tienes VLANs internas, ponlas todas: 192.168.10.0/24,192.168.20.0/24')) { return 10 }
    }
  }

  while ($true) {
    $d = [string]$S.DNS; if ($d -eq '') { $d = '1.1.1.1,8.8.8.8' }
    if (-not (Ask-Input 'S:DNS' 'Servidores DNS para el router' $d 'Test-IsAny')) { return 10 }
    $clash = ''
    foreach ($x in @(Split-List $S.DNS)) {
      for ($i = 1; $i -le $nw; $i++) { if ($x -ceq $S.WP1[$i] -or $x -ceq $S.WP2[$i]) { $clash += $x + ' ' } }
    }
    if ($clash -eq '') { break }
    Err ('No uses un probe como DNS (' + $clash + '): si ese proveedor cae te quedas sin DNS.')
  }
  if ($S.ROLE -ceq 'router') {
    if (-not (Ask-Confirm 'S:DNSREMOTE' '¿Los equipos de la LAN usan el router como DNS?' 's')) { return 10 }
  }
  return 0
}

function Step-Extras {
  Show-Screen 6
  $S = $script:S; $nw = [int]$S.NWAN
  $hasPppoe = $false
  for ($i = 1; $i -le $nw; $i++) { if ($S.WTYPE[$i] -ceq 'pppoe') { $hasPppoe = $true } }
  if ($hasPppoe) { $S.MSSCLAMP = 's' }
  else { if (-not (Ask-Confirm 'S:MSSCLAMP' '¿Ajustar el MSS de TCP (clamp)?' 's')) { return 10 } }
  if (-not (Ask-Confirm 'S:PROTECTWAN' '¿Bloquear el acceso al router desde Internet?' 's')) { return 10 }
  Hint 'Agrega reglas de firewall que descartan lo que llega por las WAN y no es respuesta a algo que tú pediste.'

  # --- Servicios del router
  if (-not (Ask-Confirm 'S:HARDEN' '¿Apagar los servicios que no hacen falta?' 's')) { return 10 }
  Hint 'Apaga telnet, ftp, www, api, api-ssl, reverse-proxy, el servidor de bandwidth-test y SMB. Deja SSH y Winbox, pero solo desde las redes de administración. El desinstalador lo devuelve todo.'
  if ($S.HARDEN -ceq 's') {
    if ($S.ROLE -ceq 'router') { $def = [string]$S.LANNETS } else { $def = [string]$S.LINKNET }
    $mg = Get-MgmtIf
    if ($mg -ne '') {
      $mgnet = Get-CidrNet ([string]$script:IFADDR[(Get-IfIdx $mg)])
      if (-not ((',' + $def + ',').Contains(',' + $mgnet + ','))) { $def += ',' + $mgnet }
    }
    if ($script:MYIP -ne '' -and -not (Test-IpInNets $script:MYIP $def)) { $def += ',' + $script:MYIP + '/32' }
    if ($def.StartsWith(',')) { $def = $def.Substring(1) }
    $tip = 'Incluye tu PC: si te dejas fuera pierdes el acceso (la red de seguridad lo revertiría). '
    if ($script:MYIP -ne '') { $tip += 'Tu PC entra desde ' + $script:MYIP + '.' }
    $d = [string]$S.MGMTNETS; if ($d -eq '') { $d = $def }
    if (-not (Ask-Input 'S:MGMTNETS' 'Redes desde donde se administra el router (SSH y Winbox)' $d 'Test-IsAny' 'Escribe al menos una red.' $tip)) { return 10 }
  }

  # --- Fijar equipos o sitios a una linea (solo con balanceo)
  if ($S.MODE -ceq 'lb') {
    if (-not (Ask-Confirm 'S:PIN' '¿Fijar equipos o sitios a una línea concreta?' 'n')) { return 10 }
    Hint 'Útil para bancos, VoIP, cámaras o un cliente que necesita IP pública fija. Si esa línea cae, el failover igual los mueve. Luego puedes añadir más con: /ip firewall address-list add list=LBW-fijar-WAN1 address=…'
    if ($S.PIN -ceq 's') {
      for ($i = 1; $i -le $nw; $i++) {
        if (-not (Ask-Input ('S:WPIN:' + $i) ('Equipos, redes o dominios que siempre salen por ' + $S.WNAME[$i] + ' (coma; vacío = ninguno)') ([string]$S.WPIN[$i]) 'Test-IsOpt' '' 'Ejemplos: 192.168.2.50, 192.168.2.128/27, bancobhd.com.do')) { return 10 }
        $S.WPIN[$i] = ([string]$S.WPIN[$i]).Replace(' ', '')
      }
    }
  } else { $S.PIN = 'n' }

  # --- Log en disco, hora y zona horaria
  if (-not (Ask-Confirm 'S:DISKLOG' '¿Guardar el log de LBW en el disco del router?' 's')) { return 10 }
  Hint 'El log normal vive en memoria y se borra al reiniciar, justo cuando más hace falta. Se guarda en el archivo lbw-log.'
  if (-not (Ask-Confirm 'S:NTPSET' '¿Poner la hora por Internet (NTP) y la zona horaria?' 's')) { return 10 }
  if ($S.NTPSET -ceq 's') {
    $d = [string]$S.TZNAME; if ($d -eq '') { $d = Get-LocalTz }
    if (-not (Ask-Input 'S:TZNAME' 'Zona horaria' $d 'Test-IsAny' 'Formato: America/Santo_Domingo' 'Con la hora bien, los eventos del failover se leen sin confusiones.')) { return 10 }
  }

  if (-not (Ask-Confirm 'S:TGENABLE' '¿Quieres avisos por Telegram cuando una línea caiga?' 'n')) { return 10 }
  if ($S.TGENABLE -ceq 's') {
    if (-not (Ask-Input 'S:TGTOKEN' 'Token del bot' ([string]$S.TGTOKEN) 'Test-IsAny' 'No puede ir vacío.' 'Lo obtienes de @BotFather')) { return 10 }
    if (-not (Ask-Input 'S:TGCHAT' 'Chat ID' ([string]$S.TGCHAT) 'Test-IsAny' 'No puede ir vacío.' 'Lo obtienes de @userinfobot')) { return 10 }
  }
  $d = [string]$S.ROLLBACK_MIN; if ($d -eq '') { $d = '10' }
  if (-not (Ask-Input 'S:ROLLBACK_MIN' 'Minutos de la red de seguridad antes de revertir sola' $d 'Test-IsNum' 'Escribe un número de minutos.' 'Si no confirmas en ese tiempo, el router deshace todo solo. Ponle más minutos si vas a probar con calma.')) { return 10 }
  return 0
}

function Step-Summary {
  while ($true) {
    Show-Screen 7
    $S = $script:S; $nw = [int]$S.NWAN
    Show-Topology; Write-LbwOut ''
    if ($S.MODE -ceq 'lb') { Show-Bars; Write-LbwOut '' }
    $tl = @()
    for ($i = 1; $i -le $nw; $i++) {
      switch -CaseSensitive ([string]$S.WTYPE[$i]) {
        'dhcp' { $td = 'DHCP' }
        'static' { $td = 'IP fija ' + $S.WADDR[$i] }
        'pppoe' { $td = 'PPPoE (' + $S.WUSER[$i] + ')' }
        'ptp' { $td = 'gateway por interfaz' }
      }
      $vl = 0; if ([string]$S.WVLAN[$i] -cmatch '^[0-9]+$') { $vl = [int]$S.WVLAN[$i] }
      if ($vl -gt 0) { $td += ' ' + [char]0x00B7 + ' VLAN ' + $S.WVLAN[$i] }
      $tl += ((Pad ([string]$S.WNAME[$i]) 12) + (Pad ($S.WIF[$i] + ' ' + [char]0x2192 + ' ' + $S.WFINAL[$i]) 30) + $td)
    }
    if ($S.MODE -ceq 'lb') { $modetxt = 'Balanceo + respaldo ' + [char]0x00B7 + ' reparto por ' + $S.CLASSIFIER } else { $modetxt = 'Solo respaldo, por orden de prioridad' }
    if ($S.ROLE -ceq 'router') { $papel = 'balanceador y router de la LAN' } else { $papel = 'solo balanceador, delante de otro router' }
    if ($S.ROLE -ceq 'router') {
      if ($S.LANCREATE -ceq 's') { $lanl = 'LAN nueva: bridge-lan (' + $S.LANPORTS + ') ' + [char]0x00B7 + ' ' + $S.LANGW + ' ' + [char]0x00B7 + ' DHCP ' + $S.LANPOOL }
      else { $lanl = 'LAN: ' + $S.LANIFS + ' ' + [char]0x2192 + ' ' + $S.LANNETS }
    } else { $lanl = 'Enlace: ' + $S.LANIFS + ' ' + [char]0x00B7 + ' este ' + $S.BALIP + ' ' + [char]0x00B7 + ' abajo ' + $S.DOWNGW + ' ' + [char]0x00B7 + ' clientes ' + $S.CLIENTNETS }
    $dnsl = 'DNS: ' + $S.DNS; if ($S.DNSREMOTE -ceq 'keep') { $dnsl += ' (el DNS del router para su propia LAN se deja como está)' }
    if ($S.HARDEN -ceq 's') { $svc = 'solo SSH y Winbox desde ' + $S.MGMTNETS } else { $svc = 'sin cambios' }
    if ($S.PIN -ceq 's') {
      $f = ''
      for ($i = 1; $i -le $nw; $i++) { if ([string]$S.WPIN[$i] -ne '') { $f += $S.WNAME[$i] + ': ' + $S.WPIN[$i] + '  ' } }
      if ($f -eq '') { $f = 'ninguno (listas vacías listas para usar)' }
    } else { $f = 'no (listas vacías listas para usar)' }
    if ($S.DISKLOG -ceq 's') { $dl = 'sí' } else { $dl = 'no' }
    if ($S.NTPSET -ceq 's') { $nt = 'NTP, ' + $S.TZNAME } else { $nt = 'sin cambios' }
    $box = @(('Modo: ' + $modetxt), ('Papel: ' + $papel), '') + $tl + @('', $lanl, $dnsl, ('Servicios: ' + $svc), ('Fijados: ' + $f),
      ('Log en disco: ' + $dl + ' ' + [char]0x00B7 + ' Hora: ' + $nt), ('Red de seguridad: ' + $S.ROLLBACK_MIN + ' minutos'))
    Show-Box $script:CA 'Tu configuración' $box
    if ($S.MODE -ceq 'lb') { Warn 'Se desactiva FastTrack (incompatible con el balanceo): sube el uso de CPU.' }
    if ($S.PROTECTWAN -ceq 's') { Hint 'Firewall: arriba se ponen las reglas que aceptan (established, LAN) y abajo las que descartan desde la WAN, para no tapar tus reglas de VPN o port forwards.' }
    if ($S.ROLE -ceq 'balancer') {
      Warn 'El router de abajo debe quedar en ruteo puro: sin NAT y sin FastTrack. Te genero su archivo aparte.'
      Hint 'Las colas simples de ese router no se tocan: clasifican por IP de cliente, no por marcas de ruteo. Sí revisa los queue tree con packet-marks en prerouting.'
    }
    Write-LbwOut ''
    if (-not (Ask-Menu 'T:GO' '¿Todo correcto?' 1 @('gen|Generar la configuración|Crea el .rsc y el desinstalador', 'back|Volver y corregir algo|Te lleva al paso anterior', 'quit|Salir sin generar|'))) { return 10 }
    switch -CaseSensitive ($script:T['GO']) {
      'gen' { return 0 }
      'back' { return 10 }
      'quit' { Info 'Cancelado.'; Exit-Lbw 0 }
    }
  }
}
