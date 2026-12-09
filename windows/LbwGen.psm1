# =====================================================================
#  LbwGen.psm1 - Generador y validador del LBW Wizard (PowerShell 5.1)
#
#  Port 1:1 de gen_rsc, gen_router2, gen_router2_remove, gen_remove,
#  gen_firewall, gen_harden, gen_disklog_ntp, build_monitor, build_status,
#  fw_top, calc_weights, gcd, derive_wans, save/load_profile y del
#  validador embebido (check-rsc.py) de lbw-wizard.sh v3.3.
#
#  Autor:     Nedual Vargas (@NEDUALV)
#  Copyright (C) 2026 Nedual Vargas
#  Repo:      https://github.com/NedualV/lbw-wizard
#  SPDX-License-Identifier: GPL-3.0-or-later
#
#  Solo ASCII; compatible con Windows PowerShell 5.1 (y PS 7).
#  Los .rsc salen con LF, UTF-8 sin BOM (Save-LbwRsc), igual que el bash.
#  NOTA: las plantillas son identicas al texto de los heredocs del bash;
#  no las "mejores": la prueba de oro compara byte a byte.
# =====================================================================

$script:LbwVersion = '3.3'
$script:LbwAuthor  = 'Nedual Vargas (@NEDUALV)'
$script:LbwRepoUrl = 'https://github.com/NedualV/lbw-wizard'

$script:LbwProbePool = @(
  '9.9.9.9|208.67.222.222',
  '149.112.112.112|208.67.220.220',
  '64.6.64.6|4.2.2.2',
  '64.6.65.6|4.2.2.1',
  '76.76.2.0|94.140.14.14',
  '76.76.10.0|94.140.15.15'
)
$script:LbwScalars = 'MODE NWAN CLASSIFIER ROLE LANMODE LANCREATE LANIFS LANNETS LANPORTS LANGW LANPOOL LINKMODE LINKNET BALIP DOWNGW CLIENTNETS UPIF LINKDHCP DNS DNSREMOTE MSSCLAMP PROTECTWAN HARDEN MGMTNETS PIN DISKLOG NTPSET TZNAME TGENABLE TGCHAT ROLLBACK_MIN'.Split(' ')
$script:LbwWanKeys = 'WNAME WIFBASE WTYPE WVLAN WADDR WGW WUSER WSPEED WPIN'.Split(' ')

# ---------------------------------------------------------------------
# Plantillas (texto de los heredocs del bash, ya sin escapes de bash).
# @@nombre@@ se sustituye con Expand-LbwT. No terminan en salto de linea.
# ---------------------------------------------------------------------
$script:T_MonLocal = @'
  :foreach a in=[/ip address find where interface="@@WFINAL@@" && !disabled] do={
    :local ad [/ip address get $a address]
    :local pf [:tostr [:pick $ad ([:find $ad "/"] + 1) [:len $ad]]]
    :local nw [:tostr [/ip address get $a network]]
    :if ($pf != "32") do={ :set nw ($nw . "/" . $pf) }
    :if ([:len [/ip firewall address-list find where list="LBW-local" && address=$nw]] = 0) do={
      :do { /ip firewall address-list add list=LBW-local address=$nw comment="LBW:local:wan@@i@@" } on-error={}
    }
  }
'@
$script:T_MonWan = @'
  :global LBWs@@i@@
  :local u@@i@@ ([:len [/ip route find where comment="LBW:WAN@@i@@:OWN" && active]] > 0)
  :if ([:typeof $LBWs@@i@@] = "nothing") do={
    :set LBWs@@i@@ $u@@i@@
    :if ($u@@i@@) do={ :log info "LBW: @@WNAME@@ (WAN@@i@@) en linea al iniciar el monitor" } else={ :log warning "LBW: @@WNAME@@ (WAN@@i@@) sin salida al iniciar el monitor" }
  } else={
    :if ($u@@i@@ != $LBWs@@i@@) do={
      :set LBWs@@i@@ $u@@i@@
      :if ($u@@i@@) do={
        :log warning "LBW: @@WNAME@@ (WAN@@i@@) EN LINEA"
        @@tgu@@
      } else={
        :log error "LBW: @@WNAME@@ (WAN@@i@@) CAIDA"
        /ip firewall connection remove [find where connection-mark="ISP@@i@@_conn"]
        @@tgd@@
      }
    }
  }
'@
$script:T_Harden = @'

# --- 8c. Servicios del router (solo SSH y Winbox, desde @@nets@@) -------
# Solo entradas estaticas: desde RouterOS 7.19 /ip service lista tambien las
# conexiones abiertas como entradas dinamicas (incluida esta sesion SSH), y esas
# no se pueden editar. En 7.24 "address" paso a llamarse "available-from";
# "address" queda de respaldo para v7 anteriores, dentro de :parse para que
# 7.24+ no avise de sintaxis vieja. Cada servicio va protegido por separado.
:do {
  :local n 0
  :foreach s in=[/ip service find] do={
    :local dyn ""
    :do { :set dyn [:tostr [/ip service get $s dynamic]] } on-error={}
    :local nm [/ip service get $s name]
    :if ($dyn != "true") do={
      :if ($nm = "telnet" || $nm = "ftp" || $nm = "www" || $nm = "api" || $nm = "api-ssl" || $nm = "reverse-proxy") do={
        :do {
          :if (![/ip service get $s disabled]) do={
            :set n ($n + 1)
            :do { /ip firewall address-list add list=LBW-restore address=("127.0.2." . $n) comment=("LBW:svc:" . $nm . ":off") } on-error={}
            /ip service set $s disabled=yes
          }
        } on-error={ :log error ("LBW fallo: apagar servicio " . $nm) }
      }
      :if ($nm = "ssh" || $nm = "winbox") do={
        :do {
          :local cur ""
          :do { :set cur [/ip service get $s available-from] } on-error={
            :do { :local g [:parse ":return [/ip service get \$sid address]"]; :set cur [$g sid=$s] } on-error={}
          }
          :local af ""
          :foreach x in=$cur do={ :if ([:len $af] > 0) do={ :set af ($af . ",") }; :set af ($af . $x) }
          :set n ($n + 1)
          :do { /ip firewall address-list add list=LBW-restore address=("127.0.2." . $n) comment=("LBW:svc:" . $nm . ":af=" . $af) } on-error={}
          :do { /ip service set $s available-from=@@nets@@ } on-error={
            :local f [:parse "/ip service set \$sid address=@@nets@@"]
            $f sid=$s
          }
        } on-error={ :log error ("LBW fallo: limitar servicio " . $nm) }
      }
    }
  }
  :do {
    :if ([/tool bandwidth-server get enabled]) do={
      :do { /ip firewall address-list add list=LBW-restore address=127.0.2.200 comment="LBW:svc:btest:on" } on-error={}
      /tool bandwidth-server set enabled=no
    }
  } on-error={ :log error "LBW fallo: apagar bandwidth-server" }
  :do {
    :local sm [:tostr [/ip smb get enabled]]
    :if ($sm != "no" && $sm != "false") do={
      :do { /ip firewall address-list add list=LBW-restore address=127.0.2.201 comment=("LBW:svc:smb:" . $sm) } on-error={}
      /ip smb set enabled=no
    }
  } on-error={ :log error "LBW fallo: apagar SMB" }
  :log warning "LBW: servicios del router endurecidos (solo SSH y Winbox desde @@nets@@)"
} on-error={ :log error "LBW fallo: endurecer servicios" }
'@
$script:T_DiskLog = @'

# --- 8d. Log de LBW en disco (sobrevive a los reinicios) -------------
:do {
  :if ([:len [/system logging action find where name="lbwdisk"]] = 0) do={
    :local f "lbw-log"
    :do { :local d [/system logging action get [find where name="disk"] disk-file-name]; :if ([:pick $d 0 6] = "flash/") do={ :set f "flash/lbw-log" } } on-error={}
    /system logging action add name=lbwdisk target=disk disk-file-name=$f disk-lines-per-file=2000 disk-file-count=2
  }
  :if ([:len [/system logging find where action="lbwdisk"]] = 0) do={
    :do { /system logging add topics=script action=lbwdisk regex="LBW" } on-error={ /system logging add topics=script action=lbwdisk }
  }
} on-error={ :log error "LBW fallo: log en disco" }
'@
$script:T_Ntp = @'

# --- 8e. Hora por NTP y zona horaria (@@TZNAME@@) -----------------------
:do { /system ntp client set enabled=yes servers=time.cloudflare.com,pool.ntp.org } on-error={ :log error "LBW fallo: NTP" }
:do { /system clock set time-zone-autodetect=no time-zone-name=@@TZNAME@@ } on-error={ :log error "LBW fallo: zona horaria @@TZNAME@@" }
'@
$script:T_StatusWan = @'
:local st@@i@@ "CAIDA   "
:if ([:len [/ip route find where comment="LBW:WAN@@i@@:OWN" && active]] > 0) do={ :set st@@i@@ "EN LINEA" }
:local gw@@i@@ "-"
:do { :set gw@@i@@ [:tostr [/ip route get [:pick [/ip route find where comment="LBW:WAN@@i@@:PROBE"] 0] gateway]] } on-error={}
:local nc@@i@@ [:len [/ip firewall connection find where connection-mark="ISP@@i@@_conn"]]
:local fj@@i@@ [:len [/ip firewall address-list find where list="LBW-fijar-WAN@@i@@"]]
:put ("WAN@@i@@  @@WNAME@@  @@WFINAL@@  " . $st@@i@@ . "  gw " . $gw@@i@@ . "  conexiones " . $nc@@i@@ . "  fijados " . $fj@@i@@)
'@
$script:T_Head = @'
# =====================================================================
# LBW Multi-WAN - generado por lbw-wizard.sh v@@VERSION@@ el @@DATE@@
# LBW Wizard (c) 2026 @@AUTHOR_ASCII@@ - GPL-3.0-or-later
# @@REPO_URL@@
#
# Aplicar:    /import file-name=@@OUTNAME@@ verbose=yes
# Revertir:   /import file-name=lbw-remove.rsc
# Modo: @@MODE@@ | WANs: @@NWAN@@ | reparto: @@CLASSIFIER@@
# =====================================================================
:log warning "LBW: aplicando configuracion multi-WAN"

# --- 0. Limpieza de una instalacion LBW previa -----------------------
:do { /system scheduler remove [find where comment~"^LBW"] } on-error={}
:do { /system script remove [find where comment~"^LBW"] } on-error={}
:do { /ip firewall mangle remove [find where comment~"^LBW"] } on-error={}
:do { /ip firewall nat remove [find where comment~"^LBW"] } on-error={}
:do { /ip firewall filter remove [find where comment~"^LBW"] } on-error={}
:do { /ip firewall address-list remove [find where comment~"^LBW:(local|fijar)"] } on-error={}
:do { /ip route remove [find where comment~"^LBW"] } on-error={}
:do { /routing rule remove [find where comment~"^LBW"] } on-error={}
:do { /routing table remove [find where comment~"^LBW"] } on-error={}

