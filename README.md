# NileLog — Enterprise Multi-Branch WAN & Failover Lab

An original **CCNP-level GNS3 networking lab** simulating **NileLog**, a multi-site enterprise logistics company with headquarters in **Cairo (`CAI` + `CAI-CORE`)** and branch offices in **Alexandria (`ALX`)**, **Dubai (`DUI`)**, and **Giza (`GIZ`)**.

Built hop by hop across **8 tested layers** (`7 Routers · 4 Sites · 2 DMVPN Clouds · AES-256 IPsec`), paired with a **Bash automation script** (`scripts/backup.sh`) to back up configurations and run verification commands across all routers via GNS3 console ports.

---

## Architecture & Topology

![NileLog GNS3 Topology](images/topology.jpg)

```mermaid
flowchart TB
    subgraph Internet["Simulated Internet (eBGP)"]
        ISP1["ISP1 (AS 100)<br/>Lo0: 8.8.8.8/32"]
        ISP2["ISP2 (AS 200)<br/>Lo0: 1.1.1.1/32"]
        ISP1 <-->|"s0/0 - s0/0<br/>192.0.2.0/30"| ISP2
    end

    subgraph HQ["Cairo HQ (Split Edge / Core)"]
        CAI["CAI (Hub / Edge)<br/>DMVPN Hub | NAT | IP SLA<br/>Lo0: 10.255.0.1"]
        CAICORE["CAI-CORE<br/>Internal OSPF Area 0<br/>Lo0: 10.255.0.2"]
        PC1["PC1 (Cairo LAN)<br/>10.1.10.10/24"]
        CAI <-->|"10.1.0.0/30"| CAICORE
        CAICORE --- PC1
    end

    subgraph Branches["Branch Spokes (Local Breakout + Dual-Cloud DMVPN)"]
        ALX["ALX (Alexandria)<br/>Lo0: 10.255.0.3<br/>LAN: 10.2.10.0/24 (PC3 .10)"]
        DUI["DUI (Dubai)<br/>Lo0: 10.255.0.4<br/>LAN: 10.3.10.0/24 (PC4 .10)"]
        GIZ["GIZ (Giza)<br/>Lo0: 10.255.0.5<br/>LAN: 10.4.10.0/24 (PC2 .10)"]
    end

    ISP1 <-->|"198.51.100.0/30"| CAI
    ISP2 <-->|"198.51.100.4/30"| CAI
    ISP1 <-->|"203.0.113.0/30"| ALX
    ISP2 <-->|"203.0.113.4/30"| DUI
    ISP2 <-->|"203.0.113.8/30"| GIZ

    CAI -.->|"Tunnel0 (172.16.0.0/24, Cost 10, broadcast)<br/>Tunnel1 (172.16.1.0/24, Cost 100, point-to-multipoint)<br/>IPsec AES-256 + SHA"| ALX
    CAI -.->|"Dual-Cloud DMVPN + OSPF"| DUI
    CAI -.->|"Dual-Cloud DMVPN + OSPF"| GIZ
```

---

## 8-Step Implementation Roadmap

Each layer was verified before moving to the next:

| # | Step | What It Achieves | Proof |
| :-: | :--- | :--- | :--- |
| 1 | **Base addressing** | Every link up/up, neighbors reachable | `show ip int brief` |
| 2 | **eBGP: ISP1 ↔ ISP2** | The two ISPs behave like the Internet | `show ip route` (`B` routes) |
| 3 | **OSPF in Cairo** | `CAI` and `CAI-CORE` share routes (`router-id = Lo0`) | `show ip ospf neighbor` |
| 4 | **NAT + default routes** | Every LAN reaches `8.8.8.8` / `1.1.1.1` | `show ip nat translations` |
| 5 | **DMVPN (`Tunnel0`)** | Sites talk privately, spoke-to-spoke | `show dmvpn`, `trace` |
| 6 | **IP SLA failover** | Dead Internet detected, traffic reroutes | `show track 1` |
| 7 | **IPsec on the tunnel** | Overlay traffic is encrypted (`AES-256` / `SHA`) | `show crypto ipsec sa` |
| 8 | **Dual-cloud (`Tunnel1`)** | Hub survives losing `ISP1` uplink (`f1/0`) | `show dmvpn` (2 tunnels) |

