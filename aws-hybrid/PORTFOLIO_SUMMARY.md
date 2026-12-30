# NileLog Hybrid Cloud Lab + GNS3 MCP AI Network Assistant

A **3-in-1 portfolio project** combining:
1. **Enterprise Networking (CCNP / GNS3):** Extended the NileLog multi-branch WAN lab with a simulated AWS Virtual Private Gateway (`aws`, `AS 64512`) connected to `ISP1` (`AS 100`) and `ISP2` (`AS 200`) via **eBGP**, and to headquarters (`CAI`) via an **IPsec-protected GRE Site-to-Site VPN (`Tunnel2`)**.
2. **AI / Network Automation (MCP):** Built a **Human-in-the-Loop Python MCP Server** (`stdio` transport, Python 3.14) integrating **GNS3 v2 REST API + live async TCP Telnet consoles** with strict read-only allowlists and mandatory dry-run config previews (`approved=False/True`).
3. **AWS Cloud (Real Deployment):** Deployed a matching, **idempotent** AWS VPC (`10.10.0.0/16`) in `eu-north-1` via Bash + AWS CLI (`aws.sh`), verified with a live `t3.micro` EC2 instance protected by a custom **NACL** and **Security Group**.

---

## Architecture Overview

```mermaid
flowchart LR
    subgraph AI["AI Automation Layer"]
        AGY["Antigravity (MCP Client)"] --> MCP["gns3-network-assistant<br/>Python MCP Server (stdio)"]
    end

    subgraph GNS3["GNS3 Lab: NileLog-Lab-Baseline"]
        CAI["CAI (HQ)<br/>10.1.10.0/24 | Fa1/0: 198.51.100.2<br/>Tunnel0/1 (DMVPN) + Tunnel2 (AWS)"]
        ISP1["ISP1 (AS 100)<br/>S0/1: 192.0.2.5/30"]
        ISP2["ISP2 (AS 200)<br/>S0/1: 192.0.2.9/30"]
        AWSR["aws (Simulated VGW, AS 64512)<br/>S1/1: 192.0.2.6 | S1/0: 192.0.2.10<br/>Lo1: 10.10.1.1/24 | Lo3: 10.10.3.1/24"]

        CAI --- ISP1
        CAI --- ISP2
        ISP1 -- "eBGP (AS 100 ↔ 64512)" --- AWSR
        ISP2 -- "eBGP (AS 200 ↔ 64512)" --- AWSR
        CAI -. "IPsec GRE Tunnel2<br/>172.16.2.1/30 ↔ 172.16.2.2/30<br/>ESP AES-256 + SHA-HMAC" .-> AWSR
    end

    subgraph AWS["Real AWS Cloud (eu-north-1)"]
        VPC["nilelog-aws-vpc<br/>10.10.0.0/16"]
        PUB["Public Subnets<br/>10.10.1.0/24 (1a), 10.10.2.0/24 (1b)<br/>→ nilelog-aws-public-rt → IGW"]
        PRIV["Private Subnets<br/>10.10.3.0/24 (1a), 10.10.4.0/24 (1b)<br/>→ nilelog-aws-private-rt (local only)"]
        EC2["EC2 t3.micro (Test)<br/>10.10.1.198 | NACL + SG"]
        VPC --> PUB
        VPC --> PRIV
        PUB --> EC2
    end

    MCP -- "GNS3 v2 API + Telnet" --> GNS3
```

---

## On-Premises to AWS Hybrid Mapping

| NileLog GNS3 Lab Component | Real AWS Equivalent | Addressing / Details |
|---|---|---|
| `aws` router (`AS 64512`) | **Virtual Private Gateway (VGW)** | Private ASN `64512`, RID `10.255.0.10/32` |
| `CAI` (`Fa1/0`: `198.51.100.2`) | **Customer Gateway (CGW)** | HQ edge router (TEST-NET-2 lab IP) |
| `Tunnel2` (P2P GRE + IPsec) | **Site-to-Site VPN** | `172.16.2.1/30` ↔ `172.16.2.2/30` (ESP AES-256 / SHA-HMAC) |
| `Tunnel0` / `Tunnel1` (mGRE + NHRP) | Redundant Multi-Branch Overlay | Existing DMVPN Hub-to-Spoke (`ALX`, `DUI`, `GIZ`) |
| `Loopback1` (`10.10.1.1/24`) | **Public Subnet (`nilelog-aws-public-1`)** | `10.10.1.0/24` (`eu-north-1a`) |
| `Loopback3` (`10.10.3.1/24`) | **Private Subnet (`nilelog-aws-private-3`)** | `10.10.3.0/24` (`eu-north-1a`) |
| `ACL` / `NAT` (on-prem) | **NACL / Security Groups / IGW / NAT GW** | `nilelog-aws-acl` + `sg-0921146c981bc63b9` |

---

## Verification Evidence

