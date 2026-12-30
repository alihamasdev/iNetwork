# Tenda F3 API Routes & Firmware Quirks

All requests are sent over plain HTTP to `http://<routerHost>` (auto-detected from the macOS default gateway, e.g. `192.168.0.1`) via `TendaRouterAdapter` ([tenda-adapter.swift](../sources/inetwork/services/tenda-adapter.swift)).

---

## 1. Active API Routes

Only endpoints actively called by iNetwork are listed below:

| Method | Endpoint | Where Used | What We Send | What We Get Back |
| :--- | :--- | :--- | :--- | :--- |
| `POST` | `/login/Auth` | `TendaRouterAdapter` (auth retry on 302/401/HTML) | `password=<base64>` | Session cookie (`ecos_pw`) |
| `GET` | `/goform/getStatus?random=<r>&modules=internetStatus,deviceStatistics` | **Status** (`dashboard-view.swift`), Sidebar badge (`network-store.swift`) | Random cache-buster + module names | Internet connectivity (`wanConnectStatus`), online/blocked counts, live total down/up KB/s |
| `GET` | `/goform/getQos?random=<r>&modules=localhost,onlineList,blackList` | **Devices** (`devices-list-view.swift`), **Saved Devices** (`saved-devices-view.swift`), Background Monitor (`inetwork-app.swift`) | Random cache-buster + module names | `localhost` (this Mac's IP), `onlineList` (MAC, IP, hostname, remark, speeds, limits, access), `blackList` |
| `POST` | `/goform/setQos` | **Devices**, **Saved Devices**, **Edit Device** (`device-detail-sheet.swift`), auto-restore (`network-store.swift`) | `module1=qosList&qosList=<rows>` (`hostname\tremark\tmac\tupLimit\tdownLimit\taccess`, `38528` = Unlimited) | JSON `errCode` (`0` / `100` = success) |
| `GET` | `/goform/getWifi?random=<r>&modules=wifiEn,wifiBasicCfg,wifiAdvCfg,wifiPower` | **Wireless** (`wifi-settings-view.swift`) | Random cache-buster + module names | Wi-Fi enabled flag, SSID, security mode, password, hide SSID, channel, bandwidth, transmit power |
| `POST` | `/goform/setWifi` | **Wireless** (`wifi-settings-view.swift`) | `module1=wifiEn`, `module2=wifiBasicCfg`, `module3=wifiAdvCfg`, `module4=wifiPower` + field values | Save confirmation |
| `GET` | `/goform/getWAN?random=<r>&modules=lanCfg,wanBasicCfg,wanAdvCfg,internetStatus` | **Internet** (`internet-settings-view.swift`), **Remote Access** (`remote-access-view.swift`, `wanBasicCfg` only) | Random cache-buster + module names | LAN/DHCP pool, WAN profiles (`pppoe`, `pppoe2`, `static`, `dhcp`, `pptp`, `l2tp`), `macHost`, live `wanConnectStatus` |
| `POST` | `/goform/setWAN` | **Internet** (`internet-settings-view.swift`) | `module1=wanBasicCfg`, `wanType`, `ipType`, plus profile fields | JSON `errCode` (`0` / `100` = success) |
| `POST` | `/goform/setMacClone` | **Internet** (`internet-settings-view.swift`, on status code `0205`) | `module1=wanAdvCfg`, `macClone=clone`, `wanMAC=<macHost>` | JSON `errCode` (`0` = success) |
| `GET` | `/goform/getNAT?random=<r>&modules=staticIPList,lanCfg` | **Static IP** (`static-ip-view.swift`), **Edit Device**, **Devices** / **Saved Devices** pin indicator | Random cache-buster + module names | Reserved Static IPs (`staticIP`, `staticMac`, `staticRemark`) and live DHCP pool (`lanIP`, `lanDhcpStartIP`, `lanDhcpEndIP`) |
| `GET` | `/goform/getNAT?random=<r>&modules=portList,lanCfg` | **Port Forwarding** (`port-forwarding-view.swift`) | Random cache-buster + module names | Port forwarding rules (`portList`) and live DHCP pool (`lanCfg`) |
| `POST` | `/goform/setNAT` | **Static IP**, **Port Forwarding**, **Edit Device** | `module1=staticIPList&staticList=<rows>` (`ip\tMAC\tremark\t` joined by `\n`, max 20) or `module1=portList&portList=<rows>` (`ip;inPort;extPort;proto` joined by `~`, max 16) | JSON `errCode` (`0` / `100` = success) |
| `GET` | `/goform/getSysTools?random=<r>&modules=remoteWeb,lanCfg` | **Remote Access** (`remote-access-view.swift`) | Random cache-buster + module names | `remoteWeb` (`remoteWebEn`, `remoteWebType`, `remoteWebIP`, `remoteWebPort`) and `lanCfg` |
| `POST` | `/goform/setSysTools` | **Remote Access** (`module1=remoteWeb`), **Administration** (`module1=softWare`) | `remoteWebEn`, `remoteWebType`, `remoteWebIP`, `remoteWebPort` (`1024`–`65534`), or `autoMaintenanceEn` | JSON `errCode` (`0` / `100` = success) |
| `GET` | `/goform/getSysTools?random=<r>&modules=softWare,wifiRelay` | **Administration** (`router-management-view.swift`) | Random cache-buster + module names | `softVersion`, `autoMaintenanceEn`, `wifiRelayType` |
| `GET` | `/goform/getSysTools?random=<r>&modules=loginAuth` | Startup Keychain sync (`network-store.swift`) | Random cache-buster + module names | `hasLoginPwd` (deletes stale Keychain password if admin password was removed on Tenda Web) |
| `POST` | `/goform/sysReboot` | **Administration** (`router-management-view.swift`) | `module1=sysOperate&action=reboot` | Reboot confirmation |
| `POST` | `/goform/sysRestore` | **Administration** (`router-management-view.swift`) | `module1=sysOperate&action=restore` | Factory reset confirmation |
| `GET` | `/cgi-bin/DownloadCfg/RouterCfm.cfg?<r>` | **Administration** (`router-management-view.swift`) | Random cache-buster | Raw `.cfg` backup binary |
| `POST` | `/cgi-bin/UploadCfg` | **Administration** (`router-management-view.swift`) | Multipart `inportFile` | JSON `errCode` (`100` = success) |
| `GET` | `/cgi-bin/DownloadSyslog/RouterSystem.log?<r>` | **Administration** (`router-management-view.swift`) | Random cache-buster | Raw `.log` file |
| `POST` | `/cgi-bin/upgrade` | **Administration** (`router-management-view.swift`) | Multipart `upgradeFile` | JSON `errCode` (`100` = success) |

---

## 2. Live Tenda F3 Firmware Quirks

Verified against live `http://192.168.0.1` (`Server: GoAhead-Webs`, `HTTP/1.0`, firmware `V12.01.01.42_multi`):

- **No WebSockets / Push:** `GoAhead-Webs` is an embedded HTTP/1.0 server without WebSocket or SSE support, so live speeds use HTTP polling while the window is active.
- **Firmware JSON typo:** `/goform/getStatus` returns literal key `deviceStastics` (missing `i`).
- **Internet connectivity bit:** `internetStatus.wanConnectStatus` character at index 2 (`== "1"`) indicates live internet connectivity (matches Tenda `status.js`).
- **Slimmed status payload:** Requesting only `internetStatus,deviceStatistics` shrinks `/goform/getStatus` from ~898 B to ~276 B (~69% reduction).
- **Unlimited speed sentinel:** Firmware returns `4931584.00` for unlimited; writes expect `38528` KB/s (`AppConfig.tendaUnlimitedKBps`).
- **Hardware limits:** Max **10** blocked devices, max **20** static IP reservations, max **16** port forwarding rules.
- **Full-list QoS writes:** `POST /goform/setQos` replaces the entire QoS table, so `TendaRouterAdapter` always fetches the latest `onlineList` + `blackList` before writing so other devices' limits and blocks are never wiped.
- **Quick Setup detection:** If Tenda redirects or returns HTML referencing `quickset.html` (freshly factory-reset router), `TendaRouterAdapter` throws `RouterError.quickSetupRequired(setupURL:)`, opens `quickset.html` in the default browser, and shows **Router Setup Required** instead of falsely prompting for an admin password.