### Key Design Highlights
- **Split HQ Design (`CAI` + `CAI-CORE`):** Separates WAN/DMVPN/NAT/IP SLA edge processing from internal LAN routing.
- **Simulated Internet (eBGP):** `ISP1` (AS 100) and `ISP2` (AS 200) exchange public WAN prefixes (`198.51.100.x`, `203.0.113.x`, `8.8.8.8/32`, `1.1.1.1/32`) without advertising private `10.x.x.x` subnets.
- **Dual-Cloud DMVPN Phase 2 + IPsec:**
  - `Tunnel0` (`172.16.0.0/24`, `network-id 1`, `tunnel key 100`, OSPF `broadcast`, `cost 10`) anchored on `CAI` `FastEthernet1/0` (`ISP1`).
  - `Tunnel1` (`172.16.1.0/24`, `network-id 2`, `tunnel key 101`, OSPF `point-to-multipoint`, `cost 100`) anchored on `CAI` `FastEthernet0/1` (`ISP2`). *(Kept as built in the baseline snapshot.)*
  - Protected with ISAKMP (`AES-256`, `DH Group 5`, pre-shared key) and IPsec Transport Mode (`esp-aes 256 esp-sha-hmac`, `shared` on spokes).
  - `ip mtu 1400` and `ip tcp adjust-mss 1360` prevent GRE/IPsec fragmentation.
- **IP SLA Failover & Route-Map NAT:**
  - On `CAI`, `ip sla 1` (`icmp-echo 8.8.8.8`) + `track 1 rtr 1 reachability` (`delay down 10 up 20`) monitors `ISP1` and fails over to the floating static default via `ISP2` (AD `250`), with `route-map NAT-ISP1` / `NAT-ISP2` selecting the active NAT exit interface.
  - `CAI` injects a default route into OSPF (`default-information originate`); branches use local static defaults for direct breakout and host routes (`198.51.100.6`) to prevent recursive routing on `Tunnel1`. *(In the saved `configs/*.cfg` snapshot, `track 1` is active on `CAI`; branch `ip sla` failover commands are documented as Step 6 in the baseline guide.)*

---

## IP Addressing Plan

### WAN / ISP & HQ Links (`/30`)
| Link | Network | Side A | Side B |
| :--- | :--- | :--- | :--- |
| `ISP1 ↔ ISP2` | `192.0.2.0/30` | `ISP1 s0/0` = `.1` | `ISP2 s0/0` = `.2` |
| `ISP1 ↔ CAI` | `198.51.100.0/30` | `ISP1 f0/0` = `.1` | `CAI f1/0` = `.2` |
| `ISP2 ↔ CAI` | `198.51.100.4/30` | `ISP2 f0/0` = `.5` | `CAI f0/1` = `.6` |
| `ISP1 ↔ ALX` | `203.0.113.0/30` | `ISP1 f0/1` = `.1` | `ALX f0/1` = `.2` |
| `ISP2 ↔ DUI` | `203.0.113.4/30` | `ISP2 f0/1` = `.5` | `DUI f0/1` = `.6` |
| `ISP2 ↔ GIZ` | `203.0.113.8/30` | `ISP2 f1/0` = `.9` | `GIZ f0/1` = `.10` |
| `CAI ↔ CAI-CORE` | `10.1.0.0/30` | `CAI f0/0` = `.1` | `CAI-CORE f0/1` = `.2` |

### LANs & Loopbacks
| Site / Router | LAN | Gateway | PC (VPCS) | Loopback0 |
| :--- | :--- | :--- | :--- | :--- |
| Cairo (`CAI` / `CAI-CORE`) | `10.1.10.0/24` | `10.1.10.1` | `PC1` = `.10` | `CAI` `10.255.0.1` · `CAI-CORE` `10.255.0.2` |
| Alexandria (`ALX`) | `10.2.10.0/24` | `10.2.10.1` | `PC3` = `.10` | `10.255.0.3` |
| Dubai (`DUI`) | `10.3.10.0/24` | `10.3.10.1` | `PC4` = `.10` | `10.255.0.4` |
| Giza (`GIZ`) | `10.4.10.0/24` | `10.4.10.1` | `PC2` = `.10` | `10.255.0.5` |
| `ISP1` / `ISP2` | — | — | — | `8.8.8.8` (AS 100) / `1.1.1.1` (AS 200) |

