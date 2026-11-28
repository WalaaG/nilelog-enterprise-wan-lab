# Troubleshooting Log, Known Limits & Lessons Learned

Real issues encountered while building and automating the **NileLog** GNS3 lab, along with root causes, fixes, and design limits.

---

## 1. Track Command Rejected (`Invalid input`)
- **Symptom:** `track 1 ip sla 1 reachability` was rejected on Cisco IOS `12.4(15)T`.
- **Root Cause:** Older IOS 12.4 syntax uses `ip sla monitor` / `rtr` tracking rather than modern `track ... ip sla`.
- **Resolution:** Use legacy IOS syntax:
  ```ios
  ip sla monitor 1
   type echo protocol ipIcmpEcho 8.8.8.8 source-interface FastEthernet1/0
   frequency 5
  ip sla monitor schedule 1 life forever start-time now
  !
  track 1 rtr 1 reachability
   delay down 10 up 20
  ```
  *(In `show running-config`, IOS displays this block as `ip sla 1` / `icmp-echo ...`.)*

---

## 2. Probe Already Running
- **Symptom:** `Entry already running and cannot be modified.`
- **Root Cause:** Probe ID `1` was still scheduled from an earlier attempt.
- **Resolution:** Remove it first with `no ip sla monitor 1`, recreate it, and configure `type echo ...` inside the correct sub-mode.

---

## 3. Spokes Vanish from Hub After Shutting `CAI FastEthernet1/0`
- **Symptom:**
  - `CAI` showed only one spoke `UP`; `ALX` appeared in `NHRP` state with `0.0.0.0`, `GIZ` vanished, and OSPF neighbors were stuck in `INIT`.
  - Meanwhile, `show dmvpn` on the spokes falsely showed the hub as `UP` due to static NHRP mappings.
- **Root Cause:** `f1/0` is the `Tunnel0` source, so shutting it down cleared dynamic spoke registrations on `CAI`. Spokes wait ~40 minutes by default before re-registering.
- **Immediate Fix:** Bounce `Tunnel0` (`shutdown` / `no shutdown`) on the spokes to force immediate re-registration.
- **Prevention:** Lower NHRP holdtime and registration intervals:
  ```ios
  ! Hub & Spokes
  ip nhrp holdtime 120
  ! Spokes
  ip nhrp registration timeout 30
  ```
- **Lesson Learned:** `show dmvpn` on a spoke is not proof of end-to-end health; always verify the hub's dynamic NHRP table.

---

## 4. `Tunnel1` OSPF Network Type Note
- `Tunnel0` uses `ip ospf network broadcast` (`priority 100` on `CAI`, `0` on spokes) for direct spoke-to-spoke DMVPN forwarding (`cost 10`).
- `Tunnel1` uses `ip ospf network point-to-multipoint` (`cost 100`) as saved in the baseline snapshot.

---

## 5. Automated Backup Script `--More--` Pagination Issue
- **Symptom:** Initial `backup.sh` using `echo` stalled or captured `--More--` prompts from GNS3 telnet console ports.
- **Root Cause:** Cisco IOS console expects CRLF (`\r\n`) line endings and proper pacing before `terminal length 0`.
- **Resolution:** Updated `scripts/backup.sh` to send `\r\n` via `printf` with timed `sleep` intervals, strip non-printable bytes with `tr -cd '\11\12\40-\176'`, and clean `--More--` artifacts with `sed`.

---

## Known Design Limits
1. **Single Branch Uplink:** If a branch's own ISP link fails physically, that branch is isolated because both `Tunnel0` and `Tunnel1` share the same local uplink (`FastEthernet0/1`).
2. **Recursive Routing Prevention:** Spokes require static host routes to the hub's public NBMA addresses via the local ISP next-hop so an OSPF-learned default route over the tunnel never overrides tunnel underlay reachability.
3. **Lab-Only Keys:** The ISAKMP pre-shared key (`system`) is a placeholder for isolated lab testing only.
