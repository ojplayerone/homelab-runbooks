# Incident: Wi-Fi cameras dropped every time a server rebooted

| | |
|---|---|
| Date | 15 Dec 2026 (and, it turned out, every update day before it) |
| Impact | A Wi-Fi video doorbell, an indoor camera and a door chime went offline every 1–2 minutes for 15–30 minutes after a Proxmox node reboot. Wired cameras and door sensors were fine. |
| Detected by | Phone notifications during a rolling kernel update |
| Status | **Reopened 19 Dec 2026.** Wireless meshing off and access points restarted gave one clean node reboot, but shorter drops came back later. Root cause not confirmed. |

## Update, 22 Dec 2026: reopened

The drops came back on 19 Dec while the nodes were being moved to a new UPS, with wireless meshing still off, and once more on 22 Dec during a rolling update. They are shorter now: about a minute instead of 15–30.

- Meshing was a reasonable thing to switch off, but it was **not the whole cause**. The summary and root cause below are the original reading from 15 Dec, kept as written.
- On 22 Dec only one of three node reboots was followed by a drop, so "every node reboot" is no longer accurate either.
- Current suspect, not proven: spanning tree reacting to link changes on the server ports. Planned test: pull one server's cable on purpose before and after making those ports edge ports.
- The mistake to learn from: this was closed after **one** clean reboot. An intermittent fault needs a test that reproduces it on demand, then several clean runs.

## Summary (15 Dec)

Every time a Proxmox node rebooted, the Wi-Fi security devices fell off the network. The obvious suspect, Home Assistant (whose VM lived on the rebooted node and which has UniFi integrations), was innocent. The cause was **UniFi wireless meshing** switched on between two access points that are both wired: a server's switch port bouncing triggered a topology change, one AP lost its path to the gateway, fell back to a wireless uplink through the other AP, and spanning tree blocked its port to break the loop.

## Timeline

| Time | What |
|---|---|
| 07:17–07:26 | Rolling kernel update; nodes reboot one at a time. |
| from 07:20 | Doorbell, camera and chime flap offline/online every 1–2 min. |
| 07:40 | Test 1: restart Home Assistant. No drops. |
| 07:52 | UniFi log reviewed: the downstairs AP repeatedly lost the controller; weeks earlier, a switch port "blocked by STP to prevent a network loop". **Wireless meshing turned off.** |
| 07:59 | Test reboot of a node: drops again, longer. One AP's switch port flaps in step with the node's port. The camera had also lost its "lock to AP" setting. |
| 08:33–08:37 | Both access points restarted (they had auto-updated firmware the evening before). Camera re-locked to its AP. |
| 08:55 | Test 2: full reboot of the Home Assistant OS. No drops. |
| 09:03 | Node reboot: **zero drops**. |

## Root cause (as understood on 15 Dec)

Best reading of the evidence (not proven with a packet capture):

- Both APs are wired **and** wireless meshing was on (UniFi's default), so there were two paths between them.
- A node reboot takes its switch port down and up. The switches recalculate; the downstairs AP briefly loses its gateway check and falls back to a wireless uplink via the upstairs AP.
- Now there's a loop. STP blocks the AP's wired port; the AP flaps; every Wi-Fi client on it drops.
- The APs' firmware update the night before, plus the meshing change, left them in a bad state until restarted.

## Ruled out (with tests, one change at a time)

| Suspect | Test | Result |
|---|---|---|
| Home Assistant | restart; full OS reboot | clean |
| Other VMs on that node | restart each | clean |
| Proxmox bridge | config check: STP off, VLAN filtering off, unique MACs | clean |
| HA's UniFi integration | history of every button/switch it exposes | never used (but removed anyway: it could restart the router) |

## What changed

1. Wireless meshing **off** (both APs are wired).
2. Both APs restarted after firmware updates and config changes, as a habit.
3. Wi-Fi security devices locked to the nearest AP again; "check the AP locks" added to the post-change checklist.
4. Home Assistant's UniFi account cut to view-only. It never needed buttons that restart the network.

## If it comes back

1. Meshing still off? AP locks still set?
2. Switch port timeline: AP ports bouncing at the same moment as the node's port? Any "blocked by STP"?
3. Restart the affected APs.
4. Next steps: PoE off on the server ports (they draw none), AP ports forced to a fixed speed, new patch leads.

## What I'd tell someone else

- "It happens whenever I do X" points at what X *touches*, not only at X.
- Change one thing per test. Ten boring tests beat an hour of theories.
- Read the controller's own log before building a theory.
- Switch off features your network doesn't use.
- One clean run after an intermittent fault is a good sign, not proof.
