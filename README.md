# homelab-runbooks

[![CI](https://github.com/ojplayerone/homelab-runbooks/actions/workflows/ci.yml/badge.svg)](https://github.com/ojplayerone/homelab-runbooks/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Runbooks and incident write-ups from a real home lab, cleaned up so you can use them in yours.** A 3-node Proxmox VE HA cluster on local ZFS with replication, Proxmox Backup Server, Docker hosts with Portainer, a NAS over NFS, and a UniFi network.

Everything here was written while doing the work: the commands were run, the failover tests were real, the incidents happened. Then names, addresses and secrets were swapped for placeholders, and CI checks that it stays that way.

## Runbooks

| Runbook | Use it when |
|---|---|
| [Proxmox VE: HA on per-node ZFS with replication](runbooks/proxmox-ha-zfs-replication.md) | You want guests to survive node reboots and failures without shared storage. Includes PCI/GPU passthrough VMs and failover tests. |
| [Monthly updates](runbooks/updates.md) | Patch day: Docker hosts, Portainer, container stacks, Proxmox nodes one at a time, PBS, then the NAS. |
| [Key-only root SSH on Proxmox VE and PBS](runbooks/key-only-root-ssh-proxmox.md) | Root can still log in over SSH with a password (2FA on the web UI doesn't cover SSH). |

## Incidents

Blameless write-ups: what broke, how it was found, what was ruled out, what changed.

| Incident | Lesson |
|---|---|
| [Two nights of failed backups after a NAS update](incidents/2026-12-11-backups-failed-on-stale-nfs.md) | A mount that looks fine isn't one that works, and in an HA cluster a node reboot isn't a VM reboot. |
| [Wi-Fi cameras dropped every time a server rebooted](incidents/2026-12-15-wifi-drops-on-node-reboot.md) | Reopened: switching off wireless meshing helped, but the drops came back. Home Assistant was innocent; why one clean test isn't proof. |

## Templates

- [Runbook template](templates/runbook.md): when to use it, risk up front, warnings *before* the command, rollback, "done when".
- [Postmortem template](templates/postmortem.md): timeline, root cause with honest confidence, what was ruled out, what changed.

## Conventions

- **Every command says where it runs** (`# on pve1`, `# on pbs`) and warnings come **before** the command they apply to.
- **Placeholders:** nodes `pve1`–`pve3`, documentation addresses from RFC 5737 (`192.0.2.0/24`), secrets as `<YOUR_TOKEN>`.
- **Risky steps have a rollback**, and every runbook ends with how to verify it worked (often "the next nightly backup is green").

## Related tools

- [proxmox-ha-tools](https://github.com/ojplayerone/proxmox-ha-tools): safe reboots and rolling updates for a Proxmox VE HA cluster (used by the update runbook).
- [nfs-heal](https://github.com/ojplayerone/nfs-heal): self-healing for NFS mounts that go stale after a NAS update (the fix from the backup incident).
- [Labsight](https://github.com/ojplayerone/labsight): the dashboard that watches all of it.

Longer stories behind some of these: [ondrejgomola.com/lab-notes](https://ondrejgomola.com/lab-notes/).

## CI

Every push runs:

- **markdownlint** for consistent formatting.
- **`tools/check-no-lab-data.sh`**: fails on private IPv4 addresses, MAC addresses, private keys and strings shaped like GitHub, ntfy, Proxmox or AWS credentials. It's the guard rail that keeps a real network out of a public template repo.

## License

MIT. Adapt freely. Read every command before you run it on your own hardware.