### DMVPN Overlay
| Router | `Tunnel0` (`ISP1` cloud) | `Tunnel1` (`ISP2` cloud) | Public (NBMA) Address |
| :--- | :--- | :--- | :--- |
| `CAI` (Hub) | `172.16.0.1` | `172.16.1.1` | `198.51.100.2` (`f1/0`) / `198.51.100.6` (`f0/1`) |
| `ALX` | `172.16.0.2` | `172.16.1.2` | `203.0.113.2` |
| `DUI` | `172.16.0.3` | `172.16.1.3` | `203.0.113.6` |
| `GIZ` | `172.16.0.4` | `172.16.1.4` | `203.0.113.10` |

> **Security Note:** Pre-shared keys in [`configs/`](configs/) (`crypto isakmp key system`) are strictly lab-only placeholders used inside an isolated GNS3 environment.

---

## Repository Structure

```text
.
├── configs/
│   ├── CAI.cfg          # Cairo Edge (DMVPN Hub, Dual-ISP, IP SLA, Route-Map NAT)
│   ├── CAI-CORE.cfg     # Cairo Core (Internal OSPF Area 0 & HQ LAN)
│   ├── ALX.cfg          # Alexandria Branch Spoke
│   ├── DUI.cfg          # Dubai Branch Spoke
│   ├── GIZ.cfg          # Giza Branch Spoke
│   ├── ISP1.cfg         # Simulated ISP1 (BGP AS 100)
│   └── ISP2.cfg         # Simulated ISP2 (BGP AS 200 - baseline reference)
├── images/
│   └── topology.jpg     # GNS3 logical topology diagram
├── topology/
│   └── NileLog-Lab-Baseline.gns3  # GNS3 project topology file
├── scripts/
│   ├── backup.sh        # Bash automation script for backups & bulk show commands
│   └── routers.txt      # GNS3 router names & local console ports
└── docs/
    └── troubleshooting.md  # Lab troubleshooting log, known limits & test matrix
```

---

## Bash Automation (`scripts/backup.sh`)

`scripts/backup.sh` connects to each router listed in `scripts/routers.txt` over GNS3 local TCP console ports (`127.0.0.1`), disables terminal pagination (`terminal length 0`), strips `--More--` and non-printable characters, and saves timestamped output under `backup_YYYYMMDD_HHMM/`.

```bash
cd scripts

# Back up running-config from all routers (default command)
./backup.sh

# Run any custom verification command across all 7 routers
./backup.sh "show ip ospf neighbor"
./backup.sh "show dmvpn"
./backup.sh "show ip interface brief"
```

---

## Test Matrix

| Test | Command | Expected Result |
| :--- | :--- | :--- |
| Spokes registered | `show dmvpn` (hub) | 3 spokes `UP`, type `D`, on both tunnels |
| OSPF neighbors | `show ip ospf neighbor` | All neighbors `FULL` |
| Direct spoke path | `trace 10.3.10.10` (`PC3 → PC4`) | `ALX → 172.16.0.3 → PC4` (no hub hop) |
| Track status | `show track 1` | `Reachability is Up` |
| Internet failover | `shutdown Loopback0` on `ISP1` | `CAI` exits via `ISP2`; branches fail over when tracked |
| Fail-back | `no shutdown`, wait 30 s | Traffic returns to primary path |
| Encryption | `show crypto ipsec sa` | `encaps` / `decaps` counters increment |
| Hub uplink loss | `shutdown f1/0` on `CAI` | Routes move to `Tunnel1`, pings continue working |

See [`docs/troubleshooting.md`](docs/troubleshooting.md) for the full troubleshooting log and known design limits.
