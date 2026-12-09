<div align="center">

<img src="docs/hero.png" alt="LBW Wizard: balanceo de carga y failover para MikroTik RouterOS v7" width="860">

<br>

[![Licencia GPL-3.0](https://img.shields.io/badge/licencia-GPL--3.0-2f8cff?style=flat-square)](LICENSE) [![RouterOS v7](https://img.shields.io/badge/RouterOS-v7-00b4d8?style=flat-square)](https://mikrotik.com/software) [![Bash 4+](https://img.shields.io/badge/bash-4%2B-5eead4?style=flat-square&logo=gnubash&logoColor=white)](#requisitos) [![Linux · macOS · Windows](https://img.shields.io/badge/Linux%20%C2%B7%20macOS%20%C2%B7%20Windows-compatible-7c8cff?style=flat-square)](#en-windows) [![Guía paso a paso](https://img.shields.io/badge/gu%C3%ADa-paso%20a%20paso-0b1220?style=flat-square&labelColor=0b1220&color=5eead4)](https://sysadminrd.com/guias/balanceo-multiwan-mikrotik-lbw/)

**Asistente en español para repartir la carga entre 2 y 6 proveedores de Internet, con failover automático y desinstalador.**

[Guía paso a paso](https://sysadminrd.com/guias/balanceo-multiwan-mikrotik-lbw/) · [Inicio rápido](#inicio-rápido) · [Qué hace](#qué-hace) · [Windows](#en-windows) · [Canal de YouTube](https://youtube.com/@NEDUALV)

</div>

> Creado por **Nedual Vargas** ([@NEDUALV](https://youtube.com/@NEDUALV)). ¿Es tu primera vez? La [guía del sitio](https://sysadminrd.com/guias/balanceo-multiwan-mikrotik-lbw/) explica cada paso con capturas.

## Inicio rápido

| | Sistema | Cómo se abre |
|---|---|---|
| <img src="docs/logos/windows.svg" alt="Windows" width="26" height="26"> | **Windows** | Descarga el [ZIP para Windows](https://github.com/NedualV/lbw-wizard/releases/latest/download/lbw-wizard-windows.zip), descomprime **todo** y haz doble clic en `lbw-wizard.bat`. Usa el PowerShell que ya trae Windows: sin WSL ni instalar nada. |
| <img src="docs/logos/linux.svg" alt="Linux" width="26" height="26"> | **Linux** | `chmod +x lbw-wizard.sh && ./lbw-wizard.sh` |
| <img src="docs/logos/apple.svg" alt="macOS" width="26" height="26"> | **macOS** | `brew install bash` y luego `$(brew --prefix)/bin/bash lbw-wizard.sh` |

El asistente comprueba qué le falta, te lo explica y te ofrece instalarlo. No toca el router hasta que confirmas, y deja una **red de seguridad** que lo revierte solo si algo sale mal.

```mermaid
flowchart LR
    A[ISP 1] --> R[MikroTik con LBW]
    B[ISP 2] --> R
    C[ISP 3 a 6] --> R
    R -->|PCC reparte por equipo y sitio| L[Tu red]
    R -. si una línea cae .-> F[Failover: mueve el tráfico]
```

## Así se ve

El asistente va paso a paso, en español, explicando cada decisión en lugar de pedir datos técnicos sueltos.

| | |
|---|---|
| ![Paso 1](docs/02-paso1-router.png) | ![Paso 2](docs/03-paso2-modo.png) |
| ![Paso 3](docs/04-paso3-proveedores.png) | ![Paso 4](docs/05-paso4-reparto.png) |
| ![Paso 5](docs/06-paso5-papel.png) | ![Paso 7](docs/07-paso7-resumen.png) |

Asistente interactivo que genera la configuración de **balanceo de carga (PCC) + failover recursivo** para routers MikroTik con 2 a 6 proveedores de Internet. Pregunta todo paso a paso, revisa el router antes de tocarlo y genera un `.rsc` listo para importar, más su desinstalador.

> Creado por **Nedual Vargas** ([@NEDUALV](https://youtube.com/@NEDUALV))

## Dos formas de montarlo

El asistente pregunta qué papel hace el equipo:

**Balanceador y router de la LAN (todo en uno).** Él reparte las líneas, hace NAT, firewall y DNS, y los equipos cuelgan de él. Es lo normal en casa o en una oficina. Puede usar una LAN que ya exista (el bridge de fábrica, por ejemplo) o **crearla**: bridge, IP, pool y servidor DHCP. Si el router no tiene servidor DHCP, como pasa en un CHR o tras un reset sin configuración, el asistente propone crearla.

**Solo balanceador, delante de otro router.** Pensado para WISP: este equipo reparte las líneas y hace el único NAT del camino; el router de abajo lleva las colas simples, el PPPoE y los clientes.

En modo automático solo eliges dos puertos (el de cada router) y el asistente hace el resto:

- Pone la IP del enlace en una **red /30 que no choque** con ninguna otra del router (por defecto `10.255.255.0/30`; el balanceador es `.1` y el router de abajo `.2`).
- Levanta un DHCP que le entrega esa IP, el gateway y el DNS al router de abajo.
- Enruta de vuelta todo el espacio privado (10.x, 172.16-31.x, 192.168.x), para cubrir cualquier pool de clientes presente o futuro.
- Genera `lbw-router2.rsc`, que deja ese router en ruteo puro, y `lbw-router2-remove.rsc`, que lo devuelve a como estaba.

Si tus clientes usan IP públicas, el modo manual te deja indicar la IP del enlace y las subredes exactas.

> El router de abajo **no debe hacer NAT**. Si enmascara, todas las conexiones llegan al balanceador con una sola IP de origen y el reparto por equipo deja de funcionar.

Las colas simples no se ven afectadas: clasifican por IP de cliente, no por marcas de ruteo. Si usas queue tree con packet-marks en `prerouting`, revisa que tus reglas de marcado queden antes de las de LBW, porque las de `mark-routing` llevan `passthrough=no`.

## Qué hace

**Balanceo y failover**

- Balanceo PCC con reparto según la velocidad contratada de cada línea, y 3 clasificadores explicados en español (por equipo, por equipo+sitio, por conexión)
- Modo solo failover con orden de prioridad
- Failover recursivo con **doble probe por ISP**: la línea solo se da por caída si fallan los dos
- Probes separados de los DNS, para que una caída de probe no deje sin resolución
- Cada tabla de ISP tiene a las demás líneas de respaldo, en orden
- **Fijar equipos o sitios a una línea**: bancos, VoIP, cámaras o un cliente que necesita siempre la misma IP pública. Acepta IP, redes y dominios. Si esa línea cae, el failover igual los mueve

**Interfaces y red**

- Renombra las interfaces conservando el nombre original y agregando `_ISP1`, `_ISP2`… Todas las reglas usan **interface lists**, así que puedes renombrar después sin romper la salida
- Soporta DHCP, IP fija, PPPoE (incluso sobre VLAN del ISP) e interfaces que ya traen su salida (LTE, túneles)
- Saca del bridge el puerto que vayas a usar como WAN, y el desinstalador lo devuelve
- Mete las WAN y la LAN también en las listas `WAN` y `LAN` de fábrica, para que el firewall de fábrica siga funcionando

**Seguridad**

- Firewall básico equivalente al de fábrica de MikroTik, en `input` y en `forward`. Las reglas que aceptan van arriba; las que descartan desde la WAN van al final, para no tapar tus reglas de VPN o port forwards
- **Endurece los servicios**: apaga telnet, ftp, www, api, api-ssl, reverse-proxy, el servidor de bandwidth-test y SMB, y deja SSH y Winbox solo desde las redes de administración (incluida la IP desde la que corres el asistente)
- Si no activas la protección general, igual bloquea el DNS del router desde Internet

**Operación**

- Monitor cada 10 s que limpia las conexiones de la línea caída y avisa por log y, opcionalmente, por Telegram. Espera 60 s tras el arranque para no dar falsas caídas en cada reinicio
- **Log en disco** (`lbw-log`): los eventos de LBW sobreviven a los reinicios
- **Hora por NTP y zona horaria**, para que los eventos del failover se lean sin confusiones
- **Comando de estado** en el router: `/system script run lbw-status`
- Red de seguridad configurable: si no confirmas a tiempo, el router se revierte solo
- Desinstalador que devuelve todo a como estaba (ver la tabla de abajo)

**Antes de tocar nada**

- Detecta si es un **CHR** (virtual) o un **RouterBOARD** físico y adapta las opciones: en CHR no ofrece el reset de fábrica (no tiene) y avisa si la licencia es *free*
- Auditoría del router: FastTrack, rutas por defecto, DHCP clients que instalan su propia ruta, mangle ajeno, tablas de ruteo, NAT sin lista, firewall incompleto, servidor DHCP, hotspot, PPP server, colas y rollbacks pendientes
- Tres formas de arrancar: sobre la configuración actual, con reset de fábrica o con reset total

## Probado en

| Equipo | RouterOS | Montaje | Qué se probó |
|---|---|---|---|
| CHR en EVE-NG (2 ISP simulados) | 7.17 | todo en uno, LAN creada | failover por caída de enlace y recuperación, sin cortes en un ping continuo; lease perdido y recuperado; reinicio |
| hEX RB750Gr3 | 7.24.5 | solo balanceador, 3 ISP | import completo sobre la configuración de fábrica |

En RouterOS 7.24 se probaron en equipo real el endurecimiento de servicios, el log en disco y la instalación y desinstalación completas (v3.1.2). El menú inicial, la comprobación de requisitos y la configuración guardada (v3.2) pasan las pruebas con un router simulado y están pendientes de prueba en equipo real.

## Requisitos

- MikroTik con **RouterOS v7**
- Linux o macOS con **bash 4+**, o Windows 10/11 con el PowerShell que ya trae (ver [En Windows](#en-windows))
- Necesarios: `ssh`, `scp`, `awk`, `sed`, `grep`, `tput`, `mktemp`
- Recomendados: `python3` (valida el `.rsc` antes de subirlo) y `sshpass` (escribes la contraseña del router una sola vez)

No hace falta instalarlos a mano: al arrancar, el asistente comprueba qué tienes. Si está todo, muestra una línea y sigue. Si falta algo, te dice para qué sirve, te muestra el comando exacto de tu sistema y te pregunta si lo instala. Nunca usa `sudo` (o `doas`) sin tu confirmación.

| Gestor | Distribuciones |
|---|---|
| `dnf` | Fedora, RHEL, Rocky, Alma (8 en adelante) |
| `yum` | CentOS/RHEL 7 (sshpass viene de EPEL) |
| `rpm-ostree` | Fedora Silverblue, Kinoite y otras inmutables (hay que reiniciar) |
| `apt` | Debian, Ubuntu, Mint, Pop!_OS, Kali |
| `pacman` | Arch, Manjaro, EndeavourOS |
| `zypper` | openSUSE, SLES |
| `apk` | Alpine (instala `bash` antes: `apk add bash`) |
| `xbps` | Void |
| `brew` | macOS |

En otras (Gentoo, NixOS…) te dice qué falta para que lo instales tú. Si tu `scp` es anterior a OpenSSH 9 y no conoce la opción `-O`, el asistente lo detecta y la quita.

## En Windows

En Windows el asistente corre **en PowerShell nativo**: no necesita WSL, Git Bash, Python ni permisos de administrador. Es una versión del mismo asistente, con los mismos pasos y textos, y genera el mismo `.rsc` que la de bash (se comprueba byte a byte con 18 perfiles de prueba).

1. Descarga el [ZIP para Windows](https://github.com/NedualV/lbw-wizard/releases/latest/download/lbw-wizard-windows.zip) (también está en *Releases → Assets*) y descomprime **todo** en una carpeta local.
2. Haz doble clic en `lbw-wizard.bat`.

El `.bat` solo abre `windows\lbw-wizard.ps1`. Los `.rsc` y el perfil quedan en la carpeta del `.bat`.

- **Requisito:** el Cliente OpenSSH (`ssh.exe` y `scp.exe`), que ya viene activo en Windows 10 y 11 recientes. Compruébalo con `ssh -V` en CMD. Si falta: Configuración → Aplicaciones → Características opcionales → Agregar → Cliente OpenSSH. El asistente también te lo explica.
- **Contraseña del router:** la pide el propio `ssh` en la consola. No se guarda en ningún archivo.
- **Carpetas de red** (Parallels, VMware, NAS): CMD no las admite como carpeta actual; el `.bat` trabaja en una copia local y devuelve los `.rsc`.
- **Símbolos:** en la consola clásica de Windows 10 el asistente usa un juego de símbolos básico para que no salgan cuadritos; en Windows Terminal usa el completo. Se puede forzar con la variable `LBW_UNICODE=1` o `LBW_SAFE=1`.
- **Estado:** probado en Windows 10 (VMware), conectado a un MikroTik hEX con RouterOS 7.24: el menú, los símbolos y la lectura del router funcionan. Si algo falla en tu equipo, abre un issue con una captura de pantalla completa.
- El asistente de bash (`lbw-wizard.sh`) sigue siendo la versión para Linux y macOS.

## Uso

Un solo archivo, sin dependencias más allá de bash y ssh:

```bash
chmod +x lbw-wizard.sh && ./lbw-wizard.sh
```

En cualquier pregunta puedes pulsar **Esc** o **←** para volver a la anterior y corregir.

### Qué pasa al arrancar

1. Comprueba los requisitos (ver arriba).
2. Se conecta al router **una sola vez**: detecta el equipo y las interfaces, revisa qué choca con el balanceo y busca una configuración guardada. También puedes trabajar en modo manual, sin conexión.
3. Te muestra el menú **¿Qué quieres hacer?**:

| Opción | Qué hace |
|---|---|
| Configurar / Reconfigurar balanceo y failover | El asistente de 7 pasos. Si LBW ya está instalado, lo reemplaza. |
| Revisar el router | Solo diagnóstico: equipo, qué choca con el balanceo, si LBW está instalado y si hay un rollback pendiente. No cambia nada. |
| Ver el estado de LBW | Ejecuta `lbw-status` y muestra los últimos eventos LBW. |
| Desinstalar LBW | Backup previo y un desinstalador recién generado por esta versión (no el que haya en el router). |
| Validar un `.rsc` de esta carpeta | Sin conexión. |
| Volver a leer el router | Por si cambiaste algo en Winbox mientras tanto. |

### Configuración guardada

Al generar, el asistente guarda tus respuestas en `lbw-perfil-<nombre del router>.conf` en tu carpeta, y en el router como `lbw-perfil.conf`. La próxima vez que te conectes a ese router te ofrece:

- **Usar esta configuración:** precarga todas las respuestas; solo das Enter en lo que no cambia.
- **Reaplicarla tal cual:** va directo al resumen para revisarla y aplicarla.
- **Empezar de cero.**

No guarda contraseñas PPPoE ni el token de Telegram. Al reconfigurar, si dejas vacía la contraseña PPPoE, se conserva la que ya tiene el router. El archivo no se ejecuta: se lee línea a línea y solo se aceptan claves conocidas con valores válidos, así que un perfil alterado en el router no puede ejecutar nada en tu PC. En modo manual, el asistente te ofrece los perfiles de tu carpeta.

Luego, si no lo aplicaste desde el asistente, en el router (Winbox → New Terminal, con Safe Mode, Ctrl+X):

```
/import file-name=lbw-XXXX.rsc verbose=yes
```

Para revertir:

```
/import file-name=lbw-remove.rsc
```

En modo solo balanceador, en el router de abajo:

```
/import file-name=lbw-router2.rsc verbose=yes
/import file-name=lbw-router2-remove.rsc verbose=yes   # para revertir
```

### Referencia

<details>
<summary><b>Qué cambia en el router</b> <sub>tabla de lo que crea y cómo se revierte</sub></summary>

Todo lo que crea LBW lleva un comentario que empieza por `LBW`. Lo que **aparta** de tu configuración lo marca con `PRE-LBW`, para que el desinstalador sepa devolverlo.

| Qué | Cómo lo deja | Marca | El desinstalador… |
|---|---|---|---|
| Interfaces WAN | renombradas `etherX_ISPn` | comentario `LBW:WANn:was=etherX` | devuelve el nombre |
| Puertos WAN que estaban en un bridge | fuera del bridge | address-list `LBW-restore` | los devuelve al bridge |
| DHCP client de cada WAN | sin ruta por defecto, con script que mueve las probes | `LBW:NEW` o `LBW:WANn:adr=…` | lo borra o lo restaura |
| Otros DHCP client con ruta por defecto | distancia 200 (último recurso) | `PRE-LBW-DIST:` | devuelve la distancia |
| Rutas por defecto fijas | deshabilitadas | `PRE-LBW:` | las reactiva |
| NAT masquerade anterior | deshabilitado; se pone uno con `out-interface-list` | `PRE-LBW:` | lo reactiva |
| FastTrack | deshabilitado | `PRE-LBW:` | lo reactiva |
| Rutas, tablas, mangle, NAT y firewall de LBW | nuevos | `LBW:` | los borra |
| LAN creada (bridge-lan, IP, pool, DHCP) | nueva | `LBW:lan` | la borra y devuelve los puertos |
| Enlace del modo balanceador | IP, pool, DHCP y rutas de vuelta | `LBW:link`, `LBW:downstream` | los borra |
| Servicios del router | apagados o limitados | address-list `LBW-restore` (`LBW:svc:`) | los devuelve como estaban |
| Log en disco | acción `lbwdisk` | por nombre | la quita (los archivos `lbw-log` se conservan) |
| Configuración guardada | archivo `lbw-perfil.conf` | por nombre | lo borra (la copia de tu PC se conserva) |
| DNS del router | servidores elegidos | — | no se revierte |
| NTP y zona horaria | activados | — | no se revierte (es inocuo) |

</details>

<details>
<summary><b>Qué no toca</b></summary>

Port forwards (dst-nat), VPN, colas simples y queue tree, leases estáticos, usuarios, IPv6 y reglas de firewall propias. El asistente sí te avisa si algo de eso puede chocar.

</details>

<details>
<summary><b>Fijar equipos o sitios a una línea</b></summary>

El asistente pregunta, para cada línea, qué equipos, redes o dominios deben salir siempre por ella. Después puedes añadir más sin volver a correrlo:

```
/ip firewall address-list add list=LBW-fijar-WAN1 address=192.168.88.50
/ip firewall address-list add list=LBW-fijar-WAN2 address=bancobhd.com.do
```

Un equipo de la LAN en la lista sale siempre por esa línea; un sitio (IP pública o dominio) se visita siempre por esa línea. Si la línea cae, esas conexiones pasan a la siguiente, como las demás.

</details>

<details>
<summary><b>Comando de estado</b></summary>

```
/system script run lbw-status
```

Muestra, por cada línea: si está en línea, su gateway, cuántas conexiones lleva y cuántos elementos fijados tiene.

</details>

<details>
<summary><b>Validación automática</b></summary>

Cada `.rsc` que genera el asistente pasa por un validador estático antes de subirse al router: comprueba balance de comillas, paréntesis y llaves, constructores que RouterOS v7 rechaza (como `[:tobool $bound]`, que devuelve nil), y referencias cruzadas (que cada `routing-table` exista, que cada `interface-list` y `address-list` esté creada, y que los restos del PCC cubran todas las partes). Si no pasa, el asistente no sube nada.

El validador va embebido en el propio `lbw-wizard.sh`: no hay archivos extra que descargar. Si falta `python3`, el asistente lo avisa y sigue sin validar.

No sustituye una prueba en un router real, pero atrapa lo que el import rechazaría.

</details>

<details>
<summary><b>La red de seguridad</b></summary>

Al aplicar con la opción recomendada, el asistente arma en el router un scheduler `lbw-rollback`. Si no confirmas **en la terminal del asistente** dentro del plazo que elegiste, el router importa `lbw-remove.rsc` solo y deshace todo.

Si cierras el asistente, se te cae el SSH o importas a mano, desármala tú:

```
/system scheduler remove [find where comment="ROLLBACK-LBW"]
```

</details>

<details>
<summary><b>Comprobaciones</b></summary>

```
/system script run lbw-status
/ip route print where comment~"LBW"
/ip firewall mangle print stats where comment~"PCC"
/log print where message~"LBW"
```

Desde un equipo de la LAN, para ver las IP públicas en uso:

```bash
for i in $(seq 1 30); do curl -4 -s --max-time 10 https://ifconfig.me; echo; done | sort | uniq -c
```

Para simular la caída de una línea:

```
/ip route disable [find where comment="LBW:WAN1:PROBE"]
```

</details>

## Avisos y limitaciones

- **Solo IPv4.** IPv6 no se toca.
- En modo balanceo se desactiva **FastTrack**: es incompatible con el policy routing. En equipos modestos (hEX, hAP) baja el máximo de Mbps; revisa la tabla *Test results* de tu modelo en mikrotik.com.
- **Se reparten conexiones, no megas.** Una sola descarga usa una sola línea; la suma se nota con varios equipos o descargas en paralelo.
- Más de 2 partes de reparto pueden causar pérdida de paquetes de subida en WebRTC (Zoom, Teams, Discord, juegos) si repartes por conexión, porque una misma aplicación puede salir por dos IP públicas distintas. El asistente lo avisa y ofrece partes iguales; repartir por equipo lo evita.
- **Los módems de los ISP no deben compartir subred** (por ejemplo, dos en 192.168.1.x). Si dos WAN reciben la misma red, chocan. Cambia la LAN de uno de los módems.
- **CHR con licencia free**: cada interfaz queda limitada a 1 Mbps de subida. Sirve para probar el failover y el reparto, no para medir velocidad.
- Pruébalo primero en laboratorio (CHR) antes de llevarlo a un cliente.

## Licencia y autoría

Copyright © 2026 Nedual Vargas.
Licenciado bajo **GNU GPL v3 o posterior** — ver [LICENSE](LICENSE) y [NOTICE](NOTICE).
Puedes usarlo, modificarlo y compartirlo **conservando la autoría original** y publicando tus cambios bajo la misma licencia.
