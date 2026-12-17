# Incident: two nights of failed backups after a NAS update

| | |
|---|---|
| Date | 10–11 Dec 2026, found on the morning of the 11th |
| Impact | Every nightly Proxmox Backup Server job failed for two nights (13 backups, 2 garbage-collection runs). No data lost, no restore needed. |
| Detected by | Me, reading the dashboard. **Not** by an alert (see below). |
| Duration | ~30 hours from cause to fix |
| Status | Fixed; self-healing added on every NFS client |

## Summary

A firmware update on the NAS invalidated the NFS file handles that every client held. The mounts still *looked* healthy (size and free space showed fine), but every file access failed with `ESTALE: Stale file handle`. The backup server's datastore lives on that NAS, so every backup failed within seconds. Rebooting the Proxmox nodes the next day didn't help, because the backup server VM was live-migrated, not rebooted, and kept its broken mount.

## Timeline

| When | What |
|---|---|
| Day 1, evening | NAS firmware updated. |
| Day 1, 01:00 | Nightly backups fail with `ESTALE`. The dashboard raises alerts. |
| Day 2, daytime | All three Proxmox nodes rebooted for other reasons. The backup server VM live-migrates between nodes; its stale mount survives. |
| Day 2, 01:00 | Backups fail again. |
| Day 3, morning | Spotted on the dashboard. The backup server's web shell hangs. VM rebooted from Proxmox (graceful shutdown hung → HA restarted it). Mount healthy again, manual backup run: all guests OK. |
| Day 3, later | `nfs-heal` written, tested with a simulated stale handle, installed on every NFS client. |

## Root cause

- NFS clients hold opaque **file handles** issued by the server. The NAS update changed whatever those handles refer to, so every client's handles became invalid at once.
- NFS mounts with `hard` don't fail loudly: the mount stays, metadata calls can still answer, and only real file access returns `ESTALE`.
- The backup server had no reason to remount: nothing on it was restarted.

## Why it wasn't caught sooner

- **The alerts fired, but I had acknowledged them** the day before while testing the new "acknowledge" button in my dashboard. An acknowledged alert stays quiet until it changes. Lesson: test alert features with a fake alert, and review "acknowledged" regularly.
- "Reboot the nodes" felt like it should fix anything mount-related. With HA and live migration, it doesn't touch the VMs.

## What fixed it

Rebooting the backup server VM itself (a fresh mount), then a manual backup to confirm.

## What changed

1. **[nfs-heal](https://github.com/ojplayerone/nfs-heal)** on every NFS client (backup server, Proxmox nodes, Docker host), on a 5-minute timer. It acts **only** on `Stale file handle` and only after a second check 30 s later, never on a slow or unreachable NAS, so a running backup is never interrupted. It remounts, then restarts whatever depends on the mount.
2. The update runbook now says: after a NAS update, check `journalctl -t nfs-heal` and the next backup. No reboots needed.
3. The dashboard's backup alert now names the cause it finds in the task log ("stale NFS file handle on the backup storage"), and acknowledged alerts are reviewed weekly.

## What I'd tell someone else

- "It looks mounted" is not "it works". Check with a real read: `ls -A <mount>` with a timeout.
- In an HA cluster, a node reboot is not a guest reboot.
- An alert you silenced while testing is an alert you'll miss.