### 1. Python MCP Server (`gns3-network-assistant`)
- **Environment:** Python `3.14.4`, `mcp 2.4.1` (`MCPServer` + `ToolAnnotations` + `ToolError`), `httpx 0.29.0`, pure-stdlib async Telnet client (`ios_console.py`).
- **Tools:** `list_routers`, `run_show` (read-only allowlist), `push_config` (`approved=False` dry-run / `approved=True` apply), `backup_all`.
- **Tests:** 9/9 unit + mock-IOS-console integration tests passed + live stdio handshake verified.
- **Live Backup:** `backup_all` pulled `show running-config` from all **8/8** running routers (`ALX`, `aws`, `CAI`, `CAI-CORE`, `DUI`, `GIZ`, `ISP1`, `ISP2`) — `0 skipped`, `0 failed`.

### 2. GNS3 Underlay, eBGP & IPsec Site-to-Site VPN
- **CDP Cable Discovery:** `aws Serial1/1` ↔ `ISP1 Serial0/1` (`192.0.2.6/30 ↔ 192.0.2.5/30`), `aws Serial1/0` ↔ `ISP2 Serial0/1` (`192.0.2.10/30 ↔ 192.0.2.9/30`).
- **eBGP (`aws`, `AS 64512`):**
  - `192.0.2.5` (`ISP1`, `AS 100`): **Established — 9 prefixes received**
  - `192.0.2.9` (`ISP2`, `AS 200`): **Established — 9 prefixes received**
  - `10.10.0.0/16` is intentionally **not** advertised over public eBGP (routed privately through the IPsec tunnel).
- **Underlay Reachability:** `ping 198.51.100.2 source 192.0.2.6` → **100% (5/5), avg 60 ms**.
- **IPsec Encryption (`show crypto ipsec sa interface Tunnel2` on `aws`):**
  - `esp-256-aes esp-sha-hmac`, `Transport`, **`Status: ACTIVE`**
  - `#pkts encaps/encrypt/digest: 10`, `#pkts decaps/decrypt/verify: 5`, `0 send/recv errors`
- **Tunnel & Private Hybrid Reachability:**
  - `CAI`: `ping 172.16.2.2` → **100% (5/5), avg 64 ms**
  - `aws`: `ping 10.1.10.1 source 10.10.3.1` → **100% (5/5), avg 85 ms**
  - `CAI` interfaces: `Tunnel0`, `Tunnel1`, and `Tunnel2` all **`up/up`**.

### 3. Real AWS Deployment (`eu-north-1`, `aws.sh`)
- Re-running `aws.sh` verified **100% idempotency** (detected existing VPC, subnets, IGW, route tables, and NACL with zero duplicates).
- Live EC2 (`nilelog-aws-test`, `t3.micro`, `eu-north-1a`, private IP `10.10.1.198`) passed **`3/3` status checks**.
- Live reachability from allowed source IP (`<YOUR_PUBLIC_IP>/32`):
  - `ping -c 4 <EC2_PUBLIC_IP>` → **4 transmitted, 4 received, 0% packet loss, avg 90.5 ms**.

#### AWS Console Evidence

![AWS VPC Resource Map](images/aws-vpc-resource-map.png)

![AWS Network ACL Subnet Association](images/aws-nacl-association.png)

![AWS EC2 Running Instance](images/aws-ec2-running.png)

---

## Key Troubleshooting Highlights

1. **GNS3 — Shared IPsec Profile Conflict on `CAI` (`Tunnel0` vs `Tunnel2`):**
   - **Symptom:** Phase 1 (`QM_IDLE ACTIVE`) and inbound decryption worked, but `CAI` dropped all outbound pings on `Tunnel2` (`current outbound spi: 0x0`, `#send errors 10`).
   - **Root Cause:** Both `Tunnel0` (DMVPN mGRE) and `Tunnel2` (AWS P2P GRE) shared `tunnel source FastEthernet1/0` (`198.51.100.2`) and `ipsec profile PROF` without the `shared` keyword.
   - **Fix:** Added `tunnel protection ipsec profile PROF shared` on both `Tunnel0` and `Tunnel2` → pings jumped immediately from `0/5` to **`5/5 (100%)`**.

2. **AWS — NACL Allowed Traffic, Default Security Group Blocked It:**
   - **Symptom:** `ping` to the public EC2 returned `100% packet loss` even though the subnet, IGW, route table, and `nilelog-aws-acl` were all correctly configured.
   - **Root Cause:** The instance launched with the `default` Security Group (which only allows inbound traffic from itself).
   - **Fix:** Added inbound `SSH (TCP 22)` and `All ICMP - IPv4` rules restricted to `<YOUR_PUBLIC_IP>/32` → `ping` succeeded immediately with **`0% packet loss (4/4)`**.

3. **MCP Server — Python 3.14 & `mcp 2.4.1` Compatibility:**
   - Built a pure-stdlib async Telnet client (Python 3.14 removed `telnetlib`).
   - Converted domain errors (`CommandValidationError`, `GNS3Error`, `ConsoleError`) to `ToolError` so MCP clients receive clear, actionable error messages instead of generic failures.

---

## Cleanup Reminder
- Terminate the temporary `nilelog-aws-test` EC2 instance after screenshots/testing.
- Keep the optional Site-to-Site VPN block in `aws.sh` commented out unless actively testing (incurs hourly AWS charges).
- Redact personal public IPs and AWS Account IDs before publishing screenshots publicly.