# --- 1. FastTrack fuera (es incompatible con el marcado) -------------
:do {
  :foreach r in=[/ip firewall filter find where action=fasttrack-connection && !disabled] do={
    :local c [/ip firewall filter get $r comment]
    /ip firewall filter set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: fasttrack" }
# Las rutas por defecto y el NAT viejos se apartan AL FINAL (seccion 10),
# para que el router nunca se quede sin salida si algo falla a mitad.

# --- 2. Interfaces: renombrado con sufijo _ISPx y listas -------------
:if ([:len [/interface list find where name="LBW-WAN"]] = 0) do={ /interface list add name=LBW-WAN comment="LBW" }
:if ([:len [/interface list find where name="LBW-LAN"]] = 0) do={ /interface list add name=LBW-LAN comment="LBW" }
/interface list member remove [find where comment~"^LBW"]
'@
$script:T_WanBridge = @'
:do {
  :foreach b in=[/interface bridge port find where interface="@@base@@"] do={
    :local br [/interface bridge port get $b bridge]
    :do { /ip firewall address-list add list=LBW-restore address=127.0.0.@@i@@ comment=("LBW:restore:br=" . $br . ":if=@@base@@") } on-error={}
    /interface bridge port remove $b
    :log warning ("LBW: @@base@@ sacado del bridge " . $br . " para usarlo como WAN@@i@@")
  }
} on-error={ :log error "LBW fallo: sacar @@base@@ del bridge" }
'@
$script:T_WanVlan = @'
:if ([:len [/interface vlan find where name="@@parent@@"]] = 0) do={
  /interface vlan add name="@@parent@@" vlan-id=@@WVLAN@@ interface="@@base@@" comment="LBW:WAN@@i@@:vlan"
} else={ /interface vlan set [find where name="@@parent@@"] vlan-id=@@WVLAN@@ interface="@@base@@" comment="LBW:WAN@@i@@:vlan" }
'@
$script:T_WanPppoe = @'
:if ([:len [/interface pppoe-client find where name="@@fin@@"]] = 0) do={
  /interface pppoe-client add name="@@fin@@" interface="@@parent@@" user="@@WUSER@@" password="@@WPASS@@" \
    add-default-route=no use-peer-dns=no disabled=no comment="LBW:WAN@@i@@:pppoe"
} else={ /interface pppoe-client set [find where name="@@fin@@"] interface="@@parent@@" user="@@WUSER@@"@@PASSSET@@ add-default-route=no use-peer-dns=no disabled=no comment="LBW:WAN@@i@@:pppoe" }
'@
$script:T_WanRename = @'
:do {
  :if ([:len [/interface find where name="@@fin@@"]] = 0) do={
    :if ([:len [/interface find where name="@@base@@"]] > 0) do={
      /interface set [find where name="@@base@@"] name="@@fin@@" comment="LBW:WAN@@i@@:was=@@base@@"
    }
  } else={ /interface set [find where name="@@fin@@"] comment="LBW:WAN@@i@@:was=@@base@@" }
} on-error={ :log error "LBW fallo: renombrar @@base@@" }
'@
$script:T_WanLists = @'
:if ([:len [/interface list find where name="LBW-WAN@@i@@"]] = 0) do={ /interface list add name=LBW-WAN@@i@@ comment="LBW:WAN@@i@@" }
# Si existe la lista WAN de la config de fabrica, metemos ahi tambien esta linea
:if ([:len [/interface list find where name="WAN"]] > 0) do={
  :do { /interface list member add list=WAN interface="@@fin@@" comment="LBW:compat:WAN@@i@@" } on-error={}
}
:do { /interface list member add list=LBW-WAN@@i@@ interface="@@fin@@" comment="LBW:WAN@@i@@" } on-error={}
:do { /interface list member add list=LBW-WAN interface="@@fin@@" comment="LBW:WAN@@i@@" } on-error={}
'@
$script:T_WanStatic = @'
:if ([:len [/ip address find where address="@@WADDR@@" && interface="@@fin@@"]] = 0) do={
  /ip address add address=@@WADDR@@ interface="@@fin@@" comment="LBW:WAN@@i@@"
}
'@
$script:T_WanDhcp = @'
:do {
  /ip dhcp-client add interface="@@fin@@" add-default-route=no use-peer-dns=no use-peer-ntp=no comment="LBW:NEW:WAN@@i@@" script=":if (\$bound=1) do={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] gateway=\$\"gateway-address\" disabled=no} else={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] disabled=yes}; /ip/firewall/connection/remove [/ip/firewall/connection/find where connection-mark=\"ISP@@i@@_conn\"]"
} on-error={
  :log warning "LBW: ya habia un DHCP client para WAN@@i@@; lo reutilizo"
  :foreach c in=[/ip dhcp-client find where !disabled] do={
    :local ifn [/ip dhcp-client get $c interface]
    :if ([:tostr $ifn] = "@@fin@@") do={ /ip dhcp-client set $c add-default-route=no use-peer-dns=no use-peer-ntp=no comment="LBW:WAN@@i@@:adr=yes,dns=yes,ntp=yes" script=":if (\$bound=1) do={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] gateway=\$\"gateway-address\" disabled=no} else={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] disabled=yes}; /ip/firewall/connection/remove [/ip/firewall/connection/find where connection-mark=\"ISP@@i@@_conn\"]" }
    :if ([:tostr $ifn] = "@@base@@") do={ /ip dhcp-client set $c add-default-route=no use-peer-dns=no use-peer-ntp=no comment="LBW:WAN@@i@@:adr=yes,dns=yes,ntp=yes" script=":if (\$bound=1) do={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] gateway=\$\"gateway-address\" disabled=no} else={/ip/route/set [/ip/route/find where comment=\"LBW:WAN@@i@@:PROBE\"] disabled=yes}; /ip/firewall/connection/remove [/ip/firewall/connection/find where connection-mark=\"ISP@@i@@_conn\"]" }
  }
}
'@
$script:T_Sec3 = @'

# --- 3. Red local ----------------------------------------------------
'@
$script:T_LanPort = @'
:do {
  :foreach b in=[/interface bridge port find where interface="@@p@@"] do={
    :local br [:tostr [/interface bridge port get $b bridge]]
    :if ($br != "bridge-lan") do={
      :do { /ip firewall address-list add list=LBW-restore address=127.0.1.@@n@@ comment=("LBW:restore:br=" . $br . ":if=@@p@@") } on-error={}
      /interface bridge port remove $b
      :log warning ("LBW: @@p@@ sacado del bridge " . $br . " para la LAN nueva")
    }
  }
  :if ([:len [/interface bridge port find where interface="@@p@@"]] = 0) do={
    /interface bridge port add bridge=bridge-lan interface="@@p@@" comment="LBW:lan"
  }
} on-error={ :log error "LBW fallo: @@p@@ a bridge-lan" }
'@
$script:T_LinkDhcp = @'
:if ([:len [/ip dhcp-server find where name="LBW-link"]] = 0) do={
  :do { /ip pool add name=LBW-link ranges=@@DOWNGW@@-@@DOWNGW@@ comment="LBW:link" } on-error={ :log error "LBW fallo: pool del enlace" }
  :do { /ip dhcp-server add name=LBW-link interface="@@LANIFS@@" address-pool=LBW-link lease-time=1h disabled=no comment="LBW:link" } on-error={ :log error "LBW fallo: dhcp del enlace" }
}
# Sin esta red el router de abajo recibe IP pero NO gateway ni DNS
:if ([:len [/ip dhcp-server network find where address="@@LINKNET@@"]] = 0) do={
  :do { /ip dhcp-server network add address=@@LINKNET@@ gateway=@@BALIP@@ dns-server=@@DNS@@ comment="LBW:link" } on-error={ :log error "LBW fallo: red DHCP del enlace" }
} else={
  :log error "LBW: ya existe una red DHCP @@LINKNET@@ que no es de LBW; el router de abajo puede quedarse sin gateway. Revisa IP > DHCP Server > Networks"
}
'@
$script:T_DnsSec4 = @'
@@DNSLINES@@

# --- 4. Tablas de ruteo ----------------------------------------------
'@
$script:T_Sec5 = @'

# --- 5. Rutas: probes por interfaz y rutas recursivas ----------------
'@
$script:T_Sec6 = @'

# --- 6. Marcado de trafico -------------------------------------------
:do { /ip firewall mangle add chain=prerouting action=accept in-interface-list=LBW-LAN dst-address-list=LBW-local comment="LBW:local:skip" } on-error={ :log error "LBW fallo: skip local" }
'@
$script:T_Sec7 = @'

# --- 7. NAT (se agrega ANTES de apartar el viejo) --------------------
:do { /ip firewall nat add chain=srcnat action=masquerade out-interface-list=LBW-WAN ipsec-policy=out,none comment="LBW:NAT" } on-error={ :log error "LBW fallo: NAT" }
'@
$script:T_Boot8b = @'
:do {
  :local gw ""
  :foreach c in=[/ip dhcp-client find where !disabled] do={
    :local ifn [/ip dhcp-client get $c interface]
    :if ([:tostr $ifn] = "@@WFINAL@@") do={ :set gw [/ip dhcp-client get $c gateway] }
  }
  :if ([:len $gw] > 0) do={
    /ip route set [/ip route find where comment="LBW:WAN@@i@@:PROBE"] gateway=$gw disabled=no
    :log warning ("LBW: WAN@@i@@ gateway " . $gw)
  } else={ :log warning "LBW: WAN@@i@@ aun sin lease DHCP; las rutas se activan cuando llegue" }
} on-error={ :log error "LBW fallo: arranque WAN@@i@@" }
'@
$script:T_Tail = @'

# --- 9. Monitor de lineas --------------------------------------------

:do {
  /system script add name=lbw-monitor comment="LBW: monitor de WANs - LBW Wizard por @@AUTHOR_ASCII@@" source={
@@MONITOR@@
  }
} on-error={ :log error "LBW fallo: script monitor" }
:do {
  /system script add name=lbw-status comment="LBW: estado - /system script run lbw-status" source={
@@STATUS@@
  }
} on-error={ :log error "LBW fallo: script de estado" }
:do { /system scheduler add name=lbw-monitor interval=10s comment="LBW: monitor" on-event="/system script run lbw-monitor" } on-error={ :log error "LBW fallo: scheduler monitor" }

# --- 10. Ahora si: apartar lo viejo que estorba ----------------------
:do {
  :foreach r in=[/ip route find where dst-address="0.0.0.0/0" && static && !disabled && !(comment~"^LBW")] do={
    :local c [/ip route get $r comment]
    /ip route set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: apartar rutas viejas" }
:do {
  :foreach r in=[/ip firewall nat find where action=masquerade && !disabled && !(comment~"^LBW")] do={
    :local c [/ip firewall nat get $r comment]
    /ip firewall nat set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: apartar NAT viejo" }
# DHCP clients que NO son WAN de LBW (p. ej. la gestion de un CHR) pero
# instalan ruta por defecto: quedan de ultimo recurso con distancia 200.
:do {
  :foreach c in=[/ip dhcp-client find where !disabled] do={
    :local ifn [:tostr [/ip dhcp-client get $c interface]]
    :local adr [:tostr [/ip dhcp-client get $c add-default-route]]
    :local cm [:tostr [/ip dhcp-client get $c comment]]
    :if ($adr != "no" && $adr != "false" && !($cm~"^LBW") && !($cm~"^PRE-LBW-DIST:")) do={
      :if ([:len [/interface list member find where list="LBW-WAN" && interface=$ifn]] = 0) do={
        :local d [:tostr [/ip dhcp-client get $c default-route-distance]]
        :if ([:len $d] = 0) do={ :set d "1" }
        /ip dhcp-client set $c default-route-distance=200 comment=("PRE-LBW-DIST:" . $d . ":" . $cm)
        :log warning ("LBW: ruta por defecto del DHCP de " . $ifn . " pasa a distancia 200 (era " . $d . ")")
      }
    }
  }
} on-error={ :log error "LBW fallo: distancia de otros DHCP client" }

# --- 11. Resumen de lo que quedo instalado ---------------------------
:do {
  :local nrt [:len [/ip route find where comment~"^LBW"]]
  :local nmg [:len [/ip firewall mangle find where comment~"^LBW"]]
  :local nnt [:len [/ip firewall nat find where comment~"^LBW"]]
  :local ntb [:len [/routing table find where comment~"^LBW"]]
  :log warning ("LBW: instalado -> rutas=" . $nrt . " mangle=" . $nmg . " nat=" . $nnt . " tablas=" . $ntb)
  :put ("LBW-SUMMARY|" . $nrt . "|" . $nmg . "|" . $nnt . "|" . $ntb)
  :if ($nnt = 0) do={
    :log error "LBW: no se creo el NAT. Reactivando el NAT anterior para no dejar la red sin salida."
    :foreach r in=[/ip firewall nat find where comment~"^PRE-LBW:"] do={
      :local c [/ip firewall nat get $r comment]
      :do { /ip firewall nat set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
    }
  }
} on-error={ :log error "LBW fallo: resumen" }
:put "LBW: listo. Si usaste la red de seguridad, confirma en el asistente o ejecuta:"
:put "  /system scheduler remove [find where comment=\"ROLLBACK-LBW\"]"
'@
$script:T_R2Head = @'
# =====================================================================
# Router de ABAJO (colas / PPPoE / clientes) - generado por lbw-wizard.sh v@@VERSION@@
# LBW Wizard (c) 2026 @@AUTHOR_ASCII@@ - GPL-3.0-or-later - @@REPO_URL@@
#
# Aplicar EN EL ROUTER DE ABAJO:  /import file-name=lbw-router2.rsc verbose=yes
# Revertir:                       /import file-name=lbw-router2-remove.rsc verbose=yes
#
# Este router NO debe hacer NAT: el unico NAT del camino es el del balanceador.
# Si enmascara, todas las conexiones llegan arriba con una sola IP de origen
# y el reparto por equipo deja de funcionar.
#
# Enlace: este router = @@DOWNGW@@/@@LINKMASK@@ en @@UPIF@@, balanceador = @@BALIP@@
# Si el puerto hacia el balanceador NO es @@UPIF@@, reemplaza "@@UPIF@@" en todo este archivo.
# =====================================================================
:log warning "LBW: preparando router de abajo (ruteo puro)"

# 1. Apartar cualquier otra salida a Internet (todo se marca PRE-LBW y el
#    desinstalador lo devuelve): rutas por defecto fijas, y DHCP/PPPoE client
#    que instalen su propia ruta por defecto.
:do {
  :foreach r in=[/ip route find where dst-address="0.0.0.0/0" && static && !disabled && !(comment~"^LBW")] do={
    :local c [:tostr [/ip route get $r comment]]
    /ip route set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: apartar rutas por defecto" }
:do {
  :foreach c in=[/ip dhcp-client find] do={
    :local ifn [:tostr [/ip dhcp-client get $c interface]]
    :local adr [:tostr [/ip dhcp-client get $c add-default-route]]
    :local cm [:tostr [/ip dhcp-client get $c comment]]
    :if ($ifn != "@@UPIF@@" && $adr != "no" && $adr != "false" && !($cm~"LBW")) do={
      /ip dhcp-client set $c add-default-route=no comment=("PRE-LBW-ADR:" . $cm)
      :log warning ("LBW: DHCP client de " . $ifn . " ya no instala ruta por defecto")
    }
  }
} on-error={ :log error "LBW fallo: apartar otros DHCP client" }
:do {
  :foreach c in=[/interface pppoe-client find where add-default-route=yes] do={
    :local cm [:tostr [/interface pppoe-client get $c comment]]
    /interface pppoe-client set $c add-default-route=no comment=("PRE-LBW-ADR:" . $cm)
  }
} on-error={}

# 2. Salida por el balanceador
'@
$script:T_R2Dhcp = @'
:do {
  :local done false
  :foreach c in=[/ip dhcp-client find] do={
    :if ([:tostr [/ip dhcp-client get $c interface]] = "@@UPIF@@") do={
      :local cm [:tostr [/ip dhcp-client get $c comment]]
      :if (!($cm~"^LBW")) do={ :set cm ("LBW:uplink-prev:" . $cm) }
      /ip dhcp-client set $c add-default-route=yes use-peer-dns=yes disabled=no comment=$cm
      :set done true
    }
  }
  :if (!$done) do={ /ip dhcp-client add interface="@@UPIF@@" add-default-route=yes use-peer-dns=yes disabled=no comment="LBW:uplink" }
} on-error={ :log error "LBW fallo: dhcp-client hacia el balanceador" }
# El balanceador le entrega @@DOWNGW@@, la ruta por defecto hacia @@BALIP@@ y el DNS.
'@
$script:T_R2Static = @'
:do { /ip address add address=@@DOWNGW@@/@@LINKMASK@@ interface="@@UPIF@@" comment="LBW:uplink" } on-error={ :log warning "LBW: @@DOWNGW@@ ya estaba puesta" }
:do { /ip route add dst-address=0.0.0.0/0 gateway=@@BALIP@@ comment="LBW:uplink al balanceador" } on-error={ :log error "LBW fallo: ruta por defecto" }
:do { /ip dns set servers=@@DNS@@ } on-error={}
'@
$script:T_R2Tail = @'

# 3. Fuera NAT: el balanceador es quien enmascara
:do {
  :foreach r in=[/ip firewall nat find where action=masquerade && !disabled] do={
    :local c [:tostr [/ip firewall nat get $r comment]]
    /ip firewall nat set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: apartar NAT" }

# 4. FastTrack fuera: se salta las colas y el conteo de trafico
:do {
  :foreach r in=[/ip firewall filter find where action=fasttrack-connection && !disabled] do={
    :local c [:tostr [/ip firewall filter get $r comment]]
    /ip firewall filter set $r disabled=yes comment=("PRE-LBW:" . $c)
  }
} on-error={ :log error "LBW fallo: fasttrack" }

:log warning "LBW: router de abajo listo. Las colas simples siguen funcionando igual."
:put "Listo. Comprueba: /ip dhcp-client print  /ip route print where dst-address=0.0.0.0/0  /queue simple print stats"
'@
$script:T_R2Remove = @'
# Uso EN EL ROUTER DE ABAJO: /import file-name=lbw-router2-remove.rsc verbose=yes
:log warning "LBW: revirtiendo router de abajo"

# 1. Lo que LBW agrego hacia el balanceador
:do { /ip dhcp-client remove [find where comment="LBW:uplink"] } on-error={}
:do { /ip route remove [find where comment~"^LBW:uplink"] } on-error={}
:do { /ip address remove [find where comment="LBW:uplink"] } on-error={}
:foreach c in=[/ip dhcp-client find where comment~"^LBW:uplink-prev:"] do={
  :local cm [/ip dhcp-client get $c comment]
  :do { /ip dhcp-client set $c comment=[:tostr [:pick $cm 16 [:len $cm]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}

# 2. Devolver las otras salidas que se apartaron
:foreach c in=[/ip dhcp-client find where comment~"^PRE-LBW-ADR:"] do={
  :local cm [/ip dhcp-client get $c comment]
  :do { /ip dhcp-client set $c add-default-route=yes comment=[:tostr [:pick $cm 12 [:len $cm]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}
:do {
  :foreach c in=[/interface pppoe-client find where comment~"^PRE-LBW-ADR:"] do={
    :local cm [/interface pppoe-client get $c comment]
    :do { /interface pppoe-client set $c add-default-route=yes comment=[:tostr [:pick $cm 12 [:len $cm]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
  }
} on-error={}
:foreach r in=[/ip route find where comment~"^PRE-LBW:"] do={
  :local c [/ip route get $r comment]
  :do { /ip route set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}

# 3. NAT y FastTrack de vuelta
:foreach r in=[/ip firewall nat find where comment~"^PRE-LBW:"] do={
  :local c [/ip firewall nat get $r comment]
  :do { /ip firewall nat set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}
:foreach r in=[/ip firewall filter find where comment~"^PRE-LBW:"] do={
  :local c [/ip firewall filter get $r comment]
  :do { /ip firewall filter set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}

:log warning "LBW: router de abajo revertido"
:put "LBW: router de abajo revertido."
'@
$script:T_RemoveHead = @'
# LBW - desinstalador
'@
$script:T_Remove = @'
# Uso: /import file-name=lbw-remove.rsc verbose=yes
:log warning "LBW: iniciando desinstalacion"

# 1. Red de seguridad, monitor y tareas
:do { /system scheduler remove [find where comment~"LBW"] } on-error={ :log error "LBW-remove: scheduler" }
:do { /system script remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: script" }
:do { /tool netwatch remove [find where comment~"^LBW"] } on-error={}

# 2. Firewall
:do { /ip firewall mangle remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: mangle" }
:do { /ip firewall raw remove [find where comment~"^LBW"] } on-error={}
:do { /ip firewall nat remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: nat" }
:do { /ip firewall filter remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: filter" }
:do { /ip firewall address-list remove [find where comment~"^LBW:(local|fijar)"] } on-error={}

# 3. Rutas y reglas antes que las tablas
:do { /ip route remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: rutas" }
:do { /routing rule remove [find where comment~"^LBW"] } on-error={}
:do { /routing table remove [find where comment~"^LBW"] } on-error={ :log error "LBW-remove: tabla en uso" }

# 3b. Enlace con el router de abajo (si lo creo LBW)
:do { /ip dhcp-server remove [find where comment~"^LBW:(link|lan)"] } on-error={}
:do { /ip dhcp-server network remove [find where comment~"^LBW:(link|lan)"] } on-error={}
:do { /ip pool remove [find where comment~"^LBW:(link|lan)"] } on-error={}
:do { /ip address remove [find where comment~"^LBW:(link|lan)"] } on-error={}

# 3c. LAN creada por LBW (bridge-lan): se quita antes de devolver los puertos
:do { /interface bridge port remove [find where comment~"^LBW:lan"] } on-error={}
:do { /interface bridge remove [find where comment~"^LBW:lan"] } on-error={}

# 3d. DHCP clients ajenos a los que LBW subio la distancia de su ruta
:foreach c in=[/ip dhcp-client find where comment~"^PRE-LBW-DIST:"] do={
  :local cm [/ip dhcp-client get $c comment]
  :local p [:find $cm ":" 13]
  :local d [:tostr [:pick $cm 13 $p]]
  :local rest [:tostr [:pick $cm ($p + 1) [:len $cm]]]
  :do { /ip dhcp-client set $c default-route-distance=[:tonum $d] comment=$rest } on-error={ /ip dhcp-client set $c comment=$rest }
}

# 4. DHCP clients: borrar los creados por LBW, restaurar los que ya existian
:foreach d in=[/ip dhcp-client find where comment~"^LBW"] do={
  :local c [/ip dhcp-client get $d comment]
  :if ($c~"^LBW:NEW") do={
    /ip dhcp-client remove $d
  } else={
    :local adr "yes"
    :if ($c~"adr=no") do={ :set adr "no" }
    :if ($c~"adr=false") do={ :set adr "no" }
    :if ($c~"adr=special-classless") do={ :set adr "special-classless" }
    /ip dhcp-client set $d add-default-route=$adr script="" comment=""
    :if ($c~"dns=no") do={ /ip dhcp-client set $d use-peer-dns=no } else={ /ip dhcp-client set $d use-peer-dns=yes }
    :if ($c~"ntp=no") do={ /ip dhcp-client set $d use-peer-ntp=no } else={ /ip dhcp-client set $d use-peer-ntp=yes }
  }
}

# 5. Interfaces: devolver el nombre original y borrar las creadas por LBW
:do { /interface pppoe-client remove [find where comment~"^LBW"] } on-error={}
:do { /interface vlan remove [find where comment~"^LBW"] } on-error={}
:foreach f in=[/interface find where comment~"^LBW:WAN.*:was="] do={
  :local c [/interface get $f comment]
  :local p ([:find $c "was="] + 4)
  :local orig [:tostr [:pick $c $p [:len $c]]]
  :if ([:len [/interface find where name=$orig]] = 0) do={
    /interface set $f name=$orig comment=""
  } else={ /interface set $f comment="" }
}
:do { /interface list member remove [find where comment~"^LBW"] } on-error={}
:do { /interface list remove [find where comment~"^LBW"] } on-error={}

# 5b. Devolver al bridge los puertos que LBW saco para usarlos como WAN
:foreach a in=[/ip firewall address-list find where comment~"^LBW:restore:br="] do={
  :local c [/ip firewall address-list get $a comment]
  :local p1 ([:find $c "br="] + 3)
  :local p2 [:find $c ":if="]
  :local br [:pick $c $p1 $p2]
  :local ifn [:tostr [:pick $c ($p2 + 4) [:len $c]]]
  :if ([:len [/interface bridge port find where interface=$ifn]] = 0) do={
    :do { /interface bridge port add bridge=$br interface=$ifn; :log warning ("LBW: " . $ifn . " devuelto al bridge " . $br) } on-error={}
  }
}
:do { /ip firewall address-list remove [find where comment~"^LBW:restore"] } on-error={}

# 6. Reactivar lo que se aparto (PRE-LBW:comentario original)
:foreach r in=[/ip route find where comment~"^PRE-LBW:"] do={
  :local c [/ip route get $r comment]
  :do { /ip route set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}
:foreach r in=[/ip firewall filter find where comment~"^PRE-LBW:"] do={
  :local c [/ip firewall filter get $r comment]
  :do { /ip firewall filter set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}
:foreach r in=[/ip firewall nat find where comment~"^PRE-LBW:"] do={
  :local c [/ip firewall nat get $r comment]
  :do { /ip firewall nat set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}
:foreach r in=[/ip firewall mangle find where comment~"^PRE-LBW:"] do={
  :local c [/ip firewall mangle get $r comment]
  :do { /ip firewall mangle set $r disabled=no comment=[:tostr [:pick $c 8 [:len $c]]] } on-error={ :log error "LBW: no pude restaurar una entrada PRE-LBW" }
}

# 6b. Servicios del router como estaban antes de LBW
#     Solo entradas estaticas: desde RouterOS 7.19 /ip service lista tambien las
#     conexiones abiertas como entradas dinamicas con el mismo nombre (ssh,
#     winbox...), y esas no se pueden editar.
:foreach a in=[/ip firewall address-list find where comment~"^LBW:svc:"] do={
  :local c [/ip firewall address-list get $a comment]
  :local r [:tostr [:pick $c 8 [:len $c]]]
  :local p [:find $r ":"]
  :local nm [:pick $r 0 $p]
  :local v [:tostr [:pick $r ($p + 1) [:len $r]]]
  :if ($nm = "btest") do={ :do { /tool bandwidth-server set enabled=yes } on-error={} }
  :if ($nm = "smb") do={ :do { /ip smb set enabled=$v } on-error={} }
  :if ($nm != "btest" && $nm != "smb") do={
    :foreach s in=[/ip service find] do={
      :local dyn ""
      :do { :set dyn [:tostr [/ip service get $s dynamic]] } on-error={}
      :if ($dyn != "true" && [/ip service get $s name] = $nm) do={
        :if ($v = "off") do={ :do { /ip service set $s disabled=no } on-error={} }
        :if ([:pick $v 0 3] = "af=") do={
          :local af [:tostr [:pick $v 3 [:len $v]]]
          # Dentro de :parse: en RouterOS < 7.24 "available-from" no existe y, escrito directo,
          # el script entero falla al importarse. Ahi la propiedad se llama "address".
          :do { :local f [:parse "/ip service set \$sid available-from=\$val"]; $f sid=$s val=$af } on-error={
            :do { :local f [:parse "/ip service set \$sid address=\$val"]; $f sid=$s val=$af } on-error={}
          }
        }
      }
    }
  }
}
:do { /ip firewall address-list remove [find where comment~"^LBW:svc:"] } on-error={}

# 6c. Log en disco de LBW (los archivos lbw-log se conservan como historial)
:do { /system logging remove [find where action="lbwdisk"] } on-error={}
:do { /system logging action remove [find where name="lbwdisk"] } on-error={}

# 6d. Configuracion guardada por el asistente (la copia de tu PC se conserva)
:do { /file remove [find where name~"lbw-perfil.conf"] } on-error={}

# 7. Variables globales del monitor
:do { /system script environment remove [find where name~"^LBW"] } on-error={}

:log warning "LBW: configuracion multi-WAN eliminada"
:put "LBW: eliminado. Revisa IP > DNS y IP > DHCP Client si los habias personalizado."
'@

# ---------------------------------------------------------------------
# Auxiliares
# ---------------------------------------------------------------------
function Expand-LbwT {
  param([string]$T, [hashtable]$V)
  $T = $T.Replace("`r`n", "`n")
  $ev = [System.Text.RegularExpressions.MatchEvaluator]{
    param($m)
    $k = $m.Groups[1].Value
    if (-not $V.ContainsKey($k)) { throw "LbwGen: falta el valor '$k' para la plantilla" }
    [string]$V[$k]
  }
  [regex]::Replace($T, '@@([A-Za-z0-9_]+)@@', $ev)
}
function Ln  { param($o, [string]$s) [void]$o.Append($s).Append("`n") }
function Tx  { param($o, [string]$t, [hashtable]$v) [void]$o.Append((Expand-LbwT $t $v)).Append("`n") }
# W: envuelve un comando para que un fallo NO aborte el import completo
function Wl  {
  param($o, [string]$cmd, [string]$label)
  if ([string]::IsNullOrEmpty($label)) { $label = 'paso' }
  [void]$o.Append(':do { ' + $cmd + ' } on-error={ :log error "LBW fallo: ' + $label + '" }').Append("`n")
}
function Wx  { param($o, [string]$cmd, [string]$label, [hashtable]$v) Wl $o (Expand-LbwT $cmd $v) (Expand-LbwT $label $v) }
function Split-LbwList {   # IFS=',' read -ra
  param([string]$s)
  if ([string]::IsNullOrEmpty($s)) { return }
  $a = $s.Split(',')
  $n = $a.Count
  if ($a[$n - 1] -ceq '') { $n-- }
  for ($j = 0; $j -lt $n; $j++) { $a[$j] }
}
function Get-LbwMask { param([string]$s) $p = $s.LastIndexOf('/'); if ($p -ge 0) { $s.Substring($p + 1) } else { $s } }   # ${V##*/}
function ConvertTo-LbwUrlEnc {
  param([string]$s)
  $s = $s.Replace('%', '%25').Replace(' ', '%20').Replace(':', '%3A').Replace('&', '%26')
  $s
}
function New-Sb { New-Object System.Text.StringBuilder }

function Get-LbwGcd {
  param([long]$a, [long]$b)
  while ($b -ne 0) { $t = $b; $b = $a % $b; $a = $t }
  $a
}

# calc_weights: devuelve @{ Weight = int[] (1..N); Total = int }
function Get-LbwWeights {
  param($S)
  $n = [int]$S.NWAN
  $w = New-Object 'long[]' ($n + 1)
  $min = 999999
  for ($i = 1; $i -le $n; $i++) { if ([long]$S.WSPEED[$i] -lt $min) { $min = [long]$S.WSPEED[$i] } }
  for ($i = 1; $i -le $n; $i++) {
    $w[$i] = [long][math]::Floor(([long]$S.WSPEED[$i] + [math]::Floor($min / 2)) / $min)
    if ($w[$i] -lt 1) { $w[$i] = 1 }
  }
  $g = $w[1]
  for ($i = 2; $i -le $n; $i++) { $g = Get-LbwGcd $g $w[$i] }
  if ($g -lt 1) { $g = 1 }
  for ($i = 1; $i -le $n; $i++) { $w[$i] = [long][math]::Floor($w[$i] / $g) }
  $sum = 0; for ($i = 1; $i -le $n; $i++) { $sum += $w[$i] }
  while ($sum -gt 10) {
    for ($i = 1; $i -le $n; $i++) { if ($w[$i] -gt 1) { $w[$i] = $w[$i] - 1 } }
    $sum = 0; for ($i = 1; $i -le $n; $i++) { $sum += $w[$i] }
  }
  @{ Weight = $w; Total = $sum }
}

# ---------------------------------------------------------------------
# Perfil (save_profile / load_profile / apply_profile / derive_wans)
# ---------------------------------------------------------------------
$script:BadCh = '[\]\["\\$`;{}]'      # BADCH del bash: ][ " \ $ ` ; { }

function Test-LbwIsIp    { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}$' }
function Test-LbwIsCidr  { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' }
function Test-LbwIsRange { param([string]$v) $v -cmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}-([0-9]{1,3}\.){3}[0-9]{1,3}$' }
function Test-LbwIsNum   { param([string]$v) ($v -cmatch '^[0-9]+$') -and ([decimal]$v -gt 0) }

# prof_ok: $true si el valor es aceptable para esa clave
function Test-LbwProfValue {
  param([string]$k, [string]$v)
  switch -CaseSensitive -Wildcard ($k) {
    'MODE'       { return ($v -ceq 'lb' -or $v -ceq 'fo') }
    'NWAN'       { return ($v -cmatch '^[2-6]$') }
    'CLASSIFIER' { return ($v -cmatch '^(src-address|both-addresses|both-addresses-and-ports)$') }
    'ROLE'       { return ($v -ceq 'router' -or $v -ceq 'balancer') }
    'LANMODE'    { return ($v -ceq 'create' -or $v -ceq 'existing') }
    'LINKMODE'   { return ($v -ceq 'auto' -or $v -ceq 'manual') }
    'LINKDHCP'   { return ($v -ceq 'si' -or $v -ceq 'no') }
    'DNSREMOTE'  { return ($v -cmatch '^(s|n|keep)$') }
    { $_ -cmatch '^(LANCREATE|MSSCLAMP|PROTECTWAN|HARDEN|PIN|DISKLOG|NTPSET|TGENABLE)$' } { return ($v -ceq 's' -or $v -ceq 'n') }
    'ROLLBACK_MIN' { return (Test-LbwIsNum $v) }
    'WSPEED_[1-6]' { return (Test-LbwIsNum $v) }
    'WVLAN_[1-6]'  { return (($v -cmatch '^[0-9]{1,4}$') -and ([int]$v -le 4094)) }
    'WTYPE_[1-6]'  { return ($v -cmatch '^(dhcp|pppoe|static|ptp)$') }
    'BALIP'        { return (($v -ceq '') -or (Test-LbwIsIp $v)) }
    'DOWNGW'       { return (($v -ceq '') -or (Test-LbwIsIp $v)) }
    'WGW_[1-6]'    { return (($v -ceq '') -or (Test-LbwIsIp $v)) }
    'LANGW'        { return (($v -ceq '') -or (Test-LbwIsCidr $v)) }
    'LINKNET'      { return (($v -ceq '') -or (Test-LbwIsCidr $v)) }
    'WADDR_[1-6]'  { return (($v -ceq '') -or (Test-LbwIsCidr $v)) }
    'LANPOOL'      { return (($v -ceq '') -or (Test-LbwIsRange $v)) }
    { $_ -cmatch '^(LANNETS|CLIENTNETS|MGMTNETS|DNS)$' } { return ($v -cmatch '^[0-9./,]*$') }
    { $_ -cmatch '^(LANIFS|LANPORTS|UPIF)$' } { return ($v -cmatch '^[A-Za-z0-9_.,-]*$') }
    'WIFBASE_[1-6]' { return ($v -cmatch '^[A-Za-z0-9_.,-]*$') }
    'WPIN_[1-6]'    { return ($v -cmatch '^[A-Za-z0-9_./,:-]*$') }
    'TZNAME'        { return ($v -cmatch '^[A-Za-z0-9_/+-]*$') }
    'TGCHAT'        { return ($v -cmatch '^-?[0-9]*$') }
    { $_ -cmatch '^(WNAME_[1-6]|WUSER_[1-6]|SAVED|IDENT|VERSION)$' } { return (-not ($v -cmatch $script:BadCh)) }
    default { return $false }
  }
}

# load_profile: lee lbw-perfil*.conf (NO se ejecuta; solo claves conocidas con
# valores validados). Devuelve un hashtable (PROF) o $null si no es un perfil
# completo y valido. -BadCount recibe las lineas rechazadas.
function Read-LbwProfile {
  [CmdletBinding()]
  param([Parameter(Mandatory = $true)][string]$Path, [ref]$BadCount)
  $prof = @{}
  $bad = 0
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
  $text = [System.IO.File]::ReadAllText($Path)    # detecta BOM UTF-8/UTF-16
  foreach ($line in $text.Split("`n")) {
    $line = $line.TrimEnd("`r")
    if ($line -ceq '' -or $line.StartsWith('#')) { continue }
    $eq = $line.IndexOf('=')
    if ($eq -lt 0) { $bad++; continue }
    $k = $line.Substring(0, $eq); $v = $line.Substring($eq + 1)
    if (($k -cmatch '^[A-Z_]+[1-6]?$') -and (Test-LbwProfValue $k $v)) { $prof[$k] = $v } else { $bad++ }
  }
  if ($BadCount) { $BadCount.Value = $bad }
  if (-not $prof.ContainsKey('MODE') -or $prof['MODE'] -ceq '') { return $null }
  if (-not $prof.ContainsKey('NWAN') -or $prof['NWAN'] -ceq '') { return $null }
  $n = [int]$prof['NWAN']
  for ($i = 1; $i -le $n; $i++) {
    foreach ($kk in 'WNAME', 'WIFBASE', 'WTYPE') {
      if (-not $prof.ContainsKey("${kk}_$i") -or $prof["${kk}_$i"] -ceq '') { return $null }
    }
  }
  $prof
}

# save_profile: texto del perfil (sin contrasenas ni tokens) a partir de un estado
function Get-LbwProfileText {
  param($S, [string]$Ident = '', [string]$Saved = '')
  $o = New-Sb
  Ln $o ('# LBW Wizard - perfil de configuracion (sin contrase' + [char]0x00F1 + 'as ni tokens)')
  Ln $o ('# ' + $script:LbwRepoUrl)
  Ln $o ('VERSION=' + $script:LbwVersion)
  Ln $o ('SAVED=' + $Saved)
  Ln $o ('IDENT=' + $Ident)
  foreach ($k in $script:LbwScalars) { Ln $o ($k + '=' + $S[$k]) }
  for ($i = 1; $i -le [int]$S.NWAN; $i++) {
    foreach ($k in $script:LbwWanKeys) { Ln $o ($k + '_' + $i + '=' + $S[$k][$i]) }
  }
  $o.ToString()
}

# reset_state + apply_profile + derive_wans -> estado completo ($S)
function ConvertTo-LbwState {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)][hashtable]$Profile,
    [string]$TgToken = '',
    [hashtable]$WanPasswords,
    [string]$OutName = 'lbw-config.rsc',
    [string]$Version = $script:LbwVersion
  )
  $S = @{
    MODE = 'lb'; NWAN = '2'; CLASSIFIER = 'both-addresses'; LANIFS = ''; LANNETS = ''
    DNS = '1.1.1.1,8.8.8.8'; DNSREMOTE = 's'; MSSCLAMP = 's'; PROTECTWAN = 's'
    ROLE = 'router'; DOWNGW = ''; BALIP = ''; CLIENTNETS = ''; LINKMODE = 'auto'; LINKNET = ''
    UPIF = 'ether1'; LINKDHCP = 'si'
    TGENABLE = 'n'; TGTOKEN = ''; TGCHAT = ''; ROLLBACK_MIN = '10'
    LANMODE = 'existing'; LANCREATE = 'n'; LANPORTS = ''; LANGW = ''; LANPOOL = ''
    HARDEN = 's'; MGMTNETS = ''; PIN = 'n'; DISKLOG = 's'; NTPSET = 's'; TZNAME = ''
  }
  foreach ($k in $script:LbwScalars) { if ($Profile.ContainsKey($k)) { $S[$k] = [string]$Profile[$k] } }
  $n = [int]$S.NWAN
  foreach ($k in ($script:LbwWanKeys + 'WPASS' + 'WIF' + 'WFINAL' + 'WROLE' + 'WP1' + 'WP2')) {
    $S[$k] = New-Object 'object[]' ($n + 1)
    for ($i = 0; $i -le $n; $i++) { $S[$k][$i] = '' }
  }
  for ($i = 1; $i -le $n; $i++) {
    foreach ($k in $script:LbwWanKeys) {
      $pk = $k + '_' + $i
      if ($Profile.ContainsKey($pk)) { $S[$k][$i] = [string]$Profile[$pk] }
    }
    $S.WPASS[$i] = ''
    if ($WanPasswords -and $WanPasswords.ContainsKey($i)) { $S.WPASS[$i] = [string]$WanPasswords[$i] }
  }
  # derive_wans
  for ($i = 1; $i -le $n; $i++) {
    $S.WIF[$i] = $S.WIFBASE[$i]
    $pp = $script:LbwProbePool[$i - 1].Split('|')
    $S.WP1[$i] = $pp[0]; $S.WP2[$i] = $pp[1]
    $vl = 0
    if ($S.WVLAN[$i] -cmatch '^[0-9]+$') { $vl = [int]$S.WVLAN[$i] }
    if ($S.WTYPE[$i] -ceq 'pppoe') { $S.WFINAL[$i] = 'pppoe_ISP' + $i }
    elseif ($vl -gt 0) { $S.WFINAL[$i] = 'vlan' + $S.WVLAN[$i] + '_ISP' + $i }
    else { $S.WFINAL[$i] = $S.WIFBASE[$i] + '_ISP' + $i }
    if ($S.MODE -ceq 'lb' -or $i -eq 1) { $S.WROLE[$i] = 'main' } else { $S.WROLE[$i] = 'backup' }
    if ($S.MODE -ceq 'fo' -and $S.WSPEED[$i] -ceq '') { $S.WSPEED[$i] = '100' }
  }
  $S.TGTOKEN = $TgToken
  $S.OUTNAME = $OutName
  $S.VERSION = $Version
  $S
}

# ---------------------------------------------------------------------
# build_monitor / build_status
# ---------------------------------------------------------------------
function Get-LbwMonitor {
  param($S)
  $o = New-Sb
  $n = [int]$S.NWAN
  Ln $o ':if ([/system resource get uptime] >= 60s) do={'
  for ($i = 1; $i -le $n; $i++) {
    Tx $o $script:T_MonLocal @{ i = $i; WFINAL = $S.WFINAL[$i] }
  }
  for ($i = 1; $i -le $n; $i++) {
    $tgu = ''; $tgd = ''
    if ($S.TGENABLE -ceq 's') {
      $pre = ':do { /tool fetch keep-result=no url="https://api.telegram.org/bot' + $S.TGTOKEN + '/sendMessage\?chat_id=' + $S.TGCHAT + '&text='
      $tgu = $pre + (ConvertTo-LbwUrlEnc ('LBW: ' + $S.WNAME[$i] + ' EN LINEA')) + '" } on-error={}'
      $tgd = $pre + (ConvertTo-LbwUrlEnc ('LBW: ' + $S.WNAME[$i] + ' CAIDA')) + '" } on-error={}'
    }
    Tx $o $script:T_MonWan @{ i = $i; WNAME = $S.WNAME[$i]; tgu = $tgu; tgd = $tgd }
  }
  Ln $o '}'
  $o.ToString()
}

function Get-LbwStatus {
  param($S)
  $o = New-Sb
  Ln $o ':put "LBW - estado de las lineas"'
  Ln $o ':put "--------------------------------------------------------------"'
  for ($i = 1; $i -le [int]$S.NWAN; $i++) {
    Tx $o $script:T_StatusWan @{ i = $i; WNAME = $S.WNAME[$i]; WFINAL = $S.WFINAL[$i] }
  }
  Ln $o ':put "--------------------------------------------------------------"'
  Ln $o ':put ("Ruta por defecto del router: " . [:len [/ip route find where dst-address="0.0.0.0/0" && active && routing-table="main"]] . " activa(s)")'
  $o.ToString()
}

# ---------------------------------------------------------------------
# Firewall / servicios / log / NTP
# ---------------------------------------------------------------------
function Add-LbwFwTop {   # fw_top
  param($o, [string]$cmd)
  Ln $o ('  :if ($hasA) do={ /ip firewall filter add ' + $cmd + ' place-before=$anchor } else={ /ip firewall filter add ' + $cmd + ' }')
}

function Get-LbwFirewall {
  param($S)
  if ($S.PROTECTWAN -cne 's' -and $S.DNSREMOTE -ceq 'n') { return '' }
  $o = New-Sb
  Ln $o ''
  Ln $o '# --- 8. Firewall basico (equivalente al defconf de MikroTik) ---------'
  if ($S.PROTECTWAN -ceq 's') {
    Ln $o ':do {'
    Ln $o '  :local hasA false'
    Ln $o '  :local anchor'
    Ln $o '  :local cand [/ip firewall filter find where !dynamic && !(comment~"^LBW")]'
    Ln $o '  :if ([:len $cand] > 0) do={ :set anchor [:pick $cand 0]; :set hasA true }'
    Add-LbwFwTop $o 'chain=input action=accept connection-state=established,related,untracked comment="LBW:FW:in-est"'
    Add-LbwFwTop $o 'chain=input action=drop connection-state=invalid comment="LBW:FW:in-invalid"'
    Add-LbwFwTop $o 'chain=input action=accept protocol=icmp limit=10,20:packet comment="LBW:FW:icmp"'
    Add-LbwFwTop $o 'chain=input action=accept in-interface-list=LBW-LAN comment="LBW:FW:lan"'
    Add-LbwFwTop $o 'chain=forward action=accept connection-state=established,related,untracked comment="LBW:FW:fwd-est"'
    Add-LbwFwTop $o 'chain=forward action=drop connection-state=invalid comment="LBW:FW:fwd-invalid"'
    Ln $o '} on-error={ :log error "LBW fallo: firewall (reglas de arriba)" }'
    Wl $o '/ip firewall filter add chain=input action=drop in-interface-list=LBW-WAN comment="LBW:FW:drop-wan"' 'fw drop wan'
    Wl $o '/ip firewall filter add chain=forward action=drop connection-state=new connection-nat-state=!dstnat in-interface-list=LBW-WAN comment="LBW:FW:fwd-wan"' 'fw forward wan'
  } else {
    Ln $o '# Sin proteccion general, pero el DNS del router no se deja abierto a Internet'
    Wl $o '/ip firewall filter add chain=input action=drop protocol=udp dst-port=53 in-interface-list=LBW-WAN comment="LBW:FW:dns-wan-udp"' 'fw dns udp'
    Wl $o '/ip firewall filter add chain=input action=drop protocol=tcp dst-port=53 in-interface-list=LBW-WAN comment="LBW:FW:dns-wan-tcp"' 'fw dns tcp'
  }
  $o.ToString()
}

function Get-LbwHarden {
  param($S)
  if ($S.HARDEN -cne 's') { return '' }
  $nets = $S.MGMTNETS.Replace(' ', '')
  $o = New-Sb
  Tx $o $script:T_Harden @{ nets = $nets }
  $o.ToString()
}

function Get-LbwDiskLogNtp {
  param($S)
  $o = New-Sb
  if ($S.DISKLOG -ceq 's') {
    Tx $o $script:T_DiskLog @{}
  }
  if ($S.NTPSET -ceq 's') {
    Tx $o $script:T_Ntp @{ TZNAME = $S.TZNAME }
  }
  $o.ToString()
}

# ---------------------------------------------------------------------
# gen_rsc
# ---------------------------------------------------------------------
function Get-LbwMain {
  param($S, [string]$Stamp)
  $o = New-Sb
  $n = [int]$S.NWAN
  $v = @{
    VERSION = $S.VERSION; DATE = $Stamp; AUTHOR_ASCII = $script:LbwAuthor; REPO_URL = $script:LbwRepoUrl
    OUTNAME = $S.OUTNAME; MODE = $S.MODE; NWAN = $S.NWAN; CLASSIFIER = $S.CLASSIFIER
  }
  Tx $o $script:T_Head $v

  for ($i = 1; $i -le $n; $i++) {
    $base = $S.WIF[$i]; $fin = $S.WFINAL[$i]
    $wv = @{
      i = $i; base = $base; fin = $fin; WNAME = $S.WNAME[$i]; WUSER = $S.WUSER[$i]; WPASS = $S.WPASS[$i]
      WVLAN = $S.WVLAN[$i]; WADDR = $S.WADDR[$i]; parent = $base; PASSSET = ''
    }
    if ($S.WPASS[$i] -cne '') { $wv.PASSSET = ' password="' + $S.WPASS[$i] + '"' }
    Ln $o ''
    Ln $o (Expand-LbwT '# --- WAN@@i@@: @@WNAME@@ (@@base@@ -> @@fin@@)' $wv)
    Tx $o $script:T_WanBridge $wv
    $vl = 0
    if ($S.WVLAN[$i] -cmatch '^[0-9]+$') { $vl = [int]$S.WVLAN[$i] }
    if ($vl -gt 0) {
      $wv.parent = 'vlan' + $S.WVLAN[$i] + '_ISP' + $i
      Tx $o $script:T_WanVlan $wv
    }
    if ($S.WTYPE[$i] -ceq 'pppoe') {
      Tx $o $script:T_WanPppoe $wv
    } elseif ($vl -eq 0) {
      Tx $o $script:T_WanRename $wv
    }
    Tx $o $script:T_WanLists $wv
    switch -CaseSensitive ($S.WTYPE[$i]) {
      'static' { Tx $o $script:T_WanStatic $wv }
      'dhcp'   { Tx $o $script:T_WanDhcp $wv }
    }
  }

  Tx $o $script:T_Sec3 @{}
  if ($S.ROLE -ceq 'router' -and $S.LANCREATE -ceq 's') {
    $lgw = $S.LANGW; $p0 = $lgw.IndexOf('/'); if ($p0 -ge 0) { $lgw = $lgw.Substring(0, $p0) }
    if ($S.DNSREMOTE -ceq 's') { $ldns = $lgw } else { $ldns = $S.DNS }
    $lv = @{ LANGW = $S.LANGW; LANPORTS = $S.LANPORTS; LANPOOL = $S.LANPOOL; LANNETS = $S.LANNETS; lgw = $lgw; ldns = $ldns }
    Ln $o (Expand-LbwT ('# LAN nueva: bridge-lan con @@LANPORTS@@ ' + [char]0x00B7 + ' @@LANGW@@ ' + [char]0x00B7 + ' DHCP @@LANPOOL@@') $lv)
    Ln $o ':if ([:len [/interface bridge find where name="bridge-lan"]] = 0) do={'
    Wl $o '  /interface bridge add name=bridge-lan comment="LBW:lan"' 'crear bridge-lan'
    Ln $o '}'
    $cnt = 0
    foreach ($p in @(Split-LbwList $S.LANPORTS)) {
      $cnt++
      Tx $o $script:T_LanPort @{ p = $p; n = $cnt }
    }
    Ln $o (Expand-LbwT ':if ([:len [/ip address find where address="@@LANGW@@"]] = 0) do={' $lv)
    Wx $o '  /ip address add address=@@LANGW@@ interface=bridge-lan comment="LBW:lan"' 'IP de la LAN' $lv
    Ln $o '}'
    Ln $o ':if ([:len [/ip pool find where name="LBW-lan"]] = 0) do={'
    Wx $o '  /ip pool add name=LBW-lan ranges=@@LANPOOL@@ comment="LBW:lan"' 'pool de la LAN' $lv
    Ln $o (Expand-LbwT '} else={ /ip pool set [find where name="LBW-lan"] ranges=@@LANPOOL@@ }' $lv)
    Ln $o (Expand-LbwT ':if ([:len [/ip dhcp-server network find where address="@@LANNETS@@"]] = 0) do={' $lv)
    Wx $o '  /ip dhcp-server network add address=@@LANNETS@@ gateway=@@lgw@@ dns-server=@@ldns@@ comment="LBW:lan"' 'red DHCP de la LAN' $lv
    Ln $o '}'
    Ln $o ':if ([:len [/ip dhcp-server find where name="LBW-lan"]] = 0) do={'
    Wl $o '  /ip dhcp-server add name=LBW-lan interface=bridge-lan address-pool=LBW-lan lease-time=1h disabled=no comment="LBW:lan"' 'servidor DHCP de la LAN'
    Ln $o '}'
  }
  # Si existe la lista LAN del defconf, la LAN de LBW entra ahi tambien
  foreach ($x in @(Split-LbwList $S.LANIFS)) {
    $x = $x.Replace(' ', '')
    Ln $o (':if ([:len [/interface list find where name="LAN"]] > 0) do={ :do { /interface list member add list=LAN interface="' + $x + '" comment="LBW:compat:LAN" } on-error={} }')
  }
  foreach ($x in @(Split-LbwList $S.LANIFS)) {
    $x = $x.Replace(' ', '')
    Ln $o (':do { /interface list member add list=LBW-LAN interface="' + $x + '" comment="LBW:LAN" } on-error={}')
  }
  foreach ($x in @(Split-LbwList $S.LANNETS)) {
    $x = $x.Replace(' ', '')
    Wl $o ('/ip firewall address-list add list=LBW-local address=' + $x + ' comment="LBW:local"') ('address-list ' + $x)
  }
  if ($S.ROLE -ceq 'balancer') {
    $bv = @{ LANIFS = $S.LANIFS; BALIP = $S.BALIP; LINKMASK = (Get-LbwMask $S.LINKNET); DOWNGW = $S.DOWNGW
             LINKNET = $S.LINKNET; DNS = $S.DNS }
    Ln $o (Expand-LbwT '# Enlace con el router de abajo: @@LANIFS@@ = @@BALIP@@/@@LINKMASK@@ (abajo: @@DOWNGW@@)' $bv)
    Ln $o (Expand-LbwT ':if ([:len [/ip address find where interface="@@LANIFS@@"]] = 0) do={' $bv)
    Wx $o '  /ip address add address=@@BALIP@@/@@LINKMASK@@ interface="@@LANIFS@@" comment="LBW:link"' 'IP del enlace' $bv
    Ln $o (Expand-LbwT '} else={ :log info "LBW: @@LANIFS@@ ya tenia IP, la respeto" }' $bv)
    if ($S.LINKMODE -ceq 'auto' -and $S.LINKDHCP -ceq 'si') {
      Tx $o $script:T_LinkDhcp $bv
    } elseif ($S.LINKMODE -ceq 'auto') {
      Ln $o (Expand-LbwT '# Ese puerto ya tenia servidor DHCP: el router de abajo lleva IP fija @@DOWNGW@@ en su archivo.' $bv)
    }
    Ln $o '# Subredes de clientes que viven detras del router de abajo'
    foreach ($x in @(Split-LbwList $S.CLIENTNETS)) {
      $x = $x.Replace(' ', '')
      Wl $o ('/ip route add dst-address=' + $x + ' gateway=' + $S.DOWNGW + ' comment="LBW:downstream"') ('ruta a ' + $x)
    }
  }
  # (el bash tiene aqui un heredoc vacio: no emite nada)
  Wl $o '/ip firewall address-list add list=LBW-local address=224.0.0.0/4 comment="LBW:local"' 'address-list multicast'
  if ($S.DNSREMOTE -ceq 'keep') {
    $dnsl = '# Modo balanceador: solo los servidores; allow-remote-requests se deja como estaba' + "`n" +
            ':do { /ip dns set servers=' + $S.DNS + ' } on-error={ :log error "LBW fallo: DNS" }'
  } else {
    if ($S.DNSREMOTE -ceq 's') { $yn = 'yes' } else { $yn = 'no' }
    $dnsl = ':do { /ip dns set servers=' + $S.DNS + ' allow-remote-requests=' + $yn + ' } on-error={ :log error "LBW fallo: DNS" }'
  }
  Tx $o $script:T_DnsSec4 @{ DNSLINES = $dnsl }
  for ($i = 1; $i -le $n; $i++) {
    Wl $o ('/routing table add fib name=to_WAN' + $i + ' comment="LBW:WAN' + $i + ':table"') ('tabla to_WAN' + $i)
  }

  Tx $o $script:T_Sec5 @{}
  for ($i = 1; $i -le $n; $i++) {
    $dis = ''
    switch -CaseSensitive ($S.WTYPE[$i]) {
      'static' { $gw = $S.WGW[$i] }
      'dhcp'   { $gw = $S.WIF[$i]; $dis = ' disabled=yes' }
      default  { $gw = $S.WFINAL[$i] }
    }
    if ($S.WTYPE[$i] -ceq 'dhcp') { $gw = $S.WFINAL[$i] }
    $pv = @{ i = $i; P1 = $S.WP1[$i]; P2 = $S.WP2[$i]; gw = $gw; dis = $dis }
    Wx $o '/ip route add dst-address=@@P1@@/32 gateway=@@gw@@ scope=10 target-scope=10 comment="LBW:WAN@@i@@:PROBE"@@dis@@' 'probe1 WAN@@i@@' $pv
    Wx $o '/ip route add dst-address=@@P2@@/32 gateway=@@gw@@ scope=10 target-scope=10 comment="LBW:WAN@@i@@:PROBE"@@dis@@' 'probe2 WAN@@i@@' $pv
  }
  Ln $o ''
  Ln $o '# Tabla main (trafico del propio router)'
  for ($i = 1; $i -le $n; $i++) {
    $d = ($i - 1) * 10 + 1
    $pv = @{ i = $i; P1 = $S.WP1[$i]; P2 = $S.WP2[$i]; d = $d; d1 = ($d + 1) }
    Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P1@@ check-gateway=ping distance=@@d@@ scope=10 target-scope=11 comment="LBW:WAN@@i@@:MAIN"' 'default main WAN@@i@@' $pv
    Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P2@@ check-gateway=ping distance=@@d1@@ scope=10 target-scope=11 comment="LBW:WAN@@i@@:MAIN"' 'default main WAN@@i@@ b' $pv
  }
  for ($i = 1; $i -le $n; $i++) {
    Ln $o ''
    Ln $o ('# Tabla to_WAN' + $i + ': primero ' + $S.WNAME[$i] + ', luego las demas por orden')
    $pv = @{ i = $i; P1 = $S.WP1[$i]; P2 = $S.WP2[$i] }
    Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P1@@ check-gateway=ping distance=1 scope=10 target-scope=11 routing-table=to_WAN@@i@@ comment="LBW:WAN@@i@@:OWN"' 'ruta propia WAN@@i@@' $pv
    Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P2@@ check-gateway=ping distance=2 scope=10 target-scope=11 routing-table=to_WAN@@i@@ comment="LBW:WAN@@i@@:OWN"' 'ruta propia WAN@@i@@ b' $pv
    $k = 1
    for ($j = 1; $j -le $n; $j++) {
      if ($j -eq $i) { continue }
      $d = $k * 10 + 1
      $pv = @{ i = $i; j = $j; P1 = $S.WP1[$j]; P2 = $S.WP2[$j]; d = $d; d1 = ($d + 1) }
      Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P1@@ check-gateway=ping distance=@@d@@ scope=10 target-scope=11 routing-table=to_WAN@@i@@ comment="LBW:WAN@@i@@:BK@@j@@"' 'respaldo @@j@@ de WAN@@i@@' $pv
      Wx $o '/ip route add dst-address=0.0.0.0/0 gateway=@@P2@@ check-gateway=ping distance=@@d1@@ scope=10 target-scope=11 routing-table=to_WAN@@i@@ comment="LBW:WAN@@i@@:BK@@j@@"' 'respaldo @@j@@ de WAN@@i@@ b' $pv
      $k++
    }
  }

  Tx $o $script:T_Sec6 @{}
  for ($i = 1; $i -le $n; $i++) {
    Wx $o '/ip firewall mangle add chain=prerouting action=mark-connection in-interface-list=LBW-WAN@@i@@ connection-mark=no-mark new-connection-mark=ISP@@i@@_conn passthrough=yes comment="LBW:WAN@@i@@:FWD"' 'mangle fwd WAN@@i@@' @{ i = $i }
  }
  if ($S.MODE -ceq 'lb') {
    $cw = Get-LbwWeights $S
    $tot = $cw.Total
    $b = 0
    Ln $o '# Fijados: equipos (origen) o sitios (destino) que siempre van por una linea.'
    Ln $o '# Las listas pueden estar vacias; agrega con /ip firewall address-list add list=LBW-fijar-WANx address=...'
    for ($i = 1; $i -le $n; $i++) {
      if ($S.PIN -ceq 's' -and $S.WPIN[$i] -cne '') {
        foreach ($x in @(Split-LbwList $S.WPIN[$i])) {
          if ($x -ceq '') { continue }
          Wl $o ('/ip firewall address-list add list=LBW-fijar-WAN' + $i + ' address=' + $x + ' comment="LBW:fijar"') ('fijar ' + $x)
        }
      }
      Wx $o '/ip firewall mangle add chain=prerouting action=mark-connection in-interface-list=LBW-LAN connection-mark=no-mark src-address-list=LBW-fijar-WAN@@i@@ dst-address-list=!LBW-local dst-address-type=!local new-connection-mark=ISP@@i@@_conn passthrough=yes comment="LBW:FIJAR:WAN@@i@@:equipo"' 'fijar equipos WAN@@i@@' @{ i = $i }
      Wx $o '/ip firewall mangle add chain=prerouting action=mark-connection in-interface-list=LBW-LAN connection-mark=no-mark dst-address-list=LBW-fijar-WAN@@i@@ dst-address-type=!local new-connection-mark=ISP@@i@@_conn passthrough=yes comment="LBW:FIJAR:WAN@@i@@:sitio"' 'fijar sitios WAN@@i@@' @{ i = $i }
    }
    Ln $o ('# PCC: ' + $tot + ' partes repartidas segun la velocidad de cada linea')
    for ($i = 1; $i -le $n; $i++) {
      for ($k = 0; $k -lt $cw.Weight[$i]; $k++) {
        $pv = @{ i = $i; CLASSIFIER = $S.CLASSIFIER; TOT = $tot; b = $b }
        Wx $o '/ip firewall mangle add chain=prerouting action=mark-connection in-interface-list=LBW-LAN dst-address-list=!LBW-local dst-address-type=!local connection-mark=no-mark new-connection-mark=ISP@@i@@_conn passthrough=yes per-connection-classifier=@@CLASSIFIER@@:@@TOT@@/@@b@@ comment="LBW:PCC:WAN@@i@@:@@b@@"' 'PCC @@b@@' $pv
        $b++
      }
    }
    for ($i = 1; $i -le $n; $i++) {
      Wx $o '/ip firewall mangle add chain=prerouting action=mark-routing in-interface-list=LBW-LAN connection-mark=ISP@@i@@_conn new-routing-mark=to_WAN@@i@@ passthrough=no comment="LBW:WAN@@i@@:RT"' 'mark-routing WAN@@i@@' @{ i = $i }
    }
  }
  for ($i = 1; $i -le $n; $i++) {
    Wx $o '/ip firewall mangle add chain=output action=mark-routing connection-mark=ISP@@i@@_conn dst-address-list=!LBW-local new-routing-mark=to_WAN@@i@@ passthrough=no comment="LBW:WAN@@i@@:OUT"' 'mangle output WAN@@i@@' @{ i = $i }
  }
  if ($S.MSSCLAMP -ceq 's') {
    Wl $o '/ip firewall mangle add chain=forward action=change-mss new-mss=clamp-to-pmtu tcp-flags=syn protocol=tcp out-interface-list=LBW-WAN comment="LBW:MSS"' 'MSS clamp'
  }

  Tx $o $script:T_Sec7 @{}
  [void]$o.Append((Get-LbwFirewall $S))
  [void]$o.Append((Get-LbwHarden $S))
  [void]$o.Append((Get-LbwDiskLogNtp $S))

  $hasdhcp = $false
  for ($i = 1; $i -le $n; $i++) { if ($S.WTYPE[$i] -ceq 'dhcp') { $hasdhcp = $true } }
  if ($hasdhcp) {
    Ln $o ''
    Ln $o '# --- 8b. Arranque: usar el gateway del lease que ya esta activo'
    Ln $o ':delay 8s'
    for ($i = 1; $i -le $n; $i++) {
      if ($S.WTYPE[$i] -cne 'dhcp') { continue }
      Tx $o $script:T_Boot8b @{ i = $i; WFINAL = $S.WFINAL[$i] }
    }
  }

  $mon = (Get-LbwMonitor $S).TrimEnd("`n")
  $sta = (Get-LbwStatus $S).TrimEnd("`n")
  Tx $o $script:T_Tail @{ AUTHOR_ASCII = $script:LbwAuthor; MONITOR = $mon; STATUS = $sta }
  $o.ToString()
}

# ---------------------------------------------------------------------
# gen_router2 / gen_router2_remove / gen_remove
# ---------------------------------------------------------------------
function Get-LbwRouter2 {
  param($S)
  $o = New-Sb
  $v = @{ VERSION = $S.VERSION; AUTHOR_ASCII = $script:LbwAuthor; REPO_URL = $script:LbwRepoUrl
          DOWNGW = $S.DOWNGW; LINKMASK = (Get-LbwMask $S.LINKNET); UPIF = $S.UPIF; BALIP = $S.BALIP; DNS = $S.DNS }
  Tx $o $script:T_R2Head $v
  if ($S.LINKMODE -ceq 'auto' -and $S.LINKDHCP -ceq 'si') { Tx $o $script:T_R2Dhcp $v } else { Tx $o $script:T_R2Static $v }
  Tx $o $script:T_R2Tail @{}
  $o.ToString()
}

function Get-LbwRouter2Remove {
  param($S)
  $o = New-Sb
  Ln $o ('# LBW - desinstalador del router de ABAJO - lbw-wizard.sh v' + $S.VERSION)
  Ln $o ('# LBW Wizard (c) 2026 ' + $script:LbwAuthor + ' - GPL-3.0-or-later - ' + $script:LbwRepoUrl)
  Tx $o $script:T_R2Remove @{}
  $o.ToString()
}

function Get-LbwRemove {
  param($S)
  $o = New-Sb
  Tx $o $script:T_RemoveHead @{}
  Ln $o ('# LBW Wizard (c) 2026 ' + $script:LbwAuthor + ' - GPL-3.0-or-later - ' + $script:LbwRepoUrl)
  Tx $o $script:T_Remove @{}
  $o.ToString()
}

# ---------------------------------------------------------------------
# API publica
# ---------------------------------------------------------------------
function New-LbwRsc {
  <#
  .SYNOPSIS  gen_rsc: devuelve el texto del .rsc principal (LF) para un perfil.
  .PARAMETER Profile  hashtable de Read-LbwProfile (claves MODE, NWAN, WNAME_1, ...).
  .PARAMETER Stamp    texto de fecha de la cabecera 'yyyy-MM-dd HH:mm' (por defecto ahora).
  #>
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)][hashtable]$Profile,
    [string]$TgToken = '',
    [hashtable]$WanPasswords,
    [string]$OutName = 'lbw-config.rsc',
    [string]$Version = $script:LbwVersion,
    [string]$Stamp = ''
  )
  if ($Stamp -eq '') { $Stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture) }
  $S = ConvertTo-LbwState -Profile $Profile -TgToken $TgToken -WanPasswords $WanPasswords -OutName $OutName -Version $Version
  Get-LbwMain $S $Stamp
}

function New-LbwRemoveRsc {
  [CmdletBinding()]
  param([string]$Version = $script:LbwVersion)
  Get-LbwRemove @{ VERSION = $Version }
}

function New-LbwRouter2Rsc {
  [CmdletBinding()]
  param([Parameter(Mandatory = $true)][hashtable]$Profile, [string]$Version = $script:LbwVersion)
  Get-LbwRouter2 (ConvertTo-LbwState -Profile $Profile -Version $Version)
}

function New-LbwRouter2RemoveRsc {
  [CmdletBinding()]
  param([string]$Version = $script:LbwVersion)
  Get-LbwRouter2Remove @{ VERSION = $Version }
}

# Escribe el .rsc: LF, UTF-8 sin BOM (como el bash).
function Save-LbwRsc {
  [CmdletBinding()]
  param([Parameter(Mandatory = $true)][string]$Path, [Parameter(Mandatory = $true)][string]$Text)
  $full = [System.IO.Path]::GetFullPath($(if ([System.IO.Path]::IsPathRooted($Path)) { $Path } else { Join-Path (Get-Location).ProviderPath $Path }))
  $t = $Text.Replace("`r`n", "`n")
  [System.IO.File]::WriteAllText($full, $t, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------------
# Validador (port de check-rsc.py, el validador embebido de validate_rsc)
# No sustituye una prueba en un router real: atrapa lo que RouterOS
# rechazaria al importar. PowerShell puro, sin python.
# ---------------------------------------------------------------------
function Split-LbwLines {   # str.splitlines() para \n, \r\n, \r
  param([string]$s)
  $parts = [regex]::Split($s, "\r\n|\n|\r")
  if ($parts.Count -gt 0 -and $parts[$parts.Count - 1] -ceq '') { if ($parts.Count -gt 1) { $parts = $parts[0..($parts.Count - 2)] } else { $parts = @() } }
  $parts
}

function Get-LbwRscScan {
  param([string]$Src)
  $Src = $Src.Replace("`r`n", "`n").Replace("`r", "`n")   # modo "universal newlines" de python
  $errs = New-Object System.Collections.ArrayList
  $warns = New-Object System.Collections.ArrayList
  function AddE($l, $c, $m) { [void]$errs.Add(@($l, $c, $m)) }
  function AddW($l, $c, $m) { [void]$warns.Add(@($l, $c, $m)) }
  $OPEN = @{ '(' = ')'; '[' = ']'; '{' = '}' }
  $CLOSE = @{ ')' = '('; ']' = '['; '}' = '{' }
  $stack = New-Object System.Collections.ArrayList
  $inStr = $false; $esc = $false; $inComment = $false
  $line = 1; $col = 0
  foreach ($chr in $Src.ToCharArray()) {
    $ch = [string]$chr
    $col++
    if ($ch -ceq "`n") {
      $line++; $col = 0; $inComment = $false
      if ($inStr) {
        AddE ($line - 1) $col 'comilla sin cerrar al final de la linea'
        $inStr = $false; $esc = $false
      }
      continue
    }
    if ($inComment) { continue }
    if ($inStr) {
      if ($esc) { $esc = $false }
      elseif ($ch -ceq '\') { $esc = $true }
      elseif ($ch -ceq '"') { $inStr = $false }
      continue
    }
    if ($ch -ceq '#' -and $col -eq 1) { $inComment = $true; continue }
    if ($ch -ceq '"') { $inStr = $true; continue }
    if ($OPEN.ContainsKey($ch)) {
      [void]$stack.Add(@($ch, $line, $col))
    } elseif ($CLOSE.ContainsKey($ch)) {
      if ($stack.Count -eq 0) {
        AddE $line $col ("'" + $ch + "' sobra, no hay '" + $CLOSE[$ch] + "' abierto")
      } elseif ($stack[$stack.Count - 1][0] -cne $CLOSE[$ch]) {
        $t = $stack[$stack.Count - 1]
        AddE $line $col ("'" + $ch + "' cierra un '" + $t[0] + "' abierto en linea " + $t[1] + ' col ' + $t[2])
        $stack.RemoveAt($stack.Count - 1)
      } else {
        $stack.RemoveAt($stack.Count - 1)
      }
    }
  }
  foreach ($t in $stack) { AddE $t[1] $t[2] ("'" + $t[0] + "' nunca se cierra") }

  # reglas de contenido, ignorando el interior de las cadenas
  $srcLines = @(Split-LbwLines $Src)
  $codeLines = New-Object System.Collections.ArrayList     # elementos: @(n, code)
  $n = 0
  foreach ($raw in $srcLines) {
    $n++
    if ($raw.TrimStart().StartsWith('#')) { [void]$codeLines.Add(@($n, '')); continue }
    $sb = New-Object System.Text.StringBuilder
    $instr = $false; $e = $false
    foreach ($chr in $raw.ToCharArray()) {
      if ($instr) {
        if ($e) { $e = $false }
        elseif ($chr -eq '\') { $e = $true }
        elseif ($chr -eq '"') { $instr = $false }
        continue
      }
      if ($chr -eq '"') { $instr = $true; continue }
      [void]$sb.Append($chr)
    }
    [void]$codeLines.Add(@($n, $sb.ToString()))
  }

  $BANNED = @(
    @('\)\s+or\s+\(', "usa || en vez de 'or' dentro de :if"),
    @('\)\s+and\s+\(', "usa && en vez de 'and' dentro de :if"),
    @('/ip\s+dhcp-client\s+find\s+where\s+interface=', 'find where interface= no casa en /ip dhcp-client (es una referencia, no texto): recorre [find where !disabled] y compara con :tostr'),
    @('/ip\s+route\s+add[^\n]*[^-]routing-mark=', 'en v7 la ruta usa routing-table=, no routing-mark=')
  )
  $dash = [string][char]0x2014; $inv = [string][char]0x00BF

  foreach ($cl in $codeLines) {
    $n = $cl[0]; $code = $cl[1]
    foreach ($b in $BANNED) { if ([regex]::IsMatch($code, $b[0])) { AddE $n 1 $b[1] } }
    $s = $code.Trim()
    if ($s -ceq '') { continue }
    $prevEnds = $false
    $pidx = $n - 2; if ($pidx -lt 0) { $pidx = $codeLines.Count - 1 }
    $prevEnds = $codeLines[$pidx][1].TrimEnd().EndsWith('\')
    if (-not ($s.StartsWith('/') -or $s.StartsWith(':') -or $s.StartsWith('}') -or $s.StartsWith(')') -or $s.StartsWith(']') -or
              $s.StartsWith('{') -or $s.StartsWith('$') -or $s.StartsWith('comment=') -or $s.StartsWith('on-error=') -or $prevEnds)) {
      $cut = $s; if ($cut.Length -gt 60) { $cut = $cut.Substring(0, 60) }
      AddW $n 1 ('la linea no empieza por / ni por : ' + $dash + ' ' + $inv + 'continuacion perdida?  >>> ' + $cut)
    }
    if ($s.Contains(':do {') -and -not $s.Contains('on-error=') -and -not $s.EndsWith('{')) {
      AddW $n 1 ':do sin on-error= en la misma linea'
    }
  }

  # dentro de las cadenas tambien: el script del DHCP client va entre comillas
  $n = 0
  foreach ($raw in $srcLines) {
    $n++
    if ([regex]::IsMatch($raw, ':tobool\s+\\*\$bound')) {
      AddE $n 1 '[:tobool $bound] devuelve nil (bound llega como texto): usa ($bound=1) como el ejemplo oficial del DHCP client'
    }
  }

  # coherencia de rutas recursivas
  $probes = @{}
  foreach ($cl in $codeLines) {
    $m = [regex]::Match($cl[1], '/ip route add dst-address=([\d.]+)/32.*scope=(\d+).*target-scope=(\d+)')
    if ($m.Success) { $probes[$m.Groups[1].Value] = [int]$m.Groups[2].Value }
  }
  foreach ($cl in $codeLines) {
    $m = [regex]::Match($cl[1], '/ip route add dst-address=0\.0\.0\.0/0 gateway=([\d.]+).*target-scope=(\d+)')
    if ($m.Success) {
      $gw = $m.Groups[1].Value; $ts = [int]$m.Groups[2].Value
      if (-not $probes.ContainsKey($gw)) {
        AddE $cl[0] 1 ('ruta recursiva hacia ' + $gw + ' sin ruta /32 que la resuelva')
      } elseif ($ts -lt $probes[$gw]) {
        AddE $cl[0] 1 ('target-scope=' + $ts + ' no alcanza el scope=' + $probes[$gw] + ' del probe ' + $gw)
      }
    }
  }

  # un :local declarado en el nivel superior NO existe en la siguiente linea de comando
  $depth = 0
  $declared = New-Object System.Collections.Specialized.OrderedDictionary
  foreach ($cl in $codeLines) {
    $n = $cl[0]; $code = $cl[1]
    $stripped = $code.Trim()
    $m = [regex]::Match($stripped, '^:local\s+(\w+)')
    if ($depth -eq 0 -and $m.Success) {
      $declared[$m.Groups[1].Value] = $n
    } elseif ($depth -eq 0 -and $stripped -cne '') {
      foreach ($var in @($declared.Keys)) {
        $dl = $declared[$var]
        if ([regex]::IsMatch($code, '\$' + $var + '\b') -and $n -ne $dl) {
          AddE $n 1 ('${' + $var + '} se declaro con :local en la linea ' + $dl + ': un :local no sobrevive a la siguiente linea de comando. Mete todo en un solo bloque :do {...} o usa :global')
          $declared.Remove($var)
        }
      }
    }
    $depth += ([regex]::Matches($code, '\{')).Count - ([regex]::Matches($code, '\}')).Count
    if ($depth -lt 0) { $depth = 0 }
  }

  # referencias cruzadas: tablas, listas de interfaz y address-lists
  $tables = @{}
  foreach ($m in [regex]::Matches($Src, '/routing table add[^\n]*name=([\w-]+)')) { $tables[$m.Groups[1].Value] = 1 }
  foreach ($cl in $codeLines) {
    foreach ($m in [regex]::Matches($cl[1], 'new-routing-mark=([\w-]+)')) {
      if (-not $tables.ContainsKey($m.Groups[1].Value)) { AddE $cl[0] 1 ('new-routing-mark=' + $m.Groups[1].Value + ' sin /routing table add que la cree') }
    }
    foreach ($m in [regex]::Matches($cl[1], 'routing-table=([\w-]+)')) {
      if (-not $tables.ContainsKey($m.Groups[1].Value) -and $m.Groups[1].Value -cne 'main') { AddE $cl[0] 1 ('routing-table=' + $m.Groups[1].Value + ' sin /routing table add que la cree') }
    }
  }
  $ilists = @{}
  foreach ($m in [regex]::Matches($Src, '/interface list add[^\n]*name=([\w-]+)')) { $ilists[$m.Groups[1].Value] = 1 }
  foreach ($m in [regex]::Matches($Src, '/interface list add name=([\w-]+)')) { $ilists[$m.Groups[1].Value] = 1 }
  foreach ($cl in $codeLines) {
    foreach ($m in [regex]::Matches($cl[1], '(?:in|out)-interface-list=!?([\w-]+)')) {
      if (-not $ilists.ContainsKey($m.Groups[1].Value)) { AddE $cl[0] 1 ('interface-list ' + $m.Groups[1].Value + ' usada sin crearse') }
    }
  }
  $alists = @{}
  foreach ($m in [regex]::Matches($Src, '/ip firewall address-list add list=([\w-]+)')) { $alists[$m.Groups[1].Value] = 1 }
  foreach ($cl in $codeLines) {
    foreach ($m in [regex]::Matches($cl[1], 'address-list=!?([\w-]+)')) {
      $g = $m.Groups[1].Value
      if (-not $alists.ContainsKey($g) -and -not $g.StartsWith('LBW-fijar-') -and -not $cl[1].TrimStart().StartsWith('/ip firewall address-list')) {
        AddE $cl[0] 1 ('address-list ' + $g + ' usada sin crearse')
      }
    }
  }

  # /ip service: entradas dinamicas (desde 7.19)
  for ($idx = 0; $idx -lt $codeLines.Count; $idx++) {
    $n = $codeLines[$idx][0]; $code = $codeLines[$idx][1]
    if ([regex]::IsMatch($code, '/ip service (set|get|enable|disable)\s+\[find where name=') -and -not $code.Contains('dynamic')) {
      AddE $n 1 "/ip service [find where name=...] tambien encuentra las entradas dinamicas (conexiones, desde 7.19): filtra con !dynamic o comprueba 'dynamic' en cada entrada"
    }
    if ([regex]::IsMatch($code, 'in=\[/ip service find')) {
      $hi = [math]::Min($idx + 4, $codeLines.Count)
      $parts = @(); for ($q = $idx; $q -lt $hi; $q++) { $parts += $codeLines[$q][1] }
      $ventana = $parts -join ' '
      if (-not $ventana.Contains('dynamic')) {
        AddE $n 1 ':foreach sobre /ip service sin saltar las entradas dinamicas (conexiones, desde 7.19), que no se pueden editar'
      }
    }
  }
  # /system logging action: el nombre solo admite letras y numeros
  $n = 0
  foreach ($raw in $srcLines) {
    $n++
    if ($raw.TrimStart().StartsWith('#')) { continue }
    foreach ($m in [regex]::Matches($raw, '/system logging action add\b[^\n]*?\bname=("?)([^"\s\]]+)')) {
      if (-not [regex]::IsMatch($m.Groups[2].Value, '^[A-Za-z0-9]+\z')) {
        AddE $n 1 ("accion de logging '" + $m.Groups[2].Value + "': RouterOS solo admite letras y numeros en el nombre")
      }
    }
  }
  # :pick hasta el final del texto devuelve nil: siempre con :tostr
  foreach ($cl in $codeLines) {
    $n = $cl[0]; $code = $cl[1]
    foreach ($m in [regex]::Matches($code, '\[:pick (\\?\$\w+) ')) {
      $ini = $m.Index
      $prof = 0; $j = $ini
      while ($j -lt $code.Length) {
        if ($code[$j] -eq '[') { $prof++ }
        elseif ($code[$j] -eq ']') {
          $prof--
          if ($prof -eq 0) { break }
        }
        $j++
      }
      $hi = [math]::Min($j + 1, $code.Length)
      $trozo = $code.Substring($ini, $hi - $ini)
      $var = [regex]::Escape($m.Groups[1].Value)
      if ([regex]::IsMatch($trozo, '\[:len ' + $var + '\]\]$') -and -not $code.Substring(0, $ini).EndsWith('[:tostr ')) {
        AddE $n 1 '[:pick ... [:len ...]] sin [:tostr ...]: si el resto queda vacio devuelve nil y el set falla (invalid value)'
      }
    }
  }
  # PCC: todos los restos cubiertos una sola vez
  $buckets = New-Object System.Collections.Specialized.OrderedDictionary
  foreach ($cl in $codeLines) {
    $m = [regex]::Match($cl[1], 'per-connection-classifier=[\w-]+:(\d+)/(\d+)')
    if ($m.Success) {
      $tot = $m.Groups[1].Value; $rem = [int]$m.Groups[2].Value   # clave como texto: en OrderedDictionary un int es un indice
      if (-not $buckets.Contains($tot)) { $buckets[$tot] = New-Object System.Collections.ArrayList }
      [void]$buckets[$tot].Add(@($rem, $cl[0]))
    }
  }
  foreach ($totk in @($buckets.Keys)) {
    $items = $buckets[$totk]
    $tot = [int]$totk
    $rems = @($items | ForEach-Object { [int]$_[0] } | Sort-Object)
    $want = @(); for ($q = 0; $q -lt $tot; $q++) { $want += $q }
    if (($rems -join ',') -cne ($want -join ',')) {
      AddE $items[0][1] 1 ('PCC con ' + $tot + ' partes: los restos son [' + ($rems -join ', ') + '], deberian ser 0..' + ($tot - 1))
    }
  }
  @{ Errors = $errs; Warnings = $warns }
}

function Sort-LbwFindings {   # ordena como las tuplas (linea, col, msg) de python
  param($List)
  $a = @($List)
  $cmp = [System.Comparison[object]]{
    param($x, $y)
    if ($x[0] -ne $y[0]) { return [int]($x[0] - $y[0]) }
    if ($x[1] -ne $y[1]) { return [int]($x[1] - $y[1]) }
    [string]::CompareOrdinal([string]$x[2], [string]$y[2])
  }
  $l = New-Object 'System.Collections.Generic.List[object]'
  foreach ($x in $a) { $l.Add($x) }
  $l.Sort($cmp)
  , $l.ToArray()
}

function Test-LbwRsc {
  <#
  .SYNOPSIS  validate_rsc / check-rsc.py en PowerShell puro.
  .OUTPUTS   objeto con Ok, ExitCode, Output (lineas igual que check-rsc.py), Errors, Warnings.
  #>
  [CmdletBinding()]
  param([Parameter(Mandatory = $true, Position = 0)][string[]]$Path)
  $out = New-Object System.Collections.ArrayList
  $allE = New-Object System.Collections.ArrayList
  $allW = New-Object System.Collections.ArrayList
  $rc = 0
  foreach ($p in $Path) {
    $src = [System.IO.File]::ReadAllText($p, (New-Object System.Text.UTF8Encoding($false)))
    $r = Get-LbwRscScan $src
    $w = Sort-LbwFindings $r.Warnings
    $e = Sort-LbwFindings $r.Errors
    foreach ($x in $w) { [void]$out.Add($p + ':' + $x[0] + ':' + $x[1] + ': aviso: ' + $x[2]); [void]$allW.Add($out[$out.Count - 1]) }
    foreach ($x in $e) { [void]$out.Add($p + ':' + $x[0] + ':' + $x[1] + ': ERROR: ' + $x[2]); [void]$allE.Add($out[$out.Count - 1]) }
    if ($e.Count -gt 0) {
      $rc = 1
      [void]$out.Add($p + ': ' + $e.Count + ' error(es), ' + $w.Count + ' aviso(s)')
    } else {
      [void]$out.Add($p + ': sintaxis correcta (' + $w.Count + ' aviso(s))')
    }
  }
  [pscustomobject]@{ Ok = ($rc -eq 0); ExitCode = $rc; Output = @($out); Errors = @($allE); Warnings = @($allW) }
}


Export-ModuleMember -Function New-LbwRsc, New-LbwRemoveRsc, New-LbwRouter2Rsc, New-LbwRouter2RemoveRsc, Save-LbwRsc, Test-LbwRsc, Read-LbwProfile, Get-LbwProfileText, ConvertTo-LbwState, Get-LbwWeights
