# Compatible Routers & Network Behavior

## 1. Compatible Tenda Router Models

Because Tenda reuses the same `GoAhead-Webs` + `/goform/` web firmware architecture (`deviceStastics`, `getQos`, `setQos`, `ecos_pw`) across many models, `TendaRouterAdapter` covers more than just the F3:

| Compatibility Tier | Tenda Models | Notes |
| :--- | :--- | :--- |
| **Direct Drop-In (Same Single-Band Firmware)** | **F3** *(verified live on `V12.01.01.42_multi`)*, **N301**, **F6**, **F9**, **FH456** | Same `V12.x` single-band 2.4 GHz `GoAhead-Webs` `/goform/` endpoints (`getStatus`, `getQos`, `setQos`, `getWifi`, `setWifi`, `sysReboot`). |
| **Mostly Compatible (Dual-Band AC Series)** | **AC5**, **AC6**, **AC7**, **AC8**, **AC10**, **AC10U**, **AC11**, **AC15**, **AC18**, **AC23** | Status, live speeds, Devices, speed limits, and blocking use the same `/goform/getStatus` + `/goform/getQos` + `/goform/setQos` schema. **Minor differences:** dual-band Wi-Fi uses separate 2.4 GHz & 5 GHz keys (`wifiSSID_5G` / `wifiPwd_5G`) in `getWifi`/`setWifi`, and some v15/v16 builds hash `/login/Auth` passwords with MD5 instead of Base64. |
| **Partial / Varies by Firmware (Wi-Fi 6)** | **AX3**, **RX2 Pro**, **RX3**, **TX2 Pro**, **TX3**, **AX12** | Some builds retain `/goform/getStatus` & `/goform/getQos`, while newer builds switch to JSON `/goform/module` endpoints and different login hashing. |
| **Not Compatible (App-Only Mesh)** | **Nova MW3**, **MW5**, **MW6**, **MX3**, **MX6** | Managed via Tenda's mobile app protocol rather than a local `/goform/` web admin panel. |

---

## 2. Behavior on Other Routers & Mobile Hotspots

### Other Routers (TP-Link, PTCL, StormFiber, Nayatel, Huawei/ZTE ONTs)
- **Current behavior:** iNetwork auto-detects the active gateway IP (e.g. `192.168.1.1` or `192.168.100.1`), fingerprints the router via HTTP + ARP OUI, caches the compatibility result keyed by Gateway MAC (`RouterCompatibilityCache`), and displays `UnsupportedRouterView` on router-dependent pages (while **Current Usage** and **Settings** remain usable).
- **ISP-branded fiber ONTs:** Even when an ISP router (PTCL, StormFiber, Nayatel, Transworld) has no consumer brand on the casing, the hardware inside is typically **Huawei**, **ZTE**, **FiberHome**, or **Nokia** — each requiring its own `RouterAdapter`.
- **Planned path for future support:**
  1. Add a **Universal Local Fallback** (using `network-diagnostics-service.swift` ARP + Bonjour/mDNS + OUI lookup) so unknown routers still display discovered devices (without per-device live speeds or hardware QoS limits).
  2. Add dedicated `RouterAdapter` implementations per router family (`TpLinkRouterAdapter`, `HuaweiOntAdapter`, `ZteOntAdapter`) with automatic fingerprinting.

### Mobile Hotspots (iPhone / Android)
- **Current behavior:** `NWPathMonitor` detects the hotspot's real gateway IP (e.g. `172.20.10.1` or `10.x.x.x`) instead of showing a stale `192.168.0.1`, and displays the Mobile Hotspot state (while **Current Usage** and **Settings** continue working normally).
- **Can iNetwork list, block, or throttle hotspot devices?** **No.** iPhone and Android mobile hotspots do not expose a router web admin API, and both mobile OSes lock client blocking and bandwidth limiting strictly inside the phone itself.
